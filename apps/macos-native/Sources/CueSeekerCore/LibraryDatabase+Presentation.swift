import Foundation

extension LibraryDatabase {
    public func libraryPresentation(under folders: [URL]) throws -> [LibraryFolderPresentation] {
        let pathPrefixes = MediaFolderPathMatching.folderPathPrefixes(for: folders)
        guard !pathPrefixes.isEmpty else {
            return []
        }

        let scopeCondition = SQLiteStatement.pathPrefixRangeCondition(
            column: "lvr.subtitle_path",
            count: pathPrefixes.count
        )
        let statement = try database.prepare(
            """
            SELECT lvr.video_file_id, lvr.subtitle_file_id,
                   lvr.folder_path, lvr.folder_title, lvr.video_path, lvr.video_name,
                   lvr.duration, lvr.subtitle_path, lvr.subtitle_format,
                   lvr.display_title, lvr.file_extension
            FROM library_video_rows lvr
            JOIN subtitle_files sf ON sf.id = lvr.subtitle_file_id
            JOIN video_files vf ON vf.id = lvr.video_file_id
            WHERE (\(scopeCondition))
            ORDER BY lvr.folder_path ASC,
                     lvr.video_order ASC, lvr.video_path ASC;
            """
        )

        try statement.bindPathPrefixRanges(pathPrefixes)

        var groups: [LibraryFolderPresentation] = []
        var currentFolderPath: String?
        var currentFolderTitle = ""
        var currentVideos: [LibraryVideoPresentation] = []

        func appendCurrentGroup() {
            guard let currentFolderPath else {
                return
            }

            groups.append(
                LibraryFolderPresentation(
                    folderPath: currentFolderPath,
                    folderTitle: currentFolderTitle,
                    videos: currentVideos
                )
            )
        }

        while try statement.step() {
            let folderPath = statement.stringColumn(2)
            if currentFolderPath != folderPath {
                appendCurrentGroup()
                currentFolderPath = folderPath
                currentFolderTitle = MediaSorting.resolvedFolderTitle(
                    forPath: folderPath,
                    storedTitle: statement.stringColumn(3)
                )
                currentVideos = []
            }

            currentVideos.append(
                LibraryVideoPresentation(
                    videoFileID: statement.int64Column(0),
                    subtitleFileID: statement.int64Column(1),
                    videoPath: statement.stringColumn(4),
                    videoName: statement.stringColumn(5),
                    duration: statement.nullableDoubleColumn(6),
                    subtitlePath: statement.stringColumn(7),
                    subtitleFormat: SubtitleFormat(rawValue: statement.stringColumn(8)) ?? .srt,
                    displayTitle: statement.stringColumn(9),
                    fileExtension: statement.stringColumn(10)
                )
            )
        }

        appendCurrentGroup()
        return groups.sorted { lhs, rhs in
            MediaSorting.compareFolders(
                lhsPath: lhs.folderPath,
                lhsTitle: lhs.folderTitle,
                rhsPath: rhs.folderPath,
                rhsTitle: rhs.folderTitle,
                selectedRoots: folders
            ) == .orderedAscending
        }
    }

