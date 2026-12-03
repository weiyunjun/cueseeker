import AppKit
import CueSeekerCore

extension SubtitleTableView.Coordinator {
    // MARK: - Reusable Row View Configuration & Drawing

    private func rowBackgroundKind(row: Int) -> SubtitleTableRowView.BackgroundKind {
        if isSelectionMode, selection.isRowSelected(row) {
            return .selected
        }
        if hoveredRow == row {
            return .hover
        }
        return .normal
    }

    private func rowActionButtonState(row: Int) -> SubtitleTableRowView.ActionButtonState {
        guard shouldShowRowActionButton(row: row) else {
            return .hidden
        }
        guard isEnabled else {
            return .normal
        }
        if pressedRowActionRow == row {
            return .pressed
        }
        if isRowActionMenuOpen(row: row) || hoveredRowActionRow == row {
            return .hoveredOrOpen
        }
        return .normal
    }

    private func rowContentState(
        for row: Int,
        layoutKey: SubtitleTableRowMeasurementLayoutKey
    ) -> SubtitleTableRowView.ContentState {
        let model = rowProvider(row)
        let isUnavailable = model?.cueState.isUnavailable == true
        let focusedSlot: SubtitleTableAccessibilitySlot? =
            accessibilityFocusedSlot?.tableRowIndex == row ? accessibilityFocusedSlot : nil
        let isCheckboxFocused = focusedSlot == .rowCheckbox(row)
        let showsCheckbox = !isUnavailable && (isSelectionMode || hoveredRow == row || isCheckboxFocused)
        let resolvedDisplayIndex = (!showsCheckbox && !isUnavailable)
            ? displayIndex(forRow: row, model: model)
            : nil
        return SubtitleTableRowView.ContentState(
            rowIndex: row,
            rowDigest: model?.measurementDigest,
            layoutKey: layoutKey,
            showsCueGroup: showsCueGroup,
            isEnabled: isEnabled,
            displayIndex: resolvedDisplayIndex,
            showsCheckbox: showsCheckbox,
            isSelected: showsCheckbox && selection.isRowSelected(row),
            isCuesHovered: isCuesCellHovered(row: row, isUnavailable: isUnavailable),
            isCueStateHovered: hoveredCueStateRow == row,
            actionButtonState: rowActionButtonState(row: row),
            accessibilityFocusedSlot: focusedSlot,
            textSelectionProjection: textSelectionProjection(textSelection, for: .body(row))
        )
    }

    func configureRowView(
        _ rowView: SubtitleTableRowView,
        forRow row: Int,
        documentWidth: CGFloat,
        layoutKey: SubtitleTableRowMeasurementLayoutKey,
        forceRedraw: Bool = false
    ) {
        let rowFrame = rectForRow(row, width: documentWidth)
        rowView.apply(
            frame: rowFrame,
            backgroundKind: rowBackgroundKind(row: row),
            isLastRow: row == rowCount - 1,
            contentState: rowContentState(for: row, layoutKey: layoutKey),
            forceRedraw: forceRedraw
        )
    }

