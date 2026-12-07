import AppKit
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
        #expect(store.autoSwitchCueSequenceGapMilliseconds == 500)
        #expect(store.seekForwardIntervalSeconds == 5)
        #expect(store.seekBackwardIntervalSeconds == 5)
        #expect(store.defaultCurrentCuePreference == .last)
        #expect(store.autoPlayNextVideoEnabled)
        #expect(store.playbackDecodeMode == .hardware)
        #expect(store.srtSubtitleStyle.size == 70)
        #expect(!store.isCueQueueControlBarPinned)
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
func playbackRelativeSeekCapsDeltaAtEdgesAndInterceptsBoundaries() {
    let step1 = PlaybackViewModel.resolveRelativeSeek(
        baseTime: 315.0,
        duration: 323.0,
        deltaSeconds: 5.0,
        activeRound: nil
    )
    guard case let .seek(t1, s1, d1, f1, delta1, round1) = step1 else {
        Issue.record("Expected seek step 1")
        return
    }
    #expect(t1 == 320.0)
    #expect(s1 == 320)
    #expect(d1 == 323)
    #expect(f1)
    #expect(delta1 == 5)

    let step2 = PlaybackViewModel.resolveRelativeSeek(
        baseTime: t1,
        duration: 323.0,
        deltaSeconds: 5.0,
        activeRound: round1
    )
    guard case let .seek(t2, s2, d2, f2, delta2, round2) = step2 else {
        Issue.record("Expected seek step 2")
        return
    }
    #expect(t2 == 323.0)
    #expect(s2 == 323)
    #expect(d2 == 323)
    #expect(f2)
    #expect(delta2 == 8)

    let step3 = PlaybackViewModel.resolveRelativeSeek(
        baseTime: t2,
        duration: 323.0,
        deltaSeconds: 5.0,
        activeRound: round2
    )
    #expect(step3 == .boundary(isEnd: true, boundarySeconds: 323, durationSeconds: 323))

    // Reversing direction from the end starts a fresh rewind round from 323.
    let reverse = PlaybackViewModel.resolveRelativeSeek(
        baseTime: 323.0,
        duration: 323.0,
        deltaSeconds: -5.0,
        activeRound: round2
    )
    guard case let .seek(tRev, sRev, _, fRev, deltaRev, _) = reverse else {
        Issue.record("Expected reverse seek")
        return
    }
    #expect(tRev == 318.0)
    #expect(sRev == 318)
    #expect(!fRev)
    #expect(deltaRev == 5)

    // Near start clamps to 0 with actual delta 3, then intercepts at 0.
    let nearStart = PlaybackViewModel.resolveRelativeSeek(
        baseTime: 3.4,
        duration: 323.0,
        deltaSeconds: -5.0,
        activeRound: nil
    )
    guard case let .seek(tStart, sStart, _, fStart, deltaStart, roundStart) = nearStart else {
        Issue.record("Expected seek to start")
        return
    }
    #expect(tStart == 0.0)
    #expect(sStart == 0)
    #expect(!fStart)
    #expect(deltaStart == 3)

    let atStart = PlaybackViewModel.resolveRelativeSeek(
        baseTime: tStart,
        duration: 323.0,
        deltaSeconds: -5.0,
        activeRound: roundStart
    )
    #expect(atStart == .boundary(isEnd: false, boundarySeconds: 0, durationSeconds: 323))

    // Sub-second start (< 1s): still seeks to 0 with minimum delta 1, then intercepts at 0.
    let subSecondStart = PlaybackViewModel.resolveRelativeSeek(
        baseTime: 0.4,
        duration: 120.8,
        deltaSeconds: -5.0,
        activeRound: nil
    )
    guard case let .seek(tSubStart, sSubStart, _, fSubStart, deltaSubStart, roundSubStart) = subSecondStart else {
        Issue.record("Expected sub-second start seek to 0")
        return
    }
    #expect(tSubStart == 0.0)
    #expect(sSubStart == 0)
    #expect(!fSubStart)
    #expect(deltaSubStart == 1)
    #expect(
        PlaybackViewModel.resolveRelativeSeek(
            baseTime: tSubStart,
            duration: 120.8,
            deltaSeconds: -5.0,
            activeRound: roundSubStart
        ) == .boundary(isEnd: false, boundarySeconds: 0, durationSeconds: 120)
    )

    // Sub-second fractional end (120.2 / 120.8): still seeks to 120.8 with minimum delta 1, then intercepts.
    let subSecondEnd = PlaybackViewModel.resolveRelativeSeek(
        baseTime: 120.2,
        duration: 120.8,
        deltaSeconds: 5.0,
        activeRound: nil
    )
    guard case let .seek(tSubEnd, sSubEnd, _, fSubEnd, deltaSubEnd, roundSubEnd) = subSecondEnd else {
        Issue.record("Expected sub-second end seek to 120.8")
        return
    }
    #expect(tSubEnd == 120.8)
    #expect(sSubEnd == 120)
    #expect(fSubEnd)
    #expect(deltaSubEnd == 1)
    #expect(
        PlaybackViewModel.resolveRelativeSeek(
            baseTime: tSubEnd,
            duration: 120.8,
            deltaSeconds: 5.0,
            activeRound: roundSubEnd
        ) == .boundary(isEnd: true, boundarySeconds: 120, durationSeconds: 120)
    )

    // Same-direction chain entering the final < 1s tail keeps activeRound cumulative delta instead of resetting to 1.
    let back1 = PlaybackViewModel.resolveRelativeSeek(baseTime: 5.4, duration: 120.8, deltaSeconds: -5.0, activeRound: nil)
    guard case let .seek(tb1, _, _, _, db1, rb1) = back1 else {
        Issue.record("Expected back1")
        return
    }
    #expect(db1 == 5)
    let back2 = PlaybackViewModel.resolveRelativeSeek(baseTime: tb1, duration: 120.8, deltaSeconds: -5.0, activeRound: rb1)
    guard case let .seek(tb2, _, _, _, db2, _) = back2 else {
        Issue.record("Expected back2")
        return
    }
    #expect(tb2 == 0.0)
    #expect(db2 == 5)

    let fwd1 = PlaybackViewModel.resolveRelativeSeek(baseTime: 115.2, duration: 120.8, deltaSeconds: 5.0, activeRound: nil)
    guard case let .seek(tf1, _, _, _, df1, rf1) = fwd1 else {
        Issue.record("Expected fwd1")
        return
    }
    #expect(df1 == 5)
    let fwd2 = PlaybackViewModel.resolveRelativeSeek(baseTime: tf1, duration: 120.8, deltaSeconds: 5.0, activeRound: rf1)
    guard case let .seek(tf2, _, _, _, df2, _) = fwd2 else {
        Issue.record("Expected fwd2")
        return
    }
    #expect(tf2 == 120.8)
    #expect(df2 == 5)
}

