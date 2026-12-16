import Foundation
import AppKit
import Testing
@testable import CueSeekerCore
@testable import CueSeekerApp

@MainActor
@Test
func playbackChromeSnapshotUsesEntryMetadataAcrossSources() async throws {
    try await withTemporaryNavigationApp { app, database in
        let searchResult = SubtitleSearchResult(
            entryID: 10,
            subtitlePath: "/Media/Search.srt",
            subtitleFormat: .srt,
            videoPath: "/Media/Search.mkv",
            videoName: "Search.mkv",
            displayTitle: "Search Snapshot Title",
            startMilliseconds: 1_000,
            endMilliseconds: 2_000,
            content: "search cue",
            cueLines: ["search cue"]
        )

        app.openSearchResult(searchResult, displayTitle: "Search Row Title")
        #expect(app.playback.chromeSnapshot.displayTitle == "Search.mkv")
        #expect(app.playback.chromeSnapshot.hasPlaybackSelection)

        try indexFakeLibraryVideo(in: database, basename: "A")
        try indexFakeLibraryVideo(in: database, basename: "B")
        try indexFakeLibraryVideo(in: database, basename: "C")
        app.library.libraryPlaybackNavigationVideos = try #require(app.library.libraryDatabase).libraryVideos(
            under: [URL(fileURLWithPath: "/Media")]
        )
        let videoB = try #require(app.library.libraryPlaybackNavigationVideos.first {
            $0.videoPath == "/Media/B.mkv"
        })

        // The player topbar shows the recorded video filename (with extension)
        // rather than any Display Title passed by the caller or stored in DB.
        app.openLibraryVideo(videoB, displayTitle: "Library Row Title")
        #expect(app.playback.chromeSnapshot.displayTitle == "B.mkv")
        #expect(app.playback.chromeSnapshot.canGoPrevious)
        #expect(app.playback.chromeSnapshot.canGoNext)

        let older = try insertNavigationExcerpt(
            in: database,
            content: "older excerpt cue",
            startMilliseconds: 3_000,
            createdAt: Date(timeIntervalSince1970: 1_800_000_000)
        )
        let newer = try insertNavigationExcerpt(
            in: database,
            content: "newer excerpt cue",
            startMilliseconds: 5_000,
            createdAt: Date(timeIntervalSince1970: 1_900_000_000)
        )

        let olderCueID = try #require(try app.excerpt.database?.cueID(forExcerptID: older.id))
        let newerCueID = try #require(try app.excerpt.database?.cueID(forExcerptID: newer.id))

        app.openExcerpt(
            older,
            cueID: olderCueID,
            navigationCueIDs: [newerCueID, olderCueID],
            displayTitle: "Excerpt Row Title"
        )
        #expect(app.playback.chromeSnapshot.displayTitle == "ExcerptNavigation-3000.mkv")
        #expect(app.playback.chromeSnapshot.canGoPrevious)
        #expect(!app.playback.chromeSnapshot.canGoNext)
    }
}

