import AppKit
import CueSeekerCore

extension SubtitleTableView {
    @MainActor
    final class Coordinator: NSObject {
        var config: Configuration

        var tableName: String { config.tableName }
        var rowCount: Int { config.rowCount }
        var rowProvider: (Int) -> SubtitleTableRow? { config.rowProvider }
        var displayIndexProvider: ((Int) -> Int?)? { config.displayIndexProvider }
        var rowsVersion: Int { config.rowsVersion }
        var columns: Columns { config.columns }
        var showsCueGroup: Bool { config.showsCueGroup }
        var selection: Selection { config.selection }
        var isSelectionMode: Bool { config.selection.isSelectionMode }
        var loadRowsForTextCopy: SubtitleTableTextCopyRowLoader? { config.loadRowsForTextCopy }
        var actions: Actions { config.actions }

        var isEnabled: Bool = true {
            didSet {
                guard oldValue != isEnabled else { return }
                if !isEnabled {
                    clearTextSelection()
                    cancelPendingTextInteraction()
                    headerView?.endActivePress(clearsHover: true)
                    updateHoveredColumnID(nil)
                    updateHoveredCueStateRow(nil)
                }
                headerView?.refreshHeaderHosts()
                syncVirtualTableAccessibilityRange()
            }
        }

        var showsHeader: Bool = true {
            didSet {
                guard oldValue != showsHeader else { return }
                headerView?.isHidden = !showsHeader
                headerHeightConstraint?.constant = currentHeaderHeight
                container?.layoutSubtreeIfNeeded()
                outlineOverlayView?.needsDisplay = true
                if pageChrome != nil {
                    refreshPageScrollPresentation()
                }
            }
        }

        var headerHeightConstraint: NSLayoutConstraint?

        var currentHeaderHeight: CGFloat {
            guard showsHeader else { return 0 }
            return WorkbenchControlMetrics.redesignTableHeaderHeight
        }

        var currentRowHeight: CGFloat {
            SubtitleTableCueGeometry.minimumRowHeight
        }

        weak var container: SubtitleTableContainerView?
        weak var headerView: SubtitleVirtualTableHeaderView?
        weak var scrollView: NSScrollView?
        var pageScrollbar: WorkbenchPageScrollbar?
        weak var rowMenuController: SubtitleTableRowMenuHostController?
        weak var documentView: SubtitleVirtualTableDocumentView?
        weak var pageChromeViewport: SubtitleTablePageChromeViewportView?
        weak var outlineOverlayView: SubtitleTableOutlineOverlayView?
        var pageChrome: SubtitleTablePageChrome?
        var scrollablePageChromeHost: SubtitleTablePageChromeHostingView?
        var pinnedPageChromeHost: SubtitleTablePageChromeHostingView?
        var isMenuOpen = false
        var activeMenuAnchor: ActiveMenuAnchor?
        var activeRowMenuRow: Int?
        var pendingMenuReposition = false
        nonisolated(unsafe) var textCopyTask: Task<Void, Never>?

        enum ActiveMenuAnchor {
            /// A right-click anchor is kept in document coordinates, so the
            /// menu travels with the content the pointer landed on.
            case row(row: Int, columnID: String, anchorFrame: CGRect, clickPointInDocument: CGPoint?)
            case rowActionButton(row: Int, fallbackFrame: CGRect)
        }

        /// The registry the open row menu is reported to. nil in hierarchies
        /// outside the main window.
        var interfaceLayers: InterfaceLayerRegistry?
        var isCoveredByHigherLayer = false {
            didSet {
                guard isCoveredByHigherLayer != oldValue else { return }
                if isCoveredByHigherLayer {
                    // A higher surface stops in-flight interaction while retaining
                    // read-only selection across modal Dialog presentation (`S-16`).
                    cancelPendingTextInteraction()
                    WorkbenchStaticTextSelectionCoordinator.shared.cancelActiveDragIfNeeded(for: self)
                    hideCueStateTip()
                } else {
                    reevaluateHoverFromCurrentPointer()
                }
                headerView?.refreshHeaderHosts()
                syncVirtualTableAccessibilityRange()
            }
        }

