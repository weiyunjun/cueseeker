import AppKit
import CueSeekerCore

struct PlaybackCueTimelineRowLayout: Equatable {
    let markerRect: CGRect
    let cueRect: CGRect
}

@MainActor
enum PlaybackCueTimelineLayout {
    static func leadingAccessoryWidth(usesCheckbox: Bool) -> CGFloat {
        guard usesCheckbox else {
            return 0
        }
        return PlaybackCollageSelectionMetrics.checkboxSize
            + PlaybackCueTimelineMetrics.markerHorizontalGap
    }

    static func rowLayout(
        in rowRect: CGRect,
        usesCheckbox: Bool,
        markerCenterY: CGFloat? = nil
    ) -> PlaybackCueTimelineRowLayout {
        guard usesCheckbox else {
            return PlaybackCueTimelineRowLayout(
                markerRect: .zero,
                cueRect: rowRect
            )
        }
        let markerSize = PlaybackCollageSelectionMetrics.checkboxSize
        let resolvedMarkerCenterY = markerCenterY
            ?? rowRect.minY
            + PlaybackSubtitleFocusMetrics.cueVerticalPadding
            + PlaybackSubtitleFocusMetrics.cueLineHeight / 2
        let markerY = resolvedMarkerCenterY - markerSize / 2
        let cueX = rowRect.minX
            + markerSize
            + PlaybackCueTimelineMetrics.markerHorizontalGap
        return PlaybackCueTimelineRowLayout(
            markerRect: CGRect(
                x: rowRect.minX,
                y: markerY,
                width: markerSize,
                height: markerSize
            ),
            cueRect: CGRect(
                x: cueX,
                y: rowRect.minY,
                width: max(0, rowRect.maxX - cueX),
                height: rowRect.height
            )
        )
    }

    static func connectorRect(
        from current: PlaybackCueTimelineRowLayout,
        to next: PlaybackCueTimelineRowLayout
    ) -> CGRect? {
        guard !current.markerRect.isEmpty, !next.markerRect.isEmpty else {
            return nil
        }
        let startY = current.markerRect.maxY
            + PlaybackCueTimelineMetrics.connectorMarkerGap
        let endY = next.markerRect.minY
            - PlaybackCueTimelineMetrics.connectorMarkerGap
        guard endY > startY else {
            return nil
        }
        return CGRect(
            x: current.markerRect.midX
                - PlaybackCueTimelineMetrics.connectorWidth / 2,
            y: startY,
            width: PlaybackCueTimelineMetrics.connectorWidth,
            height: endY - startY
        )
    }

    static func drawConnector(in rect: CGRect) {
        PlaybackTheme.cueTimelineMutedNative.setFill()
        NSBezierPath(rect: rect).fill()
    }
}

@MainActor
enum PlaybackCollageCheckboxDrawing {
    static func draw(
        isSelected: Bool,
        isEnabled: Bool,
        in rect: CGRect
    ) {
        WorkbenchCheckboxStyle.drawAppKitGlyph(
            for: isSelected ? .checked : .unchecked,
            isEnabled: isEnabled,
            size: PlaybackCollageSelectionMetrics.checkboxSize,
            in: rect
        )
    }
}

extension PlaybackSubtitleFocusReelDocumentView {
    // MARK: - Focus Color Transition State Machine

    func cueSelectionProgress(at ordinal: Int) -> CGFloat {
        cueFocusAnimations[ordinal]?.currentProgress ?? 0
    }

    var hasRunningCueFocusAnimation: Bool {
        cueFocusAnimations.values.contains { $0.duration > 0 }
    }

    func setImmediateSelection(_ ordinal: Int?) {
        stopFocusAnimationTimer()
        focusFadeInDebounceDeadline = nil
        var affectedOrdinals = Set(cueFocusAnimations.keys)
        if let selectedOrdinal {
            affectedOrdinals.insert(selectedOrdinal)
        }
        if let ordinal {
            affectedOrdinals.insert(ordinal)
        }
        cueFocusAnimations.removeAll(keepingCapacity: true)
        selectedOrdinal = ordinal
        if let ordinal {
            cueFocusAnimations[ordinal] = CueFocusAnimation(
                currentProgress: 1,
                startProgress: 1,
                targetProgress: 1,
                startTime: 0,
                duration: 0
            )
        }
        if placements.isEmpty {
            resolveLocalPlacementsIfNeeded()
            needsDisplay = true
        } else {
            for affectedOrdinal in affectedOrdinals {
                invalidateRow(affectedOrdinal)
            }
        }
    }

