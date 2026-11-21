import AppKit
import CueSeekerCore
import SwiftUI

extension SubtitleTableView.Coordinator {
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
        updateHoveredCueStateRow(nil)
        // The row the menu hangs off stays lit until the menu closes, so
        // it is said here rather than left to whatever the pointer happened
        // to hover on the way in. Hover is frozen from now on.
        updateHoveredRow(row)
        if usesActionButtonAnchor {
            updateHoveredColumnID(nil)
            updateHoveredCueTextRow(nil)
            updateHoveredRowActionRow(row)
        } else if let clickPointInDocument {
            let isActionButtonHit = isPointInRowActionButton(row: row, point: clickPointInDocument)
            let hoveredColumn = isActionButtonHit
                ? nil
                : hoveredDataColumnID(row: row, point: clickPointInDocument)
            updateHoveredColumnID(hoveredColumn)
            let cueTextRow = hoveredColumn == "cues"
                && rowProvider(row)?.cueState.isUnavailable != true
                && isPointInCueText(row: row, point: clickPointInDocument)
                ? row
                : nil
            updateHoveredCueTextRow(cueTextRow)
            updateHoveredRowActionRow(nil)
        } else {
            updateHoveredColumnID(columnID)
            updateHoveredRowActionRow(nil)
        }
        let presentationID = UUID()
        isMenuOpen = true
        activeRowMenuPresentationID = presentationID
        activeRowMenuRow = row
        activeRowMenuColumnID = columnID
        activeRowMenuTarget = target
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
                canOpenFolder: canOpenSubtitleFile(target: target),
                disabledActions: disabledRowActions(for: target),
                destinations: actions.rowActionDestinations,
                target: target
            )
        )
    }

    func dismissMenu() {
        let presentationID = clearMenuCoordinatorState()
        if let presentationID {
            rowMenuController?.clear(id: presentationID)
        }
    }

    func dismissMenuDeferred() {
        let presentationID = clearMenuCoordinatorState()
        guard let presentationID else { return }
        Task { @MainActor [weak self] in
            self?.rowMenuController?.clear(id: presentationID)
        }
    }

    func handleMenuDismissedFromHost() {
        _ = clearMenuCoordinatorState()
    }

    private func clearMenuCoordinatorState() -> UUID? {
        let previousRowMenuRow = activeRowMenuRow
        let previousHoveredRow = hoveredRow
        let previousPresentationID = activeRowMenuPresentationID
        isMenuOpen = false
        activeRowMenuPresentationID = nil
        activeRowMenuRow = nil
        activeRowMenuColumnID = nil
        activeRowMenuTarget = nil
        activeMenuAnchor = nil
        pendingMenuReposition = false
        updateHoveredColumnID(nil)
        updateHoveredCueTextRow(nil)
        updateHoveredRowActionRow(nil)
        updatePressedRowActionRow(nil)
        reevaluateHoverFromCurrentPointer()
        headerView?.refreshHoverFromWindow()
        headerView?.refreshHeaderHosts()
        invalidateRows([previousRowMenuRow, previousHoveredRow])
        return previousPresentationID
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

    func performRowAction(_ action: SubtitleTableRowAction, row: Int) {
        guard let target = rowProvider(row) else { return }
        performRowAction(action, target: target)
    }

    func performRowAction(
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
        case .copyDeepLink:
            copyDeepLink(target: target)
        case .copyCueGroupText:
            copyCueGroup(target: target)
        case .copyTimeRange:
            copyCellText(target: target, columnID: "time")
        case .saveToExcerpt, .moveToList, .duplicateToList:
            break
        case .removeExcerpt:
            actions.onRemoveExcerpt(target)
        }
    }

    func disabledRowActions(
        for target: SubtitleTableRow
    ) -> Set<SubtitleTableRowAction> {
        var actions = target.cueState.disabledRowActions
        if target.primaryCueID.map({ $0 <= 0 }) ?? true {
            actions.insert(.copyDeepLink)
            actions.insert(.saveToExcerpt)
        }
        return actions
    }

    func copyRow(_ row: Int) {
        guard let model = rowProvider(row) else { return }
        copyRow(target: model)
    }

    func copyRow(target: SubtitleTableRow) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(target.primaryCueText, forType: .string)
        actions.onToast?(TableToastRequest.copyCueText)
    }

    func copyDeepLink(target: SubtitleTableRow) {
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

    func copyCueGroup(_ row: Int) {
        guard let model = rowProvider(row) else { return }
        copyCueGroup(target: model)
    }

    func copyCueGroup(target: SubtitleTableRow) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(target.cueGroupCopyText, forType: .string)
        actions.onToast?(TableToastRequest.copyCueGroupText)
    }

    func copyCellText(row: Int, columnID: String) {
        guard let model = rowProvider(row) else { return }
        copyCellText(target: model, columnID: columnID)
    }

    func copyCellText(target: SubtitleTableRow, columnID: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text(for: columnID, model: target), forType: .string)
        if columnID == "time" {
            actions.onToast?(TableToastRequest.copyTimeRange)
        }
    }

    func canOpenSubtitleFile(target: SubtitleTableRow) -> Bool {
        !target.subtitlePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func openSubtitleFile(row: Int) {
        guard let model = rowProvider(row) else { return }
        openSubtitleFile(target: model)
    }

    func openSubtitleFile(target: SubtitleTableRow) {
        let path = target.subtitlePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else { return }
        actions.onOpenSubtitleFile(path)
    }
}
