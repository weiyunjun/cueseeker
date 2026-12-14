import AppKit
import CoreGraphics
import CueSeekerCore
import CueSeekerPlayback
import Foundation

@MainActor
extension PlaybackStore {
    private var fallbackPlaybackItemInfo: (subtitlePath: String, subtitleFileID: Int64?, subtitleFormat: SubtitleFormat)? {
        guard let coordinator else {
            return nil
        }
        if let item = coordinator.library.selectedLibraryVideo {
            return (item.subtitlePath, item.subtitleFileID, item.subtitleFormat)
        }
        if let item = coordinator.search.selectedSearchResult {
            return (item.subtitlePath, item.subtitleFileID, item.subtitleFormat)
        }
        if let item = coordinator.excerpt.selectedExcerpt {
            return (item.subtitlePath, item.subtitleFileID, item.subtitleFormat)
        }
        return nil
    }

    var hasPlaybackSelection: Bool {
        currentPlaybackVideoPath != nil
    }

    var isPlaybackPageVisible: Bool {
        hasPlaybackSelection && isPlaybackSurfaceExpanded
    }

    var currentPlaybackVideoPath: String? {
        coordinator?.currentPlaybackVideoPath
    }

    var currentPlaybackSubtitlePath: String? {
        playbackSubtitle?.subtitlePath ?? fallbackPlaybackItemInfo?.subtitlePath
    }

    var currentPlaybackSubtitleFileID: Int64? {
        playbackSubtitle?.subtitleFileID ?? fallbackPlaybackItemInfo?.subtitleFileID
    }

    var currentPlaybackSubtitleFormat: SubtitleFormat? {
        playbackSubtitle?.format ?? fallbackPlaybackItemInfo?.subtitleFormat
    }

    var isPlaybackFullscreenToggleDisabled: Bool {
        currentPlaybackVideoPath == nil
            || (workbenchLayout?.isVideoSizeTransitionInProgress ?? false)
            || playbackFullscreenManager.isTransitioning
    }

    // MARK: - Open Metadata & Audio Track Menu

    func invalidateCachedVideoPlaybackMetadata() {
        cachedVideoPlaybackMetadataByMediaPath.removeAll(keepingCapacity: true)
    }

    private func synchronizeCachedVideoPlaybackMetadataRevision() {
        let currentRevision = coordinator?.search.indexedCueDataRevision ?? 0
        guard cachedVideoPlaybackMetadataRevision != currentRevision else {
            return
        }
        cachedVideoPlaybackMetadataRevision = currentRevision
        cachedVideoPlaybackMetadataByMediaPath.removeAll(keepingCapacity: true)
    }

    func resolvedOpenVideoPlaybackMetadata(
        forVideoPath videoPath: String
    ) -> (codec: String?, defaultAudioTrackIndex: Int, expectedVideoSize: CGSize?) {
        let mediaPath = URL.fromMediaPath(videoPath).mediaPath
        synchronizeCachedVideoPlaybackMetadataRevision()
        if let cached = cachedVideoPlaybackMetadataByMediaPath[mediaPath],
           cached.hasLoadedCodecAndAudioTrack {
            return (cached.codec, cached.defaultAudioTrackIndex, cached.expectedVideoSize)
        }
        let openMetadata = libraryDatabase?.videoPlaybackOpenMetadata(forVideoPath: videoPath)
        let codec = openMetadata?.codec
        let expectedVideoSize: CGSize?
        if let width = openMetadata?.videoWidth,
           let height = openMetadata?.videoHeight,
           width > 0,
           height > 0 {
            expectedVideoSize = CGSize(width: width, height: height)
        } else {
            expectedVideoSize = nil
        }
        let defaultAudioTrackIndex = recordedAudioTracks(forVideoPath: videoPath)?.defaultIndex ?? 0
        if libraryDatabase != nil {
            var entry = cachedVideoPlaybackMetadataByMediaPath[mediaPath]
                ?? CachedVideoPlaybackMetadata(
                    codec: codec,
                    defaultAudioTrackIndex: defaultAudioTrackIndex,
                    expectedVideoSize: expectedVideoSize
                )
            entry.codec = codec
            entry.defaultAudioTrackIndex = defaultAudioTrackIndex
            entry.expectedVideoSize = expectedVideoSize
            entry.hasLoadedCodecAndAudioTrack = true
            cachedVideoPlaybackMetadataByMediaPath[mediaPath] = entry
        }
        return (codec, defaultAudioTrackIndex, expectedVideoSize)
    }

    /// The video's default audio track as set, counted from 0. The player
    /// falls back to the first track when the file does not have it.
    func defaultAudioTrackIndex(forVideoPath videoPath: String) -> Int {
        resolvedOpenVideoPlaybackMetadata(forVideoPath: videoPath).defaultAudioTrackIndex
    }

    func canSeekInCurrentlyOpenVideo(forVideoPath videoPath: String) -> Bool {
        guard playbackViewModel?.isOpeningNewVideo != true,
              let player,
              player.currentVideoURL?.mediaPath == URL.fromMediaPath(videoPath).mediaPath
        else {
            return false
        }
        let metadata = resolvedOpenVideoPlaybackMetadata(forVideoPath: videoPath)
        let targetDecodeMode = resolveInitialDecodeMode(
            forVideoPath: videoPath,
            codec: metadata.codec
        )
        guard player.activeDecodeMode == targetDecodeMode else {
            return false
        }
        return player.currentAudioTrackIndex.map { $0 == metadata.defaultAudioTrackIndex } ?? true
    }

    /// Whether opening an item can stay in the video already open and only
    /// seek: it is the same video, already playing the audio track the item
    /// opens on. Any other track reopens the video, so every item opened comes
    /// back to the default audio track.
    func canSeekInOpenVideo(for request: PlaybackRequest) -> Bool {
        guard let player,
              player.currentVideoURL?.mediaPath == request.videoURL.mediaPath
        else {
            return false
        }
        guard player.activeDecodeMode == player.decodeMode else {
            AppLogger.shared.debug(
                .playback,
                "Reopening playback session due to decode mode mismatch",
                details: "active=\(player.activeDecodeMode.rawValue) target=\(player.decodeMode.rawValue)"
            )
            return false
        }
        return player.currentAudioTrackIndex.map { $0 == request.audioTrackIndex } ?? true
    }

    func togglePlaybackMoreMenu() {
        let startedAt = ProcessInfo.processInfo.systemUptime
        guard moreMenu == nil else {
            closeMoreMenu()
            return
        }
        // The lists are the database's for the current video, which a video
        // that failed to load still is; with nothing playing, the track it
        // would open on stands as the current one.
        guard let videoPath = currentPlaybackVideoPath else {
            return
        }
        let recorded = recordedAudioTracks(forVideoPath: videoPath)
        let tracks = recorded?.tracks ?? []
        let currentIndex = player?.currentAudioTrackIndex
            .flatMap { tracks.indices.contains($0) ? $0 : nil }
            ?? recorded?.effectiveDefaultIndex ?? 0
        DebugInteractionLatencyProbe.markMenuTriggerContext(
            menuID: "player_more_menu",
            trigger: "chrome_more_button",
            startedAt: startedAt,
            measureMs: 0
        )
        openMoreMenu(
            PlaybackMoreMenu(
                audioTrackNames: tracks.enumerated().map { index, track in
                    PlaybackAudioTrackName.name(for: track, at: index)
                },
                checkedIndex: currentIndex
            )
        )
    }

    /// Switches this playback's audio track. The track already playing is
    /// left alone.
    func selectPlaybackAudioTrack(_ index: Int) {
        // A video that failed to load has no track to switch.
        guard let player,
              playbackStatus != .loadFailed,
              player.currentAudioTrackIndex != index
        else {
            return
        }
        do {
            try player.selectAudioTrack(at: index)
            AppLogger.shared.info(
                .playback,
                "Audio track switched",
                details: "video=\"\(player.currentVideoURL?.lastPathComponent ?? "none")\" track_index=\(index)"
            )
        } catch {
            showPlaybackError(error)
        }
    }

    private func recordedAudioTracks(forVideoPath videoPath: String) -> VideoAudioTracks? {
        guard let database = libraryDatabase else {
            return nil
        }
        do {
            return try database.videoAudioTracks(
                forVideoFile: URL.fromMediaPath(videoPath)
            )
        } catch {
            AppLogger.shared.warn(
                .database,
                "Failed to load video audio tracks",
                details: "error=\"\(error.localizedDescription)\""
            )
            return nil
        }
    }

    // MARK: - Subtitles, Source Assembly & Decode Mode

    /// The video's default subtitle as it takes effect, which a Library open
    /// plays.
    func defaultPlaybackSubtitle(forVideoPath videoPath: String) -> VideoSubtitle? {
        recordedSubtitles(forVideoPath: videoPath)?.effectiveDefault
    }

    func togglePlaybackSubtitleMenu() {
        let startedAt = ProcessInfo.processInfo.systemUptime
        guard subtitleMenu == nil else {
            closeSubtitleMenu()
            return
        }
        guard let videoPath = currentPlaybackVideoPath else {
            return
        }
        let subtitles = recordedSubtitles(forVideoPath: videoPath)?.subtitles ?? []
        DebugInteractionLatencyProbe.markMenuTriggerContext(
            menuID: "player_subtitle_menu",
            trigger: "chrome_subtitle_button",
            startedAt: startedAt,
            measureMs: 0
        )
        openSubtitleMenu(
            PlaybackSubtitleMenu(
                videoPath: videoPath,
                records: subtitles,
                currentSubtitleID: currentPlaybackSubtitleFileID,
                areSubtitlesVisible: playbackViewModel?.areSubtitlesVisible ?? false
            )
        )
    }

