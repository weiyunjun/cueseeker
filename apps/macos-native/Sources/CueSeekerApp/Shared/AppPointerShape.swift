import AppKit
import SwiftUI

/// The shapes the pointer takes in CueSeeker.
enum PointerShape: Equatable {
    case arrow
    case grab
    case iBeam

    var cursor: NSCursor {
        switch self {
        case .arrow: .arrow
        case .grab: .pointingHand
        case .iBeam: .iBeam
        }
    }
}

/// An AppKit surface that answers the shape for a point of its own. It is
/// asked only when the pointer really moved.
@MainActor
protocol PointerShapeProviding: AnyObject {
    func pointerShape(atWindowPoint point: CGPoint) -> PointerShape
}

/// The decision, kept free of AppKit so tests can drive it with the event
/// sequences of `docs/human/requirements/20260902-UI-Pointer Shape Follows
/// Pointer Movement.md`.
///
/// The shape changes on three occasions only. The pointer really moved, and
/// what is under it is asked. A reset — an interface switch, a menu or a
/// dialog opening — puts the arrow back until the next movement. Or the
/// hand's target lost its highlight to something other than the pointer.
/// Nothing else moves it: not the wheel, not a key, not a layout change under
/// a pointer that stayed put.
struct PointerShapeModel: Equatable {
    private(set) var shape: PointerShape = .arrow
    /// The cards under the pointer that would show the hand. SwiftUI reports
    /// them whether or not the pointer moved, so they are bookkeeping until a
    /// movement, or a hover the pointer itself caused, asks for a decision.
    private var handCardsUnderPointer: Set<String> = []

    /// A real pointer movement. `surfaceShape` is what the surface under the
    /// pointer answers; a hand card under the pointer wins over it. While a
    /// menu owns input, movement decides nothing and the arrow stays, except
    /// when a selectable text popover explicitly permits `.iBeam` over its text.
    mutating func pointerMoved(
        over surfaceShape: PointerShape,
        isMenuOpen: Bool,
        allowsMenuModalIBeam: Bool = false,
        overridesHandCards: Bool = false
    ) -> PointerShape? {
        if isMenuOpen {
            guard allowsMenuModalIBeam else {
                return nil
            }
            return apply(surfaceShape == .iBeam ? .iBeam : .arrow)
        }
        if overridesHandCards {
            return apply(surfaceShape)
        }
        return apply(handCardsUnderPointer.isEmpty ? surfaceShape : .grab)
    }

    /// A card's hover report. Returns whether the report calls for a decision
    /// now, which is only when the pointer caused it — the card's highlight
    /// model knows — so a card that slid under a still pointer changes nothing.
    mutating func cardHover(
        _ isHovered: Bool,
        id: String,
        showsHand: Bool,
        followsPointer: Bool
    ) -> Bool {
        if isHovered, showsHand {
            handCardsUnderPointer.insert(id)
        } else {
            handCardsUnderPointer.remove(id)
        }
        return followsPointer
    }

    /// Rules 3 and 4: the arrow, while a menu owns input or when leaving the
    /// window.
    mutating func reset() -> PointerShape {
        apply(.arrow)
    }

    mutating func clearHandCards() {
        handCardsUnderPointer.removeAll()
    }

    private mutating func apply(_ next: PointerShape) -> PointerShape {
        shape = next
        return next
    }
}

/// The one place the App decides a pointer shape.
///
/// AppKit re-evaluates the cursor for the pointer's current location at every
/// display cycle — after a scroll, a layout change, a key that moved a
/// selection — and applies whatever cursor rect it finds there, or the arrow
/// when it finds none; SwiftUI used to answer from geometry through its
/// hosting view's cursor update. That is measured, not assumed; see the
/// implementation record. A shape left to them follows geometry instead of
/// the pointer, which the requirement forbids. So the shape is decided here,
/// on real movement and on the resets and at no other time, and every surface
/// carries that one decided shape in a cursor rect over its whole area, so
/// what AppKit applies at the display cycle is the decision already made.
@MainActor
enum AppPointerShape {
    private(set) static var model = PointerShapeModel()
    private static weak var window: NSWindow?
    private static var isMenuOpen: () -> Bool = { false }
    private static var allowsMenuModalIBeam: () -> Bool = { false }
    private static var runLoopObserver: CFRunLoopObserver?

