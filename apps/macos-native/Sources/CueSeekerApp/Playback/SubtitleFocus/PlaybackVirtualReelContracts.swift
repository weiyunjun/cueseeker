import AppKit

struct PlaybackVirtualReelItemExtent: Equatable {
    let visualLineCount: Int
    let visualLineStackHeight: CGFloat
    let resolvedContentHeight: CGFloat
    let firstVisualLineCenterOffset: CGFloat
    let naturalHeight: CGFloat
    let resolvedHeight: CGFloat
    let isOversized: Bool
}

struct PlaybackVirtualReelSnapshot: Equatable {
    let datasetID: AnyHashable
    let generation: UInt64
    let revision: UInt64
    let totalCount: Int
    let loadedOrdinalRange: Range<Int>
    let loadedItemCount: Int
    let isComplete: Bool

    var isValid: Bool {
        totalCount >= 0
            && loadedOrdinalRange.lowerBound >= 0
            && loadedOrdinalRange.upperBound >= loadedOrdinalRange.lowerBound
            && loadedOrdinalRange.upperBound <= totalCount
            && loadedItemCount == loadedOrdinalRange.count
            && (!isComplete || (
                loadedOrdinalRange == 0..<totalCount
                    && loadedItemCount == totalCount
            ))
    }

    func belongsToSameDataset(as other: Self) -> Bool {
        datasetID == other.datasetID && generation == other.generation
    }
}

struct PlaybackVirtualReelSelectionCommit: Equatable {
    let datasetID: AnyHashable
    let generation: UInt64
    let ordinal: Int
}

typealias PlaybackTextSelectionHit = (
    lineUTF16Range: NSRange,
    utf16Offset: Int,
    boundaryPoint: CGPoint
)

struct PlaybackVirtualReelLayout: Equatable {
    static let overscanItemCount = 4
    static let edgeInset = WorkbenchControlMetrics.redesignSpacing6

    let viewportSize: CGSize
    let totalCount: Int
    let focusAnchorY: CGFloat
    let loadedOrdinalRange: Range<Int>
    let fractionalOrdinal: CGFloat
    let usesFullWidth: Bool

    init(
        viewportSize: CGSize,
        totalCount: Int,
        loadedOrdinalRange: Range<Int>,
        fractionalOrdinal: CGFloat,
        usesFullWidth: Bool = false
    ) {
        self.viewportSize = CGSize(
            width: max(0, viewportSize.width),
            height: max(0, viewportSize.height)
        )
        self.totalCount = max(0, totalCount)
        focusAnchorY = self.viewportSize.height / 2
        let lower = min(max(0, loadedOrdinalRange.lowerBound), self.totalCount)
        let upper = min(
            max(lower, loadedOrdinalRange.upperBound),
            self.totalCount
        )
        self.loadedOrdinalRange = lower..<upper
        self.fractionalOrdinal = Self.clampedFractionalOrdinal(
            fractionalOrdinal,
            to: self.loadedOrdinalRange
        )
        self.usesFullWidth = usesFullWidth
    }

    var lowerOrdinal: Int {
        guard !loadedOrdinalRange.isEmpty else {
            return 0
        }
        return min(
            loadedOrdinalRange.upperBound - 1,
            max(loadedOrdinalRange.lowerBound, Int(floor(fractionalOrdinal)))
        )
    }

    var upperOrdinal: Int {
        min(max(loadedOrdinalRange.lowerBound, lowerOrdinal + 1), max(
            loadedOrdinalRange.lowerBound,
            loadedOrdinalRange.upperBound - 1
        ))
    }

    var interpolationFraction: CGFloat {
        guard upperOrdinal != lowerOrdinal else {
            return 0
        }
        return fractionalOrdinal - CGFloat(lowerOrdinal)
    }

    var nearestOrdinal: Int {
        guard !loadedOrdinalRange.isEmpty else {
            return 0
        }
        return min(
            loadedOrdinalRange.upperBound - 1,
            max(
                loadedOrdinalRange.lowerBound,
                Int(fractionalOrdinal.rounded())
            )
        )
    }

    func acceptedTop(forResolvedHeight height: CGFloat) -> CGFloat {
        focusAnchorY - max(0, height) / 2
    }

    func adjacentCenterDistance(
        from currentHeight: CGFloat,
        to targetHeight: CGFloat
    ) -> CGFloat {
        max(0, currentHeight) / 2
            + PlaybackSubtitleFocusMetrics.cueGap
            + max(0, targetHeight) / 2
    }

    func lowerCueTop(
        lowerResolvedHeight: CGFloat,
        upperResolvedHeight: CGFloat
    ) -> CGFloat {
        acceptedTop(forResolvedHeight: lowerResolvedHeight)
            - interpolationFraction * adjacentCenterDistance(
                from: lowerResolvedHeight,
                to: upperResolvedHeight
            )
    }

