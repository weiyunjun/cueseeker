import AppKit
import Foundation

struct SubtitleTableClipboardColumn {
    let id: String
    let title: String
    let value: (SubtitleTableRow) -> String

    static func make(from column: WorkbenchTableColumn) -> SubtitleTableClipboardColumn? {
        switch column.id {
        case "dateAdded":
            return SubtitleTableClipboardColumn(id: column.id, title: column.title) { $0.dateAdded }
        case "display":
            return SubtitleTableClipboardColumn(id: column.id, title: column.title) { $0.displayTitle }
        case "time":
            return SubtitleTableClipboardColumn(id: column.id, title: column.title) { $0.timeRange }
        case "cues":
            return SubtitleTableClipboardColumn(id: column.id, title: column.title) { $0.primaryCueText }
        case "language":
            return SubtitleTableClipboardColumn(id: column.id, title: column.title) { row in
                row.tags.map(\.label).joined(separator: ", ")
            }
        default:
            return nil
        }
    }
}

struct SubtitleTableTextCopyColumn: Equatable, Sendable {
    let id: String
    let title: String

    func text(for row: SubtitleTableRow, showsCueGroup: Bool) -> String {
        switch id {
        case "dateAdded":
            return row.dateAdded
        case "display":
            return row.displayTitle
        case "time":
            return row.timeRange
        case "cues":
            let cueTexts = [row.primaryCueText] + (showsCueGroup ? row.additionalCueTexts : [])
            return cueTexts.joined(separator: "\n")
        case "language":
            return row.tags.map(\.label).joined(separator: ", ")
        default:
            return ""
        }
    }
}

struct SubtitleTableTextCopyRequest: Equatable, Sendable {
    let selection: SubtitleTableTextSelectionState
    let columns: [SubtitleTableTextCopyColumn]
    let rowCount: Int
    let showsCueGroup: Bool

    var includesHeader: Bool {
        guard let range = selection.orderedRange else { return false }
        return range.start.row == .header
    }

    var bodyRowRange: Range<Int> {
        let safeRowCount = max(0, rowCount)
        guard let range = selection.orderedRange,
              case .body(let endRow) = range.end.row
        else {
            return 0..<0
        }
        let startRow: Int
        switch range.start.row {
        case .header:
            startRow = 0
        case .body(let row):
            startRow = row
        }
        let lowerBound = min(max(0, startRow), safeRowCount)
        let endExclusive = endRow >= safeRowCount
            ? safeRowCount
            : max(0, endRow + 1)
        let upperBound = min(max(lowerBound, endExclusive), safeRowCount)
        return lowerBound..<upperBound
    }
    func trimmedSelectedCells(
        for row: SubtitleTableTextRow,
        bodyRow: SubtitleTableRow?
    ) -> [String]? {
        guard !columns.isEmpty else { return nil }
        var firstNonEmpty: Int?
        var lastNonEmpty: Int?
        var extracted: [String] = []
        extracted.reserveCapacity(columns.count)
        for (columnIndex, column) in columns.enumerated() {
            let rawText: String
            switch row {
            case .header:
                rawText = column.title
            case .body:
                guard let bodyRow else { return nil }
                rawText = column.text(for: bodyRow, showsCueGroup: showsCueGroup)
            }
            let cellSelection = selection.cellSelection(
                row: row,
                columnIndex: columnIndex,
                utf16Length: (rawText as NSString).length
            )
            let text = Self.selectedText(rawText, selection: cellSelection)
            if !text.isEmpty {
                if firstNonEmpty == nil {
                    firstNonEmpty = columnIndex
                }
                lastNonEmpty = columnIndex
            }
            extracted.append(text)
        }
        guard let firstNonEmpty, let lastNonEmpty else { return nil }
        return Array(extracted[firstNonEmpty...lastNonEmpty])
    }

    func hasCopyableText(rowProvider: (Int) -> SubtitleTableRow?) -> Bool {
        guard !columns.isEmpty else { return false }
        if includesHeader, trimmedSelectedCells(for: .header, bodyRow: nil) != nil {
            return true
        }
        guard !bodyRowRange.isEmpty, let range = selection.orderedRange else { return false }
        for rowIndex in bodyRowRange {
            if let row = rowProvider(rowIndex) {
                if trimmedSelectedCells(for: .body(rowIndex), bodyRow: row) != nil {
                    return true
                }
            } else if SubtitleTableTextPosition(row: .body(rowIndex), columnIndex: 0, utf16Offset: 0) < range.end {
                return true
            }
        }
        return false
    }