    public func recentLibraryWatching(
        under folders: [URL],
        limit: Int = 5,
        includesNeverPlayed: Bool = false
    ) throws -> [RecentLibraryWatchingPresentation] {
        try Task.checkCancellation()
        let cappedLimit = max(0, limit)
        guard cappedLimit > 0 else {
            return []
        }

        let pathPrefixes = MediaFolderPathMatching.folderPathPrefixes(for: folders)
        guard !pathPrefixes.isEmpty else {
            return []
        }

        let scopeCondition = SQLiteStatement.pathPrefixRangeCondition(
            column: "lvr.subtitle_path",
            count: pathPrefixes.count
        )
        let statement = try database.prepare(
            """
            SELECT lvr.video_file_id, lvr.subtitle_file_id,
                   lvr.folder_path, lvr.folder_title, lvr.video_path, lvr.video_name,
                   lvr.duration, lvr.subtitle_path, lvr.subtitle_format, lvr.display_title,
                   lvr.file_extension, lvr.video_order, h.position_ms, h.duration,
                   CASE
                       WHEN ws.state = 'finished' THEN COALESCE(h.started_at, ws.updated_at)
                       WHEN ws.state = 'watching' THEN COALESCE(h.started_at, ws.updated_at)
                       WHEN ws.state = 'unwatched' THEN NULL
                       ELSE h.started_at
                   END,
                   CASE
                       WHEN ws.state = 'finished' THEN ws.updated_at
                       WHEN ws.state = 'watching' THEN NULL
                       WHEN ws.state = 'unwatched' THEN NULL
                       ELSE h.completed_at
                   END,
                   h.updated_at,
                   COALESCE(uvc.display_cover_path, vc.display_cover_path),
                   COALESCE(uvc.updated_at, vc.generated_at)
            FROM library_playback_history h
            JOIN library_video_rows lvr ON lvr.video_file_id = h.video_file_id
            JOIN subtitle_files sf ON sf.id = lvr.subtitle_file_id
            LEFT JOIN library_watch_states ws ON ws.video_file_id = lvr.video_file_id
            JOIN video_files vf ON vf.id = lvr.video_file_id
            LEFT JOIN video_covers vc ON vc.video_file_id = vf.id
                AND vc.status = ? AND vc.display_profile_version = ?
            LEFT JOIN user_video_covers uvc ON uvc.video_file_id = vf.id
            WHERE (\(scopeCondition)) AND h.updated_at != ''
            ORDER BY julianday(h.updated_at) DESC, h.updated_at DESC,
                     lvr.folder_title COLLATE NOCASE ASC,
                     lvr.folder_path COLLATE NOCASE ASC,
                     lvr.video_order ASC, lvr.video_path ASC;
            """
        )

        try statement.bind(LibraryCoverStatus.generated.rawValue, at: 1)
        try statement.bind(LibraryCoverDisplayProfileVersion.current, at: 2)
        try statement.bindPathPrefixRanges(pathPrefixes, startingAt: 3)

        var rows: [RecentLibraryWatchingPresentation] = []
        var seenFolderPaths = Set<String>()

        while try statement.step(), rows.count < cappedLimit {
            try Task.checkCancellation()
            let folderPath = statement.stringColumn(2)
            guard seenFolderPaths.insert(folderPath).inserted else {
                continue
            }

            rows.append(
                RecentLibraryWatchingPresentation(
                    videoFileID: statement.int64Column(0),
                    subtitleFileID: statement.int64Column(1),
                    videoPath: statement.stringColumn(4),
                    videoName: statement.stringColumn(5),
                    duration: statement.nullableDoubleColumn(6),
                    subtitlePath: statement.stringColumn(7),
                    subtitleFormat: SubtitleFormat(rawValue: statement.stringColumn(8)) ?? .srt,
                    displayTitle: statement.stringColumn(9),
                    fileExtension: statement.stringColumn(10),
                    folderPath: folderPath,
                    folderTitle: MediaSorting.resolvedFolderTitle(
                        forPath: folderPath,
                        storedTitle: statement.stringColumn(3)
                    ),
                    episodeNumber: max(1, statement.intColumn(11) + 1),
                    positionMilliseconds: max(0, statement.intColumn(12)),
                    playbackDuration: statement.nullableDoubleColumn(13),
                    startedAt: statement.nullableStringColumn(14),
                    completedAt: statement.nullableStringColumn(15),
                    updatedAt: statement.stringColumn(16),
                    coverPath: statement.nullableStringColumn(17),
                    coverRevision: statement.nullableStringColumn(18)
                )
            )
        }

        if includesNeverPlayed, rows.count < cappedLimit {
            let fallbackStatement = try database.prepare(
                """
                SELECT lvr.video_file_id, lvr.subtitle_file_id,
                       lvr.folder_path, lvr.folder_title, lvr.video_path, lvr.video_name,
                       lvr.duration, lvr.subtitle_path, lvr.subtitle_format, lvr.display_title,
                       lvr.file_extension, lvr.video_order,
                       COALESCE(h.position_ms, 0),
                       h.duration,
                       CASE
                           WHEN ws.state = 'finished' THEN COALESCE(h.started_at, ws.updated_at)
                           WHEN ws.state = 'watching' THEN COALESCE(h.started_at, ws.updated_at)
                           WHEN ws.state = 'unwatched' THEN NULL
                           ELSE h.started_at
                       END,
                       CASE
                           WHEN ws.state = 'finished' THEN ws.updated_at
                           WHEN ws.state = 'watching' THEN NULL
                           WHEN ws.state = 'unwatched' THEN NULL
                           ELSE h.completed_at
                       END,
                       COALESCE(uvc.display_cover_path, vc.display_cover_path),
                       COALESCE(uvc.updated_at, vc.generated_at)
                FROM library_video_rows lvr
                JOIN subtitle_files sf ON sf.id = lvr.subtitle_file_id
                LEFT JOIN library_playback_history h ON h.video_file_id = lvr.video_file_id
                LEFT JOIN library_watch_states ws ON ws.video_file_id = lvr.video_file_id
                JOIN video_files vf ON vf.id = lvr.video_file_id
                LEFT JOIN video_covers vc ON vc.video_file_id = vf.id
                    AND vc.status = ? AND vc.display_profile_version = ?
                LEFT JOIN user_video_covers uvc ON uvc.video_file_id = vf.id
                WHERE (\(scopeCondition))
                ORDER BY lvr.folder_path ASC, lvr.video_order ASC, lvr.video_path ASC;
                """
            )

            try fallbackStatement.bind(LibraryCoverStatus.generated.rawValue, at: 1)
            try fallbackStatement.bind(LibraryCoverDisplayProfileVersion.current, at: 2)
            try fallbackStatement.bindPathPrefixRanges(pathPrefixes, startingAt: 3)

            var neverPlayedRows: [RecentLibraryWatchingPresentation] = []
            while try fallbackStatement.step() {
                try Task.checkCancellation()
                let folderPath = fallbackStatement.stringColumn(2)
                guard seenFolderPaths.insert(folderPath).inserted else {
                    continue
                }

                neverPlayedRows.append(
                    RecentLibraryWatchingPresentation(
                        videoFileID: fallbackStatement.int64Column(0),
                        subtitleFileID: fallbackStatement.int64Column(1),
                        videoPath: fallbackStatement.stringColumn(4),
                        videoName: fallbackStatement.stringColumn(5),
                        duration: fallbackStatement.nullableDoubleColumn(6),
                        subtitlePath: fallbackStatement.stringColumn(7),
                        subtitleFormat: SubtitleFormat(rawValue: fallbackStatement.stringColumn(8)) ?? .srt,
                        displayTitle: fallbackStatement.stringColumn(9),
                        fileExtension: fallbackStatement.stringColumn(10),
                        folderPath: folderPath,
                        folderTitle: MediaSorting.resolvedFolderTitle(
                            forPath: folderPath,
                            storedTitle: fallbackStatement.stringColumn(3)
                        ),
                        episodeNumber: max(1, fallbackStatement.intColumn(11) + 1),
                        positionMilliseconds: max(0, fallbackStatement.intColumn(12)),
                        playbackDuration: fallbackStatement.nullableDoubleColumn(13),
                        startedAt: fallbackStatement.nullableStringColumn(14),
                        completedAt: fallbackStatement.nullableStringColumn(15),
                        updatedAt: "",
                        coverPath: fallbackStatement.nullableStringColumn(16),
                        coverRevision: fallbackStatement.nullableStringColumn(17)
                    )
                )
            }
            neverPlayedRows.sort {
                MediaSorting.compareFolders(
                    lhsPath: $0.folderPath,
                    lhsTitle: $0.folderTitle,
                    rhsPath: $1.folderPath,
                    rhsTitle: $1.folderTitle,
                    selectedRoots: folders
                ) == .orderedAscending
            }
            rows.append(contentsOf: neverPlayedRows.prefix(cappedLimit - rows.count))
        }

        return rows
    }

