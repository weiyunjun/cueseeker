import AppKit
import CueSeekerCore

/// Presentation-only data for one Current, Collage, Playlist, or Search reel item.
/// Module action payloads intentionally remain outside this renderer model.
struct PlaybackCueResult: Equatable {
    /// Stable identity of this occurrence in its owning module data source.
    let itemID: AnyHashable
    /// Stable identity of the Primary Cue targeted by module actions.
    let primaryCueIdentity: AnyHashable
    let primaryCueText: String
    let additionalCueTexts: [String]
    /// Plain context rendered below the complete Cue stack.
    let metadata: PlaybackCueMetadata?

    init(
        itemID: AnyHashable,
        primaryCueIdentity: AnyHashable,
        primaryCueText: String,
        additionalCueTexts: [String] = [],
        metadata: PlaybackCueMetadata? = nil
    ) {
        self.itemID = itemID
        self.primaryCueIdentity = primaryCueIdentity
        self.primaryCueText = primaryCueText
        self.additionalCueTexts = additionalCueTexts
        self.metadata = metadata
    }

    init(cue: SubtitleFocusCue, displayTitle: String) {
        let metadata: PlaybackCueMetadata? = displayTitle.isEmpty
            ? nil
            : PlaybackCueMetadata(
                displayTitle: displayTitle,
                timeRange: PlaybackCueInformationText.timeRange(
                    startMilliseconds: cue.startMilliseconds,
                    endMilliseconds: cue.endMilliseconds
                )
            )
        self.init(
            itemID: AnyHashable(cue.id),
            primaryCueIdentity: AnyHashable(cue.id),
            primaryCueText: cue.text,
            additionalCueTexts: [],
            metadata: metadata
        )
    }
}

struct PlaybackCueMetadata: Equatable {
    /// Zero-based position in the owning list; rendered as a 1-based `#N`.
    let ordinal: Int?
    let displayTitle: String
    let timeRange: String

    init(ordinal: Int? = nil, displayTitle: String, timeRange: String) {
        self.ordinal = ordinal
        self.displayTitle = displayTitle
        self.timeRange = timeRange
    }

    var ordinalText: String {
        ordinal.map { "#\(max(0, $0) + 1)" } ?? ""
    }

