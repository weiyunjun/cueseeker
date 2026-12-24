import AppKit
import Carbon.HIToolbox
import CueSeekerCore
import CueSeekerPlayback
import Foundation
import Testing
@testable import CueSeekerApp

@MainActor
@Test
func settingsStoreDefaultsToValidOnOffPlaylistCueState() {
    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        let store = SettingsStore(userDefaults: userDefaults)

        #expect(store.autoPauseAfterCueFinishesEnabled)
        #expect(!store.autoSwitchToNextCuesInPlaylistEnabled)
        #expect(store.autoSwitchCueSequenceGapMilliseconds == 1_000)
        #expect(store.seekForwardIntervalSeconds == 5)
        #expect(store.seekBackwardIntervalSeconds == 5)
        #expect(store.playbackSpeedInterval == 0.1)
        #expect(store.defaultCurrentCuePreference == .last)
        #expect(store.autoPlayNextVideoEnabled)
        #expect(store.playbackDecodeMode == .hardware)
        #expect(store.srtSubtitleStyle.size == 70)
        #expect(!store.showsPlayerRemainingTime)
    }
}

@MainActor
@Test
func settingsStorePersistsPlayerRemainingTimeModeAcrossLaunches() {
    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        let store = SettingsStore(userDefaults: userDefaults)
        #expect(!store.showsPlayerRemainingTime)

        store.showsPlayerRemainingTime = true
        let remainingReload = SettingsStore(userDefaults: userDefaults)
        #expect(remainingReload.showsPlayerRemainingTime)

        remainingReload.showsPlayerRemainingTime = false
        let totalReload = SettingsStore(userDefaults: userDefaults)
        #expect(!totalReload.showsPlayerRemainingTime)
    }
}

@Test
func playbackChromeRightTimeFormattingCoversTotalRemainingScrubAndNoDuration() {
    #expect(PlaybackChromeMetrics.timeButtonHeight == 22)
    #expect(PlaybackChromeMetrics.timeButtonHorizontalPadding == 6)
    #expect(PlaybackChromeMetrics.timeButtonTopOverflow == 2)

    // Total duration mode stays fixed regardless of playback or scrub position.
    #expect(PlaybackChromeMetrics.formattedRightTime(currentSeconds: 30, duration: 125.9, showsRemainingTime: false) == "02:05")
    #expect(PlaybackChromeMetrics.formattedRightTime(currentSeconds: 110, duration: 125.9, showsRemainingTime: false) == "02:05")
    #expect(PlaybackChromeMetrics.formattedRightTime(currentSeconds: 10, duration: 3661.4, showsRemainingTime: false) == "01:01:01")
    #expect(PlaybackChromeMetrics.formattedRightTime(currentSeconds: 0, duration: 0, showsRemainingTime: false) == "00:00")
    #expect(PlaybackChromeMetrics.formattedRightTime(currentSeconds: 0, duration: .nan, showsRemainingTime: false) == "00:00")

    // Remaining time mode tracks current/scrub time and prefixes "-".
    #expect(PlaybackChromeMetrics.formattedRightTime(currentSeconds: 30, duration: 125.9, showsRemainingTime: true) == "-01:35")
    #expect(PlaybackChromeMetrics.formattedRightTime(currentSeconds: 110, duration: 125.9, showsRemainingTime: true) == "-00:15")
    #expect(PlaybackChromeMetrics.formattedRightTime(currentSeconds: 130, duration: 125.9, showsRemainingTime: true) == "-00:00")
    #expect(PlaybackChromeMetrics.formattedRightTime(currentSeconds: 1, duration: 3661.4, showsRemainingTime: true) == "-01:01:00")
    #expect(PlaybackChromeMetrics.formattedRightTime(currentSeconds: 0, duration: 0, showsRemainingTime: true) == "-00:00")
    #expect(PlaybackChromeMetrics.formattedRightTime(currentSeconds: 0, duration: .infinity, showsRemainingTime: true) == "-00:00")

    #expect(PlaybackChromeMetrics.displayedSeconds(for: 12.9) == 12)
    #expect(PlaybackChromeMetrics.displayedSeconds(for: -4) == 0)
    #expect(PlaybackChromeMetrics.displayedSeconds(for: .nan) == 0)

    // Unified playback time format uses video total duration (>= 3600s -> HH:MM:SS).
    #expect(MediaDetailFormatter.formattedPlaybackTime(seconds: 1_425, videoDurationSeconds: 4_800) == "00:23:45")
    #expect(PlaybackChromeMetrics.formattedRightTime(currentSeconds: 1_425, duration: 4_800, showsRemainingTime: true) == "-00:56:15")
    #expect(PlaybackChromeMetrics.formattedRightTime(currentSeconds: 1_425, duration: 4_800, showsRemainingTime: false) == "01:20:00")
    #expect(MediaDetailFormatter.formattedPlaybackTime(seconds: 323, videoDurationSeconds: 1_440) == "05:23")
    #expect(MediaDetailFormatter.formattedPlaybackTime(seconds: 1_425, videoDurationSeconds: 360_000) == "000:23:45")
    #expect(MediaDetailFormatter.formattedPlaybackTime(seconds: 0, videoDurationSeconds: 0) == "00:00")
    #expect(MediaDetailFormatter.playbackTimeSlotPlaceholder(videoDurationSeconds: 1_440, includesNegativeSign: false) == "00:00")
    #expect(MediaDetailFormatter.playbackTimeSlotPlaceholder(videoDurationSeconds: 1_440, includesNegativeSign: true) == "-00:00")
    #expect(MediaDetailFormatter.playbackTimeSlotPlaceholder(videoDurationSeconds: 4_800, includesNegativeSign: false) == "00:00:00")
    #expect(MediaDetailFormatter.playbackTimeSlotPlaceholder(videoDurationSeconds: 4_800, includesNegativeSign: true) == "-00:00:00")
    #expect(MediaDetailFormatter.playbackTimeSlotPlaceholder(videoDurationSeconds: 360_000, includesNegativeSign: true) == "-000:00:00")
}

@MainActor
@Test
func settingsStorePersistsAutoPlayNextVideoAcrossLaunches() {
    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        let store = SettingsStore(userDefaults: userDefaults)
        #expect(store.autoPlayNextVideoEnabled)

        store.autoPlayNextVideoEnabled = false
        let disabledReload = SettingsStore(userDefaults: userDefaults)
        #expect(!disabledReload.autoPlayNextVideoEnabled)

        disabledReload.autoPlayNextVideoEnabled = true
        let enabledReload = SettingsStore(userDefaults: userDefaults)
        #expect(enabledReload.autoPlayNextVideoEnabled)
    }
}

