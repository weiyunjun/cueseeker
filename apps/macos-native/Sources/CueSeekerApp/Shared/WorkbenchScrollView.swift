import AppKit
import SwiftUI

@MainActor
final class WorkbenchScrollViewController {
    enum PointerDocumentQueryResult: Equatable {
        case windowNotFocused
        case outsideViewport
        case inside(CGPoint)
    }

    var onVerticalScrollChange: ((_ offsetY: CGFloat, _ viewportHeight: CGFloat) -> Void)?
    fileprivate weak var bridge: WorkbenchScrollViewBridge?
    fileprivate var pendingInitialCenterRange: (minY: CGFloat, maxY: CGFloat)?

    static func centeredVerticalOffset(
        rowMinY: CGFloat,
        rowMaxY: CGFloat,
        contentHeight: CGFloat,
        viewportHeight: CGFloat
    ) -> CGFloat? {
        guard contentHeight > viewportHeight, viewportHeight > 0 else {
            return nil
        }
        let rowMidY = (rowMinY + rowMaxY) * 0.5
        let desiredOffset = rowMidY - viewportHeight * 0.5
        let maximumOffset = max(0, contentHeight - viewportHeight)
        return min(max(0, desiredOffset), maximumOffset)
    }

    var currentOffsetY: CGFloat {
        bridge?.currentVerticalOffset ?? 0
    }

    var currentViewportHeight: CGFloat {
        bridge?.currentViewportHeight ?? 0
    }

    func requestInitialCenteredVerticalRange(minY: CGFloat, maxY: CGFloat) {
        pendingInitialCenterRange = (minY: minY, maxY: maxY)
        bridge?.applyPendingInitialCenterIfReady()
    }

    func revealVerticalRange(minY: CGFloat, maxY: CGFloat) {
        pendingInitialCenterRange = nil
        bridge?.revealVerticalRange(minY: minY, maxY: maxY)
    }

    func scrollToTop() {
        pendingInitialCenterRange = nil
        bridge?.scrollToTop()
    }

    func queryPointerInDocument() -> PointerDocumentQueryResult {
        bridge?.queryPointerInDocument() ?? .windowNotFocused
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
private final class WorkbenchScrollViewBridge: NSObject, ObservableObject {
    private weak var bindingView: WorkbenchScrollViewBindingView?
    private weak var scrollView: NSScrollView?
    private weak var overlayView: TableScrollbarOverlayView?
    private weak var observedDocumentView: NSView?
    private weak var controller: WorkbenchScrollViewController?
    private var axes: Axis.Set = .vertical
    private var isObserving = false
    private var lastReportedOffset: CGFloat = -1
    private var lastReportedViewportHeight: CGFloat = -1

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
        overlayView?.isPresented = false
        observedDocumentView = nil
        isObserving = false
        scrollView = nil
    }

    @objc
    private func scrollGeometryDidChange(_ notification: Notification) {
        updatePresentation()
    }

    private func updatePresentation() {
        refreshDocumentObservation()
        applyPendingInitialCenterIfReady()
        if let controller,
           controller.pendingInitialCenterRange == nil,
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

    func applyPendingInitialCenterIfReady() {
        guard let controller,
              let range = controller.pendingInitialCenterRange,
              let scrollView,
              let documentView = scrollView.documentView
        else {
            return
        }
        let visibleRect = scrollView.documentVisibleRect
        let viewportHeight = visibleRect.height
        let contentHeight = documentView.frame.height
        guard let targetOffset = WorkbenchScrollViewController.centeredVerticalOffset(
            rowMinY: range.minY,
            rowMaxY: range.maxY,
            contentHeight: contentHeight,
            viewportHeight: viewportHeight
        ) else {
            return
        }
        controller.pendingInitialCenterRange = nil
        let currentOffset = scrollView.scrollbarVerticalOffset(
            visibleRect: visibleRect,
            documentView: documentView
        )
        if abs(targetOffset - currentOffset) > 0.01 {
            scrollView.setScrollbarVerticalOffset(targetOffset)
        }
    }

    func revealVerticalRange(minY: CGFloat, maxY: CGFloat) {
        guard let scrollView,
              let documentView = scrollView.documentView
        else {
            return
        }
        let visibleRect = scrollView.documentVisibleRect
        let viewportHeight = visibleRect.height
        let contentHeight = documentView.frame.height
        guard contentHeight > viewportHeight, viewportHeight > 0 else {
            return
        }
        let currentOffset = scrollView.scrollbarVerticalOffset(
            visibleRect: visibleRect,
            documentView: documentView
        )
        let targetOffset: CGFloat
        if minY < currentOffset {
            targetOffset = minY
        } else if maxY > currentOffset + viewportHeight {
            targetOffset = maxY - viewportHeight
        } else {
            return
        }
        let maximumOffset = max(0, contentHeight - viewportHeight)
        let clampedOffset = min(max(0, targetOffset), maximumOffset)
        guard abs(clampedOffset - currentOffset) > 0.01 else {
            return
        }
        scrollView.setScrollbarVerticalOffset(clampedOffset)
        updatePresentation()
    }

    func scrollToTop() {
        guard let scrollView, scrollView.documentView != nil else {
            return
        }
        scrollView.setScrollbarVerticalOffset(0)
        updatePresentation()
    }

    func queryPointerInDocument() -> WorkbenchScrollViewController.PointerDocumentQueryResult {
        guard let scrollView,
              let documentView = scrollView.documentView,
              let window = scrollView.window,
              NSWindow.windowNumber(
                  at: NSEvent.mouseLocation,
                  belowWindowWithWindowNumber: 0
              ) == window.windowNumber
        else {
            return .windowNotFocused
        }
        let locationInWindow = window.mouseLocationOutsideOfEventStream
        let clipView = scrollView.contentView
        let pointInClip = clipView.convert(locationInWindow, from: nil)
        guard clipView.bounds.contains(pointInClip) else {
            return .outsideViewport
        }
        let rawPoint = documentView.convert(locationInWindow, from: nil)
        let topDownY = documentView.isFlipped
            ? (rawPoint.y - documentView.bounds.minY)
            : (documentView.bounds.maxY - rawPoint.y)
        return .inside(CGPoint(x: rawPoint.x - documentView.bounds.minX, y: topDownY))
    }
}
