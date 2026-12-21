import AppKit
import Foundation
import CueSeekerCore
import CueSeekerPlayback

@MainActor
extension AppCoordinator {
    // MARK: - List Overview & Route Navigation

    func openExcerptList(id: Int64) {
        navigateWorkbench(
            to: .excerptList(id: id),
            trigger: "excerpt_card_click"
        )
    }

    func openRecentExcerptListInExcerpt(id: Int64) {
        guard (try? excerpt.database?.excerptList(id: id)) != nil else {
            toast.show(LibraryToastRequest.excerptListNotInLibrary)
            return
        }
        navigateWorkbench(
            to: .excerptList(id: id),
            trigger: "view_in_excerpt"
        )
    }

    func showExcerptListOverview() {
        navigateWorkbench(
            to: .excerpt,
            trigger: "excerpt_back_to_overview"
        )
    }

    func openExcerptListPlayback(_ summary: ExcerptListSummary) {
        guard let resolution = excerpt.resolveListPlayback(listID: summary.list.id) else {
            return
        }
        switch resolution {
        case .resolved(let target, let cueID, let cueIDs, let listID, let ordinal):
            openExcerpt(
                target,
                cueID: cueID,
                navigationCueIDs: cueIDs,
                sourceListID: listID,
                sourceListName: summary.list.name,
                playlistSelectedOrdinal: ordinal,
                displayTitle: target.displayTitle
            )
        case .noAvailableExcerpts:
            toast.show(PlaybackToastRequest.noAvailableCues)
        }
    }

    func requestExcerptListDeletion(of summary: ExcerptListSummary) {
        confirmation.session = WorkbenchConfirmationSession(
            title: L("excerpt.delete_list"),
            message: L("excerpt.delete_list.message", summary.list.name),
            destructiveTitle: L("excerpt.delete"),
            cancelTitle: L("common.cancel"),
            onDestructive: { [weak self] in
                guard let self else { return }
                if self.deleteExcerptList(id: summary.id) {
                    self.confirmation.session = nil
                }
            },
            onCancel: { [weak self] in
                self?.confirmation.session = nil
            }
        )
    }

    @discardableResult
    func deleteExcerptList(id: Int64) -> Bool {
        guard excerpt.database != nil else {
            return false
        }
        if workbenchLayout.route.heldWorkbenchRoute == .excerptList(id: id) {
            workbenchLayout.route.heldWorkbenchRoute = nil
        }
        if !isPlaybackPageVisible,
           !playback.playbackFullscreenManager.isFullscreen,
           workbenchLayout.selectedExcerptListID == id {
            // The page being looked at is gone: going back to the overview
            // is a step of its own, like any other page change.
            navigateWorkbench(to: .excerpt)
        }
        let deleted = excerpt.deleteExcerptList(id: id)
        if deleted {
            if excerpt.listOverview.lists.isEmpty,
               workbenchLayout.route.heldNoFolderSurface == .excerptOverview
                || workbenchLayout.route.heldNoFolderSurface == .recent(.excerpts) {
                workbenchLayout.route.clearHeldNoFolderSurface()
            }
            playback.removeHeldCommandPanelExcerptList(id: id)
            if playback.commandPanelPresentation?.page == .recentExcerpts {
                playback.synchronizePlaybackCommandPanelSelection()
            }
        }
        return deleted
    }

    // MARK: - Playback & Navigation Orchestration

