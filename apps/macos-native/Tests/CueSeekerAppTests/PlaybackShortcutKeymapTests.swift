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
    #expect(keymap.action(for: key(kVK_ANSI_LeftBracket, command: true), in: .workbench) == .navigateBack)
    #expect(keymap.action(for: key(kVK_ANSI_LeftBracket, command: true), in: .workbenchRecent) == .navigateBack)
    #expect(keymap.action(for: key(kVK_ANSI_LeftBracket, command: true), in: .settingsWindow) == .navigateBack)
    #expect(keymap.action(for: key(kVK_ANSI_LeftBracket, command: true), in: .playbackStage) == nil)
    #expect(keymap.action(for: key(kVK_ANSI_RightBracket, command: true), in: .workbench) == .navigateForward)
    #expect(keymap.action(for: key(kVK_ANSI_RightBracket, command: true), in: .settingsWindow) == .navigateForward)
    #expect(keymap.action(for: key(kVK_ANSI_RightBracket, command: true), in: .playbackStage) == nil)
    #expect(keymap.action(for: key(kVK_ANSI_T), in: .workbench) == .openTasks)
    #expect(keymap.action(for: key(kVK_ANSI_T), in: .playbackStage) == .openTasks)
    #expect(keymap.action(for: key(kVK_ANSI_T), in: .playbackOverlayCurrent) == .openTasks)
    #expect(keymap.action(for: key(kVK_ANSI_T), in: .playbackOverlayCuePlaylist) == .openTasks)
    #expect(keymap.action(for: key(kVK_ANSI_T), in: .playbackOverlayCollage) == .openTasks)
    #expect(keymap.action(for: key(kVK_ANSI_T), in: .taskPanel) == nil)
    #expect(keymap.action(for: key(kVK_ANSI_T), in: .commandPanelSearch) == nil)

    // New playback stage defaults: M, Z, C, X, ⌘Esc (zero conflict with Overlay M/C/X)
    #expect(keymap.action(for: key(kVK_ANSI_M), in: .playbackStage) == .toggleMute)
    #expect(keymap.action(for: key(kVK_ANSI_M), in: .playbackOverlayCurrent) == .openMoreMenu)
    #expect(keymap.action(for: key(kVK_ANSI_Z), in: .playbackStage) == .togglePlaybackSpeed)
    #expect(keymap.action(for: key(kVK_ANSI_C), in: .playbackStage) == .speedUp)
    #expect(keymap.action(for: key(kVK_ANSI_X), in: .playbackStage) == .speedDown)
    #expect(keymap.action(for: key(kVK_ANSI_X), in: .playbackOverlayCurrent) == .copyDeepLink)
    #expect(keymap.action(for: key(kVK_Escape, command: true), in: .playbackStage) == .returnToWorkbench)
    #expect(keymap.action(for: key(kVK_Escape, command: true), in: .playbackOverlayCurrent) == nil)
    #expect(keymap.action(for: key(kVK_Escape, command: true), in: .commandPanelSearch) == nil)
    #expect(keymap.action(for: key(kVK_Escape, command: true), in: .workbench) == nil)
    #expect(keymap.action(for: key(kVK_Escape, command: true), in: .settingsWindow) == nil)
    #expect(keymap.action(for: key(kVK_ANSI_Comma, shift: true), in: .playbackStage) == nil)
    #expect(keymap.action(for: key(kVK_ANSI_Period, shift: true), in: .playbackStage) == nil)

    // Q is shared without conflict between Previous Tab and Toggle Subtitles
    #expect(keymap.action(for: key(kVK_ANSI_Q), in: .playbackStage) == .toggleSubtitles)
    #expect(keymap.action(for: key(kVK_ANSI_Q), in: .workbenchRecent) == .previousTab)
    #expect(keymap.action(for: key(kVK_ANSI_Q), in: .taskPanel) == .previousTab)
    #expect(keymap.action(for: key(kVK_ANSI_Q), in: .playbackOverlayCurrent) == .previousTab)
    #expect(keymap.action(for: key(kVK_ANSI_Q), in: .playbackOverlayCuePlaylist) == .previousTab)
    #expect(keymap.action(for: key(kVK_ANSI_Q), in: .playbackOverlayVideoPlaylist) == .previousTab)
    #expect(keymap.action(for: key(kVK_ANSI_Q), in: .playbackOverlayCollage) == .previousTab)
    #expect(keymap.action(for: key(kVK_ANSI_Q), in: .workbench) == nil)
    #expect(keymap.action(for: key(kVK_ANSI_E), in: .workbenchRecent) == .nextTab)
    #expect(keymap.action(for: key(kVK_ANSI_E), in: .taskPanel) == .nextTab)
    #expect(keymap.action(for: key(kVK_ANSI_E), in: .playbackOverlayCollage) == .nextTab)
    #expect(keymap.action(for: key(kVK_ANSI_E), in: .commandPanelRecentExcerpts) == .editExcerptList)

    // S is shared without conflict between Save to Excerpt List and Export Collage; P between Copy Screenshot and Copy Collage; C between Copy Cue Text and Edit Cover
    #expect(keymap.action(for: key(kVK_ANSI_S), in: .playbackOverlayCurrent) == .saveToExcerpt)
    #expect(keymap.action(for: key(kVK_ANSI_S), in: .playbackOverlayCuePlaylist) == .saveToExcerpt)
    #expect(keymap.action(for: key(kVK_ANSI_S), in: .commandPanelSearch) == .saveToExcerpt)
    #expect(keymap.action(for: key(kVK_ANSI_S), in: .playbackOverlayCollage) == .exportCollage)
    #expect(keymap.action(for: key(kVK_ANSI_S), in: .playbackOverlayVideoPlaylist) == nil)
    #expect(keymap.action(for: key(kVK_ANSI_P), in: .playbackStage) == .copyScreenshot)
    #expect(keymap.action(for: key(kVK_ANSI_P), in: .playbackOverlayCollage) == .copyCollage)
    #expect(keymap.action(for: key(kVK_ANSI_C), in: .playbackOverlayCurrent) == .copyCueText)
    #expect(keymap.action(for: key(kVK_ANSI_C), in: .playbackOverlayCuePlaylist) == .copyCueText)
    #expect(keymap.action(for: key(kVK_ANSI_C), in: .playbackOverlayVideoPlaylist) == .editCover)
    #expect(keymap.action(for: key(kVK_ANSI_C), in: .commandPanelRecentVideos) == .editCover)
    #expect(keymap.action(for: key(kVK_ANSI_G), in: .playbackOverlayCurrent) == nil)
    #expect(keymap.action(for: key(kVK_ANSI_G), in: .playbackOverlayCuePlaylist) == .copyCueGroupText)
    #expect(keymap.action(for: key(kVK_ANSI_G), in: .commandPanelSearch) == .copyCueGroupText)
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
    #expect(keymap.action(for: key(kVK_ANSI_C), in: .playbackOverlayCurrent) == .copyCueText)
    #expect(keymap.action(for: key(kVK_ANSI_C), in: .playbackOverlayCuePlaylist) == .copyCueText)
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
    #expect(keymap.action(for: key(kVK_ANSI_S), in: .playbackOverlayCurrent) == nil)
    #expect(keymap.action(for: key(kVK_ANSI_S), in: .playbackOverlayCuePlaylist) == nil)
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
    keymap.reset(.toggleSidebar)

    // Back / Forward overlap Workbench and Settings Window with each other and Workbench shortcuts
    keymap.set(key(kVK_ANSI_B, command: true), for: .navigateBack)
    #expect(keymap.conflicts(for: .navigateBack) == [.toggleSidebar])
    #expect(keymap.conflicts(for: .toggleSidebar) == [.navigateBack])
    #expect(keymap.effectiveKey(for: .navigateBack) == nil)
    #expect(keymap.action(for: key(kVK_ANSI_B, command: true), in: .settingsWindow) == nil)
    keymap.reset(.navigateBack)

    keymap.set(key(kVK_ANSI_LeftBracket, command: true), for: .navigateForward)
    #expect(keymap.conflicts(for: .navigateBack) == [.navigateForward])
    #expect(keymap.conflicts(for: .navigateForward) == [.navigateBack])
    #expect(keymap.action(for: key(kVK_ANSI_LeftBracket, command: true), in: .settingsWindow) == nil)
    keymap.reset(.navigateForward)

    // Playback-only Return to Workbench does not conflict with General Back
    keymap.set(key(kVK_ANSI_LeftBracket, command: true), for: .returnToWorkbench)
    #expect(keymap.conflicts(for: .returnToWorkbench).isEmpty)
    #expect(keymap.conflicts(for: .navigateBack).isEmpty)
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

    // Excluded: pure modifier keys (including right Command)
    for modKey in [
        kVK_Command, kVK_RightCommand, kVK_Shift, kVK_RightShift,
        kVK_Option, kVK_RightOption, kVK_Control, kVK_RightControl,
        kVK_CapsLock, kVK_Function,
    ] {
        #expect(PlaybackShortcutKey.isModifierKey(keyCode: UInt16(modKey)))
        #expect(
            PlaybackShortcutAction.toggleSubtitles.recordedKey(
                keyCode: UInt16(modKey),
                modifierFlags: none
            ) == nil
        )
    }

    // Excluded: exact 9 system and window key combinations (including ⌥⌘Esc)
    for sysKey in [kVK_ANSI_Q, kVK_ANSI_Comma, kVK_ANSI_W, kVK_ANSI_M, kVK_ANSI_H, kVK_ANSI_Grave] {
        #expect(key(sysKey, command: true).isSystemOrWindowKey)
        #expect(
            PlaybackShortcutAction.toggleSubtitles.recordedKey(
                keyCode: UInt16(sysKey),
                modifierFlags: .command
            ) == nil
        )
    }
    #expect(key(kVK_ANSI_H, command: true, option: true).isSystemOrWindowKey)
    #expect(
        PlaybackShortcutAction.toggleSubtitles.recordedKey(
            keyCode: UInt16(kVK_ANSI_H),
            modifierFlags: [.command, .option]
        ) == nil
    )
    #expect(key(kVK_ANSI_F, command: true, control: true).isSystemOrWindowKey)
    #expect(
        PlaybackShortcutAction.toggleSidebar.recordedKey(
            keyCode: UInt16(kVK_ANSI_F),
            modifierFlags: [.control, .command]
        ) == nil
    )
    #expect(key(kVK_Escape, command: true, option: true).isSystemOrWindowKey)
    #expect(
        PlaybackShortcutAction.returnToWorkbench.recordedKey(
            keyCode: UInt16(kVK_Escape),
            modifierFlags: [.option, .command]
        ) == nil
    )

    // Allowed: extra-modifier variants of reserved system/window keys
    #expect(
        PlaybackShortcutAction.toggleSidebar.recordedKey(
            keyCode: UInt16(kVK_ANSI_W),
            modifierFlags: [.command, .shift]
        ) == key(kVK_ANSI_W, command: true, shift: true)
    )
    #expect(
        PlaybackShortcutAction.toggleSidebar.recordedKey(
            keyCode: UInt16(kVK_ANSI_M),
            modifierFlags: [.command, .shift]
        ) == key(kVK_ANSI_M, command: true, shift: true)
    )
    #expect(
        PlaybackShortcutAction.toggleSidebar.recordedKey(
            keyCode: UInt16(kVK_ANSI_W),
            modifierFlags: [.command, .option]
        ) == key(kVK_ANSI_W, command: true, option: true)
    )
    #expect(
        PlaybackShortcutAction.toggleSidebar.recordedKey(
            keyCode: UInt16(kVK_ANSI_Q),
            modifierFlags: [.command, .shift]
        ) == key(kVK_ANSI_Q, command: true, shift: true)
    )
    #expect(
        PlaybackShortcutAction.toggleSidebar.recordedKey(
            keyCode: UInt16(kVK_ANSI_Comma),
            modifierFlags: [.command, .shift]
        ) == key(kVK_ANSI_Comma, command: true, shift: true)
    )
    #expect(
        PlaybackShortcutAction.toggleSidebar.recordedKey(
            keyCode: UInt16(kVK_ANSI_F),
            modifierFlags: [.control, .command, .shift]
        ) == key(kVK_ANSI_F, command: true, control: true, shift: true)
    )
    #expect(
        PlaybackShortcutAction.toggleSidebar.recordedKey(
            keyCode: UInt16(kVK_ANSI_Grave),
            modifierFlags: [.command, .shift]
        ) == key(kVK_ANSI_Grave, command: true, shift: true)
    )
    // Allowed: user-rebound ⌘.
    #expect(
        PlaybackShortcutAction.toggleSidebar.recordedKey(
            keyCode: UInt16(kVK_ANSI_Period),
            modifierFlags: .command
        ) == key(kVK_ANSI_Period, command: true)
    )

    // Excluded: bare Tab, Shift+Tab, bare Esc, Shift+Esc, and reserved ⌥⌘Esc
    #expect(
        PlaybackShortcutAction.playPause.recordedKey(
            keyCode: UInt16(kVK_Tab),
            modifierFlags: none
        ) == nil
    )
    #expect(
        PlaybackShortcutAction.toggleSidebar.recordedKey(
            keyCode: UInt16(kVK_Tab),
            modifierFlags: .shift
        ) == nil
    )
    for escFlags: NSEvent.ModifierFlags in [[], .shift, [.option, .command]] {
        #expect(
            PlaybackShortcutAction.toggleSidebar.recordedKey(
                keyCode: UInt16(kVK_Escape),
                modifierFlags: escFlags
            ) == nil
        )
    }

    // Allowed: non-reserved ⌘ / ⌃ / ⌥ Esc combinations across all groups
    #expect(
        PlaybackShortcutAction.returnToWorkbench.recordedKey(
            keyCode: UInt16(kVK_Escape),
            modifierFlags: .command
        ) == key(kVK_Escape, command: true)
    )
    #expect(
        PlaybackShortcutAction.toggleSidebar.recordedKey(
            keyCode: UInt16(kVK_Escape),
            modifierFlags: .control
        ) == key(kVK_Escape, control: true)
    )
    #expect(
        PlaybackShortcutAction.saveToExcerpt.recordedKey(
            keyCode: UInt16(kVK_Escape),
            modifierFlags: .option
        ) == key(kVK_Escape, option: true)
    )
    #expect(
        PlaybackShortcutAction.navigateBack.recordedKey(
            keyCode: UInt16(kVK_Escape),
            modifierFlags: [.shift, .command]
        ) == key(kVK_Escape, command: true, shift: true)
    )

    // Allowed: Control/Option Tab combinations across all groups
    #expect(
        PlaybackShortcutAction.toggleSidebar.recordedKey(
            keyCode: UInt16(kVK_Tab),
            modifierFlags: .control
        ) == key(kVK_Tab, control: true)
    )
    #expect(
        PlaybackShortcutAction.previousTab.recordedKey(
            keyCode: UInt16(kVK_Tab),
            modifierFlags: [.control, .shift]
        ) == key(kVK_Tab, control: true, shift: true)
    )
    #expect(
        PlaybackShortcutAction.saveToExcerpt.recordedKey(
            keyCode: UInt16(kVK_Tab),
            modifierFlags: .option
        ) == key(kVK_Tab, option: true)
    )
    #expect(key(kVK_Tab, control: true).keycaps == [.text("⌃"), .text("Tab")])
}

