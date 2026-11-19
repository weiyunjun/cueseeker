import Foundation
import Testing
@testable import CueSeekerApp

@Suite
struct PointerHoverPressStateTests {
    private final class SessionToken {}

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
}
