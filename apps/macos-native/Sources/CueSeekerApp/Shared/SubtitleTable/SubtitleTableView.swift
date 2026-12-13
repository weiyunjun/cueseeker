import AppKit
import CueSeekerCore
import SwiftUI

struct SubtitleTableView: NSViewRepresentable {
    struct Columns: Equatable {
        var dateAddedHeader = L("table.column.date_added")
        var displayTitleHeader = L("table.column.name")
        var timeHeader = L("table.column.time_range")
        var cuesHeader = L("table.column.cues")
        var languageHeader = L("table.column.language")
        var columnOrder: [String] = []
        var showsDateAddedColumn = false
        var showsDisplayTitleColumn = true
        var showsTimeColumn = false
        var showsLanguageColumn = false

        func hasLayoutChange(from other: Self) -> Bool {
            columnOrder != other.columnOrder
                || showsDateAddedColumn != other.showsDateAddedColumn
                || showsDisplayTitleColumn != other.showsDisplayTitleColumn
                || showsTimeColumn != other.showsTimeColumn
                || showsLanguageColumn != other.showsLanguageColumn
        }

        func hasHeaderTitleChange(from other: Self) -> Bool {
            dateAddedHeader != other.dateAddedHeader
                || displayTitleHeader != other.displayTitleHeader
                || timeHeader != other.timeHeader
                || cuesHeader != other.cuesHeader
                || languageHeader != other.languageHeader
        }
    }

    struct Selection {
        var isSelectionMode = false
        var isRowSelected: (Int) -> Bool = { _ in false }
        var headerState: WorkbenchCheckboxState = .unchecked
        var hasSelectableRows: Bool? = nil
        var unselectableRows: Set<Int> = []
        var onToggleRow: (Int) -> Void = { _ in }
        var onShiftRow: (Int) -> Void = { _ in }
        var onToggleAll: () -> Void = {}
        /// The Selection Action Overlay's probe, so the pointer stops changing the
        /// table's Hover once it moves onto the Overlay.
        var overlayAnchor: MenuAnchorHandle?
    }

    struct Actions {
        var onPlay: (SubtitleTableRow) -> Void
        var onOpenSubtitleFile: (String) -> Void = { _ in }
        var rowActionMenuStyle: SubtitleTableRowActionMenuStyle = .search
        var rowActionDestinations: [SubtitleTableRowActionDestination] = []
        var onSaveExcerpt: (SubtitleTableRow, Int64) -> Void = { _, _ in }
        var onMoveExcerpt: (SubtitleTableRow, Int64) -> Void = { _, _ in }
        var onDuplicateExcerpt: (SubtitleTableRow, Int64) -> Void = { _, _ in }
        var onCreateExcerptList: (SubtitleTableRow, SubtitleTableRowAction) -> Void = { _, _ in }
        var onRemoveExcerpt: (SubtitleTableRow) -> Void = { _ in }
        var isCueInLibrary: ((Int64) -> Bool)? = nil
        var onToast: ((ToastRequest) -> Void)? = nil
    }