@MainActor
@Test
func returnAndArrowsAreReservedOnlyWithoutModifiersOutsidePlayback() {
    for keyCode in [kVK_Return, kVK_ANSI_KeypadEnter, kVK_UpArrow, kVK_LeftArrow] {
        for action in [
            PlaybackShortcutAction.toggleSidebar,
            .navigateBack,
            .navigateForward,
            .openTasks,
            .previousTab,
            .nextTab,
            .openCommandPanel,
            .saveToExcerpt,
            .copyCollage,
            .exportCollage,
        ] {
            #expect(
                action.recordedKey(keyCode: UInt16(keyCode), modifierFlags: [.function, .numericPad, .capsLock])
                    == nil
            )
        }
        #expect(
            PlaybackShortcutAction.returnToWorkbench.recordedKey(
                keyCode: UInt16(keyCode),
                modifierFlags: .function
            ) == key(keyCode)
        )
        #expect(
            PlaybackShortcutAction.playPause.recordedKey(
                keyCode: UInt16(keyCode),
                modifierFlags: .function
            ) == key(keyCode)
        )
    }

    // Modified Return and arrows are allowed in General and Overlay groups
    #expect(
        PlaybackShortcutAction.toggleSidebar.recordedKey(
            keyCode: UInt16(kVK_Return),
            modifierFlags: .command
        ) == key(kVK_Return, command: true)
    )
    #expect(
        PlaybackShortcutAction.openTasks.recordedKey(
            keyCode: UInt16(kVK_LeftArrow),
            modifierFlags: [.option, .numericPad, .function]
        ) == key(kVK_LeftArrow, option: true)
    )
    #expect(
        PlaybackShortcutAction.saveToExcerpt.recordedKey(
            keyCode: UInt16(kVK_RightArrow),
            modifierFlags: [.shift, .numericPad, .function]
        ) == key(kVK_RightArrow, shift: true)
    )
}

