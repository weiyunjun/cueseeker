import AppKit
import CoreText
import CueSeekerCore
import SwiftUI

struct SubtitleTableTagStyle {
    let horizontalInset: CGFloat
    let verticalInset: CGFloat
    let cornerRadius: CGFloat
    let horizontalSpacing: CGFloat
    let verticalSpacing: CGFloat

    static func resolve() -> SubtitleTableTagStyle {
        let M = SubtitleTableMetrics.self
        return SubtitleTableTagStyle(
            horizontalInset: M.tagRedesignHorizontalInset,
            verticalInset: M.tagRedesignVerticalInset,
            cornerRadius: M.tagCornerRadius,
            horizontalSpacing: M.tagHorizontalSpacing,
            verticalSpacing: M.tagVerticalSpacing
        )
    }

    func height(for textSize: CGSize) -> CGFloat {
        ceil(textSize.height) + 2 * verticalInset
    }

    func width(for textSize: CGSize) -> CGFloat {
        ceil(textSize.width) + 2 * horizontalInset
    }

    func fillColor(for tag: WorkbenchTag, isEnabled: Bool) -> NSColor {
        guard isEnabled else { return WorkbenchRedesignColors.NS.bgDisabled }
        return tag.colorID.redesignFillColor()
    }
}

struct SubtitleTableLaidOutTag {
    let tag: WorkbenchTag
    let attributed: NSAttributedString
    let textSize: CGSize
    let tagRect: CGRect
}

struct SubtitleTableTagLayoutResult {
    let items: [SubtitleTableLaidOutTag]
    let blockHeight: CGFloat
}

// MARK: - Typography

enum SubtitleTableTextRole {
    case primaryContent
    case secondaryContext
    case metadata
}

@MainActor
enum SubtitleTableText {
    static let tagFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
    static let cellLineHeight = WorkbenchControlMetrics.redesignLineHeightTableCell
    private static let cachedBodyParagraphStyle = fixedLineParagraphStyle(lineHeight: cellLineHeight)
    private static let cachedHeaderLeftParagraphStyle = fixedLineParagraphStyle(
        lineHeight: cellLineHeight,
        lineBreakMode: .byTruncatingTail,
        alignment: .left
    )
    private static let cachedHeaderCenterParagraphStyle = fixedLineParagraphStyle(
        lineHeight: cellLineHeight,
        lineBreakMode: .byTruncatingTail,
        alignment: .center
    )
    private static let cachedIndexParagraphStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byClipping
        return style
    }()
    private static let cachedPrimaryBodyFont = NSFont.systemFont(
        ofSize: WorkbenchControlMetrics.redesignFontSizeTable,
        weight: .medium
    )
    private static let cachedSecondaryBodyFont = NSFont.systemFont(
        ofSize: WorkbenchControlMetrics.redesignFontSizeTable,
        weight: .regular
    )
    private static let cachedMetadataBodyFont = NSFont.monospacedDigitSystemFont(
        ofSize: WorkbenchControlMetrics.redesignFontSizeTable,
        weight: .regular
    )
    private static let redesignIndexFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    private static let redesignHeaderFont = NSFont.systemFont(
        ofSize: WorkbenchControlMetrics.redesignFontSizeTableHeader,
        weight: .medium
    )

    /// Builds a fixed line-box paragraph style with zero trailing line or paragraph spacing.
    static func fixedLineParagraphStyle(
        lineHeight: CGFloat,
        lineBreakMode: NSLineBreakMode = .byWordWrapping,
        alignment: NSTextAlignment = .left
    ) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = lineBreakMode
        style.alignment = alignment
        style.minimumLineHeight = lineHeight
        style.maximumLineHeight = lineHeight
        style.lineSpacing = 0
        style.paragraphSpacing = 0
        return style
    }

    static func bodyParagraphStyle() -> NSParagraphStyle {
        cachedBodyParagraphStyle
    }

    static func body(
        _ text: String,
        role: SubtitleTableTextRole = .primaryContent,
        foregroundColor: NSColor? = nil
    ) -> NSAttributedString {
        let font = bodyFont(role: role)
        return NSAttributedString(string: text, attributes: [
            .font: font,
            .paragraphStyle: cachedBodyParagraphStyle,
            .foregroundColor: foregroundColor ?? bodyColor(role: role),
        ])
    }

    static func index(_ number: Int) -> NSAttributedString {
        NSAttributedString(string: "\(number)", attributes: [
            .font: redesignIndexFont,
            .foregroundColor: WorkbenchRedesignColors.NS.textMuted,
            .paragraphStyle: cachedIndexParagraphStyle,
        ])
    }

    static func header(
        _ text: String,
        isEnabled: Bool = true,
        alignment: NSTextAlignment = .left
    ) -> NSAttributedString {
        let color = isEnabled
            ? WorkbenchRedesignColors.NS.textSecondary
            : WorkbenchRedesignColors.NS.textDisabled
        let paragraphStyle = switch alignment {
        case .left:
            cachedHeaderLeftParagraphStyle
        case .center:
            cachedHeaderCenterParagraphStyle
        default:
            fixedLineParagraphStyle(
                lineHeight: cellLineHeight,
                lineBreakMode: .byTruncatingTail,
                alignment: alignment
            )
        }
        return NSAttributedString(string: text, attributes: [
            .font: redesignHeaderFont,
            .paragraphStyle: paragraphStyle,
            .foregroundColor: color,
        ])
    }

    private static func bodyFont(role: SubtitleTableTextRole) -> NSFont {
        switch role {
        case .primaryContent:
            return cachedPrimaryBodyFont
        case .secondaryContext:
            return cachedSecondaryBodyFont
        case .metadata:
            return cachedMetadataBodyFont
        }
    }

    private static func bodyColor(role: SubtitleTableTextRole) -> NSColor {
        switch role {
        case .primaryContent:
            return WorkbenchRedesignColors.NS.textSecondary
        case .secondaryContext, .metadata:
            return WorkbenchRedesignColors.NS.textSecondary
        }
    }

    static func tag(_ tag: WorkbenchTag, isEnabled: Bool = true) -> NSAttributedString {
        let foregroundColor = isEnabled
            ? WorkbenchRedesignColors.NS.textMuted
            : WorkbenchRedesignColors.NS.textDisabled
        return NSAttributedString(string: tag.label, attributes: [
            .font: tagFont,
            .foregroundColor: foregroundColor,
        ])
    }
}