@MainActor
@Test
func playbackRelativeSeekAccumulatesStepSecondsAndTransitionsToEdgeBoundaries() {
    // 1. Mid-video same-direction presses accumulate step seconds directly (5 -> 10 -> 15),
    //    ignoring natural playback drift between presses; reversing immediately resets to 5.
    let mid1 = PlaybackViewModel.resolveRelativeSeek(
        baseTime: 10.0,
        duration: 323.0,
        deltaSeconds: 5.0,
        activeRound: nil
    )
    guard case let .seek(mt1, ms1, md1, mRound1) = mid1 else {
        Issue.record("Expected mid-video seek step 1")
        return
    }
    #expect(mt1 == 15.0)
    #expect(ms1 == 15)
    #expect(md1 == 323)
    #expect(mRound1 == PlaybackViewModel.SeekFeedbackRound(isForward: true, accumulatedSeconds: 5))

    let mid2 = PlaybackViewModel.resolveRelativeSeek(
        baseTime: 15.8,
        duration: 323.0,
        deltaSeconds: 5.0,
        activeRound: mRound1
    )
    guard case let .seek(mt2, ms2, _, mRound2) = mid2 else {
        Issue.record("Expected mid-video seek step 2")
        return
    }
    #expect(mt2 == 20.8)
    #expect(ms2 == 20)
    #expect(mRound2 == PlaybackViewModel.SeekFeedbackRound(isForward: true, accumulatedSeconds: 10))

    let mid3 = PlaybackViewModel.resolveRelativeSeek(
        baseTime: 21.6,
        duration: 323.0,
        deltaSeconds: 5.0,
        activeRound: mRound2
    )
    guard case let .seek(mt3, ms3, _, mRound3) = mid3 else {
        Issue.record("Expected mid-video seek step 3")
        return
    }
    #expect(mt3 == 26.6)
    #expect(ms3 == 26)
    #expect(mRound3 == PlaybackViewModel.SeekFeedbackRound(isForward: true, accumulatedSeconds: 15))

    let midReverse = PlaybackViewModel.resolveRelativeSeek(
        baseTime: 26.6,
        duration: 323.0,
        deltaSeconds: -5.0,
        activeRound: mRound3
    )
    guard case let .seek(mr1, mrs1, _, mRevRound1) = midReverse else {
        Issue.record("Expected mid-video reverse seek")
        return
    }
    #expect(mr1 == 21.6)
    #expect(mrs1 == 21)
    #expect(mRevRound1 == PlaybackViewModel.SeekFeedbackRound(isForward: false, accumulatedSeconds: 5))

    let midReverse2 = PlaybackViewModel.resolveRelativeSeek(
        baseTime: 22.3,
        duration: 323.0,
        deltaSeconds: -5.0,
        activeRound: mRevRound1
    )
    guard case let .seek(mr2, mrs2, _, mRevRound2) = midReverse2 else {
        Issue.record("Expected second reverse seek")
        return
    }
    #expect(mr2 == 17.3)
    #expect(mrs2 == 17)
    #expect(mRevRound2 == PlaybackViewModel.SeekFeedbackRound(isForward: false, accumulatedSeconds: 10))

    // 2. Chaining into video end: interior step accumulates, hitting end seeks to duration
    //    with boundary HUD (non-nil targetTime), and pressing again at end skips seeking (nil targetTime).
    let step1 = PlaybackViewModel.resolveRelativeSeek(
        baseTime: 315.0,
        duration: 323.0,
        deltaSeconds: 5.0,
        activeRound: nil
    )
    guard case let .seek(t1, s1, d1, round1) = step1 else {
        Issue.record("Expected seek step 1")
        return
    }
    #expect(t1 == 320.0)
    #expect(s1 == 320)
    #expect(d1 == 323)
    #expect(round1 == PlaybackViewModel.SeekFeedbackRound(isForward: true, accumulatedSeconds: 5))

    let step2 = PlaybackViewModel.resolveRelativeSeek(
        baseTime: t1,
        duration: 323.0,
        deltaSeconds: 5.0,
        activeRound: round1
    )
    #expect(step2 == .boundary(targetTime: 323.0, isEnd: true, durationSeconds: 323))

    let step3 = PlaybackViewModel.resolveRelativeSeek(
        baseTime: 323.0,
        duration: 323.0,
        deltaSeconds: 5.0,
        activeRound: nil
    )
    #expect(step3 == .boundary(targetTime: nil, isEnd: true, durationSeconds: 323))

    // Exactly one step from end (including fractional IEEE-754 duration) also jumps to end with end boundary immediately.
    #expect(
        PlaybackViewModel.resolveRelativeSeek(
            baseTime: 318.0,
            duration: 323.0,
            deltaSeconds: 5.0,
            activeRound: nil
        ) == .boundary(targetTime: 323.0, isEnd: true, durationSeconds: 323)
    )
    #expect(
        PlaybackViewModel.resolveRelativeSeek(
            baseTime: 0.347,
            duration: 5.347,
            deltaSeconds: 5.0,
            activeRound: nil
        ) == .boundary(targetTime: 5.347, isEnd: true, durationSeconds: 5)
    )

    // Reversing from the end starts a fresh rewind round of 5s.
    let reverse = PlaybackViewModel.resolveRelativeSeek(
        baseTime: 323.0,
        duration: 323.0,
        deltaSeconds: -5.0,
        activeRound: nil
    )
    guard case let .seek(tRev, sRev, _, revRound) = reverse else {
        Issue.record("Expected reverse seek")
        return
    }
    #expect(tRev == 318.0)
    #expect(sRev == 318)
    #expect(revRound == PlaybackViewModel.SeekFeedbackRound(isForward: false, accumulatedSeconds: 5))

    // 3. Near start (within or exactly 1 step) seeks to 0 with start boundary immediately, then skips at 0.
    #expect(
        PlaybackViewModel.resolveRelativeSeek(
            baseTime: 3.4,
            duration: 323.0,
            deltaSeconds: -5.0,
            activeRound: nil
        ) == .boundary(targetTime: 0.0, isEnd: false, durationSeconds: 323)
    )
    #expect(
        PlaybackViewModel.resolveRelativeSeek(
            baseTime: 5.0,
            duration: 323.0,
            deltaSeconds: -5.0,
            activeRound: nil
        ) == .boundary(targetTime: 0.0, isEnd: false, durationSeconds: 323)
    )
    #expect(
        PlaybackViewModel.resolveRelativeSeek(
            baseTime: 0.0,
            duration: 323.0,
            deltaSeconds: -5.0,
            activeRound: nil
        ) == .boundary(targetTime: nil, isEnd: false, durationSeconds: 323)
    )

    // 4. Sub-second start (< 1s) and fractional end (< 1s remaining) still seek to endpoint with boundary HUD, then skip.
    #expect(
        PlaybackViewModel.resolveRelativeSeek(
            baseTime: 0.4,
            duration: 120.8,
            deltaSeconds: -5.0,
            activeRound: nil
        ) == .boundary(targetTime: 0.0, isEnd: false, durationSeconds: 120)
    )
    #expect(
        PlaybackViewModel.resolveRelativeSeek(
            baseTime: 0.0,
            duration: 120.8,
            deltaSeconds: -5.0,
            activeRound: nil
        ) == .boundary(targetTime: nil, isEnd: false, durationSeconds: 120)
    )
    #expect(
        PlaybackViewModel.resolveRelativeSeek(
            baseTime: 120.2,
            duration: 120.8,
            deltaSeconds: 5.0,
            activeRound: nil
        ) == .boundary(targetTime: 120.8, isEnd: true, durationSeconds: 120)
    )
    #expect(
        PlaybackViewModel.resolveRelativeSeek(
            baseTime: 120.8,
            duration: 120.8,
            deltaSeconds: 5.0,
            activeRound: nil
        ) == .boundary(targetTime: nil, isEnd: true, durationSeconds: 120)
    )

    // 5. Same-direction chain entering the final < 1s tail stays .seek while strictly interior,
    //    then transitions to .boundary with non-nil targetTime on the press that lands on the edge.
    let back1 = PlaybackViewModel.resolveRelativeSeek(baseTime: 5.4, duration: 120.8, deltaSeconds: -5.0, activeRound: nil)
    guard case let .seek(tb1, _, _, rb1) = back1 else {
        Issue.record("Expected back1")
        return
    }
    #expect(abs(tb1 - 0.4) < 0.0001)
    #expect(rb1 == PlaybackViewModel.SeekFeedbackRound(isForward: false, accumulatedSeconds: 5))
    #expect(
        PlaybackViewModel.resolveRelativeSeek(baseTime: tb1, duration: 120.8, deltaSeconds: -5.0, activeRound: rb1)
            == .boundary(targetTime: 0.0, isEnd: false, durationSeconds: 120)
    )

    let fwd1 = PlaybackViewModel.resolveRelativeSeek(baseTime: 115.2, duration: 120.8, deltaSeconds: 5.0, activeRound: nil)
    guard case let .seek(tf1, _, _, rf1) = fwd1 else {
        Issue.record("Expected fwd1")
        return
    }
    #expect(abs(tf1 - 120.2) < 0.0001)
    #expect(rf1 == PlaybackViewModel.SeekFeedbackRound(isForward: true, accumulatedSeconds: 5))
    #expect(
        PlaybackViewModel.resolveRelativeSeek(baseTime: tf1, duration: 120.8, deltaSeconds: 5.0, activeRound: rf1)
            == .boundary(targetTime: 120.8, isEnd: true, durationSeconds: 120)
    )
}

