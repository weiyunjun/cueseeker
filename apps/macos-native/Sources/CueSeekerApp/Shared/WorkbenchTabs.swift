import SwiftUI

/// The one Tabs / Tab implementation in the App: a label over a sliding
/// selection indicator. Recent topbar, Playback Overlay topbar, and the Task
/// dialog header all share it so top-level view switchers read identically.
struct WorkbenchTabs<Value: Hashable>: View {
    struct Item: Identifiable {
        let value: Value
        let label: String
        var badgeCount: Int = 0
        let accessibilityIdentifier: String
        var accessibilityNodeID: String? = nil
        var isEnabled: Bool = true

        var id: Value { value }
    }

    let items: [Item]
    let selection: Value?
    /// Pulls the first label flush with the surrounding content instead of
    /// leaving it inset by the hit-area padding every tab carries.
    var isLeadingEdgeAligned = false
    let onSelect: (Value) -> Void
    private let localizationRevision = AppLocalizationRevisionStore.shared.revision
    @ObservedObject private var localizationObserver = AppLocalizationRevisionStore.shared

    var body: some View {
        let _ = (localizationRevision, localizationObserver.revision)
        let selectedIndex = selection.flatMap { current in
            items.firstIndex(where: { $0.value == current })
        }
        WorkbenchTabsLayout(
            itemCount: items.count,
            indicatorPosition: Double(selectedIndex ?? 0)
        ) {
            ForEach(items) { item in
                let isSelected = selection == item.value
                Button {
                    onSelect(item.value)
                } label: {
                    VStack(spacing: PlaybackOverlayMetrics.tabIndicatorGap) {
                        HStack(
                            alignment: .top,
                            spacing: WorkbenchControlMetrics.redesignTabBadgeSuperscriptGapX
                        ) {
                            DirectClipTextLayout {
                                WorkbenchTabLabel(
                                    label: item.label,
                                    selectionProgress: isSelected ? 1 : 0
                                )
                            }
                            .clipped()

                            if item.badgeCount > 0 {
                                TaskCountBadge(
                                    count: item.badgeCount,
                                    background: WorkbenchRedesignColors.badgeNeutralBg,
                                    textColor: WorkbenchRedesignColors.textSecondary,
                                    style: .superscript
                                )
                                .padding(.top, WorkbenchControlMetrics.redesignTaskCountBadgeSuperscriptTopInset)
                                .fixedSize()
                                .layoutPriority(1)
                            }
                        }

                        Color.clear
                            .frame(
                                width: 0,
                                height: PlaybackOverlayMetrics.tabIndicatorHeight
                            )
                    }
                    .padding(.horizontal, PlaybackOverlayMetrics.tabHorizontalPadding)
                    .workbenchControlAccessibility(
                        nodeID: item.accessibilityNodeID,
                        isEnabled: item.isEnabled,
                        cornerRadius: WorkbenchControlMetrics.redesignFieldRadius,
                        onActivate: {
                            onSelect(item.value)
                            return true
                        }
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(StaticButtonStyle())
                .focusable(false)
                .accessibilityLabel(item.label)
                .accessibilityValue(
                    isSelected ? L("facet.selected") : L("facet.not_selected")
                )
                .accessibilityIdentifier(item.accessibilityIdentifier)
                .cueSeekerInteractiveControl()
            }

            if selectedIndex != nil {
                Capsule()
                    .fill(WorkbenchRedesignColors.textPrimary)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .animation(PlaybackOverlayMetrics.tabSelectionAnimation, value: selection)
        .padding(
            .leading,
            isLeadingEdgeAligned
                ? -PlaybackOverlayMetrics.tabHorizontalPadding
                : 0
        )
    }
}

struct WorkbenchTabsLayout: Layout, Animatable {
    struct CachedTabMetrics {
        let naturalSize: CGSize
        let minimumWidth: CGFloat
    }

    var itemCount: Int
    var indicatorPosition: Double

    nonisolated var animatableData: Double {
        get { indicatorPosition }
        set { indicatorPosition = newValue }
    }

    static func topHitExtension(
        forLabelHeight labelHeight: CGFloat,
        indicatorGap: CGFloat = PlaybackOverlayMetrics.tabIndicatorGap,
        indicatorHeight: CGFloat = PlaybackOverlayMetrics.tabIndicatorHeight,
        targetControlHeight: CGFloat = WorkbenchControlMetrics.redesignIconButtonSize
    ) -> CGFloat {
        let contentHeight = max(0, labelHeight) + indicatorGap + indicatorHeight
        return max(0, (targetControlHeight - contentHeight) / 2)
    }

    static func slotHeight(
        tabHeights: [CGFloat],
        targetControlHeight: CGFloat = WorkbenchControlMetrics.redesignIconButtonSize
    ) -> CGFloat {
        max(targetControlHeight, tabHeights.max() ?? 0)
    }

    static func resolveTabWidths(
        naturalWidths: [CGFloat],
        minimumWidths: [CGFloat],
        availableWidth: CGFloat?,
        gap: CGFloat = PlaybackOverlayMetrics.tabGap
    ) -> [CGFloat] {
        guard !naturalWidths.isEmpty else { return [] }
        let totalGap = CGFloat(max(0, naturalWidths.count - 1)) * gap
        let naturalTotal = naturalWidths.reduce(0, +) + totalGap
        guard let availableWidth, availableWidth < naturalTotal else {
            return naturalWidths
        }

        let shrinkables = zip(naturalWidths, minimumWidths).map { max(0, $0 - $1) }
        let totalShrinkable = shrinkables.reduce(0, +)
        guard totalShrinkable > 0 else {
            return minimumWidths
        }

        let neededShrink = min(totalShrinkable, max(0, naturalTotal - availableWidth))
        if neededShrink >= totalShrinkable {
            return minimumWidths
        }
        return zip(naturalWidths, shrinkables).map { natural, shrinkable in
            natural - neededShrink * (shrinkable / totalShrinkable)
        }
    }

    static func resolveIndicatorFrame(tabRects: [CGRect], indicatorPosition: Double) -> CGRect {
        guard !tabRects.isEmpty else { return .zero }
        let clamped = min(max(indicatorPosition, 0), Double(tabRects.count - 1))
        let low = Int(floor(clamped))
        let high = min(tabRects.count - 1, low + 1)
        let t = CGFloat(clamped - Double(low))
        let start = PlaybackOverlayMetrics.tabIndicatorFrame(for: tabRects[low])
        let end = PlaybackOverlayMetrics.tabIndicatorFrame(for: tabRects[high])
        return CGRect(
            x: start.minX + (end.minX - start.minX) * t,
            y: start.minY + (end.minY - start.minY) * t,
            width: start.width + (end.width - start.width) * t,
            height: start.height + (end.height - start.height) * t
        )
    }

    func makeCache(subviews: Subviews) -> [CachedTabMetrics] {
        subviews.prefix(min(max(0, itemCount), subviews.count)).map { subview in
            let naturalSize = subview.sizeThatFits(.unspecified)
            let minimumWidth = subview.sizeThatFits(
                ProposedViewSize(width: 0, height: naturalSize.height)
            ).width
            return CachedTabMetrics(naturalSize: naturalSize, minimumWidth: minimumWidth)
        }
    }

    func updateCache(_ cache: inout [CachedTabMetrics], subviews: Subviews) {
        cache = makeCache(subviews: subviews)
    }

    func explicitAlignment(of _: HorizontalAlignment, in _: CGRect, proposal _: ProposedViewSize, subviews _: Subviews, cache _: inout [CachedTabMetrics]) -> CGFloat? { nil }
    func explicitAlignment(of _: VerticalAlignment, in _: CGRect, proposal _: ProposedViewSize, subviews _: Subviews, cache _: inout [CachedTabMetrics]) -> CGFloat? { nil }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout [CachedTabMetrics]) -> CGSize {
        if cache.count != min(max(0, itemCount), subviews.count) { updateCache(&cache, subviews: subviews) }
        guard !cache.isEmpty else { return .zero }
        let resolvedWidths = Self.resolveTabWidths(
            naturalWidths: cache.map(\.naturalSize.width),
            minimumWidths: cache.map(\.minimumWidth),
            availableWidth: proposal.width
        )
        let width = resolvedWidths.reduce(0, +) + CGFloat(max(0, resolvedWidths.count - 1)) * PlaybackOverlayMetrics.tabGap
        return CGSize(
            width: width,
            height: Self.slotHeight(tabHeights: cache.map(\.naturalSize.height))
        )
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache: inout [CachedTabMetrics]) {
        let tabCount = min(max(0, itemCount), subviews.count)
        if cache.count != tabCount { updateCache(&cache, subviews: subviews) }
        let resolvedWidths = Self.resolveTabWidths(
            naturalWidths: cache.map(\.naturalSize.width),
            minimumWidths: cache.map(\.minimumWidth),
            availableWidth: bounds.width
        )
        let resolvedSlotHeight = Self.slotHeight(tabHeights: cache.map(\.naturalSize.height))
        let slotMinY = bounds.minY + (bounds.height - resolvedSlotHeight) / 2
        var indicatorTargetRects: [CGRect] = []
        indicatorTargetRects.reserveCapacity(tabCount)
        var currentX = bounds.minX
        for index in 0..<tabCount {
            let entry = cache[index]
            let width = resolvedWidths[index]
            let height = entry.naturalSize.height
            let rect = CGRect(
                x: currentX,
                y: slotMinY,
                width: width,
                height: height
            )
            subviews[index].place(
                at: rect.origin,
                anchor: .topLeading,
                proposal: ProposedViewSize(width: width, height: height)
            )
            let badgeTrailingExtent = max(0, entry.minimumWidth - PlaybackOverlayMetrics.tabHorizontalPadding * 2)
            indicatorTargetRects.append(
                CGRect(
                    x: rect.minX,
                    y: rect.minY,
                    width: max(0, rect.width - badgeTrailingExtent),
                    height: rect.height
                )
            )
            currentX += width + PlaybackOverlayMetrics.tabGap
        }
        if subviews.count > tabCount, !indicatorTargetRects.isEmpty {
            let frame = Self.resolveIndicatorFrame(
                tabRects: indicatorTargetRects,
                indicatorPosition: indicatorPosition
            )
            subviews[tabCount].place(
                at: frame.origin,
                anchor: .topLeading,
                proposal: ProposedViewSize(frame.size)
            )
        }
    }
}

/// Hugs its child's natural width when space suffices and shrinks down to 0
/// while keeping the child proposed at its full natural width so `.clipped()`
/// performs direct right-edge clipping without `...` ellipsis. Also reserves
/// the upward hit-area extension above the label so every Tab aligns its top
/// edge with adjacent `32px` icon buttons while keeping text and indicator fixed.
private struct DirectClipTextLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        guard let subview = subviews.first else { return .zero }
        let ideal = subview.sizeThatFits(.unspecified)
        let topExtension = WorkbenchTabsLayout.topHitExtension(forLabelHeight: ideal.height)
        let width = proposal.width.map { min(ideal.width, max(0, $0)) } ?? ideal.width
        return CGSize(width: width, height: topExtension + ideal.height)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        guard let subview = subviews.first else { return }
        let ideal = subview.sizeThatFits(.unspecified)
        let topExtension = WorkbenchTabsLayout.topHitExtension(forLabelHeight: ideal.height)
        subview.place(
            at: CGPoint(x: bounds.minX, y: bounds.minY + topExtension),
            anchor: .topLeading,
            proposal: ProposedViewSize(ideal)
        )
    }
}

private struct WorkbenchTabLabel: View, Animatable {
    let label: String
    var selectionProgress: Double

    nonisolated var animatableData: Double {
        get { selectionProgress }
        set { selectionProgress = newValue }
    }

    var body: some View {
        Text(label)
            .font(.system(
                size: PlaybackOverlayMetrics.tabFontSize,
                weight: PlaybackOverlayMetrics.tabFontWeight
            ))
            .lineLimit(1)
            .foregroundStyle(
                Color(nsColor: PlaybackOverlayMetrics.interpolatedTabTextColor(
                    progress: selectionProgress
                ))
            )
    }
}