// MARK: - TextKit layout

@MainActor
final class SubtitleTextLayout {
    private let textStorage = NSTextStorage()
    private let layoutManager = NSLayoutManager()
    private let textContainer = NSTextContainer()
    private let defaultMaximumNumberOfLines: Int
    private var lastAttributedString: NSAttributedString?
    private var lastWidth: CGFloat = -1
    private var lastMaxLines: Int = -1
    private var cachedVisualLines: [VisualLineMetrics]?
    private var cachedUnderlineOffsets: [CGFloat]?

    init(maximumNumberOfLines: Int = 0) {
        self.defaultMaximumNumberOfLines = maximumNumberOfLines
        textContainer.lineFragmentPadding = 0
        textContainer.maximumNumberOfLines = maximumNumberOfLines
        layoutManager.usesFontLeading = false
        layoutManager.addTextContainer(textContainer)
        textStorage.addLayoutManager(layoutManager)
    }

    func update(
        attributedString: NSAttributedString,
        width: CGFloat,
        maximumNumberOfLines: Int? = nil
    ) {
        let resolvedMaxLines = maximumNumberOfLines ?? defaultMaximumNumberOfLines
        let clampedWidth = max(0, width)
        let sameAttributedString = lastAttributedString.map {
            $0 === attributedString || $0.isEqual(to: attributedString)
        } ?? false
        let sameWidth = abs(lastWidth - clampedWidth) < 0.001
        let sameMaxLines = lastMaxLines == resolvedMaxLines
        if sameAttributedString && sameWidth && sameMaxLines {
            return
        }
        lastWidth = clampedWidth
        lastMaxLines = resolvedMaxLines
        cachedVisualLines = nil
        cachedUnderlineOffsets = nil
        if !sameMaxLines {
            textContainer.maximumNumberOfLines = resolvedMaxLines
        }
        if !sameAttributedString {
            lastAttributedString = attributedString
            textStorage.setAttributedString(attributedString)
        } else if sameWidth && !sameMaxLines && textStorage.length > 0 {
            layoutManager.invalidateLayout(
                forCharacterRange: NSRange(location: 0, length: textStorage.length),
                actualCharacterRange: nil
            )
        }
        textContainer.size = CGSize(width: clampedWidth, height: .greatestFiniteMagnitude)
        layoutManager.ensureLayout(for: textContainer)
    }

