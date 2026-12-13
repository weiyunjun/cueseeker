import Foundation
import Testing
@testable import CueSeekerCore

@Test
func createsFreshDatabaseAtCurrentSchemaVersion() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let result = try DatabaseBootstrap.prepare(at: databaseURL)

    #expect(result.didCreateSchema)
    #expect(try sqliteSchemaVersion(at: databaseURL) == DatabaseBootstrap.currentSchemaVersion)
    #expect(try sqliteSchemaVersion(at: databaseURL) == 74)
    #expect(try sqliteColumnNames(in: "excerpt_lists", databaseURL: databaseURL).contains("edited_at"))
    #expect(try sqliteColumnNames(in: "video_files", databaseURL: databaseURL).contains("hdr_metadata"))
    #expect(try sqliteColumnNames(in: "task_records", databaseURL: databaseURL).contains("is_unread"))
    #expect(try sqliteColumnNames(in: "task_records", databaseURL: databaseURL).contains("video_count"))
    #expect(try sqliteColumnNames(in: "task_records", databaseURL: databaseURL).contains("folder_count"))
    #expect(try sqliteColumnNames(in: "task_records", databaseURL: databaseURL).contains("change_details"))
    #expect(try sqliteColumnNames(in: "library_root_folders", databaseURL: databaseURL).isSuperset(of: [
        "volume_mount_point", "volume_fs_type", "volume_uuid"
    ]))
    #expect(try sqliteIndexExists("idx_subtitle_cue_lines_subtitle_file", databaseURL: databaseURL))
    #expect(try !sqliteTableExists("ass_render_segments", databaseURL: databaseURL))
    #expect(try sqliteTableExists("ass_event_offset_indexes", databaseURL: databaseURL))
    #expect(try sqliteColumnNames(in: "ass_event_offset_indexes", databaseURL: databaseURL) == Set([
        "subtitle_file_id", "algorithm_version", "status", "file_size",
        "modified_at", "encoding", "header_text", "event_count",
        "compressed_events", "indexed_at"
    ]))
    #expect(try sqliteForeignKeyTables(in: "ass_event_offset_indexes", databaseURL: databaseURL) == [
        "subtitle_files"
    ])
}

@Test
func currentSchemaValidationDoesNotMutateStoredData() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    let database = try IndexingDatabase(path: databaseURL)
    let folder = URL(fileURLWithPath: "/Media/Current Schema")
    _ = try database.database.withImmediateTransaction {
        try database.bindSearchPathInCurrentTransaction(folder)
    }

    let result = try DatabaseBootstrap.prepare(at: databaseURL)

    #expect(!result.didCreateSchema)
    #expect(try sqliteSchemaVersion(at: databaseURL) == DatabaseBootstrap.currentSchemaVersion)
    #expect(try sqliteRowCount(in: "search_paths", databaseURL: databaseURL) == 1)
}

