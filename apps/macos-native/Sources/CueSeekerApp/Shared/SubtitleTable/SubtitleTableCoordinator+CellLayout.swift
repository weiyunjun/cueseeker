import AppKit
import CueSeekerCore

extension SubtitleTableView.Coordinator {
    // MARK: - Cell & Slot Frame Geometry

    func dataCellRect(
        columnID: String,
        rowRect: CGRect,
        layout: SubtitleTableColumnLayout? = nil
    ) -> CGRect? {
        let resolvedLayout = layout ?? tableColumnLayout(
            contentWidth: rowRect.width,
            height: rowRect.height
        )
        switch columnID {
        case "dateAdded":
            return resolvedLayout.dateAddedRect.map { rowColumnRect($0, rowRect: rowRect) }
        case "display":
            guard columns.showsDisplayTitleColumn else { return nil }
            return rowColumnRect(resolvedLayout.nameRect, rowRect: rowRect)
        case "time":
            return resolvedLayout.timeRect.map { rowColumnRect($0, rowRect: rowRect) }
        case "cues":
            return rowColumnRect(resolvedLayout.cuesRect, rowRect: rowRect)
        case "language":
            return resolvedLayout.languageRect.map { rowColumnRect($0, rowRect: rowRect) }
        default:
            return nil
        }
    }

    func rowActionButtonFrameInDocument(for row: Int) -> CGRect? {
        guard !isSelectionMode,
              row >= 0,
              row < rowCount,
              rowProvider(row) != nil,
              let documentView
        else {
            return nil
        }
        let rowRect = rectForRow(row, width: documentView.bounds.width)
        return rowActionButtonFrameInDocument(forRowRect: rowRect)
    }

    func rowActionButtonFrameInDocument(
        forRowRect rowRect: CGRect,
        layout: SubtitleTableColumnLayout? = nil
    ) -> CGRect? {
        guard !isSelectionMode else {
            return nil
        }
        let resolvedLayout = layout ?? tableColumnLayout(
            contentWidth: rowRect.width,
            height: rowRect.height
        )
        let cuesRect = rowColumnRect(resolvedLayout.cuesRect, rowRect: rowRect)
        let size = SubtitleTableMetrics.rowActionButtonSize
        return CGRect(
            x: cuesRect.maxX - SubtitleTableMetrics.trailingInset - size,
            y: rowRect.minY + (rowRect.height - size) / 2,
            width: size,
            height: size
        )
    }

    func rowActionButtonFrameInContainer(for row: Int) -> CGRect? {
        guard let container,
              let scrollView,
              let documentView,
              let documentFrame = rowActionButtonFrameInDocument(for: row)
        else {
            return nil
        }
        let frame = container.convert(documentFrame, from: documentView)
        guard frame.intersects(scrollView.frame) else {
            return nil
        }
        return frame
    }

    func cueStateIndicatorRect(
        model: SubtitleTableRow,
        cuesRect: CGRect,
        measurement: SubtitleTableRowMeasurement
    ) -> CGRect? {
        guard model.cueState.icon != nil else {
            return nil
        }
        let size = SubtitleTableMetrics.cueStateIndicatorSize
        if model.cueState.isUnavailable {
            let firstLineMinY = cuesRect.minY + measurement.primaryFirstLineOffset
            let iconY = firstLineMinY + (SubtitleTableCueGeometry.primaryLineHeight - size) / 2
            return CGRect(
                x: cuesRect.minX + SubtitleTableCueGeometry.cellLeadingPadding,
                y: iconY,
                width: size,
                height: size
            )
        }
        guard let primary = cueTextFragments(
            model: model,
            in: cuesRect,
            measurement: measurement
        ).last else {
            return nil
        }
        textLayout.update(with: primary)
        guard let lastLine = textLayout.usedRects(at: primary.origin).last else {
            return nil
        }
        let proposedX = lastLine.maxX + 8
        let maxIndicatorX = cuesRect.maxX
            - SubtitleTableCueGeometry.cellTrailingPadding
            - SubtitleTableMetrics.rowActionButtonReservation
            - size
        let x = min(proposedX, maxIndicatorX)
        return CGRect(
            x: max(cuesRect.minX, x),
            y: lastLine.midY - size / 2,
            width: size,
            height: size
        )
    }

