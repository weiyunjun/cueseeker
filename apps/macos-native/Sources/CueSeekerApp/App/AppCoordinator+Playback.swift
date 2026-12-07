import AppKit
import Foundation
import CueSeekerCore
import CueSeekerPlayback

@MainActor
extension AppCoordinator {
    func handlePlaybackTimeUpdated(currentTime: Double, duration: Double) {
        markCurrentLibraryPlaybackCompletedIfNeeded(
            currentTime: currentTime,
            duration: duration
        )
        playback.handlePlaybackTimeUpdated(currentTime: currentTime)
    }

    @discardableResult
    func pausePlayback() -> Bool {
        playback.cancelHoldFreezeSession()
        // A video that failed to load has nothing to pause.
        guard playback.playbackStatus != .loadFailed else {
            return true
        }
        guard let player = playback.player else {
            playback.showPlaybackError(PlaybackError.playbackPlayerUnavailable)
            return false
        }
        guard player.currentVideoURL != nil else {
            playback.cancelAutoSwitchCueSequenceTask()
            playback.clearCueSubtitlePresentationHold()
            if hasPlaybackSelection {
                playback.playbackStatus = .paused
            }
            return true
        }

        do {
            playback.cancelAutoSwitchCueSequenceTask()
            playback.clearCueSubtitlePresentationHold()
            try player.setPaused(true)
            if hasPlaybackSelection {
                playback.playbackStatus = .paused
            }
            saveCurrentLibraryPlaybackHistory()
            return true
        } catch {
            playback.showPlaybackError(error)
            return false
        }
    }

    func suspendPlaybackForModalPresentation(wasPlaying: Bool) -> Bool {
        if wasPlaying {
            guard pausePlayback() else {
                return false
            }
        } else {
            playback.cancelAutoSwitchCueSequenceTask()
        }
        flushPendingLibraryPlaybackHistoryPresentations()
        return true
    }

    enum PlaybackResumeOutcome: Equatable {
        case resumed
        case switchedToNextVideo
        case stayedPausedAtEnd
        case ignored
    }

    @discardableResult
    func resumePlayback() -> PlaybackResumeOutcome {
        playback.cancelHoldFreezeSession()
        guard playback.playbackStatus != .loadFailed else {
            return .ignored
        }
        do {
            playback.cancelAutoSwitchCueSequenceTask()
            playback.clearCueSubtitlePresentationHold()
            if playback.cueAutoPauseState == .reached {
                playback.cueAutoPauseState = .inactive
            }
            switch resolvedPlaybackResumeAction() {
            case .remainPausedAtEnd:
                if hasPlaybackSelection {
                    playback.playbackStatus = .paused
                }
                if playback.playbackViewModel?.isPlaying == true {
                    playback.playbackViewModel?.isPlaying = false
                }
                return .stayedPausedAtEnd
            case .playNextVideo:
                if currentPlaybackItemLeftLibrary {
                    openFirstAvailablePlaybackItem(direction: .next)
                    return .switchedToNextVideo
                }
                if case .library(let videoPath) = activePlaybackSource {
                    persistNaturallyCompletedLibraryPlayback(videoPath: videoPath)
                }
                if let nextVideo = libraryAdjacentVideo(offset: 1) {
                    openLibraryVideo(
                        nextVideo,
                        savesCurrentPlaybackHistory: false
                    )
                    return .switchedToNextVideo
                }
                if hasPlaybackSelection {
                    playback.playbackStatus = .paused
                }
                return .stayedPausedAtEnd
            case .restartFromBeginning:
                playback.playbackViewModel?.restartPlaybackFromBeginning()
                if hasPlaybackSelection {
                    playback.playbackStatus = .playing
                }
                return .resumed
            case .resumeNormalPlayback:
                try playback.player?.setPaused(false)
                if hasPlaybackSelection {
                    playback.playbackStatus = .playing
                }
                return .resumed
            }
        } catch {
            playback.showPlaybackError(error)
            return .ignored
        }
    }

    func togglePlayback() {
        switch playback.playbackStatus {
        case .playing, .paused:
            if playback.playbackViewModel?.isPlaying == true {
                pausePlayback()
            } else {
                resumePlayback()
            }
        case .idle:
            if let selectedSearchResult = search.selectedSearchResult {
                play(selectedSearchResult)
            } else if let selectedLibraryVideo = library.selectedLibraryVideo {
                play(selectedLibraryVideo)
            } else if let selectedExcerpt = excerpt.selectedExcerpt {
                play(selectedExcerpt)
            }
        case .opening, .loadFailed:
            break
        }
    }

