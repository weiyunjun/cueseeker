import AppKit
import CueSeekerCore
import SwiftUI

struct SchemaWorkbenchTableSummary: Equatable {
    let totalRowCount: Int
    /// The rows Select Mode can select: the total less the unavailable rows.
    let selectableRowCount: Int
    let selectedRowCount: Int
}

struct SchemaWorkbenchSortOption: Identifiable, Equatable {
    let id: String
    let title: String
}

extension SearchSortOrder {
    var title: String {
        switch self {
        case .default:
            return L("search.sort.default")
        case .mostCharacters:
            return L("search.sort.most_characters")
        case .fewestCharacters:
            return L("search.sort.fewest_characters")
        }
    }

    static var workbenchSortOptions: [SchemaWorkbenchSortOption] {
        allCases.map { SchemaWorkbenchSortOption(id: $0.rawValue, title: $0.title) }
    }
}

extension ExcerptSortOrder {
    var title: String {
        switch self {
        case .earliestDateAdded:
            return L("excerpt.sort.earliest_date_added")
        case .latestDateAdded:
            return L("excerpt.sort.latest_date_added")
        case .mostCharacters:
            return L("excerpt.sort.most_characters")
        case .fewestCharacters:
            return L("excerpt.sort.fewest_characters")
        }
    }

    static var workbenchSortOptions: [SchemaWorkbenchSortOption] {
        allCases.map { SchemaWorkbenchSortOption(id: $0.rawValue, title: $0.title) }
    }
}

func schemaWorkbenchResultCountText(_ count: Int) -> String {
    let safeCount = max(0, count)
    return safeCount == 1
        ? L("table.result_count.one")
        : L("table.result_count.other", safeCount)
}

func schemaWorkbenchExcerptCountText(_ count: Int) -> String {
    let safeCount = max(0, count)
    return safeCount == 1
        ? L("table.excerpt_count.one")
        : L("table.excerpt_count.other", safeCount)
}

func schemaWorkbenchSelectedCountText(
    selectedRowCount: Int,
    selectableRowCount: Int
) -> String {
    L("table.selected_count", max(0, selectedRowCount), max(0, selectableRowCount))
}

/// Select Mode needs the exact result set and at least one row it can select.
func schemaWorkbenchCanEnterSelectionMode(
    hasExactResultSet: Bool,
    selectableRowCount: Int
) -> Bool {
    hasExactResultSet && selectableRowCount > 0
}

/// Applies a row or header selection mutation only when selection mode can be
/// entered, keeping `isSelectionMode` aligned with the resulting selection.
@discardableResult
func schemaWorkbenchApplyRowSelectionClick(
    canEnterSelectionMode: Bool,
    rowSelection: inout TableSandboxRowSelectionState,
    isSelectionMode: inout Bool,
    rowCount: Int,
    mutate: (inout TableSandboxRowSelectionState) -> Void
) -> Bool {
    guard canEnterSelectionMode else { return false }
    mutate(&rowSelection)
    let count = rowSelection.selectedCount(rowCount: rowCount)
    if !isSelectionMode, count > 0 {
        isSelectionMode = true
    } else if isSelectionMode, count == 0 {
        isSelectionMode = false
    }
    return true
}

enum SchemaWorkbenchSearchDefaults {
    static var columns: [WorkbenchTableColumn] {
        [
        WorkbenchTableColumn(
            id: "rowNumber",
            title: "#",
            kind: .rowNumber,
            width: .fixed(50)
        ),
        WorkbenchTableColumn(
            id: "cues",
            title: L("table.column.cues"),
            kind: .text,
            width: .weighted(weight: 6, min: 240)
        ),
        WorkbenchTableColumn(
            id: "display",
            title: L("table.column.display_title"),
            kind: .text,
            width: .weighted(weight: 3, min: 180)
        ),
        WorkbenchTableColumn(
            id: "time",
            title: L("table.column.time_range"),
            kind: .text,
            width: .weighted(weight: 2, min: 140)
        ),
        ]
    }

    static var excerptColumns: [WorkbenchTableColumn] {
        [
        WorkbenchTableColumn(
            id: "rowNumber",
            title: "#",
            kind: .rowNumber,
            width: .fixed(50)
        ),
        WorkbenchTableColumn(
            id: "cues",
            title: L("table.column.cues"),
            kind: .text,
            width: .weighted(weight: 6, min: 240)
        ),
        WorkbenchTableColumn(
            id: "display",
            title: L("table.column.display_title"),
            kind: .text,
            width: .weighted(weight: 3, min: 180)
        ),
        WorkbenchTableColumn(
            id: "time",
            title: L("table.column.time_range"),
            kind: .text,
            width: .weighted(weight: 2, min: 140)
        ),
        WorkbenchTableColumn(
            id: "dateAdded",
            title: L("table.column.date_added"),
            kind: .text,
            width: .weighted(weight: 2, min: 120)
        ),
        ]
    }
}

@MainActor
final class SchemaWorkbenchSelectionMenuController: ObservableObject {
    @Published var activeActionID: String?
    private var buttonAnchors: [String: MenuAnchorHandle] = [:]

    func anchor(for actionID: String) -> MenuAnchorHandle {
        if let existing = buttonAnchors[actionID] {
            return existing
        }
        let handle = MenuAnchorHandle()
        buttonAnchors[actionID] = handle
        return handle
    }

    func isMenuOpen(for actionID: String) -> Bool {
        activeActionID == actionID
    }

    func toggleMenu(for actionID: String) {
        if activeActionID == actionID {
            activeActionID = nil
        } else {
            activeActionID = actionID
        }
    }

    func dismiss() {
        if activeActionID != nil {
            activeActionID = nil
        }
    }
}

struct SchemaWorkbenchSearchShell<TableContent: View>: View {
    // Observed so the copy below is re-read when the language changes.
    @EnvironmentObject private var localization: AppLocalizationStore
    @Environment(\.workbenchAccessibilitySection) private var accessibilitySection

    @Binding var searchDraft: String