    /// Handles a choice in the Player Subtitle Menu using the snapshot
    /// captured when the menu opened, without re-querying the database or
    /// depending on the menu remaining open after popover dismissal.
    /// Choosing the already-checked row does nothing and shows no HUD.
    func selectPlaybackSubtitleMenuItem(
        _ position: Int,
        in menu: PlaybackSubtitleMenu
    ) {
        guard let videoPath = currentPlaybackVideoPath else {
            return
        }
        let wasVisible = playbackViewModel?.areSubtitlesVisible ?? false

        switch menu.choice(at: position) {
        case .off:
            guard wasVisible else {
                return
            }
            AppLogger.shared.info(
                .playback,
                "Subtitle visibility changed",
                details: "video=\"\(URL.fromMediaPath(videoPath).lastPathComponent)\" visible=false"
            )
            playbackViewModel?.setSubtitlesVisible(false, showsFeedback: true)

        case .subtitle(let index):
            guard menu.records.indices.contains(index) else {
                return
            }
            let subtitle = menu.records[index]
            let isSameSubtitle = subtitle.subtitleFileID == currentPlaybackSubtitleFileID
            if wasVisible {
                guard !isSameSubtitle else {
                    return
                }
                applyPlaybackSubtitle(subtitle, forVideoPath: videoPath)
                playbackViewModel?.showSubtitleSwitchedFeedback()
            } else if isSameSubtitle {
                AppLogger.shared.info(
                    .playback,
                    "Subtitle visibility changed",
                    details: "video=\"\(URL.fromMediaPath(videoPath).lastPathComponent)\" visible=true"
                )
                playbackViewModel?.setSubtitlesVisible(true, showsFeedback: true)
            } else {
                applyPlaybackSubtitle(subtitle, forVideoPath: videoPath)
                playbackViewModel?.setSubtitlesVisible(true, showsFeedback: false)
                playbackViewModel?.showSubtitleSwitchedFeedback()
            }

        case nil:
            return
        }
    }

    /// Switches this playback's subtitle where it stands: the time, playing or
    /// paused, and the Playlist stay as they are. The subtitle already playing
    /// is left alone. The subtitle loads on its own, so a video that failed to
    /// load still switches it and the Playback Overlay follows.
    private func applyPlaybackSubtitle(_ subtitle: VideoSubtitle, forVideoPath videoPath: String) {
        guard subtitle.subtitleFileID != currentPlaybackSubtitleFileID else {
            return
        }
        AppLogger.shared.info(
            .playback,
            "Subtitle track switched",
            details: "video=\"\(URL.fromMediaPath(videoPath).lastPathComponent)\" subtitle=\"\(URL.fromMediaPath(subtitle.subtitlePath).lastPathComponent)\" format=\(subtitle.format.rawValue)"
        )
        let seconds = playbackViewModel?.currentTime ?? 0
        let milliseconds = seconds.isFinite ? Int(max(0, seconds * 1_000).rounded(.down)) : 0
        let source = loadablePlaybackSubtitleSource(
            playbackSubtitleSource(
                forSubtitleFile: URL.fromMediaPath(subtitle.subtitlePath),
                format: subtitle.format,
                videoPath: videoPath,
                startingAtMilliseconds: milliseconds,
                fallbackEndMilliseconds: milliseconds
            )
        )
        if let player, playbackStatus != .loadFailed {
            player.loadSubtitleSource(source)
        }
        playbackSubtitle = subtitle
    }

