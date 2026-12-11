import AppKit
import CueSeekerCore

struct PlaybackVirtualReelItemExtent: Equatable {
    let visualLineCount: Int
    let visualLineStackHeight: CGFloat
    let resolvedContentHeight: CGFloat
    let firstVisualLineCenterOffset: CGFloat
    let resolvedHeight: CGFloat
    var isOversized: Bool

    func resolved(forViewportHeight viewportHeight: CGFloat) -> Self {
        var copy = self; copy.isOversized = viewportHeight > 0 && resolvedHeight > viewportHeight; return copy
    }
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

enum PlaybackVirtualReelResizeAnchor: Equatable {
    enum LineTarget: Equatable { case textCharacter(utf16Location: Int), metadata }
    case topOrigin
    case centeredCue(ordinal: Int)
    case visualLine(ordinal: Int, itemID: AnyHashable, target: LineTarget, topOffset: CGFloat)
}

struct PlaybackVirtualReelLineBand: Equatable {
    let target: PlaybackVirtualReelResizeAnchor.LineTarget
    let minY: CGFloat, maxY: CGFloat
    let characterRange: NSRange?
}

struct PlaybackVirtualReelStepTarget: Equatable {
    let ordinal: Int, scrollPosition: CGFloat, changesFocus: Bool
}

struct PlaybackVirtualReelLayout: Equatable {
    static let overscanItemCount = 4
    static let edgeInset: CGFloat = WorkbenchControlMetrics.redesignSpacing5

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
        let upper = min(max(lower, loadedOrdinalRange.upperBound), self.totalCount)
        self.loadedOrdinalRange = lower..<upper
        self.fractionalOrdinal = Self.clampedFractionalOrdinal(
            fractionalOrdinal, to: self.loadedOrdinalRange, allowsLastItemTail: self.totalCount > 0 && upper == self.totalCount
        )
        self.usesFullWidth = usesFullWidth
    }

    var hasLastEnd: Bool { totalCount > 0 && loadedOrdinalRange.upperBound == totalCount }

    var lowerOrdinal: Int {
        loadedOrdinalRange.isEmpty ? 0 : min(loadedOrdinalRange.upperBound - 1, max(loadedOrdinalRange.lowerBound, Int(floor(fractionalOrdinal))))
    }

    var upperOrdinal: Int {
        min(max(loadedOrdinalRange.lowerBound, lowerOrdinal + 1), max(loadedOrdinalRange.lowerBound, loadedOrdinalRange.upperBound - 1))
    }

    var interpolationFraction: CGFloat {
        upperOrdinal == lowerOrdinal ? 0 : min(1, max(0, fractionalOrdinal - CGFloat(lowerOrdinal)))
    }

    var tailFraction: CGFloat {
        (upperOrdinal == lowerOrdinal && hasLastEnd) ? min(1, max(0, fractionalOrdinal - CGFloat(lowerOrdinal))) : 0
    }

    var nearestOrdinal: Int {
        loadedOrdinalRange.isEmpty ? 0 : min(loadedOrdinalRange.upperBound - 1, max(loadedOrdinalRange.lowerBound, Int(fractionalOrdinal.rounded())))
    }

    var resolvedEdgeInset: CGFloat {
        min(Self.edgeInset, max(0, viewportSize.height / 2))
    }

    var usableViewportHeight: CGFloat {
        max(0, viewportSize.height - resolvedEdgeInset * 2)
    }

    func acceptedTop(forResolvedHeight height: CGFloat) -> CGFloat {
        max(resolvedEdgeInset, focusAnchorY - max(0, height) / 2)
    }

    func adjacentTravelDistance(from currentHeight: CGFloat, to targetHeight: CGFloat) -> CGFloat {
        acceptedTop(forResolvedHeight: currentHeight) + max(0, currentHeight) + PlaybackSubtitleFocusMetrics.cueGap - acceptedTop(forResolvedHeight: targetHeight)
    }

