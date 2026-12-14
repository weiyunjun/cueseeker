import AppKit
import Carbon.HIToolbox
import CueSeekerCore
import Foundation
import Testing
@testable import CueSeekerApp

@Suite
@MainActor
struct WorkbenchAccessibilityStateTests {
    @Test
    func tabAndShiftTabEnterAtEndsWrapAroundAndPreserveOtherWindowFocus() {
        let coordinator = WorkbenchAccessibilityCoordinator()
        let slotIDs = [
            "workbench.topbar.sidebarToggle",
            "workbench.topbar.tasks",
            "workbench.topbar.settings",
        ]
        let step: (Bool) -> Bool = { forward in
            guard let next = WorkbenchAccessibilityCoordinator.nextCyclicTarget(
                in: slotIDs, current: coordinator.focusedNodeID(in: .workbench), forward: forward
            ) else { return false }
            coordinator.setScopedFocus(next, in: .workbench)
            return true
        }
        let sendTab: (Bool) -> Bool? = { shift in
            WorkbenchAccessibilityCoordinator.handleAccessibilityKeyDown(
                keyCode: 48, modifierFlags: shift ? [.shift] : [], isRepeat: false,
                hasMarkedText: false, isActive: coordinator.isWorkbenchActive, isFocusedTextInput: false,
                moveFocus: step, clearFocusRing: { coordinator.clearMainFocus(keepTextInputFocus: true) },
                onActivateFocused: { true }
            )
        }

        coordinator.setScopedFocus("settings.topbar.back", in: .settingsPage)
        #expect(sendTab(false) == true && coordinator.isScopedNodeFocused(slotIDs[0], in: .workbench))
        #expect(sendTab(true) == true && coordinator.isScopedNodeFocused(slotIDs[2], in: .workbench))
        #expect(sendTab(false) == true && coordinator.isScopedNodeFocused(slotIDs[0], in: .workbench))
        #expect(coordinator.isWorkbenchActive && !coordinator.isDialogActive)
        coordinator.clearMainFocus(keepTextInputFocus: true)
        #expect(sendTab(true) == true && coordinator.isScopedNodeFocused(slotIDs[2], in: .workbench))
        #expect(coordinator.isScopedNodeFocused("settings.topbar.back", in: .settingsPage))
        #expect(coordinator.clearMainFocus(keepTextInputFocus: true) && coordinator.mainFocus == nil)
        #expect(coordinator.isScopedNodeFocused("settings.topbar.back", in: .settingsPage))
    }

