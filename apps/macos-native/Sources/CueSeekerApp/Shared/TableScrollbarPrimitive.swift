import AppKit

enum TableScrollbarAxis: CaseIterable, Equatable, Hashable {
    case vertical
    case horizontal
}

struct TableScrollbarAxisPresentation: Equatable {
    let visibleFraction: CGFloat
    let positionFraction: CGFloat

    init(visibleFraction: CGFloat, positionFraction: CGFloat) {
        self.visibleFraction = Self.clamp(visibleFraction)
        self.positionFraction = Self.clamp(positionFraction)
    }

    private static func clamp(_ value: CGFloat) -> CGFloat {
        guard value.isFinite else {
            return 0
        }
        return min(1, max(0, value))
    }
}

struct TableScrollbarPresentation: Equatable {
    let vertical: TableScrollbarAxisPresentation?
    let horizontal: TableScrollbarAxisPresentation?

    init(
        vertical: TableScrollbarAxisPresentation? = nil,
        horizontal: TableScrollbarAxisPresentation? = nil
    ) {
        self.vertical = vertical
        self.horizontal = horizontal
    }

    subscript(axis: TableScrollbarAxis) -> TableScrollbarAxisPresentation? {
        switch axis {
        case .vertical:
            return vertical
        case .horizontal:
            return horizontal
        }
    }
}

enum TableScrollbarPrimitiveMetrics {
    static let size: CGFloat = 8
    static let inset: CGFloat = 4
    static let minimumThumbLength: CGFloat = 24
    static let hitSlop: CGFloat = 6
}

struct TableScrollbarGeometry: Equatable {
    let presentation: TableScrollbarPresentation
    /// What the track keeps clear of its bounds on every side. Menus widen to
    /// make room for their scrollbar rather than borrowing the padding around
    /// their items, so they ask for a wider one than tables do.
    var inset: CGFloat = TableScrollbarPrimitiveMetrics.inset

    func trackRect(
        for axis: TableScrollbarAxis,
        in bounds: CGRect
    ) -> CGRect? {
        guard presentation[axis] != nil else {
            return nil
        }
        let size = TableScrollbarPrimitiveMetrics.size
        let verticalReserve = presentation.vertical == nil ? 0 : size + inset
        let horizontalReserve = presentation.horizontal == nil ? 0 : size + inset

        switch axis {
        case .vertical:
            let height = bounds.height - 2 * inset - horizontalReserve
            guard height > 0 else {
                return nil
            }
            return CGRect(
                x: bounds.maxX - inset - size,
                y: bounds.minY + inset,
                width: size,
                height: height
            )
        case .horizontal:
            let width = bounds.width - 2 * inset - verticalReserve
            guard width > 0 else {
                return nil
            }
            return CGRect(
                x: bounds.minX + inset,
                y: bounds.maxY - inset - size,
                width: width,
                height: size
            )
        }
    }

    func thumbRect(
        for axis: TableScrollbarAxis,
        in bounds: CGRect
    ) -> CGRect? {
        guard let axisPresentation = presentation[axis],
              let track = trackRect(for: axis, in: bounds)
        else {
            return nil
        }

        let trackLength = axis == .vertical ? track.height : track.width
        guard trackLength > 0 else {
            return nil
        }
        let thumbLength = min(
            trackLength,
            max(
                TableScrollbarPrimitiveMetrics.minimumThumbLength,
                trackLength * axisPresentation.visibleFraction
            )
        )
        let travelLength = max(0, trackLength - thumbLength)
        let thumbOffset = travelLength * axisPresentation.positionFraction

        switch axis {
        case .vertical:
            return CGRect(
                x: track.minX,
                y: track.minY + thumbOffset,
                width: track.width,
                height: thumbLength
            )
        case .horizontal:
            return CGRect(
                x: track.minX + thumbOffset,
                y: track.minY,
                width: thumbLength,
                height: track.height
            )
        }
    }

