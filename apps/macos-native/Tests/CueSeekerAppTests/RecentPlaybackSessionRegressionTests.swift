import AppKit
import Foundation
import Testing
import CueSeekerCore
@testable import CueSeekerApp

@MainActor
@Test
func recentPlaybackNavigationPreparesSameFolderEpisodes() async throws {
    try await withTemporaryRecentPlaybackApp { app, database in
        let root = URL(fileURLWithPath: "/Media")
        let episode1 = root.appendingPathComponent("Show/Episode 1.mkv")
        let episode2 = root.appendingPathComponent("Show/Episode 2.mkv")
        let episode3 = root.appendingPathComponent("Show/Episode 3.mkv")
        try indexRecentPlaybackVideos([episode1, episode2, episode3], in: database)
        try app.library.libraryDatabase!.refreshPresentationAfterIndexedContentChange()
        try app.library.libraryDatabase!.upsertLibraryPlaybackHistory(
            videoFile: episode2,
            positionMilliseconds: 120_000,
            duration: 1_800
        )

        let recentItem = try #require(
            try app.library.libraryDatabase!.recentLibraryWatching(under: [root], limit: 5).first
        )

        await app.library.prepareRecentLibraryNavigation(for: recentItem)
        app.library.selectedLibraryVideo = recentItem.libraryVideo
        app.activePlaybackSource = .library(videoPath: recentItem.videoPath)

        #expect(app.canOpenPreviousLibraryVideo)
        #expect(app.canOpenNextLibraryVideo)
    }
}

@MainActor
@Test
func recordingLibraryPlaybackStartRefreshesLoadedRecentWatching() async throws {
    try await withTemporaryRecentPlaybackApp { app, database in
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "CueSeekerRecentPlaybackMedia-\(UUID().uuidString)",
                isDirectory: true
            )
        defer {
            try? FileManager.default.removeItem(at: root)
        }
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        let episode = root.appendingPathComponent("Show/Episode 1.mkv")
        try indexRecentPlaybackVideos([episode], in: database)
        try app.library.libraryDatabase!.refreshPresentationAfterIndexedContentChange()
        app.indexing.selectedFolders = [root]
        app.library.refreshRecentWatching()
        app.library.refreshTestRecentWatching()
        await app.library.recentWatchingTask?.value
        await app.library.testRecentWatchingTask?.value
        #expect(app.library.recentWatchingItems.isEmpty)
        #expect(app.library.testRecentWatchingItems.map(\.videoPath) == [episode.path])
        #expect(app.library.testRecentWatchingItems.first?.updatedAt.isEmpty == true)

        let video = try #require(
            try app.library.libraryDatabase!.libraryVideos(under: [root]).first
        )
        app.recordRecentLibraryWatching(for: video)
        await app.library.recentWatchingTask?.value
        await app.library.testRecentWatchingTask?.value

        #expect(app.library.recentWatchingItems.first?.videoPath == episode.path)
        #expect(app.library.testRecentWatchingItems.first?.videoPath == episode.path)
        #expect(app.library.testRecentWatchingItems.first?.updatedAt.isEmpty == false)
    }
}

@MainActor
@Test
func closingRecentLibraryPlaybackRefreshesRecentWatchingProgress() async throws {
    try await withTemporaryRecentPlaybackApp { app, database in
        let root = URL(fileURLWithPath: "/Media")
        let episode = root.appendingPathComponent("Show/Episode 1.mkv")
        try indexRecentPlaybackVideos([episode], in: database)
        try app.library.libraryDatabase!.refreshPresentationAfterIndexedContentChange()
        try app.library.libraryDatabase!.upsertLibraryPlaybackHistory(
            videoFile: episode,
            positionMilliseconds: 10_000,
            duration: 100
        )
        app.indexing.selectedFolders = [root]
        app.library.refreshRecentWatching()
        await app.library.recentWatchingTask?.value
        #expect(app.library.recentWatchingItems.first?.positionMilliseconds == 10_000)

        app.playback.ensurePlayerInitialized()
        let playbackViewModel = try #require(app.playback.playbackViewModel)
        let player = try #require(app.playback.player)
        app.activePlaybackSource = .library(videoPath: episode.path)
        playbackViewModel.player(player, didUpdateTimePosition: 42.5)
        playbackViewModel.player(player, didUpdateDuration: 100)
        await Task.yield()

        app.saveCurrentLibraryPlaybackHistoryForPlaybackClose()
        await app.library.recentWatchingTask?.value

        #expect(app.library.recentWatchingItems.first?.positionMilliseconds == 42_500)
    }
}

