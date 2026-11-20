import AppKit
import Foundation
import Testing
@testable import CueSeekerApp

@Suite
@MainActor
struct WorkbenchAccessibilityStateTests {
    @Test
    func tabAndShiftTabEnterAtEndsWrapAroundAndPreserveOtherWindowFocus() {
        let coordinator = WorkbenchAccessibilityCoordinator()
        let targets: [WorkbenchAccessibilityTarget] = [.topbarSidebarToggle, .topbarTaskButton, .topbarSettingsButton]
        let step: (Bool) -> Bool = { forward in
            guard let next = WorkbenchAccessibilityCoordinator.nextCyclicTarget(
                in: targets, current: coordinator.focusedTarget, forward: forward
            ) else { return false }
            coordinator.setMainFocus(.workbench(next))
            return true
        }
        let sendTab: (Bool) -> Bool? = { shift in
            WorkbenchAccessibilityCoordinator.handleAccessibilityKeyDown(
                keyCode: 48, modifierFlags: shift ? [.shift] : [], isRepeat: false,
                hasMarkedText: false, isActive: coordinator.isActive, isFocusedTextInput: false,
                moveFocus: step, clearFocusRing: { coordinator.clearMainFocus(keepTextInputFocus: true) },
                onActivateFocused: { true }
            )
        }

        coordinator.setSettingsFocus(.page(.topbarBackButton))
        #expect(sendTab(false) == true && coordinator.isFocused(.topbarSidebarToggle))
        #expect(sendTab(true) == true && coordinator.isFocused(.topbarSettingsButton))
        #expect(sendTab(false) == true && coordinator.isFocused(.topbarSidebarToggle))
        coordinator.clearMainFocus(keepTextInputFocus: true)
        #expect(sendTab(true) == true && coordinator.isFocused(.topbarSettingsButton))
        #expect(coordinator.isSettingsFocused(.topbarBackButton))
        #expect(coordinator.clearMainFocus(keepTextInputFocus: true) && coordinator.mainFocus == nil)
        #expect(coordinator.isSettingsFocused(.topbarBackButton))
    }

    @Test
    func removingFocusedTargetFromListExitsAccessibilityState() {
        let coordinator = WorkbenchAccessibilityCoordinator()
        let matchWorkbench: (MainWindowAccessibilityFocus) -> WorkbenchAccessibilityTarget? = {
            if case .workbench(let target) = $0 { return target }
            return nil
        }
        coordinator.setMainFocus(.workbench(.toolbarSearchClearButton))
        #expect(!coordinator.reconcileMainFocus(matching: matchWorkbench, validTargets: [.toolbarSearchField, .toolbarSearchClearButton]))
        #expect(coordinator.isFocused(.toolbarSearchClearButton))
        #expect(coordinator.reconcileMainFocus(matching: matchWorkbench, validTargets: [.toolbarSearchField]))
        #expect(coordinator.mainFocus == nil)
    }

    @Test
    func firstEscapeClearsRingKeepingTextInputFocusAndSecondEscapeCloses() {
        let coordinator = WorkbenchAccessibilityCoordinator()
        var isInputFocused = false
        var closeCount = 0

        coordinator.registerTextInput(.dialog(.renameNewName), setFocused: { isInputFocused = $0 }, isCurrentlyFocused: { isInputFocused })
        coordinator.setMainFocus(.dialog(id: .rename, target: .renameNewNameField))
        #expect(isInputFocused)

        func sendEscape(isRepeat: Bool = false, hasMarkedText: Bool = false) -> Bool? {
            WorkbenchAccessibilityCoordinator.handleAccessibilityKeyDown(
                keyCode: 53, modifierFlags: [], isRepeat: isRepeat, hasMarkedText: hasMarkedText,
                isActive: coordinator.isDialogActive,
                isFocusedTextInput: coordinator.focusedDialogTarget?.dialogTextInputKind != nil,
                moveFocus: { _ in true }, clearFocusRing: { coordinator.clearMainFocus(keepTextInputFocus: true) },
                onSecondaryExit: { closeCount += 1; return true }, onActivateFocused: { true }
            )
        }

        #expect(sendEscape(hasMarkedText: true) == false && coordinator.isDialogActive)
        #expect(sendEscape() == true && coordinator.mainFocus == nil)
        #expect(coordinator.isTextInputActive(.dialog(.renameNewName)) && closeCount == 0)
        #expect(sendEscape(isRepeat: true) == true && closeCount == 0)
        #expect(sendEscape() == true && closeCount == 1)
    }

    @Test
    func scopedCardActionRegistryEnforcesOwnerTokenAcrossScopes() {
        let coordinator = WorkbenchAccessibilityCoordinator()
        let oldObject = NSObject()
        let currentObject = NSObject()
        let oldOwner = ObjectIdentifier(oldObject)
        let currentOwner = ObjectIdentifier(currentObject)
        var activated = ""

        coordinator.registerCardAction(scope: .mediaCard, id: "card-1", ownerToken: oldOwner) { activated = "old" }
        coordinator.registerCardAction(scope: .mediaCard, id: "card-1", ownerToken: currentOwner) { activated = "media" }
        coordinator.registerCardAction(scope: .commandPanelCard, id: "card-1", ownerToken: currentOwner) { activated = "panel" }

        coordinator.unregisterCardAction(scope: .mediaCard, id: "card-1", ownerToken: oldOwner)
        #expect(coordinator.activateCardAction(scope: .mediaCard, id: "card-1") && activated == "media")
        #expect(coordinator.activateCardAction(scope: .commandPanelCard, id: "card-1") && activated == "panel")
    }

