import AppKit
import Foundation
import Testing
import CueSeekerCore
import CueSeekerPlayback
@testable import CueSeekerApp

@MainActor
@Test
func playbackViewModelForwardsAutoStopBoundary() async throws {
    try await withTemporarySegmentCompletionApp { app, _ in
        app.userDefaults.set(0.0, forKey: PlaybackStore.playbackVolumeKey)
        app.playback.ensurePlayerInitialized()
        let player = try #require(app.playback.player)
        let viewModel = try #require(app.playback.playbackViewModel)
        app.playback.setTestPlaybackReady(playing: true)
        app.playback.activateCueAutoStopBoundary(
            PlaybackAutoStopBoundary(startMilliseconds: 1_000, endMilliseconds: 2_500)
        )

        viewModel.player(player, didReachAutoStopBoundaryAtMilliseconds: 2_500)
        await Task.yield()

        #expect(app.playback.cueAutoPauseState == .reached)
        #expect(app.playback.playbackStatus == .paused)
        #expect(!viewModel.isPlaying)
    }
}

@MainActor
@Test
func playbackViewModelForwardsNaturalPlaybackCompletion() async throws {
    try await withTemporarySegmentCompletionApp { app, _ in
        app.userDefaults.set(0.0, forKey: PlaybackStore.playbackVolumeKey)
        app.playback.ensurePlayerInitialized()
        let player = try #require(app.playback.player)
        let viewModel = try #require(app.playback.playbackViewModel)
        player.decodeMode = .software
        defer {
            app.stopLibraryPlaybackHistoryTracking()
            try? player.stop()
        }

        let syntheticVideo = LibraryVideo(
            videoPath: "/Media/SyntheticComplete.mkv",
            videoName: "SyntheticComplete",
            duration: 100.0,
            subtitlePath: "/Media/SyntheticComplete.srt",
            subtitleFormat: .srt
        )
        app.library.libraryPlaybackNavigationVideos = [syntheticVideo]
        app.library.selectedLibraryVideo = syntheticVideo
        app.startLibraryPlaybackHistoryTracking(videoPath: syntheticVideo.videoPath)

        app.playback.setTestPlaybackReady(playing: true)
        viewModel.player(player, didUpdateDuration: 100.0)
        viewModel.player(player, didUpdateTimePosition: 99.96)
        viewModel.player(player, didUpdatePaused: false)
        viewModel.playerDidFinishPlayback(player)
        await Task.yield()
        app.library.libraryPlaybackHistoryWriter.flush()

        #expect(app.playback.controlState.mediaPhase == .atEnd)
        #expect(!viewModel.isPlaying)
        #expect(viewModel.currentTime == 100.0)
        #expect(viewModel.displayedCurrentTime == 100.0)
        let syntheticHistory = try #require(
            try app.library.libraryDatabase?.libraryPlaybackHistory(
                forVideoFile: URL(fileURLWithPath: syntheticVideo.videoPath)
            )
        )
        #expect(syntheticHistory.watchState == .finished)

        // Paused seek at end (with pending presentation) clears pending state without firing natural completion.
        let pausedVideo = LibraryVideo(
            videoPath: "/Media/PausedAtEnd.mkv",
            videoName: "PausedAtEnd",
            duration: 100.0,
            subtitlePath: "/Media/PausedAtEnd.srt",
            subtitleFormat: .srt
        )
        let shouldNotAdvanceVideo = LibraryVideo(
            videoPath: "/Media/PausedAtEndNext.mkv",
            videoName: "PausedAtEndNext",
            duration: 100.0,
            subtitlePath: "/Media/PausedAtEndNext.srt",
            subtitleFormat: .srt
        )
        app.library.libraryPlaybackNavigationVideos = [pausedVideo, shouldNotAdvanceVideo]
        app.library.selectedLibraryVideo = pausedVideo
        app.startLibraryPlaybackHistoryTracking(videoPath: pausedVideo.videoPath)
        app.playback.setTestPlaybackReady(playing: false)
        viewModel.preparePresentationTransition(to: 100.0, expectsPausedFirstFrame: true)
        viewModel.bindPendingPresentation(to: 42)
        viewModel.player(player, didUpdatePaused: true)
        viewModel.playerDidFinishPlayback(player)
        await Task.yield()

        #expect(app.library.selectedLibraryVideo == pausedVideo)
        #expect(!viewModel.isPlaying)
        #expect(viewModel.currentTime == 100.0)
        #expect(viewModel.displayedCurrentTime == 100.0)
        #expect(!viewModel.isLoadingFeedbackVisible)

        // End-to-end native callback order: natural playback through real muted PlaybackPlayer
        // settles natural completion, while paused seek to end stays paused without triggering it.
        guard let ffmpegURL = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg", "/usr/bin/ffmpeg"]
            .map(URL.init(fileURLWithPath:))
            .first(where: { FileManager.default.isExecutableFile(atPath: $0.path) })
        else {
            return
        }

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("CueSeekerNaturalCompletion-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let mediaURL = directory.appendingPathComponent("natural-completion.mkv")
        let process = Process()
        process.executableURL = ffmpegURL
        process.arguments = [
            "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "testsrc2=duration=1:size=160x90:rate=24",
            "-f", "lavfi", "-i", "sine=frequency=440:duration=1",
            "-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv420p",
            "-c:a", "aac", "-shortest", "-y",
            mediaURL.path
        ]
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)

        let realVideo = LibraryVideo(
            videoPath: mediaURL.path,
            videoName: "natural-completion",
            duration: 1.0,
            subtitlePath: directory.appendingPathComponent("natural-completion.srt").path,
            subtitleFormat: .srt
        )
        app.library.libraryPlaybackNavigationVideos = [realVideo]
        app.library.selectedLibraryVideo = realVideo
        app.startLibraryPlaybackHistoryTracking(videoPath: realVideo.videoPath)

        viewModel.prepareNewVideoOpening(to: 0)
        let openGeneration = try player.open(
            PlaybackRequest(videoURL: mediaURL, startMilliseconds: 0),
            pauseAfterFirstFrame: false
        )
        viewModel.bindPendingPresentation(to: openGeneration)

        let naturalDeadline = Date().addingTimeInterval(5)
        while Date() < naturalDeadline && app.playback.controlState.mediaPhase != .atEnd {
            try? await Task.sleep(nanoseconds: 25_000_000)
        }
        app.library.libraryPlaybackHistoryWriter.flush()
        #expect(app.playback.controlState.mediaPhase == .atEnd)
        #expect(!viewModel.isPlaying)
        #expect(viewModel.duration > 0)
        #expect(viewModel.currentTime >= viewModel.duration)
        #expect(viewModel.displayedCurrentTime == viewModel.currentTime)
        let realHistory = try #require(
            try app.library.libraryDatabase?.libraryPlaybackHistory(forVideoFile: mediaURL)
        )
        #expect(realHistory.watchState == .finished)

        let endMilliseconds = max(1_000, Int((viewModel.duration * 1_000).rounded(.up)))
        let secondVideo = LibraryVideo(
            videoPath: "/Media/ShouldNotAutoAdvanceOnPausedSeek.mkv",
            videoName: "Next",
            duration: 10.0,
            subtitlePath: "/Media/ShouldNotAutoAdvanceOnPausedSeek.srt",
            subtitleFormat: .srt
        )
        app.library.libraryPlaybackNavigationVideos = [realVideo, secondVideo]
        viewModel.preparePresentationTransition(to: viewModel.duration, expectsPausedFirstFrame: true)
        let pausedEndGeneration = try player.seek(
            toMilliseconds: endMilliseconds,
            pauseAfterFirstFrame: true
        )
        viewModel.bindPendingPresentation(to: pausedEndGeneration)
        try? await Task.sleep(nanoseconds: 300_000_000)
        #expect(app.library.selectedLibraryVideo == realVideo)
        #expect(!viewModel.isPlaying)
        #expect(!viewModel.isLoadingFeedbackVisible)
    }
}

@MainActor
@Test
func playbackViewModelHoldsSubtitlePresentationAtCueInteriorTimestamp() {
    let player = PlaybackPlayer()
    let viewModel = PlaybackViewModel(player: player)
    viewModel.setSubtitleCues(
        [
            PlaybackSubtitleCue(
                startMilliseconds: 1_000,
                endMilliseconds: 2_500,
                text: "hello"
            )
        ],
        currentTimeMilliseconds: 2_500
    )

    #expect(viewModel.activeSubtitleText == nil)

    viewModel.holdSubtitlePresentation(atMilliseconds: 2_499)

    #expect(viewModel.activeSubtitleText == "hello")

    viewModel.clearSubtitlePresentationHold()

    #expect(viewModel.activeSubtitleText == nil)
}

@MainActor
@Test
func appCoordinatorMarksSearchCueAutoPauseAsPaused() async throws {
    try await withTemporarySegmentCompletionApp { app, _ in
        app.playback.ensurePlayerInitialized()
        app.activePlaybackSource = .search
        app.playback.setTestPlaybackReady(playing: true)
        app.search.selectResult(SubtitleSearchResult(
            entryID: 1,
            subtitlePath: "/Media/Segment.srt",
            subtitleFormat: .srt,
            videoPath: "/Media/Segment.mkv",
            videoName: "Segment",
            startMilliseconds: 1_000,
            endMilliseconds: 2_500,
            content: "hello",
            cueLines: ["hello"]
        ))
        app.playback.beginCueAutoStopPlayback()
        let boundary = app.playback.configureCueAutoStopBoundary(
            startMilliseconds: 1_000,
            endMilliseconds: 2_500
        )

        app.playback.handleCueAutoStopBoundaryReached(
            endMilliseconds: try #require(boundary?.endMilliseconds)
        )

        #expect(app.playback.playbackStatus == .paused)
        #expect(app.playback.cueAutoPauseState == .reached)
        #expect(app.playback.autoSwitchCueSequenceTask == nil)
        #expect(app.playback.playbackViewModel?.feedback == nil)
    }
}

@MainActor
@Test
func cueRepeatEligibilityUsesOverlayDefaultCueSelectionAcrossAllSourcesAndAutoSwitchStates() async throws {
    try await withTemporarySegmentCompletionApp { app, database in
        let subtitleURL = URL(fileURLWithPath: "/Media/Segment.srt")
        let videoURL = URL(fileURLWithPath: "/Media/Segment.mkv")
        try database.replaceEntries(
            subtitleFile: subtitleURL,
            videoFile: videoURL,
            entries: [
                SubtitleEntry(
                    sequenceNumber: 1,
                    startTimecode: "00:00:01,000",
                    endTimecode: "00:00:02,500",
                    startMilliseconds: 1_000,
                    endMilliseconds: 2_500,
                    text: "first cue"
                ),
                SubtitleEntry(
                    sequenceNumber: 2,
                    startTimecode: "00:00:04,000",
                    endTimecode: "00:00:05,500",
                    startMilliseconds: 4_000,
                    endMilliseconds: 5_500,
                    text: "second cue"
                )
            ]
        )

        let result = SubtitleSearchResult(
            entryID: 1,
            subtitleFileID: nil,
            subtitlePath: subtitleURL.path,
            subtitleFormat: .srt,
            videoPath: videoURL.path,
            videoName: "Segment",
            startMilliseconds: 1_000,
            endMilliseconds: 2_500,
            content: "first cue",
            cueLines: ["first cue"]
        )
        app.playback.isPlaybackSurfaceExpanded = true
        app.activePlaybackSource = .search
        app.search.selectResult(result)
        app.settings.autoSwitchToNextCuesInPlaylistEnabled = false
        app.playback.beginCueAutoStopPlayback()

        // 1. Before first cue -> falls back to the first cue in the subtitle file (1_000ms).
        #expect(app.playback.cueRepeatStartMilliseconds(at: 0.500) == 1_000)
        // 2. Active inside first cue [1_000, 2_500) -> selects first cue (1_000ms).
        #expect(app.playback.cueRepeatStartMilliseconds(at: 1.000) == 1_000)
        #expect(app.playback.cueRepeatStartMilliseconds(at: 2.499) == 1_000)
        // 3. In the gap between first cue and second cue [2_500, 4_000) -> falls back to nearest preceding cue (1_000ms).
        #expect(app.playback.cueRepeatStartMilliseconds(at: 2.500) == 1_000)
        #expect(app.playback.cueRepeatStartMilliseconds(at: 3.200) == 1_000)
        // 4. Active inside second cue [4_000, 5_500) and after it -> selects second cue (4_000ms).
        #expect(app.playback.cueRepeatStartMilliseconds(at: 4.000) == 4_000)
        #expect(app.playback.cueRepeatStartMilliseconds(at: 6.000) == 4_000)

        // 5. Still available when Auto Switch is enabled.
        app.settings.autoSwitchToNextCuesInPlaylistEnabled = true
        app.playback.beginCueAutoStopPlayback()
        #expect(app.playback.cueRepeatStartMilliseconds(at: 1.500) == 1_000)
        #expect(app.playback.cueRepeatStartMilliseconds(at: 3.000) == 1_000)
        #expect(app.playback.cueRepeatStartMilliseconds(at: 4.500) == 4_000)

        // 6. Still available during Library video playback.
        app.search.selectResult(nil)
        app.library.selectedLibraryVideo = LibraryVideo(
            videoPath: videoURL.path,
            videoName: "Segment",
            duration: 100,
            subtitlePath: subtitleURL.path,
            subtitleFormat: .srt
        )
        app.activePlaybackSource = .library(videoPath: videoURL.path)
        #expect(app.playback.cueRepeatStartMilliseconds(at: 0.200) == 1_000)
        #expect(app.playback.cueRepeatStartMilliseconds(at: 3.500) == 1_000)
        #expect(app.playback.cueRepeatStartMilliseconds(at: 4.800) == 4_000)
    }
}

