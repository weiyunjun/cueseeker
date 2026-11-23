import AppKit
import CueSeekerCore
import SwiftUI

// MARK: - Container, outline, scrollbar and virtual document views

final class SubtitleTableContainerView: NSView {
    var onLayout: (() -> Void)?
    var onWindowChange: (() -> Void)?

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
            layer.backgroundColor = WorkbenchRedesignColors.NS.bgSurface.cgColor
        }
    }
}

final class SubtitleTableOutlineOverlayView: NSView {
    weak var coordinator: SubtitleTableView.Coordinator?

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            super.draw(dirtyRect)
            guard let outlineRect = coordinator?.tableOutlineFrameInContainer(),
                  outlineRect.width > 1,
                  outlineRect.height > 1
            else {
                return
            }
            let radius = WorkbenchControlMetrics.redesignCornerRadius
            let borderWidth = WorkbenchControlMetrics.redesignControlBorderWidth

            let cornerMaskPath = NSBezierPath(rect: outlineRect)
            cornerMaskPath.append(
                NSBezierPath(
                    roundedRect: outlineRect,
                    xRadius: radius,
                    yRadius: radius
                )
            )
            cornerMaskPath.windingRule = .evenOdd
            WorkbenchRedesignColors.NS.bgSurface.setFill()
            cornerMaskPath.fill()

            let strokeRect = outlineRect.insetBy(
                dx: borderWidth / 2,
                dy: borderWidth / 2
            )
            let insetRadius = max(0, radius - borderWidth / 2)
            let borderPath = NSBezierPath(
                roundedRect: strokeRect,
                xRadius: insetRadius,
                yRadius: insetRadius
            )
            borderPath.lineWidth = borderWidth
            WorkbenchRedesignColors.NS.borderControl.setStroke()
            borderPath.stroke()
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
        super.draw(dirtyRect)
        coordinator?.drawRows(in: dirtyRect)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}
