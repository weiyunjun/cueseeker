import AppKit
import QuartzCore
import SwiftUI

/// Observes and restores the native clip-view offset under a SwiftUI
/// ScrollView. Item anchors remain a fallback for content changes; this bridge
/// preserves the exact pixel position across Playback module replacement.
@MainActor
struct PlaybackMediaScrollPositionBridge: NSViewRepresentable {
    let restorationOffsetY: CGFloat
    let restoresInitialOffset: Bool
    let scrollRequest: PlaybackMediaSelectionScrollRequest?
    let isFirstRowSelection: Bool
    let itemFramesByID: [String: CGRect]
    let topPadding: CGFloat
    let bottomPadding: CGFloat
    let onOffsetChanged: (CGFloat) -> Void
    let onScrollRequestHandled: (UInt64) -> Void

    init(
        selection: PlaybackMediaSelectionStore,
        restoresScrollOffset: Bool = true,
        topPadding: CGFloat = 0,
        bottomPadding: CGFloat = 0
    ) {
        self.init(
            restorationOffsetY: selection.scrollOffsetY,
            restoresInitialOffset: restoresScrollOffset
                && selection.pendingScrollRequest == nil,
            scrollRequest: selection.pendingScrollRequest,
            isFirstRowSelection: selection.isFirstRowSelection,
            itemFramesByID: selection.itemFramesByID,
            topPadding: topPadding,
            bottomPadding: bottomPadding,
            onOffsetChanged: selection.recordScrollOffsetY,
            onScrollRequestHandled: selection.markScrollRequestHandled
        )
    }