    func drawMountedRow(_ row: Int, in rowBounds: CGRect, dirtyRect: CGRect) {
        guard row >= 0, row < rowCount else { return }
        let model = rowProvider(row)
        let isUnavailable = model?.cueState.isUnavailable == true
        let rowLayout = resolvedRowLayout(for: row, documentWidth: rowBounds.width)
        let layout = rowLayout?.columnLayout
            ?? tableColumnLayout(contentWidth: rowBounds.width, height: rowBounds.height)

        let isRowCheckboxAccessibilityFocused = accessibilityFocusedSlot == .rowCheckbox(row)
        if !isUnavailable && (isSelectionMode || hoveredRow == row || isRowCheckboxAccessibilityFocused) {
            let checkboxState: WorkbenchCheckboxState = selection.isRowSelected(row) ? .checked : .unchecked
            WorkbenchCheckboxDrawing.draw(
                state: checkboxState,
                isEnabled: isEnabled,
                in: checkboxRect(forRowRect: rowBounds),
                isFocused: isRowCheckboxAccessibilityFocused
            )
        } else if !isUnavailable, let indexNumber = displayIndex(forRow: row, model: model) {
            drawIndex(indexNumber, in: rowColumnRect(layout.indexRect, rowRect: rowBounds))
        }

        guard let model, let rowLayout else {
            drawRowActionButton(row: row, rowRect: rowBounds, layout: layout)
            return
        }

        let hasTextSelection = textSelection.hasSelection
        for columnID in visibleTextColumnOrder() {
            guard let cellRect = dataCellRect(
                columnID: columnID,
                rowRect: rowBounds,
                layout: layout
            ),
                  cellRect.intersects(dirtyRect)
            else {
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
                let fragments = rowLayout.columnFragments["cues"] ?? []
                let isCuesHovered = isCuesCellHovered(row: row, isUnavailable: isUnavailable)
                drawCachedFragments(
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
                   let cueHoverRect = rowLayout.cuesHoverRect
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
                    rect: rowLayout.cueStateIndicatorRect
                )
                drawRowActionButton(row: row, rowRect: rowBounds, layout: layout)
            case "language":
                drawCachedTags(
                    rowLayout.laidOutTags,
                    fragments: rowLayout.columnFragments["language"] ?? [],
                    in: cellRect,
                    selectedRange: selectedRange
                )
            default:
                let fragments = rowLayout.columnFragments[columnID] ?? []
                drawCachedFragments(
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
        indexTextLayout.update(
            attributedString: SubtitleTableText.index(number),
            width: rect.width
        )
        let yOffset = rect.minY + (rect.height - indexTextLayout.usedHeight) / 2
        indexTextLayout.draw(at: CGPoint(x: rect.minX, y: yOffset))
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

    private func drawCachedFragments(
        _ fragments: [SubtitleTableCachedFragment],
        clipRect: CGRect? = nil,
        selectedRange: NSRange? = nil,
        underlineColor: ((SubtitleTableCachedFragment) -> NSColor)? = nil
    ) {
        guard !fragments.isEmpty else { return }
        NSGraphicsContext.saveGraphicsState()
        if let clipRect {
            NSBezierPath.clip(clipRect)
        }
        let scale = underlineColor != nil ? backingScaleFactor() : 1
        for fragment in fragments {
            NSGraphicsContext.saveGraphicsState()
            if clipRect == nil {
                NSBezierPath.clip(fragment.clipRect)
            }
            if selectedRange != nil {
                drawSelectionBackground(
                    localSelectionRange(selectedRange, in: fragment.logicalUTF16Range),
                    with: fragment.layout,
                    at: fragment.origin
                )
            }
            if let underlineColor {
                fragment.layout.drawUnderline(
                    at: fragment.origin,
                    color: underlineColor(fragment),
                    thickness: SubtitleTableMetrics.interactiveTextUnderlineThickness,
                    offset: SubtitleTableMetrics.interactiveTextUnderlineOffset,
                    backingScaleFactor: scale
                )
            }
            fragment.layout.draw(at: fragment.origin)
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
        for fragment: SubtitleTableCachedFragment,
        model: SubtitleTableRow
    ) -> NSColor {
        fragment.foregroundColor ?? cueTextColors(for: model).primary
    }

    private func drawCueStateIndicator(
        row: Int,
        model: SubtitleTableRow,
        rect: CGRect?
    ) {
        guard let icon = model.cueState.icon,
              let rect,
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

    private func drawCachedTags(
        _ laidOutTags: [SubtitleTableLaidOutTag],
        fragments: [SubtitleTableCachedFragment],
        in rect: CGRect,
        selectedRange: NSRange? = nil
    ) {
        guard !laidOutTags.isEmpty else { return }
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath.clip(rect)

        let tagStyle = SubtitleTableTagStyle.resolve()
        for item in laidOutTags {
            let path = NSBezierPath(
                roundedRect: item.tagRect,
                xRadius: tagStyle.cornerRadius,
                yRadius: tagStyle.cornerRadius
            )
            tagStyle.fillColor(for: item.tag, isEnabled: isEnabled).setFill()
            path.fill()
        }

        drawCachedFragments(fragments, selectedRange: selectedRange)
        NSGraphicsContext.restoreGraphicsState()
    }

    func tagTextRect(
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

    func attributedTagText(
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

    // MARK: - Incremental Mounted Row Invalidation

    func invalidateRows(_ rows: [Int?]) {
        guard let documentView, documentView.bounds.width > 0 else { return }
        let width = documentView.bounds.width
        let layoutKey = tableColumnLayout(
            contentWidth: width,
            height: currentRowHeight
        ).rowMeasurementLayoutKey
        var seen = Set<Int>()
        for row in rows.compactMap({ $0 }) where row >= 0 && row < rowCount {
            guard seen.insert(row).inserted,
                  let rowView = documentView.mountedRowView(for: row)
            else {
                continue
            }
            configureRowView(
                rowView,
                forRow: row,
                documentWidth: width,
                layoutKey: layoutKey,
                forceRedraw: false
            )
        }
    }

    func refreshMountedRowViews(forceRedraw: Bool) {
        guard let documentView, documentView.bounds.width > 0 else { return }
        let width = documentView.bounds.width
        let layoutKey = tableColumnLayout(
            contentWidth: width,
            height: currentRowHeight
        ).rowMeasurementLayoutKey
        for row in documentView.mountedRowIndices where row >= 0 && row < rowCount {
            guard let rowView = documentView.mountedRowView(for: row) else { continue }
            configureRowView(
                rowView,
                forRow: row,
                documentWidth: width,
                layoutKey: layoutKey,
                forceRedraw: forceRedraw
            )
        }
    }

    func invalidateVisibleDocument() {
        refreshMountedRowViews(forceRedraw: true)
    }

    func invalidateRows(for rowsUpdate: TableSandboxRowsUpdate, rowsChanged: Bool) {
        guard rowsChanged else { return }
        switch rowsUpdate {
        case .none:
            break
        case .append(let range):
            guard let documentView else { return }
            var affected = Set<Int>()
            for row in documentView.mountedRowIndices where range.contains(row) {
                affected.insert(row)
            }
            if range.lowerBound > 0 {
                // Previous last row transitions from rounded bottom corners to standard divider.
                affected.insert(range.lowerBound - 1)
            }
            invalidateRows(affected.map(Optional.init))
        case .cells(let cells):
            invalidateCells(cells)
        case .reload:
            invalidateVisibleDocument()
        }
    }

    private func invalidateCells(_ cells: [TableSandboxCellInvalidation]) {
        guard let documentView, documentView.bounds.width > 0 else { return }
        let width = documentView.bounds.width
        let layoutKey = tableColumnLayout(
            contentWidth: width,
            height: currentRowHeight
        ).rowMeasurementLayoutKey
        var seen = Set<Int>()
        for cell in cells where cell.row >= 0 && cell.row < rowCount {
            guard seen.insert(cell.row).inserted,
                  let rowView = documentView.mountedRowView(for: cell.row)
            else {
                continue
            }
            configureRowView(
                rowView,
                forRow: cell.row,
                documentWidth: width,
                layoutKey: layoutKey,
                forceRedraw: true
            )
        }
    }

    private func backingScaleFactor() -> CGFloat {
        documentView?.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 1
    }
}
