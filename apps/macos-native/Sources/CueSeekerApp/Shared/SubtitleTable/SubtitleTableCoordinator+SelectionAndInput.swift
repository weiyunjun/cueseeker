import AppKit
import CueSeekerCore
import SwiftUI

extension SubtitleTableView.Coordinator {
    func cancelPendingTextInteraction() {
        stopTextDragAutoScroll()
        pendingTextInteraction = nil
        pendingRowSelectionTarget = nil
        updatePressedRowActionRow(nil)
    }

    private var effectiveInterfaceLayers: InterfaceLayerRegistry? { interfaceLayers ?? (container?.window as? CueSeekerMainWindow)?.interfaceLayers }

    func isPointOccluded(_ windowPoint: CGPoint) -> Bool {
        effectiveInterfaceLayers?.isPointOccluded(windowPoint, on: interfaceLayerContext.layer, sublayer: interfaceLayerContext.sublayer) ?? false
    }

    func containsOccupiedBodyWindowPoint(_ windowPoint: CGPoint) -> Bool {
        guard rowCount > 0, let documentView else { return false }
        let point = documentView.convert(windowPoint, from: nil)
        return currentTableBodyVisibleRect.contains(point)
            && point.y < rowsOriginY + rowHeightCache.totalHeight
    }

    private func bodyInteractiveControlHit(
        at point: CGPoint,
        row: Int?,
        contentWidth: CGFloat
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
        let layout = tableColumnLayout(
            contentWidth: contentWidth,
            height: max(1, currentTableBodyVisibleRect.height)
        )
        if point.x < layout.indexRect.maxX {
            return (true, row.map { .rowIndexBlank(row: $0) }, nil)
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
            row: row,
            contentWidth: documentView.bounds.width
        ).hit
    }

