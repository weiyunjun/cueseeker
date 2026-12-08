import AppKit
import CueSeekerCore

final class PlaybackSubtitleFocusReelContainerView: NSView {
    private struct ContentToken: Equatable {
        let datasetID: AnyHashable
        let generation: UInt64
    }

    private struct AnimatedScrollTarget: Equatable {
        let targetOrdinal: Int, targetScrollPosition: CGFloat, contentGeneration: UInt64, isKeyboard: Bool
    }

    struct WeakReelContainerBox {
        weak var value: PlaybackSubtitleFocusReelContainerView?
    }

    static var registeredContainers: [WeakReelContainerBox] = []

    var onCommitSelection: (PlaybackVirtualReelSelectionCommit) -> Bool = { _ in false }
    var onToggleCollageCueSelection: (Int) -> Void = { _ in }
    var onCopySelectedText: (String) -> Void = { _ in }
    var onSearchSelectedText: (String) -> Void = { _ in }
    var allowsNativeWheelInput: () -> Bool = { false }
    var allowsNativeScrollbarInput: () -> Bool = { false }
    var onScrollbarDraggingChanged: (Bool) -> Void = { _ in }
    var onMotionChanged: (Bool) -> Void = { _ in }
    /// The registry whose gate handles the selected-text menu's events, and
    /// which layer this reel's menu belongs to.
    var interfaceLayers: InterfaceLayerRegistry?
    var menuOwner: InterfaceLayer = .playbackOverlay {
        didSet {
            guard oldValue != menuOwner else { return }
            needsLayout = true
        }
    }

    private static let playbackOverlayTopViewportInset = WorkbenchControlMetrics.redesignSpacing5
    private static let standardVerticalViewportInset = WorkbenchControlMetrics.redesignSpacing3

    private var topViewportInset: CGFloat {
        menuOwner == .playbackOverlay
            ? Self.playbackOverlayTopViewportInset
            : Self.standardVerticalViewportInset
    }

    private let scrollView = PlaybackSubtitleFocusNativeScrollView()
    let documentView = PlaybackSubtitleFocusReelDocumentView()
    private let scrollbarView = PlaybackSubtitleFocusNativeScrollbarView()
    weak var selectedTextMenuController: PlaybackSelectedTextMenuHostController?
    private(set) var isUpdatingFromRepresentable = false
    var isSelectedTextMenuOpen: Bool { selectedTextMenuController?.presentation != nil }
    var isScrollbarInteractionFrozen: Bool {
        get { scrollbarView.isInteractionFrozen }
        set { scrollbarView.isInteractionFrozen = newValue }
    }
    private(set) var mountedContentAdapter: PlaybackCueResultReelAdapter?
    private var contentSnapshot: PlaybackVirtualReelSnapshot?
    private var totalCount = 0
    private var selectedOrdinal: Int?
    private var fractionalOrdinal: CGFloat = 0
    private var hasInitializedPosition = false
    private var loadedOrdinalRange: Range<Int> = 0..<0
    private(set) var isInteractionEnabled = true
    private var reducesMotion = false
    private var hasCompleteItemCollection = false
    private var lastViewportSize: CGSize = .zero
    private var lastHandledKeyboardToken: ContentToken?
    private var lastHandledKeyboardSequence = 0
    private var activeAnimatedTarget: AnimatedScrollTarget?
    private var activePixelScrollOffset: CGFloat?
    private var pendingPlannedKeyboardStep: (token: ContentToken, step: PlaybackVirtualReelStepTarget)?
    private var resizeAnchor: PlaybackVirtualReelResizeAnchor?
    private var lastPresentationStyleToken: AnyHashable?
    private var preDragRestoreState: (ordinal: Int, scrollPosition: CGFloat)?
    private var hasUncommittedScrollbarPreview = false
    private var preciseGestureStartOrdinal: Int?
    private var wheelState = PlaybackSubtitleFocusNativeWheelState()
    private var preciseSettleTask: Task<Void, Never>?
    nonisolated(unsafe) private var eventMonitor: Any?
    private var isScrollbarDragging = false
    private var reportedMotionActive = false
    private var lastScrollbarPresentation: TableScrollbarPresentation?
    private lazy var scrollAnimator: PlaybackSubtitleFocusReelPositionAnimator = {
        let animator = PlaybackSubtitleFocusReelPositionAnimator(
            onUpdate: { [weak self] position in self?.handleScrollAnimatorTick(position: position) },
            onCompletion: { [weak self] in self?.completeAnimatedScroll() }
        )
        animator.hostView = self
        return animator
    }()