@MainActor
@Test
func playbackViewModelSeekRelativePerformsSeekOnEdgeLandingAndResetsAccumulation() {
    defer { AppLocalization.apply(.english) }
    AppLocalization.apply(.english)

    let (store, _, viewModel) = makeTestPlaybackHost(initialVolume: 0)
    let boundary = PlaybackAutoStopBoundary(startMilliseconds: 0, endMilliseconds: 120_000)
    viewModel.duration = 120.0

    @MainActor func setPlaybackTime(_ seconds: Double) {
        viewModel.preparePresentationTransition(to: seconds)
        viewModel.bindPendingPresentation(to: 1)
        viewModel.cancelPendingPresentation()
        store.setTestPlaybackReady(playing: true)
        _ = store.updateControlState { state in
            _ = state.activateCueAutoStopBoundary(boundary, autoPauseEnabled: true)
            return state.handleCueAutoStopBoundaryReached(
                endMilliseconds: boundary.endMilliseconds,
                context: PlaybackControlContext(isCueQueue: true, hasNextCue: false)
            )
        }
        #expect(store.cueAutoPauseState == .reached)
    }

    // 1. Rewinding from 2.4s lands at 0, performs seek, shows start boundary HUD, and clears round.
    setPlaybackTime(2.4)
    viewModel.seekRelative(by: -5.0)
    #expect(store.cueAutoPauseState == .inactive)
    #expect(viewModel.currentTime == 0.0)
    #expect(viewModel.feedback?.text == "Already at Start of Video")
    #expect(viewModel.feedback?.secondaryText == "00:00/02:00")
    #expect(viewModel.activeSeekFeedbackRound == nil)

    // Already at 0 -> skips performSeek while keeping start boundary HUD.
    setPlaybackTime(0.0)
    viewModel.seekRelative(by: -5.0)
    #expect(store.cueAutoPauseState == .reached)
    #expect(viewModel.currentTime == 0.0)
    #expect(viewModel.feedback?.text == "Already at Start of Video")
    #expect(viewModel.activeSeekFeedbackRound == nil)

    // 2. Chaining forward into end: 112 -> 117 shows Forward 5 s, 117 -> 120 seeks to 120 with end boundary HUD and clears round.
    setPlaybackTime(112.0)
    viewModel.seekRelative(by: 5.0)
    #expect(store.cueAutoPauseState == .inactive)
    #expect(viewModel.currentTime == 117.0)
    #expect(viewModel.feedback?.text == "Forward 5 s")
    #expect(viewModel.feedback?.secondaryText == "01:57/02:00")
    #expect(viewModel.activeSeekFeedbackRound == PlaybackViewModel.SeekFeedbackRound(isForward: true, accumulatedSeconds: 5))

    viewModel.seekRelative(by: 5.0)
    #expect(store.cueAutoPauseState == .inactive)
    #expect(viewModel.currentTime == 120.0)
    #expect(viewModel.feedback?.text == "Already at End of Video")
    #expect(viewModel.feedback?.secondaryText == "02:00/02:00")
    #expect(viewModel.activeSeekFeedbackRound == nil)

    // Already at end -> skips performSeek while keeping end boundary HUD.
    setPlaybackTime(120.0)
    viewModel.seekRelative(by: 5.0)
    #expect(store.cueAutoPauseState == .reached)
    #expect(viewModel.currentTime == 120.0)
    #expect(viewModel.feedback?.text == "Already at End of Video")
    #expect(viewModel.activeSeekFeedbackRound == nil)

    // 3. Hour-long video formats boundary secondary text with HH:MM:SS.
    viewModel.duration = 4_800.0
    setPlaybackTime(2.0)
    viewModel.seekRelative(by: -5.0)
    #expect(store.cueAutoPauseState == .inactive)
    #expect(viewModel.currentTime == 0.0)
    #expect(viewModel.feedback?.text == "Already at Start of Video")
    #expect(viewModel.feedback?.secondaryText == "00:00:00/01:20:00")
}