@MainActor
@Test
func preTarget2msFrameCommitAndIEEE754RoundtripNeverRollbackRepeatOrOverlaySelectionToPreviousCue() async throws {
    try await withTemporarySegmentCompletionApp { app, database in
        app.playback.ensurePlayerInitialized()
        let subtitleURL = URL(fileURLWithPath: "/Media/Violet-Ep05.ass")
        let videoURL = URL(fileURLWithPath: "/Media/Violet-Ep05.mkv")
        try database.replaceEntries(
            subtitleFile: subtitleURL,
            videoFile: videoURL,
            entries: [
                SubtitleEntry(
                    sequenceNumber: 1,
                    startTimecode: "0:00:02.01",
                    endTimecode: "0:00:03.50",
                    startMilliseconds: 2_010,
                    endMilliseconds: 3_500,
                    text: "early cue"
                ),
                SubtitleEntry(
                    sequenceNumber: 2,
                    startTimecode: "0:00:16.08",
                    endTimecode: "0:00:17.50",
                    startMilliseconds: 16_080,
                    endMilliseconds: 17_500,
                    text: "ieee-754 boundary cue"
                ),
                SubtitleEntry(
                    sequenceNumber: 3,
                    startTimecode: "0:18:16.08",
                    endTimecode: "0:18:17.48",
                    startMilliseconds: 1_096_080,
                    endMilliseconds: 1_097_480,
                    text: "お返事は何と。"
                ),
                SubtitleEntry(
                    sequenceNumber: 4,
                    startTimecode: "0:18:19.35",
                    endTimecode: "0:18:22.97",
                    startMilliseconds: 1_099_350,
                    endMilliseconds: 1_102_970,
                    text: "「今宵月下の庭園で待つ」と。"
                )
            ]
        )

        let searchResults = try #require(app.search.database)
            .searchPage("今宵月下の庭園", limit: 10).results
        let targetResult = try #require(searchResults.first)
        #expect(targetResult.startMilliseconds == 1_099_350)

        app.playback.isPlaybackSurfaceExpanded = true
        app.activePlaybackSource = .search
        app.search.selectResult(targetResult)
        app.playback.setTestPlaybackReady(playing: true)

        let player = try #require(app.playback.player)
        let viewModel = try #require(app.playback.playbackViewModel)
        viewModel.duration = 1_500
        let playbackCues = [
            PlaybackSubtitleCue(
                startMilliseconds: 2_010,
                endMilliseconds: 3_500,
                text: "early cue"
            ),
            PlaybackSubtitleCue(
                startMilliseconds: 16_080,
                endMilliseconds: 17_500,
                text: "ieee-754 boundary cue"
            ),
            PlaybackSubtitleCue(
                startMilliseconds: 1_096_080,
                endMilliseconds: 1_097_480,
                text: "お返事は何と。"
            ),
            PlaybackSubtitleCue(
                startMilliseconds: 1_099_350,
                endMilliseconds: 1_102_970,
                text: "「今宵月下の庭園で待つ」と。"
            )
        ]

        // Simulate repeated Repeat cycles on 0:18:19.35 where the covering 23.976fps frame
        // commits 2ms early at 1_099_348ms: every Repeat resolves to 1_099_350ms, never 1_096_080ms.
        for generation in UInt(101)...UInt(104) {
            let repeatStartMs = try #require(app.playback.cueRepeatStartMilliseconds(
                at: generation == 101 ? 1_100.20 : viewModel.currentTime
            ))
            #expect(repeatStartMs == 1_099_350)

            viewModel.preparePresentationTransition(
                to: Double(repeatStartMs) / 1_000,
                subtitleCues: playbackCues
            )
            viewModel.bindPendingPresentation(to: generation)
            viewModel.player(
                player,
                didCommitPresentationAtMilliseconds: 1_099_348,
                generation: generation,
                playing: true,
                videoSize: CGSize(width: 1_920, height: 1_080)
            )
            await Task.yield()

            #expect(viewModel.currentTime == 1_099.35)
            #expect(viewModel.activeSubtitleText == "「今宵月下の庭園で待つ」と。")
            #expect(app.playback.cueRepeatStartMilliseconds(at: viewModel.currentTime) == 1_099_350)
        }

        // Opening Playback Overlay immediately upon first-frame presentation anchors Current on Cue 4.
        #expect(app.openPlaybackSubtitleFocusFromUser())
        let session = try #require(app.playback.subtitleFocusSession)
        #expect(session.openSnapshot.timestampMilliseconds == 1_099_350)
        let deadline = Date().addingTimeInterval(2.0)
        while session.currentSnapshot?.selectedCue == nil && Date() < deadline {
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        #expect(session.currentSnapshot?.selectedCue?.startMilliseconds == 1_099_350)
        #expect(session.currentSnapshot?.selectedCue?.content == "「今宵月下の庭園で待つ」と。")
        app.playback.invalidatePlaybackSubtitleFocusForSourceReplacement()

        // IEEE-754 decimal roundtrip timestamp (Double(16_080) / 1_000) also never rolls back 1ms to Cue 1.
        viewModel.preparePresentationTransition(
            to: Double(16_080) / 1_000,
            subtitleCues: playbackCues
        )
        viewModel.bindPendingPresentation(to: 201)
        viewModel.player(
            player,
            didCommitPresentationAtMilliseconds: 16_078,
            generation: 201,
            playing: true,
            videoSize: CGSize(width: 1_920, height: 1_080)
        )
        await Task.yield()
        #expect(app.playback.cueRepeatStartMilliseconds(at: viewModel.currentTime) == 16_080)
    }
}

@MainActor
@Test
func appCoordinatorConsumesCueAutoPauseBoundaryOnlyOncePerArming() async throws {
    try await withTemporarySegmentCompletionApp { app, _ in
        app.playback.setTestPlaybackReady(playing: true)
        app.playback.beginCueAutoStopPlayback()
        app.playback.activateCueAutoStopBoundary(PlaybackAutoStopBoundary(
            startMilliseconds: 1_000,
            endMilliseconds: 2_500
        ))

        app.playback.handleCueAutoStopBoundaryReached(endMilliseconds: 2_500)
        #expect(app.playback.activeCueAutoPauseBoundary?.endMilliseconds == 2_500)
        #expect(app.playback.cueAutoPauseState == .reached)

        app.resumePlayback()
        app.playback.handleCueAutoStopBoundaryReached(endMilliseconds: 2_500)

        #expect(app.playback.playbackStatus == .playing)
        #expect(app.playback.cueAutoPauseState == .inactive)
    }
}

@MainActor
@Test
func cueAutoPauseSeekRearmsOnlyBeforeCurrentItemBoundary() async throws {
    try await withTemporarySegmentCompletionApp { app, _ in
        app.settings.autoSwitchToNextCuesInPlaylistEnabled = true
        app.settings.setAutoSwitchCueSequenceGapMilliseconds(10_000)
        selectSegmentCompletionSearchQueue(app)
        app.playback.setTestPlaybackReady(playing: true)
        app.playback.beginCueAutoStopPlayback()
        app.playback.activateCueAutoStopBoundary(PlaybackAutoStopBoundary(
            startMilliseconds: 1_000,
            endMilliseconds: 2_500
        ))

        app.playback.handleCueAutoStopBoundaryReached(endMilliseconds: 2_500)
        #expect(app.playback.cueAutoPauseState == .reached)
        #expect(app.playback.autoSwitchCueSequenceTask != nil)

        app.playback.handleCueAutoPauseSeekCommitted(toMilliseconds: 3_000)
        #expect(app.playback.activeCueAutoPauseBoundary?.endMilliseconds == 2_500)
        #expect(app.playback.cueAutoPauseState == .inactive)
        #expect(app.playback.autoSwitchCueSequenceTask == nil)

        app.playback.setTestPlaybackReady(playing: true)
        app.playback.handleCueAutoStopBoundaryReached(endMilliseconds: 2_500)
        #expect(app.playback.playbackStatus == .playing)

        app.playback.handleCueAutoPauseSeekCommitted(toMilliseconds: 1_500)
        #expect(app.playback.cueAutoPauseState == .armed)

        app.playback.handleCueAutoStopBoundaryReached(endMilliseconds: 2_500)
        #expect(app.playback.playbackStatus == .paused)
        #expect(app.playback.cueAutoPauseState == .reached)
        #expect(app.playback.autoSwitchCueSequenceTask != nil)
        app.playback.cancelAutoSwitchCueSequenceTask()
    }
}

@MainActor
@Test
func enteringOverlayCancelsPendingAutoSwitchWithoutClearingAutoPause() async throws {
    try await withTemporarySegmentCompletionApp { app, _ in
        app.playback.ensurePlayerInitialized()
        app.settings.autoSwitchToNextCuesInPlaylistEnabled = true
        app.settings.setAutoSwitchCueSequenceGapMilliseconds(10_000)
        let (result, _) = selectSegmentCompletionSearchQueue(app)
        app.playback.setTestPlaybackReady(playing: true)
        app.playback.beginCueAutoStopPlayback()
        app.playback.activateCueAutoStopBoundary(PlaybackAutoStopBoundary(
            startMilliseconds: result.startMilliseconds,
            endMilliseconds: result.endMilliseconds
        ))
        app.playback.handleCueAutoStopBoundaryReached(endMilliseconds: result.endMilliseconds)
        #expect(app.playback.autoSwitchCueSequenceTask != nil)

        let opened = app.openPlaybackSubtitleFocusFromUser()

        #expect(opened)
        #expect(app.playback.subtitleFocusSession != nil)
        #expect(app.playback.autoSwitchCueSequenceTask == nil)
        #expect(app.playback.lockedAutoSwitchGapMilliseconds == nil)
        #expect(app.playback.activeCueAutoPauseBoundary?.endMilliseconds == result.endMilliseconds)
        #expect(app.settings.autoSwitchToNextCuesInPlaylistEnabled)
        app.playback.invalidatePlaybackSubtitleFocusForSourceReplacement()
    }
}

@MainActor
@Test
func enteringCommandPanelCancelsPendingAutoSwitchDuringGap() async throws {
    try await withTemporarySegmentCompletionApp { app, _ in
        app.playback.ensurePlayerInitialized()
        app.settings.autoSwitchToNextCuesInPlaylistEnabled = true
        app.settings.setAutoSwitchCueSequenceGapMilliseconds(10_000)
        let (result, _) = selectSegmentCompletionSearchQueue(app)
        app.playback.isPlaybackSurfaceExpanded = true
        app.playback.setTestPlaybackReady(playing: true)
        app.playback.beginCueAutoStopPlayback()
        app.playback.activateCueAutoStopBoundary(PlaybackAutoStopBoundary(
            startMilliseconds: result.startMilliseconds,
            endMilliseconds: result.endMilliseconds
        ))
        app.playback.handleCueAutoStopBoundaryReached(
            endMilliseconds: result.endMilliseconds
        )
        #expect(app.playback.autoSwitchCueSequenceTask != nil)
        #expect(app.playback.playbackStatus == .paused)

        let presented = app.presentPlaybackCommandPanel()

        #expect(presented)
        #expect(app.playback.commandPanelPresentation != nil)
        #expect(app.playback.autoSwitchCueSequenceTask == nil)
        #expect(app.playback.lockedAutoSwitchGapMilliseconds == nil)
        #expect(app.playback.cueAutoPauseState == .reached)
        #expect(
            app.playback.activeCueAutoPauseBoundary?.endMilliseconds
                == result.endMilliseconds
        )
        #expect(app.settings.autoSwitchToNextCuesInPlaylistEnabled)
        #expect(app.playback.dismissPlaybackCommandPanelFromUser())
        #expect(app.playback.playbackStatus == .paused)
    }
}

