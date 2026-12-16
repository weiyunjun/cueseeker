import AppKit
import Foundation
import Testing
@testable import CueSeekerCore
@testable import CueSeekerApp

@MainActor
@Test
func libraryRouteHydrationReusesCompletedSnapshotsUntilExplicitRefresh() async throws {
    try await withTemporaryLibraryRouteApp { app, database in
        app.library.hydrateLibraryAsync()
        app.library.hydrateRecentWatchingAsync()
        app.library.hydrateTestRecentWatchingAsync()
        app.library.hydrateCompleteLibraryAsync()

        #expect(app.library.libraryPresentationRevision == 0)
        #expect(app.library.recentWatchingRevision == 0)
        #expect(app.library.testRecentWatchingRevision == 0)
        #expect(app.library.completeLibraryRevision == 0)

        let fixture = try prepareLibraryRouteFixture(
            in: database,
            libraryDatabase: try #require(app.library.libraryDatabase)
        )
        app.indexing.selectedFolders = [fixture.root]

        app.library.hydrateLibraryAsync()
        app.library.hydrateRecentWatchingAsync()
        app.library.hydrateTestRecentWatchingAsync()
        app.library.hydrateCompleteLibraryAsync()

        await app.library.libraryTask?.value
        await app.library.recentWatchingTask?.value
        await app.library.testRecentWatchingTask?.value
        await app.library.completeLibraryTask?.value

        #expect(app.library.libraryStatus == .completed)
        #expect(app.library.recentWatchingStatus == .completed)
        #expect(app.library.testRecentWatchingStatus == .completed)
        #expect(app.library.completeLibraryStatus == .completed)
        #expect(app.library.libraryVideos.count == 1)
        #expect(app.library.recentWatchingItems.count == 1)
        #expect(app.library.testRecentWatchingItems.count == 1)
        #expect(app.library.completeLibraryFolderSummaries.count == 1)

        let folderPath = try #require(
            app.library.completeLibraryFolderSummaries.first?.folderPath
        )
        let sharedDetail = try #require(
            await app.library.completeLibraryFolderDetailFromStore(
                folderPath: folderPath
            )
        )
        #expect(
            app.library.completeLibraryFolderDetailsByPath[folderPath]
                == sharedDetail
        )
        let cachedDetail = await app.library.completeLibraryFolderDetailFromStore(
            folderPath: folderPath
        )
        #expect(cachedDetail == sharedDetail)

        let libraryRevision = app.library.libraryPresentationRevision
        let recentRevision = app.library.recentWatchingRevision
        let testRecentRevision = app.library.testRecentWatchingRevision
        let completeRevision = app.library.completeLibraryRevision

        app.library.libraryTask = nil
        app.library.recentWatchingTask = nil
        app.library.testRecentWatchingTask = nil
        app.library.completeLibraryTask = nil

        app.library.hydrateLibraryAsync()
        app.library.hydrateRecentWatchingAsync()
        app.library.hydrateTestRecentWatchingAsync()
        app.library.hydrateCompleteLibraryAsync()
        await Task.yield()

        #expect(app.library.libraryTask == nil)
        #expect(app.library.recentWatchingTask == nil)
        #expect(app.library.testRecentWatchingTask == nil)
        #expect(app.library.completeLibraryTask == nil)
        #expect(app.library.libraryPresentationRevision == libraryRevision)
        #expect(app.library.recentWatchingRevision == recentRevision)
        #expect(app.library.testRecentWatchingRevision == testRecentRevision)
        #expect(app.library.completeLibraryRevision == completeRevision)

        app.library.refreshCompleteLibrary(preservesExistingSnapshot: true)
        #expect(app.library.completeLibraryStatus == .completed)
        await app.library.completeLibraryTask?.value
        #expect(app.library.completeLibraryRevision == completeRevision + 1)
        #expect(app.library.completeLibraryFolderDetailsByPath.isEmpty)

        app.library.refreshLibrary()
        app.library.refreshRecentWatching()
        app.library.refreshTestRecentWatching()
        app.library.refreshCompleteLibrary()

        await app.library.libraryTask?.value
        await app.library.recentWatchingTask?.value
        await app.library.testRecentWatchingTask?.value
        await app.library.completeLibraryTask?.value

        #expect(app.library.libraryPresentationRevision == libraryRevision + 1)
        #expect(app.library.recentWatchingRevision == recentRevision + 1)
        #expect(app.library.testRecentWatchingRevision == testRecentRevision + 1)
        #expect(app.library.completeLibraryRevision == completeRevision + 2)
        #expect(app.library.completeLibraryFolderDetailsByPath.isEmpty)
    }
}

