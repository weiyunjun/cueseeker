import AppKit
import Testing
@testable import CueSeekerApp

@Suite
@MainActor
struct SubtitleTextLayoutTests {
    @Test
    func subtitleTextLayoutRendersAllBodyLinesByDefault() {
        let text = (0..<20)
            .map { "line \($0)" }
            .joined(separator: "\n")
        let attributed = SubtitleTableText.body(text)

        let uncapped = SubtitleTextLayout(maximumNumberOfLines: 0)
        uncapped.update(attributedString: attributed, width: 400)

        let defaultLayout = SubtitleTextLayout()
        defaultLayout.update(attributedString: attributed, width: 400)

        let explicitlyCapped = SubtitleTextLayout(maximumNumberOfLines: 6)
        explicitlyCapped.update(attributedString: attributed, width: 400)

        #expect(defaultLayout.usedHeight == uncapped.usedHeight)
        #expect(defaultLayout.usedHeight > explicitlyCapped.usedHeight)
    }

    @Test
    func subtitleTableBodyUsesFixedTwentyPointLineBoxesAcrossHardAndWrappedLines() throws {
        let layout = SubtitleTextLayout()
        let expectedLineHeight = WorkbenchControlMetrics.redesignLineHeightTableCell
        #expect(expectedLineHeight == 20)

        for (role, sample) in [
            (SubtitleTableTextRole.secondaryContext, "Episode Title 日本語"),
            (.metadata, "00:01:02 - 00:01:05"),
        ] {
            let single = SubtitleTableText.body(sample, role: role)
            layout.update(attributedString: single, width: 400)
            #expect(layout.usedHeight == expectedLineHeight)
            let singleRects = layout.usedRects(at: .zero)
            #expect(singleRects.count == 1)
            #expect(singleRects.first?.height == expectedLineHeight)

            let paragraph = try #require(
                single.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
            )
            #expect(paragraph.minimumLineHeight == expectedLineHeight)
            #expect(paragraph.maximumLineHeight == expectedLineHeight)
            #expect(paragraph.lineSpacing == 0)
            #expect(paragraph.paragraphSpacing == 0)
        }

        // Two explicit lines stack at 2 * 20 = 40 without trailing or extra lineSpacing.
        let twoLines = SubtitleTableText.body("First Line\nSecond Line", role: .secondaryContext)
        layout.update(attributedString: twoLines, width: 400)
        #expect(layout.usedHeight == 40)
        let lineRects = layout.usedRects(at: .zero)
        #expect(lineRects.count == 2)
        #expect(lineRects[0].height == 20)
        #expect(lineRects[1].height == 20)