@MainActor
@Test
func closingNonLibraryPlaybackFlushesPendingLibraryProgress() async throws {
    try await withTemporaryRecentPlaybackApp { app, database in
        let root = URL(fileURLWithPath: "/Media")
        let episode = root.appendingPathComponent("Show/Episode 1.mkv")
        try indexRecentPlaybackVideos([episode], in: database)
        try app.library.libraryDatabase!.refreshPresentationAfterIndexedContentChange()
        try app.library.libraryDatabase!.upsertLibraryPlaybackHistory(
            videoFile: episode,
            positionMilliseconds: 10_000,
            duration: 100
        )
        app.indexing.selectedFolders = [root]
        app.library.refreshTestRecentWatching()
        await app.library.testRecentWatchingTask?.value
        #expect(app.library.testRecentWatchingItems.first?.positionMilliseconds == 10_000)

        app.playback.ensurePlayerInitialized()
        let playbackViewModel = try #require(app.playback.playbackViewModel)
        let player = try #require(app.playback.player)
        app.activePlaybackSource = .library(videoPath: episode.path)
        playbackViewModel.player(player, didUpdateTimePosition: 42.5)
        playbackViewModel.player(player, didUpdateDuration: 100)
        await Task.yield()

        app.saveCurrentLibraryPlaybackHistory()
        app.activePlaybackSource = .search
        app.saveCurrentLibraryPlaybackHistoryForPlaybackClose()
        await app.library.testRecentWatchingTask?.value

        #expect(app.pendingLibraryPlaybackHistoryPresentationVideoPaths.isEmpty)
        #expect(app.library.testRecentWatchingItems.first?.positionMilliseconds == 42_500)
    }
}

@MainActor
@Test
func presentingPlaybackCommandPanelPublishesPendingLibraryProgress() async throws {
    try await withTemporaryRecentPlaybackApp { app, database in
        let root = URL(fileURLWithPath: "/Media")
        let episode = root.appendingPathComponent("Show/Episode 1.mkv")
        try indexRecentPlaybackVideos([episode], in: database)
        try app.library.libraryDatabase!.refreshPresentationAfterIndexedContentChange()
        try app.library.libraryDatabase!.upsertLibraryPlaybackHistory(
            videoFile: episode,
            positionMilliseconds: 10_000,
            duration: 100
        )
        app.indexing.selectedFolders = [root]
        app.library.refreshRecentWatching()
        app.library.refreshTestRecentWatching()
        await app.library.recentWatchingTask?.value
        await app.library.testRecentWatchingTask?.value
        #expect(app.library.recentWatchingItems.first?.positionMilliseconds == 10_000)
        #expect(app.library.testRecentWatchingItems.first?.positionMilliseconds == 10_000)

        let video = try #require(
            try app.library.libraryDatabase!.libraryVideos(under: [root]).first
        )
        app.library.selectedLibraryVideo = video
        app.playback.isPlaybackSurfaceExpanded = true
        app.playback.ensurePlayerInitialized()
        let playbackViewModel = try #require(app.playback.playbackViewModel)
        let player = try #require(app.playback.player)
        app.activePlaybackSource = .library(videoPath: episode.path)
        playbackViewModel.player(player, didUpdateDuration: 100)
        playbackViewModel.player(player, didUpdateTimePosition: 42.5)
        await Task.yield()
        app.saveCurrentLibraryPlaybackHistory()

        #expect(app.presentPlaybackCommandPanel())
        let history = try #require(
            try app.library.libraryDatabase!.libraryPlaybackHistory(forVideoFile: episode)
        )
        #expect(app.pendingLibraryPlaybackHistoryPresentationVideoPaths.isEmpty)
        #expect(history.positionMilliseconds == 42_500)
        #expect(app.library.libraryResumePositionMilliseconds(for: video) == 42_500)

        await app.library.recentWatchingTask?.value
        await app.library.testRecentWatchingTask?.value
        #expect(
            app.library.recentWatchingItems.first?.positionMilliseconds
                == 42_500
        )
        #expect(
            app.library.testRecentWatchingItems.first?.positionMilliseconds
                == 42_500
        )
    }
}