@MainActor
@Test
func playbackHistoryChangesReloadRecentAndDetailWithoutRebuildingLibrarySummary() async throws {
    try await withTemporaryLibraryRouteApp { app, database in
        let fixture = try prepareLibraryRouteFixture(
            in: database,
            libraryDatabase: try #require(app.library.libraryDatabase)
        )
        app.indexing.selectedFolders = [fixture.root]
        app.library.applyCompleteLibrary(
            try #require(app.library.libraryDatabase).completeLibraryFolderSummaries(under: [fixture.root])
        )
        let folderPath = try #require(
            app.library.completeLibraryFolderSummaries.first?.folderPath
        )
        _ = try #require(
            await app.library.completeLibraryFolderDetailFromStore(folderPath: folderPath)
        )
        app.library.testRecentWatchingStatus = .completed

        let initialHistoryRevision = app.library.libraryPlaybackHistoryRevision
        let initialCompleteRevision = app.library.completeLibraryRevision
        app.recordRecentLibraryWatching(for: fixture.video)

        await app.library.recentWatchingTask?.value
        await app.library.testRecentWatchingTask?.value

        #expect(app.library.libraryPlaybackHistoryRevision == initialHistoryRevision + 1)
        #expect(app.library.completeLibraryRevision == initialCompleteRevision)
        #expect(app.library.completeLibraryTask == nil)
        #expect(app.library.recentWatchingItems.count == 1)
        #expect(app.library.testRecentWatchingItems.count == 1)

        app.library.recentWatchingTask = nil
        app.library.testRecentWatchingTask = nil
        let manualHistoryRevision = app.library.libraryPlaybackHistoryRevision
        let manualCompleteRevision = app.library.completeLibraryRevision
        app.library.markLibraryVideo(fixture.video, as: .finished)

        try await waitForLibraryRouteCondition {
            app.library.libraryPlaybackHistoryRevision == manualHistoryRevision + 1
        }
        #expect(app.library.completeLibraryFolderDetailsByPath[folderPath] != nil)
        #expect(
            app.library.completeLibraryFolderDetailStatusesByPath[folderPath]
                == .completed
        )
        await app.library.completeLibraryFolderDetailTasks[folderPath]?.value
        await app.library.recentWatchingTask?.value
        await app.library.testRecentWatchingTask?.value

        #expect(app.library.completeLibraryRevision == manualCompleteRevision)
        #expect(app.library.completeLibraryTask == nil)
        #expect(
            try app.library.libraryDatabase?.libraryPlaybackHistory(forVideoFile: fixture.videoURL)?
                .completedAt != nil
        )
        #expect(
            app.library.completeLibraryFolderDetailsByPath[folderPath]?
                .videos.first?.watchState == .finished
        )
    }
}