@MainActor
@Test
func playbackHoldFreezeComboKeyStateMatchesRemainingHeldShortcutsAndMonotonicGate() {
    let keyOne = UInt16(kVK_ANSI_1)
    let keyLeft = UInt16(kVK_LeftArrow)
    let keyRight = UInt16(kVK_RightArrow)
    let keyA = UInt16(kVK_ANSI_A)
    let keyD = UInt16(kVK_ANSI_D)

    // Cmd+1 = seekForward, 1 = seekBackward:
    let comboWithBareFallback = PlaybackShortcutKeymap(overrides: [
        .seekForward: PlaybackShortcutKey(keyCode: keyOne, command: true),
        .seekBackward: PlaybackShortcutKey(keyCode: keyOne),
    ])
    var state = ShortcutModifierActivationState()
    state.noteKeyDown(keyCode: keyOne, modifierFlags: [.command], isRepeat: false)
    #expect(state.hasActivePlaybackHoldFreezeKey(
        modifierFlags: [.command], shortcuts: comboWithBareFallback
    ))
    // Releasing Cmd while holding 1 seamlessly continues freeze via bare 1 (seekBackward).
    state.noteFlagsChanged(modifierFlags: [])
    #expect(state.hasActivePlaybackHoldFreezeKey(
        modifierFlags: [], shortcuts: comboWithBareFallback
    ))
    // Re-pressing Cmd while still holding 1 does NOT re-activate Cmd+1 freeze.
    state.noteFlagsChanged(modifierFlags: [.command])
    #expect(!state.hasActivePlaybackHoldFreezeKey(
        modifierFlags: [.command], shortcuts: comboWithBareFallback
    ))
    // Releasing 1 ends hold immediately.
    state.noteKeyUp(keyCode: keyOne)
    #expect(!state.hasActivePlaybackHoldFreezeKey(
        modifierFlags: [.command], shortcuts: comboWithBareFallback
    ))

    // Pressing 1 first and adding Cmd later never activates Cmd+1 hold freeze.
    let comboWithoutBareFallback = PlaybackShortcutKeymap(overrides: [
        .seekForward: PlaybackShortcutKey(keyCode: keyOne, command: true),
    ])
    state.reset()
    state.noteKeyDown(keyCode: keyOne, modifierFlags: [], isRepeat: false)
    state.noteFlagsChanged(modifierFlags: [.command])
    #expect(!state.hasActivePlaybackHoldFreezeKey(
        modifierFlags: [.command], shortcuts: comboWithoutBareFallback
    ))

    // Cmd+1 = seekForward, bare 1 unbound -> releasing Cmd ends hold immediately; re-pressing Cmd stays off.
    state.reset()
    state.noteKeyDown(keyCode: keyOne, modifierFlags: [.command], isRepeat: false)
    #expect(state.hasActivePlaybackHoldFreezeKey(
        modifierFlags: [.command], shortcuts: comboWithoutBareFallback
    ))
    state.noteFlagsChanged(modifierFlags: [])
    #expect(!state.hasActivePlaybackHoldFreezeKey(
        modifierFlags: [], shortcuts: comboWithoutBareFallback
    ))
    state.noteFlagsChanged(modifierFlags: [.command])
    #expect(!state.hasActivePlaybackHoldFreezeKey(
        modifierFlags: [.command], shortcuts: comboWithoutBareFallback
    ))

    // Non-freeze action (`playPause`) bound to 1 does NOT keep hold freeze alive.
    let comboWithNonFreezeBare = PlaybackShortcutKeymap(overrides: [
        .seekForward: PlaybackShortcutKey(keyCode: keyOne, command: true),
        .playPause: PlaybackShortcutKey(keyCode: keyOne),
    ])
    state.reset()
    state.noteKeyDown(keyCode: keyOne, modifierFlags: [.command], isRepeat: false)
    state.noteFlagsChanged(modifierFlags: [])
    #expect(!state.hasActivePlaybackHoldFreezeKey(
        modifierFlags: [], shortcuts: comboWithNonFreezeBare
    ))

    // Default arrows and A/D keep hold freeze alive and ignore capsLock/numericPad/function flags.
    state.reset()
    state.noteKeyDown(keyCode: keyLeft, modifierFlags: [.numericPad, .function], isRepeat: false)
    state.noteKeyDown(keyCode: keyRight, modifierFlags: [.numericPad, .function], isRepeat: false)
    #expect(state.hasActivePlaybackHoldFreezeKey(
        modifierFlags: [.numericPad, .function], shortcuts: .defaults
    ))
    state.reset()
    state.noteKeyDown(keyCode: keyRight, modifierFlags: [.capsLock], isRepeat: false)
    #expect(state.hasActivePlaybackHoldFreezeKey(
        modifierFlags: [.capsLock], shortcuts: .defaults
    ))
    state.reset()
    state.noteKeyDown(keyCode: keyA, modifierFlags: [], isRepeat: false)
    #expect(state.hasActivePlaybackHoldFreezeKey(modifierFlags: [], shortcuts: .defaults))
    state.reset()
    state.noteKeyDown(keyCode: keyD, modifierFlags: [], isRepeat: false)
    #expect(state.hasActivePlaybackHoldFreezeKey(modifierFlags: [], shortcuts: .defaults))
    state.reset()
    #expect(!state.hasActivePlaybackHoldFreezeKey(modifierFlags: [], shortcuts: .defaults))
}