    func interactiveThumbRect(
        for axis: TableScrollbarAxis,
        in bounds: CGRect
    ) -> CGRect? {
        guard let thumb = thumbRect(for: axis, in: bounds) else {
            return nil
        }
        switch axis {
        case .vertical:
            return thumb.insetBy(
                dx: -TableScrollbarPrimitiveMetrics.hitSlop,
                dy: -2
            )
        case .horizontal:
            return thumb.insetBy(
                dx: -2,
                dy: -TableScrollbarPrimitiveMetrics.hitSlop
            )
        }
    }

    func positionFraction(
        for axis: TableScrollbarAxis,
        thumbPosition: CGFloat,
        in bounds: CGRect
    ) -> CGFloat {
        guard let track = trackRect(for: axis, in: bounds),
              let thumb = thumbRect(for: axis, in: bounds)
        else {
            return 0
        }
        let trackStart = axis == .vertical ? track.minY : track.minX
        let trackLength = axis == .vertical ? track.height : track.width
        let thumbLength = axis == .vertical ? thumb.height : thumb.width
        let travelLength = max(0, trackLength - thumbLength)
        guard travelLength > 0 else {
            return 0
        }
        let thumbTravel = min(
            travelLength,
            max(0, thumbPosition - trackStart)
        )
        return thumbTravel / travelLength
    }

    func positionFraction(
        for axis: TableScrollbarAxis,
        dragStartThumbOrigin: CGFloat,
        dragDelta: CGFloat,
        in bounds: CGRect
    ) -> CGFloat {
        positionFraction(
            for: axis,
            thumbPosition: dragStartThumbOrigin + dragDelta,
            in: bounds
        )
    }
}

enum TableScrollbarDragPhase: Equatable {
    case began
    case changed
    case ended
    case cancelled
}

struct TableScrollbarDragEvent: Equatable {
    let axis: TableScrollbarAxis
    let phase: TableScrollbarDragPhase
    let positionFraction: CGFloat
}

enum TableScrollbarAppearanceMode: Equatable {
    case inherited
    case playerChrome
}

class TableScrollbarOverlayView: NSView {
    var presentationProvider: () -> TableScrollbarPresentation? = { nil }
    var onDrag: (TableScrollbarDragEvent) -> Void = { _ in }
    var onDragStateChanged: ((Bool) -> Void)?
    var onScrollWheel: ((NSEvent) -> Void)?
    var appearanceMode: TableScrollbarAppearanceMode = .inherited {
        didSet {
            needsDisplay = true
        }
    }
    /// Axes this Overlay is responsible for. One scroll container can be shared
    /// by several Overlays, each drawing a different axis.
    var visibleAxes: Set<TableScrollbarAxis> = Set(TableScrollbarAxis.allCases) {
        didSet {
            guard visibleAxes != oldValue else { return }
            lastPresentation = nil
            needsDisplay = true
        }
    }
    /// Height kept free at the bottom so an outer Scrollbar can take that place.
    var bottomReserve: CGFloat = 0 {
        didSet {
            guard bottomReserve != oldValue else { return }
            lastPresentation = nil
            needsDisplay = true
        }
    }
    /// Width kept free at the trailing edge so a Scrollbar drawn by another
    /// Overlay on the crossing axis does not collide with this one.
    var trailingReserve: CGFloat = 0 {
        didSet {
            guard trailingReserve != oldValue else { return }
            lastPresentation = nil
            needsDisplay = true
        }
    }
    /// Set while a menu is open over this Scrollbar's layer, or while a higher
    /// layer covers it. The Scrollbar then keeps the picture it had: the
    /// pointer moving over it no longer lights the thumb, and moving off no
    /// longer puts it out. Presses and the wheel are already withheld by the
    /// menu gate before they reach here.
    var isInteractionFrozen = false
    /// What this Overlay's scrollbar keeps clear of its own edge. Tables use
    /// the shared default; a menu passes its own so the scrollbar lands in the
    /// strip the menu widened by rather than over its items.
    var edgeInset: CGFloat = TableScrollbarPrimitiveMetrics.inset {
        didSet {
            guard edgeInset != oldValue else { return }
            lastPresentation = nil
            needsDisplay = true
        }
    }
    var isPresented = false {
        didSet {
            guard isPresented != oldValue else {
                return
            }
            isHidden = !isPresented
            if !isPresented {
                cancelActiveDrag()
            }
            lastPresentation = nil
            needsDisplay = true
        }
    }