    func tailTravelDistance(forResolvedHeight height: CGFloat) -> CGFloat {
        max(0, max(0, height) - usableViewportHeight)
    }

    func lowerCueTop(lowerResolvedHeight: CGFloat, upperResolvedHeight: CGFloat) -> CGFloat {
        let travel = upperOrdinal != lowerOrdinal
            ? interpolationFraction * adjacentTravelDistance(from: lowerResolvedHeight, to: upperResolvedHeight)
            : tailFraction * tailTravelDistance(forResolvedHeight: lowerResolvedHeight)
        return acceptedTop(forResolvedHeight: lowerResolvedHeight) - travel
    }

    static func clampedFractionalOrdinal(_ value: CGFloat, to range: Range<Int>, allowsLastItemTail: Bool = false) -> CGFloat {
        guard !range.isEmpty else { return 0 }
        let finite = value.isFinite ? value : CGFloat(range.lowerBound)
        return min(CGFloat(allowsLastItemTail ? range.upperBound : range.upperBound - 1), max(CGFloat(range.lowerBound), finite))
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
        let topEdge = resolvedEdgeInset
        let bottomEdge = viewportSize.height - topEdge

        if let firstItemTop,
           let lastItemBottom,
           (lastItemBottom - firstItemTop) + topEdge * 2 <= viewportSize.height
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
        resolveLayout(itemID: itemID, extent: extent).placements
    }