@MainActor
@Test
func playbackHoldFreezeSettlementAcrossCommandPanelOverlayTaskPanelAndToggle() throws {
    let tempRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerHoldFreezeSettlementTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempRoot) }

    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        let app = AppCoordinator(
            userDefaults: userDefaults,
            databaseURL: tempRoot.appendingPathComponent("index.sqlite")
        )
        app.playback.ensurePlayerInitialized()
        guard let viewModel = app.playback.playbackViewModel else {
            Issue.record("Expected initialized PlaybackViewModel")
            return
        }

        let video1 = LibraryVideo(
            videoFileID: 1,
            subtitleFileID: 101,
            videoPath: "/Media/Show/EP01.mkv",
            videoName: "EP01.mkv",
            duration: 120.0,
            subtitlePath: "/Media/Show/EP01.srt",
            subtitleFormat: .srt
        )
        let video2 = LibraryVideo(
            videoFileID: 2,
            subtitleFileID: 102,
            videoPath: "/Media/Show/EP02.mkv",
            videoName: "EP02.mkv",
            duration: 120.0,
            subtitlePath: "/Media/Show/EP02.srt",
            subtitleFormat: .srt
        )
        app.library.libraryPlaybackNavigationVideos = [video1, video2]
        app.library.selectedLibraryVideo = video1
        app.activePlaybackSource = .library(videoPath: video1.videoPath)
        app.playback.playbackSubtitle = VideoSubtitle(
            subtitleFileID: 101,
            subtitlePath: video1.subtitlePath,
            format: .srt
        )
        app.playback.isPlaybackSurfaceExpanded = true
        viewModel.duration = 120.0
        @MainActor func setPlaybackTime(_ seconds: Double) {
            viewModel.preparePresentationTransition(to: seconds)
            viewModel.bindPendingPresentation(to: 1)
            viewModel.cancelPendingPresentation()
        }

        let initializedPlayer = app.playback.player

        // 1. Mid-video hold-freeze -> Command Panel preserves resume intent and resumes on dismiss.
        setPlaybackTime(30.0)
        app.playback.setTestPlaybackReady(playing: true)
        app.beginOrContinuePlaybackHoldFreeze(controllerInput: nil)
        #expect(app.playback.isHoldFreezeActive)
        #expect(!viewModel.isPlaying)
        #expect(viewModel.isFeedbackAutoHideSuspended)

        #expect(app.presentPlaybackCommandPanel())
        #expect(!app.playback.isHoldFreezeActive)
        #expect(!viewModel.isFeedbackAutoHideSuspended)
        #expect(!viewModel.isPlaying)
        #expect(app.playback.resumesPlaybackOnDismiss == true)

        app.playback.player = nil
        #expect(app.playback.dismissPlaybackCommandPanelFromUser())
        #expect(app.playback.playbackStatus == .playing)

        // 2. Last-video end hold-freeze -> Command Panel does NOT restart from 00:00 on dismiss.
        app.playback.player = initializedPlayer
        app.library.selectedLibraryVideo = video2
        app.activePlaybackSource = .library(videoPath: video2.videoPath)
        app.settings.autoPlayNextVideoEnabled = true
        setPlaybackTime(120.0)
        app.playback.setTestPlaybackReady(playing: true)
        app.beginOrContinuePlaybackHoldFreeze(controllerInput: nil)

        #expect(app.presentPlaybackCommandPanel())
        #expect(!app.playback.isHoldFreezeActive)
        #expect(app.playback.resumesPlaybackOnDismiss == false)

        app.playback.player = nil
        #expect(app.playback.dismissPlaybackCommandPanelFromUser())
        #expect(app.playback.playbackStatus == .paused)
        #expect(viewModel.currentTime == 120.0)

        // 3. Non-last-video end hold-freeze with Auto Play Next Video -> stays paused while open, switches on dismiss.
        app.playback.player = initializedPlayer
        app.library.selectedLibraryVideo = video1
        app.activePlaybackSource = .library(videoPath: video1.videoPath)
        setPlaybackTime(120.0)
        app.playback.setTestPlaybackReady(playing: true)
        app.beginOrContinuePlaybackHoldFreeze(controllerInput: nil)

        #expect(app.presentPlaybackCommandPanel())
        #expect(app.playback.resumesPlaybackOnDismiss == true)
        #expect(app.library.selectedLibraryVideo?.videoPath == video1.videoPath)

        #expect(app.playback.dismissPlaybackCommandPanelFromUser())
        #expect(app.library.selectedLibraryVideo?.videoPath == video2.videoPath)
        app.playback.cancelPendingPlaybackOpenTask()
        viewModel.cancelPendingPresentation()
        app.currentPlaybackItemLeftLibrary = false

        // 4. Mid-video hold-freeze (playing, and paused + switched) -> Playback Overlay preserves resume on dismiss.
        app.playback.player = initializedPlayer
        app.library.selectedLibraryVideo = video1
        app.activePlaybackSource = .library(videoPath: video1.videoPath)
        viewModel.duration = 120.0
        setPlaybackTime(40.0)
        app.playback.setTestPlaybackReady(playing: true)
        app.beginOrContinuePlaybackHoldFreeze(controllerInput: nil)

        #expect(app.openPlaybackSubtitleFocusFromUser())
        #expect(!app.playback.isHoldFreezeActive)
        #expect(!viewModel.isFeedbackAutoHideSuspended)
        #expect(app.playback.subtitleFocusSession?.openSnapshot.wasPlaying == true)

        app.playback.player = nil
        #expect(app.playback.dismissPlaybackSubtitleFocusFromUser())
        #expect(app.playback.playbackStatus == .playing)

        // Paused before A/D switch -> switched item still records wasPlaying == true for Playback Overlay.
        app.playback.player = initializedPlayer
        app.playback.setTestPlaybackReady(playing: false)
        app.beginOrContinuePlaybackHoldFreeze(controllerInput: nil)
        app.playback.updateControlState { $0.markHoldFreezeSwitchedItem() }
        #expect(app.openPlaybackSubtitleFocusFromUser())
        #expect(app.playback.subtitleFocusSession?.openSnapshot.wasPlaying == true)
        app.playback.player = nil
        #expect(app.playback.dismissPlaybackSubtitleFocusFromUser())
        #expect(app.playback.playbackStatus == .playing)

        // 5. Task Panel (non-pausing) -> settles hold-freeze immediately upon opening.
        setPlaybackTime(45.0)
        app.playback.setTestPlaybackReady(playing: true)
        app.beginOrContinuePlaybackHoldFreeze(controllerInput: nil)
        #expect(!viewModel.isPlaying)
        #expect(app.playback.playbackStatus == .paused)

        #expect(app.openTasksFromShortcut())
        #expect(app.tasks.isPanelOpen)
        #expect(!app.playback.isHoldFreezeActive)
        #expect(!viewModel.isFeedbackAutoHideSuspended)
        #expect(viewModel.isPlaying)
        #expect(app.playback.playbackStatus == .playing)
        app.tasks.closePanel()

        // 6. Anti-regression: togglePlaybackFromUser() during hold-freeze toggles from frozen paused state to playing with Play HUD.
        setPlaybackTime(50.0)
        app.playback.setTestPlaybackReady(playing: true)
        app.beginOrContinuePlaybackHoldFreeze(controllerInput: nil)
        #expect(!viewModel.isPlaying)

        app.togglePlaybackFromUser()
        #expect(!app.playback.isHoldFreezeActive)
        #expect(!viewModel.isFeedbackAutoHideSuspended)
        #expect(app.playback.playbackStatus == .playing)
        #expect(viewModel.feedback?.icon == .play)
    }
}