@MainActor
@Test
func newPlaylistIndexReinitializesBehaviorsAfterSeekInterruption() async throws {
    try await withTemporarySegmentCompletionApp { app, _ in
        let first = segmentCompletionSearchResult(entryID: 1)
        let second = SubtitleSearchResult(
            entryID: 2,
            subtitlePath: first.subtitlePath,
            subtitleFormat: first.subtitleFormat,
            videoPath: first.videoPath,
            videoName: first.videoName,
            startMilliseconds: 3_000,
            endMilliseconds: 4_500,
            content: "second",
            cueLines: ["second"]
        )
        let items = [first, second]
        let source = PlaybackPlaylistSource(
            origin: .search(resultListGeneration: 1),
            totalCount: items.count
        ) { ordinal in
            guard items.indices.contains(ordinal) else {
                return nil
            }
            return PlaybackPlaylistItem(
                searchResult: items[ordinal],
                ordinal: ordinal
            )
        }

        app.settings.autoSwitchToNextCuesInPlaylistEnabled = true
        app.settings.setAutoSwitchCueSequenceGapMilliseconds(10_000)
        app.activePlaybackSource = .search
        app.playback.setPlaylistSource(source, playbackSearchSelectedOrdinal: 0)
        app.search.selectResult(first)
        app.playback.setTestPlaybackReady(playing: true)
        app.playback.beginCueAutoStopPlayback()
        app.playback.activateCueAutoStopBoundary(PlaybackAutoStopBoundary(
            startMilliseconds: first.startMilliseconds,
            endMilliseconds: first.endMilliseconds
        ))

        app.playback.handleCueAutoStopBoundaryReached(endMilliseconds: first.endMilliseconds)
        #expect(app.playback.autoSwitchCueSequenceTask != nil)

        app.playback.handleCueAutoPauseSeekCommitted(toMilliseconds: 1_500)
        #expect(app.playback.autoSwitchCueSequenceTask == nil)
        #expect(app.playback.cueAutoPauseState == .armed)

        #expect(app.playback.setPlaylistPosition(at: 1))
        app.playback.setTestPlaybackReady(playing: true)
        app.playback.handleCueAutoStopBoundaryReached(endMilliseconds: first.endMilliseconds)
        #expect(app.playback.playbackStatus == .playing)
        #expect(app.playback.activePlaylistCuePosition?.ordinal == 0)

        app.search.selectResult(second)
        app.playback.beginCueAutoStopPlayback()
        let nextBoundary = app.playback.configureCueAutoStopBoundary(
            startMilliseconds: second.startMilliseconds,
            endMilliseconds: second.endMilliseconds
        )

        #expect(nextBoundary?.endMilliseconds == second.endMilliseconds - 1)
        #expect(app.playback.activePlaylistCuePosition?.ordinal == 1)
        #expect(app.playback.cueAutoPauseState == .armed)
        #expect(app.playback.lockedAutoSwitchGapMilliseconds == nil)

        app.playback.handleCueAutoStopBoundaryReached(
            endMilliseconds: try #require(nextBoundary?.endMilliseconds)
        )
        #expect(app.playback.playbackStatus == .paused)
        #expect(app.playback.autoSwitchCueSequenceTask == nil)
        #expect(app.playback.lockedAutoSwitchGapMilliseconds == nil)
    }
}

@MainActor
@Test
func stoppingPlaybackClearsPlaylistCueRuntimeState() async throws {
    try await withTemporarySegmentCompletionApp { app, _ in
        app.playback.ensurePlayerInitialized()
        app.settings.autoSwitchToNextCuesInPlaylistEnabled = true
        app.settings.setAutoSwitchCueSequenceGapMilliseconds(10_000)
        selectSegmentCompletionSearchQueue(app)
        app.playback.setTestPlaybackReady(playing: true)
        app.playback.beginCueAutoStopPlayback()
        app.playback.activateCueAutoStopBoundary(PlaybackAutoStopBoundary(
            startMilliseconds: 1_000,
            endMilliseconds: 2_500
        ))
        app.playback.handleCueAutoStopBoundaryReached(endMilliseconds: 2_500)
        #expect(app.playback.autoSwitchCueSequenceTask != nil)
        #expect(app.playback.lockedAutoSwitchGapMilliseconds != nil)

        app.stopPlayback()

        #expect(app.playback.activeCueAutoPauseBoundary == nil)
        #expect(app.playback.cueAutoPauseState == .inactive)
        #expect(app.playback.activePlaylistCuePosition == nil)
        #expect(app.playback.lockedAutoSwitchGapMilliseconds == nil)
        #expect(app.playback.autoSwitchCueSequenceTask == nil)
    }
}

@MainActor
@Test
func clearedCueAutoPauseRejectsLateCompletionDuringContinuousPlayback() async throws {
    try await withTemporarySegmentCompletionApp { app, _ in
        app.activePlaybackSource = .search
        app.playback.setTestPlaybackReady(playing: true)
        app.settings.autoSwitchToNextCuesInPlaylistEnabled = true
        app.playback.beginCueAutoStopPlayback()
        app.playback.activateCueAutoStopBoundary(PlaybackAutoStopBoundary(
            startMilliseconds: 1_000,
            endMilliseconds: 2_500
        ))

        app.playback.clearCueAutoStopPlayback()
        app.playback.handleCueAutoStopBoundaryReached(endMilliseconds: 2_500)

        #expect(app.playback.activeCueAutoPauseBoundary == nil)
        #expect(app.playback.cueAutoPauseState == .inactive)
        #expect(app.playback.playbackStatus == .playing)
        #expect(app.playback.lockedAutoSwitchGapMilliseconds == nil)
        #expect(app.playback.autoSwitchCueSequenceTask == nil)
    }
}

@MainActor
@Test
func invalidatedPlaylistPositionClearsCueRuntimeBeforeLateCompletion() async throws {
    try await withTemporarySegmentCompletionApp { app, _ in
        let first = segmentCompletionSearchResult(entryID: 1)
        let replacement = segmentCompletionSearchResult(entryID: 2)
        let source = PlaybackPlaylistSource(
            origin: .search(resultListGeneration: 1),
            totalCount: 1
        ) { ordinal in
            ordinal == 0
                ? PlaybackPlaylistItem(searchResult: first, ordinal: ordinal)
                : nil
        }

        app.settings.autoSwitchToNextCuesInPlaylistEnabled = true
        app.playback.setPlaylistSource(source, playbackSearchSelectedOrdinal: 0)
        app.activePlaybackSource = .search
        app.playback.setTestPlaybackReady(playing: true)
        app.playback.beginCueAutoStopPlayback()
        app.playback.activateCueAutoStopBoundary(PlaybackAutoStopBoundary(
            startMilliseconds: first.startMilliseconds,
            endMilliseconds: first.endMilliseconds
        ))

        #expect(source.replaceResidentItems(totalCount: 1) { ordinal in
            ordinal == 0
                ? PlaybackPlaylistItem(searchResult: replacement, ordinal: ordinal)
                : nil
        })
        await Task.yield()

        #expect(app.playback.playlistPosition == nil)
        #expect(app.playback.activeCueAutoPauseBoundary == nil)
        #expect(app.playback.cueAutoPauseState == .inactive)
        #expect(app.playback.activePlaylistCuePosition == nil)
        #expect(app.playback.lockedAutoSwitchGapMilliseconds == nil)
        #expect(app.playback.autoSwitchCueSequenceTask == nil)

        app.playback.handleCueAutoStopBoundaryReached(
            endMilliseconds: first.endMilliseconds
        )
        #expect(app.playback.playbackStatus == .playing)
    }
}

@MainActor
@Test
func gapDurationLocksDuringGapWhileDisablingAutoPauseImmediatelyExitsGapAndPreservesCueEndPause() async throws {
    try await withTemporarySegmentCompletionApp { app, _ in
        app.playback.ensurePlayerInitialized()
        app.settings.autoSwitchToNextCuesInPlaylistEnabled = true
        app.settings.setAutoSwitchCueSequenceGapMilliseconds(10_000)
        let (result, _) = selectSegmentCompletionSearchQueue(app)
        app.playback.setTestPlaybackReady(playing: true)
        app.playback.beginCueAutoStopPlayback()
        let boundary = app.playback.configureCueAutoStopBoundary(
            startMilliseconds: result.startMilliseconds,
            endMilliseconds: result.endMilliseconds
        )
        app.playback.playbackViewModel?.setSubtitleCues(
            [
                PlaybackSubtitleCue(
                    startMilliseconds: result.startMilliseconds,
                    endMilliseconds: result.endMilliseconds,
                    text: result.content
                )
            ],
            currentTimeMilliseconds: result.endMilliseconds
        )

        #expect(app.playback.playbackViewModel?.activeSubtitleText == nil)

        app.playback.handleCueAutoStopBoundaryReached(
            endMilliseconds: try #require(boundary?.endMilliseconds)
        )

        #expect(app.playback.playbackStatus == .paused)
        #expect(app.playback.cueAutoPauseState == .reached)
        #expect(app.playback.playbackViewModel?.activeSubtitleText == "hello")
        #expect(app.playback.lockedAutoSwitchGapMilliseconds == 10_000)
        #expect(app.playback.autoSwitchCueSequenceTask != nil)

        // Editing gap mid-gap defers until exiting gap; in-flight timer keeps 10_000ms.
        app.settings.setAutoSwitchCueSequenceGapMilliseconds(750)
        #expect(app.playback.lockedAutoSwitchGapMilliseconds == 10_000)
        #expect(app.playback.autoSwitchCueSequenceTask != nil)
        #expect(app.playback.playbackViewModel?.activeSubtitleText == "hello")

        // Turning Auto Pause OFF mid-gap cascades Auto Switch OFF and immediately exits gap -> non-gap.
        app.settings.autoPauseAfterCueFinishesEnabled = false
        #expect(!app.settings.autoSwitchToNextCuesInPlaylistEnabled)
        #expect(app.playback.lockedAutoSwitchGapMilliseconds == nil)
        #expect(app.playback.autoSwitchCueSequenceTask == nil)
        #expect(app.playback.playbackStatus == .paused)
        #expect(app.playback.cueAutoPauseState == .reached)
        #expect(app.playback.playbackViewModel?.activeSubtitleText == "hello")
    }
}

@MainActor
@Test
func autoPauseHoldsCurrentCueAtAdjacentBoundaryWhenSelectionDiffers() async throws {
    try await withTemporarySegmentCompletionApp { app, _ in
        app.playback.ensurePlayerInitialized()
        app.settings.autoPauseAfterCueFinishesEnabled = true
        app.settings.autoSwitchToNextCuesInPlaylistEnabled = false
        let result = SubtitleSearchResult(
            entryID: 1,
            subtitlePath: "/Media/Segment.srt",
            subtitleFormat: .srt,
            videoPath: "/Media/Segment.mkv",
            videoName: "Segment",
            startMilliseconds: 1_000,
            endMilliseconds: 2_500,
            content: "hello",
            cueLines: ["hello"]
        )
        app.activePlaybackSource = .search
        app.playback.setTestPlaybackReady(playing: true)
        app.search.selectResult(segmentCompletionSearchResult(entryID: 99))
        app.playback.beginCueAutoStopPlayback()
        let boundary = app.playback.configureCueAutoStopBoundary(
            startMilliseconds: result.startMilliseconds,
            endMilliseconds: result.endMilliseconds
        )
        app.playback.playbackViewModel?.setSubtitleCues(
            [
                PlaybackSubtitleCue(
                    startMilliseconds: result.startMilliseconds,
                    endMilliseconds: result.endMilliseconds,
                    text: result.content
                ),
                PlaybackSubtitleCue(
                    startMilliseconds: result.endMilliseconds,
                    endMilliseconds: 3_500,
                    text: "next"
                )
            ],
            currentTimeMilliseconds: result.endMilliseconds
        )

        #expect(app.playback.playbackViewModel?.activeSubtitleText == "next")

        app.playback.handleCueAutoStopBoundaryReached(
            endMilliseconds: try #require(boundary?.endMilliseconds)
        )

        #expect(app.playback.playbackStatus == .paused)
        #expect(app.playback.autoSwitchCueSequenceTask == nil)
        #expect(app.playback.playbackViewModel?.activeSubtitleText == "hello")
    }
}

