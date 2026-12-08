import Foundation

extension IndexingDatabase {
    /// Binds a Library to its absolute path. The path is the only identity.
    func bindSearchPathInCurrentTransaction(
        _ folder: URL,
        type: String = "local",
        reuseCoveringLibrary: Bool = false,
        volumeIdentity: LocalVolumeIdentity? = nil,
        recordRootMetadata: Bool = true
    ) throws -> Int64 {
        let effectiveType = folder.remoteMediaProtocol?.rawValue ?? type
        let standardizedFolder = folder.standardizedMediaURL
        let folderMediaPath = standardizedFolder.mediaPath
        let now = ISO8601DateFormatter().string(from: Date())
        if recordRootMetadata {
            try upsertRootFolderMetadataInCurrentTransaction(
                path: folderMediaPath,
                createdAt: now,
                updatedAt: now,
                volumeIdentity: volumeIdentity,
                overwriteCreatedAt: false,
                overwriteUpdatedAt: false
            )
        }

        if reuseCoveringLibrary,
           let covering = try libraryPathRecords()
               .filter({ LibraryRootGroups.holds($0.rootURL, standardizedFolder) })
               .min(by: { $0.rootURL.mediaPath.count < $1.rootURL.mediaPath.count }),
           covering.rootURL.mediaPath != folderMediaPath
        {
            if let matchingPath = try searchPathRecord(path: covering.rootURL.mediaPath) {
                try touchSearchPath(matchingPath, type: effectiveType, updatedAt: now)
            }
            try backfillMediaPathIdentities(libraryID: covering.id, rootURL: covering.rootURL)
            return covering.id
        }

        let libraryID: Int64
        if let matchingPath = try searchPathRecord(path: folderMediaPath) {
            try touchSearchPath(matchingPath, type: effectiveType, updatedAt: now)
            libraryID = matchingPath.id
        } else {
            libraryID = try insertSearchPath(
                path: folderMediaPath,
                type: effectiveType,
                createdAt: now
            )
        }

        try backfillMediaPathIdentities(libraryID: libraryID, rootURL: standardizedFolder)
        try adoptNestedLibraries(into: libraryID, rootURL: standardizedFolder)
        return libraryID
    }

    /// A root that holds other roots speaks for them, so the Libraries nested
    /// inside this one fold into it. Their files, folders and folder covers
    /// keep their rows and only change hands; nothing is parsed again. The way
    /// back is `separateNestedLibrary`.
    private func adoptNestedLibraries(into libraryID: Int64, rootURL: URL) throws {
        for nested in try libraryPathRecords() where nested.id != libraryID {
            guard let prefix = MediaFolderPathMatching.relativeMediaPath(for: nested.rootURL, under: rootURL) else {
                continue
            }
            try moveLibraryContent(from: nested.id, to: libraryID) { relativePath in
                relativePath.isEmpty ? prefix : prefix + "/" + relativePath
            }
            if try libraryPresentationRetryPending(libraryID: nested.id) {
                try markLibraryPresentationRetryPending(libraryID: libraryID)
            }
            let statement = try database.prepare("DELETE FROM search_paths WHERE id = ?;")
            try statement.bind(nested.id, at: 1)
            try statement.run()
        }
    }

    /// Gives a root that another root held its own Library back, for when the
    /// root that held it goes and it stays. Its files and folders leave the
    /// holder with their rows and covers intact. Answers the subtitle files it
    /// now holds.
    func separateNestedLibrary(_ root: URL) throws -> Set<String> {
        let libraryID = try bindSearchPathInCurrentTransaction(root)
        let rootURL = root.standardizedMediaURL
        for holder in try libraryPathRecords() where holder.id != libraryID {
            guard let prefix = MediaFolderPathMatching.relativeMediaPath(for: rootURL, under: holder.rootURL) else {
                continue
            }
            try moveLibraryContent(from: holder.id, to: libraryID) { relativePath in
                if relativePath == prefix {
                    return ""
                }
                guard relativePath.hasPrefix(prefix + "/") else {
                    return nil
                }
                return String(relativePath.dropFirst(prefix.count + 1))
            }
        }

        let statement = try database.prepare(
            "SELECT subtitle_path FROM subtitle_files WHERE library_id = ?;"
        )
        try statement.bind(libraryID, at: 1)
        var subtitlePaths = Set<String>()
        while try statement.step() {
            subtitlePaths.insert(statement.stringColumn(0))
        }
        return subtitlePaths
    }

