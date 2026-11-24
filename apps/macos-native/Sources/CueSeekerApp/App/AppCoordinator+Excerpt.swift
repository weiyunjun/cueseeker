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
        case .resolved(let target, let navigationScopeIDs, let ordinal):
            openResolvedExcerptListPlayback(
                target: target,
                navigationScopeIDs: navigationScopeIDs,
                ordinal: ordinal
            )
        case .noAvailableExcerpts:
            toast.show(PlaybackToastRequest.noAvailableExcerpts)
        }
    }

    func openResolvedExcerptListPlayback(
        target: Excerpt,
        navigationScopeIDs: [Int64],
        ordinal: Int
    ) {
        openExcerpt(
            target,
            navigationScopeIDs: navigationScopeIDs,
            playlistScope: .explicitIDs(navigationScopeIDs),
            playlistSelectedOrdinal: ordinal,
            displayTitle: target.displayTitle
        )
    }

    @discardableResult
    func deleteExcerptList(id: Int64) -> Bool {
        guard excerpt.database != nil else {
            return false
        }
        if workbenchLayout.selectedExcerptListID == id {
            // The page being looked at is gone: going back to the overview
            // is a step of its own, like any other page change.
            navigateWorkbench(to: .excerpt)
        }
        let deleted = excerpt.deleteExcerptList(id: id)
        if deleted {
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
        navigationScopeIDs: [Int64]? = nil,
        playlistScope: PlaybackPlaylistExcerptScope? = nil,
        playlistSelectedOrdinal: Int? = nil,
        displayTitle: String? = nil,
        allowsUnavailableTarget: Bool = false
    ) {
        guard excerpt.isValid || allowsUnavailableTarget else {
            return
        }
        let probeContext = preparePlaybackOpenContext()
        let itemInLibrary = excerpt.isValid
            && excerptIDsInLibrary(among: [excerpt.id]).contains(excerpt.id)
        currentPlaybackItemLeftLibrary = !itemInLibrary
        self.excerpt.selectedExcerpt = excerpt
        search.selectResult(nil)
        library.selectedLibraryVideo = nil

        let validScopeIDs: [Int64]?
        let resolvedPlaylistScope: PlaybackPlaylistExcerptScope?
        if let navigationScopeIDs {
            let validSet = excerptIDsInLibrary(among: navigationScopeIDs)
            let filtered = navigationScopeIDs.filter { validSet.contains($0) }
            validScopeIDs = filtered
            if filtered.count < navigationScopeIDs.count {
                resolvedPlaylistScope = .explicitIDs(filtered)
            } else {
                resolvedPlaylistScope = playlistScope
            }
        } else {
            validScopeIDs = nil
            resolvedPlaylistScope = playlistScope
        }

        let keepsExistingPlaylistSnapshot = resolvedPlaylistScope.map { scope in
            playback.playlistSource?.origin == .excerpt(scope: scope)
                && self.excerpt.playbackNavigationScopeIDs != nil
        } ?? false
        if !keepsExistingPlaylistSnapshot {
            self.excerpt.playbackNavigationScopeIDs = validScopeIDs
        }
        installExcerptPlaybackPlaylistSource(scope: resolvedPlaylistScope)
        let resolvedPlaylistOrdinal: Int?
        if itemInLibrary {
            resolvedPlaylistOrdinal = refreshExcerptPlaybackNavigationSnapshot(
                for: excerpt,
                preferredOrdinal: playlistSelectedOrdinal
            )
            if let resolvedPlaylistOrdinal {
                _ = playback.setPlaylistPosition(
                    itemIdentity: .excerpt(excerpt.id),
                    ordinal: resolvedPlaylistOrdinal
                )
            } else {
                playback.clearPlaylistPosition()
            }
        } else {
            self.excerpt.playbackNavigationSnapshot = (
                currentID: excerpt.id,
                previousID: nil,
                nextID: nil
            )
            playback.clearPlaylistPosition()
            resolvedPlaylistOrdinal = nil
        }
        activePlaybackSource = .excerpt
        refreshPlaybackChromeSnapshot(
            displayTitle: playbackDisplayTitle(
                for: excerpt,
                providedDisplayTitle: displayTitle
            )
        )
        completePlaybackOpen(
            itemInLibrary: itemInLibrary,
            videoPath: excerpt.videoPath,
            subtitlePath: excerpt.subtitlePath,
            startMilliseconds: excerpt.startMilliseconds,
            emptyPlaylistFeedbackText: L("playback.hud.no_available_excerpts"),
            probeFromSurface: probeContext.fromSurface,
            probeToSurface: "playback_excerpt_cue",
            probeTrigger: "open_excerpt",
            probeStartedAt: probeContext.startedAt
        ) { [weak self] in
            _ = self?.play(excerpt, didPrepareTransition: true)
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
        if didStartPlayback {
            self.excerpt.recordRecentExcerptPlayback(for: excerpt)
        }
        return didStartPlayback
    }

    var canOpenPreviousExcerpt: Bool {
        guard activePlaybackSource == .excerpt,
              let selectedExcerpt = excerpt.selectedExcerpt,
              excerpt.playbackNavigationSnapshot?.currentID == selectedExcerpt.id
        else {
            return false
        }
        return excerpt.playbackNavigationSnapshot?.previousID != nil
    }

    var canOpenNextExcerpt: Bool {
        guard activePlaybackSource == .excerpt,
              let selectedExcerpt = excerpt.selectedExcerpt,
              excerpt.playbackNavigationSnapshot?.currentID == selectedExcerpt.id
        else {
            return false
        }
        return excerpt.playbackNavigationSnapshot?.nextID != nil
    }

    func openPreviousExcerpt() {
        guard !currentPlaybackItemLeftLibrary else {
            openFirstAvailablePlaybackItem(direction: .previous)
            return
        }
        let target = excerptPlaybackNavigationTarget(direction: .previous)
        let hasResult = target != nil
        playback.playbackViewModel?.showExcerptNavigationFeedback(direction: .previous, hasResult: hasResult)
        if let target {
            let targetOrdinal = excerpt.selectedExcerpt.flatMap {
                currentExcerptPlaylistAdjacentOrdinal(
                    for: $0,
                    direction: .previous
                )
            }
            openExcerpt(
                target,
                navigationScopeIDs: excerpt.playbackNavigationScopeIDs,
                playlistScope: activeExcerptPlaybackPlaylistScope,
                playlistSelectedOrdinal: targetOrdinal
            )
        }
    }

    func openNextExcerpt() {
        guard !currentPlaybackItemLeftLibrary else {
            openFirstAvailablePlaybackItem(direction: .next)
            return
        }
        let target = excerptPlaybackNavigationTarget(direction: .next)
        let hasResult = target != nil
        playback.playbackViewModel?.showExcerptNavigationFeedback(direction: .next, hasResult: hasResult)
        if let target {
            let targetOrdinal = excerpt.selectedExcerpt.flatMap {
                currentExcerptPlaylistAdjacentOrdinal(
                    for: $0,
                    direction: .next
                )
            }
            openExcerpt(
                target,
                navigationScopeIDs: excerpt.playbackNavigationScopeIDs,
                playlistScope: activeExcerptPlaybackPlaylistScope,
                playlistSelectedOrdinal: targetOrdinal
            )
        }
    }

    private var activeExcerptPlaybackPlaylistScope: PlaybackPlaylistExcerptScope? {
        guard let source = playback.playlistSource,
              case .excerpt(let scope) = source.origin
        else {
            return nil
        }
        return scope
    }

    private func excerptPlaybackNavigationTarget(direction: ExcerptNavigationDirection) -> Excerpt? {
        guard activePlaybackSource == .excerpt,
              let selectedExcerpt = excerpt.selectedExcerpt,
              let snapshot = excerpt.playbackNavigationSnapshot,
              snapshot.currentID == selectedExcerpt.id
        else {
            return nil
        }

        let targetID: Int64?
        switch direction {
        case .previous:
            targetID = snapshot.previousID
        case .next:
            targetID = snapshot.nextID
        }
        return targetID.flatMap { excerpt.excerpt(withID: $0) }
    }

    func refreshExcerptPlaybackNavigationSnapshot(
        for selectedExcerpt: Excerpt,
        preferredOrdinal: Int? = nil
    ) -> Int? {
        excerpt.refreshPlaybackNavigationSnapshot(
            for: selectedExcerpt,
            preferredOrdinal: preferredOrdinal,
            playlistSource: playback.playlistSource
        )
    }
}
