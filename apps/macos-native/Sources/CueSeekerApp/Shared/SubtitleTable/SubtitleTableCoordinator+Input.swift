import AppKit
import CueSeekerCore

extension SubtitleTableView.Coordinator {
    // MARK: - Pointer Freeze, Shape & Hit-Testing

    /// The one answer to "may the table follow the pointer". A table that
    /// a higher layer covers, that has its own menu open, or whose layer
    /// the registry reports frozen keeps its hover and cursor shapes.
    var isPointerFrozen: Bool {
        isCoveredByHigherLayer || isMenuOpen
            || (effectiveInterfaceLayers?.isFrozen(interfaceLayerContext.layer)
                ?? interfaceLayerContext.isFrozen)
    }

    private var hasSecondaryOrMiddleMousePress: Bool {
        let window = documentView?.window ?? headerView?.window
        return window.flatMap { PointerHoverSession.pressState(in: $0)?.blocksAllHover } == true
    }

    func cancelPendingTextInteraction() {
        pendingRowSelectionTarget = nil
        updatePressedRowActionRow(nil)
    }

    func isPointOccluded(_ windowPoint: CGPoint) -> Bool {
        effectiveInterfaceLayers?.isPointOccluded(
            windowPoint,
            on: interfaceLayerContext.layer,
            sublayer: interfaceLayerContext.sublayer
        ) ?? false
    }

    func containsOccupiedBodyWindowPoint(_ windowPoint: CGPoint) -> Bool {
        guard rowCount > 0, let documentView else { return false }
        let point = documentView.convert(windowPoint, from: nil)
        return currentTableBodyVisibleRect.contains(point)
            && point.y < rowsOriginY + rowHeightCache.totalHeight
    }

    func headerPointerShape(atWindowPoint windowPoint: CGPoint) -> PointerShape {
        guard !isPointerFrozen, !isPointOccluded(windowPoint) else { return .arrow }
        if hasSecondaryOrMiddleMousePress
            || headerView?.hasActivePress == true
            || pendingRowSelectionTarget != nil
        {
            return .arrow
        }
        let window = headerView?.window ?? documentView?.window
        if !hasArmedOrActiveTextDrag,
           let window,
           PointerHoverSession.hasActiveExternalPress(in: window)
        {
            return .arrow
        }
        guard isEnabled,
              !isSelectionMode,
              showsHeader,
              let headerView,
              !headerView.isHidden
        else {
            return .arrow
        }
        let point = headerView.convert(windowPoint, from: nil)
        guard headerView.bounds.contains(point) else {
            return .arrow
        }
        return isHeaderTextHitForInteraction(at: point) ? .iBeam : .arrow
    }

    /// Only the row under the pointer is laid out to determine `.grab` on
    /// playable cue text, `.iBeam` on selectable text, or `.arrow` elsewhere.
    func pointerShape(atWindowPoint windowPoint: CGPoint) -> PointerShape {
        guard !isPointerFrozen, !isPointOccluded(windowPoint), let documentView else {
            return .arrow
        }
        if hasSecondaryOrMiddleMousePress {
            return .arrow
        }
        let point = documentView.convert(windowPoint, from: nil)
        let visibleRect = currentTableBodyVisibleRect
        if let pendingRowSelectionTarget {
            guard case .cueTextLink(let originRow) = pendingRowSelectionTarget,
                  visibleRect.contains(point),
                  rowAtDocumentPoint(point) == originRow,
                  !isPointInRowActionButton(row: originRow, point: point),
                  !isPointInCueStateIndicator(row: originRow, point: point),
                  rowProvider(originRow)?.cueState.isUnavailable != true,
                  isPointInCueText(row: originRow, point: point)
            else {
                return .arrow
            }
            return .grab
        }
        if headerView?.hasActivePress == true {
            return .arrow
        }
        if !hasArmedOrActiveTextDrag,
           let window = documentView.window,
           PointerHoverSession.hasActiveExternalPress(in: window)
        {
            return .arrow
        }
        guard isEnabled,
              !isSelectionMode,
              !isMenuOpen,
              !isCoveredByHigherLayer,
              visibleRect.contains(point),
              let row = rowAtDocumentPoint(point),
              let model = rowProvider(row)
        else {
            return .arrow
        }
        if isPointInRowActionButton(row: row, point: point)
            || isPointInCueStateIndicator(row: row, point: point)
        {
            return .arrow
        }
        if !model.cueState.isUnavailable,
           let cueRect = cellContentHoverRectInDocument(row: row, columnID: "cues")
        {
            let clippedCueRect = cueRect.intersection(visibleRect)
            if !clippedCueRect.isNull,
               clippedCueRect.width > 0,
               clippedCueRect.height > 0,
               clippedCueRect.contains(point)
            {
                return .grab
            }
        }
        guard let rowLayout = resolvedRowLayout(
            for: row,
            documentWidth: documentView.bounds.width
        ) else {
            return .arrow
        }
        let rowY = rectForRow(row, width: documentView.bounds.width).minY
        let localPoint = CGPoint(x: point.x, y: point.y - rowY)
        let localVisibleRect = visibleRect.offsetBy(dx: 0, dy: -rowY)
        let allColumnIDs = visibleTextColumnOrder()
        let selectableColumns = model.cueState.isUnavailable
            ? allColumnIDs
            : allColumnIDs.filter { $0 != "cues" }
        for columnID in selectableColumns {
            guard let fragments = rowLayout.columnFragments[columnID] else { continue }
            for fragment in fragments {
                let clipRect = fragment.clipRect.intersection(localVisibleRect)
                guard !clipRect.isNull, clipRect.contains(localPoint) else { continue }
                if fragment.usedRects.contains(where: { $0.contains(localPoint) }) {
                    return .iBeam
                }
            }
        }
        return .arrow
    }

