import AppKit
import CueSeekerCore
import SwiftUI

// MARK: - Container, outline, scrollbar and virtual document views

final class SubtitleTableContainerView: NSView {
    var onLayout: (() -> Void)?
    var onWindowChange: (() -> Void)?
    var usesExternalPageChrome = false {
        didSet {
            guard oldValue != usesExternalPageChrome else { return }
            applyAppearanceColors()
        }
    }

    /// The document, the header, the page chrome viewport and the menu overlay
    /// all measure downward from their top edge. The container was the one view
    /// left measuring upward, so every frame placed directly in it had to be
    /// mirrored by hand. It measures downward too now, and the whole table
    /// speaks one direction.
    override var isFlipped: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        applyAppearanceColors()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layout() {
        super.layout()
        onLayout?()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        onWindowChange?()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyAppearanceColors()
    }

    private func applyAppearanceColors() {
        guard let layer else { return }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer.cornerRadius = 0
            layer.borderWidth = 0
            layer.masksToBounds = false
            layer.backgroundColor = usesExternalPageChrome
                ? nil
                : WorkbenchRedesignColors.NS.bgSurface.cgColor
        }
    }
}

final class SubtitleTableOutlineOverlayView: NSView {
    private static let disabledLayerActions: [String: CAAction] = [
        "position": NSNull(),
        "bounds": NSNull(),
        "frame": NSNull(),
        "hidden": NSNull(),
        "borderColor": NSNull(),
    ]

    weak var coordinator: SubtitleTableView.Coordinator?
    private let borderLayer = CALayer()
    private var lastOutlineRect: CGRect = .null

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        borderLayer.cornerRadius = WorkbenchControlMetrics.redesignCornerRadius
        borderLayer.cornerCurve = .continuous
        borderLayer.borderWidth = WorkbenchControlMetrics.redesignControlBorderWidth
        borderLayer.backgroundColor = nil
        borderLayer.actions = Self.disabledLayerActions
        borderLayer.isHidden = true
        layer?.addSublayer(borderLayer)
        applyBorderAppearance()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyBorderAppearance()
    }

    private func applyBorderAppearance() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            borderLayer.borderColor = WorkbenchRedesignColors.NS.borderControl.cgColor
        }
    }

    func syncOutlineFrame() {
        guard let outlineRect = coordinator?.tableOutlineFrameInContainer(),
              outlineRect.width > 1,
              outlineRect.height > 1
        else {
            if !borderLayer.isHidden {
                borderLayer.isHidden = true
                lastOutlineRect = .null
            }
            return
        }
        if borderLayer.isHidden {
            borderLayer.isHidden = false
        }
        if lastOutlineRect != outlineRect {
            lastOutlineRect = outlineRect
            borderLayer.frame = outlineRect
        }
    }
}