@MainActor
@Test
func appCoordinatorKeepsStoppedExcerptSubtitleWithoutAutoSwitch() async throws {
    try await withTemporarySegmentCompletionApp { app, _ in
        app.playback.ensurePlayerInitialized()
        app.settings.autoPauseAfterCueFinishesEnabled = true
        app.settings.autoSwitchToNextCuesInPlaylistEnabled = false
        let selectedExcerpt = Excerpt(
            id: 1,
            subtitlePath: "/Media/Segment.srt",
            subtitleFormat: .srt,
            videoPath: "/Media/Segment.mkv",
            videoName: "Segment",
            startMilliseconds: 1_000,
            endMilliseconds: 2_500,
            content: "hello",
            isValid: true,
            createdAt: "2026-07-18T00:00:00Z"
        )
        app.activePlaybackSource = .excerpt
        app.playback.setTestPlaybackReady(playing: true)
        app.excerpt.selectedExcerpt = selectedExcerpt
        app.playback.beginCueAutoStopPlayback()
        let boundary = app.playback.configureCueAutoStopBoundary(
            startMilliseconds: selectedExcerpt.startMilliseconds,
            endMilliseconds: selectedExcerpt.endMilliseconds
        )
        app.playback.playbackViewModel?.setSubtitleCues(
            [
                PlaybackSubtitleCue(
                    startMilliseconds: selectedExcerpt.startMilliseconds,
                    endMilliseconds: selectedExcerpt.endMilliseconds,
                    text: selectedExcerpt.content
                )
            ],
            currentTimeMilliseconds: selectedExcerpt.endMilliseconds
        )

        app.playback.handleCueAutoStopBoundaryReached(
            endMilliseconds: try #require(boundary?.endMilliseconds)
        )

        #expect(app.playback.playbackStatus == .paused)
        #expect(app.playback.autoSwitchCueSequenceTask == nil)
        #expect(app.playback.playbackViewModel?.activeSubtitleText == "hello")
    }
}

@MainActor
@Test
func playlistCueSettingsSupportOnlyThreeValidCombinations() async throws {
    try await withTemporarySegmentCompletionApp { app, _ in
        selectSegmentCompletionSearchQueue(app)
        app.settings.setAutoSwitchCueSequenceGapMilliseconds(10_000)

        for combination in [
            (autoPause: true, autoSwitch: false),
            (autoPause: true, autoSwitch: true),
            (autoPause: false, autoSwitch: false)
        ] {
            app.settings.autoPauseAfterCueFinishesEnabled = combination.autoPause
            app.settings.autoSwitchToNextCuesInPlaylistEnabled = combination.autoSwitch
            app.playback.beginCueAutoStopPlayback()
            app.playback.setTestPlaybackReady(playing: true)

            let boundary = app.playback.configureCueAutoStopBoundary(
                startMilliseconds: 1_000,
                endMilliseconds: 2_500
            )

            #expect(app.playback.activeCueAutoPauseBoundary?.endMilliseconds == 2_499)
            #expect((boundary != nil) == combination.autoPause)
            #expect(
                app.playback.cueAutoPauseState
                    == (combination.autoPause ? .armed : .beforeBoundaryDisarmed)
            )

            if combination.autoPause {
                app.playback.handleCueAutoStopBoundaryReached(
                    endMilliseconds: try #require(boundary?.endMilliseconds)
                )

                #expect(app.playback.playbackStatus == .paused)
                #expect(app.playback.cueAutoPauseState == .reached)
                #expect((app.playback.lockedAutoSwitchGapMilliseconds != nil) == combination.autoSwitch)
                #expect(
                    (app.playback.autoSwitchCueSequenceTask != nil)
                        == combination.autoSwitch
                )
            } else {
                #expect(app.playback.playbackStatus == .playing)
                #expect(app.playback.cueAutoPauseState == .beforeBoundaryDisarmed)
                #expect(app.playback.lockedAutoSwitchGapMilliseconds == nil)
                #expect(app.playback.autoSwitchCueSequenceTask == nil)
            }

            app.playback.cancelAutoSwitchCueSequenceTask()
        }
    }
}

@MainActor
@Test
func zeroGapAutoSwitchConsumesOnlyTheCompletedAutoStopEvent() async throws {
    try await withTemporarySegmentCompletionApp { app, _ in
        app.settings.autoPauseAfterCueFinishesEnabled = true
        app.settings.autoSwitchToNextCuesInPlaylistEnabled = true
        app.settings.setAutoSwitchCueSequenceGapMilliseconds(0)
        let (_, second) = selectSegmentCompletionSearchQueue(app)
        app.playback.setTestPlaybackReady(playing: true)
        app.playback.beginCueAutoStopPlayback()
        app.playback.activateCueAutoStopBoundary(PlaybackAutoStopBoundary(
            startMilliseconds: 1_000,
            endMilliseconds: 2_500
        ))

        app.playback.handleCueAutoStopBoundaryReached(endMilliseconds: 2_500)
        for _ in 0..<10 where app.playback.autoSwitchCueSequenceTask != nil {
            await Task.yield()
        }

        #expect(app.playback.autoSwitchCueSequenceTask == nil)
        #expect(app.playback.cueAutoPauseState == .inactive)
        #expect(app.search.selectedSearchResult?.entryID == second.entryID)
        app.playback.cancelPendingPlaybackOpenTask()
    }
}

@MainActor
@Test
func manualResumeCancelsPendingCueAutoSwitch() async throws {
    try await withTemporarySegmentCompletionApp { app, _ in
        app.settings.autoPauseAfterCueFinishesEnabled = true
        app.settings.autoSwitchToNextCuesInPlaylistEnabled = true
        app.settings.setAutoSwitchCueSequenceGapMilliseconds(10_000)
        selectSegmentCompletionSearchQueue(app)
        app.playback.setTestPlaybackReady(playing: true)
        app.playback.beginCueAutoStopPlayback()
        app.playback.activateCueAutoStopBoundary(PlaybackAutoStopBoundary(
            startMilliseconds: 1_000,
            endMilliseconds: 2_500
        ))
        app.playback.handleCueAutoStopBoundaryReached(endMilliseconds: 2_500)
        #expect(app.playback.autoSwitchCueSequenceTask != nil)

        app.resumePlayback()

        #expect(app.playback.autoSwitchCueSequenceTask == nil)
        #expect(app.playback.cueAutoPauseState == .inactive)
        #expect(app.playback.playbackStatus == .playing)
    }
}

@MainActor
@Test
func replacingCuePlaybackInvalidatesPendingCueAutoSwitch() async throws {
    try await withTemporarySegmentCompletionApp { app, _ in
        app.settings.autoPauseAfterCueFinishesEnabled = true
        app.settings.autoSwitchToNextCuesInPlaylistEnabled = true
        app.settings.setAutoSwitchCueSequenceGapMilliseconds(20)
        let (original, _) = selectSegmentCompletionSearchQueue(app)
        app.playback.setTestPlaybackReady(playing: true)
        app.playback.beginCueAutoStopPlayback()
        app.playback.activateCueAutoStopBoundary(PlaybackAutoStopBoundary(
            startMilliseconds: 1_000,
            endMilliseconds: 2_500
        ))
        app.playback.handleCueAutoStopBoundaryReached(endMilliseconds: 2_500)
        #expect(app.playback.autoSwitchCueSequenceTask != nil)

        app.playback.beginCueAutoStopPlayback()
        try? await Task.sleep(nanoseconds: 40_000_000)

        #expect(app.playback.autoSwitchCueSequenceTask == nil)
        #expect(app.playback.cueAutoPauseState == .inactive)
        #expect(app.search.selectedSearchResult?.entryID == original.entryID)
    }
}

@MainActor
@Test
func everyInitializedPlaylistItemRetainsCueBoundaryRegardlessOfInitialAutoPauseSetting() async throws {
    try await withTemporarySegmentCompletionApp { app, _ in
        app.settings.autoPauseAfterCueFinishesEnabled = false
        app.playback.beginCueAutoStopPlayback()

        let offBoundary = app.playback.configureCueAutoStopBoundary(
            startMilliseconds: 1_000,
            endMilliseconds: 2_500
        )

        #expect(offBoundary == nil)
        #expect(app.playback.activeCueAutoPauseBoundary?.endMilliseconds == 2_499)
        #expect(app.playback.cueAutoPauseState == .beforeBoundaryDisarmed)
        #expect(app.playback.lockedAutoSwitchGapMilliseconds == nil)
        #expect(app.playback.autoSwitchCueSequenceTask == nil)

        app.settings.autoPauseAfterCueFinishesEnabled = true
        app.settings.autoSwitchToNextCuesInPlaylistEnabled = true
        app.playback.beginCueAutoStopPlayback()

        let onBoundary = app.playback.configureCueAutoStopBoundary(
            startMilliseconds: 1_000,
            endMilliseconds: 2_500
        )

        #expect(onBoundary?.endMilliseconds == 2_499)
        #expect(app.playback.activeCueAutoPauseBoundary == onBoundary)
        #expect(app.playback.cueAutoPauseState == .armed)
        #expect(app.playback.lockedAutoSwitchGapMilliseconds == nil)
        #expect(app.playback.autoSwitchCueSequenceTask == nil)
    }
}

@MainActor
@Test
func liveAutoPauseToggleArmsBeforeBoundaryDisarmsOnOffAndDoesNotPauseAfterNaturalCrossing() async throws {
    try await withTemporarySegmentCompletionApp { app, _ in
        app.playback.ensurePlayerInitialized()
        app.settings.autoPauseAfterCueFinishesEnabled = false
        selectSegmentCompletionSearchQueue(app)
        app.playback.setTestPlaybackReady(playing: true)
        app.playback.beginCueAutoStopPlayback()
        #expect(
            app.playback.configureCueAutoStopBoundary(
                startMilliseconds: 1_000,
                endMilliseconds: 2_500
            ) == nil
        )
        #expect(app.playback.activeCueAutoPauseBoundary?.endMilliseconds == 2_499)
        #expect(app.playback.cueAutoPauseState == .beforeBoundaryDisarmed)

        // 1. Turning Auto Pause ON before endMs-1 immediately arms the current cue.
        app.handlePlaybackTimeUpdated(currentTime: 1.5, duration: 10.0)
        app.settings.autoPauseAfterCueFinishesEnabled = true
        #expect(app.playback.cueAutoPauseState == .armed)

        app.playback.handleCueAutoStopBoundaryReached(endMilliseconds: 2_499)
        #expect(app.playback.playbackStatus == .paused)
        #expect(app.playback.cueAutoPauseState == .reached)

        // 2. Seeking back before endMs-1 re-arms; turning Auto Pause OFF before endMs-1 disarms immediately.
        app.playback.handleCueAutoPauseSeekCommitted(toMilliseconds: 1_200)
        app.playback.setTestPlaybackReady(playing: true)
        #expect(app.playback.cueAutoPauseState == .armed)

        app.settings.autoPauseAfterCueFinishesEnabled = false
        #expect(app.playback.cueAutoPauseState == .beforeBoundaryDisarmed)

        app.playback.handleCueAutoStopBoundaryReached(endMilliseconds: 2_499)
        #expect(app.playback.playbackStatus == .playing)
        #expect(app.playback.cueAutoPauseState == .beforeBoundaryDisarmed)

        // 3. Natural playback crossing endMs-1 while Auto Pause is OFF clears eligibility
        //    so enabling Auto Pause afterward does NOT trigger an immediate pause.
        app.handlePlaybackTimeUpdated(currentTime: 2.5, duration: 10.0)
        #expect(app.playback.cueAutoPauseState == .inactive)

        app.settings.autoPauseAfterCueFinishesEnabled = true
        #expect(app.playback.cueAutoPauseState == .inactive)
        #expect(app.playback.playbackStatus == .playing)
        app.playback.handleCueAutoStopBoundaryReached(endMilliseconds: 2_499)
        #expect(app.playback.playbackStatus == .playing)

        // 4. Seeking / repeating back before endMs-1 re-arms Auto Pause cleanly.
        app.playback.handleCueAutoPauseSeekCommitted(toMilliseconds: 1_000)
        #expect(app.playback.cueAutoPauseState == .armed)

        app.playback.handleCueAutoStopBoundaryReached(endMilliseconds: 2_499)
        #expect(app.playback.playbackStatus == .paused)
        #expect(app.playback.cueAutoPauseState == .reached)
    }
}

