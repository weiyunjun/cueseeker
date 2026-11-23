import AppKit
import CueSeekerCore
import Foundation

@MainActor
extension AppCoordinator {
    var showsNoFolderSearchOnboarding: Bool {
        indexing.selectedFolders.isEmpty && workbenchLayout.route.heldNoFolderSurface != .search
    }

    var showsNoFolderLibraryOnboarding: Bool {
        guard library.completeLibraryFolderSummaries.isEmpty else {
            return false
        }
        if case .failed = library.completeLibraryStatus {
            return false
        }
        return indexing.selectedFolders.isEmpty
            && workbenchLayout.route.heldNoFolderSurface != .libraryRoot
    }

    var showsNoFolderExcerptOnboarding: Bool {
        excerpt.hasLoadedListOverview
            && excerpt.listOverview.lists.isEmpty
            && indexing.selectedFolders.isEmpty
            && workbenchLayout.route.heldNoFolderSurface != .excerptOverview
    }

    var showsNoFolderRecentVideosOnboarding: Bool {
        guard library.testRecentWatchingItems.isEmpty else {
            return false
        }
        if case .failed = library.testRecentWatchingStatus {
            return false
        }
        return indexing.selectedFolders.isEmpty
            && workbenchLayout.route.heldNoFolderSurface != .recent(.videos)
    }

    var showsNoFolderRecentExcerptsOnboarding: Bool {
        excerpt.hasLoadedListOverview
            && excerpt.recentListSummaries.isEmpty
            && indexing.selectedFolders.isEmpty
            && workbenchLayout.route.heldNoFolderSurface != .recent(.excerpts)
    }

    var showsFileZeroFolderStatusIndicator: Bool {
        switch currentFileStatusInfo {
        case .inProgress, .failed:
            return true
        case .idle, .completed:
            return false
        }
    }

    // MARK: - Reconcile & Navigation

    func activeDialogAccessibilityID() -> WorkbenchDialogAccessibilityID? {
        if confirmation.session != nil { return .confirmation }
        if let id = tasks.detailTaskID, tasks.taskDetailSnapshot(for: id) != nil { return .taskDetail }
        if tasks.isPanelOpen { return .taskPanel }
        if tasks.ankiExportSession != nil { return .ankiExport }
        if filterDialog.session != nil { return .filter }
        if library.fileDetailSession != nil { return .fileDetail }
        if let remote = library.remoteFolderDialog.activeSession { return remote.accessibilityDialogID }
        if library.renameSession != nil { return .rename }
        if excerpt.listEditorSession != nil { return .excerptListEditor }
        if library.coverEditingSession != nil { return .editCover }
        return nil
    }

    var activeDialogAccessibilityScope: AccessibilityScope? { activeDialogAccessibilityID().map(AccessibilityScope.dialog) }

    var activeWorkbenchAccessibilityScope: AccessibilityScope? {
        guard !isPlaybackPageVisible,
              !playbackFullscreenManager.isFullscreen,
              activeDialogAccessibilityID() == nil,
              !interfaceLayers.hasOpenDialog,
              !interfaceLayers.isCovered(.workbenchPage),
              !interfaceLayers.isFrozen(.workbenchPage)
        else {
            return nil
        }
        return .workbench
    }

    var activeSettingsAccessibilityScope: AccessibilityScope? {
        if settings.confirmation.session != nil { return .dialog(.settingsConfirmation) }
        if hasBlockingSettingsOpenMenu || settings.isShortcutRecording { return nil }
        return settings.activeSubtitleColorPopover.map(AccessibilityScope.settingsColorPopover) ?? .settingsPage
    }

    var hasBlockingSettingsOpenMenu: Bool {
        settingsInterfaceLayers.hasUncoveredOpenMenu && !settingsInterfaceLayers.menuGate.isOnlyUncoveredMenuColorPicker
    }

