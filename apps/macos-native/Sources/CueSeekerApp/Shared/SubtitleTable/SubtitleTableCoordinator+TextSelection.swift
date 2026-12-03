import AppKit
import CueSeekerCore

extension SubtitleTableView.Coordinator {
    private struct HeaderTextFragmentLayout {
        let columnID: String
        let columnIndex: Int
        let cellRect: CGRect
        let fragment: SubtitleTableTextFragmentLayout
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

    private func horizontalClampedDataWindowPoint(_ windowPoint: CGPoint) -> CGPoint? {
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

    private func endOfHeaderTextPosition() -> SubtitleTableTextPosition? {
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
        return (containerRect, headerRect, bodyRect, usesExternalPageChrome)
    }

    func didAutoScrollFromFlowCoordinator() {
        layoutPageChrome()
        syncMountedRowsForVerticalScroll()
        pageScrollbar?.metricsDidChange()
        refreshHeaderForHorizontalScrollIfNeeded()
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
    ) -> SubtitleTableTextSelectionRowProjection {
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

    private func invalidateTextSelectionChange(
        from previousSelection: SubtitleTableTextSelectionState
    ) {
        guard previousSelection != textSelection else { return }

        if textSelectionProjection(previousSelection, for: .header) !=
            textSelectionProjection(textSelection, for: .header)
        {
            headerView?.invalidateHeaderTextSelection()
        }

        guard let documentView else {
            return
        }
        let changedRows = documentView.mountedRowIndices.compactMap { row -> Int? in
            textSelectionProjection(previousSelection, for: .body(row)) !=
                textSelectionProjection(textSelection, for: .body(row))
                ? row
                : nil
        }
        invalidateRows(changedRows)
    }

    // MARK: - Header Text Positions & Selection Drawing

    func headerTitle(for columnID: String) -> String {
        switch columnID {
        case "dateAdded":
            return columns.dateAddedHeader
        case "display":
            return columns.displayTitleHeader
        case "time":
            return columns.timeHeader
        case "cues":
            return columns.cuesHeader
        case "language":
            return columns.languageHeader
        default:
            return ""
        }
    }

    private func headerTextFragments() -> [HeaderTextFragmentLayout] {
        guard let headerView else { return [] }
        let columnIDs = visibleTextColumnOrder()
        let layout = headerColumnLayoutForRendering(
            viewportWidth: headerView.bounds.width,
            height: headerView.bounds.height
        )
        return columnIDs.enumerated().compactMap { columnIndex, columnID in
            guard let cellRect = layout.rect(for: columnID) else { return nil }
            let fragment = headerTextLayout.headerFragment(
                title: headerTitle(for: columnID),
                in: cellRect
            )
            return HeaderTextFragmentLayout(
                columnID: columnID,
                columnIndex: columnIndex,
                cellRect: cellRect,
                fragment: fragment
            )
        }
    }

    private func headerSelectableTextVerticalBounds(
        for fragments: [SubtitleTableTextFragmentLayout]
    ) -> (minY: CGFloat, maxY: CGFloat)? {
        var minY = CGFloat.greatestFiniteMagnitude
        var maxY = -CGFloat.greatestFiniteMagnitude
        for fragment in fragments where fragment.attributed.length > 0 {
            let rect = headerTextLayout.bounds(for: fragment)
            guard !rect.isNull, !rect.isEmpty else { continue }
            minY = min(minY, rect.minY)
            maxY = max(maxY, rect.maxY)
        }
        guard minY <= maxY else { return nil }
        return (minY, maxY)
    }

    private func resolvedHeaderUTF16Offset(
        in fragment: SubtitleTableTextFragmentLayout,
        at point: CGPoint
    ) -> Int {
        headerTextLayout.update(with: fragment)
        return headerTextLayout.utf16Offset(at: point, origin: fragment.origin)
    }

    func headerTextPosition(
        at point: CGPoint,
        requiresTextHit: Bool
    ) -> SubtitleTableTextPosition? {
        let fragments = headerTextFragments()
        let candidate: HeaderTextFragmentLayout?
        if requiresTextHit {
            candidate = fragments.first {
                headerTextLayout.containsText(in: $0.fragment, at: point)
            }
        } else {
            guard !fragments.isEmpty else { return nil }
            if let headerView, point.y < headerView.bounds.minY {
                return SubtitleTableTextPosition(
                    row: .header,
                    columnIndex: 0,
                    utf16Offset: 0
                )
            }
            candidate = fragments.min { lhs, rhs in
                horizontalDistance(from: point.x, to: lhs.cellRect) <
                    horizontalDistance(from: point.x, to: rhs.cellRect)
            }
        }
        guard let candidate else { return nil }
        return SubtitleTableTextPosition(
            row: .header,
            columnIndex: candidate.columnIndex,
            utf16Offset: resolvedHeaderUTF16Offset(
                in: candidate.fragment,
                at: point
            )
        )
    }

    func isHeaderTextHitForInteraction(at point: CGPoint) -> Bool {
        headerTextPosition(at: point, requiresTextHit: true) != nil
    }

    func drawHeaderTextSelectionBackground(in dirtyRect: CGRect) {
        guard textSelection.hasSelection else { return }
        for item in headerTextFragments() where item.fragment.clipRect.intersects(dirtyRect) {
            let title = item.fragment.attributed.string
            guard let selectedRange = textSelection.selectedUTF16Range(
                row: .header,
                columnIndex: item.columnIndex,
                utf16Length: (title as NSString).length
            ) else {
                continue
            }
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath.clip(item.fragment.clipRect)
            headerTextLayout.update(with: item.fragment)
            drawSelectionBackground(
                selectedRange,
                with: headerTextLayout,
                at: item.fragment.origin
            )
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    // MARK: - Body Text Strings & Window/Document Hit-Testing

    func text(for columnID: String, model: SubtitleTableRow) -> String {
        switch columnID {
        case "dateAdded":
            return model.dateAdded
        case "display":
            return model.displayTitle
        case "time":
            return model.timeRange
        case "cues":
            return model.cues
        case "language":
            return model.tags.map(\.label).joined(separator: ", ")
        default:
            return ""
        }
    }

    private func displayedCueTexts(for model: SubtitleTableRow) -> [String] {
        [model.primaryCueText] + (showsCueGroup ? model.additionalCueTexts : [])
    }

    func selectableText(for columnID: String, model: SubtitleTableRow) -> String {
        if columnID == "cues" {
            return displayedCueTexts(for: model).joined(separator: "\n")
        }
        return text(for: columnID, model: model)
    }

    func selectedUTF16Range(
        row: Int,
        columnID: String,
        text: String
    ) -> NSRange? {
        guard textSelection.hasSelection else { return nil }
        guard let columnIndex = visibleTextColumnOrder().firstIndex(of: columnID) else {
            return nil
        }
        return textSelection.selectedUTF16Range(
            row: .body(row),
            columnIndex: columnIndex,
            utf16Length: (text as NSString).length
        )
    }

    private func utf16Offset(
        in fragments: [SubtitleTableCachedFragment],
        fullUTF16Length: Int,
        at localPoint: CGPoint
    ) -> Int {
        let boxes: [(fragment: SubtitleTableCachedFragment, bounds: CGRect)] = fragments.compactMap { fragment in
            guard let rect = fragment.unionUsedRect else { return nil }
            return (fragment, rect)
        }
        guard let first = boxes.first, let last = boxes.last else { return 0 }
        if localPoint.y < first.bounds.minY {
            return 0
        }
        if localPoint.y > last.bounds.maxY {
            return fullUTF16Length
        }
        for box in boxes {
            if localPoint.y < box.bounds.minY {
                return box.fragment.logicalUTF16Range.location
            }
            if localPoint.y <= box.bounds.maxY {
                return box.fragment.logicalUTF16Range.location
                    + box.fragment.layout.utf16Offset(
                        at: localPoint,
                        origin: box.fragment.origin
                    )
            }
        }
        return fullUTF16Length
    }

    private func textPosition(
        row: Int,
        columnID: String,
        point: CGPoint,
        requiresTextHit: Bool
    ) -> SubtitleTableTextPosition? {
        guard let documentView,
              let columnIndex = visibleTextColumnOrder().firstIndex(of: columnID),
              let model = rowProvider(row)
        else {
            return nil
        }
        let rowRect = rectForRow(row, width: documentView.bounds.width)
        let localPoint = CGPoint(x: point.x, y: point.y - rowRect.minY)
        let fragments = resolvedRowLayout(
            for: row,
            documentWidth: documentView.bounds.width
        )?.columnFragments[columnID] ?? []
        let fullText = selectableText(for: columnID, model: model)
        if fragments.isEmpty {
            guard !requiresTextHit, fullText.isEmpty else {
                return nil
            }
            return SubtitleTableTextPosition(
                row: .body(row),
                columnIndex: columnIndex,
                utf16Offset: 0
            )
        }

        if requiresTextHit {
            guard let candidate = fragments.first(where: {
                $0.containsText(at: localPoint)
            }) else {
                return nil
            }
            let localOffset = candidate.layout.utf16Offset(
                at: localPoint,
                origin: candidate.origin
            )
            return SubtitleTableTextPosition(
                row: .body(row),
                columnIndex: columnIndex,
                utf16Offset: candidate.logicalUTF16Range.location + localOffset
            )
        }

        let offset = utf16Offset(
            in: fragments,
            fullUTF16Length: (fullText as NSString).length,
            at: localPoint
        )
        return SubtitleTableTextPosition(
            row: .body(row),
            columnIndex: columnIndex,
            utf16Offset: offset
        )
    }

    private var hasVisibleHeaderView: Bool {
        guard showsHeader, let headerView, !headerView.isHidden else {
            return false
        }
        return headerView.bounds.width > 0 && headerView.bounds.height > 0
    }

    private func rowSelectableTextVerticalBounds(
        row: Int,
        rowRect: CGRect
    ) -> (minY: CGFloat, maxY: CGFloat)? {
        guard let localBounds = resolvedRowLayout(
            for: row,
            documentWidth: rowRect.width
        )?.selectableTextVerticalBounds else {
            return nil
        }
        return (
            minY: rowRect.minY + localBounds.minY,
            maxY: rowRect.minY + localBounds.maxY
        )
    }

    private func endOfBodyRowTextPosition(row: Int) -> SubtitleTableTextPosition? {
        let columnIDs = visibleTextColumnOrder()
        guard let lastColumnID = columnIDs.last else { return nil }
        let utf16Length: Int
        if let model = rowProvider(row) {
            utf16Length = (selectableText(for: lastColumnID, model: model) as NSString).length
        } else {
            utf16Length = 0
        }
        return SubtitleTableTextPosition(
            row: .body(row),
            columnIndex: columnIDs.count - 1,
            utf16Offset: utf16Length
        )
    }

    func textPosition(
        atDocumentPoint point: CGPoint,
        requiresTextHit: Bool
    ) -> SubtitleTableTextPosition? {
        guard let documentView else {
            return nil
        }
        let columnIDs = visibleTextColumnOrder()
        guard !columnIDs.isEmpty else {
            return nil
        }
        let resolvedPoint: CGPoint
        let row: Int
        if requiresTextHit {
            guard let exactRow = rowAtDocumentPoint(point) else { return nil }
            resolvedPoint = point
            row = exactRow
        } else {
            guard rowCount > 0 else {
                guard hasVisibleHeaderView else { return nil }
                if let headerView {
                    let headerPoint = headerView.convert(documentView.convert(point, to: nil), from: nil)
                    if headerPoint.y >= headerView.bounds.maxY {
                        return endOfHeaderTextPosition()
                    }
                }
                return projectedHeaderTextPosition(forDocumentPoint: point)
            }
            let visibleRect = currentTableBodyVisibleRect
            if !hasVisibleHeaderView {
                let firstRow = (!visibleRect.isEmpty ? visibleRowRange(in: visibleRect)?.lowerBound : nil) ?? 0
                let firstRowRect = rectForRow(firstRow, width: documentView.bounds.width)
                let rawTopY = rowSelectableTextVerticalBounds(row: firstRow, rowRect: firstRowRect)?.minY
                    ?? firstRowRect.minY
                let topBoundaryY = visibleRect.isEmpty ? rawTopY : max(visibleRect.minY, rawTopY)
                if point.y < topBoundaryY {
                    return SubtitleTableTextPosition(
                        row: .body(firstRow),
                        columnIndex: 0,
                        utf16Offset: 0
                    )
                }
            }
            let bottomRow = (!visibleRect.isEmpty ? visibleRowRange(in: visibleRect)?.upperBound : nil)
                .map { max(0, $0 - 1) } ?? (rowCount - 1)
            let bottomRowRect = rectForRow(bottomRow, width: documentView.bounds.width)
            if visibleRect.isEmpty || bottomRowRect.minY < visibleRect.maxY {
                let bottomBoundaryY = visibleRect.isEmpty
                    ? bottomRowRect.maxY
                    : min(visibleRect.maxY, bottomRowRect.maxY)
                if point.y >= bottomBoundaryY {
                    return endOfBodyRowTextPosition(row: bottomRow)
                }
            }
            if visibleRect.isEmpty {
                resolvedPoint = CGPoint(x: point.x, y: max(rowsOriginY, point.y))
            } else {
                resolvedPoint = CGPoint(
                    x: min(max(visibleRect.minX, point.x), visibleRect.maxX.nextDown),
                    y: min(
                        max(max(rowsOriginY, visibleRect.minY), point.y),
                        max(rowsOriginY, visibleRect.maxY.nextDown)
                    )
                )
            }
            row = rowHeightCache.rowIndex(
                atY: max(0, resolvedPoint.y - rowsOriginY)
            )
        }
        let rowRect = rectForRow(row, width: documentView.bounds.width)
        let columnID: String?
        if requiresTextHit {
            columnID = columnIDs.first(where: {
                dataCellRect(columnID: $0, rowRect: rowRect)?.contains(resolvedPoint) == true
            })
        } else {
            columnID = columnIDs.min { lhs, rhs in
                let lhsRect = dataCellRect(columnID: lhs, rowRect: rowRect) ?? .zero
                let rhsRect = dataCellRect(columnID: rhs, rowRect: rowRect) ?? .zero
                return horizontalDistance(from: resolvedPoint.x, to: lhsRect) <
                    horizontalDistance(from: resolvedPoint.x, to: rhsRect)
            }
        }
        guard let columnID else {
            return nil
        }
        return textPosition(
            row: row,
            columnID: columnID,
            point: resolvedPoint,
            requiresTextHit: requiresTextHit
        )
    }

    private func projectedHeaderTextPosition(
        forDocumentPoint point: CGPoint
    ) -> SubtitleTableTextPosition? {
        guard let documentView, let headerView else { return nil }
        let windowPoint = documentView.convert(point, to: nil)
        var headerPoint = headerView.convert(windowPoint, from: nil)
        headerPoint.x = min(
            max(headerView.bounds.minX, headerPoint.x),
            headerView.bounds.maxX.nextDown
        )
        headerPoint.y = headerView.bounds.midY
        return headerTextPosition(at: headerPoint, requiresTextHit: false)
    }

    func textPosition(
        atWindowPoint windowPoint: CGPoint,
        requiresTextHit: Bool
    ) -> SubtitleTableTextPosition? {
        let projectedPoint = requiresTextHit
            ? windowPoint
            : (horizontalClampedDataWindowPoint(windowPoint) ?? windowPoint)
        if hasVisibleHeaderView, let headerView {
            let headerPoint = headerView.convert(projectedPoint, from: nil)
            if requiresTextHit {
                if headerView.bounds.contains(headerPoint) {
                    return headerTextPosition(at: headerPoint, requiresTextHit: true)
                }
            } else if headerPointProjectsToHeader(headerPoint, in: headerView) {
                return headerTextPosition(at: headerPoint, requiresTextHit: false)
            }
        }

        guard let documentView else { return nil }
        let point = documentView.convert(projectedPoint, from: nil)
        if !requiresTextHit, currentTableBodyVisibleRect.isEmpty {
            return nil
        }
        return textPosition(
            atDocumentPoint: point,
            requiresTextHit: requiresTextHit
        )
    }

    private func headerPointProjectsToHeader(
        _ headerPoint: CGPoint,
        in headerView: NSView
    ) -> Bool {
        if headerPoint.y < headerView.bounds.maxY {
            return true
        }
        guard rowCount > 0, documentView != nil else {
            return true
        }
        return currentTableBodyVisibleRect.isEmpty
    }

    func resolvedArmedDragAnchor(
        _ anchor: SubtitleTableTextPosition,
        startWindowPoint: CGPoint,
        focusWindowPoint: CGPoint,
        focusPosition: SubtitleTableTextPosition?
    ) -> SubtitleTableTextPosition {
        let dragsBelowAnchorRow: Bool
        let dragsAboveAnchorRow: Bool
        if let focusPosition {
            dragsBelowAnchorRow = focusPosition.row > anchor.row
            dragsAboveAnchorRow = focusPosition.row < anchor.row
        } else {
            dragsBelowAnchorRow = focusWindowPoint.y < startWindowPoint.y
            dragsAboveAnchorRow = focusWindowPoint.y > startWindowPoint.y
        }

        switch anchor.row {
        case .header:
            guard let headerView else { return anchor }
            let startPoint = headerView.convert(startWindowPoint, from: nil)
            guard headerView.bounds.contains(startPoint),
                  let textBounds = headerSelectableTextVerticalBounds(for: headerTextFragments().map(\.fragment))
            else {
                return anchor
            }
            if startPoint.y > textBounds.maxY, dragsBelowAnchorRow {
                return endOfHeaderTextPosition() ?? anchor
            }
            if startPoint.y < textBounds.minY, dragsAboveAnchorRow {
                return SubtitleTableTextPosition(row: .header, columnIndex: 0, utf16Offset: 0)
            }
            return anchor

        case .body(let row):
            guard let documentView, row >= 0, row < rowCount else { return anchor }
            let startPoint = documentView.convert(startWindowPoint, from: nil)
            let rowRect = rectForRow(row, width: documentView.bounds.width)
            guard rowRect.contains(startPoint),
                  let textBounds = rowSelectableTextVerticalBounds(row: row, rowRect: rowRect)
            else {
                return anchor
            }
            if startPoint.y > textBounds.maxY, dragsBelowAnchorRow {
                return endOfBodyRowTextPosition(row: row) ?? anchor
            }
            if startPoint.y < textBounds.minY, dragsAboveAnchorRow {
                return SubtitleTableTextPosition(row: .body(row), columnIndex: 0, utf16Offset: 0)
            }
            return anchor
        }
    }

    private func horizontalDistance(from x: CGFloat, to rect: CGRect) -> CGFloat {
        max(rect.minX - x, 0, x - rect.maxX)
    }

    // MARK: - Multi-Click Word & Row Selection

    private func multiClickHeaderUTF16Range(
        in fragment: SubtitleTableTextFragmentLayout,
        at point: CGPoint,
        clickCount: Int
    ) -> (start: Int, end: Int)? {
        guard headerTextLayout.containsText(in: fragment, at: point) else {
            return nil
        }
        headerTextLayout.update(with: fragment)
        if clickCount >= 3 {
            let length = fragment.logicalUTF16Range.length
            guard length > 0 else { return nil }
            return (0, length)
        }
        guard let wordRange = headerTextLayout.doubleClickUTF16Range(
            at: point,
            origin: fragment.origin
        ) else {
            return nil
        }
        let startOffset = fragment.logicalUTF16Range.location + wordRange.location
        return (startOffset, startOffset + wordRange.length)
    }

    private func multiClickCachedUTF16Range(
        in fragments: [SubtitleTableCachedFragment],
        fullUTF16Length: Int,
        at localPoint: CGPoint,
        clickCount: Int
    ) -> (start: Int, end: Int)? {
        guard let fragment = fragments.first(where: { $0.containsText(at: localPoint) }) else {
            return nil
        }
        if clickCount >= 3 {
            guard fullUTF16Length > 0 else { return nil }
            return (0, fullUTF16Length)
        }
        guard let wordRange = fragment.layout.doubleClickUTF16Range(
            at: localPoint,
            origin: fragment.origin
        ) else {
            return nil
        }
        let startOffset = fragment.logicalUTF16Range.location + wordRange.location
        return (startOffset, startOffset + wordRange.length)
    }

    func headerMultiClickSelectionRange(
        at point: CGPoint,
        clickCount: Int
    ) -> (start: SubtitleTableTextPosition, end: SubtitleTableTextPosition)? {
        guard clickCount >= 2,
              let item = headerTextFragments().first(where: {
                  headerTextLayout.containsText(in: $0.fragment, at: point)
              }),
              let range = multiClickHeaderUTF16Range(
                  in: item.fragment,
                  at: point,
                  clickCount: clickCount
              )
        else {
            return nil
        }
        return (
            SubtitleTableTextPosition(row: .header, columnIndex: item.columnIndex, utf16Offset: range.start),
            SubtitleTableTextPosition(row: .header, columnIndex: item.columnIndex, utf16Offset: range.end)
        )
    }

    func bodyStaticCellMultiClickSelectionRange(
        at point: CGPoint,
        clickCount: Int
    ) -> (start: SubtitleTableTextPosition, end: SubtitleTableTextPosition)? {
        guard clickCount >= 2,
              let documentView,
              let row = rowAtDocumentPoint(point),
              let model = rowProvider(row)
        else {
            return nil
        }
        let rowRect = rectForRow(row, width: documentView.bounds.width)
        let columnIDs = visibleTextColumnOrder()
        guard let columnIndex = columnIDs.firstIndex(where: {
            dataCellRect(columnID: $0, rowRect: rowRect)?.contains(point) == true
        }) else {
            return nil
        }
        let columnID = columnIDs[columnIndex]
        guard columnID != "cues" || model.cueState.isUnavailable else {
            return nil
        }
        let localPoint = CGPoint(x: point.x, y: point.y - rowRect.minY)
        let fragments = resolvedRowLayout(
            for: row,
            documentWidth: documentView.bounds.width
        )?.columnFragments[columnID] ?? []
        guard let range = multiClickCachedUTF16Range(
            in: fragments,
            fullUTF16Length: (selectableText(for: columnID, model: model) as NSString).length,
            at: localPoint,
            clickCount: clickCount
        ) else {
            return nil
        }
        return (
            SubtitleTableTextPosition(row: .body(row), columnIndex: columnIndex, utf16Offset: range.start),
            SubtitleTableTextPosition(row: .body(row), columnIndex: columnIndex, utf16Offset: range.end)
        )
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
        return request.hasCopyableText(rowProvider: rowProvider)
    }

    private func copyColumnsIfAvailable() -> [SubtitleTableTextCopyColumn]? {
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
        guard request.hasCopyableText(rowProvider: rowProvider)
            || (leadingStaticText?.isEmpty == false)
        else {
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