    func openExcerpt(
        _ excerpt: Excerpt,
        cueID: Int64? = nil,
        navigationCueIDs: [Int64]? = nil,
        sourceListID: Int64? = nil,
        sourceListName: String? = nil,
        playlistSelectedOrdinal: Int? = nil,
        playlistSourceOverride: PlaybackPlaylistSource? = nil,
        displayTitle: String? = nil,
        allowsUnavailableTarget: Bool = false
    ) {
        guard excerpt.isValid || allowsUnavailableTarget else {
            return
        }
        let probeContext = preparePlaybackOpenContext()
        let fallbackRelation: ExcerptRelation?
        if playlistSourceOverride == nil,
           cueID == nil || (navigationCueIDs == nil && sourceListID == nil) {
            fallbackRelation = try? self.excerpt.database?.excerptRelation(id: excerpt.id)
        } else {
            fallbackRelation = nil
        }
        let resolvedCueID = cueID ?? fallbackRelation?.cueID
        let resolvedSourceListID: Int64?
        if let playlistSourceOverride,
           case .excerpt(.cueIDs(_, let listID)) = playlistSourceOverride.origin {
            resolvedSourceListID = sourceListID ?? listID
        } else {
            resolvedSourceListID = sourceListID ?? fallbackRelation?.listID
        }

        let itemInLibrary = excerpt.isValid
            && resolvedCueID.map { isCueInLibrary($0) } == true
        currentPlaybackItemLeftLibrary = !itemInLibrary

        let resolvedExcerpt: Excerpt
        if itemInLibrary,
           let resolvedCueID,
           let content = resolvedCueContent(forCueID: resolvedCueID) {
            resolvedExcerpt = Excerpt(
                cueContent: content,
                createdAt: excerpt.createdAt
            )
        } else {
            resolvedExcerpt = excerpt
        }
        self.excerpt.selectedExcerpt = resolvedExcerpt
        self.excerpt.selectedPlaybackCueID = resolvedCueID
        search.selectResult(nil)
        library.selectedLibraryVideo = nil

        if let playlistSourceOverride {
            playback.setPlaylistSource(playlistSourceOverride)
        } else {
            let candidateCueIDs: [Int64]
            if let navigationCueIDs {
                candidateCueIDs = navigationCueIDs
            } else if let resolvedSourceListID,
                      let snapshot = try? self.excerpt.database?.excerptResidentSnapshot(
                          listID: resolvedSourceListID
                      ) {
                cueContent.install(snapshot.cueContents)
                let validByID = Dictionary(
                    uniqueKeysWithValues: snapshot.resolvedExcerpts.map { ($0.id, $0.isValid) }
                )
                candidateCueIDs = snapshot.relations.compactMap {
                    validByID[$0.id] == true ? $0.cueID : nil
                }
            } else if let resolvedCueID, itemInLibrary {
                candidateCueIDs = [resolvedCueID]
            } else {
                candidateCueIDs = []
            }
            let liveSet = cueIDsInLibrary(among: candidateCueIDs)
            let validCueIDs = candidateCueIDs.filter { liveSet.contains($0) }
            installExcerptPlaybackPlaylistSource(
                cueIDs: validCueIDs,
                listID: resolvedSourceListID,
                sourceListName: sourceListName
            )
        }

        if itemInLibrary,
           let resolvedCueID,
           let source = playback.playlistSource {
            let ordinal: Int?
            if let playlistSelectedOrdinal,
               source.itemIdentity(at: playlistSelectedOrdinal) == .excerpt(resolvedCueID) {
                ordinal = playlistSelectedOrdinal
            } else if !source.isHeld {
                ordinal = source.residentCueIDs.firstIndex(of: resolvedCueID)
            } else {
                ordinal = (0..<source.boundary.totalCount).first {
                    source.itemIdentity(at: $0) == .excerpt(resolvedCueID)
                }
            }
            if let ordinal {
                _ = playback.setPlaylistPosition(
                    itemIdentity: .excerpt(resolvedCueID),
                    ordinal: ordinal
                )
            } else {
                playback.clearPlaylistPosition()
            }
        } else {
            playback.clearPlaylistPosition()
        }

        activePlaybackSource = .excerpt
        refreshPlaybackChromeSnapshotForVideo(
            videoPath: resolvedExcerpt.videoPath,
            fallbackVideoName: resolvedExcerpt.videoName
        )
        completePlaybackOpen(
            itemInLibrary: itemInLibrary,
            videoPath: resolvedExcerpt.videoPath,
            subtitlePath: resolvedExcerpt.subtitlePath,
            startMilliseconds: resolvedExcerpt.startMilliseconds,
            emptyPlaylistFeedbackText: L("playback.hud.no_available_cues"),
            probeFromSurface: probeContext.fromSurface,
            probeToSurface: "playback_excerpt_cue",
            probeTrigger: "open_excerpt",
            probeStartedAt: probeContext.startedAt
        ) { [weak self] in
            _ = self?.play(resolvedExcerpt, didPrepareTransition: true)
        }
    }

