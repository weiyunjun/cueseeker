import AppKit
import CueSeekerCore

extension SubtitleTableView.Coordinator {
    struct HeaderTextFragmentLayout {
        let columnID: String
        let columnIndex: Int
        let cellRect: CGRect
        let fragment: SubtitleTableTextFragmentLayout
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

    func headerTextFragments() -> [HeaderTextFragmentLayout] {
        guard let headerView else { return [] }
        let columnIDs = visibleTextColumnOrder()
        let layout = headerColumnLayoutForRendering(
            viewportWidth: headerView.bounds.width,
            height: headerView.bounds.height
        )
        return columnIDs.enumerated().compactMap { columnIndex, columnID in
            guard let cellRect = layout.rect(for: columnID) else { return nil }
            let fragment = textLayout.headerFragment(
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

    func headerSelectableTextTopY(fragments: [HeaderTextFragmentLayout]) -> CGFloat? {
        guard !fragments.isEmpty else { return nil }
        let nonEmptyTopY = fragments
            .filter { $0.fragment.attributed.length > 0 }
            .map { textLayout.bounds(for: $0.fragment).minY }
            .min()
        return nonEmptyTopY ?? fragments.map { textLayout.bounds(for: $0.fragment).minY }.min()
    }

    func resolvedUTF16Offset(
        in fragment: SubtitleTableTextFragmentLayout,
        at point: CGPoint,
        requiresTextHit: Bool
    ) -> Int {
        let lookupPoint: CGPoint
        if requiresTextHit {
            lookupPoint = point
        } else {
            let bounds = textLayout.bounds(for: fragment)
            lookupPoint = CGPoint(
                x: point.x,
                y: min(
                    max(bounds.minY, point.y),
                    max(bounds.minY, bounds.maxY.nextDown)
                )
            )
        }
        textLayout.update(with: fragment)
        return textLayout.utf16Offset(at: lookupPoint, origin: fragment.origin)
    }

    func headerTextPosition(
        at point: CGPoint,
        requiresTextHit: Bool
    ) -> SubtitleTableTextPosition? {
        let fragments = headerTextFragments()
        let candidate: HeaderTextFragmentLayout?
        if requiresTextHit {
            candidate = fragments.first {
                textLayout.containsText(in: $0.fragment, at: point)
            }
        } else {
            guard !fragments.isEmpty else { return nil }
            if let topY = headerSelectableTextTopY(fragments: fragments),
               point.y < topY
            {
                return SubtitleTableTextPosition(
                    row: .header,
                    columnIndex: 0,
                    utf16Offset: 0
                )
            }
            candidate = fragments.min { lhs, rhs in
                squaredDistance(from: point, to: lhs.cellRect) <
                    squaredDistance(from: point, to: rhs.cellRect)
            }
        }
        guard let candidate else { return nil }
        return SubtitleTableTextPosition(
            row: .header,
            columnIndex: candidate.columnIndex,
            utf16Offset: resolvedUTF16Offset(
                in: candidate.fragment,
                at: point,
                requiresTextHit: requiresTextHit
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
            textLayout.update(with: item.fragment)
            drawSelectionBackground(
                selectedRange,
                with: textLayout,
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

    func displayedCueTexts(for model: SubtitleTableRow) -> [String] {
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

    func textPosition(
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
        let fragments = textFragments(row: row, columnID: columnID, rowRect: rowRect)
        if fragments.isEmpty {
            guard !requiresTextHit,
                  selectableText(for: columnID, model: model).isEmpty
            else {
                return nil
            }
            return SubtitleTableTextPosition(
                row: .body(row),
                columnIndex: columnIndex,
                utf16Offset: 0
            )
        }

        let candidate: SubtitleTableTextFragmentLayout?
        if requiresTextHit {
            candidate = fragments.first {
                textLayout.containsText(in: $0, at: point)
            }
        } else {
            candidate = fragments.min { lhs, rhs in
                squaredDistance(from: point, to: textLayout.bounds(for: lhs))
                    < squaredDistance(from: point, to: textLayout.bounds(for: rhs))
            }
        }
        guard let candidate else { return nil }
        let localOffset = resolvedUTF16Offset(
            in: candidate,
            at: point,
            requiresTextHit: requiresTextHit
        )
        return SubtitleTableTextPosition(
            row: .body(row),
            columnIndex: columnIndex,
            utf16Offset: candidate.logicalUTF16Range.location + localOffset
        )
    }

    var hasVisibleHeaderView: Bool {
        guard showsHeader, let headerView, !headerView.isHidden else {
            return false
        }
        return headerView.bounds.width > 0 && headerView.bounds.height > 0
    }

    func rowSelectableTextTopY(row: Int, rowRect: CGRect) -> CGFloat {
        let topY = visibleTextColumnOrder().flatMap { columnID in
            textFragments(row: row, columnID: columnID, rowRect: rowRect)
                .filter { $0.attributed.length > 0 }
                .map { textLayout.bounds(for: $0).minY }
        }.min()
        return topY ?? rowRect.minY
    }

    func endOfBodyRowTextPosition(row: Int) -> SubtitleTableTextPosition? {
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
                let rawTopY = rowSelectableTextTopY(row: firstRow, rowRect: firstRowRect)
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
                return squaredDistance(from: resolvedPoint, to: lhsRect) <
                    squaredDistance(from: resolvedPoint, to: rhsRect)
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

    func projectedHeaderTextPosition(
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

    func headerPointProjectsToHeader(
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

    func squaredDistance(from point: CGPoint, to rect: CGRect) -> CGFloat {
        let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
        let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
        return dx * dx + dy * dy
    }

    // MARK: - Multi-Click Word & Row Selection

    func multiClickLocalUTF16Range(
        in fragments: [SubtitleTableTextFragmentLayout],
        fullUTF16Length: Int,
        at point: CGPoint,
        clickCount: Int
    ) -> (start: Int, end: Int)? {
        guard let fragment = fragments.first(where: {
            textLayout.containsText(in: $0, at: point)
        }) else {
            return nil
        }
        textLayout.update(with: fragment)
        if clickCount >= 3 {
            guard fullUTF16Length > 0 else { return nil }
            return (0, fullUTF16Length)
        }
        guard let wordRange = textLayout.doubleClickUTF16Range(
            at: point,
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
                  textLayout.containsText(in: $0.fragment, at: point)
              }),
              let range = multiClickLocalUTF16Range(
                  in: [item.fragment],
                  fullUTF16Length: item.fragment.logicalUTF16Range.length,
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
        let fragments = textFragments(row: row, columnID: columnID, rowRect: rowRect)
        guard let range = multiClickLocalUTF16Range(
            in: fragments,
            fullUTF16Length: (selectableText(for: columnID, model: model) as NSString).length,
            at: point,
            clickCount: clickCount
        ) else {
            return nil
        }
        return (
            SubtitleTableTextPosition(row: .body(row), columnIndex: columnIndex, utf16Offset: range.start),
            SubtitleTableTextPosition(row: .body(row), columnIndex: columnIndex, utf16Offset: range.end)
        )
    }
}
