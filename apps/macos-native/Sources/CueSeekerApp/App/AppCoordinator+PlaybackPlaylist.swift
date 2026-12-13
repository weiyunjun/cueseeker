import CueSeekerCore
import Foundation

@MainActor
extension AppCoordinator {
    var isCueDeepLinkPlaybackSource: Bool {
        guard let source = playback.playlistSource,
              case .cue = source.origin
        else {
            return false
        }
        return true
    }

    var activePlaybackSearchPlaylistContext: PlaybackSearchPromotion? {
        guard activePlaybackSource == .search,
              let source = playback.playlistSource,
              source.kind == .search,
              let ordinal = playback.playbackSearchPlaylistOrdinal
        else {
            return nil
        }
        return PlaybackSearchPromotion(
            query: source.cueQueueSource?.searchQuery ?? search.searchQuery,
            scopePaths: indexing.selectedFolders.map(\.mediaPath),
            selectedOrdinal: ordinal
        )
    }

    func playbackPlaylistBoundaryDidChange(
        _ boundary: PlaybackPlaylistSourceBoundary?
    ) {
        guard let boundary else {
            playback.clearCueAutoStopPlayback()
            return
        }
        guard playback.playlistSource?.boundary.datasetID == boundary.datasetID else {
            return
        }
        // The item playing left the library and so the playlist; it plays on
        // with its Auto Pause and Auto Switch.
        if !playback.validatePlaylistPosition() && !currentPlaybackItemLeftLibrary {
            playback.clearCueAutoStopPlayback()
        }
        guard isCueQueuePlaybackActive else {
            return
        }
        refreshPlaybackChromeSnapshot(
            displayTitle: playback.chromeSnapshot.displayTitle
        )
    }

    func makePlaybackLibrarySessionStore(
        folderPath: String,
        initialVideoPath: String
    ) -> PlaybackLibrarySessionStore {
        PlaybackLibrarySessionStore(
            libraryStore: library,
            folderPath: folderPath,
            initialVideoPath: initialVideoPath,
            requestFolderDetail: { [weak self] folderPath in
                self?.library.hydrateCompleteLibraryFolderDetailAsync(
                    folderPath: folderPath
                )
            },
            windowSizeProvider: { [weak self] in
                self?.resolvedMainWindowSize ?? LibraryMediaCardGridLayout.defaultPrewarmWindowSize
            }
        )
    }

    func openAdjacentPlaybackSearchPlaylistResult(
        _ direction: SearchResultNavigationDirection,
        context: PlaybackSearchPromotion,
        isAutoSwitch: Bool = false
    ) {
        guard activePlaybackSource == .search,
              let source = playback.playlistSource,
              source.kind == .search,
              let selectedResult = search.selectedSearchResult,
              playback.playbackSearchPlaylistOrdinal == context.selectedOrdinal
        else {
            playback.playbackViewModel?.showCueNavigationFeedback(
                direction: direction,
                hasResult: false,
                isAutoSwitch: isAutoSwitch
            )
            return
        }

        let anchorOrdinal = context.selectedOrdinal
        let targetOrdinal = anchorOrdinal + (direction == .previous ? -1 : 1)
        let totalCount = source.boundary.totalCount
        guard let anchorItem = source.item(at: anchorOrdinal),
              case .search(let anchorResult) = anchorItem.target,
              anchorResult.entryID == selectedResult.entryID,
              targetOrdinal >= 0,
              let targetItem = source.item(at: targetOrdinal),
              case .search(let targetResult) = targetItem.target
        else {
            playback.playbackViewModel?.showCueNavigationFeedback(
                direction: direction,
                hasResult: false,
                position: anchorOrdinal + 1,
                totalCount: totalCount,
                isAutoSwitch: isAutoSwitch
            )
            return
        }

        playback.playbackViewModel?.showCueNavigationFeedback(
            direction: direction,
            hasResult: true,
            position: targetOrdinal + 1,
            totalCount: totalCount,
            isAutoSwitch: isAutoSwitch
        )
        openSearchResult(
            targetResult,
            playbackSearchPromotion: PlaybackSearchPromotion(
                query: context.query,
                scopePaths: context.scopePaths,
                selectedOrdinal: targetOrdinal
            ),
            playlistSourceOverride: source
        )
    }

