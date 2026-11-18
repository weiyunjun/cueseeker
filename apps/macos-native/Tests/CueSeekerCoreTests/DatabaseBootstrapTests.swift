import Foundation
import Testing
@testable import CueSeekerCore

private let cueTombstoneFixtureSchemaSQL = """
    CREATE TABLE cue_tombstones (
        cue_id INTEGER PRIMARY KEY,
        subtitle_file_id INTEGER NOT NULL,
        source_format TEXT NOT NULL,
        source_style TEXT,
        source_identity_remainder TEXT NOT NULL DEFAULT '',
        start_time TEXT NOT NULL,
        end_time TEXT NOT NULL,
        start_ms INTEGER NOT NULL,
        end_ms INTEGER NOT NULL,
        content TEXT NOT NULL,
        cue_group_content TEXT NOT NULL,
        display_title TEXT NOT NULL,
        subtitle_path TEXT,
        video_path TEXT,
        unavailable_reason TEXT NOT NULL,
        tombstoned_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
    );
    """

@Test
func migratesFreshDatabaseToCurrentSchemaVersion() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)

    #expect(try sqliteSchemaVersion(at: databaseURL) == DatabaseBootstrap.currentSchemaVersion)
    #expect(try sqliteSchemaVersion(at: databaseURL) == 70)
    #expect(try sqliteColumnNames(in: "video_files", databaseURL: databaseURL).contains("hdr_metadata"))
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

    try DatabaseBootstrap.prepare(at: databaseURL)

    #expect(try sqliteSchemaVersion(at: databaseURL) == DatabaseBootstrap.currentSchemaVersion)
    #expect(try sqliteRowCount(in: "search_paths", databaseURL: databaseURL) == 1)
}

@Test
func migratesSchema41DanglingExcerptToProtectedTombstone() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        \(preSchema47ExcerptTablesSQL)
        INSERT INTO shioris(id, list_id, cue_id, created_at)
        VALUES (780, 1, 9007505, '2026-08-03T13:27:29Z');
        PRAGMA user_version = 41;
        """
    )

    try DatabaseBootstrap.prepare(at: databaseURL)

    let repaired = try #require(
        try ExcerptDatabase(path: databaseURL).excerpt(id: 780)
    )
    #expect(repaired.unavailableReason == .cueMissing)
    #expect(repaired.content.isEmpty)
    #expect(
        try sqliteStringValue(
            at: databaseURL,
            sql: "SELECT unavailable_reason FROM cue_tombstones WHERE cue_id = 9007505;"
        ) == "cue_missing"
    )
    #expect(
        try sqliteStringValue(
            at: databaseURL,
            sql: "SELECT source_format FROM cue_tombstones WHERE cue_id = 9007505;"
        ) == ""
    )
    #expect(throws: (any Error).self) {
        try executeDatabaseTestSQLite(
            at: databaseURL,
            "DELETE FROM cue_tombstones WHERE cue_id = 9007505;"
        )
    }
    #expect(try sqliteRowCount(in: "cue_tombstones", databaseURL: databaseURL) == 1)
}

@Test
func migratesSchema46ByRenamingShioriTablesToExcerptTables() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        \(preSchema47ExcerptTablesSQL)
        \(DatabaseBootstrap.cueReferenceIntegrityTriggerSQL(excerptTable: "shioris"))
        INSERT INTO shiori_lists(
            id, name, normalized_name, description, cover_path, created_at
        )
        VALUES (2, 'Kept', 'kept', 'Kept description', '/Covers/Shiori/Display/v1/kept.jpg', 'created');
        INSERT INTO shioris(id, list_id, cue_id, created_at)
        VALUES (30, 2, 40, 'saved');
        PRAGMA user_version = 46;
        """
    )

    try DatabaseBootstrap.prepare(at: databaseURL)

    #expect(try sqliteSchemaVersion(at: databaseURL) == DatabaseBootstrap.currentSchemaVersion)
    #expect(try sqliteTableExists("shiori_lists", databaseURL: databaseURL) == false)
    #expect(try sqliteTableExists("shioris", databaseURL: databaseURL) == false)
    #expect(try sqliteForeignKeyTables(in: "excerpts", databaseURL: databaseURL) == [
        "excerpt_lists"
    ])
    for index in [
        "idx_excerpt_lists_normalized_name", "idx_excerpts_list_order",
        "idx_excerpts_cue", "idx_excerpts_created_order"
    ] {
        #expect(try sqliteIndexExists(index, databaseURL: databaseURL))
    }
    for index in [
        "idx_shiori_lists_normalized_name", "idx_shioris_list_order",
        "idx_shioris_cue", "idx_shioris_created_order"
    ] {
        #expect(try sqliteIndexExists(index, databaseURL: databaseURL) == false)
    }
    let list = try #require(try ExcerptDatabase(path: databaseURL).excerptList(id: 2))
    #expect(list.description == "Kept description")
    #expect(list.coverPath == "/Covers/Shiori/Display/v1/kept.jpg")
    #expect(
        try sqliteStringValue(
            at: databaseURL,
            sql: "SELECT created_at FROM excerpts WHERE id = 30 AND list_id = 2 AND cue_id = 40;"
        ) == "saved"
    )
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
}

