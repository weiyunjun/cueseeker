import AppKit
import CueSeekerCore
import CueSeekerPlayback
import Foundation

@MainActor
extension AppCoordinator {
    @discardableResult
    func openPlaybackSubtitleFocusFromUser() -> Bool {
        let startedAt = DebugInteractionLatencyProbe.now()
        if playback.subtitleFocusSession != nil {
            return true
        }
        guard !playback.isTimelineScrubbing,
              // Its content is the database's, so a video that failed to
              // load opens it too.
              [.playing, .paused, .loadFailed].contains(playback.playbackStatus),
              let playbackViewModel = playback.playbackViewModel,
              playback.player != nil,
              let videoPath = currentPlaybackVideoPath,
              let subtitlePath = playback.currentPlaybackSubtitlePath,
              let subtitleFileID = playback.currentPlaybackSubtitleFileID,
              let subtitleFormat = playback.currentPlaybackSubtitleFormat,
              playbackViewModel.currentTime.isFinite
        else {
            return false
        }
        DebugInteractionLatencyProbe.beginNavigation(
            domain: "playback_overlay",
            from: "closed",
            to: "playback_overlay_current",
            trigger: "open_playback_overlay",
            startedAt: startedAt
        )

        let source = SubtitleFocusSourceIdentity(
            subtitleFileID: subtitleFileID,
            videoPath: URL.fromMediaPath(videoPath).mediaPath,
            subtitlePath: URL.fromMediaPath(subtitlePath).mediaPath,
            subtitleFormat: subtitleFormat
        )
        let timestampMilliseconds = PlaybackSeekTimestampAlignment.playbackMilliseconds(
            atSeconds: playbackViewModel.currentTime
        )
        let folderPath = URL.fromMediaPath(videoPath)
            .deletingLastPathComponent()
            .mediaPath
        let cachedVideoPresentation = library
            .completeLibraryFolderDetailsByPath[folderPath]?
            .videos
            .first { $0.videoPath == source.videoPath }
        _ = playback.performControlEvent(
            .openModalLayer(
                .playbackOverlay,
                context: playback.currentPlaybackControlContext()
            )
        )
        flushPendingLibraryPlaybackHistoryPresentations()
        let openSnapshot = PlaybackSubtitleFocusOpenSnapshot(
            source: source,
            timestampMilliseconds: timestampMilliseconds,
            wasPlaying: playback.resumesPlaybackOnOverlayDismiss,
            videoDuration: playbackViewModel.duration,
            videoPresentation: cachedVideoPresentation ?? (
                try? library.libraryDatabase?
                    .completeLibraryFolderDetail(folderPath: folderPath)?
                    .videos
                    .first { $0.videoPath == source.videoPath }
            ),
            subtitleRenderSource: playback.playbackSubtitleSource(
                forSubtitleFile: URL.fromMediaPath(source.subtitlePath),
                format: source.subtitleFormat,
                videoPath: source.videoPath,
                startingAtMilliseconds: timestampMilliseconds,
                fallbackEndMilliseconds: timestampMilliseconds,
                includesPreparationTimeWindow: false
            )
        )
        let libraryStore: PlaybackLibrarySessionStore?
        if case .library = activePlaybackSource {
            libraryStore = makePlaybackLibrarySessionStore(
                folderPath: folderPath,
                initialVideoPath: source.videoPath
            )
        } else {
            libraryStore = nil
        }
        guard let session = playback.beginSubtitleFocusSession(
            openSnapshot: openSnapshot,
            libraryStore: libraryStore
        ) else {
            libraryStore?.invalidate()
            _ = playback.performControlEvent(
                .dismissModalLayer(
                    .playbackOverlay,
                    settlesPlayback: true,
                    context: playback.currentPlaybackControlContext()
                )
            )
            return false
        }
        excerpt.loadListOverviewIfNeeded()
        playback.clearError(on: .notInLibrary)

        guard isPlaybackSubtitleInLibrary(source) else {
            session.showSubtitleLeftLibrary()
            DebugInteractionLatencyProbe.markNavigationSyncPrepFinished(domain: "playback_overlay")
            return true
        }
        playback.startPlaybackSubtitleFocusInitialLoad(for: session)
        DebugInteractionLatencyProbe.markNavigationSyncPrepFinished(domain: "playback_overlay")
        return true
    }

