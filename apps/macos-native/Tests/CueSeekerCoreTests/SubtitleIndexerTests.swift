import Darwin
import Foundation
import SQLite3
import Testing
@testable import CueSeekerCore

@Test
func indexesFolderIntoSQLiteSearchDatabase() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    try fixture.writeSubtitle(
        name: "Movie.srt",
        contents: """
        1
        00:00:01,000 --> 00:00:03,000
        Hello searchable world.

        2
        00:00:04,000 --> 00:00:06,000
        Another indexed line.

        """
    )
    try fixture.writeVideo(name: "Movie.mkv")

    let database = try IndexingDatabase(path: fixture.databaseURL)
    let indexer = SubtitleIndexer()

    let result = try indexer.index(folder: fixture.root, into: database)

    #expect(result.scannedSubtitleFiles == 1)
    #expect(result.indexedSubtitleFiles == 1)
    #expect(result.indexedSubtitleEntries == 2)
    #expect(result.skippedMissingVideo == 0)

    let searchResults = try SearchDatabase(path: fixture.databaseURL).searchPage("searchable", limit: 10).results
    #expect(searchResults.count == 1)
    #expect(searchResults[0].videoName == "Movie.mkv")
    #expect(searchResults[0].startMilliseconds == 1_000)

    let subtitleFiles = try database.subtitleFiles()
    #expect(subtitleFiles.count == 1)
    #expect(subtitleFiles[0].subtitlePath.hasSuffix("Movie.srt"))
    #expect(subtitleFiles[0].videoName == "Movie.mkv")
}

@Test
func indexesUTF16LEASSWithTheSameTextUsedByPlayback() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    let text = "時は来た"
    let contents = """
    [Script Info]
    ScriptType: v4.00+

    [Events]
    Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
    Dialogue: 0,0:00:01.00,0:00:03.00,Default,,0,0,0,,\(text)
    """
    var data = Data([0xFF, 0xFE])
    data.append(try #require(contents.data(using: .utf16LittleEndian)))
    let subtitleURL = fixture.root.appendingPathComponent("Episode.ass")
    try data.write(to: subtitleURL)
    try fixture.writeVideo(name: "Episode.mkv")

    let database = try IndexingDatabase(path: fixture.databaseURL)
    let result = try SubtitleIndexer().index(folder: fixture.root, into: database)
    let indexedSubtitlePath = try #require(
        try database.subtitleFiles().first?.subtitlePath
    )
    let playbackRecords = try PlaybackSubtitleDatabase(path: fixture.databaseURL)
        .cueLineRecords(forSubtitleFile: URL(fileURLWithPath: indexedSubtitlePath))

    #expect(result.indexedSubtitleFiles == 1)
    #expect(result.indexedSubtitleEntries == 1)
    #expect(playbackRecords.first?.line.content == text)
}

@Test
func indexingPrefersCompleteBasenameMatchAndStoresOneAssociation() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    try fixture.writeSubtitle(
        name: "Episode.reference-track.srt",
        contents: """
        1
        00:00:01,000 --> 00:00:03,000
        Complete basename priority.

        """
    )
    let exactVideo = try fixture.writeVideo(name: "Episode.reference-track.mkv")
    _ = try fixture.writeVideo(name: "Episode.mp4")

    let database = try IndexingDatabase(path: fixture.databaseURL)
    let result = try SubtitleIndexer().index(folder: fixture.root, into: database)
    let subtitleFiles = try database.subtitleFiles()
    let searchResults = try SearchDatabase(path: fixture.databaseURL).searchPage("priority", limit: 10).results
    let storedVideo = URL(
        fileURLWithPath: try #require(subtitleFiles.first?.videoPath)
    ).resolvingSymlinksInPath()
    let searchedVideo = URL(
        fileURLWithPath: try #require(searchResults.first?.videoPath)
    ).resolvingSymlinksInPath()

    #expect(result.indexedSubtitleFiles == 1)
    #expect(subtitleFiles.count == 1)
    #expect(storedVideo == exactVideo.resolvingSymlinksInPath())
    #expect(searchResults.count == 1)
    #expect(searchedVideo == exactVideo.resolvingSymlinksInPath())
}

@Test
func reindexingSwitchesFromFallbackToCompleteBasenameMatch() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    try fixture.writeSubtitle(
        name: "Episode.reference-track.srt",
        contents: """
        1
        00:00:01,000 --> 00:00:03,000
        Deterministic rematching.

        """
    )
    let fallbackVideo = try fixture.writeVideo(name: "Episode.mp4")

    let database = try IndexingDatabase(path: fixture.databaseURL)
    let indexer = SubtitleIndexer()

    let initialResult = try indexer.index(folder: fixture.root, into: database)
    let initialFiles = try database.subtitleFiles()

    let exactVideo = try fixture.writeVideo(name: "Episode.reference-track.mkv")
    let rematchedResult = try indexer.index(folder: fixture.root, into: database)
    let rematchedFiles = try database.subtitleFiles()
    let initialVideo = URL(
        fileURLWithPath: try #require(initialFiles.first?.videoPath)
    ).resolvingSymlinksInPath()
    let rematchedVideo = URL(
        fileURLWithPath: try #require(rematchedFiles.first?.videoPath)
    ).resolvingSymlinksInPath()

    #expect(initialResult.indexedSubtitleFiles == 1)
    #expect(initialFiles.count == 1)
    #expect(initialVideo == fallbackVideo.resolvingSymlinksInPath())
    #expect(rematchedResult.indexedSubtitleFiles == 0)
    #expect(rematchedResult.skippedUnchangedSubtitleFiles == 1)
    #expect(rematchedFiles.count == 1)
    #expect(rematchedVideo == exactVideo.resolvingSymlinksInPath())
}

@Test
func indexingSRTStoresLanguageAnalysisAfterVideoMatch() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    _ = try fixture.writeSubtitle(
        name: "Japanese.srt",
        contents: """
        1
        00:00:01,000 --> 00:00:03,000
        今日はみんなで映画を見に行きます。

        2
        00:00:04,000 --> 00:00:06,000
        明日は学校のあとで友達と話します。

        """
    )
    try fixture.writeVideo(name: "Japanese.mkv")

    let database = try IndexingDatabase(path: fixture.databaseURL)
    let indexer = SubtitleIndexer()

    let result = try indexer.index(folder: fixture.root, into: database)

    #expect(result.indexedSubtitleFiles == 1)
    let indexedSubtitlePath = try #require(try database.subtitleFiles().first?.subtitlePath)
    let indexedSubtitleURL = URL(fileURLWithPath: indexedSubtitlePath)
    #expect(try database.hasCurrentSubtitleLanguageManifest(forSubtitleFile: indexedSubtitleURL))

    let detections = try database.languageDetections(forSubtitleFile: indexedSubtitleURL)
    #expect(detections.count == 1)
    let detection = try #require(detections.first)
    #expect(detection.scope == .file)
    #expect(detection.languages == [.japanese])

    let storedRecords = try PlaybackSubtitleDatabase(path: fixture.databaseURL)
        .cueLineRecords(forSubtitleFile: indexedSubtitleURL)
    var cueGroupIDs: [Int64] = []
    for record in storedRecords where cueGroupIDs.last != record.cueGroupID {
        cueGroupIDs.append(record.cueGroupID)
    }
    let firstCueGroupID = try #require(cueGroupIDs.first)
    let secondCueGroupID = try #require(cueGroupIDs.dropFirst().first)
    let languagesByCueGroupID = try database.cueGroupLanguages(forSubtitleFile: indexedSubtitleURL)
    #expect(languagesByCueGroupID[firstCueGroupID] == [.japanese])
    #expect(languagesByCueGroupID[secondCueGroupID] == [.japanese])
}

@Test
func skipsSubtitleFileWhenMatchingVideoIsMissing() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    try fixture.writeSubtitle(
        name: "MissingVideo.srt",
        contents: """
        1
        00:00:01,000 --> 00:00:03,000
        This should not be indexed.

        """
    )

    let database = try IndexingDatabase(path: fixture.databaseURL)
    let indexer = SubtitleIndexer()

    // With zero valid pairs in the root, indexing throws noValidPairs and writes nothing.
    #expect(throws: SubtitleIndexingError.noValidPairs(path: fixture.root.standardizedMediaURL.mediaPath)) {
        _ = try indexer.index(folder: fixture.root, into: database)
    }
    #expect(try SearchDatabase(path: fixture.databaseURL).searchPage("indexed", limit: 10).results.isEmpty)

    // With at least one valid pair alongside, the missing-video subtitle is skipped cleanly.
    _ = try fixture.writeSubtitle(name: "Valid.srt", contents: validSRT(text: "Keep valid pair"))
    _ = try fixture.writeVideo(name: "Valid.mkv")
    let result = try indexer.index(folder: fixture.root, into: database)
    #expect(result.scannedSubtitleFiles == 2)
    #expect(result.indexedSubtitleFiles == 1)
    #expect(result.skippedMissingVideo == 1)
    #expect(try SearchDatabase(path: fixture.databaseURL).searchPage("indexed", limit: 10).results.isEmpty)
}

@Test
func reindexingFolderRemovesStaleSubtitleEntries() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    let subtitleURL = try fixture.writeSubtitle(
        name: "Episode.srt",
        contents: """
        1
        00:00:01,000 --> 00:00:03,000
        Old searchable text.

        """
    )
    try fixture.writeVideo(name: "Episode.mp4")
    _ = try fixture.writeSubtitle(name: "Keep.srt", contents: validSRT(text: "Retained sibling"))
    _ = try fixture.writeVideo(name: "Keep.mp4")

    let database = try IndexingDatabase(path: fixture.databaseURL)
    let indexer = SubtitleIndexer()

    _ = try indexer.index(folder: fixture.root, into: database)
    #expect(try SearchDatabase(path: fixture.databaseURL).searchPage("Old", limit: 10).results.count == 1)

    try FileManager.default.removeItem(at: subtitleURL)

    let result = try indexer.index(folder: fixture.root, into: database)

    #expect(result.scannedSubtitleFiles == 1)
    #expect(result.indexedSubtitleFiles == 0)
    #expect(try SearchDatabase(path: fixture.databaseURL).searchPage("Old", limit: 10).results.isEmpty)
    #expect(try database.subtitleFiles().map { URL(fileURLWithPath: $0.subtitlePath).lastPathComponent } == ["Keep.srt"])
}

@Test
func reindexingFolderReplacesChangedSubtitleContent() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    try fixture.writeSubtitle(
        name: "Episode.srt",
        contents: """
        1
        00:00:01,000 --> 00:00:03,000
        Old searchable text.

        """
    )
    try fixture.writeVideo(name: "Episode.mp4")

    let database = try IndexingDatabase(path: fixture.databaseURL)
    let indexer = SubtitleIndexer()

    _ = try indexer.index(folder: fixture.root, into: database)

    try fixture.writeSubtitle(
        name: "Episode.srt",
        contents: """
        1
        00:00:09,000 --> 00:00:11,000
        Fresh searchable text.

        """
    )

    let result = try indexer.index(folder: fixture.root, into: database)

    #expect(result.indexedSubtitleEntries == 1)
    #expect(try SearchDatabase(path: fixture.databaseURL).searchPage("Old", limit: 10).results.isEmpty)

    let freshResults = try SearchDatabase(path: fixture.databaseURL).searchPage("Fresh", limit: 10).results
    #expect(freshResults.count == 1)
    #expect(freshResults[0].startMilliseconds == 9_000)
}

@Test
func reindexingUnchangedSubtitleFileSkipsRewrite() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    try fixture.writeSubtitle(
        name: "Episode.srt",
        contents: """
        1
        00:00:01,000 --> 00:00:03,000
        Stable searchable text.

        """
    )
    try fixture.writeVideo(name: "Episode.mp4")

    let database = try IndexingDatabase(path: fixture.databaseURL)
    let indexer = SubtitleIndexer()

    let initialResult = try indexer.index(folder: fixture.root, into: database)
    let unchangedResult = try indexer.index(folder: fixture.root, into: database)

    #expect(initialResult.indexedSubtitleFiles == 1)
    #expect(unchangedResult.scannedSubtitleFiles == 1)
    #expect(unchangedResult.indexedSubtitleFiles == 0)
    #expect(unchangedResult.indexedSubtitleEntries == 0)
    #expect(unchangedResult.skippedUnchangedSubtitleFiles == 1)

    let searchResults = try SearchDatabase(path: fixture.databaseURL).searchPage("Stable", limit: 10).results
    #expect(searchResults.count == 1)
    #expect(searchResults[0].content == "Stable searchable text.")
}