    public func completeLibraryFolderSummaries(
        under folders: [URL]
    ) throws -> [CompleteLibraryFolderSummaryPresentation] {
        try Task.checkCancellation()
        let pathPrefixes = MediaFolderPathMatching.folderPathPrefixes(for: folders)
        guard !pathPrefixes.isEmpty else {
            return []
        }

        return try database.withReadTransaction {
            let scopeCondition = SQLiteStatement.pathPrefixRangeCondition(
                column: "lvr.subtitle_path",
                count: pathPrefixes.count
            )
            let subtitleCountsByFolderPath = try pairedSubtitleCountsByFolderPath(
                pathPrefixes: pathPrefixes,
                lvrScopeCondition: scopeCondition
            )
            let statement = try database.prepare(
                """
                SELECT lvr.folder_path, lvr.folder_title, COUNT(*) AS episode_count,
                       COALESCE(ufc.display_cover_path, fvc.display_cover_path),
                       (
                           SELECT vc.display_cover_path
                           FROM library_video_rows first_lvr
                           JOIN subtitle_files first_sf ON first_sf.id = first_lvr.subtitle_file_id
                           JOIN video_files first_vf ON first_vf.id = first_lvr.video_file_id
                           LEFT JOIN video_covers vc ON vc.video_file_id = first_vf.id
                               AND vc.status = ? AND vc.display_profile_version = ?
                           WHERE first_lvr.folder_path = lvr.folder_path
                           ORDER BY first_lvr.video_order ASC, first_lvr.video_path ASC
                           LIMIT 1
                       ) AS first_video_cover_path,
                       COALESCE(ufc.updated_at, fvc.generated_at),
                       (
                           SELECT vc.generated_at
                           FROM library_video_rows first_lvr
                           JOIN subtitle_files first_sf ON first_sf.id = first_lvr.subtitle_file_id
                           JOIN video_files first_vf ON first_vf.id = first_lvr.video_file_id
                           LEFT JOIN video_covers vc ON vc.video_file_id = first_vf.id
                               AND vc.status = 'generated'
                               AND vc.display_profile_version = \(LibraryCoverDisplayProfileVersion.current)
                           WHERE first_lvr.folder_path = lvr.folder_path
                           ORDER BY first_lvr.video_order ASC, first_lvr.video_path ASC
                           LIMIT 1
                       ) AS first_video_cover_revision,
                       COALESCE(MIN(NULLIF(lf.created_at, '')), MIN(sf.indexed_at)) AS first_indexed_at
                FROM library_video_rows lvr
                JOIN subtitle_files sf ON sf.id = lvr.subtitle_file_id
                JOIN video_files vf ON vf.id = lvr.video_file_id
                LEFT JOIN library_folders lf ON lf.id = COALESCE(vf.folder_id, sf.folder_id)
                LEFT JOIN folder_covers fc ON fc.folder_path = lvr.folder_path
                LEFT JOIN video_covers fvc ON fvc.video_file_id = fc.source_video_file_id
                    AND fvc.status = ? AND fvc.display_profile_version = ?
                LEFT JOIN user_folder_covers ufc ON ufc.folder_path = lvr.folder_path
                WHERE (\(scopeCondition))
                GROUP BY lvr.folder_path, lvr.folder_title,
                         ufc.display_cover_path, ufc.updated_at,
                         fvc.display_cover_path, fvc.generated_at;
                """
            )

            try statement.bind(LibraryCoverStatus.generated.rawValue, at: 1)
            try statement.bind(LibraryCoverDisplayProfileVersion.current, at: 2)
            try statement.bind(LibraryCoverStatus.generated.rawValue, at: 3)
            try statement.bind(LibraryCoverDisplayProfileVersion.current, at: 4)
            try statement.bindPathPrefixRanges(pathPrefixes, startingAt: 5)

            var summaries: [CompleteLibraryFolderSummaryPresentation] = []
            while try statement.step() {
                try Task.checkCancellation()
                let folderPath = statement.stringColumn(0)
                let folderTitle = MediaSorting.resolvedFolderTitle(
                    forPath: folderPath,
                    storedTitle: statement.stringColumn(1)
                )
                let folderCoverPath = statement.nullableStringColumn(3)
                let fallbackCoverPath = statement.nullableStringColumn(4)
                let coverPath: String?
                let coverRevision: String?
                if let folderCoverPath {
                    coverPath = folderCoverPath
                    coverRevision = statement.nullableStringColumn(5)
                } else if let fallbackCoverPath {
                    coverPath = fallbackCoverPath
                    coverRevision = statement.nullableStringColumn(6)
                } else {
                    coverPath = nil
                    coverRevision = nil
                }
                let firstIndexedAt = statement.nullableStringColumn(7)
                summaries.append(
                    CompleteLibraryFolderSummaryPresentation(
                        folderPath: folderPath,
                        folderTitle: folderTitle,
                        coverPath: coverPath,
                        coverRevision: coverRevision,
                        episodeCount: max(0, statement.intColumn(2)),
                        subtitleCount: subtitleCountsByFolderPath[folderPath] ?? 0,
                        indexedAt: firstIndexedAt
                    )
                )
            }
            return summaries.sorted(by: .default, selectedRoots: folders)
        }
    }