@MainActor
@Test
func playbackHoldFreezeComboKeyStateMatchesRemainingHeldShortcuts() {
    let keyOne: UInt16 = 18
    let keyLeft: UInt16 = 123
    let keyRight: UInt16 = 124
    let keyA: UInt16 = 0
    let keyD: UInt16 = 2

    // Cmd+1 = seekForward, 1 = seekBackward:
    let comboWithBareFallback = PlaybackShortcutKeymap(overrides: [
        .seekForward: PlaybackShortcutKey(keyCode: keyOne, command: true),
        .seekBackward: PlaybackShortcutKey(keyCode: keyOne),
    ])
    #expect(AppCoordinator.hasActivePlaybackHoldFreezeKey(
        pressedKeyCodes: [keyOne], modifierFlags: [.command], shortcuts: comboWithBareFallback
    ))
    // Releasing `1` while holding `Cmd` ends hold immediately.
    #expect(!AppCoordinator.hasActivePlaybackHoldFreezeKey(
        pressedKeyCodes: [], modifierFlags: [.command], shortcuts: comboWithBareFallback
    ))
    // Releasing `Cmd` while holding `1` seamlessly continues freeze via `1` (seekBackward).
    #expect(AppCoordinator.hasActivePlaybackHoldFreezeKey(
        pressedKeyCodes: [keyOne], modifierFlags: [], shortcuts: comboWithBareFallback
    ))

    // Cmd+1 = seekForward, bare `1` unbound -> releasing `Cmd` ends hold immediately.
    let comboWithoutBareFallback = PlaybackShortcutKeymap(overrides: [
        .seekForward: PlaybackShortcutKey(keyCode: keyOne, command: true),
    ])
    #expect(AppCoordinator.hasActivePlaybackHoldFreezeKey(
        pressedKeyCodes: [keyOne], modifierFlags: [.command], shortcuts: comboWithoutBareFallback
    ))
    #expect(!AppCoordinator.hasActivePlaybackHoldFreezeKey(
        pressedKeyCodes: [keyOne], modifierFlags: [], shortcuts: comboWithoutBareFallback
    ))

    // Non-freeze action (`playPause`) bound to `1` does NOT keep hold freeze alive.
    let comboWithNonFreezeBare = PlaybackShortcutKeymap(overrides: [
        .seekForward: PlaybackShortcutKey(keyCode: keyOne, command: true),
        .playPause: PlaybackShortcutKey(keyCode: keyOne),
    ])
    #expect(!AppCoordinator.hasActivePlaybackHoldFreezeKey(
        pressedKeyCodes: [keyOne], modifierFlags: [], shortcuts: comboWithNonFreezeBare
    ))

    // Default arrows and A/D keep hold freeze alive and ignore capsLock/numericPad/function flags.
    #expect(AppCoordinator.hasActivePlaybackHoldFreezeKey(
        pressedKeyCodes: [keyLeft, keyRight], modifierFlags: [.numericPad, .function], shortcuts: .defaults
    ))
    #expect(AppCoordinator.hasActivePlaybackHoldFreezeKey(
        pressedKeyCodes: [keyRight], modifierFlags: [.capsLock], shortcuts: .defaults
    ))
    #expect(AppCoordinator.hasActivePlaybackHoldFreezeKey(
        pressedKeyCodes: [keyA], modifierFlags: [], shortcuts: .defaults
    ))
    #expect(AppCoordinator.hasActivePlaybackHoldFreezeKey(
        pressedKeyCodes: [keyD], modifierFlags: [], shortcuts: .defaults
    ))
    #expect(!AppCoordinator.hasActivePlaybackHoldFreezeKey(
        pressedKeyCodes: [], modifierFlags: [], shortcuts: .defaults
    ))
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
        viewModel.isPlaying = true
        app.playback.playbackStatus = .playing
        app.beginOrContinuePlaybackHoldFreeze(controllerInput: nil)
        #expect(app.playback.isHoldFreezeActive)
        #expect(!viewModel.isPlaying)
        #expect(viewModel.isFeedbackAutoHideSuspended)

        #expect(app.presentPlaybackCommandPanel())
        #expect(!app.playback.isHoldFreezeActive)
        #expect(!viewModel.isFeedbackAutoHideSuspended)
        #expect(!viewModel.isPlaying)
        #expect(app.playback.commandPanelPresentation?.resumesPlaybackOnDismiss == true)

        app.playback.player = nil
        #expect(app.playback.dismissPlaybackCommandPanelFromUser())
        #expect(app.playback.playbackStatus == .playing)

        // 2. Last-video end hold-freeze -> Command Panel does NOT restart from 00:00 on dismiss.
        app.playback.player = initializedPlayer
        app.library.selectedLibraryVideo = video2
        app.activePlaybackSource = .library(videoPath: video2.videoPath)
        app.settings.autoPlayNextVideoEnabled = true
        setPlaybackTime(120.0)
        viewModel.isPlaying = true
        app.playback.playbackStatus = .playing
        app.beginOrContinuePlaybackHoldFreeze(controllerInput: nil)

        #expect(app.presentPlaybackCommandPanel())
        #expect(!app.playback.isHoldFreezeActive)
        #expect(app.playback.commandPanelPresentation?.resumesPlaybackOnDismiss == false)

        app.playback.player = nil
        #expect(app.playback.dismissPlaybackCommandPanelFromUser())
        #expect(app.playback.playbackStatus == .paused)
        #expect(viewModel.currentTime == 120.0)

        // 3. Non-last-video end hold-freeze with Auto Play Next Video -> stays paused while open, switches on dismiss.
        app.playback.player = initializedPlayer
        app.library.selectedLibraryVideo = video1
        app.activePlaybackSource = .library(videoPath: video1.videoPath)
        setPlaybackTime(120.0)
        viewModel.isPlaying = true
        app.playback.playbackStatus = .playing
        app.beginOrContinuePlaybackHoldFreeze(controllerInput: nil)

        #expect(app.presentPlaybackCommandPanel())
        #expect(app.playback.commandPanelPresentation?.resumesPlaybackOnDismiss == true)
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
        viewModel.isPlaying = true
        app.playback.playbackStatus = .playing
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
        viewModel.isPlaying = false
        app.playback.playbackStatus = .paused
        app.beginOrContinuePlaybackHoldFreeze(controllerInput: nil)
        app.playback.markHoldFreezeSwitchedItem()
        #expect(app.openPlaybackSubtitleFocusFromUser())
        #expect(app.playback.subtitleFocusSession?.openSnapshot.wasPlaying == true)
        app.playback.player = nil
        #expect(app.playback.dismissPlaybackSubtitleFocusFromUser())
        #expect(app.playback.playbackStatus == .playing)

        // 5. Task Panel (non-pausing) -> settles hold-freeze immediately upon opening.
        setPlaybackTime(45.0)
        viewModel.isPlaying = true
        app.playback.playbackStatus = .playing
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
        viewModel.isPlaying = true
        app.playback.playbackStatus = .playing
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
func playbackNavigationFeedbackTracksTwoLineProgressAndConsecutiveMultipliers() {
    defer { AppLocalization.apply(.english) }
    AppLocalization.apply(.english)

    let player = PlaybackPlayer()
    let viewModel = PlaybackViewModel(player: player)

    viewModel.showLibraryNavigationFeedback(direction: .next, hasResult: true, position: 2, totalCount: 5)
    #expect(viewModel.feedback?.text == "Next Video")
    #expect(viewModel.feedback?.secondaryText == "2/5")

    viewModel.showLibraryNavigationFeedback(direction: .next, hasResult: true, position: 3, totalCount: 5)
    #expect(viewModel.feedback?.text == "Next Video ×2")
    #expect(viewModel.feedback?.secondaryText == "3/5")

    viewModel.showLibraryNavigationFeedback(direction: .next, hasResult: true, position: 4, totalCount: 5)
    #expect(viewModel.feedback?.text == "Next Video ×3")
    #expect(viewModel.feedback?.secondaryText == "4/5")

    // Reversing resets consecutive count to 1.
    viewModel.showLibraryNavigationFeedback(direction: .previous, hasResult: true, position: 3, totalCount: 5)
    #expect(viewModel.feedback?.text == "Previous Video")
    #expect(viewModel.feedback?.secondaryText == "3/5")

    // Boundary interception resets consecutive count and retains boundary ratio.
    viewModel.showLibraryNavigationFeedback(direction: .previous, hasResult: false, position: 1, totalCount: 5)
    #expect(viewModel.feedback?.text == "Already at First Video")
    #expect(viewModel.feedback?.secondaryText == "1/5")

    // Empty-list warning stays single-line.
    viewModel.showNoAvailableNavigationFeedback(text: L("playback.hud.no_available_videos"))
    #expect(viewModel.feedback?.text == "No Available Videos")
    #expect(viewModel.feedback?.secondaryText == nil)
}

