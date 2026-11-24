import AppKit
import CoreGraphics
import SwiftUI

private struct IsWorkbenchSidebarVisibleKey: EnvironmentKey {
    static let defaultValue = false
}

private struct MediaCardGridContainerWidthKey: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}

private struct WorkbenchMediaGridViewportWidthKey: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}

private struct WorkbenchDiscreteSizeTransitionKey: EnvironmentKey {
    static let defaultValue: DiscreteSizeTransition? = nil
}

private struct IsSizeTransitionFrozenKey: EnvironmentKey {
    static let defaultValue = false
}

private struct IsLibraryCoverDecodeActiveKey: EnvironmentKey {
    static let defaultValue = true
}

private struct HidesCoverPlaceholderIconKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var isWorkbenchSidebarVisible: Bool {
        get { self[IsWorkbenchSidebarVisibleKey.self] }
        set { self[IsWorkbenchSidebarVisibleKey.self] = newValue }
    }

    var mediaCardGridContainerWidth: CGFloat? {
        get { self[MediaCardGridContainerWidthKey.self] }
        set { self[MediaCardGridContainerWidthKey.self] = newValue }
    }

    /// Viewport width supplied by Workbench pages so hosted media card grids
    /// self-apply `12px` hover inline padding compensation (`20px` / `36px`)
    /// and the minimum-width floor without per-page boilerplate.
    var workbenchMediaGridViewportWidth: CGFloat? {
        get { self[WorkbenchMediaGridViewportWidthKey.self] }
        set { self[WorkbenchMediaGridViewportWidthKey.self] = newValue }
    }

    var workbenchDiscreteSizeTransition: DiscreteSizeTransition? {
        get { self[WorkbenchDiscreteSizeTransitionKey.self] }
        set { self[WorkbenchDiscreteSizeTransitionKey.self] = newValue }
    }

    var isSizeTransitionFrozen: Bool {
        get { self[IsSizeTransitionFrozenKey.self] }
        set { self[IsSizeTransitionFrozenKey.self] = newValue }
    }

    var isLibraryCoverDecodeActive: Bool {
        get { self[IsLibraryCoverDecodeActiveKey.self] }
        set { self[IsLibraryCoverDecodeActiveKey.self] = newValue }
    }

    var hidesCoverPlaceholderIcon: Bool {
        get { self[HidesCoverPlaceholderIconKey.self] }
        set { self[HidesCoverPlaceholderIconKey.self] = newValue }
    }
}

struct WorkbenchOverviewActionBarLayout: Layout {
    struct Resolution: Equatable {
        let searchFieldWidth: CGFloat
        let wrapsStatusToSecondRow: Bool
        let totalSize: CGSize
    }

    static func resolve(
        availableWidth: CGFloat,
        buttonWidths: [CGFloat],
        statusSize: CGSize,
        preferredSearchWidth: CGFloat = WorkbenchControlMetrics.redesignOverviewSearchFieldWidth,
        minSearchWidth: CGFloat = WorkbenchControlMetrics.redesignOverviewSearchFieldMinWidth,
        controlHeight: CGFloat = WorkbenchControlMetrics.redesignHeight,
        horizontalSpacing: CGFloat = WorkbenchControlMetrics.redesignSpacing4,
        verticalRowSpacing: CGFloat = WorkbenchControlMetrics.redesignSpacing2
    ) -> Resolution {
        let buttonsWidth = buttonWidths.reduce(0, +)
        let firstRowGaps = CGFloat(buttonWidths.count) * horizontalSpacing
        let firstRowPreferredWidth = preferredSearchWidth + firstRowGaps + buttonsWidth
        let singleRowRequiredWidth = firstRowPreferredWidth
            + (statusSize.width > 0 ? horizontalSpacing + statusSize.width : 0)

        let resolvedAvailableWidth = availableWidth.isFinite
            ? max(0, availableWidth)
            : singleRowRequiredWidth

        if resolvedAvailableWidth >= singleRowRequiredWidth {
            return Resolution(
                searchFieldWidth: preferredSearchWidth,
                wrapsStatusToSecondRow: false,
                totalSize: CGSize(
                    width: resolvedAvailableWidth,
                    height: controlHeight
                )
            )
        }

        let availableForSearch = resolvedAvailableWidth - firstRowGaps - buttonsWidth
        let expandedSearchWidth = max(minSearchWidth, availableForSearch)
        let totalHeight = controlHeight
            + (statusSize.height > 0 ? verticalRowSpacing + statusSize.height : 0)
        return Resolution(
            searchFieldWidth: expandedSearchWidth,
            wrapsStatusToSecondRow: true,
            totalSize: CGSize(
                width: resolvedAvailableWidth,
                height: totalHeight
            )
        )
    }

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache _: inout ()
    ) -> CGSize {
        guard !subviews.isEmpty else {
            return .zero
        }
        let buttonSubviews = subviews.count >= 2
            ? Array(subviews.dropFirst().dropLast())
            : []
        let statusSubview = subviews.count >= 2 ? subviews.last : nil
        let buttonWidths = buttonSubviews.map {
            $0.sizeThatFits(.unspecified).width
        }
        let statusSize = statusSubview?.sizeThatFits(.unspecified) ?? .zero
        return Self.resolve(
            availableWidth: proposal.width ?? .infinity,
            buttonWidths: buttonWidths,
            statusSize: statusSize
        ).totalSize
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal _: ProposedViewSize,
        subviews: Subviews,
        cache _: inout ()
    ) {
        guard !subviews.isEmpty else {
            return
        }
        let buttonSubviews = subviews.count >= 2
            ? Array(subviews.dropFirst().dropLast())
            : []
        let statusSubview = subviews.count >= 2 ? subviews.last : nil
        let buttonSizes = buttonSubviews.map {
            $0.sizeThatFits(.unspecified)
        }
        let statusSize = statusSubview?.sizeThatFits(.unspecified) ?? .zero
        let resolution = Self.resolve(
            availableWidth: bounds.width,
            buttonWidths: buttonSizes.map(\.width),
            statusSize: statusSize
        )

        subviews[0].place(
            at: CGPoint(x: bounds.minX, y: bounds.minY),
            anchor: .topLeading,
            proposal: ProposedViewSize(
                width: resolution.searchFieldWidth,
                height: WorkbenchControlMetrics.redesignHeight
            )
        )

        var currentX = bounds.minX
            + resolution.searchFieldWidth
            + WorkbenchControlMetrics.redesignSpacing4
        for (buttonSubview, buttonSize) in zip(buttonSubviews, buttonSizes) {
            let buttonY = bounds.minY
                + (WorkbenchControlMetrics.redesignHeight - buttonSize.height) / 2
            buttonSubview.place(
                at: CGPoint(x: currentX, y: buttonY),
                anchor: .topLeading,
                proposal: ProposedViewSize(buttonSize)
            )
            currentX += buttonSize.width + WorkbenchControlMetrics.redesignSpacing4
        }

        if let statusSubview {
            if resolution.wrapsStatusToSecondRow {
                let statusY = bounds.minY
                    + WorkbenchControlMetrics.redesignHeight
                    + WorkbenchControlMetrics.redesignSpacing2
                statusSubview.place(
                    at: CGPoint(x: bounds.minX, y: statusY),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(statusSize)
                )
            } else {
                let statusY = bounds.minY
                    + (WorkbenchControlMetrics.redesignHeight - statusSize.height) / 2
                let statusX = max(currentX, bounds.maxX - statusSize.width)
                statusSubview.place(
                    at: CGPoint(x: statusX, y: statusY),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(statusSize)
                )
            }
        }
    }
}

