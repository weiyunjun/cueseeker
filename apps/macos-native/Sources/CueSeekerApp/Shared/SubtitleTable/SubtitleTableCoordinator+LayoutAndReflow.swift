import AppKit
import CueSeekerCore

extension SubtitleTableView.Coordinator {
    struct DynamicScrollAnchor {
        let primaryCueIdentity: SubtitleTablePrimaryCueIdentity
        let row: Int
        let primaryFirstLineScreenY: CGFloat
    }

    var diagnosticWindowLabel: String {
        (container?.window as? CueSeekerWindow)?.tooltipSurface == .settings ? "settings" : "main"
    }

    // MARK: - Column Layout & Row Geometry

    func tableContentWidth(viewportWidth: CGFloat) -> CGFloat {
        let cuesMinimumWidth = SubtitleTableMetrics.cuesColumnMinimumWidth
        let minimumWidth = SubtitleTableColumnLayout.minimumContentWidth(
            showsDateAddedColumn: columns.showsDateAddedColumn,
            showsDisplayTitleColumn: columns.showsDisplayTitleColumn,
            showsTimeColumn: columns.showsTimeColumn,
            showsLanguageColumn: columns.showsLanguageColumn,
            cuesMinimumWidth: cuesMinimumWidth
        )
        return max(viewportWidth, minimumWidth)
    }

    func tableColumnLayout(contentWidth: CGFloat, height: CGFloat) -> SubtitleTableColumnLayout {
        SubtitleTableColumnLayout.resolve(
            contentWidth: contentWidth,
            height: height,
            showsDateAddedColumn: columns.showsDateAddedColumn,
            showsDisplayTitleColumn: columns.showsDisplayTitleColumn,
            showsTimeColumn: columns.showsTimeColumn,
            showsLanguageColumn: columns.showsLanguageColumn,
            cuesMinimumWidth: SubtitleTableMetrics.cuesColumnMinimumWidth,
            columnOrder: columns.columnOrder
        )
    }

    func visibleTextColumnOrder() -> [String] {
        SubtitleTableColumnLayout.resolvedTextColumnOrder(
            columns.columnOrder,
            showsDateAddedColumn: columns.showsDateAddedColumn,
            showsDisplayTitleColumn: columns.showsDisplayTitleColumn,
            showsTimeColumn: columns.showsTimeColumn,
            showsLanguageColumn: columns.showsLanguageColumn
        )
    }

    func headerColumnLayoutForRendering(viewportWidth: CGFloat, height: CGFloat) -> SubtitleTableColumnLayout {
        let offsetX = scrollView?.contentView.bounds.origin.x ?? 0
        return tableColumnLayout(
            contentWidth: tableContentWidth(
                viewportWidth: scrollView?.contentView.bounds.width
                    ?? viewportWidth
            ),
            height: height
        ).offsetBy(dx: -offsetX)
    }

    private func heightForRow(_ row: Int, width: CGFloat) -> CGFloat {
        _ = width
        return rowHeightCache.height(for: row)
    }

    func rectForRow(_ row: Int, width: CGFloat) -> CGRect {
        let y = rowDocumentY(for: row)
        let height = heightForRow(row, width: width)
        return CGRect(x: 0, y: y, width: width, height: height)
    }

    private func rowDocumentY(for row: Int) -> CGFloat {
        rowsOriginY + rowHeightCache.yOffset(for: row)
    }

    func rowColumnRect(_ columnRect: CGRect, rowRect: CGRect) -> CGRect {
        CGRect(
            x: columnRect.minX,
            y: rowRect.minY,
            width: columnRect.width,
            height: rowRect.height
        )
    }

    func checkboxRect(forRowRect rowRect: CGRect) -> CGRect {
        let size = SubtitleTableMetrics.checkboxSize
        return CGRect(
            x: (SubtitleTableMetrics.indexColumnWidth - size) / 2,
            y: rowRect.midY - size / 2,
            width: size,
            height: size
        )
    }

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

    // MARK: - Cue & Body Fragment Layout

