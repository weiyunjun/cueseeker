import AppKit
import CueSeekerCore
import SwiftUI

final class SubtitleVirtualTableHeaderView: NSView, PointerShapeProviding {
    weak var coordinator: SubtitleTableView.Coordinator?

    private var indexHeaderHost: SubtitleTablePageChromeHostingView?
    private let textLayout = SubtitleTextLayout(maximumNumberOfLines: 1)
    private var lastHeaderLayout: SubtitleTableColumnLayout?

    private var hoverTracking: NSTrackingArea?
    private var hasActiveIndexCheckboxPress = false
    private var isSelectModeHeaderPressed = false
    var hasActivePress: Bool {
        hasActiveIndexCheckboxPress || isSelectModeHeaderPressed
    }
    private var isHeaderHovered = false {
        didSet {
            guard isHeaderHovered != oldValue else { return }
            refreshIndexHeaderHost()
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
        layer?.masksToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTracking {
            removeTrackingArea(hoverTracking)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self
        )
        addTrackingArea(area)
        hoverTracking = area
        updateHoverState()
    }

    /// In Select mode the header is one big select-all target, so everything
    /// but the Checkbox itself routes here; the Checkbox keeps its own click,
    /// hover and focus handling.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        guard let hit,
              coordinator?.acceptsSelectModeHeaderClick == true
        else {
            return hit
        }
        if let checkboxHost = indexHeaderHost,
           !checkboxHost.isHidden,
           hit === checkboxHost || hit.isDescendant(of: checkboxHost) {
            return hit
        }
        return self
    }

    override func mouseDown(with event: NSEvent) {
        // The action belongs to the release, the same commitment every other
        // control in the App makes.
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
        guard isSelectModeHeaderPressed else {
            super.mouseDragged(with: event)
            return
        }
        updateHoverState(windowLocation: event.locationInWindow)
    }

    override func mouseUp(with event: NSEvent) {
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

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        guard window != nil,
              !PointerHoverScrollState.shared.isHoverSuppressed
        else {
            return
        }
        updateHoverState(windowLocation: event.locationInWindow)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        guard window?.inLiveResize != true,
              !PointerHoverScrollState.shared.isHoverSuppressed
        else {
            return
        }
        if let window,
           window.windowNumber > 0,
           !PointerHoverSession.isTopmostWindowOwner(window) {
            clearHoverState()
            return
        }
        updateHoverState(windowLocation: event.locationInWindow)
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        guard window != nil,
              !PointerHoverScrollState.shared.isHoverSuppressed
        else {
            return
        }
        updateHoverState(windowLocation: event.locationInWindow)
    }

