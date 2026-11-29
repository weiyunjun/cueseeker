import AppKit
import Carbon.HIToolbox
import Foundation
import Testing
@testable import CueSeekerApp

@Suite
struct PlaybackShortcutKeymapTests {
private func key(
    _ keyCode: Int,
    command: Bool = false,
    option: Bool = false,
    control: Bool = false,
    shift: Bool = false
) -> PlaybackShortcutKey {
    PlaybackShortcutKey(
        keyCode: UInt16(keyCode),
        command: command,
        option: option,
        control: control,
        shift: shift
    )
}

@Test
func defaultShortcutsHaveNoConflictAcrossSharedDefaultKeys() {
    let keymap = PlaybackShortcutKeymap.defaults

    for action in PlaybackShortcutAction.allCases {
        #expect(keymap.conflicts(for: action).isEmpty, "\(action)")
        #expect(keymap.effectiveKey(for: action) == action.defaultKey)
        #expect(keymap.isDefault(action))
    }

    // General shortcuts & exact surface bindings
    #expect(keymap.action(for: key(kVK_ANSI_B, command: true), in: .workbench) == .toggleSidebar)
    #expect(keymap.action(for: key(kVK_ANSI_B, command: true), in: .workbenchRecent) == .toggleSidebar)
    #expect(keymap.action(for: key(kVK_ANSI_B, command: true), in: .playbackStage) == nil)
    #expect(keymap.action(for: key(kVK_ANSI_T), in: .workbench) == .openTasks)
    #expect(keymap.action(for: key(kVK_ANSI_T), in: .playbackStage) == .openTasks)
    #expect(keymap.action(for: key(kVK_ANSI_T), in: .playbackOverlayCue) == .openTasks)
    #expect(keymap.action(for: key(kVK_ANSI_T), in: .playbackOverlayCollage) == .openTasks)
    #expect(keymap.action(for: key(kVK_ANSI_T), in: .taskPanel) == nil)
    #expect(keymap.action(for: key(kVK_ANSI_T), in: .commandPanelSearch) == nil)

    // Q is shared without conflict between Previous Tab and Toggle Subtitles
    #expect(keymap.action(for: key(kVK_ANSI_Q), in: .playbackStage) == .toggleSubtitles)
    #expect(keymap.action(for: key(kVK_ANSI_Q), in: .workbenchRecent) == .previousTab)
    #expect(keymap.action(for: key(kVK_ANSI_Q), in: .taskPanel) == .previousTab)
    #expect(keymap.action(for: key(kVK_ANSI_Q), in: .playbackOverlayCue) == .previousTab)
    #expect(keymap.action(for: key(kVK_ANSI_Q), in: .playbackOverlayVideoPlaylist) == .previousTab)
    #expect(keymap.action(for: key(kVK_ANSI_Q), in: .playbackOverlayCollage) == .previousTab)
    #expect(keymap.action(for: key(kVK_ANSI_Q), in: .workbench) == nil)
    #expect(keymap.action(for: key(kVK_ANSI_E), in: .workbenchRecent) == .nextTab)
    #expect(keymap.action(for: key(kVK_ANSI_E), in: .taskPanel) == .nextTab)
    #expect(keymap.action(for: key(kVK_ANSI_E), in: .playbackOverlayCollage) == .nextTab)

    // S is shared without conflict between Save to Excerpt List and Export Collage; P between Copy Screenshot and Copy Collage
    #expect(keymap.action(for: key(kVK_ANSI_S), in: .playbackOverlayCue) == .saveToExcerpt)
    #expect(keymap.action(for: key(kVK_ANSI_S), in: .commandPanelSearch) == .saveToExcerpt)
    #expect(keymap.action(for: key(kVK_ANSI_S), in: .playbackOverlayCollage) == .exportCollage)
    #expect(keymap.action(for: key(kVK_ANSI_S), in: .playbackOverlayVideoPlaylist) == nil)
    #expect(keymap.action(for: key(kVK_ANSI_P), in: .playbackStage) == .copyScreenshot)
    #expect(keymap.action(for: key(kVK_ANSI_P), in: .playbackOverlayCollage) == .copyCollage)
    #expect(keymap.action(for: key(kVK_ANSI_C), in: .playbackOverlayCue) == .copyCueText)
    #expect(keymap.action(for: key(kVK_ANSI_KeypadEnter), in: .playbackStage) == .openPlaybackOverlay)
    #expect(keymap.action(for: key(kVK_ANSI_P, shift: true), in: .playbackStage) == nil)
}

@Test
func sharedKeyOnSameSurfaceDisablesEveryShortcutThatHasIt() {
    var keymap = PlaybackShortcutKeymap.defaults
    keymap.set(key(kVK_ANSI_F), for: .toggleSubtitles)

    #expect(keymap.conflicts(for: .toggleSubtitles) == [.toggleFullscreen])
    #expect(keymap.conflicts(for: .toggleFullscreen) == [.toggleSubtitles])
    #expect(keymap.effectiveKey(for: .toggleSubtitles) == nil)
    #expect(keymap.effectiveKey(for: .toggleFullscreen) == nil)
    #expect(keymap.action(for: key(kVK_ANSI_F), in: .playbackStage) == nil)

    keymap.set(key(kVK_ANSI_F), for: .next)
    #expect(keymap.conflicts(for: .toggleFullscreen) == [.next, .toggleSubtitles])

    keymap.reset(.toggleSubtitles)
    keymap.reset(.next)
    #expect(keymap.conflicts(for: .toggleFullscreen).isEmpty)
    #expect(keymap.action(for: key(kVK_ANSI_F), in: .playbackStage) == .toggleFullscreen)
}

@Test
func conflictsFollowActualOverlappingSurfacesRatherThanVisualGroups() {
    // Disjoint surfaces share a key with zero conflict
    var keymap = PlaybackShortcutKeymap.defaults
    keymap.set(key(kVK_Space), for: .toggleSidebar)
    #expect(keymap.conflicts(for: .toggleSidebar).isEmpty)
    #expect(keymap.conflicts(for: .playPause).isEmpty)
    #expect(keymap.action(for: key(kVK_Space), in: .workbench) == .toggleSidebar)
    #expect(keymap.action(for: key(kVK_Space), in: .playbackStage) == .playPause)
    keymap.reset(.toggleSidebar)

    // Collage actions do not conflict with Cue actions (disjoint Overlay modules)
    keymap.set(key(kVK_ANSI_C), for: .copyCollage)
    #expect(keymap.conflicts(for: .copyCollage).isEmpty)
    #expect(keymap.conflicts(for: .copyCueText).isEmpty)
    #expect(keymap.action(for: key(kVK_ANSI_C), in: .playbackOverlayCollage) == .copyCollage)
    #expect(keymap.action(for: key(kVK_ANSI_C), in: .playbackOverlayCue) == .copyCueText)
    keymap.reset(.copyCollage)

    // Rebinding Export Collage to E conflicts immediately with Next Tab on Collage
    keymap.set(key(kVK_ANSI_E), for: .exportCollage)
    #expect(keymap.conflicts(for: .exportCollage) == [.nextTab])
    #expect(keymap.conflicts(for: .nextTab) == [.exportCollage])
    #expect(keymap.effectiveKey(for: .exportCollage) == nil)
    #expect(keymap.effectiveKey(for: .nextTab) == nil)
    #expect(keymap.action(for: key(kVK_ANSI_E), in: .playbackOverlayCollage) == nil)
    #expect(keymap.action(for: key(kVK_ANSI_E), in: .taskPanel) == nil)
    keymap.reset(.exportCollage)

    // Open Command Panel shares surfaces with Playback, Cue Overlay, and Collage, but not Workbench-only Toggle Sidebar
    keymap.set(key(kVK_ANSI_S), for: .copyScreenshot)
    keymap.set(key(kVK_ANSI_S), for: .openCommandPanel)
    #expect(keymap.conflicts(for: .openCommandPanel) == [.copyScreenshot, .saveToExcerpt, .exportCollage])
    #expect(keymap.conflicts(for: .saveToExcerpt) == [.openCommandPanel])
    #expect(keymap.conflicts(for: .exportCollage) == [.openCommandPanel])
    #expect(keymap.action(for: key(kVK_ANSI_S), in: .playbackStage) == nil)
    #expect(keymap.action(for: key(kVK_ANSI_S), in: .playbackOverlayCue) == nil)
    #expect(keymap.action(for: key(kVK_ANSI_S), in: .playbackOverlayCollage) == nil)
    keymap.reset(.copyScreenshot)
    keymap.reset(.openCommandPanel)

    keymap.set(key(kVK_ANSI_B, command: true), for: .openCommandPanel)
    #expect(keymap.conflicts(for: .openCommandPanel).isEmpty)
    #expect(keymap.conflicts(for: .toggleSidebar).isEmpty)
    keymap.reset(.openCommandPanel)

    // Toggle Sidebar conflicts with Previous Tab on Workbench Recent (not Toggle Subtitles)
    keymap.set(key(kVK_ANSI_Q), for: .toggleSidebar)
    #expect(keymap.conflicts(for: .toggleSidebar) == [.previousTab])
    #expect(keymap.conflicts(for: .previousTab) == [.toggleSidebar])
    #expect(keymap.conflicts(for: .toggleSubtitles).isEmpty)
}

@Test
func settingTheDefaultKeyIsTheSameAsRestoringIt() {
    var keymap = PlaybackShortcutKeymap.defaults
    keymap.set(key(kVK_ANSI_V), for: .toggleSubtitles)
    #expect(!keymap.isDefault(.toggleSubtitles))

    keymap.set(key(kVK_ANSI_Q), for: .toggleSubtitles)
    #expect(keymap.isDefault(.toggleSubtitles))
    #expect(keymap == .defaults)

    keymap.set(nil, for: .toggleSubtitles)
    #expect(!keymap.isDefault(.toggleSubtitles))
    #expect(keymap.key(for: .toggleSubtitles) == nil)
    #expect(keymap.conflicts(for: .toggleSubtitles).isEmpty)
}

@MainActor
@Test
func recordingAcceptsModifiersAndFunctionKeysAndSilentlyExcludesReserved() {
    let none: NSEvent.ModifierFlags = []

    #expect(
        PlaybackShortcutAction.toggleSubtitles.recordedKey(
            keyCode: UInt16(kVK_Delete),
            modifierFlags: none
        ) == key(kVK_Delete)
    )
    #expect(
        PlaybackShortcutAction.toggleSubtitles.recordedKey(
            keyCode: UInt16(kVK_ForwardDelete),
            modifierFlags: .function
        ) == key(kVK_ForwardDelete)
    )
    #expect(
        PlaybackShortcutAction.speedUp.recordedKey(
            keyCode: UInt16(kVK_ANSI_Period),
            modifierFlags: [.shift, .capsLock]
        ) == key(kVK_ANSI_Period, shift: true)
    )
    #expect(
        PlaybackShortcutAction.copyCueText.recordedKey(
            keyCode: UInt16(kVK_ANSI_C),
            modifierFlags: .command
        ) == key(kVK_ANSI_C, command: true)
    )
    #expect(
        PlaybackShortcutAction.copyScreenshot.recordedKey(
            keyCode: UInt16(kVK_ANSI_P),
            modifierFlags: [.command, .shift]
        ) == key(kVK_ANSI_P, command: true, shift: true)
    )
    #expect(
        PlaybackShortcutAction.seekForward.recordedKey(
            keyCode: UInt16(kVK_RightArrow),
            modifierFlags: .option
        ) == key(kVK_RightArrow, option: true)
    )
    for keyCode in [kVK_F5, kVK_Home, kVK_End, kVK_PageUp, kVK_PageDown] {
        #expect(
            PlaybackShortcutAction.playPause.recordedKey(
                keyCode: UInt16(keyCode),
                modifierFlags: .function
            ) == key(keyCode)
        )
    }

    // Excluded: pure modifier keys
    for modKey in [kVK_Command, kVK_Shift, kVK_Option, kVK_Control] {
        #expect(
            PlaybackShortcutAction.toggleSubtitles.recordedKey(
                keyCode: UInt16(modKey),
                modifierFlags: none
            ) == nil
        )
    }

    // Excluded: system and window key combinations
    for sysKey in [kVK_ANSI_Q, kVK_ANSI_Comma, kVK_ANSI_W, kVK_ANSI_M, kVK_ANSI_H] {
        #expect(
            PlaybackShortcutAction.toggleSubtitles.recordedKey(
                keyCode: UInt16(sysKey),
                modifierFlags: .command
            ) == nil
        )
    }
    #expect(
        PlaybackShortcutAction.toggleSubtitles.recordedKey(
            keyCode: UInt16(kVK_ANSI_H),
            modifierFlags: [.command, .option]
        ) == nil
    )
    // Excluded: system fullscreen ⌃⌘F
    #expect(
        PlaybackShortcutAction.toggleSidebar.recordedKey(
            keyCode: UInt16(kVK_ANSI_F),
            modifierFlags: [.control, .command]
        ) == nil
    )
    // Allowed: user-rebound ⌘.
    #expect(
        PlaybackShortcutAction.toggleSidebar.recordedKey(
            keyCode: UInt16(kVK_ANSI_Period),
            modifierFlags: .command
        ) == key(kVK_ANSI_Period, command: true)
    )

    // Excluded: Tab
    #expect(
        PlaybackShortcutAction.playPause.recordedKey(
            keyCode: UInt16(kVK_Tab),
            modifierFlags: none
        ) == nil
    )
}

