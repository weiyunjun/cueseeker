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

/// The single-point pointer shape state machine, kept free of AppKit so unit
/// tests can verify real movement, menu modality, hover suppression, Settings
/// native I-beam preservation, and active text drag behavior directly.
struct PointerShapeModel: Equatable {
    private(set) var shape: PointerShape = .arrow

    mutating func evaluate(
        surfaceShape: PointerShape,
        isMenuOpen: Bool,
        allowsMenuModalIBeam: Bool = false,
        isHoverSuppressed: Bool = false,
        preservesNativeIBeamDuringSuppression: Bool = false,
        hasActiveTextDrag: Bool = false
    ) -> PointerShape {
        if hasActiveTextDrag {
            return apply(.iBeam)
        }
        if isMenuOpen {
            guard allowsMenuModalIBeam else {
                return apply(.arrow)
            }
            if isHoverSuppressed && !preservesNativeIBeamDuringSuppression {
                return apply(.arrow)
            }
            return apply(surfaceShape == .iBeam ? .iBeam : .arrow)
        }
        if isHoverSuppressed {
            if preservesNativeIBeamDuringSuppression {
                return apply(surfaceShape == .iBeam ? .iBeam : .arrow)
            }
            return apply(.arrow)
        }
        return apply(surfaceShape)
    }

    mutating func reset() -> PointerShape {
        apply(.arrow)
    }

    private mutating func apply(_ next: PointerShape) -> PointerShape {
        shape = next
        return next
    }
}

/// The one owner of pointer shapes across all CueSeeker windows (Main Window
/// and independent Settings Window).
///
/// Every `CueSeekerWindow` holds an isomorphic per-window controller managed
/// here: cursor shape is derived purely from single-point window hit testing
/// and live hover state (never from a separate card-ID set or non-managed
/// cursor-rect lock bypass), carried in cursor rects over managed surfaces,
/// and restored on each run-loop pass whenever AppKit resets cursor state
/// while CueSeeker is active and the pointer lies over an exposed window area.
@MainActor
enum AppPointerShape {
    @MainActor
    final class WindowController {
        weak var window: NSWindow?
        var model = PointerShapeModel()
        var preservesNativeIBeamDuringHoverSuppression: Bool
        var isMenuOpen: () -> Bool
        var allowsMenuModalIBeam: () -> Bool
        private(set) var rectShape: PointerShape = .arrow
        private(set) var isPointerOutsideOwnWindow = false

        init(
            window: NSWindow,
            preservesNativeIBeamDuringHoverSuppression: Bool,
            isMenuOpen: @escaping @MainActor () -> Bool,
            allowsMenuModalIBeam: @escaping @MainActor () -> Bool
        ) {
            self.window = window
            self.preservesNativeIBeamDuringHoverSuppression = preservesNativeIBeamDuringHoverSuppression
            self.isMenuOpen = isMenuOpen
            self.allowsMenuModalIBeam = allowsMenuModalIBeam
        }

        var rectCursor: NSCursor {
            model.shape.cursor
        }

        func isExposedOwner(serverTopWindowNumber: Int) -> Bool {
            guard let window, window.isVisible else {
                return false
            }
            return serverTopWindowNumber == window.windowNumber
        }

        func pointerMoved(at windowPoint: CGPoint) {
            guard let window else {
                return
            }
            let serverTopWindowNumber = NSWindow.windowNumber(
                at: NSEvent.mouseLocation,
                belowWindowWithWindowNumber: 0
            )
            guard isExposedOwner(serverTopWindowNumber: serverTopWindowNumber) else {
                return
            }
            decide(in: window, at: windowPoint)
        }

        func reevaluate(isExposedOwner: Bool? = nil) {
            guard let window else {
                return
            }
            let isSuppressed = PointerHoverScrollState.shared.isHoverSuppressed
            let isCursorHidden = AppCursorVisibility.isCursorHidden
            let hasDrag = AppPointerShape.hasActiveTextDrag(in: window)
            if !hasDrag {
                if isCursorHidden || PointerHoverScrollState.shared.isScrolling {
                    return
                }
                if isSuppressed && !preservesNativeIBeamDuringHoverSuppression {
                    set(model.reset())
                    return
                }
            }
            let exposed = isExposedOwner ?? self.isExposedOwner(
                serverTopWindowNumber: NSWindow.windowNumber(
                    at: NSEvent.mouseLocation,
                    belowWindowWithWindowNumber: 0
                )
            )
            guard exposed else {
                return
            }
            decide(in: window, at: window.mouseLocationOutsideOfEventStream)
        }

        func noteKeyboardOrControllerSuppressedHover() {
            guard let window else {
                return
            }
            guard !AppPointerShape.hasActiveTextDrag(in: window) else {
                return
            }
            if preservesNativeIBeamDuringHoverSuppression {
                reevaluate()
            } else if model.shape == .grab || model.shape == .iBeam {
                set(model.reset())
            }
        }

