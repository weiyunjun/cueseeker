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
            return apply(surfaceShape)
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
/// Every `CueSeekerWindow` owns an isomorphic `WindowController` instance:
/// cursor shape is derived purely from single-point window hit testing and live
/// hover state (never from a separate card-ID set or non-managed cursor-rect
/// lock bypass), carried in cursor rects over managed surfaces, and restored on
/// each run-loop pass whenever AppKit resets cursor state while CueSeeker is
/// active and the pointer lies over an exposed window area.
@MainActor
enum AppPointerShape {
    @MainActor
    final class WindowController {
        weak var window: CueSeekerWindow?
        var model = PointerShapeModel()
        private(set) var rectShape: PointerShape = .arrow
        private(set) var isPointerOutsideOwnWindow = false

        init(window: CueSeekerWindow) {
            self.window = window
            AppPointerShape.installRestoreIfNeeded()
        }

        var rectCursor: NSCursor { model.shape.cursor }

        func isExposedOwner(serverTopWindowNumber: Int) -> Bool {
            window.map { $0.isVisible && serverTopWindowNumber == $0.windowNumber } ?? false
        }

        func reevaluate(at explicitPoint: CGPoint? = nil, isExposedOwner: Bool? = nil) {
            guard let window, !window.isWindowChromeDragging else { return }
            let hasDrag = AppPointerShape.hasActiveTextDrag(in: window)
            let isSuppressed = PointerHoverScrollState.shared.isSuppressed(in: window)
            if !hasDrag {
                if AppCursorVisibility.isCursorHidden || PointerHoverScrollState.shared.isScrolling {
                    return
                }
                if isSuppressed && !window.preservesNativeIBeamDuringHoverSuppression {
                    set(model.reset())
                    return
                }
            }
            let exposed = isExposedOwner ?? self.isExposedOwner(
                serverTopWindowNumber: PointerHoverSession.topmostWindowNumber()
            )
            guard exposed else { return }
            let menuOpen = window.interfaceLayers?.hasUncoveredOpenMenu == true
            let gate = window.interfaceLayers?.menuGate
            let allowsModalIBeam = gate?.isOpen(.coverSummaryDescriptionPopover) == true
                || gate?.isOnlyUncoveredMenuColorPicker == true
            let point = explicitPoint ?? window.mouseLocationOutsideOfEventStream
            let surface = AppPointerShape.surfaceShape(
                in: window,
                at: point,
                isMenuOpen: menuOpen,
                allowsMenuModalIBeam: allowsModalIBeam,
                hasActiveTextDrag: hasDrag
            )
            set(model.evaluate(
                surfaceShape: surface,
                isMenuOpen: menuOpen,
                allowsMenuModalIBeam: allowsModalIBeam,
                isHoverSuppressed: isSuppressed,
                preservesNativeIBeamDuringSuppression: window.preservesNativeIBeamDuringHoverSuppression,
                hasActiveTextDrag: hasDrag
            ))
        }

        func noteKeyboardOrControllerSuppressedHover() {
            guard let window, !AppPointerShape.hasActiveTextDrag(in: window) else { return }
            if window.preservesNativeIBeamDuringHoverSuppression && !PointerHoverScrollState.shared.isScrolling {
                reevaluate()
            } else if model.shape == .grab || (!window.preservesNativeIBeamDuringHoverSuppression && model.shape == .iBeam) {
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
            guard isPointerOutsideOwnWindow else { return }
            isPointerOutsideOwnWindow = false
            if let window, !PointerHoverScrollState.shared.isHoverBlocked {
                PointerHoverSession.evaluateWindow(window)
                SubtitleTableView.Coordinator.evaluatePointerMoved(
                    in: window,
                    atWindowPoint: window.mouseLocationOutsideOfEventStream
                )
            }
            reevaluate(isExposedOwner: true)
        }

        func restoreIfAppKitTookOver() {
            let cursor = model.shape.cursor
            let current = NSCursor.current
            guard current !== cursor,
                  current === NSCursor.arrow || current === NSCursor.iBeam || current === NSCursor.pointingHand
            else { return }
            cursor.set()
        }

        private func set(_ shape: PointerShape) {
            if !isPointerOutsideOwnWindow && NSApp?.isActive == true {
                shape.cursor.set()
            }
            setRectShape(shape)
        }

        private func setRectShape(_ shape: PointerShape) {
            guard shape != rectShape else { return }
            rectShape = shape
            window?.resetCursorRects()
        }
    }