    static func clampedFractionalOrdinal(
        _ value: CGFloat,
        to range: Range<Int>
    ) -> CGFloat {
        guard !range.isEmpty else {
            return 0
        }
        let finiteValue = value.isFinite ? value : CGFloat(range.lowerBound)
        return min(
            CGFloat(range.upperBound - 1),
            max(CGFloat(range.lowerBound), finiteValue)
        )
    }

    var contentWidth: CGFloat {
        let insetWidth = viewportSize.width - PlaybackSubtitleFocusMetrics.contentInset * 2
        return max(
            0,
            usesFullWidth
                ? insetWidth
                : min(
                    PlaybackSubtitleFocusMetrics.contentMaxWidth,
                    insetWidth
                )
        )
    }

    func edgeClampShift(
        firstItemTop: CGFloat?,
        lastItemBottom: CGFloat?
    ) -> CGFloat {
        guard viewportSize.height > 0 else {
            return 0
        }
        let topEdge = Self.edgeInset
        let bottomEdge = viewportSize.height - Self.edgeInset

        if let firstItemTop,
           let lastItemBottom,
           (lastItemBottom - firstItemTop) + Self.edgeInset * 2 <= viewportSize.height
        {
            return topEdge - firstItemTop
        }
        if let firstItemTop, firstItemTop > topEdge {
            return topEdge - firstItemTop
        }
        if let lastItemBottom, lastItemBottom < bottomEdge {
            return bottomEdge - lastItemBottom
        }
        return 0
    }

    func resolvePlacements(
        itemID: (Int) -> AnyHashable?,
        extent: (Int) -> PlaybackVirtualReelItemExtent?
    ) -> [PlaybackVirtualReelItemPlacement] {
        guard !loadedOrdinalRange.isEmpty,
              viewportSize.width > 0,
              viewportSize.height > 0
        else {
            return []
        }

        let originX = (viewportSize.width - contentWidth) / 2
        let itemWidth = contentWidth
        let gap = PlaybackSubtitleFocusMetrics.cueGap

        func makePlacement(
            ordinal: Int,
            top: CGFloat,
            measurement: PlaybackVirtualReelItemExtent
        ) -> PlaybackVirtualReelItemPlacement? {
            guard let resolvedID = itemID(ordinal) else {
                return nil
            }
            return PlaybackVirtualReelItemPlacement(
                ordinal: ordinal,
                itemID: resolvedID,
                rect: CGRect(
                    x: originX,
                    y: top,
                    width: itemWidth,
                    height: measurement.resolvedHeight
                ),
                extent: measurement
            )
        }

        guard let lowerMeasurement = extent(lowerOrdinal) else {
            return []
        }
        let upperMeasurement = extent(upperOrdinal) ?? lowerMeasurement
        let lowerTop = lowerCueTop(
            lowerResolvedHeight: lowerMeasurement.resolvedHeight,
            upperResolvedHeight: upperMeasurement.resolvedHeight
        )

        var resolved: [Int: PlaybackVirtualReelItemPlacement] = [:]
        guard let lowerPlacement = makePlacement(
            ordinal: lowerOrdinal,
            top: lowerTop,
            measurement: lowerMeasurement
        ) else {
            return []
        }
        resolved[lowerOrdinal] = lowerPlacement

        if upperOrdinal != lowerOrdinal {
            guard let upperPlacement = makePlacement(
                ordinal: upperOrdinal,
                top: lowerTop + lowerMeasurement.resolvedHeight + gap,
                measurement: upperMeasurement
            ) else {
                return []
            }
            resolved[upperOrdinal] = upperPlacement
        }

        var topmostOrdinal = lowerOrdinal
        var topmostY = lowerPlacement.rect.minY
        var bottommostOrdinal = upperOrdinal
        var bottommostY = (resolved[upperOrdinal] ?? lowerPlacement).rect.maxY

        func prependOne() -> PlaybackVirtualReelItemPlacement? {
            guard topmostOrdinal > loadedOrdinalRange.lowerBound else {
                return nil
            }
            let ordinal = topmostOrdinal - 1
            guard let measurement = extent(ordinal),
                  let item = makePlacement(
                      ordinal: ordinal,
                      top: topmostY - gap - measurement.resolvedHeight,
                      measurement: measurement
                  )
            else {
                return nil
            }
            resolved[ordinal] = item
            topmostOrdinal = ordinal
            topmostY = item.rect.minY
            return item
        }

        func appendOne() -> PlaybackVirtualReelItemPlacement? {
            guard bottommostOrdinal < loadedOrdinalRange.upperBound - 1 else {
                return nil
            }
            let ordinal = bottommostOrdinal + 1
            guard let measurement = extent(ordinal),
                  let item = makePlacement(
                      ordinal: ordinal,
                      top: bottommostY + gap,
                      measurement: measurement
                  )
            else {
                return nil
            }
            resolved[ordinal] = item
            bottommostOrdinal = ordinal
            bottommostY = item.rect.maxY
            return item
        }

        let topEdge = Self.edgeInset
        let bottomEdge = viewportSize.height - Self.edgeInset
        let availableClampedHeight = max(0, viewportSize.height - Self.edgeInset * 2)
        let hasFirstEnd = loadedOrdinalRange.lowerBound == 0
        let hasLastEnd = totalCount > 0 && loadedOrdinalRange.upperBound == totalCount

        // Phase 1: Walk far enough toward dataset ends to compute the exact edge-clamp shift.
        if hasFirstEnd {
            while topmostOrdinal > 0,
                  topmostY > topEdge
                  || (hasLastEnd && (bottommostY - topmostY) <= availableClampedHeight)
            {
                guard prependOne() != nil else { return [] }
            }
        }
        if hasLastEnd {
            while bottommostOrdinal < totalCount - 1,
                  bottommostY < bottomEdge
                  || (hasFirstEnd && (bottommostY - topmostY) <= availableClampedHeight)
            {
                guard appendOne() != nil else { return [] }
            }
        }

        let shift = edgeClampShift(
            firstItemTop: hasFirstEnd ? resolved[0]?.rect.minY : nil,
            lastItemBottom: hasLastEnd ? resolved[totalCount - 1]?.rect.maxY : nil
        )

        // Phase 2: Fill the shifted viewport plus overscan beyond both edges.
        var outsideTopCount = (topmostOrdinal..<lowerOrdinal).reduce(0) { count, ordinal in
            count + ((resolved[ordinal]?.rect.maxY ?? 0) + shift < 0 ? 1 : 0)
        }
        while topmostOrdinal > loadedOrdinalRange.lowerBound,
              outsideTopCount < Self.overscanItemCount
        {
            guard let item = prependOne() else { return [] }
            if item.rect.maxY + shift < 0 {
                outsideTopCount += 1
            }
        }

        var outsideBottomCount = upperOrdinal < bottommostOrdinal
            ? ((upperOrdinal + 1)...bottommostOrdinal).reduce(0) { count, ordinal in
                count + ((resolved[ordinal]?.rect.minY ?? 0) + shift > viewportSize.height ? 1 : 0)
            }
            : 0
        while bottommostOrdinal < loadedOrdinalRange.upperBound - 1,
              outsideBottomCount < Self.overscanItemCount
        {
            guard let item = appendOne() else { return [] }
            if item.rect.minY + shift > viewportSize.height {
                outsideBottomCount += 1
            }
        }

        return (topmostOrdinal...bottommostOrdinal).compactMap { ordinal in
            guard let item = resolved[ordinal] else { return nil }
            guard shift != 0 else { return item }
            return PlaybackVirtualReelItemPlacement(
                ordinal: item.ordinal,
                itemID: item.itemID,
                rect: item.rect.offsetBy(dx: 0, dy: shift),
                extent: item.extent
            )
        }
    }