    func update(with fragment: SubtitleTableTextFragmentLayout) {
        update(
            attributedString: fragment.attributed,
            width: fragment.width,
            maximumNumberOfLines: fragment.maximumNumberOfLines
        )
    }

    func headerFragment(
        title: String,
        in cellRect: CGRect,
        isEnabled: Bool = true,
        alignment: NSTextAlignment = .left
    ) -> SubtitleTableTextFragmentLayout {
        let leading = alignment == .center
            ? 0
            : WorkbenchControlMetrics.redesignPaddingHeaderTriggerX
        let width = max(1, cellRect.width - 2 * leading)
        let attributed = SubtitleTableText.header(
            title,
            isEnabled: isEnabled,
            alignment: alignment
        )
        update(
            attributedString: attributed,
            width: width,
            maximumNumberOfLines: 1
        )
        let centerYOffset = firstLineCenterYOffset ?? (usedHeight / 2)
        let origin = CGPoint(
            x: cellRect.minX + leading,
            y: max(cellRect.minY, cellRect.midY - centerYOffset)
        )
        let clipWidth = alignment == .center
            ? max(0, cellRect.width)
            : max(0, min(attributed.size().width, cellRect.maxX - leading - origin.x))
        return SubtitleTableTextFragmentLayout(
            attributed: attributed,
            origin: origin,
            width: width,
            clipRect: CGRect(
                x: origin.x,
                y: cellRect.minY,
                width: clipWidth,
                height: cellRect.height
            ),
            logicalUTF16Range: NSRange(
                location: 0,
                length: (title as NSString).length
            ),
            maximumNumberOfLines: 1
        )
    }

    var usedHeight: CGFloat {
        ceil(layoutManager.usedRect(for: textContainer).height)
    }

    var utf16Length: Int {
        textStorage.length
    }

    var visualLineCount: Int {
        guard textStorage.length > 0 else { return 1 }
        let lineCount = visualLineMetrics().count
        let hasExtraLine = layoutManager.extraLineFragmentRect.height > 0
        return max(1, lineCount + (hasExtraLine ? 1 : 0))
    }

    private struct VisualLineMetrics {
        let glyphRange: NSRange
        let charRange: NSRange
        let lineFragmentRect: CGRect
        let usedRect: CGRect
        let originalBaselineY: CGFloat
        let fontSize: CGFloat
        let metricCenterYOffset: CGFloat
        let fixedLineHeight: CGFloat?
        let fallbackUnderlineOffset: CGFloat
        let deltaY: CGFloat

        var fontCenterYOffset: CGFloat {
            lineFragmentRect.minY + originalBaselineY - metricCenterYOffset + deltaY
        }
    }

    var firstLineCenterYOffset: CGFloat? {
        visualLineMetrics().first?.fontCenterYOffset
    }

    func draw(at origin: CGPoint) {
        let glyphRange = layoutManager.glyphRange(for: textContainer)
        guard glyphRange.length > 0 else { return }
        for line in visualLineMetrics() {
            layoutManager.drawGlyphs(
                forGlyphRange: line.glyphRange,
                at: CGPoint(x: origin.x, y: origin.y + line.deltaY)
            )
        }
    }

    func containsText(at point: CGPoint, origin: CGPoint) -> Bool {
        lineUsedRects(at: origin).contains { $0.contains(point) }
    }

