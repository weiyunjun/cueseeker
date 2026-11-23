import AppKit
import CueSeekerCore

extension SubtitleTableView.Coordinator {
    struct DynamicScrollAnchor {
        let primaryCueIdentity: SubtitleTablePrimaryCueIdentity
        let row: Int
        let primaryFirstLineScreenY: CGFloat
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

    func heightForRow(_ row: Int, width: CGFloat) -> CGFloat {
        _ = width
        return rowHeightCache.height(for: row)
    }

    func rectForRow(_ row: Int, width: CGFloat) -> CGRect {
        let y = rowDocumentY(for: row)
        let height = heightForRow(row, width: width)
        return CGRect(x: 0, y: y, width: width, height: height)
    }

    func rowDocumentY(for row: Int) -> CGFloat {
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

    // MARK: - Visible Ranges & Row Measurement Cache

    func visibleRowRange() -> Range<Int>? {
        guard let scrollView else { return nil }
        return visibleRowRange(in: tableBodyVisibleRect(for: scrollView))
    }

    func visibleRowRange(in rect: CGRect) -> Range<Int>? {
        rowRange(in: rect, overscan: 0)
    }

    func measurementRowRange(in rect: CGRect) -> Range<Int>? {
        rowRange(in: rect, overscan: SubtitleTableCueGeometry.measurementOverscan)
    }

    var currentTableBodyVisibleRect: CGRect {
        guard let scrollView else {
            return documentView?.visibleRect ?? .zero
        }
        return tableBodyVisibleRect(for: scrollView)
    }

    func tableBodyVisibleRect(for scrollView: NSScrollView) -> CGRect {
        guard var visibleRect = pageScrollGeometry?.tableBodyVisibleRect(
            scrollOffset: scrollView.contentView.bounds.minY,
            viewportSize: scrollView.contentView.bounds.size
        ) else {
            return scrollView.contentView.bounds
        }
        visibleRect.origin.x = scrollView.contentView.bounds.minX
        return visibleRect
    }

    func rowRange(in rect: CGRect, overscan: Int) -> Range<Int>? {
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

    func effectiveCuesTextWidth(documentWidth: CGFloat) -> CGFloat {
        let layout = tableColumnLayout(contentWidth: documentWidth, height: currentRowHeight)
        return max(
            1,
            layout.cuesRect.width
                - SubtitleTableCueGeometry.cellLeadingPadding
                - SubtitleTableCueGeometry.cellTrailingPadding
                - SubtitleTableMetrics.rowActionButtonReservation
        )
    }

    func rowMeasurement(
        for model: SubtitleTableRow,
        documentWidth: CGFloat,
        effectiveCuesWidth: CGFloat
    ) -> SubtitleTableRowMeasurement {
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

    func bodyContentHeight(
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

    func tagContentHeight(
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

    func cachedMeasurement(for row: Int, documentWidth: CGFloat) -> SubtitleTableRowMeasurement? {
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
    func measureRow(_ row: Int, documentWidth: CGFloat) -> Bool {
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

    func restoreDynamicScrollAnchor(_ anchor: DynamicScrollAnchor?) {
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
        isResizingDocument = true
        defer { isResizingDocument = false }

        rowHeightCache.configure(rowCount: rowCount, defaultHeight: currentRowHeight)
        let viewportWidth = max(scrollView.contentSize.width, scrollView.bounds.width)
        let width = tableContentWidth(viewportWidth: viewportWidth)
        let oldSize = documentView.frame.size
        let oldLayout = tableColumnLayout(contentWidth: max(1, oldSize.width), height: currentRowHeight)
        let newLayout = tableColumnLayout(contentWidth: width, height: currentRowHeight)
        let nextRowMeasurementLayoutKey = newLayout.rowMeasurementLayoutKey
        let rowMeasurementLayoutChanged = lastRowMeasurementLayoutKey != nil &&
            lastRowMeasurementLayoutKey != nextRowMeasurementLayoutKey
        let anchor = preservedAnchor ?? (rowMeasurementLayoutChanged ? captureDynamicScrollAnchor() : nil)
        if rowMeasurementLayoutChanged {
            rowMeasurementCache.removeAll()
            rowHeightCache.removeAll()
        }
        lastRowMeasurementLayoutKey = nextRowMeasurementLayoutKey

        let nextSize = CGSize(
            width: width,
            height: pageScrollGeometry?.documentHeight(
                rowsHeight: rowHeightCache.totalHeight,
                viewportHeight: scrollView.contentSize.height
            ) ?? max(1, scrollView.contentSize.height, rowHeightCache.totalHeight)
        )
        pageScrollbar?.setNeedsDisplay()
        let sizeChanged = documentView.frame.size != nextSize
        if sizeChanged {
            documentView.setFrameSize(nextSize)
        }
        clampHorizontalScrollOffset(contentWidth: width)
        reflowVisibleRows(anchor: anchor)
        pageScrollbar?.metricsDidChange()
        if rowMeasurementLayoutChanged {
            invalidateColumnLayoutChange(
                oldLayout: oldLayout,
                newLayout: newLayout
            )
            headerView?.refreshHeaderHosts()
            refreshHeaderForHorizontalScrollIfNeeded()
        } else if oldSize.width != nextSize.width {
            refreshHeaderForHorizontalScrollIfNeeded(force: true)
        } else {
            refreshHeaderForHorizontalScrollIfNeeded()
        }
        outlineOverlayView?.needsDisplay = true
        if (rowMeasurementLayoutChanged || oldSize.width != nextSize.width),
           hoveredCueStateRow != nil
        {
            reevaluateHoverFromCurrentPointer()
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
        pageScrollbar?.metricsDidChange()
        pageScrollbar?.setNeedsDisplay()
        outlineOverlayView?.needsDisplay = true
        documentView.setNeedsDisplay(documentView.visibleRect)
        if isMenuOpen {
            repositionOpenMenu()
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
        config.onVisibleRowsChange(range)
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
        pageScrollbar?.setNeedsDisplay()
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
        pageScrollbar?.setNeedsDisplay()
        notifyVisibleRowsChanged(force: true)
    }

    func clampHorizontalScrollOffset(contentWidth: CGFloat) {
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
        headerView?.needsDisplay = true
    }

    @objc func scrollContentDidChange() {
        updateHoveredCueStateRow(nil)
        layoutPageChrome()
        outlineOverlayView?.needsDisplay = true
        notifyVisibleRowsChanged()
        pageScrollbar?.metricsDidChange()
        refreshHeaderForHorizontalScrollIfNeeded()
        if isMenuOpen {
            repositionOpenMenu()
        }
    }
}
