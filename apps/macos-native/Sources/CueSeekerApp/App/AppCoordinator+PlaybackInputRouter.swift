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
        let flags = PlaybackShortcutKey.normalizedModifiers(modifierFlags)
        let shortcutKey = PlaybackShortcutKey(keyCode: keyCode, modifierFlags: flags)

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

        if let openFooterMenuSurface = activeOpenPlaybackFooterMenuSurface() {
            if handleOpenPlaybackFooterMenuKey(
                shortcutKey,
                surface: openFooterMenuSurface,
                isRepeat: isRepeat,
                shortcuts: shortcuts,
                dismiss: { [weak self] in
                    self?.playback.closeFooterMenus(on: openFooterMenuSurface)
                }
            ) {
                return true
            }
            if keyCode == 53, flags.isEmpty {
                if !isRepeat {
                    playback.closeFooterMenus(on: openFooterMenuSurface)
                    playback.reconcileAccessibilityFocus()
                }
                return true
            }
            return !MenuInputBarrier.passesKey(isShortcut: flags.contains(.command))
        }

        // Plain `Cmd + C` prioritizes copying an active static or cue-reel
        // text selection (or focused editor) before any custom `⌘C` binding.
        if flags == .command,
           keyCode == UInt16(kVK_ANSI_C),
           textInputState.isEditableFocused || CueSeekerWindow.canCopyTextSelection(in: window)
        {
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

    private func activeOpenPlaybackFooterMenuSurface() -> PlaybackCueFooterSurface? {
        if playback.commandPanelPresentation != nil {
            if playback.footerMoreMenu?.surface == .commandPanel
                || playback.excerptDestinationMenu?.surface == .commandPanel
            {
                return .commandPanel
            }
            return nil
        }
        if playback.subtitleFocusSession != nil {
            if playback.footerMoreMenu?.surface == .playbackOverlay
                || playback.excerptDestinationMenu?.surface == .playbackOverlay
            {
                return .playbackOverlay
            }
        }
        return nil
    }

    func beginOrContinuePlaybackHoldFreeze(controllerInput: ControllerInput?) {
        let isNewSession = playback.holdFreezeSession == nil
        let wasPlaying = playback.playbackViewModel?.isPlaying == true
        var session = playback.holdFreezeSession ?? PlaybackHoldFreezeSession(wasPlaying: wasPlaying)
        if let controllerInput {
            session.heldControllerInputs.insert(controllerInput)
        } else {
            session.includesKeyboard = true
        }
        playback.holdFreezeSession = session
        guard isNewSession else { return }

        playback.cancelAutoSwitchCueSequenceTask()
        playback.clearCueSubtitlePresentationHold()
        playback.playbackViewModel?.setFeedbackAutoHideSuspended(true)
        if wasPlaying {
            try? playback.player?.setPaused(true)
            playback.playbackViewModel?.isPlaying = false
            if hasPlaybackSelection, playback.playbackStatus == .playing {
                playback.playbackStatus = .paused
            }
        }
    }

    func handleMainWindowKeyboardHoldStateChanged(
        activationState: ShortcutModifierActivationState,
        modifierFlags: NSEvent.ModifierFlags
    ) {
        guard var session = playback.holdFreezeSession,
              session.includesKeyboard,
              !activationState.hasActivePlaybackHoldFreezeKey(
                  modifierFlags: modifierFlags,
                  shortcuts: settings.playbackShortcuts.keymap
              )
        else { return }
        session.includesKeyboard = false
        playback.holdFreezeSession = session
        if session.heldControllerInputs.isEmpty { endPlaybackHoldFreezeSession() }
    }

    func handleGlobalControllerInputReleased(_ input: ControllerInput) {
        guard let holdInput = input.playbackHoldFreezeInput,
              var session = playback.holdFreezeSession,
              session.heldControllerInputs.remove(holdInput) != nil
        else { return }
        playback.holdFreezeSession = session
        if !session.includesKeyboard && session.heldControllerInputs.isEmpty {
            endPlaybackHoldFreezeSession()
        }
    }

    func handleGlobalControllerDisconnected() {
        guard var session = playback.holdFreezeSession, !session.heldControllerInputs.isEmpty else { return }
        session.heldControllerInputs.removeAll()
        playback.holdFreezeSession = session
        if !session.includesKeyboard { endPlaybackHoldFreezeSession() }
    }

    func consumePlaybackHoldFreezeForModalPresentation() -> Bool {
        guard let session = playback.holdFreezeSession else {
            return playback.playbackViewModel?.isPlaying == true
        }
        playback.cancelHoldFreezeSession()
        guard session.hasSwitchedItem || session.wasPlaying else { return false }
        guard let viewModel = playback.playbackViewModel,
              !viewModel.isOpeningNewVideo,
              isCurrentPlaybackAtVideoEnd()
        else { return true }
        if case .library(let videoPath) = activePlaybackSource,
           library.selectedLibraryVideo?.videoPath == videoPath,
           !currentPlaybackItemLeftLibrary {
            persistNaturallyCompletedLibraryPlayback(videoPath: videoPath, preservesPendingPresentation: true)
        }
        return resolvedPlaybackResumeAction() == .playNextVideo
    }

    func endPlaybackHoldFreezeSession() {
        guard let session = playback.holdFreezeSession else { return }
        playback.holdFreezeSession = nil
        playback.playbackViewModel?.setFeedbackAutoHideSuspended(false)

        guard isPlaybackPageVisible,
              !playback.isTimelineScrubbing,
              playback.commandPanelPresentation == nil,
              playback.subtitleFocusSession == nil,
              playback.playbackStatus != .loadFailed,
              let viewModel = playback.playbackViewModel,
              session.hasSwitchedItem || session.wasPlaying
        else { return }

        if playback.playbackOpenTask != nil {
            if !viewModel.isPlaying { viewModel.isPlaying = true }
            return
        }
        guard !viewModel.isPlayerEmpty else { return }
        if !viewModel.isOpeningNewVideo && isCurrentPlaybackAtVideoEnd() {
            handlePlaybackFinishedNaturally(preservesPendingPresentation: true)
            return
        }
        playback.cancelAutoSwitchCueSequenceTask()
        playback.clearCueSubtitlePresentationHold()
        if playback.cueAutoPauseState == .reached { playback.cueAutoPauseState = .inactive }
        do {
            try playback.player?.setPaused(false)
            if !viewModel.isPlaying { viewModel.isPlaying = true }
            if hasPlaybackSelection && playback.playbackStatus != .opening {
                playback.playbackStatus = .playing
            }
        } catch {
            playback.showPlaybackError(error)
        }
    }
}
