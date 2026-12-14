import AppKit
import SwiftUI

@MainActor
final class WorkbenchScrollViewController {
    enum ScrollTarget {
        case range(minY: CGFloat, maxY: CGFloat)
        case row(Int)
    }

    enum ScrollAlignment {
        case centered
        case topAligned(topPadding: CGFloat = 0)
        case minimal(topPadding: CGFloat = 0, bottomPadding: CGFloat = 0)

        static func minimal(edgePadding: CGFloat) -> ScrollAlignment {
            .minimal(topPadding: edgePadding, bottomPadding: edgePadding)
        }
    }

    struct PendingScroll {
        let target: ScrollTarget
        let alignment: ScrollAlignment
        let expectedMinContentHeight: CGFloat
        let onApplied: (() -> Void)?
    }

    var onVerticalScrollChange: ((_ offsetY: CGFloat, _ viewportHeight: CGFloat) -> Void)?
    fileprivate weak var bridge: WorkbenchScrollViewBridge?
    fileprivate var pendingScroll: PendingScroll?

    static func verticalOffset(
        rowMinY: CGFloat,
        rowMaxY: CGFloat,
        alignment: ScrollAlignment,
        currentOffset: CGFloat = 0,
        contentHeight: CGFloat,
        viewportHeight: CGFloat
    ) -> CGFloat? {
        guard contentHeight - viewportHeight > 0.5, viewportHeight > 0 else {
            return nil
        }
        let targetOffset: CGFloat
        switch alignment {
        case .centered:
            targetOffset = (rowMinY + rowMaxY) * 0.5 - viewportHeight * 0.5
        case .topAligned(let topPadding):
            targetOffset = max(0, rowMinY - max(0, topPadding))
        case .minimal(let topPadding, let bottomPadding):
            let slack = max(0, viewportHeight - max(0, rowMaxY - rowMinY))
            let rawTop = max(0, topPadding), rawBottom = max(0, bottomPadding)
            let totalPadding = rawTop + rawBottom
            let scale = totalPadding > slack && totalPadding > 0 ? slack / totalPadding : 1
            let effectiveTop = rawTop * scale, effectiveBottom = rawBottom * scale
            var paddedMinY = min(max(0, rowMinY - effectiveTop), contentHeight)
            var paddedMaxY = min(max(0, rowMaxY + effectiveBottom), contentHeight)
            if effectiveTop > 0, paddedMinY <= 0.5, paddedMaxY <= viewportHeight { paddedMinY = 0 }
            if effectiveBottom > 0, contentHeight - paddedMaxY <= 0.5, contentHeight - paddedMinY <= viewportHeight { paddedMaxY = contentHeight }
            if paddedMinY < currentOffset { targetOffset = paddedMinY }
            else if paddedMaxY > currentOffset + viewportHeight { targetOffset = paddedMaxY - viewportHeight }
            else { return nil }
        }
        return min(max(0, targetOffset), max(0, contentHeight - viewportHeight))
    }

    static func centeredVerticalOffset(
        rowMinY: CGFloat,
        rowMaxY: CGFloat,
        contentHeight: CGFloat,
        viewportHeight: CGFloat
    ) -> CGFloat? {
        verticalOffset(
            rowMinY: rowMinY,
            rowMaxY: rowMaxY,
            alignment: .centered,
            contentHeight: contentHeight,
            viewportHeight: viewportHeight
        )
    }

    static func topDownVerticalRange(
        rectInDocument: CGRect,
        documentBounds: CGRect,
        isDocumentFlipped: Bool
    ) -> (minY: CGFloat, maxY: CGFloat)? {
        let height = rectInDocument.height
        let contentHeight = documentBounds.height
        guard height > 0, contentHeight > 0 else {
            return nil
        }
        let rawMinY = isDocumentFlipped
            ? rectInDocument.minY - documentBounds.minY
            : documentBounds.maxY - rectInDocument.maxY
        let minY = min(max(0, rawMinY), contentHeight)
        let maxY = min(max(0, rawMinY + height), contentHeight)
        return maxY > minY ? (minY: minY, maxY: maxY) : nil
    }

    var currentOffsetY: CGFloat {
        bridge?.currentVerticalOffset ?? 0
    }

    var currentViewportHeight: CGFloat {
        bridge?.currentViewportHeight ?? 0
    }

    func scroll(
        to target: ScrollTarget,
        alignment: ScrollAlignment,
        expectedMinContentHeight: CGFloat = 0,
        fromSwiftUIUpdate: Bool = false,
        onApplied: (() -> Void)? = nil
    ) {
        pendingScroll = PendingScroll(
            target: target,
            alignment: alignment,
            expectedMinContentHeight: expectedMinContentHeight,
            onApplied: onApplied
        )
        bridge?.updatePresentation(fromSwiftUIUpdate: fromSwiftUIUpdate)
    }