    func cancelPendingCueLinkForTextDrag() {
        guard case .cueTextLink = pendingRowSelectionTarget else { return }
        pendingRowSelectionTarget = nil
        reevaluateHoverFromCurrentPointer()
    }

    private func bodyInteractiveControlHit(
        at point: CGPoint,
        row: Int?
    ) -> (hit: Bool, target: PendingRowSelectionTarget?, updatesPressedActionRow: Int?) {
        if let row, isPointInRowActionButton(row: row, point: point) {
            return (true, .rowActionButton(row: row), row)
        }
        if let row, isPointInCheckbox(row: row, point: point) {
            return (true, .rowCheckbox(row: row), nil)
        }
        if let row, isPointInCueStateIndicator(row: row, point: point) {
            return (true, .cueStateIndicator(row: row), nil)
        }
        if let row,
           rowProvider(row)?.cueState.isUnavailable != true,
           isPointInCueText(row: row, point: point)
        {
            return (true, .cueTextLink(row: row), nil)
        }
        return (false, nil, nil)
    }

    func isInteractiveControlHit(atWindowPoint windowPoint: CGPoint) -> Bool {
        if isMenuOpen {
            if isWindowPointInsideRowActionAnchor(windowPoint),
               case .rowActionButton = activeMenuAnchor
            {
                return true
            }
            return false
        }
        guard let documentView else { return false }
        let point = documentView.convert(windowPoint, from: nil)
        guard currentTableBodyVisibleRect.contains(point),
              point.y < rowsOriginY + rowHeightCache.totalHeight
        else {
            return false
        }
        let row = rowAtDocumentPoint(point)
        if isSelectionMode {
            return row != nil
        }
        return bodyInteractiveControlHit(at: point, row: row).hit
    }

    func isPointInRowActionButton(row: Int, point: CGPoint) -> Bool {
        guard isEnabled,
              !isSelectionMode,
              !isCoveredByHigherLayer,
              let buttonRect = rowActionButtonFrameInDocument(for: row)
        else {
            return false
        }
        return buttonRect.contains(point)
    }

    private func isPointInCheckbox(row: Int, point: CGPoint) -> Bool {
        guard isEnabled,
              !isCoveredByHigherLayer,
              row >= 0,
              row < rowCount,
              let model = rowProvider(row),
              !model.cueState.isUnavailable,
              let documentView
        else {
            return false
        }
        let rowRect = rectForRow(row, width: documentView.bounds.width)
        return checkboxRect(forRowRect: rowRect).contains(point)
    }

    private func isPointInCueText(row: Int, point: CGPoint) -> Bool {
        guard !isSelectionMode,
              row >= 0,
              row < rowCount,
              let model = rowProvider(row),
              !model.primaryCueText.isEmpty,
              let hoverRect = cellContentHoverRectInDocument(row: row, columnID: "cues")
        else {
            return false
        }
        return hoverRect.contains(point)
    }

    private func isPointInCueStateIndicator(row: Int, point: CGPoint) -> Bool {
        guard let rect = cueStateIndicatorRectInDocument(row: row) else {
            return false
        }
        return rect.insetBy(dx: -3, dy: -3).contains(point)
    }