@MainActor
@Test
func playbackTopbarFileNameDecodesRemotePathsUpdatesOnRenameAndHasNoFixedWidthCap() async throws {
    try await withTemporaryNavigationApp { app, database in
        #expect(
            app.playbackTopbarFileName(
                forVideoPath: "http://192.168.1.173:5244/115/%E4%BA%91%E4%B8%8B%E8%BD%BD/%E7%AC%AC01%E9%9B%86%20EP01.mkv",
                fallbackVideoName: "fallback.mkv"
            ) == "第01集 EP01.mkv"
        )
        #expect(
            app.playbackTopbarFileName(
                forVideoPath: "   ",
                fallbackVideoName: "fallback.mkv"
            ) == "fallback.mkv"
        )

        try indexFakeLibraryVideo(in: database, basename: "Episode01")
        app.library.libraryPlaybackNavigationVideos = try #require(app.library.libraryDatabase).libraryVideos(
            under: [URL(fileURLWithPath: "/Media")]
        )
        let video = try #require(app.library.libraryPlaybackNavigationVideos.first {
            $0.videoPath == "/Media/Episode01.mkv"
        })
        app.openLibraryVideo(video)
        #expect(app.playback.chromeSnapshot.displayTitle == "Episode01.mkv")

        let fileRenamePlan = LibraryRenamePlan(
            request: .fileGroup(videoPath: "/Media/Episode01.mkv", newBaseName: "Episode01_Renamed"),
            steps: [
                LibraryRenameStep(
                    oldPath: "/Media/Episode01.mkv",
                    newPath: "/Media/Episode01_Renamed.mkv"
                ),
                LibraryRenameStep(
                    oldPath: "/Media/Episode01.srt",
                    newPath: "/Media/Episode01_Renamed.srt"
                ),
            ],
            affectedFolderPaths: ["/Media"]
        )
        app.applyCompletedRename(fileRenamePlan)
        #expect(app.library.selectedLibraryVideo?.videoPath == "/Media/Episode01_Renamed.mkv")
        #expect(app.library.selectedLibraryVideo?.videoName == "Episode01_Renamed.mkv")
        #expect(app.playback.chromeSnapshot.displayTitle == "Episode01_Renamed.mkv")

        let tempMediaRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CueSeekerTopbarRenameTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempMediaRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempMediaRoot) }

        let oldSearchVideo = tempMediaRoot.appendingPathComponent("SearchOld.mkv")
        let oldSearchSubtitle = tempMediaRoot.appendingPathComponent("SearchOld.srt")
        try Data("video".utf8).write(to: oldSearchVideo)
        try Data("1\n00:00:01,000 --> 00:00:02,000\nhello\n".utf8).write(to: oldSearchSubtitle)
        _ = try SubtitleIndexer().index(folder: tempMediaRoot, into: database)
        let searchPage = try SearchDatabase(path: database.path).searchPage("hello")
        let searchResult = try #require(searchPage.results.first)
        app.openSearchResult(searchResult)
        #expect(app.playback.chromeSnapshot.displayTitle == "SearchOld.mkv")
        let renamer = LibraryRenamer(database: database)
        let searchRenamePlan = try renamer.checkConflicts(
            .fileGroup(videoPath: oldSearchVideo.mediaPath, newBaseName: "SearchNew")
        )
        try renamer.perform(searchRenamePlan)
        app.applyCompletedRename(searchRenamePlan)
        #expect(
            app.search.selectedSearchResult.map { URL.fromMediaPath($0.videoPath).lastPathComponent }
                == "SearchNew.mkv"
        )
        #expect(app.playback.chromeSnapshot.displayTitle == "SearchNew.mkv")

        // Wide topbar allows a 680px centered filename without truncating at the old 520px cap.
        let wideGeometry = WorkbenchAdaptiveHeaderGeometry.resolve(
            containerSize: CGSize(width: 1200, height: 45),
            leadingNaturalSize: CGSize(width: 120, height: 32),
            centerNaturalSize: CGSize(width: 680, height: 18),
            trailingNaturalSize: CGSize(width: 110, height: 32),
            leadingInset: 0,
            trailingInset: 40,
            minimumGap: 12,
            keepsCenterOnMidline: true
        )
        #expect(wideGeometry.centerFrame.width == 680)
        #expect(wideGeometry.centerFrame.midX == 600)

        // Narrow topbar clamps centered title to barWidth - 2 * (max(leading, trailing) + gap).
        let narrowGeometry = WorkbenchAdaptiveHeaderGeometry.resolve(
            containerSize: CGSize(width: 700, height: 45),
            leadingNaturalSize: CGSize(width: 120, height: 32),
            centerNaturalSize: CGSize(width: 680, height: 18),
            trailingNaturalSize: CGSize(width: 110, height: 32),
            leadingInset: 0,
            trailingInset: 40,
            minimumGap: 12,
            keepsCenterOnMidline: true
        )
        // max(120, 40 + 110) = 150; 700 - 2 * (150 + 12) = 376
        #expect(narrowGeometry.centerFrame.width == 376)
        #expect(narrowGeometry.centerFrame.midX == 350)
    }
}