@MainActor
@Test
func synchronousPlaybackHistorySaveDrainsPendingWriteAfterSourceChange() async throws {
    try await withTemporaryRecentPlaybackApp { app, database in
        let root = URL(fileURLWithPath: "/Media")
        let episode = root.appendingPathComponent("Show/Episode 1.mkv")
        try indexRecentPlaybackVideos([episode], in: database)
        try app.library.libraryDatabase!.refreshPresentationAfterIndexedContentChange()
        try app.library.libraryDatabase!.upsertLibraryPlaybackHistory(
            videoFile: episode,
            positionMilliseconds: 10_000,
            duration: 100
        )

        app.playback.ensurePlayerInitialized()
        let playbackViewModel = try #require(app.playback.playbackViewModel)
        let player = try #require(app.playback.player)
        app.activePlaybackSource = .library(videoPath: episode.path)
        playbackViewModel.player(player, didUpdateDuration: 100)
        playbackViewModel.player(player, didUpdateTimePosition: 42.5)
        await Task.yield()

        let releaseWriter = DispatchSemaphore(value: 0)
        app.library.libraryPlaybackHistoryWriter.queue.async {
            releaseWriter.wait()
        }
        app.saveCurrentLibraryPlaybackHistory()
        app.activePlaybackSource = .search
        let revisionBeforeSave = app.library.libraryPlaybackHistoryRevision
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) {
            releaseWriter.signal()
        }

        app.saveCurrentLibraryPlaybackHistorySynchronously()

        let history = try #require(
            try app.library.libraryDatabase!.libraryPlaybackHistory(forVideoFile: episode)
        )
        #expect(history.positionMilliseconds == 42_500)
        #expect(
            app.pendingLibraryPlaybackHistoryPresentationVideoPaths
                == Set([episode.path])
        )
        #expect(app.library.libraryPlaybackHistoryRevision == revisionBeforeSave)
    }
}

