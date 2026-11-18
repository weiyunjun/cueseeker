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

typealias PlaybackSubtitleFocusCueMeasurement = PlaybackVirtualReelItemExtent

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

@MainActor
protocol PlaybackVirtualReelContentAdapter: AnyObject {
    var snapshot: PlaybackVirtualReelSnapshot { get }
    var presentationStyleToken: AnyHashable { get }

    func itemID(at ordinal: Int) -> AnyHashable?
    func extent(
        at ordinal: Int,
        isSelected: Bool,
        contentWidth: CGFloat,
        viewportHeight: CGFloat
    ) -> PlaybackVirtualReelItemExtent?
    func drawItem(
        at ordinal: Int,
        isSelected: Bool,
        isEnabled: Bool,
        selectedTextRange: NSRange?,
        in rect: CGRect
    )
    func drawItem(
        at ordinal: Int,
        isSelected: Bool,
        selectionProgress: CGFloat,
        isEnabled: Bool,
        selectedTextRange: NSRange?,
        in rect: CGRect
    )
    func textSelectionHit(
        at ordinal: Int,
        point: CGPoint,
        in rect: CGRect,
        constrainedToLine lineUTF16Range: NSRange?
    ) -> PlaybackTextSelectionHit?
    func selectableTextRects(at ordinal: Int, in rect: CGRect) -> [CGRect]
    func selectedText(at ordinal: Int, range: NSRange) -> String?
    func invalidateMeasurements()
    func invalidate()
}

extension PlaybackVirtualReelContentAdapter {
    var presentationStyleToken: AnyHashable {
        AnyHashable(0)
    }

    func drawItem(
        at ordinal: Int,
        isSelected: Bool,
        isEnabled: Bool,
        selectedTextRange: NSRange?,
        in rect: CGRect
    ) {
        drawItem(
            at: ordinal,
            isSelected: isSelected,
            selectionProgress: isSelected ? 1 : 0,
            isEnabled: isEnabled,
            selectedTextRange: selectedTextRange,
            in: rect
        )
    }

    func drawItem(
        at ordinal: Int,
        isSelected: Bool,
        selectionProgress _: CGFloat,
        isEnabled: Bool,
        selectedTextRange: NSRange?,
        in rect: CGRect
    ) {
        drawItem(
            at: ordinal,
            isSelected: isSelected,
            isEnabled: isEnabled,
            selectedTextRange: selectedTextRange,
            in: rect
        )
    }

    func textSelectionHit(
        at ordinal: Int,
        point: CGPoint,
        in rect: CGRect,
        constrainedToLine lineUTF16Range: NSRange?
    ) -> PlaybackTextSelectionHit? {
        nil
    }

    func selectedText(at ordinal: Int, range: NSRange) -> String? {
        nil
    }

    func selectableTextRects(at ordinal: Int, in rect: CGRect) -> [CGRect] {
        []
    }
}

struct PlaybackVirtualReelLayout: Equatable {
    static let overscanItemCount = 4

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

}

typealias PlaybackSubtitleFocusVirtualReelLayout = PlaybackVirtualReelLayout

struct PlaybackVirtualReelItemPlacement: Equatable {
    let ordinal: Int
    let itemID: AnyHashable
    let rect: CGRect
    let extent: PlaybackVirtualReelItemExtent

    var measurement: PlaybackVirtualReelItemExtent {
        extent
    }

    var cueID: Int64 {
        itemID.base as? Int64 ?? 0
    }
}

typealias PlaybackSubtitleFocusCuePlacement = PlaybackVirtualReelItemPlacement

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
