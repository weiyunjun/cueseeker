import AppKit
import SwiftUI

enum WorkbenchPageChromeRole: Equatable {
    case scrollableSummary
    case pinnedToolbar
}

struct SubtitleTableExternalChromeMetrics: Equatable {
    var scrollableHeaderHeight: CGFloat
    var pinnedHeaderHeight: CGFloat
    var bottomInset: CGFloat = 0
}

@MainActor
final class DetailChromeScrollState: ObservableObject {
    @Published fileprivate(set) var visualSummaryShiftY: CGFloat = 0
}

private final class DetailChromeLayoutSnapshot: @unchecked Sendable {
    private let lock = NSLock()
    private var stagedMetrics: SubtitleTableExternalChromeMetrics?
    private var appliedMetrics: SubtitleTableExternalChromeMetrics?
    private var scrollOffset: CGFloat = 0
    private var hasAttachedScrollView = false
    private var hasPendingAsyncFlush = false

    var topHeight: CGFloat {
        lock.lock()
        defer { lock.unlock() }
        guard let metrics = stagedMetrics ?? appliedMetrics else { return 0 }
        return metrics.scrollableHeaderHeight + metrics.pinnedHeaderHeight
    }

    func resolvedScrollOffset(fallback: CGFloat) -> CGFloat {
        lock.lock()
        defer { lock.unlock() }
        return hasAttachedScrollView ? scrollOffset : fallback
    }

    enum StageOutcome {
        case unchanged
        case stagedNeedsFlush
        case stagedFlushAlreadyPending
    }

    func stageMetrics(
        _ next: SubtitleTableExternalChromeMetrics
    ) -> StageOutcome {
        lock.lock()
        defer { lock.unlock() }
        if appliedMetrics == next {
            stagedMetrics = nil
            return .unchanged
        }
        stagedMetrics = next
        if hasPendingAsyncFlush {
            return .stagedFlushAlreadyPending
        }
        hasPendingAsyncFlush = true
        return .stagedNeedsFlush
    }

    func clearPendingAsyncFlush() {
        lock.lock()
        hasPendingAsyncFlush = false
        lock.unlock()
    }

    func consumeStagedMetrics(
        currentApplied: SubtitleTableExternalChromeMetrics?
    ) -> SubtitleTableExternalChromeMetrics? {
        lock.lock()
        defer { lock.unlock() }
        hasPendingAsyncFlush = false
        guard let staged = stagedMetrics else { return nil }
        stagedMetrics = nil
        appliedMetrics = staged
        return staged != currentApplied ? staged : nil
    }

    func resetMetrics(_ next: SubtitleTableExternalChromeMetrics?) {
        lock.lock()
        stagedMetrics = nil
        appliedMetrics = next
        hasPendingAsyncFlush = false
        lock.unlock()
    }

    func setScrollState(hasScrollView: Bool, offset: CGFloat) {
        lock.lock()
        hasAttachedScrollView = hasScrollView
        scrollOffset = max(0, offset)
        lock.unlock()
    }

    func setScrollOffset(_ offset: CGFloat) {
        lock.lock()
        scrollOffset = max(0, offset)
        lock.unlock()
    }
}

/// Owner of the Scrollbars drawn over a Workbench page.
///
/// The table publishes its real scroll container here. The page draws the
/// vertical Scrollbar across the whole page, and the table's horizontal
/// Scrollbar over the table's own width — both bound to the same container.
@MainActor
final class WorkbenchPageScrollbar: ObservableObject {
    private static let activeScrollbars = NSHashTable<WorkbenchPageScrollbar>.weakObjects()

    private weak var verticalOverlay: SubtitleTableScrollbarOverlayView?
    private weak var horizontalOverlay: SubtitleTableScrollbarOverlayView?
    private weak var scrollView: NSScrollView?
    weak var tableCoordinator: SubtitleTableView.Coordinator?