    fileprivate struct Configuration {
        var tableName: String
        var rowCount: Int
        var rowProvider: (Int) -> SubtitleTableRow?
        var displayIndexProvider: ((Int) -> Int?)?
        var rowsVersion: Int
        var columns: Columns
        var showsCueGroup: Bool
        var scrollResetToken: Int
        var scrollTargetRow: Int?
        var onVisibleRowsChange: (Range<Int>) -> Void
        var selection: Selection
        var loadRowsForTextCopy: SubtitleTableTextCopyRowLoader?
        var actions: Actions
    }

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isWorkbenchPageCovered) private var isWorkbenchPageCovered
    @Environment(\.interfaceLayers) private var interfaceLayers
    @Environment(\.interfaceLayerContext) private var interfaceLayerContext
    @Environment(\.workbenchAccessibility) private var workbenchAccessibility
    @Environment(\.resolvedWorkbenchAccessibilityScope) private var accessibilityScope
    @Environment(\.workbenchAccessibilitySection) private var accessibilitySection
    var tableName: String
    var rowCount: Int
    var rowProvider: (Int) -> SubtitleTableRow?
    var displayIndexProvider: ((Int) -> Int?)? = nil
    var rowsVersion: Int
    var rowsUpdate: TableSandboxRowsUpdate
    var columns: Columns
    var showsCueGroup = false
    var scrollResetToken = 0
    var scrollTargetRow: Int?
    var onVisibleRowsChange: (Range<Int>) -> Void = { _ in }
    var selection = Selection()
    var loadRowsForTextCopy: SubtitleTableTextCopyRowLoader?
    var actions: Actions
    var showsHeader: Bool = true
    var usesExternalPageChrome: Bool = false
    @Environment(\.workbenchPageScrollbar) private var pageScrollbar
    @Environment(\.subtitleTableRowMenuController) private var rowMenuController

    private var coordinatorConfiguration: Configuration {
        let safeRowCount = max(0, rowCount)
        return Configuration(
            tableName: tableName,
            rowCount: safeRowCount,
            rowProvider: rowProvider,
            displayIndexProvider: displayIndexProvider,
            rowsVersion: rowsVersion,
            columns: columns,
            showsCueGroup: showsCueGroup,
            scrollResetToken: scrollResetToken,
            scrollTargetRow: scrollTargetRow,
            onVisibleRowsChange: onVisibleRowsChange,
            selection: selection,
            loadRowsForTextCopy: loadRowsForTextCopy,
            actions: actions
        )
    }

    func makeCoordinator() -> Coordinator {
        let coordinator = Coordinator(configuration: coordinatorConfiguration)
        coordinator.showsHeader = showsHeader
        coordinator.usesExternalPageChrome = usesExternalPageChrome
        return coordinator
    }

    func makeNSView(context: Context) -> SubtitleTableContainerView {
        pageScrollbar?.beginDeferringChromeStatePublish()
        defer { pageScrollbar?.endDeferringChromeStatePublish() }
        context.coordinator.isEnabled = isEnabled
        context.coordinator.isCoveredByHigherLayer = isWorkbenchPageCovered
        context.coordinator.interfaceLayers = interfaceLayers
        context.coordinator.interfaceLayerContext = interfaceLayerContext
        context.coordinator.workbenchAccessibility = workbenchAccessibility
        context.coordinator.accessibilityScope = accessibilityScope
        context.coordinator.accessibilityBaseSection = accessibilitySection
        context.coordinator.usesExternalPageChrome = usesExternalPageChrome
        let container = SubtitleTableContainerView()
        container.usesExternalPageChrome = usesExternalPageChrome
        let coordinator = context.coordinator
        container.onWindowChange = { [weak coordinator] in
            coordinator?.syncVirtualTableAccessibilityRange()
        }

        let header = SubtitleVirtualTableHeaderView()
        header.translatesAutoresizingMaskIntoConstraints = usesExternalPageChrome
        header.coordinator = context.coordinator

        let scrollView = SubtitleTableScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.drawsBackground = false
        scrollView.automaticallyAdjustsContentInsets = false

        let documentView = SubtitleVirtualTableDocumentView()
        documentView.coordinator = context.coordinator
        documentView.frame = CGRect(origin: .zero, size: CGSize(width: 1, height: 1))
        scrollView.documentView = documentView
        scrollView.contentView.postsBoundsChangedNotifications = true

        let outlineOverlay = SubtitleTableOutlineOverlayView()
        outlineOverlay.translatesAutoresizingMaskIntoConstraints = false
        outlineOverlay.coordinator = context.coordinator

        context.coordinator.attach(
            container: container,
            headerView: header,
            scrollView: scrollView,
            pageScrollbar: pageScrollbar,
            documentView: documentView,
            outlineOverlay: outlineOverlay
        )
        context.coordinator.bindRowMenuController(rowMenuController)
        WorkbenchStaticTextSelectionCoordinator.shared.registerTableSelectionTarget(
            context.coordinator,
            hostView: container
        )
        NotificationCenter.default.addObserver(
            context.coordinator,
            selector: #selector(Coordinator.scrollContentDidChange),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )

        container.addSubview(scrollView)
        container.addSubview(header)
        container.addSubview(outlineOverlay)

        let headerHeightConstraint = header.heightAnchor.constraint(equalToConstant: context.coordinator.currentHeaderHeight)
        context.coordinator.headerHeightConstraint = headerHeightConstraint

        header.isHidden = !context.coordinator.showsHeader

        NSLayoutConstraint.activate([
            outlineOverlay.topAnchor.constraint(equalTo: container.topAnchor),
            outlineOverlay.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            outlineOverlay.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            outlineOverlay.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])

        if usesExternalPageChrome {
            NSLayoutConstraint.activate([
                scrollView.topAnchor.constraint(equalTo: container.topAnchor),
                scrollView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                scrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                scrollView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            ])
        } else {
            NSLayoutConstraint.activate([
                header.topAnchor.constraint(equalTo: container.topAnchor),
                header.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                header.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                headerHeightConstraint,

                scrollView.topAnchor.constraint(equalTo: header.bottomAnchor),
                scrollView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                scrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                scrollView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            ])
        }

        _ = pageScrollbar?.flushStagedExternalChromeMetrics(rebuildingTableLayout: false)
        context.coordinator.resizeDocument()
        if usesExternalPageChrome {
            context.coordinator.scrollToTop()
        }
        context.coordinator.refreshPageScrollPresentation()
        context.coordinator.notifyVisibleRowsChanged()
        return container
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        nsView _: SubtitleTableContainerView,
        context _: Context
    ) -> CGSize? {
        let resolved = proposal.replacingUnspecifiedDimensions(by: .zero)
        return CGSize(
            width: max(0, resolved.width),
            height: max(0, resolved.height)
        )
    }

    func updateNSView(_ nsView: SubtitleTableContainerView, context: Context) {
        pageScrollbar?.beginDeferringChromeStatePublish()
        defer { pageScrollbar?.endDeferringChromeStatePublish() }
        context.coordinator.usesExternalPageChrome = usesExternalPageChrome
        nsView.usesExternalPageChrome = usesExternalPageChrome
        context.coordinator.bindPageScrollbar(pageScrollbar)
        context.coordinator.bindRowMenuController(rowMenuController)
        context.coordinator.isEnabled = isEnabled
        context.coordinator.isCoveredByHigherLayer = isWorkbenchPageCovered
        context.coordinator.interfaceLayers = interfaceLayers
        context.coordinator.interfaceLayerContext = interfaceLayerContext
        context.coordinator.workbenchAccessibility = workbenchAccessibility
        let accessibilityChanged =
            context.coordinator.accessibilityScope != accessibilityScope
            || context.coordinator.accessibilityBaseSection != accessibilitySection
        context.coordinator.accessibilityScope = accessibilityScope
        context.coordinator.accessibilityBaseSection = accessibilitySection
        WorkbenchStaticTextSelectionCoordinator.shared.registerTableSelectionTarget(
            context.coordinator,
            hostView: nsView
        )
        context.coordinator.showsHeader = showsHeader
        context.coordinator.update(
            configuration: coordinatorConfiguration,
            rowsUpdate: rowsUpdate
        )
        context.coordinator.outlineOverlayView?.syncOutlineFrame()
        if accessibilityChanged {
            context.coordinator.syncVirtualTableAccessibilityRange()
        }
    }

    static func dismantleNSView(
        _ nsView: SubtitleTableContainerView,
        coordinator: Coordinator
    ) {
        let scrollbar = coordinator.pageScrollbar
        scrollbar?.beginDeferringChromeStatePublish()
        defer { scrollbar?.endDeferringChromeStatePublish() }
        if coordinator.isMenuOpen {
            coordinator.dismissMenu()
        }
        Coordinator.unregisterForPointerHover(coordinator)
        coordinator.unregisterVirtualTableAccessibilityRange()
        WorkbenchStaticTextSelectionCoordinator.shared.unregisterTableSelectionTarget(coordinator)
        coordinator.bindRowMenuController(nil)
        coordinator.bindPageScrollbar(nil)
        coordinator.cancelPendingTextInteraction()
        coordinator.hideAllTooltips()
    }
}