@Test
func sameSizeAndModificationDateIsTreatedAsUnchanged() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    let subtitleURL = try fixture.writeSubtitle(
        name: "Episode.srt",
        contents: """
        1
        00:00:01,000 --> 00:00:03,000
        AAAA

        """
    )
    _ = try fixture.writeVideo(name: "Episode.mkv")
    let database = try IndexingDatabase(path: fixture.databaseURL)
    let indexer = SubtitleIndexer()
    _ = try indexer.index(folder: fixture.root, into: database)
    let indexedSubtitlePath = try #require(
        try database.subtitleFiles().first?.subtitlePath
    )
    let originalSubtitleID = try #require(
        try sqliteRowID(
            table: "subtitle_files",
            pathColumn: "subtitle_path",
            path: indexedSubtitlePath,
            databaseURL: fixture.databaseURL
        )
    )
    let originalModificationDate = try #require(
        try FileManager.default.attributesOfItem(
            atPath: subtitleURL.path
        )[.modificationDate] as? Date
    )

    // Replacing the content while keeping size and modification date is the
    // documented blind spot of the size + timestamp rule.
    try """
    1
    00:00:01,000 --> 00:00:03,000
    BBBB

    """.write(
        to: subtitleURL,
        atomically: false,
        encoding: .utf8
    )
    try FileManager.default.setAttributes(
        [.modificationDate: originalModificationDate],
        ofItemAtPath: subtitleURL.path
    )

    let result = try indexer.index(
        folder: fixture.root,
        into: database
    )

    #expect(result.indexedSubtitleFiles == 0)
    #expect(result.skippedUnchangedSubtitleFiles == 1)
    #expect(
        try SearchDatabase(path: fixture.databaseURL)
            .searchPage("AAAA", limit: 10).results.count == 1
    )
    #expect(
        try SearchDatabase(path: fixture.databaseURL)
            .searchPage("BBBB", limit: 10).results.isEmpty
    )
    #expect(
        try sqliteRowID(
            table: "subtitle_files",
            pathColumn: "subtitle_path",
            path: indexedSubtitlePath,
            databaseURL: fixture.databaseURL
        ) == originalSubtitleID
    )
}

@Test
func pendingAuxiliaryIndexWorkRetriesAfterUnchangedScan() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    _ = try fixture.writeSubtitle(
        name: "Episode.srt",
        contents: """
        1
        00:00:01,000 --> 00:00:03,000
        Retry metadata and presentation.

        """
    )
    let videoURL = try fixture.writeVideo(name: "Episode.mkv")
    let database = try IndexingDatabase(path: fixture.databaseURL)
    let probeLock = NSLock()
    nonisolated(unsafe) var probedPaths: [String] = []
    let probedMetadata = ProbedVideoMediaMetadata(
        durationSeconds: 120,
        videoWidth: 1920,
        videoHeight: 1080,
        frameRate: 24,
        videoCodec: "h264",
        audioTracks: []
    )
    let indexer = SubtitleIndexer(
        videoPlayabilityProbe: { url in
            probeLock.lock()
            probedPaths.append(url.mediaPath)
            probeLock.unlock()
            return .playable(probedMetadata)
        }
    )

    let initial = try indexer.index(
        folder: fixture.root,
        into: database
    )
    let libraryID = try #require(initial.libraryID)
    let indexedVideoPath = videoURL.standardizedMediaURL.mediaPath
    #expect(probedPaths == [indexedVideoPath])
    guard case .affectedFolders = initial.presentationRefreshRequest else {
        Issue.record("Expected an affected-folder presentation refresh")
        return
    }

    // Unchanged video with complete metadata is NOT re-probed, while pending
    // presentation retry still requests a fullLibrary refresh.
    probedPaths.removeAll()
    let retry = try indexer.index(
        folder: fixture.root,
        into: database
    )
    #expect(!retry.hasIndexedContentChanges)
    #expect(probedPaths.isEmpty)
    #expect(retry.presentationRefreshRequest == .fullLibrary)

    let libraryDatabase = try LibraryDatabase(path: fixture.databaseURL)
    try libraryDatabase.refreshPresentationAfterIndexedContentChange(libraryID: libraryID)

    let completed = try indexer.index(
        folder: fixture.root,
        into: database
    )
    #expect(probedPaths.isEmpty)
    #expect(completed.presentationRefreshRequest == .none)

    // A video recorded before audio tracks were has no track list, which the
    // next Index probes in Stage 3 and persists inside the single publish transaction.
    try executeDatabaseTestSQLite(
        at: fixture.databaseURL,
        "UPDATE video_files SET audio_tracks = NULL;"
    )
    let missingTracks = try indexer.index(
        folder: fixture.root,
        into: database
    )
    #expect(probedPaths == [indexedVideoPath])
    #expect(!missingTracks.hasIndexedContentChanges)
    #expect(missingTracks.refreshedVideoMetadata)
    #expect(try libraryDatabase.videoAudioTracks(forVideoFile: videoURL) != nil)

    // Without a metadata-producing probe (default core probe), an unchanged video
    // with NULL audio_tracks is not repeatedly treated as changed.
    try executeDatabaseTestSQLite(
        at: fixture.databaseURL,
        "UPDATE video_files SET audio_tracks = NULL;"
    )
    let defaultCoreRepeat = try SubtitleIndexer().index(folder: fixture.root, into: database)
    #expect(!defaultCoreRepeat.hasIndexedContentChanges)
}

@Test
func presentationFailureKeepsPublishedSearchAndRetriesUnchangedIndex()
    throws
{
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }
    _ = try fixture.writeSubtitle(
        name: "Episode 1.srt",
        contents: """
        1
        00:00:01,000 --> 00:00:03,000
        Existing presentation cue.

        """
    )
    _ = try fixture.writeVideo(name: "Episode 1.mkv")
    let database = try IndexingDatabase(path: fixture.databaseURL)
    let indexer = SubtitleIndexer()
    let initial = try indexer.index(
        folder: fixture.root,
        into: database
    )
    let libraryID = try #require(initial.libraryID)
    let libraryDatabase = try LibraryDatabase(
        path: fixture.databaseURL
    )
    try libraryDatabase
        .refreshPresentationAfterIndexedContentChange(
            libraryID: libraryID
        )
    #expect(
        try libraryDatabase.completeLibraryFolderSummaries(
            under: [fixture.root]
        ).first?.episodeCount == 1
    )

    try executeDatabaseTestSQLite(
        at: fixture.databaseURL,
        """
        CREATE TRIGGER reject_library_presentation_insert
        BEFORE INSERT ON library_video_rows
        BEGIN
            SELECT RAISE(ABORT, 'injected presentation failure');
        END;
        """
    )
    _ = try fixture.writeSubtitle(
        name: "Episode 2.srt",
        contents: """
        1
        00:00:04,000 --> 00:00:06,000
        Newly published searchable cue.

        """
    )
    _ = try fixture.writeVideo(name: "Episode 2.mkv")

    let published = try indexer.index(
        folder: fixture.root,
        into: database
    )
    #expect(
        try SearchDatabase(path: fixture.databaseURL)
            .searchPage("Newly published searchable cue", limit: 10).results.count == 1
    )
    var presentationFailed = false
    do {
        guard case .affectedFolders(let folderPaths) =
            published.presentationRefreshRequest
        else {
            Issue.record(
                "Expected a scoped presentation refresh request"
            )
            return
        }
        try libraryDatabase
            .refreshPresentationAfterIndexedContentChange(
                affectedFolderPaths: Set(folderPaths),
                clearingRetryForLibraryID: libraryID
            )
    } catch {
        presentationFailed = true
    }
    #expect(presentationFailed)
    #expect(
        try libraryDatabase.completeLibraryFolderSummaries(
            under: [fixture.root]
        ).first?.episodeCount == 1
    )

    let retry = try indexer.index(
        folder: fixture.root,
        into: database
    )
    #expect(!retry.hasIndexedContentChanges)
    #expect(retry.presentationRefreshRequest == .fullLibrary)

    try executeDatabaseTestSQLite(
        at: fixture.databaseURL,
        "DROP TRIGGER reject_library_presentation_insert;"
    )
    try libraryDatabase
        .refreshPresentationAfterIndexedContentChange(
            libraryID: libraryID
        )
    #expect(
        try libraryDatabase.completeLibraryFolderSummaries(
            under: [fixture.root]
        ).first?.episodeCount == 2
    )
    #expect(
        try indexer.index(
            folder: fixture.root,
            into: database
        ).presentationRefreshRequest == .none
    )
}

@Test
func unchangedIndexDoesNotWriteIndexedResourcesOrDerivedRows() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    _ = try fixture.writeSubtitle(
        name: "Episode.srt",
        contents: """
        1
        00:00:01,000 --> 00:00:03,000
        Stable incremental text.

        """
    )
    _ = try fixture.writeVideo(name: "Episode.mkv")

    let database = try IndexingDatabase(path: fixture.databaseURL)
    let indexer = SubtitleIndexer()
    _ = try indexer.index(folder: fixture.root, into: database)
    let libraryDatabase = try LibraryDatabase(path: fixture.databaseURL)
    try libraryDatabase.refreshPresentationAfterIndexedContentChange()
    let ftsRowsBefore = try queryString(
        at: fixture.databaseURL,
        sql: """
        SELECT GROUP_CONCAT(rowid || ':' || cue_group_id, ',')
        FROM subtitle_cue_groups_fts;
        """
    )

    try executeSQLite(
        at: fixture.databaseURL,
        """
        CREATE TRIGGER reject_unchanged_cue_line_insert
        BEFORE INSERT ON subtitle_cue_lines
        BEGIN SELECT RAISE(ABORT, 'unexpected cue line insert'); END;
        CREATE TRIGGER reject_unchanged_cue_line_update
        BEFORE UPDATE ON subtitle_cue_lines
        BEGIN SELECT RAISE(ABORT, 'unexpected cue line update'); END;
        CREATE TRIGGER reject_unchanged_cue_line_delete
        BEFORE DELETE ON subtitle_cue_lines
        BEGIN SELECT RAISE(ABORT, 'unexpected cue line delete'); END;
        CREATE TRIGGER reject_unchanged_cue_group_insert
        BEFORE INSERT ON subtitle_cue_groups
        BEGIN SELECT RAISE(ABORT, 'unexpected cue group insert'); END;
        CREATE TRIGGER reject_unchanged_cue_group_update
        BEFORE UPDATE ON subtitle_cue_groups
        BEGIN SELECT RAISE(ABORT, 'unexpected cue group update'); END;
        CREATE TRIGGER reject_unchanged_cue_group_delete
        BEFORE DELETE ON subtitle_cue_groups
        BEGIN SELECT RAISE(ABORT, 'unexpected cue group delete'); END;
        CREATE TRIGGER reject_unchanged_search_order_insert
        BEFORE INSERT ON subtitle_search_order_rows
        BEGIN SELECT RAISE(ABORT, 'unexpected search order insert'); END;
        CREATE TRIGGER reject_unchanged_search_order_update
        BEFORE UPDATE ON subtitle_search_order_rows
        BEGIN SELECT RAISE(ABORT, 'unexpected search order update'); END;
        CREATE TRIGGER reject_unchanged_search_order_delete
        BEFORE DELETE ON subtitle_search_order_rows
        BEGIN SELECT RAISE(ABORT, 'unexpected search order delete'); END;
        CREATE TRIGGER reject_unchanged_video_update
        BEFORE UPDATE ON video_files
        BEGIN SELECT RAISE(ABORT, 'unexpected video update'); END;
        """
    )

    let result = try indexer.index(folder: fixture.root, into: database)

    #expect(result.skippedUnchangedSubtitleFiles == 1)
    #expect(!result.hasIndexedContentChanges)
    #expect(
        try queryString(
            at: fixture.databaseURL,
            sql: """
            SELECT GROUP_CONCAT(rowid || ':' || cue_group_id, ',')
            FROM subtitle_cue_groups_fts;
            """
        ) == ftsRowsBefore
    )
}