@MainActor
@Test
func playbackEntryClearsWorkbenchFocusAcrossSources() async throws {
    try await withTemporaryNavigationApp { app, database in
        let searchResult = SubtitleSearchResult(
            entryID: 10,
            subtitlePath: "/Media/Search.srt",
            subtitleFormat: .srt,
            videoPath: "/Media/Search.mkv",
            videoName: "Search.mkv",
            displayTitle: "Search Snapshot Title",
            startMilliseconds: 1_000,
            endMilliseconds: 2_000,
            content: "search cue",
            cueLines: ["search cue"]
        )

        app.workbenchLayout.isSearchFocused = true
        app.openSearchResult(searchResult)
        #expect(!app.workbenchLayout.isSearchFocused)

        try indexFakeLibraryVideo(in: database, basename: "Library")
        app.library.libraryPlaybackNavigationVideos = try #require(app.library.libraryDatabase).libraryVideos(
            under: [URL(fileURLWithPath: "/Media")]
        )
        let libraryVideo = try #require(app.library.libraryPlaybackNavigationVideos.first {
            $0.videoPath == "/Media/Library.mkv"
        })

        app.workbenchLayout.isSearchFocused = true
        app.openLibraryVideo(libraryVideo)
        #expect(!app.workbenchLayout.isSearchFocused)

        let excerpt = try insertNavigationExcerpt(
            in: database,
            content: "saved cue",
            startMilliseconds: 3_000,
            createdAt: Date(timeIntervalSince1970: 1_800_000_000)
        )

        app.workbenchLayout.isSearchFocused = true
        app.openExcerpt(excerpt)
        #expect(!app.workbenchLayout.isSearchFocused)
    }
}