    func updateSelection(_ ordinal: Int?) {
        guard selectedOrdinal != ordinal else {
            if focusFadeInDebounceDeadline == nil,
               !hasRunningCueFocusAnimation,
               let ordinal,
               cueSelectionProgress(at: ordinal) < 1 {
                cueFocusAnimations[ordinal] = CueFocusAnimation(
                    currentProgress: 1,
                    startProgress: 1,
                    targetProgress: 1,
                    startTime: 0,
                    duration: 0
                )
                if placements.isEmpty {
                    needsDisplay = true
                } else {
                    invalidateRow(ordinal)
                }
            }
            return
        }
        setImmediateSelection(ordinal)
    }

    func beginNavigationSelection(
        _ targetOrdinal: Int?,
        reducesMotion: Bool
    ) {
        if reducesMotion {
            setImmediateSelection(targetOrdinal)
            return
        }
        let now = max(focusClockTime, ProcessInfo.processInfo.systemUptime)
        focusClockTime = now
        selectedOrdinal = targetOrdinal
        if placements.isEmpty {
            resolveLocalPlacementsIfNeeded()
        }

        for ordinal in Array(cueFocusAnimations.keys) {
            guard var anim = cueFocusAnimations[ordinal] else {
                continue
            }
            if anim.currentProgress <= 0.000_5 {
                cueFocusAnimations.removeValue(forKey: ordinal)
                invalidateRow(ordinal)
            } else if anim.targetProgress > 0 {
                anim.startProgress = anim.currentProgress
                anim.targetProgress = 0
                anim.startTime = window?.isVisible == true
                    ? now - (1.0 / 120.0)
                    : now
                anim.duration = PlaybackSubtitleFocusMetrics.focusFadeOutDuration
                cueFocusAnimations[ordinal] = anim
                invalidateRow(ordinal)
            }
        }

        if let targetOrdinal {
            focusFadeInDebounceDeadline =
                now + PlaybackSubtitleFocusMetrics.focusFadeInDelay
            invalidateRow(targetOrdinal)
        } else {
            focusFadeInDebounceDeadline = nil
        }
        startFocusAnimationTimerIfNeeded()
    }

    func stepFocusTransitions(at rawNow: TimeInterval) {
        let now = max(focusClockTime, rawNow)
        focusClockTime = now
        if let deadline = focusFadeInDebounceDeadline,
           now + 0.000_001 >= deadline {
            focusFadeInDebounceDeadline = nil
            if let selectedOrdinal {
                let current = cueFocusAnimations[selectedOrdinal]?.currentProgress ?? 0
                cueFocusAnimations[selectedOrdinal] = CueFocusAnimation(
                    currentProgress: current,
                    startProgress: current,
                    targetProgress: 1,
                    startTime: min(now, deadline),
                    duration: PlaybackSubtitleFocusMetrics.focusFadeInDuration
                )
            }
        }

        for ordinal in Array(cueFocusAnimations.keys) {
            guard var anim = cueFocusAnimations[ordinal],
                  anim.duration > 0
            else {
                continue
            }
            let elapsed = max(0, now - anim.startTime)
            let rawProgress = elapsed / anim.duration
            let linearProgress = rawProgress >= 0.999_999
                ? 1
                : CGFloat(min(1, rawProgress))
            let easedProgress = PlaybackSubtitleFocusReelPositionAnimator
                .focusFadeEasedProgress(linearProgress)
            anim.currentProgress = anim.startProgress
                + (anim.targetProgress - anim.startProgress) * easedProgress
            if linearProgress >= 1 {
                anim.currentProgress = anim.targetProgress
                anim.duration = 0
            }
            if anim.currentProgress <= 0.000_5,
               anim.targetProgress == 0,
               anim.duration == 0 {
                cueFocusAnimations.removeValue(forKey: ordinal)
            } else {
                cueFocusAnimations[ordinal] = anim
            }
            invalidateRow(ordinal)
        }

        if placements.isEmpty {
            needsDisplay = true
        }
        if focusFadeInDebounceDeadline == nil, !hasRunningCueFocusAnimation {
            stopFocusAnimationTimer()
        }
    }

    func startFocusAnimationTimerIfNeeded() {
        guard !isDrivenByExternalScrollAnimator else {
            return
        }
        focusFrameDriver.startIfNeeded(hostView: self)
    }

    func stopFocusAnimationTimer() {
        focusFrameDriver.stop()
    }

    func handleFocusAnimationTimer() {
        guard !isDrivenByExternalScrollAnimator else {
            return
        }
        stepFocusTransitions(
            at: max(focusClockTime, ProcessInfo.processInfo.systemUptime)
        )
    }

    func invalidateRow(_ ordinal: Int) {
        guard ordinal >= 0, ordinal < layout.totalCount else {
            return
        }
        if let placement = placements.first(where: { $0.ordinal == ordinal }) {
            setNeedsDisplay(placement.rect)
        }
    }

    // MARK: - Visible Item & Timeline Drawing