@Test
func changingOneSubtitleDoesNotRewriteUnrelatedFolderIndexRows() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    let firstSubtitle = try fixture.writeSubtitle(
        name: "First/Episode.srt",
        contents: """
        1
        00:00:01,000 --> 00:00:03,000
        First original text.

        """
    )
    _ = try fixture.writeVideo(name: "First/Episode.mkv")
    _ = try fixture.writeSubtitle(
        name: "Second/Episode.srt",
        contents: """
        1
        00:00:01,000 --> 00:00:03,000
        Second stable text.

        """
    )
    _ = try fixture.writeVideo(name: "Second/Episode.mkv")

    let database = try IndexingDatabase(path: fixture.databaseURL)
    let indexer = SubtitleIndexer()
    _ = try indexer.index(folder: fixture.root, into: database)
    let libraryDatabase = try LibraryDatabase(path: fixture.databaseURL)
    try libraryDatabase.refreshPresentationAfterIndexedContentChange()
    let secondSubtitleID = try queryInt(
        at: fixture.databaseURL,
        sql: """
        SELECT id FROM subtitle_files
        WHERE subtitle_path LIKE '%/Second/Episode.srt';
        """
    )
    let secondCueID = try queryInt(
        at: fixture.databaseURL,
        sql: """
        SELECT id FROM subtitle_cue_lines
        WHERE subtitle_file_id = \(secondSubtitleID);
        """
    )
    let secondFTSRowID = try queryInt(
        at: fixture.databaseURL,
        sql: """
        SELECT f.rowid
        FROM subtitle_cue_groups_fts f
        JOIN subtitle_cue_groups g ON g.id = f.cue_group_id
        WHERE g.subtitle_file_id = \(secondSubtitleID);
        """
    )
    try executeSQLite(
        at: fixture.databaseURL,
        """
        CREATE TRIGGER reject_unrelated_search_order_delete
        BEFORE DELETE ON subtitle_search_order_rows
        WHEN OLD.subtitle_file_id = \(secondSubtitleID)
        BEGIN SELECT RAISE(ABORT, 'unrelated search order delete'); END;
        CREATE TRIGGER reject_unrelated_search_order_update
        BEFORE UPDATE ON subtitle_search_order_rows
        WHEN OLD.subtitle_file_id = \(secondSubtitleID)
          OR NEW.subtitle_file_id = \(secondSubtitleID)
        BEGIN SELECT RAISE(ABORT, 'unrelated search order update'); END;
        CREATE TRIGGER reject_unrelated_search_order_insert
        BEFORE INSERT ON subtitle_search_order_rows
        WHEN NEW.subtitle_file_id = \(secondSubtitleID)
        BEGIN SELECT RAISE(ABORT, 'unrelated search order insert'); END;
        CREATE TRIGGER reject_unrelated_library_row_delete
        BEFORE DELETE ON library_video_rows
        WHEN OLD.subtitle_file_id = \(secondSubtitleID)
        BEGIN SELECT RAISE(ABORT, 'unrelated Library row delete'); END;
        CREATE TRIGGER reject_unrelated_library_row_update
        BEFORE UPDATE ON library_video_rows
        WHEN OLD.subtitle_file_id = \(secondSubtitleID)
          OR NEW.subtitle_file_id = \(secondSubtitleID)
        BEGIN SELECT RAISE(ABORT, 'unrelated Library row update'); END;
        CREATE TRIGGER reject_unrelated_library_row_insert
        BEFORE INSERT ON library_video_rows
        WHEN NEW.subtitle_file_id = \(secondSubtitleID)
        BEGIN SELECT RAISE(ABORT, 'unrelated Library row insert'); END;
        """
    )

    try """
    1
    00:00:01,000 --> 00:00:03,000
    First changed text.

    """.write(to: firstSubtitle, atomically: true, encoding: .utf8)
    let result = try indexer.index(folder: fixture.root, into: database)
    try libraryDatabase.refreshPresentationAfterIndexedContentChange(
        affectedFolderPaths: Set(result.affectedFolderPaths)
    )

    #expect(result.changedSubtitlePaths.count == 1)
    #expect(
        URL(fileURLWithPath: try #require(result.changedSubtitlePaths.first))
            .resolvingSymlinksInPath()
            == firstSubtitle.resolvingSymlinksInPath()
    )
    #expect(
        result.affectedFolderPaths.count == 1
    )
    #expect(
        URL(fileURLWithPath: try #require(result.affectedFolderPaths.first))
            .resolvingSymlinksInPath()
            == firstSubtitle.deletingLastPathComponent()
                .resolvingSymlinksInPath()
    )
    #expect(
        try queryInt(
            at: fixture.databaseURL,
            sql: """
            SELECT id FROM subtitle_cue_lines
            WHERE subtitle_file_id = \(secondSubtitleID);
            """
        ) == secondCueID
    )
    #expect(
        try queryInt(
            at: fixture.databaseURL,
            sql: """
            SELECT f.rowid
            FROM subtitle_cue_groups_fts f
            JOIN subtitle_cue_groups g ON g.id = f.cue_group_id
            WHERE g.subtitle_file_id = \(secondSubtitleID);
            """
        ) == secondFTSRowID
    )
}

@Test
func failedMultiFilePublicationRollsBackTheWholeLibraryIndex() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    _ = try fixture.writeSubtitle(
        name: "First.srt",
        contents: """
        1
        00:00:01,000 --> 00:00:03,000
        Original first.

        """
    )
    _ = try fixture.writeSubtitle(
        name: "Second.srt",
        contents: """
        1
        00:00:04,000 --> 00:00:06,000
        Original second.

        """
    )
    _ = try fixture.writeVideo(name: "First.mkv")
    _ = try fixture.writeVideo(name: "Second.mkv")

    let database = try IndexingDatabase(path: fixture.databaseURL)
    let indexer = SubtitleIndexer()
    _ = try indexer.index(folder: fixture.root, into: database)

    _ = try fixture.writeSubtitle(
        name: "First.srt",
        contents: """
        1
        00:00:01,000 --> 00:00:03,000
        Updated first.

        """
    )
    _ = try fixture.writeSubtitle(
        name: "Second.srt",
        contents: """
        1
        00:00:04,000 --> 00:00:06,000
        Updated second.

        """
    )
    try executeSQLite(
        at: fixture.databaseURL,
        """
        CREATE TRIGGER reject_second_index_write
        BEFORE INSERT ON subtitle_cue_lines
        WHEN NEW.content = 'Updated second.'
        BEGIN
            SELECT RAISE(ABORT, 'injected publication failure');
        END;
        """
    )

    #expect(throws: (any Error).self) {
        try indexer.index(folder: fixture.root, into: database)
    }

    let search = try SearchDatabase(path: fixture.databaseURL)
    #expect(try search.searchPage("Original first", limit: 10).results.count == 1)
    #expect(try search.searchPage("Original second", limit: 10).results.count == 1)
    #expect(try search.searchPage("Updated first", limit: 10).results.isEmpty)
    #expect(try search.searchPage("Updated second", limit: 10).results.isEmpty)
}

@Test
func malformedSubtitleEvictsItsStaleIndexWhileOtherFilesPublish() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    _ = try fixture.writeSubtitle(
        name: "Episode.srt",
        contents: """
        1
        00:00:01,000 --> 00:00:03,000
        Last successful text.

        """
    )
    _ = try fixture.writeVideo(name: "Episode.mkv")
    _ = try fixture.writeSubtitle(
        name: "Other.srt",
        contents: """
        1
        00:00:04,000 --> 00:00:06,000
        Original other text.

        """
    )
    _ = try fixture.writeVideo(name: "Other.mkv")

    let database = try IndexingDatabase(path: fixture.databaseURL)
    let indexer = SubtitleIndexer()
    _ = try indexer.index(folder: fixture.root, into: database)
    _ = try fixture.writeSubtitle(
        name: "Episode.srt",
        contents: """
        1
        this is not a time range
        Broken replacement.

        """
    )
    _ = try fixture.writeSubtitle(
        name: "Other.srt",
        contents: """
        1
        00:00:04,000 --> 00:00:06,000
        Updated other text.

        """
    )

    let result = try indexer.index(folder: fixture.root, into: database)

    #expect(result.indexedSubtitleFiles == 1)
    #expect(result.skippedUnreadableSubtitle == 1)
    #expect(result.failedFiles.count == 1)
    #expect(result.failedFiles.first?.path.hasSuffix("Episode.srt") == true)
    #expect(
        try SearchDatabase(path: fixture.databaseURL)
            .searchPage("Last successful", limit: 10).results
            .isEmpty
    )
    #expect(
        try SearchDatabase(path: fixture.databaseURL)
            .searchPage("Updated other", limit: 10).results
            .count == 1
    )
    #expect(
        try SearchDatabase(path: fixture.databaseURL)
            .searchPage("Original other", limit: 10).results
            .isEmpty
    )
}

@Test
func unreadableSubtitleEvictsItsStaleIndexWhileOtherFilesPublish() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    let unreadable = try fixture.writeSubtitle(
        name: "Unreadable.srt",
        contents: validSRT(text: "Original unreadable text.")
    )
    _ = try fixture.writeVideo(name: "Unreadable.mkv")
    _ = try fixture.writeSubtitle(
        name: "Other.srt",
        contents: validSRT(text: "Original readable text.")
    )
    _ = try fixture.writeVideo(name: "Other.mkv")

    let database = try IndexingDatabase(path: fixture.databaseURL)
    _ = try SubtitleIndexer().index(folder: fixture.root, into: database)
    _ = try fixture.writeSubtitle(
        name: "Unreadable.srt",
        contents: validSRT(text: "Unreadable replacement text.")
    )
    _ = try fixture.writeSubtitle(
        name: "Other.srt",
        contents: validSRT(text: "Updated readable text.")
    )

    let indexer = SubtitleIndexer(loadSubtitleData: { file in
        if file.lastPathComponent == unreadable.lastPathComponent {
            throw CocoaError(.fileReadNoPermission)
        }
        return try Data(contentsOf: file)
    })
    let result = try indexer.index(folder: fixture.root, into: database)
    let search = try SearchDatabase(path: fixture.databaseURL)

    #expect(result.indexedSubtitleFiles == 1)
    #expect(result.failedFiles.count == 1)
    #expect(try search.searchPage("Original unreadable", limit: 10).results.isEmpty)
    #expect(try search.searchPage("Unreadable replacement", limit: 10).results.isEmpty)
    #expect(try search.searchPage("Updated readable", limit: 10).results.count == 1)
}

@Test
func subtitleChangedDuringPreparationIsSkippedWithoutMixingFileStates() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    let subtitle = try fixture.writeSubtitle(
        name: "Episode.srt",
        contents: validSRT(text: "Last consistent text.")
    )
    _ = try fixture.writeVideo(name: "Episode.mkv")
    let database = try IndexingDatabase(path: fixture.databaseURL)
    _ = try SubtitleIndexer().index(folder: fixture.root, into: database)
    _ = try fixture.writeSubtitle(
        name: "Episode.srt",
        contents: validSRT(text: "Prepared but stale text.")
    )

    let indexer = SubtitleIndexer(loadSubtitleData: { file in
        let data = try Data(contentsOf: file)
        if file.lastPathComponent == subtitle.lastPathComponent {
            try validSRT(text: "Changed during preparation.").write(
                to: file,
                atomically: false,
                encoding: .utf8
            )
        }
        return data
    })
    let result = try indexer.index(folder: fixture.root, into: database)
    let search = try SearchDatabase(path: fixture.databaseURL)

    #expect(result.indexedSubtitleFiles == 0)
    #expect(result.failedFiles.count == 1)
    #expect(try search.searchPage("Last consistent", limit: 10).results.count == 1)
    #expect(try search.searchPage("Prepared but stale", limit: 10).results.isEmpty)
    #expect(try search.searchPage("Changed during preparation", limit: 10).results.isEmpty)
}

@Test
func videoDirectoryFailureCancelsPublicationAndPreservesLastIndex() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    _ = try fixture.writeSubtitle(
        name: "Episode.srt",
        contents: validSRT(text: "Last published video match.")
    )
    _ = try fixture.writeVideo(name: "Episode.mkv")
    let database = try IndexingDatabase(path: fixture.databaseURL)
    _ = try SubtitleIndexer().index(folder: fixture.root, into: database)
    _ = try fixture.writeSubtitle(
        name: "Episode.srt",
        contents: validSRT(text: "Must not publish after video scan failure.")
    )
    let indexer = SubtitleIndexer(
        matcher: VideoMatcher(
            fileManager: FailingDirectoryFileManager(
                path: fixture.root.path
            )
        )
    )

    #expect(throws: SubtitleIndexingError.self) {
        try indexer.index(folder: fixture.root, into: database)
    }
    let search = try SearchDatabase(path: fixture.databaseURL)
    #expect(try search.searchPage("Last published video match", limit: 10).results.count == 1)
    #expect(try search.searchPage("Must not publish", limit: 10).results.isEmpty)
}