    @discardableResult
    func play(
        _ excerpt: Excerpt,
        didPrepareTransition: Bool = false
    ) -> Bool {
        let didStartPlayback = playCue(
            source: .excerpt,
            videoPath: excerpt.videoPath,
            subtitlePath: excerpt.subtitlePath,
            subtitleFormat: excerpt.subtitleFormat,
            startMilliseconds: excerpt.startMilliseconds,
            endMilliseconds: excerpt.endMilliseconds,
            didPrepareTransition: didPrepareTransition
        )
        if didStartPlayback,
           let listID = activeExcerptPlaybackSourceListID,
           let cueID = self.excerpt.selectedPlaybackCueID {
            self.excerpt.recordRecentExcerptPlayback(
                listID: listID,
                cueID: cueID
            )
        }
        return didStartPlayback
    }

    var canOpenPreviousExcerpt: Bool {
        guard let active = activeExcerptPlaylistPosition else {
            return false
        }
        return active.ordinal > 0 && active.ordinal < active.source.boundary.totalCount
    }

    var canOpenNextExcerpt: Bool {
        guard let active = activeExcerptPlaylistPosition else {
            return false
        }
        return active.ordinal >= 0 && active.ordinal + 1 < active.source.boundary.totalCount
    }

    func openPreviousExcerpt() {
        openAdjacentExcerpt(direction: .previous)
    }

    func openNextExcerpt(isAutoSwitch: Bool = false) {
        openAdjacentExcerpt(direction: .next, isAutoSwitch: isAutoSwitch)
    }

    @discardableResult
    func quickSaveCurrentCueToExcerptList() -> Bool {
        guard isCueQueuePlaybackActive else {
            return false
        }
        let cueID: Int64? = switch activePlaybackSource {
        case .search:
            search.selectedSearchResult?.entryID
        case .excerpt:
            excerpt.selectedPlaybackCueID
        case .library, .none:
            nil
        }
        guard let cueID, isCueInLibrary(cueID) else {
            toast.show(PlaybackToastRequest.cueNotInLibrary)
            return true
        }
        excerpt.loadListOverviewSynchronouslyIfNeeded()
        guard let destination = excerpt.destinationLists().first else {
            toast.show(ExcerptToastRequest.noAvailableLists)
            return true
        }
        _ = excerpt.saveExcerpt(
            cueID: cueID,
            toListID: destination.id,
            listName: destination.title,
            report: .toast
        )
        return true
    }

    private func openAdjacentExcerpt(
        direction: SearchResultNavigationDirection,
        isAutoSwitch: Bool = false
    ) {
        guard !currentPlaybackItemLeftLibrary else {
            openFirstAvailablePlaybackItem(direction: direction, isAutoSwitch: isAutoSwitch)
            return
        }
        let active = activeExcerptPlaylistPosition
        let targetItem = active.flatMap { active in
            active.source.item(
                at: active.ordinal + (direction == .previous ? -1 : 1)
            )
        }
        guard let targetItem,
              case .excerpt(let targetExcerpt) = targetItem.target
        else {
            playback.playbackViewModel?.showCueNavigationFeedback(
                direction: direction,
                hasResult: false,
                position: active.map { $0.ordinal + 1 },
                totalCount: active?.source.boundary.totalCount,
                isAutoSwitch: isAutoSwitch
            )
            return
        }
        playback.playbackViewModel?.showCueNavigationFeedback(
            direction: direction,
            hasResult: true,
            position: targetItem.ordinal + 1,
            totalCount: active?.source.boundary.totalCount,
            isAutoSwitch: isAutoSwitch
        )
        openExcerpt(
            targetExcerpt,
            cueID: targetItem.cueID,
            playlistSelectedOrdinal: targetItem.ordinal,
            playlistSourceOverride: playback.playlistSource
        )
    }

    private var activeExcerptPlaylistPosition: (source: PlaybackPlaylistSource, ordinal: Int)? {
        guard activePlaybackSource == .excerpt,
              let source = playback.playlistSource,
              source.kind == .excerpt,
              let position = playback.playlistPosition,
              position.datasetID == source.boundary.datasetID
        else {
            return nil
        }
        return (source, position.ordinal)
    }

    private var activeExcerptPlaybackSourceListID: Int64? {
        guard let source = playback.playlistSource,
              case .excerpt(.cueIDs(_, let listID)) = source.origin
        else {
            return nil
        }
        return listID
    }
}
