import Foundation

public enum ExcerptListIdentity {
    public static let defaultListID: Int64 = 1
}

public enum ExcerptListValidationError: Error, Equatable, Sendable {
    case emptyName
    case nameTooLong(maximumCharacters: Int, currentCharacters: Int)
    case descriptionTooLong(maximumCharacters: Int, currentCharacters: Int)
    case duplicateName
}

public enum ExcerptListMutationError: Error, Equatable, Sendable {
    case listNotFound
}

public struct ExcerptListValidation: Equatable, Sendable {
    public let nameError: ExcerptListValidationError?
    public let descriptionError: ExcerptListValidationError?

    public var isValid: Bool {
        nameError == nil && descriptionError == nil
    }

    public init(
        nameError: ExcerptListValidationError?,
        descriptionError: ExcerptListValidationError?
    ) {
        self.nameError = nameError
        self.descriptionError = descriptionError
    }
}

public enum ExcerptTimestamp {
    public static func format(_ date: Date) -> String {
        RecentTimeSection.formatFractionalTimestamp(date)
    }

    public static func compareAscending(_ lhs: String, _ rhs: String) -> ComparisonResult {
        MediaSorting.compareParsedTimestampsAscending(
            lhsText: lhs,
            lhsDate: lhs.isEmpty ? nil : RecentTimeSection.parseTimestamp(lhs),
            rhsText: rhs,
            rhsDate: rhs.isEmpty ? nil : RecentTimeSection.parseTimestamp(rhs)
        )
    }

    public static func later(_ lhs: String, _ rhs: String) -> String {
        compareAscending(lhs, rhs) == .orderedDescending ? lhs : rhs
    }

    /// Produces a UTC ISO8601 fractional-second timestamp strictly greater
    /// than `ceiling` in both chronological `Date` order and SQLite `TEXT`
    /// comparison order (accounting for legacy second-precision `...Z` rows
    /// where ASCII `'.'` < `'Z'`).
    public static func nextMonotonic(
        base: Date = Date(),
        strictlyAfter ceiling: String? = nil
    ) -> String {
        var candidateDate = base
        let ceilingDate = ceiling.flatMap(RecentTimeSection.parseTimestamp)
        if let ceilingDate, candidateDate <= ceilingDate {
            candidateDate = ceilingDate.addingTimeInterval(0.001)
        }
        var candidateText = format(candidateDate)
        if let ceiling, !ceiling.isEmpty, let ceilingDate {
            var attempts = 0
            while candidateText <= ceiling, attempts < 4 {
                attempts += 1
                if !ceiling.contains(".") {
                    let baseSeconds = max(
                        candidateDate.timeIntervalSince1970,
                        ceilingDate.timeIntervalSince1970
                    )
                    candidateDate = Date(timeIntervalSince1970: floor(baseSeconds) + 1.0)
                } else {
                    candidateDate = candidateDate.addingTimeInterval(0.001)
                }
                candidateText = format(candidateDate)
            }
        }
        return candidateText
    }
}

public struct ExcerptList: Equatable, Sendable, Identifiable {
    public let id: Int64
    public let name: String
    public let description: String
    public let coverPath: String?
    public let createdAt: String
    public let editedAt: String
    public let recentCueID: Int64?
    public let recentSortOrder: String?
    public let recentPlayedAt: String?

    public init(
        id: Int64,
        name: String,
        description: String,
        coverPath: String?,
        createdAt: String,
        editedAt: String? = nil,
        recentCueID: Int64? = nil,
        recentSortOrder: String? = nil,
        recentPlayedAt: String? = nil
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.coverPath = coverPath
        self.createdAt = createdAt
        self.editedAt = (editedAt?.isEmpty == false) ? editedAt! : createdAt
        self.recentCueID = recentCueID
        self.recentSortOrder = recentSortOrder
        self.recentPlayedAt = recentPlayedAt
    }

    public func clearingRecentCue() -> ExcerptList {
        ExcerptList(
            id: id,
            name: name,
            description: description,
            coverPath: coverPath,
            createdAt: createdAt,
            editedAt: editedAt,
            recentCueID: nil,
            recentSortOrder: recentSortOrder,
            recentPlayedAt: recentPlayedAt
        )
    }

    public func updatingEditedAt(_ editedAt: String) -> ExcerptList {
        ExcerptList(
            id: id,
            name: name,
            description: description,
            coverPath: coverPath,
            createdAt: createdAt,
            editedAt: editedAt,
            recentCueID: recentCueID,
            recentSortOrder: recentSortOrder,
            recentPlayedAt: recentPlayedAt
        )
    }

