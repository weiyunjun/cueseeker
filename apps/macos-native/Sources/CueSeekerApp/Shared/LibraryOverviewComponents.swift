import AppKit
import CoreGraphics
import CueSeekerCore
import QuartzCore
import SwiftUI

private struct IsWorkbenchSidebarVisibleKey: EnvironmentKey {
    static let defaultValue = false
}

private struct WorkbenchDiscreteSizeTransitionKey: EnvironmentKey {
    static let defaultValue: DiscreteSizeTransition? = nil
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

@MainActor
final class WorkbenchCardCoverBadgeHost {
    weak var probeView: WorkbenchCardInteractionProbeView?
    weak var badgeView: LibraryCoverBadgeNSView?
}

private struct WorkbenchCardCoverBadgeHostKey: EnvironmentKey {
    static let defaultValue: WorkbenchCardCoverBadgeHost? = nil
}

private struct LibraryCoverCornerRadiusKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

#if DEBUG
private struct WorkbenchDiagnosticSurfaceLabelKey: EnvironmentKey {
    static let defaultValue: String? = nil
}
#endif

extension EnvironmentValues {
    var isWorkbenchSidebarVisible: Bool {
        get { self[IsWorkbenchSidebarVisibleKey.self] }
        set { self[IsWorkbenchSidebarVisibleKey.self] = newValue }
    }

    var workbenchDiscreteSizeTransition: DiscreteSizeTransition? {
        get { self[WorkbenchDiscreteSizeTransitionKey.self] }
        set { self[WorkbenchDiscreteSizeTransitionKey.self] = newValue }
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

    var workbenchCardCoverBadgeHost: WorkbenchCardCoverBadgeHost? {
        get { self[WorkbenchCardCoverBadgeHostKey.self] }
        set { self[WorkbenchCardCoverBadgeHostKey.self] = newValue }
    }

    var libraryCoverCornerRadius: CGFloat {
        get { self[LibraryCoverCornerRadiusKey.self] }
        set { self[LibraryCoverCornerRadiusKey.self] = newValue }
    }

    #if DEBUG
    var workbenchDiagnosticSurfaceLabel: String? {
        get { self[WorkbenchDiagnosticSurfaceLabelKey.self] }
        set { self[WorkbenchDiagnosticSurfaceLabelKey.self] = newValue }
    }
    #endif
}

struct WorkbenchOverviewActionBarLayout: Layout {
    struct Cache {
        var buttonSizes: [CGSize] = []
        var statusSize: CGSize = .zero
        var subviewCount = 0
    }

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

    func makeCache(subviews: Subviews) -> Cache {
        var cache = Cache()
        updateCache(&cache, subviews: subviews)
        return cache
    }

    func updateCache(_ cache: inout Cache, subviews: Subviews) {
        cache.subviewCount = subviews.count
        guard subviews.count >= 2 else {
            cache.buttonSizes = []
            cache.statusSize = .zero
            return
        }
        cache.buttonSizes = subviews.dropFirst().dropLast().map {
            $0.sizeThatFits(.unspecified)
        }
        cache.statusSize = subviews.last?.sizeThatFits(.unspecified) ?? .zero
    }

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout Cache
    ) -> CGSize {
        guard !subviews.isEmpty else {
            return .zero
        }
        if cache.subviewCount != subviews.count {
            updateCache(&cache, subviews: subviews)
        }
        return Self.resolve(
            availableWidth: proposal.width ?? .infinity,
            buttonWidths: cache.buttonSizes.map(\.width),
            statusSize: cache.statusSize
        ).totalSize
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal _: ProposedViewSize,
        subviews: Subviews,
        cache: inout Cache
    ) {
        guard !subviews.isEmpty else {
            return
        }
        if cache.subviewCount != subviews.count {
            updateCache(&cache, subviews: subviews)
        }
        let buttonSubviews = subviews.count >= 2
            ? Array(subviews.dropFirst().dropLast())
            : []
        let statusSubview = subviews.count >= 2 ? subviews.last : nil
        let buttonSizes = cache.buttonSizes
        let statusSize = cache.statusSize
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
                    proposal: ProposedViewSize(
                        width: min(statusSize.width, max(0, bounds.width)),
                        height: statusSize.height
                    )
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
    @StateObject private var scrollBridge = WorkbenchScrollViewBridge()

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
                LibraryCardContextMenuHost { _ in layoutBody }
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
            VStack(alignment: .leading, spacing: 0) {
                WorkbenchOverviewActionBarLayout {
                    WorkbenchSearchField(placeholder: searchPlaceholder, text: $searchText, autofocus: false)

                    WorkbenchButton(
                        title: sortMenu.sortTitle,
                        icon: .arrowsDownUp,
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
                .padding(.top, WorkbenchControlMetrics.redesignWorkbenchPageTopPadding)
                .padding(.bottom, WorkbenchControlMetrics.redesignSpacing4)
                .background(WorkbenchRedesignColors.bgSurface)

                if let emptySearchMessage {
                    WorkbenchEmptyHint(icon: .searchNoResults, message: emptySearchMessage)
                        .workbenchPageInlinePadding()
                        .padding(.bottom, WorkbenchControlMetrics.redesignWorkbenchPageBottomPadding)
                } else {
                    WorkbenchScrollView(
                        accessibilityRevealTopInset: 0,
                        accessibilityRevealBottomInset: WorkbenchControlMetrics.redesignWorkbenchPageBottomPadding,
                        bridge: scrollBridge
                    ) {
                        content
                            .padding(.bottom, WorkbenchControlMetrics.redesignWorkbenchPageBottomPadding)
                            .frame(
                                minWidth: AppShellLayout.pageContentMinimumWidth,
                                maxWidth: .infinity,
                                alignment: .topLeading
                            )
                    }
                }
            }
            .frame(
                minWidth: AppShellLayout.pageContentMinimumWidth,
                maxWidth: .infinity,
                maxHeight: .infinity,
                alignment: .topLeading
            )
            .workbenchScrollbarOverlay(scrollBridge)
        }
    }
}

enum LibraryMediaCardGridSurface: Equatable {
    case workbench, playbackOverlay, commandPanel
}

struct LibraryGridSection: Identifiable, Equatable {
    let id: String
    let title: String
    let itemCount: Int
}

private struct LibraryGridItemIndexLayoutKey: LayoutValueKey {
    static let defaultValue: Int = -1
}

private struct LibraryGridSectionHeaderIndexLayoutKey: LayoutValueKey {
    static let defaultValue: Int = -1
}

struct LibraryGridResidencyRange {
    static let keepMargin = 30
    static let trimTarget = 12
    static let proportionalTrimFloor = 18
    static let activeScrollHardCap = 150

    struct ViewportDecision: Equatable {
        let targetRange: ClosedRange<Int>
        let needsSynchronousCommit: Bool
    }

    static func hysteresis(visibleItemCount: Int?) -> (keepMargin: Int, trimTarget: Int) {
        guard let visibleItemCount, visibleItemCount > 0 else { return (keepMargin, trimTarget) }
        let keep = max(keepMargin, visibleItemCount * 3)
        let trim = min(keep, max(proportionalTrimFloor, (visibleItemCount * 3 + 1) / 2))
        return (keep, trim)
    }

    static func isFullCoverage(_ range: ClosedRange<Int>?, itemCount: Int) -> Bool {
        itemCount <= 0 || (range.map { $0.lowerBound <= 0 && $0.upperBound >= itemCount - 1 } ?? false)
    }

    static func includesMountedItem(at index: Int, activeRange: ClosedRange<Int>?, isPinned: Bool) -> Bool {
        (activeRange?.contains(index) ?? false) || isPinned
    }

    static func resolve(
        previous: ClosedRange<Int>?, required: ClosedRange<Int>?, itemCount: Int,
        allowsReclamation: Bool, maxDeferredCount: Int? = nil, visibleItemCount: Int? = nil
    ) -> ClosedRange<Int>? {
        guard itemCount > 0 else { return nil }
        let maxIndex = itemCount - 1
        guard let required else {
            return previous.map { min($0.lowerBound, maxIndex)...min($0.upperBound, maxIndex) }
        }
        let clampedRequired = min(max(0, required.lowerBound), maxIndex)...min(max(0, required.upperBound), maxIndex)
        guard let previous else { return clampedRequired }
        var lower = min(max(0, min(previous.lowerBound, clampedRequired.lowerBound)), maxIndex)
        var upper = min(max(lower, max(previous.upperBound, clampedRequired.upperBound)), maxIndex)
        if allowsReclamation {
            let (resolvedKeepMargin, resolvedTrimTarget) = hysteresis(visibleItemCount: visibleItemCount)
            if lower < clampedRequired.lowerBound - resolvedKeepMargin { lower = max(0, clampedRequired.lowerBound - resolvedTrimTarget) }
            if upper > clampedRequired.upperBound + resolvedKeepMargin { upper = min(maxIndex, clampedRequired.upperBound + resolvedTrimTarget) }
        } else if let maxDeferredCount, maxDeferredCount > 0 {
            let overflow = (upper - lower + 1) - max(maxDeferredCount, clampedRequired.count)
            if overflow > 0 {
                let lowSlack = clampedRequired.lowerBound - lower, highSlack = upper - clampedRequired.upperBound
                if lowSlack >= highSlack {
                    let trimLow = min(lowSlack, overflow); lower += trimLow; upper -= min(highSlack, overflow - trimLow)
                } else {
                    let trimHigh = min(highSlack, overflow); upper -= trimHigh; lower += min(lowSlack, overflow - trimHigh)
                }
            }
        }
        return lower...max(lower, upper)
    }

    static func evaluateViewportChange(
        acceptedRange: ClosedRange<Int>?, requiredRange: ClosedRange<Int>?, visibleRange: ClosedRange<Int>?,
        itemCount: Int, isWindowed: Bool, allowsReclamation: Bool,
        maxDeferredCount: Int? = nil, allowSynchronousCommit: Bool
    ) -> ViewportDecision? {
        guard itemCount > 0, !(!isWindowed && isFullCoverage(acceptedRange, itemCount: itemCount)) else { return nil }
        guard let targetRange = resolve(
            previous: acceptedRange, required: requiredRange, itemCount: itemCount,
            allowsReclamation: isWindowed && allowsReclamation, maxDeferredCount: isWindowed ? maxDeferredCount : nil,
            visibleItemCount: visibleRange?.count
        ), targetRange != acceptedRange else { return nil }
        let visibleEscaped = isWindowed && visibleRange.map { vis in
            acceptedRange.map { vis.lowerBound < $0.lowerBound || vis.upperBound > $0.upperBound } ?? true
        } ?? false
        return ViewportDecision(targetRange: targetRange, needsSynchronousCommit: allowSynchronousCommit && visibleEscaped)
    }
}

private enum MediaCardTitleWidthEstimator {
    private static let lock = NSLock()
    private static let font = NSFont.systemFont(
        ofSize: WorkbenchControlMetrics.redesignFontSizeLibraryTitle,
        weight: .semibold
    )
    nonisolated(unsafe) private static let attributes: [NSAttributedString.Key: Any] = [.font: font]
    nonisolated(unsafe) private static var singleLineWidths: [String: CGFloat] = [:]
    static let singleLineHeightDelta: CGFloat = ceil(font.ascender - font.descender + font.leading)

    enum LineClassification {
        case singleLine, twoLines, boundary
    }

    private static func cachedSingleLineWidth(for title: String) -> CGFloat {
        lock.lock()
        if let cached = singleLineWidths[title] {
            lock.unlock()
            return cached
        }
        lock.unlock()
        let measured = ceil((title as NSString).size(withAttributes: attributes).width)
        lock.lock()
        if singleLineWidths.count >= 4_096 {
            singleLineWidths.removeAll(keepingCapacity: true)
        }
        singleLineWidths[title] = measured
        lock.unlock()
        return measured
    }

    static func classify(_ title: String, availableWidth: CGFloat) -> LineClassification {
        guard availableWidth > 0 else { return .singleLine }
        if title.contains("\n") { return .boundary }
        let width = cachedSingleLineWidth(for: title)
        if width <= availableWidth - 4 { return .singleLine }
        if width >= availableWidth + 4 { return .twoLines }
        return .boundary
    }

    static func estimatedIsTwoLine(_ title: String, availableWidth: CGFloat) -> Bool {
        guard availableWidth > 0 else { return false }
        if title.contains("\n") { return true }
        return cachedSingleLineWidth(for: title) > availableWidth
    }
}

enum LibraryMediaCardGridLayout {
    struct SlotPlan: Equatable {
        var headerSlots: [CGRect] = []
        let slots: [CGRect]
        let totalSize: CGSize
        let columnCount: Int
    }

    struct ScrollAnchor: Equatable {
        let itemIndex: Int
        let topOffsetInViewport: CGFloat
        let clippedTopFraction: CGFloat
    }

    fileprivate struct WeakWindowRef: Equatable {
        weak var window: NSWindow?

        static func == (lhs: WeakWindowRef, rhs: WeakWindowRef) -> Bool {
            lhs.window === rhs.window
        }
    }

    fileprivate struct ContentLayout: Layout, Equatable {
        struct SteadyCacheKey: Equatable {
            let width: CGFloat
            let maxColumns: Int
            let datasetLayoutToken: UInt64
            let localizationRevision: Int
        }

        struct TransitionCacheKey: Equatable {
            let transition: DiscreteSizeTransition
            let surface: LibraryMediaCardGridSurface
            let datasetLayoutToken: UInt64
            let localizationRevision: Int
        }

        final class Cache {
            var steady: (key: SteadyCacheKey, plan: SlotPlan)?
            var transition: (key: TransitionCacheKey, endpoints: DiscreteSizeTransition.RegionEndpoints, startPlan: SlotPlan, endPlan: SlotPlan)?
        }

        let itemCount: Int
        let datasetLayoutToken: UInt64
        let sections: [LibraryGridSection]
        let itemTitles: [String]?
        let isWindowed: Bool
        let surface: LibraryMediaCardGridSurface
        let isWorkbenchDockedSidebarVisible: Bool
        let fallbackContainerWidth: CGFloat?
        let discreteTransition: DiscreteSizeTransition?
        let windowRef: WeakWindowRef
        let localizationRevision: Int
        let scrollCoordinator: LibraryGridScrollCoordinator
        var isDiagnosticsActive = true

        static func == (lhs: ContentLayout, rhs: ContentLayout) -> Bool {
            lhs.itemCount == rhs.itemCount && lhs.datasetLayoutToken == rhs.datasetLayoutToken
                && lhs.isWindowed == rhs.isWindowed && lhs.surface == rhs.surface
                && lhs.isWorkbenchDockedSidebarVisible == rhs.isWorkbenchDockedSidebarVisible
                && lhs.fallbackContainerWidth == rhs.fallbackContainerWidth && lhs.discreteTransition == rhs.discreteTransition
                && lhs.windowRef == rhs.windowRef && lhs.localizationRevision == rhs.localizationRevision
                && lhs.scrollCoordinator == rhs.scrollCoordinator && lhs.isDiagnosticsActive == rhs.isDiagnosticsActive
        }

        private var steadyMaxColumns: Int {
            surface == .workbench && isWorkbenchDockedSidebarVisible
                ? WorkbenchControlMetrics.redesignLibraryRecentGridMaxColumnsWithSidebar
                : WorkbenchControlMetrics.redesignLibraryRecentGridMaxColumnsWithoutSidebar
        }

        func makeCache(subviews _: Subviews) -> Cache { Cache() }
        func updateCache(_ cache: inout Cache, subviews _: Subviews) {}
        func explicitAlignment(of _: HorizontalAlignment, in _: CGRect, proposal _: ProposedViewSize, subviews _: Subviews, cache _: inout Cache) -> CGFloat? { nil }
        func explicitAlignment(of _: VerticalAlignment, in _: CGRect, proposal _: ProposedViewSize, subviews _: Subviews, cache _: inout Cache) -> CGFloat? { nil }

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
            let width = proposal.width.flatMap { $0.isFinite ? max(0, $0) : nil } ?? fallbackContainerWidth ?? 0
            guard let discreteTransition else {
                return resolvedSteadyPlan(width: width, subviews: subviews, cache: &cache).totalSize
            }
            let state = resolvedTransitionState(width: width, transition: discreteTransition, subviews: subviews, cache: &cache)
            let h = state.hasEqualEndpoints
                ? state.startPlan.totalSize.height
                : state.startPlan.totalSize.height + (state.endPlan.totalSize.height - state.startPlan.totalSize.height) * state.progress
            return CGSize(width: width, height: max(0, h))
        }

        func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
            let start = DebugInteractionLatencyProbe.now()
            let headerSlots: [CGRect]
            let slots: [CGRect]
            if let discreteTransition {
                let state = resolvedTransitionState(width: bounds.width, transition: discreteTransition, subviews: subviews, cache: &cache)
                MainActor.assumeIsolated {
                    scrollCoordinator.recordTransitionLayout(
                        transition: discreteTransition,
                        startPlan: state.startPlan,
                        endPlan: state.endPlan,
                        progress: state.progress,
                        hasEqualEndpoints: state.hasEqualEndpoints,
                        layoutWidth: bounds.width
                    )
                }
                if state.hasEqualEndpoints {
                    headerSlots = state.startPlan.headerSlots
                    slots = state.startPlan.slots
                } else {
                    headerSlots = LibraryMediaCardGridLayout.interpolateSlots(startSlots: state.startPlan.headerSlots, endSlots: state.endPlan.headerSlots, progress: state.progress)
                    slots = LibraryMediaCardGridLayout.interpolateSlots(startSlots: state.startPlan.slots, endSlots: state.endPlan.slots, progress: state.progress)
                }
            } else {
                let plan = resolvedSteadyPlan(width: bounds.width, subviews: subviews, cache: &cache)
                MainActor.assumeIsolated {
                    scrollCoordinator.recordSteadyLayout(plan: plan)
                }
                headerSlots = plan.headerSlots
                slots = plan.slots
            }
            var cardOrdinal = 0
            for subview in subviews {
                let headerIndex = subview[LibraryGridSectionHeaderIndexLayoutKey.self]
                if headerIndex >= 0 {
                    if headerIndex < headerSlots.count {
                        let hSlot = headerSlots[headerIndex]
                        subview.place(at: CGPoint(x: bounds.minX + hSlot.minX, y: bounds.minY + hSlot.minY), anchor: .topLeading, proposal: ProposedViewSize(hSlot.size))
                    }
                    continue
                }
                let tagged = isWindowed ? subview[LibraryGridItemIndexLayoutKey.self] : -1
                let itemIndex = tagged >= 0 ? tagged : cardOrdinal
                cardOrdinal += 1
                guard itemIndex >= 0, itemIndex < slots.count else { continue }
                let slot = slots[itemIndex]
                subview.place(at: CGPoint(x: bounds.minX + slot.minX, y: bounds.minY + slot.minY), anchor: .topLeading, proposal: ProposedViewSize(slot.size))
            }
            if isDiagnosticsActive {
                DebugInteractionLatencyProbe.recordCardGridPass(subviewCount: cardOrdinal, isMeasure: false, durationNs: DebugInteractionLatencyProbe.now() &- start)
            } else {
                DebugInteractionLatencyProbe.recordCoveredCardGridPass(subviewCount: cardOrdinal, isMeasure: false, durationNs: DebugInteractionLatencyProbe.now() &- start)
            }
        }