    private func actionMenuColumnID(row: Int, point: CGPoint) -> String? {
        guard row >= 0,
              row < rowCount,
              rowProvider(row) != nil,
              let documentView
        else {
            return nil
        }
        let rowRect = rectForRow(row, width: documentView.bounds.width)
        return visibleTextColumnOrder().first { columnID in
            dataCellRect(columnID: columnID, rowRect: rowRect)?.contains(point) == true
        }
    }

    // MARK: - Window Notification Handlers

    @objc func systemColorsDidChange(_ notification: Notification) {
        guard isSelectionMode else { return }
        invalidateVisibleDocument()
    }

    @objc func hoverDidSuppress(_ notification: Notification) {
        if let surface = notification.userInfo?["surface"] as? TooltipSurface,
           surface != (((documentView?.window ?? headerView?.window) as? CueSeekerWindow)?.tooltipSurface ?? .main)
        {
            return
        }
        let clearsFrozenHover =
            (notification.userInfo?["clearsFrozenHover"] as? Bool) == true
        guard clearsFrozenHover || !isPointerFrozen else {
            return
        }
        clearHover(ignoringFreeze: clearsFrozenHover)
        headerView?.clearHoverState(ignoringFreeze: clearsFrozenHover)
    }

    @objc func scrollDebounceDidSettle(_ notification: Notification) {
        if let notificationWindow = notification.object as? NSWindow,
           notificationWindow !== (documentView?.window ?? headerView?.window)
        {
            return
        }
        guard !isCoveredByHigherLayer else {
            return
        }
        reevaluateHoverFromCurrentPointer()
        headerView?.refreshHoverFromWindow()
        headerView?.refreshHeaderHosts()
    }

    @objc func mousePressDidEnd(_ notification: Notification) {
        if let notificationWindow = notification.object as? NSWindow,
           let window = documentView?.window ?? headerView?.window,
           notificationWindow !== window
        {
            return
        }
        let clearsHover = (notification.userInfo?["clearsHover"] as? Bool) == true
        let wasOpenAnchorPress: Bool
        if case .openMenuRowActionAnchor = pendingRowSelectionTarget {
            wasOpenAnchorPress = true
        } else {
            wasOpenAnchorPress = false
        }
        cancelPendingTextInteraction()
        headerView?.endActivePress(clearsHover: clearsHover)
        if clearsHover {
            if !isPointerFrozen {
                clearHover()
                headerView?.clearHoverState()
            }
            return
        }
        if !wasOpenAnchorPress,
           !isPointerFrozen,
           !PointerHoverScrollState.shared.isHoverSuppressed(in: documentView?.window ?? headerView?.window)
        {
            reevaluateHoverFromCurrentPointer()
            headerView?.refreshHoverFromWindow()
        }
        headerView?.refreshHeaderHosts()
    }

    // MARK: - Mouse Down, Drag, Up & Right-Click

    func handleMouseDown(
        windowPoint: CGPoint,
        isShiftPressed: Bool = false,
        clickCount: Int = 1
    ) -> Bool {
        guard isEnabled,
              !isCoveredByHigherLayer,
              !isPointOccluded(windowPoint),
              let documentView
        else {
            return false
        }
        if isMenuOpen {
            guard isWindowPointInsideRowActionAnchor(windowPoint),
                  case .rowActionButton(let row, _) = activeMenuAnchor
            else {
                return false
            }
            cancelPendingTextInteraction()
            pendingRowSelectionTarget = .openMenuRowActionAnchor(row: row)
            updatePressedRowActionRow(row)
            return true
        }
        let point = documentView.convert(windowPoint, from: nil)
        guard currentTableBodyVisibleRect.contains(point),
              point.y < rowsOriginY + rowHeightCache.totalHeight
        else {
            return false
        }
        let row = rowAtDocumentPoint(point)
        if isSelectionMode {
            guard let row else { return false }
            cancelPendingTextInteraction()
            pendingRowSelectionTarget = .selectionModeRow(
                row: row,
                isShiftPressed: isShiftPressed
            )
            return true
        }
        let controlHit = bodyInteractiveControlHit(at: point, row: row)
        if controlHit.hit {
            cancelPendingTextInteraction()
            pendingRowSelectionTarget = controlHit.target
            if let pressedRow = controlHit.updatesPressedActionRow {
                updatePressedRowActionRow(pressedRow)
            }
            if case .cueTextLink = controlHit.target,
               let anchor = textPosition(atDocumentPoint: point, requiresTextHit: true)
                ?? textPosition(atDocumentPoint: point, requiresTextHit: false)
            {
                WorkbenchStaticTextSelectionCoordinator.shared.armTableDrag(
                    coordinator: self,
                    startWindowPoint: windowPoint,
                    anchor: anchor,
                    clearsExistingSelectionImmediately: false,
                    defersConsumptionUntilActivated: true,
                    onDragActivate: { [weak self] in
                        self?.cancelPendingCueLinkForTextDrag()
                    }
                )
            }
            return true
        }

        clearTextSelection()
        pendingRowSelectionTarget = nil

        if let multiClickRange = bodyStaticCellMultiClickSelectionRange(
            at: point,
            clickCount: clickCount
        ) {
            WorkbenchStaticTextSelectionCoordinator.shared.beginTableMultiClickDrag(
                coordinator: self,
                startWindowPoint: windowPoint,
                clickCount: clickCount,
                range: multiClickRange
            )
            return true
        }

        let exactAnchor = textPosition(atDocumentPoint: point, requiresTextHit: true)
        guard let anchor = exactAnchor ?? textPosition(
            atDocumentPoint: point,
            requiresTextHit: false
        ) else {
            return false
        }

        WorkbenchStaticTextSelectionCoordinator.shared.armTableDrag(
            coordinator: self,
            startWindowPoint: windowPoint,
            anchor: anchor
        )
        return true
    }