        func reset() {
            set(model.reset())
        }

        func releaseToOtherWindow() {
            isPointerOutsideOwnWindow = true
            let hadCustomShape = model.shape != .arrow
            setRectShape(model.reset())
            if hadCustomShape && NSApp?.isActive == true {
                NSCursor.arrow.set()
            }
        }

        func reclaimAfterExternalOwnershipIfNeeded() {
            guard isPointerOutsideOwnWindow else {
                return
            }
            isPointerOutsideOwnWindow = false
            if let window, !PointerHoverScrollState.shared.isHoverBlocked {
                PointerHoverSession.evaluateWindow(window)
            }
            reevaluate(isExposedOwner: true)
        }

        func restoreIfAppKitTookOver() {
            let cursor = model.shape.cursor
            let current = NSCursor.current
            guard current !== cursor,
                  [NSCursor.arrow, NSCursor.iBeam, NSCursor.pointingHand].contains(where: { $0 === current })
            else {
                return
            }
            cursor.set()
        }

        private func decide(in window: NSWindow, at windowPoint: CGPoint) {
            let hasDrag = AppPointerShape.hasActiveTextDrag(in: window)
            let surface = AppPointerShape.surfaceShape(
                in: window,
                at: windowPoint,
                isMenuOpen: isMenuOpen(),
                allowsMenuModalIBeam: allowsMenuModalIBeam(),
                hasActiveTextDrag: hasDrag
            )
            let next = model.evaluate(
                surfaceShape: surface,
                isMenuOpen: isMenuOpen(),
                allowsMenuModalIBeam: allowsMenuModalIBeam(),
                isHoverSuppressed: PointerHoverScrollState.shared.isHoverSuppressed,
                preservesNativeIBeamDuringSuppression: preservesNativeIBeamDuringHoverSuppression,
                hasActiveTextDrag: hasDrag
            )
            set(next)
        }

        private func set(_ shape: PointerShape) {
            if !isPointerOutsideOwnWindow && NSApp?.isActive == true {
                shape.cursor.set()
            }
            setRectShape(shape)
        }

        private func setRectShape(_ shape: PointerShape) {
            guard shape != rectShape else {
                return
            }
            rectShape = shape
            window?.resetCursorRects()
        }
    }

    private static var controllers: [ObjectIdentifier: WindowController] = [:]
    private static var runLoopObserver: CFRunLoopObserver?

    static func attach(
        to window: NSWindow,
        preservesNativeIBeamDuringHoverSuppression: Bool? = nil,
        isMenuOpen: (@MainActor () -> Bool)? = nil,
        allowsMenuModalIBeam: (@MainActor () -> Bool)? = nil
    ) {
        let key = ObjectIdentifier(window)
        let defaultPreserves = !(window is CueSeekerMainWindow)
        let resolvedPreserves = preservesNativeIBeamDuringHoverSuppression
            ?? controllers[key]?.preservesNativeIBeamDuringHoverSuppression
            ?? defaultPreserves
        let resolvedIsMenuOpen = isMenuOpen ?? { [weak window] in
            (window as? CueSeekerWindow)?.interfaceLayers?.hasUncoveredOpenMenu == true
        }
        let resolvedAllowsModalIBeam = allowsMenuModalIBeam ?? { [weak window] in
            let gate = (window as? CueSeekerWindow)?.interfaceLayers?.menuGate
            return gate?.isOpen(.coverSummaryDescriptionPopover) == true
                || gate?.isOnlyUncoveredMenuColorPicker == true
        }
        if let existing = controllers[key] {
            existing.preservesNativeIBeamDuringHoverSuppression = resolvedPreserves
            existing.isMenuOpen = resolvedIsMenuOpen
            existing.allowsMenuModalIBeam = resolvedAllowsModalIBeam
        } else {
            controllers[key] = WindowController(
                window: window,
                preservesNativeIBeamDuringHoverSuppression: resolvedPreserves,
                isMenuOpen: resolvedIsMenuOpen,
                allowsMenuModalIBeam: resolvedAllowsModalIBeam
            )
        }
        installRestore()
    }

    static func manages(_ candidate: NSWindow?) -> Bool {
        guard let candidate else {
            return false
        }
        if controllers[ObjectIdentifier(candidate)] != nil {
            return true
        }
        if candidate is CueSeekerWindow {
            attach(to: candidate)
            return true
        }
        return false
    }

    private static func controller(for window: NSWindow?) -> WindowController? {
        guard let window else {
            return nil
        }
        let key = ObjectIdentifier(window)
        if let existing = controllers[key], existing.window != nil {
            return existing
        }
        if window is CueSeekerWindow {
            attach(to: window)
            return controllers[key]
        }
        return nil
    }

