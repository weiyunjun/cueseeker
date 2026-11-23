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
        view.isSelectingText = false
        view.armedNonTextSelectionStartPoint = nil
        activeTextDragView = nil
    }

    func syncActiveTextDrag(_ isActive: Bool) {
        if isActive {
            guard Self.activeTextDragView !== self else { return }
            Self.activeTextDragView = self
            PointerHoverSession.markTextSelectionActivated(in: window)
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
        if isSelectingText {
            return .iBeam
        }
        let point = convert(windowPoint, from: nil)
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
        beginTextSelection(at: point)
        isSelectingText = textSelection != nil
        armedNonTextSelectionStartPoint = isSelectingText ? nil : point
    }

    func handleDocumentMouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if !isSelectingText, let armedStart = armedNonTextSelectionStartPoint {
            if beginNonTextEnteredSelectionIfNeeded(from: armedStart, to: point) {
                armedNonTextSelectionStartPoint = nil
                isSelectingText = true
                syncActiveTextDrag(true)
                AppPointerShape.reevaluateAfterInterfaceChange()
            }
            return
        }
        guard isSelectingText else {
            return
        }
        syncActiveTextDrag(true)
        updateTextSelection(focusPoint: point)
    }

    func handleDocumentMouseUp(with event: NSEvent) {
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
        let anchorPoint = textSelection.focusUTF16Offset
            >= textSelection.anchorUTF16Offset
            ? textSelection.focusPoint
            : textSelection.anchorPoint
        onPresentSelectedTextActions(
            text,
            textSelection.ordinal,
            CGPoint(
                x: anchorPoint.x - cueOrigin.x,
                y: anchorPoint.y - cueOrigin.y
            )
        )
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
        textSelection = TextSelection(
            ordinal: placement.ordinal,
            itemID: itemID,
            lineUTF16Range: hit.lineUTF16Range,
            anchorUTF16Offset: hit.utf16Offset,
            anchorPoint: hit.boundaryPoint,
            focusUTF16Offset: hit.utf16Offset,
            focusPoint: hit.boundaryPoint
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
            anchorPoint: anchorHit.boundaryPoint,
            focusUTF16Offset: focusHit.utf16Offset,
            focusPoint: focusHit.boundaryPoint
        )
        invalidateRow(candidate.placement.ordinal)
        return true
    }

    private func firstEnteredLineBand(
        from startPoint: CGPoint,
        to endPoint: CGPoint,
        using contentAdapter: any PlaybackVirtualReelContentAdapter
    ) -> (placement: PlaybackSubtitleFocusCuePlacement, lineRect: CGRect)? {
        let dy = endPoint.y - startPoint.y
        var bestMatch: (
            t: CGFloat,
            distance: CGFloat,
            placement: PlaybackSubtitleFocusCuePlacement,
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
              }),
              let hit = contentAdapter?.textSelectionHit(
                  at: currentSelection.ordinal,
                  point: focusPoint,
                  in: cueContentRect(for: placement.rect),
                  constrainedToLine: currentSelection.lineUTF16Range
              ),
              hit.lineUTF16Range == currentSelection.lineUTF16Range,
              hit.utf16Offset != currentSelection.focusUTF16Offset
        else {
            return
        }
        textSelection?.focusUTF16Offset = hit.utf16Offset
        textSelection?.focusPoint = hit.boundaryPoint
        invalidateRow(currentSelection.ordinal)
    }

    func clearTextSelection() {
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
        armedNonTextSelectionStartPoint = nil
        isSelectingText = false
        syncActiveTextDrag(false)
        guard let textSelection else {
            return
        }
        self.textSelection = nil
        invalidateRow(textSelection.ordinal)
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
