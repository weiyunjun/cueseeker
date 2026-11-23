import AppKit
import CueSeekerCore

extension SubtitleTableView.Coordinator {
    enum TextSelectionRowProjection: Equatable {
        case none
        case full
        case bounded(SubtitleTableTextPosition, SubtitleTableTextPosition)
        case from(SubtitleTableTextPosition)
        case through(SubtitleTableTextPosition)
    }

    // MARK: - Flow Selection Coordination

    var isDraggingFlowTextSelection: Bool {
        let window = documentView?.window ?? headerView?.window ?? container?.window
        return WorkbenchStaticTextSelectionCoordinator.shared.isDraggingFlowSelection(in: window)
    }

    var hasArmedOrActiveTextDrag: Bool {
        let window = documentView?.window ?? headerView?.window ?? container?.window
        return WorkbenchStaticTextSelectionCoordinator.shared.hasArmedOrActiveFlowDrag(in: window)
    }

    var flowScope: StaticTextFlowScope? {
        guard let window = container?.window else { return nil }
        if interfaceLayerContext.layer.isDialog {
            return .dialog(windowNumber: window.windowNumber, layer: interfaceLayerContext.layer, dialogID: nil)
        }
        return .surface(windowNumber: window.windowNumber, layer: interfaceLayerContext.layer)
    }

    func isEligibleForFlowSelection(forCopy: Bool) -> Bool {
        guard isEnabled,
              !isSelectionMode,
              !visibleTextColumnOrder().isEmpty,
              let container,
              let window = container.window,
              !container.isHiddenOrHasHiddenAncestor
        else {
            return false
        }
        if forCopy {
            if interfaceLayerContext.layer == .workbenchPage,
               effectiveInterfaceLayers?.isOpen(.playbackPage) == true
            {
                return false
            }
            return true
        }
        guard !isCoveredByHigherLayer,
              !interfaceLayerContext.isCovered,
              !isMenuOpen
        else {
            return false
        }
        if let mainWindow = window as? CueSeekerMainWindow {
            if mainWindow.isBehindDialog(container) {
                return false
            }
            if interfaceLayerContext.layer == .workbenchPage, mainWindow.isWorkbenchCovered() {
                return false
            }
        }
        return true
    }

    func horizontalClampedDataWindowPoint(_ windowPoint: CGPoint) -> CGPoint? {
        guard let documentView, let scrollView else { return nil }
        let columnIDs = visibleTextColumnOrder()
        guard let firstCol = columnIDs.first, let lastCol = columnIDs.last else { return nil }
        let sampleRow = CGRect(x: 0, y: 0, width: max(1, documentView.bounds.width), height: 1)
        let layout = tableColumnLayout(contentWidth: sampleRow.width, height: 1)
        guard let firstRect = dataCellRect(columnID: firstCol, rowRect: sampleRow, layout: layout),
              let lastRect = dataCellRect(columnID: lastCol, rowRect: sampleRow, layout: layout)
        else {
            return nil
        }
        let docMinWinX = documentView.convert(CGPoint(x: firstRect.minX, y: 0), to: nil).x
        let docMaxWinX = documentView.convert(CGPoint(x: lastRect.maxX, y: 0), to: nil).x
        let clipWinRect = scrollView.contentView.convert(scrollView.contentView.bounds, to: nil).standardized
        let minX = max(clipWinRect.minX, docMinWinX)
        let maxX = max(minX, min(clipWinRect.maxX, docMaxWinX.nextDown))
        return CGPoint(
            x: min(max(minX, windowPoint.x), maxX),
            y: windowPoint.y
        )
    }

    func firstSelectableTextPosition() -> SubtitleTableTextPosition? {
        guard !visibleTextColumnOrder().isEmpty else { return nil }
        if hasVisibleHeaderView {
            return SubtitleTableTextPosition(row: .header, columnIndex: 0, utf16Offset: 0)
        }
        if rowCount > 0 {
            return SubtitleTableTextPosition(row: .body(0), columnIndex: 0, utf16Offset: 0)
        }
        return nil
    }

