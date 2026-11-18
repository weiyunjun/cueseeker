import AppKit
import Foundation
import CueSeekerCore
import CueSeekerPlayback

@MainActor
extension AppCoordinator {
    func openPreviousLibraryVideo() {
        guard !currentPlaybackItemLeftLibrary else {
            openFirstAvailablePlaybackItem(direction: .previous)
            return
        }
        let hasResult = canOpenPreviousLibraryVideo
        playback.playbackViewModel?.showLibraryNavigationFeedback(direction: .previous, hasResult: hasResult)
        if hasResult {
            openAdjacentLibraryVideo(offset: -1)
        }
    }

    func openNextLibraryVideo() {
        guard !currentPlaybackItemLeftLibrary else {
            openFirstAvailablePlaybackItem(direction: .next)
            return
        }
        let hasResult = canOpenNextLibraryVideo
        playback.playbackViewModel?.showLibraryNavigationFeedback(direction: .next, hasResult: hasResult)
        if hasResult {
            openAdjacentLibraryVideo(offset: 1)
        }
    }

    func refreshRecentOnReappearanceIfNeeded() {
        guard library.recentNeedsReloadAfterIndexedMutation else {
            return
        }
        library.recentNeedsReloadAfterIndexedMutation = false
        library.refreshTestRecentWatching(preservesExistingSnapshot: true)
        library.refreshRecentWatching(force: true, preservesExistingSnapshot: true)
        excerpt.reloadListOverview()
    }

    func openRecentLibraryWatching(_ item: RecentLibraryWatchingPresentation) async {
        await library.prepareRecentLibraryNavigation(for: item)
        openLibraryVideo(item.libraryVideo, displayTitle: item.displayTitle)
    }

    func openFolder(atPath path: String) {
        NSWorkspace.shared.open(URL(fileURLWithPath: path, isDirectory: true))
    }

    func openLibraryFolderInFile(folderPath: String) {
        guard let rootURL = indexing.selectedFolders
            .filter({ Self.path(folderPath, isUnder: $0) })
            .max(by: { $0.mediaPath.count < $1.mediaPath.count }),
            (try? library.libraryDatabase?.completeLibraryFolderDetail(folderPath: folderPath)) != nil
        else {
            toast.show(LibraryToastRequest.folderNotInLibrary)
            return
        }

        library.refreshFileOnReappearanceIfNeeded()
        let rootPath = rootURL.mediaPath
        let standardizedFolder = Self.normalizedFolderPath(URL.fromMediaPath(folderPath).mediaPath)
        let standardizedRoot = Self.normalizedFolderPath(URL.fromMediaPath(rootPath).mediaPath)
        if standardizedFolder == standardizedRoot {
            library.loadFileSubfolders(rootPath: rootPath)
            navigateWorkbench(
                to: .fileFolder(rootPath: rootPath),
                trigger: "view_in_file"
            )
        } else {
            library.loadFileObjects(folderPath: folderPath)
            navigateWorkbench(
                to: .fileFiles(rootPath: rootPath, folderPath: folderPath),
                trigger: "view_in_file"
            )
        }
    }

