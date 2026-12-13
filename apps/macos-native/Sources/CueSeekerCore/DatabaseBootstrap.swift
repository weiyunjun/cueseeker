import Foundation

public enum DatabaseBootstrapError: Error, Equatable, CustomStringConvertible {
    case unsupportedSchemaVersion(found: Int, supported: Int)

    public var description: String {
        switch self {
        case .unsupportedSchemaVersion(let found, let supported):
            "Unsupported database schema version \(found); this build supports schema \(supported)."
        }
    }
}

public struct DatabaseBootstrapResult: Equatable, Sendable {
    public let didCreateSchema: Bool

    public init(didCreateSchema: Bool) {
        self.didCreateSchema = didCreateSchema
    }
}

public enum DatabaseBootstrap {
    public static let currentSchemaVersion = 74

    @discardableResult
    public static func prepare(at path: URL) throws -> DatabaseBootstrapResult {
        let database = try SQLiteDatabase(path: path, access: .readWrite)
        let didCreateSchema = try prepareSchema(on: database)
        return DatabaseBootstrapResult(didCreateSchema: didCreateSchema)
    }

    private static func schemaVersion(in database: SQLiteDatabase) throws -> Int {
        let statement = try database.prepare("PRAGMA user_version")
        guard try statement.step() else {
            return 0
        }
        return statement.intColumn(0)
    }
}

