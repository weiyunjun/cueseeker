import AppKit
import CueSeekerCore

extension SubtitleTableView.Coordinator {
    // MARK: - Layer Occlusion & Hit-Testing

    func cancelPendingTextInteraction() {
        pendingRowSelectionTarget = nil
        updatePressedRowActionRow(nil)
    }

    var effectiveInterfaceLayers: InterfaceLayerRegistry? {
        interfaceLayers ?? (container?.window as? CueSeekerMainWindow)?.interfaceLayers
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

    func bodyInteractiveControlHit(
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
        return bodyInteractiveControlHit(
            at: point,
            row: row
        ).hit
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

    func isPointInCheckbox(row: Int, point: CGPoint) -> Bool {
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

    func isPointInCueText(row: Int, point: CGPoint) -> Bool {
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

    func isPointInCueStateIndicator(
        row: Int,
        point: CGPoint
    ) -> Bool {
        guard let rect = cueStateIndicatorRectInDocument(row: row) else {
            return false
        }
        return rect.insetBy(dx: -3, dy: -3).contains(point)
    }

    func actionMenuColumnID(row: Int, point: CGPoint) -> String? {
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
        if !wasOpenAnchorPress, !isPointerFrozen, !PointerHoverScrollState.shared.isHoverSuppressed {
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
        let controlHit = bodyInteractiveControlHit(
            at: point,
            row: row
        )
        if controlHit.hit {
            cancelPendingTextInteraction()
            pendingRowSelectionTarget = controlHit.target
            if let pressedRow = controlHit.updatesPressedActionRow {
                updatePressedRowActionRow(pressedRow)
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
        let anchor = exactAnchor ?? textPosition(
            atDocumentPoint: point,
            requiresTextHit: false
        )
        guard let anchor else {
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
        let allowHover = !PointerHoverScrollState.shared.isHoverBlocked
        updateHoveredRow(allowHover ? row : nil)
        updateHoveredColumnID(allowHover ? columnID : nil)
        updateHoveredCueStateRow(allowHover ? cueStateRow : nil)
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
    func shiftSelectRowFromMouse(row: Int) -> Bool {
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
        invalidateVisibleDocument()
        return true
    }
}
