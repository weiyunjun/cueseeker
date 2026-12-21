import Foundation

public final class CueContentDatabase: @unchecked Sendable {
    private struct Candidate {
        let subtitleFileID: Int64
        let subtitlePath: String
        let subtitleFormat: SubtitleFormat
        let videoPath: String
        let videoName: String
        let displayTitle: String
        let videoDuration: Double?
        let lineCount: Int
    }


    private let database: SQLiteDatabase

    public init(path: URL) throws {
        database = try SQLiteDatabase(path: path, access: .readOnly)
    }

    public func cueContents(forCueIDs cueIDs: [Int64]) throws -> [CueContent] {
        var seenCueIDs = Set<Int64>()
        let orderedCueIDs = cueIDs.filter { $0 > 0 && seenCueIDs.insert($0).inserted }
        guard !orderedCueIDs.isEmpty else { return [] }

        let cueRecordsByID = try cueLineRecords(forCueIDs: orderedCueIDs)
        guard orderedCueIDs.allSatisfy({ cueRecordsByID[$0] != nil }) else { return [] }
        let cueGroupIDs = Array(Set(cueRecordsByID.values.map(\.cueGroupID))).sorted()
        let candidatesByGroupID = try candidates(forCueGroupIDs: cueGroupIDs)
        guard cueGroupIDs.allSatisfy({ candidatesByGroupID[$0] != nil }) else { return [] }

        let groupRecordsByID = try cueLineRecords(forCueGroupIDs: cueGroupIDs)
        let languagesByCueID = try CueLineLanguages.languages(forCueIDs: orderedCueIDs, on: database)
        var contents: [CueContent] = []
        contents.reserveCapacity(orderedCueIDs.count)

        for cueID in orderedCueIDs {
            guard let cueRecord = cueRecordsByID[cueID],
                  let candidate = candidatesByGroupID[cueRecord.cueGroupID]
            else { return [] }
            let groupRecords = groupRecordsByID[cueRecord.cueGroupID] ?? [cueRecord]
            contents.append(CueContent(
                cueID: cueID,
                cueGroupID: cueRecord.cueGroupID,
                subtitleFileID: candidate.subtitleFileID,
                cueEventIndex: cueRecord.line.eventIndex,
                cueDisplayOrder: cueRecord.line.displayOrder,
                primaryGroupIndex: groupRecords.firstIndex { $0.id == cueID } ?? 0,
                subtitlePath: candidate.subtitlePath,
                subtitleFormat: candidate.subtitleFormat,
                videoPath: candidate.videoPath,
                videoName: candidate.videoName,
                displayTitle: candidate.displayTitle,
                startMilliseconds: cueRecord.line.startMilliseconds,
                endMilliseconds: cueRecord.line.endMilliseconds,
                videoDuration: candidate.videoDuration,
                durationMilliseconds: cueRecord.line.durationMilliseconds,
                characterWidth: cueRecord.line.characterWidth,
                content: cueRecord.line.content,
                cueLines: [cueRecord.line.content],
                cueGroupLines: groupRecords.map(\.line.content),
                cueGroupCueIDs: groupRecords.count == 1 ? [] : groupRecords.map(\.id),
                languages: languagesByCueID[cueID] ?? [.unknown]
            ))
        }
        return contents
    }

    /// The cues among `cueIDs` that are still in the library: indexed, not in
    /// the tombstone, on a subtitle matched to a video. The others left the
    /// database with an Index, Add Folder or Remove Folder, whether or not
    /// their files are still on disk.
    public func liveCueIDs(among cueIDs: [Int64]) throws -> Set<Int64> {
        try Self.liveCueIDs(among: cueIDs, on: database)
    }

    static func liveCueIDs(
        among cueIDs: [Int64],
        on database: SQLiteDatabase
    ) throws -> Set<Int64> {
        let uniqueCueIDs = Array(Set(cueIDs.filter { $0 > 0 }))
        var liveCueIDs = Set<Int64>()
        try database.forEachBatch(of: uniqueCueIDs) { batch, placeholders in
            let statement = try database.prepare(
                """
                SELECT l.id
                FROM subtitle_cue_lines l
                JOIN subtitle_files sf ON sf.id = l.subtitle_file_id
                JOIN subtitle_video_matches m ON m.subtitle_file_id = sf.id AND m.is_active = 1
                JOIN video_files vf ON vf.id = m.video_file_id
                WHERE l.id IN (\(placeholders));
                """
            )
            try statement.bindValues(batch)
            while try statement.step() {
                liveCueIDs.insert(statement.int64Column(0))
            }
        }
        return liveCueIDs
    }

    private func cueLineRecords(forCueIDs cueIDs: [Int64]) throws -> [Int64: SubtitleCueLineRecord] {
        let records = try cueLineRecords(whereColumn: "l.id", ids: cueIDs)
        return Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })
    }

    private func cueLineRecords(
        forCueGroupIDs cueGroupIDs: [Int64]
    ) throws -> [Int64: [SubtitleCueLineRecord]] {
        let records = try cueLineRecords(whereColumn: "l.cue_group_id", ids: cueGroupIDs)
        return Dictionary(grouping: records, by: \.cueGroupID)
    }

    private func cueLineRecords(
        whereColumn: String,
        ids: [Int64]
    ) throws -> [SubtitleCueLineRecord] {
        var records: [SubtitleCueLineRecord] = []
        try database.forEachBatch(of: ids) { batch, placeholders in
            let statement = try database.prepare(
                """
                SELECT \(SubtitleCueLineRecord.standardColumnsSQL)
                FROM subtitle_cue_lines l
                WHERE \(whereColumn) IN (\(placeholders))
                ORDER BY l.cue_group_id, l.display_order, l.event_index, l.id;
                """
            )
            try statement.bindValues(batch)
            while try statement.step() {
                records.append(SubtitleCueLineRecord(statement: statement))
            }
        }
        return records
    }

    private func candidates(forCueGroupIDs ids: [Int64]) throws -> [Int64: Candidate] {
        var result: [Int64: Candidate] = [:]
        try database.forEachBatch(of: ids) { batch, placeholders in
            let statement = try database.prepare(
                """
                SELECT g.id, sf.id, sf.subtitle_path, sf.format, vf.path, vf.video_name,
                       sor.display_title, vf.duration, g.line_count
                FROM subtitle_cue_groups g
                JOIN subtitle_files sf ON sf.id = g.subtitle_file_id
                JOIN subtitle_video_matches m ON m.subtitle_file_id = sf.id AND m.is_active = 1
                JOIN video_files vf ON vf.id = m.video_file_id
                JOIN subtitle_search_order_rows sor ON sor.subtitle_file_id = sf.id
                WHERE g.id IN (\(placeholders));
                """
            )
            try statement.bindValues(batch)
            while try statement.step() {
                result[statement.int64Column(0)] = Candidate(
                    subtitleFileID: statement.int64Column(1),
                    subtitlePath: statement.stringColumn(2),
                    subtitleFormat: SubtitleFormat(rawValue: statement.stringColumn(3)) ?? .srt,
                    videoPath: statement.stringColumn(4),
                    videoName: statement.stringColumn(5),
                    displayTitle: statement.stringColumn(6),
                    videoDuration: statement.nullableDoubleColumn(7),
                    lineCount: statement.intColumn(8)
                )
            }
        }
        return result
    }

}