    func endOfHeaderTextPosition() -> SubtitleTableTextPosition? {
        let columnIDs = visibleTextColumnOrder()
        guard hasVisibleHeaderView, let lastColumnID = columnIDs.last else { return nil }
        let length = (headerTitle(for: lastColumnID) as NSString).length
        return SubtitleTableTextPosition(row: .header, columnIndex: columnIDs.count - 1, utf16Offset: length)
    }

    func lastSelectableTextPosition() -> SubtitleTableTextPosition? {
        if rowCount > 0 {
            return endOfBodyRowTextPosition(row: rowCount - 1)
        }
        return endOfHeaderTextPosition()
    }

    func flowWindowGeometry() -> (
        containerRect: CGRect,
        headerRect: CGRect?,
        bodyRect: CGRect?,
        hasPageChrome: Bool
    )? {
        guard let container, container.window != nil else { return nil }
        let containerRect = container.convert(container.bounds, to: nil).standardized
        let headerRect: CGRect? = if hasVisibleHeaderView, let headerView {
            headerView.convert(headerView.bounds, to: nil).standardized
        } else {
            nil
        }
        let bodyRect: CGRect? = if let documentView, !currentTableBodyVisibleRect.isEmpty {
            documentView.convert(currentTableBodyVisibleRect, to: nil).standardized
        } else {
            nil
        }
        return (containerRect, headerRect, bodyRect, pageChromeViewport != nil)
    }

    func didAutoScrollFromFlowCoordinator() {
        refreshPageScrollPresentation()
        refreshHeaderForHorizontalScrollIfNeeded()
        notifyVisibleRowsChanged()
    }

    func applyFlowTextSelection(
        _ range: (start: SubtitleTableTextPosition, end: SubtitleTableTextPosition)?
    ) {
        let previousSelection = textSelection
        if let range, range.start < range.end {
            textSelection.begin(at: range.start)
            textSelection.updateFocus(to: range.end)
        } else {
            textSelection.clear()
        }
        invalidateTextSelectionChange(from: previousSelection)
    }

    func clearTextSelection() {
        cancelPendingTextInteraction()
        let previousSelection = textSelection
        textSelection.clear()
        invalidateTextSelectionChange(from: previousSelection)
        WorkbenchStaticTextSelectionCoordinator.shared.handleTableTextInvalidated(for: self)
    }

    func textSelectionProjection(
        _ selection: SubtitleTableTextSelectionState,
        for row: SubtitleTableTextRow
    ) -> TextSelectionRowProjection {
        guard let range = selection.orderedRange,
              range.start.row <= row,
              row <= range.end.row
        else {
            return .none
        }
        if range.start.row == row, range.end.row == row {
            return .bounded(range.start, range.end)
        }
        if range.start.row == row {
            return .from(range.start)
        }
        if range.end.row == row {
            return .through(range.end)
        }
        return .full
    }

    func invalidateTextSelectionChange(
        from previousSelection: SubtitleTableTextSelectionState
    ) {
        guard previousSelection != textSelection else { return }

        if textSelectionProjection(previousSelection, for: .header) !=
            textSelectionProjection(textSelection, for: .header)
        {
            headerView?.invalidateHeaderTextSelection()
        }

        guard let documentView,
              let visibleRows = visibleRowRange()
        else {
            return
        }
        for row in visibleRows where
            textSelectionProjection(previousSelection, for: .body(row)) !=
            textSelectionProjection(textSelection, for: .body(row))
        {
            documentView.setNeedsDisplay(
                rectForRow(row, width: documentView.bounds.width)
            )
        }
    }

    // MARK: - Clipboard Copy

