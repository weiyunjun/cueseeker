import AppKit
import CoreGraphics
import QuartzCore
import SwiftUI

private struct IsWorkbenchSidebarVisibleKey: EnvironmentKey {
    static let defaultValue = false
}

private struct MediaCardGridContainerWidthKey: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}

private struct WorkbenchDiscreteSizeTransitionKey: EnvironmentKey {
    static let defaultValue: DiscreteSizeTransition? = nil
}

private struct IsSizeTransitionFrozenKey: EnvironmentKey {
    static let defaultValue = false
}

private struct TransitionLockedWrappingWidthKey: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}

private struct IsLibraryCoverDecodeActiveKey: EnvironmentKey {
    static let defaultValue = true
}

private struct HidesCoverPlaceholderIconKey: EnvironmentKey {
    static let defaultValue = false
}

private struct LibraryCoverCornerRadiusKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

private struct MediaCardTransitionLockedTitleWidthKey: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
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

    var workbenchDiscreteSizeTransition: DiscreteSizeTransition? {
        get { self[WorkbenchDiscreteSizeTransitionKey.self] }
        set { self[WorkbenchDiscreteSizeTransitionKey.self] = newValue }
    }

    var isSizeTransitionFrozen: Bool {
        get { self[IsSizeTransitionFrozenKey.self] }
        set { self[IsSizeTransitionFrozenKey.self] = newValue }
    }

    var transitionLockedWrappingWidth: CGFloat? {
        get { self[TransitionLockedWrappingWidthKey.self] }
        set { self[TransitionLockedWrappingWidthKey.self] = newValue }
    }

    var isLibraryCoverDecodeActive: Bool {
        get { self[IsLibraryCoverDecodeActiveKey.self] }
        set { self[IsLibraryCoverDecodeActiveKey.self] = newValue }
    }

    var hidesCoverPlaceholderIcon: Bool {
        get { self[HidesCoverPlaceholderIconKey.self] }
        set { self[HidesCoverPlaceholderIconKey.self] = newValue }
    }

    var libraryCoverCornerRadius: CGFloat {
        get { self[LibraryCoverCornerRadiusKey.self] }
        set { self[LibraryCoverCornerRadiusKey.self] = newValue }
    }

    var mediaCardTransitionLockedTitleWidth: CGFloat? {
        get { self[MediaCardTransitionLockedTitleWidthKey.self] }
        set { self[MediaCardTransitionLockedTitleWidthKey.self] = newValue }
    }
}