    func handleHeaderMouseDown(
        windowPoint: CGPoint,
        clickCount: Int = 1
    ) -> Bool {
        guard isEnabled,
              !isSelectionMode,
              !isMenuOpen,
              !isCoveredByHigherLayer,
              !isPointOccluded(windowPoint),
              let headerView
        else {
            return false
        }
        let point = headerView.convert(windowPoint, from: nil)
        let checkboxHitRect = headerView.interactiveCheckboxHitRectInHeader
        guard headerView.bounds.contains(point),
              checkboxHitRect?.contains(point) != true,
              let anchor = headerTextPosition(at: point, requiresTextHit: false)
        else {
            return false
        }

        clearTextSelection()
        pendingRowSelectionTarget = nil
        if let multiClickRange = headerMultiClickSelectionRange(
            at: point,
            clickCount: clickCount
        ) {
            WorkbenchStaticTextSelectionCoordinator.shared.beginTableMultiClickDrag(
                coordinator: self,
                startWindowPoint: windowPoint,
                clickCount: clickCount,
                range: multiClickRange
            )
            return true
        }

        WorkbenchStaticTextSelectionCoordinator.shared.armTableDrag(
            coordinator: self,
            startWindowPoint: windowPoint,
            anchor: anchor
        )
        return true
    }

    private func syncRowPressHover(
        row: Int?,
        columnID: String? = nil,
        cueStateRow: Int? = nil,
        rowActionRow: Int? = nil,
        pressedRowActionRow: Int? = nil
    ) {
        let allowHover = !PointerHoverScrollState.shared.isHoverBlocked(
            in: documentView?.window ?? headerView?.window
        )
        updateHoveredRow(allowHover ? row : nil)
        updateHoveredColumnID(allowHover ? columnID : nil)
        updateHoveredBodyTooltipTarget(
            (allowHover ? cueStateRow : nil).map { .cueState(row: $0) },
            allowSkipWindow: false
        )
        updateHoveredRowActionRow(allowHover ? rowActionRow : nil)
        updatePressedRowActionRow(pressedRowActionRow)
    }

    func handleMouseDragged(windowPoint: CGPoint) -> Bool {
        guard let selectionTarget = pendingRowSelectionTarget else {
            return false
        }
        if case .openMenuRowActionAnchor(let row) = selectionTarget {
            let isInside = isWindowPointInsideRowActionAnchor(windowPoint)
            updatePressedRowActionRow(isInside ? row : nil)
            return true
        }
        guard let documentView else { return false }
        if hasSecondaryOrMiddleMousePress {
            syncRowPressHover(row: nil)
            return true
        }
        let point = documentView.convert(windowPoint, from: nil)
        let isVisible = currentTableBodyVisibleRect.contains(point)
            && !isPointOccluded(windowPoint)
        switch selectionTarget {
        case .rowCheckbox(let row):
            let isInside = isVisible && isPointInCheckbox(row: row, point: point)
            syncRowPressHover(row: isInside ? row : nil)
        case .selectionModeRow(let row, _):
            let isInRow = isVisible && rowAtDocumentPoint(point) == row
            syncRowPressHover(row: isInRow ? row : nil)
        case .cueStateIndicator(let row):
            let isInRow = isVisible && rowAtDocumentPoint(point) == row
            let isInIndicator = isInRow && isPointInCueStateIndicator(row: row, point: point)
            syncRowPressHover(
                row: isInRow ? row : nil,
                cueStateRow: isInIndicator ? row : nil
            )
        case .rowActionButton(let row):
            let isInRow = isVisible && rowAtDocumentPoint(point) == row
            let isInButton = isInRow && isPointInRowActionButton(row: row, point: point)
            syncRowPressHover(
                row: isInRow ? row : nil,
                rowActionRow: isInButton ? row : nil,
                pressedRowActionRow: isInButton ? row : nil
            )
        case .cueTextLink(let row):
            let isInRow = isVisible && rowAtDocumentPoint(point) == row
            let isInLink = isInRow
                && !isPointInRowActionButton(row: row, point: point)
                && !isPointInCueStateIndicator(row: row, point: point)
                && rowProvider(row)?.cueState.isUnavailable != true
                && isPointInCueText(row: row, point: point)
            syncRowPressHover(
                row: isInRow ? row : nil,
                columnID: isInLink ? "cues" : nil
            )
        case .openMenuRowActionAnchor:
            break
        }
        return true
    }