    func openLibraryVideo(
        _ video: LibraryVideo,
        displayTitle: String? = nil,
        savesCurrentPlaybackHistory: Bool = true
    ) {
        let startedAt = DebugInteractionLatencyProbe.now()
        let fromSurface = isPlaybackPageVisible ? "playback" : currentWorkbenchDiagnosticLabel
        ensurePlayerInitialized()
        invalidatePlaybackSubtitleFocusForSourceReplacement()
        playback.clearPlaylistSource()
        playback.playbackStatus = .opening
        preparePlaybackKeyboardFocus()
        if savesCurrentPlaybackHistory, case .library = activePlaybackSource {
            saveCurrentLibraryPlaybackHistory()
        }
        stopLibraryPlaybackHistoryTracking()
        activePlaybackSource = .library(videoPath: video.videoPath)
        let targetSubtitle = indexing.selectedFolders.contains(where: { Self.path(video.videoPath, isUnder: $0) })
            ? defaultPlaybackSubtitle(forVideoPath: video.videoPath)
            : nil
        let itemInLibrary = targetSubtitle != nil
        currentPlaybackItemLeftLibrary = !itemInLibrary
        library.selectedLibraryVideo = video
        search.selectResult(nil)
        search.reclaimUnusedCueContent()
        excerpt.selectedExcerpt = nil
        let navigationAvailability = libraryNavigationAvailability(for: video)
        setPlaybackChromeSnapshot(
            displayTitle: playbackDisplayTitle(
                for: video,
                providedDisplayTitle: displayTitle
            ),
            canGoPrevious: navigationAvailability.previous,
            canGoNext: navigationAvailability.next
        )
        playback.isPlaybackSurfaceExpanded = true
        if !itemInLibrary {
            cancelPendingPlaybackOpenTask()
            playback.clearPlaylistPosition()
            playback.playbackStatus = .loadFailed
            try? player?.stop()
            playback.playbackViewModel?.resetPresentationForStoppedPlayback()
            showPlaybackItemNotInLibrary()
        } else {
            playback.clearError(on: .notInLibrary)
            let existingHistory = libraryPlaybackHistory(for: video)
            let startMilliseconds = LibraryPlaybackIntentResolver.startPositionMilliseconds(
                history: existingHistory
            )
            preparePlaybackTransition(
                forVideoPath: video.videoPath,
                startMilliseconds: startMilliseconds,
                subtitleCues: [],
                resetsLoadingTimer: true
            )
            schedulePlaybackOpen(
                videoPath: video.videoPath,
                subtitlePath: targetSubtitle?.subtitlePath ?? video.subtitlePath
            ) { [weak self] in
                guard let self else { return }
                let didStartPlayback = self.play(
                    video,
                    resolvedSubtitle: targetSubtitle,
                    resolvedStartMilliseconds: startMilliseconds,
                    didPrepareTransition: true
                )
                if didStartPlayback {
                    self.recordRecentLibraryWatching(
                        for: video,
                        existingHistory: existingHistory,
                        refreshPresentation: !self.isPlaybackPageVisible
                    )
                }
            }
        }
        DebugInteractionLatencyProbe.completeImmediateNavigation(
            domain: "playback",
            from: fromSurface,
            to: "playback_library",
            trigger: "open_library_video",
            startedAt: startedAt
        )
    }

    func recordRecentLibraryWatching(
        for video: LibraryVideo,
        existingHistory preloadedHistory: LibraryPlaybackHistory?? = nil,
        refreshPresentation: Bool = true
    ) {
        guard !currentPlaybackItemLeftLibrary else {
            return
        }
        let existingHistory = preloadedHistory ?? libraryPlaybackHistory(for: video)
        let snapshot = LibraryPlaybackHistorySnapshot(
            videoPath: video.videoPath,
            positionMilliseconds: existingHistory?.positionMilliseconds ?? 0,
            duration: existingHistory?.duration ?? video.duration
        )
        library.libraryPlaybackHistoryWriter.save(snapshot)
        pendingLibraryPlaybackHistoryPresentationVideoPaths.insert(video.videoPath)
        guard refreshPresentation else {
            return
        }
        flushPendingLibraryPlaybackHistoryPresentations()
    }

