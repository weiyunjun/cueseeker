import Foundation
import CueSeekerCore

@MainActor
extension AppCoordinator {
    func updateSearchQuery(_ query: String) {
        if workbenchLayout.route.heldNoFolderSurface == .search,
           indexing.selectedFolders.isEmpty {
            unfreezeNoFolderWorkbenchSurfaceIfNeeded(for: .search)
        }
        search.updateQuery(query)
        let normalizedQuery = search.searchQuery
        search.updateActiveFilterSet(SubtitleSearchFilterSet())
        startSearch(
            query: normalizedQuery,
            cursor: .start,
            appending: false,
            debounce: true
        )
    }

    /// A changed Filter Menu selection is answered from the complete counts
    /// when they exist (requirement 4.4); otherwise it searches again with the
    /// new filter, so the first page and every later row are already filtered.
    func openSearchFacetFilterDialog() {
        search.ensureEmptySearchFacetDistributionLoaded()
        filterDialog.session = CueFacetFilterDialogSession(
            source: .search,
            filter: search.searchFacetFilter,
            apply: { [weak self] newFilter in
                self?.applySearchFacetFilter(newFilter)
            }
        )
    }

    func applySearchFacetFilter(_ filter: CueFacetFilter) {
        search.ensureEmptySearchFacetDistributionLoaded()
        let normalizedFilter = search.normalizedFacetFilter(filter)
        if workbenchLayout.route.heldNoFolderSurface == .search,
           indexing.selectedFolders.isEmpty,
           search.searchFacetFilter != normalizedFilter {
            settings.searchFacetFilter = normalizedFilter
            _ = search.updateSearchFacetFilter(normalizedFilter)
            unfreezeNoFolderWorkbenchSurfaceIfNeeded(for: .search)
            return
        }
        settings.searchFacetFilter = normalizedFilter
        if search.applyProjectedFacetFilter(
            normalizedFilter,
            folders: indexing.selectedFolders,
            languageFilter: .all,
            watchStateFilter: .all,
            onResultsChanged: { [weak self] generation in
                self?.resetSearchTableAndCommandPanelPreviewForFilterOrSortChange()
                self?.refreshSearchPlaybackPlaylistSource(
                    resultListGeneration: generation
                )
                self?.synchronizePlaybackCommandPanelSearchResults()
            }
        ) {
            resetSearchTableAndCommandPanelPreviewForFilterOrSortChange()
            return
        }
        guard search.updateSearchFacetFilter(normalizedFilter) else {
            return
        }
        AppLogger.shared.info(
            .search,
            "Search filter updated",
            fields: [
                ("filtered", "\(!normalizedFilter.isEmpty)"),
                ("durations", "\(normalizedFilter.durations.count)"),
                ("characters", "\(normalizedFilter.characters.count)"),
                ("languages", "\(normalizedFilter.languages.count)"),
                ("watch_states", "\(normalizedFilter.watchStates.count)")
            ]
        )
        resetSearchTableAndCommandPanelPreviewForFilterOrSortChange()
        let query = search.searchQuery
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        startSearch(
            query: query,
            cursor: .start,
            appending: false,
            debounce: false
        )
        synchronizePlaybackCommandPanelSearchResults()
    }

    func updateSearchSortOrder(_ sortOrder: SearchSortOrder) {
        if workbenchLayout.route.heldNoFolderSurface == .search,
           indexing.selectedFolders.isEmpty,
           search.searchSortOrder != sortOrder {
            settings.searchSortOrder = sortOrder
            _ = search.updateSearchSortOrder(sortOrder)
            unfreezeNoFolderWorkbenchSurfaceIfNeeded(for: .search)
            return
        }
        settings.searchSortOrder = sortOrder
        if search.applyProjectedFacetFilter(
            search.searchFacetFilter,
            sortOrder: sortOrder,
            folders: indexing.selectedFolders,
            languageFilter: .all,
            watchStateFilter: .all,
            onResultsChanged: { [weak self] generation in
                self?.resetSearchTableAndCommandPanelPreviewForFilterOrSortChange()
                self?.refreshSearchPlaybackPlaylistSource(
                    resultListGeneration: generation
                )
                self?.synchronizePlaybackCommandPanelSearchResults()
            }
        ) {
            resetSearchTableAndCommandPanelPreviewForFilterOrSortChange()
            return
        }
        guard search.updateSearchSortOrder(sortOrder) else {
            return
        }
        AppLogger.shared.info(
            .search,
            "Search sort order updated",
            fields: [("sort", sortOrder.rawValue)]
        )
        resetSearchTableAndCommandPanelPreviewForFilterOrSortChange()
        let query = search.searchQuery
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        startSearch(
            query: query,
            cursor: .start,
            appending: false,
            debounce: false
        )
        synchronizePlaybackCommandPanelSearchResults()
    }