        /// The layer context read where the table sits. It carries the
        /// registry's freeze answer into this AppKit surface — a menu open on
        /// the table's layer, wherever it hangs, freezes the table exactly
        /// like the table's own row menu does — and it is re-injected into
        /// every view the table hosts, whose own hover gates would otherwise
        /// read a default context that is never frozen.
        var interfaceLayerContext = InterfaceLayerContext() {
            didSet {
                guard interfaceLayerContext.layer != oldValue.layer
                    || interfaceLayerContext.isCovered != oldValue.isCovered
                    || interfaceLayerContext.isFrozen != oldValue.isFrozen
                else {
                    return
                }
                updatePageChromeHosts()
                if interfaceLayerContext.isCovered && !oldValue.isCovered {
                    cancelPendingTextInteraction()
                    WorkbenchStaticTextSelectionCoordinator.shared.cancelActiveDragIfNeeded(for: self)
                    hideCueStateTip()
                }
                guard interfaceLayerContext.isFrozen != oldValue.isFrozen else {
                    return
                }
                if interfaceLayerContext.isFrozen {
                    cancelPendingTextInteraction()
                    headerView?.endActivePress(clearsHover: false)
                    hideCueStateTip()
                } else {
                    reevaluateHoverFromCurrentPointer()
                }
                headerView?.refreshHeaderHosts()
                syncVirtualTableAccessibilityRange()
            }
        }

        let textLayout = SubtitleTextLayout()
        let cueTextMeasurer = SubtitleTableCueTextMeasurer()
        var textSelection = SubtitleTableTextSelectionState()
        var rowMeasurementCache = SubtitleTableRowHeightCache()
        var rowHeightCache = SubtitleVirtualRowHeightCache()
        var lastRowMeasurementLayoutKey: SubtitleTableRowMeasurementLayoutKey?
        var isApplyingDynamicReflow = false
        var isResizingDocument = false
        var hoveredRow: Int?
        var hoveredColumnID: String?
        var hoveredCueStateRow: Int?
        var hoveredRowActionRow: Int?
        var pressedRowActionRow: Int?
        weak var workbenchAccessibility: WorkbenchAccessibilityCoordinator?
        var accessibilityScope: AccessibilityScope?
        var accessibilityBaseSection: Int = 2
        var registeredAccessibilityScope: AccessibilityScope?
        var accessibilityFocusedSlot: SubtitleTableAccessibilitySlot?
        var cueStateTooltipTargetID = UUID()
        var lastNotifiedVisibleRows: Range<Int>?
        var lastHeaderHorizontalOffset: CGFloat?
        var isScrollbarDragging = false

        enum PendingRowSelectionTarget {
            case rowCheckbox(row: Int)
            case cueStateIndicator(row: Int)
            case rowActionButton(row: Int)
            case cueTextLink(row: Int)
            case selectionModeRow(row: Int, isShiftPressed: Bool)
            case openMenuRowActionAnchor(row: Int)
        }

        var pendingRowSelectionTarget: PendingRowSelectionTarget?

        init(configuration: Configuration) {
            self.config = configuration
        }

        deinit {
            textCopyTask?.cancel()
            NotificationCenter.default.removeObserver(self)
        }