    @Test
    func removingFocusedTargetFromListExitsAccessibilityState() {
        let coordinator = WorkbenchAccessibilityCoordinator()
        coordinator.setScopedFocus(AccessibilityNodeID.workbenchToolbarSearchClear, in: .workbench)
        #expect(WorkbenchAccessibilityCoordinator.shouldPreserveScopedFocus(
            currentScope: .workbench,
            currentNodeID: AccessibilityNodeID.workbenchToolbarSearchClear,
            activeScope: .workbench,
            mountedNodeIDs: [AccessibilityNodeID.workbenchToolbarSearchField, AccessibilityNodeID.workbenchToolbarSearchClear],
            rangeSlotIDs: []
        ))
        #expect(!WorkbenchAccessibilityCoordinator.shouldPreserveScopedFocus(
            currentScope: .workbench,
            currentNodeID: AccessibilityNodeID.workbenchToolbarSearchClear,
            activeScope: .workbench,
            mountedNodeIDs: [AccessibilityNodeID.workbenchToolbarSearchField],
            rangeSlotIDs: []
        ))
        #expect(coordinator.reconcileScopedFocus(for: .workbench, in: .mainDialog))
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
            setFocused: { focused, _ in isInputFocused = focused },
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
    func playbackScopesOrderSectionsAndIsolateSelectAreasAndCommandPanelSearchArbitration() {
        #expect(AccessibilityScope.playerStage.isPlayback && AccessibilityScope.playerStage.windowDomain == .mainDialog)
        #expect(AccessibilityScope.playbackOverlay.isPlayback && AccessibilityScope.playbackOverlay.windowDomain == .mainDialog)
        #expect(AccessibilityScope.commandPanel(.root).isPlayback && AccessibilityScope.commandPanel(.recentVideos).windowDomain == .mainDialog)
        #expect(!AccessibilityScope.workbench.isPlayback && !AccessibilityScope.dialog(.rename).isPlayback)

        // L-07 Player Stage orders section 0 (Return < AppEntries), section 1 (CueQueue: Auto Pause -> Auto Switch -> - -> +), section 2 (group 0 TimeMode -> group 1 Chrome controls).
        let playerItems: [AccessibilityGeometryItem] = [
            AccessibilityGeometryItem(
                payload: .node(AccessibilityNodeID.playerFullscreen),
                section: 2, containerID: nil, containerFrame: nil, group: 1,
                frame: CGRect(x: 900, y: 660, width: 32, height: 32), subOrder: 0
            ),
            AccessibilityGeometryItem(
                payload: .node(AccessibilityNodeID.playerPlayPause),
                section: 2, containerID: nil, containerFrame: nil, group: 1,
                frame: CGRect(x: 32, y: 660, width: 32, height: 32), subOrder: 0
            ),
            AccessibilityGeometryItem(
                payload: .node(AccessibilityNodeID.playerTimeMode),
                section: 2, containerID: nil, containerFrame: nil, group: 0,
                frame: CGRect(x: 912, y: 626, width: 52, height: 22), subOrder: 0
            ),
            AccessibilityGeometryItem(
                payload: .node(AccessibilityNodeID.playerAutoSwitchGapIncrease),
                section: 1, containerID: nil, containerFrame: nil, group: 0,
                frame: CGRect(x: 334, y: 585, width: 22, height: 22), subOrder: 0
            ),
            AccessibilityGeometryItem(
                payload: .node(AccessibilityNodeID.playerAutoSwitchGapDecrease),
                section: 1, containerID: nil, containerFrame: nil, group: 0,
                frame: CGRect(x: 244, y: 585, width: 22, height: 22), subOrder: 0
            ),
            AccessibilityGeometryItem(
                payload: .node(AccessibilityNodeID.playerAutoSwitch),
                section: 1, containerID: nil, containerFrame: nil, group: 0,
                frame: CGRect(x: 132, y: 582, width: 100, height: 28), subOrder: 0
            ),
            AccessibilityGeometryItem(
                payload: .node(AccessibilityNodeID.playerAutoPause),
                section: 1, containerID: nil, containerFrame: nil, group: 0,
                frame: CGRect(x: 28, y: 582, width: 96, height: 28), subOrder: 0
            ),
            AccessibilityGeometryItem(
                payload: .node(AccessibilityNodeID.playerSettings),
                section: 0, containerID: nil, containerFrame: nil, group: 1,
                frame: CGRect(x: 900, y: 12, width: 28, height: 28), subOrder: 0
            ),
            AccessibilityGeometryItem(
                payload: .node(AccessibilityNodeID.playerReturn),
                section: 0, containerID: nil, containerFrame: nil, group: 0,
                frame: CGRect(x: 72, y: 12, width: 28, height: 28), subOrder: 0
            ),
        ]
        #expect(WorkbenchAccessibilityCoordinator.resolveOrderedNodeIDs(from: playerItems) == [
            AccessibilityNodeID.playerReturn,
            AccessibilityNodeID.playerSettings,
            AccessibilityNodeID.playerAutoPause,
            AccessibilityNodeID.playerAutoSwitch,
            AccessibilityNodeID.playerAutoSwitchGapDecrease,
            AccessibilityNodeID.playerAutoSwitchGapIncrease,
            AccessibilityNodeID.playerTimeMode,
            AccessibilityNodeID.playerPlayPause,
            AccessibilityNodeID.playerFullscreen,
        ])

        // L-09 Command Panel Root orders section 0 Search (subOrder 0 -> 1), section 1 options range, section 2 Footer.
        let searchContainer = ObjectIdentifier(NSObject())
        let rootScope = AccessibilityScope.commandPanel(.root)
        let option0 = AccessibilityNodeID.commandPanelRootOption(0)
        let option1 = AccessibilityNodeID.commandPanelRootOption(1)
        let closeFooter = AccessibilityNodeID.playbackFooterAction(surface: .commandPanel, actionID: .close)
        let openFooter = AccessibilityNodeID.playbackFooterAction(surface: .commandPanel, actionID: .open)
        let commandPanelItems: [AccessibilityGeometryItem] = [
            AccessibilityGeometryItem(
                payload: .node(openFooter),
                section: 2, containerID: nil, containerFrame: nil, group: 0,
                frame: CGRect(x: 520, y: 360, width: 70, height: 28), subOrder: 0
            ),
            AccessibilityGeometryItem(
                payload: .node(closeFooter),
                section: 2, containerID: nil, containerFrame: nil, group: 0,
                frame: CGRect(x: 440, y: 360, width: 70, height: 28), subOrder: 0
            ),
            AccessibilityGeometryItem(
                payload: .range([option0, option1]),
                section: 1, containerID: nil, containerFrame: nil, group: 0,
                frame: CGRect(x: 20, y: 90, width: 570, height: 120), subOrder: 0
            ),
            AccessibilityGeometryItem(
                payload: .node(AccessibilityNodeID.commandPanelSearchClear),
                section: 0, containerID: searchContainer,
                containerFrame: CGRect(x: 20, y: 20, width: 570, height: 36),
                group: 0, frame: CGRect(x: 556, y: 26, width: 24, height: 24), subOrder: 1
            ),
            AccessibilityGeometryItem(
                payload: .node(AccessibilityNodeID.commandPanelSearchField),
                section: 0, containerID: searchContainer,
                containerFrame: CGRect(x: 20, y: 20, width: 570, height: 36),
                group: 0, frame: CGRect(x: 20, y: 20, width: 570, height: 36), subOrder: 0
            ),
        ]
        #expect(WorkbenchAccessibilityCoordinator.resolveOrderedNodeIDs(from: commandPanelItems) == [
            AccessibilityNodeID.commandPanelSearchField,
            AccessibilityNodeID.commandPanelSearchClear,
            option0,
            option1,
            closeFooter,
            openFooter,
        ])

        // Verify coordinator transitions, PlayerStage callback, Select area isolation, and Esc/Return arbitration.
        let coordinator = WorkbenchAccessibilityCoordinator()
        var playerStageActive = false
        var isSearchFocused = true
        var secondaryExitCount = 0
        coordinator.onMainFocusChanged = { focus in
            playerStageActive = focus?.scope == .playerStage
        }
        coordinator.registerTextInput(
            AccessibilityNodeID.commandPanelSearchField,
            in: rootScope,
            setFocused: { focused, _ in isSearchFocused = focused },
            isCurrentlyFocused: { isSearchFocused }
        )

        coordinator.setScopedFocus(AccessibilityNodeID.playerPlayPause, in: .playerStage)
        #expect(playerStageActive && coordinator.isPlaybackActive && !coordinator.isPlaybackSelectAreaFocused)

        coordinator.setScopedFocus(AccessibilityNodeID.commandPanelSearchField, in: rootScope)
        #expect(!playerStageActive && !coordinator.isPlaybackSelectAreaFocused && isSearchFocused)
        #expect(
            WorkbenchAccessibilityCoordinator.handleAccessibilityKeyDown(
                keyCode: 36, modifierFlags: [], isRepeat: false, hasMarkedText: false,
                isActive: coordinator.focusedPlaybackScope == rootScope,
                isFocusedTextInput: true, activatesTextInputOnReturn: true,
                moveFocus: { _ in true }, clearFocusRing: { coordinator.clearMainFocus(keepTextInputFocus: true) },
                onSecondaryExit: { secondaryExitCount += 1; return true }, onActivateFocused: { true }
            ) == true && coordinator.isScopedNodeFocused(AccessibilityNodeID.commandPanelSearchField, in: rootScope)
        )
        #expect(
            WorkbenchAccessibilityCoordinator.handleAccessibilityKeyDown(
                keyCode: 53, modifierFlags: [], isRepeat: false, hasMarkedText: false,
                isActive: coordinator.focusedPlaybackScope == rootScope,
                isFocusedTextInput: true, activatesTextInputOnReturn: true,
                moveFocus: { _ in true }, clearFocusRing: { coordinator.clearMainFocus(keepTextInputFocus: true) },
                onSecondaryExit: { secondaryExitCount += 1; return true }, onActivateFocused: { true }
            ) == true && coordinator.mainFocus == nil && isSearchFocused && secondaryExitCount == 0
        )

        coordinator.setScopedFocus(option1, in: rootScope)
        #expect(!isSearchFocused && coordinator.isPlaybackSelectAreaFocused)
        #expect(AccessibilityNodeID.commandPanelRootOptionOrdinal(from: option1) == 1)

        coordinator.setScopedFocus(openFooter, in: rootScope)
        #expect(!coordinator.isPlaybackSelectAreaFocused)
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
    func menuGateEnforcesExactModifiersAndSupportsCommandToggleShortcuts() {
        #expect(!MenuInputBarrier.passesKey(isShortcut: false))
        #expect(MenuInputBarrier.passesKey(isShortcut: true))

        let layers = InterfaceLayerRegistry()
        var receivedKeys: [(keyCode: UInt16, modifiers: NSEvent.ModifierFlags)] = []

        let colorSession = layers.menuGate.open(
            MenuGate.Client(
                owner: .workbenchPage,
                kind: .colorPicker,
                window: { nil },
                isPointerOnMenu: { _ in false },
                handleKey: { keyCode, modifiers, _ in
                    receivedKeys.append((keyCode, modifiers))
                    return true
                },
                dismiss: { _ in }
            )
        )
        #expect(layers.menuGate.isOnlyUncoveredMenuColorPicker)
        #expect(!layers.menuGate.hasBlockingOpenMenu)
        #expect(!layers.menuGate.handleKeyDown(keyCode: 53, modifierFlags: [], isRepeat: false))
        colorSession.close()

        let highlight = MenuHighlightModel()
        highlight.open(selectablePositions: [0, 1, 2])
        var activatedCount = 0
        var dismissCount = 0
        let toggleShortcut = PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_S), command: true)

        let menuSession = layers.menuGate.open(
            MenuGate.Client(
                owner: .workbenchPage,
                kind: .excerptDestinationMenu,
                window: { nil },
                isPointerOnMenu: { _ in false },
                handleKey: { keyCode, modifiers, isRepeat in
                    receivedKeys.append((keyCode, modifiers))
                    if PlaybackShortcutKey(keyCode: keyCode, modifierFlags: modifiers) == toggleShortcut {
                        if !isRepeat { dismissCount += 1 }
                        return true
                    }
                    return highlight.handleStandardMenuKey(
                        keyCode: keyCode,
                        modifierFlags: modifiers,
                        onActivate: { if !isRepeat { activatedCount += 1 } },
                        onDismiss: { if !isRepeat { dismissCount += 1 } }
                    )
                },
                dismiss: { _ in }
            )
        )
        #expect(layers.menuGate.hasBlockingOpenMenu)
        // Holding Tab and pressing/releasing Shift switches traversal direction in real time
        #expect(layers.menuGate.handleKeyDown(keyCode: MenuGate.tabKeyCode, modifierFlags: [], isRepeat: false))
        #expect(highlight.accessibilityPosition == 0)
        #expect(layers.menuGate.handleKeyDown(keyCode: MenuGate.tabKeyCode, modifierFlags: [], isRepeat: true))
        #expect(highlight.accessibilityPosition == 1)
        #expect(layers.menuGate.handleKeyDown(keyCode: MenuGate.tabKeyCode, modifierFlags: [.shift], isRepeat: true))
        #expect(receivedKeys.last?.keyCode == MenuGate.tabKeyCode)
        #expect(receivedKeys.last?.modifiers == [.shift])
        #expect(highlight.accessibilityPosition == 0)
        #expect(layers.menuGate.handleKeyDown(keyCode: MenuGate.tabKeyCode, modifierFlags: [.shift], isRepeat: true))
        #expect(highlight.accessibilityPosition == 2)

        // Modified navigation/confirm/escape keys are swallowed without moving, activating, or dismissing
        #expect(layers.menuGate.handleKeyDown(keyCode: 125, modifierFlags: [.option], isRepeat: false))
        #expect(layers.menuGate.handleKeyDown(keyCode: 36, modifierFlags: [.option], isRepeat: false))
        #expect(layers.menuGate.handleKeyDown(keyCode: 49, modifierFlags: [.shift], isRepeat: false))
        #expect(layers.menuGate.handleKeyDown(keyCode: 53, modifierFlags: [.option], isRepeat: false))
        #expect(layers.menuGate.handleKeyDown(keyCode: MenuGate.tabKeyCode, modifierFlags: [.control], isRepeat: false))
        #expect(highlight.accessibilityPosition == 2)
        #expect(activatedCount == 0)
        #expect(dismissCount == 0)

        // Non-⌘ keys without explicit handler are still swallowed by the open menu barrier
        #expect(layers.menuGate.handleKeyDown(keyCode: UInt16(kVK_ANSI_S), modifierFlags: [], isRepeat: false))
        #expect(dismissCount == 0)

        // Unmatched ⌘ keys pass the barrier; repeat ⌘S is consumed without dismissing; non-repeat ⌘S closes
        #expect(!layers.menuGate.handleKeyDown(keyCode: UInt16(kVK_ANSI_B), modifierFlags: [.command], isRepeat: false))
        #expect(!layers.menuGate.handleKeyDown(keyCode: UInt16(kVK_ANSI_S), modifierFlags: [.command, .shift], isRepeat: false))
        #expect(layers.menuGate.handleKeyDown(keyCode: UInt16(kVK_ANSI_S), modifierFlags: [.command], isRepeat: true))
        #expect(dismissCount == 0)
        #expect(layers.menuGate.handleKeyDown(keyCode: UInt16(kVK_ANSI_S), modifierFlags: [.command], isRepeat: false))
        #expect(dismissCount == 1)

        layers.setOpen(.dialog, true)
        #expect(!layers.menuGate.hasBlockingOpenMenu)
        #expect(!layers.menuGate.handleKeyDown(keyCode: 53, modifierFlags: [], isRepeat: false))
        layers.setOpen(.dialog, false)
        menuSession.close()
    }

    @Test
    func openingHigherLayerDismissesLowerMenusAndClearsUncoveredMenuState() {
        let layers = InterfaceLayerRegistry()
        var workbenchDismissForwardings: [Bool] = []
        let workbenchSession = layers.menuGate.open(
            MenuGate.Client(
                owner: .workbenchPage,
                kind: .cardMenu,
                window: { nil },
                isPointerOnMenu: { _ in false },
                handleKey: { _, _, _ in false },
                dismiss: { workbenchDismissForwardings.append($0) }
            )
        )
        #expect(layers.hasUncoveredOpenMenu)
        #expect(layers.menuGate.hasBlockingOpenMenu)
        #expect(layers.menuGate.isOpen(.cardMenu))

        layers.setOpen(.playbackPage, true)
        #expect(workbenchDismissForwardings == [false])
        #expect(!layers.hasUncoveredOpenMenu)
        #expect(!layers.menuGate.hasBlockingOpenMenu)
        #expect(!layers.menuGate.isOpen(.cardMenu))

        layers.setOpen(.playbackPage, false)
        workbenchSession.close()
        #expect(!layers.hasUncoveredOpenMenu)
        #expect(workbenchDismissForwardings == [false])

        layers.setOpen(.dialog, true)
        var dialogDismissCount = 0
        let dialogSession = layers.menuGate.open(
            MenuGate.Client(
                owner: .dialog,
                kind: .cardMenu,
                window: { nil },
                isPointerOnMenu: { _ in false },
                handleKey: { _, _, _ in false },
                dismiss: { _ in dialogDismissCount += 1 }
            )
        )
        #expect(layers.hasUncoveredOpenMenu)
        layers.setOpen(.commandPanel, true)
        #expect(dialogDismissCount == 0)
        #expect(layers.hasUncoveredOpenMenu)

        layers.setOpen(.stackedDialog, true)
        #expect(dialogDismissCount == 1)
        #expect(!layers.hasUncoveredOpenMenu)
        dialogSession.close()

        var stackedDismissCount = 0
        let stackedSession = layers.menuGate.open(
            MenuGate.Client(
                owner: .stackedDialog,
                kind: .tableRowMenu,
                window: { nil },
                isPointerOnMenu: { _ in false },
                handleKey: { _, _, _ in false },
                dismiss: { _ in stackedDismissCount += 1 }
            )
        )
        #expect(layers.hasUncoveredOpenMenu)
        layers.menuGate.dismissAllOpenMenus()
        #expect(stackedDismissCount == 1)
        #expect(!layers.hasUncoveredOpenMenu)
        #expect(!layers.menuGate.hasBlockingOpenMenu)
        stackedSession.close()
    }

    @Test
    func compactSubtitleTableRangeStepsInConstantTimeAndSkipsUnavailableSlots() {
        let normalRange = SubtitleTableAccessibilityRange(
            hasHeaderSelectAll: true,
            rowCount: 100_000,
            isSelectionMode: false,
            unavailableRows: [1]
        )
        #expect(normalRange.firstSlotID() == AccessibilityNodeID.workbenchTableHeaderCheckbox)
        #expect(normalRange.lastSlotID() == AccessibilityNodeID.workbenchTableRowActionButton(99_999))
        #expect(normalRange.contains(AccessibilityNodeID.workbenchTableRowCueText(0)))
        #expect(!normalRange.contains(AccessibilityNodeID.workbenchTableRowCheckbox(1)))
        #expect(!normalRange.contains(AccessibilityNodeID.workbenchTableRowCueText(1)))
        #expect(normalRange.contains(AccessibilityNodeID.workbenchTableRowActionButton(1)))

        #expect(normalRange.step(from: AccessibilityNodeID.workbenchTableHeaderCheckbox, forward: true)
            == AccessibilityNodeID.workbenchTableRowCheckbox(0))
        #expect(normalRange.step(from: AccessibilityNodeID.workbenchTableRowActionButton(0), forward: true)
            == AccessibilityNodeID.workbenchTableRowActionButton(1))
        #expect(normalRange.step(from: AccessibilityNodeID.workbenchTableRowActionButton(1), forward: true)
            == AccessibilityNodeID.workbenchTableRowCheckbox(2))
        #expect(normalRange.step(from: AccessibilityNodeID.workbenchTableRowCheckbox(2), forward: false)
            == AccessibilityNodeID.workbenchTableRowActionButton(1))
        #expect(normalRange.step(from: AccessibilityNodeID.workbenchTableRowActionButton(1), forward: false)
            == AccessibilityNodeID.workbenchTableRowActionButton(0))

        let selectionRange = SubtitleTableAccessibilityRange(
            hasHeaderSelectAll: true,
            rowCount: 4,
            isSelectionMode: true,
            unavailableRows: [1, 3]
        )
        #expect(selectionRange.lastSlotID() == AccessibilityNodeID.workbenchTableRowCheckbox(2))
        #expect(!selectionRange.contains(AccessibilityNodeID.workbenchTableRowCueText(0)))
        #expect(!selectionRange.contains(AccessibilityNodeID.workbenchTableRowActionButton(0)))
        #expect(selectionRange.step(from: AccessibilityNodeID.workbenchTableRowCheckbox(0), forward: true)
            == AccessibilityNodeID.workbenchTableRowCheckbox(2))
        #expect(selectionRange.step(from: AccessibilityNodeID.workbenchTableRowCheckbox(2), forward: true) == nil)
    }

    @Test
    func workbenchMediaGridDescriptorNavigatesAcrossSectionsSkipsDisabledFoldersAndResolvesSelectCardID() {
        let recentDescriptor = WorkbenchMediaGridDescriptor(
            orderedCardIDs: ["v1", "v2", "v3", "v4"],
            availableCardIDs: ["v1", "v2", "v3", "v4"],
            columnCount: 2,
            sectionItemCounts: [3, 1]
        )
        // Clamps short section row and crosses section boundary vertically
        #expect(recentDescriptor.targetCardNodeID(from: AccessibilityNodeID.workbenchMediaCardMore("v2"), direction: .down)
            == AccessibilityNodeID.workbenchMediaCard("v3"))
        #expect(recentDescriptor.targetCardNodeID(from: AccessibilityNodeID.workbenchMediaCard("v3"), direction: .down)
            == AccessibilityNodeID.workbenchMediaCard("v4"))
        #expect(recentDescriptor.targetCardNodeID(from: AccessibilityNodeID.workbenchMediaCard("v1"), direction: .up) == nil)
        #expect(recentDescriptor.selectedCardID(for: AccessibilityNodeID.workbenchMediaCardMore("v2")) == "v2")

        let libraryDescriptor = WorkbenchMediaGridDescriptor(
            orderedCardIDs: ["f1", "emptyFolder", "f3"],
            availableCardIDs: ["f1", "f3"],
            columnCount: 3
        )
        #expect(!AccessibilityRangeSource.grid(libraryDescriptor).contains(AccessibilityNodeID.workbenchMediaCard("emptyFolder")))
        #expect(!AccessibilityRangeSource.grid(libraryDescriptor).contains(AccessibilityNodeID.workbenchMediaCardMore("emptyFolder")))
        #expect(libraryDescriptor.selectedCardID(for: AccessibilityNodeID.workbenchMediaCard("emptyFolder")) == nil)
        #expect(libraryDescriptor.targetCardNodeID(from: AccessibilityNodeID.workbenchMediaCard("f1"), direction: .right)
            == AccessibilityNodeID.workbenchMediaCard("f3"))

        // Playback-side card grids omit card-level More button slots completely
        let playbackGridDescriptor = WorkbenchMediaGridDescriptor(
            orderedCardIDs: ["v1", "v2"],
            availableCardIDs: ["v1", "v2"],
            columnCount: 2,
            includesMoreButtons: false
        )
        let playbackRange = AccessibilityRangeSource.grid(playbackGridDescriptor)
        #expect(playbackRange.contains(AccessibilityNodeID.workbenchMediaCard("v1")))
        #expect(!playbackRange.contains(AccessibilityNodeID.workbenchMediaCardMore("v1")))
        #expect(playbackRange.step(from: AccessibilityNodeID.workbenchMediaCard("v1"), forward: true)
            == AccessibilityNodeID.workbenchMediaCard("v2"))
        #expect(playbackRange.step(from: AccessibilityNodeID.workbenchMediaCard("v2"), forward: true) == nil)
    }

    @Test
    func activeScopedFocusResignsCompetingSearchInputOnBindWhileDialogCleanupPreservesWorkbenchInput() {
        let coordinator = WorkbenchAccessibilityCoordinator()
        var isSearchFocused = true

        // Inactive scope preserves an already-focused Search input on registration and stays excluded from dialog-only blur
        coordinator.registerTextInput(
            AccessibilityNodeID.workbenchToolbarSearchField,
            in: .workbench,
            setFocused: { focused, _ in isSearchFocused = focused },
            isCurrentlyFocused: { isSearchFocused }
        )
        #expect(isSearchFocused)
        #expect(!coordinator.isAnyTextInputFocused(in: .mainDialog, dialogOnly: true))
        coordinator.unfocusAllTextInputs(in: .mainDialog, dialogOnly: true)
        #expect(isSearchFocused)

        // When Workbench accessibility focus rests on another node (e.g. Sidebar Search), binding Search blurs it immediately
        coordinator.setScopedFocus("workbench.sidebar.search", in: .workbench)
        isSearchFocused = true
        coordinator.registerTextInput(
            AccessibilityNodeID.workbenchToolbarSearchField,
            in: .workbench,
            setFocused: { focused, _ in isSearchFocused = focused },
            isCurrentlyFocused: { isSearchFocused }
        )
        #expect(!isSearchFocused)
        #expect(!coordinator.isTextInputActive(AccessibilityNodeID.workbenchToolbarSearchField, in: .workbench))
    }

    @Test
    func pendingTextInputFocusReplaysOnBindAndClearsOnUnfocus() {
        let coordinator = WorkbenchAccessibilityCoordinator()
        coordinator.focusTextInput(
            nodeID: AccessibilityNodeID.workbenchToolbarSearchField,
            in: .workbench,
            selectsAll: false
        )
        #expect(coordinator.isTextInputActive(AccessibilityNodeID.workbenchToolbarSearchField, in: .workbench))

        var events: [(focused: Bool, selectsAll: Bool)] = []
        var isFocused = false
        coordinator.registerTextInput(
            AccessibilityNodeID.workbenchToolbarSearchField,
            in: .workbench,
            setFocused: { focused, selectsAll in
                isFocused = focused
                events.append((focused, selectsAll))
            },
            isCurrentlyFocused: { isFocused }
        )
        #expect(events.count == 1 && events[0].focused == true && events[0].selectsAll == false)
        #expect(isFocused)

        // Unfocus clears an unconsumed pending focus so late binding does not steal focus.
        coordinator.unregisterTextInput(AccessibilityNodeID.workbenchToolbarSearchField, in: .workbench)
        coordinator.focusTextInput(
            nodeID: AccessibilityNodeID.workbenchToolbarSearchField,
            in: .workbench,
            selectsAll: false
        )
        coordinator.unfocusAllTextInputs(in: .mainDialog)
        events.removeAll()
        isFocused = false
        coordinator.registerTextInput(
            AccessibilityNodeID.workbenchToolbarSearchField,
            in: .workbench,
            setFocused: { focused, selectsAll in
                isFocused = focused
                events.append((focused, selectsAll))
            },
            isCurrentlyFocused: { isFocused }
        )
        #expect(events.isEmpty && !isFocused)
    }

    @Test
    func menuHighlightMoveAccessibilitySkipsDisabledPositionsAndClearsCleanly() {
        let highlight = MenuHighlightModel()
        highlight.open(selectablePositions: [0, 2, 4])

        #expect(highlight.moveAccessibility(forward: true))
        #expect(highlight.accessibilityPosition == 0 && highlight.highlightedPosition == 0)

        #expect(highlight.moveAccessibility(forward: true))
        #expect(highlight.accessibilityPosition == 2 && highlight.highlightedPosition == 2)

        #expect(highlight.moveAccessibility(forward: true))
        #expect(highlight.accessibilityPosition == 4 && highlight.highlightedPosition == 4)

        #expect(highlight.moveAccessibility(forward: true))
        #expect(highlight.accessibilityPosition == 0 && highlight.highlightedPosition == 0)

        #expect(highlight.moveAccessibility(forward: false))
        #expect(highlight.accessibilityPosition == 4 && highlight.highlightedPosition == 4)

        #expect(highlight.clearAccessibility())
        #expect(highlight.accessibilityPosition == nil && highlight.highlightedPosition == 4)
        #expect(!highlight.clearAccessibility())
    }

    @Test
    func windowResizeEdgeCandidateMatchesResizableWindowedEdgesAndCornersOnly() {
        let rect = CGRect(x: 0, y: 0, width: 1000, height: 700)
        // Four 6pt edges and 14pt corners
        #expect(CueSeekerWindow.isWindowResizeEdgeCandidate(at: CGPoint(x: 4, y: 350), contentRect: rect, isResizable: true, isFullScreen: false))
        #expect(CueSeekerWindow.isWindowResizeEdgeCandidate(at: CGPoint(x: 996, y: 350), contentRect: rect, isResizable: true, isFullScreen: false))
        #expect(CueSeekerWindow.isWindowResizeEdgeCandidate(at: CGPoint(x: 500, y: 5), contentRect: rect, isResizable: true, isFullScreen: false))
        #expect(CueSeekerWindow.isWindowResizeEdgeCandidate(at: CGPoint(x: 500, y: 696), contentRect: rect, isResizable: true, isFullScreen: false))
        #expect(CueSeekerWindow.isWindowResizeEdgeCandidate(at: CGPoint(x: 12, y: 12), contentRect: rect, isResizable: true, isFullScreen: false))
        #expect(CueSeekerWindow.isWindowResizeEdgeCandidate(at: CGPoint(x: 988, y: 688), contentRect: rect, isResizable: true, isFullScreen: false))

        // Interior points, non-resizable windows, and fullscreen windows are excluded
        #expect(!CueSeekerWindow.isWindowResizeEdgeCandidate(at: CGPoint(x: 50, y: 350), contentRect: rect, isResizable: true, isFullScreen: false))
        #expect(!CueSeekerWindow.isWindowResizeEdgeCandidate(at: CGPoint(x: 12, y: 350), contentRect: rect, isResizable: true, isFullScreen: false))
        #expect(!CueSeekerWindow.isWindowResizeEdgeCandidate(at: CGPoint(x: 4, y: 350), contentRect: rect, isResizable: false, isFullScreen: false))
        #expect(!CueSeekerWindow.isWindowResizeEdgeCandidate(at: CGPoint(x: 4, y: 350), contentRect: rect, isResizable: true, isFullScreen: true))
    }

    @Test
    func postResizeOuterGraceBandAndOcclusionLogicCoversBoundaries() {
        let frame = CGRect(x: 100, y: 100, width: 800, height: 600)

        // Points within 6pt outside all four edges and corners match the outer grace band.
        #expect(PlaybackChromeVisibilityModel.isPointInOuterResizeGraceBand(CGPoint(x: 94, y: 400), windowFrame: frame, isFullScreen: false))
        #expect(PlaybackChromeVisibilityModel.isPointInOuterResizeGraceBand(CGPoint(x: 905.5, y: 400), windowFrame: frame, isFullScreen: false))
        #expect(PlaybackChromeVisibilityModel.isPointInOuterResizeGraceBand(CGPoint(x: 500, y: 94), windowFrame: frame, isFullScreen: false))
        #expect(PlaybackChromeVisibilityModel.isPointInOuterResizeGraceBand(CGPoint(x: 500, y: 705.5), windowFrame: frame, isFullScreen: false))
        #expect(PlaybackChromeVisibilityModel.isPointInOuterResizeGraceBand(CGPoint(x: 904, y: 96), windowFrame: frame, isFullScreen: false))

        // Interior points, beyond-band points, fullscreen windows, and empty frames are excluded.
        #expect(!PlaybackChromeVisibilityModel.isPointInOuterResizeGraceBand(CGPoint(x: 500, y: 400), windowFrame: frame, isFullScreen: false))
        #expect(!PlaybackChromeVisibilityModel.isPointInOuterResizeGraceBand(CGPoint(x: 93.5, y: 400), windowFrame: frame, isFullScreen: false))
        #expect(!PlaybackChromeVisibilityModel.isPointInOuterResizeGraceBand(CGPoint(x: 907, y: 400), windowFrame: frame, isFullScreen: false))
        #expect(!PlaybackChromeVisibilityModel.isPointInOuterResizeGraceBand(CGPoint(x: 904, y: 400), windowFrame: frame, isFullScreen: true))
        #expect(!PlaybackChromeVisibilityModel.isPointInOuterResizeGraceBand(CGPoint(x: 102, y: 102), windowFrame: .zero, isFullScreen: false))

        // WindowServer Z-order occlusion check: unoccluded when target window is topmost or matches the window below target.
        #expect(PlaybackChromeVisibilityModel.isUnoccludedAboveWindow(windowNumber: 42, topmostWindowNumberAtPoint: 42, windowNumberBelowTarget: 10))
        #expect(PlaybackChromeVisibilityModel.isUnoccludedAboveWindow(windowNumber: 42, topmostWindowNumberAtPoint: 10, windowNumberBelowTarget: 10))
        #expect(PlaybackChromeVisibilityModel.isUnoccludedAboveWindow(windowNumber: 42, topmostWindowNumberAtPoint: 0, windowNumberBelowTarget: 0))
        #expect(!PlaybackChromeVisibilityModel.isUnoccludedAboveWindow(windowNumber: 42, topmostWindowNumberAtPoint: 99, windowNumberBelowTarget: 10))
        #expect(!PlaybackChromeVisibilityModel.isUnoccludedAboveWindow(windowNumber: 0, topmostWindowNumberAtPoint: 0, windowNumberBelowTarget: 0))
    }

    @Test
    func textInputAccessibilitySelectsAllAndEscapeFocusReturnUsesCaretAtEnd() {
        let coordinator = WorkbenchAccessibilityCoordinator()
        var workbenchSearchFocused = true
        var workbenchSearchEvents: [(focused: Bool, selectsAll: Bool)] = []
        coordinator.registerTextInput(
            AccessibilityNodeID.workbenchToolbarSearchField,
            in: .workbench,
            setFocused: { focused, selectsAll in
                workbenchSearchFocused = focused
                workbenchSearchEvents.append((focused, selectsAll))
            },
            isCurrentlyFocused: { workbenchSearchFocused }
        )

        // Landing accessibility focus on an already-focused text input still requests select-all
        coordinator.setScopedFocus(AccessibilityNodeID.workbenchToolbarSearchField, in: .workbench)
        #expect(workbenchSearchEvents.last?.focused == true && workbenchSearchEvents.last?.selectsAll == true)

        // Moving to search Clear blurs the search box; Esc from Clear returns plain focus without select-all
        coordinator.setScopedFocus(AccessibilityNodeID.workbenchToolbarSearchClear, in: .workbench)
        #expect(!workbenchSearchFocused)
        #expect(coordinator.exitAccessibilityFromUserEscape(in: .workbench))
        #expect(coordinator.mainFocus == nil)
        #expect(workbenchSearchFocused)
        #expect(workbenchSearchEvents.last?.focused == true && workbenchSearchEvents.last?.selectsAll == false)

        // Esc from another workbench node does not reclaim search focus
        coordinator.setScopedFocus("workbench.sidebar.library", in: .workbench)
        #expect(!workbenchSearchFocused)
        #expect(coordinator.exitAccessibilityFromUserEscape(in: .workbench))
        #expect(!workbenchSearchFocused)

        // Command Panel Root returns select-all focus to top search field from any root node
        let rootScope = AccessibilityScope.commandPanel(.root)
        var commandSearchFocused = true
        var commandSearchEvents: [(focused: Bool, selectsAll: Bool)] = []
        coordinator.registerTextInput(
            AccessibilityNodeID.commandPanelSearchField,
            in: rootScope,
            setFocused: { focused, selectsAll in
                commandSearchFocused = focused
                commandSearchEvents.append((focused, selectsAll))
            },
            isCurrentlyFocused: { commandSearchFocused }
        )

        for nodeID in [
            AccessibilityNodeID.commandPanelSearchField,
            AccessibilityNodeID.commandPanelSearchClear,
            AccessibilityNodeID.commandPanelRootOption(0),
            AccessibilityNodeID.playbackFooterAction(surface: .commandPanel, actionID: .close),
        ] {
            coordinator.setScopedFocus(nodeID, in: rootScope)
            if nodeID == AccessibilityNodeID.commandPanelSearchField {
                #expect(commandSearchEvents.last?.focused == true && commandSearchEvents.last?.selectsAll == true)
            } else {
                #expect(!commandSearchFocused)
            }
            #expect(coordinator.exitAccessibilityFromUserEscape(in: rootScope))
            #expect(coordinator.mainFocus == nil)
            #expect(commandSearchFocused)
            #expect(commandSearchEvents.last?.focused == true && commandSearchEvents.last?.selectsAll == true)
        }
    }

    @Test
    @MainActor
    func fileEpisodeGroupScrollIDsAreUniqueForSubtitleOnlyGroupsAndMapRowActionsToTopCard() {
        let withVideo = IndexedContentObject(
            id: 10,
            displayTitle: "Episode 01",
            videoPath: "/Volumes/Media/Show/ep01.mkv",
            videoName: "ep01.mkv",
            subtitles: [
                IndexedContentSubtitle(id: 101, path: "/Volumes/Media/Show/ep01.ja.srt", name: "ep01.ja.srt"),
                IndexedContentSubtitle(id: 102, path: "/Volumes/Media/Show/ep01.zh.srt", name: "ep01.zh.srt"),
            ]
        )
        let subtitleOnlyA = IndexedContentObject(
            id: 11,
            displayTitle: "Special A",
            videoPath: "",
            videoName: "",
            subtitles: [
                IndexedContentSubtitle(id: 201, path: "/Volumes/Media/Show/spA.srt", name: "spA.srt"),
            ]
        )
        let subtitleOnlyB = IndexedContentObject(
            id: 12,
            displayTitle: "Special B",
            videoPath: "",
            videoName: "",
            subtitles: [
                IndexedContentSubtitle(id: 202, path: "/Volumes/Media/Show/spB.srt", name: "spB.srt"),
            ]
        )

        let idWithVideo = WorkbenchFileView.episodeGroupScrollID(for: withVideo)
        let idSubA = WorkbenchFileView.episodeGroupScrollID(for: subtitleOnlyA)
        let idSubB = WorkbenchFileView.episodeGroupScrollID(for: subtitleOnlyB)

        #expect(idWithVideo == "file-episode-group:10")
        #expect(idSubA == "file-episode-group:11")
        #expect(idSubB == "file-episode-group:12")

        let resolved = FileListLayoutCache.buildLayout(
            cardWidth: 600,
            items: [withVideo, subtitleOnlyA, subtitleOnlyB].map {
                .episodeGroup(object: $0, folderPath: "/Volumes/Media/Show")
            }
        )
        let videoRowCard = AccessibilityNodeID.workbenchFileRow(withVideo.videoPath)
        let videoRowMore = AccessibilityNodeID.workbenchFileRowMore(withVideo.videoPath)
        let sub1Card = AccessibilityNodeID.workbenchFileRow(withVideo.subtitles[0].path)
        let sub1More = AccessibilityNodeID.workbenchFileRowMore(withVideo.subtitles[0].path)
        let sub2Card = AccessibilityNodeID.workbenchFileRow(withVideo.subtitles[1].path)
        let sub2More = AccessibilityNodeID.workbenchFileRowMore(withVideo.subtitles[1].path)
        let subACard = AccessibilityNodeID.workbenchFileRow(subtitleOnlyA.subtitles[0].path)
        let subAMore = AccessibilityNodeID.workbenchFileRowMore(subtitleOnlyA.subtitles[0].path)
        let subBCard = AccessibilityNodeID.workbenchFileRow(subtitleOnlyB.subtitles[0].path)
        let subBMore = AccessibilityNodeID.workbenchFileRowMore(subtitleOnlyB.subtitles[0].path)

        #expect(resolved.slots == [
            videoRowCard, videoRowMore,
            sub1Card, sub1More,
            sub2Card, sub2More,
            subACard, subAMore,
            subBCard, subBMore,
        ])
        #expect(resolved.revealTargets[videoRowCard]?.itemIndex == 0)
        #expect(resolved.revealTargets[videoRowCard]?.minY == resolved.plan.slots[0].minY)
        #expect(resolved.revealTargets[videoRowMore]?.minY == resolved.plan.slots[0].minY)
        #expect(resolved.revealTargets[sub1Card]?.itemIndex == 0)
        #expect((resolved.revealTargets[sub1Card]?.minY ?? 0) > resolved.plan.slots[0].minY)
        #expect(resolved.revealTargets[sub1More]?.minY == resolved.revealTargets[sub1Card]?.minY)
        #expect(resolved.revealTargets[sub2Card]?.itemIndex == 0)
        #expect((resolved.revealTargets[sub2Card]?.minY ?? 0) > (resolved.revealTargets[sub1Card]?.minY ?? 0))
        #expect(resolved.revealTargets[sub2More]?.minY == resolved.revealTargets[sub2Card]?.minY)
        #expect(resolved.revealTargets[subACard]?.itemIndex == 1)
        #expect(resolved.revealTargets[subACard]?.minY == resolved.plan.slots[1].minY)
        #expect(resolved.revealTargets[subAMore]?.minY == resolved.plan.slots[1].minY)
        #expect(resolved.revealTargets[subBCard]?.itemIndex == 2)
        #expect(resolved.revealTargets[subBCard]?.minY == resolved.plan.slots[2].minY)
        #expect(resolved.revealTargets[subBMore]?.minY == resolved.plan.slots[2].minY)

        #expect(AccessibilityNodeID.workbenchFileItemPath(from: videoRowCard) == withVideo.videoPath)
        #expect(AccessibilityNodeID.workbenchFileItemPath(from: videoRowMore) == withVideo.videoPath)
        #expect(AccessibilityNodeID.taskCardID(from: AccessibilityNodeID.taskCard("current-1")) == "current-1")
        #expect(AccessibilityNodeID.taskCardID(from: AccessibilityNodeID.taskCardAction("current-1")) == "current-1")
    }

    @Test
    func verticalWindowedListPlanAndTopRevealAlignWithShiftTabAndClampAtBottom() {
        let plan = WorkbenchVerticalListPlan.make(
            itemHeights: [68, 88, 68, 120, 140],
            spacing: 16,
            sectionBreakBeforeIndex: 3,
            sectionBreakSpacing: 24
        )
        #expect(plan.slots.count == 5)
        #expect(plan.slots[0].minY == 0 && plan.slots[0].maxY == 68)
        #expect(plan.slots[1].minY == 84 && plan.slots[1].maxY == 172)
        #expect(plan.slots[2].minY == 188 && plan.slots[2].maxY == 256)
        #expect(plan.slots[3].minY == 280 && plan.slots[3].maxY == 400)
        #expect(plan.slots[4].minY == 416 && plan.slots[4].maxY == 556)
        #expect(plan.totalHeight == 556)

        // Windowing mounts only intersecting slots plus pinned indices.
        let visible = plan.visibleIndices(in: 260 ... 410, overscan: 10, pinnedIndices: [0])
        #expect(visible == [0, 2, 3, 4])

        // Top-aligned cross-page scroll matches upward Shift+Tab minimal reveal exactly.
        let contentHeight: CGFloat = 1200
        let viewportHeight: CGFloat = 400
        let maxOffset = contentHeight - viewportHeight
        for targetSlot in [plan.slots[0], plan.slots[3], WorkbenchVerticalListSlot(index: 9, minY: 980, height: 100)] {
            let crossPage = WorkbenchScrollViewController.verticalOffset(
                rowMinY: targetSlot.minY,
                rowMaxY: targetSlot.maxY,
                alignment: .topAligned(topPadding: 0),
                currentOffset: 0,
                contentHeight: contentHeight,
                viewportHeight: viewportHeight
            )
            let shiftTabFromBottom = WorkbenchScrollViewController.verticalOffset(
                rowMinY: targetSlot.minY,
                rowMaxY: targetSlot.maxY,
                alignment: .minimal(topPadding: 0, bottomPadding: 20),
                currentOffset: maxOffset,
                contentHeight: contentHeight,
                viewportHeight: viewportHeight
            ) ?? maxOffset
            #expect(crossPage == min(max(0, targetSlot.minY), maxOffset))
            if targetSlot.minY < maxOffset {
                #expect(crossPage == shiftTabFromBottom)
            } else {
                #expect(crossPage == maxOffset)
            }
        }

        // Library grid cross-page top-reveal directly reuses PlaybackMediaSelectionStore's
        // upward Shift+Tab offset calculation clamped into the scrollable range.
        let gridContentHeight: CGFloat = 1600
        let gridViewportHeight: CGFloat = 500
        let gridMaxOffset = gridContentHeight - gridViewportHeight
        for (slotMinY, isFirstRow, expected) in [
            (CGFloat(0), true, CGFloat(0)),
            (CGFloat(420), false, CGFloat(420)),
            (CGFloat(1300), false, gridMaxOffset),
        ] {
            let raw = PlaybackMediaSelectionStore.targetScrollOffsetY(
                for: CGRect(x: 0, y: slotMinY, width: 200, height: 180),
                isFirstRow: isFirstRow,
                currentOffsetY: gridMaxOffset,
                viewportHeight: gridViewportHeight,
                topPadding: 0,
                bottomPadding: 20
            )
            let clamped = raw.map { min(max(0, $0), gridMaxOffset) } ?? gridMaxOffset
            #expect(clamped == expected)
        }

        // Bottom-only continuous rounded rect keeps sharp 0px top corners and exact inset bounds.
        let baseRect = CGRect(x: 0, y: 0, width: 400, height: 68)
        let sharpPath = WorkbenchBottomRoundedRectShape(bottomRadius: 0).inset(by: 1).path(in: baseRect)
        #expect(sharpPath.boundingRect == CGRect(x: 1, y: 1, width: 398, height: 66))
        let roundedPath = WorkbenchBottomRoundedRectShape(
            bottomRadius: WorkbenchControlMetrics.redesignSettingsGroupRadius
        ).inset(by: 1).path(in: baseRect)
        let roundedBounds = roundedPath.boundingRect
        #expect(abs(roundedBounds.minX - 1) <= 0.1)
        #expect(abs(roundedBounds.minY - 1) <= 0.1)
        #expect(abs(roundedBounds.maxX - 399) <= 0.1)
        #expect(abs(roundedBounds.maxY - 67) <= 0.1)
        #expect(roundedPath.contains(CGPoint(x: 1.5, y: 1.5)))
        #expect(roundedPath.contains(CGPoint(x: 398.5, y: 1.5)))
        #expect(!roundedPath.contains(CGPoint(x: 1.5, y: 66.5)))
        #expect(!roundedPath.contains(CGPoint(x: 398.5, y: 66.5)))
    }

    @Test
    func ownsRevealRangeHandlesRevealDirectlyWithoutPendingUnmountedReveal() {
        let coordinator = WorkbenchAccessibilityCoordinator()
        let owner = NSObject()
        let scope = AccessibilityScope.dialog(.taskPanel)
        let slots = [
            AccessibilityNodeID.taskCard("history-1"),
            AccessibilityNodeID.taskCardAction("history-1"),
        ]
        var revealed: [(nodeID: String, forward: Bool)] = []
        coordinator.registerRange(
            "taskPanel.cards",
            in: scope,
            ownerToken: ObjectIdentifier(owner),
            view: nil,
            section: 1,
            source: .slots(slots),
            ownsReveal: true,
            reveal: { nodeID, forward in
                revealed.append((nodeID, forward))
            }
        )

        coordinator.setScopedFocus(slots[0], in: scope, forwardRevealHint: false)
        #expect(revealed.count == 1)
        #expect(revealed[0].nodeID == slots[0] && revealed[0].forward == false)
        #expect(coordinator.pendingUnmountedRevealFocus == nil)
    }

    @Test
    func pendingUnmountedRevealTracksUnmountedTargetAndClearsOnFocusChangeOrExit() {
        let coordinator = WorkbenchAccessibilityCoordinator()
        let owner = NSObject()
        let scope = AccessibilityScope.dialog(.taskPanel)
        let slots = [
            AccessibilityNodeID.taskCardAction("history-1"),
            AccessibilityNodeID.taskCardAction("history-2"),
        ]
        var revealed: [(nodeID: String, forward: Bool)] = []
        coordinator.registerRange(
            "taskPanel.cards",
            in: scope,
            ownerToken: ObjectIdentifier(owner),
            view: nil,
            section: 1,
            source: .slots(slots),
            reveal: { nodeID, forward in
                revealed.append((nodeID, forward))
            }
        )

        coordinator.setScopedFocus(slots[1], in: scope, forwardRevealHint: false)
        #expect(revealed.count == 1)
        #expect(revealed[0].nodeID == slots[1] && revealed[0].forward == false)
        #expect(coordinator.pendingUnmountedRevealFocus == ScopedAccessibilityFocus(scope: scope, nodeID: slots[1]))
        #expect(!coordinator.completePendingUnmountedRevealIfReady())
        #expect(coordinator.pendingUnmountedRevealFocus == ScopedAccessibilityFocus(scope: scope, nodeID: slots[1]))

        // Switching to a non-range node or clearing focus discards pending unmounted reveal.
        coordinator.setScopedFocus(AccessibilityNodeID.dialogClose, in: scope)
        #expect(coordinator.pendingUnmountedRevealFocus == nil)

        coordinator.setScopedFocus(slots[0], in: scope, forwardRevealHint: true)
        #expect(coordinator.pendingUnmountedRevealFocus == ScopedAccessibilityFocus(scope: scope, nodeID: slots[0]))
        _ = coordinator.clearMainFocus(keepTextInputFocus: true)
        #expect(coordinator.pendingUnmountedRevealFocus == nil)
        #expect(!coordinator.completePendingUnmountedRevealIfReady())
    }

    @Test
    func enteringAccessibilityFromFocusedTextInputStepsToAdjacentNodeAndWrapsAtBoundaries() {
        let coordinator = WorkbenchAccessibilityCoordinator()

        // Workbench Search: focused search input steps forward to Clear (or Filter) and backward to previous item.
        let searchBlocks: [AccessibilityGeometryPayload] = [
            .node("workbench.sidebar.excerpt"),
            .node(AccessibilityNodeID.workbenchToolbarSearchField),
            .node(AccessibilityNodeID.workbenchToolbarSearchClear),
            .node("workbench.toolbar.filter"),
        ]
        var isSearchFocused = true
        coordinator.registerTextInput(
            AccessibilityNodeID.workbenchToolbarSearchField,
            in: .workbench,
            setFocused: { focused, _ in isSearchFocused = focused },
            isCurrentlyFocused: { isSearchFocused }
        )
        #expect(
            coordinator.resolveNextNodeID(in: searchBlocks, forward: true, scope: .workbench)
                == AccessibilityNodeID.workbenchToolbarSearchClear
        )
        #expect(
            coordinator.resolveNextNodeID(in: searchBlocks, forward: false, scope: .workbench)
                == "workbench.sidebar.excerpt"
        )

        // When no text input is focused, entry falls back to first/last node in scope.
        isSearchFocused = false
        coordinator.setTextInputActive(AccessibilityNodeID.workbenchToolbarSearchField, in: .workbench, isActive: false)
        #expect(
            coordinator.resolveNextNodeID(in: searchBlocks, forward: true, scope: .workbench)
                == "workbench.sidebar.excerpt"
        )
        #expect(
            coordinator.resolveNextNodeID(in: searchBlocks, forward: false, scope: .workbench)
                == "workbench.toolbar.filter"
        )

        // Dialog multi-field form: focused Address/Port steps forward/backward cleanly and isolates scopes.
        let smbScope = AccessibilityScope.dialog(.smb)
        let smbBlocks: [AccessibilityGeometryPayload] = [
            .node(AccessibilityNodeID.dialogClose),
            .node(AccessibilityNodeID.remoteAddress),
            .node(AccessibilityNodeID.remotePort),
            .node("remote.cancel"),
            .node("remote.connect"),
        ]
        var isPortFocused = true
        coordinator.registerTextInput(
            AccessibilityNodeID.remotePort,
            in: smbScope,
            setFocused: { focused, _ in isPortFocused = focused },
            isCurrentlyFocused: { isPortFocused }
        )
        #expect(
            coordinator.resolveNextNodeID(in: smbBlocks, forward: true, scope: smbScope)
                == "remote.cancel"
        )
        #expect(
            coordinator.resolveNextNodeID(in: smbBlocks, forward: false, scope: smbScope)
                == AccessibilityNodeID.remoteAddress
        )
        // Focused input in another scope must not affect Workbench.
        #expect(
            coordinator.resolveNextNodeID(in: searchBlocks, forward: true, scope: .workbench)
                == "workbench.sidebar.excerpt"
        )

        // Wrapping at boundaries: first node (Command Panel search) wraps backward to last; last node (Color Well hex) wraps forward to first.
        let rootScope = AccessibilityScope.commandPanel(.root)
        let rootBlocks: [AccessibilityGeometryPayload] = [
            .node(AccessibilityNodeID.commandPanelSearchField),
            .node(AccessibilityNodeID.commandPanelRootOption(0)),
            .node(AccessibilityNodeID.playbackFooterAction(surface: .commandPanel, actionID: .close)),
        ]
        coordinator.setTextInputActive(AccessibilityNodeID.commandPanelSearchField, in: rootScope, isActive: true)
        #expect(
            coordinator.resolveNextNodeID(in: rootBlocks, forward: true, scope: rootScope)
                == AccessibilityNodeID.commandPanelRootOption(0)
        )
        #expect(
            coordinator.resolveNextNodeID(in: rootBlocks, forward: false, scope: rootScope)
                == AccessibilityNodeID.playbackFooterAction(surface: .commandPanel, actionID: .close)
        )

        let colorScope = AccessibilityScope.settingsColorPopover(.textColor)
        let colorBlocks: [AccessibilityGeometryPayload] = [
            .node("settings.subtitle.colorPopover.swatch.0"),
            .node("settings.subtitle.colorPopover.swatch.11"),
            .node("settings.subtitle.hex.textColor"),
        ]
        coordinator.setTextInputActive("settings.subtitle.hex.textColor", in: colorScope, isActive: true)
        #expect(
            coordinator.resolveNextNodeID(in: colorBlocks, forward: true, scope: colorScope)
                == "settings.subtitle.colorPopover.swatch.0"
        )
        #expect(
            coordinator.resolveNextNodeID(in: colorBlocks, forward: false, scope: colorScope)
                == "settings.subtitle.colorPopover.swatch.11"
        )
    }

    @Test
    func softwareUpdateDialogBelongsToSettingsWindowDomainAndReportsDialogActive() {
        let scope = AccessibilityScope.dialog(.softwareUpdate)
        #expect(scope.windowDomain == .settings)
        #expect(scope.tooltipSurface == .settings)
        #expect(!scope.isPlayback)

        let coordinator = WorkbenchAccessibilityCoordinator()
        coordinator.setScopedFocus(AccessibilityNodeID.dialogClose, in: scope)
        #expect(coordinator.isSettingsDialogActive)
        #expect(!coordinator.isSettingsActive)
        #expect(!coordinator.isDialogActive)
        #expect(coordinator.isScopedNodeFocused(AccessibilityNodeID.dialogClose, in: scope))
        #expect(coordinator.clearSettingsFocus(keepTextInputFocus: false))
        #expect(!coordinator.isSettingsDialogActive)
    }
}