struct LibraryOverviewLayout<Content: View>: View {
    @Environment(\.libraryCardContextMenuOpen) private var pageContextMenuOpen
    let searchPlaceholder: String
    @Binding var searchText: String
    let sortOptions: [SchemaWorkbenchSortOption]
    let selectedSortOptionID: String
    let onSelectSortOption: (String) -> Void
    let summaryText: String
    let actionTitle: String?
    let action: (() -> Void)?
    let emptySearchMessage: String?
    private let content: Content

    init(
        searchPlaceholder: String = "",
        searchText: Binding<String> = .constant(""),
        sortOptions: [SchemaWorkbenchSortOption] = [],
        selectedSortOptionID: String = "",
        onSelectSortOption: @escaping (String) -> Void = { _ in },
        summaryText: String,
        actionTitle: String? = nil,
        action: (() -> Void)? = nil,
        emptySearchMessage: String? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.searchPlaceholder = searchPlaceholder
        self._searchText = searchText
        self.sortOptions = sortOptions
        self.selectedSortOptionID = selectedSortOptionID
        self.onSelectSortOption = onSelectSortOption
        self.summaryText = summaryText
        self.actionTitle = actionTitle
        self.action = action
        self.emptySearchMessage = emptySearchMessage
        self.content = content()
    }

    var body: some View {
        Group {
            if pageContextMenuOpen == nil {
                LibraryCardContextMenuHost { _ in
                    layoutBody
                }
            } else {
                layoutBody
            }
        }
        .background(WorkbenchRedesignColors.bgSurface)
    }

    private var layoutBody: some View {
        SchemaWorkbenchSortMenuHost(
            sortOptions: sortOptions,
            selectedSortOptionID: selectedSortOptionID,
            onSelectSortOption: onSelectSortOption
        ) { sortMenu in
            GeometryReader { geometry in
                let emptyMinHeight = max(
                    0,
                    geometry.size.height
                        - WorkbenchControlMetrics.redesignWorkbenchPageTopPadding
                        - WorkbenchControlMetrics.redesignWorkbenchPageBottomPadding
                        - WorkbenchControlMetrics.redesignHeight
                        - WorkbenchControlMetrics.redesignSpacing4
                )
                WorkbenchScrollView {
                    VStack(
                        alignment: .leading,
                        spacing: WorkbenchControlMetrics.redesignSpacing4
                    ) {
                        WorkbenchOverviewActionBarLayout {
                            WorkbenchSearchField(
                                placeholder: searchPlaceholder,
                                text: $searchText,
                                autofocus: false
                            )

                            WorkbenchButton(
                                title: sortMenu.sortTitle,
                                icon: .funnelSimple,
                                isOpen: sortMenu.isSortMenuOpen,
                                accessibilityNodeID: AccessibilityNodeID.workbenchToolbarSort,
                                action: sortMenu.toggleSortMenu
                            )
                            .background(MenuAnchorProbe(handle: sortMenu.sortButtonAnchor))

                            if let actionTitle, let action {
                                WorkbenchButton(
                                    title: actionTitle,
                                    icon: .plus,
                                    accessibilityNodeID: AccessibilityNodeID.workbenchExcerptNewList,
                                    action: action
                                )
                            }

                            WorkbenchStatusIndicator(summaryText)
                        }
                        .workbenchPageInlinePadding()

                        if let emptySearchMessage {
                            WorkbenchEmptyHint(
                                icon: .searchNoResults,
                                message: emptySearchMessage
                            )
                            .frame(minHeight: emptyMinHeight)
                            .workbenchPageInlinePadding()
                        } else {
                            content
                                .environment(
                                    \.workbenchMediaGridViewportWidth,
                                    geometry.size.width
                                )
                        }
                    }
                    .padding(
                        .top,
                        WorkbenchControlMetrics.redesignWorkbenchPageTopPadding
                    )
                    .padding(
                        .bottom,
                        WorkbenchControlMetrics.redesignWorkbenchPageBottomPadding
                    )
                    .frame(
                        width: geometry.size.width,
                        alignment: .topLeading
                    )
                    .frame(
                        minHeight: geometry.size.height,
                        alignment: .topLeading
                    )
                }
            }
        }
    }
}

enum LibraryMediaCardGridSurface: Equatable {
    case workbench, playbackOverlay, commandPanel
}

