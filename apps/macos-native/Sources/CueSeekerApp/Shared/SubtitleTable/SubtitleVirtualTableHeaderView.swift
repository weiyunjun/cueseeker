import AppKit
import CueSeekerCore
import SwiftUI

final class SubtitleVirtualTableHeaderView: NSView, PointerShapeProviding {
    weak var coordinator: SubtitleTableView.Coordinator?

    private let textLayout = SubtitleTextLayout(maximumNumberOfLines: 1)
    private var lastHeaderLayout: SubtitleTableColumnLayout?

    private var hasActiveIndexCheckboxPress = false
    private var isSelectModeHeaderPressed = false
    private var displayTitleTooltipTargetID = UUID()
    private var isDisplayTitleTooltipHovered = false
    var hasActivePress: Bool {
        hasActiveIndexCheckboxPress || isSelectModeHeaderPressed
    }
    var hasActiveDisplayTitleTooltip: Bool {
        isDisplayTitleTooltipHovered
    }
    var hasActiveHover: Bool {
        isHeaderHovered || isDisplayTitleTooltipHovered
    }
    private var isHeaderHovered = false {
        didSet {
            guard isHeaderHovered != oldValue else { return }
            needsDisplay = true
        }
    }

    override var isFlipped: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func resetCursorRects() {
        addCursorRect(visibleRect, cursor: AppPointerShape.rectCursor(for: window))
    }

    override func cursorUpdate(with event: NSEvent) {
        AppPointerShape.restate(in: window)
    }

