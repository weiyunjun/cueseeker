import Foundation

public struct PlaybackAutoStopBoundary: Equatable, Sendable {
    public let startMilliseconds: Int
    public let endMilliseconds: Int

    public init(startMilliseconds: Int, endMilliseconds: Int) {
        let startMilliseconds = max(0, startMilliseconds)
        self.startMilliseconds = startMilliseconds
        self.endMilliseconds = max(startMilliseconds, endMilliseconds)
    }

    public static func cueAutoPauseTimestampMilliseconds(
        startMilliseconds: Int,
        endMilliseconds: Int
    ) -> Int {
        let boundary = PlaybackAutoStopBoundary(
            startMilliseconds: startMilliseconds,
            endMilliseconds: endMilliseconds
        )
        guard boundary.endMilliseconds > boundary.startMilliseconds else {
            return boundary.startMilliseconds
        }

        return max(boundary.startMilliseconds, boundary.endMilliseconds - 1)
    }

    public static func resolve(
        startMilliseconds: Int,
        endMilliseconds: Int,
        autoPauseEnabled: Bool
    ) -> PlaybackAutoStopBoundary? {
        guard autoPauseEnabled else {
            return nil
        }

        return PlaybackAutoStopBoundary(
            startMilliseconds: startMilliseconds,
            endMilliseconds: cueAutoPauseTimestampMilliseconds(
                startMilliseconds: startMilliseconds,
                endMilliseconds: endMilliseconds
            )
        )
    }
}

public struct SubtitleCueTiming: Equatable, Sendable {
    public let startMilliseconds: Int
    public let endMilliseconds: Int

    public init(startMilliseconds: Int, endMilliseconds: Int) {
        self.startMilliseconds = startMilliseconds
        self.endMilliseconds = endMilliseconds
    }
}

public struct SubtitleCueIdentity: Equatable, Hashable, Sendable {
    public let eventIndex: Int
    public let startMilliseconds: Int
    public let endMilliseconds: Int

    public init(
        eventIndex: Int,
        startMilliseconds: Int,
        endMilliseconds: Int
    ) {
        let resolvedStartMilliseconds = max(0, startMilliseconds)
        self.eventIndex = eventIndex
        self.startMilliseconds = resolvedStartMilliseconds
        self.endMilliseconds = max(resolvedStartMilliseconds, endMilliseconds)
    }
}

public struct SubtitleCueLineRecord: Equatable, Sendable {
    public let id: Int64
    public let cueGroupID: Int64
    public let line: SubtitleCueLine

    public init(id: Int64, cueGroupID: Int64, line: SubtitleCueLine) {
        self.id = id
        self.cueGroupID = cueGroupID
        self.line = line
    }
}

extension SubtitleCueLineRecord {
    static let standardColumnsSQL = """
        l.id, l.cue_group_id, l.event_index, l.source_format,
        l.source_style, l.source_layer, l.start_time, l.end_time,
        l.start_ms, l.end_ms, l.duration_ms, l.character_width,
        l.content, l.display_x, l.display_y,
        l.display_order
        """

    init(statement: SQLiteStatement, startingAt columnOffset: Int32 = 0) {
        self.init(
            id: statement.int64Column(columnOffset),
            cueGroupID: statement.int64Column(columnOffset + 1),
            line: SubtitleCueLine(
                eventIndex: statement.intColumn(columnOffset + 2),
                sourceFormat: SubtitleFormat(rawValue: statement.stringColumn(columnOffset + 3)) ?? .srt,
                sourceStyle: statement.nullableStringColumn(columnOffset + 4),
                sourceLayer: statement.nullableIntColumn(columnOffset + 5),
                startTimecode: statement.stringColumn(columnOffset + 6),
                endTimecode: statement.stringColumn(columnOffset + 7),
                startMilliseconds: statement.intColumn(columnOffset + 8),
                endMilliseconds: statement.intColumn(columnOffset + 9),
                durationMilliseconds: statement.intColumn(columnOffset + 10),
                characterWidth: statement.intColumn(columnOffset + 11),
                content: statement.stringColumn(columnOffset + 12),
                displayX: statement.nullableDoubleColumn(columnOffset + 13),
                displayY: statement.nullableDoubleColumn(columnOffset + 14),
                displayOrder: statement.intColumn(columnOffset + 15)
            )
        )
    }
}

