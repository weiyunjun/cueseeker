import AppKit
import CueSeekerCore
import Foundation

@MainActor
extension AppCoordinator {
    // MARK: - Reconcile & Navigation

    func activeDialogAccessibilityID() -> WorkbenchDialogAccessibilityID? {
        if confirmation.session != nil { return .confirmation }
        if let id = tasks.detailTaskID, tasks.taskDetailSnapshot(for: id) != nil { return .taskDetail }
        if tasks.isPanelOpen { return .taskPanel }
        if tasks.ankiExportSession != nil { return .ankiExport }
        if filterDialog.session != nil { return .filter }
        if library.fileDetailSession != nil { return .fileDetail }
        if let remote = library.dialogs.remoteFolderSession { return remote.accessibilityDialogID }
        if library.renameSession != nil { return .rename }
        if excerpt.listEditorSession != nil { return .excerptListEditor }
        if library.coverEditingSession != nil { return .editCover }
        return nil
    }

    var activeDialogAccessibilityScope: AccessibilityScope? {
        activeDialogAccessibilityID().map(AccessibilityScope.dialog)
    }

    var activeWorkbenchAccessibilityScope: AccessibilityScope? {
        guard !isPlaybackPageVisible,
              !playback.playbackFullscreenManager.isFullscreen,
              activeDialogAccessibilityID() == nil,
              !interfaceLayers.hasOpenDialog,
              !interfaceLayers.isCovered(.workbenchPage),
              !interfaceLayers.isFrozen(.workbenchPage)
        else {
            return nil
        }
        return .workbench
    }

    func reconcileActiveAccessibilityFocusIfNeeded() {
        switch workbenchAccessibility.mainFocus?.scope {
        case .workbench:
            reconcileWorkbenchAccessibilityFocus()
        case .dialog:
            reconcileDialogAccessibilityFocus()
        case .playerStage, .playbackOverlay, .commandPanel:
            playback.reconcileAccessibilityFocus()
        case .settingsPage, .settingsColorPopover:
            break
        case nil:
            if workbenchAccessibility.isAnyTextInputFocused(in: .mainDialog, dialogOnly: true) {
                reconcileDialogAccessibilityFocus()
            }
            if playback.chromeVisibility.isAccessibilityFocused {
                playback.chromeVisibility.setAccessibilityFocused(false)
            }
        }
        if workbenchAccessibility.settingsFocus != nil || settings.confirmation.session != nil
            || settings.hasBlockingOpenMenu || settings.isShortcutRecording
            || workbenchAccessibility.isAnyTextInputFocused(in: .settings)
            || settings.activeSubtitleColorPopover != nil
        {
            settings.reconcileAccessibilityFocus()
        }
    }

    func reconcileDialogAccessibilityFocus() {
        guard !interfaceLayers.hasUncoveredOpenMenu, let scope = activeDialogAccessibilityScope else {
            _ = workbenchAccessibility.reconcileScopedFocus(for: nil, in: .mainDialog)
            if activeDialogAccessibilityID() == nil
                && workbenchAccessibility.isAnyTextInputFocused(in: .mainDialog, dialogOnly: true)
            {
                workbenchAccessibility.unfocusAllTextInputs(in: .mainDialog, dialogOnly: true)
            }
            return
        }
        _ = workbenchAccessibility.reconcileScopedFocus(for: scope, in: .mainDialog)
    }

    func syncDialogVisibilityAccessibilityFocus(isOpen: Bool) {
        if isOpen {
            reconcileWorkbenchAccessibilityFocus()
            reconcileDialogAccessibilityFocus()
        } else {
            reconcileDialogAccessibilityFocus()
            reconcileWorkbenchAccessibilityFocus()
        }
    }

    func reconcileWorkbenchAccessibilityFocus() {
        guard workbenchAccessibility.isWorkbenchActive else {
            return
        }
        guard let scope = activeWorkbenchAccessibilityScope else {
            _ = workbenchAccessibility.clearMainFocus(keepTextInputFocus: true)
            return
        }
        _ = workbenchAccessibility.reconcileScopedFocus(for: scope, in: .mainDialog)
    }

    // MARK: - Keyboard & Controller Routing

    private func resignWorkbenchInputOrSelectionOnSecondaryExit(in targetWindow: NSWindow? = nil) -> Bool {
        if workbenchAccessibility.isTableInSelectionMode,
           let exitSelect = workbenchAccessibility.onExitTableSelectionMode
        {
            exitSelect()
            return true
        }
        if let resolvedWindow = targetWindow ?? interfaceLayers.window,
           resolvedWindow.styleMask.contains(.fullScreen)
        {
            resolvedWindow.toggleFullScreen(nil)
            return true
        }
        return false
    }