    private func resetSearchTableAndCommandPanelPreviewForFilterOrSortChange() {
        search.resetTableSelectionAndAnchorForFilterOrSortChange()
        playback.clearCommandPanelHeldSearchResults()
    }

    func updateSearchFilterSet(_ filterSet: SubtitleSearchFilterSet) {
        let previousSignature = search.activeFilterSetSignature
        search.updateActiveFilterSet(filterSet)

        guard previousSignature != filterSet.cacheSignature else {
            return
        }

        refreshCurrentSearch(clearExistingResults: true)
    }

    func submitSearch(_ query: String) {
        if workbenchLayout.route.heldNoFolderSurface == .search,
           indexing.selectedFolders.isEmpty {
            unfreezeNoFolderWorkbenchSurfaceIfNeeded(for: .search)
        }
        let normalizedQuery = SearchInputNormalizer.searchQuery(query)
        let trimmedQuery = normalizedQuery.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if playback.playbackViewModel?.isPlaying == true {
            pausePlayback()
        }
        search.clearPendingReappearanceRefresh()
        navigateWorkbench(to: .search)
        search.updateQuery(trimmedQuery)
        search.updateActiveFilterSet(SubtitleSearchFilterSet())
        search.updateNavigationSnapshot(nil)
        startSearch(query: trimmedQuery, cursor: .start, appending: false, debounce: false)
    }

    func startSearch(
        query: String,
        cursor: SubtitleSearchCursor,
        appending: Bool,
        debounce: Bool,
        filterSetOverride: SubtitleSearchFilterSet? = nil,
        folderScopeOverride: [URL]? = nil
    ) {
        let folders = folderScopeOverride ?? indexing.selectedFolders
        let languageFilter = SubtitleSearchLanguageFilter.all
        let watchStateFilter = SubtitleSearchWatchStateFilter.all
        search.startSearch(
            query: query,
            cursor: cursor,
            appending: appending,
            debounce: debounce,
            folders: folders,
            languageFilter: languageFilter,
            watchStateFilter: watchStateFilter,
            shouldClearSelectionWhenUnavailable: !isPlaybackPageVisible,
            filterSetOverride: filterSetOverride,
            isContextCurrent: { [weak self] in
                self != nil
            },
            onResultsChanged: { [weak self] generation in
                guard let self else {
                    return
                }
                if self.search.isPlaybackPruningActive,
                   self.search.hasMutatedSinceSearchSnapshot {
                    self.pruneInvalidSearchResultsFromLibrary()
                }
                self.refreshSearchPlaybackPlaylistSource(
                    resultListGeneration: generation
                )
                self.synchronizePlaybackCommandPanelSearchResults()
            }
        )
    }

    func startCountOnlySearch(
        query: String,
        debounce: Bool,
        filterSetOverride: SubtitleSearchFilterSet? = nil,
        folderScopeOverride: [URL]? = nil
    ) {
        let folders = folderScopeOverride ?? indexing.selectedFolders
        search.startCountOnlySearch(
            query: query,
            debounce: debounce,
            folders: folders,
            languageFilter: .all,
            watchStateFilter: .all,
            shouldClearSelectionWhenUnavailable: !isPlaybackPageVisible,
            filterSetOverride: filterSetOverride,
            isContextCurrent: { [weak self] in
                self != nil
            }
        )
    }

    func refreshSearchNavigationSnapshot() {
        loadSearchNavigationSnapshot(opening: nil)
    }