    func togglePlaybackFromUser() {
        // Nothing plays or pauses, so nothing is reported either.
        guard playback.playbackStatus != .loadFailed,
              playback.playbackStatus != .opening,
              playback.playbackViewModel?.isOpeningNewVideo != true
        else {
            return
        }
        playback.cancelHoldFreezeSession()
        switch playback.playbackStatus {
        case .playing, .paused:
            if playback.playbackViewModel?.isPlaying == true {
                if pausePlayback() {
                    playback.playbackViewModel?.showPlayPauseFeedback(isPlaying: false)
                }
            } else {
                if resumePlayback() == .resumed {
                    playback.playbackViewModel?.showPlayPauseFeedback(isPlaying: true)
                }
            }
        case .idle:
            togglePlayback()
            playback.playbackViewModel?.showPlayPauseFeedback(isPlaying: true)
        case .opening, .loadFailed:
            break
        }
    }

    func preparePlaybackOpenContext(
        savesCurrentPlaybackHistory: Bool = true,
        forcesKeyboardFocusClear: Bool = false
    ) -> (startedAt: UInt64, fromSurface: String) {
        let startedAt = DebugInteractionLatencyProbe.now()
        let wasPlaybackPageVisible = isPlaybackPageVisible
        let fromSurface = wasPlaybackPageVisible ? "playback" : currentWorkbenchDiagnosticLabel
        playback.ensurePlayerInitialized()
        playback.clearCueAutoStopPlayback()
        playback.invalidatePlaybackSubtitleFocusForSourceReplacement()
        if playback.playbackStatus != .opening {
            playback.playbackStatus = .opening
        }
        preparePlaybackKeyboardFocus(
            wasPlaybackPageVisible: forcesKeyboardFocusClear ? false : wasPlaybackPageVisible
        )
        if savesCurrentPlaybackHistory {
            saveCurrentLibraryPlaybackHistory()
        }
        stopLibraryPlaybackHistoryTracking()
        return (startedAt, fromSurface)
    }

    func stopPlaybackForItemNotInLibrary() {
        playback.cancelPendingPlaybackOpenTask()
        playback.clearPlaylistPosition()
        playback.playbackStatus = .loadFailed
        try? playback.player?.stop()
        playback.playbackViewModel?.resetPresentationForStoppedPlayback()
        showPlaybackItemNotInLibrary()
    }

    func completePlaybackOpen(
        itemInLibrary: Bool,
        videoPath: String,
        subtitlePath: String?,
        startMilliseconds: Int,
        emptyPlaylistFeedbackText: String? = nil,
        probeFromSurface: String,
        probeToSurface: String,
        probeTrigger: String,
        probeStartedAt: UInt64,
        openAction: @escaping @MainActor () -> Void
    ) {
        if !playback.isPlaybackSurfaceExpanded {
            playback.isPlaybackSurfaceExpanded = true
        }
        if !itemInLibrary {
            stopPlaybackForItemNotInLibrary()
            if let emptyPlaylistFeedbackText,
               (playback.playlistSource?.boundary.totalCount ?? 0) == 0 {
                playback.playbackViewModel?.showNoAvailableNavigationFeedback(
                    text: emptyPlaylistFeedbackText
                )
            }
        } else {
            let pausesAfterFirstFrame = playback.isHoldFreezeActive
            if pausesAfterFirstFrame {
                playback.markHoldFreezeSwitchedItem()
            }
            playback.clearError(on: .notInLibrary)
            playback.preparePlaybackTransition(
                forVideoPath: videoPath,
                startMilliseconds: startMilliseconds,
                subtitleCues: [],
                resetsLoadingTimer: true,
                expectsPausedFirstFrame: pausesAfterFirstFrame
            )
            playback.schedulePlaybackOpen(
                videoPath: videoPath,
                subtitlePath: subtitlePath,
                action: openAction
            )
        }
        DebugInteractionLatencyProbe.completeImmediateNavigation(
            domain: "playback",
            from: probeFromSurface,
            to: probeToSurface,
            trigger: probeTrigger,
            startedAt: probeStartedAt
        )
    }