    let columns: [WorkbenchTableColumn]
    let searchPlaceholder: String
    let autofocusSearchOnAppear: Bool
    let summaryContent: AnyView?
    let tableSummary: SchemaWorkbenchTableSummary?
    let searchResultCountText: String?
    let selectionActions: [SchemaWorkbenchSelectionAction]?
    let isSelectionMode: Bool
    let canEnterSelectionMode: Bool
    let onToggleSelectionMode: () -> Void
    let isFilterDialogOpen: Bool
    let filterSelectionCount: Int
    let onOpenFilterDialog: () -> Void
    let sortOptions: [SchemaWorkbenchSortOption]
    let selectedSortOptionID: String
    let onSelectSortOption: (String) -> Void
    let externalSortButtonAnchor: MenuAnchorHandle?
    let externalIsSortMenuOpen: Binding<Bool>?
    let externalSelectionMenuController: SchemaWorkbenchSelectionMenuController?
    /// Registered with the Selection Action Overlay's own area, so the table
    /// can tell when the pointer is over it.
    let selectionOverlayAnchor: MenuAnchorHandle?
    let tableContent: ([WorkbenchTableColumn]) -> TableContent

    @StateObject private var pageScrollbar = WorkbenchPageScrollbar()
    @StateObject private var internalSelectionMenuController = SchemaWorkbenchSelectionMenuController()
    @StateObject private var tableMenuController = SubtitleTableRowMenuHostController()
    @State private var summaryRevealBox = AccessibilityRevealContainerBox()

    init(
        searchDraft: Binding<String>,
        columns: [WorkbenchTableColumn],
        searchPlaceholder: String = L("table.search_placeholder"),
        autofocusSearchOnAppear: Bool = false,
        summaryContent: AnyView? = nil,
        tableSummary: SchemaWorkbenchTableSummary? = nil,
        searchResultCountText: String? = nil,
        selectionActions: [SchemaWorkbenchSelectionAction]? = nil,
        isSelectionMode: Bool = false,
        canEnterSelectionMode: Bool = false,
        onToggleSelectionMode: @escaping () -> Void = {},
        isFilterDialogOpen: Bool = false,
        filterSelectionCount: Int = 0,
        onOpenFilterDialog: @escaping () -> Void,
        sortOptions: [SchemaWorkbenchSortOption] = SearchSortOrder.workbenchSortOptions,
        selectedSortOptionID: String = SearchSortOrder.default.rawValue,
        onSelectSortOption: @escaping (String) -> Void = { _ in },
        sortButtonAnchor: MenuAnchorHandle? = nil,
        isSortMenuOpen: Binding<Bool>? = nil,
        selectionMenuController: SchemaWorkbenchSelectionMenuController? = nil,
        selectionOverlayAnchor: MenuAnchorHandle? = nil,
        @ViewBuilder tableContent: @escaping ([WorkbenchTableColumn]) -> TableContent
    ) {
        _searchDraft = searchDraft
        self.columns = columns
        self.searchPlaceholder = searchPlaceholder
        self.autofocusSearchOnAppear = autofocusSearchOnAppear
        self.summaryContent = summaryContent
        self.tableSummary = tableSummary
        self.searchResultCountText = searchResultCountText
        self.selectionActions = selectionActions
        self.isSelectionMode = isSelectionMode
        self.canEnterSelectionMode = canEnterSelectionMode
        self.onToggleSelectionMode = onToggleSelectionMode
        self.isFilterDialogOpen = isFilterDialogOpen
        self.filterSelectionCount = filterSelectionCount
        self.onOpenFilterDialog = onOpenFilterDialog
        self.sortOptions = sortOptions
        self.selectedSortOptionID = selectedSortOptionID
        self.onSelectSortOption = onSelectSortOption
        self.externalSortButtonAnchor = sortButtonAnchor
        self.externalIsSortMenuOpen = isSortMenuOpen
        self.externalSelectionMenuController = selectionMenuController
        self.selectionOverlayAnchor = selectionOverlayAnchor
        self.tableContent = tableContent
    }

    private var resolvedSelectionMenuController: SchemaWorkbenchSelectionMenuController {
        externalSelectionMenuController ?? internalSelectionMenuController
    }

    private func syncSummaryRevealBox() {
        let scrollbar = pageScrollbar
        summaryRevealBox.visibleWindowRect = { [weak scrollbar] in
            scrollbar?.pageViewportWindowRect
        }
        summaryRevealBox.reveal = { [weak scrollbar] descendant in
            guard let scrollbar,
                  descendant.window != nil,
                  let viewport = scrollbar.pageViewportWindowRect
            else {
                return
            }
            let descendantRect = descendant.convert(descendant.bounds, to: nil).standardized
            let clipped = descendantRect.intersection(viewport)
            if clipped.isNull
                || clipped.height + 0.5 < descendantRect.height
                || clipped.width + 0.5 < descendantRect.width
            {
                scrollbar.scrollToTop()
            }
        }
    }