        func attach(
            container: SubtitleTableContainerView,
            headerView: SubtitleVirtualTableHeaderView,
            scrollView: NSScrollView,
            pageScrollbar: WorkbenchPageScrollbar?,
            documentView: SubtitleVirtualTableDocumentView,
            pageChromeViewport: SubtitleTablePageChromeViewportView? = nil,
            outlineOverlay: SubtitleTableOutlineOverlayView? = nil
        ) {
            self.container = container
            self.headerView = headerView
            self.scrollView = scrollView
            self.documentView = documentView
            self.pageChromeViewport = pageChromeViewport
            self.outlineOverlayView = outlineOverlay
            pageChromeViewport?.coordinator = self
            outlineOverlay?.coordinator = self
            headerView.coordinator = self
            headerView.isHidden = !showsHeader
            headerView.refreshHeaderHosts()
            headerView.needsDisplay = true
            documentView.coordinator = self
            documentView.needsDisplay = true
            bindPageScrollbar(pageScrollbar)
            configureScrollbars()
            updatePageChromeHosts()

            container.onLayout = { [weak self] in
                self?.resizeDocument()
                self?.layoutPageChrome()
                self?.outlineOverlayView?.needsDisplay = true
                self?.repositionOpenMenu()
            }
            for (name, selector) in [
                (NSColor.systemColorsDidChangeNotification, #selector(systemColorsDidChange)),
                (Notification.Name.cueSeekerScrollDebounceSettled, #selector(scrollDebounceDidSettle)),
                (Notification.Name.cueSeekerHoverSuppressed, #selector(hoverDidSuppress)),
                (Notification.Name.cueSeekerMousePressEnded, #selector(mousePressDidEnd)),
            ] {
                NotificationCenter.default.addObserver(
                    self,
                    selector: selector,
                    name: name,
                    object: nil
                )
            }
        }

        func update(
            configuration next: Configuration,
            rowsUpdate: TableSandboxRowsUpdate
        ) {
            let previous = self.config
            let tableChanged = next.tableName != previous.tableName
            let nextRowCount = next.rowCount
            let rowCountChanged = nextRowCount != previous.rowCount
            let rowsVersionChanged = next.rowsVersion != previous.rowsVersion
            let rowsChanged = rowCountChanged || rowsVersionChanged
            let effectiveRowsUpdate = rowsChanged ? rowsUpdate : .none
            let showCueGroupChanged = next.showsCueGroup != previous.showsCueGroup
            let columnVisibilityChanged = next.columns.hasLayoutChange(from: previous.columns)
            let headerTitleChanged = next.columns.hasHeaderTitleChange(from: previous.columns)
            let cuePresentationInputChanged = showCueGroupChanged || columnVisibilityChanged
            let heightAffectingCellsWillChange: Bool
            if case .cells(let cells) = effectiveRowsUpdate {
                let heightAffectingColumnIDs: Set<String> = [
                    "dateAdded", "display", "time", "cues", "language",
                ]
                heightAffectingCellsWillChange = cells.contains {
                    heightAffectingColumnIDs.contains($0.columnID)
                }
            } else {
                heightAffectingCellsWillChange = false
            }
            let preservesReloadAnchor = !tableChanged && effectiveRowsUpdate == .reload
            let presentationAnchor = (
                cuePresentationInputChanged || preservesReloadAnchor || heightAffectingCellsWillChange
            )
                ? captureDynamicScrollAnchor()
                : nil

            let shouldResetScroll = next.scrollResetToken != previous.scrollResetToken
            let selectionModeChanged = next.selection.isSelectionMode != previous.selection.isSelectionMode
            let selectionHeaderChanged = next.selection.headerState != previous.selection.headerState
            let selectionAvailabilityChanged =
                next.selection.hasSelectableRows != previous.selection.hasSelectableRows
            self.config = next

            if rowsChanged || shouldResetScroll {
                lastNotifiedVisibleRows = nil
            }

            let isAppendUpdate: Bool
            if case .append = effectiveRowsUpdate {
                isAppendUpdate = true
            } else {
                isAppendUpdate = false
            }
            let resetsMeasuredGeometry = tableChanged ||
                effectiveRowsUpdate == .reload ||
                (rowCountChanged && !isAppendUpdate) ||
                headerTitleChanged
            if resetsMeasuredGeometry || cuePresentationInputChanged {
                rowMeasurementCache.removeAll()
                rowHeightCache.removeAll()
            } else if case .cells(let cells) = effectiveRowsUpdate {
                let heightAffectingColumnIDs: Set<String> = [
                    "dateAdded", "display", "time", "cues", "language",
                ]
                for cell in cells where heightAffectingColumnIDs.contains(cell.columnID) {
                    rowMeasurementCache.remove(rowIndex: cell.row)
                    rowHeightCache.removeHeight(for: cell.row)
                }
            }
            rowHeightCache.configure(rowCount: nextRowCount, defaultHeight: currentRowHeight)

            let needsDocumentResize = tableChanged || rowsChanged || columnVisibilityChanged || headerTitleChanged
            let rowsUpdateInvalidatesTextSelection: Bool
            switch effectiveRowsUpdate {
            case .reload, .cells:
                rowsUpdateInvalidatesTextSelection = true
            case .none, .append:
                rowsUpdateInvalidatesTextSelection = false
            }
            if tableChanged || shouldResetScroll || rowsUpdateInvalidatesTextSelection || columnVisibilityChanged || headerTitleChanged || showCueGroupChanged || selectionModeChanged {
                clearTextSelection()
            }
            if selectionModeChanged {
                cancelPendingTextInteraction()
                headerView?.endActivePress(clearsHover: true)
                updateHoveredRow(nil)
                updateHoveredColumnID(nil)
                updateHoveredCueStateRow(nil)
                updateHoveredRowActionRow(nil)
                updatePressedRowActionRow(nil)
                headerView?.clearHoverState()
                PointerHoverScrollState.shared.suppressHoverUntilMouseMoves()
                if isMenuOpen {
                    dismissMenuDeferred()
                }
            }

            if needsDocumentResize {
                resizeDocument(preserving: presentationAnchor)
            }
            if showCueGroupChanged {
                reflowVisibleRows(anchor: presentationAnchor)
            }
            if rowsChanged || columnVisibilityChanged {
                if isMenuOpen {
                    requestOpenMenuReposition()
                }
            }
            if shouldResetScroll {
                if let scrollTargetRow = config.scrollTargetRow {
                    scrollToRow(scrollTargetRow)
                } else {
                    scrollToTop()
                }
            } else if rowsChanged || columnVisibilityChanged {
                notifyVisibleRowsChanged(force: rowsChanged)
            }
            if showCueGroupChanged {
                invalidateVisibleDocument()
                if isMenuOpen {
                    dismissMenuDeferred()
                }
            }
            if tableChanged || rowsChanged || columnVisibilityChanged || headerTitleChanged || selectionHeaderChanged || selectionModeChanged || selectionAvailabilityChanged {
                headerView?.refreshHeaderHosts()
            }
            if columnVisibilityChanged || headerTitleChanged || selectionHeaderChanged || selectionModeChanged || selectionAvailabilityChanged {
                headerView?.needsDisplay = true
            }
            if columnVisibilityChanged || selectionModeChanged {
                invalidateVisibleDocument()
            }
            invalidateRows(for: effectiveRowsUpdate, rowsChanged: rowsChanged)
            syncVirtualTableAccessibilityRange()
        }

        func canToggleSelectionForRendering() -> Bool {
            guard isEnabled, rowCount > 0 else { return false }
            if let hasSelectableRows = selection.hasSelectableRows {
                return hasSelectableRows
            }
            if selection.unselectableRows.isEmpty {
                return true
            }
            return (0..<rowCount).contains { !selection.unselectableRows.contains($0) }
        }

        /// Whether a click anywhere on the header should select or clear every
        /// row. Same guards the row Checkboxes use.
        var acceptsSelectModeHeaderClick: Bool {
            isSelectionMode
                && canToggleSelectionForRendering()
                && !isMenuOpen
                && !isCoveredByHigherLayer
        }

        func bindPageScrollbar(_ pageScrollbar: WorkbenchPageScrollbar?) {
            guard self.pageScrollbar !== pageScrollbar else { return }
            if let scrollView {
                self.pageScrollbar?.detach(scrollView: scrollView)
            }
            self.pageScrollbar?.onDragStateChanged = nil
            self.pageScrollbar = pageScrollbar
            pageScrollbar?.onDragStateChanged = { [weak self] isDragging in
                self?.setScrollbarDragging(isDragging)
            }
            configureScrollbars()
        }

        func bindRowMenuController(_ controller: SubtitleTableRowMenuHostController?) {
            guard rowMenuController !== controller else { return }
            if isMenuOpen {
                dismissMenuDeferred()
            }
            rowMenuController = controller
        }

        func configureScrollbars() {
            guard let scrollView else { return }
            scrollView.hasVerticalScroller = false
            scrollView.hasHorizontalScroller = false
            scrollView.autohidesScrollers = true
            pageScrollbar?.attach(scrollView: scrollView)
        }

        func toggleAllRowSelection() {
            guard canToggleSelectionForRendering() else { return }
            selection.onToggleAll()
            headerView?.refreshHeaderHosts()
            invalidateVisibleDocument()
        }
    }
}