    func openSearchResult(
        _ result: SubtitleSearchResult,
        displayTitle: String? = nil,
        playbackSearchPromotion: PlaybackSearchPromotion? = nil,
        playlistSourceOverride: PlaybackPlaylistSource? = nil
    ) {
        let probeContext = preparePlaybackOpenContext()
        let previousPlaylistSource = playback.playlistSource
        let precheckedItemInLibrary: Bool?
        if let playlistSourceOverride {
            playback.setPlaylistSource(
                playlistSourceOverride,
                playbackSearchSelectedOrdinal: playbackSearchPromotion?.selectedOrdinal
            )
            if case .cue = playlistSourceOverride.origin {
                _ = playback.setPlaylistPosition(
                    itemIdentity: .search(result.entryID),
                    ordinal: 0
                )
            }
            precheckedItemInLibrary = nil
        } else if let playbackSearchPromotion,
                  let source = playback.playlistSource,
                  case .search(let sourceGeneration) = source.origin,
                  sourceGeneration == search.resultListGeneration,
                  !search.hasMutatedSinceSearchSnapshot,
                  source.itemIdentity(at: playbackSearchPromotion.selectedOrdinal)
                      == .search(result.entryID) {
            // Reuse existing unmutated search playlist source without rebuilding.
            precheckedItemInLibrary = nil
        } else {
            precheckedItemInLibrary = synchronizeSearchAndPlaylistOnPlayback(
                seed: result,
                query: playbackSearchPromotion?.query
            )
        }
        // The ordinal counts in the list the result was chosen from, which a
        // database change may have left apart from the playlist.
        if let playbackSearchPromotion,
           let source = playback.playlistSource,
           source.itemIdentity(at: playbackSearchPromotion.selectedOrdinal)
               == .search(result.entryID) {
            playback.setPlaylistSource(
                source,
                playbackSearchSelectedOrdinal: playbackSearchPromotion.selectedOrdinal
            )
        }
        activePlaybackSource = .search
        let itemInLibrary = precheckedItemInLibrary ?? isCueInLibrary(result.entryID)
        currentPlaybackItemLeftLibrary = !itemInLibrary
        search.selectResult(result)
        if playback.playlistSource !== previousPlaylistSource {
            search.reclaimUnusedCueContent()
        }
        if itemInLibrary, playbackSearchPromotion == nil {
            updateSearchNavigationSnapshotForOpenedResult(result)
        } else {
            search.updateNavigationSnapshot(nil)
        }
        excerpt.selectedExcerpt = nil
        library.selectedLibraryVideo = nil
        refreshPlaybackChromeSnapshotForVideo(
            videoPath: result.videoPath,
            fallbackVideoName: result.videoName
        )
        completePlaybackOpen(
            itemInLibrary: itemInLibrary,
            videoPath: result.videoPath,
            subtitlePath: result.subtitlePath,
            startMilliseconds: result.startMilliseconds,
            emptyPlaylistFeedbackText: L("playback.hud.no_available_results"),
            probeFromSurface: probeContext.fromSurface,
            probeToSurface: "playback_search_cue",
            probeTrigger: "open_search_result",
            probeStartedAt: probeContext.startedAt
        ) { [weak self] in
            _ = self?.play(result, didPrepareTransition: true)
        }
    }

    func preparePlaybackKeyboardFocus(wasPlaybackPageVisible: Bool = false) {
        if workbenchLayout.isSearchFocused {
            workbenchLayout.clearSearchFocus()
        }
        if !wasPlaybackPageVisible {
            CueSeekerWindow.activeKeyWindow?.makeFirstResponder(nil)
        }
    }

    func revealCurrentVideoFile() {
        guard let currentPlaybackVideoPath else {
            return
        }

        library.revealFile(atPath: currentPlaybackVideoPath)
    }

    func revealCurrentSubtitleFile() {
        guard let subtitlePath = playback.currentPlaybackSubtitlePath else {
            return
        }

        library.revealFile(atPath: subtitlePath)
    }

    @discardableResult
    func play(
        _ result: SubtitleSearchResult,
        didPrepareTransition: Bool = false
    ) -> Bool {
        playCue(
            source: .search,
            videoPath: result.videoPath,
            subtitlePath: result.subtitlePath,
            subtitleFormat: result.subtitleFormat,
            startMilliseconds: result.startMilliseconds,
            endMilliseconds: result.endMilliseconds,
            didPrepareTransition: didPrepareTransition
        )
    }