@Test
func migratesSchema33ExcerptListMetadataWithoutDroppingTheList() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        CREATE TABLE search_paths (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            type TEXT NOT NULL DEFAULT 'local',
            path TEXT NOT NULL UNIQUE,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL
        );
        CREATE TABLE subtitle_files (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            library_id INTEGER,
            relative_path TEXT,
            subtitle_path TEXT NOT NULL UNIQUE,
            format TEXT NOT NULL,
            file_size INTEGER,
            modified_at REAL,
            indexed_at TEXT NOT NULL,
            index_algorithm_version INTEGER NOT NULL DEFAULT 0
        );
        CREATE TABLE video_files (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            library_id INTEGER,
            relative_path TEXT,
            path TEXT NOT NULL UNIQUE,
            video_name TEXT NOT NULL,
            file_size INTEGER,
            modified_at REAL
        );
        CREATE TABLE subtitle_cue_lines (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            subtitle_file_id INTEGER,
            cue_group_id INTEGER,
            event_index INTEGER NOT NULL DEFAULT 0,
            source_format TEXT NOT NULL DEFAULT 'srt',
            source_style TEXT,
            start_time TEXT NOT NULL DEFAULT '',
            end_time TEXT NOT NULL DEFAULT '',
            start_ms INTEGER NOT NULL DEFAULT 0,
            end_ms INTEGER NOT NULL DEFAULT 0,
            content TEXT NOT NULL DEFAULT '',
            display_order INTEGER NOT NULL DEFAULT 0
        );
        CREATE TABLE shiori_lists (
            id INTEGER PRIMARY KEY,
            name TEXT NOT NULL,
            created_at TEXT NOT NULL
        );
        CREATE TABLE shioris (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            list_id INTEGER NOT NULL,
            cue_id INTEGER NOT NULL,
            created_at TEXT NOT NULL,
            UNIQUE(list_id, cue_id),
            FOREIGN KEY(list_id) REFERENCES shiori_lists(id) ON DELETE CASCADE,
            FOREIGN KEY(cue_id) REFERENCES subtitle_cue_lines(id) ON DELETE CASCADE
        );
        CREATE TABLE shiori_tags (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            normalized_name TEXT NOT NULL UNIQUE,
            created_at TEXT NOT NULL
        );
        CREATE TABLE shiori_tag_assignments (
            shiori_id INTEGER NOT NULL,
            tag_id INTEGER NOT NULL,
            created_at TEXT NOT NULL,
            PRIMARY KEY(shiori_id, tag_id),
            FOREIGN KEY(shiori_id) REFERENCES shioris(id) ON DELETE CASCADE,
            FOREIGN KEY(tag_id) REFERENCES shiori_tags(id) ON DELETE CASCADE
        );
        \(identityEraFixtureSchemaSQL)
        CREATE TABLE folder_covers (
            folder_path TEXT PRIMARY KEY,
            cover_path TEXT NOT NULL,
            source_video_file_id INTEGER NOT NULL,
            generated_at TEXT NOT NULL
        );
        CREATE TABLE user_folder_covers (
            folder_path TEXT PRIMARY KEY,
            display_cover_path TEXT NOT NULL,
            updated_at TEXT NOT NULL
        );
        INSERT INTO shiori_lists(id, name, created_at)
        VALUES (1, 'Shiori', '1970-01-01T00:00:00Z');
        PRAGMA user_version = 33;
        """
    )

    try DatabaseBootstrap.prepare(at: databaseURL)

    #expect(try sqliteSchemaVersion(at: databaseURL) == DatabaseBootstrap.currentSchemaVersion)
    #expect(try sqliteColumnNames(in: "excerpt_lists", databaseURL: databaseURL) == Set([
        "id", "name", "normalized_name", "description", "cover_path", "created_at",
        "recent_cue_id", "recent_sort_order", "recent_played_at"
    ]))
    #expect(try sqliteIndexExists(
        "idx_excerpt_lists_normalized_name",
        databaseURL: databaseURL
    ))
    let list = try #require(try ExcerptDatabase(path: databaseURL).excerptLists().first)
    #expect(list.name == "Default")
    #expect(list.description.isEmpty)
    #expect(list.coverPath == nil)
    #expect(list.createdAt == "1970-01-01T00:00:00Z")
}

@Test
func rejectsUnsupportedLowerSchemaWithoutChangingVersion() throws {
    try expectUnsupportedSchemaVersion(32)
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
func migratesSchema38ByDroppingOnlySpeakerAndAICacheStorage() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }
    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        CREATE TABLE subtitle_cue_lines (
            id INTEGER PRIMARY KEY,
            content TEXT NOT NULL
        );
        CREATE TABLE subtitle_cue_group_languages (
            cue_group_id INTEGER NOT NULL,
            language_code TEXT NOT NULL
        );
        CREATE TABLE shioris (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            list_id INTEGER NOT NULL,
            cue_id INTEGER NOT NULL,
            created_at TEXT NOT NULL
        );
        CREATE TABLE shiori_lists (
            id INTEGER PRIMARY KEY,
            name TEXT NOT NULL,
            normalized_name TEXT NOT NULL,
            description TEXT NOT NULL DEFAULT '',
            cover_path TEXT,
            created_at TEXT NOT NULL
        );
        \(cueTombstoneFixtureSchemaSQL)
        CREATE VIRTUAL TABLE subtitle_cue_groups_fts USING fts5(
            content,
            cue_group_id UNINDEXED
        );
        CREATE TABLE subtitle_cue_line_speakers (
            cue_line_id INTEGER NOT NULL,
            cue_group_id INTEGER NOT NULL,
            speaker TEXT NOT NULL,
            speaker_key TEXT NOT NULL,
            PRIMARY KEY(cue_line_id, speaker_key)
        );
        CREATE INDEX idx_subtitle_cue_line_speakers_group
            ON subtitle_cue_line_speakers(cue_group_id, speaker_key);
        CREATE INDEX idx_subtitle_cue_line_speakers_speaker
            ON subtitle_cue_line_speakers(speaker_key, cue_group_id);
        CREATE TABLE ai_chunk_cache_entries (
            id INTEGER PRIMARY KEY,
            normalized_sentence TEXT NOT NULL
        );
        CREATE INDEX idx_ai_chunk_cache_entries_lookup
            ON ai_chunk_cache_entries(normalized_sentence);

        INSERT INTO subtitle_cue_lines(id, content) VALUES (1, 'retained cue');
        INSERT INTO subtitle_cue_group_languages(cue_group_id, language_code)
            VALUES (10, 'ja');
        INSERT INTO shioris(id, list_id, cue_id, created_at) VALUES (20, 1, 1, 'created');
        INSERT INTO subtitle_cue_groups_fts(content, cue_group_id)
            VALUES ('retained search', 10);
        INSERT INTO subtitle_cue_line_speakers(
            cue_line_id, cue_group_id, speaker, speaker_key
        ) VALUES (1, 10, 'legacy', 'legacy');
        INSERT INTO ai_chunk_cache_entries(id, normalized_sentence)
            VALUES (1, 'legacy');
        PRAGMA user_version = 38;
        """
    )

    try DatabaseBootstrap.prepare(at: databaseURL)

    #expect(try sqliteSchemaVersion(at: databaseURL) == DatabaseBootstrap.currentSchemaVersion)
    #expect(try sqliteTableExists("subtitle_cue_line_speakers", databaseURL: databaseURL) == false)
    #expect(try sqliteTableExists("ai_chunk_cache_entries", databaseURL: databaseURL) == false)
    #expect(try sqliteRowCount(in: "subtitle_cue_lines", databaseURL: databaseURL) == 1)
    #expect(try sqliteRowCount(in: "subtitle_cue_group_languages", databaseURL: databaseURL) == 1)
    #expect(try sqliteRowCount(in: "excerpts", databaseURL: databaseURL) == 1)
    #expect(try sqliteRowCount(in: "subtitle_cue_groups_fts", databaseURL: databaseURL) == 1)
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
        "id", "name", "normalized_name", "description", "cover_path", "created_at",
        "recent_cue_id", "recent_sort_order", "recent_played_at"
    ]))
}

@Test
func migratesSchema37RecentExcerptStateWithoutDroppingLists() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }
    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        CREATE TABLE shiori_lists (
            id INTEGER PRIMARY KEY,
            name TEXT NOT NULL,
            normalized_name TEXT NOT NULL,
            description TEXT NOT NULL DEFAULT '',
            cover_path TEXT,
            created_at TEXT NOT NULL
        );
        CREATE TABLE subtitle_cue_lines (
            id INTEGER PRIMARY KEY
        );
        CREATE TABLE shioris (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            list_id INTEGER NOT NULL,
            cue_id INTEGER NOT NULL,
            created_at TEXT NOT NULL
        );
        \(cueTombstoneFixtureSchemaSQL)
        INSERT INTO shiori_lists(
            id, name, normalized_name, description, cover_path, created_at
        )
        VALUES (1, 'Default', 'default', '', NULL, 'created');
        PRAGMA user_version = 37;
        """
    )

    try DatabaseBootstrap.prepare(at: databaseURL)

    #expect(try sqliteSchemaVersion(at: databaseURL) == DatabaseBootstrap.currentSchemaVersion)
    #expect(try sqliteColumnNames(in: "excerpt_lists", databaseURL: databaseURL) == Set([
        "id", "name", "normalized_name", "description", "cover_path", "created_at",
        "recent_cue_id", "recent_sort_order", "recent_played_at"
    ]))
    let list = try #require(try ExcerptDatabase(path: databaseURL).excerptList(id: 1))
    #expect(list.name == "Default")
    #expect(list.recentCueID == nil)
    #expect(list.recentSortOrder == nil)
    #expect(list.recentPlayedAt == nil)
}

@Test
func migratesSchema36AuxiliaryRetryStateAndUnavailableReasons()
    throws
{
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }
    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        CREATE TABLE search_paths (
            id INTEGER PRIMARY KEY
        );
        CREATE TABLE video_files (
            id INTEGER PRIMARY KEY
        );
        CREATE TABLE subtitle_files (
            id INTEGER PRIMARY KEY,
            binding_state TEXT NOT NULL
        );
        CREATE TABLE subtitle_cue_lines (
            id INTEGER PRIMARY KEY
        );
        CREATE TABLE shioris (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            list_id INTEGER NOT NULL,
            cue_id INTEGER NOT NULL,
            created_at TEXT NOT NULL
        );
        \(cueTombstoneFixtureSchemaSQL)
        CREATE TABLE shiori_lists (
            id INTEGER PRIMARY KEY,
            name TEXT NOT NULL,
            normalized_name TEXT NOT NULL,
            description TEXT NOT NULL DEFAULT '',
            cover_path TEXT,
            created_at TEXT NOT NULL
        );
        INSERT INTO subtitle_files(id, binding_state)
        VALUES (10, 'available'), (20, 'missing');
        INSERT INTO cue_tombstones(
            cue_id,
            subtitle_file_id,
            source_format,
            source_identity_remainder,
            start_time,
            end_time,
            start_ms,
            end_ms,
            content,
            cue_group_content,
            display_title,
            unavailable_reason,
            tombstoned_at,
            updated_at
        )
        VALUES
            (1, 10, 'srt', '', '', '', 0, 0, '', '', '',
             'video_and_subtitle_missing', 'created', 'created'),
            (2, 20, 'srt', '', '', '', 0, 0, '', '', '',
             'video_and_subtitle_missing', 'created', 'created');
        PRAGMA user_version = 36;
        """
    )

    try DatabaseBootstrap.prepare(at: databaseURL)

    #expect(
        try sqliteSchemaVersion(at: databaseURL)
            == DatabaseBootstrap.currentSchemaVersion
    )
    #expect(
        try sqliteColumnNames(
            in: "search_paths",
            databaseURL: databaseURL
        ).contains("presentation_retry_pending")
    )
    #expect(
        try sqliteColumnNames(
            in: "video_files",
            databaseURL: databaseURL
        ).contains("duration_retry_pending")
    )
    #expect(
        try sqliteStringValue(
            at: databaseURL,
            sql:
                "SELECT unavailable_reason "
                + "FROM cue_tombstones WHERE cue_id = 1;"
        ) == "cue_missing"
    )
    #expect(
        try sqliteStringValue(
            at: databaseURL,
            sql:
                "SELECT unavailable_reason "
                + "FROM cue_tombstones WHERE cue_id = 2;"
        ) == "subtitle_missing"
    )
}