    func clearHoverState(ignoringFreeze: Bool = false) {
        guard ignoringFreeze || coordinator?.isPointerFrozen != true else {
            return
        }
        isHeaderHovered = false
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
        }
        refreshIndexHeaderHost()
    }

    private func handleIndexCheckboxPressChange(_ isPressed: Bool) {
        if isPressed {
            hasActiveIndexCheckboxPress = true
            if coordinator?.isPointerFrozen != true,
               coordinator?.isCoveredByHigherLayer != true,
               !PointerHoverScrollState.shared.isHoverBlocked,
               window.flatMap({ PointerHoverSession.pressState(in: $0)?.blocksAllHover }) != true
            {
                isHeaderHovered = true
            }
            return
        }
        guard hasActiveIndexCheckboxPress,
              window.map({ PointerHoverSession.hasActivePrimaryButtonPress(in: $0) }) == true
        else {
            return
        }
        if coordinator?.isPointerFrozen != true {
            isHeaderHovered = false
        }
    }

    func refreshHoverFromWindow() {
        guard window?.inLiveResize != true else { return }
        guard !AppCursorVisibility.isCursorHidden,
              !PointerHoverScrollState.shared.isHoverSuppressed,
              let window,
              PointerHoverSession.isTopmostWindowOwner(window)
        else {
            clearHoverState()
            return
        }
        updateHoverState(windowLocation: window.mouseLocationOutsideOfEventStream)
    }

    private func updateHoverState(windowLocation: CGPoint? = nil) {
        guard window?.inLiveResize != true else {
            return
        }
        guard (window != nil || windowLocation != nil),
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
            guard !PointerHoverScrollState.shared.isHoverSuppressed else {
                return
            }
        }
        guard let mouseLoc = windowLocation ?? window?.mouseLocationOutsideOfEventStream else {
            clearHoverState()
            return
        }
        let localLoc = convert(mouseLoc, from: nil)
        let isInside = bounds.contains(localLoc)
        if !hasActivePress && !isHeaderHovered && !isInside {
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
    }

    override func draw(_ dirtyRect: NSRect) {
        let label = coordinator?.diagnosticWindowLabel ?? "main"
        DebugInteractionLatencyProbe.measureTableDraw(window: label, isBodyPass: false) {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                super.draw(dirtyRect)

                NSGraphicsContext.saveGraphicsState()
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
                (isHeaderHovered
                    ? WorkbenchRedesignColors.NS.tableRowHover
                    : WorkbenchRedesignColors.NS.bgSurface
                ).setFill()
                dirtyRect.intersection(bounds).fill()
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
        if !showsSelectionHeaderCheckbox, layout.indexRect.intersects(dirtyRect) {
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
        let fragment = textLayout.headerFragment(
            title: title,
            in: cellRect,
            isEnabled: isEnabled,
            alignment: alignment
        )
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath.clip(cellRect)
        textLayout.draw(at: fragment.origin)
        NSGraphicsContext.restoreGraphicsState()
    }

    override func layout() {
        super.layout()
        refreshHeaderHostsForLayoutChange()
    }

    func refreshHeaderHosts() {
        let label = coordinator?.diagnosticWindowLabel ?? "main"
        DebugInteractionLatencyProbe.measureTableChrome(window: label) {
            updateHoverState()
            syncIndexHeaderHostVisibility(for: currentHeaderLayout(), rebuildingContent: true)
        }
    }

    func refreshHeaderFramesForHorizontalScroll() {
        syncIndexHeaderHostVisibility(for: currentHeaderLayout(), rebuildingContent: false)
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

    private func refreshHeaderHostsForLayoutChange() {
        let layout = currentHeaderLayout()
        guard layout != lastHeaderLayout else { return }
        refreshHeaderHosts()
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

    private func refreshIndexHeaderHost(layout: SubtitleTableColumnLayout? = nil) {
        syncIndexHeaderHostVisibility(for: layout ?? currentHeaderLayout(), rebuildingContent: true)
    }

    private func syncIndexHeaderHostVisibility(
        for layout: SubtitleTableColumnLayout,
        rebuildingContent: Bool
    ) {
        let checkboxRect = indexCheckboxHitRect(in: layout)
        if hasActiveIndexCheckboxPress {
            indexHeaderHost?.frame = checkboxRect
            indexHeaderHost?.isHidden = false
            indexHeaderHost?.alphaValue = showsSelectionHeaderCheckbox ? 1 : 0
        } else if showsSelectionHeaderCheckbox {
            if rebuildingContent {
                updateSelectionHeaderHost(frame: checkboxRect)
            } else {
                indexHeaderHost?.frame = checkboxRect
                indexHeaderHost?.alphaValue = 1
                indexHeaderHost?.isHidden = false
            }
        } else {
            indexHeaderHost?.alphaValue = 1
            indexHeaderHost?.isHidden = true
        }
        needsDisplay = true
        lastHeaderLayout = layout
    }

    private func updateSelectionHeaderHost(frame: CGRect) {
        guard let coordinator else { return }
        let checkboxView = WorkbenchCheckboxButton(
            state: coordinator.selection.headerState,
            isEnabled: coordinator.canToggleSelectionForRendering(),
            isFocused: coordinator.isHeaderCheckboxAccessibilityFocused,
            onPressChange: { [weak self] isPressed in
                self?.handleIndexCheckboxPressChange(isPressed)
            },
            action: { [weak self] in
                self?.coordinator?.toggleAllRowSelection()
            }
        )
        let anyView = InterfaceLayerHosting.bridgedRootView(
            AnyView(checkboxView),
            layers: coordinator.interfaceLayers,
            context: coordinator.interfaceLayerContext,
            workbenchAccessibility: coordinator.workbenchAccessibility
        )

        if let host = indexHeaderHost {
            host.coordinator = coordinator
            host.rootView = anyView
            host.frame = frame
            host.alphaValue = 1
            host.isHidden = false
        } else {
            let host = SubtitleTablePageChromeHostingView(rootView: anyView)
            host.coordinator = coordinator
            host.wantsLayer = true
            host.layer?.masksToBounds = false
            addSubview(host)
            indexHeaderHost = host
            host.frame = frame
            host.alphaValue = 1
            host.isHidden = false
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}