    private func pairedSubtitleCountsByFolderPath(
        pathPrefixes: [String],
        lvrScopeCondition: String
    ) throws -> [String: Int] {
        let sfScopeCondition = SQLiteStatement.pathPrefixRangeCondition(
            column: "sf.subtitle_path",
            count: pathPrefixes.count
        )
        let statement = try database.prepare(
            """
            SELECT lvr.folder_path, COUNT(DISTINCT sf.id)
            FROM subtitle_files sf INDEXED BY idx_subtitle_files_subtitle_path
            JOIN subtitle_video_matches m ON m.subtitle_file_id = sf.id AND m.is_active = 1
            JOIN library_video_rows lvr ON lvr.video_file_id = m.video_file_id
            JOIN subtitle_files primary_sf ON primary_sf.id = lvr.subtitle_file_id
            JOIN video_files vf ON vf.id = lvr.video_file_id
            WHERE (\(sfScopeCondition))
              AND (\(lvrScopeCondition))
            GROUP BY lvr.folder_path;
            """
        )
        let nextIndex = try statement.bindPathPrefixRanges(pathPrefixes)
        try statement.bindPathPrefixRanges(pathPrefixes, startingAt: nextIndex)

        var countsByFolderPath: [String: Int] = [:]
        while try statement.step() {
            try Task.checkCancellation()
            countsByFolderPath[statement.stringColumn(0)] = max(0, statement.intColumn(1))
        }
        return countsByFolderPath
    }