extension SubtitleTableView.Columns {
    init(_ tableColumns: [WorkbenchTableColumn]) {
        let titlesByID = Dictionary(
            tableColumns.map { ($0.id, $0.title) },
            uniquingKeysWith: { first, _ in first }
        )
        self.init(
            dateAddedHeader: titlesByID["dateAdded"] ?? L("table.column.date_added"),
            displayTitleHeader: titlesByID["display"] ?? L("table.column.display_title"),
            timeHeader: titlesByID["time"] ?? L("table.column.time_range"),
            cuesHeader: titlesByID["cues"] ?? L("table.column.cues"),
            languageHeader: titlesByID["language"] ?? L("table.column.language"),
            columnOrder: tableColumns.map(\.id),
            showsDateAddedColumn: titlesByID["dateAdded"] != nil,
            showsDisplayTitleColumn: titlesByID["display"] != nil,
            showsTimeColumn: titlesByID["time"] != nil,
            showsLanguageColumn: titlesByID["language"] != nil
        )
    }
}

/// Presentation snapshot published by `SubtitleTableView.Coordinator` so the
/// enclosing `SchemaWorkbenchSearchShell` hosts the row menu and its destination
/// submenu in the unified `.workbenchPopover` layer.
struct SubtitleTableRowMenuPresentation: Identifiable, Equatable {
    let id: UUID
    let style: SubtitleTableRowActionMenuStyle
    let showsCueGroup: Bool
    let includesOpenFolder: Bool
    let disabledActions: Set<SubtitleTableRowAction>
    let destinations: [SubtitleTableRowActionDestination]
    let target: SubtitleTableRow
    var anchorRevision: UInt64 = 0

