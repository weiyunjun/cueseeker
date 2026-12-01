import Foundation
import CueSeekerCore

struct URLSchemeDirectPlayIntent {
    let id: UUID
    let keyword: String
    let onPresentationReady: @MainActor () -> Void

    init(
        id: UUID,
        keyword: String,
        onPresentationReady: @escaping @MainActor () -> Void = {}
    ) {
        self.id = id
        self.keyword = keyword
        self.onPresentationReady = onPresentationReady
    }
}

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
    func handleURLSchemeCommand(
        _ command: URLSchemeCommand,
        onPresentationReady: @escaping @MainActor () -> Void = {}
    ) {
        pendingURLSchemeDirectPlayIntent = nil
        pendingURLSchemeCuePlaybackIntent = nil
        urlSchemeCueLookupTask?.cancel()
        urlSchemeCueLookupTask = nil
        search.cancelQueryTasks()

        switch command {
        case let .search(rawKeyword):
            let keyword = SearchInputNormalizer.searchQuery(rawKeyword)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !keyword.isEmpty else {
                onPresentationReady()
                return
            }
            AppLogger.shared.info(
                .system,
                "URL scheme command received",
                fields: [
                    ("kind", "search"),
                    AppLogger.queryLogField(value: keyword),
                    ("play_first", "\(settings.urlSchemePlayFirstSearchResultEnabled ? 1 : 0)")
                ]
            )
            search.updateSearchFacetFilter(settings.searchFacetFilter)
            search.updateSearchSortOrder(settings.searchSortOrder)
            search.updateActiveFilterSet(SubtitleSearchFilterSet())
            search.updateNavigationSnapshot(nil)
            guard settings.urlSchemePlayFirstSearchResultEnabled else {
                presentURLSchemeSearch(
                    keyword: keyword,
                    startsSearch: true,
                    onPresentationReady: onPresentationReady
                )
                return
            }

            if !hasPlaybackSelection {
                search.selectResult(nil)
            }

            let intent = URLSchemeDirectPlayIntent(
                id: UUID(),
                keyword: keyword,
                onPresentationReady: onPresentationReady
            )
            pendingURLSchemeDirectPlayIntent = intent
            search.updateQuery(keyword)
            startSearch(
                query: keyword,
                cursor: .start,
                appending: false,
                debounce: false,
                urlSchemeIntentID: intent.id
            )
        case let .cue(cueID):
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
    func resolveURLSchemeDirectPlayIntent(
        id: UUID?,
        firstPageResult: SubtitleSearchResult?
    ) -> Bool {
        guard let id,
              let intent = pendingURLSchemeDirectPlayIntent,
              intent.id == id,
              search.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines) == intent.keyword
        else {
            return false
        }

        let firstResult: SubtitleSearchResult?
        if search.searchFacetFilter == CueFacetFilter() {
            firstResult = firstPageResult
        } else {
            guard search.searchCountState == .exact else {
                return false
            }
            firstResult = search.loadedSearchResult(at: 0)
        }

        pendingURLSchemeDirectPlayIntent = nil
        guard let firstResult else {
            presentURLSchemeSearch(
                keyword: intent.keyword,
                startsSearch: false,
                onPresentationReady: intent.onPresentationReady
            )
            return true
        }
        openSearchResult(
            firstResult,
            playbackSearchPromotion: PlaybackSearchPromotion(
                query: search.searchQuery,
                scopePaths: indexing.selectedFolders.map(\.mediaPath),
                selectedOrdinal: 0
            )
        )
        intent.onPresentationReady()
        return true
    }

    func resolveURLSchemeDirectPlayFromFilteredResultsIfReady(id: UUID?) {
        guard id != nil,
              search.searchFacetFilter != CueFacetFilter(),
              search.searchCountState == .exact
        else {
            return
        }
        _ = resolveURLSchemeDirectPlayIntent(
            id: id,
            firstPageResult: nil
        )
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
        guard let result else {
            intent.onPresentationReady()
            return true
        }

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
        startsSearch: Bool,
        onPresentationReady: @escaping @MainActor () -> Void
    ) {
        search.updateQuery(keyword)
        search.updateNavigationSnapshot(nil)
        let hadActivePlayback = isPlaybackPageVisible

        if hadActivePlayback,
           presentPlaybackCommandPanelSearch(
               query: keyword,
               startsSearch: startsSearch
           ) {
            onPresentationReady()
            return
        }

        if !hadActivePlayback {
            search.selectResult(nil)
        }
        navigateWorkbench(to: .search)
        if startsSearch {
            submitSearch(keyword)
        }
        onPresentationReady()
    }
}