    /// Executes shared cue playback (Search result or Excerpt) using either
    /// same-video seek reuse or a fresh `PlaybackRequest` open.
    @discardableResult
    func playCue(
        source: ActivePlaybackSource,
        videoPath: String,
        subtitlePath: String,
        subtitleFormat: SubtitleFormat,
        startMilliseconds: Int,
        endMilliseconds: Int,
        didPrepareTransition: Bool = false
    ) -> Bool {
        let sourceLabel: String
        switch source {
        case .search:
            sourceLabel = "search"
        case .excerpt:
            sourceLabel = "excerpt"
        case .library, .none:
            assertionFailure("playCue only supports .search or .excerpt")
            return false
        }

        playback.ensurePlayerInitialized()
        let canSeekOpenVideo = playback.canSeekInCurrentlyOpenVideo(forVideoPath: videoPath)
        let videoURL = URL.fromMediaPath(videoPath)
        let videoName = videoURL.lastPathComponent
        if !canSeekOpenVideo {
            let rawCodec = playback.resolvedOpenVideoPlaybackMetadata(forVideoPath: videoPath).codec
            let targetDecodeMode = playback.prepareDecodeModeForPlayback(
                videoPath: videoPath,
                codec: rawCodec
            )
            let codec = rawCodec ?? "unknown"
            AppLogger.shared.info(
                .playback,
                "Playback requested",
                details: "source=\(sourceLabel) video=\"\(videoName)\" codec=\(codec) start_ms=\(startMilliseconds) setting_mode=\(settings.playbackDecodeMode.rawValue) target_mode=\(targetDecodeMode.rawValue)"
            )
        } else {
            let activeMode = playback.player?.decodeMode ?? settings.playbackDecodeMode
            AppLogger.shared.info(
                .playback,
                "Playback requested",
                details: "source=\(sourceLabel) video=\"\(videoName)\" codec=reused start_ms=\(startMilliseconds) setting_mode=\(settings.playbackDecodeMode.rawValue) target_mode=\(activeMode.rawValue)"
            )
        }
        playback.beginCueAutoStopPlayback()
        saveCurrentLibraryPlaybackHistory()
        stopLibraryPlaybackHistoryTracking()
        activePlaybackSource = source
        playback.playbackSubtitle = nil
        if playback.playbackStatus != .opening {
            playback.playbackStatus = .opening
        }
        playback.clearError(on: .video)
        playback.clearError(on: .notInLibrary)
        if !didPrepareTransition {
            playback.preparePlaybackTransition(
                forVideoPath: videoPath,
                startMilliseconds: startMilliseconds,
                subtitleCues: [],
                resetsLoadingTimer: false
            )
        }

        do {
            let autoStopBoundary = playback.configureCueAutoStopBoundary(
                startMilliseconds: startMilliseconds,
                endMilliseconds: endMilliseconds
            )
            guard let player = playback.player else {
                throw PlaybackError.playbackPlayerUnavailable
            }

            let pausesAfterFirstFrame = playback.pausesOpeningAfterFirstFrame
            let subtitleURL = URL.fromMediaPath(subtitlePath)
            let generation: UInt
            if canSeekOpenVideo {
                let canReuseLoadedSubtitleSource = player.currentSubtitleURL == subtitleURL.standardizedMediaURL
                if canReuseLoadedSubtitleSource {
                    playback.clearError(on: .subtitle)
                    if let autoStopBoundary {
                        generation = try player.seek(
                            to: autoStopBoundary,
                            pauseAfterFirstFrame: pausesAfterFirstFrame
                        )
                    } else {
                        generation = try player.seek(
                            toMilliseconds: startMilliseconds,
                            pauseAfterFirstFrame: pausesAfterFirstFrame
                        )
                    }
                } else {
                    let subtitleSource = playback.loadablePlaybackSubtitleSource(
                        playback.playbackSubtitleSource(
                            forSubtitleFile: subtitleURL,
                            format: subtitleFormat,
                            videoPath: videoPath,
                            startingAtMilliseconds: startMilliseconds,
                            fallbackEndMilliseconds: endMilliseconds
                        )
                    )
                    if let autoStopBoundary {
                        generation = try player.seek(
                            to: autoStopBoundary,
                            subtitleSource: subtitleSource,
                            pauseAfterFirstFrame: pausesAfterFirstFrame
                        )
                    } else {
                        generation = try player.seek(
                            toMilliseconds: startMilliseconds,
                            subtitleSource: subtitleSource,
                            pauseAfterFirstFrame: pausesAfterFirstFrame
                        )
                    }
                }
            } else {
                let openMetadata = playback.resolvedOpenVideoPlaybackMetadata(forVideoPath: videoPath)
                let request = try PlaybackRequest(
                    videoURL: videoURL,
                    startMilliseconds: startMilliseconds,
                    autoStopAtMilliseconds: autoStopBoundary?.endMilliseconds,
                    subtitleSource: playback.loadablePlaybackSubtitleSource(
                        playback.playbackSubtitleSource(
                            forSubtitleFile: subtitleURL,
                            format: subtitleFormat,
                            videoPath: videoPath,
                            startingAtMilliseconds: startMilliseconds,
                            fallbackEndMilliseconds: endMilliseconds
                        )
                    ),
                    audioTrackIndex: openMetadata.defaultAudioTrackIndex,
                    expectedVideoSize: openMetadata.expectedVideoSize,
                    precheckedVideoFileExists: playback.precheckedPlaybackMediaAvailability?.videoExistence(
                        forMediaPath: videoURL.mediaPath
                    )
                )
                generation = try player.open(
                    request,
                    pauseAfterFirstFrame: pausesAfterFirstFrame
                )
            }

            playback.playbackViewModel?.bindPendingPresentation(to: generation)
            return true
        } catch {
            playback.handlePlaybackOpenFailure(
                error,
                videoPath: videoPath,
                cueStartMilliseconds: startMilliseconds
            )
            return false
        }
    }