@Test
func migratesSchema34IdentityFoundationWithoutLosingExcerptsAndRemovesTags() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        CREATE TABLE search_paths (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            type TEXT NOT NULL DEFAULT 'local',
            path TEXT NOT NULL UNIQUE,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL
        );
        CREATE TABLE subtitle_files (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            library_id INTEGER,
            relative_path TEXT,
            subtitle_path TEXT NOT NULL UNIQUE,
            format TEXT NOT NULL,
            file_size INTEGER,
            modified_at REAL,
            indexed_at TEXT NOT NULL,
            index_algorithm_version INTEGER NOT NULL DEFAULT 0
        );
        CREATE TABLE video_files (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            library_id INTEGER,
            relative_path TEXT,
            path TEXT NOT NULL UNIQUE,
            video_name TEXT NOT NULL,
            file_size INTEGER,
            modified_at REAL
        );
        CREATE TABLE subtitle_cue_lines (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            subtitle_file_id INTEGER,
            cue_group_id INTEGER,
            event_index INTEGER NOT NULL DEFAULT 0,
            source_format TEXT NOT NULL DEFAULT 'srt',
            source_style TEXT,
            start_time TEXT NOT NULL DEFAULT '',
            end_time TEXT NOT NULL DEFAULT '',
            start_ms INTEGER NOT NULL DEFAULT 0,
            end_ms INTEGER NOT NULL DEFAULT 0,
            content TEXT NOT NULL DEFAULT '',
            display_order INTEGER NOT NULL DEFAULT 0
        );
        CREATE TABLE shiori_lists (
            id INTEGER PRIMARY KEY,
            name TEXT NOT NULL,
            normalized_name TEXT NOT NULL,
            description TEXT NOT NULL DEFAULT '',
            cover_path TEXT,
            created_at TEXT NOT NULL
        );
        CREATE TABLE shioris (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            list_id INTEGER NOT NULL,
            cue_id INTEGER NOT NULL,
            created_at TEXT NOT NULL,
            UNIQUE(list_id, cue_id),
            FOREIGN KEY(list_id) REFERENCES shiori_lists(id) ON DELETE CASCADE,
            FOREIGN KEY(cue_id) REFERENCES subtitle_cue_lines(id) ON DELETE CASCADE
        );
        CREATE TABLE shiori_tags (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            normalized_name TEXT NOT NULL UNIQUE,
            created_at TEXT NOT NULL
        );
        CREATE TABLE shiori_tag_assignments (
            shiori_id INTEGER NOT NULL,
            tag_id INTEGER NOT NULL,
            created_at TEXT NOT NULL,
            PRIMARY KEY(shiori_id, tag_id),
            FOREIGN KEY(shiori_id) REFERENCES shioris(id) ON DELETE CASCADE,
            FOREIGN KEY(tag_id) REFERENCES shiori_tags(id) ON DELETE CASCADE
        );
        \(identityEraFixtureSchemaSQL)
        CREATE TABLE folder_covers (
            folder_path TEXT PRIMARY KEY,
            cover_path TEXT NOT NULL,
            source_video_file_id INTEGER NOT NULL,
            generated_at TEXT NOT NULL
        );
        CREATE TABLE user_folder_covers (
            folder_path TEXT PRIMARY KEY,
            display_cover_path TEXT NOT NULL,
            updated_at TEXT NOT NULL
        );
        INSERT INTO search_paths(id, path, created_at, updated_at)
        VALUES (9, '/Media', 'created', 'updated');
        INSERT INTO subtitle_files(
            id, library_id, relative_path, subtitle_path, format, indexed_at
        )
        VALUES (10, 9, 'Episode.ass', '/Media/Episode.ass', 'ass', 'indexed');
        INSERT INTO video_files(id, library_id, relative_path, path, video_name)
        VALUES (11, 9, 'Episode.mkv', '/Media/Episode.mkv', 'Episode.mkv');
        INSERT INTO subtitle_cue_lines(id) VALUES (12);
        INSERT INTO shiori_lists(
            id, name, normalized_name, description, cover_path, created_at
        )
        VALUES (1, 'Default', 'default', '', NULL, 'created');
        INSERT INTO shioris(id, list_id, cue_id, created_at)
        VALUES (13, 1, 12, 'created');
        INSERT INTO shiori_tags(id, name, normalized_name, created_at)
        VALUES (14, 'Tag', 'Tag', 'created');
        INSERT INTO shiori_tag_assignments(shiori_id, tag_id, created_at)
        VALUES (13, 14, 'created');
        PRAGMA user_version = 34;
        """
    )

    try DatabaseBootstrap.prepare(at: databaseURL)

    #expect(
        try sqliteSchemaVersion(at: databaseURL)
            == DatabaseBootstrap.currentSchemaVersion
    )
    #expect(try sqliteRowCount(in: "excerpts", databaseURL: databaseURL) == 1)
    #expect(try sqliteTableExists("shiori_tags", databaseURL: databaseURL) == false)
    #expect(try sqliteTableExists("shiori_tag_assignments", databaseURL: databaseURL) == false)
    #expect(try sqliteForeignKeyTables(in: "excerpts", databaseURL: databaseURL) == [
        "excerpt_lists"
    ])
    #expect(try sqliteColumnNames(in: "subtitle_cue_lines", databaseURL: databaseURL)
        .contains("source_identity_remainder"))
}

@Test
func sqliteConnectionsUseBusyTimeoutAndWALMode() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    let database = try DatabaseMaintenanceDatabase(path: databaseURL)
    let sqliteDatabase = try SQLiteDatabase(path: databaseURL)

    #expect(try database.busyTimeoutMilliseconds() == DatabaseMaintenanceDatabase.configuredBusyTimeoutMilliseconds)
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

/// Tables a real pre-43 database always has and that the schema 43 migration
/// touches while it removes the resource identity and binding state machine.
let identityEraFixtureSchemaSQL = """
    CREATE TABLE IF NOT EXISTS subtitle_video_matches (
        subtitle_file_id INTEGER NOT NULL,
        video_file_id INTEGER NOT NULL,
        match_method TEXT NOT NULL DEFAULT 'exact',
        confidence REAL NOT NULL DEFAULT 1.0,
        is_active INTEGER NOT NULL DEFAULT 1,
        PRIMARY KEY(subtitle_file_id, video_file_id)
    );
    CREATE TABLE IF NOT EXISTS library_video_rows (
        video_path TEXT PRIMARY KEY,
        video_file_id INTEGER,
        subtitle_file_id INTEGER,
        display_title TEXT NOT NULL DEFAULT ''
    );
    CREATE TABLE IF NOT EXISTS subtitle_search_order_rows (
        subtitle_path TEXT PRIMARY KEY,
        subtitle_file_id INTEGER
    );
    CREATE TABLE IF NOT EXISTS library_playback_history (
        video_path TEXT PRIMARY KEY,
        video_file_id INTEGER,
        position_ms INTEGER NOT NULL DEFAULT 0,
        duration REAL,
        started_at TEXT,
        completed_at TEXT,
        updated_at TEXT NOT NULL DEFAULT ''
    );
    CREATE TABLE IF NOT EXISTS library_watch_states (
        video_path TEXT PRIMARY KEY,
        video_file_id INTEGER,
        state TEXT NOT NULL DEFAULT 'unwatched',
        updated_at TEXT NOT NULL DEFAULT ''
    );
    CREATE TABLE IF NOT EXISTS subtitle_language_detections (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        subtitle_file_id INTEGER NOT NULL,
        scope TEXT NOT NULL,
        scope_key TEXT
    );
    CREATE TABLE IF NOT EXISTS subtitle_language_detection_codes (
        detection_id INTEGER NOT NULL,
        language_code TEXT NOT NULL
    );
    CREATE TABLE IF NOT EXISTS subtitle_cue_group_languages (
        cue_group_id INTEGER NOT NULL,
        language_code TEXT NOT NULL
    );
    """

@Test
func migratesSchema47ByEncodingFTSRowIDsByFileAndTime() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    let database = try IndexingDatabase(path: databaseURL)
    try database.replaceEntries(
        subtitleFile: URL(fileURLWithPath: "/Media/Alpha.srt"),
        videoFile: URL(fileURLWithPath: "/Media/Alpha.mkv"),
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:05,000",
                endTimecode: "00:00:06,000",
                startMilliseconds: 5_000,
                endMilliseconds: 6_000,
                text: "Later alpha"
            ),
            SubtitleEntry(
                sequenceNumber: 2,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:02,000",
                startMilliseconds: 1_000,
                endMilliseconds: 2_000,
                text: "Earlier alpha"
            )
        ]
    )
    try database.replaceEntries(
        subtitleFile: URL(fileURLWithPath: "/Media/Beta.srt"),
        videoFile: URL(fileURLWithPath: "/Media/Beta.mkv"),
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:03,000",
                endTimecode: "00:00:04,000",
                startMilliseconds: 3_000,
                endMilliseconds: 4_000,
                text: "Only beta"
            )
        ]
    )
    // Give the rows the appended rowids schema 47 left behind, then migrate again.
    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        CREATE TEMP TABLE scrambled AS
            SELECT rowid AS old_rowid, content, cue_group_id FROM subtitle_cue_groups_fts;
        DELETE FROM subtitle_cue_groups_fts;
        INSERT INTO subtitle_cue_groups_fts(rowid, content, cue_group_id)
            SELECT old_rowid + 100000, content, cue_group_id FROM scrambled;
        PRAGMA user_version = 47;
        """
    )

    try DatabaseBootstrap.prepare(at: databaseURL)

    #expect(try sqliteSchemaVersion(at: databaseURL) == DatabaseBootstrap.currentSchemaVersion)
    #expect(try sqliteRowCount(in: "subtitle_cue_groups_fts", databaseURL: databaseURL) == 3)
    #expect(
        try sqliteStringValue(
            at: databaseURL,
            sql: """
            SELECT COUNT(*)
            FROM subtitle_cue_groups_fts f
            JOIN (
                SELECT id,
                       (subtitle_file_id << 24)
                           | ROW_NUMBER() OVER (
                               PARTITION BY subtitle_file_id
                               ORDER BY start_ms ASC, end_ms ASC, id ASC
                           ) AS expected_rowid
                FROM subtitle_cue_groups
            ) g ON g.id = f.cue_group_id
            WHERE f.rowid = g.expected_rowid;
            """
        ) == "3"
    )
    #expect(
        try SearchDatabase(path: databaseURL).searchPage("alpha", limit: 10).results.map(\.content)
            == ["Earlier alpha", "Later alpha"]
    )
}