@Test
func migratesSchema70To71PreservingExistingTaskRecordsAsRead() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        CREATE TABLE library_root_folders (
            path TEXT NOT NULL PRIMARY KEY,
            created_at TEXT NOT NULL DEFAULT '',
            updated_at TEXT NOT NULL DEFAULT ''
        );
        INSERT INTO library_root_folders (path, created_at, updated_at)
        VALUES ('/Media/Show', '2026-11-20T10:00:00Z', '2026-11-20T10:01:00Z');
        CREATE TABLE task_records (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            kind TEXT NOT NULL,
            file_name TEXT NOT NULL,
            folder_path TEXT NOT NULL,
            item_count INTEGER NOT NULL,
            state TEXT NOT NULL,
            error_message TEXT,
            created_at TEXT NOT NULL,
            state_changed_at TEXT NOT NULL,
            old_paths TEXT,
            new_paths TEXT,
            started_at TEXT,
            failed_count INTEGER NOT NULL DEFAULT 0
        );
        INSERT INTO task_records (
            kind, file_name, folder_path, item_count, state, error_message,
            created_at, state_changed_at, started_at, failed_count
        ) VALUES
            ('anki_export', 'LegacyDone.apkg', '/Exports', 12, 'completed', NULL,
             '2026-11-20T10:00:00Z', '2026-11-20T10:01:00Z', '2026-11-20T10:00:05Z', 0),
            ('index', 'Show', '', 0, 'incomplete', 'Interrupted',
             '2026-11-20T11:00:00Z', '2026-11-20T11:02:00Z', '2026-11-20T11:00:10Z', 0);
        PRAGMA user_version = 70;
        """
    )

    let result = try DatabaseBootstrap.prepare(at: databaseURL)
    #expect(!result.didCreateSchema)
    #expect(try sqliteSchemaVersion(at: databaseURL) == 74)
    #expect(try sqliteColumnNames(in: "task_records", databaseURL: databaseURL).contains("is_unread"))
    #expect(try sqliteColumnNames(in: "task_records", databaseURL: databaseURL).contains("video_count"))
    #expect(try sqliteColumnNames(in: "task_records", databaseURL: databaseURL).contains("folder_count"))
    #expect(try sqliteColumnNames(in: "task_records", databaseURL: databaseURL).contains("change_details"))
    #expect(try sqliteColumnNames(in: "library_root_folders", databaseURL: databaseURL).isSuperset(of: [
        "volume_mount_point", "volume_fs_type", "volume_uuid"
    ]))

    let records = try TaskRecordDatabase(path: databaseURL).records()
    #expect(records.count == 2)
    #expect(records.map(\.fileName) == ["Show", "LegacyDone.apkg"])
    #expect(records.allSatisfy { !$0.isUnread })
    #expect(records.allSatisfy { $0.folderCount == 0 })
    #expect(records.allSatisfy { $0.videoCount == 0 })
    #expect(records.allSatisfy { $0.changeDetails == nil })

    // Running prepare again on migrated v74 is a no-op.
    let secondResult = try DatabaseBootstrap.prepare(at: databaseURL)
    #expect(!secondResult.didCreateSchema)
    #expect(try sqliteSchemaVersion(at: databaseURL) == 74)
}

@Test
func migratesSchema71To72AddingVolumeIdentityAndTaskVideoCount() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        CREATE TABLE library_root_folders (
            path TEXT NOT NULL PRIMARY KEY,
            created_at TEXT NOT NULL DEFAULT '',
            updated_at TEXT NOT NULL DEFAULT ''
        );
        INSERT INTO library_root_folders (path, created_at, updated_at)
        VALUES ('/Volumes/External/Anime', '2026-12-01T00:00:00Z', '2026-12-01T00:00:00Z');
        CREATE TABLE task_records (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            kind TEXT NOT NULL,
            file_name TEXT NOT NULL,
            folder_path TEXT NOT NULL,
            item_count INTEGER NOT NULL,
            state TEXT NOT NULL,
            error_message TEXT,
            created_at TEXT NOT NULL,
            state_changed_at TEXT NOT NULL,
            old_paths TEXT,
            new_paths TEXT,
            started_at TEXT,
            failed_count INTEGER NOT NULL DEFAULT 0,
            is_unread INTEGER NOT NULL DEFAULT 0
        );
        INSERT INTO task_records (
            kind, file_name, folder_path, item_count, state, error_message,
            created_at, state_changed_at, old_paths, started_at, failed_count, is_unread
        ) VALUES (
            'index', 'Anime', '', 4, 'completed', NULL,
            '2026-12-01T00:00:00Z', '2026-12-01T00:01:00Z',
            '/Volumes/External/Anime', '2026-12-01T00:00:05Z', 0, 1
        );
        PRAGMA user_version = 71;
        """
    )

    let result = try DatabaseBootstrap.prepare(at: databaseURL)
    #expect(!result.didCreateSchema)
    #expect(try sqliteSchemaVersion(at: databaseURL) == 74)

    let records = try TaskRecordDatabase(path: databaseURL).records()
    #expect(records.count == 1)
    #expect(records[0].itemCount == 4)
    #expect(records[0].folderCount == 0)
    #expect(records[0].videoCount == 0)
    #expect(records[0].changeDetails == nil)
    #expect(records[0].isUnread)

    let indexingDB = try IndexingDatabase(path: databaseURL)
    #expect(try indexingDB.rootFolderVolumeIdentity(for: URL(fileURLWithPath: "/Volumes/External/Anime")) == nil)

    // Re-running prepare on v74 is idempotent.
    let second = try DatabaseBootstrap.prepare(at: databaseURL)
    #expect(!second.didCreateSchema)
    #expect(try sqliteSchemaVersion(at: databaseURL) == 74)
}