@MainActor
@Test
func liveAutoSwitchOffInGapCancelsImmediatelyAndReenablingAtCueEndNeverRetroactivelySwitches() async throws {
    try await withTemporarySegmentCompletionApp { app, _ in
        app.playback.ensurePlayerInitialized()
        app.settings.autoPauseAfterCueFinishesEnabled = true
        app.settings.autoSwitchToNextCuesInPlaylistEnabled = true
        app.settings.setAutoSwitchCueSequenceGapMilliseconds(10_000)
        let (first, second) = selectSegmentCompletionSearchQueue(app)
        app.playback.setTestPlaybackReady(playing: true)
        app.playback.beginCueAutoStopPlayback()
        let boundary = try #require(app.playback.configureCueAutoStopBoundary(
            startMilliseconds: first.startMilliseconds,
            endMilliseconds: first.endMilliseconds
        ))

        app.playback.handleCueAutoStopBoundaryReached(endMilliseconds: boundary.endMilliseconds)
        #expect(app.playback.lockedAutoSwitchGapMilliseconds == 10_000)
        #expect(app.playback.autoSwitchCueSequenceTask != nil)

        // Turning Auto Switch OFF during gap cancels wait immediately and exits to non-gap.
        app.settings.autoSwitchToNextCuesInPlaylistEnabled = false
        #expect(app.playback.lockedAutoSwitchGapMilliseconds == nil)
        #expect(app.playback.autoSwitchCueSequenceTask == nil)
        #expect(app.playback.playbackStatus == .paused)
        #expect(app.playback.cueAutoPauseState == .reached)
        #expect(app.search.selectedSearchResult?.entryID == first.entryID)

        // Re-enabling Auto Switch while still paused at cue end (non-gap) must NOT retroactively switch.
        app.settings.setAutoSwitchCueSequenceGapMilliseconds(0)
        app.settings.autoSwitchToNextCuesInPlaylistEnabled = true
        await Task.yield()
        #expect(app.playback.lockedAutoSwitchGapMilliseconds == nil)
        #expect(app.playback.autoSwitchCueSequenceTask == nil)
        #expect(app.playback.playbackStatus == .paused)
        #expect(app.search.selectedSearchResult?.entryID == first.entryID)

        // Repeating / seeking before boundary and finishing again immediately uses the enabled Auto Switch.
        app.playback.handleCueAutoPauseSeekCommitted(toMilliseconds: first.startMilliseconds)
        app.playback.setTestPlaybackReady(playing: true)
        app.playback.handleCueAutoStopBoundaryReached(endMilliseconds: boundary.endMilliseconds)
        #expect(app.playback.lockedAutoSwitchGapMilliseconds == 0)
        for _ in 0..<10 where app.playback.autoSwitchCueSequenceTask != nil {
            await Task.yield()
        }
        #expect(app.playback.lockedAutoSwitchGapMilliseconds == nil)
        #expect(app.search.selectedSearchResult?.entryID == second.entryID)
        app.playback.cancelPendingPlaybackOpenTask()
    }
}

@MainActor
@Test
func liveGapEditAppliesImmediatelyInNonGapAndDefersUntilExitDuringInGap() async throws {
    try await withTemporarySegmentCompletionApp { app, _ in
        app.playback.ensurePlayerInitialized()
        app.settings.autoPauseAfterCueFinishesEnabled = true
        app.settings.autoSwitchToNextCuesInPlaylistEnabled = false
        app.settings.setAutoSwitchCueSequenceGapMilliseconds(10_000)
        let (first, second) = selectSegmentCompletionSearchQueue(app)
        app.playback.setTestPlaybackReady(playing: true)
        app.playback.beginCueAutoStopPlayback()
        let boundary = try #require(app.playback.configureCueAutoStopBoundary(
            startMilliseconds: first.startMilliseconds,
            endMilliseconds: first.endMilliseconds
        ))

        // Enabling Auto Switch and editing Gap in non-gap takes effect on the current cue immediately.
        app.settings.autoSwitchToNextCuesInPlaylistEnabled = true
        app.settings.setAutoSwitchCueSequenceGapMilliseconds(40)

        app.playback.handleCueAutoStopBoundaryReached(endMilliseconds: boundary.endMilliseconds)
        #expect(app.playback.lockedAutoSwitchGapMilliseconds == 40)
        #expect(app.playback.autoSwitchCueSequenceTask != nil)

        // Editing Gap during in-gap defers until leaving this gap: the 40ms round still completes and switches.
        app.settings.setAutoSwitchCueSequenceGapMilliseconds(10_000)
        #expect(app.playback.lockedAutoSwitchGapMilliseconds == 40)

        try? await Task.sleep(nanoseconds: 120_000_000)
        for _ in 0..<10 where app.playback.autoSwitchCueSequenceTask != nil {
            await Task.yield()
        }
        #expect(app.playback.lockedAutoSwitchGapMilliseconds == nil)
        #expect(app.search.selectedSearchResult?.entryID == second.entryID)
        app.playback.cancelPendingPlaybackOpenTask()

        // After exiting gap (on the next cue), the updated 10_000ms gap takes effect.
        let third = SubtitleSearchResult(
            entryID: 3,
            subtitleFileID: 3,
            subtitlePath: first.subtitlePath,
            subtitleFormat: first.subtitleFormat,
            videoPath: first.videoPath,
            videoName: first.videoName,
            startMilliseconds: 5_000,
            endMilliseconds: 6_500,
            content: "third",
            cueLines: ["third"],
            searchRank: 2
        )
        let items = [first, second, third]
        let source = PlaybackPlaylistSource(
            origin: .search(resultListGeneration: 2),
            totalCount: items.count
        ) { ordinal in
            items.indices.contains(ordinal)
                ? PlaybackPlaylistItem(searchResult: items[ordinal], ordinal: ordinal)
                : nil
        }
        app.currentPlaybackItemLeftLibrary = false
        app.playback.setPlaylistSource(source, playbackSearchSelectedOrdinal: 1)
        app.search.selectResult(second)
        app.playback.setTestPlaybackReady(playing: true)
        app.playback.beginCueAutoStopPlayback()
        let secondBoundary = try #require(app.playback.configureCueAutoStopBoundary(
            startMilliseconds: second.startMilliseconds,
            endMilliseconds: second.endMilliseconds
        ))

        app.playback.handleCueAutoStopBoundaryReached(endMilliseconds: secondBoundary.endMilliseconds)
        #expect(app.playback.lockedAutoSwitchGapMilliseconds == 10_000)
        app.playback.cancelAutoSwitchCueSequenceTask()
        #expect(app.playback.lockedAutoSwitchGapMilliseconds == nil)
    }
}

@MainActor
@Test
func zeroGapEntersLogicalTransientGapStateAndHonorsSynchronousCancellation() async throws {
    try await withTemporarySegmentCompletionApp { app, _ in
        app.playback.ensurePlayerInitialized()
        app.settings.autoPauseAfterCueFinishesEnabled = true
        app.settings.autoSwitchToNextCuesInPlaylistEnabled = true
        app.settings.setAutoSwitchCueSequenceGapMilliseconds(0)
        let (first, second) = selectSegmentCompletionSearchQueue(app)
        app.playback.setTestPlaybackReady(playing: true)
        app.playback.beginCueAutoStopPlayback()
        let boundary = try #require(app.playback.configureCueAutoStopBoundary(
            startMilliseconds: first.startMilliseconds,
            endMilliseconds: first.endMilliseconds
        ))

        // Synchronously enters .inGap(0) before next MainActor turn; cancelling immediately aborts switch.
        app.playback.handleCueAutoStopBoundaryReached(endMilliseconds: boundary.endMilliseconds)
        #expect(app.playback.lockedAutoSwitchGapMilliseconds == 0)
        #expect(app.playback.autoSwitchCueSequenceTask != nil)

        app.settings.autoSwitchToNextCuesInPlaylistEnabled = false
        #expect(app.playback.lockedAutoSwitchGapMilliseconds == nil)
        #expect(app.playback.autoSwitchCueSequenceTask == nil)
        await Task.yield()
        #expect(app.search.selectedSearchResult?.entryID == first.entryID)
        #expect(app.playback.playbackStatus == .paused)

        // Repeating with Auto Switch ON transitions .nonGap -> .inGap(0) -> switch -> .nonGap.
        app.settings.autoSwitchToNextCuesInPlaylistEnabled = true
        app.playback.handleCueAutoPauseSeekCommitted(toMilliseconds: first.startMilliseconds)
        app.playback.setTestPlaybackReady(playing: true)
        app.playback.handleCueAutoStopBoundaryReached(endMilliseconds: boundary.endMilliseconds)
        #expect(app.playback.lockedAutoSwitchGapMilliseconds == 0)

        for _ in 0..<10 where app.playback.autoSwitchCueSequenceTask != nil {
            await Task.yield()
        }
        #expect(app.playback.lockedAutoSwitchGapMilliseconds == nil)
        #expect(app.search.selectedSearchResult?.entryID == second.entryID)
        app.playback.cancelPendingPlaybackOpenTask()
    }
}

@MainActor
@Test
func manualPausePreventsStaleAutoStopCallbackFromEnteringGap() async throws {
    try await withTemporarySegmentCompletionApp { app, _ in
        app.playback.ensurePlayerInitialized()
        app.settings.autoPauseAfterCueFinishesEnabled = true
        app.settings.autoSwitchToNextCuesInPlaylistEnabled = true
        app.settings.setAutoSwitchCueSequenceGapMilliseconds(10_000)
        let (first, _) = selectSegmentCompletionSearchQueue(app)
        app.playback.setTestPlaybackReady(playing: true)
        app.playback.beginCueAutoStopPlayback()
        let boundary = try #require(app.playback.configureCueAutoStopBoundary(
            startMilliseconds: first.startMilliseconds,
            endMilliseconds: first.endMilliseconds
        ))

        #expect(app.pausePlayback())
        #expect(app.playback.playbackStatus == .paused)

        app.playback.handleCueAutoStopBoundaryReached(endMilliseconds: boundary.endMilliseconds)
        #expect(app.playback.cueAutoPauseState == .armed)
        #expect(app.playback.lockedAutoSwitchGapMilliseconds == nil)
        #expect(app.playback.autoSwitchCueSequenceTask == nil)
    }
}

@MainActor
@Test
func closingLibraryPlaybackSavesHistoryAndMarksHistoryRevision() async throws {
    try await withTemporarySegmentCompletionApp { app, database in
        let videoURL = URL(fileURLWithPath: "/Media/Show/Episode 1.mkv")
        try database.replaceEntries(
            subtitleFile: URL(fileURLWithPath: "/Media/Show/Episode 1.srt"),
            videoFile: videoURL,
            entries: [
                SubtitleEntry(
                    sequenceNumber: 1,
                    startTimecode: "00:00:01,000",
                    endTimecode: "00:00:02,000",
                    startMilliseconds: 1_000,
                    endMilliseconds: 2_000,
                    text: "library close progress"
                )
            ]
        )

        app.playback.ensurePlayerInitialized()
        let playbackViewModel = try #require(app.playback.playbackViewModel)
        let player = try #require(app.playback.player)
        app.activePlaybackSource = .library(videoPath: videoURL.path)

        playbackViewModel.player(player, didUpdateTimePosition: 42.5)
        playbackViewModel.player(player, didUpdateDuration: 100.0)
        await Task.yield()

        let revisionBeforeSave = app.library.libraryPlaybackHistoryRevision
        let completeRevisionBeforeSave = app.library.completeLibraryRevision

        app.saveCurrentLibraryPlaybackHistoryForPlaybackClose()

        let history = try #require(try app.library.libraryDatabase!.libraryPlaybackHistory(forVideoFile: videoURL))
        #expect(history.positionMilliseconds == 42_500)
        #expect(history.duration == 100.0)
        #expect(app.library.libraryPlaybackHistoryRevision == revisionBeforeSave + 1)
        #expect(app.library.completeLibraryRevision == completeRevisionBeforeSave)
        #expect(app.library.completeLibraryTask == nil)
    }
}