extension DatabaseBootstrap {
    static func prepareSchema(on database: SQLiteDatabase) throws -> Bool {
        let previousVersion = try schemaVersion(in: database)
        switch previousVersion {
        case DatabaseBootstrap.currentSchemaVersion:
            AppLogger.shared.debug(
                .database,
                "Database schema verified",
                details: "schema_version=\(previousVersion)"
            )
            return false
        case 70:
            try migrateSchema70To71(on: database)
            try migrateSchema71To72(on: database)
            try migrateSchema72To73(on: database)
            try migrateSchema73To74(on: database)
            return false
        case 71:
            try migrateSchema71To72(on: database)
            try migrateSchema72To73(on: database)
            try migrateSchema73To74(on: database)
            return false
        case 72:
            try migrateSchema72To73(on: database)
            try migrateSchema73To74(on: database)
            return false
        case 73:
            try migrateSchema73To74(on: database)
            return false
        case 0:
            break
        default:
            AppLogger.shared.error(
                .database,
                "Unsupported database schema version",
                details: "found=\(previousVersion) supported=\(DatabaseBootstrap.currentSchemaVersion)"
            )
            throw DatabaseBootstrapError.unsupportedSchemaVersion(
                found: previousVersion,
                supported: DatabaseBootstrap.currentSchemaVersion
            )
        }

        try database.withImmediateTransaction {
            try database.execute(
                """
                CREATE TABLE IF NOT EXISTS search_paths (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    type TEXT NOT NULL DEFAULT 'local',
                    path TEXT NOT NULL UNIQUE,
                    last_successful_index_at TEXT,
                    presentation_retry_pending INTEGER NOT NULL DEFAULT 0,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS library_root_folders (
                    path TEXT PRIMARY KEY,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL,
                    volume_mount_point TEXT,
                    volume_fs_type TEXT,
                    volume_uuid TEXT
                );

                CREATE TABLE IF NOT EXISTS library_folders (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    library_id INTEGER NOT NULL,
                    relative_path TEXT NOT NULL,
                    created_at TEXT NOT NULL DEFAULT '',
                    updated_at TEXT NOT NULL DEFAULT '',
                    UNIQUE(library_id, relative_path),
                    FOREIGN KEY(library_id) REFERENCES search_paths(id)
                );
                """
            )

            let excerptSchemaSQL = """
                CREATE TABLE IF NOT EXISTS excerpt_lists (
                    id INTEGER PRIMARY KEY,
                    name TEXT NOT NULL,
                    normalized_name TEXT NOT NULL,
                    description TEXT NOT NULL DEFAULT '',
                    cover_path TEXT,
                    created_at TEXT NOT NULL,
                    edited_at TEXT NOT NULL DEFAULT '',
                    recent_cue_id INTEGER,
                    recent_sort_order TEXT,
                    recent_played_at TEXT
                );

                CREATE UNIQUE INDEX IF NOT EXISTS idx_excerpt_lists_normalized_name
                    ON excerpt_lists(normalized_name);

                CREATE TABLE IF NOT EXISTS excerpts (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    list_id INTEGER NOT NULL,
                    cue_id INTEGER NOT NULL,
                    created_at TEXT NOT NULL,
                    UNIQUE(list_id, cue_id),
                    FOREIGN KEY(list_id) REFERENCES excerpt_lists(id) ON DELETE CASCADE
                );

                CREATE INDEX IF NOT EXISTS idx_excerpts_list_order
                    ON excerpts(list_id, created_at DESC, id DESC);

                CREATE INDEX IF NOT EXISTS idx_excerpts_cue
                    ON excerpts(cue_id);

                CREATE INDEX IF NOT EXISTS idx_excerpts_created_order
                    ON excerpts(created_at DESC, id DESC);
                """

            try database.execute(
            """
            CREATE TABLE IF NOT EXISTS subtitle_files (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                library_id INTEGER,
                folder_id INTEGER,
                relative_path TEXT,
                subtitle_path TEXT NOT NULL UNIQUE,
                format TEXT NOT NULL,
                file_size INTEGER,
                modified_at REAL,
                raw_cue_count INTEGER,
                encoding TEXT,
                indexed_at TEXT NOT NULL,
                index_algorithm_version INTEGER NOT NULL DEFAULT 0,
                FOREIGN KEY(library_id) REFERENCES search_paths(id),
                FOREIGN KEY(folder_id) REFERENCES library_folders(id)
            );

            CREATE TABLE IF NOT EXISTS video_files (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                library_id INTEGER,
                folder_id INTEGER,
                relative_path TEXT,
                path TEXT NOT NULL UNIQUE,
                video_name TEXT NOT NULL,
                display_title TEXT,
                file_size INTEGER,
                modified_at REAL,
                duration REAL,
                duration_retry_pending INTEGER NOT NULL DEFAULT 0,
                video_width INTEGER,
                video_height INTEGER,
                frame_rate REAL,
                video_codec TEXT,
                video_bit_depth INTEGER,
                video_pixel_format TEXT,
                container_format TEXT,
                hdr_metadata TEXT,
                audio_codec TEXT,
                audio_tracks TEXT,
                default_audio_track_index INTEGER NOT NULL DEFAULT 0,
                default_subtitle_file_id INTEGER,
                native_video_candidate INTEGER,
                native_audio_candidate INTEGER,
                native_compatibility_reason TEXT,
                native_failure_reason TEXT,
                compatibility_evaluated_at TEXT,
                FOREIGN KEY(library_id) REFERENCES search_paths(id),
                FOREIGN KEY(folder_id) REFERENCES library_folders(id)
            );

            CREATE TABLE IF NOT EXISTS subtitle_video_matches (
                subtitle_file_id INTEGER NOT NULL,
                video_file_id INTEGER NOT NULL,
                match_method TEXT NOT NULL,
                confidence REAL NOT NULL,
                is_active INTEGER NOT NULL DEFAULT 1,
                PRIMARY KEY(subtitle_file_id, video_file_id),
                FOREIGN KEY(subtitle_file_id) REFERENCES subtitle_files(id) ON DELETE CASCADE,
                FOREIGN KEY(video_file_id) REFERENCES video_files(id) ON DELETE CASCADE
            );

            CREATE TABLE IF NOT EXISTS subtitle_cue_groups (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                subtitle_file_id INTEGER NOT NULL,
                subtitle_path TEXT NOT NULL,
                seq INTEGER,
                start_time TEXT NOT NULL,
                end_time TEXT NOT NULL,
                start_ms INTEGER NOT NULL,
                end_ms INTEGER NOT NULL,
                time_range TEXT NOT NULL DEFAULT '',
                search_content TEXT NOT NULL,
                line_count INTEGER NOT NULL DEFAULT 1,
                FOREIGN KEY(subtitle_file_id) REFERENCES subtitle_files(id) ON DELETE CASCADE
            );

            CREATE TABLE IF NOT EXISTS subtitle_cue_lines (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                subtitle_file_id INTEGER,
                cue_group_id INTEGER NOT NULL,
                fts_rowid INTEGER NOT NULL DEFAULT 0,
                language_mask INTEGER NOT NULL DEFAULT 0,
                event_index INTEGER NOT NULL,
                source_format TEXT NOT NULL,
                source_style TEXT,
                source_layer INTEGER,
                source_identity_remainder TEXT NOT NULL DEFAULT '',
                start_time TEXT NOT NULL,
                end_time TEXT NOT NULL,
                start_ms INTEGER NOT NULL,
                end_ms INTEGER NOT NULL,
                duration_ms INTEGER NOT NULL DEFAULT 0,
                character_width INTEGER NOT NULL DEFAULT 0,
                content TEXT NOT NULL,
                display_x REAL,
                display_y REAL,
                display_order INTEGER NOT NULL,
                FOREIGN KEY(subtitle_file_id) REFERENCES subtitle_files(id),
                FOREIGN KEY(cue_group_id) REFERENCES subtitle_cue_groups(id) ON DELETE CASCADE
            );

            CREATE TABLE IF NOT EXISTS cue_tombstones (
                cue_id INTEGER PRIMARY KEY,
                subtitle_file_id INTEGER NOT NULL,
                source_format TEXT NOT NULL,
                source_style TEXT,
                source_identity_remainder TEXT NOT NULL DEFAULT '',
                start_time TEXT NOT NULL,
                end_time TEXT NOT NULL,
                start_ms INTEGER NOT NULL,
                end_ms INTEGER NOT NULL,
                duration_ms INTEGER NOT NULL DEFAULT 0,
                character_width INTEGER NOT NULL DEFAULT 0,
                content TEXT NOT NULL,
                cue_group_content TEXT NOT NULL,
                display_title TEXT NOT NULL,
                subtitle_path TEXT,
                video_path TEXT,
                unavailable_reason TEXT NOT NULL,
                tombstoned_at TEXT NOT NULL,
                updated_at TEXT NOT NULL
            );

            CREATE INDEX IF NOT EXISTS idx_cue_tombstones_subtitle
                ON cue_tombstones(subtitle_file_id, cue_id);

            CREATE TABLE IF NOT EXISTS cue_change_notices (
                cue_id INTEGER PRIMARY KEY,
                previous_content TEXT NOT NULL,
                current_content TEXT NOT NULL,
                changed_at TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS subtitle_playback_finish_metadata (
                subtitle_file_id INTEGER PRIMARY KEY,
                subtitle_path TEXT NOT NULL UNIQUE,
                algorithm_version INTEGER NOT NULL,
                primary_styles_json TEXT NOT NULL,
                primary_style_last_end_ms INTEGER,
                last_subtitle_end_ms INTEGER,
                indexed_at TEXT NOT NULL,
                FOREIGN KEY(subtitle_file_id) REFERENCES subtitle_files(id) ON DELETE CASCADE
            );

            CREATE INDEX IF NOT EXISTS idx_subtitle_files_subtitle_path
                ON subtitle_files(subtitle_path);

            CREATE INDEX IF NOT EXISTS idx_subtitle_cue_groups_subtitle_path
                ON subtitle_cue_groups(subtitle_path);

            CREATE INDEX IF NOT EXISTS idx_subtitle_cue_groups_start_ms
                ON subtitle_cue_groups(start_ms);

            CREATE INDEX IF NOT EXISTS idx_subtitle_cue_groups_file_time
                ON subtitle_cue_groups(subtitle_file_id, start_ms, end_ms, id);

            CREATE INDEX IF NOT EXISTS idx_subtitle_cue_lines_subtitle_file
                ON subtitle_cue_lines(subtitle_file_id);

            CREATE INDEX IF NOT EXISTS idx_subtitle_cue_lines_group_order
                ON subtitle_cue_lines(cue_group_id, display_order, event_index);

            CREATE INDEX IF NOT EXISTS idx_subtitle_cue_lines_fts_covering
                ON subtitle_cue_lines(fts_rowid, display_order, event_index, id, cue_group_id, start_ms, end_ms, duration_ms, character_width, language_mask, content);

            CREATE INDEX IF NOT EXISTS idx_subtitle_playback_finish_metadata_path
                ON subtitle_playback_finish_metadata(subtitle_path);

            \(subtitleCueGroupsFTSTableSQL)

            CREATE TABLE IF NOT EXISTS subtitle_language_manifests (
                subtitle_file_id INTEGER PRIMARY KEY,
                algorithm_version INTEGER NOT NULL,
                detection_count INTEGER NOT NULL,
                cue_group_count INTEGER NOT NULL,
                analyzed_at TEXT NOT NULL,
                FOREIGN KEY(subtitle_file_id) REFERENCES subtitle_files(id) ON DELETE CASCADE
            );

            CREATE TABLE IF NOT EXISTS subtitle_language_detections (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                subtitle_file_id INTEGER NOT NULL,
                scope TEXT NOT NULL,
                scope_key TEXT NOT NULL DEFAULT '',
                algorithm_version INTEGER NOT NULL,
                confidence REAL NOT NULL,
                confidence_band TEXT NOT NULL,
                segment_count INTEGER NOT NULL,
                effective_character_count INTEGER NOT NULL,
                detected_at TEXT NOT NULL,
                UNIQUE(subtitle_file_id, scope, scope_key),
                FOREIGN KEY(subtitle_file_id) REFERENCES subtitle_files(id) ON DELETE CASCADE
            );

            CREATE TABLE IF NOT EXISTS subtitle_language_detection_codes (
                detection_id INTEGER NOT NULL,
                language_code TEXT NOT NULL,
                PRIMARY KEY(detection_id, language_code),
                FOREIGN KEY(detection_id) REFERENCES subtitle_language_detections(id) ON DELETE CASCADE
            );

            CREATE TABLE IF NOT EXISTS subtitle_language_detection_distribution (
                detection_id INTEGER NOT NULL,
                language_code TEXT NOT NULL,
                share REAL NOT NULL,
                rank INTEGER NOT NULL,
                PRIMARY KEY(detection_id, language_code),
                FOREIGN KEY(detection_id) REFERENCES subtitle_language_detections(id) ON DELETE CASCADE
            );

            CREATE TABLE IF NOT EXISTS subtitle_cue_group_languages (
                cue_group_id INTEGER NOT NULL,
                language_code TEXT NOT NULL,
                PRIMARY KEY(cue_group_id, language_code),
                FOREIGN KEY(cue_group_id) REFERENCES subtitle_cue_groups(id) ON DELETE CASCADE
            );

            \(cueLineLanguagesTableSQL)

            CREATE INDEX IF NOT EXISTS idx_subtitle_language_detections_lookup
                ON subtitle_language_detections(subtitle_file_id, scope, scope_key);

            CREATE INDEX IF NOT EXISTS idx_subtitle_cue_group_languages_language
                ON subtitle_cue_group_languages(language_code, cue_group_id);

            CREATE TABLE IF NOT EXISTS ass_font_reference_manifests (
                subtitle_file_id INTEGER PRIMARY KEY,
                algorithm_version INTEGER NOT NULL,
                referenced_font_count INTEGER NOT NULL,
                extracted_at TEXT NOT NULL,
                FOREIGN KEY(subtitle_file_id) REFERENCES subtitle_files(id) ON DELETE CASCADE
            );

            CREATE TABLE IF NOT EXISTS ass_font_references (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                subtitle_file_id INTEGER NOT NULL,
                font_name TEXT NOT NULL,
                source_location TEXT NOT NULL,
                occurrence_count INTEGER NOT NULL,
                first_occurrence_order INTEGER NOT NULL,
                algorithm_version INTEGER NOT NULL,
                UNIQUE(subtitle_file_id, font_name, source_location, algorithm_version),
                FOREIGN KEY(subtitle_file_id) REFERENCES subtitle_files(id) ON DELETE CASCADE
            );

            CREATE INDEX IF NOT EXISTS idx_ass_font_references_lookup
                ON ass_font_references(subtitle_file_id, algorithm_version, first_occurrence_order);

            CREATE TABLE IF NOT EXISTS ass_font_resources (
                subtitle_file_id INTEGER PRIMARY KEY,
                video_file_id INTEGER NOT NULL,
                status TEXT NOT NULL,
                fonts_directory TEXT,
                resource_signature TEXT NOT NULL,
                error_message TEXT,
                prepared_at TEXT NOT NULL,
                FOREIGN KEY(subtitle_file_id) REFERENCES subtitle_files(id) ON DELETE CASCADE,
                FOREIGN KEY(video_file_id) REFERENCES video_files(id) ON DELETE CASCADE
            );

            \(assEventOffsetIndexesTableSQL)

            CREATE TABLE IF NOT EXISTS library_playback_history (
                video_file_id INTEGER PRIMARY KEY,
                position_ms INTEGER NOT NULL,
                duration REAL,
                started_at TEXT,
                completed_at TEXT,
                updated_at TEXT NOT NULL,
                FOREIGN KEY(video_file_id) REFERENCES video_files(id) ON DELETE CASCADE
            );

            CREATE TABLE IF NOT EXISTS library_watch_states (
                video_file_id INTEGER PRIMARY KEY,
                state TEXT NOT NULL,
                updated_at TEXT NOT NULL,
                FOREIGN KEY(video_file_id) REFERENCES video_files(id) ON DELETE CASCADE
            );

            CREATE TABLE IF NOT EXISTS library_video_rows (
                video_path TEXT PRIMARY KEY,
                video_file_id INTEGER,
                subtitle_file_id INTEGER,
                video_name TEXT NOT NULL,
                duration REAL,
                subtitle_path TEXT NOT NULL,
                subtitle_format TEXT NOT NULL,
                folder_path TEXT NOT NULL,
                folder_title TEXT NOT NULL,
                display_title TEXT NOT NULL,
                file_extension TEXT NOT NULL,
                folder_order INTEGER NOT NULL,
                video_order INTEGER NOT NULL,
                updated_at TEXT NOT NULL,
                FOREIGN KEY(video_file_id) REFERENCES video_files(id),
                FOREIGN KEY(subtitle_file_id) REFERENCES subtitle_files(id)
            );

            CREATE INDEX IF NOT EXISTS idx_library_video_rows_scope
                ON library_video_rows(subtitle_path);

            CREATE INDEX IF NOT EXISTS idx_library_video_rows_order
                ON library_video_rows(folder_order, video_order);

            CREATE INDEX IF NOT EXISTS idx_library_video_rows_folder_path
                ON library_video_rows(folder_path);

            CREATE TABLE IF NOT EXISTS video_covers (
                video_file_id INTEGER PRIMARY KEY,
                cover_path TEXT NOT NULL,
                display_cover_path TEXT,
                display_profile_version INTEGER,
                source_time_ms INTEGER NOT NULL,
                score REAL,
                algorithm_version INTEGER NOT NULL,
                generated_file_size INTEGER,
                generated_duration REAL,
                status TEXT NOT NULL,
                error_message TEXT,
                generated_at TEXT NOT NULL,
                FOREIGN KEY(video_file_id) REFERENCES video_files(id) ON DELETE CASCADE
            );

            CREATE INDEX IF NOT EXISTS idx_video_covers_status
                ON video_covers(status);

            CREATE TABLE IF NOT EXISTS folder_covers (
                folder_path TEXT PRIMARY KEY,
                folder_id INTEGER,
                cover_path TEXT NOT NULL,
                source_video_file_id INTEGER NOT NULL,
                generated_at TEXT NOT NULL,
                FOREIGN KEY(folder_id) REFERENCES library_folders(id),
                FOREIGN KEY(source_video_file_id) REFERENCES video_files(id) ON DELETE CASCADE
            );

            CREATE INDEX IF NOT EXISTS idx_folder_covers_source_video
                ON folder_covers(source_video_file_id);

            CREATE UNIQUE INDEX IF NOT EXISTS idx_folder_covers_folder_id
                ON folder_covers(folder_id)
                WHERE folder_id IS NOT NULL;

            CREATE TABLE IF NOT EXISTS user_video_covers (
                video_file_id INTEGER PRIMARY KEY,
                display_cover_path TEXT NOT NULL,
                updated_at TEXT NOT NULL,
                FOREIGN KEY(video_file_id) REFERENCES video_files(id) ON DELETE CASCADE
            );

            CREATE TABLE IF NOT EXISTS user_folder_covers (
                folder_path TEXT PRIMARY KEY,
                folder_id INTEGER,
                display_cover_path TEXT NOT NULL,
                updated_at TEXT NOT NULL,
                FOREIGN KEY(folder_id) REFERENCES library_folders(id)
            );

            CREATE UNIQUE INDEX IF NOT EXISTS idx_user_folder_covers_folder_id
                ON user_folder_covers(folder_id)
                WHERE folder_id IS NOT NULL;

            CREATE TABLE IF NOT EXISTS subtitle_search_order_rows (
                subtitle_path TEXT PRIMARY KEY,
                subtitle_file_id INTEGER,
                folder_path TEXT NOT NULL,
                folder_title TEXT NOT NULL,
                subtitle_file_name TEXT NOT NULL,
                display_title TEXT NOT NULL,
                folder_order INTEGER NOT NULL,
                file_order INTEGER NOT NULL,
                updated_at TEXT NOT NULL,
                FOREIGN KEY(subtitle_file_id) REFERENCES subtitle_files(id)
            );

            CREATE INDEX IF NOT EXISTS idx_subtitle_search_order_rows_order
                ON subtitle_search_order_rows(folder_order, file_order, subtitle_path);

            CREATE INDEX IF NOT EXISTS idx_subtitle_search_order_rows_file_id
                ON subtitle_search_order_rows(subtitle_file_id);

            CREATE TABLE IF NOT EXISTS cue_facet_counts (
                facet TEXT NOT NULL,
                value TEXT NOT NULL,
                cue_count INTEGER NOT NULL CHECK(cue_count >= 0),
                PRIMARY KEY(facet, value)
            );

            \(excerptSchemaSQL)

            \(taskRecordSchemaSQL)

            \(videoTombstonesTableSQL)

            \(cueReferenceIntegrityTriggerSQL)

            """
            )

            try database.execute("PRAGMA user_version = \(DatabaseBootstrap.currentSchemaVersion);")
        }

        AppLogger.shared.info(
            .database,
            "Database schema created",
            details: "schema_version=\(DatabaseBootstrap.currentSchemaVersion)"
        )
        return true
    }