@Test
func focusedTextInputReservesBareShiftOptionCommandEditingAndMacControlKeys() {
    // Bare, Shift, Option, Option+Shift keys belong to focused text inputs
    #expect(key(kVK_ANSI_T).isReservedForFocusedTextInput)
    #expect(key(kVK_ANSI_T, shift: true).isReservedForFocusedTextInput)
    #expect(key(kVK_ANSI_T, option: true).isReservedForFocusedTextInput)
    #expect(key(kVK_ANSI_T, option: true, shift: true).isReservedForFocusedTextInput)
    #expect(key(kVK_Delete, option: true).isReservedForFocusedTextInput)
    #expect(key(kVK_ForwardDelete, option: true).isReservedForFocusedTextInput)
    #expect(key(kVK_LeftArrow, option: true).isReservedForFocusedTextInput)
    #expect(key(kVK_RightArrow, option: true, shift: true).isReservedForFocusedTextInput)

    // Standard Command text editing & cursor keys
    for editingCode in [kVK_ANSI_A, kVK_ANSI_C, kVK_ANSI_V, kVK_ANSI_X, kVK_Delete, kVK_ForwardDelete] {
        #expect(key(editingCode, command: true).isReservedForFocusedTextInput)
        #expect(!key(editingCode, command: true, shift: true).isReservedForFocusedTextInput)
    }
    for shiftableCode in [kVK_ANSI_Z, kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow] {
        #expect(key(shiftableCode, command: true).isReservedForFocusedTextInput)
        #expect(key(shiftableCode, command: true, shift: true).isReservedForFocusedTextInput)
    }

    // Native macOS bare Control text editing keys
    for controlCode in [kVK_ANSI_A, kVK_ANSI_E, kVK_ANSI_K, kVK_ANSI_D, kVK_ANSI_H, kVK_ANSI_B, kVK_ANSI_F] {
        #expect(key(controlCode, control: true).isReservedForFocusedTextInput)
        #expect(!key(controlCode, control: true, shift: true).isReservedForFocusedTextInput)
    }

    // Non-editing Command / Control custom shortcuts remain active while search field is focused
    #expect(!key(kVK_ANSI_B, command: true).isReservedForFocusedTextInput)
    #expect(!key(kVK_ANSI_B, command: true, shift: true).isReservedForFocusedTextInput)
    #expect(!key(kVK_Tab, control: true).isReservedForFocusedTextInput)
    #expect(!key(kVK_Tab, control: true, shift: true).isReservedForFocusedTextInput)
    #expect(!key(kVK_ANSI_T, control: true).isReservedForFocusedTextInput)
    #expect(!key(kVK_ANSI_Period, command: true).isReservedForFocusedTextInput)
    #expect(!key(kVK_Return, command: true).isReservedForFocusedTextInput)
}