    public static func ordersBeforeInRecentSummaries(_ lhs: ExcerptList, _ rhs: ExcerptList) -> Bool {
        switch (lhs.recentPlayedAt, rhs.recentPlayedAt) {
        case (.some(let lhsPlayedAt), .some(let rhsPlayedAt)):
            let cmp = ExcerptTimestamp.compareAscending(lhsPlayedAt, rhsPlayedAt)
            if cmp != .orderedSame {
                return cmp == .orderedDescending
            }
            return lhs.id > rhs.id
        case (.some, .none):
            return true
        case (.none, .some):
            return false
        case (.none, .none):
            let cmp = ExcerptTimestamp.compareAscending(lhs.editedAt, rhs.editedAt)
            if cmp != .orderedSame {
                return cmp == .orderedDescending
            }
            return lhs.id > rhs.id
        }
    }
}

public enum ExcerptOverviewSortOrder: String, CaseIterable, Identifiable, Sendable {
    case latestEdited = "latest_edited"
    case oldestEdited = "oldest_edited"
    case latestCreated = "latest_created"
    case oldestCreated = "oldest_created"

    public var id: String { rawValue }
}

public struct ExcerptListSummary: Equatable, Sendable, Identifiable {
    public let list: ExcerptList
    public let cueCount: Int
    public let validCueIDs: Set<Int64>
    public let resumeExcerpt: Excerpt?
    public let resumePosition: Int?

    public var id: Int64 {
        list.id
    }

    public var canResumePlayback: Bool {
        guard cueCount > 0,
              let recentPlayedAt = list.recentPlayedAt,
              !recentPlayedAt.isEmpty,
              let recentCueID = list.recentCueID
        else {
            return false
        }
        return resumeExcerpt != nil || validCueIDs.contains(recentCueID)
    }

    public init(
        list: ExcerptList,
        cueCount: Int,
        validCueIDs: Set<Int64> = [],
        resumeExcerpt: Excerpt? = nil,
        resumePosition: Int? = nil
    ) {
        self.list = list
        self.cueCount = cueCount
        self.validCueIDs = validCueIDs
        self.resumeExcerpt = resumeExcerpt
        self.resumePosition = resumePosition
    }
}

extension Array where Element == ExcerptListSummary {
    public func sorted(by order: ExcerptOverviewSortOrder) -> [ExcerptListSummary] {
        let usesEditedAt = order == .latestEdited || order == .oldestEdited
        let isDescending = order == .latestEdited || order == .latestCreated
        return map { summary in
            let text = usesEditedAt ? summary.list.editedAt : summary.list.createdAt
            return (
                summary: summary,
                text: text,
                date: text.isEmpty ? nil : RecentTimeSection.parseTimestamp(text)
            )
        }
        .sorted { lhs, rhs in
            let comparison = MediaSorting.compareParsedTimestampsAscending(
                lhsText: lhs.text,
                lhsDate: lhs.date,
                rhsText: rhs.text,
                rhsDate: rhs.date
            )
            if comparison != .orderedSame {
                return isDescending ? comparison == .orderedDescending : comparison == .orderedAscending
            }
            return isDescending ? lhs.summary.id > rhs.summary.id : lhs.summary.id < rhs.summary.id
        }
        .map(\.summary)
    }

    public func filteredAndSorted(
        matching searchQuery: String,
        by order: ExcerptOverviewSortOrder
    ) -> [ExcerptListSummary] {
        filter { OverviewNameSearchMatcher.matches($0.list.name, query: searchQuery) }
            .sorted(by: order)
    }
}

public struct ExcerptListOverview: Equatable, Sendable {
    public let lists: [ExcerptListSummary]
    public let uniqueCueCount: Int

    public init(lists: [ExcerptListSummary], uniqueCueCount: Int) {
        self.lists = lists
        self.uniqueCueCount = uniqueCueCount
    }

    public func filteredAndSortedLists(
        matching searchQuery: String,
        by order: ExcerptOverviewSortOrder
    ) -> [ExcerptListSummary] {
        lists.filteredAndSorted(matching: searchQuery, by: order)
    }

