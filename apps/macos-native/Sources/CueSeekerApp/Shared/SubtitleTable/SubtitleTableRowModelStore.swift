import Combine
import Foundation
import SwiftUI
import CueSeekerCore

private final class SubtitleTableBoundedRowCache: @unchecked Sendable {
    private let lock = NSLock()
    private let capacity = 256
    private var cachedVersion: Int?
    private var entries: [Int: SubtitleTableRow] = [:]
    private var ring: [Int] = []
    private var cursor = 0

    func get(index: Int, version: Int) -> SubtitleTableRow? {
        lock.lock()
        defer { lock.unlock() }
        guard cachedVersion == version else { return nil }
        return entries[index]
    }

    func set(_ row: SubtitleTableRow, index: Int, version: Int) {
        lock.lock()
        defer { lock.unlock() }
        if cachedVersion != version {
            cachedVersion = version
            entries.removeAll(keepingCapacity: true)
            ring.removeAll(keepingCapacity: true)
            cursor = 0
        }
        if entries[index] != nil {
            entries[index] = row
            return
        }
        if ring.count < capacity {
            ring.append(index)
        } else {
            let evicted = ring[cursor]
            entries.removeValue(forKey: evicted)
            ring[cursor] = index
            cursor = (cursor + 1) % capacity
        }
        entries[index] = row
    }
}

struct TableSandboxRowsSnapshot {
    fileprivate var searchCueIDs: [Int64] = []
    fileprivate var searchCueIndexByEntryID: [Int: Int] = [:]
    fileprivate var searchRankByCueID: [Int64: Int] = [:]
    fileprivate var searchCueContentProvider: ((Int64) -> CueContent?)?
    fileprivate var searchSourceRevision: UInt64?
    var resolvedExcerptsByID: [Int64: Excerpt] = [:]
    fileprivate var excerptRelations: [ExcerptRelation] = []
    fileprivate var excerptRelationIndexByEntryID: [Int: Int] = [:]
    fileprivate var cueContentProvider: ((Int64) -> CueContent?)?
    fileprivate var cueContentRevision: UInt64 = 0
    var version = 0
    var update = TableSandboxRowsUpdate.none
    var totalRowCount = 0
    /// Rows whose Cue is unavailable. They stay in the table but cannot be
    /// selected.
    let unavailableRows: Set<Int>
    let selectableRowCount: Int
    let hasSelectableRows: Bool
    private let displayIndexByRowIndex: [Int: Int]
    private let rowCache = SubtitleTableBoundedRowCache()