    func handleMainWindowCommandKeyEquivalent(
        _ event: NSEvent,
        in window: NSWindow
    ) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.contains(.command),
              !workbenchLayout.isVideoSizeTransitionInProgress,
              !interfaceLayers.hasOpenDialog,
              activeDialogAccessibilityID() == nil,
              isPlaybackPageVisible || playback.playbackFullscreenManager.isFullscreen,
              !CueSeekerWindow.isEditableTextInputFocused(in: window)
        else {
            return false
        }
        guard !PlaybackShortcutKey.isSystemOrWindowKey(
            keyCode: event.keyCode,
            command: flags.contains(.command),
            control: flags.contains(.control),
            option: flags.contains(.option)
        ) else {
            return false
        }
        return handlePlaybackKeyDown(
            keyCode: event.keyCode,
            modifierFlagsRawValue: flags.rawValue,
            isRepeat: event.isARepeat,
            window: window
        )
    }

    @discardableResult
    func closeTopmostDialogFromAccessibility() -> Bool {
        guard let dialogID = activeDialogAccessibilityID() else { return false }
        switch dialogID {
        case .confirmation:
            guard confirmation.session != nil else { return false }
            confirmation.session = nil
        case .settingsConfirmation:
            guard settings.confirmation.session != nil else { return false }
            settings.confirmation.session = nil
        case .taskDetail:
            guard tasks.detailTaskID != nil else { return false }
            tasks.closeTaskDetail()
        case .taskPanel:
            guard tasks.isPanelOpen else { return false }
            tasks.closePanel()
        case .ankiExport: tasks.closeAnkiExportDialog()
        case .filter: filterDialog.session = nil
        case .fileDetail: library.closeFileDetailDialog()
        case .nfs, .ftp, .smb, .webdav: library.dialogs.closeRemoteFolderDialog()
        case .rename: library.dialogs.closeRenameDialog()
        case .excerptListEditor:
            guard excerpt.listEditorSession?.isSaving != true else { return false }
            excerpt.closeExcerptListEditor()
        case .editCover:
            guard library.coverEditingSession?.isSaving != true else { return false }
            library.cancelLibraryCoverEditing()
        }
        return true
    }

    @discardableResult
    func handleDialogControllerInput(_ input: ControllerInput) -> Bool {
        guard !interfaceLayers.hasUncoveredOpenMenu, let scope = activeDialogAccessibilityScope,
              case .button(let button, let isRepeat) = input
        else { return false }
        return workbenchAccessibility.handleScopedControllerButton(
            button, isRepeat: isRepeat, scope: scope, window: interfaceLayers.window,
            onSecondaryExit: closeTopmostDialogFromAccessibility
        )
    }

    func handleMainWindowKeyDown(_ event: NSEvent, in window: NSWindow) -> WindowKeyDownOutcome {
        CueSeekerWindow.dropCoveredFirstResponderIfNeeded()
        if workbenchLayout.isVideoSizeTransitionInProgress {
            if CueSeekerWindow.isEditableTextInputFocused(in: window) {
                return .unhandled
            }
            return .consumed()
        }
        if interfaceLayers.menuGate.handleKeyDown(
            keyCode: event.keyCode,
            modifierFlags: event.modifierFlags,
            isRepeat: event.isARepeat
        ) {
            return .consumed()
        }
        let isBareEsc = AccessibilityKeyDownTooltipDecision.isBareNonRepeatEscape(event)

        if let dialogID = activeDialogAccessibilityID() {
            guard !interfaceLayers.hasUncoveredOpenMenu else { return .unhandled }
            let result = workbenchAccessibility.handleScopedKeyDown(
                event, scope: .dialog(dialogID), in: window,
                hasMarkedText: false, swallowsUnfocusedReturn: dialogID == .confirmation,
                onSecondaryExit: closeTopmostDialogFromAccessibility
            )
            return AccessibilityKeyDownTooltipDecision.outcome(
                for: event, handled: result.handled ?? false,
                wasAccessibilityActive: result.wasActive, isAccessibilityActiveNow: workbenchAccessibility.isDialogActive
            )
        }
        if interfaceLayers.hasOpenDialog { return .unhandled }

        if isPlaybackPageVisible || playback.playbackFullscreenManager.isFullscreen {
            if isBareEsc, currentPlaybackVideoPath != nil {
                playback.reconcileAccessibilityFocus()
            }
            let wasActive = workbenchAccessibility.isPlaybackActive
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let handled = handlePlaybackKeyDown(
                keyCode: event.keyCode,
                modifierFlagsRawValue: flags.rawValue,
                isRepeat: event.isARepeat,
                reconcilesAccessibilityFocus: !isBareEsc,
                window: window
            )
            return AccessibilityKeyDownTooltipDecision.outcome(
                for: event,
                handled: handled,
                wasAccessibilityActive: wasActive,
                isAccessibilityActiveNow: workbenchAccessibility.isPlaybackActive,
                isSelectAreaFocusedNow: workbenchAccessibility.isPlaybackSelectAreaFocused
            )
        }

        guard let scope = activeWorkbenchAccessibilityScope else {
            return .unhandled
        }
        let result = workbenchAccessibility.handleScopedKeyDown(
            event,
            scope: scope,
            in: window,
            hasMarkedText: CueSeekerWindow.hasMarkedTextInFocusedEditor(in: window),
            includesWindowTextFocusCheck: true,
            onSecondaryExit: { resignWorkbenchInputOrSelectionOnSecondaryExit(in: window) }
        )
        if let handled = result.handled {
            return AccessibilityKeyDownTooltipDecision.outcome(
                for: event,
                handled: handled,
                wasAccessibilityActive: result.wasActive,
                isAccessibilityActiveNow: workbenchAccessibility.isWorkbenchActive,
                isSelectAreaFocusedNow: workbenchAccessibility.isWorkbenchSelectAreaFocused
            )
        }

        let flags = event.modifierFlags
            .intersection(.deviceIndependentFlagsMask)
            .subtracting([.capsLock, .numericPad, .function])
        guard flags.intersection([.command, .control, .option, .shift]).isEmpty else {
            return .unhandled
        }
        if workbenchAccessibility.isTableInSelectionMode,
           !CueSeekerWindow.isEditableTextInputFocused(in: window),
           workbenchAccessibility.onPerformSelectionShortcutKeyCode?(event.keyCode, event.isARepeat) == true
        {
            return .consumed()
        }
        switch event.keyCode {
        case 123: return workbenchAccessibility.moveMediaGridFocus(.left, in: .workbench) ? .consumed() : .unhandled
        case 124: return workbenchAccessibility.moveMediaGridFocus(.right, in: .workbench) ? .consumed() : .unhandled
        case 125: return workbenchAccessibility.moveMediaGridFocus(.down, in: .workbench) ? .consumed() : .unhandled
        case 126: return workbenchAccessibility.moveMediaGridFocus(.up, in: .workbench) ? .consumed() : .unhandled
        default: return .unhandled
        }
    }

    @discardableResult
    func handleGlobalControllerInput(
        _ input: ControllerInput,
        isMainWindowKey: Bool,
        isSettingsWindowKey: Bool
    ) -> Bool {
        if isSettingsWindowKey {
            if settings.isWindowSizeTransitionInProgress {
                return true
            }
            if settings.hasBlockingOpenMenu {
                return settings.interfaceLayers.menuGate.routeControllerInput(input)
            }
            return settings.handleControllerInput(input)
        }

        guard isMainWindowKey else {
            return false
        }

        if workbenchLayout.isVideoSizeTransitionInProgress {
            return true
        }

        if interfaceLayers.hasUncoveredOpenMenu {
            return interfaceLayers.menuGate.routeControllerInput(input)
        }

        if activeDialogAccessibilityID() != nil {
            return handleDialogControllerInput(input)
        }

        if interfaceLayers.hasOpenDialog {
            return false
        }

        if isPlaybackPageVisible || playback.playbackFullscreenManager.isFullscreen {
            return playback.handlePlaybackControllerInput(input)
        }

        return handleWorkbenchControllerInput(input)
    }

    @discardableResult
    func handleWorkbenchControllerInput(_ input: ControllerInput) -> Bool {
        if activeDialogAccessibilityID() != nil {
            guard !interfaceLayers.hasUncoveredOpenMenu else {
                return false
            }
            return handleDialogControllerInput(input)
        }

        guard activeWorkbenchAccessibilityScope == .workbench else {
            return false
        }

        switch input {
        case .button(let button, let isRepeat):
            return workbenchAccessibility.handleScopedControllerButton(
                button,
                isRepeat: isRepeat,
                scope: .workbench,
                window: interfaceLayers.window,
                onSecondaryExit: { resignWorkbenchInputOrSelectionOnSecondaryExit(in: interfaceLayers.window) }
            )

        case .direction(let direction, _, _):
            guard !CueSeekerWindow.hasMarkedTextInFocusedEditor(in: interfaceLayers.window) else { return false }
            let mapped: PlaybackMediaSelectionDirection = switch direction {
            case .up: .up
            case .down: .down
            case .left: .left
            case .right: .right
            }
            return workbenchAccessibility.moveMediaGridFocus(mapped, in: .workbench)
        }
    }
}
