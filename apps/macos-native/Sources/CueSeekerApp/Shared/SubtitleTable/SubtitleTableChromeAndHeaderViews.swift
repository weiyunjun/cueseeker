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

// MARK: - Virtual document & reusable row views

enum SubtitleTableTextSelectionRowProjection: Equatable {
    case none
    case full
    case bounded(SubtitleTableTextPosition, SubtitleTableTextPosition)
    case from(SubtitleTableTextPosition)
    case through(SubtitleTableTextPosition)
}

final class SubtitleTableScrollView: NSScrollView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        applyBottomCornerClipping()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layout() {
        super.layout()
        applyBottomCornerClipping()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        applyBottomCornerClipping()
    }

    private func applyBottomCornerClipping() {
        guard let layer else { return }
        layer.masksToBounds = true
        layer.cornerRadius = WorkbenchControlMetrics.redesignCornerRadius
        layer.cornerCurve = .continuous
        layer.maskedCorners = SubtitleTableRowView.bottomCornerMask(for: layer)
    }
}

final class SubtitleTableRowView: NSView {
    enum BackgroundKind: Equatable {
        case normal
        case hover
        case selected
    }

    enum ActionButtonState: Equatable {
        case hidden
        case normal
        case hoveredOrOpen
        case pressed
    }

    struct ContentState: Equatable {
        let rowIndex: Int
        let rowDigest: SubtitleTableRowMeasurementDigest?
        let layoutKey: SubtitleTableRowMeasurementLayoutKey
        let showsCueGroup: Bool
        let isEnabled: Bool
        let displayIndex: Int?
        let showsCheckbox: Bool
        let isSelected: Bool
        let isCuesHovered: Bool
        let isCueStateHovered: Bool
        let actionButtonState: ActionButtonState
        let accessibilityFocusedSlot: SubtitleTableAccessibilitySlot?
        let textSelectionProjection: SubtitleTableTextSelectionRowProjection
    }

    private static let disabledLayerActions: [String: CAAction] = [
        "position": NSNull(),
        "bounds": NSNull(),
        "frame": NSNull(),
        "hidden": NSNull(),
        "backgroundColor": NSNull(),
        "cornerRadius": NSNull(),
        "maskedCorners": NSNull(),
        "masksToBounds": NSNull(),
    ]

    weak var coordinator: SubtitleTableView.Coordinator?
    private let dividerLayer = CALayer()
    private(set) var rowIndex: Int = -1
    private var backgroundKind: BackgroundKind = .normal
    private var isLastRow = false
    private(set) var contentState: ContentState?

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { !isLastRow }