    /// Hands rows from one Library to another under the relative path
    /// `relativePath` gives each; a row it answers nil for stays.
    private func moveLibraryContent(
        from sourceID: Int64,
        to targetID: Int64,
        relativePath: (String) -> String?
    ) throws {
        for table in ["subtitle_files", "video_files", "library_folders"] {
            let select = try database.prepare(
                "SELECT id, relative_path FROM \(table) WHERE library_id = ?;"
            )
            try select.bind(sourceID, at: 1)
            var moves: [(id: Int64, relativePath: String)] = []
            while try select.step() {
                if let moved = relativePath(select.stringColumn(1)) {
                    moves.append((select.int64Column(0), moved))
                }
            }

            let update = try database.prepare(
                "UPDATE \(table) SET library_id = ?, relative_path = ? WHERE id = ?;"
            )
            for move in moves {
                try update.bind(targetID, at: 1)
                try update.bind(move.relativePath, at: 2)
                try update.bind(move.id, at: 3)
                try update.run()
                try update.reset()
            }
        }
    }

    func libraryPathRecords() throws -> [LibraryPathRecord] {
        let statement = try database.prepare(
            """
            SELECT id, path
            FROM search_paths
            ORDER BY LENGTH(path) DESC, id ASC;
            """
        )

        var records: [LibraryPathRecord] = []
        while try statement.step() {
            records.append(
                LibraryPathRecord(
                    id: statement.int64Column(0),
                    rootURL: URL.fromMediaPath(statement.stringColumn(1))
                )
            )
        }
        return records
    }

    private func searchPathRecord(path: String) throws -> BoundResourceRecord? {
        try boundResourceRecord(
            sql: """
                SELECT id, path
                FROM search_paths
                WHERE path = ?
                LIMIT 1;
                """,
            value: path
        )
    }

    private func insertSearchPath(
        path: String,
        type: String,
        createdAt: String
    ) throws -> Int64 {
        let statement = try database.prepare(
            """
            INSERT INTO search_paths(type, path, created_at, updated_at)
            VALUES (?, ?, ?, ?)
            RETURNING id;
            """
        )
        try statement.bind(type, at: 1)
        try statement.bind(path, at: 2)
        try statement.bind(createdAt, at: 3)
        try statement.bind(createdAt, at: 4)
        guard try statement.step() else {
            return database.lastInsertRowID()
        }
        return statement.int64Column(0)
    }

    private func touchSearchPath(
        _ record: BoundResourceRecord,
        type: String,
        updatedAt: String
    ) throws {
        let statement = try database.prepare(
            """
            UPDATE search_paths
            SET type = ?,
                updated_at = ?
            WHERE id = ?;
            """
        )
        try statement.bind(type, at: 1)
        try statement.bind(updatedAt, at: 2)
        try statement.bind(record.id, at: 3)
        try statement.run()
    }

    func upsertLibraryFolder(
        for folder: URL,
        libraryID: Int64,
        createdAt: String? = nil
    ) throws -> Int64? {
        guard let library = try libraryPathRecords().first(where: { $0.id == libraryID })
        else {
            return nil
        }

        let standardizedFolder = folder.standardizedMediaURL
        let folderMediaPath = standardizedFolder.mediaPath
        let relativePath: String
        if folderMediaPath == library.rootURL.mediaPath {
            relativePath = ""
        } else if let relative = MediaFolderPathMatching.relativeMediaPath(for: standardizedFolder, under: library.rootURL) {
            relativePath = relative
        } else {
            return nil
        }

        let resolvedTimestamp = (createdAt?.isEmpty == false)
            ? createdAt!
            : RecentTimeSection.formatFractionalTimestamp(Date())
        if let matchingPath = try libraryFolderRecord(
            libraryID: libraryID,
            relativePath: relativePath
        ) {
            let backfillTimestamps = try database.prepare(
                """
                UPDATE library_folders
                SET created_at = CASE WHEN created_at = '' THEN ? ELSE created_at END,
                    updated_at = CASE WHEN updated_at = '' THEN ? ELSE updated_at END
                WHERE id = ? AND (created_at = '' OR updated_at = '');
                """
            )
            try backfillTimestamps.bind(resolvedTimestamp, at: 1)
            try backfillTimestamps.bind(resolvedTimestamp, at: 2)
            try backfillTimestamps.bind(matchingPath.id, at: 3)
            try backfillTimestamps.run()
            try adoptFolderOwnedPaths(folderID: matchingPath.id)
            try updateFolderOwnedPaths(
                folderID: matchingPath.id,
                path: folderMediaPath
            )
            return matchingPath.id
        }

        let statement = try database.prepare(
            """
            INSERT INTO library_folders(library_id, relative_path, created_at, updated_at)
            VALUES (?, ?, ?, ?)
            RETURNING id;
            """
        )
        try statement.bind(libraryID, at: 1)
        try statement.bind(relativePath, at: 2)
        try statement.bind(resolvedTimestamp, at: 3)
        try statement.bind(resolvedTimestamp, at: 4)
        let folderID: Int64
        if try statement.step() {
            folderID = statement.int64Column(0)
        } else {
            folderID = database.lastInsertRowID()
        }
        try adoptFolderOwnedPaths(folderID: folderID)
        return folderID
    }

