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
    @Published fileprivate(set) var isSummaryScrolledOff = false
}

/// Lightweight native clipping container for one detail-page chrome slot
/// (`Cover Summary` or pinned `Toolbar`). Scroll updates move the child
/// `NSHostingController.view` via real `frame.origin.y` coordinates rather
/// than `CALayer.transform`, keeping `convert(..., to: nil)` exact for
/// text selection, hover hit-testing, menu anchors, and drag regions.
@MainActor
final class DetailChromeSlotHostView: NSView {
    private let hostingController: NSHostingController<AnyView>
    var hostingView: NSView { hostingController.view }
    var allowsSlotHitTesting = true
    private(set) var currentOriginY: CGFloat = 0
    private(set) var currentSlotHeight: CGFloat = 0

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    init(rootView: AnyView) {
        let controller = NSHostingController(rootView: rootView)
        controller.sizingOptions = []
        controller.view.translatesAutoresizingMaskIntoConstraints = true
        self.hostingController = controller
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        addSubview(controller.view)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard allowsSlotHitTesting else {
            return nil
        }
        let localPoint = convert(point, from: superview)
        guard bounds.contains(localPoint), hostingView.frame.contains(localPoint) else {
            return nil
        }
        return hostingView.hitTest(localPoint)
    }

    override func layout() {
        super.layout()
        applyHostingFrame()
    }

    func updateRootView(_ rootView: AnyView) {
        hostingController.rootView = rootView
    }

    func measuredHeight(forWidth width: CGFloat) -> CGFloat {
        let resolvedWidth = max(1, width)
        let size = hostingController.sizeThatFits(
            in: CGSize(width: resolvedWidth, height: .greatestFiniteMagnitude)
        )
        return max(0, ceil(size.height))
    }

    func applyPosition(originY: CGFloat, height: CGFloat) {
        currentOriginY = originY
        currentSlotHeight = max(0, height)
        applyHostingFrame()
    }