@Test
func keyRepeatWhitelistIncludesOnlyEightContinuousPlaybackActions() {
    let expectedRepeating: Set<PlaybackShortcutAction> = [
        .seekBackward, .seekForward,
        .previous, .next,
        .volumeUp, .volumeDown,
        .speedDown, .speedUp,
    ]
    let actualRepeating = Set(PlaybackShortcutAction.allCases.filter(\.allowsKeyRepeat))
    #expect(actualRepeating == expectedRepeating)
}

@Test
func monotonicComboActivationRejectsLateOrReaddedModifiersAndAllowsSubsetFallback() {
    let keyOne = UInt16(kVK_ANSI_1)
    var state = ShortcutModifierActivationState()

    // 1. Press 1 first, then add Cmd -> rejected for Cmd+1
    state.noteKeyDown(keyCode: keyOne, modifierFlags: [], isRepeat: false)
    #expect(state.allows(keyCode: keyOne, modifierFlags: [], isRepeat: false))
    state.noteFlagsChanged(modifierFlags: [.command])
    #expect(!state.allows(keyCode: keyOne, modifierFlags: [.command], isRepeat: true))
    state.noteKeyDown(keyCode: keyOne, modifierFlags: [.command], isRepeat: true)
    #expect(!state.allows(keyCode: keyOne, modifierFlags: [.command], isRepeat: true))
    state.noteKeyUp(keyCode: keyOne)

    // 2. Hold Cmd, press 1 -> allowed; release Cmd while holding 1 -> shrinks to []; re-press Cmd -> rejected
    state.noteFlagsChanged(modifierFlags: [.command])
    state.noteKeyDown(keyCode: keyOne, modifierFlags: [.command], isRepeat: false)
    #expect(state.allows(keyCode: keyOne, modifierFlags: [.command], isRepeat: false))
    #expect(state.allows(keyCode: keyOne, modifierFlags: [.command], isRepeat: true))

    state.noteFlagsChanged(modifierFlags: [])
    #expect(state.allows(keyCode: keyOne, modifierFlags: [], isRepeat: true))
    #expect(!state.allows(keyCode: keyOne, modifierFlags: [.command], isRepeat: true))

    state.noteFlagsChanged(modifierFlags: [.command])
    #expect(!state.allows(keyCode: keyOne, modifierFlags: [.command], isRepeat: true))

    // Releasing 1 and pressing it again while holding Cmd restores eligibility
    state.noteKeyUp(keyCode: keyOne)
    state.noteKeyDown(keyCode: keyOne, modifierFlags: [.command], isRepeat: false)
    #expect(state.allows(keyCode: keyOne, modifierFlags: [.command], isRepeat: false))

    // 3. Multi-modifier monotonic shrink: Shift+Cmd+1 -> release Shift -> Cmd+1 allowed, re-adding Shift rejected
    state.reset()
    state.noteKeyDown(keyCode: keyOne, modifierFlags: [.shift, .command, .capsLock], isRepeat: false)
    #expect(state.allows(keyCode: keyOne, modifierFlags: [.shift, .command], isRepeat: true))
    state.noteFlagsChanged(modifierFlags: [.command])
    #expect(state.allows(keyCode: keyOne, modifierFlags: [.command], isRepeat: true))
    #expect(!state.allows(keyCode: keyOne, modifierFlags: [.shift, .command], isRepeat: true))
    state.noteFlagsChanged(modifierFlags: [.shift, .command])
    #expect(!state.allows(keyCode: keyOne, modifierFlags: [.shift, .command], isRepeat: true))

    // 4. Focus loss clears tracked keys; stray repeat never activates a combo
    state.reset()
    #expect(!state.allows(keyCode: keyOne, modifierFlags: [.command], isRepeat: true))
}