@Test
func migratesSchema72To73BackfillingFolderCountAndAddingChangeDetailsWithoutRedundantWrites() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        CREATE TABLE task_records (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            kind TEXT NOT NULL,
            file_name TEXT NOT NULL,
            folder_path TEXT NOT NULL,
            item_count INTEGER NOT NULL,
            state TEXT NOT NULL,
            error_message TEXT,
            created_at TEXT NOT NULL,
            state_changed_at TEXT NOT NULL,
            old_paths TEXT,
            new_paths TEXT,
            started_at TEXT,
            failed_count INTEGER NOT NULL DEFAULT 0,
            is_unread INTEGER NOT NULL DEFAULT 0,
            video_count INTEGER NOT NULL DEFAULT 0
        );
        INSERT INTO task_records (
            kind, file_name, folder_path, item_count, state, error_message,
            created_at, state_changed_at, old_paths, started_at, failed_count, is_unread, video_count
        ) VALUES (
            'index', 'Anime', '', 5, 'completed', NULL,
            '2026-12-01T00:00:00Z', '2026-12-01T00:01:00Z',
            '/Media/Anime', '2026-12-01T00:00:05Z', 0, 0, 3
        );
        PRAGMA user_version = 72;
        """
    )

    let result = try DatabaseBootstrap.prepare(at: databaseURL)
    #expect(!result.didCreateSchema)
    #expect(try sqliteSchemaVersion(at: databaseURL) == 74)
    #expect(try sqliteColumnNames(in: "task_records", databaseURL: databaseURL).contains("folder_count"))
    #expect(try sqliteColumnNames(in: "task_records", databaseURL: databaseURL).contains("change_details"))

    let records = try TaskRecordDatabase(path: databaseURL).records()
    #expect(records.count == 1)
    #expect(records[0].folderCount == 0)
    #expect(records[0].videoCount == 3)
    #expect(records[0].itemCount == 5)
    #expect(records[0].changeDetails == nil)

    // Subsequent verification on a complete Schema 74 database executes zero write transactions.
    let readOnlyDB = try SQLiteDatabase(path: databaseURL, access: .readOnly)
    let schemaVersionBefore = try readOnlyDB.intPragma("schema_version")
    let didCreateOnReadOnly = try DatabaseBootstrap.prepareSchema(on: readOnlyDB)
    #expect(!didCreateOnReadOnly)
    #expect(try readOnlyDB.intPragma("schema_version") == schemaVersionBefore)
}

@Test
func migratesSchema73To74AddingEditedAtAndBackfillingExistingExcerptLists() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        CREATE TABLE excerpt_lists (
            id INTEGER PRIMARY KEY,
            name TEXT NOT NULL,
            normalized_name TEXT NOT NULL,
            description TEXT NOT NULL DEFAULT '',
            cover_path TEXT,
            created_at TEXT NOT NULL,
            recent_cue_id INTEGER,
            recent_sort_order TEXT,
            recent_played_at TEXT
        );
        CREATE TABLE excerpts (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            list_id INTEGER NOT NULL,
            cue_id INTEGER NOT NULL,
            created_at TEXT NOT NULL,
            UNIQUE(list_id, cue_id),
            FOREIGN KEY(list_id) REFERENCES excerpt_lists(id) ON DELETE CASCADE
        );
        INSERT INTO excerpt_lists(id, name, normalized_name, description, cover_path, created_at) VALUES
            (1, 'Empty', 'empty', '', NULL, '2026-11-01T10:00:00Z'),
            (2, 'Populated', 'populated', '', NULL, '2026-11-01T08:00:00Z'),
            (3, 'NewerListOlderCue', 'newerlistoldercue', '', NULL, '2026-12-01T00:00:00Z');
        INSERT INTO excerpts(list_id, cue_id, created_at) VALUES
            (2, 101, '2026-11-05T12:00:00Z'),
            (2, 102, '2026-11-10T09:00:00Z'),
            (3, 103, '2026-10-01T00:00:00Z');
        PRAGMA user_version = 73;
        """
    )

    let result = try DatabaseBootstrap.prepare(at: databaseURL)
    #expect(!result.didCreateSchema)
    #expect(try sqliteSchemaVersion(at: databaseURL) == 74)
    #expect(try sqliteColumnNames(in: "excerpt_lists", databaseURL: databaseURL).contains("edited_at"))

    let excerptDB = try ExcerptDatabase(path: databaseURL)
    let listsByID = Dictionary(uniqueKeysWithValues: try excerptDB.excerptLists().map { ($0.id, $0) })
    #expect(listsByID[1]?.createdAt == "2026-11-01T10:00:00.000Z")
    #expect(listsByID[1]?.editedAt == "2026-11-01T10:00:00.000Z")
    #expect(listsByID[2]?.createdAt == "2026-11-01T08:00:00.000Z")
    #expect(listsByID[2]?.editedAt == "2026-11-10T09:00:00.000Z")
    #expect(listsByID[3]?.createdAt == "2026-12-01T00:00:00.000Z")
    #expect(listsByID[3]?.editedAt == "2026-12-01T00:00:00.000Z")

    let second = try DatabaseBootstrap.prepare(at: databaseURL)
    #expect(!second.didCreateSchema)
    #expect(try sqliteSchemaVersion(at: databaseURL) == 74)
}