@Test
func reversedSRTBlockIsSkippedWhileValidBlocksPublish() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    let subtitleURL = try fixture.writeSubtitle(
        name: "Episode.srt",
        contents: """
        1
        00:00:01,000 --> 00:00:03,000
        First Cue

        2
        00:00:04,000 --> 00:00:06,000
        Second Cue

        """
    )
    _ = try fixture.writeVideo(name: "Episode.mkv")
    let database = try IndexingDatabase(path: fixture.databaseURL)
    let indexer = SubtitleIndexer()
    _ = try indexer.index(folder: fixture.root, into: database)
    let originalModificationDate = try #require(
        try FileManager.default.attributesOfItem(
            atPath: subtitleURL.path
        )[.modificationDate] as? Date
    )
    try """
    1
    00:00:01,000 --> 00:00:03,000
    First Cue

    2
    00:00:06,000 --> 00:00:04,000
    Second Cue

    """.write(
        to: subtitleURL,
        atomically: false,
        encoding: .utf8
    )
    try FileManager.default.setAttributes(
        [
            .modificationDate:
                originalModificationDate.addingTimeInterval(1)
        ],
        ofItemAtPath: subtitleURL.path
    )

    let result = try indexer.index(
        folder: fixture.root,
        into: database
    )
    let search = try SearchDatabase(path: fixture.databaseURL)

    #expect(result.indexedSubtitleFiles == 1)
    #expect(try search.searchPage("First Cue", limit: 10).results.count == 1)
    #expect(try search.searchPage("Second Cue", limit: 10).results.isEmpty)
}

@Test
func reindexingUnchangedSubtitleFileRefreshesVideoFileMetadata() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    try fixture.writeSubtitle(
        name: "Episode.srt",
        contents: """
        1
        00:00:01,000 --> 00:00:03,000
        Stable searchable text.

        """
    )
    let videoURL = try fixture.writeVideo(name: "Episode.mp4")

    let database = try IndexingDatabase(path: fixture.databaseURL)
    let indexer = SubtitleIndexer()

    _ = try indexer.index(folder: fixture.root, into: database)
    try Data(repeating: 0x42, count: 16).write(to: videoURL)

    let unchangedResult = try indexer.index(folder: fixture.root, into: database)
    let coverVideos = try LibraryCoverDatabase(path: fixture.databaseURL).libraryCoverEligibleVideos(under: [fixture.root])
    let coverVideo = try #require(coverVideos.first)

    #expect(unchangedResult.skippedUnchangedSubtitleFiles == 1)
    #expect(unchangedResult.changedSubtitlePaths.isEmpty)
    let affectedVideoPath = try #require(
        unchangedResult.affectedVideoPaths.first
    )
    #expect(unchangedResult.affectedVideoPaths.count == 1)
    #expect(
        URL(fileURLWithPath: affectedVideoPath).lastPathComponent
            == videoURL.lastPathComponent
    )
    #expect(
        URL(fileURLWithPath: affectedVideoPath)
            .deletingLastPathComponent().lastPathComponent
            == fixture.root.lastPathComponent
    )
    #expect(unchangedResult.hasIndexedContentChanges)
    #expect(coverVideo.fileSize == 16)
}

@Test
func reindexingUnchangedSubtitleFileWithoutLanguageManifestRewritesOnce() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    let contents = """
    1
    00:00:01,000 --> 00:00:03,000
    今日はみんなで映画を見に行きます。

    """
    _ = try fixture.writeSubtitle(name: "Episode.srt", contents: contents)
    _ = try fixture.writeVideo(name: "Episode.mp4")
    let scannedSubtitleURL = try #require(SubtitleFileScanner().scanSubtitleFiles(in: fixture.root).first)
    let videoURL = try #require(
        try VideoMatcher().matchingVideo(for: scannedSubtitleURL)
    )
    let metadata = try fixture.subtitleFileMetadata(for: scannedSubtitleURL)

    try DatabaseBootstrap.prepare(at: fixture.databaseURL)
    let database = try IndexingDatabase(path: fixture.databaseURL)
    try database.replaceEntries(
        subtitleFile: scannedSubtitleURL,
        videoFile: videoURL,
        entries: SRTParser.parse(contents),
        fileSize: metadata.fileSize,
        modifiedAt: metadata.modifiedAt
    )

    #expect(try !database.hasCurrentSubtitleLanguageManifest(forSubtitleFile: scannedSubtitleURL))

    let indexer = SubtitleIndexer()
    let result = try indexer.index(folder: fixture.root, into: database)

    #expect(result.scannedSubtitleFiles == 1)
    #expect(result.indexedSubtitleFiles == 1)
    #expect(result.skippedUnchangedSubtitleFiles == 0)
    #expect(try database.hasCurrentSubtitleLanguageManifest(forSubtitleFile: scannedSubtitleURL))
}

@Test
func indexesASSFilesAsGroupedCueResults() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    try fixture.writeSubtitle(
        name: "Movie.scjp.ass",
        contents: """
        [Script Info]
        PlayResX: 1920
        PlayResY: 1080

        [V4+ Styles]
        Format: Name, Alignment, MarginL, MarginR, MarginV
        Style: Top,8,20,20,40
        Style: Bottom,2,20,20,30

        [Events]
        Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
        Dialogue: 0,0:00:01.00,0:00:03.00,Bottom,,0,0,0,,English line
        Dialogue: 0,0:00:01.00,0:00:03.00,Top,,0,0,0,,日本語ライン
        Dialogue: 0,0:00:04.00,0:00:06.00,Bottom,,0,0,0,,Another line
        """
    )
    try fixture.writeVideo(name: "Movie.mkv")

    let database = try IndexingDatabase(path: fixture.databaseURL)
    let indexer = SubtitleIndexer()

    let result = try indexer.index(folder: fixture.root, into: database)

    #expect(result.scannedSubtitleFiles == 1)
    #expect(result.indexedSubtitleFiles == 1)
    #expect(result.indexedSubtitleEntries == 2)

    let searchResults = try SearchDatabase(path: fixture.databaseURL).searchPage("English", limit: 10).results
    #expect(searchResults.count == 1)
    #expect(searchResults[0].subtitleFormat == .ass)
    #expect(searchResults[0].videoName == "Movie.mkv")
    #expect(searchResults[0].cueLines == ["English line"])
    #expect(searchResults[0].cueGroupLines == ["日本語ライン", "English line"])
    #expect(searchResults[0].startMilliseconds == 1_000)

    let kanaResults = try SearchDatabase(path: fixture.databaseURL).searchPage("ライン", limit: 10).results
    #expect(kanaResults.count == 1)
    #expect(kanaResults[0].subtitleFormat == .ass)
    #expect(kanaResults[0].cueLines == ["日本語ライン"])
    #expect(kanaResults[0].cueGroupLines == ["日本語ライン", "English line"])
}

@Test
func indexingASSStoresUsedStyleLanguageAnalysisOnly() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    _ = try fixture.writeSubtitle(
        name: "Bilingual.ass",
        contents: """
        [Script Info]
        PlayResX: 1920
        PlayResY: 1080

        [V4+ Styles]
        Format: Name, Alignment, MarginL, MarginR, MarginV
        Style: JP,2,20,20,30
        Style: CN,8,20,20,40
        Style: Unused,2,20,20,30

        [Events]
        Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
        Dialogue: 0,0:00:01.00,0:00:03.00,JP,,0,0,0,,今日はライブの準備をします
        Dialogue: 0,0:00:01.00,0:00:03.00,CN,,0,0,0,,我们今天准备演出，大家一起学习新的歌曲。
        Dialogue: 0,0:00:04.00,0:00:06.00,JP,,0,0,0,,明日はスタジオで練習します
        """
    )
    try fixture.writeVideo(name: "Bilingual.mkv")

    let database = try IndexingDatabase(path: fixture.databaseURL)
    let indexer = SubtitleIndexer()

    let result = try indexer.index(folder: fixture.root, into: database)

    #expect(result.indexedSubtitleFiles == 1)
    let indexedSubtitlePath = try #require(try database.subtitleFiles().first?.subtitlePath)
    let indexedSubtitleURL = URL(fileURLWithPath: indexedSubtitlePath)
    #expect(try database.hasCurrentSubtitleLanguageManifest(forSubtitleFile: indexedSubtitleURL))

    let detections = try database.languageDetections(forSubtitleFile: indexedSubtitleURL)
    #expect(detections.map(\.scopeKey) == ["CN", "JP"])
    #expect(detections.first { $0.scopeKey == "CN" }?.languages == [.simplifiedChinese])
    #expect(detections.first { $0.scopeKey == "JP" }?.languages == [.japanese])

    let storedRecords = try PlaybackSubtitleDatabase(path: fixture.databaseURL)
        .cueLineRecords(forSubtitleFile: indexedSubtitleURL)
    var cueGroupIDs: [Int64] = []
    for record in storedRecords where cueGroupIDs.last != record.cueGroupID {
        cueGroupIDs.append(record.cueGroupID)
    }
    let firstCueGroupID = try #require(cueGroupIDs.first)
    let secondCueGroupID = try #require(cueGroupIDs.dropFirst().first)
    let languagesByCueGroupID = try database.cueGroupLanguages(forSubtitleFile: indexedSubtitleURL)
    #expect(languagesByCueGroupID[firstCueGroupID] == [.japanese, .simplifiedChinese])
    #expect(languagesByCueGroupID[secondCueGroupID] == [.japanese])
}

@Test
func addingASSStylesDoesNotChangeUnmodifiedJapaneseCueIDs() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    let subtitleURL = try fixture.writeSubtitle(
        name: "Bilingual.ass",
        contents: """
        [Events]
        Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
        Dialogue: 0,0:00:01.00,0:00:03.00,JP,,0,0,0,,今日はライブの準備をします
        Dialogue: 0,0:00:04.00,0:00:06.00,JP,,0,0,0,,明日はスタジオで練習します
        """
    )
    _ = try fixture.writeVideo(name: "Bilingual.mkv")

    let database = try IndexingDatabase(path: fixture.databaseURL)
    let indexer = SubtitleIndexer()
    _ = try indexer.index(folder: fixture.root, into: database)
    let search = try SearchDatabase(path: fixture.databaseURL)
    let firstCueID = try #require(try search.searchPage("ライブ", limit: 10).results.first?.entryID)
    let secondCueID = try #require(try search.searchPage("スタジオ", limit: 10).results.first?.entryID)

    try """
    [Events]
    Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
    Dialogue: 0,0:00:01.00,0:00:03.00,CN,,0,0,0,,今天准备演出
    Dialogue: 0,0:00:01.00,0:00:03.00,JP,,0,0,0,,今日はライブの準備をします
    Dialogue: 0,0:00:04.00,0:00:06.00,CN,,0,0,0,,明天去录音室练习
    Dialogue: 0,0:00:04.00,0:00:06.00,JP,,0,0,0,,明日はスタジオで練習します
    """.write(to: subtitleURL, atomically: false, encoding: .utf8)
    _ = try indexer.index(folder: fixture.root, into: database)

    #expect(try search.searchPage("ライブ", limit: 10).results.first?.entryID == firstCueID)
    #expect(try search.searchPage("スタジオ", limit: 10).results.first?.entryID == secondCueID)
}

@Test
func ambiguousSameTimeSRTContentChangesReceiveNewCueIDs() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    let subtitleURL = try fixture.writeSubtitle(
        name: "Ambiguous.srt",
        contents: """
        1
        00:00:01,000 --> 00:00:03,000
        First original.

        2
        00:00:01,000 --> 00:00:03,000
        Second original.

        """
    )
    _ = try fixture.writeVideo(name: "Ambiguous.mkv")

    let database = try IndexingDatabase(path: fixture.databaseURL)
    let indexer = SubtitleIndexer()
    _ = try indexer.index(folder: fixture.root, into: database)
    let search = try SearchDatabase(path: fixture.databaseURL)
    let oldCueIDs = Set([
        try #require(try search.searchPage("First original", limit: 10).results.first?.entryID),
        try #require(try search.searchPage("Second original", limit: 10).results.first?.entryID)
    ])

    try """
    1
    00:00:01,000 --> 00:00:03,000
    First replacement text.

    2
    00:00:01,000 --> 00:00:03,000
    Second replacement text.

    """.write(to: subtitleURL, atomically: false, encoding: .utf8)
    _ = try indexer.index(folder: fixture.root, into: database)

    let newCueIDs = Set([
        try #require(try search.searchPage("First replacement", limit: 10).results.first?.entryID),
        try #require(try search.searchPage("Second replacement", limit: 10).results.first?.entryID)
    ])
    #expect(oldCueIDs.isDisjoint(with: newCueIDs))
}