    func cueStateIndicatorRectInDocument(row: Int) -> CGRect? {
        guard let documentView,
              let model = rowProvider(row)
        else {
            return nil
        }
        let rowRect = rectForRow(row, width: documentView.bounds.width)
        let layout = tableColumnLayout(
            contentWidth: rowRect.width,
            height: rowRect.height
        )
        let cuesRect = rowColumnRect(layout.cuesRect, rowRect: rowRect)
        let measurement = resolvedMeasurement(for: row, rowRect: rowRect)
        return cueStateIndicatorRect(
            model: model,
            cuesRect: cuesRect,
            measurement: measurement
        )
    }

    // MARK: - Cue, Body & Tag Fragment Layout

    func cuesTextWidth(
        in rect: CGRect,
        model: SubtitleTableRow
    ) -> CGFloat {
        let indicatorReservation: CGFloat
        if model.cueState.isUnavailable {
            indicatorReservation = SubtitleTableCueGeometry.unavailableLeadingIndent
        } else if model.cueState.icon != nil {
            indicatorReservation = 22
        } else {
            indicatorReservation = 0
        }
        return max(
            1,
            rect.width
                - SubtitleTableCueGeometry.cellLeadingPadding
                - SubtitleTableCueGeometry.cellTrailingPadding
                - SubtitleTableMetrics.rowActionButtonReservation
                - indicatorReservation
        )
    }

    func cueTextFragments(
        model: SubtitleTableRow,
        in rect: CGRect,
        measurement: SubtitleTableRowMeasurement,
        primaryColor: NSColor? = nil,
        extraColor: NSColor? = nil
    ) -> [SubtitleTableTextFragmentLayout] {
        let colors = cueTextColors(for: model)
        let resolvedPrimaryColor = primaryColor ?? colors.primary
        let resolvedExtraColor = extraColor ?? colors.extra
        let extraTexts = showsCueGroup ? model.additionalCueTexts : []
        let leadingIndent = model.cueState.isUnavailable
            ? SubtitleTableCueGeometry.unavailableLeadingIndent
            : 0
        let textX = rect.minX + SubtitleTableCueGeometry.cellLeadingPadding + leadingIndent
        let textWidth = cuesTextWidth(in: rect, model: model)
        var fragments = [SubtitleTableTextFragmentLayout]()
        fragments.reserveCapacity(extraTexts.count + 1)

        let primaryText = model.primaryCueText
        let primaryLength = (primaryText as NSString).length
        fragments.append(SubtitleTableTextFragmentLayout(
            attributed: SubtitleTableCueTextMeasurer.attributedString(
                primaryText,
                style: .primary,
                foregroundColor: resolvedPrimaryColor
            ),
            origin: CGPoint(
                x: textX,
                y: rect.minY + measurement.primaryFirstLineOffset
            ),
            width: textWidth,
            clipRect: rect,
            logicalUTF16Range: NSRange(location: 0, length: primaryLength)
        ))
        var logicalOffset = primaryLength + 1

        for (index, text) in extraTexts.enumerated() {
            let length = (text as NSString).length
            if measurement.extraCueOffsets.indices.contains(index) {
                fragments.append(SubtitleTableTextFragmentLayout(
                    attributed: SubtitleTableCueTextMeasurer.attributedString(
                        text,
                        style: .extra,
                        foregroundColor: resolvedExtraColor
                    ),
                    origin: CGPoint(
                        x: textX,
                        y: rect.minY + measurement.extraCueOffsets[index]
                    ),
                    width: textWidth,
                    clipRect: rect,
                    logicalUTF16Range: NSRange(location: logicalOffset, length: length)
                ))
            }
            logicalOffset += length + 1
        }
        return fragments
    }

    func bodyTextRole(for columnID: String) -> SubtitleTableTextRole {
        switch columnID {
        case "dateAdded", "time":
            return .metadata
        case "display":
            return .secondaryContext
        default:
            return .primaryContent
        }
    }

    func bodyTextTrailingInset(for columnID: String) -> CGFloat {
        let M = SubtitleTableMetrics.self
        return columnID == "cues"
            ? M.trailingInset + M.rowActionButtonReservation
            : M.trailingInset
    }