    var body: some View {
        let _ = syncSummaryRevealBox()
        SchemaWorkbenchSortMenuHost(
            sortOptions: sortOptions,
            selectedSortOptionID: selectedSortOptionID,
            onSelectSortOption: onSelectSortOption,
            selectionActions: selectionActions ?? [],
            selectionMenuController: resolvedSelectionMenuController,
            isFilterDialogOpen: isFilterDialogOpen,
            isSelectionMode: isSelectionMode,
            externalSortButtonAnchor: externalSortButtonAnchor,
            externalIsSortMenuOpen: externalIsSortMenuOpen
        ) { sortMenu in
            ZStack {
                pageBody(sortMenu: sortMenu)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .overlay(alignment: .bottomLeading) {
                        WorkbenchPageScrollbarOverlay(
                            scrollbar: pageScrollbar,
                            axis: .horizontal
                        )
                        .padding(
                            .horizontal,
                            SchemaWorkbenchStyle.pageHorizontalPadding
                        )
                    }

                WorkbenchPageScrollbarOverlay(
                    scrollbar: pageScrollbar,
                    axis: .vertical
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .workbenchPopover(
                item: $tableMenuController.presentation,
                submenuState: tableMenuController.submenuState,
                configuration: { presentation in
                    let coordinator = tableMenuController.coordinator
                    let model = presentation.model
                    let trigger: String = {
                        if case .rowActionButton = coordinator?.activeMenuAnchor {
                            return "button_anchor"
                        }
                        return "right_click"
                    }()
                    return WorkbenchPopoverConfiguration(
                        anchor: .dynamicWindowRect(
                            placement: { [weak coordinator] in coordinator?.menuAnchorWindowRect() },
                            anchorControl: { [weak coordinator] in coordinator?.menuAnchorControlWindowRect() }
                        ),
                        kind: .tableRowMenu,
                        gap: WorkbenchControlMetrics.redesignSpacing1,
                        edgeInset: WorkbenchControlMetrics.redesignSpacing2,
                        boundary: .viewport,
                        selectablePositions: model.selectablePositions(
                            disabledActions: presentation.disabledActions,
                            canOpenFolder: presentation.canOpenFolder
                        ),
                        telemetry: ("table_row_menu", trigger),
                        onDismiss: { [weak coordinator] in
                            coordinator?.handleMenuDismissedFromHost()
                        }
                    )
                },
                submenuConfiguration: { presentation in
                    let model = presentation.model
                    let coordinator = tableMenuController.coordinator
                    return WorkbenchPopoverSubmenuConfiguration<SubtitleTableRowAction>(
                        selectablePositions: { _ in
                            ExcerptDestinationMenu.selectablePositions(
                                destinationCount: presentation.destinations.count
                            )
                        },
                        initiallySuppressed: true,
                        submenuTriggerForPosition: { position in
                            guard let action = model.action(at: position),
                                  action.opensDestinationSubmenu
                            else {
                                return nil
                            }
                            return action
                        },
                        onActivateParent: { position in
                            guard let action = model.action(at: position) else { return }
                            coordinator?.performRowMenuAction(action, target: presentation.target)
                        },
                        onActivateSubmenu: { openParent, position in
                            let destinations = presentation.destinations
                            if position == destinations.count {
                                coordinator?.performRowMenuCreateListAction(openParent, target: presentation.target)
                            } else if destinations.indices.contains(position) {
                                coordinator?.performRowMenuDestinationAction(
                                    openParent,
                                    target: presentation.target,
                                    destinationID: destinations[position].id
                                )
                            }
                        }
                    )
                },
                content: { presentation, layout, highlight, dismiss in
                    RowActionMenu(
                        style: presentation.style,
                        showsCueGroup: presentation.showsCueGroup,
                        canOpenFolder: presentation.canOpenFolder,
                        disabledActions: presentation.disabledActions,
                        maximumHeight: layout.maximumHeight,
                        submenuState: tableMenuController.submenuState,
                        highlight: highlight,
                        onAction: { action in
                            dismiss()
                            tableMenuController.coordinator?.performRowMenuAction(action, target: presentation.target)
                        }
                    )
                },
                submenuContent: { presentation, openParent, layout, _, submenuHighlight, dismiss in
                    ExcerptDestinationMenu(
                        destinations: presentation.destinations,
                        highlight: submenuHighlight,
                        maximumHeight: layout.maximumHeight,
                        onSelect: { destination in
                            dismiss()
                            tableMenuController.coordinator?.performRowMenuDestinationAction(
                                openParent,
                                target: presentation.target,
                                destinationID: destination.id
                            )
                        },
                        onCreateList: {
                            dismiss()
                            tableMenuController.coordinator?.performRowMenuCreateListAction(
                                openParent,
                                target: presentation.target
                            )
                        }
                    )
                }
            )
        }
        .environment(\.workbenchPageScrollbar, pageScrollbar)
        .environment(\.subtitleTableRowMenuController, tableMenuController)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func pageBody(
        sortMenu: SchemaWorkbenchSortMenuTriggerContext
    ) -> some View {
        if let summaryContent {
            let pinnedTopPadding = WorkbenchControlMetrics.redesignWorkbenchPageTopPadding
            let scrollableBottomPadding = max(
                0,
                WorkbenchControlMetrics.redesignCoverSummaryToolbarGap - pinnedTopPadding
            )
            SchemaWorkbenchDetailPageHost(
                scrollState: pageScrollbar.detailChromeScrollState,
                pageScrollbar: pageScrollbar,
                summary: summaryContent
                    .workbenchPageInlinePadding()
                    .padding(.top, WorkbenchControlMetrics.redesignCoverSummaryDetailTopPadding)
                    .padding(.bottom, scrollableBottomPadding)
                    .background(WorkbenchRedesignColors.bgSurface)
                    .environment(\.workbenchPageChromeRole, .scrollableSummary)
                    .environment(\.workbenchAccessibilitySection, accessibilitySection)
                    .environment(\.workbenchAccessibilityGroup, 0)
                    .environment(\.workbenchAccessibilityRevealContainer, summaryRevealBox),
                toolbar: searchToolbar(sortMenu: sortMenu)
                    .workbenchPageInlinePadding()
                    .padding(.top, pinnedTopPadding)
                    .padding(.bottom, SchemaWorkbenchStyle.toolbarBottomGap)
                    .background(WorkbenchRedesignColors.bgSurface)
                    .environment(\.workbenchPageChromeRole, .pinnedToolbar)
                    .environment(\.workbenchAccessibilitySection, accessibilitySection + 1)
                    .environment(\.workbenchAccessibilityGroup, 0),
                table: tableContent(columns)
                    .environment(\.workbenchAccessibilitySection, accessibilitySection + 2)
            )
        } else {
            VStack(spacing: 0) {
                searchToolbar(sortMenu: sortMenu)
                    .workbenchPageInlinePadding()
                    .padding(
                        .top,
                        WorkbenchControlMetrics.redesignWorkbenchPageTopPadding
                    )
                    .padding(.bottom, SchemaWorkbenchStyle.toolbarBottomGap)

                tableContent(columns)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .workbenchPageInlinePadding()
                    .padding(
                        .bottom,
                        WorkbenchControlMetrics.redesignWorkbenchPageBottomPadding
                    )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .onAppear {
                pageScrollbar.updateExternalChromeMetrics(nil)
            }
        }
    }

    private var selectedCountText: String? {
        guard let tableSummary else { return nil }
        return schemaWorkbenchSelectedCountText(
            selectedRowCount: tableSummary.selectedRowCount,
            selectableRowCount: tableSummary.selectableRowCount
        )
    }

    private func searchToolbar(
        sortMenu: SchemaWorkbenchSortMenuTriggerContext
    ) -> some View {
        SchemaWorkbenchSearchToolbar(
            placeholder: searchPlaceholder,
            searchDraft: $searchDraft,
            searchResultCountText: searchResultCountText,
            autofocusSearchOnAppear: autofocusSearchOnAppear,
            selectedCountText: selectedCountText,
            selectionActions: selectionActions ?? [],
            selectionMenuController: resolvedSelectionMenuController,
            isSelectionMode: isSelectionMode,
            isFilterDialogOpen: isFilterDialogOpen,
            filterSelectionCount: filterSelectionCount,
            canEnterSelectionMode: canEnterSelectionMode,
            sortTitle: sortMenu.sortTitle,
            isSortMenuOpen: sortMenu.isSortMenuOpen,
            sortButtonAnchor: sortMenu.sortButtonAnchor,
            onFilter: {
                sortMenu.dismissSortMenu()
                onOpenFilterDialog()
            },
            onSort: sortMenu.toggleSortMenu,
            onToggleSelectionMode: onToggleSelectionMode
        )
    }
}

private struct DetailChromeNativeSlot<Content: View>: NSViewRepresentable {
    let pageScrollbar: WorkbenchPageScrollbar
    let role: WorkbenchPageChromeRole
    let allowsSlotHitTesting: Bool
    let content: Content

    @EnvironmentObject private var localization: AppLocalizationStore
    @Environment(\.interfaceLayers) private var interfaceLayers
    @Environment(\.interfaceLayerContext) private var interfaceLayerContext
    @Environment(\.workbenchAccessibility) private var workbenchAccessibility
    @Environment(\.workbenchAccessibilityScope) private var accessibilityScope
    @Environment(\.workbenchAccessibilitySection) private var accessibilitySection
    @Environment(\.workbenchAccessibilityGroup) private var accessibilityGroup
    @Environment(\.workbenchAccessibilityRevealContainer) private var accessibilityRevealContainer
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isWorkbenchPageCovered) private var isWorkbenchPageCovered
    @Environment(\.isPlayerUIVisible) private var isPlayerUIVisible
    @Environment(\.isLibraryCoverDecodeActive) private var isLibraryCoverDecodeActive

    final class Coordinator {
        weak var pageScrollbar: WorkbenchPageScrollbar?
        var role: WorkbenchPageChromeRole

        init(pageScrollbar: WorkbenchPageScrollbar, role: WorkbenchPageChromeRole) {
            self.pageScrollbar = pageScrollbar
            self.role = role
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(pageScrollbar: pageScrollbar, role: role)
    }

    func makeNSView(context: Context) -> DetailChromeSlotHostView {
        let hostView = DetailChromeSlotHostView(rootView: bridgedRootView())
        hostView.allowsSlotHitTesting = allowsSlotHitTesting
        context.coordinator.pageScrollbar = pageScrollbar
        context.coordinator.role = role
        pageScrollbar.attachDetailChromeHost(hostView, role: role)
        return hostView
    }

    func updateNSView(_ nsView: DetailChromeSlotHostView, context: Context) {
        if context.coordinator.pageScrollbar !== pageScrollbar || context.coordinator.role != role {
            context.coordinator.pageScrollbar?.detachDetailChromeHost(
                nsView,
                role: context.coordinator.role
            )
            context.coordinator.pageScrollbar = pageScrollbar
            context.coordinator.role = role
        }
        nsView.allowsSlotHitTesting = allowsSlotHitTesting
        nsView.updateRootView(bridgedRootView())
        pageScrollbar.attachDetailChromeHost(nsView, role: role)
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        nsView: DetailChromeSlotHostView,
        context _: Context
    ) -> CGSize? {
        let width = max(0, proposal.width ?? nsView.bounds.width)
        if let height = proposal.height {
            return CGSize(width: width, height: max(0, height))
        }
        guard width > 0 else { return .zero }
        return CGSize(width: width, height: nsView.measuredHeight(forWidth: width))
    }

    static func dismantleNSView(
        _ nsView: DetailChromeSlotHostView,
        coordinator: Coordinator
    ) {
        coordinator.pageScrollbar?.detachDetailChromeHost(nsView, role: coordinator.role)
    }

    private func bridgedRootView() -> AnyView {
        InterfaceLayerHosting.bridgedRootView(
            AnyView(
                content
                    .environmentObject(localization)
                    .environment(\.workbenchPageScrollbar, pageScrollbar)
                    .environment(\.isEnabled, isEnabled)
                    .environment(\.isWorkbenchPageCovered, isWorkbenchPageCovered)
                    .environment(\.isPlayerUIVisible, isPlayerUIVisible)
                    .environment(\.isLibraryCoverDecodeActive, isLibraryCoverDecodeActive)
                    .environment(\.workbenchAccessibilityRevealContainer, accessibilityRevealContainer)
            ),
            layers: interfaceLayers,
            context: interfaceLayerContext,
            workbenchAccessibility: workbenchAccessibility,
            workbenchAccessibilityScope: accessibilityScope,
            workbenchAccessibilitySection: accessibilitySection,
            workbenchAccessibilityGroup: accessibilityGroup
        )
    }
}

private struct SchemaWorkbenchDetailPageHost<Summary: View, Toolbar: View, Table: View>: View {
    @ObservedObject var scrollState: DetailChromeScrollState
    let pageScrollbar: WorkbenchPageScrollbar
    let summary: Summary
    let toolbar: Toolbar
    let table: Table

    var body: some View {
        SchemaWorkbenchDetailPageLayout(pageScrollbar: pageScrollbar) {
            table
            DetailChromeNativeSlot(
                pageScrollbar: pageScrollbar,
                role: .scrollableSummary,
                allowsSlotHitTesting: !scrollState.isSummaryScrolledOff,
                content: summary
            )
            DetailChromeNativeSlot(
                pageScrollbar: pageScrollbar,
                role: .pinnedToolbar,
                allowsSlotHitTesting: true,
                content: toolbar
            )
        }
        .clipped()
    }
}

private struct SchemaWorkbenchDetailPageLayout: Layout {
    let pageScrollbar: WorkbenchPageScrollbar

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews _: Subviews,
        cache _: inout ()
    ) -> CGSize {
        CGSize(
            width: max(0, proposal.width ?? 0),
            height: max(0, proposal.height ?? 0)
        )
    }

    func explicitAlignment(
        of _: HorizontalAlignment,
        in _: CGRect,
        proposal _: ProposedViewSize,
        subviews _: Subviews,
        cache _: inout ()
    ) -> CGFloat? {
        nil
    }

    func explicitAlignment(
        of _: VerticalAlignment,
        in _: CGRect,
        proposal _: ProposedViewSize,
        subviews _: Subviews,
        cache _: inout ()
    ) -> CGFloat? {
        nil
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal _: ProposedViewSize,
        subviews: Subviews,
        cache _: inout ()
    ) {
        guard subviews.count >= 3, bounds.width > 1, bounds.height > 1 else { return }
        let leadingInset = WorkbenchControlMetrics.redesignWorkbenchPageHorizontalPadding
        let trailingInset = WorkbenchControlMetrics.redesignWorkbenchPageTrailingPadding
        let bottomPadding = WorkbenchControlMetrics.redesignWorkbenchPageBottomPadding
        let contentWidth = max(0, bounds.width - leadingInset - trailingInset)
        let contentX = bounds.minX + leadingInset

        let summarySize = subviews[1].sizeThatFits(
            ProposedViewSize(width: bounds.width, height: nil)
        )
        let toolbarSize = subviews[2].sizeThatFits(
            ProposedViewSize(width: bounds.width, height: nil)
        )
        pageScrollbar.applyMeasuredExternalChromeMetrics(
            SubtitleTableExternalChromeMetrics(
                scrollableHeaderHeight: summarySize.height,
                pinnedHeaderHeight: toolbarSize.height,
                bottomInset: 0
            )
        )

        let tableHeight = max(0, bounds.height - bottomPadding)
        subviews[0].place(
            at: CGPoint(x: contentX, y: bounds.minY),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: contentWidth, height: tableHeight)
        )
        let fullViewportProposal = ProposedViewSize(width: bounds.width, height: bounds.height)
        subviews[1].place(
            at: bounds.origin,
            anchor: .topLeading,
            proposal: fullViewportProposal
        )
        subviews[2].place(
            at: bounds.origin,
            anchor: .topLeading,
            proposal: fullViewportProposal
        )
    }
}

struct SchemaWorkbenchDetailEmptyHintLayout: Layout {
    let pageScrollbar: WorkbenchPageScrollbar?

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews _: Subviews,
        cache _: inout ()
    ) -> CGSize {
        CGSize(
            width: max(0, proposal.width ?? 0),
            height: max(0, proposal.height ?? 0)
        )
    }

    func explicitAlignment(
        of _: HorizontalAlignment,
        in _: CGRect,
        proposal _: ProposedViewSize,
        subviews _: Subviews,
        cache _: inout ()
    ) -> CGFloat? {
        nil
    }

    func explicitAlignment(
        of _: VerticalAlignment,
        in _: CGRect,
        proposal _: ProposedViewSize,
        subviews _: Subviews,
        cache _: inout ()
    ) -> CGFloat? {
        nil
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal _: ProposedViewSize,
        subviews: Subviews,
        cache _: inout ()
    ) {
        guard bounds.width > 1, bounds.height > 1 else { return }
        let topInset: CGFloat = Thread.isMainThread
            ? MainActor.assumeIsolated { pageScrollbar?.externalChromeTopHeight ?? 0 }
            : 0
        let availableHeight = max(0, bounds.height - topInset)
        for subview in subviews {
            subview.place(
                at: CGPoint(x: bounds.minX, y: bounds.minY + topInset),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: bounds.width, height: availableHeight)
            )
        }
    }
}