    public func uniqueCueCount(for filteredLists: [ExcerptListSummary]) -> Int {
        guard !filteredLists.isEmpty else {
            return 0
        }
        if filteredLists.count == lists.count,
           filteredLists.allSatisfy({ $0.validCueIDs.isEmpty }) {
            return uniqueCueCount
        }
        var unionCueIDs = Set<Int64>()
        var untrackedCount = 0
        for summary in filteredLists {
            unionCueIDs.formUnion(summary.validCueIDs)
            untrackedCount += max(0, summary.cueCount - summary.validCueIDs.count)
        }
        return unionCueIDs.count + untrackedCount
    }
}

public struct ExcerptRelation: Equatable, Sendable, Identifiable {
    public let id: Int64
    public let listID: Int64
    public let cueID: Int64
    public let createdAt: String

    public init(id: Int64, listID: Int64, cueID: Int64, createdAt: String) {
        self.id = id
        self.listID = listID
        self.cueID = cueID
        self.createdAt = createdAt
    }
}

public struct ExcerptResidentSnapshot: Equatable, Sendable {
    public let relations: [ExcerptRelation]
    public let latestDateAddedRelations: [ExcerptRelation]
    public let mostCharactersRelations: [ExcerptRelation]
    public let fewestCharactersRelations: [ExcerptRelation]
    public let resolvedExcerpts: [Excerpt]
    public let cueContents: [CueContent]
    public let facetSnapshot: CueFacetSnapshot

    public init(
        relations: [ExcerptRelation],
        latestDateAddedRelations: [ExcerptRelation]? = nil,
        mostCharactersRelations: [ExcerptRelation]? = nil,
        fewestCharactersRelations: [ExcerptRelation]? = nil,
        resolvedExcerpts: [Excerpt] = [],
        cueContents: [CueContent],
        facetSnapshot: CueFacetSnapshot = .empty
    ) {
        self.relations = relations
        self.latestDateAddedRelations = latestDateAddedRelations ?? Array(relations.reversed())
        if let mostCharactersRelations, let fewestCharactersRelations {
            self.mostCharactersRelations = mostCharactersRelations
            self.fewestCharactersRelations = fewestCharactersRelations
        } else {
            let widths = Self.resolvedCharacterWidths(
                relations: relations,
                resolvedExcerpts: resolvedExcerpts,
                cueContents: cueContents,
                facetSnapshot: facetSnapshot
            )
            let precomputed = Self.precomputedCharacterSortOrders(
                relations: relations,
                characterWidths: widths
            )
            self.mostCharactersRelations = mostCharactersRelations ?? precomputed.mostCharacters
            self.fewestCharactersRelations = fewestCharactersRelations ?? precomputed.fewestCharacters
        }
        self.resolvedExcerpts = resolvedExcerpts
        self.cueContents = cueContents
        self.facetSnapshot = facetSnapshot
    }

    public func relations(for sortOrder: ExcerptSortOrder) -> [ExcerptRelation] {
        switch sortOrder {
        case .earliestDateAdded:
            relations
        case .latestDateAdded:
            latestDateAddedRelations
        case .mostCharacters:
            mostCharactersRelations
        case .fewestCharacters:
            fewestCharactersRelations
        }
    }

    /// Precomputes both character-width orders from one integer index sort while
    /// preserving `earliestDateAdded` (`relations` index) order on equal widths.
    public static func precomputedCharacterSortOrders(
        relations: [ExcerptRelation],
        characterWidths: [Int]
    ) -> (mostCharacters: [ExcerptRelation], fewestCharacters: [ExcerptRelation]) {
        guard relations.count > 1, characterWidths.count == relations.count else {
            return (relations, relations)
        }
        let fewestIndices = relations.indices.sorted { lhs, rhs in
            let lhsWidth = characterWidths[lhs]
            let rhsWidth = characterWidths[rhs]
            if lhsWidth != rhsWidth {
                return lhsWidth < rhsWidth
            }
            return lhs < rhs
        }
        var mostIndices: [Int] = []
        mostIndices.reserveCapacity(fewestIndices.count)
        var groupEnd = fewestIndices.count
        while groupEnd > 0 {
            let width = characterWidths[fewestIndices[groupEnd - 1]]
            var groupStart = groupEnd - 1
            while groupStart > 0, characterWidths[fewestIndices[groupStart - 1]] == width {
                groupStart -= 1
            }
            mostIndices.append(contentsOf: fewestIndices[groupStart..<groupEnd])
            groupEnd = groupStart
        }
        return (
            mostCharacters: mostIndices.map { relations[$0] },
            fewestCharacters: fewestIndices.map { relations[$0] }
        )
    }

