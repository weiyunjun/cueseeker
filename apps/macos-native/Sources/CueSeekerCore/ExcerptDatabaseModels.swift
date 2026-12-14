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

    /// Normalizes 20-character second-precision UTC timestamps (`...SSZ`) to
    /// fixed 24-character millisecond precision (`...SS.000Z`) so lexical order
    /// always matches chronological order.
    public static func normalize(_ value: String) -> String {
        guard value.utf8.count == 20, value.utf8.last == UInt8(ascii: "Z") else {
            return value
        }
        return String(value.dropLast()) + ".000Z"
    }

    public static func nextMonotonic(
        base: Date = Date(),
        strictlyAfter ceiling: String? = nil
    ) -> String {
        let candidate = format(base)
        guard let ceiling = ceiling.map(normalize), !ceiling.isEmpty, candidate <= ceiling,
              let ceilingDate = RecentTimeSection.parseTimestamp(ceiling)
        else {
            return candidate
        }
        let bumped = format(ceilingDate.addingTimeInterval(0.001))
        return bumped > ceiling ? bumped : format(ceilingDate.addingTimeInterval(0.002))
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
        let normalizedCreatedAt = ExcerptTimestamp.normalize(createdAt)
        self.createdAt = normalizedCreatedAt
        self.editedAt = (editedAt?.isEmpty == false)
            ? ExcerptTimestamp.normalize(editedAt!)
            : normalizedCreatedAt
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
            lhsPlayedAt != rhsPlayedAt ? lhsPlayedAt > rhsPlayedAt : lhs.id > rhs.id
        case (.some, .none):
            true
        case (.none, .some):
            false
        case (.none, .none):
            lhs.editedAt != rhs.editedAt ? lhs.editedAt > rhs.editedAt : lhs.id > rhs.id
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
        return sorted { lhs, rhs in
            let lhsTime = usesEditedAt ? lhs.list.editedAt : lhs.list.createdAt
            let rhsTime = usesEditedAt ? rhs.list.editedAt : rhs.list.createdAt
            if lhsTime != rhsTime {
                return isDescending ? lhsTime > rhsTime : lhsTime < rhsTime
            }
            return isDescending ? lhs.id > rhs.id : lhs.id < rhs.id
        }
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
    public let shortestDurationRelations: [ExcerptRelation]
    public let longestDurationRelations: [ExcerptRelation]
    public let mostCharactersRelations: [ExcerptRelation]
    public let fewestCharactersRelations: [ExcerptRelation]
    public let resolvedExcerpts: [Excerpt]
    public let cueContents: [CueContent]
    public let facetSnapshot: CueFacetSnapshot

    public init(
        relations: [ExcerptRelation],
        latestDateAddedRelations: [ExcerptRelation]? = nil,
        shortestDurationRelations: [ExcerptRelation]? = nil,
        longestDurationRelations: [ExcerptRelation]? = nil,
        mostCharactersRelations: [ExcerptRelation]? = nil,
        fewestCharactersRelations: [ExcerptRelation]? = nil,
        resolvedExcerpts: [Excerpt] = [],
        cueContents: [CueContent],
        facetSnapshot: CueFacetSnapshot = .empty
    ) {
        self.relations = relations
        self.latestDateAddedRelations = latestDateAddedRelations ?? Array(relations.reversed())
        if let shortestDurationRelations, let longestDurationRelations {
            self.shortestDurationRelations = shortestDurationRelations
            self.longestDurationRelations = longestDurationRelations
        } else {
            let durations = Self.resolvedMetricValues(
                relations: relations,
                resolvedExcerpts: resolvedExcerpts,
                cueContents: cueContents,
                facetValues: facetSnapshot.durationMilliseconds,
                cueContentValue: \.durationMilliseconds,
                excerptValue: \.durationMilliseconds
            )
            let precomputed = Self.precomputedMetricSortOrders(
                relations: relations,
                values: durations
            )
            self.shortestDurationRelations = shortestDurationRelations ?? precomputed.ascending
            self.longestDurationRelations = longestDurationRelations ?? precomputed.descending
        }
        if let mostCharactersRelations, let fewestCharactersRelations {
            self.mostCharactersRelations = mostCharactersRelations
            self.fewestCharactersRelations = fewestCharactersRelations
        } else {
            let widths = Self.resolvedMetricValues(
                relations: relations,
                resolvedExcerpts: resolvedExcerpts,
                cueContents: cueContents,
                facetValues: facetSnapshot.characterWidths,
                cueContentValue: \.characterWidth,
                excerptValue: \.characterWidth
            )
            let precomputed = Self.precomputedMetricSortOrders(
                relations: relations,
                values: widths
            )
            self.mostCharactersRelations = mostCharactersRelations ?? precomputed.descending
            self.fewestCharactersRelations = fewestCharactersRelations ?? precomputed.ascending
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
        case .shortestDuration:
            shortestDurationRelations
        case .longestDuration:
            longestDurationRelations
        case .mostCharacters:
            mostCharactersRelations
        case .fewestCharacters:
            fewestCharactersRelations
        }
    }

    /// Precomputes ascending and descending metric orders from one integer index sort while
    /// preserving `earliestDateAdded` (`relations` index) order on equal values.
    public static func precomputedMetricSortOrders(
        relations: [ExcerptRelation],
        values: [Int]
    ) -> (ascending: [ExcerptRelation], descending: [ExcerptRelation]) {
        guard relations.count > 1, values.count == relations.count else {
            return (relations, relations)
        }
        let ascendingIndices = relations.indices.sorted { lhs, rhs in
            let lhsValue = values[lhs]
            let rhsValue = values[rhs]
            if lhsValue != rhsValue {
                return lhsValue < rhsValue
            }
            return lhs < rhs
        }
        var descendingIndices: [Int] = []
        descendingIndices.reserveCapacity(ascendingIndices.count)
        var groupEnd = ascendingIndices.count
        while groupEnd > 0 {
            let value = values[ascendingIndices[groupEnd - 1]]
            var groupStart = groupEnd - 1
            while groupStart > 0, values[ascendingIndices[groupStart - 1]] == value {
                groupStart -= 1
            }
            descendingIndices.append(contentsOf: ascendingIndices[groupStart..<groupEnd])
            groupEnd = groupStart
        }
        return (
            ascending: ascendingIndices.map { relations[$0] },
            descending: descendingIndices.map { relations[$0] }
        )
    }

    private static func resolvedMetricValues(
        relations: [ExcerptRelation],
        resolvedExcerpts: [Excerpt],
        cueContents: [CueContent],
        facetValues: [Int],
        cueContentValue: (CueContent) -> Int,
        excerptValue: (Excerpt) -> Int
    ) -> [Int] {
        guard !relations.isEmpty else { return [] }
        let valueByCueID = cueContents.isEmpty
            ? [:]
            : Dictionary(uniqueKeysWithValues: cueContents.map { ($0.cueID, cueContentValue($0)) })
        let valueByExcerptID = resolvedExcerpts.isEmpty
            ? [:]
            : Dictionary(uniqueKeysWithValues: resolvedExcerpts.map { ($0.id, excerptValue($0)) })
        let hasMatchingFacetValues = facetValues.count == relations.count
        return relations.indices.map { index in
            let relation = relations[index]
            return valueByCueID[relation.cueID]
                ?? valueByExcerptID[relation.id]
                ?? (hasMatchingFacetValues ? facetValues[index] : 0)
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
    case shortestDuration = "shortest_duration"
    case longestDuration = "longest_duration"
    case fewestCharacters = "fewest_characters"
    case mostCharacters = "most_characters"

    public var id: String { rawValue }
}