    init(
        searchCueIDs: [Int64] = [],
        searchRankByCueID: [Int64: Int] = [:],
        searchCueContentProvider: ((Int64) -> CueContent?)? = nil,
        searchSourceRevision: UInt64? = nil,
        resolvedExcerptsByID: [Int64: Excerpt] = [:],
        excerptRelations: [ExcerptRelation] = [],
        cueContentProvider: ((Int64) -> CueContent?)? = nil,
        cueContentRevision: UInt64 = 0,
        version: Int = 0,
        update: TableSandboxRowsUpdate = .none,
        totalRowCount: Int = 0
    ) {
        self.searchCueIDs = searchCueIDs
        self.searchCueIndexByEntryID = searchRankByCueID.isEmpty
            ? Dictionary(
                uniqueKeysWithValues: searchCueIDs.enumerated().map { index, cueID in
                    (Int(cueID), index)
                }
            )
            : [:]
        self.searchRankByCueID = searchRankByCueID
        self.searchCueContentProvider = searchCueContentProvider
        self.searchSourceRevision = searchSourceRevision
        self.resolvedExcerptsByID = resolvedExcerptsByID
        self.excerptRelations = excerptRelations
        var relationIndexByEntryID: [Int: Int] = [:]
        var computedUnavailableRows = Set<Int>()
        if !excerptRelations.isEmpty {
            relationIndexByEntryID.reserveCapacity(excerptRelations.count)
            let checkUnavailable = !resolvedExcerptsByID.isEmpty
            for index in excerptRelations.indices {
                let relationID = excerptRelations[index].id
                relationIndexByEntryID[Int(relationID)] = index
                if checkUnavailable, resolvedExcerptsByID[relationID]?.unavailableReason != nil {
                    computedUnavailableRows.insert(index)
                }
            }
        }
        self.excerptRelationIndexByEntryID = relationIndexByEntryID
        self.cueContentProvider = cueContentProvider
        self.cueContentRevision = cueContentRevision
        self.version = version
        self.update = update
        self.totalRowCount = totalRowCount
        unavailableRows = computedUnavailableRows
        let rowCount = !excerptRelations.isEmpty ? excerptRelations.count : searchCueIDs.count
        let safeTotalRowCount = max(0, totalRowCount)
        let computedSelectableRowCount: Int
        if computedUnavailableRows.isEmpty {
            computedSelectableRowCount = safeTotalRowCount
            displayIndexByRowIndex = [:]
        } else {
            let unavailableWithinTotal = safeTotalRowCount == rowCount
                ? computedUnavailableRows.count
                : computedUnavailableRows.reduce(0) { count, row in
                    row >= 0 && row < safeTotalRowCount ? count + 1 : count
                }
            computedSelectableRowCount = max(0, safeTotalRowCount - unavailableWithinTotal)
            var mapping: [Int: Int] = [:]
            mapping.reserveCapacity(max(0, rowCount - computedUnavailableRows.count))
            var nextDisplayIndex = 1
            for rowIndex in 0..<rowCount where !computedUnavailableRows.contains(rowIndex) {
                mapping[rowIndex] = nextDisplayIndex
                nextDisplayIndex += 1
            }
            displayIndexByRowIndex = mapping
        }
        selectableRowCount = computedSelectableRowCount
        hasSelectableRows = computedSelectableRowCount > 0
    }

    var loadedReferenceCount: Int {
        if !excerptRelations.isEmpty { return excerptRelations.count }
        return searchCueIDs.count
    }

    var orderedEntryIDs: [Int] {
        if !excerptRelations.isEmpty {
            return excerptRelations.map { Int($0.id) }
        }
        return searchCueIDs.map(Int.init)
    }

    func displayIndex(forRow index: Int) -> Int? {
        guard index >= 0, index < loadedReferenceCount, !unavailableRows.contains(index) else {
            return nil
        }
        if unavailableRows.isEmpty {
            return index + 1
        }
        return displayIndexByRowIndex[index]
    }

    func row(at index: Int) -> SubtitleTableRow? {
        guard index >= 0 else { return nil }
        if let cached = rowCache.get(index: index, version: version) {
            return cached
        }
        if excerptRelations.indices.contains(index) {
            let relation = excerptRelations[index]
            let resolvedExcerpt = resolvedExcerptsByID[relation.id]
            if let cueContent = cueContentProvider?(relation.cueID) {
                var row = tableSandboxExcerptRow(
                    relation: relation,
                    cueContent: cueContent,
                    resolvedExcerpt: resolvedExcerpt
                )
                row.displayIndex = displayIndex(forRow: index)
                rowCache.set(row, index: index, version: version)
                return row
            }
            guard let resolvedExcerpt else {
                return nil
            }
            var row = tableSandboxUnavailableExcerptRow(
                relation: relation,
                excerpt: resolvedExcerpt
            )
            row.displayIndex = nil
            rowCache.set(row, index: index, version: version)
            return row
        }
        if searchCueIDs.indices.contains(index) {
            let cueID = searchCueIDs[index]
            guard let content = searchCueContentProvider?(cueID) else {
                return nil
            }
            var row = tableSandboxSearchRow(
                for: SubtitleSearchResult(
                    cueContent: content,
                    searchRank: searchRankByCueID[cueID] ?? index
                )
            )
            row.displayIndex = displayIndex(forRow: index)
            rowCache.set(row, index: index, version: version)
            return row
        }
        return nil
    }