        private func measurePlan(width: CGFloat, maxColumns: Int, subviews: Subviews) -> SlotPlan {
            let start = DebugInteractionLatencyProbe.now()
            var headerSubviews: [Int: LayoutSubview] = [:]
            var cardSubviews: [(index: Int, subview: LayoutSubview)] = []
            cardSubviews.reserveCapacity(subviews.count)
            var cardOrdinal = 0
            for subview in subviews {
                let headerIndex = subview[LibraryGridSectionHeaderIndexLayoutKey.self]
                if headerIndex >= 0 {
                    headerSubviews[headerIndex] = subview
                } else {
                    let tagged = isWindowed ? subview[LibraryGridItemIndexLayoutKey.self] : -1
                    cardSubviews.append((tagged >= 0 ? tagged : cardOrdinal, subview))
                    cardOrdinal += 1
                }
            }
            guard itemCount > 0, !cardSubviews.isEmpty else {
                let emptyPlan = LibraryMediaCardGridLayout.resolveSlots(containerWidth: width, itemCount: 0, maxColumns: maxColumns) { _, _ in 0 }
                if isDiagnosticsActive {
                    DebugInteractionLatencyProbe.recordCardGridPass(subviewCount: cardSubviews.count, isMeasure: true, durationNs: DebugInteractionLatencyProbe.now() &- start)
                } else {
                    DebugInteractionLatencyProbe.recordCoveredCardGridPass(subviewCount: cardSubviews.count, isMeasure: true, durationNs: DebugInteractionLatencyProbe.now() &- start)
                }
                return emptyPlan
            }

            let sectionSpecs: [(headerHeight: CGFloat, itemCount: Int)]? = sections.isEmpty ? nil : sections.enumerated().map { secIdx, sec in
                (headerSubviews[secIdx]?.sizeThatFits(ProposedViewSize(width: width, height: nil)).height ?? 20, sec.itemCount)
            }

            let columns = LibraryMediaCardGridLayout.gridColumnCount(containerWidth: width, maxColumns: maxColumns)
            let gap = WorkbenchControlMetrics.redesignLibraryRecentGridGap
            let cardWidth = max(0, (max(0, width) - CGFloat(max(0, columns - 1)) * gap) / CGFloat(max(1, columns)))
            let proposal = ProposedViewSize(width: cardWidth, height: nil)

            let plan: SlotPlan
            if let itemTitles, itemTitles.count == itemCount {
                let titleWidth = max(0, cardWidth - WorkbenchControlMetrics.redesignLibraryMediaCardHoverPadding * 2)
                var singleLineSampleHeight: CGFloat?
                var twoLineSampleHeight: CGFloat?
                var boundaryHeights: [Int: CGFloat] = [:]

                for (idx, subview) in cardSubviews where idx >= 0 && idx < itemCount {
                    switch MediaCardTitleWidthEstimator.classify(itemTitles[idx], availableWidth: titleWidth) {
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

                if singleLineSampleHeight == nil, twoLineSampleHeight == nil {
                    singleLineSampleHeight = cardSubviews[0].subview.sizeThatFits(proposal).height
                }
                let lineDelta = MediaCardTitleWidthEstimator.singleLineHeightDelta
                let resolvedSingleHeight = singleLineSampleHeight ?? max(0, (twoLineSampleHeight ?? 0) - lineDelta)
                let resolvedTwoHeight = twoLineSampleHeight ?? (resolvedSingleHeight + lineDelta)

                plan = LibraryMediaCardGridLayout.resolveSlots(
                    containerWidth: width,
                    itemCount: itemCount,
                    maxColumns: maxColumns,
                    sectionHeaderHeights: sectionSpecs
                ) { index, _ in
                    if let exact = boundaryHeights[index] {
                        return exact
                    }
                    let isTwoLine = MediaCardTitleWidthEstimator.estimatedIsTwoLine(itemTitles[index], availableWidth: titleWidth)
                    return isTwoLine ? resolvedTwoHeight : resolvedSingleHeight
                }
            } else {
                var subviewByIndex: [Int: LayoutSubview] = [:]
                subviewByIndex.reserveCapacity(cardSubviews.count)
                for (idx, subview) in cardSubviews { subviewByIndex[idx] = subview }
                let fallbackHeight = cardSubviews[0].subview.sizeThatFits(proposal).height
                plan = LibraryMediaCardGridLayout.resolveSlots(
                    containerWidth: width,
                    itemCount: itemCount,
                    maxColumns: maxColumns,
                    sectionHeaderHeights: sectionSpecs
                ) { index, cw in
                    subviewByIndex[index]?.sizeThatFits(ProposedViewSize(width: cw, height: nil)).height ?? fallbackHeight
                }
            }

            if isDiagnosticsActive {
                DebugInteractionLatencyProbe.recordCardGridPass(subviewCount: cardSubviews.count, isMeasure: true, durationNs: DebugInteractionLatencyProbe.now() &- start)
            } else {
                DebugInteractionLatencyProbe.recordCoveredCardGridPass(subviewCount: cardSubviews.count, isMeasure: true, durationNs: DebugInteractionLatencyProbe.now() &- start)
            }
            return plan
        }

        private func resolvedSteadyPlan(width: CGFloat, subviews: Subviews, cache: inout Cache) -> SlotPlan {
            cache.transition = nil
            let hasCardSubview = subviews.count > sections.count
            let key = SteadyCacheKey(width: width, maxColumns: steadyMaxColumns, datasetLayoutToken: datasetLayoutToken, localizationRevision: localizationRevision)
            if let steady = cache.steady, steady.key == key, steady.plan.slots.count == itemCount, steady.plan.headerSlots.count == sections.count, (hasCardSubview || itemCount == 0) {
                return steady.plan
            }
            let measured = measurePlan(width: width, maxColumns: steadyMaxColumns, subviews: subviews)
            if hasCardSubview || itemCount == 0 {
                cache.steady = (key, measured)
            }
            return measured
        }

        private func resolvedTransitionState(
            width: CGFloat, transition: DiscreteSizeTransition, subviews: Subviews, cache: inout Cache
        ) -> (startPlan: SlotPlan, endPlan: SlotPlan, progress: CGFloat, hasEqualEndpoints: Bool) {
            let hasCardSubview = subviews.count > sections.count
            let key = TransitionCacheKey(transition: transition, surface: surface, datasetLayoutToken: datasetLayoutToken, localizationRevision: localizationRevision)
            let entry: (key: TransitionCacheKey, endpoints: DiscreteSizeTransition.RegionEndpoints, startPlan: SlotPlan, endPlan: SlotPlan)
            if let cached = cache.transition, cached.key == key, cached.startPlan.slots.count == itemCount, cached.endPlan.slots.count == itemCount, cached.startPlan.headerSlots.count == sections.count, (hasCardSubview || itemCount == 0) {
                entry = cached
            } else {
                let endpoints = transition.regionEndpoints(for: LibraryMediaCardGridLayout.region(for: surface))
                let steadyKey = SteadyCacheKey(
                    width: endpoints.startWidth,
                    maxColumns: endpoints.startMaxColumns,
                    datasetLayoutToken: datasetLayoutToken,
                    localizationRevision: localizationRevision
                )
                if endpoints.hasEqualEndpoints,
                   let steady = cache.steady,
                   steady.key == steadyKey,
                   steady.plan.slots.count == itemCount,
                   steady.plan.headerSlots.count == sections.count,
                   (hasCardSubview || itemCount == 0)
                {
                    entry = (key, endpoints, steady.plan, steady.plan)
                } else {
                    let startPlan = measurePlan(width: endpoints.startWidth, maxColumns: endpoints.startMaxColumns, subviews: subviews)
                    let endPlan = endpoints.hasEqualEndpoints
                        ? startPlan
                        : measurePlan(width: endpoints.endWidth, maxColumns: endpoints.endMaxColumns, subviews: subviews)
                    if !endpoints.hasEqualEndpoints {
                        cache.steady = nil
                    } else if hasCardSubview || itemCount == 0 {
                        cache.steady = (steadyKey, startPlan)
                    }
                    entry = (key, endpoints, startPlan, endPlan)
                }
                if hasCardSubview || itemCount == 0 {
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
            return (entry.startPlan, entry.endPlan, progress, entry.endpoints.hasEqualEndpoints)
        }
    }

    static func region(for surface: LibraryMediaCardGridSurface) -> DiscreteSizeTransition.Region {
        switch surface {
        case .workbench: return .workbenchMediaCardGrid
        case .playbackOverlay: return .playbackOverlayMediaCardGrid
        case .commandPanel: return .commandPanelContent
        }
    }

    static func containerWidth(
        windowWidth: CGFloat,
        surface: LibraryMediaCardGridSurface,
        isWorkbenchDockedSidebarVisible: Bool
    ) -> CGFloat {
        switch surface {
        case .workbench:
            let viewport = max(0, windowWidth - (isWorkbenchDockedSidebarVisible ? AppShellLayout.sidebarWidth : 0))
            return WorkbenchControlMetrics.workbenchMediaCardGridWidth(viewportWidth: viewport)
        case .playbackOverlay:
            return max(0, windowWidth - PlaybackSubtitleFocusMetrics.contentInset * 2)
        case .commandPanel:
            let panelWidth = WorkbenchControlMetrics.commandPanelSize(
                in: CGSize(width: windowWidth, height: 0)
            ).width
            return max(0, panelWidth - WorkbenchControlMetrics.redesignSpacing5 * 2)
        }
    }

    static func estimatedViewportHeight(windowHeight: CGFloat, surface: LibraryMediaCardGridSurface) -> CGFloat {
        guard windowHeight.isFinite, windowHeight > 0 else { return 0 }
        switch surface {
        case .workbench: return max(0, windowHeight - AppShellLayout.topBarHeight)
        case .playbackOverlay: return max(0, windowHeight - PlaybackCueFooterMetrics.minimumHeight)
        case .commandPanel:
            let panelHeight = WorkbenchControlMetrics.commandPanelSize(
                in: CGSize(width: 0, height: windowHeight)
            ).height
            return max(0, panelHeight - WorkbenchControlMetrics.redesignCommandPanelHeaderHeight - PlaybackCueFooterMetrics.minimumHeight)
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
        sectionHeaderHeights: [(headerHeight: CGFloat, itemCount: Int)]? = nil,
        sectionGap: CGFloat = WorkbenchControlMetrics.redesignSpacing3,
        itemHeight: (_ index: Int, _ cardWidth: CGFloat) -> CGFloat
    ) -> SlotPlan {
        let width = max(0, containerWidth)
        let columns = width > 0 ? WorkbenchControlMetrics.mediaCardGridColumnCount(containerWidth: width, minimumItemWidth: minimumItemWidth, itemGap: gap, maxColumns: maxColumns) : max(1, maxColumns)
        guard itemCount > 0 else { return SlotPlan(slots: [], totalSize: CGSize(width: width, height: 0), columnCount: columns) }
        let cardWidth = max(0, (width - CGFloat(max(0, columns - 1)) * gap) / CGFloat(max(1, columns)))
        var slots: [CGRect] = []; slots.reserveCapacity(itemCount)
        var headerSlots: [CGRect] = []
        var y: CGFloat = 0
        func appendRows(from start: Int, to end: Int) {
            for rowStart in stride(from: start, to: end, by: columns) {
                let rowEnd = min(rowStart + columns, end)
                let rowHeight = (rowStart..<rowEnd).reduce(CGFloat(0)) { max($0, max(0, itemHeight($1, cardWidth))) }
                for col in 0..<(rowEnd - rowStart) {
                    slots.append(CGRect(x: CGFloat(col) * (cardWidth + gap), y: y, width: cardWidth, height: rowHeight))
                }
                y += rowHeight + (rowEnd < end ? gap : 0)
            }
        }
        if let sectionHeaderHeights, !sectionHeaderHeights.isEmpty {
            headerSlots.reserveCapacity(sectionHeaderHeights.count)
            var cursor = 0
            for (sectionIdx, section) in sectionHeaderHeights.enumerated() {
                if sectionIdx > 0 { y += sectionGap }
                let hHeight = max(0, section.headerHeight)
                headerSlots.append(CGRect(x: 0, y: y, width: width, height: hHeight))
                y += hHeight + sectionGap
                let end = min(itemCount, cursor + max(0, section.itemCount))
                appendRows(from: cursor, to: end)
                cursor = end
            }
            if cursor < itemCount { appendRows(from: cursor, to: itemCount) }
        } else {
            appendRows(from: 0, to: itemCount)
        }
        return SlotPlan(headerSlots: headerSlots, slots: slots, totalSize: CGSize(width: width, height: y), columnCount: columns)
    }

    static func interpolateSlots(startSlots: [CGRect], endSlots: [CGRect], progress: CGFloat) -> [CGRect] {
        let p = min(max(progress, 0), 1)
        return zip(startSlots, endSlots).map { s, e in
            CGRect(x: s.minX + (e.minX - s.minX) * p, y: s.minY + (e.minY - s.minY) * p, width: s.width + (e.width - s.width) * p, height: s.height + (e.height - s.height) * p)
        }
    }

    static func captureScrollAnchor(
        in plan: SlotPlan, scrollOffset: CGFloat, viewportHeight: CGFloat,
        topInset: CGFloat = 0, tolerance: CGFloat = 0.5
    ) -> ScrollAnchor? {
        guard !plan.slots.isEmpty, viewportHeight > 0 else { return nil }
        let visibleMinY = scrollOffset - topInset, visibleMaxY = visibleMinY + viewportHeight
        var firstPartial: Int?, firstIntersecting: Int?, index = 0
        while index < plan.slots.count {
            let slot = plan.slots[index], rowMinY = slot.minY, rowMaxY = slot.maxY
            if rowMinY >= visibleMinY - tolerance && rowMaxY <= visibleMaxY + tolerance {
                return ScrollAnchor(itemIndex: index, topOffsetInViewport: max(0, rowMinY - visibleMinY), clippedTopFraction: 0)
            }
            if firstPartial == nil && rowMaxY > visibleMinY + tolerance && rowMinY < visibleMaxY - tolerance { firstPartial = index }
            if firstIntersecting == nil && rowMaxY > visibleMinY && rowMinY < visibleMaxY { firstIntersecting = index }
            index += 1
            while index < plan.slots.count && abs(plan.slots[index].minY - rowMinY) <= 0.5 { index += 1 }
        }
        guard let fallback = firstPartial ?? firstIntersecting else { return nil }
        let slot = plan.slots[fallback]
        if slot.minY < visibleMinY {
            let fraction = slot.height > 0 ? min(max((visibleMinY - slot.minY) / slot.height, 0), 1) : 0
            return ScrollAnchor(itemIndex: fallback, topOffsetInViewport: 0, clippedTopFraction: fraction)
        }
        return ScrollAnchor(itemIndex: fallback, topOffsetInViewport: max(0, slot.minY - visibleMinY), clippedTopFraction: 0)
    }

    static func resolvedScrollOffset(
        for anchor: ScrollAnchor, in plan: SlotPlan,
        topInset: CGFloat = 0, bottomInset: CGFloat = 0, viewportHeight: CGFloat
    ) -> CGFloat? {
        guard anchor.itemIndex >= 0, anchor.itemIndex < plan.slots.count else { return nil }
        let slot = plan.slots[anchor.itemIndex]
        let ideal = topInset + slot.minY + anchor.clippedTopFraction * slot.height - anchor.topOffsetInViewport
        let maxOffset = max(0, topInset + plan.totalSize.height + bottomInset - max(0, viewportHeight))
        return min(max(0, ideal), maxOffset)
    }

    static func resolvedTransitionScrollOffset(
        for anchor: ScrollAnchor, startPlan: SlotPlan, endPlan: SlotPlan, progress: CGFloat,
        topInset: CGFloat = 0, bottomInset: CGFloat = 0,
        startViewportHeight: CGFloat, currentViewportHeight: CGFloat, currentContentHeight: CGFloat? = nil
    ) -> CGFloat? {
        guard let startOffset = resolvedScrollOffset(for: anchor, in: startPlan, topInset: topInset, bottomInset: bottomInset, viewportHeight: startViewportHeight),
              let endOffset = resolvedScrollOffset(for: anchor, in: endPlan, topInset: topInset, bottomInset: bottomInset, viewportHeight: currentViewportHeight)
        else { return nil }
        let p = min(max(progress, 0), 1)
        let interpolated = startOffset + (endOffset - startOffset) * p
        let contentH = currentContentHeight ?? (topInset + startPlan.totalSize.height + (endPlan.totalSize.height - startPlan.totalSize.height) * p + bottomInset)
        return min(max(0, interpolated), max(0, contentH - max(0, currentViewportHeight)))
    }

    private static func estimatedCardMetrics(columns: Int, containerWidth: CGFloat) -> (cols: Int, hoverPad: CGFloat, coverH: CGFloat, minH: CGFloat, maxH: CGFloat) {
        let cols = max(1, columns), gap = WorkbenchControlMetrics.redesignLibraryRecentGridGap
        let hoverPad = WorkbenchControlMetrics.redesignLibraryMediaCardHoverPadding * 2
        let cw = max(WorkbenchControlMetrics.redesignLibraryRecentCardMinWidth, (max(0, containerWidth) - CGFloat(cols - 1) * gap) / CGFloat(cols))
        let coverH = max(0, cw - hoverPad) / WorkbenchControlMetrics.redesignLibraryCoverAspectRatio
        let lineH = MediaCardTitleWidthEstimator.singleLineHeightDelta
        return (cols, hoverPad, coverH, coverH + hoverPad + WorkbenchControlMetrics.redesignSpacing2 + lineH, coverH + hoverPad + WorkbenchLibraryMetrics.recentCardGap * 2 + lineH * 2 + 22)
    }

    private static func estimatedSectionHeight(
        itemCount: Int, sectionItemCounts: [Int], cols: Int, cardHeight: CGFloat, headerHeight: CGFloat, targetIndex: Int? = nil
    ) -> (total: CGFloat, targetRowY: CGFloat?) {
        let gap = WorkbenchControlMetrics.redesignLibraryRecentGridGap, sectionGap = WorkbenchControlMetrics.redesignSpacing3
        var y: CGFloat = 0, targetRowY: CGFloat?, rem = targetIndex ?? -1
        for (i, raw) in (sectionItemCounts.isEmpty ? [itemCount] : sectionItemCounts).enumerated() {
            if i > 0 { y += sectionGap }
            if !sectionItemCounts.isEmpty { y += headerHeight + sectionGap }
            let count = max(0, raw), rows = (count + cols - 1) / cols
            if targetIndex != nil, targetRowY == nil, rem < count { targetRowY = y + CGFloat(rem / cols) * (cardHeight + gap) }
            rem -= count
            if rows > 0 { y += CGFloat(rows) * cardHeight + CGFloat(rows - 1) * gap }
        }
        return (y, targetRowY)
    }

    static func pixelAlignedScrollOffset(_ offset: CGFloat, maxOffset: CGFloat, backingScaleFactor: CGFloat = 2) -> CGFloat {
        let clampedMax = max(0, maxOffset)
        let clamped = min(max(0, offset), clampedMax)
        let scale = (backingScaleFactor.isFinite && backingScaleFactor > 0) ? backingScaleFactor : 2
        return min(max(0, (clamped * scale).rounded() / scale), clampedMax)
    }

    static func shouldUpdateScrollAnchor(currentOffset: CGFloat, lastSyncedOffset: CGFloat?, threshold: CGFloat = 1.0) -> Bool {
        lastSyncedOffset.map { abs(currentOffset - $0) > threshold } ?? true
    }

    static func estimatedAnchorVisibleMinY(
        anchor: ScrollAnchor, itemCount: Int, sectionItemCounts: [Int] = [], referencePlan: SlotPlan? = nil,
        targetColumns: Int, targetContainerWidth: CGFloat,
        topInset: CGFloat = 0, bottomInset: CGFloat = 0, viewportHeight: CGFloat
    ) -> CGFloat? {
        guard itemCount > 0, anchor.itemIndex >= 0, anchor.itemIndex < itemCount else { return nil }
        if let ref = referencePlan, ref.slots.count == itemCount, ref.columnCount == targetColumns, abs(ref.totalSize.width - targetContainerWidth) <= 0.5,
           let exact = resolvedScrollOffset(for: anchor, in: ref, topInset: topInset, bottomInset: bottomInset, viewportHeight: viewportHeight)
        { return exact - topInset }
        let m = estimatedCardMetrics(columns: targetColumns, containerWidth: targetContainerWidth)
        let estCardH: CGFloat = if let ref = referencePlan, anchor.itemIndex < ref.slots.count {
            m.coverH + max(0, ref.slots[anchor.itemIndex].height - max(0, ref.slots[anchor.itemIndex].width - m.hoverPad) / WorkbenchControlMetrics.redesignLibraryCoverAspectRatio)
        } else { m.minH }
        let totals = estimatedSectionHeight(itemCount: itemCount, sectionItemCounts: sectionItemCounts, cols: m.cols, cardHeight: estCardH, headerHeight: 20, targetIndex: anchor.itemIndex)
        guard let rowY = totals.targetRowY else { return nil }
        let ideal = topInset + rowY + anchor.clippedTopFraction * estCardH - anchor.topOffsetInViewport
        return min(max(0, ideal), max(0, topInset + totals.total + bottomInset - max(0, viewportHeight))) - topInset
    }

    static func visibleItemRange(in plan: SlotPlan, minY: CGFloat, maxY: CGFloat) -> ClosedRange<Int>? {
        let slots = plan.slots
        guard !slots.isEmpty, minY.isFinite, maxY.isFinite, maxY > minY else { return nil }
        var lo = 0, hi = slots.count
        while lo < hi { let mid = (lo + hi) >> 1; if slots[mid].maxY > minY { hi = mid } else { lo = mid + 1 } }
        let first = lo
        guard first < slots.count else { return nil }
        lo = first; hi = slots.count
        while lo < hi { let mid = (lo + hi) >> 1; if slots[mid].minY < maxY { lo = mid + 1 } else { hi = mid } }
        return first <= lo - 1 ? first...(lo - 1) : nil
    }

    static let defaultPrewarmWindowSize = CGSize(width: AppShellLayout.defaultWindowWidth, height: 720)

    static func firstScreenVisibleItemRange(
        itemCount: Int, sectionItemCounts: [Int] = [], windowSize: CGSize, surface: LibraryMediaCardGridSurface,
        isWorkbenchDockedSidebarVisible: Bool = false, topChromeHeight: CGFloat = 0,
        targetIndex: Int? = nil, alignsTargetToTop: Bool = true
    ) -> ClosedRange<Int>? {
        guard itemCount > 0 else { return nil }
        let resolvedSize = (windowSize.width.isFinite && windowSize.width > 0 && windowSize.height.isFinite && windowSize.height > 0)
            ? windowSize : defaultPrewarmWindowSize
        let width = containerWidth(windowWidth: resolvedSize.width, surface: surface, isWorkbenchDockedSidebarVisible: isWorkbenchDockedSidebarVisible)
        let maxColumns = (surface == .workbench && isWorkbenchDockedSidebarVisible)
            ? WorkbenchControlMetrics.redesignLibraryRecentGridMaxColumnsWithSidebar
            : WorkbenchControlMetrics.redesignLibraryRecentGridMaxColumnsWithoutSidebar
        let columns = gridColumnCount(containerWidth: width, maxColumns: maxColumns)
        let viewportHeight = max(0, estimatedViewportHeight(windowHeight: resolvedSize.height, surface: surface) - max(0, topChromeHeight))
        guard viewportHeight > 0 else { return nil }
        var minY: CGFloat = 0
        if let targetIndex, (0..<itemCount).contains(targetIndex) {
            let m = estimatedCardMetrics(columns: columns, containerWidth: width)
            let totals = estimatedSectionHeight(itemCount: itemCount, sectionItemCounts: sectionItemCounts, cols: m.cols, cardHeight: m.minH, headerHeight: 19, targetIndex: targetIndex)
            if let targetRowY = totals.targetRowY {
                let maxOffset = max(0, totals.total - viewportHeight)
                if alignsTargetToTop { minY = min(max(0, targetRowY), maxOffset) }
                else if targetRowY + m.minH > viewportHeight { minY = min(max(0, targetRowY + m.minH - viewportHeight), maxOffset) }
            }
        }
        return activeItemRange(
            itemCount: itemCount, sectionItemCounts: sectionItemCounts, columns: columns, containerWidth: width,
            viewportBand: LibraryGridViewportBand(minY: minY, maxY: minY + viewportHeight), includesBuffer: false
        )
    }

    static func firstScreenVisibleCoverKeys<Item>(
        in items: [Item], timestamp: ((Item) -> String?)? = nil, windowSize: CGSize, surface: LibraryMediaCardGridSurface,
        isWorkbenchDockedSidebarVisible: Bool = false, topChromeHeight: CGFloat = 0,
        targetIndex: Int? = nil, alignsTargetToTop: Bool = true, coverKey: (Item) -> LibraryCoverImageKey?
    ) -> [LibraryCoverImageKey] {
        let (ordered, sectionCounts): ([Item], [Int]) = if let timestamp {
            { let g = RecentTimeSection.group(items, timestamp: timestamp); return (g.flatMap(\.items), g.map(\.items.count)) }()
        } else { (items, []) }
        guard let range = firstScreenVisibleItemRange(
            itemCount: ordered.count, sectionItemCounts: sectionCounts, windowSize: windowSize, surface: surface,
            isWorkbenchDockedSidebarVisible: isWorkbenchDockedSidebarVisible, topChromeHeight: topChromeHeight,
            targetIndex: targetIndex, alignsTargetToTop: alignsTargetToTop
        ) else { return [] }
        return ordered[range].compactMap(coverKey)
    }

    static func activeItemRange(
        itemCount: Int, sectionItemCounts: [Int] = [], columns: Int, containerWidth: CGFloat,
        viewportBand: LibraryGridViewportBand?, extraViewportHeight: CGFloat = 0, anchorOffsetHint: CGFloat? = nil,
        includesBuffer: Bool = true
    ) -> ClosedRange<Int>? {
        guard itemCount > 0 else { return nil }
        let m = estimatedCardMetrics(columns: columns, containerWidth: containerWidth)
        guard let band = viewportBand else {
            let prewarmCount = max(LibraryCoverImagePipeline.firstScreenPrewarmLimit, ((LibraryCoverImagePipeline.firstScreenPrewarmLimit + m.cols - 1) / m.cols + 1) * m.cols)
            return 0...min(itemCount - 1, prewarmCount - 1)
        }
        let gap = WorkbenchControlMetrics.redesignLibraryRecentGridGap, sectionGap = WorkbenchControlMetrics.redesignSpacing3
        let minStride = m.minH + gap, maxStride = m.maxH + gap
        let minTotalH = extraViewportHeight > 0 ? estimatedSectionHeight(itemCount: itemCount, sectionItemCounts: sectionItemCounts, cols: m.cols, cardHeight: m.minH, headerHeight: 19).total : 0
        let vpH = max(0, band.maxY - max(0, band.minY)) + max(0, extraViewportHeight)
        let baseMinY = anchorOffsetHint.map { max(0, $0) } ?? band.minY
        let baseMaxY = anchorOffsetHint != nil ? (baseMinY + vpH) : (band.maxY + max(0, extraViewportHeight))
        let clampedMinY = extraViewportHeight > 0 ? min(baseMinY, max(0, minTotalH - vpH)) : baseMinY
        let buffer: CGFloat = includesBuffer ? max(140, maxStride) * 1.5 : 0
        let minBuf = clampedMinY - buffer, maxBuf = max(baseMaxY, clampedMinY + vpH) + buffer
        guard maxBuf >= 0 else { return nil }
        var minY: CGFloat = 0, maxY: CGFloat = 0, cursor = 0, first: Int?, last: Int?
        for (i, raw) in (sectionItemCounts.isEmpty ? [itemCount] : sectionItemCounts).enumerated() {
            if i > 0 { minY += sectionGap; maxY += sectionGap }
            if !sectionItemCounts.isEmpty { minY += 19 + sectionGap; maxY += 22 + sectionGap }
            let count = min(max(0, raw), itemCount - cursor), rows = (count + m.cols - 1) / m.cols
            if rows > 0 {
                if maxY + CGFloat(rows - 1) * maxStride + m.maxH >= minBuf && minY <= maxBuf {
                    let maxRow = CGFloat(rows - 1)
                    let r0 = Int(min(max(0, floor((minBuf - maxY - m.maxH) / maxStride)), maxRow))
                    let r1 = Int(min(max(CGFloat(r0), floor((maxBuf - minY) / minStride)), maxRow))
                    first = first ?? (cursor + r0 * m.cols)
                    last = min(cursor + count - 1, cursor + (r1 + 1) * m.cols - 1)
                }
                minY += CGFloat(rows) * m.minH + CGFloat(rows - 1) * gap
                maxY += CGFloat(rows) * m.maxH + CGFloat(rows - 1) * gap
            }
            cursor += count
        }
        return first.flatMap { f in last.map { f...$0 } }
    }

    static func resolvedRequiredItemRange(
        itemCount: Int, sectionItemCounts: [Int], surface: LibraryMediaCardGridSurface,
        isWorkbenchDockedSidebarVisible: Bool, isInDiscreteTransition: Bool,
        startColumns: Int, startWidth: CGFloat, endColumns: Int, endWidth: CGFloat,
        heightDelta: CGFloat = 0, viewportBand: LibraryGridViewportBand?,
        usesStartAnchorHint: Bool = false,
        estimatedVisibleMinY: (_ targetColumns: Int, _ targetContainerWidth: CGFloat, _ extraViewportHeight: CGFloat) -> CGFloat?
    ) -> ClosedRange<Int>? {
        func merge(_ a: ClosedRange<Int>?, _ b: ClosedRange<Int>?) -> ClosedRange<Int>? {
            guard let a else { return b }; guard let b else { return a }
            return min(a.lowerBound, b.lowerBound)...max(a.upperBound, b.upperBound)
        }
        let startHint = usesStartAnchorHint ? estimatedVisibleMinY(startColumns, startWidth, 0) : nil
        var combined = activeItemRange(itemCount: itemCount, sectionItemCounts: sectionItemCounts, columns: startColumns, containerWidth: startWidth, viewportBand: viewportBand, anchorOffsetHint: startHint)
        if endColumns != startColumns || heightDelta > 0 {
            let endHint = estimatedVisibleMinY(endColumns, endWidth, heightDelta)
            combined = merge(combined, activeItemRange(itemCount: itemCount, sectionItemCounts: sectionItemCounts, columns: endColumns, containerWidth: endWidth, viewportBand: viewportBand, extraViewportHeight: heightDelta, anchorOffsetHint: endHint))
        }
        if !isInDiscreteTransition, surface == .workbench, isWorkbenchDockedSidebarVisible {
            let collapsedWidth = startWidth + AppShellLayout.sidebarWidth
            let collapsedCols = gridColumnCount(containerWidth: collapsedWidth, maxColumns: WorkbenchControlMetrics.redesignLibraryRecentGridMaxColumnsWithoutSidebar)
            if collapsedCols > startColumns {
                let collapsedHint = estimatedVisibleMinY(collapsedCols, collapsedWidth, 0)
                combined = merge(combined, activeItemRange(itemCount: itemCount, sectionItemCounts: sectionItemCounts, columns: collapsedCols, containerWidth: collapsedWidth, viewportBand: viewportBand, anchorOffsetHint: collapsedHint))
            }
        }
        return combined
    }
}

@MainActor
final class LibraryGridScrollCoordinator: Equatable {
    typealias Grid = LibraryMediaCardGridLayout
    private(set) var anchor: Grid.ScrollAnchor?
    private(set) var isApplyingProgrammaticScroll = false
    private(set) var datasetIdentityToken: UInt64 = 0
    private(set) var datasetLayoutToken: UInt64 = 0
    var currentSteadyPlan: Grid.SlotPlan? { steadyPlan }
    var activeTransition: DiscreteSizeTransition? { transition?.spec }
    weak var observerView: LibraryGridViewportObserver.ObserverView?

    private var lastItemsBox: Any?, lastItemIDsBox: Any?, sections: [LibraryGridSection] = [], itemTitles: [String]?
    private var steadyPlan: Grid.SlotPlan?
    private var pendingAnchorSample: (scrollOffset: CGFloat, viewportHeight: CGFloat, topInset: CGFloat)?
    private var transition: (spec: DiscreteSizeTransition, start: Grid.SlotPlan, end: Grid.SlotPlan, progress: CGFloat, width: CGFloat, equal: Bool, startViewportH: CGFloat?)?
    private var lastSyncedSteady: (width: CGFloat, columns: Int)?
    private var lastGeometry: (clip: CGSize, doc: CGSize)?
    private var lastSyncedScrollOffset: CGFloat?
    private var pendingScrollTarget: (requestID: UUID, onConsumed: @MainActor () -> Void)?
    private(set) var lastHandledScrollTargetRequestID: UUID?
    var hasPendingScrollTarget: Bool { pendingScrollTarget != nil }
    private var settlingToken: UInt64 = 0
    private var needsScrollSync = false, pendingFallbackSync = false, needsPostTransitionBandReport = false
    private var isWindowFrozen: Bool { (observerView?.window as? CueSeekerWindow)?.isSizeTransitionFrozen() == true }
    #if DEBUG
    var debugSurfaceLabel = "workbench_grid"
    var debugItemCount = 0
    var debugIsWindowed = false
    var debugIsGridDiagnosticsActive = false
    var debugEvalTracker = DebugGridEvaluationTracker()
    #endif

    nonisolated static func == (lhs: LibraryGridScrollCoordinator, rhs: LibraryGridScrollCoordinator) -> Bool { lhs === rhs }

    func syncDataset<Item: Identifiable & Equatable>(items: [Item], sections: [LibraryGridSection], itemTitles: [String]? = nil) {
        if let prevItems = lastItemsBox as? [Item], prevItems == items, self.sections == sections, self.itemTitles == itemTitles { return }
        syncDataset(itemIDs: items.map(\.id), sections: sections, itemTitles: itemTitles)
        lastItemsBox = items
    }

    func syncDataset<ID: Hashable>(itemIDs: [ID], sections: [LibraryGridSection], itemTitles: [String]? = nil) {
        lastItemsBox = nil
        let identityChanged = (lastItemIDsBox as? [ID]).map { $0 != itemIDs || self.sections != sections }
            ?? (!itemIDs.isEmpty || !sections.isEmpty || datasetLayoutToken == 0)
        guard identityChanged || self.itemTitles != itemTitles else { return }
        lastItemIDsBox = itemIDs; self.sections = sections; self.itemTitles = itemTitles; datasetLayoutToken &+= 1
        guard identityChanged else { return }
        datasetIdentityToken &+= 1
        anchor = nil; pendingAnchorSample = nil; steadyPlan = nil; transition = nil
        lastSyncedSteady = nil; lastGeometry = nil; lastSyncedScrollOffset = nil
        pendingScrollTarget = nil
        settlingToken = 0; needsScrollSync = false; needsPostTransitionBandReport = false
        #if DEBUG
        debugEvalTracker.reset()
        #endif
    }

    func stageScrollTarget(
        requestID: UUID,
        itemIndex: Int,
        onConsumed: @escaping @MainActor () -> Void
    ) {
        guard requestID != lastHandledScrollTargetRequestID,
              pendingScrollTarget?.requestID != requestID
        else {
            return
        }
        pendingAnchorSample = nil
        anchor = Grid.ScrollAnchor(
            itemIndex: itemIndex,
            topOffsetInViewport: 0,
            clippedTopFraction: 0
        )
        pendingScrollTarget = (requestID, onConsumed)
        needsScrollSync = true
        syncScrollIfNeeded()
        if needsScrollSync {
            scheduleFallbackSyncIfNeeded()
        }
    }

    func recordSteadyLayout(plan: Grid.SlotPlan) {
        guard plan.totalSize.width > 0 else { return }
        let prev = transition; transition = nil
        let resizedFromSynced = lastSyncedSteady.map { abs(plan.totalSize.width - $0.width) > 0.05 || plan.columnCount != $0.columns } ?? false
        let resizedFromSteady = steadyPlan.map { abs(plan.totalSize.width - $0.totalSize.width) > 0.05 || plan.columnCount != $0.columnCount } ?? false
        if resizedFromSynced || resizedFromSteady { materializePendingAnchorIfNeeded() }
        steadyPlan = plan
        if prev != nil { needsPostTransitionBandReport = true }
        if prev?.equal == false || resizedFromSynced { needsScrollSync = true }
        if pendingScrollTarget != nil && needsScrollSync {
            syncScrollIfNeeded()
        }
        if needsScrollSync || anchor == nil || lastSyncedSteady == nil || needsPostTransitionBandReport { scheduleFallbackSyncIfNeeded() }
    }

    func recordTransitionLayout(
        transition spec: DiscreteSizeTransition, startPlan: Grid.SlotPlan, endPlan: Grid.SlotPlan,
        progress: CGFloat, hasEqualEndpoints: Bool, layoutWidth: CGFloat
    ) {
        guard layoutWidth > 0 else { return }
        let isSame = transition?.spec == spec
        if !isSame {
            needsPostTransitionBandReport = false
            materializePendingAnchorIfNeeded(using: steadyPlan ?? startPlan)
            if anchor == nil, let v = observerView, let sv = v.enclosingScrollView, let dv = sv.documentView { captureAnchor(sv, dv, v, startPlan) }
        }
        let equal = isSame ? (transition!.equal && hasEqualEndpoints) : hasEqualEndpoints
        transition = (spec, startPlan, endPlan, progress, layoutWidth, equal, isSame ? transition?.startViewportH : observerView?.currentViewportHeight)
        if !equal { needsScrollSync = true; scheduleFallbackSyncIfNeeded() }
    }

    func estimatedVisibleMinY(itemCount: Int, sectionItemCounts: [Int], targetColumns: Int, targetContainerWidth: CGFloat, extraViewportHeight: CGFloat = 0, fallbackViewportHeight: CGFloat = 0) -> CGFloat? {
        materializePendingAnchorIfNeeded()
        guard let anchor else { return nil }
        let ref = (transition?.end).flatMap { $0.columnCount == targetColumns && abs($0.totalSize.width - targetContainerWidth) <= 0.5 ? $0 : nil } ?? steadyPlan
        let insets = (observerView?.enclosingScrollView?.documentView).flatMap { observerView?.verticalInsets(in: $0) } ?? (top: 0, bottom: 0)
        let observedViewportHeight = observerView?.currentViewportHeight ?? 0
        let baseViewportHeight = observedViewportHeight > 0 ? observedViewportHeight : fallbackViewportHeight
        return Grid.estimatedAnchorVisibleMinY(
            anchor: anchor, itemCount: itemCount, sectionItemCounts: sectionItemCounts, referencePlan: ref,
            targetColumns: targetColumns, targetContainerWidth: targetContainerWidth,
            topInset: insets.top, bottomInset: insets.bottom, viewportHeight: max(0, baseViewportHeight + max(0, extraViewportHeight))
        )
    }

    @discardableResult
    func noteGeometryChanged(clip: CGSize?, doc: CGSize?, gridWidth: CGFloat?) -> Bool {
        let changed = (clip.flatMap { n in lastGeometry.map { abs($0.clip.width - n.width) > 0.05 || abs($0.clip.height - n.height) > 0.05 } } ?? false)
            || (doc.flatMap { n in lastGeometry.map { abs($0.doc.width - n.width) > 0.05 } } ?? false)
            || (gridWidth.flatMap { n in lastSyncedSteady.map { abs($0.width - n) > 0.05 } } ?? false)
        guard changed else { return false }
        materializePendingAnchorIfNeeded()
        settlingToken = settlingToken == .max ? 1 : settlingToken + 1
        let token = settlingToken
        DispatchQueue.main.async { [weak self] in if let self, self.settlingToken == token { self.settlingToken = 0 } }
        return true
    }

    @discardableResult
    func recordPendingScrollAnchorSample(scrollOffset: CGFloat, viewportHeight: CGFloat, topInset: CGFloat) -> Bool {
        guard !isApplyingProgrammaticScroll, transition == nil, !needsScrollSync, settlingToken == 0,
              steadyPlan != nil, viewportHeight > 0,
              pendingAnchorSample != nil || Grid.shouldUpdateScrollAnchor(currentOffset: scrollOffset, lastSyncedOffset: lastSyncedScrollOffset)
        else { return false }
        pendingAnchorSample = (scrollOffset, viewportHeight, topInset)
        return true
    }

    @discardableResult
    func materializePendingAnchorIfNeeded(using planOverride: Grid.SlotPlan? = nil) -> Bool {
        guard let sample = pendingAnchorSample, let plan = planOverride ?? steadyPlan else { return false }
        commitCapturedAnchor(in: plan, scrollOffset: sample.scrollOffset, viewportHeight: sample.viewportHeight, topInset: sample.topInset)
        return true
    }

    @discardableResult
    func handleClipBoundsChanged(in scrollView: NSScrollView, documentView: NSView, observerView: LibraryGridViewportObserver.ObserverView) -> Bool {
        let clipSize = scrollView.contentView.bounds.size, docSize = documentView.frame.size
        guard !isApplyingProgrammaticScroll, transition == nil, !needsScrollSync, settlingToken == 0,
              !isWindowFrozen, observerView.window?.inLiveResize != true,
              let plan = steadyPlan, observerView.bounds.width > 0, abs(plan.totalSize.width - observerView.bounds.width) <= 0.5,
              clipSize.height > 0, docSize.height > 0,
              !noteGeometryChanged(clip: clipSize, doc: docSize, gridWidth: observerView.bounds.width),
              lastGeometry.map({ abs($0.doc.height - docSize.height) <= 0.05 }) ?? true
        else { return false }
        let vpH = scrollView.documentVisibleRect.height
        guard vpH > 0 else { return false }
        let offset = min(max(0, scrollView.scrollbarVerticalOffset()), max(0, docSize.height - vpH))
        guard recordPendingScrollAnchorSample(scrollOffset: offset, viewportHeight: vpH, topInset: observerView.verticalInsets(in: documentView).top) else { return false }
        lastGeometry = (clipSize, docSize)
        return true
    }

    func syncScrollIfNeeded(allowStaleFrameFallback: Bool = false, forceReapplyTransition: Bool = false) {
        guard let observerView, observerView.window != nil, observerView.superview != nil,
              observerView.bounds.width > 0, observerView.bounds.height > 0,
              let scrollView = observerView.enclosingScrollView, let documentView = scrollView.documentView
        else { return }
        let clipSize = scrollView.contentView.bounds.size, docSize = documentView.frame.size
        guard clipSize.height > 0, docSize.height > 0 else { return }
        let maxOffset = max(0, docSize.height - clipSize.height)
        if let synced = lastSyncedScrollOffset, synced > maxOffset { lastSyncedScrollOffset = maxOffset }
        let needsBaseline = transition == nil && steadyPlan != nil && (anchor == nil || lastSyncedSteady == nil)
        guard needsBaseline || needsScrollSync || forceReapplyTransition || needsPostTransitionBandReport else { lastGeometry = (clipSize, docSize); return }

        let expected: (w: CGFloat, h: CGFloat)? = transition.map {
            ($0.width, max(0, $0.equal ? $0.start.totalSize.height : $0.start.totalSize.height + ($0.end.totalSize.height - $0.start.totalSize.height) * min(max($0.progress, 0), 1)))
        } ?? steadyPlan.map { ($0.totalSize.width, $0.totalSize.height) }
        guard let expected else { return }
        let observerMatches = abs(observerView.bounds.width - expected.w) <= 0.5 && abs(observerView.bounds.height - expected.h) <= 0.5
        guard allowStaleFrameFallback || observerMatches else { return }

        materializePendingAnchorIfNeeded()
        var didReachTarget = true
        if anchor == nil, transition == nil, let plan = steadyPlan {
            captureAnchor(scrollView, documentView, observerView, plan)
        } else if needsScrollSync || forceReapplyTransition, let anchor {
            let insets = observerView.verticalInsets(in: documentView)
            let target: CGFloat? = if let t = transition {
                t.equal ? nil : Grid.resolvedTransitionScrollOffset(for: anchor, startPlan: t.start, endPlan: t.end, progress: t.progress, topInset: insets.top, bottomInset: insets.bottom, startViewportHeight: t.startViewportH ?? clipSize.height, currentViewportHeight: clipSize.height, currentContentHeight: docSize.height)
            } else if pendingScrollTarget != nil, let plan = steadyPlan, plan.slots.indices.contains(anchor.itemIndex) {
                {
                    let slot = plan.slots[anchor.itemIndex]
                    let maxTarget = max(0, insets.top + plan.totalSize.height + insets.bottom - clipSize.height)
                    let raw = PlaybackMediaSelectionStore.targetScrollOffsetY(
                        for: CGRect(x: slot.minX, y: insets.top + slot.minY, width: slot.width, height: slot.height),
                        isFirstRow: slot.minY <= 0.5,
                        currentOffsetY: maxTarget,
                        viewportHeight: clipSize.height,
                        topPadding: scrollView.workbenchAccessibilityRevealInsets.top,
                        bottomPadding: scrollView.workbenchAccessibilityRevealInsets.bottom
                    )
                    return raw.map { min(max(0, $0), maxTarget) } ?? maxTarget
                }()
            } else {
                steadyPlan.flatMap { Grid.resolvedScrollOffset(for: anchor, in: $0, topInset: insets.top, bottomInset: insets.bottom, viewportHeight: clipSize.height) }
            }
            if let target {
                let aligned = Grid.pixelAlignedScrollOffset(target, maxOffset: maxOffset, backingScaleFactor: observerView.window?.backingScaleFactor ?? 2)
                if abs(aligned - scrollView.scrollbarVerticalOffset()) > 0.25 {
                    isApplyingProgrammaticScroll = true
                    #if DEBUG
                    if debugIsGridDiagnosticsActive {
                        DebugGridScrollDiagnostics.recordProgrammaticScrollWrite()
                    }
                    #endif
                    CATransaction.begin(); CATransaction.setDisableActions(true)
                    scrollView.setScrollbarVerticalOffset(aligned)
                    CATransaction.commit()
                    isApplyingProgrammaticScroll = false
                }
                let actual = scrollView.scrollbarVerticalOffset()
                lastSyncedScrollOffset = actual
                didReachTarget = abs(actual - aligned) <= 0.5 && target <= maxOffset + 0.5
            }
        }
        if observerMatches && didReachTarget {
            needsScrollSync = false
            if transition == nil, let plan = steadyPlan {
                lastSyncedSteady = (plan.totalSize.width, plan.columnCount)
                if let pendingTarget = pendingScrollTarget {
                    pendingScrollTarget = nil
                    lastHandledScrollTargetRequestID = pendingTarget.requestID
                    captureAnchor(scrollView, documentView, observerView, plan)
                    observerView.reportViewportRangeIfNeeded(allowSync: false)
                    DispatchQueue.main.async {
                        pendingTarget.onConsumed()
                    }
                }
            }
        }
        lastGeometry = (clipSize, docSize)
        if needsPostTransitionBandReport, transition == nil, !isWindowFrozen {
            needsPostTransitionBandReport = false; observerView.reportViewportRangeIfNeeded(allowSync: false)
        }
    }

    private func captureAnchor(_ scrollView: NSScrollView, _ documentView: NSView, _ observerView: LibraryGridViewportObserver.ObserverView, _ plan: Grid.SlotPlan) {
        let vpH = scrollView.documentVisibleRect.height, docH = documentView.frame.height
        guard vpH > 0, docH > 0 else { return }
        let offset = min(max(0, scrollView.scrollbarVerticalOffset()), max(0, docH - vpH))
        commitCapturedAnchor(in: plan, scrollOffset: offset, viewportHeight: vpH, topInset: observerView.verticalInsets(in: documentView).top)
    }

    private func commitCapturedAnchor(in plan: Grid.SlotPlan, scrollOffset: CGFloat, viewportHeight: CGFloat, topInset: CGFloat) {
        pendingAnchorSample = nil
        anchor = Grid.captureScrollAnchor(in: plan, scrollOffset: scrollOffset, viewportHeight: viewportHeight, topInset: topInset)
        lastSyncedScrollOffset = scrollOffset
        #if DEBUG
        if debugIsGridDiagnosticsActive { DebugGridScrollDiagnostics.recordAnchorCapture() }
        #endif
    }

    private func scheduleFallbackSyncIfNeeded() {
        guard !pendingFallbackSync else { return }
        pendingFallbackSync = true
        DispatchQueue.main.async { [weak self] in guard let self else { return }; self.pendingFallbackSync = false; self.syncScrollIfNeeded(allowStaleFrameFallback: true) }
    }

    func revealItemSynchronously(at index: Int, isFirstRow: Bool) {
        guard let plan = currentSteadyPlan, plan.slots.indices.contains(index),
              let observerView, observerView.window != nil, observerView.superview != nil,
              let scrollView = observerView.enclosingScrollView, let documentView = scrollView.documentView
        else { return }
        let visibleRect = scrollView.documentVisibleRect
        let viewportHeight = visibleRect.height, contentHeight = documentView.frame.height
        guard viewportHeight > 0, contentHeight > 0 else { return }
        let slot = plan.slots[index]
        let itemFrame = CGRect(x: slot.minX, y: observerView.verticalInsets(in: documentView).top + slot.minY, width: slot.width, height: slot.height)
        let currentOffset = scrollView.scrollbarVerticalOffset(visibleRect: visibleRect, documentView: documentView)
        let revealInsets = scrollView.workbenchAccessibilityRevealInsets
        guard let rawTarget = PlaybackMediaSelectionStore.targetScrollOffsetY(
            for: itemFrame, isFirstRow: isFirstRow, currentOffsetY: currentOffset,
            viewportHeight: viewportHeight, topPadding: revealInsets.top, bottomPadding: revealInsets.bottom
        ) else { return }
        let clampedTarget = min(max(0, rawTarget), max(0, contentHeight - viewportHeight))
        guard abs(clampedTarget - currentOffset) > 0.25 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        scrollView.setScrollbarVerticalOffset(clampedTarget)
        CATransaction.commit()
    }
}

struct LibraryGridViewportBand: Equatable {
    let minY: CGFloat
    let maxY: CGFloat
}

struct LibraryGridViewportConfig: Equatable {
    let datasetToken: UInt64
    let itemCount: Int
    let sectionItemCounts: [Int]
    let isWindowed, tracksViewport, isWorkbenchDockedSidebarVisible: Bool
    let surface: LibraryMediaCardGridSurface
    let steadyContainerWidth: CGFloat

    static let empty = LibraryGridViewportConfig(
        datasetToken: 0, itemCount: 0, sectionItemCounts: [], isWindowed: false, tracksViewport: false,
        isWorkbenchDockedSidebarVisible: false, surface: .workbench, steadyContainerWidth: 0
    )
}

struct LibraryGridScrollTarget<ID: Hashable> {
    let requestID: UUID
    let itemID: ID
    let onConsumed: @MainActor () -> Void
}

struct LibraryOverviewGrid<Data: RandomAccessCollection, ItemContent: View>: View where Data.Element: Identifiable & Equatable {
    private static var rowWindowingItemThreshold: Int { 64 }
    private struct IndexedEntry: Identifiable, Equatable { let index: Int; let element: Data.Element; var id: Data.Element.ID { element.id } }
    private struct CommittedViewportState: Equatable { let datasetToken: UInt64; let activeRange: ClosedRange<Int>; let revision: UInt64 }
    private final class ResidencyBox { var state: (datasetToken: UInt64, range: ClosedRange<Int>)?; var lastAppliedRevision: UInt64 = 0 }

    @Environment(\.interfaceLayers) private var interfaceLayers
    @Environment(\.interfaceLayerContext) private var layerContext
    @Environment(\.isWorkbenchSidebarVisible) private var isWorkbenchSidebarVisible
    @Environment(\.workbenchDiscreteSizeTransition) private var discreteSizeTransition
    @Environment(\.isLibraryCoverDecodeActive) private var isParentCoverDecodeActive
    @Environment(\.libraryCardContextMenuAnchorOwner) private var anchorMenuOwnerID
    @Environment(\.libraryGridScrollCoordinator) private var injectedScrollCoordinator
    #if DEBUG
    @Environment(\.workbenchDiagnosticSurfaceLabel) private var diagnosticSurfaceLabel
    #endif
    @State private var committedViewportState: CommittedViewportState?
    @State private var residencyBox = ResidencyBox()
    @State private var ownedScrollCoordinator = LibraryGridScrollCoordinator()
    private var scrollCoordinator: LibraryGridScrollCoordinator {
        injectedScrollCoordinator ?? ownedScrollCoordinator
    }
    private let items: [Data.Element]
    private let sections: [LibraryGridSection]
    private let pinnedCardID: String?
    private let itemTitles: [String]?
    private let scrollTarget: LibraryGridScrollTarget<Data.Element.ID>?
    private let content: (Data.Element) -> ItemContent

    init(
        items: Data,
        sections: [LibraryGridSection]? = nil,
        pinnedCardID: String? = nil,
        itemTitle: ((Data.Element) -> String)? = nil,
        scrollTarget: LibraryGridScrollTarget<Data.Element.ID>? = nil,
        @ViewBuilder content: @escaping (Data.Element) -> ItemContent
    ) {
        let resolvedItems = Array(items)
        self.items = resolvedItems
        self.sections = sections ?? []
        self.pinnedCardID = pinnedCardID
        self.itemTitles = itemTitle.map { resolvedItems.map($0) }
        self.scrollTarget = scrollTarget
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
        guard let windowWidth = interfaceLayers?.window?.frame.width else { return 0 }
        return LibraryMediaCardGridLayout.containerWidth(
            windowWidth: windowWidth,
            surface: gridSurface,
            isWorkbenchDockedSidebarVisible: isWorkbenchDockedSidebarVisible
        )
    }
    private var steadyColumnCount: Int {
        LibraryMediaCardGridLayout.gridColumnCount(containerWidth: resolvedSteadyWidth, maxColumns: maxColumns)
    }
    private var estimatedInitialViewportBand: LibraryGridViewportBand? {
        guard let window = interfaceLayers?.window else { return nil }
        let windowHeight = window.contentView?.bounds.height ?? window.frame.height
        let estimatedH = LibraryMediaCardGridLayout.estimatedViewportHeight(windowHeight: windowHeight, surface: gridSurface)
        guard estimatedH > 0 else { return nil }
        return LibraryGridViewportBand(minY: 0, maxY: estimatedH)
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
        guard endpoints.startCols != endpoints.endCols || abs(endpoints.endWidth - endpoints.startWidth) > 0.5 else {
            return nil
        }
        let narrowerCard = min(
            cardWidth(containerWidth: endpoints.startWidth, columns: endpoints.startCols),
            cardWidth(containerWidth: endpoints.endWidth, columns: endpoints.endCols)
        )
        guard narrowerCard > 0 else { return nil }
        return max(0, narrowerCard - WorkbenchControlMetrics.redesignLibraryMediaCardHoverPadding * 2)
    }

    private func resolvedRequiredItemRange(for endpoints: EndpointMetrics, sectionItemCounts: [Int], viewportBand: LibraryGridViewportBand?) -> ClosedRange<Int>? {
        let heightDelta = discreteSizeTransition.map { max(0, $0.endWindowSize.height - $0.startWindowSize.height) } ?? 0
        let fallbackViewportHeight = viewportBand.map { max(0, $0.maxY - max(0, $0.minY)) } ?? 0
        return LibraryMediaCardGridLayout.resolvedRequiredItemRange(
            itemCount: items.count, sectionItemCounts: sectionItemCounts, surface: gridSurface,
            isWorkbenchDockedSidebarVisible: isWorkbenchDockedSidebarVisible, isInDiscreteTransition: discreteSizeTransition != nil,
            startColumns: endpoints.startCols, startWidth: endpoints.startWidth,
            endColumns: endpoints.endCols, endWidth: endpoints.endWidth, heightDelta: heightDelta, viewportBand: viewportBand,
            usesStartAnchorHint: scrollCoordinator.hasPendingScrollTarget
        ) { cols, width, extraH in
            scrollCoordinator.estimatedVisibleMinY(
                itemCount: items.count, sectionItemCounts: sectionItemCounts,
                targetColumns: cols, targetContainerWidth: width,
                extraViewportHeight: extraH, fallbackViewportHeight: fallbackViewportHeight
            )
        }
    }

    private func isPinnedItem(_ item: Data.Element) -> Bool {
        guard pinnedCardID != nil || anchorMenuOwnerID != nil else { return false }
        let stringID = String(describing: item.id)
        return stringID == pinnedCardID || stringID == anchorMenuOwnerID
    }

    private var usesRowWindowing: Bool {
        items.count > Self.rowWindowingItemThreshold
    }

    private func windowedEntries(activeRange: ClosedRange<Int>?) -> [IndexedEntry] {
        var result: [IndexedEntry] = []
        result.reserveCapacity(min(items.count, (activeRange?.count ?? 24) + 2))
        for (index, item) in items.enumerated() where LibraryGridResidencyRange.includesMountedItem(at: index, activeRange: activeRange, isPinned: isPinnedItem(item)) {
            result.append(IndexedEntry(index: index, element: item))
        }
        if result.isEmpty, let first = items.first { result.append(IndexedEntry(index: 0, element: first)) }
        return result
    }

    var body: some View {
        let _ = scrollCoordinator.syncDataset(items: items, sections: sections, itemTitles: itemTitles)
        let endpoints = activeEndpoints
        let _ = {
            guard let scrollTarget,
                  scrollTarget.requestID != scrollCoordinator.lastHandledScrollTargetRequestID
            else {
                return
            }
            guard let targetIndex = items.firstIndex(where: { $0.id == scrollTarget.itemID }) else {
                let onConsumed = scrollTarget.onConsumed
                DispatchQueue.main.async {
                    onConsumed()
                }
                return
            }
            scrollCoordinator.stageScrollTarget(
                requestID: scrollTarget.requestID,
                itemIndex: targetIndex,
                onConsumed: scrollTarget.onConsumed
            )
        }()
        let datasetIdentityToken = scrollCoordinator.datasetIdentityToken, datasetLayoutToken = scrollCoordinator.datasetLayoutToken
        let sectionItemCounts = sections.map(\.itemCount)
        let isWindowed = usesRowWindowing, tracksViewport = items.count > LibraryCoverImagePipeline.firstScreenPrewarmLimit
        let activeRange: ClosedRange<Int>? = {
            guard isWindowed || tracksViewport else { residencyBox.state = nil; return nil }
            let currentBand = scrollCoordinator.observerView?.liveViewportBand() ?? estimatedInitialViewportBand
            let baseRange: ClosedRange<Int>?
            if let committed = committedViewportState, committed.datasetToken == datasetIdentityToken, committed.revision != residencyBox.lastAppliedRevision {
                baseRange = committed.activeRange; residencyBox.lastAppliedRevision = committed.revision
            } else if let existing = residencyBox.state, existing.datasetToken == datasetIdentityToken {
                baseRange = existing.range
            } else {
                baseRange = resolvedRequiredItemRange(for: endpoints, sectionItemCounts: sectionItemCounts, viewportBand: currentBand)
            }
            let required = (discreteSizeTransition != nil || scrollCoordinator.hasPendingScrollTarget)
                ? resolvedRequiredItemRange(for: endpoints, sectionItemCounts: sectionItemCounts, viewportBand: currentBand)
                : nil
            let resolved = LibraryGridResidencyRange.resolve(previous: baseRange, required: required, itemCount: items.count, allowsReclamation: false)
            residencyBox.state = resolved.map { (datasetIdentityToken, $0) }
            return resolved
        }()
        let decodeActiveIDs: Set<Data.Element.ID>? = {
            guard !isWindowed, tracksViewport, let activeRange, !LibraryGridResidencyRange.isFullCoverage(activeRange, itemCount: items.count) else { return nil }
            let lo = max(0, activeRange.lowerBound), hi = min(items.count - 1, activeRange.upperBound)
            return lo <= hi ? Set(items[lo...hi].map(\.id)) : []
        }()
        let isDiagnosticsActive = !layerContext.isCovered && interfaceLayers?.isCovered(layerContext.layer) != true
        #if DEBUG
        let fallbackSurfaceLabel: String = switch gridSurface {
        case .workbench: "workbench_grid"
        case .playbackOverlay: "playback_overlay_episodes"
        case .commandPanel: "command_panel_grid"
        }
        let _ = {
            scrollCoordinator.debugSurfaceLabel = diagnosticSurfaceLabel ?? fallbackSurfaceLabel
            scrollCoordinator.debugItemCount = items.count
            scrollCoordinator.debugIsWindowed = isWindowed
            scrollCoordinator.debugIsGridDiagnosticsActive = isDiagnosticsActive
            if isDiagnosticsActive {
                // Non-windowed grids share one unified `ForEach(items)` branch with zero `_ConditionalContent` flip.
                let delta = scrollCoordinator.debugEvalTracker.evaluate(activeRange: activeRange, allRowsDecodeActive: true, isWindowed: isWindowed)
                DebugGridScrollDiagnostics.recordGridBodyEvaluation(delta)
            }
        }()
        #endif
        let viewportConfig = LibraryGridViewportConfig(
            datasetToken: datasetIdentityToken, itemCount: items.count, sectionItemCounts: sectionItemCounts,
            isWindowed: isWindowed, tracksViewport: tracksViewport, isWorkbenchDockedSidebarVisible: isWorkbenchDockedSidebarVisible,
            surface: gridSurface, steadyContainerWidth: resolvedSteadyWidth
        )
        LibraryMediaCardGridLayout.ContentLayout(
            itemCount: items.count, datasetLayoutToken: datasetLayoutToken, sections: sections,
            itemTitles: itemTitles, isWindowed: isWindowed, surface: gridSurface,
            isWorkbenchDockedSidebarVisible: isWorkbenchDockedSidebarVisible,
            fallbackContainerWidth: resolvedSteadyWidth > 0 ? resolvedSteadyWidth : nil, discreteTransition: discreteSizeTransition,
            windowRef: .init(window: interfaceLayers?.window), localizationRevision: AppLocalizationRevisionStore.shared.revision,
            scrollCoordinator: scrollCoordinator, isDiagnosticsActive: isDiagnosticsActive
        ) {
            ForEach(sections) { section in
                RecentSectionTitleView(title: section.title)
                    .layoutValue(key: LibraryGridSectionHeaderIndexLayoutKey.self, value: sections.firstIndex(where: { $0.id == section.id }) ?? 0)
            }
            if isWindowed {
                ForEach(windowedEntries(activeRange: activeRange)) { entry in
                    content(entry.element).layoutValue(key: LibraryGridItemIndexLayoutKey.self, value: entry.index)
                }
            } else {
                ForEach(items) { item in
                    content(item).environment(
                        \.isLibraryCoverDecodeActive,
                        isParentCoverDecodeActive && (decodeActiveIDs.map { $0.contains(item.id) || isPinnedItem(item) } ?? true)
                    )
                }
            }
        }
        .workbenchTransitionLockedWidth(transitionLockedTitleWidth)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if !items.isEmpty {
                LibraryGridViewportObserver(coordinator: scrollCoordinator, config: viewportConfig, acceptedRange: activeRange) { newRange in
                    let currentRange = residencyBox.state.flatMap { $0.datasetToken == datasetIdentityToken ? $0.range : nil }
                    guard currentRange != newRange else { return }
                    LibraryCoverDecodeEpoch.next()
                    #if DEBUG
                    if scrollCoordinator.debugIsGridDiagnosticsActive {
                        scrollCoordinator.debugEvalTracker.noteViewportBandChanged()
                        DebugGridScrollDiagnostics.recordViewportBandChange()
                    }
                    #endif
                    committedViewportState = CommittedViewportState(
                        datasetToken: datasetIdentityToken, activeRange: newRange, revision: (committedViewportState?.revision ?? 0) &+ 1
                    )
                }
            }
        }
    }
}

struct LibraryGridViewportObserver: NSViewRepresentable {
    let coordinator: LibraryGridScrollCoordinator
    let config: LibraryGridViewportConfig
    var acceptedRange: ClosedRange<Int>? = nil
    let onActiveRangeChange: (ClosedRange<Int>) -> Void

    func makeNSView(context _: Context) -> ObserverView {
        let view = ObserverView()
        view.update(coordinator: coordinator, config: config, acceptedRange: acceptedRange, onActiveRangeChange: onActiveRangeChange)
        return view
    }

    func updateNSView(_ nsView: ObserverView, context _: Context) {
        nsView.update(coordinator: coordinator, config: config, acceptedRange: acceptedRange, onActiveRangeChange: onActiveRangeChange)
    }

    static func dismantleNSView(_ nsView: ObserverView, coordinator _: Void) { nsView.teardown() }

    final class ObserverView: NSView {
        private static let anchorSettleDelay: TimeInterval = 0.33
        private static let reclamationSettleDelay: TimeInterval = 1.5
        private weak var coordinator: LibraryGridScrollCoordinator?
        private var viewportConfig: LibraryGridViewportConfig = .empty
        private var onActiveRangeChange: ((ClosedRange<Int>) -> Void)?
        private weak var observedClipView: NSClipView?
        private weak var observedDocumentView: NSView?
        private var lastClipFrameWidth: CGFloat?
        private var acceptedActiveRange: ClosedRange<Int>?
        private var pendingAsyncCommit: (datasetToken: UInt64, range: ClosedRange<Int>)?
        private var isAsyncCommitScheduled = false
        private var anchorSettleWorkItem: DispatchWorkItem?
        private var reclamationSettleWorkItem: DispatchWorkItem?
        private var lastObservedScrollOffset: CGFloat?

        private var isActivelyScrolling: Bool { anchorSettleWorkItem != nil }
        private var isReclamationDeferred: Bool { reclamationSettleWorkItem != nil }

        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        deinit {
            anchorSettleWorkItem?.cancel()
            reclamationSettleWorkItem?.cancel()
            NotificationCenter.default.removeObserver(self)
        }

        var currentViewportHeight: CGFloat { observedClipView?.bounds.height ?? enclosingScrollView?.documentVisibleRect.height ?? 0 }

        func verticalInsets(in documentView: NSView) -> (top: CGFloat, bottom: CGFloat) {
            let r = documentView.convert(bounds, from: self), d = documentView.bounds
            return documentView.isFlipped
                ? (max(0, r.minY - d.minY), max(0, d.maxY - r.maxY))
                : (max(0, d.maxY - r.maxY), max(0, r.minY - d.minY))
        }

        func liveViewportBand() -> LibraryGridViewportBand? {
            guard superview != nil, window != nil, let clipView = observedClipView, bounds.height.isFinite, bounds.height >= 1 else { return nil }
            let r = convert(clipView.bounds, from: clipView)
            guard r.minY.isFinite, r.maxY.isFinite, r.height.isFinite, r.height >= 1 else { return nil }
            return LibraryGridViewportBand(minY: r.minY, maxY: r.maxY)
        }

        private func cancelSettleTimers() {
            anchorSettleWorkItem?.cancel(); anchorSettleWorkItem = nil
            reclamationSettleWorkItem?.cancel(); reclamationSettleWorkItem = nil
        }

        func teardown() {
            cancelSettleTimers()
            pendingAsyncCommit = nil
            NotificationCenter.default.removeObserver(self)
            observedClipView = nil; observedDocumentView = nil
            if coordinator?.observerView === self { coordinator?.observerView = nil }
            coordinator = nil
        }

        func update(
            coordinator: LibraryGridScrollCoordinator? = nil,
            config: LibraryGridViewportConfig = .empty,
            acceptedRange: ClosedRange<Int>? = nil,
            onActiveRangeChange: @escaping (ClosedRange<Int>) -> Void
        ) {
            let datasetChanged = config.datasetToken != viewportConfig.datasetToken, configChanged = config != viewportConfig
            self.coordinator = coordinator; coordinator?.observerView = self
            self.viewportConfig = config; self.acceptedActiveRange = acceptedRange; self.onActiveRangeChange = onActiveRangeChange
            if datasetChanged {
                pendingAsyncCommit = nil; cancelSettleTimers()
            }
            bindScrollObservationIfNeeded()
            if coordinator?.activeTransition == nil, (window as? CueSeekerWindow)?.isSizeTransitionFrozen() != true {
                coordinator?.syncScrollIfNeeded()
                if configChanged || acceptedRange == nil { reportViewportRangeIfNeeded(allowSync: false) }
            }
        }

        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); refreshObservationAndSync() }
        override func viewDidMoveToSuperview() { super.viewDidMoveToSuperview(); refreshObservationAndSync() }
        override func layout() { super.layout(); refreshObservationAndSync() }

        private func refreshObservationAndSync() {
            bindScrollObservationIfNeeded()
            guard window != nil, superview != nil else { return }
            coordinator?.syncScrollIfNeeded(); reportViewportRangeIfNeeded(allowSync: false)
        }

        override func setFrameSize(_ newSize: NSSize) {
            let oldSize = frame.size
            super.setFrameSize(newSize)
            guard window != nil, superview != nil else { return }
            bindScrollObservationIfNeeded()
            if abs(newSize.width - oldSize.width) > 0.05 || abs(newSize.height - oldSize.height) > 0.05 {
                coordinator?.noteGeometryChanged(clip: observedClipView?.bounds.size, doc: observedDocumentView?.frame.size, gridWidth: newSize.width)
                coordinator?.syncScrollIfNeeded()
            }
            if abs(newSize.width - oldSize.width) >= 0.5 || abs(newSize.height - oldSize.height) >= 0.5 { reportViewportRangeIfNeeded(allowSync: false) }
        }

        private func bindScrollObservationIfNeeded() {
            let scrollView = (window != nil && superview != nil) ? enclosingScrollView : nil
            let clipView = scrollView?.contentView, documentView = scrollView?.documentView
            let center = NotificationCenter.default
            if clipView !== observedClipView {
                if let old = observedClipView {
                    center.removeObserver(self, name: NSView.boundsDidChangeNotification, object: old)
                    center.removeObserver(self, name: NSView.frameDidChangeNotification, object: old)
                }
                observedClipView = clipView; lastClipFrameWidth = clipView?.bounds.width
                lastObservedScrollOffset = scrollView?.scrollbarVerticalOffset()
                if let clipView {
                    clipView.postsBoundsChangedNotifications = true; clipView.postsFrameChangedNotifications = true
                    center.addObserver(self, selector: #selector(clipViewBoundsDidChange(_:)), name: NSView.boundsDidChangeNotification, object: clipView)
                    center.addObserver(self, selector: #selector(clipViewFrameDidChange(_:)), name: NSView.frameDidChangeNotification, object: clipView)
                }
            }
            if documentView !== observedDocumentView {
                if let old = observedDocumentView { center.removeObserver(self, name: NSView.frameDidChangeNotification, object: old) }
                observedDocumentView = documentView
                if let documentView {
                    documentView.postsFrameChangedNotifications = true
                    center.addObserver(self, selector: #selector(documentViewFrameDidChange(_:)), name: NSView.frameDidChangeNotification, object: documentView)
                }
            }
        }

        private func markActivelyScrollingAndScheduleSettle() {
            anchorSettleWorkItem?.cancel()
            reclamationSettleWorkItem?.cancel()
            let anchorWork = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.anchorSettleWorkItem = nil
                self.coordinator?.materializePendingAnchorIfNeeded()
            }
            anchorSettleWorkItem = anchorWork
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.anchorSettleDelay, execute: anchorWork)

            guard viewportConfig.isWindowed else {
                reclamationSettleWorkItem = nil
                return
            }
            let reclaimWork = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.reclamationSettleWorkItem = nil
                guard self.coordinator?.activeTransition == nil, self.window?.inLiveResize != true,
                      (self.window as? CueSeekerWindow)?.isSizeTransitionFrozen() != true
                else { return }
                self.reportViewportRangeIfNeeded(allowSync: false)
            }
            reclamationSettleWorkItem = reclaimWork
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.reclamationSettleDelay, execute: reclaimWork)
        }

        @objc private func clipViewBoundsDidChange(_ notification: Notification) {
            guard let clipView = observedClipView, let scrollView = clipView.enclosingScrollView, let docView = scrollView.documentView else { return }
            let isProgrammatic = coordinator?.isApplyingProgrammaticScroll == true
            let currentOffset = scrollView.scrollbarVerticalOffset()
            let offsetMoved = lastObservedScrollOffset.map { abs(currentOffset - $0) > 0.01 } ?? false
            lastObservedScrollOffset = currentOffset
            if offsetMoved {
                (window as? CueSeekerWindow)?.invalidateHoverGeometry()
            }
            let inTransitionOrResize = coordinator?.activeTransition != nil
                || (window as? CueSeekerWindow)?.isSizeTransitionFrozen() == true || window?.inLiveResize == true
            #if DEBUG
            if offsetMoved, !isProgrammatic, let coordinator, coordinator.debugIsGridDiagnosticsActive, !inTransitionOrResize {
                let screenHz = window?.screen?.maximumFramesPerSecond ?? NSScreen.main?.maximumFramesPerSecond ?? 60
                DebugGridScrollDiagnostics.recordGridScrollFrame(
                    surface: coordinator.debugSurfaceLabel, screenHz: screenHz,
                    itemCount: coordinator.debugItemCount, isWindowed: coordinator.debugIsWindowed
                )
            }
            #endif
            if !isProgrammatic {
                let didRecordAnchor = coordinator?.handleClipBoundsChanged(in: scrollView, documentView: docView, observerView: self) == true
                if !inTransitionOrResize && (offsetMoved || didRecordAnchor) { markActivelyScrollingAndScheduleSettle() }
            }
            reportViewportRangeIfNeeded(allowSync: !isProgrammatic)
        }

        @objc private func clipViewFrameDidChange(_ notification: Notification) {
            guard let clipView = observedClipView else { return }
            bindScrollObservationIfNeeded()
            let clipSize = clipView.bounds.size
            let widthChanged = lastClipFrameWidth.map { abs($0 - clipSize.width) > 0.05 } ?? false
            lastClipFrameWidth = clipSize.width
            coordinator?.noteGeometryChanged(clip: clipSize, doc: observedDocumentView?.frame.size, gridWidth: bounds.width)
            if !widthChanged { coordinator?.syncScrollIfNeeded(forceReapplyTransition: coordinator?.activeTransition != nil) }
            reportViewportRangeIfNeeded(allowSync: false)
        }

        @objc private func documentViewFrameDidChange(_ notification: Notification) {
            coordinator?.noteGeometryChanged(clip: observedClipView?.bounds.size, doc: observedDocumentView?.frame.size, gridWidth: bounds.width)
            coordinator?.syncScrollIfNeeded(); reportViewportRangeIfNeeded(allowSync: false)
        }

        func reportViewportRangeIfNeeded(allowSync: Bool = false) {
            guard viewportConfig.tracksViewport, viewportConfig.itemCount > 0 else { return }
            if !viewportConfig.isWindowed, LibraryGridResidencyRange.isFullCoverage(acceptedActiveRange, itemCount: viewportConfig.itemCount) {
                pendingAsyncCommit = nil; return
            }
            guard let band = liveViewportBand() else { return }
            let containerWidth = bounds.width > 0 ? bounds.width : viewportConfig.steadyContainerWidth
            let maxCols = (viewportConfig.surface == .workbench && viewportConfig.isWorkbenchDockedSidebarVisible)
                ? WorkbenchControlMetrics.redesignLibraryRecentGridMaxColumnsWithSidebar
                : WorkbenchControlMetrics.redesignLibraryRecentGridMaxColumnsWithoutSidebar
            let columns = LibraryMediaCardGridLayout.gridColumnCount(containerWidth: containerWidth, maxColumns: maxCols)
            let inTransitionOrResize = coordinator?.activeTransition != nil || window?.inLiveResize == true
                || (window as? CueSeekerWindow)?.isSizeTransitionFrozen() == true
            let requiredRange = LibraryMediaCardGridLayout.resolvedRequiredItemRange(
                itemCount: viewportConfig.itemCount, sectionItemCounts: viewportConfig.sectionItemCounts,
                surface: viewportConfig.surface, isWorkbenchDockedSidebarVisible: viewportConfig.isWorkbenchDockedSidebarVisible,
                isInDiscreteTransition: coordinator?.activeTransition != nil,
                startColumns: columns, startWidth: containerWidth, endColumns: columns, endWidth: containerWidth, viewportBand: band
            ) { targetCols, targetWidth, extraH in
                if self.isActivelyScrolling && self.coordinator?.activeTransition == nil {
                    return max(0, band.minY * (CGFloat(columns) / CGFloat(max(1, targetCols))))
                }
                return self.coordinator?.estimatedVisibleMinY(
                    itemCount: self.viewportConfig.itemCount, sectionItemCounts: self.viewportConfig.sectionItemCounts,
                    targetColumns: targetCols, targetContainerWidth: targetWidth, extraViewportHeight: extraH
                )
            }
            let allowsReclamation = !inTransitionOrResize && !isActivelyScrolling && !isReclamationDeferred
            let allowSynchronousCommit = allowSync && !inTransitionOrResize
            let visibleRange: ClosedRange<Int>? = if viewportConfig.isWindowed && (allowSynchronousCommit || allowsReclamation) {
                if let plan = coordinator?.currentSteadyPlan, plan.slots.count == viewportConfig.itemCount, abs(plan.totalSize.width - containerWidth) <= 0.5 {
                    LibraryMediaCardGridLayout.visibleItemRange(in: plan, minY: band.minY, maxY: band.maxY)
                } else {
                    LibraryMediaCardGridLayout.activeItemRange(
                        itemCount: viewportConfig.itemCount, sectionItemCounts: viewportConfig.sectionItemCounts,
                        columns: columns, containerWidth: containerWidth, viewportBand: band, includesBuffer: false
                    )
                }
            } else { nil }
            guard let decision = LibraryGridResidencyRange.evaluateViewportChange(
                acceptedRange: acceptedActiveRange, requiredRange: requiredRange, visibleRange: visibleRange,
                itemCount: viewportConfig.itemCount, isWindowed: viewportConfig.isWindowed,
                allowsReclamation: allowsReclamation,
                maxDeferredCount: (isActivelyScrolling && !inTransitionOrResize) ? LibraryGridResidencyRange.activeScrollHardCap : nil,
                allowSynchronousCommit: allowSynchronousCommit
            ) else { pendingAsyncCommit = nil; return }
            if decision.needsSynchronousCommit {
                pendingAsyncCommit = nil; acceptedActiveRange = decision.targetRange; onActiveRangeChange?(decision.targetRange); return
            }
            pendingAsyncCommit = (viewportConfig.datasetToken, decision.targetRange)
            guard !isAsyncCommitScheduled else { return }
            isAsyncCommitScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.isAsyncCommitScheduled = false
                guard let pending = self.pendingAsyncCommit else { return }
                self.pendingAsyncCommit = nil
                guard pending.datasetToken == self.viewportConfig.datasetToken, self.acceptedActiveRange != pending.range,
                      (self.window as? CueSeekerWindow)?.isSizeTransitionFrozen() != true
                else { return }
                self.acceptedActiveRange = pending.range; self.onActiveRangeChange?(pending.range)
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
    @State private var isPressed = false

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

                    if (isHovered || isPressed) && isEnabled {
                        (isPressed
                            ? WorkbenchRedesignColors.libraryCoverEditOverlayPressed
                            : WorkbenchRedesignColors.libraryCoverEditOverlay)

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
        .buttonStyle(PressableButtonStyle(isPressed: $isPressed, isHovered: $isHovered))
        .focusable(false)
        .disabled(!isEnabled)
        .onPointerHover { isHovered = $0 && isEnabled }
        .onChange(of: isEnabled) { enabled in
            if !enabled {
                isHovered = false
                isPressed = false
            }
        }
        .accessibilityLabel(title)
    }
}

enum LibraryCoverImageFillLayout {
    enum VerticalAlignment { case top, center }

    static func normalizedContentsRect(
        sourceSize: CGSize,
        containerAspectRatio: CGFloat,
        verticalAlignment: VerticalAlignment = .top,
        isContentsFlipped: Bool = true
    ) -> CGRect {
        guard sourceSize.width > 0, sourceSize.height > 0,
              containerAspectRatio.isFinite, containerAspectRatio > 0
        else {
            return CGRect(x: 0, y: 0, width: 1, height: 1)
        }
        let sourceAspect = sourceSize.width / sourceSize.height
        if abs(sourceAspect - containerAspectRatio) <= 1e-5 {
            return CGRect(x: 0, y: 0, width: 1, height: 1)
        }
        if sourceAspect > containerAspectRatio {
            let width = min(1, max(0, containerAspectRatio / sourceAspect))
            return CGRect(x: (1 - width) * 0.5, y: 0, width: width, height: 1)
        }
        let height = min(1, max(0, sourceAspect / containerAspectRatio))
        let topY: CGFloat = verticalAlignment == .center ? (1 - height) * 0.5 : 0
        let y = isContentsFlipped ? topY : (1 - topY - height)
        return CGRect(x: 0, y: y, width: 1, height: height)
    }
}

struct LibraryCoverFillImage: NSViewRepresentable {
    let image: CGImage?
    var verticalAlignment: LibraryCoverImageFillLayout.VerticalAlignment = .top
    var progressFraction: Double? = nil
    var showsPlaceholderBackground: Bool = true

    func makeNSView(context: Context) -> LibraryNativeCoverNSView {
        #if DEBUG
        DebugGridScrollDiagnostics.recordCoverNativeViewMake()
        #endif
        let view = LibraryNativeCoverNSView()
        view.apply(
            image: image,
            verticalAlignment: verticalAlignment,
            progressFraction: progressFraction,
            cornerRadius: context.environment.libraryCoverCornerRadius,
            showsPlaceholderBackground: showsPlaceholderBackground
        )
        return view
    }

    func updateNSView(_ nsView: LibraryNativeCoverNSView, context: Context) {
        #if DEBUG
        DebugGridScrollDiagnostics.recordCoverNativeViewUpdate()
        #endif
        nsView.apply(
            image: image,
            verticalAlignment: verticalAlignment,
            progressFraction: progressFraction,
            cornerRadius: context.environment.libraryCoverCornerRadius,
            showsPlaceholderBackground: showsPlaceholderBackground
        )
    }

    #if DEBUG
    static func dismantleNSView(_ nsView: LibraryNativeCoverNSView, coordinator _: Void) {
        DebugGridScrollDiagnostics.recordCoverNativeViewDismantle()
    }
    #endif
}

@MainActor
final class LibraryNativeCoverNSView: NSView {
    private static let disabledLayerActions: [String: CAAction] = [
        "bounds": NSNull(), "position": NSNull(), "frame": NSNull(),
        "contents": NSNull(), "contentsRect": NSNull(), "contentsScale": NSNull(),
        "cornerRadius": NSNull(), "backgroundColor": NSNull(), "hidden": NSNull(),
    ]

    private var currentImage: CGImage?
    private var verticalAlignment: LibraryCoverImageFillLayout.VerticalAlignment = .top
    private var progressFraction: Double?
    private var cornerRadius: CGFloat = 0
    private var showsPlaceholderBackground = true
    private var appliedContainerAspectRatio: CGFloat = 0
    private var appliedProgressGeometry: (size: CGSize, fraction: Double)?
    private var progressTrackLayer: CALayer?
    private var progressFillLayer: CALayer?

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        if let rootLayer = layer {
            rootLayer.masksToBounds = true
            rootLayer.cornerCurve = .continuous
            rootLayer.contentsGravity = .resize
            rootLayer.minificationFilter = .trilinear
            rootLayer.magnificationFilter = .linear
            rootLayer.actions = Self.disabledLayerActions
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func apply(
        image: CGImage?,
        verticalAlignment: LibraryCoverImageFillLayout.VerticalAlignment,
        progressFraction: Double? = nil,
        cornerRadius: CGFloat,
        showsPlaceholderBackground: Bool = true
    ) {
        let imageChanged = currentImage !== image
        let alignmentChanged = self.verticalAlignment != verticalAlignment
        let placeholderFlagChanged = self.showsPlaceholderBackground != showsPlaceholderBackground
        let expectsPlaceholder = image == nil && showsPlaceholderBackground
        let needsPlaceholderSync = placeholderFlagChanged || (expectsPlaceholder != (layer?.backgroundColor != nil))
        let progressChanged = self.progressFraction != progressFraction
        let radiusChanged = self.cornerRadius != cornerRadius
        guard imageChanged || alignmentChanged || needsPlaceholderSync || progressChanged || radiusChanged else { return }
        currentImage = image
        self.verticalAlignment = verticalAlignment
        self.progressFraction = progressFraction
        self.cornerRadius = cornerRadius
        self.showsPlaceholderBackground = showsPlaceholderBackground
        if imageChanged || alignmentChanged { appliedContainerAspectRatio = 0 }
        if progressChanged { appliedProgressGeometry = nil }
        guard let rootLayer = layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if radiusChanged { rootLayer.cornerRadius = cornerRadius }
        if imageChanged {
            rootLayer.contents = image
            if image == nil { rootLayer.contentsRect = CGRect(x: 0, y: 0, width: 1, height: 1) }
        }
        if needsPlaceholderSync || imageChanged { syncPlaceholderColor(on: rootLayer) }
        syncContentsRectIfNeeded(on: rootLayer)
        syncProgressLayersIfNeeded(on: rootLayer, updateColors: progressTrackLayer == nil)
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); syncBackingScaleIfNeeded() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); syncBackingScaleIfNeeded() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        guard let rootLayer = layer, currentImage == nil || progressTrackLayer != nil else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        syncPlaceholderColor(on: rootLayer)
        syncProgressLayerColors()
        CATransaction.commit()
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = frame.size != newSize
        super.setFrameSize(newSize)
        if changed { syncGeometryIfNeeded() }
    }

    override func layout() {
        super.layout()
        syncGeometryIfNeeded()
    }

    private func syncBackingScaleIfNeeded() {
        guard let rootLayer = layer else { return }
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        guard rootLayer.contentsScale != scale else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rootLayer.contentsScale = scale
        CATransaction.commit()
    }

    private func syncPlaceholderColor(on rootLayer: CALayer) {
        guard currentImage == nil && showsPlaceholderBackground else {
            if rootLayer.backgroundColor != nil { rootLayer.backgroundColor = nil }
            return
        }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            rootLayer.backgroundColor = WorkbenchRedesignColors.NS.libraryCoverPlaceholderBg.cgColor
        }
    }