    private func externalSelectionVerticalWindowRange() -> ClosedRange<CGFloat>? {
        guard let container, container.window != nil else { return nil }
        let topY: CGFloat? = {
            if hasVisibleHeaderView, let headerView {
                return headerView.convert(headerView.bounds, to: nil).standardized.maxY
            }
            return scrollView.map { $0.convert($0.bounds, to: nil).standardized.maxY }
        }()
        guard let topY else { return nil }
        let bottomY: CGFloat
        if rowCount > 0 {
            bottomY = container.convert(container.bounds, to: nil).standardized.minY
        } else if hasVisibleHeaderView, let headerView {
            bottomY = headerView.convert(headerView.bounds, to: nil).standardized.minY
        } else {
            return nil
        }
        guard topY >= bottomY else { return nil }
        return bottomY...topY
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

    private func unlockAutoScrollEdges(
        in interaction: inout PendingTextInteraction,
        windowPoint: CGPoint
    ) {
        guard let scrollView else { return }
        let viewport = scrollView.contentView.convert(scrollView.contentView.bounds, to: nil).standardized
        guard !viewport.isEmpty else { return }
        let edgeZone = SubtitleTableTextDragAutoScrollGeometry.edgeZone
        if interaction.blocksUpwardAutoScroll && windowPoint.y < viewport.maxY - edgeZone {
            interaction.blocksUpwardAutoScroll = false
        }
        if interaction.blocksDownwardAutoScroll && windowPoint.y > viewport.minY + edgeZone {
            interaction.blocksDownwardAutoScroll = false
        }
    }

    private func makePendingTextInteraction(
        startWindowPoint: CGPoint,
        latestWindowPoint: CGPoint,
        anchor: SubtitleTableTextPosition?,
        initialRange: (start: SubtitleTableTextPosition, end: SubtitleTableTextPosition)? = nil,
        didDrag: Bool = false,
        selectionHasBegun: Bool = false
    ) -> PendingTextInteraction {
        let viewport = scrollView.map {
            $0.contentView.convert($0.contentView.bounds, to: nil).standardized
        } ?? .zero
        let edgeZone = SubtitleTableTextDragAutoScrollGeometry.edgeZone
        var interaction = PendingTextInteraction(
            startPoint: startWindowPoint,
            anchor: anchor,
            initialRange: initialRange,
            didDrag: didDrag,
            selectionHasBegun: selectionHasBegun,
            latestWindowPoint: latestWindowPoint,
            blocksUpwardAutoScroll: !viewport.isEmpty && startWindowPoint.y >= viewport.maxY - edgeZone,
            blocksDownwardAutoScroll: !viewport.isEmpty && startWindowPoint.y <= viewport.minY + edgeZone
        )
        unlockAutoScrollEdges(in: &interaction, windowPoint: latestWindowPoint)
        return interaction
    }

    var canBeginExternalTextSelection: Bool {
        !isPointerFrozen &&
            isEnabled &&
            !isSelectionMode &&
            pendingTextInteraction == nil &&
            container != nil &&
            container?.window != nil &&
            documentView != nil &&
            headerView != nil &&
            !visibleTextColumnOrder().isEmpty
    }

    func beginExternalTextSelection(
        startWindowPoint: CGPoint,
        currentWindowPoint: CGPoint
    ) -> Bool {
        guard canBeginExternalTextSelection,
              !isPointOccluded(startWindowPoint),
              let verticalRange = externalSelectionVerticalWindowRange(),
              verticalRange.contains(startWindowPoint.y) || verticalRange.contains(currentWindowPoint.y),
              let anchor = textPosition(atWindowPoint: startWindowPoint, requiresTextHit: false),
              let focus = textPosition(atWindowPoint: currentWindowPoint, requiresTextHit: false),
              anchor != focus
        else {
            return false
        }

        hideCueStateTip()
        var interaction = makePendingTextInteraction(
            startWindowPoint: startWindowPoint,
            latestWindowPoint: currentWindowPoint,
            anchor: anchor,
            didDrag: true
        )
        beginPendingTextSelectionIfPossible(&interaction)
        guard interaction.selectionHasBegun else { return false }
        pendingTextInteraction = interaction
        updateTextSelectionFocus(atWindowPoint: currentWindowPoint, for: interaction)
        updateTextDragAutoScrollState(for: interaction)
        return true
    }

    func updateExternalTextSelection(windowPoint: CGPoint) -> Bool {
        handleMouseDragged(windowPoint: windowPoint)
    }

    func endExternalTextSelection(windowPoint: CGPoint) -> Bool {
        handleMouseUp(windowPoint: windowPoint)
    }

    func cancelExternalTextSelection() {
        cancelPendingTextInteraction()
    }

    func startTextDragAutoScrollIfNeeded() {
        guard textDragAutoScrollTimer == nil else { return }
        let timer = Timer(
            timeInterval: 1.0 / 30.0,
            target: self,
            selector: #selector(textDragAutoScrollTick),
            userInfo: nil,
            repeats: true
        )
        textDragAutoScrollTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func updateTextDragAutoScrollState(
        for interaction: PendingTextInteraction
    ) {
        guard let target = textDragAutoScrollTarget(for: interaction),
              target.nextOrigin != target.currentOrigin
        else {
            stopTextDragAutoScroll()
            return
        }
        startTextDragAutoScrollIfNeeded()
    }

    func stopTextDragAutoScroll() {
        textDragAutoScrollTimer?.invalidate()
        textDragAutoScrollTimer = nil
    }

    @objc func textDragAutoScrollTick() {
        guard let interaction = pendingTextInteraction,
              interaction.didDrag,
              interaction.selectionHasBegun,
              interaction.anchor != nil,
              let scrollView
        else {
            stopTextDragAutoScroll()
            return
        }
        if let window = documentView?.window,
           !PointerHoverSession.hasActivePrimaryButtonPress(in: window)
        {
            cancelPendingTextInteraction()
            return
        }
        guard let target = textDragAutoScrollTarget(for: interaction),
              target.nextOrigin != target.currentOrigin
        else {
            stopTextDragAutoScroll()
            return
        }
        let clipView = scrollView.contentView
        clipView.scroll(to: target.nextOrigin)
        scrollView.reflectScrolledClipView(clipView)
        refreshHeaderForHorizontalScrollIfNeeded()
        pageScrollbar?.metricsDidChange()
        notifyVisibleRowsChanged()
        updateTextSelectionFocus(atWindowPoint: interaction.latestWindowPoint, for: interaction)
    }

    func textDragAutoScrollTarget(
        for interaction: PendingTextInteraction
    ) -> (currentOrigin: CGPoint, nextOrigin: CGPoint)? {
        guard interaction.didDrag,
              interaction.selectionHasBegun,
              interaction.anchor != nil,
              let scrollView,
              let documentView
        else {
            return nil
        }
        let clipView = scrollView.contentView
        let viewport = clipView.convert(clipView.bounds, to: nil)
        let allowsVerticalScrolling: Bool
        if interaction.anchor?.row == .header,
           let headerView
        {
            let headerRect = headerView.convert(headerView.bounds, to: nil)
            allowsVerticalScrolling = interaction.latestWindowPoint.y < headerRect.minY
        } else {
            allowsVerticalScrolling = true
        }
        let currentOrigin = clipView.bounds.origin
        var nextOrigin = SubtitleTableTextDragAutoScrollGeometry.nextOrigin(
            pointer: interaction.latestWindowPoint,
            viewport: viewport,
            currentOrigin: currentOrigin,
            contentSize: documentView.bounds.size,
            viewportSize: clipView.bounds.size,
            allowsVerticalScrolling: allowsVerticalScrolling
        )
        if interaction.blocksUpwardAutoScroll && nextOrigin.y < currentOrigin.y {
            nextOrigin.y = currentOrigin.y
        }
        if interaction.blocksDownwardAutoScroll && nextOrigin.y > currentOrigin.y {
            nextOrigin.y = currentOrigin.y
        }
        return (currentOrigin, nextOrigin)
    }

    func updateTextSelectionFocus(
        atWindowPoint windowPoint: CGPoint,
        for interaction: PendingTextInteraction? = nil
    ) {
        guard let focus = textPosition(
            atWindowPoint: windowPoint,
            requiresTextHit: false
        ) else {
            return
        }
        let previousSelection = textSelection
        if let initialRange = interaction?.initialRange {
            if focus < initialRange.start {
                textSelection.begin(at: initialRange.end)
                textSelection.updateFocus(to: focus)
            } else if focus > initialRange.end {
                textSelection.begin(at: initialRange.start)
                textSelection.updateFocus(to: focus)
            } else {
                textSelection.begin(at: initialRange.start)
                textSelection.updateFocus(to: initialRange.end)
            }
        } else {
            textSelection.updateFocus(to: focus)
        }
        invalidateTextSelectionChange(from: previousSelection)
    }

    func clearTextSelection() {
        cancelPendingTextInteraction()
        let previousSelection = textSelection
        textSelection.clear()
        invalidateTextSelectionChange(from: previousSelection)
    }

    var canCopyTableTextSelection: Bool {
        guard isEnabled,
              !isSelectionMode,
              !isCoveredByHigherLayer,
              !interfaceLayerContext.isCovered,
              textSelection.hasSelection,
              !visibleTextColumnOrder().isEmpty,
              let container,
              let window = container.window,
              !container.isHiddenOrHasHiddenAncestor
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

    @discardableResult
    func copyTableTextSelectionForWindow(to pasteboard: NSPasteboard = .general) -> Bool {
        guard canCopyTableTextSelection else {
            return false
        }
        copyTableTextSelection(to: pasteboard)
        return true
    }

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

    private var hasSecondaryOrMiddleMousePress: Bool {
        let window = documentView?.window ?? headerView?.window
        return window.flatMap { PointerHoverSession.pressState(in: $0)?.blocksAllHover } == true
    }

    private func allowsBodyHoverUpdate() -> Bool {
        if hasSecondaryOrMiddleMousePress || SubtitleTableActiveTextDragState.isDraggingSelection {
            clearHover()
            headerView?.clearHoverState()
            return false
        }
        if pendingTextInteraction != nil || pendingRowSelectionTarget != nil {
            return false
        }
        let window = documentView?.window ?? headerView?.window
        if isScrollbarDragging
            || headerView?.hasActivePress == true
            || (window.map { PointerHoverSession.hasActiveExternalPress(in: $0) } ?? false)
        {
            clearHover()
            return false
        }
        return true
    }

    func reevaluateHoverFromCurrentPointer() {
        guard !isPointerFrozen,
              !AppCursorVisibility.isCursorHidden,
              !PointerHoverScrollState.shared.isHoverSuppressed,
              let window = documentView?.window
        else {
            return
        }
        guard allowsBodyHoverUpdate() else {
            return
        }
        let screenPoint = NSEvent.mouseLocation
        let isPointerOverWindow = NSWindow.windowNumber(at: screenPoint, belowWindowWithWindowNumber: 0) == window.windowNumber
        if isPointerOverWindow {
            handleMouseHover(windowPoint: window.mouseLocationOutsideOfEventStream)
        } else {
            clearHover()
            headerView?.clearHoverState()
        }
    }

    func copyTableTextSelection(to pasteboard: NSPasteboard = .general) {
        guard isEnabled,
              !isSelectionMode,
              textSelection.hasSelection
        else {
            return
        }
        let request = SubtitleTableTextCopyRequest(
            selection: textSelection,
            columns: visibleTextColumnOrder().map {
                SubtitleTableTextCopyColumn(id: $0, title: headerTitle(for: $0))
            },
            rowCount: textSelection.selectsAllResults
                ? allResultsTextCopyRowCount
                : rowCount,
            showsCueGroup: showsCueGroup
        )
        guard !request.columns.isEmpty else { return }

        textCopyTask?.cancel()
        textCopyTask = nil
        let initialPasteboardChangeCount = pasteboard.changeCount
        if request.bodyRowRange.isEmpty {
            let builder = SubtitleTableTextCopyBuilder(request: request)
            guard pasteboard.changeCount == initialPasteboardChangeCount else { return }
            _ = SubtitleTableClipboard.copy(
                representations: builder.representations,
                to: pasteboard
            )
            return
        }

        let loader = request.selection.selectsAllResults
            ? loadRowsForTextCopy
            : nil
        let capturedRowProvider = rowProvider
        textCopyTask = Task { @MainActor in
            var builder = SubtitleTableTextCopyBuilder(request: request)
            let batchSize = 512
            var batchStart = request.bodyRowRange.lowerBound
            while batchStart < request.bodyRowRange.upperBound {
                guard !Task.isCancelled else { return }
                let batchEnd = min(batchStart + batchSize, request.bodyRowRange.upperBound)
                let batchRange = batchStart..<batchEnd
                let rows: [SubtitleTableRow]?
                if let loader {
                    rows = await loader(batchRange)
                } else {
                    let loadedRows = batchRange.compactMap(capturedRowProvider)
                    rows = loadedRows.count == batchRange.count ? loadedRows : nil
                }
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
                representations: builder.representations,
                to: pasteboard
            )
        }
    }

    func textSelectionProjection(
        _ selection: SubtitleTableTextSelectionState,
        for row: SubtitleTableTextRow
    ) -> TextSelectionRowProjection {
        guard selection.hasSelection else { return .none }
        if selection.selectsAllResults {
            return .full
        }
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

    /// The one answer to "may the table follow the pointer". A table that
    /// a higher layer covers, that has its own menu open, or whose layer
    /// the registry reports frozen — any menu open on it, wherever it
    /// hangs — keeps its picture: hover, cursor shapes, everything.
    /// Every pointer-following path asks this and nothing else.
    var isPointerFrozen: Bool {
        isCoveredByHigherLayer || isMenuOpen
            || (effectiveInterfaceLayers?.isFrozen(interfaceLayerContext.layer)
                ?? interfaceLayerContext.isFrozen)
    }

    func headerPointerShape(atWindowPoint windowPoint: CGPoint) -> PointerShape {
        guard !isPointerFrozen, !isPointOccluded(windowPoint) else { return .arrow }
        if SubtitleTableActiveTextDragState.isDraggingSelection {
            return .iBeam
        }
        if hasSecondaryOrMiddleMousePress
            || headerView?.hasActivePress == true
            || pendingRowSelectionTarget != nil
        {
            return .arrow
        }
        let window = headerView?.window ?? documentView?.window
        if pendingTextInteraction == nil,
           let window,
           PointerHoverSession.hasActiveExternalPress(in: window)
        {
            return .arrow
        }
        guard isEnabled,
              !isSelectionMode,
              showsHeader,
              let headerView,
              !headerView.isHidden
        else {
            return .arrow
        }
        let point = headerView.convert(windowPoint, from: nil)
        guard headerView.bounds.contains(point) else {
            return .arrow
        }
        return isHeaderTextHitForInteraction(at: point) ? .iBeam : .arrow
    }

    /// The table's answer to the pointer, asked by `AppPointerShape` when
    /// the pointer really moved. Playable cue text takes the hand and
    /// selectable text the I-beam; a frozen table, Select Mode and
    /// everything else answer the arrow. Only the row under the pointer
    /// is laid out for the answer.
    func pointerShape(atWindowPoint windowPoint: CGPoint) -> PointerShape {
        guard !isPointerFrozen, !isPointOccluded(windowPoint), let documentView else {
            return .arrow
        }
        if SubtitleTableActiveTextDragState.isDraggingSelection {
            return .iBeam
        }
        if hasSecondaryOrMiddleMousePress {
            return .arrow
        }
        let point = documentView.convert(windowPoint, from: nil)
        let visibleRect = currentTableBodyVisibleRect
        if let pendingRowSelectionTarget {
            guard case .cueTextLink(let originRow) = pendingRowSelectionTarget,
                  visibleRect.contains(point),
                  rowAtDocumentPoint(point) == originRow,
                  !isPointInRowActionButton(row: originRow, point: point),
                  !isPointInCueStateIndicator(row: originRow, point: point),
                  rowProvider(originRow)?.cueState.isUnavailable != true,
                  isPointInCueText(row: originRow, point: point)
            else {
                return .arrow
            }
            return .grab
        }
        if headerView?.hasActivePress == true {
            return .arrow
        }
        if pendingTextInteraction == nil,
           let window = documentView.window,
           PointerHoverSession.hasActiveExternalPress(in: window)
        {
            return .arrow
        }
        guard visibleRect.contains(point),
              let row = rowAtDocumentPoint(point)
        else {
            return .arrow
        }
        let rows = row..<(row + 1)
        if isPointInRowActionButton(row: row, point: point)
            || isPointInCueStateIndicator(row: row, point: point)
        {
            return .arrow
        }
        if pendingTextInteraction == nil,
           interactiveCellRects(in: visibleRect, rows: rows)
               .contains(where: { $0.contains(point) })
        {
            return .grab
        }
        if selectableTextRects(
            in: visibleRect,
            documentWidth: documentView.bounds.width,
            rows: rows
        ).contains(where: { $0.contains(point) }) {
            return .iBeam
        }
        return .arrow
    }

    /// Select Mode has no hand anywhere: a press on the row ticks its
    /// checkbox instead of playing, so no part of it is playable cue text.
    func interactiveCellRects(
        in visibleRect: CGRect,
        rows: Range<Int>? = nil
    ) -> [CGRect] {
        guard isEnabled,
              !isSelectionMode,
              !isMenuOpen,
              !isCoveredByHigherLayer,
              let range = rows ?? visibleRowRange(in: visibleRect)
        else {
            return []
        }

        return range.flatMap { row -> [CGRect] in
            guard let model = rowProvider(row),
                  !model.cueState.isUnavailable
            else {
                return []
            }
            let candidateRects = [
                cellContentHoverRectInDocument(row: row, columnID: "cues"),
            ].compactMap { $0 }
            return candidateRects.compactMap { candidateRect in
                let cursorRect = candidateRect.intersection(visibleRect)
                guard !cursorRect.isNull, cursorRect.width > 0, cursorRect.height > 0 else {
                    return nil
                }
                return cursorRect
            }
        }
    }

    func selectableTextRects(
        in visibleRect: CGRect,
        documentWidth: CGFloat,
        rows: Range<Int>? = nil
    ) -> [CGRect] {
        guard isEnabled,
              !isSelectionMode,
              !isMenuOpen,
              !isCoveredByHigherLayer,
              let range = rows ?? visibleRowRange(in: visibleRect)
        else {
            return []
        }

        let allColumnIDs = visibleTextColumnOrder()
        let staticColumnIDs = allColumnIDs.filter {
            $0 != "cues"
        }
        return range.flatMap { row -> [CGRect] in
            guard let model = rowProvider(row) else { return [] }
            let rowRect = rectForRow(row, width: documentWidth)
            let rowColumnIDs = model.cueState.isUnavailable ? allColumnIDs : staticColumnIDs
            return rowColumnIDs.flatMap { columnID in
                textLayout.clippedUsedRects(
                    for: textFragments(row: row, columnID: columnID, rowRect: rowRect),
                    in: visibleRect
                )
            }
        }
    }

    func rowAtDocumentPoint(_ point: CGPoint) -> Int? {
        guard rowCount > 0 else { return nil }
        guard point.y >= rowsOriginY else { return nil }
        let row = rowHeightCache.rowIndex(atY: point.y - rowsOriginY)
        let rect = rectForRow(row, width: documentView?.bounds.width ?? 0)
        return rect.contains(point) ? row : nil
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
        if columnID == "language" {
            return tagContentHoverRect(
                tags: model.tags,
                in: cellRect,
                trailing: SubtitleTableMetrics.trailingInset
            )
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

    private var hasVisibleHeaderView: Bool {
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
                return hasVisibleHeaderView
                    ? projectedHeaderTextPosition(forDocumentPoint: point)
                    : nil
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

    func hoveredDataColumnID(row: Int, point: CGPoint) -> String? {
        guard !isSelectionMode,
              row >= 0,
              row < rowCount,
              rowProvider(row) != nil
        else {
            return nil
        }
        if rowProvider(row)?.cueState.isUnavailable != true,
           let hoverRect = cellContentHoverRectInDocument(row: row, columnID: "cues"),
           hoverRect.contains(point) {
            return "cues"
        }
        return nil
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

    func handleMouseHover(windowPoint: CGPoint) {
        // A frozen table keeps its picture: the row a menu hangs off, or
        // the one lit when the freeze began, keeps its highlight, and no
        // other row takes one, wherever the pointer goes.
        if isPointerFrozen {
            return
        }
        if isPointOccluded(windowPoint) {
            clearHover()
            return
        }
        guard allowsBodyHoverUpdate() else {
            return
        }
        // The Selection Action Overlay floats over the table. Inside it the
        // table keeps the row it had when the pointer moved in, and takes a
        // new one only after the pointer moves back onto the table.
        if isSelectionMode,
           let overlayFrame = selection.overlayAnchor?.windowFrame,
           overlayFrame.contains(windowPoint) {
            return
        }
        guard let documentView else { return }
        let point = documentView.convert(windowPoint, from: nil)
        guard currentTableBodyVisibleRect.contains(point) else {
            clearHover()
            return
        }
        let row = rowAtDocumentPoint(point)
        updateHoveredRow(row)
        if isSelectionMode {
            updateHoveredCueStateRow(nil)
            updateHoveredColumnID(nil)
            updateHoveredRowActionRow(nil)
            updateHoveredCueTextRow(nil)
            return
        }
        let rowActionRow = row.flatMap {
            isPointInRowActionButton(row: $0, point: point) ? $0 : nil
        }
        let cueStateRow = rowActionRow == nil
            ? row.flatMap { isPointInCueStateIndicator(row: $0, point: point) ? $0 : nil }
            : nil
        updateHoveredCueStateRow(cueStateRow)
        let hoveredColumn = (rowActionRow == nil && cueStateRow == nil)
            ? row.flatMap { hoveredDataColumnID(row: $0, point: point) }
            : nil
        updateHoveredColumnID(hoveredColumn)
        let cueTextRow = (rowActionRow == nil && cueStateRow == nil)
            ? row.flatMap {
                hoveredColumn == "cues"
                    && rowProvider($0)?.cueState.isUnavailable != true
                    && isPointInCueText(row: $0, point: point)
                    ? $0
                    : nil
            }
            : nil
        updateHoveredRowActionRow(rowActionRow)
        updateHoveredCueTextRow(cueTextRow)
    }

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

    func applyImmediateMultiClickSelection(
        range: (start: SubtitleTableTextPosition, end: SubtitleTableTextPosition),
        startWindowPoint: CGPoint
    ) {
        WorkbenchStaticTextSelectionCoordinator.shared.clearReadOnlySelections(
            in: documentView?.window,
            clearTable: false
        )
        let previousSelection = textSelection
        textSelection.begin(at: range.start)
        textSelection.updateFocus(to: range.end)
        invalidateTextSelectionChange(from: previousSelection)
        pendingTextInteraction = makePendingTextInteraction(
            startWindowPoint: startWindowPoint,
            latestWindowPoint: startWindowPoint,
            anchor: range.start,
            initialRange: range,
            selectionHasBegun: true
        )
    }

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
            row: row,
            contentWidth: documentView.bounds.width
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
        WorkbenchStaticTextSelectionCoordinator.shared.clearReadOnlySelections(
            in: documentView.window,
            clearTable: false
        )

        if let multiClickRange = bodyStaticCellMultiClickSelectionRange(
            at: point,
            clickCount: clickCount
        ) {
            pendingRowSelectionTarget = nil
            applyImmediateMultiClickSelection(
                range: multiClickRange,
                startWindowPoint: windowPoint
            )
            return true
        }

        let exactAnchor = textPosition(atDocumentPoint: point, requiresTextHit: true)
        let anchor = exactAnchor ?? textPosition(
            atDocumentPoint: point,
            requiresTextHit: false
        )
        guard anchor != nil else {
            return false
        }

        pendingRowSelectionTarget = nil
        pendingTextInteraction = makePendingTextInteraction(
            startWindowPoint: windowPoint,
            latestWindowPoint: windowPoint,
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
        let headerLayout = headerColumnLayoutForRendering(
            viewportWidth: headerView.bounds.width,
            height: headerView.bounds.height
        )
        guard headerView.bounds.contains(point),
              !headerLayout.indexRect.contains(point),
              let anchor = headerTextPosition(at: point, requiresTextHit: false)
        else {
            return false
        }

        clearTextSelection()
        WorkbenchStaticTextSelectionCoordinator.shared.clearReadOnlySelections(
            in: headerView.window,
            clearTable: false
        )
        pendingRowSelectionTarget = nil
        if let multiClickRange = headerMultiClickSelectionRange(
            at: point,
            clickCount: clickCount
        ) {
            applyImmediateMultiClickSelection(
                range: multiClickRange,
                startWindowPoint: windowPoint
            )
            return true
        }

        pendingTextInteraction = makePendingTextInteraction(
            startWindowPoint: windowPoint,
            latestWindowPoint: windowPoint,
            anchor: anchor
        )
        return true
    }

    private func syncRowPressHover(
        row: Int?,
        columnID: String? = nil,
        cueTextRow: Int? = nil,
        cueStateRow: Int? = nil,
        rowActionRow: Int? = nil,
        pressedRowActionRow: Int? = nil
    ) {
        let allowHover = !PointerHoverScrollState.shared.isHoverBlocked
        updateHoveredRow(allowHover ? row : nil)
        updateHoveredColumnID(allowHover ? columnID : nil)
        updateHoveredCueTextRow(allowHover ? cueTextRow : nil)
        updateHoveredCueStateRow(allowHover ? cueStateRow : nil)
        updateHoveredRowActionRow(allowHover ? rowActionRow : nil)
        updatePressedRowActionRow(pressedRowActionRow)
    }

    func handleMouseDragged(windowPoint: CGPoint) -> Bool {
        if let selectionTarget = pendingRowSelectionTarget {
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
            case .rowIndexBlank(let row), .selectionModeRow(let row, _):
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
                    columnID: isInLink ? "cues" : nil,
                    cueTextRow: isInLink ? row : nil
                )
            case .openMenuRowActionAnchor:
                break
            }
            return true
        }

        guard var interaction = pendingTextInteraction else {
            return false
        }
        interaction.latestWindowPoint = windowPoint
        unlockAutoScrollEdges(in: &interaction, windowPoint: windowPoint)
        let distance = hypot(
            windowPoint.x - interaction.startPoint.x,
            windowPoint.y - interaction.startPoint.y
        )
        if distance >= Self.textDragThreshold {
            interaction.didDrag = true
        }
        if interaction.didDrag {
            beginPendingTextSelectionIfPossible(&interaction)
        }
        pendingTextInteraction = interaction
        if interaction.didDrag && interaction.selectionHasBegun {
            updateTextSelectionFocus(atWindowPoint: windowPoint, for: interaction)
            updateTextDragAutoScrollState(for: interaction)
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
        if let selectionTarget = pendingRowSelectionTarget {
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
            case .rowIndexBlank, .cueStateIndicator, .openMenuRowActionAnchor:
                break
            }
            return true
        }

        guard var interaction = pendingTextInteraction else {
            return false
        }
        stopTextDragAutoScroll()
        if hypot(
            windowPoint.x - interaction.startPoint.x,
            windowPoint.y - interaction.startPoint.y
        ) >= Self.textDragThreshold {
            interaction.didDrag = true
        }
        if interaction.didDrag {
            beginPendingTextSelectionIfPossible(&interaction)
            if interaction.selectionHasBegun {
                updateTextSelectionFocus(atWindowPoint: windowPoint, for: interaction)
            }
        }
        pendingTextInteraction = nil
        return true
    }

    func beginPendingTextSelectionIfPossible(
        _ interaction: inout PendingTextInteraction
    ) {
        guard !interaction.selectionHasBegun,
              let anchor = interaction.anchor
        else {
            return
        }
        WorkbenchStaticTextSelectionCoordinator.shared.clearReadOnlySelections(
            in: documentView?.window,
            clearTable: false
        )
        let previousSelection = textSelection
        textSelection.begin(at: anchor)
        interaction.selectionHasBegun = true
        invalidateTextSelectionChange(from: previousSelection)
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

    /// An exit AppKit reported. Only a pointer that really left the
    /// table body (or became covered by another window) drops the hover;
    /// one that is still over the unoccluded table was not moved, the table
    /// was, and the hover stays on its row.
    func clearHoverUnlessPointerInside(windowPoint: CGPoint) {
        if let documentView {
            if let window = documentView.window,
               window.windowNumber > 0,
               NSWindow.windowNumber(
                   at: NSEvent.mouseLocation,
                   belowWindowWithWindowNumber: 0
               ) != window.windowNumber {
                clearHover()
                return
            }
            if currentTableBodyVisibleRect.contains(
                documentView.convert(windowPoint, from: nil)
            ) {
                return
            }
        }
        clearHover()
    }

    func clearHover(ignoringFreeze: Bool = false) {
        // The pointer leaving the table for a surface above it is not a
        // reason to drop the highlight underneath: a frozen table keeps
        // its picture until it owns input again.
        if !ignoringFreeze && isPointerFrozen {
            return
        }
        updateHoveredColumnID(nil)
        if ignoringFreeze, let oldRow = hoveredRow {
            hoveredRow = nil
            invalidateRows([oldRow])
        } else {
            updateHoveredRow(nil)
        }
        updateHoveredCueTextRow(nil)
        updateHoveredCueStateRow(nil)
        updateHoveredRowActionRow(nil)
    }

    func updateHoveredRow(_ newRow: Int?) {
        if isCoveredByHigherLayer {
            return
        }
        guard newRow != hoveredRow else { return }
        let oldRow = hoveredRow
        hoveredRow = newRow
        invalidateRows([oldRow, newRow])
    }

    func updateHoveredColumnID(_ newColumnID: String?) {
        guard newColumnID != hoveredColumnID else { return }
        let row = hoveredRow
        hoveredColumnID = newColumnID
        invalidateRows([row])
    }

    func updateHoveredCueTextRow(_ newRow: Int?) {
        guard newRow != hoveredCueTextRow else { return }
        let oldRow = hoveredCueTextRow
        hoveredCueTextRow = newRow
        invalidateRows([oldRow, newRow])
    }

    func updateHoveredCueStateRow(_ newRow: Int?) {
        guard newRow != hoveredCueStateRow else {
            if let newRow {
                showCueStateTip(for: newRow, isSameRow: true)
            }
            return
        }
        let oldRow = hoveredCueStateRow
        hoveredCueStateRow = newRow
        invalidateRows([oldRow, newRow])
        if let newRow {
            cueStateTooltipTargetID = UUID()
            showCueStateTip(for: newRow, isSameRow: false)
        } else {
            hideCueStateTip()
        }
    }

    func showCueStateTip(for row: Int, isSameRow: Bool) {
        guard pendingRowSelectionTarget == nil,
              let documentView,
              let window = documentView.window,
              !PointerHoverSession.hasActivePress(in: window),
              let contentView = window.contentView,
              let model = rowProvider(row),
              model.cueState != .normal,
              let documentRect = cueStateIndicatorRectInDocument(row: row)
        else {
            hideCueStateTip()
            return
        }
        let scenarioID: String
        switch model.cueState {
        case .contentChanged:
            scenarioID = "table.cue_state.content_changed"
        case .unavailable:
            scenarioID = "table.cue_state.unavailable"
        case .normal:
            hideCueStateTip()
            return
        }

        let windowRect = documentView.convert(documentRect, to: nil)
        let windowHeight = contentView.bounds.height
        let anchor = CGRect(
            x: windowRect.minX,
            y: windowHeight - windowRect.maxY,
            width: windowRect.width,
            height: windowRect.height
        )
        let content = TooltipContent.cueState(model.cueState)
        if isSameRow, TooltipCenter.shared.hoveredTarget?.targetID == cueStateTooltipTargetID {
            TooltipCenter.shared.updateAnchor(
                targetID: cueStateTooltipTargetID,
                anchorRect: anchor,
                content: content
            )
        } else {
            TooltipCenter.shared.hoverBegan(
                targetID: cueStateTooltipTargetID,
                surface: .main,
                scenarioID: scenarioID,
                anchorRect: anchor,
                content: content
            )
        }
    }

    func hideCueStateTip() {
        TooltipCenter.shared.hoverEnded(targetID: cueStateTooltipTargetID)
    }

    func updateHoveredRowActionRow(_ newRow: Int?) {
        guard newRow != hoveredRowActionRow else { return }
        let oldRow = hoveredRowActionRow
        hoveredRowActionRow = newRow
        invalidateRows([oldRow, newRow])
    }

    func updatePressedRowActionRow(_ newRow: Int?) {
        guard newRow != pressedRowActionRow else { return }
        let oldRow = pressedRowActionRow
        pressedRowActionRow = newRow
        invalidateRows([oldRow, newRow])
    }
}