enum LibraryMediaCardGridLayout {
    struct SlotPlan: Equatable {
        let slots: [CGRect]
        let totalSize: CGSize
        let columnCount: Int
    }

    struct EndpointMetrics: Equatable {
        let startGridWidth, endGridWidth: CGFloat
        let startMaxColumns, endMaxColumns: Int
    }

    fileprivate struct ContentLayout<Item: Equatable>: Layout {
        struct SteadyCacheKey: Equatable {
            let width: CGFloat
            let maxColumns: Int
            let items: [Item]
            let localizationRevision: Int
        }

        struct TransitionCacheKey: Equatable {
            let transition: DiscreteSizeTransition
            let surface: LibraryMediaCardGridSurface
            let items: [Item]
            let localizationRevision: Int
        }

        final class Cache {
            var steady: (key: SteadyCacheKey, plan: SlotPlan)?
            var transition: (key: TransitionCacheKey, endpoints: EndpointMetrics, startPlan: SlotPlan, endPlan: SlotPlan)?
        }

        let items: [Item]
        let surface: LibraryMediaCardGridSurface
        let isWorkbenchDockedSidebarVisible: Bool
        let fallbackContainerWidth: CGFloat?
        let discreteTransition: DiscreteSizeTransition?
        let localizationRevision: Int

        private var steadyMaxColumns: Int {
            surface == .workbench && isWorkbenchDockedSidebarVisible
                ? WorkbenchControlMetrics.redesignLibraryRecentGridMaxColumnsWithSidebar
                : WorkbenchControlMetrics.redesignLibraryRecentGridMaxColumnsWithoutSidebar
        }

        func makeCache(subviews _: Subviews) -> Cache { Cache() }

        func updateCache(_ cache: inout Cache, subviews _: Subviews) {}

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
            let width = proposal.width.flatMap { $0.isFinite ? max(0, $0) : nil } ?? fallbackContainerWidth ?? 0
            guard let discreteTransition else {
                return resolvedSteadyPlan(width: width, subviews: subviews, cache: &cache).totalSize
            }
            let state = resolvedTransitionState(width: width, transition: discreteTransition, subviews: subviews, cache: &cache)
            let h = state.startPlan.totalSize.height + (state.endPlan.totalSize.height - state.startPlan.totalSize.height) * state.progress
            return CGSize(width: width, height: max(0, h))
        }