    func rowIndex(entryID: Int) -> Int? {
        if let index = excerptRelationIndexByEntryID[entryID] {
            return index
        }
        let cueID = Int64(entryID)
        if let rank = searchRankByCueID[cueID],
           searchCueIDs.indices.contains(rank),
           searchCueIDs[rank] == cueID {
            return rank
        }
        if let index = searchCueIndexByEntryID[entryID] {
            return index
        }
        if !searchCueIDs.isEmpty, let index = searchCueIDs.firstIndex(of: cueID) {
            return index
        }
        return nil
    }

    func searchResult(entryID: Int) -> SubtitleSearchResult? {
        let cueID = Int64(entryID)
        guard searchRankByCueID[cueID] != nil || searchCueIndexByEntryID[entryID] != nil,
              let content = searchCueContentProvider?(cueID)
        else {
            return nil
        }
        return SubtitleSearchResult(
            cueContent: content,
            searchRank: searchRankByCueID[cueID] ?? searchCueIndexByEntryID[entryID] ?? 0
        )
    }

    func excerpt(entryID: Int) -> Excerpt? {
        if let excerpt = resolvedExcerptsByID[Int64(entryID)] {
            return excerpt
        }
        guard let index = excerptRelationIndexByEntryID[entryID],
              let cueContentProvider
        else {
            return nil
        }
        let relation = excerptRelations[index]
        guard let cueContent = cueContentProvider(relation.cueID) else {
            return nil
        }
        return Excerpt(relation: relation, cueContent: cueContent)
    }

    func excerptCuePresentation(entryID: Int) -> ExcerptCuePresentation? {
        guard let index = excerptRelationIndexByEntryID[entryID] else {
            return nil
        }
        let relation = excerptRelations[index]
        if let cueContent = cueContentProvider?(relation.cueID) {
            return ExcerptCuePresentation(cueContent: cueContent)
        }
        guard let excerpt = resolvedExcerptsByID[Int64(entryID)] else {
            return nil
        }
        let groupTexts = tableSandboxCueGroupSnapshotTexts(excerpt.cueGroupContent)
        return ExcerptCuePresentation(
            cueID: relation.cueID,
            cueGroupID: nil,
            primaryGroupIndex: groupTexts.firstIndex(of: excerpt.content),
            cueGroupTexts: groupTexts.isEmpty ? [excerpt.content] : groupTexts,
            languages: [.unknown]
        )
    }
}

@MainActor
final class TableSandboxRowModelStore: ObservableObject {
    @Published private(set) var snapshot = TableSandboxRowsSnapshot()

    private var observedCueContentRevision: UInt64 = 0
    private var referencedCueContentRevision: UInt64 = 0

    func refreshReferencedCueContent(_ change: CueContentStoreChange) {
        guard change.revision > observedCueContentRevision else {
            return
        }
        observedCueContentRevision = change.revision
        let affectsSearch = snapshot.searchCueIDs.contains {
            change.cueIDs.contains($0)
        }
        let affectsExcerpt = snapshot.excerptRelations.contains {
            change.cueIDs.contains($0.cueID)
        }
        guard affectsSearch || affectsExcerpt else {
            return
        }

        referencedCueContentRevision &+= 1
        var nextSnapshot = snapshot
        if affectsExcerpt, let cueContentProvider = nextSnapshot.cueContentProvider {
            for relation in nextSnapshot.excerptRelations where change.cueIDs.contains(relation.cueID) {
                if let content = cueContentProvider(relation.cueID) {
                    nextSnapshot.resolvedExcerptsByID[relation.id] = Excerpt(
                        relation: relation,
                        cueContent: content
                    )
                }
            }
        }
        nextSnapshot.cueContentRevision = referencedCueContentRevision
        nextSnapshot.version += 1
        nextSnapshot.update = .reload
        snapshot = nextSnapshot
    }