@Test
func migratesSchema48ByStoringTheLanguageOfEveryCueLine() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    let database = try IndexingDatabase(path: databaseURL)
    try database.replaceCueGroups(
        subtitleFile: URL(fileURLWithPath: "/Media/Styled.ass"),
        videoFile: URL(fileURLWithPath: "/Media/Styled.mkv"),
        format: .ass,
        cueGroups: [
            languageFilterASSCueGroup(
                startMilliseconds: 1_000,
                lines: [(style: "CN", content: "中文上方"), (style: "JP", content: "日本語の下側")]
            ),
            languageFilterASSCueGroup(
                startMilliseconds: 3_000,
                lines: [(style: nil, content: "12345")]
            )
        ],
        languageAnalysis: SubtitleLanguageAnalysis(
            format: .ass,
            fileDetection: nil,
            styleDetections: [
                "CN": SubtitleLanguageDetectionResult(
                    languages: [.simplifiedChinese],
                    confidence: 1,
                    segmentCount: 1,
                    effectiveCharacterCount: 4,
                    distribution: [SubtitleLanguageDistribution(language: .simplifiedChinese, share: 1)]
                ),
                "JP": SubtitleLanguageDetectionResult(
                    languages: [.japanese],
                    confidence: 1,
                    segmentCount: 1,
                    effectiveCharacterCount: 6,
                    distribution: [SubtitleLanguageDistribution(language: .japanese, share: 1)]
                ),
            ],
            cueGroupLanguages: [[.simplifiedChinese, .japanese], []]
        )
    )
    let rowsSQL = """
        SELECT GROUP_CONCAT(cue_id || ':' || language_code, ',')
        FROM (SELECT cue_id, language_code FROM subtitle_cue_line_languages ORDER BY cue_id, language_code);
        """
    let indexedRows = try #require(try sqliteStringValue(at: databaseURL, sql: rowsSQL))
    #expect(indexedRows.split(separator: ",").count == 3)
    #expect(indexedRows.hasSuffix(":unknown"))

    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        DELETE FROM subtitle_cue_line_languages;
        DELETE FROM cue_facet_counts WHERE facet = 'language';
        PRAGMA user_version = 48;
        """
    )

    try DatabaseBootstrap.prepare(at: databaseURL)

    #expect(try sqliteSchemaVersion(at: databaseURL) == DatabaseBootstrap.currentSchemaVersion)
    #expect(try sqliteStringValue(at: databaseURL, sql: rowsSQL) == indexedRows)
    #expect(
        try sqliteStringValue(
            at: databaseURL,
            sql: "SELECT GROUP_CONCAT(value || '=' || cue_count, ',') FROM (SELECT value, cue_count FROM cue_facet_counts WHERE facet = 'language' ORDER BY value);"
        ) == "ja=1,unknown=1,zh-Hans=1"
    )
}

@Test
func migratesSchema49ByCountingTheCuesOfEveryFolder() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    let database = try IndexingDatabase(path: databaseURL)
    for (folder, lineCount) in [("Alpha", 2), ("Beta", 1)] {
        try database.replaceEntries(
            subtitleFile: URL(fileURLWithPath: "/Media/\(folder)/Folder.srt"),
            videoFile: URL(fileURLWithPath: "/Media/\(folder)/Folder.mkv"),
            entries: (0..<lineCount).map { index in
                SubtitleEntry(
                    sequenceNumber: index + 1,
                    startTimecode: "00:00:0\(index),000",
                    endTimecode: "00:00:0\(index),500",
                    startMilliseconds: index * 1_000,
                    endMilliseconds: index * 1_000 + 500,
                    text: "Folder line \(index)"
                )
            }
        )
    }
    let folderCountsSQL = "SELECT GROUP_CONCAT(value || '=' || cue_count, ',') FROM (SELECT value, cue_count FROM cue_facet_counts WHERE facet = 'folder' ORDER BY value);"
    #expect(try sqliteStringValue(at: databaseURL, sql: folderCountsSQL) == "/Media/Alpha=2,/Media/Beta=1")

    // A library indexed before schema 50 has every other count but no folder.
    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        DELETE FROM cue_facet_counts WHERE facet = 'folder';
        PRAGMA user_version = 49;
        """
    )

    try DatabaseBootstrap.prepare(at: databaseURL)

    #expect(try sqliteSchemaVersion(at: databaseURL) == DatabaseBootstrap.currentSchemaVersion)
    #expect(try sqliteStringValue(at: databaseURL, sql: folderCountsSQL) == "/Media/Alpha=2,/Media/Beta=1")
}

@Test
func migratesSchema50ByAddingAudioTrackColumnsWithoutTouchingVideos() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    let database = try IndexingDatabase(path: databaseURL)
    let videoFile = URL(fileURLWithPath: "/Media/Show/Episode.mkv")
    try database.replaceEntries(
        subtitleFile: URL(fileURLWithPath: "/Media/Show/Episode.srt"),
        videoFile: videoFile,
        entries: [databaseTestEntry(text: "Audio tracks")]
    )
    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        ALTER TABLE video_files DROP COLUMN audio_tracks;
        ALTER TABLE video_files DROP COLUMN default_audio_track_index;
        PRAGMA user_version = 50;
        """
    )

    try DatabaseBootstrap.prepare(at: databaseURL)

    #expect(try sqliteSchemaVersion(at: databaseURL) == DatabaseBootstrap.currentSchemaVersion)
    #expect(try sqliteRowCount(in: "video_files", databaseURL: databaseURL) == 1)
    // Not inspected yet: no tracks, and the first track is the default.
    #expect(
        try LibraryDatabase(path: databaseURL).videoAudioTracks(forVideoFile: videoFile)
            == VideoAudioTracks(tracks: [], defaultIndex: 0)
    )
}

@Test
func migratesSchema51ByAddingTheDefaultSubtitleColumnWithoutTouchingVideos() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    let database = try IndexingDatabase(path: databaseURL)
    let videoFile = URL(fileURLWithPath: "/Media/Show/Episode.mkv")
    try database.replaceEntries(
        subtitleFile: URL(fileURLWithPath: "/Media/Show/Episode.srt"),
        videoFile: videoFile,
        entries: [databaseTestEntry(text: "Subtitles")]
    )
    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        ALTER TABLE video_files DROP COLUMN default_subtitle_file_id;
        PRAGMA user_version = 51;
        """
    )

    try DatabaseBootstrap.prepare(at: databaseURL)

    #expect(try sqliteSchemaVersion(at: databaseURL) == DatabaseBootstrap.currentSchemaVersion)
    #expect(try sqliteRowCount(in: "video_files", databaseURL: databaseURL) == 1)
    // No default set: the only subtitle takes effect.
    let subtitles = try #require(try LibraryDatabase(path: databaseURL).videoSubtitles(forVideoFile: videoFile))
    #expect(subtitles.defaultSubtitleFileID == nil)
    #expect(subtitles.effectiveDefault?.subtitlePath == "/Media/Show/Episode.srt")
}

