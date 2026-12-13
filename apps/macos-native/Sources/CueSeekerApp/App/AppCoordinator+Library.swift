import AppKit
import Foundation
import CueSeekerCore
import CueSeekerPlayback

@MainActor
extension AppCoordinator {
    func openPreviousLibraryVideo() {
        openLibraryVideoNavigation(direction: .previous, offset: -1)
    }

    func openNextLibraryVideo() {
        openLibraryVideoNavigation(direction: .next, offset: 1)
    }

    private func openLibraryVideoNavigation(
        direction: SearchResultNavigationDirection,
        offset: Int
    ) {
        guard !currentPlaybackItemLeftLibrary else {
            openFirstAvailablePlaybackItem(direction: direction)
            return
        }
        guard let selectedLibraryVideo = library.selectedLibraryVideo else {
            playback.playbackViewModel?.showLibraryNavigationFeedback(
                direction: direction,
                hasResult: false
            )
            return
        }
        let step = library.libraryNavigationStep(from: selectedLibraryVideo, offset: offset)
        playback.playbackViewModel?.showLibraryNavigationFeedback(
            direction: direction,
            hasResult: step.target != nil,
            position: step.targetPosition ?? step.currentPosition,
            totalCount: step.totalCount
        )
        if let target = step.target {
            openLibraryVideo(target)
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

    func openLibraryFolderInFile(folderPath: String) {
        let standardizedFolder = URL.fromMediaPath(folderPath).mediaPath
        guard let rootURL = deepestSelectedRoot(containing: standardizedFolder),
              let detail = try? library.libraryDatabase?.completeLibraryFolderDetail(folderPath: standardizedFolder),
              !detail.videos.isEmpty
        else {
            toast.show(LibraryToastRequest.folderNotInLibrary)
            return
        }

        library.refreshFileOnReappearanceIfNeeded()
        let rootPath = rootURL.mediaPath
        let normalizedFolder = MediaFolderPathMatching.normalizedFolderPath(detail.folderPath)
        let normalizedRoot = MediaFolderPathMatching.normalizedFolderPath(rootPath)
        if normalizedFolder == normalizedRoot {
            library.pendingFileScrollTarget = .rootFolder(folderPath: rootPath)
            navigateWorkbench(
                to: .file,
                trigger: "view_in_file"
            )
        } else {
            library.pendingFileScrollTarget = .subfolder(
                rootPath: rootPath,
                folderPath: detail.folderPath
            )
            library.loadFileSubfolders(rootPath: rootPath)
            navigateWorkbench(
                to: .fileFolder(rootPath: rootPath),
                trigger: "view_in_file"
            )
        }
    }

    func openLibraryVideoInFile(videoPath: String) {
        let standardizedVideoPath = URL.fromMediaPath(videoPath).mediaPath
        let folderPath = URL.fromMediaPath(standardizedVideoPath)
            .deletingLastPathComponent()
            .mediaPath
        guard let rootURL = deepestSelectedRoot(containing: standardizedVideoPath),
              let detail = try? library.libraryDatabase?.completeLibraryFolderDetail(folderPath: folderPath),
              detail.videos.contains(where: {
                  URL.fromMediaPath($0.videoPath).mediaPath == standardizedVideoPath
              })
        else {
            toast.show(LibraryToastRequest.videoNotInLibrary)
            return
        }

        library.pendingFileScrollTarget = .episode(
            folderPath: detail.folderPath,
            videoPath: standardizedVideoPath
        )
        navigateToFileFolder(rootURL: rootURL, folderPath: detail.folderPath)
    }

    private func deepestSelectedRoot(containing mediaPath: String) -> URL? {
        indexing.selectedFolders
            .filter { MediaFolderPathMatching.path(mediaPath, isUnder: $0) }
            .max(by: { $0.mediaPath.count < $1.mediaPath.count })
    }

    private func navigateToFileFolder(rootURL: URL, folderPath: String) {
        library.refreshFileOnReappearanceIfNeeded()
        let rootPath = rootURL.mediaPath
        let normalizedFolder = MediaFolderPathMatching.normalizedFolderPath(folderPath)
        let normalizedRoot = MediaFolderPathMatching.normalizedFolderPath(rootPath)
        if normalizedFolder == normalizedRoot {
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

    func openFileFolderInLibrary(folderPath: String) {
        let standardizedFolder = URL.fromMediaPath(folderPath).mediaPath
        guard indexing.selectedFolders.contains(where: {
                MediaFolderPathMatching.path(standardizedFolder, isUnder: $0)
            }),
            let detail = try? library.libraryDatabase?.completeLibraryFolderDetail(folderPath: standardizedFolder),
            !detail.videos.isEmpty
        else {
            toast.show(LibraryToastRequest.folderNotInLibrary)
            return
        }

        library.pendingLibraryEpisodeScrollTarget = nil
        library.refreshLibraryOnReappearanceIfNeeded()
        navigateWorkbench(
            to: .libraryFolder(folderPath: detail.folderPath),
            trigger: "view_in_library"
        )
    }

    func openFileVideoInLibrary(videoPath: String) {
        openFileEpisodeInLibrary(
            videoPath: videoPath,
            requiredSubtitlePath: nil,
            missingToast: LibraryToastRequest.videoNotInLibrary
        )
    }

    func openFileSubtitleInLibrary(subtitlePath: String, videoPath: String) {
        openFileEpisodeInLibrary(
            videoPath: videoPath,
            requiredSubtitlePath: subtitlePath,
            missingToast: LibraryToastRequest.subtitleNotInLibrary
        )
    }

    private func openFileEpisodeInLibrary(
        videoPath: String,
        requiredSubtitlePath: String?,
        missingToast: ToastRequest
    ) {
        let standardizedVideoPath = URL.fromMediaPath(videoPath).mediaPath
        let folderPath = URL.fromMediaPath(standardizedVideoPath)
            .deletingLastPathComponent()
            .mediaPath
        if let requiredSubtitlePath {
            let standardizedSubtitlePath = URL.fromMediaPath(requiredSubtitlePath).mediaPath
            let hasActiveSubtitle = playback.recordedSubtitles(forVideoPath: standardizedVideoPath)?
                .subtitles
                .contains(where: {
                    URL.fromMediaPath($0.subtitlePath).mediaPath == standardizedSubtitlePath
                }) ?? false
            guard hasActiveSubtitle else {
                toast.show(missingToast)
                return
            }
        }
        guard indexing.selectedFolders.contains(where: {
                MediaFolderPathMatching.path(standardizedVideoPath, isUnder: $0)
            }),
            let detail = try? library.libraryDatabase?.completeLibraryFolderDetail(folderPath: folderPath),
            let matchedVideo = detail.videos.first(where: {
                URL.fromMediaPath($0.videoPath).mediaPath == standardizedVideoPath
            })
        else {
            toast.show(missingToast)
            return
        }

        library.pendingLibraryEpisodeScrollTarget = EpisodeScrollTarget(
            folderPath: detail.folderPath,
            videoPath: matchedVideo.videoPath
        )
        library.refreshLibraryOnReappearanceIfNeeded()
        navigateWorkbench(
            to: .libraryFolder(folderPath: detail.folderPath),
            trigger: "view_in_library"
        )
    }

    func openFileObjectPlayback(
        _ object: IndexedContentObject,
        inFolderPath folderPath: String,
        subtitle: IndexedContentSubtitle? = nil
    ) {
        let standardizedFolder = URL.fromMediaPath(folderPath).mediaPath
        let folderDetail = (try? library.libraryDatabase?.completeLibraryFolderDetail(folderPath: standardizedFolder))
            ?? library.completeLibraryFolderDetailsByPath[standardizedFolder]
            ?? library.completeLibraryFolderDetailsByPath[folderPath]
        let targetVideoPath = URL.fromMediaPath(object.videoPath).mediaPath
        let matchedPresentation = folderDetail?.videos.first(where: {
            URL.fromMediaPath($0.videoPath).mediaPath == targetVideoPath
        })
        if let folderDetail {
            library.prepareLibraryNavigationVideos(folderDetail.videos)
        } else {
            library.libraryPlaybackNavigationVideos = []
        }

        let fallbackSubtitle = subtitle ?? object.subtitles.first
        let fallbackSubtitlePath = fallbackSubtitle?.path ?? ""
        let fallbackSubtitleFormat = SubtitleFormat(
            fileExtension: URL.fromMediaPath(fallbackSubtitlePath).pathExtension
        ) ?? .srt
        let libraryVideo = matchedPresentation?.libraryVideo ?? LibraryVideo(
            videoFileID: object.id,
            subtitleFileID: fallbackSubtitle?.id,
            videoPath: object.videoPath,
            videoName: object.videoName,
            duration: object.duration,
            subtitlePath: fallbackSubtitlePath,
            subtitleFormat: fallbackSubtitleFormat
        )
        let explicitSubtitle = subtitle.map { item in
            VideoSubtitle(
                subtitleFileID: item.id,
                subtitlePath: item.path,
                format: SubtitleFormat(
                    fileExtension: URL.fromMediaPath(item.path).pathExtension
                ) ?? .srt
            )
        }
        openLibraryVideo(
            libraryVideo,
            displayTitle: matchedPresentation?.displayTitle ?? object.displayTitle,
            explicitSubtitle: explicitSubtitle
        )
    }

    func openLibraryVideo(
        _ video: LibraryVideo,
        displayTitle: String? = nil,
        explicitSubtitle: VideoSubtitle? = nil,
        savesCurrentPlaybackHistory: Bool = true
    ) {
        let probeContext = preparePlaybackOpenContext(
            savesCurrentPlaybackHistory: savesCurrentPlaybackHistory,
            forcesKeyboardFocusClear: true
        )
        playback.clearPlaylistSource()
        activePlaybackSource = .library(videoPath: video.videoPath)
        let isUnderSelectedFolder = indexing.selectedFolders.contains(where: {
            MediaFolderPathMatching.path(video.videoPath, isUnder: $0)
        })
        let targetSubtitle: VideoSubtitle?
        if isUnderSelectedFolder {
            if let explicitSubtitle {
                let targetPath = URL.fromMediaPath(explicitSubtitle.subtitlePath).mediaPath
                targetSubtitle = playback.recordedSubtitles(forVideoPath: video.videoPath)?
                    .subtitles
                    .first(where: {
                        URL.fromMediaPath($0.subtitlePath).mediaPath == targetPath
                    })
            } else {
                targetSubtitle = playback.defaultPlaybackSubtitle(forVideoPath: video.videoPath)
            }
        } else {
            targetSubtitle = nil
        }
        let itemInLibrary = targetSubtitle != nil
        currentPlaybackItemLeftLibrary = !itemInLibrary
        playback.playbackSubtitle = targetSubtitle
        library.selectedLibraryVideo = video
        search.selectResult(nil)
        search.reclaimUnusedCueContent()
        excerpt.selectedExcerpt = nil
        let navigationAvailability = library.libraryNavigationAvailability(for: video)
        let title = resolvedPlaybackTopbarTitle(
            forVideoPath: video.videoPath,
            fallbackVideoName: video.videoName
        )
        setPlaybackChromeSnapshot(
            displayTitle: title.displayTitle,
            displayTitleBaseName: title.baseName,
            displayTitlePreservedSuffix: title.preservedSuffix,
            canGoPrevious: navigationAvailability.previous,
            canGoNext: navigationAvailability.next
        )
        let existingHistory = itemInLibrary ? library.libraryPlaybackHistory(for: video) : nil
        let startMilliseconds = itemInLibrary
            ? LibraryPlaybackIntentResolver.startPositionMilliseconds(history: existingHistory)
            : 0
        completePlaybackOpen(
            itemInLibrary: itemInLibrary,
            videoPath: video.videoPath,
            subtitlePath: targetSubtitle?.subtitlePath ?? video.subtitlePath,
            startMilliseconds: startMilliseconds,
            probeFromSurface: probeContext.fromSurface,
            probeToSurface: "playback_library",
            probeTrigger: "open_library_video",
            probeStartedAt: probeContext.startedAt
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

    func recordRecentLibraryWatching(
        for video: LibraryVideo,
        existingHistory preloadedHistory: LibraryPlaybackHistory?? = nil,
        refreshPresentation: Bool = true
    ) {
        guard !currentPlaybackItemLeftLibrary else {
            return
        }
        let existingHistory = preloadedHistory ?? library.libraryPlaybackHistory(for: video)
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
        playback.ensurePlayerInitialized()
        let rawCodec = playback.resolvedOpenVideoPlaybackMetadata(forVideoPath: video.videoPath).codec
        let targetDecodeMode = playback.prepareDecodeModeForPlayback(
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
        playback.clearCueAutoStopPlayback()
        stopLibraryPlaybackHistoryTracking()
        activePlaybackSource = .library(videoPath: video.videoPath)
        playback.playbackSubtitle = resolvedSubtitle ?? playback.defaultPlaybackSubtitle(forVideoPath: video.videoPath)
        playback.playbackStatus = .opening
        playback.clearError(on: .video)
        playback.clearError(on: .notInLibrary)
        let startMilliseconds = resolvedStartMilliseconds ?? library.libraryResumePositionMilliseconds(for: video)
        if !didPrepareTransition {
            playback.preparePlaybackTransition(
                forVideoPath: video.videoPath,
                startMilliseconds: startMilliseconds,
                subtitleCues: [],
                resetsLoadingTimer: false
            )
        }

        do {
            let videoURL = URL.fromMediaPath(video.videoPath)
            let openMetadata = playback.resolvedOpenVideoPlaybackMetadata(forVideoPath: video.videoPath)
            let request = try PlaybackRequest(
                videoURL: videoURL,
                startMilliseconds: startMilliseconds,
                subtitleSource: playback.loadablePlaybackSubtitleSource(
                    playback.playbackSubtitleSource(
                        forSubtitleFile: URL.fromMediaPath(playback.playbackSubtitle?.subtitlePath ?? video.subtitlePath),
                        format: playback.playbackSubtitle?.format ?? video.subtitleFormat,
                        videoPath: video.videoPath,
                        startingAtMilliseconds: startMilliseconds,
                        fallbackEndMilliseconds: startMilliseconds
                    )
                ),
                audioTrackIndex: openMetadata.defaultAudioTrackIndex,
                expectedVideoSize: openMetadata.expectedVideoSize,
                precheckedVideoFileExists: playback.precheckedPlaybackMediaAvailability?.videoExistence(
                    forMediaPath: videoURL.mediaPath
                )
            )

            guard let player = playback.player else {
                throw PlaybackError.playbackPlayerUnavailable
            }

            let pausesAfterFirstFrame = playback.pausesOpeningAfterFirstFrame
            let generation: UInt
            if playback.canSeekInOpenVideo(for: request) {
                generation = try player.seek(
                    toMilliseconds: request.startMilliseconds,
                    subtitleSource: request.subtitleSource,
                    pauseAfterFirstFrame: pausesAfterFirstFrame
                )
            } else {
                generation = try player.open(
                    request,
                    pauseAfterFirstFrame: pausesAfterFirstFrame
                )
            }

            playback.playbackViewModel?.bindPendingPresentation(to: generation)
            startLibraryPlaybackHistoryTracking(videoPath: video.videoPath)
            return true
        } catch {
            playback.handlePlaybackOpenFailure(error, videoPath: video.videoPath)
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
        guard libraryPlaybackCompletedMilestoneVideoPath != videoPath else {
            return false
        }

        return LibraryPlaybackIntentResolver.shouldMarkPlaybackCompleted(
            positionMilliseconds: positionMilliseconds,
            duration: duration,
            finishMetadata: libraryPlaybackFinishMetadata
        )
    }

    func resolvedCurrentPlaybackDuration() -> Double? {
        let libraryDuration: Double? = if case .library(let videoPath) = activePlaybackSource,
                                          library.selectedLibraryVideo?.videoPath == videoPath {
            library.selectedLibraryVideo?.duration
        } else { nil }
        return [playback.playbackViewModel?.duration, libraryDuration]
            .compactMap { $0 }
            .first { $0.isFinite && $0 > 0 }
    }

    func isCurrentPlaybackAtVideoEnd() -> Bool {
        guard let viewModel = playback.playbackViewModel else { return false }
        return LibraryPlaybackIntentResolver.isAtVideoEnd(
            currentTime: viewModel.effectivePlaybackTime,
            duration: resolvedCurrentPlaybackDuration()
        )
    }

    func resolvedPlaybackResumeAction() -> PlaybackResumeAtEndAction {
        guard let playbackViewModel = playback.playbackViewModel else {
            return .resumeNormalPlayback
        }
        let isVideoPlaylist: Bool
        let hasNextVideo: Bool
        if case .library(let videoPath) = activePlaybackSource,
           let selectedLibraryVideo = library.selectedLibraryVideo,
           selectedLibraryVideo.videoPath == videoPath {
            isVideoPlaylist = true
            hasNextVideo = currentPlaybackItemLeftLibrary
                ? hasAvailablePlaybackItem
                : (libraryAdjacentVideo(offset: 1) != nil)
        } else {
            isVideoPlaylist = false
            hasNextVideo = false
        }

        return LibraryPlaybackIntentResolver.resumeAction(
            isVideoPlaylist: isVideoPlaylist,
            hasNextVideo: hasNextVideo,
            autoPlayNextVideoEnabled: settings.autoPlayNextVideoEnabled,
            currentTime: playbackViewModel.effectivePlaybackTime,
            duration: resolvedCurrentPlaybackDuration()
        )
    }

    @discardableResult
    func handlePlaybackFinishedNaturally(
        preservesPendingPresentation: Bool = false
    ) -> Bool {
        if hasPlaybackSelection {
            playback.playbackStatus = .paused
        }
        guard case .library(let videoPath) = activePlaybackSource,
              library.selectedLibraryVideo?.videoPath == videoPath
        else {
            return false
        }

        if currentPlaybackItemLeftLibrary {
            guard settings.autoPlayNextVideoEnabled else {
                return false
            }
            let willSwitch = hasAvailablePlaybackItem
            if willSwitch {
                playback.playbackViewModel?.clearFeedback()
            }
            openFirstAvailablePlaybackItem(direction: .next)
            return willSwitch
        }
        persistNaturallyCompletedLibraryPlayback(
            videoPath: videoPath,
            preservesPendingPresentation: preservesPendingPresentation
        )

        let nextVideo = libraryAdjacentVideo(offset: 1)
        let action = LibraryPlaybackIntentResolver.completionAction(
            hasNextVideo: nextVideo != nil,
            autoPlayNextVideoEnabled: settings.autoPlayNextVideoEnabled
        )
        guard action == .playNextVideo, let nextVideo else {
            return false
        }

        playback.playbackViewModel?.clearFeedback()
        openLibraryVideo(
            nextVideo,
            savesCurrentPlaybackHistory: false
        )
        return true
    }

    func persistNaturallyCompletedLibraryPlayback(
        videoPath: String,
        preservesPendingPresentation: Bool = false
    ) {
        let playbackViewModel = playback.playbackViewModel
        let resolvedDuration = resolvedCurrentPlaybackDuration()
        if !preservesPendingPresentation {
            playbackViewModel?.completeNaturalPlaybackAtEnd(
                fallbackDuration: resolvedDuration
            )
        }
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

    func libraryAdjacentVideo(offset: Int) -> LibraryVideo? {
        guard isLibraryPlaybackActive,
              let selectedLibraryVideo = library.selectedLibraryVideo
        else {
            return nil
        }

        return library.libraryAdjacentVideo(to: selectedLibraryVideo, offset: offset)
    }

    func startLibraryPlaybackHistoryTracking(videoPath: String) {
        activePlaybackSource = .library(videoPath: videoPath)
        if let selectedLibraryVideo = library.selectedLibraryVideo,
           selectedLibraryVideo.videoPath == videoPath {
            let navigationAvailability = library.libraryNavigationAvailability(for: selectedLibraryVideo)
            setPlaybackChromeSnapshot(
                displayTitle: playback.chromeSnapshot.displayTitle,
                canGoPrevious: navigationAvailability.previous,
                canGoNext: navigationAvailability.next
            )
        }
        let videoFile = URL.fromMediaPath(videoPath)
        libraryPlaybackFinishMetadata = try? playback.playbackSubtitleDatabase?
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

    @discardableResult
    func openLibraryFolderSummaryPlayback(forFolderPath folderPath: String) -> Bool {
        library.libraryPlaybackHistoryWriter.flush()
        let resolvedDetail = library.completeLibraryFolderDetailsByPath[folderPath]
            ?? (try? library.libraryDatabase?.completeLibraryFolderDetail(folderPath: folderPath))
        guard let detail = resolvedDetail, let firstVideo = detail.videos.first else {
            let probeContext = preparePlaybackOpenContext(forcesKeyboardFocusClear: true)
            playback.clearPlaylistSource()
            activePlaybackSource = .library(videoPath: folderPath)
            currentPlaybackItemLeftLibrary = true
            playback.playbackSubtitle = nil
            library.selectedLibraryVideo = nil
            library.libraryPlaybackNavigationVideos = []
            search.selectResult(nil)
            excerpt.selectedExcerpt = nil
            let folderTitle = library.completeLibraryFolderSummaries
                .first(where: { $0.folderPath == folderPath })?.folderTitle
                ?? URL.fromMediaPath(folderPath).lastPathComponent
            setPlaybackChromeSnapshot(
                displayTitle: folderTitle,
                displayTitleBaseName: folderTitle,
                displayTitlePreservedSuffix: "",
                canGoPrevious: false,
                canGoNext: false
            )
            completePlaybackOpen(
                itemInLibrary: false,
                videoPath: folderPath,
                subtitlePath: nil,
                startMilliseconds: 0,
                probeFromSurface: probeContext.fromSurface,
                probeToSurface: "playback_library",
                probeTrigger: "open_library_folder_summary",
                probeStartedAt: probeContext.startedAt,
                openAction: {}
            )
            return false
        }
        library.prepareLibraryNavigationVideos(detail.videos)
        if let recentItem = detail.recentWatchingPresentation(includesNeverPlayed: false) {
            openLibraryVideo(
                recentItem.libraryVideo,
                displayTitle: recentItem.displayTitle
            )
            return true
        }
        openLibraryVideo(
            firstVideo.libraryVideo,
            displayTitle: firstVideo.displayTitle
        )
        return true
    }
}
