import AppKit
import CueSeekerCore

extension SubtitleTableView.Coordinator {
    // MARK: - Visible Body Drawing

    func drawRows(in dirtyRect: CGRect) {
        guard let documentView else { return }
        documentView.effectiveAppearance.performAsCurrentDrawingAppearance {
            NSGraphicsContext.saveGraphicsState()
            drawRowsNow(in: dirtyRect)
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    private func drawRowsNow(in dirtyRect: CGRect) {
        let viewportDirtyRect = dirtyRect.intersection(currentTableBodyVisibleRect)
        // The table is a surface of its own, one step above the page. The
        // container stays the page: on a detail page it also holds the
        // page chrome, so the body paints its own background.
        if !viewportDirtyRect.isNull {
            WorkbenchRedesignColors.NS.bgSurface.setFill()
            viewportDirtyRect.fill()
        }
        guard rowCount > 0,
              let documentView,
              !viewportDirtyRect.isNull,
              let range = visibleRowRange(in: viewportDirtyRect)
        else {
            return
        }

        NSBezierPath(rect: viewportDirtyRect).addClip()
        let radius = WorkbenchControlMetrics.redesignCornerRadius
        let occupiedBodyMaxY = min(
            currentTableBodyVisibleRect.maxY,
            rowsOriginY + rowHeightCache.totalHeight
        )
        let occupiedBodyHeight = max(
            0,
            occupiedBodyMaxY - currentTableBodyVisibleRect.minY
        )
        if occupiedBodyHeight > 0 {
            NSBezierPath(
                roundedRect: CGRect(
                    x: currentTableBodyVisibleRect.minX,
                    y: currentTableBodyVisibleRect.minY - radius,
                    width: currentTableBodyVisibleRect.width,
                    height: occupiedBodyHeight + radius
                ),
                xRadius: radius,
                yRadius: radius
            ).addClip()
        }
        var drawnRows = 0
        for row in range {
            let rowRect = rectForRow(row, width: documentView.bounds.width)
            guard rowRect.intersects(viewportDirtyRect) else { continue }
            drawnRows += 1
            drawRowBackground(row: row, rect: rowRect)
            drawCellTexts(row: row, rowRect: rowRect)
        }
        DebugInteractionLatencyProbe.recordTableRowsDrawn(window: diagnosticWindowLabel, count: drawnRows)
    }

    private func drawRowBackground(row: Int, rect: CGRect) {
        if let backgroundColor = rowBackgroundColor(row: row) {
            backgroundColor.setFill()
            rect.fill()
        }

        guard shouldDrawRowBottomDivider(row: row) else { return }

        WorkbenchRedesignColors.NS.borderDivider.setStroke()
        let path = NSBezierPath()
        path.move(to: NSPoint(x: rect.minX, y: rect.maxY - 0.5))
        path.line(to: NSPoint(x: rect.maxX, y: rect.maxY - 0.5))
        path.lineWidth = 1
        path.stroke()
    }

    private func shouldDrawRowBottomDivider(row: Int) -> Bool {
        guard row >= 0, row < rowCount else { return false }
        return row < rowCount - 1
    }

    private func rowBackgroundColor(row: Int) -> NSColor? {
        if isSelectionMode, selection.isRowSelected(row) {
            return WorkbenchRedesignColors.NS.tableRowSelected
        }
        guard hoveredRow == row else { return nil }
        return WorkbenchRedesignColors.NS.tableRowHover
    }

    private func drawCellTexts(row: Int, rowRect: CGRect) {
        let model = rowProvider(row)
        let isUnavailable = model?.cueState.isUnavailable == true
        let layout = tableColumnLayout(contentWidth: rowRect.width, height: rowRect.height)
        let measurement = resolvedMeasurement(for: row, rowRect: rowRect)

        let isRowCheckboxAccessibilityFocused = accessibilityFocusedSlot == .rowCheckbox(row)
        if !isUnavailable && (isSelectionMode || hoveredRow == row || isRowCheckboxAccessibilityFocused) {
            let checkboxState: WorkbenchCheckboxState = selection.isRowSelected(row) ? .checked : .unchecked
            WorkbenchCheckboxDrawing.draw(
                state: checkboxState,
                isEnabled: isEnabled,
                in: checkboxRect(forRowRect: rowRect),
                isFocused: isRowCheckboxAccessibilityFocused
            )
        } else if !isUnavailable, let indexNumber = displayIndex(forRow: row, model: model) {
            drawIndex(indexNumber, in: rowColumnRect(layout.indexRect, rowRect: rowRect))
        }

        guard let model else {
            drawRowActionButton(row: row, rowRect: rowRect, layout: layout)
            return
        }

        let hasTextSelection = textSelection.hasSelection
        for columnID in visibleTextColumnOrder() {
            guard let cellRect = dataCellRect(
                columnID: columnID,
                rowRect: rowRect,
                layout: layout
            ) else {
                continue
            }
            let selectedRange = hasTextSelection
                ? selectedUTF16Range(
                    row: row,
                    columnID: columnID,
                    text: selectableText(for: columnID, model: model)
                )
                : nil
            switch columnID {
            case "cues":
                let fragments = cueTextFragments(
                    model: model,
                    in: cellRect,
                    measurement: measurement
                )
                let isCuesHovered = isCuesCellHovered(row: row, isUnavailable: isUnavailable)
                drawTextFragments(
                    fragments,
                    clipRect: cellRect,
                    selectedRange: selectedRange,
                    underlineColor: isCuesHovered
                        ? { self.cueHoverUnderlineColor(for: $0, model: model) }
                        : nil
                )
                if !isSelectionMode,
                   !isUnavailable,
                   accessibilityFocusedSlot == .rowCueText(row),
                   let cueHoverRect = fragmentsContentHoverRect(fragments, in: cellRect)
                {
                    let expansion = WorkbenchControlMetrics.redesignFocusRingPathExpansion
                    let focusRect = cueHoverRect.insetBy(dx: -expansion, dy: -expansion)
                    let focusPath = NSBezierPath(
                        roundedRect: focusRect,
                        xRadius: SubtitleTableMetrics.tableCellHoverRadius + expansion,
                        yRadius: SubtitleTableMetrics.tableCellHoverRadius + expansion
                    )
                    WorkbenchRedesignColors.NS.focusRing.setStroke()
                    focusPath.lineWidth = WorkbenchControlMetrics.redesignFocusRingWidth
                    focusPath.stroke()
                }
                drawCueStateIndicator(
                    row: row,
                    model: model,
                    cuesRect: cellRect,
                    measurement: measurement
                )
                drawRowActionButton(row: row, rowRect: rowRect, layout: layout)
            case "language":
                drawTags(
                    model.tags,
                    in: cellRect,
                    trailing: SubtitleTableMetrics.trailingInset,
                    isMuted: isUnavailable,
                    selectedRange: selectedRange
                )
            default:
                let fragments = cellTextFragments(
                    model: model,
                    columnID: columnID,
                    cellRect: cellRect,
                    measurement: measurement
                )
                drawTextFragments(
                    fragments,
                    clipRect: cellRect,
                    selectedRange: selectedRange
                )
            }
        }
    }

    // MARK: - Cell Sub-Element Drawing

    private func displayIndex(forRow row: Int, model: SubtitleTableRow?) -> Int? {
        guard row >= 0, row < rowCount else { return nil }
        if model?.cueState.isUnavailable == true || selection.unselectableRows.contains(row) {
            return nil
        }
        if let displayIndexProvider {
            return displayIndexProvider(row)
        }
        if let displayIndex = model?.displayIndex {
            return displayIndex
        }
        var count = 0
        for index in 0...row where rowProvider(index)?.cueState.isUnavailable != true {
            count += 1
        }
        return count > 0 ? count : nil
    }

    private func drawIndex(_ number: Int, in rect: CGRect) {
        textLayout.update(
            attributedString: SubtitleTableText.index(number),
            width: rect.width
        )
        let yOffset = rect.minY + (rect.height - textLayout.usedHeight) / 2
        textLayout.draw(at: CGPoint(x: rect.minX, y: yOffset))
    }

    private func localSelectionRange(
        _ selectedRange: NSRange?,
        in logicalRange: NSRange
    ) -> NSRange? {
        guard let selectedRange else { return nil }
        let intersection = NSIntersectionRange(selectedRange, logicalRange)
        guard intersection.length > 0 else { return nil }
        return NSRange(
            location: intersection.location - logicalRange.location,
            length: intersection.length
        )
    }

    func drawSelectionBackground(
        _ range: NSRange?,
        with layout: SubtitleTextLayout,
        at origin: CGPoint
    ) {
        guard let range, range.length > 0 else { return }
        NSColor.selectedTextBackgroundColor.setFill()
        for rect in layout.selectionRects(
            forUTF16Range: range,
            at: origin
        ) {
            rect.fill()
        }
    }

    private func drawTextFragments(
        _ fragments: [SubtitleTableTextFragmentLayout],
        clipRect: CGRect? = nil,
        selectedRange: NSRange? = nil,
        underlineColor: ((SubtitleTableTextFragmentLayout) -> NSColor)? = nil
    ) {
        guard !fragments.isEmpty else { return }
        NSGraphicsContext.saveGraphicsState()
        if let clipRect {
            NSBezierPath.clip(clipRect)
        }
        for fragment in fragments {
            NSGraphicsContext.saveGraphicsState()
            if clipRect == nil {
                NSBezierPath.clip(fragment.clipRect)
            }
            textLayout.update(with: fragment)
            if selectedRange != nil {
                drawSelectionBackground(
                    localSelectionRange(selectedRange, in: fragment.logicalUTF16Range),
                    with: textLayout,
                    at: fragment.origin
                )
            }
            if let underlineColor {
                textLayout.drawUnderline(
                    at: fragment.origin,
                    color: underlineColor(fragment),
                    thickness: SubtitleTableMetrics.interactiveTextUnderlineThickness,
                    offset: SubtitleTableMetrics.interactiveTextUnderlineOffset,
                    backingScaleFactor: backingScaleFactor()
                )
            }
            textLayout.draw(at: fragment.origin)
            NSGraphicsContext.restoreGraphicsState()
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    func cueTextColors(for model: SubtitleTableRow) -> (primary: NSColor, extra: NSColor) {
        let color = model.cueState.isUnavailable
            ? WorkbenchRedesignColors.NS.textMuted
            : WorkbenchRedesignColors.NS.textSecondary
        return (primary: color, extra: color)
    }

    private func isCuesCellHovered(row: Int, isUnavailable: Bool) -> Bool {
        !isSelectionMode
            && !isUnavailable
            && hoveredRow == row
            && hoveredColumnID == "cues"
    }

    private func cueHoverUnderlineColor(
        for fragment: SubtitleTableTextFragmentLayout,
        model: SubtitleTableRow
    ) -> NSColor {
        fragment.foregroundColor ?? cueTextColors(for: model).primary
    }

    private func drawCueStateIndicator(
        row: Int,
        model: SubtitleTableRow,
        cuesRect: CGRect,
        measurement: SubtitleTableRowMeasurement
    ) {
        guard let icon = model.cueState.icon,
              let rect = cueStateIndicatorRect(
                model: model,
                cuesRect: cuesRect,
                measurement: measurement
              ),
              let image = AppIconStore.tintedImage(
                icon,
                size: rect.height,
                color: WorkbenchRedesignColors.NS.textMuted
              )
        else {
            return
        }
        if hoveredCueStateRow == row {
            WorkbenchRedesignColors.NS.rowSelected.setFill()
            if model.cueState.isUnavailable {
                let circleInset = rect.width * 32 / 256
                NSBezierPath(
                    ovalIn: rect.insetBy(dx: circleInset, dy: circleInset)
                ).fill()
            } else {
                NSBezierPath(
                    roundedRect: rect.insetBy(dx: -3, dy: -3),
                    xRadius: 5,
                    yRadius: 5
                ).fill()
            }
        }
        image.draw(in: rect)
    }

    private func isRowActionMenuOpen(row: Int) -> Bool {
        if case .rowActionButton(let menuRow, _) = activeMenuAnchor {
            return menuRow == row
        }
        return false
    }

    private func shouldShowRowActionButton(row: Int) -> Bool {
        guard !isSelectionMode,
              row >= 0,
              row < rowCount,
              rowProvider(row) != nil
        else {
            return false
        }
        return hoveredRow == row
            || isRowActionMenuOpen(row: row)
            || accessibilityFocusedSlot == .rowActionButton(row)
    }

    private func rowActionButtonBackgroundColor(row: Int) -> NSColor? {
        guard shouldShowRowActionButton(row: row), isEnabled else {
            return nil
        }
        if pressedRowActionRow == row {
            return WorkbenchRedesignColors.NS.rowActionBgPressed
        }
        if isRowActionMenuOpen(row: row) || hoveredRowActionRow == row {
            return WorkbenchRedesignColors.NS.rowSelected
        }
        return nil
    }

    private func drawRowActionButton(
        row: Int,
        rowRect: CGRect,
        layout: SubtitleTableColumnLayout? = nil
    ) {
        guard shouldShowRowActionButton(row: row),
              let buttonRect = rowActionButtonFrameInDocument(
                forRowRect: rowRect,
                layout: layout
              )
        else {
            return
        }
        if let backgroundColor = rowActionButtonBackgroundColor(row: row) {
            backgroundColor.setFill()
            NSBezierPath(
                roundedRect: buttonRect,
                xRadius: SubtitleTableMetrics.rowActionButtonCornerRadius,
                yRadius: SubtitleTableMetrics.rowActionButtonCornerRadius
            ).fill()
        }
        let iconSize = SubtitleTableMetrics.rowActionButtonIconSize
        let iconColor = isEnabled
            ? WorkbenchRedesignColors.NS.textSecondary
            : WorkbenchRedesignColors.NS.textDisabled
        guard let image = AppIconStore.tintedImage(
            .dotsThree,
            size: iconSize,
            color: iconColor
        ) else {
            return
        }
        let iconRect = CGRect(
            x: buttonRect.midX - iconSize / 2,
            y: buttonRect.midY - iconSize / 2,
            width: iconSize,
            height: iconSize
        )
        image.draw(in: iconRect)
        if accessibilityFocusedSlot == .rowActionButton(row) {
            let expansion = WorkbenchControlMetrics.redesignFocusRingPathExpansion
            let focusRect = buttonRect.insetBy(dx: -expansion, dy: -expansion)
            let focusPath = NSBezierPath(
                roundedRect: focusRect,
                xRadius: SubtitleTableMetrics.rowActionButtonCornerRadius + expansion,
                yRadius: SubtitleTableMetrics.rowActionButtonCornerRadius + expansion
            )
            WorkbenchRedesignColors.NS.focusRing.setStroke()
            focusPath.lineWidth = WorkbenchControlMetrics.redesignFocusRingWidth
            focusPath.stroke()
        }
    }

    // MARK: - Tag Layout & Drawing

    private func drawTags(
        _ tags: [WorkbenchTag],
        in rect: CGRect,
        trailing: CGFloat,
        isMuted: Bool = false,
        selectedRange: NSRange? = nil
    ) {
        guard !tags.isEmpty else { return }

        NSGraphicsContext.saveGraphicsState()
        NSBezierPath.clip(rect)

        let tagStyle = SubtitleTableTagStyle.resolve()
        let laidOutTags = layoutTags(
            tags,
            in: rect,
            trailing: trailing,
            tagStyle: tagStyle
        )

        for item in laidOutTags {
            let path = NSBezierPath(
                roundedRect: item.tagRect,
                xRadius: tagStyle.cornerRadius,
                yRadius: tagStyle.cornerRadius
            )
            tagStyle.fillColor(for: item.tag, isEnabled: isEnabled).setFill()
            path.fill()
        }

        drawTextFragments(
            tagTextFragments(laidOutTags, tagStyle: tagStyle, isMuted: isMuted),
            selectedRange: selectedRange
        )

        NSGraphicsContext.restoreGraphicsState()
    }

    private func tagTextRect(
        for item: SubtitleTableLaidOutTag,
        tagStyle: SubtitleTableTagStyle
    ) -> CGRect {
        CGRect(
            x: item.tagRect.minX + tagStyle.horizontalInset,
            y: item.tagRect.minY + max(0, (item.tagRect.height - item.textSize.height) / 2),
            width: max(0, item.tagRect.width - 2 * tagStyle.horizontalInset),
            height: item.textSize.height
        )
    }

    func tagTextFragments(
        _ laidOutTags: [SubtitleTableLaidOutTag],
        tagStyle: SubtitleTableTagStyle,
        isMuted: Bool = false
    ) -> [SubtitleTableTextFragmentLayout] {
        var logicalOffset = 0
        return laidOutTags.enumerated().map { index, item in
            let length = (item.attributed.string as NSString).length
            let textRect = tagTextRect(for: item, tagStyle: tagStyle)
            defer { logicalOffset += length + (index == laidOutTags.indices.last ? 0 : 2) }
            return SubtitleTableTextFragmentLayout(
                attributed: attributedTagText(item.attributed, isMuted: isMuted),
                origin: textRect.origin,
                width: textRect.width,
                clipRect: CGRect(
                    x: textRect.minX,
                    y: item.tagRect.minY,
                    width: textRect.width,
                    height: item.tagRect.height
                ),
                logicalUTF16Range: NSRange(location: logicalOffset, length: length)
            )
        }
    }

    private func attributedTagText(
        _ attributed: NSAttributedString,
        isMuted: Bool
    ) -> NSAttributedString {
        guard isMuted else {
            return attributed
        }
        let result = NSMutableAttributedString(attributedString: attributed)
        result.addAttribute(
            .foregroundColor,
            value: WorkbenchRedesignColors.NS.textMuted,
            range: NSRange(location: 0, length: result.length)
        )
        return result
    }

    func layoutTags(
        _ tags: [WorkbenchTag],
        in rect: CGRect,
        trailing: CGFloat,
        tagStyle: SubtitleTableTagStyle
    ) -> [SubtitleTableLaidOutTag] {
        let M = SubtitleTableMetrics.self
        let naturalLayout = naturalTagLayout(
            tags,
            availableWidth: max(0, rect.width - M.cellLeading - trailing),
            tagStyle: tagStyle
        )
        let top = rect.minY + max(0, (rect.height - naturalLayout.blockHeight) / 2)
        return naturalLayout.items.map { item in
            let tagRect = item.tagRect.offsetBy(dx: rect.minX + M.cellLeading, dy: top)
            return SubtitleTableLaidOutTag(
                tag: item.tag,
                attributed: item.attributed,
                textSize: item.textSize,
                tagRect: tagRect
            )
        }
    }

    func naturalTagLayout(
        _ tags: [WorkbenchTag],
        availableWidth: CGFloat,
        tagStyle: SubtitleTableTagStyle
    ) -> SubtitleTableTagLayoutResult {
        guard !tags.isEmpty, availableWidth > 0 else {
            return SubtitleTableTagLayoutResult(items: [], blockHeight: 0)
        }

        var x: CGFloat = 0
        var y: CGFloat = 0
        var currentRowHeight: CGFloat = 0
        var laidOutTags = [SubtitleTableLaidOutTag]()

        for tag in tags {
            let attributed = SubtitleTableText.tag(tag, isEnabled: isEnabled)
            let textSize = attributed.size()
            let tagHeight = tagStyle.height(for: textSize)
            let tagWidth = min(tagStyle.width(for: textSize), availableWidth)
            if x > 0, x + tagWidth > availableWidth {
                x = 0
                y += currentRowHeight + tagStyle.verticalSpacing
                currentRowHeight = 0
            }

            let tagRect = CGRect(x: x, y: y, width: tagWidth, height: tagHeight)
            laidOutTags.append(SubtitleTableLaidOutTag(
                tag: tag,
                attributed: attributed,
                textSize: textSize,
                tagRect: tagRect
            ))
            currentRowHeight = max(currentRowHeight, tagHeight)
            x += tagWidth + tagStyle.horizontalSpacing
        }

        return SubtitleTableTagLayoutResult(
            items: laidOutTags,
            blockHeight: laidOutTags.isEmpty ? 0 : y + currentRowHeight
        )
    }

    // MARK: - Partial Dirty Region Invalidation

    func invalidateRows(_ rows: [Int?]) {
        guard let documentView else { return }
        for row in rows.compactMap({ $0 }) where row >= 0 && row < rowCount {
            documentView.setNeedsDisplay(rectForRow(row, width: documentView.bounds.width))
        }
    }

    func invalidateVisibleDocument() {
        guard let documentView else { return }
        let visibleRect = documentView.visibleRect
        if visibleRect.isEmpty {
            documentView.needsDisplay = true
        } else {
            documentView.setNeedsDisplay(visibleRect)
        }
    }

    func invalidateColumnLayoutChange(
        oldLayout: SubtitleTableColumnLayout,
        newLayout: SubtitleTableColumnLayout
    ) {
        guard let documentView,
              let visibleRows = visibleRowRange()
        else {
            return
        }

        for row in visibleRows {
            let rowRect = rectForRow(row, width: documentView.bounds.width)
            for columnID in visibleTextColumnOrder() {
                var dirtyRect = CGRect.null
                if let oldColumnRect = oldLayout.rect(for: columnID) {
                    dirtyRect = dirtyRect.union(rowColumnRect(oldColumnRect, rowRect: rowRect))
                }
                if let newColumnRect = newLayout.rect(for: columnID) {
                    dirtyRect = dirtyRect.union(rowColumnRect(newColumnRect, rowRect: rowRect))
                }
                if !dirtyRect.isNull {
                    documentView.setNeedsDisplay(dirtyRect)
                }
            }
        }
    }

    func invalidateRows(for rowsUpdate: TableSandboxRowsUpdate, rowsChanged: Bool) {
        guard rowsChanged else { return }
        switch rowsUpdate {
        case .none:
            break
        case .append(let range):
            guard let visibleRows = visibleRowRange() else { return }
            let lowerBound = max(range.lowerBound, visibleRows.lowerBound)
            let upperBound = min(range.upperBound, visibleRows.upperBound)
            guard lowerBound < upperBound else { return }
            invalidateRows((lowerBound..<upperBound).map { Optional($0) })
        case .cells(let cells):
            invalidateCells(cells)
        case .reload:
            invalidateVisibleDocument()
        }
    }

    private func invalidateCells(_ cells: [TableSandboxCellInvalidation]) {
        guard let documentView else { return }
        for cell in cells where cell.row >= 0 && cell.row < rowCount {
            let rowRect = rectForRow(cell.row, width: documentView.bounds.width)
            if let cellRect = dataCellRect(columnID: cell.columnID, rowRect: rowRect) {
                documentView.setNeedsDisplay(cellRect)
            }
        }
    }

    private func backingScaleFactor() -> CGFloat {
        documentView?.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 1
    }
}