        func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
            let slots: [CGRect]
            if let discreteTransition {
                let state = resolvedTransitionState(width: bounds.width, transition: discreteTransition, subviews: subviews, cache: &cache)
                slots = LibraryMediaCardGridLayout.interpolateSlots(startSlots: state.startPlan.slots, endSlots: state.endPlan.slots, progress: state.progress)
            } else {
                slots = resolvedSteadyPlan(width: bounds.width, subviews: subviews, cache: &cache).slots
            }
            for (index, subview) in subviews.enumerated() where index < slots.count {
                let slot = slots[index]
                subview.place(at: CGPoint(x: bounds.minX + slot.minX, y: bounds.minY + slot.minY), anchor: .topLeading, proposal: ProposedViewSize(slot.size))
            }
        }

        private func measurePlan(width: CGFloat, maxColumns: Int, subviews: Subviews) -> SlotPlan {
            LibraryMediaCardGridLayout.resolveSlots(containerWidth: width, itemCount: subviews.count, maxColumns: maxColumns) { index, cardWidth in
                subviews[index].sizeThatFits(ProposedViewSize(width: cardWidth, height: nil)).height
            }
        }

        private func resolvedSteadyPlan(width: CGFloat, subviews: Subviews, cache: inout Cache) -> SlotPlan {
            cache.transition = nil
            let key = SteadyCacheKey(width: width, maxColumns: steadyMaxColumns, items: items, localizationRevision: localizationRevision)
            if let steady = cache.steady, steady.key == key, steady.plan.slots.count == subviews.count {
                return steady.plan
            }
            let measured = measurePlan(width: width, maxColumns: steadyMaxColumns, subviews: subviews)
            cache.steady = (key, measured)
            return measured
        }

        private func resolvedTransitionState(
            width: CGFloat, transition: DiscreteSizeTransition, subviews: Subviews, cache: inout Cache
        ) -> (startPlan: SlotPlan, endPlan: SlotPlan, progress: CGFloat) {
            let key = TransitionCacheKey(transition: transition, surface: surface, items: items, localizationRevision: localizationRevision)
            let entry: (key: TransitionCacheKey, endpoints: EndpointMetrics, startPlan: SlotPlan, endPlan: SlotPlan)
            if let cached = cache.transition, cached.key == key, cached.startPlan.slots.count == subviews.count, cached.endPlan.slots.count == subviews.count {
                entry = cached
            } else {
                let endpoints = LibraryMediaCardGridLayout.endpointMetrics(for: transition, surface: surface)
                let startPlan = measurePlan(width: endpoints.startGridWidth, maxColumns: endpoints.startMaxColumns, subviews: subviews)
                let endPlan = measurePlan(width: endpoints.endGridWidth, maxColumns: endpoints.endMaxColumns, subviews: subviews)
                cache.steady = nil
                entry = (key, endpoints, startPlan, endPlan)
                cache.transition = entry
            }
            let progress = LibraryMediaCardGridLayout.transitionProgress(
                containerWidth: width, transition: transition, surface: surface,
                currentDockedSidebarVisible: isWorkbenchDockedSidebarVisible,
                startGridWidth: entry.endpoints.startGridWidth, endGridWidth: entry.endpoints.endGridWidth
            )
            return (entry.startPlan, entry.endPlan, progress)
        }
    }

    static func commandPanelGridWidth(windowWidth: CGFloat) -> CGFloat {
        let panelWidth = min(WorkbenchControlMetrics.redesignCommandPanelMaxWidth, max(0, windowWidth - WorkbenchControlMetrics.redesignCommandPanelViewportInset * 2))
        return max(0, panelWidth - WorkbenchControlMetrics.redesignSpacing5 * 2)
    }

    static func gridColumnCount(containerWidth: CGFloat, maxColumns: Int) -> Int {
        guard containerWidth > 0 else { return max(1, maxColumns) }
        return WorkbenchControlMetrics.mediaCardGridColumnCount(
            containerWidth: containerWidth,
            minimumItemWidth: WorkbenchControlMetrics.redesignLibraryRecentCardMinWidth,
            itemGap: WorkbenchControlMetrics.redesignLibraryRecentGridGap,
            maxColumns: maxColumns
        )
    }

    static func endpointMetrics(for transition: DiscreteSizeTransition, surface: LibraryMediaCardGridSurface) -> EndpointMetrics {
        let withSidebar = WorkbenchControlMetrics.redesignLibraryRecentGridMaxColumnsWithSidebar
        let withoutSidebar = WorkbenchControlMetrics.redesignLibraryRecentGridMaxColumnsWithoutSidebar
        switch surface {
        case .workbench:
            let startW = max(0, transition.startWindowWidth - (transition.startDockedSidebarVisible ? AppShellLayout.sidebarWidth : 0))
            let endW = max(0, transition.endWindowWidth - (transition.endDockedSidebarVisible ? AppShellLayout.sidebarWidth : 0))
            return EndpointMetrics(
                startGridWidth: WorkbenchControlMetrics.workbenchMediaCardGridWidth(viewportWidth: startW),
                endGridWidth: WorkbenchControlMetrics.workbenchMediaCardGridWidth(viewportWidth: endW),
                startMaxColumns: transition.startDockedSidebarVisible ? withSidebar : withoutSidebar,
                endMaxColumns: transition.endDockedSidebarVisible ? withSidebar : withoutSidebar
            )
        case .playbackOverlay:
            let inset = PlaybackSubtitleFocusMetrics.contentInset * 2
            return EndpointMetrics(startGridWidth: max(0, transition.startWindowWidth - inset), endGridWidth: max(0, transition.endWindowWidth - inset), startMaxColumns: withoutSidebar, endMaxColumns: withoutSidebar)
        case .commandPanel:
            return EndpointMetrics(startGridWidth: commandPanelGridWidth(windowWidth: transition.startWindowWidth), endGridWidth: commandPanelGridWidth(windowWidth: transition.endWindowWidth), startMaxColumns: withoutSidebar, endMaxColumns: withoutSidebar)
        }
    }

    static func transitionProgress(
        containerWidth: CGFloat, transition: DiscreteSizeTransition, surface: LibraryMediaCardGridSurface,
        currentDockedSidebarVisible: Bool, startGridWidth: CGFloat, endGridWidth: CGFloat
    ) -> CGFloat {
        if transition.kind == .windowZoom, surface == .workbench, abs(transition.endWindowWidth - transition.startWindowWidth) > 0.5 {
            let padding = WorkbenchControlMetrics.redesignWorkbenchMediaCardGridHorizontalPadding + WorkbenchControlMetrics.redesignWorkbenchMediaCardGridTrailingPadding
            let inferredWindowWidth = containerWidth + padding + (currentDockedSidebarVisible ? AppShellLayout.sidebarWidth : 0)
            return min(max((inferredWindowWidth - transition.startWindowWidth) / (transition.endWindowWidth - transition.startWindowWidth), 0), 1)
        }
        let delta = endGridWidth - startGridWidth
        guard abs(delta) > 0.5 else { return 1 }
        return min(max((containerWidth - startGridWidth) / delta, 0), 1)
    }

    static func resolveSlots(
        containerWidth: CGFloat, itemCount: Int,
        minimumItemWidth: CGFloat = WorkbenchControlMetrics.redesignLibraryRecentCardMinWidth,
        gap: CGFloat = WorkbenchControlMetrics.redesignLibraryRecentGridGap,
        maxColumns: Int = WorkbenchControlMetrics.redesignLibraryRecentGridMaxColumnsWithoutSidebar,
        itemHeight: (_ index: Int, _ cardWidth: CGFloat) -> CGFloat
    ) -> SlotPlan {
        let width = max(0, containerWidth)
        let columns = width > 0 ? WorkbenchControlMetrics.mediaCardGridColumnCount(containerWidth: width, minimumItemWidth: minimumItemWidth, itemGap: gap, maxColumns: maxColumns) : max(1, maxColumns)
        guard itemCount > 0 else { return SlotPlan(slots: [], totalSize: CGSize(width: width, height: 0), columnCount: columns) }
        let cardWidth = max(0, (width - CGFloat(max(0, columns - 1)) * gap) / CGFloat(max(1, columns)))
        var slots: [CGRect] = []; slots.reserveCapacity(itemCount)
        var y: CGFloat = 0
        for rowStart in stride(from: 0, to: itemCount, by: columns) {
            let rowEnd = min(rowStart + columns, itemCount)
            let rowHeight = (rowStart..<rowEnd).reduce(CGFloat(0)) { max($0, max(0, itemHeight($1, cardWidth))) }
            for (col, _) in (rowStart..<rowEnd).enumerated() {
                slots.append(CGRect(x: CGFloat(col) * (cardWidth + gap), y: y, width: cardWidth, height: rowHeight))
            }
            y += rowHeight + (rowEnd < itemCount ? gap : 0)
        }
        return SlotPlan(slots: slots, totalSize: CGSize(width: width, height: y), columnCount: columns)
    }

    static func interpolateSlots(startSlots: [CGRect], endSlots: [CGRect], progress: CGFloat) -> [CGRect] {
        let p = min(max(progress, 0), 1)
        return zip(startSlots, endSlots).map { s, e in
            CGRect(x: s.minX + (e.minX - s.minX) * p, y: s.minY + (e.minY - s.minY) * p, width: s.width + (e.width - s.width) * p, height: s.height + (e.height - s.height) * p)
        }
    }
}