    private func libraryFolderRecord(
        libraryID: Int64,
        relativePath: String
    ) throws -> BoundResourceRecord? {
        let statement = try database.prepare(
            """
            SELECT id, relative_path
            FROM library_folders
            WHERE library_id = ? AND relative_path = ?
            LIMIT 1;
            """
        )
        try statement.bind(libraryID, at: 1)
        try statement.bind(relativePath, at: 2)
        return try readBoundResourceRecord(statement)
    }

    func updateFolderOwnedPaths(folderID: Int64, path: String) throws {
        for table in ["folder_covers", "user_folder_covers"] {
            let statement = try database.prepare("UPDATE \(table) SET folder_path = ? WHERE folder_id = ?;")
            try statement.bind(path, at: 1)
            try statement.bind(folderID, at: 2)
            try statement.run()
        }
    }

    private func adoptFolderOwnedPaths(folderID: Int64) throws {
        for table in ["folder_covers", "user_folder_covers"] {
            let statement = try database.prepare(
                """
                UPDATE \(table)
                SET folder_id = ?
                WHERE folder_id IS NULL
                  AND folder_path = (
                      SELECT rtrim(sp.path || '/' || lf.relative_path, '/')
                      FROM library_folders lf
                      JOIN search_paths sp ON sp.id = lf.library_id
                      WHERE lf.id = ?
                  );
                """
            )
            try statement.bind(folderID, at: 1)
            try statement.bind(folderID, at: 2)
            try statement.run()
        }
    }

    func mediaPathIdentity(
        for file: URL,
        preferredLibraryID: Int64? = nil
    ) throws -> MediaPathIdentity? {
        let libraries = try libraryPathRecords()
        if let preferredLibraryID,
           let library = libraries.first(where: { $0.id == preferredLibraryID }),
           let relativePath = MediaFolderPathMatching.relativeMediaPath(for: file, under: library.rootURL) {
            return MediaPathIdentity(libraryID: library.id, relativePath: relativePath)
        }

        for library in libraries {
            if let relativePath = MediaFolderPathMatching.relativeMediaPath(for: file, under: library.rootURL) {
                return MediaPathIdentity(libraryID: library.id, relativePath: relativePath)
            }
        }
        return nil
    }

    private func backfillMediaPathIdentities(libraryID: Int64, rootURL: URL) throws {
        for (table, pathColumn) in [("subtitle_files", "subtitle_path"), ("video_files", "path")] {
            let select = try database.prepare("SELECT id, \(pathColumn) FROM \(table) WHERE library_id IS NULL;")
            var updates: [(id: Int64, relativePath: String)] = []
            while try select.step() {
                let file = URL.fromMediaPath(select.stringColumn(1))
                if let relativePath = MediaFolderPathMatching.relativeMediaPath(for: file, under: rootURL) {
                    updates.append((select.int64Column(0), relativePath))
                }
            }
            let update = try database.prepare("UPDATE \(table) SET library_id = ?, relative_path = ? WHERE id = ?;")
            for item in updates {
                try update.bind(libraryID, at: 1)
                try update.bind(item.relativePath, at: 2)
                try update.bind(item.id, at: 3)
                try update.run()
                try update.reset()
            }
        }
    }