@MainActor
@Test
func returnAndArrowsAreReservedWhereTheyConfirmAndMove() {
    for keyCode in [kVK_Return, kVK_ANSI_KeypadEnter, kVK_UpArrow, kVK_LeftArrow] {
        for action in [
            PlaybackShortcutAction.toggleSidebar,
            .openTasks,
            .previousTab,
            .nextTab,
            .openCommandPanel,
            .saveToExcerpt,
            .copyCollage,
            .exportCollage,
        ] {
            #expect(
                action.recordedKey(keyCode: UInt16(keyCode), modifierFlags: .function)
                    == nil
            )
        }
        #expect(
            PlaybackShortcutAction.playPause.recordedKey(
                keyCode: UInt16(keyCode),
                modifierFlags: .function
            ) == key(keyCode)
        )
    }
}

@Test
func focusedTextInputReservesBareShiftAndStandardEditingCombosOnly() {
    // Bare keys, Shift+keys, and ⌘A/C/V/X/Z / ⇧⌘Z remain owned by focused text inputs
    #expect(key(kVK_ANSI_T).isReservedForFocusedTextInput)
    #expect(key(kVK_ANSI_T, shift: true).isReservedForFocusedTextInput)
    #expect(key(kVK_ANSI_A, command: true).isReservedForFocusedTextInput)
    #expect(key(kVK_ANSI_C, command: true).isReservedForFocusedTextInput)
    #expect(key(kVK_ANSI_V, command: true).isReservedForFocusedTextInput)
    #expect(key(kVK_ANSI_X, command: true).isReservedForFocusedTextInput)
    #expect(key(kVK_ANSI_Z, command: true).isReservedForFocusedTextInput)
    #expect(key(kVK_ANSI_Z, command: true, shift: true).isReservedForFocusedTextInput)

    // Non-editing ⌘ / ⌃ / ⌥ shortcuts fire even while a Workbench search box is focused
    #expect(!key(kVK_ANSI_B, command: true).isReservedForFocusedTextInput)
    #expect(!key(kVK_ANSI_B, command: true, shift: true).isReservedForFocusedTextInput)
    #expect(!key(kVK_ANSI_B, control: true).isReservedForFocusedTextInput)
    #expect(!key(kVK_ANSI_T, option: true).isReservedForFocusedTextInput)
    #expect(!key(kVK_ANSI_Period, command: true).isReservedForFocusedTextInput)
}