    private static func pruneControllers() {
        controllers = controllers.filter { $0.value.window != nil }
    }

    static func rectCursor(for window: NSWindow?) -> NSCursor {
        controller(for: window)?.rectCursor ?? .arrow
    }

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

    private static func followPointerOwnership() {
        PointerHoverSession.syncActiveHoverWindowRectsIfNeeded()
        pruneControllers()
        let screenLocation = NSEvent.mouseLocation
        let serverTopWindowNumber = NSWindow.windowNumber(
            at: screenLocation,
            belowWindowWithWindowNumber: 0
        )
        let isAppActive = NSApp?.isActive == true
        for controller in controllers.values {
            guard let window = controller.window else {
                continue
            }
            let isExposedOwner = controller.isExposedOwner(serverTopWindowNumber: serverTopWindowNumber)
            let ownsCursor = isAppActive && isExposedOwner
            if !isExposedOwner {
                if !PointerHoverSession.hasActivePress(in: window)
                    && !PointerHoverScrollState.shared.isScrolling
                {
                    PointerHoverSession.evaluateWindowIfNeededForExit(window)
                }
                controller.releaseToOtherWindow()
                if let cueWindow = window as? CueSeekerWindow {
                    TooltipCenter.shared.dismissIfSurfaceMatches(cueWindow.tooltipSurface)
                }
            } else if !ownsCursor {
                controller.releaseToOtherWindow()
            } else {
                controller.reclaimAfterExternalOwnershipIfNeeded()
                controller.restoreIfAppKitTookOver()
            }
        }
    }

    static func hasActiveTextDrag(in window: NSWindow) -> Bool {
        if window is CueSeekerMainWindow {
            if SubtitleTableActiveTextDragState.isDraggingSelection
                || PlaybackSubtitleFocusReelDocumentView.isActivelyDraggingSelection
            {
                return true
            }
        }
        return WorkbenchStaticTextSelectionCoordinator.shared.activeDragWindow === window
    }

    /// From the window, once it has dispatched a real pointer movement.
    static func pointerMoved(in window: NSWindow, at windowPoint: CGPoint) {
        controller(for: window)?.pointerMoved(at: windowPoint)
    }

    static func noteKeyboardOrControllerSuppressedHover() {
        pruneControllers()
        for controller in controllers.values {
            controller.noteKeyboardOrControllerSuppressedHover()
        }
    }

    /// Resets the pointer shape to `.arrow` (e.g. while a menu owns input).
    static func reset(in window: NSWindow? = nil) {
        if let window {
            controller(for: window)?.reset()
            return
        }
        pruneControllers()
        for controller in controllers.values {
            controller.reset()
        }
    }

    /// Re-evaluates the pointer shape at the current pointer location when
    /// the cursor is visible and pointer hover is not suppressed (or in Settings
    /// where native I-beam persists over text during suppression).
    static func reevaluate(in window: NSWindow? = nil) {
        if let window {
            controller(for: window)?.reevaluate()
            return
        }
        pruneControllers()
        for controller in controllers.values {
            controller.reevaluate()
        }
    }

    /// Clears stale text selection from an outgoing interface and re-evaluates
    /// pointer shapes immediately and after layout settles.
    static func reevaluateAfterInterfaceChange(in window: NSWindow? = nil) {
        WorkbenchStaticTextSelectionCoordinator.shared.clearSelection()
        reevaluate(in: window)
        Task { @MainActor in
            reevaluate(in: window)
        }
    }

    /// AppKit asked what the cursor should be, for the rect a surface carries.
    /// The answer is the shape already decided; nothing is decided again.
    static func restate(in window: NSWindow? = nil) {
        rectCursor(for: window).set()
    }

    /// Single-point surface shape derivation for `window` at `windowPoint`.
    private static func surfaceShape(
        in window: NSWindow,
        at windowPoint: CGPoint,
        isMenuOpen: Bool,
        allowsMenuModalIBeam: Bool,
        hasActiveTextDrag: Bool
    ) -> PointerShape {
        if hasActiveTextDrag {
            return .iBeam
        }
        if let cueWindow = window as? CueSeekerWindow,
           !allowsMenuModalIBeam,
           cueWindow.isOccludedWorkbenchPoint(windowPoint)
        {
            return .arrow
        }
        if let pressState = PointerHoverSession.pressState(in: window) {
            if pressState.blocksAllHover || pressState.isMenuDrag {
                return .arrow
            }
            if pressState.hasEditableTextPress {
                return .iBeam
            }
            if !pressState.suppressesCardHandShape,
               PointerHoverSession.hasActivePressedHandHover(in: window)
                || CardHighlightModel.hasActiveHandCard(in: window)
            {
                return .grab
            }
            guard let target = PointerHoverSession.pressedPointerShapeTarget(in: window) else {
                return .arrow
            }
            return pointerShape(for: target, atWindowPoint: windowPoint)
        }
        if isMenuOpen {
            guard allowsMenuModalIBeam,
                  let target = pointerShapeTarget(
                      in: window,
                      atWindowPoint: windowPoint,
                      modalMenuOnly: true
                  )
            else {
                return .arrow
            }
            return pointerShape(for: target, atWindowPoint: windowPoint)
        }
        if PointerHoverSession.hasActiveHandSession(in: window)
            || CardHighlightModel.hasActiveHandCard(in: window)
        {
            return .grab
        }
        return resolvedViewPointerShape(in: window, atWindowPoint: windowPoint)
    }

