import Foundation

public final class ExcerptDatabase: @unchecked Sendable {
    public static let maximumListNameCharacters = 30
    public static let maximumListDescriptionCharacters = 100

    private static let resolvedExcerptSelectSQL = """
        SELECT s.id,
               COALESCE(sf.subtitle_path, t.subtitle_path, ''),
               COALESCE(sf.format, t.source_format, 'srt'),
               COALESCE(vf.path, t.video_path, ''),
               COALESCE(vf.video_name, t.display_title, ''),
               COALESCE(l.start_ms, t.start_ms, 0),
               COALESCE(l.end_ms, t.end_ms, 0),
               l.event_index,
               l.display_order,
               COALESCE(l.content, t.content, ''),
               COALESCE(
                 (
                   SELECT GROUP_CONCAT(ordered.content, char(31))
                   FROM (
                     SELECT group_cue.content
                     FROM subtitle_cue_lines group_cue
                     WHERE group_cue.cue_group_id = l.cue_group_id
                     ORDER BY group_cue.display_order ASC,
                              group_cue.event_index ASC,
                              group_cue.id ASC
                   ) ordered
                 ),
                 t.cue_group_content,
                 l.content,
                 t.content,
                 ''
               ),
               CASE
                 WHEN l.id IS NULL THEN COALESCE(t.unavailable_reason, 'cue_missing')
                 WHEN sf.id IS NULL THEN 'subtitle_missing'
                 WHEN vf.id IS NULL THEN 'video_missing'
                 ELSE NULL
               END,
               s.created_at,
               n.previous_content,
               n.current_content,
               COALESCE(
                 (
                   SELECT sor.display_title
                   FROM subtitle_search_order_rows sor
                   WHERE sor.subtitle_file_id = sf.id
                   ORDER BY sor.updated_at DESC, sor.subtitle_path ASC
                   LIMIT 1
                 ),
                 t.display_title,
                 vf.video_name,
                 ''
               ),
               sf.id,
               COALESCE(l.duration_ms, t.duration_ms, 0),
               COALESCE(l.character_width, t.character_width, 0),
               vf.duration
        FROM excerpts s
        LEFT JOIN subtitle_cue_lines l ON l.id = s.cue_id
        LEFT JOIN cue_tombstones t ON t.cue_id = s.cue_id
        LEFT JOIN subtitle_files sf
          ON sf.id = COALESCE(l.subtitle_file_id, t.subtitle_file_id)
        LEFT JOIN subtitle_cue_groups g ON g.id = l.cue_group_id
        LEFT JOIN subtitle_video_matches m
          ON m.subtitle_file_id = sf.id AND m.is_active = 1
        LEFT JOIN video_files vf ON vf.id = m.video_file_id
        LEFT JOIN cue_change_notices n ON n.cue_id = s.cue_id
        """

    public let access: DatabaseConnectionAccess
    private let database: SQLiteDatabase

    public init(
        path: URL,
        access: DatabaseConnectionAccess = .readWrite
    ) throws {
        self.access = access
        database = try SQLiteDatabase(path: path, access: access)
    }

    public func upsertExcerpt(
        selection: SubtitleCueTextSelection,
        listID requestedListID: Int64? = nil,
        createdAt: Date? = nil
    ) throws -> Excerpt {
        guard let cueID = selection.cueLineID else {
            throw SQLiteDatabaseError.stepFailed("Excerpt requires a CueID")
        }
        return try upsertExcerpt(
            cueID: cueID,
            listID: requestedListID,
            createdAt: createdAt
        )
    }

    public func upsertExcerpt(
        cueID: Int64,
        listID requestedListID: Int64? = nil,
        createdAt: Date? = nil
    ) throws -> Excerpt {
        try database.withImmediateTransaction {
            guard let listID = try requestedListID ?? firstExcerptListID() else {
                throw SQLiteDatabaseError.stepFailed("Excerpt requires a destination list")
            }

            let existedBefore = try excerptRelationExists(cueID: cueID, listID: listID)
            if !existedBefore {
                let statement = try database.prepare(
                    """
                    INSERT INTO excerpts(list_id, cue_id, created_at)
                    VALUES (?, ?, ?)
                    ON CONFLICT(list_id, cue_id) DO NOTHING;
                    """
                )
                try statement.bind(listID, at: 1)
                try statement.bind(cueID, at: 2)
                try statement.bind(ISO8601DateFormatter().string(from: createdAt ?? Date()), at: 3)
                try statement.run()

                try touchExcerptListEditedAt(
                    listID: listID,
                    explicitDate: createdAt
                )
            }

            guard let savedExcerpt = try excerpt(cueID: cueID, listID: listID) else {
                throw SQLiteDatabaseError.stepFailed("Inserted Excerpt could not be loaded")
            }
            return savedExcerpt
        }
    }

    @discardableResult
    public func upsertExcerpts(
        cueIDs: [Int64],
        listID requestedListID: Int64? = nil,
        createdAt: Date? = nil
    ) throws -> ExcerptBatchSaveResult {
        var seen = Set<Int64>()
        let orderedCueIDs = cueIDs.filter { seen.insert($0).inserted }
        guard !orderedCueIDs.isEmpty else {
            return ExcerptBatchSaveResult(insertedCueIDs: [], skippedDuplicateCueIDs: [])
        }
        return try database.withImmediateTransaction {
            guard let listID = try requestedListID ?? firstExcerptListID(),
                  try excerptList(id: listID) != nil
            else {
                throw ExcerptTransferError.destinationUnavailable
            }
            let existing = try existingCueIDs(inListID: listID, among: orderedCueIDs)
            let insertedCueIDs = orderedCueIDs.filter { !existing.contains($0) }
            let skippedDuplicateCueIDs = orderedCueIDs.filter { existing.contains($0) }
            guard !insertedCueIDs.isEmpty else {
                return ExcerptBatchSaveResult(
                    insertedCueIDs: [],
                    skippedDuplicateCueIDs: skippedDuplicateCueIDs
                )
            }
            try insertExcerpts(
                insertedCueIDs,
                intoListID: listID,
                createdAt: createdAt
            )
            return ExcerptBatchSaveResult(
                insertedCueIDs: insertedCueIDs,
                skippedDuplicateCueIDs: skippedDuplicateCueIDs
            )
        }
    }

    /// Atomically verifies target list existence, live library membership
    /// (same criteria as `CueContentDatabase.liveCueIDs(among:)`), and existing
    /// list membership within one `BEGIN IMMEDIATE` transaction, then inserts
    /// only new live cues in first-seen order and updates `edited_at` only when
    /// at least one cue is inserted.
    @discardableResult
    public func addLiveCues(
        cueIDs: [Int64],
        toListID listID: Int64,
        createdAt: Date? = nil
    ) throws -> ExcerptAddCuesResult {
        var seen = Set<Int64>()
        let orderedCueIDs = cueIDs.filter { $0 > 0 && seen.insert($0).inserted }
        return try database.withImmediateTransaction {
            guard try excerptList(id: listID) != nil else {
                throw ExcerptListMutationError.listNotFound
            }
            guard !orderedCueIDs.isEmpty else {
                return ExcerptAddCuesResult()
            }
            let liveIDs = try liveCueIDs(among: orderedCueIDs)
            let validCueIDs = orderedCueIDs.filter { liveIDs.contains($0) }
            let missingCueIDs = orderedCueIDs.filter { !liveIDs.contains($0) }
            guard !validCueIDs.isEmpty else {
                return ExcerptAddCuesResult(missingCueIDs: missingCueIDs)
            }
            let existing = try existingCueIDs(inListID: listID, among: validCueIDs)
            let insertedCueIDs = validCueIDs.filter { !existing.contains($0) }
            let skippedDuplicateCueIDs = validCueIDs.filter { existing.contains($0) }
            if !insertedCueIDs.isEmpty {
                try insertExcerpts(insertedCueIDs, intoListID: listID, createdAt: createdAt)
            }
            return ExcerptAddCuesResult(
                insertedCueIDs: insertedCueIDs,
                skippedDuplicateCueIDs: skippedDuplicateCueIDs,
                missingCueIDs: missingCueIDs
            )
        }
    }