    func scrollToTop() {
        pendingScroll = nil
        bridge?.scrollToTop()
    }
}

struct WorkbenchVerticalListSlot: Equatable {
    let index: Int
    let minY: CGFloat
    let height: CGFloat
    var maxY: CGFloat { minY + height }
}

struct WorkbenchVerticalListPlan: Equatable {
    let slots: [WorkbenchVerticalListSlot]
    let totalHeight: CGFloat

    static func make(
        itemHeights: [CGFloat],
        spacing: CGFloat,
        sectionBreakBeforeIndex: Int? = nil,
        sectionBreakSpacing: CGFloat = 0
    ) -> WorkbenchVerticalListPlan {
        var slots: [WorkbenchVerticalListSlot] = []
        slots.reserveCapacity(itemHeights.count)
        var cursorY: CGFloat = 0
        for (index, rawHeight) in itemHeights.enumerated() {
            if index > 0 { cursorY += (sectionBreakBeforeIndex == index) ? sectionBreakSpacing : spacing }
            let height = max(0, rawHeight)
            slots.append(WorkbenchVerticalListSlot(index: index, minY: cursorY, height: height))
            cursorY += height
        }
        return WorkbenchVerticalListPlan(slots: slots, totalHeight: cursorY)
    }

    func visibleIndices(in visibleRange: ClosedRange<CGFloat>, overscan: CGFloat, pinnedIndices: Set<Int> = []) -> [Int] {
        guard !slots.isEmpty else { return [] }
        let minY = visibleRange.lowerBound - max(0, overscan), maxY = visibleRange.upperBound + max(0, overscan)
        var lo = 0, hi = slots.count
        while lo < hi { let mid = (lo + hi) >> 1; if slots[mid].maxY < minY { lo = mid + 1 } else { hi = mid } }
        let first = lo
        hi = slots.count
        while lo < hi { let mid = (lo + hi) >> 1; if slots[mid].minY <= maxY { lo = mid + 1 } else { hi = mid } }
        var result = first < lo ? Array(first ..< lo) : []
        let extra = pinnedIndices.filter { slots.indices.contains($0) && !($0 >= first && $0 < lo) }
        if !extra.isEmpty { result.append(contentsOf: extra); result.sort() }
        return result.isEmpty ? [0] : result
    }
}

struct WorkbenchVerticalListSlotKey: LayoutValueKey {
    static let defaultValue: WorkbenchVerticalListSlot? = nil
}

struct WorkbenchVerticalListLayout: Layout {
    let totalHeight: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 0, height: totalHeight)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            guard let slot = subview[WorkbenchVerticalListSlotKey.self] else { continue }
            subview.place(at: CGPoint(x: bounds.minX, y: bounds.minY + slot.minY), anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: slot.height))
        }
    }
}

struct WorkbenchWindowedVerticalListModel<Payload> {
    let plan: WorkbenchVerticalListPlan
    let slots: [String]
    let revealTarget: (_ nodeID: String) -> (itemIndex: Int, minY: CGFloat, maxY: CGFloat)?
    let pinnedIndices: Set<Int>
    var pendingScroll: (requestID: UUID, itemIndex: Int?, onConsume: () -> Void)? = nil
    let payload: Payload
}

struct WorkbenchWindowedVerticalListView<Payload, RowContent: View>: View {
    private final class ScrollStageBox {
        var lastStagedRequestID: UUID?, pendingInitialOffset: CGFloat?
        var liveOffsetY: CGFloat = 0, liveViewportHeight: CGFloat = 0, overscan: CGFloat = 0, fallbackViewportHeight: CGFloat = 1
        var latestPlan: WorkbenchVerticalListPlan?, latestPinned: Set<Int> = [], latestMountedIndices: [Int] = []
    }

    let listID: AnyHashable, rangeID: String, overscan: CGFloat, defaultViewportHeight: CGFloat, bottomPadding: CGFloat
    let leadingPadding: CGFloat, trailingPadding: CGFloat
    let lazyTextItems: [WorkbenchLazyTextItem]?
    var bridge: WorkbenchScrollViewBridge? = nil
    let resolve: (_ containerSize: CGSize) -> WorkbenchWindowedVerticalListModel<Payload>
    @ViewBuilder let rowContent: (_ index: Int, _ payload: Payload, _ focusedNodeID: String?) -> RowContent

    @State private var scrollController = WorkbenchScrollViewController()
    @State private var stageBox = ScrollStageBox()
    @State private var mountRevision: UInt64 = 0
    @State private var focusedNodeID: String?

