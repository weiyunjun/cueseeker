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

    func handleURLSchemeURLString(
        _ urlString: String,
        onPresentationReady: @escaping @MainActor () -> Void = {}
    ) {
        guard let command = URLSchemeCommand(urlString: urlString) else {
            AppLogger.shared.warn(.system, "Invalid URL scheme command ignored")
            toast.show(DeepLinkToastRequest.invalid)
            onPresentationReady()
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
                toast.show(DeepLinkToastRequest.invalid)
                onPresentationReady()
                return
            }
            guard !hasOpenMainWindowModalDialog else {
                toast.show(DeepLinkToastRequest.closeDialogFirst)
                onPresentationReady()
                return
            }

            pendingURLSchemeCuePlaybackIntent = nil
            urlSchemeCueLookupTask?.cancel()
            urlSchemeCueLookupTask = nil
            AppLogger.shared.info(
                .system,
                "URL scheme command received",
                fields: [
                    ("kind", "search"),
                    AppLogger.queryLogField(value: keyword)
                ]
            )
            search.updateSearchFacetFilter(settings.searchFacetFilter)
            search.updateSearchSortOrder(settings.searchSortOrder)
            search.updateActiveFilterSet(SubtitleSearchFilterSet())
            search.updateNavigationSnapshot(nil)
            presentURLSchemeSearch(
                keyword: keyword,
                onPresentationReady: onPresentationReady
            )
        case let .cue(cueID):
            guard cueID > 0 else {
                toast.show(DeepLinkToastRequest.invalid)
                onPresentationReady()
                return
            }
            guard !hasOpenMainWindowModalDialog else {
                toast.show(DeepLinkToastRequest.closeDialogFirst)
                onPresentationReady()
                return
            }
            if isPlaybackPageVisible, playback.commandPanelPresentation != nil {
                toast.show(DeepLinkToastRequest.closeCommandPanelFirst)
                onPresentationReady()
                return
            }

            pendingURLSchemeCuePlaybackIntent = nil
            urlSchemeCueLookupTask?.cancel()
            urlSchemeCueLookupTask = nil
            AppLogger.shared.info(
                .system,
                "URL scheme command received",
                details: "kind=cue cue_id=\(cueID)"
            )
            let intent = URLSchemeCuePlaybackIntent(
                id: UUID(),
                cueID: cueID,
                onPresentationReady: onPresentationReady
            )
            pendingURLSchemeCuePlaybackIntent = intent
            let lookupDatabaseURL = databaseURL
            urlSchemeCueLookupTask = Task { @MainActor [weak self] in
                let result: SubtitleSearchResult?
                do {
                    result = try await Self.runCancellableDetached(
                        priority: .userInitiated
                    ) {
                        let database = try SearchDatabase(
                            path: lookupDatabaseURL,
                            access: .readOnly
                        )
                        return try database.cuePlaybackResult(cueID: cueID)
                    }
                } catch {
                    guard !Task.isCancelled else {
                        return
                    }
                    AppLogger.shared.error(
                        .system,
                        "URL scheme cue lookup failed",
                        details: "cue_id=\(cueID) error=\"\(error.localizedDescription)\""
                    )
                    result = nil
                }

                guard !Task.isCancelled else {
                    return
                }
                _ = self?.resolveURLSchemeCuePlaybackIntent(
                    id: intent.id,
                    result: result
                )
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
        guard !hasOpenMainWindowModalDialog else {
            toast.show(DeepLinkToastRequest.closeDialogFirst)
            intent.onPresentationReady()
            return true
        }
        if isPlaybackPageVisible, playback.commandPanelPresentation != nil {
            toast.show(DeepLinkToastRequest.closeCommandPanelFirst)
            intent.onPresentationReady()
            return true
        }
        guard let result else {
            toast.show(DeepLinkToastRequest.cueNotInLibrary)
            intent.onPresentationReady()
            return true
        }

        interfaceLayers.menuGate.dismissAllOpenMenus()
        let playlistSource = makeCueDeepLinkPlaybackPlaylistSource(
            result: result
        )
        openSearchResult(
            result,
            playlistSourceOverride: playlistSource
        )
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
            if presentPlaybackCommandPanelSearch(
                query: keyword,
                startsSearch: true
            ) {
                onPresentationReady()
                return
            }
        }

        if !isPlaybackPageVisible {
            search.selectResult(nil)
        }
        _ = workbenchAccessibility.clearMainFocus(keepTextInputFocus: true)
        submitSearch(keyword)
        search.requestSearchFieldFocus()
        onPresentationReady()
    }
}
