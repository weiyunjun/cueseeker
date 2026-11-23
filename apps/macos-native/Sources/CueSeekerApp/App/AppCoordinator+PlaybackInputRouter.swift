import AppKit
import Foundation
import CueSeekerCore
import CueSeekerPlayback

struct PlaybackKeyboardTextInputState: Equatable, Sendable {
    let isEditableFocused: Bool
    let hasMarkedText: Bool
}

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
                isEditableFocused: Self.isEditableTextInputFocused(in: window),
                hasMarkedText: Self.hasMarkedTextInFocusedEditor(in: window)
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
        window: NSWindow? = nil
    ) -> Bool {
        let isPlaybackInterfaceVisible = currentPlaybackVideoPath != nil || playbackFullscreenManager.isFullscreen

        guard isPlaybackInterfaceVisible else {
            return false
        }

        guard currentPlaybackVideoPath != nil,
              let viewModel = playback.playbackViewModel
        else {
            return Self.handlePlaybackFullscreenEscape(
                keyCode: keyCode,
                isRepeat: isRepeat,
                isFullscreen: playbackFullscreenManager.isFullscreen,
                exitFullscreen: exitPlaybackFullscreenFromUser
            )
        }

        dropCoveredFirstResponderIfNeeded()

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
           textInputState.isEditableFocused || Self.canCopyTextSelection(in: window)
        {
            return false
        }

        if reconcilesAccessibilityFocus {
            reconcilePlaybackAccessibilityFocus()
        }

        // The cue action the press runs where the Playback Overlay and the
        // Command Panel's search results offer Save to Excerpt, Copy Cue Text
        // and Copy Deep Link.
        let cueShortcutAction: PlaybackSubtitleFocusAction? = shortcuts
            .action(for: shortcutKey, in: .overlay)
            .flatMap(Self.cueAction(for:))

        if let commandPanel = playback.commandPanelPresentation {
            if shortcuts.effectiveKey(for: .openCommandPanel) == shortcutKey,
               !textInputState.isEditableFocused,
               !workbenchAccessibility.isScopedNodeFocused(
                   AccessibilityNodeID.commandPanelSearchField,
                   in: .commandPanel(.root)
               ) {
                if !isRepeat {
                    _ = presentPlaybackCommandPanel()
                    reconcilePlaybackAccessibilityFocus()
                }
                return true
            }
            return handlePlaybackCommandPanelKeyDown(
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
                reconcilePlaybackAccessibilityFocus()
            }
            return true
        }

        if let subtitleFocusSession = playback.subtitleFocusSession,
           subtitleFocusSession.selectedModule == .collage {
            return handlePlaybackCollageKeyDown(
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
            return handlePlaybackSubtitleFocusKeyDown(
                subtitleFocusSession,
                keyCode: keyCode,
                modifierFlags: modifierFlags,
                isRepeat: isRepeat,
                textInputState: textInputState,
                shortcutKey: shortcutKey,
                shortcuts: shortcuts,
                cueShortcutAction: cueShortcutAction
            )
        }

        return handlePlaybackStageKeyDown(
            viewModel: viewModel,
            keyCode: keyCode,
            modifierFlags: modifierFlags,
            isRepeat: isRepeat,
            textInputState: textInputState,
            shortcutKey: shortcutKey,
            shortcuts: shortcuts
        )
    }

    private static func mediaSelectionDirection(
        for keyCode: UInt16
    ) -> PlaybackMediaSelectionDirection? {
        switch keyCode {
        case 123: .left
        case 124: .right
        case 125: .down
        case 126: .up
        default: nil
        }
    }

    private func handlePlaybackAccessibilityKeyDown(
        keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags,
        isRepeat: Bool,
        hasMarkedText: Bool,
        scope: AccessibilityScope,
        isFocusedTextInput: Bool = false,
        activatesTextInputOnReturn: Bool = false,
        onSecondaryExit: () -> Bool
    ) -> Bool? {
        let isActive = workbenchAccessibility.focusedPlaybackScope == scope
        return WorkbenchAccessibilityCoordinator.handleAccessibilityKeyDown(
            keyCode: keyCode,
            modifierFlags: modifierFlags,
            isRepeat: isRepeat,
            hasMarkedText: hasMarkedText,
            isActive: isActive,
            isFocusedTextInput: isFocusedTextInput,
            activatesTextInputOnReturn: activatesTextInputOnReturn,
            moveFocus: { forward in
                reconcilePlaybackAccessibilityFocus()
                guard activePlaybackAccessibilityScope == scope else {
                    return false
                }
                return workbenchAccessibility.moveScopedFocus(forward: forward, in: scope)
            },
            clearFocusRing: {
                _ = workbenchAccessibility.clearMainFocus(keepTextInputFocus: true)
                return true
            },
            onSecondaryExit: onSecondaryExit,
            onActivateFocused: {
                let activated = workbenchAccessibility.activateFocusedNode(in: scope)
                reconcilePlaybackAccessibilityFocus()
                return activated
            }
        )
    }

    func handlePlaybackCollageKeyDown(
        _ subtitleFocusSession: PlaybackSubtitleFocusSessionStore,
        keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags,
        isRepeat: Bool,
        textInputState: PlaybackKeyboardTextInputState,
        shortcutKey: PlaybackShortcutKey,
        shortcuts: PlaybackShortcutKeymap
    ) -> Bool {
        if let handled = handlePlaybackAccessibilityKeyDown(
            keyCode: keyCode,
            modifierFlags: modifierFlags,
            isRepeat: isRepeat,
            hasMarkedText: textInputState.hasMarkedText,
            scope: .playbackOverlay,
            onSecondaryExit: dismissPlaybackSubtitleFocusFromUser
        ) {
            return handled
        }

        if let overlayShortcut = shortcuts.action(for: shortcutKey, in: .overlay) {
            if !isRepeat {
                switch overlayShortcut {
                case .copyCollage:
                    _ = subtitleFocusSession.copyCurrentCollage()
                case .exportCollage:
                    _ = subtitleFocusSession.exportCurrentCollage()
                default:
                    break
                }
            }
            return true
        }

        let editingCollageModifiers: NSEvent.ModifierFlags = [
            .command,
            .control,
            .option,
            .shift,
        ]
        guard modifierFlags.intersection(editingCollageModifiers).isEmpty
        else {
            return false
        }

        switch keyCode {
        case 36, 76:
            if !isRepeat {
                _ = subtitleFocusSession.toggleFocusedCollageCueSelection()
            }
            return true
        case 126:
            _ = subtitleFocusSession.requestKeyboardNavigation(.backward)
            return true
        case 125:
            _ = subtitleFocusSession.requestKeyboardNavigation(.forward)
            return true
        case 49, 123, 124:
            return true
        default:
            return true
        }
    }

    func handlePlaybackCommandPanelKeyDown(
        _ commandPanel: PlaybackCommandPanelPresentation,
        keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags,
        isRepeat: Bool,
        textInputState: PlaybackKeyboardTextInputState,
        cueShortcutAction: PlaybackSubtitleFocusAction?
    ) -> Bool {
        let commandPanelScope = AccessibilityScope.commandPanel(commandPanel.page)
        let isSearchFieldFocused = workbenchAccessibility.isScopedNodeFocused(
            AccessibilityNodeID.commandPanelSearchField,
            in: commandPanelScope
        )
        let hasCommandPanelMarkedText = commandPanel.page == .root
            && (textInputState.isEditableFocused || isSearchFieldFocused)
            && textInputState.hasMarkedText

        if let handled = handlePlaybackAccessibilityKeyDown(
            keyCode: keyCode,
            modifierFlags: modifierFlags,
            isRepeat: isRepeat,
            hasMarkedText: hasCommandPanelMarkedText,
            scope: commandPanelScope,
            isFocusedTextInput: isSearchFieldFocused,
            activatesTextInputOnReturn: true,
            onSecondaryExit: {
                commandPanel.page == .root
                    ? dismissPlaybackCommandPanelFromUser()
                    : returnPlaybackCommandPanelToRoot()
            }
        ) {
            return handled
        }

        let disallowedModifiers: NSEvent.ModifierFlags = [
            .command,
            .control,
            .option,
        ]

        if let focusedNodeID = workbenchAccessibility.focusedNodeID(in: commandPanelScope) {
            if focusedNodeID == AccessibilityNodeID.commandPanelSearchField {
                guard modifierFlags.intersection(disallowedModifiers).isEmpty,
                      !modifierFlags.contains(.shift)
                else {
                    return false
                }
                switch keyCode {
                case 126, 125:
                    return true
                default:
                    return false
                }
            }

            if let cueShortcutAction {
                if commandPanel.page == .searchResults, !isRepeat {
                    _ = requestPlaybackCommandPanelSearchAction(cueShortcutAction)
                    reconcilePlaybackAccessibilityFocus()
                }
                return true
            }
            guard modifierFlags.intersection(disallowedModifiers).isEmpty,
                  !modifierFlags.contains(.shift)
            else {
                return false
            }
            if let direction = Self.mediaSelectionDirection(for: keyCode) {
                if workbenchAccessibility.moveMediaGridFocus(direction, in: commandPanelScope) {
                    return true
                }
                if AccessibilityNodeID.commandPanelRootOptionOrdinal(from: focusedNodeID) != nil {
                    if direction == .up {
                        _ = moveCommandPanelRootSelectionFromAccessibility(-1)
                    } else if direction == .down {
                        _ = moveCommandPanelRootSelectionFromAccessibility(1)
                    }
                } else if commandPanel.page == .searchResults {
                    if direction == .up {
                        _ = movePlaybackCommandPanelSelection(-1)
                    } else if direction == .down {
                        _ = movePlaybackCommandPanelSelection(1)
                    }
                }
            }
            return true
        }

        if commandPanel.page == .root,
           textInputState.isEditableFocused,
           !textInputState.hasMarkedText {
            guard modifierFlags.intersection(disallowedModifiers).isEmpty
            else {
                return false
            }
            switch keyCode {
            case 126:
                _ = movePlaybackCommandPanelSelection(-1)
                return true
            case 125:
                _ = movePlaybackCommandPanelSelection(1)
                return true
            case 36, 76:
                if !isRepeat {
                    _ = openSelectedPlaybackCommandPanelItem()
                }
                return true
            default:
                return false
            }
        }
        if let cueShortcutAction {
            if commandPanel.page == .searchResults, !isRepeat {
                _ = requestPlaybackCommandPanelSearchAction(cueShortcutAction)
            }
            return true
        }
        guard modifierFlags.intersection(disallowedModifiers).isEmpty else {
            return false
        }
        switch keyCode {
        case 123 where commandPanel.page.showsRecentCardGrid:
            _ = movePlaybackCommandPanelRecentCardSelection(.left)
        case 124 where commandPanel.page.showsRecentCardGrid:
            _ = movePlaybackCommandPanelRecentCardSelection(.right)
        case 126:
            if commandPanel.page.showsRecentCardGrid {
                _ = movePlaybackCommandPanelRecentCardSelection(.up)
            } else {
                _ = movePlaybackCommandPanelSelection(-1)
            }
        case 125:
            if commandPanel.page.showsRecentCardGrid {
                _ = movePlaybackCommandPanelRecentCardSelection(.down)
            } else {
                _ = movePlaybackCommandPanelSelection(1)
            }
        case 36, 76:
            if !isRepeat {
                _ = openSelectedPlaybackCommandPanelItem()
            }
        default:
            break
        }
        return true
    }

    func handlePlaybackSubtitleFocusKeyDown(
        _ subtitleFocusSession: PlaybackSubtitleFocusSessionStore,
        keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags,
        isRepeat: Bool,
        textInputState: PlaybackKeyboardTextInputState,
        shortcutKey: PlaybackShortcutKey,
        shortcuts: PlaybackShortcutKeymap,
        cueShortcutAction: PlaybackSubtitleFocusAction?
    ) -> Bool {
        if let handled = handlePlaybackAccessibilityKeyDown(
            keyCode: keyCode,
            modifierFlags: modifierFlags,
            isRepeat: isRepeat,
            hasMarkedText: textInputState.hasMarkedText,
            scope: .playbackOverlay,
            onSecondaryExit: dismissPlaybackSubtitleFocusFromUser
        ) {
            return handled
        }

        let disallowedModifiers: NSEvent.ModifierFlags = [.command, .control, .option]

        let usesMediaPlaylist =
            subtitleFocusSession.selectedModule == .playlist
            && subtitleFocusSession.libraryStore != nil
        if usesMediaPlaylist {
            guard !textInputState.isEditableFocused else {
                return false
            }

            let mediaActionModifiers: NSEvent.ModifierFlags = [
                .command,
                .control,
                .option,
                .shift,
            ]
            guard modifierFlags.intersection(mediaActionModifiers).isEmpty else {
                return false
            }

            if workbenchAccessibility.isPlaybackActive {
                if let direction = Self.mediaSelectionDirection(for: keyCode) {
                    _ = workbenchAccessibility.moveMediaGridFocus(direction, in: .playbackOverlay)
                }
                return true
            }

            switch keyCode {
            case 123:
                _ = subtitleFocusSession.requestMediaSelectionNavigation(.left)
            case 124:
                _ = subtitleFocusSession.requestMediaSelectionNavigation(.right)
            case 126:
                _ = subtitleFocusSession.requestMediaSelectionNavigation(.up)
            case 125:
                _ = subtitleFocusSession.requestMediaSelectionNavigation(.down)
            case 36, 76:
                if !isRepeat {
                    _ = requestPlaybackLibraryPrimaryAction()
                }
            default:
                break
            }
            return true
        }

        guard !textInputState.isEditableFocused else {
            return false
        }

        if let cueShortcutAction {
            guard !isRepeat else {
                return true
            }
            if subtitleFocusSession.selectedModule?.usesSharedCueShortcuts
                == true {
                _ = requestPlaybackSubtitleFocusAction(cueShortcutAction)
                reconcilePlaybackAccessibilityFocus()
            }
            return true
        }

        guard modifierFlags.intersection(disallowedModifiers).isEmpty else {
            return false
        }

        switch keyCode {
        case 126:
            if subtitleFocusSession.selectedModule?.usesSharedCueShortcuts
                == true {
                _ = subtitleFocusSession.requestKeyboardNavigation(.backward)
            }
            return true
        case 125:
            if subtitleFocusSession.selectedModule?.usesSharedCueShortcuts
                == true {
                _ = subtitleFocusSession.requestKeyboardNavigation(.forward)
            }
            return true
        case 36, 76:
            guard !isRepeat else {
                return true
            }
            if subtitleFocusSession.selectedModule?.usesSharedCueShortcuts
                == true {
                _ = requestPlaybackSubtitleFocusAction(.playFromThisCue)
            }
            return true
        case 49:
            return true
        default:
            return true
        }
    }

    func handlePlaybackStageKeyDown(
        viewModel: PlaybackViewModel,
        keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags,
        isRepeat: Bool,
        textInputState: PlaybackKeyboardTextInputState,
        shortcutKey: PlaybackShortcutKey,
        shortcuts: PlaybackShortcutKeymap
    ) -> Bool {
        if let handled = handlePlaybackAccessibilityKeyDown(
            keyCode: keyCode,
            modifierFlags: modifierFlags,
            isRepeat: isRepeat,
            hasMarkedText: textInputState.hasMarkedText,
            scope: .playerStage,
            isFocusedTextInput: textInputState.isEditableFocused,
            onSecondaryExit: {
                Self.handlePlaybackFullscreenEscape(
                    keyCode: 53,
                    isRepeat: isRepeat,
                    isFullscreen: playbackFullscreenManager.isFullscreen,
                    exitFullscreen: exitPlaybackFullscreenFromUser
                )
            }
        ) {
            return handled
        }

        guard !textInputState.isEditableFocused else {
            return false
        }

        let playbackShortcut = shortcuts.action(for: shortcutKey, in: .playback)

        if playback.isTimelineScrubbing {
            return playbackShortcut != nil
        }

        switch playbackShortcut {
        case .previous:
            goPrevious()
            return true
        case .next:
            goNext()
            return true
        case .toggleSubtitles:
            viewModel.toggleSubtitles()
            return true
        case .repeatCue:
            if !isRepeat {
                _ = repeatCurrentPlaylistCue()
            }
            return true
        case .copyScreenshot:
            viewModel.copyCurrentFrameScreenshot()
            return true
        case .toggleFullscreen:
            togglePlaybackFullscreenFromUser()
            return true
        case .playPause:
            togglePlaybackFromUser()
            return true
        case .openPlaybackOverlay:
            guard !isRepeat else {
                return true
            }
            return openPlaybackSubtitleFocusFromUser()
        case .seekBackward:
            viewModel.seekRelative(by: -5)
            return true
        case .seekForward:
            viewModel.seekRelative(by: 5)
            return true
        case .volumeUp:
            viewModel.adjustVolume(by: 5)
            return true
        case .volumeDown:
            viewModel.adjustVolume(by: -5)
            return true
        case .speedDown:
            viewModel.adjustSpeed(by: -0.25)
            return true
        case .speedUp:
            viewModel.adjustSpeed(by: 0.25)
            return true
        case .openCommandPanel, .saveToExcerpt, .copyCueText, .copyDeepLink,
             .copyCollage, .exportCollage, nil:
            return false
        }
    }

    func dropCoveredFirstResponderIfNeeded() {
        // If a covered view somehow holds first responder, drop the orphaned focus
        // so covered fields cannot receive keystrokes.
        let activeWindow = NSApplication.shared.keyWindow
            ?? NSApplication.shared.windows.first { $0 is CueSeekerMainWindow }
        if let window = activeWindow as? CueSeekerMainWindow,
           let view = window.firstResponder as? NSView,
           window.isWorkbenchCovered(),
           !window.isUncovered(view) {
            _ = window.makeFirstResponder(nil)
        }
    }

    static func handlePlaybackFullscreenEscape(
        keyCode: UInt16,
        isRepeat: Bool,
        isFullscreen: Bool,
        exitFullscreen: () -> Void
    ) -> Bool {
        guard keyCode == 53, isFullscreen else {
            return false
        }
        if !isRepeat {
            exitFullscreen()
        }
        return true
    }

    /// The cue action behind an Overlay shortcut, for the three the Playback
    /// Overlay and the Command Panel's search results share.
    static func cueAction(
        for shortcut: PlaybackShortcutAction
    ) -> PlaybackSubtitleFocusAction? {
        switch shortcut {
        case .saveToExcerpt:
            .excerpt
        case .copyCueText:
            .copyCueText
        case .copyDeepLink:
            .copyCueMarkdownLink
        default:
            nil
        }
    }

    static func isEditableTextInputFocused(in window: NSWindow? = nil) -> Bool {
        let activeWindow = window
            ?? CueSeekerWindow.activeKeyWindow
            ?? NSApplication.shared.windows.first { $0 is CueSeekerMainWindow }
        guard let firstResponder = activeWindow?.firstResponder else {
            return false
        }

        if let mainWindow = activeWindow as? CueSeekerMainWindow,
           mainWindow.isBehindDialog(firstResponder) {
            return false
        }

        if let view = firstResponder as? NSView {
            if let mainWindow = view.window as? CueSeekerMainWindow,
               mainWindow.isWorkbenchCovered(),
               !mainWindow.isUncovered(view) {
                return false
            }
        }

        if let textView = firstResponder as? NSTextView {
            return textView.isEditable
        }

        if let textField = firstResponder as? NSTextField {
            return textField.isEditable
        }

        if let view = firstResponder as? NSView {
            return view.ancestorOrSelfContainsEditableTextInput
        }

        return false
    }

    static func canCopyTextSelection(in window: NSWindow? = nil) -> Bool {
        if let targetWindow = window ?? CueSeekerWindow.activeKeyWindow {
            return CueSeekerWindow.canCopyActiveSelection(in: targetWindow)
        }
        return false
    }

    static func hasMarkedTextInFocusedEditor(in window: NSWindow? = nil) -> Bool {
        let activeWindow = window
            ?? CueSeekerWindow.activeKeyWindow
            ?? NSApplication.shared.windows.first { $0 is CueSeekerMainWindow }
        if let cueWindow = activeWindow as? CueSeekerWindow {
            return cueWindow.hasUncoveredMarkedText()
        }
        return (activeWindow?.firstResponder as? NSTextView)?.hasMarkedText() ?? false
    }
}

private extension NSView {
    var ancestorOrSelfContainsEditableTextInput: Bool {
        if let textView = self as? NSTextView {
            return textView.isEditable
        }

        if let textField = self as? NSTextField {
            return textField.isEditable
        }

        var ancestor = superview
        while let current = ancestor {
            if let textView = current as? NSTextView {
                return textView.isEditable
            }

            if let textField = current as? NSTextField {
                return textField.isEditable
            }
            ancestor = current.superview
        }

        return false
    }
}
