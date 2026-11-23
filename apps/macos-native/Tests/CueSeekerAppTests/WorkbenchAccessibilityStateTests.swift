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

        coordinator.setScopedFocus("settings.topbar.back", in: .settingsPage)
        #expect(sendTab(false) == true && coordinator.isFocused(.topbarSidebarToggle))
        #expect(sendTab(true) == true && coordinator.isFocused(.topbarSettingsButton))
        #expect(sendTab(false) == true && coordinator.isFocused(.topbarSidebarToggle))
        coordinator.clearMainFocus(keepTextInputFocus: true)
        #expect(sendTab(true) == true && coordinator.isFocused(.topbarSettingsButton))
        #expect(coordinator.isScopedNodeFocused("settings.topbar.back", in: .settingsPage))
        #expect(coordinator.clearMainFocus(keepTextInputFocus: true) && coordinator.mainFocus == nil)
        #expect(coordinator.isScopedNodeFocused("settings.topbar.back", in: .settingsPage))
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
        let scope = AccessibilityScope.dialog(.rename)
        var isInputFocused = false
        var closeCount = 0

        coordinator.registerTextInput(
            AccessibilityNodeID.renameNewName,
            in: scope,
            setFocused: { isInputFocused = $0 },
            isCurrentlyFocused: { isInputFocused }
        )
        coordinator.setScopedFocus(AccessibilityNodeID.renameNewName, in: scope)
        #expect(isInputFocused)

        func sendEscape(isRepeat: Bool = false, hasMarkedText: Bool = false) -> Bool? {
            WorkbenchAccessibilityCoordinator.handleAccessibilityKeyDown(
                keyCode: 53, modifierFlags: [], isRepeat: isRepeat, hasMarkedText: hasMarkedText,
                isActive: coordinator.isDialogActive,
                isFocusedTextInput: coordinator.isFocusedNodeTextInput(in: scope),
                moveFocus: { _ in true }, clearFocusRing: { coordinator.clearMainFocus(keepTextInputFocus: true) },
                onSecondaryExit: { closeCount += 1; return true }, onActivateFocused: { true }
            )
        }

        #expect(sendEscape(hasMarkedText: true) == false && coordinator.isDialogActive)
        #expect(sendEscape() == true && coordinator.mainFocus == nil)
        #expect(coordinator.isTextInputActive(AccessibilityNodeID.renameNewName, in: scope) && closeCount == 0)
        #expect(sendEscape(isRepeat: true) == true && closeCount == 0)
        #expect(sendEscape() == true && closeCount == 1)
    }

    @Test
    func snapshotSortingRespectsCrossContainerGeometryAndMultiColumnOrder() {
        let scrollContainer = ObjectIdentifier(NSObject())
        let scrollBox = CGRect(x: 20, y: 70, width: 560, height: 220)

        // Case 1: ExcerptListEditor crop state — scroll view contains only group 1 right-column form inputs;
        // footer Cancel/Save (group 0 outside scroll view) must STILL come after the scroll view.
        let cropItems: [AccessibilityGeometryItem] = [
            AccessibilityGeometryItem(
                payload: .node(AccessibilityNodeID.dialogClose),
                section: 0, containerID: nil, containerFrame: nil, group: 1,
                frame: CGRect(x: 540, y: 20, width: 28, height: 28), subOrder: 0
            ),
            AccessibilityGeometryItem(
                payload: .node("excerptEditor.cancel"),
                section: 1, containerID: nil, containerFrame: nil, group: 0,
                frame: CGRect(x: 380, y: 310, width: 80, height: 32), subOrder: 0
            ),
            AccessibilityGeometryItem(
                payload: .node("excerptEditor.save"),
                section: 1, containerID: nil, containerFrame: nil, group: 0,
                frame: CGRect(x: 472, y: 310, width: 80, height: 32), subOrder: 0
            ),
            AccessibilityGeometryItem(
                payload: .node("excerptEditor.description"),
                section: 1, containerID: scrollContainer, containerFrame: scrollBox, group: 1,
                frame: CGRect(x: 280, y: 150, width: 280, height: 96), subOrder: 0
            ),
            AccessibilityGeometryItem(
                payload: .node("excerptEditor.name"),
                section: 1, containerID: scrollContainer, containerFrame: scrollBox, group: 1,
                frame: CGRect(x: 280, y: 90, width: 280, height: 32), subOrder: 0
            ),
        ]
        #expect(
            WorkbenchAccessibilityCoordinator.resolveOrderedNodeIDs(from: cropItems) == [
                AccessibilityNodeID.dialogClose,
                "excerptEditor.name",
                "excerptEditor.description",
                "excerptEditor.cancel",
                "excerptEditor.save",
            ]
        )

        // Case 2: Multi-column same scroll container (Anki style: Front group 0, Back group 1, Location + button row group 2).
        let ankiItems: [AccessibilityGeometryItem] = [
            AccessibilityGeometryItem(
                payload: .node("anki.add.back"),
                section: 1, containerID: scrollContainer, containerFrame: scrollBox, group: 1,
                frame: CGRect(x: 310, y: 80, width: 24, height: 24), subOrder: 0
            ),
            AccessibilityGeometryItem(
                payload: .node("anki.add.front"),
                section: 1, containerID: scrollContainer, containerFrame: scrollBox, group: 0,
                frame: CGRect(x: 80, y: 80, width: 24, height: 24), subOrder: 0
            ),
            AccessibilityGeometryItem(
                payload: .node("anki.remove.front.cue"),
                section: 1, containerID: scrollContainer, containerFrame: scrollBox, group: 0,
                frame: CGRect(x: 180, y: 130, width: 20, height: 20), subOrder: 0
            ),
            AccessibilityGeometryItem(
                payload: .node("anki.chooseFolder"),
                section: 1, containerID: scrollContainer, containerFrame: scrollBox, group: 2,
                frame: CGRect(x: 520, y: 242, width: 32, height: 28), subOrder: 0
            ),
            AccessibilityGeometryItem(
                payload: .node(AccessibilityNodeID.ankiLocation),
                section: 1, containerID: scrollContainer, containerFrame: scrollBox, group: 2,
                frame: CGRect(x: 140, y: 240, width: 360, height: 32), subOrder: 0
            ),
        ]
        #expect(
            WorkbenchAccessibilityCoordinator.resolveOrderedNodeIDs(from: ankiItems) == [
                "anki.add.front",
                "anki.remove.front.cue",
                "anki.add.back",
                AccessibilityNodeID.ankiLocation,
                "anki.chooseFolder",
            ]
        )
    }

    @Test
    func livenessDecouplesFromZeroBoundsAndRangeSlotsStepCyclically() {
        let scope = AccessibilityScope.dialog(.taskPanel)
        let card0 = AccessibilityNodeID.taskCardAction("current-1")
        let card1 = AccessibilityNodeID.taskCardAction("current-2")

        // A zero-sized probe is skipped from geometric snapshots, while live mounted membership still keeps focus.
        let zeroBoundsItem = AccessibilityGeometryItem(
            payload: .node(AccessibilityNodeID.settingsAboutUpdateAction),
            section: 2, containerID: nil, containerFrame: nil, group: 0,
            frame: .zero, subOrder: 0
        )
        #expect(WorkbenchAccessibilityCoordinator.resolveOrderedNodeIDs(from: [zeroBoundsItem]).isEmpty)
        #expect(
            WorkbenchAccessibilityCoordinator.shouldPreserveScopedFocus(
                currentScope: .settingsPage,
                currentNodeID: AccessibilityNodeID.settingsAboutUpdateAction,
                activeScope: .settingsPage,
                mountedNodeIDs: [AccessibilityNodeID.settingsAboutUpdateAction],
                rangeSlotIDs: []
            )
        )
        #expect(
            !WorkbenchAccessibilityCoordinator.shouldPreserveScopedFocus(
                currentScope: .settingsPage,
                currentNodeID: AccessibilityNodeID.settingsAboutUpdateAction,
                activeScope: .settingsPage,
                mountedNodeIDs: [],
                rangeSlotIDs: []
            )
        )

        // FocusRange preserves unmounted lazy slots and orders section 0 Tabs (group 0) < Close (group 1) < cards.
        let scrollContainer = ObjectIdentifier(NSObject())
        let taskPanelItems: [AccessibilityGeometryItem] = [
            AccessibilityGeometryItem(
                payload: .node(AccessibilityNodeID.dialogClose),
                section: 0, containerID: nil, containerFrame: nil, group: 1,
                frame: CGRect(x: 560, y: 20, width: 28, height: 28), subOrder: 0
            ),
            AccessibilityGeometryItem(
                payload: .node("task.panel.tab.completed"),
                section: 0, containerID: nil, containerFrame: nil, group: 0,
                frame: CGRect(x: 310, y: 20, width: 90, height: 32), subOrder: 0
            ),
            AccessibilityGeometryItem(
                payload: .node("task.panel.tab.current"),
                section: 0, containerID: nil, containerFrame: nil, group: 0,
                frame: CGRect(x: 210, y: 20, width: 90, height: 32), subOrder: 0
            ),
            AccessibilityGeometryItem(
                payload: .range([card0, card1]),
                section: 1, containerID: scrollContainer,
                containerFrame: CGRect(x: 20, y: 70, width: 560, height: 360),
                group: 0, frame: CGRect(x: 20, y: 70, width: 560, height: 500), subOrder: 0
            ),
        ]
        let ordered = WorkbenchAccessibilityCoordinator.resolveOrderedNodeIDs(from: taskPanelItems)
        #expect(ordered == [
            "task.panel.tab.current",
            "task.panel.tab.completed",
            AccessibilityNodeID.dialogClose,
            card0,
            card1,
        ])
        #expect(WorkbenchAccessibilityCoordinator.nextCyclicTarget(in: ordered, current: card1, forward: true) == "task.panel.tab.current")
        #expect(WorkbenchAccessibilityCoordinator.nextCyclicTarget(in: ordered, current: "task.panel.tab.current", forward: false) == card1)
        #expect(
            WorkbenchAccessibilityCoordinator.shouldPreserveScopedFocus(
                currentScope: scope,
                currentNodeID: card1,
                activeScope: scope,
                mountedNodeIDs: [],
                rangeSlotIDs: [card0, card1]
            )
        )
    }

    @Test
    func viewportVisibilityGateRejectsSubthresholdEdgeClippingWhilePreservingTinyTargets() {
        let standardButton = CGRect(x: 0, y: 0, width: 120, height: 34)
        #expect(WorkbenchAccessibilityCoordinator.isRectVisibleInViewport(
            bounds: standardButton,
            visibleRect: standardButton
        ))
        // 0.5pt~1pt edge clip after wheel scroll must reject activation while keeping focus for next Tab.
        #expect(!WorkbenchAccessibilityCoordinator.isRectVisibleInViewport(
            bounds: standardButton,
            visibleRect: CGRect(x: 0, y: 0, width: 120, height: 1)
        ))
        #expect(!WorkbenchAccessibilityCoordinator.isRectVisibleInViewport(
            bounds: standardButton,
            visibleRect: .zero
        ))

        let tinyTarget = CGRect(x: 0, y: 0, width: 6, height: 6)
        #expect(WorkbenchAccessibilityCoordinator.isRectVisibleInViewport(
            bounds: tinyTarget,
            visibleRect: tinyTarget
        ))
        #expect(!WorkbenchAccessibilityCoordinator.isRectVisibleInViewport(
            bounds: tinyTarget,
            visibleRect: CGRect(x: 0, y: 0, width: 6, height: 2)
        ))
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
        #expect(!MenuInputBarrier.passesKey(isShortcut: false))
        #expect(MenuInputBarrier.passesKey(isShortcut: true))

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