    var isEmpty: Bool {
        ordinal == nil
            && displayTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && timeRange.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

enum PlaybackCueInformationText {
    static func timeRange(
        startMilliseconds: Int,
        endMilliseconds: Int
    ) -> String {
        "\(timestamp(milliseconds: startMilliseconds)) - "
            + timestamp(milliseconds: endMilliseconds)
    }

    private static func timestamp(milliseconds: Int) -> String {
        let totalSeconds = max(0, milliseconds) / 1_000
        let hours = totalSeconds / 3_600
        let minutes = (totalSeconds % 3_600) / 60
        let seconds = totalSeconds % 60
        if hours > 0 {
            return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }
}

enum PlaybackCueResultLineRole: Equatable {
    case additionalCue(index: Int)
    case primaryCue
}

enum PlaybackCueResultTextStyle {
    case primary
    case cueGroup

    var font: NSFont {
        switch self {
        case .primary:
            NSFont.systemFont(
                ofSize: PlaybackSubtitleFocusMetrics.cueFontSize,
                weight: PlaybackSubtitleFocusMetrics.cueFontWeight
            )
        case .cueGroup:
            NSFont.systemFont(
                ofSize: PlaybackSubtitleFocusMetrics.cueGroupFontSize,
                weight: PlaybackSubtitleFocusMetrics.cueGroupFontWeight
            )
        }
    }

    var nominalLineHeight: CGFloat {
        switch self {
        case .primary:
            PlaybackSubtitleFocusMetrics.cueLineHeight
        case .cueGroup:
            PlaybackSubtitleFocusMetrics.cueGroupLineHeight
        }
    }

    func color(isSelected: Bool) -> NSColor {
        color(selectionProgress: isSelected ? 1 : 0)
    }

    func color(selectionProgress: CGFloat) -> NSColor {
        switch self {
        case .primary:
            return PlaybackTheme.subtitleFocusCuePrimaryNative(
                selectionProgress: selectionProgress
            )
        case .cueGroup:
            return PlaybackTheme.subtitleFocusCueGroupNative(
                selectionProgress: selectionProgress
            )
        }
    }
}

struct PlaybackCueResultVisualLine {
    let role: PlaybackCueResultLineRole
    let style: PlaybackCueResultTextStyle
    let color: NSColor
    let line: PlaybackVisualLineStackLine

    var typographicTop: CGFloat {
        line.typographicTop
    }

    var typographicBottom: CGFloat {
        line.typographicBottom
    }

    var baseline: CGFloat {
        line.typographicTop + line.ascent
    }
}

struct PlaybackCueMetadataPlan: Equatable {
    let ordinalText: String
    let displayTitle: String
    let timeRange: String
    /// Frames are relative to the metadata row origin.
    let ordinalFrame: CGRect
    let displayTitleFrame: CGRect
    let timeRangeFrame: CGRect
}

@MainActor
enum PlaybackCueMetadataLayout {
    static func makePlan(
        metadata: PlaybackCueMetadata?,
        width: CGFloat
    ) -> PlaybackCueMetadataPlan? {
        guard let metadata, !metadata.isEmpty, width > 0 else {
            return nil
        }
        let ordinalText = metadata.ordinalText
        let hasOrdinal = !ordinalText.isEmpty
        let hasDisplayTitle = !metadata.displayTitle
            .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasTimeRange = !metadata.timeRange
            .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let desiredDisplayTitleWidth = hasDisplayTitle
            ? textWidth(metadata.displayTitle)
            : 0
        let desiredTimeWidth = hasTimeRange ? textWidth(metadata.timeRange) : 0
        // The ordinal and the time range keep their intrinsic width; the
        // display title absorbs whatever horizontal space is left.
        let ordinalWidth = hasOrdinal
            ? min(width, textWidth(ordinalText))
            : 0
        let ordinalGap = hasOrdinal && (hasDisplayTitle || hasTimeRange)
            ? min(
                PlaybackSubtitleFocusMetrics.metadataItemGap,
                max(0, width - ordinalWidth)
            )
            : 0
        let leading = ordinalWidth + ordinalGap
        let remainingWidth = max(0, width - leading)
        let timeWidth = min(remainingWidth, desiredTimeWidth)
        let gap = hasDisplayTitle && hasTimeRange && remainingWidth > timeWidth
            ? min(
                PlaybackSubtitleFocusMetrics.metadataItemGap,
                remainingWidth - timeWidth
            )
            : 0
        let displayTitleWidth = min(
            desiredDisplayTitleWidth,
            max(0, remainingWidth - timeWidth - gap)
        )
        let timeX = leading + (hasDisplayTitle ? displayTitleWidth + gap : 0)
        return PlaybackCueMetadataPlan(
            ordinalText: ordinalText,
            displayTitle: hasDisplayTitle ? metadata.displayTitle : "",
            timeRange: hasTimeRange ? metadata.timeRange : "",
            ordinalFrame: CGRect(
                x: 0,
                y: 0,
                width: ordinalWidth,
                height: PlaybackSubtitleFocusMetrics.metadataLineHeight
            ),
            displayTitleFrame: CGRect(
                x: leading,
                y: 0,
                width: displayTitleWidth,
                height: PlaybackSubtitleFocusMetrics.metadataLineHeight
            ),
            timeRangeFrame: CGRect(
                x: timeX,
                y: 0,
                width: timeWidth,
                height: PlaybackSubtitleFocusMetrics.metadataLineHeight
            )
        )
    }

    static func draw(
        _ plan: PlaybackCueMetadataPlan?,
        in metadataRect: CGRect,
        isSelected: Bool = false,
        selectionProgress: CGFloat? = nil,
        isEnabled: Bool = true
    ) {
        guard let plan, metadataRect.width > 0, metadataRect.height > 0 else {
            return
        }
        let resolvedProgress = selectionProgress ?? (isSelected ? 1 : 0)
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: isEnabled
                ? PlaybackTheme.cueMetadataNative(
                    selectionProgress: resolvedProgress
                )
                : WorkbenchRedesignColors.NS.textDisabled,
            .paragraphStyle: paragraphStyle,
        ]
        draw(
            plan.ordinalText,
            frame: plan.ordinalFrame,
            metadataRect: metadataRect,
            attributes: attributes
        )
        draw(
            plan.displayTitle,
            frame: plan.displayTitleFrame,
            metadataRect: metadataRect,
            attributes: attributes
        )
        draw(
            plan.timeRange,
            frame: plan.timeRangeFrame,
            metadataRect: metadataRect,
            attributes: attributes
        )
    }

    private static var font: NSFont {
        NSFont.systemFont(
            ofSize: PlaybackSubtitleFocusMetrics.metadataFontSize,
            weight: PlaybackSubtitleFocusMetrics.metadataFontWeight
        )
    }

    private static func textWidth(_ text: String) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    private static func draw(
        _ text: String,
        frame: CGRect,
        metadataRect: CGRect,
        attributes: [NSAttributedString.Key: Any]
    ) {
        guard !text.isEmpty, frame.width > 0, frame.height > 0 else {
            return
        }
        NSAttributedString(
            string: text,
            attributes: attributes
        ).draw(
            with: frame.offsetBy(
                dx: metadataRect.minX,
                dy: metadataRect.minY
            ),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
        )
    }
}

struct PlaybackCueResultLayoutPlan {
    let itemID: AnyHashable
    let primaryCueIdentity: AnyHashable
    let showsCueGroup: Bool
    let isSelected: Bool
    let selectionProgress: CGFloat
    let visualLinePlan: PlaybackVisualLineStackPlan
    let visualLines: [PlaybackCueResultVisualLine]
    let metadata: PlaybackCueMetadata?
    let resultWidth: CGFloat
    let cueTextWidth: CGFloat
    let extent: PlaybackVirtualReelItemExtent

    func typographicRects(in resultRect: CGRect) -> [CGRect] {
        let contentRect = cueTextRect(in: resultRect)
        return visualLines.map { visualLine in
            CGRect(
                x: contentRect.minX + visualLine.line.usedRect.minX,
                y: contentRect.minY + visualLine.typographicTop,
                width: visualLine.line.usedRect.width,
                height: visualLine.line.typographicHeight
            )
        }
    }

    func visibleTypographicRects(in resultRect: CGRect) -> [CGRect] {
        return typographicRects(in: resultRect).compactMap { lineRect in
            let visibleRect = lineRect.intersection(resultRect)
            guard !visibleRect.isNull,
                  visibleRect.width > 0,
                  visibleRect.height > 0
            else {
                return nil
            }
            return visibleRect
        }
    }

    func cueTextRect(in resultRect: CGRect) -> CGRect {
        return CGRect(
            x: resultRect.minX,
            y: resultRect.minY + PlaybackSubtitleFocusMetrics.cueVerticalPadding,
            width: resultRect.width,
            height: visualLinePlan.resolvedContentHeight
        )
    }

    func metadataRect(in resultRect: CGRect) -> CGRect? {
        guard let metadata, !metadata.isEmpty else {
            return nil
        }
        return CGRect(
            x: resultRect.minX,
            y: resultRect.minY
                + PlaybackSubtitleFocusMetrics.cueVerticalPadding
                + visualLinePlan.resolvedContentHeight
                + PlaybackSubtitleFocusMetrics.metadataCueGap,
            width: resultRect.width,
            height: PlaybackSubtitleFocusMetrics.metadataLineHeight
        )
    }

    func lineBands() -> [PlaybackVirtualReelLineBand] {
        let textTop = PlaybackSubtitleFocusMetrics.cueVerticalPadding
        var bands = visualLines.map { line in
            PlaybackVirtualReelLineBand(
                target: .textCharacter(utf16Location: line.line.characterRange.location),
                minY: textTop + line.typographicTop, maxY: textTop + line.typographicBottom,
                characterRange: line.line.characterRange
            )
        }
        if metadata?.isEmpty == false {
            let metaTop = textTop + visualLinePlan.resolvedContentHeight + PlaybackSubtitleFocusMetrics.metadataCueGap
            bands.append(PlaybackVirtualReelLineBand(target: .metadata, minY: metaTop, maxY: metaTop + PlaybackSubtitleFocusMetrics.metadataLineHeight, characterRange: nil))
        }
        return bands
    }
}

@MainActor
final class PlaybackCueResultLayout {
    private let visualLineLayout = PlaybackVisualLineStackLayout()
    private(set) var plan: PlaybackCueResultLayoutPlan?

    @discardableResult
    func prepare(
        result: PlaybackCueResult,
        showsCueGroup: Bool,
        isSelected: Bool,
        selectionProgress: CGFloat? = nil,
        isEnabled: Bool = true,
        updatesColors: Bool = true,
        width: CGFloat,
        viewportHeight: CGFloat
    ) -> PlaybackCueResultLayoutPlan {
        let safeWidth = max(0, width)
        let cueTextWidth = safeWidth
        let resolvedSelectionProgress = selectionProgress ?? (isSelected ? 1 : 0)
        let visibleAdditionalCues = showsCueGroup
            ? result.additionalCueTexts
            : []

        let roles = [PlaybackCueResultLineRole.primaryCue]
            + visibleAdditionalCues.indices.map {
            PlaybackCueResultLineRole.additionalCue(index: $0)
        }
        let styles = [PlaybackCueResultTextStyle.primary] + Array(
            repeating: PlaybackCueResultTextStyle.cueGroup,
            count: visibleAdditionalCues.count
        )
        let texts = [result.primaryCueText] + visibleAdditionalCues
        let segments = zip(texts, styles).map { text, style in
            PlaybackVisualLineStackSegment(
                text: text,
                font: style.font,
                color: isEnabled
                    ? style.color(selectionProgress: resolvedSelectionProgress)
                    : WorkbenchRedesignColors.NS.textDisabled,
                nominalLineHeight: style.nominalLineHeight
            )
        }
        let visualLinePlan = visualLineLayout.prepare(
            segments: segments,
            width: cueTextWidth,
            updatesColors: updatesColors
        )
        let visualLines = visualLinePlan.lines.map { line in
            let segmentIndex = min(
                max(0, line.segmentIndex),
                max(0, roles.count - 1)
            )
            let style = styles[segmentIndex]
            return PlaybackCueResultVisualLine(
                role: roles[segmentIndex],
                style: style,
                color: isEnabled
                    ? style.color(selectionProgress: resolvedSelectionProgress)
                    : WorkbenchRedesignColors.NS.textDisabled,
                line: line
            )
        }
        let hasMetadata = result.metadata?.isEmpty == false
        let metadataHeight = hasMetadata
            ? PlaybackSubtitleFocusMetrics.metadataHeight
            : 0
        let cueBlockHeight = max(
            PlaybackSubtitleFocusMetrics.minimumNaturalCueHeight,
            visualLinePlan.resolvedContentHeight
                + PlaybackSubtitleFocusMetrics.cueVerticalPadding * 2
        )
        let resolvedContentHeight = visualLinePlan.resolvedContentHeight
            + metadataHeight
        let naturalHeight = cueBlockHeight + metadataHeight
        let safeViewportHeight = max(0, viewportHeight)
        let extent = PlaybackVirtualReelItemExtent(
            visualLineCount: visualLinePlan.visualLineCount,
            visualLineStackHeight: visualLinePlan.stackHeight,
            resolvedContentHeight: resolvedContentHeight,
            firstVisualLineCenterOffset:
                PlaybackSubtitleFocusMetrics.cueVerticalPadding
                    + (visualLines.first {
                        $0.role == .primaryCue
                    }?.line.visibleCenterY
                        ?? PlaybackSubtitleFocusMetrics.cueLineHeight / 2),
            naturalHeight: naturalHeight,
            resolvedHeight: naturalHeight,
            isOversized: safeViewportHeight > 0 && naturalHeight > safeViewportHeight
        )
        let resolvedPlan = PlaybackCueResultLayoutPlan(
            itemID: result.itemID,
            primaryCueIdentity: result.primaryCueIdentity,
            showsCueGroup: showsCueGroup,
            isSelected: isSelected,
            selectionProgress: resolvedSelectionProgress,
            visualLinePlan: visualLinePlan,
            visualLines: visualLines,
            metadata: hasMetadata ? result.metadata : nil,
            resultWidth: safeWidth,
            cueTextWidth: cueTextWidth,
            extent: extent
        )
        plan = resolvedPlan
        return resolvedPlan
    }

    func drawPreparedPlan(
        in resultRect: CGRect,
        selectedTextRange: NSRange? = nil,
        isEnabled: Bool = true
    ) {
        guard let plan else {
            return
        }
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: resultRect).addClip()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let cueTextRect = plan.cueTextRect(in: resultRect)
        let metadataRect = plan.metadataRect(in: resultRect)
        if let selectedTextRange {
            let selectionClipHeight = max(
                0,
                (metadataRect?.minY ?? resultRect.maxY) - resultRect.minY
            )
            let selectionClipRect = CGRect(
                x: resultRect.minX,
                y: resultRect.minY,
                width: resultRect.width,
                height: selectionClipHeight
            ).intersection(resultRect)
            visualLineLayout.drawSelection(
                forUTF16Range: selectedTextRange,
                in: cueTextRect,
                clipRect: selectionClipRect
            )
        }
        visualLineLayout.drawPreparedPlan(in: cueTextRect)
        let clipBounds = NSGraphicsContext.current?.cgContext.boundingBoxOfClipPath
        if let metadataRect,
           clipBounds.map({ !$0.isNull && metadataRect.intersects($0) }) ?? true,
           let metadataPlan = PlaybackCueMetadataLayout.makePlan(
               metadata: plan.metadata,
               width: metadataRect.width
           ) {
            PlaybackCueMetadataLayout.draw(
                metadataPlan,
                in: metadataRect,
                isSelected: plan.isSelected,
                selectionProgress: plan.selectionProgress,
                isEnabled: isEnabled
            )
        }
    }

    func textSelectionHit(
        at point: CGPoint,
        in resultRect: CGRect,
        constrainedToLine lineUTF16Range: NSRange? = nil
    ) -> PlaybackTextSelectionHit? {
        guard let plan else {
            return nil
        }
        let visibleCueRect = plan.cueTextRect(in: resultRect)
            .intersection(resultRect)
        guard !visibleCueRect.isEmpty else {
            return nil
        }
        guard lineUTF16Range != nil || visibleCueRect.contains(point) else {
            return nil
        }
        return visualLineLayout.textSelectionHit(
            at: point,
            in: visibleCueRect,
            constrainedToLine: lineUTF16Range
        )
    }

    func selectedText(forUTF16Range range: NSRange) -> String? {
        visualLineLayout.selectedText(forUTF16Range: range)
    }
}

@MainActor
final class PlaybackCueResultMeasurementCache {
    private struct Key: Hashable {
        let itemID: AnyHashable
        let primaryCueIdentity: AnyHashable
        let primaryCueText: String
        let additionalCueTexts: [String]
        let showsCueGroup: Bool
        let hasMetadata: Bool
        let width: CGFloat