    private func syncProgressLayerColors() {
        guard let track = progressTrackLayer, let fill = progressFillLayer else { return }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            track.backgroundColor = WorkbenchRedesignColors.NS.libraryProgressTrack.cgColor
            fill.backgroundColor = WorkbenchRedesignColors.NS.libraryProgressFill.cgColor
        }
    }

    private func syncProgressLayersIfNeeded(on rootLayer: CALayer, updateColors: Bool) {
        guard let fraction = progressFraction else {
            progressTrackLayer?.removeFromSuperlayer()
            progressFillLayer?.removeFromSuperlayer()
            progressTrackLayer = nil; progressFillLayer = nil; appliedProgressGeometry = nil
            return
        }
        if progressTrackLayer == nil || progressFillLayer == nil {
            let newTrack = CALayer(), newFill = CALayer()
            newTrack.actions = Self.disabledLayerActions; newFill.actions = Self.disabledLayerActions
            rootLayer.addSublayer(newTrack); rootLayer.addSublayer(newFill)
            progressTrackLayer = newTrack; progressFillLayer = newFill
            syncProgressLayerColors(); appliedProgressGeometry = nil
        } else if updateColors {
            syncProgressLayerColors()
        }
        guard let track = progressTrackLayer, let fill = progressFillLayer else { return }
        let size = bounds.size
        guard appliedProgressGeometry?.size != size || appliedProgressGeometry?.fraction != fraction else { return }
        appliedProgressGeometry = (size, fraction)
        let barH = WorkbenchLibraryMetrics.progressBarHeight, width = max(0, size.width)
        let y = rootLayer.contentsAreFlipped() ? max(0, size.height - barH) : 0
        track.frame = CGRect(x: 0, y: y, width: width, height: barH)
        fill.frame = CGRect(x: 0, y: y, width: width * CGFloat(min(max(fraction, 0), 1)), height: barH)
    }

