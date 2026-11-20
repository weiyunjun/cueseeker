import AppKit
import CueSeekerCore
import SwiftUI

// MARK: - Container and header

final class SubtitleTableContainerView: NSView {
    var onLayout: (() -> Void)?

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

final class SubtitleTablePageChromeViewportView: NSView, WorkbenchSelectableTextClipViewport {
    weak var scrollView: NSScrollView?
    weak var coordinator: SubtitleTableView.Coordinator?

    var textSelectionAssociatedScrollView: NSScrollView? {
        scrollView
    }

    func isOpaqueTextOccluder(_ subview: NSView) -> Bool {
        subview is SubtitleTablePageChromeHostingView
            || subview is SubtitleVirtualTableHeaderView
    }

    override var isFlipped: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }

    override func scrollWheel(with event: NSEvent) {
        guard coordinator?.interfaceLayers?.menuGate.bansScrolling != true else {
            return
        }
        scrollView?.scrollWheel(with: event)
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

@MainActor
private weak var activeTableFirstResponderHandoffCoordinator: SubtitleTableView.Coordinator?

@MainActor
private func claimTableFirstResponder(
    _ view: NSView,
    coordinator: SubtitleTableView.Coordinator?
) {
    let previous = activeTableFirstResponderHandoffCoordinator
    activeTableFirstResponderHandoffCoordinator = coordinator
    defer { activeTableFirstResponderHandoffCoordinator = previous }
    _ = view.window?.makeFirstResponder(view)
}

final class SubtitleTableHeaderTextOverlayView: NSView {
    weak var coordinator: SubtitleTableView.Coordinator?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func resignFirstResponder() -> Bool {
        if let coordinator, coordinator !== activeTableFirstResponderHandoffCoordinator {
            coordinator.cancelPendingTextInteraction()
        }
        return super.resignFirstResponder()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden,
              NSApp.currentEvent?.type == .leftMouseDown,
              let headerView = superview as? SubtitleVirtualTableHeaderView,
              headerView.shouldRouteTextSelectionMouseDown(
                  at: convert(point, to: headerView),
                  excluding: self
              )
        else {
            return nil
        }
        return self
    }

    override func mouseDown(with event: NSEvent) {
        if coordinator?.handleHeaderMouseDown(
            windowPoint: event.locationInWindow,
            clickCount: event.clickCount
        ) == true {
            claimTableFirstResponder(self, coordinator: coordinator)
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

    @IBAction func copy(_ sender: Any?) {
        coordinator?.copyTableTextSelection()
    }
}

final class SubtitleVirtualTableHeaderView: NSView, PointerShapeProviding {
    weak var coordinator: SubtitleTableView.Coordinator?

    private var indexHeaderHost: SubtitleTablePageChromeHostingView?
    private let textLayout = SubtitleTextLayout(maximumNumberOfLines: 1)
    private var textInteractionOverlay: SubtitleTableHeaderTextOverlayView?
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
    private var isIndexHeaderHovered = false {
        didSet {
            guard isIndexHeaderHovered != oldValue else { return }
            refreshIndexHeaderHost()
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
        if AppPointerShape.manages(window) {
            AppPointerShape.restate(in: window)
        } else {
            super.cursorUpdate(with: event)
        }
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
        guard coordinator?.acceptsSelectModeHeaderClick == true else {
            super.mouseDown(with: event)
            return
        }
        isSelectModeHeaderPressed = true
        updateHoverState(windowLocation: event.locationInWindow)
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
        guard !PointerHoverScrollState.shared.isHoverSuppressed else {
            return
        }
        if let window,
           window.windowNumber > 0,
           NSWindow.windowNumber(
               at: NSEvent.mouseLocation,
               belowWindowWithWindowNumber: 0
           ) != window.windowNumber {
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
        isIndexHeaderHovered = false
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
            isIndexHeaderHovered = false
        }
        refreshIndexHeaderHost()
    }

    private func handleIndexCheckboxPressChange(_ isPressed: Bool) {
        if isPressed {
            hasActiveIndexCheckboxPress = true
            if coordinator?.isPointerFrozen != true,
               coordinator?.isCoveredByHigherLayer != true,
               !PointerHoverScrollState.shared.isHoverBlocked,
               (NSEvent.pressedMouseButtons & ~1) == 0
            {
                isHeaderHovered = true
                isIndexHeaderHovered = true
            }
            return
        }
        guard hasActiveIndexCheckboxPress, (NSEvent.pressedMouseButtons & 1) != 0 else {
            return
        }
        if coordinator?.isPointerFrozen != true {
            isHeaderHovered = false
            isIndexHeaderHovered = false
        }
    }

    func refreshHoverFromWindow() {
        guard !AppCursorVisibility.isCursorHidden,
              !PointerHoverScrollState.shared.isHoverSuppressed,
              let window,
              NSWindow.windowNumber(
                  at: NSEvent.mouseLocation,
                  belowWindowWithWindowNumber: 0
              ) == window.windowNumber
        else {
            clearHoverState()
            return
        }
        updateHoverState(windowLocation: window.mouseLocationOutsideOfEventStream)
    }

    private func updateHoverState(windowLocation: CGPoint? = nil) {
        guard window != nil || windowLocation != nil else {
            isHeaderHovered = false
            isIndexHeaderHovered = false
            return
        }
        if coordinator?.isCoveredByHigherLayer == true {
            isHeaderHovered = false
            isIndexHeaderHovered = false
            return
        }
        // A frozen header keeps the state it had: it neither follows the
        // pointer nor drops what was lit when the freeze began.
        if coordinator?.isPointerFrozen == true {
            return
        }
        let pressedButtonsMask = Int(NSEvent.pressedMouseButtons) & 0b111
        let hasWindowPress = window.map { PointerHoverSession.hasActivePress(in: $0) } ?? false
        let blocksAllHover = (pressedButtonsMask & ~1) != 0
            || (window.flatMap { PointerHoverSession.pressState(in: $0)?.blocksAllHover } == true)
        if blocksAllHover || SubtitleTableActiveTextDragState.isDraggingSelection {
            isHeaderHovered = false
            isIndexHeaderHovered = false
            return
        }
        if !hasActivePress {
            if pressedButtonsMask != 0
                || hasWindowPress
                || coordinator?.pendingRowSelectionTarget != nil
            {
                isHeaderHovered = false
                isIndexHeaderHovered = false
                return
            }
            if coordinator?.pendingTextInteraction != nil {
                return
            }
        }
        if windowLocation == nil {
            guard !PointerHoverScrollState.shared.isHoverSuppressed else {
                return
            }
            guard let window,
                  NSWindow.windowNumber(
                      at: NSEvent.mouseLocation,
                      belowWindowWithWindowNumber: 0
                  ) == window.windowNumber
            else {
                isHeaderHovered = false
                isIndexHeaderHovered = false
                return
            }
        }
        guard let mouseLoc = windowLocation ?? window?.mouseLocationOutsideOfEventStream,
              coordinator?.isPointOccluded(mouseLoc) != true
        else {
            isHeaderHovered = false
            isIndexHeaderHovered = false
            return
        }
        let localLoc = convert(mouseLoc, from: nil)
        let isInside = bounds.contains(localLoc)
        let layout = currentHeaderLayout()
        if hasActiveIndexCheckboxPress {
            let isInsideCheckbox = isInside && layout.indexRect.contains(localLoc)
            isHeaderHovered = isInsideCheckbox
            isIndexHeaderHovered = isInsideCheckbox
        } else {
            isHeaderHovered = isInside
            isIndexHeaderHovered = isInside && layout.indexRect.contains(localLoc)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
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
        textInteractionOverlay?.frame = bounds
        refreshHeaderHostsForLayoutChange()
    }

    func refreshHeaderHosts() {
        updateHoverState()

        let layout = currentHeaderLayout()
        refreshIndexHeaderHost(layout: layout)

        if coordinator?.isSelectionMode == true {
            textInteractionOverlay?.isHidden = true
        } else {
            ensureTextInteractionOverlay()
        }
        lastHeaderLayout = layout
        needsDisplay = true
    }

    func refreshHeaderFramesForHorizontalScroll() {
        let layout = currentHeaderLayout()
        if hasActiveIndexCheckboxPress {
            indexHeaderHost?.frame = layout.indexRect
            indexHeaderHost?.isHidden = false
            indexHeaderHost?.alphaValue = showsSelectionHeaderCheckbox ? 1 : 0
        } else if showsSelectionHeaderCheckbox {
            indexHeaderHost?.frame = layout.indexRect
            indexHeaderHost?.alphaValue = 1
            indexHeaderHost?.isHidden = false
        } else {
            indexHeaderHost?.alphaValue = 1
            indexHeaderHost?.isHidden = true
        }
        needsDisplay = true
        lastHeaderLayout = layout
    }

    private func ensureTextInteractionOverlay() {
        let overlay: SubtitleTableHeaderTextOverlayView
        if let textInteractionOverlay {
            overlay = textInteractionOverlay
        } else {
            overlay = SubtitleTableHeaderTextOverlayView(frame: bounds)
            overlay.autoresizingMask = [.width, .height]
            overlay.coordinator = coordinator
            textInteractionOverlay = overlay
        }
        overlay.frame = bounds
        overlay.isHidden = false
        if overlay.superview == nil {
            addSubview(overlay)
        } else {
            addSubview(overlay, positioned: .above, relativeTo: nil)
        }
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

    func shouldRouteTextSelectionMouseDown(
        at point: CGPoint,
        excluding overlay: SubtitleTableHeaderTextOverlayView
    ) -> Bool {
        guard bounds.contains(point),
              !overlay.isHidden,
              coordinator?.isSelectionMode != true,
              !currentHeaderLayout().indexRect.contains(point)
        else {
            return false
        }
        if coordinator?.isHeaderTextHitForInteraction(at: point) == true {
            return true
        }

        let wasHidden = overlay.isHidden
        overlay.isHidden = true
        defer { overlay.isHidden = wasHidden }
        let hitView = hitTest(point)
        if showsSelectionHeaderCheckbox,
           let indexHeaderHost,
           let hitView,
           hitView === indexHeaderHost || hitView.isDescendant(of: indexHeaderHost)
        {
            return false
        }
        return SubtitleTableTextSelectionHitTesting.enclosingControl(of: hitView) == nil
            && !SubtitleTableTextSelectionHitTesting.ownsDragOrTextInputGesture(
                hitView,
                atWindowPoint: convert(point, to: nil),
                in: window
            )
    }

    @IBAction func copy(_ sender: Any?) {
        coordinator?.copyTableTextSelection()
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
        let currentLayout = layout ?? currentHeaderLayout()
        if hasActiveIndexCheckboxPress {
            indexHeaderHost?.frame = currentLayout.indexRect
            indexHeaderHost?.isHidden = false
            indexHeaderHost?.alphaValue = showsSelectionHeaderCheckbox ? 1 : 0
        } else if showsSelectionHeaderCheckbox {
            updateSelectionHeaderHost(frame: currentLayout.indexRect)
        } else {
            indexHeaderHost?.alphaValue = 1
            indexHeaderHost?.isHidden = true
        }
        needsDisplay = true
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

// MARK: - Virtual document view

final class SubtitleVirtualTableDocumentView: NSView, PointerShapeProviding {
    weak var coordinator: SubtitleTableView.Coordinator?
    private var hoverTracking: NSTrackingArea?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func resignFirstResponder() -> Bool {
        if let coordinator, coordinator !== activeTableFirstResponderHandoffCoordinator {
            coordinator.cancelPendingTextInteraction()
        }
        return super.resignFirstResponder()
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
        if AppPointerShape.manages(window) {
            AppPointerShape.restate(in: window)
        } else {
            super.cursorUpdate(with: event)
        }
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
        let wasMenuOpen = coordinator?.isMenuOpen == true
        if coordinator?.handleMouseDown(
            windowPoint: event.locationInWindow,
            isShiftPressed: event.modifierFlags.contains(.shift),
            clickCount: event.clickCount
        ) == true {
            if !wasMenuOpen {
                claimTableFirstResponder(self, coordinator: coordinator)
            }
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

    @IBAction func copy(_ sender: Any?) {
        coordinator?.copyTableTextSelection()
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

// MARK: - SwiftUI bridge

typealias SubtitleTableTextCopyRowLoader = @MainActor (Range<Int>) async -> [SubtitleTableRow]?

struct SubtitleTablePageChrome {
    let scrollableHeader: AnyView
    let pinnedHeader: AnyView
    /// Resolved from the chrome's own content width, so a width-dependent
    /// scrollable header keeps the page scroll geometry in step with it.
    let scrollableHeaderHeight: (CGFloat) -> CGFloat
    let pinnedHeaderHeight: CGFloat
    var pinnedHeaderHeightForWidth: ((CGFloat) -> CGFloat)? = nil
    let leadingInset: CGFloat
    let trailingInset: CGFloat
    let bottomInset: CGFloat

    func resolvedPinnedHeaderHeight(forContentWidth contentWidth: CGFloat) -> CGFloat {
        pinnedHeaderHeightForWidth?(contentWidth) ?? pinnedHeaderHeight
    }
}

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

final class SubtitleTablePageChromeHostingView: CueSeekerHostingView<AnyView> {
    weak var scrollView: NSScrollView?
    weak var coordinator: SubtitleTableView.Coordinator?

    override func layout() {
        super.layout()
        layer?.masksToBounds = false
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        if let hit = super.hitTest(point) {
            return hit
        }
        guard !isHidden, alphaValue > 0, let window else {
            return nil
        }
        let windowPoint = superview?.convert(point, to: nil) ?? window.mouseLocationOutsideOfEventStream
        return Self.hitTestExtendedSubviews(in: self, windowPoint: windowPoint)
    }

    private static func hitTestExtendedSubviews(
        in view: NSView,
        windowPoint: NSPoint
    ) -> NSView? {
        for subview in view.subviews.reversed() where !subview.isHidden && subview.alphaValue > 0 {
            if let hit = hitTestExtendedSubviews(in: subview, windowPoint: windowPoint) {
                return hit
            }
            let pointInSuperview = subview.superview?.convert(windowPoint, from: nil) ?? windowPoint
            if let hit = subview.hitTest(pointInSuperview) {
                return hit
            }
        }
        return nil
    }

    override func scrollWheel(with event: NSEvent) {
        guard coordinator?.interfaceLayers?.menuGate.bansScrolling != true else {
            return
        }
        scrollView?.scrollWheel(with: event)
    }
}