struct LibraryOverviewGrid<Data: RandomAccessCollection, ItemContent: View>: View where Data.Element: Identifiable & Equatable {
    @Environment(\.interfaceLayerContext) private var layerContext
    @Environment(\.isWorkbenchSidebarVisible) private var isWorkbenchSidebarVisible
    @Environment(\.mediaCardGridContainerWidth) private var environmentContainerWidth
    @Environment(\.workbenchDiscreteSizeTransition) private var discreteSizeTransition
    @State private var activeCoverRowRange: ClosedRange<Int>?
    private let items: [Data.Element]
    private let content: (Data.Element) -> ItemContent

    init(items: Data, @ViewBuilder content: @escaping (Data.Element) -> ItemContent) {
        self.items = Array(items)
        self.content = content
    }

    private var gridSurface: LibraryMediaCardGridSurface {
        switch layerContext.layer {
        case .playbackOverlay: .playbackOverlay
        case .commandPanel: .commandPanel
        default: .workbench
        }
    }

    private var isWorkbenchDockedSidebarVisible: Bool { gridSurface == .workbench && isWorkbenchSidebarVisible }
    private var maxColumns: Int {
        isWorkbenchDockedSidebarVisible ? WorkbenchControlMetrics.redesignLibraryRecentGridMaxColumnsWithSidebar : WorkbenchControlMetrics.redesignLibraryRecentGridMaxColumnsWithoutSidebar
    }
    private var steadyColumnCount: Int { LibraryMediaCardGridLayout.gridColumnCount(containerWidth: environmentContainerWidth ?? 0, maxColumns: maxColumns) }
    private func initialPrewarmRowCount(for columns: Int) -> Int { max(1, (LibraryCoverImagePipeline.firstScreenPrewarmLimit + max(1, columns) - 1) / max(1, columns)) }
    private func isRowDecodeActive(_ row: Int, columns: Int) -> Bool { activeCoverRowRange?.contains(row) ?? (row < initialPrewarmRowCount(for: columns)) }

    private var activeEndpointColumns: (start: Int, end: Int) {
        guard let discreteSizeTransition else { let c = steadyColumnCount; return (c, c) }
        let e = LibraryMediaCardGridLayout.endpointMetrics(for: discreteSizeTransition, surface: gridSurface)
        return (LibraryMediaCardGridLayout.gridColumnCount(containerWidth: e.startGridWidth, maxColumns: e.startMaxColumns),
                LibraryMediaCardGridLayout.gridColumnCount(containerWidth: e.endGridWidth, maxColumns: e.endMaxColumns))
    }

    private func isItemCoverDecodeActive(at index: Int, columns: (start: Int, end: Int)) -> Bool {
        guard items.count > LibraryCoverImagePipeline.firstScreenPrewarmLimit else { return true }
        return isRowDecodeActive(index / columns.start, columns: columns.start)
            || (columns.end != columns.start && isRowDecodeActive(index / columns.end, columns: columns.end))
    }

    var body: some View {
        let endpointColumns = activeEndpointColumns
        let endCols = endpointColumns.end
        LibraryMediaCardGridLayout.ContentLayout(
            items: items,
            surface: gridSurface,
            isWorkbenchDockedSidebarVisible: isWorkbenchDockedSidebarVisible,
            fallbackContainerWidth: environmentContainerWidth,
            discreteTransition: discreteSizeTransition,
            localizationRevision: AppLocalizationRevisionStore.shared.revision
        ) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                content(item).environment(\.isLibraryCoverDecodeActive, isItemCoverDecodeActive(at: index, columns: endpointColumns))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if items.count > LibraryCoverImagePipeline.firstScreenPrewarmLimit {
                LibraryGridViewportObserver(
                    rowCount: (items.count + endCols - 1) / endCols,
                    initialRowCount: initialPrewarmRowCount(for: steadyColumnCount)
                ) { newRange in
                    if activeCoverRowRange != newRange { activeCoverRowRange = newRange }
                }
            }
        }
    }
}

struct LibraryGridViewportObserver: NSViewRepresentable {
    let rowCount: Int
    let initialRowCount: Int
    let onVisibleRowRangeChange: (ClosedRange<Int>) -> Void

    func makeNSView(context _: Context) -> ObserverView {
        let view = ObserverView()
        view.update(
            rowCount: rowCount,
            initialRowCount: initialRowCount,
            onVisibleRowRangeChange: onVisibleRowRangeChange
        )
        return view
    }

    func updateNSView(_ nsView: ObserverView, context _: Context) {
        nsView.update(
            rowCount: rowCount,
            initialRowCount: initialRowCount,
            onVisibleRowRangeChange: onVisibleRowRangeChange
        )
    }

    final class ObserverView: NSView {
        private var rowCount = 0
        private var initialRowCount = 1
        private var onVisibleRowRangeChange: ((ClosedRange<Int>) -> Void)?
        private weak var observedClipView: NSClipView?
        private var lastReportedRange: ClosedRange<Int>?

        override var isFlipped: Bool {
            true
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }

        deinit {
            NotificationCenter.default.removeObserver(self)
        }

        func update(
            rowCount: Int,
            initialRowCount: Int,
            onVisibleRowRangeChange: @escaping (ClosedRange<Int>) -> Void
        ) {
            self.rowCount = rowCount
            self.initialRowCount = max(1, initialRowCount)
            self.onVisibleRowRangeChange = onVisibleRowRangeChange
            bindScrollObservationIfNeeded()
            reportVisibleRowsIfNeeded()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            bindScrollObservationIfNeeded()
            guard window != nil, superview != nil else {
                return
            }
            reportVisibleRowsIfNeeded()
        }

        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            bindScrollObservationIfNeeded()
            guard window != nil, superview != nil else {
                return
            }
            reportVisibleRowsIfNeeded()
        }

        override func layout() {
            super.layout()
            bindScrollObservationIfNeeded()
            guard window != nil, superview != nil else {
                return
            }
            reportVisibleRowsIfNeeded()
        }