    public func completeLibraryFolderDetail(
        folderPath: String
    ) throws -> CompleteLibraryFolderDetailPresentation? {
        try Task.checkCancellation()
        let statement = try database.prepare(
            """
            SELECT lvr.video_file_id, lvr.subtitle_file_id,
                   lvr.folder_path, lvr.folder_title, lvr.video_path, lvr.video_name,
                   lvr.duration, lvr.subtitle_path, lvr.subtitle_format, lvr.display_title,
                   lvr.file_extension, lvr.video_order, h.position_ms, h.duration,
                   CASE
                       WHEN ws.state = 'finished' THEN COALESCE(h.started_at, ws.updated_at)
                       WHEN ws.state = 'watching' THEN COALESCE(h.started_at, ws.updated_at)
                       WHEN ws.state = 'unwatched' THEN NULL
                       ELSE h.started_at
                   END,
                   CASE
                       WHEN ws.state = 'finished' THEN ws.updated_at
                       WHEN ws.state = 'watching' THEN NULL
                       WHEN ws.state = 'unwatched' THEN NULL
                       ELSE h.completed_at
                   END,
                   h.updated_at,
                   COALESCE(uvc.display_cover_path, vc.display_cover_path),
                   vf.file_size, vf.video_codec, vf.video_width, vf.video_height,
                   vf.frame_rate, COALESCE(uvc.updated_at, vc.generated_at)
            FROM library_video_rows lvr
            JOIN subtitle_files sf ON sf.id = lvr.subtitle_file_id
            LEFT JOIN library_playback_history h ON h.video_file_id = lvr.video_file_id
            LEFT JOIN library_watch_states ws ON ws.video_file_id = lvr.video_file_id
            JOIN video_files vf ON vf.id = lvr.video_file_id
            LEFT JOIN video_covers vc ON vc.video_file_id = vf.id
                AND vc.status = ? AND vc.display_profile_version = ?
            LEFT JOIN user_video_covers uvc ON uvc.video_file_id = vf.id
            WHERE lvr.folder_path = ?
            ORDER BY lvr.video_order ASC, lvr.video_path ASC;
            """
        )
        try statement.bind(LibraryCoverStatus.generated.rawValue, at: 1)
        try statement.bind(LibraryCoverDisplayProfileVersion.current, at: 2)
        try statement.bind(folderPath, at: 3)

        var resolvedFolderPath: String?
        var folderTitle = ""
        var videos: [CompleteLibraryVideoPresentation] = []

        while try statement.step() {
            try Task.checkCancellation()
            if resolvedFolderPath == nil {
                let path = statement.stringColumn(2)
                resolvedFolderPath = path
                folderTitle = MediaSorting.resolvedFolderTitle(
                    forPath: path,
                    storedTitle: statement.stringColumn(3)
                )
            }

            let historyUpdatedAt = statement.nullableStringColumn(16).flatMap {
                $0.isEmpty ? nil : $0
            }
            videos.append(
                CompleteLibraryVideoPresentation(
                    videoFileID: statement.int64Column(0),
                    subtitleFileID: statement.int64Column(1),
                    videoPath: statement.stringColumn(4),
                    videoName: statement.stringColumn(5),
                    fileSize: statement.nullableInt64Column(18),
                    videoCodec: statement.nullableStringColumn(19),
                    videoWidth: statement.nullableIntColumn(20),
                    videoHeight: statement.nullableIntColumn(21),
                    frameRate: statement.nullableDoubleColumn(22),
                    duration: statement.nullableDoubleColumn(6),
                    subtitlePath: statement.stringColumn(7),
                    subtitleFormat: SubtitleFormat(rawValue: statement.stringColumn(8)) ?? .srt,
                    displayTitle: statement.stringColumn(9),
                    fileExtension: statement.stringColumn(10),
                    episodeNumber: max(1, statement.intColumn(11) + 1),
                    positionMilliseconds: max(0, statement.nullableIntColumn(12) ?? 0),
                    playbackDuration: statement.nullableDoubleColumn(13),
                    startedAt: statement.nullableStringColumn(14),
                    completedAt: statement.nullableStringColumn(15),
                    historyUpdatedAt: historyUpdatedAt,
                    coverPath: statement.nullableStringColumn(17),
                    coverRevision: statement.nullableStringColumn(23)
                )
            )
        }

        guard let resolvedFolderPath else {
            return nil
        }
        let subtitleCount = try pairedSubtitleCount(inFolderPath: resolvedFolderPath)
        return CompleteLibraryFolderDetailPresentation(
            folderPath: resolvedFolderPath,
            folderTitle: folderTitle,
            videos: videos,
            subtitleCount: subtitleCount
        )
    }