    var model: SubtitleTableRowActionMenuModel {
        SubtitleTableRowActionMenuModel(
            style: style,
            includesCopyCueGroupText: showsCueGroup && target.cueGroupCopyText != nil,
            includesOpenFolder: includesOpenFolder
        )
    }
}

/// Coordinates virtual row-menu open state and live anchor translation between
/// `SubtitleTableView.Coordinator` and `SchemaWorkbenchSearchShell`.
@MainActor
final class SubtitleTableRowMenuHostController: ObservableObject {
    @Published var presentation: SubtitleTableRowMenuPresentation?
    let submenuState = MenuSubmenuState<SubtitleTableRowAction>()
    weak var coordinator: SubtitleTableView.Coordinator?

    func syncOpenState(
        coordinator: SubtitleTableView.Coordinator?,
        next: SubtitleTableRowMenuPresentation?
    ) {
        self.coordinator = coordinator
        presentation = next
    }

    func bumpAnchorRevision() {
        guard var current = presentation else { return }
        current.anchorRevision &+= 1
        presentation = current
    }

    func clear(id: UUID) {
        guard presentation?.id == id else { return }
        presentation = nil
    }
}

private struct SubtitleTableRowMenuControllerKey: EnvironmentKey {
    static let defaultValue: SubtitleTableRowMenuHostController? = nil
}

extension EnvironmentValues {
    var subtitleTableRowMenuController: SubtitleTableRowMenuHostController? {
        get { self[SubtitleTableRowMenuControllerKey.self] }
        set { self[SubtitleTableRowMenuControllerKey.self] = newValue }
    }
}

extension SubtitleTableView {
    @MainActor
    final class Coordinator: NSObject {
        private static let activeCoordinators = NSHashTable<Coordinator>.weakObjects()

        static func liveCoordinators(in window: NSWindow) -> [Coordinator] {
            activeCoordinators.allObjects.filter { $0.hostWindow === window }
        }

        static func unregisterForPointerHover(_ coordinator: Coordinator) {
            activeCoordinators.remove(coordinator)
        }

        private var config: Configuration