    @discardableResult
    func play(
        _ video: LibraryVideo,
        resolvedSubtitle: VideoSubtitle? = nil,
        resolvedStartMilliseconds: Int? = nil,
        didPrepareTransition: Bool = false
    ) -> Bool {
        ensurePlayerInitialized()
        let rawCodec = resolvedOpenVideoPlaybackMetadata(forVideoPath: video.videoPath).codec
        let targetDecodeMode = prepareDecodeModeForPlayback(
            videoPath: video.videoPath,
            codec: rawCodec
        )
        let codec = rawCodec ?? "unknown"
        let videoName = URL.fromMediaPath(video.videoPath).lastPathComponent
        AppLogger.shared.info(
            .playback,
            "Playback requested",
            details: "source=library video=\"\(videoName)\" codec=\(codec) setting_mode=\(settings.playbackDecodeMode.rawValue) target_mode=\(targetDecodeMode.rawValue)"
        )
        clearCueAutoStopPlayback()
        stopLibraryPlaybackHistoryTracking()
        activePlaybackSource = .library(videoPath: video.videoPath)
        playbackSubtitle = resolvedSubtitle ?? defaultPlaybackSubtitle(forVideoPath: video.videoPath)
        playback.playbackStatus = .opening
        playback.clearError(on: .video)
        playback.clearError(on: .notInLibrary)
        let startMilliseconds = resolvedStartMilliseconds ?? libraryResumePositionMilliseconds(for: video)
        if !didPrepareTransition {
            preparePlaybackTransition(
                forVideoPath: video.videoPath,
                startMilliseconds: startMilliseconds,
                subtitleCues: [],
                resetsLoadingTimer: false
            )
        }

        do {
            let videoURL = URL.fromMediaPath(video.videoPath)
            let openMetadata = resolvedOpenVideoPlaybackMetadata(forVideoPath: video.videoPath)
            let request = try PlaybackRequest(
                videoURL: videoURL,
                startMilliseconds: startMilliseconds,
                subtitleSource: loadablePlaybackSubtitleSource(
                    playbackSubtitleSource(
                        forSubtitleFile: URL.fromMediaPath(playbackSubtitle?.subtitlePath ?? video.subtitlePath),
                        format: playbackSubtitle?.format ?? video.subtitleFormat,
                        videoPath: video.videoPath,
                        startingAtMilliseconds: startMilliseconds,
                        fallbackEndMilliseconds: startMilliseconds
                    )
                ),
                audioTrackIndex: openMetadata.defaultAudioTrackIndex,
                expectedVideoSize: openMetadata.expectedVideoSize,
                precheckedVideoFileExists: precheckedPlaybackMediaAvailability?.videoExistence(
                    forMediaPath: videoURL.mediaPath
                )
            )

            guard let player else {
                throw PlaybackError.playbackPlayerUnavailable
            }

            let generation: UInt
            if canSeekInOpenVideo(for: request) {
                generation = try player.seek(
                    toMilliseconds: request.startMilliseconds,
                    subtitleSource: request.subtitleSource
                )
            } else {
                generation = try player.open(request)
            }

            playback.playbackViewModel?.bindPendingPresentation(to: generation)
            startLibraryPlaybackHistoryTracking(videoPath: video.videoPath)
            return true
        } catch {
            handlePlaybackOpenFailure(error, videoPath: video.videoPath)
            // Still the Library's video, so its neighbours and the Library
            // Playlist stay reachable.
            activePlaybackSource = .library(videoPath: video.videoPath)
            return false
        }
    }

    func saveCurrentLibraryPlaybackHistory() {
        saveCurrentLibraryPlaybackHistory(waitUntilFinished: false)
    }

    func saveCurrentLibraryPlaybackHistorySynchronously() {
        if !saveCurrentLibraryPlaybackHistory(waitUntilFinished: true) {
            library.libraryPlaybackHistoryWriter.flush()
        }
    }