    func handleMouseUp(windowPoint: CGPoint) -> Bool {
        if case .openMenuRowActionAnchor(let row) = pendingRowSelectionTarget {
            pendingRowSelectionTarget = nil
            updatePressedRowActionRow(nil)
            if isEnabled,
               !isCoveredByHigherLayer,
               isMenuOpen,
               case .rowActionButton(let menuRow, _) = activeMenuAnchor,
               menuRow == row,
               isWindowPointInsideRowActionAnchor(windowPoint)
            {
                dismissMenu()
            }
            return true
        }
        guard let selectionTarget = pendingRowSelectionTarget else {
            return false
        }
        pendingRowSelectionTarget = nil
        updatePressedRowActionRow(nil)
        guard isEnabled,
              !isMenuOpen,
              !isCoveredByHigherLayer,
              let documentView
        else {
            return false
        }
        let point = documentView.convert(windowPoint, from: nil)
        guard currentTableBodyVisibleRect.contains(point),
              !isPointOccluded(windowPoint)
        else {
            return true
        }
        switch selectionTarget {
        case .rowCheckbox(let row):
            if !isSelectionMode, isPointInCheckbox(row: row, point: point) {
                _ = toggleRowCheckboxFromMouse(row: row)
            }
        case .rowActionButton(let row):
            if !isSelectionMode,
               isPointInRowActionButton(row: row, point: point),
               let buttonFrame = rowActionButtonFrameInContainer(for: row)
            {
                showMenu(
                    for: row,
                    columnID: "cues",
                    buttonFrame: buttonFrame,
                    clickPointInDocument: nil,
                    usesActionButtonAnchor: true
                )
            }
        case .cueTextLink(let row):
            if !isSelectionMode,
               rowAtDocumentPoint(point) == row,
               !isPointInRowActionButton(row: row, point: point),
               !isPointInCueStateIndicator(row: row, point: point),
               isPointInCueText(row: row, point: point)
            {
                playRow(row)
            }
        case .selectionModeRow(let row, let isShiftPressed):
            if isSelectionMode,
               rowAtDocumentPoint(point) == row,
               rowProvider(row)?.cueState.isUnavailable != true
            {
                if isShiftPressed {
                    _ = shiftSelectRowFromMouse(row: row)
                } else {
                    _ = toggleRowCheckboxFromMouse(row: row)
                }
            }
        case .cueStateIndicator, .openMenuRowActionAnchor:
            break
        }
        return true
    }

    func handleRightMouseDown(windowPoint: CGPoint) -> Bool {
        // An open menu is not a reason to refuse: the press that closed it
        // is the same press that opens this row's menu.
        guard isEnabled,
              !isCoveredByHigherLayer,
              !isPointOccluded(windowPoint),
              let documentView,
              let container
        else {
            return false
        }
        if isMenuOpen {
            return true
        }
        let point = documentView.convert(windowPoint, from: nil)
        if isSelectionMode {
            cancelPendingTextInteraction()
            if !isPointerFrozen {
                clearHover()
                headerView?.clearHoverState()
            }
            return currentTableBodyVisibleRect.contains(point)
                && rowAtDocumentPoint(point) != nil
        }
        guard currentTableBodyVisibleRect.contains(point),
              let row = rowAtDocumentPoint(point),
              let columnID = actionMenuColumnID(row: row, point: point)
        else {
            if !isPointerFrozen {
                clearHover()
                headerView?.clearHoverState()
            }
            return false
        }
        let fallbackFrame = CGRect(
            origin: container.convert(point, from: documentView),
            size: .zero
        )
        showMenu(
            for: row,
            columnID: columnID,
            buttonFrame: fallbackFrame,
            clickPointInDocument: point
        )
        return true
    }

