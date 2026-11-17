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
}
