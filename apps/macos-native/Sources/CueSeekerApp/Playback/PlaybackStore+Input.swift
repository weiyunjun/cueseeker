import AppKit
import Carbon.HIToolbox
import Foundation
import CueSeekerCore
import CueSeekerPlayback

enum PlaybackControllerTextAction: Equatable {
    case deleteBackward
    case paste
    case moveUp
    case moveDown
    case moveLeft
    case moveRight
    case insertText(String)
}

struct PlaybackKeyboardTextInputState: Equatable, Sendable {
    let isEditableFocused: Bool
    let hasMarkedText: Bool
}

@MainActor
extension PlaybackStore {
    // MARK: - Playback Accessibility Scope

    var activeAccessibilityScope: AccessibilityScope? {
        guard coordinator?.activeDialogAccessibilityID() == nil,
              !interfaceLayers.hasOpenDialog,
              !interfaceLayers.hasUncoveredOpenMenu,
              !isSpeedMenuOpen,
              subtitleMenu == nil,
              moreMenu == nil,
              excerptDestinationMenu == nil,
              footerMoreMenu == nil,
              currentPlaybackVideoPath != nil || playbackFullscreenManager.isFullscreen
        else {
            return nil
        }
        if let presentation = commandPanelPresentation {
            return .commandPanel(presentation.page)
        }
        if let session = subtitleFocusSession,
           session.state != .closed {
            return .playbackOverlay
        }
        if currentPlaybackVideoPath != nil {
            return .playerStage
        }
        return nil
    }

    func reconcileAccessibilityFocus() {
        guard let workbenchAccessibility else {
            return
        }
        guard let focusedScope = workbenchAccessibility.focusedPlaybackScope else {
            if chromeVisibility.isAccessibilityFocused {
                chromeVisibility.setAccessibilityFocused(false)
            }
            return
        }
        let activeScope = activeAccessibilityScope
        if focusedScope != activeScope {
            // Keep an editable Command Panel root search field if the Command Panel just opened on root.
            _ = workbenchAccessibility.clearMainFocus(
                keepTextInputFocus: activeScope == .commandPanel(.root)
            )
        } else if let activeScope {
            _ = workbenchAccessibility.reconcileScopedFocus(for: activeScope, in: .mainDialog)
        }
        chromeVisibility.setAccessibilityFocused(
            workbenchAccessibility.focusedPlaybackScope == .playerStage
        )
    }

    // MARK: - Controller Input

    @discardableResult
    func handlePlaybackControllerInput(_ input: ControllerInput) -> Bool {
        handlePlaybackControllerInput(
            input,
            textInputState: nil,
            textActionHandler: Self.performControllerTextAction
        )
    }

