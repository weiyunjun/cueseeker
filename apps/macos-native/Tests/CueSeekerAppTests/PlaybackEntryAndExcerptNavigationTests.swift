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
        #expect(app.playback.chromeSnapshot.displayTitle == "Search Row Title")
        #expect(app.playback.chromeSnapshot.hasPlaybackSelection)

        try indexFakeLibraryVideo(in: database, basename: "A")
        try indexFakeLibraryVideo(in: database, basename: "B")
        try indexFakeLibraryVideo(in: database, basename: "C")
        app.library.libraryVideos = try #require(app.library.libraryDatabase).libraryVideos(
            under: [URL(fileURLWithPath: "/Media")]
        )
        let videoB = try #require(app.library.libraryVideos.first {
            $0.videoPath == "/Media/B.mkv"
        })

        // A video the database holds reads its own Display Title, whatever
        // title the entry passes.
        app.openLibraryVideo(videoB, displayTitle: "Library Row Title")
        #expect(app.playback.chromeSnapshot.displayTitle == "Media - 02")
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
        #expect(app.playback.chromeSnapshot.displayTitle == "Media - 04")
        #expect(app.playback.chromeSnapshot.canGoPrevious)
        #expect(!app.playback.chromeSnapshot.canGoNext)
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
        app.library.libraryVideos = try #require(app.library.libraryDatabase).libraryVideos(
            under: [URL(fileURLWithPath: "/Media")]
        )
        let libraryVideo = try #require(app.library.libraryVideos.first {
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