    private static var runLoopObserver: CFRunLoopObserver?

    private static func forControllers(in window: NSWindow? = nil, _ body: (WindowController) -> Void) {
        if let window {
            (window as? CueSeekerWindow).map { body($0.pointerController) }
            return
        }
        for case let cueWindow as CueSeekerWindow in NSApp?.windows ?? [] {
            body(cueWindow.pointerController)
        }
    }

    static func rectCursor(for window: NSWindow?) -> NSCursor {
        (window as? CueSeekerWindow)?.pointerController.rectCursor ?? .arrow
    }

    static func installRestoreIfNeeded() {
        guard runLoopObserver == nil else { return }
        let observer = CFRunLoopObserverCreateWithHandler(
            kCFAllocatorDefault,
            CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.exit.rawValue,
            true,
            CFIndex.max
        ) { _, _ in
            MainActor.assumeIsolated { followPointerOwnership() }
        }
        runLoopObserver = observer
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    private static func followPointerOwnership() {
        defer { PointerHoverSession.invalidateTopmostWindowCache() }
        PointerHoverSession.syncActiveHoverWindowRectsIfNeeded()
        let isAppActive = NSApp?.isActive == true
        for case let window as CueSeekerWindow in NSApp?.windows ?? [] where !window.isWindowChromeDragging && !window.isSizeTransitionFrozen() {
            let controller = window.pointerController
            let isExposedOwner = controller.isExposedOwner(
                serverTopWindowNumber: PointerHoverSession.topmostWindowNumber()
            )
            if !isExposedOwner {
                if !PointerHoverSession.hasActivePress(in: window) && !PointerHoverScrollState.shared.isScrolling {
                    PointerHoverSession.evaluateWindowIfNeededForExit(window)
                    SubtitleTableView.Coordinator.clearHoverIfNeededForExit(in: window)
                }
                controller.releaseToOtherWindow()
                TooltipCenter.shared.dismiss(for: window.tooltipSurface)
            } else if !isAppActive {
                controller.releaseToOtherWindow()
            } else {
                controller.reclaimAfterExternalOwnershipIfNeeded()
                controller.restoreIfAppKitTookOver()
            }
        }
    }

    static func hasActiveTextDrag(in window: NSWindow) -> Bool {
        if window is CueSeekerMainWindow,
           PlaybackSubtitleFocusReelDocumentView.isActivelyDraggingSelection
        {
            return true
        }
        return WorkbenchStaticTextSelectionCoordinator.shared.activeDragWindow === window
    }

    /// From the window, once it has dispatched a real pointer movement.
    static func pointerMoved(in window: NSWindow, at windowPoint: CGPoint) {
        (window as? CueSeekerWindow)?.pointerController.reevaluate(at: windowPoint)
    }

    static func noteKeyboardOrControllerSuppressedHover() {
        forControllers { $0.noteKeyboardOrControllerSuppressedHover() }
    }

    /// Resets the pointer shape to `.arrow` (e.g. while a menu owns input).
    static func reset(in window: NSWindow? = nil) {
        forControllers(in: window) { $0.reset() }
    }

    /// Re-evaluates the pointer shape at the current pointer location when
    /// the cursor is visible and pointer hover is not suppressed (or in Settings
    /// where native I-beam persists over text during suppression).
    static func reevaluate(in window: NSWindow? = nil) {
        forControllers(in: window) { $0.reevaluate() }
    }

    /// Re-evaluates pointer shapes immediately and after layout settles.
    static func reevaluateAfterInterfaceChange(in window: NSWindow? = nil) {
        reevaluate(in: window)
        Task { @MainActor in reevaluate(in: window) }
    }

    /// AppKit asked what the cursor should be, for the rect a surface carries.
    /// The answer is the shape already decided; nothing is decided again.
    static func restate(in window: NSWindow? = nil) {
        rectCursor(for: window).set()
    }

    /// Single-point surface shape derivation for `window` at `windowPoint`.
    private static func surfaceShape(
        in window: CueSeekerWindow,
        at windowPoint: CGPoint,
        isMenuOpen: Bool,
        allowsMenuModalIBeam: Bool,
        hasActiveTextDrag: Bool
    ) -> PointerShape {
        if hasActiveTextDrag {
            return activeTextDragPointerShape(
                in: window,
                atWindowPoint: windowPoint,
                allowsMenuModalIBeam: allowsMenuModalIBeam
            )
        }
        if !allowsMenuModalIBeam, window.isOccludedWorkbenchPoint(windowPoint) { return .arrow }
        if let pressState = PointerHoverSession.pressState(in: window) {
            if pressState.keepsMenuArrowPointer { return .arrow }
            if pressState.hasEditableTextPress {
                guard let pressedOwner = editableTextInputOwner(
                    for: PointerHoverSession.pressedPointerShapeTarget(in: window)
                ),
                let liveTarget = pointerShapeTarget(
                    in: window,
                    atWindowPoint: windowPoint,
                    modalMenuOnly: allowsMenuModalIBeam
                ),
                editableTextInputOwner(for: liveTarget) == pressedOwner,
                pointerShape(for: liveTarget, atWindowPoint: windowPoint) == .iBeam
                else {
                    return .arrow
                }
                return .iBeam
            }
            if !pressState.suppressesCardHandShape,
               PointerHoverSession.hasActiveHandSession(in: window, duringPress: true)
                || CardHighlightModel.hasActiveHandCard(in: window)
            {
                return .grab
            }
            return PointerHoverSession.pressedPointerShapeTarget(in: window).map {
                pointerShape(for: $0, atWindowPoint: windowPoint)
            } ?? .arrow
        }
        if isMenuOpen {
            guard allowsMenuModalIBeam,
                  let target = pointerShapeTarget(in: window, atWindowPoint: windowPoint, modalMenuOnly: true)
            else { return .arrow }
            return pointerShape(for: target, atWindowPoint: windowPoint)
        }
        if PointerHoverSession.hasActiveHandSession(in: window) || CardHighlightModel.hasActiveHandCard(in: window) {
            return .grab
        }
        return pointerShapeTarget(in: window, atWindowPoint: windowPoint).map {
            pointerShape(for: $0, atWindowPoint: windowPoint)
        } ?? .arrow
    }

    private static func activeTextDragPointerShape(
        in window: CueSeekerWindow,
        atWindowPoint windowPoint: CGPoint,
        allowsMenuModalIBeam: Bool
    ) -> PointerShape {
        if window is CueSeekerMainWindow,
           let reelView = PlaybackSubtitleFocusReelDocumentView.activeTextDragView,
           reelView.window === window,
           reelView.isSelectingText
        {
            guard !window.isOccludedWorkbenchPoint(windowPoint),
                  pointerShapeTarget(in: window, atWindowPoint: windowPoint) === reelView
            else {
                return .arrow
            }
            return reelView.pointerShape(atWindowPoint: windowPoint)
        }
        guard let activeScope = WorkbenchStaticTextSelectionCoordinator.shared.activeDragScope(in: window) else {
            return .arrow
        }
        let isModalPopoverScope: Bool = {
            if case .menuModalPopover = activeScope { return true }
            return false
        }()
        if !isModalPopoverScope, window.isOccludedWorkbenchPoint(windowPoint) {
            return .arrow
        }
        let modalMenuOnly = isModalPopoverScope || allowsMenuModalIBeam
        if let target = pointerShapeTarget(in: window, atWindowPoint: windowPoint, modalMenuOnly: modalMenuOnly) {
            if let selectable = target as? WorkbenchSelectableTextNSView {
                guard selectable.flowScope == activeScope else { return .arrow }
                let shape = selectable.pointerShape(atWindowPoint: windowPoint)
                if shape != .arrow { return shape }
                if selectable.onTap == nil,
                   WorkbenchCardInteractionProbeView.containsClickableRowCardBody(
                       in: window,
                       scope: activeScope,
                       atWindowPoint: windowPoint
                   )
                {
                    return .grab
                }
                return .arrow
            }
            if let docView = target as? SubtitleVirtualTableDocumentView {
                guard docView.coordinator?.flowScope == activeScope else { return .arrow }
                return docView.pointerShape(atWindowPoint: windowPoint)
            }
            if let headerView = target as? SubtitleVirtualTableHeaderView {
                guard headerView.coordinator?.flowScope == activeScope else { return .arrow }
                return headerView.pointerShape(atWindowPoint: windowPoint)
            }
            return .arrow
        }
        if !isModalPopoverScope,
           WorkbenchCardInteractionProbeView.containsClickableRowCardBody(
               in: window,
               scope: activeScope,
               atWindowPoint: windowPoint
           )
        {
            return .grab
        }
        return .arrow
    }

    private static func editableTextInputOwner(for view: NSView?) -> ObjectIdentifier? {
        guard let view else { return nil }
        if let overlay = view as? WorkbenchSingleLineContainerOverlayView {
            return overlay.textField.map(ObjectIdentifier.init) ?? ObjectIdentifier(overlay)
        }
        if let field = view as? any WorkbenchManagedSingleLineTextField {
            return ObjectIdentifier(field)
        }
        if let textView = view as? NSTextView, textView.isFieldEditor {
            if let field = sequence(first: textView as NSView, next: \.superview)
                .compactMap({ $0 as? NSTextField }).first
            {
                return ObjectIdentifier(field)
            }
            return ObjectIdentifier(textView)
        }
        if view is NSTextView || view is NSTextField {
            return ObjectIdentifier(view)
        }
        return nil
    }

    private static func resolvedSingleLineField(for view: NSView) -> WorkbenchNativeSingleLineTextField? {
        if let field = view as? WorkbenchNativeSingleLineTextField { return field }
        if let overlay = view as? WorkbenchSingleLineContainerOverlayView {
            return overlay.textField as? WorkbenchNativeSingleLineTextField
        }
        if let textView = view as? NSTextView, textView.isFieldEditor {
            return sequence(first: textView as NSView, next: \.superview)
                .compactMap { $0 as? WorkbenchNativeSingleLineTextField }.first
        }
        return nil
    }

    private static func isSelectableTextControl(_ view: NSView) -> Bool {
        (view as? NSTextView)?.isSelectable == true
            || (view as? NSTextField).map { $0.isEnabled && ($0.isEditable || $0.isSelectable) } == true
    }

    static func pointerShapeTarget(
        in window: NSWindow,
        atWindowPoint windowPoint: CGPoint,
        modalMenuOnly: Bool = false
    ) -> NSView? {
        guard let contentView = window.contentView else { return nil }
        let contentFrame = contentView.convert(contentView.bounds, to: nil).standardized
        guard contentFrame.contains(windowPoint) else { return nil }
        let hitPoint = contentView.superview?.convert(windowPoint, from: nil) ?? windowPoint
        var current = contentView.hitTest(hitPoint)
        while let view = current {
            let field = resolvedSingleLineField(for: view)
            let skip = modalMenuOnly
                ? !((view as? WorkbenchSelectableTextNSView)?.allowsMenuModalInteraction
                    ?? field?.allowsMenuModalInteraction
                    ?? false)
                : (field.map {
                    !$0.allowsMenuModalInteraction
                        && (window as? CueSeekerWindow)?.interfaceLayers?.isFrozen($0.interfaceLayer) == true
                } ?? false)
            if !skip && (view is PointerShapeProviding || isSelectableTextControl(view)) {
                return view
            }
            current = view.superview
        }
        return nil
    }

    static func isEditableTextTarget(_ view: NSView?) -> Bool {
        view is NSTextView || view is NSTextField || view is WorkbenchSingleLineContainerOverlayView
    }

    static func pointerShape(for view: NSView, atWindowPoint windowPoint: CGPoint) -> PointerShape {
        if let surface = view as? PointerShapeProviding {
            return surface.pointerShape(atWindowPoint: windowPoint)
        }
        return isSelectableTextControl(view) ? .iBeam : .arrow
    }
}

/// A hosting view that leaves the pointer shape to `AppPointerShape` and, when
/// installed as a `CueSeekerWindow` content view, owns the window's single
/// `.activeAlways` tracking area for exposed non-key hover and tooltip routing.
class CueSeekerHostingView<Content: View>: NSHostingView<Content> {
    private var windowTrackingArea: NSTrackingArea?
    private var isForwardingScrollWheel = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func layout() {
        if window?.contentView === self, let cueWindow = window as? CueSeekerWindow {
            let label = cueWindow.tooltipSurface == .settings ? "settings" : "main"
            DebugInteractionLatencyProbe.measureHostingLayout(window: label) {
                super.layout()
            }
        } else {
            super.layout()
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        _ = (window as? CueSeekerWindow)?.pointerController
        updateTrackingAreas()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let windowTrackingArea {
            removeTrackingArea(windowTrackingArea)
            self.windowTrackingArea = nil
        }
        guard let window, window.contentView === self else { return }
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
            cueWindow.handleRootTrackingPointerEvent(event)
        } else {
            super.mouseEntered(with: event)
        }
    }