@MainActor
@Test
func deferredPlaybackHistoryFlushUpdatesSharedRecentAndLibraryDetail() async throws {
    try await withTemporaryLibraryRouteApp { app, database in
        let fixture = try prepareLibraryRouteFixture(
            in: database,
            libraryDatabase: try #require(app.library.libraryDatabase)
        )
        try app.library.libraryDatabase?.setLibraryWatchState(
            videoFile: fixture.videoURL,
            duration: fixture.video.duration,
            state: .unwatched
        )
        app.indexing.selectedFolders = [fixture.root]
        app.library.applyCompleteLibrary(
            try #require(app.library.libraryDatabase).completeLibraryFolderSummaries(under: [fixture.root])
        )
        let folderPath = try #require(
            app.library.completeLibraryFolderSummaries.first?.folderPath
        )
        let initialDetail = try #require(
            await app.library.completeLibraryFolderDetailFromStore(folderPath: folderPath)
        )
        #expect(initialDetail.videos.first?.watchState == .unwatched)
        app.library.testRecentWatchingItems = []
        app.library.testRecentWatchingStatus = .completed

        app.recordRecentLibraryWatching(
            for: fixture.video,
            refreshPresentation: false
        )

        #expect(
            app.pendingLibraryPlaybackHistoryPresentationVideoPaths
                == Set([fixture.videoURL.path])
        )
        #expect(
            app.library.completeLibraryFolderDetailsByPath[folderPath]?
                .videos.first?.watchState == .unwatched
        )

        app.flushPendingLibraryPlaybackHistoryPresentations()

        #expect(app.pendingLibraryPlaybackHistoryPresentationVideoPaths.isEmpty)
        #expect(app.library.testRecentWatchingStatus == .completed)
        #expect(app.library.completeLibraryFolderDetailsByPath[folderPath] != nil)
        #expect(
            app.library.completeLibraryFolderDetailsByPath[folderPath]?
                .videos.first?.watchState == .watching
        )
        #expect(app.library.testRecentWatchingItems.first?.videoPath == fixture.videoURL.path)
        #expect(app.library.testRecentWatchingItems.first?.watchState == .watching)
        await app.library.completeLibraryFolderDetailTasks[folderPath]?.value
        await app.library.testRecentWatchingTask?.value

        #expect(
            app.library.completeLibraryFolderDetailsByPath[folderPath]?
                .videos.first?.watchState == .watching
        )
        #expect(app.library.testRecentWatchingItems.first?.videoPath == fixture.videoURL.path)
        #expect(app.library.testRecentWatchingItems.first?.watchState == .watching)
    }
}

@MainActor
@Test
func reindexAddingPairedSubtitleWhileInLibraryRefreshesFolderDetailSubtitleCountOnReappearance() async throws {
    try await withTemporaryLibraryRouteApp { app, database in
        let libraryDatabase = try #require(app.library.libraryDatabase)
        let fixture = try prepareLibraryRouteFixture(
            in: database,
            libraryDatabase: libraryDatabase
        )
        app.indexing.selectedFolders = [fixture.root]
        app.activateWorkbenchPanelMode(.testLibrary)

        app.library.hydrateCompleteLibraryAsync()
        await app.library.completeLibraryTask?.value
        let folderPath = try #require(
            app.library.completeLibraryFolderSummaries.first?.folderPath
        )
        let initialDetail = try #require(
            await app.library.completeLibraryFolderDetailFromStore(folderPath: folderPath)
        )
        #expect(initialDetail.videos.count == 1)
        #expect(initialDetail.subtitleCount == 1)

        // While staying on Library (.testLibrary), reindex adds a second paired subtitle for the
        // same video (video count stays 1, single-layer paired subtitle count changes 1 -> 2).
        let secondSubtitleURL = fixture.root.appendingPathComponent("Show/Episode 1.ja.srt")
        try database.replaceEntries(
            subtitleFile: secondSubtitleURL,
            videoFile: fixture.videoURL,
            entries: [
                SubtitleEntry(
                    sequenceNumber: 1,
                    startTimecode: "00:00:01,000",
                    endTimecode: "00:00:02,000",
                    startMilliseconds: 1_000,
                    endMilliseconds: 2_000,
                    text: "second paired subtitle"
                )
            ]
        )
        try libraryDatabase.refreshPresentationAfterIndexedContentChange()
        app.library.refreshLibrary()
        app.library.refreshCompleteLibrary()

        #expect(app.library.libraryNeedsReloadAfterIndexedMutation)
        #expect(app.library.completeLibraryFolderDetailsByPath[folderPath]?.subtitleCount == 1)

        // Presentation preparation consumes deferred reload, invalidates stale detail cache,
        // awaits summary refresh, and hydrates the updated subtitleCount (2).
        await app.prepareWorkbenchSurfaceForPresentation(.libraryFolder(folderPath: folderPath))
        #expect(!app.library.libraryNeedsReloadAfterIndexedMutation)
        #expect(app.library.completeLibraryFolderDetailsByPath[folderPath]?.videos.count == 1)
        #expect(app.library.completeLibraryFolderDetailsByPath[folderPath]?.subtitleCount == 2)

        // Removing the extra subtitle while staying on Library and calling
        // refreshLibraryOnReappearanceIfNeeded() invalidates detail cache synchronously before
        // presentation preparation awaits the in-flight summary refresh and reloads subtitleCount (1).
        _ = try database.publishLibraryIndex(
            PreparedLibraryIndex(
                folder: fixture.root,
                changedFiles: [],
                bindingRefreshes: [],
                missingVideoSubtitleFiles: [],
                keptSubtitlePaths: [fixture.root.appendingPathComponent("Show/Episode 1.srt").mediaPath]
            )
        )
        try libraryDatabase.refreshPresentationAfterIndexedContentChange()
        app.library.refreshLibrary()
        app.library.refreshCompleteLibrary()
        #expect(app.library.libraryNeedsReloadAfterIndexedMutation)

        app.library.refreshLibraryOnReappearanceIfNeeded()
        #expect(!app.library.libraryNeedsReloadAfterIndexedMutation)
        #expect(app.library.completeLibraryFolderDetailsByPath.isEmpty)

        await app.prepareWorkbenchSurfaceForPresentation(.libraryFolder(folderPath: folderPath))
        #expect(app.library.completeLibraryFolderDetailsByPath[folderPath]?.videos.count == 1)
        #expect(app.library.completeLibraryFolderDetailsByPath[folderPath]?.subtitleCount == 1)
    }
}