    @discardableResult
    func handlePlaybackControllerInput(
        _ input: ControllerInput,
        textInputState: PlaybackKeyboardTextInputState? = nil,
        textActionHandler: (PlaybackControllerTextAction) -> Bool
    ) -> Bool {
        guard isPlaybackPageVisible || playbackFullscreenManager.isFullscreen,
              coordinator?.activeDialogAccessibilityID() == nil,
              !interfaceLayers.hasOpenDialog
        else {
            return false
        }
        if interfaceLayers.menuGate.hasBlockingOpenMenu {
            if let handled = handleOpenPlaybackFooterMenuControllerInput(input) {
                return handled
            }
            return interfaceLayers.menuGate.routeControllerInput(input)
        }
        let resolvedTextInputState = textInputState
            ?? PlaybackKeyboardTextInputState(
                isEditableFocused: CueSeekerWindow.isEditableTextInputFocused(in: interfaceLayers.window),
                hasMarkedText: CueSeekerWindow.hasMarkedTextInFocusedEditor(in: interfaceLayers.window)
            )
        let controllerHoldInput = input.playbackHoldFreezeInput
        func keyboardEquivalent(
            _ keyCode: UInt16,
            isRepeat: Bool = false,
            nativeTextAction: PlaybackControllerTextAction? = nil
        ) -> Bool {
            // The controller presses the default keys, whatever the keyboard
            // has been rebound to.
            let handled = coordinator?.handlePlaybackKeyDown(
                keyCode: keyCode,
                modifierFlagsRawValue: 0,
                isRepeat: isRepeat,
                textInputState: resolvedTextInputState,
                shortcuts: .defaults,
                controllerHoldInput: controllerHoldInput
            ) ?? false
            if handled {
                return true
            }
            guard resolvedTextInputState.isEditableFocused
                    || workbenchAccessibility?.isScopedNodeFocused(
                        AccessibilityNodeID.commandPanelSearchField,
                        in: .commandPanel(.root)
                    ) == true,
                  let nativeTextAction
            else {
                return false
            }
            return textActionHandler(nativeTextAction)
        }

        if case .direction(let direction, _, let isRepeat) = input {
            return keyboardEquivalent(
                Self.keyCode(for: direction),
                isRepeat: isRepeat,
                nativeTextAction: Self.textAction(for: direction)
            )
        }

        guard case .button(let button, let isRepeat) = input else {
            return false
        }

        if button == .leftShoulder || button == .rightShoulder {
            guard !resolvedTextInputState.hasMarkedText,
                  let workbenchAccessibility
            else {
                return false
            }
            reconcileAccessibilityFocus()
            guard let scope = activeAccessibilityScope else {
                return false
            }
            return workbenchAccessibility.moveScopedFocus(
                forward: button == .rightShoulder,
                in: scope
            )
        }

        if let commandPanel = commandPanelPresentation,
           let handled = handlePlaybackCommandPanelControllerButton(
               commandPanel,
               button: button,
               isRepeat: isRepeat,
               textActionHandler: textActionHandler
           ) {
            return handled
        }

        if commandPanelPresentation == nil,
           let session = subtitleFocusSession,
           button == .leftTrigger || button == .rightTrigger
        {
            guard !resolvedTextInputState.hasMarkedText else {
                return false
            }
            if !isRepeat {
                TooltipCenter.shared.hideImmediately(for: .main)
                cycleOverlayModule(session, forward: button == .rightTrigger)
            }
            return true
        }

        if let session = subtitleFocusSession,
           session.selectedModule == .collage,
           let handled = handlePlaybackCollageControllerButton(
               session,
               button: button,
               isRepeat: isRepeat
           ) {
            return handled
        }

        return handlePlaybackStageControllerButton(
            button,
            isRepeat: isRepeat,
            keyboardEquivalent: { keyCode, isRepeat, nativeTextAction in
                keyboardEquivalent(keyCode, isRepeat: isRepeat, nativeTextAction: nativeTextAction)
            }
        )
    }

    private func handleOpenPlaybackFooterMenuControllerInput(
        _ input: ControllerInput
    ) -> Bool? {
        guard case .button(let button, let isRepeat) = input,
              button == .west || button == .north,
              let topMenu = interfaceLayers.menuGate.topUncoveredBlockingMenu,
              topMenu.kind == .excerptDestinationMenu
                  || topMenu.kind == .playbackFooterMoreMenu
        else {
            return nil
        }
        let surface: PlaybackCueFooterSurface
        switch topMenu.owner {
        case .playbackOverlay:
            surface = .playbackOverlay
        case .commandPanel:
            surface = .commandPanel
        default:
            return nil
        }
        let isCategory1Menu: Bool
        if let menu = footerMoreMenu, menu.surface == surface {
            isCategory1Menu = !menu.shortcutSurface.isDisjoint(with: .allCueSurfaces)
        } else if let menu = excerptDestinationMenu, menu.surface == surface {
            isCategory1Menu = true
        } else {
            isCategory1Menu = false
        }
        guard isCategory1Menu else {
            return nil
        }
        let keyCode: UInt16 = button == .west
            ? UInt16(kVK_ANSI_C)
            : UInt16(kVK_ANSI_S)
        _ = coordinator?.handleOpenPlaybackFooterMenuKey(
            PlaybackShortcutKey(keyCode: keyCode, modifierFlags: []),
            surface: surface,
            isRepeat: isRepeat,
            shortcuts: .defaults,
            dismiss: { [weak self] in
                self?.closeFooterMenus(on: surface)
            }
        )
        return true
    }