    func canCopyTableTextSelection(for flowSelection: SubtitleTableTextSelectionState) -> Bool {
        guard isEligibleForFlowSelection(forCopy: true),
              flowSelection.hasSelection,
              let columns = copyColumnsIfAvailable(),
              !columns.isEmpty
        else {
            return false
        }
        let request = SubtitleTableTextCopyRequest(
            selection: flowSelection,
            columns: columns,
            rowCount: rowCount,
            showsCueGroup: showsCueGroup
        )
        return request.includesHeader || !request.bodyRowRange.isEmpty
    }

    func copyColumnsIfAvailable() -> [SubtitleTableTextCopyColumn]? {
        let cols = visibleTextColumnOrder().map {
            SubtitleTableTextCopyColumn(id: $0, title: headerTitle(for: $0))
        }
        return cols.isEmpty ? nil : cols
    }

    @discardableResult
    func copyTableTextSelection(
        _ selection: SubtitleTableTextSelectionState? = nil,
        leadingStaticText: String? = nil,
        to pasteboard: NSPasteboard = .general
    ) -> Bool {
        let resolvedSelection = selection ?? textSelection
        guard isEnabled,
              !isSelectionMode,
              resolvedSelection.hasSelection,
              let columns = copyColumnsIfAvailable(),
              !columns.isEmpty
        else {
            return false
        }
        let request = SubtitleTableTextCopyRequest(
            selection: resolvedSelection,
            columns: columns,
            rowCount: rowCount,
            showsCueGroup: showsCueGroup
        )
        guard request.includesHeader || !request.bodyRowRange.isEmpty else {
            return false
        }

        textCopyTask?.cancel()
        textCopyTask = nil
        let initialPasteboardChangeCount = pasteboard.changeCount
        if request.bodyRowRange.isEmpty {
            let builder = SubtitleTableTextCopyBuilder(request: request)
            guard pasteboard.changeCount == initialPasteboardChangeCount else { return false }
            return SubtitleTableClipboard.copy(
                representations: SubtitleTableClipboard.combine(
                    staticText: leadingStaticText,
                    tableRepresentations: builder.representations
                ),
                to: pasteboard
            )
        }

        let syncRows = request.bodyRowRange.compactMap(rowProvider)
        if syncRows.count == request.bodyRowRange.count {
            var builder = SubtitleTableTextCopyBuilder(request: request)
            builder.append(rows: syncRows, startingAt: request.bodyRowRange.lowerBound)
            guard pasteboard.changeCount == initialPasteboardChangeCount else { return false }
            return SubtitleTableClipboard.copy(
                representations: SubtitleTableClipboard.combine(
                    staticText: leadingStaticText,
                    tableRepresentations: builder.representations
                ),
                to: pasteboard
            )
        }

        guard let loader = loadRowsForTextCopy else {
            return false
        }
        let capturedRowProvider = rowProvider
        let staticSnapshot = leadingStaticText
        textCopyTask = Task { @MainActor in
            var builder = SubtitleTableTextCopyBuilder(request: request)
            let batchSize = 512
            var batchStart = request.bodyRowRange.lowerBound
            while batchStart < request.bodyRowRange.upperBound {
                guard !Task.isCancelled else { return }
                let batchEnd = min(batchStart + batchSize, request.bodyRowRange.upperBound)
                let batchRange = batchStart..<batchEnd
                let loadedRows = batchRange.compactMap(capturedRowProvider)
                let rows = loadedRows.count == batchRange.count
                    ? loadedRows
                    : await loader(batchRange)
                guard let rows,
                      rows.count == batchRange.count,
                      !Task.isCancelled
                else {
                    return
                }
                builder.append(rows: rows, startingAt: batchStart)
                batchStart = batchEnd
            }
            guard !Task.isCancelled,
                  pasteboard.changeCount == initialPasteboardChangeCount
            else {
                return
            }
            _ = SubtitleTableClipboard.copy(
                representations: SubtitleTableClipboard.combine(
                    staticText: staticSnapshot,
                    tableRepresentations: builder.representations
                ),
                to: pasteboard
            )
        }
        return true
    }
}