    private func syncGeometryIfNeeded() {
        guard let rootLayer = layer else { return }
        let needsRadiusSync = rootLayer.cornerRadius != cornerRadius
        let aspect: CGFloat? = (currentImage != nil && bounds.width > 0 && bounds.height > 0) ? (bounds.width / bounds.height) : nil
        let needsCropSync = aspect.map { abs($0 - appliedContainerAspectRatio) > 1e-4 } ?? false
        let needsProgressSync = progressFraction.map { appliedProgressGeometry?.size != bounds.size || appliedProgressGeometry?.fraction != $0 } ?? (progressTrackLayer != nil)
        guard needsRadiusSync || needsCropSync || needsProgressSync else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if needsRadiusSync { rootLayer.cornerRadius = cornerRadius }
        syncContentsRectIfNeeded(on: rootLayer)
        if needsProgressSync { syncProgressLayersIfNeeded(on: rootLayer, updateColors: false) }
        CATransaction.commit()
    }

    private func syncContentsRectIfNeeded(on rootLayer: CALayer) {
        guard let currentImage, bounds.width > 0, bounds.height > 0 else { return }
        let aspect = bounds.width / bounds.height
        guard abs(aspect - appliedContainerAspectRatio) > 1e-4 else { return }
        appliedContainerAspectRatio = aspect
        rootLayer.contentsRect = LibraryCoverImageFillLayout.normalizedContentsRect(
            sourceSize: CGSize(width: currentImage.width, height: currentImage.height),
            containerAspectRatio: aspect,
            verticalAlignment: verticalAlignment,
            isContentsFlipped: rootLayer.contentsAreFlipped()
        )
    }
}