    var body: some View {
        let _ = mountRevision
        GeometryReader { geo in
            let viewportHeight = max(1, geo.size.height > 0 ? geo.size.height : (stageBox.liveViewportHeight > 0 ? stageBox.liveViewportHeight : defaultViewportHeight))
            let resolved = resolve(geo.size)
            let expectedContentHeight = resolved.plan.totalHeight + bottomPadding
            let _ = {
                scrollController.onVerticalScrollChange = { offset, height in
                    stageBox.pendingInitialOffset = nil
                    stageBox.liveOffsetY = max(0, offset)
                    if height > 0 { stageBox.liveViewportHeight = height }
                    guard let plan = stageBox.latestPlan else { return }
                    let vpH = max(1, height > 0 ? height : (stageBox.liveViewportHeight > 0 ? stageBox.liveViewportHeight : stageBox.fallbackViewportHeight))
                    let nextMounted = plan.visibleIndices(in: stageBox.liveOffsetY ... (stageBox.liveOffsetY + vpH), overscan: stageBox.overscan, pinnedIndices: stageBox.latestPinned)
                    if nextMounted != stageBox.latestMountedIndices { stageBox.latestMountedIndices = nextMounted; mountRevision &+= 1 }
                }
                guard geo.size.width > 0, geo.size.height > 0,
                      let pending = resolved.pendingScroll, stageBox.lastStagedRequestID != pending.requestID
                else { return }
                stageBox.lastStagedRequestID = pending.requestID
                guard let idx = pending.itemIndex, resolved.plan.slots.indices.contains(idx) else {
                    DispatchQueue.main.async(execute: pending.onConsume)
                    return
                }
                let slot = resolved.plan.slots[idx]
                stageBox.pendingInitialOffset = min(max(0, slot.minY), max(0, expectedContentHeight - viewportHeight))
                scrollController.scroll(
                    to: .range(minY: slot.minY, maxY: slot.maxY), alignment: .topAligned(topPadding: 0),
                    expectedMinContentHeight: expectedContentHeight, fromSwiftUIUpdate: true,
                    onApplied: { DispatchQueue.main.async(execute: pending.onConsume) }
                )
            }()
            let offsetY = max(0, stageBox.pendingInitialOffset ?? stageBox.liveOffsetY)
            var pinned = resolved.pinnedIndices
            let _ = {
                if let focusedNodeID, let t = resolved.revealTarget(focusedNodeID) { pinned.insert(t.itemIndex) }
                if let idx = resolved.pendingScroll?.itemIndex { pinned.insert(idx) }
            }()
            let mountedIndices = resolved.plan.visibleIndices(in: offsetY ... (offsetY + viewportHeight), overscan: overscan, pinnedIndices: pinned)
            let _ = { stageBox.latestPlan = resolved.plan; stageBox.latestPinned = pinned; stageBox.latestMountedIndices = mountedIndices; stageBox.overscan = overscan; stageBox.fallbackViewportHeight = viewportHeight }()
            WorkbenchScrollView([.vertical], accessibilityRevealTopInset: 0, accessibilityRevealBottomInset: bottomPadding, controller: scrollController, lazyTextItems: lazyTextItems, bridge: bridge) {
                WorkbenchVerticalListLayout(totalHeight: resolved.plan.totalHeight) {
                    ForEach(mountedIndices, id: \.self) { index in
                        rowContent(index, resolved.payload, focusedNodeID)
                            .layoutValue(key: WorkbenchVerticalListSlotKey.self, value: resolved.plan.slots[index])
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .workbenchAccessibilityFocusRange(id: rangeID, source: .slots(resolved.slots), ownsReveal: true, onFocusChange: { focusedNodeID = $0 }) { nodeID, _ in
                    focusedNodeID = nodeID
                    guard let t = resolved.revealTarget(nodeID) else { return }
                    scrollController.scroll(to: .range(minY: t.minY, maxY: t.maxY), alignment: .minimal(topPadding: 0, bottomPadding: bottomPadding), expectedMinContentHeight: expectedContentHeight)
                }
                .padding(.leading, leadingPadding).padding(.trailing, trailingPadding).padding(.bottom, bottomPadding)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .id(listID)
        .onDisappear { focusedNodeID = nil }
    }
}

extension View {
    /// Marks a menu row with an invisible non-hit-testing anchor inside its
    /// owning `WorkbenchScrollView` so initial centering and arrow-key reveals
    /// scroll only that menu's `NSScrollView` without bubbling to ancestors.
    func workbenchMenuRow(_ position: Int) -> some View {
        background(WorkbenchMenuRowAnchor(position: position))
    }
}

struct WorkbenchLazyTextItem: Equatable {
    let id: AnyHashable
    let lines: [String]
    var joinsLinesWithTab: Bool = false
}

@MainActor
private struct WorkbenchScrollProxyEnvironmentKey: @preconcurrency EnvironmentKey {
    static let defaultValue: ScrollViewProxy? = nil
}

extension EnvironmentValues {
    var workbenchScrollProxy: ScrollViewProxy? {
        get { self[WorkbenchScrollProxyEnvironmentKey.self] }
        set { self[WorkbenchScrollProxyEnvironmentKey.self] = newValue }
    }
}

struct WorkbenchScrollView<Content: View>: View {
    private let axes: Axis.Set
    private let scrollbarInset: CGFloat
    private let scrollbarAppearanceMode: TableScrollbarAppearanceMode
    private let ignoresLayerFreeze: Bool
    private let accessibilityRevealTopInset: CGFloat
    private let accessibilityRevealBottomInset: CGFloat
    private let controller: WorkbenchScrollViewController?
    private let lazyTextItems: [WorkbenchLazyTextItem]?
    private let externalBridge: WorkbenchScrollViewBridge?
    private let content: Content
    @Environment(\.interfaceLayerContext) private var layerContext
    @Environment(\.workbenchDialogID) private var dialogID
    @StateObject private var ownedBridge: WorkbenchScrollViewBridge

    private var activeBridge: WorkbenchScrollViewBridge {
        externalBridge ?? ownedBridge
    }

    private var isFrozen: Bool {
        ignoresLayerFreeze ? layerContext.isCovered : layerContext.isFrozen
    }

    init(
        _ axes: Axis.Set = .vertical,
        scrollbarInset: CGFloat = TableScrollbarPrimitiveMetrics.inset,
        scrollbarAppearanceMode: TableScrollbarAppearanceMode = .inherited,
        ignoresLayerFreeze: Bool = false,
        accessibilityRevealTopInset: CGFloat = WorkbenchControlMetrics.redesignSpacing1,
        accessibilityRevealBottomInset: CGFloat = WorkbenchControlMetrics.redesignSpacing1,
        controller: WorkbenchScrollViewController? = nil,
        lazyTextItems: [WorkbenchLazyTextItem]? = nil,
        bridge: WorkbenchScrollViewBridge? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.axes = axes
        self.scrollbarInset = scrollbarInset
        self.scrollbarAppearanceMode = scrollbarAppearanceMode
        self.ignoresLayerFreeze = ignoresLayerFreeze
        self.accessibilityRevealTopInset = accessibilityRevealTopInset
        self.accessibilityRevealBottomInset = accessibilityRevealBottomInset
        self.controller = controller
        self.lazyTextItems = lazyTextItems
        self.externalBridge = bridge
        self.content = content()
        _ownedBridge = StateObject(wrappedValue: WorkbenchScrollViewBridge())
    }

    var body: some View {
        ScrollViewReader { scrollProxy in
            ScrollView(axes, showsIndicators: false) {
                content
                    .environment(\.workbenchScrollProxy, scrollProxy)
                    .background(alignment: .topLeading) {
                        WorkbenchScrollViewBindingRepresentable(
                            axes: axes, bridge: activeBridge,
                            accessibilityRevealTopInset: accessibilityRevealTopInset,
                            accessibilityRevealBottomInset: accessibilityRevealBottomInset,
                            controller: controller, lazyTextItems: lazyTextItems,
                            layerContext: layerContext, dialogID: dialogID
                        )
                        .frame(width: 0, height: 0)
                    }
            }
        }
        .scrollDisabled(isFrozen)
        .overlay {
            if externalBridge == nil {
                WorkbenchScrollViewOverlayRepresentable(
                    axes: axes,
                    bridge: ownedBridge,
                    scrollbarInset: scrollbarInset,
                    scrollbarAppearanceMode: scrollbarAppearanceMode,
                    ignoresLayerFreeze: ignoresLayerFreeze
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

extension View {
    func workbenchScrollbarOverlay(_ bridge: WorkbenchScrollViewBridge) -> some View {
        overlay {
            WorkbenchScrollViewOverlayRepresentable(
                axes: .vertical,
                bridge: bridge,
                scrollbarInset: TableScrollbarPrimitiveMetrics.inset,
                scrollbarAppearanceMode: .inherited,
                ignoresLayerFreeze: false
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

@MainActor
private struct WorkbenchScrollViewBindingRepresentable: NSViewRepresentable {
    let axes: Axis.Set
    let bridge: WorkbenchScrollViewBridge
    let accessibilityRevealTopInset: CGFloat
    let accessibilityRevealBottomInset: CGFloat
    let controller: WorkbenchScrollViewController?
    let lazyTextItems: [WorkbenchLazyTextItem]?
    let layerContext: InterfaceLayerContext
    let dialogID: WorkbenchDialogAccessibilityID?

    func makeNSView(context: Context) -> WorkbenchScrollViewBindingView {
        let view = WorkbenchScrollViewBindingView()
        view.registrationGeneration = bridge.claimBindingGeneration()
        bridge.register(bindingView: view, from: self)
        return view
    }

    func updateNSView(_ nsView: WorkbenchScrollViewBindingView, context: Context) {
        if nsView.bridge !== bridge {
            nsView.bridge?.remove(bindingView: nsView)
            nsView.registrationGeneration = bridge.claimBindingGeneration()
        }
        bridge.register(bindingView: nsView, from: self)
    }

    static func dismantleNSView(
        _ nsView: WorkbenchScrollViewBindingView,
        coordinator: Void
    ) {
        nsView.bridge?.remove(bindingView: nsView)
        nsView.bridge = nil
    }
}

@MainActor
private struct WorkbenchScrollViewOverlayRepresentable: NSViewRepresentable {
    final class Coordinator {
        var generation: UInt64 = 0
        weak var bridge: WorkbenchScrollViewBridge?
    }

    let axes: Axis.Set
    let bridge: WorkbenchScrollViewBridge
    let scrollbarInset: CGFloat
    let scrollbarAppearanceMode: TableScrollbarAppearanceMode
    let ignoresLayerFreeze: Bool
    /// A menu open over this layer, or a higher layer covering it, freezes the
    /// Scrollbar the same way it freezes the cards beside it.
    @Environment(\.interfaceLayerContext) private var layerContext

    private var isFrozen: Bool {
        ignoresLayerFreeze ? layerContext.isCovered : layerContext.isFrozen
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> TableScrollbarOverlayView {
        let view = TableScrollbarOverlayView()
        context.coordinator.bridge = bridge
        context.coordinator.generation = bridge.claimOverlayGeneration()
        view.isInteractionFrozen = isFrozen
        view.edgeInset = scrollbarInset
        view.appearanceMode = scrollbarAppearanceMode
        bridge.register(overlayView: view, generation: context.coordinator.generation, axes: axes)
        return view
    }

    func updateNSView(
        _ nsView: TableScrollbarOverlayView,
        context: Context
    ) {
        if context.coordinator.bridge !== bridge {
            context.coordinator.bridge?.remove(overlayView: nsView)
            context.coordinator.bridge = bridge
            context.coordinator.generation = bridge.claimOverlayGeneration()
        }
        guard bridge.isCurrentOverlayGeneration(context.coordinator.generation) else {
            return
        }
        nsView.isInteractionFrozen = isFrozen
        nsView.edgeInset = scrollbarInset
        nsView.appearanceMode = scrollbarAppearanceMode
        bridge.register(overlayView: nsView, generation: context.coordinator.generation, axes: axes)
    }

    static func dismantleNSView(
        _ nsView: TableScrollbarOverlayView,
        coordinator: Coordinator
    ) {
        coordinator.bridge?.remove(overlayView: nsView)
        coordinator.bridge = nil
        nsView.presentationProvider = { nil }
        nsView.onDrag = { _ in }
        nsView.onScrollWheel = nil
        nsView.isPresented = false
    }
}

@MainActor
private final class WorkbenchScrollViewBindingView: NSView {
    weak var bridge: WorkbenchScrollViewBridge?
    var registrationGeneration: UInt64 = 0

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        bridge?.resolveScrollView(for: self)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        bridge?.resolveScrollView(for: self)
    }

    override func layout() {
        super.layout()
        bridge?.resolveScrollView(for: self)
    }
}

@MainActor
private struct WorkbenchMenuRowAnchor: NSViewRepresentable {
    let position: Int

    func makeNSView(context _: Context) -> WorkbenchMenuRowAnchorView {
        let view = WorkbenchMenuRowAnchorView()
        view.position = position
        return view
    }

    func updateNSView(_ nsView: WorkbenchMenuRowAnchorView, context _: Context) {
        let didChangePosition = nsView.position != position
        nsView.position = position
        if didChangePosition {
            nsView.notifyBridgeIfReady()
        }
    }
}

@MainActor
private final class WorkbenchMenuRowAnchorView: NSView {
    var position: Int = 0

    override var isFlipped: Bool {
        true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func layout() {
        super.layout()
        notifyBridgeIfReady()
    }

    func notifyBridgeIfReady() {
        guard window != nil,
              bounds.height > 0,
              let scrollView = enclosingScrollView,
              let bridge = WorkbenchScrollViewBridge.bridge(for: scrollView),
              bridge.hasPendingScroll
        else {
            return
        }
        bridge.updatePresentation()
    }
}

@MainActor
final class WorkbenchScrollViewBridge: NSObject, ObservableObject {
    private static let activeBridges = NSHashTable<WorkbenchScrollViewBridge>.weakObjects()
    private static let bridgesByScrollView =
        NSMapTable<NSScrollView, WorkbenchScrollViewBridge>.weakToWeakObjects()

    private weak var bindingView: WorkbenchScrollViewBindingView?
    private weak var scrollView: NSScrollView?
    private weak var overlayView: TableScrollbarOverlayView?
    private weak var observedDocumentView: NSView?
    private weak var controller: WorkbenchScrollViewController?
    private var axes: Axis.Set = .vertical
    private var isObserving = false
    private var lastReportedOffset: CGFloat = -1
    private var lastReportedViewportHeight: CGFloat = -1
    private(set) var accessibilityRevealTopInset: CGFloat = WorkbenchControlMetrics.redesignSpacing1
    private(set) var accessibilityRevealBottomInset: CGFloat = WorkbenchControlMetrics.redesignSpacing1
    private(set) var lazyTextItems: [WorkbenchLazyTextItem]?
    private var lazyItemIndexByID: [AnyHashable: Int] = [:]
    private(set) var layerContext = InterfaceLayerContext()
    private(set) var dialogID: WorkbenchDialogAccessibilityID?
    private var currentBindingGeneration: UInt64 = 0
    private var currentOverlayGeneration: UInt64 = 0

    fileprivate func claimBindingGeneration() -> UInt64 {
        currentBindingGeneration &+= 1
        return currentBindingGeneration
    }

    fileprivate func claimOverlayGeneration() -> UInt64 {
        currentOverlayGeneration &+= 1
        return currentOverlayGeneration
    }

    fileprivate func isCurrentOverlayGeneration(_ generation: UInt64) -> Bool {
        generation >= currentOverlayGeneration
    }

    override init() {
        super.init()
        Self.activeBridges.add(self)
    }

    static func bridge(for scrollView: NSScrollView) -> WorkbenchScrollViewBridge? {
        bridgesByScrollView.object(forKey: scrollView)
    }

    static func activeScrollView(
        in window: CueSeekerWindow,
        at windowPoint: CGPoint,
        activeLayer: InterfaceLayer
    ) -> NSScrollView? {
        for bridge in activeBridges.allObjects {
            guard bridge.layerContext.layer == activeLayer,
                  let scrollView = bridge.scrollView,
                  scrollView.window === window,
                  !scrollView.isHiddenOrHasHiddenAncestor,
                  let overlay = bridge.overlayView,
                  overlay.window === window,
                  !(overlay.superview?.isHiddenOrHasHiddenAncestor ?? true),
                  overlay.bounds.width > 0,
                  overlay.bounds.height > 0
            else {
                continue
            }
            let regionRect = overlay.convert(overlay.bounds, to: nil).standardized
            if regionRect.contains(windowPoint) {
                return scrollView
            }
        }
        return nil
    }

    func lazyItemIndex(for id: AnyHashable) -> Int? { lazyItemIndexByID[id] }

    func flowScope(in window: NSWindow) -> StaticTextFlowScope {
        let wn = window.windowNumber
        return layerContext.layer.isDialog
            ? .dialog(windowNumber: wn, layer: layerContext.layer, dialogID: dialogID)
            : .surface(windowNumber: wn, layer: layerContext.layer)
    }

    var hasPendingScroll: Bool {
        controller?.pendingScroll != nil
    }

    var currentVerticalOffset: CGFloat {
        scrollView?.scrollbarVerticalOffset() ?? 0
    }

    private var scrollbarAxes: Set<TableScrollbarAxis> {
        var result: Set<TableScrollbarAxis> = []
        if axes.contains(.vertical) {
            result.insert(.vertical)
        }
        if axes.contains(.horizontal) {
            result.insert(.horizontal)
        }
        return result
    }

    var currentViewportHeight: CGFloat {
        scrollView?.documentVisibleRect.height ?? 0
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    fileprivate func register(
        bindingView: WorkbenchScrollViewBindingView,
        from config: WorkbenchScrollViewBindingRepresentable
    ) {
        guard bindingView.registrationGeneration >= currentBindingGeneration else {
            return
        }
        if self.bindingView !== bindingView {
            detachScrollView()
        }
        self.axes = config.axes
        self.bindingView = bindingView
        self.accessibilityRevealTopInset = max(0, config.accessibilityRevealTopInset)
        self.accessibilityRevealBottomInset = max(0, config.accessibilityRevealBottomInset)
        if self.controller !== config.controller {
            lastReportedOffset = -1
            lastReportedViewportHeight = -1
        }
        self.controller = config.controller
        self.layerContext = config.layerContext
        self.dialogID = config.dialogID
        if self.lazyTextItems != config.lazyTextItems {
            let oldItems = self.lazyTextItems
            self.lazyTextItems = config.lazyTextItems
            lazyItemIndexByID = config.lazyTextItems.map { items in
                Dictionary(items.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first })
            } ?? [:]
            scrollView.map { WorkbenchStaticTextSelectionCoordinator.shared.handleLazyItemsChanged(in: $0, oldItems: oldItems, newItems: config.lazyTextItems) }
        }
        config.controller?.bridge = self
        bindingView.bridge = self
        resolveScrollView(for: bindingView, fromSwiftUIUpdate: true)
    }

    fileprivate func register(
        overlayView: TableScrollbarOverlayView,
        generation: UInt64,
        axes: Axis.Set
    ) {
        guard generation >= currentOverlayGeneration else {
            return
        }
        self.axes = axes
        self.overlayView = overlayView
        overlayView.bindScrollView(
            { [weak self] in self?.scrollView },
            axes: { [weak self] in self?.scrollbarAxes ?? [] },
            afterDrag: { [weak self] in self?.updatePresentation() }
        )
        activateIfReady(fromSwiftUIUpdate: true)
    }

    fileprivate func remove(overlayView: TableScrollbarOverlayView) {
        guard self.overlayView === overlayView else { return }
        self.overlayView = nil
    }

    fileprivate func remove(bindingView: WorkbenchScrollViewBindingView) {
        guard self.bindingView === bindingView else { return }
        self.bindingView = nil
        detachScrollView()
    }

    fileprivate func resolveScrollView(
        for bindingView: WorkbenchScrollViewBindingView,
        fromSwiftUIUpdate: Bool = false
    ) {
        guard self.bindingView === bindingView,
              let resolvedScrollView = bindingView.enclosingScrollView
        else {
            return
        }
        guard scrollView !== resolvedScrollView else {
            activateIfReady(fromSwiftUIUpdate: fromSwiftUIUpdate)
            return
        }
        detachScrollView()
        scrollView = resolvedScrollView
        Self.bridgesByScrollView.setObject(self, forKey: resolvedScrollView)
        activateIfReady(fromSwiftUIUpdate: fromSwiftUIUpdate)
    }

    private func activateIfReady(fromSwiftUIUpdate: Bool = false) {
        guard let scrollView, overlayView != nil else { return }

        if !isObserving {
            scrollView.hasVerticalScroller = false
            scrollView.hasHorizontalScroller = false
            scrollView.autohidesScrollers = true
            startObserving(scrollView)
            isObserving = true
        }

        updatePresentation(fromSwiftUIUpdate: fromSwiftUIUpdate)
    }

    private func startObserving(_ scrollView: NSScrollView) {
        let clipView = scrollView.contentView
        clipView.postsBoundsChangedNotifications = true
        clipView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(scrollGeometryDidChange(_:)),
            name: NSView.boundsDidChangeNotification,
            object: clipView
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(scrollGeometryDidChange(_:)),
            name: NSView.frameDidChangeNotification,
            object: clipView
        )
        observeDocumentView(scrollView.documentView)
    }

    private func observeDocumentView(_ documentView: NSView?) {
        observedDocumentView = documentView
        documentView?.postsFrameChangedNotifications = true
        guard let documentView else { return }
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(scrollGeometryDidChange(_:)),
            name: NSView.frameDidChangeNotification,
            object: documentView
        )
    }

    private func refreshDocumentObservation() {
        guard scrollView?.documentView !== observedDocumentView else { return }
        if let observedDocumentView {
            NotificationCenter.default.removeObserver(
                self,
                name: NSView.frameDidChangeNotification,
                object: observedDocumentView
            )
        }
        observeDocumentView(scrollView?.documentView)
    }

    private func detachScrollView() {
        NotificationCenter.default.removeObserver(self)
        let detachedScrollView = scrollView
        if let scrollView, Self.bridgesByScrollView.object(forKey: scrollView) === self {
            Self.bridgesByScrollView.removeObject(forKey: scrollView)
        }
        overlayView?.isPresented = false
        observedDocumentView = nil
        isObserving = false
        scrollView = nil
        lastReportedOffset = -1
        lastReportedViewportHeight = -1
        detachedScrollView.map { WorkbenchStaticTextSelectionCoordinator.shared.handleScrollViewDetached($0) }
    }

    @objc
    private func scrollGeometryDidChange(_ notification: Notification) {
        (scrollView?.window as? CueSeekerWindow)?.invalidateHoverGeometry()
        updatePresentation()
    }

    func updatePresentation(fromSwiftUIUpdate: Bool = false) {
        refreshDocumentObservation()
        applyPendingScrollIfReady()
        if let controller,
           controller.pendingScroll == nil,
           let scrollView,
           let documentView = scrollView.documentView
        {
            let viewport = scrollView.documentVisibleRect.height
            let contentHeight = documentView.bounds.height
            if viewport > 0, contentHeight > 0 {
                let offset = scrollView.scrollbarVerticalOffset(
                    visibleRect: scrollView.documentVisibleRect,
                    documentView: documentView
                )
                if abs(offset - lastReportedOffset) > 0.1 || abs(viewport - lastReportedViewportHeight) > 0.1 {
                    lastReportedOffset = offset
                    lastReportedViewportHeight = viewport
                    if fromSwiftUIUpdate {
                        DispatchQueue.main.async { [weak controller] in
                            controller?.onVerticalScrollChange?(offset, viewport)
                        }
                    } else {
                        controller.onVerticalScrollChange?(offset, viewport)
                    }
                }
            }
        }
        guard let overlayView else { return }
        overlayView.isPresented = overlayView.currentPresentation() != nil
        if overlayView.isPresented {
            overlayView.scrollbarMetricsDidChange()
        }
    }

    private func applyPendingScrollIfReady() {
        guard let controller,
              let pending = controller.pendingScroll,
              let scrollView,
              scrollView.window != nil,
              let documentView = scrollView.documentView
        else {
            return
        }
        let visibleRect = scrollView.documentVisibleRect
        let viewportHeight = visibleRect.height
        let contentHeight = documentView.bounds.height
        guard viewportHeight > 0,
              contentHeight > 0,
              contentHeight >= pending.expectedMinContentHeight - 1.0
        else {
            return
        }
        guard contentHeight - viewportHeight > 0.5 else {
            controller.pendingScroll = nil
            pending.onApplied?()
            return
        }
        guard let range = resolvedRange(for: pending.target, in: documentView) else {
            return
        }

        controller.pendingScroll = nil
        let currentOffset = scrollView.scrollbarVerticalOffset(
            visibleRect: visibleRect,
            documentView: documentView
        )
        if let targetOffset = WorkbenchScrollViewController.verticalOffset(
            rowMinY: range.minY,
            rowMaxY: range.maxY,
            alignment: pending.alignment,
            currentOffset: currentOffset,
            contentHeight: contentHeight,
            viewportHeight: viewportHeight
        ),
        abs(targetOffset - currentOffset) > 0.01
        {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            scrollView.setScrollbarVerticalOffset(targetOffset)
            CATransaction.commit()
        }
        pending.onApplied?()
    }

    private func resolvedRange(
        for target: WorkbenchScrollViewController.ScrollTarget,
        in documentView: NSView
    ) -> (minY: CGFloat, maxY: CGFloat)? {
        switch target {
        case .range(let minY, let maxY):
            return (minY: minY, maxY: maxY)
        case .row(let position):
            guard let anchorView = findMenuRowAnchorView(position: position, in: documentView) else {
                return nil
            }
            return WorkbenchScrollViewController.topDownVerticalRange(
                rectInDocument: documentView.convert(anchorView.bounds, from: anchorView),
                documentBounds: documentView.bounds,
                isDocumentFlipped: documentView.isFlipped
            )
        }
    }

    private func findMenuRowAnchorView(
        position: Int,
        in root: NSView
    ) -> WorkbenchMenuRowAnchorView? {
        for subview in root.subviews {
            if let anchor = subview as? WorkbenchMenuRowAnchorView,
               anchor.position == position
            {
                return anchor
            }
            if let match = findMenuRowAnchorView(position: position, in: subview) {
                return match
            }
        }
        return nil
    }

    func scrollToTop() {
        guard let scrollView, scrollView.documentView != nil else {
            return
        }
        scrollView.setScrollbarVerticalOffset(0)
        updatePresentation()
    }
}

@MainActor
extension NSScrollView {
    var workbenchAccessibilityRevealInsets: (top: CGFloat, bottom: CGFloat) {
        let fallback = WorkbenchControlMetrics.redesignSpacing1
        guard let bridge = WorkbenchScrollViewBridge.bridge(for: self) else { return (fallback, fallback) }
        return (bridge.accessibilityRevealTopInset, bridge.accessibilityRevealBottomInset)
    }
}