    func visibleCueCapacity(
        for placements: [PlaybackVirtualReelItemPlacement]
    ) -> Int {
        guard !placements.isEmpty else {
            return 1
        }
        let topEdge = Self.edgeInset - 0.5
        let bottomEdge = viewportSize.height - Self.edgeInset + 0.5
        let count = placements.reduce(into: 0) { result, placement in
            if placement.rect.minY >= topEdge, placement.rect.maxY <= bottomEdge {
                result += 1
            }
        }
        return max(1, count)
    }
}

struct PlaybackVirtualReelItemPlacement: Equatable {
    let ordinal: Int
    let itemID: AnyHashable
    let rect: CGRect
    let extent: PlaybackVirtualReelItemExtent
}

struct PlaybackSubtitleFocusNativeScrollbarMetrics: Equatable {
    let totalCount: Int
    let fractionalOrdinal: CGFloat
    let visibleCueCapacity: Int

    init(
        totalCount: Int,
        fractionalOrdinal: CGFloat,
        visibleCueCapacity: Int
    ) {
        self.totalCount = max(0, totalCount)
        self.fractionalOrdinal = fractionalOrdinal.isFinite
            ? fractionalOrdinal
            : 0
        self.visibleCueCapacity = max(1, visibleCueCapacity)
    }

    var presentation: TableScrollbarPresentation {
        guard totalCount > visibleCueCapacity else {
            return TableScrollbarPresentation()
        }
        let lastOrdinal = max(0, totalCount - 1)
        let boundedOrdinal = min(
            CGFloat(lastOrdinal),
            max(0, fractionalOrdinal)
        )
        return TableScrollbarPresentation(
            vertical: TableScrollbarAxisPresentation(
                visibleFraction: min(
                    1,
                    CGFloat(max(1, visibleCueCapacity)) / CGFloat(totalCount)
                ),
                positionFraction: lastOrdinal > 0
                    ? boundedOrdinal / CGFloat(lastOrdinal)
                    : 0
            )
        )
    }

    func fractionalOrdinal(for positionFraction: CGFloat) -> CGFloat {
        let fraction = positionFraction.isFinite
            ? min(1, max(0, positionFraction))
            : 0
        return fraction * CGFloat(max(0, totalCount - 1))
    }
}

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