enum SchemaWorkbenchStyle {
    static let pageHorizontalPadding =
        WorkbenchControlMetrics.redesignWorkbenchPageHorizontalPadding
    static let toolbarRowSpacing =
        WorkbenchControlMetrics.redesignSpacing2
    static let toolbarBottomGap =
        WorkbenchControlMetrics.redesignSpacing2
    static let resultCountLeadingPadding: CGFloat = 0
    static let selectionSummaryLeadingPadding: CGFloat = 0
    static let selectionActionRowLeadingPadding: CGFloat = 0
}

struct SchemaWorkbenchSearchToolbar: View {
    @Environment(\.workbenchAccessibility) private var workbenchAccessibility

    let placeholder: String
    @Binding var searchDraft: String
    let searchResultCountText: String?
    var autofocusSearchOnAppear: Bool = false
    var selectedCountText: String? = nil
    var selectionActions: [SchemaWorkbenchSelectionAction] = []
    var selectionMenuController: SchemaWorkbenchSelectionMenuController? = nil
    var isSelectionMode: Bool = false
    var isFilterDialogOpen: Bool = false
    /// The options the table's selection holds; nothing is drawn at zero.
    var filterSelectionCount: Int = 0
    var canEnterSelectionMode: Bool = false
    var sortTitle: String = L("search.sort.default")
    var isSortMenuOpen: Bool = false
    var sortButtonAnchor: MenuAnchorHandle? = nil
    var onFilter: () -> Void
    var onSort: () -> Void = {}
    var onToggleSelectionMode: () -> Void