final class SubtitleTableScrollbarOverlayView: TableScrollbarOverlayView {
    weak var scrollView: NSScrollView? {
        didSet {
            isPresented = scrollView != nil
            scrollbarMetricsDidChange()
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        bindScrollView { [weak self] in
            self?.scrollView
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func scrollMetricsDidChange() {
        scrollbarMetricsDidChange()
    }
}

// MARK: - Virtual document view

final class SubtitleVirtualTableDocumentView: NSView, PointerShapeProviding {
    weak var coordinator: SubtitleTableView.Coordinator?
    private var hoverTracking: NSTrackingArea?

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layerContentsPlacement = .topLeft
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTracking {
            removeTrackingArea(hoverTracking)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self
        )
        addTrackingArea(area)
        hoverTracking = area
    }

    override func resetCursorRects() {
        addCursorRect(visibleRect, cursor: AppPointerShape.rectCursor(for: window))
    }

    override func cursorUpdate(with event: NSEvent) {
        AppPointerShape.restate(in: window)
    }

    func pointerShape(atWindowPoint point: CGPoint) -> PointerShape {
        coordinator?.pointerShape(atWindowPoint: point) ?? .arrow
    }

    override func mouseMoved(with event: NSEvent) {
        guard window != nil,
              !PointerHoverScrollState.shared.isHoverSuppressed
        else {
            return
        }
        coordinator?.handleMouseHover(windowPoint: event.locationInWindow)
    }

    // Entering and leaving are not movement: AppKit synthesizes both for a
    // pointer that stayed put while the table scrolled or reflowed under it.
    // A real entry is followed by a real move, which places the hover; a
    // synthesized exit leaves the pointer where it was, so the hover stays.
    override func mouseEntered(with event: NSEvent) {}

    override func mouseExited(with event: NSEvent) {
        guard let window, !PointerHoverScrollState.shared.isHoverSuppressed else {
            return
        }
        coordinator?.clearHoverUnlessPointerInside(
            windowPoint: window.mouseLocationOutsideOfEventStream
        )
    }

    override func mouseDown(with event: NSEvent) {
        if coordinator?.handleMouseDown(
            windowPoint: event.locationInWindow,
            isShiftPressed: event.modifierFlags.contains(.shift),
            clickCount: event.clickCount
        ) == true {
            return
        }
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        if coordinator?.handleMouseDragged(windowPoint: event.locationInWindow) == true {
            return
        }
        super.mouseDragged(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        if coordinator?.handleMouseUp(windowPoint: event.locationInWindow) == true {
            return
        }
        super.mouseUp(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        if coordinator?.handleRightMouseDown(windowPoint: event.locationInWindow) == true {
            return
        }
        super.rightMouseDown(with: event)
    }

    override func otherMouseDown(with event: NSEvent) {
        if coordinator?.isPointerFrozen != true {
            coordinator?.clearHover()
            coordinator?.headerView?.clearHoverState()
        }
        super.otherMouseDown(with: event)
    }

    override func draw(_ dirtyRect: NSRect) {
        let label = coordinator?.diagnosticWindowLabel ?? "main"
        DebugInteractionLatencyProbe.measureTableDraw(window: label, isBodyPass: true) {
            super.draw(dirtyRect)
            coordinator?.drawRows(in: dirtyRect)
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

// MARK: - Page scroll geometry & external detail chrome alignment

typealias SubtitleTableTextCopyRowLoader = @MainActor (Range<Int>) async -> [SubtitleTableRow]?

struct SubtitleTablePageScrollGeometry: Equatable {
    let scrollableHeaderHeight: CGFloat
    let pinnedHeaderHeight: CGFloat
    let tableHeaderHeight: CGFloat
    let bottomInset: CGFloat

    var rowsOriginY: CGFloat {
        scrollableHeaderHeight + pinnedHeaderHeight + tableHeaderHeight
    }

    func scrollableHeaderOriginY(scrollOffset: CGFloat) -> CGFloat {
        -max(0, scrollOffset)
    }

    func pinnedHeaderOriginY(scrollOffset: CGFloat) -> CGFloat {
        max(0, scrollableHeaderHeight - max(0, scrollOffset))
    }

    func tableBodyVisibleRect(
        scrollOffset: CGFloat,
        viewportSize: CGSize
    ) -> CGRect {
        let bodyOrigin = max(0, scrollOffset)
            + pinnedHeaderOriginY(scrollOffset: scrollOffset)
            + pinnedHeaderHeight
            + tableHeaderHeight
        return CGRect(
            x: 0,
            y: bodyOrigin,
            width: max(0, viewportSize.width),
            height: max(
                0,
                viewportSize.height
                    - pinnedHeaderOriginY(scrollOffset: scrollOffset)
                    - pinnedHeaderHeight
                    - tableHeaderHeight
            )
        )
    }

    func documentHeight(rowsHeight: CGFloat, viewportHeight: CGFloat) -> CGFloat {
        max(1, viewportHeight, rowsOriginY + max(0, rowsHeight) + bottomInset)
    }

    func scrollOffsetForRow(localRowY: CGFloat, maximumOffset: CGFloat) -> CGFloat {
        min(
            max(0, maximumOffset),
            max(0, scrollableHeaderHeight + max(0, localRowY))
        )
    }
}

extension SubtitleTableView.Coordinator {
    var pageScrollGeometry: SubtitleTablePageScrollGeometry? {
        guard usesExternalPageChrome,
              let metrics = pageScrollbar?.externalChromeMetrics
        else {
            return nil
        }
        return SubtitleTablePageScrollGeometry(
            scrollableHeaderHeight: metrics.scrollableHeaderHeight,
            pinnedHeaderHeight: metrics.pinnedHeaderHeight,
            tableHeaderHeight: currentHeaderHeight,
            bottomInset: metrics.bottomInset
        )
    }

    var rowsOriginY: CGFloat {
        pageScrollGeometry?.rowsOriginY ?? 0
    }

    func captureDynamicScrollAnchorForChromeChange() -> DynamicScrollAnchor? {
        guard usesExternalPageChrome,
              let scrollView,
              scrollView.contentView.bounds.minY > 0.5
        else {
            return nil
        }
        return captureDynamicScrollAnchor()
    }

    func handleExternalChromeMetricsChanged(
        preserving preservedAnchor: DynamicScrollAnchor? = nil
    ) {
        guard usesExternalPageChrome else { return }
        resizeDocument(preserving: preservedAnchor)
        layoutPageChrome()
    }

    func layoutPageChrome() {
        guard usesExternalPageChrome,
              let container,
              let scrollView,
              let headerView
        else {
            outlineOverlayView?.syncOutlineFrame()
            return
        }
        let scrollOffset = scrollView.contentView.bounds.minY
        pageScrollbar?.syncDetailChromeScrollOffset(scrollOffset)
        guard let geometry = pageScrollGeometry else {
            headerView.isHidden = true
            outlineOverlayView?.syncOutlineFrame()
            return
        }
        let headerY = geometry.pinnedHeaderOriginY(scrollOffset: scrollOffset)
            + geometry.pinnedHeaderHeight
        headerView.isHidden = !showsHeader
        let nextFrame = CGRect(
            x: 0,
            y: headerY,
            width: max(0, container.bounds.width),
            height: currentHeaderHeight
        )
        if headerView.frame != nextFrame {
            headerView.frame = nextFrame
        }
        outlineOverlayView?.syncOutlineFrame()
    }

    func refreshPageScrollPresentation() {
        layoutPageChrome()
        pageScrollbar?.metricsDidChange()
        invalidateVisibleDocument()
    }

    func tableOutlineFrameInContainer() -> CGRect? {
        guard showsHeader,
              rowCount > 0,
              let container,
              let headerView,
              !headerView.isHidden,
              let scrollView,
              let documentView
        else {
            return nil
        }
        let headerFrame = container.convert(headerView.bounds, from: headerView)
        let scrollFrame = container.convert(scrollView.bounds, from: scrollView)
        let rowsBottomInDocument = rowsOriginY + rowHeightCache.totalHeight
        let rowsBottomInContainer = container.convert(
            CGPoint(x: 0, y: rowsBottomInDocument),
            from: documentView
        ).y
        let minY = headerFrame.minY
        let maxY = min(
            scrollFrame.maxY,
            max(headerFrame.maxY, rowsBottomInContainer)
        )
        guard maxY > minY, headerFrame.width > 0 else {
            return nil
        }
        let rawRect = CGRect(
            x: headerFrame.minX,
            y: minY,
            width: headerFrame.width,
            height: maxY - minY
        )
        let clipped = rawRect.intersection(container.bounds)
        return clipped.isNull || clipped.width <= 0 || clipped.height <= 0 ? nil : clipped
    }
}