    func updateResidentSearchResults(
        _ results: [SubtitleSearchResult],
        cueContentProvider: @escaping (Int64) -> CueContent?,
        cueContentRevision: UInt64 = 0
    ) {
        let cueIDs = results.map(\.entryID)
        let ranks = Dictionary(uniqueKeysWithValues: results.map {
            ($0.entryID, $0.searchRank)
        })
        updateResidentSearchReferences(
            cueIDs: cueIDs,
            ranksByCueID: ranks,
            cueContentProvider: cueContentProvider,
            cueContentRevision: cueContentRevision
        )
    }

    func updateResidentSearchReferences(
        cueIDs: [Int64],
        ranksByCueID ranks: [Int64: Int],
        cueContentProvider: @escaping (Int64) -> CueContent?,
        cueContentRevision: UInt64,
        sourceRevision: UInt64? = nil
    ) {
        acknowledgeCueContentRevision(cueContentRevision)
        if let sourceRevision,
           snapshot.searchSourceRevision == sourceRevision,
           snapshot.cueContentRevision == referencedCueContentRevision,
           snapshot.excerptRelations.isEmpty {
            return
        }
        let update: TableSandboxRowsUpdate
        let oldCount = snapshot.searchCueIDs.count
        if snapshot.loadedReferenceCount == 0, !cueIDs.isEmpty {
            update = .append(0..<cueIDs.count)
        } else if snapshot.excerptRelations.isEmpty,
                  snapshot.cueContentRevision == referencedCueContentRevision,
                  oldCount > 0,
                  oldCount < cueIDs.count,
                  cueIDs.starts(with: snapshot.searchCueIDs),
                  snapshot.searchCueIDs.allSatisfy({ snapshot.searchRankByCueID[$0] == ranks[$0] }) {
            update = .append(oldCount..<cueIDs.count)
        } else if snapshot.searchCueIDs == cueIDs,
                  snapshot.excerptRelations.isEmpty,
                  snapshot.searchRankByCueID == ranks,
                  snapshot.cueContentRevision == referencedCueContentRevision {
            return
        } else {
            update = .reload
        }
        snapshot = TableSandboxRowsSnapshot(
            searchCueIDs: cueIDs,
            searchRankByCueID: ranks,
            searchCueContentProvider: cueContentProvider,
            searchSourceRevision: sourceRevision,
            cueContentRevision: referencedCueContentRevision,
            version: snapshot.version + 1,
            update: update,
            totalRowCount: cueIDs.count
        )
    }

    func updateResidentExcerptRelations(
        _ relations: [ExcerptRelation],
        resolvedExcerptsByID: [Int64: Excerpt] = [:],
        cueContentProvider: @escaping (Int64) -> CueContent?,
        cueContentRevision: UInt64 = 0
    ) {
        acknowledgeCueContentRevision(cueContentRevision)
        let relationsChanged = relations != snapshot.excerptRelations
        let cueContentChanged = snapshot.cueContentRevision != referencedCueContentRevision
        if !relationsChanged, !cueContentChanged {
            guard resolvedExcerptsByID != snapshot.resolvedExcerptsByID
                    || snapshot.totalRowCount != relations.count
            else {
                return
            }
        }

        let update: TableSandboxRowsUpdate = if snapshot.totalRowCount == 0,
                                                !relations.isEmpty {
            .append(0..<relations.count)
        } else {
            .reload
        }
        snapshot = TableSandboxRowsSnapshot(
            resolvedExcerptsByID: resolvedExcerptsByID,
            excerptRelations: relations,
            cueContentProvider: cueContentProvider,
            cueContentRevision: referencedCueContentRevision,
            version: snapshot.version + 1,
            update: update,
            totalRowCount: relations.count
        )
    }

