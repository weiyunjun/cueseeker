import AppKit
import CueSeekerCore
import QuartzCore

final class PlaybackSubtitleFocusReelDocumentView: NSView, PointerShapeProviding {
    struct TextSelection {
        let ordinal: Int
        let itemID: AnyHashable
        let lineUTF16Range: NSRange
        let anchorUTF16Offset: Int
        let anchorPoint: CGPoint
        var focusUTF16Offset: Int
        var focusPoint: CGPoint

        var range: NSRange {
            let lower = min(anchorUTF16Offset, focusUTF16Offset)
            return NSRange(
                location: lower,
                length: max(anchorUTF16Offset, focusUTF16Offset) - lower
            )
        }
    }

    struct CueFocusAnimation {
        var currentProgress: CGFloat
        var startProgress: CGFloat
        var targetProgress: CGFloat
        var startTime: TimeInterval
        var duration: TimeInterval
    }

    static let dragSelectionThreshold: CGFloat = 3.0
    static weak var activeTextDragView: PlaybackSubtitleFocusReelDocumentView?

    var onToggleCollageCueSelection: (Int) -> Void = { _ in }
    /// The text, the cue it came from, and where the menu hangs off inside that
    /// cue. A point in the document is no use on its own: the reel scrolls by
    /// laying its cues out somewhere else, so only the place inside the cue
    /// stays true.
    var onPresentSelectedTextActions: (String, Int, CGPoint) -> Void = { _, _, _ in }
    var onDismissSelectedTextActions: () -> Void = {}

    var layout = PlaybackSubtitleFocusVirtualReelLayout(
        viewportSize: .zero,
        totalCount: 0,
        loadedOrdinalRange: 0..<0,
        fractionalOrdinal: 0
    )
    var contentAdapter: (any PlaybackVirtualReelContentAdapter)?
    var contentSnapshot: PlaybackVirtualReelSnapshot?
    var lastPresentationStyleToken = AnyHashable(0)
    var selectedOrdinal: Int?
    var cueFocusAnimations: [Int: CueFocusAnimation] = [:]
    lazy var focusFrameDriver = PlaybackReelFrameDriver { [weak self] in
        self?.handleFocusAnimationTimer()
    }
    var focusFadeInDebounceDeadline: TimeInterval?
    var focusClockTime: TimeInterval = ProcessInfo.processInfo.systemUptime
    var isDrivenByExternalScrollAnimator = false {
        didSet {
            guard isDrivenByExternalScrollAnimator != oldValue else {
                return
            }
            if isDrivenByExternalScrollAnimator {
                stopFocusAnimationTimer()
            } else if focusFadeInDebounceDeadline != nil || hasRunningCueFocusAnimation {
                startFocusAnimationTimerIfNeeded()
            }
        }
    }
    var collageSelectedCueIDs: Set<Int64>?
    var collageCanSelectAnotherCue = true
    var textSelection: TextSelection?
    private(set) var placements: [PlaybackSubtitleFocusCuePlacement] = []
    /// Set while a drag started in this view is choosing text.
    var isSelectingText = false
    var armedNonTextSelectionStartPoint: CGPoint?
    var pendingCollageCueOrdinal: Int?

    override var isFlipped: Bool {
        true
    }

    override var acceptsFirstResponder: Bool {
        false
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            syncActiveTextDrag(false)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        drawContent(in: dirtyRect)
    }