    func openAdjacentSearchResult(
        _ direction: SearchResultNavigationDirection,
        isAutoSwitch: Bool = false
    ) {
        guard !currentPlaybackItemLeftLibrary else {
            openFirstAvailablePlaybackItem(direction: direction, isAutoSwitch: isAutoSwitch)
            return
        }
        guard !isCueDeepLinkPlaybackSource else {
            playback.playbackViewModel?.showCueNavigationFeedback(
                direction: direction,
                hasResult: false,
                position: 1,
                totalCount: 1,
                isAutoSwitch: isAutoSwitch
            )
            return
        }
        if let context = activePlaybackSearchPlaylistContext {
            openAdjacentPlaybackSearchPlaylistResult(
                direction,
                context: context,
                isAutoSwitch: isAutoSwitch
            )
            return
        }
        if !search.hasMutatedSinceSearchSnapshot,
           let selectedResult = search.selectedSearchResult,
           let snapshot = search.searchNavigationSnapshot,
           snapshot.current?.entryID == selectedResult.entryID {
            let target = direction == .previous ? snapshot.previous : snapshot.next
            if let target {
                let targetPosition = snapshot.currentPosition.map {
                    direction == .previous ? max(1, $0 - 1) : min(snapshot.totalCount, $0 + 1)
                }
                playback.playbackViewModel?.showCueNavigationFeedback(
                    direction: direction,
                    hasResult: true,
                    position: targetPosition,
                    totalCount: snapshot.totalCount,
                    isAutoSwitch: isAutoSwitch
                )
                openSearchResult(target)
                return
            } else if (direction == .previous && !canOpenPreviousSearchResult)
                || (direction == .next && !canOpenNextSearchResult) {
                playback.playbackViewModel?.showCueNavigationFeedback(
                    direction: direction,
                    hasResult: false,
                    position: snapshot.currentPosition,
                    totalCount: snapshot.totalCount,
                    isAutoSwitch: isAutoSwitch
                )
                return
            }
        }
        loadSearchNavigationSnapshot(opening: direction, isAutoSwitch: isAutoSwitch)
    }

    func refreshCurrentSearch(
        clearExistingResults: Bool = false,
        folderScopeOverride: [URL]? = nil
    ) {
        guard !search.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }

        if clearExistingResults {
            _ = search.clearResults()
        }