    @State private var hasConsumedInitialAutofocus = false
    private let localizationRevision = AppLocalizationRevisionStore.shared.revision
    @ObservedObject private var localizationObserver = AppLocalizationRevisionStore.shared
    @StateObject private var defaultSelectionMenuController = SchemaWorkbenchSelectionMenuController()

    private var resolvedSelectionMenuController: SchemaWorkbenchSelectionMenuController {
        selectionMenuController ?? defaultSelectionMenuController
    }

    var body: some View {
        let _ = (localizationRevision, localizationObserver.revision)
        WorkbenchAccessibilityReader { accessibility in
            let _ = syncAccessibilityCallbacks(accessibility)
            VStack(spacing: SchemaWorkbenchStyle.toolbarRowSpacing) {
                if isSelectionMode {
                    selectionSummaryRow
                    SchemaWorkbenchSelectionActionsRow(
                        selectionActions: selectionActions,
                        selectionMenuController: resolvedSelectionMenuController,
                        onTriggerAction: triggerSelectionAction
                    )
                } else {
                    topInputAndActionsRow(accessibility: accessibility)
                    defaultResultCountRow
                }
            }
            .onAppear {
                syncAccessibilityCallbacks(accessibility)
                if autofocusSearchOnAppear,
                   accessibility?.isWorkbenchActive == true,
                   accessibility?.focusedNodeID(in: .workbench) != AccessibilityNodeID.workbenchToolbarSearchField
                {
                    hasConsumedInitialAutofocus = true
                }
            }
            .onChange(of: isSelectionMode) { inSelectionMode in
                if inSelectionMode {
                    hasConsumedInitialAutofocus = true
                } else {
                    resolvedSelectionMenuController.dismiss()
                }
                accessibility?.isTableInSelectionMode = inSelectionMode
            }
            .onDisappear {
                resolvedSelectionMenuController.dismiss()
                accessibility?.isTableInSelectionMode = false
                accessibility?.onExitTableSelectionMode = nil
            }
        }
    }

