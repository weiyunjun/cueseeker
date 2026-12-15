import AppKit
import Foundation
@testable import CueSeekerCore
import Testing
@testable import CueSeekerApp

@Suite(.serialized)
@MainActor
struct NoFolderOnboardingAndFileEmptyStateTests {
    private func makeTestEnvironment(
        name: String = UUID().uuidString
    ) throws -> (suiteName: String, userDefaults: UserDefaults, rootDir: URL, databaseURL: URL) {
        let suiteName = "NoFolderOnboardingTests-\(name)"
        let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
        let rootDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("NoFolderOnboardingTests-\(name)", isDirectory: true)
        try FileManager.default.createDirectory(at: rootDir, withIntermediateDirectories: true)
        let databaseURL = rootDir.appendingPathComponent("CueSeeker.sqlite")
        return (suiteName, userDefaults, rootDir, databaseURL)
    }

    @Test
    func firstLaunchOpensFilePagePersistsItAndSubsequentLaunchesRestoreLastPrimaryPageUnlessDatabaseIsRecreated() throws {
        let env = try makeTestEnvironment()
        defer {
            env.userDefaults.removePersistentDomainAndPlist(forName: env.suiteName)
            try? FileManager.default.removeItem(at: env.rootDir)
        }

        // Verify DatabaseBootstrap reports fresh schema creation vs existing database accurately.
        let bootstrapProbeURL = env.rootDir.appendingPathComponent("BootstrapProbe.sqlite")
        #expect(try DatabaseBootstrap.prepare(at: bootstrapProbeURL).didCreateSchema)
        #expect(try !DatabaseBootstrap.prepare(at: bootstrapProbeURL).didCreateSchema)

        // 1. Brand-new launch (no saved primary page record + newly created SQLite database)
        // opens directly on File Level 1 and persists "file".
        #expect(env.userDefaults.string(forKey: "workbenchPanelMode") == nil)
        let firstApp = AppCoordinator(userDefaults: env.userDefaults, databaseURL: env.databaseURL)
        #expect(firstApp.indexing.selectedFolders.isEmpty)
        #expect(firstApp.workbenchLayout.panelMode == .file)
        #expect(firstApp.workbenchLayout.currentRoute == .file)
        #expect(firstApp.workbenchLayout.route.history == [.file])
        #expect(!firstApp.workbenchLayout.route.canGoBack)
        #expect(!firstApp.workbenchLayout.route.canGoForward)
        #expect(env.userDefaults.string(forKey: "workbenchPanelMode") == WorkbenchPanelMode.file.rawValue)

        // 2. Subsequent launch without switching pages keeps opening on File.
        let secondApp = AppCoordinator(userDefaults: env.userDefaults, databaseURL: env.databaseURL)
        #expect(secondApp.workbenchLayout.panelMode == .file)
        #expect(secondApp.workbenchLayout.currentRoute == .file)

        // 3. Switching to Search or Excerpt and relaunching restores the last visited primary page.
        secondApp.activateWorkbenchPanelMode(.search)
        #expect(secondApp.workbenchLayout.currentRoute == .search)
        #expect(env.userDefaults.string(forKey: "workbenchPanelMode") == WorkbenchPanelMode.search.rawValue)

        let thirdApp = AppCoordinator(userDefaults: env.userDefaults, databaseURL: env.databaseURL)
        #expect(thirdApp.workbenchLayout.panelMode == .search)
        #expect(thirdApp.workbenchLayout.currentRoute == .search)

        thirdApp.activateWorkbenchPanelMode(.excerpt)
        let fourthApp = AppCoordinator(userDefaults: env.userDefaults, databaseURL: env.databaseURL)
        #expect(fourthApp.workbenchLayout.panelMode == .excerpt)
        #expect(fourthApp.workbenchLayout.currentRoute == .excerpt)

        // 4. Deleting the local SQLite database while UserDefaults still holds "search"
        // triggers fresh schema initialization on launch and resets initial page & persistence to File.
        fourthApp.activateWorkbenchPanelMode(.search)
        #expect(env.userDefaults.string(forKey: "workbenchPanelMode") == WorkbenchPanelMode.search.rawValue)
        let reinitializedDBURL = env.rootDir.appendingPathComponent("ReinitializedCueSeeker.sqlite")
        let fifthApp = AppCoordinator(userDefaults: env.userDefaults, databaseURL: reinitializedDBURL)
        #expect(fifthApp.workbenchLayout.panelMode == .file)
        #expect(fifthApp.workbenchLayout.currentRoute == .file)
        #expect(fifthApp.workbenchLayout.route.history == [.file])
        #expect(!fifthApp.workbenchLayout.route.canGoBack)
        #expect(env.userDefaults.string(forKey: "workbenchPanelMode") == WorkbenchPanelMode.file.rawValue)
    }