    private func handlePlaybackCollageControllerButton(
        _ session: PlaybackSubtitleFocusSessionStore,
        button: ControllerButton,
        isRepeat: Bool
    ) -> Bool? {
        switch button {
        case .auxiliaryLeft:
            guard !isRepeat else {
                return false
            }
            return session.copyCurrentCollage()
        case .north:
            guard !isRepeat else {
                return false
            }
            return session.exportCurrentCollage()
        case .west:
            return true
        default:
            return nil
        }
    }

    private func handlePlaybackCommandPanelControllerButton(
        _ commandPanel: PlaybackCommandPanelPresentation,
        button: ControllerButton,
        isRepeat: Bool,
        textActionHandler: (PlaybackControllerTextAction) -> Bool
    ) -> Bool? {
        guard commandPanel.page == .root else {
            return nil
        }
        switch button {
        case .west:
            return textActionHandler(.deleteBackward)
        case .north:
            guard !isRepeat else {
                return false
            }
            return textActionHandler(.paste)
        default:
            return nil
        }
    }

    private func handlePlaybackStageControllerButton(
        _ button: ControllerButton,
        isRepeat: Bool,
        keyboardEquivalent: (UInt16, Bool, PlaybackControllerTextAction?) -> Bool
    ) -> Bool {
        let hasActiveOverlayOrCommandPanel =
            commandPanelPresentation != nil
            || subtitleFocusSession != nil

        switch button {
        case .south:
            return keyboardEquivalent(
                hasActiveOverlayOrCommandPanel ? 36 : 49,
                isRepeat,
                nil
            )
        case .east:
            return keyboardEquivalent(53, isRepeat, nil)
        case .west:
            let isMediaCardGridSurface =
                commandPanelPresentation?.page.showsRecentCardGrid == true
                || (commandPanelPresentation == nil
                    && subtitleFocusSession?.selectedModule == .playlist
                    && subtitleFocusSession?.libraryStore != nil)
            guard !isMediaCardGridSurface else {
                return false
            }
            return keyboardEquivalent(
                8,
                isRepeat,
                .insertText("c")
            )
        case .north:
            return keyboardEquivalent(
                hasActiveOverlayOrCommandPanel ? 1 : UInt16(kVK_ANSI_R),
                isRepeat,
                .insertText("s")
            )
        case .auxiliaryLeft:
            return keyboardEquivalent(35, isRepeat, nil)
        case .auxiliaryRight:
            return keyboardEquivalent(UInt16(kVK_ANSI_K), isRepeat, nil)
        case .centerSurface:
            guard !hasActiveOverlayOrCommandPanel else {
                return false
            }
            return keyboardEquivalent(36, isRepeat, nil)
        case .leftShoulder, .rightShoulder:
            return false
        case .leftTrigger:
            guard !hasActiveOverlayOrCommandPanel else {
                return false
            }
            return keyboardEquivalent(0, isRepeat, nil)
        case .rightTrigger:
            guard !hasActiveOverlayOrCommandPanel else {
                return false
            }
            return keyboardEquivalent(2, isRepeat, nil)
        case .leftThumbstick:
            guard !hasActiveOverlayOrCommandPanel else {
                return false
            }
            return keyboardEquivalent(12, isRepeat, nil)
        case .rightThumbstick:
            guard !hasActiveOverlayOrCommandPanel else {
                return false
            }
            return keyboardEquivalent(3, isRepeat, nil)
        }
    }