@Test
func migratesSchema54ByAddingFTSCoveringIndexAndLineLanguageMask() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    let database = try IndexingDatabase(path: databaseURL)
    try database.replaceEntries(
        subtitleFile: URL(fileURLWithPath: "/Media/Show/Episode.srt"),
        videoFile: URL(fileURLWithPath: "/Media/Show/Episode.mkv"),
        entries: [databaseTestEntry(text: "大丈夫です")]
    )
    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        DROP INDEX IF EXISTS idx_subtitle_cue_lines_fts_covering;
        ALTER TABLE subtitle_cue_lines DROP COLUMN fts_rowid;
        ALTER TABLE subtitle_cue_lines DROP COLUMN language_mask;
        PRAGMA user_version = 54;
        """
    )

    try DatabaseBootstrap.prepare(at: databaseURL)

    #expect(try sqliteSchemaVersion(at: databaseURL) == DatabaseBootstrap.currentSchemaVersion)
    #expect(try sqliteIndexExists("idx_subtitle_cue_lines_fts_covering", databaseURL: databaseURL))
    let searchPage = try SearchDatabase(path: databaseURL).searchPage("大丈夫", limit: 10)
    #expect(searchPage.totalCount == 1)
    #expect(searchPage.results.first?.content == "大丈夫です")
}

@Test
func migratesSchema55ByRebuildingCharacterFacetCountsWithEastAsianWidthRule() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    let database = try IndexingDatabase(path: databaseURL)
    try database.replaceEntries(
        subtitleFile: URL(fileURLWithPath: "/Media/Show/Episode.srt"),
        videoFile: URL(fileURLWithPath: "/Media/Show/Episode.mkv"),
        entries: [databaseTestEntry(text: "汉字六个字数")] // 6 CJK chars -> old LENGTH=6 (1_to_10), new width=12 (11_to_20)
    )
    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        DELETE FROM cue_facet_counts WHERE facet = 'character';
        INSERT INTO cue_facet_counts(facet, value, cue_count) VALUES ('character', '1_to_10', 1);
        PRAGMA user_version = 55;
        """
    )

    try DatabaseBootstrap.prepare(at: databaseURL)

    #expect(try sqliteSchemaVersion(at: databaseURL) == DatabaseBootstrap.currentSchemaVersion)
    let distribution = try SearchDatabase(path: databaseURL).cueFacetDistribution()
    #expect(distribution.characterCounts == [.elevenToTwenty: 1])
}

@Test
func migratesSchema56ByCreatingVideoTombstonesTable() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        DROP TABLE IF EXISTS video_tombstones;
        PRAGMA user_version = 56;
        """
    )

    try DatabaseBootstrap.prepare(at: databaseURL)

    #expect(try sqliteSchemaVersion(at: databaseURL) == DatabaseBootstrap.currentSchemaVersion)
    #expect(try sqliteTableExists("video_tombstones", databaseURL: databaseURL))
    let columns = try sqliteColumnNames(in: "video_tombstones", databaseURL: databaseURL)
    #expect(
        columns == [
            "video_path",
            "position_ms",
            "duration",
            "watch_state",
            "user_cover_path",
            "default_audio_track_index",
            "tombstoned_at",
            "updated_at"
        ]
    )
}

@Test
func migratesSchema57ByBackfillingCueLineAndTombstoneDurationAndCharacterWidth() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    let database = try IndexingDatabase(path: databaseURL)
    try database.replaceEntries(
        subtitleFile: URL(fileURLWithPath: "/Media/Show/Episode.srt"),
        videoFile: URL(fileURLWithPath: "/Media/Show/Episode.mkv"),
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:03,500",
                startMilliseconds: 1_000,
                endMilliseconds: 3_500,
                text: "  汉字六个字数  "
            )
        ]
    )
    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        DROP INDEX IF EXISTS idx_subtitle_cue_lines_fts_covering;
        ALTER TABLE subtitle_cue_lines DROP COLUMN duration_ms;
        ALTER TABLE subtitle_cue_lines DROP COLUMN character_width;
        ALTER TABLE cue_tombstones DROP COLUMN duration_ms;
        ALTER TABLE cue_tombstones DROP COLUMN character_width;
        CREATE INDEX idx_subtitle_cue_lines_fts_covering
            ON subtitle_cue_lines(fts_rowid, display_order, event_index, id, cue_group_id, start_ms, end_ms, language_mask, content);
        DELETE FROM cue_facet_counts;
        PRAGMA user_version = 57;
        """
    )

    try DatabaseBootstrap.prepare(at: databaseURL)

    #expect(try sqliteSchemaVersion(at: databaseURL) == DatabaseBootstrap.currentSchemaVersion)
    let lineColumns = try sqliteColumnNames(in: "subtitle_cue_lines", databaseURL: databaseURL)
    #expect(lineColumns.contains("duration_ms"))
    #expect(lineColumns.contains("character_width"))
    let tombstoneColumns = try sqliteColumnNames(in: "cue_tombstones", databaseURL: databaseURL)
    #expect(tombstoneColumns.contains("duration_ms"))
    #expect(tombstoneColumns.contains("character_width"))

    let searchDatabase = try SearchDatabase(path: databaseURL)
    let page = try searchDatabase.searchPage("汉字", limit: 10)
    #expect(page.totalCount == 1)
    #expect(page.results.first?.durationMilliseconds == 2_500)
    #expect(page.results.first?.characterWidth == 12)
    #expect(page.facetSnapshot?.characterWidths == [12])

    let distribution = try searchDatabase.cueFacetDistribution()
    #expect(distribution.durationCounts == [.oneToUnderThreeSeconds: 1])
    #expect(distribution.characterCounts == [.elevenToTwenty: 1])
}

@Test
func migratesSchema58ByDroppingASSRenderSegmentsTable() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        CREATE TABLE ass_render_segments (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            subtitle_file_id INTEGER NOT NULL,
            segment_index INTEGER NOT NULL,
            algorithm_version INTEGER NOT NULL DEFAULT 0,
            start_ms INTEGER NOT NULL,
            end_ms INTEGER NOT NULL,
            event_count INTEGER NOT NULL,
            byte_count INTEGER NOT NULL,
            script_text TEXT NOT NULL,
            UNIQUE(subtitle_file_id, segment_index)
        );
        CREATE INDEX idx_ass_render_segments_lookup
            ON ass_render_segments(subtitle_file_id, start_ms, end_ms);
        INSERT INTO ass_render_segments(
            subtitle_file_id, segment_index, algorithm_version,
            start_ms, end_ms, event_count, byte_count, script_text
        )
        VALUES (1, 0, 2, 0, 5000, 10, 256, '[Script Info]');
        PRAGMA user_version = 58;
        """
    )
    #expect(try sqliteTableExists("ass_render_segments", databaseURL: databaseURL))

    try DatabaseBootstrap.prepare(at: databaseURL)

    #expect(try sqliteSchemaVersion(at: databaseURL) == DatabaseBootstrap.currentSchemaVersion)
    #expect(try sqliteSchemaVersion(at: databaseURL) == 70)
    #expect(try sqliteColumnNames(in: "video_files", databaseURL: databaseURL).contains("hdr_metadata"))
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
func schema59UpgradesTo60WithRawCueCountAndVideoBitDepthColumns() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        ALTER TABLE subtitle_files DROP COLUMN raw_cue_count;
        ALTER TABLE video_files DROP COLUMN video_bit_depth;
        ALTER TABLE video_files DROP COLUMN video_pixel_format;
        INSERT INTO video_files (path, video_name, duration_retry_pending)
        VALUES ('/Media/Show/Episode.mkv', 'Episode.mkv', 0);
        PRAGMA user_version = 59;
        """
    )

    try DatabaseBootstrap.prepare(at: databaseURL)

    #expect(try sqliteSchemaVersion(at: databaseURL) == DatabaseBootstrap.currentSchemaVersion)
    let subtitleColumns = try sqliteColumnNames(in: "subtitle_files", databaseURL: databaseURL)
    #expect(subtitleColumns.contains("raw_cue_count"))
    let videoColumns = try sqliteColumnNames(in: "video_files", databaseURL: databaseURL)
    #expect(videoColumns.contains("video_bit_depth"))
    #expect(videoColumns.contains("video_pixel_format"))
    #expect(
        try sqliteStringValue(
            at: databaseURL,
            sql: "SELECT CAST(duration_retry_pending AS TEXT) FROM video_files WHERE path = '/Media/Show/Episode.mkv';"
        ) == "1"
    )
}

