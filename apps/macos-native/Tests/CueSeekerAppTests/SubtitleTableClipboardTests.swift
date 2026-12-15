import AppKit
import Testing
@testable import CueSeekerApp

private let expectedHTMLPrefix = "<html><head><meta charset=\"utf-8\"></head><body>"
private let expectedSameCellBreak = "<br style=\"mso-data-placement:same-cell;\">"
private let expectedEmptyTD = "<td></td>"

private func expectedTextTD(_ content: String) -> String {
    "<td style=\"mso-number-format:'\\@';white-space:pre-wrap\">\(content)</td>"
}

private func expectedNumericTD(_ content: String) -> String {
    "<td>\(content)</td>"
}

@Test
func subtitleTableClipboardCopiesHeadersAndPreservesMultilineCueCell() {
    let columns = SubtitleTableClipboard.columns(from: [
        WorkbenchTableColumn(id: "rowNumber", title: "#", kind: .rowNumber, width: .fixed(84)),
        WorkbenchTableColumn(id: "display", title: "Display Title", kind: .text, width: .fixed(300)),
        WorkbenchTableColumn(id: "time", title: "Time Range", kind: .text, width: .fixed(190)),
        WorkbenchTableColumn(id: "cues", title: "Cues", kind: .text, width: .flexible(min: 580)),
    ])
    let rows = [
        SubtitleTableRow(
            id: 1,
            displayTitle: "Episode 01",
            timeRange: "00:01.000 - 00:02.000",
            primaryCueText: "line one\nline two",
            cueGroupTexts: ["line one\nline two"],
            primaryGroupIndex: 0,
            displayIndex: 1
        ),
        SubtitleTableRow(
            id: 3,
            displayTitle: "Episode 03",
            timeRange: "00:04.000 - 00:06.000",
            primaryCueText: "single line",
            cueGroupTexts: ["single line"],
            primaryGroupIndex: 0,
            displayIndex: 3
        ),
        SubtitleTableRow(
            id: 5,
            displayTitle: "Episode 05",
            timeRange: "00:07.000 - 00:09.000",
            primaryCueText: "third selected",
            cueGroupTexts: ["third selected"],
            primaryGroupIndex: 0,
            displayIndex: 5
        ),
    ]

    let text = SubtitleTableClipboard.representations(rows: rows, columns: columns).plainText
    let expected = [
        "#\tDisplay Title\tTime Range\tCues",
        "1\tEpisode 01\t00:01.000 - 00:02.000\t\"line one\nline two\"",
        "2\tEpisode 03\t00:04.000 - 00:06.000\tsingle line",
        "3\tEpisode 05\t00:07.000 - 00:09.000\tthird selected",
    ].joined(separator: "\n")

    #expect(text == expected)
}

@Test
func subtitleTableClipboardCopiesCrossHourTimeRangeWithFullFormat() {
    let columns = SubtitleTableClipboard.columns(from: [
        WorkbenchTableColumn(id: "time", title: "Time Range", kind: .text, width: .fixed(190)),
    ])
    let row = SubtitleTableRow(
        id: 1,
        displayTitle: "Episode 01",
        timeRange: "00:15:18.120 - 01:16:32.450",
        cues: "cue"
    )

    let text = SubtitleTableClipboard.representations(rows: [row], columns: columns).plainText
    let expected = [
        "Time Range",
        "00:15:18.120 - 01:16:32.450",
    ].joined(separator: "\n")

    #expect(text == expected)
}

@Test
func subtitleTableClipboardPreservesMultilineNonCueCell() {
    let columns = SubtitleTableClipboard.columns(from: [
        WorkbenchTableColumn(id: "dateAdded", title: "Date Added", kind: .text, width: .fixed(190)),
        WorkbenchTableColumn(id: "display", title: "Display Title", kind: .text, width: .fixed(300)),
        WorkbenchTableColumn(id: "cues", title: "Cues", kind: .text, width: .flexible(min: 580)),
    ])
    let rows = [
        SubtitleTableRow(
            id: 1,
            dateAdded: "2026-06-29",
            displayTitle: "Main Title\nAlias Title",
            cues: "cue"
        ),
    ]

    let text = SubtitleTableClipboard.representations(rows: rows, columns: columns).plainText
    let expected = [
        "Date Added\tDisplay Title\tCues",
        "2026-06-29\t\"Main Title\nAlias Title\"\tcue",
    ].joined(separator: "\n")

    #expect(text == expected)
}

@Test
func subtitleTableClipboardCopiesLanguageColumnAsText() {
    let columns = SubtitleTableClipboard.columns(from: [
        WorkbenchTableColumn(id: "language", title: "Language", kind: .text, width: .fixed(160)),
    ])
    let row = SubtitleTableRow(
        id: 1,
        displayTitle: "Episode",
        cues: "cue",
        tags: [
            WorkbenchTag(key: "ja", label: "Japanese"),
            WorkbenchTag(key: "zh-Hans", label: "Simplified Chinese"),
        ]
    )

    let text = SubtitleTableClipboard.representations(rows: [row], columns: columns).plainText
    let expected = [
        "Language",
        "Japanese, Simplified Chinese",
    ].joined(separator: "\n")

    #expect(text == expected)
}

@Test
func subtitleTableClipboardQuotesTabsAndNormalizesCarriageReturns() {
    let columns = SubtitleTableClipboard.columns(from: [
        WorkbenchTableColumn(id: "display", title: "Display\tTitle", kind: .text, width: .fixed(300)),
        WorkbenchTableColumn(id: "cues", title: "Cues", kind: .text, width: .flexible(min: 580)),
    ])
    let row = SubtitleTableRow(
        id: 1,
        displayTitle: "Episode\t01",
        cues: "first\r\nsecond\rthird"
    )

    let text = SubtitleTableClipboard.representations(rows: [row], columns: columns).plainText
    let expected = [
        "\"Display\tTitle\"\tCues",
        "\"Episode\t01\"\t\"first\nsecond\nthird\"",
    ].joined(separator: "\n")

    #expect(text == expected)
}

@Test
func subtitleTableClipboardAlwaysUsesCompletePrimaryCueInsteadOfCueGroup() {
    let columns = SubtitleTableClipboard.columns(from: [
        WorkbenchTableColumn(id: "cues", title: "Cues", kind: .text, width: .flexible(min: 580)),
    ])
    let longLine = String(repeating: "x", count: 520)
    let primaryLines = [
        "primary line 0",
        "",
        longLine,
        "primary line 3",
        "primary line 4",
        "primary line 5",
        "primary line 6",
        "primary line 7",
    ]
    let primaryText = primaryLines.joined(separator: "\n")
    let row = SubtitleTableRow(
        id: 1,
        displayTitle: "Episode 01",
        primaryCueText: primaryText,
        cueGroupTexts: ["extra upper", primaryText, "extra lower"],
        primaryGroupIndex: 1
    )

    let text = SubtitleTableClipboard.representations(rows: [row], columns: columns).plainText

    #expect(text == "Cues\n\"\(primaryText)\"")
    #expect(!text.contains("extra upper"))
    #expect(!text.contains("extra lower"))
}