@MainActor
@Test
func libraryPlaybackCompletionMilestoneSurvivesSeekingBackBeforeClose() async throws {
    try await withTemporarySegmentCompletionApp { app, database in
        let videoURL = URL(fileURLWithPath: "/Media/Show/Episode 1.mkv")
        try database.replaceEntries(
            subtitleFile: URL(fileURLWithPath: "/Media/Show/Episode 1.srt"),
            videoFile: videoURL,
            entries: [
                SubtitleEntry(
                    sequenceNumber: 1,
                    startTimecode: "00:01:24,000",
                    endTimecode: "00:01:25,000",
                    startMilliseconds: 84_000,
                    endMilliseconds: 85_000,
                    text: "library completion milestone"
                )
            ]
        )

        app.playback.ensurePlayerInitialized()
        defer {
            app.stopLibraryPlaybackHistoryTracking()
        }

        let playbackViewModel = try #require(app.playback.playbackViewModel)
        let player = try #require(app.playback.player)
        app.startLibraryPlaybackHistoryTracking(videoPath: videoURL.path)

        playbackViewModel.player(player, didUpdateDuration: 100.0)
        await Task.yield()
        playbackViewModel.player(player, didUpdateTimePosition: 85.0)
        await Task.yield()
        #expect(
            app.pendingLibraryPlaybackHistoryPresentationVideoPaths
                == Set([videoURL.path])
        )
        playbackViewModel.player(player, didUpdateTimePosition: 42.5)
        await Task.yield()

        app.saveCurrentLibraryPlaybackHistoryForPlaybackClose()
        #expect(app.pendingLibraryPlaybackHistoryPresentationVideoPaths.isEmpty)

        let history = try #require(try app.library.libraryDatabase!.libraryPlaybackHistory(forVideoFile: videoURL))
        #expect(history.positionMilliseconds == 42_500)
        #expect(history.duration == 100.0)
        #expect(history.watchState == .finished)
    }
}

@MainActor
@Test
func libraryPlaybackCompletionMilestoneIgnoresManualFinishedState() async throws {
    try await withTemporarySegmentCompletionApp { app, database in
        let videoURL = URL(fileURLWithPath: "/Media/Show/Episode 1.mkv")
        try database.replaceEntries(
            subtitleFile: URL(fileURLWithPath: "/Media/Show/Episode 1.srt"),
            videoFile: videoURL,
            entries: [
                SubtitleEntry(
                    sequenceNumber: 1,
                    startTimecode: "00:01:24,000",
                    endTimecode: "00:01:25,000",
                    startMilliseconds: 84_000,
                    endMilliseconds: 85_000,
                    text: "library completion milestone"
                )
            ]
        )
        try app.library.libraryDatabase!.upsertLibraryPlaybackHistory(
            videoFile: videoURL,
            positionMilliseconds: 42_500,
            duration: 100
        )
        try app.library.libraryDatabase!.setLibraryWatchState(
            videoFile: videoURL,
            duration: 100,
            state: .finished
        )

        app.playback.ensurePlayerInitialized()
        defer {
            app.stopLibraryPlaybackHistoryTracking()
        }

        let playbackViewModel = try #require(app.playback.playbackViewModel)
        let player = try #require(app.playback.player)
        app.startLibraryPlaybackHistoryTracking(videoPath: videoURL.path)
        try app.library.libraryDatabase!.setLibraryWatchState(
            videoFile: videoURL,
            duration: 100,
            state: .watching
        )
        playbackViewModel.player(player, didUpdateDuration: 100)
        playbackViewModel.player(player, didUpdateTimePosition: 85)
        await Task.yield()

        app.saveCurrentLibraryPlaybackHistorySynchronously()

        let history = try #require(try app.library.libraryDatabase!.libraryPlaybackHistory(forVideoFile: videoURL))
        #expect(history.positionMilliseconds == 85_000)
        #expect(history.watchState == .finished)
    }
}

@MainActor
@Test
func libraryPlaybackHistorySaveMarksCompletedWhenPositionReachedFinishPoint() async throws {
    try await withTemporarySegmentCompletionApp { app, database in
        let videoURL = URL(fileURLWithPath: "/Media/Show/Episode 1.mkv")
        try database.replaceEntries(
            subtitleFile: URL(fileURLWithPath: "/Media/Show/Episode 1.srt"),
            videoFile: videoURL,
            entries: [
                SubtitleEntry(
                    sequenceNumber: 1,
                    startTimecode: "00:01:24,000",
                    endTimecode: "00:01:25,000",
                    startMilliseconds: 84_000,
                    endMilliseconds: 85_000,
                    text: "library completion milestone"
                )
            ]
        )

        app.playback.ensurePlayerInitialized()
        defer {
            app.stopLibraryPlaybackHistoryTracking()
        }

        let playbackViewModel = try #require(app.playback.playbackViewModel)
        let player = try #require(app.playback.player)
        playbackViewModel.player(player, didUpdateDuration: 100.0)
        playbackViewModel.player(player, didUpdateTimePosition: 85.0)
        await Task.yield()

        app.startLibraryPlaybackHistoryTracking(videoPath: videoURL.path)
        app.saveCurrentLibraryPlaybackHistorySynchronously()

        let history = try #require(try app.library.libraryDatabase!.libraryPlaybackHistory(forVideoFile: videoURL))
        #expect(history.positionMilliseconds == 85_000)
        #expect(history.watchState == .finished)
    }
}

@MainActor
@Test
func libraryPlaybackCompletionUsesVideoEndWhenLastSubtitleIsBeforeThreshold() async throws {
    try await withTemporarySegmentCompletionApp { app, database in
        let videoURL = URL(fileURLWithPath: "/Media/Show/Episode 1.mkv")
        try database.replaceEntries(
            subtitleFile: URL(fileURLWithPath: "/Media/Show/Episode 1.srt"),
            videoFile: videoURL,
            entries: [
                SubtitleEntry(
                    sequenceNumber: 1,
                    startTimecode: "00:00:01,000",
                    endTimecode: "00:00:02,000",
                    startMilliseconds: 1_000,
                    endMilliseconds: 2_000,
                    text: "early subtitle"
                )
            ]
        )

        app.playback.ensurePlayerInitialized()
        defer {
            app.stopLibraryPlaybackHistoryTracking()
        }

        let playbackViewModel = try #require(app.playback.playbackViewModel)
        let player = try #require(app.playback.player)
        app.startLibraryPlaybackHistoryTracking(videoPath: videoURL.path)

        playbackViewModel.player(player, didUpdateDuration: 100.0)
        await Task.yield()
        playbackViewModel.player(player, didUpdateTimePosition: 96.0)
        await Task.yield()
        app.saveCurrentLibraryPlaybackHistorySynchronously()

        let progressHistory = try #require(try app.library.libraryDatabase!.libraryPlaybackHistory(forVideoFile: videoURL))
        #expect(progressHistory.watchState == .watching)

        playbackViewModel.player(player, didUpdateTimePosition: 100.0)
        await Task.yield()
        app.saveCurrentLibraryPlaybackHistoryForPlaybackClose()

        let finishedHistory = try #require(try app.library.libraryDatabase!.libraryPlaybackHistory(forVideoFile: videoURL))
        #expect(finishedHistory.watchState == .finished)
    }
}

@MainActor
@Test
func naturalLibraryPlaybackCompletionOpensNextVideoAndPersistsCompletion() async throws {
    try await withTemporarySegmentCompletionApp { app, database in
        let firstVideo = LibraryVideo(
            videoPath: "/Media/Show/Episode 1.mkv",
            videoName: "Episode 1",
            duration: 100,
            subtitlePath: "/Media/Show/Episode 1.srt",
            subtitleFormat: .srt
        )
        let secondVideo = LibraryVideo(
            videoPath: "/Media/Show/Episode 2.mkv",
            videoName: "Episode 2",
            duration: 100,
            subtitlePath: "/Media/Show/Episode 2.srt",
            subtitleFormat: .srt
        )
        app.library.libraryPlaybackNavigationVideos = [firstVideo, secondVideo]
        app.library.selectedLibraryVideo = firstVideo
        app.playback.ensurePlayerInitialized()
        app.startLibraryPlaybackHistoryTracking(videoPath: firstVideo.videoPath)
        defer {
            app.stopLibraryPlaybackHistoryTracking()
            try? app.playback.player?.stop()
        }

        let playbackViewModel = try #require(app.playback.playbackViewModel)
        let player = try #require(app.playback.player)
        app.playback.setTestPlaybackReady(playing: true)
        playbackViewModel.player(player, didUpdateDuration: 100)
        await Task.yield()

        app.handlePlaybackFinishedNaturally()
        app.library.libraryPlaybackHistoryWriter.flush()
        for _ in 0..<3 {
            await Task.yield()
        }

        #expect(app.library.selectedLibraryVideo == secondVideo)
        let history = try #require(
            try app.library.libraryDatabase!.libraryPlaybackHistory(
                forVideoFile: URL(fileURLWithPath: firstVideo.videoPath)
            )
        )
        #expect(history.watchState == .finished)
        #expect(history.positionMilliseconds == 100_000)
    }
}

@MainActor
@Test
func singleEpisodeNaturalLibraryPlaybackCompletionPreservesFullDurationAndRestartsFromZeroOnReopen() async throws {
    try await withTemporarySegmentCompletionApp { app, _ in
        let onlyVideo = LibraryVideo(
            videoPath: "/Media/SingleEpisodeFolder/Episode 1.mkv",
            videoName: "Episode 1",
            duration: 100,
            subtitlePath: "/Media/SingleEpisodeFolder/Episode 1.srt",
            subtitleFormat: .srt
        )
        app.library.libraryPlaybackNavigationVideos = [onlyVideo]
        app.library.selectedLibraryVideo = onlyVideo
        app.playback.ensurePlayerInitialized()
        app.activePlaybackSource = .library(videoPath: onlyVideo.videoPath)
        app.startLibraryPlaybackHistoryTracking(videoPath: onlyVideo.videoPath)
        defer {
            app.stopLibraryPlaybackHistoryTracking()
            try? app.playback.player?.stop()
        }

        let playbackViewModel = try #require(app.playback.playbackViewModel)
        let player = try #require(app.playback.player)
        app.playback.setTestPlaybackReady(playing: true)
        playbackViewModel.player(player, didUpdateDuration: 100.0)
        playbackViewModel.player(player, didUpdateTimePosition: 99.96)
        await Task.yield()

        app.handlePlaybackFinishedNaturally()

        #expect(playbackViewModel.currentTime == 100.0)
        #expect(playbackViewModel.displayedCurrentTime == 100.0)
        #expect(app.library.libraryResumePositionMilliseconds(for: onlyVideo) == 0)

        // Staying on the completed playback page (periodic 5s save) and closing the playback surface
        // must keep positionMilliseconds at full duration rather than overwriting it with 99_960.
        app.saveCurrentLibraryPlaybackHistorySynchronously()
        app.saveCurrentLibraryPlaybackHistoryForPlaybackClose()

        let completedHistory = try #require(
            try app.library.libraryDatabase!.libraryPlaybackHistory(
                forVideoFile: URL(fileURLWithPath: onlyVideo.videoPath)
            )
        )
        #expect(completedHistory.watchState == .finished)
        #expect(completedHistory.positionMilliseconds == 100_000)
        #expect(app.library.libraryResumePositionMilliseconds(for: onlyVideo) == 0)

        // Pressing Play while remaining at the end of the last video restarts from 00:00.
        app.togglePlaybackFromUser()
        #expect(app.playback.playbackStatus == .playing)
        #expect(playbackViewModel.isPlaying)
        #expect(playbackViewModel.currentTime == 0.0)
        #expect(playbackViewModel.displayedCurrentTime == 0.0)
        #expect(playbackViewModel.feedback?.icon == .play)

        // Seeking backward after natural completion while remaining on the playback page
        // saves the newly seeked position normally.
        playbackViewModel.player(player, didUpdateTimePosition: 42.0)
        await Task.yield()
        app.saveCurrentLibraryPlaybackHistoryForPlaybackClose()

        let seekedHistory = try #require(
            try app.library.libraryDatabase!.libraryPlaybackHistory(
                forVideoFile: URL(fileURLWithPath: onlyVideo.videoPath)
            )
        )
        #expect(seekedHistory.watchState == .finished)
        #expect(seekedHistory.positionMilliseconds == 42_000)
        #expect(app.library.libraryResumePositionMilliseconds(for: onlyVideo) == 42_000)
    }
}

@MainActor
@Test
func staleNaturalLibraryCompletionCannotAdvanceReplacementSelection() async throws {
    try await withTemporarySegmentCompletionApp { app, database in
        let firstVideo = LibraryVideo(
            videoPath: "/Media/Show/Episode 1.mkv",
            videoName: "Episode 1",
            duration: 100,
            subtitlePath: "/Media/Show/Episode 1.srt",
            subtitleFormat: .srt
        )
        let secondVideo = LibraryVideo(
            videoPath: "/Media/Show/Episode 2.mkv",
            videoName: "Episode 2",
            duration: 100,
            subtitlePath: "/Media/Show/Episode 2.srt",
            subtitleFormat: .srt
        )
        let thirdVideo = LibraryVideo(
            videoPath: "/Media/Show/Episode 3.mkv",
            videoName: "Episode 3",
            duration: 100,
            subtitlePath: "/Media/Show/Episode 3.srt",
            subtitleFormat: .srt
        )
        app.library.libraryPlaybackNavigationVideos = [
            firstVideo,
            secondVideo,
            thirdVideo
        ]
        app.library.selectedLibraryVideo = secondVideo
        app.activePlaybackSource = .library(videoPath: firstVideo.videoPath)

        app.handlePlaybackFinishedNaturally()

        #expect(app.library.selectedLibraryVideo == secondVideo)
        let staleHistory = try app.library.libraryDatabase!.libraryPlaybackHistory(
            forVideoFile: URL(fileURLWithPath: firstVideo.videoPath)
        )
        #expect(staleHistory == nil)
    }
}