struct WorkbenchOverviewActionBarLayout: Layout {
    var transitionEndWidth: CGFloat? = nil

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
        let liveSize = Self.resolve(
            availableWidth: proposal.width ?? .infinity,
            buttonWidths: buttonWidths,
            statusSize: statusSize
        ).totalSize
        guard let transitionEndWidth else {
            return liveSize
        }
        let endHeight = Self.resolve(
            availableWidth: transitionEndWidth,
            buttonWidths: buttonWidths,
            statusSize: statusSize
        ).totalSize.height
        return CGSize(width: liveSize.width, height: endHeight)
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
    @Environment(\.workbenchDiscreteSizeTransition) private var discreteSizeTransition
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
            if let emptySearchMessage {
                GeometryReader { geometry in
                    let emptyMinHeight = max(
                        0,
                        geometry.size.height
                            - WorkbenchControlMetrics.redesignWorkbenchPageTopPadding
                            - WorkbenchControlMetrics.redesignWorkbenchPageBottomPadding
                            - WorkbenchControlMetrics.redesignHeight
                            - WorkbenchControlMetrics.redesignSpacing4
                    )
                    scrollBody(
                        sortTitle: sortMenu.sortTitle,
                        isSortMenuOpen: sortMenu.isSortMenuOpen,
                        sortButtonAnchor: sortMenu.sortButtonAnchor,
                        toggleSortMenu: sortMenu.toggleSortMenu,
                        emptyMessage: emptySearchMessage,
                        emptyMinHeight: emptyMinHeight
                    )
                }
            } else {
                scrollBody(
                    sortTitle: sortMenu.sortTitle,
                    isSortMenuOpen: sortMenu.isSortMenuOpen,
                    sortButtonAnchor: sortMenu.sortButtonAnchor,
                    toggleSortMenu: sortMenu.toggleSortMenu,
                    emptyMessage: nil,
                    emptyMinHeight: 0
                )
            }
        }
    }

    private func scrollBody(
        sortTitle: String,
        isSortMenuOpen: Bool,
        sortButtonAnchor: MenuAnchorHandle,
        toggleSortMenu: @escaping () -> Void,
        emptyMessage: String?,
        emptyMinHeight: CGFloat
    ) -> some View {
        WorkbenchScrollView {
            VStack(
                alignment: .leading,
                spacing: WorkbenchControlMetrics.redesignSpacing4
            ) {
                WorkbenchOverviewActionBarLayout(
                    transitionEndWidth: discreteSizeTransition?.regionEndpoints(for: .workbenchContent).endWidth
                ) {
                    WorkbenchSearchField(
                        placeholder: searchPlaceholder,
                        text: $searchText,
                        autofocus: false
                    )

                    WorkbenchButton(
                        title: sortTitle,
                        icon: .funnelSimple,
                        isOpen: isSortMenuOpen,
                        accessibilityNodeID: AccessibilityNodeID.workbenchToolbarSort,
                        action: toggleSortMenu
                    )
                    .background(MenuAnchorProbe(handle: sortButtonAnchor))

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

                if let emptyMessage {
                    WorkbenchEmptyHint(
                        icon: .searchNoResults,
                        message: emptyMessage
                    )
                    .frame(minHeight: emptyMinHeight)
                    .workbenchPageInlinePadding()
                } else {
                    content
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
                minWidth: AppShellLayout.pageContentMinimumWidth,
                maxWidth: .infinity,
                alignment: .topLeading
            )
        }
    }
}

enum LibraryMediaCardGridSurface: Equatable {
    case workbench, playbackOverlay, commandPanel
}

private struct LibraryGridItemIndexLayoutKey: LayoutValueKey {
    static let defaultValue: Int = -1
}

@MainActor
private enum MediaCardTitleWidthEstimator {
    private static let font = NSFont.systemFont(
        ofSize: WorkbenchControlMetrics.redesignFontSizeLibraryTitle,
        weight: .semibold
    )
    private static let attributes: [NSAttributedString.Key: Any] = [.font: font]
    private static var singleLineWidths: [String: CGFloat] = [:]
    static let singleLineHeightDelta: CGFloat = ceil(font.ascender - font.descender + font.leading)

    enum LineClassification {
        case singleLine
        case twoLines
        case boundary
    }

    static func classify(_ title: String, availableWidth: CGFloat) -> LineClassification {
        guard availableWidth > 0 else { return .singleLine }
        if title.contains("\n") { return .boundary }
        let width: CGFloat
        if let cached = singleLineWidths[title] {
            width = cached
        } else {
            if singleLineWidths.count > 4_096 {
                singleLineWidths.removeAll(keepingCapacity: true)
            }
            let measured = ceil((title as NSString).size(withAttributes: attributes).width)
            singleLineWidths[title] = measured
            width = measured
        }
        if width <= availableWidth - 4 { return .singleLine }
        if width >= availableWidth + 4 { return .twoLines }
        return .boundary
    }

    static func estimatedIsTwoLine(_ title: String, availableWidth: CGFloat) -> Bool {
        guard availableWidth > 0 else { return false }
        if title.contains("\n") { return true }
        let width = singleLineWidths[title] ?? {
            let measured = ceil((title as NSString).size(withAttributes: attributes).width)
            singleLineWidths[title] = measured
            return measured
        }()
        return width > availableWidth
    }
}

enum LibraryMediaCardGridLayout {
    struct SlotPlan: Equatable {
        let slots: [CGRect]
        let totalSize: CGSize
        let columnCount: Int
    }

    fileprivate struct WeakWindowRef: Equatable {
        weak var window: NSWindow?

        static func == (lhs: WeakWindowRef, rhs: WeakWindowRef) -> Bool {
            lhs.window === rhs.window
        }
    }

    fileprivate struct ContentLayout<Item: Equatable>: Layout, Equatable {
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
            var transition: (key: TransitionCacheKey, endpoints: DiscreteSizeTransition.RegionEndpoints, startPlan: SlotPlan, endPlan: SlotPlan)?
        }

        let items: [Item]
        let itemTitles: [String]?
        let surface: LibraryMediaCardGridSurface
        let isWorkbenchDockedSidebarVisible: Bool
        let fallbackContainerWidth: CGFloat?
        let discreteTransition: DiscreteSizeTransition?
        let windowRef: WeakWindowRef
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
            let start = DebugInteractionLatencyProbe.now()
            let slots: [CGRect]
            if let discreteTransition {
                let state = resolvedTransitionState(width: bounds.width, transition: discreteTransition, subviews: subviews, cache: &cache)
                slots = LibraryMediaCardGridLayout.interpolateSlots(startSlots: state.startPlan.slots, endSlots: state.endPlan.slots, progress: state.progress)
            } else {
                slots = resolvedSteadyPlan(width: bounds.width, subviews: subviews, cache: &cache).slots
            }
            for (fallbackIndex, subview) in subviews.enumerated() {
                let tagged = subview[LibraryGridItemIndexLayoutKey.self]
                let itemIndex = tagged >= 0 ? tagged : fallbackIndex
                guard itemIndex >= 0, itemIndex < slots.count else { continue }
                let slot = slots[itemIndex]
                subview.place(at: CGPoint(x: bounds.minX + slot.minX, y: bounds.minY + slot.minY), anchor: .topLeading, proposal: ProposedViewSize(slot.size))
            }
            DebugInteractionLatencyProbe.recordCardGridPass(subviewCount: subviews.count, isMeasure: false, durationNs: DebugInteractionLatencyProbe.now() &- start)
        }

        private func measurePlan(width: CGFloat, maxColumns: Int, subviews: Subviews) -> SlotPlan {
            let start = DebugInteractionLatencyProbe.now()
            let itemCount = items.count
            guard itemCount > 0, !subviews.isEmpty else {
                let emptyPlan = LibraryMediaCardGridLayout.resolveSlots(containerWidth: width, itemCount: 0, maxColumns: maxColumns) { _, _ in 0 }
                DebugInteractionLatencyProbe.recordCardGridPass(subviewCount: subviews.count, isMeasure: true, durationNs: DebugInteractionLatencyProbe.now() &- start)
                return emptyPlan
            }

            var subviewByIndex: [Int: LayoutSubview] = [:]
            subviewByIndex.reserveCapacity(subviews.count)
            for (fallbackIndex, subview) in subviews.enumerated() {
                let tagged = subview[LibraryGridItemIndexLayoutKey.self]
                subviewByIndex[tagged >= 0 ? tagged : fallbackIndex] = subview
            }

            let plan: SlotPlan
            if let itemTitles, itemTitles.count == itemCount {
                let columns = LibraryMediaCardGridLayout.gridColumnCount(containerWidth: width, maxColumns: maxColumns)
                let gap = WorkbenchControlMetrics.redesignLibraryRecentGridGap
                let cardWidth = max(0, (max(0, width) - CGFloat(max(0, columns - 1)) * gap) / CGFloat(max(1, columns)))
                let titleWidth = max(0, cardWidth - WorkbenchControlMetrics.redesignLibraryMediaCardHoverPadding * 2)
                let proposal = ProposedViewSize(width: cardWidth, height: nil)

                var singleLineSampleHeight: CGFloat?
                var twoLineSampleHeight: CGFloat?
                var boundaryHeights: [Int: CGFloat] = [:]

                for (idx, subview) in subviewByIndex where idx >= 0 && idx < itemCount {
                    switch MainActor.assumeIsolated({ MediaCardTitleWidthEstimator.classify(itemTitles[idx], availableWidth: titleWidth) }) {
                    case .singleLine:
                        if singleLineSampleHeight == nil {
                            singleLineSampleHeight = subview.sizeThatFits(proposal).height
                        }
                    case .twoLines:
                        if twoLineSampleHeight == nil {
                            twoLineSampleHeight = subview.sizeThatFits(proposal).height
                        }
                    case .boundary:
                        boundaryHeights[idx] = subview.sizeThatFits(proposal).height
                    }
                }

                if singleLineSampleHeight == nil, twoLineSampleHeight == nil, let first = subviewByIndex.values.first {
                    let h = first.sizeThatFits(proposal).height
                    singleLineSampleHeight = h
                }
                let lineDelta = MainActor.assumeIsolated { MediaCardTitleWidthEstimator.singleLineHeightDelta }
                let resolvedSingleHeight = singleLineSampleHeight ?? max(0, (twoLineSampleHeight ?? 0) - lineDelta)
                let resolvedTwoHeight = twoLineSampleHeight ?? (resolvedSingleHeight + lineDelta)

                plan = LibraryMediaCardGridLayout.resolveSlots(containerWidth: width, itemCount: itemCount, maxColumns: maxColumns) { index, _ in
                    if let exact = boundaryHeights[index] {
                        return exact
                    }
                    let isTwoLine = MainActor.assumeIsolated {
                        MediaCardTitleWidthEstimator.estimatedIsTwoLine(itemTitles[index], availableWidth: titleWidth)
                    }
                    return isTwoLine ? resolvedTwoHeight : resolvedSingleHeight
                }
            } else {
                let fallbackHeight = subviews[0].sizeThatFits(
                    ProposedViewSize(
                        width: max(0, (max(0, width) - CGFloat(max(0, LibraryMediaCardGridLayout.gridColumnCount(containerWidth: width, maxColumns: maxColumns) - 1)) * WorkbenchControlMetrics.redesignLibraryRecentGridGap) / CGFloat(max(1, LibraryMediaCardGridLayout.gridColumnCount(containerWidth: width, maxColumns: maxColumns)))),
                        height: nil
                    )
                ).height
                plan = LibraryMediaCardGridLayout.resolveSlots(containerWidth: width, itemCount: itemCount, maxColumns: maxColumns) { index, cardWidth in
                    subviewByIndex[index]?.sizeThatFits(ProposedViewSize(width: cardWidth, height: nil)).height ?? fallbackHeight
                }
            }

            DebugInteractionLatencyProbe.recordCardGridPass(subviewCount: subviews.count, isMeasure: true, durationNs: DebugInteractionLatencyProbe.now() &- start)
            return plan
        }

        private func resolvedSteadyPlan(width: CGFloat, subviews: Subviews, cache: inout Cache) -> SlotPlan {
            cache.transition = nil
            let key = SteadyCacheKey(width: width, maxColumns: steadyMaxColumns, items: items, localizationRevision: localizationRevision)
            if let steady = cache.steady, steady.key == key, steady.plan.slots.count == items.count, (!subviews.isEmpty || items.isEmpty) {
                return steady.plan
            }
            let measured = measurePlan(width: width, maxColumns: steadyMaxColumns, subviews: subviews)
            if !subviews.isEmpty || items.isEmpty {
                cache.steady = (key, measured)
            }
            return measured
        }

        private func resolvedTransitionState(
            width: CGFloat, transition: DiscreteSizeTransition, subviews: Subviews, cache: inout Cache
        ) -> (startPlan: SlotPlan, endPlan: SlotPlan, progress: CGFloat) {
            let key = TransitionCacheKey(transition: transition, surface: surface, items: items, localizationRevision: localizationRevision)
            let entry: (key: TransitionCacheKey, endpoints: DiscreteSizeTransition.RegionEndpoints, startPlan: SlotPlan, endPlan: SlotPlan)
            if let cached = cache.transition, cached.key == key, cached.startPlan.slots.count == items.count, cached.endPlan.slots.count == items.count, (!subviews.isEmpty || items.isEmpty) {
                entry = cached
            } else {
                let endpoints = transition.regionEndpoints(for: LibraryMediaCardGridLayout.region(for: surface))
                let startPlan = measurePlan(width: endpoints.startWidth, maxColumns: endpoints.startMaxColumns, subviews: subviews)
                let endPlan = measurePlan(width: endpoints.endWidth, maxColumns: endpoints.endMaxColumns, subviews: subviews)
                cache.steady = nil
                entry = (key, endpoints, startPlan, endPlan)
                if !subviews.isEmpty || items.isEmpty {
                    cache.transition = entry
                }
            }
            let progress = LibraryMediaCardGridLayout.transitionProgress(
                containerWidth: width,
                windowSize: entry.endpoints.hasEqualWidth ? windowRef.window?.frame.size : nil,
                transition: transition,
                startGridWidth: entry.endpoints.startWidth,
                endGridWidth: entry.endpoints.endWidth
            )
            return (entry.startPlan, entry.endPlan, progress)
        }
    }

    static func region(for surface: LibraryMediaCardGridSurface) -> DiscreteSizeTransition.Region {
        switch surface {
        case .workbench: return .workbenchMediaCardGrid
        case .playbackOverlay: return .playbackOverlayMediaCardGrid
        case .commandPanel: return .commandPanelContent
        }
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

    static func transitionProgress(
        containerWidth: CGFloat,
        windowSize: CGSize? = nil,
        transition: DiscreteSizeTransition,
        startGridWidth: CGFloat,
        endGridWidth: CGFloat
    ) -> CGFloat {
        let delta = endGridWidth - startGridWidth
        guard abs(delta) > 0.5 else {
            return windowSize.map { transition.progress(for: $0) } ?? 1
        }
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

struct LibraryGridViewportBand: Equatable {
    let minY: CGFloat
    let maxY: CGFloat
}

struct LibraryOverviewGrid<Data: RandomAccessCollection, ItemContent: View>: View where Data.Element: Identifiable & Equatable {
    private static var rowWindowingItemThreshold: Int { 64 }

    @Environment(\.interfaceLayers) private var interfaceLayers
    @Environment(\.interfaceLayerContext) private var layerContext
    @Environment(\.isWorkbenchSidebarVisible) private var isWorkbenchSidebarVisible
    @Environment(\.mediaCardGridContainerWidth) private var environmentContainerWidth
    @Environment(\.workbenchDiscreteSizeTransition) private var discreteSizeTransition
    @Environment(\.libraryCardContextMenuAnchorOwner) private var anchorMenuOwnerID
    @State private var viewportBand: LibraryGridViewportBand?
    private let items: [Data.Element]
    private let allowsRowWindowing: Bool
    private let pinnedCardID: String?
    private let itemTitles: [String]?
    private let content: (Data.Element) -> ItemContent

    private struct IndexedItem {
        let index: Int
        let element: Data.Element
    }

    init(
        items: Data,
        allowsRowWindowing: Bool = true,
        pinnedCardID: String? = nil,
        itemTitle: ((Data.Element) -> String)? = nil,
        @ViewBuilder content: @escaping (Data.Element) -> ItemContent
    ) {
        let resolvedItems = Array(items)
        self.items = resolvedItems
        self.allowsRowWindowing = allowsRowWindowing
        self.pinnedCardID = pinnedCardID
        self.itemTitles = itemTitle.map { resolvedItems.map($0) }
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
    private var resolvedSteadyWidth: CGFloat {
        if let environmentContainerWidth {
            return environmentContainerWidth
        }
        if let windowWidth = interfaceLayers?.window?.frame.width {
            return WorkbenchControlMetrics.workbenchMediaCardGridWidth(
                viewportWidth: max(0, windowWidth - (isWorkbenchDockedSidebarVisible ? AppShellLayout.sidebarWidth : 0))
            )
        }
        return 0
    }
    private var steadyColumnCount: Int {
        LibraryMediaCardGridLayout.gridColumnCount(containerWidth: resolvedSteadyWidth, maxColumns: maxColumns)
    }
    private func initialPrewarmRowCount(for columns: Int) -> Int {
        max(1, (LibraryCoverImagePipeline.firstScreenPrewarmLimit + max(1, columns) - 1) / max(1, columns))
    }

    private struct EndpointMetrics {
        let startCols: Int
        let endCols: Int
        let startWidth: CGFloat
        let endWidth: CGFloat
    }

    private var activeEndpoints: EndpointMetrics {
        guard let discreteSizeTransition else {
            let c = steadyColumnCount
            let w = resolvedSteadyWidth
            return EndpointMetrics(startCols: c, endCols: c, startWidth: w, endWidth: w)
        }
        let e = discreteSizeTransition.regionEndpoints(for: LibraryMediaCardGridLayout.region(for: gridSurface))
        return EndpointMetrics(
            startCols: LibraryMediaCardGridLayout.gridColumnCount(containerWidth: e.startWidth, maxColumns: e.startMaxColumns),
            endCols: LibraryMediaCardGridLayout.gridColumnCount(containerWidth: e.endWidth, maxColumns: e.endMaxColumns),
            startWidth: e.startWidth,
            endWidth: e.endWidth
        )
    }

    private func cardWidth(containerWidth: CGFloat, columns: Int) -> CGFloat {
        let cols = max(1, columns)
        let gap = WorkbenchControlMetrics.redesignLibraryRecentGridGap
        return max(0, (max(0, containerWidth) - CGFloat(cols - 1) * gap) / CGFloat(cols))
    }

    private var transitionLockedTitleWidth: CGFloat? {
        guard discreteSizeTransition != nil else { return nil }
        let endpoints = activeEndpoints
        let narrowerCard = min(
            cardWidth(containerWidth: endpoints.startWidth, columns: endpoints.startCols),
            cardWidth(containerWidth: endpoints.endWidth, columns: endpoints.endCols)
        )
        guard narrowerCard > 0 else { return nil }
        return max(0, narrowerCard - WorkbenchControlMetrics.redesignLibraryMediaCardHoverPadding * 2)
    }

    private func activeRowRange(columns: Int, containerWidth: CGFloat, extraViewportHeight: CGFloat = 0) -> ClosedRange<Int>? {
        let cols = max(1, columns)
        let rowCount = (items.count + cols - 1) / cols
        guard rowCount > 0 else { return nil }
        guard let band = viewportBand else {
            return 0...min(rowCount - 1, initialPrewarmRowCount(for: cols))
        }
        let cw = max(WorkbenchControlMetrics.redesignLibraryRecentCardMinWidth, cardWidth(containerWidth: containerWidth, columns: cols))
        let rowStride = max(140, (cw - WorkbenchControlMetrics.redesignLibraryMediaCardHoverPadding * 2) / WorkbenchControlMetrics.redesignLibraryCoverAspectRatio + 76)
        let totalHeight = CGFloat(rowCount) * rowStride
        let viewportHeight = max(0, band.maxY - max(0, band.minY)) + max(0, extraViewportHeight)
        let clampedMinY = extraViewportHeight > 0 ? min(band.minY, max(0, totalHeight - viewportHeight)) : band.minY
        let clampedMaxY = max(band.maxY + max(0, extraViewportHeight), clampedMinY + viewportHeight)
        let minBuffered = clampedMinY - rowStride * 1.5
        let maxBuffered = clampedMaxY + rowStride * 1.5
        if maxBuffered < 0 || minBuffered > totalHeight {
            return nil
        }
        let maxRowIndex = rowCount - 1
        guard
            let first = LibraryGridViewportObserver.ObserverView.clampedRowIndex(floor(minBuffered / rowStride), maxRowIndex: maxRowIndex),
            let last = LibraryGridViewportObserver.ObserverView.clampedRowIndex(ceil(maxBuffered / rowStride), maxRowIndex: maxRowIndex)
        else {
            return nil
        }
        return first...max(first, last)
    }

    private func resolvedActiveRowRanges(for endpoints: EndpointMetrics) -> (start: ClosedRange<Int>?, end: ClosedRange<Int>?) {
        let startRange = activeRowRange(columns: endpoints.startCols, containerWidth: endpoints.startWidth)
        let heightDelta = discreteSizeTransition.map { max(0, $0.endWindowSize.height - $0.startWindowSize.height) } ?? 0
        let endRange = (endpoints.endCols != endpoints.startCols || heightDelta > 0)
            ? activeRowRange(columns: endpoints.endCols, containerWidth: endpoints.endWidth, extraViewportHeight: heightDelta)
            : startRange
        return (startRange, endRange)
    }

    private func isIndexInActiveRows(_ index: Int, endpoints: EndpointMetrics, ranges: (start: ClosedRange<Int>?, end: ClosedRange<Int>?)) -> Bool {
        if let start = ranges.start, start.contains(index / max(1, endpoints.startCols)) {
            return true
        }
        if let end = ranges.end, end.contains(index / max(1, endpoints.endCols)) {
            return true
        }
        return false
    }

    private func isPinnedItem(_ item: Data.Element) -> Bool {
        guard pinnedCardID != nil || anchorMenuOwnerID != nil else { return false }
        let stringID = String(describing: item.id)
        return stringID == pinnedCardID || stringID == anchorMenuOwnerID
    }

    private func mountedEntries(endpoints: EndpointMetrics, ranges: (start: ClosedRange<Int>?, end: ClosedRange<Int>?)) -> [IndexedItem] {
        guard allowsRowWindowing, gridSurface == .workbench, items.count > Self.rowWindowingItemThreshold else {
            return items.enumerated().map { IndexedItem(index: $0.offset, element: $0.element) }
        }
        var result: [IndexedItem] = []
        result.reserveCapacity(min(items.count, 32))
        for (index, item) in items.enumerated() {
            if isIndexInActiveRows(index, endpoints: endpoints, ranges: ranges) || isPinnedItem(item) {
                result.append(IndexedItem(index: index, element: item))
            }
        }
        if result.isEmpty, let first = items.first {
            result.append(IndexedItem(index: 0, element: first))
        }
        return result
    }

    var body: some View {
        let endpoints = activeEndpoints
        let ranges = resolvedActiveRowRanges(for: endpoints)
        let entries = mountedEntries(endpoints: endpoints, ranges: ranges)
        let tracksViewport = items.count > LibraryCoverImagePipeline.firstScreenPrewarmLimit
        LibraryMediaCardGridLayout.ContentLayout(
            items: items,
            itemTitles: itemTitles,
            surface: gridSurface,
            isWorkbenchDockedSidebarVisible: isWorkbenchDockedSidebarVisible,
            fallbackContainerWidth: environmentContainerWidth,
            discreteTransition: discreteSizeTransition,
            windowRef: .init(window: interfaceLayers?.window),
            localizationRevision: AppLocalizationRevisionStore.shared.revision
        ) {
            ForEach(entries, id: \.element.id) { entry in
                let decodeActive = !tracksViewport || isIndexInActiveRows(entry.index, endpoints: endpoints, ranges: ranges)
                content(entry.element)
                    .environment(\.isLibraryCoverDecodeActive, decodeActive)
                    .layoutValue(key: LibraryGridItemIndexLayoutKey.self, value: entry.index)
            }
        }
        .environment(\.mediaCardTransitionLockedTitleWidth, transitionLockedTitleWidth)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if tracksViewport {
                LibraryGridViewportObserver { newBand in
                    if viewportBand != newBand { viewportBand = newBand }
                }
            }
        }
    }
}

struct LibraryGridViewportObserver: NSViewRepresentable {
    let onViewportBandChange: (LibraryGridViewportBand) -> Void

    func makeNSView(context _: Context) -> ObserverView {
        let view = ObserverView()
        view.update(onViewportBandChange: onViewportBandChange)
        return view
    }

    func updateNSView(_ nsView: ObserverView, context _: Context) {
        nsView.update(onViewportBandChange: onViewportBandChange)
    }

    final class ObserverView: NSView {
        private static let quantizationStep: CGFloat = 64
        private var onViewportBandChange: ((LibraryGridViewportBand) -> Void)?
        private weak var observedClipView: NSClipView?
        private var lastReportedBand: LibraryGridViewportBand?

        override var isFlipped: Bool {
            true
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }

        deinit {
            NotificationCenter.default.removeObserver(self)
        }

        func update(onViewportBandChange: @escaping (LibraryGridViewportBand) -> Void) {
            self.onViewportBandChange = onViewportBandChange
            bindScrollObservationIfNeeded()
            reportViewportBandIfNeeded()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            bindScrollObservationIfNeeded()
            guard window != nil, superview != nil else { return }
            reportViewportBandIfNeeded()
        }

        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            bindScrollObservationIfNeeded()
            guard window != nil, superview != nil else { return }
            reportViewportBandIfNeeded()
        }

        override func layout() {
            super.layout()
            bindScrollObservationIfNeeded()
            guard window != nil, superview != nil else { return }
            reportViewportBandIfNeeded()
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
            reportViewportBandIfNeeded(synchronously: true)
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

        private func reportViewportBandIfNeeded(synchronously: Bool = false) {
            guard
                superview != nil,
                window != nil,
                let clipView = observedClipView,
                bounds.height.isFinite,
                bounds.height >= 1
            else {
                return
            }
            let clipInSelf = convert(clipView.bounds, from: clipView)
            guard
                clipInSelf.minY.isFinite,
                clipInSelf.maxY.isFinite,
                clipInSelf.height.isFinite,
                clipInSelf.height >= 1
            else {
                return
            }
            let step = Self.quantizationStep
            let band = LibraryGridViewportBand(
                minY: floor(clipInSelf.minY / step) * step,
                maxY: ceil(clipInSelf.maxY / step) * step
            )
            guard band != lastReportedBand else {
                return
            }
            if !synchronously, (window as? CueSeekerWindow)?.isSizeTransitionFrozen() == true {
                return
            }
            lastReportedBand = band
            if synchronously {
                onViewportBandChange?(band)
            } else {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.lastReportedBand == band else {
                        return
                    }
                    self.onViewportBandChange?(band)
                }
            }
        }
    }
}

struct LibraryDefaultCoverPlaceholderView: View {
    @Environment(\.hidesCoverPlaceholderIcon) private var hidesCoverPlaceholderIcon
    @Environment(\.libraryCoverCornerRadius) private var coverCornerRadius
    let icon: AppCoverPlaceholderIcon

    var body: some View {
        ZStack {
            if coverCornerRadius > 0 {
                RoundedRectangle(cornerRadius: coverCornerRadius, style: .continuous)
                    .fill(WorkbenchRedesignColors.libraryCoverPlaceholderBg)
            } else {
                Rectangle()
                    .fill(WorkbenchRedesignColors.libraryCoverPlaceholderBg)
            }

            if !hidesCoverPlaceholderIcon {
                AppCoverPlaceholderIconView(icon: icon)
            }
        }
    }
}

struct LibraryCoverFrame<Content: View>: View {
    private let clipsToCornerRadius: Bool
    private let content: Content

    init(clipsToCornerRadius: Bool = true, @ViewBuilder content: () -> Content) {
        self.clipsToCornerRadius = clipsToCornerRadius
        self.content = content()
    }

    var body: some View {
        let base = LibraryCoverAspectLayout(aspectRatio: WorkbenchControlMetrics.redesignLibraryCoverAspectRatio) {
            content
        }
        .environment(\.libraryCoverCornerRadius, WorkbenchControlMetrics.redesignLibraryCoverRadius)

        if clipsToCornerRadius {
            base.clipShape(RoundedRectangle(cornerRadius: WorkbenchControlMetrics.redesignLibraryCoverRadius, style: .continuous))
        } else {
            base
        }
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
    @Environment(\.libraryCoverCornerRadius) private var cornerRadius
    let image: CGImage
    var verticalAlignment: LibraryCoverImageFillLayout.VerticalAlignment = .top

    var body: some View {
        LibraryNativeCoverImageView(
            image: image,
            verticalAlignment: verticalAlignment,
            cornerRadius: cornerRadius
        )
    }
}

private struct LibraryNativeCoverImageView: NSViewRepresentable {
    let image: CGImage
    let verticalAlignment: LibraryCoverImageFillLayout.VerticalAlignment
    let cornerRadius: CGFloat

    func makeNSView(context _: Context) -> LibraryNativeCoverNSView {
        let view = LibraryNativeCoverNSView()
        view.apply(image: image, verticalAlignment: verticalAlignment, cornerRadius: cornerRadius)
        return view
    }

    func updateNSView(_ nsView: LibraryNativeCoverNSView, context _: Context) {
        nsView.apply(image: image, verticalAlignment: verticalAlignment, cornerRadius: cornerRadius)
    }
}

@MainActor
private final class LibraryNativeCoverNSView: NSView {
    private let imageLayer = CALayer()
    private var currentImage: CGImage?
    private var verticalAlignment: LibraryCoverImageFillLayout.VerticalAlignment = .top
    private var cornerRadius: CGFloat = 0

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        let disabledActions: [String: CAAction] = [
            "bounds": NSNull(),
            "position": NSNull(),
            "frame": NSNull(),
            "contents": NSNull(),
            "contentsScale": NSNull(),
            "cornerRadius": NSNull()
        ]
        layer?.masksToBounds = true
        layer?.cornerCurve = .continuous
        layer?.actions = disabledActions
        imageLayer.contentsGravity = .resize
        imageLayer.minificationFilter = .trilinear
        imageLayer.magnificationFilter = .linear
        imageLayer.actions = disabledActions
        layer?.addSublayer(imageLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func apply(
        image: CGImage,
        verticalAlignment: LibraryCoverImageFillLayout.VerticalAlignment,
        cornerRadius: CGFloat
    ) {
        let imageChanged = currentImage !== image
        let alignmentChanged = self.verticalAlignment != verticalAlignment
        let radiusChanged = self.cornerRadius != cornerRadius
        guard imageChanged || alignmentChanged || radiusChanged else { return }

        currentImage = image
        self.verticalAlignment = verticalAlignment
        self.cornerRadius = cornerRadius

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if radiusChanged {
            layer?.cornerRadius = cornerRadius
        }
        if imageChanged {
            imageLayer.contents = image
        }
        syncImageLayerFrame()
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        syncBackingScale()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        syncBackingScale()
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = frame.size != newSize
        super.setFrameSize(newSize)
        if changed {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            syncImageLayerFrame()
            CATransaction.commit()
        }
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if layer?.cornerRadius != cornerRadius {
            layer?.cornerRadius = cornerRadius
        }
        syncImageLayerFrame()
        CATransaction.commit()
    }

    private func syncBackingScale() {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.contentsScale = scale
        imageLayer.contentsScale = scale
        CATransaction.commit()
    }

    private func syncImageLayerFrame() {
        guard let currentImage else {
            imageLayer.frame = .zero
            return
        }
        let fill = LibraryCoverImageFillLayout.resolve(
            sourceSize: CGSize(width: currentImage.width, height: currentImage.height),
            containerSize: bounds.size,
            verticalAlignment: verticalAlignment
        )
        let y: CGFloat = if layer?.isGeometryFlipped == true {
            fill.offset.height
        } else {
            bounds.height - fill.offset.height - fill.renderedSize.height
        }
        let targetRect = CGRect(
            x: fill.offset.width,
            y: y,
            width: fill.renderedSize.width,
            height: fill.renderedSize.height
        )
        if imageLayer.frame != targetRect {
            imageLayer.frame = targetRect
        }
    }
}

private struct MediaCardSlotTextPlacementLayout: Layout {
    let lockedWidth: CGFloat?
    let fillsRemainingHeight: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        guard let first = subviews.first else { return .zero }
        let measured = first.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        let width = proposal.width.flatMap { $0.isFinite ? max(0, $0) : nil } ?? measured.width
        let height = fillsRemainingHeight
            ? max(measured.height, proposal.height.flatMap { $0.isFinite ? max(0, $0) : nil } ?? measured.height)
            : measured.height
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        guard let first = subviews.first else { return }
        let placeWidth = lockedWidth ?? bounds.width
        first.place(
            at: bounds.origin,
            anchor: .topLeading,
            proposal: ProposedViewSize(width: max(0, placeWidth), height: nil)
        )
    }
}

struct LibraryMediaCardTitleSlot: View {
    @Environment(\.mediaCardTransitionLockedTitleWidth) private var lockedTitleWidth
    let title: String

    var body: some View {
        MediaCardSlotTextPlacementLayout(lockedWidth: lockedTitleWidth, fillsRemainingHeight: true) {
            Text(title)
                .font(.system(size: WorkbenchControlMetrics.redesignFontSizeLibraryTitle, weight: .semibold))
                .foregroundStyle(WorkbenchRedesignColors.textPrimary)
                .lineLimit(2)
                .truncationMode(.tail)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .allowsHitTesting(false)
        }
    }
}

struct LibraryOverviewCardContent<Cover: View>: View {
    @Environment(\.mediaCardTransitionLockedTitleWidth) private var lockedTitleWidth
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
                MediaCardSlotTextPlacementLayout(lockedWidth: lockedTitleWidth, fillsRemainingHeight: false) {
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
}

@MainActor
private final class LibraryCardInteractionProbeView: CueSeekerNativeDragRegionView, WorkbenchRightClickSurfaceView {
    weak var hoverSession: PointerHoverSession?
    weak var revealBox: AccessibilityRevealContainerBox?
    weak var accessibilityCoordinator: WorkbenchAccessibilityCoordinator?
    var accessibilityScope: AccessibilityScope?
    var accessibilityNodeID: String?
    var accessibilitySection: Int = 1
    var accessibilityGroup: Int = 0
    var accessibilityEnabled: Bool = true
    var onVisualFocusChange: (Bool) -> Void = { _ in }
    var onAccessibilityActivate: () -> Bool = { false }
    var rightClickEnabled: Bool = false
    var onRightClick: ((CGPoint) -> Void)?

    private var registeredScope: AccessibilityScope?
    private var registeredNodeID: String?

    override var isFlipped: Bool { true }
    var rightClickRank: Int { layerContext.layer.rawValue }
    var rightClickInterfaceLayers: InterfaceLayerRegistry? { interfaceLayers }
    var rightClickInterfaceLayer: InterfaceLayer? { layerContext.layer }

    func rightClickHitLocalPoint(for event: NSEvent, in window: CueSeekerWindow, windowPoint: CGPoint) -> CGPoint? {
        guard rightClickEnabled,
              self.window === window,
              event.window === window,
              !isHiddenOrHasHiddenAncestor
        else { return nil }
        if let interfaceLayers {
            if interfaceLayers.isCovered(layerContext.layer)
                || interfaceLayers.isPointOccluded(windowPoint, on: layerContext.layer, sublayer: layerContext.sublayer)
            {
                return nil
            }
        }
        if let mainWindow = window as? CueSeekerMainWindow, mainWindow.isBehindDialog(self) {
            return nil
        }
        let localPoint = convert(windowPoint, from: nil)
        guard bounds.intersection(visibleRect).contains(localPoint) else { return nil }
        return localPoint
    }

    func invokeRightClick(at windowPoint: CGPoint) {
        onRightClick?(windowPoint)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        hoverSession?.scheduleSyncIfNeeded(detachedOnly: window == nil)
        syncRightClickRegistration()
        if window != nil {
            syncAccessibilityRegistration()
            DispatchQueue.main.async { [weak self] in
                guard let self, self.window != nil, let coord = self.accessibilityCoordinator,
                      let scope = self.accessibilityScope, let id = self.accessibilityNodeID
                else {
                    self?.onVisualFocusChange(false)
                    return
                }
                let focused = coord.isScopedNodeFocused(id, in: scope)
                self.onVisualFocusChange(focused)
                if focused { self.revealAccessibilityInEnclosingScrollView() }
            }
        } else {
            unregisterAccessibility()
        }
    }

    override func viewDidHide() {
        super.viewDidHide()
        hoverSession?.scheduleSyncIfNeeded()
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        hoverSession?.scheduleSyncIfNeeded()
    }

    override func setFrameSize(_ newSize: NSSize) {
        let oldSize = frame.size
        super.setFrameSize(newSize)
        if oldSize != newSize { hoverSession?.scheduleSyncIfNeeded() }
    }

    override func setFrameOrigin(_ newOrigin: NSPoint) {
        let oldOrigin = frame.origin
        super.setFrameOrigin(newOrigin)
        if oldOrigin != newOrigin { hoverSession?.scheduleSyncIfNeeded() }
    }

    func syncRightClickRegistration() {
        if rightClickEnabled, window != nil {
            WorkbenchCardRightClickMonitor.registerSurface(self)
        } else {
            WorkbenchCardRightClickMonitor.unregisterSurface(self)
        }
    }

    func syncAccessibilityRegistration() {
        guard window != nil, let coord = accessibilityCoordinator, let scope = accessibilityScope,
              let id = accessibilityNodeID, !id.isEmpty
        else {
            unregisterAccessibility()
            return
        }
        if registeredScope != scope || registeredNodeID != id {
            unregisterAccessibility()
        }
        registeredScope = scope
        registeredNodeID = id
        coord.registerExternalControlNode(
            id, in: scope, ownerToken: ObjectIdentifier(self), view: self, revealView: self,
            section: accessibilitySection, group: accessibilityGroup, isEnabled: accessibilityEnabled,
            onVisualFocusChange: onVisualFocusChange, onActivate: onAccessibilityActivate
        )
    }

    func unregisterAccessibility() {
        if let coord = accessibilityCoordinator, let oldScope = registeredScope, let oldID = registeredNodeID {
            coord.unregisterExternalControlNode(oldID, in: oldScope, ownerToken: ObjectIdentifier(self))
        }
        registeredScope = nil
        registeredNodeID = nil
    }

    func dismantle() {
        unregisterFromRegistry()
        WorkbenchCardRightClickMonitor.unregisterSurface(self)
        unregisterAccessibility()
    }
}

private struct LibraryCardInteractionProbe: NSViewRepresentable {
    let hoverSession: PointerHoverSession
    let revealBox: AccessibilityRevealContainerBox
    let isDragRegionActive: Bool
    let interfaceLayers: InterfaceLayerRegistry?
    let layerContext: InterfaceLayerContext
    let accessibilityCoordinator: WorkbenchAccessibilityCoordinator?
    let accessibilityScope: AccessibilityScope?
    let accessibilityNodeID: String?
    let accessibilitySection: Int
    let accessibilityGroup: Int
    let accessibilityEnabled: Bool
    let onVisualFocusChange: (Bool) -> Void
    let onAccessibilityActivate: () -> Bool
    let rightClickEnabled: Bool
    let onRightClick: (CGPoint) -> Void

    func makeNSView(context _: Context) -> LibraryCardInteractionProbeView {
        let view = LibraryCardInteractionProbeView()
        apply(to: view)
        return view
    }

    func updateNSView(_ nsView: LibraryCardInteractionProbeView, context _: Context) {
        apply(to: nsView)
    }

    static func dismantleNSView(_ nsView: LibraryCardInteractionProbeView, coordinator _: Void) {
        nsView.dismantle()
    }

    private func apply(to view: LibraryCardInteractionProbeView) {
        view.hoverSession = hoverSession
        hoverSession.probeView = view
        view.revealBox = revealBox
        revealBox.view = view
        view.isActive = isDragRegionActive
        view.interfaceLayers = interfaceLayers
        view.layerContext = layerContext
        view.accessibilityCoordinator = accessibilityCoordinator
        view.accessibilityScope = accessibilityScope
        view.accessibilityNodeID = accessibilityNodeID
        view.accessibilitySection = accessibilitySection
        view.accessibilityGroup = accessibilityGroup
        view.accessibilityEnabled = accessibilityEnabled
        view.onVisualFocusChange = onVisualFocusChange
        view.onAccessibilityActivate = onAccessibilityActivate
        view.rightClickEnabled = rightClickEnabled
        view.onRightClick = onRightClick
        view.syncRightClickRegistration()
        if view.window != nil {
            view.syncAccessibilityRegistration()
        } else {
            view.unregisterAccessibility()
        }
    }
}

struct LibraryOverviewCardSurface<Content: View>: View {
    @Environment(\.interfaceLayers) private var interfaceLayers
    @Environment(\.interfaceLayerContext) private var layerContext
    @Environment(\.isPlayerUIVisible) private var isPlayerUIVisible
    @Environment(\.workbenchAccessibility) private var accessibilityCoordinator
    @Environment(\.resolvedWorkbenchAccessibilityScope) private var accessibilityScope
    @Environment(\.workbenchAccessibilitySection) private var accessibilitySection
    @Environment(\.workbenchAccessibilityGroup) private var accessibilityGroup
    var isSelected = false
    var isHovered = false
    var isEnabled = true
    var animatesHover = true
    var accessibilityNodeID: String? = nil
    var showsHand = false
    var onHoverChange: ((Bool) -> Void)? = nil
    var rightClickEnabled = false
    var onRightClick: ((CGPoint) -> Void)? = nil
    let action: () -> Void
    var onAccessibilityActivate: (() -> Void)? = nil
    private let content: Content

    @StateObject private var hoverSession = PointerHoverSession()
    @State private var revealBox = AccessibilityRevealContainerBox()
    @State private var isProbeFocused = false

    init(
        isSelected: Bool = false,
        isHovered: Bool = false,
        isEnabled: Bool = true,
        animatesHover: Bool = true,
        accessibilityNodeID: String? = nil,
        showsHand: Bool = false,
        onHoverChange: ((Bool) -> Void)? = nil,
        rightClickEnabled: Bool = false,
        onRightClick: ((CGPoint) -> Void)? = nil,
        action: @escaping () -> Void,
        onAccessibilityActivate: (() -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.isSelected = isSelected
        self.isHovered = isHovered
        self.isEnabled = isEnabled
        self.animatesHover = animatesHover
        self.accessibilityNodeID = accessibilityNodeID
        self.showsHand = showsHand
        self.onHoverChange = onHoverChange
        self.rightClickEnabled = rightClickEnabled
        self.onRightClick = onRightClick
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

    private var effectiveIsFrozen: Bool {
        interfaceLayers?.isFrozen(layerContext.layer) ?? layerContext.isFrozen
    }

    private func syncHoverSessionConfiguration() {
        hoverSession.tracksLocation = false
        hoverSession.showsHand = showsHand
        hoverSession.isTooltip = false
        hoverSession.ignoresLayerFreeze = false
        hoverSession.registry = interfaceLayers
        hoverSession.layer = layerContext.layer
        hoverSession.sublayer = layerContext.sublayer
        hoverSession.action = onHoverChange
    }

    var body: some View {
        let isFrozen = effectiveIsFrozen
        let isAccActive = accessibilityScope != nil && accessibilityNodeID?.isEmpty == false
        let _ = {
            syncHoverSessionConfiguration()
            hoverSession.initializeIfNeeded(isFrozen: isFrozen)
        }()
        content
            .environment(\.workbenchAccessibilityRevealContainer, revealBox)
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

                    LibraryCardInteractionProbe(
                        hoverSession: hoverSession,
                        revealBox: revealBox,
                        isDragRegionActive: isPlayerUIVisible && !layerContext.isCovered && !layerContext.isFrozen && interfaceLayers?.isCovered(layerContext.layer) != true,
                        interfaceLayers: interfaceLayers,
                        layerContext: layerContext,
                        accessibilityCoordinator: accessibilityCoordinator,
                        accessibilityScope: accessibilityScope,
                        accessibilityNodeID: accessibilityNodeID,
                        accessibilitySection: accessibilitySection,
                        accessibilityGroup: accessibilityGroup,
                        accessibilityEnabled: isEnabled,
                        onVisualFocusChange: { focused in
                            if isProbeFocused != focused { isProbeFocused = focused }
                        },
                        onAccessibilityActivate: {
                            guard isEnabled else { return false }
                            if let onAccessibilityActivate { onAccessibilityActivate() } else { action() }
                            return true
                        },
                        rightClickEnabled: rightClickEnabled && !layerContext.isCovered,
                        onRightClick: { point in onRightClick?(point) }
                    )
                }
            }
            .overlay {
                if isAccActive, isProbeFocused {
                    WorkbenchAccessibilityFocusRingShape(
                        cornerRadius: WorkbenchControlMetrics.redesignLibraryMediaCardHoverRadius,
                        isCircular: false,
                        isCapsule: false,
                        isPlayerChrome: false
                    )
                }
            }
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : 0.55)
            .animation(nil, value: isSelected)
            .animation(hoverAnimation, value: isHovered)
            .onAppear {
                syncHoverSessionConfiguration()
                hoverSession.setFrozen(effectiveIsFrozen)
                hoverSession.syncActiveHoverTracking()
                if let accessibilityCoordinator, let accessibilityScope, let accessibilityNodeID, !accessibilityNodeID.isEmpty {
                    let focused = accessibilityCoordinator.isScopedNodeFocused(accessibilityNodeID, in: accessibilityScope)
                    if isProbeFocused != focused { isProbeFocused = focused }
                }
            }
            .onChange(of: layerContext.isFrozen) { frozen in
                let resolved = hoverSession.registry?.isFrozen(hoverSession.layer) ?? frozen
                hoverSession.setFrozen(resolved)
            }
            .onChange(of: showsHand) { newShowsHand in
                hoverSession.showsHand = newShowsHand
                AppPointerShape.reevaluate(in: hoverSession.probeView?.window)
            }
            .onChange(of: isAccActive) { active in
                if !active, isProbeFocused { isProbeFocused = false }
            }
            .onDisappear {
                if isProbeFocused { isProbeFocused = false }
                hoverSession.handleViewDisappeared()
            }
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
        let columnCount = containerWidth.map {
            LibraryMediaCardGridLayout.gridColumnCount(containerWidth: $0, maxColumns: maxColumns)
        } ?? maxColumns
        let descriptor = WorkbenchMediaGridDescriptor(
            orderedCardIDs: orderedCardIDs,
            availableCardIDs: availableCardIDs,
            columnCount: columnCount,
            maxColumns: containerWidth == nil ? maxColumns : nil,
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
    @Environment(\.mediaCardGridContainerWidth) private var environmentContainerWidth

    func body(content: Content) -> some View {
        if environmentContainerWidth == nil {
            content.workbenchMediaCardGridInlinePadding()
        } else {
            content
        }
    }
}

extension View {
    func workbenchTransitionLockedWidth(_ width: CGFloat?) -> some View {
        environment(\.transitionLockedWrappingWidth, width)
    }
}