    func utf16Offset(at point: CGPoint, origin: CGPoint) -> Int {
        guard textStorage.length > 0 else { return 0 }
        let validGlyphRange = layoutManager.glyphRange(for: textContainer)
        guard validGlyphRange.length > 0 else { return 0 }
        let lines = visualLineMetrics()
        guard let firstLine = lines.first, let lastLine = lines.last else {
            return 0
        }

        if point.y < origin.y + firstLine.lineFragmentRect.minY {
            return 0
        }
        if point.y > origin.y + lastLine.lineFragmentRect.maxY {
            return textStorage.length
        }

        var targetIndex = 0
        for index in lines.indices {
            let lineMinY = origin.y + lines[index].lineFragmentRect.minY
            let lineMaxY = origin.y + lines[index].lineFragmentRect.maxY
            if point.y < lineMinY {
                return min(max(0, lines[index].charRange.location), textStorage.length)
            }
            if point.y <= lineMaxY {
                targetIndex = index
                break
            }
            targetIndex = index
        }

        let targetLine = lines[targetIndex]
        let lineMinX = origin.x + targetLine.usedRect.minX
        let lineMaxX = origin.x + targetLine.usedRect.maxX
        if point.x <= lineMinX {
            return min(max(0, targetLine.charRange.location), textStorage.length)
        }
        let truncatedRange = layoutManager.truncatedGlyphRange(
            inLineFragmentForGlyphAt: targetLine.glyphRange.location
        )
        let hasTruncation = truncatedRange.location != NSNotFound && truncatedRange.length > 0
        if point.x >= lineMaxX {
            if hasTruncation || targetIndex == lines.count - 1 {
                return textStorage.length
            }
            return lineSelectionEndOffset(for: targetLine)
        }

        let localPoint = CGPoint(
            x: point.x - origin.x,
            y: targetLine.lineFragmentRect.midY
        )
        var fraction: CGFloat = 0
        let rawGlyphIndex = layoutManager.glyphIndex(
            for: localPoint,
            in: textContainer,
            fractionOfDistanceThroughGlyph: &fraction
        )
        let glyphIndex = min(
            max(rawGlyphIndex, targetLine.glyphRange.location),
            NSMaxRange(targetLine.glyphRange) - 1
        )
        if hasTruncation,
           NSMaxRange(truncatedRange) >= NSMaxRange(targetLine.glyphRange),
           glyphIndex > truncatedRange.location
            || (glyphIndex == truncatedRange.location && fraction >= 0.5)
        {
            return textStorage.length
        }
        let characterRange = layoutManager.characterRange(
            forGlyphRange: NSRange(location: glyphIndex, length: 1),
            actualGlyphRange: nil
        )
        var characterIndex = fraction >= 0.5
            ? NSMaxRange(characterRange)
            : characterRange.location
        if targetIndex < lines.count - 1 {
            characterIndex = min(characterIndex, lineSelectionEndOffset(for: targetLine))
        }
        return min(max(0, characterIndex), textStorage.length)
    }

    func utf16Offset(
        in fragments: [SubtitleTableTextFragmentLayout],
        fullUTF16Length: Int,
        at point: CGPoint
    ) -> Int {
        let boxes: [(fragment: SubtitleTableTextFragmentLayout, bounds: CGRect)] = fragments.compactMap { fragment in
            let rect = bounds(for: fragment)
            guard !rect.isNull, !rect.isEmpty else { return nil }
            return (fragment, rect)
        }
        guard let first = boxes.first, let last = boxes.last else { return 0 }
        if point.y < first.bounds.minY {
            return 0
        }
        if point.y > last.bounds.maxY {
            return fullUTF16Length
        }
        for box in boxes {
            if point.y < box.bounds.minY {
                return box.fragment.logicalUTF16Range.location
            }
            if point.y <= box.bounds.maxY {
                update(with: box.fragment)
                return box.fragment.logicalUTF16Range.location
                    + utf16Offset(at: point, origin: box.fragment.origin)
            }
        }
        return fullUTF16Length
    }

    private func lineSelectionEndOffset(for line: VisualLineMetrics) -> Int {
        let nsText = textStorage.string as NSString
        var end = min(NSMaxRange(line.charRange), nsText.length)
        while end > line.charRange.location {
            let scalar = nsText.character(at: end - 1)
            if scalar == 0x0A || scalar == 0x0D {
                end -= 1
            } else {
                break
            }
        }
        return min(max(0, end), nsText.length)
    }

    func doubleClickUTF16Range(at point: CGPoint, origin: CGPoint) -> NSRange? {
        guard textStorage.length > 0 else { return nil }
        let validGlyphRange = layoutManager.glyphRange(for: textContainer)
        guard validGlyphRange.length > 0 else { return nil }
        let localPoint = CGPoint(x: point.x - origin.x, y: point.y - origin.y)
        let rawGlyphIndex = layoutManager.glyphIndex(
            for: localPoint,
            in: textContainer,
            fractionOfDistanceThroughGlyph: nil
        )
        let glyphIndex = min(
            max(rawGlyphIndex, validGlyphRange.location),
            NSMaxRange(validGlyphRange) - 1
        )
        let characterRange = layoutManager.characterRange(
            forGlyphRange: NSRange(location: glyphIndex, length: 1),
            actualGlyphRange: nil
        )
        let charIndex = min(
            max(0, characterRange.location),
            max(0, textStorage.length - 1)
        )
        let wordRange = textStorage.doubleClick(at: charIndex)
        return wordRange.length > 0 ? wordRange : nil
    }