    private func pairedSubtitleCount(inFolderPath folderPath: String) throws -> Int {
        let pathPrefixes = MediaFolderPathMatching.folderPathPrefixes(forPath: folderPath)
        guard !pathPrefixes.isEmpty else {
            return 0
        }
        let scopeCondition = SQLiteStatement.pathPrefixRangeCondition(
            column: "sf.subtitle_path",
            count: pathPrefixes.count
        )
        let statement = try database.prepare(
            """
            SELECT COUNT(DISTINCT sf.id)
            FROM subtitle_files sf INDEXED BY idx_subtitle_files_subtitle_path
            JOIN subtitle_video_matches m ON m.subtitle_file_id = sf.id AND m.is_active = 1
            JOIN library_video_rows lvr ON lvr.video_file_id = m.video_file_id
            JOIN subtitle_files primary_sf ON primary_sf.id = lvr.subtitle_file_id
            JOIN video_files vf ON vf.id = lvr.video_file_id
            WHERE (\(scopeCondition))
              AND lvr.folder_path = ?;
            """
        )
        let nextIndex = try statement.bindPathPrefixRanges(pathPrefixes)
        try statement.bind(folderPath, at: nextIndex)
        return (try statement.step()) ? max(0, statement.intColumn(0)) : 0
    }

    public func refreshPresentationAfterIndexedContentChange() throws {
        let videosByFolderPath = Dictionary(grouping: try indexedLibraryVideos(scopedTo: nil)) {
            URL.fromMediaPath($0.videoPath)
                .deletingLastPathComponent()
                .mediaPath
        }

        let folderPaths = videosByFolderPath.keys.sorted()

        try database.withImmediateTransaction {
            try database.execute("DELETE FROM library_video_rows;")
            try insertLibraryVideoRows(
                videosByFolderPath: videosByFolderPath,
                folderPaths: folderPaths
            )
        }
    }

    public func refreshPresentationAfterIndexedContentChange(
        affectedFolderPaths: Set<String>,
        clearingRetryForLibraryID libraryID: Int64? = nil
    ) throws {
        guard !affectedFolderPaths.isEmpty else {
            return
        }
        try database.withImmediateTransaction {
            try rebuildPresentationRowsInCurrentTransaction(
                folderPaths: affectedFolderPaths
            )
            if let libraryID {
                try clearPresentationRetry(libraryID: libraryID)
            }
        }
    }

    /// Replaces the rows of the given folders inside the caller's transaction.
    func rebuildPresentationRowsInCurrentTransaction(
        folderPaths affectedFolderPaths: Set<String>
    ) throws {
        guard !affectedFolderPaths.isEmpty else {
            return
        }
        let scopedFolderPaths = Set(
            MediaFolderPathMatching.folderPathPrefixes(
                for: affectedFolderPaths.map(URL.fromMediaPath)
            ).map(MediaFolderPathMatching.normalizedFolderPath)
        )
        let folderPaths = scopedFolderPaths.sorted()
        let videosByFolderPath = Dictionary(
            grouping: try indexedLibraryVideos(
                inFolderPaths: scopedFolderPaths
            )
        ) {
            URL.fromMediaPath($0.videoPath)
                .deletingLastPathComponent()
                .mediaPath
        }

        try deleteLibraryVideoRows(folderPaths: folderPaths)
        try insertLibraryVideoRows(
            videosByFolderPath: videosByFolderPath,
            folderPaths: folderPaths
        )
    }

    private func deleteLibraryVideoRows(folderPaths: [String]) throws {
        try database.forEachBatch(of: folderPaths) { batch, placeholders in
            let delete = try database.prepare(
                """
                DELETE FROM library_video_rows
                WHERE folder_path IN (\(placeholders));
                """
            )
            try delete.bindValues(batch)
            try delete.run()
        }
    }

    public func refreshPresentationAfterIndexedContentChange(
        libraryID: Int64
    ) throws {
        let videos = try indexedLibraryVideos(libraryID: libraryID)
        let videosByFolderPath = Dictionary(grouping: videos) {
            URL.fromMediaPath($0.videoPath)
                .deletingLastPathComponent()
                .mediaPath
        }
        var folderPaths = Set(videosByFolderPath.keys)
        let existingFolders = try database.prepare(
            """
            SELECT DISTINCT lvr.folder_path
            FROM library_video_rows lvr
            JOIN subtitle_files sf ON sf.id = lvr.subtitle_file_id
            WHERE sf.library_id = ?;
            """
        )
        try existingFolders.bind(libraryID, at: 1)
        while try existingFolders.step() {
            folderPaths.insert(existingFolders.stringColumn(0))
        }
        let sortedFolderPaths = folderPaths.sorted()

        try database.withImmediateTransaction {
            try deleteLibraryVideoRows(folderPaths: sortedFolderPaths)
            try insertLibraryVideoRows(
                videosByFolderPath: videosByFolderPath,
                folderPaths: sortedFolderPaths
            )
            try clearPresentationRetry(libraryID: libraryID)
        }
    }