@Test
func inheritedTextChangeNoticeLastsForOneSuccessfulIndex() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    let subtitleURL = try fixture.writeSubtitle(
        name: "Changed.srt",
        contents: """
        1
        00:00:01,000 --> 00:00:03,000
        Previous text.

        """
    )
    _ = try fixture.writeVideo(name: "Changed.mkv")

    let database = try IndexingDatabase(path: fixture.databaseURL)
    let indexer = SubtitleIndexer()
    _ = try indexer.index(folder: fixture.root, into: database)
    let search = try SearchDatabase(path: fixture.databaseURL)
    let originalCueID = try #require(try search.searchPage("Previous", limit: 10).results.first?.entryID)

    try """
    1
    00:00:01,000 --> 00:00:03,000
    Current edited text.

    """.write(to: subtitleURL, atomically: false, encoding: .utf8)
    _ = try indexer.index(folder: fixture.root, into: database)

    #expect(try search.searchPage("Current edited", limit: 10).results.first?.entryID == originalCueID)
    #expect(
        try queryString(
            at: fixture.databaseURL,
            sql: """
            SELECT previous_content || '|' || current_content
            FROM cue_change_notices
            WHERE cue_id = \(originalCueID);
            """
        ) == "Previous text.|Current edited text."
    )

    _ = try indexer.index(folder: fixture.root, into: database)
    #expect(
        try queryInt(
            at: fixture.databaseURL,
            sql: "SELECT COUNT(*) FROM cue_change_notices WHERE cue_id = \(originalCueID);"
        ) == 0
    )
}

@Test
func indexesASSFontReferencesAndSkipsUnchangedAfterManifest() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    _ = try fixture.writeSubtitle(
        name: "Episode.ass",
        contents: """
        [Script Info]
        PlayResX: 1920
        PlayResY: 1080

        [V4+ Styles]
        Format: Name, Fontname, Fontsize
        Style: Default,华文中宋,42
        Style: Title,EPSON 太明朝体Ｂ,28

        [Events]
        Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
        Dialogue: 0,0:00:01.00,0:00:03.00,Default,,0,0,0,,{\\fn汉仪小隶书简}Styled text
        Dialogue: 0,0:00:04.00,0:00:05.00,Title,,0,0,0,,Plain title
        """
    )
    try fixture.writeVideo(name: "Episode.mkv")

    let database = try IndexingDatabase(path: fixture.databaseURL)
    let indexer = SubtitleIndexer()

    let initialResult = try indexer.index(folder: fixture.root, into: database)
    let indexedSubtitlePath = try #require(try database.subtitleFiles().first?.subtitlePath)
    let indexedSubtitleURL = URL(fileURLWithPath: indexedSubtitlePath)
    let playback = try PlaybackSubtitleDatabase(path: fixture.databaseURL)
    let references = try playback.assFontReferences(forSubtitleFile: indexedSubtitleURL)
    let unchangedResult = try indexer.index(folder: fixture.root, into: database)

    #expect(initialResult.indexedSubtitleFiles == 1)
    #expect(references.map(\.fontName) == ["华文中宋", "EPSON 太明朝体Ｂ", "汉仪小隶书简"])
    #expect(references.map(\.source) == [.style, .style, .inlineOverride])
    #expect(try playback.hasCurrentASSFontReferenceManifest(forSubtitleFile: indexedSubtitleURL))
    #expect(unchangedResult.indexedSubtitleFiles == 0)
    #expect(unchangedResult.skippedUnchangedSubtitleFiles == 1)
}

@Test
func reindexesUnchangedSubtitleWhenCueIndexAlgorithmVersionIsStale() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    _ = try fixture.writeSubtitle(
        name: "Episode.srt",
        contents: """
        1
        00:00:01,000 --> 00:00:03,000
        Versioned searchable text.

        """
    )
    try fixture.writeVideo(name: "Episode.mkv")

    let database = try IndexingDatabase(path: fixture.databaseURL)
    let indexer = SubtitleIndexer()

    let initialResult = try indexer.index(folder: fixture.root, into: database)
    let initialMetadata = try #require(try database.subtitleFiles().first)
    try executeSQLite(
        at: fixture.databaseURL,
        "UPDATE subtitle_files SET index_algorithm_version = 0;"
    )

    let staleVersionResult = try indexer.index(folder: fixture.root, into: database)
    let refreshedMetadata = try #require(try database.subtitleFiles().first)

    #expect(initialResult.indexedSubtitleFiles == 1)
    #expect(initialMetadata.indexAlgorithmVersion == SubtitleCueIndexingRules.algorithmVersion)
    #expect(staleVersionResult.indexedSubtitleFiles == 1)
    #expect(staleVersionResult.skippedUnchangedSubtitleFiles == 0)
    #expect(refreshedMetadata.indexAlgorithmVersion == SubtitleCueIndexingRules.algorithmVersion)
}

@Test
func samePathAtomicSavePreservesSubtitleCueAndExcerptIDs() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    _ = try fixture.writeSubtitle(
        name: "Replacement.srt",
        contents: validSRT(text: "Original saved Cue.")
    )
    _ = try fixture.writeVideo(name: "Replacement.mkv")
    let database = try IndexingDatabase(path: fixture.databaseURL)
    _ = try SubtitleIndexer().index(folder: fixture.root, into: database)
    let originalMetadata = try #require(try database.subtitleFiles().first)
    let originalIndexedSubtitle = URL(
        fileURLWithPath: originalMetadata.subtitlePath
    )
    let originalSubtitleID = try #require(
        try sqliteRowID(
            table: "subtitle_files",
            pathColumn: "subtitle_path",
            path: originalMetadata.subtitlePath,
            databaseURL: fixture.databaseURL
        )
    )
    let originalCue = try #require(
        try PlaybackSubtitleDatabase(path: fixture.databaseURL)
            .cueLineRecords(forSubtitleFile: originalIndexedSubtitle)
            .first
    )
    let originalCueID = originalCue.id
    let excerptDatabase = try ExcerptDatabase(path: fixture.databaseURL)
    _ = try excerptDatabase.createExcerptList(name: "Default")
    let saved = try excerptDatabase.upsertExcerpt(
        selection: excerptSelection(originalCue)
    )
    #expect(throws: (any Error).self) {
        try executeSQLite(
            at: fixture.databaseURL,
            "DELETE FROM subtitle_cue_lines WHERE id = \(originalCueID);"
        )
    }

    _ = try fixture.writeSubtitle(
        name: "Replacement.srt",
        contents: validSRT(text: "Edited saved Cue.")
    )
    _ = try SubtitleIndexer().index(folder: fixture.root, into: database)

    let availableSubtitle = try #require(try database.subtitleFiles().first)
    let indexedSubtitle = URL(fileURLWithPath: availableSubtitle.subtitlePath)
    let newSubtitleID = try #require(
        try sqliteRowID(
            table: "subtitle_files",
            pathColumn: "subtitle_path",
            path: availableSubtitle.subtitlePath,
            databaseURL: fixture.databaseURL
        )
    )
    let currentCueID = try #require(
        try PlaybackSubtitleDatabase(path: fixture.databaseURL)
            .cueLineRecords(forSubtitleFile: indexedSubtitle)
            .first?.id
    )
    let currentExcerpt = try #require(try excerptDatabase.excerpt(id: saved.id))

    #expect(newSubtitleID == originalSubtitleID)
    #expect(currentCueID == originalCueID)
    #expect(try excerptDatabase.cueID(forExcerptID: saved.id) == originalCueID)
    #expect(currentExcerpt.isValid)
    #expect(currentExcerpt.unavailableReason == nil)
    #expect(currentExcerpt.content == "Edited saved Cue.")
    #expect(
        try queryInt(
            at: fixture.databaseURL,
            sql: "SELECT COUNT(*) FROM cue_tombstones WHERE cue_id = \(originalCueID);"
        ) == 0
    )
    #expect(
        try queryInt(
            at: fixture.databaseURL,
            sql: """
            SELECT COUNT(*)
            FROM excerpts s
            LEFT JOIN subtitle_cue_lines l ON l.id = s.cue_id
            LEFT JOIN cue_tombstones t ON t.cue_id = s.cue_id
            WHERE l.id IS NULL AND t.cue_id IS NULL;
            """
        ) == 0
    )
}

@Test
func samePathASSJapaneseTextEditKeepsExcerptAvailable() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    _ = try fixture.writeSubtitle(
        name: "Episode.ass",
        contents: validASS(text: "生き残ったのは…")
    )
    _ = try fixture.writeVideo(name: "Episode.mkv")
    let database = try IndexingDatabase(path: fixture.databaseURL)
    let indexer = SubtitleIndexer()
    _ = try indexer.index(folder: fixture.root, into: database)
    let indexedSubtitleFile = URL(
        fileURLWithPath: try #require(
            try database.subtitleFiles().first?.subtitlePath
        )
    )

    let originalSubtitleID = try #require(
        try sqliteRowID(
            table: "subtitle_files",
            pathColumn: "subtitle_path",
            path: indexedSubtitleFile.path,
            databaseURL: fixture.databaseURL
        )
    )
    let originalCue = try #require(
        try PlaybackSubtitleDatabase(path: fixture.databaseURL)
            .cueLineRecords(forSubtitleFile: indexedSubtitleFile)
            .first
    )
    let excerptDatabase = try ExcerptDatabase(path: fixture.databaseURL)
    _ = try excerptDatabase.createExcerptList(name: "Default")
    let saved = try excerptDatabase.upsertExcerpt(
        selection: excerptSelection(originalCue)
    )

    _ = try fixture.writeSubtitle(
        name: "Episode.ass",
        contents: validASS(text: "生き残ったのは私たち…")
    )
    _ = try indexer.index(folder: fixture.root, into: database)

    let currentCue = try #require(
        try PlaybackSubtitleDatabase(path: fixture.databaseURL)
            .cueLineRecords(forSubtitleFile: indexedSubtitleFile)
            .first
    )
    let currentExcerpt = try #require(try excerptDatabase.excerpt(id: saved.id))
    #expect(
        try sqliteRowID(
            table: "subtitle_files",
            pathColumn: "subtitle_path",
            path: indexedSubtitleFile.path,
            databaseURL: fixture.databaseURL
        ) == originalSubtitleID
    )
    #expect(currentCue.id == originalCue.id)
    #expect(try excerptDatabase.cueID(forExcerptID: saved.id) == originalCue.id)
    #expect(currentExcerpt.isValid)
    #expect(currentExcerpt.content == "生き残ったのは私たち…")
    #expect(
        try queryInt(
            at: fixture.databaseURL,
            sql: "SELECT COUNT(*) FROM cue_tombstones WHERE cue_id = \(originalCue.id);"
        ) == 0
    )
}