    /// Bounds the tracks are laid out in, after the bottom reserve.
    var geometryBounds: CGRect {
        CGRect(
            x: bounds.minX,
            y: bounds.minY,
            width: max(0, bounds.width - trailingReserve),
            height: max(0, bounds.height - bottomReserve)
        )
    }

    func currentPresentation() -> TableScrollbarPresentation? {
        guard let presentation = presentationProvider() else { return nil }
        let vertical = visibleAxes.contains(.vertical) ? presentation.vertical : nil
        let horizontal = visibleAxes.contains(.horizontal) ? presentation.horizontal : nil
        guard vertical != nil || horizontal != nil else { return nil }
        return TableScrollbarPresentation(
            vertical: vertical,
            horizontal: horizontal
        )
    }

    private var trackingArea: NSTrackingArea?
    private var hoveredAxis: TableScrollbarAxis? {
        didSet {
            guard hoveredAxis != oldValue else {
                return
            }
            invalidateInteractiveStateChange(from: oldValue, to: hoveredAxis)
        }
    }
    private var draggingAxis: TableScrollbarAxis? {
        didSet {
            guard draggingAxis != oldValue else {
                return
            }
            invalidateInteractiveStateChange(from: oldValue, to: draggingAxis)
            if (oldValue == nil) != (draggingAxis == nil) {
                onDragStateChanged?(draggingAxis != nil)
            }
        }
    }
    private var dragStartPoint: CGPoint = .zero
    private var dragStartThumbOrigin: CGFloat = 0
    private var lastDragPositionFraction: CGFloat = 0
    private var lastPresentation: TableScrollbarPresentation?
    nonisolated(unsafe) private var focusObserverTokens: [NSObjectProtocol] = []

    deinit {
        for token in focusObserverTokens {
            NotificationCenter.default.removeObserver(token)
        }
    }

    override var isFlipped: Bool {
        true
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isHidden = true
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        removeFocusObservers()
        if window == nil {
            cancelActiveDrag()
        } else {
            installFocusObservers()
        }
    }

    private func installFocusObservers() {
        let center = NotificationCenter.default
        for name in [
            NSApplication.didBecomeActiveNotification,
            NSWindow.didBecomeKeyNotification,
            NSApplication.didResignActiveNotification,
            NSWindow.didResignKeyNotification,
            NSWindow.willCloseNotification,
            .cueSeekerScrollDebounceSettled,
            .cueSeekerHoverSuppressed,
            .cueSeekerMousePressEnded,
        ] {
            let token = center.addObserver(
                forName: name,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                MainActor.assumeIsolated {
                    self?.handleFocusNotification(notification)
                }
            }
            focusObserverTokens.append(token)
        }
    }

    private func removeFocusObservers() {
        for token in focusObserverTokens {
            NotificationCenter.default.removeObserver(token)
        }
        focusObserverTokens.removeAll()
    }

    private var hasExternalActivePress: Bool {
        guard draggingAxis == nil else {
            return false
        }
        if (NSEvent.pressedMouseButtons & 0b111) != 0 {
            return true
        }
        return window.map { PointerHoverSession.hasActivePress(in: $0) } ?? false
    }

