import Foundation
import CueSeekerCore

struct URLSchemeCuePlaybackIntent {
    let id: UUID
    let cueID: Int64
    let onPresentationReady: @MainActor () -> Void

    init(
        id: UUID,
        cueID: Int64,
        onPresentationReady: @escaping @MainActor () -> Void = {}
    ) {
        self.id = id
        self.cueID = cueID
        self.onPresentationReady = onPresentationReady
    }
}

@MainActor
extension AppCoordinator {
    var hasOpenMainWindowModalDialog: Bool {
        activeDialogAccessibilityID() != nil || interfaceLayers.hasOpenDialog
    }

    private var urlSchemeCueBlockToast: ToastRequest? {
        if hasOpenMainWindowModalDialog { return DeepLinkToastRequest.closeDialogFirst }
        if isPlaybackPageVisible, playback.commandPanelPresentation != nil {
            return DeepLinkToastRequest.closeCommandPanelFirst
        }
        return nil
    }

    private func rejectURLScheme(_ request: ToastRequest, onPresentationReady: @MainActor () -> Void) {
        toast.show(request)
        onPresentationReady()
    }

    func cancelInitialLaunchDataLoad() {
        library.cancelDatabaseReadTasksBeforeIndexing()
        if !excerpt.hasLoadedListOverview { excerpt.listOverviewTask?.cancel(); excerpt.listOverviewTask = nil }
        DebugInteractionLatencyProbe.cancelPendingNavigation(domain: "workbench")
    }

    private func cancelPendingURLSchemeCueLookup() {
        pendingURLSchemeCuePlaybackIntent = nil
        urlSchemeCueLookupTask?.cancel()
        urlSchemeCueLookupTask = nil
    }

    func handleURLSchemeURLString(
        _ urlString: String,
        onPresentationReady: @escaping @MainActor () -> Void = {}
    ) {
        guard let command = URLSchemeCommand(urlString: urlString) else {
            AppLogger.shared.warn(.system, "Invalid URL scheme command ignored")
            rejectURLScheme(DeepLinkToastRequest.invalid, onPresentationReady: onPresentationReady)
            return
        }
        handleURLSchemeCommand(command, onPresentationReady: onPresentationReady)
    }

    func handleURLSchemeCommand(
        _ command: URLSchemeCommand,
        onPresentationReady: @escaping @MainActor () -> Void = {}
    ) {
        switch command {
        case let .search(rawKeyword):
            let keyword = SearchInputNormalizer.trimmedSearchQuery(rawKeyword)
            guard !keyword.isEmpty else {
                rejectURLScheme(DeepLinkToastRequest.invalid, onPresentationReady: onPresentationReady)
                return
            }
            guard !hasOpenMainWindowModalDialog else {
                rejectURLScheme(DeepLinkToastRequest.closeDialogFirst, onPresentationReady: onPresentationReady)
                return
            }

            cancelInitialLaunchDataLoad()
            cancelPendingURLSchemeCueLookup()
            AppLogger.shared.info(
                .system,
                "URL scheme command received",
                fields: [("kind", "search"), AppLogger.queryLogField(value: keyword)]
            )
            search.ensureEmptySearchFacetDistributionLoaded()
            excerpt.loadListOverviewIfNeeded()
            search.updateSearchFacetFilter(settings.searchFacetFilter)
            search.updateSearchSortOrder(settings.searchSortOrder)
            search.updateActiveFilterSet(SubtitleSearchFilterSet())
            search.updateNavigationSnapshot(nil)
            presentURLSchemeSearch(keyword: keyword, onPresentationReady: onPresentationReady)
        case let .cue(cueID):
            guard cueID > 0 else {
                rejectURLScheme(DeepLinkToastRequest.invalid, onPresentationReady: onPresentationReady)
                return
            }
            if let blockedToast = urlSchemeCueBlockToast {
                rejectURLScheme(blockedToast, onPresentationReady: onPresentationReady)
                return
            }

            cancelInitialLaunchDataLoad()
            cancelPendingURLSchemeCueLookup()
            AppLogger.shared.info(.system, "URL scheme command received", details: "kind=cue cue_id=\(cueID)")
            let intent = URLSchemeCuePlaybackIntent(id: UUID(), cueID: cueID, onPresentationReady: onPresentationReady)
            pendingURLSchemeCuePlaybackIntent = intent
            let lookupDatabaseURL = databaseURL
            urlSchemeCueLookupTask = Task { @MainActor [weak self] in
                let result: SubtitleSearchResult?
                do {
                    result = try await Self.runCancellableDetached(priority: .userInitiated) {
                        let database = try SearchDatabase(path: lookupDatabaseURL, access: .readOnly)
                        return try database.cuePlaybackResult(cueID: cueID)
                    }
                } catch {
                    guard !Task.isCancelled else { return }
                    AppLogger.shared.error(
                        .system,
                        "URL scheme cue lookup failed",
                        details: "cue_id=\(cueID) error=\"\(error.localizedDescription)\""
                    )
                    result = nil
                }

                guard !Task.isCancelled else { return }
                _ = self?.resolveURLSchemeCuePlaybackIntent(id: intent.id, result: result)
            }
        }
    }

    @discardableResult
    func resolveURLSchemeCuePlaybackIntent(
        id: UUID,
        result: SubtitleSearchResult?
    ) -> Bool {
        guard let intent = pendingURLSchemeCuePlaybackIntent,
              intent.id == id,
              result?.entryID == intent.cueID || result == nil
        else {
            return false
        }

        pendingURLSchemeCuePlaybackIntent = nil
        urlSchemeCueLookupTask = nil
        if let blockedToast = urlSchemeCueBlockToast {
            rejectURLScheme(blockedToast, onPresentationReady: intent.onPresentationReady)
            return true
        }
        guard let result else {
            rejectURLScheme(DeepLinkToastRequest.cueNotInLibrary, onPresentationReady: intent.onPresentationReady)
            return true
        }

        interfaceLayers.menuGate.dismissAllOpenMenus()
        playback.cancelHoldFreezeSession()
        openSearchResult(result, playlistSourceOverride: makeCueDeepLinkPlaybackPlaylistSource(result: result))
        intent.onPresentationReady()
        return true
    }

    private func presentURLSchemeSearch(
        keyword: String,
        onPresentationReady: @escaping @MainActor () -> Void
    ) {
        interfaceLayers.menuGate.dismissAllOpenMenus()
        if isPlaybackPageVisible {
            playback.clearCommandPanelHeldSearchResults()
            if presentPlaybackCommandPanelSearch(query: keyword, startsSearch: true) {
                onPresentationReady()
                return
            }
        }

        if !isPlaybackPageVisible {
            search.selectResult(nil)
        }
        _ = workbenchAccessibility.clearMainFocus(keepTextInputFocus: true)
        if workbenchAccessibility.isTableInSelectionMode {
            workbenchAccessibility.onExitTableSelectionMode?()
        }
        submitSearch(keyword)
        workbenchAccessibility.focusTextInput(
            nodeID: AccessibilityNodeID.workbenchToolbarSearchField,
            in: .workbench,
            selectsAll: false
        )
        onPresentationReady()
    }
}