        private func bindScrollObservationIfNeeded() {
            let clipView = (window != nil && superview != nil) ? enclosingScrollView?.contentView : nil
            guard clipView !== observedClipView else {
                return
            }
            if let observedClipView {
                NotificationCenter.default.removeObserver(
                    self,
                    name: NSView.boundsDidChangeNotification,
                    object: observedClipView
                )
            }
            observedClipView = clipView
            if let clipView {
                clipView.postsBoundsChangedNotifications = true
                NotificationCenter.default.addObserver(
                    self,
                    selector: #selector(clipViewBoundsDidChange(_:)),
                    name: NSView.boundsDidChangeNotification,
                    object: clipView
                )
            }
        }

        @objc
        private func clipViewBoundsDidChange(_ notification: Notification) {
            reportVisibleRowsIfNeeded(synchronously: true)
        }

        static func clampedRowIndex(
            _ rawIndex: CGFloat,
            maxRowIndex: Int
        ) -> Int? {
            guard rawIndex.isFinite, maxRowIndex >= 0 else {
                return nil
            }
            let clamped = min(max(0, rawIndex), CGFloat(maxRowIndex))
            return Int(clamped)
        }

        private func reportVisibleRowsIfNeeded(synchronously: Bool = false) {
            guard
                superview != nil,
                window != nil,
                observedClipView != nil,
                rowCount > 0,
                bounds.height.isFinite,
                bounds.height >= 1
            else {
                return
            }
            let visible = visibleRect
            guard
                visible.minY.isFinite,
                visible.maxY.isFinite,
                visible.height.isFinite,
                visible.height >= 1
            else {
                return
            }
            let rowHeight = bounds.height / CGFloat(max(1, rowCount))
            guard rowHeight.isFinite, rowHeight >= 1 else {
                return
            }
            let maxRowIndex = rowCount - 1
            let range: ClosedRange<Int>
            if visible.minY <= 1 {
                guard
                    let bottomVisibleRow = Self.clampedRowIndex(
                        ceil(visible.maxY / rowHeight) - 1,
                        maxRowIndex: maxRowIndex
                    )
                else {
                    return
                }
                let lastVisible = min(
                    maxRowIndex,
                    max(
                        initialRowCount - 1,
                        bottomVisibleRow
                    )
                )
                range = 0...max(0, lastVisible)
            } else {
                guard
                    let firstRow = Self.clampedRowIndex(
                        floor(visible.minY / rowHeight) - 1,
                        maxRowIndex: maxRowIndex
                    ),
                    let lastRow = Self.clampedRowIndex(
                        ceil(visible.maxY / rowHeight) + 1,
                        maxRowIndex: maxRowIndex
                    )
                else {
                    return
                }
                range = firstRow...max(firstRow, lastRow)
            }
            guard range != lastReportedRange else {
                return
            }
            lastReportedRange = range
            if synchronously {
                onVisibleRowRangeChange?(range)
            } else {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.lastReportedRange == range else {
                        return
                    }
                    self.onVisibleRowRangeChange?(range)
                }
            }
        }
    }
}

struct LibraryDefaultCoverPlaceholderView: View {
    @Environment(\.hidesCoverPlaceholderIcon) private var hidesCoverPlaceholderIcon
    let icon: AppCoverPlaceholderIcon

    var body: some View {
        ZStack {
            Rectangle()
                .fill(WorkbenchRedesignColors.libraryCoverPlaceholderBg)

            if !hidesCoverPlaceholderIcon {
                AppCoverPlaceholderIconView(icon: icon)
            }
        }
    }
}

struct LibraryCoverFrame<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        LibraryCoverAspectLayout(aspectRatio: WorkbenchControlMetrics.redesignLibraryCoverAspectRatio) {
            content
        }
        .clipShape(RoundedRectangle(cornerRadius: WorkbenchControlMetrics.redesignLibraryCoverRadius, style: .continuous))
    }
}

struct LibraryCoverAspectLayout: Layout {
    let aspectRatio: CGFloat

    static func resolvedSize(
        proposal: ProposedViewSize,
        aspectRatio: CGFloat = WorkbenchControlMetrics.redesignLibraryCoverAspectRatio,
        fallbackWidth: () -> CGFloat = { 0 }
    ) -> CGSize {
        let ratio = aspectRatio > 0 ? aspectRatio : (16.0 / 9.0)
        let width = proposal.width.map { $0.isFinite ? max(0, $0) : 0 } ?? max(0, fallbackWidth())
        return CGSize(width: width, height: width / ratio)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        Self.resolvedSize(proposal: proposal, aspectRatio: aspectRatio) {
            subviews.first?.sizeThatFits(.unspecified).width ?? 0
        }
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        let prop = ProposedViewSize(bounds.size)
        subviews.forEach { $0.place(at: bounds.origin, anchor: .topLeading, proposal: prop) }
    }
}

struct LibraryCoverChooser<Content: View>: View {
    let title: String
    let icon: AppIcon
    let isEnabled: Bool
    var accessibilityNodeID: String? = nil
    let action: () -> Void
    private let content: Content

    @State private var isHovered = false

    init(
        title: String,
        icon: AppIcon,
        isEnabled: Bool,
        accessibilityNodeID: String? = nil,
        action: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.icon = icon
        self.isEnabled = isEnabled
        self.accessibilityNodeID = accessibilityNodeID
        self.action = action
        self.content = content()
    }