    func toggleRowCheckboxFromMouse(row: Int) -> Bool {
        guard isEnabled,
              !isMenuOpen,
              !isCoveredByHigherLayer,
              row >= 0,
              row < rowCount,
              rowProvider(row)?.cueState.isUnavailable != true
        else {
            return false
        }
        selection.onToggleRow(row)
        invalidateRows([row])
        headerView?.refreshHeaderHosts()
        return true
    }

    /// A Shift range covers rows the click never touched, so the whole
    /// visible document is redrawn instead of the clicked row.
    private func shiftSelectRowFromMouse(row: Int) -> Bool {
        guard isEnabled,
              isSelectionMode,
              !isMenuOpen,
              !isCoveredByHigherLayer,
              row >= 0,
              row < rowCount,
              rowProvider(row)?.cueState.isUnavailable != true
        else {
            return false
        }
        selection.onShiftRow(row)
        headerView?.refreshHeaderHosts()
        refreshMountedRowViews(forceRedraw: false)
        return true
    }

    // MARK: - Hover Tracking & Cue-State Tooltip

    static func evaluatePointerMoved(in window: NSWindow, atWindowPoint windowPoint: CGPoint) {
        guard !window.isWindowChromeDragging else { return }
        let tables = liveCoordinators(in: window)
        guard !tables.isEmpty else { return }
        let isSuppressed = PointerHoverScrollState.shared.isHoverSuppressed(in: window)
            || AppCursorVisibility.isCursorHidden
        let ownsWindow = PointerHoverSession.isTopmostWindowOwner(window)
        for table in tables where !table.isPointerFrozen {
            if !ownsWindow {
                table.clearHover()
                table.headerView?.clearHoverState()
                continue
            }
            guard !isSuppressed else { continue }
            table.handleMouseHover(windowPoint: windowPoint)
            table.headerView?.updateHoverState(windowLocation: windowPoint)
        }
    }

    static func clearHoverIfNeededForExit(in window: NSWindow) {
        guard !window.isWindowChromeDragging else { return }
        for table in liveCoordinators(in: window) where !table.isPointerFrozen && table.hasActiveHover {
            table.clearHover()
            table.headerView?.clearHoverState()
        }
    }

    private var hasActiveHover: Bool {
        hoveredRow != nil
            || hoveredColumnID != nil
            || hoveredCueStateRow != nil
            || hoveredBodyTooltipTarget != nil
            || hoveredRowActionRow != nil
            || headerView?.hasActiveHover == true
    }

    private func allowsBodyHoverUpdate() -> Bool {
        if hasSecondaryOrMiddleMousePress {
            clearHover()
            headerView?.clearHoverState()
            return false
        }
        if !isDraggingFlowTextSelection && (hasArmedOrActiveTextDrag || pendingRowSelectionTarget != nil) {
            return false
        }
        let window = documentView?.window ?? headerView?.window
        if isScrollbarDragging
            || headerView?.hasActivePress == true
            || (window.map { PointerHoverSession.hasActiveExternalPress(in: $0) } ?? false)
        {
            clearHover()
            return false
        }
        return true
    }

    func reevaluateHoverFromCurrentPointer() {
        guard !isPointerFrozen,
              !AppCursorVisibility.isCursorHidden,
              let window = documentView?.window,
              !window.isWindowChromeDragging
        else { return }
        if PointerHoverScrollState.shared.isSuppressed(in: window) {
            clearHover()
            headerView?.clearHoverState()
            return
        }
        guard !PointerHoverScrollState.shared.isScrolling, allowsBodyHoverUpdate() else {
            return
        }
        if PointerHoverSession.isTopmostWindowOwner(window) {
            handleMouseHover(windowPoint: window.mouseLocationOutsideOfEventStream)
        } else {
            clearHover()
            headerView?.clearHoverState()
        }
    }

    func hoveredDataColumnID(row: Int, point: CGPoint) -> String? {
        guard !isSelectionMode,
              row >= 0,
              row < rowCount,
              rowProvider(row)?.cueState.isUnavailable != true,
              let hoverRect = cellContentHoverRectInDocument(row: row, columnID: "cues"),
              hoverRect.contains(point)
        else {
            return nil
        }
        return "cues"
    }

