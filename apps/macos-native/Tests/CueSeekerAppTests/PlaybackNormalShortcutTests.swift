import AppKit
import Carbon.HIToolbox
import Combine
import CueSeekerCore
import CueSeekerPlayback
import Foundation
import Testing
@testable import CueSeekerApp

@Suite(.serialized)
@MainActor
struct PlaybackNormalShortcutTests {
@Test
func selectedTextCopyUsesRequiredToast() throws {
    try withNormalPlaybackApp { app, _ in
        let viewModel = try #require(app.playback.playbackViewModel)
        app.playback.copyPlaybackSelectedText("selected text")

        #expect(app.toast.visibleItems.last?.request.message == "Selected Text Copied")
        #expect(app.toast.visibleItems.last?.request.icon == .copy)
        #expect(viewModel.feedback == nil)
    }
}

@MainActor
@Test
func normalPlaybackQToggleSubtitlesWhileSAndCDoNothing() throws {
    try withNormalPlaybackApp { app, database in
        let excerptDatabase = try #require(app.excerpt.database)
        let viewModel = try #require(app.playback.playbackViewModel)

        #expect(viewModel.areSubtitlesVisible)
        #expect(app.handlePlaybackKeyDown(keyCode: 12, modifierFlagsRawValue: 0))
        #expect(!viewModel.areSubtitlesVisible)
        #expect(viewModel.feedback?.text == "Subtitles Off")

        let feedbackAfterQ = viewModel.feedback
        #expect(!app.handlePlaybackKeyDown(keyCode: 1, modifierFlagsRawValue: 0))
        #expect(!app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_G), modifierFlagsRawValue: 0))

        #expect(!viewModel.areSubtitlesVisible)
        #expect(viewModel.feedback == feedbackAfterQ)
        #expect(try excerptDatabase.excerpts().count == 0)
    }
}

@MainActor
@Test
func playbackStageSpeedMuteReturnShortcutsAndControllerWestAntiRegression() throws {
    try withNormalPlaybackApp { app, _ in
        let viewModel = try #require(app.playback.playbackViewModel)
        app.playback.isPlaybackSurfaceExpanded = true
        app.settings.setPlaybackSpeedInterval(0.12)

        // Controller West (Square) stays inert on pure video playback stage even though C defaults to speedUp
        #expect(!app.playback.handlePlaybackControllerInput(.button(.west)))
        #expect(viewModel.playbackSpeed == 1.0)

        // C increases speed by configured interval; X decreases speed
        #expect(app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_C), modifierFlagsRawValue: 0))
        #expect(viewModel.playbackSpeed == 1.12)
        #expect(viewModel.feedback?.text == "1.12×")
        #expect(app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_X), modifierFlagsRawValue: 0))
        #expect(viewModel.playbackSpeed == 1.0)
        #expect(viewModel.feedback?.text == "1×")

        // Z toggles 1× / previous non-1× speed once per press (repeat consumed without toggling back)
        #expect(app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_Z), modifierFlagsRawValue: 0))
        #expect(viewModel.playbackSpeed == 1.12)
        #expect(app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_Z), modifierFlagsRawValue: 0, isRepeat: true))
        #expect(viewModel.playbackSpeed == 1.12)
        #expect(app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_Z), modifierFlagsRawValue: 0))
        #expect(viewModel.playbackSpeed == 1.0)

        // M toggles mute / unmute
        viewModel.setVolume(60, showsFeedback: false)
        #expect(app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_M), modifierFlagsRawValue: 0))
        #expect(viewModel.volume == 0)
        #expect(app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_M), modifierFlagsRawValue: 0))
        #expect(viewModel.volume == 60)

        // ⌘Esc does NOT return to workbench while Command Panel or Playback Overlay is open
        #expect(app.presentPlaybackCommandPanel())
        #expect(!app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_Escape),
            modifierFlagsRawValue: NSEvent.ModifierFlags.command.rawValue
        ))
        #expect(app.playback.isPlaybackSurfaceExpanded)
        #expect(app.playback.dismissPlaybackCommandPanelFromUser())

        let session = try #require(app.playback.beginSubtitleFocusSession(
            openSnapshot: PlaybackSubtitleFocusOpenSnapshot(
                source: SubtitleFocusSourceIdentity(
                    videoPath: "/Media/Normal-Playback.mkv",
                    subtitlePath: "/Media/Normal-Playback.srt",
                    subtitleFormat: .srt
                ),
                timestampMilliseconds: 1_000,
                wasPlaying: false
            )
        ))
        #expect(!app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_Escape),
            modifierFlagsRawValue: NSEvent.ModifierFlags.command.rawValue
        ))
        #expect(app.playback.isPlaybackSurfaceExpanded)
        app.playback.releaseSubtitleFocusSession(session)

        // ⌘Esc on pure video playback stage returns to workbench
        #expect(app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_Escape),
            modifierFlagsRawValue: NSEvent.ModifierFlags.command.rawValue
        ))
        #expect(!app.playback.isPlaybackSurfaceExpanded)
        #expect(app.currentPlaybackVideoPath == nil)
    }
}