@MainActor
@Test
func settingsStorePersistsCueQueueControlBarPinnedAcrossLaunches() {
    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        let store = SettingsStore(userDefaults: userDefaults)
        #expect(!store.isCueQueueControlBarPinned)

        store.isCueQueueControlBarPinned = true
        let pinnedReload = SettingsStore(userDefaults: userDefaults)
        #expect(pinnedReload.isCueQueueControlBarPinned)

        pinnedReload.isCueQueueControlBarPinned = false
        let unpinnedReload = SettingsStore(userDefaults: userDefaults)
        #expect(!unpinnedReload.isCueQueueControlBarPinned)
    }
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
        #expect(store.autoSwitchCueSequenceGapMilliseconds == 500)
        #expect(store.canDecreaseAutoSwitchCueSequenceGap)
        #expect(store.canIncreaseAutoSwitchCueSequenceGap)

        store.decreaseAutoSwitchCueSequenceGapMilliseconds()
        #expect(store.autoSwitchCueSequenceGapMilliseconds == 400)

        store.increaseAutoSwitchCueSequenceGapMilliseconds()
        #expect(store.autoSwitchCueSequenceGapMilliseconds == 500)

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
@Test
func compactDatabaseConfirmationUsesUnifiedConfirmationSessionAndBlocksTermination() throws {
    let tempRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerCompactConfirmationTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempRoot) }

    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        let app = AppCoordinator(
            userDefaults: userDefaults,
            databaseURL: tempRoot.appendingPathComponent("index.sqlite")
        )
        #expect(!app.isBlockingConfirmationPresented)
        #expect(app.settings.confirmation.session == nil)

        app.requestCompactDatabaseConfirmation()

        #expect(app.isBlockingConfirmationPresented)
        guard let session = app.settings.confirmation.session else {
            Issue.record("Expected Settings compact database confirmation session")
            return
        }
        #expect(session.title == L("settings.maintenance.compact_title"))
        #expect(session.message == L("settings.maintenance.compact_message"))
        #expect(session.actions.count == 2)
        #expect(session.actions[0].style == .neutral)
        #expect(session.actions[0].isDefault)
        #expect(session.actions[0].isCancel)
        #expect(session.actions[1].style == .destructive)
        #expect(session.actions[1].title == L("settings.maintenance.compact_confirm"))

        session.actions[0].action()
        #expect(app.settings.confirmation.session == nil)
        #expect(!app.isBlockingConfirmationPresented)
    }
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