    private static func keyCode(for direction: ControllerDirection) -> UInt16 {
        switch direction {
        case .up:
            126
        case .down:
            125
        case .left:
            123
        case .right:
            124
        }
    }

    private static func textAction(
        for direction: ControllerDirection
    ) -> PlaybackControllerTextAction {
        switch direction {
        case .up:
            .moveUp
        case .down:
            .moveDown
        case .left:
            .moveLeft
        case .right:
            .moveRight
        }
    }

    private static func performControllerTextAction(
        _ action: PlaybackControllerTextAction
    ) -> Bool {
        let selector: Selector
        switch action {
        case .deleteBackward:
            selector = #selector(NSResponder.deleteBackward(_:))
        case .paste:
            selector = #selector(NSText.paste(_:))
        case .moveUp:
            selector = #selector(NSResponder.moveUp(_:))
        case .moveDown:
            selector = #selector(NSResponder.moveDown(_:))
        case .moveLeft:
            selector = #selector(NSResponder.moveLeft(_:))
        case .moveRight:
            selector = #selector(NSResponder.moveRight(_:))
        case .insertText(let text):
            return NSApplication.shared.sendAction(
                #selector(NSText.insertText(_:)),
                to: nil,
                from: text as NSString
            )
        }
        return NSApplication.shared.sendAction(selector, to: nil, from: nil)
    }

    // MARK: - Playback Keyboard Branches & Helpers

    /// The cue action behind an Overlay shortcut, shared by Current, the
    /// subtitle Playlist and the Command Panel's search results.
    static func cueAction(
        for shortcut: PlaybackShortcutAction
    ) -> PlaybackSubtitleFocusAction? {
        switch shortcut {
        case .saveToExcerpt:
            .excerpt
        case .openMoreMenu:
            .openMoreMenu
        case .revealInFinder:
            .revealInFinder
        case .copyCueText:
            .copyCueText
        case .copyCueGroupText:
            .copyCueGroupText
        case .copyDeepLink:
            .copyCueMarkdownLink
        default:
            nil
        }
    }