@Test
func schema60UpgradesTo61WithTaskRecordStartedAtColumn() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        ALTER TABLE task_records DROP COLUMN started_at;
        INSERT INTO task_records (
            kind, file_name, folder_path, item_count, state,
            error_message, created_at, state_changed_at, old_paths, new_paths
        )
        VALUES (
            'anki_export', 'Deck.apkg', '/Exports', 10, 'completed',
            NULL, '2026-01-01T00:00:00Z', '2026-01-01T00:01:00Z', NULL, NULL
        );
        PRAGMA user_version = 60;
        """
    )

    try DatabaseBootstrap.prepare(at: databaseURL)

    #expect(try sqliteSchemaVersion(at: databaseURL) == DatabaseBootstrap.currentSchemaVersion)
    let columns = try sqliteColumnNames(in: "task_records", databaseURL: databaseURL)
    #expect(columns.contains("started_at"))
    let records = try TaskRecordDatabase(path: databaseURL).records()
    #expect(records.count == 1)
    #expect(records.first?.fileName == "Deck.apkg")
    #expect(records.first?.startedAt == nil)
}

@Test
func schema61UpgradesTo62WithFolderTimestampsBackfilled() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        DROP TABLE library_root_folders;
        ALTER TABLE library_folders DROP COLUMN created_at;
        ALTER TABLE library_folders DROP COLUMN updated_at;
        INSERT INTO search_paths (id, type, path, last_successful_index_at, created_at, updated_at)
        VALUES (1, 'local', '/Media', '2026-01-03T00:00:00Z', '2026-01-01T00:00:00Z', '2026-01-02T00:00:00Z');
        INSERT INTO library_folders (id, library_id, relative_path)
        VALUES (1, 1, 'Show');
        INSERT INTO subtitle_files (library_id, folder_id, relative_path, subtitle_path, format, indexed_at)
        VALUES (1, 1, 'Show/Episode.ass', '/Media/Show/Episode.ass', 'ass', '2026-01-01T12:00:00Z');
        PRAGMA user_version = 61;
        """
    )

    try DatabaseBootstrap.prepare(at: databaseURL)

    #expect(try sqliteSchemaVersion(at: databaseURL) == DatabaseBootstrap.currentSchemaVersion)
    #expect(
        try sqliteStringValue(
            at: databaseURL,
            sql: "SELECT created_at FROM library_root_folders WHERE path = '/Media';"
        ) == "2026-01-01T00:00:00Z"
    )
    #expect(
        try sqliteStringValue(
            at: databaseURL,
            sql: "SELECT updated_at FROM library_root_folders WHERE path = '/Media';"
        ) == "2026-01-03T00:00:00Z"
    )
    #expect(
        try sqliteStringValue(
            at: databaseURL,
            sql: "SELECT created_at FROM library_folders WHERE id = 1;"
        ) == "2026-01-01T12:00:00Z"
    )
    #expect(
        try sqliteStringValue(
            at: databaseURL,
            sql: "SELECT updated_at FROM library_folders WHERE id = 1;"
        ) == "2026-01-03T00:00:00Z"
    )
}

@Test
func schema62UpgradesTo63AndCompactsDatabase() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    let largeText = String(repeating: "あ", count: 8_192)
    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        INSERT INTO search_paths (id, type, path, last_successful_index_at, created_at, updated_at)
        VALUES (1, 'local', '\(largeText)', '2026-01-03T00:00:00Z', '2026-01-01T00:00:00Z', '2026-01-02T00:00:00Z');
        DELETE FROM search_paths WHERE id = 1;
        PRAGMA wal_checkpoint(TRUNCATE);
        PRAGMA user_version = 62;
        """
    )

    let statsBefore = try DatabaseMaintenanceDatabase(
        path: databaseURL,
        access: .readOnly
    ).storageStats()
    #expect(statsBefore.freelistCount > 0)

    try DatabaseBootstrap.prepare(at: databaseURL)

    #expect(try sqliteSchemaVersion(at: databaseURL) == DatabaseBootstrap.currentSchemaVersion)
    let statsAfter = try DatabaseMaintenanceDatabase(
        path: databaseURL,
        access: .readOnly
    ).storageStats()
    #expect(statsAfter.freelistCount == 0)
}

@Test
func schema63UpgradesTo64WithVideoContainerFormatColumn() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        ALTER TABLE video_files DROP COLUMN container_format;
        INSERT INTO video_files (path, video_name, duration_retry_pending)
        VALUES ('/Media/sample.mp4', 'sample.mp4', 0);
        PRAGMA user_version = 63;
        """
    )

    try DatabaseBootstrap.prepare(at: databaseURL)

    #expect(try sqliteSchemaVersion(at: databaseURL) == DatabaseBootstrap.currentSchemaVersion)
    let columns = try sqliteColumnNames(in: "video_files", databaseURL: databaseURL)
    #expect(columns.contains("container_format"))
    #expect(
        try sqliteStringValue(
            at: databaseURL,
            sql: "SELECT CAST(duration_retry_pending AS TEXT) FROM video_files WHERE path = '/Media/sample.mp4';"
        ) == "1"
    )
}

@Test
func schema64UpgradesTo65WithSubtitleEncodingColumn() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        ALTER TABLE subtitle_files DROP COLUMN encoding;
        INSERT INTO subtitle_files (subtitle_path, format, indexed_at)
        VALUES ('/Media/sample.srt', 'srt', '2026-01-01T00:00:00Z');
        PRAGMA user_version = 64;
        """
    )

    try DatabaseBootstrap.prepare(at: databaseURL)

    #expect(try sqliteSchemaVersion(at: databaseURL) == DatabaseBootstrap.currentSchemaVersion)
    let columns = try sqliteColumnNames(in: "subtitle_files", databaseURL: databaseURL)
    #expect(columns.contains("encoding"))
    #expect(
        try sqliteStringValue(
            at: databaseURL,
            sql: "SELECT COALESCE(encoding, 'NULL') FROM subtitle_files WHERE subtitle_path = '/Media/sample.srt';"
        ) == "NULL"
    )
}

@Test
func schema65UpgradesTo66WithTaskRecordFailedCountColumn() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        ALTER TABLE task_records DROP COLUMN failed_count;
        INSERT INTO task_records (kind, file_name, folder_path, item_count, state, error_message, created_at, state_changed_at)
        VALUES
            ('anki_export', 'Completed.apkg', '/Exports', 10, 'completed', NULL, '2026-11-10T00:00:00Z', '2026-11-10T00:00:01Z'),
            ('anki_export', 'Incomplete.apkg', '/Exports', 10, 'incomplete', 'Cancelled by user', '2026-11-10T00:00:00Z', '2026-11-10T00:00:02Z');
        PRAGMA user_version = 65;
        """
    )

    try DatabaseBootstrap.prepare(at: databaseURL)

    #expect(try sqliteSchemaVersion(at: databaseURL) == DatabaseBootstrap.currentSchemaVersion)
    let columns = try sqliteColumnNames(in: "task_records", databaseURL: databaseURL)
    #expect(columns.contains("failed_count"))
    #expect(
        try sqliteStringValue(
            at: databaseURL,
            sql: "SELECT CAST(failed_count AS TEXT) FROM task_records WHERE file_name = 'Completed.apkg';"
        ) == "0"
    )
    #expect(
        try sqliteStringValue(
            at: databaseURL,
            sql: "SELECT CAST(failed_count AS TEXT) FROM task_records WHERE file_name = 'Incomplete.apkg';"
        ) == "10"
    )
}