    static func bottomCornerMask(for layer: CALayer) -> CACornerMask {
        layer.contentsAreFlipped()
            ? [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            : [.layerMinXMinYCorner, .layerMaxXMinYCorner]
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layerContentsPlacement = .topLeft
        layer?.actions = Self.disabledLayerActions
        dividerLayer.actions = Self.disabledLayerActions
        layer?.addSublayer(dividerLayer)
        applyAppearanceColors()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func layout() {
        super.layout()
        updateDividerFrame()
        applyBottomCorners()
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        applyBottomCorners()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        applyAppearanceColors()
        applyBottomCorners()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyAppearanceColors()
        needsDisplay = true
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        rowIndex = -1
        contentState = nil
        isHidden = true
    }

    func apply(
        frame nextFrame: CGRect,
        backgroundKind nextBackgroundKind: BackgroundKind,
        isLastRow nextIsLastRow: Bool,
        contentState nextContentState: ContentState,
        forceRedraw: Bool = false
    ) {
        let sizeChanged = abs(frame.size.width - nextFrame.size.width) > 0.001
            || abs(frame.size.height - nextFrame.size.height) > 0.001
        if frame != nextFrame {
            frame = nextFrame
            updateDividerFrame()
        }
        rowIndex = nextContentState.rowIndex

        if backgroundKind != nextBackgroundKind {
            backgroundKind = nextBackgroundKind
            applyAppearanceColors()
        }
        if isLastRow != nextIsLastRow {
            isLastRow = nextIsLastRow
            dividerLayer.isHidden = nextIsLastRow
            applyBottomCorners()
        }

        let contentChanged = forceRedraw || sizeChanged || contentState != nextContentState
        if contentChanged {
            contentState = nextContentState
            needsDisplay = true
        }
        if isHidden {
            isHidden = false
            applyBottomCorners()
        }
    }

    private func updateDividerFrame() {
        let nextFrame = CGRect(
            x: 0,
            y: max(0, bounds.height - 1),
            width: bounds.width,
            height: 1
        )
        if dividerLayer.frame != nextFrame {
            dividerLayer.frame = nextFrame
        }
    }

    private func applyBottomCorners() {
        guard let layer else { return }
        if isLastRow {
            layer.cornerRadius = WorkbenchControlMetrics.redesignCornerRadius
            layer.cornerCurve = .continuous
            layer.maskedCorners = Self.bottomCornerMask(for: layer)
            layer.masksToBounds = true
        } else {
            if layer.cornerRadius != 0 {
                layer.cornerRadius = 0
            }
            if layer.masksToBounds {
                layer.masksToBounds = false
            }
        }
    }

    private func applyAppearanceColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let backgroundColor: NSColor = switch backgroundKind {
            case .normal:
                WorkbenchRedesignColors.NS.bgSurface
            case .hover:
                WorkbenchRedesignColors.NS.tableRowHover
            case .selected:
                WorkbenchRedesignColors.NS.tableRowSelected
            }
            layer?.backgroundColor = backgroundColor.cgColor
            dividerLayer.backgroundColor = WorkbenchRedesignColors.NS.borderDivider.cgColor
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard rowIndex >= 0, let coordinator else { return }
        let label = coordinator.diagnosticWindowLabel
        DebugInteractionLatencyProbe.measureTableDraw(window: label, isBodyPass: true) {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                NSGraphicsContext.saveGraphicsState()
                coordinator.drawMountedRow(rowIndex, in: bounds, dirtyRect: dirtyRect)
                NSGraphicsContext.restoreGraphicsState()
            }
            DebugInteractionLatencyProbe.recordTableRowsDrawn(window: label, count: 1)
        }
    }
}

final class SubtitleVirtualTableDocumentView: NSView, PointerShapeProviding {
    private static let maxReusablePoolCount = 16

    weak var coordinator: SubtitleTableView.Coordinator?
    private var mountedRowViews: [Int: SubtitleTableRowView] = [:]
    private var reusableRowViews: [SubtitleTableRowView] = []
    private(set) var mountedRowRange: Range<Int>?

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        AppPointerShape.syncPointerShapeTarget(self)
    }

    override func cursorUpdate(with event: NSEvent) {
        AppPointerShape.restate(in: window)
    }

    func pointerShape(atWindowPoint point: CGPoint) -> PointerShape {
        coordinator?.pointerShape(atWindowPoint: point) ?? .arrow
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

    var mountedRowIndices: [Int] {
        Array(mountedRowViews.keys)
    }

    func mountedRowView(for row: Int) -> SubtitleTableRowView? {
        mountedRowViews[row]
    }

    func dequeueOrMountedRowView(for row: Int) -> SubtitleTableRowView {
        if let existing = mountedRowViews[row] {
            return existing
        }
        let view: SubtitleTableRowView
        if let recycled = reusableRowViews.popLast() {
            view = recycled
        } else {
            view = SubtitleTableRowView()
            addSubview(view)
        }
        view.coordinator = coordinator
        mountedRowViews[row] = view
        return view
    }

    func recycleRowsOutside(_ range: Range<Int>?) {
        mountedRowRange = range
        guard !mountedRowViews.isEmpty else { return }
        var rowsToRecycle: [Int] = []
        for row in mountedRowViews.keys {
            if let range, range.contains(row) {
                continue
            }
            rowsToRecycle.append(row)
        }
        for row in rowsToRecycle {
            guard let view = mountedRowViews.removeValue(forKey: row) else { continue }
            view.prepareForReuse()
            if reusableRowViews.count < Self.maxReusablePoolCount {
                reusableRowViews.append(view)
            } else {
                view.removeFromSuperview()
            }
        }
    }

    func unmountAllRowViews() {
        recycleRowsOutside(nil)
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
        syncMountedRows(forceReconfigure: false)
        pageScrollbar?.metricsDidChange()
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