private struct MediaCardSlotTextPlacementLayout: Layout {
    let lockedWidth: CGFloat?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        guard let first = subviews.first else { return .zero }
        let measured = first.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        let width = proposal.width.flatMap { $0.isFinite ? max(0, $0) : nil } ?? measured.width
        return CGSize(width: width, height: measured.height)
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
    @Environment(\.transitionLockedWrappingWidth) private var lockedTitleWidth
    let title: String

    var body: some View {
        MediaCardSlotTextPlacementLayout(lockedWidth: lockedTitleWidth) {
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
        .frame(maxHeight: .infinity, alignment: .topLeading)
    }
}

struct LibraryOverviewCardContent<Cover: View>: View {
    @Environment(\.transitionLockedWrappingWidth) private var lockedTitleWidth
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
                MediaCardSlotTextPlacementLayout(lockedWidth: lockedTitleWidth) {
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

enum WorkbenchCardChromeKind: Equatable {
    case cover(animatesHover: Bool, isSelected: Bool, isEnabled: Bool, isMoreMenuOpen: Bool, hasMoreButton: Bool)
    case row(showsCardChrome: Bool, showsChevron: Bool, isCardMenuOpen: Bool, isButtonMenuOpen: Bool)

    var hasMoreButton: Bool { if case .cover(_, _, _, _, let h) = self { return h }; return true }
    var isMoreMenuOpen: Bool {
        switch self { case .cover(_, _, _, let o, _), .row(_, _, _, let o): return o }
    }
}

struct WorkbenchCardSurfaceSpec {
    var chromeKind: WorkbenchCardChromeKind = .row(showsCardChrome: true, showsChevron: false, isCardMenuOpen: false, isButtonMenuOpen: false)
    var highlightModel: CardHighlightModel? = nil
    var cardID: String? = nil
    var tracksDragRegion = false
    var showsHand = false
    var focusRingCornerRadius: CGFloat = 0
    var showsFocusRingOverlay = true
    var accessibilityNodeID: String? = nil
    var moreAccessibilityNodeID: String? = nil
    var isAccessibilityEnabled = true
    var rightClickEnabled = false
    var onRightClick: (CGPoint) -> Void = { _ in }
    var onCardTap: (() -> Void)? = nil
    var onCardAction: (() -> Void)? = nil
    var moreMenuAnchor: MenuAnchorHandle? = nil
    var onOpenMoreMenu: (() -> Void)? = nil
    var onAccessibilityActivate: () -> Bool = { false }
    var onAccessibilityActivateMoreMenu: (() -> Void)? = nil
}

private let cardDisabledLayerActions: [String: CAAction] = [
    "bounds": NSNull(), "position": NSNull(), "frame": NSNull(),
    "cornerRadius": NSNull(), "backgroundColor": NSNull(), "borderWidth": NSNull(),
    "borderColor": NSNull(), "contents": NSNull(), "contentsScale": NSNull(), "hidden": NSNull(), "opacity": NSNull(),
]

@MainActor
private struct WorkbenchCardVisualPalette {
    private struct Key: Hashable { let appearance: NSAppearance.Name; let scale: Int }
    private static var cache: [Key: WorkbenchCardVisualPalette] = [:]
    static var generation: UInt64 = 0
    static func invalidateAll() { generation &+= 1; cache.removeAll(keepingCapacity: true) }

    static func resolve(for view: NSView, cached: inout WorkbenchCardVisualPalette?, force: Bool) -> WorkbenchCardVisualPalette {
        if !force, let cached, cached.generation == generation { return cached }
        let appearance = view.effectiveAppearance
        let s = max(1, Int((view.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0).rounded()))
        let key = Key(appearance: appearance.name, scale: s)
        if let hit = cache[key] { cached = hit; return hit }
        var p: WorkbenchCardVisualPalette!
        let iconSize = WorkbenchControlMetrics.redesignControlIconSize
        appearance.performAsCurrentDrawingAppearance {
            let n = WorkbenchRedesignColors.NS.self
            p = WorkbenchCardVisualPalette(
                generation: generation, scale: CGFloat(s),
                coverHoverBg: n.libraryMediaCardHoverBg.cgColor, coverSelectedBg: n.libraryMediaCardSelectedBg.cgColor,
                rowTableBg: n.tableBg.cgColor, rowHoverBg: n.rowHover.cgColor,
                borderControl: n.borderControl.cgColor, focusRing: n.focusRing.cgColor,
                coverActionBg: n.libraryCoverActionBg.cgColor, coverActionBgHover: n.libraryCoverActionBgHover.cgColor,
                coverActionBgPressed: n.libraryCoverActionBgPressed.cgColor, rowActionBgHover: n.rowSelected.cgColor,
                rowActionBgPressed: n.rowActionBgPressed.cgColor, coverActionFocusRing: n.libraryCoverActionFocusRing.cgColor,
                coverActionFocusRingBacking: n.libraryCoverActionFocusRingBacking.cgColor,
                coverMoreIcon: AppIconStore.tintedCGImage(.dotsThree, size: iconSize, color: n.libraryTimeBadgeText, weight: .fill, appearance: appearance, scale: CGFloat(s)),
                rowMoreIcon: AppIconStore.tintedCGImage(.dotsThree, size: iconSize, color: n.textSecondary, weight: .regular, appearance: appearance, scale: CGFloat(s))
            )
        }
        cache[key] = p; cached = p; return p
    }

    let generation: UInt64; let scale: CGFloat
    let coverHoverBg, coverSelectedBg, rowTableBg, rowHoverBg, borderControl, focusRing: CGColor
    let coverActionBg, coverActionBgHover, coverActionBgPressed, rowActionBgHover, rowActionBgPressed: CGColor
    let coverActionFocusRing, coverActionFocusRingBacking: CGColor
    let coverMoreIcon, rowMoreIcon: CGImage?
}

@MainActor
final class WorkbenchCardChromeBackgroundView: NSView {
    private static let hoverTimingFunction = CAMediaTimingFunction(name: .easeOut)
    private enum FillMode { case clear, coverHover, coverSelected, rowTable, rowHover }
    private var lastArgs: (kind: WorkbenchCardChromeKind, hovered: Bool, pressed: Bool, focused: Bool)?
    private var applied: (fill: FillMode, radius: CGFloat, border: Bool)?
    private var cachedPalette: WorkbenchCardVisualPalette?
    private var hoverAnim: (start: CFTimeInterval, from: Float, to: Float, duration: CFTimeInterval) = (0, 0, 0, 0)

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true; layerContentsRedrawPolicy = .never
        layer?.masksToBounds = false; layer?.cornerCurve = .continuous; layer?.actions = cardDisabledLayerActions
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); cachedPalette = nil; if window != nil, let a = lastArgs { applyChrome(kind: a.kind, isHovered: a.hovered, isPressed: a.pressed, isFocused: a.focused, animated: false, forceColors: true) } }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); cachedPalette = nil; if let a = lastArgs { applyChrome(kind: a.kind, isHovered: a.hovered, isPressed: a.pressed, isFocused: a.focused, animated: false, forceColors: true) } }

    func applyChrome(kind: WorkbenchCardChromeKind, isHovered: Bool, isPressed: Bool, isFocused: Bool, animated: Bool, forceColors: Bool = false) {
        lastArgs = (kind, isHovered, isPressed, isFocused)
        guard let rootLayer = layer else { return }
        let radius: CGFloat, fill: FillMode, border: Bool, animHover: Bool, isCover: Bool
        switch kind {
        case .cover(let anim, let selected, let enabled, _, _):
            (isCover, animHover, radius, border) = (true, anim, WorkbenchControlMetrics.redesignLibraryMediaCardHoverRadius, false)
            fill = !enabled ? .clear : ((selected || isPressed) ? .coverSelected : (isHovered ? .coverHover : .clear))
        case .row(let showsChrome, _, let cardMenuOpen, _):
            (isCover, animHover, radius, border) = (false, false, showsChrome ? WorkbenchControlMetrics.redesignCornerRadius : 0, showsChrome && !isFocused)
            fill = (isHovered || cardMenuOpen) ? .rowHover : (showsChrome ? .rowTable : .clear)
        }
        let needsColors = forceColors || cachedPalette?.generation != WorkbenchCardVisualPalette.generation
        guard needsColors || applied?.fill != fill || applied?.radius != radius || applied?.border != border else { return }
        let shouldAnimate = animated && animHover && !needsColors
            && ((applied?.fill == .clear && fill == .coverHover) || (applied?.fill == .coverHover && fill == .clear))
        applied = (fill, radius, border)
        let palette = WorkbenchCardVisualPalette.resolve(for: self, cached: &cachedPalette, force: needsColors)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        rootLayer.cornerRadius = radius
        rootLayer.borderWidth = border ? WorkbenchControlMetrics.redesignControlBorderWidth : 0
        rootLayer.borderColor = border ? palette.borderControl : nil
        if shouldAnimate {
            let now = CACurrentMediaTime(), duration = WorkbenchControlMetrics.redesignLibraryCoverHoverDuration
            let t = hoverAnim.duration > 0 ? min(1, max(0, (now - hoverAnim.start) / hoverAnim.duration)) : 1
            let fromOpacity = hoverAnim.duration > 0 ? (hoverAnim.from + (hoverAnim.to - hoverAnim.from) * Float(1 - (1 - t) * (1 - t))) : hoverAnim.to
            let toOpacity: Float = fill == .coverHover ? 1 : 0
            rootLayer.backgroundColor = palette.coverHoverBg; rootLayer.opacity = toOpacity
            let anim = CABasicAnimation(keyPath: "opacity")
            anim.fromValue = fromOpacity; anim.toValue = toOpacity; anim.duration = duration; anim.timingFunction = Self.hoverTimingFunction
            rootLayer.add(anim, forKey: "opacity")
            hoverAnim = (now, fromOpacity, toOpacity, duration)
        } else {
            rootLayer.removeAnimation(forKey: "opacity")
            let targetOpacity: Float = (isCover && fill == .clear) ? 0 : 1
            rootLayer.opacity = targetOpacity
            rootLayer.backgroundColor = switch fill {
            case .clear: isCover ? palette.coverHoverBg : nil
            case .coverHover: palette.coverHoverBg
            case .coverSelected: palette.coverSelectedBg
            case .rowTable: palette.rowTableBg
            case .rowHover: palette.rowHoverBg
            }
            hoverAnim = (0, targetOpacity, targetOpacity, 0)
        }
        CATransaction.commit()
    }
}