@Test
func subtitleTableClipboardExpandsCueGroupRowsWhenShowCueGroupEnabled() {
    let searchColumns = SubtitleTableClipboard.columns(from: SchemaWorkbenchSearchDefaults.columns)
    let excerptColumns = SubtitleTableClipboard.columns(from: SchemaWorkbenchSearchDefaults.excerptColumns)
    let groupRow = SubtitleTableRow(
        id: 1,
        primaryCueID: 101,
        dateAdded: "2026-12-13",
        displayTitle: "Episode 01",
        timeRange: "00:01.000 - 00:02.000",
        primaryCueText: "primary line 1\nprimary line 2",
        cueGroupTexts: ["extra upper", "primary line 1\nprimary line 2", "extra lower 1\nextra lower 2"],
        primaryGroupIndex: 1,
        displayIndex: 2
    )
    let singleRow = SubtitleTableRow(
        id: 2,
        primaryCueID: 102,
        dateAdded: "2026-12-12",
        displayTitle: "Episode 02",
        timeRange: "00:03.000 - 00:04.000",
        primaryCueText: "single cue",
        cueGroupTexts: ["single cue"],
        primaryGroupIndex: 0,
        displayIndex: 7
    )

    // Off: one row per selected item, sequential 1..K numeric index, no additional cue rows.
    let searchOff = SubtitleTableClipboard.representations(
        rows: [groupRow, singleRow],
        columns: searchColumns,
        showsCueGroup: false
    )
    #expect(
        searchOff.tabularText == [
            "#\tCues\tDisplay Title\tTime Range",
            "1\t\"primary line 1\nprimary line 2\"\tEpisode 01\t00:01.000 - 00:02.000",
            "2\tsingle cue\tEpisode 02\t00:03.000 - 00:04.000",
        ].joined(separator: "\n")
    )
    #expect(searchOff.html?.hasPrefix(expectedHTMLPrefix) == true)
    #expect(searchOff.html?.contains("</th>") == false)
    #expect(searchOff.html?.contains("font-weight") == false)
    #expect(searchOff.html?.contains("vertical-align") == false)
    #expect(searchOff.html?.contains("text-align") == false)
    #expect(searchOff.html?.contains("align=") == false)
    #expect(searchOff.html?.contains("valign=") == false)
    #expect(searchOff.html?.contains("x:num") == false)
    let expectedSearchHeaderRow = "<tr>\(expectedTextTD("#"))\(expectedTextTD("Cues"))\(expectedTextTD("Display Title"))\(expectedTextTD("Time Range"))</tr>"
    let expectedSearchPrimaryRow = "<tr>\(expectedNumericTD("1"))\(expectedTextTD("primary line 1\(expectedSameCellBreak)primary line 2"))\(expectedTextTD("Episode 01"))\(expectedTextTD("00:01.000 - 00:02.000"))</tr>"
    let expectedSearchSingleRow = "<tr>\(expectedNumericTD("2"))\(expectedTextTD("single cue"))\(expectedTextTD("Episode 02"))\(expectedTextTD("00:03.000 - 00:04.000"))</tr>"
    #expect(
        searchOff.html
            == "\(expectedHTMLPrefix)<table><thead>\(expectedSearchHeaderRow)</thead><tbody>\(expectedSearchPrimaryRow)\(expectedSearchSingleRow)</tbody></table></body></html>"
    )
    #expect((searchOff.html?.components(separatedBy: "<tr>").count ?? 0) - 1 == 3)

    // Search On (4 columns): primary row + 2 expanded rows with bare empty cells inside tbody.
    let searchOn = SubtitleTableClipboard.representations(
        rows: [groupRow, singleRow],
        columns: searchColumns,
        showsCueGroup: true
    )
    #expect(
        searchOn.tabularText == [
            "#\tCues\tDisplay Title\tTime Range",
            "1\t\"primary line 1\nprimary line 2\"\tEpisode 01\t00:01.000 - 00:02.000",
            "\textra upper\t\t",
            "\t\"extra lower 1\nextra lower 2\"\t\t",
            "2\tsingle cue\tEpisode 02\t00:03.000 - 00:04.000",
        ].joined(separator: "\n")
    )
    let expectedSearchExtraUpperRow = "<tr>\(expectedEmptyTD)\(expectedTextTD("extra upper"))\(expectedEmptyTD)\(expectedEmptyTD)</tr>"
    let expectedSearchExtraLowerRow = "<tr>\(expectedEmptyTD)\(expectedTextTD("extra lower 1\(expectedSameCellBreak)extra lower 2"))\(expectedEmptyTD)\(expectedEmptyTD)</tr>"
    #expect(
        searchOn.html
            == "\(expectedHTMLPrefix)<table><thead>\(expectedSearchHeaderRow)</thead><tbody>\(expectedSearchPrimaryRow)\(expectedSearchExtraUpperRow)\(expectedSearchExtraLowerRow)\(expectedSearchSingleRow)</tbody></table></body></html>"
    )
    #expect((searchOn.html?.components(separatedBy: "<tr>").count ?? 0) - 1 == 5)

    // Excerpt On (5 columns): header in thead; expanded rows have empty # and 3 empty trailing cells in tbody.
    let excerptOn = SubtitleTableClipboard.representations(
        rows: [groupRow, singleRow],
        columns: excerptColumns,
        showsCueGroup: true
    )
    #expect(
        excerptOn.tabularText == [
            "#\tCues\tDisplay Title\tTime Range\tDate Added",
            "1\t\"primary line 1\nprimary line 2\"\tEpisode 01\t00:01.000 - 00:02.000\t2026-12-13",
            "\textra upper\t\t\t",
            "\t\"extra lower 1\nextra lower 2\"\t\t\t",
            "2\tsingle cue\tEpisode 02\t00:03.000 - 00:04.000\t2026-12-12",
        ].joined(separator: "\n")
    )
    #expect(
        excerptOn.html?.contains(
            "<table><thead><tr>\(expectedTextTD("#"))\(expectedTextTD("Cues"))\(expectedTextTD("Display Title"))\(expectedTextTD("Time Range"))\(expectedTextTD("Date Added"))</tr></thead><tbody>"
        ) == true
    )
    #expect(
        excerptOn.html?.contains(
            "<tr>\(expectedNumericTD("1"))\(expectedTextTD("primary line 1\(expectedSameCellBreak)primary line 2"))\(expectedTextTD("Episode 01"))\(expectedTextTD("00:01.000 - 00:02.000"))\(expectedTextTD("2026-12-13"))</tr>"
        ) == true
    )
    #expect(
        excerptOn.html?.contains(
            "<tr>\(expectedEmptyTD)\(expectedTextTD("extra upper"))\(expectedEmptyTD)\(expectedEmptyTD)\(expectedEmptyTD)</tr>"
        ) == true
    )
    #expect(excerptOn.html?.hasSuffix("</tbody></table></body></html>") == true)

    // Columns without Cues never emit empty expansion rows even when showsCueGroup is true.
    let nonCueColumns = SubtitleTableClipboard.columns(from: [
        WorkbenchTableColumn(id: "display", title: "Display Title", kind: .text, width: .fixed(300)),
        WorkbenchTableColumn(id: "time", title: "Time Range", kind: .text, width: .fixed(190)),
    ])
    #expect(
        SubtitleTableClipboard.representations(rows: [groupRow], columns: nonCueColumns, showsCueGroup: true).plainText
            == "Display Title\tTime Range\nEpisode 01\t00:01.000 - 00:02.000"
    )

    // Large sequential index uses plain integer digits without thousands separators.
    let indexOnlyColumns = SubtitleTableClipboard.columns(from: [
        WorkbenchTableColumn(id: "rowNumber", title: "#", kind: .rowNumber, width: .fixed(50)),
    ])
    let thousandRows = Array(repeating: singleRow, count: 1000)
    let thousandReps = SubtitleTableClipboard.representations(
        rows: thousandRows,
        columns: indexOnlyColumns
    )
    let thousandLines = thousandReps.plainText.split(separator: "\n")
    #expect(thousandLines.first == "#")
    #expect(thousandLines.last == "1000")
    #expect(thousandReps.html?.contains(expectedNumericTD("1000")) == true)
}

