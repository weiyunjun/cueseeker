import AppKit
import Combine
import CoreGraphics
import Foundation
import Testing
@testable import CueSeekerApp

@Suite(.serialized)
struct PointerHoverPressStateTests {
    private final class SessionToken {}
    private enum TestSubmenu: Hashable { case first, second }

    @Test
    func allowsHoverFiltersOriginTooltipFrozenAndSecondaryButtons() {
        let originToken = SessionToken()
        let otherToken = SessionToken()
        let tooltipToken = SessionToken()
        let originID = ObjectIdentifier(originToken)
        let otherID = ObjectIdentifier(otherToken)
        let tooltipID = ObjectIdentifier(tooltipToken)

        var state = PointerHoverPressState(
            pressedButtonsMask: 1,
            blocksAllHover: false,
            originSessionIDs: [originID, tooltipID],
            suppressesCardHandShape: true,
            hasEditableTextPress: true
        )

        #expect(state.allowsHover(for: originID, isTooltip: false, isFrozen: false))
        #expect(!state.allowsHover(for: otherID, isTooltip: false, isFrozen: false))
        #expect(!state.allowsHover(for: tooltipID, isTooltip: true, isFrozen: false))
        #expect(state.allowsHover(for: otherID, isTooltip: false, isFrozen: true))

        // Pressing a secondary mouse button escalates to full hover blocking for
        // the remainder of the press gesture even if that button lifts first.
        state.updatePressedButtonsMask(0b11)
        #expect(state.blocksAllHover)
        #expect(state.originSessionIDs.isEmpty)
        #expect(!state.suppressesCardHandShape)
        #expect(!state.hasEditableTextPress)
        #expect(!state.allowsHover(for: originID, isTooltip: false, isFrozen: false))

        state.updatePressedButtonsMask(0b01)
        #expect(state.blocksAllHover)
        #expect(!state.allowsHover(for: originID, isTooltip: false, isFrozen: false))
    }

    @Test
    func continuousTextDragAllowsLiveNonTooltipHoverWhileNormalPressIsolatesExternalHover() {
        let originToken = SessionToken()
        let otherToken = SessionToken()
        let tooltipToken = SessionToken()
        let originID = ObjectIdentifier(originToken)
        let otherID = ObjectIdentifier(otherToken)
        let tooltipID = ObjectIdentifier(tooltipToken)

        var state = PointerHoverPressState(
            pressedButtonsMask: 1,
            blocksAllHover: false,
            originSessionIDs: [originID]
        )

        // Normal press and single-line/input text drag (allowsLiveHoverDuringTextDrag == false)
        // isolate external surfaces from hover.
        #expect(!state.isContinuousTextDragLiveHoverActive)
        #expect(state.blocksExternalSurfaceHover)
        #expect(state.allowsHover(for: originID, isTooltip: false, isFrozen: false))
        #expect(!state.allowsHover(for: otherID, isTooltip: false, isFrozen: false))
        #expect(!state.allowsHover(for: tooltipID, isTooltip: true, isFrozen: false))

        // Continuous reading-flow drag enables live hover on unfrozen surfaces while still
        // suppressing tooltips and menu-scrollbar drags.
        state.allowsLiveHoverDuringTextDrag = true
        #expect(state.isContinuousTextDragLiveHoverActive)
        #expect(!state.blocksExternalSurfaceHover)
        #expect(state.allowsHover(for: originID, isTooltip: false, isFrozen: false))
        #expect(state.allowsHover(for: otherID, isTooltip: false, isFrozen: false))
        #expect(!state.allowsHover(for: tooltipID, isTooltip: true, isFrozen: false))
        #expect(state.allowsHover(for: otherID, isTooltip: false, isFrozen: true))

        // Escalating with a secondary mouse button resets continuous drag live hover and
        // blocks all non-frozen hover for the rest of the gesture.
        state.updatePressedButtonsMask(0b11)
        #expect(!state.allowsLiveHoverDuringTextDrag)
        #expect(!state.isContinuousTextDragLiveHoverActive)
        #expect(state.blocksExternalSurfaceHover)
        #expect(!state.allowsHover(for: originID, isTooltip: false, isFrozen: false))
        #expect(!state.allowsHover(for: otherID, isTooltip: false, isFrozen: false))
    }