@MainActor
@Test
func normalPlaybackBarePCopiesScreenshotWhileShiftPDoesNothing() throws {
    try withNormalPlaybackApp { app, _ in
        let viewModel = try #require(app.playback.playbackViewModel)

        #expect(app.handlePlaybackKeyDown(keyCode: 35, modifierFlagsRawValue: 0))
        #expect(viewModel.feedback == nil)

        #expect(app.handlePlaybackKeyDown(
            keyCode: 35,
            modifierFlagsRawValue: 0,
            isRepeat: true
        ))

        #expect(!app.handlePlaybackKeyDown(
            keyCode: 35,
            modifierFlagsRawValue: NSEvent.ModifierFlags.shift.rawValue
        ))
    }
}

@MainActor
@Test
func timelineScrubbingConsumesBarePWithoutTakingScreenshot() throws {
    try withNormalPlaybackApp { app, _ in
        let viewModel = try #require(app.playback.playbackViewModel)
        app.playback.isTimelineScrubbing = true

        #expect(app.handlePlaybackKeyDown(keyCode: 35, modifierFlagsRawValue: 0))
        #expect(viewModel.feedback == nil)
    }
}

@MainActor
@Test
func screenshotCopiedUsesToastRequestWithCameraIconAndLightDuration() {
    let request = PlaybackToastRequest.screenshotCopied

    #expect(request.scenarioID == "playback.feedback.screenshot_copied")
    #expect(request.icon == .camera)
    #expect(request.message == "Screenshot Copied")
    #expect(request.duration == ToastDuration.light)
}

@MainActor
@Test
func replayCurrentCueCopyMatchesRequirements() {
    #expect(PlaybackShortcutAction.repeatCue.title == "Replay Current Cue")
}

@MainActor
@Test
func normalPlaybackBareRAndTriangleConsumeUnavailableRepeatSilently() throws {
    try withNormalPlaybackApp { app, _ in
        let viewModel = try #require(app.playback.playbackViewModel)
        app.playback.isPlaybackSurfaceExpanded = true

        #expect(app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_ANSI_R),
            modifierFlagsRawValue: 0
        ))
        #expect(app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_ANSI_R),
            modifierFlagsRawValue: 0,
            isRepeat: true
        ))
        #expect(!app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_ANSI_R),
            modifierFlagsRawValue: NSEvent.ModifierFlags.shift.rawValue
        ))
        #expect(app.playback.handlePlaybackControllerInput(.button(.north)))
        #expect(viewModel.feedback == nil)
    }
}

@MainActor
@Test
func playbackControllerInputDoesNotHidePointerVisibility() throws {
    try withNormalPlaybackApp { app, _ in
        app.playback.isPlaybackSurfaceExpanded = true
        app.playback.pointerVisibility.setVisible(true)
        #expect(app.playback.pointerVisibility.isVisible)

        #expect(app.playback.handlePlaybackControllerInput(.button(.north)))
        #expect(app.playback.pointerVisibility.isVisible)

        #expect(app.playback.handlePlaybackControllerInput(.direction(.right, source: .directionalPad, isRepeat: false)))
        #expect(app.playback.pointerVisibility.isVisible)
    }
}

@MainActor
@Test
func normalPlaybackFollowsTheReboundKeyWhileTheControllerKeepsTheDefault() throws {
    try withNormalPlaybackApp { app, _ in
        let viewModel = try #require(app.playback.playbackViewModel)
        app.settings.playbackShortcuts.set(
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_V), shift: true),
            for: .toggleSubtitles
        )

        #expect(!app.handlePlaybackKeyDown(keyCode: 12, modifierFlagsRawValue: 0))
        #expect(!app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_ANSI_V),
            modifierFlagsRawValue: 0
        ))
        #expect(viewModel.areSubtitlesVisible)

        #expect(app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_ANSI_V),
            modifierFlagsRawValue: NSEvent.ModifierFlags.shift.rawValue
        ))
        #expect(!viewModel.areSubtitlesVisible)

        // The controller's thumbstick still presses Q.
        app.playback.isPlaybackSurfaceExpanded = true
        #expect(app.playback.handlePlaybackControllerInput(.button(.leftThumbstick)))
        #expect(viewModel.areSubtitlesVisible)
    }
}