        var tableName: String { config.tableName }
        var rowCount: Int { config.rowCount }
        var rowProvider: (Int) -> SubtitleTableRow? { config.rowProvider }
        var displayIndexProvider: ((Int) -> Int?)? { config.displayIndexProvider }
        var rowsVersion: Int { config.rowsVersion }
        var columns: Columns { config.columns }
        var showsCueGroup: Bool { config.showsCueGroup }
        var onVisibleRowsChange: (Range<Int>) -> Void { config.onVisibleRowsChange }
        var selection: Selection { config.selection }
        var isSelectionMode: Bool { config.selection.isSelectionMode }
        var loadRowsForTextCopy: SubtitleTableTextCopyRowLoader? { config.loadRowsForTextCopy }
        var actions: Actions { config.actions }

        fileprivate(set) var isEnabled: Bool = true {
            didSet {
                guard oldValue != isEnabled else { return }
                if !isEnabled {
                    clearTextSelection()
                    cancelPendingTextInteraction()
                    headerView?.endActivePress(clearsHover: true)
                    headerView?.hideDisplayTitleTooltip()
                    updateHoveredColumnID(nil)
                    updateHoveredBodyTooltipTarget(nil)
                }
                headerView?.refreshHeaderHosts()
                refreshMountedRowViews(forceRedraw: true)
                syncVirtualTableAccessibilityRange()
            }
        }

        fileprivate(set) var showsHeader: Bool = true {
            didSet {
                guard oldValue != showsHeader else { return }
                headerView?.isHidden = !showsHeader
                if !showsHeader {
                    headerView?.clearHoverState(ignoringFreeze: true)
                }
                headerHeightConstraint?.constant = currentHeaderHeight
                container?.layoutSubtreeIfNeeded()
                outlineOverlayView?.syncOutlineFrame()
                if usesExternalPageChrome {
                    refreshPageScrollPresentation()
                }
            }
        }

        fileprivate(set) var usesExternalPageChrome = false
        fileprivate var headerHeightConstraint: NSLayoutConstraint?

        var currentHeaderHeight: CGFloat {
            guard showsHeader else { return 0 }
            return WorkbenchControlMetrics.redesignTableHeaderHeight
        }

        var currentRowHeight: CGFloat {
            SubtitleTableCueGeometry.minimumRowHeight
        }

        private(set) weak var container: SubtitleTableContainerView?
        private(set) weak var headerView: SubtitleVirtualTableHeaderView?
        private(set) weak var scrollView: NSScrollView?
        private(set) var pageScrollbar: WorkbenchPageScrollbar?
        private(set) weak var rowMenuController: SubtitleTableRowMenuHostController?
        private(set) weak var documentView: SubtitleVirtualTableDocumentView?
        private(set) weak var outlineOverlayView: SubtitleTableOutlineOverlayView?
        var hostWindow: NSWindow? {
            container?.window ?? documentView?.window ?? headerView?.window
        }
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
        fileprivate(set) var interfaceLayers: InterfaceLayerRegistry?
        var effectiveInterfaceLayers: InterfaceLayerRegistry? {
            interfaceLayers ?? (container?.window as? CueSeekerMainWindow)?.interfaceLayers
        }

