import AppKit
import CueSeekerCore

final class PlaybackSubtitleFocusReelContainerView: NSView {
    struct ContentToken: Equatable {
        let datasetID: AnyHashable
        let generation: UInt64
    }

    enum AnimatedScrollTarget: Equatable {
        case keyboard(
            request: PlaybackSubtitleFocusKeyboardNavigationRequest,
            contentGeneration: UInt64
        )
        case nativeSelection(
            targetOrdinal: Int,
            contentGeneration: UInt64
        )

        var targetOrdinal: Int {
            switch self {
            case .keyboard(let request, _):
                request.targetOrdinal
            case .nativeSelection(let targetOrdinal, _):
                targetOrdinal
            }
        }

        var contentGeneration: UInt64 {
            switch self {
            case .keyboard(_, let contentGeneration),
                 .nativeSelection(_, let contentGeneration):
                contentGeneration
            }
        }

        var isKeyboard: Bool {
            if case .keyboard = self {
                return true
            }
            return false
        }
    }

    struct WeakReelContainerBox {
        weak var value: PlaybackSubtitleFocusReelContainerView?
    }

    static var registeredContainers: [WeakReelContainerBox] = []

    var onCommitSelection: (PlaybackVirtualReelSelectionCommit) -> Bool = {
        _ in false
    }
    var onToggleCollageCueSelection: (Int) -> Void = { _ in }
    var onCopySelectedText: (String) -> Void = { _ in }
    var onSearchSelectedText: (String) -> Void = { _ in }
    var allowsNativeWheelInput: () -> Bool = { false }
    var allowsNativeScrollbarInput: () -> Bool = { false }
    var onScrollbarDraggingChanged: (Bool) -> Void = { _ in }
    var onMotionChanged: (Bool) -> Void = { _ in }
    /// The registry whose gate handles the selected-text menu's events, and
    /// which layer this reel's menu belongs to: the Playback Overlay for the
    /// overlay's reels, the Command Panel for the panel's.
    var interfaceLayers: InterfaceLayerRegistry?
    var menuOwner: InterfaceLayer = .playbackOverlay
    /// True while a higher surface covers this reel. Its menu keeps its place
    /// on screen and stops answering keys and presses: those belong to whatever
    /// is on top. Hit testing already stops at the covering surface, but an
    /// `NSEvent` monitor never sees hit testing, so the reel is told directly.
    var isCoveredByHigherLayer = false

    let scrollView = PlaybackSubtitleFocusNativeScrollView()
    let documentView = PlaybackSubtitleFocusReelDocumentView()
    let scrollbarView = PlaybackSubtitleFocusNativeScrollbarView()
    weak var selectedTextMenuController: PlaybackSelectedTextMenuHostController?
    var isUpdatingFromRepresentable = false
    var isSelectedTextMenuOpen: Bool { selectedTextMenuController?.presentation != nil }
    var mountedContentAdapter:
        (any PlaybackVirtualReelContentAdapter)?
    var contentSnapshot: PlaybackVirtualReelSnapshot?
    var totalCount = 0
    var selectedOrdinal: Int?
    var fractionalOrdinal: CGFloat = 0
    var hasInitializedPosition = false
    var loadedOrdinalRange: Range<Int> = 0..<0
    var isInteractionEnabled = true
    var reducesMotion = false
    var hasCompleteItemCollection = false
    var lastViewportSize: CGSize = .zero
    var lastHandledKeyboardToken: ContentToken?
    var lastHandledKeyboardSequence = 0
    var activeAnimatedTarget: AnimatedScrollTarget?
    var hasUncommittedScrollbarPreview = false
    var preciseGestureStartOrdinal: Int?
    var wheelState = PlaybackSubtitleFocusNativeWheelState()
    var preciseSettleTask: Task<Void, Never>?
    nonisolated(unsafe) var eventMonitor: Any?
    var isScrollbarDragging = false
    var reportedMotionActive = false
    lazy var scrollAnimator: PlaybackSubtitleFocusReelPositionAnimator = {
        let animator = PlaybackSubtitleFocusReelPositionAnimator(
            onUpdate: { [weak self] position in
                self?.handleScrollAnimatorTick(position: position)
            },
            onCompletion: { [weak self] in
                self?.completeAnimatedScroll()
            }
        )
        animator.hostView = self
        return animator
    }()

    override var isFlipped: Bool {
        true
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)