@MainActor
@Test
func shortcutKeycapsDrawShiftAndTheReturnIcon() {
    #expect(key(kVK_Return).keycaps == [.returnKey])
    #expect(key(kVK_Space).keycaps == [.text("Space")])
    #expect(key(kVK_UpArrow, shift: true).keycaps == [.text("⇧"), .text("↑")])
    #expect(key(kVK_ANSI_C, command: true).keycaps == [.text("⌘"), .text("C")])
    #expect(
        key(kVK_ANSI_P, command: true, option: true, control: true, shift: true).keycaps
            == [.text("⌃"), .text("⌥"), .text("⇧"), .text("⌘"), .text("P")]
    )
    #expect(key(kVK_Delete).keycaps == [.text("⌫")])
    #expect(key(kVK_F5).keycaps == [.text("F5")])
    #expect(key(kVK_Home).keycaps == [.text("Home")])
    #expect(key(kVK_PageUp).keycaps == [.text("Page Up")])
    #expect(key(kVK_ANSI_S).keycaps.count == 1)
}

@MainActor
@Test
func everyShortcutHasATitleInEveryLanguage() {
    for action in PlaybackShortcutAction.allCases {
        #expect(action.title != "settings.shortcuts.action.\(action.rawValue)")
    }
}

@MainActor
@Test
func changedAndClearedShortcutsSurviveARelaunch() throws {
    let suiteName = "CueSeekerPlaybackShortcutStoreTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
    }

    let store = PlaybackShortcutStore(userDefaults: userDefaults)
    store.set(key(kVK_ANSI_F), for: .toggleSubtitles)
    store.set(nil, for: .copyDeepLink)
    store.set(key(kVK_ANSI_Comma, shift: true), for: .previous)

    let relaunched = PlaybackShortcutStore(userDefaults: userDefaults)
    #expect(relaunched.keymap == store.keymap)
    #expect(relaunched.keymap.key(for: .copyDeepLink) == nil)
    #expect(relaunched.keymap.effectiveKey(for: .toggleFullscreen) == nil)

    relaunched.reset(.toggleSubtitles)
    relaunched.reset(.copyDeepLink)
    relaunched.reset(.previous)
    #expect(userDefaults.object(forKey: "playbackShortcutOverrides") == nil)
    #expect(PlaybackShortcutStore(userDefaults: userDefaults).keymap == .defaults)
}
}