    func stopPlayback() {
        playback.cancelHoldFreezeSession()
        let startedAt = DebugInteractionLatencyProbe.now()
        let wasPlayingOrExpanded = activePlaybackSource != .none || playback.isPlaybackSurfaceExpanded
        let stoppedVideoName = currentPlaybackVideoPath.map { URL.fromMediaPath($0).lastPathComponent }
        playback.cancelPendingPlaybackOpenTask()
        playback.invalidateCachedVideoPlaybackMetadata()
        playbackAwaitsLibraryReconcile = false
        _ = playback.dismissCommandPanel()
        playback.invalidatePlaybackSubtitleFocusForSourceReplacement()
        playback.clearPlaylistSource()
        playback.clearCueAutoStopPlayback()
        do {
            saveCurrentLibraryPlaybackHistoryForPlaybackClose()
            stopLibraryPlaybackHistoryTracking()
            playback.playbackFullscreenManager.exitFullscreen()
            playback.playbackViewModel?.cancelPendingPresentation()
            try playback.player?.stop()
            playback.playbackViewModel?.resetPresentationForStoppedPlayback()
            activePlaybackSource = .none
            currentPlaybackItemLeftLibrary = false
            search.selectResult(nil)
            library.selectedLibraryVideo = nil
            excerpt.selectedExcerpt = nil
            clearPlaybackChromeSnapshot()
            playback.isPlaybackSurfaceExpanded = false
            playback.playbackStatus = .idle
            if wasPlayingOrExpanded {
                AppLogger.shared.info(
                    .playback,
                    "Playback stopped",
                    fields: [("video", stoppedVideoName)]
                )
                DebugInteractionLatencyProbe.completeImmediateNavigation(
                    domain: "playback",
                    from: "playback",
                    to: currentWorkbenchDiagnosticLabel,
                    trigger: "stop_playback",
                    startedAt: startedAt
                )
            }
            switch workbenchLayout.currentRoute {
            case .excerpt, .excerptList:
                excerpt.refreshOnReappearanceIfNeeded()
            case .recent:
                excerpt.refreshOnReappearanceIfNeeded()
                refreshRecentOnReappearanceIfNeeded()
            case .library:
                library.refreshLibraryOnReappearanceIfNeeded()
            case .file:
                library.refreshFileOnReappearanceIfNeeded()
            case .search:
                refreshSearchOnReappearanceIfNeeded()
            case .libraryFolder, .fileFolder, .fileFiles:
                break
            }
            search.reclaimUnusedCueContent()
            playback.clearAllErrors()
        } catch {
            playback.showPlaybackError(error)
        }
    }
}