    func removeResidentExcerpts(ids: Set<Int64>) {
        guard !ids.isEmpty,
              snapshot.excerptRelations.contains(where: { ids.contains($0.id) })
        else {
            return
        }
        let relations = snapshot.excerptRelations.filter { !ids.contains($0.id) }
        var remainingExcerpts = snapshot.resolvedExcerptsByID
        for id in ids {
            remainingExcerpts.removeValue(forKey: id)
        }
        snapshot = TableSandboxRowsSnapshot(
            resolvedExcerptsByID: remainingExcerpts,
            excerptRelations: relations,
            cueContentProvider: snapshot.cueContentProvider,
            cueContentRevision: snapshot.cueContentRevision,
            version: snapshot.version + 1,
            update: .reload,
            totalRowCount: relations.count
        )
    }

    private func acknowledgeCueContentRevision(_ revision: UInt64) {
        guard revision > observedCueContentRevision else {
            return
        }
        observedCueContentRevision = revision
        referencedCueContentRevision &+= 1
    }
}

struct TableSandboxRowsObserver<Content: View>: View {
    @ObservedObject var rowStore: TableSandboxRowModelStore
    @ViewBuilder let content: (TableSandboxRowsSnapshot) -> Content

    var body: some View {
        content(rowStore.snapshot)
    }
}

func tableSandboxSearchRow(for result: SubtitleSearchResult) -> SubtitleTableRow {
    let displayTitle = result.displayTitle
    return SubtitleTableRow(
        id: Int(result.entryID),
        primaryCueID: result.entryID,
        subtitlePath: result.subtitlePath,
        displayTitle: displayTitle,
        startTime: tableSandboxCueTimeText(milliseconds: result.startMilliseconds),
        endTime: tableSandboxCueTimeText(milliseconds: result.endMilliseconds),
        timeRange: result.timeRange,
        primaryCueText: result.content,
        cueGroupTexts: result.cueGroupLines,
        primaryGroupIndex: result.primaryGroupIndex,
        tags: SubtitleLanguageWorkbenchTags.tags(for: result.languages)
    )
}

private func tableSandboxExcerptRow(
    relation: ExcerptRelation,
    cueContent: CueContent,
    resolvedExcerpt: Excerpt?
) -> SubtitleTableRow {
    SubtitleTableRow(
        id: Int(relation.id),
        primaryCueID: cueContent.cueID,
        subtitlePath: cueContent.subtitlePath,
        dateAdded: tableSandboxExcerptDateAddedDisplayText(for: relation.createdAt),
        displayTitle: cueContent.displayTitle,
        startTime: tableSandboxCueTimeText(milliseconds: cueContent.startMilliseconds),
        endTime: tableSandboxCueTimeText(milliseconds: cueContent.endMilliseconds),
        timeRange: cueContent.timeRange,
        primaryCueText: cueContent.content,
        cueGroupTexts: cueContent.cueGroupLines,
        primaryGroupIndex: cueContent.primaryGroupIndex,
        tags: SubtitleLanguageWorkbenchTags.tags(for: cueContent.languages),
        cueState: resolvedExcerpt.map(tableSandboxCueState(for:)) ?? .normal
    )
}

private func tableSandboxUnavailableExcerptRow(
    relation: ExcerptRelation,
    excerpt: Excerpt
) -> SubtitleTableRow {
    let cueGroupTexts = tableSandboxCueGroupSnapshotTexts(excerpt.cueGroupContent)
    return SubtitleTableRow(
        id: Int(relation.id),
        primaryCueID: relation.cueID,
        subtitlePath: excerpt.subtitlePath,
        dateAdded: tableSandboxExcerptDateAddedDisplayText(for: relation.createdAt),
        displayTitle: excerpt.displayTitle,
        startTime: tableSandboxCueTimeText(milliseconds: excerpt.startMilliseconds),
        endTime: tableSandboxCueTimeText(milliseconds: excerpt.endMilliseconds),
        timeRange: excerpt.timeRange,
        primaryCueText: excerpt.content,
        cueGroupTexts: cueGroupTexts.isEmpty ? [excerpt.content] : cueGroupTexts,
        primaryGroupIndex: cueGroupTexts.firstIndex(of: excerpt.content) ?? 0,
        cueState: tableSandboxCueState(for: excerpt)
    )
}