public struct SubtitleCueTextSelection: Equatable, Sendable {
    public let cueGroupID: Int64
    public let cueLineID: Int64?
    public let startMilliseconds: Int
    public let endMilliseconds: Int
    public let cueEventIndex: Int?
    public let cueDisplayOrder: Int?
    public let content: String

    public var text: String {
        content
    }

    public var lines: [String] {
        content.components(separatedBy: .newlines)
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

    public init(
        cueGroupID: Int64,
        cueLineID: Int64? = nil,
        startMilliseconds: Int,
        endMilliseconds: Int,
        cueEventIndex: Int?,
        cueDisplayOrder: Int?,
        content: String
    ) {
        let resolvedStartMilliseconds = max(0, startMilliseconds)
        self.cueGroupID = cueGroupID
        self.cueLineID = cueLineID
        self.startMilliseconds = resolvedStartMilliseconds
        self.endMilliseconds = max(resolvedStartMilliseconds, endMilliseconds)
        self.cueEventIndex = cueEventIndex
        self.cueDisplayOrder = cueDisplayOrder
        self.content = content
    }

    public init(
        cueGroupID: Int64,
        startMilliseconds: Int,
        endMilliseconds: Int,
        lines: [String]
    ) {
        self.init(
            cueGroupID: cueGroupID,
            startMilliseconds: startMilliseconds,
            endMilliseconds: endMilliseconds,
            cueEventIndex: nil,
            cueDisplayOrder: nil,
            content: lines.joined(separator: "\n")
        )
    }
}

public struct SubtitleFileMetadata: Equatable, Sendable {
    public let subtitlePath: String
    public let subtitleFormat: SubtitleFormat
    public let videoPath: String?
    public let videoName: String?
    public let videoFileSize: Int64?
    public let videoModifiedAt: Date?
    public let fileSize: Int64?
    public let modifiedAt: Date?
    public let rawCueCount: Int?
    public let encoding: String?
    public let indexedAt: String
    public let indexAlgorithmVersion: Int

    public init(
        subtitlePath: String,
        subtitleFormat: SubtitleFormat,
        videoPath: String?,
        videoName: String?,
        videoFileSize: Int64?,
        videoModifiedAt: Date?,
        fileSize: Int64?,
        modifiedAt: Date?,
        rawCueCount: Int? = nil,
        encoding: String? = nil,
        indexedAt: String,
        indexAlgorithmVersion: Int
    ) {
        self.subtitlePath = subtitlePath
        self.subtitleFormat = subtitleFormat
        self.videoPath = videoPath
        self.videoName = videoName
        self.videoFileSize = videoFileSize
        self.videoModifiedAt = videoModifiedAt
        self.fileSize = fileSize
        self.modifiedAt = modifiedAt
        self.rawCueCount = rawCueCount
        self.encoding = encoding
        self.indexedAt = indexedAt
        self.indexAlgorithmVersion = indexAlgorithmVersion
    }
}

public enum SubtitleLanguageDetectionScope: String, Equatable, Sendable {
    case file
    case style
}

public struct ASSFontReference: Equatable, Sendable {
    public let subtitlePath: String
    public let fontName: String
    public let source: ASSFontReferenceSource
    public let occurrenceCount: Int
    public let firstOccurrenceOrder: Int

    public init(
        subtitlePath: String,
        fontName: String,
        source: ASSFontReferenceSource,
        occurrenceCount: Int,
        firstOccurrenceOrder: Int
    ) {
        self.subtitlePath = subtitlePath
        self.fontName = fontName
        self.source = source
        self.occurrenceCount = occurrenceCount
        self.firstOccurrenceOrder = firstOccurrenceOrder
    }
}