        guard let folderScopeOverride else {
            updateSearchQuery(search.searchQuery)
            return
        }
        startSearch(
            query: search.searchQuery,
            cursor: .start,
            appending: false,
            debounce: true,
            folderScopeOverride: folderScopeOverride
        )
    }

    func externalRetainedCueIDsForSearchReclamation() -> Set<Int64> {
        var retained = excerpt.residentCueIDs
        if let activeSearchCueIDs = playback.playlistSource?.activeSearchCueIDs,
           !activeSearchCueIDs.isEmpty {
            retained.formUnion(activeSearchCueIDs)
        }
        if let activeExcerptCueIDs = playback.playlistSource?.activeExcerptCueIDs,
           !activeExcerptCueIDs.isEmpty {
            retained.formUnion(activeExcerptCueIDs)
        }
        let commandPanelCueIDs = playback.retainedCommandPanelSearchCueIDs
        if !commandPanelCueIDs.isEmpty {
            retained.formUnion(commandPanelCueIDs)
        }
        return retained
    }

    func pruneInvalidSearchResultsFromLibrary() {
        let candidateCueIDs = search.searchCandidateCueIDsForPruning()
        let liveCueIDs = cueIDsInLibrary(among: candidateCueIDs)
        search.pruneInvalidSearchResults(liveCueIDs: liveCueIDs)
    }

    func refreshSearchOnReappearanceIfNeeded() {
        let mode = search.consumePendingReappearanceRefresh()
        guard mode != .none else {
            return
        }

        switch mode {
        case .none:
            break
        case .pruneRemovedItems:
            guard !search.searchResultCueIDs.isEmpty
                || search.loadedSearchResultCount > 0
                || search.searchFacetSnapshot != nil
            else {
                return
            }
            pruneInvalidSearchResultsFromLibrary()
            search.reclaimUnusedCueContent()
            if search.searchFacetFilter != search.resultFacetFilter
                || search.searchSortOrder != search.resultSortOrder {
                settings.searchFacetFilter = search.searchFacetFilter
                settings.searchSortOrder = search.searchSortOrder
                applySearchFacetFilter(search.searchFacetFilter)
            }
        case .rerunSearch:
            let trimmedQuery = search.searchQuery.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            guard !trimmedQuery.isEmpty else {
                return
            }
            _ = search.clearResults()
            search.setSearchFacetSnapshot(nil)
            search.reclaimUnusedCueContent()
            settings.searchFacetFilter = search.searchFacetFilter
            settings.searchSortOrder = search.searchSortOrder
            startSearch(
                query: trimmedQuery,
                cursor: .start,
                appending: false,
                debounce: false
            )
        }
    }

    func loadSearchNavigationSnapshot(
        opening direction: SearchResultNavigationDirection?,
        isAutoSwitch: Bool = false
    ) {
        search.cancelNavigationTask()

        let trimmedQuery = search.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !indexing.selectedFolders.isEmpty,
              search.isDatabaseAvailable
        else {
            search.updateNavigationSnapshot(nil)
            if let direction {
                playback.playbackViewModel?.showCueNavigationFeedback(
                    direction: direction,
                    hasResult: false,
                    isAutoSwitch: isAutoSwitch
                )
            }
            return
        }

        let anchor = currentSearchNavigationAnchor()
        let panelRadius = SearchStore.searchNavigationPanelRadius
        if trimmedQuery.isEmpty {
            loadAllCueSearchNavigationSnapshot(
                opening: direction,
                isAutoSwitch: isAutoSwitch,
                anchor: anchor,
                radius: panelRadius
            )
            return
        }

        let filterSet = search.resultFilterSet
        let filterSignature = filterSet.cacheSignature
        search.replaceNavigationTask(Task { [weak self] in
            guard !Task.isCancelled, let self else {
                return
            }
            guard self.search.resultFilterSetSignature == filterSignature
            else {
                return
            }

            guard let resolvedSnapshot = self.search.loadedSearchNavigationSnapshot(
                anchor: anchor,
                radius: panelRadius,
                validCueIDsProvider: { [weak self] ids in
                    self?.cueIDsInLibrary(among: ids) ?? []
                }
            ) else {
                if let direction {
                    self.playback.playbackViewModel?.showCueNavigationFeedback(
                        direction: direction,
                        hasResult: false,
                        isAutoSwitch: isAutoSwitch
                    )
                }
                return
            }

            self.applySearchNavigationSnapshot(resolvedSnapshot)
            let target: SubtitleSearchResult? = switch direction {
            case .previous:
                resolvedSnapshot.previous
            case .next:
                resolvedSnapshot.next
            case nil:
                nil
            }

            if let target, let direction {
                let targetPosition = resolvedSnapshot.currentPosition.map {
                    direction == .previous
                        ? max(1, $0 - 1)
                        : min(resolvedSnapshot.totalCount, $0 + 1)
                }
                self.playback.playbackViewModel?.showCueNavigationFeedback(
                    direction: direction,
                    hasResult: true,
                    position: targetPosition,
                    totalCount: resolvedSnapshot.totalCount,
                    isAutoSwitch: isAutoSwitch
                )
                self.openSearchResult(target)
            } else if let direction {
                self.playback.playbackViewModel?.showCueNavigationFeedback(
                    direction: direction,
                    hasResult: false,
                    position: resolvedSnapshot.currentPosition,
                    totalCount: resolvedSnapshot.totalCount,
                    isAutoSwitch: isAutoSwitch
                )
            }
        })
    }

    private func loadAllCueSearchNavigationSnapshot(
        opening direction: SearchResultNavigationDirection?,
        isAutoSwitch: Bool = false,
        anchor: SearchNavigationAnchor,
        radius: Int
    ) {
        let totalCount = search.searchNavigationTotalCount
        guard totalCount > 0 else {
            search.updateNavigationSnapshot(nil)
            if let direction {
                playback.playbackViewModel?.showCueNavigationFeedback(
                    direction: direction,
                    hasResult: false,
                    isAutoSwitch: isAutoSwitch
                )
            }
            return
        }

        let boundedRadius = max(1, radius)
        let anchorRank = anchor.selectedSearchRank.map { min(max(0, $0), totalCount - 1) }
        let lowerBound: Int
        let upperBound: Int
        if let anchorRank {
            lowerBound = max(0, anchorRank - boundedRadius)
            upperBound = min(totalCount, anchorRank + boundedRadius + 1)
        } else {
            lowerBound = 0
            upperBound = min(totalCount, (boundedRadius * 2) + 1)
        }
        let requestedRange = lowerBound..<upperBound

        search.replaceNavigationTask(Task { [weak self] in
            guard let self,
                  let page = await self.search.loadAllCueRows(
                    range: requestedRange,
                    folders: self.indexing.selectedFolders
                  )
            else {
                return
            }

            guard !Task.isCancelled else {
                return
            }

            self.search.applyAllCueSearchPage(page)
            self.refreshSearchPlaybackPlaylistSource(
                resultListGeneration: self.search.resultListGeneration
            )
            guard let resolvedSnapshot = self.search.loadedSearchNavigationSnapshot(
                anchor: anchor,
                radius: boundedRadius,
                validCueIDsProvider: { [weak self] ids in
                    self?.cueIDsInLibrary(among: ids) ?? []
                }
            ) else {
                if let direction {
                    self.playback.playbackViewModel?.showCueNavigationFeedback(
                        direction: direction,
                        hasResult: false,
                        isAutoSwitch: isAutoSwitch
                    )
                }
                return
            }

            self.applySearchNavigationSnapshot(resolvedSnapshot)
            let target: SubtitleSearchResult? = switch direction {
            case .previous:
                resolvedSnapshot.previous
            case .next:
                resolvedSnapshot.next
            case nil:
                nil
            }

            if let target, let direction {
                let targetPosition = resolvedSnapshot.currentPosition.map {
                    direction == .previous
                        ? max(1, $0 - 1)
                        : min(resolvedSnapshot.totalCount, $0 + 1)
                }
                self.playback.playbackViewModel?.showCueNavigationFeedback(
                    direction: direction,
                    hasResult: true,
                    position: targetPosition,
                    totalCount: resolvedSnapshot.totalCount,
                    isAutoSwitch: isAutoSwitch
                )
                self.openSearchResult(target)
            } else if let direction {
                self.playback.playbackViewModel?.showCueNavigationFeedback(
                    direction: direction,
                    hasResult: false,
                    position: resolvedSnapshot.currentPosition,
                    totalCount: resolvedSnapshot.totalCount,
                    isAutoSwitch: isAutoSwitch
                )
            }
        })
    }

    func currentSearchNavigationAnchor() -> SearchNavigationAnchor {
        let milliseconds = max(
            0,
            Int(((playback.playbackViewModel?.currentTime ?? 0) * 1_000).rounded(.down))
        )

        return SearchNavigationAnchor(
            selectedEntryID: search.selectedSearchResult?.entryID,
            selectedSearchRank: search.selectedSearchResult?.searchRank,
            videoPath: currentPlaybackVideoPath,
            // The result's own subtitle, so picking another one in the More
            // menu leaves previous and next where they were.
            subtitlePath: search.selectedSearchResult?.subtitlePath,
            currentMilliseconds: milliseconds
        )
    }

    func applySearchNavigationSnapshot(_ snapshot: SearchNavigationSnapshot) {
        search.updateNavigationSnapshot(snapshot)
        guard activePlaybackSource == .search,
              search.selectedSearchResult?.entryID == snapshot.current?.entryID
        else {
            return
        }

        refreshPlaybackChromeSnapshot(
            displayTitle: playback.chromeSnapshot.displayTitle
        )
    }

    func updateSearchNavigationSnapshotForOpenedResult(_ result: SubtitleSearchResult) {
        let radius = SearchStore.searchNavigationPanelRadius
        if let snapshot = search.loadedSearchNavigationSnapshot(
            containing: result,
            totalCount: search.searchResultTotalCount,
            radius: radius
        ) {
            applySearchNavigationSnapshot(snapshot)
            return
        }

        if let existingSnapshot = search.searchNavigationSnapshot,
           let snapshot = search.searchNavigationSnapshot(
               containing: result,
               in: existingSnapshot.neighborhood,
               totalCount: existingSnapshot.totalCount,
               radius: radius
           ) {
            applySearchNavigationSnapshot(snapshot)
            return
        }

        search.updateNavigationSnapshot(nil)
    }
}
