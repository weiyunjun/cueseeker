import AppKit
import QuartzCore
import SwiftUI

/// Observes and restores the native clip-view offset under a SwiftUI
/// ScrollView. Item anchors remain a fallback for content changes; this bridge
/// preserves the exact pixel position across Playback module replacement.
@MainActor
struct PlaybackMediaScrollPositionBridge: NSViewRepresentable {
    @Environment(\.workbenchDiscreteSizeTransition) private var discreteSizeTransition
    @ObservedObject var selection: PlaybackMediaSelectionStore
    let restoresScrollOffset: Bool
    let horizontalPadding: CGFloat
    let topPadding: CGFloat
    let bottomPadding: CGFloat
    private let scrollRequest: PlaybackMediaSelectionScrollRequest?

    init(
        selection: PlaybackMediaSelectionStore,
        restoresScrollOffset: Bool = true,
        horizontalPadding: CGFloat = 0,
        topPadding: CGFloat = 0,
        bottomPadding: CGFloat = 0
    ) {
        self.selection = selection
        self.restoresScrollOffset = restoresScrollOffset
        self.horizontalPadding = horizontalPadding
        self.topPadding = topPadding
        self.bottomPadding = bottomPadding
        self.scrollRequest = selection.scrollRequest
    }

    private var restoresInitialOffset: Bool {
        restoresScrollOffset && selection.pendingScrollRequest == nil
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(
            selection: selection,
            restoresInitialOffset: restoresInitialOffset,
            horizontalPadding: horizontalPadding,
            topPadding: topPadding,
            bottomPadding: bottomPadding
        )
    }

    func makeNSView(context: Context) -> AttachmentView {
        let view = AttachmentView()
        view.onHierarchyChanged = { [weak coordinator = context.coordinator] view in
            coordinator?.attach(toEnclosingScrollViewOf: view)
        }
        return view
    }

    func updateNSView(_ nsView: AttachmentView, context: Context) {
        _ = (selection.scrollRequest, scrollRequest, discreteSizeTransition)
        context.coordinator.update(
            selection: selection,
            restoresInitialOffset: restoresInitialOffset,
            horizontalPadding: horizontalPadding,
            topPadding: topPadding,
            bottomPadding: bottomPadding
        )
        context.coordinator.attach(toEnclosingScrollViewOf: nsView)
    }

    static func dismantleNSView(_ nsView: AttachmentView, coordinator: Coordinator) {
        nsView.onHierarchyChanged = nil
        coordinator.invalidate()
    }

    @MainActor
    final class Coordinator: NSObject {
        private static let maxPendingScrollRetries = 8

        private weak var scrollView: NSScrollView?
        private weak var observedDocumentView: NSView?
        private weak var selection: PlaybackMediaSelectionStore?
        private var horizontalPadding: CGFloat
        private var topPadding: CGFloat
        private var bottomPadding: CGFloat
        private var lastHandledRequestSequence: UInt64 = 0
        private var clampedRestorationWorkItem: DispatchWorkItem?
        private var pendingSelectionScrollWorkItem: DispatchWorkItem?
        private var pendingScrollRetryState: (sequence: UInt64, count: Int) = (0, 0)
        private var didRestore = false
        private var suppressesInitialRestoration: Bool

        init(
            selection: PlaybackMediaSelectionStore,
            restoresInitialOffset: Bool,
            horizontalPadding: CGFloat,
            topPadding: CGFloat,
            bottomPadding: CGFloat
        ) {
            self.selection = selection
            self.horizontalPadding = horizontalPadding
            self.topPadding = topPadding
            self.bottomPadding = bottomPadding
            suppressesInitialRestoration = !restoresInitialOffset
            didRestore = suppressesInitialRestoration
            super.init()
            bindScrollRequestObserver(to: selection)
        }

        deinit {
            clampedRestorationWorkItem?.cancel()
            pendingSelectionScrollWorkItem?.cancel()
            NotificationCenter.default.removeObserver(self)
        }

        func update(
            selection: PlaybackMediaSelectionStore,
            restoresInitialOffset: Bool,
            horizontalPadding: CGFloat,
            topPadding: CGFloat,
            bottomPadding: CGFloat
        ) {
            if self.selection !== selection {
                self.selection?.clearScrollRequestObserver(id: ObjectIdentifier(self))
                self.selection = selection
                bindScrollRequestObserver(to: selection)
            }
            self.horizontalPadding = horizontalPadding
            self.topPadding = topPadding
            self.bottomPadding = bottomPadding
            if !restoresInitialOffset, !suppressesInitialRestoration {
                suppressesInitialRestoration = true
                clampedRestorationWorkItem?.cancel()
                clampedRestorationWorkItem = nil
                didRestore = true
            }
            synchronizeColumnCount()
            if !isSizeTransitionFrozen, didRestore, let scrollView, scrollView.documentView != nil {
                selection.recordScrollOffsetY(max(0, scrollView.contentView.bounds.origin.y))
            }
            pendingScrollRetryState = (0, 0)
            performPendingSelectionScrollIfNeeded()
        }