    func reconcileActiveAccessibilityFocusIfNeeded() {
        switch workbenchAccessibility.mainFocus?.scope {
        case .workbench:
            reconcileWorkbenchAccessibilityFocus()
        case .dialog:
            reconcileDialogAccessibilityFocus()
        case .playerStage, .playbackOverlay, .commandPanel:
            reconcilePlaybackAccessibilityFocus()
        case .settingsPage, .settingsColorPopover:
            break
        case nil:
            if workbenchAccessibility.isAnyTextInputFocused(in: .mainDialog, dialogOnly: true) { reconcileDialogAccessibilityFocus() }
            if playback.chromeVisibility.isAccessibilityFocused { playback.chromeVisibility.setAccessibilityFocused(false) }
        }
        if workbenchAccessibility.settingsFocus != nil || settings.confirmation.session != nil
            || hasBlockingSettingsOpenMenu || settings.isShortcutRecording
            || workbenchAccessibility.isAnyTextInputFocused(in: .settings) || settings.activeSubtitleColorPopover != nil
        {
            reconcileSettingsAccessibilityFocus()
        }
    }

    var activePlaybackAccessibilityScope: AccessibilityScope? {
        guard activeDialogAccessibilityID() == nil,
              !interfaceLayers.hasOpenDialog,
              !interfaceLayers.hasUncoveredOpenMenu,
              !playback.isSpeedMenuOpen,
              playback.subtitleMenu == nil,
              playback.moreMenu == nil,
              playback.excerptDestinationMenu == nil,
              currentPlaybackVideoPath != nil || playbackFullscreenManager.isFullscreen
        else {
            return nil
        }
        if let presentation = playback.commandPanelPresentation {
            return .commandPanel(presentation.page)
        }
        if let session = playback.subtitleFocusSession,
           session.state != .closed
        {
            return .playbackOverlay
        }
        if currentPlaybackVideoPath != nil {
            return .playerStage
        }
        return nil
    }

    func reconcilePlaybackAccessibilityFocus() {
        guard let focusedScope = workbenchAccessibility.focusedPlaybackScope else {
            if playback.chromeVisibility.isAccessibilityFocused {
                playback.chromeVisibility.setAccessibilityFocused(false)
            }
            return
        }
        let activeScope = activePlaybackAccessibilityScope
        if focusedScope != activeScope {
            // Keep an editable Command Panel root search field if the Command Panel just opened on root.
            _ = workbenchAccessibility.clearMainFocus(
                keepTextInputFocus: activeScope == .commandPanel(.root)
            )
        } else if let activeScope {
            _ = workbenchAccessibility.reconcileScopedFocus(for: activeScope, in: .mainDialog)
        }
        playback.chromeVisibility.setAccessibilityFocused(workbenchAccessibility.focusedPlaybackScope == .playerStage)
    }

    func reconcileDialogAccessibilityFocus() {
        guard !interfaceLayers.hasUncoveredOpenMenu, let scope = activeDialogAccessibilityScope else {
            _ = workbenchAccessibility.reconcileScopedFocus(for: nil, in: .mainDialog)
            if activeDialogAccessibilityID() == nil && workbenchAccessibility.isAnyTextInputFocused(in: .mainDialog, dialogOnly: true) {
                workbenchAccessibility.unfocusAllTextInputs(in: .mainDialog, dialogOnly: true)
            }
            return
        }
        _ = workbenchAccessibility.reconcileScopedFocus(for: scope, in: .mainDialog)
    }

