import AppKit
import Carbon.HIToolbox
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
        controllerHoldInput: ControllerInput? = nil
    ) -> Bool {
        let isPlaybackInterfaceVisible = currentPlaybackVideoPath != nil
            || playback.playbackFullscreenManager.isFullscreen

        guard isPlaybackInterfaceVisible, !hasOpenMainWindowModalDialog else {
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
        let flags = PlaybackShortcutKey.normalizedModifiers(modifierFlags)
        let shortcutKey = PlaybackShortcutKey(keyCode: keyCode, modifierFlags: flags)

        // Plain `Cmd + C` prioritizes copying an active static or cue-reel
        // text selection (or focused editor) before any custom `⌘C` binding.
        if flags == .command,
           keyCode == UInt16(kVK_ANSI_C),
           textInputState.isEditableFocused || CueSeekerWindow.canCopyTextSelection(in: window)
        {
            return false
        }

        if interfaceLayers.menuGate.handleKeyDown(
            keyCode: keyCode,
            modifierFlags: flags,
            isRepeat: isRepeat
        ) {
            return true
        }
        guard !interfaceLayers.menuGate.hasBlockingOpenMenu else {
            return false
        }

        if reconcilesAccessibilityFocus {
            playback.reconcileAccessibilityFocus()
        }

        if shortcuts.effectiveKey(for: .openCommandPanel) == shortcutKey,
           !textInputState.isEditableFocused,
           !(playback.commandPanelPresentation != nil
               && workbenchAccessibility.isScopedNodeFocused(
                   AccessibilityNodeID.commandPanelSearchField,
                   in: .commandPanel(.root)
               ))
        {
            guard !isRepeat || PlaybackShortcutAction.openCommandPanel.allowsKeyRepeat else {
                return true
            }
            _ = presentPlaybackCommandPanel()
            playback.reconcileAccessibilityFocus()
            return true
        }

        if let commandPanel = playback.commandPanelPresentation {
            let commandPanelSurface: PlaybackShortcutSurface? = switch commandPanel.page {
            case .root:
                nil
            case .searchResults:
                .commandPanelSearch
            case .recentVideos:
                .commandPanelRecentVideos
            case .recentExcerpts:
                .commandPanelRecentExcerpts
            }
            let secondaryShortcut = commandPanelSurface.flatMap {
                shortcuts.action(for: shortcutKey, in: $0)
            }
            return playback.handlePlaybackCommandPanelKeyDown(
                commandPanel,
                keyCode: keyCode,
                modifierFlags: flags,
                isRepeat: isRepeat,
                textInputState: textInputState,
                secondaryShortcut: secondaryShortcut
            )
        }

        if let subtitleFocusSession = playback.subtitleFocusSession,
           subtitleFocusSession.selectedModule == .collage {
            return playback.handlePlaybackCollageKeyDown(
                subtitleFocusSession,
                keyCode: keyCode,
                modifierFlags: flags,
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
                modifierFlags: flags,
                isRepeat: isRepeat,
                textInputState: textInputState,
                shortcutKey: shortcutKey,
                shortcuts: shortcuts
            )
        }

        return playback.handlePlaybackStageKeyDown(
            viewModel: viewModel,
            keyCode: keyCode,
            modifierFlags: flags,
            isRepeat: isRepeat,
            textInputState: textInputState,
            shortcutKey: shortcutKey,
            shortcuts: shortcuts,
            controllerHoldInput: controllerHoldInput
        )
    }

    func beginOrContinuePlaybackHoldFreeze(controllerInput: ControllerInput?) {
        let source: PlaybackHoldSource = controllerInput?.playbackHoldControllerInput
            .map { .controller($0) } ?? .keyboard
        _ = playback.performControlEvent(.beginHoldFreeze(source))
    }

    func handleMainWindowKeyboardHoldStateChanged(
        activationState: ShortcutModifierActivationState,
        modifierFlags: NSEvent.ModifierFlags
    ) {
        guard playback.controlState.activeSuppressions.contains(.holdKeyboard),
              !activationState.hasActivePlaybackHoldFreezeKey(
                  modifierFlags: modifierFlags,
                  shortcuts: settings.playbackShortcuts.keymap
              )
        else { return }
        _ = playback.performControlEvent(
            .endHoldFreeze(.keyboard, context: playback.currentPlaybackControlContext())
        )
    }

    func handleGlobalControllerInputReleased(_ input: ControllerInput) {
        guard let holdInput = input.playbackHoldControllerInput else { return }
        _ = playback.performControlEvent(
            .endHoldFreeze(.controller(holdInput), context: playback.currentPlaybackControlContext())
        )
    }

    func handleGlobalControllerDisconnected() {
        _ = playback.performControlEvent(
            .endHoldFreeze(.allControllers, context: playback.currentPlaybackControlContext())
        )
    }

    func endPlaybackHoldFreezeSession() {
        _ = playback.performControlEvent(
            .endHoldFreeze(.allHoldFreeze, context: playback.currentPlaybackControlContext())
        )
    }
}