@MainActor
@Test
func excerptPlaybackNavigationUsesDatabaseWhenStoreIsNotHydrated() async throws {
    try await withTemporaryNavigationApp { app, database in
        let old = try insertNavigationExcerpt(
            in: database,
            content: "old saved cue",
            startMilliseconds: 1_000,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let middle = try insertNavigationExcerpt(
            in: database,
            content: "middle saved cue",
            startMilliseconds: 3_000,
            createdAt: Date(timeIntervalSince1970: 1_800_000_000)
        )
        let newest = try insertNavigationExcerpt(
            in: database,
            content: "newest saved cue",
            startMilliseconds: 5_000,
            createdAt: Date(timeIntervalSince1970: 1_900_000_000)
        )

        let oldCueID = try #require(try app.excerpt.database?.cueID(forExcerptID: old.id))
        let middleCueID = try #require(try app.excerpt.database?.cueID(forExcerptID: middle.id))
        let newestCueID = try #require(try app.excerpt.database?.cueID(forExcerptID: newest.id))

        #expect(app.excerpt.residentRelations.isEmpty)

        app.openExcerpt(middle)
        #expect(app.canOpenPreviousExcerpt)
        #expect(app.canOpenNextExcerpt)

        app.openPreviousExcerpt()
        #expect(app.excerpt.selectedPlaybackCueID == oldCueID)
        #expect(app.excerpt.selectedExcerpt?.content == old.content)
        #expect(!app.canOpenPreviousExcerpt)

        app.openNextExcerpt()
        #expect(app.excerpt.selectedPlaybackCueID == middleCueID)

        app.openNextExcerpt()
        #expect(app.excerpt.selectedPlaybackCueID == newestCueID)
        #expect(!app.canOpenNextExcerpt)
    }
}

@MainActor
@Test
func excerptPlaybackNavigationUsesProvidedTableScope() async throws {
    try await withTemporaryNavigationApp { app, database in
        let outsideScope = try insertNavigationExcerpt(
            in: database,
            content: "outside filtered excerpt",
            startMilliseconds: 1_000,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let filteredMiddle = try insertNavigationExcerpt(
            in: database,
            content: "filtered middle excerpt",
            startMilliseconds: 3_000,
            createdAt: Date(timeIntervalSince1970: 1_800_000_000)
        )
        let filteredNewest = try insertNavigationExcerpt(
            in: database,
            content: "filtered newest excerpt",
            startMilliseconds: 5_000,
            createdAt: Date(timeIntervalSince1970: 1_900_000_000)
        )
        let outsideCueID = try #require(try app.excerpt.database?.cueID(forExcerptID: outsideScope.id))
        let filteredMiddleCueID = try #require(try app.excerpt.database?.cueID(forExcerptID: filteredMiddle.id))
        let filteredNewestCueID = try #require(try app.excerpt.database?.cueID(forExcerptID: filteredNewest.id))

        #expect(app.excerpt.residentRelations.isEmpty)
        app.openExcerpt(
            filteredMiddle,
            cueID: filteredMiddleCueID,
            navigationCueIDs: [filteredNewestCueID, filteredMiddleCueID]
        )
        #expect(app.canOpenPreviousExcerpt)
        #expect(!app.canOpenNextExcerpt)

        app.openPreviousExcerpt()
        #expect(app.excerpt.selectedPlaybackCueID == filteredNewestCueID)
        #expect(!app.canOpenPreviousExcerpt)

        app.openNextExcerpt()
        #expect(app.excerpt.selectedPlaybackCueID == filteredMiddleCueID)
        #expect(!app.canOpenNextExcerpt)
        #expect(app.excerpt.selectedPlaybackCueID != outsideCueID)
    }
}

@MainActor
@Test
func excerptPlaybackNavigationAvailabilityUsesCachedScope() async throws {
    try await withTemporaryNavigationApp { app, database in
        let filteredMiddle = try insertNavigationExcerpt(
            in: database,
            content: "filtered middle excerpt",
            startMilliseconds: 3_000,
            createdAt: Date(timeIntervalSince1970: 1_800_000_000)
        )
        let filteredNewest = try insertNavigationExcerpt(
            in: database,
            content: "filtered newest excerpt",
            startMilliseconds: 5_000,
            createdAt: Date(timeIntervalSince1970: 1_900_000_000)
        )
        let filteredMiddleCueID = try #require(try app.excerpt.database?.cueID(forExcerptID: filteredMiddle.id))
        let filteredNewestCueID = try #require(try app.excerpt.database?.cueID(forExcerptID: filteredNewest.id))

        app.openExcerpt(
            filteredMiddle,
            cueID: filteredMiddleCueID,
            navigationCueIDs: [filteredNewestCueID, filteredMiddleCueID]
        )
        app.indexingDatabase = nil

        #expect(app.canOpenPreviousExcerpt)
        #expect(!app.canOpenNextExcerpt)
    }
}

@MainActor
@Test
func excerptPlaybackNavigationAvailabilityUsesCachedDatabaseSnapshot() async throws {
    try await withTemporaryNavigationApp { app, database in
        _ = try insertNavigationExcerpt(
            in: database,
            content: "old saved cue",
            startMilliseconds: 1_000,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let middle = try insertNavigationExcerpt(
            in: database,
            content: "middle saved cue",
            startMilliseconds: 3_000,
            createdAt: Date(timeIntervalSince1970: 1_800_000_000)
        )
        _ = try insertNavigationExcerpt(
            in: database,
            content: "newest saved cue",
            startMilliseconds: 5_000,
            createdAt: Date(timeIntervalSince1970: 1_900_000_000)
        )

        app.openExcerpt(middle)
        app.indexingDatabase = nil

        #expect(app.canOpenPreviousExcerpt)
        #expect(app.canOpenNextExcerpt)
    }
}

@MainActor
@Test
func openFileObjectPlaybackUsesExplicitSubtitleWithoutPersistingDefaultAndHandlesStaleSubtitle() async throws {
    let fixtureRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerFilePlaybackTests-\(UUID().uuidString)", isDirectory: true)
    let showDir = fixtureRoot.appendingPathComponent("Show", isDirectory: true)
    let databaseURL = fixtureRoot.appendingPathComponent("CueSeeker.sqlite")
    let suiteName = "CueSeekerFilePlaybackTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    try FileManager.default.createDirectory(at: showDir, withIntermediateDirectories: true)
    defer {
        defaults.removePersistentDomainAndPlist(forName: suiteName)
        try? FileManager.default.removeItem(at: fixtureRoot)
    }

    let srt = "1\n00:00:01,000 --> 00:00:02,000\nLine\n"
    let ep1Video = showDir.appendingPathComponent("EP01.mkv")
    let ep1Ass = showDir.appendingPathComponent("EP01.ass")
    let ep1Srt = showDir.appendingPathComponent("EP01.en.srt")
    let ep2Video = showDir.appendingPathComponent("EP02.mkv")
    let ep2Srt = showDir.appendingPathComponent("EP02.srt")
    try Data("v".utf8).write(to: ep1Video)
    try Data("v".utf8).write(to: ep2Video)
    try """
    [Script Info]
    Title: EP01
    [Events]
    Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
    Dialogue: 0,0:00:01.00,0:00:02.00,Default,,0,0,0,,Line
    """.write(to: ep1Ass, atomically: true, encoding: .utf8)
    try srt.write(to: ep1Srt, atomically: true, encoding: .utf8)
    try srt.write(to: ep2Srt, atomically: true, encoding: .utf8)

    _ = NSApplication.shared
    let app = AppCoordinator(userDefaults: defaults, databaseURL: databaseURL)
    let indexingDB = try #require(app.indexingDatabase)
    let libraryDB = try #require(app.library.libraryDatabase)
    let indexedDB = try #require(app.library.indexedContentDatabase)
    let result = try SubtitleIndexer().index(folder: fixtureRoot, into: indexingDB)
    try libraryDB.refreshPresentationAfterIndexedContentChange(
        affectedFolderPaths: Set(result.affectedFolderPaths)
    )
    app.indexing.selectedFolders = [fixtureRoot.standardizedMediaURL]

    let objects = try indexedDB.objects(in: showDir.mediaPath)
    let ep1Object = try #require(objects.first { URL.fromMediaPath($0.videoPath).mediaPath == ep1Video.mediaPath })
    let enSrtSubtitle = try #require(ep1Object.subtitles.first { URL.fromMediaPath($0.path).mediaPath == ep1Srt.mediaPath })

    // Default subtitle is EP01.ass (exact match .ass beats .en.srt).
    let defaultBefore = try #require(app.playback.defaultPlaybackSubtitle(forVideoPath: ep1Video.mediaPath))
    #expect(URL.fromMediaPath(defaultBefore.subtitlePath).mediaPath == ep1Ass.mediaPath)

    // Playing from a non-default subtitle row loads that subtitle and builds the folder episode playlist,
    // without overwriting default_subtitle_file_id.
    app.openFileObjectPlayback(ep1Object, inFolderPath: showDir.mediaPath, subtitle: enSrtSubtitle)
    #expect(!app.currentPlaybackItemLeftLibrary)
    #expect(app.playback.currentPlaybackSubtitlePath.map { URL.fromMediaPath($0).mediaPath } == ep1Srt.mediaPath)
    #expect(app.canOpenNextLibraryVideo)
    let recordedAfterExplicit = try #require(try libraryDB.videoSubtitles(forVideoFile: ep1Video))
    #expect(recordedAfterExplicit.defaultSubtitleFileID == nil)
    #expect(
        app.playback.defaultPlaybackSubtitle(forVideoPath: ep1Video.mediaPath).map {
            URL.fromMediaPath($0.subtitlePath).mediaPath
        } == ep1Ass.mediaPath
    )

    // Re-opening from the video row restores the default subtitle.
    app.openFileObjectPlayback(ep1Object, inFolderPath: showDir.mediaPath, subtitle: nil)
    #expect(!app.currentPlaybackItemLeftLibrary)
    #expect(app.playback.currentPlaybackSubtitlePath.map { URL.fromMediaPath($0).mediaPath } == ep1Ass.mediaPath)

    // Playing a stale subtitle no longer in the library enters the standard missing-item error banner state.
    let staleSubtitle = IndexedContentSubtitle(
        id: 999_999,
        path: showDir.appendingPathComponent("EP01.removed.srt").mediaPath,
        name: "EP01.removed.srt"
    )
    app.openFileObjectPlayback(ep1Object, inFolderPath: showDir.mediaPath, subtitle: staleSubtitle)
    #expect(app.currentPlaybackItemLeftLibrary)
    #expect(app.playback.playbackStatus == .loadFailed)
    #expect(app.playback.errorMessages[.notInLibrary] != nil)
}

@MainActor
@Test
func onDemandPlaybackHistoryAndLevel1FolderDirectPlaybackMatchUnifiedPlayResumeRules() async throws {
    let fixtureRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerUnifiedPlayResumeTests-\(UUID().uuidString)", isDirectory: true)
    let showDir = fixtureRoot.appendingPathComponent("Show", isDirectory: true)
    let databaseURL = fixtureRoot.appendingPathComponent("CueSeeker.sqlite")
    let suiteName = "CueSeekerUnifiedPlayResumeTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    try FileManager.default.createDirectory(at: showDir, withIntermediateDirectories: true)
    defer {
        defaults.removePersistentDomainAndPlist(forName: suiteName)
        try? FileManager.default.removeItem(at: fixtureRoot)
    }

    let srt = "1\n00:00:01,000 --> 00:00:02,000\nLine\n"
    let ep1Video = showDir.appendingPathComponent("EP01.mkv")
    let ep1Srt = showDir.appendingPathComponent("EP01.srt")
    let ep2Video = showDir.appendingPathComponent("EP02.mkv")
    let ep2Srt = showDir.appendingPathComponent("EP02.srt")
    try Data("v".utf8).write(to: ep1Video)
    try Data("v".utf8).write(to: ep2Video)
    try srt.write(to: ep1Srt, atomically: true, encoding: .utf8)
    try srt.write(to: ep2Srt, atomically: true, encoding: .utf8)

    _ = NSApplication.shared
    let app = AppCoordinator(userDefaults: defaults, databaseURL: databaseURL)
    let indexingDB = try #require(app.indexingDatabase)
    let libraryDB = try #require(app.library.libraryDatabase)
    let indexedDB = try #require(app.library.indexedContentDatabase)
    let result = try SubtitleIndexer().index(folder: fixtureRoot, into: indexingDB)
    try libraryDB.refreshPresentationAfterIndexedContentChange(
        affectedFolderPaths: Set(result.affectedFolderPaths)
    )
    app.indexing.selectedFolders = [fixtureRoot.standardizedMediaURL]

    // 1. Freshly indexed videos have no playback history; manual watch state does not create one.
    let initialObjects = try indexedDB.objects(in: showDir.mediaPath)
    #expect(initialObjects.count == 2)
    #expect((try libraryDB.libraryPlaybackHistory(forVideoFile: ep1Video)) == nil)
    #expect(!app.library.hasFolderPlaybackHistory(forFolderPath: showDir.mediaPath))

    try libraryDB.setLibraryWatchState(videoFile: ep1Video, duration: 1200, state: .watching)
    #expect((try libraryDB.libraryPlaybackHistory(forVideoFile: ep1Video)) == nil)
    #expect(!app.library.hasFolderPlaybackHistory(forFolderPath: showDir.mediaPath))

    // 2. Empty updated_at (tombstone-restored progress without recent history) still reports Play.
    let ep1ID = try #require(initialObjects.first { URL.fromMediaPath($0.videoPath).mediaPath == ep1Video.mediaPath }?.id)
    try SQLiteDatabase(path: databaseURL).execute(
        """
        INSERT INTO library_playback_history(video_file_id, position_ms, duration, started_at, completed_at, updated_at)
        VALUES (\(ep1ID), 5000, 1200, '2026-12-01T00:00:00Z', NULL, '');
        """
    )
    #expect((try libraryDB.libraryPlaybackHistory(forVideoFile: ep1Video))?.updatedAt.isEmpty == true)
    #expect(!app.library.hasFolderPlaybackHistory(forFolderPath: showDir.mediaPath))

    // 3. Level 1 folder direct playback without cached completeLibraryFolderDetailsByPath opens EP01 with full playlist.
    #expect(app.library.completeLibraryFolderDetailsByPath[showDir.mediaPath] == nil)
    #expect(app.openLibraryFolderSummaryPlayback(forFolderPath: showDir.mediaPath))
    #expect(!app.currentPlaybackItemLeftLibrary)
    #expect(app.library.selectedLibraryVideo.map { URL.fromMediaPath($0.videoPath).mediaPath } == ep1Video.mediaPath)
    #expect(app.canOpenNextLibraryVideo)
    #expect(!app.canOpenPreviousLibraryVideo)

    // 4. Actual playback history on EP02 flips on-demand DB query and Level 1 folder history check to Resume.
    try libraryDB.upsertLibraryPlaybackHistory(
        videoFile: ep2Video,
        positionMilliseconds: 42_000,
        duration: 1200,
        updatedAt: Date(timeIntervalSince1970: 1_800_000_000)
    )
    #expect((try libraryDB.libraryPlaybackHistory(forVideoFile: ep2Video))?.updatedAt.isEmpty == false)
    #expect(app.library.hasFolderPlaybackHistory(forFolderPath: showDir.mediaPath))

    // 5. Level 1 folder direct playback now resumes EP02 directly from DB fallback with full folder playlist.
    #expect(app.library.completeLibraryFolderDetailsByPath[showDir.mediaPath] == nil)
    #expect(app.openLibraryFolderSummaryPlayback(forFolderPath: showDir.mediaPath))
    #expect(!app.currentPlaybackItemLeftLibrary)
    #expect(app.library.selectedLibraryVideo.map { URL.fromMediaPath($0.videoPath).mediaPath } == ep2Video.mediaPath)
    #expect(app.canOpenPreviousLibraryVideo)
    #expect(!app.canOpenNextLibraryVideo)

    // 6. Removed folder not in DB/cache enters missing-item playback state via stopPlaybackForItemNotInLibrary().
    let removedFolderPath = fixtureRoot.appendingPathComponent("RemovedShow", isDirectory: true).mediaPath
    #expect(!app.openLibraryFolderSummaryPlayback(forFolderPath: removedFolderPath))
    #expect(app.playback.isPlaybackSurfaceExpanded)
    #expect(app.currentPlaybackItemLeftLibrary)
    #expect(app.playback.playbackStatus == .loadFailed)
    #expect(app.playback.errorMessages[.notInLibrary] != nil)
}

@MainActor
@Test
func deletingOnlyPlayedVideoWhileOnRecentResetsLibraryDetailAndFolderSummaryPlaybackToPlay() async throws {
    let fixtureRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerRecentDecoupleTests-\(UUID().uuidString)", isDirectory: true)
    let showDir = fixtureRoot.appendingPathComponent("Show", isDirectory: true)
    let databaseURL = fixtureRoot.appendingPathComponent("CueSeeker.sqlite")
    let suiteName = "CueSeekerRecentDecoupleTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    try FileManager.default.createDirectory(at: showDir, withIntermediateDirectories: true)
    defer {
        defaults.removePersistentDomainAndPlist(forName: suiteName)
        try? FileManager.default.removeItem(at: fixtureRoot)
    }

    let srt = "1\n00:00:01,000 --> 00:00:02,000\nLine\n"
    let ep1Video = showDir.appendingPathComponent("EP01.mkv")
    let ep1Srt = showDir.appendingPathComponent("EP01.srt")
    let ep2Video = showDir.appendingPathComponent("EP02.mkv")
    let ep2Srt = showDir.appendingPathComponent("EP02.srt")
    try Data("v".utf8).write(to: ep1Video)
    try Data("v".utf8).write(to: ep2Video)
    try srt.write(to: ep1Srt, atomically: true, encoding: .utf8)
    try srt.write(to: ep2Srt, atomically: true, encoding: .utf8)

    _ = NSApplication.shared
    let app = AppCoordinator(userDefaults: defaults, databaseURL: databaseURL)
    let indexingDB = try #require(app.indexingDatabase)
    let libraryDB = try #require(app.library.libraryDatabase)
    let initialResult = try SubtitleIndexer().index(folder: fixtureRoot, into: indexingDB)
    try libraryDB.refreshPresentationAfterIndexedContentChange(
        affectedFolderPaths: Set(initialResult.affectedFolderPaths)
    )
    app.indexing.selectedFolders = [fixtureRoot.standardizedMediaURL]

    // Record playback history on EP01 only, then hydrate both Recent and Library caches.
    try libraryDB.upsertLibraryPlaybackHistory(
        videoFile: ep1Video,
        positionMilliseconds: 30_000,
        duration: 1200,
        updatedAt: Date(timeIntervalSince1970: 1_800_000_000)
    )
    app.library.hydrateRecentWatchingAsync()
    app.library.hydrateCompleteLibraryAsync()
    await app.library.recentWatchingTask?.value
    await app.library.completeLibraryTask?.value
    let initialDetail = try #require(
        await app.library.completeLibraryFolderDetailFromStore(folderPath: showDir.mediaPath)
    )
    #expect(initialDetail.recentWatchingPresentation(includesNeverPlayed: false).map {
        URL.fromMediaPath($0.videoPath).mediaPath
    } == ep1Video.mediaPath)
    #expect(app.library.hasFolderPlaybackHistory(forFolderPath: showDir.mediaPath))

    // Stay on Recent while deleting the only played video (EP01) and re-indexing.
    app.activateWorkbenchPanelMode(.recentWatching)
    try FileManager.default.removeItem(at: ep1Video)
    try FileManager.default.removeItem(at: ep1Srt)
    let reindexResult = try SubtitleIndexer().index(folder: fixtureRoot, into: indexingDB)
    try libraryDB.refreshPresentationAfterIndexedContentChange(
        affectedFolderPaths: Set(reindexResult.affectedFolderPaths)
    )
    app.library.refreshLoadedRecentWatching()
    app.library.refreshCompleteLibrary()
    await app.library.completeLibraryTask?.value

    // Recent remains frozen with stale EP01 until leaving/re-entering Recent.
    #expect(app.library.recentNeedsReloadAfterIndexedMutation)
    #expect(app.library.recentWatchingItems.contains {
        URL.fromMediaPath($0.videoPath).mediaPath == ep1Video.mediaPath && !$0.updatedAt.isEmpty
    })

    // Library Level 1 menu, Level 2 Cover Summary detail, and folder summary playback must NOT read frozen Recent.
    #expect(!app.library.hasFolderPlaybackHistory(forFolderPath: showDir.mediaPath))
    let updatedDetail = try #require(
        await app.library.completeLibraryFolderDetailFromStore(folderPath: showDir.mediaPath)
    )
    #expect(updatedDetail.videos.map { URL.fromMediaPath($0.videoPath).mediaPath } == [ep2Video.mediaPath])
    #expect(updatedDetail.recentWatchingPresentation(includesNeverPlayed: false) == nil)

    // Triggering folder playback opens remaining EP02 cleanly instead of failing on deleted EP01.
    #expect(app.openLibraryFolderSummaryPlayback(forFolderPath: showDir.mediaPath))
    #expect(!app.currentPlaybackItemLeftLibrary)
    #expect(app.library.selectedLibraryVideo.map { URL.fromMediaPath($0.videoPath).mediaPath } == ep2Video.mediaPath)
}

