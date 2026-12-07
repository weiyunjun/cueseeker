import Testing
@testable import CueSeekerCore

@Test
func libraryPlaybackStartPositionRestartsOnlyWhenProgressReachedEnd() {
    let manuallyFinishedPartialHistory = LibraryPlaybackHistory(
        videoPath: "/Media/Episode 1.mkv",
        positionMilliseconds: 85_000,
        duration: 100,
        startedAt: "2026-07-19T00:00:00Z",
        completedAt: "2026-07-19T00:01:25Z",
        updatedAt: "2026-07-19T00:01:25Z"
    )
    let completedProgressHistory = LibraryPlaybackHistory(
        videoPath: "/Media/Episode 2.mkv",
        positionMilliseconds: 100_000,
        duration: 100,
        startedAt: "2026-07-19T00:00:00Z",
        completedAt: nil,
        updatedAt: "2026-07-19T00:01:40Z"
    )
    let partialHistoryWithoutDuration = LibraryPlaybackHistory(
        videoPath: "/Media/Episode 3.mkv",
        positionMilliseconds: 42_500,
        duration: nil,
        startedAt: "2026-07-19T00:00:00Z",
        completedAt: "2026-07-19T00:00:42Z",
        updatedAt: "2026-07-19T00:00:42Z"
    )

    #expect(
        LibraryPlaybackIntentResolver.startPositionMilliseconds(
            history: manuallyFinishedPartialHistory
        ) == 85_000
    )
    #expect(
        LibraryPlaybackIntentResolver.startPositionMilliseconds(
            history: completedProgressHistory
        ) == 0
    )
    #expect(
        LibraryPlaybackIntentResolver.startPositionMilliseconds(
            history: partialHistoryWithoutDuration
        ) == 42_500
    )
    #expect(
        LibraryPlaybackIntentResolver.startPositionMilliseconds(history: nil)
            == 0
    )
}

@Test
func libraryPlaybackCompletionAdvancesOnlyWhenNextVideoExists() {
    #expect(
        LibraryPlaybackIntentResolver.completionAction(hasNextVideo: true)
            == .playNextVideo
    )
    #expect(
        LibraryPlaybackIntentResolver.completionAction(hasNextVideo: false)
            == .remainAtEnd
    )
    #expect(
        LibraryPlaybackIntentResolver.shouldRestartFromBeginningOnPlay(
            hasNextVideo: false,
            currentTime: 100.0,
            duration: 100.0
        )
    )
    #expect(
        !LibraryPlaybackIntentResolver.shouldRestartFromBeginningOnPlay(
            hasNextVideo: true,
            currentTime: 100.0,
            duration: 100.0
        )
    )
    #expect(
        !LibraryPlaybackIntentResolver.shouldRestartFromBeginningOnPlay(
            hasNextVideo: false,
            currentTime: 42.5,
            duration: 100.0
        )
    )
}