        private var isSizeTransitionFrozen: Bool {
            (scrollView?.window as? CueSeekerWindow)?.isSizeTransitionFrozen() == true
        }

        private func bindScrollRequestObserver(to selection: PlaybackMediaSelectionStore) {
            selection.setScrollRequestObserver(id: ObjectIdentifier(self)) { [weak self] in
                guard let self else { return }
                self.synchronizeColumnCount()
                self.pendingScrollRetryState = (0, 0)
                self.performPendingSelectionScrollIfNeeded()
            }
        }

        private func schedulePendingSelectionScrollIfNeeded(for sequence: UInt64) {
            guard pendingSelectionScrollWorkItem == nil else { return }
            let retryCount = pendingScrollRetryState.sequence == sequence ? pendingScrollRetryState.count + 1 : 1
            guard retryCount <= Self.maxPendingScrollRetries else { return }
            pendingScrollRetryState = (sequence, retryCount)
            let workItem = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.pendingSelectionScrollWorkItem = nil
                self.performPendingSelectionScrollIfNeeded()
            }
            pendingSelectionScrollWorkItem = workItem
            DispatchQueue.main.async(execute: workItem)
        }

        func attach(toEnclosingScrollViewOf view: NSView) {
            guard let resolvedScrollView = Self.enclosingScrollView(of: view) else {
                return
            }
            if scrollView !== resolvedScrollView {
                clampedRestorationWorkItem?.cancel()
                clampedRestorationWorkItem = nil
                didRestore = suppressesInitialRestoration
                stopObserving()
                scrollView = resolvedScrollView
                let clipView = resolvedScrollView.contentView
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
            }
            synchronizeColumnCount()
            refreshDocumentViewObservationIfNeeded()
            tryRestoreInitialOffsetIfNeeded()
            performPendingSelectionScrollIfNeeded()
        }

        func invalidate() {
            clampedRestorationWorkItem?.cancel()
            clampedRestorationWorkItem = nil
            pendingSelectionScrollWorkItem?.cancel()
            pendingSelectionScrollWorkItem = nil
            selection?.clearScrollRequestObserver(id: ObjectIdentifier(self))
            selection = nil
            stopObserving()
        }

        private func synchronizeColumnCount() {
            guard let selection, let clipView = scrollView?.contentView, clipView.bounds.width > 0 else { return }
            let containerWidth = max(0, clipView.bounds.width - horizontalPadding * 2)
            guard containerWidth > 0 else { return }
            selection.updateColumnCount(
                LibraryMediaCardGridLayout.gridColumnCount(
                    containerWidth: containerWidth,
                    maxColumns: WorkbenchControlMetrics.redesignLibraryRecentGridMaxColumnsWithoutSidebar
                )
            )
        }

        private func performPendingSelectionScrollIfNeeded() {
            guard !isSizeTransitionFrozen,
                  let selection,
                  let request = selection.pendingScrollRequest,
                  request.sequence > lastHandledRequestSequence,
                  let scrollView,
                  let documentView = scrollView.documentView,
                  selection.orderedItemIDs.contains(request.itemID)
            else {
                return
            }
            documentView.layoutSubtreeIfNeeded()
            let visibleRect = scrollView.documentVisibleRect
            let viewportHeight = visibleRect.height
            let contentHeight = documentView.frame.height
            guard viewportHeight > 0,
                  contentHeight > 0,
                  let itemFrame = Self.mediaCardFrame(for: request.itemID, in: documentView)
            else {
                schedulePendingSelectionScrollIfNeeded(for: request.sequence)
                return
            }
            let currentOffsetY = scrollView.scrollbarVerticalOffset(visibleRect: visibleRect, documentView: documentView)
            if let targetOffsetY = PlaybackMediaSelectionStore.targetScrollOffsetY(
                for: itemFrame,
                isFirstRow: selection.isFirstRowSelection,
                currentOffsetY: currentOffsetY,
                viewportHeight: viewportHeight,
                topPadding: topPadding,
                bottomPadding: bottomPadding
            ) {
                let clampedTarget = min(max(0, targetOffsetY), max(0, contentHeight - viewportHeight))
                if abs(currentOffsetY - clampedTarget) > 0.25 {
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    scrollView.setScrollbarVerticalOffset(clampedTarget)
                    CATransaction.commit()
                    selection.recordScrollOffsetY(scrollView.scrollbarVerticalOffset())
                }
            }
            pendingSelectionScrollWorkItem?.cancel()
            pendingSelectionScrollWorkItem = nil
            pendingScrollRetryState = (0, 0)
            lastHandledRequestSequence = request.sequence
            selection.markScrollRequestHandled(sequence: request.sequence)
        }