@Test
func referencedCueTombstoneSurvivesMissingResourcesAndReturningFiles() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    let contents = """
    [Script Info]
    PlayResX: 1920
    PlayResY: 1080

    [V4+ Styles]
    Format: Name, Fontname, Fontsize
    Style: Default,Arial,48

    [Events]
    Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
    Dialogue: 0,0:00:01.00,0:00:03.00,Default,,0,0,0,,Persisted Excerpt Cue.\\NSecond line.
    Dialogue: 0,0:00:01.00,0:00:03.00,Default,,0,0,0,,Sibling Cue.
    Dialogue: 0,0:00:04.00,0:00:06.00,Default,,0,0,0,,Unreferenced Cue.
    """
    let subtitleFile = try fixture.writeSubtitle(
        name: "Target/Lifecycle.ass",
        contents: contents
    )
    let videoFile = try fixture.writeVideo(name: "Target/Lifecycle.mkv")
    // Keep one valid sibling folder so the root retains >= 1 valid pair while Target transitions.
    _ = try fixture.writeSubtitle(name: "Anchor/Anchor.srt", contents: validSRT(text: "Anchor cue"))
    _ = try fixture.writeVideo(name: "Anchor/Anchor.mkv")
    let database = try IndexingDatabase(path: fixture.databaseURL)
    let indexer = SubtitleIndexer()
    let initialResult = try indexer.index(folder: fixture.root, into: database)
    #expect(initialResult.indexedSubtitleFiles == 2)
    #expect(initialResult.skippedMissingVideo == 0)
    let indexedMetadata = try #require(
        try database.subtitleFiles().first {
            URL(fileURLWithPath: $0.subtitlePath).lastPathComponent == "Lifecycle.ass"
        }
    )
    let indexedSubtitleFile = URL(fileURLWithPath: indexedMetadata.subtitlePath)
    let indexedVideoFile = URL(
        fileURLWithPath: try #require(indexedMetadata.videoPath)
    )

    let selection = excerptSelection(
        try #require(
            try PlaybackSubtitleDatabase(path: fixture.databaseURL)
                .cueLineRecords(forSubtitleFile: indexedSubtitleFile)
                .first
        )
    )
    let originalCueID = try #require(selection.cueLineID)
    let excerptDatabase = try ExcerptDatabase(path: fixture.databaseURL)
    _ = try excerptDatabase.createExcerptList(name: "Default")
    let saved = try excerptDatabase.upsertExcerpt(selection: selection)
    let libraryDatabase = try LibraryDatabase(path: fixture.databaseURL)
    try libraryDatabase.refreshPresentationAfterIndexedContentChange()
    try libraryDatabase.upsertLibraryPlaybackHistory(
        videoFile: indexedVideoFile,
        positionMilliseconds: 1_500,
        duration: 120
    )
    #expect(try libraryDatabase.completeLibraryFolderSummaries(under: [fixture.root]).count == 2)
    #expect(try libraryDatabase.recentLibraryWatching(under: [fixture.root]).count == 1)
    let destination = try excerptDatabase.createExcerptList(
        name: "Destination",
        description: "",
        coverPath: nil
    )

    try FileManager.default.removeItem(at: videoFile)
    _ = try indexer.index(folder: fixture.root, into: database)

    let videoUnavailable = try #require(try excerptDatabase.excerpt(id: saved.id))
    #expect(!videoUnavailable.isValid)
    #expect(videoUnavailable.unavailableReason == .videoMissing)
    #expect(
        URL(fileURLWithPath: videoUnavailable.subtitlePath).resolvingSymlinksInPath()
            == subtitleFile.resolvingSymlinksInPath()
    )
    #expect(try database.subtitleFiles().map { URL(fileURLWithPath: $0.subtitlePath).lastPathComponent } == ["Anchor.srt"])
    #expect(try SearchDatabase(path: fixture.databaseURL).searchPage("Persisted", limit: 10).results.isEmpty)
    #expect(try SearchDatabase(path: fixture.databaseURL).searchPage("Unreferenced", limit: 10).results.isEmpty)
    #expect(try libraryDatabase.completeLibraryFolderSummaries(under: [fixture.root]).count == 1)
    #expect(try libraryDatabase.recentLibraryWatching(under: [fixture.root]).isEmpty)
    // Both the video and the unpaired subtitle left the current scan result.
    #expect(
        try sqliteRowCount(
            in: "library_playback_history",
            databaseURL: fixture.databaseURL
        ) == 0
    )
    #expect(try sqliteRowCount(in: "subtitle_files", databaseURL: fixture.databaseURL) == 1)
    #expect(try sqliteRowCount(in: "subtitle_cue_groups", databaseURL: fixture.databaseURL) == 1)
    #expect(try sqliteRowCount(in: "subtitle_cue_lines", databaseURL: fixture.databaseURL) == 1)
    #expect(try sqliteRowCount(in: "library_folders", databaseURL: fixture.databaseURL) == 1)
    #expect(try sqliteRowCount(in: "cue_tombstones", databaseURL: fixture.databaseURL) == 1)

    // Deleting the remaining subtitle transitions the detached tombstone to .subtitleMissing.
    try FileManager.default.removeItem(at: subtitleFile)
    _ = try indexer.index(folder: fixture.root, into: database)
    #expect(
        try excerptDatabase.excerpt(id: saved.id)?.unavailableReason
            == .subtitleMissing
    )

    // Restoring only the subtitle (still no video) transitions the tombstone back to .videoMissing.
    _ = try fixture.writeSubtitle(name: "Target/Lifecycle.ass", contents: contents)
    _ = try indexer.index(folder: fixture.root, into: database)
    #expect(
        try excerptDatabase.excerpt(id: saved.id)?.unavailableReason
            == .videoMissing
    )

    // Restoring the video re-establishes the pairing, restores the cue with its original CueID,
    // and removes the Tombstone.
    _ = try fixture.writeVideo(name: "Target/Lifecycle.mkv")
    _ = try indexer.index(folder: fixture.root, into: database)
    #expect(try excerptDatabase.excerpt(id: saved.id)?.isValid == true)
    #expect(try excerptDatabase.cueID(forExcerptID: saved.id) == originalCueID)
    #expect(try sqliteRowCount(in: "cue_tombstones", databaseURL: fixture.databaseURL) == 0)
    #expect(try SearchDatabase(path: fixture.databaseURL).searchPage("Unreferenced", limit: 10).results.count == 1)

    try FileManager.default.removeItem(at: subtitleFile)
    _ = try indexer.index(folder: fixture.root, into: database)

    let subtitleUnavailable = try #require(try excerptDatabase.excerpt(id: saved.id))
    #expect(subtitleUnavailable.unavailableReason == .subtitleMissing)
    #expect(subtitleUnavailable.content == "Persisted Excerpt Cue.\nSecond line.")
    #expect(
        subtitleUnavailable.cueGroupContent.components(
            separatedBy: Excerpt.cueGroupContentSeparator
        ) == [
            "Persisted Excerpt Cue.\nSecond line.",
            "Sibling Cue.",
        ]
    )
    #expect(try sqliteRowCount(in: "cue_tombstones", databaseURL: fixture.databaseURL) == 1)

    let detachedVideo = fixture.root
        .appendingPathComponent(".offline", isDirectory: true)
        .appendingPathComponent(videoFile.lastPathComponent)
    try FileManager.default.createDirectory(
        at: detachedVideo.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    try FileManager.default.moveItem(at: videoFile, to: detachedVideo)
    _ = try indexer.index(folder: fixture.root, into: database)
    #expect(
        try excerptDatabase.excerpt(id: saved.id)?.unavailableReason
            == .subtitleMissing
    )

    try FileManager.default.moveItem(at: detachedVideo, to: videoFile)
    _ = try indexer.index(folder: fixture.root, into: database)
    #expect(
        try excerptDatabase.excerpt(id: saved.id)?.unavailableReason
            == .subtitleMissing
    )

    #expect(throws: ExcerptTransferError.sourceUnavailable) {
        _ = try excerptDatabase.duplicateExcerpt(
            id: saved.id,
            toListID: destination.id
        )
    }

    // When the subtitle returns at the same path and pairs with a video, its cues are
    // reconciled against the Tombstone snapshot and recover their original CueID.
    _ = try fixture.writeSubtitle(name: "Target/Lifecycle.ass", contents: contents)
    _ = try indexer.index(folder: fixture.root, into: database)

    let returned = try #require(try excerptDatabase.excerpt(id: saved.id))
    #expect(returned.isValid)
    #expect(returned.unavailableReason == nil)
    #expect(try excerptDatabase.cueID(forExcerptID: saved.id) == originalCueID)
    #expect(try sqliteRowCount(in: "cue_tombstones", databaseURL: fixture.databaseURL) == 0)

    #expect(try excerptDatabase.removeExcerpt(id: saved.id))
    #expect(try sqliteRowCount(in: "cue_tombstones", databaseURL: fixture.databaseURL) == 0)
}

@Test
func missingCueRemainsThePriorityWhenVideoLaterDisappears()
    throws
{
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }
    let subtitleURL = try fixture.writeSubtitle(
        name: "Priority.srt",
        contents: """
        1
        00:00:01,000 --> 00:00:03,000
        First Cue

        2
        00:00:04,000 --> 00:00:06,000
        Second Cue

        """
    )
    let videoURL = try fixture.writeVideo(name: "Priority.mkv")
    _ = try fixture.writeSubtitle(name: "Anchor.srt", contents: validSRT(text: "Anchor cue"))
    _ = try fixture.writeVideo(name: "Anchor.mkv")
    let database = try IndexingDatabase(path: fixture.databaseURL)
    let indexer = SubtitleIndexer()
    _ = try indexer.index(folder: fixture.root, into: database)
    let playback = try PlaybackSubtitleDatabase(
        path: fixture.databaseURL
    )
    let indexedSubtitleURL = URL(
        fileURLWithPath: try #require(
            try database.subtitleFiles().first {
                URL(fileURLWithPath: $0.subtitlePath).lastPathComponent == "Priority.srt"
            }?.subtitlePath
        )
    )
    let cueLineRecords = try playback.cueLineRecords(
        forSubtitleFile: indexedSubtitleURL
    )
    let secondCue = try #require(
        cueLineRecords.filter {
            $0.line.content == "Second Cue"
        }.first
    )
    _ = try ExcerptDatabase(path: fixture.databaseURL).createExcerptList(name: "Default")
    let saved = try ExcerptDatabase(path: fixture.databaseURL)
        .upsertExcerpt(selection: excerptSelection(secondCue))
    let originalModificationDate = try #require(
        try FileManager.default.attributesOfItem(
            atPath: subtitleURL.path
        )[.modificationDate] as? Date
    )
    try """
    1
    00:00:01,000 --> 00:00:03,000
    First Cue

    """.write(
        to: subtitleURL,
        atomically: false,
        encoding: .utf8
    )
    try FileManager.default.setAttributes(
        [
            .modificationDate:
                originalModificationDate.addingTimeInterval(1)
        ],
        ofItemAtPath: subtitleURL.path
    )
    _ = try indexer.index(folder: fixture.root, into: database)
    let excerptDatabase = try ExcerptDatabase(
        path: fixture.databaseURL
    )
    #expect(
        try excerptDatabase.excerpt(id: saved.id)?
            .unavailableReason == .cueMissing
    )

    try FileManager.default.removeItem(at: videoURL)
    _ = try indexer.index(folder: fixture.root, into: database)

    #expect(
        try excerptDatabase.excerpt(id: saved.id)?
            .unavailableReason == .cueMissing
    )
}

@Test
func reindexingClearedSRTOrHeaderOnlyASSRemovesSubtitleWithoutFailure() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    let srtURL = try fixture.writeSubtitle(
        name: "Episode1.srt",
        contents: validSRT(text: "SRT cue before clearing.")
    )
    _ = try fixture.writeVideo(name: "Episode1.mkv")

    let assURL = try fixture.writeSubtitle(
        name: "Episode2.ass",
        contents: validASS(text: "ASS cue before clearing.")
    )
    _ = try fixture.writeVideo(name: "Episode2.mkv")
    _ = try fixture.writeSubtitle(name: "Keep.srt", contents: validSRT(text: "Remaining valid pair"))
    _ = try fixture.writeVideo(name: "Keep.mkv")

    let database = try IndexingDatabase(path: fixture.databaseURL)
    let indexer = SubtitleIndexer()
    _ = try indexer.index(folder: fixture.root, into: database)
    #expect(try database.subtitleFiles().count == 3)
    #expect(try SearchDatabase(path: fixture.databaseURL).searchPage("before clearing", limit: 10).results.count == 2)

    // Clear Episode1.srt to UTF-8 BOM only (like blank.srt) and Episode2.ass to headers only.
    try Data([0xEF, 0xBB, 0xBF]).write(to: srtURL, options: .atomic)
    try """
    [Script Info]
    ScriptType: v4.00+

    [Events]
    Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
    """.write(to: assURL, atomically: true, encoding: .utf8)

    // Also add brand-new blank .srt and header-only .ass files.
    let newBlankSRT = fixture.root.appendingPathComponent("Episode3.srt")
    try Data([0xEF, 0xBB, 0xBF]).write(to: newBlankSRT, options: .atomic)
    _ = try fixture.writeVideo(name: "Episode3.mkv")

    let result = try indexer.index(folder: fixture.root, into: database)

    #expect(result.indexedSubtitleFiles == 0)
    #expect(result.skippedUnreadableSubtitle == 0)
    #expect(result.failedFiles.isEmpty)
    #expect(try database.subtitleFiles().map { URL(fileURLWithPath: $0.subtitlePath).lastPathComponent } == ["Keep.srt"])
    #expect(try SearchDatabase(path: fixture.databaseURL).searchPage("before clearing", limit: 10).results.isEmpty)
}