@Test
func libraryPlaybackCompletionAndEndResumeRespectAutoPlayNextVideoAndPlaybackMode() {
    #expect(
        LibraryPlaybackIntentResolver.completionAction(
            hasNextVideo: true,
            autoPlayNextVideoEnabled: true
        ) == .playNextVideo
    )
    #expect(
        LibraryPlaybackIntentResolver.completionAction(
            hasNextVideo: true,
            autoPlayNextVideoEnabled: false
        ) == .remainAtEnd
    )
    #expect(
        LibraryPlaybackIntentResolver.completionAction(
            hasNextVideo: false,
            autoPlayNextVideoEnabled: true
        ) == .remainAtEnd
    )
    #expect(
        LibraryPlaybackIntentResolver.completionAction(
            hasNextVideo: false,
            autoPlayNextVideoEnabled: false
        ) == .remainAtEnd
    )

    // Video playlist + Auto Play ON: next video advances, last video restarts from 00:00.
    #expect(
        LibraryPlaybackIntentResolver.resumeAction(
            isVideoPlaylist: true,
            hasNextVideo: true,
            autoPlayNextVideoEnabled: true,
            currentTime: 100.0,
            duration: 100.0
        ) == .playNextVideo
    )
    #expect(
        LibraryPlaybackIntentResolver.resumeAction(
            isVideoPlaylist: true,
            hasNextVideo: false,
            autoPlayNextVideoEnabled: true,
            currentTime: 100.0,
            duration: 100.0
        ) == .restartFromBeginning
    )

    // Video playlist + Auto Play OFF: always stays paused at end regardless of next video.
    #expect(
        LibraryPlaybackIntentResolver.resumeAction(
            isVideoPlaylist: true,
            hasNextVideo: true,
            autoPlayNextVideoEnabled: false,
            currentTime: 100.0,
            duration: 100.0
        ) == .remainPausedAtEnd
    )
    #expect(
        LibraryPlaybackIntentResolver.resumeAction(
            isVideoPlaylist: true,
            hasNextVideo: false,
            autoPlayNextVideoEnabled: false,
            currentTime: 100.0,
            duration: 100.0
        ) == .remainPausedAtEnd
    )

    // Cue queue (Search / Excerpt / deep link): stays paused at end regardless of setting.
    #expect(
        LibraryPlaybackIntentResolver.resumeAction(
            isVideoPlaylist: false,
            hasNextVideo: true,
            autoPlayNextVideoEnabled: true,
            currentTime: 100.0,
            duration: 100.0
        ) == .remainPausedAtEnd
    )
    #expect(
        LibraryPlaybackIntentResolver.resumeAction(
            isVideoPlaylist: false,
            hasNextVideo: false,
            autoPlayNextVideoEnabled: false,
            currentTime: 100.0,
            duration: 100.0
        ) == .remainPausedAtEnd
    )

    // Before video end: normal resume in every mode.
    #expect(
        LibraryPlaybackIntentResolver.resumeAction(
            isVideoPlaylist: true,
            hasNextVideo: false,
            autoPlayNextVideoEnabled: false,
            currentTime: 99.5,
            duration: 100.0
        ) == .resumeNormalPlayback
    )
    #expect(
        LibraryPlaybackIntentResolver.resumeAction(
            isVideoPlaylist: false,
            hasNextVideo: false,
            autoPlayNextVideoEnabled: true,
            currentTime: 42.5,
            duration: 100.0
        ) == .resumeNormalPlayback
    )
}

@Test
func libraryPlaybackCompletionThresholdRespectsFinishMetadataAndDuration() {
    let finishMetadata = SubtitlePlaybackFinishMetadata(
        primaryStyles: ["Default"],
        primaryStyleLastEndMilliseconds: 85_000,
        lastSubtitleEndMilliseconds: 95_000
    )

    #expect(
        !LibraryPlaybackIntentResolver.shouldMarkPlaybackCompleted(
            positionMilliseconds: 84_999,
            duration: 100,
            finishMetadata: finishMetadata
        )
    )
    #expect(
        LibraryPlaybackIntentResolver.shouldMarkPlaybackCompleted(
            positionMilliseconds: 85_000,
            duration: 100,
            finishMetadata: finishMetadata
        )
    )
    #expect(
        !LibraryPlaybackIntentResolver.shouldMarkPlaybackCompleted(
            positionMilliseconds: 90_000,
            duration: nil,
            finishMetadata: finishMetadata
        )
    )
    #expect(
        !LibraryPlaybackIntentResolver.shouldMarkPlaybackCompleted(
            positionMilliseconds: 90_000,
            duration: 0,
            finishMetadata: finishMetadata
        )
    )
    #expect(
        !LibraryPlaybackIntentResolver.shouldMarkPlaybackCompleted(
            positionMilliseconds: 90_000,
            duration: 100,
            finishMetadata: nil
        )
    )
}