    func selectionRects(
        forUTF16Range range: NSRange,
        at origin: CGPoint
    ) -> [CGRect] {
        let safeRange = NSIntersectionRange(
            range,
            NSRange(location: 0, length: textStorage.length)
        )
        guard safeRange.length > 0 else { return [] }
        let glyphRange = layoutManager.glyphRange(
            forCharacterRange: safeRange,
            actualCharacterRange: nil
        )
        let lines = visualLineMetrics()
        guard !lines.isEmpty else { return [] }
        var rects: [CGRect] = []
        for line in lines {
            let lineSelectionRange = NSIntersectionRange(glyphRange, line.glyphRange)
            guard lineSelectionRange.length > 0 else { continue }
            let baselineY = origin.y
                + line.lineFragmentRect.minY
                + line.originalBaselineY
                + line.deltaY
            let band = ReadOnlyTextSelectionMetrics.verticalBounds(
                baselineY: baselineY,
                fontSize: line.fontSize
            )
            layoutManager.enumerateEnclosingRects(
                forGlyphRange: lineSelectionRange,
                withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                in: textContainer
            ) { rect, _ in
                guard rect.width > 0 else { return }
                rects.append(CGRect(
                    x: origin.x + rect.minX,
                    y: band.minY,
                    width: rect.width,
                    height: band.height
                ))
            }
        }
        return ReadOnlyTextSelectionMetrics.resolvingAdjacentLineOverlaps(rects)
    }

    func usedRects(at origin: CGPoint) -> [CGRect] {
        lineUsedRects(at: origin)
    }

    func bounds(for fragment: SubtitleTableTextFragmentLayout) -> CGRect {
        update(with: fragment)
        return (unionUsedRect(at: fragment.origin) ?? CGRect(origin: fragment.origin, size: .zero))
            .intersection(fragment.clipRect)
    }

    func containsText(
        in fragment: SubtitleTableTextFragmentLayout,
        at point: CGPoint
    ) -> Bool {
        guard fragment.clipRect.contains(point) else { return false }
        update(with: fragment)
        return containsText(at: point, origin: fragment.origin)
    }

    func unionUsedRect(at origin: CGPoint) -> CGRect? {
        let rects = lineUsedRects(at: origin)
        guard var result = rects.first else { return nil }
        for rect in rects.dropFirst() {
            result = result.union(rect)
        }
        return result
    }

    func underlineRects(
        at origin: CGPoint,
        thickness: CGFloat,
        offset: CGFloat,
        backingScaleFactor: CGFloat
    ) -> [CGRect] {
        let scale = max(1, backingScaleFactor)
        let lineThickness = max(1 / scale, thickness)
        let lines = visualLineMetrics()
        let underlineOffsets = resolvedUnderlineOffsets(for: lines)
        return zip(lines, underlineOffsets).compactMap { line, lowestUnderlineOffset in
            guard line.usedRect.width > 0 else { return nil }
            let baseline = origin.y
                + line.lineFragmentRect.minY
                + line.originalBaselineY
                + line.deltaY
            let y = pixelAligned(baseline + lowestUnderlineOffset + offset, scale: scale)
            let minX = pixelFloored(origin.x + line.usedRect.minX, scale: scale)
            let maxX = pixelCeiled(origin.x + line.usedRect.maxX, scale: scale)
            return CGRect(
                x: minX,
                y: y,
                width: max(0, maxX - minX),
                height: lineThickness
            )
        }
    }

    func drawUnderline(
        at origin: CGPoint,
        color: NSColor,
        thickness: CGFloat,
        offset: CGFloat,
        backingScaleFactor: CGFloat
    ) {
        color.setFill()
        for rect in underlineRects(
            at: origin,
            thickness: thickness,
            offset: offset,
            backingScaleFactor: backingScaleFactor
        ) where rect.width > 0 {
            rect.fill()
        }
    }