        scrollView.drawsBackground = false
        scrollView.hasHorizontalScroller = false
        scrollView.hasVerticalScroller = false
        scrollView.horizontalScrollElasticity = .none
        scrollView.verticalScrollElasticity = .none
        scrollView.autohidesScrollers = true
        scrollView.documentView = documentView
        addSubview(scrollView)

        documentView.onToggleCollageCueSelection = { [weak self] ordinal in
            self?.onToggleCollageCueSelection(ordinal)
        }
        documentView.onPresentSelectedTextActions = { [weak self] text, ordinal, pointInCue in
            self?.presentSelectedTextActions(
                text: text,
                ordinal: ordinal,
                pointInCue: pointInCue
            )
        }
        documentView.onDismissSelectedTextActions = { [weak self] in
            self?.dismissSelectedTextActions()
        }

        scrollbarView.appearanceMode = .inherited
        scrollbarView.presentationProvider = { [weak self] in
            self?.scrollbarMetrics.presentation
        }
        scrollbarView.allowsInteraction = { [weak self] in
            self?.allowsNativeScrollbarInput() == true
        }
        scrollbarView.onDrag = { [weak self] event in
            self?.handleScrollbarDrag(event)
        }
        scrollbarView.onDragStateChanged = { [weak self] isDragging in
            self?.handleScrollbarDraggingChanged(isDragging)
        }
        addSubview(scrollbarView)
        scrollAnimator.hostView = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    override func layout() {
        super.layout()
        let nextViewportSize = bounds.size
        if isScrollbarDragging,
           lastViewportSize != .zero,
           nextViewportSize != lastViewportSize {
            cancelActiveScrollbarDrag()
        }
        if lastViewportSize != .zero,
           nextViewportSize != lastViewportSize,
           !isMotionActive,
           let selectedOrdinal {
            fractionalOrdinal = CGFloat(selectedOrdinal)
        }
        lastViewportSize = nextViewportSize
        scrollView.frame = bounds
        scrollbarView.frame = bounds
        updateDocumentGeometry()
        if !isMotionActive {
            synchronizeFractionalOrdinalIfIdle()
        }
        updateScrollbarPresentation()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            Self.unregisterContainer(self)
            removeEventMonitor()
            dismissSelectedTextActions()
            resetWheelInteraction(requiresNewGesture: true)
        } else {
            Self.registerContainer(self)
            installEventMonitorIfNeeded()
        }
    }

    func update(
        contentAdapter: any PlaybackVirtualReelContentAdapter,
        selectedOrdinal: Int?,
        keyboardNavigationRequest: PlaybackSubtitleFocusKeyboardNavigationRequest?,
        reducesMotion: Bool,
        isInteractionEnabled: Bool,
        cancelsWheelMotion: Bool,
        collageSelectedCueIDs: Set<Int64>? = nil,
        collageCanSelectAnotherCue: Bool = true
    ) {
        isUpdatingFromRepresentable = true
        defer { isUpdatingFromRepresentable = false }
        let snapshot = contentAdapter.snapshot
        if let contentSnapshot,
           contentSnapshot.datasetID == snapshot.datasetID,
           (snapshot.generation < contentSnapshot.generation
               || (snapshot.generation == contentSnapshot.generation
                   && (
                       snapshot.revision < contentSnapshot.revision
                           || (snapshot.revision == contentSnapshot.revision
                               && snapshot != contentSnapshot)
                           || snapshot.totalCount != contentSnapshot.totalCount
                   ))) {
            rejectIncomingContentAdapter(contentAdapter)
            return
        }
        guard snapshot.isValid else {
            rejectIncomingContentAdapter(contentAdapter)
            return
        }
        let previousSnapshot = contentSnapshot
        let changesDataset = previousSnapshot.map {
            !$0.belongsToSameDataset(as: snapshot)
        } ?? false
        let activeTargetOrdinal = activeAnimatedTarget?.targetOrdinal
            ?? preciseGestureStartOrdinal
        let removesActiveTarget = activeTargetOrdinal.map {
            !snapshot.loadedOrdinalRange.contains($0)
        } ?? false
        if changesDataset || removesActiveTarget {
            cancelMotionForContentReplacement()
        }
        if changesDataset {
            contentAdapter.invalidateMeasurements()
            hasInitializedPosition = false
        }
        contentSnapshot = snapshot
        mountedContentAdapter = contentAdapter
        self.totalCount = snapshot.totalCount
        let previousSelectedOrdinal = self.selectedOrdinal
        if let selectedOrdinal, snapshot.totalCount > 0 {
            let resolvedSelectedOrdinal = min(
                max(0, selectedOrdinal),
                snapshot.totalCount - 1
            )
            if snapshot.loadedOrdinalRange.contains(resolvedSelectedOrdinal) {
                self.selectedOrdinal = resolvedSelectedOrdinal
            } else {
                self.selectedOrdinal = nil
            }
        } else {
            self.selectedOrdinal = nil
        }
        loadedOrdinalRange = snapshot.loadedOrdinalRange
        hasCompleteItemCollection = snapshot.isComplete
        self.reducesMotion = reducesMotion
        let wasInteractionEnabled = self.isInteractionEnabled
        self.isInteractionEnabled = isInteractionEnabled
        let wasInitialized = hasInitializedPosition
        let willBeginKeyboardNavigation = validPendingKeyboardNavigationToken(
            for: keyboardNavigationRequest
        ) != nil
        // A keyboard motion already in flight owns the reel: wheel and
        // scrollbar input are gated off, and repeating the cancel would put
        // the highlight back on the committed row mid-motion.
        if cancelsWheelMotion, activeAnimatedTarget?.isKeyboard != true {
            cancelActiveScrollbarDrag()
            resetWheelInteraction(
                requiresNewGesture: true,
                restoresSelectionImmediately: !willBeginKeyboardNavigation
            )
        } else if wasInteractionEnabled, !isInteractionEnabled {
            suspendWheelInputForSuppression()
        }
        documentView.updateContent(contentAdapter)
        documentView.updateCollageSelection(
            selectedCueIDs: collageSelectedCueIDs,
            canSelectAnotherCue: collageCanSelectAnotherCue
        )
        if !hasInitializedPosition,
           let selectedOrdinal = self.selectedOrdinal {
            fractionalOrdinal = CGFloat(selectedOrdinal)
            hasInitializedPosition = true
        } else if previousSelectedOrdinal != self.selectedOrdinal,
                  !isMotionActive,
                  !willBeginKeyboardNavigation,
                  let selectedOrdinal = self.selectedOrdinal {
            fractionalOrdinal = CGFloat(selectedOrdinal)
        }
        fractionalOrdinal = boundedLoadedFractionalOrdinal(fractionalOrdinal)
        updateDocumentGeometry()
        updateScrollbarPresentation()
        if changesDataset || !wasInitialized {
            documentView.setImmediateSelection(self.selectedOrdinal)
        } else if isScrollbarDragging, hasUncommittedScrollbarPreview {
            documentView.updateSelection(currentLayout.nearestOrdinal)
        } else if !isMotionActive, !willBeginKeyboardNavigation {
            documentView.updateSelection(self.selectedOrdinal)
            synchronizeFractionalOrdinalIfIdle()
        }
        handleKeyboardNavigation(
            keyboardNavigationRequest,
            reducesMotion: reducesMotion
        )
    }

    private func rejectIncomingContentAdapter(
        _ contentAdapter: any PlaybackVirtualReelContentAdapter
    ) {
        if let mountedContentAdapter,
           mountedContentAdapter === contentAdapter {
            resetForInvalidContent(contentAdapter)
        } else {
            contentAdapter.invalidate()
        }
    }

    private func resetForInvalidContent(
        _ contentAdapter: any PlaybackVirtualReelContentAdapter
    ) {
        cancelMotionForContentReplacement()
        if let mountedContentAdapter,
           mountedContentAdapter !== contentAdapter {
            contentAdapter.invalidate()
        }
        contentSnapshot = nil
        mountedContentAdapter = nil
        totalCount = 0
        selectedOrdinal = nil
        fractionalOrdinal = 0
        loadedOrdinalRange = 0..<0
        hasCompleteItemCollection = false
        hasInitializedPosition = false
        documentView.invalidate()
        updateDocumentGeometry()
        updateScrollbarPresentation()
    }

    private func cancelMotionForContentReplacement() {
        scrollAnimator.cancel()
        syncExternalScrollAnimatorState()
        cancelPreciseSettle()
        wheelState.reset(requiresNewGesture: true)
        activeAnimatedTarget = nil
        hasUncommittedScrollbarPreview = false
        preciseGestureStartOrdinal = nil
        documentView.setImmediateSelection(selectedOrdinal)
        if isScrollbarDragging {
            isScrollbarDragging = false
            onScrollbarDraggingChanged(false)
        }
        updateScrollbarInteractionAvailability()
        if reportedMotionActive {
            reportedMotionActive = false
            onMotionChanged(false)
        }
    }

    func invalidate() {
        if reportedMotionActive {
            onMotionChanged(false)
        }
        onCommitSelection = { _ in false }
        onToggleCollageCueSelection = { _ in }
        onCopySelectedText = { _ in }
        onSearchSelectedText = { _ in }
        allowsNativeWheelInput = { false }
        allowsNativeScrollbarInput = { false }
        if isScrollbarDragging {
            onScrollbarDraggingChanged(false)
        }
        onScrollbarDraggingChanged = { _ in }
        onMotionChanged = { _ in }
        scrollAnimator.cancel()
        syncExternalScrollAnimatorState()
        cancelPreciseSettle()
        dismissSelectedTextActions(deferred: true)
        removeEventMonitor()
        wheelState.reset()
        activeAnimatedTarget = nil
        hasUncommittedScrollbarPreview = false
        preciseGestureStartOrdinal = nil
        scrollbarView.onDrag = { _ in }
        scrollbarView.onDragStateChanged = nil
        scrollbarView.presentationProvider = { nil }
        scrollbarView.allowsInteraction = { false }
        scrollbarView.isPresented = false
        isScrollbarDragging = false
        lastViewportSize = .zero
        reportedMotionActive = false
        contentSnapshot = nil
        mountedContentAdapter = nil
        selectedOrdinal = nil
        fractionalOrdinal = 0
        loadedOrdinalRange = 0..<0
        totalCount = 0
        hasCompleteItemCollection = false
        hasInitializedPosition = false
        lastHandledKeyboardToken = nil
        lastHandledKeyboardSequence = 0
        isInteractionEnabled = false
        documentView.invalidate()
        scrollView.documentView = nil
    }

    func updateDocumentGeometry() {
        let layout = PlaybackSubtitleFocusVirtualReelLayout(
            viewportSize: scrollView.contentSize,
            totalCount: totalCount,
            loadedOrdinalRange: loadedOrdinalRange,
            fractionalOrdinal: fractionalOrdinal,
            usesFullWidth: documentView.isEditingCollage
        )
        documentView.updateLocalLayout(layout)
        if documentView.frame.size != layout.viewportSize {
            documentView.frame = CGRect(origin: .zero, size: layout.viewportSize)
        }
        if scrollView.contentView.bounds.origin != .zero {
            scrollView.contentView.scroll(to: .zero)
        }
        repositionSelectedTextMenu()
    }

    func synchronizeFractionalOrdinalIfIdle() {
        guard !isMotionActive,
              let selectedOrdinal
        else {
            return
        }
        setFractionalOrdinal(CGFloat(selectedOrdinal))
    }

    var currentLayout: PlaybackSubtitleFocusVirtualReelLayout {
        PlaybackSubtitleFocusVirtualReelLayout(
            viewportSize: scrollView.contentSize,
            totalCount: totalCount,
            loadedOrdinalRange: loadedOrdinalRange,
            fractionalOrdinal: fractionalOrdinal,
            usesFullWidth: documentView.isEditingCollage
        )
    }

    var scrollbarMetrics: PlaybackSubtitleFocusNativeScrollbarMetrics {
        PlaybackSubtitleFocusNativeScrollbarMetrics(
            totalCount: totalCount,
            fractionalOrdinal: fractionalOrdinal,
            visibleCueCapacity: documentView.visibleCueCenterCapacity
        )
    }

    func updateScrollbarPresentation() {
        scrollbarView.isPresented = scrollbarMetrics.presentation.vertical != nil
        updateScrollbarInteractionAvailability()
        scrollbarView.scrollbarMetricsDidChange()
    }
}

final class PlaybackSubtitleFocusNativeScrollView: NSScrollView {
    override func scrollWheel(with event: NSEvent) {
        nextResponder?.scrollWheel(with: event)
    }
}

final class PlaybackSubtitleFocusNativeScrollbarView: TableScrollbarOverlayView {
    var allowsInteraction: () -> Bool = { false }
    var acceptsInteraction = false

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard acceptsInteraction, allowsInteraction() else {
            return nil
        }
        return super.hitTest(point)
    }
}