    override func mouseMoved(with event: NSEvent) {
        if window?.contentView === self, let cueWindow = window as? CueSeekerWindow {
            cueWindow.handleRootTrackingPointerEvent(event, respectDispatchGuard: true)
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
        addCursorRect(visibleRect, cursor: AppPointerShape.rectCursor(for: window))
    }

    override func cursorUpdate(with event: NSEvent) {
        AppPointerShape.restate(in: window)
    }

    override func scrollWheel(with event: NSEvent) {
        if !isForwardingScrollWheel,
           window?.contentView === self,
           let cueWindow = window as? CueSeekerWindow,
           !cueWindow.isSizeTransitionFrozen(),
           cueWindow.interfaceLayers?.menuGate.bansScrolling != true
        {
            let windowPoint = event.locationInWindow
            let activeLayer = cueWindow.interfaceLayers?.openLayers.max() ?? .workbenchPage
            let inDockedSidebar = activeLayer == .workbenchPage
                && (cueWindow as? CueSeekerMainWindow).flatMap { main in
                    main.contentView.map { cv in
                        let frame = cv.convert(cv.bounds, to: nil).standardized
                        return main.isWorkbenchDockedSidebarVisible(frame.width)
                            && windowPoint.x - frame.minX < AppShellLayout.sidebarWidth
                    }
                } == true
            if !inDockedSidebar && (activeLayer != .workbenchPage || !cueWindow.isOccludedWorkbenchPoint(windowPoint)) {
                let targetScrollView: NSScrollView? = if activeLayer == .workbenchPage,
                                                         let mainWindow = cueWindow as? CueSeekerMainWindow,
                                                         let detailScroll = WorkbenchPageScrollbar.activeDetailScrollView(
                                                             in: mainWindow,
                                                             at: windowPoint
                                                         ) {
                    detailScroll
                } else {
                    WorkbenchScrollViewBridge.activeScrollView(
                        in: cueWindow,
                        at: windowPoint,
                        activeLayer: activeLayer
                    )
                }
                if let targetScrollView {
                    let hitPoint = superview?.convert(windowPoint, from: nil) ?? windowPoint
                    let alreadyHandled = hitTest(hitPoint).map { hitView in
                        sequence(first: hitView, next: \.superview).contains {
                            $0 === targetScrollView
                                || $0 is TableScrollbarOverlayView
                                || $0 is WorkbenchTextAreaContainerView
                        }
                    } ?? false
                    if !alreadyHandled {
                        isForwardingScrollWheel = true
                        defer { isForwardingScrollWheel = false }
                        targetScrollView.scrollWheel(with: event)
                        return
                    }
                }
            }
        }
        super.scrollWheel(with: event)
    }
}