    func pointerShape(atWindowPoint point: CGPoint) -> PointerShape {
        coordinator?.headerPointerShape(atWindowPoint: point) ?? .arrow
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        // Columns shift left with the table's horizontal offset; without this
        // they would draw over the page padding and the vertical Scrollbar.
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layerContentsPlacement = .topLeft
        layer?.masksToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            hideDisplayTitleTooltip()
        }
    }

    override func viewDidHide() {
        super.viewDidHide()
        hideDisplayTitleTooltip()
    }

    override func mouseDown(with event: NSEvent) {
        hideDisplayTitleTooltip()
        // The action belongs to the release, the same commitment every other
        // control in the App makes.
        let localPoint = convert(event.locationInWindow, from: nil)
        if coordinator?.isPointerFrozen != true,
           coordinator?.isPointOccluded(event.locationInWindow) != true,
           coordinator?.canToggleSelectionForRendering() == true,
           let checkboxHit = interactiveCheckboxHitRectInHeader,
           checkboxHit.contains(localPoint)
        {
            hasActiveIndexCheckboxPress = true
            updateHoverState(windowLocation: event.locationInWindow)
            needsDisplay = true
            return
        }
        if coordinator?.acceptsSelectModeHeaderClick == true {
            isSelectModeHeaderPressed = true
            updateHoverState(windowLocation: event.locationInWindow)
            return
        }
        if coordinator?.handleHeaderMouseDown(
            windowPoint: event.locationInWindow,
            clickCount: event.clickCount
        ) == true {
            return
        }
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard hasActiveIndexCheckboxPress || isSelectModeHeaderPressed else {
            super.mouseDragged(with: event)
            return
        }
        updateHoverState(windowLocation: event.locationInWindow)
    }

    override func mouseUp(with event: NSEvent) {
        if hasActiveIndexCheckboxPress {
            hasActiveIndexCheckboxPress = false
            let localPoint = convert(event.locationInWindow, from: nil)
            let checkboxHit = indexCheckboxHitRect(in: currentHeaderLayout())
            let isInside = bounds.contains(localPoint)
                && checkboxHit.contains(localPoint)
                && coordinator?.isPointOccluded(event.locationInWindow) != true
            if coordinator?.canToggleSelectionForRendering() == true, isInside {
                coordinator?.toggleAllRowSelection()
            }
            refreshHoverFromWindow()
            needsDisplay = true
            return
        }
        guard isSelectModeHeaderPressed else {
            super.mouseUp(with: event)
            return
        }
        isSelectModeHeaderPressed = false
        let localPoint = convert(event.locationInWindow, from: nil)
        let isInside = bounds.contains(localPoint)
            && coordinator?.isPointOccluded(event.locationInWindow) != true
        if coordinator?.acceptsSelectModeHeaderClick == true, isInside {
            coordinator?.toggleAllRowSelection()
        }
        refreshHoverFromWindow()
    }

    override func rightMouseDown(with event: NSEvent) {
        clearHoverState()
        coordinator?.clearHover()
        super.rightMouseDown(with: event)
    }

    override func otherMouseDown(with event: NSEvent) {
        clearHoverState()
        coordinator?.clearHover()
        super.otherMouseDown(with: event)
    }

    func hideDisplayTitleTooltip(allowSkipWindow: Bool = false) {
        guard isDisplayTitleTooltipHovered else { return }
        isDisplayTitleTooltipHovered = false
        TooltipCenter.shared.hoverEnded(
            targetID: displayTitleTooltipTargetID,
            surface: .main,
            allowSkipWindow: allowSkipWindow
        )
    }

    func clearHoverState(ignoringFreeze: Bool = false) {
        guard ignoringFreeze || coordinator?.isPointerFrozen != true else {
            return
        }
        isHeaderHovered = false
        hideDisplayTitleTooltip(allowSkipWindow: !ignoringFreeze)
    }

    func endActivePress(clearsHover: Bool) {
        let hadPress = hasActiveIndexCheckboxPress || isSelectModeHeaderPressed
        hasActiveIndexCheckboxPress = false
        isSelectModeHeaderPressed = false
        guard hadPress || clearsHover else {
            return
        }
        if clearsHover, coordinator?.isPointerFrozen != true {
            isHeaderHovered = false
            hideDisplayTitleTooltip()
        }
        needsDisplay = true
    }

    func refreshHoverFromWindow() {
        guard window?.isWindowChromeDragging != true else { return }
        guard !AppCursorVisibility.isCursorHidden,
              let window,
              !PointerHoverScrollState.shared.isHoverSuppressed(in: window),
              PointerHoverSession.isTopmostWindowOwner(window)
        else {
            clearHoverState()
            return
        }
        updateHoverState(windowLocation: window.mouseLocationOutsideOfEventStream)
    }

    func updateHoverState(windowLocation: CGPoint? = nil) {
        guard window?.isWindowChromeDragging != true else {
            return
        }
        guard !isHiddenOrHasHiddenAncestor,
              (window != nil || windowLocation != nil),
              coordinator?.isCoveredByHigherLayer != true
        else {
            clearHoverState(ignoringFreeze: true)
            return
        }
        // A frozen header keeps the state it had: it neither follows the
        // pointer nor drops what was lit when the freeze began.
        guard coordinator?.isPointerFrozen != true else {
            return
        }
        let pressState = window.flatMap { PointerHoverSession.pressState(in: $0) }
        if pressState?.blocksAllHover == true
            || coordinator?.isDraggingFlowTextSelection == true
            || (!hasActivePress
                && (pressState?.blocksExternalSurfaceHover == true
                    || coordinator?.pendingRowSelectionTarget != nil))
        {
            clearHoverState()
            return
        }
        if !hasActivePress, coordinator?.hasArmedOrActiveTextDrag == true {
            return
        }
        if windowLocation == nil {
            if AppCursorVisibility.isCursorHidden {
                clearHoverState()
                return
            }
            guard !PointerHoverScrollState.shared.isHoverSuppressed(in: window) else {
                return
            }
        }
        guard let mouseLoc = windowLocation ?? window?.mouseLocationOutsideOfEventStream else {
            clearHoverState()
            return
        }
        let localLoc = convert(mouseLoc, from: nil)
        let visibleBounds = bounds.intersection(visibleRect)
        let isInside = !visibleBounds.isEmpty && visibleBounds.contains(localLoc)
        if !hasActivePress && !isHeaderHovered && !isDisplayTitleTooltipHovered && !isInside {
            return
        }
        if windowLocation == nil {
            guard let window, PointerHoverSession.isTopmostWindowOwner(window) else {
                clearHoverState()
                return
            }
        }
        guard coordinator?.isPointOccluded(mouseLoc) != true else {
            clearHoverState()
            return
        }
        if hasActiveIndexCheckboxPress {
            let checkboxHitRect = indexCheckboxHitRect(in: currentHeaderLayout())
            isHeaderHovered = isInside && checkboxHitRect.contains(localLoc)
        } else {
            isHeaderHovered = isInside
        }
        syncDisplayTitleTooltip(
            localLocation: localLoc,
            visibleBounds: visibleBounds,
            isInside: isInside
        )
    }

    private func syncDisplayTitleTooltip(
        localLocation: CGPoint,
        visibleBounds: CGRect,
        isInside: Bool
    ) {
        guard isInside,
              let coordinator,
              coordinator.isEnabled,
              !coordinator.isSelectionMode,
              !coordinator.isMenuOpen,
              !coordinator.isPointerFrozen,
              !coordinator.isCoveredByHigherLayer,
              !hasActivePress,
              !coordinator.hasArmedOrActiveTextDrag,
              !coordinator.isDraggingFlowTextSelection,
              coordinator.pendingRowSelectionTarget == nil,
              coordinator.columns.showsDisplayTitleColumn,
              let window,
              !PointerHoverSession.hasActivePress(in: window)
        else {
            let allowSkip = isInside == false && coordinator?.isSelectionMode != true
            hideDisplayTitleTooltip(allowSkipWindow: allowSkip)
            return
        }
        guard let textRect = coordinator.headerTextFragments()
            .first(where: { $0.columnID == "display" })?
            .fragment.unionUsedRect
        else {
            hideDisplayTitleTooltip(allowSkipWindow: true)
            return
        }
        let visibleTextRect = textRect.intersection(visibleBounds)
        guard !visibleTextRect.isNull,
              visibleTextRect.width > 0,
              visibleTextRect.height > 0,
              visibleTextRect.contains(localLocation)
        else {
            hideDisplayTitleTooltip(allowSkipWindow: true)
            return
        }
        guard let anchor = coordinator.tooltipAnchorRect(
            for: convert(visibleTextRect, to: nil),
            in: window
        ) else {
            hideDisplayTitleTooltip()
            return
        }
        let content = TooltipContent.standard(
            label: L("tooltip.table.header.display_title"),
            shortcut: .none
        )
        if isDisplayTitleTooltipHovered,
           TooltipCenter.shared.hoveredTarget(for: .main)?.targetID == displayTitleTooltipTargetID
        {
            TooltipCenter.shared.updateAnchor(
                targetID: displayTitleTooltipTargetID,
                surface: .main,
                anchorRect: anchor,
                content: content
            )
        } else {
            isDisplayTitleTooltipHovered = true
            TooltipCenter.shared.hoverBegan(
                targetID: displayTitleTooltipTargetID,
                surface: .main,
                scenarioID: "table.header.display_title",
                anchorRect: anchor,
                content: content
            )
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let label = coordinator?.diagnosticWindowLabel ?? "main"
        DebugInteractionLatencyProbe.measureTableDraw(window: label, isBodyPass: false) {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                super.draw(dirtyRect)

                NSGraphicsContext.saveGraphicsState()
                let clippedDirtyRect = dirtyRect.intersection(bounds)
                WorkbenchRedesignColors.NS.bgSurface.setFill()
                clippedDirtyRect.fill()
                let radius = WorkbenchControlMetrics.redesignCornerRadius
                NSBezierPath(
                    roundedRect: CGRect(
                        x: bounds.minX,
                        y: bounds.minY,
                        width: bounds.width,
                        height: bounds.height + radius
                    ),
                    xRadius: radius,
                    yRadius: radius
                ).addClip()
                if isHeaderHovered {
                    WorkbenchRedesignColors.NS.tableRowHover.setFill()
                    clippedDirtyRect.fill()
                }
                coordinator?.drawHeaderTextSelectionBackground(in: dirtyRect)
                drawColumnTitles(in: dirtyRect)
                WorkbenchRedesignColors.NS.borderDivider.setStroke()
                let path = NSBezierPath()
                path.move(to: NSPoint(x: bounds.minX, y: bounds.maxY - 0.5))
                path.line(to: NSPoint(x: bounds.maxX, y: bounds.maxY - 0.5))
                path.lineWidth = 1
                path.stroke()
                NSGraphicsContext.restoreGraphicsState()
            }
        }
    }

    private func drawColumnTitles(in dirtyRect: NSRect) {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let layout = currentHeaderLayout()
        let isEnabled = coordinator?.isEnabled ?? true
        if showsSelectionHeaderCheckbox, let coordinator {
            let checkboxRect = Self.indexCheckboxRect(in: layout)
            if checkboxRect.insetBy(dx: -6, dy: -6).intersects(dirtyRect) {
                WorkbenchCheckboxDrawing.draw(
                    state: coordinator.selection.headerState,
                    isEnabled: coordinator.canToggleSelectionForRendering(),
                    in: checkboxRect,
                    isFocused: coordinator.isHeaderCheckboxAccessibilityFocused
                )
            }
        } else if !showsSelectionHeaderCheckbox, layout.indexRect.intersects(dirtyRect) {
            drawHeaderTitle(
                "#",
                in: layout.indexRect,
                isEnabled: isEnabled,
                alignment: .center
            )
        }
        guard let coordinator else { return }
        for columnID in coordinator.visibleTextColumnOrder() {
            guard let cellRect = layout.rect(for: columnID),
                  cellRect.intersects(dirtyRect)
            else {
                continue
            }
            drawHeaderTitle(
                coordinator.headerTitle(for: columnID),
                in: cellRect,
                isEnabled: isEnabled,
                alignment: .left
            )
        }
    }

    private func drawHeaderTitle(
        _ title: String,
        in cellRect: CGRect,
        isEnabled: Bool,
        alignment: NSTextAlignment
    ) {
        guard !title.isEmpty, cellRect.width > 0, cellRect.height > 0 else { return }
        let origin = textLayout.headerOrigin(
            title: title,
            in: cellRect,
            isEnabled: isEnabled,
            alignment: alignment
        )
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath.clip(cellRect)
        textLayout.draw(at: origin)
        NSGraphicsContext.restoreGraphicsState()
    }

    override func layout() {
        super.layout()
        let layout = currentHeaderLayout()
        guard layout != lastHeaderLayout else { return }
        lastHeaderLayout = layout
        updateHoverState()
        needsDisplay = true
    }

    func refreshHeaderHosts() {
        updateHoverState()
        lastHeaderLayout = currentHeaderLayout()
        needsDisplay = true
    }

    func refreshHeaderFramesForHorizontalScroll() {
        lastHeaderLayout = currentHeaderLayout()
        needsDisplay = true
    }

    func invalidateHeaderTextSelection() {
        needsDisplay = true
    }

    private var showsSelectionHeaderCheckbox: Bool {
        coordinator?.isSelectionMode == true
            || ((isHeaderHovered || coordinator?.isHeaderCheckboxAccessibilityFocused == true)
                && coordinator?.canToggleSelectionForRendering() == true)
    }

    static func indexCheckboxRect(in layout: SubtitleTableColumnLayout) -> CGRect {
        let size = SubtitleTableMetrics.checkboxSize
        return CGRect(
            x: layout.indexRect.minX + (layout.indexRect.width - size) / 2,
            y: layout.indexRect.minY + (layout.indexRect.height - size) / 2,
            width: size,
            height: size
        )
    }

    private func indexCheckboxHitRect(in layout: SubtitleTableColumnLayout) -> CGRect {
        coordinator?.isSelectionMode == true
            ? layout.indexRect
            : Self.indexCheckboxRect(in: layout)
    }

    var interactiveCheckboxHitRectInHeader: CGRect? {
        guard showsSelectionHeaderCheckbox || hasActiveIndexCheckboxPress else {
            return nil
        }
        return indexCheckboxHitRect(in: currentHeaderLayout())
    }

    private func currentHeaderLayout() -> SubtitleTableColumnLayout {
        let M = SubtitleTableMetrics.self
        return coordinator?.headerColumnLayoutForRendering(
            viewportWidth: bounds.width,
            height: bounds.height
        ) ?? SubtitleTableColumnLayout.resolve(
            contentWidth: bounds.width,
            height: bounds.height,
            showsDateAddedColumn: false,
            showsDisplayTitleColumn: false,
            showsTimeColumn: false,
            showsLanguageColumn: false,
            cuesMinimumWidth: max(0, bounds.width - M.indexColumnWidth)
        )
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}