    private func syncAccessibilityCallbacks(_ accessibility: WorkbenchAccessibilityCoordinator?) {
        accessibility?.isTableInSelectionMode = isSelectionMode
        accessibility?.onExitTableSelectionMode = onToggleSelectionMode
    }

    private func triggerSelectionAction(_ action: SchemaWorkbenchSelectionAction) {
        if action.destinationMenu != nil {
            resolvedSelectionMenuController.toggleMenu(for: action.id)
        } else {
            resolvedSelectionMenuController.dismiss()
            action.perform()
        }
    }

    private func shouldAllowInitialAutofocus(accessibility: WorkbenchAccessibilityCoordinator?) -> Bool {
        guard autofocusSearchOnAppear, !hasConsumedInitialAutofocus, !isSelectionMode else {
            return false
        }
        if accessibility?.isWorkbenchActive == true,
           accessibility?.focusedNodeID(in: .workbench) != AccessibilityNodeID.workbenchToolbarSearchField
        {
            return false
        }
        return true
    }

    private func searchField(accessibility: WorkbenchAccessibilityCoordinator?) -> some View {
        WorkbenchSearchField(
            placeholder: placeholder,
            text: $searchDraft,
            autofocus: shouldAllowInitialAutofocus(accessibility: accessibility),
            trailingStatusText: nil
        )
    }