@MainActor
@Test
func shortcutRecorderLiveModifierPreviewTracksOrderReservedKeysAndCancel() {
    let recorder = PlaybackShortcutRecorder()
    var recorded: [PlaybackShortcutKey] = []

    // Entering recording while modifiers are already held immediately previews them
    recorder.start(
        .toggleSidebar,
        anchor: MenuAnchorHandle(),
        initialModifierFlags: [.command, .shift, .capsLock]
    ) { recorded.append($0) }
    #expect(recorder.isRecording)
    #expect(recorder.recordingAction == .toggleSidebar)
    #expect(recorder.previewKeycaps == [.text("⇧"), .text("⌘")])

    // Switching to another shortcut field while holding a modifier updates initial preview immediately
    recorder.start(
        .openTasks,
        anchor: MenuAnchorHandle(),
        initialModifierFlags: [.option, .function]
    ) { recorded.append($0) }
    #expect(recorder.recordingAction == .openTasks)
    #expect(recorder.previewKeycaps == [.text("⌥")])

    // Starting without a mounted window defaults deterministically to empty preview
    recorder.start(.toggleSidebar, anchor: MenuAnchorHandle()) { recorded.append($0) }
    #expect(recorder.isRecording)
    #expect(recorder.previewKeycaps.isEmpty)

    // Progressive modifier press renders in standard Apple order: ⌃ ⌥ ⇧ ⌘
    recorder.updatePreviewModifiers([.command, .capsLock])
    #expect(recorder.previewKeycaps == [.text("⌘")])
    recorder.updatePreviewModifiers([.command, .shift])
    #expect(recorder.previewKeycaps == [.text("⇧"), .text("⌘")])
    recorder.updatePreviewModifiers([.command, .shift, .option, .control, .function])
    #expect(recorder.previewKeycaps == [.text("⌃"), .text("⌥"), .text("⇧"), .text("⌘")])

    // Pressing reserved ⌘Q, ⌘`, ⌥⌘Esc, or Shift+Esc is silently ignored and preserves modifier preview
    recorder.updatePreviewModifiers([.command])
    #expect(recorder.handleKeyInput(keyCode: UInt16(kVK_ANSI_Q), modifierFlags: [.command]))
    #expect(recorder.handleKeyInput(keyCode: UInt16(kVK_ANSI_Grave), modifierFlags: [.command]))
    #expect(recorder.isRecording)
    #expect(recorded.isEmpty)
    #expect(recorder.previewKeycaps == [.text("⌘")])

    #expect(recorder.handleKeyInput(keyCode: UInt16(kVK_Escape), modifierFlags: [.option, .command]))
    #expect(recorder.isRecording)
    #expect(recorded.isEmpty)
    #expect(recorder.previewKeycaps == [.text("⌥"), .text("⌘")])

    #expect(recorder.handleKeyInput(keyCode: UInt16(kVK_Escape), modifierFlags: [.shift]))
    #expect(recorder.isRecording)
    #expect(recorded.isEmpty)
    #expect(recorder.previewKeycaps == [.text("⇧")])

    // Releasing all modifiers returns to placeholder state
    recorder.updatePreviewModifiers([])
    #expect(recorder.previewKeycaps.isEmpty)

    // Bare Esc cancels recording and clears preview
    recorder.updatePreviewModifiers([.option])
    #expect(recorder.handleKeyInput(keyCode: UInt16(kVK_Escape), modifierFlags: []))
    #expect(!recorder.isRecording)
    #expect(recorder.previewKeycaps.isEmpty)
    #expect(recorded.isEmpty)

    // Recording valid ⌘Esc writes shortcut, stops recording, and clears preview
    recorder.start(.returnToWorkbench, anchor: MenuAnchorHandle()) { recorded.append($0) }
    recorder.updatePreviewModifiers([.command])
    #expect(recorder.previewKeycaps == [.text("⌘")])
    #expect(recorder.handleKeyInput(keyCode: UInt16(kVK_Escape), modifierFlags: [.command]))
    #expect(!recorder.isRecording)
    #expect(recorder.previewKeycaps.isEmpty)
    #expect(recorded == [key(kVK_Escape, command: true)])

    // Recording valid Ctrl+Tab writes shortcut, stops recording, and clears preview
    recorded.removeAll()
    recorder.start(.openTasks, anchor: MenuAnchorHandle()) { recorded.append($0) }
    recorder.updatePreviewModifiers([.control])
    #expect(recorder.previewKeycaps == [.text("⌃")])
    #expect(recorder.handleKeyInput(keyCode: UInt16(kVK_Tab), modifierFlags: [.control]))
    #expect(!recorder.isRecording)
    #expect(recorder.previewKeycaps.isEmpty)
    #expect(recorded == [key(kVK_Tab, control: true)])
}

