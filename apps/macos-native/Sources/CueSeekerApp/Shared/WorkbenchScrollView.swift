import AppKit
import SwiftUI

@MainActor
final class WorkbenchScrollViewController {
    fileprivate struct PendingInitialScroll {
        enum Target {
            case range(minY: CGFloat, maxY: CGFloat)
            case row(Int)
        }

        enum Mode {
            case centered
            case reveal(edgePadding: CGFloat)
        }

        let target: Target
        let mode: Mode
    }

    var onVerticalScrollChange: ((_ offsetY: CGFloat, _ viewportHeight: CGFloat) -> Void)?
    fileprivate weak var bridge: WorkbenchScrollViewBridge?
    fileprivate var pendingInitialScroll: PendingInitialScroll?

    static func centeredVerticalOffset(
        rowMinY: CGFloat,
        rowMaxY: CGFloat,
        contentHeight: CGFloat,
        viewportHeight: CGFloat
    ) -> CGFloat? {
        guard contentHeight - viewportHeight > 0.5, viewportHeight > 0 else {
            return nil
        }
        let rowMidY = (rowMinY + rowMaxY) * 0.5
        let desiredOffset = rowMidY - viewportHeight * 0.5
        let maximumOffset = max(0, contentHeight - viewportHeight)
        return min(max(0, desiredOffset), maximumOffset)
    }

    static func revealedVerticalOffset(
        rowMinY: CGFloat,
        rowMaxY: CGFloat,
        currentOffset: CGFloat,
        contentHeight: CGFloat,
        viewportHeight: CGFloat
    ) -> CGFloat? {
        guard contentHeight - viewportHeight > 0.5, viewportHeight > 0 else {
            return nil
        }
        let targetOffset: CGFloat
        if rowMinY < currentOffset {
            targetOffset = rowMinY
        } else if rowMaxY > currentOffset + viewportHeight {
            targetOffset = rowMaxY - viewportHeight
        } else {
            return nil
        }
        let maximumOffset = max(0, contentHeight - viewportHeight)
        return min(max(0, targetOffset), maximumOffset)
    }

    static func topDownVerticalRange(
        rectInDocument: CGRect,
        documentBounds: CGRect,
        isDocumentFlipped: Bool,
        edgePadding: CGFloat = 0
    ) -> (minY: CGFloat, maxY: CGFloat)? {
        let rawMinY: CGFloat
        let rawMaxY: CGFloat
        if isDocumentFlipped {
            rawMinY = rectInDocument.minY - documentBounds.minY
            rawMaxY = rectInDocument.maxY - documentBounds.minY
        } else {
            rawMinY = documentBounds.maxY - rectInDocument.maxY
            rawMaxY = documentBounds.maxY - rectInDocument.minY
        }
        guard rawMaxY > rawMinY else {
            return nil
        }
        let contentHeight = documentBounds.height
        var minY = min(max(0, rawMinY), contentHeight)
        var maxY = min(max(0, rawMaxY), contentHeight)
        if edgePadding > 0 {
            if minY <= edgePadding + 0.5 {
                minY = 0
            }
            if contentHeight - maxY <= edgePadding + 0.5 {
                maxY = contentHeight
            }
        }
        guard maxY > minY else {
            return nil
        }
        return (minY: minY, maxY: maxY)
    }

    var currentOffsetY: CGFloat {
        bridge?.currentVerticalOffset ?? 0
    }

    var currentViewportHeight: CGFloat {
        bridge?.currentViewportHeight ?? 0
    }

    func requestInitialCenteredVerticalRange(minY: CGFloat, maxY: CGFloat) {
        setPendingInitialScroll(.range(minY: minY, maxY: maxY), mode: .centered)
    }

    func requestInitialRevealVerticalRange(minY: CGFloat, maxY: CGFloat) {
        setPendingInitialScroll(.range(minY: minY, maxY: maxY), mode: .reveal(edgePadding: 0))
    }

    func requestInitialCenteredRow(_ position: Int) {
        setPendingInitialScroll(.row(position), mode: .centered)
    }

    func requestInitialRevealRow(_ position: Int, edgePadding: CGFloat = 0) {
        setPendingInitialScroll(.row(position), mode: .reveal(edgePadding: edgePadding))
    }