    private static func selectedText(
        _ text: String,
        selection: SubtitleTableTextCellSelection
    ) -> String {
        switch selection {
        case .none:
            return ""
        case .full:
            return text
        case .range(let range):
            let source = text as NSString
            let safeRange = NSIntersectionRange(
                range,
                NSRange(location: 0, length: source.length)
            )
            guard safeRange.length > 0 else { return "" }
            return source.substring(
                with: source.rangeOfComposedCharacterSequences(for: safeRange)
            )
        }
    }
}

struct SubtitleTableTextCopyBuilder {
    private let request: SubtitleTableTextCopyRequest
    private var representationBuilder = SubtitleTableClipboard.RepresentationBuilder()
    private var appendedRowCount = 0
    private var singleCellPlainText: String?

    init(request: SubtitleTableTextCopyRequest) {
        self.request = request
        if request.includesHeader,
           let headerCells = request.trimmedSelectedCells(for: .header, bodyRow: nil)
        {
            appendTrimmedRow(cells: headerCells, isHeader: true)
        }
    }

    mutating func append(rows: [SubtitleTableRow], startingAt startingRow: Int) {
        guard !request.columns.isEmpty else { return }
        for (offset, row) in rows.enumerated() {
            let rowIndex = startingRow + offset
            guard request.bodyRowRange.contains(rowIndex),
                  let cells = request.trimmedSelectedCells(for: .body(rowIndex), bodyRow: row)
            else { continue }
            appendTrimmedRow(cells: cells, isHeader: false)
        }
    }

    private mutating func appendTrimmedRow(cells: [String], isHeader: Bool) {
        guard !cells.isEmpty else { return }
        appendedRowCount += 1
        if appendedRowCount == 1, cells.count == 1 {
            singleCellPlainText = SubtitleTableClipboard.normalizedCell(cells[0])
        } else {
            singleCellPlainText = nil
        }
        representationBuilder.append(cells: cells, isHeader: isHeader)
    }

    var representations: SubtitleTableClipboard.Representations {
        if appendedRowCount == 1, let singleCellPlainText {
            return SubtitleTableClipboard.Representations(
                plainText: singleCellPlainText,
                tabularText: nil,
                html: nil
            )
        }
        return representationBuilder.representations
    }
}

enum SubtitleTableClipboard {
    struct Representations: Equatable {
        let plainText: String
        let tabularText: String?
        let html: String?

        var isEmpty: Bool {
            plainText.isEmpty
        }
    }

    struct RepresentationBuilder {
        private var tabularText = ""
        private var htmlRows = ""
        private var hasRows = false

        mutating func append(cells: [String], isHeader: Bool = false) {
            guard !cells.isEmpty else { return }
            let normalizedCells = cells.map(SubtitleTableClipboard.normalizedCell)
            if hasRows {
                tabularText.append("\n")
            }
            tabularText.append(
                normalizedCells.map(SubtitleTableClipboard.tsvCell).joined(separator: "\t")
            )

            let tag = isHeader ? "th" : "td"
            let htmlCells = normalizedCells.map { value in
                "<\(tag) style=\"mso-number-format:'\\@';white-space:pre-wrap\">\(SubtitleTableClipboard.htmlCell(value))</\(tag)>"
            }
            htmlRows.append("<tr>\(htmlCells.joined())</tr>")
            hasRows = true
        }

        var representations: Representations {
            guard !tabularText.isEmpty else {
                return Representations(plainText: "", tabularText: nil, html: nil)
            }
            let html = "<html><head><meta charset=\"utf-8\"></head><body><table>\(htmlRows)</table></body></html>"
            return Representations(
                plainText: tabularText,
                tabularText: tabularText,
                html: html
            )
        }
    }

    struct TSVBuilder {
        private let columns: [SubtitleTableClipboardColumn]
        private let cueColumnIndex: Int?
        private var representationBuilder = RepresentationBuilder()

        init(columns: [SubtitleTableClipboardColumn], showsCueGroup: Bool = false) {
            self.columns = columns
            cueColumnIndex = showsCueGroup ? columns.firstIndex { $0.id == "cues" } : nil
            representationBuilder.append(cells: columns.map(\.title), isHeader: true)
        }

        mutating func append(rows: [SubtitleTableRow]) {
            for row in rows {
                append(row: row)
            }
        }

        private mutating func append(row: SubtitleTableRow) {
            guard !columns.isEmpty else {
                return
            }
            representationBuilder.append(cells: columns.map { $0.value(row) })
            guard let cueColumnIndex else { return }
            for cueText in row.additionalCueTexts {
                var cells = Array(repeating: "", count: columns.count)
                cells[cueColumnIndex] = cueText
                representationBuilder.append(cells: cells)
            }
        }