    override func mouseDown(with event: NSEvent) {
        handleDocumentMouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        handleDocumentMouseDragged(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        handleDocumentMouseUp(with: event)
    }

    override func resetCursorRects() {
        addCursorRect(visibleRect, cursor: AppPointerShape.rectCursor(for: window))
    }

    override func cursorUpdate(with event: NSEvent) {
        AppPointerShape.restate(in: window)
    }

    // MARK: - Content Lifecycle & Invalidation

    func updateContent(
        _ contentAdapter: any PlaybackVirtualReelContentAdapter
    ) {
        let snapshot = contentAdapter.snapshot
        guard snapshot.isValid else {
            return
        }
        let presentationStyleToken = contentAdapter.presentationStyleToken
        if snapshot == contentSnapshot {
            if let previousAdapter = self.contentAdapter,
               previousAdapter !== contentAdapter {
                previousAdapter.invalidate()
                self.contentAdapter = contentAdapter
                lastPresentationStyleToken = presentationStyleToken
                resolveLocalPlacementsIfNeeded()
                needsDisplay = true
            }
            return
        }
        if let contentSnapshot,
           contentSnapshot.belongsToSameDataset(as: snapshot),
           (snapshot.revision < contentSnapshot.revision
               || snapshot.revision == contentSnapshot.revision) {
            if let previousAdapter = self.contentAdapter {
                if previousAdapter === contentAdapter {
                    invalidate()
                } else {
                    contentAdapter.invalidate()
                }
            }
            return
        }
        let isSameDataset = contentSnapshot?.belongsToSameDataset(as: snapshot) == true
        let preservesPresentationState = isSameDataset
            && self.contentAdapter === contentAdapter
            && lastPresentationStyleToken == presentationStyleToken
        if !preservesPresentationState {
            clearTextSelection()
        }
        if let previousAdapter = self.contentAdapter,
           previousAdapter !== contentAdapter {
            previousAdapter.invalidate()
        }
        if let contentSnapshot,
           !contentSnapshot.belongsToSameDataset(as: snapshot) {
            stopFocusAnimationTimer()
            focusFadeInDebounceDeadline = nil
            cueFocusAnimations.removeAll(keepingCapacity: true)
            placements.removeAll(keepingCapacity: true)
        }
        let previousPlacements = placements
        self.contentAdapter = contentAdapter
        contentSnapshot = snapshot
        lastPresentationStyleToken = presentationStyleToken
        resolveLocalPlacementsIfNeeded()
        if !preservesPresentationState || placements != previousPlacements {
            needsDisplay = true
        }
    }

    func updateCollageSelection(
        selectedCueIDs: Set<Int64>?,
        canSelectAnotherCue: Bool
    ) {
        guard collageSelectedCueIDs != selectedCueIDs
                || collageCanSelectAnotherCue != canSelectAnotherCue
        else {
            return
        }
        let changesMode = (collageSelectedCueIDs == nil) != (selectedCueIDs == nil)
        let changesAvailability = collageCanSelectAnotherCue != canSelectAnotherCue
        let changedCueIDs = (collageSelectedCueIDs ?? [])
            .symmetricDifference(selectedCueIDs ?? [])
        collageSelectedCueIDs = selectedCueIDs
        collageCanSelectAnotherCue = canSelectAnotherCue

        if changesMode {
            clearTextSelection()
            pendingCollageCueOrdinal = nil
            resolveLocalPlacementsIfNeeded()
            needsDisplay = true
        } else if changesAvailability {
            needsDisplay = true
        } else {
            for placement in placements {
                guard let cueID = cueID(at: placement.ordinal),
                      changedCueIDs.contains(cueID)
                else {
                    continue
                }
                invalidateRow(placement.ordinal)
            }
        }
    }

    func updateLocalLayout(_ layout: PlaybackSubtitleFocusVirtualReelLayout) {
        guard self.layout != layout else {
            return
        }
        let previousViewportSize = self.layout.viewportSize
        if self.layout.contentWidth != layout.contentWidth {
            clearTextSelection()
        }
        let previousPlacements = placements
        self.layout = layout
        resolveLocalPlacementsIfNeeded()
        if placements != previousPlacements
            || previousViewportSize != layout.viewportSize {
            needsDisplay = true
        }
    }

    func invalidate() {
        syncActiveTextDrag(false)
        isSelectingText = false
        armedNonTextSelectionStartPoint = nil
        isDrivenByExternalScrollAnimator = false
        stopFocusAnimationTimer()
        focusFadeInDebounceDeadline = nil
        cueFocusAnimations.removeAll(keepingCapacity: false)
        contentAdapter?.invalidate()
        contentAdapter = nil
        contentSnapshot = nil
        lastPresentationStyleToken = AnyHashable(0)
        selectedOrdinal = nil
        collageSelectedCueIDs = nil
        collageCanSelectAnotherCue = true
        textSelection = nil
        placements.removeAll(keepingCapacity: false)
    }

    // MARK: - Placement Calculation & Ordinal/Pixel Math

    func resolveLocalPlacementsIfNeeded() {
        guard !layout.loadedOrdinalRange.isEmpty,
              layout.viewportSize.width > 0,
              layout.viewportSize.height > 0,
              let lowerMeasurement = measurement(
                  at: layout.lowerOrdinal,
                  layout: layout
              ) else {
            placements = []
            return
        }

        let upperMeasurement = measurement(
            at: layout.upperOrdinal,
            layout: layout
        ) ?? lowerMeasurement
        let lowerTop = layout.lowerCueTop(
            lowerResolvedHeight: lowerMeasurement.resolvedHeight,
            upperResolvedHeight: upperMeasurement.resolvedHeight
        )
        var resolved: [Int: PlaybackSubtitleFocusCuePlacement] = [:]
        guard let lowerPlacement = placement(
            ordinal: layout.lowerOrdinal,
            top: lowerTop,
            measurement: lowerMeasurement,
            layout: layout
        ) else {
            placements = []
            return
        }
        resolved[layout.lowerOrdinal] = lowerPlacement

        if layout.upperOrdinal != layout.lowerOrdinal {
            guard let upperPlacement = placement(
                ordinal: layout.upperOrdinal,
                top: lowerTop + lowerMeasurement.resolvedHeight
                    + PlaybackSubtitleFocusMetrics.cueGap,
                measurement: upperMeasurement,
                layout: layout
            ) else {
                placements = []
                return
            }
            resolved[layout.upperOrdinal] = upperPlacement
        }

        var nextTop = lowerTop
        var outsideCount = 0
        if layout.lowerOrdinal > layout.loadedOrdinalRange.lowerBound {
            for ordinal in stride(
                from: layout.lowerOrdinal - 1,
                through: layout.loadedOrdinalRange.lowerBound,
                by: -1
            ) {
                guard let measurement = measurement(at: ordinal, layout: layout) else {
                    placements = []
                    return
                }
                let top = nextTop
                    - PlaybackSubtitleFocusMetrics.cueGap
                    - measurement.resolvedHeight
                guard let item = placement(
                    ordinal: ordinal,
                    top: top,
                    measurement: measurement,
                    layout: layout
                ) else {
                    placements = []
                    return
                }
                resolved[ordinal] = item
                nextTop = top
                if item.rect.maxY < 0 {
                    outsideCount += 1
                    if outsideCount
                        >= PlaybackVirtualReelLayout.overscanItemCount {
                        break
                    }
                }
            }
        }

        let lastSeedOrdinal = layout.upperOrdinal
        var nextBottom = resolved[lastSeedOrdinal]?.rect.maxY
            ?? resolved[layout.lowerOrdinal]?.rect.maxY
            ?? lowerTop
        outsideCount = 0
        if lastSeedOrdinal < layout.loadedOrdinalRange.upperBound - 1 {
            for ordinal in (lastSeedOrdinal + 1)..<layout.loadedOrdinalRange.upperBound {
                guard let measurement = measurement(at: ordinal, layout: layout) else {
                    placements = []
                    return
                }
                let top = nextBottom + PlaybackSubtitleFocusMetrics.cueGap
                guard let item = placement(
                    ordinal: ordinal,
                    top: top,
                    measurement: measurement,
                    layout: layout
                ) else {
                    placements = []
                    return
                }
                resolved[ordinal] = item
                nextBottom = item.rect.maxY
                if item.rect.minY > layout.viewportSize.height {
                    outsideCount += 1
                    if outsideCount
                        >= PlaybackVirtualReelLayout.overscanItemCount {
                        break
                    }
                }
            }
        }

        placements = resolved.values.sorted { $0.ordinal < $1.ordinal }
    }

    func fractionalOrdinal(
        afterMovingBy pixelTravel: CGFloat,
        from currentFractionalOrdinal: CGFloat
    ) -> CGFloat {
        guard !layout.loadedOrdinalRange.isEmpty,
              pixelTravel.isFinite, pixelTravel != 0 else {
            return layout.fractionalOrdinal
        }

        let range: Range<Int>
        if let firstPlacement = placements.first,
           let lastPlacement = placements.last {
            let lower = max(
                layout.loadedOrdinalRange.lowerBound,
                firstPlacement.ordinal
            )
            let upper = min(
                layout.loadedOrdinalRange.upperBound,
                lastPlacement.ordinal + 1
            )
            range = lower..<max(lower, upper)
        } else {
            range = layout.loadedOrdinalRange
        }
        var position = PlaybackSubtitleFocusVirtualReelLayout
            .clampedFractionalOrdinal(currentFractionalOrdinal, to: range)
        var remaining = abs(pixelTravel)
        let movesForward = pixelTravel > 0
        var safetyCount = 0

        while remaining > 0.000_1, safetyCount < range.count + 1 {
            safetyCount += 1
            if movesForward {
                guard position < CGFloat(range.upperBound - 1) else {
                    break
                }
                let lower = Int(floor(position))
                let upper = lower + 1
                guard let lowerMeasurement = measurement(at: lower, layout: layout),
                      let upperMeasurement = measurement(at: upper, layout: layout) else {
                    break
                }
                let distance = layout.adjacentCenterDistance(
                    from: lowerMeasurement.resolvedHeight,
                    to: upperMeasurement.resolvedHeight
                )
                guard distance > 0 else {
                    position = CGFloat(upper)
                    continue
                }
                let fraction = position - CGFloat(lower)
                let distanceToBoundary = (1 - fraction) * distance
                if remaining < distanceToBoundary {
                    position += remaining / distance
                    remaining = 0
                } else {
                    position = CGFloat(upper)
                    remaining -= distanceToBoundary
                }
            } else {
                guard position > CGFloat(range.lowerBound) else {
                    break
                }
                let upper = Int(ceil(position))
                let lower = upper - 1
                guard let lowerMeasurement = measurement(at: lower, layout: layout),
                      let upperMeasurement = measurement(at: upper, layout: layout) else {
                    break
                }
                let distance = layout.adjacentCenterDistance(
                    from: lowerMeasurement.resolvedHeight,
                    to: upperMeasurement.resolvedHeight
                )
                guard distance > 0 else {
                    position = CGFloat(lower)
                    continue
                }
                let fraction = position - CGFloat(lower)
                let distanceToBoundary = fraction * distance
                if remaining < distanceToBoundary {
                    position -= remaining / distance
                    remaining = 0
                } else {
                    position = CGFloat(lower)
                    remaining -= distanceToBoundary
                }
            }
        }

        return PlaybackSubtitleFocusVirtualReelLayout.clampedFractionalOrdinal(
            position,
            to: range
        )
    }

    var visibleCueCenterCapacity: Int {
        guard !placements.isEmpty else {
            return 1
        }
        let count = placements.reduce(into: 0) { result, placement in
            if placement.rect.midY >= 0,
               placement.rect.midY <= layout.viewportSize.height {
                result += 1
            }
        }
        return max(1, count)
    }

    // MARK: - Timeline & Content Geometry

    func measurement(
        at ordinal: Int,
        layout: PlaybackSubtitleFocusVirtualReelLayout
    ) -> PlaybackSubtitleFocusCueMeasurement? {
        contentAdapter?.extent(
            at: ordinal,
            isSelected: ordinal == selectedOrdinal,
            contentWidth: cueContentWidth(for: layout.contentWidth),
            viewportHeight: layout.viewportSize.height
        )
    }

    func placement(
        ordinal: Int,
        top: CGFloat,
        measurement: PlaybackSubtitleFocusCueMeasurement,
        layout: PlaybackSubtitleFocusVirtualReelLayout
    ) -> PlaybackSubtitleFocusCuePlacement? {
        guard let itemID = contentAdapter?.itemID(at: ordinal) else {
            return nil
        }
        return PlaybackSubtitleFocusCuePlacement(
            ordinal: ordinal,
            itemID: itemID,
            rect: CGRect(
                x: (layout.viewportSize.width - layout.contentWidth) / 2,
                y: top,
                width: layout.contentWidth,
                height: measurement.resolvedHeight
            ),
            extent: measurement
        )
    }
}