    @discardableResult
    func requestPlaybackLibraryPrimaryAction() -> Bool {
        guard let session = playback.subtitleFocusSession,
              session.selectedModule == .playlist,
              session.libraryStore != nil,
              let video = session.selectedLibraryPrimaryActionVideo()
        else {
            return false
        }
        return openPlaybackLibraryEpisodeFromOverlay(video)
    }

    @discardableResult
    func openPlaybackLibraryEpisodeFromOverlay(
        _ requestedVideo: CompleteLibraryVideoPresentation
    ) -> Bool {
        guard let session = playback.subtitleFocusSession,
              session.selectedModule == .playlist,
              let libraryStore = session.libraryStore,
              let video = libraryStore.primaryActionVideo(
                  itemID: requestedVideo.id
              ),
              video == requestedVideo,
              let detail = libraryStore.detail,
              detail.videos.contains(where: { $0.id == video.id })
        else {
            return false
        }
        guard !libraryHasLost(videoPath: video.videoPath) else {
            showPlaybackItemNotInLibrary()
            return true
        }

        // A folder kept through a database change still lists what left it.
        library.prepareLibraryNavigationVideos(
            libraryStore.isHoldingDetail
                ? detail.videos.filter { !libraryHasLost(videoPath: $0.videoPath) }
                : detail.videos
        )
        playback.invalidatePlaybackSubtitleFocusForSourceReplacement()
        openLibraryVideo(
            video.libraryVideo,
            displayTitle: video.displayTitle
        )
        return true
    }

    @discardableResult
    func requestPlaybackSubtitleFocusAction(
        _ action: PlaybackSubtitleFocusAction
    ) -> Bool {
        let highlightsFirstMenuItem = MenuHighlightModel.consumeArmedNonPointerMenuOpen()
        guard let session = playback.subtitleFocusSession else {
            return false
        }

        switch session.requestKeyboardAction(
            action,
            highlightsFirstMenuItem: highlightsFirstMenuItem
        ) {
        case .rejected:
            return false
        case .deferred:
            return true
        case .ready(let execution):
            return executePlaybackSubtitleFocusAction(
                execution,
                session: session,
                playCurrentCue: playPlaybackSubtitleFocusCurrentCue
            )
        }
    }

    @discardableResult
    func executePlaybackSubtitleFocusAction(
        _ execution: PlaybackSubtitleFocusActionExecution
    ) -> Bool {
        guard let session = playback.subtitleFocusSession else {
            return false
        }
        return executePlaybackSubtitleFocusAction(
            execution,
            session: session,
            playCurrentCue: playPlaybackSubtitleFocusCurrentCue
        )
    }

    @discardableResult
    func executePlaybackSubtitleFocusAction(
        _ execution: PlaybackSubtitleFocusActionExecution,
        playCurrentCue: (PlaybackSubtitleFocusActionContext) -> Bool
    ) -> Bool {
        guard let session = playback.subtitleFocusSession else {
            return false
        }
        return executePlaybackSubtitleFocusAction(
            execution,
            session: session,
            playCurrentCue: playCurrentCue
        )
    }

