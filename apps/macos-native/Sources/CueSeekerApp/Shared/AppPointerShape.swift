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
        private var appliedCursorShape: PointerShape?
        private(set) var isPointerOutsideOwnWindow = false

        init(window: CueSeekerWindow) {
            self.window = window
            AppPointerShape.installRestoreIfNeeded()
        }

        var rectCursor: NSCursor { model.shape.cursor }
        func invalidateAppliedCursorShape() { appliedCursorShape = nil }

        func isExposedOwner(serverTopWindowNumber: Int) -> Bool {
            window.map { $0.isVisible && serverTopWindowNumber == $0.windowNumber } ?? false
        }

        func reevaluate(at explicitPoint: CGPoint? = nil, isExposedOwner: Bool? = nil) {
            guard let window, !window.isWindowChromeDragging else { return }
            let hasDrag = AppPointerShape.hasActiveTextDrag(in: window)
            let isSuppressed = PointerHoverScrollState.shared.isSuppressed(in: window)
            if !hasDrag {
                if AppCursorVisibility.isCursorHidden || PointerHoverScrollState.shared.isScrolling || PointerHoverSession.hasActiveScrollbarDrag(in: window) { return }
                if isSuppressed && !window.preservesNativeIBeamDuringHoverSuppression {
                    set(model.reset(), at: explicitPoint)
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
            ), at: point)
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
            appliedCursorShape = nil
            let hadCustomShape = model.shape != .arrow
            _ = model.reset()
            if hadCustomShape && NSApp?.isActive == true && AppPointerShape.isAppManagedCursor(NSCursor.current) {
                NSCursor.arrow.set()
            }
        }

        func reclaimAfterExternalOwnershipIfNeeded() {
            guard isPointerOutsideOwnWindow else { return }
            isPointerOutsideOwnWindow = false
            appliedCursorShape = nil
            if let window, !PointerHoverScrollState.shared.isHoverBlocked(in: window) {
                PointerHoverSession.evaluateWindow(window)
                SubtitleTableView.Coordinator.evaluatePointerMoved(
                    in: window,
                    atWindowPoint: window.mouseLocationOutsideOfEventStream
                )
            }
            reevaluate(isExposedOwner: true)
        }

        func preservesExternalCursor(_ current: NSCursor, at windowPoint: CGPoint? = nil) -> Bool {
            !AppPointerShape.isAppManagedCursor(current) && window.map {
                $0.attachedSheet != nil || $0.isWindowResizeEdgeCandidate(at: windowPoint ?? $0.mouseLocationOutsideOfEventStream, includeOuterBand: true)
            } == true
        }

        func restoreIfAppKitTookOver() {
            let cursor = model.shape.cursor, current = NSCursor.current
            guard current !== cursor else { return }
            if preservesExternalCursor(current) { appliedCursorShape = nil; return }
            cursor.set()
            appliedCursorShape = model.shape
        }

        private func set(_ shape: PointerShape, at windowPoint: CGPoint? = nil) {
            guard !isPointerOutsideOwnWindow && NSApp?.isActive == true else { appliedCursorShape = nil; return }
            let current = NSCursor.current
            if preservesExternalCursor(current, at: windowPoint) { appliedCursorShape = nil; return }
            if appliedCursorShape != shape || current !== shape.cursor {
                shape.cursor.set()
                appliedCursorShape = shape
            }
        }
    }

    private static var runLoopObserver: CFRunLoopObserver?

    private static func forControllers(
        in window: NSWindow? = nil,
        for surface: TooltipSurface? = nil,
        _ body: (WindowController) -> Void
    ) {
        if let window {
            (window as? CueSeekerWindow).map { body($0.pointerController) }
            return
        }
        for case let cueWindow as CueSeekerWindow in NSApp?.windows ?? []
            where surface == nil || cueWindow.tooltipSurface == surface
        {
            body(cueWindow.pointerController)
        }
    }

    static func isAppManagedCursor(_ cursor: NSCursor) -> Bool { cursor === NSCursor.arrow || cursor === NSCursor.iBeam || cursor === NSCursor.pointingHand }

    static func rectCursor(for window: NSWindow?) -> NSCursor {
        (window as? CueSeekerWindow)?.pointerController.rectCursor ?? .arrow
    }

    static func installRestoreIfNeeded() {
        guard runLoopObserver == nil else { return }
        let observer = CFRunLoopObserverCreateWithHandler(
            kCFAllocatorDefault,
            CFRunLoopActivity.beforeWaiting.rawValue,
            true,
            CFIndex.max
        ) { _, _ in
            MainActor.assumeIsolated { followPointerOwnership() }
        }
        runLoopObserver = observer
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    private static func followPointerOwnership() {
        guard !PointerHoverScrollState.shared.isScrolling else { return }
        PointerHoverSession.syncActiveHoverWindowRectsIfNeeded()
        guard let windows = NSApp?.windows else { return }
        var serverTopWindowNumber: Int?
        let isAppActive = NSApp?.isActive == true
        for case let window as CueSeekerWindow in windows where !window.isWindowChromeDragging && !window.isSizeTransitionFrozen() && !PointerHoverSession.hasActiveScrollbarDrag(in: window) {
            let topNumber = serverTopWindowNumber ?? { let r = PointerHoverSession.topmostWindowNumber(); serverTopWindowNumber = r; return r }()
            let controller = window.pointerController
            if !controller.isExposedOwner(serverTopWindowNumber: topNumber) {
                if !PointerHoverSession.hasActivePress(in: window) {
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

    static func noteKeyboardOrControllerSuppressedHover(for surface: TooltipSurface? = nil) {
        forControllers(for: surface) { $0.noteKeyboardOrControllerSuppressedHover() }
    }

    /// Resets the pointer shape to `.arrow` (e.g. while a menu owns input).
    static func reset(in window: NSWindow? = nil) {
        forControllers(in: window) { $0.reset() }
    }

    /// Re-evaluates the pointer shape at the current pointer location when
    /// the cursor is visible and pointer hover is not suppressed (or in Settings
    /// where native I-beam persists over text during suppression).
    static func reevaluate(in window: NSWindow? = nil, for surface: TooltipSurface? = nil) {
        forControllers(in: window, for: surface) { $0.reevaluate() }
    }

    /// AppKit asked what the cursor should be, for the rect a surface carries.
    /// The answer is the shape already decided; nothing is decided again.
    static func restate(in window: NSWindow? = nil) {
        if let controller = (window as? CueSeekerWindow)?.pointerController, controller.preservesExternalCursor(NSCursor.current) {
            controller.invalidateAppliedCursorShape(); return
        }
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
        if !allowsMenuModalIBeam, window.isOccludedWorkbenchPoint(windowPoint) { return .arrow }
        if let pressState = PointerHoverSession.pressState(in: window),
           !(hasActiveTextDrag && pressState.isContinuousTextDragLiveHoverActive)
        {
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

    private final class PointerShapeTargetEntry {
        weak var view: NSView?
        var windowID: ObjectIdentifier?
        var generation: UInt64 = .max
        var rect: CGRect?
        init(_ view: NSView) { self.view = view }
    }

    private static var pointerShapeTargets: [ObjectIdentifier: PointerShapeTargetEntry] = [:]

    static func syncPointerShapeTarget(_ view: NSView) {
        let key = ObjectIdentifier(view)
        pointerShapeTargets[key] = view.window != nil ? PointerShapeTargetEntry(view) : nil
    }

    private static func targetMetadata(for view: NSView) -> (layer: InterfaceLayer, sublayer: InterfaceSublayer, allowsMenuModal: Bool, isEditableInput: Bool, priority: Int) {
        switch view {
        case let v as WorkbenchSelectableTextNSView: return (v.interfaceLayerContext.layer, v.interfaceLayerContext.sublayer, v.allowsMenuModalInteraction, false, 2)
        case let v as WorkbenchNativeSingleLineTextField: return (v.interfaceLayer, .content, v.allowsMenuModalInteraction, true, 2)
        case let v as WorkbenchNativeSecureTextField: return (v.interfaceLayer, .content, false, true, 2)
        case let v as WorkbenchSingleLineContainerOverlayView:
            let f = v.textField as? WorkbenchNativeSingleLineTextField
            let layer = f?.interfaceLayer ?? (v.textField as? WorkbenchNativeSecureTextField)?.interfaceLayer ?? .workbenchPage
            return (layer, .content, f?.allowsMenuModalInteraction ?? false, true, 1)
        case let v as WorkbenchTextAreaNativeTextView: return (v.interfaceLayer, .content, false, true, 2)
        case let v as SubtitleVirtualTableHeaderView:
            let ctx = v.coordinator?.interfaceLayerContext ?? InterfaceLayerContext(); return (ctx.layer, ctx.sublayer, false, false, 2)
        case let v as SubtitleVirtualTableDocumentView:
            let ctx = v.coordinator?.interfaceLayerContext ?? InterfaceLayerContext(); return (ctx.layer, ctx.sublayer, false, false, 0)
        case let v as PlaybackSubtitleFocusReelDocumentView:
            return ((v.enclosingScrollView?.superview as? PlaybackSubtitleFocusReelContainerView)?.menuOwner ?? .playbackOverlay, .content, false, false, 2)
        default: return (.workbenchPage, .content, false, false, 2)
        }
    }

    private static func computeTargetVisibleWindowRect(for view: NSView, in window: NSWindow) -> CGRect? {
        if let selectable = view as? WorkbenchSelectableTextNSView { return selectable.visibleWindowClipRect() }
        guard !view.isHiddenOrHasHiddenAncestor, view.bounds.width > 0, view.bounds.height > 0 else { return nil }
        let visibleBounds = (view as? SubtitleVirtualTableDocumentView)?.coordinator.map { $0.currentTableBodyVisibleRect.intersection(view.bounds) }
            ?? view.bounds.intersection(view.visibleRect)
        guard !visibleBounds.isEmpty else { return nil }
        var rect = view.convert(visibleBounds, to: nil).standardized
        if let layers = (window as? CueSeekerWindow)?.interfaceLayers {
            let meta = targetMetadata(for: view)
            if !meta.allowsMenuModal {
                guard let unoccluded = layers.unoccludedWindowRect(rect, on: meta.layer, sublayer: meta.sublayer) else { return nil }
                rect = unoccluded
            }
        }
        return rect.isNull || rect.isEmpty ? nil : rect
    }

    private static func isSelectableTextControl(_ view: NSView) -> Bool {
        (view as? NSTextView)?.isSelectable == true || (view as? NSTextField).map { $0.isEnabled && ($0.isEditable || $0.isSelectable) } == true
    }

    static func pointerShapeTarget(in window: NSWindow, atWindowPoint windowPoint: CGPoint, modalMenuOnly: Bool = false) -> NSView? {
        guard let contentView = window.contentView, contentView.convert(contentView.bounds, to: nil).standardized.contains(windowPoint) else { return nil }
        if !modalMenuOnly, TableScrollbarOverlayView.containsInteractiveThumb(atWindowPoint: windowPoint, in: window) { return nil }
        let windowID = ObjectIdentifier(window), cueWindow = window as? CueSeekerWindow
        let mainWindow = window as? CueSeekerMainWindow, layers = cueWindow?.interfaceLayers, generation = cueWindow?.hoverGeometryGeneration ?? .max
        var bestView: NSView?, bestRank = (-1, -1, -1, -1), hasDead = false

        for entry in pointerShapeTargets.values {
            if generation != .max, let cachedWid = entry.windowID {
                if cachedWid != windowID { continue }
                if entry.generation == generation, entry.rect?.contains(windowPoint) != true { continue }
            }
            guard let view = entry.view else { hasDead = true; continue }
            guard view.window === window else { continue }
            let rect: CGRect?
            if generation != .max, entry.windowID == windowID, entry.generation == generation {
                guard !view.isHidden else { continue }
                rect = entry.rect
            } else {
                rect = view.isHidden ? nil : computeTargetVisibleWindowRect(for: view, in: window)
                if generation != .max { entry.windowID = windowID; entry.generation = generation; entry.rect = rect }
            }
            guard let rect, rect.contains(windowPoint) else { continue }
            let meta = targetMetadata(for: view)
            if modalMenuOnly { guard meta.allowsMenuModal else { continue } }
            else if meta.isEditableInput, !meta.allowsMenuModal, layers?.isFrozen(meta.layer) == true { continue }
            if let layers, layers.isCovered(meta.layer) || (!meta.allowsMenuModal && layers.isPointOccluded(windowPoint, on: meta.layer, sublayer: meta.sublayer)) { continue }
            if let mainWindow, !meta.allowsMenuModal, mainWindow.isBehindDialog(view) { continue }
            if let overlay = view as? WorkbenchSingleLineContainerOverlayView, overlay.isPointInTrailingExclusion(windowPoint: windowPoint) { continue }
            guard (view is PointerShapeProviding || isSelectableTextControl(view)), PointerHoverSession.hasVisibleOpacity(view) else { continue }
            let rank = (meta.allowsMenuModal ? 1 : 0, meta.layer.rawValue, meta.sublayer.rawValue, meta.priority)
            if bestView == nil || rank > bestRank { bestView = view; bestRank = rank }
        }
        if hasDead { pointerShapeTargets = pointerShapeTargets.filter { $0.value.view != nil } }
        return bestView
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
            cueWindow.invalidateHoverGeometry()
        } else {
            super.layout()
            (window as? CueSeekerWindow)?.invalidateHoverGeometry()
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
            cueWindow.handleRootTrackingMouseEntered(event)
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