    private static func columnNames(
        of table: String,
        in database: SQLiteDatabase
    ) throws -> Set<String> {
        var names = Set<String>()
        let statement = try database.prepare("PRAGMA table_info(\(table));")
        while try statement.step() {
            names.insert(statement.stringColumn(1))
        }
        return names
    }

    private static func migrateSchema70To71(on database: SQLiteDatabase) throws {
        try database.withImmediateTransaction {
            let taskColumns = try columnNames(of: "task_records", in: database)
            if !taskColumns.isEmpty && !taskColumns.contains("is_unread") {
                try database.execute(
                    "ALTER TABLE task_records ADD COLUMN is_unread INTEGER NOT NULL DEFAULT 0;"
                )
            }
            try database.execute("PRAGMA user_version = 71;")
        }
        AppLogger.shared.info(
            .database,
            "Database schema migrated",
            details: "from=70 to=71"
        )
    }

    private static func migrateSchema71To72(on database: SQLiteDatabase) throws {
        try database.withImmediateTransaction {
            let rootColumns = try columnNames(of: "library_root_folders", in: database)
            if !rootColumns.isEmpty {
                for column in ["volume_mount_point", "volume_fs_type", "volume_uuid"]
                where !rootColumns.contains(column) {
                    try database.execute(
                        "ALTER TABLE library_root_folders ADD COLUMN \(column) TEXT;"
                    )
                }
            }

            let taskColumns = try columnNames(of: "task_records", in: database)
            if !taskColumns.isEmpty {
                for column in ["video_count", "folder_count"]
                where !taskColumns.contains(column) {
                    try database.execute(
                        "ALTER TABLE task_records ADD COLUMN \(column) INTEGER NOT NULL DEFAULT 0;"
                    )
                }
            }

            try database.execute("PRAGMA user_version = 72;")
        }
        AppLogger.shared.info(
            .database,
            "Database schema migrated",
            details: "from=71 to=72"
        )
    }