@Test
func subtitleTableClipboardRepresentationsPreserveGridAndEscapeContent() {
    var builder = SubtitleTableClipboard.RepresentationBuilder()
    builder.append(cells: ["Cues", "Tags"])
    builder.append(cells: ["<first>\r\nsecond & \"third\"", "A\tB"])
    builder.append(cells: ["", "trailing"], numericColumnIndex: 0)

    let representations = builder.representations

    #expect(
        representations.tabularText
            == "Cues\tTags\n\"<first>\nsecond & \"\"third\"\"\"\t\"A\tB\"\n\ttrailing"
    )
    #expect(representations.plainText == representations.tabularText)
    #expect(representations.html?.hasPrefix(expectedHTMLPrefix) == true)
    #expect(representations.html?.contains("</th>") == false)
    #expect(representations.html?.contains("<thead") == false)
    #expect(representations.html?.contains("<tbody") == false)
    #expect(representations.html?.contains(expectedTextTD("Cues")) == true)
    #expect(
        representations.html?.contains(
            "&lt;first&gt;\(expectedSameCellBreak)second &amp; &quot;third&quot;"
        ) == true
    )
    #expect(representations.html?.contains("A&#9;B") == true)
    #expect(representations.html?.contains("<tr>\(expectedEmptyTD)\(expectedTextTD("trailing"))</tr>") == true)
    #expect((representations.html?.components(separatedBy: "<tr>").count ?? 0) - 1 == 3)
}

@Test
func subtitleTableClipboardWritesOnePasteboardItemWithAllRepresentations() throws {
    var builder = SubtitleTableClipboard.RepresentationBuilder()
    builder.append(cells: ["Cues"])
    builder.append(cells: ["first\nsecond"])
    let representations = builder.representations
    let pasteboard = NSPasteboard(name: .init("SubtitleTableClipboard-\(UUID().uuidString)"))
    defer { pasteboard.clearContents() }

    #expect(SubtitleTableClipboard.copy(representations: representations, to: pasteboard))
    let item = try #require(pasteboard.pasteboardItems?.first)

    #expect(pasteboard.pasteboardItems?.count == 1)
    #expect(item.string(forType: .html) == representations.html)
    #expect(item.string(forType: .tabularText) == representations.tabularText)
    #expect(item.string(forType: .string) == representations.plainText)
}

@Test
func subtitleTableClipboardCopiesPrimaryCueDeepLinksInRowOrder() {
    let rows = [
        SubtitleTableRow(
            id: 2,
            primaryCueID: 22,
            displayTitle: "Second",
            primaryCueText: "second\nline",
            cueGroupTexts: ["group extra", "second\nline"],
            primaryGroupIndex: 1
        ),
        SubtitleTableRow(
            id: 1,
            primaryCueID: 11,
            displayTitle: "First",
            primaryCueText: "first",
            cueGroupTexts: ["first"],
            primaryGroupIndex: 0
        ),
    ]
    let pasteboard = NSPasteboard(
        name: .init("SubtitleTableDeepLinks-\(UUID().uuidString)")
    )
    defer { pasteboard.clearContents() }

    #expect(SubtitleTableClipboard.copyDeepLinks(rows: rows, to: pasteboard))
    #expect(
        pasteboard.string(forType: .string)
            == """
            [second line](cueseeker://cue?id=22)
            [first](cueseeker://cue?id=11)
            """
    )
}

@Test
func subtitleTableTextCopyTrimsEachRowToSelectedColumnSpanForPartialCrossRowSelection() {
    let columns = [
        SubtitleTableTextCopyColumn(id: "display", title: "Display Title"),
        SubtitleTableTextCopyColumn(id: "cues", title: "Cues"),
        SubtitleTableTextCopyColumn(id: "time", title: "Time Range"),
    ]
    let rows = [
        SubtitleTableRow(
            id: 1,
            displayTitle: "Episode 01",
            timeRange: "00:01.000 - 00:02.000",
            cues: "first cue"
        ),
        SubtitleTableRow(
            id: 2,
            displayTitle: "Episode 02",
            timeRange: "00:03.000 - 00:04.000",
            cues: "second cue"
        ),
    ]
    var selection = SubtitleTableTextSelectionState()
    selection.begin(at: SubtitleTableTextPosition(
        row: .body(0),
        columnIndex: 1,
        utf16Offset: 3
    ))
    selection.updateFocus(to: SubtitleTableTextPosition(
        row: .body(1),
        columnIndex: 0,
        utf16Offset: 7
    ))
    let request = SubtitleTableTextCopyRequest(
        selection: selection,
        columns: columns,
        rowCount: rows.count,
        showsCueGroup: false
    )
    var builder = SubtitleTableTextCopyBuilder(request: request)
    builder.append(rows: rows, startingAt: 0)

    #expect(
        builder.representations.tabularText
            == "st cue\t00:01.000 - 00:02.000\nEpisode"
    )
    #expect(builder.representations.plainText == "st cue\t00:01.000 - 00:02.000\nEpisode")
    #expect(
        builder.representations.html
            == "\(expectedHTMLPrefix)<table><tr>\(expectedTextTD("st cue"))\(expectedTextTD("00:01.000 - 00:02.000"))</tr><tr>\(expectedTextTD("Episode"))</tr></table></body></html>"
    )
}

