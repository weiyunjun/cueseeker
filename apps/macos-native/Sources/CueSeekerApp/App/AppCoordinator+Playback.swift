import AppKit
import Foundation
import CueSeekerCore
import CueSeekerPlayback


@MainActor
extension AppCoordinator {
    func togglePlaybackFullscreenFromUser() {
        guard let player, let playbackViewModel = playback.playbackViewModel else {
            return
        }

        guard beginVideoSizeTransition() else {
            return
        }

        let enteringFullscreen = !playbackFullscreenManager.isFullscreen
        let started = playbackFullscreenManager.toggleFullscreen(
            player: player,
            onTransitionCompleted: { [weak self] in
                self?.endVideoSizeTransition()
            }
        )
        if !started {
            endVideoSizeTransition()
        } else {
            playbackViewModel.showFullscreenFeedback(enteringFullscreen: enteringFullscreen)
        }
    }

    func exitPlaybackFullscreenFromUser() {
        guard playbackFullscreenManager.isFullscreen else {
            return
        }

        guard beginVideoSizeTransition() else {
            return
        }

        let started = playbackFullscreenManager.exitFullscreen(
            fromUser: true,
            onTransitionCompleted: { [weak self] in
                self?.endVideoSizeTransition()
            }
        )
        if !started {
            endVideoSizeTransition()
        } else {
            playback.playbackViewModel?.showFullscreenFeedback(enteringFullscreen: false)
        }
    }

    /// The window is entering a system fullscreen the page did not ask for —
    /// the zoom button's tiling menu. On the playback page that is playback's
    /// fullscreen from here on: same gate, same feedback, and F, Escape, the
    /// player's button and the zoom button all mean "leave".
    func windowWillEnterSystemFullscreen(_ window: NSWindow) {
        guard isPlaybackPageVisible, playbackFullscreenManager.state == .windowed else {
            return
        }

        let gated = beginVideoSizeTransition()
        let adopted = playbackFullscreenManager.adoptSystemFullscreen(
            window: window,
            entering: true,
            onTransitionCompleted: gated ? { [weak self] in self?.endVideoSizeTransition() } : nil
        )
        guard adopted else {
            if gated {
                endVideoSizeTransition()
            }
            return
        }
        playback.playbackViewModel?.showFullscreenFeedback(enteringFullscreen: true)
    }

    /// The playback page appeared in a window that is already fullscreen —
    /// the Workbench entered it first. The page shows its fullscreen
    /// presentation; the Workbench gets its fullscreen back when the page
    /// closes.
    func playbackPageDidAppear() {
        guard let window = player?.renderView.window
            ?? NSApplication.shared.keyWindow
            ?? NSApplication.shared.mainWindow,
              window.styleMask.contains(.fullScreen)
        else {
            return
        }
        playbackFullscreenManager.adoptSystemFullscreen(window: window, entering: false)
    }

    func minimizePlaybackWindowFromUser() {
        // Minimize is windowed-only (the custom top bar is hidden in
        // fullscreen, which has no minimize affordance), so just miniaturize
        // the window to the Dock.
        let window = player?.renderView.window
            ?? NSApplication.shared.keyWindow
            ?? NSApplication.shared.mainWindow
        window?.miniaturize(nil)
    }

    func beginVideoSizeTransition(durationNanoseconds: UInt64) -> Bool {
        beginVideoSizeTransition(duration: TimeInterval(durationNanoseconds) / 1_000_000_000)
    }

    func beginVideoSizeTransition(duration: TimeInterval) -> Bool {
        guard beginVideoSizeTransition() else {
            return false
        }

        completeVideoSizeTransition(after: duration)
        return true
    }

    func beginVideoSizeTransition() -> Bool {
        guard workbenchLayout.beginVideoSizeTransition() else {
            return false
        }

        videoSizeTransitionTask?.cancel()
        return true
    }