    @Test
    func imeEscapeGuardBlocksSameBeatCancellationAndSingleTrailingEscape() {
        var guardState = IMECompositionEscapeGuard()

        // Same-beat cancelOperation after markedText flips false during keyDown(53).
        guardState.beginKeyDownDispatch(hadMarkedText: true)
        guardState.noteMarkedTextTransition(hadMarkedText: true, hasMarkedTextNow: false, fromCommit: false, now: 10.0)
        #expect(guardState.isSuppressingCancellation(now: 10.0))
        guardState.endKeyDownDispatch(keyCode: 53, hasMarkedTextNow: false, now: 10.002)

        // One trailing Esc within grace interval is swallowed; the subsequent real Esc passes.
        let swallowedTrailing = guardState.consumeTrailingEscapeIfRecentlyCancelled(keyCode: 53, modifierFlags: [], isRepeat: false, now: 10.010)
        let allowedNext = guardState.consumeTrailingEscapeIfRecentlyCancelled(keyCode: 53, modifierFlags: [], isRepeat: false, now: 10.015)
        #expect(swallowedTrailing)
        #expect(!allowedNext)

        // Committing text via insertText never leaves trailing Esc suppression armed.
        guardState.beginKeyDownDispatch(hadMarkedText: true)
        guardState.noteMarkedTextTransition(hadMarkedText: true, hasMarkedTextNow: false, fromCommit: true, now: 20.0)
        guardState.endKeyDownDispatch(keyCode: 36, hasMarkedTextNow: false, now: 20.001)
        let suppressesAfterCommit = guardState.isSuppressingCancellation(now: 20.005)
        let swallowedAfterCommit = guardState.consumeTrailingEscapeIfRecentlyCancelled(keyCode: 53, modifierFlags: [], isRepeat: false, now: 20.005)
        #expect(!suppressesAfterCommit)
        #expect(!swallowedAfterCommit)
    }

    @Test
    func tooltipDecisionPreservesOnlyNonSelectTabAndSingleRingClearEscape() {
        #expect(AccessibilityKeyDownTooltipDecision.preservesTooltip(
            keyCode: MenuGate.tabKeyCode,
            modifierFlags: [],
            isRepeat: false,
            wasAccessibilityActive: false,
            isAccessibilityActiveNow: true,
            isSelectAreaFocusedNow: false
        ))
        #expect(!AccessibilityKeyDownTooltipDecision.preservesTooltip(
            keyCode: MenuGate.tabKeyCode,
            modifierFlags: [.shift],
            isRepeat: false,
            wasAccessibilityActive: true,
            isAccessibilityActiveNow: true,
            isSelectAreaFocusedNow: true
        ))
        #expect(AccessibilityKeyDownTooltipDecision.preservesTooltip(
            keyCode: 53,
            modifierFlags: [],
            isRepeat: false,
            wasAccessibilityActive: true,
            isAccessibilityActiveNow: false,
            isSelectAreaFocusedNow: true
        ))
        #expect(!AccessibilityKeyDownTooltipDecision.preservesTooltip(
            keyCode: 53,
            modifierFlags: [],
            isRepeat: true,
            wasAccessibilityActive: true,
            isAccessibilityActiveNow: false,
            isSelectAreaFocusedNow: false
        ))
        #expect(!AccessibilityKeyDownTooltipDecision.preservesTooltip(
            keyCode: 53,
            modifierFlags: [],
            isRepeat: false,
            wasAccessibilityActive: false,
            isAccessibilityActiveNow: false,
            isSelectAreaFocusedNow: false
        ))
    }

    @Test
    func menuGateBlocksNonCommandKeysExceptColorPickerAndRespectsCoverage() {
        let layers = InterfaceLayerRegistry()
        var receivedKeys: [UInt16] = []

        let colorSession = layers.menuGate.open(
            MenuGate.Client(
                owner: .workbenchPage,
                kind: .colorPicker,
                window: { nil },
                isPointerOnMenu: { _ in false },
                handleKey: { keyCode, _ in receivedKeys.append(keyCode); return true },
                dismiss: { _ in }
            )
        )
        #expect(layers.menuGate.isOnlyUncoveredMenuColorPicker)
        #expect(!layers.menuGate.hasBlockingOpenMenu)
        #expect(!layers.menuGate.handleKeyDown(keyCode: 53, modifierFlags: [], isRepeat: false))
        colorSession.close()

        let menuSession = layers.menuGate.open(
            MenuGate.Client(
                owner: .workbenchPage,
                kind: .cardMenu,
                window: { nil },
                isPointerOnMenu: { _ in false },
                handleKey: { keyCode, _ in receivedKeys.append(keyCode); return keyCode == 53 },
                dismiss: { _ in }
            )
        )
        #expect(layers.menuGate.hasBlockingOpenMenu)
        #expect(layers.menuGate.handleKeyDown(keyCode: MenuGate.tabKeyCode, modifierFlags: [.shift], isRepeat: false))
        #expect(receivedKeys.last == MenuGate.shiftTabKeyCode)
        // Non-⌘ keys without explicit handler are still swallowed by the open menu barrier; ⌘ passes.
        #expect(layers.menuGate.handleKeyDown(keyCode: 0, modifierFlags: [], isRepeat: false))
        #expect(!layers.menuGate.handleKeyDown(keyCode: 40, modifierFlags: [.command], isRepeat: false))

        layers.setOpen(.dialog, true)
        #expect(!layers.menuGate.hasBlockingOpenMenu)
        #expect(!layers.menuGate.handleKeyDown(keyCode: 53, modifierFlags: [], isRepeat: false))
        layers.setOpen(.dialog, false)
        menuSession.close()
    }
}