    private func clearPresentationRetry(libraryID: Int64) throws {
        let statement = try database.prepare(
            """
            UPDATE search_paths
            SET presentation_retry_pending = 0
            WHERE id = ?;
            """
        )
        try statement.bind(libraryID, at: 1)
        try statement.run()
    }

    private func insertLibraryVideoRows(
        videosByFolderPath: [String: [LibraryVideo]],
        folderPaths: [String]
    ) throws {
        let updatedAt = ISO8601DateFormatter().string(from: Date())
        let insert = try database.prepare(
            """
            INSERT INTO library_video_rows(
                video_path,
                video_file_id,
                subtitle_file_id,
                video_name,
                duration,
                subtitle_path,
                subtitle_format,
                folder_path,
                folder_title,
                display_title,
                file_extension,
                folder_order,
                video_order,
                updated_at
            )
            VALUES (
                ?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9,
                COALESCE((SELECT display_title FROM video_files WHERE id = ?2), ''),
                ?10, ?11, ?12, ?13
            );
            """
        )

        for (folderOrder, folderPath) in folderPaths.enumerated() {
            let folderTitle = MediaSorting.folderDisplayName(forPath: folderPath)
            let videos = (videosByFolderPath[folderPath] ?? []).sorted {
                MediaSorting.compareVideoFiles(
                    lhsName: $0.videoName,
                    lhsPath: $0.videoPath,
                    rhsName: $1.videoName,
                    rhsPath: $1.videoPath
                ) == .orderedAscending
            }

            for (videoOrder, video) in videos.enumerated() {
                let fileExtension = URL.fromMediaPath(video.videoPath)
                    .pathExtension.lowercased()
                try insert.bind(video.videoPath, at: 1)
                try insert.bind(video.videoFileID, at: 2)
                try insert.bind(video.subtitleFileID, at: 3)
                try insert.bind(video.videoName, at: 4)
                try insert.bind(video.duration, at: 5)
                try insert.bind(video.subtitlePath, at: 6)
                try insert.bind(video.subtitleFormat.rawValue, at: 7)
                try insert.bind(folderPath, at: 8)
                try insert.bind(folderTitle, at: 9)
                try insert.bind(fileExtension, at: 10)
                try insert.bind(folderOrder, at: 11)
                try insert.bind(videoOrder, at: 12)
                try insert.bind(updatedAt, at: 13)
                try insert.run()
                try insert.reset()
                try insert.clearBindings()
            }
        }
    }

    /// Names the videos of the given folders, or of every folder when nil,
    /// inside the caller's transaction. Display Title belongs to the video:
    /// its folder's name and its place among the folder's videos, as the
    /// Library orders them, padded to the digits of the folder's video count
    /// and at least two. Index names them when it publishes its core data,
    /// so Search, Excerpt, the player and the Library rows read one title
    /// from then on. See `docs/human/requirements/20260923-Bug-Display Title
    /// Computed When Index Publishes Core Data.md`.
    func refreshVideoDisplayTitles(inFolderPaths folderPaths: Set<String>?) throws {
        let videos: [LibraryVideo]
        if let folderPaths {
            videos = try indexedLibraryVideos(inFolderPaths: folderPaths)
        } else {
            videos = try indexedLibraryVideos(scopedTo: nil)
        }
        let videosByFolderPath = Dictionary(grouping: videos) {
            URL.fromMediaPath($0.videoPath)
                .deletingLastPathComponent()
                .mediaPath
        }
        let update = try database.prepare(
            "UPDATE video_files SET display_title = ? WHERE id = ?;"
        )
        for (folderPath, videos) in videosByFolderPath {
            let folderTitle = MediaSorting.folderDisplayName(forPath: folderPath)
            let rankWidth = max(2, String(videos.count).count)
            let sortedVideos = videos.sorted {
                MediaSorting.compareVideoFiles(
                    lhsName: $0.videoName,
                    lhsPath: $0.videoPath,
                    rhsName: $1.videoName,
                    rhsPath: $1.videoPath
                ) == .orderedAscending
            }
            for (videoOrder, video) in sortedVideos.enumerated() {
                guard let videoFileID = video.videoFileID else {
                    continue
                }
                let sequence = String(format: "%0*d", rankWidth, videoOrder + 1)
                try update.bind("\(folderTitle) - \(sequence)", at: 1)
                try update.bind(videoFileID, at: 2)
                try update.run()
                try update.reset()
                try update.clearBindings()
            }
        }
    }