@Test
func subtitleTableTextCopyOutputsCleanPlainTextForSingleCellAndHeaderAndTrimsSameRowMultiColumn() {
    let columns = [
        SubtitleTableTextCopyColumn(id: "cues", title: "Cues"),
        SubtitleTableTextCopyColumn(id: "display", title: "Display Title"),
        SubtitleTableTextCopyColumn(id: "time", title: "Time Range"),
    ]
    let primary = "Line \"1\"\nLine 2"
    let extra = "Extra \"A\"\nExtra B"
    let row = SubtitleTableRow(
        id: 1,
        displayTitle: "Episode 01",
        timeRange: "00:01.000 - 00:02.000",
        primaryCueText: primary,
        cueGroupTexts: [primary, extra],
        primaryGroupIndex: 0
    )

    // Single body multiline primary cue (even with Show Cue Group on): clean plain text only.
    let primaryLength = (primary as NSString).length
    var singlePrimarySelection = SubtitleTableTextSelectionState()
    singlePrimarySelection.begin(at: SubtitleTableTextPosition(row: .body(0), columnIndex: 0, utf16Offset: 0))
    singlePrimarySelection.updateFocus(to: SubtitleTableTextPosition(row: .body(0), columnIndex: 0, utf16Offset: primaryLength))
    var singlePrimaryBuilder = SubtitleTableTextCopyBuilder(
        request: SubtitleTableTextCopyRequest(
            selection: singlePrimarySelection,
            columns: columns,
            rowCount: 1,
            showsCueGroup: true
        )
    )
    singlePrimaryBuilder.append(rows: [row], startingAt: 0)
    #expect(singlePrimaryBuilder.representations.plainText == primary)
    #expect(singlePrimaryBuilder.representations.tabularText == nil)
    #expect(singlePrimaryBuilder.representations.html == nil)

    // Single multiline Cue Group Text: clean plain text only without TSV quotes or HTML table.
    let extraStart = primaryLength + 1
    let extraEnd = extraStart + (extra as NSString).length
    var singleExtraSelection = SubtitleTableTextSelectionState()
    singleExtraSelection.begin(at: SubtitleTableTextPosition(row: .body(0), columnIndex: 0, utf16Offset: extraStart))
    singleExtraSelection.updateFocus(to: SubtitleTableTextPosition(row: .body(0), columnIndex: 0, utf16Offset: extraEnd))
    var singleExtraBuilder = SubtitleTableTextCopyBuilder(
        request: SubtitleTableTextCopyRequest(
            selection: singleExtraSelection,
            columns: columns,
            rowCount: 1,
            showsCueGroup: true
        )
    )
    singleExtraBuilder.append(rows: [row], startingAt: 0)
    #expect(singleExtraBuilder.representations.plainText == extra)
    #expect(singleExtraBuilder.representations.tabularText == nil)
    #expect(singleExtraBuilder.representations.html == nil)

    // Single header cell (middle column): clean plain text with no surrounding tabs.
    var singleHeaderSelection = SubtitleTableTextSelectionState()
    singleHeaderSelection.begin(at: SubtitleTableTextPosition(row: .header, columnIndex: 1, utf16Offset: 0))
    singleHeaderSelection.updateFocus(to: SubtitleTableTextPosition(row: .header, columnIndex: 1, utf16Offset: 13))
    let singleHeaderBuilder = SubtitleTableTextCopyBuilder(
        request: SubtitleTableTextCopyRequest(
            selection: singleHeaderSelection,
            columns: columns,
            rowCount: 1,
            showsCueGroup: false
        )
    )
    #expect(singleHeaderBuilder.representations.plainText == "Display Title")
    #expect(singleHeaderBuilder.representations.tabularText == nil)
    #expect(singleHeaderBuilder.representations.html == nil)

    // Leading static text + single table cell stays clean plain text without HTML.
    let combinedSingleCell = SubtitleTableClipboard.combine(
        staticText: "Cover Summary",
        tableRepresentations: singleHeaderBuilder.representations
    )
    #expect(combinedSingleCell.plainText == "Cover Summary\nDisplay Title")
    #expect(combinedSingleCell.tabularText == nil)
    #expect(combinedSingleCell.html == nil)

    // Multi-column header-only selection: wraps header in thead without empty tbody.
    var multiHeaderSelection = SubtitleTableTextSelectionState()
    multiHeaderSelection.begin(at: SubtitleTableTextPosition(row: .header, columnIndex: 1, utf16Offset: 0))
    multiHeaderSelection.updateFocus(to: SubtitleTableTextPosition(row: .header, columnIndex: 2, utf16Offset: 10))
    let multiHeaderBuilder = SubtitleTableTextCopyBuilder(
        request: SubtitleTableTextCopyRequest(
            selection: multiHeaderSelection,
            columns: columns,
            rowCount: 1,
            showsCueGroup: false
        )
    )
    #expect(multiHeaderBuilder.representations.plainText == "Display Title\tTime Range")
    #expect(multiHeaderBuilder.representations.tabularText == "Display Title\tTime Range")
    #expect(multiHeaderBuilder.representations.html?.contains("</th>") == false)
    #expect(multiHeaderBuilder.representations.html?.contains("<tbody") == false)
    #expect(
        multiHeaderBuilder.representations.html
            == "\(expectedHTMLPrefix)<table><thead><tr>\(expectedTextTD("Display Title"))\(expectedTextTD("Time Range"))</tr></thead></table></body></html>"
    )

    // Same row spanning trailing two columns: no leading tab for unselected Cues column.
    var twoColSelection = SubtitleTableTextSelectionState()
    twoColSelection.begin(at: SubtitleTableTextPosition(row: .body(0), columnIndex: 1, utf16Offset: 0))
    twoColSelection.updateFocus(to: SubtitleTableTextPosition(row: .body(0), columnIndex: 2, utf16Offset: 21))
    var twoColBuilder = SubtitleTableTextCopyBuilder(
        request: SubtitleTableTextCopyRequest(
            selection: twoColSelection,
            columns: columns,
            rowCount: 1,
            showsCueGroup: false
        )
    )
    twoColBuilder.append(rows: [row], startingAt: 0)
    #expect(twoColBuilder.representations.plainText == "Episode 01\t00:01.000 - 00:02.000")
    #expect(twoColBuilder.representations.tabularText == "Episode 01\t00:01.000 - 00:02.000")
    #expect((twoColBuilder.representations.html?.components(separatedBy: "<td").count ?? 0) - 1 == 2)
}

