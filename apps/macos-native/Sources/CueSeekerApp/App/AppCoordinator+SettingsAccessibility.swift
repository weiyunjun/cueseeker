import AppKit
import CueSeekerCore
import CueSeekerPlayback
import Foundation

@MainActor
extension AppCoordinator {
    // MARK: - Settings Window Accessibility (L-07)

    var hasBlockingSettingsOpenMenu: Bool {
        settingsInterfaceLayers.menuGate.hasBlockingOpenMenu
    }

    func currentSettingsAccessibilityTargets() -> [SettingsAccessibilityTarget] {
        if settings.selectedSettingsCategory == .subtitle,
           let activeColorID = settings.activeSubtitleColorPopover
        {
            return SettingsSubtitleColorField.presetHexColors.indices.map {
                .subtitleColorPreset(activeColorID, $0)
            } + [.subtitleColorField(activeColorID)]
        }

        var targets: [SettingsAccessibilityTarget] = [
            .topbarBackButton,
            .topbarForwardButton,
        ]
        targets.append(contentsOf: SettingsCategory.allCases.map {
            .sidebarCategory($0)
        })

        switch settings.selectedSettingsCategory {
        case .general:
            for mode in AppAppearanceMode.allCases {
                targets.append(.appearanceMode(mode))
            }
            targets.append(.hdrScreenshot)
            targets.append(.searchShowCueGroup)
            targets.append(.languageDropdown)
            targets.append(.deepLinkPlayFirstSearchResult)

        case .play:
            targets.append(.playAutoPause)
            targets.append(.playAutoSwitch)
            targets.append(.numberField(.autoSwitchGap))
            for mode in PlaybackDecodeMode.allCases {
                targets.append(.decodeMode(mode))
            }

        case .shortcuts:
            let keymap = settings.playbackShortcuts.keymap
            for action in PlaybackShortcutAction.allCases where !keymap.isDefault(action) {
                targets.append(.shortcutRestoreDefault(action))
            }

        case .subtitle:
            let style = settings.srtSubtitleStyle
            targets.append(.subtitleFontDropdown)
            targets.append(.numberField(.subtitleSize))
            targets.append(.subtitleBold)
            targets.append(.subtitleItalic)
            targets.append(.subtitleColorTrigger(.textColor))
            targets.append(.numberField(.subtitleLetterSpacing))
            targets.append(.numberField(.subtitleLineSpacing))

            for alignment in SRTSubtitleStyle.HorizontalAlignment.allCases {
                targets.append(.subtitleHorizontalAlignment(alignment))
            }
            targets.append(.numberField(.subtitleMarginX))
            for alignment in SRTSubtitleStyle.VerticalAlignment.allCases {
                targets.append(.subtitleVerticalAlignment(alignment))
            }
            targets.append(.numberField(.subtitleMarginY))

            for borderType in SRTSubtitleStyle.BorderType.allCases {
                targets.append(.subtitleBorderType(borderType))
            }
            if style.borderType == .outline {
                targets.append(.subtitleColorTrigger(.outlineColor))
                targets.append(.numberField(.subtitleOutlineWidth))
            } else {
                targets.append(.subtitleColorTrigger(.backgroundColor))
                targets.append(.numberField(.subtitleBackgroundOpacity))
            }
            targets.append(.numberField(.subtitleBlur))

            targets.append(.subtitleColorTrigger(.shadowColor))
            targets.append(.numberField(.subtitleShadowOpacity))
            targets.append(.numberField(.subtitleShadowOffset))

            targets.append(.subtitleRestoreDefaults)
        case .about:
            targets.append(.aboutUpdateAction)
            targets.append(.aboutRepositoryLink)
        }

        return targets
    }