@MainActor
@Test
func shortcutKeycapsDrawShiftAndTheReturnIcon() {
    #expect(key(kVK_Return).keycaps == [.returnKey])
    #expect(key(kVK_Escape, command: true).keycaps == [.text("⌘"), .text("Esc")])
    #expect(key(kVK_Escape, command: true, shift: true).keycaps == [.text("⇧"), .text("⌘"), .text("Esc")])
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

@MainActor
@Test
func shortcutGroupOrderingAndExactCrossSurfaceConflictsMatchSpec() throws {
    let generalActions = PlaybackShortcutAction.allCases.filter { $0.group == .general }
    #expect(generalActions == [.toggleSidebar, .navigateBack, .navigateForward, .openTasks, .previousTab, .nextTab])

    let playbackActions = PlaybackShortcutAction.allCases.filter { $0.group == .playback }
    #expect(playbackActions.firstIndex(of: .toggleMute)! < playbackActions.firstIndex(of: .togglePlaybackSpeed)!)
    #expect(playbackActions.firstIndex(of: .togglePlaybackSpeed)! < playbackActions.firstIndex(of: .speedUp)!)
    #expect(playbackActions.firstIndex(of: .speedUp)! < playbackActions.firstIndex(of: .speedDown)!)
    #expect(playbackActions.last == .returnToWorkbench)

    let overlayActions = PlaybackShortcutAction.allCases.filter { $0.group == .overlay }
    #expect(overlayActions.first == .openCommandPanel)
    #expect(overlayActions.count == 17)
    let saveToExcerptIndex = try #require(overlayActions.firstIndex(of: .saveToExcerpt))
    #expect(overlayActions[saveToExcerptIndex + 1] == .quickSaveToExcerpt)
    #expect(overlayActions[saveToExcerptIndex + 2] == .openMoreMenu)
    let copyDeepLinkIndex = try #require(overlayActions.firstIndex(of: .copyDeepLink))
    #expect(overlayActions[copyDeepLinkIndex + 1] == .copyCueGroupDeepLink)
    for action in overlayActions {
        #expect(!action.allowsKeyRepeat, "\(action)")
    }

    var keymap = PlaybackShortcutKeymap.defaults
    #expect(keymap.effectiveKey(for: .copyCueGroupDeepLink) == key(kVK_ANSI_D))
    #expect(keymap.effectiveKey(for: .next) == key(kVK_ANSI_D))
    #expect(keymap.conflicts(for: .copyCueGroupDeepLink).isEmpty)
    #expect(keymap.conflicts(for: .next).isEmpty)
    #expect(PlaybackShortcutAction.copyCueGroupDeepLink.surfaces == [.playbackOverlayCuePlaylist, .commandPanelSearch])

    // Rebinding Copy Cue Group Deep Link to X conflicts bidirectionally with Copy Cue Deep Link.
    keymap.set(key(kVK_ANSI_X), for: .copyCueGroupDeepLink)
    #expect(keymap.conflicts(for: .copyCueGroupDeepLink) == [.copyDeepLink])
    #expect(keymap.conflicts(for: .copyDeepLink) == [.copyCueGroupDeepLink])
    #expect(keymap.effectiveKey(for: .copyCueGroupDeepLink) == nil)
    #expect(keymap.effectiveKey(for: .copyDeepLink) == nil)
    keymap.reset(.copyCueGroupDeepLink)
    #expect(keymap.conflicts(for: .copyDeepLink).isEmpty)
    #expect(keymap.effectiveKey(for: .copyCueGroupDeepLink) == key(kVK_ANSI_D))

    // Edit Cover -> I conflicts bidirectionally with Get Info on Video surfaces
    keymap.set(key(kVK_ANSI_I), for: .editCover)
    #expect(keymap.conflicts(for: .editCover) == [.getInfo])
    #expect(keymap.conflicts(for: .getInfo) == [.editCover])
    #expect(keymap.effectiveKey(for: .editCover) == nil)
    #expect(keymap.effectiveKey(for: .getInfo) == nil)
    keymap.reset(.editCover)
    #expect(keymap.conflicts(for: .getInfo).isEmpty)
    #expect(keymap.effectiveKey(for: .editCover) == key(kVK_ANSI_C))

    // Edit Excerpt List -> K conflicts bidirectionally with Open Command Panel
    keymap.set(key(kVK_ANSI_K), for: .editExcerptList)
    #expect(keymap.conflicts(for: .editExcerptList) == [.openCommandPanel])
    #expect(keymap.conflicts(for: .openCommandPanel) == [.editExcerptList])
    #expect(keymap.effectiveKey(for: .editExcerptList) == nil)
    #expect(keymap.effectiveKey(for: .openCommandPanel) == nil)
    keymap.reset(.editExcerptList)
    #expect(keymap.conflicts(for: .openCommandPanel).isEmpty)

    // Copy Cue Group Text & Copy Cue Group Deep Link share Cue Playlist & Search Results, never Current.
    #expect(PlaybackShortcutAction.copyCueGroupText.surfaces == [.playbackOverlayCuePlaylist, .commandPanelSearch])
    #expect(PlaybackShortcutAction.copyCueGroupDeepLink.surfaces == [.playbackOverlayCuePlaylist, .commandPanelSearch])
    #expect(PlaybackShortcutAction.openMoreMenu.surfaces == .allMoreMenuSurfaces)
    #expect(PlaybackShortcutAction.revealInFinder.surfaces == [.allCueSurfaces, .allVideoSurfaces])

    // Persisted legacy rawValue "copyDeepLink" override survives relaunch under renamed Copy Cue Deep Link.
    let suiteName = "CueSeekerLegacyCopyDeepLinkOverride-\(UUID().uuidString)"
    let legacyDefaults = UserDefaults.temporary(suiteName: suiteName)!
    defer { legacyDefaults.removePersistentDomainAndPlist(forName: suiteName) }
    let encodedOverride = try JSONEncoder().encode([
        "copyDeepLink": PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_L))
    ])
    legacyDefaults.set(encodedOverride, forKey: "playbackShortcutOverrides")
    let restored = PlaybackShortcutStore(userDefaults: legacyDefaults)
    #expect(restored.keymap.effectiveKey(for: .copyDeepLink) == key(kVK_ANSI_L))
    #expect(restored.keymap.effectiveKey(for: .copyCueGroupDeepLink) == key(kVK_ANSI_D))
}