@Test
func subtitleTableTextCopySkipsBoundaryEmptyRowsAndRejectsZeroCharBoundarySelections() {
    let columns = [
        SubtitleTableTextCopyColumn(id: "cues", title: "Cues"),
        SubtitleTableTextCopyColumn(id: "display", title: "Display Title"),
    ]
    let rows = [
        SubtitleTableRow(id: 1, displayTitle: "Episode 01", cues: "first"),
        SubtitleTableRow(id: 2, displayTitle: "Episode 02", cues: "second"),
    ]
    let rowProvider: (Int) -> SubtitleTableRow? = { index in
        rows.indices.contains(index) ? rows[index] : nil
    }

    // Start at end of header last column -> body row 0 col 0: skips empty header, yields clean single cell.
    var headerEndToBody = SubtitleTableTextSelectionState()
    headerEndToBody.begin(at: SubtitleTableTextPosition(row: .header, columnIndex: 1, utf16Offset: 13))
    headerEndToBody.updateFocus(to: SubtitleTableTextPosition(row: .body(0), columnIndex: 0, utf16Offset: 5))
    let headerEndRequest = SubtitleTableTextCopyRequest(
        selection: headerEndToBody,
        columns: columns,
        rowCount: rows.count,
        showsCueGroup: false
    )
    #expect(headerEndRequest.hasCopyableText(rowProvider: rowProvider))
    var headerEndBuilder = SubtitleTableTextCopyBuilder(request: headerEndRequest)
    headerEndBuilder.append(rows: rows, startingAt: 0)
    #expect(headerEndBuilder.representations.plainText == "first")
    #expect(headerEndBuilder.representations.tabularText == nil)
    #expect(headerEndBuilder.representations.html == nil)

    // Start at end of header last column -> multiple body cells: trims empty header and omits thead/tbody.
    var headerEndToMultiBody = SubtitleTableTextSelectionState()
    headerEndToMultiBody.begin(at: SubtitleTableTextPosition(row: .header, columnIndex: 1, utf16Offset: 13))
    headerEndToMultiBody.updateFocus(to: SubtitleTableTextPosition(row: .body(1), columnIndex: 0, utf16Offset: 6))
    let headerEndToMultiBodyRequest = SubtitleTableTextCopyRequest(
        selection: headerEndToMultiBody,
        columns: columns,
        rowCount: rows.count,
        showsCueGroup: false
    )
    #expect(headerEndToMultiBodyRequest.includesHeader)
    var headerEndToMultiBodyBuilder = SubtitleTableTextCopyBuilder(request: headerEndToMultiBodyRequest)
    headerEndToMultiBodyBuilder.append(rows: rows, startingAt: 0)
    #expect(headerEndToMultiBodyBuilder.representations.tabularText == "first\tEpisode 01\nsecond")
    #expect(headerEndToMultiBodyBuilder.representations.html?.contains("<thead") == false)
    #expect(headerEndToMultiBodyBuilder.representations.html?.contains("<tbody") == false)
    #expect(
        headerEndToMultiBodyBuilder.representations.html
            == "\(expectedHTMLPrefix)<table><tr>\(expectedTextTD("first"))\(expectedTextTD("Episode 01"))</tr><tr>\(expectedTextTD("second"))</tr></table></body></html>"
    )

    // Start at end of row 0 last column -> row 1 col 0: skips empty row 0, yields clean single cell.
    var row0EndToRow1 = SubtitleTableTextSelectionState()
    row0EndToRow1.begin(at: SubtitleTableTextPosition(row: .body(0), columnIndex: 1, utf16Offset: 10))
    row0EndToRow1.updateFocus(to: SubtitleTableTextPosition(row: .body(1), columnIndex: 0, utf16Offset: 6))
    var row0EndBuilder = SubtitleTableTextCopyBuilder(
        request: SubtitleTableTextCopyRequest(
            selection: row0EndToRow1,
            columns: columns,
            rowCount: rows.count,
            showsCueGroup: false
        )
    )
    row0EndBuilder.append(rows: rows, startingAt: 0)
    #expect(row0EndBuilder.representations.plainText == "second")
    #expect(row0EndBuilder.representations.tabularText == nil)
    #expect(row0EndBuilder.representations.html == nil)

    // End at start of row 1 col 0: skips empty trailing row 1.
    var row0ToRow1Start = SubtitleTableTextSelectionState()
    row0ToRow1Start.begin(at: SubtitleTableTextPosition(row: .body(0), columnIndex: 0, utf16Offset: 0))
    row0ToRow1Start.updateFocus(to: SubtitleTableTextPosition(row: .body(1), columnIndex: 0, utf16Offset: 0))
    var row0ToRow1StartBuilder = SubtitleTableTextCopyBuilder(
        request: SubtitleTableTextCopyRequest(
            selection: row0ToRow1Start,
            columns: columns,
            rowCount: rows.count,
            showsCueGroup: false
        )
    )
    row0ToRow1StartBuilder.append(rows: rows, startingAt: 0)
    #expect(row0ToRow1StartBuilder.representations.plainText == "first\tEpisode 01")

    // Zero-character boundary selections are not copyable.
    for (start, end) in [
        (
            SubtitleTableTextPosition(row: .header, columnIndex: 1, utf16Offset: 13),
            SubtitleTableTextPosition(row: .body(0), columnIndex: 0, utf16Offset: 0)
        ),
        (
            SubtitleTableTextPosition(row: .body(0), columnIndex: 1, utf16Offset: 10),
            SubtitleTableTextPosition(row: .body(1), columnIndex: 0, utf16Offset: 0)
        ),
        (
            SubtitleTableTextPosition(row: .body(0), columnIndex: 0, utf16Offset: 5),
            SubtitleTableTextPosition(row: .body(0), columnIndex: 1, utf16Offset: 0)
        ),
    ] {
        var zeroSelection = SubtitleTableTextSelectionState()
        zeroSelection.begin(at: start)
        zeroSelection.updateFocus(to: end)
        let request = SubtitleTableTextCopyRequest(
            selection: zeroSelection,
            columns: columns,
            rowCount: rows.count,
            showsCueGroup: false
        )
        #expect(!request.hasCopyableText(rowProvider: rowProvider))
        var builder = SubtitleTableTextCopyBuilder(request: request)
        builder.append(rows: rows, startingAt: 0)
        #expect(builder.representations.isEmpty)
    }
}

@Test
func workbenchStaticTextCopyJoinsBreadcrumbPeersWithNewlineAndOthersWithTab() {
    #expect(
        WorkbenchStaticTextSelectionCoordinator.joinHorizontalRowPieces([
            (text: "Movies", prefersNewlineSeparator: true),
        ]) == "Movies"
    )
    #expect(
        WorkbenchStaticTextSelectionCoordinator.joinHorizontalRowPieces([
            (text: "All Folders", prefersNewlineSeparator: true),
            (text: "Movies", prefersNewlineSeparator: true),
            (text: "Episode 01", prefersNewlineSeparator: true),
        ]) == "All Folders\nMovies\nEpisode 01"
    )
    #expect(
        WorkbenchStaticTextSelectionCoordinator.joinHorizontalRowPieces([
            (text: "Resolution", prefersNewlineSeparator: false),
            (text: "1920 × 1080", prefersNewlineSeparator: false),
        ]) == "Resolution\t1920 × 1080"
    )
}

@Test
func subtitleTableTextCopySelectAllIncludesHeaderAndSplitsDisplayedCueGroup() {
    let columns = [
        SubtitleTableTextCopyColumn(id: "display", title: "Display Title"),
        SubtitleTableTextCopyColumn(id: "cues", title: "Cues"),
    ]
    let primary = "primary\nline"
    let row = SubtitleTableRow(
        id: 1,
        displayTitle: "Episode",
        primaryCueText: primary,
        cueGroupTexts: ["extra", primary],
        primaryGroupIndex: 1
    )
    var selection = SubtitleTableTextSelectionState()
    selection.begin(at: SubtitleTableTextPosition(row: .header, columnIndex: 0, utf16Offset: 0))
    selection.updateFocus(to: SubtitleTableTextPosition(row: .body(0), columnIndex: 1, utf16Offset: 19))
    let request = SubtitleTableTextCopyRequest(
        selection: selection,
        columns: columns,
        rowCount: 1,
        showsCueGroup: true
    )
    var builder = SubtitleTableTextCopyBuilder(request: request)
    builder.append(rows: [row], startingAt: 0)

    #expect(
        builder.representations.tabularText
            == "Display Title\tCues\nEpisode\t\"primary\nline\"\n\textra"
    )
    #expect(builder.representations.html?.contains("</th>") == false)
    #expect(
        builder.representations.html
            == "\(expectedHTMLPrefix)<table><thead><tr>\(expectedTextTD("Display Title"))\(expectedTextTD("Cues"))</tr></thead><tbody><tr>\(expectedTextTD("Episode"))\(expectedTextTD("primary\(expectedSameCellBreak)line"))</tr><tr>\(expectedEmptyTD)\(expectedTextTD("extra"))</tr></tbody></table></body></html>"
    )
    #expect((builder.representations.html?.components(separatedBy: "<tr>").count ?? 0) - 1 == 3)
}