@MainActor
@Test
func chromeSnapshotReflectsCueQueuePlaybackOnlyForSearchAndExcerptAndStaysStableAcrossCueSwitches() async throws {
    try await withTemporarySegmentCompletionApp { app, _ in
        #expect(!app.playback.chromeSnapshot.isCueQueuePlayback)

        // 1. Search cue playback -> isCueQueuePlayback == true
        let firstCue = segmentCompletionSearchResult(entryID: 1)
        let secondCue = SubtitleSearchResult(
            entryID: 2,
            subtitleFileID: 2,
            subtitlePath: "/Media/OtherEpisode.srt",
            subtitleFormat: .srt,
            videoPath: "/Media/OtherEpisode.mkv",
            videoName: "OtherEpisode",
            startMilliseconds: 3_000,
            endMilliseconds: 4_500,
            content: "world",
            cueLines: ["world"],
            searchRank: 1
        )
        app.openSearchResult(firstCue)
        #expect(app.playback.chromeSnapshot.isCueQueuePlayback)

        // Switching to another Search cue (even in another video) keeps isCueQueuePlayback == true continuously.
        app.openSearchResult(secondCue)
        #expect(app.playback.chromeSnapshot.isCueQueuePlayback)

        // 2. Excerpt cue playback -> isCueQueuePlayback == true
        let excerptItem = Excerpt(
            id: 10,
            subtitleFileID: 1,
            subtitlePath: "/Media/Segment.srt",
            subtitleFormat: .srt,
            videoPath: "/Media/Segment.mkv",
            videoName: "Segment",
            startMilliseconds: 1_000,
            endMilliseconds: 2_500,
            content: "hello",
            isValid: true,
            createdAt: "2026-10-25T00:00:00Z"
        )
        app.openExcerpt(excerptItem, allowsUnavailableTarget: true)
        #expect(app.playback.chromeSnapshot.isCueQueuePlayback)

        // 3. Library / Recent Videos playback -> isCueQueuePlayback == false immediately
        let libraryVideo = LibraryVideo(
            videoPath: "/Media/Show/Episode 1.mkv",
            videoName: "Episode 1",
            duration: 100,
            subtitlePath: "/Media/Show/Episode 1.srt",
            subtitleFormat: .srt
        )
        app.openLibraryVideo(libraryVideo)
        #expect(!app.playback.chromeSnapshot.isCueQueuePlayback)

        // 4. Stop playback -> isCueQueuePlayback == false
        app.stopPlayback()
        #expect(!app.playback.chromeSnapshot.isCueQueuePlayback)
    }
}

@MainActor
@Test
func cueAutoPauseAndAutoSwitchStaySilentAtQueueEndAndEmptyQueueWhileAdvancingToRemainingValidCue() async throws {
    try await withTemporarySegmentCompletionApp { app, database in
        app.userDefaults.set(0.0, forKey: PlaybackStore.playbackVolumeKey)
        app.playback.ensurePlayerInitialized()
        app.settings.autoPauseAfterCueFinishesEnabled = true
        app.settings.autoSwitchToNextCuesInPlaylistEnabled = true
        app.settings.setAutoSwitchCueSequenceGapMilliseconds(0)

        for name in ["A", "B"] {
            try database.replaceEntries(
                subtitleFile: URL(fileURLWithPath: "/Media/\(name).srt"),
                videoFile: URL(fileURLWithPath: "/Media/\(name).mkv"),
                entries: [
                    SubtitleEntry(
                        sequenceNumber: 1,
                        startTimecode: "00:00:01,000",
                        endTimecode: "00:00:02,500",
                        startMilliseconds: 1_000,
                        endMilliseconds: 2_500,
                        text: "placeholder \(name)"
                    )
                ]
            )
        }
        let results = try #require(app.search.database)
            .searchPage("placeholder", limit: 10)
            .results
            .sorted { $0.videoPath < $1.videoPath }
        #expect(results.count == 2)
        app.search.replaceResultState(
            results: results,
            status: .completed,
            totalCount: results.count,
            fileSummaries: [],
            countState: .exact,
            knownResultCount: results.count,
            knownFileCount: results.count,
            hasMore: false
        )

        // 1. Search last item (2/2): Auto Pause fires, Auto Switch stays silent; manual Next still shows edge HUD.
        app.openSearchResult(
            results[1],
            playbackSearchPromotion: PlaybackSearchPromotion(
                query: "placeholder",
                scopePaths: [],
                selectedOrdinal: 1
            )
        )
        app.playback.cancelPendingPlaybackOpenTask()
        #expect(app.playback.chromeSnapshot.formattedCueQueueProgress == "2/2")
        app.playback.setTestPlaybackReady(playing: true)
        app.playback.beginCueAutoStopPlayback()
        let lastSearchBoundary = try #require(app.playback.configureCueAutoStopBoundary(
            startMilliseconds: results[1].startMilliseconds,
            endMilliseconds: results[1].endMilliseconds
        ))
        app.playback.playbackViewModel?.clearFeedback()
        app.playback.handleCueAutoStopBoundaryReached(
            endMilliseconds: lastSearchBoundary.endMilliseconds
        )
        await Task.yield()

        #expect(app.playback.playbackStatus == .paused)
        #expect(app.playback.autoSwitchCueSequenceTask == nil)
        #expect(app.playback.playbackViewModel?.feedback == nil)

        app.goNext()
        #expect(app.playback.playbackViewModel?.feedback?.text == "Already at Last Cue")

        // 2. Single-cue Deep Link (1/1): Auto Pause fires silently, Auto Switch stays silent; manual Next still shows edge HUD.
        let deepLinkSource = app.makeCueDeepLinkPlaybackPlaylistSource(result: results[0])
        app.openSearchResult(results[0], playlistSourceOverride: deepLinkSource)
        app.playback.cancelPendingPlaybackOpenTask()
        #expect(app.playback.chromeSnapshot.formattedCueQueueProgress == "1/1")
        app.playback.setTestPlaybackReady(playing: true)
        app.playback.beginCueAutoStopPlayback()
        let deepLinkBoundary = try #require(app.playback.configureCueAutoStopBoundary(
            startMilliseconds: results[0].startMilliseconds,
            endMilliseconds: results[0].endMilliseconds
        ))
        app.playback.playbackViewModel?.clearFeedback()
        app.playback.handleCueAutoStopBoundaryReached(
            endMilliseconds: deepLinkBoundary.endMilliseconds
        )
        await Task.yield()

        #expect(app.playback.playbackStatus == .paused)
        #expect(app.playback.autoSwitchCueSequenceTask == nil)
        #expect(app.playback.playbackViewModel?.feedback == nil)

        app.goNext()
        #expect(app.playback.playbackViewModel?.feedback?.text == "Already at Last Cue")

        // 3. Stale current cue with remaining valid item (-/1) still auto-switches to 1/1 without Auto Pause HUD flicker;
        //    once all items leave library (-/0), Auto Switch stays silent while manual Next shows No Available Cues.
        app.openSearchResult(
            results[0],
            playbackSearchPromotion: PlaybackSearchPromotion(
                query: "placeholder",
                scopePaths: [],
                selectedOrdinal: 0
            )
        )
        app.playback.cancelPendingPlaybackOpenTask()
        #expect(app.playback.chromeSnapshot.formattedCueQueueProgress == "1/2")
        app.playback.setTestPlaybackReady(playing: true)
        app.playback.beginCueAutoStopPlayback()
        let staleCurrentBoundary = try #require(app.playback.configureCueAutoStopBoundary(
            startMilliseconds: results[0].startMilliseconds,
            endMilliseconds: results[0].endMilliseconds
        ))

        app.holdPlaybackBeforeIndexedContentChange()
        try database.replaceEntries(
            subtitleFile: URL(fileURLWithPath: "/Media/A.srt"),
            videoFile: URL(fileURLWithPath: "/Media/A.mkv"),
            entries: []
        )
        app.reconcilePlaybackAfterIndexedContentChange()
        #expect(app.currentPlaybackItemLeftLibrary)
        #expect(app.playback.chromeSnapshot.formattedCueQueueProgress == "-/1")

        app.playback.playbackViewModel?.clearFeedback()
        app.playback.handleCueAutoStopBoundaryReached(
            endMilliseconds: staleCurrentBoundary.endMilliseconds
        )
        #expect(app.playback.playbackViewModel?.feedback == nil)
        for _ in 0..<10 where app.playback.autoSwitchCueSequenceTask != nil {
            await Task.yield()
        }
        app.playback.cancelPendingPlaybackOpenTask()
        #expect(app.search.selectedSearchResult?.entryID == results[1].entryID)
        #expect(!app.currentPlaybackItemLeftLibrary)
        #expect(app.playback.chromeSnapshot.formattedCueQueueProgress == "1/1")
        #expect(app.playback.playbackViewModel?.feedback?.text == "Auto Switch")

        app.playback.setTestPlaybackReady(playing: true)
        app.playback.beginCueAutoStopPlayback()
        let emptyQueueBoundary = try #require(app.playback.configureCueAutoStopBoundary(
            startMilliseconds: results[1].startMilliseconds,
            endMilliseconds: results[1].endMilliseconds
        ))
        app.holdPlaybackBeforeIndexedContentChange()
        try database.replaceEntries(
            subtitleFile: URL(fileURLWithPath: "/Media/B.srt"),
            videoFile: URL(fileURLWithPath: "/Media/B.mkv"),
            entries: []
        )
        app.reconcilePlaybackAfterIndexedContentChange()
        #expect(app.currentPlaybackItemLeftLibrary)
        #expect(app.playback.chromeSnapshot.formattedCueQueueProgress == "-/0")

        app.playback.playbackViewModel?.clearFeedback()
        app.playback.handleCueAutoStopBoundaryReached(
            endMilliseconds: emptyQueueBoundary.endMilliseconds
        )
        await Task.yield()

        #expect(app.playback.playbackStatus == .paused)
        #expect(app.playback.autoSwitchCueSequenceTask == nil)
        #expect(app.playback.playbackViewModel?.feedback == nil)

        app.goNext()
        #expect(app.playback.playbackViewModel?.feedback?.text == "No Available Cues")
    }
}