    init(
        restorationOffsetY: CGFloat,
        restoresInitialOffset: Bool = true,
        scrollRequest: PlaybackMediaSelectionScrollRequest? = nil,
        isFirstRowSelection: Bool = false,
        itemFramesByID: [String: CGRect] = [:],
        topPadding: CGFloat = 0,
        bottomPadding: CGFloat = 0,
        onOffsetChanged: @escaping (CGFloat) -> Void,
        onScrollRequestHandled: @escaping (UInt64) -> Void = { _ in }
    ) {
        self.restorationOffsetY = restorationOffsetY
        self.restoresInitialOffset = restoresInitialOffset
        self.scrollRequest = scrollRequest
        self.isFirstRowSelection = isFirstRowSelection
        self.itemFramesByID = itemFramesByID
        self.topPadding = topPadding
        self.bottomPadding = bottomPadding
        self.onOffsetChanged = onOffsetChanged
        self.onScrollRequestHandled = onScrollRequestHandled
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(
            restorationOffsetY: restorationOffsetY,
            restoresInitialOffset: restoresInitialOffset,
            scrollRequest: scrollRequest,
            isFirstRowSelection: isFirstRowSelection,
            itemFramesByID: itemFramesByID,
            topPadding: topPadding,
            bottomPadding: bottomPadding,
            onOffsetChanged: onOffsetChanged,
            onScrollRequestHandled: onScrollRequestHandled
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
        context.coordinator.update(
            restorationOffsetY: restorationOffsetY,
            restoresInitialOffset: restoresInitialOffset,
            scrollRequest: scrollRequest,
            isFirstRowSelection: isFirstRowSelection,
            itemFramesByID: itemFramesByID,
            topPadding: topPadding,
            bottomPadding: bottomPadding,
            onOffsetChanged: onOffsetChanged,
            onScrollRequestHandled: onScrollRequestHandled
        )
        context.coordinator.attach(toEnclosingScrollViewOf: nsView)
    }

    static func dismantleNSView(_ nsView: AttachmentView, coordinator: Coordinator) {
        nsView.onHierarchyChanged = nil
        coordinator.invalidate()
    }

    @MainActor
    final class Coordinator: NSObject {
        private weak var scrollView: NSScrollView?
        private weak var observedDocumentView: NSView?
        private var restorationOffsetY: CGFloat
        private var scrollRequest: PlaybackMediaSelectionScrollRequest?
        private var isFirstRowSelection: Bool
        private var itemFramesByID: [String: CGRect]
        private var topPadding: CGFloat
        private var bottomPadding: CGFloat
        private var onOffsetChanged: (CGFloat) -> Void
        private var onScrollRequestHandled: (UInt64) -> Void
        private var lastHandledRequestSequence: UInt64 = 0
        private var clampedRestorationWorkItem: DispatchWorkItem?
        private var didRestore = false
        private var suppressesInitialRestoration: Bool

        init(
            restorationOffsetY: CGFloat,
            restoresInitialOffset: Bool,
            scrollRequest: PlaybackMediaSelectionScrollRequest?,
            isFirstRowSelection: Bool,
            itemFramesByID: [String: CGRect],
            topPadding: CGFloat,
            bottomPadding: CGFloat,
            onOffsetChanged: @escaping (CGFloat) -> Void,
            onScrollRequestHandled: @escaping (UInt64) -> Void
        ) {
            self.restorationOffsetY = max(0, restorationOffsetY)
            self.scrollRequest = scrollRequest
            self.isFirstRowSelection = isFirstRowSelection
            self.itemFramesByID = itemFramesByID
            self.topPadding = topPadding
            self.bottomPadding = bottomPadding
            suppressesInitialRestoration = !restoresInitialOffset
            didRestore = suppressesInitialRestoration
            self.onOffsetChanged = onOffsetChanged
            self.onScrollRequestHandled = onScrollRequestHandled
        }

        deinit {
            clampedRestorationWorkItem?.cancel()
            NotificationCenter.default.removeObserver(self)
        }

        func update(
            restorationOffsetY: CGFloat,
            restoresInitialOffset: Bool,
            scrollRequest: PlaybackMediaSelectionScrollRequest?,
            isFirstRowSelection: Bool,
            itemFramesByID: [String: CGRect],
            topPadding: CGFloat,
            bottomPadding: CGFloat,
            onOffsetChanged: @escaping (CGFloat) -> Void,
            onScrollRequestHandled: @escaping (UInt64) -> Void
        ) {
            self.restorationOffsetY = max(0, restorationOffsetY)
            self.scrollRequest = scrollRequest
            self.isFirstRowSelection = isFirstRowSelection
            self.itemFramesByID = itemFramesByID
            self.topPadding = topPadding
            self.bottomPadding = bottomPadding
            self.onOffsetChanged = onOffsetChanged
            self.onScrollRequestHandled = onScrollRequestHandled
            if !restoresInitialOffset, !suppressesInitialRestoration {
                suppressesInitialRestoration = true
                clampedRestorationWorkItem?.cancel()
                clampedRestorationWorkItem = nil
                didRestore = true
            }
            performPendingSelectionScrollIfNeeded()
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
            refreshDocumentViewObservationIfNeeded()
            tryRestoreInitialOffsetIfNeeded()
            performPendingSelectionScrollIfNeeded()
        }

        func invalidate() {
            clampedRestorationWorkItem?.cancel()
            clampedRestorationWorkItem = nil
            stopObserving()
            onOffsetChanged = { _ in }
            onScrollRequestHandled = { _ in }
        }

        private func performPendingSelectionScrollIfNeeded() {
            guard let request = scrollRequest,
                  request.sequence > lastHandledRequestSequence,
                  let scrollView
            else {
                return
            }
            let clipView = scrollView.contentView
            let viewportHeight = clipView.bounds.height
            guard viewportHeight > 0,
                  itemFramesByID[request.itemID] != nil
            else {
                return
            }
            scrollView.documentView?.layoutSubtreeIfNeeded()
            if let targetOffsetY = PlaybackMediaSelectionStore.targetScrollOffsetY(
                for: request.itemID,
                isFirstRow: isFirstRowSelection,
                itemFramesByID: itemFramesByID,
                currentOffsetY: max(0, clipView.bounds.origin.y),
                viewportHeight: viewportHeight,
                topPadding: topPadding,
                bottomPadding: bottomPadding
            ) {
                var targetBounds = clipView.bounds
                targetBounds.origin.y = targetOffsetY
                let constrainedBounds = clipView.constrainBoundsRect(targetBounds)
                if abs(clipView.bounds.origin.y - constrainedBounds.origin.y) > 0.5 {
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    clipView.scroll(to: constrainedBounds.origin)
                    scrollView.reflectScrolledClipView(clipView)
                    CATransaction.commit()
                    onOffsetChanged(max(0, clipView.bounds.origin.y))
                }
            }
            lastHandledRequestSequence = request.sequence
            onScrollRequestHandled(request.sequence)
        }

        @objc
        private func scrollGeometryDidChange(_ notification: Notification) {
            guard let scrollView else {
                return
            }
            refreshDocumentViewObservationIfNeeded()
            if notification.name == NSView.boundsDidChangeNotification,
               notification.object as? NSClipView === scrollView.contentView {
                tryRestoreInitialOffsetIfNeeded()
                if didRestore {
                    onOffsetChanged(max(0, scrollView.contentView.bounds.origin.y))
                }
                return
            }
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
            let targetOffsetY = restorationOffsetY
            var targetBounds = clipView.bounds
            targetBounds.origin.y = targetOffsetY
            let constrainedBounds = clipView.constrainBoundsRect(targetBounds)
            let targetIsAvailable = targetOffsetY < 0.5
                || abs(constrainedBounds.origin.y - targetOffsetY) < 0.5
            if targetIsAvailable {
                applyRestorationScroll(to: constrainedBounds.origin, in: scrollView)
            } else if clampedRestorationWorkItem == nil {
                // Document frame may grow across one layout pass before final height settles;
                // clamp on the next main run-loop turn if content stays shorter than targetOffsetY.
                let workItem = DispatchWorkItem { [weak self, weak scrollView] in
                    guard let self,
                          let scrollView,
                          !self.didRestore,
                          self.scrollView === scrollView
                    else {
                        return
                    }
                    self.clampedRestorationWorkItem = nil
                    let clipView = scrollView.contentView
                    var bounds = clipView.bounds
                    bounds.origin.y = self.restorationOffsetY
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
            onOffsetChanged(max(0, clipView.bounds.origin.y))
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