    func resolveLayout(
        itemID: (Int) -> AnyHashable?,
        extent: (Int) -> PlaybackVirtualReelItemExtent?
    ) -> (placements: [PlaybackVirtualReelItemPlacement], edgeClampShift: CGFloat) {
        guard !loadedOrdinalRange.isEmpty,
              viewportSize.width > 0,
              viewportSize.height > 0
        else {
            return ([], 0)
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
            return ([], 0)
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
            return ([], 0)
        }
        resolved[lowerOrdinal] = lowerPlacement

        if upperOrdinal != lowerOrdinal {
            guard let upperPlacement = makePlacement(
                ordinal: upperOrdinal,
                top: lowerTop + lowerMeasurement.resolvedHeight + gap,
                measurement: upperMeasurement
            ) else {
                return ([], 0)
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

        let topEdge = resolvedEdgeInset
        let bottomEdge = viewportSize.height - topEdge
        let availableClampedHeight = usableViewportHeight
        let hasFirstEnd = loadedOrdinalRange.lowerBound == 0

        // Phase 1: Walk far enough toward dataset ends to compute the exact edge-clamp shift.
        if hasFirstEnd {
            while topmostOrdinal > 0,
                  topmostY > topEdge
                  || (hasLastEnd && (bottommostY - topmostY) <= availableClampedHeight)
            {
                guard prependOne() != nil else { return ([], 0) }
            }
        }
        if hasLastEnd {
            while bottommostOrdinal < totalCount - 1,
                  bottommostY < bottomEdge
                  || (hasFirstEnd && (bottommostY - topmostY) <= availableClampedHeight)
            {
                guard appendOne() != nil else { return ([], 0) }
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
            guard let item = prependOne() else { return ([], 0) }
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
            guard let item = appendOne() else { return ([], 0) }
            if item.rect.minY + shift > viewportSize.height {
                outsideBottomCount += 1
            }
        }

        let placements: [PlaybackVirtualReelItemPlacement] = (topmostOrdinal...bottommostOrdinal).compactMap { ordinal in
            guard let item = resolved[ordinal] else { return nil }
            guard shift != 0 else { return item }
            return PlaybackVirtualReelItemPlacement(
                ordinal: item.ordinal,
                itemID: item.itemID,
                rect: item.rect.offsetBy(dx: 0, dy: shift),
                extent: item.extent
            )
        }
        return (placements, shift)
    }

    func focusedOrdinal(in placements: [PlaybackVirtualReelItemPlacement], edgeClampShift: CGFloat) -> Int {
        guard !placements.isEmpty else { return nearestOrdinal }
        var best = (ordinal: placements[0].ordinal, interval: CGFloat.greatestFiniteMagnitude, center: CGFloat.greatestFiniteMagnitude)
        for placement in placements {
            let minY = placement.rect.minY - edgeClampShift, maxY = placement.rect.maxY - edgeClampShift
            let interval = focusAnchorY < minY ? (minY - focusAnchorY) : (focusAnchorY > maxY ? focusAnchorY - maxY : 0)
            let center = abs((minY + maxY) / 2 - focusAnchorY)
            if interval < best.interval - 0.000_1 || (abs(interval - best.interval) <= 0.000_1 && center < best.center) {
                best = (placement.ordinal, interval, center)
            }
        }
        return best.ordinal
    }

    func fractionalOrdinal(afterMovingBy pixelTravel: CGFloat, from startPosition: CGFloat, within range: Range<Int>? = nil, extent: (Int) -> PlaybackVirtualReelItemExtent?) -> CGFloat {
        let activeRange = range ?? loadedOrdinalRange
        guard !activeRange.isEmpty, pixelTravel.isFinite else { return fractionalOrdinal }
        let lastOrdinal = activeRange.upperBound - 1
        let lastTail = (totalCount > 0 && activeRange.upperBound == totalCount)
            ? (extent(lastOrdinal).map { tailTravelDistance(forResolvedHeight: $0.resolvedHeight) } ?? 0) : 0
        let loLimit = CGFloat(activeRange.lowerBound), hiLimit = lastTail > 0 ? CGFloat(activeRange.upperBound) : CGFloat(lastOrdinal)
        var pos = min(hiLimit, max(loLimit, startPosition.isFinite ? startPosition : loLimit))
        guard pixelTravel != 0 else { return pos }
        var remaining = abs(pixelTravel), safety = 0
        let forward = pixelTravel > 0
        while remaining > 0.000_1, safety < activeRange.count + 2, forward ? (pos < hiLimit) : (pos > loLimit) {
            safety += 1
            let inTail = forward ? (pos >= CGFloat(lastOrdinal)) : (pos > CGFloat(lastOrdinal))
            let segStart = inTail ? lastOrdinal : (forward ? Int(floor(pos)) : Int(ceil(pos)) - 1)
            let segDist: CGFloat
            if inTail { segDist = lastTail } else {
                guard let lo = extent(segStart), let hi = extent(segStart + 1) else { break }
                segDist = adjacentTravelDistance(from: lo.resolvedHeight, to: hi.resolvedHeight)
            }
            let boundary = CGFloat(forward ? segStart + 1 : segStart)
            guard segDist > 0 else { pos = boundary; continue }
            let toBoundary = (forward ? (1 - (pos - CGFloat(segStart))) : (pos - CGFloat(segStart))) * segDist
            if remaining < toBoundary { pos += (forward ? remaining : -remaining) / segDist; remaining = 0 } else { pos = boundary; remaining -= toBoundary }
        }
        return min(hiLimit, max(loLimit, pos))
    }

    func pixelTravel(from startPosition: CGFloat, to endPosition: CGFloat, extent: (Int) -> PlaybackVirtualReelItemExtent?) -> CGFloat? {
        guard !loadedOrdinalRange.isEmpty, startPosition.isFinite, endPosition.isFinite else { return nil }
        guard abs(endPosition - startPosition) > 0.000_001 else { return 0 }
        let low = min(startPosition, endPosition), high = max(startPosition, endPosition), lastOrdinal = loadedOrdinalRange.upperBound - 1
        guard Int(floor(high)) - Int(floor(low)) <= 12 else { return nil }
        var cursor = low, total: CGFloat = 0
        while cursor < high - 0.000_001 {
            if cursor >= CGFloat(lastOrdinal) {
                guard hasLastEnd, let last = extent(lastOrdinal) else { return nil }
                total += (high - cursor) * tailTravelDistance(forResolvedHeight: last.resolvedHeight)
                break
            }
            let lower = Int(floor(cursor)), segEnd = min(high, CGFloat(lower + 1))
            guard let lo = extent(lower), let hi = extent(lower + 1) else { return nil }
            total += (segEnd - cursor) * adjacentTravelDistance(from: lo.resolvedHeight, to: hi.resolvedHeight)
            cursor = segEnd
        }
        return endPosition >= startPosition ? total : -total
    }

    func effectiveVisualScrollPosition(edgeClampShift: CGFloat, extent: (Int) -> PlaybackVirtualReelItemExtent?) -> CGFloat {
        abs(edgeClampShift) > 0.001 ? fractionalOrdinal(afterMovingBy: -edgeClampShift, from: fractionalOrdinal, within: loadedOrdinalRange, extent: extent) : fractionalOrdinal
    }

    func nextDiscreteStep(fromOrdinal currentOrdinal: Int, direction: SubtitleFocusNavigationDirection, itemID: (Int) -> AnyHashable?, extent: (Int) -> PlaybackVirtualReelItemExtent?, lineBands: (Int) -> [PlaybackVirtualReelLineBand]) -> PlaybackVirtualReelStepTarget? {
        let (placements, shift) = resolveLayout(itemID: itemID, extent: extent)
        let vh = viewportSize.height
        guard !placements.isEmpty, vh > 0 else { return nil }
        let eps: CGFloat = 0.5, gap = PlaybackSubtitleFocusMetrics.cueGap, forward = direction == .forward
        let topEdge = resolvedEdgeInset, bottomEdge = vh - topEdge, usableHeight = usableViewportHeight
        let isAtDatasetBoundary = forward
            ? (hasLastEnd && currentOrdinal == totalCount - 1)
            : (loadedOrdinalRange.lowerBound == 0 && currentOrdinal == 0)
        if let current = placements.first(where: { $0.ordinal == currentOrdinal }),
           forward
               ? (current.rect.maxY > (isAtDatasetBoundary ? bottomEdge : vh) + eps)
               : (current.rect.minY < (isAtDatasetBoundary ? topEdge : 0) - eps)
        {
            if !current.extent.isOversized {
                return PlaybackVirtualReelStepTarget(ordinal: currentOrdinal, scrollPosition: CGFloat(currentOrdinal), changesFocus: false)
            }
            var rawStep = vh
            let bands = forward ? lineBands(currentOrdinal) : Array(lineBands(currentOrdinal).reversed())
            for band in bands {
                let top = current.rect.minY + band.minY, bottom = current.rect.minY + band.maxY
                if forward ? (top < vh - eps && bottom > vh + eps) : (top < -eps && bottom > eps) {
                    let aligned = forward ? top : (vh - bottom)
                    if aligned > eps { rawStep = aligned }
                    break
                }
            }
            var edgeY = forward ? (placements.last?.rect.maxY ?? current.rect.maxY) : (placements.first?.rect.minY ?? current.rect.minY)
            var edgeOrdinal = forward ? (placements.last?.ordinal ?? currentOrdinal) : (placements.first?.ordinal ?? currentOrdinal)
            while forward ? (edgeOrdinal < loadedOrdinalRange.upperBound - 1 && edgeY - bottomEdge < rawStep) : (edgeOrdinal > loadedOrdinalRange.lowerBound && topEdge - edgeY < rawStep) {
                edgeOrdinal += forward ? 1 : -1
                guard let nextExtent = extent(edgeOrdinal) else { break }
                edgeY += (forward ? 1 : -1) * (gap + nextExtent.resolvedHeight)
            }
            let hitsEnd = forward ? (hasLastEnd && edgeOrdinal == totalCount - 1) : (loadedOrdinalRange.lowerBound == 0 && edgeOrdinal == 0)
            let step = hitsEnd ? min(rawStep, forward ? max(0, edgeY - bottomEdge) : max(0, topEdge - edgeY)) : rawStep
            if step > eps {
                let fromPos = effectiveVisualScrollPosition(edgeClampShift: shift, extent: extent)
                let targetPos = fractionalOrdinal(afterMovingBy: forward ? step : -step, from: fromPos, within: loadedOrdinalRange, extent: extent)
                return PlaybackVirtualReelStepTarget(ordinal: currentOrdinal, scrollPosition: targetPos, changesFocus: false)
            }
        }
        let targetOrdinal = currentOrdinal + (forward ? 1 : -1)
        guard targetOrdinal >= 0, targetOrdinal < totalCount, loadedOrdinalRange.contains(targetOrdinal), let targetExtent = extent(targetOrdinal) else { return nil }
        if targetExtent.isOversized {
            let pos = forward ? CGFloat(targetOrdinal) : fractionalOrdinal(afterMovingBy: targetExtent.resolvedHeight - usableHeight, from: CGFloat(targetOrdinal), within: loadedOrdinalRange, extent: extent)
            return PlaybackVirtualReelStepTarget(ordinal: targetOrdinal, scrollPosition: pos, changesFocus: true)
        }
        if let targetPlacement = placements.first(where: { $0.ordinal == targetOrdinal }),
           forward ? (targetPlacement.rect.midY <= focusAnchorY + eps && targetPlacement.rect.minY >= topEdge - eps)
                   : (targetPlacement.rect.midY >= focusAnchorY - eps && targetPlacement.rect.maxY <= bottomEdge + eps)
        {
            let stationaryPos = ((forward && shift < -eps) || (!forward && shift > eps)) ? CGFloat(targetOrdinal) : fractionalOrdinal
            return PlaybackVirtualReelStepTarget(ordinal: targetOrdinal, scrollPosition: stationaryPos, changesFocus: true)
        }
        return PlaybackVirtualReelStepTarget(ordinal: targetOrdinal, scrollPosition: CGFloat(targetOrdinal), changesFocus: true)
    }

    private func isPinnedAtDatasetEdge(in placements: [PlaybackVirtualReelItemPlacement], eps: CGFloat = 0.5) -> Bool {
        let topEdge = resolvedEdgeInset
        let bottomEdge = viewportSize.height - topEdge
        return placements.first.map { $0.ordinal == 0 && $0.rect.minY >= topEdge - eps } == true
            || (hasLastEnd && placements.last.map { $0.ordinal == totalCount - 1 && $0.rect.maxY <= bottomEdge + eps } == true)
    }

    func shouldStayInPlaceOnSettle(placements: [PlaybackVirtualReelItemPlacement], edgeClampShift: CGFloat) -> Bool {
        let eps: CGFloat = 0.5
        return abs(edgeClampShift) > eps
            || isPinnedAtDatasetEdge(in: placements, eps: eps)
            || placements.contains { $0.extent.isOversized && $0.rect.maxY > eps && $0.rect.minY < viewportSize.height - eps }
    }

    func captureResizeAnchor(selectedOrdinal: Int?, placements: [PlaybackVirtualReelItemPlacement], edgeClampShift: CGFloat, lineBands: (Int) -> [PlaybackVirtualReelLineBand]) -> PlaybackVirtualReelResizeAnchor? {
        guard !placements.isEmpty, viewportSize.height > 0 else { return nil }
        let eps: CGFloat = 0.5
        if selectedOrdinal == 0, let first = placements.first, first.ordinal == 0, abs(first.rect.minY - resolvedEdgeInset) <= eps { return .topOrigin }
        if let selectedOrdinal, !isPinnedAtDatasetEdge(in: placements, eps: eps), abs(edgeClampShift) <= eps,
           let focused = placements.first(where: { $0.ordinal == selectedOrdinal }),
           !focused.extent.isOversized, abs(focused.rect.midY - focusAnchorY) <= eps
        { return .centeredCue(ordinal: selectedOrdinal) }
        var fallback: PlaybackVirtualReelResizeAnchor?
        for placement in placements where placement.rect.maxY > 0 && placement.rect.minY < viewportSize.height {
            for band in lineBands(placement.ordinal) {
                let top = placement.rect.minY + band.minY, bottom = placement.rect.minY + band.maxY
                if top >= -eps && bottom <= viewportSize.height + eps {
                    return .visualLine(ordinal: placement.ordinal, itemID: placement.itemID, target: band.target, topOffset: max(0, top))
                }
                if fallback == nil, bottom > 0, top < viewportSize.height {
                    fallback = .visualLine(ordinal: placement.ordinal, itemID: placement.itemID, target: band.target, topOffset: top)
                }
            }
        }
        return fallback
    }

    func restoredFractionalOrdinal(for anchor: PlaybackVirtualReelResizeAnchor, itemID: (Int) -> AnyHashable?, extent: (Int) -> PlaybackVirtualReelItemExtent?, lineBands: (Int) -> [PlaybackVirtualReelLineBand]) -> CGFloat? {
        guard !loadedOrdinalRange.isEmpty, viewportSize.height > 0 else { return nil }
        switch anchor {
        case .topOrigin: return CGFloat(loadedOrdinalRange.lowerBound)
        case .centeredCue(let ordinal): return loadedOrdinalRange.contains(ordinal) ? CGFloat(ordinal) : nil
        case .visualLine(let ordinal, let expectedItemID, let target, let topOffset):
            guard loadedOrdinalRange.contains(ordinal), itemID(ordinal) == expectedItemID, let itemExtent = extent(ordinal) else { return nil }
            let bands = lineBands(ordinal)
            let lineTop: CGFloat = switch target {
            case .metadata: bands.first(where: { $0.target == .metadata })?.minY ?? max(0, itemExtent.resolvedHeight - PlaybackSubtitleFocusMetrics.metadataLineHeight)
            case .textCharacter(let loc):
                bands.first(where: { $0.characterRange.map { loc >= $0.location && loc < NSMaxRange($0) } == true })?.minY
                    ?? bands.last(where: { $0.characterRange.map { $0.location <= loc } == true })?.minY
                    ?? bands.first?.minY ?? PlaybackSubtitleFocusMetrics.cueVerticalPadding
            }
            let desiredItemTop = topOffset - lineTop
            if ordinal == 0, abs(desiredItemTop - resolvedEdgeInset) <= 0.5 { return 0 }
            return fractionalOrdinal(afterMovingBy: acceptedTop(forResolvedHeight: itemExtent.resolvedHeight) - desiredItemTop, from: CGFloat(ordinal), within: loadedOrdinalRange, extent: extent)
        }
    }

    func scrollbarMetrics(for placements: [PlaybackVirtualReelItemPlacement]) -> PlaybackSubtitleFocusNativeScrollbarMetrics {
        let capacity = visibleCueCapacity(for: placements)
        let lastOversized = hasLastEnd && placements.last.map { $0.ordinal == totalCount - 1 && $0.extent.isOversized } == true
        let maxPos = lastOversized ? CGFloat(totalCount) : CGFloat(max(0, totalCount - 1))
        let coversAll = totalCount > 0 && loadedOrdinalRange == 0..<totalCount && placements.count == totalCount && placements.first?.ordinal == 0 && placements.last?.ordinal == totalCount - 1
        if coversAll, let first = placements.first, let last = placements.last {
            let totalH = (last.rect.maxY - first.rect.minY) + resolvedEdgeInset * 2
            return PlaybackSubtitleFocusNativeScrollbarMetrics(
                totalCount: totalCount, fractionalOrdinal: fractionalOrdinal, visibleCueCapacity: capacity,
                maxFractionalOrdinal: maxPos, overflowsViewport: viewportSize.height > 0 && totalH > viewportSize.height + 0.5,
                exactVisibleFraction: totalH > 0 ? min(1, viewportSize.height / totalH) : nil
            )
        }
        return PlaybackSubtitleFocusNativeScrollbarMetrics(
            totalCount: totalCount, fractionalOrdinal: fractionalOrdinal, visibleCueCapacity: capacity,
            maxFractionalOrdinal: maxPos, overflowsViewport: totalCount > capacity || lastOversized
        )
    }

    func visibleCueCapacity(
        for placements: [PlaybackVirtualReelItemPlacement]
    ) -> Int {
        guard !placements.isEmpty else {
            return 1
        }
        let topEdge = resolvedEdgeInset - 0.5
        let bottomEdge = viewportSize.height - resolvedEdgeInset + 0.5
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
    let totalCount: Int, fractionalOrdinal: CGFloat, visibleCueCapacity: Int
    let maxFractionalOrdinal: CGFloat, overflowsViewport: Bool, exactVisibleFraction: CGFloat?

    init(
        totalCount: Int, fractionalOrdinal: CGFloat, visibleCueCapacity: Int,
        maxFractionalOrdinal: CGFloat? = nil, overflowsViewport: Bool? = nil, exactVisibleFraction: CGFloat? = nil
    ) {
        self.totalCount = max(0, totalCount)
        self.fractionalOrdinal = fractionalOrdinal.isFinite ? fractionalOrdinal : 0
        self.visibleCueCapacity = max(1, visibleCueCapacity)
        let defaultMax = CGFloat(max(0, self.totalCount - 1))
        self.maxFractionalOrdinal = max(defaultMax, maxFractionalOrdinal ?? defaultMax)
        self.overflowsViewport = overflowsViewport ?? (self.totalCount > self.visibleCueCapacity)
        self.exactVisibleFraction = exactVisibleFraction
    }

    var presentation: TableScrollbarPresentation {
        guard totalCount > 0, overflowsViewport else { return TableScrollbarPresentation() }
        let bounded = min(maxFractionalOrdinal, max(0, fractionalOrdinal))
        let visible = exactVisibleFraction.map { min(1, max(0.001, $0)) } ?? min(1, CGFloat(visibleCueCapacity) / CGFloat(totalCount))
        return TableScrollbarPresentation(vertical: TableScrollbarAxisPresentation(
            visibleFraction: visible, positionFraction: maxFractionalOrdinal > 0 ? bounded / maxFractionalOrdinal : 0
        ))
    }

    func fractionalOrdinal(for positionFraction: CGFloat) -> CGFloat {
        (positionFraction.isFinite ? min(1, max(0, positionFraction)) : 0) * maxFractionalOrdinal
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
        showsMarker: Bool = true,
        markerCenterY: CGFloat? = nil
    ) -> PlaybackCueTimelineRowLayout {
        guard usesCheckbox else {
            return PlaybackCueTimelineRowLayout(
                markerRect: .zero,
                cueRect: rowRect
            )
        }
        let markerSize = PlaybackCollageSelectionMetrics.checkboxSize
        let cueX = rowRect.minX
            + markerSize
            + PlaybackCueTimelineMetrics.markerHorizontalGap
        let cueRect = CGRect(
            x: cueX,
            y: rowRect.minY,
            width: max(0, rowRect.maxX - cueX),
            height: rowRect.height
        )
        guard showsMarker else {
            return PlaybackCueTimelineRowLayout(
                markerRect: .zero,
                cueRect: cueRect
            )
        }
        let resolvedMarkerCenterY = markerCenterY
            ?? rowRect.minY
            + PlaybackSubtitleFocusMetrics.cueVerticalPadding
            + PlaybackSubtitleFocusMetrics.cueLineHeight / 2
        let markerY = resolvedMarkerCenterY - markerSize / 2
        return PlaybackCueTimelineRowLayout(
            markerRect: CGRect(
                x: rowRect.minX,
                y: markerY,
                width: markerSize,
                height: markerSize
            ),
            cueRect: cueRect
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
        in rect: CGRect
    ) {
        WorkbenchCheckboxStyle.drawAppKitGlyph(
            for: isSelected ? .checked : .unchecked,
            isEnabled: true,
            size: PlaybackCollageSelectionMetrics.checkboxSize,
            in: rect
        )
    }
}