    func markCurrentLibraryPlaybackCompletedIfNeeded(
        currentTime: Double,
        duration: Double
    ) {
        guard case .library(let videoPath) = activePlaybackSource,
              !currentPlaybackItemLeftLibrary,
              libraryPlaybackCompletedMilestoneVideoPath != videoPath,
              duration.isFinite,
              duration > 0
        else {
            return
        }

        let positionMilliseconds = max(
            0,
            Int((currentTime * 1_000).rounded(.down))
        )
        let snapshot = libraryPlaybackHistorySnapshot(
            videoPath: videoPath,
            positionMilliseconds: positionMilliseconds,
            duration: duration
        )
        guard snapshot.markCompleted else {
            return
        }

        pendingLibraryPlaybackHistoryPresentationVideoPaths.insert(videoPath)
        library.libraryPlaybackHistoryWriter.save(snapshot)
    }

    func saveCurrentLibraryPlaybackHistoryForPlaybackClose() {
        if case .library = activePlaybackSource {
            _ = saveCurrentLibraryPlaybackHistory(waitUntilFinished: true)
        }
        flushPendingLibraryPlaybackHistoryPresentations()
    }

    func flushPendingLibraryPlaybackHistoryPresentations() {
        library.libraryPlaybackHistoryWriter.flush()
        let affectedVideoPaths = pendingLibraryPlaybackHistoryPresentationVideoPaths
        guard !affectedVideoPaths.isEmpty else {
            return
        }
        pendingLibraryPlaybackHistoryPresentationVideoPaths = []
        library.refreshLibraryPlaybackHistoryPresentations(
            affectedVideoPaths: affectedVideoPaths
        )
    }

    @discardableResult
    func saveCurrentLibraryPlaybackHistory(waitUntilFinished: Bool) -> Bool {
        // A video that failed to load was never played, so its history keeps
        // what it had, also while the next video is opening. One the library
        // no longer holds has no history to keep.
        guard case .library(let videoPath) = activePlaybackSource,
              !currentPlaybackItemLeftLibrary,
              let playbackViewModel = playback.playbackViewModel,
              !playbackViewModel.isPlayerEmpty,
              !playbackViewModel.isOpeningNewVideo
        else {
            return false
        }

        let positionMilliseconds = max(
            0,
            Int((playbackViewModel.currentTime * 1_000).rounded(.down))
        )
        let duration = playbackViewModel.duration.isFinite && playbackViewModel.duration > 0
            ? playbackViewModel.duration
            : nil
        let snapshot = libraryPlaybackHistorySnapshot(
            videoPath: videoPath,
            positionMilliseconds: positionMilliseconds,
            duration: duration
        )
        pendingLibraryPlaybackHistoryPresentationVideoPaths.insert(videoPath)

        if waitUntilFinished {
            library.libraryPlaybackHistoryWriter.saveAndWait(snapshot)
        } else {
            library.libraryPlaybackHistoryWriter.save(snapshot)
        }
        return true
    }

    private func libraryPlaybackHistorySnapshot(
        videoPath: String,
        positionMilliseconds: Int,
        duration: Double?
    ) -> LibraryPlaybackHistorySnapshot {
        let markCompleted = shouldMarkLibraryPlaybackCompleted(
            videoPath: videoPath,
            positionMilliseconds: positionMilliseconds,
            duration: duration
        )
        if markCompleted {
            libraryPlaybackCompletedMilestoneVideoPath = videoPath
        }

        return LibraryPlaybackHistorySnapshot(
            videoPath: videoPath,
            positionMilliseconds: positionMilliseconds,
            duration: duration,
            markCompleted: markCompleted
        )
    }

    private func shouldMarkLibraryPlaybackCompleted(
        videoPath: String,
        positionMilliseconds: Int,
        duration: Double?
    ) -> Bool {
        guard libraryPlaybackCompletedMilestoneVideoPath != videoPath,
              let duration,
              duration.isFinite,
              duration > 0,
              let finishPointMilliseconds = SubtitlePlaybackFinishMetadata.finishPointMilliseconds(
                metadata: libraryPlaybackFinishMetadata,
                videoDuration: duration
              )
        else {
            return false
        }

        return positionMilliseconds >= finishPointMilliseconds
    }