    @Test
    func pointerShapeModelDerivesFromSinglePointSuppressionMenuAndTextDrag() {
        var mainModel = PointerShapeModel()
        #expect(mainModel.evaluate(surfaceShape: .grab, isMenuOpen: false) == .grab)
        #expect(mainModel.evaluate(surfaceShape: .iBeam, isMenuOpen: false) == .iBeam)

        // Hover suppression in the main window collapses both grab and I-beam to arrow.
        #expect(mainModel.evaluate(
            surfaceShape: .grab,
            isMenuOpen: false,
            isHoverSuppressed: true,
            preservesNativeIBeamDuringSuppression: false
        ) == .arrow)
        #expect(mainModel.evaluate(
            surfaceShape: .iBeam,
            isMenuOpen: false,
            isHoverSuppressed: true,
            preservesNativeIBeamDuringSuppression: false
        ) == .arrow)

        // Open menus force arrow unless a modal-menu text target opts in.
        #expect(mainModel.evaluate(surfaceShape: .iBeam, isMenuOpen: true, allowsMenuModalIBeam: false) == .arrow)
        #expect(mainModel.evaluate(surfaceShape: .grab, isMenuOpen: true, allowsMenuModalIBeam: true) == .arrow)
        #expect(mainModel.evaluate(surfaceShape: .iBeam, isMenuOpen: true, allowsMenuModalIBeam: true) == .iBeam)

        // Active text drag follows the live active-scope surface shape rather than
        // forcing I-beam globally across blanks, chrome, or hand-cursor targets.
        #expect(mainModel.evaluate(
            surfaceShape: .arrow,
            isMenuOpen: true,
            isHoverSuppressed: true,
            hasActiveTextDrag: true
        ) == .arrow)
        #expect(mainModel.evaluate(
            surfaceShape: .iBeam,
            isMenuOpen: true,
            isHoverSuppressed: true,
            hasActiveTextDrag: true
        ) == .iBeam)
        #expect(mainModel.evaluate(
            surfaceShape: .grab,
            isMenuOpen: false,
            isHoverSuppressed: true,
            hasActiveTextDrag: true
        ) == .grab)

        // Independent Settings window preserves native I-beam during hover suppression,
        // while still suppressing pointing-hand grab shapes.
        var settingsModel = PointerShapeModel()
        #expect(settingsModel.evaluate(
            surfaceShape: .iBeam,
            isMenuOpen: false,
            isHoverSuppressed: true,
            preservesNativeIBeamDuringSuppression: true
        ) == .iBeam)
        #expect(settingsModel.evaluate(
            surfaceShape: .grab,
            isMenuOpen: false,
            isHoverSuppressed: true,
            preservesNativeIBeamDuringSuppression: true
        ) == .arrow)
    }

    @Test
    func pointerDisplacementGateRejectsStationaryReflowMovesAndWakesOnPhysicalThreshold() {
        let origin = CGPoint(x: 240, y: 320)
        #expect(!PointerDisplacementGate.hasMovedAtLeastWakeThreshold(from: origin, to: origin))
        #expect(!PointerDisplacementGate.hasMovedAtLeastWakeThreshold(from: origin, to: CGPoint(x: 240.3, y: 320.3)))
        #expect(PointerDisplacementGate.hasMovedAtLeastWakeThreshold(from: origin, to: CGPoint(x: 240.5, y: 320)))
        #expect(PointerDisplacementGate.hasMovedAtLeastWakeThreshold(from: origin, to: CGPoint(x: 240.4, y: 320.4)))
    }

    @Test
    @MainActor
    func scrollStateKeepsScrollLockOnZeroDeltaAndBreaksOnPhysicalDisplacement() {
        PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
        defer {
            PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
        }
        let scrollOrigin = NSEvent.mouseLocation
        PointerHoverScrollState.shared.noteScrolled()
        #expect(PointerHoverScrollState.shared.isScrolling)
        #expect(PointerHoverScrollState.shared.suppressedSurfaces.isEmpty)

        // Zero-delta / sub-threshold scroll reflow keeps scroll debounce active.
        _ = PointerHoverScrollState.shared.notePointerMoved(
            atScreenLocation: CGPoint(x: scrollOrigin.x + 0.1, y: scrollOrigin.y),
            deferWindowEvaluation: true
        )
        #expect(PointerHoverScrollState.shared.isScrolling)

        // Physical displacement >= 0.5pt breaks the scroll lock immediately.
        let woke = PointerHoverScrollState.shared.notePointerMoved(
            atScreenLocation: CGPoint(x: scrollOrigin.x + 1.0, y: scrollOrigin.y),
            deferWindowEvaluation: true
        )
        #expect(woke)
        #expect(!PointerHoverScrollState.shared.isScrolling)

        // Thumb release clears active scroll-debounce lock immediately without
        // waiting for the 300ms timer.
        PointerHoverScrollState.shared.noteScrolled()
        #expect(PointerHoverScrollState.shared.isScrolling)
        PointerHoverScrollState.shared.settleScroll(recalculate: false)
        #expect(!PointerHoverScrollState.shared.isScrolling)
    }

    @Test
    func tooltipDelayGroupStateManagesSkipWindowAndInteractionSuppression() {
        var group = TooltipDelayGroupState()
        let idA = UUID()
        let idB = UUID()
        let idC = UUID()
        let rectA = CGRect(x: 10, y: 10, width: 30, height: 20)
        let rectB = CGRect(x: 50, y: 10, width: 30, height: 20)
        let rectC = CGRect(x: 90, y: 10, width: 30, height: 20)
        let targetA = TooltipHoveredTarget(
            item: TooltipActiveItem(
                targetID: idA,
                surface: .main,
                scenarioID: "a",
                anchorRect: rectA,
                label: "A"
            ),
            hoverDelay: 0.5
        )
        let targetB = TooltipHoveredTarget(
            item: TooltipActiveItem(
                targetID: idB,
                surface: .main,
                scenarioID: "b",
                anchorRect: rectB,
                label: "B"
            ),
            hoverDelay: 0.5
        )
        let targetC = TooltipHoveredTarget(
            item: TooltipActiveItem(
                targetID: idC,
                surface: .main,
                scenarioID: "c",
                anchorRect: rectC,
                label: "C"
            ),
            hoverDelay: 0.5
        )
        let t0 = Date(timeIntervalSinceReferenceDate: 1000)

        let scheduleA = group.hoverBegan(targetA, isBlocked: false, isSuppressed: false, now: t0)
        #expect(scheduleA == true)
        group.completeScheduledShow(for: idA, isBlocked: false, isSuppressed: false)
        #expect(group.activeItem?.targetID == idA)
        #expect(group.isWithinSkipWindow(at: t0))

        // Leaving target A with skip window enabled records timestamp without requiring an async task.
        let endedA = group.hoverEnded(targetID: idA, allowSkipWindow: true, now: t0)
        #expect(endedA)
        #expect(group.activeItem == nil)
        #expect(group.isWithinSkipWindow(at: t0.addingTimeInterval(TooltipCenter.defaultSkipWindowDelay)))
        #expect(!group.isWithinSkipWindow(at: t0.addingTimeInterval(TooltipCenter.defaultSkipWindowDelay + 0.01)))

        // Entering target B within the skip window displays immediately.
        let scheduleB = group.hoverBegan(
            targetB,
            isBlocked: false,
            isSuppressed: false,
            now: t0.addingTimeInterval(TooltipCenter.defaultSkipWindowDelay * 0.5)
        )
        #expect(scheduleB == false)
        #expect(group.activeItem?.targetID == idB)

        // Immediate dismissal clears skip window and suppresses target B until pointerMoveGeneration advances.
        group.hideImmediately(moveGenerationCheckpoint: 4)
        #expect(group.activeItem == nil)
        #expect(!group.isWithinSkipWindow(at: t0))
        let wokeAt4 = group.pointerMoved(currentMoveGeneration: 4, isBlocked: false, isSuppressed: false, hasPendingHoverTask: false)
        #expect(wokeAt4 == nil)
        let wokeAt5 = group.pointerMoved(currentMoveGeneration: 5, isBlocked: false, isSuppressed: false, hasPendingHoverTask: false)
        #expect(wokeAt5 == targetB)
        group.completeScheduledShow(for: idB, isBlocked: false, isSuppressed: false)
        #expect(group.activeItem?.targetID == idB)

        // Entering target C after leaving B beyond the skip window waits for hoverDelay again.
        let endedB = group.hoverEnded(targetID: idB, allowSkipWindow: true, now: t0)
        #expect(endedB)
        let scheduleC = group.hoverBegan(
            targetC,
            isBlocked: false,
            isSuppressed: false,
            now: t0.addingTimeInterval(TooltipCenter.defaultSkipWindowDelay + 0.1)
        )
        #expect(scheduleC == true)
        #expect(group.activeItem == nil)
    }

    @Test
    func tooltipGeometryEnforcesTopbarSafeBoundaryWrappingAndKeycapMetrics() {
        #expect(TooltipGeometry.maxWidth == 320)
        #expect(TooltipGeometry.topSafeMargin == WorkbenchControlMetrics.redesignAppTopbarHeight)
        #expect(TooltipGeometry.inlineShortcutSpacing == 6)
        #expect(TooltipGeometry.keycapTrailingPadding == 7)

        let visibleRect = CGRect(x: 0, y: 0, width: 1_000, height: 640)
        let bubbleSize = CGSize(width: 140, height: 36)

        // Anchor directly below the 45pt topbar cannot fit above without crossing y = 45, so it flips below.
        let nearTopAnchor = CGRect(x: 80, y: 65, width: 32, height: 32)
        let nearTopFrame = TooltipGeometry.frame(anchor: nearTopAnchor, size: bubbleSize, visibleRect: visibleRect)
        #expect(nearTopFrame.minY == nearTopAnchor.maxY + TooltipGeometry.gap)

        // Standard 32x32 topbar button flips below with exact 8pt gap (maxY 38.5 + 8 = 46.5 >= 45).
        let mainTopbarAnchor = CGRect(x: 200, y: 6.5, width: 32, height: 32)
        let mainTopbarFrame = TooltipGeometry.frame(anchor: mainTopbarAnchor, size: bubbleSize, visibleRect: visibleRect)
        #expect(mainTopbarFrame.minY == 46.5)

        // Compact 24x24 topbar button in Settings (maxY 34.5 + 8 = 42.5 < 45) clamps to topbar bottom border (45pt).
        let settingsTopbarAnchor = CGRect(x: 200, y: 10.5, width: 24, height: 24)
        let settingsTopbarFrame = TooltipGeometry.frame(anchor: settingsTopbarAnchor, size: bubbleSize, visibleRect: visibleRect)
        #expect(settingsTopbarFrame.minY == WorkbenchControlMetrics.redesignAppTopbarHeight)

        // Anchor with sufficient clearance above stays above.
        let lowerAnchor = CGRect(x: 200, y: 120, width: 32, height: 32)
        let lowerFrame = TooltipGeometry.frame(anchor: lowerAnchor, size: bubbleSize, visibleRect: visibleRect)
        #expect(lowerFrame.minY == lowerAnchor.minY - TooltipGeometry.gap - bubbleSize.height)
    }

    @Test
    func tooltipDelayGroupStateSuppressesStationaryInPlaceActivationAndClearsOnOverlayClose() {
        var group = TooltipDelayGroupState()
        let disabledID = UUID()
        let uncoveredID = UUID()
        let disabledTarget = TooltipHoveredTarget(
            item: TooltipActiveItem(
                targetID: disabledID,
                surface: .main,
                scenarioID: "disabled.filter.reset",
                anchorRect: CGRect(x: 24, y: 200, width: 84, height: 32),
                label: "No active filters to reset."
            ),
            hoverDelay: TooltipCenter.defaultHoverDelay
        )
        let uncoveredTarget = TooltipHoveredTarget(
            item: TooltipActiveItem(
                targetID: uncoveredID,
                surface: .main,
                scenarioID: "topbar.entry.settings",
                anchorRect: CGRect(x: 920, y: 6.5, width: 32, height: 32),
                label: "Settings",
                shortcut: .fixed("⌘,")
            ),
            hoverDelay: TooltipCenter.defaultHoverDelay
        )

        // Clicking an enabled control with no active tooltip records a targetless interaction checkpoint.
        group.hideImmediately(moveGenerationCheckpoint: 12, reason: .interaction)
        #expect(group.hoveredTarget == nil)
        #expect(group.suppressionReason == .interaction)
        #expect(group.suppressedAtMoveGeneration == 12)

        // A stray scroll event does not weaken the pending interaction checkpoint.
        group.hideImmediately(moveGenerationCheckpoint: 12, reason: .scroll)
        #expect(group.suppressionReason == .interaction)
        #expect(group.suppressedAtMoveGeneration == 12)

        // Transient blocked evaluation while the click completes preserves the interaction checkpoint.
        #expect(group.hoverBegan(disabledTarget, isBlocked: true, isSuppressed: false, currentMoveGeneration: 12) == false)
        #expect(group.suppressionReason == .interaction)
        #expect(group.suppressedAtMoveGeneration == 12)

        // In-place activation of the disabled-reason tooltip while stationary stays suppressed.
        #expect(group.hoverBegan(disabledTarget, isBlocked: false, isSuppressed: false, currentMoveGeneration: 12) == false)
        #expect(group.activeItem == nil)
        #expect(group.hoveredTarget == disabledTarget)
        #expect(group.suppressedTargetID == disabledID)
        #expect(group.pointerMoved(currentMoveGeneration: 12, isBlocked: false, isSuppressed: false, hasPendingHoverTask: false) == nil)

        // Real pointer movement inside the target clears suppression and schedules delayed show.
        #expect(group.pointerMoved(currentMoveGeneration: 13, isBlocked: false, isSuppressed: false, hasPendingHoverTask: false) == disabledTarget)
        #expect(group.suppressedTargetID == nil)
        #expect(group.suppressionReason == nil)
        group.completeScheduledShow(for: disabledID, isBlocked: false, isSuppressed: false)
        #expect(group.activeItem?.targetID == disabledID)

        // Closing a menu/overlay clears interaction suppression so an uncovered target can schedule without moving.
        var overlayGroup = TooltipDelayGroupState()
        overlayGroup.hideImmediately(moveGenerationCheckpoint: 20, reason: .interaction)
        overlayGroup.clearInteractionSuppression()
        #expect(overlayGroup.hoverBegan(uncoveredTarget, isBlocked: false, isSuppressed: false, currentMoveGeneration: 20) == true)
        #expect(overlayGroup.suppressedTargetID == nil)

        // Scroll suppression is unaffected by clearInteractionSuppression.
        overlayGroup.hideImmediately(moveGenerationCheckpoint: 20, reason: .scroll)
        overlayGroup.clearInteractionSuppression()
        #expect(overlayGroup.suppressionReason == .scroll)
        #expect(overlayGroup.suppressedTargetID == uncoveredID)
    }

    @MainActor
    @Test
    func tooltipCenterIsolatesMainAndSettingsSurfacesAndSkipWindows() async {
        PointerHoverScrollState.shared.settleScroll(recalculate: false)
        PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
        let center = TooltipCenter()
        defer {
            center.dismiss(for: .main)
            center.dismiss(for: .settings)
            PointerHoverScrollState.shared.settleScroll(recalculate: false)
            PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
        }

        let mainID1 = UUID()
        let mainID2 = UUID()
        let settingsID = UUID()
        let anchor = CGRect(x: 100, y: 120, width: 32, height: 32)

        center.hoverBegan(
            targetID: mainID1,
            surface: .main,
            scenarioID: "main.first",
            anchorRect: anchor,
            label: "Main First",
            hoverDelay: 0
        )
        await Task.yield()
        #expect(center.activeItem(for: .main)?.targetID == mainID1)
        #expect(center.activeItem(for: .settings) == nil)

        // Leaving main records a skip window strictly for .main; entering .settings must not skip delay.
        center.hoverEnded(targetID: mainID1, surface: .main, allowSkipWindow: true)
        #expect(center.activeItem(for: .main) == nil)
        center.hoverBegan(
            targetID: settingsID,
            surface: .settings,
            scenarioID: "settings.first",
            anchorRect: anchor,
            label: "Settings First",
            hoverDelay: TooltipCenter.defaultHoverDelay
        )
        #expect(center.activeItem(for: .settings) == nil)
        #expect(center.hoveredTarget(for: .settings)?.targetID == settingsID)

        // Another target in .main still benefits from .main's skip window without disturbing .settings.
        center.hoverBegan(
            targetID: mainID2,
            surface: .main,
            scenarioID: "main.second",
            anchorRect: anchor,
            label: "Main Second",
            hoverDelay: TooltipCenter.defaultHoverDelay
        )
        #expect(center.activeItem(for: .main)?.targetID == mainID2)
        #expect(center.hoveredTarget(for: .settings)?.targetID == settingsID)

        // Showing a tooltip in .settings survives .main dismissal and .main user-interaction interrupts.
        let settingsID2 = UUID()
        center.hoverEnded(targetID: settingsID, surface: .settings, allowSkipWindow: false)
        center.hoverBegan(
            targetID: settingsID2,
            surface: .settings,
            scenarioID: "settings.second",
            anchorRect: anchor,
            label: "Settings Second",
            hoverDelay: 0
        )
        await Task.yield()
        #expect(center.activeItem(for: .settings)?.targetID == settingsID2)

        center.dismiss(for: .main)
        center.hideImmediately(for: .main)
        #expect(center.activeItem(for: .main) == nil)
        #expect(center.hoveredTarget(for: .main) == nil)
        #expect(center.activeItem(for: .settings)?.targetID == settingsID2)
        #expect(center.hoveredTarget(for: .settings)?.targetID == settingsID2)

        // Clearing interaction suppression on .main leaves .settings stationary click suppression intact.
        let settingsDisabledID = UUID()
        center.dismiss(for: .settings)
        center.hideImmediately(for: .settings)
        center.clearInteractionSuppression(for: .main)
        center.hoverBegan(
            targetID: settingsDisabledID,
            surface: .settings,
            scenarioID: "disabled.settings.subtitle.restore_defaults",
            anchorRect: anchor,
            label: "All subtitle settings are already at default values.",
            hoverDelay: 0
        )
        await Task.yield()
        #expect(center.suppressedTargetID(for: .settings) == settingsDisabledID)
        #expect(center.activeItem(for: .settings) == nil)
    }

    @Test
    func tooltipDelayGroupStateReschedulesOnScrollSettleAndPreservesInteractionSuppression() {
        var group = TooltipDelayGroupState()
        let idA = UUID()
        let targetA = TooltipHoveredTarget(
            item: TooltipActiveItem(
                targetID: idA,
                surface: .main,
                scenarioID: "table.cell.display_title",
                anchorRect: CGRect(x: 40, y: 120, width: 160, height: 48),
                label: "/Media/Show - 01.srt"
            ),
            hoverDelay: TooltipCenter.defaultHoverDelay
        )

        #expect(group.hoverBegan(targetA, isBlocked: false, isSuppressed: false) == true)
        group.completeScheduledShow(for: idA, isBlocked: false, isSuppressed: false)
        #expect(group.activeItem?.targetID == idA)

        // Wheel scroll hides tooltip immediately with scroll-only suppression.
        group.hideImmediately(moveGenerationCheckpoint: 7, reason: .scroll)
        #expect(group.activeItem == nil)
        #expect(group.suppressedTargetID == idA)
        #expect(group.suppressionReason == .scroll)

        // Blocked or still-suppressed settle does not reschedule.
        #expect(group.scrollDebounceSettled(isBlocked: true, isSuppressed: false, hasPendingHoverTask: false) == nil)
        #expect(group.scrollDebounceSettled(isBlocked: false, isSuppressed: true, hasPendingHoverTask: false) == nil)
        #expect(group.suppressedTargetID == idA)

        // Settling scroll without moving pointer clears scroll suppression and reschedules full hover delay.
        let rescheduled = group.scrollDebounceSettled(isBlocked: false, isSuppressed: false, hasPendingHoverTask: false)
        #expect(rescheduled == targetA)
        #expect(group.suppressedTargetID == nil)
        #expect(group.suppressionReason == nil)
        #expect(group.activeItem == nil)
        group.completeScheduledShow(for: idA, isBlocked: false, isSuppressed: false)
        #expect(group.activeItem?.targetID == idA)

        // Interaction suppression (e.g. click/key) is not weakened by a subsequent scroll.
        group.hideImmediately(moveGenerationCheckpoint: 8, reason: .interaction)
        #expect(group.suppressionReason == .interaction)
        group.hideImmediately(moveGenerationCheckpoint: 8, reason: .scroll)
        #expect(group.suppressionReason == .interaction)
        #expect(group.scrollDebounceSettled(isBlocked: false, isSuppressed: false, hasPendingHoverTask: false) == nil)
        #expect(group.pointerMoved(currentMoveGeneration: 9, isBlocked: false, isSuppressed: false, hasPendingHoverTask: false) == targetA)
    }

    @Test
    func menuDragAllowsIgnoresLayerFreezeAndEscalatesOnSecondaryButton() {
        let originToken = SessionToken()
        let otherMenuToken = SessionToken()
        let pageToken = SessionToken()
        let originID = ObjectIdentifier(originToken)
        let otherMenuID = ObjectIdentifier(otherMenuToken)
        let pageID = ObjectIdentifier(pageToken)

        var menuDrag = PointerHoverPressState(
            pressedButtonsMask: 1,
            blocksAllHover: false,
            originSessionIDs: [originID],
            menuDragKind: .menuItem
        )
        #expect(menuDrag.allowsHover(for: otherMenuID, isTooltip: false, isFrozen: false, ignoresLayerFreeze: true))
        #expect(!menuDrag.allowsHover(for: pageID, isTooltip: false, isFrozen: false, ignoresLayerFreeze: false))
        #expect(!menuDrag.allowsHover(for: otherMenuID, isTooltip: true, isFrozen: false, ignoresLayerFreeze: true))
        #expect(menuDrag.keepsMenuArrowPointer)

        menuDrag.updatePressedButtonsMask(0b11)
        #expect(menuDrag.blocksAllHover)
        #expect(!menuDrag.isMenuDrag)
        #expect(menuDrag.menuDragKind == nil)
        #expect(!menuDrag.allowsHover(for: otherMenuID, isTooltip: false, isFrozen: false, ignoresLayerFreeze: true))

        let nonMenuDrag = PointerHoverPressState(
            pressedButtonsMask: 1,
            blocksAllHover: false,
            originSessionIDs: [originID],
            menuDragKind: nil
        )
        #expect(!nonMenuDrag.allowsHover(for: otherMenuID, isTooltip: false, isFrozen: false, ignoresLayerFreeze: true))
        #expect(!nonMenuDrag.keepsMenuArrowPointer)
    }

    @Test
    func menuPressCaptureVariantsAndConsumedDismissEnforceBoundaries() {
        let originToken = SessionToken()
        let otherMenuToken = SessionToken()
        let originID = ObjectIdentifier(originToken)
        let otherMenuID = ObjectIdentifier(otherMenuToken)

        let scrollbarDrag = PointerHoverPressState(
            pressedButtonsMask: 1,
            blocksAllHover: false,
            originSessionIDs: [originID],
            menuDragKind: .menuScrollbar
        )
        #expect(!scrollbarDrag.allowsHover(for: originID, isTooltip: false, isFrozen: false))
        #expect(!scrollbarDrag.allowsHover(for: otherMenuID, isTooltip: false, isFrozen: false, ignoresLayerFreeze: true))
        #expect(scrollbarDrag.keepsMenuArrowPointer)

        let anchorDrag = PointerHoverPressState(
            pressedButtonsMask: 1,
            blocksAllHover: false,
            originSessionIDs: [originID],
            menuDragKind: .anchorControl
        )
        #expect(anchorDrag.allowsHover(for: originID, isTooltip: false, isFrozen: false))
        #expect(!anchorDrag.allowsHover(for: otherMenuID, isTooltip: false, isFrozen: false, ignoresLayerFreeze: true))
        #expect(anchorDrag.keepsMenuArrowPointer)

        let popoverDrag = PointerHoverPressState(
            pressedButtonsMask: 1,
            blocksAllHover: false,
            originSessionIDs: [originID],
            hasEditableTextPress: true,
            menuDragKind: .descriptionPopover
        )
        #expect(popoverDrag.allowsHover(for: originID, isTooltip: false, isFrozen: false))
        #expect(!popoverDrag.allowsHover(for: otherMenuID, isTooltip: false, isFrozen: false, ignoresLayerFreeze: true))
        #expect(!popoverDrag.keepsMenuArrowPointer)

        let colorPickerDrag = PointerHoverPressState(
            pressedButtonsMask: 1,
            blocksAllHover: false,
            originSessionIDs: [originID],
            hasEditableTextPress: true,
            menuDragKind: .colorPicker
        )
        #expect(!colorPickerDrag.keepsMenuArrowPointer)

        var dismissedPress = PointerHoverPressState(
            pressedButtonsMask: 1,
            blocksAllHover: false,
            originSessionIDs: [originID],
            consumedByDismiss: true
        )
        #expect(!dismissedPress.keepsMenuArrowPointer)
        #expect(!dismissedPress.blocksExternalSurfaceHover)
        #expect(dismissedPress.allowsHover(for: originID, isTooltip: false, isFrozen: false))
        #expect(!dismissedPress.allowsHover(for: otherMenuID, isTooltip: false, isFrozen: false))
        #expect(!dismissedPress.allowsHover(for: otherMenuID, isTooltip: false, isFrozen: false, ignoresLayerFreeze: true))
        #expect(!dismissedPress.allowsHover(for: originID, isTooltip: true, isFrozen: false))

        var normalPress = PointerHoverPressState(
            pressedButtonsMask: 1,
            blocksAllHover: false,
            originSessionIDs: [originID]
        )
        #expect(normalPress.blocksExternalSurfaceHover)
        normalPress.pressedButtonsMask &= ~1
        #expect(!normalPress.blocksExternalSurfaceHover)

        var draggedDismissPress = dismissedPress
        draggedDismissPress.blockAllHover()
        #expect(draggedDismissPress.blocksExternalSurfaceHover)

        dismissedPress.updatePressedButtonsMask(0b11)
        #expect(dismissedPress.blocksAllHover)
        #expect(dismissedPress.blocksExternalSurfaceHover)
        #expect(dismissedPress.keepsMenuArrowPointer)
        #expect(!dismissedPress.allowsHover(for: originID, isTooltip: false, isFrozen: false))
    }

    @Test
    func menuInputBarrierPassesOnlyActiveDragOutsideMenuAndAnchor() {
        #expect(MenuInputBarrier.passesPointerTracking(
            isTrackingAreaCrossing: false,
            isFromAnotherWindow: false,
            isPointerOnMenu: false,
            isTrackingActiveDrag: true
        ))
        #expect(!MenuInputBarrier.passesPointerTracking(
            isTrackingAreaCrossing: false,
            isFromAnotherWindow: false,
            isPointerOnMenu: false,
            isTrackingActiveDrag: false
        ))
        #expect(MenuInputBarrier.passesNonDismissingButton(
            isFromAnotherWindow: false,
            isPointerOnMenu: false,
            isPointerOnAnchorControl: false,
            isTrackingActiveDrag: true
        ))
        #expect(!MenuInputBarrier.passesNonDismissingButton(
            isFromAnotherWindow: false,
            isPointerOnMenu: false,
            isPointerOnAnchorControl: false,
            isTrackingActiveDrag: false
        ))
    }

    @Test
    @MainActor
    func submenuSafeAreaExitDefersSettleUntilAfterSessionSync() async {
        PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
        defer {
            PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
        }
        let highlight = MenuHighlightModel()
        highlight.open(selectablePositions: [0, 1, 2])
        let submenu = MenuSubmenuState<TestSubmenu>()
        submenu.parentHighlight = highlight

        let parentMenu = CGRect(x: 0, y: 0, width: 120, height: 100)
        let triggerFrame = CGRect(x: 6, y: 6, width: 108, height: 28)
        let submenuFrame = CGRect(x: 120, y: 6, width: 120, height: 80)

        submenu.notePointer(CGPoint(x: 60, y: 20), timestamp: 1.0, parentMenuFrame: parentMenu, triggerFrame: nil, submenuFrame: nil)
        submenu.noteItemHover(true, at: 0, trigger: .first, highlight: highlight)
        #expect(submenu.openParent == nil)
        #expect(highlight.highlightedPosition == 0)
        try? await Task.sleep(nanoseconds: 150_000_000)
        #expect(submenu.openParent == .first)

        // First diagonal step out of trigger after in-place 100ms hover open retains the trigger anchor.
        submenu.notePointer(CGPoint(x: 90, y: 40), timestamp: 1.15, parentMenuFrame: parentMenu, triggerFrame: triggerFrame, submenuFrame: submenuFrame)
        submenu.noteItemHover(false, at: 0, trigger: .first, highlight: highlight)
        submenu.noteItemHover(true, at: 1, trigger: nil, highlight: highlight)
        #expect(submenu.isPointerInSafeArea)
        #expect(submenu.openParent == .first)
        #expect(highlight.highlightedPosition == 0)

        // Exiting the safe area directly to item 2 must not flash item 1 before item 2 reports hover.
        submenu.notePointer(CGPoint(x: 30, y: 75), timestamp: 1.17, parentMenuFrame: parentMenu, triggerFrame: triggerFrame, submenuFrame: submenuFrame)
        #expect(highlight.highlightedPosition == 0)
        submenu.noteItemHover(false, at: 1, trigger: nil, highlight: highlight)
        submenu.noteItemHover(true, at: 2, trigger: nil, highlight: highlight)
        #expect(submenu.openParent == nil)
        #expect(highlight.highlightedPosition == 2)

        // Exiting the safe area onto non-corridor parent blank padding closes the submenu
        // and clears parent highlight once the synchronous pass finishes.
        await Task { @MainActor in }.value
        PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
        submenu.noteItemHover(false, at: 2, trigger: nil, highlight: highlight)
        highlight.selectPosition(0)
        submenu.open(.first)
        PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
        submenu.notePointer(CGPoint(x: 60, y: 20), timestamp: 2.0, parentMenuFrame: parentMenu, triggerFrame: triggerFrame, submenuFrame: submenuFrame)
        submenu.noteItemHover(true, at: 0, trigger: .first, highlight: highlight)
        submenu.notePointer(CGPoint(x: 90, y: 40), timestamp: 2.02, parentMenuFrame: parentMenu, triggerFrame: triggerFrame, submenuFrame: submenuFrame)
        submenu.noteItemHover(false, at: 0, trigger: .first, highlight: highlight)
        submenu.noteItemHover(true, at: 1, trigger: nil, highlight: highlight)
        submenu.notePointer(CGPoint(x: 30, y: 95), timestamp: 2.04, parentMenuFrame: parentMenu, triggerFrame: triggerFrame, submenuFrame: submenuFrame)
        submenu.noteItemHover(false, at: 1, trigger: nil, highlight: highlight)
        await Task { @MainActor in }.value
        #expect(submenu.openParent == nil)
        #expect(highlight.highlightedPosition == nil)
    }

    @Test
    @MainActor
    func submenuHoverOpenDelayCancelsOnSweepAndKeyboardAndSwitchesImmediatelyWhenOpen() async {
        PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
        defer {
            PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
        }
        let parentHighlight = MenuHighlightModel()
        let submenuHighlight = MenuHighlightModel()
        parentHighlight.open(selectablePositions: [0, 1, 2])
        let submenu = MenuSubmenuState<TestSubmenu>()
        submenu.parentHighlight = parentHighlight

        #expect(MenuSubmenuState<TestSubmenu>.hoverOpenDelayNanoseconds == 100_000_000)

        // 1. Fast sweep across trigger (< 100ms) highlights at 0ms, then cancels without opening.
        submenu.noteItemHover(true, at: 0, trigger: .first, highlight: parentHighlight)
        #expect(parentHighlight.highlightedPosition == 0)
        #expect(submenu.openParent == nil)
        try? await Task.sleep(nanoseconds: 25_000_000)
        #expect(submenu.openParent == nil)
        submenu.noteItemHover(false, at: 0, trigger: .first, highlight: parentHighlight)
        submenu.noteItemHover(true, at: 2, trigger: nil, highlight: parentHighlight)
        #expect(parentHighlight.highlightedPosition == 2)
        try? await Task.sleep(nanoseconds: 130_000_000)
        #expect(submenu.openParent == nil)
        #expect(parentHighlight.highlightedPosition == 2)

        // 2. Keyboard navigation during 100ms countdown cancels pending open.
        submenu.noteItemHover(false, at: 2, trigger: nil, highlight: parentHighlight)
        submenu.noteItemHover(true, at: 0, trigger: .first, highlight: parentHighlight)
        #expect(submenu.openParent == nil)
        #expect(submenu.handleMenuKey(
            keyCode: 125,
            isRepeat: false,
            parentHighlight: parentHighlight,
            submenuHighlight: submenuHighlight,
            submenuTriggerForPosition: { $0 == 0 ? .first : ($0 == 1 ? .second : nil) },
            onActivateParent: { _ in },
            onActivateSubmenu: { _, _ in },
            onDismiss: {}
        ))
        try? await Task.sleep(nanoseconds: 140_000_000)
        #expect(submenu.openParent == nil)

        // 3. Holding on trigger >= 100ms opens first submenu; moving to adjacent trigger switches at 0ms.
        PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
        submenu.noteItemHover(false, at: 0, trigger: .first, highlight: parentHighlight)
        submenu.noteItemHover(true, at: 0, trigger: .first, highlight: parentHighlight)
        #expect(submenu.openParent == nil)
        try? await Task.sleep(nanoseconds: 140_000_000)
        #expect(submenu.openParent == .first)
        #expect(parentHighlight.pinnedPosition == 0)

        submenu.noteItemHover(false, at: 0, trigger: .first, highlight: parentHighlight)
        submenu.noteItemHover(true, at: 1, trigger: .second, highlight: parentHighlight)
        #expect(submenu.openParent == .second)
        #expect(parentHighlight.highlightedPosition == 1)
        #expect(parentHighlight.pinnedPosition == 1)

        // 4. Click / keyboard open works at 0ms and cancels any pending hover open task.
        submenu.reset()
        PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
        submenu.noteItemHover(true, at: 0, trigger: .first, highlight: parentHighlight)
        #expect(submenu.openParent == nil)
        parentHighlight.selectPosition(1)
        submenu.open(.second)
        #expect(submenu.openParent == .second)
        try? await Task.sleep(nanoseconds: 140_000_000)
        #expect(submenu.openParent == .second)

        // 5. A pending hover task skipped by active scroll clears its slot so a later hover still opens.
        submenu.reset()
        PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
        submenu.noteItemHover(true, at: 0, trigger: .first, highlight: parentHighlight)
        PointerHoverScrollState.shared.noteScrolled()
        try? await Task.sleep(nanoseconds: 140_000_000)
        #expect(submenu.openParent == nil)
        PointerHoverScrollState.shared.settleScroll(recalculate: false)
        submenu.noteItemHover(true, at: 0, trigger: .first, highlight: parentHighlight)
        try? await Task.sleep(nanoseconds: 140_000_000)
        #expect(submenu.openParent == .first)
    }

    @Test
    @MainActor
    func submenuSafeAreaProtectsFastDiagonalUnlocksOnDecelerationAnd50msRest() async {
        PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
        defer {
            PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
        }
        #expect(MenuSubmenuSafeArea.pointerRestLimitNanoseconds == 50_000_000)
        #expect(MenuSubmenuSafeArea.minimumPointerSpeedPointsPerSecond == 100)
        #expect(!MenuSubmenuSafeArea.isMovingSlowly(
            from: CGPoint(x: 90, y: 40),
            at: 1.0,
            to: CGPoint(x: 90.1, y: 40),
            at: 1.0
        ))
        #expect(!MenuSubmenuSafeArea.isMovingSlowly(
            from: CGPoint(x: 90, y: 40),
            at: 1.0,
            to: CGPoint(x: 102.5, y: 40),
            at: 1.125
        ))
        #expect(MenuSubmenuSafeArea.isMovingSlowly(
            from: CGPoint(x: 90, y: 40),
            at: 1.0,
            to: CGPoint(x: 91, y: 40.5),
            at: 1.02
        ))

        let highlight = MenuHighlightModel()
        highlight.open(selectablePositions: [0, 1, 2])
        let submenu = MenuSubmenuState<TestSubmenu>()
        submenu.parentHighlight = highlight

        let parentMenu = CGRect(x: 0, y: 0, width: 120, height: 120)
        let triggerFrame = CGRect(x: 6, y: 6, width: 108, height: 28)
        let submenuFrame = CGRect(x: 120, y: 6, width: 120, height: 100)

        // Open trigger 0 after 100ms hover, then fast diagonal cross stays protected.
        submenu.notePointer(CGPoint(x: 60, y: 20), timestamp: 1.0, parentMenuFrame: parentMenu, triggerFrame: nil, submenuFrame: nil)
        submenu.noteItemHover(true, at: 0, trigger: .first, highlight: highlight)
        try? await Task.sleep(nanoseconds: 140_000_000)
        #expect(submenu.openParent == .first)

        // First sample inside safe area never falsely triggers slow unlock even after 140ms pause on trigger.
        submenu.notePointer(CGPoint(x: 85, y: 40), timestamp: 1.14, parentMenuFrame: parentMenu, triggerFrame: triggerFrame, submenuFrame: submenuFrame)
        submenu.noteItemHover(false, at: 0, trigger: .first, highlight: highlight)
        submenu.noteItemHover(true, at: 1, trigger: nil, highlight: highlight)
        #expect(submenu.isPointerInSafeArea)
        #expect(submenu.openParent == .first)
        #expect(highlight.highlightedPosition == 0)

        // Fast continuation (>= 100 pt/s: 12pt in 20ms = 600 pt/s) keeps protection.
        submenu.notePointer(CGPoint(x: 97, y: 46), timestamp: 1.16, parentMenuFrame: parentMenu, triggerFrame: triggerFrame, submenuFrame: submenuFrame)
        #expect(submenu.isPointerInSafeArea)
        #expect(submenu.openParent == .first)

        // Deceleration below 0.1 pt/ms (1.12pt in 20ms = 56 pt/s) unlocks immediately and settles onto item 1.
        submenu.notePointer(CGPoint(x: 98, y: 46.5), timestamp: 1.18, parentMenuFrame: parentMenu, triggerFrame: triggerFrame, submenuFrame: submenuFrame)
        #expect(!submenu.isPointerInSafeArea)
        await Task { @MainActor in }.value
        #expect(submenu.openParent == nil)
        #expect(highlight.highlightedPosition == 1)

        // Resting inside safe area over another trigger unlocks after 50ms and switches at 0ms.
        submenu.reset()
        PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
        highlight.selectPosition(0)
        submenu.open(.first)
        PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
        submenu.notePointer(CGPoint(x: 60, y: 20), timestamp: 2.0, parentMenuFrame: parentMenu, triggerFrame: triggerFrame, submenuFrame: submenuFrame)
        submenu.noteItemHover(true, at: 0, trigger: .first, highlight: highlight)
        submenu.notePointer(CGPoint(x: 90, y: 40), timestamp: 2.02, parentMenuFrame: parentMenu, triggerFrame: triggerFrame, submenuFrame: submenuFrame)
        submenu.noteItemHover(false, at: 0, trigger: .first, highlight: highlight)
        submenu.noteItemHover(true, at: 2, trigger: .second, highlight: highlight)
        #expect(submenu.isPointerInSafeArea)
        #expect(submenu.openParent == .first)

        try? await Task.sleep(nanoseconds: 100_000_000)
        #expect(!submenu.isPointerInSafeArea)
        #expect(submenu.openParent == .second)
        #expect(highlight.highlightedPosition == 2)
    }

    @Test
    @MainActor
    func submenuDirectCorridorStaysOpenAcrossSlowPaddingMovesPauseAndReversal() async {
        PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
        defer {
            PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
        }
        let highlight = MenuHighlightModel()
        highlight.open(selectablePositions: [0, 1, 2])
        let submenu = MenuSubmenuState<TestSubmenu>()
        submenu.parentHighlight = highlight

        // Trigger row 1 sits below row 0 with 6pt parent padding; submenu aligns its item 0 via -6pt offset.
        let parentMenu = CGRect(x: 0, y: 0, width: 120, height: 120)
        let triggerFrame = CGRect(x: 6, y: 34, width: 108, height: 28)
        let submenuFrame = CGRect(x: 120, y: 28, width: 120, height: 100)

        // Left-side submenu corridor geometry is symmetric across the parent's 6pt left padding.
        #expect(MenuSubmenuSafeArea.containsInCorridor(
            CGPoint(x: 123, y: 40),
            triggerFrame: CGRect(x: 126, y: 34, width: 108, height: 28),
            parentMenuFrame: CGRect(x: 120, y: 0, width: 120, height: 120),
            submenuFrame: CGRect(x: 0, y: 28, width: 120, height: 100)
        ))

        submenu.notePointer(CGPoint(x: 90, y: 35), timestamp: 1.0, parentMenuFrame: parentMenu, triggerFrame: nil, submenuFrame: nil)
        submenu.noteItemHover(true, at: 1, trigger: .first, highlight: highlight)
        try? await Task.sleep(nanoseconds: 140_000_000)
        #expect(submenu.openParent == .first)

        // Slowly cross parentMenu's 6pt right padding near the trigger's upper edge (< 100 pt/s),
        // reverse horizontally inside the corridor, and rest > 50ms: submenu must never close.
        submenu.notePointer(CGPoint(x: 115, y: 35), timestamp: 1.50, parentMenuFrame: parentMenu, triggerFrame: triggerFrame, submenuFrame: submenuFrame)
        submenu.noteItemHover(false, at: 1, trigger: .first, highlight: highlight)
        #expect(submenu.openParent == .first)
        #expect(highlight.highlightedPosition == 1)

        submenu.notePointer(CGPoint(x: 117, y: 35), timestamp: 1.60, parentMenuFrame: parentMenu, triggerFrame: triggerFrame, submenuFrame: submenuFrame)
        submenu.notePointer(CGPoint(x: 116, y: 36), timestamp: 1.70, parentMenuFrame: parentMenu, triggerFrame: triggerFrame, submenuFrame: submenuFrame)
        try? await Task.sleep(nanoseconds: 100_000_000)
        #expect(submenu.openParent == .first)
        #expect(highlight.highlightedPosition == 1)

        // Arriving in submenu keeps it open; retreating left from submenu into lower 6pt padding closes immediately.
        submenu.notePointer(CGPoint(x: 126, y: 75), timestamp: 1.85, parentMenuFrame: parentMenu, triggerFrame: triggerFrame, submenuFrame: submenuFrame)
        #expect(submenu.openParent == .first)
        submenu.notePointer(CGPoint(x: 117, y: 75), timestamp: 1.87, parentMenuFrame: parentMenu, triggerFrame: triggerFrame, submenuFrame: submenuFrame)
        await Task { @MainActor in }.value
        #expect(submenu.openParent == nil)
        #expect(highlight.highlightedPosition == nil)

        // Sliding vertically down (Δx == 0) from corridor into lower 6pt padding closes immediately (no trapezoid hold).
        func reopenTriggerInCorridor(at timestamp: TimeInterval) {
            PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
            highlight.selectPosition(1)
            submenu.open(.first)
            PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
            submenu.notePointer(CGPoint(x: 90, y: 48), timestamp: timestamp, parentMenuFrame: parentMenu, triggerFrame: triggerFrame, submenuFrame: submenuFrame)
            submenu.noteItemHover(true, at: 1, trigger: .first, highlight: highlight)
            submenu.notePointer(CGPoint(x: 116, y: 48), timestamp: timestamp + 0.02, parentMenuFrame: parentMenu, triggerFrame: triggerFrame, submenuFrame: submenuFrame)
            submenu.noteItemHover(false, at: 1, trigger: .first, highlight: highlight)
            #expect(submenu.openParent == .first)
        }

        reopenTriggerInCorridor(at: 2.0)
        submenu.notePointer(CGPoint(x: 116, y: 66), timestamp: 2.04, parentMenuFrame: parentMenu, triggerFrame: triggerFrame, submenuFrame: submenuFrame)
        #expect(!submenu.isPointerInSafeArea)
        await Task { @MainActor in }.value
        #expect(submenu.openParent == nil)
        #expect(highlight.highlightedPosition == nil)

        // Sliding vertically up (Δx == 0) from corridor into upper 6pt padding also closes immediately.
        reopenTriggerInCorridor(at: 2.2)
        submenu.notePointer(CGPoint(x: 116, y: 24), timestamp: 2.24, parentMenuFrame: parentMenu, triggerFrame: triggerFrame, submenuFrame: submenuFrame)
        #expect(!submenu.isPointerInSafeArea)
        await Task { @MainActor in }.value
        #expect(submenu.openParent == nil)
        #expect(highlight.highlightedPosition == nil)

        // Decelerating (< 100 pt/s) inside trapezoid over lower 6pt padding closes and clears parent highlight.
        reopenTriggerInCorridor(at: 2.4)
        submenu.notePointer(CGPoint(x: 118, y: 70), timestamp: 2.44, parentMenuFrame: parentMenu, triggerFrame: triggerFrame, submenuFrame: submenuFrame)
        #expect(submenu.isPointerInSafeArea)
        submenu.notePointer(CGPoint(x: 118.5, y: 70.5), timestamp: 2.46, parentMenuFrame: parentMenu, triggerFrame: triggerFrame, submenuFrame: submenuFrame)
        #expect(!submenu.isPointerInSafeArea)
        await Task { @MainActor in }.value
        #expect(submenu.openParent == nil)
        #expect(highlight.highlightedPosition == nil)

        // Resting 50ms inside trapezoid over lower 6pt padding closes and clears parent highlight.
        reopenTriggerInCorridor(at: 2.6)
        submenu.notePointer(CGPoint(x: 118, y: 70), timestamp: 2.64, parentMenuFrame: parentMenu, triggerFrame: triggerFrame, submenuFrame: submenuFrame)
        #expect(submenu.isPointerInSafeArea)
        try? await Task.sleep(nanoseconds: 100_000_000)
        #expect(!submenu.isPointerInSafeArea)
        #expect(submenu.openParent == nil)
        #expect(highlight.highlightedPosition == nil)
    }

    @Test
    func independentSecondaryPressPreservesHoveredOriginEvictsOnExitAndBlocksOthers() {
        let originToken = SessionToken()
        let otherToken = SessionToken()
        let otherMenuToken = SessionToken()
        let originID = ObjectIdentifier(originToken)
        let otherID = ObjectIdentifier(otherToken)
        let otherMenuID = ObjectIdentifier(otherMenuToken)

        var state = PointerHoverPressState(
            pressedButtonsMask: 2,
            blocksAllHover: true,
            originSessionIDs: [originID],
            consumedByDismiss: true
        )

        #expect(state.blocksExternalSurfaceHover)
        #expect(state.keepsMenuArrowPointer)
        #expect(state.allowsHover(for: originID, isTooltip: false, isFrozen: false))
        #expect(!state.allowsHover(for: otherID, isTooltip: false, isFrozen: false))
        #expect(!state.allowsHover(for: otherMenuID, isTooltip: false, isFrozen: false, ignoresLayerFreeze: true))
        #expect(!state.allowsHover(for: originID, isTooltip: true, isFrozen: false))

        state.handleSessionHoverEvaluation(sessionID: originID, isInside: true)
        #expect(state.allowsHover(for: originID, isTooltip: false, isFrozen: false))

        // Dragging out of the hovered origin evicts it so moving back in does not re-hover while held.
        state.handleSessionHoverEvaluation(sessionID: originID, isInside: false)
        #expect(!state.allowsHover(for: originID, isTooltip: false, isFrozen: false))
        state.handleSessionHoverEvaluation(sessionID: originID, isInside: true)
        #expect(!state.allowsHover(for: originID, isTooltip: false, isFrozen: false))

        // Escalating to primary + secondary (0b11) clears even a still-inside origin.
        var comboState = PointerHoverPressState(
            pressedButtonsMask: 2,
            blocksAllHover: true,
            originSessionIDs: [originID]
        )
        comboState.updatePressedButtonsMask(0b11)
        #expect(comboState.originSessionIDs.isEmpty)
        #expect(!comboState.allowsHover(for: originID, isTooltip: false, isFrozen: false))
    }

    @MainActor
    @Test
    func submenuKeyRoutingClearsFocusClosesSubmenuFirstAndGuardsRepeat() {
        defer {
            PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
        }
        let parentHighlight = MenuHighlightModel()
        let submenuHighlight = MenuHighlightModel()
        let submenu = MenuSubmenuState<TestSubmenu>()
        submenu.parentHighlight = parentHighlight
        submenu.onOpenParentChange = { parent in
            if parent != nil {
                submenuHighlight.open(selectablePositions: [0, 1], initiallySuppressed: true)
            } else {
                submenuHighlight.close()
            }
        }

        parentHighlight.open(selectablePositions: [0, 1])

        var activatedParent: [Int] = []
        var activatedSubmenu: [(TestSubmenu, Int)] = []
        var dismissCount = 0

        @discardableResult
        func send(
            _ keyCode: UInt16,
            modifierFlags: NSEvent.ModifierFlags = [],
            isRepeat: Bool = false
        ) -> Bool {
            submenu.handleMenuKey(
                keyCode: keyCode,
                modifierFlags: modifierFlags,
                isRepeat: isRepeat,
                parentHighlight: parentHighlight,
                submenuHighlight: submenuHighlight,
                submenuTriggerForPosition: { $0 == 1 ? .first : nil },
                onActivateParent: { activatedParent.append($0) },
                onActivateSubmenu: { activatedSubmenu.append(($0, $1)) },
                onDismiss: { dismissCount += 1 }
            )
        }

        // Navigate parent with Down arrow onto trigger (1), apply accessibility ring, then open with Right arrow.
        #expect(send(125))
        #expect(send(125))
        #expect(parentHighlight.highlightedPosition == 1)
        #expect(send(MenuGate.tabKeyCode))
        #expect(parentHighlight.accessibilityPosition == 0)
        #expect(send(MenuGate.tabKeyCode))
        #expect(parentHighlight.accessibilityPosition == 1)
        #expect(send(124))
        #expect(submenu.openParent == .first)
        #expect(parentHighlight.accessibilityPosition == nil)
        #expect(parentHighlight.highlightedPosition == 1)
        #expect(parentHighlight.pinnedPosition == 1)
        #expect(submenuHighlight.isOpen)
        #expect(submenuHighlight.highlightedPosition == nil)

        // Tab & Down act on open submenu without disturbing parent trigger highlight.
        #expect(send(MenuGate.tabKeyCode))
        #expect(submenuHighlight.accessibilityPosition == 0)
        #expect(submenuHighlight.highlightedPosition == 0)

        // Modified keys in open submenu are rejected without moving, activating, or closing.
        #expect(!send(125, modifierFlags: [.option]))
        #expect(!send(36, modifierFlags: [.option]))
        #expect(!send(49, modifierFlags: [.shift]))
        #expect(!send(53, modifierFlags: [.option]))
        #expect(!send(123, modifierFlags: [.option]))
        #expect(!send(MenuGate.tabKeyCode, modifierFlags: [.control]))
        #expect(submenuHighlight.accessibilityPosition == 0)
        #expect(submenu.openParent == .first)
        #expect(activatedSubmenu.isEmpty)
        #expect(dismissCount == 0)

        // Repeated Esc is consumed without firing; first real Esc clears submenu focus ring only.
        #expect(send(53, isRepeat: true))
        #expect(submenuHighlight.accessibilityPosition == 0)
        #expect(submenu.openParent == .first)

        #expect(send(53))
        #expect(submenuHighlight.accessibilityPosition == nil)
        #expect(submenu.openParent == .first)
        #expect(dismissCount == 0)

        // Second Esc closes only the submenu, keeping parent menu open & trigger highlighted.
        #expect(send(53))
        #expect(submenu.openParent == nil)
        #expect(!submenuHighlight.isOpen)
        #expect(parentHighlight.highlightedPosition == 1)
        #expect(dismissCount == 0)

        // Space (!isRepeat) on trigger re-opens submenu; Left arrow closes submenu keeping parent highlight.
        #expect(send(49, isRepeat: true))
        #expect(submenu.openParent == nil)
        #expect(send(49))
        #expect(submenu.openParent == .first)
        #expect(send(125))
        #expect(submenuHighlight.highlightedPosition == 0)
        #expect(send(36))
        #expect(activatedSubmenu.count == 1 && activatedSubmenu[0] == (.first, 0))
        #expect(send(123))
        #expect(submenu.openParent == nil)
        #expect(parentHighlight.highlightedPosition == 1)

        // With submenu closed and no accessibility ring, Esc dismisses parent; Return on item 0 activates parent.
        #expect(send(126))
        #expect(parentHighlight.highlightedPosition == 0)
        #expect(send(36))
        #expect(activatedParent == [0])
        #expect(send(53))
        #expect(dismissCount == 1)
    }

    @MainActor
    @Test
    func cardHighlightIsolatesHoverNotificationsWithoutPublishingAndPreservesSelectPriority() {
        PointerHoverScrollState.shared.settleScroll(recalculate: false)
        PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
        defer {
            PointerHoverScrollState.shared.settleScroll(recalculate: false)
            PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
        }

        let model = CardHighlightModel(keepsCurrentWhenPointerLeaves: true)
        var objectWillChangeCount = 0
        let willChangeCancellable = model.objectWillChange.sink {
            objectWillChangeCount += 1
        }
        defer { willChangeCancellable.cancel() }

        var events: [(String, Bool)] = []
        let subA = model.subscribeHover(for: "a") { events.append(("a", $0)) }
        let subB = model.subscribeHover(for: "b") { events.append(("b", $0)) }
        let subC = model.subscribeHover(for: "c") { events.append(("c", $0)) }
        defer {
            subA.cancel()
            subB.cancel()
            subC.cancel()
        }

        // Hover enter, duplicate no-op, leave-then-enter switch, and clear target only affected IDs.
        model.noteHover(true, id: "a")
        #expect(events.count == 1 && events[0] == ("a", true))
        #expect(objectWillChangeCount == 0)
        #expect(model.isPointerHovered("a"))
        #expect(model.isHovered("a"))

        events.removeAll()
        model.noteHover(true, id: "a")
        #expect(events.isEmpty)
        #expect(objectWillChangeCount == 0)

        model.noteHover(true, id: "b")
        #expect(events.count == 2 && events[0] == ("a", false) && events[1] == ("b", true))
        #expect(objectWillChangeCount == 0)

        events.removeAll()
        model.noteHover(false, id: "b")
        #expect(events.count == 1 && events[0] == ("b", false))
        #expect(objectWillChangeCount == 0)

        // Freeze holds displayed hover; notePress updates immediately; unfreeze syncs to latest raw hover.
        events.removeAll()
        model.noteHover(true, id: "a")
        #expect(events.count == 1 && events[0] == ("a", true))
        events.removeAll()

        model.setFrozen(true)
        model.noteHover(true, id: "b")
        #expect(events.isEmpty)
        #expect(model.hoveredID == "a")

        model.notePress(id: "b")
        #expect(events.count == 2 && events[0] == ("a", false) && events[1] == ("b", true))
        #expect(objectWillChangeCount == 0)

        events.removeAll()
        model.noteHover(true, id: "c")
        #expect(events.isEmpty)
        model.setFrozen(false)
        #expect(events.count == 2 && events[0] == ("b", false) && events[1] == ("c", true))
        #expect(objectWillChangeCount == 0)

        // Keyboard suppression clears hover via targeted notification without objectWillChange.
        events.removeAll()
        PointerHoverScrollState.shared.suppressHoverUntilMouseMoves(for: .main)
        #expect(events.count == 1 && events[0] == ("c", false))
        #expect(objectWillChangeCount == 0)

        events.removeAll()
        model.noteHover(true, id: "a")
        #expect(events.isEmpty)
        PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
        CardHighlightModel.syncAllForPointerStateChange()
        #expect(events.count == 1 && events[0] == ("a", true))
        #expect(objectWillChangeCount == 0)

        // clearHoverOnDisappear notifies only the previously hovered card.
        events.removeAll()
        model.clearHoverOnDisappear()
        #expect(events.count == 1 && events[0] == ("a", false))
        #expect(objectWillChangeCount == 0)

        // Select changes publish objectWillChange, never trigger hover callbacks, and override Hover visually.
        events.removeAll()
        model.noteHover(true, id: "a")
        #expect(events.count == 1 && events[0] == ("a", true))
        events.removeAll()

        model.setSelected("a")
        #expect(objectWillChangeCount == 1)
        #expect(events.isEmpty)
        #expect(model.isSelected("a"))
        #expect(model.isPointerHovered("a"))
        #expect(!model.isHovered("a"))

        model.setSelected("a")
        #expect(objectWillChangeCount == 1)

        model.setSelected("b")
        #expect(objectWillChangeCount == 2)
        #expect(events.isEmpty)
        #expect(model.isHovered("a"))
        #expect(model.isSelected("b"))
        #expect(!model.isHovered("b"))

        // reset() notifies old hoveredID even when selectedID is non-nil and publishes once for selectedID.
        model.reset()
        #expect(objectWillChangeCount == 3)
        #expect(events.count == 1 && events[0] == ("a", false))
        #expect(model.selectedID == nil)
        #expect(model.hoveredID == nil)

        // reset() with only hover active notifies old hoveredID without publishing objectWillChange.
        events.removeAll()
        model.noteHover(true, id: "c")
        events.removeAll()
        model.reset()
        #expect(objectWillChangeCount == 3)
        #expect(events.count == 1 && events[0] == ("c", false))

        // reset() when already empty is a strict no-op.
        events.removeAll()
        model.reset()
        #expect(objectWillChangeCount == 3)
        #expect(events.isEmpty)
    }

    @MainActor
    @Test
    func cardHighlightHoverSubscriptionsSupportMultipleSubscribersCancelAndDeinitCleanup() {
        PointerHoverScrollState.shared.settleScroll(recalculate: false)
        PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
        defer {
            PointerHoverScrollState.shared.settleScroll(recalculate: false)
            PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
        }

        let model = CardHighlightModel()
        var firstEvents: [Bool] = []
        var secondEvents: [Bool] = []

        var sub1: CardHighlightModel.HoverSubscription? = model.subscribeHover(for: "card-1") {
            firstEvents.append($0)
        }
        var sub2: CardHighlightModel.HoverSubscription? = model.subscribeHover(for: "card-1") {
            secondEvents.append($0)
        }

        #expect(sub1?.matches(model: model, cardID: "card-1") == true)
        #expect(sub1?.matches(model: model, cardID: "card-2") == false)

        model.noteHover(true, id: "card-1")
        #expect(firstEvents == [true])
        #expect(secondEvents == [true])

        // Cancelling the first subscription leaves the second intact (overlapping view lifecycle).
        sub1?.cancel()
        sub1 = nil
        model.noteHover(false, id: "card-1")
        #expect(firstEvents == [true])
        #expect(secondEvents == [true, false])

        // Releasing the remaining subscription cleans up via deinit.
        sub2 = nil
        model.noteHover(true, id: "card-1")
        #expect(secondEvents == [true, false])
    }

    @MainActor
    @Test
    func interfaceLayerHoverSuppressionScopesToMenusCommandPanelAndKeyboardNavigation() {
        let scrollState = PointerHoverScrollState.shared
        scrollState.settleScroll(recalculate: false)
        scrollState.clearSuppressionForOverlayClose(recalculate: false)
        defer {
            scrollState.settleScroll(recalculate: false)
            scrollState.clearSuppressionForOverlayClose(recalculate: false)
        }

        let registry = InterfaceLayerRegistry()
        let cardModel = CardHighlightModel()
        cardModel.registry = registry
        cardModel.layer = .workbenchPage
        cardModel.noteHover(true, id: "card-1")
        #expect(cardModel.hoveredID == "card-1")

        // 1. Opening a popup menu suppresses stationary hover and freezes the owning layer;
        //    closing the menu restores the revealed layer immediately even after keyboard nav or refresh.
        var menuToken: InterfaceLayerRegistry.OpenMenuToken? = registry.registerOpenMenu(ownedBy: .workbenchPage)
        #expect(menuToken != nil)
        #expect(registry.isFrozen(.workbenchPage))
        #expect(cardModel.isFrozen)
        #expect(scrollState.suppressedSurfaces.contains(.main))
        scrollState.suppressHoverUntilMouseMoves(for: .main)
        menuToken = nil
        #expect(!registry.isFrozen(.workbenchPage))
        #expect(!cardModel.isFrozen)
        #expect(!scrollState.suppressedSurfaces.contains(.main))
        #expect(cardModel.hoveredID == "card-1")

        // 2. Opening Command Panel enters stationary hover suppression; closing clears it.
        cardModel.noteHover(true, id: "card-2")
        registry.setOpen(.commandPanel, true)
        #expect(registry.isFrozen(.workbenchPage))
        #expect(scrollState.suppressedSurfaces.contains(.main))
        registry.setOpen(.commandPanel, false)
        #expect(!registry.isFrozen(.workbenchPage))
        #expect(!scrollState.suppressedSurfaces.contains(.main))
        #expect(cardModel.hoveredID == "card-2")

        // 3. Opening/closing dialogs and stacked dialogs does not suppress hover,
        //    and clears stale keyboard suppression from lower layers.
        scrollState.suppressHoverUntilMouseMoves(for: .main)
        #expect(scrollState.suppressedSurfaces.contains(.main))
        registry.setOpen(.dialog, true)
        #expect(registry.isFrozen(.workbenchPage))
        #expect(!scrollState.suppressedSurfaces.contains(.main))

        scrollState.suppressHoverUntilMouseMoves(for: .main)
        registry.setOpen(.stackedDialog, true)
        #expect(registry.isFrozen(.dialog))
        #expect(!scrollState.suppressedSurfaces.contains(.main))

        registry.setOpen(.stackedDialog, false)
        #expect(!registry.isFrozen(.dialog))
        #expect(registry.isFrozen(.workbenchPage))
        #expect(!scrollState.suppressedSurfaces.contains(.main))

        registry.setOpen(.dialog, false)
        #expect(!registry.isFrozen(.workbenchPage))
        #expect(!cardModel.isFrozen)
        #expect(!scrollState.suppressedSurfaces.contains(.main))

        // 4. Full-window switches (.playbackPage / .playbackOverlay) clear residual hover on both sides
        //    without entering stationary hover suppression.
        cardModel.noteHover(true, id: "card-3")
        #expect(cardModel.hoveredID == "card-3")
        registry.setOpen(.playbackPage, true)
        #expect(cardModel.hoveredID == nil)
        #expect(!scrollState.suppressedSurfaces.contains(.main))
        registry.setOpen(.playbackOverlay, true)
        #expect(!scrollState.suppressedSurfaces.contains(.main))
        registry.setOpen(.playbackOverlay, false)
        #expect(!scrollState.suppressedSurfaces.contains(.main))
        registry.setOpen(.playbackPage, false)
        #expect(!registry.isFrozen(.workbenchPage))
        #expect(!scrollState.suppressedSurfaces.contains(.main))

        // 5. Scroll debounce settle preserves active keyboard suppression until physical pointer movement.
        scrollState.suppressHoverUntilMouseMoves(for: .main)
        scrollState.noteScrolled()
        scrollState.settleScroll(recalculate: true)
        #expect(scrollState.suppressedSurfaces.contains(.main))
        let wakeOrigin = NSEvent.mouseLocation
        _ = scrollState.notePointerMoved(
            atScreenLocation: CGPoint(x: wakeOrigin.x + 1.0, y: wakeOrigin.y),
            deferWindowEvaluation: true
        )
        #expect(!scrollState.suppressedSurfaces.contains(.main))

        // 6. Disappeared PointerHoverSession clears delivered hover immediately and ignores late evaluate().
        let session = PointerHoverSession()
        var hoverEvents: [Bool] = []
        session.action = { hoverEvents.append($0) }
        _ = session.gate.report(.hovered, isFrozen: false)
        session.handleViewDisappeared()
        #expect(hoverEvents == [false])
        session.evaluate()
        #expect(hoverEvents == [false])
    }

    @MainActor
    @Test
    func stationaryHoverSuppressionAndMenuCheckpointsIsolateMainAndSettingsSurfaces() {
        let scrollState = PointerHoverScrollState.shared
        scrollState.settleScroll(recalculate: false)
        scrollState.clearSuppressionForOverlayClose(recalculate: false)
        defer {
            scrollState.settleScroll(recalculate: false)
            scrollState.clearSuppressionForOverlayClose(recalculate: false)
        }

        let mainRegistry = InterfaceLayerRegistry()
        let settingsRegistry = InterfaceLayerRegistry(fallbackSurface: .settings)
        #expect(mainRegistry.tooltipSurface == .main)
        #expect(settingsRegistry.tooltipSurface == .settings)

        let mainCard = CardHighlightModel()
        mainCard.registry = mainRegistry
        mainCard.layer = .workbenchPage
        mainCard.noteHover(true, id: "card-main")
        #expect(mainCard.hoveredID == "card-main")

        let mainMenu = MenuHighlightModel(surface: .main)
        let settingsMenu = MenuHighlightModel(surface: .settings)
        mainMenu.open(selectablePositions: [0, 1], initiallySuppressed: true)
        settingsMenu.open(selectablePositions: [0, 1], initiallySuppressed: true)
        #expect(mainMenu.isSuppressedByKeyboard)
        #expect(settingsMenu.isSuppressedByKeyboard)

        // Suppressing .main must not suppress .settings, and refreshing .settings must not clear .main or its menu checkpoint.
        scrollState.suppressHoverUntilMouseMoves(for: .main)
        #expect(scrollState.suppressedSurfaces.contains(.main))
        #expect(!scrollState.suppressedSurfaces.contains(.settings))
        #expect(!scrollState.isHoverBlocked(for: .settings))
        #expect(mainCard.hoveredID == nil)

        scrollState.refreshHoverAfterInterfaceChange(for: .settings)
        #expect(scrollState.suppressedSurfaces.contains(.main))
        #expect(mainMenu.isSuppressedByKeyboard)
        #expect(!settingsMenu.isSuppressedByKeyboard)

        // Conversely, suppressing .settings via its registry menu must not clear .main card hover or get wiped by .main clear.
        scrollState.clearSuppressionForOverlayClose(for: .main, recalculate: false)
        mainCard.noteHover(true, id: "card-main")
        #expect(mainCard.hoveredID == "card-main")

        var settingsMenuToken: InterfaceLayerRegistry.OpenMenuToken? = settingsRegistry.registerOpenMenu(ownedBy: .workbenchPage)
        #expect(settingsMenuToken != nil)
        #expect(scrollState.suppressedSurfaces.contains(.settings))
        #expect(!scrollState.suppressedSurfaces.contains(.main))
        #expect(mainCard.hoveredID == "card-main")

        scrollState.clearSuppressionForOverlayClose(for: .main, recalculate: false)
        #expect(scrollState.suppressedSurfaces.contains(.settings))

        // Physical pointer displacement wakes both surfaces uniformly.
        scrollState.suppressHoverUntilMouseMoves(for: .main)
        let origin = NSEvent.mouseLocation
        _ = scrollState.notePointerMoved(
            atScreenLocation: CGPoint(x: origin.x + 1.0, y: origin.y),
            deferWindowEvaluation: true
        )
        #expect(!scrollState.suppressedSurfaces.contains(.main))
        #expect(!scrollState.suppressedSurfaces.contains(.settings))
        settingsMenuToken = nil
    }

    @MainActor
    @Test
    func inPlaceMouseReleasePreservesStationaryTooltipInteractionSuppression() {
        let scrollState = PointerHoverScrollState.shared
        let tooltipCenter = TooltipCenter.shared
        scrollState.settleScroll(recalculate: false)
        scrollState.clearSuppressionForOverlayClose(recalculate: false)
        tooltipCenter.dismiss()
        defer {
            tooltipCenter.dismiss()
            scrollState.settleScroll(recalculate: false)
            scrollState.clearSuppressionForOverlayClose(recalculate: false)
        }

        let origin = NSEvent.mouseLocation
        let anchor = CGRect(x: 40, y: 80, width: 120, height: 28)
        let newTargetID = UUID()

        tooltipCenter.hideImmediately(for: .main)
        let generationBefore = scrollState.pointerMoveGeneration

        // 1. In-place release with recorded wake origin keeps pointerMoveGeneration and Tooltip .interaction suppression intact.
        scrollState.syncAfterMouseButtonReleased(atScreenLocation: origin, recheckCards: false)
        #expect(scrollState.pointerMoveGeneration == generationBefore)

        // 2. Even if overlay close cleared the wake origin, in-place release must never forge a pointerMoveGeneration bump.
        scrollState.clearSuppressionForOverlayClose(for: .main, recalculate: false)
        scrollState.syncAfterMouseButtonReleased(atScreenLocation: origin, recheckCards: false)
        #expect(scrollState.pointerMoveGeneration == generationBefore)

        // Newly arrived target under the stationary pointer stays suppressed (no auto-pop).
        tooltipCenter.hoverBegan(
            targetID: newTargetID,
            surface: .main,
            scenarioID: "table.cell.display_title",
            anchorRect: anchor,
            label: "Subtitle.srt",
            hoverDelay: 0
        )
        #expect(tooltipCenter.suppressedTargetID(for: .main) == newTargetID)
        #expect(tooltipCenter.activeItem(for: .main) == nil)

        // Physical movement clears interaction suppression cleanly.
        _ = scrollState.notePointerMoved(
            atScreenLocation: CGPoint(x: origin.x + 1.0, y: origin.y),
            deferWindowEvaluation: true
        )
        tooltipCenter.notePointerMoved(for: .main)
        #expect(scrollState.pointerMoveGeneration != generationBefore)
        #expect(tooltipCenter.suppressedTargetID(for: .main) == nil)
    }

    @Test
    func nativeChromeHotzoneCoversOuterAndInnerResizeEdgesAndVisibleTrafficLightsOnly() {
        let contentRect = CGRect(x: 0, y: 0, width: 1000, height: 700)
        let trafficLights = CGRect(x: 24, y: 668, width: 54, height: 16)

        // Outer and inner resize edges/corners match only when resizable and non-fullscreen.
        #expect(CueSeekerWindow.isNativeChromeHotzone(at: CGPoint(x: -5, y: 350), contentRect: contentRect, trafficLightBounds: trafficLights, isResizable: true, isFullScreen: false))
        #expect(CueSeekerWindow.isNativeChromeHotzone(at: CGPoint(x: 1008, y: -6), contentRect: contentRect, trafficLightBounds: trafficLights, isResizable: true, isFullScreen: false))
        #expect(CueSeekerWindow.isNativeChromeHotzone(at: CGPoint(x: 4, y: 350), contentRect: contentRect, trafficLightBounds: trafficLights, isResizable: true, isFullScreen: false))
        #expect(CueSeekerWindow.isNativeChromeHotzone(at: CGPoint(x: 988, y: 12), contentRect: contentRect, trafficLightBounds: trafficLights, isResizable: true, isFullScreen: false))
        #expect(!CueSeekerWindow.isNativeChromeHotzone(at: CGPoint(x: -15, y: 350), contentRect: contentRect, trafficLightBounds: trafficLights, isResizable: true, isFullScreen: false))
        #expect(!CueSeekerWindow.isNativeChromeHotzone(at: CGPoint(x: 50, y: 350), contentRect: contentRect, trafficLightBounds: trafficLights, isResizable: true, isFullScreen: false))
        #expect(!CueSeekerWindow.isNativeChromeHotzone(at: CGPoint(x: -5, y: 350), contentRect: contentRect, trafficLightBounds: trafficLights, isResizable: false, isFullScreen: false))
        #expect(!CueSeekerWindow.isNativeChromeHotzone(at: CGPoint(x: 4, y: 350), contentRect: contentRect, trafficLightBounds: trafficLights, isResizable: true, isFullScreen: true))

        // Visible traffic lights (including margin) match even on non-resizable windows, but never when hidden or fullscreen.
        #expect(CueSeekerWindow.isNativeChromeHotzone(at: CGPoint(x: 50, y: 676), contentRect: contentRect, trafficLightBounds: trafficLights, isResizable: false, isFullScreen: false))
        #expect(CueSeekerWindow.isNativeChromeHotzone(at: CGPoint(x: 18, y: 676), contentRect: contentRect, trafficLightBounds: trafficLights, isResizable: true, isFullScreen: false))
        #expect(!CueSeekerWindow.isNativeChromeHotzone(at: CGPoint(x: 100, y: 676), contentRect: contentRect, trafficLightBounds: trafficLights, isResizable: true, isFullScreen: false))
        #expect(!CueSeekerWindow.isNativeChromeHotzone(at: CGPoint(x: 50, y: 676), contentRect: contentRect, trafficLightBounds: nil, isResizable: true, isFullScreen: false))
        #expect(!CueSeekerWindow.isNativeChromeHotzone(at: CGPoint(x: 50, y: 676), contentRect: contentRect, trafficLightBounds: trafficLights, isResizable: true, isFullScreen: true))
    }
}