    private func insertExcerpts(
        _ cueIDs: [Int64],
        intoListID listID: Int64,
        createdAt: Date?
    ) throws {
        let createdAtText = ISO8601DateFormatter().string(from: createdAt ?? Date())
        for start in stride(from: 0, to: cueIDs.count, by: 250) {
            let batch = cueIDs[start..<min(start + 250, cueIDs.count)]
            let valuesSQL = batch.map { _ in "(?, ?, ?)" }.joined(separator: ", ")
            let statement = try database.prepare(
                """
                INSERT INTO excerpts(list_id, cue_id, created_at)
                VALUES \(valuesSQL)
                ON CONFLICT(list_id, cue_id) DO NOTHING;
                """
            )
            for (offset, cueID) in batch.enumerated() {
                let base = Int32(offset * 3)
                try statement.bind(listID, at: base + 1)
                try statement.bind(cueID, at: base + 2)
                try statement.bind(createdAtText, at: base + 3)
            }
            try statement.run()
        }
        try touchExcerptListEditedAt(
            listID: listID,
            explicitDate: createdAt
        )
    }

    private func liveCueIDs(among cueIDs: [Int64]) throws -> Set<Int64> {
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

    public func excerpt(
        cueID: Int64,
        listID requestedListID: Int64? = nil
    ) throws -> Excerpt? {
        guard let listID = try requestedListID ?? firstExcerptListID() else {
            return nil
        }
        let statement = try database.prepare(
            """
            \(Self.resolvedExcerptSelectSQL)
            WHERE s.list_id = ? AND s.cue_id = ?;
            """
        )
        try statement.bind(listID, at: 1)
        try statement.bind(cueID, at: 2)
        return try statement.step() ? excerpt(from: statement) : nil
    }

    public func excerpt(id: Int64) throws -> Excerpt? {
        let statement = try database.prepare(
            """
            \(Self.resolvedExcerptSelectSQL)
            WHERE s.id = ?;
            """
        )
        try statement.bind(id, at: 1)
        return try statement.step() ? excerpt(from: statement) : nil
    }

    @discardableResult
    public func removeExcerpt(id: Int64) throws -> Bool {
        try removeExcerpts(ids: [id]) > 0
    }

    @discardableResult
    public func removeExcerpts(ids: [Int64]) throws -> Int {
        var seen = Set<Int64>()
        let uniqueIDs = ids.filter { seen.insert($0).inserted }
        guard !uniqueIDs.isEmpty else {
            return 0
        }
        return try database.withImmediateTransaction {
            let relations = try excerptRelations(ids: uniqueIDs)
            guard !relations.isEmpty else {
                return 0
            }
            let existingIDs = relations.map(\.id)
            try deleteExcerpts(ids: existingIDs)
            try deleteUnreferencedTombstones(cueIDs: Array(Set(relations.map(\.cueID))))
            let affectedListIDs = Set(relations.map(\.listID)).sorted()
            let editedAt = try nextMonotonicListTimestamp()
            for listID in affectedListIDs {
                try setExcerptListEditedAt(editedAt, forListID: listID)
                try reconcileRecentExcerptPlayback(forListID: listID)
            }
            return relations.count
        }
    }

    @discardableResult
    public func moveExcerpt(
        id: Int64,
        toListID destinationListID: Int64
    ) throws -> ExcerptRelation {
        try transferExcerpt(
            id: id,
            toListID: destinationListID,
            removesSource: true
        )
    }

    @discardableResult
    public func moveExcerpts(
        ids: [Int64],
        toListID destinationListID: Int64
    ) throws -> ExcerptBatchTransferResult {
        try transferExcerpts(
            ids: ids,
            toListID: destinationListID,
            removesSource: true
        )
    }

    @discardableResult
    public func duplicateExcerpt(
        id: Int64,
        toListID destinationListID: Int64
    ) throws -> ExcerptRelation {
        try transferExcerpt(
            id: id,
            toListID: destinationListID,
            removesSource: false
        )
    }

    @discardableResult
    public func duplicateExcerpts(
        ids: [Int64],
        toListID destinationListID: Int64
    ) throws -> ExcerptBatchTransferResult {
        try transferExcerpts(
            ids: ids,
            toListID: destinationListID,
            removesSource: false
        )
    }

    public func excerptLists() throws -> [ExcerptList] {
        let statement = try database.prepare(
            """
            SELECT id, name, description, cover_path, created_at, edited_at,
                   recent_cue_id, recent_sort_order, recent_played_at
            FROM excerpt_lists
            ORDER BY created_at ASC, id ASC;
            """
        )
        var lists: [ExcerptList] = []
        while try statement.step() {
            lists.append(excerptList(from: statement))
        }
        return lists
    }

    public func excerptList(id: Int64) throws -> ExcerptList? {
        let statement = try database.prepare(
            """
            SELECT id, name, description, cover_path, created_at, edited_at,
                   recent_cue_id, recent_sort_order, recent_played_at
            FROM excerpt_lists
            WHERE id = ?;
            """
        )
        try statement.bind(id, at: 1)
        return try statement.step() ? excerptList(from: statement) : nil
    }

    public func firstExcerptListID() throws -> Int64? {
        let statement = try database.prepare(
            """
            SELECT id
            FROM excerpt_lists
            ORDER BY created_at ASC, id ASC
            LIMIT 1;
            """
        )
        return try statement.step() ? statement.int64Column(0) : nil
    }

    public func excerptListOverview() throws -> ExcerptListOverview {
        let validCuesStatement = try database.prepare(
            """
            SELECT s.list_id, s.cue_id
            FROM excerpts s
            JOIN subtitle_cue_lines l ON l.id = s.cue_id
            JOIN subtitle_files sf ON sf.id = l.subtitle_file_id
            JOIN subtitle_video_matches m
              ON m.subtitle_file_id = sf.id AND m.is_active = 1
            JOIN video_files vf ON vf.id = m.video_file_id;
            """
        )
        var validCueIDsByListID: [Int64: Set<Int64>] = [:]
        var allUniqueCueIDs = Set<Int64>()
        while try validCuesStatement.step() {
            let listID = validCuesStatement.int64Column(0)
            let cueID = validCuesStatement.int64Column(1)
            validCueIDsByListID[listID, default: []].insert(cueID)
            allUniqueCueIDs.insert(cueID)
        }

        let statement = try database.prepare(
            """
            SELECT l.id, l.name, l.description, l.cover_path, l.created_at, l.edited_at,
                   l.recent_cue_id, l.recent_sort_order, l.recent_played_at,
                   COUNT(vf.id)
            FROM excerpt_lists l
            LEFT JOIN excerpts s ON s.list_id = l.id
            LEFT JOIN subtitle_cue_lines cl ON cl.id = s.cue_id
            LEFT JOIN subtitle_files sf ON sf.id = cl.subtitle_file_id
            LEFT JOIN subtitle_video_matches m
              ON m.subtitle_file_id = sf.id AND m.is_active = 1
            LEFT JOIN video_files vf ON vf.id = m.video_file_id
            GROUP BY l.id
            ORDER BY l.created_at ASC, l.id ASC;
            """
        )
        var lists: [ExcerptListSummary] = []
        while try statement.step() {
            let list = excerptList(from: statement)
            lists.append(ExcerptListSummary(
                list: list,
                cueCount: statement.intColumn(9),
                validCueIDs: validCueIDsByListID[list.id] ?? []
            ))
        }

        return ExcerptListOverview(
            lists: lists,
            uniqueCueCount: allUniqueCueIDs.count
        )
    }

    public func recordRecentExcerptPlayback(
        listID: Int64,
        cueID: Int64,
        playedAt: Date = Date()
    ) throws {
        let statement = try database.prepare(
            """
            UPDATE excerpt_lists
            SET recent_cue_id = ?,
                recent_sort_order = 'created_at_desc',
                recent_played_at = ?
            WHERE id = ?
              AND EXISTS (
                SELECT 1
                FROM excerpts s
                JOIN subtitle_cue_lines l ON l.id = s.cue_id
                JOIN subtitle_files sf ON sf.id = l.subtitle_file_id
                JOIN subtitle_video_matches m
                  ON m.subtitle_file_id = sf.id AND m.is_active = 1
                JOIN video_files vf ON vf.id = m.video_file_id
                WHERE s.list_id = excerpt_lists.id
                  AND s.cue_id = ?
              );
            """
        )
        try statement.bind(cueID, at: 1)
        try statement.bind(ISO8601DateFormatter().string(from: playedAt), at: 2)
        try statement.bind(listID, at: 3)
        try statement.bind(cueID, at: 4)
        try statement.run()
    }

    public func recentExcerptListSummaries() throws -> [ExcerptListSummary] {
        try database.withReadTransaction {
            let statement = try database.prepare(
                """
                SELECT id, name, description, cover_path, created_at, edited_at,
                       recent_cue_id, recent_sort_order, recent_played_at
                FROM excerpt_lists
                ORDER BY CASE WHEN recent_played_at IS NOT NULL THEN 0 ELSE 1 END ASC,
                         CASE WHEN recent_played_at IS NOT NULL THEN recent_played_at END DESC,
                         CASE WHEN recent_played_at IS NOT NULL THEN id END DESC,
                         COALESCE(NULLIF(edited_at, ''), created_at) DESC, id DESC;
                """
            )
            var recentLists: [ExcerptList] = []
            while try statement.step() {
                recentLists.append(excerptList(from: statement))
            }

            var summaries: [ExcerptListSummary] = []
            summaries.reserveCapacity(recentLists.count)
            for list in recentLists {
                let playableRows = try loadSnapshotRows(listID: list.id).filter {
                    $0.unavailableReason == nil
                }
                guard !playableRows.isEmpty else {
                    summaries.append(ExcerptListSummary(
                        list: list,
                        cueCount: 0,
                        resumeExcerpt: nil,
                        resumePosition: nil
                    ))
                    continue
                }

                if list.recentPlayedAt != nil,
                   let recentCueID = list.recentCueID,
                   let position = playableRows.firstIndex(where: { $0.cueID == recentCueID }) {
                    let row = playableRows[position]
                    let displayTitles = try row.subtitleFileID.map {
                        try displayTitlesBySubtitleFileID(for: [$0])
                    } ?? [:]
                    let cueGroups = try (row.cueGroupLineCount != 1 ? row.cueGroupID : nil).map {
                        try cueGroupDataByID(for: [$0])
                    } ?? [:]
                    let resumeExcerpt = makeResolvedExcerpt(
                        from: row,
                        displayTitles: displayTitles,
                        cueGroupsByID: cueGroups
                    ).excerpt
                    summaries.append(ExcerptListSummary(
                        list: list,
                        cueCount: playableRows.count,
                        resumeExcerpt: resumeExcerpt,
                        resumePosition: position + 1
                    ))
                } else {
                    summaries.append(ExcerptListSummary(
                        list: list,
                        cueCount: playableRows.count,
                        resumeExcerpt: nil,
                        resumePosition: nil
                    ))
                }
            }
            return summaries
        }
    }

    public func uniqueExcerptCueCount() throws -> Int {
        let statement = try database.prepare(
            """
            SELECT COUNT(DISTINCT s.cue_id)
            FROM excerpts s
            JOIN subtitle_cue_lines l ON l.id = s.cue_id
            JOIN subtitle_files sf ON sf.id = l.subtitle_file_id
            JOIN subtitle_video_matches m
              ON m.subtitle_file_id = sf.id AND m.is_active = 1
            JOIN video_files vf ON vf.id = m.video_file_id;
            """
        )
        return try statement.step() ? statement.intColumn(0) : 0
    }

    public func validateExcerptList(
        name rawName: String,
        description: String,
        excludingListID: Int64? = nil
    ) throws -> ExcerptListValidation {
        let name = Self.trimmedListName(rawName)
        let nameError: ExcerptListValidationError?
        if name.isEmpty {
            nameError = .emptyName
        } else if name.count > Self.maximumListNameCharacters {
            nameError = .nameTooLong(
                maximumCharacters: Self.maximumListNameCharacters,
                currentCharacters: name.count
            )
        } else if try excerptListNameExists(
            normalizedName: Self.normalizedListName(name),
            excludingListID: excludingListID
        ) {
            nameError = .duplicateName
        } else {
            nameError = nil
        }

        let descriptionError: ExcerptListValidationError? =
            description.count > Self.maximumListDescriptionCharacters
                ? .descriptionTooLong(
                    maximumCharacters: Self.maximumListDescriptionCharacters,
                    currentCharacters: description.count
                )
                : nil
        return ExcerptListValidation(
            nameError: nameError,
            descriptionError: descriptionError
        )
    }

    @discardableResult
    public func createExcerptList(
        name rawName: String,
        description: String = "",
        coverPath: String? = nil,
        createdAt: Date? = nil
    ) throws -> ExcerptList {
        try database.withImmediateTransaction {
            let validation = try validateExcerptList(
                name: rawName,
                description: description
            )
            try Self.throwFirstValidationError(in: validation)

            let name = Self.trimmedListName(rawName)
            let timestamp = if let createdAt {
                ExcerptTimestamp.format(createdAt)
            } else {
                try nextMonotonicListTimestamp()
            }
            let statement = try database.prepare(
                """
                INSERT INTO excerpt_lists(
                    name,
                    normalized_name,
                    description,
                    cover_path,
                    created_at,
                    edited_at
                )
                VALUES (?, ?, ?, ?, ?, ?);
                """
            )
            try statement.bind(name, at: 1)
            try statement.bind(Self.normalizedListName(name), at: 2)
            try statement.bind(description, at: 3)
            try statement.bind(coverPath, at: 4)
            try statement.bind(timestamp, at: 5)
            try statement.bind(timestamp, at: 6)
            try statement.run()

            guard let list = try excerptList(id: database.lastInsertRowID()) else {
                throw SQLiteDatabaseError.stepFailed("Created Excerpt list could not be loaded")
            }
            return list
        }
    }

    @discardableResult
    public func updateExcerptList(
        id: Int64,
        name rawName: String,
        description: String,
        coverPath: String?
    ) throws -> ExcerptList {
        try database.withImmediateTransaction {
            guard let existing = try excerptList(id: id) else {
                throw ExcerptListMutationError.listNotFound
            }
            let validation = try validateExcerptList(
                name: rawName,
                description: description,
                excludingListID: id
            )
            try Self.throwFirstValidationError(in: validation)

            let name = Self.trimmedListName(rawName)
            guard existing.name != name
                || existing.description != description
                || existing.coverPath != coverPath
            else {
                return existing
            }
            let editedAt = try nextMonotonicListTimestamp()
            let statement = try database.prepare(
                """
                UPDATE excerpt_lists
                SET name = ?, normalized_name = ?, description = ?, cover_path = ?, edited_at = ?
                WHERE id = ?;
                """
            )
            try statement.bind(name, at: 1)
            try statement.bind(Self.normalizedListName(name), at: 2)
            try statement.bind(description, at: 3)
            try statement.bind(coverPath, at: 4)
            try statement.bind(editedAt, at: 5)
            try statement.bind(id, at: 6)
            try statement.run()

            guard let list = try excerptList(id: id) else {
                throw SQLiteDatabaseError.stepFailed("Updated Excerpt list could not be loaded")
            }
            return list
        }
    }

    @discardableResult
    public func deleteExcerptList(id: Int64) throws -> ExcerptList {
        try database.withImmediateTransaction {
            guard let list = try excerptList(id: id) else {
                throw ExcerptListMutationError.listNotFound
            }

            let cueStatement = try database.prepare(
                "SELECT DISTINCT cue_id FROM excerpts WHERE list_id = ?;"
            )
            try cueStatement.bind(id, at: 1)
            var cueIDs: [Int64] = []
            while try cueStatement.step() {
                cueIDs.append(cueStatement.int64Column(0))
            }

            let statement = try database.prepare("DELETE FROM excerpt_lists WHERE id = ?;")
            try statement.bind(id, at: 1)
            try statement.run()
            for cueID in cueIDs {
                try deleteUnreferencedTombstone(cueID: cueID)
            }
            return list
        }
    }

    public func excerptRelations(
        listID requestedListID: Int64? = nil
    ) throws -> [ExcerptRelation] {
        guard let listID = try requestedListID ?? firstExcerptListID() else {
            return []
        }
        let statement = try database.prepare(
            """
            SELECT id, list_id, cue_id, created_at
            FROM excerpts
            WHERE list_id = ?
            ORDER BY created_at ASC, id ASC;
            """
        )
        try statement.bind(listID, at: 1)
        var relations: [ExcerptRelation] = []
        while try statement.step() {
            relations.append(excerptRelation(from: statement))
        }
        return relations
    }

    public func excerptResidentSnapshot(
        listID requestedListID: Int64? = nil
    ) throws -> ExcerptResidentSnapshot {
        try database.withReadTransaction {
            guard let listID = try requestedListID ?? firstExcerptListID() else {
                return Self.emptyResidentSnapshot
            }
            let rows = try loadSnapshotRows(listID: listID)
            guard !rows.isEmpty else {
                return Self.emptyResidentSnapshot
            }

            var subtitleFileIDs: [Int64] = []
            var seenSubtitleFileIDs = Set<Int64>()
            var multiLineGroupIDs: [Int64] = []
            var seenMultiLineGroupIDs = Set<Int64>()
            var fallbackLanguageCueIDs: [Int64] = []
            for row in rows {
                if let sfID = row.subtitleFileID, seenSubtitleFileIDs.insert(sfID).inserted {
                    subtitleFileIDs.append(sfID)
                }
                if row.cueGroupLineCount != 1, let groupID = row.cueGroupID,
                   seenMultiLineGroupIDs.insert(groupID).inserted {
                    multiLineGroupIDs.append(groupID)
                }
                if row.unavailableReason == nil, (row.languageMask & 0x3F) == 0 {
                    fallbackLanguageCueIDs.append(row.cueID)
                }
            }

            let displayTitles = try displayTitlesBySubtitleFileID(for: subtitleFileIDs)
            let cueGroupsByID = try cueGroupDataByID(for: multiLineGroupIDs)
            let fallbackLanguagesByCueID = fallbackLanguageCueIDs.isEmpty
                ? [:]
                : try CueLineLanguages.languages(forCueIDs: fallbackLanguageCueIDs, on: database)

            var relations: [ExcerptRelation] = []
            var resolvedExcerpts: [Excerpt] = []
            var cueContents: [CueContent] = []
            var cueIDs: [Int64] = []
            var durationFacets: [CueDurationFacet] = []
            var durationMilliseconds: [Int] = []
            var characterFacets: [CueCharacterFacet] = []
            var characterWidths: [Int] = []
            var languageFacets: [Set<SubtitleLanguageCode>] = []
            var watchStateFacets: [LibraryWatchState] = []
            var folderFacets: [String] = []
            var folderPathCache: [String: String] = [:]
            relations.reserveCapacity(rows.count)
            resolvedExcerpts.reserveCapacity(rows.count)
            cueContents.reserveCapacity(rows.count)
            cueIDs.reserveCapacity(rows.count)
            durationFacets.reserveCapacity(rows.count)
            durationMilliseconds.reserveCapacity(rows.count)
            characterFacets.reserveCapacity(rows.count)
            characterWidths.reserveCapacity(rows.count)
            languageFacets.reserveCapacity(rows.count)
            watchStateFacets.reserveCapacity(rows.count)
            folderFacets.reserveCapacity(rows.count)

            for row in rows {
                let resolved = makeResolvedExcerpt(
                    from: row,
                    displayTitles: displayTitles,
                    cueGroupsByID: cueGroupsByID
                )
                relations.append(ExcerptRelation(
                    id: row.excerptID,
                    listID: listID,
                    cueID: row.cueID,
                    createdAt: row.createdAt
                ))
                resolvedExcerpts.append(resolved.excerpt)

                let isValid = row.unavailableReason == nil
                let languages: Set<SubtitleLanguageCode>
                if isValid, let cueGroupID = row.cueGroupID {
                    if (row.languageMask & 0x3F) != 0 {
                        languages = CueLineLanguages.languages(forMask: row.languageMask)
                    } else if let fallback = fallbackLanguagesByCueID[row.cueID], !fallback.isEmpty {
                        languages = fallback
                    } else {
                        languages = [.unknown]
                    }
                    cueContents.append(CueContent(
                        cueID: row.cueID,
                        cueGroupID: cueGroupID,
                        subtitleFileID: row.subtitleFileID,
                        cueEventIndex: row.cueEventIndex ?? 0,
                        cueDisplayOrder: row.cueDisplayOrder ?? 0,
                        primaryGroupIndex: resolved.primaryGroupIndex,
                        subtitlePath: row.subtitlePath,
                        subtitleFormat: row.subtitleFormat,
                        videoPath: row.videoPath,
                        videoName: row.videoName,
                        displayTitle: resolved.cueContentDisplayTitle,
                        timeRange: resolved.excerpt.timeRange,
                        startMilliseconds: row.startMilliseconds,
                        endMilliseconds: row.endMilliseconds,
                        durationMilliseconds: row.durationMilliseconds,
                        characterWidth: row.characterWidth,
                        content: row.content,
                        cueLines: [row.content],
                        cueGroupLines: resolved.cueGroupLines,
                        cueGroupCueIDs: resolved.cueGroupCueIDs,
                        languages: languages
                    ))
                } else {
                    languages = [.unknown]
                }

                cueIDs.append(row.cueID)
                durationFacets.append(CueDurationFacet(durationMilliseconds: resolved.excerpt.durationMilliseconds))
                durationMilliseconds.append(resolved.excerpt.durationMilliseconds)
                characterFacets.append(CueCharacterFacet(characterCount: resolved.excerpt.characterWidth))
                characterWidths.append(resolved.excerpt.characterWidth)
                languageFacets.append(languages)
                watchStateFacets.append(isValid ? (row.watchState ?? .unwatched) : .unwatched)
                if let cachedFolder = folderPathCache[row.subtitlePath] {
                    folderFacets.append(cachedFolder)
                } else {
                    let folder = (row.subtitlePath as NSString).deletingLastPathComponent
                    folderPathCache[row.subtitlePath] = folder
                    folderFacets.append(folder)
                }
            }

            return ExcerptResidentSnapshot(
                relations: relations,
                resolvedExcerpts: resolvedExcerpts,
                cueContents: cueContents,
                facetSnapshot: CueFacetSnapshot(
                    cueIDs: cueIDs,
                    durationFacets: durationFacets,
                    durationMilliseconds: durationMilliseconds,
                    characterFacets: characterFacets,
                    characterWidths: characterWidths,
                    languageFacets: languageFacets,
                    watchStateFacets: watchStateFacets,
                    folderFacets: folderFacets
                )
            )
        }
    }

    private static let emptyResidentSnapshot = ExcerptResidentSnapshot(
        relations: [],
        resolvedExcerpts: [],
        cueContents: [],
        facetSnapshot: .empty
    )

    private struct SnapshotRow {
        let excerptID: Int64
        let cueID: Int64
        let createdAt: String
        let cueGroupID: Int64?
        let cueEventIndex: Int?
        let cueDisplayOrder: Int?
        let languageMask: Int
        let cueGroupLineCount: Int?
        let videoDuration: Double?
        let subtitleFileID: Int64?
        let subtitlePath: String
        let subtitleFormat: SubtitleFormat
        let videoPath: String
        let videoName: String
        let fallbackDisplayTitle: String
        let tombstoneCueGroupContent: String
        let startMilliseconds: Int
        let endMilliseconds: Int
        let durationMilliseconds: Int
        let characterWidth: Int
        let content: String
        let unavailableReason: ExcerptUnavailableReason?
        let contentChange: ExcerptCueContentChange?
        let watchState: LibraryWatchState?

        init(statement: SQLiteStatement) {
            excerptID = statement.int64Column(0)
            cueID = statement.int64Column(1)
            createdAt = statement.stringColumn(2)
            cueGroupID = statement.nullableInt64Column(3)
            cueEventIndex = statement.nullableIntColumn(4)
            cueDisplayOrder = statement.nullableIntColumn(5)
            languageMask = statement.intColumn(6)
            cueGroupLineCount = statement.nullableIntColumn(7)
            videoDuration = statement.nullableDoubleColumn(8)
            subtitleFileID = statement.nullableInt64Column(9)
            subtitlePath = statement.stringColumn(10)
            subtitleFormat = SubtitleFormat(rawValue: statement.stringColumn(11)) ?? .srt
            videoPath = statement.stringColumn(12)
            videoName = statement.stringColumn(13)
            fallbackDisplayTitle = statement.stringColumn(14)
            tombstoneCueGroupContent = statement.stringColumn(15)
            startMilliseconds = statement.intColumn(16)
            endMilliseconds = statement.intColumn(17)
            durationMilliseconds = statement.intColumn(18)
            characterWidth = statement.intColumn(19)
            content = statement.stringColumn(20)
            unavailableReason = statement.nullableStringColumn(21)
                .flatMap(ExcerptUnavailableReason.init(rawValue:))
            if let prev = statement.nullableStringColumn(22),
               let curr = statement.nullableStringColumn(23) {
                contentChange = ExcerptCueContentChange(previousContent: prev, currentContent: curr)
            } else {
                contentChange = nil
            }
            watchState = statement.nullableStringColumn(24)
                .flatMap(LibraryWatchState.init(rawValue:))
        }
    }

    private struct CueGroupData {
        let cueIDs: [Int64]
        let lines: [String]
        let joinedContent: String
    }

    private func loadSnapshotRows(listID: Int64) throws -> [SnapshotRow] {
        let statement = try database.prepare(
            """
            SELECT s.id, s.cue_id, s.created_at,
                   l.cue_group_id, l.event_index, l.display_order, COALESCE(l.language_mask, 0),
                   g.line_count, vf.duration,
                   sf.id, COALESCE(sf.subtitle_path, t.subtitle_path, ''), COALESCE(sf.format, t.source_format, 'srt'),
                   COALESCE(vf.path, t.video_path, ''), COALESCE(vf.video_name, t.display_title, ''),
                   COALESCE(t.display_title, vf.video_name, ''), COALESCE(t.cue_group_content, t.content, ''),
                   COALESCE(l.start_ms, t.start_ms, 0), COALESCE(l.end_ms, t.end_ms, 0),
                   COALESCE(l.duration_ms, t.duration_ms, 0), COALESCE(l.character_width, t.character_width, 0),
                   COALESCE(l.content, t.content, ''),
                   CASE
                     WHEN l.id IS NULL THEN COALESCE(t.unavailable_reason, 'cue_missing')
                     WHEN sf.id IS NULL THEN 'subtitle_missing'
                     WHEN vf.id IS NULL THEN 'video_missing'
                     ELSE NULL
                   END,
                   n.previous_content, n.current_content, ws.state
            FROM excerpts s
            LEFT JOIN subtitle_cue_lines l ON l.id = s.cue_id
            LEFT JOIN cue_tombstones t ON t.cue_id = s.cue_id
            LEFT JOIN subtitle_files sf ON sf.id = COALESCE(l.subtitle_file_id, t.subtitle_file_id)
            LEFT JOIN subtitle_cue_groups g ON g.id = l.cue_group_id
            LEFT JOIN subtitle_video_matches m ON m.subtitle_file_id = sf.id AND m.is_active = 1
            LEFT JOIN video_files vf ON vf.id = m.video_file_id
            LEFT JOIN library_watch_states ws ON ws.video_file_id = vf.id
            LEFT JOIN cue_change_notices n ON n.cue_id = s.cue_id
            WHERE s.list_id = ?
            ORDER BY s.created_at ASC, s.id ASC;
            """
        )
        try statement.bind(listID, at: 1)
        var rows: [SnapshotRow] = []
        while try statement.step() {
            rows.append(SnapshotRow(statement: statement))
        }
        return rows
    }

    private func displayTitlesBySubtitleFileID(for subtitleFileIDs: [Int64]) throws -> [Int64: String] {
        var titles: [Int64: String] = [:]
        titles.reserveCapacity(subtitleFileIDs.count)
        try database.forEachBatch(of: subtitleFileIDs) { batch, placeholders in
            let statement = try database.prepare(
                """
                SELECT subtitle_file_id, display_title
                FROM subtitle_search_order_rows
                WHERE subtitle_file_id IN (\(placeholders))
                ORDER BY subtitle_file_id ASC, updated_at DESC, subtitle_path ASC;
                """
            )
            try statement.bindValues(batch)
            while try statement.step() {
                let sfID = statement.int64Column(0)
                if titles[sfID] == nil {
                    titles[sfID] = statement.stringColumn(1)
                }
            }
        }
        return titles
    }

    private func cueGroupDataByID(for cueGroupIDs: [Int64]) throws -> [Int64: CueGroupData] {
        var rawByGroupID: [Int64: [(cueID: Int64, content: String)]] = [:]
        rawByGroupID.reserveCapacity(cueGroupIDs.count)
        try database.forEachBatch(of: cueGroupIDs) { batch, placeholders in
            let statement = try database.prepare(
                """
                SELECT cue_group_id, id, content
                FROM subtitle_cue_lines
                WHERE cue_group_id IN (\(placeholders))
                ORDER BY cue_group_id ASC, display_order ASC, event_index ASC, id ASC;
                """
            )
            try statement.bindValues(batch)
            while try statement.step() {
                rawByGroupID[statement.int64Column(0), default: []].append(
                    (cueID: statement.int64Column(1), content: statement.stringColumn(2))
                )
            }
        }
        return rawByGroupID.mapValues { entries in
            let lines = entries.map(\.content)
            return CueGroupData(
                cueIDs: entries.map(\.cueID),
                lines: lines,
                joinedContent: lines.joined(separator: Excerpt.cueGroupContentSeparator)
            )
        }
    }

    private func makeResolvedExcerpt(
        from row: SnapshotRow,
        displayTitles: [Int64: String],
        cueGroupsByID: [Int64: CueGroupData]
    ) -> (
        excerpt: Excerpt,
        cueGroupLines: [String],
        cueGroupCueIDs: [Int64],
        primaryGroupIndex: Int,
        cueContentDisplayTitle: String
    ) {
        let sorDisplayTitle = row.subtitleFileID.flatMap { displayTitles[$0] }
        let cueGroupLines: [String]
        let cueGroupCueIDs: [Int64]
        let primaryGroupIndex: Int
        let cueGroupContent: String
        if let cueGroupID = row.cueGroupID {
            if row.cueGroupLineCount == 1 {
                cueGroupLines = [row.content]
                cueGroupCueIDs = []
                primaryGroupIndex = 0
                cueGroupContent = row.content
            } else if let group = cueGroupsByID[cueGroupID], !group.lines.isEmpty {
                cueGroupLines = group.lines
                cueGroupCueIDs = group.cueIDs
                primaryGroupIndex = group.cueIDs.firstIndex(of: row.cueID) ?? 0
                cueGroupContent = group.joinedContent
            } else {
                cueGroupLines = [row.content]
                cueGroupCueIDs = []
                primaryGroupIndex = 0
                cueGroupContent = row.content
            }
        } else {
            cueGroupLines = []
            cueGroupCueIDs = []
            primaryGroupIndex = 0
            cueGroupContent = row.tombstoneCueGroupContent
        }

        let excerpt = Excerpt(
            id: row.excerptID,
            subtitleFileID: row.subtitleFileID,
            subtitlePath: row.subtitlePath,
            subtitleFormat: row.subtitleFormat,
            videoPath: row.videoPath,
            videoName: row.videoName,
            displayTitle: sorDisplayTitle ?? row.fallbackDisplayTitle,
            startMilliseconds: row.startMilliseconds,
            endMilliseconds: row.endMilliseconds,
            videoDuration: row.videoDuration,
            durationMilliseconds: row.durationMilliseconds,
            characterWidth: row.characterWidth,
            cueEventIndex: row.cueEventIndex,
            cueDisplayOrder: row.cueDisplayOrder,
            content: row.content,
            cueGroupContent: cueGroupContent,
            isValid: row.unavailableReason == nil,
            unavailableReason: row.unavailableReason,
            contentChange: row.contentChange,
            createdAt: row.createdAt
        )
        return (
            excerpt: excerpt,
            cueGroupLines: cueGroupLines,
            cueGroupCueIDs: cueGroupCueIDs,
            primaryGroupIndex: primaryGroupIndex,
            cueContentDisplayTitle: sorDisplayTitle ?? excerpt.displayTitle
        )
    }

    public func excerptRelation(id: Int64) throws -> ExcerptRelation? {
        let statement = try database.prepare(
            """
            SELECT id, list_id, cue_id, created_at
            FROM excerpts
            WHERE id = ?;
            """
        )
        try statement.bind(id, at: 1)
        return try statement.step() ? excerptRelation(from: statement) : nil
    }

    public func excerptRelations(ids: [Int64]) throws -> [ExcerptRelation] {
        var seen = Set<Int64>()
        let orderedIDs = ids.filter { seen.insert($0).inserted }
        var relationsByID: [Int64: ExcerptRelation] = [:]
        try database.forEachBatch(of: orderedIDs) { batch, placeholders in
            let statement = try database.prepare(
                """
                SELECT id, list_id, cue_id, created_at
                FROM excerpts
                WHERE id IN (\(placeholders));
                """
            )
            try statement.bindValues(batch)
            while try statement.step() {
                let relation = excerptRelation(from: statement)
                relationsByID[relation.id] = relation
            }
        }
        return orderedIDs.compactMap { relationsByID[$0] }
    }

    public func existingCueIDs(
        inListID listID: Int64,
        among cueIDs: [Int64]
    ) throws -> Set<Int64> {
        let uniqueCueIDs = Array(Set(cueIDs))
        var existing = Set<Int64>()
        try database.forEachBatch(of: uniqueCueIDs, batchSize: 450) { batch, placeholders in
            let statement = try database.prepare(
                """
                SELECT cue_id
                FROM excerpts
                WHERE list_id = ? AND cue_id IN (\(placeholders));
                """
            )
            try statement.bind(listID, at: 1)
            try statement.bindValues(batch, startingAt: 2)
            while try statement.step() {
                existing.insert(statement.int64Column(0))
            }
        }
        return existing
    }

    public func cueID(forExcerptID excerptID: Int64) throws -> Int64? {
        let statement = try database.prepare("SELECT cue_id FROM excerpts WHERE id = ?;")
        try statement.bind(excerptID, at: 1)
        return try statement.step() ? statement.nullableInt64Column(0) : nil
    }

    /// The Excerpts among `excerptIDs` that are valid now: the same test the
    /// resolved Excerpt's `isValid` makes, a cue that is indexed and not in the
    /// tombstone, on a subtitle matched to a video.
    public func validExcerptIDs(among excerptIDs: [Int64]) throws -> Set<Int64> {
        let uniqueExcerptIDs = Array(Set(excerptIDs))
        var validExcerptIDs = Set<Int64>()
        try database.forEachBatch(of: uniqueExcerptIDs) { batch, placeholders in
            let statement = try database.prepare(
                """
                SELECT s.id
                FROM excerpts s
                JOIN subtitle_cue_lines l ON l.id = s.cue_id
                JOIN subtitle_files sf ON sf.id = l.subtitle_file_id
                JOIN subtitle_video_matches m ON m.subtitle_file_id = sf.id AND m.is_active = 1
                JOIN video_files vf ON vf.id = m.video_file_id
                WHERE s.id IN (\(placeholders));
                """
            )
            try statement.bindValues(batch)
            while try statement.step() {
                validExcerptIDs.insert(statement.int64Column(0))
            }
        }
        return validExcerptIDs
    }

    public func excerpt(
        subtitleFile: URL,
        startMilliseconds: Int,
        endMilliseconds: Int,
        listID requestedListID: Int64? = nil
    ) throws -> Excerpt? {
        guard let listID = try requestedListID ?? firstExcerptListID() else {
            return nil
        }
        let statement = try database.prepare(
            """
            \(Self.resolvedExcerptSelectSQL)
            WHERE s.list_id = ?
              AND sf.subtitle_path = ?
              AND l.start_ms = ?
              AND l.end_ms = ?
            ORDER BY l.display_order DESC, l.event_index DESC, s.id ASC
            LIMIT 1;
            """
        )
        try statement.bind(listID, at: 1)
        try statement.bind(subtitleFile.path, at: 2)
        try statement.bind(max(0, startMilliseconds), at: 3)
        try statement.bind(max(startMilliseconds, endMilliseconds), at: 4)
        return try statement.step() ? excerpt(from: statement) : nil
    }

    public func excerpts(listID requestedListID: Int64? = nil) throws -> [Excerpt] {
        guard let listID = try requestedListID ?? firstExcerptListID() else {
            return []
        }
        let statement = try database.prepare(
            """
            \(Self.resolvedExcerptSelectSQL)
            WHERE s.list_id = ?
            ORDER BY sf.subtitle_path ASC, l.start_ms ASC, l.end_ms ASC, s.id ASC;
            """
        )
        try statement.bind(listID, at: 1)
        var excerpts: [Excerpt] = []
        while try statement.step() {
            excerpts.append(excerpt(from: statement))
        }
        return excerpts
    }

    private func transferExcerpt(
        id: Int64,
        toListID destinationListID: Int64,
        removesSource: Bool
    ) throws -> ExcerptRelation {
        try database.withImmediateTransaction {
            guard let source = try excerptRelation(id: id) else {
                throw ExcerptTransferError.sourceUnavailable
            }
            guard try excerpt(id: id)?.isValid == true else {
                throw ExcerptTransferError.sourceUnavailable
            }
            guard try excerptList(id: destinationListID) != nil else {
                throw ExcerptTransferError.destinationUnavailable
            }
            guard try !excerptRelationExists(
                cueID: source.cueID,
                listID: destinationListID
            ) else {
                throw ExcerptTransferError.destinationAlreadyContainsCue(
                    listID: destinationListID
                )
            }

            let insert = try database.prepare(
                """
                INSERT INTO excerpts(list_id, cue_id, created_at)
                VALUES (?, ?, ?);
                """
            )
            try insert.bind(destinationListID, at: 1)
            try insert.bind(source.cueID, at: 2)
            try insert.bind(source.createdAt, at: 3)
            try insert.run()
            let destinationExcerptID = database.lastInsertRowID()

            if removesSource {
                let delete = try database.prepare("DELETE FROM excerpts WHERE id = ?;")
                try delete.bind(source.id, at: 1)
                try delete.run()
                let sourceEditedAt = try nextMonotonicListTimestamp()
                try setExcerptListEditedAt(sourceEditedAt, forListID: source.listID)
                try setExcerptListEditedAt(ExcerptTimestamp.nextMonotonic(strictlyAfter: sourceEditedAt), forListID: destinationListID)
                try reconcileRecentExcerptPlayback(forListID: source.listID)
            } else {
                try setExcerptListEditedAt(try nextMonotonicListTimestamp(), forListID: destinationListID)
            }

            guard let destination = try excerptRelation(id: destinationExcerptID) else {
                throw SQLiteDatabaseError.stepFailed(
                    "Transferred Excerpt relation could not be loaded"
                )
            }
            return destination
        }
    }

    private func transferExcerpts(
        ids: [Int64],
        toListID destinationListID: Int64,
        removesSource: Bool
    ) throws -> ExcerptBatchTransferResult {
        var seen = Set<Int64>()
        let orderedIDs = ids.filter { seen.insert($0).inserted }
        guard !orderedIDs.isEmpty else {
            throw ExcerptTransferError.sourceUnavailable
        }
        return try database.withImmediateTransaction {
            guard try excerptList(id: destinationListID) != nil else {
                throw ExcerptTransferError.destinationUnavailable
            }
            let sources = try excerptRelations(ids: orderedIDs)
            let validIDs = try validExcerptIDs(among: sources.map(\.id))
            let validSources = sources.filter { validIDs.contains($0.id) }
            guard !validSources.isEmpty else {
                throw ExcerptTransferError.sourceUnavailable
            }
            let existingDestinationCueIDs = try existingCueIDs(
                inListID: destinationListID,
                among: validSources.map(\.cueID)
            )
            var seenCueIDs = existingDestinationCueIDs
            var transferredSources: [ExcerptRelation] = []
            var skippedDuplicateSourceIDs: [Int64] = []
            transferredSources.reserveCapacity(validSources.count)
            for source in validSources {
                if seenCueIDs.insert(source.cueID).inserted {
                    transferredSources.append(source)
                } else {
                    skippedDuplicateSourceIDs.append(source.id)
                }
            }
            guard !transferredSources.isEmpty else {
                throw ExcerptTransferError.destinationAlreadyContainsCue(
                    listID: destinationListID
                )
            }

            for start in stride(from: 0, to: transferredSources.count, by: 250) {
                let batch = transferredSources[start..<min(start + 250, transferredSources.count)]
                let valuesSQL = batch.map { _ in "(?, ?, ?)" }.joined(separator: ", ")
                let insert = try database.prepare(
                    """
                    INSERT INTO excerpts(list_id, cue_id, created_at)
                    VALUES \(valuesSQL);
                    """
                )
                for (offset, source) in batch.enumerated() {
                    let base = Int32(offset * 3)
                    try insert.bind(destinationListID, at: base + 1)
                    try insert.bind(source.cueID, at: base + 2)
                    try insert.bind(source.createdAt, at: base + 3)
                }
                try insert.run()
            }

            if removesSource {
                try deleteExcerpts(ids: transferredSources.map(\.id))
                let sourceEditedAt = try nextMonotonicListTimestamp()
                for listID in Set(transferredSources.map(\.listID)).sorted() {
                    try setExcerptListEditedAt(sourceEditedAt, forListID: listID)
                    try reconcileRecentExcerptPlayback(forListID: listID)
                }
                try setExcerptListEditedAt(ExcerptTimestamp.nextMonotonic(strictlyAfter: sourceEditedAt), forListID: destinationListID)
            } else {
                try setExcerptListEditedAt(try nextMonotonicListTimestamp(), forListID: destinationListID)
            }

            return ExcerptBatchTransferResult(
                transferredSourceIDs: transferredSources.map(\.id),
                transferredCueIDs: transferredSources.map(\.cueID),
                skippedDuplicateSourceIDs: skippedDuplicateSourceIDs
            )
        }
    }

    public func excerptRelationExists(cueID: Int64, listID: Int64) throws -> Bool {
        let statement = try database.prepare(
            """
            SELECT 1
            FROM excerpts
            WHERE list_id = ? AND cue_id = ?
            LIMIT 1;
            """
        )
        try statement.bind(listID, at: 1)
        try statement.bind(cueID, at: 2)
        return try statement.step()
    }

    private func excerpt(from statement: SQLiteStatement) -> Excerpt {
        let unavailableReason = statement.nullableStringColumn(11)
            .flatMap(ExcerptUnavailableReason.init(rawValue:))
        let previousContent = statement.nullableStringColumn(13)
        let currentContent = statement.nullableStringColumn(14)
        let contentChange: ExcerptCueContentChange? = if let previousContent, let currentContent {
            ExcerptCueContentChange(
                previousContent: previousContent,
                currentContent: currentContent
            )
        } else {
            nil
        }
        return Excerpt(
            id: statement.int64Column(0),
            subtitleFileID: statement.nullableInt64Column(16),
            subtitlePath: statement.stringColumn(1),
            subtitleFormat: SubtitleFormat(rawValue: statement.stringColumn(2)) ?? .srt,
            videoPath: statement.stringColumn(3),
            videoName: statement.stringColumn(4),
            displayTitle: statement.stringColumn(15),
            startMilliseconds: statement.intColumn(5),
            endMilliseconds: statement.intColumn(6),
            videoDuration: statement.nullableDoubleColumn(19),
            durationMilliseconds: statement.intColumn(17),
            characterWidth: statement.intColumn(18),
            cueEventIndex: statement.nullableIntColumn(7),
            cueDisplayOrder: statement.nullableIntColumn(8),
            content: statement.stringColumn(9),
            cueGroupContent: statement.stringColumn(10),
            isValid: unavailableReason == nil,
            unavailableReason: unavailableReason,
            contentChange: contentChange,
            createdAt: statement.stringColumn(12)
        )
    }

    private func deleteExcerpts(ids: [Int64]) throws {
        try database.forEachBatch(of: ids) { batch, placeholders in
            let statement = try database.prepare(
                "DELETE FROM excerpts WHERE id IN (\(placeholders));"
            )
            try statement.bindValues(batch)
            try statement.run()
        }
    }

    private func deleteUnreferencedTombstone(cueID: Int64) throws {
        try deleteUnreferencedTombstones(cueIDs: [cueID])
    }

    private func deleteUnreferencedTombstones(cueIDs: [Int64]) throws {
        try database.forEachBatch(of: cueIDs) { batch, placeholders in
            let statement = try database.prepare(
                """
                DELETE FROM cue_tombstones
                WHERE cue_id IN (\(placeholders))
                  AND NOT EXISTS (
                    SELECT 1 FROM excerpts WHERE excerpts.cue_id = cue_tombstones.cue_id
                  );
                """
            )
            try statement.bindValues(batch)
            try statement.run()
        }
    }

    private func excerptRelation(from statement: SQLiteStatement) -> ExcerptRelation {
        ExcerptRelation(
            id: statement.int64Column(0),
            listID: statement.int64Column(1),
            cueID: statement.int64Column(2),
            createdAt: statement.stringColumn(3)
        )
    }

    private func excerptList(from statement: SQLiteStatement) -> ExcerptList {
        ExcerptList(
            id: statement.int64Column(0),
            name: statement.stringColumn(1),
            description: statement.stringColumn(2),
            coverPath: statement.nullableStringColumn(3),
            createdAt: statement.stringColumn(4),
            editedAt: statement.stringColumn(5),
            recentCueID: statement.nullableInt64Column(6),
            recentSortOrder: statement.nullableStringColumn(7),
            recentPlayedAt: statement.nullableStringColumn(8)
        )
    }

    private func nextMonotonicListTimestamp() throws -> String {
        let statement = try database.prepare("SELECT MAX(MAX(created_at, edited_at)) FROM excerpt_lists;")
        let ceiling = try statement.step() ? statement.nullableStringColumn(0) : nil
        return ExcerptTimestamp.nextMonotonic(strictlyAfter: ceiling)
    }

    private func touchExcerptListEditedAt(listID: Int64, explicitDate: Date?) throws {
        let editedAt = if let explicitDate {
            max(try excerptList(id: listID)?.editedAt ?? "", ExcerptTimestamp.format(explicitDate))
        } else {
            try nextMonotonicListTimestamp()
        }
        try setExcerptListEditedAt(editedAt, forListID: listID)
    }

    private func setExcerptListEditedAt(_ editedAt: String, forListID listID: Int64) throws {
        let statement = try database.prepare("UPDATE excerpt_lists SET edited_at = ? WHERE id = ?;")
        try statement.bind(editedAt, at: 1)
        try statement.bind(listID, at: 2)
        try statement.run()
    }

    private func reconcileRecentExcerptPlayback(forListID listID: Int64) throws {
        guard let list = try excerptList(id: listID),
              let recentCueID = list.recentCueID
        else {
            return
        }
        let statement = try database.prepare(
            """
            SELECT 1
            FROM excerpts s
            JOIN subtitle_cue_lines l ON l.id = s.cue_id
            JOIN subtitle_files sf ON sf.id = l.subtitle_file_id
            JOIN subtitle_video_matches m
              ON m.subtitle_file_id = sf.id AND m.is_active = 1
            JOIN video_files vf ON vf.id = m.video_file_id
            WHERE s.list_id = ? AND s.cue_id = ?
            LIMIT 1;
            """
        )
        try statement.bind(listID, at: 1)
        try statement.bind(recentCueID, at: 2)
        if try !statement.step() {
            try clearRecentExcerptCueAnchor(listID: listID)
        }
    }

    private func clearRecentExcerptCueAnchor(listID: Int64) throws {
        let statement = try database.prepare(
            """
            UPDATE excerpt_lists
            SET recent_cue_id = NULL
            WHERE id = ?;
            """
        )
        try statement.bind(listID, at: 1)
        try statement.run()
    }

    private func excerptListNameExists(
        normalizedName: String,
        excludingListID: Int64?
    ) throws -> Bool {
        let statement: SQLiteStatement
        if let excludingListID {
            statement = try database.prepare(
                """
                SELECT 1
                FROM excerpt_lists
                WHERE normalized_name = ? AND id != ?
                LIMIT 1;
                """
            )
            try statement.bind(normalizedName, at: 1)
            try statement.bind(excludingListID, at: 2)
        } else {
            statement = try database.prepare(
                """
                SELECT 1
                FROM excerpt_lists
                WHERE normalized_name = ?
                LIMIT 1;
                """
            )
            try statement.bind(normalizedName, at: 1)
        }
        return try statement.step()
    }

    private static func trimmedListName(_ rawName: String) -> String {
        rawName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func normalizedListName(_ name: String) -> String {
        name
            .precomposedStringWithCanonicalMapping
            .lowercased(with: Locale(identifier: "en_US_POSIX"))
    }

    private static func throwFirstValidationError(
        in validation: ExcerptListValidation
    ) throws {
        if let nameError = validation.nameError {
            throw nameError
        }
        if let descriptionError = validation.descriptionError {
            throw descriptionError
        }
    }

}