@Test
func clearingOneSubtitleOfMultiSubtitleEpisodePreservesSharedVideoAndWatchState() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    let videoURL = try fixture.writeVideo(
        name: "Unnatural.EP02.1080p.NF.WEB-DL.AAC2.0.H.264-MagicStar.mkv"
    )
    let blankURL = try fixture.writeSubtitle(
        name: "Unnatural.EP02.1080p.NF.WEB-DL.AAC2.0.H.264-MagicStar.blank.srt",
        contents: validSRT(text: "Temporary blank track cue.")
    )
    _ = try fixture.writeSubtitle(
        name: "Unnatural.EP02.1080p.NF.WEB-DL.AAC2.0.H.264-MagicStar.Chs.srt",
        contents: validSRT(text: "简体中文台词保留。")
    )
    _ = try fixture.writeSubtitle(
        name: "Unnatural.EP02.1080p.NF.WEB-DL.AAC2.0.H.264-MagicStar.Jpn.srt",
        contents: validSRT(text: "日本語の台詞が残ります。")
    )

    let database = try IndexingDatabase(path: fixture.databaseURL)
    let libraryDatabase = try LibraryDatabase(path: fixture.databaseURL)
    let indexer = SubtitleIndexer()

    let initialResult = try indexer.index(folder: fixture.root, into: database)
    try libraryDatabase.refreshPresentationAfterIndexedContentChange(
        affectedFolderPaths: Set(initialResult.affectedFolderPaths),
        clearingRetryForLibraryID: initialResult.libraryID
    )
    try libraryDatabase.upsertLibraryPlaybackHistory(
        videoFile: videoURL,
        positionMilliseconds: 42_000,
        duration: 120.0
    )

    #expect(try database.subtitleFiles().count == 3)
    #expect(
        try libraryDatabase.recentLibraryWatching(under: [fixture.root]).first?.positionMilliseconds == 42_000
    )

    // Clear blank.srt to 3-byte UTF-8 BOM while leaving Chs.srt and Jpn.srt unchanged.
    try Data([0xEF, 0xBB, 0xBF]).write(to: blankURL, options: .atomic)
    try FileManager.default.setAttributes(
        [.modificationDate: Date().addingTimeInterval(2)],
        ofItemAtPath: blankURL.path
    )

    let reindexResult = try indexer.index(folder: fixture.root, into: database)
    try libraryDatabase.refreshPresentationAfterIndexedContentChange(
        affectedFolderPaths: Set(reindexResult.affectedFolderPaths),
        clearingRetryForLibraryID: reindexResult.libraryID
    )

    let remainingFiles = try database.subtitleFiles()
    #expect(reindexResult.failedFiles.isEmpty)
    #expect(reindexResult.skippedUnchangedSubtitleFiles == 2)
    #expect(remainingFiles.count == 2)
    #expect(remainingFiles.allSatisfy { $0.videoPath != nil })

    let searchDatabase = try SearchDatabase(path: fixture.databaseURL)
    #expect(try searchDatabase.searchPage("Temporary blank track", limit: 10).results.isEmpty)
    #expect(try searchDatabase.searchPage("简体中文台词保留", limit: 10).results.count == 1)
    #expect(try searchDatabase.searchPage("日本語の台詞", limit: 10).results.count == 1)

    let folders = try libraryDatabase.completeLibraryFolderSummaries(under: [fixture.root])
    #expect(folders.first?.episodeCount == 1)

    let recent = try libraryDatabase.recentLibraryWatching(under: [fixture.root])
    #expect(recent.count == 1)
    #expect(recent.first?.positionMilliseconds == 42_000)

    let videoSubtitles = try #require(try libraryDatabase.videoSubtitles(forVideoFile: videoURL))
    #expect(videoSubtitles.subtitles.count == 2)
}

private func validSRT(text: String) -> String {
    """
    1
    00:00:01,000 --> 00:00:03,000
    \(text)

    """
}

private func validASS(text: String) -> String {
    """
    [Script Info]
    ScriptType: v4.00+

    [Events]
    Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
    Dialogue: 0,0:00:01.00,0:00:03.00,Default-JP,,0,0,0,,\(text)
    """
}

private final class FailingDirectoryFileManager: FileManager, @unchecked Sendable {
    private let path: String

    init(path: String) {
        self.path = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        super.init()
    }

    override func contentsOfDirectory(
        at url: URL,
        includingPropertiesForKeys keys: [URLResourceKey]?,
        options mask: FileManager.DirectoryEnumerationOptions = []
    ) throws -> [URL] {
        if url.resolvingSymlinksInPath().path == path {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(EIO))
        }
        return try super.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: keys,
            options: mask
        )
    }
}

private struct IndexingFixture {
    let root: URL
    let databaseURL: URL

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("CueSeekerIndexerTests-\(UUID().uuidString)")
        databaseURL = root.appendingPathComponent("index.sqlite")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try DatabaseBootstrap.prepare(at: databaseURL)
    }

    @discardableResult
    func writeSubtitle(name: String, contents: String) throws -> URL {
        let url = root.appendingPathComponent(name)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try contents.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    @discardableResult
    func writeVideo(name: String, data: Data = Data([0x1A, 0x45, 0xDF, 0xA3])) throws -> URL {
        let url = root.appendingPathComponent(name)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: url)
        return url
    }

    func subtitleFileMetadata(for url: URL) throws -> (fileSize: Int64?, modifiedAt: Date?) {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return (
            (attributes[.size] as? NSNumber)?.int64Value,
            attributes[.modificationDate] as? Date
        )
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: root)
    }
}

private enum SQLiteFixtureError: Error {
    case openFailed(String)
    case executeFailed(String)
}

private func executeSQLite(at url: URL, _ sql: String) throws {
    var database: OpaquePointer?
    guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else {
        let message = database.map { String(cString: sqlite3_errmsg($0)) } ?? "Unknown SQLite error"
        sqlite3_close(database)
        throw SQLiteFixtureError.openFailed(message)
    }
    defer {
        sqlite3_close(database)
    }

    var errorMessage: UnsafeMutablePointer<CChar>?
    guard sqlite3_exec(database, sql, nil, nil, &errorMessage) == SQLITE_OK else {
        let message = errorMessage.map { String(cString: $0) } ?? "Unknown SQLite error"
        sqlite3_free(errorMessage)
        throw SQLiteFixtureError.executeFailed(message)
    }
}

private func queryInt(at url: URL, sql: String) throws -> Int64 {
    var database: OpaquePointer?
    guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
        let message = database.map { String(cString: sqlite3_errmsg($0)) } ?? "Unknown SQLite error"
        sqlite3_close(database)
        throw SQLiteFixtureError.openFailed(message)
    }
    defer {
        sqlite3_close(database)
    }

    var statement: OpaquePointer?
    guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else {
        throw SQLiteFixtureError.executeFailed(String(cString: sqlite3_errmsg(database)))
    }
    defer {
        sqlite3_finalize(statement)
    }
    guard sqlite3_step(statement) == SQLITE_ROW else {
        throw SQLiteFixtureError.executeFailed(
            "No row for query: \(sql)"
        )
    }
    return sqlite3_column_int64(statement, 0)
}

private func queryString(at url: URL, sql: String) throws -> String? {
    var database: OpaquePointer?
    guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
        let message = database.map { String(cString: sqlite3_errmsg($0)) } ?? "Unknown SQLite error"
        sqlite3_close(database)
        throw SQLiteFixtureError.openFailed(message)
    }
    defer {
        sqlite3_close(database)
    }

    var statement: OpaquePointer?
    guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else {
        throw SQLiteFixtureError.executeFailed(String(cString: sqlite3_errmsg(database)))
    }
    defer {
        sqlite3_finalize(statement)
    }
    guard sqlite3_step(statement) == SQLITE_ROW,
          let value = sqlite3_column_text(statement, 0)
    else {
        return nil
    }
    return String(cString: value)
}

@Test
func indexesSSASubtitleFileAndSkipsUnchangedOnSecondPass() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    try fixture.writeSubtitle(
        name: "Episode.ssa",
        contents: """
        [Script Info]
        ScriptType: v4.00
        PlayResX: 1920
        PlayResY: 1080

        [V4 Styles]
        Format: Name, Fontname, Fontsize, Alignment, MarginL, MarginR, MarginV
        Style: *Default,Arial,28,2,20,20,30

        [Events]
        Format: Marked, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
        Dialogue: Marked=0,0:00:01.00,0:00:03.00,Default,,0000,0000,0000,,Hello searchable SSA subtitle line
        """
    )
    try fixture.writeVideo(name: "Episode.mkv")

    let database = try IndexingDatabase(path: fixture.databaseURL)
    let indexer = SubtitleIndexer()

    let firstResult = try indexer.index(folder: fixture.root, into: database)
    #expect(firstResult.indexedSubtitleFiles == 1)
    #expect(firstResult.indexedSubtitleEntries == 1)
    #expect(try database.subtitleFiles().first?.subtitleFormat == .ssa)

    let secondResult = try indexer.index(folder: fixture.root, into: database)
    #expect(secondResult.indexedSubtitleFiles == 0)
    #expect(secondResult.skippedUnchangedSubtitleFiles == 1)
}

@Test
func zeroByteAndUnreadableVideosAreRejectedAndEvictedWithoutReopeningUnchangedVideos() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    _ = try fixture.writeSubtitle(name: "ZeroByte.srt", contents: validSRT(text: "Zero byte video cue"))
    _ = try fixture.writeVideo(name: "ZeroByte.mkv", data: Data())

    _ = try fixture.writeSubtitle(name: "Normal.srt", contents: validSRT(text: "Normal video cue"))
    let normalVideo = try fixture.writeVideo(name: "Normal.mkv", data: Data([0x1A, 0x45, 0xDF, 0xA3]))
    _ = try fixture.writeSubtitle(name: "Keep.srt", contents: validSRT(text: "Keep video cue"))
    _ = try fixture.writeVideo(name: "Keep.mkv", data: Data([0x1A, 0x45, 0xDF, 0xA3]))

    let database = try IndexingDatabase(path: fixture.databaseURL)
    let probeCounterLock = NSLock()
    nonisolated(unsafe) var probeCalls: [String] = []
    let indexer = SubtitleIndexer(
        videoPlayabilityProbe: { url in
            probeCounterLock.lock()
            probeCalls.append(url.lastPathComponent)
            probeCounterLock.unlock()
            return .playable(
                ProbedVideoMediaMetadata(
                    durationSeconds: 12.5,
                    videoWidth: 1920,
                    videoHeight: 1080,
                    frameRate: 24,
                    videoCodec: "h264",
                    audioTracks: []
                )
            )
        }
    )

    let first = try indexer.index(folder: fixture.root, into: database)
    #expect(first.indexedSubtitleFiles == 2)
    #expect(first.skippedMissingVideo == 1)
    #expect(Set(probeCalls) == Set(["Normal.mkv", "Keep.mkv"]))

    let libraryDB = try LibraryDatabase(path: fixture.databaseURL)
    #expect(try libraryDB.indexedMediaCounts(under: [fixture.root]) == IndexedMediaCounts(folderCount: 1, videoCount: 2, subtitleCount: 2))

    // Second run on unchanged video must NOT invoke videoPlayabilityProbe again.
    probeCalls.removeAll()
    let second = try indexer.index(folder: fixture.root, into: database)
    #expect(second.skippedUnchangedSubtitleFiles == 2)
    #expect(probeCalls.isEmpty)

    // Making one already-indexed unchanged video unreadable (chmod 000) evicts it while keeping the sibling.
    try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: normalVideo.path)
    defer {
        try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: normalVideo.path)
    }
    let third = try indexer.index(folder: fixture.root, into: database)
    #expect(third.skippedMissingVideo == 2)
    #expect(try libraryDB.indexedMediaCounts(under: [fixture.root]) == IndexedMediaCounts(folderCount: 1, videoCount: 1, subtitleCount: 1))
}

@Test
func invalidHigherPriorityVideoFallsBackToNextCandidateExtensionAndPersistsMetadata() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    _ = try fixture.writeSubtitle(name: "Episode.srt", contents: validSRT(text: "Fallback video cue"))
    let badMKV = try fixture.writeVideo(name: "Episode.mkv", data: Data("corrupt-mkv".utf8))
    let goodMP4 = try fixture.writeVideo(name: "Episode.mp4", data: Data("valid-mp4".utf8))

    let database = try IndexingDatabase(path: fixture.databaseURL)
    let indexer = SubtitleIndexer(
        videoPlayabilityProbe: { url in
            if url.lastPathComponent == badMKV.lastPathComponent {
                return .invalid
            }
            return .playable(
                ProbedVideoMediaMetadata(
                    durationSeconds: nil,
                    videoWidth: 1280,
                    videoHeight: 720,
                    frameRate: 30,
                    videoCodec: "hevc",
                    audioTracks: []
                )
            )
        }
    )

    let result = try indexer.index(folder: fixture.root, into: database)
    #expect(result.indexedSubtitleFiles == 1)

    let stored = try #require(try database.subtitleFiles().first)
    #expect(stored.videoPath == goodMP4.mediaPath)

    let libraryDB = try LibraryDatabase(path: fixture.databaseURL)
    let videos = try libraryDB.libraryVideos(under: [fixture.root])
    #expect(videos.count == 1)
    #expect(videos[0].videoPath == goodMP4.mediaPath)
    let detailItems = try libraryDB.fileDetailPairedItems(forVideoPath: goodMP4.mediaPath)
    let videoDetail = try #require(detailItems.compactMap { item -> FileDetailVideoInfo? in
        if case .video(let info) = item { return info }
        return nil
    }.first)
    #expect(videoDetail.videoCodec == "hevc")
}