@MainActor
@Test
func normalPlaybackConflictingKeyRunsNeitherShortcut() throws {
    try withNormalPlaybackApp { app, _ in
        let viewModel = try #require(app.playback.playbackViewModel)
        app.settings.playbackShortcuts.set(
            PlaybackShortcutKey(keyCode: UInt16(kVK_Space)),
            for: .toggleSubtitles
        )

        #expect(!app.handlePlaybackKeyDown(keyCode: 49, modifierFlagsRawValue: 0))
        #expect(viewModel.areSubtitlesVisible)
        #expect(viewModel.feedback == nil)

        app.settings.playbackShortcuts.reset(.toggleSubtitles)
        #expect(app.handlePlaybackKeyDown(keyCode: 12, modifierFlagsRawValue: 0))
        #expect(!viewModel.areSubtitlesVisible)
    }
}

@MainActor
private func withNormalPlaybackApp(
    _ body: (AppCoordinator, IndexingDatabase) throws -> Void
) throws {
    let suiteName = "CueSeekerNormalPlaybackShortcutTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let fixtureRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent(
            "CueSeekerNormalPlaybackShortcutTests-\(UUID().uuidString)",
            isDirectory: true
        )
    let databaseURL = fixtureRoot.appendingPathComponent("normal-shortcuts.sqlite")
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        try? FileManager.default.removeItem(at: fixtureRoot)
    }
    try FileManager.default.createDirectory(
        at: fixtureRoot,
        withIntermediateDirectories: true
    )

    _ = NSApplication.shared
    let app = AppCoordinator(userDefaults: userDefaults, databaseURL: databaseURL)
    let database = try #require(app.indexingDatabase)
    app.search.selectResult(SubtitleSearchResult(
        entryID: 1,
        subtitlePath: "/Media/Normal-Playback.srt",
        subtitleFormat: .srt,
        videoPath: "/Media/Normal-Playback.mkv",
        videoName: "Normal Playback",
        startMilliseconds: 1_000,
        endMilliseconds: 2_000,
        content: "normal playback cue",
        cueLines: ["normal playback cue"]
    ))
    app.playback.playbackViewModel = PlaybackViewModel(player: PlaybackPlayer())
    app.playback.playbackStatus = .paused
    try body(app, database)
}

@MainActor
@Test
func openCommandPanelTakesWheelAndScrollbarFromThePlaybackOverlay() throws {
    try withNormalPlaybackApp { app, _ in
        app.playback.isPlaybackSurfaceExpanded = true
        let session = try #require(app.playback.beginSubtitleFocusSession(
            openSnapshot: PlaybackSubtitleFocusOpenSnapshot(
                source: SubtitleFocusSourceIdentity(
                    videoPath: "/Media/Normal-Playback.mkv",
                    subtitlePath: "/Media/Normal-Playback.srt",
                    subtitleFormat: .srt
                ),
                timestampMilliseconds: 1_000,
                wasPlaying: false
            )
        ))
        #expect(session.allowsNativeWheelInput())

        #expect(app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_ANSI_K),
            modifierFlagsRawValue: 0
        ))
        #expect(!session.allowsNativeWheelInput())
        #expect(!session.allowsNativeScrollbarInput())

        #expect(app.handlePlaybackKeyDown(keyCode: 53, modifierFlagsRawValue: 0))
        #expect(session.allowsNativeWheelInput())
    }
}

@MainActor
@Test
func nonRepeatingPlaybackActionsFireOnceWhileContinuousActionsRepeat() throws {
    try withNormalPlaybackApp { app, _ in
        let viewModel = try #require(app.playback.playbackViewModel)
        #expect(viewModel.areSubtitlesVisible)

        // Holding Q toggles subtitles once; repeats are consumed without flipping back
        #expect(app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_Q), modifierFlagsRawValue: 0))
        #expect(!viewModel.areSubtitlesVisible)
        #expect(app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_ANSI_Q),
            modifierFlagsRawValue: 0,
            isRepeat: true
        ))
        #expect(!viewModel.areSubtitlesVisible)

        // Holding Up arrow continuously adjusts volume
        let volumeBefore = viewModel.volume
        #expect(app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_UpArrow),
            modifierFlagsRawValue: NSEvent.ModifierFlags([.numericPad, .function]).rawValue
        ))
        #expect(app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_UpArrow),
            modifierFlagsRawValue: NSEvent.ModifierFlags([.numericPad, .function]).rawValue,
            isRepeat: true
        ))
        #expect(viewModel.volume == min(100, volumeBefore + 10) || volumeBefore == 100)
    }
}