@Test
func subtitleTableTextCopySplitsCueGroupAcrossSegmentsRightColumnsAndSeparatorOnlyBoundary() {
    let columns = [
        SubtitleTableTextCopyColumn(id: "cues", title: "Cues"),
        SubtitleTableTextCopyColumn(id: "display", title: "Display Title"),
        SubtitleTableTextCopyColumn(id: "time", title: "Time Range"),
    ]
    let primary = "Main 1\nMain 2" // length 13
    let extra1 = "Extra One" // offset 14..23
    let extra2 = "Extra Two\nSub" // offset 24..37
    let row0 = SubtitleTableRow(
        id: 1,
        displayTitle: "Episode 01",
        timeRange: "00:01.000 - 00:02.000",
        primaryCueText: primary,
        cueGroupTexts: [primary, extra1, extra2],
        primaryGroupIndex: 0
    )
    let row1 = SubtitleTableRow(
        id: 2,
        displayTitle: "Episode 02",
        timeRange: "00:03.000 - 00:04.000",
        cues: "Second row"
    )
    let rows = [row0, row1]
    let rowProvider: (Int) -> SubtitleTableRow? = { rows.indices.contains($0) ? rows[$0] : nil }

    // 1. Spanning primary + extra1 only (within Cues column): 1-col x 2-row TSV + HTML table.
    var primaryAndExtra1 = SubtitleTableTextSelectionState()
    primaryAndExtra1.begin(at: SubtitleTableTextPosition(row: .body(0), columnIndex: 0, utf16Offset: 7))
    primaryAndExtra1.updateFocus(to: SubtitleTableTextPosition(row: .body(0), columnIndex: 0, utf16Offset: 19))
    var primaryAndExtra1Builder = SubtitleTableTextCopyBuilder(
        request: SubtitleTableTextCopyRequest(
            selection: primaryAndExtra1,
            columns: columns,
            rowCount: rows.count,
            showsCueGroup: true
        )
    )
    primaryAndExtra1Builder.append(rows: rows, startingAt: 0)
    #expect(primaryAndExtra1Builder.representations.tabularText == "Main 2\nExtra")
    #expect(
        primaryAndExtra1Builder.representations.html
            == "\(expectedHTMLPrefix)<table><tr>\(expectedTextTD("Main 2"))</tr><tr>\(expectedTextTD("Extra"))</tr></table></body></html>"
    )

    // 2. Spanning extra1 + extra2 only (no primary, no right columns): 1-col x 2-row table without primary row.
    var twoExtras = SubtitleTableTextSelectionState()
    twoExtras.begin(at: SubtitleTableTextPosition(row: .body(0), columnIndex: 0, utf16Offset: 20))
    twoExtras.updateFocus(to: SubtitleTableTextPosition(row: .body(0), columnIndex: 0, utf16Offset: 37))
    var twoExtrasBuilder = SubtitleTableTextCopyBuilder(
        request: SubtitleTableTextCopyRequest(
            selection: twoExtras,
            columns: columns,
            rowCount: rows.count,
            showsCueGroup: true
        )
    )
    twoExtrasBuilder.append(rows: rows, startingAt: 0)
    #expect(twoExtrasBuilder.representations.tabularText == "One\n\"Extra Two\nSub\"")
    #expect(
        twoExtrasBuilder.representations.html
            == "\(expectedHTMLPrefix)<table><tr>\(expectedTextTD("One"))</tr><tr>\(expectedTextTD("Extra Two\(expectedSameCellBreak)Sub"))</tr></table></body></html>"
    )

    // 3. Starting mid-extra1 and dragging rightward/downward into right columns & next row:
    // row0 emits empty Cues + right columns first, then each selected extra cue with empty right columns.
    var midExtraToNextRow = SubtitleTableTextSelectionState()
    midExtraToNextRow.begin(at: SubtitleTableTextPosition(row: .body(0), columnIndex: 0, utf16Offset: 20))
    midExtraToNextRow.updateFocus(to: SubtitleTableTextPosition(row: .body(1), columnIndex: 1, utf16Offset: 7))
    var midExtraBuilder = SubtitleTableTextCopyBuilder(
        request: SubtitleTableTextCopyRequest(
            selection: midExtraToNextRow,
            columns: columns,
            rowCount: rows.count,
            showsCueGroup: true
        )
    )
    midExtraBuilder.append(rows: rows, startingAt: 0)
    #expect(
        midExtraBuilder.representations.tabularText == [
            "\tEpisode 01\t00:01.000 - 00:02.000",
            "One\t\t",
            "\"Extra Two\nSub\"\t\t",
            "Second row\tEpisode",
        ].joined(separator: "\n")
    )
    #expect(midExtraBuilder.representations.html?.contains("vertical-align") == false)
    #expect(midExtraBuilder.representations.html?.contains("x:num") == false)
    #expect(
        midExtraBuilder.representations.html?.contains(
            "<tr>\(expectedEmptyTD)\(expectedTextTD("Episode 01"))\(expectedTextTD("00:01.000 - 00:02.000"))</tr><tr>\(expectedTextTD("One"))\(expectedEmptyTD)\(expectedEmptyTD)</tr><tr>\(expectedTextTD("Extra Two\(expectedSameCellBreak)Sub"))\(expectedEmptyTD)\(expectedEmptyTD)</tr>"
        ) == true
    )

    // 4. Selection covering only the "\n" separator between segments has zero copyable characters.
    for (startOffset, endOffset) in [(13, 14), (23, 24)] {
        var separatorOnly = SubtitleTableTextSelectionState()
        separatorOnly.begin(at: SubtitleTableTextPosition(row: .body(0), columnIndex: 0, utf16Offset: startOffset))
        separatorOnly.updateFocus(to: SubtitleTableTextPosition(row: .body(0), columnIndex: 0, utf16Offset: endOffset))
        let request = SubtitleTableTextCopyRequest(
            selection: separatorOnly,
            columns: columns,
            rowCount: rows.count,
            showsCueGroup: true
        )
        #expect(!request.hasCopyableText(rowProvider: rowProvider))
        var builder = SubtitleTableTextCopyBuilder(request: request)
        builder.append(rows: rows, startingAt: 0)
        #expect(builder.representations.isEmpty)
    }
}

@Test
func subtitleTableTextCopyHeaderRangeAndEmojiStayStructurallySafe() {
    let columns = [
        SubtitleTableTextCopyColumn(id: "display", title: "Display Title"),
        SubtitleTableTextCopyColumn(id: "cues", title: "Cues"),
    ]
    var selection = SubtitleTableTextSelectionState()
    selection.begin(at: SubtitleTableTextPosition(
        row: .header,
        columnIndex: 0,
        utf16Offset: 8
    ))
    selection.updateFocus(to: SubtitleTableTextPosition(
        row: .body(0),
        columnIndex: 0,
        utf16Offset: 2
    ))
    let request = SubtitleTableTextCopyRequest(
        selection: selection,
        columns: columns,
        rowCount: 1,
        showsCueGroup: false
    )
    let row = SubtitleTableRow(id: 1, displayTitle: "😀A", cues: "cue")
    var builder = SubtitleTableTextCopyBuilder(request: request)
    builder.append(rows: [row], startingAt: 0)

    #expect(builder.representations.tabularText == "Title\tCues\n😀")
    #expect(builder.representations.html?.contains("</th>") == false)
    #expect(
        builder.representations.html
            == "\(expectedHTMLPrefix)<table><thead><tr>\(expectedTextTD("Title"))\(expectedTextTD("Cues"))</tr></thead><tbody><tr>\(expectedTextTD("😀"))</tr></tbody></table></body></html>"
    )
}