    func cellTextFragments(
        model: SubtitleTableRow,
        columnID: String,
        cellRect: CGRect,
        measurement: SubtitleTableRowMeasurement
    ) -> [SubtitleTableTextFragmentLayout] {
        let isUnavailable = model.cueState.isUnavailable
        switch columnID {
        case "cues":
            return cueTextFragments(
                model: model,
                in: cellRect,
                measurement: measurement
            )
        case "language":
            let tagStyle = SubtitleTableTagStyle.resolve()
            let laidOutTags = layoutTags(
                model.tags,
                in: cellRect,
                trailing: SubtitleTableMetrics.trailingInset,
                tagStyle: tagStyle
            )
            return tagTextFragments(
                laidOutTags,
                tagStyle: tagStyle,
                isMuted: isUnavailable
            )
        default:
            let cellText = text(for: columnID, model: model)
            guard !cellText.isEmpty else { return [] }
            return [textLayout.bodyFragment(
                cellText,
                in: cellRect,
                trailing: bodyTextTrailingInset(for: columnID),
                role: bodyTextRole(for: columnID),
                foregroundColor: isUnavailable
                    ? WorkbenchRedesignColors.NS.textMuted
                    : nil
            )]
        }
    }

    func textFragments(
        row: Int,
        columnID: String,
        rowRect: CGRect
    ) -> [SubtitleTableTextFragmentLayout] {
        guard let model = rowProvider(row),
              let cellRect = dataCellRect(columnID: columnID, rowRect: rowRect)
        else {
            return []
        }
        return cellTextFragments(
            model: model,
            columnID: columnID,
            cellRect: cellRect,
            measurement: resolvedMeasurement(for: row, rowRect: rowRect)
        )
    }

    // MARK: - Tag Layout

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

    // MARK: - Content Hover Hit Bounds

    func contentHoverRect(rects: [CGRect], clippedTo clipRect: CGRect) -> CGRect? {
        let M = SubtitleTableMetrics.self
        guard var contentBounds = rects.first else { return nil }
        for rect in rects.dropFirst() {
            contentBounds = contentBounds.union(rect)
        }
        let hoverRect = contentBounds
            .insetBy(dx: -M.tableCellHoverPaddingX, dy: -M.tableCellHoverPaddingY)
            .intersection(clipRect)
        guard !hoverRect.isNull, hoverRect.width > 0, hoverRect.height > 0 else { return nil }
        return hoverRect
    }

    func fragmentsContentHoverRect(
        _ fragments: [SubtitleTableTextFragmentLayout],
        in clipRect: CGRect
    ) -> CGRect? {
        contentHoverRect(
            rects: textLayout.usedRects(for: fragments),
            clippedTo: clipRect
        )
    }

    func cellContentHoverRectInDocument(row: Int, columnID: String) -> CGRect? {
        guard let documentView,
              let model = rowProvider(row),
              row >= 0,
              row < rowCount
        else {
            return nil
        }
        let rowRect = rectForRow(row, width: documentView.bounds.width)
        guard let cellRect = dataCellRect(columnID: columnID, rowRect: rowRect) else {
            return nil
        }
        let measurement = resolvedMeasurement(for: row, rowRect: rowRect)
        let fragments = cellTextFragments(
            model: model,
            columnID: columnID,
            cellRect: cellRect,
            measurement: measurement
        )
        return fragmentsContentHoverRect(fragments, in: cellRect)
    }

    func cellContentHoverFrameInContainer(for row: Int, columnID: String) -> CGRect? {
        guard let container,
              let scrollView,
              let documentView,
              let documentFrame = cellContentHoverRectInDocument(row: row, columnID: columnID)
        else {
            return nil
        }
        let frame = container.convert(documentFrame, from: documentView)
        guard frame.intersects(scrollView.frame) else {
            return nil
        }
        return frame
    }

    func rowMenuTriggerFrameInContainer(row: Int, columnID: String, fallback: CGRect) -> CGRect {
        cellContentHoverFrameInContainer(for: row, columnID: columnID) ??
            fallback
    }
}