    var body: some View {
        Button(action: action) {
            LibraryCoverFrame {
                ZStack {
                    content
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if isHovered && isEnabled {
                        WorkbenchRedesignColors.libraryCoverEditOverlay

                        VStack(spacing: WorkbenchControlMetrics.redesignSpacing2) {
                            AppIconImage(
                                icon,
                                size: WorkbenchControlMetrics.redesignLibraryCoverEditOverlayIconSize
                            )

                            Text(title)
                                .font(.system(
                                    size: WorkbenchControlMetrics.redesignFontSizeControl,
                                    weight: WorkbenchControlMetrics.redesignFontWeightControl
                                ))
                        }
                        .foregroundStyle(WorkbenchRedesignColors.libraryCoverEditOverlayContent)
                    }
                }
            }
            .workbenchControlAccessibility(
                nodeID: accessibilityNodeID,
                isEnabled: isEnabled,
                cornerRadius: WorkbenchControlMetrics.redesignLibraryCoverRadius,
                onActivate: {
                    action()
                    return true
                }
            )
        }
        .buttonStyle(StaticButtonStyle())
        .focusable(false)
        .disabled(!isEnabled)
        .onPointerHover { isHovered = $0 && isEnabled }
        .onChange(of: isEnabled) { enabled in
            if !enabled {
                isHovered = false
            }
        }
        .accessibilityLabel(title)
    }
}

struct LibraryCoverImageFillLayout: Equatable {
    enum VerticalAlignment { case top, center }
    let renderedSize, offset: CGSize

    static func resolve(sourceSize: CGSize, containerSize: CGSize, verticalAlignment: VerticalAlignment = .top) -> LibraryCoverImageFillLayout {
        guard sourceSize.width > 0, sourceSize.height > 0, containerSize.width > 0, containerSize.height > 0 else {
            return LibraryCoverImageFillLayout(renderedSize: .zero, offset: .zero)
        }
        let scale = max(containerSize.width / sourceSize.width, containerSize.height / sourceSize.height)
        let renderedSize = CGSize(width: sourceSize.width * scale, height: sourceSize.height * scale)
        return LibraryCoverImageFillLayout(
            renderedSize: renderedSize,
            offset: CGSize(
                width: (containerSize.width - renderedSize.width) / 2,
                height: verticalAlignment == .center ? (containerSize.height - renderedSize.height) / 2 : 0
            )
        )
    }
}

struct LibraryCoverFillImage: View {
    let image: CGImage
    var verticalAlignment: LibraryCoverImageFillLayout.VerticalAlignment = .top

    var body: some View {
        LibraryCoverFillImageLayout(sourceSize: CGSize(width: image.width, height: image.height), verticalAlignment: verticalAlignment) {
            Image(decorative: image, scale: 1).resizable()
        }
        .clipped()
    }
}

private struct LibraryCoverFillImageLayout: Layout {
    let sourceSize: CGSize
    let verticalAlignment: LibraryCoverImageFillLayout.VerticalAlignment

    func sizeThatFits(proposal: ProposedViewSize, subviews _: Subviews, cache _: inout ()) -> CGSize {
        CGSize(width: proposal.width.flatMap { $0.isFinite ? max(0, $0) : nil } ?? 0, height: proposal.height.flatMap { $0.isFinite ? max(0, $0) : nil } ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        let layout = LibraryCoverImageFillLayout.resolve(sourceSize: sourceSize, containerSize: bounds.size, verticalAlignment: verticalAlignment)
        let origin = CGPoint(x: bounds.minX + layout.offset.width, y: bounds.minY + layout.offset.height)
        let prop = ProposedViewSize(layout.renderedSize)
        subviews.forEach { $0.place(at: origin, anchor: .topLeading, proposal: prop) }
    }
}

struct LibraryMediaCardTitleSlot: View {
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.system(size: WorkbenchControlMetrics.redesignFontSizeLibraryTitle, weight: .semibold))
                .foregroundStyle(WorkbenchRedesignColors.textPrimary)
                .lineLimit(2)
                .truncationMode(.tail)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .allowsHitTesting(false)
            Spacer(minLength: 0)
        }
    }
}

struct LibraryOverviewCardContent<Cover: View>: View {
    let title: String
    let description: String?
    private let cover: Cover

    init(
        title: String,
        description: String? = nil,
        @ViewBuilder cover: () -> Cover
    ) {
        self.title = title
        self.description = description
        self.cover = cover()
    }

    var body: some View {
        VStack(
            alignment: .leading,
            spacing: WorkbenchControlMetrics.redesignSpacing2
        ) {
            cover

            LibraryMediaCardTitleSlot(title: title)

            if let description {
                Text(description.isEmpty ? "\u{00A0}" : description)
                    .font(.system(
                        size: WorkbenchControlMetrics.redesignFontSizeLibraryMeta,
                        weight: .regular
                    ))
                    .foregroundStyle(WorkbenchRedesignColors.textMuted)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .allowsHitTesting(false)
            }
        }
    }
}

struct LibraryOverviewCardSurface<Content: View>: View {
    @Environment(\.interfaceLayerContext) private var layerContext
    @Environment(\.workbenchDiscreteSizeTransition) private var discreteSizeTransition
    var isSelected = false
    var isHovered = false
    var isEnabled = true
    var animatesHover = true
    var accessibilityNodeID: String? = nil
    let action: () -> Void
    var onAccessibilityActivate: (() -> Void)? = nil
    private let content: Content

