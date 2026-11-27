import SwiftUI

/// The one Tabs / Tab implementation in the App: a label over a sliding
/// selection indicator. Recent topbar, Playback Overlay topbar, and the Task
/// dialog header all share it so top-level view switchers read identically.
struct WorkbenchTabs<Value: Hashable>: View {
    struct Item: Identifiable {
        let value: Value
        let label: String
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
    @Environment(\.isSizeTransitionFrozen) private var isSizeTransitionFrozen
    private let localizationRevision = AppLocalizationRevisionStore.shared.revision
    @ObservedObject private var localizationObserver = AppLocalizationRevisionStore.shared

    var body: some View {
        let _ = (localizationRevision, localizationObserver.revision)
        let selectedIndex = selection.flatMap { current in
            items.firstIndex(where: { $0.value == current })
        }
        WorkbenchTabsLayout(
            itemCount: items.count,
            indicatorPosition: Double(selectedIndex ?? 0),
            hasSelection: selectedIndex != nil
        ) {
            ForEach(items) { item in
                let isSelected = selection == item.value
                Button {
                    guard !isSizeTransitionFrozen else { return }
                    onSelect(item.value)
                } label: {
                    VStack(spacing: PlaybackOverlayMetrics.tabIndicatorGap) {
                        WorkbenchTabLabel(
                            label: item.label,
                            selectionProgress: isSelected ? 1 : 0
                        )

                        Color.clear
                            .frame(
                                width: PlaybackOverlayMetrics.tabIndicatorWidth,
                                height: PlaybackOverlayMetrics.tabIndicatorHeight
                            )
                    }
                    .padding(.horizontal, PlaybackOverlayMetrics.tabHorizontalPadding)
                    .workbenchControlAccessibility(
                        nodeID: item.accessibilityNodeID,
                        isEnabled: item.isEnabled && !isSizeTransitionFrozen,
                        cornerRadius: WorkbenchControlMetrics.redesignFieldRadius,
                        onActivate: {
                            guard !isSizeTransitionFrozen else { return false }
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
    var itemCount: Int
    var indicatorPosition: Double
    var hasSelection: Bool

    nonisolated var animatableData: Double {
        get { indicatorPosition }
        set { indicatorPosition = newValue }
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

    func makeCache(subviews: Subviews) -> [CGSize] {
        subviews.prefix(min(max(0, itemCount), subviews.count)).map { $0.sizeThatFits(.unspecified) }
    }

    func updateCache(_ cache: inout [CGSize], subviews: Subviews) {
        cache = makeCache(subviews: subviews)
    }

    func explicitAlignment(of _: HorizontalAlignment, in _: CGRect, proposal _: ProposedViewSize, subviews _: Subviews, cache _: inout [CGSize]) -> CGFloat? { nil }
    func explicitAlignment(of _: VerticalAlignment, in _: CGRect, proposal _: ProposedViewSize, subviews _: Subviews, cache _: inout [CGSize]) -> CGFloat? { nil }

    func sizeThatFits(proposal _: ProposedViewSize, subviews: Subviews, cache: inout [CGSize]) -> CGSize {
        if cache.count != min(max(0, itemCount), subviews.count) { updateCache(&cache, subviews: subviews) }
        guard !cache.isEmpty else { return .zero }
        let width = cache.reduce(0) { $0 + $1.width } + CGFloat(max(0, cache.count - 1)) * PlaybackOverlayMetrics.tabGap
        return CGSize(width: width, height: cache.reduce(0) { max($0, $1.height) })
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache: inout [CGSize]) {
        let tabCount = min(max(0, itemCount), subviews.count)
        if cache.count != tabCount { updateCache(&cache, subviews: subviews) }
        var tabRects: [CGRect] = []
        tabRects.reserveCapacity(tabCount)
        var currentX = bounds.minX
        for index in 0..<tabCount {
            let size = cache[index]
            let rect = CGRect(x: currentX, y: bounds.minY + (bounds.height - size.height) / 2, width: size.width, height: size.height)
            subviews[index].place(at: rect.origin, anchor: .topLeading, proposal: ProposedViewSize(size))
            tabRects.append(rect)
            currentX += size.width + PlaybackOverlayMetrics.tabGap
        }
        if hasSelection, subviews.count > tabCount, !tabRects.isEmpty {
            let frame = Self.resolveIndicatorFrame(tabRects: tabRects, indicatorPosition: indicatorPosition)
            subviews[tabCount].place(at: frame.origin, anchor: .topLeading, proposal: ProposedViewSize(frame.size))
        }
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