    private func indexedLibraryVideos(
        inFolderPaths folderPaths: Set<String>
    ) throws -> [LibraryVideo] {
        guard !folderPaths.isEmpty else {
            return []
        }
        let prefixes = MediaFolderPathMatching.folderPathPrefixes(
            for: folderPaths.map(URL.fromMediaPath)
        )
        let exactFolderPaths = Set(prefixes.map(MediaFolderPathMatching.normalizedFolderPath))
        return try indexedLibraryVideos(scopedTo: prefixes).filter {
            exactFolderPaths.contains(
                URL.fromMediaPath($0.videoPath)
                    .deletingLastPathComponent()
                    .mediaPath
            )
        }
    }

    private func indexedLibraryVideos(scopedTo pathPrefixes: [String]?) throws -> [LibraryVideo] {
        let whereClause: String
        if let pathPrefixes, !pathPrefixes.isEmpty {
            let scopeCondition = SQLiteStatement.pathPrefixRangeCondition(
                column: "sf.subtitle_path",
                count: pathPrefixes.count
            )
            whereClause = "WHERE (\(scopeCondition))"
        } else {
            whereClause = ""
        }
        let statement = try database.prepare(
            """
            SELECT vf.id, sf.id, vf.path, vf.video_name, vf.duration,
                   sf.subtitle_path, sf.format
            FROM subtitle_files sf INDEXED BY idx_subtitle_files_subtitle_path
            JOIN subtitle_video_matches m ON m.subtitle_file_id = sf.id AND m.is_active = 1
            JOIN video_files vf ON vf.id = m.video_file_id
            \(whereClause)
            ORDER BY vf.path ASC, sf.subtitle_path ASC;
            """
        )

        if let pathPrefixes {
            try statement.bindPathPrefixRanges(pathPrefixes)
        }

        var videosByPath: [String: LibraryVideo] = [:]
        while try statement.step() {
            let subtitleFormat = SubtitleFormat(rawValue: statement.stringColumn(6)) ?? .srt
            let video = LibraryVideo(
                videoFileID: statement.int64Column(0),
                subtitleFileID: statement.int64Column(1),
                videoPath: statement.stringColumn(2),
                videoName: statement.stringColumn(3),
                duration: statement.nullableDoubleColumn(4),
                subtitlePath: statement.stringColumn(5),
                subtitleFormat: subtitleFormat
            )

            if let existing = videosByPath[video.videoPath] {
                if VideoSubtitles.compareSubtitles(
                    lhsSubtitlePath: video.subtitlePath,
                    lhsFormat: video.subtitleFormat,
                    rhsSubtitlePath: existing.subtitlePath,
                    rhsFormat: existing.subtitleFormat,
                    forVideoPath: video.videoPath
                ) {
                    videosByPath[video.videoPath] = video
                }
            } else {
                videosByPath[video.videoPath] = video
            }
        }

        return videosByPath.values.sorted { lhs, rhs in
            MediaSorting.compareLibraryVideos(lhs, rhs)
        }
    }

    private func indexedLibraryVideos(
        libraryID: Int64
    ) throws -> [LibraryVideo] {
        let statement = try database.prepare(
            """
            SELECT vf.id, sf.id, vf.path, vf.video_name, vf.duration,
                   sf.subtitle_path, sf.format
            FROM subtitle_files sf
            JOIN subtitle_video_matches m
              ON m.subtitle_file_id = sf.id AND m.is_active = 1
            JOIN video_files vf ON vf.id = m.video_file_id
            WHERE sf.library_id = ?
            ORDER BY vf.path ASC, sf.subtitle_path ASC;
            """
        )
        try statement.bind(libraryID, at: 1)
        var videosByPath: [String: LibraryVideo] = [:]
        while try statement.step() {
            let video = LibraryVideo(
                videoFileID: statement.int64Column(0),
                subtitleFileID: statement.int64Column(1),
                videoPath: statement.stringColumn(2),
                videoName: statement.stringColumn(3),
                duration: statement.nullableDoubleColumn(4),
                subtitlePath: statement.stringColumn(5),
                subtitleFormat: SubtitleFormat(
                    rawValue: statement.stringColumn(6)
                ) ?? .srt
            )
            if let existing = videosByPath[video.videoPath] {
                if VideoSubtitles.compareSubtitles(
                    lhsSubtitlePath: video.subtitlePath,
                    lhsFormat: video.subtitleFormat,
                    rhsSubtitlePath: existing.subtitlePath,
                    rhsFormat: existing.subtitleFormat,
                    forVideoPath: video.videoPath
                ) {
                    videosByPath[video.videoPath] = video
                }
            } else {
                videosByPath[video.videoPath] = video
            }
        }
        return videosByPath.values.sorted {
            MediaSorting.compareLibraryVideos($0, $1)
        }
    }

}