    private static func migrateSchema72To73(on database: SQLiteDatabase) throws {
        try database.withImmediateTransaction {
            let taskColumns = try columnNames(of: "task_records", in: database)
            if !taskColumns.isEmpty {
                if !taskColumns.contains("folder_count") {
                    try database.execute(
                        "ALTER TABLE task_records ADD COLUMN folder_count INTEGER NOT NULL DEFAULT 0;"
                    )
                }
                if !taskColumns.contains("change_details") {
                    try database.execute(
                        "ALTER TABLE task_records ADD COLUMN change_details TEXT;"
                    )
                }
            }

            try database.execute("PRAGMA user_version = 73;")
        }
        AppLogger.shared.info(
            .database,
            "Database schema migrated",
            details: "from=72 to=73"
        )
    }

    private static func migrateSchema73To74(on database: SQLiteDatabase) throws {
        try database.withImmediateTransaction {
            let excerptListColumns = try columnNames(of: "excerpt_lists", in: database)
            if !excerptListColumns.isEmpty {
                if !excerptListColumns.contains("edited_at") {
                    try database.execute(
                        "ALTER TABLE excerpt_lists ADD COLUMN edited_at TEXT NOT NULL DEFAULT '';"
                    )
                }
                try database.execute(
                    """
                    UPDATE excerpt_lists
                    SET edited_at = MAX(
                        created_at,
                        COALESCE(
                            (SELECT MAX(s.created_at) FROM excerpts s WHERE s.list_id = excerpt_lists.id),
                            created_at
                        )
                    )
                    WHERE edited_at = '';
                    UPDATE excerpt_lists
                    SET created_at = CASE WHEN LENGTH(created_at) = 20 AND substr(created_at, 20, 1) = 'Z' THEN substr(created_at, 1, 19) || '.000Z' ELSE created_at END,
                        edited_at = CASE WHEN LENGTH(edited_at) = 20 AND substr(edited_at, 20, 1) = 'Z' THEN substr(edited_at, 1, 19) || '.000Z' ELSE edited_at END;
                    """
                )
            }

            try database.execute("PRAGMA user_version = 74;")
        }
        AppLogger.shared.info(
            .database,
            "Database schema migrated",
            details: "from=73 to=74"
        )
    }

