import CoreGraphics
import Foundation
import Testing
@testable import CueSeekerApp

@Suite
struct PointerHoverPressStateTests {
    private final class SessionToken {}
    private enum TestSubmenu: Hashable { case first }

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
    func textSelectionActivationEvictsOriginOnlyAfterExitingContainer() {
        let rowToken = SessionToken()
        let rowID = ObjectIdentifier(rowToken)

        var state = PointerHoverPressState(
            pressedButtonsMask: 1,
            blocksAllHover: false,
            originSessionIDs: [rowID]
        )

        // Normal drag before text selection activates does not evict on exit.
        state.handleSessionHoverEvaluation(sessionID: rowID, isInside: false)
        #expect(state.allowsHover(for: rowID, isTooltip: false, isFrozen: false))

        // Once text selection activates, remaining inside preserves row hover,
        // whereas exiting evicts the container so re-entering does not flash back.
        state.hasActivatedTextSelection = true
        state.handleSessionHoverEvaluation(sessionID: rowID, isInside: true)
        #expect(state.allowsHover(for: rowID, isTooltip: false, isFrozen: false))

        state.handleSessionHoverEvaluation(sessionID: rowID, isInside: false)
        #expect(!state.allowsHover(for: rowID, isTooltip: false, isFrozen: false))
        state.handleSessionHoverEvaluation(sessionID: rowID, isInside: true)
        #expect(!state.allowsHover(for: rowID, isTooltip: false, isFrozen: false))
    }

    @Test
    func pointerShapeModelOverridesHandCardsDuringTextDragOrMoreButtonPress() {
        var model = PointerShapeModel()
        _ = model.cardHover(true, id: "card-1", showsHand: true, followsPointer: true)

        #expect(model.pointerMoved(over: .arrow, isMenuOpen: false) == .grab)
        #expect(model.pointerMoved(over: .iBeam, isMenuOpen: false, overridesHandCards: true) == .iBeam)
        #expect(model.pointerMoved(over: .arrow, isMenuOpen: false, overridesHandCards: true) == .arrow)
        #expect(model.pointerMoved(over: .arrow, isMenuOpen: false, overridesHandCards: false) == .grab)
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
            isMenuDrag: true
        )
        #expect(menuDrag.allowsHover(for: otherMenuID, isTooltip: false, isFrozen: false, ignoresLayerFreeze: true))
        #expect(!menuDrag.allowsHover(for: pageID, isTooltip: false, isFrozen: false, ignoresLayerFreeze: false))
        #expect(!menuDrag.allowsHover(for: otherMenuID, isTooltip: true, isFrozen: false, ignoresLayerFreeze: true))

        menuDrag.updatePressedButtonsMask(0b11)
        #expect(menuDrag.blocksAllHover)
        #expect(!menuDrag.isMenuDrag)
        #expect(!menuDrag.allowsHover(for: otherMenuID, isTooltip: false, isFrozen: false, ignoresLayerFreeze: true))

        let nonMenuDrag = PointerHoverPressState(
            pressedButtonsMask: 1,
            blocksAllHover: false,
            originSessionIDs: [originID],
            isMenuDrag: false
        )
        #expect(!nonMenuDrag.allowsHover(for: otherMenuID, isTooltip: false, isFrozen: false, ignoresLayerFreeze: true))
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

        submenu.noteItemHover(true, at: 0, trigger: .first, highlight: highlight)
        submenu.notePointer(CGPoint(x: 60, y: 20), parentMenuFrame: parentMenu, triggerFrame: triggerFrame, submenuFrame: submenuFrame)
        submenu.notePointer(CGPoint(x: 90, y: 40), parentMenuFrame: parentMenu, triggerFrame: triggerFrame, submenuFrame: submenuFrame)
        submenu.noteItemHover(false, at: 0, trigger: .first, highlight: highlight)
        submenu.noteItemHover(true, at: 1, trigger: nil, highlight: highlight)
        #expect(submenu.isPointerInSafeArea)
        #expect(submenu.openParent == .first)
        #expect(highlight.highlightedPosition == 0)

        // Exiting the safe area directly to item 2 must not flash item 1 before item 2 reports hover.
        submenu.notePointer(CGPoint(x: 30, y: 75), parentMenuFrame: parentMenu, triggerFrame: triggerFrame, submenuFrame: submenuFrame)
        #expect(highlight.highlightedPosition == 0)
        submenu.noteItemHover(false, at: 1, trigger: nil, highlight: highlight)
        submenu.noteItemHover(true, at: 2, trigger: nil, highlight: highlight)
        #expect(submenu.openParent == nil)
        #expect(highlight.highlightedPosition == 2)

        // Exiting the safe area onto empty padding clears the submenu once the synchronous pass finishes.
        submenu.noteItemHover(false, at: 2, trigger: nil, highlight: highlight)
        submenu.noteItemHover(true, at: 0, trigger: .first, highlight: highlight)
        submenu.notePointer(CGPoint(x: 60, y: 20), parentMenuFrame: parentMenu, triggerFrame: triggerFrame, submenuFrame: submenuFrame)
        submenu.notePointer(CGPoint(x: 90, y: 40), parentMenuFrame: parentMenu, triggerFrame: triggerFrame, submenuFrame: submenuFrame)
        submenu.noteItemHover(false, at: 0, trigger: .first, highlight: highlight)
        submenu.noteItemHover(true, at: 1, trigger: nil, highlight: highlight)
        submenu.notePointer(CGPoint(x: 30, y: 95), parentMenuFrame: parentMenu, triggerFrame: triggerFrame, submenuFrame: submenuFrame)
        submenu.noteItemHover(false, at: 1, trigger: nil, highlight: highlight)
        await Task.yield()
        #expect(submenu.openParent == nil)
        #expect(highlight.highlightedPosition == nil)
    }
}