    func completeVideoSizeTransition(after duration: TimeInterval?) {
        let duration = max(0, duration ?? 0)
        guard duration > 0 else {
            endVideoSizeTransition()
            return
        }

        videoSizeTransitionTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            guard !Task.isCancelled else {
                return
            }

            await MainActor.run {
                self?.endVideoSizeTransition()
            }
        }
    }

    func endVideoSizeTransition() {
        workbenchLayout.endVideoSizeTransition()
        videoSizeTransitionTask = nil
    }

    static func animationResizeDuration(
        for window: NSWindow,
        targetFrame: NSRect
    ) -> TimeInterval {
        max(0, window.animationResizeTime(targetFrame))
    }

    func ensurePlayerInitialized() {
        guard player == nil else { return }
        let player = PlaybackPlayer()
        player.decodeMode = settings.playbackDecodeMode
        player.srtSubtitleStyle = settings.srtSubtitleStyle
        self.player = player
        playback.playbackViewModel = PlaybackViewModel(
            player: player,
            initialVolume: Self.loadPlaybackVolume(from: userDefaults),
            initialLastNonzeroVolume: Self.loadPlaybackLastNonzeroVolume(from: userDefaults),
            initialPlaybackSpeed: Self.loadPlaybackSpeed(from: userDefaults),
            initialSubtitlesVisible: userDefaults.bool(forKey: Self.playbackSubtitlesVisibleKey),
            onVolumeChanged: { [weak self] volume in
                self?.userDefaults.set(volume, forKey: Self.playbackVolumeKey)
            },
            onLastNonzeroVolumeChanged: { [weak self] volume in
                self?.userDefaults.set(volume, forKey: Self.playbackLastNonzeroVolumeKey)
            },
            onPlaybackSpeedChanged: { [weak self] speed in
                self?.userDefaults.set(speed, forKey: Self.playbackSpeedKey)
            },
            onSubtitlesVisibleChanged: { [weak self] isVisible in
                self?.userDefaults.set(isVisible, forKey: Self.playbackSubtitlesVisibleKey)
            },
            onPlaybackTimeUpdated: { [weak self] currentTime, duration in
                self?.handlePlaybackTimeUpdated(
                    currentTime: currentTime,
                    duration: duration
                )
            },
            onPlaybackFinished: { [weak self] in
                self?.handlePlaybackFinishedNaturally()
            },
            onAutoStopBoundaryReached: { [weak self] endMilliseconds in
                self?.handleCueAutoStopBoundaryReached(endMilliseconds: endMilliseconds)
            },
            onSeekInteractionBegan: { [weak self] in
                self?.handleCueAutoPauseSeekInteractionBegan()
            },
            onSeekCommitted: { [weak self] milliseconds in
                self?.handleCueAutoPauseSeekCommitted(toMilliseconds: milliseconds)
            },
            onPresentationCommitted: { [weak self] isPlaying in
                guard let self, self.hasPlaybackSelection else {
                    return
                }
                self.playback.playbackStatus = isPlaying ? .playing : .paused
            },
            onSubtitleSourceLoadFailure: { [weak self] url in
                self?.handleSubtitleSourceLoadFailure(url)
            },
            onVideoOpenFailure: { [weak self] url, error in
                self?.handleAsyncPlaybackOpenFailure(url: url, error: error)
            }
        )
    }

    func preparePlaybackTransition(
        forVideoPath videoPath: String,
        startMilliseconds: Int,
        subtitleCues: [PlaybackSubtitleCue]? = nil,
        resetsLoadingTimer: Bool = true
    ) {
        let targetTime = Double(max(0, startMilliseconds)) / 1_000
        if canSeekInCurrentlyOpenVideo(forVideoPath: videoPath) {
            playback.playbackViewModel?.preparePresentationTransition(
                to: targetTime,
                subtitleCues: subtitleCues,
                resetsLoadingTimer: resetsLoadingTimer
            )
        } else {
            playback.playbackViewModel?.prepareNewVideoOpening(
                to: targetTime,
                subtitleCues: subtitleCues,
                resetsLoadingTimer: resetsLoadingTimer
            )
        }
    }

    func cancelPendingPlaybackOpenTask() {
        playbackOpenGeneration &+= 1
        playbackOpenTask?.cancel()
        playbackOpenTask = nil
    }

    func schedulePlaybackOpen(
        videoPath: String,
        subtitlePath: String?,
        action: @escaping @MainActor () -> Void
    ) {
        cancelPendingPlaybackOpenTask()
        let generation = playbackOpenGeneration
        let videoURL = URL.fromMediaPath(videoPath)
        let subtitleURL = subtitlePath.map(URL.fromMediaPath)
        let hasRemoteMedia = videoURL.isRemoteMediaURL || (subtitleURL?.isRemoteMediaURL == true)
        let isLibraryOpen: Bool
        if case .library = activePlaybackSource {
            isLibraryOpen = true
        } else {
            isLibraryOpen = false
        }
        let canSeekOpenVideo = !isLibraryOpen && canSeekInCurrentlyOpenVideo(forVideoPath: videoPath)
        let canReuseLoadedSubtitle = canSeekOpenVideo
            && (subtitleURL.map { player?.currentSubtitleURL == $0.standardizedMediaURL } ?? true)
        let needsVideoFileProbe = !canSeekOpenVideo && videoURL.isFileURL
        let needsSubtitleFileProbe = !canReuseLoadedSubtitle && (subtitleURL?.isFileURL == true)
        let needsBackgroundProbe = hasRemoteMedia || needsVideoFileProbe || needsSubtitleFileProbe

        playbackOpenTask = Task { @MainActor [weak self] in
            let precheckedAvailability: PrecheckedPlaybackMediaAvailability?
            if needsBackgroundProbe {
                if hasRemoteMedia {
                    await withCheckedContinuation { continuation in
                        DispatchQueue.main.async {
                            continuation.resume()
                        }
                    }
                    guard !Task.isCancelled,
                          let self,
                          self.playbackOpenGeneration == generation
                    else {
                        return
                    }
                }
                let videoMediaPath = videoURL.mediaPath
                let subtitleMediaPath = subtitleURL?.mediaPath
                precheckedAvailability = await Task.detached(priority: .userInitiated) {
                    var availability = PrecheckedPlaybackMediaAvailability(
                        videoMediaPath: videoMediaPath,
                        subtitleMediaPath: subtitleMediaPath
                    )
                    if let subtitleURL {
                        if subtitleURL.isRemoteMediaURL {
                            availability.isSubtitleReadable = WebDAVSubtitleCache.shared.ensureSubtitleAvailable(for: subtitleURL)
                        } else if needsSubtitleFileProbe {
                            availability.isSubtitleReadable = FileManager.default.isReadableFile(atPath: subtitleURL.path)
                        }
                    }
                    if videoURL.isRemoteMediaURL {
                        _ = RemoteMediaRouter.shared.resolvePlayableInput(for: videoURL)
                    } else if needsVideoFileProbe {
                        availability.videoExists = FileManager.default.fileExists(atPath: videoURL.path)
                    }
                    return availability
                }.value
            } else {
                precheckedAvailability = nil
                await Task.yield()
            }
            guard !Task.isCancelled,
                  let self,
                  self.playbackOpenGeneration == generation
            else {
                return
            }
            self.playbackOpenTask = nil
            self.precheckedPlaybackMediaAvailability = precheckedAvailability
            defer {
                self.precheckedPlaybackMediaAvailability = nil
            }
            action()
        }
    }

    func handleAsyncPlaybackOpenFailure(url: URL, error: Error) {
        guard let currentPath = currentPlaybackVideoPath,
              URL.fromMediaPath(currentPath).mediaPath == url.mediaPath
        else {
            return
        }
        let cueStartMilliseconds = search.selectedSearchResult?.startMilliseconds
            ?? excerpt.selectedExcerpt?.startMilliseconds
        handlePlaybackOpenFailure(
            error,
            videoPath: currentPath,
            cueStartMilliseconds: cueStartMilliseconds
        )
    }

    /// Loads the subtitle as its own step, apart from the video: a file that
    /// cannot be read is not shown, nothing stands in for it (the ASS segment
    /// cache included), and it becomes the banner's subtitle line. Loading a
    /// subtitle replaces the one before, so the old line goes first. See
    /// `docs/human/requirements/20260921-Bug-Missing Files Treated As Missing
    /// Database Records.md`.
    func loadablePlaybackSubtitleSource(
        _ source: PlaybackSubtitleSource?
    ) -> PlaybackSubtitleSource? {
        playback.clearError(on: .subtitle)
        guard let source else {
            return nil
        }
        let isReadable: Bool
        if let prechecked = precheckedPlaybackMediaAvailability?.subtitleReadability(forMediaPath: source.url.mediaPath) {
            isReadable = prechecked
        } else if source.url.isRemoteMediaURL {
            isReadable = WebDAVSubtitleCache.shared.ensureSubtitleAvailable(for: source.url)
        } else {
            isReadable = FileManager.default.isReadableFile(atPath: source.url.path)
        }
        guard isReadable else {
            showSubtitleLoadError(path: source.url.mediaPath)
            return nil
        }
        return source
    }

    /// A subtitle the renderer could not read after all. A failure that arrives
    /// once the subtitle has been replaced belongs to nothing on screen.
    func handleSubtitleSourceLoadFailure(_ url: URL) {
        let failedPath = url.mediaPath
        guard let currentPath = currentPlaybackSubtitlePath,
              URL.fromMediaPath(currentPath).mediaPath == failedPath
        else {
            return
        }
        showSubtitleLoadError(path: failedPath)
    }

    private func showSubtitleLoadError(path: String) {
        let subtitleName = URL.fromMediaPath(path).lastPathComponent
        AppLogger.shared.warn(
            .playback,
            "Subtitle load failed",
            details: "subtitle=\"\(subtitleName)\""
        )
        playback.showError(L("playback.error.subtitle_load_failed", path), on: .subtitle)
    }

    /// A video that cannot be opened is still the current video: the title,
    /// the Playback Overlay, the playlist and the neighbouring videos follow
    /// the database as before. Only the player is emptied, so the previous
    /// video does not play on, and every control stays usable with nothing to
    /// act on. `cueStartMilliseconds` keeps Repeat available for a cue.
    func handlePlaybackOpenFailure(
        _ error: Error,
        videoPath: String,
        cueStartMilliseconds: Int? = nil
    ) {
        let videoName = URL.fromMediaPath(videoPath).lastPathComponent
        AppLogger.shared.error(
            .playback,
            "Playback open failed",
            details: "video=\"\(videoName)\" error=\"\(Self.errorMessage(for: error))\""
        )
        stopLibraryPlaybackHistoryTracking()
        try? player?.stop()
        playback.playbackViewModel?.resetPresentationForStoppedPlayback()
        playback.playbackStatus = .loadFailed
        playback.showError(L("playback.error.video_load_failed", videoPath), on: .video)
    }

    /// A player failure other than loading a file shows on the video line and
    /// blocks nothing.
    func showPlaybackError(_ error: Error) {
        AppLogger.shared.error(
            .playback,
            "Playback error",
            details: "error=\"\(Self.errorMessage(for: error))\""
        )
        playback.showError(
            L("playback.error.playback_failed", Self.errorMessage(for: error)),
            on: .video
        )
    }

    func handlePlaybackTimeUpdated(currentTime: Double, duration: Double) {
        markCurrentLibraryPlaybackCompletedIfNeeded(
            currentTime: currentTime,
            duration: duration
        )
    }

    func preparePlaybackOpenContext(
        savesCurrentPlaybackHistory: Bool = true,
        forcesKeyboardFocusClear: Bool = false
    ) -> (startedAt: UInt64, fromSurface: String) {
        let startedAt = DebugInteractionLatencyProbe.now()
        let wasPlaybackPageVisible = isPlaybackPageVisible
        let fromSurface = wasPlaybackPageVisible ? "playback" : currentWorkbenchDiagnosticLabel
        ensurePlayerInitialized()
        clearCueAutoStopPlayback()
        invalidatePlaybackSubtitleFocusForSourceReplacement()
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
        cancelPendingPlaybackOpenTask()
        playback.clearPlaylistPosition()
        playback.playbackStatus = .loadFailed
        try? player?.stop()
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
            playback.clearError(on: .notInLibrary)
            preparePlaybackTransition(
                forVideoPath: videoPath,
                startMilliseconds: startMilliseconds,
                subtitleCues: [],
                resetsLoadingTimer: true
            )
            schedulePlaybackOpen(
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
            playback.setPlaylistSource(playlistSourceOverride)
            if case .cue = playlistSourceOverride.origin {
                _ = playback.setPlaylistPosition(
                    itemIdentity: .search(result.entryID),
                    ordinal: 0
                )
            }
            precheckedItemInLibrary = nil
        } else if let playbackSearchPromotion,
                  let source = playback.playlistSource,
                  !search.hasMutatedSinceSearchSnapshot,
                  source.itemIdentity(at: playbackSearchPromotion.selectedOrdinal)
                      == .search(result.entryID) {
            // Reuse existing unmutated search playlist source without rebuilding.
            precheckedItemInLibrary = nil
        } else {
            precheckedItemInLibrary = synchronizeSearchAndPlaylistOnPlayback(seed: result)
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
        refreshPlaybackChromeSnapshot(
            displayTitle: playbackDisplayTitle(
                for: result,
                providedDisplayTitle: displayTitle
            )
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

    /// Seeks the current playback to an absolute timestamp through the shared
    /// playback command model. Used by the overlay-panel Subtitles rows. It
    /// must not touch the native render/seek core; `PlaybackViewModel.seek`
    /// already owns that dispatch.
    func seekCurrentPlayback(toMilliseconds milliseconds: Int) {
        guard let playbackViewModel = playback.playbackViewModel else {
            return
        }

        playbackViewModel.seek(to: Double(max(0, milliseconds)) / 1_000)
    }

    func revealCurrentVideoFile() {
        guard let currentPlaybackVideoPath else {
            return
        }

        revealFile(atPath: currentPlaybackVideoPath)
    }

    func revealCurrentSubtitleFile() {
        guard let currentPlaybackSubtitlePath else {
            return
        }

        revealFile(atPath: currentPlaybackSubtitlePath)
    }

    func resolveInitialDecodeMode(
        forVideoPath videoPath: String,
        codec preloadedCodec: String? = nil
    ) -> PlaybackDecodeMode {
        let configuredMode = settings.playbackDecodeMode
        guard configuredMode != .software else {
            return .software
        }

        // Gate 1: Check database indexed metadata for known codec hardware capability
        if let codec = preloadedCodec ?? resolvedOpenVideoPlaybackMetadata(forVideoPath: videoPath).codec,
           !PlaybackHardwareCapabilities.isHardwareDecodeSupported(forCodec: codec) {
            AppLogger.shared.warn(
                .playback,
                "Hardware decode unsupported for codec, routing to software decode",
                details: "codec=\(codec) video=\"\(URL.fromMediaPath(videoPath).lastPathComponent)\""
            )
            return .software
        }

        return configuredMode
    }

    @discardableResult
    func prepareDecodeModeForPlayback(
        videoPath: String,
        codec preloadedCodec: String? = nil
    ) -> PlaybackDecodeMode {
        let targetMode = resolveInitialDecodeMode(
            forVideoPath: videoPath,
            codec: preloadedCodec
        )
        player?.decodeMode = targetMode
        return targetMode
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

        ensurePlayerInitialized()
        let canSeekOpenVideo = canSeekInCurrentlyOpenVideo(forVideoPath: videoPath)
        let videoURL = URL.fromMediaPath(videoPath)
        let videoName = videoURL.lastPathComponent
        if !canSeekOpenVideo {
            let rawCodec = resolvedOpenVideoPlaybackMetadata(forVideoPath: videoPath).codec
            let targetDecodeMode = prepareDecodeModeForPlayback(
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
            let activeMode = player?.decodeMode ?? settings.playbackDecodeMode
            AppLogger.shared.info(
                .playback,
                "Playback requested",
                details: "source=\(sourceLabel) video=\"\(videoName)\" codec=reused start_ms=\(startMilliseconds) setting_mode=\(settings.playbackDecodeMode.rawValue) target_mode=\(activeMode.rawValue)"
            )
        }
        beginCueAutoStopPlayback()
        saveCurrentLibraryPlaybackHistory()
        stopLibraryPlaybackHistoryTracking()
        activePlaybackSource = source
        playbackSubtitle = nil
        if playback.playbackStatus != .opening {
            playback.playbackStatus = .opening
        }
        playback.clearError(on: .video)
        playback.clearError(on: .notInLibrary)
        if !didPrepareTransition {
            preparePlaybackTransition(
                forVideoPath: videoPath,
                startMilliseconds: startMilliseconds,
                subtitleCues: [],
                resetsLoadingTimer: false
            )
        }

        do {
            let autoStopBoundary = configureCueAutoStopBoundary(
                startMilliseconds: startMilliseconds,
                endMilliseconds: endMilliseconds
            )
            guard let player else {
                throw PlaybackError.playbackPlayerUnavailable
            }

            let subtitleURL = URL.fromMediaPath(subtitlePath)
            let generation: UInt
            if canSeekOpenVideo {
                let canReuseLoadedSubtitleSource = player.currentSubtitleURL == subtitleURL.standardizedMediaURL
                if canReuseLoadedSubtitleSource {
                    playback.clearError(on: .subtitle)
                    if let autoStopBoundary {
                        generation = try player.seek(to: autoStopBoundary)
                    } else {
                        generation = try player.seek(toMilliseconds: startMilliseconds)
                    }
                } else {
                    let subtitleSource = loadablePlaybackSubtitleSource(
                        playbackSubtitleSource(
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
                            subtitleSource: subtitleSource
                        )
                    } else {
                        generation = try player.seek(
                            toMilliseconds: startMilliseconds,
                            subtitleSource: subtitleSource
                        )
                    }
                }
            } else {
                let openMetadata = resolvedOpenVideoPlaybackMetadata(forVideoPath: videoPath)
                let request = try PlaybackRequest(
                    videoURL: videoURL,
                    startMilliseconds: startMilliseconds,
                    autoStopAtMilliseconds: autoStopBoundary?.endMilliseconds,
                    subtitleSource: loadablePlaybackSubtitleSource(
                        playbackSubtitleSource(
                            forSubtitleFile: subtitleURL,
                            format: subtitleFormat,
                            videoPath: videoPath,
                            startingAtMilliseconds: startMilliseconds,
                            fallbackEndMilliseconds: endMilliseconds
                        )
                    ),
                    audioTrackIndex: openMetadata.defaultAudioTrackIndex,
                    expectedVideoSize: openMetadata.expectedVideoSize,
                    precheckedVideoFileExists: precheckedPlaybackMediaAvailability?.videoExistence(
                        forMediaPath: videoURL.mediaPath
                    )
                )
                generation = try player.open(request)
            }

            playback.playbackViewModel?.bindPendingPresentation(to: generation)
            return true
        } catch {
            handlePlaybackOpenFailure(
                error,
                videoPath: videoPath,
                cueStartMilliseconds: startMilliseconds
            )
            return false
        }
    }


    func stopPlayback() {
        let startedAt = DebugInteractionLatencyProbe.now()
        let wasPlayingOrExpanded = activePlaybackSource != .none || playback.isPlaybackSurfaceExpanded
        let stoppedVideoName = currentPlaybackVideoPath.map { URL.fromMediaPath($0).lastPathComponent }
        cancelPendingPlaybackOpenTask()
        invalidateCachedVideoPlaybackMetadata()
        playbackAwaitsLibraryReconcile = false
        _ = playback.dismissCommandPanel()
        invalidatePlaybackSubtitleFocusForSourceReplacement()
        playback.clearPlaylistSource()
        clearCueAutoStopPlayback()
        do {
            saveCurrentLibraryPlaybackHistoryForPlaybackClose()
            stopLibraryPlaybackHistoryTracking()
            playbackFullscreenManager.exitFullscreen()
            playback.playbackViewModel?.cancelPendingPresentation()
            try player?.stop()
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
                refreshExcerptOnReappearanceIfNeeded()
            case .recent:
                refreshExcerptOnReappearanceIfNeeded()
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
            showPlaybackError(error)
        }
    }

    func revealFile(atPath path: String) {
        guard !path.isRemoteMediaPath else {
            toast.show(LibraryToastRequest.remoteFolderOpenUnsupported)
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([
            URL(fileURLWithPath: path)
        ])
    }

    func playbackSubtitleSource(
        forSubtitleFile subtitleURL: URL,
        format: SubtitleFormat,
        videoPath: String,
        startingAtMilliseconds startMilliseconds: Int,
        fallbackEndMilliseconds: Int,
        includesPreparationTimeWindow: Bool = true
    ) -> PlaybackSubtitleSource? {
        let playbackFormat: PlaybackSubtitleSourceFormat
        switch format {
        case .srt, .vtt:
            playbackFormat = .srt
        case .ass, .ssa:
            playbackFormat = .ass
        }

        let videoURL = URL.fromMediaPath(videoPath)
        let preparationTimeWindow = includesPreparationTimeWindow
            ? playbackSubtitleTimeWindow(
                forSubtitleFile: subtitleURL,
                startingAtMilliseconds: startMilliseconds,
                fallbackEndMilliseconds: fallbackEndMilliseconds
            )
            : PlaybackSubtitleTimeWindow(
                startMilliseconds: startMilliseconds,
                endMilliseconds: fallbackEndMilliseconds
            )

        return PlaybackSubtitleSource(
            url: subtitleURL,
            format: playbackFormat,
            matchedVideoURL: videoURL,
            initialTimestampMilliseconds: startMilliseconds,
            preparationTimeWindow: preparationTimeWindow,
            renderCacheProvider: playbackSubtitleRenderCacheReader
        )
    }

    func playbackSubtitleTimeWindow(for result: SubtitleSearchResult) -> PlaybackSubtitleTimeWindow {
        playbackSubtitleTimeWindow(
            forSubtitleFile: URL.fromMediaPath(result.subtitlePath),
            startingAtMilliseconds: result.startMilliseconds,
            fallbackEndMilliseconds: result.endMilliseconds
        )
    }

    func playbackSubtitleTimeWindow(
        forSubtitleFile subtitleFile: URL,
        startingAtMilliseconds startMilliseconds: Int,
        fallbackEndMilliseconds: Int
    ) -> PlaybackSubtitleTimeWindow {
        let fallback = PlaybackSubtitleTimeWindow(
            startMilliseconds: startMilliseconds,
            endMilliseconds: fallbackEndMilliseconds
        )

        guard let playbackSubtitleDatabase else {
            return fallback
        }

        do {
            let timings = try playbackSubtitleDatabase.cueTimings(
                forSubtitleFile: subtitleFile,
                startingAtMilliseconds: startMilliseconds,
                limit: Self.assSubtitlePreparationCueLimit
            )

            guard !timings.isEmpty else {
                return fallback
            }

            let startMilliseconds = min(
                fallback.startMilliseconds,
                timings.map(\.startMilliseconds).min() ?? fallback.startMilliseconds
            )
            let endMilliseconds = max(
                fallback.endMilliseconds,
                timings.map(\.endMilliseconds).max() ?? fallback.endMilliseconds
            )

            return PlaybackSubtitleTimeWindow(
                startMilliseconds: startMilliseconds,
                endMilliseconds: endMilliseconds
            )
        } catch {
            AppLogger.shared.warn(
                .playback,
                "Failed to load ASS subtitle preparation window",
                details: "error=\"\(error.localizedDescription)\""
            )
            return fallback
        }
    }

    static func loadPlaybackVolume(from userDefaults: UserDefaults) -> Double {
        clampedPlaybackVolume(
            userDefaults.double(forKey: playbackVolumeKey),
            fallback: 100
        )
    }

    static func loadPlaybackLastNonzeroVolume(from userDefaults: UserDefaults) -> Double {
        let volume = clampedPlaybackVolume(
            userDefaults.double(forKey: playbackLastNonzeroVolumeKey),
            fallback: 100
        )

        return volume > 0 ? volume : 100
    }

    static func loadPlaybackSpeed(from userDefaults: UserDefaults) -> Double {
        let speed = userDefaults.double(forKey: playbackSpeedKey)
        guard speed.isFinite else {
            return 1.0
        }

        return min(
            max(speed, PlaybackViewModel.minimumPlaybackSpeed),
            PlaybackViewModel.maximumPlaybackSpeed
        )
    }

    static func clampedPlaybackVolume(_ volume: Double, fallback: Double) -> Double {
        guard volume.isFinite else {
            return fallback
        }

        return min(max(volume, 0), 100)
    }

}