    private func handleFocusNotification(_ notification: Notification) {
        if notification.name == .cueSeekerHoverSuppressed {
            let clearsFrozenHover =
                (notification.userInfo?["clearsFrozenHover"] as? Bool) == true
            if clearsFrozenHover || !isInteractionFrozen, draggingAxis == nil {
                hoveredAxis = nil
            }
            return
        }
        if let window,
           let notificationWindow = notification.object as? NSWindow,
           notificationWindow !== window
        {
            return
        }
        if notification.name == .cueSeekerMousePressEnded {
            let clearsHover = (notification.userInfo?["clearsHover"] as? Bool) == true
            if clearsHover {
                cancelActiveDrag()
                hoveredAxis = nil
            } else if draggingAxis != nil {
                cancelActiveDrag()
            }
            return
        }
        if notification.name == NSApplication.didResignActiveNotification
            || notification.name == NSWindow.didResignKeyNotification
            || notification.name == NSWindow.willCloseNotification
        {
            if draggingAxis != nil {
                cancelActiveDrag()
                hoveredAxis = nil
            }
            return
        }
        recomputeHoveredAxis(checkingWindowPressSession: true)
    }

    private func recomputeHoveredAxis(
        atWindowPoint explicitWindowPoint: CGPoint? = nil,
        checkingWindowPressSession: Bool
    ) {
        guard draggingAxis == nil, !isInteractionFrozen else {
            return
        }
        guard let window else {
            hoveredAxis = nil
            return
        }
        let hasActivePress = (NSEvent.pressedMouseButtons & 0b111) != 0
            || (checkingWindowPressSession && PointerHoverSession.hasActivePress(in: window))
        guard !hasActivePress else {
            hoveredAxis = nil
            return
        }
        let isPointerOverWindow = NSWindow.windowNumber(
            at: NSEvent.mouseLocation,
            belowWindowWithWindowNumber: 0
        ) == window.windowNumber
        let windowPoint = explicitWindowPoint ?? window.mouseLocationOutsideOfEventStream
        guard !AppCursorVisibility.isCursorHidden,
              !PointerHoverScrollState.shared.isHoverSuppressed,
              isPointerOverWindow,
              !isPointOccluded(atWindowPoint: windowPoint)
        else {
            hoveredAxis = nil
            return
        }
        hoveredAxis = axis(at: convert(windowPoint, from: nil))
    }