    func drawContent(in dirtyRect: NSRect) {
        let visibleDirtyRect = dirtyRect.intersection(visibleRect)
        guard !visibleDirtyRect.isNull, !visibleDirtyRect.isEmpty else {
            return
        }
        for connectorRect in cueTimelineConnectorRects
        where connectorRect.intersects(visibleDirtyRect) {
            PlaybackCueTimelineLayout.drawConnector(in: connectorRect)
        }
        for placement in placements where placement.rect.intersects(visibleDirtyRect) {
            let isChecked = isCollageCueChecked(at: placement.ordinal)
            let canToggle = !isEditingCollage
                || isChecked
                || collageCanSelectAnotherCue
            let selectionProgress = cueSelectionProgress(at: placement.ordinal)
            let selectedTextRange = textSelection?.ordinal == placement.ordinal
                ? textSelection?.range
                : nil
            drawRowDirectly(
                placement: placement,
                isSelected: placement.ordinal == selectedOrdinal,
                selectionProgress: selectionProgress,
                isEnabled: canToggle,
                isChecked: isChecked,
                selectedTextRange: selectedTextRange
            )
        }
    }

    private func drawRowDirectly(
        placement: PlaybackSubtitleFocusCuePlacement,
        isSelected: Bool,
        selectionProgress: CGFloat,
        isEnabled: Bool,
        isChecked: Bool,
        selectedTextRange: NSRange?
    ) {
        contentAdapter?.drawItem(
            at: placement.ordinal,
            isSelected: isSelected,
            selectionProgress: selectionProgress,
            isEnabled: isEnabled,
            selectedTextRange: selectedTextRange,
            in: cueContentRect(for: placement.rect)
        )
        if isEditingCollage {
            let timelineLayout = cueTimelineRowLayout(for: placement)
            PlaybackCollageCheckboxDrawing.draw(
                isSelected: isChecked,
                isEnabled: isEnabled,
                in: timelineLayout.markerRect
            )
        }
    }

    // MARK: - Timeline & Collage Geometry

    var isEditingCollage: Bool {
        collageSelectedCueIDs != nil
    }

    func cueID(at ordinal: Int) -> Int64? {
        contentAdapter?.itemID(at: ordinal)?.base as? Int64
    }

    func isCollageCueChecked(at ordinal: Int) -> Bool {
        guard let cueID = cueID(at: ordinal) else {
            return false
        }
        return collageSelectedCueIDs?.contains(cueID) == true
    }

    func cueContentWidth(for width: CGFloat) -> CGFloat {
        max(
            0,
            width - PlaybackCueTimelineLayout.leadingAccessoryWidth(
                usesCheckbox: isEditingCollage
            )
        )
    }

    func cueContentRect(for rect: CGRect) -> CGRect {
        cueTimelineRowLayout(for: rect).cueRect
    }

    /// Where a cue's text starts in the document as the reel lays it out now.
    /// `nil` once the reel has carried that cue outside the laid-out window.
    func cueContentOrigin(at ordinal: Int) -> CGPoint? {
        placements.first { $0.ordinal == ordinal }.map {
            cueContentRect(for: $0.rect).origin
        }
    }

    func cueTimelineRowLayout(
        for rect: CGRect
    ) -> PlaybackCueTimelineRowLayout {
        PlaybackCueTimelineLayout.rowLayout(
            in: rect,
            usesCheckbox: isEditingCollage
        )
    }

    func cueTimelineRowLayout(
        for placement: PlaybackSubtitleFocusCuePlacement
    ) -> PlaybackCueTimelineRowLayout {
        PlaybackCueTimelineLayout.rowLayout(
            in: placement.rect,
            usesCheckbox: isEditingCollage,
            markerCenterY: placement.rect.minY
                + placement.extent.firstVisualLineCenterOffset
        )
    }

    var cueTimelineConnectorRects: [CGRect] {
        guard isEditingCollage else {
            return []
        }
        return zip(placements, placements.dropFirst()).compactMap { current, next in
            guard next.ordinal == current.ordinal + 1 else {
                return nil
            }
            return PlaybackCueTimelineLayout.connectorRect(
                from: cueTimelineRowLayout(for: current),
                to: cueTimelineRowLayout(for: next)
            )
        }
    }

    func collagePlacement(
        containing point: CGPoint
    ) -> PlaybackSubtitleFocusCuePlacement? {
        guard isEditingCollage else {
            return nil
        }
        return placements.first { $0.rect.contains(point) }
    }

    func textPlacement(
        containing point: CGPoint
    ) -> PlaybackSubtitleFocusCuePlacement? {
        placements.first {
            cueContentRect(for: $0.rect).contains(point)
        }
    }

    func toggleCollageCue(at ordinal: Int) -> Bool {
        guard isEditingCollage,
              placements.contains(where: { $0.ordinal == ordinal }),
              isCollageCueChecked(at: ordinal) || collageCanSelectAnotherCue
        else {
            return false
        }
        onToggleCollageCueSelection(ordinal)
        return true
    }
}