        var representations: Representations {
            representationBuilder.representations
        }

        var text: String {
            representations.tabularText ?? representations.plainText
        }
    }

    static func columns(from visibleColumns: [WorkbenchTableColumn]) -> [SubtitleTableClipboardColumn] {
        visibleColumns.compactMap(SubtitleTableClipboardColumn.make)
    }

    static func tsv(
        rows: [SubtitleTableRow],
        columns: [SubtitleTableClipboardColumn],
        showsCueGroup: Bool = false
    ) -> String {
        var builder = TSVBuilder(columns: columns, showsCueGroup: showsCueGroup)
        builder.append(rows: rows)
        return builder.text
    }

    static func representations(
        rows: [SubtitleTableRow],
        columns: [SubtitleTableClipboardColumn],
        showsCueGroup: Bool = false
    ) -> Representations {
        var builder = TSVBuilder(columns: columns, showsCueGroup: showsCueGroup)
        builder.append(rows: rows)
        return builder.representations
    }

    @discardableResult
    static func copy(
        rows: [SubtitleTableRow],
        columns: [SubtitleTableClipboardColumn],
        showsCueGroup: Bool = false,
        to pasteboard: NSPasteboard = .general
    ) -> Bool {
        copy(representations: representations(rows: rows, columns: columns, showsCueGroup: showsCueGroup), to: pasteboard)
    }

    @discardableResult
    static func copy(
        representations: Representations,
        to pasteboard: NSPasteboard = .general
    ) -> Bool {
        guard !representations.isEmpty else {
            return false
        }

        if representations.tabularText != nil || representations.html != nil {
            let item = NSPasteboardItem()
            if let html = representations.html, !item.setString(html, forType: .html) {
                return false
            }
            if let tabularText = representations.tabularText, !item.setString(tabularText, forType: .tabularText) {
                return false
            }
            guard item.setString(representations.plainText, forType: .string) else {
                return false
            }
            pasteboard.clearContents()
            return pasteboard.writeObjects([item])
        }

        pasteboard.clearContents()
        return pasteboard.setString(representations.plainText, forType: .string)
    }

    static func combine(
        staticText: String?,
        tableRepresentations: Representations
    ) -> Representations {
        let leadingStatic = staticText ?? ""
        switch (!leadingStatic.isEmpty, !tableRepresentations.isEmpty) {
        case (false, false):
            return Representations(plainText: "", tabularText: nil, html: nil)
        case (true, false):
            return Representations(plainText: leadingStatic, tabularText: nil, html: nil)
        case (false, true):
            return tableRepresentations
        case (true, true):
            let plainText = "\(leadingStatic)\n\(tableRepresentations.plainText)"
            let html: String? = tableRepresentations.html.map { tableHTML in
                let escapedStatic = htmlCell(normalizedCell(leadingStatic))
                let tableBodyHTML = extractHTMLBodyContent(from: tableHTML)
                return "<html><head><meta charset=\"utf-8\"></head><body>\(escapedStatic)\n\(tableBodyHTML)</body></html>"
            }
            return Representations(
                plainText: plainText,
                tabularText: nil,
                html: html
            )
        }
    }

    private static func extractHTMLBodyContent(from htmlDocument: String) -> String {
        guard let bodyStart = htmlDocument.range(of: "<body>")?.upperBound,
              let bodyEnd = htmlDocument.range(of: "</body>", range: bodyStart..<htmlDocument.endIndex)?.lowerBound
        else {
            return htmlDocument
        }
        return String(htmlDocument[bodyStart..<bodyEnd])
    }

    @discardableResult
    static func copy(text: String) -> Bool {
        guard !text.isEmpty else {
            return false
        }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        return pasteboard.setString(text, forType: .string)
    }

    @discardableResult
    static func copyDeepLinks(
        rows: [SubtitleTableRow],
        to pasteboard: NSPasteboard = .general
    ) -> Bool {
        let cues = rows.compactMap { row -> (cueText: String, cueID: Int64)? in
            guard let cueID = row.primaryCueID else { return nil }
            return (row.primaryCueText, cueID)
        }
        guard cues.count == rows.count else {
            return false
        }
        return CueClipboard.copyDeepLinks(cues, to: pasteboard)
    }

    fileprivate static func normalizedCell(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
    }

    private static func tsvCell(_ value: String) -> String {
        guard value.contains("\t") || value.contains("\n") || value.contains("\"") else {
            return value
        }
        return "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
    }

    private static func htmlCell(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
            .replacingOccurrences(of: "\t", with: "&#9;")
            .replacingOccurrences(of: "\n", with: "<br>")
    }
}