    @Test
    func fileEmptyStateRichTextMeasurementHangingIndentAndParagraphSpacingHoldAcrossAllThreeLanguages() {
        defer { AppLocalization.apply(.english) }

        let baseFont = NSFont.systemFont(ofSize: WorkbenchControlMetrics.redesignFontSizeBody, weight: .regular)
        let prefixFont = NSFont.monospacedDigitSystemFont(ofSize: WorkbenchControlMetrics.redesignFontSizeBody, weight: .regular)
        let emphasisFont = NSFont.systemFont(ofSize: WorkbenchControlMetrics.redesignFontSizeBody, weight: .medium)
        let lineHeight = WorkbenchControlMetrics.redesignLineHeightCoverSummaryDescription
        let paragraphSpacing = WorkbenchControlMetrics.redesignSpacing4

        for language in [AppLanguage.english, .simplifiedChinese, .traditionalChinese] {
            AppLocalization.apply(language)
            let rules = [
                L("file.empty.rule.1"),
                L("file.empty.rule.2"),
                L("file.empty.rule.3"),
                L("file.empty.rule.4"),
            ]
            let text = rules.joined(separator: "\n")
            let emphasis = L("file.empty.rule.1.emphasis")
            let richStyle = WorkbenchSelectableTextNSView.RichStyle(
                paragraphSpacing: paragraphSpacing,
                hangingListPrefixFont: prefixFont,
                highlights: [
                    .init(substring: emphasis, font: emphasisFont, color: WorkbenchRedesignColors.NS.textSecondary)
                ]
            )

            // Verify attributed string styling: monospaced-digit prefixes, exact emphasis span,
            // trailing period excluded from emphasis, and zero trailing paragraphSpacing on rule 4.
            let attributed = WorkbenchSelectableTextNSView.makeAttributedString(
                text: text,
                font: baseFont,
                textColor: WorkbenchRedesignColors.NS.textSecondary,
                alignment: .left,
                lineBreakMode: .byWordWrapping,
                lineHeight: lineHeight,
                richStyle: richStyle
            )
            let nsText = text as NSString
            let emphasisRange = nsText.range(of: emphasis)
            #expect(emphasisRange.location != NSNotFound)
            #expect((attributed.attribute(.font, at: emphasisRange.location, effectiveRange: nil) as? NSFont) == emphasisFont)
            #expect((attributed.attribute(.foregroundColor, at: emphasisRange.location, effectiveRange: nil) as? NSColor) == WorkbenchRedesignColors.NS.textSecondary)
            let periodIndex = NSMaxRange(emphasisRange)
            #expect((attributed.attribute(.font, at: periodIndex, effectiveRange: nil) as? NSFont) == baseFont)
            #expect((attributed.attribute(.foregroundColor, at: periodIndex, effectiveRange: nil) as? NSColor) == WorkbenchRedesignColors.NS.textSecondary)

            var headIndent: CGFloat = 0
            var cursor = 0
            for paragraphIndex in 0..<4 {
                let pRange = nsText.paragraphRange(for: NSRange(location: cursor, length: 0))
                let appliedPrefixFont = attributed.attribute(.font, at: pRange.location, effectiveRange: nil) as? NSFont
                #expect(appliedPrefixFont == prefixFont)
                let bodyFont = attributed.attribute(.font, at: pRange.location + 3, effectiveRange: nil) as? NSFont
                #expect(bodyFont == baseFont)
                let pStyle = attributed.attribute(.paragraphStyle, at: pRange.location, effectiveRange: nil) as? NSParagraphStyle
                #expect(pStyle?.firstLineHeadIndent == 0)
                #expect((pStyle?.headIndent ?? 0) > 0)
                if paragraphIndex == 0 {
                    headIndent = pStyle?.headIndent ?? 0
                } else {
                    #expect(abs((pStyle?.headIndent ?? 0) - headIndent) < 0.001)
                }
                let expectedSpacing: CGFloat = paragraphIndex < 3 ? paragraphSpacing : 0
                #expect(pStyle?.paragraphSpacing == expectedSpacing)
                cursor = NSMaxRange(pRange)
            }

            // Helper to lay out the exact attributed string at a given container width.
            func layoutLines(width: CGFloat) -> [(minX: CGFloat, maxX: CGFloat, minY: CGFloat, maxY: CGFloat, firstGlyphX: CGFloat, charRange: NSRange)] {
                let storage = NSTextStorage(attributedString: attributed)
                let lm = NSLayoutManager()
                lm.usesFontLeading = true
                let tc = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
                tc.lineFragmentPadding = 0
                lm.addTextContainer(tc)
                storage.addLayoutManager(lm)
                lm.ensureLayout(for: tc)
                let valid = lm.glyphRange(for: tc)
                var out: [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, NSRange)] = []
                var gi = valid.location
                while gi < NSMaxRange(valid) {
                    var lr = NSRange(location: 0, length: 0)
                    let frag = lm.lineFragmentRect(forGlyphAt: gi, effectiveRange: &lr)
                    let used = lm.lineFragmentUsedRect(forGlyphAt: gi, effectiveRange: nil)
                    let firstX = lm.location(forGlyphAt: gi).x
                    let chars = lm.characterRange(forGlyphRange: lr, actualGlyphRange: nil)
                    out.append((used.minX, used.maxX, frag.minY, frag.maxY, firstX, chars))
                    guard lr.length > 0 else { break }
                    gi = NSMaxRange(lr)
                }
                return out
            }

            // Wide window (1200px): 4 single lines, tight shrunk width, exact height 4*20 + 3*16 = 128.
            let wideSize = WorkbenchSelectableTextNSView.measuredMultilineSize(
                for: text,
                font: baseFont,
                lineHeight: lineHeight,
                richStyle: richStyle,
                proposedWidth: 1_120
            )
            let wideLines = layoutLines(width: wideSize.width)
            #expect(wideLines.count == 4)
            #expect(wideSize.width < 1_120)
            #expect(wideSize.height == 4 * lineHeight + 3 * paragraphSpacing)

            // Narrow minimum window (600x560 => 520px content width, 475px content height):
            // wraps with exact hanging indent alignment, shrinks tightly without secondary re-wrap,
            // and leaves room for the main body + 12+36px status slot.
            let minContentWidth = WorkbenchControlMetrics.redesignWindowMinimumWidth
                - WorkbenchControlMetrics.redesignWorkbenchPageHorizontalPadding
                - WorkbenchControlMetrics.redesignWorkbenchPageTrailingPadding
            let narrowSize = WorkbenchSelectableTextNSView.measuredMultilineSize(
                for: text,
                font: baseFont,
                lineHeight: lineHeight,
                richStyle: richStyle,
                proposedWidth: minContentWidth
            )
            #expect(narrowSize.width <= minContentWidth)
            let proposedLines = layoutLines(width: minContentWidth)
            let shrunkLines = layoutLines(width: narrowSize.width)
            #expect(shrunkLines.count == proposedLines.count)
            #expect(narrowSize.height == CGFloat(proposedLines.count) * lineHeight + 3 * paragraphSpacing)

            // Verify wrapped continuation lines align strictly with the first body character of line 1.
            func firstBodyGlyphX(forParagraphRange pRange: NSRange, width: CGFloat) -> CGFloat {
                let storage = NSTextStorage(attributedString: attributed)
                let lm = NSLayoutManager()
                lm.usesFontLeading = true
                let tc = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
                tc.lineFragmentPadding = 0
                lm.addTextContainer(tc)
                storage.addLayoutManager(lm)
                lm.ensureLayout(for: tc)
                let bodyGlyphIndex = lm.glyphIndexForCharacter(at: pRange.location + 3)
                return lm.location(forGlyphAt: bodyGlyphIndex).x
            }
            var pCursor = 0
            for _ in 0..<4 {
                let pRange = nsText.paragraphRange(for: NSRange(location: pCursor, length: 0))
                let line1BodyX = firstBodyGlyphX(forParagraphRange: pRange, width: narrowSize.width)
                #expect(abs(line1BodyX - headIndent) < 0.05)
                pCursor = NSMaxRange(pRange)
            }
            for line in shrunkLines {
                let startsParagraph = line.charRange.location == 0
                    || nsText.character(at: line.charRange.location - 1) == 0x0A
                if !startsParagraph {
                    #expect(abs(line.minX - headIndent) < 0.01)
                }
            }

            // Verify minimum window 600x560 fits main body centered without clipping.
            let mainBodyHeight = WorkbenchControlMetrics.redesignEmptyStateIconSize
                + WorkbenchControlMetrics.redesignSpacing8
                + narrowSize.height
                + WorkbenchControlMetrics.redesignSpacing8
                + WorkbenchControlMetrics.redesignHeight
            let availableContentHeight = WorkbenchControlMetrics.redesignWindowMinimumHeight
                - WorkbenchControlMetrics.redesignWorkbenchTopbarHeight
                - WorkbenchControlMetrics.redesignWorkbenchPageTopPadding
                - WorkbenchControlMetrics.redesignWorkbenchPageBottomPadding
            #expect(mainBodyHeight <= availableContentHeight)

            // Sweep widths to guarantee shrinking to measured width never causes secondary re-wrapping.
            for width in stride(from: CGFloat(400), through: CGFloat(1_200), by: 25) {
                let measured = WorkbenchSelectableTextNSView.measuredMultilineSize(
                    for: text,
                    font: baseFont,
                    lineHeight: lineHeight,
                    richStyle: richStyle,
                    proposedWidth: width
                )
                #expect(measured.width <= width)
                let atProposed = layoutLines(width: width)
                let atMeasured = layoutLines(width: measured.width)
                #expect(atMeasured.count == atProposed.count, "Secondary re-wrap at width \(width) for \(language)")
                #expect(measured.height == CGFloat(atProposed.count) * lineHeight + 3 * paragraphSpacing)
            }
        }
    }
}