@Test
func freshSchemaReferenceIntegrityTriggersProtectReferencedCuesAndTombstones() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    for trigger in ["protect_referenced_cue_deletion", "protect_referenced_tombstone_deletion"] {
        let sql = try #require(
            try sqliteStringValue(
                at: databaseURL,
                sql: "SELECT sql FROM sqlite_master WHERE type = 'trigger' AND name = '\(trigger)';"
            )
        )
        #expect(sql.contains("FROM excerpts"))
        #expect(!sql.contains("shioris"))
    }

    let indexingDatabase = try IndexingDatabase(path: databaseURL)
    try indexingDatabase.replaceEntries(
        subtitleFile: URL(fileURLWithPath: "/Media/TriggerShow/Episode 1.srt"),
        videoFile: URL(fileURLWithPath: "/Media/TriggerShow/Episode 1.mkv"),
        entries: [databaseTestEntry(text: "Protected cue")]
    )
    let cueID = try #require(
        try SearchDatabase(path: databaseURL).searchPage("Protected", limit: 10).results.first?.entryID
    )
    let excerptDatabase = try ExcerptDatabase(path: databaseURL)
    let list = try excerptDatabase.createExcerptList(name: "Default")
    _ = try excerptDatabase.upsertExcerpt(cueID: cueID, listID: list.id)

    #expect(throws: (any Error).self) {
        try executeDatabaseTestSQLite(
            at: databaseURL,
            "DELETE FROM subtitle_cue_lines WHERE id = \(cueID);"
        )
    }
    #expect(try sqliteRowCount(in: "subtitle_cue_lines", databaseURL: databaseURL) == 1)

    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        INSERT INTO cue_tombstones(
            cue_id, subtitle_file_id, source_format, source_identity_remainder,
            start_time, end_time, start_ms, end_ms, duration_ms, character_width,
            content, cue_group_content, display_title, unavailable_reason,
            tombstoned_at, updated_at
        )
        VALUES (
            \(cueID), 1, 'srt', '',
            '00:00:01,000', '00:00:02,000', 1000, 2000, 1000, 13,
            'Protected cue', 'Protected cue', 'TriggerShow - 01', 'cue_missing',
            '2026-11-18T00:00:00Z', '2026-11-18T00:00:00Z'
        );
        DELETE FROM subtitle_cue_lines WHERE id = \(cueID);
        """
    )
    #expect(try sqliteRowCount(in: "subtitle_cue_lines", databaseURL: databaseURL) == 0)

    #expect(throws: (any Error).self) {
        try executeDatabaseTestSQLite(
            at: databaseURL,
            "DELETE FROM cue_tombstones WHERE cue_id = \(cueID);"
        )
    }
    #expect(try sqliteRowCount(in: "cue_tombstones", databaseURL: databaseURL) == 1)

    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        DELETE FROM excerpts WHERE cue_id = \(cueID);
        DELETE FROM cue_tombstones WHERE cue_id = \(cueID);
        """
    )
    #expect(try sqliteRowCount(in: "cue_tombstones", databaseURL: databaseURL) == 0)
}