    let detailChromeScrollState = DetailChromeScrollState()
    let summaryFlowContainerToken = NSObject()
    let toolbarFlowContainerToken = NSObject()
    private nonisolated let layoutSnapshot = DetailChromeLayoutSnapshot()
    private(set) var externalChromeMetrics: SubtitleTableExternalChromeMetrics?

    var onDragStateChanged: ((Bool) -> Void)?

    init() {
        Self.activeScrollbars.add(self)
    }

    var attachedScrollView: NSScrollView? {
        scrollView
    }

    var hasScrollableHeader: Bool {
        (externalChromeMetrics?.scrollableHeaderHeight ?? 0) > 0
    }

    var externalChromeTopHeight: CGFloat {
        guard let metrics = externalChromeMetrics else { return 0 }
        return metrics.scrollableHeaderHeight + metrics.pinnedHeaderHeight
    }

    var currentScrollOffset: CGFloat {
        max(0, scrollView?.contentView.bounds.minY ?? 0)
    }

    var visualSummaryShiftY: CGFloat {
        min(currentScrollOffset, externalChromeMetrics?.scrollableHeaderHeight ?? 0)
    }

    var pinnedToolbarOriginY: CGFloat {
        max(0, (externalChromeMetrics?.scrollableHeaderHeight ?? 0) - currentScrollOffset)
    }

    var pageViewportWindowRect: CGRect? {
        guard let container = tableCoordinator?.container,
              let window = container.window,
              !container.isHiddenOrHasHiddenAncestor,
              container.bounds.width > 0,
              container.bounds.height > 0
        else {
            return nil
        }
        let containerRect = container.convert(container.bounds, to: nil).standardized
        guard let contentView = window.contentView else {
            return containerRect
        }
        let contentRect = contentView.convert(contentView.bounds, to: nil).standardized
        let pageMaxY = (window is CueSeekerMainWindow)
            ? max(contentRect.minY, contentRect.maxY - AppShellLayout.topBarHeight)
            : contentRect.maxY
        return CGRect(
            x: contentRect.minX,
            y: containerRect.minY,
            width: contentRect.width,
            height: max(0, pageMaxY - containerRect.minY)
        )
    }

    static func activeDetailScrollView(
        in window: CueSeekerMainWindow,
        at windowPoint: CGPoint
    ) -> NSScrollView? {
        for scrollbar in activeScrollbars.allObjects {
            guard let scrollView = scrollbar.scrollView,
                  scrollView.window === window,
                  !scrollView.isHiddenOrHasHiddenAncestor
            else {
                continue
            }
            let regionRect: CGRect?
            if let overlay = scrollbar.verticalOverlay,
               overlay.window === window,
               !(overlay.superview?.isHiddenOrHasHiddenAncestor ?? true),
               overlay.bounds.width > 0,
               overlay.bounds.height > 0 {
                regionRect = overlay.convert(overlay.bounds, to: nil).standardized
            } else {
                let minY = window.contentView.map { $0.convert($0.bounds, to: nil).standardized.minY }
                regionRect = scrollbar.pageViewportWindowRect.map { vp in
                    let y = minY ?? vp.minY
                    return CGRect(x: vp.minX, y: y, width: vp.width, height: max(0, vp.maxY - y))
                }
            }
            if regionRect?.contains(windowPoint) == true {
                return scrollView
            }
        }
        return nil
    }

    nonisolated var measuredExternalChromeTopHeight: CGFloat {
        layoutSnapshot.topHeight
    }

    nonisolated func resolvedDetailScrollOffset(fallback: CGFloat) -> CGFloat {
        layoutSnapshot.resolvedScrollOffset(fallback: fallback)
    }