@MainActor
@Test
func chromeSnapshotReflectsCueQueueProgressAcrossExcerptQueueAndUnformattedLargeCounts() async throws {
    try await withTemporarySegmentCompletionApp { app, database in
        app.userDefaults.set(0.0, forKey: PlaybackStore.playbackVolumeKey)
        app.playback.ensurePlayerInitialized()
        let largeSnapshot = PlaybackChromeSnapshot(
            displayTitle: "Large Queue",
            canGoPrevious: true,
            canGoNext: true,
            hasPlaybackSelection: true,
            isCueQueuePlayback: true,
            isVideoPlaylist: false,
            cueQueueCurrentPosition: 1_234,
            cueQueueTotalCount: 10_500
        )
        #expect(largeSnapshot.formattedCueQueueProgress == "1234/10500")

        let excerptDatabase = try #require(app.excerpt.database)
        let list = try excerptDatabase.createExcerptList(name: "Queue")
        var excerpts: [Excerpt] = []
        var cueIDs: [Int64] = []
        for name in ["A", "B"] {
            try database.replaceEntries(
                subtitleFile: URL(fileURLWithPath: "/Media/\(name).srt"),
                videoFile: URL(fileURLWithPath: "/Media/\(name).mkv"),
                entries: [
                    SubtitleEntry(
                        sequenceNumber: 1,
                        startTimecode: "00:00:01,000",
                        endTimecode: "00:00:02,500",
                        startMilliseconds: 1_000,
                        endMilliseconds: 2_500,
                        text: "excerpt \(name)"
                    )
                ]
            )
            let selection = try #require(
                try app.playback.playbackSubtitleDatabase?.cueTextSelection(
                    forSubtitleFile: URL(fileURLWithPath: "/Media/\(name).srt"),
                    atMilliseconds: 1_500
                )
            )
            cueIDs.append(try #require(selection.cueLineID))
            excerpts.append(try excerptDatabase.upsertExcerpt(selection: selection, listID: list.id))
        }

        app.settings.autoPauseAfterCueFinishesEnabled = true
        app.settings.autoSwitchToNextCuesInPlaylistEnabled = true
        app.settings.setAutoSwitchCueSequenceGapMilliseconds(0)

        app.openExcerpt(
            excerpts[0],
            cueID: cueIDs[0],
            navigationCueIDs: cueIDs,
            sourceListID: list.id,
            playlistSelectedOrdinal: 0
        )
        app.playback.cancelPendingPlaybackOpenTask()
        #expect(app.playback.chromeSnapshot.formattedCueQueueProgress == "1/2")

        app.goNext()
        app.playback.cancelPendingPlaybackOpenTask()
        #expect(app.playback.chromeSnapshot.formattedCueQueueProgress == "2/2")

        // Excerpt last item (2/2) Auto Switch stays silent.
        app.playback.setTestPlaybackReady(playing: true)
        app.playback.beginCueAutoStopPlayback()
        let excerptLastBoundary = try #require(app.playback.configureCueAutoStopBoundary(
            startMilliseconds: excerpts[1].startMilliseconds,
            endMilliseconds: excerpts[1].endMilliseconds
        ))
        app.playback.playbackViewModel?.clearFeedback()
        app.playback.handleCueAutoStopBoundaryReached(
            endMilliseconds: excerptLastBoundary.endMilliseconds
        )
        await Task.yield()
        #expect(app.playback.autoSwitchCueSequenceTask == nil)
        #expect(app.playback.playbackViewModel?.feedback == nil)
        app.goNext()
        #expect(app.playback.playbackViewModel?.feedback?.text == "Already at Last Cue")

        // Excerpt all items removed (-/0) Auto Switch stays silent while manual Next shows No Available Cues.
        app.playback.setTestPlaybackReady(playing: true)
        app.playback.beginCueAutoStopPlayback()
        let excerptEmptyBoundary = try #require(app.playback.configureCueAutoStopBoundary(
            startMilliseconds: excerpts[1].startMilliseconds,
            endMilliseconds: excerpts[1].endMilliseconds
        ))
        app.holdPlaybackBeforeIndexedContentChange()
        for name in ["A", "B"] {
            try database.replaceEntries(
                subtitleFile: URL(fileURLWithPath: "/Media/\(name).srt"),
                videoFile: URL(fileURLWithPath: "/Media/\(name).mkv"),
                entries: []
            )
        }
        app.reconcilePlaybackAfterIndexedContentChange()
        #expect(app.playback.chromeSnapshot.formattedCueQueueProgress == "-/0")

        app.playback.playbackViewModel?.clearFeedback()
        app.playback.handleCueAutoStopBoundaryReached(
            endMilliseconds: excerptEmptyBoundary.endMilliseconds
        )
        await Task.yield()
        #expect(app.playback.autoSwitchCueSequenceTask == nil)
        #expect(app.playback.playbackViewModel?.feedback == nil)
        app.goNext()
        #expect(app.playback.playbackViewModel?.feedback?.text == "No Available Cues")
    }
}

@MainActor
@Test
func cueQueueSourceSnapshotLocksSearchExcerptAndDeepLinkAndMatchesLayoutTokens() async throws {
    #expect(PlaybackChromeMetrics.cueQueueBarHeight == 72)
    #expect(PlaybackChromeMetrics.cueQueueInfoRowHeight == 22)
    #expect(PlaybackChromeMetrics.cueQueueControlHeight == 28)
    #expect(PlaybackChromeMetrics.cueQueueBarPadding == 8)
    #expect(PlaybackChromeMetrics.cueQueueProgressLeadingPadding == 4)
    #expect(PlaybackChromeMetrics.cueQueueProgressFontSize == 18)
    #expect(PlaybackChromeMetrics.cueQueueBarRowGap == 6)
    #expect(PlaybackChromeMetrics.cueQueueInfoRowGap == 20)
    #expect(PlaybackChromeMetrics.cueQueueBarItemGap == 8)
    #expect(PlaybackChromeMetrics.cueQueueToggleIconSize == 16)
    #expect(PlaybackChromeMetrics.cueQueueStepperButtonSize == 22)
    #expect(PlaybackChromeMetrics.cueQueueSourceIconSize == 14)
    #expect(
        WorkbenchControlMetrics.redesignSpacing5
            + PlaybackChromeMetrics.cueQueueBarPadding
            + PlaybackChromeMetrics.cueQueueProgressLeadingPadding
            == PlaybackChromeMetrics.progressRowHorizontalPadding
    )

    try await withTemporarySegmentCompletionApp { app, database in
        app.userDefaults.set(0.0, forKey: PlaybackStore.playbackVolumeKey)
        app.playback.ensurePlayerInitialized()
        let excerptDatabase = try #require(app.excerpt.database)
        let list = try excerptDatabase.createExcerptList(name: "Locked Excerpt List")
        var excerpts: [Excerpt] = []
        var excerptCueIDs: [Int64] = []
        for name in ["A", "B"] {
            try database.replaceEntries(
                subtitleFile: URL(fileURLWithPath: "/Media/\(name).srt"),
                videoFile: URL(fileURLWithPath: "/Media/\(name).mkv"),
                entries: [
                    SubtitleEntry(
                        sequenceNumber: 1,
                        startTimecode: "00:00:01,000",
                        endTimecode: "00:00:02,500",
                        startMilliseconds: 1_000,
                        endMilliseconds: 2_500,
                        text: "snapshot cue \(name)"
                    )
                ]
            )
            let selection = try #require(
                try app.playback.playbackSubtitleDatabase?.cueTextSelection(
                    forSubtitleFile: URL(fileURLWithPath: "/Media/\(name).srt"),
                    atMilliseconds: 1_500
                )
            )
            excerptCueIDs.append(try #require(selection.cueLineID))
            excerpts.append(try excerptDatabase.upsertExcerpt(selection: selection, listID: list.id))
        }
        let searchDatabase = try #require(app.search.database)
        let results = try searchDatabase
            .searchPage("snapshot cue", limit: 100)
            .results
            .sorted { $0.videoPath < $1.videoPath }
        #expect(results.count == 2)

        // 1. Search queue locks trimmed query; Command Panel edits without playback and Next navigation preserve it.
        app.search.updateQuery("  snapshot cue  ")
        app.search.replaceResultState(
            results: results,
            status: .completed,
            totalCount: results.count,
            fileSummaries: [],
            countState: .exact,
            knownResultCount: results.count,
            knownFileCount: results.count,
            hasMore: false
        )
        app.openSearchResult(results[0])
        app.playback.cancelPendingPlaybackOpenTask()
        #expect(app.playback.playlistSource?.cueQueueSource == .search(query: "snapshot cue"))
        #expect(app.playback.chromeSnapshot.cueQueueSource == .search(query: "snapshot cue"))
        #expect(app.playback.chromeSnapshot.cueQueueSource?.icon == .magnifyingGlass)
        #expect(app.playback.chromeSnapshot.cueQueueSource?.iconWeight == .regular)
        #expect(app.playback.chromeSnapshot.cueQueueSource?.displayText == "snapshot cue")

        app.search.updateQuery("unsent command panel draft")
        _ = app.search.advanceResultListGeneration()
        #expect(app.playback.playlistSource?.cueQueueSource == .search(query: "snapshot cue"))
        #expect(app.playback.chromeSnapshot.cueQueueSource == .search(query: "snapshot cue"))

        app.goNext()
        app.playback.cancelPendingPlaybackOpenTask()
        #expect(app.playback.playlistPosition?.ordinal == 1)
        #expect(app.playback.chromeSnapshot.cueQueueSource == .search(query: "snapshot cue"))

        // 2. Starting a new search playback updates the locked source even when the first cue matches.
        app.search.updateQuery("snapshot")
        _ = app.search.advanceResultListGeneration()
        app.search.replaceResultState(
            results: results,
            status: .completed,
            totalCount: results.count,
            fileSummaries: [],
            countState: .exact,
            knownResultCount: results.count,
            knownFileCount: results.count,
            hasMore: false
        )
        app.openSearchResult(
            results[0],
            playbackSearchPromotion: PlaybackSearchPromotion(
                query: "snapshot",
                scopePaths: [],
                selectedOrdinal: 0
            )
        )
        app.playback.cancelPendingPlaybackOpenTask()
        #expect(app.playback.playlistSource?.cueQueueSource == .search(query: "snapshot"))
        #expect(app.playback.chromeSnapshot.cueQueueSource == .search(query: "snapshot"))

        // 3. Excerpt queue locks list name; deleting the list in the background preserves the locked snapshot.
        app.openExcerpt(
            excerpts[0],
            cueID: excerptCueIDs[0],
            navigationCueIDs: excerptCueIDs,
            sourceListID: list.id,
            playlistSelectedOrdinal: 0
        )
        app.playback.cancelPendingPlaybackOpenTask()
        #expect(app.playback.playlistSource?.cueQueueSource == .excerpt(listName: "Locked Excerpt List"))
        #expect(app.playback.chromeSnapshot.cueQueueSource == .excerpt(listName: "Locked Excerpt List"))
        #expect(app.playback.chromeSnapshot.cueQueueSource?.icon == .bookmarkSimple)
        #expect(app.playback.chromeSnapshot.cueQueueSource?.iconWeight == .fill)
        #expect(PlaybackCueQueueSource.deepLink.iconWeight == .regular)
        #expect(app.playback.chromeSnapshot.cueQueueSource?.displayText == "Locked Excerpt List")

        #expect(app.deleteExcerptList(id: list.id))
        app.refreshPlaybackChromeSnapshot(displayTitle: app.playback.chromeSnapshot.displayTitle)
        #expect(app.playback.playlistSource?.cueQueueSource == .excerpt(listName: "Locked Excerpt List"))
        #expect(app.playback.chromeSnapshot.cueQueueSource == .excerpt(listName: "Locked Excerpt List"))
    }
}

@MainActor
@discardableResult
private func selectSegmentCompletionSearchQueue(
    _ app: AppCoordinator
) -> (first: SubtitleSearchResult, second: SubtitleSearchResult) {
    let first = segmentCompletionSearchResult(entryID: 1)
    let second = SubtitleSearchResult(
        entryID: 2,
        subtitleFileID: 2,
        subtitlePath: first.subtitlePath,
        subtitleFormat: first.subtitleFormat,
        videoPath: first.videoPath,
        videoName: first.videoName,
        startMilliseconds: 3_000,
        endMilliseconds: 4_500,
        content: "second",
        cueLines: ["second"],
        searchRank: 1
    )
    let items = [first, second]
    let source = PlaybackPlaylistSource(
        origin: .search(resultListGeneration: 1),
        totalCount: items.count
    ) { ordinal in
        items.indices.contains(ordinal)
            ? PlaybackPlaylistItem(searchResult: items[ordinal], ordinal: ordinal)
            : nil
    }
    app.activePlaybackSource = .search
    app.currentPlaybackItemLeftLibrary = false
    app.playback.setPlaylistSource(source, playbackSearchSelectedOrdinal: 0)
    app.search.selectResult(first)
    return (first, second)
}

private func segmentCompletionSearchResult(entryID: Int64) -> SubtitleSearchResult {
    SubtitleSearchResult(
        entryID: entryID,
        subtitleFileID: entryID,
        subtitlePath: "/Media/Segment.srt",
        subtitleFormat: .srt,
        videoPath: "/Media/Segment.mkv",
        videoName: "Segment",
        startMilliseconds: 1_000,
        endMilliseconds: 2_500,
        content: "hello",
        cueLines: ["hello"]
    )
}

@MainActor
private func withTemporarySegmentCompletionApp(
    _ body: @MainActor (AppCoordinator, IndexingDatabase) async throws -> Void
) async throws {
    let suiteName = "CueSeekerSegmentCompletionTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let databaseURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerSegmentCompletionTests-\(UUID().uuidString)")
        .appendingPathExtension("sqlite")
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        removeTemporaryDatabase(at: databaseURL)
        try? FileManager.default.removeItem(atPath: databaseURL.path + "-wal")
        try? FileManager.default.removeItem(atPath: databaseURL.path + "-shm")
    }

    _ = NSApplication.shared
    userDefaults.set(
        AppLanguage.english.rawValue,
        forKey: AppLocalization.appLanguageDefaultsKey
    )
    let app = AppCoordinator(userDefaults: userDefaults, databaseURL: databaseURL)
    let database = try #require(app.indexingDatabase)
    try await body(app, database)
}