    private func applyHostingFrame() {
        let nextFrame = CGRect(
            x: 0,
            y: currentOriginY,
            width: bounds.width,
            height: currentSlotHeight
        )
        guard hostingView.frame != nextFrame else { return }
        let sizeChanged = hostingView.frame.size != nextFrame.size
        hostingView.frame = nextFrame
        if sizeChanged {
            hostingView.layoutSubtreeIfNeeded()
        }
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
    private weak var summaryChromeHost: DetailChromeSlotHostView?
    private weak var toolbarChromeHost: DetailChromeSlotHostView?
    weak var tableCoordinator: SubtitleTableView.Coordinator?

    let detailChromeScrollState = DetailChromeScrollState()
    let summaryFlowContainerToken = NSObject()
    let toolbarFlowContainerToken = NSObject()
    private(set) var externalChromeMetrics: SubtitleTableExternalChromeMetrics?
    private var isApplyingSwiftUILayoutPass = false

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

    func attachDetailChromeHost(_ host: DetailChromeSlotHostView, role: WorkbenchPageChromeRole) {
        switch role {
        case .scrollableSummary:
            summaryChromeHost = host
        case .pinnedToolbar:
            toolbarChromeHost = host
        }
        applyDetailChromePositions(for: currentScrollOffset, deferBoundaryPublish: true)
    }

    func detachDetailChromeHost(_ host: DetailChromeSlotHostView, role: WorkbenchPageChromeRole) {
        switch role {
        case .scrollableSummary:
            if summaryChromeHost === host {
                summaryChromeHost = nil
            }
        case .pinnedToolbar:
            if toolbarChromeHost === host {
                toolbarChromeHost = nil
            }
        }
    }

    nonisolated func applyMeasuredExternalChromeMetrics(
        _ next: SubtitleTableExternalChromeMetrics
    ) {
        guard Thread.isMainThread else { return }
        MainActor.assumeIsolated {
            applyMeasuredExternalChromeMetricsOnMain(next)
        }
    }

    private func applyMeasuredExternalChromeMetricsOnMain(
        _ next: SubtitleTableExternalChromeMetrics
    ) {
        isApplyingSwiftUILayoutPass = true
        defer { isApplyingSwiftUILayoutPass = false }
        guard externalChromeMetrics != next else {
            applyDetailChromePositions(for: currentScrollOffset, deferBoundaryPublish: true)
            return
        }
        applyExternalChromeMetricsChange(next, deferBoundaryPublish: true)
    }

    func updateExternalChromeMetrics(_ next: SubtitleTableExternalChromeMetrics?) {
        guard externalChromeMetrics != next else {
            applyDetailChromePositions(for: currentScrollOffset, deferBoundaryPublish: false)
            return
        }
        applyExternalChromeMetricsChange(next, deferBoundaryPublish: false)
    }

    private func applyExternalChromeMetricsChange(
        _ next: SubtitleTableExternalChromeMetrics?,
        deferBoundaryPublish: Bool
    ) {
        let previous = externalChromeMetrics
        let scrollableHeightChanged = previous != nil
            && next != nil
            && abs((previous?.scrollableHeaderHeight ?? 0) - (next?.scrollableHeaderHeight ?? 0)) > 0.01
        let preservedAnchor = scrollableHeightChanged
            ? tableCoordinator?.captureDynamicScrollAnchorForChromeChange()
            : nil
        externalChromeMetrics = next
        applyDetailChromePositions(
            for: currentScrollOffset,
            deferBoundaryPublish: deferBoundaryPublish
        )
        tableCoordinator?.handleExternalChromeMetricsChanged(preserving: preservedAnchor)
    }

    func syncDetailChromeScrollOffset(_ rawOffset: CGFloat) {
        applyDetailChromePositions(
            for: rawOffset,
            deferBoundaryPublish: isApplyingSwiftUILayoutPass
        )
    }

    private func applyDetailChromePositions(
        for rawOffset: CGFloat,
        deferBoundaryPublish: Bool
    ) {
        let clampedOffset = max(0, rawOffset)
        let summaryHeight = externalChromeMetrics?.scrollableHeaderHeight ?? 0
        let toolbarHeight = externalChromeMetrics?.pinnedHeaderHeight ?? 0
        let summaryShiftY = min(clampedOffset, summaryHeight)
        let toolbarOriginY = max(0, summaryHeight - clampedOffset)
        let isScrolledOff = summaryHeight > 0 && summaryShiftY >= summaryHeight - 0.5

        summaryChromeHost?.allowsSlotHitTesting = !isScrolledOff
        summaryChromeHost?.applyPosition(originY: -summaryShiftY, height: summaryHeight)
        toolbarChromeHost?.applyPosition(originY: toolbarOriginY, height: toolbarHeight)

        if detailChromeScrollState.isSummaryScrolledOff != isScrolledOff {
            if deferBoundaryPublish {
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    let currentSummaryHeight = self.externalChromeMetrics?.scrollableHeaderHeight ?? 0
                    let currentShiftY = min(self.currentScrollOffset, currentSummaryHeight)
                    let currentScrolledOff = currentSummaryHeight > 0 && currentShiftY >= currentSummaryHeight - 0.5
                    if self.detailChromeScrollState.isSummaryScrolledOff != currentScrolledOff {
                        self.detailChromeScrollState.isSummaryScrolledOff = currentScrolledOff
                    }
                }
            } else {
                detailChromeScrollState.isSummaryScrolledOff = isScrolledOff
            }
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
        applyDetailChromePositions(for: currentScrollOffset, deferBoundaryPublish: false)
        applyBinding()
    }

    func detach(scrollView: NSScrollView) {
        guard self.scrollView === scrollView else { return }
        self.scrollView = nil
        applyDetailChromePositions(for: 0, deferBoundaryPublish: false)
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