    private func visualLineMetrics() -> [VisualLineMetrics] {
        if let cachedVisualLines {
            return cachedVisualLines
        }
        let computed: [VisualLineMetrics] = lineGlyphRanges().compactMap { glyphRange in
            guard glyphRange.length > 0 else { return nil }
            let lineFragmentRect = layoutManager.lineFragmentRect(
                forGlyphAt: glyphRange.location,
                effectiveRange: nil
            )
            let usedRect = layoutManager.lineFragmentUsedRect(
                forGlyphAt: glyphRange.location,
                effectiveRange: nil
            )
            let originalBaselineY = layoutManager.location(forGlyphAt: glyphRange.location).y
            let charRange = layoutManager.characterRange(
                forGlyphRange: glyphRange,
                actualGlyphRange: nil
            )
            let attrIndex = min(max(0, charRange.location), max(0, textStorage.length - 1))
            let attrs = textStorage.length > 0
                ? textStorage.attributes(at: attrIndex, effectiveRange: nil)
                : [:]
            let fallbackFont = (attrs[.font] as? NSFont) ?? SubtitleTableText.tagFont
            let paragraphStyle = attrs[.paragraphStyle] as? NSParagraphStyle
            let fixedLineHeight: CGFloat? = if let paragraphStyle,
                                               paragraphStyle.minimumLineHeight > 0,
                                               paragraphStyle.minimumLineHeight == paragraphStyle.maximumLineHeight
            {
                paragraphStyle.minimumLineHeight
            } else {
                nil
            }

            let fontSize = fallbackFont.pointSize
            let metricCenterYOffset = ReadOnlyTextSelectionMetrics
                .fixedLineHeightBaselineCenterOffset(fontSize: fontSize)
            let fallbackUnderlineOffset = -fallbackFont.underlinePosition
            let deltaY = fixedLineHeight.map {
                ($0 / 2) - (originalBaselineY - metricCenterYOffset)
            } ?? 0
            return VisualLineMetrics(
                glyphRange: glyphRange,
                charRange: charRange,
                lineFragmentRect: lineFragmentRect,
                usedRect: usedRect,
                originalBaselineY: originalBaselineY,
                fontSize: fontSize,
                metricCenterYOffset: metricCenterYOffset,
                fixedLineHeight: fixedLineHeight,
                fallbackUnderlineOffset: fallbackUnderlineOffset,
                deltaY: deltaY
            )
        }
        cachedVisualLines = computed
        return computed
    }

    private func resolvedUnderlineOffsets(for lines: [VisualLineMetrics]) -> [CGFloat] {
        if let cachedUnderlineOffsets, cachedUnderlineOffsets.count == lines.count {
            return cachedUnderlineOffsets
        }
        let nsText = textStorage.string as NSString
        let computed = lines.map { line -> CGFloat in
            var maxUnderlineOffset: CGFloat?
            let clampedStart = min(max(0, line.charRange.location), nsText.length)
            var clampedEnd = min(max(clampedStart, NSMaxRange(line.charRange)), nsText.length)
            while clampedEnd > clampedStart {
                let scalar = nsText.character(at: clampedEnd - 1)
                if scalar == 0x0A || scalar == 0x0D {
                    clampedEnd -= 1
                } else {
                    break
                }
            }
            let trimmedRange = NSRange(location: clampedStart, length: clampedEnd - clampedStart)
            if trimmedRange.length > 0 {
                let ctLine = CTLineCreateWithAttributedString(
                    textStorage.attributedSubstring(from: trimmedRange)
                )
                for case let run as CTRun in (CTLineGetGlyphRuns(ctLine) as NSArray) {
                    let dict = CTRunGetAttributes(run) as NSDictionary
                    if let runFont = (dict[kCTFontAttributeName] as? NSFont)
                        ?? (dict[NSAttributedString.Key.font] as? NSFont)
                    {
                        maxUnderlineOffset = max(
                            maxUnderlineOffset ?? -runFont.underlinePosition,
                            -runFont.underlinePosition
                        )
                    }
                }
            }
            return maxUnderlineOffset ?? line.fallbackUnderlineOffset
        }
        cachedUnderlineOffsets = computed
        return computed
    }

