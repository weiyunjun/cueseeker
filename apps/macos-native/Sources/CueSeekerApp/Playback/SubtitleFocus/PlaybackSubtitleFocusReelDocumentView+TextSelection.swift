import AppKit
import CueSeekerCore

extension PlaybackSubtitleFocusReelDocumentView {
    // MARK: - Window Drag State & Pointer Shape

    @MainActor
    static var isActivelyDraggingSelection: Bool {
        guard let view = activeTextDragView else { return false }
        return view.window != nil && view.isSelectingText
    }

    @MainActor
    static func clearActiveTextDrag(in window: NSWindow? = nil) {
        guard let view = activeTextDragView else { return }
        if let window, view.window != nil, view.window !== window { return }
        view.stopTextDragAutoScroll()
        view.isSelectingText = false
        view.armedNonTextSelectionStartPoint = nil
        activeTextDragView = nil
    }

    func syncActiveTextDrag(_ isActive: Bool) {
        if isActive {
            guard Self.activeTextDragView !== self else { return }
            Self.activeTextDragView = self
            PointerHoverSession.markTextSelectionActivated(in: window, allowsLiveHover: false)
        } else if Self.activeTextDragView === self {
            Self.activeTextDragView = nil
        }
    }

    /// The reel's answer to the pointer, asked by `AppPointerShape` when the
    /// pointer really moved: the I-beam over selectable cue text, the arrow
    /// elsewhere and throughout collage editing.
    func pointerShape(atWindowPoint windowPoint: CGPoint) -> PointerShape {
        guard !isEditingCollage, let contentAdapter else {
            return .arrow
        }
        let point = convert(windowPoint, from: nil)
        guard visibleRect.contains(point) else {
            return .arrow
        }
        if isSelectingText {
            guard let sel = textSelection,
                  let placement = textPlacement(containing: point),
                  placement.ordinal == sel.ordinal
            else {
                return .arrow
            }
            let isOverActiveLine = contentAdapter.selectableTextRects(
                at: placement.ordinal,
                in: cueContentRect(for: placement.rect),
                constrainedToLine: sel.lineUTF16Range
            ).contains { $0.contains(point) }
            return isOverActiveLine ? .iBeam : .arrow
        }
        guard let placement = textPlacement(containing: point) else {
            return .arrow
        }
        let isOverText = contentAdapter.selectableTextRects(
            at: placement.ordinal,
            in: cueContentRect(for: placement.rect)
        ).contains { $0.contains(point) }
        return isOverText ? .iBeam : .arrow
    }

    // MARK: - Mouse Text Selection & Collage Toggle