@Test
func subtitleTableClipboardCombineStaticTextAndTableRepresentations() {
    let columns = [
        SubtitleTableTextCopyColumn(id: "display", title: "Name"),
        SubtitleTableTextCopyColumn(id: "cues", title: "Cues"),
    ]
    var selection = SubtitleTableTextSelectionState()
    selection.begin(at: SubtitleTableTextPosition(row: .header, columnIndex: 0, utf16Offset: 0))
    selection.updateFocus(to: SubtitleTableTextPosition(row: .body(0), columnIndex: 1, utf16Offset: 15))
    let row = SubtitleTableRow(id: 1, displayTitle: "Ep 1", cues: "Hello & <world>")
    var builder = SubtitleTableTextCopyBuilder(
        request: SubtitleTableTextCopyRequest(
            selection: selection,
            columns: columns,
            rowCount: 1,
            showsCueGroup: false
        )
    )
    builder.append(rows: [row], startingAt: 0)
    let tableReps = builder.representations

    let combined = SubtitleTableClipboard.combine(
        staticText: "Summary <1> & more\n5 cues",
        tableRepresentations: tableReps
    )
    #expect(combined.plainText == "Summary <1> & more\n5 cues\n\(tableReps.plainText)")
    #expect(combined.tabularText == nil)
    #expect(
        combined.html
            == "\(expectedHTMLPrefix)Summary &lt;1&gt; &amp; more<br>5 cues\n<table><thead><tr>\(expectedTextTD("Name"))\(expectedTextTD("Cues"))</tr></thead><tbody><tr>\(expectedTextTD("Ep 1"))\(expectedTextTD("Hello &amp; &lt;world&gt;"))</tr></tbody></table></body></html>"
    )

    let tableOnly = SubtitleTableClipboard.combine(
        staticText: "",
        tableRepresentations: tableReps
    )
    #expect(tableOnly == tableReps)

    let emptyReps = SubtitleTableClipboard.Representations(plainText: "", tabularText: nil, html: nil)
    let staticOnly = SubtitleTableClipboard.combine(
        staticText: "24 cues",
        tableRepresentations: emptyReps
    )
    #expect(staticOnly == SubtitleTableClipboard.Representations(plainText: "24 cues", tabularText: nil, html: nil))

    let bothEmpty = SubtitleTableClipboard.combine(staticText: nil, tableRepresentations: emptyReps)
    #expect(bothEmpty.isEmpty)
}

@Test @MainActor
func subtitleTableHeaderIndexCheckboxRectCentersSquareHitArea() {
    let layout = SubtitleTableColumnLayout.resolve(
        contentWidth: 600,
        height: SubtitleTableMetrics.headerHeight,
        showsLanguageColumn: true,
        cuesMinimumWidth: 240
    )
    let checkboxRect = SubtitleVirtualTableHeaderView.indexCheckboxRect(in: layout)
    #expect(checkboxRect.width == SubtitleTableMetrics.checkboxSize)
    #expect(checkboxRect.height == SubtitleTableMetrics.checkboxSize)
    #expect(checkboxRect.midX == layout.indexRect.midX)
    #expect(checkboxRect.midY == layout.indexRect.midY)
    #expect(layout.indexRect.contains(checkboxRect))
}

@Test
func subtitleTableRowActionMenuOmitsCopyTimeRangeAndOrdersCueGroupDeepLinkAfterCopyCueDeepLink() {
    #expect(SubtitleTableRowAction.copyDeepLink.icon == .linkSimple)
    #expect(SubtitleTableRowAction.copyCueGroupDeepLink.icon == .linkSimple)

    let searchSingle = SubtitleTableRowActionMenuModel(style: .search, includesCueGroupActions: false)
    #expect(searchSingle.actions == [
        .play,
        .openSubtitleFolder,
        .saveToExcerpt,
        .copyCueText,
        .copyDeepLink,
    ])

    let searchGroup = SubtitleTableRowActionMenuModel(style: .search, includesCueGroupActions: true)
    #expect(searchGroup.actions == [
        .play,
        .openSubtitleFolder,
        .saveToExcerpt,
        .copyCueText,
        .copyCueGroupText,
        .copyDeepLink,
        .copyCueGroupDeepLink,
    ])

    let excerptSingle = SubtitleTableRowActionMenuModel(style: .excerpt, includesCueGroupActions: false)
    #expect(excerptSingle.actions == [
        .play,
        .openSubtitleFolder,
        .copyCueText,
        .copyDeepLink,
        .moveToList,
        .duplicateToList,
        .removeExcerpt,
    ])

    let excerptGroup = SubtitleTableRowActionMenuModel(style: .excerpt, includesCueGroupActions: true)
    #expect(excerptGroup.actions == [
        .play,
        .openSubtitleFolder,
        .copyCueText,
        .copyCueGroupText,
        .copyDeepLink,
        .copyCueGroupDeepLink,
        .moveToList,
        .duplicateToList,
        .removeExcerpt,
    ])
}

@Test
func subtitleTableRowCueGroupCopyTextAndMenuPresentationGateOnAdditionalCues() {
    let singleRow = SubtitleTableRow(
        id: 1,
        primaryCueID: 10,
        subtitlePath: "/Media/EP01.ass",
        displayTitle: "EP01",
        primaryCueText: "primary",
        cueGroupTexts: ["primary"],
        cueGroupCueIDs: [10],
        primaryGroupIndex: 0
    )
    let groupRow = SubtitleTableRow(
        id: 2,
        primaryCueID: 20,
        subtitlePath: "/Media/EP02.ass",
        displayTitle: "EP02",
        primaryCueText: "same",
        cueGroupTexts: ["same", "same", "tail"],
        cueGroupCueIDs: [19, 20, 21],
        primaryGroupIndex: 1
    )
    let unavailableGroupRow = SubtitleTableRow(
        id: 3,
        primaryCueID: 30,
        subtitlePath: "/Media/EP03.ass",
        displayTitle: "EP03",
        primaryCueText: "primary",
        cueGroupTexts: ["primary", "sibling"],
        primaryGroupIndex: 0,
        cueState: .unavailable(.cueMissing)
    )
    let unavailableSingleRow = SubtitleTableRow(
        id: 4,
        primaryCueID: 40,
        subtitlePath: "/Media/EP04.ass",
        displayTitle: "EP04",
        primaryCueText: "primary",
        cueGroupTexts: ["primary"],
        primaryGroupIndex: 0,
        cueState: .unavailable(.cueMissing)
    )

    #expect(singleRow.cueGroupCopyText == nil)
    #expect(singleRow.additionalCueDeepLinkInputs.isEmpty)
    #expect(groupRow.cueGroupCopyText == "same\ntail")
    #expect(groupRow.additionalCueDeepLinkInputs.map(\.cueText) == ["same", "tail"])
    #expect(groupRow.additionalCueDeepLinkInputs.map(\.cueID) == [19, 21])
    #expect(unavailableGroupRow.cueGroupCopyText == "sibling")
    #expect(unavailableGroupRow.additionalCueDeepLinkInputs.isEmpty)
    #expect(unavailableSingleRow.cueGroupCopyText == nil)

    func makePresentation(
        style: SubtitleTableRowActionMenuStyle,
        showsCueGroup: Bool,
        target: SubtitleTableRow
    ) -> SubtitleTableRowMenuPresentation {
        SubtitleTableRowMenuPresentation(
            id: UUID(),
            style: style,
            showsCueGroup: showsCueGroup,
            includesOpenFolder: true,
            disabledActions: target.cueState.disabledRowActions,
            destinations: [],
            target: target
        )
    }

    #expect(!makePresentation(style: .search, showsCueGroup: true, target: singleRow).model.actions.contains(.copyCueGroupText))
    #expect(!makePresentation(style: .search, showsCueGroup: true, target: singleRow).model.actions.contains(.copyCueGroupDeepLink))
    #expect(!makePresentation(style: .search, showsCueGroup: false, target: groupRow).model.actions.contains(.copyCueGroupText))
    #expect(!makePresentation(style: .search, showsCueGroup: false, target: groupRow).model.actions.contains(.copyCueGroupDeepLink))
    #expect(
        makePresentation(style: .search, showsCueGroup: true, target: groupRow).model.actions == [
            .play,
            .openSubtitleFolder,
            .saveToExcerpt,
            .copyCueText,
            .copyCueGroupText,
            .copyDeepLink,
            .copyCueGroupDeepLink,
        ]
    )
    #expect(!makePresentation(style: .excerpt, showsCueGroup: true, target: unavailableSingleRow).model.actions.contains(.copyCueGroupText))
    #expect(!makePresentation(style: .excerpt, showsCueGroup: true, target: unavailableSingleRow).model.actions.contains(.copyCueGroupDeepLink))
    let unavailableGroupPresentation = makePresentation(
        style: .excerpt,
        showsCueGroup: true,
        target: unavailableGroupRow
    )
    #expect(
        unavailableGroupPresentation.model.actions == [
            .play,
            .openSubtitleFolder,
            .copyCueText,
            .copyCueGroupText,
            .copyDeepLink,
            .copyCueGroupDeepLink,
            .moveToList,
            .duplicateToList,
            .removeExcerpt,
        ]
    )
    #expect(
        unavailableGroupPresentation.model.isEnabled(
            .copyCueGroupDeepLink,
            disabledActions: unavailableGroupPresentation.disabledActions
        )
    )
}