    func handleMouseHover(windowPoint: CGPoint) {
        guard documentView?.window?.isWindowChromeDragging != true, !isPointerFrozen else {
            return
        }
        if isPointOccluded(windowPoint) {
            clearHover()
            return
        }
        guard allowsBodyHoverUpdate() else {
            return
        }
        // The Selection Action Overlay floats over the table. Inside it the
        // table keeps the row it had when the pointer moved in, and takes a
        // new one only after the pointer moves back onto the table.
        if isSelectionMode,
           let overlayFrame = selection.overlayAnchor?.windowFrame,
           overlayFrame.contains(windowPoint) {
            return
        }
        guard let documentView, !documentView.isHiddenOrHasHiddenAncestor else {
            clearHover()
            return
        }
        let point = documentView.convert(windowPoint, from: nil)
        guard currentTableBodyVisibleRect.contains(point) else {
            clearHover()
            return
        }
        let row = rowAtDocumentPoint(point)
        updateHoveredRow(row)
        if isSelectionMode {
            updateHoveredBodyTooltipTarget(nil)
            updateHoveredColumnID(nil)
            updateHoveredRowActionRow(nil)
            return
        }
        let rowActionRow = row.flatMap {
            isPointInRowActionButton(row: $0, point: point) ? $0 : nil
        }
        let cueStateRow = rowActionRow == nil
            ? row.flatMap { isPointInCueStateIndicator(row: $0, point: point) ? $0 : nil }
            : nil
        let bodyTooltipTarget: BodyTooltipTarget?
        if isDraggingFlowTextSelection {
            bodyTooltipTarget = nil
        } else if let cueStateRow {
            bodyTooltipTarget = .cueState(row: cueStateRow)
        } else if rowActionRow == nil,
                  let row,
                  displayTitleTextVisibleDocumentRect(row: row)?.contains(point) == true
        {
            bodyTooltipTarget = .displayTitleCell(row: row)
        } else {
            bodyTooltipTarget = nil
        }
        updateHoveredBodyTooltipTarget(bodyTooltipTarget)
        let hoveredColumn = (rowActionRow == nil && cueStateRow == nil)
            ? row.flatMap { hoveredDataColumnID(row: $0, point: point) }
            : nil
        updateHoveredColumnID(hoveredColumn)
        updateHoveredRowActionRow(rowActionRow)
    }

    func clearHover(ignoringFreeze: Bool = false) {
        if !ignoringFreeze && isPointerFrozen {
            return
        }
        updateHoveredColumnID(nil)
        if ignoringFreeze, let oldRow = hoveredRow {
            hoveredRow = nil
            invalidateRows([oldRow])
        } else {
            updateHoveredRow(nil)
        }
        updateHoveredBodyTooltipTarget(nil, allowSkipWindow: !ignoringFreeze)
        updateHoveredRowActionRow(nil)
    }

    func updateHoveredRow(_ newRow: Int?) {
        if isCoveredByHigherLayer {
            return
        }
        guard newRow != hoveredRow else { return }
        let oldRow = hoveredRow
        hoveredRow = newRow
        invalidateRows([oldRow, newRow])
    }

    func updateHoveredColumnID(_ newColumnID: String?) {
        guard newColumnID != hoveredColumnID else { return }
        let row = hoveredRow
        hoveredColumnID = newColumnID
        invalidateRows([row])
    }

    private func displayTitleTextVisibleDocumentRect(row: Int) -> CGRect? {
        guard columns.showsDisplayTitleColumn,
              let documentView,
              let fragments = resolvedRowLayout(
                  for: row,
                  documentWidth: documentView.bounds.width
              )?.columnFragments["display"]
        else {
            return nil
        }
        guard let textRect = fragments.compactMap(\.unionUsedRect).reduce(nil, { partial, rect in
            partial?.union(rect) ?? rect
        }) else {
            return nil
        }
        let rowY = rectForRow(row, width: documentView.bounds.width).minY
        let clipped = textRect.offsetBy(dx: 0, dy: rowY).intersection(currentTableBodyVisibleRect)
        guard !clipped.isNull, clipped.width > 0, clipped.height > 0 else {
            return nil
        }
        return clipped
    }

    func tooltipAnchorRect(for rawWindowRect: CGRect, in window: NSWindow) -> CGRect? {
        var windowRect = rawWindowRect
        if let layers = effectiveInterfaceLayers {
            guard let unoccluded = layers.unoccludedWindowRect(
                windowRect,
                on: interfaceLayerContext.layer,
                sublayer: interfaceLayerContext.sublayer
            ) else {
                return nil
            }
            windowRect = unoccluded
        }
        return TooltipCenter.anchorRect(in: window, windowRect: windowRect)
    }