@MainActor
@Test
func playbackOverlayCommandPanelUnboundKeysAndShiftModifiersReturnUnhandled() throws {
    try withNormalPlaybackApp { app, _ in
        app.playback.isPlaybackSurfaceExpanded = true
        let session = try #require(app.playback.beginSubtitleFocusSession(
            openSnapshot: PlaybackSubtitleFocusOpenSnapshot(
                source: SubtitleFocusSourceIdentity(
                    videoPath: "/Media/Normal-Playback.mkv",
                    subtitlePath: "/Media/Normal-Playback.srt",
                    subtitleFormat: .srt
                ),
                timestampMilliseconds: 1_000,
                wasPlaying: false
            ),
            availableModules: PlaybackOverlayModule.allCases
        ))
        #expect(session.publishInitialSnapshot(
            SubtitleFocusSnapshot(
                totalCount: 1,
                selectedOrdinal: 0,
                cues: [
                    SubtitleFocusCue(
                        id: 1,
                        cueGroupID: 1,
                        ordinal: 0,
                        eventIndex: 0,
                        displayOrder: 0,
                        startMilliseconds: 1_000,
                        endMilliseconds: 2_000,
                        content: "normal playback cue"
                    ),
                ]
            ),
            token: session.token
        ))

        // Overlay Current: unbound key Z and Shift+Return / Shift+Down return false (system beep)
        #expect(!app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_Z), modifierFlagsRawValue: 0))
        #expect(!app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_Return),
            modifierFlagsRawValue: NSEvent.ModifierFlags.shift.rawValue
        ))
        #expect(!app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_DownArrow),
            modifierFlagsRawValue: NSEvent.ModifierFlags.shift.rawValue
        ))

        // Overlay Collage: unbound key Z returns false
        #expect(session.selectModule(.collage))
        #expect(!app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_Z), modifierFlagsRawValue: 0))

        // Command Panel Root with search focused: Shift+Up/Down and Shift+Return return false to text editor
        #expect(app.presentPlaybackCommandPanel())
        let rootSelectionBefore = app.playback.commandPanelPresentation?.selectedOrdinal
        let focusedSearch = PlaybackKeyboardTextInputState(isEditableFocused: true, hasMarkedText: false)
        #expect(!app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_DownArrow),
            modifierFlagsRawValue: NSEvent.ModifierFlags.shift.rawValue,
            textInputState: focusedSearch
        ))
        #expect(!app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_UpArrow),
            modifierFlagsRawValue: NSEvent.ModifierFlags.shift.rawValue,
            textInputState: focusedSearch
        ))
        #expect(!app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_Return),
            modifierFlagsRawValue: NSEvent.ModifierFlags.shift.rawValue,
            textInputState: focusedSearch
        ))
        #expect(app.playback.commandPanelPresentation?.page == .root)
        #expect(app.playback.commandPanelPresentation?.selectedOrdinal == rootSelectionBefore)

        // Command Panel secondary page: unbound Z, S (not Search Results), and Shift+Return return false
        #expect(app.presentPlaybackCommandPanelPage(.recentVideos))
        let unfocused = PlaybackKeyboardTextInputState(isEditableFocused: false, hasMarkedText: false)
        #expect(!app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_ANSI_Z),
            modifierFlagsRawValue: 0,
            textInputState: unfocused
        ))
        #expect(!app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_ANSI_S),
            modifierFlagsRawValue: 0,
            textInputState: unfocused
        ))
        #expect(!app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_Return),
            modifierFlagsRawValue: NSEvent.ModifierFlags.shift.rawValue,
            textInputState: unfocused
        ))
        #expect(app.playback.commandPanelPresentation?.page == .recentVideos)

        // Blocking open menu prevents custom Cmd shortcuts from penetrating to playback
        #expect(app.playback.dismissPlaybackCommandPanelFromUser())
        app.settings.playbackShortcuts.set(
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_K), command: true),
            for: .openCommandPanel
        )
        let menuSession = app.interfaceLayers.menuGate.open(
            MenuGate.Client(
                owner: .playbackOverlay,
                kind: .excerptDestinationMenu,
                window: { nil },
                isPointerOnMenu: { _ in false },
                handleKey: { _, _, _ in false },
                dismiss: { _ in }
            )
        )
        #expect(!app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_ANSI_K),
            modifierFlagsRawValue: NSEvent.ModifierFlags.command.rawValue
        ))
        #expect(app.playback.commandPanelPresentation == nil)
        menuSession.close()
    }
}
}