@MainActor
@Test
func quickSaveToExcerptDefaultsEmptyPersistsClearsAndOnlyConflictsOnPlaybackStage() throws {
    let suiteName = "CueSeekerQuickSaveShortcutTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
    }

    // Default state: nil key, default == true, playbackStage-only, no repeat, no hold freeze.
    #expect(PlaybackShortcutAction.quickSaveToExcerpt.group == .overlay)
    #expect(PlaybackShortcutAction.quickSaveToExcerpt.surfaces == .playbackStage)
    #expect(PlaybackShortcutAction.quickSaveToExcerpt.defaultKey == nil)
    #expect(!PlaybackShortcutAction.quickSaveToExcerpt.allowsKeyRepeat)
    #expect(!PlaybackShortcutAction.quickSaveToExcerpt.supportsPlaybackHoldFreeze)

    let store = PlaybackShortcutStore(userDefaults: userDefaults)
    #expect(store.keymap.key(for: .quickSaveToExcerpt) == nil)
    #expect(store.keymap.effectiveKey(for: .quickSaveToExcerpt) == nil)
    #expect(store.keymap.isDefault(.quickSaveToExcerpt))
    #expect(store.keymap.overrides.isEmpty)
    #expect(store.keymap.conflicts(for: .quickSaveToExcerpt).isEmpty)

    // Binding S conflicts neither with Save to Excerpt List nor Export Collage, and survives relaunch.
    store.set(key(kVK_ANSI_S), for: .quickSaveToExcerpt)
    #expect(!store.keymap.isDefault(.quickSaveToExcerpt))
    #expect(store.keymap.key(for: .quickSaveToExcerpt) == key(kVK_ANSI_S))
    #expect(store.keymap.effectiveKey(for: .quickSaveToExcerpt) == key(kVK_ANSI_S))
    #expect(store.keymap.conflicts(for: .quickSaveToExcerpt).isEmpty)
    #expect(store.keymap.conflicts(for: .saveToExcerpt).isEmpty)
    #expect(store.keymap.conflicts(for: .exportCollage).isEmpty)
    #expect(store.keymap.action(for: key(kVK_ANSI_S), in: .playbackStage) == .quickSaveToExcerpt)
    #expect(store.keymap.action(for: key(kVK_ANSI_S), in: .playbackOverlayCurrent) == .saveToExcerpt)
    #expect(store.keymap.action(for: key(kVK_ANSI_S), in: .playbackOverlayCuePlaylist) == .saveToExcerpt)
    #expect(store.keymap.action(for: key(kVK_ANSI_S), in: .commandPanelSearch) == .saveToExcerpt)
    #expect(store.keymap.action(for: key(kVK_ANSI_S), in: .playbackOverlayCollage) == .exportCollage)

    let relaunched = PlaybackShortcutStore(userDefaults: userDefaults)
    #expect(relaunched.keymap.key(for: .quickSaveToExcerpt) == key(kVK_ANSI_S))
    #expect(!relaunched.keymap.isDefault(.quickSaveToExcerpt))

    // Binding playback-stage keys (F, K, T) triggers bidirectional conflict and disables both sides.
    for (conflictKey, conflictAction) in [
        (key(kVK_ANSI_F), PlaybackShortcutAction.toggleFullscreen),
        (key(kVK_ANSI_K), PlaybackShortcutAction.openCommandPanel),
        (key(kVK_ANSI_T), PlaybackShortcutAction.openTasks),
    ] {
        relaunched.set(conflictKey, for: .quickSaveToExcerpt)
        #expect(relaunched.keymap.conflicts(for: .quickSaveToExcerpt) == [conflictAction])
        #expect(relaunched.keymap.conflicts(for: conflictAction) == [.quickSaveToExcerpt])
        #expect(relaunched.keymap.effectiveKey(for: .quickSaveToExcerpt) == nil)
        #expect(relaunched.keymap.effectiveKey(for: conflictAction) == nil)
        #expect(relaunched.keymap.action(for: conflictKey, in: .playbackStage) == nil)
    }

    // Clearing via set(nil) returns to default empty state and removes override persistence.
    relaunched.set(nil, for: .quickSaveToExcerpt)
    #expect(relaunched.keymap.key(for: .quickSaveToExcerpt) == nil)
    #expect(relaunched.keymap.isDefault(.quickSaveToExcerpt))
    #expect(relaunched.keymap.overrides.isEmpty)
    #expect(userDefaults.object(forKey: "playbackShortcutOverrides") == nil)

    // Restore Default via reset also removes override persistence.
    relaunched.set(key(kVK_ANSI_S), for: .quickSaveToExcerpt)
    #expect(userDefaults.object(forKey: "playbackShortcutOverrides") != nil)
    relaunched.reset(.quickSaveToExcerpt)
    #expect(relaunched.keymap.key(for: .quickSaveToExcerpt) == nil)
    #expect(relaunched.keymap.isDefault(.quickSaveToExcerpt))
    #expect(relaunched.keymap.overrides.isEmpty)
    #expect(userDefaults.object(forKey: "playbackShortcutOverrides") == nil)

    // Explicit null entry in persisted overrides normalizes back to default empty state.
    let explicitNullOverrides = try JSONEncoder().encode(["quickSaveToExcerpt": nil as PlaybackShortcutKey?])
    userDefaults.set(explicitNullOverrides, forKey: "playbackShortcutOverrides")
    let normalized = PlaybackShortcutStore(userDefaults: userDefaults)
    #expect(normalized.keymap.key(for: .quickSaveToExcerpt) == nil)
    #expect(normalized.keymap.isDefault(.quickSaveToExcerpt))
    #expect(normalized.keymap.overrides.isEmpty)

    // Playback-stage-only surfaces permit bare Return/arrows while still excluding reserved keys.
    #expect(
        PlaybackShortcutAction.quickSaveToExcerpt.recordedKey(
            keyCode: UInt16(kVK_Return),
            modifierFlags: []
        ) == key(kVK_Return)
    )
    #expect(
        PlaybackShortcutAction.quickSaveToExcerpt.recordedKey(
            keyCode: UInt16(kVK_ANSI_W),
            modifierFlags: .command
        ) == nil
    )
}
}