@Test
func multiRootAtomicIndexRollsBackAllRootsWhenSecondRootVolumeIsDisconnected() throws {
    let fixture = try IndexingFixture()
    defer {
        fixture.cleanUp()
    }

    let rootA = fixture.root.appendingPathComponent("RootA", isDirectory: true)
    let rootB = fixture.root.appendingPathComponent("RootB", isDirectory: true)
    try FileManager.default.createDirectory(at: rootA, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: rootB, withIntermediateDirectories: true)

    _ = try fixture.writeSubtitle(name: "RootA/Ep1.srt", contents: validSRT(text: "Root A original"))
    _ = try fixture.writeVideo(name: "RootA/Ep1.mkv")
    _ = try fixture.writeSubtitle(name: "RootB/Ep2.srt", contents: validSRT(text: "Root B original"))
    _ = try fixture.writeVideo(name: "RootB/Ep2.mkv")

    let database = try IndexingDatabase(path: fixture.databaseURL)
    _ = try SubtitleIndexer().index(folders: [rootA, rootB], into: database)
    #expect(try database.rootFolderVolumeIdentity(for: rootA) != nil)

    // Modify RootA on disk, while simulating RootB's volume disconnecting.
    _ = try fixture.writeSubtitle(name: "RootA/Ep1.srt", contents: validSRT(text: "Root A must not commit"))
    let disconnectedScanner = SubtitleFileScanner(volumeProbe: { path in
        if path.hasPrefix(rootB.standardizedFileURL.path) {
            throw SubtitleFileScanningError.volumeDisconnected(path)
        }
        return try LocalVolumeIdentity.defaultVolumeProbe(path)
    })

    #expect(throws: SubtitleIndexingError.self) {
        _ = try SubtitleIndexer(scanner: disconnectedScanner).index(folders: [rootA, rootB], into: database)
    }

    let search = try SearchDatabase(path: fixture.databaseURL)
    #expect(try search.searchPage("Root A original", limit: 10).results.count == 1)
    #expect(try search.searchPage("Root A must not commit", limit: 10).results.isEmpty)
    #expect(try search.searchPage("Root B original", limit: 10).results.count == 1)
}

@Test
func emptyAndEmptiedRootsThrowNoValidPairsWithoutMutatingExistingDatabaseState() throws {
    let fixture = try IndexingFixture()
    defer { fixture.cleanUp() }

    let database = try IndexingDatabase(path: fixture.databaseURL)
    let libraryDB = try LibraryDatabase(path: fixture.databaseURL)
    let indexer = SubtitleIndexer()

    // 1. Indexing a brand-new empty folder throws noValidPairs and writes nothing to SQLite.
    let emptyRoot = fixture.root.appendingPathComponent("NeverIndexedEmpty", isDirectory: true)
    try FileManager.default.createDirectory(at: emptyRoot, withIntermediateDirectories: true)
    #expect(throws: SubtitleIndexingError.noValidPairs(path: emptyRoot.standardizedMediaURL.mediaPath)) {
        _ = try indexer.index(folder: emptyRoot, into: database)
    }
    #expect(try database.libraryPathRecords().isEmpty)
    #expect(try database.rootFolderVolumeIdentity(for: emptyRoot) == nil)

    // 2. Indexing a populated root then emptying it throws noValidPairs and preserves all prior DB rows.
    let populatedRoot = fixture.root.appendingPathComponent("Populated", isDirectory: true)
    try FileManager.default.createDirectory(at: populatedRoot, withIntermediateDirectories: true)
    let srt = try fixture.writeSubtitle(name: "Populated/Ep1.srt", contents: validSRT(text: "Must stay intact"))
    let video = try fixture.writeVideo(name: "Populated/Ep1.mkv")
    let initial = try indexer.index(folder: populatedRoot, into: database)
    let libraryID = try #require(initial.libraryID)
    try libraryDB.refreshPresentationAfterIndexedContentChange(libraryID: libraryID)
    try libraryDB.setLibraryWatchState(videoFile: video, duration: 100, state: .finished)

    try FileManager.default.removeItem(at: srt)
    try FileManager.default.removeItem(at: video)
    #expect(throws: SubtitleIndexingError.noValidPairs(path: populatedRoot.standardizedMediaURL.mediaPath)) {
        _ = try indexer.index(folder: populatedRoot, into: database)
    }
    #expect(try database.libraryPathRecords().map(\.rootURL.mediaPath) == [populatedRoot.standardizedMediaURL.mediaPath])
    #expect(try database.subtitleFiles().count == 1)
    #expect(try libraryDB.completeLibraryFolderSummaries(under: [populatedRoot]).count == 1)
    #expect(try SearchDatabase(path: fixture.databaseURL).searchPage("Must stay intact", limit: 10).results.count == 1)
}

@Test
func publishLibraryIndicesComputesExactTransactionalChangeDetailsAndNaturalOrder() throws {
    let fixture = try IndexingFixture()
    defer { fixture.cleanUp() }

    let root = fixture.root.appendingPathComponent("Show", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let rootSub = try fixture.writeSubtitle(name: "Show/Root01.srt", contents: validSRT(text: "Root episode"))
    let rootVid = try fixture.writeVideo(name: "Show/Root01.mkv", data: Data([0x01, 0x02, 0x03]))
    let s1Sub = try fixture.writeSubtitle(name: "Show/Season 1/EP01.srt", contents: validSRT(text: "Season 1 episode 1"))
    let s1Vid = try fixture.writeVideo(name: "Show/Season 1/EP01.mkv", data: Data([0x04, 0x05, 0x06]))
    _ = try fixture.writeSubtitle(name: "Show/Season 1/EP02.srt", contents: validSRT(text: "Season 1 episode 2"))
    let s1Vid2 = try fixture.writeVideo(name: "Show/Season 1/EP02.mkv", data: Data([0x07, 0x08, 0x09]))
    let oldSub = try fixture.writeSubtitle(name: "Show/Season 10/EP01.srt", contents: validSRT(text: "Season 10 removed"))
    let oldVid = try fixture.writeVideo(name: "Show/Season 10/EP01.mkv", data: Data([0x0A, 0x0B, 0x0C]))

    let database = try IndexingDatabase(path: fixture.databaseURL)
    let indexer = SubtitleIndexer()

    // 1. Initial index: all folders/videos/subtitles are added, naturally ordered.
    let initial = try indexer.index(folder: root, into: database)
    let rootPath = root.standardizedMediaURL.mediaPath
    let s1Path = root.appendingPathComponent("Season 1").standardizedMediaURL.mediaPath
    let s10Path = root.appendingPathComponent("Season 10").standardizedMediaURL.mediaPath
    #expect(initial.mediaCounts == IndexedMediaCounts(folderCount: 3, videoCount: 4, subtitleCount: 4))
    // Natural MediaSorting order compares folder display names: "Season 1" < "Season 10" < "Show".
    #expect(initial.changeDetails.addedFolders == [s1Path, s10Path, rootPath])
    #expect(initial.changeDetails.removedFolders.isEmpty)
    #expect(initial.changeDetails.addedVideos.count == 4)
    #expect(initial.changeDetails.removedVideos.isEmpty)
    #expect(initial.changeDetails.modifiedVideos.isEmpty)
    #expect(initial.changeDetails.addedSubtitles.count == 4)
    #expect(initial.changeDetails.removedSubtitles.isEmpty)
    #expect(initial.changeDetails.modifiedSubtitles.isEmpty)

    // 2. Unchanged re-index (even after changing watch state): zero changes.
    let libraryDB = try LibraryDatabase(path: fixture.databaseURL)
    try libraryDB.setLibraryWatchState(videoFile: s1Vid, duration: 100, state: .finished)
    let unchanged = try indexer.index(folder: root, into: database)
    #expect(unchanged.changeDetails == TaskIndexChangeDetails())
    #expect(unchanged.changeDetails.isEmpty)

    // 3. Combined delta:
    // - Remove Root01 & Season 10 (removes both folders and their video+subtitle)
    // - Add Season 2/EP01 (adds folder + video + subtitle)
    // - Modify ONLY Season 1/EP01.srt (video unchanged -> must NOT mark EP01.mkv modified)
    // - Replace ONLY Season 1/EP02.mkv (subtitle unchanged -> must NOT mark EP02.srt modified)
    try FileManager.default.removeItem(at: rootSub)
    try FileManager.default.removeItem(at: rootVid)
    try FileManager.default.removeItem(at: oldSub)
    try FileManager.default.removeItem(at: oldVid)
    let s2Sub = try fixture.writeSubtitle(name: "Show/Season 2/EP01.srt", contents: validSRT(text: "Season 2 added"))
    let s2Vid = try fixture.writeVideo(name: "Show/Season 2/EP01.mkv", data: Data([0x10, 0x11, 0x12]))
    try validSRT(text: "Season 1 episode 1 UPDATED text").write(to: s1Sub, atomically: true, encoding: .utf8)
    try Data([0x07, 0x08, 0x09, 0x0A, 0x0B]).write(to: s1Vid2)

    let delta = try indexer.index(folder: root, into: database)
    let s2Path = root.appendingPathComponent("Season 2").standardizedMediaURL.mediaPath
    #expect(delta.mediaCounts == IndexedMediaCounts(folderCount: 2, videoCount: 3, subtitleCount: 3))
    #expect(delta.changeDetails.addedFolders == [s2Path])
    #expect(delta.changeDetails.removedFolders == [s10Path, rootPath])
    #expect(delta.changeDetails.addedVideos == [s2Vid.standardizedMediaURL.mediaPath])
    #expect(delta.changeDetails.removedVideos == [
        oldVid.standardizedMediaURL.mediaPath,
        rootVid.standardizedMediaURL.mediaPath
    ])
    #expect(delta.changeDetails.modifiedVideos == [s1Vid2.standardizedMediaURL.mediaPath])
    #expect(delta.changeDetails.addedSubtitles == [s2Sub.standardizedMediaURL.mediaPath])
    #expect(delta.changeDetails.removedSubtitles == [
        oldSub.standardizedMediaURL.mediaPath,
        rootSub.standardizedMediaURL.mediaPath
    ])
    #expect(delta.changeDetails.modifiedSubtitles == [s1Sub.standardizedMediaURL.mediaPath])
}

@Test
func subtitleIndexingIncompleteErrorDescriptionsAreUnwrappedSingleSentences() {
    let scanError = SubtitleIndexingError.incomplete(
        path: "/Media/Show",
        stage: .libraryScan,
        cause: .webdav(.httpError(statusCode: 404))
    )
    #expect(
        scanError.errorDescription
            == SubtitleIndexingError.Cause.webdav(.httpError(statusCode: 404)).errorDescription
    )

    let matchError = SubtitleIndexingError.incomplete(
        path: "/Media/Show",
        stage: .videoMatching,
        cause: .webdav(.authenticationFailed)
    )
    #expect(
        matchError.errorDescription
            == SubtitleIndexingError.Cause.webdav(.authenticationFailed).errorDescription
    )
    #expect(
        SubtitleIndexingError.noValidPairs(path: "/Media/Show").errorDescription
            == "No valid video and subtitle pairs found."
    )
}

@Test
func singleFileErrorSkipsWhenRootIsOnlineAndAbortsWhenRootGoesOffline() throws {
    let fixture = try IndexingFixture()
    defer { fixture.cleanUp() }

    let bad = try fixture.writeSubtitle(name: "Bad.srt", contents: validSRT(text: "Bad line."))
    _ = try fixture.writeVideo(name: "Bad.mkv")
    _ = try fixture.writeSubtitle(name: "Good.srt", contents: validSRT(text: "Good line."))
    _ = try fixture.writeVideo(name: "Good.mkv")
    let database = try IndexingDatabase(path: fixture.databaseURL)

    // 1. Root remains online -> single-file EIO skips only Bad.srt and indexes Good.srt.
    let onlineIndexer = SubtitleIndexer(loadSubtitleData: { file in
        if file.lastPathComponent == bad.lastPathComponent {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(EIO))
        }
        return try Data(contentsOf: file)
    })
    let onlineResult = try onlineIndexer.index(folder: fixture.root, into: database)
    #expect(onlineResult.indexedSubtitleFiles == 1)
    #expect(onlineResult.failedFiles.count == 1)

    // 2. Root goes offline when Bad.srt fails -> aborts task with zero DB mutation.
    let database2 = try IndexingDatabase(
        path: fixture.root.deletingLastPathComponent()
            .appendingPathComponent("root-offline-\(UUID().uuidString).sqlite")
    )
    defer { try? FileManager.default.removeItem(at: database2.path) }
    try DatabaseBootstrap.prepare(at: database2.path)

    let offlineVolume = LocalVolumeIdentity(mountPoint: "/", fileSystemType: "apfs", volumeUUID: "other-disk")
    var rootIsOffline = false
    let dynamicScanner = SubtitleFileScanner(volumeProbe: { path in
        if rootIsOffline {
            return offlineVolume
        }
        return try LocalVolumeIdentity.defaultVolumeProbe(path)
    })
    let offlineIndexer = SubtitleIndexer(
        scanner: dynamicScanner,
        loadSubtitleData: { file in
            if file.lastPathComponent == bad.lastPathComponent {
                rootIsOffline = true
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(EIO))
            }
            return try Data(contentsOf: file)
        }
    )
    #expect(throws: SubtitleIndexingError.self) {
        _ = try offlineIndexer.index(folder: fixture.root, into: database2)
    }
    #expect(try database2.subtitleFiles().isEmpty)
}