    func handleDocumentMouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        clearTextSelection()
        if let placement = collagePlacement(containing: point) {
            pendingCollageCueOrdinal = placement.ordinal
            isSelectingText = false
            armedNonTextSelectionStartPoint = nil
            return
        }
        pendingCollageCueOrdinal = nil
        WorkbenchStaticTextSelectionCoordinator.shared.clearReadOnlySelections(
            in: window,
            exceptReelDocument: self
        )
        guard !isEditingCollage else {
            isSelectingText = false
            armedNonTextSelectionStartPoint = nil
            syncActiveTextDrag(false)
            return
        }
        syncActiveTextDrag(false)
        stopTextDragAutoScroll()
        let viewport = viewportWindowRect, zone = SubtitleTableTextDragAutoScrollGeometry.edgeZone
        textDragAutoScroll = TextDragAutoScrollState(
            latestWindowPoint: event.locationInWindow,
            blocksUpward: viewport.map { event.locationInWindow.y >= $0.maxY - zone } ?? false,
            blocksDownward: viewport.map { event.locationInWindow.y <= $0.minY + zone } ?? false
        )
        beginTextSelection(at: point)
        isSelectingText = textSelection != nil
        armedNonTextSelectionStartPoint = isSelectingText ? nil : point
    }

    func handleDocumentMouseDragged(with event: NSEvent) {
        updateTextDragWindowPoint(event.locationInWindow)
        let point = convert(event.locationInWindow, from: nil)
        if !isSelectingText, let armedStart = armedNonTextSelectionStartPoint {
            if beginNonTextEnteredSelectionIfNeeded(from: armedStart, to: point) {
                armedNonTextSelectionStartPoint = nil
                isSelectingText = true
                syncActiveTextDrag(true)
                AppPointerShape.reevaluateAfterInterfaceChange()
                syncTextDragAutoScrollTimer()
            }
            return
        }
        guard isSelectingText else { return }
        syncActiveTextDrag(true)
        updateTextSelection(focusPoint: point)
        syncTextDragAutoScrollTimer()
    }

    func handleDocumentMouseUp(with event: NSEvent) {
        let didAutoScroll = textDragAutoScroll.didAutoScroll
        stopTextDragAutoScroll()
        armedNonTextSelectionStartPoint = nil
        if let pendingOrdinal = pendingCollageCueOrdinal {
            pendingCollageCueOrdinal = nil
            let point = convert(event.locationInWindow, from: nil)
            if bounds.contains(point),
               let placement = collagePlacement(containing: point),
               placement.ordinal == pendingOrdinal {
                _ = toggleCollageCue(at: pendingOrdinal)
            }
            return
        }

        // A release only ends a drag this view began. The press that closes an
        // open menu is swallowed before it reaches here, and its release must
        // not be read as a finished selection and open the menu straight back
        // up.
        guard isSelectingText else {
            syncActiveTextDrag(false)
            return
        }
        isSelectingText = false
        syncActiveTextDrag(false)
        AppPointerShape.reevaluateAfterInterfaceChange()

        let point = convert(event.locationInWindow, from: nil)
        updateTextSelection(focusPoint: point)
        if didAutoScroll {
            onDragAutoScrollEnded()
        }
        guard let textSelection,
              textSelection.range.length > 0,
              let text = contentAdapter?.selectedText(
                  at: textSelection.ordinal,
                  range: textSelection.range
              ),
              !text.isEmpty,
              let cueOrigin = cueContentOrigin(at: textSelection.ordinal)
        else {
            clearTextSelection()
            return
        }
        let preferred = textSelection.focusUTF16Offset >= textSelection.anchorUTF16Offset ? textSelection.focusPointInCue : textSelection.anchorPointInCue
        let preferredY = cueOrigin.y + preferred.y
        onPresentSelectedTextActions(text, textSelection.ordinal, (preferredY >= 0 && preferredY <= bounds.height) ? preferred : textSelection.focusPointInCue)
    }

    // MARK: - Single-Cue Selection Geometry

    private func beginTextSelection(at point: CGPoint) {
        guard let placement = textPlacement(containing: point),
              let contentAdapter,
              let itemID = contentAdapter.itemID(at: placement.ordinal)
        else {
            return
        }
        let cueRect = cueContentRect(for: placement.rect)
        let isOverSelectableText = contentAdapter.selectableTextRects(
            at: placement.ordinal,
            in: cueRect
        ).contains { $0.contains(point) }
        guard isOverSelectableText,
              let hit = contentAdapter.textSelectionHit(
                  at: placement.ordinal,
                  point: point,
                  in: cueRect,
                  constrainedToLine: nil
              )
        else {
            return
        }
        let boundaryInCue = cuePoint(hit.boundaryPoint, in: cueRect)
        textSelection = TextSelection(
            ordinal: placement.ordinal,
            itemID: itemID,
            lineUTF16Range: hit.lineUTF16Range,
            anchorUTF16Offset: hit.utf16Offset,
            anchorPointInCue: boundaryInCue,
            focusUTF16Offset: hit.utf16Offset,
            focusPointInCue: boundaryInCue
        )
    }

    private func beginNonTextEnteredSelectionIfNeeded(
        from startPoint: CGPoint,
        to currentPoint: CGPoint
    ) -> Bool {
        guard hypot(currentPoint.x - startPoint.x, currentPoint.y - startPoint.y)
            >= Self.dragSelectionThreshold,
              !isEditingCollage,
              let contentAdapter
        else {
            return false
        }
        guard let candidate = firstEnteredLineBand(
            from: startPoint,
            to: currentPoint,
            using: contentAdapter
        ) else {
            return false
        }
        let cueRect = cueContentRect(for: candidate.placement.rect)
        let probePoint = CGPoint(x: candidate.lineRect.midX, y: candidate.lineRect.midY)
        guard let itemID = contentAdapter.itemID(at: candidate.placement.ordinal),
              let entryHit = contentAdapter.textSelectionHit(
                  at: candidate.placement.ordinal,
                  point: probePoint,
                  in: cueRect,
                  constrainedToLine: nil
              ),
              let anchorHit = contentAdapter.textSelectionHit(
                  at: candidate.placement.ordinal,
                  point: startPoint,
                  in: cueRect,
                  constrainedToLine: entryHit.lineUTF16Range
              ),
              let focusHit = contentAdapter.textSelectionHit(
                  at: candidate.placement.ordinal,
                  point: currentPoint,
                  in: cueRect,
                  constrainedToLine: entryHit.lineUTF16Range
              ),
              anchorHit.utf16Offset != focusHit.utf16Offset
        else {
            return false
        }
        WorkbenchStaticTextSelectionCoordinator.shared.clearReadOnlySelections(
            in: window,
            exceptReelDocument: self
        )
        textSelection = TextSelection(
            ordinal: candidate.placement.ordinal,
            itemID: itemID,
            lineUTF16Range: entryHit.lineUTF16Range,
            anchorUTF16Offset: anchorHit.utf16Offset,
            anchorPointInCue: cuePoint(anchorHit.boundaryPoint, in: cueRect),
            focusUTF16Offset: focusHit.utf16Offset,
            focusPointInCue: cuePoint(focusHit.boundaryPoint, in: cueRect)
        )
        invalidateRow(candidate.placement.ordinal)
        return true
    }

    private func firstEnteredLineBand(
        from startPoint: CGPoint,
        to endPoint: CGPoint,
        using contentAdapter: PlaybackCueResultReelAdapter
    ) -> (placement: PlaybackVirtualReelItemPlacement, lineRect: CGRect)? {
        let dy = endPoint.y - startPoint.y
        var bestMatch: (
            t: CGFloat,
            distance: CGFloat,
            placement: PlaybackVirtualReelItemPlacement,
            lineRect: CGRect
        )?
        for placement in placements {
            let cueRect = cueContentRect(for: placement.rect)
            let lineRects = contentAdapter.selectableTextRects(at: placement.ordinal, in: cueRect)
            for lineRect in lineRects where !lineRect.isEmpty {
                let tY: CGFloat
                if startPoint.y >= lineRect.minY && startPoint.y <= lineRect.maxY {
                    tY = 0
                } else if abs(dy) > 1e-6 {
                    let t0 = (lineRect.minY - startPoint.y) / dy
                    let t1 = (lineRect.maxY - startPoint.y) / dy
                    let tEnter = max(0, min(t0, t1))
                    let tExit = min(1, max(t0, t1))
                    guard tEnter <= tExit, tEnter <= 1, tExit >= 0 else { continue }
                    tY = tEnter
                } else {
                    continue
                }
                let distance = abs(lineRect.midY - startPoint.y)
                if bestMatch == nil || (tY, distance) < (bestMatch!.t, bestMatch!.distance) {
                    bestMatch = (tY, distance, placement, lineRect)
                }
            }
        }
        if let bestMatch {
            return (bestMatch.placement, bestMatch.lineRect)
        }
        for placement in placements {
            let cueRect = cueContentRect(for: placement.rect)
            let lineRects = contentAdapter.selectableTextRects(at: placement.ordinal, in: cueRect)
            guard let firstLine = lineRects.first, let lastLine = lineRects.last else { continue }
            let pad = PlaybackSubtitleFocusMetrics.cueVerticalPadding
            guard startPoint.y >= firstLine.minY - pad, startPoint.y <= lastLine.maxY + pad else {
                continue
            }
            if let closest = lineRects.min(by: { abs($0.midY - startPoint.y) < abs($1.midY - startPoint.y) }) {
                return (placement, closest)
            }
        }
        return nil
    }

    private func updateTextSelection(focusPoint: CGPoint) {
        guard let currentSelection = textSelection,
              let placement = placements.first(where: {
                  $0.ordinal == currentSelection.ordinal
                      && $0.itemID == currentSelection.itemID
              })
        else {
            return
        }
        let cueRect = cueContentRect(for: placement.rect)
        guard let hit = contentAdapter?.textSelectionHit(
                  at: currentSelection.ordinal,
                  point: focusPoint,
                  in: cueRect,
                  constrainedToLine: currentSelection.lineUTF16Range
              ),
              hit.lineUTF16Range == currentSelection.lineUTF16Range,
              hit.utf16Offset != currentSelection.focusUTF16Offset
        else {
            return
        }
        textSelection?.focusUTF16Offset = hit.utf16Offset
        textSelection?.focusPointInCue = cuePoint(hit.boundaryPoint, in: cueRect)
        invalidateRow(currentSelection.ordinal)
    }

    func clearTextSelection() {
        stopTextDragAutoScroll()
        armedNonTextSelectionStartPoint = nil
        isSelectingText = false
        syncActiveTextDrag(false)
        guard let textSelection else {
            return
        }
        self.textSelection = nil
        onDismissSelectedTextActions()
        invalidateRow(textSelection.ordinal)
    }

    /// Drops the selection without reporting it, for the reel closing the menu
    /// that hangs off it.
    func discardTextSelection() {
        stopTextDragAutoScroll()
        armedNonTextSelectionStartPoint = nil
        isSelectingText = false
        syncActiveTextDrag(false)
        guard let textSelection else {
            return
        }
        self.textSelection = nil
        invalidateRow(textSelection.ordinal)
    }

    private func cuePoint(_ p: CGPoint, in rect: CGRect) -> CGPoint { CGPoint(x: p.x - rect.minX, y: p.y - rect.minY) }

    private var viewportWindowRect: CGRect? {
        guard window != nil, let clip = enclosingScrollView?.contentView else { return nil }
        let rect = clip.convert(clip.bounds, to: nil).standardized
        return rect.isNull || rect.isEmpty ? nil : rect
    }

    private func updateTextDragWindowPoint(_ point: CGPoint) {
        textDragAutoScroll.latestWindowPoint = point
        guard let viewport = viewportWindowRect else { return }
        let zone = SubtitleTableTextDragAutoScrollGeometry.edgeZone
        if textDragAutoScroll.blocksUpward && point.y < viewport.maxY - zone { textDragAutoScroll.blocksUpward = false }
        if textDragAutoScroll.blocksDownward && point.y > viewport.minY + zone { textDragAutoScroll.blocksDownward = false }
    }

    private func resolvedTextDragAutoScrollDelta() -> CGFloat {
        guard isSelectingText, let sel = textSelection, let point = textDragAutoScroll.latestWindowPoint, let viewport = viewportWindowRect,
              let placement = placements.first(where: { $0.ordinal == sel.ordinal && $0.itemID == sel.itemID })
        else { return 0 }
        let bands = lineBands(at: sel.ordinal).filter { $0.characterRange.map { NSIntersectionRange($0, sel.lineUTF16Range).length > 0 } == true }
        guard let first = bands.first, let last = bands.last else { return 0 }
        let maxBackward = max(0, -(placement.rect.minY + first.minY)), maxForward = max(0, placement.rect.minY + last.maxY - bounds.height)
        guard maxBackward > 0.5 || maxForward > 0.5 else { return 0 }
        var raw = SubtitleTableTextDragAutoScrollGeometry.verticalDelta(pointerY: point.y, viewport: viewport)
        if (raw < 0 && textDragAutoScroll.blocksUpward) || (raw > 0 && textDragAutoScroll.blocksDownward) { raw = 0 }
        return raw > 0 ? min(raw, maxForward) : (raw < 0 ? -min(-raw, maxBackward) : 0)
    }

    private func syncTextDragAutoScrollTimer() {
        guard abs(resolvedTextDragAutoScrollDelta()) > 0.01 else { textDragAutoScroll.timer?.invalidate(); textDragAutoScroll.timer = nil; return }
        guard textDragAutoScroll.timer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.stepTextDragAutoScroll() } }
        RunLoop.main.add(timer, forMode: .common)
        textDragAutoScroll.timer = timer
    }

    private func stepTextDragAutoScroll() {
        guard isSelectingText, window != nil, let point = textDragAutoScroll.latestWindowPoint else { stopTextDragAutoScroll(); return }
        updateTextDragWindowPoint(point)
        let delta = resolvedTextDragAutoScrollDelta()
        guard abs(delta) > 0.01 else { textDragAutoScroll.timer?.invalidate(); textDragAutoScroll.timer = nil; return }
        if abs(onDragAutoScrollBy(delta)) > 0.001 { textDragAutoScroll.didAutoScroll = true }
        updateTextSelection(focusPoint: convert(point, from: nil))
    }

    func stopTextDragAutoScroll() {
        textDragAutoScroll.timer?.invalidate()
        textDragAutoScroll = TextDragAutoScrollState()
    }

    /// Current non-empty cue selection string for silent window-level copy
    /// (`Cmd + C` / `Edit -> Copy`), preserving the active selection.
    var selectedText: String? {
        guard !isEditingCollage,
              let textSelection,
              textSelection.range.length > 0,
              let text = contentAdapter?.selectedText(
                  at: textSelection.ordinal,
                  range: textSelection.range
              ),
              !text.isEmpty
        else {
            return nil
        }
        return text
    }
}
