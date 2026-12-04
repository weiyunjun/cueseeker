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

    func cueStateIndicatorRectInDocument(row: Int) -> CGRect? {
        guard let documentView,
              let rowLayout = resolvedRowLayout(for: row, documentWidth: documentView.bounds.width),
              let localRect = rowLayout.cueStateIndicatorRect
        else {
            return nil
        }
        return localRect.offsetBy(dx: 0, dy: rowDocumentY(for: row))
    }

    // MARK: - Row Layout Construction & Cache Lookup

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

    func cellContentHoverRectInDocument(row: Int, columnID: String) -> CGRect? {
        guard let documentView,
              let rowLayout = resolvedRowLayout(for: row, documentWidth: documentView.bounds.width)
        else {
            return nil
        }
        let rowY = rowDocumentY(for: row)
        if columnID == "cues" {
            return rowLayout.cuesHoverRect?.offsetBy(dx: 0, dy: rowY)
        }
        let localRowRect = CGRect(x: 0, y: 0, width: documentView.bounds.width, height: rowLayout.height)
        guard let localCellRect = dataCellRect(
            columnID: columnID,
            rowRect: localRowRect,
            layout: rowLayout.columnLayout
        ),
              let fragments = rowLayout.columnFragments[columnID]
        else {
            return nil
        }
        return contentHoverRect(
            rects: fragments.flatMap(\.usedRects),
            clippedTo: localCellRect
        )?.offsetBy(dx: 0, dy: rowY)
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

    // MARK: - Visible Ranges & Bounded Row Layout Cache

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

    private func buildRowLayout(
        for model: SubtitleTableRow,
        documentWidth: CGFloat,
        reusing previousLayout: SubtitleTableRowLayout? = nil
    ) -> SubtitleTableRowLayout {
        DebugInteractionLatencyProbe.recordTableRowMeasurement(window: diagnosticWindowLabel)
        let baseLayout = tableColumnLayout(contentWidth: documentWidth, height: currentRowHeight)
        let isUnavailable = model.cueState.isUnavailable
        let mutedColor: NSColor? = isUnavailable ? WorkbenchRedesignColors.NS.textMuted : nil
        var otherContentHeights = [SubtitleTableMetrics.checkboxSize]

        struct PendingBodyColumn {
            let columnID: String
            let cellX: CGFloat
            let cellWidth: CGFloat
            let availableWidth: CGFloat
            let utf16Length: Int
            let attributed: NSAttributedString
            let layout: SubtitleTextLayout
        }

        var pendingBodyColumns: [PendingBodyColumn] = []
        pendingBodyColumns.reserveCapacity(3)

        func measureBodyColumn(
            id: String,
            text: String,
            rect: CGRect,
            role: SubtitleTableTextRole
        ) {
            guard !text.isEmpty else { return }
            let availableWidth = max(
                0,
                rect.width - SubtitleTableMetrics.cellLeading - SubtitleTableMetrics.trailingInset
            )
            let reusedFragment = previousLayout?.columnFragments[id]?.first
            let attributed = reusedFragment?.attributed ?? SubtitleTableText.body(
                text,
                role: role,
                foregroundColor: mutedColor
            )
            let layout = reusedFragment?.layout ?? SubtitleTextLayout()
            layout.update(attributedString: attributed, width: availableWidth)
            otherContentHeights.append(layout.usedHeight)
            pendingBodyColumns.append(PendingBodyColumn(
                columnID: id,
                cellX: rect.minX,
                cellWidth: rect.width,
                availableWidth: availableWidth,
                utf16Length: (text as NSString).length,
                attributed: attributed,
                layout: layout
            ))
        }

        if let dateAddedRect = baseLayout.dateAddedRect {
            measureBodyColumn(
                id: "dateAdded",
                text: model.dateAdded,
                rect: dateAddedRect,
                role: .metadata
            )
        }
        if columns.showsDisplayTitleColumn {
            measureBodyColumn(
                id: "display",
                text: model.displayTitle,
                rect: baseLayout.nameRect,
                role: .secondaryContext
            )
        }
        if let timeRect = baseLayout.timeRect {
            measureBodyColumn(
                id: "time",
                text: model.timeRange,
                rect: timeRect,
                role: .metadata
            )
        }

        let tagStyle = SubtitleTableTagStyle.resolve()
        var naturalTagResult: SubtitleTableTagLayoutResult?
        if let languageRect = baseLayout.languageRect {
            let result = naturalTagLayout(
                model.tags,
                availableWidth: max(0, languageRect.width - SubtitleTableMetrics.cellLeading - SubtitleTableMetrics.trailingInset),
                tagStyle: tagStyle
            )
            otherContentHeights.append(result.blockHeight)
            naturalTagResult = result
        }

        let cuesWidth = cuesTextWidth(in: baseLayout.cuesRect, model: model)
        let cueColors = cueTextColors(for: model)
        let previousCueFragments = previousLayout?.columnFragments["cues"]
        let primaryAttributed = previousCueFragments?.first?.attributed
            ?? SubtitleTableCueTextMeasurer.attributedString(
                model.primaryCueText,
                style: .primary,
                foregroundColor: cueColors.primary
            )
        let primaryLayout = previousCueFragments?.first?.layout ?? SubtitleTextLayout()
        primaryLayout.update(attributedString: primaryAttributed, width: cuesWidth)
        let primaryLineCount = primaryLayout.visualLineCount

        let extraTexts = showsCueGroup ? model.additionalCueTexts : []
        var extraLayouts: [(text: String, attributed: NSAttributedString, layout: SubtitleTextLayout)] = []
        extraLayouts.reserveCapacity(extraTexts.count)
        var extraLineCounts: [Int] = []
        extraLineCounts.reserveCapacity(extraTexts.count)
        for (index, text) in extraTexts.enumerated() {
            let previousExtra = (previousCueFragments?.indices.contains(index + 1) == true)
                ? previousCueFragments?[index + 1]
                : nil
            let attributed = previousExtra?.attributed
                ?? SubtitleTableCueTextMeasurer.attributedString(
                    text,
                    style: .extra,
                    foregroundColor: cueColors.extra
                )
            let layout = previousExtra?.layout ?? SubtitleTextLayout()
            layout.update(attributedString: attributed, width: cuesWidth)
            extraLayouts.append((text, attributed, layout))
            extraLineCounts.append(layout.visualLineCount)
        }

        let measurement = SubtitleTableRowMeasurement(
            height: SubtitleTableCueGeometry.rowHeight(
                primaryLineCount: primaryLineCount,
                extraCueLineCounts: extraLineCounts,
                otherContentHeights: otherContentHeights
            ),
            primaryLineCount: primaryLineCount,
            extraCueLineCounts: extraLineCounts
        )
        let columnLayout = tableColumnLayout(
            contentWidth: documentWidth,
            height: measurement.height
        )

        var columnFragments: [String: [SubtitleTableCachedFragment]] = [:]
        columnFragments.reserveCapacity(pendingBodyColumns.count + 2)

        for entry in pendingBodyColumns {
            let cellRect = CGRect(
                x: entry.cellX,
                y: 0,
                width: entry.cellWidth,
                height: measurement.height
            )
            let origin = CGPoint(
                x: cellRect.minX + SubtitleTableMetrics.cellLeading,
                y: max(0, (cellRect.height - entry.layout.usedHeight) / 2)
            )
            columnFragments[entry.columnID] = [
                SubtitleTableCachedFragment(
                    layout: entry.layout,
                    attributed: entry.attributed,
                    origin: origin,
                    width: entry.availableWidth,
                    clipRect: cellRect,
                    logicalUTF16Range: NSRange(location: 0, length: entry.utf16Length)
                ),
            ]
        }

        var laidOutTags: [SubtitleTableLaidOutTag] = []
        if let languageRect = columnLayout.languageRect, let naturalTagResult {
            let top = max(0, (languageRect.height - naturalTagResult.blockHeight) / 2)
            laidOutTags = naturalTagResult.items.map { item in
                SubtitleTableLaidOutTag(
                    tag: item.tag,
                    attributed: item.attributed,
                    textSize: item.textSize,
                    tagRect: item.tagRect.offsetBy(
                        dx: languageRect.minX + SubtitleTableMetrics.cellLeading,
                        dy: top
                    )
                )
            }
            let previousTagFragments = previousLayout?.columnFragments["language"]
            var tagFragments: [SubtitleTableCachedFragment] = []
            tagFragments.reserveCapacity(laidOutTags.count)
            var logicalOffset = 0
            for (index, item) in laidOutTags.enumerated() {
                let length = (item.attributed.string as NSString).length
                let textRect = tagTextRect(for: item, tagStyle: tagStyle)
                let previousTagFragment = (previousTagFragments?.indices.contains(index) == true)
                    ? previousTagFragments?[index]
                    : nil
                let attributed = previousTagFragment?.attributed
                    ?? attributedTagText(item.attributed, isMuted: isUnavailable)
                let tagLayout = previousTagFragment?.layout ?? SubtitleTextLayout()
                tagLayout.update(attributedString: attributed, width: textRect.width)
                tagFragments.append(SubtitleTableCachedFragment(
                    layout: tagLayout,
                    attributed: attributed,
                    origin: textRect.origin,
                    width: textRect.width,
                    clipRect: CGRect(
                        x: textRect.minX,
                        y: item.tagRect.minY,
                        width: textRect.width,
                        height: item.tagRect.height
                    ),
                    logicalUTF16Range: NSRange(location: logicalOffset, length: length)
                ))
                logicalOffset += length + (index == laidOutTags.indices.last ? 0 : 2)
            }
            columnFragments["language"] = tagFragments
        }

        let cuesRect = columnLayout.cuesRect
        let leadingIndent = isUnavailable ? SubtitleTableCueGeometry.unavailableLeadingIndent : 0
        let textX = cuesRect.minX + SubtitleTableCueGeometry.cellLeadingPadding + leadingIndent
        var cueFragments: [SubtitleTableCachedFragment] = []
        cueFragments.reserveCapacity(extraLayouts.count + 1)

        let primaryLength = (model.primaryCueText as NSString).length
        cueFragments.append(SubtitleTableCachedFragment(
            layout: primaryLayout,
            attributed: primaryAttributed,
            origin: CGPoint(x: textX, y: measurement.primaryFirstLineOffset),
            width: cuesWidth,
            clipRect: cuesRect,
            logicalUTF16Range: NSRange(location: 0, length: primaryLength)
        ))
        var logicalOffset = primaryLength + 1
        let extraOffsets = measurement.extraCueOffsets
        for (index, item) in extraLayouts.enumerated() {
            let length = (item.text as NSString).length
            if extraOffsets.indices.contains(index) {
                cueFragments.append(SubtitleTableCachedFragment(
                    layout: item.layout,
                    attributed: item.attributed,
                    origin: CGPoint(x: textX, y: extraOffsets[index]),
                    width: cuesWidth,
                    clipRect: cuesRect,
                    logicalUTF16Range: NSRange(location: logicalOffset, length: length)
                ))
            }
            logicalOffset += length + 1
        }
        columnFragments["cues"] = cueFragments

        let cuesHoverRect = contentHoverRect(
            rects: cueFragments.flatMap(\.usedRects),
            clippedTo: cuesRect
        )

        var indicatorRect: CGRect?
        if model.cueState.icon != nil {
            let size = SubtitleTableMetrics.cueStateIndicatorSize
            if isUnavailable {
                let firstLineMinY = measurement.primaryFirstLineOffset
                let iconY = firstLineMinY + (SubtitleTableCueGeometry.primaryLineHeight - size) / 2
                indicatorRect = CGRect(
                    x: cuesRect.minX + SubtitleTableCueGeometry.cellLeadingPadding,
                    y: iconY,
                    width: size,
                    height: size
                )
            } else if let lastLine = cueFragments.last?.usedRects.last {
                let proposedX = lastLine.maxX + 8
                let maxIndicatorX = cuesRect.maxX
                    - SubtitleTableCueGeometry.cellTrailingPadding
                    - SubtitleTableMetrics.rowActionButtonReservation
                    - size
                let x = min(proposedX, maxIndicatorX)
                indicatorRect = CGRect(
                    x: max(cuesRect.minX, x),
                    y: lastLine.midY - size / 2,
                    width: size,
                    height: size
                )
            }
        }

        var minTextY = CGFloat.greatestFiniteMagnitude
        var maxTextY = -CGFloat.greatestFiniteMagnitude
        for columnID in visibleTextColumnOrder() {
            guard let fragments = columnFragments[columnID] else { continue }
            for fragment in fragments where fragment.attributed.length > 0 {
                guard let rect = fragment.unionUsedRect else { continue }
                minTextY = min(minTextY, rect.minY)
                maxTextY = max(maxTextY, rect.maxY)
            }
        }
        let selectableBounds: (minY: CGFloat, maxY: CGFloat)? = minTextY <= maxTextY
            ? (minTextY, maxTextY)
            : nil

        return SubtitleTableRowLayout(
            measurement: measurement,
            columnLayout: columnLayout,
            columnFragments: columnFragments,
            laidOutTags: laidOutTags,
            cuesHoverRect: cuesHoverRect,
            cueStateIndicatorRect: indicatorRect,
            selectableTextVerticalBounds: selectableBounds
        )
    }

    private func cachedRowLayout(
        for row: Int,
        documentWidth: CGFloat
    ) -> SubtitleTableRowLayout? {
        guard let model = rowProvider(row) else { return nil }
        let layout = tableColumnLayout(contentWidth: documentWidth, height: currentRowHeight)
        return rowLayoutCache.cachedValue(
            rowIndex: row,
            row: model,
            layoutKey: layout.rowMeasurementLayoutKey,
            showsCueGroup: showsCueGroup,
            isEnabled: isEnabled,
            styleRevision: SubtitleTableCueGeometry.styleRevision
        )
    }

    func resolvedRowLayout(
        for row: Int,
        documentWidth: CGFloat
    ) -> SubtitleTableRowLayout? {
        guard row >= 0,
              row < rowCount,
              let model = rowProvider(row)
        else {
            return nil
        }
        let layout = tableColumnLayout(contentWidth: documentWidth, height: currentRowHeight)
        return rowLayoutCache.lookupOrReuse(
            rowIndex: row,
            row: model,
            layoutKey: layout.rowMeasurementLayoutKey,
            showsCueGroup: showsCueGroup,
            isEnabled: isEnabled,
            styleRevision: SubtitleTableCueGeometry.styleRevision
        ) { previousLayout in
            buildRowLayout(
                for: model,
                documentWidth: documentWidth,
                reusing: previousLayout
            )
        }.value
    }

    @discardableResult
    private func measureRow(_ row: Int, documentWidth: CGFloat) -> Bool {
        guard let rowLayout = resolvedRowLayout(for: row, documentWidth: documentWidth) else {
            return false
        }
        return rowHeightCache.setHeight(rowLayout.height, for: row)
    }

    // MARK: - Dynamic Scroll Anchoring, Row View Mounting & Reflow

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
            guard let measurement = cachedRowLayout(
                for: row,
                documentWidth: documentView.bounds.width
            )?.measurement ?? rowLayoutCache.cachedValue(
                rowIndex: row,
                primaryCueIdentity: model.primaryCueIdentity
            )?.measurement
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

    func scrollClipView(to origin: CGPoint) {
        guard let scrollView else { return }
        isAdjustingScrollForHeightDelta = true
        scrollView.contentView.scroll(to: origin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        lastScrollOrigin = scrollView.contentView.bounds.origin
        isAdjustingScrollForHeightDelta = false
    }

    private func restoreDynamicScrollAnchor(_ anchor: DynamicScrollAnchor?) {
        guard let anchor,
              let scrollView,
              let documentView,
              let model = rowProvider(anchor.row),
              model.primaryCueIdentity == anchor.primaryCueIdentity,
              let measurement = cachedRowLayout(
                for: anchor.row,
                documentWidth: documentView.bounds.width
              )?.measurement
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
        scrollClipView(to: origin)
    }

    private func updateDocumentHeightIfNeeded(
        scrollView: NSScrollView,
        documentView: SubtitleVirtualTableDocumentView,
        width: CGFloat
    ) {
        let viewportHeight = max(scrollView.contentSize.height, scrollView.bounds.height)
        let nextHeight = pageScrollGeometry?.documentHeight(
            rowsHeight: rowHeightCache.totalHeight,
            viewportHeight: viewportHeight
        ) ?? max(1, viewportHeight, rowHeightCache.totalHeight)
        if abs(documentView.frame.height - nextHeight) > 0.01
            || abs(documentView.frame.width - width) > 0.01
        {
            documentView.setFrameSize(CGSize(width: width, height: nextHeight))
        }
    }

    func syncMountedRows(forceReconfigure: Bool) {
        guard let scrollView, let documentView else { return }
        guard rowCount > 0 else {
            documentView.unmountAllRowViews()
            return
        }
        let documentWidth = documentView.bounds.width
        guard documentWidth > 0 else { return }
        let visibleRect = tableBodyVisibleRect(for: scrollView)
        guard let targetRange = measurementRowRange(in: visibleRect) else {
            documentView.unmountAllRowViews()
            return
        }
        documentView.recycleRowsOutside(targetRange)
        let layoutKey = tableColumnLayout(
            contentWidth: documentWidth,
            height: currentRowHeight
        ).rowMeasurementLayoutKey
        for row in targetRange {
            let rowView = documentView.dequeueOrMountedRowView(for: row)
            configureRowView(
                rowView,
                forRow: row,
                documentWidth: documentWidth,
                layoutKey: layoutKey,
                forceRedraw: forceReconfigure
            )
        }
    }

    func syncMountedRowsForVerticalScroll() {
        guard !isApplyingDynamicReflow,
              !isResizingDocument,
              let scrollView,
              let documentView
        else {
            return
        }
        guard rowCount > 0 else {
            documentView.unmountAllRowViews()
            return
        }
        let documentWidth = documentView.bounds.width
        guard documentWidth > 0 else { return }

        let visibleRect = tableBodyVisibleRect(for: scrollView)
        guard let targetRange = measurementRowRange(in: visibleRect) else {
            documentView.unmountAllRowViews()
            return
        }
        if documentView.mountedRowRange == targetRange {
            notifyVisibleRowsChanged(range: targetRange)
            return
        }

        let firstVisibleRow = visibleRowRange(in: visibleRect)?.lowerBound
        let anchorYBefore = firstVisibleRow.map { rowDocumentY(for: $0) }
        var anyHeightChanged = false
        for row in targetRange where documentView.mountedRowView(for: row) == nil {
            anyHeightChanged = measureRow(row, documentWidth: documentWidth) || anyHeightChanged
        }

        var settledRange = targetRange
        if anyHeightChanged {
            updateDocumentHeightIfNeeded(
                scrollView: scrollView,
                documentView: documentView,
                width: documentWidth
            )
            if let firstVisibleRow, let anchorYBefore {
                let deltaY = rowDocumentY(for: firstVisibleRow) - anchorYBefore
                if abs(deltaY) > 0.01 {
                    let maxY = max(0, documentView.bounds.height - scrollView.contentView.bounds.height)
                    var origin = scrollView.contentView.bounds.origin
                    origin.y = min(max(0, origin.y + deltaY), maxY)
                    scrollClipView(to: origin)
                    layoutPageChrome()
                }
            }
            if let updatedRange = measurementRowRange(in: tableBodyVisibleRect(for: scrollView)) {
                settledRange = updatedRange
                var secondPassHeightChanged = false
                for row in settledRange where documentView.mountedRowView(for: row) == nil {
                    secondPassHeightChanged = measureRow(row, documentWidth: documentWidth)
                        || secondPassHeightChanged
                }
                if secondPassHeightChanged {
                    updateDocumentHeightIfNeeded(
                        scrollView: scrollView,
                        documentView: documentView,
                        width: documentWidth
                    )
                }
            }
            outlineOverlayView?.syncOutlineFrame()
        }

        documentView.recycleRowsOutside(settledRange)
        let layoutKey = tableColumnLayout(
            contentWidth: documentWidth,
            height: currentRowHeight
        ).rowMeasurementLayoutKey
        for row in settledRange {
            if let existingView = documentView.mountedRowView(for: row) {
                if anyHeightChanged {
                    configureRowView(
                        existingView,
                        forRow: row,
                        documentWidth: documentWidth,
                        layoutKey: layoutKey,
                        forceRedraw: false
                    )
                }
            } else {
                let rowView = documentView.dequeueOrMountedRowView(for: row)
                configureRowView(
                    rowView,
                    forRow: row,
                    documentWidth: documentWidth,
                    layoutKey: layoutKey,
                    forceRedraw: false
                )
            }
        }
        notifyVisibleRowsChanged(range: settledRange)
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
                   let range = measurementRowRange(in: visibleRect)
                {
                    if visibleRect.height > lastResizedBodyVisibleHeight + 0.01
                        || documentView.mountedRowRange != range
                    {
                        for row in range {
                            _ = measureRow(row, documentWidth: width)
                        }
                        updateDocumentHeightIfNeeded(
                            scrollView: scrollView,
                            documentView: documentView,
                            width: width
                        )
                        syncMountedRows(forceReconfigure: false)
                        notifyVisibleRowsChanged(range: range)
                    } else {
                        updateDocumentHeightIfNeeded(
                            scrollView: scrollView,
                            documentView: documentView,
                            width: width
                        )
                    }
                } else {
                    updateDocumentHeightIfNeeded(
                        scrollView: scrollView,
                        documentView: documentView,
                        width: width
                    )
                }
                lastResizedBodyVisibleHeight = visibleRect.height
                pageScrollbar?.metricsDidChange()
                refreshHeaderForHorizontalScrollIfNeeded()
                outlineOverlayView?.syncOutlineFrame()
                return
            }

            let anchor = preservedAnchor ?? (rowMeasurementLayoutChanged ? captureDynamicScrollAnchor() : nil)
            if rowMeasurementLayoutChanged {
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
            reflowVisibleRows(
                anchor: anchor,
                captureAnchorIfMissing: !rowMeasurementLayoutChanged,
                forceReconfigure: rowMeasurementLayoutChanged || dataOrHeaderChanged
            )
            if rowMeasurementLayoutChanged {
                rowLayoutCache.retain(layoutKey: nextRowMeasurementLayoutKey)
            }
            lastResizedBodyVisibleHeight = tableBodyVisibleRect(for: scrollView).height
            if rowMeasurementLayoutChanged {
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
        explicitTargetRow: Int? = nil,
        captureAnchorIfMissing: Bool = true,
        forceReconfigure: Bool = false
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

            let resolvedAnchor = anchor ?? (captureAnchorIfMissing ? captureDynamicScrollAnchor() : nil)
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

            updateDocumentHeightIfNeeded(
                scrollView: scrollView,
                documentView: documentView,
                width: documentView.frame.width
            )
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
                updateDocumentHeightIfNeeded(
                    scrollView: scrollView,
                    documentView: documentView,
                    width: documentView.frame.width
                )
                restoreDynamicScrollAnchor(resolvedAnchor)
            }
            lastScrollOrigin = scrollView.contentView.bounds.origin
            syncMountedRows(forceReconfigure: forceReconfigure)
            pageScrollbar?.syncDetailChromeScrollOffset(scrollView.contentView.bounds.minY)
            pageScrollbar?.metricsDidChange()
            outlineOverlayView?.syncOutlineFrame()
            if isMenuOpen {
                repositionOpenMenu()
            }
        }
    }

    func notifyVisibleRowsChanged(force: Bool = false, range explicitRange: Range<Int>? = nil) {
        guard !isCoveredByHigherLayer else { return }
        guard let range = explicitRange ?? scrollView.flatMap({
            measurementRowRange(in: tableBodyVisibleRect(for: $0))
        }) else {
            return
        }
        guard force || range != lastNotifiedVisibleRows else { return }
        lastNotifiedVisibleRows = range
        onVisibleRowsChange(range)
    }

    // MARK: - Scrolling Commands

    func scrollToTop() {
        guard scrollView != nil else {
            return
        }

        scrollClipView(to: .zero)
        layoutPageChrome()
        syncMountedRowsForVerticalScroll()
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
        scrollClipView(to: origin)
        layoutPageChrome()
        syncMountedRowsForVerticalScroll()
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
        guard !isAdjustingScrollForHeightDelta, let scrollView else { return }
        let origin = scrollView.contentView.bounds.origin
        let verticalChanged = lastScrollOrigin.map { abs($0.y - origin.y) > 0.001 } ?? true
        let horizontalChanged = lastScrollOrigin.map { abs($0.x - origin.x) > 0.001 } ?? true
        lastScrollOrigin = origin

        updateHoveredCueStateRow(nil)
        if horizontalChanged {
            refreshHeaderForHorizontalScrollIfNeeded()
        }
        if verticalChanged {
            layoutPageChrome()
            syncMountedRowsForVerticalScroll()
            pageScrollbar?.metricsDidChange()
        } else if horizontalChanged {
            pageScrollbar?.metricsDidChange()
        }
        if isMenuOpen {
            repositionOpenMenu()
        }
    }
}