private func tableSandboxCueState(for excerpt: Excerpt) -> SubtitleTableCueState {
    if let unavailableReason = excerpt.unavailableReason {
        return .unavailable(unavailableReason)
    }
    if let change = excerpt.contentChange {
        return .contentChanged(
            previous: change.previousContent,
            current: change.currentContent
        )
    }
    return .normal
}

private func tableSandboxCueGroupSnapshotTexts(_ content: String) -> [String] {
    let separator = Excerpt.cueGroupContentSeparator
    guard content.contains(separator) else {
        return content.isEmpty ? [] : [content]
    }
    return content
        .components(separatedBy: separator)
        .filter { !$0.isEmpty }
}

private enum SharedExcerptDateFormatters {
    static let lock = NSLock()
    nonisolated(unsafe) static let iso8601 = ISO8601DateFormatter()
    static let dateTime = makeDisplayFormatter(dateFormat: "yyyy-MM-dd HH:mm:ss")
    static let dateOnly = makeDisplayFormatter(dateFormat: "yyyy-MM-dd")

    private static func makeDisplayFormatter(dateFormat: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = dateFormat
        return formatter
    }

    static func format(
        date: Date,
        formatter: DateFormatter,
        timeZone: TimeZone
    ) -> String {
        lock.lock()
        defer { lock.unlock() }
        return formatLocked(date: date, formatter: formatter, timeZone: timeZone)
    }

    static func formatISO8601(
        _ value: String,
        formatter: DateFormatter,
        timeZone: TimeZone
    ) -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard let date = iso8601.date(from: value) else {
            return nil
        }
        return formatLocked(date: date, formatter: formatter, timeZone: timeZone)
    }

    private static func formatLocked(
        date: Date,
        formatter: DateFormatter,
        timeZone: TimeZone
    ) -> String {
        if formatter.timeZone != timeZone {
            formatter.timeZone = timeZone
        }
        return formatter.string(from: date)
    }
}

func tableSandboxExcerptDateAddedDisplayText(
    for value: String,
    timeZone: TimeZone = .current
) -> String {
    SharedExcerptDateFormatters.formatISO8601(
        value,
        formatter: SharedExcerptDateFormatters.dateTime,
        timeZone: timeZone
    ) ?? value
}

/// The one date shape the App shows a reader. The Excerpt table's Date Added
/// column and the Task panel's history both read it, so they cannot drift.
func tableSandboxExcerptDateAddedDisplayText(
    for date: Date,
    timeZone: TimeZone = .current
) -> String {
    SharedExcerptDateFormatters.format(
        date: date,
        formatter: SharedExcerptDateFormatters.dateTime,
        timeZone: timeZone
    )
}

func tableSandboxExcerptDateOnlyDisplayText(
    for value: String,
    timeZone: TimeZone = .current
) -> String? {
    SharedExcerptDateFormatters.formatISO8601(
        value,
        formatter: SharedExcerptDateFormatters.dateOnly,
        timeZone: timeZone
    )
}

func tableSandboxCueTimeText(milliseconds: Int) -> String {
    let totalSeconds = max(0, milliseconds) / 1_000
    let hours = totalSeconds / 3_600
    let minutes = (totalSeconds % 3_600) / 60
    let seconds = totalSeconds % 60

    if hours > 0 {
        return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
    }
    return String(format: "%02d:%02d", minutes, seconds)
}