@MainActor
@Test
func playbackNavigationFeedbackShowsNonStackingTwoLineProgressAndAutoSwitch() {
    defer { AppLocalization.apply(.english) }
    AppLocalization.apply(.english)

    let player = PlaybackPlayer()
    let viewModel = PlaybackViewModel(player: player)

    // Repeated video switches update progress without appending ×N multipliers.
    viewModel.showLibraryNavigationFeedback(direction: .next, hasResult: true, position: 2, totalCount: 5)
    #expect(viewModel.feedback?.icon == .caretRight)
    #expect(viewModel.feedback?.text == "Next Video")
    #expect(viewModel.feedback?.secondaryText == "2/5")

    viewModel.showLibraryNavigationFeedback(direction: .next, hasResult: true, position: 3, totalCount: 5)
    #expect(viewModel.feedback?.text == "Next Video")
    #expect(viewModel.feedback?.secondaryText == "3/5")

    viewModel.showLibraryNavigationFeedback(direction: .previous, hasResult: true, position: 2, totalCount: 5)
    #expect(viewModel.feedback?.icon == .caretLeft)
    #expect(viewModel.feedback?.text == "Previous Video")
    #expect(viewModel.feedback?.secondaryText == "2/5")

    // Boundary interception retains boundary ratio.
    viewModel.showLibraryNavigationFeedback(direction: .previous, hasResult: false, position: 1, totalCount: 5)
    #expect(viewModel.feedback?.text == "Already at First Video")
    #expect(viewModel.feedback?.secondaryText == "1/5")

    // Manual cue navigation never stacks ×N and stays distinct from Auto Switch.
    viewModel.showCueNavigationFeedback(direction: .next, hasResult: true, position: 2, totalCount: 5)
    #expect(viewModel.feedback?.icon == .caretRight)
    #expect(viewModel.feedback?.text == "Next Cue")
    #expect(viewModel.feedback?.secondaryText == "2/5")

    viewModel.showCueNavigationFeedback(direction: .next, hasResult: true, position: 3, totalCount: 5)
    #expect(viewModel.feedback?.text == "Next Cue")
    #expect(viewModel.feedback?.secondaryText == "3/5")

    viewModel.showCueNavigationFeedback(direction: .previous, hasResult: true, position: 2, totalCount: 5)
    #expect(viewModel.feedback?.icon == .caretLeft)
    #expect(viewModel.feedback?.text == "Previous Cue")
    #expect(viewModel.feedback?.secondaryText == "2/5")

    // Auto Switch shows dedicated "Auto Switch" copy without stacking, across all three languages.
    let autoSwitchCases: [(AppLanguage, String)] = [
        (.english, "Auto Switch"),
        (.simplifiedChinese, "自动切换"),
        (.traditionalChinese, "自動切換"),
    ]
    for (language, expectedText) in autoSwitchCases {
        AppLocalization.apply(language)
        viewModel.showCueNavigationFeedback(
            direction: .next,
            hasResult: true,
            position: 4,
            totalCount: 5,
            isAutoSwitch: true
        )
        #expect(viewModel.feedback?.icon == .caretRight)
        #expect(viewModel.feedback?.text == expectedText)
        #expect(viewModel.feedback?.secondaryText == "4/5")
    }

    // Manual next cue during Auto Switch still reports "Next Cue", while Auto Switch boundary stays silent.
    AppLocalization.apply(.english)
    viewModel.showCueNavigationFeedback(direction: .next, hasResult: true, position: 5, totalCount: 5)
    #expect(viewModel.feedback?.text == "Next Cue")
    #expect(viewModel.feedback?.secondaryText == "5/5")
    let previousFeedbackID = viewModel.feedback?.id
    viewModel.showCueNavigationFeedback(
        direction: .next,
        hasResult: false,
        position: 5,
        totalCount: 5,
        isAutoSwitch: true
    )
    #expect(viewModel.feedback?.id == previousFeedbackID)

    // Empty-list warning stays single-line.
    viewModel.showNoAvailableNavigationFeedback(text: L("playback.hud.no_available_videos"))
    #expect(viewModel.feedback?.text == "No Available Videos")
    #expect(viewModel.feedback?.secondaryText == nil)
}

@MainActor
@Test
func settingsStorePersistsOnlyTheThreeValidPlaylistCueStates() {
    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        let store = SettingsStore(userDefaults: userDefaults)

        store.autoSwitchToNextCuesInPlaylistEnabled = true
        store.setAutoSwitchCueSequenceGapMilliseconds(750)

        #expect(store.autoPauseAfterCueFinishesEnabled)
        #expect(store.autoSwitchToNextCuesInPlaylistEnabled)

        store.autoPauseAfterCueFinishesEnabled = false

        #expect(!store.autoPauseAfterCueFinishesEnabled)
        #expect(!store.autoSwitchToNextCuesInPlaylistEnabled)

        store.autoSwitchToNextCuesInPlaylistEnabled = true

        #expect(!store.autoSwitchToNextCuesInPlaylistEnabled)

        let reloadedStore = SettingsStore(userDefaults: userDefaults)

        #expect(!reloadedStore.autoPauseAfterCueFinishesEnabled)
        #expect(!reloadedStore.autoSwitchToNextCuesInPlaylistEnabled)
        #expect(reloadedStore.autoSwitchCueSequenceGapMilliseconds == 750)
    }
}

@MainActor
@Test
func settingsStoreMigratesAndNormalizesPersistedOffOnPlaylistCueState() {
    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        userDefaults.set(false, forKey: "onlyPlayCuesInPlaylistEnabled")
        userDefaults.set(true, forKey: "autoSwitchToNextCuesInPlaylistEnabled")

        let store = SettingsStore(userDefaults: userDefaults)

        #expect(!store.autoPauseAfterCueFinishesEnabled)
        #expect(!store.autoSwitchToNextCuesInPlaylistEnabled)
        #expect(!userDefaults.bool(
            forKey: "autoSwitchToNextCuesInPlaylistEnabled"
        ))
        #expect(userDefaults.object(forKey: "onlyPlayCuesInPlaylistEnabled") == nil)
        #expect(!userDefaults.bool(forKey: "autoPauseAfterCueFinishesEnabled"))
    }
}

@MainActor
@Test
func settingsStoreMigratesStoredAutoStopPreferenceOverLegacyOnlyPlayValue() {
    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        userDefaults.set(false, forKey: "onlyPlayCuesInPlaylistEnabled")
        userDefaults.set(true, forKey: "autoStopAfterCueFinishesEnabled")

        let store = SettingsStore(userDefaults: userDefaults)

        #expect(store.autoPauseAfterCueFinishesEnabled)
        #expect(userDefaults.object(forKey: "onlyPlayCuesInPlaylistEnabled") == nil)
        #expect(userDefaults.object(forKey: "autoStopAfterCueFinishesEnabled") == nil)
        #expect(userDefaults.bool(forKey: "autoPauseAfterCueFinishesEnabled"))
    }
}

@MainActor
@Test
func settingsStoreKeepsStoredAutoPausePreferenceOverLegacyAutoStopValue() {
    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        userDefaults.set(false, forKey: "autoStopAfterCueFinishesEnabled")
        userDefaults.set(true, forKey: "autoPauseAfterCueFinishesEnabled")

        let store = SettingsStore(userDefaults: userDefaults)

        #expect(store.autoPauseAfterCueFinishesEnabled)
        #expect(userDefaults.object(forKey: "autoStopAfterCueFinishesEnabled") == nil)
        #expect(userDefaults.bool(forKey: "autoPauseAfterCueFinishesEnabled"))
    }
}

@MainActor
@Test
func settingsStoreMigratesEnabledLegacyAutoPlayToBothPlaylistBehaviors() {
    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        userDefaults.set(true, forKey: "autoPlayCueSequenceEnabled")

        let store = SettingsStore(userDefaults: userDefaults)

        #expect(store.autoPauseAfterCueFinishesEnabled)
        #expect(store.autoSwitchToNextCuesInPlaylistEnabled)

        userDefaults.set(false, forKey: "autoPlayCueSequenceEnabled")
        let reloadedStore = SettingsStore(userDefaults: userDefaults)

        #expect(reloadedStore.autoPauseAfterCueFinishesEnabled)
        #expect(reloadedStore.autoSwitchToNextCuesInPlaylistEnabled)
    }
}