@MainActor
private func indexFakeLibraryVideo(in database: IndexingDatabase, basename: String) throws {
    try database.replaceEntries(
        subtitleFile: URL(fileURLWithPath: "/Media/\(basename).srt"),
        videoFile: URL(fileURLWithPath: "/Media/\(basename).mkv"),
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:02,000",
                startMilliseconds: 1_000,
                endMilliseconds: 2_000,
                text: "placeholder \(basename)"
            )
        ]
    )
}

private func insertNavigationExcerpt(
    in database: IndexingDatabase,
    content: String,
    startMilliseconds: Int,
    createdAt: Date
) throws -> Excerpt {
    let subtitleFile = URL(
        fileURLWithPath: "/Media/ExcerptNavigation-\(startMilliseconds).srt"
    )
    let videoFile = URL(
        fileURLWithPath: "/Media/ExcerptNavigation-\(startMilliseconds).mkv"
    )
    try database.replaceEntries(
        subtitleFile: subtitleFile,
        videoFile: videoFile,
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:00,000",
                endTimecode: "00:00:01,000",
                startMilliseconds: startMilliseconds,
                endMilliseconds: startMilliseconds + 1_000,
                text: content
            )
        ]
    )
    let selection = try #require(try PlaybackSubtitleDatabase(path: database.path).cueTextSelection(
        forSubtitleFile: subtitleFile,
        atMilliseconds: startMilliseconds
    ))
    let excerptDatabase = try ExcerptDatabase(path: database.path)
    if try excerptDatabase.firstExcerptListID() == nil {
        _ = try excerptDatabase.createExcerptList(name: "Default")
    }
    return try excerptDatabase.upsertExcerpt(
        selection: selection,
        createdAt: createdAt
    )
}

@MainActor
private func withTemporaryNavigationApp(
    _ body: @MainActor (AppCoordinator, IndexingDatabase) throws -> Void
) async throws {
    let suiteName = "CueSeekerAppNavigationTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let databaseURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerAppNavigationTests-\(UUID().uuidString)")
        .appendingPathExtension("sqlite")
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        removeTemporaryDatabase(at: databaseURL)
        try? FileManager.default.removeItem(atPath: databaseURL.path + "-wal")
        try? FileManager.default.removeItem(atPath: databaseURL.path + "-shm")
    }

    _ = NSApplication.shared
    let app = AppCoordinator(userDefaults: userDefaults, databaseURL: databaseURL)
    let database = try #require(app.indexingDatabase)
    try body(app, database)
}
