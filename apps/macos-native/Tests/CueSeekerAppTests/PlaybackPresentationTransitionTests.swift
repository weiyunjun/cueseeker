import Foundation
import Testing
import CueSeekerCore
import CueSeekerPlayback
@testable import CueSeekerApp

@Test
@MainActor
func playbackInVideoTransitionImmediatelyUpdatesProgressToTargetAndHoldsSubtitleUntilCommit() async {
    let (store, player, viewModel) = makeTestPlaybackHost()
    viewModel.duration = 90
    viewModel.setSubtitleCues(
        [presentationCue(text: "old", startMilliseconds: 1_000)],
        currentTimeMilliseconds: 1_000
    )
    store.setTestPlaybackReady(playing: true)
    viewModel.player(player, didUpdateVideoAspectRatio: 16.0 / 9.0)
    await Task.yield()

    viewModel.preparePresentationTransition(
        to: 6,
        subtitleCues: [presentationCue(text: "target", startMilliseconds: 6_000)]
    )
    viewModel.bindPendingPresentation(to: 41)

    #expect(!viewModel.isOpeningNewVideo)
    #expect(viewModel.currentTime == 6)
    #expect(viewModel.displayedCurrentTime == 6)
    #expect(viewModel.duration == 90)

    viewModel.player(player, didUpdateTimePosition: 2.0)
    viewModel.player(player, didUpdateDuration: 120)
    viewModel.player(player, didUpdateVideoAspectRatio: 4.0 / 3.0)
    viewModel.player(player, didUpdatePaused: true)
    await Task.yield()

    #expect(viewModel.currentTime == 6)
    #expect(viewModel.displayedCurrentTime == 6)
    #expect(viewModel.activeSubtitleText == "old")
    #expect(viewModel.isPlaying)
    #expect(viewModel.duration == 90)
    #expect(viewModel.videoAspectRatio == 16.0 / 9.0)
    #expect(store.controlState.isPendingPresentation)

    viewModel.player(
        player,
        didCommitPresentationAtMilliseconds: 6_100,
        generation: 41,
        playing: true,
        videoSize: CGSize(width: 1_440, height: 1_080)
    )
    #expect(viewModel.videoAspectRatio == 4.0 / 3.0)
    await Task.yield()

    #expect(viewModel.currentTime == 6.1)
    #expect(viewModel.displayedCurrentTime == 6.1)
    #expect(viewModel.activeSubtitleText == "target")
    #expect(viewModel.isPlaying)
    #expect(store.controlState.mediaPhase == .ready)
    #expect(store.playbackStatus == .playing)
}

@Test
@MainActor
func playbackNewVideoOpeningResetsProgressToZeroAndIgnoresPlayPauseUntilCommit() async {
    let (store, player, viewModel) = makeTestPlaybackHost()
    viewModel.duration = 180
    viewModel.setSubtitleCues(
        [presentationCue(text: "previous video cue", startMilliseconds: 42_000)],
        currentTimeMilliseconds: 42_000
    )
    store.setTestPlaybackReady(playing: false)
    viewModel.player(player, didUpdateVideoAspectRatio: 16.0 / 9.0)
    await Task.yield()

    viewModel.prepareNewVideoOpening(
        to: 15,
        subtitleCues: [presentationCue(text: "new video cue", startMilliseconds: 15_000)]
    )
    viewModel.bindPendingPresentation(to: 77)

    #expect(viewModel.isOpeningNewVideo)
    #expect(viewModel.currentTime == 0)
    #expect(viewModel.displayedCurrentTime == 0)
    #expect(viewModel.duration == 0)
    #expect(viewModel.isPlaying)
    #expect(viewModel.activeSubtitleText == "previous video cue")

    // Play/pause toggle is ignored while the new video has not completed initial load.
    viewModel.togglePlayPause()
    #expect(viewModel.isPlaying)
    #expect(viewModel.feedback == nil)

    viewModel.player(
        player,
        didCommitPresentationAtMilliseconds: 15_000,
        generation: 77,
        playing: true,
        videoSize: CGSize(width: 1_920, height: 1_080)
    )
    await Task.yield()

    #expect(!viewModel.isOpeningNewVideo)
    #expect(viewModel.currentTime == 15)
    #expect(viewModel.displayedCurrentTime == 15)
    #expect(viewModel.activeSubtitleText == "new video cue")
    #expect(viewModel.isPlaying)
    #expect(store.controlState.mediaPhase == .ready)
    #expect(store.playbackStatus == .playing)
}