@MainActor
@Test
func settingsStoreClampsCueSequenceAutoSwitchGap() {
    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        let store = SettingsStore(userDefaults: userDefaults)

        store.setAutoSwitchCueSequenceGapMilliseconds(-1)
        #expect(store.autoSwitchCueSequenceGapMilliseconds == 0)

        store.setAutoSwitchCueSequenceGapMilliseconds(10_001)
        #expect(store.autoSwitchCueSequenceGapMilliseconds == 10_000)

        let reloadedStore = SettingsStore(userDefaults: userDefaults)

        #expect(reloadedStore.autoSwitchCueSequenceGapMilliseconds == 10_000)
    }
}

@MainActor
@Test
func settingsStoreStepsCueSequenceAutoSwitchGapByHundredMillisecondsAndClampsAtBoundaries() {
    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        let store = SettingsStore(userDefaults: userDefaults)
        #expect(store.autoSwitchCueSequenceGapMilliseconds == 1_000)
        #expect(store.canDecreaseAutoSwitchCueSequenceGap)
        #expect(store.canIncreaseAutoSwitchCueSequenceGap)

        store.decreaseAutoSwitchCueSequenceGapMilliseconds()
        #expect(store.autoSwitchCueSequenceGapMilliseconds == 900)

        store.increaseAutoSwitchCueSequenceGapMilliseconds()
        #expect(store.autoSwitchCueSequenceGapMilliseconds == 1_000)

        store.setAutoSwitchCueSequenceGapMilliseconds(0)
        #expect(SettingsStore(userDefaults: userDefaults).autoSwitchCueSequenceGapMilliseconds == 0)

        store.setAutoSwitchCueSequenceGapMilliseconds(100)
        #expect(store.canDecreaseAutoSwitchCueSequenceGap)
        store.decreaseAutoSwitchCueSequenceGapMilliseconds()
        #expect(store.autoSwitchCueSequenceGapMilliseconds == 0)
        #expect(!store.canDecreaseAutoSwitchCueSequenceGap)
        #expect(store.canIncreaseAutoSwitchCueSequenceGap)

        store.decreaseAutoSwitchCueSequenceGapMilliseconds()
        #expect(store.autoSwitchCueSequenceGapMilliseconds == 0)

        store.setAutoSwitchCueSequenceGapMilliseconds(9_900)
        #expect(store.canIncreaseAutoSwitchCueSequenceGap)
        store.increaseAutoSwitchCueSequenceGapMilliseconds()
        #expect(store.autoSwitchCueSequenceGapMilliseconds == 10_000)
        #expect(!store.canIncreaseAutoSwitchCueSequenceGap)
        #expect(store.canDecreaseAutoSwitchCueSequenceGap)

        store.increaseAutoSwitchCueSequenceGapMilliseconds()
        #expect(store.autoSwitchCueSequenceGapMilliseconds == 10_000)

        let reloadedStore = SettingsStore(userDefaults: userDefaults)
        #expect(reloadedStore.autoSwitchCueSequenceGapMilliseconds == 10_000)
    }
}

@MainActor
@Test
func settingsStoreKeepsTheSRTSubtitleStyleAcrossLaunches() {
    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        let store = SettingsStore(userDefaults: userDefaults)
        #expect(store.srtSubtitleStyle == SRTSubtitleStyle())
        #expect(store.srtSubtitleStyle.size == 70)

        store.srtSubtitleStyle.size = 42
        store.srtSubtitleStyle.borderType = .backgroundBox
        store.srtSubtitleStyle.horizontalAlignment = .left

        let reloadedStore = SettingsStore(userDefaults: userDefaults)

        #expect(reloadedStore.srtSubtitleStyle == store.srtSubtitleStyle)
        #expect(reloadedStore.srtSubtitleStyle.size == 42)

        reloadedStore.restoreDefaultSubtitleStyle()
        #expect(reloadedStore.srtSubtitleStyle == SRTSubtitleStyle())
        #expect(reloadedStore.srtSubtitleStyle.size == 70)
    }
}

@MainActor
@Test
func settingsStoreMapsLegacyAutoDecodeModeToHardwareAndPreservesSoftware() {
    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        let freshStore = SettingsStore(userDefaults: userDefaults)
        #expect(freshStore.playbackDecodeMode == .hardware)

        userDefaults.set("auto", forKey: "playbackDecodeMode")
        let migratedAutoStore = SettingsStore(userDefaults: userDefaults)
        #expect(migratedAutoStore.playbackDecodeMode == .hardware)

        migratedAutoStore.playbackDecodeMode = .software
        let softwareReload = SettingsStore(userDefaults: userDefaults)
        #expect(softwareReload.playbackDecodeMode == .software)
    }
}

@MainActor
@Test
func settingsStoreClampsAndPersistsSeekIntervalsAcrossLaunches() {
    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        let store = SettingsStore(userDefaults: userDefaults)
        #expect(store.seekForwardIntervalSeconds == 5)
        #expect(store.seekBackwardIntervalSeconds == 5)

        store.setSeekForwardIntervalSeconds(0)
        store.setSeekBackwardIntervalSeconds(99)
        #expect(store.seekForwardIntervalSeconds == 1)
        #expect(store.seekBackwardIntervalSeconds == 60)

        store.setSeekForwardIntervalSeconds(12)
        store.setSeekBackwardIntervalSeconds(3)

        let reloaded = SettingsStore(userDefaults: userDefaults)
        #expect(reloaded.seekForwardIntervalSeconds == 12)
        #expect(reloaded.seekBackwardIntervalSeconds == 3)

        userDefaults.set(-4, forKey: "seekForwardIntervalSeconds")
        userDefaults.set(120, forKey: "seekBackwardIntervalSeconds")
        let clampedReload = SettingsStore(userDefaults: userDefaults)
        #expect(clampedReload.seekForwardIntervalSeconds == 1)
        #expect(clampedReload.seekBackwardIntervalSeconds == 60)
    }
}