    private static func resolvedCharacterWidths(
        relations: [ExcerptRelation],
        resolvedExcerpts: [Excerpt],
        cueContents: [CueContent],
        facetSnapshot: CueFacetSnapshot
    ) -> [Int] {
        guard !relations.isEmpty else { return [] }
        let widthByCueID = cueContents.isEmpty
            ? [:]
            : Dictionary(uniqueKeysWithValues: cueContents.map { ($0.cueID, $0.characterWidth) })
        let widthByExcerptID = resolvedExcerpts.isEmpty
            ? [:]
            : Dictionary(uniqueKeysWithValues: resolvedExcerpts.map { ($0.id, $0.characterWidth) })
        let hasMatchingFacetWidths = facetSnapshot.characterWidths.count == relations.count
        return relations.indices.map { index in
            let relation = relations[index]
            return widthByCueID[relation.cueID]
                ?? widthByExcerptID[relation.id]
                ?? (hasMatchingFacetWidths ? facetSnapshot.characterWidths[index] : 0)
        }
    }
}

public enum ExcerptTransferError: Error, Equatable, Sendable {
    case sourceUnavailable
    case destinationUnavailable
    case destinationAlreadyContainsCue(listID: Int64)
}

public struct ExcerptBatchSaveResult: Equatable, Sendable {
    public let insertedCueIDs: [Int64]
    public let skippedDuplicateCueIDs: [Int64]

    public init(
        insertedCueIDs: [Int64],
        skippedDuplicateCueIDs: [Int64]
    ) {
        self.insertedCueIDs = insertedCueIDs
        self.skippedDuplicateCueIDs = skippedDuplicateCueIDs
    }
}

public struct ExcerptBatchTransferResult: Equatable, Sendable {
    public let transferredSourceIDs: [Int64]
    public let transferredCueIDs: [Int64]
    public let skippedDuplicateSourceIDs: [Int64]

    public init(
        transferredSourceIDs: [Int64],
        transferredCueIDs: [Int64],
        skippedDuplicateSourceIDs: [Int64]
    ) {
        self.transferredSourceIDs = transferredSourceIDs
        self.transferredCueIDs = transferredCueIDs
        self.skippedDuplicateSourceIDs = skippedDuplicateSourceIDs
    }
}

public enum ExcerptUnavailableReason: String, Equatable, Hashable, Sendable {
    case libraryUnavailable = "library_unavailable"
    case videoMissing = "video_missing"
    case subtitleMissing = "subtitle_missing"
    case cueMissing = "cue_missing"
}

public struct ExcerptCueContentChange: Equatable, Sendable {
    public let previousContent: String
    public let currentContent: String

    public init(previousContent: String, currentContent: String) {
        self.previousContent = previousContent
        self.currentContent = currentContent
    }
}

/// A resolved Excerpt value used by playback and legacy presentation call sites.
/// Persisted Excerpt state is represented by `ExcerptRelation`; every other field
/// here is resolved from the referenced current Cue.
public struct Excerpt: Equatable, Sendable, Identifiable {
    public static let cueGroupContentSeparator = "\u{001F}"

    public let id: Int64
    public let subtitleFileID: Int64?
    public let subtitlePath: String
    public let subtitleFormat: SubtitleFormat
    public let videoPath: String
    public let videoName: String
    public let displayTitle: String
    public let timeRange: String
    public let startMilliseconds: Int
    public let endMilliseconds: Int
    public let durationMilliseconds: Int
    public let characterWidth: Int
    public let cueEventIndex: Int?
    public let cueDisplayOrder: Int?
    public let content: String
    public let cueGroupContent: String
    public let isValid: Bool
    public let unavailableReason: ExcerptUnavailableReason?
    public let contentChange: ExcerptCueContentChange?
    public let createdAt: String