    private func cuesTextWidth(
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

    private func bodyTextRole(for columnID: String) -> SubtitleTableTextRole {
        switch columnID {
        case "dateAdded", "time":
            return .metadata
        case "display":
            return .secondaryContext
        default:
            return .primaryContent
        }
    }

    private func bodyTextTrailingInset(for columnID: String) -> CGFloat {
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

    // MARK: - Content Hover Hit Bounds

    private func contentHoverRect(rects: [CGRect], clippedTo clipRect: CGRect) -> CGRect? {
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

    private func cellContentHoverFrameInContainer(for row: Int, columnID: String) -> CGRect? {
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
        cellContentHoverFrameInContainer(for: row, columnID: columnID) ?? fallback
    }

    // MARK: - Visible Ranges & Row Measurement Cache

    func visibleRowRange() -> Range<Int>? {
        guard let scrollView else { return nil }
        return visibleRowRange(in: tableBodyVisibleRect(for: scrollView))
    }

    func visibleRowRange(in rect: CGRect) -> Range<Int>? {
        rowRange(in: rect, overscan: 0)
    }

    private func measurementRowRange(in rect: CGRect) -> Range<Int>? {
        rowRange(in: rect, overscan: SubtitleTableCueGeometry.measurementOverscan)
    }

    var currentTableBodyVisibleRect: CGRect {
        guard let scrollView else {
            return documentView?.visibleRect ?? .zero
        }
        return tableBodyVisibleRect(for: scrollView)
    }

    private func tableBodyVisibleRect(for scrollView: NSScrollView) -> CGRect {
        guard var visibleRect = pageScrollGeometry?.tableBodyVisibleRect(
            scrollOffset: scrollView.contentView.bounds.minY,
            viewportSize: scrollView.contentView.bounds.size
        ) else {
            return scrollView.contentView.bounds
        }
        visibleRect.origin.x = scrollView.contentView.bounds.minX
        return visibleRect
    }

    private func rowRange(in rect: CGRect, overscan: Int) -> Range<Int>? {
        guard rowCount > 0 else { return nil }
        let localMinY = rect.minY - rowsOriginY
        let localMaxY = rect.maxY - rowsOriginY
        guard localMaxY >= 0 else { return nil }
        let lower = rowHeightCache.rowIndex(atY: max(0, localMinY))
        let upperY = rect.maxY > rect.minY
            ? max(0, localMaxY).nextDown
            : max(0, localMinY)
        let upper = rowHeightCache.rowIndex(atY: upperY)
        let lowerBound = max(0, lower - overscan)
        let upperBound = min(rowCount, upper + overscan + 1)
        return lowerBound < upperBound ? lowerBound..<upperBound : nil
    }

    func rowAtDocumentPoint(_ point: CGPoint) -> Int? {
        guard rowCount > 0 else { return nil }
        guard point.y >= rowsOriginY else { return nil }
        let row = rowHeightCache.rowIndex(atY: point.y - rowsOriginY)
        let rect = rectForRow(row, width: documentView?.bounds.width ?? 0)
        return rect.contains(point) ? row : nil
    }

    private func effectiveCuesTextWidth(documentWidth: CGFloat) -> CGFloat {
        let layout = tableColumnLayout(contentWidth: documentWidth, height: currentRowHeight)
        return max(
            1,
            layout.cuesRect.width
                - SubtitleTableCueGeometry.cellLeadingPadding
                - SubtitleTableCueGeometry.cellTrailingPadding
                - SubtitleTableMetrics.rowActionButtonReservation
        )
    }

    private func rowMeasurement(
        for model: SubtitleTableRow,
        documentWidth: CGFloat,
        effectiveCuesWidth: CGFloat
    ) -> SubtitleTableRowMeasurement {
        DebugInteractionLatencyProbe.recordTableRowMeasurement(window: diagnosticWindowLabel)
        let layout = tableColumnLayout(contentWidth: documentWidth, height: currentRowHeight)
        var otherContentHeights = [SubtitleTableMetrics.checkboxSize]

        if let dateAddedRect = layout.dateAddedRect {
            otherContentHeights.append(bodyContentHeight(
                model.dateAdded,
                cellWidth: dateAddedRect.width,
                trailing: SubtitleTableMetrics.trailingInset,
                role: .metadata
            ))
        }
        if columns.showsDisplayTitleColumn {
            otherContentHeights.append(bodyContentHeight(
                model.displayTitle,
                cellWidth: layout.nameRect.width,
                trailing: SubtitleTableMetrics.trailingInset,
                role: .secondaryContext
            ))
        }
        if let timeRect = layout.timeRect {
            otherContentHeights.append(bodyContentHeight(
                model.timeRange,
                cellWidth: timeRect.width,
                trailing: SubtitleTableMetrics.trailingInset,
                role: .metadata
            ))
        }

        let tagStyle = SubtitleTableTagStyle.resolve()
        if let languageRect = layout.languageRect {
            otherContentHeights.append(tagContentHeight(
                model.tags,
                cellWidth: languageRect.width,
                trailing: SubtitleTableMetrics.trailingInset,
                tagStyle: tagStyle
            ))
        }
        let trailingIndicatorReservation: CGFloat =
            (!model.cueState.isUnavailable && model.cueState.icon != nil) ? 22 : 0
        let measuredCuesWidth = max(
            1,
            effectiveCuesWidth - trailingIndicatorReservation
        )
        return cueTextMeasurer.rowMeasurement(
            row: model,
            effectiveCuesWidth: measuredCuesWidth,
            showsCueGroup: showsCueGroup,
            otherContentHeights: otherContentHeights
        )
    }

    private func bodyContentHeight(
        _ text: String,
        cellWidth: CGFloat,
        trailing: CGFloat,
        role: SubtitleTableTextRole
    ) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        textLayout.updateBodyText(
            text,
            availableWidth: cellWidth - SubtitleTableMetrics.cellLeading - trailing,
            role: role
        )
        return textLayout.usedHeight
    }

    private func tagContentHeight(
        _ tags: [WorkbenchTag],
        cellWidth: CGFloat,
        trailing: CGFloat,
        tagStyle: SubtitleTableTagStyle
    ) -> CGFloat {
        naturalTagLayout(
            tags,
            availableWidth: max(0, cellWidth - SubtitleTableMetrics.cellLeading - trailing),
            tagStyle: tagStyle
        ).blockHeight
    }

    private func cachedMeasurement(for row: Int, documentWidth: CGFloat) -> SubtitleTableRowMeasurement? {
        guard let model = rowProvider(row) else { return nil }
        let layout = tableColumnLayout(contentWidth: documentWidth, height: currentRowHeight)
        return rowMeasurementCache.cachedMeasurement(
            rowIndex: row,
            row: model,
            layoutKey: layout.rowMeasurementLayoutKey,
            showsCueGroup: showsCueGroup,
            styleRevision: SubtitleTableCueGeometry.styleRevision
        )
    }

    func resolvedMeasurement(
        for row: Int,
        rowRect: CGRect
    ) -> SubtitleTableRowMeasurement {
        cachedMeasurement(for: row, documentWidth: rowRect.width)
            ?? SubtitleTableRowMeasurement(
                height: rowRect.height,
                primaryLineCount: 1,
                extraCueLineCounts: []
            )
    }

    @discardableResult
    private func measureRow(_ row: Int, documentWidth: CGFloat) -> Bool {
        guard row >= 0,
              row < rowCount,
              let model = rowProvider(row)
        else {
            return false
        }

        let effectiveWidth = effectiveCuesTextWidth(documentWidth: documentWidth)
        let layout = tableColumnLayout(contentWidth: documentWidth, height: currentRowHeight)
        let lookup = rowMeasurementCache.lookup(
            rowIndex: row,
            row: model,
            layoutKey: layout.rowMeasurementLayoutKey,
            showsCueGroup: showsCueGroup,
            styleRevision: SubtitleTableCueGeometry.styleRevision
        ) {
            return rowMeasurement(
                for: model,
                documentWidth: documentWidth,
                effectiveCuesWidth: effectiveWidth
            )
        }
        return rowHeightCache.setHeight(lookup.height, for: row)
    }

    // MARK: - Dynamic Scroll Anchoring & Reflow

    func captureDynamicScrollAnchor() -> DynamicScrollAnchor? {
        guard let scrollView,
              let documentView,
              let visibleRows = visibleRowRange()
        else {
            return nil
        }

        for row in visibleRows {
            guard let model = rowProvider(row) else {
                continue
            }
            guard let measurement = cachedMeasurement(
                for: row,
                documentWidth: documentView.bounds.width
            ) ?? rowMeasurementCache.cachedMeasurement(
                rowIndex: row,
                primaryCueIdentity: model.primaryCueIdentity
            )
            else {
                continue
            }
            let firstLineDocumentY = rowDocumentY(for: row)
                + measurement.primaryFirstLineOffset
            return DynamicScrollAnchor(
                primaryCueIdentity: model.primaryCueIdentity,
                row: row,
                primaryFirstLineScreenY: firstLineDocumentY - scrollView.contentView.bounds.minY
            )
        }
        return nil
    }

    private func restoreDynamicScrollAnchor(_ anchor: DynamicScrollAnchor?) {
        guard let anchor,
              let scrollView,
              let documentView,
              let model = rowProvider(anchor.row),
              model.primaryCueIdentity == anchor.primaryCueIdentity,
              let measurement = cachedMeasurement(for: anchor.row, documentWidth: documentView.bounds.width)
        else {
            return
        }

        let firstLineDocumentY = rowDocumentY(for: anchor.row)
            + measurement.primaryFirstLineOffset
        let maximumY = max(0, documentView.bounds.height - scrollView.contentView.bounds.height)
        let nextY = min(
            max(0, firstLineDocumentY - anchor.primaryFirstLineScreenY),
            maximumY
        )
        var origin = scrollView.contentView.bounds.origin
        guard abs(origin.y - nextY) > 0.01 else { return }
        origin.y = nextY
        scrollView.contentView.scroll(to: origin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    func resizeDocument(preserving preservedAnchor: DynamicScrollAnchor? = nil) {
        guard !isResizingDocument, let scrollView, let documentView else { return }
        DebugInteractionLatencyProbe.measureTableReflow(window: diagnosticWindowLabel) {
            isResizingDocument = true
            defer { isResizingDocument = false }

            if scrollView.contentView.bounds.size != scrollView.bounds.size {
                scrollView.layoutSubtreeIfNeeded()
            }
            rowHeightCache.configure(rowCount: rowCount, defaultHeight: currentRowHeight)
            let viewportWidth = max(scrollView.contentSize.width, scrollView.bounds.width)
            let viewportHeight = max(scrollView.contentSize.height, scrollView.bounds.height)
            let width = tableContentWidth(viewportWidth: viewportWidth)
            let oldSize = documentView.frame.size
            let oldLayout = tableColumnLayout(contentWidth: max(1, oldSize.width), height: currentRowHeight)
            let newLayout = tableColumnLayout(contentWidth: width, height: currentRowHeight)
            let nextRowMeasurementLayoutKey = newLayout.rowMeasurementLayoutKey
            let currentRowsOriginY = rowsOriginY
            let hadPreviousLayout = lastRowMeasurementLayoutKey != nil
            let dataOrHeaderChanged = lastResizedRowCount != rowCount
                || lastResizedRowsVersion != rowsVersion
                || lastResizedShowsHeader != showsHeader
            let rowMeasurementLayoutChanged = hadPreviousLayout
                && lastRowMeasurementLayoutKey != nextRowMeasurementLayoutKey
            let rowsOriginChanged = hadPreviousLayout
                && abs(lastResizedRowsOriginY - currentRowsOriginY) > 0.01

            if hadPreviousLayout,
               !dataOrHeaderChanged,
               !rowMeasurementLayoutChanged,
               !rowsOriginChanged,
               preservedAnchor == nil,
               abs(oldSize.width - width) < 0.01
            {
                clampHorizontalScrollOffset(contentWidth: width)
                let visibleRect = tableBodyVisibleRect(for: scrollView)
                if rowCount > 0,
                   visibleRect.height > lastResizedBodyVisibleHeight + 0.01,
                   let range = measurementRowRange(in: visibleRect)
                {
                    var anyMeasuredHeightChanged = false
                    for row in range {
                        anyMeasuredHeightChanged = measureRow(row, documentWidth: width)
                            || anyMeasuredHeightChanged
                    }
                    if anyMeasuredHeightChanged {
                        documentView.setNeedsDisplay(visibleRect)
                    }
                    rowMeasurementCache.retain(rowIndices: range)
                    if range != lastNotifiedVisibleRows, !isCoveredByHigherLayer {
                        lastNotifiedVisibleRows = range
                        onVisibleRowsChange(range)
                    }
                }
                lastResizedBodyVisibleHeight = visibleRect.height
                let nextHeight = pageScrollGeometry?.documentHeight(
                    rowsHeight: rowHeightCache.totalHeight,
                    viewportHeight: viewportHeight
                ) ?? max(1, viewportHeight, rowHeightCache.totalHeight)
                if abs(documentView.frame.height - nextHeight) > 0.01 {
                    documentView.setFrameSize(CGSize(width: width, height: nextHeight))
                }
                pageScrollbar?.metricsDidChange()
                refreshHeaderForHorizontalScrollIfNeeded()
                outlineOverlayView?.syncOutlineFrame()
                return
            }

            let anchor = preservedAnchor ?? (rowMeasurementLayoutChanged ? captureDynamicScrollAnchor() : nil)
            if rowMeasurementLayoutChanged {
                rowMeasurementCache.removeAll()
                rowHeightCache.removeAll()
            }
            lastRowMeasurementLayoutKey = nextRowMeasurementLayoutKey
            lastResizedRowsOriginY = currentRowsOriginY
            lastResizedRowCount = rowCount
            lastResizedRowsVersion = rowsVersion
            lastResizedShowsHeader = showsHeader

            let nextSize = CGSize(
                width: width,
                height: pageScrollGeometry?.documentHeight(
                    rowsHeight: rowHeightCache.totalHeight,
                    viewportHeight: viewportHeight
                ) ?? max(1, viewportHeight, rowHeightCache.totalHeight)
            )
            if documentView.frame.size != nextSize {
                documentView.setFrameSize(nextSize)
            }
            clampHorizontalScrollOffset(contentWidth: width)
            reflowVisibleRows(anchor: anchor)
            lastResizedBodyVisibleHeight = tableBodyVisibleRect(for: scrollView).height
            if rowMeasurementLayoutChanged {
                invalidateColumnLayoutChange(
                    oldLayout: oldLayout,
                    newLayout: newLayout
                )
                lastHeaderHorizontalOffset = scrollView.contentView.bounds.origin.x
                headerView?.refreshHeaderHosts()
            } else if oldSize.width != nextSize.width {
                refreshHeaderForHorizontalScrollIfNeeded(force: true)
            } else {
                refreshHeaderForHorizontalScrollIfNeeded()
            }
            outlineOverlayView?.syncOutlineFrame()
            if (rowMeasurementLayoutChanged || oldSize.width != nextSize.width),
               hoveredCueStateRow != nil
            {
                reevaluateHoverFromCurrentPointer()
            }
        }
    }

    func reflowVisibleRows(
        anchor: DynamicScrollAnchor? = nil,
        explicitTargetRow: Int? = nil
    ) {
        guard !isApplyingDynamicReflow,
              let scrollView,
              let documentView
        else {
            return
        }
        DebugInteractionLatencyProbe.measureTableReflow(window: diagnosticWindowLabel) {
            isApplyingDynamicReflow = true
            defer { isApplyingDynamicReflow = false }

            let resolvedAnchor = anchor ?? captureDynamicScrollAnchor()
            rowHeightCache.configure(rowCount: rowCount, defaultHeight: currentRowHeight)
            if anchor == nil,
               let measurementRange = measurementRowRange(
                    in: tableBodyVisibleRect(for: scrollView)
               )
            {
                for row in measurementRange {
                    _ = measureRow(row, documentWidth: documentView.bounds.width)
                }
            }
            let requiredTargetRow = explicitTargetRow ?? resolvedAnchor?.row
            if let requiredTargetRow,
               requiredTargetRow >= 0,
               requiredTargetRow < rowCount,
               measurementRowRange(
                    in: tableBodyVisibleRect(for: scrollView)
               )?.contains(requiredTargetRow) != true
            {
                _ = measureRow(requiredTargetRow, documentWidth: documentView.bounds.width)
            }

            let nextHeight = pageScrollGeometry?.documentHeight(
                rowsHeight: rowHeightCache.totalHeight,
                viewportHeight: scrollView.contentSize.height
            ) ?? max(1, scrollView.contentSize.height, rowHeightCache.totalHeight)
            if abs(documentView.frame.height - nextHeight) > 0.01 {
                documentView.setFrameSize(CGSize(width: documentView.frame.width, height: nextHeight))
            }
            restoreDynamicScrollAnchor(resolvedAnchor)
            var postRestoreHeightChanged = false
            if let postRestoreRange = measurementRowRange(
                in: tableBodyVisibleRect(for: scrollView)
            ) {
                for row in postRestoreRange {
                    postRestoreHeightChanged = measureRow(
                        row,
                        documentWidth: documentView.bounds.width
                    ) || postRestoreHeightChanged
                }
            }
            if postRestoreHeightChanged {
                let resolvedHeight = pageScrollGeometry?.documentHeight(
                    rowsHeight: rowHeightCache.totalHeight,
                    viewportHeight: scrollView.contentSize.height
                ) ?? max(1, scrollView.contentSize.height, rowHeightCache.totalHeight)
                if abs(documentView.frame.height - resolvedHeight) > 0.01 {
                    documentView.setFrameSize(CGSize(
                        width: documentView.frame.width,
                        height: resolvedHeight
                    ))
                }
                restoreDynamicScrollAnchor(resolvedAnchor)
            }
            pageScrollbar?.syncDetailChromeScrollOffset(scrollView.contentView.bounds.minY)
            pageScrollbar?.metricsDidChange()
            outlineOverlayView?.syncOutlineFrame()
            documentView.setNeedsDisplay(documentView.visibleRect)
            if isMenuOpen {
                repositionOpenMenu()
            }
        }
    }

    func notifyVisibleRowsChanged(force: Bool = false) {
        guard !isCoveredByHigherLayer else { return }
        reflowVisibleRows()
        guard let scrollView,
              let range = measurementRowRange(
                in: tableBodyVisibleRect(for: scrollView)
              )
        else { return }
        // Reflow can temporarily move the clip view while preserving a
        // primary-Cue anchor. Prune only after the visible range settles,
        // otherwise a second layout pass can lose that anchor measurement.
        rowMeasurementCache.retain(rowIndices: range)
        guard force || range != lastNotifiedVisibleRows else { return }
        lastNotifiedVisibleRows = range
        onVisibleRowsChange(range)
    }

    // MARK: - Scrolling Commands

    func scrollToTop() {
        guard let scrollView else {
            return
        }

        scrollView.contentView.scroll(to: CGPoint(
            x: 0,
            y: 0
        ))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        layoutPageChrome()
        invalidateVisibleDocument()
        pageScrollbar?.metricsDidChange()
        notifyVisibleRowsChanged(force: true)
    }

    func scrollToRow(_ row: Int) {
        guard let scrollView, let documentView else {
            return
        }

        let clampedRow = min(max(0, row), max(0, rowCount - 1))
        reflowVisibleRows(explicitTargetRow: clampedRow)
        let maxY = max(0, documentView.bounds.height - scrollView.contentView.bounds.height)
        let localRowY = rowHeightCache.yOffset(for: clampedRow)
        let y = pageScrollGeometry?.scrollOffsetForRow(
            localRowY: localRowY,
            maximumOffset: maxY
        ) ?? min(localRowY, maxY)
        var origin = scrollView.contentView.bounds.origin
        origin.y = y
        scrollView.contentView.scroll(to: origin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        layoutPageChrome()
        documentView.setNeedsDisplay(documentView.visibleRect)
        pageScrollbar?.metricsDidChange()
        notifyVisibleRowsChanged(force: true)
    }

    private func clampHorizontalScrollOffset(contentWidth: CGFloat) {
        guard let scrollView else { return }
        let maxX = max(0, contentWidth - scrollView.contentView.bounds.width)
        var origin = scrollView.contentView.bounds.origin
        let clampedX = min(max(0, origin.x), maxX)
        guard abs(clampedX - origin.x) > 0.5 else { return }
        origin.x = clampedX
        scrollView.contentView.scroll(to: origin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    func refreshHeaderForHorizontalScrollIfNeeded(force: Bool = false) {
        let offset = scrollView?.contentView.bounds.origin.x ?? 0
        guard force || lastHeaderHorizontalOffset != offset else { return }
        lastHeaderHorizontalOffset = offset
        headerView?.refreshHeaderFramesForHorizontalScroll()
    }

    @objc func scrollContentDidChange() {
        updateHoveredCueStateRow(nil)
        layoutPageChrome()
        notifyVisibleRowsChanged()
        pageScrollbar?.metricsDidChange()
        refreshHeaderForHorizontalScrollIfNeeded()
        if isMenuOpen {
            repositionOpenMenu()
        }
    }
}