    static let subtitleCueGroupsFTSTableSQL = """
        CREATE VIRTUAL TABLE IF NOT EXISTS subtitle_cue_groups_fts USING fts5(
            content,
            cue_group_id UNINDEXED,
            tokenize="unicode61 remove_diacritics 0 categories 'L* N* P* S* M*'"
        );
        """

    /// The task queue's history. Written by `TaskRecordDatabase`; see its
    /// documentation for why progress is not a column.
    static let taskRecordSchemaSQL = """
        CREATE TABLE IF NOT EXISTS task_records (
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
            video_count INTEGER NOT NULL DEFAULT 0,
            folder_count INTEGER NOT NULL DEFAULT 0,
            change_details TEXT
        );
        """

    static let videoTombstonesTableSQL = """
        CREATE TABLE IF NOT EXISTS video_tombstones (
            video_path TEXT PRIMARY KEY,
            position_ms INTEGER NOT NULL DEFAULT 0,
            duration REAL,
            watch_state TEXT NOT NULL DEFAULT 'unwatched',
            user_cover_path TEXT,
            default_audio_track_index INTEGER NOT NULL DEFAULT 0,
            tombstoned_at TEXT NOT NULL,
            updated_at TEXT NOT NULL
        );
        """

    static let cueLineLanguagesTableSQL = """
        CREATE TABLE IF NOT EXISTS subtitle_cue_line_languages (
            cue_id INTEGER NOT NULL,
            language_code TEXT NOT NULL,
            PRIMARY KEY(cue_id, language_code),
            FOREIGN KEY(cue_id) REFERENCES subtitle_cue_lines(id) ON DELETE CASCADE
        );
        """