@MainActor
@Test
func manualWatchStateMarksNeverPlayedCachedFolderAndVideosWithoutCreatingPlaybackHistory() async throws {
    try await withTemporaryLibraryRouteApp { app, database in
        let libraryDatabase = try #require(app.library.libraryDatabase)
        let root = URL(fileURLWithPath: "/Media/Never Played Manual Mark", isDirectory: true)
        let ep1URL = root.appendingPathComponent("Show/Episode 1.mkv")
        let ep2URL = root.appendingPathComponent("Show/Episode 2.mkv")
        for (index, videoURL) in [ep1URL, ep2URL].enumerated() {
            try database.replaceEntries(
                subtitleFile: videoURL.deletingPathExtension().appendingPathExtension("srt"),
                videoFile: videoURL,
                entries: [
                    SubtitleEntry(
                        sequenceNumber: index + 1,
                        startTimecode: "00:00:01,000",
                        endTimecode: "00:00:02,000",
                        startMilliseconds: 1_000,
                        endMilliseconds: 2_000,
                        text: "never played episode \(index + 1)"
                    )
                ]
            )
        }
        try libraryDatabase.refreshPresentationAfterIndexedContentChange()
        app.indexing.selectedFolders = [root]

        app.library.hydrateCompleteLibraryAsync()
        app.library.hydrateRecentWatchingAsync()
        app.library.hydrateTestRecentWatchingAsync()
        await app.library.completeLibraryTask?.value
        await app.library.recentWatchingTask?.value
        await app.library.testRecentWatchingTask?.value

        let folderPath = try #require(app.library.completeLibraryFolderSummaries.first?.folderPath)
        let initialDetail = try #require(
            await app.library.completeLibraryFolderDetailFromStore(folderPath: folderPath)
        )
        #expect(initialDetail.videos.map(\.watchState) == [.unwatched, .unwatched])
        #expect(app.library.recentWatchingItems.isEmpty)
        #expect(app.library.testRecentWatchingItems.count == 1)
        #expect(app.library.testRecentWatchingItems.first?.watchState == .unwatched)
        #expect(app.library.testRecentWatchingItems.first?.updatedAt.isEmpty == true)
        #expect(try libraryDatabase.libraryPlaybackHistory(forVideoFile: ep1URL) == nil)
        #expect(try libraryDatabase.libraryPlaybackHistory(forVideoFile: ep2URL) == nil)

        for targetState in [LibraryWatchState.finished, .unwatched, .watching] {
            let revisionBefore = app.library.libraryPlaybackHistoryRevision
            app.library.markCompleteLibraryFolder(folderPath: folderPath, as: targetState)
            try await waitForLibraryRouteCondition {
                app.library.libraryPlaybackHistoryRevision == revisionBefore + 1
            }

            let cachedDetail = try #require(app.library.completeLibraryFolderDetailsByPath[folderPath])
            #expect(cachedDetail.videos.map(\.watchState) == [targetState, targetState])
            #expect(cachedDetail.videos.allSatisfy { $0.positionMilliseconds == 0 && $0.historyUpdatedAt == nil })
            #expect(app.library.recentWatchingItems.isEmpty)
            #expect(app.library.testRecentWatchingItems.first?.watchState == targetState)
            #expect(app.library.testRecentWatchingItems.first?.updatedAt.isEmpty == true)
            #expect(app.library.testRecentWatchingItems.first?.positionMilliseconds == 0)
            #expect(!app.library.hasFolderPlaybackHistory(forFolderPath: folderPath))
            #expect(try libraryDatabase.libraryPlaybackHistory(forVideoFile: ep1URL) == nil)
            #expect(try libraryDatabase.libraryPlaybackHistory(forVideoFile: ep2URL) == nil)
            #expect(
                try libraryDatabase.completeLibraryFolderDetail(folderPath: folderPath)?
                    .videos.map(\.watchState) == [targetState, targetState]
            )
        }

        let ep2Video = try #require(initialDetail.videos.last?.libraryVideo)
        for targetState in [LibraryWatchState.finished, .unwatched, .watching, .finished] {
            let revisionBefore = app.library.libraryPlaybackHistoryRevision
            app.library.markLibraryVideo(ep2Video, as: targetState)
            try await waitForLibraryRouteCondition {
                app.library.libraryPlaybackHistoryRevision == revisionBefore + 1
            }

            let cachedDetail = try #require(app.library.completeLibraryFolderDetailsByPath[folderPath])
            #expect(cachedDetail.videos.map(\.watchState) == [.watching, targetState])
            #expect(app.library.testRecentWatchingItems.first?.watchState == .watching)
            #expect(try libraryDatabase.libraryPlaybackHistory(forVideoFile: ep2URL) == nil)
        }

        // Playback-history refresh fallback must not overwrite manual watch state when history is nil.
        app.library.refreshLibraryPlaybackHistoryPresentations(affectedVideoPaths: Set([ep2URL.path]))
        await app.library.completeLibraryFolderDetailTasks[folderPath]?.value
        #expect(
            app.library.completeLibraryFolderDetailsByPath[folderPath]?.videos.map(\.watchState)
                == [.watching, .finished]
        )
        #expect(try libraryDatabase.libraryPlaybackHistory(forVideoFile: ep2URL) == nil)
    }
}

