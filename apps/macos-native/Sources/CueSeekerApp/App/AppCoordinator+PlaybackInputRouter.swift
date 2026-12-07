import AppKit
import Foundation
import CueSeekerCore
import CueSeekerPlayback

@MainActor
extension AppCoordinator {
    @discardableResult
    func handlePlaybackKeyDown(
        keyCode: UInt16,
        modifierFlagsRawValue: UInt,
        isRepeat: Bool = false,
        reconcilesAccessibilityFocus: Bool = true,
        window: NSWindow? = nil
    ) -> Bool {
        handlePlaybackKeyDown(
            keyCode: keyCode,
            modifierFlagsRawValue: modifierFlagsRawValue,
            isRepeat: isRepeat,
            textInputState: PlaybackKeyboardTextInputState(
                isEditableFocused: CueSeekerWindow.isEditableTextInputFocused(in: window),
                hasMarkedText: CueSeekerWindow.hasMarkedTextInFocusedEditor(in: window)
            ),
            reconcilesAccessibilityFocus: reconcilesAccessibilityFocus,
            window: window
        )
    }

    /// Applies whatever the speed-menu highlight sits on, so Enter and a click
    /// commit through one path.
    ///
    /// Rebindable keys are read from `shortcuts`, the user's keymap unless the
    /// caller passes another: a game controller presses the default keys.
    @discardableResult
    func handlePlaybackKeyDown(
        keyCode: UInt16,
        modifierFlagsRawValue: UInt,
        isRepeat: Bool = false,
        textInputState: PlaybackKeyboardTextInputState,
        shortcuts: PlaybackShortcutKeymap? = nil,
        reconcilesAccessibilityFocus: Bool = true,
        window: NSWindow? = nil,
        seekForwardHoldSource: PlaybackSeekForwardHoldSource? = nil
    ) -> Bool {
        let isPlaybackInterfaceVisible = currentPlaybackVideoPath != nil
            || playback.playbackFullscreenManager.isFullscreen

        guard isPlaybackInterfaceVisible else {
            return false
        }

        guard currentPlaybackVideoPath != nil,
              let viewModel = playback.playbackViewModel
        else {
            return false
        }

        CueSeekerWindow.dropCoveredFirstResponderIfNeeded()

        let modifierFlags = NSEvent.ModifierFlags(
            rawValue: modifierFlagsRawValue
        )
        let shortcuts = shortcuts ?? settings.playbackShortcuts.keymap
        let flags = modifierFlags.intersection(.deviceIndependentFlagsMask)
        let shortcutKey = PlaybackShortcutKey(
            keyCode: keyCode,
            command: flags.contains(.command),
            option: flags.contains(.option),
            control: flags.contains(.control),
            shift: flags.contains(.shift)
        )

        if interfaceLayers.menuGate.handleKeyDown(
            keyCode: keyCode,
            modifierFlags: modifierFlags,
            isRepeat: isRepeat
        ) {
            return true
        }

        // Plain `Cmd + C` prioritizes copying an active static or cue-reel
        // text selection (or focused editor) before any custom `⌘C` binding.
        let commandCopyModifiers: NSEvent.ModifierFlags = [
            .command,
            .option,
            .control,
            .shift,
        ]
        if flags.intersection(commandCopyModifiers) == .command,
           keyCode == 8,
           textInputState.isEditableFocused || CueSeekerWindow.canCopyTextSelection(in: window)
        {
            return false
        }

        if reconcilesAccessibilityFocus {
            playback.reconcileAccessibilityFocus()
        }

        if let commandPanel = playback.commandPanelPresentation {
            if shortcuts.effectiveKey(for: .openCommandPanel) == shortcutKey,
               !textInputState.isEditableFocused,
               !workbenchAccessibility.isScopedNodeFocused(
                   AccessibilityNodeID.commandPanelSearchField,
                   in: .commandPanel(.root)
               ) {
                if !isRepeat {
                    _ = presentPlaybackCommandPanel()
                    playback.reconcileAccessibilityFocus()
                }
                return true
            }
            let cueShortcutAction: PlaybackSubtitleFocusAction? = shortcuts
                .action(for: shortcutKey, in: .commandPanelSearch)
                .flatMap(PlaybackStore.cueAction(for:))
            return playback.handlePlaybackCommandPanelKeyDown(
                commandPanel,
                keyCode: keyCode,
                modifierFlags: modifierFlags,
                isRepeat: isRepeat,
                textInputState: textInputState,
                cueShortcutAction: cueShortcutAction
            )
        }

        if shortcuts.effectiveKey(for: .openCommandPanel) == shortcutKey,
           !textInputState.isEditableFocused {
            if !isRepeat {
                _ = presentPlaybackCommandPanel()
                playback.reconcileAccessibilityFocus()
            }
            return true
        }

        if let subtitleFocusSession = playback.subtitleFocusSession,
           subtitleFocusSession.selectedModule == .collage {
            return playback.handlePlaybackCollageKeyDown(
                subtitleFocusSession,
                keyCode: keyCode,
                modifierFlags: modifierFlags,
                isRepeat: isRepeat,
                textInputState: textInputState,
                shortcutKey: shortcutKey,
                shortcuts: shortcuts
            )
        }

        if let subtitleFocusSession = playback.subtitleFocusSession {
            return playback.handlePlaybackSubtitleFocusKeyDown(
                subtitleFocusSession,
                keyCode: keyCode,
                modifierFlags: modifierFlags,
                isRepeat: isRepeat,
                textInputState: textInputState,
                shortcutKey: shortcutKey,
                shortcuts: shortcuts
            )
        }

        return playback.handlePlaybackStageKeyDown(
            viewModel: viewModel,
            keyCode: keyCode,
            modifierFlags: modifierFlags,
            isRepeat: isRepeat,
            textInputState: textInputState,
            shortcutKey: shortcutKey,
            shortcuts: shortcuts,
            seekForwardHoldSource: seekForwardHoldSource
        )
    }

