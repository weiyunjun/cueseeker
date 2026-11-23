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

    // MARK: Coordinator

    @MainActor
    final class Coordinator: NSObject {
        fileprivate var config: Configuration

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
                    updateHoveredCueTextRow(nil)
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

        struct DynamicScrollAnchor {
            let primaryCueIdentity: SubtitleTablePrimaryCueIdentity
            let row: Int
            let primaryFirstLineScreenY: CGFloat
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
                guard interfaceLayerContext.isFrozen != oldValue.isFrozen
                else {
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
        var hoveredCueTextRow: Int?
        var hoveredCueStateRow: Int?
        var hoveredRowActionRow: Int?
        var pressedRowActionRow: Int?
        weak var workbenchAccessibility: WorkbenchAccessibilityCoordinator?
        var accessibilityScope: AccessibilityScope?
        var accessibilityBaseSection: Int = 2
        private var registeredAccessibilityScope: AccessibilityScope?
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
        static let textDragThreshold: CGFloat = 3

        enum TextSelectionRowProjection: Equatable {
            case none
            case full
            case bounded(SubtitleTableTextPosition, SubtitleTableTextPosition)
            case from(SubtitleTableTextPosition)
            case through(SubtitleTableTextPosition)
        }

        struct HeaderTextFragmentLayout {
            let columnID: String
            let columnIndex: Int
            let cellRect: CGRect
            let fragment: SubtitleTableTextFragmentLayout
        }

        fileprivate init(configuration: Configuration) {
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

        func updatePageChrome(_ pageChrome: SubtitleTablePageChrome?) {
            let previousPinnedHeaderHeight = pinnedHeaderHeight(for: self.pageChrome)
            let nextPinnedHeaderHeight = pinnedHeaderHeight(for: pageChrome)
            let geometryChanged = scrollableHeaderHeight(for: self.pageChrome)
                != scrollableHeaderHeight(for: pageChrome)
                || previousPinnedHeaderHeight != nextPinnedHeaderHeight
                || self.pageChrome?.bottomInset != pageChrome?.bottomInset
            self.pageChrome = pageChrome
            updatePageChromeHosts()
            if geometryChanged {
                resizeDocument()
                if let previousPinnedHeaderHeight,
                   let nextPinnedHeaderHeight,
                   let scrollView {
                    let offset = scrollView.contentView.bounds.minY
                    let pinThreshold = scrollableHeaderHeight(for: pageChrome) ?? 0
                    if offset >= pinThreshold {
                        let delta = nextPinnedHeaderHeight - previousPinnedHeaderHeight
                        let maximumY = max(
                            0,
                            (documentView?.bounds.height ?? 0)
                                - scrollView.contentView.bounds.height
                        )
                        var origin = scrollView.contentView.bounds.origin
                        origin.y = min(max(0, origin.y + delta), maximumY)
                        scrollView.contentView.scroll(to: origin)
                        scrollView.reflectScrolledClipView(scrollView.contentView)
                    }
                }
            }
            layoutPageChrome()
        }

        /// Content width the page chrome is laid out in, after its own insets.
        func pageChromeContentWidth(
            for pageChrome: SubtitleTablePageChrome
        ) -> CGFloat {
            max(
                0,
                (container?.bounds.width ?? 0)
                    - max(0, pageChrome.leadingInset)
                    - max(0, pageChrome.trailingInset)
            )
        }

        func scrollableHeaderHeight(
            for pageChrome: SubtitleTablePageChrome?
        ) -> CGFloat? {
            guard let pageChrome else { return nil }
            return pageChrome.scrollableHeaderHeight(
                pageChromeContentWidth(for: pageChrome)
            )
        }

        func pinnedHeaderHeight(
            for pageChrome: SubtitleTablePageChrome?
        ) -> CGFloat? {
            guard let pageChrome else { return nil }
            return pageChrome.resolvedPinnedHeaderHeight(
                forContentWidth: pageChromeContentWidth(for: pageChrome)
            )
        }

        var pageScrollGeometry: SubtitleTablePageScrollGeometry? {
            guard let pageChrome else { return nil }
            let contentWidth = pageChromeContentWidth(for: pageChrome)
            return SubtitleTablePageScrollGeometry(
                scrollableHeaderHeight: pageChrome.scrollableHeaderHeight(contentWidth),
                pinnedHeaderHeight: pageChrome.resolvedPinnedHeaderHeight(forContentWidth: contentWidth),
                tableHeaderHeight: currentHeaderHeight,
                bottomInset: pageChrome.bottomInset
            )
        }

        var rowsOriginY: CGFloat {
            pageScrollGeometry?.rowsOriginY ?? 0
        }

        func updatePageChromeHosts() {
            guard let pageChrome,
                  let pageChromeViewport,
                  let scrollView
            else {
                scrollablePageChromeHost?.removeFromSuperview()
                pinnedPageChromeHost?.removeFromSuperview()
                scrollablePageChromeHost = nil
                pinnedPageChromeHost = nil
                return
            }

            let scrollableRootView = InterfaceLayerHosting.bridgedRootView(
                pageChrome.scrollableHeader,
                layers: interfaceLayers,
                context: interfaceLayerContext,
                workbenchAccessibility: workbenchAccessibility,
                workbenchAccessibilityScope: accessibilityScope,
                workbenchAccessibilitySection: accessibilityBaseSection,
                workbenchAccessibilityGroup: 0
            )
            if let scrollablePageChromeHost {
                scrollablePageChromeHost.coordinator = self
                scrollablePageChromeHost.rootView = scrollableRootView
            } else {
                let host = SubtitleTablePageChromeHostingView(
                    rootView: scrollableRootView
                )
                host.coordinator = self
                host.scrollView = scrollView
                host.wantsLayer = true
                host.layer?.masksToBounds = false
                pageChromeViewport.addSubview(host)
                scrollablePageChromeHost = host
            }

            let pinnedRootView = InterfaceLayerHosting.bridgedRootView(
                pageChrome.pinnedHeader,
                layers: interfaceLayers,
                context: interfaceLayerContext,
                workbenchAccessibility: workbenchAccessibility,
                workbenchAccessibilityScope: accessibilityScope,
                workbenchAccessibilitySection: accessibilityBaseSection + 1,
                workbenchAccessibilityGroup: 0
            )
            if let pinnedPageChromeHost {
                pinnedPageChromeHost.coordinator = self
                pinnedPageChromeHost.rootView = pinnedRootView
            } else {
                let host = SubtitleTablePageChromeHostingView(
                    rootView: pinnedRootView
                )
                host.coordinator = self
                host.scrollView = scrollView
                pageChromeViewport.addSubview(host)
                pinnedPageChromeHost = host
            }

            if let headerView, headerView.superview !== pageChromeViewport {
                pageChromeViewport.addSubview(headerView)
            }
            if let pinnedPageChromeHost, let scrollablePageChromeHost {
                let subviews = pageChromeViewport.subviews
                let expectedOrderMatches: Bool
                if let headerView {
                    expectedOrderMatches = subviews.count == 3
                        && subviews[0] === headerView
                        && subviews[1] === scrollablePageChromeHost
                        && subviews[2] === pinnedPageChromeHost
                } else {
                    expectedOrderMatches = subviews.count == 2
                        && subviews[0] === scrollablePageChromeHost
                        && subviews[1] === pinnedPageChromeHost
                }
                if !expectedOrderMatches {
                    pageChromeViewport.addSubview(
                        pinnedPageChromeHost,
                        positioned: .above,
                        relativeTo: nil
                    )
                    pageChromeViewport.addSubview(
                        scrollablePageChromeHost,
                        positioned: .below,
                        relativeTo: pinnedPageChromeHost
                    )
                }
            }
        }

        func layoutPageChrome() {
            guard let pageChrome,
                  let geometry = pageScrollGeometry,
                  let container,
                  let scrollView,
                  let headerView,
                  let scrollablePageChromeHost,
                  let pinnedPageChromeHost
            else {
                return
            }

            let scrollOffset = scrollView.contentView.bounds.minY
            let inset = max(0, pageChrome.leadingInset)
            let contentWidth = max(
                0,
                container.bounds.width - inset - max(0, pageChrome.trailingInset)
            )
            scrollablePageChromeHost.frame = CGRect(
                x: inset,
                y: geometry.scrollableHeaderOriginY(scrollOffset: scrollOffset),
                width: contentWidth,
                height: geometry.scrollableHeaderHeight
            )
            let pinnedOriginY = geometry.pinnedHeaderOriginY(
                scrollOffset: scrollOffset
            )
            pinnedPageChromeHost.frame = CGRect(
                x: inset,
                y: pinnedOriginY,
                width: contentWidth,
                height: geometry.pinnedHeaderHeight
            )
            headerView.isHidden = !showsHeader
            headerView.frame = CGRect(
                x: inset,
                y: pinnedOriginY + geometry.pinnedHeaderHeight,
                width: contentWidth,
                height: currentHeaderHeight
            )
            outlineOverlayView?.needsDisplay = true
        }

        func refreshPageScrollPresentation() {
            layoutPageChrome()
            pageScrollbar?.metricsDidChange()
            invalidateVisibleDocument()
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
                updateHoveredCueTextRow(nil)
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

        func tableOutlineFrameInContainer() -> CGRect? {
            guard showsHeader,
                  rowCount > 0,
                  let container,
                  let headerView,
                  !headerView.isHidden,
                  let scrollView,
                  let documentView
            else {
                return nil
            }
            let headerFrame = container.convert(headerView.bounds, from: headerView)
            let scrollFrame = container.convert(scrollView.bounds, from: scrollView)
            let rowsBottomInDocument = rowsOriginY + rowHeightCache.totalHeight
            let rowsBottomInContainer = container.convert(
                CGPoint(x: 0, y: rowsBottomInDocument),
                from: documentView
            ).y
            let minY = headerFrame.minY
            let maxY = min(
                scrollFrame.maxY,
                max(headerFrame.maxY, rowsBottomInContainer)
            )
            guard maxY > minY, headerFrame.width > 0 else {
                return nil
            }
            let rawRect = CGRect(
                x: headerFrame.minX,
                y: minY,
                width: headerFrame.width,
                height: maxY - minY
            )
            let clipped = rawRect.intersection(container.bounds)
            return clipped.isNull || clipped.width <= 0 || clipped.height <= 0 ? nil : clipped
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

        func cellFullText(row: Int, column: Int) -> String {
            if row == -1 {
                var headers = ["#"]
                for columnID in visibleTextColumnOrder() {
                    headers.append(headerTitle(for: columnID))
                }
                return headers.indices.contains(column) ? headers[column] : ""
            }
            guard row >= 0, row < rowCount else { return "" }
            guard column != 0 else { return "\(row + 1)" }
            guard let model = rowProvider(row) else { return "" }
            let textColumns = visibleTextColumnOrder()
            let textColumnIndex = column - 1
            guard textColumns.indices.contains(textColumnIndex) else { return "" }
            return text(for: textColumns[textColumnIndex], model: model)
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

        func refreshHeaderForHorizontalScrollIfNeeded(force: Bool = false) {
            let offset = scrollView?.contentView.bounds.origin.x ?? 0
            guard force || lastHeaderHorizontalOffset != offset else { return }
            lastHeaderHorizontalOffset = offset
            headerView?.refreshHeaderFramesForHorizontalScroll()
            headerView?.needsDisplay = true
        }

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

        func scheduleResizeAfterDrawing() {
            resizeDocument()
        }

        // MARK: - Workbench Accessibility

        private static let virtualRangeID = "workbench.table.virtual"

        var isHeaderCheckboxAccessibilityFocused: Bool {
            accessibilityFocusedSlot == .headerCheckbox
        }

        func unregisterVirtualTableAccessibilityRange() {
            guard let oldScope = registeredAccessibilityScope else { return }
            workbenchAccessibility?.unregisterVirtualRange(
                Self.virtualRangeID,
                in: oldScope,
                ownerToken: ObjectIdentifier(self)
            )
            registeredAccessibilityScope = nil
            syncAccessibilityFocusedSlot(nil)
        }

        func syncVirtualTableAccessibilityRange() {
            guard let workbenchAccessibility,
                  let scope = accessibilityScope,
                  let container,
                  container.window != nil,
                  isEnabled,
                  showsHeader,
                  rowCount > 0,
                  !isCoveredByHigherLayer
            else {
                unregisterVirtualTableAccessibilityRange()
                return
            }
            if let oldScope = registeredAccessibilityScope, oldScope != scope {
                workbenchAccessibility.unregisterVirtualRange(
                    Self.virtualRangeID,
                    in: oldScope,
                    ownerToken: ObjectIdentifier(self)
                )
            }
            registeredAccessibilityScope = scope
            let source = SubtitleTableAccessibilityRange(
                hasHeaderSelectAll: canToggleSelectionForRendering(),
                rowCount: rowCount,
                isSelectionMode: isSelectionMode,
                unavailableRows: selection.unselectableRows
            )
            let rangeSection = pageChrome != nil ? accessibilityBaseSection + 2 : accessibilityBaseSection
            workbenchAccessibility.registerVirtualRange(
                Self.virtualRangeID,
                in: scope,
                ownerToken: ObjectIdentifier(self),
                view: container,
                section: rangeSection,
                group: 0,
                subOrder: 0,
                source: .subtitleTable(source),
                reveal: { [weak self] nodeID, _ in
                    guard let self, let slot = SubtitleTableAccessibilitySlot(nodeID: nodeID) else {
                        return
                    }
                    if let row = slot.tableRowIndex {
                        self.revealRowForAccessibility(row)
                    }
                },
                onFocusChange: { [weak self] nodeID in
                    self?.syncAccessibilityFocusedSlot(nodeID.flatMap(SubtitleTableAccessibilitySlot.init(nodeID:)))
                },
                onActivateSlot: { [weak self] nodeID in
                    guard let self, let slot = SubtitleTableAccessibilitySlot(nodeID: nodeID) else {
                        return false
                    }
                    return self.activateAccessibilitySlot(slot)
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

        func revealRowForAccessibility(_ row: Int) {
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
            scrollView.contentView.scroll(to: origin)
            scrollView.reflectScrolledClipView(scrollView.contentView)
            layoutPageChrome()
            documentView.setNeedsDisplay(documentView.visibleRect)
            pageScrollbar?.setNeedsDisplay()
            notifyVisibleRowsChanged(force: true)
        }

        private func isSlotVisibleInViewport(_ slot: SubtitleTableAccessibilitySlot) -> Bool {
            switch slot {
            case .headerCheckbox:
                guard showsHeader,
                      canToggleSelectionForRendering(),
                      let headerView,
                      !headerView.isHidden,
                      WorkbenchAccessibilityCoordinator.isProbeVisibleInViewport(headerView)
                else {
                    return false
                }
                let layout = headerColumnLayoutForRendering(
                    viewportWidth: headerView.bounds.width,
                    height: headerView.bounds.height
                )
                let boxRect = SubtitleVirtualTableHeaderView.indexCheckboxRect(in: layout)
                return WorkbenchAccessibilityCoordinator.isRectVisibleInViewport(
                    bounds: boxRect,
                    visibleRect: headerView.visibleRect
                )

            case .rowCheckbox(let row):
                guard row >= 0,
                      row < rowCount,
                      !selection.unselectableRows.contains(row),
                      let documentView
                else {
                    return false
                }
                reflowVisibleRows(explicitTargetRow: row)
                let rowRect = rectForRow(row, width: documentView.bounds.width)
                let boxRect = checkboxRect(forRowRect: rowRect)
                return WorkbenchAccessibilityCoordinator.isRectVisibleInViewport(
                    bounds: boxRect,
                    visibleRect: currentTableBodyVisibleRect
                )

            case .rowCueText(let row):
                guard !isSelectionMode,
                      row >= 0,
                      row < rowCount,
                      let model = rowProvider(row),
                      !model.cueState.isUnavailable,
                      let documentView
                else {
                    return false
                }
                reflowVisibleRows(explicitTargetRow: row)
                let rowRect = rectForRow(row, width: documentView.bounds.width)
                let layout = tableColumnLayout(contentWidth: rowRect.width, height: rowRect.height)
                guard let cellRect = dataCellRect(columnID: "cues", rowRect: rowRect, layout: layout) else {
                    return false
                }
                let measurement = resolvedMeasurement(for: row, rowRect: rowRect)
                let fragments = cueTextFragments(model: model, in: cellRect, measurement: measurement)
                let targetRect = fragmentsContentHoverRect(fragments, in: cellRect) ?? cellRect
                return WorkbenchAccessibilityCoordinator.isRectVisibleInViewport(
                    bounds: targetRect,
                    visibleRect: currentTableBodyVisibleRect
                )

            case .rowActionButton(let row):
                guard !isSelectionMode,
                      row >= 0,
                      row < rowCount,
                      rowProvider(row) != nil,
                      let documentView
                else {
                    return false
                }
                reflowVisibleRows(explicitTargetRow: row)
                let rowRect = rectForRow(row, width: documentView.bounds.width)
                guard let buttonRect = rowActionButtonFrameInDocument(forRowRect: rowRect) else {
                    return false
                }
                return WorkbenchAccessibilityCoordinator.isRectVisibleInViewport(
                    bounds: buttonRect,
                    visibleRect: currentTableBodyVisibleRect
                )
            }
        }

        @discardableResult
        private func activateAccessibilitySlot(_ slot: SubtitleTableAccessibilitySlot) -> Bool {
            guard isEnabled, !isCoveredByHigherLayer, isSlotVisibleInViewport(slot) else {
                return false
            }
            switch slot {
            case .headerCheckbox:
                guard canToggleSelectionForRendering() else { return false }
                toggleAllRowSelection()
                return true
            case .rowCheckbox(let row):
                return toggleRowCheckboxFromMouse(row: row)
            case .rowCueText(let row):
                guard !isSelectionMode,
                      row >= 0,
                      row < rowCount,
                      let model = rowProvider(row),
                      !model.cueState.isUnavailable
                else {
                    return false
                }
                playRow(row)
                return true
            case .rowActionButton(let row):
                guard !isSelectionMode,
                      row >= 0,
                      row < rowCount,
                      rowProvider(row) != nil,
                      let buttonFrame = rowActionButtonFrameInContainer(for: row)
                else {
                    return false
                }
                showMenu(
                    for: row,
                    columnID: "cues",
                    buttonFrame: buttonFrame,
                    clickPointInDocument: nil,
                    usesActionButtonAnchor: true
                )
                return true
            }
        }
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