@Test
func schema66UpgradesTo67PreservingAllLibrariesAndUserStateWithoutScanningMediaFiles() throws {
    let tempSupportRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerSchema67Migration-\(UUID().uuidString)", isDirectory: true)
    defer {
        try? FileManager.default.removeItem(at: tempSupportRoot)
    }

    for environment in ["debug", "release"] {
        let envDir = tempSupportRoot.appendingPathComponent(environment, isDirectory: true)
        try FileManager.default.createDirectory(at: envDir, withIntermediateDirectories: true)
        let databaseURL = envDir.appendingPathComponent("CueSeeker.sqlite")

        try DatabaseBootstrap.prepare(at: databaseURL)
        try executeDatabaseTestSQLite(
            at: databaseURL,
            """
            DROP TABLE ass_event_offset_indexes;

            INSERT INTO search_paths(id, type, path, last_successful_index_at, created_at, updated_at)
            VALUES (1, 'local', '/UnmountedDisk/MediaLibrary', '2026-11-01T00:00:00Z', '2026-10-01T00:00:00Z', '2026-11-01T00:00:00Z');

            INSERT INTO library_root_folders(path, created_at, updated_at)
            VALUES ('/UnmountedDisk/MediaLibrary', '2026-10-01T00:00:00Z', '2026-11-01T00:00:00Z');

            INSERT INTO library_folders(id, library_id, relative_path, created_at, updated_at)
            VALUES (10, 1, 'Anime Show', '2026-10-01T00:00:00Z', '2026-11-01T00:00:00Z');

            INSERT INTO video_files(id, library_id, folder_id, relative_path, path, video_name, display_title, file_size, modified_at, duration)
            VALUES (100, 1, 10, 'Anime Show/EP01.mkv', '/UnmountedDisk/MediaLibrary/Anime Show/EP01.mkv', 'EP01.mkv', 'Anime Show - 01', 104857600, 1700000000.0, 1440.0);

            INSERT INTO subtitle_files(id, library_id, folder_id, relative_path, subtitle_path, format, file_size, modified_at, raw_cue_count, encoding, indexed_at, index_algorithm_version)
            VALUES (200, 1, 10, 'Anime Show/EP01.ass', '/UnmountedDisk/MediaLibrary/Anime Show/EP01.ass', 'ass', 52428800, 1700000000.0, 50000, 'UTF-8', '2026-11-01T00:00:00Z', \(SubtitleCueIndexingRules.algorithmVersion));

            INSERT INTO subtitle_video_matches(subtitle_file_id, video_file_id, match_method, confidence, is_active)
            VALUES (200, 100, 'same-directory-basename', 1.0, 1);

            INSERT INTO subtitle_cue_groups(id, subtitle_file_id, subtitle_path, seq, start_time, end_time, start_ms, end_ms, time_range, search_content, line_count)
            VALUES (300, 200, '/UnmountedDisk/MediaLibrary/Anime Show/EP01.ass', 1, '0:00:01.00', '0:00:03.00', 1000, 3000, '00:01 - 00:03', '時は来た', 1);

            INSERT INTO subtitle_cue_lines(id, subtitle_file_id, cue_group_id, fts_rowid, language_mask, event_index, source_format, source_style, start_time, end_time, start_ms, end_ms, duration_ms, character_width, content, display_order)
            VALUES (400, 200, 300, 1, 2, 0, 'ass', 'Default', '0:00:01.00', '0:00:03.00', 1000, 3000, 2000, 8, '時は来た', 0);

            INSERT INTO excerpt_lists(id, name, normalized_name, description, cover_path, created_at)
            VALUES (1, 'Default', 'default', 'Kept list', '/Covers/list.jpg', '2026-10-02T00:00:00Z');

            INSERT INTO excerpts(id, list_id, cue_id, created_at)
            VALUES (500, 1, 400, '2026-10-03T00:00:00Z');

            INSERT INTO library_playback_history(video_file_id, position_ms, duration, started_at, updated_at)
            VALUES (100, 125000, 1440.0, '2026-10-04T00:00:00Z', '2026-10-04T00:10:00Z');

            INSERT INTO library_watch_states(video_file_id, state, updated_at)
            VALUES (100, 'watching', '2026-10-04T00:10:00Z');

            INSERT INTO user_video_covers(video_file_id, display_cover_path, updated_at)
            VALUES (100, '/Covers/custom_video.jpg', '2026-10-05T00:00:00Z');

            INSERT INTO user_folder_covers(folder_path, folder_id, display_cover_path, updated_at)
            VALUES ('/UnmountedDisk/MediaLibrary/Anime Show', 10, '/Covers/custom_folder.jpg', '2026-10-05T00:00:00Z');

            INSERT INTO task_records(id, kind, file_name, folder_path, item_count, state, created_at, state_changed_at, failed_count)
            VALUES (600, 'anki_export', 'Anime.apkg', '/Exports', 5, 'completed', '2026-10-06T00:00:00Z', '2026-10-06T00:01:00Z', 0);

            PRAGMA user_version = 66;
            """
        )

        let bootstrapResult = try DatabaseBootstrap.prepare(at: databaseURL)

        #expect(!bootstrapResult.didCreateSchema)
        #expect(try sqliteSchemaVersion(at: databaseURL) == DatabaseBootstrap.currentSchemaVersion)
        #expect(try sqliteTableExists("ass_event_offset_indexes", databaseURL: databaseURL))
        #expect(try sqliteRowCount(in: "ass_event_offset_indexes", databaseURL: databaseURL) == 0)

        // All indexed media, Excerpts, watch states, covers, and task records survive untouched.
        #expect(try sqliteRowCount(in: "search_paths", databaseURL: databaseURL) == 1)
        #expect(try sqliteRowCount(in: "video_files", databaseURL: databaseURL) == 1)
        #expect(try sqliteRowCount(in: "subtitle_files", databaseURL: databaseURL) == 1)
        #expect(try sqliteRowCount(in: "subtitle_cue_lines", databaseURL: databaseURL) == 1)
        #expect(try sqliteRowCount(in: "excerpts", databaseURL: databaseURL) == 1)
        #expect(try sqliteRowCount(in: "library_playback_history", databaseURL: databaseURL) == 1)
        #expect(try sqliteRowCount(in: "library_watch_states", databaseURL: databaseURL) == 1)
        #expect(try sqliteRowCount(in: "user_video_covers", databaseURL: databaseURL) == 1)
        #expect(try sqliteRowCount(in: "user_folder_covers", databaseURL: databaseURL) == 1)
        #expect(try sqliteRowCount(in: "task_records", databaseURL: databaseURL) == 1)

        // Pre-upgrade ASS subtitle cleanly reports offset index unavailable until Index runs.
        let playbackDB = try PlaybackSubtitleDatabase(path: databaseURL)
        let preIndexedSubtitleURL = URL(fileURLWithPath: "/UnmountedDisk/MediaLibrary/Anime Show/EP01.ass")
        let validated = try playbackDB.validatedASSEventOffsetIndex(
            forSubtitleFile: preIndexedSubtitleURL,
            actualFileSize: 52_428_800,
            actualModifiedAt: Date(timeIntervalSince1970: 1_700_000_000.0)
        )
        #expect(validated == nil)
    }
}