        fileprivate(set) var isCoveredByHigherLayer = false {
            didSet {
                guard isCoveredByHigherLayer != oldValue else { return }
                if isCoveredByHigherLayer {
                    // A higher surface stops in-flight interaction while retaining
                    // read-only selection across modal Dialog presentation (`S-16`).
                    cancelPendingTextInteraction()
                    WorkbenchStaticTextSelectionCoordinator.shared.cancelActiveDragIfNeeded(for: self)
                    hideAllTooltips()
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
        fileprivate(set) var interfaceLayerContext = InterfaceLayerContext() {
            didSet {
                guard interfaceLayerContext.layer != oldValue.layer
                    || interfaceLayerContext.isCovered != oldValue.isCovered
                    || interfaceLayerContext.isFrozen != oldValue.isFrozen
                else {
                    return
                }
                if interfaceLayerContext.isCovered && !oldValue.isCovered {
                    cancelPendingTextInteraction()
                    WorkbenchStaticTextSelectionCoordinator.shared.cancelActiveDragIfNeeded(for: self)
                    hideAllTooltips()
                }
                guard interfaceLayerContext.isFrozen != oldValue.isFrozen else {
                    return
                }
                if interfaceLayerContext.isFrozen {
                    cancelPendingTextInteraction()
                    headerView?.endActivePress(clearsHover: false)
                    hideAllTooltips()
                } else {
                    reevaluateHoverFromCurrentPointer()
                }
                headerView?.refreshHeaderHosts()
                syncVirtualTableAccessibilityRange()
            }
        }

        var headerColumnTextLayouts: [String: SubtitleTextLayout] = [:]
        let indexTextLayout = SubtitleTextLayout(maximumNumberOfLines: 1)
        var textSelection = SubtitleTableTextSelectionState()
        var rowLayoutCache = SubtitleTableRowCache<SubtitleTableRowLayout>()
        var rowHeightCache = SubtitleVirtualRowHeightCache()
        var lastRowMeasurementLayoutKey: SubtitleTableRowMeasurementLayoutKey?
        var lastResizedBodyVisibleHeight: CGFloat = 0
        var lastResizedRowsOriginY: CGFloat = 0
        var lastResizedRowCount = -1
        var lastResizedRowsVersion = -1
        var lastResizedShowsHeader: Bool?
        var isApplyingDynamicReflow = false
        var isResizingDocument = false
        var isAdjustingScrollForHeightDelta = false
        var lastScrollOrigin: CGPoint?
        enum BodyTooltipTarget: Equatable {
            case cueState(row: Int)
            case displayTitleCell(row: Int)
        }

        var hoveredRow: Int?
        var hoveredColumnID: String?
        var hoveredCueStateRow: Int?
        var hoveredBodyTooltipTarget: BodyTooltipTarget?
        var hoveredRowActionRow: Int?
        var pressedRowActionRow: Int?
        fileprivate(set) weak var workbenchAccessibility: WorkbenchAccessibilityCoordinator?
        fileprivate(set) var accessibilityScope: AccessibilityScope?
        fileprivate(set) var accessibilityBaseSection: Int = 2
        var registeredAccessibilityScope: AccessibilityScope?
        var accessibilityFocusedSlot: SubtitleTableAccessibilitySlot?
        var bodyTooltipTargetID = UUID()
        var lastNotifiedVisibleRows: Range<Int>?
        var lastHeaderHorizontalOffset: CGFloat?
        private(set) var isScrollbarDragging = false

        enum PendingRowSelectionTarget {
            case rowCheckbox(row: Int)
            case cueStateIndicator(row: Int)
            case rowActionButton(row: Int)
            case cueTextLink(row: Int)
            case selectionModeRow(row: Int, isShiftPressed: Bool)
            case openMenuRowActionAnchor(row: Int)
        }

        var pendingRowSelectionTarget: PendingRowSelectionTarget?

        fileprivate init(configuration: Configuration) {
            self.config = configuration
        }

        deinit {
            textCopyTask?.cancel()
            NotificationCenter.default.removeObserver(self)
        }

        fileprivate func attach(
            container: SubtitleTableContainerView,
            headerView: SubtitleVirtualTableHeaderView,
            scrollView: NSScrollView,
            pageScrollbar: WorkbenchPageScrollbar?,
            documentView: SubtitleVirtualTableDocumentView,
            outlineOverlay: SubtitleTableOutlineOverlayView? = nil
        ) {
            Self.activeCoordinators.add(self)
            self.container = container
            self.headerView = headerView
            self.scrollView = scrollView
            self.documentView = documentView
            self.outlineOverlayView = outlineOverlay
            outlineOverlay?.coordinator = self
            headerView.coordinator = self
            headerView.isHidden = !showsHeader
            headerView.refreshHeaderHosts()
            documentView.coordinator = self
            bindPageScrollbar(pageScrollbar)
            configureScrollbars()

            container.onLayout = { [weak self] in
                guard let self else { return }
                let scrollbar = self.pageScrollbar
                scrollbar?.beginDeferringChromeStatePublish()
                defer { scrollbar?.endDeferringChromeStatePublish() }
                let preservedAnchor = scrollbar?.flushStagedExternalChromeMetrics(
                    rebuildingTableLayout: false
                )
                self.resizeDocument(preserving: preservedAnchor)
                self.layoutPageChrome()
                self.repositionOpenMenu()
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

        fileprivate func update(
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
                rowLayoutCache.removeAll()
                rowHeightCache.removeAll()
            } else if case .cells(let cells) = effectiveRowsUpdate {
                let heightAffectingColumnIDs: Set<String> = [
                    "dateAdded", "display", "time", "cues", "language",
                ]
                for cell in cells where heightAffectingColumnIDs.contains(cell.columnID) {
                    rowLayoutCache.remove(rowIndex: cell.row)
                    rowHeightCache.removeHeight(for: cell.row)
                }
            }
            rowHeightCache.configure(rowCount: nextRowCount, defaultHeight: currentRowHeight)
            if nextRowCount == 0 {
                documentView?.unmountAllRowViews()
            }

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
                clearHover(ignoringFreeze: true)
                updatePressedRowActionRow(nil)
                headerView?.clearHoverState(ignoringFreeze: true)
                TooltipCenter.shared.hideImmediately(for: .main)
                if isMenuOpen {
                    dismissMenuDeferred()
                }
            }
            if !next.columns.showsDisplayTitleColumn {
                if case .displayTitleCell = hoveredBodyTooltipTarget {
                    updateHoveredBodyTooltipTarget(nil)
                }
                headerView?.hideDisplayTitleTooltip()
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
            if columnVisibilityChanged || selectionModeChanged || selectionHeaderChanged || selectionAvailabilityChanged {
                refreshMountedRowViews(forceRedraw: columnVisibilityChanged)
            }
            if (tableChanged || rowsChanged || columnVisibilityChanged || showCueGroupChanged || selectionModeChanged),
               !isCoveredByHigherLayer
            {
                let shouldSuppressStationaryTooltip = tableChanged
                    || columnVisibilityChanged
                    || showCueGroupChanged
                    || selectionModeChanged
                    || effectiveRowsUpdate == .reload
                    || (rowsChanged
                        && (heightAffectingCellsWillChange
                            || (hoveredBodyTooltipTarget == nil
                                && headerView?.hasActiveDisplayTitleTooltip != true)))
                if shouldSuppressStationaryTooltip,
                   !isPointerFrozen,
                   !PointerHoverScrollState.shared.isScrolling
                {
                    TooltipCenter.shared.hideImmediately(for: .main)
                }
                reevaluateHoverFromCurrentPointer()
                headerView?.refreshHoverFromWindow()
                headerView?.refreshHeaderHosts()
                if let window = documentView?.window ?? headerView?.window {
                    AppPointerShape.reevaluateAfterInterfaceChange(in: window)
                }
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

        fileprivate func bindPageScrollbar(_ pageScrollbar: WorkbenchPageScrollbar?) {
            guard self.pageScrollbar !== pageScrollbar else { return }
            if let oldScrollbar = self.pageScrollbar, let scrollView {
                oldScrollbar.beginDeferringChromeStatePublish()
                oldScrollbar.detach(scrollView: scrollView)
                oldScrollbar.endDeferringChromeStatePublish()
            }
            if self.pageScrollbar?.tableCoordinator === self {
                self.pageScrollbar?.tableCoordinator = nil
            }
            self.pageScrollbar?.onDragStateChanged = nil
            self.pageScrollbar = pageScrollbar
            pageScrollbar?.tableCoordinator = self
            pageScrollbar?.onDragStateChanged = { [weak self] isDragging in
                guard let self, self.isScrollbarDragging != isDragging else { return }
                self.isScrollbarDragging = isDragging
            }
            configureScrollbars()
        }

        fileprivate func bindRowMenuController(_ controller: SubtitleTableRowMenuHostController?) {
            guard rowMenuController !== controller else { return }
            if isMenuOpen {
                dismissMenuDeferred()
            }
            rowMenuController = controller
        }

        private func configureScrollbars() {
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