    override var isFlipped: Bool { true }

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
            self?.presentSelectedTextActions(text: text, ordinal: ordinal, pointInCue: pointInCue)
        }
        documentView.onDismissSelectedTextActions = { [weak self] in
            self?.dismissSelectedTextActions()
        }
        documentView.onDragAutoScrollBy = { [weak self] in self?.scrollByTextDrag(pixelDelta: $0) ?? 0 }
        documentView.onDragAutoScrollEnded = { [weak self] in self?.captureResizeAnchor() }
        documentView.isDiagnosticsActive = { [weak self] in
            guard let self, self.window != nil else { return false }
            let layers = self.interfaceLayers ?? (self.window as? CueSeekerWindow)?.interfaceLayers
            return layers?.isCovered(self.menuOwner) != true
        }

        scrollbarView.appearanceMode = .inherited
        scrollbarView.presentationProvider = { [weak self] in self?.scrollbarPresentation }
        scrollbarView.allowsInteraction = { [weak self] in self?.allowsNativeScrollbarInput() == true }
        scrollbarView.onDrag = { [weak self] event in self?.handleScrollbarDrag(event) }
        scrollbarView.onDragStateChanged = { [weak self] isDragging in
            self?.handleScrollbarDraggingChanged(isDragging)
        }
        addSubview(scrollbarView)
        scrollAnimator.hostView = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        let nextViewportSize = bounds.size
        let didResize = lastViewportSize != .zero && nextViewportSize != lastViewportSize
        if isScrollbarDragging, didResize {
            cancelActiveScrollbarDrag()
        }
        lastViewportSize = nextViewportSize
        let topInset = min(topViewportInset, max(0, bounds.height / 2))
        let bottomInset = min(
            Self.standardVerticalViewportInset,
            max(0, bounds.height - topInset)
        )
        let scrollFrame = CGRect(
            x: bounds.minX,
            y: bounds.minY + topInset,
            width: max(0, bounds.width),
            height: max(0, bounds.height - topInset - bottomInset)
        )
        if scrollView.frame != scrollFrame {
            scrollView.frame = scrollFrame
            scrollView.tile()
        }
        if scrollbarView.frame != bounds {
            scrollbarView.frame = bounds
        }
        if didResize, !isMotionActive { restoreResizeAnchorIfNeeded() }
        updateDocumentGeometry()
        if !didResize, resizeAnchor == nil { captureResizeAnchor() }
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
        contentAdapter: PlaybackCueResultReelAdapter,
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
                   && (snapshot.revision < contentSnapshot.revision
                       || (snapshot.revision == contentSnapshot.revision && snapshot != contentSnapshot)
                       || (contentSnapshot.isComplete && !snapshot.isComplete)
                       || (snapshot.totalCount != contentSnapshot.totalCount
                           && (contentSnapshot.isComplete || snapshot.totalCount < contentSnapshot.totalCount)))))
        {
            rejectIncomingContentAdapter(contentAdapter)
            return
        }
        guard snapshot.isValid else {
            rejectIncomingContentAdapter(contentAdapter)
            return
        }
        let previousSnapshot = contentSnapshot
        let changesDataset = previousSnapshot.map { !$0.belongsToSameDataset(as: snapshot) } ?? false
        let activeTargetOrdinal = activeAnimatedTarget?.targetOrdinal ?? preciseGestureStartOrdinal
        let removesActiveTarget = activeTargetOrdinal.map { !snapshot.loadedOrdinalRange.contains($0) } ?? false
        if changesDataset || removesActiveTarget {
            cancelMotionForContentReplacement()
        }
        if changesDataset {
            contentAdapter.invalidateMeasurements()
            hasInitializedPosition = false
            resizeAnchor = nil
        }
        if lastPresentationStyleToken != nil && lastPresentationStyleToken != contentAdapter.presentationStyleToken {
            resizeAnchor = nil
        }
        lastPresentationStyleToken = contentAdapter.presentationStyleToken
        contentSnapshot = snapshot
        mountedContentAdapter = contentAdapter
        self.totalCount = snapshot.totalCount
        let previousSelectedOrdinal = self.selectedOrdinal
        if let selectedOrdinal, snapshot.totalCount > 0 {
            let resolvedSelectedOrdinal = min(max(0, selectedOrdinal), snapshot.totalCount - 1)
            self.selectedOrdinal = snapshot.loadedOrdinalRange.contains(resolvedSelectedOrdinal)
                ? resolvedSelectedOrdinal
                : nil
        } else {
            self.selectedOrdinal = nil
        }
        loadedOrdinalRange = snapshot.loadedOrdinalRange
        hasCompleteItemCollection = snapshot.isComplete
        self.reducesMotion = reducesMotion
        let wasInteractionEnabled = self.isInteractionEnabled
        self.isInteractionEnabled = isInteractionEnabled
        let wasInitialized = hasInitializedPosition
        let willBeginKeyboardNavigation = validPendingKeyboardNavigationToken(for: keyboardNavigationRequest) != nil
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
        let didUpdateExternalSelection = previousSelectedOrdinal != self.selectedOrdinal
            && !isMotionActive
            && !willBeginKeyboardNavigation
            && self.selectedOrdinal != nil
        if !hasInitializedPosition, let selectedOrdinal = self.selectedOrdinal {
            fractionalOrdinal = CGFloat(selectedOrdinal)
            hasInitializedPosition = true
        } else if didUpdateExternalSelection, let selectedOrdinal = self.selectedOrdinal {
            fractionalOrdinal = CGFloat(selectedOrdinal)
        }
        fractionalOrdinal = boundedLoadedFractionalOrdinal(fractionalOrdinal)
        updateDocumentGeometry()
        if (didUpdateExternalSelection || resizeAnchor == nil), !willBeginKeyboardNavigation {
            captureResizeAnchor()
        }
        updateScrollbarPresentation()
        if changesDataset || !wasInitialized {
            documentView.setImmediateSelection(self.selectedOrdinal)
        } else if isScrollbarDragging, hasUncommittedScrollbarPreview {
            documentView.updateSelection(focusedOrdinalForCurrentScroll)
        } else if !isMotionActive, !willBeginKeyboardNavigation {
            documentView.updateSelection(self.selectedOrdinal)
        }
        handleKeyboardNavigation(keyboardNavigationRequest, reducesMotion: reducesMotion)
    }

    private func rejectIncomingContentAdapter(_ contentAdapter: PlaybackCueResultReelAdapter) {
        if let mountedContentAdapter, mountedContentAdapter === contentAdapter {
            resetForInvalidContent(contentAdapter)
        } else {
            contentAdapter.invalidate()
        }
    }

    private func resetForInvalidContent(_ contentAdapter: PlaybackCueResultReelAdapter) {
        cancelMotionForContentReplacement()
        if let mountedContentAdapter, mountedContentAdapter !== contentAdapter {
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
        resizeAnchor = nil
        lastPresentationStyleToken = nil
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
        pendingPlannedKeyboardStep = nil
        preDragRestoreState = nil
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
        pendingPlannedKeyboardStep = nil
        resizeAnchor = nil
        lastPresentationStyleToken = nil
        preDragRestoreState = nil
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
        lastScrollbarPresentation = nil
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
        documentView.isDiagnosticsActive = { false }
        documentView.invalidate()
        scrollView.documentView = nil
    }

    private func updateDocumentGeometry() {
        let layout = currentLayout
        let didUpdateLayout = documentView.updateLocalLayout(layout)
        let frameChanged = documentView.frame.size != layout.viewportSize
        if frameChanged {
            documentView.frame = CGRect(origin: .zero, size: layout.viewportSize)
        }
        if scrollView.contentView.bounds.origin != .zero {
            scrollView.contentView.scroll(to: .zero)
        }
        if didUpdateLayout || frameChanged {
            repositionSelectedTextMenu()
        }
    }

    private var currentLayout: PlaybackVirtualReelLayout {
        layout(at: fractionalOrdinal)
    }

    private func layout(at position: CGFloat) -> PlaybackVirtualReelLayout {
        PlaybackVirtualReelLayout(
            viewportSize: scrollView.contentSize,
            totalCount: totalCount,
            loadedOrdinalRange: loadedOrdinalRange,
            fractionalOrdinal: position,
            usesFullWidth: documentView.isEditingCollage
        )
    }

    private var focusedOrdinalForCurrentScroll: Int {
        documentView.currentReelLayout.focusedOrdinal(in: documentView.placements, edgeClampShift: documentView.edgeClampShift)
    }

    private var isLastItemOversized: Bool {
        documentView.currentReelLayout.hasLastEnd
            && documentView.placements.last.map { $0.ordinal == totalCount - 1 && $0.extent.isOversized } == true
    }

    private var scrollbarMetrics: PlaybackSubtitleFocusNativeScrollbarMetrics {
        documentView.currentReelLayout.scrollbarMetrics(for: documentView.placements)
    }

    private func effectiveVisualScrollPosition(at position: CGFloat) -> CGFloat {
        let activeLayout = documentView.currentReelLayout
        if abs(position - fractionalOrdinal) <= 0.000_001 && activeLayout == currentLayout {
            return activeLayout.effectiveVisualScrollPosition(edgeClampShift: documentView.edgeClampShift, extent: { documentView.measurement(at: $0, layout: activeLayout) })
        }
        let probe = layout(at: position)
        let (_, shift) = probe.resolveLayout(itemID: { mountedContentAdapter?.itemID(at: $0) }, extent: { documentView.measurement(at: $0, layout: probe) })
        return probe.effectiveVisualScrollPosition(edgeClampShift: shift, extent: { documentView.measurement(at: $0, layout: probe) })
    }

    private func nextDiscreteStep(fromOrdinal ordinal: Int, scrollPosition: CGFloat, direction: SubtitleFocusNavigationDirection) -> PlaybackVirtualReelStepTarget? {
        let probe = layout(at: scrollPosition)
        return probe.nextDiscreteStep(
            fromOrdinal: ordinal, direction: direction,
            itemID: { mountedContentAdapter?.itemID(at: $0) },
            extent: { documentView.measurement(at: $0, layout: probe) },
            lineBands: { documentView.lineBands(at: $0, in: probe) }
        )
    }

    func matchesMountedDataset(datasetID: AnyHashable, generation: UInt64) -> Bool {
        contentSnapshot?.datasetID == datasetID && contentSnapshot?.generation == generation
    }

    private var scrollbarPresentation: TableScrollbarPresentation {
        guard hasCompleteItemCollection else {
            return TableScrollbarPresentation()
        }
        return scrollbarMetrics.presentation
    }

    private func updateScrollbarPresentation() {
        let nextPresentation = scrollbarPresentation
        let nextPresented = nextPresentation.vertical != nil
        updateScrollbarInteractionAvailability()
        guard scrollbarView.isPresented != nextPresented
                || lastScrollbarPresentation != nextPresentation
        else {
            return
        }
        lastScrollbarPresentation = nextPresentation
        scrollbarView.isPresented = nextPresented
        scrollbarView.scrollbarMetricsDidChange()
    }

    // MARK: - Resize Anchor & Text Drag Auto-Scroll

    private func captureResizeAnchor() {
        guard hasInitializedPosition, !isMotionActive, !documentView.placements.isEmpty,
              scrollView.contentSize.width > 0, scrollView.contentSize.height > 0,
              window?.inLiveResize != true, (window as? CueSeekerWindow)?.isSizeTransitionFrozen() != true
        else { return }
        let activeLayout = documentView.currentReelLayout
        resizeAnchor = activeLayout.captureResizeAnchor(
            selectedOrdinal: selectedOrdinal, placements: documentView.placements,
            edgeClampShift: documentView.edgeClampShift, lineBands: { documentView.lineBands(at: $0, in: activeLayout) }
        )
    }

    private func restoreResizeAnchorIfNeeded() {
        guard let anchor = resizeAnchor, hasInitializedPosition, scrollView.contentSize.width > 0, scrollView.contentSize.height > 0 else { return }
        let target = currentLayout
        if let restored = target.restoredFractionalOrdinal(
            for: anchor, itemID: { mountedContentAdapter?.itemID(at: $0) },
            extent: { documentView.measurement(at: $0, layout: target) }, lineBands: { documentView.lineBands(at: $0, in: target) }
        ) { fractionalOrdinal = boundedLoadedFractionalOrdinal(restored) }
    }

    private func scrollByTextDrag(pixelDelta: CGFloat) -> CGFloat {
        guard abs(pixelDelta) > 0.001, !isMotionActive else { return 0 }
        let previous = fractionalOrdinal
        setFractionalOrdinal(documentView.fractionalOrdinal(
            afterMovingBy: pixelDelta, from: effectiveVisualScrollPosition(at: fractionalOrdinal), restrictsToPlacements: false
        ))
        return abs(fractionalOrdinal - previous) > 0.000_001 ? pixelDelta : 0
    }

    // MARK: - Keyboard Navigation Animation

    private func planningOrigin() -> (token: ContentToken, ordinal: Int, pos: CGFloat, changed: Bool)? {
        guard let snapshot = contentSnapshot, !isScrollbarDragging, preciseGestureStartOrdinal == nil,
              activeAnimatedTarget == nil || activeAnimatedTarget?.isKeyboard == true,
              !loadedOrdinalRange.isEmpty, scrollView.contentSize.width > 0, scrollView.contentSize.height > 0
        else { return nil }
        let token = ContentToken(datasetID: snapshot.datasetID, generation: snapshot.generation)
        if let pending = pendingPlannedKeyboardStep, pending.token == token {
            return (token, pending.step.ordinal, pending.step.scrollPosition, pending.step.changesFocus)
        }
        if let active = activeAnimatedTarget, active.contentGeneration == snapshot.generation {
            return (token, active.targetOrdinal, active.targetScrollPosition, false)
        }
        return selectedOrdinal.map { (token, $0, fractionalOrdinal, false) }
    }

    func planKeyboardStep(direction: SubtitleFocusNavigationDirection) -> Int? {
        guard let origin = planningOrigin(),
              let step = nextDiscreteStep(fromOrdinal: origin.ordinal, scrollPosition: origin.pos, direction: direction)
        else { return nil }
        pendingPlannedKeyboardStep = (origin.token, PlaybackVirtualReelStepTarget(ordinal: step.ordinal, scrollPosition: step.scrollPosition, changesFocus: origin.changed || step.changesFocus))
        return step.ordinal
    }

    func planCollageJump(to ordinal: Int) -> Int? {
        guard let origin = planningOrigin(), loadedOrdinalRange.contains(ordinal) else { return nil }
        if origin.ordinal == ordinal {
            if pendingPlannedKeyboardStep != nil || activeAnimatedTarget != nil {
                guard abs(origin.pos - CGFloat(ordinal)) > 0.000_001 else { return nil }
            } else if let placement = documentView.placements.first(where: { $0.ordinal == ordinal }),
                      !(placement.extent.isOversized ? abs(placement.rect.minY) > 0.5 : (placement.rect.minY < -0.5 || placement.rect.maxY > scrollView.contentSize.height + 0.5)) {
                return nil
            }
        }
        pendingPlannedKeyboardStep = (origin.token, PlaybackVirtualReelStepTarget(ordinal: ordinal, scrollPosition: CGFloat(ordinal), changesFocus: origin.changed || origin.ordinal != ordinal))
        return ordinal
    }

    private func syncExternalScrollAnimatorState() {
        documentView.isDrivenByExternalScrollAnimator = scrollAnimator.hasActiveTimer
    }

    private func handleScrollAnimatorTick(position: CGFloat) {
        if let lastOffset = activePixelScrollOffset {
            activePixelScrollOffset = position
            if abs(position - lastOffset) > 0.000_001 {
                setFractionalOrdinal(documentView.fractionalOrdinal(afterMovingBy: position - lastOffset, from: fractionalOrdinal, restrictsToPlacements: false))
            }
        } else {
            setFractionalOrdinal(position)
        }
        documentView.stepFocusTransitions(at: ProcessInfo.processInfo.systemUptime)
    }

    private func validPendingKeyboardNavigationToken(for request: PlaybackSubtitleFocusKeyboardNavigationRequest?) -> ContentToken? {
        guard let request, let contentSnapshot,
              AnyHashable(request.contentDatasetID) == contentSnapshot.datasetID,
              request.contentGeneration == contentSnapshot.generation,
              request.targetOrdinal >= 0, request.targetOrdinal < totalCount,
              loadedOrdinalRange.contains(request.targetOrdinal)
        else { return nil }
        let token = ContentToken(datasetID: contentSnapshot.datasetID, generation: request.contentGeneration)
        return request.sequence > (lastHandledKeyboardToken == token ? lastHandledKeyboardSequence : 0) ? token : nil
    }

    private func handleKeyboardNavigation(_ request: PlaybackSubtitleFocusKeyboardNavigationRequest?, reducesMotion: Bool) {
        guard let request, let snapshot = contentSnapshot, let token = validPendingKeyboardNavigationToken(for: request) else { return }
        lastHandledKeyboardToken = token
        lastHandledKeyboardSequence = request.sequence
        cancelPreciseSettle()
        wheelState.finishPreciseGesture()
        preciseGestureStartOrdinal = nil
        let planned = pendingPlannedKeyboardStep
        pendingPlannedKeyboardStep = nil

        let currentOrdinal = activeAnimatedTarget?.targetOrdinal ?? selectedOrdinal ?? request.targetOrdinal
        let resolved: (pos: CGFloat, focus: Bool)
        if let planned, planned.token == token, planned.step.ordinal == request.targetOrdinal {
            resolved = (planned.step.scrollPosition, planned.step.changesFocus)
        } else if abs(request.targetOrdinal - currentOrdinal) <= 1,
                  let step = nextDiscreteStep(fromOrdinal: currentOrdinal, scrollPosition: activeAnimatedTarget?.targetScrollPosition ?? fractionalOrdinal, direction: request.direction),
                  step.ordinal == request.targetOrdinal {
            resolved = (step.scrollPosition, step.changesFocus)
        } else {
            resolved = (CGFloat(request.targetOrdinal), request.targetOrdinal != currentOrdinal)
        }
        startAnimatedScroll(
            to: AnimatedScrollTarget(targetOrdinal: request.targetOrdinal, targetScrollPosition: resolved.pos, contentGeneration: snapshot.generation, isKeyboard: true),
            beginsNavigationSelection: resolved.focus
        )
    }

    private func startAnimatedScroll(to target: AnimatedScrollTarget, beginsNavigationSelection: Bool) {
        let wasRunning = scrollAnimator.isRunning, previousPixelOffset = activePixelScrollOffset
        activeAnimatedTarget = target
        if beginsNavigationSelection { documentView.beginNavigationSelection(target.targetOrdinal, reducesMotion: reducesMotion) }
        else { documentView.updateSelection(target.targetOrdinal) }
        updateMotionGatingAndNotify()

        let duration = PlaybackSubtitleFocusMetrics.resolvedReelTransitionDuration(reducesMotion: reducesMotion)
        let startPos = effectiveVisualScrollPosition(at: fractionalOrdinal), endPos = effectiveVisualScrollPosition(at: target.targetScrollPosition)
        let activeLayout = documentView.currentReelLayout
        if let pixelDelta = activeLayout.pixelTravel(from: startPos, to: endPos, extent: { documentView.measurement(at: $0, layout: activeLayout) }) {
            if abs(startPos - fractionalOrdinal) > 0.000_001 { fractionalOrdinal = startPos }
            let base = (wasRunning ? previousPixelOffset : nil) ?? { if wasRunning { scrollAnimator.cancel() }; return 0 }()
            activePixelScrollOffset = base
            scrollAnimator.retarget(from: base, to: base + pixelDelta, duration: duration)
        } else {
            if wasRunning, previousPixelOffset != nil { scrollAnimator.cancel() }
            activePixelScrollOffset = nil
            scrollAnimator.retarget(from: fractionalOrdinal, to: target.targetScrollPosition, duration: duration)
        }
        syncExternalScrollAnimatorState()
    }

    private func completeAnimatedScroll() {
        syncExternalScrollAnimatorState()
        guard let activeTarget = activeAnimatedTarget, activeTarget.contentGeneration == contentSnapshot?.generation else {
            activeAnimatedTarget = nil
            updateMotionGatingAndNotify()
            return
        }
        let targetOrdinal = activeTarget.targetOrdinal, targetPosition = activeTarget.targetScrollPosition
        let didCommit = selectionCommit(for: targetOrdinal).map(onCommitSelection) ?? false
        activeAnimatedTarget = nil
        if didCommit {
            selectedOrdinal = targetOrdinal
            setFractionalOrdinal(targetPosition)
            captureResizeAnchor()
        } else if selectedOrdinal != nil {
            documentView.setImmediateSelection(selectedOrdinal)
        } else {
            restoreSelectedSelection()
        }
        updateMotionGatingAndNotify()
    }

    // MARK: - Custom Scrollbar Drag

    private func updateScrollbarInteractionAvailability() {
        scrollbarView.acceptsInteraction = isInteractionEnabled
            && hasCompleteItemCollection
            && selectedOrdinal != nil
            && activeAnimatedTarget == nil
            && preciseGestureStartOrdinal == nil
    }

    private func cancelActiveScrollbarDrag() {
        guard isScrollbarDragging else { return }
        let restoresPresentation = scrollbarPresentation.vertical != nil
        scrollbarView.isPresented = false
        if isScrollbarDragging {
            handleScrollbarDrag(TableScrollbarDragEvent(
                axis: .vertical,
                phase: .cancelled,
                positionFraction: scrollbarMetrics.presentation.vertical?.positionFraction ?? 0
            ))
            handleScrollbarDraggingChanged(false)
        }
        scrollbarView.isPresented = restoresPresentation
    }

    private func setFractionalOrdinal(_ position: CGFloat, refreshesScrollbar: Bool = true) {
        let boundedPosition = boundedLoadedFractionalOrdinal(position)
        guard abs(fractionalOrdinal - boundedPosition) > 0.000_001 else {
            if refreshesScrollbar {
                updateScrollbarPresentation()
            }
            return
        }
        fractionalOrdinal = boundedPosition
        updateDocumentGeometry()
        if refreshesScrollbar {
            updateScrollbarPresentation()
        }
    }

    private func handleScrollbarDraggingChanged(_ isDragging: Bool) {
        guard isScrollbarDragging != isDragging else { return }
        if isDragging {
            guard scrollbarView.acceptsInteraction, allowsNativeScrollbarInput() else { return }
            resetWheelInteraction(requiresNewGesture: true, restoresSelectionImmediately: false)
            pendingPlannedKeyboardStep = nil
            preDragRestoreState = selectedOrdinal.map { ($0, fractionalOrdinal) }
            hasUncommittedScrollbarPreview = false
            isScrollbarDragging = true
            onScrollbarDraggingChanged(true)
            updateMotionGatingAndNotify()
        } else {
            isScrollbarDragging = false
            onScrollbarDraggingChanged(false)
            if hasUncommittedScrollbarPreview {
                restoreSelectedSelection()
            }
            preDragRestoreState = nil
            updateMotionGatingAndNotify()
            updateScrollbarPresentation()
        }
    }

    private func handleScrollbarDrag(_ event: TableScrollbarDragEvent) {
        guard event.axis == .vertical, hasCompleteItemCollection, isScrollbarDragging else { return }
        switch event.phase {
        case .began:
            break
        case .changed:
            if applyScrollbarPositionFraction(event.positionFraction, refreshesScrollbar: false) {
                hasUncommittedScrollbarPreview = true
            }
        case .ended:
            hasUncommittedScrollbarPreview = false
            if applyScrollbarPositionFraction(event.positionFraction, refreshesScrollbar: true) {
                preDragRestoreState = nil
                settleContinuousScroll()
            }
        case .cancelled:
            if activeAnimatedTarget?.isKeyboard != true {
                scrollAnimator.cancel()
                syncExternalScrollAnimatorState()
                activeAnimatedTarget = nil
            }
            restoreSelectedSelection()
            updateMotionGatingAndNotify()
        }
    }

    private func applyFractionalMovementSelection(previous previousFractionalOrdinal: CGFloat) {
        let didMove = abs(fractionalOrdinal - previousFractionalOrdinal) > 0.000_001
        let focused = focusedOrdinalForCurrentScroll
        let staysInsideOversized = focused == documentView.currentSelectedOrdinal
            && documentView.placements.first(where: { $0.ordinal == focused })?.extent.isOversized == true
        if didMove && !staysInsideOversized {
            documentView.beginNavigationSelection(focused, reducesMotion: reducesMotion)
        } else {
            documentView.updateSelection(focused)
        }
    }

    private func applyScrollbarPositionFraction(_ positionFraction: CGFloat, refreshesScrollbar: Bool) -> Bool {
        let wasLastOversized = isLastItemOversized
        let position = scrollbarMetrics.fractionalOrdinal(for: positionFraction)
        let targetOrdinal = min(max(0, Int(floor(position))), max(0, totalCount - 1))
        guard loadedOrdinalRange.contains(targetOrdinal) else { return false }
        let previousFractionalOrdinal = fractionalOrdinal
        setFractionalOrdinal(position, refreshesScrollbar: refreshesScrollbar)
        if !wasLastOversized && isLastItemOversized {
            setFractionalOrdinal(scrollbarMetrics.fractionalOrdinal(for: positionFraction), refreshesScrollbar: refreshesScrollbar)
        }
        applyFractionalMovementSelection(previous: previousFractionalOrdinal)
        return true
    }

    private func restoreSelectedSelection() {
        hasUncommittedScrollbarPreview = false
        let restoredOrdinal = preDragRestoreState?.ordinal ?? selectedOrdinal
        let restoredPosition = preDragRestoreState?.scrollPosition
        preDragRestoreState = nil
        guard let targetOrdinal = restoredOrdinal, loadedOrdinalRange.contains(targetOrdinal) else {
            selectedOrdinal = nil
            documentView.setImmediateSelection(nil)
            updateScrollbarPresentation()
            return
        }
        fractionalOrdinal = boundedLoadedFractionalOrdinal(restoredPosition ?? CGFloat(targetOrdinal))
        hasInitializedPosition = true
        documentView.setImmediateSelection(targetOrdinal)
        updateDocumentGeometry()
        updateScrollbarPresentation()
    }

    private func settleContinuousScroll() {
        guard let snapshot = contentSnapshot else { return }
        let targetOrdinal = focusedOrdinalForCurrentScroll
        if documentView.currentReelLayout.shouldStayInPlaceOnSettle(placements: documentView.placements, edgeClampShift: documentView.edgeClampShift) {
            if selectionCommit(for: targetOrdinal).map(onCommitSelection) == true {
                selectedOrdinal = targetOrdinal
                documentView.updateSelection(targetOrdinal)
                captureResizeAnchor()
            } else {
                restoreSelectedSelection()
            }
            updateMotionGatingAndNotify()
            return
        }
        startAnimatedScroll(
            to: AnimatedScrollTarget(targetOrdinal: targetOrdinal, targetScrollPosition: CGFloat(targetOrdinal), contentGeneration: snapshot.generation, isKeyboard: false),
            beginsNavigationSelection: false
        )
    }

    // MARK: - Wheel Event Monitor & Settle

    private func installEventMonitorIfNeeded() {
        guard eventMonitor == nil else { return }
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self,
                  let window = self.window,
                  event.window === window,
                  !self.isHiddenOrHasHiddenAncestor,
                  (window as? CueSeekerWindow)?.isSizeTransitionFrozen() != true
            else {
                return event
            }
            let point = self.convert(event.locationInWindow, from: nil)
            let isInside = self.bounds.contains(point)
            // An open menu hands the wheel to the menu gate, which bans
            // scrolling for the whole window and leaves the menu its own.
            if self.interfaceLayers?.menuGate.bansScrolling == true {
                return event
            }
            guard self.allowsNativeWheelInput(),
                  self.interfaceLayers?.isCovered(self.menuOwner) != true
            else {
                if self.isWheelMotionActive {
                    self.suspendWheelInputForSuppression()
                    return nil
                }
                return event
            }
            let sample = PlaybackSubtitleFocusScrollSample(
                deltaY: event.scrollingDeltaY,
                isPrecise: event.hasPreciseScrollingDeltas,
                phase: Self.scrollPhase(from: event.phase),
                momentumPhase: Self.scrollPhase(from: event.momentumPhase),
                isInside: isInside
            )
            let output = self.wheelState.consume(sample, isEnabled: self.isInteractionEnabled)
            guard output.shouldConsume else {
                return event
            }
            PointerHoverScrollState.shared.noteScrolled()
            self.handleWheelOutput(output)
            return nil
        }
    }

    private func removeEventMonitor() {
        guard let eventMonitor else { return }
        NSEvent.removeMonitor(eventMonitor)
        self.eventMonitor = nil
    }

    private func handleWheelOutput(_ output: PlaybackSubtitleFocusNativeWheelOutput) {
        switch output.mode {
        case .none:
            break
        case .discrete(let direction, let stepCount):
            handleDiscreteWheel(direction: direction, stepCount: stepCount)
        case .precise(let deltaY, let beginsGesture):
            handlePreciseWheel(deltaY: deltaY, beginsGesture: beginsGesture)
        }
        switch output.settleDirective {
        case .none: break
        case .cancel: cancelPreciseSettle()
        case .debounce: schedulePreciseSettle()
        case .immediate: settlePreciseWheel()
        }
    }

    private func handleDiscreteWheel(direction: SubtitleFocusNavigationDirection, stepCount: Int) {
        cancelPreciseSettle()
        wheelState.finishPreciseGesture()
        pendingPlannedKeyboardStep = nil
        guard let snapshot = contentSnapshot,
              let initialOrdinal = activeAnimatedTarget?.targetOrdinal ?? selectedOrdinal
        else {
            return
        }
        var currentOrdinal = initialOrdinal
        var currentPosition = activeAnimatedTarget?.targetScrollPosition ?? fractionalOrdinal
        var lastStep: PlaybackVirtualReelStepTarget?
        var anyFocusChange = false
        for _ in 0..<max(1, stepCount) {
            guard let step = nextDiscreteStep(fromOrdinal: currentOrdinal, scrollPosition: currentPosition, direction: direction) else { break }
            currentOrdinal = step.ordinal
            currentPosition = step.scrollPosition
            anyFocusChange = anyFocusChange || step.changesFocus
            lastStep = step
        }
        guard let finalStep = lastStep else { return }

        preciseGestureStartOrdinal = nil
        startAnimatedScroll(
            to: AnimatedScrollTarget(targetOrdinal: finalStep.ordinal, targetScrollPosition: finalStep.scrollPosition, contentGeneration: snapshot.generation, isKeyboard: false),
            beginsNavigationSelection: anyFocusChange
        )
    }

    private func handlePreciseWheel(deltaY: CGFloat, beginsGesture: Bool) {
        guard selectedOrdinal != nil, totalCount > 0, !loadedOrdinalRange.isEmpty else { return }
        if beginsGesture || preciseGestureStartOrdinal == nil {
            cancelPreciseSettle()
            scrollAnimator.cancel()
            syncExternalScrollAnimatorState()
            activeAnimatedTarget = nil
            pendingPlannedKeyboardStep = nil
            preciseGestureStartOrdinal = focusedOrdinalForCurrentScroll
        }

        let previousFractionalOrdinal = fractionalOrdinal
        let position = documentView.fractionalOrdinal(afterMovingBy: -deltaY, from: fractionalOrdinal)
        setFractionalOrdinal(position)
        applyFractionalMovementSelection(previous: previousFractionalOrdinal)
        updateMotionGatingAndNotify()
    }

    private func schedulePreciseSettle() {
        preciseSettleTask?.cancel()
        let generation = contentSnapshot?.generation
        preciseSettleTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 80_000_000)
            guard let self, !Task.isCancelled, self.contentSnapshot?.generation == generation else { return }
            self.preciseSettleTask = nil
            self.settlePreciseWheel()
        }
    }

    private func cancelPreciseSettle() {
        preciseSettleTask?.cancel()
        preciseSettleTask = nil
    }

    private func settlePreciseWheel() {
        cancelPreciseSettle()
        wheelState.finishPreciseGesture()
        guard selectedOrdinal != nil,
              !loadedOrdinalRange.isEmpty,
              preciseGestureStartOrdinal != nil
        else {
            return
        }

        preciseGestureStartOrdinal = nil
        settleContinuousScroll()
    }

    private func resetWheelInteraction(
        requiresNewGesture: Bool,
        restoresSelectionImmediately: Bool = true
    ) {
        cancelPreciseSettle()
        wheelState.reset(requiresNewGesture: requiresNewGesture)
        if activeAnimatedTarget?.isKeyboard != true {
            scrollAnimator.cancel()
            syncExternalScrollAnimatorState()
            activeAnimatedTarget = nil
        }
        preciseGestureStartOrdinal = nil
        if restoresSelectionImmediately {
            documentView.setImmediateSelection(selectedOrdinal)
        }
        updateMotionGatingAndNotify()
    }

    private func suspendWheelInputForSuppression() {
        cancelPreciseSettle()
        wheelState.reset(requiresNewGesture: true)
        if preciseGestureStartOrdinal != nil {
            settlePreciseWheel()
        }
    }

    private func selectionCommit(for ordinal: Int) -> PlaybackVirtualReelSelectionCommit? {
        guard let contentSnapshot, contentSnapshot.loadedOrdinalRange.contains(ordinal) else { return nil }
        return PlaybackVirtualReelSelectionCommit(
            datasetID: contentSnapshot.datasetID,
            generation: contentSnapshot.generation,
            ordinal: ordinal
        )
    }

    private func boundedLoadedFractionalOrdinal(_ ordinal: CGFloat) -> CGFloat {
        PlaybackVirtualReelLayout.clampedFractionalOrdinal(
            ordinal,
            to: loadedOrdinalRange,
            allowsLastItemTail: totalCount > 0 && loadedOrdinalRange.upperBound == totalCount
        )
    }

    private static func scrollPhase(from phase: NSEvent.Phase) -> PlaybackSubtitleFocusScrollSample.Phase {
        if phase.contains(.began) { return .began }
        if phase.contains(.changed) || phase.contains(.mayBegin) || phase.contains(.stationary) { return .changed }
        if phase.contains(.ended) { return .ended }
        if phase.contains(.cancelled) { return .cancelled }
        return .none
    }

    private var isWheelMotionActive: Bool {
        preciseGestureStartOrdinal != nil || activeAnimatedTarget?.isKeyboard == false
    }

    private var isMotionActive: Bool {
        activeAnimatedTarget != nil
            || preciseGestureStartOrdinal != nil
            || isScrollbarDragging
            || scrollAnimator.isRunning
    }

    private func updateMotionGatingAndNotify() {
        updateScrollbarInteractionAvailability()
        let isActive = isMotionActive
        guard reportedMotionActive != isActive else { return }
        reportedMotionActive = isActive
        onMotionChanged(isActive)
    }
}

private final class PlaybackSubtitleFocusNativeScrollView: NSScrollView {
    override func scrollWheel(with event: NSEvent) {
        nextResponder?.scrollWheel(with: event)
    }
}

private final class PlaybackSubtitleFocusNativeScrollbarView: TableScrollbarOverlayView {
    var allowsInteraction: () -> Bool = { false }
    var acceptsInteraction = false

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard acceptsInteraction, allowsInteraction() else { return nil }
        return super.hitTest(point)
    }
}