    func isSettingsAccessibilityTargetEnabled(_ target: SettingsAccessibilityTarget) -> Bool {
        switch target {
        case .topbarBackButton:
            return settings.canGoBackInSettings
        case .topbarForwardButton:
            return settings.canGoForwardInSettings
        case .playAutoSwitch:
            return settings.autoPauseAfterCueFinishesEnabled
        case .shortcutRestoreDefault(let action):
            return !settings.playbackShortcuts.keymap.isDefault(action)
        case .subtitleRestoreDefaults:
            return settings.srtSubtitleStyle != SRTSubtitleStyle()
        case .aboutUpdateAction:
            return settings.releaseUpdateState != .checking
        default:
            return true
        }
    }

    func reconcileSettingsAccessibilityFocus() {
        if settings.confirmation.session != nil
            || hasBlockingSettingsOpenMenu
            || settings.isShortcutRecording
        {
            if workbenchAccessibility.isSettingsActive {
                _ = clearSettingsAccessibility(
                    keepTextInputFocus: false,
                    keepColorPopoverOpen: false
                )
            } else {
                workbenchAccessibility.unfocusAllTextInputs(in: .settings)
                if settings.activeSubtitleColorPopover != nil {
                    settings.activeSubtitleColorPopover = nil
                }
            }
            return
        }

        guard case .page(let focused) = workbenchAccessibility.settingsFocus else {
            return
        }

        let targets = currentSettingsAccessibilityTargets()
        if !targets.contains(focused) {
            _ = clearSettingsAccessibility(
                keepTextInputFocus: false,
                keepColorPopoverOpen: false
            )
            return
        }

        if let inputKind = focused.textInputKind,
           !isSettingsAccessibilityTargetEnabled(focused) {
            workbenchAccessibility.unfocusTextInput(.settings(inputKind))
        }
    }

    @discardableResult
    func moveSettingsAccessibilityFocus(forward: Bool) -> Bool {
        let targets = currentSettingsAccessibilityTargets()
        guard let nextTarget = WorkbenchAccessibilityCoordinator.nextCyclicTarget(
            in: targets,
            current: workbenchAccessibility.focusedSettingsTarget,
            forward: forward
        ) else {
            _ = clearSettingsAccessibility(
                keepTextInputFocus: false,
                keepColorPopoverOpen: false
            )
            return false
        }

        let isEnabled = isSettingsAccessibilityTargetEnabled(nextTarget)
        workbenchAccessibility.setSettingsFocus(.page(nextTarget), isTargetEnabled: isEnabled)
        return true
    }