    func reconcileSettingsAccessibilityFocus() {
        if settings.confirmation.session != nil {
            if settings.activeSubtitleColorPopover != nil { settings.activeSubtitleColorPopover = nil }
            _ = workbenchAccessibility.reconcileScopedFocus(
                for: hasBlockingSettingsOpenMenu ? nil : .dialog(.settingsConfirmation),
                in: .settings
            )
            return
        }
        guard let scope = activeSettingsAccessibilityScope else {
            _ = workbenchAccessibility.clearSettingsFocus(keepTextInputFocus: false)
            if settings.activeSubtitleColorPopover != nil { settings.activeSubtitleColorPopover = nil }
            return
        }
        _ = workbenchAccessibility.reconcileScopedFocus(for: scope, in: .settings)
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
              !interfaceLayers.hasOpenDialog,
              activeDialogAccessibilityID() == nil,
              isPlaybackPageVisible || playbackFullscreenManager.isFullscreen,
              !Self.isEditableTextInputFocused(in: window)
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

    // MARK: - Scoped Dialog & Settings Accessibility Routing (Step 4.1)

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
        case .ankiExport: closeAnkiExportDialog()
        case .filter: filterDialog.session = nil
        case .fileDetail: library.closeFileDetailDialog()
        case .nfs, .ftp, .smb, .webdav: closeRemoteFolderDialog()
        case .rename: closeRenameDialog()
        case .excerptListEditor:
            guard excerpt.listEditorSession?.isSaving != true else { return false }
            excerpt.closeExcerptListEditor()
        case .editCover:
            guard library.coverEditingSession?.isSaving != true else { return false }
            library.cancelLibraryCoverEditing()
        }
        return true
    }

    private func dismissSettingsInputStateOnSecondaryExit(in targetWindow: NSWindow? = nil) -> Bool {
        if settings.activeSubtitleColorPopover != nil {
            workbenchAccessibility.unfocusAllTextInputs(in: .settings, inWindow: targetWindow ?? settingsInterfaceLayers.window)
            settings.activeSubtitleColorPopover = nil
            return true
        }
        if let resolvedWindow = targetWindow ?? settingsInterfaceLayers.window,
           resolvedWindow.styleMask.contains(.fullScreen)
        {
            resolvedWindow.toggleFullScreen(nil)
            return true
        }
        return false
    }

    private func handleScopedAccessibilityKeyDown(
        _ event: NSEvent,
        scope: AccessibilityScope,
        in window: NSWindow?,
        hasMarkedText: Bool,
        swallowsUnfocusedReturn: Bool = false,
        includesWindowTextFocusCheck: Bool = false,
        onSecondaryExit: () -> Bool
    ) -> (handled: Bool?, wasActive: Bool, isFocusedTextInput: Bool) {
        if AccessibilityKeyDownTooltipDecision.isBareNonRepeatEscape(event) {
            _ = workbenchAccessibility.reconcileScopedFocus(for: scope, in: scope.windowDomain)
        }
        let wasActive = workbenchAccessibility.focusedNodeID(in: scope) != nil
        let isFocusedTextInput = workbenchAccessibility.isFocusedNodeTextInput(in: scope)
            || (includesWindowTextFocusCheck && (
                workbenchAccessibility.isAnyTextInputFocused(in: scope.windowDomain)
                    || Self.isEditableTextInputFocused(in: window)
            ))
        let handled = WorkbenchAccessibilityCoordinator.handleAccessibilityKeyDown(
            keyCode: event.keyCode, modifierFlags: event.modifierFlags, isRepeat: event.isARepeat,
            hasMarkedText: hasMarkedText, isActive: wasActive, isFocusedTextInput: isFocusedTextInput,
            swallowsUnfocusedReturn: swallowsUnfocusedReturn,
            moveFocus: { workbenchAccessibility.moveScopedFocus(forward: $0, in: scope) },
            clearFocusRing: { workbenchAccessibility.clearScopedFocus(in: scope.windowDomain, keepTextInputFocus: true) },
            onSecondaryExit: onSecondaryExit,
            onActivateFocused: { workbenchAccessibility.activateFocusedNode(in: scope) }
        )
        return (handled: handled, wasActive: wasActive, isFocusedTextInput: isFocusedTextInput)
    }

    @discardableResult
    private func handleScopedAccessibilityControllerButton(
        _ button: ControllerButton,
        isRepeat: Bool,
        scope: AccessibilityScope,
        window: NSWindow?,
        onSecondaryExit: () -> Bool
    ) -> Bool {
        let hasMarkedText = Self.hasMarkedTextInFocusedEditor(in: window)
        if !hasMarkedText {
            _ = workbenchAccessibility.reconcileScopedFocus(for: scope, in: scope.windowDomain)
        }
        return WorkbenchAccessibilityCoordinator.handleAccessibilityControllerButton(
            button, isRepeat: isRepeat, hasMarkedText: hasMarkedText,
            isActive: workbenchAccessibility.focusedNodeID(in: scope) != nil,
            moveFocus: { workbenchAccessibility.moveScopedFocus(forward: $0, in: scope) },
            clearFocusRing: { workbenchAccessibility.clearScopedFocus(in: scope.windowDomain, keepTextInputFocus: true) },
            onSecondaryExit: onSecondaryExit,
            onActivateFocused: { workbenchAccessibility.activateFocusedNode(in: scope) }
        ) ?? false
    }

    func handleSettingsWindowKeyDown(_ event: NSEvent) -> WindowKeyDownOutcome {
        if settings.shortcutRecorder.handleKey(event) { return .consumed() }
        if settingsInterfaceLayers.menuGate.handleKeyDown(keyCode: event.keyCode, modifierFlags: event.modifierFlags, isRepeat: event.isARepeat) {
            return .consumed()
        }
        guard !hasBlockingSettingsOpenMenu else { return .unhandled }
        let targetWindow = event.window ?? settingsInterfaceLayers.window

        if settings.confirmation.session != nil {
            guard !settingsInterfaceLayers.hasUncoveredOpenMenu else { return .unhandled }
            let result = handleScopedAccessibilityKeyDown(
                event, scope: .dialog(.settingsConfirmation), in: targetWindow,
                hasMarkedText: false, swallowsUnfocusedReturn: true,
                onSecondaryExit: { settings.confirmation.session = nil; return true }
            )
            return AccessibilityKeyDownTooltipDecision.outcome(
                for: event, handled: result.handled ?? false,
                wasAccessibilityActive: result.wasActive, isAccessibilityActiveNow: workbenchAccessibility.isSettingsDialogActive
            )
        }

        let scope = settings.activeSubtitleColorPopover.map(AccessibilityScope.settingsColorPopover) ?? .settingsPage
        let result = handleScopedAccessibilityKeyDown(
            event, scope: scope, in: targetWindow,
            hasMarkedText: Self.hasMarkedTextInFocusedEditor(in: targetWindow),
            includesWindowTextFocusCheck: true,
            onSecondaryExit: { dismissSettingsInputStateOnSecondaryExit(in: targetWindow) }
        )
        if let handled = result.handled {
            return AccessibilityKeyDownTooltipDecision.outcome(
                for: event, handled: handled,
                wasAccessibilityActive: result.wasActive, isAccessibilityActiveNow: workbenchAccessibility.isSettingsActive
            )
        }
        if settings.activeSubtitleColorPopover != nil, !result.isFocusedTextInput,
           !event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command)
        {
            return .consumed()
        }
        return .unhandled
    }

    @discardableResult
    func handleSettingsControllerInput(_ input: ControllerInput) -> Bool {
        guard !hasBlockingSettingsOpenMenu, case .button(let button, let isRepeat) = input else { return false }
        if settings.confirmation.session != nil {
            guard !settingsInterfaceLayers.hasUncoveredOpenMenu else { return false }
            return handleScopedAccessibilityControllerButton(
                button, isRepeat: isRepeat, scope: .dialog(.settingsConfirmation),
                window: settingsInterfaceLayers.window,
                onSecondaryExit: { settings.confirmation.session = nil; return true }
            )
        }
        guard !settings.isShortcutRecording else { return false }
        let scope = settings.activeSubtitleColorPopover.map(AccessibilityScope.settingsColorPopover) ?? .settingsPage
        return handleScopedAccessibilityControllerButton(
            button, isRepeat: isRepeat, scope: scope, window: settingsInterfaceLayers.window,
            onSecondaryExit: { dismissSettingsInputStateOnSecondaryExit(in: settingsInterfaceLayers.window) }
        )
    }

    @discardableResult
    func handleDialogControllerInput(_ input: ControllerInput) -> Bool {
        guard !interfaceLayers.hasUncoveredOpenMenu, let scope = activeDialogAccessibilityScope,
              case .button(let button, let isRepeat) = input
        else { return false }
        return handleScopedAccessibilityControllerButton(
            button, isRepeat: isRepeat, scope: scope, window: interfaceLayers.window,
            onSecondaryExit: closeTopmostDialogFromAccessibility
        )
    }

    func handleMainWindowKeyDown(_ event: NSEvent, in window: NSWindow) -> WindowKeyDownOutcome {
        dropCoveredFirstResponderIfNeeded()
        if interfaceLayers.menuGate.handleKeyDown(keyCode: event.keyCode, modifierFlags: event.modifierFlags, isRepeat: event.isARepeat) {
            return .consumed()
        }
        let isBareEsc = AccessibilityKeyDownTooltipDecision.isBareNonRepeatEscape(event)

        if let dialogID = activeDialogAccessibilityID() {
            guard !interfaceLayers.hasUncoveredOpenMenu else { return .unhandled }
            let result = handleScopedAccessibilityKeyDown(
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

        if isPlaybackPageVisible || playbackFullscreenManager.isFullscreen {
            if isBareEsc, currentPlaybackVideoPath != nil { reconcilePlaybackAccessibilityFocus() }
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
        let result = handleScopedAccessibilityKeyDown(
            event,
            scope: scope,
            in: window,
            hasMarkedText: Self.hasMarkedTextInFocusedEditor(in: window),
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
           !Self.isEditableTextInputFocused(in: window),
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
    func routeControllerInputToMenuGate(
        _ input: ControllerInput,
        menuGate: MenuGate
    ) -> Bool {
        guard menuGate.hasBlockingOpenMenu else {
            return false
        }
        switch input {
        case .direction(let direction, _, let isRepeat):
            let keyCode: UInt16
            switch direction {
            case .up: keyCode = 126
            case .down: keyCode = 125
            case .left: keyCode = 123
            case .right: keyCode = 124
            }
            _ = menuGate.routeControllerKey(keyCode, isRepeat: isRepeat)
            return true

        case .button(let button, let isRepeat):
            switch button {
            case .rightShoulder:
                _ = menuGate.routeControllerKey(MenuGate.tabKeyCode, isRepeat: isRepeat)
            case .leftShoulder:
                _ = menuGate.routeControllerKey(MenuGate.shiftTabKeyCode, isRepeat: isRepeat)
            case .south:
                _ = menuGate.routeControllerKey(36, isRepeat: isRepeat)
            case .east:
                _ = menuGate.routeControllerKey(53, isRepeat: isRepeat)
            default:
                break
            }
            return true
        }
    }

    @discardableResult
    func handleGlobalControllerInput(
        _ input: ControllerInput,
        isMainWindowKey: Bool,
        isSettingsWindowKey: Bool
    ) -> Bool {
        if isSettingsWindowKey {
            if hasBlockingSettingsOpenMenu {
                return routeControllerInputToMenuGate(input, menuGate: settingsInterfaceLayers.menuGate)
            }
            return handleSettingsControllerInput(input)
        }

        guard isMainWindowKey else {
            return false
        }

        if interfaceLayers.hasUncoveredOpenMenu {
            return routeControllerInputToMenuGate(input, menuGate: interfaceLayers.menuGate)
        }

        if activeDialogAccessibilityID() != nil {
            return handleDialogControllerInput(input)
        }

        if interfaceLayers.hasOpenDialog {
            return false
        }

        if isPlaybackPageVisible || playbackFullscreenManager.isFullscreen {
            return handlePlaybackControllerInput(input)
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
            return handleScopedAccessibilityControllerButton(
                button,
                isRepeat: isRepeat,
                scope: .workbench,
                window: interfaceLayers.window,
                onSecondaryExit: { resignWorkbenchInputOrSelectionOnSecondaryExit(in: interfaceLayers.window) }
            )

        case .direction(let direction, _, _):
            guard !Self.hasMarkedTextInFocusedEditor(in: interfaceLayers.window) else { return false }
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