private struct WorkbenchCardChromeBackground: NSViewRepresentable {
    let revealBox: AccessibilityRevealContainerBox
    func makeNSView(context _: Context) -> WorkbenchCardChromeBackgroundView {
        let view = WorkbenchCardChromeBackgroundView()
        revealBox.chromeBackgroundView = view
        (revealBox.view as? WorkbenchCardInteractionProbeView)?.syncVisualLayers(animated: false)
        return view
    }
    func updateNSView(_ nsView: WorkbenchCardChromeBackgroundView, context _: Context) { revealBox.chromeBackgroundView = nsView }
}

@MainActor
final class WorkbenchCardInteractionProbeView: CueSeekerNativeDragRegionView {
    private static let registeredLiveProbes = NSHashTable<WorkbenchCardInteractionProbeView>.weakObjects()
    private static let registeredRightClickProbes = NSHashTable<WorkbenchCardInteractionProbeView>.weakObjects()
    private static let registeredClickableCards = NSHashTable<WorkbenchCardInteractionProbeView>.weakObjects()
    private static var hasSharedObservers = false

    private static func ensureSharedObservers() {
        guard !hasSharedObservers else { return }
        hasSharedObservers = true
        let nc = NotificationCenter.default
        nc.addObserver(forName: NSColor.systemColorsDidChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                WorkbenchCardVisualPalette.invalidateAll()
                for p in registeredLiveProbes.allObjects { p.syncVisualLayers(animated: false, forceColors: true) }
            }
        }
        nc.addObserver(forName: .cueSeekerMousePressEnded, object: nil, queue: .main) { n in
            let nw = n.object as? NSWindow
            MainActor.assumeIsolated { for p in registeredLiveProbes.allObjects where nw == nil || p.window === nw { p.endTrackedPressFromNotification() } }
        }
    }

    static func activeClickableCard(atWindowPoint windowPoint: CGPoint, in window: NSWindow) -> WorkbenchCardInteractionProbeView? {
        var best: (view: WorkbenchCardInteractionProbeView, rank: Int)?
        for view in registeredClickableCards.allObjects where view.containsClickableBody(atWindowPoint: windowPoint, in: window) {
            let rank = view.layerContext.layer.rawValue
            if best == nil || rank > best!.rank { best = (view, rank) }
        }
        return best?.view
    }

    static func dispatchRightMouseDown(_ event: NSEvent, in window: CueSeekerWindow) -> Bool {
        guard !window.isSizeTransitionFrozen() else { return false }
        let wp = event.locationInWindow
        var best: (view: WorkbenchCardInteractionProbeView, local: CGPoint, rank: Int)?
        for view in registeredRightClickProbes.allObjects {
            guard view.effectiveRightClickEnabled, view.window === window, event.window === window,
                  let local = view.localPointIfHit(atWindowPoint: wp)
            else { continue }
            let rank = view.layerContext.layer.rawValue
            if best == nil || rank > best!.rank { best = (view, local, rank) }
        }
        guard let best else { return false }
        PointerHoverScrollState.shared.clearSuppressionForOverlayClose(for: window.tooltipSurface, recalculate: false)
        if PointerHoverScrollState.shared.isScrolling { PointerHoverScrollState.shared.settleScroll() }
        PointerHoverSession.resyncHoverForMenuRelay(on: best.view.layerContext.layer, in: best.view.interfaceLayers)
        best.view.spec.onRightClick(best.view.convert(best.local, to: nil))
        return true
    }

    private struct AccessibilityKey: Equatable {
        let window, coordinator: ObjectIdentifier; let scope: AccessibilityScope
        let nodeID: String; let section, group: Int; let isEnabled: Bool
    }
    private struct AccessibilitySlot {
        weak var coordinator: WorkbenchAccessibilityCoordinator?
        var key: AccessibilityKey?
    }

    var spec = WorkbenchCardSurfaceSpec()
    var accessibilityNodeID: String? { spec.accessibilityNodeID }
    var onCardTap: (() -> Void)? { spec.onCardTap }
    weak var hoverSession: PointerHoverSession?
    weak var revealBox: AccessibilityRevealContainerBox?
    weak var coverBadgeHost: WorkbenchCardCoverBadgeHost?
    weak var accessibilityCoordinator: WorkbenchAccessibilityCoordinator?
    var accessibilityScope: AccessibilityScope?
    var accessibilitySection = 1
    var accessibilityGroup = 0
    var effectiveRightClickEnabled = false

    private weak var boundMoreAnchor: MenuAnchorHandle?
    private var cardAccSlot = AccessibilitySlot(), moreAccSlot = AccessibilitySlot()
    private var highlightSubscription: CardHighlightModel.HoverSubscription?
    private var isRightClickRegistered = false, isClickableCardRegistered = false
    private var isCardPointerHovered = false, isCardPressed = false, isCardFocused = false
    private var isMoreHovered = false, isMorePressed = false, isMoreFocused = false
    private var isTrackingCardPress = false, isTrackingMoreButtonPress = false
    private var lastLayerFrozen = false, lastMoreFrozen = false
    private var cardFocusRingLayer: CALayer?, moreBgLayer: CALayer?, moreIconLayer: CALayer?
    private var moreFocusRingLayer: CALayer?, moreFocusBackingLayer: CALayer?
    private var cachedPalette: WorkbenchCardVisualPalette?

    var isMoreInteractiveForHandSuppression: Bool { isMoreHovered || isTrackingMoreButtonPress }
    private var isCoverMode: Bool { if case .cover = spec.chromeKind { return true }; return false }
    private var isCoverEnabled: Bool { if case .cover(_, _, let e, _, _) = spec.chromeKind { return e }; return true }
    private var isEffectivelyCovered: Bool { layerContext.isCovered || interfaceLayers?.isCovered(layerContext.layer) == true }
    private var isEffectivelyLayerFrozen: Bool { layerContext.isFrozen || interfaceLayers?.isFrozen(layerContext.layer) == true }
    private var isMoreFrozen: Bool { isEffectivelyCovered || (isEffectivelyLayerFrozen && !spec.chromeKind.isMoreMenuOpen) }

    var showsMoreButtonForBadgeMask: Bool { isCoverMode && showsMoreButton }

    private var showsMoreButton: Bool {
        guard spec.chromeKind.hasMoreButton else { return false }
        switch spec.chromeKind {
        case .cover(_, _, let enabled, let open, _): return enabled && (isCardPointerHovered || open || isMoreFocused || isMorePressed)
        case .row(_, _, let cardOpen, let btnOpen): return isCardPointerHovered || cardOpen || btnOpen || isMoreFocused || isMorePressed
        }
    }

    var moreButtonRect: CGRect {
        let s = WorkbenchControlMetrics.redesignIconButtonSize
        switch spec.chromeKind {
        case .cover:
            let pad = WorkbenchControlMetrics.redesignLibraryMediaCardHoverPadding, inset = WorkbenchLibraryMetrics.timeBadgeInset
            let cw = max(0, bounds.width - pad * 2), ch = cw / WorkbenchControlMetrics.redesignLibraryCoverAspectRatio
            return CGRect(x: pad + cw - inset - s, y: pad + ch - inset - s, width: s, height: s)
        case .row(_, let showsChevron, _, _):
            let pad = WorkbenchControlMetrics.redesignSpacing4
            let chevron: CGFloat = showsChevron ? (WorkbenchControlMetrics.redesignSpacing2 + WorkbenchControlMetrics.redesignCardChevronSize) : 0
            return CGRect(x: bounds.width - pad - chevron - s, y: pad + WorkbenchControlMetrics.redesignCardTrailingIconButtonTopOffset, width: s, height: s)
        }
    }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        Self.ensureSharedObservers()
        wantsLayer = true; layerContentsRedrawPolicy = .never
        layer?.masksToBounds = false; layer?.actions = cardDisabledLayerActions
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    private func localPointIfHit(atWindowPoint wp: CGPoint) -> CGPoint? {
        guard let window, !isHiddenOrHasHiddenAncestor, alphaValue > 0.001, bounds.width > 0, bounds.height > 0,
              !isEffectivelyCovered,
              interfaceLayers?.isPointOccluded(wp, on: layerContext.layer, sublayer: layerContext.sublayer) != true,
              (window as? CueSeekerMainWindow)?.isBehindDialog(self) != true
        else { return nil }
        let local = convert(wp, from: nil)
        return bounds.intersection(visibleRect).contains(local) ? local : nil
    }

    override func contains(windowPoint: CGPoint) -> Bool {
        if isCoverMode { return super.contains(windowPoint: windowPoint) }
        guard spec.chromeKind.hasMoreButton, !isMoreFrozen, (showsMoreButton || isTrackingMoreButtonPress),
              let local = localPointIfHit(atWindowPoint: windowPoint)
        else { return false }
        return moreButtonRect.contains(local)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, alphaValue > 0.001, frame.contains(point) else { return nil }
        if !isCoverMode {
            guard spec.chromeKind.hasMoreButton, !isMoreFrozen, (showsMoreButton || isTrackingMoreButtonPress) else { return nil }
            let local = superview.map { convert(point, from: $0) } ?? point
            guard moreButtonRect.contains(local) else { return nil }
            return localPointIfHit(atWindowPoint: convert(local, to: nil)) != nil ? self : nil
        }
        guard isCoverEnabled else { return nil }
        let local = superview.map { convert(point, from: $0) } ?? point
        if isEffectivelyLayerFrozen {
            guard spec.chromeKind.isMoreMenuOpen, spec.chromeKind.hasMoreButton, moreButtonRect.contains(local) else { return nil }
        }
        return localPointIfHit(atWindowPoint: convert(local, to: nil)) != nil ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        if spec.chromeKind.hasMoreButton, (showsMoreButton || spec.chromeKind.isMoreMenuOpen), !isMoreFrozen, moreButtonRect.contains(local) {
            isTrackingMoreButtonPress = true; isMorePressed = true; setMoreHovered(true)
            PointerHoverSession.suppressCardHandShapeDuringPress(in: window)
            if !isCoverMode { hoverSession?.showsHand = false }
            AppPointerShape.reevaluate(in: window); syncVisualLayers(animated: false)
            return
        }
        if isCoverMode, isCoverEnabled, !isEffectivelyLayerFrozen, bounds.intersection(visibleRect).contains(local) {
            isTrackingCardPress = true; isCardPressed = true; setMoreHovered(false); syncVisualLayers(animated: false)
            return
        }
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard isTrackingMoreButtonPress || isTrackingCardPress else { super.mouseDragged(with: event); return }
        let blocked = window.flatMap { PointerHoverSession.pressState(in: $0)?.blocksAllHover } == true
        let wp = event.locationInWindow, local = convert(wp, from: nil)
        let inside = !blocked && bounds.intersection(visibleRect).contains(local)
            && interfaceLayers?.isPointOccluded(wp, on: layerContext.layer, sublayer: layerContext.sublayer) != true
        if isTrackingMoreButtonPress {
            let inMore = inside && moreButtonRect.contains(local)
            isMorePressed = inMore; setMoreHovered(inMore)
        } else {
            isCardPressed = inside
        }
        syncVisualLayers(animated: false)
    }

    override func mouseUp(with event: NSEvent) {
        let blocked = window.flatMap { PointerHoverSession.pressState(in: $0)?.blocksAllHover } == true
        let local = convert(event.locationInWindow, from: nil)
        let inVisible = bounds.intersection(visibleRect).contains(local)
        if isTrackingMoreButtonPress {
            let fire = isMorePressed && !blocked && !isMoreFrozen && inVisible && moreButtonRect.contains(local)
            isTrackingMoreButtonPress = false; isMorePressed = false
            if !isCoverMode { hoverSession?.showsHand = (spec.onCardTap != nil) && !isMoreHovered }
            syncVisualLayers(animated: false)
            if fire { spec.onOpenMoreMenu?() }
            return
        }
        if isTrackingCardPress {
            let fire = isCardPressed && !blocked && isCoverEnabled && !isEffectivelyLayerFrozen && inVisible
            isTrackingCardPress = false; isCardPressed = false; syncVisualLayers(animated: false)
            if fire { spec.onCardAction?() }
            return
        }
        super.mouseUp(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {}

    private func endTrackedPressFromNotification() {
        guard isTrackingCardPress || isTrackingMoreButtonPress || isCardPressed || isMorePressed else { return }
        isTrackingCardPress = false; isTrackingMoreButtonPress = false; isCardPressed = false; isMorePressed = false
        if !isCoverMode { hoverSession?.showsHand = (spec.onCardTap != nil) && !isMoreHovered }
        syncVisualLayers(animated: false)
    }

    func handleCoverSessionHover(_ hovered: Bool) {
        if let id = spec.cardID { spec.highlightModel?.noteHover(hovered, id: id, showsHand: true) }
    }

    func handleRowHoverChanged(_ hovered: Bool) {
        guard isCardPointerHovered != hovered else { return }
        isCardPointerHovered = hovered
        if !hovered { isMoreHovered = false; hoverSession?.showsHand = spec.onCardTap != nil }
        syncVisualLayers(animated: false)
    }

    func handleHoverWindowPoint(_ windowPoint: CGPoint?) {
        if isTrackingCardPress { setMoreHovered(false); return }
        if isTrackingMoreButtonPress { return }
        let next = windowPoint.map { spec.chromeKind.hasMoreButton && !isMoreFrozen && showsMoreButton && moreButtonRect.contains(convert($0, from: nil)) } ?? false
        if next != isMoreHovered { setMoreHovered(next); syncVisualLayers(animated: false) }
    }

    private func setMoreHovered(_ hovered: Bool) {
        let effective = hovered && !isMoreFrozen
        guard isMoreHovered != effective else { return }
        isMoreHovered = effective
        if isCoverMode {
            if let id = spec.cardID { spec.highlightModel?.noteActionButtonHover(effective, id: id) }
        } else {
            hoverSession?.showsHand = (spec.onCardTap != nil) && !effective && !isTrackingMoreButtonPress
            AppPointerShape.reevaluate(in: window)
        }
    }

    func syncFromApply() {
        if boundMoreAnchor !== spec.moreMenuAnchor { boundMoreAnchor?.unbind(view: self); boundMoreAnchor = spec.moreMenuAnchor }
        syncMoreAnchorBinding()
        if isCoverMode, let model = spec.highlightModel, let id = spec.cardID, !id.isEmpty {
            if !(highlightSubscription?.matches(model: model, cardID: id) ?? false) {
                highlightSubscription?.cancel()
                isCardPointerHovered = model.isPointerHovered(id)
                highlightSubscription = model.subscribeHover(for: id) { [weak self] hovered in
                    guard let self else { return }
                    self.isCardPointerHovered = hovered
                    if !hovered { self.setMoreHovered(false) }
                    self.syncVisualLayers(animated: true)
                }
            }
        } else {
            highlightSubscription?.cancel(); highlightSubscription = nil
        }
        let nowLayerFrozen = isEffectivelyLayerFrozen, nowMoreFrozen = isMoreFrozen
        if nowLayerFrozen && !lastLayerFrozen { isTrackingCardPress = false; isCardPressed = false }
        if nowMoreFrozen && !lastMoreFrozen { isTrackingMoreButtonPress = false; isMorePressed = false; setMoreHovered(false) }
        lastLayerFrozen = nowLayerFrozen; lastMoreFrozen = nowMoreFrozen
        syncRegistrations()
        syncVisualLayers(animated: false)
    }

    private func syncMoreAnchorBinding() {
        guard let anchor = spec.moreMenuAnchor else { return }
        if window != nil && spec.chromeKind.hasMoreButton {
            anchor.bind(view: self) { [weak self] in self?.moreButtonRect }
        } else {
            anchor.unbind(view: self)
        }
    }

    private func ensureLayer(_ storage: inout CALayer?, z: CGFloat, on rootLayer: CALayer) -> CALayer {
        if let existing = storage { return existing }
        let l = CALayer()
        l.actions = cardDisabledLayerActions; l.cornerCurve = .continuous; l.zPosition = z
        rootLayer.addSublayer(l); storage = l
        return l
    }

    func syncVisualLayers(animated: Bool, forceColors: Bool = false) {
        let chromeHovered: Bool = if case .cover(_, let sel, _, _, _) = spec.chromeKind { isCardPointerHovered && !sel } else { isCardPointerHovered }
        (revealBox?.chromeBackgroundView as? WorkbenchCardChromeBackgroundView)?.applyChrome(
            kind: spec.chromeKind, isHovered: chromeHovered, isPressed: isCardPressed,
            isFocused: isCardFocused, animated: animated, forceColors: forceColors
        )
        guard let rootLayer = layer else { return }
        let needsFocusRing = spec.showsFocusRingOverlay && isCardFocused, needsMore = showsMoreButton
        guard needsFocusRing || needsMore || cardFocusRingLayer?.isHidden == false || moreBgLayer?.isHidden == false else {
            syncCoverBadgeMask()
            return
        }
        let palette = (needsFocusRing || needsMore) ? WorkbenchCardVisualPalette.resolve(for: self, cached: &cachedPalette, force: forceColors) : nil
        CATransaction.begin(); CATransaction.setDisableActions(true)
        if needsFocusRing, let palette {
            let ring = ensureLayer(&cardFocusRingLayer, z: 0, on: rootLayer)
            ring.isHidden = false; ring.frame = bounds; ring.cornerRadius = spec.focusRingCornerRadius
            ring.borderWidth = WorkbenchControlMetrics.redesignFocusRingWidth; ring.borderColor = palette.focusRing
        } else {
            cardFocusRingLayer?.isHidden = true
        }
        syncMoreButtonLayers(on: rootLayer, palette: palette)
        CATransaction.commit()
        syncCoverBadgeMask()
    }

    func syncCoverBadgeMask() {
        guard let badgeView = coverBadgeHost?.badgeView else { return }
        guard isCoverMode, showsMoreButton, window != nil, badgeView.window === window else {
            badgeView.applyMoreButtonOcclusion(rectInBadgeView: nil, cornerRadius: 0)
            return
        }
        badgeView.applyMoreButtonOcclusion(
            rectInBadgeView: badgeView.convert(moreButtonRect, from: self),
            cornerRadius: WorkbenchControlMetrics.redesignCornerRadius
        )
    }

    private func syncMoreButtonLayers(on rootLayer: CALayer, palette: WorkbenchCardVisualPalette?) {
        guard showsMoreButton, let palette else {
            moreBgLayer?.isHidden = true; moreFocusRingLayer?.isHidden = true; moreFocusBackingLayer?.isHidden = true
            return
        }
        let btnRect = moreButtonRect, r = WorkbenchControlMetrics.redesignCornerRadius
        let bg = ensureLayer(&moreBgLayer, z: 1, on: rootLayer)
        let iconLayer = ensureLayer(&moreIconLayer, z: 0, on: bg)
        iconLayer.contentsGravity = .resizeAspect
        bg.isHidden = false; bg.frame = btnRect; bg.cornerRadius = r
        let iconSize = WorkbenchControlMetrics.redesignControlIconSize, inset = (btnRect.width - iconSize) * 0.5
        iconLayer.frame = CGRect(x: inset, y: inset, width: iconSize, height: iconSize)
        iconLayer.contentsScale = palette.scale
        switch spec.chromeKind {
        case .cover(_, _, _, let open, _):
            bg.backgroundColor = isMorePressed ? palette.coverActionBgPressed : ((open || isMoreHovered) ? palette.coverActionBgHover : palette.coverActionBg)
        case .row(_, _, let cardOpen, let btnOpen):
            bg.backgroundColor = isMorePressed ? palette.rowActionBgPressed : ((btnOpen || (isMoreHovered && !(cardOpen && !btnOpen))) ? palette.rowActionBgHover : nil)
        }
        let iconImage = isCoverMode ? palette.coverMoreIcon : palette.rowMoreIcon
        if iconLayer.contents as AnyObject? !== iconImage { iconLayer.contents = iconImage }

        guard isMoreFocused else { moreFocusRingLayer?.isHidden = true; moreFocusBackingLayer?.isHidden = true; return }
        let lw = WorkbenchControlMetrics.redesignFocusRingWidth
        let ring = ensureLayer(&moreFocusRingLayer, z: 3, on: rootLayer)
        ring.isHidden = false; ring.borderWidth = lw
        if isCoverMode {
            let bw = WorkbenchControlMetrics.redesignControlBorderWidth, outer = lw + bw
            let backing = ensureLayer(&moreFocusBackingLayer, z: 2, on: rootLayer)
            backing.isHidden = false; backing.frame = btnRect.insetBy(dx: -outer, dy: -outer); backing.cornerRadius = r + outer; backing.borderWidth = bw
            ring.frame = btnRect.insetBy(dx: -lw, dy: -lw); ring.cornerRadius = r + lw
            backing.borderColor = palette.coverActionFocusRingBacking
            ring.borderColor = palette.coverActionFocusRing
        } else {
            moreFocusBackingLayer?.isHidden = true
            let outer = WorkbenchControlMetrics.redesignFocusRingOffset + lw
            ring.frame = btnRect.insetBy(dx: -outer, dy: -outer); ring.cornerRadius = r + outer
            ring.borderColor = palette.focusRing
        }
    }

    func containsClickableBody(atWindowPoint wp: CGPoint, in window: NSWindow) -> Bool {
        guard spec.onCardTap != nil, self.window === window, !isEffectivelyLayerFrozen,
              let local = localPointIfHit(atWindowPoint: wp)
        else { return false }
        return !(spec.chromeKind.hasMoreButton && moreButtonRect.contains(local))
    }

    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); cachedPalette = nil; syncVisualLayers(animated: false, forceColors: true) }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); cachedPalette = nil; syncVisualLayers(animated: false, forceColors: true) }
    override func layout() { super.layout(); syncVisualLayers(animated: false); accessibilityCoordinator?.completePendingUnmountedRevealIfReady() }
    override func viewDidHide() { super.viewDidHide(); hoverSession?.invalidateGeometryCache(); hoverSession?.scheduleSyncIfNeeded() }
    override func viewDidUnhide() { super.viewDidUnhide(); hoverSession?.invalidateGeometryCache(); hoverSession?.scheduleSyncIfNeeded() }
    override func setFrameSize(_ newSize: NSSize) {
        let changed = frame.size != newSize; super.setFrameSize(newSize)
        if changed { hoverSession?.invalidateGeometryCache(); hoverSession?.scheduleSyncIfNeeded(); syncVisualLayers(animated: false) }
    }
    override func setFrameOrigin(_ newOrigin: NSPoint) {
        let changed = frame.origin != newOrigin; super.setFrameOrigin(newOrigin)
        if changed { hoverSession?.invalidateGeometryCache(); hoverSession?.scheduleSyncIfNeeded() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        cachedPalette = nil
        hoverSession?.invalidateGeometryCache()
        hoverSession?.scheduleSyncIfNeeded(detachedOnly: window == nil)
        if window != nil { Self.registeredLiveProbes.add(self) } else { Self.registeredLiveProbes.remove(self); endTrackedPressFromNotification() }
        syncMoreAnchorBinding(); syncRegistrations()
        if window != nil {
            syncFromApply()
            DispatchQueue.main.async { [weak self] in
                guard let self, self.window != nil, let coord = self.accessibilityCoordinator, let scope = self.accessibilityScope else {
                    self?.setFocused(card: false, more: false); return
                }
                let c = self.spec.accessibilityNodeID.flatMap { !$0.isEmpty ? coord.isScopedNodeFocused($0, in: scope) : nil } ?? false
                let m = self.spec.moreAccessibilityNodeID.flatMap { !$0.isEmpty ? coord.isScopedNodeFocused($0, in: scope) : nil } ?? false
                self.setFocused(card: c, more: m)
                if c || m { coord.completePendingUnmountedRevealIfReady() }
            }
        }
    }

    private func setFocused(card: Bool? = nil, more: Bool? = nil) {
        var changed = false
        if let card, isCardFocused != card { isCardFocused = card; changed = true }
        if let more, isMoreFocused != more { isMoreFocused = more; changed = true }
        if changed { syncVisualLayers(animated: false) }
    }

    private func makeAccessibilityKey(nodeID: String?, isEnabled: Bool) -> AccessibilityKey? {
        guard let window, let coord = accessibilityCoordinator, let scope = accessibilityScope, let id = nodeID, !id.isEmpty else { return nil }
        return AccessibilityKey(window: ObjectIdentifier(window), coordinator: ObjectIdentifier(coord), scope: scope, nodeID: id, section: accessibilitySection, group: accessibilityGroup, isEnabled: isEnabled)
    }

    private func syncNode(slot: inout AccessibilitySlot, desired: AccessibilityKey?, subOrder: Int, revealBox: AccessibilityRevealContainerBox?, onFocus: @escaping (Bool) -> Void, onActivate: @escaping () -> Bool) {
        guard let key = desired, let coord = accessibilityCoordinator else {
            if let oldCoord = slot.coordinator, let oldKey = slot.key { oldCoord.unregisterMountedNode(oldKey.nodeID, in: oldKey.scope, ownerToken: ObjectIdentifier(self)) }
            slot = AccessibilitySlot(); onFocus(false); return
        }
        guard key != slot.key else { return }
        if let oldCoord = slot.coordinator, let oldKey = slot.key, oldKey.coordinator != key.coordinator || oldKey.scope != key.scope || oldKey.nodeID != key.nodeID {
            oldCoord.unregisterMountedNode(oldKey.nodeID, in: oldKey.scope, ownerToken: ObjectIdentifier(self))
        }
        slot = AccessibilitySlot(coordinator: coord, key: key)
        coord.registerMountedNode(key.nodeID, in: key.scope, node: .init(
            ownerToken: ObjectIdentifier(self), view: self, revealBox: revealBox,
            section: key.section, group: key.group, subOrder: subOrder, isEnabled: key.isEnabled, isTextInput: false,
            onVisualFocusChange: onFocus, onActivate: onActivate
        ))
    }

    private func syncRegistrations() {
        let wantRC = effectiveRightClickEnabled && window != nil
        if wantRC != isRightClickRegistered {
            isRightClickRegistered = wantRC
            if wantRC { Self.registeredRightClickProbes.add(self) } else { Self.registeredRightClickProbes.remove(self) }
        }
        let wantClick = spec.onCardTap != nil && window != nil
        if wantClick != isClickableCardRegistered {
            isClickableCardRegistered = wantClick
            if wantClick { Self.registeredClickableCards.add(self) } else { Self.registeredClickableCards.remove(self) }
        }
        syncNode(
            slot: &cardAccSlot,
            desired: makeAccessibilityKey(nodeID: spec.accessibilityNodeID, isEnabled: spec.isAccessibilityEnabled),
            subOrder: 0, revealBox: nil,
            onFocus: { [weak self] in self?.setFocused(card: $0) },
            onActivate: { [weak self] in self?.spec.onAccessibilityActivate() ?? false }
        )
        syncNode(
            slot: &moreAccSlot,
            desired: spec.chromeKind.hasMoreButton ? makeAccessibilityKey(nodeID: spec.moreAccessibilityNodeID, isEnabled: spec.isAccessibilityEnabled && isCoverEnabled && !isMoreFrozen) : nil,
            subOrder: 1, revealBox: revealBox,
            onFocus: { [weak self] in self?.setFocused(more: $0) },
            onActivate: { [weak self] in
                guard let self, !self.isMoreFrozen else { return false }
                if let a = self.spec.onAccessibilityActivateMoreMenu { a(); return true }
                if let o = self.spec.onOpenMoreMenu { o(); return true }
                return false
            }
        )
    }

    func dismantle() {
        if coverBadgeHost?.probeView === self { coverBadgeHost?.probeView = nil }
        coverBadgeHost?.badgeView?.applyMoreButtonOcclusion(rectInBadgeView: nil, cornerRadius: 0)
        coverBadgeHost = nil
        highlightSubscription?.cancel(); highlightSubscription = nil
        boundMoreAnchor?.unbind(view: self); boundMoreAnchor = nil
        hoverSession?.onHoverWindowPoint = nil; hoverSession?.handleViewDisappeared(); hoverSession = nil
        Self.registeredLiveProbes.remove(self); unregisterFromRegistry()
        if isRightClickRegistered { Self.registeredRightClickProbes.remove(self); isRightClickRegistered = false }
        if isClickableCardRegistered { Self.registeredClickableCards.remove(self); isClickableCardRegistered = false }
        syncNode(slot: &cardAccSlot, desired: nil, subOrder: 0, revealBox: nil, onFocus: { _ in }, onActivate: { false })
        syncNode(slot: &moreAccSlot, desired: nil, subOrder: 1, revealBox: nil, onFocus: { _ in }, onActivate: { false })
    }
}