@Test
func rejectsUnsupportedLowerSchemaWithoutChangingVersion() throws {
    for version in [32, 33, 69] {
        try expectUnsupportedSchemaVersion(version)
    }
}

@Test
func rejectsNewerSchemaWithoutChangingVersion() throws {
    try expectUnsupportedSchemaVersion(DatabaseBootstrap.currentSchemaVersion + 1)
}

@Test
func readOnlyConnectionDoesNotCreateMissingDatabase() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    #expect(throws: (any Error).self) {
        _ = try IndexingDatabase(path: databaseURL, access: .readOnly)
    }
    #expect(!FileManager.default.fileExists(atPath: databaseURL.path))
}

@Test
func readOnlyConnectionRejectsWrites() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    let database = try IndexingDatabase(path: databaseURL, access: .readOnly)

    #expect(throws: SQLiteDatabaseError.self) {
        _ = try database.bindSearchPathInCurrentTransaction(URL(fileURLWithPath: "/Media/Read Only"))
    }
    #expect(try sqliteRowCount(in: "search_paths", databaseURL: databaseURL) == 0)
}

@Test
func freshSchemaOmitsLegacyPlaybackNavigationTables() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)

    #expect(try sqliteTableExists(
        "playback_navigation_state",
        databaseURL: databaseURL
    ) == false)
    #expect(try sqliteTableExists(
        "playback_navigation_entries",
        databaseURL: databaseURL
    ) == false)
    #expect(try sqliteTableExists(
        "subtitle_cue_line_speakers",
        databaseURL: databaseURL
    ) == false)
    #expect(try sqliteTableExists(
        "ai_chunk_cache_entries",
        databaseURL: databaseURL
    ) == false)
}