    @discardableResult
    func synchronizeSearchAndPlaylistOnPlayback(
        seed result: SubtitleSearchResult,
        query: String? = nil
    ) -> Bool {
        search.activatePlaybackPruning()
        let seedInLibrary = isCueInLibrary(result.entryID)
        let precomputedLiveCueIDs: Set<Int64>?
        if search.hasMutatedSinceSearchSnapshot || !seedInLibrary {
            let candidateCueIDs = search.searchCandidateCueIDsForPruning()
            let liveCueIDs = cueIDsInLibrary(among: candidateCueIDs)
            search.pruneInvalidSearchResults(liveCueIDs: liveCueIDs)
            precomputedLiveCueIDs = liveCueIDs
        } else {
            precomputedLiveCueIDs = nil
        }
        installSearchPlaybackPlaylistSource(
            seed: result,
            query: query,
            isSeedInLibrary: seedInLibrary,
            liveCueIDs: precomputedLiveCueIDs
        )
        return seedInLibrary
    }

    func installSearchPlaybackPlaylistSource(
        seed result: SubtitleSearchResult,
        query: String? = nil,
        isSeedInLibrary: Bool? = nil,
        liveCueIDs precomputedLiveCueIDs: Set<Int64>? = nil
    ) {
        let resultListGeneration = search.resultListGeneration
        let origin = PlaybackPlaylistSourceOrigin.search(
            resultListGeneration: resultListGeneration
        )
        let trimmedProvided = query?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedQuery = (trimmedProvided?.isEmpty == false ? trimmedProvided : nil)
            ?? search.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let cueQueueSource = PlaybackCueQueueSource.search(query: resolvedQuery)
        let seedInLibrary = isSeedInLibrary ?? isCueInLibrary(result.entryID)
        let cueIDs: [Int64]
        let selectedOrdinal: Int?
        let didFilterCueIDs: Bool
        if search.hasMutatedSinceSearchSnapshot || !seedInLibrary {
            let liveCueIDs = precomputedLiveCueIDs
                ?? cueIDsInLibrary(among: search.loadedSearchResultCueIDs)
            cueIDs = search.loadedSearchResultCueIDs.filter { liveCueIDs.contains($0) }
            selectedOrdinal = cueIDs.firstIndex(of: result.entryID)
            didFilterCueIDs = true
        } else {
            cueIDs = search.loadedSearchResultCueIDs
            selectedOrdinal = search.loadedSearchResultIndex(forCueID: result.entryID)
            didFilterCueIDs = false
        }
        let itemProvider = searchPlaylistItemProvider(cueIDs: cueIDs)
        if let source = playback.playlistSource,
           source.origin == origin,
           source.cueQueueSource == cueQueueSource,
           !source.isHeld {
            if didFilterCueIDs || source.boundary.totalCount != cueIDs.count {
                _ = source.replaceResidentItems(
                    totalCount: cueIDs.count,
                    residentCueIDs: cueIDs,
                    itemProvider: itemProvider
                )
            }
            playback.setPlaylistSource(
                source,
                playbackSearchSelectedOrdinal: selectedOrdinal
            )
            return
        }

        let source = PlaybackPlaylistSource(
            origin: origin,
            cueQueueSource: cueQueueSource,
            totalCount: cueIDs.count,
            residentCueIDs: cueIDs,
            itemProvider: itemProvider
        )
        playback.setPlaylistSource(
            source,
            playbackSearchSelectedOrdinal: selectedOrdinal
        )
    }