    func searchPaths() throws -> [String] {
        let statement = try database.prepare(
            """
            SELECT path
            FROM search_paths
            ORDER BY path ASC;
            """
        )

        var paths: [String] = []
        while try statement.step() {
            paths.append(statement.stringColumn(0))
        }
        return paths
    }

    public func recordCoveredRootFolderAddition(
        _ folder: URL,
        coveredBy coveringRoot: URL,
        volumeIdentity: LocalVolumeIdentity? = nil
    ) throws {
        let resolvedVolume = volumeIdentity ?? (try? LocalVolumeIdentity.capture(for: folder))
        try database.withImmediateTransaction {
            let folderPath = folder.standardizedMediaURL.mediaPath
            let coveringVariants = MediaFolderPathMatching.folderPathVariants(
                for: coveringRoot.standardizedMediaURL
            )
            let now = ISO8601DateFormatter().string(from: Date())
            var coveringUpdatedAt: String?

            if !coveringVariants.isEmpty {
                let placeholders = SQLiteStatement.inPlaceholders(count: coveringVariants.count)
                let rootSelect = try database.prepare(
                    """
                    SELECT updated_at
                    FROM library_root_folders
                    WHERE path IN (\(placeholders)) AND updated_at != ''
                    LIMIT 1;
                    """
                )
                try rootSelect.bindValues(coveringVariants)
                if try rootSelect.step() {
                    coveringUpdatedAt = rootSelect.stringColumn(0)
                }

                if coveringUpdatedAt == nil {
                    let spSelect = try database.prepare(
                        """
                        SELECT COALESCE(NULLIF(last_successful_index_at, ''), NULLIF(updated_at, ''), created_at)
                        FROM search_paths
                        WHERE path IN (\(placeholders))
                        LIMIT 1;
                        """
                    )
                    try spSelect.bindValues(coveringVariants)
                    if try spSelect.step() {
                        let candidate = spSelect.stringColumn(0)
                        if !candidate.isEmpty {
                            coveringUpdatedAt = candidate
                        }
                    }
                }
            }

            let resolvedUpdatedAt = coveringUpdatedAt ?? now
            try upsertRootFolderMetadataInCurrentTransaction(
                path: folderPath,
                createdAt: now,
                updatedAt: resolvedUpdatedAt,
                volumeIdentity: resolvedVolume,
                overwriteCreatedAt: true,
                overwriteUpdatedAt: true
            )
        }
    }

    public func rootFolderVolumeIdentity(for folder: URL) throws -> LocalVolumeIdentity? {
        let variants = MediaFolderPathMatching.folderPathVariants(for: folder.standardizedMediaURL)
        guard !variants.isEmpty else { return nil }
        let placeholders = SQLiteStatement.inPlaceholders(count: variants.count)
        let statement = try database.prepare(
            """
            SELECT volume_mount_point, volume_fs_type, volume_uuid
            FROM library_root_folders
            WHERE path IN (\(placeholders))
              AND volume_mount_point IS NOT NULL
              AND volume_fs_type IS NOT NULL
            LIMIT 1;
            """
        )
        try statement.bindValues(variants)
        guard try statement.step(),
              let mountPoint = statement.nullableStringColumn(0),
              let fsType = statement.nullableStringColumn(1),
              !mountPoint.isEmpty,
              !fsType.isEmpty
        else {
            return nil
        }
        return LocalVolumeIdentity(
            mountPoint: mountPoint,
            fileSystemType: fsType,
            volumeUUID: statement.nullableStringColumn(2)
        )
    }

    func existingCoveringLibraryID(for folder: URL) throws -> Int64? {
        let standardizedFolder = folder.standardizedMediaURL
        let libraries = try libraryPathRecords()
        if let exact = libraries.first(where: { $0.rootURL.mediaPath == standardizedFolder.mediaPath }) {
            return exact.id
        }
        return libraries
            .filter { LibraryRootGroups.holds($0.rootURL, standardizedFolder) }
            .min(by: { $0.rootURL.mediaPath.count < $1.rootURL.mediaPath.count })?
            .id
    }