    private func executePlaybackSubtitleFocusAction(
        _ execution: PlaybackSubtitleFocusActionExecution,
        session: PlaybackSubtitleFocusSessionStore,
        playCurrentCue: (PlaybackSubtitleFocusActionContext) -> Bool
    ) -> Bool {
        guard playback.subtitleFocusSession === session,
               session.activeKeyboardAction == execution
        else {
            return false
        }

        AppLogger.shared.info(
            .playback,
            "Subtitle focus action executed",
            fields: [
                ("action", "\(execution.action)"),
                ("cue_id", execution.target.cueID.map(String.init))
            ]
        )

        let shortcutSurface: PlaybackShortcutSurface = switch execution.target {
        case .current:
            .playbackOverlayCurrent
        case .playlist:
            .playbackOverlayCuePlaylist
        }
        if execution.action != .playFromThisCue {
            if execution.highlightsFirstMenuItem {
                MenuHighlightModel.armNextMenuOpenAsNonPointer()
            }
            defer { MenuHighlightModel.clearArmedNonPointerMenuOpen() }
            let executed = playback.executeSharedPlaybackCueAction(
                execution.action,
                surface: .playbackOverlay,
                shortcutSurface: shortcutSurface,
                target: execution.target,
                isTargetInLibrary: { [weak self] in
                    !(self?.overlayTargetLeftLibrary(execution.target) ?? true)
                }
            )
            _ = session.finishKeyboardAction(execution)
            return executed
        }

        if overlayTargetLeftLibrary(execution.target) {
            playback.cancelPlaybackSubtitleFocusCueLoadTasks()
            _ = session.closeAfterPlay(execution)
            playback.releaseSubtitleFocusSession(session)
            _ = playback.performControlEvent(
                .dismissModalLayer(
                    .playbackOverlay,
                    settlesPlayback: false,
                    context: playback.currentPlaybackControlContext()
                )
            )
            switch execution.target {
            case .current:
                currentPlaybackItemLeftLibrary = true
                stopPlaybackForItemNotInLibrary()
            case .playlist(let item):
                playback.invalidatePlaybackSubtitleFocusForSourceReplacement()
                openPlaybackPlaylistItem(item)
            }
            return true
        }
        switch execution.target {
        case .current(let context):
            playback.cancelPlaybackSubtitleFocusCueLoadTasks()
            guard session.closeAfterPlay(execution) else {
                return false
            }
            playback.releaseSubtitleFocusSession(session)
            _ = playback.performControlEvent(
                .dismissModalLayer(
                    .playbackOverlay,
                    settlesPlayback: false,
                    context: playback.currentPlaybackControlContext()
                )
            )
            guard playCurrentCue(context) else {
                return true
            }
            if playback.playbackStatus != .playing {
                _ = playback.performControlEvent(
                    .resumeExplicit(context: playback.currentPlaybackControlContext())
                )
            }
        case .playlist(let item):
            playback.invalidatePlaybackSubtitleFocusForSourceReplacement()
            openPlaybackPlaylistItem(item)
        }
        return true
    }

    private func playPlaybackSubtitleFocusCurrentCue(
        _ context: PlaybackSubtitleFocusActionContext
    ) -> Bool {
        guard let playbackViewModel = playback.playbackViewModel,
              currentPlaybackVideoPath.map({
                  URL.fromMediaPath($0).mediaPath
              }) == context.source.videoPath,
              playback.currentPlaybackSubtitlePath.map({
                  URL.fromMediaPath($0).mediaPath
              }) == context.source.subtitlePath,
              playback.currentPlaybackSubtitleFormat == context.source.subtitleFormat
        else {
            return false
        }

        guard playbackViewModel.playFromCue(
            at: Double(context.cue.startMilliseconds) / 1_000,
            autoPauseBoundary: nil
        ) else {
            return false
        }
        return true
    }

    private func openPlaybackPlaylistItem(_ item: PlaybackPlaylistItem) {
        switch item.target {
        case .search(let result):
            let playbackSearchPromotion: PlaybackSearchPromotion?
            let playlistSourceOverride: PlaybackPlaylistSource?
            if let source = playback.playlistSource,
               case .search = source.origin {
                playbackSearchPromotion = PlaybackSearchPromotion(
                    query: source.cueQueueSource?.searchQuery ?? search.searchQuery,
                    scopePaths: indexing.selectedFolders.map(\.mediaPath),
                    selectedOrdinal: item.ordinal
                )
                playlistSourceOverride = source
            } else if let source = playback.playlistSource,
                      case .cue = source.origin {
                playbackSearchPromotion = nil
                playlistSourceOverride = source
            } else {
                playbackSearchPromotion = nil
                playlistSourceOverride = nil
            }
            openSearchResult(
                result,
                playbackSearchPromotion: playbackSearchPromotion,
                playlistSourceOverride: playlistSourceOverride
            )
        case .excerpt(let excerpt):
            openExcerpt(
                excerpt,
                cueID: item.cueID,
                playlistSelectedOrdinal: item.ordinal,
                playlistSourceOverride: playback.playlistSource?.kind == .excerpt
                    ? playback.playlistSource
                    : nil
            )
        }
    }
}