    static let assEventOffsetIndexesTableSQL = """
        CREATE TABLE IF NOT EXISTS ass_event_offset_indexes (
            subtitle_file_id INTEGER PRIMARY KEY,
            algorithm_version INTEGER NOT NULL,
            status TEXT NOT NULL,
            file_size INTEGER,
            modified_at REAL,
            encoding TEXT,
            header_text TEXT,
            event_count INTEGER NOT NULL DEFAULT 0,
            compressed_events BLOB,
            indexed_at TEXT NOT NULL,
            FOREIGN KEY(subtitle_file_id) REFERENCES subtitle_files(id) ON DELETE CASCADE
        );
        """

    /// Refuses to delete a Cue, or its Tombstone, while an Excerpt still refers
    /// to it.
    static let cueReferenceIntegrityTriggerSQL = """
        CREATE TRIGGER IF NOT EXISTS protect_referenced_cue_deletion
        BEFORE DELETE ON subtitle_cue_lines
        WHEN EXISTS (
               SELECT 1 FROM excerpts WHERE cue_id = OLD.id
             )
             AND NOT EXISTS (
               SELECT 1 FROM cue_tombstones WHERE cue_id = OLD.id
             )
        BEGIN
            SELECT RAISE(ABORT, 'Referenced Cue requires a Tombstone before deletion');
        END;

        CREATE TRIGGER IF NOT EXISTS protect_referenced_tombstone_deletion
        BEFORE DELETE ON cue_tombstones
        WHEN EXISTS (
               SELECT 1 FROM excerpts WHERE cue_id = OLD.cue_id
             )
             AND NOT EXISTS (
               SELECT 1 FROM subtitle_cue_lines WHERE id = OLD.cue_id
             )
        BEGIN
            SELECT RAISE(ABORT, 'Referenced Tombstone cannot be deleted without a live Cue');
        END;
        """
}