        // Soft-wrapped plain text lines also stack cleanly at 20pt per visual line.
        let wrapped = SubtitleTableText.body(
            "Episode Soft Wrap Title Two Lines",
            role: .secondaryContext
        )
        layout.update(attributedString: wrapped, width: 120)
        let wrappedRects = layout.usedRects(at: .zero)
        #expect(wrappedRects.count > 1)
        #expect(layout.usedHeight == CGFloat(wrappedRects.count) * expectedLineHeight)
    }

    @Test
    func subtitleTextLayoutProjectsVerticallyLineFirstForMultilineAndShortLastLine() throws {
        let layout = SubtitleTextLayout()
        let firstLineText = "A very long primary subtitle line in table cell"
        let secondLineText = "Short"
        let fullText = "\(firstLineText)\n\(secondLineText)"
        let fullLength = (fullText as NSString).length
        let firstLineLength = (firstLineText as NSString).length
        let origin = CGPoint(x: 12, y: 16)

        layout.update(
            attributedString: SubtitleTableCueTextMeasurer.attributedString(
                fullText,
                style: .primary,
                foregroundColor: .labelColor
            ),
            width: 500
        )
        let lineRects = layout.usedRects(at: origin)
        #expect(lineRects.count == 2)
        let line0 = try #require(lineRects.first)
        let line1 = try #require(lineRects.last)
        #expect(line0.maxX > line1.maxX + 60)

        // Above first line clamps to cell start (0), regardless of horizontal X.
        #expect(
            layout.utf16Offset(
                at: CGPoint(x: line0.midX, y: line0.minY - 4),
                origin: origin
            ) == 0
        )
        // Below last line clamps to cell end, regardless of horizontal X.
        #expect(
            layout.utf16Offset(
                at: CGPoint(x: line0.minX + 2, y: line1.maxY + 4),
                origin: origin
            ) == fullLength
        )
        // Right of short second line locks to second line end instead of jumping to longer line 0.
        #expect(
            layout.utf16Offset(
                at: CGPoint(x: line0.maxX - 10, y: line1.midY),
                origin: origin
            ) == fullLength
        )
        // Right of first line stops at end of first line (excluding newline).
        #expect(
            layout.utf16Offset(
                at: CGPoint(x: line0.maxX + 24, y: line0.midY),
                origin: origin
            ) == firstLineLength
        )
        // Left of second line starts at first character of second line.
        #expect(
            layout.utf16Offset(
                at: CGPoint(x: line1.minX - 6, y: line1.midY),
                origin: origin
            ) == firstLineLength + 1
        )
    }

    @Test
    func subtitleTextLayoutProjectsMultiFragmentCueCellByVerticalReadingFlow() throws {
        let primaryText = "Very long primary dialogue line in the cues column"
        let extraText = "Hi"
        let primaryLength = (primaryText as NSString).length
        let extraLength = (extraText as NSString).length
        let fullLength = primaryLength + 1 + extraLength

        let cellRect = CGRect(x: 0, y: 0, width: 520, height: 72)
        let primaryAttributed = SubtitleTableCueTextMeasurer.attributedString(
            primaryText,
            style: .primary,
            foregroundColor: .labelColor
        )
        let primaryLayout = SubtitleTextLayout()
        primaryLayout.update(attributedString: primaryAttributed, width: 460)
        let primaryFragment = SubtitleTableCachedFragment(
            layout: primaryLayout,
            attributed: primaryAttributed,
            origin: CGPoint(x: 12, y: 12),
            clipRect: cellRect,
            logicalUTF16Range: NSRange(location: 0, length: primaryLength)
        )

        let extraAttributed = SubtitleTableCueTextMeasurer.attributedString(
            extraText,
            style: .extra,
            foregroundColor: .secondaryLabelColor
        )
        let extraLayout = SubtitleTextLayout()
        extraLayout.update(attributedString: extraAttributed, width: 460)
        let extraFragment = SubtitleTableCachedFragment(
            layout: extraLayout,
            attributed: extraAttributed,
            origin: CGPoint(x: 12, y: 40),
            clipRect: cellRect,
            logicalUTF16Range: NSRange(location: primaryLength + 1, length: extraLength)
        )
        let fragments = [primaryFragment, extraFragment]

        let primaryBounds = try #require(primaryFragment.unionUsedRect)
        let extraBounds = try #require(extraFragment.unionUsedRect)
        #expect(primaryBounds.maxX > extraBounds.maxX + 80)
        #expect(extraBounds.minY > primaryBounds.maxY)

        // Above first fragment -> start of cell (0).
        #expect(
            SubtitleTableCachedFragment.utf16Offset(
                in: fragments,
                fullUTF16Length: fullLength,
                at: CGPoint(x: primaryBounds.midX, y: primaryBounds.minY - 6)
            ) == 0
        )
        // Inter-fragment vertical gap -> start of next fragment (covering primary completely).
        let gapY = (primaryBounds.maxY + extraBounds.minY) / 2
        #expect(
            SubtitleTableCachedFragment.utf16Offset(
                in: fragments,
                fullUTF16Length: fullLength,
                at: CGPoint(x: primaryBounds.midX, y: gapY)
            ) == primaryLength + 1
        )
        // Right of shorter Cue Group extra subtitle -> end of extra subtitle (full cell), not mid-primary.
        #expect(
            SubtitleTableCachedFragment.utf16Offset(
                in: fragments,
                fullUTF16Length: fullLength,
                at: CGPoint(x: primaryBounds.maxX - 12, y: extraBounds.midY)
            ) == fullLength
        )
        // Below last fragment within row -> end of cell (fullLength).
        #expect(
            SubtitleTableCachedFragment.utf16Offset(
                in: fragments,
                fullUTF16Length: fullLength,
                at: CGPoint(x: primaryBounds.minX + 4, y: extraBounds.maxY + 6)
            ) == fullLength
        )
    }

    @Test
    func subtitleTextLayoutVisualLineCountMatchesCueTextMeasurerAcrossHardWrappedAndEmptyLines() {
        let measurer = SubtitleTableCueTextMeasurer()
        let layout = SubtitleTextLayout()
        let samples = [
            "",
            "hello",
            "hello\nworld",
            "hello\n\nworld",
            "hello\n",
            "\n",
            "A long subtitle line that must wrap across several visual lines inside a narrow cues column",
            "Line one wraps across a narrow column width\n\nTrailing line",
        ]
        for style in [SubtitleTableCueStyle.primary, .extra] {
            for width in [CGFloat(140), CGFloat(360)] {
                for sample in samples {
                    let expected = measurer.visualLineCount(text: sample, width: width, style: style)
                    layout.update(
                        attributedString: SubtitleTableCueTextMeasurer.attributedString(
                            sample,
                            style: style,
                            foregroundColor: .labelColor
                        ),
                        width: width
                    )
                    #expect(layout.visualLineCount == expected)
                }
            }
        }
    }
}