private struct WorkbenchCardInteractionProbe: NSViewRepresentable {
    let hoverSession: PointerHoverSession
    let revealBox: AccessibilityRevealContainerBox
    let coverBadgeHost: WorkbenchCardCoverBadgeHost
    let spec: WorkbenchCardSurfaceSpec

    func makeNSView(context: Context) -> WorkbenchCardInteractionProbeView {
        #if DEBUG
        DebugGridScrollDiagnostics.recordProbeNativeViewMake()
        #endif
        let view = WorkbenchCardInteractionProbeView()
        apply(to: view, env: context.environment)
        return view
    }
    func updateNSView(_ nsView: WorkbenchCardInteractionProbeView, context: Context) {
        #if DEBUG
        DebugGridScrollDiagnostics.recordProbeNativeViewUpdate()
        #endif
        apply(to: nsView, env: context.environment)
    }
    static func dismantleNSView(_ nsView: WorkbenchCardInteractionProbeView, coordinator _: Void) {
        #if DEBUG
        DebugGridScrollDiagnostics.recordProbeNativeViewDismantle()
        #endif
        nsView.dismantle()
    }
    private func apply(to view: WorkbenchCardInteractionProbeView, env: EnvironmentValues) {
        let layers = env.interfaceLayers, lc = env.interfaceLayerContext
        view.hoverSession = hoverSession; hoverSession.probeView = view
        view.revealBox = revealBox; revealBox.view = view
        view.coverBadgeHost = coverBadgeHost; coverBadgeHost.probeView = view
        view.spec = spec
        view.isActive = spec.tracksDragRegion && env.isPlayerUIVisible && !lc.isCovered && !lc.isFrozen && layers?.isCovered(lc.layer) != true
        view.interfaceLayers = layers; view.layerContext = lc
        view.accessibilityCoordinator = env.workbenchAccessibility
        view.accessibilityScope = env.resolvedWorkbenchAccessibilityScope
        view.accessibilitySection = env.workbenchAccessibilitySection
        view.accessibilityGroup = env.workbenchAccessibilityGroup
        view.effectiveRightClickEnabled = spec.rightClickEnabled && !lc.isCovered
        if case .cover = spec.chromeKind {
            hoverSession.action = { [weak view] in view?.handleCoverSessionHover($0) }
        } else {
            hoverSession.action = { [weak view] in view?.handleRowHoverChanged($0) }
            hoverSession.showsHand = (spec.onCardTap != nil) && !view.isMoreInteractiveForHandSuppression
        }
        hoverSession.onHoverWindowPoint = { [weak view] in view?.handleHoverWindowPoint($0) }
        view.syncFromApply()
    }
}