    func recordedSubtitles(forVideoPath videoPath: String) -> VideoSubtitles? {
        guard let database = libraryDatabase else {
            return nil
        }
        do {
            return try database.videoSubtitles(
                forVideoFile: URL.fromMediaPath(videoPath)
            )
        } catch {
            AppLogger.shared.warn(
                .database,
                "Failed to load video subtitles",
                details: "error=\"\(error.localizedDescription)\""
            )
            return nil
        }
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

    /// Loads the subtitle as its own step, apart from the video: a file that
    /// cannot be read is not shown, nothing stands in for it (the ASS segment
    /// cache included), and it becomes the banner's subtitle line. Loading a
    /// subtitle replaces the one before, so the old line goes first. See
    /// `docs/human/requirements/20260921-Bug-Missing Files Treated As Missing
    /// Database Records.md`.
    func loadablePlaybackSubtitleSource(
        _ source: PlaybackSubtitleSource?
    ) -> PlaybackSubtitleSource? {
        clearError(on: .subtitle)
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
        showError(L("playback.error.subtitle_load_failed", path), on: .subtitle)
    }

    /// A player failure other than loading a file shows on the video line and
    /// blocks nothing.
    func showPlaybackError(_ error: Error) {
        AppLogger.shared.error(
            .playback,
            "Playback error",
            details: "error=\"\(appErrorMessage(for: error))\""
        )
        showError(
            L("playback.error.playback_failed", appErrorMessage(for: error)),
            on: .video
        )
    }

    func resolveInitialDecodeMode(
        forVideoPath videoPath: String,
        codec preloadedCodec: String? = nil
    ) -> PlaybackDecodeMode {
        let configuredMode = settings?.playbackDecodeMode ?? .hardware
        guard configuredMode != .software else {
            return .software
        }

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

    /// Seeks the current playback to an absolute timestamp through the shared
    /// playback command model. Used by the overlay-panel Subtitles rows. It
    /// must not touch the native render/seek core; `PlaybackViewModel.seek`
    /// already owns that dispatch.
    func seekCurrentPlayback(toMilliseconds milliseconds: Int) {
        guard let playbackViewModel else {
            return
        }

        playbackViewModel.seek(to: Double(max(0, milliseconds)) / 1_000)
    }

    // MARK: - Cue Auto-Stop, Auto-Switch & Repeat

    func configureCueAutoStopBoundary(
        startMilliseconds: Int,
        endMilliseconds: Int
    ) -> PlaybackAutoStopBoundary? {
        let boundary = PlaybackAutoStopBoundary(
            startMilliseconds: startMilliseconds,
            endMilliseconds: PlaybackAutoStopBoundary.cueAutoPauseTimestampMilliseconds(
                startMilliseconds: startMilliseconds,
                endMilliseconds: endMilliseconds
            )
        )
        activateCueAutoStopBoundary(boundary)
        return cueAutoPauseState == .armed ? boundary : nil
    }

    func handleCueAutoStopBoundaryReached(endMilliseconds: Int) {
        guard cueAutoPauseState == .armed,
              playbackStatus == .playing,
              isCurrentCueAutoStopEnd(endMilliseconds),
              playlistPosition == activePlaylistCuePosition,
              settings?.autoPauseAfterCueFinishesEnabled == true
        else {
            return
        }

        cueAutoPauseState = .reached
        playbackStatus = .paused
        holdCurrentCueSubtitlePresentation(matchingEndMilliseconds: endMilliseconds)

        guard settings?.autoSwitchToNextCuesInPlaylistEnabled == true,
              coordinator?.canGoNext == true
        else {
            return
        }

        scheduleAutoSwitchCueSequence()
    }

    func handlePlaybackTimeUpdated(currentTime: Double) {
        guard let boundary = activeCueAutoPauseBoundary,
              cueAutoPauseState == .beforeBoundaryDisarmed,
              settings?.autoPauseAfterCueFinishesEnabled != true,
              playbackStatus == .playing,
              !isTimelineScrubbing,
              playbackViewModel?.isOpeningNewVideo != true,
              currentTime.isFinite
        else {
            return
        }

        let currentMilliseconds = PlaybackSeekTimestampAlignment.playbackMilliseconds(
            atSeconds: currentTime
        )
        if currentMilliseconds >= boundary.endMilliseconds {
            cueAutoPauseState = .inactive
        }
    }

    func handleAutoPauseSettingChanged(_ isEnabled: Bool) {
        if !isEnabled {
            cancelAutoSwitchCueSequenceTask()
            if cueAutoPauseState == .armed {
                cueAutoPauseState = .beforeBoundaryDisarmed
            }
            player?.setAutoPauseBoundary(nil)
            return
        }

        guard let boundary = activeCueAutoPauseBoundary else {
            return
        }

        guard canArmActiveCueAutoPauseBoundaryNow(boundary) else {
            if cueAutoPauseState != .reached {
                cueAutoPauseState = .inactive
            }
            player?.setAutoPauseBoundary(boundary, armActiveSession: false)
            return
        }

        if isTimelineScrubbing {
            cueAutoPauseState = .beforeBoundaryDisarmed
            player?.setAutoPauseBoundary(boundary, armActiveSession: false)
            return
        }

        let armed = player?.setAutoPauseBoundary(boundary, armActiveSession: true) ?? true
        cueAutoPauseState = armed ? .armed : .inactive
    }

    func handleAutoSwitchSettingChanged(_ isEnabled: Bool) {
        if !isEnabled {
            cancelAutoSwitchCueSequenceTask()
        }
    }

    private func canArmActiveCueAutoPauseBoundaryNow(
        _ boundary: PlaybackAutoStopBoundary
    ) -> Bool {
        guard cueAutoPauseState == .beforeBoundaryDisarmed || cueAutoPauseState == .armed,
              playlistPosition == activePlaylistCuePosition,
              playbackStatus != .idle,
              playbackStatus != .loadFailed
        else {
            return false
        }

        if !isTimelineScrubbing,
           playbackStatus != .opening,
           playbackViewModel?.isOpeningNewVideo != true,
           let currentTime = playbackViewModel?.currentTime,
           currentTime.isFinite {
            let currentMilliseconds = PlaybackSeekTimestampAlignment.playbackMilliseconds(
                atSeconds: currentTime
            )
            if currentMilliseconds >= boundary.endMilliseconds {
                return false
            }
        }
        return true
    }

    func beginCueAutoStopPlayback() {
        cuePlaybackGeneration += 1
        activeCueAutoPauseBoundary = nil
        cueAutoPauseState = .inactive
        cancelAutoSwitchCueSequenceTask()
        player?.setAutoPauseBoundary(nil)
        activePlaylistCuePosition = playlistPosition
    }

    func clearCueAutoStopPlayback() {
        cuePlaybackGeneration += 1
        activeCueAutoPauseBoundary = nil
        cueAutoPauseState = .inactive
        cancelAutoSwitchCueSequenceTask()
        player?.setAutoPauseBoundary(nil)
        activePlaylistCuePosition = nil
    }

    /// The cue playing keeps its Auto Pause and Auto Switch when the playlist
    /// moves it to another place, or drops it.
    func realignCueAutoStopPosition() {
        guard activeCueAutoPauseBoundary != nil || activePlaylistCuePosition != nil else {
            return
        }
        activePlaylistCuePosition = playlistPosition
    }

    func cueRepeatStartMilliseconds(at currentTime: Double) -> Int? {
        guard isPlaybackPageVisible,
              currentTime.isFinite,
              let playbackSubtitleDatabase
        else {
            return nil
        }

        let timestampMilliseconds = PlaybackSeekTimestampAlignment.playbackMilliseconds(
            atSeconds: currentTime
        )
        if let subtitleFileID = currentPlaybackSubtitleFileID,
           let timing = try? playbackSubtitleDatabase.subtitleFocusDefaultCueTiming(
               forSubtitleFileID: subtitleFileID,
               atMilliseconds: timestampMilliseconds
           ) {
            return timing.startMilliseconds
        }
        if let subtitlePath = currentPlaybackSubtitlePath,
           let timing = try? playbackSubtitleDatabase.subtitleFocusDefaultCueTiming(
               forSubtitleFile: URL.fromMediaPath(subtitlePath),
               atMilliseconds: timestampMilliseconds
           ) {
            return timing.startMilliseconds
        }
        return nil
    }

    @discardableResult
    func repeatCurrentPlaylistCue() -> Bool {
        cancelHoldFreezeSession()
        guard playbackStatus != .loadFailed,
              !isTimelineScrubbing,
              let viewModel = playbackViewModel,
              !viewModel.isOpeningNewVideo,
              let startMilliseconds = cueRepeatStartMilliseconds(
                  at: viewModel.currentTime
              ),
              viewModel.playFromCue(
                  at: Double(startMilliseconds) / 1_000,
                  autoPauseBoundary: nil
              )
        else {
            return false
        }

        playbackStatus = .playing
        return true
    }

    func cancelAutoSwitchCueSequenceTask() {
        autoSwitchCueSequenceGeneration += 1
        autoSwitchCueSequenceTask?.cancel()
        autoSwitchCueSequenceTask = nil
        autoSwitchGapState = .nonGap
    }

    func activateCueAutoStopBoundary(_ boundary: PlaybackAutoStopBoundary?) {
        activeCueAutoPauseBoundary = boundary
        let isAutoPauseEnabled = settings?.autoPauseAfterCueFinishesEnabled == true
        let effectiveBoundary = isAutoPauseEnabled ? boundary : nil
        if boundary == nil {
            cueAutoPauseState = .inactive
        } else {
            cueAutoPauseState = isAutoPauseEnabled ? .armed : .beforeBoundaryDisarmed
        }
        player?.setAutoPauseBoundary(effectiveBoundary)
    }

    func isCurrentCueAutoStopEnd(_ endMilliseconds: Int) -> Bool {
        activeCueAutoPauseBoundary?.endMilliseconds == endMilliseconds
    }

    func handleCueAutoPauseSeekInteractionBegan() {
        cancelAutoSwitchCueSequenceTask()
        if cueAutoPauseState == .reached {
            cueAutoPauseState = .inactive
        }
        clearCueSubtitlePresentationHold()
    }

    func handleCueAutoPauseSeekCommitted(toMilliseconds milliseconds: Int) {
        handleCueAutoPauseSeekInteractionBegan()
        let isBeforeBoundary = activeCueAutoPauseBoundary.map {
            max(0, milliseconds) < $0.endMilliseconds
        } ?? false
        if isBeforeBoundary {
            cueAutoPauseState = settings?.autoPauseAfterCueFinishesEnabled == true
                ? .armed
                : .beforeBoundaryDisarmed
        } else {
            cueAutoPauseState = .inactive
        }
    }

    func clearCueSubtitlePresentationHold() {
        playbackViewModel?.clearSubtitlePresentationHold()
    }

    func holdCurrentCueSubtitlePresentation(matchingEndMilliseconds endMilliseconds: Int) {
        guard activeCueAutoPauseBoundary?.endMilliseconds == endMilliseconds else {
            return
        }

        playbackViewModel?.holdSubtitlePresentation(
            atMilliseconds: endMilliseconds
        )
    }

    func scheduleAutoSwitchCueSequence() {
        let generation = cuePlaybackGeneration
        let source = coordinator?.activePlaybackSource ?? .none
        guard let settings else {
            return
        }
        let lockedGapMilliseconds = settings.autoSwitchCueSequenceGapMilliseconds
        guard cueAutoPauseState == .reached,
              playbackStatus == .paused,
              settings.autoPauseAfterCueFinishesEnabled,
              settings.autoSwitchToNextCuesInPlaylistEnabled,
              playlistPosition == activePlaylistCuePosition,
              subtitleFocusSession == nil,
              commandPanelPresentation == nil,
              source == .search || source == .excerpt,
              coordinator?.canGoNext == true
        else {
            return
        }

        cancelAutoSwitchCueSequenceTask()
        let autoSwitchGeneration = autoSwitchCueSequenceGeneration
        autoSwitchGapState = .inGap(lockedGapMilliseconds: lockedGapMilliseconds)
        autoSwitchCueSequenceTask = Task { @MainActor [weak self] in
            if lockedGapMilliseconds > 0 {
                try? await Task.sleep(nanoseconds: UInt64(lockedGapMilliseconds) * 1_000_000)
            }

            guard !Task.isCancelled,
                  let self,
                  self.cuePlaybackGeneration == generation,
                  self.autoSwitchCueSequenceGeneration == autoSwitchGeneration,
                  self.autoSwitchGapState == .inGap(lockedGapMilliseconds: lockedGapMilliseconds)
            else {
                return
            }

            self.autoSwitchCueSequenceTask = nil
            self.autoSwitchGapState = .nonGap

            guard self.cueAutoPauseState == .reached,
                  self.playbackStatus == .paused,
                  self.playlistPosition == self.activePlaylistCuePosition,
                  self.subtitleFocusSession == nil,
                  self.commandPanelPresentation == nil,
                  (self.coordinator?.activePlaybackSource ?? .none) == source,
                  self.settings?.autoPauseAfterCueFinishesEnabled == true,
                  self.settings?.autoSwitchToNextCuesInPlaylistEnabled == true,
                  self.coordinator?.canGoNext == true
            else {
                return
            }

            self.cueAutoPauseState = .inactive
            switch source {
            case .search:
                self.coordinator?.openAdjacentSearchResult(.next, isAutoSwitch: true)
            case .excerpt:
                self.coordinator?.openNextExcerpt(isAutoSwitch: true)
            case .library, .none:
                break
            }
        }
    }

    // MARK: - Player Lifecycle, Persistence, Async Probe & Fullscreen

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
        PlaybackViewModel.clampedPlaybackSpeed(
            userDefaults.double(forKey: playbackSpeedKey)
        )
    }

    static func loadPlaybackLastNonUnitSpeed(from userDefaults: UserDefaults) -> Double? {
        guard let number = userDefaults.object(forKey: playbackLastNonUnitSpeedKey) as? NSNumber else {
            return nil
        }
        return PlaybackViewModel.restorableNonUnitPlaybackSpeed(number.doubleValue)
    }

    static func clampedPlaybackVolume(_ volume: Double, fallback: Double) -> Double {
        guard volume.isFinite else {
            return fallback
        }

        return min(max(volume, 0), 100)
    }

    func ensurePlayerInitialized() {
        guard player == nil else { return }
        let player = PlaybackPlayer()
        if let settings {
            player.decodeMode = settings.playbackDecodeMode
            player.srtSubtitleStyle = settings.srtSubtitleStyle
        }
        self.player = player
        playbackViewModel = PlaybackViewModel(
            player: player,
            initialVolume: Self.loadPlaybackVolume(from: userDefaults),
            initialLastNonzeroVolume: Self.loadPlaybackLastNonzeroVolume(from: userDefaults),
            initialPlaybackSpeed: Self.loadPlaybackSpeed(from: userDefaults),
            initialLastNonUnitPlaybackSpeed: Self.loadPlaybackLastNonUnitSpeed(from: userDefaults),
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
            onLastNonUnitPlaybackSpeedChanged: { [weak self] speed in
                self?.userDefaults.set(speed, forKey: Self.playbackLastNonUnitSpeedKey)
            },
            onSubtitlesVisibleChanged: { [weak self] isVisible in
                self?.userDefaults.set(isVisible, forKey: Self.playbackSubtitlesVisibleKey)
            },
            onPlaybackTimeUpdated: { [weak self] currentTime, duration in
                self?.coordinator?.handlePlaybackTimeUpdated(currentTime: currentTime, duration: duration)
            },
            onPlaybackFinished: { [weak self] in
                guard let self, !self.isHoldFreezeActive, !self.isTimelineScrubbing else {
                    return
                }
                self.coordinator?.handlePlaybackFinishedNaturally()
            },
            onTimelineScrubEndedAtVideoEnd: { [weak self] in
                self?.coordinator?.handlePlaybackFinishedNaturally(
                    preservesPendingPresentation: true
                ) ?? false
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
                self.playbackStatus = isPlaying ? .playing : .paused
            },
            onSubtitleSourceLoadFailure: { [weak self] url in
                self?.handleSubtitleSourceLoadFailure(url)
            },
            onVideoOpenFailure: { [weak self] url, error in
                self?.handleAsyncPlaybackOpenFailure(url: url, error: error)
            },
            onScreenshotCopied: { [weak self] in
                self?.toast.show(PlaybackToastRequest.screenshotCopied)
            }
        )
    }

    func preparePlaybackTransition(
        forVideoPath videoPath: String,
        startMilliseconds: Int,
        subtitleCues: [PlaybackSubtitleCue]? = nil,
        resetsLoadingTimer: Bool = true,
        expectsPausedFirstFrame: Bool = false
    ) {
        let targetTime = Double(max(0, startMilliseconds)) / 1_000
        if canSeekInCurrentlyOpenVideo(forVideoPath: videoPath) {
            playbackViewModel?.preparePresentationTransition(
                to: targetTime,
                subtitleCues: subtitleCues,
                resetsLoadingTimer: resetsLoadingTimer,
                expectsPausedFirstFrame: expectsPausedFirstFrame
            )
        } else {
            playbackViewModel?.prepareNewVideoOpening(
                to: targetTime,
                subtitleCues: subtitleCues,
                resetsLoadingTimer: resetsLoadingTimer,
                expectsPausedFirstFrame: expectsPausedFirstFrame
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
        if case .library = coordinator?.activePlaybackSource ?? .none {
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
        handlePlaybackOpenFailure(
            error,
            videoPath: currentPath
        )
    }

    /// A video that cannot be opened is still the current video: the title,
    /// the Playback Overlay, the playlist and the neighbouring videos follow
    /// the database as before. Only the player is emptied, so the previous
    /// video does not play on, and every control stays usable with nothing to
    /// act on. `cueStartMilliseconds` keeps Repeat available for a cue.
    func handlePlaybackOpenFailure(
        _ error: Error,
        videoPath: String,
        cueStartMilliseconds _: Int? = nil
    ) {
        let videoName = URL.fromMediaPath(videoPath).lastPathComponent
        AppLogger.shared.error(
            .playback,
            "Playback open failed",
            details: "video=\"\(videoName)\" error=\"\(appErrorMessage(for: error))\""
        )
        coordinator?.stopLibraryPlaybackHistoryTracking()
        try? player?.stop()
        playbackViewModel?.resetPresentationForStoppedPlayback()
        playbackStatus = .loadFailed
        showError(L("playback.error.video_load_failed", videoPath), on: .video)
    }

    func togglePlaybackFullscreenFromUser() {
        guard let player else {
            return
        }

        guard workbenchLayout?.isVideoSizeTransitionInProgress != true else {
            return
        }

        _ = playbackFullscreenManager.toggleFullscreen(player: player)
    }

    /// The window is entering a system fullscreen the page did not ask for —
    /// the zoom button's tiling menu or View -> Enter Full Screen (⌃⌘F).
    func windowWillEnterSystemFullscreen(_ window: NSWindow) {
        guard isPlaybackPageVisible, playbackFullscreenManager.state == .windowed else {
            return
        }

        _ = playbackFullscreenManager.adoptSystemFullscreen(window: window, entering: true)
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

    // MARK: - Playback Overlay Subtitle Loading & Shared Cue Actions

    @discardableResult
    func dismissPlaybackSubtitleFocusFromUser() -> Bool {
        let startedAt = DebugInteractionLatencyProbe.now()
        guard let session = subtitleFocusSession else {
            return false
        }

        cancelPlaybackSubtitleFocusCueLoadTasks()
        guard let shouldResume = session.dismissByUser() else {
            releaseSubtitleFocusSession(session)
            return false
        }
        releaseSubtitleFocusSession(session)
        AppLogger.shared.info(
            .playback,
            "Subtitle focus overlay closed",
            fields: [("resumed", "\(shouldResume)")]
        )

        if shouldResume {
            coordinator?.resumePlayback()
        }
        DebugInteractionLatencyProbe.completeImmediateNavigation(
            domain: "playback_overlay",
            from: "playback_overlay",
            to: "closed",
            trigger: "dismiss_playback_overlay",
            startedAt: startedAt
        )
        return true
    }

    func invalidatePlaybackSubtitleFocusForSourceReplacement() {
        cancelPlaybackSubtitleFocusCueLoadTasks()
        DebugInteractionLatencyProbe.cancelPendingNavigation(domain: "playback_overlay")
        guard let session = subtitleFocusSession else {
            return
        }

        session.invalidateForSourceReplacement()
        releaseSubtitleFocusSession(session)
    }

    @discardableResult
    func executeSharedPlaybackCueAction(
        _ action: PlaybackSubtitleFocusAction,
        surface: PlaybackCueFooterSurface,
        shortcutSurface: PlaybackShortcutSurface,
        cueText: String,
        cueGroupCopyText: String?,
        cueGroupDeepLinkInputs: [(cueText: String, cueID: Int64)] = [],
        subtitlePath: String,
        cueID: Int64?,
        actionContext: PlaybackSubtitleFocusActionContext?,
        isTargetInLibrary: @escaping () -> Bool
    ) -> Bool {
        switch action {
        case .excerpt:
            // A cue already saved somewhere still opens the menu: the point of
            // choosing a destination is that it can go to another list too.
            // A cue the library no longer holds cannot be saved.
            if excerptDestinationMenu?.surface != surface,
               cueID != nil,
               !isTargetInLibrary() {
                MenuHighlightModel.clearArmedNonPointerMenuOpen()
                if footerMoreMenu?.surface == surface {
                    closeFooterMoreMenu()
                }
                toast.show(PlaybackToastRequest.cueNotInLibrary)
            } else {
                togglePlaybackExcerptDestinationMenu(
                    surface: surface,
                    context: actionContext
                )
            }
            return true
        case .openMoreMenu:
            let highlightsFirstItem = MenuHighlightModel.consumeArmedNonPointerMenuOpen()
            guard footerMoreMenu?.surface != surface else {
                closeFooterMoreMenu()
                return true
            }
            openFooterMoreMenu(
                PlaybackFooterMoreMenu(
                    surface: surface,
                    shortcutSurface: shortcutSurface,
                    highlightsFirstItem: highlightsFirstItem
                ) { [weak self] in
                    self?.cueFooterMoreMenuItems(
                        shortcutSurface: shortcutSurface,
                        cueText: cueText,
                        cueGroupCopyText: cueGroupCopyText,
                        cueGroupDeepLinkInputs: cueGroupDeepLinkInputs,
                        subtitlePath: subtitlePath,
                        cueID: cueID,
                        isTargetInLibrary: isTargetInLibrary
                    ) ?? []
                }
            )
            return true
        case .revealInFinder, .copyCueText, .copyCueGroupText, .copyCueMarkdownLink, .copyCueGroupDeepLink:
            guard let shortcut = action.shortcutAction,
                  let item = cueFooterMoreMenuItems(
                      shortcutSurface: shortcutSurface,
                      cueText: cueText,
                      cueGroupCopyText: cueGroupCopyText,
                      cueGroupDeepLinkInputs: cueGroupDeepLinkInputs,
                      subtitlePath: subtitlePath,
                      cueID: cueID,
                      isTargetInLibrary: isTargetInLibrary
                  ).first(where: { $0.isSelectable && $0.shortcutAction == shortcut })
            else {
                return false
            }
            item.action()
            return true
        case .playFromThisCue:
            return false
        }
    }

    private func copySharedPlaybackCueText(_ cueText: String) {
        let copied = CueClipboard.copy(cueText, to: .general)
        toast.show(PlaybackToastRequest.subtitleCopy(copied: copied))
    }

    private func copySharedPlaybackCueGroupText(_ cueGroupCopyText: String) {
        let copied = CueClipboard.copy(cueGroupCopyText, to: .general)
        toast.show(PlaybackToastRequest.subtitleGroupCopy(copied: copied))
    }

    private func copySharedPlaybackCueDeepLink(
        cueText: String,
        cueID: Int64?,
        isTargetInLibrary: () -> Bool
    ) {
        if cueID != nil, !isTargetInLibrary() {
            // A link to a cue the library no longer holds leads nowhere.
            toast.show(PlaybackToastRequest.cueNotInLibrary)
            return
        }
        let copied = cueID.map {
            CueClipboard.copyDeepLink(
                cueText: cueText,
                cueID: $0,
                to: .general
            )
        } ?? false
        toast.show(
            PlaybackToastRequest.subtitleMarkdownLinkCopy(copied: copied)
        )
    }

    private func copySharedPlaybackCueGroupDeepLinks(
        cues: [(cueText: String, cueID: Int64)],
        cueID: Int64?,
        isTargetInLibrary: () -> Bool
    ) {
        if cueID != nil, !isTargetInLibrary() {
            toast.show(PlaybackToastRequest.cueNotInLibrary)
            return
        }
        let copied = CueClipboard.copyDeepLinks(cues, to: .general)
        toast.show(
            PlaybackToastRequest.subtitleGroupDeepLinkCopy(copied: copied)
        )
    }

    private func cueFooterMoreMenuItems(
        shortcutSurface: PlaybackShortcutSurface,
        cueText: String,
        cueGroupCopyText: String?,
        cueGroupDeepLinkInputs: [(cueText: String, cueID: Int64)],
        subtitlePath: String,
        cueID: Int64?,
        isTargetInLibrary: @escaping () -> Bool
    ) -> [WorkbenchCardMenuItem] {
        let trimmedSubtitlePath = subtitlePath.trimmingCharacters(in: .whitespacesAndNewlines)
        let showsCueGroup = shortcutSurface != .playbackOverlayCurrent
            && settings?.cueGroupPresentation.isEnabled == true
        var items: [WorkbenchCardMenuItem] = []
        if SubtitleTableRowActionMenuModel.includesOpenFolder(forSubtitlePath: trimmedSubtitlePath) {
            items.append(WorkbenchCardMenuItem(
                title: L("library.open_folder"),
                icon: .finder,
                shortcutAction: .revealInFinder
            ) { [weak self] in
                self?.coordinator?.library.revealFile(atPath: trimmedSubtitlePath)
            })
            items.append(.divider())
        }
        items.append(WorkbenchCardMenuItem(
            title: L("row_menu.copy_cue_text"),
            icon: .copy,
            shortcutAction: .copyCueText
        ) { [weak self] in
            self?.copySharedPlaybackCueText(cueText)
        })
        if showsCueGroup, let cueGroupCopyText {
            items.append(WorkbenchCardMenuItem(
                title: L("row_menu.copy_cue_group_text"),
                icon: .copy,
                shortcutAction: .copyCueGroupText
            ) { [weak self] in
                self?.copySharedPlaybackCueGroupText(cueGroupCopyText)
            })
        }
        items.append(WorkbenchCardMenuItem(
            title: L("row_menu.copy_deep_link"),
            icon: .linkSimple,
            shortcutAction: .copyDeepLink
        ) { [weak self] in
            self?.copySharedPlaybackCueDeepLink(
                cueText: cueText,
                cueID: cueID,
                isTargetInLibrary: isTargetInLibrary
            )
        })
        if showsCueGroup, cueGroupCopyText != nil {
            items.append(WorkbenchCardMenuItem(
                title: L("row_menu.copy_cue_group_deep_link"),
                icon: .linkSimple,
                shortcutAction: .copyCueGroupDeepLink
            ) { [weak self] in
                self?.copySharedPlaybackCueGroupDeepLinks(
                    cues: cueGroupDeepLinkInputs,
                    cueID: cueID,
                    isTargetInLibrary: isTargetInLibrary
                )
            })
        }
        return items
    }

    private func selectedCommandPanelRecentItem<Item>(
        in items: [Item],
        id: (Item) -> String
    ) -> Item? {
        if let selectedID = commandPanelRecentCardSelection.selectedItemID,
           let item = items.first(where: { id($0) == selectedID }) {
            return item
        }
        guard let ordinal = commandPanelPresentation?.selectedOrdinal,
              items.indices.contains(ordinal)
        else {
            return nil
        }
        return items[ordinal]
    }

    private func videoFooterMoreMenuBuilder(
        videoPath: String,
        coverPath: String?,
        coverRevision: String?,
        libraryVideo: LibraryVideo,
        hasPlaybackHistory: Bool
    ) -> (@MainActor () -> [WorkbenchCardMenuItem])? {
        guard let coordinator else { return nil }
        return { [weak coordinator] in
            guard let coordinator else { return [] }
            return LibraryVideoCardMenu.items(
                videoPath: videoPath,
                coverPath: coverPath,
                coverRevision: coverRevision,
                libraryVideo: libraryVideo,
                hasPlaybackHistory: hasPlaybackHistory,
                actions: .appState(coordinator),
                includesPlaybackAction: false,
                includesViewInFile: false,
                includesShortcutActions: true
            )
        }
    }

    private func activeFooterMoreMenuDescriptor(
        on surface: PlaybackCueFooterSurface
    ) -> (shortcutSurface: PlaybackShortcutSurface, buildItems: @MainActor () -> [WorkbenchCardMenuItem])? {
        switch surface {
        case .playbackOverlay:
            guard let session = subtitleFocusSession,
                  let selectedModule = session.selectedModule
            else {
                return nil
            }
            if selectedModule == .playlist, session.libraryStore != nil {
                guard let video = session.selectedLibraryPrimaryActionVideo(),
                      let buildItems = videoFooterMoreMenuBuilder(
                          videoPath: video.videoPath,
                          coverPath: video.coverPath,
                          coverRevision: video.coverRevision,
                          libraryVideo: video.libraryVideo,
                          hasPlaybackHistory: video.hasPlaybackHistory
                      )
                else {
                    return nil
                }
                return (.playbackOverlayVideoPlaylist, buildItems)
            }
            guard selectedModule == .current || selectedModule == .playlist,
                  let target = session.pendingOrSelectedActionTarget()
            else {
                return nil
            }
            let shortcutSurface: PlaybackShortcutSurface = selectedModule == .current
                ? .playbackOverlayCurrent
                : .playbackOverlayCuePlaylist
            return (shortcutSurface, { [weak self] in
                self?.cueFooterMoreMenuItems(
                    shortcutSurface: shortcutSurface,
                    cueText: target.primaryCueText,
                    cueGroupCopyText: target.cueGroupCopyText,
                    cueGroupDeepLinkInputs: target.cueGroupDeepLinkInputs,
                    subtitlePath: target.subtitlePath,
                    cueID: target.cueID,
                    isTargetInLibrary: { [weak self] in
                        !(self?.coordinator?.overlayTargetLeftLibrary(target) ?? true)
                    }
                ) ?? []
            })

        case .commandPanel:
            guard let page = commandPanelPresentation?.page else {
                return nil
            }
            switch page {
            case .searchResults:
                guard let ordinal = commandPanelSearchWindow?.selectedOrdinal,
                      let item = commandPanelSearchWindow?.item(at: ordinal),
                      case .search(let result) = item.target
                else {
                    return nil
                }
                return (.commandPanelSearch, { [weak self] in
                    self?.cueFooterMoreMenuItems(
                        shortcutSurface: .commandPanelSearch,
                        cueText: result.content,
                        cueGroupCopyText: item.cueGroupCopyText,
                        cueGroupDeepLinkInputs: item.additionalCueDeepLinkInputs,
                        subtitlePath: result.subtitlePath,
                        cueID: result.entryID,
                        isTargetInLibrary: { [weak self] in
                            self?.coordinator?.isCueInLibrary(result.entryID) ?? false
                        }
                    ) ?? []
                })
            case .recentVideos:
                guard let items = coordinator?.library.commandPanelRecentVideos(heldPage: commandPanelHeldPage),
                      let item = selectedCommandPanelRecentItem(in: items, id: \.id),
                      let buildItems = videoFooterMoreMenuBuilder(
                          videoPath: item.videoPath,
                          coverPath: item.coverPath,
                          coverRevision: item.coverRevision,
                          libraryVideo: item.libraryVideo,
                          hasPlaybackHistory: item.hasPlaybackHistory
                      )
                else {
                    return nil
                }
                return (.commandPanelRecentVideos, buildItems)
            case .recentExcerpts:
                guard let summaries = coordinator?.excerpt.commandPanelRecentExcerpts(heldPage: commandPanelHeldPage),
                      let summary = selectedCommandPanelRecentItem(in: summaries, id: { String($0.id) }),
                      let coordinator
                else {
                    return nil
                }
                return (.commandPanelRecentExcerpts, { [weak coordinator] in
                    ExcerptListCardGrid.menuItems(
                        for: summary,
                        includesPlaybackAction: false,
                        includesShortcutActions: true,
                        onEdit: { [weak coordinator] in
                            coordinator?.excerpt.presentEditExcerptListEditor(summary.list)
                        },
                        onDelete: { [weak coordinator] in
                            coordinator?.requestExcerptListDeletion(of: summary)
                        }
                    )
                })
            case .root:
                return nil
            }
        }
    }

    func toggleFooterMoreMenu(on surface: PlaybackCueFooterSurface) {
        let highlightsFirstItem = MenuHighlightModel.consumeArmedNonPointerMenuOpen()
        guard footerMoreMenu?.surface != surface else {
            closeFooterMoreMenu()
            return
        }
        guard let descriptor = activeFooterMoreMenuDescriptor(on: surface) else {
            return
        }
        openFooterMoreMenu(
            PlaybackFooterMoreMenu(
                surface: surface,
                shortcutSurface: descriptor.shortcutSurface,
                highlightsFirstItem: highlightsFirstItem,
                buildItems: descriptor.buildItems
            )
        )
    }

    private func triggerCueAction(
        _ action: PlaybackSubtitleFocusAction,
        on surface: PlaybackCueFooterSurface
    ) {
        switch surface {
        case .playbackOverlay:
            _ = coordinator?.requestPlaybackSubtitleFocusAction(action)
        case .commandPanel:
            _ = coordinator?.requestPlaybackCommandPanelSearchAction(action)
        }
        reconcileAccessibilityFocus()
    }

    @discardableResult
    func performFooterShortcut(
        _ shortcut: PlaybackShortcutAction,
        on surface: PlaybackCueFooterSurface,
        isRepeat: Bool
    ) -> Bool {
        guard let descriptor = activeFooterMoreMenuDescriptor(on: surface) else {
            return false
        }
        let isOverlayCueSurface = surface == .playbackOverlay
            && !descriptor.shortcutSurface.isDisjoint(with: .allCueSurfaces)

        if shortcut == .saveToExcerpt {
            guard !descriptor.shortcutSurface.isDisjoint(with: .allCueSurfaces) else {
                return false
            }
            guard !isRepeat else { return true }
            MenuHighlightModel.armNextMenuOpenAsNonPointer()
            defer { MenuHighlightModel.clearArmedNonPointerMenuOpen() }
            triggerCueAction(.excerpt, on: surface)
            return true
        }

        if shortcut == .openMoreMenu {
            guard !isRepeat else { return true }
            MenuHighlightModel.armNextMenuOpenAsNonPointer()
            defer { MenuHighlightModel.clearArmedNonPointerMenuOpen() }
            if isOverlayCueSurface {
                triggerCueAction(.openMoreMenu, on: surface)
            } else {
                toggleFooterMoreMenu(on: surface)
                reconcileAccessibilityFocus()
            }
            return true
        }

        guard let item = descriptor.buildItems().first(where: {
            $0.isSelectable && $0.shortcutAction == shortcut
        }) else {
            return false
        }
        guard !isRepeat else { return true }
        if isOverlayCueSurface,
           let cueAction = PlaybackSubtitleFocusAction.allCases.first(where: { $0.shortcutAction == shortcut })
        {
            triggerCueAction(cueAction, on: surface)
        } else {
            item.action()
            reconcileAccessibilityFocus()
        }
        return true
    }

    @discardableResult
    func handleOpenFooterMenuKey(
        _ pressedKey: PlaybackShortcutKey,
        surface: PlaybackCueFooterSurface,
        isRepeat: Bool,
        shortcuts: PlaybackShortcutKeymap,
        dismiss: @escaping () -> Void
    ) -> Bool {
        let items: [WorkbenchCardMenuItem]
        if let menu = footerMoreMenu, menu.surface == surface {
            if shortcuts.effectiveKey(for: .openMoreMenu) == pressedKey {
                if !isRepeat {
                    dismiss()
                    reconcileAccessibilityFocus()
                }
                return true
            }
            if !menu.shortcutSurface.isDisjoint(with: .allCueSurfaces),
               shortcuts.effectiveKey(for: .saveToExcerpt) == pressedKey {
                if !isRepeat {
                    dismiss()
                    MenuHighlightModel.armNextMenuOpenAsNonPointer()
                    defer { MenuHighlightModel.clearArmedNonPointerMenuOpen() }
                    triggerCueAction(.excerpt, on: surface)
                }
                return true
            }
            items = menu.items
        } else if excerptDestinationMenu?.surface == surface {
            if shortcuts.effectiveKey(for: .saveToExcerpt) == pressedKey {
                if !isRepeat {
                    dismiss()
                    reconcileAccessibilityFocus()
                }
                return true
            }
            if shortcuts.effectiveKey(for: .openMoreMenu) == pressedKey {
                if !isRepeat {
                    dismiss()
                    MenuHighlightModel.armNextMenuOpenAsNonPointer()
                    defer { MenuHighlightModel.clearArmedNonPointerMenuOpen() }
                    triggerCueAction(.openMoreMenu, on: surface)
                }
                return true
            }
            items = activeFooterMoreMenuDescriptor(on: surface)?.buildItems() ?? []
        } else {
            return false
        }

        guard let matchingItem = items.first(where: { item in
            item.isSelectable
                && item.shortcutAction.flatMap { shortcuts.effectiveKey(for: $0) } == pressedKey
        }) else {
            return false
        }
        if !isRepeat {
            dismiss()
            matchingItem.action()
            reconcileAccessibilityFocus()
        }
        return true
    }

    /// Opens the destination menu the `Save to Excerpt` button hangs off, or
    /// closes it when it is already up: the key and the button both toggle it.
    func togglePlaybackExcerptDestinationMenu(
        surface: PlaybackCueFooterSurface,
        context: PlaybackSubtitleFocusActionContext?
    ) {
        let highlightsFirstItem = MenuHighlightModel.consumeArmedNonPointerMenuOpen()
        guard excerptDestinationMenu?.surface != surface else {
            closeExcerptDestinationMenu()
            return
        }
        guard let context, !context.cue.text.isEmpty else {
            toast.show(PlaybackToastRequest.noSubtitle)
            return
        }
        coordinator?.excerpt.loadListOverviewSynchronouslyIfNeeded()
        openExcerptDestinationMenu(
            PlaybackExcerptDestinationMenu(
                surface: surface,
                cueID: context.cue.id,
                destinations: coordinator?.excerpt.destinationLists() ?? [],
                highlightsFirstItem: highlightsFirstItem
            )
        )
    }

    func startPlaybackSubtitleFocusInitialLoad(
        for session: PlaybackSubtitleFocusSessionStore,
        initialSnapshotLoader: PlaybackSubtitleFocusInitialSnapshotLoader? = nil
    ) {
        playbackSubtitleFocusInitialLoadTask?.cancel()
        guard let subtitleFileID = session.openSnapshot.source.subtitleFileID,
              let databaseURL
        else {
            finishPlaybackSubtitleFocusOpeningFailure(
                session: session,
                token: session.token,
                error: nil
            )
            return
        }
        let timestampMilliseconds = session.openSnapshot.timestampMilliseconds
        let defaultCuePreference = settings?.defaultCurrentCuePreference ?? .last
        let token = session.token
        let databaseReader = PlaybackSubtitleFocusDatabaseReader(
            databaseURL: databaseURL
        )
        let loadInitialSnapshot = initialSnapshotLoader ?? { subtitleFileID, timestamp in
            try await databaseReader.initialSnapshot(
                subtitleFileID: subtitleFileID,
                timestampMilliseconds: timestamp,
                defaultCuePreference: defaultCuePreference
            )
        }

        playbackSubtitleFocusInitialLoadTask = Task { @MainActor [weak self, weak session] in
            guard let self, let session else {
                return
            }

            do {
                let snapshot = try await loadInitialSnapshot(
                    subtitleFileID,
                    timestampMilliseconds
                )
                try Task.checkCancellation()
                guard self.subtitleFocusSession === session else {
                    return
                }

                self.playbackSubtitleFocusInitialLoadTask = nil
                guard let snapshot,
                      session.publishInitialSnapshot(snapshot, token: token)
                else {
                    self.finishPlaybackSubtitleFocusOpeningFailure(
                        session: session,
                        token: token,
                        error: nil
                    )
                    return
                }
                AppLogger.shared.info(
                    .playback,
                    "Subtitle focus overlay opened",
                    fields: [
                        ("video", URL.fromMediaPath(session.openSnapshot.source.videoPath).lastPathComponent),
                        ("total_cues", "\(snapshot.totalCount)"),
                        ("selected_ordinal", "\(snapshot.selectedOrdinal)")
                    ]
                )
                self.startPlaybackSubtitleFocusCompleteLoadIfNeeded(
                    for: session,
                    databaseReader: databaseReader
                )
            } catch is CancellationError {
                return
            } catch {
                guard self.subtitleFocusSession === session else {
                    return
                }
                self.playbackSubtitleFocusInitialLoadTask = nil
                self.finishPlaybackSubtitleFocusOpeningFailure(
                    session: session,
                    token: token,
                    error: error
                )
            }
        }
    }

    private func startPlaybackSubtitleFocusCompleteLoadIfNeeded(
        for session: PlaybackSubtitleFocusSessionStore,
        databaseReader: PlaybackSubtitleFocusDatabaseReader
    ) {
        guard let totalCount = session.completeCueLoadTotalCount else {
            return
        }

        playbackSubtitleFocusCompleteLoadTask?.cancel()
        guard let subtitleFileID = session.openSnapshot.source.subtitleFileID else {
            return
        }
        let token = session.token
        playbackSubtitleFocusCompleteLoadTask = Task { @MainActor [weak self, weak session] in
            guard let self, let session else {
                return
            }

            do {
                let batch = try await databaseReader.completeCueBatch(
                    subtitleFileID: subtitleFileID,
                    totalCount: totalCount
                )
                try Task.checkCancellation()
                guard self.subtitleFocusSession === session else {
                    return
                }
                self.playbackSubtitleFocusCompleteLoadTask = nil
                _ = session.publishCompleteCueBatch(batch, token: token)
            } catch is CancellationError {
                return
            } catch {
                guard self.subtitleFocusSession === session else {
                    return
                }
                self.playbackSubtitleFocusCompleteLoadTask = nil
                AppLogger.shared.error(
                    .playback,
                    "Failed to load complete Playback Subtitle Focus cues",
                    details: "error=\"\(error.localizedDescription)\""
                )
            }
        }
    }

    private func finishPlaybackSubtitleFocusOpeningFailure(
        session: PlaybackSubtitleFocusSessionStore,
        token: PlaybackSubtitleFocusSessionToken,
        error: Error?
    ) {
        guard subtitleFocusSession === session,
              let shouldResume = session.failOpening(token: token)
        else {
            return
        }

        releaseSubtitleFocusSession(session)
        if let error {
            AppLogger.shared.error(
                .playback,
                "Failed to open Playback Subtitle Focus",
                details: "error=\"\(error.localizedDescription)\""
            )
        }
        if shouldResume {
            coordinator?.resumePlayback()
        }
    }

    func cancelPlaybackSubtitleFocusCueLoadTasks() {
        playbackSubtitleFocusInitialLoadTask?.cancel()
        playbackSubtitleFocusInitialLoadTask = nil
        playbackSubtitleFocusCompleteLoadTask?.cancel()
        playbackSubtitleFocusCompleteLoadTask = nil
    }

    // MARK: - Command Panel Single-Domain Helpers

    func copyPlaybackSelectedText(_ text: String) {
        let copied = CueClipboard.copy(text, to: .general)
        toast.show(PlaybackToastRequest.selectedTextCopy(copied: copied))
    }

    func movePlaybackCommandPanelSelection(_ offset: Int) -> Bool {
        guard var presentation = commandPanelPresentation else {
            return false
        }
        let itemCount = playbackCommandPanelItemCount(for: presentation.page)
        guard itemCount > 0 else {
            presentation.selectedOrdinal = nil
            presentCommandPanel(presentation)
            return true
        }

        if presentation.page == .searchResults {
            let direction: SubtitleFocusNavigationDirection = offset < 0 ? .backward : .forward
            if abs(offset) == 1,
               let datasetID = commandPanelSearchWindow?.reelDatasetID,
               let generation = commandPanelSearchWindow?.snapshot.generation,
               let mounted = PlaybackSubtitleFocusReelContainerView.mountedContainer(
                   datasetID: AnyHashable(datasetID),
                   generation: generation,
                   menuOwner: .commandPanel
               )
            {
                guard let target = mounted.planKeyboardStep(direction: direction) else { return true }
                return restoreCommandPanelSearchSelection(at: target, direction: direction, allowSameOrdinalStep: true)
            }
            let current = commandPanelSearchWindow?.selectedOrdinal ?? 0
            return restoreCommandPanelSearchSelection(at: min(max(0, current + offset), itemCount - 1))
        }

        PointerHoverScrollState.shared.suppressHoverUntilMouseMoves(for: .main)
        let current = presentation.selectedOrdinal ?? 0
        let target = min(max(0, current + offset), itemCount - 1)
        presentation.selectedOrdinal = target
        presentCommandPanel(presentation)
        if presentation.page.showsRecentCardGrid {
            synchronizeCommandPanelRecentCardSelection()
            let itemIDs = commandPanelRecentCardSelection.orderedItemIDs
            if itemIDs.indices.contains(target) {
                commandPanelRecentCardSelection.selectItem(
                    itemIDs[target],
                    scrollsIntoView: target != current
                )
            }
        }
        return true
    }

    /// Moves the Command Panel selection onto the pointer. Nothing scrolls: the
    /// item is already under the cursor.
    func selectPlaybackCommandPanelItem(at ordinal: Int) {
        guard var presentation = commandPanelPresentation,
              presentation.selectedOrdinal != ordinal,
              ordinal >= 0,
              ordinal < playbackCommandPanelItemCount(for: presentation.page)
        else {
            return
        }
        presentation.selectedOrdinal = ordinal
        presentCommandPanel(presentation)
        if presentation.page.showsRecentCardGrid {
            synchronizeCommandPanelRecentCardSelection()
        }
    }

    @discardableResult
    func movePlaybackCommandPanelRecentCardSelection(
        _ direction: PlaybackMediaSelectionDirection
    ) -> Bool {
        guard var presentation = commandPanelPresentation,
              presentation.page.showsRecentCardGrid
        else {
            return false
        }
        synchronizeCommandPanelRecentCardSelection()
        let itemIDs = commandPanelRecentCardSelection.orderedItemIDs
        guard !itemIDs.isEmpty,
              commandPanelRecentCardSelection.selectedItemID != nil
        else {
            synchronizePlaybackCommandPanelSelection()
            return true
        }
        guard commandPanelRecentCardSelection.move(direction),
              let selectedID = commandPanelRecentCardSelection.selectedItemID,
              let targetOrdinal = itemIDs.firstIndex(of: selectedID)
        else {
            return true
        }
        presentation.selectedOrdinal = targetOrdinal
        presentCommandPanel(presentation)
        return true
    }

    func selectPlaybackCommandPanelRootOptionFromAccessibility(_ ordinal: Int) {
        PointerHoverScrollState.shared.suppressHoverUntilMouseMoves(for: .main)
        selectPlaybackCommandPanelItem(at: ordinal)
    }

    @discardableResult
    func moveCommandPanelRootSelectionFromAccessibility(_ offset: Int) -> Bool {
        guard commandPanelPresentation?.page == .root else {
            return false
        }
        _ = movePlaybackCommandPanelSelection(offset)
        if let ordinal = commandPanelPresentation?.selectedOrdinal {
            workbenchAccessibility?.setScopedFocus(
                AccessibilityNodeID.commandPanelRootOption(ordinal),
                in: .commandPanel(.root)
            )
        }
        return true
    }

    func selectPlaybackCommandPanelRecentCardFromAccessibility(_ cardID: String) {
        guard var presentation = commandPanelPresentation,
              presentation.page.showsRecentCardGrid
        else {
            return
        }
        synchronizeCommandPanelRecentCardSelection()
        let itemIDs = commandPanelRecentCardSelection.orderedItemIDs
        guard let ordinal = itemIDs.firstIndex(of: cardID),
              commandPanelRecentCardSelection.selectFromAccessibility(cardID)
        else {
            return
        }
        if presentation.selectedOrdinal != ordinal {
            presentation.selectedOrdinal = ordinal
            presentCommandPanel(presentation)
        }
    }

    func playbackCommandPanelRecentCardItemIDs(
        for page: PlaybackCommandPanelPage
    ) -> [String] {
        playbackCommandPanelRecentCardGrid(for: page).itemIDs
    }

    private func playbackCommandPanelRecentCardGrid(
        for page: PlaybackCommandPanelPage
    ) -> (itemIDs: [String], sectionItemCounts: [Int]) {
        switch page {
        case .recentVideos:
            let items = coordinator?.library.commandPanelRecentVideos(heldPage: commandPanelHeldPage) ?? []
            return (
                itemIDs: items.map(\.id),
                sectionItemCounts: RecentTimeSection.group(
                    items,
                    timestamp: \.updatedAt
                ).map(\.items.count)
            )
        case .recentExcerpts:
            let summaries = coordinator?.excerpt.commandPanelRecentExcerpts(heldPage: commandPanelHeldPage) ?? []
            return (
                itemIDs: summaries.map { String($0.id) },
                sectionItemCounts: RecentTimeSection.group(
                    summaries,
                    timestamp: \.list.recentPlayedAt
                ).map(\.items.count)
            )
        case .root, .searchResults:
            return (itemIDs: [], sectionItemCounts: [])
        }
    }

    func synchronizeCommandPanelRecentCardSelection(
        resetsSelection: Bool = false
    ) {
        guard let presentation = commandPanelPresentation,
              presentation.page.showsRecentCardGrid
        else {
            commandPanelRecentCardSelection.reset()
            return
        }
        let grid = playbackCommandPanelRecentCardGrid(for: presentation.page)
        let preferredID: String? = if !resetsSelection,
                                      let ordinal = presentation.selectedOrdinal,
                                      grid.itemIDs.indices.contains(ordinal) {
            grid.itemIDs[ordinal]
        } else {
            nil
        }
        commandPanelRecentCardSelection.replaceItems(
            orderedItemIDs: grid.itemIDs,
            availableItemIDs: Set(grid.itemIDs),
            resetsSelection: resetsSelection,
            preferredSelectionID: preferredID,
            sectionItemCounts: grid.sectionItemCounts
        )
        if !resetsSelection,
           let preferredID,
           commandPanelRecentCardSelection.selectedItemID != preferredID {
            commandPanelRecentCardSelection.selectItem(
                preferredID,
                scrollsIntoView: false
            )
        }
    }

    func synchronizePlaybackCommandPanelSelection() {
        guard var presentation = commandPanelPresentation else {
            return
        }
        if presentation.page == .searchResults {
            coordinator?.synchronizePlaybackCommandPanelSearchResults()
            return
        }
        let itemCount = playbackCommandPanelItemCount(for: presentation.page)
        presentation.selectedOrdinal = itemCount > 0
            ? min(max(0, presentation.selectedOrdinal ?? 0), itemCount - 1)
            : nil
        presentCommandPanel(presentation)
        if presentation.page.showsRecentCardGrid {
            synchronizeCommandPanelRecentCardSelection()
        }
    }

    @discardableResult
    func commitPlaybackCommandPanelSearchReelSelection(
        _ commit: PlaybackVirtualReelSelectionCommit
    ) -> Bool {
        guard commandPanelPresentation?.page == .searchResults else {
            return false
        }
        return commitCommandPanelSearchSelection(commit)
    }

    @discardableResult
    func dismissPlaybackCommandPanelFromUser() -> Bool {
        let startedAt = DebugInteractionLatencyProbe.now()
        guard let presentation = dismissCommandPanel() else {
            return false
        }
        if presentation.resumesPlaybackOnDismiss,
           subtitleFocusSession == nil {
            coordinator?.resumePlayback()
        }
        DebugInteractionLatencyProbe.completeImmediateNavigation(
            domain: "command_panel",
            from: presentation.page.diagnosticLabel,
            to: "closed",
            trigger: "command_panel_dismiss",
            startedAt: startedAt
        )
        return true
    }

    @discardableResult
    func dismissPlaybackCommandPanelForAction() -> Bool {
        DebugInteractionLatencyProbe.cancelPendingNavigation(domain: "command_panel")
        guard dismissCommandPanel() != nil else {
            return false
        }
        return true
    }

    func playbackCommandPanelItemCount(
        for page: PlaybackCommandPanelPage
    ) -> Int {
        switch page {
        case .root:
            return commandPanelPresentation?.rootOptions.count ?? 0
        case .searchResults:
            return commandPanelSearchWindow?.snapshot.totalCount ?? 0
        case .recentVideos:
            return coordinator?.library.commandPanelRecentVideos(heldPage: commandPanelHeldPage).count ?? 0
        case .recentExcerpts:
            return coordinator?.excerpt.commandPanelRecentExcerpts(heldPage: commandPanelHeldPage).count ?? 0
        }
    }

    func firstScreenCommandPanelCoverKeys(
        for page: PlaybackCommandPanelPage
    ) -> [LibraryCoverImageKey] {
        let windowSize = coordinator?.resolvedMainWindowSize
            ?? LibraryMediaCardGridLayout.defaultPrewarmWindowSize
        let topChromeHeight = WorkbenchControlMetrics.redesignSpacing5
        switch page {
        case .root, .searchResults:
            return []
        case .recentVideos:
            return LibraryMediaCardGridLayout.firstScreenVisibleCoverKeys(
                in: coordinator?.library.commandPanelRecentVideos(heldPage: commandPanelHeldPage) ?? [],
                timestamp: \.updatedAt,
                windowSize: windowSize,
                surface: .commandPanel,
                topChromeHeight: topChromeHeight
            ) { LibraryCoverImageKey.current(path: $0.coverPath, revision: $0.coverRevision) }
        case .recentExcerpts:
            return LibraryMediaCardGridLayout.firstScreenVisibleCoverKeys(
                in: coordinator?.excerpt.commandPanelRecentExcerpts(heldPage: commandPanelHeldPage) ?? [],
                timestamp: \.list.recentPlayedAt,
                windowSize: windowSize,
                surface: .commandPanel,
                topChromeHeight: topChromeHeight
            ) { LibraryCoverImageKey.current(path: $0.list.coverPath, revision: $0.list.coverPath) }
        }
    }

    func cachedCommandPanelCoverStats(
        for page: PlaybackCommandPanelPage
    ) -> LibraryCoverPrewarmStats {
        LibraryCoverImagePipeline.shared.cachedPrewarmStats(
            for: firstScreenCommandPanelCoverKeys(for: page)
        )
    }

    func isPlaybackCommandPanelPageReadyForPresentation(
        _ page: PlaybackCommandPanelPage
    ) -> Bool {
        let heldPage = commandPanelHeldPage
        switch page {
        case .root, .searchResults:
            return true
        case .recentVideos:
            let isDataReady: Bool
            if case .recentVideos = heldPage {
                isDataReady = true
            } else {
                isDataReady = !(coordinator?.library.isCommandPanelRecentVideosLoading(
                    heldPage: heldPage,
                    hasSelectedFolders: !(coordinator?.indexing.selectedFolders.isEmpty ?? true)
                ) ?? false)
            }
            return isDataReady && LibraryCoverImagePipeline.shared.areCoversReady(
                firstScreenCommandPanelCoverKeys(for: .recentVideos)
            )
        case .recentExcerpts:
            let isDataReady: Bool
            if case .recentExcerpts = heldPage {
                isDataReady = true
            } else {
                isDataReady = !(coordinator?.excerpt.isCommandPanelRecentExcerptsLoading(
                    heldPage: heldPage
                ) ?? false)
            }
            return isDataReady && LibraryCoverImagePipeline.shared.areCoversReady(
                firstScreenCommandPanelCoverKeys(for: .recentExcerpts)
            )
        }
    }

    func resolveCurrentCueTextForCommandPanel() -> String? {
        let rawText: String?
        if let session = subtitleFocusSession {
            if session.selectedModule == .playlist && session.libraryStore != nil {
                rawText = resolveDefaultPlaybackCueTextForCommandPanel(
                    source: session.openSnapshot.source,
                    timestampMilliseconds: session.openSnapshot.timestampMilliseconds
                )
            } else if let focusedText = session.focusedCueTextForCommandPanel {
                rawText = focusedText
            } else if session.selectedModule == .current, session.state == .opening {
                rawText = resolveDefaultPlaybackCueTextForCommandPanel(
                    source: session.openSnapshot.source,
                    timestampMilliseconds: session.openSnapshot.timestampMilliseconds
                )
            } else {
                rawText = nil
            }
        } else if coordinator?.currentPlaybackItemLeftLibrary != true,
                  let playbackViewModel,
                  let videoPath = currentPlaybackVideoPath,
                  let subtitlePath = currentPlaybackSubtitlePath,
                  let subtitleFileID = currentPlaybackSubtitleFileID,
                  let subtitleFormat = currentPlaybackSubtitleFormat,
                  playbackViewModel.currentTime.isFinite {
            let source = SubtitleFocusSourceIdentity(
                subtitleFileID: subtitleFileID,
                videoPath: URL.fromMediaPath(videoPath).mediaPath,
                subtitlePath: URL.fromMediaPath(subtitlePath).mediaPath,
                subtitleFormat: subtitleFormat
            )
            let timestampMilliseconds = PlaybackSeekTimestampAlignment.playbackMilliseconds(
                atSeconds: playbackViewModel.currentTime
            )
            rawText = resolveDefaultPlaybackCueTextForCommandPanel(
                source: source,
                timestampMilliseconds: timestampMilliseconds
            )
        } else {
            rawText = nil
        }
        guard let rawText,
              !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return nil
        }
        return rawText
    }

    private func resolveDefaultPlaybackCueTextForCommandPanel(
        source: SubtitleFocusSourceIdentity,
        timestampMilliseconds: Int
    ) -> String? {
        let defaultCuePreference = settings?.defaultCurrentCuePreference ?? .last
        guard let subtitleFileID = source.subtitleFileID,
              let playbackSubtitleDatabase,
              coordinator?.isPlaybackSubtitleInLibrary(source) == true,
              let text = try? playbackSubtitleDatabase.subtitleFocusDefaultCueText(
                  forSubtitleFileID: subtitleFileID,
                  atMilliseconds: timestampMilliseconds,
                  defaultCuePreference: defaultCuePreference
              ),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return nil
        }
        return text
    }
}

private actor PlaybackSubtitleFocusDatabaseReader {
    private let databaseURL: URL
    private var playbackDatabase: PlaybackSubtitleDatabase?

    init(databaseURL: URL) {
        self.databaseURL = databaseURL
    }

    func initialSnapshot(
        subtitleFileID: Int64,
        timestampMilliseconds: Int,
        defaultCuePreference: SubtitleFocusDefaultCuePreference = .last
    ) throws -> SubtitleFocusSnapshot? {
        try Task.checkCancellation()
        let snapshot = try resolvedPlaybackDatabase().subtitleFocusInitialSnapshot(
            forSubtitleFileID: subtitleFileID,
            atMilliseconds: timestampMilliseconds,
            defaultCuePreference: defaultCuePreference
        )
        try Task.checkCancellation()
        return snapshot
    }

    func completeCueBatch(
        subtitleFileID: Int64,
        totalCount: Int
    ) throws -> SubtitleFocusCueBatch {
        try Task.checkCancellation()
        let batch = try resolvedPlaybackDatabase().subtitleFocusCueBatch(
            forSubtitleFileID: subtitleFileID,
            totalCount: totalCount,
            startingAtOrdinal: 0,
            limit: totalCount
        )
        try Task.checkCancellation()
        return batch
    }

    private func resolvedPlaybackDatabase() throws -> PlaybackSubtitleDatabase {
        if let playbackDatabase {
            return playbackDatabase
        }
        let database = try PlaybackSubtitleDatabase(path: databaseURL)
        playbackDatabase = database
        return database
    }
}