    func revealVerticalRange(minY: CGFloat, maxY: CGFloat) {
        pendingInitialScroll = nil
        bridge?.revealTarget(.range(minY: minY, maxY: maxY))
    }

    func revealRow(_ position: Int, edgePadding: CGFloat = 0) {
        pendingInitialScroll = nil
        bridge?.revealTarget(.row(position), edgePadding: edgePadding)
    }

    func scrollToTop() {
        pendingInitialScroll = nil
        bridge?.scrollToTop()
    }

    private func setPendingInitialScroll(
        _ target: PendingInitialScroll.Target,
        mode: PendingInitialScroll.Mode
    ) {
        pendingInitialScroll = PendingInitialScroll(target: target, mode: mode)
        bridge?.updatePresentation()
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

@MainActor
struct WorkbenchScrollView<Content: View>: View {
    private let axes: Axis.Set
    private let scrollbarInset: CGFloat
    private let scrollbarAppearanceMode: TableScrollbarAppearanceMode
    private let ignoresLayerFreeze: Bool
    private let controller: WorkbenchScrollViewController?
    private let content: Content
    @Environment(\.interfaceLayerContext) private var layerContext
    @StateObject private var bridge: WorkbenchScrollViewBridge

    private var isFrozen: Bool {
        ignoresLayerFreeze ? layerContext.isCovered : layerContext.isFrozen
    }

    init(
        _ axes: Axis.Set = .vertical,
        scrollbarInset: CGFloat = TableScrollbarPrimitiveMetrics.inset,
        scrollbarAppearanceMode: TableScrollbarAppearanceMode = .inherited,
        ignoresLayerFreeze: Bool = false,
        controller: WorkbenchScrollViewController? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.axes = axes
        self.scrollbarInset = scrollbarInset
        self.scrollbarAppearanceMode = scrollbarAppearanceMode
        self.ignoresLayerFreeze = ignoresLayerFreeze
        self.controller = controller
        self.content = content()
        _bridge = StateObject(wrappedValue: WorkbenchScrollViewBridge())
    }

    var body: some View {
        ScrollView(axes, showsIndicators: false) {
            content
                .background(alignment: .topLeading) {
                    WorkbenchScrollViewBindingRepresentable(
                        axes: axes,
                        bridge: bridge,
                        controller: controller
                    )
                    .frame(width: 0, height: 0)
                }
        }
        .scrollDisabled(isFrozen)
        .overlay {
            WorkbenchScrollViewOverlayRepresentable(
                axes: axes,
                bridge: bridge,
                scrollbarInset: scrollbarInset,
                scrollbarAppearanceMode: scrollbarAppearanceMode,
                ignoresLayerFreeze: ignoresLayerFreeze
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

@MainActor
private struct WorkbenchScrollViewBindingRepresentable: NSViewRepresentable {
    let axes: Axis.Set
    let bridge: WorkbenchScrollViewBridge
    let controller: WorkbenchScrollViewController?

    func makeNSView(context: Context) -> WorkbenchScrollViewBindingView {
        let view = WorkbenchScrollViewBindingView()
        bridge.register(bindingView: view, axes: axes, controller: controller)
        return view
    }

    func updateNSView(
        _ nsView: WorkbenchScrollViewBindingView,
        context: Context
    ) {
        bridge.register(bindingView: nsView, axes: axes, controller: controller)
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

    func makeNSView(context: Context) -> TableScrollbarOverlayView {
        let view = TableScrollbarOverlayView()
        view.isInteractionFrozen = isFrozen
        view.edgeInset = scrollbarInset
        view.appearanceMode = scrollbarAppearanceMode
        bridge.register(overlayView: view, axes: axes)
        return view
    }

    func updateNSView(
        _ nsView: TableScrollbarOverlayView,
        context: Context
    ) {
        nsView.isInteractionFrozen = isFrozen
        nsView.edgeInset = scrollbarInset
        nsView.appearanceMode = scrollbarAppearanceMode
        bridge.register(overlayView: nsView, axes: axes)
    }

    static func dismantleNSView(
        _ nsView: TableScrollbarOverlayView,
        coordinator: Void
    ) {
        nsView.presentationProvider = { nil }
        nsView.onDrag = { _ in }
        nsView.onScrollWheel = nil
        nsView.isPresented = false
    }
}

@MainActor
private final class WorkbenchScrollViewBindingView: NSView {
    weak var bridge: WorkbenchScrollViewBridge?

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

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        notifyBridgeIfReady()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        notifyBridgeIfReady()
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
              bridge.shouldRetryPendingInitialScroll
        else {
            return
        }
        bridge.updatePresentation()
    }
}

@MainActor
private final class WorkbenchScrollViewBridge: NSObject, ObservableObject {
    private static let bridgesByScrollView =
        NSMapTable<NSScrollView, WorkbenchScrollViewBridge>.weakToWeakObjects()

    private weak var bindingView: WorkbenchScrollViewBindingView?
    private weak var scrollView: NSScrollView?
    private weak var overlayView: TableScrollbarOverlayView?
    private weak var observedDocumentView: NSView?
    private weak var controller: WorkbenchScrollViewController?
    private var axes: Axis.Set = .vertical
    private var isObserving = false
    private var isApplyingPendingInitialScroll = false
    private var lastReportedOffset: CGFloat = -1
    private var lastReportedViewportHeight: CGFloat = -1

    static func bridge(for scrollView: NSScrollView) -> WorkbenchScrollViewBridge? {
        bridgesByScrollView.object(forKey: scrollView)
    }

    var shouldRetryPendingInitialScroll: Bool {
        !isApplyingPendingInitialScroll && controller?.pendingInitialScroll != nil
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

    func register(
        bindingView: WorkbenchScrollViewBindingView,
        axes: Axis.Set,
        controller: WorkbenchScrollViewController?
    ) {
        self.axes = axes
        self.bindingView = bindingView
        self.controller = controller
        controller?.bridge = self
        bindingView.bridge = self
        resolveScrollView(for: bindingView)
    }

    func register(
        overlayView: TableScrollbarOverlayView,
        axes: Axis.Set
    ) {
        self.axes = axes
        self.overlayView = overlayView
        overlayView.bindScrollView(
            { [weak self] in self?.scrollView },
            axes: { [weak self] in self?.scrollbarAxes ?? [] },
            afterDrag: { [weak self] in self?.updatePresentation() }
        )
        activateIfReady()
    }

    func remove(bindingView: WorkbenchScrollViewBindingView) {
        guard self.bindingView === bindingView else { return }
        self.bindingView = nil
        detachScrollView()
    }

    func resolveScrollView(for bindingView: WorkbenchScrollViewBindingView) {
        guard self.bindingView === bindingView,
              let resolvedScrollView = bindingView.enclosingScrollView
        else {
            return
        }
        guard scrollView !== resolvedScrollView else {
            activateIfReady()
            return
        }
        detachScrollView()
        scrollView = resolvedScrollView
        Self.bridgesByScrollView.setObject(self, forKey: resolvedScrollView)
        activateIfReady()
    }

    private func activateIfReady() {
        guard let scrollView, overlayView != nil else { return }

        if !isObserving {
            scrollView.hasVerticalScroller = false
            scrollView.hasHorizontalScroller = false
            scrollView.autohidesScrollers = true
            startObserving(scrollView)
            isObserving = true
        }

        updatePresentation()
    }

    private func startObserving(_ scrollView: NSScrollView) {
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(scrollGeometryDidChange(_:)),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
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
        if let scrollView, Self.bridgesByScrollView.object(forKey: scrollView) === self {
            Self.bridgesByScrollView.removeObject(forKey: scrollView)
        }
        overlayView?.isPresented = false
        observedDocumentView = nil
        isObserving = false
        scrollView = nil
    }

    @objc
    private func scrollGeometryDidChange(_ notification: Notification) {
        updatePresentation()
    }

    func updatePresentation() {
        refreshDocumentObservation()
        applyPendingInitialScrollIfReady()
        if let controller,
           controller.pendingInitialScroll == nil,
           let scrollView,
           let documentView = scrollView.documentView
        {
            let viewport = scrollView.documentVisibleRect.height
            let contentHeight = documentView.frame.height
            if viewport > 0, contentHeight > 0 {
                let offset = scrollView.scrollbarVerticalOffset(
                    visibleRect: scrollView.documentVisibleRect,
                    documentView: documentView
                )
                if abs(offset - lastReportedOffset) > 0.1 || abs(viewport - lastReportedViewportHeight) > 0.1 {
                    lastReportedOffset = offset
                    lastReportedViewportHeight = viewport
                    controller.onVerticalScrollChange?(offset, viewport)
                }
            }
        }
        guard let overlayView else { return }
        overlayView.isPresented = overlayView.currentPresentation() != nil
        if overlayView.isPresented {
            overlayView.scrollbarMetricsDidChange()
        }
    }

    private func applyPendingInitialScrollIfReady() {
        guard !isApplyingPendingInitialScroll,
              let controller,
              let pending = controller.pendingInitialScroll,
              let scrollView,
              scrollView.window != nil,
              let documentView = scrollView.documentView
        else {
            return
        }
        let initialVisibleHeight = scrollView.documentVisibleRect.height
        guard initialVisibleHeight > 0 else {
            return
        }
        isApplyingPendingInitialScroll = true
        defer { isApplyingPendingInitialScroll = false }

        documentView.layoutSubtreeIfNeeded()
        let visibleRect = scrollView.documentVisibleRect
        let viewportHeight = visibleRect.height
        let contentHeight = documentView.frame.height
        guard viewportHeight > 0, contentHeight > 0 else {
            return
        }
        guard contentHeight - viewportHeight > 0.5 else {
            controller.pendingInitialScroll = nil
            return
        }

        let edgePadding: CGFloat = switch pending.mode {
        case .centered:
            0
        case .reveal(let padding):
            padding
        }
        guard let range = resolvedRange(
            for: pending.target,
            in: documentView,
            edgePadding: edgePadding
        ) else {
            return
        }

        controller.pendingInitialScroll = nil
        let currentOffset = scrollView.scrollbarVerticalOffset(
            visibleRect: visibleRect,
            documentView: documentView
        )
        let targetOffset: CGFloat? = switch pending.mode {
        case .centered:
            WorkbenchScrollViewController.centeredVerticalOffset(
                rowMinY: range.minY,
                rowMaxY: range.maxY,
                contentHeight: contentHeight,
                viewportHeight: viewportHeight
            )
        case .reveal:
            WorkbenchScrollViewController.revealedVerticalOffset(
                rowMinY: range.minY,
                rowMaxY: range.maxY,
                currentOffset: currentOffset,
                contentHeight: contentHeight,
                viewportHeight: viewportHeight
            )
        }
        if let targetOffset, abs(targetOffset - currentOffset) > 0.01 {
            scrollView.setScrollbarVerticalOffset(targetOffset)
        }
    }

    func revealTarget(
        _ target: WorkbenchScrollViewController.PendingInitialScroll.Target,
        edgePadding: CGFloat = 0
    ) {
        guard let scrollView,
              let documentView = scrollView.documentView
        else {
            return
        }
        documentView.layoutSubtreeIfNeeded()
        let visibleRect = scrollView.documentVisibleRect
        let viewportHeight = visibleRect.height
        let contentHeight = documentView.frame.height
        guard contentHeight - viewportHeight > 0.5, viewportHeight > 0 else {
            return
        }
        guard let range = resolvedRange(
            for: target,
            in: documentView,
            edgePadding: edgePadding
        ) else {
            return
        }
        let currentOffset = scrollView.scrollbarVerticalOffset(
            visibleRect: visibleRect,
            documentView: documentView
        )
        guard let targetOffset = WorkbenchScrollViewController.revealedVerticalOffset(
            rowMinY: range.minY,
            rowMaxY: range.maxY,
            currentOffset: currentOffset,
            contentHeight: contentHeight,
            viewportHeight: viewportHeight
        ),
        abs(targetOffset - currentOffset) > 0.01
        else {
            return
        }
        scrollView.setScrollbarVerticalOffset(targetOffset)
        updatePresentation()
    }

    private func resolvedRange(
        for target: WorkbenchScrollViewController.PendingInitialScroll.Target,
        in documentView: NSView,
        edgePadding: CGFloat
    ) -> (minY: CGFloat, maxY: CGFloat)? {
        switch target {
        case .range(let minY, let maxY):
            return (minY: minY, maxY: maxY)
        case .row(let position):
            guard let anchorView = findMenuRowAnchorView(position: position, in: documentView) else {
                return nil
            }
            let rectInDocument = documentView.convert(anchorView.bounds, from: anchorView)
            return WorkbenchScrollViewController.topDownVerticalRange(
                rectInDocument: rectInDocument,
                documentBounds: documentView.bounds,
                isDocumentFlipped: documentView.isFlipped,
                edgePadding: edgePadding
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