@MainActor
@Test
func markingWatchStateWhileInRecentPanelModeRefreshesImmediately() async throws {
    try await withTemporaryRecentPlaybackApp { app, database in
        let root = URL(fileURLWithPath: "/Media")
        let episode = root.appendingPathComponent("Show/Episode 1.mkv")
        try indexRecentPlaybackVideos([episode], in: database)
        try app.library.libraryDatabase!.refreshPresentationAfterIndexedContentChange()
        try app.library.libraryDatabase!.upsertLibraryPlaybackHistory(
            videoFile: episode,
            positionMilliseconds: 10_000,
            duration: 100
        )
        app.indexing.selectedFolders = [root]
        app.library.refreshTestRecentWatching()
        await app.library.testRecentWatchingTask?.value
        #expect(app.library.testRecentWatchingItems.first?.watchState == .watching)

        app.activateWorkbenchPanelMode(.recentWatching)
        let video = try #require(
            try app.library.libraryDatabase!.libraryVideos(under: [root]).first
        )

        // 1. Mark as finished (watched)
        app.library.testRecentWatchingTask = nil
        app.library.markLibraryVideo(video, as: .finished)

        for _ in 0..<30 {
            if let task = app.library.testRecentWatchingTask {
                await task.value
                break
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        #expect(!app.library.recentNeedsReloadAfterIndexedMutation)
        #expect(app.library.testRecentWatchingItems.first?.watchState == .finished)

        // 2. Mark as unwatched
        app.library.testRecentWatchingTask = nil
        app.library.markLibraryVideo(video, as: .unwatched)

        for _ in 0..<30 {
            if let task = app.library.testRecentWatchingTask {
                await task.value
                break
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        #expect(!app.library.recentNeedsReloadAfterIndexedMutation)
        #expect(app.library.testRecentWatchingItems.first?.watchState == .unwatched)
    }
}

@MainActor
@Test
func markingNeverPlayedVideoWatchStateUpdatesNeverPlayedCardAndKeepsNoHistory() async throws {
    try await withTemporaryRecentPlaybackApp { app, database in
        let libraryDatabase = try #require(app.library.libraryDatabase)
        let root = URL(fileURLWithPath: "/Media")
        let episode1 = root.appendingPathComponent("Show/Episode 1.mkv")
        let episode2 = root.appendingPathComponent("Show/Episode 2.mkv")
        try indexRecentPlaybackVideos([episode1, episode2], in: database)
        try libraryDatabase.refreshPresentationAfterIndexedContentChange()
        app.indexing.selectedFolders = [root]

        app.library.refreshRecentWatching()
        app.library.refreshTestRecentWatching()
        await app.library.recentWatchingTask?.value
        await app.library.testRecentWatchingTask?.value

        let folderPath = episode1.deletingLastPathComponent().path
        _ = try #require(
            await app.library.completeLibraryFolderDetailFromStore(folderPath: folderPath)
        )
        #expect(app.library.recentWatchingItems.isEmpty)
        #expect(app.library.testRecentWatchingItems.count == 1)
        #expect(app.library.testRecentWatchingItems.first?.videoPath == episode1.path)
        #expect(app.library.testRecentWatchingItems.first?.updatedAt.isEmpty == true)
        #expect(app.library.testRecentWatchingItems.first?.watchState == .unwatched)

        app.activateWorkbenchPanelMode(.recentWatching)
        let video1 = try #require(
            try libraryDatabase.libraryVideos(under: [root]).first { $0.videoPath == episode1.path }
        )

        for targetState in [LibraryWatchState.finished, .watching, .unwatched, .finished] {
            let revisionBefore = app.library.libraryPlaybackHistoryRevision
            app.library.markLibraryVideo(video1, as: targetState)
            for _ in 0..<200 {
                if app.library.libraryPlaybackHistoryRevision == revisionBefore + 1 {
                    break
                }
                try await Task.sleep(nanoseconds: 5_000_000)
            }

            #expect(app.library.libraryPlaybackHistoryRevision == revisionBefore + 1)
            #expect(!app.library.recentNeedsReloadAfterIndexedMutation)
            #expect(app.library.recentWatchingItems.isEmpty)
            let recentItem = try #require(app.library.testRecentWatchingItems.first)
            #expect(recentItem.videoPath == episode1.path)
            #expect(recentItem.watchState == targetState)
            #expect(recentItem.positionMilliseconds == 0)
            #expect(recentItem.updatedAt.isEmpty)
            #expect(RecentTimeSection.classify(timestamp: recentItem.updatedAt) == .neverPlayed)
            #expect(!recentItem.hasPlaybackHistory)
            #expect(
                app.library.completeLibraryFolderDetailsByPath[folderPath]?.videos.first?.watchState
                    == targetState
            )
            #expect(try libraryDatabase.libraryPlaybackHistory(forVideoFile: episode1) == nil)
        }

        // Playing a never-played video already marked finished creates history while preserving finished.
        app.recordRecentLibraryWatching(for: video1)
        await app.library.recentWatchingTask?.value
        await app.library.testRecentWatchingTask?.value

        #expect(app.library.recentWatchingItems.first?.videoPath == episode1.path)
        #expect(app.library.recentWatchingItems.first?.watchState == .finished)
        #expect(app.library.testRecentWatchingItems.first?.videoPath == episode1.path)
        #expect(app.library.testRecentWatchingItems.first?.watchState == .finished)
        #expect(app.library.testRecentWatchingItems.first?.updatedAt.isEmpty == false)
        #expect(try libraryDatabase.libraryPlaybackHistory(forVideoFile: episode1) != nil)
    }
}

@MainActor
@Test
func startingPlaybackWhileInRecentPanelModeRefreshesWithoutDeferral() async throws {
    try await withTemporaryRecentPlaybackApp { app, database in
        let root = URL(fileURLWithPath: "/Media")
        let episode1 = root.appendingPathComponent("Show/Episode 1.mkv")
        let episode2 = root.appendingPathComponent("Show/Episode 2.mkv")
        try indexRecentPlaybackVideos([episode1, episode2], in: database)
        try app.library.libraryDatabase!.refreshPresentationAfterIndexedContentChange()
        try app.library.libraryDatabase!.upsertLibraryPlaybackHistory(
            videoFile: episode1,
            positionMilliseconds: 10_000,
            duration: 100
        )
        app.indexing.selectedFolders = [root]
        app.library.refreshTestRecentWatching()
        await app.library.testRecentWatchingTask?.value
        #expect(app.library.testRecentWatchingItems.count == 1)
        #expect(app.library.testRecentWatchingItems.first?.videoPath == episode1.path)

        app.activateWorkbenchPanelMode(.recentWatching)
        let video2 = try #require(
            try app.library.libraryDatabase!.libraryVideos(under: [root]).first { $0.videoPath == episode2.path }
        )
        app.recordRecentLibraryWatching(for: video2)
        await app.library.testRecentWatchingTask?.value

        #expect(!app.library.recentNeedsReloadAfterIndexedMutation)
        #expect(app.library.testRecentWatchingItems.first?.videoPath == episode2.path)
    }
}