    func libraryResumePositionMilliseconds(for video: LibraryVideo) -> Int {
        LibraryPlaybackIntentResolver.startPositionMilliseconds(
            history: libraryPlaybackHistory(for: video)
        )
    }

    func shouldRestartLibraryPlaybackFromBeginningOnPlay() -> Bool {
        guard case .library(let videoPath) = activePlaybackSource,
              let selectedLibraryVideo = library.selectedLibraryVideo,
              selectedLibraryVideo.videoPath == videoPath,
              let playbackViewModel = playback.playbackViewModel
        else {
            return false
        }

        let resolvedDuration = [
            playbackViewModel.duration,
            selectedLibraryVideo.duration
        ]
        .compactMap { $0 }
        .first { $0.isFinite && $0 > 0 }

        return LibraryPlaybackIntentResolver.shouldRestartFromBeginningOnPlay(
            hasNextVideo: libraryAdjacentVideo(offset: 1) != nil,
            currentTime: playbackViewModel.currentTime,
            duration: resolvedDuration
        )
    }

    func handlePlaybackFinishedNaturally() {
        guard case .library(let videoPath) = activePlaybackSource,
              library.selectedLibraryVideo?.videoPath == videoPath
        else {
            return
        }

        playback.playbackStatus = .paused
        guard !currentPlaybackItemLeftLibrary else {
            openFirstAvailablePlaybackItem(direction: .next)
            return
        }
        persistNaturallyCompletedLibraryPlayback(videoPath: videoPath)

        let nextVideo = libraryAdjacentVideo(offset: 1)
        let action = LibraryPlaybackIntentResolver.completionAction(
            hasNextVideo: nextVideo != nil
        )
        guard action == .playNextVideo, let nextVideo else {
            return
        }

        openLibraryVideo(
            nextVideo,
            savesCurrentPlaybackHistory: false
        )
    }

    private func persistNaturallyCompletedLibraryPlayback(videoPath: String) {
        let playbackViewModel = playback.playbackViewModel
        let resolvedDuration = [
            playbackViewModel?.duration,
            library.selectedLibraryVideo?.duration
        ]
        .compactMap { $0 }
        .first { $0.isFinite && $0 > 0 }
        playbackViewModel?.completeNaturalPlaybackAtEnd(
            fallbackDuration: resolvedDuration
        )
        let positionMilliseconds = resolvedDuration.map {
            max(0, Int(($0 * 1_000).rounded(.down)))
        } ?? max(
            0,
            Int(((playbackViewModel?.currentTime ?? 0) * 1_000).rounded(.down))
        )
        libraryPlaybackCompletedMilestoneVideoPath = videoPath
        pendingLibraryPlaybackHistoryPresentationVideoPaths.insert(videoPath)
        library.libraryPlaybackHistoryWriter.save(
            LibraryPlaybackHistorySnapshot(
                videoPath: videoPath,
                positionMilliseconds: positionMilliseconds,
                duration: resolvedDuration,
                markCompleted: true
            )
        )
    }

    func libraryPlaybackHistory(for video: LibraryVideo) -> LibraryPlaybackHistory? {
        guard let database = library.libraryDatabase else {
            return nil
        }
        library.libraryPlaybackHistoryWriter.flush()
        do {
            return try database.libraryPlaybackHistory(
                forVideoFile: URL.fromMediaPath(video.videoPath)
            )
        } catch {
            AppLogger.shared.error(
                .database,
                "Failed to load Library playback history",
                details: "error=\"\(error.localizedDescription)\""
            )
            return nil
        }
    }

    func openAdjacentLibraryVideo(offset: Int) {
        guard let target = libraryAdjacentVideo(offset: offset) else {
            return
        }

        openLibraryVideo(target)
    }

    func libraryNavigationAvailability(for video: LibraryVideo) -> (previous: Bool, next: Bool) {
        (
            previous: libraryAdjacentVideo(to: video, offset: -1) != nil,
            next: libraryAdjacentVideo(to: video, offset: 1) != nil
        )
    }