    private func topInputAndActionsRow(accessibility: WorkbenchAccessibilityCoordinator?) -> some View {
        HStack(spacing: WorkbenchControlMetrics.redesignSpacing4) {
            searchField(accessibility: accessibility)
                .frame(minWidth: 0, maxWidth: .infinity)

            SchemaWorkbenchFilterAndSortControls(
                filterSelectionCount: filterSelectionCount,
                isFilterDialogOpen: isFilterDialogOpen,
                sortTitle: sortTitle,
                isSortMenuOpen: isSortMenuOpen,
                filterNodeID: "workbench.toolbar.filter",
                sortNodeID: AccessibilityNodeID.workbenchToolbarSort,
                sortButtonAnchor: sortButtonAnchor,
                onFilter: onFilter,
                onSort: onSort
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: WorkbenchControlMetrics.redesignHeight)
    }

    private var defaultResultCountRow: some View {
        HStack(spacing: WorkbenchControlMetrics.redesignSpacing4) {
            if let searchResultCountText, !searchResultCountText.isEmpty {
                WorkbenchStatusIndicator(searchResultCountText)
                    .padding(.leading, SchemaWorkbenchStyle.resultCountLeadingPadding)
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: WorkbenchControlMetrics.redesignHeight)
    }

    private var selectionSummaryRow: some View {
        let bannerHint = L("table.batch_selection_banner_hint")
        return HStack(spacing: WorkbenchControlMetrics.redesignSpacing4) {
            if let selectedCountText, !selectedCountText.isEmpty {
                WorkbenchStatusIndicator(selectedCountText)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
            }

            WorkbenchSelectableText(
                bannerHint,
                fontSize: WorkbenchControlMetrics.redesignFontSizeBody,
                weight: .regular,
                color: WorkbenchRedesignColors.textMuted,
                lineLimit: 1,
                truncationMode: .tail,
                truncationTooltipScenarioID: "truncated.toolbar.batch_selection_banner"
            )

            Spacer(minLength: 0)

            WorkbenchButton(
                title: L("table.exit_select"),
                icon: .signOut,
                accessibilityNodeID: "workbench.toolbar.exitSelection",
                action: onToggleSelectionMode
            )
            .workbenchTooltip(
                scenarioID: "toolbar.selection.exit",
                label: L("table.exit_select"),
                shortcut: .fixed("Esc")
            )
            .layoutPriority(1)
        }
        .padding(.leading, SchemaWorkbenchStyle.selectionSummaryLeadingPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: WorkbenchControlMetrics.redesignHeight)
    }
}

private struct SchemaWorkbenchSelectionActionsRow: View {
    let selectionActions: [SchemaWorkbenchSelectionAction]
    @ObservedObject var selectionMenuController: SchemaWorkbenchSelectionMenuController
    let onTriggerAction: (SchemaWorkbenchSelectionAction) -> Void

    var body: some View {
        WrappingFlowLayout(
            alignment: .leading,
            horizontalSpacing: WorkbenchControlMetrics.redesignSpacing4,
            verticalSpacing: SchemaWorkbenchStyle.toolbarRowSpacing
        ) {
            ForEach(selectionActions) { action in
                let hasMenu = action.destinationMenu != nil
                let isOpen = hasMenu && selectionMenuController.isMenuOpen(for: action.id)
                SchemaWorkbenchSelectionActionButton(
                    action: action,
                    isOpen: isOpen,
                    accessibilityNodeID: "workbench.toolbar.selection.\(action.id)",
                    anchor: hasMenu ? selectionMenuController.anchor(for: action.id) : nil,
                    onTrigger: {
                        onTriggerAction(action)
                    }
                )
            }
        }
        .padding(.leading, SchemaWorkbenchStyle.selectionActionRowLeadingPadding)
        .frame(maxWidth: .infinity, minHeight: WorkbenchControlMetrics.redesignHeight, alignment: .leading)
    }
}

struct SchemaWorkbenchFilterAndSortControls: View {
    // Observed so the copy below is re-read when the language changes.
    @EnvironmentObject private var localization: AppLocalizationStore

    let filterSelectionCount: Int
    let isFilterDialogOpen: Bool
    let sortTitle: String
    let isSortMenuOpen: Bool
    var filterNodeID: String? = nil
    var sortNodeID: String? = nil
    var sortButtonAnchor: MenuAnchorHandle? = nil
    let onFilter: () -> Void
    let onSort: () -> Void

    var body: some View {
        HStack(spacing: WorkbenchControlMetrics.redesignSpacing4) {
            WorkbenchButton(
                title: L("table.filter"),
                icon: .funnel,
                count: filterSelectionCount,
                isOpen: isFilterDialogOpen,
                accessibilityNodeID: filterNodeID,
                action: onFilter
            )
            .layoutPriority(1)
            .accessibilityLabel(L("table.filter"))

            WorkbenchButton(
                title: sortTitle,
                icon: .funnelSimple,
                isOpen: isSortMenuOpen,
                accessibilityNodeID: sortNodeID,
                action: onSort
            )
            .background {
                if let sortButtonAnchor {
                    MenuAnchorProbe(handle: sortButtonAnchor)
                }
            }
            .layoutPriority(1)
            .accessibilityLabel(sortTitle)
        }
    }
}

extension Array where Element == SchemaWorkbenchSortOption {
    func resolvedSortTitle(for selectedOptionID: String) -> String {
        first(where: { $0.id == selectedOptionID })?.title
            ?? first?.title
            ?? L("search.sort.default")
    }
}

struct SchemaWorkbenchSortMenuTriggerContext {
    let sortTitle: String
    let isSortMenuOpen: Bool
    let sortButtonAnchor: MenuAnchorHandle
    let toggleSortMenu: () -> Void
    let dismissSortMenu: () -> Void
}

private enum SchemaWorkbenchPopoverItem: Identifiable, Equatable {
    case sort(
        options: [SchemaWorkbenchSortOption],
        selectedOptionID: String,
        language: AppLanguage
    )
    case selectionDestination(
        actionID: String,
        destinations: [SubtitleTableRowActionDestination],
        language: AppLanguage
    )

    var id: String {
        switch self {
        case .sort:
            "sort"
        case .selectionDestination(let actionID, _, _):
            "destination:\(actionID)"
        }
    }
}

struct SchemaWorkbenchSortMenuHost<Content: View>: View {
    @Environment(\.interfaceLayerContext) private var layerContext
    // Observed so the copy below is re-read when the language changes.
    @EnvironmentObject private var localization: AppLocalizationStore

    let sortOptions: [SchemaWorkbenchSortOption]
    let selectedSortOptionID: String
    let onSelectSortOption: (String) -> Void
    var selectionActions: [SchemaWorkbenchSelectionAction] = []
    @ObservedObject var selectionMenuController: SchemaWorkbenchSelectionMenuController
    var isFilterDialogOpen: Bool = false
    var isSelectionMode: Bool = false
    var externalSortButtonAnchor: MenuAnchorHandle? = nil
    var externalIsSortMenuOpen: Binding<Bool>? = nil
    @ViewBuilder let content: (SchemaWorkbenchSortMenuTriggerContext) -> Content

    @State private var internalSortButtonAnchor = MenuAnchorHandle()
    @State private var internalIsSortMenuOpen = false

    @MainActor
    init(
        sortOptions: [SchemaWorkbenchSortOption],
        selectedSortOptionID: String,
        onSelectSortOption: @escaping (String) -> Void,
        selectionActions: [SchemaWorkbenchSelectionAction] = [],
        selectionMenuController: SchemaWorkbenchSelectionMenuController? = nil,
        isFilterDialogOpen: Bool = false,
        isSelectionMode: Bool = false,
        externalSortButtonAnchor: MenuAnchorHandle? = nil,
        externalIsSortMenuOpen: Binding<Bool>? = nil,
        @ViewBuilder content: @escaping (SchemaWorkbenchSortMenuTriggerContext) -> Content
    ) {
        self.sortOptions = sortOptions
        self.selectedSortOptionID = selectedSortOptionID
        self.onSelectSortOption = onSelectSortOption
        self.selectionActions = selectionActions
        self.selectionMenuController = selectionMenuController ?? SchemaWorkbenchSelectionMenuController()
        self.isFilterDialogOpen = isFilterDialogOpen
        self.isSelectionMode = isSelectionMode
        self.externalSortButtonAnchor = externalSortButtonAnchor
        self.externalIsSortMenuOpen = externalIsSortMenuOpen
        self.content = content
    }

    var body: some View {
        let activePopoverItem = currentPopoverItem
        let popoverBinding = Binding<SchemaWorkbenchPopoverItem?>(
            get: { activePopoverItem },
            set: { next in
                if next == nil {
                    dismissAllMenus()
                }
            }
        )

        content(
            SchemaWorkbenchSortMenuTriggerContext(
                sortTitle: currentSortTitle,
                isSortMenuOpen: activePopoverItem?.id == "sort",
                sortButtonAnchor: resolvedSortButtonAnchor,
                toggleSortMenu: toggleSortMenu,
                dismissSortMenu: dismissSortMenu
            )
        )
        .workbenchPopover(
            item: popoverBinding,
            owner: layerContext.layer,
            configuration: { popover in
                popoverConfiguration(for: popover)
            },
            content: { popover, layout, highlight, dismiss in
                popoverContent(for: popover, layout: layout, highlight: highlight, dismiss: dismiss)
            }
        )
        .onChange(of: isSelectionMode) { inSelectionMode in
            if inSelectionMode {
                dismissSortMenu()
            } else {
                selectionMenuController.dismiss()
            }
        }
        .onChange(of: isFilterDialogOpen) { isOpen in
            if isOpen {
                dismissAllMenus()
            }
        }
        .onDisappear {
            dismissAllMenus()
        }
    }

    private var currentPopoverItem: SchemaWorkbenchPopoverItem? {
        guard !isFilterDialogOpen else {
            return nil
        }
        if isSelectionMode,
           let actionID = selectionMenuController.activeActionID,
           let action = selectionActions.first(where: { $0.id == actionID }),
           let destinationMenu = action.destinationMenu
        {
            return .selectionDestination(
                actionID: actionID,
                destinations: destinationMenu.destinations,
                language: localization.language
            )
        }
        if isSortMenuOpen, !isSelectionMode, !sortOptions.isEmpty {
            return .sort(
                options: sortOptions,
                selectedOptionID: selectedSortOptionID,
                language: localization.language
            )
        }
        return nil
    }

    private var isSortMenuOpen: Bool {
        externalIsSortMenuOpen?.wrappedValue ?? internalIsSortMenuOpen
    }

    private func setSortMenuOpen(_ isOpen: Bool) {
        if let externalIsSortMenuOpen {
            if externalIsSortMenuOpen.wrappedValue != isOpen {
                externalIsSortMenuOpen.wrappedValue = isOpen
            }
        } else if internalIsSortMenuOpen != isOpen {
            internalIsSortMenuOpen = isOpen
        }
    }

    private var resolvedSortButtonAnchor: MenuAnchorHandle {
        externalSortButtonAnchor ?? internalSortButtonAnchor
    }

    private var currentSortTitle: String {
        sortOptions.resolvedSortTitle(for: selectedSortOptionID)
    }

    private func popoverConfiguration(
        for popover: SchemaWorkbenchPopoverItem
    ) -> WorkbenchPopoverConfiguration {
        switch popover {
        case .sort(let options, _, _):
            return WorkbenchPopoverConfiguration(
                anchor: .handle(resolvedSortButtonAnchor),
                kind: .cardMenu,
                gap: WorkbenchControlMetrics.redesignSpacing1,
                boundary: .dropdown(),
                selectablePositions: Array(options.indices),
                initiallySuppressed: true,
                telemetry: (menuID: "toolbar_sort_menu", trigger: "toolbar_sort_button"),
                onActivate: { position in
                    guard options.indices.contains(position) else { return }
                    selectSortOption(options[position].id)
                }
            )
        case .selectionDestination(let actionID, let destinations, _):
            let action = selectionActions.first(where: { $0.id == actionID })
            return WorkbenchPopoverConfiguration(
                anchor: .handle(selectionMenuController.anchor(for: actionID)),
                kind: .excerptDestinationMenu,
                gap: WorkbenchControlMetrics.redesignSpacing1,
                boundary: .dropdown(),
                selectablePositions: ExcerptDestinationMenu.selectablePositions(
                    destinationCount: destinations.count
                ),
                initiallySuppressed: true,
                telemetry: (menuID: "selection_destination_menu_\(actionID)", trigger: "selection_bar_button"),
                handleKey: { keyCode, isRepeat, highlight, dismiss in
                    guard let destinationMenu = action?.destinationMenu else {
                        return false
                    }
                    return handleSelectionDestinationMenuKey(
                        keyCode,
                        isRepeat: isRepeat,
                        destinationMenu: destinationMenu,
                        highlight: highlight,
                        dismiss: dismiss
                    )
                }
            )
        }
    }

    @ViewBuilder
    private func popoverContent(
        for popover: SchemaWorkbenchPopoverItem,
        layout: WorkbenchPopoverLayout,
        highlight: MenuHighlightModel,
        dismiss: @escaping () -> Void
    ) -> some View {
        switch popover {
        case .sort(let options, let selectedOptionID, _):
            SchemaWorkbenchSortMenuPopover(
                options: options,
                selectedOptionID: selectedOptionID,
                highlight: highlight,
                maximumHeight: layout.maximumHeight,
                onSelect: { optionID in
                    selectSortOption(optionID)
                },
                onDismiss: dismiss
            )
        case .selectionDestination(let actionID, let destinations, _):
            if let action = selectionActions.first(where: { $0.id == actionID }),
               let destinationMenu = action.destinationMenu {
                ExcerptDestinationMenu(
                    destinations: destinations,
                    highlight: highlight,
                    maximumHeight: layout.maximumHeight,
                    onSelect: { destination in
                        dismiss()
                        destinationMenu.onSelect(destination)
                    },
                    onCreateList: {
                        dismiss()
                        destinationMenu.onCreateList()
                    }
                )
            }
        }
    }

    private func toggleSortMenu() {
        if isSortMenuOpen {
            dismissSortMenu()
        } else {
            guard !isSelectionMode, !sortOptions.isEmpty else {
                return
            }
            selectionMenuController.dismiss()
            setSortMenuOpen(true)
        }
    }

    private func dismissSortMenu() {
        setSortMenuOpen(false)
    }

    private func dismissAllMenus() {
        dismissSortMenu()
        selectionMenuController.dismiss()
    }

    private func handleSelectionDestinationMenuKey(
        _ keyCode: UInt16,
        isRepeat: Bool,
        destinationMenu: SchemaWorkbenchSelectionDestinationMenu,
        highlight: MenuHighlightModel,
        dismiss: @escaping () -> Void
    ) -> Bool {
        highlight.handleStandardMenuKey(
            keyCode: keyCode,
            onActivate: {
                guard !isRepeat,
                      let position = highlight.activeTriggerPosition
                else {
                    return
                }
                if destinationMenu.destinations.indices.contains(position) {
                    let destination = destinationMenu.destinations[position]
                    dismiss()
                    destinationMenu.onSelect(destination)
                } else if position == destinationMenu.destinations.count {
                    dismiss()
                    destinationMenu.onCreateList()
                }
            },
            onDismiss: {
                if !isRepeat {
                    dismiss()
                }
            }
        )
    }

    private func selectSortOption(_ optionID: String) {
        guard optionID != selectedSortOptionID else {
            return
        }
        onSelectSortOption(optionID)
    }
}

struct SchemaWorkbenchSortMenuPopover: View {
    let options: [SchemaWorkbenchSortOption]
    let selectedOptionID: String
    @ObservedObject var highlight: MenuHighlightModel
    var maximumHeight: CGFloat = MenuMetrics.maximumHeight
    let onSelect: (String) -> Void
    let onDismiss: () -> Void
    private let localizationRevision = AppLocalizationRevisionStore.shared.revision
    @ObservedObject private var localizationObserver = AppLocalizationRevisionStore.shared

    var body: some View {
        let _ = (localizationRevision, localizationObserver.revision)
        WorkbenchPopoverPanel(
            maximumHeight: maximumHeight,
            checkedPosition: options.firstIndex(where: { $0.id == selectedOptionID }),
            highlight: highlight
        ) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(options.enumerated()), id: \.element.id) { position, option in
                    WorkbenchPopoverRow(
                        title: option.title,
                        isSelected: selectedOptionID == option.id,
                        isHighlighted: highlight.isSelected(position),
                        isRowHovered: highlight.isHovered(position),
                        isAccessibilityFocused: highlight.isAccessibilityFocused(position),
                        showsCheckmarkSlot: true,
                        action: {
                            onDismiss()
                            onSelect(option.id)
                        },
                        onHoverChange: { isHovered in
                            highlight.noteHover(isHovered, at: position)
                        }
                    )
                    .workbenchMenuRow(position)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
        }
    }
}