    static func mediaSelectionDirection(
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
        guard let workbenchAccessibility else {
            return nil
        }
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
                reconcileAccessibilityFocus()
                guard activeAccessibilityScope == scope else {
                    return false
                }
                return workbenchAccessibility.moveScopedFocus(forward: forward, in: scope)
            },
            clearFocusRing: {
                workbenchAccessibility.exitAccessibilityFromUserEscape(in: scope)
            },
            onSecondaryExit: onSecondaryExit,
            onActivateFocused: {
                let activated = workbenchAccessibility.activateFocusedNode(in: scope)
                reconcileAccessibilityFocus()
                return activated
            }
        )
    }

    private func cycleOverlayModule(
        _ session: PlaybackSubtitleFocusSessionStore,
        forward: Bool
    ) {
        let switched = forward ? session.selectNextModule() : session.selectPreviousModule()
        if switched {
            closeFooterMenus(on: .playbackOverlay)
            reconcileAccessibilityFocus()
        }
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

        if let overlayShortcut = shortcuts.action(for: shortcutKey, in: .playbackOverlayCollage) {
            guard !isRepeat || overlayShortcut.allowsKeyRepeat else {
                return true
            }
            switch overlayShortcut {
            case .openTasks:
                _ = coordinator?.openTasksFromShortcut()
            case .previousTab:
                cycleOverlayModule(subtitleFocusSession, forward: false)
            case .nextTab:
                cycleOverlayModule(subtitleFocusSession, forward: true)
            case .copyCollage:
                _ = subtitleFocusSession.copyCurrentCollage()
            case .exportCollage:
                _ = subtitleFocusSession.exportCurrentCollage()
            default:
                break
            }
            return true
        }

        guard PlaybackShortcutKey.normalizedModifiers(modifierFlags).isEmpty else {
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
            return false
        }
    }

    func handlePlaybackCommandPanelKeyDown(
        _ commandPanel: PlaybackCommandPanelPresentation,
        keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags,
        isRepeat: Bool,
        textInputState: PlaybackKeyboardTextInputState,
        secondaryShortcut: PlaybackShortcutAction?
    ) -> Bool {
        let commandPanelScope = AccessibilityScope.commandPanel(commandPanel.page)
        let isSearchFieldFocused = workbenchAccessibility?.isScopedNodeFocused(
            AccessibilityNodeID.commandPanelSearchField,
            in: commandPanelScope
        ) == true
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
                    : (coordinator?.returnPlaybackCommandPanelToRoot() ?? false)
            }
        ) {
            return handled
        }

        let cleanedModifiers = PlaybackShortcutKey.normalizedModifiers(modifierFlags)

        if let workbenchAccessibility,
           let focusedNodeID = workbenchAccessibility.focusedNodeID(in: commandPanelScope) {
            if focusedNodeID == AccessibilityNodeID.commandPanelSearchField {
                guard cleanedModifiers.isEmpty else {
                    return false
                }
                switch keyCode {
                case 126, 125:
                    return true
                default:
                    return false
                }
            }

            if let secondaryShortcut,
               coordinator?.performPlaybackCommandPanelSecondaryShortcut(
                   secondaryShortcut,
                   isRepeat: isRepeat
               ) == true
            {
                return true
            }
            guard cleanedModifiers.isEmpty else {
                return false
            }
            if let direction = Self.mediaSelectionDirection(for: keyCode) {
                if workbenchAccessibility.moveMediaGridFocus(direction, in: commandPanelScope) {
                    return true
                }
                if AccessibilityNodeID.commandPanelRootOptionOrdinal(from: focusedNodeID) != nil {
                    if direction == .up {
                        _ = moveCommandPanelRootSelectionFromAccessibility(-1)
                        return true
                    } else if direction == .down {
                        _ = moveCommandPanelRootSelectionFromAccessibility(1)
                        return true
                    }
                } else if commandPanel.page == .searchResults {
                    if direction == .up {
                        _ = movePlaybackCommandPanelSelection(-1)
                        return true
                    } else if direction == .down {
                        _ = movePlaybackCommandPanelSelection(1)
                        return true
                    }
                }
            }
            return false
        }

        if commandPanel.page == .root,
           textInputState.isEditableFocused,
           !textInputState.hasMarkedText {
            guard cleanedModifiers.isEmpty else {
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
                    _ = coordinator?.openSelectedPlaybackCommandPanelItem()
                }
                return true
            default:
                return false
            }
        }
        if let secondaryShortcut,
           coordinator?.performPlaybackCommandPanelSecondaryShortcut(
               secondaryShortcut,
               isRepeat: isRepeat
           ) == true
        {
            return true
        }
        guard cleanedModifiers.isEmpty else {
            return false
        }
        switch keyCode {
        case 123 where commandPanel.page.showsRecentCardGrid:
            _ = movePlaybackCommandPanelRecentCardSelection(.left)
            return true
        case 124 where commandPanel.page.showsRecentCardGrid:
            _ = movePlaybackCommandPanelRecentCardSelection(.right)
            return true
        case 126:
            if commandPanel.page.showsRecentCardGrid {
                _ = movePlaybackCommandPanelRecentCardSelection(.up)
            } else {
                _ = movePlaybackCommandPanelSelection(-1)
            }
            return true
        case 125:
            if commandPanel.page.showsRecentCardGrid {
                _ = movePlaybackCommandPanelRecentCardSelection(.down)
            } else {
                _ = movePlaybackCommandPanelSelection(1)
            }
            return true
        case 36, 76:
            guard playbackCommandPanelItemCount(for: commandPanel.page) > 0 else {
                return false
            }
            if !isRepeat {
                _ = coordinator?.openSelectedPlaybackCommandPanelItem()
            }
            return true
        default:
            return false
        }
    }

    func handlePlaybackSubtitleFocusKeyDown(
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

        guard !textInputState.isEditableFocused else {
            return false
        }

        let usesMediaPlaylist =
            subtitleFocusSession.selectedModule == .playlist
            && subtitleFocusSession.libraryStore != nil
        let overlaySurface: PlaybackShortcutSurface = switch subtitleFocusSession.selectedModule {
        case .current:
            .playbackOverlayCurrent
        case .playlist:
            usesMediaPlaylist
                ? .playbackOverlayVideoPlaylist
                : .playbackOverlayCuePlaylist
        case .collage:
            .playbackOverlayCollage
        case nil:
            .playbackOverlayCurrent
        }

        if let overlayShortcut = shortcuts.action(for: shortcutKey, in: overlaySurface) {
            switch overlayShortcut {
            case .openTasks:
                guard !isRepeat || overlayShortcut.allowsKeyRepeat else {
                    return true
                }
                _ = coordinator?.openTasksFromShortcut()
                return true
            case .previousTab:
                guard !isRepeat || overlayShortcut.allowsKeyRepeat else {
                    return true
                }
                cycleOverlayModule(subtitleFocusSession, forward: false)
                return true
            case .nextTab:
                guard !isRepeat || overlayShortcut.allowsKeyRepeat else {
                    return true
                }
                cycleOverlayModule(subtitleFocusSession, forward: true)
                return true
            case .saveToExcerpt, .openMoreMenu, .revealInFinder, .copyCueText, .copyCueGroupText, .copyDeepLink,
                 .getInfo, .editCover, .markAsFinished, .markAsUnwatched, .markAsWatching:
                if usesMediaPlaylist {
                    return coordinator?.performPlaybackOverlayVideoPlaylistShortcut(
                        overlayShortcut,
                        isRepeat: isRepeat
                    ) == true
                }
                guard subtitleFocusSession.selectedModule?.usesSharedCueShortcuts == true,
                      let cueAction = Self.cueAction(for: overlayShortcut),
                      coordinator?.canPerformCueShortcut(
                          overlayShortcut,
                          subtitlePath: coordinator?.activeCueSubtitlePath(on: .playbackOverlay),
                          shortcutSurface: overlaySurface
                      ) == true
                else {
                    return false
                }
                guard !isRepeat || overlayShortcut.allowsKeyRepeat else {
                    return true
                }
                _ = coordinator?.requestPlaybackSubtitleFocusAction(cueAction)
                reconcileAccessibilityFocus()
                return true
            default:
                break
            }
        }

        guard PlaybackShortcutKey.normalizedModifiers(modifierFlags).isEmpty else {
            return false
        }

        if usesMediaPlaylist {
            if let workbenchAccessibility, workbenchAccessibility.isPlaybackActive {
                if let direction = Self.mediaSelectionDirection(for: keyCode) {
                    return workbenchAccessibility.moveMediaGridFocus(direction, in: .playbackOverlay)
                }
                return false
            }

            switch keyCode {
            case 123:
                _ = subtitleFocusSession.requestMediaSelectionNavigation(.left)
                return true
            case 124:
                _ = subtitleFocusSession.requestMediaSelectionNavigation(.right)
                return true
            case 126:
                _ = subtitleFocusSession.requestMediaSelectionNavigation(.up)
                return true
            case 125:
                _ = subtitleFocusSession.requestMediaSelectionNavigation(.down)
                return true
            case 36, 76:
                guard subtitleFocusSession.selectedLibraryPrimaryActionVideo() != nil else {
                    return false
                }
                if !isRepeat {
                    _ = coordinator?.requestPlaybackLibraryPrimaryAction()
                }
                return true
            default:
                return false
            }
        }

        switch keyCode {
        case 126:
            if subtitleFocusSession.selectedModule?.usesSharedCueShortcuts == true {
                _ = subtitleFocusSession.requestKeyboardNavigation(.backward)
            }
            return true
        case 125:
            if subtitleFocusSession.selectedModule?.usesSharedCueShortcuts == true {
                _ = subtitleFocusSession.requestKeyboardNavigation(.forward)
            }
            return true
        case 36, 76:
            guard !isRepeat else {
                return true
            }
            if subtitleFocusSession.selectedModule?.usesSharedCueShortcuts == true {
                _ = coordinator?.requestPlaybackSubtitleFocusAction(.playFromThisCue)
            }
            return true
        case 49:
            return true
        default:
            return false
        }
    }

    func handlePlaybackStageKeyDown(
        viewModel: PlaybackViewModel,
        keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags,
        isRepeat: Bool,
        textInputState: PlaybackKeyboardTextInputState,
        shortcutKey: PlaybackShortcutKey,
        shortcuts: PlaybackShortcutKeymap,
        controllerHoldInput: ControllerInput? = nil
    ) -> Bool {
        if let handled = handlePlaybackAccessibilityKeyDown(
            keyCode: keyCode,
            modifierFlags: modifierFlags,
            isRepeat: isRepeat,
            hasMarkedText: textInputState.hasMarkedText,
            scope: .playerStage,
            isFocusedTextInput: textInputState.isEditableFocused,
            onSecondaryExit: { false }
        ) {
            return handled
        }

        guard !textInputState.isEditableFocused else {
            return false
        }

        guard let playbackShortcut = shortcuts.action(for: shortcutKey, in: .playbackStage) else {
            return false
        }

        if isTimelineScrubbing {
            return true
        }

        guard !isRepeat || playbackShortcut.allowsKeyRepeat else {
            return true
        }

        switch playbackShortcut {
        case .openTasks:
            _ = coordinator?.openTasksFromShortcut()
            return true
        case .previous:
            coordinator?.beginOrContinuePlaybackHoldFreeze(controllerInput: controllerHoldInput)
            coordinator?.goPrevious()
            return true
        case .next:
            coordinator?.beginOrContinuePlaybackHoldFreeze(controllerInput: controllerHoldInput)
            coordinator?.goNext()
            return true
        case .toggleSubtitles:
            viewModel.toggleSubtitles()
            return true
        case .repeatCue:
            _ = repeatCurrentPlaylistCue()
            return true
        case .copyScreenshot:
            viewModel.copyCurrentFrameScreenshot()
            return true
        case .toggleFullscreen:
            togglePlaybackFullscreenFromUser()
            return true
        case .playPause:
            coordinator?.togglePlaybackFromUser()
            return true
        case .openPlaybackOverlay:
            return coordinator?.openPlaybackSubtitleFocusFromUser() ?? false
        case .seekBackward:
            guard !viewModel.isPlayerEmpty, !viewModel.isOpeningNewVideo else {
                return true
            }
            coordinator?.beginOrContinuePlaybackHoldFreeze(controllerInput: controllerHoldInput)
            let seconds = Double(
                settings?.seekBackwardIntervalSeconds ?? SettingsStore.seekIntervalDefaultSeconds
            )
            viewModel.seekRelative(by: -seconds)
            return true
        case .seekForward:
            guard !viewModel.isPlayerEmpty, !viewModel.isOpeningNewVideo else {
                return true
            }
            coordinator?.beginOrContinuePlaybackHoldFreeze(controllerInput: controllerHoldInput)
            let seconds = Double(
                settings?.seekForwardIntervalSeconds ?? SettingsStore.seekIntervalDefaultSeconds
            )
            viewModel.seekRelative(by: seconds)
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
        case .toggleSidebar, .previousTab, .nextTab, .openCommandPanel,
             .saveToExcerpt, .openMoreMenu, .revealInFinder, .copyCueText,
             .copyCueGroupText, .copyDeepLink, .getInfo, .editCover,
             .markAsFinished, .markAsUnwatched, .markAsWatching,
             .editExcerptList, .copyCollage, .exportCollage:
            return false
        }
    }
}
