import AppKit
import CueSeekerCore

extension PlaybackSubtitleFocusReelContainerView {
    // MARK: - Keyboard Navigation Animation

    func syncExternalScrollAnimatorState() {
        documentView.isDrivenByExternalScrollAnimator =
            scrollAnimator.hasActiveTimer
    }

    func handleScrollAnimatorTick(position: CGFloat) {
        setFractionalOrdinal(position)
        documentView.stepFocusTransitions(at: ProcessInfo.processInfo.systemUptime)
    }

    func validPendingKeyboardNavigationToken(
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
        let token = ContentToken(
            datasetID: contentSnapshot.datasetID,
            generation: request.contentGeneration
        )
        let lastSequence = lastHandledKeyboardToken == token
            ? lastHandledKeyboardSequence
            : 0
        guard request.sequence > lastSequence else {
            return nil
        }
        return token
    }

    func handleKeyboardNavigation(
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
            to: .keyboard(
                request: request,
                contentGeneration: snapshot.generation
            ),
            beginsNavigationSelection: true
        )
    }

    func startAnimatedScroll(
        to target: AnimatedScrollTarget,
        beginsNavigationSelection: Bool
    ) {
        activeAnimatedTarget = target
        if beginsNavigationSelection {
            documentView.beginNavigationSelection(
                target.targetOrdinal,
                reducesMotion: reducesMotion
            )
        } else {
            documentView.updateSelection(target.targetOrdinal)
        }
        updateMotionGatingAndNotify()
        scrollAnimator.retarget(
            from: fractionalOrdinal,
            to: CGFloat(target.targetOrdinal),
            duration: PlaybackSubtitleFocusMetrics
                .resolvedReelTransitionDuration(reducesMotion: reducesMotion)
        )
        syncExternalScrollAnimatorState()
    }

    func completeAnimatedScroll() {
        syncExternalScrollAnimatorState()
        guard let activeTarget = activeAnimatedTarget,
              activeTarget.contentGeneration == contentSnapshot?.generation
        else {
            activeAnimatedTarget = nil
            updateMotionGatingAndNotify()
            return
        }
        let targetOrdinal = activeTarget.targetOrdinal
        let didCommit = selectionCommit(for: targetOrdinal).map(
            onCommitSelection
        ) ?? false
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

    func updateScrollbarInteractionAvailability() {
        scrollbarView.acceptsInteraction = isInteractionEnabled
            && hasCompleteItemCollection
            && selectedOrdinal != nil
            && activeAnimatedTarget == nil
            && preciseGestureStartOrdinal == nil
    }

    func cancelActiveScrollbarDrag() {
        guard isScrollbarDragging else {
            return
        }
        let restoresPresentation = scrollbarMetrics.presentation.vertical != nil
        scrollbarView.isPresented = false
        if isScrollbarDragging {
            handleScrollbarDrag(TableScrollbarDragEvent(
                axis: .vertical,
                phase: .cancelled,
                positionFraction: scrollbarMetrics.presentation.vertical?
                    .positionFraction ?? 0
            ))
            handleScrollbarDraggingChanged(false)
        }
        scrollbarView.isPresented = restoresPresentation
    }

    func setFractionalOrdinal(
        _ position: CGFloat,
        refreshesScrollbar: Bool = true
    ) {
        let boundedPosition = boundedLoadedFractionalOrdinal(position)
        guard abs(fractionalOrdinal - boundedPosition) > 0.000_001 else {
            if refreshesScrollbar {
                scrollbarView.scrollbarMetricsDidChange()
            }
            return
        }
        fractionalOrdinal = boundedPosition
        updateDocumentGeometry()
        if refreshesScrollbar {
            scrollbarView.scrollbarMetricsDidChange()
        }
    }

    func handleScrollbarDraggingChanged(_ isDragging: Bool) {
        guard isScrollbarDragging != isDragging else {
            return
        }
        if isDragging {
            guard scrollbarView.acceptsInteraction else {
                return
            }
            guard allowsNativeScrollbarInput() else {
                return
            }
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
            scrollbarView.scrollbarMetricsDidChange()
        }
    }

    func handleScrollbarDrag(_ event: TableScrollbarDragEvent) {
        guard event.axis == .vertical,
              hasCompleteItemCollection,
              isScrollbarDragging
        else {
            return
        }

        switch event.phase {
        case .began:
            break
        case .changed:
            if applyScrollbarPositionFraction(
                event.positionFraction,
                refreshesScrollbar: false
            ) {
                hasUncommittedScrollbarPreview = true
            }
        case .ended:
            hasUncommittedScrollbarPreview = false
            if applyScrollbarPositionFraction(
                event.positionFraction,
                refreshesScrollbar: true
            ) {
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

    private func applyScrollbarPositionFraction(
        _ positionFraction: CGFloat,
        refreshesScrollbar: Bool
    ) -> Bool {
        let metrics = scrollbarMetrics
        let position = metrics.fractionalOrdinal(for: positionFraction)
        let targetOrdinal = min(
            max(0, Int(position.rounded())),
            max(0, totalCount - 1)
        )
        guard loadedOrdinalRange.contains(targetOrdinal) else {
            return false
        }
        let previousFractionalOrdinal = fractionalOrdinal
        setFractionalOrdinal(position, refreshesScrollbar: refreshesScrollbar)
        let didMove = abs(fractionalOrdinal - previousFractionalOrdinal) > 0.000_001
        if didMove {
            documentView.beginNavigationSelection(
                currentLayout.nearestOrdinal,
                reducesMotion: reducesMotion
            )
        } else {
            documentView.updateSelection(currentLayout.nearestOrdinal)
        }
        return true
    }

    private func restoreSelectedSelection() {
        hasUncommittedScrollbarPreview = false
        guard let targetOrdinal = selectedOrdinal,
              loadedOrdinalRange.contains(targetOrdinal)
        else {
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
        guard let snapshot = contentSnapshot else {
            return
        }
        let targetOrdinal = currentLayout.nearestOrdinal
        startAnimatedScroll(
            to: .nativeSelection(
                targetOrdinal: targetOrdinal,
                contentGeneration: snapshot.generation
            ),
            beginsNavigationSelection: false
        )
    }

    // MARK: - Wheel Event Monitor & Settle

    func installEventMonitorIfNeeded() {
        guard eventMonitor == nil else {
            return
        }
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) {
            [weak self] event in
            guard let self,
                  let window = self.window,
                  event.window === window
            else {
                return event
            }
            let point = self.convert(event.locationInWindow, from: nil)
            let isInside = self.bounds.contains(point)
            // An open menu hands the wheel to the menu gate, which bans
            // scrolling for the whole window and leaves the menu its own. The
            // reel must not spend the wheel first: this monitor was installed
            // before the gate's, so it sees the event first. Every menu the
            // gate holds counts, not only this reel's own: the footer's
            // `Save to Excerpt` menu is opened by another surface, and a reel
            // that recognised only its own selected-text menu went on scrolling
            // under it. A menu the gate reports as covered bans nothing — the
            // surface above it decides.
            if self.interfaceLayers?.menuGate.bansScrolling == true {
                return event
            }
            guard self.allowsNativeWheelInput() else {
                if self.isWheelMotionActive {
                    self.suspendWheelInputForSuppression()
                    return nil
                }
                // A reel that is not taking wheel input must not swallow it
                // either. Its rectangle still covers whatever is stacked on
                // top, so swallowing here would starve the overlay above it;
                // passing the event on lets that surface's own monitor take it.
                return event
            }
            let sample = PlaybackSubtitleFocusScrollSample(
                deltaY: event.scrollingDeltaY,
                isPrecise: event.hasPreciseScrollingDeltas,
                phase: Self.scrollPhase(from: event.phase),
                momentumPhase: Self.scrollPhase(from: event.momentumPhase),
                isInside: isInside
            )
            let output = self.wheelState.consume(
                sample,
                isEnabled: self.isInteractionEnabled
            )
            guard output.shouldConsume else {
                return event
            }
            PointerHoverScrollState.shared.noteScrolled()
            self.handleWheelOutput(output)
            return nil
        }
    }

    func removeEventMonitor() {
        guard let eventMonitor else {
            return
        }
        NSEvent.removeMonitor(eventMonitor)
        self.eventMonitor = nil
    }

    private func handleWheelOutput(
        _ output: PlaybackSubtitleFocusNativeWheelOutput
    ) {
        switch output.mode {
        case .none:
            break
        case .discrete(let direction, let stepCount):
            handleDiscreteWheel(direction: direction, stepCount: stepCount)
        case .precise(let deltaY, let beginsGesture):
            handlePreciseWheel(deltaY: deltaY, beginsGesture: beginsGesture)
        }

        switch output.settleDirective {
        case .none:
            break
        case .cancel:
            cancelPreciseSettle()
        case .debounce:
            schedulePreciseSettle()
        case .immediate:
            settlePreciseWheel()
        }
    }

    private func handleDiscreteWheel(
        direction: SubtitleFocusNavigationDirection,
        stepCount: Int
    ) {
        cancelPreciseSettle()
        wheelState.finishPreciseGesture()
        guard let snapshot = contentSnapshot,
              let startOrdinal = activeAnimatedTarget?.targetOrdinal ?? selectedOrdinal
        else {
            return
        }
        let delta = direction == .backward ? -stepCount : stepCount
        let targetOrdinal = min(
            max(0, startOrdinal + delta),
            max(0, totalCount - 1)
        )
        guard targetOrdinal != startOrdinal,
              loadedOrdinalRange.contains(targetOrdinal)
        else {
            return
        }

        preciseGestureStartOrdinal = nil
        startAnimatedScroll(
            to: .nativeSelection(
                targetOrdinal: targetOrdinal,
                contentGeneration: snapshot.generation
            ),
            beginsNavigationSelection: true
        )
    }

    private func handlePreciseWheel(
        deltaY: CGFloat,
        beginsGesture: Bool
    ) {
        guard selectedOrdinal != nil,
              totalCount > 0,
              !loadedOrdinalRange.isEmpty
        else {
            return
        }
        if beginsGesture || preciseGestureStartOrdinal == nil {
            cancelPreciseSettle()
            scrollAnimator.cancel()
            syncExternalScrollAnimatorState()
            activeAnimatedTarget = nil
            preciseGestureStartOrdinal = currentLayout.nearestOrdinal
        }

        let previousFractionalOrdinal = fractionalOrdinal
        let position = documentView.fractionalOrdinal(
            afterMovingBy: -deltaY,
            from: fractionalOrdinal
        )
        setFractionalOrdinal(position)
        let didMove = abs(fractionalOrdinal - previousFractionalOrdinal) > 0.000_001
        if didMove {
            documentView.beginNavigationSelection(
                currentLayout.nearestOrdinal,
                reducesMotion: reducesMotion
            )
        } else {
            documentView.updateSelection(currentLayout.nearestOrdinal)
        }
        updateMotionGatingAndNotify()
    }

    private func schedulePreciseSettle() {
        preciseSettleTask?.cancel()
        let generation = contentSnapshot?.generation
        preciseSettleTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 80_000_000)
            guard let self,
                  !Task.isCancelled,
                  self.contentSnapshot?.generation == generation
            else {
                return
            }
            self.preciseSettleTask = nil
            self.settlePreciseWheel()
        }
    }

    func cancelPreciseSettle() {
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
            to: .nativeSelection(
                targetOrdinal: targetOrdinal,
                contentGeneration: snapshot.generation
            ),
            beginsNavigationSelection: false
        )
    }

    func resetWheelInteraction(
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

    func suspendWheelInputForSuppression() {
        cancelPreciseSettle()
        wheelState.reset(requiresNewGesture: true)
        if preciseGestureStartOrdinal != nil {
            settlePreciseWheel()
        }
    }

    private func selectionCommit(
        for ordinal: Int
    ) -> PlaybackVirtualReelSelectionCommit? {
        guard let contentSnapshot,
              contentSnapshot.loadedOrdinalRange.contains(ordinal)
        else {
            return nil
        }
        return PlaybackVirtualReelSelectionCommit(
            datasetID: contentSnapshot.datasetID,
            generation: contentSnapshot.generation,
            ordinal: ordinal
        )
    }

    func boundedLoadedFractionalOrdinal(_ ordinal: CGFloat) -> CGFloat {
        PlaybackSubtitleFocusVirtualReelLayout.clampedFractionalOrdinal(
            ordinal,
            to: loadedOrdinalRange
        )
    }

    private static func scrollPhase(
        from phase: NSEvent.Phase
    ) -> PlaybackSubtitleFocusScrollSample.Phase {
        if phase.contains(.began) {
            return .began
        }
        if phase.contains(.changed)
            || phase.contains(.mayBegin)
            || phase.contains(.stationary) {
            return .changed
        }
        if phase.contains(.ended) {
            return .ended
        }
        if phase.contains(.cancelled) {
            return .cancelled
        }
        return .none
    }

    private var isWheelMotionActive: Bool {
        preciseGestureStartOrdinal != nil
            || activeAnimatedTarget?.isKeyboard == false
    }

    var isMotionActive: Bool {
        activeAnimatedTarget != nil
            || preciseGestureStartOrdinal != nil
            || isScrollbarDragging
            || scrollAnimator.isRunning
    }

    func updateMotionGatingAndNotify() {
        updateScrollbarInteractionAvailability()
        let isActive = isMotionActive
        guard reportedMotionActive != isActive else {
            return
        }
        reportedMotionActive = isActive
        onMotionChanged(isActive)
    }
}