@Test
@MainActor
func playbackLoadingFeedbackAppearsAfter300msAndCountsDelayAfterTransientHUDCompletes() async {
    defer { AppLocalization.apply(.english) }
    AppLocalization.apply(.english)
    #expect(PlaybackChromeMetrics.feedbackSpinnerSize == 23)
    #expect(PlaybackChromeMetrics.loadingFeedbackDelayMilliseconds == 300)

    let (store, player, viewModel) = makeTestPlaybackHost()
    defer { _ = store }

    viewModel.prepareNewVideoOpening(to: 10)
    viewModel.bindPendingPresentation(to: 99)

    // Immediately after trigger (< 300ms), loading spinner is not visible.
    #expect(!viewModel.isLoadingFeedbackVisible)
    #expect(viewModel.effectiveFeedback == nil)

    // Without a transient HUD, waiting past 300ms shows the loading spinner.
    try? await Task.sleep(
        nanoseconds: (PlaybackChromeMetrics.loadingFeedbackDelayMilliseconds + 60) * 1_000_000
    )
    await Task.yield()
    #expect(viewModel.isLoadingFeedbackVisible)
    #expect(viewModel.effectiveFeedback == .loading)

    // Triggering a transient action HUD takes over the center slot and resets the loading timer
    // so that the 300ms threshold is counted AFTER the action HUD finishes playing.
    viewModel.showFeedback(
        PlaybackFeedback(icon: .caretRight, text: "Next Video"),
        durationMilliseconds: 120
    )
    #expect(!viewModel.isLoadingFeedbackVisible)
    #expect(viewModel.effectiveFeedback?.showsSpinner == false)
    #expect(viewModel.effectiveFeedback?.text == "Next Video")

    // Wait for the 120ms action HUD to finish playing (+40ms margin, still < 300ms after HUD end).
    try? await Task.sleep(nanoseconds: 160 * 1_000_000)
    await Task.yield()
    #expect(viewModel.feedback == nil)
    #expect(!viewModel.isLoadingFeedbackVisible)
    #expect(viewModel.effectiveFeedback == nil)

    // Once 300ms have elapsed after the action HUD finished and the frame is still pending,
    // the loading spinner appears.
    try? await Task.sleep(
        nanoseconds: (PlaybackChromeMetrics.loadingFeedbackDelayMilliseconds + 60) * 1_000_000
    )
    await Task.yield()
    #expect(viewModel.isLoadingFeedbackVisible)
    #expect(viewModel.effectiveFeedback == .loading)
    #expect(viewModel.effectiveFeedback?.showsSpinner == true)
    #expect(viewModel.effectiveFeedback?.text == "Loading")

    // Committing the target frame immediately dismisses the loading spinner.
    viewModel.player(
        player,
        didCommitPresentationAtMilliseconds: 10_000,
        generation: 99,
        playing: true,
        videoSize: CGSize(width: 1_920, height: 1_080)
    )
    #expect(!viewModel.isLoadingFeedbackVisible)
    #expect(viewModel.effectiveFeedback == nil)
}

@Test
@MainActor
func playbackPresentationRejectsSupersededGenerationAndCommitsOnlyLatestTarget() async {
    let (store, player, viewModel) = makeTestPlaybackHost()
    viewModel.duration = 60
    viewModel.setSubtitleCues(
        [presentationCue(text: "old", startMilliseconds: 1_000)],
        currentTimeMilliseconds: 1_000
    )
    store.setTestPlaybackReady(playing: true)
    let initialAspectRatio = 16.0 / 9.0

    viewModel.preparePresentationTransition(
        to: 6,
        subtitleCues: [presentationCue(text: "superseded", startMilliseconds: 6_000)]
    )
    viewModel.bindPendingPresentation(to: 50)
    #expect(viewModel.currentTime == 6)
    #expect(viewModel.displayedCurrentTime == 6)

    viewModel.preparePresentationTransition(
        to: 11,
        subtitleCues: [presentationCue(text: "latest", startMilliseconds: 11_000)]
    )
    viewModel.bindPendingPresentation(to: 51)
    #expect(viewModel.currentTime == 11)
    #expect(viewModel.displayedCurrentTime == 11)

    viewModel.player(
        player,
        didCommitPresentationAtMilliseconds: 6_000,
        generation: 50,
        playing: true,
        videoSize: CGSize(width: 1_440, height: 1_080)
    )
    #expect(viewModel.videoAspectRatio == initialAspectRatio)
    await Task.yield()

    #expect(viewModel.currentTime == 11)
    #expect(viewModel.displayedCurrentTime == 11)
    #expect(viewModel.activeSubtitleText == "old")
    #expect(viewModel.isPlaying)
    #expect(store.controlState.pendingGeneration == 51)

    viewModel.player(player, didUpdateTimePosition: 2.2)
    await Task.yield()
    #expect(viewModel.currentTime == 11)
    #expect(viewModel.activeSubtitleText == "old")

    // Flipping play/pause intent during in-video seek commits paused even if engine reports playing.
    viewModel.togglePlayPause()
    #expect(!viewModel.isPlaying)

    viewModel.player(
        player,
        didCommitPresentationAtMilliseconds: 11_000,
        generation: 51,
        playing: false,
        videoSize: CGSize(width: 3_840, height: 1_608)
    )
    #expect(viewModel.videoAspectRatio == 3_840.0 / 1_608.0)
    await Task.yield()

    #expect(viewModel.currentTime == 11)
    #expect(viewModel.displayedCurrentTime == 11)
    #expect(viewModel.activeSubtitleText == "latest")
    #expect(!viewModel.isPlaying)
    #expect(store.controlState.mediaPhase == .ready)
    #expect(store.playbackStatus == .paused)
}