private struct LibraryRouteFixture {
    let root: URL
    let videoURL: URL
    let video: LibraryVideo
}

private func prepareLibraryRouteFixture(
    in database: IndexingDatabase,
    libraryDatabase: LibraryDatabase
) throws -> LibraryRouteFixture {
    let root = URL(fileURLWithPath: "/Media/Library Route Snapshot", isDirectory: true)
    let videoURL = root.appendingPathComponent("Show/Episode 1.mkv")
    let subtitleURL = root.appendingPathComponent("Show/Episode 1.srt")
    try database.replaceEntries(
        subtitleFile: subtitleURL,
        videoFile: videoURL,
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:02,000",
                startMilliseconds: 1_000,
                endMilliseconds: 2_000,
                text: "route hydration snapshot"
            )
        ]
    )
    try libraryDatabase.refreshPresentationAfterIndexedContentChange()
    try libraryDatabase.upsertLibraryPlaybackHistory(
        videoFile: videoURL,
        positionMilliseconds: 10_000,
        duration: 100
    )
    let presentation = try #require(
        try libraryDatabase.libraryPresentation(under: [root]).first?.videos.first
    )
    return LibraryRouteFixture(
        root: root,
        videoURL: videoURL,
        video: presentation.libraryVideo
    )
}

@MainActor
private func waitForLibraryRouteCondition(
    _ condition: () -> Bool
) async throws {
    for _ in 0..<300 {
        if condition() {
            return
        }
        try await Task.sleep(nanoseconds: 5_000_000)
    }
    throw LibraryRouteSnapshotTestError.timeout
}

private enum LibraryRouteSnapshotTestError: Error {
    case timeout
}

@MainActor
private func withTemporaryLibraryRouteApp(
    _ body: @MainActor (AppCoordinator, IndexingDatabase) async throws -> Void
) async throws {
    let suiteName = "CueSeekerLibraryRouteSnapshotTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let databaseURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerLibraryRouteSnapshotTests-\(UUID().uuidString)")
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
    try await body(app, database)
}