    func updateHoveredBodyTooltipTarget(
        _ newTarget: BodyTooltipTarget?,
        allowSkipWindow: Bool = true
    ) {
        let newCueStateRow: Int?
        if case .cueState(let row) = newTarget {
            newCueStateRow = row
        } else {
            newCueStateRow = nil
        }
        if newCueStateRow != hoveredCueStateRow {
            let oldRow = hoveredCueStateRow
            hoveredCueStateRow = newCueStateRow
            invalidateRows([oldRow, newCueStateRow])
        }
        guard newTarget != hoveredBodyTooltipTarget else {
            if let newTarget {
                showBodyTooltip(for: newTarget, isSameTarget: true)
            }
            return
        }
        let hadPreviousTarget = hoveredBodyTooltipTarget != nil
        hoveredBodyTooltipTarget = newTarget
        if let newTarget {
            if hadPreviousTarget {
                TooltipCenter.shared.hoverEnded(
                    targetID: bodyTooltipTargetID,
                    surface: .main,
                    allowSkipWindow: allowSkipWindow
                )
            }
            bodyTooltipTargetID = UUID()
            showBodyTooltip(for: newTarget, isSameTarget: false)
        } else {
            hideBodyTooltip(allowSkipWindow: allowSkipWindow)
        }
    }

    private func showBodyTooltip(for target: BodyTooltipTarget, isSameTarget: Bool) {
        guard isEnabled,
              !isSelectionMode,
              !isMenuOpen,
              !isCoveredByHigherLayer,
              !isPointerFrozen,
              !hasArmedOrActiveTextDrag,
              !isDraggingFlowTextSelection,
              pendingRowSelectionTarget == nil,
              let documentView,
              let window = documentView.window,
              !PointerHoverSession.hasActivePress(in: window)
        else {
            hideBodyTooltip(allowSkipWindow: false)
            return
        }

        let scenarioID: String
        let label: String
        let documentRect: CGRect
        switch target {
        case .cueState(let row):
            guard let model = rowProvider(row),
                  let message = model.cueState.tooltipMessage,
                  !message.isEmpty,
                  let indicatorRect = cueStateIndicatorRectInDocument(row: row)
            else {
                hideBodyTooltip(allowSkipWindow: false)
                return
            }
            switch model.cueState {
            case .contentChanged:
                scenarioID = "table.cue_state.content_changed"
            case .unavailable:
                scenarioID = "table.cue_state.unavailable"
            case .normal:
                hideBodyTooltip(allowSkipWindow: false)
                return
            }
            label = message
            documentRect = indicatorRect

        case .displayTitleCell(let row):
            guard let model = rowProvider(row),
                  let textRect = displayTitleTextVisibleDocumentRect(row: row)
            else {
                hideBodyTooltip(allowSkipWindow: false)
                return
            }
            let decodedPath = model.decodedSubtitlePath
            guard !decodedPath.isEmpty else {
                hideBodyTooltip(allowSkipWindow: false)
                return
            }
            scenarioID = "table.cell.display_title"
            label = decodedPath
            documentRect = textRect
        }

        guard let anchor = tooltipAnchorRect(
            for: documentView.convert(documentRect, to: nil),
            in: window
        ) else {
            hideBodyTooltip(allowSkipWindow: false)
            return
        }

        if isSameTarget, TooltipCenter.shared.hoveredTarget(for: .main)?.targetID == bodyTooltipTargetID {
            TooltipCenter.shared.updateAnchor(
                targetID: bodyTooltipTargetID,
                surface: .main,
                anchorRect: anchor,
                label: label
            )
        } else {
            TooltipCenter.shared.hoverBegan(
                targetID: bodyTooltipTargetID,
                surface: .main,
                scenarioID: scenarioID,
                anchorRect: anchor,
                label: label
            )
        }
    }

    func hideBodyTooltip(allowSkipWindow: Bool = false) {
        TooltipCenter.shared.hoverEnded(
            targetID: bodyTooltipTargetID,
            surface: .main,
            allowSkipWindow: allowSkipWindow
        )
    }

    func hideAllTooltips(allowSkipWindow: Bool = false) {
        hideBodyTooltip(allowSkipWindow: allowSkipWindow)
        headerView?.hideDisplayTitleTooltip(allowSkipWindow: allowSkipWindow)
    }

    func updateHoveredRowActionRow(_ newRow: Int?) {
        guard newRow != hoveredRowActionRow else { return }
        let oldRow = hoveredRowActionRow
        hoveredRowActionRow = newRow
        invalidateRows([oldRow, newRow])
    }

    func updatePressedRowActionRow(_ newRow: Int?) {
        guard newRow != pressedRowActionRow else { return }
        let oldRow = pressedRowActionRow
        pressedRowActionRow = newRow
        invalidateRows([oldRow, newRow])
    }
}