@Test
func subtitleTableRowActionMenuLocalOnlyRevealAndUnavailableExcerptRows() {
    #expect(SubtitleTableRowAction.openSubtitleFolder.icon == .finder)
    #expect(SubtitleTableRowAction.removeExcerpt.icon == .bookmarkSimpleSlash)
    #expect(SubtitleTableRowActionMenuModel.includesOpenFolder(forSubtitlePath: "/Volumes/Media/Show/EP01.srt"))
    #expect(!SubtitleTableRowActionMenuModel.includesOpenFolder(forSubtitlePath: ""))
    #expect(!SubtitleTableRowActionMenuModel.includesOpenFolder(forSubtitlePath: "   "))
    for remotePath in [
        "http://nas.local/webdav/EP01.srt",
        "https://nas.local/webdav/EP01.ass",
        "smb://nas.local/media/EP01.srt",
        "ftp://nas.local/media/EP01.srt",
        "nfs://nas.local/export/EP01.ass",
    ] {
        #expect(!SubtitleTableRowActionMenuModel.includesOpenFolder(forSubtitlePath: remotePath))
    }

    let remoteSearch = SubtitleTableRowActionMenuModel(
        style: .search,
        includesCueGroupActions: false,
        includesOpenFolder: false
    )
    #expect(remoteSearch.actions == [
        .play,
        .saveToExcerpt,
        .copyCueText,
        .copyDeepLink,
    ])

    let remoteExcerpt = SubtitleTableRowActionMenuModel(
        style: .excerpt,
        includesCueGroupActions: true,
        includesOpenFolder: false
    )
    #expect(remoteExcerpt.actions == [
        .play,
        .copyCueText,
        .copyCueGroupText,
        .copyDeepLink,
        .copyCueGroupDeepLink,
        .moveToList,
        .duplicateToList,
        .removeExcerpt,
    ])

    let localExcerpt = SubtitleTableRowActionMenuModel(
        style: .excerpt,
        includesCueGroupActions: false,
        includesOpenFolder: true
    )
    let unavailableStates: [SubtitleTableCueState] = [
        .unavailable(.libraryUnavailable),
        .unavailable(.subtitleMissing),
        .unavailable(.videoMissing),
        .unavailable(.cueMissing),
    ]
    for state in unavailableStates {
        #expect(!state.disabledRowActions.contains(.openSubtitleFolder))
        #expect(!state.disabledRowActions.contains(.copyCueGroupDeepLink))
        #expect(state.disabledRowActions == [.play, .saveToExcerpt, .moveToList, .duplicateToList])
        #expect(localExcerpt.isEnabled(.openSubtitleFolder, disabledActions: state.disabledRowActions))
        let selectable = localExcerpt.selectablePositions(disabledActions: state.disabledRowActions)
        #expect(selectable.contains(1))
        #expect(!selectable.contains(0))
    }
}

@Test
func copyDeepLinksFollowsShowsCueGroupWithSingleNewlinesAndPlainTextOnly() {
    let pasteboard = NSPasteboard.withUniqueName()
    defer { pasteboard.releaseGlobally() }

    let groupRow = SubtitleTableRow(
        id: 1,
        primaryCueID: 102,
        displayTitle: "Show - 01",
        primaryCueText: "Primary [line]",
        cueGroupTexts: ["Top extra", "Primary [line]", "Bottom\nextra"],
        cueGroupCueIDs: [101, 102, 103],
        primaryGroupIndex: 1
    )
    let soloRow = SubtitleTableRow(
        id: 2,
        primaryCueID: 205,
        displayTitle: "Show - 02",
        primaryCueText: "Solo line",
        cueGroupTexts: ["Solo line"],
        cueGroupCueIDs: [205],
        primaryGroupIndex: 0
    )

    #expect(SubtitleTableClipboard.copyDeepLinks(rows: [groupRow, soloRow], showsCueGroup: false, to: pasteboard))
    #expect(
        pasteboard.string(forType: .string)
            == "[Primary \\[line\\]](cueseeker://cue?id=102)\n[Solo line](cueseeker://cue?id=205)"
    )
    #expect(pasteboard.string(forType: .html) == nil)
    #expect(pasteboard.string(forType: .tabularText) == nil)

    #expect(SubtitleTableClipboard.copyDeepLinks(rows: [groupRow, soloRow], showsCueGroup: true, to: pasteboard))
    #expect(
        pasteboard.string(forType: .string)
            == [
                "[Primary \\[line\\]](cueseeker://cue?id=102)",
                "[Top extra](cueseeker://cue?id=101)",
                "[Bottom extra](cueseeker://cue?id=103)",
                "[Solo line](cueseeker://cue?id=205)",
            ].joined(separator: "\n")
    )
    #expect(pasteboard.string(forType: .html) == nil)
    #expect(pasteboard.string(forType: .tabularText) == nil)

    // Empty rows or rows missing primaryCueID return false without altering clipboard.
    let previous = pasteboard.string(forType: .string)
    #expect(!SubtitleTableClipboard.copyDeepLinks(rows: [], showsCueGroup: true, to: pasteboard))
    let missingIDRow = SubtitleTableRow(
        id: 3,
        primaryCueID: nil,
        displayTitle: "Show - 03",
        primaryCueText: "Missing",
        cueGroupTexts: ["Missing"],
        primaryGroupIndex: 0
    )
    #expect(!SubtitleTableClipboard.copyDeepLinks(rows: [missingIDRow], showsCueGroup: true, to: pasteboard))
    #expect(pasteboard.string(forType: .string) == previous)
}