@Test
func schema67UpgradesTo68WithSubtitleFileCueLineIndexAndUsesIndexForCounts() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        DROP INDEX IF EXISTS idx_subtitle_cue_lines_subtitle_file;
        INSERT INTO subtitle_files(id, subtitle_path, format, raw_cue_count, indexed_at)
        VALUES (1, '/Media/ep01.ass', 'ass', 10, '2026-11-14T00:00:00Z');
        INSERT INTO subtitle_cue_groups(
            id, subtitle_file_id, subtitle_path, seq, start_time, end_time, start_ms, end_ms, search_content
        ) VALUES (1, 1, '/Media/ep01.ass', 1, '0:00:01.00', '0:00:02.00', 1000, 2000, 'line');
        INSERT INTO subtitle_cue_lines(
            id, subtitle_file_id, cue_group_id, fts_rowid, language_mask, event_index,
            source_format, start_time, end_time, start_ms, end_ms, content, display_order
        ) VALUES (1, 1, 1, 1, 1, 0, 'ass', '0:00:01.00', '0:00:02.00', 1000, 2000, 'line', 0);
        PRAGMA user_version = 67;
        """
    )
    #expect(try !sqliteIndexExists("idx_subtitle_cue_lines_subtitle_file", databaseURL: databaseURL))

    let bootstrapResult = try DatabaseBootstrap.prepare(at: databaseURL)
    #expect(!bootstrapResult.didCreateSchema)
    #expect(try sqliteSchemaVersion(at: databaseURL) == DatabaseBootstrap.currentSchemaVersion)
    #expect(try sqliteIndexExists("idx_subtitle_cue_lines_subtitle_file", databaseURL: databaseURL))
    #expect(try sqliteRowCount(in: "subtitle_cue_lines", databaseURL: databaseURL) == 1)

    let sqliteDB = try SQLiteDatabase(path: databaseURL, access: .readOnly)
    let planStatement = try sqliteDB.prepare(
        """
        EXPLAIN QUERY PLAN
        SELECT subtitle_file_id, COUNT(*)
        FROM subtitle_cue_lines
        WHERE subtitle_file_id IN (1)
        GROUP BY subtitle_file_id;
        """
    )
    var planDetails: [String] = []
    while try planStatement.step() {
        planDetails.append(planStatement.stringColumn(3))
    }
    #expect(planDetails.joined(separator: " | ").contains("idx_subtitle_cue_lines_subtitle_file"))
}

@Test
func schema68UpgradesTo69WithHDRMetadataColumnAndPendingProbe() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        ALTER TABLE video_files DROP COLUMN hdr_metadata;
        INSERT INTO search_paths (id, type, path, created_at, updated_at)
        VALUES (1, 'local', '/Media', '2026-11-14T00:00:00Z', '2026-11-14T00:00:00Z');
        INSERT INTO video_files (id, library_id, path, video_name, duration, duration_retry_pending)
        VALUES (1, 1, '/Media/ep01.mkv', 'ep01.mkv', 120.0, 0);
        PRAGMA user_version = 68;
        """
    )

    let result = try DatabaseBootstrap.prepare(at: databaseURL)
    #expect(!result.didCreateSchema)
    #expect(try sqliteSchemaVersion(at: databaseURL) == DatabaseBootstrap.currentSchemaVersion)
    let columns = try sqliteColumnNames(in: "video_files", databaseURL: databaseURL)
    #expect(columns.contains("hdr_metadata"))
    #expect(
        try sqliteStringValue(
            at: databaseURL,
            sql: "SELECT CAST(duration_retry_pending AS TEXT) FROM video_files WHERE id = 1;"
        ) == "1"
    )
    #expect(
        try sqliteStringValue(
            at: databaseURL,
            sql: "SELECT COALESCE(hdr_metadata, '<NULL>') FROM video_files WHERE id = 1;"
        ) == "<NULL>"
    )
}

@Test
func schema69UpgradesTo70RebuildingSingleCharacterFTSWithoutScanningMediaFiles() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    let indexed = try IndexingDatabase(path: databaseURL)
    try indexed.replaceEntries(
        subtitleFile: URL(fileURLWithPath: "/UnmountedDisk/Show/EP01.srt"),
        videoFile: URL(fileURLWithPath: "/UnmountedDisk/Show/EP01.mkv"),
        entries: [
            SubtitleEntry(sequenceNumber: 1, startTimecode: "00:00:01,000", endTimecode: "00:00:02,000", startMilliseconds: 1_000, endMilliseconds: 2_000, text: "真的吗 我还什么都…"),
            SubtitleEntry(sequenceNumber: 2, startTimecode: "00:00:03,000", endTimecode: "00:00:04,000", startMilliseconds: 3_000, endMilliseconds: 4_000, text: "1〜2週間くらい"),
            SubtitleEntry(sequenceNumber: 3, startTimecode: "00:00:05,000", endTimecode: "00:00:06,000", startMilliseconds: 5_000, endMilliseconds: 6_000, text: "３万円くらいなら。"),
            SubtitleEntry(sequenceNumber: 4, startTimecode: "00:00:07,000", endTimecode: "00:00:08,000", startMilliseconds: 7_000, endMilliseconds: 8_000, text: "ｓｕｍｉｍｉの初華"),
            SubtitleEntry(sequenceNumber: 5, startTimecode: "00:00:09,000", endTimecode: "00:00:10,000", startMilliseconds: 9_000, endMilliseconds: 10_000, text: "睦は　Ｐａｓｔｅｌ＊Ｐａｌｅｔｔｅｓでしたっけ"),
            SubtitleEntry(sequenceNumber: 6, startTimecode: "00:00:11,000", endTimecode: "00:00:12,000", startMilliseconds: 11_000, endMilliseconds: 12_000, text: "这首曲子是拉威尔的「Ma Mère l'Oye」"),
            SubtitleEntry(sequenceNumber: 7, startTimecode: "00:00:13,000", endTimecode: "00:00:14,000", startMilliseconds: 13_000, endMilliseconds: 14_000, text: "ありがとう"),
            SubtitleEntry(sequenceNumber: 8, startTimecode: "00:00:15,000", endTimecode: "00:00:16,000", startMilliseconds: 15_000, endMilliseconds: 16_000, text: "He said \"hello\" to me."),
        ]
    )
    let bilingualGroup = SubtitleCueGroup(
        sequenceNumber: nil,
        startTimecode: "0:00:20.00",
        endTimecode: "0:00:22.00",
        startMilliseconds: 20_000,
        endMilliseconds: 22_000,
        searchContent: "我要退出CRYCHIC\nＣＲＹＣＨＩＣを辞めさせていただきますわ",
        cueLines: [
            testCueLine(eventIndex: 0, startMilliseconds: 20_000, endMilliseconds: 22_000, content: "我要退出CRYCHIC", displayOrder: 0),
            testCueLine(eventIndex: 1, startMilliseconds: 20_000, endMilliseconds: 22_000, content: "ＣＲＹＣＨＩＣを辞めさせていただきますわ", displayOrder: 1),
        ]
    )
    try indexed.replaceCueGroups(
        subtitleFile: URL(fileURLWithPath: "/UnmountedDisk/Show/EP02.ass"),
        videoFile: URL(fileURLWithPath: "/UnmountedDisk/Show/EP02.mkv"),
        format: .ass,
        cueGroups: [bilingualGroup]
    )
    let firstCueID = try #require(
        try SearchDatabase(path: databaseURL).searchPage("3万円", limit: 10).results.first?.entryID
    )
    let excerptDB = try ExcerptDatabase(path: databaseURL)
    _ = try excerptDB.createExcerptList(name: "Default")
    _ = try excerptDB.upsertExcerpt(cueID: firstCueID)

    // Simulate legacy schema 69 FTS table (default unicode61 tokenizer and old rows).
    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        DROP TABLE subtitle_cue_groups_fts;
        CREATE VIRTUAL TABLE subtitle_cue_groups_fts USING fts5(content, cue_group_id UNINDEXED);
        INSERT INTO subtitle_cue_groups_fts(rowid, content, cue_group_id)
            SELECT (subtitle_file_id << 24) | ROW_NUMBER() OVER (
                PARTITION BY subtitle_file_id ORDER BY start_ms ASC, end_ms ASC, id ASC
            ), search_content, id
            FROM subtitle_cue_groups;
        PRAGMA user_version = 69;
        """
    )

    let result = try DatabaseBootstrap.prepare(at: databaseURL)
    #expect(!result.didCreateSchema)
    #expect(try sqliteSchemaVersion(at: databaseURL) == 70)
    #expect(
        try sqliteStringValue(
            at: databaseURL,
            sql: "SELECT sql FROM sqlite_schema WHERE type = 'table' AND name = 'subtitle_cue_groups_fts';"
        )?.contains("unicode61 remove_diacritics 0 categories 'L* N* P* S* M*'") == true
    )
    #expect(try sqliteRowCount(in: "excerpts", databaseURL: databaseURL) == 1)
    #expect(
        try sqliteStringValue(
            at: databaseURL,
            sql: "SELECT CAST(MIN(index_algorithm_version) AS TEXT) FROM subtitle_files;"
        ) == "\(SubtitleCueIndexingRules.algorithmVersion)"
    )

    let search = try SearchDatabase(path: databaseURL)
    #expect(try search.searchPage("...", limit: 10).results.map(\.content) == ["真的吗 我还什么都…"])
    #expect(try search.searchPage("~", limit: 10).results.map(\.content) == ["1〜2週間くらい"])
    #expect(try search.searchPage("3", limit: 10).results.map(\.content) == ["３万円くらいなら。"])
    #expect(try search.searchPage("sumimi", limit: 10).results.map(\.content) == ["ｓｕｍｉｍｉの初華"])
    #expect(try search.searchPage("Pastel*Palettes", limit: 10).results.map(\.content) == ["睦は　Ｐａｓｔｅｌ＊Ｐａｌｅｔｔｅｓでしたっけ"])
    #expect(try search.searchPage("Mère", limit: 10).results.map(\.content) == ["这首曲子是拉威尔的「Ma Mère l'Oye」"])
    #expect(try search.searchPage("Mere", limit: 10).results.isEmpty)
    #expect(try search.searchPage("ありかとう", limit: 10).results.isEmpty)
    #expect(try search.searchPage("\"hello\"", limit: 10).results.map(\.content) == ["He said \"hello\" to me."])
    #expect(try search.searchPage("退出 辞め", limit: 10).results.isEmpty)
}