    /// Removes `library_root_folders`, leftover `library_video_rows`, and now-empty
    /// `search_paths` inside the active publish transaction for any existing root
    /// related to `targetFolders` whose valid paired subtitle count dropped to zero,
    /// preserving video/cue tombstones and manual covers.
    func cleanupEmptyRootFoldersInCurrentTransaction(
        relatedTo targetFolders: [URL],
        libraryDatabase: LibraryDatabase
    ) throws -> Set<Int64> {
        guard !targetFolders.isEmpty else { return [] }

        var candidateRootURLs: [URL] = []
        var seenCandidatePaths = Set<String>()
        func addCandidateIfRelated(_ url: URL) {
            let standardized = url.standardizedMediaURL
            guard targetFolders.contains(where: {
                LibraryRootGroups.holds($0, standardized) || LibraryRootGroups.holds(standardized, $0)
            }) else {
                return
            }
            if seenCandidatePaths.insert(standardized.mediaPath).inserted {
                candidateRootURLs.append(standardized)
            }
        }

        let selectRoots = try database.prepare("SELECT path FROM library_root_folders;")
        while try selectRoots.step() {
            addCandidateIfRelated(URL.fromMediaPath(selectRoots.stringColumn(0)))
        }
        for library in try libraryPathRecords() {
            addCandidateIfRelated(library.rootURL)
        }

        var removedLibraryIDs = Set<Int64>()
        for rootURL in candidateRootURLs {
            guard try libraryDatabase.indexedMediaCounts(under: [rootURL]).subtitleCount == 0 else {
                continue
            }
            try deleteRootFolderMetadataInCurrentTransaction(rootURL)
            try deleteLibraryVideoRowsInCurrentTransaction(under: rootURL)
            for variant in MediaFolderPathMatching.folderPathVariants(for: rootURL) {
                guard let record = try searchPathRecord(path: variant) else {
                    continue
                }
                let check = try database.prepare(
                    """
                    SELECT
                        EXISTS(SELECT 1 FROM subtitle_files WHERE library_id = ?),
                        EXISTS(SELECT 1 FROM video_files WHERE library_id = ?);
                    """
                )
                try check.bind(record.id, at: 1)
                try check.bind(record.id, at: 2)
                let hasContent = try check.step() && (check.intColumn(0) != 0 || check.intColumn(1) != 0)
                if !hasContent {
                    try deleteSearchPath(variant)
                    removedLibraryIDs.insert(record.id)
                }
            }
        }
        return removedLibraryIDs
    }

    private func deleteLibraryVideoRowsInCurrentTransaction(under folder: URL) throws {
        let variants = MediaFolderPathMatching.folderPathVariants(for: folder)
        let prefixes = MediaFolderPathMatching.folderPathPrefixes(for: folder)
        guard !variants.isEmpty || !prefixes.isEmpty else { return }

        var clauses: [String] = []
        if !variants.isEmpty {
            clauses.append("folder_path IN (\(SQLiteStatement.inPlaceholders(count: variants.count)))")
        }
        if !prefixes.isEmpty {
            clauses.append(SQLiteStatement.pathPrefixRangeCondition(column: "folder_path", count: prefixes.count))
        }
        let statement = try database.prepare(
            "DELETE FROM library_video_rows WHERE \(clauses.joined(separator: " OR "));"
        )
        var nextIndex: Int32 = 1
        if !variants.isEmpty {
            nextIndex = try statement.bindValues(variants, startingAt: nextIndex)
        }
        if !prefixes.isEmpty {
            try statement.bindPathPrefixRanges(prefixes, startingAt: nextIndex)
        }
        try statement.run()
    }

    public func removeRootFolderMetadata(_ folder: URL) throws {
        try database.withImmediateTransaction {
            try deleteRootFolderMetadataInCurrentTransaction(folder)
        }
    }