@Test
func permanentIdentitySchemaIncludesLibraryRelativePathsAndIDReferences() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)

    let subtitleColumns = try sqliteColumnNames(in: "subtitle_files", databaseURL: databaseURL)
    let videoColumns = try sqliteColumnNames(in: "video_files", databaseURL: databaseURL)
    let searchPathColumns = try sqliteColumnNames(in: "search_paths", databaseURL: databaseURL)

    #expect(subtitleColumns.isSuperset(of: [
        "id", "library_id", "folder_id", "relative_path", "subtitle_path"
    ]))
    #expect(videoColumns.isSuperset(of: [
        "id", "library_id", "folder_id", "relative_path", "path",
        "duration_retry_pending"
    ]))
    #expect(try sqliteColumnNames(in: "subtitle_cue_lines", databaseURL: databaseURL).isSuperset(of: [
        "id", "subtitle_file_id", "source_identity_remainder"
    ]))
    #expect(searchPathColumns.isSuperset(of: [
        "id", "path", "presentation_retry_pending"
    ]))

    // Path and file name are the only identity; nothing else may decide it.
    let retiredColumns: Set<String> = [
        "resource_identity", "content_fingerprint", "binding_state",
        "last_known_path", "last_seen_at", "is_configured",
        "latest_index_token", "published_index_token"
    ]
    #expect(subtitleColumns.isDisjoint(with: retiredColumns))
    #expect(videoColumns.isDisjoint(with: retiredColumns))
    #expect(searchPathColumns.isDisjoint(with: retiredColumns))
    #expect(
        try sqliteColumnNames(in: "library_folders", databaseURL: databaseURL)
            .isDisjoint(with: retiredColumns)
    )
    #expect(try sqliteTableExists("library_folders", databaseURL: databaseURL))
    #expect(try sqliteTableExists("cue_tombstones", databaseURL: databaseURL))
    #expect(try sqliteTableExists("cue_change_notices", databaseURL: databaseURL))
    #expect(try !sqliteTableExists("resource_binding_conflicts", databaseURL: databaseURL))
    #expect(try sqliteColumnNames(in: "folder_covers", databaseURL: databaseURL)
        .contains("folder_id"))
    #expect(try sqliteColumnNames(in: "user_folder_covers", databaseURL: databaseURL)
        .contains("folder_id"))
    #expect(try sqliteColumnNames(in: "library_playback_history", databaseURL: databaseURL).contains("video_file_id"))
    #expect(try sqliteColumnNames(in: "library_watch_states", databaseURL: databaseURL).contains("video_file_id"))
    #expect(try sqliteColumnNames(in: "library_video_rows", databaseURL: databaseURL).isSuperset(of: [
        "video_file_id", "subtitle_file_id"
    ]))
    #expect(try sqliteColumnNames(in: "subtitle_search_order_rows", databaseURL: databaseURL).contains("subtitle_file_id"))
    #expect(try sqliteColumnNames(in: "excerpts", databaseURL: databaseURL) == Set([
        "id", "list_id", "cue_id", "created_at"
    ]))
    #expect(try sqliteForeignKeyTables(in: "excerpts", databaseURL: databaseURL) == [
        "excerpt_lists"
    ])
    #expect(try sqliteTableExists("excerpt_lists", databaseURL: databaseURL))
    #expect(try sqliteColumnNames(in: "excerpt_lists", databaseURL: databaseURL) == Set([
        "id", "name", "normalized_name", "description", "cover_path", "created_at", "edited_at",
        "recent_cue_id", "recent_sort_order", "recent_played_at"
    ]))
}

@Test
func sqliteConnectionsUseBusyTimeoutAndWALMode() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    let sqliteDatabase = try SQLiteDatabase(path: databaseURL)

    #expect(try sqliteDatabase.intPragma("busy_timeout") == Int(SQLiteDatabase.busyTimeoutMilliseconds))
    #expect(try sqliteDatabase.stringPragma("journal_mode").lowercased() == "wal")
    #expect(try sqliteDatabase.intPragma("synchronous") == 1)
    #expect(try sqliteDatabase.intPragma("cache_size") == -SQLiteDatabase.cacheSizeKibibytes)
    #expect(try sqliteDatabase.intPragma("mmap_size") == SQLiteDatabase.mmapSizeBytes)
}

@Test
func freshSchemaCreatesExcerptTablePerformanceIndexes() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)

    #expect(try sqliteIndexExists("idx_excerpts_created_order", databaseURL: databaseURL))
    #expect(try sqliteIndexExists("idx_subtitle_cue_groups_file_time", databaseURL: databaseURL))
}

@Test
func freshSchemaOmitsShioriTagTablesAndIndexes() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)

    #expect(try sqliteTableExists("shiori_tags", databaseURL: databaseURL) == false)
    #expect(try sqliteTableExists("shiori_tag_assignments", databaseURL: databaseURL) == false)
    #expect(try sqliteIndexExists("idx_shiori_tags_name", databaseURL: databaseURL) == false)
    #expect(try sqliteIndexExists("idx_shiori_tag_assignments_tag", databaseURL: databaseURL) == false)
    #expect(try sqliteIndexExists("idx_shiori_tag_assignments_shiori", databaseURL: databaseURL) == false)
}