    init(
        isSelected: Bool = false,
        isHovered: Bool = false,
        isEnabled: Bool = true,
        animatesHover: Bool = true,
        accessibilityNodeID: String? = nil,
        action: @escaping () -> Void,
        onAccessibilityActivate: (() -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.isSelected = isSelected
        self.isHovered = isHovered
        self.isEnabled = isEnabled
        self.animatesHover = animatesHover
        self.accessibilityNodeID = accessibilityNodeID
        self.action = action
        self.onAccessibilityActivate = onAccessibilityActivate
        self.content = content()
    }

    private var backgroundFill: Color {
        guard isEnabled else {
            return .clear
        }
        if isSelected {
            return WorkbenchRedesignColors.libraryMediaCardSelectedBg
        }
        if isHovered {
            return WorkbenchRedesignColors.libraryMediaCardHoverBg
        }
        if discreteSizeTransition != nil, layerContext.layer == .workbenchPage {
            return WorkbenchRedesignColors.bgSurface
        }
        return .clear
    }

    private var hoverAnimation: Animation? {
        guard animatesHover else {
            return nil
        }
        return .easeOut(
            duration: WorkbenchControlMetrics.redesignLibraryCoverHoverDuration
        )
    }

    var body: some View {
        content
            .padding(WorkbenchControlMetrics.redesignLibraryMediaCardHoverPadding)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background {
                ZStack {
                    RoundedRectangle(
                        cornerRadius: WorkbenchControlMetrics.redesignLibraryMediaCardHoverRadius,
                        style: .continuous
                    )
                    .fill(backgroundFill)

                    if isEnabled {
                        Button(action: action) { Color.clear.contentShape(Rectangle()) }
                            .buttonStyle(StaticButtonStyle())
                            .focusable(false)
                    }
                }
            }
            // The card answers the pointer over its whole rectangle, corners
            // included, so the press, the hand and Hover share one area. The
            // rounded background is appearance only and does not narrow it.
            .contentShape(Rectangle())
            .cueSeekerInteractiveControl()
            .opacity(isEnabled ? 1 : 0.55)
            .animation(nil, value: isSelected)
            .animation(hoverAnimation, value: isHovered)
            .workbenchControlAccessibility(
                nodeID: accessibilityNodeID,
                isEnabled: isEnabled,
                cornerRadius: WorkbenchControlMetrics.redesignLibraryMediaCardHoverRadius,
                onActivate: {
                    guard isEnabled else { return false }
                    if let onAccessibilityActivate { onAccessibilityActivate() } else { action() }
                    return true
                }
            )
    }
}

private struct WorkbenchMediaAccessibilitySelectHandlerKey: EnvironmentKey {
    static let defaultValue: ((String) -> Void)? = nil
}

extension EnvironmentValues {
    var workbenchMediaAccessibilitySelectHandler: ((String) -> Void)? {
        get { self[WorkbenchMediaAccessibilitySelectHandlerKey.self] }
        set { self[WorkbenchMediaAccessibilitySelectHandlerKey.self] = newValue }
    }
}

private struct WorkbenchMediaGridAccessibilityModifier: ViewModifier {
    let rangeID: String
    let highlight: CardHighlightModel
    let orderedCardIDs: [String]
    let availableCardIDs: Set<String>
    let sectionItemCounts: [Int]?

    @Environment(\.workbenchAccessibility) private var workbenchAccessibility
    @Environment(\.resolvedWorkbenchAccessibilityScope) private var scope
    @Environment(\.isWorkbenchSidebarVisible) private var isWorkbenchSidebarVisible
    @Environment(\.mediaCardGridContainerWidth) private var containerWidth
    @Environment(\.workbenchMediaAccessibilitySelectHandler) private var mediaSelectHandler

    func body(content: Content) -> some View {
        let isWorkbench = scope == .workbench && !highlight.keepsCurrentWhenPointerLeaves
        let _ = isWorkbench ? highlight.syncSelectedDuringRender(workbenchAccessibility?.focusedWorkbenchSelectedCardID) : ()
        let maxColumns = isWorkbench && isWorkbenchSidebarVisible
            ? WorkbenchControlMetrics.redesignLibraryRecentGridMaxColumnsWithSidebar
            : WorkbenchControlMetrics.redesignLibraryRecentGridMaxColumnsWithoutSidebar
        let columnCount = LibraryMediaCardGridLayout.gridColumnCount(
            containerWidth: containerWidth ?? 0,
            maxColumns: maxColumns
        )
        let descriptor = WorkbenchMediaGridDescriptor(
            orderedCardIDs: orderedCardIDs,
            availableCardIDs: availableCardIDs,
            columnCount: columnCount,
            sectionItemCounts: sectionItemCounts
        )
        let source: AccessibilityRangeSource = scope != nil ? .grid(descriptor) : .slots([])

        content.workbenchAccessibilityFocusRange(
            id: rangeID,
            source: source,
            onFocusChange: { nodeID in
                guard let nodeID,
                      let cardID = descriptor.selectedCardID(for: nodeID)
                else {
                    return
                }
                PointerHoverScrollState.shared.noteSelectionMovedByKeyboardOrController()
                mediaSelectHandler?(cardID)
            },
            revealItemID: AccessibilityNodeID.workbenchMediaCardID(from:)
        )
    }
}

extension View {
    func workbenchMediaGridAccessibility(
        rangeID: String,
        highlight: CardHighlightModel,
        orderedCardIDs: [String],
        availableCardIDs: Set<String>? = nil,
        sectionItemCounts: [Int]? = nil
    ) -> some View {
        modifier(WorkbenchMediaGridAccessibilityModifier(
            rangeID: rangeID, highlight: highlight, orderedCardIDs: orderedCardIDs,
            availableCardIDs: availableCardIDs ?? Set(orderedCardIDs), sectionItemCounts: sectionItemCounts
        ))
    }

    func libraryItemFrameReporter(id: String, in coordinateSpace: String?) -> some View {
        background {
            if let coordinateSpace {
                GeometryReader { proxy in
                    Color.clear.preference(key: LibraryItemFramePreferenceKey.self, value: [id: proxy.frame(in: .named(coordinateSpace))])
                }
            }
        }
    }

    func workbenchMediaCardGridHost() -> some View {
        modifier(WorkbenchMediaCardGridHostModifier())
    }
}

private struct WorkbenchMediaCardGridHostModifier: ViewModifier {
    @Environment(\.workbenchMediaGridViewportWidth) private var viewportWidth
    @Environment(\.mediaCardGridContainerWidth) private var environmentContainerWidth

    func body(content: Content) -> some View {
        if let viewportWidth, environmentContainerWidth == nil {
            content
                .workbenchMediaCardGridInlinePadding()
                .environment(
                    \.mediaCardGridContainerWidth,
                    WorkbenchControlMetrics.workbenchMediaCardGridWidth(
                        viewportWidth: viewportWidth
                    )
                )
        } else {
            content
        }
    }
}