    func beginPlaybackSeekForwardHold(source: PlaybackSeekForwardHoldSource) {
        playback.activeSeekForwardHoldSource = source
    }

    func cancelPlaybackSeekForwardHold() {
        playback.activeSeekForwardHoldSource = nil
        playback.pendingAutoPlayNextVideoAfterSeekForwardReleasePath = nil
    }

    func handleMainWindowKeyUp(keyCode: UInt16) {
        handlePlaybackSeekForwardInputReleased(source: .keyboard(keyCode: keyCode))
    }

    func handleGlobalControllerInputReleased(_ input: ControllerInput) {
        guard case .direction(.right, let directionSource, _) = input else {
            return
        }
        let holdSource: PlaybackSeekForwardHoldSource = directionSource == .directionalPad
            ? .controllerDirectionalPad
            : .controllerLeftThumbstick
        handlePlaybackSeekForwardInputReleased(source: holdSource)
    }

    func handlePlaybackSeekForwardInputReleased(source: PlaybackSeekForwardHoldSource?) {
        if let source, playback.activeSeekForwardHoldSource != source {
            return
        }
        playback.activeSeekForwardHoldSource = nil
        guard let finishedVideoPath = playback.pendingAutoPlayNextVideoAfterSeekForwardReleasePath else {
            return
        }
        playback.pendingAutoPlayNextVideoAfterSeekForwardReleasePath = nil
        guard case .library(let activeVideoPath) = activePlaybackSource,
              activeVideoPath == finishedVideoPath,
              library.selectedLibraryVideo?.videoPath == activeVideoPath,
              playback.playbackStatus != .loadFailed,
              playback.playbackStatus != .opening,
              playback.commandPanelPresentation == nil,
              playback.subtitleFocusSession == nil
        else {
            return
        }
        guard settings.autoPlayNextVideoEnabled else {
            return
        }
        if currentPlaybackItemLeftLibrary {
            openFirstAvailablePlaybackItem(direction: .next)
            return
        }
        guard let nextVideo = libraryAdjacentVideo(offset: 1) else {
            return
        }
        playback.playbackViewModel?.clearFeedback()
        openLibraryVideo(
            nextVideo,
            savesCurrentPlaybackHistory: false
        )
    }
}