    static func attach(
        to window: NSWindow,
        isMenuOpen: @escaping @MainActor () -> Bool,
        allowsMenuModalIBeam: @escaping @MainActor () -> Bool = { false }
    ) {
        self.window = window
        self.isMenuOpen = isMenuOpen
        self.allowsMenuModalIBeam = allowsMenuModalIBeam
        installRestore()
    }

    static func manages(_ candidate: NSWindow?) -> Bool {
        guard let candidate else {
            return false
        }
        return candidate === window
    }

    /// The cursor a surface registers over its whole visible area, from
    /// `resetCursorRects`. AppKit applies a cursor rect synchronously in the
    /// same pass that would otherwise fall back to the arrow, so the rect is
    /// how the decided shape survives a scroll or a layout change under a
    /// pointer that did not move. The rect is rebuilt only when the shape
    /// changes.
    static var rectCursor: NSCursor {
        model.shape.cursor
    }

    /// AppKit still states a shape of its own now and then: the arrow when
    /// the pointer leaves a tracking area or the window becomes key, the
    /// I-beam from a text view's own tracking. None of those is a movement,
    /// so none may change the shape. The owner's shape is put back at the end
    /// of every run loop pass. Only the App's own three shapes are corrected,
    /// so a cursor AppKit chose for a reason of its own is left alone, and
    /// nothing is stated while the pointer is outside the window or the App
    /// is not active, where the cursor belongs to somebody else.
    private static func installRestore() {
        guard runLoopObserver == nil else {
            return
        }
        let observer = CFRunLoopObserverCreateWithHandler(
            kCFAllocatorDefault,
            CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.exit.rawValue,
            true,
            CFIndex.max
        ) { _, _ in
            MainActor.assumeIsolated {
                followPointerOwnership()
            }
        }
        runLoopObserver = observer
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    /// The shape is the App's only while the pointer is over the App's own
    /// window. Over anybody else's — the Settings window, a menu, another App
    /// — the cursor belongs to that window, so the held shape goes back to the
    /// arrow and nothing is stated until the pointer comes back.
    private static func followPointerOwnership() {
        PointerHoverSession.syncActiveHoverWindowRectsIfNeeded()
        guard isPointerOverOwnWindow() else {
            releaseToOtherWindow()
            return
        }
        reclaimAfterRealMovement()
        restoreIfAppKitTookOver()
    }

    /// Which window the pointer is really on, asked of the window server while
    /// CueSeeker is active. Even when another CueSeeker window (such as Settings)
    /// is key, exposed regions of the main window own their pointer shape, while
    /// any region covered by Settings or another window yields ownership to it.
    private static func isPointerOverOwnWindow() -> Bool {
        guard let window, NSApp.isActive else {
            return false
        }
        return NSWindow.windowNumber(
            at: NSEvent.mouseLocation,
            belowWindowWithWindowNumber: 0
        ) == window.windowNumber
    }

    private static func currentPointerLocation(in window: NSWindow) -> CGPoint {
        window.mouseLocationOutsideOfEventStream
    }

    private static func releaseToOtherWindow() {
        isPointerOutsideOwnWindow = true
        let hadCustomShape = model.shape != .arrow
        setRectShape(model.reset())
        if hadCustomShape {
            NSCursor.arrow.set()
        }
    }

    static func manages(_ candidateWindow: NSWindow) -> Bool {
        window === candidateWindow
    }

    static var hasActiveTextDrag: Bool {
        SubtitleTableActiveTextDragState.isDraggingSelection
            || WorkbenchStaticTextSelectionCoordinator.shared.activeDraggingPointerShape != nil
            || PlaybackSubtitleFocusReelDocumentView.isActivelyDraggingSelection
    }

    private static func reclaimAfterRealMovement() {
        guard isPointerOutsideOwnWindow else {
            return
        }
        isPointerOutsideOwnWindow = false
        reevaluate()
    }

    private static func restoreIfAppKitTookOver() {
        let cursor = model.shape.cursor
        let current = NSCursor.current
        guard current !== cursor,
              [NSCursor.arrow, NSCursor.iBeam, NSCursor.pointingHand].contains(where: { $0 === current })
        else {
            return
        }
        cursor.set()
    }

    /// From the window, once it has dispatched a real pointer movement.
    static func pointerMoved(in window: NSWindow, at windowPoint: CGPoint) {
        guard window === self.window else {
            return
        }
        guard !PointerHoverScrollState.shared.isHoverSuppressed || hasActiveTextDrag else {
            return
        }
        decide(at: windowPoint)
    }

    /// From a card's highlight model, for every hover report it receives.
    static func noteCardHover(
        _ isHovered: Bool,
        id: String,
        showsHand: Bool,
        followsPointer: Bool
    ) {
        guard model.cardHover(
            isHovered,
            id: id,
            showsHand: showsHand,
            followsPointer: followsPointer
        ) else {
            return
        }
        guard !PointerHoverScrollState.shared.isSuppressedByKeyboardOrController else {
            return
        }
        guard let window else {
            _ = model.pointerMoved(over: .arrow, isMenuOpen: isMenuOpen())
            return
        }
        decide(at: currentPointerLocation(in: window))
    }

    static func noteKeyboardOrControllerSuppressedHover() {
        model.clearHandCards()
        guard !hasActiveTextDrag else {
            return
        }
        if model.shape == .grab || model.shape == .iBeam {
            set(model.reset())
        }
    }

    /// Resets the pointer shape to `.arrow` (e.g. while a menu owns input).
    static func reset() {
        set(model.reset())
    }

    /// Re-evaluates the pointer shape at the current pointer location when
    /// the cursor is visible and pointer hover is not suppressed.
    static func reevaluate() {
        guard !PointerHoverScrollState.shared.isHoverBlocked,
              let window
        else {
            return
        }
        decide(at: currentPointerLocation(in: window))
    }

    /// Clears stale card hover state from an outgoing interface and
    /// re-evaluates the pointer shape once the new interface lays out.
    static func reevaluateAfterInterfaceChange() {
        WorkbenchStaticTextSelectionCoordinator.shared.clearSelection()
        model.clearHandCards()
        reevaluate()
        Task { @MainActor in
            reevaluate()
        }
    }

    /// AppKit asked what the cursor should be, for the rect a surface carries.
    /// The answer is the shape already decided; nothing is decided again.
    static func restate() {
        model.shape.cursor.set()
    }

    private static func decide(at windowPoint: CGPoint) {
        // A movement over somebody else's window is not this window's to read:
        // while the main window is key it keeps receiving movements wherever
        // the pointer is, and hit testing them would answer for the surface
        // that happens to lie under the other window.
        guard isPointerOverOwnWindow() else {
            return
        }
        let isActiveTextDrag = hasActiveTextDrag
        let overridesHandCards = isActiveTextDrag
            || (window.map { PointerHoverSession.shouldOverrideHandCardsDuringPress(in: $0) } ?? false)
        set(model.pointerMoved(
            over: surfaceShape(at: windowPoint),
            isMenuOpen: isMenuOpen(),
            allowsMenuModalIBeam: allowsMenuModalIBeam(),
            overridesHandCards: overridesHandCards
        ))
    }

    /// What the AppKit view under the pointer answers: a surface that decides
    /// for itself, text that can be selected or typed into, or nothing.
    private static func surfaceShape(at windowPoint: CGPoint) -> PointerShape {
        if SubtitleTableActiveTextDragState.isDraggingSelection {
            return .iBeam
        }
        if let activeDragShape = WorkbenchStaticTextSelectionCoordinator.shared.activeDraggingPointerShape {
            return activeDragShape
        }
        if PlaybackSubtitleFocusReelDocumentView.isActivelyDraggingSelection {
            return .iBeam
        }
        guard let window else {
            return .arrow
        }
        if let mainWindow = window as? CueSeekerMainWindow,
           !allowsMenuModalIBeam(),
           mainWindow.isOccludedWorkbenchPoint(windowPoint) {
            return .arrow
        }
        if let pressState = PointerHoverSession.pressState(in: window) {
            if pressState.blocksAllHover {
                return .arrow
            }
            guard let target = PointerHoverSession.pressedPointerShapeTarget(in: window) else {
                return .arrow
            }
            return pointerShape(for: target, atWindowPoint: windowPoint)
        }
        return resolvedViewPointerShape(in: window, atWindowPoint: windowPoint)
    }

    static func pointerShapeTarget(
        in window: NSWindow,
        atWindowPoint windowPoint: CGPoint
    ) -> NSView? {
        guard let contentView = window.contentView else {
            return nil
        }
        let contentFrame = contentView.convert(contentView.bounds, to: nil).standardized
        guard contentFrame.contains(windowPoint) else {
            return nil
        }
        let hitPoint = contentView.superview?.convert(windowPoint, from: nil) ?? windowPoint
        var current = contentView.hitTest(hitPoint)
        while let view = current {
            if view is PointerShapeProviding
                || (view as? NSTextView)?.isSelectable == true
                || (view as? NSTextField).map({ $0.isEditable || $0.isSelectable }) == true
            {
                return view
            }
            current = view.superview
        }
        return nil
    }

    static func isEditableTextTarget(_ view: NSView?) -> Bool {
        view is NSTextView || view is NSTextField
    }

    static func pointerShape(
        for view: NSView,
        atWindowPoint windowPoint: CGPoint
    ) -> PointerShape {
        if let surface = view as? PointerShapeProviding {
            return surface.pointerShape(atWindowPoint: windowPoint)
        }
        if let textView = view as? NSTextView {
            return textView.isSelectable ? .iBeam : .arrow
        }
        if let textField = view as? NSTextField {
            return (textField.isEditable || textField.isSelectable) ? .iBeam : .arrow
        }
        return .arrow
    }

    static func resolvedViewPointerShape(
        in window: NSWindow,
        atWindowPoint windowPoint: CGPoint
    ) -> PointerShape {
        guard let target = pointerShapeTarget(in: window, atWindowPoint: windowPoint) else {
            return .arrow
        }
        return pointerShape(for: target, atWindowPoint: windowPoint)
    }

    private static var rectShape: PointerShape = .arrow
    /// Whether the pointer was last seen over another window.
    private static var isPointerOutsideOwnWindow = false

    private static func set(_ shape: PointerShape?) {
        guard let shape else {
            return
        }
        if !isPointerOutsideOwnWindow {
            shape.cursor.set()
        }
        setRectShape(shape)
    }

    private static func setRectShape(_ shape: PointerShape) {
        guard shape != rectShape else {
            return
        }
        rectShape = shape
        window?.resetCursorRects()
    }
}

/// A hosting view that leaves the pointer shape to `AppPointerShape`.
///
/// SwiftUI answers AppKit's cursor query from here with a shape decided from
/// geometry. This view answers with the shape the App already decided: as a
/// cursor rect over its whole area, which is what AppKit applies at the
/// display cycle — measured to run in the same pass that would otherwise fall
/// back to the arrow and flicker on every wheel notch — and again from the
/// cursor update AppKit sends for that rect.
class CueSeekerHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func resetCursorRects() {
        if AppPointerShape.manages(window) {
            addCursorRect(visibleRect, cursor: AppPointerShape.rectCursor)
        } else {
            super.resetCursorRects()
        }
    }

    override func cursorUpdate(with event: NSEvent) {
        if AppPointerShape.manages(window) {
            AppPointerShape.restate()
        } else {
            super.cursorUpdate(with: event)
        }
    }
}