    nonisolated func recordMeasuredExternalChromeMetrics(
        _ next: SubtitleTableExternalChromeMetrics
    ) {
        let outcome = layoutSnapshot.stageMetrics(next)
        guard outcome != .unchanged else { return }
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                tableCoordinator?.container?.needsLayout = true
            }
        }
        if outcome == .stagedNeedsFlush {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.layoutSnapshot.clearPendingAsyncFlush()
                _ = self.flushStagedExternalChromeMetrics(rebuildingTableLayout: true)
            }
        }
    }

    @discardableResult
    func flushStagedExternalChromeMetrics(
        rebuildingTableLayout: Bool
    ) -> SubtitleTableView.Coordinator.DynamicScrollAnchor? {
        guard let next = layoutSnapshot.consumeStagedMetrics(
            currentApplied: externalChromeMetrics
        ) else {
            syncDetailChromeScrollOffset(currentScrollOffset)
            return nil
        }
        return applyExternalChromeMetricsChange(
            next,
            rebuildingTableLayout: rebuildingTableLayout
        )
    }

    func updateExternalChromeMetrics(_ next: SubtitleTableExternalChromeMetrics?) {
        layoutSnapshot.resetMetrics(next)
        guard externalChromeMetrics != next else {
            syncDetailChromeScrollOffset(currentScrollOffset)
            return
        }
        _ = applyExternalChromeMetricsChange(next, rebuildingTableLayout: true)
    }

    @discardableResult
    private func applyExternalChromeMetricsChange(
        _ next: SubtitleTableExternalChromeMetrics?,
        rebuildingTableLayout: Bool
    ) -> SubtitleTableView.Coordinator.DynamicScrollAnchor? {
        let previous = externalChromeMetrics
        let scrollableHeightChanged = previous != nil
            && next != nil
            && abs((previous?.scrollableHeaderHeight ?? 0) - (next?.scrollableHeaderHeight ?? 0)) > 0.01
        let preservedAnchor = scrollableHeightChanged
            ? tableCoordinator?.captureDynamicScrollAnchorForChromeChange()
            : nil
        externalChromeMetrics = next
        syncDetailChromeScrollOffset(currentScrollOffset)
        if rebuildingTableLayout {
            tableCoordinator?.handleExternalChromeMetricsChanged(preserving: preservedAnchor)
            return nil
        }
        return preservedAnchor
    }

    func syncDetailChromeScrollOffset(_ rawOffset: CGFloat) {
        let clampedOffset = max(0, rawOffset)
        layoutSnapshot.setScrollOffset(clampedOffset)
        let maxShift = externalChromeMetrics?.scrollableHeaderHeight ?? 0
        let clamped = min(clampedOffset, maxShift)
        if abs(detailChromeScrollState.visualSummaryShiftY - clamped) > 0.01 {
            detailChromeScrollState.visualSummaryShiftY = clamped
        }
    }

    func scrollToTop() {
        tableCoordinator?.scrollToTop()
    }

    func overlayView(for axis: TableScrollbarAxis) -> SubtitleTableScrollbarOverlayView? {
        axis == .vertical ? verticalOverlay : horizontalOverlay
    }

    func attach(overlayView: SubtitleTableScrollbarOverlayView, axis: TableScrollbarAxis) {
        let alreadyAttached = self.overlayView(for: axis) === overlayView
            && overlayView.scrollView === scrollView
            && overlayView.isPresented == (scrollView != nil)
        overlayView.visibleAxes = [axis]
        switch axis {
        case .vertical:
            verticalOverlay = overlayView
        case .horizontal:
            horizontalOverlay = overlayView
        }
        overlayView.onDragStateChanged = { [weak self] isDragging in
            self?.onDragStateChanged?(isDragging)
        }
        guard !alreadyAttached else { return }
        applyBinding()
    }

    func detach(overlayView: SubtitleTableScrollbarOverlayView) {
        if verticalOverlay === overlayView { verticalOverlay = nil }
        if horizontalOverlay === overlayView { horizontalOverlay = nil }
        overlayView.onDragStateChanged = nil
        overlayView.scrollView = nil
        overlayView.isPresented = false
    }

    func attach(scrollView: NSScrollView?) {
        guard self.scrollView !== scrollView else { return }
        self.scrollView = scrollView
        layoutSnapshot.setScrollState(
            hasScrollView: scrollView != nil,
            offset: currentScrollOffset
        )
        applyBinding()
    }

    func detach(scrollView: NSScrollView) {
        guard self.scrollView === scrollView else { return }
        self.scrollView = nil
        layoutSnapshot.setScrollState(hasScrollView: false, offset: 0)
        applyBinding()
    }

    func metricsDidChange() {
        refreshCrossAxisReserves()
        verticalOverlay?.scrollMetricsDidChange()
        horizontalOverlay?.scrollMetricsDidChange()
    }

    /// Each axis keeps the crossing Scrollbar's slot free, the way a single
    /// two-axis Overlay used to.
    private func refreshCrossAxisReserves() {
        let presentation = verticalOverlay?.presentationProvider()
            ?? horizontalOverlay?.presentationProvider()
        let slot = TableScrollbarPrimitiveMetrics.size
            + TableScrollbarPrimitiveMetrics.inset
        verticalOverlay?.bottomReserve = presentation?.horizontal == nil
            ? 0
            : slot
        horizontalOverlay?.trailingReserve = presentation?.vertical == nil
            ? 0
            : slot
    }

    func setNeedsDisplay() {
        verticalOverlay?.needsDisplay = true
        horizontalOverlay?.needsDisplay = true
    }

    var drawsOverlayScrollbars: Bool {
        verticalOverlay?.isPresented == true
            && verticalOverlay?.scrollView === scrollView
    }

    private func applyBinding() {
        for overlayView in [verticalOverlay, horizontalOverlay].compactMap({ $0 }) {
            overlayView.scrollView = scrollView
            overlayView.isPresented = scrollView != nil
            overlayView.needsDisplay = true
        }
        refreshCrossAxisReserves()
    }
}