    private func isPointOccluded(atWindowPoint windowPoint: CGPoint) -> Bool {
        guard let mainWindow = window as? CueSeekerMainWindow,
              mainWindow.interfaceLayers?.hasUncoveredOpenMenu != true else { return false }
        return mainWindow.isOccludedWorkbenchPoint(windowPoint)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let localPoint = superview.map { convert(point, from: $0) } ?? point
        let windowPoint = superview?.convert(point, to: nil) ?? convert(localPoint, to: nil)
        guard isPresented,
              !isHidden,
              !isInteractionFrozen,
              !isPointOccluded(atWindowPoint: windowPoint),
              axis(at: localPoint) != nil
        else {
            return nil
        }
        return self
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard isPresented,
              let presentation = currentPresentation()
        else {
            lastPresentation = nil
            return
        }
        lastPresentation = presentation
        let draw = {
            let geometry = TableScrollbarGeometry(
                presentation: presentation,
                inset: self.edgeInset
            )
            self.drawThumb(axis: .vertical, geometry: geometry)
            self.drawThumb(axis: .horizontal, geometry: geometry)
        }
        switch appearanceMode {
        case .inherited:
            effectiveAppearance.performAsCurrentDrawingAppearance(draw)
        case .playerChrome:
            draw()
        }
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        guard window != nil,
              draggingAxis == nil,
              !isInteractionFrozen,
              !PointerHoverScrollState.shared.isHoverSuppressed
        else {
            return
        }
        guard !hasExternalActivePress else {
            hoveredAxis = nil
            return
        }
        if isPointOccluded(atWindowPoint: event.locationInWindow) {
            hoveredAxis = nil
            return
        }
        hoveredAxis = axis(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        guard draggingAxis == nil,
              !isInteractionFrozen,
              !PointerHoverScrollState.shared.isHoverSuppressed
        else {
            return
        }
        hoveredAxis = nil
    }

    override func mouseDown(with event: NSEvent) {
        guard !isPointOccluded(atWindowPoint: event.locationInWindow),
              (NSEvent.pressedMouseButtons & ~1) == 0
        else {
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        guard let axis = axis(at: point),
              let geometry = geometry(),
              let track = geometry.trackRect(for: axis, in: geometryBounds),
              let thumb = geometry.thumbRect(for: axis, in: geometryBounds),
              let axisPresentation = geometry.presentation[axis],
              (axis == .vertical ? track.height - thumb.height : track.width - thumb.width) > 0
        else {
            return
        }
        draggingAxis = axis
        hoveredAxis = axis
        dragStartPoint = point
        dragStartThumbOrigin = axis == .vertical ? thumb.minY : thumb.minX
        lastDragPositionFraction = axisPresentation.positionFraction
        onDrag(TableScrollbarDragEvent(
            axis: axis,
            phase: .began,
            positionFraction: lastDragPositionFraction
        ))
    }

    override func rightMouseDown(with event: NSEvent) {
        if !isInteractionFrozen, draggingAxis == nil {
            hoveredAxis = nil
        }
        super.rightMouseDown(with: event)
    }

    override func otherMouseDown(with event: NSEvent) {
        if !isInteractionFrozen, draggingAxis == nil {
            hoveredAxis = nil
        }
        super.otherMouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let draggingAxis,
              let geometry = geometry()
        else {
            if !isInteractionFrozen {
                hoveredAxis = nil
            }
            super.mouseDragged(with: event)
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        let dragDelta = draggingAxis == .vertical
            ? point.y - dragStartPoint.y
            : point.x - dragStartPoint.x
        lastDragPositionFraction = geometry.positionFraction(
            for: draggingAxis,
            dragStartThumbOrigin: dragStartThumbOrigin,
            dragDelta: dragDelta,
            in: geometryBounds
        )
        onDrag(TableScrollbarDragEvent(
            axis: draggingAxis,
            phase: .changed,
            positionFraction: lastDragPositionFraction
        ))
        scrollbarMetricsDidChange()
    }

    override func mouseUp(with event: NSEvent) {
        guard let draggingAxis else {
            super.mouseUp(with: event)
            return
        }
        if let geometry = geometry() {
            let point = convert(event.locationInWindow, from: nil)
            let dragDelta = draggingAxis == .vertical
                ? point.y - dragStartPoint.y
                : point.x - dragStartPoint.x
            lastDragPositionFraction = geometry.positionFraction(
                for: draggingAxis,
                dragStartThumbOrigin: dragStartThumbOrigin,
                dragDelta: dragDelta,
                in: geometryBounds
            )
        }
        onDrag(TableScrollbarDragEvent(
            axis: draggingAxis,
            phase: .ended,
            positionFraction: lastDragPositionFraction
        ))
        self.draggingAxis = nil
        recomputeHoveredAxis(
            atWindowPoint: event.locationInWindow,
            checkingWindowPressSession: false
        )
        super.mouseUp(with: event)
    }

    override func scrollWheel(with event: NSEvent) {
        guard !isInteractionFrozen else {
            return
        }
        if let onScrollWheel {
            onScrollWheel(event)
        } else {
            super.scrollWheel(with: event)
        }
    }

    func scrollbarMetricsDidChange() {
        guard isPresented else {
            return
        }
        let newPresentation = currentPresentation()
        invalidateThumbs(
            oldPresentation: lastPresentation,
            newPresentation: newPresentation
        )
        lastPresentation = newPresentation
    }

    private func cancelActiveDrag() {
        guard let draggingAxis else {
            return
        }
        onDrag(TableScrollbarDragEvent(
            axis: draggingAxis,
            phase: .cancelled,
            positionFraction: lastDragPositionFraction
        ))
        self.draggingAxis = nil
        hoveredAxis = nil
    }

    private func geometry() -> TableScrollbarGeometry? {
        guard let presentation = currentPresentation() else {
            return nil
        }
        return TableScrollbarGeometry(
            presentation: presentation,
            inset: edgeInset
        )
    }

    private func axis(at point: CGPoint) -> TableScrollbarAxis? {
        guard let geometry = geometry() else {
            return nil
        }
        if let verticalThumb = geometry.interactiveThumbRect(for: .vertical, in: geometryBounds),
           verticalThumb.contains(point) {
            return .vertical
        }
        if let horizontalThumb = geometry.interactiveThumbRect(for: .horizontal, in: geometryBounds),
           horizontalThumb.contains(point) {
            return .horizontal
        }
        return nil
    }

    private func invalidateInteractiveStateChange(
        from oldAxis: TableScrollbarAxis?,
        to newAxis: TableScrollbarAxis?
    ) {
        guard isPresented else {
            return
        }
        var axes: [TableScrollbarAxis] = []
        if let oldAxis {
            axes.append(oldAxis)
        }
        if let newAxis, newAxis != oldAxis {
            axes.append(newAxis)
        }
        guard !axes.isEmpty else {
            return
        }
        invalidateThumbs(
            oldPresentation: currentPresentation(),
            newPresentation: currentPresentation(),
            axes: axes
        )
    }

    private func invalidateThumbs(
        oldPresentation: TableScrollbarPresentation?,
        newPresentation: TableScrollbarPresentation?,
        axes: [TableScrollbarAxis] = TableScrollbarAxis.allCases
    ) {
        var dirtyRect = CGRect.null
        for axis in axes {
            if let oldPresentation,
               let oldRect = TableScrollbarGeometry(
                   presentation: oldPresentation,
                   inset: edgeInset
               ).thumbRect(for: axis, in: geometryBounds) {
                dirtyRect = dirtyRect.union(oldRect)
            }
            if let newPresentation,
               let newRect = TableScrollbarGeometry(
                   presentation: newPresentation,
                   inset: edgeInset
               ).thumbRect(for: axis, in: geometryBounds) {
                dirtyRect = dirtyRect.union(newRect)
            }
        }
        guard !dirtyRect.isNull else {
            return
        }
        setNeedsDisplay(dirtyRect.insetBy(dx: -2, dy: -2))
    }

    func resolvedThumbColor(isInteractive: Bool) -> NSColor {
        switch appearanceMode {
        case .inherited:
            return isInteractive
                ? WorkbenchRedesignColors.NS.scrollbarThumbInteractive
                : WorkbenchRedesignColors.NS.scrollbarThumbDefault
        case .playerChrome:
            return isInteractive
                ? PlaybackTheme.scrollbarThumbInteractiveNative
                : PlaybackTheme.scrollbarThumbDefaultNative
        }
    }

    private func drawThumb(
        axis: TableScrollbarAxis,
        geometry: TableScrollbarGeometry
    ) {
        guard let rect = geometry.thumbRect(for: axis, in: geometryBounds) else {
            return
        }
        let isInteractive = hoveredAxis == axis || draggingAxis == axis
        let color = resolvedThumbColor(isInteractive: isInteractive)
        color.setFill()
        NSBezierPath(
            roundedRect: rect,
            xRadius: TableScrollbarPrimitiveMetrics.size / 2,
            yRadius: TableScrollbarPrimitiveMetrics.size / 2
        ).fill()
    }
}

extension TableScrollbarOverlayView {
    /// Connects this overlay to an AppKit `NSScrollView` for viewport ratio
    /// calculation, thumb drag write-back, and freeze-aware wheel forwarding.
    func bindScrollView(
        _ scrollViewProvider: @escaping () -> NSScrollView?,
        axes: @escaping () -> Set<TableScrollbarAxis> = { Set(TableScrollbarAxis.allCases) },
        beforeDrag: ((TableScrollbarDragEvent) -> Void)? = nil,
        afterDrag: (() -> Void)? = nil
    ) {
        presentationProvider = {
            scrollViewProvider()?.scrollbarPresentation(axes: axes())
        }
        onDrag = { [weak self] event in
            beforeDrag?(event)
            guard let self,
                  let scrollView = scrollViewProvider(),
                  scrollView.applyScrollbarDrag(event)
            else {
                return
            }
            self.scrollbarMetricsDidChange()
            afterDrag?()
        }
        onScrollWheel = { [weak self] event in
            guard self?.isInteractionFrozen != true else {
                return
            }
            scrollViewProvider()?.scrollWheel(with: event)
        }
    }
}

extension NSScrollView {
    @MainActor
    func scrollbarVerticalOffset() -> CGFloat {
        guard let documentView else {
            return 0
        }
        return scrollbarVerticalOffset(
            visibleRect: documentVisibleRect,
            documentView: documentView
        )
    }

    @MainActor
    func scrollbarVerticalOffset(
        visibleRect: CGRect,
        documentView: NSView
    ) -> CGFloat {
        if documentView.isFlipped {
            return visibleRect.minY - documentView.frame.minY
        }
        return documentView.frame.maxY - visibleRect.maxY
    }

    @MainActor
    func setScrollbarVerticalOffset(_ offset: CGFloat) {
        guard let documentView else {
            return
        }
        let viewportHeight = documentVisibleRect.height
        let maximumOffset = max(0, documentView.frame.height - viewportHeight)
        let clampedOffset = min(max(0, offset), maximumOffset)
        var origin = contentView.bounds.origin
        origin.y = documentView.isFlipped
            ? documentView.frame.minY + clampedOffset
            : max(
                documentView.frame.minY,
                documentView.frame.maxY - viewportHeight - clampedOffset
            )
        contentView.scroll(to: origin)
        reflectScrolledClipView(contentView)
    }

    @MainActor
    func scrollbarPresentation(
        axes: Set<TableScrollbarAxis> = Set(TableScrollbarAxis.allCases)
    ) -> TableScrollbarPresentation? {
        guard let documentView else {
            return nil
        }
        let visibleRect = documentVisibleRect
        let contentSize = documentView.frame.size
        return TableScrollbarPresentation(
            vertical: axes.contains(.vertical)
                ? Self.scrollbarAxisPresentation(
                    viewportLength: visibleRect.height,
                    contentLength: contentSize.height,
                    offset: scrollbarVerticalOffset(
                        visibleRect: visibleRect,
                        documentView: documentView
                    )
                )
                : nil,
            horizontal: axes.contains(.horizontal)
                ? Self.scrollbarAxisPresentation(
                    viewportLength: visibleRect.width,
                    contentLength: contentSize.width,
                    offset: visibleRect.minX - documentView.frame.minX
                )
                : nil
        )
    }

    @MainActor
    @discardableResult
    func applyScrollbarDrag(_ event: TableScrollbarDragEvent) -> Bool {
        guard event.phase == .changed,
              let documentView
        else {
            return false
        }
        let visibleRect = documentVisibleRect
        var origin = contentView.bounds.origin
        switch event.axis {
        case .vertical:
            let maximumOffset = max(
                0,
                documentView.frame.height - visibleRect.height
            )
            let offset = maximumOffset * event.positionFraction
            origin.y = documentView.isFlipped
                ? documentView.frame.minY + offset
                : documentView.frame.maxY - visibleRect.height - offset
        case .horizontal:
            let maximumOffset = max(
                0,
                documentView.frame.width - visibleRect.width
            )
            origin.x = documentView.frame.minX
                + maximumOffset * event.positionFraction
        }
        contentView.scroll(to: origin)
        reflectScrolledClipView(contentView)
        return true
    }

    private static func scrollbarAxisPresentation(
        viewportLength: CGFloat,
        contentLength: CGFloat,
        offset: CGFloat
    ) -> TableScrollbarAxisPresentation? {
        let maximumOffset = max(0, contentLength - viewportLength)
        guard maximumOffset > 0.5 else {
            return nil
        }
        return TableScrollbarAxisPresentation(
            visibleFraction: viewportLength / contentLength,
            positionFraction: offset / maximumOffset
        )
    }
}