@Test
@MainActor
func playbackPresentationAlignsPreTarget2msFrameCommitWithoutBlankingCueSubtitleWhilePreservingFarEarlierOrPostTargetFrames() async {
    let (store, player, viewModel) = makeTestPlaybackHost()
    defer { _ = store }
    viewModel.duration = 1_500

    let cues = [
        PlaybackSubtitleCue(
            startMilliseconds: 1_096_080,
            endMilliseconds: 1_097_480,
            text: "お返事は何と。"
        ),
        PlaybackSubtitleCue(
            startMilliseconds: 1_099_350,
            endMilliseconds: 1_102_970,
            text: "「今宵月下の庭園で待つ」と。"
        ),
        PlaybackSubtitleCue(
            startMilliseconds: 2_010,
            endMilliseconds: 3_500,
            text: "ieee-754 boundary cue"
        )
    ]

    // 1. Seek to 18:19.35 (1_099_350ms) where covering 23.976fps frame commits 2ms early at 1_099_348ms:
    //    settled progress aligns to 1_099.35 and on-screen subtitle immediately displays the target cue.
    viewModel.preparePresentationTransition(
        to: 1_099.35,
        subtitleCues: cues
    )
    viewModel.bindPendingPresentation(to: 61)
    viewModel.player(
        player,
        didCommitPresentationAtMilliseconds: 1_099_348,
        generation: 61,
        playing: true,
        videoSize: CGSize(width: 1_920, height: 1_080)
    )
    await Task.yield()

    #expect(viewModel.currentTime == 1_099.35)
    #expect(viewModel.displayedCurrentTime == 1_099.35)
    #expect(viewModel.activeSubtitleText == "「今宵月下の庭園で待つ」と。")

    // 2. IEEE-754 decimal roundtrip target (Double(2_010) / 1_000) committing 2ms early at 2_008ms:
    //    targetMilliseconds rounds cleanly to 2_010ms rather than truncating to 2_009ms.
    let ieeeTargetSeconds = Double(2_010) / 1_000
    viewModel.prepareNewVideoOpening(
        to: ieeeTargetSeconds,
        subtitleCues: cues
    )
    viewModel.bindPendingPresentation(to: 62)
    viewModel.player(
        player,
        didCommitPresentationAtMilliseconds: 2_008,
        generation: 62,
        playing: true,
        videoSize: CGSize(width: 1_920, height: 1_080)
    )
    await Task.yield()

    #expect(viewModel.currentTime == 2.01)
    #expect(viewModel.displayedCurrentTime == 2.01)
    #expect(viewModel.activeSubtitleText == "ieee-754 boundary cue")

    // 3. Frame earlier by more than 2ms (e.g. post-EOF seek) preserves actual frame timestamp.
    viewModel.preparePresentationTransition(to: 6.0, subtitleCues: cues)
    viewModel.bindPendingPresentation(to: 63)
    viewModel.player(
        player,
        didCommitPresentationAtMilliseconds: 5_950,
        generation: 63,
        playing: false,
        videoSize: CGSize(width: 1_920, height: 1_080)
    )
    await Task.yield()

    #expect(viewModel.currentTime == 5.95)
    #expect(viewModel.displayedCurrentTime == 5.95)

    // 4. Frame at or after target preserves actual frame timestamp.
    viewModel.preparePresentationTransition(to: 6.0, subtitleCues: cues)
    viewModel.bindPendingPresentation(to: 64)
    viewModel.player(
        player,
        didCommitPresentationAtMilliseconds: 6_016,
        generation: 64,
        playing: true,
        videoSize: CGSize(width: 1_920, height: 1_080)
    )
    await Task.yield()

    #expect(viewModel.currentTime == 6.016)
    #expect(viewModel.displayedCurrentTime == 6.016)
}