        private static func mediaCardFrame(for itemID: String, in documentView: NSView) -> CGRect? {
            let targetNodeID = AccessibilityNodeID.workbenchMediaCard(itemID)
            func findProbe(in root: NSView) -> WorkbenchCardInteractionProbeView? {
                if let probe = root as? WorkbenchCardInteractionProbeView, probe.accessibilityNodeID == targetNodeID {
                    return probe
                }
                for subview in root.subviews {
                    if let match = findProbe(in: subview) { return match }
                }
                return nil
            }
            guard let targetProbe = findProbe(in: documentView),
                  !targetProbe.isHiddenOrHasHiddenAncestor,
                  targetProbe.bounds.height > 0,
                  let range = WorkbenchScrollViewController.topDownVerticalRange(
                      rectInDocument: documentView.convert(targetProbe.bounds, from: targetProbe),
                      documentBounds: documentView.bounds,
                      isDocumentFlipped: documentView.isFlipped
                  )
            else {
                return nil
            }
            return CGRect(x: 0, y: range.minY, width: targetProbe.bounds.width, height: range.maxY - range.minY)
        }

        @objc
        private func scrollGeometryDidChange(_ notification: Notification) {
            guard let scrollView, !isSizeTransitionFrozen else {
                return
            }
            refreshDocumentViewObservationIfNeeded()
            if notification.name == NSView.boundsDidChangeNotification,
               notification.object as? NSClipView === scrollView.contentView {
                tryRestoreInitialOffsetIfNeeded()
                if didRestore {
                    selection?.recordScrollOffsetY(max(0, scrollView.contentView.bounds.origin.y))
                }
                return
            }
            synchronizeColumnCount()
            pendingScrollRetryState = (0, 0)
            tryRestoreInitialOffsetIfNeeded()
            performPendingSelectionScrollIfNeeded()
        }

        private func refreshDocumentViewObservationIfNeeded() {
            let documentView = scrollView?.documentView
            guard documentView !== observedDocumentView else {
                return
            }
            if let observedDocumentView {
                NotificationCenter.default.removeObserver(
                    self,
                    name: NSView.frameDidChangeNotification,
                    object: observedDocumentView
                )
            }
            observedDocumentView = documentView
            guard let documentView else {
                return
            }
            documentView.postsFrameChangedNotifications = true
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(scrollGeometryDidChange(_:)),
                name: NSView.frameDidChangeNotification,
                object: documentView
            )
        }

        private func tryRestoreInitialOffsetIfNeeded() {
            guard !didRestore,
                  !isSizeTransitionFrozen,
                  let selection,
                  let scrollView,
                  let documentView = scrollView.documentView
            else {
                return
            }
            let clipView = scrollView.contentView
            let viewportHeight = clipView.bounds.height
            let documentHeight = documentView.frame.height
            guard viewportHeight > 0, documentHeight > 0 else {
                return
            }
            let targetOffsetY = max(0, selection.scrollOffsetY)
            var targetBounds = clipView.bounds
            targetBounds.origin.y = targetOffsetY
            let constrainedBounds = clipView.constrainBoundsRect(targetBounds)
            let targetIsAvailable = targetOffsetY < 0.5
                || abs(constrainedBounds.origin.y - targetOffsetY) < 0.5
            if targetIsAvailable {
                applyRestorationScroll(to: constrainedBounds.origin, in: scrollView)
            } else if clampedRestorationWorkItem == nil {
                // Document frame may grow across one layout pass before final height settles;
                // clamp on the next main run-loop turn if content stays shorter than scrollOffsetY.
                let workItem = DispatchWorkItem { [weak self, weak scrollView] in
                    guard let self,
                          let selection = self.selection,
                          let scrollView,
                          !self.didRestore,
                          self.scrollView === scrollView
                    else {
                        return
                    }
                    self.clampedRestorationWorkItem = nil
                    let clipView = scrollView.contentView
                    var bounds = clipView.bounds
                    bounds.origin.y = max(0, selection.scrollOffsetY)
                    let constrained = clipView.constrainBoundsRect(bounds)
                    self.applyRestorationScroll(to: constrained.origin, in: scrollView)
                }
                clampedRestorationWorkItem = workItem
                DispatchQueue.main.async(execute: workItem)
            }
        }

        private func applyRestorationScroll(
            to origin: CGPoint,
            in scrollView: NSScrollView
        ) {
            clampedRestorationWorkItem?.cancel()
            clampedRestorationWorkItem = nil
            didRestore = true
            let clipView = scrollView.contentView
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            clipView.scroll(to: origin)
            scrollView.reflectScrolledClipView(clipView)
            CATransaction.commit()
            selection?.recordScrollOffsetY(max(0, clipView.bounds.origin.y))
        }

        private func stopObserving() {
            NotificationCenter.default.removeObserver(self)
            observedDocumentView = nil
            scrollView = nil
        }

        private static func enclosingScrollView(of view: NSView) -> NSScrollView? {
            if let enclosingScrollView = view.enclosingScrollView {
                return enclosingScrollView
            }
            var ancestor = view.superview
            while let current = ancestor {
                if let scrollView = current as? NSScrollView {
                    return scrollView
                }
                ancestor = current.superview
            }
            return nil
        }
    }

    @MainActor
    final class AttachmentView: NSView {
        var onHierarchyChanged: ((NSView) -> Void)?

        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            onHierarchyChanged?(self)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            onHierarchyChanged?(self)
        }

        override func layout() {
            super.layout()
            onHierarchyChanged?(self)
        }
    }
}
