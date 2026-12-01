import AppKit
import CueSeekerCore

final class PlaybackSubtitleFocusReelContainerView: NSView {
    private struct ContentToken: Equatable {
        let datasetID: AnyHashable
        let generation: UInt64
    }

    private enum AnimatedScrollTarget: Equatable {
        case keyboard(
            request: PlaybackSubtitleFocusKeyboardNavigationRequest,
            contentGeneration: UInt64
        )
        case nativeSelection(targetOrdinal: Int, contentGeneration: UInt64)

        var targetOrdinal: Int {
            switch self {
            case .keyboard(let request, _): request.targetOrdinal
            case .nativeSelection(let targetOrdinal, _): targetOrdinal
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
            if case .keyboard = self { return true }
            return false
        }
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
    var menuOwner: InterfaceLayer = .playbackOverlay

    private static let verticalViewportInset = WorkbenchControlMetrics.redesignSpacing3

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
        if isScrollbarDragging, lastViewportSize != .zero, nextViewportSize != lastViewportSize {
            cancelActiveScrollbarDrag()
        }
        if lastViewportSize != .zero,
           nextViewportSize != lastViewportSize,
           !isMotionActive,
           let selectedOrdinal
        {
            fractionalOrdinal = CGFloat(selectedOrdinal)
        }
        lastViewportSize = nextViewportSize
        let verticalInset = min(Self.verticalViewportInset, max(0, bounds.height / 2))
        let scrollFrame = CGRect(
            x: bounds.minX,
            y: bounds.minY + verticalInset,
            width: max(0, bounds.width),
            height: max(0, bounds.height - verticalInset * 2)
        )
        if scrollView.frame != scrollFrame {
            scrollView.frame = scrollFrame
            scrollView.tile()
        }
        if scrollbarView.frame != bounds {
            scrollbarView.frame = bounds
        }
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
        }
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
        if !hasInitializedPosition, let selectedOrdinal = self.selectedOrdinal {
            fractionalOrdinal = CGFloat(selectedOrdinal)
            hasInitializedPosition = true
        } else if previousSelectedOrdinal != self.selectedOrdinal,
                  !isMotionActive,
                  !willBeginKeyboardNavigation,
                  let selectedOrdinal = self.selectedOrdinal
        {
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

    private func synchronizeFractionalOrdinalIfIdle() {
        guard !isMotionActive, let selectedOrdinal else { return }
        setFractionalOrdinal(CGFloat(selectedOrdinal))
    }

    private var currentLayout: PlaybackVirtualReelLayout {
        PlaybackVirtualReelLayout(
            viewportSize: scrollView.contentSize,
            totalCount: totalCount,
            loadedOrdinalRange: loadedOrdinalRange,
            fractionalOrdinal: fractionalOrdinal,
            usesFullWidth: documentView.isEditingCollage
        )
    }

    private var scrollbarMetrics: PlaybackSubtitleFocusNativeScrollbarMetrics {
        PlaybackSubtitleFocusNativeScrollbarMetrics(
            totalCount: totalCount,
            fractionalOrdinal: fractionalOrdinal,
            visibleCueCapacity: documentView.visibleCueCenterCapacity
        )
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

    // MARK: - Keyboard Navigation Animation

    private func syncExternalScrollAnimatorState() {
        documentView.isDrivenByExternalScrollAnimator = scrollAnimator.hasActiveTimer
    }

    private func handleScrollAnimatorTick(position: CGFloat) {
        setFractionalOrdinal(position)
        documentView.stepFocusTransitions(at: ProcessInfo.processInfo.systemUptime)
    }

    private func validPendingKeyboardNavigationToken(
        for request: PlaybackSubtitleFocusKeyboardNavigationRequest?
    ) -> ContentToken? {
        guard let request,
              let contentSnapshot,
              AnyHashable(request.contentDatasetID) == contentSnapshot.datasetID,
              request.contentGeneration == contentSnapshot.generation,
              request.targetOrdinal >= 0,
              request.targetOrdinal < totalCount,
              loadedOrdinalRange.contains(request.targetOrdinal)
        else {
            return nil
        }
        let token = ContentToken(datasetID: contentSnapshot.datasetID, generation: request.contentGeneration)
        let lastSequence = lastHandledKeyboardToken == token ? lastHandledKeyboardSequence : 0
        guard request.sequence > lastSequence else {
            return nil
        }
        return token
    }

    private func handleKeyboardNavigation(
        _ request: PlaybackSubtitleFocusKeyboardNavigationRequest?,
        reducesMotion: Bool
    ) {
        guard let request,
              let snapshot = contentSnapshot,
              let token = validPendingKeyboardNavigationToken(for: request)
        else {
            return
        }
        lastHandledKeyboardToken = token
        lastHandledKeyboardSequence = request.sequence
        cancelPreciseSettle()
        wheelState.finishPreciseGesture()
        preciseGestureStartOrdinal = nil
        startAnimatedScroll(
            to: .keyboard(request: request, contentGeneration: snapshot.generation),
            beginsNavigationSelection: true
        )
    }

    private func startAnimatedScroll(to target: AnimatedScrollTarget, beginsNavigationSelection: Bool) {
        activeAnimatedTarget = target
        if beginsNavigationSelection {
            documentView.beginNavigationSelection(target.targetOrdinal, reducesMotion: reducesMotion)
        } else {
            documentView.updateSelection(target.targetOrdinal)
        }
        updateMotionGatingAndNotify()
        scrollAnimator.retarget(
            from: fractionalOrdinal,
            to: CGFloat(target.targetOrdinal),
            duration: PlaybackSubtitleFocusMetrics.resolvedReelTransitionDuration(reducesMotion: reducesMotion)
        )
        syncExternalScrollAnimatorState()
    }

    private func completeAnimatedScroll() {
        syncExternalScrollAnimatorState()
        guard let activeTarget = activeAnimatedTarget,
              activeTarget.contentGeneration == contentSnapshot?.generation
        else {
            activeAnimatedTarget = nil
            updateMotionGatingAndNotify()
            return
        }
        let targetOrdinal = activeTarget.targetOrdinal
        let didCommit = selectionCommit(for: targetOrdinal).map(onCommitSelection) ?? false
        activeAnimatedTarget = nil
        if didCommit {
            selectedOrdinal = targetOrdinal
        } else if selectedOrdinal != nil {
            documentView.setImmediateSelection(selectedOrdinal)
        } else {
            restoreSelectedSelection()
        }
        updateMotionGatingAndNotify()
        if !didCommit, selectedOrdinal != nil {
            synchronizeFractionalOrdinalIfIdle()
        }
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
            resetWheelInteraction(requiresNewGesture: true)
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
                settleScrollbarDrag()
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
        if didMove {
            documentView.beginNavigationSelection(currentLayout.nearestOrdinal, reducesMotion: reducesMotion)
        } else {
            documentView.updateSelection(currentLayout.nearestOrdinal)
        }
    }

    private func applyScrollbarPositionFraction(_ positionFraction: CGFloat, refreshesScrollbar: Bool) -> Bool {
        let position = scrollbarMetrics.fractionalOrdinal(for: positionFraction)
        let targetOrdinal = min(max(0, Int(position.rounded())), max(0, totalCount - 1))
        guard loadedOrdinalRange.contains(targetOrdinal) else { return false }
        let previousFractionalOrdinal = fractionalOrdinal
        setFractionalOrdinal(position, refreshesScrollbar: refreshesScrollbar)
        applyFractionalMovementSelection(previous: previousFractionalOrdinal)
        return true
    }

    private func restoreSelectedSelection() {
        hasUncommittedScrollbarPreview = false
        guard let targetOrdinal = selectedOrdinal, loadedOrdinalRange.contains(targetOrdinal) else {
            selectedOrdinal = nil
            documentView.setImmediateSelection(nil)
            updateScrollbarPresentation()
            return
        }
        fractionalOrdinal = CGFloat(targetOrdinal)
        hasInitializedPosition = true
        documentView.setImmediateSelection(targetOrdinal)
        updateDocumentGeometry()
        updateScrollbarPresentation()
    }

    private func settleScrollbarDrag() {
        guard let snapshot = contentSnapshot else { return }
        startAnimatedScroll(
            to: .nativeSelection(targetOrdinal: currentLayout.nearestOrdinal, contentGeneration: snapshot.generation),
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
        guard let snapshot = contentSnapshot,
              let startOrdinal = activeAnimatedTarget?.targetOrdinal ?? selectedOrdinal
        else {
            return
        }
        let delta = direction == .backward ? -stepCount : stepCount
        let targetOrdinal = min(max(0, startOrdinal + delta), max(0, totalCount - 1))
        guard targetOrdinal != startOrdinal, loadedOrdinalRange.contains(targetOrdinal) else { return }

        preciseGestureStartOrdinal = nil
        startAnimatedScroll(
            to: .nativeSelection(targetOrdinal: targetOrdinal, contentGeneration: snapshot.generation),
            beginsNavigationSelection: true
        )
    }

    private func handlePreciseWheel(deltaY: CGFloat, beginsGesture: Bool) {
        guard selectedOrdinal != nil, totalCount > 0, !loadedOrdinalRange.isEmpty else { return }
        if beginsGesture || preciseGestureStartOrdinal == nil {
            cancelPreciseSettle()
            scrollAnimator.cancel()
            syncExternalScrollAnimatorState()
            activeAnimatedTarget = nil
            preciseGestureStartOrdinal = currentLayout.nearestOrdinal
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
              preciseGestureStartOrdinal != nil,
              let snapshot = contentSnapshot
        else {
            return
        }

        let targetOrdinal = currentLayout.nearestOrdinal
        preciseGestureStartOrdinal = nil
        startAnimatedScroll(
            to: .nativeSelection(targetOrdinal: targetOrdinal, contentGeneration: snapshot.generation),
            beginsNavigationSelection: false
        )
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
        if restoresSelectionImmediately {
            synchronizeFractionalOrdinalIfIdle()
        }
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
        PlaybackVirtualReelLayout.clampedFractionalOrdinal(ordinal, to: loadedOrdinalRange)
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