struct WorkbenchCardInteractionSurfaceModifier: ViewModifier {
    let spec: WorkbenchCardSurfaceSpec
    @Environment(\.interfaceLayers) private var interfaceLayers
    @Environment(\.interfaceLayerContext) private var layerContext
    @Environment(\.workbenchAccessibilityRevealContainer) private var enclosingRevealContainer
    @StateObject private var hoverSession = PointerHoverSession()
    @State private var revealBox = AccessibilityRevealContainerBox()
    @State private var coverBadgeHost = WorkbenchCardCoverBadgeHost()

    func body(content: Content) -> some View {
        let _ = hoverSession.configure(registry: interfaceLayers, layerContext: layerContext, showsHand: spec.showsHand)
        content
            .environment(\.workbenchAccessibilityRevealContainer, enclosingRevealContainer ?? revealBox)
            .environment(\.workbenchCardCoverBadgeHost, coverBadgeHost)
            .background(WorkbenchCardChromeBackground(revealBox: revealBox))
            .overlay(WorkbenchCardInteractionProbe(hoverSession: hoverSession, revealBox: revealBox, coverBadgeHost: coverBadgeHost, spec: spec))
            .syncPointerHoverSessionLifecycle(hoverSession, registry: interfaceLayers, layerContext: layerContext, observedFreeze: layerContext.isFrozen)
            .onChange(of: spec.showsHand) { newShowsHand in
                hoverSession.showsHand = newShowsHand
                AppPointerShape.reevaluate(in: hoverSession.probeView?.window)
            }
    }
}

struct LibraryOverviewCardSurface<Content: View>: View {
    let highlight: CardHighlightModel
    let cardID: String
    var isSelected = false
    var isEnabled = true
    var isMoreMenuOpen = false
    var accessibilityNodeID: String? = nil
    var moreAccessibilityNodeID: String? = nil
    var moreMenuAnchor: MenuAnchorHandle? = nil
    var rightClickEnabled = false
    var onRightClick: ((CGPoint) -> Void)? = nil
    var onOpenMoreMenu: (() -> Void)? = nil
    var onAccessibilityActivateMoreMenu: (() -> Void)? = nil
    let action: () -> Void
    var onAccessibilityActivate: (() -> Void)? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        let hasMore = moreMenuAnchor != nil && onOpenMoreMenu != nil
        content()
            .padding(WorkbenchControlMetrics.redesignLibraryMediaCardHoverPadding)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .contentShape(Rectangle())
            .modifier(WorkbenchCardInteractionSurfaceModifier(spec: WorkbenchCardSurfaceSpec(
                chromeKind: .cover(animatesHover: highlight.animatesHoverBackground, isSelected: isSelected, isEnabled: isEnabled, isMoreMenuOpen: isMoreMenuOpen, hasMoreButton: hasMore),
                highlightModel: highlight, cardID: cardID, tracksDragRegion: true,
                focusRingCornerRadius: WorkbenchControlMetrics.redesignLibraryMediaCardHoverRadius,
                accessibilityNodeID: accessibilityNodeID, moreAccessibilityNodeID: hasMore ? moreAccessibilityNodeID : nil,
                isAccessibilityEnabled: isEnabled, rightClickEnabled: rightClickEnabled,
                onRightClick: { onRightClick?($0) }, onCardAction: action,
                moreMenuAnchor: hasMore ? moreMenuAnchor : nil, onOpenMoreMenu: onOpenMoreMenu,
                onAccessibilityActivate: { guard isEnabled else { return false }; (onAccessibilityActivate ?? action)(); return true },
                onAccessibilityActivateMoreMenu: onAccessibilityActivateMoreMenu
            )))
            .opacity(isEnabled ? 1 : 0.55)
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

private struct LibraryGridScrollCoordinatorKey: EnvironmentKey {
    static let defaultValue: LibraryGridScrollCoordinator? = nil
}

private extension EnvironmentValues {
    var libraryGridScrollCoordinator: LibraryGridScrollCoordinator? {
        get { self[LibraryGridScrollCoordinatorKey.self] }
        set { self[LibraryGridScrollCoordinatorKey.self] = newValue }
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
    @Environment(\.interfaceLayerContext) private var layerContext
    @Environment(\.isWorkbenchSidebarVisible) private var isWorkbenchSidebarVisible
    @Environment(\.workbenchMediaAccessibilitySelectHandler) private var mediaSelectHandler
    @State private var scrollCoordinator = LibraryGridScrollCoordinator()

    func body(content: Content) -> some View {
        let isWorkbench = scope == .workbench && !highlight.keepsCurrentWhenPointerLeaves
        let _ = isWorkbench ? highlight.syncSelectedDuringRender(workbenchAccessibility?.focusedWorkbenchSelectedCardID) : ()
        let maxColumns = isWorkbench && isWorkbenchSidebarVisible
            ? WorkbenchControlMetrics.redesignLibraryRecentGridMaxColumnsWithSidebar
            : WorkbenchControlMetrics.redesignLibraryRecentGridMaxColumnsWithoutSidebar
        let descriptor = WorkbenchMediaGridDescriptor(
            orderedCardIDs: orderedCardIDs,
            availableCardIDs: availableCardIDs,
            columnCount: maxColumns,
            maxColumns: maxColumns,
            sectionItemCounts: sectionItemCounts,
            includesMoreButtons: layerContext.layer == .workbenchPage
        )
        let source: AccessibilityRangeSource = scope != nil ? .grid(descriptor) : .slots([])

        content
            .environment(\.libraryGridScrollCoordinator, scrollCoordinator)
            .workbenchAccessibilityFocusRange(
                id: rangeID,
                source: source,
                onFocusChange: { nodeID in
                    guard let nodeID,
                          let cardID = descriptor.selectedCardID(for: nodeID)
                    else {
                        return
                    }
                    PointerHoverScrollState.shared.suppressHoverUntilMouseMoves(for: .main)
                    mediaSelectHandler?(cardID)
                },
                reveal: { nodeID, _ in
                    guard let cardID = AccessibilityNodeID.workbenchMediaCardID(from: nodeID),
                          let index = orderedCardIDs.firstIndex(of: cardID)
                    else { return }
                    let columns = scrollCoordinator.currentSteadyPlan?.columnCount ?? maxColumns
                    scrollCoordinator.revealItemSynchronously(
                        at: index,
                        isFirstRow: PlaybackMediaSelectionStore.isFirstRow(
                            index: index, itemCount: orderedCardIDs.count,
                            columnCount: columns, sectionItemCounts: sectionItemCounts
                        )
                    )
                }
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

    func workbenchMediaCardGridHost() -> some View {
        modifier(WorkbenchMediaCardGridHostModifier())
    }
}

private struct WorkbenchMediaCardGridHostModifier: ViewModifier {
    @Environment(\.interfaceLayerContext) private var layerContext

    func body(content: Content) -> some View {
        if layerContext.layer == .workbenchPage {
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