    public init(
        id: Int64,
        subtitleFileID: Int64? = nil,
        subtitlePath: String,
        subtitleFormat: SubtitleFormat,
        videoPath: String,
        videoName: String,
        displayTitle: String? = nil,
        timeRange: String = "",
        startMilliseconds: Int,
        endMilliseconds: Int,
        videoDuration: Double? = nil,
        durationMilliseconds: Int? = nil,
        characterWidth: Int? = nil,
        cueEventIndex: Int? = nil,
        cueDisplayOrder: Int? = nil,
        content: String,
        cueGroupContent: String? = nil,
        isValid: Bool,
        unavailableReason: ExcerptUnavailableReason? = nil,
        contentChange: ExcerptCueContentChange? = nil,
        createdAt: String
    ) {
        self.id = id
        self.subtitleFileID = subtitleFileID
        self.subtitlePath = subtitlePath
        self.subtitleFormat = subtitleFormat
        self.videoPath = videoPath
        self.videoName = videoName
        self.displayTitle = if let displayTitle, !displayTitle.isEmpty {
            displayTitle
        } else {
            videoName
        }
        self.timeRange = timeRange.isEmpty
            ? SubtitleCueTimeRangeDisplay.text(
                startMilliseconds: startMilliseconds,
                endMilliseconds: endMilliseconds,
                videoDuration: videoDuration
            )
            : timeRange
        self.startMilliseconds = startMilliseconds
        self.endMilliseconds = endMilliseconds
        self.durationMilliseconds = max(0, durationMilliseconds ?? (endMilliseconds - startMilliseconds))
        self.characterWidth = max(0, characterWidth ?? CueCharacterFacet.characterWidth(of: content))
        self.cueEventIndex = cueEventIndex
        self.cueDisplayOrder = cueDisplayOrder
        self.content = content
        self.cueGroupContent = cueGroupContent ?? content
        self.unavailableReason = unavailableReason
        self.isValid = isValid && unavailableReason == nil
        self.contentChange = contentChange
        self.createdAt = createdAt
    }

    public init(
        cueContent: CueContent,
        id: Int64? = nil,
        createdAt: String = ""
    ) {
        self.init(
            id: id ?? cueContent.cueID,
            subtitleFileID: cueContent.subtitleFileID,
            subtitlePath: cueContent.subtitlePath,
            subtitleFormat: cueContent.subtitleFormat,
            videoPath: cueContent.videoPath,
            videoName: cueContent.videoName,
            displayTitle: cueContent.displayTitle,
            timeRange: cueContent.timeRange,
            startMilliseconds: cueContent.startMilliseconds,
            endMilliseconds: cueContent.endMilliseconds,
            durationMilliseconds: cueContent.durationMilliseconds,
            characterWidth: cueContent.characterWidth,
            cueEventIndex: cueContent.cueEventIndex,
            cueDisplayOrder: cueContent.cueDisplayOrder,
            content: cueContent.content,
            cueGroupContent: cueContent.cueGroupLines.joined(
                separator: Self.cueGroupContentSeparator
            ),
            isValid: true,
            createdAt: createdAt
        )
    }

    public init(relation: ExcerptRelation, cueContent: CueContent) {
        self.init(
            cueContent: cueContent,
            id: relation.id,
            createdAt: relation.createdAt
        )
    }

    public var cueIdentity: SubtitleCueIdentity? {
        guard let cueEventIndex else {
            return nil
        }
        return SubtitleCueIdentity(
            eventIndex: cueEventIndex,
            startMilliseconds: startMilliseconds,
            endMilliseconds: endMilliseconds
        )
    }

    public var cueLines: [String] {
        content
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}

public struct ExcerptCuePresentation: Equatable, Sendable {
    public let cueID: Int64?
    public let cueGroupID: Int64?
    public let primaryGroupIndex: Int?
    public let cueGroupTexts: [String]
    public let languages: Set<SubtitleLanguageCode>

    public init(
        cueID: Int64?,
        cueGroupID: Int64?,
        primaryGroupIndex: Int?,
        cueGroupTexts: [String],
        languages: Set<SubtitleLanguageCode>
    ) {
        self.cueID = cueID
        self.cueGroupID = cueGroupID
        self.primaryGroupIndex = primaryGroupIndex
        self.cueGroupTexts = cueGroupTexts
        self.languages = languages.isEmpty ? [.unknown] : languages
    }

    public init(cueContent: CueContent) {
        self.init(
            cueID: cueContent.cueID,
            cueGroupID: cueContent.cueGroupID,
            primaryGroupIndex: cueContent.primaryGroupIndex,
            cueGroupTexts: cueContent.cueGroupLines,
            languages: cueContent.languages
        )
    }
}

public enum ExcerptSortOrder: String, CaseIterable, Identifiable, Codable, Equatable, Sendable {
    case earliestDateAdded = "earliest_date_added"
    case latestDateAdded = "latest_date_added"
    case fewestCharacters = "fewest_characters"
    case mostCharacters = "most_characters"

    public var id: String { rawValue }
}