@MainActor
@Test
func settingsStorePersistsPlaybackSpeedIntervalWithoutStepSnappingAndClampsRange() {
    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        let store = SettingsStore(userDefaults: userDefaults)
        #expect(store.playbackSpeedInterval == 0.1)

        // Preserves manual non-0.05 multiples like 0.12 across relaunch
        store.setPlaybackSpeedInterval(0.12)
        #expect(store.playbackSpeedInterval == 0.12)
        let reloadedCustom = SettingsStore(userDefaults: userDefaults)
        #expect(reloadedCustom.playbackSpeedInterval == 0.12)

        // Clamps out-of-range values
        reloadedCustom.setPlaybackSpeedInterval(0.01)
        #expect(reloadedCustom.playbackSpeedInterval == 0.05)
        reloadedCustom.setPlaybackSpeedInterval(2.5)
        #expect(reloadedCustom.playbackSpeedInterval == 1.0)

        userDefaults.set(0.0, forKey: "playbackSpeedInterval")
        #expect(SettingsStore(userDefaults: userDefaults).playbackSpeedInterval == 0.05)
        userDefaults.set(3.2, forKey: "playbackSpeedInterval")
        #expect(SettingsStore(userDefaults: userDefaults).playbackSpeedInterval == 1.0)
    }
}

@MainActor
@Test
func settingsStoreHistoryShortcutsRespectGuardsFocusedTextInputAndBoundaries() {
    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        let store = SettingsStore(userDefaults: userDefaults)
        #expect(store.selectedSettingsCategory == .general)
        #expect(store.navigateSettingsCategory(to: .play))
        #expect(store.navigateSettingsCategory(to: .shortcuts))
        #expect(store.canGoBackInSettings)
        #expect(!store.canGoForwardInSettings)

        // Forward at history end returns false (system beep)
        #expect(!store.handleSettingsShortcutKey(
            keyCode: UInt16(kVK_ANSI_RightBracket),
            modifierFlags: .command,
            isRepeat: false,
            isEditableFocused: false
        ))
        #expect(store.selectedSettingsCategory == .shortcuts)

        // Back (⌘[) works even while an editable number field is focused
        #expect(store.handleSettingsShortcutKey(
            keyCode: UInt16(kVK_ANSI_LeftBracket),
            modifierFlags: .command,
            isRepeat: false,
            isEditableFocused: true
        ))
        #expect(store.selectedSettingsCategory == .play)

        // Blocked while color popover, confirmation dialog, shortcut recording, or size transition is active
        store.activeSubtitleColorPopover = .textColor
        #expect(!store.handleSettingsShortcutKey(
            keyCode: UInt16(kVK_ANSI_LeftBracket),
            modifierFlags: .command,
            isRepeat: false,
            isEditableFocused: false
        ))
        #expect(!store.navigateSettingsHistory(isForward: false))
        store.activeSubtitleColorPopover = nil

        store.shortcutRecorder.start(.navigateBack, anchor: MenuAnchorHandle()) { _ in }
        #expect(!store.navigateSettingsHistory(isForward: false))
        store.shortcutRecorder.stop()

        #expect(store.beginWindowSizeTransition(isFullscreen: false))
        #expect(!store.navigateSettingsHistory(isForward: false))
        store.endWindowSizeTransition()

        // Forward (⌘]) returns to shortcuts, then Back twice reaches start where Back returns false
        #expect(store.handleSettingsShortcutKey(
            keyCode: UInt16(kVK_ANSI_RightBracket),
            modifierFlags: .command,
            isRepeat: false,
            isEditableFocused: false
        ))
        #expect(store.selectedSettingsCategory == .shortcuts)
        #expect(store.navigateSettingsHistory(isForward: false))
        #expect(store.navigateSettingsHistory(isForward: false))
        #expect(store.selectedSettingsCategory == .general)
        #expect(!store.handleSettingsShortcutKey(
            keyCode: UInt16(kVK_ANSI_LeftBracket),
            modifierFlags: .command,
            isRepeat: false,
            isEditableFocused: false
        ))

        // Rebound bare key is yielded to focused text inputs
        store.playbackShortcuts.set(
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_B)),
            for: .navigateForward
        )
        #expect(!store.handleSettingsShortcutKey(
            keyCode: UInt16(kVK_ANSI_B),
            modifierFlags: [],
            isRepeat: false,
            isEditableFocused: true
        ))
        #expect(store.handleSettingsShortcutKey(
            keyCode: UInt16(kVK_ANSI_B),
            modifierFlags: [],
            isRepeat: false,
            isEditableFocused: false
        ))
        #expect(store.selectedSettingsCategory == .play)
    }
}

@MainActor
@Test
func settingsStorePersistsDefaultCurrentCuePreferenceAndMenuAvoidsTruncation() {
    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        let store = SettingsStore(userDefaults: userDefaults)
        #expect(store.defaultCurrentCuePreference == .last)

        store.defaultCurrentCuePreference = .first
        let firstReload = SettingsStore(userDefaults: userDefaults)
        #expect(firstReload.defaultCurrentCuePreference == .first)

        firstReload.defaultCurrentCuePreference = .last
        let lastReload = SettingsStore(userDefaults: userDefaults)
        #expect(lastReload.defaultCurrentCuePreference == .last)

        userDefaults.set("unexpected", forKey: "defaultCurrentCuePreference")
        let fallbackReload = SettingsStore(userDefaults: userDefaults)
        #expect(fallbackReload.defaultCurrentCuePreference == .last)
    }

    let shortTitlesPanelSize = SettingsDefaultCurrentCueMenu.panelSize(
        titles: ["First", "Last"]
    )
    #expect(shortTitlesPanelSize.width == WorkbenchControlMetrics.redesignSettingsPopupWidth)
    #expect(
        shortTitlesPanelSize.height
            == CGFloat(SubtitleFocusDefaultCuePreference.allCases.count)
                * WorkbenchControlMetrics.redesignMenuItemHeight
                + MenuMetrics.padding * 2
    )

    for localizedTitles in [
        ["First Matching Cue", "Last Matching Cue"],
        ["符合要求的第一句", "符合要求的最后一句"],
        ["符合要求的第一句", "符合要求的最後一句"],
    ] {
        let panelSize = SettingsDefaultCurrentCueMenu.panelSize(titles: localizedTitles)
        #expect(panelSize.width >= WorkbenchControlMetrics.redesignSettingsPopupWidth)
        let stackWidth = SettingsDefaultCurrentCueMenu.itemStackWidth(for: localizedTitles)
        #expect(panelSize.width == stackWidth + MenuMetrics.padding * 2)
    }
}

@MainActor
@Test
func settingsLanguageMenuMatchesPopupWidthAndHeight() {
    #expect(
        SettingsLanguageMenu.panelSize.width
            == WorkbenchControlMetrics.redesignSettingsPopupWidth
    )
    #expect(
        SettingsLanguageMenu.panelSize.height
            == CGFloat(AppLanguage.allCases.count) * WorkbenchControlMetrics.redesignMenuItemHeight
                + MenuMetrics.padding * 2
    )
}

@MainActor
private func withTemporaryPlaybackSettingsUserDefaults(_ body: (UserDefaults) -> Void) {
    _ = NSApplication.shared
    let suiteName = "CueSeekerPlaybackSettingsTests-\(UUID().uuidString)"
    let userDefaults = UserDefaults.temporary(suiteName: suiteName)!
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
    }

    body(userDefaults)
}