    private func lineUsedRects(at origin: CGPoint) -> [CGRect] {
        visualLineMetrics().compactMap { line in
            guard line.usedRect.width > 0, line.usedRect.height > 0 else { return nil }
            return line.usedRect.offsetBy(dx: origin.x, dy: origin.y)
        }
    }

    private func lineGlyphRanges() -> [NSRange] {
        let glyphRange = layoutManager.glyphRange(for: textContainer)
        guard glyphRange.length > 0 else { return [] }

        var lineRanges: [NSRange] = []
        var glyphIndex = glyphRange.location
        let glyphUpperBound = NSMaxRange(glyphRange)
        while glyphIndex < glyphUpperBound {
            var effectiveRange = NSRange(location: 0, length: 0)
            _ = layoutManager.lineFragmentUsedRect(
                forGlyphAt: glyphIndex,
                effectiveRange: &effectiveRange
            )
            let lineRange = NSIntersectionRange(effectiveRange, glyphRange)
            if lineRange.length > 0 {
                lineRanges.append(lineRange)
            }
            let nextIndex = NSMaxRange(effectiveRange)
            guard nextIndex > glyphIndex else { break }
            glyphIndex = nextIndex
        }
        return lineRanges
    }

    private func pixelAligned(_ value: CGFloat, scale: CGFloat) -> CGFloat {
        (value * scale).rounded() / scale
    }

    private func pixelFloored(_ value: CGFloat, scale: CGFloat) -> CGFloat {
        floor(value * scale) / scale
    }

    private func pixelCeiled(_ value: CGFloat, scale: CGFloat) -> CGFloat {
        ceil(value * scale) / scale
    }
}

struct SubtitleTableTextFragmentLayout {
    let attributed: NSAttributedString
    let origin: CGPoint
    let width: CGFloat
    let clipRect: CGRect
    let logicalUTF16Range: NSRange
    var maximumNumberOfLines: Int = 0

    var foregroundColor: NSColor? {
        guard attributed.length > 0 else { return nil }
        return attributed.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
    }
}

/// A pre-laid-out text fragment stored in row-local coordinates (`y` in `0..<rowHeight`)
/// inside the bounded row layout cache so row views, 120Hz pointer hit-testing, and
/// text selection reuse TextKit layout without re-measuring.
@MainActor
struct SubtitleTableCachedFragment {
    let layout: SubtitleTextLayout
    let attributed: NSAttributedString
    let origin: CGPoint
    let width: CGFloat
    let clipRect: CGRect
    let logicalUTF16Range: NSRange
    let usedRects: [CGRect]
    let unionUsedRect: CGRect?

    init(
        layout: SubtitleTextLayout,
        attributed: NSAttributedString,
        origin: CGPoint,
        width: CGFloat,
        clipRect: CGRect,
        logicalUTF16Range: NSRange
    ) {
        self.layout = layout
        self.attributed = attributed
        self.origin = origin
        self.width = width
        self.clipRect = clipRect
        self.logicalUTF16Range = logicalUTF16Range
        let rects = layout.usedRects(at: origin)
        self.usedRects = rects
        if var union = rects.first {
            for rect in rects.dropFirst() {
                union = union.union(rect)
            }
            let clipped = union.intersection(clipRect)
            self.unionUsedRect = (!clipped.isNull && !clipped.isEmpty) ? clipped : nil
        } else {
            self.unionUsedRect = nil
        }
    }

    var foregroundColor: NSColor? {
        guard attributed.length > 0 else { return nil }
        return attributed.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
    }

    func containsText(at localPoint: CGPoint) -> Bool {
        guard clipRect.contains(localPoint) else { return false }
        return usedRects.contains { $0.contains(localPoint) }
    }
}

/// Complete row-local layout snapshot cached per row inside the bounded LRU cache.
@MainActor
struct SubtitleTableRowLayout {
    let measurement: SubtitleTableRowMeasurement
    let columnLayout: SubtitleTableColumnLayout
    let columnFragments: [String: [SubtitleTableCachedFragment]]
    let laidOutTags: [SubtitleTableLaidOutTag]
    let cuesHoverRect: CGRect?
    let cueStateIndicatorRect: CGRect?
    let selectableTextVerticalBounds: (minY: CGFloat, maxY: CGFloat)?

    var height: CGFloat {
        measurement.height
    }
}