    @discardableResult
    func activateSettingsAccessibilityTarget(_ target: SettingsAccessibilityTarget) -> Bool {
        guard isSettingsAccessibilityTargetEnabled(target) else {
            return false
        }

        switch target {
        case .topbarBackButton:
            return settings.goBackInSettings()

        case .topbarForwardButton:
            return settings.goForwardInSettings()

        case .sidebarCategory(let category):
            _ = settings.navigateSettingsCategory(to: category)
            return true

        case .appearanceMode(let mode):
            if settings.appAppearanceMode != mode {
                settings.appAppearanceMode = mode
            }
            return true

        case .hdrScreenshot:
            settings.hdrScreenshotEnabled.toggle()
            return true

        case .searchShowCueGroup:
            settings.cueGroupPresentation.setFromUser(!settings.cueGroupPresentation.isEnabled)
            return true

        case .languageDropdown:
            workbenchAccessibility.onToggleSettingsLanguageMenu?()
            return true

        case .deepLinkPlayFirstSearchResult:
            settings.urlSchemePlayFirstSearchResultEnabled.toggle()
            return true

        case .playAutoPause:
            settings.autoPauseAfterCueFinishesEnabled.toggle()
            return true

        case .playAutoSwitch:
            settings.autoSwitchToNextCuesInPlaylistEnabled.toggle()
            return true

        case .decodeMode(let mode):
            if settings.playbackDecodeMode != mode {
                settings.playbackDecodeMode = mode
            }
            return true

        case .shortcutRestoreDefault(let action):
            settings.playbackShortcuts.reset(action)
            _ = clearSettingsAccessibility(
                keepTextInputFocus: false,
                keepColorPopoverOpen: false
            )
            return true

        case .subtitleFontDropdown:
            workbenchAccessibility.onToggleSettingsSubtitleFontMenu?()
            return true

        case .subtitleBold:
            settings.srtSubtitleStyle.isBold.toggle()
            return true

        case .subtitleItalic:
            settings.srtSubtitleStyle.isItalic.toggle()
            return true

        case .subtitleColorTrigger(let id):
            if let toggle = workbenchAccessibility.onToggleSettingsSubtitleColorPopover {
                toggle(id)
            } else {
                _ = workbenchAccessibility.clearSettingsFocus(keepTextInputFocus: false)
                settings.activeSubtitleColorPopover = settings.activeSubtitleColorPopover == id ? nil : id
            }
            return true

        case .subtitleColorField(let id):
            workbenchAccessibility.focusTextInput(.settings(.subtitleColorField(id)), isEnabled: true)
            return true

        case .subtitleColorPreset(let id, let index):
            guard SettingsSubtitleColorField.presetHexColors.indices.contains(index) else {
                return false
            }
            let hex = SettingsSubtitleColorField.presetHexColors[index]
            if let select = workbenchAccessibility.onSelectSettingsSubtitleColorPreset {
                select(id, hex)
            } else {
                settings.applySubtitlePresetColor(hex, for: id)
            }
            return true

        case .subtitleHorizontalAlignment(let alignment):
            if settings.srtSubtitleStyle.horizontalAlignment != alignment {
                settings.srtSubtitleStyle.horizontalAlignment = alignment
            }
            return true

        case .subtitleVerticalAlignment(let alignment):
            if settings.srtSubtitleStyle.verticalAlignment != alignment {
                settings.srtSubtitleStyle.verticalAlignment = alignment
            }
            return true

        case .subtitleBorderType(let borderType):
            if settings.srtSubtitleStyle.borderType != borderType {
                settings.srtSubtitleStyle.borderType = borderType
            }
            return true

        case .subtitleRestoreDefaults:
            workbenchAccessibility.unfocusAllTextInputs(in: .settings)
            settings.restoreDefaultSubtitleStyle()
            return true

        case .aboutUpdateAction:
            settings.performAboutUpdateAction()
            return true

        case .aboutRepositoryLink:
            settings.openGitHubRepository()
            return true

        case .numberField(let id):
            workbenchAccessibility.focusTextInput(.settings(.numberField(id)), isEnabled: true)
            return true
        }
    }

    // MARK: - Settings Confirmation Dialog Accessibility

    func currentSettingsDialogAccessibilityTargets() -> [WorkbenchDialogAccessibilityTarget] {
        confirmationAccessibilityTargets(for: settings.confirmation)
    }

    func reconcileSettingsDialogAccessibilityFocus() {
        guard settings.confirmation.session != nil else {
            if workbenchAccessibility.isSettingsDialogActive {
                _ = workbenchAccessibility.clearSettingsFocus(keepTextInputFocus: true)
            }
            return
        }

        if workbenchAccessibility.isSettingsActive {
            _ = clearSettingsAccessibility(
                keepTextInputFocus: false,
                keepColorPopoverOpen: false
            )
        } else {
            workbenchAccessibility.unfocusAllTextInputs(in: .settings)
            if settings.activeSubtitleColorPopover != nil {
                settings.activeSubtitleColorPopover = nil
            }
        }

        let targets = currentSettingsDialogAccessibilityTargets()
        workbenchAccessibility.reconcileSettingsFocus(
            matching: {
                if case .dialog(let target) = $0 { return target }
                return nil
            },
            validTargets: targets,
            keepTextInputFocus: true
        )
    }

    @discardableResult
    func moveSettingsDialogAccessibilityFocus(forward: Bool) -> Bool {
        guard settings.confirmation.session != nil else {
            _ = workbenchAccessibility.clearSettingsFocus(keepTextInputFocus: true)
            return false
        }
        let targets = currentSettingsDialogAccessibilityTargets()
        guard let nextTarget = WorkbenchAccessibilityCoordinator.nextCyclicTarget(
            in: targets,
            current: workbenchAccessibility.focusedSettingsDialogTarget,
            forward: forward
        ) else {
            _ = workbenchAccessibility.clearSettingsFocus(keepTextInputFocus: true)
            return false
        }

        workbenchAccessibility.setSettingsFocus(.dialog(nextTarget))
        return true
    }