/// Renders one axis of the page-owned Scrollbars.
struct WorkbenchPageScrollbarOverlay: View {
    let scrollbar: WorkbenchPageScrollbar
    let axis: TableScrollbarAxis

    var body: some View {
        WorkbenchPageScrollbarRepresentable(scrollbar: scrollbar, axis: axis)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct WorkbenchPageScrollbarRepresentable: NSViewRepresentable {
    let scrollbar: WorkbenchPageScrollbar
    let axis: TableScrollbarAxis
    /// A menu open over this layer, or a higher layer covering it, freezes the
    /// Scrollbar the same way it freezes the page beneath it.
    @Environment(\.interfaceLayerContext) private var layerContext

    func makeNSView(context: Context) -> SubtitleTableScrollbarOverlayView {
        let view = SubtitleTableScrollbarOverlayView()
        view.isInteractionFrozen = layerContext.isFrozen
        scrollbar.attach(overlayView: view, axis: axis)
        return view
    }

    func updateNSView(
        _ nsView: SubtitleTableScrollbarOverlayView,
        context: Context
    ) {
        nsView.isInteractionFrozen = layerContext.isFrozen
        scrollbar.attach(overlayView: nsView, axis: axis)
        nsView.scrollMetricsDidChange()
    }

    static func dismantleNSView(
        _ nsView: SubtitleTableScrollbarOverlayView,
        coordinator: Void
    ) {
        nsView.onDragStateChanged = nil
        nsView.scrollView = nil
        nsView.isPresented = false
    }
}

private struct WorkbenchPageScrollbarKey: EnvironmentKey {
    static let defaultValue: WorkbenchPageScrollbar? = nil
}

private struct WorkbenchPageChromeRoleKey: EnvironmentKey {
    static let defaultValue: WorkbenchPageChromeRole? = nil
}

extension EnvironmentValues {
    var workbenchPageScrollbar: WorkbenchPageScrollbar? {
        get { self[WorkbenchPageScrollbarKey.self] }
        set { self[WorkbenchPageScrollbarKey.self] = newValue }
    }

    var workbenchPageChromeRole: WorkbenchPageChromeRole? {
        get { self[WorkbenchPageChromeRoleKey.self] }
        set { self[WorkbenchPageChromeRoleKey.self] = newValue }
    }
}