    func libraryAdjacentVideo(offset: Int) -> LibraryVideo? {
        guard isLibraryPlaybackActive,
              let selectedLibraryVideo = library.selectedLibraryVideo
        else {
            return nil
        }

        return libraryAdjacentVideo(to: selectedLibraryVideo, offset: offset)
    }

    func libraryAdjacentVideo(to selectedLibraryVideo: LibraryVideo, offset: Int) -> LibraryVideo? {
        let navigationVideos = library.libraryPlaybackNavigationVideos.contains { $0.videoPath == selectedLibraryVideo.videoPath }
            ? library.libraryPlaybackNavigationVideos
            : library.libraryVideos
        guard let currentIndex = navigationVideos.firstIndex(where: { $0.videoPath == selectedLibraryVideo.videoPath }) else {
            return nil
        }

        let targetIndex = currentIndex + offset
        guard navigationVideos.indices.contains(targetIndex) else {
            return nil
        }

        return navigationVideos[targetIndex]
    }

    func startLibraryPlaybackHistoryTracking(videoPath: String) {
        activePlaybackSource = .library(videoPath: videoPath)
        if let selectedLibraryVideo = library.selectedLibraryVideo,
           selectedLibraryVideo.videoPath == videoPath {
            let navigationAvailability = libraryNavigationAvailability(for: selectedLibraryVideo)
            setPlaybackChromeSnapshot(
                displayTitle: playback.chromeSnapshot.displayTitle,
                canGoPrevious: navigationAvailability.previous,
                canGoNext: navigationAvailability.next
            )
        }
        let videoFile = URL.fromMediaPath(videoPath)
        libraryPlaybackFinishMetadata = try? playbackSubtitleDatabase?
            .playbackFinishMetadata(forVideoFile: videoFile)
        libraryPlaybackCompletedMilestoneVideoPath = nil
        library.libraryPlaybackHistoryTask?.cancel()
        library.libraryPlaybackHistoryTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard !Task.isCancelled else {
                    return
                }

                self?.saveCurrentLibraryPlaybackHistory()
            }
        }
    }

    func stopLibraryPlaybackHistoryTracking() {
        library.libraryPlaybackHistoryTask?.cancel()
        library.libraryPlaybackHistoryTask = nil
        libraryPlaybackCompletedMilestoneVideoPath = nil
        libraryPlaybackFinishMetadata = nil
    }

    func recentLibraryWatchingItem(forFolderPath folderPath: String) -> RecentLibraryWatchingPresentation? {
        library.testRecentWatchingItems.first {
            $0.folderPath == folderPath && !$0.updatedAt.isEmpty
        }
    }

    func isLibraryFolderSummaryPlaybackEnabled(forFolderPath folderPath: String) -> Bool {
        guard let detail = library.completeLibraryFolderDetailsByPath[folderPath] else {
            return false
        }
        // A video the database holds can always be opened; a file missing on
        // disk is the player's load failure, not a reason to refuse entry.
        return recentLibraryWatchingItem(forFolderPath: folderPath) != nil || !detail.videos.isEmpty
    }

    @discardableResult
    func openLibraryFolderSummaryPlayback(forFolderPath folderPath: String) -> Bool {
        guard let detail = library.completeLibraryFolderDetailsByPath[folderPath] else {
            return false
        }
        if let recentItem = recentLibraryWatchingItem(forFolderPath: folderPath) {
            Task {
                await openRecentLibraryWatching(recentItem)
            }
            return true
        }
        guard let firstVideo = detail.videos.first else {
            return false
        }
        library.prepareLibraryNavigationVideos(detail.videos)
        openLibraryVideo(
            firstVideo.libraryVideo,
            displayTitle: firstVideo.displayTitle
        )
        return true
    }
}