    func upsertRootFolderMetadataInCurrentTransaction(
        path: String,
        createdAt: String,
        updatedAt: String,
        volumeIdentity: LocalVolumeIdentity? = nil,
        overwriteCreatedAt: Bool = false,
        overwriteUpdatedAt: Bool = true
    ) throws {
        let createdAtExpr = overwriteCreatedAt
            ? "excluded.created_at"
            : "CASE WHEN library_root_folders.created_at = '' THEN excluded.created_at ELSE library_root_folders.created_at END"
        let updatedAtExpr = overwriteUpdatedAt
            ? "excluded.updated_at"
            : "library_root_folders.updated_at"
        let statement = try database.prepare(
            """
            INSERT INTO library_root_folders(
                path, created_at, updated_at,
                volume_mount_point, volume_fs_type, volume_uuid
            )
            VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT(path) DO UPDATE SET
                created_at = \(createdAtExpr),
                updated_at = \(updatedAtExpr),
                volume_mount_point = COALESCE(excluded.volume_mount_point, library_root_folders.volume_mount_point),
                volume_fs_type = COALESCE(excluded.volume_fs_type, library_root_folders.volume_fs_type),
                volume_uuid = CASE
                    WHEN excluded.volume_mount_point IS NOT NULL THEN excluded.volume_uuid
                    ELSE library_root_folders.volume_uuid
                END;
            """
        )
        try statement.bind(path, at: 1)
        try statement.bind(createdAt, at: 2)
        try statement.bind(updatedAt, at: 3)
        try statement.bind(volumeIdentity?.mountPoint, at: 4)
        try statement.bind(volumeIdentity?.fileSystemType, at: 5)
        try statement.bind(volumeIdentity?.volumeUUID, at: 6)
        try statement.run()
    }

    func deleteRootFolderMetadataInCurrentTransaction(_ folder: URL) throws {
        let delete = try database.prepare(
            "DELETE FROM library_root_folders WHERE path = ?;"
        )
        for variant in MediaFolderPathMatching.folderPathVariants(for: folder.standardizedMediaURL) {
            try delete.bind(variant, at: 1)
            try delete.run()
            try delete.reset()
        }
    }

    /// Removing a Library deletes it. Re-adding the same path starts a new LibraryID.
    func deleteSearchPath(_ searchPath: String) throws {
        try deleteRootFolderMetadataInCurrentTransaction(URL.fromMediaPath(searchPath))
        guard let searchPathRecord = try searchPathRecord(path: searchPath) else {
            return
        }

        try deleteLibraryFolders(libraryID: searchPathRecord.id)

        let statement = try database.prepare(
            "DELETE FROM search_paths WHERE id = ?;"
        )
        try statement.bind(searchPathRecord.id, at: 1)
        try statement.run()
    }

    /// Auto-generated folder covers belong to the folder and go away with it,
    /// while manual folder covers remain detached by `folder_path` for same-path recovery.
    private func deleteLibraryFolders(libraryID: Int64) throws {
        let folderScope = """
            folder_id IN (
                SELECT id FROM library_folders WHERE library_id = ?
            )
            """
        for sql in [
            "DELETE FROM folder_covers WHERE \(folderScope);",
            "UPDATE user_folder_covers SET folder_id = NULL WHERE \(folderScope);",
            "UPDATE subtitle_files SET folder_id = NULL WHERE \(folderScope);",
            "UPDATE video_files SET folder_id = NULL WHERE \(folderScope);",
            "DELETE FROM library_folders WHERE library_id = ?;"
        ] {
            let statement = try database.prepare(sql)
            try statement.bind(libraryID, at: 1)
            try statement.run()
        }
    }

    /// A folder that no longer holds any indexed file has left the scan result,
    /// so it goes away together with its auto-generated covers while detaching manual covers.
    func deleteEmptyLibraryFolders(libraryID: Int64) throws {
        let emptyFolders = """
            folder_id IN (
                SELECT lf.id
                FROM library_folders lf
                WHERE lf.library_id = ?
                  AND NOT EXISTS (
                      SELECT 1 FROM subtitle_files sf WHERE sf.folder_id = lf.id
                  )
                  AND NOT EXISTS (
                      SELECT 1 FROM video_files vf WHERE vf.folder_id = lf.id
                  )
            )
            """
        for sql in [
            "DELETE FROM folder_covers WHERE \(emptyFolders);",
            "UPDATE user_folder_covers SET folder_id = NULL WHERE \(emptyFolders);",
            """
            DELETE FROM library_folders
            WHERE library_id = ?
              AND NOT EXISTS (
                  SELECT 1 FROM subtitle_files sf WHERE sf.folder_id = library_folders.id
              )
              AND NOT EXISTS (
                  SELECT 1 FROM video_files vf WHERE vf.folder_id = library_folders.id
              );
            """
        ] {
            let statement = try database.prepare(sql)
            try statement.bind(libraryID, at: 1)
            try statement.run()
        }
    }
}