    private static func resolvedSingleLineField(for view: NSView) -> WorkbenchNativeSingleLineTextField? {
        if let field = view as? WorkbenchNativeSingleLineTextField {
            return field
        }
        if let overlay = view as? WorkbenchSingleLineContainerOverlayView {
            return overlay.textField as? WorkbenchNativeSingleLineTextField
        }
        if let textView = view as? NSTextView, textView.isFieldEditor {
            return sequence(first: textView as NSView, next: \.superview)
                .compactMap { $0 as? WorkbenchNativeSingleLineTextField }
                .first
        }
        return nil
    }

    private static func isModalMenuTarget(_ view: NSView) -> Bool {
        if let selectable = view as? WorkbenchSelectableTextNSView {
            return selectable.allowsMenuModalInteraction
        }
        if let field = resolvedSingleLineField(for: view) {
            return field.allowsMenuModalInteraction
        }
        return sequence(first: view, next: \.superview).contains { $0 is MenuHostingView }
    }

    private static func isTargetLayerFrozen(_ view: NSView, in window: NSWindow) -> Bool {
        guard let layers = (window as? CueSeekerWindow)?.interfaceLayers,
              let field = resolvedSingleLineField(for: view)
        else {
            return false
        }
        return !field.allowsMenuModalInteraction && layers.isFrozen(field.interfaceLayer)
    }

    static func pointerShapeTarget(
        in window: NSWindow,
        atWindowPoint windowPoint: CGPoint,
        modalMenuOnly: Bool = false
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
            if modalMenuOnly && !isModalMenuTarget(view) {
                current = view.superview
                continue
            }
            if !modalMenuOnly && isTargetLayerFrozen(view, in: window) {
                current = view.superview
                continue
            }
            if view is PointerShapeProviding
                || (view as? NSTextView)?.isSelectable == true
                || (view as? NSTextField).map({ $0.isEnabled && ($0.isEditable || $0.isSelectable) }) == true
            {
                return view
            }
            current = view.superview
        }
        return nil
    }

    static func isEditableTextTarget(_ view: NSView?) -> Bool {
        view is NSTextView || view is NSTextField || view is WorkbenchSingleLineContainerOverlayView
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
            return (textField.isEnabled && (textField.isEditable || textField.isSelectable))
                ? .iBeam
                : .arrow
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
}

/// A hosting view that leaves the pointer shape to `AppPointerShape` and, when
/// installed as a `CueSeekerWindow` content view, owns the window's single
/// `.activeAlways` tracking area for exposed non-key hover and tooltip routing.
class CueSeekerHostingView<Content: View>: NSHostingView<Content> {
    private var windowTrackingArea: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateTrackingAreas()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let windowTrackingArea {
            removeTrackingArea(windowTrackingArea)
            self.windowTrackingArea = nil
        }
        guard let window, window.contentView === self else {
            return
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        windowTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        if window?.contentView === self, let cueWindow = window as? CueSeekerWindow {
            cueWindow.handleRootTrackingMouseEntered(event)
        } else {
            super.mouseEntered(with: event)
        }
    }

    override func mouseMoved(with event: NSEvent) {
        if window?.contentView === self, let cueWindow = window as? CueSeekerWindow {
            cueWindow.handleRootTrackingMouseMoved(event)
        } else {
            super.mouseMoved(with: event)
        }
    }

    override func mouseExited(with event: NSEvent) {
        if window?.contentView === self, let cueWindow = window as? CueSeekerWindow {
            cueWindow.handleRootTrackingMouseExited(event)
        } else {
            super.mouseExited(with: event)
        }
    }

    override func resetCursorRects() {
        if AppPointerShape.manages(window) {
            addCursorRect(visibleRect, cursor: AppPointerShape.rectCursor(for: window))
        } else {
            super.resetCursorRects()
        }
    }

    override func cursorUpdate(with event: NSEvent) {
        if AppPointerShape.manages(window) {
            AppPointerShape.restate(in: window)
        } else {
            super.cursorUpdate(with: event)
        }
    }
}