    func makeCueDeepLinkPlaybackPlaylistSource(
        result: SubtitleSearchResult
    ) -> PlaybackPlaylistSource {
        PlaybackPlaylistSource(
            origin: .cue(cueID: result.entryID),
            cueQueueSource: .deepLink,
            totalCount: 1
        ) { ordinal in
            guard ordinal == 0 else {
                return nil
            }
            return PlaybackPlaylistItem(searchResult: result, ordinal: 0)
        }
    }

    func refreshSearchPlaybackPlaylistSource(
        resultListGeneration: UInt64
    ) {
        guard let source = playback.playlistSource,
              case .search(let sourceGeneration) = source.origin,
              sourceGeneration == resultListGeneration
        else {
            return
        }

        let cueIDs: [Int64]
        if search.hasMutatedSinceSearchSnapshot {
            let liveCueIDs = cueIDsInLibrary(among: search.loadedSearchResultCueIDs)
            cueIDs = search.loadedSearchResultCueIDs.filter { liveCueIDs.contains($0) }
        } else {
            cueIDs = search.loadedSearchResultCueIDs
        }
        _ = source.replaceResidentItems(
            totalCount: cueIDs.count,
            residentCueIDs: cueIDs,
            itemProvider: searchPlaylistItemProvider(
                cueIDs: cueIDs
            )
        )
    }

    func searchPlaylistItemProvider(
        cueIDs: [Int64]
    ) -> PlaybackPlaylistSharedItemProvider {
        let search = self.search
        return { ordinal in
            guard cueIDs.indices.contains(ordinal),
                  let result = search.loadedSearchResult(
                    forCueID: cueIDs[ordinal],
                    fallbackRank: ordinal
                  )
            else {
                return nil
            }
            return PlaybackPlaylistItem(
                searchResult: result,
                ordinal: ordinal
            )
        }
    }

    func installExcerptPlaybackPlaylistSource(
        cueIDs: [Int64],
        listID: Int64? = nil,
        sourceListName: String? = nil
    ) {
        let resolvedListName = resolvedExcerptListName(
            forListID: listID,
            providedName: sourceListName
        )
        let source = PlaybackPlaylistSource(
            origin: .excerpt(scope: .cueIDs(cueIDs, listID: listID)),
            cueQueueSource: .excerpt(listName: resolvedListName),
            totalCount: cueIDs.count,
            residentCueIDs: cueIDs,
            itemProvider: excerptPlaylistItemProvider(cueIDs: cueIDs)
        )
        playback.setPlaylistSource(source)
    }

    private func resolvedExcerptListName(
        forListID listID: Int64?,
        providedName: String?
    ) -> String {
        if let trimmed = providedName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !trimmed.isEmpty {
            return trimmed
        }
        guard let listID else {
            return ""
        }
        if let summary = excerpt.listOverview.lists.first(where: { $0.id == listID })
            ?? excerpt.recentListSummaries.first(where: { $0.id == listID }) {
            return summary.list.name
        }
        if let list = try? excerpt.database?.excerptList(id: listID) {
            return list.name
        }
        return ""
    }

    private func excerptPlaylistItemProvider(
        cueIDs: [Int64]
    ) -> PlaybackPlaylistSharedItemProvider {
        return { [weak self] ordinal in
            guard let self,
                  cueIDs.indices.contains(ordinal),
                  let content = self.resolvedCueContent(forCueID: cueIDs[ordinal])
            else {
                return nil
            }
            return PlaybackPlaylistItem(
                excerptCueContent: content,
                ordinal: ordinal
            )
        }
    }

    func resolvedCueContent(forCueID cueID: Int64) -> CueContent? {
        if let content = cueContent.content(for: cueID) {
            return content
        }
        let resolvedDatabase = cueContentDatabase ?? (try? CueContentDatabase(path: databaseURL))
        guard let content = try? resolvedDatabase?
            .cueContents(forCueIDs: [cueID])
            .first
        else {
            return nil
        }
        cueContent.install([content])
        return content
    }
}