    @discardableResult
    func closeSettingsDialogFromAccessibility() -> Bool {
        closeConfirmationAccessibilityDialog(in: settings.confirmation, isSettings: true)
    }

    @discardableResult
    func activateSettingsDialogAccessibilityTarget(
        _ target: WorkbenchDialogAccessibilityTarget
    ) -> Bool {
        activateConfirmationAccessibilityTarget(target, in: settings.confirmation, isSettings: true)
    }

    func handleSettingsDialogKeyDown(_ event: NSEvent) -> Bool {
        guard settings.confirmation.session != nil,
              !settingsInterfaceLayers.hasUncoveredOpenMenu
        else {
            return false
        }

        let hasMarkedText = Self.hasMarkedTextInFocusedEditor(in: event.window)
        if !hasMarkedText {
            reconcileSettingsDialogAccessibilityFocus()
        }

        return WorkbenchAccessibilityCoordinator.handleAccessibilityKeyDown(
            keyCode: event.keyCode,
            modifierFlags: event.modifierFlags,
            isRepeat: event.isARepeat,
            hasMarkedText: hasMarkedText,
            isActive: workbenchAccessibility.isSettingsDialogActive,
            isFocusedTextInput: false,
            swallowsUnfocusedReturn: true,
            moveFocus: moveSettingsDialogAccessibilityFocus,
            clearFocusRing: { workbenchAccessibility.clearSettingsFocus(keepTextInputFocus: true) },
            onSecondaryExit: closeSettingsDialogFromAccessibility,
            onActivateFocused: {
                guard let focused = workbenchAccessibility.focusedSettingsDialogTarget else {
                    return false
                }
                return activateSettingsDialogAccessibilityTarget(focused)
            }
        ) ?? false
    }

    @discardableResult
    func handleSettingsDialogControllerInput(_ input: ControllerInput) -> Bool {
        guard settings.confirmation.session != nil,
              !settingsInterfaceLayers.hasUncoveredOpenMenu,
              case .button(let button, let isRepeat) = input
        else {
            return false
        }

        return WorkbenchAccessibilityCoordinator.handleAccessibilityControllerButton(
            button,
            isRepeat: isRepeat,
            hasMarkedText: Self.hasMarkedTextInFocusedEditor(),
            isActive: workbenchAccessibility.isSettingsDialogActive,
            moveFocus: moveSettingsDialogAccessibilityFocus,
            clearFocusRing: { workbenchAccessibility.clearSettingsFocus(keepTextInputFocus: true) },
            onSecondaryExit: closeSettingsDialogFromAccessibility,
            onActivateFocused: {
                guard let focused = workbenchAccessibility.focusedSettingsDialogTarget else {
                    return false
                }
                return activateSettingsDialogAccessibilityTarget(focused)
            }
        ) ?? false
    }

    // MARK: - Settings Window Keyboard & Controller Routing

    private func dismissSettingsInputStateOnSecondaryExit() -> Bool {
        guard settings.activeSubtitleColorPopover != nil
            || workbenchAccessibility.isAnyTextInputFocused(in: .settings)
        else {
            return false
        }
        workbenchAccessibility.unfocusAllTextInputs(in: .settings)
        settings.activeSubtitleColorPopover = nil
        return true
    }

    func handleSettingsWindowKeyEquivalent(_ event: NSEvent) -> Bool {
        guard settings.isShortcutRecording else {
            return false
        }
        return settings.onShortcutRecorderKeyDown?(event) ?? false
    }

