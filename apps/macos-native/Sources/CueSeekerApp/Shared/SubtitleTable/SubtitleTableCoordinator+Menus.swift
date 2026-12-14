import AppKit
import CueSeekerCore
import SwiftUI

extension SubtitleTableView.Coordinator {
    // MARK: - Row Action Menu Hosting & Actions

    func requestOpenMenuReposition() {
        guard isMenuOpen, !pendingMenuReposition else { return }
        pendingMenuReposition = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.pendingMenuReposition = false
            self.repositionOpenMenu()
        }
    }

    func repositionOpenMenu() {
        guard isMenuOpen else { return }
        rowMenuController?.bumpAnchorRevision()
    }

    /// Live window-coordinate rectangle the open row menu anchors against,
    /// converted from the virtual row/click coordinates on demand for rigid scroll translation.
    func menuAnchorWindowRect() -> CGRect? {
        guard let activeMenuAnchor, let container, container.window != nil else {
            return nil
        }
        switch activeMenuAnchor {
        case .row(let row, let columnID, let anchorFrame, let clickPointInDocument):
            if let clickPointInDocument,
               let documentView,
               documentView.window === container.window
            {
                let windowPoint = documentView.convert(clickPointInDocument, to: nil)
                return CGRect(origin: windowPoint, size: .zero)
            }
            let rectInContainer = rowMenuTriggerFrameInContainer(
                row: row,
                columnID: columnID,
                fallback: anchorFrame
            )
            return container.convert(rectInContainer, to: nil)
        case .rowActionButton(let row, let fallbackFrame):
            let rectInContainer = rowActionButtonFrameInContainer(for: row) ?? fallbackFrame
            return container.convert(rectInContainer, to: nil)
        }
    }

    /// Live visible window-coordinate bounds of the `dots-three` trigger control
    /// so `MenuGate` keeps `Open`/`Pressed` click-drag toggling intact.
    func menuAnchorControlWindowRect() -> CGRect? {
        guard isMenuOpen,
              !isSelectionMode,
              !isCoveredByHigherLayer,
              case .rowActionButton(let row, _) = activeMenuAnchor,
              let documentView,
              documentView.window != nil,
              let buttonRect = rowActionButtonFrameInDocument(for: row)
        else {
            return nil
        }
        let visibleRect = buttonRect.intersection(currentTableBodyVisibleRect)
        guard !visibleRect.isEmpty else {
            return nil
        }
        return documentView.convert(visibleRect, to: nil)
    }

    func isWindowPointInsideRowActionAnchor(_ windowPoint: CGPoint) -> Bool {
        guard !isPointOccluded(windowPoint),
              let rect = menuAnchorControlWindowRect()
        else {
            return false
        }
        return rect.contains(windowPoint)
    }

    func showMenu(
        for row: Int,
        columnID: String = "cues",
        buttonFrame: CGRect,
        clickPointInDocument: CGPoint? = nil,
        usesActionButtonAnchor: Bool = false
    ) {
        guard !isSelectionMode,
              row >= 0,
              row < rowCount,
              let target = rowProvider(row),
              let rowMenuController,
              container != nil
        else {
            return
        }
        cancelPendingTextInteraction()
        _ = workbenchAccessibility?.clearMainFocus(keepTextInputFocus: true)
        updateHoveredBodyTooltipTarget(nil, allowSkipWindow: false)
        headerView?.hideDisplayTitleTooltip()
        // The row the menu hangs off stays lit until the menu closes.
        updateHoveredRow(row)
        if usesActionButtonAnchor {
            updateHoveredColumnID(nil)
            updateHoveredRowActionRow(row)
        } else if let clickPointInDocument {
            let isActionButtonHit = isPointInRowActionButton(row: row, point: clickPointInDocument)
            let hoveredColumn = isActionButtonHit
                ? nil
                : hoveredDataColumnID(row: row, point: clickPointInDocument)
            updateHoveredColumnID(hoveredColumn)
            updateHoveredRowActionRow(nil)
        } else {
            updateHoveredColumnID(columnID)
            updateHoveredRowActionRow(nil)
        }
        let presentationID = UUID()
        isMenuOpen = true
        activeRowMenuRow = row
        activeMenuAnchor = usesActionButtonAnchor
            ? .rowActionButton(row: row, fallbackFrame: buttonFrame)
            : .row(
                row: row,
                columnID: columnID,
                anchorFrame: buttonFrame,
                clickPointInDocument: clickPointInDocument
            )
        pendingMenuReposition = false
        invalidateRows([row])

        rowMenuController.syncOpenState(
            coordinator: self,
            next: SubtitleTableRowMenuPresentation(
                id: presentationID,
                style: actions.rowActionMenuStyle,
                showsCueGroup: showsCueGroup,
                includesOpenFolder: SubtitleTableRowActionMenuModel.includesOpenFolder(
                    forSubtitlePath: target.subtitlePath
                ),
                disabledActions: disabledRowActions(for: target),
                destinations: actions.rowActionDestinations,
                target: target
            )
        )
    }

    func dismissMenu() {
        let presentationID = rowMenuController?.presentation?.id
        clearMenuCoordinatorState()
        if let presentationID {
            rowMenuController?.clear(id: presentationID)
        }
    }

    func dismissMenuDeferred() {
        let presentationID = rowMenuController?.presentation?.id
        clearMenuCoordinatorState()
        guard let presentationID else { return }
        Task { @MainActor [weak self] in
            self?.rowMenuController?.clear(id: presentationID)
        }
    }

    func handleMenuDismissedFromHost() {
        clearMenuCoordinatorState()
    }

    private func clearMenuCoordinatorState() {
        let previousRowMenuRow = activeRowMenuRow
        let previousHoveredRow = hoveredRow
        isMenuOpen = false
        activeRowMenuRow = nil
        activeMenuAnchor = nil
        pendingMenuReposition = false
        updateHoveredColumnID(nil)
        updateHoveredRowActionRow(nil)
        updatePressedRowActionRow(nil)
        reevaluateHoverFromCurrentPointer()
        headerView?.refreshHoverFromWindow()
        headerView?.refreshHeaderHosts()
        invalidateRows([previousRowMenuRow, previousHoveredRow])
    }

    func playRow(_ row: Int) {
        guard !isSelectionMode,
              let model = rowProvider(row),
              !model.cueState.isUnavailable
        else {
            return
        }
        actions.onPlay(model)
    }

    func performRowMenuAction(
        _ action: SubtitleTableRowAction,
        target: SubtitleTableRow
    ) {
        dismissMenu()
        performRowAction(action, target: target)
    }

    func performRowMenuDestinationAction(
        _ action: SubtitleTableRowAction,
        target: SubtitleTableRow,
        destinationID: Int64
    ) {
        guard !disabledRowActions(for: target).contains(action) else {
            return
        }
        dismissMenu()
        switch action {
        case .saveToExcerpt:
            actions.onSaveExcerpt(target, destinationID)
        case .moveToList:
            if let cueID = target.primaryCueID, let isCueInLibrary = actions.isCueInLibrary, !isCueInLibrary(cueID) {
                actions.onToast?(TableToastRequest.cueNotInLibrary)
                return
            }
            actions.onMoveExcerpt(target, destinationID)
        case .duplicateToList:
            if let cueID = target.primaryCueID, let isCueInLibrary = actions.isCueInLibrary, !isCueInLibrary(cueID) {
                actions.onToast?(TableToastRequest.cueNotInLibrary)
                return
            }
            actions.onDuplicateExcerpt(target, destinationID)
        default:
            break
        }
    }

    func performRowMenuCreateListAction(
        _ action: SubtitleTableRowAction,
        target: SubtitleTableRow
    ) {
        guard action.opensDestinationSubmenu,
              !disabledRowActions(for: target).contains(action)
        else {
            return
        }
        dismissMenu()
        if action == .moveToList || action == .duplicateToList {
            if let cueID = target.primaryCueID, let isCueInLibrary = actions.isCueInLibrary, !isCueInLibrary(cueID) {
                actions.onToast?(TableToastRequest.cueNotInLibrary)
                return
            }
        }
        actions.onCreateExcerptList(target, action)
    }

    private func performRowAction(
        _ action: SubtitleTableRowAction,
        target: SubtitleTableRow
    ) {
        guard !disabledRowActions(for: target).contains(action) else {
            return
        }
        switch action {
        case .play:
            actions.onPlay(target)
        case .openSubtitleFolder:
            openSubtitleFile(target: target)
        case .copyCueText:
            copyRow(target: target)
        case .copyCueGroupText:
            copyCueGroup(target: target)
        case .copyDeepLink:
            copyDeepLink(target: target)
        case .copyCueGroupDeepLink:
            copyCueGroupDeepLink(target: target)
        case .saveToExcerpt, .moveToList, .duplicateToList:
            break
        case .removeExcerpt:
            actions.onRemoveExcerpt(target)
        }
    }

    private func disabledRowActions(
        for target: SubtitleTableRow
    ) -> Set<SubtitleTableRowAction> {
        var actions = target.cueState.disabledRowActions
        if target.primaryCueID.map({ $0 <= 0 }) ?? true {
            actions.insert(.copyDeepLink)
            actions.insert(.copyCueGroupDeepLink)
            actions.insert(.saveToExcerpt)
        }
        return actions
    }

    private func copyRow(target: SubtitleTableRow) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(target.primaryCueText, forType: .string)
        actions.onToast?(TableToastRequest.copyCueText)
    }

    private func copyDeepLink(target: SubtitleTableRow) {
        guard let cueID = target.primaryCueID else { return }
        if let isCueInLibrary = actions.isCueInLibrary, !isCueInLibrary(cueID) {
            actions.onToast?(TableToastRequest.cueNotInLibrary)
            return
        }
        _ = CueClipboard.copyDeepLink(
            cueText: target.primaryCueText,
            cueID: cueID,
            to: .general
        )
        actions.onToast?(TableToastRequest.copyDeepLink)
    }

    private func copyCueGroupDeepLink(target: SubtitleTableRow) {
        guard let cueID = target.primaryCueID else { return }
        if let isCueInLibrary = actions.isCueInLibrary, !isCueInLibrary(cueID) {
            actions.onToast?(TableToastRequest.cueNotInLibrary)
            return
        }
        guard CueClipboard.copyDeepLinks(target.additionalCueDeepLinkInputs, to: .general) else {
            return
        }
        actions.onToast?(TableToastRequest.copyCueGroupDeepLink)
    }

    private func copyCueGroup(target: SubtitleTableRow) {
        guard let cueGroupCopyText = target.cueGroupCopyText else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(cueGroupCopyText, forType: .string)
        actions.onToast?(TableToastRequest.copyCueGroupText)
    }

    private func openSubtitleFile(target: SubtitleTableRow) {
        let path = target.subtitlePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard SubtitleTableRowActionMenuModel.includesOpenFolder(forSubtitlePath: path) else {
            return
        }
        actions.onOpenSubtitleFile(path)
    }

    // MARK: - Workbench Accessibility

    private static let virtualRangeID = "workbench.table.virtual"

    var isHeaderCheckboxAccessibilityFocused: Bool {
        accessibilityFocusedSlot == .headerCheckbox
    }

    func unregisterVirtualTableAccessibilityRange() {
        guard let oldScope = registeredAccessibilityScope else { return }
        workbenchAccessibility?.unregisterRange(Self.virtualRangeID, in: oldScope, ownerToken: ObjectIdentifier(self))
        registeredAccessibilityScope = nil
        syncAccessibilityFocusedSlot(nil)
    }

    func syncVirtualTableAccessibilityRange() {
        guard let workbenchAccessibility, let scope = accessibilityScope,
              let container, container.window != nil,
              isEnabled, showsHeader, rowCount > 0, !isCoveredByHigherLayer
        else {
            unregisterVirtualTableAccessibilityRange()
            return
        }
        if let oldScope = registeredAccessibilityScope, oldScope != scope {
            workbenchAccessibility.unregisterRange(Self.virtualRangeID, in: oldScope, ownerToken: ObjectIdentifier(self))
        }
        registeredAccessibilityScope = scope
        let source = SubtitleTableAccessibilityRange(
            hasHeaderSelectAll: canToggleSelectionForRendering(),
            rowCount: rowCount,
            isSelectionMode: isSelectionMode,
            unavailableRows: selection.unselectableRows
        )
        workbenchAccessibility.registerRange(
            Self.virtualRangeID, in: scope, ownerToken: ObjectIdentifier(self),
            view: container, section: accessibilityBaseSection,
            source: .subtitleTable(source),
            reveal: { [weak self] nodeID, _ in
                if let row = SubtitleTableAccessibilitySlot(nodeID: nodeID)?.tableRowIndex {
                    self?.revealRowForAccessibility(row)
                }
            },
            onFocusChange: { [weak self] nodeID in
                self?.syncAccessibilityFocusedSlot(nodeID.flatMap(SubtitleTableAccessibilitySlot.init(nodeID:)))
            },
            onActivateSlot: { [weak self] nodeID in
                guard let slot = SubtitleTableAccessibilitySlot(nodeID: nodeID) else { return false }
                return self?.activateAccessibilitySlot(slot) ?? false
            }
        )
    }

    private func syncAccessibilityFocusedSlot(_ slot: SubtitleTableAccessibilitySlot?) {
        let oldSlot = accessibilityFocusedSlot
        guard oldSlot != slot else { return }
        accessibilityFocusedSlot = slot

        if oldSlot == .headerCheckbox || slot == .headerCheckbox {
            headerView?.refreshHeaderHosts()
            headerView?.needsDisplay = true
        }
        invalidateRows([oldSlot?.tableRowIndex, slot?.tableRowIndex])

        if let row = slot?.tableRowIndex {
            revealRowForAccessibility(row)
        }
    }

    private func revealRowForAccessibility(_ row: Int) {
        guard let scrollView,
              let documentView,
              row >= 0,
              row < rowCount
        else {
            return
        }
        reflowVisibleRows(explicitTargetRow: row)
        let rowRect = rectForRow(row, width: documentView.bounds.width)
        let visibleRect = currentTableBodyVisibleRect
        guard visibleRect.height > 0 else { return }
        var origin = scrollView.contentView.bounds.origin
        let maxY = max(0, documentView.bounds.height - scrollView.contentView.bounds.height)
        if rowRect.minY < visibleRect.minY {
            let delta = visibleRect.minY - rowRect.minY
            origin.y = min(max(0, origin.y - delta), maxY)
        } else if rowRect.maxY > visibleRect.maxY {
            let delta = rowRect.maxY - visibleRect.maxY
            origin.y = min(max(0, origin.y + delta), maxY)
        } else {
            return
        }
        scrollClipView(to: origin)
        layoutPageChrome()
        syncMountedRowsForVerticalScroll()
        pageScrollbar?.metricsDidChange()
        notifyVisibleRowsChanged(force: true)
    }

    private func isSlotVisibleInViewport(_ slot: SubtitleTableAccessibilitySlot) -> Bool {
        if case .headerCheckbox = slot {
            guard showsHeader, canToggleSelectionForRendering(), let headerView, !headerView.isHidden,
                  WorkbenchAccessibilityCoordinator.isProbeVisibleInViewport(headerView)
            else { return false }
            let layout = headerColumnLayoutForRendering(viewportWidth: headerView.bounds.width, height: headerView.bounds.height)
            return WorkbenchAccessibilityCoordinator.isRectVisibleInViewport(
                bounds: SubtitleVirtualTableHeaderView.indexCheckboxRect(in: layout),
                visibleRect: headerView.visibleRect
            )
        }
        guard let row = slot.tableRowIndex, row >= 0, row < rowCount, let documentView else { return false }
        reflowVisibleRows(explicitTargetRow: row)
        let rowRect = rectForRow(row, width: documentView.bounds.width)
        let targetRect: CGRect? = switch slot {
        case .headerCheckbox: nil
        case .rowCheckbox: selection.unselectableRows.contains(row) ? nil : checkboxRect(forRowRect: rowRect)
        case .rowCueText:
            {
                guard !isSelectionMode, let model = rowProvider(row), !model.cueState.isUnavailable,
                      let cellRect = dataCellRect(columnID: "cues", rowRect: rowRect, layout: tableColumnLayout(contentWidth: rowRect.width, height: rowRect.height))
                else { return nil }
                return cellContentHoverRectInDocument(row: row, columnID: "cues") ?? cellRect
            }()
        case .rowActionButton:
            !isSelectionMode && rowProvider(row) != nil ? rowActionButtonFrameInDocument(forRowRect: rowRect) : nil
        }
        return targetRect.map { WorkbenchAccessibilityCoordinator.isRectVisibleInViewport(bounds: $0, visibleRect: currentTableBodyVisibleRect) } ?? false
    }

    @discardableResult
    private func activateAccessibilitySlot(_ slot: SubtitleTableAccessibilitySlot) -> Bool {
        guard isEnabled, !isCoveredByHigherLayer, isSlotVisibleInViewport(slot) else { return false }
        switch slot {
        case .headerCheckbox:
            toggleAllRowSelection()
            return true
        case .rowCheckbox(let row):
            return toggleRowCheckboxFromMouse(row: row)
        case .rowCueText(let row):
            playRow(row)
            return true
        case .rowActionButton(let row):
            guard let buttonFrame = rowActionButtonFrameInContainer(for: row) else { return false }
            showMenu(for: row, columnID: "cues", buttonFrame: buttonFrame, clickPointInDocument: nil, usesActionButtonAnchor: true)
            return true
        }
    }
}
