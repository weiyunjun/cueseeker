import AppKit
import Foundation

struct SubtitleTableClipboardColumn {
    let id: String
    let title: String
    let value: (SubtitleTableRow, Int) -> String

    static func make(from column: WorkbenchTableColumn) -> SubtitleTableClipboardColumn? {
        switch column.id {
        case "rowNumber":
            return SubtitleTableClipboardColumn(id: column.id, title: column.title) { _, rowNumber in String(rowNumber) }
        case "dateAdded":
            return SubtitleTableClipboardColumn(id: column.id, title: column.title) { row, _ in row.dateAdded }
        case "display":
            return SubtitleTableClipboardColumn(id: column.id, title: column.title) { row, _ in row.displayTitle }
        case "time":
            return SubtitleTableClipboardColumn(id: column.id, title: column.title) { row, _ in row.timeRange }
        case "cues":
            return SubtitleTableClipboardColumn(id: column.id, title: column.title) { row, _ in row.primaryCueText }
        case "language":
            return SubtitleTableClipboardColumn(id: column.id, title: column.title) { row, _ in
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

    func text(for row: SubtitleTableRow) -> String {
        switch id {
        case "dateAdded":
            return row.dateAdded
        case "display":
            return row.displayTitle
        case "time":
            return row.timeRange
        case "cues":
            return row.primaryCueText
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
    func trimmedSelectedRows(
        for row: SubtitleTableTextRow,
        bodyRow: SubtitleTableRow?
    ) -> [[String]] {
        guard !columns.isEmpty else { return [] }
        var firstNonEmpty: Int?
        var lastNonEmpty: Int?
        var primaryCells: [String] = []
        primaryCells.reserveCapacity(columns.count)
        var extraCueColumn: (index: Int, extras: [String])?

        for (columnIndex, column) in columns.enumerated() {
            let segments: [String]
            switch row {
            case .header:
                segments = [column.title]
            case .body:
                guard let bodyRow else { return [] }
                segments = column.id == "cues"
                    ? [bodyRow.primaryCueText] + (showsCueGroup ? bodyRow.additionalCueTexts : [])
                    : [column.text(for: bodyRow)]
            }
            let selected = selectedSegments(segments, row: row, columnIndex: columnIndex)
            if !selected.primary.isEmpty || !selected.extras.isEmpty {
                firstNonEmpty = firstNonEmpty ?? columnIndex
                lastNonEmpty = columnIndex
            }
            if !selected.extras.isEmpty {
                extraCueColumn = (columnIndex, selected.extras)
            }
            primaryCells.append(selected.primary)
        }

        guard let firstNonEmpty, let lastNonEmpty else { return [] }
        let primarySlice = Array(primaryCells[firstNonEmpty...lastNonEmpty])
        var rows: [[String]] = primarySlice.contains { !$0.isEmpty } ? [primarySlice] : []
        if let extraCueColumn {
            for extra in extraCueColumn.extras {
                var cells = Array(repeating: "", count: primarySlice.count)
                cells[extraCueColumn.index - firstNonEmpty] = extra
                rows.append(cells)
            }
        }
        return rows
    }

    func hasCopyableText(rowProvider: (Int) -> SubtitleTableRow?) -> Bool {
        guard !columns.isEmpty else { return false }
        if includesHeader, !trimmedSelectedRows(for: .header, bodyRow: nil).isEmpty {
            return true
        }
        guard !bodyRowRange.isEmpty, let range = selection.orderedRange else { return false }
        for rowIndex in bodyRowRange {
            if let row = rowProvider(rowIndex) {
                if !trimmedSelectedRows(for: .body(rowIndex), bodyRow: row).isEmpty {
                    return true
                }
            } else if SubtitleTableTextPosition(row: .body(rowIndex), columnIndex: 0, utf16Offset: 0) < range.end {
                return true
            }
        }
        return false
    }

    private func selectedSegments(
        _ segments: [String],
        row: SubtitleTableTextRow,
        columnIndex: Int
    ) -> (primary: String, extras: [String]) {
        let lengths = segments.map { ($0 as NSString).length }
        let totalLength = lengths.reduce(0, +) + max(0, segments.count - 1)
        switch selection.cellSelection(row: row, columnIndex: columnIndex, utf16Length: totalLength) {
        case .none:
            return ("", [])
        case .full:
            return (segments[0], segments.dropFirst().filter { !$0.isEmpty })
        case .range(let range):
            var primary = ""
            var extras: [String] = []
            var offset = 0
            for (index, segment) in segments.enumerated() {
                let length = lengths[index]
                let intersection = NSIntersectionRange(range, NSRange(location: offset, length: length))
                if intersection.length > 0 {
                    let selected = Self.selectedText(
                        segment,
                        range: NSRange(location: intersection.location - offset, length: intersection.length)
                    )
                    if index == 0 {
                        primary = selected
                    } else if !selected.isEmpty {
                        extras.append(selected)
                    }
                }
                offset += length + 1
            }
            return (primary, extras)
        }
    }

    private static func selectedText(_ text: String, range: NSRange) -> String {
        let source = text as NSString
        let safeRange = NSIntersectionRange(range, NSRange(location: 0, length: source.length))
        guard safeRange.length > 0 else { return "" }
        return source.substring(with: source.rangeOfComposedCharacterSequences(for: safeRange))
    }
}

struct SubtitleTableTextCopyBuilder {
    private let request: SubtitleTableTextCopyRequest
    private var representationBuilder = SubtitleTableClipboard.RepresentationBuilder()
    private var appendedRowCount = 0
    private var singleCellPlainText: String?

    init(request: SubtitleTableTextCopyRequest) {
        self.request = request
        if request.includesHeader {
            for cells in request.trimmedSelectedRows(for: .header, bodyRow: nil) {
                appendTrimmedRow(cells: cells, isHeader: true)
            }
        }
    }

    mutating func append(rows: [SubtitleTableRow], startingAt startingRow: Int) {
        guard !request.columns.isEmpty else { return }
        for (offset, row) in rows.enumerated() {
            let rowIndex = startingRow + offset
            guard request.bodyRowRange.contains(rowIndex) else { continue }
            for cells in request.trimmedSelectedRows(for: .body(rowIndex), bodyRow: row) {
                appendTrimmedRow(cells: cells)
            }
        }
    }

    private mutating func appendTrimmedRow(cells: [String], isHeader: Bool = false) {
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
        private var htmlHeaderRows = ""
        private var htmlBodyRows = ""
        private var hasRows = false

        mutating func append(cells: [String], numericColumnIndex: Int? = nil, isHeader: Bool = false) {
            guard !cells.isEmpty else { return }
            let normalizedCells = cells.map(SubtitleTableClipboard.normalizedCell)
            if hasRows {
                tabularText.append("\n")
            }
            tabularText.append(
                normalizedCells.map(SubtitleTableClipboard.tsvCell).joined(separator: "\t")
            )

            let htmlCells = normalizedCells.enumerated().map { index, value in
                let escaped = SubtitleTableClipboard.htmlCell(
                    value,
                    lineBreak: "<br style=\"mso-data-placement:same-cell;\">"
                )
                if value.isEmpty || index == numericColumnIndex {
                    return "<td>\(escaped)</td>"
                }
                return "<td style=\"mso-number-format:'\\@';white-space:pre-wrap\">\(escaped)</td>"
            }
            let rowHTML = "<tr>\(htmlCells.joined())</tr>"
            if isHeader {
                htmlHeaderRows.append(rowHTML)
            } else {
                htmlBodyRows.append(rowHTML)
            }
            hasRows = true
        }

        var representations: Representations {
            guard !tabularText.isEmpty else {
                return Representations(plainText: "", tabularText: nil, html: nil)
            }
            let tableContent: String
            if htmlHeaderRows.isEmpty {
                tableContent = htmlBodyRows
            } else if htmlBodyRows.isEmpty {
                tableContent = "<thead>\(htmlHeaderRows)</thead>"
            } else {
                tableContent = "<thead>\(htmlHeaderRows)</thead><tbody>\(htmlBodyRows)</tbody>"
            }
            let html = "<html><head><meta charset=\"utf-8\"></head><body><table>\(tableContent)</table></body></html>"
            return Representations(
                plainText: tabularText,
                tabularText: tabularText,
                html: html
            )
        }
    }

    static func columns(from visibleColumns: [WorkbenchTableColumn]) -> [SubtitleTableClipboardColumn] {
        visibleColumns.compactMap(SubtitleTableClipboardColumn.make)
    }

    static func representations(
        rows: [SubtitleTableRow],
        columns: [SubtitleTableClipboardColumn],
        showsCueGroup: Bool = false
    ) -> Representations {
        guard !columns.isEmpty else {
            return Representations(plainText: "", tabularText: nil, html: nil)
        }
        let rowNumberColumnIndex = columns.firstIndex { $0.id == "rowNumber" }
        let cueColumnIndex = showsCueGroup ? columns.firstIndex { $0.id == "cues" } : nil
        var builder = RepresentationBuilder()
        builder.append(cells: columns.map(\.title), isHeader: true)
        for (offset, row) in rows.enumerated() {
            let rowNumber = offset + 1
            builder.append(cells: columns.map { $0.value(row, rowNumber) }, numericColumnIndex: rowNumberColumnIndex)
            if let cueColumnIndex {
                for cueText in row.additionalCueTexts {
                    var cells = Array(repeating: "", count: columns.count)
                    cells[cueColumnIndex] = cueText
                    builder.append(cells: cells)
                }
            }
        }
        return builder.representations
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
    static func copyDeepLinks(
        rows: [SubtitleTableRow],
        showsCueGroup: Bool = false,
        to pasteboard: NSPasteboard = .general
    ) -> Bool {
        var cues: [(cueText: String, cueID: Int64)] = []
        cues.reserveCapacity(rows.count)
        for row in rows {
            guard let cueID = row.primaryCueID else { return false }
            cues.append((row.primaryCueText, cueID))
            if showsCueGroup {
                cues.append(contentsOf: row.additionalCueDeepLinkInputs)
            }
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

    private static func htmlCell(_ value: String, lineBreak: String = "<br>") -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
            .replacingOccurrences(of: "\t", with: "&#9;")
            .replacingOccurrences(of: "\n", with: lineBreak)
    }
}