    func handleSettingsWindowKeyDown(_ event: NSEvent) -> WindowKeyDownOutcome {
        if settings.isShortcutRecording {
            let handled = settings.onShortcutRecorderKeyDown?(event) ?? false
            return handled ? .consumed() : .unhandled
        }
        if settingsInterfaceLayers.menuGate.handleKeyDown(
            keyCode: event.keyCode,
            modifierFlags: event.modifierFlags,
            isRepeat: event.isARepeat
        ) {
            return .consumed()
        }
        if settings.confirmation.session != nil {
            reconcileSettingsDialogAccessibilityFocus()
            return keyDownOutcome(for: event, activeKeyPath: \.isSettingsDialogActive) {
                handleSettingsDialogKeyDown(event)
            }
        }
        reconcileSettingsAccessibilityFocus()
        return keyDownOutcome(for: event, activeKeyPath: \.isSettingsActive) {
            handleSettingsPageKeyDown(event)
        }
    }

    @discardableResult
    private func handleSettingsPageKeyDown(_ event: NSEvent) -> Bool {
        guard !hasBlockingSettingsOpenMenu else {
            return false
        }

        let isTextInputFocused = workbenchAccessibility.focusedSettingsTarget?.textInputKind != nil
            || workbenchAccessibility.isAnyTextInputFocused(in: .settings)
            || Self.isEditableTextInputFocused(in: event.window)

        if let handled = WorkbenchAccessibilityCoordinator.handleAccessibilityKeyDown(
            keyCode: event.keyCode,
            modifierFlags: event.modifierFlags,
            isRepeat: event.isARepeat,
            hasMarkedText: Self.hasMarkedTextInFocusedEditor(in: event.window),
            isActive: workbenchAccessibility.isSettingsActive,
            isFocusedTextInput: isTextInputFocused,
            moveFocus: moveSettingsAccessibilityFocus,
            clearFocusRing: { workbenchAccessibility.clearSettingsFocus(keepTextInputFocus: true) },
            onSecondaryExit: dismissSettingsInputStateOnSecondaryExit,
            onActivateFocused: {
                guard let focused = workbenchAccessibility.focusedSettingsTarget else {
                    return false
                }
                return activateSettingsAccessibilityTarget(focused)
            }
        ) {
            return handled
        }

        if settings.activeSubtitleColorPopover != nil,
           !isTextInputFocused,
           !event.modifierFlags
               .intersection(.deviceIndependentFlagsMask)
               .contains(.command)
        {
            return true
        }
        return false
    }

    @discardableResult
    func handleSettingsControllerInput(_ input: ControllerInput) -> Bool {
        guard !hasBlockingSettingsOpenMenu else {
            return false
        }

        if settings.confirmation.session != nil {
            return handleSettingsDialogControllerInput(input)
        }

        guard !settings.isShortcutRecording,
              case .button(let button, let isRepeat) = input
        else {
            return false
        }

        return WorkbenchAccessibilityCoordinator.handleAccessibilityControllerButton(
            button,
            isRepeat: isRepeat,
            hasMarkedText: Self.hasMarkedTextInFocusedEditor(),
            isActive: workbenchAccessibility.isSettingsActive,
            moveFocus: moveSettingsAccessibilityFocus,
            clearFocusRing: { workbenchAccessibility.clearSettingsFocus(keepTextInputFocus: true) },
            onSecondaryExit: dismissSettingsInputStateOnSecondaryExit,
            onActivateFocused: {
                guard let focused = workbenchAccessibility.focusedSettingsTarget else {
                    return false
                }
                return activateSettingsAccessibilityTarget(focused)
            }
        ) ?? false
    }

    @discardableResult
    private func clearSettingsAccessibility(
        keepTextInputFocus: Bool,
        keepColorPopoverOpen: Bool
    ) -> Bool {
        let clearedFocus = workbenchAccessibility.isSettingsActive
            ? workbenchAccessibility.clearSettingsFocus(keepTextInputFocus: keepTextInputFocus)
            : false
        if !workbenchAccessibility.isSettingsActive && !keepTextInputFocus {
            workbenchAccessibility.unfocusAllTextInputs(in: .settings)
        }
        let closedPopover = !keepColorPopoverOpen && settings.activeSubtitleColorPopover != nil
        if closedPopover {
            settings.activeSubtitleColorPopover = nil
        }
        return clearedFocus || closedPopover
    }
}