        init(result: PlaybackCueResult, showsCueGroup: Bool, width: CGFloat) {
            itemID = result.itemID
            primaryCueIdentity = result.primaryCueIdentity
            primaryCueText = result.primaryCueText
            additionalCueTexts = result.additionalCueTexts
            self.showsCueGroup = showsCueGroup
            hasMetadata = result.metadata?.isEmpty == false
            self.width = width
        }
    }

    private struct Entry {
        let extent: PlaybackVirtualReelItemExtent
        let layout: PlaybackCueResultLayout
        var lastAccess: UInt64
    }

    private let capacity: Int
    private let fallbackLayout = PlaybackCueResultLayout()
    private var entries: [Key: Entry] = [:]
    private var accessSequence: UInt64 = 0

    init(capacity: Int = 64) {
        self.capacity = max(1, capacity)
    }

    func extent(
        for result: PlaybackCueResult,
        showsCueGroup: Bool,
        width: CGFloat,
        viewportHeight: CGFloat
    ) -> PlaybackVirtualReelItemExtent {
        let key = Key(result: result, showsCueGroup: showsCueGroup, width: width)
        let natural: PlaybackVirtualReelItemExtent
        if let entry = touchedEntry(for: key) {
            natural = entry.extent
        } else {
            let itemLayout = PlaybackCueResultLayout()
            natural = itemLayout.prepare(
                result: result,
                showsCueGroup: showsCueGroup,
                isSelected: false,
                updatesColors: false,
                width: width,
                viewportHeight: .greatestFiniteMagnitude
            ).extent
            accessSequence &+= 1
            entries[key] = Entry(extent: natural, layout: itemLayout, lastAccess: accessSequence)
            evictIfNeeded()
        }

        let safeViewportHeight = max(0, viewportHeight)
        return PlaybackVirtualReelItemExtent(
            visualLineCount: natural.visualLineCount,
            visualLineStackHeight: natural.visualLineStackHeight,
            resolvedContentHeight: natural.resolvedContentHeight,
            firstVisualLineCenterOffset: natural.firstVisualLineCenterOffset,
            naturalHeight: natural.naturalHeight,
            resolvedHeight: natural.naturalHeight,
            isOversized: safeViewportHeight > 0 && natural.naturalHeight > safeViewportHeight
        )
    }

    func cachedLayout(for result: PlaybackCueResult, showsCueGroup: Bool, width: CGFloat) -> PlaybackCueResultLayout {
        let key = Key(result: result, showsCueGroup: showsCueGroup, width: width)
        return touchedEntry(for: key)?.layout ?? cachedLayout(forItemID: result.itemID) ?? fallbackLayout
    }

    func cachedLayout(forItemID itemID: AnyHashable) -> PlaybackCueResultLayout? {
        entries
            .filter { $0.key.itemID == itemID }
            .max { $0.value.lastAccess < $1.value.lastAccess }?
            .value.layout
    }

    func removeAll() {
        entries.removeAll(keepingCapacity: true)
    }

    private func touchedEntry(for key: Key) -> Entry? {
        guard var entry = entries[key] else { return nil }
        accessSequence &+= 1
        entry.lastAccess = accessSequence
        entries[key] = entry
        return entry
    }

    private func evictIfNeeded() {
        while entries.count > capacity,
              let oldest = entries.min(by: {
                  $0.value.lastAccess < $1.value.lastAccess
              })?.key {
            entries.removeValue(forKey: oldest)
        }
    }
}