@Test
@MainActor
func playbackNaturalCompletionAtEndClearsPendingPresentationAndPreventsStuckLoadingFeedback() async {
    let (store, player, viewModel) = makeTestPlaybackHost()
    store.setTestPlaybackReady(playing: true)
    viewModel.duration = 120.0

    viewModel.preparePresentationTransition(to: 120.0)
    viewModel.bindPendingPresentation(to: 77)
    viewModel.showFeedback(
        PlaybackFeedback(icon: .caretRight, text: "Forward 5s", secondaryText: "02:00/02:00"),
        durationMilliseconds: 80
    )

    viewModel.playerDidFinishPlayback(player)
    await Task.yield()
    #expect(!viewModel.isPlaying)
    #expect(store.controlState.mediaPhase == .atEnd)
    #expect(viewModel.currentTime == 120.0)
    #expect(!viewModel.isLoadingFeedbackVisible)

    // After transient seek HUD finishes + 300ms loading delay, Loading must never appear.
    try? await Task.sleep(nanoseconds: 450 * 1_000_000)
    await Task.yield()
    #expect(viewModel.feedback == nil)
    #expect(!viewModel.isLoadingFeedbackVisible)
    #expect(viewModel.effectiveFeedback == nil)
}

@Test
@MainActor
func playbackHoldFreezeKeepsPausedFirstFrameSuspendsFeedbackAndHandlesEndEvents() async {
    let (store, player, viewModel) = makeTestPlaybackHost()

    // 1. Opening a new video with expectsPausedFirstFrame keeps isPlaying == false through commit.
    viewModel.prepareNewVideoOpening(to: 12, expectsPausedFirstFrame: true)
    viewModel.bindPendingPresentation(to: 101)
    #expect(!viewModel.isPlaying)
    viewModel.player(
        player,
        didCommitPresentationAtMilliseconds: 12_000,
        generation: 101,
        playing: false,
        videoSize: CGSize(width: 1_920, height: 1_080)
    )
    await Task.yield()
    #expect(!viewModel.isOpeningNewVideo)
    #expect(!viewModel.isPlaying)

    // 2. Suspending feedback auto-hide keeps feedback and seek round alive until resumed.
    viewModel.setFeedbackAutoHideSuspended(true)
    viewModel.showFeedback(
        PlaybackFeedback(icon: .caretRight, text: "Forward 5s", secondaryText: "00:17/02:00"),
        durationMilliseconds: 80,
        seekRound: PlaybackViewModel.SeekFeedbackRound(isForward: true, accumulatedSeconds: 5)
    )
    try? await Task.sleep(nanoseconds: 140 * 1_000_000)
    await Task.yield()
    #expect(viewModel.feedback?.text == "Forward 5s")
    #expect(viewModel.activeSeekFeedbackRound != nil)

    viewModel.setFeedbackAutoHideSuspended(false)
    try? await Task.sleep(nanoseconds: 140 * 1_000_000)
    await Task.yield()
    #expect(viewModel.feedback == nil)
    #expect(viewModel.activeSeekFeedbackRound == nil)

    // 3. Paused EOF does NOT persist natural completion, while playing EOF settles to .atEnd and pauses.
    viewModel.duration = 120.0
    store.setTestPlaybackReady(playing: false)
    let pausedFinishEffects = store.updateControlState {
        $0.finishNaturalPlayback(context: store.currentPlaybackControlContext())
    }
    #expect(!pausedFinishEffects.contains(.persistNaturalVideoCompletion(preservesPendingPresentation: false)))
    #expect(store.controlState.mediaPhase == .atEnd)

    store.setTestPlaybackReady(playing: true)
    let playingFinishEffects = store.updateControlState {
        $0.finishNaturalPlayback(context: store.currentPlaybackControlContext())
    }
    #expect(playingFinishEffects.contains(.persistNaturalVideoCompletion(preservesPendingPresentation: false)))
    #expect(!viewModel.isPlaying)
    #expect(store.controlState.mediaPhase == .atEnd)

    // 4. Scrubbing release at end settles paused without restarting when paused or when playing at end.
    store.setTestPlaybackReady(playing: false)
    viewModel.endTimelineScrubbing(to: 120.0)
    #expect(!viewModel.isPlaying)
    #expect(store.controlState.baseIntent == .paused)

    store.setTestPlaybackReady(playing: true)
    viewModel.endTimelineScrubbing(to: 120.0)
    #expect(!viewModel.isPlaying)
    #expect(store.controlState.baseIntent == .paused)
}

private func presentationCue(
    text: String,
    startMilliseconds: Int
) -> PlaybackSubtitleCue {
    PlaybackSubtitleCue(
        startMilliseconds: startMilliseconds,
        endMilliseconds: startMilliseconds + 1_000,
        text: text
    )
}
