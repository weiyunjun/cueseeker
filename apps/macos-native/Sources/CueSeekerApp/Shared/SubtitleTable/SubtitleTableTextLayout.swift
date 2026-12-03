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
        if let lastAttributedString,
           abs(lastWidth - clampedWidth) < 0.001,
           lastMaxLines == resolvedMaxLines,
           (lastAttributedString === attributedString || lastAttributedString.isEqual(to: attributedString))
        {
            return
        }
        lastAttributedString = attributedString
        lastWidth = clampedWidth
        lastMaxLines = resolvedMaxLines
        textContainer.maximumNumberOfLines = resolvedMaxLines
        textStorage.setAttributedString(attributedString)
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

    func updateBodyText(
        _ text: String,
        availableWidth: CGFloat,
        role: SubtitleTableTextRole = .primaryContent,
        foregroundColor: NSColor? = nil
    ) {
        update(
            attributedString: SubtitleTableText.body(
                text,
                role: role,
                foregroundColor: foregroundColor
            ),
            width: max(0, availableWidth)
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

    func bodyFragment(
        _ text: String,
        in rect: CGRect,
        leading: CGFloat = SubtitleTableMetrics.cellLeading,
        trailing: CGFloat,
        role: SubtitleTableTextRole = .primaryContent,
        foregroundColor: NSColor? = nil
    ) -> SubtitleTableTextFragmentLayout {
        let attributed = SubtitleTableText.body(
            text,
            role: role,
            foregroundColor: foregroundColor
        )
        let width = max(0, rect.width - leading - trailing)
        update(attributedString: attributed, width: width)
        let origin = CGPoint(
            x: rect.minX + leading,
            y: rect.minY + max(0, (rect.height - usedHeight) / 2)
        )
        return SubtitleTableTextFragmentLayout(
            attributed: attributed,
            origin: origin,
            width: width,
            clipRect: rect,
            logicalUTF16Range: NSRange(
                location: 0,
                length: (text as NSString).length
            )
        )
    }

    var usedHeight: CGFloat {
        ceil(layoutManager.usedRect(for: textContainer).height)
    }

    var utf16Length: Int {
        textStorage.length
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
        let lowestUnderlineOffset: CGFloat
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
        if hasTruncation {
            if NSMaxRange(truncatedRange) >= NSMaxRange(targetLine.glyphRange) {
                let lastVisibleGlyph = truncatedRange.location
                if glyphIndex > lastVisibleGlyph
                    || (glyphIndex == lastVisibleGlyph && fraction >= 0.5)
                {
                    return textStorage.length
                }
            } else if NSLocationInRange(glyphIndex, truncatedRange) {
                let truncatedCharRange = layoutManager.characterRange(
                    forGlyphRange: truncatedRange,
                    actualGlyphRange: nil
                )
                return fraction >= 0.5
                    ? NSMaxRange(truncatedCharRange)
                    : truncatedCharRange.location
            }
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
        let fragmentBoxes: [(fragment: SubtitleTableTextFragmentLayout, bounds: CGRect)] = fragments.compactMap { fragment in
            let rect = bounds(for: fragment)
            guard !rect.isNull, !rect.isEmpty else { return nil }
            return (fragment, rect)
        }
        guard !fragmentBoxes.isEmpty else { return 0 }

        var bands: [(minY: CGFloat, maxY: CGFloat, items: [(fragment: SubtitleTableTextFragmentLayout, bounds: CGRect)])] = []
        for box in fragmentBoxes {
            if let lastIndex = bands.indices.last {
                let band = bands[lastIndex]
                let vOverlap = min(band.maxY, box.bounds.maxY) - max(band.minY, box.bounds.minY)
                let minHeight = min(band.maxY - band.minY, box.bounds.height)
                if minHeight > 0, vOverlap >= minHeight * 0.35 {
                    bands[lastIndex].items.append(box)
                    bands[lastIndex].items.sort { $0.bounds.minX < $1.bounds.minX }
                    bands[lastIndex].minY = min(band.minY, box.bounds.minY)
                    bands[lastIndex].maxY = max(band.maxY, box.bounds.maxY)
                    continue
                }
            }
            bands.append((box.bounds.minY, box.bounds.maxY, [box]))
        }

        guard let firstBand = bands.first, let lastBand = bands.last else { return 0 }
        if point.y < firstBand.minY {
            return 0
        }
        if point.y > lastBand.maxY {
            return fullUTF16Length
        }

        for band in bands {
            if point.y < band.minY {
                return band.items[0].fragment.logicalUTF16Range.location
            }
            if point.y <= band.maxY {
                if band.items.count == 1 {
                    let target = band.items[0].fragment
                    update(with: target)
                    return target.logicalUTF16Range.location + utf16Offset(at: point, origin: target.origin)
                }
                if point.x <= band.items[0].bounds.minX {
                    return band.items[0].fragment.logicalUTF16Range.location
                }
                for index in band.items.indices {
                    let item = band.items[index]
                    if point.x <= item.bounds.maxX {
                        update(with: item.fragment)
                        return item.fragment.logicalUTF16Range.location
                            + utf16Offset(at: point, origin: item.fragment.origin)
                    }
                    if index + 1 < band.items.count, point.x < band.items[index + 1].bounds.minX {
                        return band.items[index + 1].fragment.logicalUTF16Range.location
                    }
                }
                return NSMaxRange(band.items[band.items.count - 1].fragment.logicalUTF16Range)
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

    func usedRects(for fragments: [SubtitleTableTextFragmentLayout]) -> [CGRect] {
        fragments.flatMap { fragment -> [CGRect] in
            update(with: fragment)
            return usedRects(at: fragment.origin)
        }
    }

    func clippedUsedRects(
        for fragments: [SubtitleTableTextFragmentLayout],
        in visibleRect: CGRect
    ) -> [CGRect] {
        fragments.flatMap { fragment -> [CGRect] in
            update(with: fragment)
            return usedRects(at: fragment.origin).compactMap { rect in
                let clipped = rect.intersection(fragment.clipRect).intersection(visibleRect)
                return clipped.isNull || clipped.width <= 0 || clipped.height <= 0
                    ? nil
                    : clipped
            }
        }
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
        return visualLineMetrics(needsUnderlineOffset: true).compactMap { line in
            guard line.usedRect.width > 0 else { return nil }
            let baseline = origin.y
                + line.lineFragmentRect.minY
                + line.originalBaselineY
                + line.deltaY
            let y = pixelAligned(baseline + line.lowestUnderlineOffset + offset, scale: scale)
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

    private func visualLineMetrics(needsUnderlineOffset: Bool = false) -> [VisualLineMetrics] {
        let nsText: NSString? = needsUnderlineOffset ? (textStorage.string as NSString) : nil
        return lineGlyphRanges().compactMap { glyphRange in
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

            var maxUnderlineOffset: CGFloat?
            if let nsText {
                let clampedStart = min(max(0, charRange.location), nsText.length)
                var clampedEnd = min(max(clampedStart, NSMaxRange(charRange)), nsText.length)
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
            }
            let fontSize = fallbackFont.pointSize
            let metricCenterYOffset = ReadOnlyTextSelectionMetrics
                .fixedLineHeightBaselineCenterOffset(fontSize: fontSize)
            let lowestUnderlineOffset = maxUnderlineOffset ?? -fallbackFont.underlinePosition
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
                lowestUnderlineOffset: lowestUnderlineOffset,
                deltaY: deltaY
            )
        }
    }

    private func lineUsedRects(at origin: CGPoint) -> [CGRect] {
        lineGlyphRanges().compactMap { glyphRange in
            guard glyphRange.length > 0 else { return nil }
            let usedRect = layoutManager.lineFragmentUsedRect(
                forGlyphAt: glyphRange.location,
                effectiveRange: nil
            )
            guard usedRect.width > 0, usedRect.height > 0 else { return nil }
            return usedRect.offsetBy(dx: origin.x, dy: origin.y)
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
