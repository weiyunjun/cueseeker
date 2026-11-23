import AppKit
import CueSeekerCore

extension SubtitleTableView.Coordinator {
    // MARK: - Pointer Shape & Freeze Policy

    /// The one answer to "may the table follow the pointer". A table that
    /// a higher layer covers, that has its own menu open, or whose layer
    /// the registry reports frozen — any menu open on it, wherever it
    /// hangs — keeps its picture: hover, cursor shapes, everything.
    /// Every pointer-following path asks this and nothing else.
    var isPointerFrozen: Bool {
        isCoveredByHigherLayer || isMenuOpen
            || (effectiveInterfaceLayers?.isFrozen(interfaceLayerContext.layer)
                ?? interfaceLayerContext.isFrozen)
    }

    var hasSecondaryOrMiddleMousePress: Bool {
        let window = documentView?.window ?? headerView?.window
        return window.flatMap { PointerHoverSession.pressState(in: $0)?.blocksAllHover } == true
    }

    func headerPointerShape(atWindowPoint windowPoint: CGPoint) -> PointerShape {
        guard !isPointerFrozen, !isPointOccluded(windowPoint) else { return .arrow }
        if isDraggingFlowTextSelection {
            return .iBeam
        }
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

    /// The table's answer to the pointer, asked by `AppPointerShape` when
    /// the pointer really moved. Playable cue text takes the hand and
    /// selectable text the I-beam; a frozen table, Select Mode and
    /// everything else answer the arrow. Only the row under the pointer
    /// is laid out for the answer.
    func pointerShape(atWindowPoint windowPoint: CGPoint) -> PointerShape {
        guard !isPointerFrozen, !isPointOccluded(windowPoint), let documentView else {
            return .arrow
        }
        if isDraggingFlowTextSelection {
            return .iBeam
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
        guard visibleRect.contains(point),
              let row = rowAtDocumentPoint(point)
        else {
            return .arrow
        }
        let rows = row..<(row + 1)
        if isPointInRowActionButton(row: row, point: point)
            || isPointInCueStateIndicator(row: row, point: point)
        {
            return .arrow
        }
        if !hasArmedOrActiveTextDrag,
           interactiveCellRects(in: visibleRect, rows: rows)
               .contains(where: { $0.contains(point) })
        {
            return .grab
        }
        if selectableTextRects(
            in: visibleRect,
            documentWidth: documentView.bounds.width,
            rows: rows
        ).contains(where: { $0.contains(point) }) {
            return .iBeam
        }
        return .arrow
    }

    /// Select Mode has no hand anywhere: a press on the row ticks its
    /// checkbox instead of playing, so no part of it is playable cue text.
    func interactiveCellRects(
        in visibleRect: CGRect,
        rows: Range<Int>? = nil
    ) -> [CGRect] {
        guard isEnabled,
              !isSelectionMode,
              !isMenuOpen,
              !isCoveredByHigherLayer,
              let range = rows ?? visibleRowRange(in: visibleRect)
        else {
            return []
        }

        return range.flatMap { row -> [CGRect] in
            guard let model = rowProvider(row),
                  !model.cueState.isUnavailable
            else {
                return []
            }
            let candidateRects = [
                cellContentHoverRectInDocument(row: row, columnID: "cues"),
            ].compactMap { $0 }
            return candidateRects.compactMap { candidateRect in
                let cursorRect = candidateRect.intersection(visibleRect)
                guard !cursorRect.isNull, cursorRect.width > 0, cursorRect.height > 0 else {
                    return nil
                }
                return cursorRect
            }
        }
    }

    func selectableTextRects(
        in visibleRect: CGRect,
        documentWidth: CGFloat,
        rows: Range<Int>? = nil
    ) -> [CGRect] {
        guard isEnabled,
              !isSelectionMode,
              !isMenuOpen,
              !isCoveredByHigherLayer,
              let range = rows ?? visibleRowRange(in: visibleRect)
        else {
            return []
        }

        let allColumnIDs = visibleTextColumnOrder()
        let staticColumnIDs = allColumnIDs.filter {
            $0 != "cues"
        }
        return range.flatMap { row -> [CGRect] in
            guard let model = rowProvider(row) else { return [] }
            let rowRect = rectForRow(row, width: documentWidth)
            let rowColumnIDs = model.cueState.isUnavailable ? allColumnIDs : staticColumnIDs
            return rowColumnIDs.flatMap { columnID in
                textLayout.clippedUsedRects(
                    for: textFragments(row: row, columnID: columnID, rowRect: rowRect),
                    in: visibleRect
                )
            }
        }
    }

    // MARK: - Hover Tracking & State Updates

    private func allowsBodyHoverUpdate() -> Bool {
        if hasSecondaryOrMiddleMousePress || isDraggingFlowTextSelection {
            clearHover()
            headerView?.clearHoverState()
            return false
        }
        if hasArmedOrActiveTextDrag || pendingRowSelectionTarget != nil {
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
              !PointerHoverScrollState.shared.isHoverSuppressed,
              let window = documentView?.window
        else {
            return
        }
        guard allowsBodyHoverUpdate() else {
            return
        }
        let screenPoint = NSEvent.mouseLocation
        let isPointerOverWindow = NSWindow.windowNumber(at: screenPoint, belowWindowWithWindowNumber: 0) == window.windowNumber
        if isPointerOverWindow {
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
              rowProvider(row) != nil
        else {
            return nil
        }
        if rowProvider(row)?.cueState.isUnavailable != true,
           let hoverRect = cellContentHoverRectInDocument(row: row, columnID: "cues"),
           hoverRect.contains(point) {
            return "cues"
        }
        return nil
    }

    func handleMouseHover(windowPoint: CGPoint) {
        // A frozen table keeps its picture: the row a menu hangs off, or
        // the one lit when the freeze began, keeps its highlight, and no
        // other row takes one, wherever the pointer goes.
        if isPointerFrozen {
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
        guard let documentView else { return }
        let point = documentView.convert(windowPoint, from: nil)
        guard currentTableBodyVisibleRect.contains(point) else {
            clearHover()
            return
        }
        let row = rowAtDocumentPoint(point)
        updateHoveredRow(row)
        if isSelectionMode {
            updateHoveredCueStateRow(nil)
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
        updateHoveredCueStateRow(cueStateRow)
        let hoveredColumn = (rowActionRow == nil && cueStateRow == nil)
            ? row.flatMap { hoveredDataColumnID(row: $0, point: point) }
            : nil
        updateHoveredColumnID(hoveredColumn)
        updateHoveredRowActionRow(rowActionRow)
    }

    /// An exit AppKit reported. Only a pointer that really left the
    /// table body (or became covered by another window) drops the hover;
    /// one that is still over the unoccluded table was not moved, the table
    /// was, and the hover stays on its row.
    func clearHoverUnlessPointerInside(windowPoint: CGPoint) {
        if let documentView {
            if let window = documentView.window,
               window.windowNumber > 0,
               NSWindow.windowNumber(
                   at: NSEvent.mouseLocation,
                   belowWindowWithWindowNumber: 0
               ) != window.windowNumber {
                clearHover()
                return
            }
            if currentTableBodyVisibleRect.contains(
                documentView.convert(windowPoint, from: nil)
            ) {
                return
            }
        }
        clearHover()
    }

    func clearHover(ignoringFreeze: Bool = false) {
        // The pointer leaving the table for a surface above it is not a
        // reason to drop the highlight underneath: a frozen table keeps
        // its picture until it owns input again.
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
        updateHoveredCueStateRow(nil)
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

    func updateHoveredCueStateRow(_ newRow: Int?) {
        guard newRow != hoveredCueStateRow else {
            if let newRow {
                showCueStateTip(for: newRow, isSameRow: true)
            }
            return
        }
        let oldRow = hoveredCueStateRow
        hoveredCueStateRow = newRow
        invalidateRows([oldRow, newRow])
        if let newRow {
            cueStateTooltipTargetID = UUID()
            showCueStateTip(for: newRow, isSameRow: false)
        } else {
            hideCueStateTip()
        }
    }

    func showCueStateTip(for row: Int, isSameRow: Bool) {
        guard pendingRowSelectionTarget == nil,
              let documentView,
              let window = documentView.window,
              !PointerHoverSession.hasActivePress(in: window),
              let contentView = window.contentView,
              let model = rowProvider(row),
              model.cueState != .normal,
              let documentRect = cueStateIndicatorRectInDocument(row: row)
        else {
            hideCueStateTip()
            return
        }
        let scenarioID: String
        switch model.cueState {
        case .contentChanged:
            scenarioID = "table.cue_state.content_changed"
        case .unavailable:
            scenarioID = "table.cue_state.unavailable"
        case .normal:
            hideCueStateTip()
            return
        }

        let windowRect = documentView.convert(documentRect, to: nil)
        let windowHeight = contentView.bounds.height
        let anchor = CGRect(
            x: windowRect.minX,
            y: windowHeight - windowRect.maxY,
            width: windowRect.width,
            height: windowRect.height
        )
        let content = TooltipContent.cueState(model.cueState)
        if isSameRow, TooltipCenter.shared.hoveredTarget?.targetID == cueStateTooltipTargetID {
            TooltipCenter.shared.updateAnchor(
                targetID: cueStateTooltipTargetID,
                anchorRect: anchor,
                content: content
            )
        } else {
            TooltipCenter.shared.hoverBegan(
                targetID: cueStateTooltipTargetID,
                surface: .main,
                scenarioID: scenarioID,
                anchorRect: anchor,
                content: content
            )
        }
    }

    func hideCueStateTip() {
        TooltipCenter.shared.hoverEnded(targetID: cueStateTooltipTargetID)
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

    // MARK: - Workbench Accessibility

    private static let virtualRangeID = "workbench.table.virtual"

    var isHeaderCheckboxAccessibilityFocused: Bool {
        accessibilityFocusedSlot == .headerCheckbox
    }

    func unregisterVirtualTableAccessibilityRange() {
        guard let oldScope = registeredAccessibilityScope else { return }
        workbenchAccessibility?.unregisterRange(Self.virtualRangeID, in: oldScope, ownerToken: ObjectIdentifier(self))
        registeredAccessibilityScope = nil
        syncAccessibilityFocusedSlot(nil)
    }

    func syncVirtualTableAccessibilityRange() {
        guard let workbenchAccessibility, let scope = accessibilityScope,
              let container, container.window != nil,
              isEnabled, showsHeader, rowCount > 0, !isCoveredByHigherLayer
        else {
            unregisterVirtualTableAccessibilityRange()
            return
        }
        if let oldScope = registeredAccessibilityScope, oldScope != scope {
            workbenchAccessibility.unregisterRange(Self.virtualRangeID, in: oldScope, ownerToken: ObjectIdentifier(self))
        }
        registeredAccessibilityScope = scope
        let source = SubtitleTableAccessibilityRange(
            hasHeaderSelectAll: canToggleSelectionForRendering(),
            rowCount: rowCount,
            isSelectionMode: isSelectionMode,
            unavailableRows: selection.unselectableRows
        )
        workbenchAccessibility.registerRange(
            Self.virtualRangeID, in: scope, ownerToken: ObjectIdentifier(self),
            view: container, section: pageChrome != nil ? accessibilityBaseSection + 2 : accessibilityBaseSection,
            source: .subtitleTable(source),
            reveal: { [weak self] nodeID, _ in
                if let row = SubtitleTableAccessibilitySlot(nodeID: nodeID)?.tableRowIndex {
                    self?.revealRowForAccessibility(row)
                }
            },
            onFocusChange: { [weak self] nodeID in
                self?.syncAccessibilityFocusedSlot(nodeID.flatMap(SubtitleTableAccessibilitySlot.init(nodeID:)))
            },
            onActivateSlot: { [weak self] nodeID in
                guard let slot = SubtitleTableAccessibilitySlot(nodeID: nodeID) else { return false }
                return self?.activateAccessibilitySlot(slot) ?? false
            }
        )
    }

    private func syncAccessibilityFocusedSlot(_ slot: SubtitleTableAccessibilitySlot?) {
        let oldSlot = accessibilityFocusedSlot
        guard oldSlot != slot else { return }
        accessibilityFocusedSlot = slot

        if oldSlot == .headerCheckbox || slot == .headerCheckbox {
            headerView?.refreshHeaderHosts()
            headerView?.needsDisplay = true
        }
        invalidateRows([oldSlot?.tableRowIndex, slot?.tableRowIndex])

        if let row = slot?.tableRowIndex {
            revealRowForAccessibility(row)
        }
    }

    func revealRowForAccessibility(_ row: Int) {
        guard let scrollView,
              let documentView,
              row >= 0,
              row < rowCount
        else {
            return
        }
        reflowVisibleRows(explicitTargetRow: row)
        let rowRect = rectForRow(row, width: documentView.bounds.width)
        let visibleRect = currentTableBodyVisibleRect
        guard visibleRect.height > 0 else { return }
        var origin = scrollView.contentView.bounds.origin
        let maxY = max(0, documentView.bounds.height - scrollView.contentView.bounds.height)
        if rowRect.minY < visibleRect.minY {
            let delta = visibleRect.minY - rowRect.minY
            origin.y = min(max(0, origin.y - delta), maxY)
        } else if rowRect.maxY > visibleRect.maxY {
            let delta = rowRect.maxY - visibleRect.maxY
            origin.y = min(max(0, origin.y + delta), maxY)
        } else {
            return
        }
        scrollView.contentView.scroll(to: origin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        layoutPageChrome()
        documentView.setNeedsDisplay(documentView.visibleRect)
        pageScrollbar?.setNeedsDisplay()
        notifyVisibleRowsChanged(force: true)
    }

    private func isSlotVisibleInViewport(_ slot: SubtitleTableAccessibilitySlot) -> Bool {
        if case .headerCheckbox = slot {
            guard showsHeader, canToggleSelectionForRendering(), let headerView, !headerView.isHidden,
                  WorkbenchAccessibilityCoordinator.isProbeVisibleInViewport(headerView)
            else { return false }
            let layout = headerColumnLayoutForRendering(viewportWidth: headerView.bounds.width, height: headerView.bounds.height)
            return WorkbenchAccessibilityCoordinator.isRectVisibleInViewport(
                bounds: SubtitleVirtualTableHeaderView.indexCheckboxRect(in: layout),
                visibleRect: headerView.visibleRect
            )
        }
        guard let row = slot.tableRowIndex, row >= 0, row < rowCount, let documentView else { return false }
        reflowVisibleRows(explicitTargetRow: row)
        let rowRect = rectForRow(row, width: documentView.bounds.width)
        let targetRect: CGRect? = switch slot {
        case .headerCheckbox: nil
        case .rowCheckbox: selection.unselectableRows.contains(row) ? nil : checkboxRect(forRowRect: rowRect)
        case .rowCueText:
            {
                guard !isSelectionMode, let model = rowProvider(row), !model.cueState.isUnavailable,
                      let cellRect = dataCellRect(columnID: "cues", rowRect: rowRect, layout: tableColumnLayout(contentWidth: rowRect.width, height: rowRect.height))
                else { return nil }
                let measurement = resolvedMeasurement(for: row, rowRect: rowRect)
                return fragmentsContentHoverRect(cueTextFragments(model: model, in: cellRect, measurement: measurement), in: cellRect) ?? cellRect
            }()
        case .rowActionButton:
            !isSelectionMode && rowProvider(row) != nil ? rowActionButtonFrameInDocument(forRowRect: rowRect) : nil
        }
        return targetRect.map { WorkbenchAccessibilityCoordinator.isRectVisibleInViewport(bounds: $0, visibleRect: currentTableBodyVisibleRect) } ?? false
    }

    @discardableResult
    private func activateAccessibilitySlot(_ slot: SubtitleTableAccessibilitySlot) -> Bool {
        guard isEnabled, !isCoveredByHigherLayer, isSlotVisibleInViewport(slot) else { return false }
        switch slot {
        case .headerCheckbox:
            toggleAllRowSelection()
            return true
        case .rowCheckbox(let row):
            return toggleRowCheckboxFromMouse(row: row)
        case .rowCueText(let row):
            playRow(row)
            return true
        case .rowActionButton(let row):
            guard let buttonFrame = rowActionButtonFrameInContainer(for: row) else { return false }
            showMenu(for: row, columnID: "cues", buttonFrame: buttonFrame, clickPointInDocument: nil, usesActionButtonAnchor: true)
            return true
        }
    }
}
