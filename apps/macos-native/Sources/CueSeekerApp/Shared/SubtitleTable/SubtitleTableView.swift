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
        var onOpenSubtitleFile: (String) -> Void = { path in
            guard !path.isRemoteMediaPath else { return }
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        }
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

    struct Configuration {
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
    @Environment(\.isWorkbenchPageCovered) var isWorkbenchPageCovered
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
    var pageChrome: SubtitleTablePageChrome?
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
        return coordinator
    }

    func makeNSView(context: Context) -> SubtitleTableContainerView {
        context.coordinator.isEnabled = isEnabled
        context.coordinator.isCoveredByHigherLayer = isWorkbenchPageCovered
        context.coordinator.interfaceLayers = interfaceLayers
        context.coordinator.interfaceLayerContext = interfaceLayerContext
        context.coordinator.workbenchAccessibility = workbenchAccessibility
        context.coordinator.accessibilityScope = accessibilityScope
        context.coordinator.accessibilityBaseSection = accessibilitySection
        let container = SubtitleTableContainerView()
        let coordinator = context.coordinator
        container.onWindowChange = { [weak coordinator] in
            coordinator?.syncVirtualTableAccessibilityRange()
        }

        let header = SubtitleVirtualTableHeaderView()
        header.translatesAutoresizingMaskIntoConstraints = false
        header.coordinator = context.coordinator

        let scrollView = NSScrollView()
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

        let pageChromeViewport: SubtitleTablePageChromeViewportView?
        if pageChrome != nil {
            let viewport = SubtitleTablePageChromeViewportView()
            viewport.translatesAutoresizingMaskIntoConstraints = false
            viewport.scrollView = scrollView
            viewport.coordinator = context.coordinator
            pageChromeViewport = viewport
        } else {
            pageChromeViewport = nil
        }

        let outlineOverlay = SubtitleTableOutlineOverlayView()
        outlineOverlay.translatesAutoresizingMaskIntoConstraints = false
        outlineOverlay.coordinator = context.coordinator

        context.coordinator.attach(
            container: container,
            headerView: header,
            scrollView: scrollView,
            pageScrollbar: pageScrollbar,
            documentView: documentView,
            pageChromeViewport: pageChromeViewport,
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
        if let pageChromeViewport {
            container.addSubview(pageChromeViewport)
            pageChromeViewport.addSubview(header)
        } else {
            container.addSubview(header)
        }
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

        if let pageChrome, let pageChromeViewport {
            header.translatesAutoresizingMaskIntoConstraints = true
            NSLayoutConstraint.activate([
                pageChromeViewport.topAnchor.constraint(equalTo: container.topAnchor),
                pageChromeViewport.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                pageChromeViewport.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                pageChromeViewport.bottomAnchor.constraint(equalTo: container.bottomAnchor),

                scrollView.topAnchor.constraint(equalTo: container.topAnchor),
                scrollView.leadingAnchor.constraint(
                    equalTo: container.leadingAnchor,
                    constant: pageChrome.leadingInset
                ),
                scrollView.trailingAnchor.constraint(
                    equalTo: container.trailingAnchor,
                    constant: -pageChrome.trailingInset
                ),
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

        context.coordinator.resizeDocument()
        if pageChrome != nil {
            context.coordinator.scrollToTop()
        }
        context.coordinator.refreshPageScrollPresentation()
        context.coordinator.notifyVisibleRowsChanged()
        return container
    }

    func updateNSView(_ nsView: SubtitleTableContainerView, context: Context) {
        context.coordinator.bindPageScrollbar(pageScrollbar)
        context.coordinator.bindRowMenuController(rowMenuController)
        context.coordinator.showsHeader = showsHeader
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
        context.coordinator.updatePageChrome(pageChrome)
        WorkbenchStaticTextSelectionCoordinator.shared.registerTableSelectionTarget(
            context.coordinator,
            hostView: nsView
        )
        context.coordinator.update(
            configuration: coordinatorConfiguration,
            rowsUpdate: rowsUpdate
        )
        if accessibilityChanged {
            context.coordinator.updatePageChromeHosts()
            context.coordinator.syncVirtualTableAccessibilityRange()
        }
    }

    static func dismantleNSView(
        _ nsView: SubtitleTableContainerView,
        coordinator: Coordinator
    ) {
        if coordinator.isMenuOpen {
            coordinator.dismissMenu()
        }
        coordinator.unregisterVirtualTableAccessibilityRange()
        WorkbenchStaticTextSelectionCoordinator.shared.unregisterTableSelectionTarget(coordinator)
        coordinator.bindRowMenuController(nil)
        coordinator.bindPageScrollbar(nil)
        coordinator.cancelPendingTextInteraction()
        coordinator.hideCueStateTip()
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
    let canOpenFolder: Bool
    let disabledActions: Set<SubtitleTableRowAction>
    let destinations: [SubtitleTableRowActionDestination]
    let target: SubtitleTableRow
    var anchorRevision: UInt64 = 0

    var model: SubtitleTableRowActionMenuModel {
        SubtitleTableRowActionMenuModel(style: style, showsCueGroup: showsCueGroup)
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