@MainActor
@Test
func commandPanelRecentVideosRefreshesWhenStatusAlreadyCompleted() async throws {
    try await withTemporaryRecentPlaybackApp { app, database in
        let root = URL(fileURLWithPath: "/Media")
        let episode1 = root.appendingPathComponent("Show/Episode 1.mkv")
        let episode2 = root.appendingPathComponent("Show/Episode 2.mkv")
        try indexRecentPlaybackVideos([episode1, episode2], in: database)
        try app.library.libraryDatabase!.refreshPresentationAfterIndexedContentChange()
        try app.library.libraryDatabase!.upsertLibraryPlaybackHistory(
            videoFile: episode1,
            positionMilliseconds: 10_000,
            duration: 100
        )
        app.indexing.selectedFolders = [root]
        app.library.refreshTestRecentWatching()
        await app.library.testRecentWatchingTask?.value
        #expect(app.library.testRecentWatchingStatus == .completed)
        #expect(app.library.testRecentWatchingItems.count == 1)

        let video1 = try #require(
            try app.library.libraryDatabase!.libraryVideos(under: [root]).first { $0.videoPath == episode1.path }
        )
        app.library.selectedLibraryVideo = video1
        app.playback.isPlaybackSurfaceExpanded = true

        // Simulate switching to episode 2 in database
        try app.library.libraryDatabase!.upsertLibraryPlaybackHistory(
            videoFile: episode2,
            positionMilliseconds: 20_000,
            duration: 100
        )

        // Open command panel and navigate to recentVideos page
        #expect(app.presentPlaybackCommandPanel())
        #expect(app.presentPlaybackCommandPanelPage(.recentVideos))
        await app.library.testRecentWatchingTask?.value

        #expect(app.library.commandPanelRecentVideos(heldPage: app.playback.commandPanelHeldPage).first?.videoPath == episode2.path)
    }
}

@MainActor
@Test
func recordingLibraryPlaybackStartWhilePlaybackVisibleDefersPresentationRefreshUntilFlush() async throws {
    try await withTemporaryRecentPlaybackApp { app, database in
        let root = URL(fileURLWithPath: "/Media")
        let episode = root.appendingPathComponent("Show/Episode 1.mkv")
        try indexRecentPlaybackVideos([episode], in: database)
        try app.library.libraryDatabase!.refreshPresentationAfterIndexedContentChange()
        app.indexing.selectedFolders = [root]
        app.library.refreshRecentWatching()
        await app.library.recentWatchingTask?.value
        app.library.recentWatchingTask = nil
        #expect(app.library.recentWatchingItems.isEmpty)

        let video = try #require(
            try app.library.libraryDatabase!.libraryVideos(under: [root]).first
        )
        app.library.selectedLibraryVideo = video
        app.playback.isPlaybackSurfaceExpanded = true

        app.recordRecentLibraryWatching(
            for: video,
            existingHistory: nil,
            refreshPresentation: !app.isPlaybackPageVisible
        )
        #expect(app.library.recentWatchingTask == nil)
        #expect(app.library.recentWatchingItems.isEmpty)

        app.flushPendingLibraryPlaybackHistoryPresentations()
        await app.library.recentWatchingTask?.value

        #expect(app.library.recentWatchingItems.first?.videoPath == episode.path)
    }
}

private func indexRecentPlaybackVideos(
    _ videoFiles: [URL],
    in database: IndexingDatabase
) throws {
    for (index, videoFile) in videoFiles.enumerated() {
        let subtitleFile = videoFile
            .deletingPathExtension()
            .appendingPathExtension("srt")
        try database.replaceEntries(
            subtitleFile: subtitleFile,
            videoFile: videoFile,
            entries: [
                SubtitleEntry(
                    sequenceNumber: index + 1,
                    startTimecode: "00:00:01,000",
                    endTimecode: "00:00:02,000",
                    startMilliseconds: 1_000,
                    endMilliseconds: 2_000,
                    text: "recent playback \(index + 1)"
                )
            ]
        )
    }
}

@MainActor
private func withTemporaryRecentPlaybackApp(
    _ body: @MainActor (AppCoordinator, IndexingDatabase) async throws -> Void
) async throws {
    let suiteName = "CueSeekerRecentPlaybackTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let databaseURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerRecentPlaybackTests-\(UUID().uuidString)")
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
