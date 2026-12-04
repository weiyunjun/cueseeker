import Foundation
import Testing
@testable import CueSeekerCore

@Test
func recentLibraryWatchingRejectsPreCancelledTasks() async throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)

    let recentTask = Task.detached { () throws -> [RecentLibraryWatchingPresentation] in
        let database = try IndexingDatabase(path: databaseURL)
        withUnsafeCurrentTask { task in
            task?.cancel()
        }
        return try LibraryDatabase(path: database.path).recentLibraryWatching(
            under: [URL(fileURLWithPath: "/Media")],
            limit: Int.max
        )
    }
    do {
        _ = try await recentTask.value
        Issue.record("Expected cancelled Recent query to stop")
    } catch is CancellationError {
        // Expected.
    }
}

@Test
func completeLibraryReadersRejectPreCancelledTasks() async throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)

    let summariesTask = Task.detached {
        () throws -> [CompleteLibraryFolderSummaryPresentation] in
        let database = try IndexingDatabase(path: databaseURL)
        withUnsafeCurrentTask { task in
            task?.cancel()
        }
        return try LibraryDatabase(path: database.path).completeLibraryFolderSummaries(
            under: [URL(fileURLWithPath: "/Media")]
        )
    }
    do {
        _ = try await summariesTask.value
        Issue.record("Expected cancelled Library summary query to stop")
    } catch is CancellationError {
        // Expected.
    }

    let detailTask = Task.detached {
        () throws -> CompleteLibraryFolderDetailPresentation? in
        let database = try IndexingDatabase(path: databaseURL)
        withUnsafeCurrentTask { task in
            task?.cancel()
        }
        return try LibraryDatabase(path: database.path).completeLibraryFolderDetail(
            folderPath: "/Media/Show"
        )
    }
    do {
        _ = try await detailTask.value
        Issue.record("Expected cancelled Library detail query to stop")
    } catch is CancellationError {
        // Expected.
    }
}

@Test
func libraryVideosDeduplicateSortNaturallyAndExposeDuration() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let database = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)

    let show2Episode2Video = URL(fileURLWithPath: "/Media/Show 2/Episode 2.mkv")
    let show2Episode11Video = URL(fileURLWithPath: "/Media/Show 2/Episode 11.mkv")
    let show11Episode1Video = URL(fileURLWithPath: "/Media/Show 11/Episode 1.mkv")

    try database.replaceEntries(
        subtitleFile: URL(fileURLWithPath: "/Media/Show 2/Episode 2.en.srt"),
        videoFile: show2Episode2Video,
        entries: [databaseTestEntry(text: "Shared duplicate English subtitle")]
    )
    try database.replaceEntries(
        subtitleFile: URL(fileURLWithPath: "/Media/Show 2/Episode 2.ja.srt"),
        videoFile: show2Episode2Video,
        entries: [databaseTestEntry(text: "Shared duplicate Japanese subtitle")]
    )
    try database.replaceEntries(
        subtitleFile: URL(fileURLWithPath: "/Media/Show 2/Episode 11.srt"),
        videoFile: show2Episode11Video,
        entries: [databaseTestEntry(text: "Shared later episode")]
    )
    try database.replaceEntries(
        subtitleFile: URL(fileURLWithPath: "/Media/Show 11/Episode 1.srt"),
        videoFile: show11Episode1Video,
        entries: [databaseTestEntry(text: "Shared other folder")]
    )

    try LibraryDatabase(path: databaseURL).updateVideoMetadata(
        videoFile: show2Episode2Video,
        duration: 125.4,
        videoWidth: nil,
        videoHeight: nil,
        frameRate: nil,
        videoCodec: nil,
        audioTracks: []
    )

    let videos = try LibraryDatabase(path: databaseURL).libraryVideos(under: [URL(fileURLWithPath: "/Media")])

    #expect(videos.map(\.videoPath) == [
        show2Episode2Video.path,
        show2Episode11Video.path,
        show11Episode1Video.path
    ])
    #expect(videos[0].duration == 125.4)
    #expect(videos[0].subtitlePath == "/Media/Show 2/Episode 2.en.srt")
}

@Test
func libraryCoverEligibleVideosFollowSubtitleMatchesAndLibraryOrder() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let database = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)

    let episode2Video = URL(fileURLWithPath: "/Media/Show 2/Episode 2.mkv")
    let episode11Video = URL(fileURLWithPath: "/Media/Show 2/Episode 11.mkv")
    let otherFolderVideo = URL(fileURLWithPath: "/Media/Show 11/Episode 1.mkv")

    try database.replaceEntries(
        subtitleFile: URL(fileURLWithPath: "/Media/Show 2/Episode 2.ja.srt"),
        videoFile: episode2Video,
        entries: [databaseTestEntry(text: "Japanese subtitle")]
    )
    try database.replaceEntries(
        subtitleFile: URL(fileURLWithPath: "/Media/Show 2/Episode 2.en.srt"),
        videoFile: episode2Video,
        entries: [databaseTestEntry(text: "English subtitle")]
    )
    try database.replaceEntries(
        subtitleFile: URL(fileURLWithPath: "/Media/Show 2/Episode 11.srt"),
        videoFile: episode11Video,
        entries: [databaseTestEntry(text: "Later episode")]
    )
    try database.replaceEntries(
        subtitleFile: URL(fileURLWithPath: "/Media/Show 11/Episode 1.srt"),
        videoFile: otherFolderVideo,
        entries: [databaseTestEntry(text: "Other folder episode")]
    )
    try LibraryDatabase(path: databaseURL).updateVideoMetadata(
        videoFile: episode2Video,
        duration: 125.4,
        videoWidth: nil,
        videoHeight: nil,
        frameRate: nil,
        videoCodec: nil,
        audioTracks: []
    )

    let coverDatabase = try LibraryCoverDatabase(path: databaseURL)
    let videos = try coverDatabase.libraryCoverEligibleVideos(
        under: [URL(fileURLWithPath: "/Media")]
    )
    let selectedVideos = try coverDatabase.libraryCoverEligibleVideos(
        videoPaths: [episode11Video.path]
    )
    let selectedFolderVideos = try coverDatabase
        .libraryCoverEligibleVideos(
            inFolderPaths: ["/Media/Show 2"]
        )

    #expect(videos.map(\.videoPath) == [
        episode2Video.path,
        episode11Video.path,
        otherFolderVideo.path
    ])
    #expect(videos[0].duration == 125.4)
    #expect(videos[0].subtitlePath == "/Media/Show 2/Episode 2.en.srt")
    #expect(videos[0].folderPath == "/Media/Show 2")
    #expect(selectedVideos.map(\.videoPath) == [episode11Video.path])
    #expect(selectedFolderVideos.map(\.videoPath) == [
        episode2Video.path,
        episode11Video.path
    ])
}

@Test
func libraryCoverRecordsStoreVideoSnapshotAndFolderReference() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let database = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)

    let videoURL = URL(fileURLWithPath: "/Media/Show/Episode 1.mkv")
    try database.replaceEntries(
        subtitleFile: URL(fileURLWithPath: "/Media/Show/Episode 1.srt"),
        videoFile: videoURL,
        entries: [databaseTestEntry(text: "Cover candidate")]
    )
    try LibraryDatabase(path: databaseURL).updateVideoMetadata(
        videoFile: videoURL,
        duration: 1440.25,
        videoWidth: nil,
        videoHeight: nil,
        frameRate: nil,
        videoCodec: nil,
        audioTracks: []
    )

    let videos = try LibraryCoverDatabase(path: databaseURL).libraryCoverEligibleVideos(under: [URL(fileURLWithPath: "/Media")])
    let video = try #require(videos.first)
    try LibraryCoverDatabase(path: databaseURL).upsertLibraryVideoCover(
        videoFileID: video.videoFileID,
        masterCoverPath: "/Library/Application Support/CueSeeker/Covers/Videos/example.jpg",
        displayCoverPath: "/Library/Application Support/CueSeeker/Covers/Display/v1/example.jpg",
        displayProfileVersion: 1,
        sourceTimeMilliseconds: 432_000,
        score: 82.5,
        algorithmVersion: 1,
        generatedFileSize: video.fileSize,
        generatedDuration: video.duration,
        status: .generated,
        errorMessage: nil
    )
    let storedCover = try LibraryCoverDatabase(path: databaseURL).libraryVideoCover(forVideoFileID: video.videoFileID)
    let cover = try #require(storedCover)
    let selectedDisplayCandidates = try LibraryCoverDatabase(
        path: databaseURL
    ).libraryCoverDisplayCandidates(videoPaths: [videoURL.path])
    #expect(cover.masterCoverPath == "/Library/Application Support/CueSeeker/Covers/Videos/example.jpg")
    #expect(cover.displayCoverPath == "/Library/Application Support/CueSeeker/Covers/Display/v1/example.jpg")
    #expect(cover.displayProfileVersion == 1)
    #expect(cover.sourceTimeMilliseconds == 432_000)
    #expect(cover.score == 82.5)
    #expect(cover.algorithmVersion == 1)
    #expect(cover.generatedFileSize == video.fileSize)
    #expect(cover.generatedDuration == 1440.25)
    #expect(cover.status == .generated)
    #expect(cover.errorMessage == nil)
    #expect(cover.generatedAt.contains("."))
    #expect(selectedDisplayCandidates.map(\.videoPath) == [videoURL.path])

    try LibraryCoverDatabase(path: databaseURL).upsertLibraryFolderCover(
        folderPath: video.folderPath,
        masterCoverPath: cover.masterCoverPath,
        sourceVideoFileID: video.videoFileID
    )

    let folderCoverStatement = try database.database.prepare(
        "SELECT folder_path, cover_path, source_video_file_id FROM folder_covers WHERE folder_path = ?;"
    )
    try folderCoverStatement.bind(video.folderPath, at: 1)
    #expect(try folderCoverStatement.step())
    #expect(folderCoverStatement.stringColumn(0) == "/Media/Show")
    #expect(folderCoverStatement.stringColumn(1) == cover.masterCoverPath)
    #expect(folderCoverStatement.int64Column(2) == video.videoFileID)

    try LibraryCoverDatabase(path: databaseURL).updateLibraryVideoDisplayCover(
        videoFileID: video.videoFileID,
        displayCoverPath: nil,
        displayProfileVersion: nil
    )
    let clearedDisplayCover = try #require(
        try LibraryCoverDatabase(path: databaseURL).libraryVideoCover(forVideoFileID: video.videoFileID)
    )
    #expect(clearedDisplayCover.masterCoverPath == cover.masterCoverPath)
    #expect(clearedDisplayCover.displayCoverPath == nil)
    #expect(clearedDisplayCover.displayProfileVersion == nil)
}

@Test
func userLibraryCoversOverrideIndexCoversWithoutMutatingThem() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let database = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)

    let root = URL(fileURLWithPath: "/Media")
    let folderPath = "/Media/Show"
    let videoFile = URL(fileURLWithPath: "/Media/Show/Episode 1.mkv")
    try database.replaceEntries(
        subtitleFile: URL(fileURLWithPath: "/Media/Show/Episode 1.srt"),
        videoFile: videoFile,
        entries: [databaseTestEntry(text: "Cover precedence")]
    )
    try LibraryDatabase(path: database.path).refreshPresentationAfterIndexedContentChange()
    try LibraryDatabase(path: databaseURL).upsertLibraryPlaybackHistory(
        videoFile: videoFile,
        positionMilliseconds: 10_000,
        duration: 100
    )

    let candidate = try #require(
        try LibraryCoverDatabase(path: databaseURL).libraryCoverEligibleVideos(under: [root]).first
    )
    try LibraryCoverDatabase(path: databaseURL).upsertLibraryVideoCover(
        videoFileID: candidate.videoFileID,
        masterCoverPath: "/Covers/Videos/index-master.jpg",
        displayCoverPath: "/Covers/Display/v1/index-display.jpg",
        displayProfileVersion: LibraryCoverDisplayProfileVersion.current,
        sourceTimeMilliseconds: 1_000,
        score: 80,
        algorithmVersion: 1,
        generatedFileSize: candidate.fileSize,
        generatedDuration: candidate.duration,
        status: .generated,
        errorMessage: nil
    )
    try LibraryCoverDatabase(path: databaseURL).upsertLibraryFolderCover(
        folderPath: folderPath,
        masterCoverPath: "/Covers/Videos/index-master.jpg",
        sourceVideoFileID: candidate.videoFileID
    )

    try LibraryCoverDatabase(path: databaseURL).upsertLibraryUserVideoCover(
        forVideoFile: videoFile,
        displayCoverPath: "/Covers/User/Display/v1/user-video.jpg"
    )
    try LibraryCoverDatabase(path: databaseURL).upsertLibraryUserFolderCover(
        folderPath: folderPath,
        displayCoverPath: "/Covers/User/Display/v1/user-folder.jpg"
    )

    let userVideoCover = try #require(
        try LibraryCoverDatabase(path: databaseURL).libraryUserVideoCover(forVideoFile: videoFile)
    )
    let userFolderCover = try #require(
        try LibraryCoverDatabase(path: databaseURL).libraryUserFolderCover(folderPath: folderPath)
    )
    #expect(userVideoCover.displayCoverPath == "/Covers/User/Display/v1/user-video.jpg")
    #expect(userFolderCover.displayCoverPath == "/Covers/User/Display/v1/user-folder.jpg")

    let recent = try #require(
        try LibraryDatabase(path: database.path).recentLibraryWatching(under: [root]).first
    )
    #expect(recent.coverPath == userVideoCover.displayCoverPath)
    #expect(recent.coverRevision == userVideoCover.revision)

    let summary = try #require(
        try LibraryDatabase(path: database.path).completeLibraryFolderSummaries(under: [root]).first
    )
    #expect(summary.coverPath == userFolderCover.displayCoverPath)
    #expect(summary.coverRevision == userFolderCover.revision)

    let detail = try #require(
        try LibraryDatabase(path: database.path).completeLibraryFolderDetail(folderPath: folderPath)
    )
    #expect(detail.videos.first?.coverPath == userVideoCover.displayCoverPath)
    #expect(detail.videos.first?.coverRevision == userVideoCover.revision)

    try LibraryCoverDatabase(path: databaseURL).upsertLibraryVideoCover(
        videoFileID: candidate.videoFileID,
        masterCoverPath: "/Covers/Videos/reindexed-master.jpg",
        displayCoverPath: "/Covers/Display/v1/reindexed-display.jpg",
        displayProfileVersion: LibraryCoverDisplayProfileVersion.current,
        sourceTimeMilliseconds: 2_000,
        score: 90,
        algorithmVersion: 2,
        generatedFileSize: candidate.fileSize,
        generatedDuration: candidate.duration,
        status: .generated,
        errorMessage: nil
    )

    let reindexedCover = try #require(
        try LibraryCoverDatabase(path: databaseURL).libraryVideoCover(forVideoFileID: candidate.videoFileID)
    )
    #expect(reindexedCover.displayCoverPath == "/Covers/Display/v1/reindexed-display.jpg")
    #expect(
        try LibraryDatabase(path: database.path).recentLibraryWatching(under: [root]).first?.coverPath
            == userVideoCover.displayCoverPath
    )

    try LibraryCoverDatabase(path: databaseURL).upsertLibraryUserVideoCover(
        forVideoFile: videoFile,
        displayCoverPath: "/Covers/User/Display/v1/replacement-video.jpg"
    )
    try LibraryCoverDatabase(path: databaseURL).upsertLibraryUserFolderCover(
        folderPath: folderPath,
        displayCoverPath: "/Covers/User/Display/v1/replacement-folder.jpg"
    )
    #expect(
        try LibraryCoverDatabase(path: databaseURL).libraryUserVideoCover(forVideoFile: videoFile)?.displayCoverPath
            == "/Covers/User/Display/v1/replacement-video.jpg"
    )
    #expect(
        try LibraryCoverDatabase(path: databaseURL).libraryUserFolderCover(folderPath: folderPath)?.displayCoverPath
            == "/Covers/User/Display/v1/replacement-folder.jpg"
    )
}

@Test
func libraryPresentationSnapshotStoresReadyDisplayRows() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let database = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)

    let episode2Video = URL(fileURLWithPath: "/Media/Show 2/Episode 2.mkv")
    let episode11Video = URL(fileURLWithPath: "/Media/Show 2/Episode 11.mkv")

    try database.replaceEntries(
        subtitleFile: URL(fileURLWithPath: "/Media/Show 2/Episode 2.ja.srt"),
        videoFile: episode2Video,
        entries: [databaseTestEntry(text: "Japanese subtitle")]
    )
    try database.replaceEntries(
        subtitleFile: URL(fileURLWithPath: "/Media/Show 2/Episode 2.en.srt"),
        videoFile: episode2Video,
        entries: [databaseTestEntry(text: "English subtitle")]
    )
    try database.replaceEntries(
        subtitleFile: URL(fileURLWithPath: "/Media/Show 2/Episode 11.srt"),
        videoFile: episode11Video,
        entries: [databaseTestEntry(text: "Later episode")]
    )
    try LibraryDatabase(path: databaseURL).updateVideoMetadata(
        videoFile: episode2Video,
        duration: 125.4,
        videoWidth: nil,
        videoHeight: nil,
        frameRate: nil,
        videoCodec: nil,
        audioTracks: []
    )

    #expect(
        try LibraryDatabase(path: database.path)
            .libraryPresentation(under: [URL(fileURLWithPath: "/Media")])
            .isEmpty
    )

    try LibraryDatabase(path: database.path).refreshPresentationAfterIndexedContentChange()
    let groups = try LibraryDatabase(path: database.path)
        .libraryPresentation(under: [URL(fileURLWithPath: "/Media")])

    #expect(groups.count == 1)
    let group = try #require(groups.first)
    #expect(group.folderTitle == "Show 2")
    #expect(group.videos.map(\.videoPath) == [
        episode2Video.path,
        episode11Video.path
    ])
    #expect(group.videos.map(\.displayTitle) == [
        "Show 2 - 01",
        "Show 2 - 02"
    ])
    #expect(group.videos.allSatisfy { $0.videoFileID > 0 && $0.subtitleFileID > 0 })
    #expect(group.videos[0].fileExtension == "mkv")
    #expect(group.videos[0].duration == 125.4)
    #expect(group.videos[0].subtitlePath == "/Media/Show 2/Episode 2.en.srt")
}

@Test
func libraryPlaybackHistoryPersistsResumePositionByVideo() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)

    let videoFile = URL(fileURLWithPath: "/Media/Show/Episode 1.mkv")
    try LibraryDatabase(path: databaseURL).upsertLibraryPlaybackHistory(
        videoFile: videoFile,
        positionMilliseconds: 91_250,
        duration: 1_800.5
    )

    let initialHistory = try #require(try LibraryDatabase(path: databaseURL).libraryPlaybackHistory(forVideoFile: videoFile))
    #expect(initialHistory.videoPath == videoFile.path)
    #expect(initialHistory.positionMilliseconds == 91_250)
    #expect(initialHistory.duration == 1_800.5)
    #expect(initialHistory.startedAt != nil)
    #expect(initialHistory.completedAt == nil)

    try LibraryDatabase(path: databaseURL).upsertLibraryPlaybackHistory(
        videoFile: videoFile,
        positionMilliseconds: 0,
        duration: nil
    )

    let updatedHistory = try #require(try LibraryDatabase(path: databaseURL).libraryPlaybackHistory(forVideoFile: videoFile))
    #expect(updatedHistory.positionMilliseconds == 0)
    #expect(updatedHistory.duration == nil)
    #expect(updatedHistory.startedAt == initialHistory.startedAt)
    #expect(updatedHistory.completedAt == nil)
    #expect(LibraryWatchState(
        positionMilliseconds: updatedHistory.positionMilliseconds,
        duration: updatedHistory.duration,
        startedAt: updatedHistory.startedAt,
        completedAt: updatedHistory.completedAt
    ) == .watching)
}

@Test
func libraryPlaybackHistoryKeepsFinishedStateAfterSeekingBack() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)

    let videoFile = URL(fileURLWithPath: "/Media/Show/Episode 1.mkv")
    try LibraryDatabase(path: databaseURL).upsertLibraryPlaybackHistory(
        videoFile: videoFile,
        positionMilliseconds: 960_000,
        duration: 1_000.0,
        markCompleted: true
    )

    let finishedHistory = try #require(try LibraryDatabase(path: databaseURL).libraryPlaybackHistory(forVideoFile: videoFile))
    #expect(finishedHistory.completedAt != nil)
    #expect(LibraryWatchState(
        positionMilliseconds: finishedHistory.positionMilliseconds,
        duration: finishedHistory.duration,
        startedAt: finishedHistory.startedAt,
        completedAt: finishedHistory.completedAt
    ) == .finished)

    try LibraryDatabase(path: databaseURL).upsertLibraryPlaybackHistory(
        videoFile: videoFile,
        positionMilliseconds: 0,
        duration: 1_000.0
    )

    let rewoundHistory = try #require(try LibraryDatabase(path: databaseURL).libraryPlaybackHistory(forVideoFile: videoFile))
    #expect(rewoundHistory.positionMilliseconds == 0)
    #expect(rewoundHistory.startedAt == finishedHistory.startedAt)
    #expect(rewoundHistory.completedAt == finishedHistory.completedAt)
    #expect(LibraryWatchState(
        positionMilliseconds: rewoundHistory.positionMilliseconds,
        duration: rewoundHistory.duration,
        startedAt: rewoundHistory.startedAt,
        completedAt: rewoundHistory.completedAt
    ) == .finished)
}

@Test
func setLibraryWatchStatePreservesPlaybackProgressAndRecentHistory() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let database = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)

    let root = URL(fileURLWithPath: "/Media")
    let videoFile = URL(fileURLWithPath: "/Media/Show/Episode 1.mkv")
    try database.replaceEntries(
        subtitleFile: videoFile.deletingPathExtension().appendingPathExtension("srt"),
        videoFile: videoFile,
        entries: [databaseTestEntry(text: "episode one")]
    )
    try LibraryDatabase(path: database.path).refreshPresentationAfterIndexedContentChange()

    let playedAt = Date(timeIntervalSince1970: 1_800_000_000)
    try LibraryDatabase(path: databaseURL).upsertLibraryPlaybackHistory(
        videoFile: videoFile,
        positionMilliseconds: 42_500,
        duration: 100.0,
        updatedAt: playedAt
    )

    let initialHistory = try #require(try LibraryDatabase(path: databaseURL).libraryPlaybackHistory(forVideoFile: videoFile))
    #expect(initialHistory.positionMilliseconds == 42_500)
    #expect(initialHistory.updatedAt == "2027-01-15T08:00:00.000Z")

    try LibraryDatabase(path: databaseURL).setLibraryWatchState(
        videoFile: videoFile,
        duration: 100.0,
        state: .finished
    )

    let finishedHistory = try #require(try LibraryDatabase(path: databaseURL).libraryPlaybackHistory(forVideoFile: videoFile))
    #expect(finishedHistory.positionMilliseconds == 42_500)
    #expect(finishedHistory.updatedAt == initialHistory.updatedAt)
    #expect(finishedHistory.completedAt != nil)
    #expect(LibraryWatchState(
        positionMilliseconds: finishedHistory.positionMilliseconds,
        duration: finishedHistory.duration,
        startedAt: finishedHistory.startedAt,
        completedAt: finishedHistory.completedAt
    ) == .finished)
    let finishedRecent = try #require(
        try LibraryDatabase(path: database.path).recentLibraryWatching(under: [root], limit: 5).first
    )
    #expect(finishedRecent.videoPath == videoFile.path)
    #expect(finishedRecent.positionMilliseconds == 42_500)
    #expect(finishedRecent.watchState == .finished)

    try LibraryDatabase(path: databaseURL).setLibraryWatchState(
        videoFile: videoFile,
        duration: 100.0,
        state: .unwatched
    )

    let unwatchedHistory = try #require(try LibraryDatabase(path: databaseURL).libraryPlaybackHistory(forVideoFile: videoFile))
    #expect(unwatchedHistory.positionMilliseconds == 42_500)
    #expect(unwatchedHistory.updatedAt == initialHistory.updatedAt)
    #expect(unwatchedHistory.startedAt == nil)
    #expect(unwatchedHistory.completedAt == nil)
    #expect(LibraryWatchState(
        positionMilliseconds: unwatchedHistory.positionMilliseconds,
        duration: unwatchedHistory.duration,
        startedAt: unwatchedHistory.startedAt,
        completedAt: unwatchedHistory.completedAt
    ) == .unwatched)
    let unwatchedRecent = try #require(
        try LibraryDatabase(path: database.path).recentLibraryWatching(under: [root], limit: 5).first
    )
    #expect(unwatchedRecent.videoPath == videoFile.path)
    #expect(unwatchedRecent.positionMilliseconds == 42_500)
    #expect(unwatchedRecent.watchState == .unwatched)
}

@Test
func libraryPlaybackHistoryDoesNotFinishFromResumePositionAlone() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)

    let videoFile = URL(fileURLWithPath: "/Media/Show/Episode 1.mkv")
    try LibraryDatabase(path: databaseURL).upsertLibraryPlaybackHistory(
        videoFile: videoFile,
        positionMilliseconds: 960_000,
        duration: 1_000.0
    )

    let history = try #require(try LibraryDatabase(path: databaseURL).libraryPlaybackHistory(forVideoFile: videoFile))
    #expect(history.startedAt != nil)
    #expect(history.completedAt == nil)
    #expect(LibraryWatchState(
        positionMilliseconds: history.positionMilliseconds,
        duration: history.duration,
        startedAt: history.startedAt,
        completedAt: history.completedAt
    ) == .watching)
}

@Test
func recentLibraryWatchingKeepsLatestVideoPerFolderWithinLimit() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let database = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)

    let root = URL(fileURLWithPath: "/Media")
    let showA1 = root.appendingPathComponent("Show A/Episode 1.mkv")
    let showA2 = root.appendingPathComponent("Show A/Episode 2.mkv")
    let showB1 = root.appendingPathComponent("Show B/Episode 1.mkv")
    let showC1 = root.appendingPathComponent("Show C/Episode 1.mkv")
    let showD1 = root.appendingPathComponent("Show D/Episode 1.mkv")
    let showE1 = root.appendingPathComponent("Show E/Episode 1.mkv")
    let showF1 = root.appendingPathComponent("Show F/Episode 1.mkv")

    for videoFile in [showA1, showA2, showB1, showC1, showD1, showE1, showF1] {
        let subtitleFile = videoFile
            .deletingPathExtension()
            .appendingPathExtension("srt")
        try database.replaceEntries(
            subtitleFile: subtitleFile,
            videoFile: videoFile,
            entries: [databaseTestEntry(text: videoFile.lastPathComponent)]
        )
    }
    try LibraryDatabase(path: database.path).refreshPresentationAfterIndexedContentChange()

    let baseDate = Date(timeIntervalSince1970: 1_800_000_000)
    let history: [(URL, Int, TimeInterval)] = [
        (showA1, 10_000, 0),
        (showB1, 20_000, 1),
        (showC1, 30_000, 2),
        (showD1, 40_000, 3),
        (showE1, 50_000, 4),
        (showF1, 60_000, 5),
        (showA2, 70_000, 6)
    ]
    for (videoFile, positionMilliseconds, dateOffset) in history {
        try LibraryDatabase(path: databaseURL).upsertLibraryPlaybackHistory(
            videoFile: videoFile,
            positionMilliseconds: positionMilliseconds,
            duration: 1_200.0,
            updatedAt: baseDate.addingTimeInterval(dateOffset)
        )
    }

    let recent = try LibraryDatabase(path: database.path).recentLibraryWatching(under: [root], limit: 5)

    #expect(recent.map(\.videoPath) == [
        showA2.path,
        showF1.path,
        showE1.path,
        showD1.path,
        showC1.path
    ])
    #expect(recent.map(\.folderTitle) == ["Show A", "Show F", "Show E", "Show D", "Show C"])
    #expect(recent.first?.episodeNumber == 2)
    #expect(recent.first?.positionMilliseconds == 70_000)
    #expect(recent.first?.playbackDuration == 1_200.0)

    let allRecent = try LibraryDatabase(path: database.path)
        .recentLibraryWatching(under: [root], limit: Int.max)
    #expect(allRecent.map(\.videoPath) == [
        showA2.path,
        showF1.path,
        showE1.path,
        showD1.path,
        showC1.path,
        showB1.path
    ])
}

@Test
func recentLibraryWatchingAppendsNeverPlayedFoldersWithEP01SortedByFolderTitle() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let database = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)

    let root = URL(fileURLWithPath: "/Media")
    let showZ1 = root.appendingPathComponent("Show Z/Episode 1.mkv")
    let showZ2 = root.appendingPathComponent("Show Z/Episode 2.mkv")
    let showB1 = root.appendingPathComponent("Show B/Episode 1.mkv")
    let showB2 = root.appendingPathComponent("Show B/Episode 2.mkv")
    let showA1 = root.appendingPathComponent("Show A/Episode 1.mkv")

    for videoFile in [showZ1, showZ2, showB1, showB2, showA1] {
        try database.replaceEntries(
            subtitleFile: videoFile.deletingPathExtension().appendingPathExtension("srt"),
            videoFile: videoFile,
            entries: [databaseTestEntry(text: videoFile.lastPathComponent)]
        )
    }
    try LibraryDatabase(path: database.path).refreshPresentationAfterIndexedContentChange()

    try LibraryDatabase(path: databaseURL).upsertLibraryPlaybackHistory(
        videoFile: showZ2,
        positionMilliseconds: 45_000,
        duration: 1_200.0,
        updatedAt: Date(timeIntervalSince1970: 1_800_000_000)
    )

    let playedOnly = try LibraryDatabase(path: database.path)
        .recentLibraryWatching(under: [root], limit: Int.max, includesNeverPlayed: false)
    #expect(playedOnly.map(\.videoPath) == [showZ2.path])

    let withNeverPlayed = try LibraryDatabase(path: database.path)
        .recentLibraryWatching(under: [root], limit: Int.max, includesNeverPlayed: true)
    #expect(withNeverPlayed.map(\.videoPath) == [
        showZ2.path,
        showA1.path,
        showB1.path
    ])
    #expect(withNeverPlayed.map(\.folderTitle) == ["Show Z", "Show A", "Show B"])
    #expect(withNeverPlayed[1].episodeNumber == 1)
    #expect(withNeverPlayed[1].updatedAt.isEmpty)
    #expect(withNeverPlayed[1].watchState == .unwatched)
    #expect(withNeverPlayed[2].episodeNumber == 1)
    #expect(withNeverPlayed[2].updatedAt.isEmpty)
    #expect(withNeverPlayed[2].watchState == .unwatched)
}

@Test
func recentTimeSectionClassifiesAndGroupsByLocalCalendarDayBoundaries() throws {
    var calendar = Calendar(identifier: .gregorian)
    let timeZone = try #require(TimeZone(secondsFromGMT: 8 * 3_600))
    calendar.timeZone = timeZone

    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    formatter.timeZone = TimeZone(secondsFromGMT: 0)

    // Reference time: 2026-10-16 15:00:00 +08:00 (Today midnight T0 = 2026-10-16 00:00:00 +08:00)
    let referenceDate = try #require(calendar.date(from: DateComponents(
        timeZone: timeZone,
        year: 2026,
        month: 10,
        day: 16,
        hour: 15,
        minute: 0,
        second: 0
    )))
    let todayStart = calendar.startOfDay(for: referenceDate)
    let last7DaysStart = try #require(calendar.date(byAdding: .day, value: -6, to: todayStart))
    let last30DaysEndInstant = last7DaysStart.addingTimeInterval(-1)
    let last30DaysStart = try #require(calendar.date(byAdding: .day, value: -29, to: todayStart))
    let earlierInstant = last30DaysStart.addingTimeInterval(-1)

    #expect(
        RecentTimeSection.classify(
            timestamp: formatter.string(from: todayStart),
            relativeTo: referenceDate,
            calendar: calendar
        ) == .last7Days
    )
    #expect(
        RecentTimeSection.classify(
            timestamp: formatter.string(from: last7DaysStart),
            relativeTo: referenceDate,
            calendar: calendar
        ) == .last7Days
    )
    #expect(
        RecentTimeSection.classify(
            timestamp: formatter.string(from: last30DaysEndInstant),
            relativeTo: referenceDate,
            calendar: calendar
        ) == .last30Days
    )
    #expect(
        RecentTimeSection.classify(
            timestamp: formatter.string(from: last30DaysStart),
            relativeTo: referenceDate,
            calendar: calendar
        ) == .last30Days
    )
    #expect(
        RecentTimeSection.classify(
            timestamp: formatter.string(from: earlierInstant),
            relativeTo: referenceDate,
            calendar: calendar
        ) == .earlier
    )
    #expect(
        RecentTimeSection.classify(
            timestamp: "",
            relativeTo: referenceDate,
            calendar: calendar
        ) == .neverPlayed
    )
    #expect(
        RecentTimeSection.classify(
            timestamp: nil,
            relativeTo: referenceDate,
            calendar: calendar
        ) == .neverPlayed
    )

    let timestamps: [String?] = [
        formatter.string(from: todayStart.addingTimeInterval(3600)),
        formatter.string(from: last30DaysStart),
        nil
    ]
    let grouped = RecentTimeSection.group(
        timestamps,
        timestamp: { $0 },
        relativeTo: referenceDate,
        calendar: calendar
    )
    #expect(grouped.map(\.section) == [.last7Days, .last30Days, .neverPlayed])
}

@Test
func recentLibraryWatchingUsesFractionalUpdatedAtWithinSameSecond() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let database = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)

    let root = URL(fileURLWithPath: "/Media")
    let episode3 = root.appendingPathComponent("Show/Episode 3.mkv")
    let episode4 = root.appendingPathComponent("Show/Episode 4.mkv")

    for videoFile in [episode3, episode4] {
        try database.replaceEntries(
            subtitleFile: videoFile.deletingPathExtension().appendingPathExtension("srt"),
            videoFile: videoFile,
            entries: [databaseTestEntry(text: videoFile.lastPathComponent)]
        )
    }
    try LibraryDatabase(path: database.path).refreshPresentationAfterIndexedContentChange()

    let baseDate = Date(timeIntervalSince1970: 1_800_000_000)
    try LibraryDatabase(path: databaseURL).upsertLibraryPlaybackHistory(
        videoFile: episode3,
        positionMilliseconds: 30_000,
        duration: 1_200.0,
        updatedAt: baseDate.addingTimeInterval(0.100)
    )
    try LibraryDatabase(path: databaseURL).upsertLibraryPlaybackHistory(
        videoFile: episode4,
        positionMilliseconds: 40_000,
        duration: 1_200.0,
        updatedAt: baseDate.addingTimeInterval(0.200)
    )

    let recent = try LibraryDatabase(path: database.path).recentLibraryWatching(under: [root], limit: 5)

    #expect(recent.map(\.videoPath) == [episode4.path])
    #expect(recent.first?.positionMilliseconds == 40_000)
}

@Test
func completeLibraryFolderSummariesAndDetailSplitFolderAndEpisodeData() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let database = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)

    let root = URL(fileURLWithPath: "/Media")
    let showA1 = root.appendingPathComponent("Show A/Episode 1.mkv")
    let showA2 = root.appendingPathComponent("Show A/Episode 2.mkv")
    let showB1 = root.appendingPathComponent("Show B/Episode 1.mkv")

    for videoFile in [showA1, showA2, showB1] {
        try database.replaceEntries(
            subtitleFile: videoFile.deletingPathExtension().appendingPathExtension("srt"),
            videoFile: videoFile,
            entries: [databaseTestEntry(text: videoFile.lastPathComponent)]
        )
        try LibraryDatabase(path: databaseURL).updateVideoMetadata(
            videoFile: videoFile,
            duration: 1_000.0,
            videoWidth: nil,
            videoHeight: nil,
            frameRate: nil,
            videoCodec: nil,
            audioTracks: []
        )
    }
    try LibraryDatabase(path: databaseURL).updateVideoMetadata(
        videoFile: showA1,
        duration: 1_000.0,
        videoWidth: 1920,
        videoHeight: 1080,
        frameRate: 23.976,
        videoCodec: "hevc",
        audioTracks: []
    )
    try LibraryDatabase(path: database.path).refreshPresentationAfterIndexedContentChange()

    let eligibleVideos = try LibraryCoverDatabase(path: databaseURL).libraryCoverEligibleVideos(under: [root])
    let showA1CoverCandidate = try #require(eligibleVideos.first { $0.videoPath == showA1.path })
    try LibraryCoverDatabase(path: databaseURL).upsertLibraryVideoCover(
        videoFileID: showA1CoverCandidate.videoFileID,
        masterCoverPath: "/Covers/show-a-episode-1.jpg",
        displayCoverPath: "/Covers/Display/v1/show-a-episode-1.jpg",
        displayProfileVersion: LibraryCoverDisplayProfileVersion.current,
        sourceTimeMilliseconds: 120_000,
        score: 90,
        algorithmVersion: 1,
        generatedFileSize: showA1CoverCandidate.fileSize,
        generatedDuration: showA1CoverCandidate.duration,
        status: .generated,
        errorMessage: nil
    )
    let showACoverRevision = try #require(
        try LibraryCoverDatabase(path: databaseURL).libraryVideoCover(forVideoFileID: showA1CoverCandidate.videoFileID)
    ).generatedAt

    try LibraryDatabase(path: databaseURL).upsertLibraryPlaybackHistory(
        videoFile: showA2,
        positionMilliseconds: 250_000,
        duration: 1_000.0
    )

    let summaries = try LibraryDatabase(path: database.path).completeLibraryFolderSummaries(under: [root])
    #expect(summaries.map(\.folderTitle) == ["Show A", "Show B"])

    let showASummary = try #require(summaries.first { $0.folderTitle == "Show A" })
    #expect(showASummary.episodeCount == 2)
    #expect(showASummary.coverPath == "/Covers/Display/v1/show-a-episode-1.jpg")
    #expect(showASummary.coverRevision == showACoverRevision)

    let detail = try #require(
        try LibraryDatabase(path: database.path)
            .completeLibraryFolderDetail(folderPath: showASummary.folderPath)
    )
    #expect(detail.folderTitle == "Show A")
    #expect(detail.videos.map(\.videoPath) == [showA1.path, showA2.path])
    #expect(detail.videos.map(\.episodeNumber) == [1, 2])
    #expect(detail.videos.map(\.watchState) == [.unwatched, .watching])
    #expect(detail.videos.first?.videoWidth == 1920)
    #expect(detail.videos.first?.videoHeight == 1080)
    #expect(detail.videos.first?.frameRate == 23.976)
    #expect(detail.videos.first?.videoCodec == "hevc")
    #expect(detail.videos.first?.coverPath == "/Covers/Display/v1/show-a-episode-1.jpg")
    #expect(detail.videos.first?.coverRevision == showACoverRevision)
}

@Test
func libraryCoverPresentationsNeverFallBackToMasterRendition() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let database = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)

    let root = URL(fileURLWithPath: "/Media")
    let videoFile = root.appendingPathComponent("Show/Episode 1.mkv")
    try database.replaceEntries(
        subtitleFile: videoFile.deletingPathExtension().appendingPathExtension("srt"),
        videoFile: videoFile,
        entries: [databaseTestEntry(text: "display only")]
    )
    try LibraryDatabase(path: database.path).refreshPresentationAfterIndexedContentChange()
    try LibraryDatabase(path: databaseURL).upsertLibraryPlaybackHistory(
        videoFile: videoFile,
        positionMilliseconds: 1_000,
        duration: 100
    )

    let candidate = try #require(
        try LibraryCoverDatabase(path: databaseURL).libraryCoverEligibleVideos(under: [root]).first
    )
    let masterPath = "/Covers/Videos/master-must-not-render.jpg"
    let displayPath = "/Covers/Display/v1/display.jpg"
    try LibraryCoverDatabase(path: databaseURL).upsertLibraryVideoCover(
        videoFileID: candidate.videoFileID,
        masterCoverPath: masterPath,
        sourceTimeMilliseconds: 1_000,
        score: 75,
        algorithmVersion: 1,
        generatedFileSize: candidate.fileSize,
        generatedDuration: candidate.duration,
        status: .generated,
        errorMessage: nil
    )
    try LibraryCoverDatabase(path: databaseURL).upsertLibraryFolderCover(
        folderPath: candidate.folderPath,
        masterCoverPath: masterPath,
        sourceVideoFileID: candidate.videoFileID
    )

    let masterOnlyRecent = try #require(
        try LibraryDatabase(path: database.path).recentLibraryWatching(under: [root]).first
    )
    #expect(masterOnlyRecent.coverPath == nil)
    #expect(masterOnlyRecent.coverRevision == nil)
    let masterOnlySummary = try #require(
        try LibraryDatabase(path: database.path).completeLibraryFolderSummaries(under: [root]).first
    )
    #expect(masterOnlySummary.coverPath == nil)
    #expect(masterOnlySummary.coverRevision == nil)
    let masterOnlyDetail = try #require(
        try LibraryDatabase(path: database.path)
            .completeLibraryFolderDetail(folderPath: candidate.folderPath)
    )
    #expect(masterOnlyDetail.videos.first?.coverPath == nil)
    #expect(masterOnlyDetail.videos.first?.coverRevision == nil)

    try LibraryCoverDatabase(path: databaseURL).updateLibraryVideoDisplayCover(
        videoFileID: candidate.videoFileID,
        displayCoverPath: displayPath,
        displayProfileVersion: LibraryCoverDisplayProfileVersion.current
    )
    let displayRevision = try #require(
        try LibraryCoverDatabase(path: databaseURL).libraryVideoCover(forVideoFileID: candidate.videoFileID)
    ).generatedAt
    #expect(displayRevision.contains("."))

    let displayRecent = try #require(
        try LibraryDatabase(path: database.path).recentLibraryWatching(under: [root]).first
    )
    #expect(displayRecent.coverPath == displayPath)
    #expect(displayRecent.coverRevision == displayRevision)
    let displaySummary = try #require(
        try LibraryDatabase(path: database.path).completeLibraryFolderSummaries(under: [root]).first
    )
    #expect(displaySummary.coverPath == displayPath)
    #expect(displaySummary.coverRevision == displayRevision)
    let displayDetail = try #require(
        try LibraryDatabase(path: database.path)
            .completeLibraryFolderDetail(folderPath: candidate.folderPath)
    )
    #expect(displayDetail.videos.first?.coverPath == displayPath)
    #expect(displayDetail.videos.first?.coverRevision == displayRevision)

    try LibraryCoverDatabase(path: databaseURL).updateLibraryVideoDisplayCover(
        videoFileID: candidate.videoFileID,
        displayCoverPath: "/Covers/Display/v2/stale-profile.jpg",
        displayProfileVersion: LibraryCoverDisplayProfileVersion.current + 1
    )
    let staleRecent = try #require(
        try LibraryDatabase(path: database.path).recentLibraryWatching(under: [root]).first
    )
    #expect(staleRecent.coverPath == nil)
    #expect(staleRecent.coverRevision == nil)
    let staleSummary = try #require(
        try LibraryDatabase(path: database.path).completeLibraryFolderSummaries(under: [root]).first
    )
    #expect(staleSummary.coverPath == nil)
    #expect(staleSummary.coverRevision == nil)
}

@Test
func removingIndexedFolderForgetsLibraryPlaybackHistory() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let database = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)

    let folder = URL(fileURLWithPath: "/Media/Show")
    _ = try database.database.withImmediateTransaction {
        try database.bindSearchPathInCurrentTransaction(folder)
    }
    let videoFile = folder.appendingPathComponent("Episode 1.mkv")
    try database.replaceEntries(
        subtitleFile: folder.appendingPathComponent("Episode 1.srt"),
        videoFile: videoFile,
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:03,000",
                startMilliseconds: 1_000,
                endMilliseconds: 3_000,
                text: "Library history should survive index removal."
            )
        ]
    )
    try LibraryDatabase(path: databaseURL).upsertLibraryPlaybackHistory(
        videoFile: videoFile,
        positionMilliseconds: 42_000,
        duration: 1_200.0
    )

    try database.removeIndexedFolder(folder)

    // Removing a Library removes it: the videos leave the index and the
    // progress that belonged to them leaves with them.
    #expect(try LibraryDatabase(path: databaseURL).libraryVideos(under: [folder]).isEmpty)
    #expect(
        try LibraryDatabase(path: databaseURL)
            .libraryPlaybackHistory(forVideoFile: videoFile) == nil
    )
}

@Test
func upsertLibraryPlaybackHistoryRefusesToInsertOrphanRecordForVideoOutsideSearchPaths() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let database = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)

    let folder = URL(fileURLWithPath: "/Media/Show")
    _ = try database.database.withImmediateTransaction {
        try database.bindSearchPathInCurrentTransaction(folder)
    }

    let outsideVideo = URL(fileURLWithPath: "/Outside/Show/Episode 1.mkv")
    let libraryDatabase = try LibraryDatabase(path: databaseURL)
    try libraryDatabase.upsertLibraryPlaybackHistory(
        videoFile: outsideVideo,
        positionMilliseconds: 42_000,
        duration: 1_200.0
    )

    #expect(try libraryDatabase.libraryPlaybackHistory(forVideoFile: outsideVideo) == nil)
    let statement = try database.database.prepare("SELECT id FROM video_files WHERE path = ?;")
    try statement.bind(outsideVideo.path, at: 1)
    let hasRow = try statement.step()
    #expect(!hasRow)
}

@Test
func videoAudioTracksKeepTheRecordedListAndTheDefaultTrackAsSet() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let database = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)
    let videoFile = URL(fileURLWithPath: "/Media/Show/Episode.mkv")
    try database.replaceEntries(
        subtitleFile: URL(fileURLWithPath: "/Media/Show/Episode.srt"),
        videoFile: videoFile,
        entries: [databaseTestEntry(text: "Audio tracks")]
    )
    let library = try LibraryDatabase(path: databaseURL)
    let tracks = [
        VideoAudioTrack(language: "jpn", title: nil, codec: "opus", channels: 2),
        VideoAudioTrack(language: "eng", title: "Commentary", codec: "aac", channels: 6),
        VideoAudioTrack(language: nil, title: nil, codec: nil, channels: nil),
    ]
    try library.updateVideoMetadata(
        videoFile: videoFile,
        duration: 120,
        videoWidth: 1920,
        videoHeight: 1080,
        frameRate: 24,
        videoCodec: "h264",
        audioTracks: tracks
    )

    let defaultTrackStatement = try database.database.prepare(
        "UPDATE video_files SET default_audio_track_index = ? WHERE path = ?;"
    )
    try defaultTrackStatement.bind(2, at: 1)
    try defaultTrackStatement.bind(videoFile.mediaPath, at: 2)
    try defaultTrackStatement.run()
    #expect(
        try library.videoAudioTracks(forVideoFile: videoFile)
            == VideoAudioTracks(tracks: tracks, defaultIndex: 2)
    )

    // Index records a shorter list; the default stays as set and the first
    // track takes effect.
    try library.updateVideoMetadata(
        videoFile: videoFile,
        duration: 120,
        videoWidth: 1920,
        videoHeight: 1080,
        frameRate: 24,
        videoCodec: "h264",
        audioTracks: Array(tracks.prefix(2))
    )
    let shortened = try #require(try library.videoAudioTracks(forVideoFile: videoFile))
    #expect(shortened.tracks == Array(tracks.prefix(2)))
    #expect(shortened.defaultIndex == 2)
    #expect(shortened.effectiveDefaultIndex == 0)

    #expect(
        try library.videoAudioTracks(
            forVideoFile: URL(fileURLWithPath: "/Media/Show/Missing.mkv")
        ) == nil
    )
}

@Test
func videoSubtitlesListSameNamedOnesFirstAssBeforeSrtThenFinderOrder() {
    let names = ["a.sc.ass", "a.vtt", "a.srt", "a.tc.ass", "a.ass", "a.jp.ass", "a.en.ass", "a.EN.srt", "a.en.vtt"]
    let subtitles = VideoSubtitles(
        videoPath: "/Media/Show/a.mp4",
        subtitles: names.enumerated().map { id, name in
            VideoSubtitle(
                subtitleFileID: Int64(id),
                subtitlePath: "/Media/Show/\(name)",
                format: SubtitleFormat(fileExtension: URL(fileURLWithPath: name).pathExtension) ?? .srt
            )
        },
        defaultSubtitleFileID: nil
    )

    #expect(
        subtitles.subtitles.map { URL(fileURLWithPath: $0.subtitlePath).lastPathComponent }
            == ["a.ass", "a.srt", "a.vtt", "a.en.ass", "a.EN.srt", "a.en.vtt", "a.jp.ass", "a.sc.ass", "a.tc.ass"]
    )
    // None set: the first takes effect.
    #expect(subtitles.effectiveDefault?.subtitlePath == "/Media/Show/a.ass")

    // Set: it takes effect wherever it sorts.
    let set = VideoSubtitles(videoPath: "/Media/Show/a.mp4", subtitles: subtitles.subtitles, defaultSubtitleFileID: 0)
    #expect(set.effectiveDefault?.subtitlePath == "/Media/Show/a.sc.ass")

    // Set to a subtitle that no longer belongs to the video: the first takes
    // effect and the setting is kept.
    let gone = VideoSubtitles(videoPath: "/Media/Show/a.mp4", subtitles: subtitles.subtitles, defaultSubtitleFileID: 99)
    #expect(gone.defaultSubtitleFileID == 99)
    #expect(gone.effectiveDefault?.subtitlePath == "/Media/Show/a.ass")
}

@Test
func videoSubtitlesKeepTheDefaultAsSetThroughIndex() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerVideoSubtitlesTests-\(UUID().uuidString)")
    defer {
        try? FileManager.default.removeItem(at: root)
    }
    let show = root.appendingPathComponent("Show")
    try FileManager.default.createDirectory(at: show, withIntermediateDirectories: true)
    let databaseURL = root.appendingPathComponent("index.sqlite")
    try DatabaseBootstrap.prepare(at: databaseURL)
    let database = try IndexingDatabase(path: databaseURL)
    try Data("video".utf8).write(to: show.appendingPathComponent("Episode.mkv"))
    for name in ["Episode.en.srt", "Episode.srt", "Episode.jp.srt"] {
        try """
        1
        00:00:01,000 --> 00:00:03,000
        \(name)

        """.write(to: show.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }
    _ = try SubtitleIndexer().index(folder: root, into: database)
    let library = try LibraryDatabase(path: databaseURL)
    let videoPath = try #require(try database.subtitleFiles().first?.videoPath)
    let videoFile = URL(fileURLWithPath: videoPath)
    let recorded = try #require(try library.videoSubtitles(forVideoFile: videoFile))
    #expect(recorded.subtitles.map { URL(fileURLWithPath: $0.subtitlePath).lastPathComponent } == [
        "Episode.srt", "Episode.en.srt", "Episode.jp.srt",
    ])
    #expect(recorded.defaultSubtitleFileID == nil)

    let japanese = recorded.subtitles[2]
    let defaultSubtitleStatement = try database.database.prepare(
        "UPDATE video_files SET default_subtitle_file_id = ? WHERE path = ?;"
    )
    try defaultSubtitleStatement.bind(japanese.subtitleFileID, at: 1)
    try defaultSubtitleStatement.bind(videoFile.mediaPath, at: 2)
    try defaultSubtitleStatement.run()
    #expect(try library.videoSubtitles(forVideoFile: videoFile)?.effectiveDefault == japanese)

    // Index again after another subtitle changed: the default stays as set.
    try """
    1
    00:00:02,000 --> 00:00:04,000
    Changed

    """.write(to: show.appendingPathComponent("Episode.en.srt"), atomically: true, encoding: .utf8)
    _ = try SubtitleIndexer().index(folder: root, into: database)
    #expect(try library.videoSubtitles(forVideoFile: videoFile)?.effectiveDefault == japanese)

    #expect(
        try library.videoSubtitles(
            forVideoFile: show.appendingPathComponent("Missing.mkv")
        ) == nil
    )
}

@Test
func videoCodecForVideoPathReturnsIndexedCodec() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    let database = try LibraryDatabase(path: databaseURL)

    let testVideoURL = URL(fileURLWithPath: "/Media/Video.mkv")
    #expect(database.videoCodec(forVideoPath: testVideoURL.path) == nil)

    let insertStatement = try database.database.prepare(
        """
        INSERT INTO video_files (path, video_name, file_size, modified_at)
        VALUES (?, ?, ?, ?);
        """
    )
    try insertStatement.bind(testVideoURL.path, at: 1)
    try insertStatement.bind("Video.mkv", at: 2)
    try insertStatement.bind(Int64(1024 * 1024), at: 3)
    try insertStatement.bind(1000.0, at: 4)
    try insertStatement.run()

    #expect(database.videoCodec(forVideoPath: testVideoURL.path) == nil)

    try database.updateVideoMetadata(
        videoFile: testVideoURL,
        duration: 120.0,
        videoWidth: 1920,
        videoHeight: 1080,
        frameRate: 24.0,
        videoCodec: "av1",
        audioTracks: []
    )

    #expect(database.videoCodec(forVideoPath: testVideoURL.path) == "av1")
}

@Test
func indexesSearchesAndReconcilesWebVTTSubtitleFiles() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerWebVTTIndexTests-\(UUID().uuidString)")
    defer {
        try? FileManager.default.removeItem(at: root)
    }
    let show = root.appendingPathComponent("TED")
    try FileManager.default.createDirectory(at: show, withIntermediateDirectories: true)
    let databaseURL = root.appendingPathComponent("index.sqlite")
    try DatabaseBootstrap.prepare(at: databaseURL)
    let database = try IndexingDatabase(path: databaseURL)

    let videoFile = show.appendingPathComponent("Talk.mp4")
    let vttFile = show.appendingPathComponent("Talk.vtt")
    try Data("video".utf8).write(to: videoFile)
    try """
    WEBVTT
    Kind: captions
    Language: ja

    00:00:00.000 --> 00:00:07.000
    Transcriber: Translate TED
    Reviewer: Allam Zedan

    00:10.159 --> 00:12.722 align:start line:85%
    The <c.yellow>people</c> in the back,
    can you <00:00:11.000><c>hear me</c> <i>clearly</i>?
    """.write(to: vttFile, atomically: true, encoding: .utf8)

    let indexResult = try SubtitleIndexer().index(folder: root, into: database)
    #expect(indexResult.indexedSubtitleFiles == 1)
    #expect(indexResult.indexedSubtitleEntries == 2)

    let searchDatabase = try SearchDatabase(path: databaseURL)
    let results = try searchDatabase.searchPage(
        "hear me clearly",
        limit: 10,
        under: [root]
    ).results
    #expect(results.count == 1)
    let matched = try #require(results.first)
    #expect(matched.subtitleFormat == .vtt)
    #expect(matched.startMilliseconds == 10_159)
    #expect(matched.endMilliseconds == 12_722)
    #expect(matched.content == "The people in the back,\ncan you hear me clearly?")
    #expect(matched.languages.contains(.english))

    let excerptDatabase = try ExcerptDatabase(path: databaseURL)
    _ = try excerptDatabase.createExcerptList(name: "Default")
    _ = try excerptDatabase.upsertExcerpt(cueID: matched.entryID)

    // Edit text only (timestamp unchanged) and update modification date to trigger reindex.
    let updatedVTT = """
    WEBVTT
    Kind: captions
    Language: ja

    00:00:00.000 --> 00:00:07.000
    Transcriber: Translate TED
    Reviewer: Allam Zedan

    00:10.159 --> 00:12.722
    The people in the back,
    can you hear me loud and clearly?
    """
    try updatedVTT.write(to: vttFile, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes(
        [.modificationDate: Date().addingTimeInterval(10)],
        ofItemAtPath: vttFile.path
    )

    _ = try SubtitleIndexer().index(folder: root, into: database)
    let updatedResults = try searchDatabase.searchPage(
        "loud and clearly",
        limit: 10,
        under: [root]
    ).results
    #expect(updatedResults.count == 1)
    #expect(updatedResults.first?.entryID == matched.entryID)
}

@Test
func playbackHistoryAndWatchStateTransitionsUpdateWatchStatusFacetCountsIncrementally() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerIncrementalWatchFacetTests-\(UUID().uuidString)")
    defer {
        try? FileManager.default.removeItem(at: root)
    }
    let show = root.appendingPathComponent("Show")
    try FileManager.default.createDirectory(at: show, withIntermediateDirectories: true)
    let databaseURL = root.appendingPathComponent("index.sqlite")
    try DatabaseBootstrap.prepare(at: databaseURL)
    let indexingDatabase = try IndexingDatabase(path: databaseURL)

    let episode1Video = show.appendingPathComponent("Episode 1.mkv")
    let episode1Subtitle = show.appendingPathComponent("Episode 1.srt")
    let episode2Video = show.appendingPathComponent("Episode 2.mkv")
    let episode2Subtitle = show.appendingPathComponent("Episode 2.srt")

    try indexingDatabase.replaceEntries(
        subtitleFile: episode1Subtitle,
        videoFile: episode1Video,
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:02,000",
                startMilliseconds: 1_000,
                endMilliseconds: 2_000,
                text: "First episode cue one"
            ),
            SubtitleEntry(
                sequenceNumber: 2,
                startTimecode: "00:00:03,000",
                endTimecode: "00:00:04,000",
                startMilliseconds: 3_000,
                endMilliseconds: 4_000,
                text: "First episode cue two"
            )
        ]
    )
    try indexingDatabase.replaceEntries(
        subtitleFile: episode2Subtitle,
        videoFile: episode2Video,
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:02,000",
                startMilliseconds: 1_000,
                endMilliseconds: 2_000,
                text: "Second episode cue one"
            )
        ]
    )

    let libraryDatabase = try LibraryDatabase(path: databaseURL)
    let searchDatabase = try SearchDatabase(path: databaseURL)

    var distribution = try searchDatabase.cueFacetDistribution()
    #expect(distribution.watchStateCounts[.unwatched, default: 0] == 3)
    #expect(distribution.watchStateCounts[.watching, default: 0] == 0)
    #expect(distribution.watchStateCounts[.finished, default: 0] == 0)

    try libraryDatabase.upsertLibraryPlaybackHistory(
        videoFile: episode1Video,
        positionMilliseconds: 15_000,
        duration: 120
    )
    distribution = try searchDatabase.cueFacetDistribution()
    #expect(distribution.watchStateCounts[.unwatched, default: 0] == 1)
    #expect(distribution.watchStateCounts[.watching, default: 0] == 2)
    #expect(distribution.watchStateCounts[.finished, default: 0] == 0)

    try libraryDatabase.upsertLibraryPlaybackHistory(
        videoFile: episode1Video,
        positionMilliseconds: 45_000,
        duration: 120,
        markCompleted: true
    )
    distribution = try searchDatabase.cueFacetDistribution()
    #expect(distribution.watchStateCounts[.unwatched, default: 0] == 1)
    #expect(distribution.watchStateCounts[.watching, default: 0] == 0)
    #expect(distribution.watchStateCounts[.finished, default: 0] == 2)

    try libraryDatabase.setLibraryWatchState(
        videoFile: episode1Video,
        duration: 120,
        state: .unwatched
    )
    distribution = try searchDatabase.cueFacetDistribution()
    #expect(distribution.watchStateCounts[.unwatched, default: 0] == 3)
    #expect(distribution.watchStateCounts[.watching, default: 0] == 0)
    #expect(distribution.watchStateCounts[.finished, default: 0] == 0)
}

@Test
func unifiedSortingAcrossDisplayTitlesSubtitlesSameNameFoldersAndStableBatchTimestamps() throws {
    #expect(DatabaseBootstrap.currentSchemaVersion == 71)

    let container = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerUnifiedSortTests-\(UUID().uuidString)", isDirectory: true)
    defer {
        try? FileManager.default.removeItem(at: container)
    }
    try FileManager.default.createDirectory(at: container, withIntermediateDirectories: true)

    let databaseURL = container.appendingPathComponent("CueSeeker.sqlite")
    try DatabaseBootstrap.prepare(at: databaseURL)
    let indexingDB = try IndexingDatabase(path: databaseURL)
    let libraryDB = try LibraryDatabase(path: databaseURL)
    let searchDB = try SearchDatabase(path: databaseURL)
    let contentDB = try IndexedContentDatabase(path: databaseURL)
    let coverDB = try LibraryCoverDatabase(path: databaseURL)
    let indexer = SubtitleIndexer()

    func writeSRT(_ text: String, at url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let body = "1\n00:00:01,000 --> 00:00:02,000\n\(text)\n"
        try body.write(to: url, atomically: true, encoding: .utf8)
    }

    func writeASS(_ text: String, at url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let body = """
        [Script Info]
        ScriptType: v4.00+

        [Events]
        Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
        Dialogue: 0,0:00:01.00,0:00:02.00,Default,,0,0,0,,\(text)
        """
        try body.write(to: url, atomically: true, encoding: .utf8)
    }

    func writeVideo(at url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data([0x00, 0x01]).write(to: url)
    }

    // Batch 1: RootA with same-directory copy files + nested same-name folders
    let rootA = container.appendingPathComponent("RootA", isDirectory: true)
    let show1 = rootA.appendingPathComponent("Ave Mujica", isDirectory: true)
    let show2 = rootA.appendingPathComponent("Bang Dream!/Ave Mujica", isDirectory: true)
    let season2 = rootA.appendingPathComponent("Season 2", isDirectory: true)
    let season10 = rootA.appendingPathComponent("Season 10", isDirectory: true)

    let ep01Video = show1.appendingPathComponent("ep01.mkv")
    let ep01CopyVideo = show1.appendingPathComponent("ep01 copy.mp4")
    try writeVideo(at: ep01Video)
    try writeVideo(at: ep01CopyVideo)
    try writeASS("token ass", at: show1.appendingPathComponent("ep01.scjp.ass"))
    try writeASS("token ssa", at: show1.appendingPathComponent("ep01.scjp.ssa"))
    try writeSRT("token srt", at: show1.appendingPathComponent("ep01.scjp.srt"))
    try writeSRT("token copy", at: show1.appendingPathComponent("ep01.scjp copy.srt"))
    try writeSRT("token copy2", at: show1.appendingPathComponent("ep01.scjp copy 2.srt"))
    try writeSRT("token video copy", at: show1.appendingPathComponent("ep01 copy.srt"))

    try writeVideo(at: show2.appendingPathComponent("e1.mkv"))
    try writeSRT("token deep", at: show2.appendingPathComponent("e1.srt"))
    try writeVideo(at: season2.appendingPathComponent("e1.mkv"))
    try writeSRT("token s2", at: season2.appendingPathComponent("e1.srt"))
    try writeVideo(at: season10.appendingPathComponent("e1.mkv"))
    try writeSRT("token s10", at: season10.appendingPathComponent("e1.srt"))

    let t1 = Date(timeIntervalSince1970: 1_700_000_000.100)
    let result1 = try indexer.index(folder: rootA, into: indexingDB, batchTimestamp: t1)
    if let libraryID = result1.libraryID {
        try libraryDB.refreshPresentationAfterIndexedContentChange(libraryID: libraryID)
    }

    // Batch 2: RootB indexed at t2 > t1 with same-name folder + second batch folders
    let rootB = container.appendingPathComponent("RootB", isDirectory: true)
    let rootBSame = rootB.appendingPathComponent("Ave Mujica", isDirectory: true)
    let rootBShow = rootB.appendingPathComponent("Zeta", isDirectory: true)
    try writeVideo(at: rootBSame.appendingPathComponent("e1.mkv"))
    try writeSRT("token rootB", at: rootBSame.appendingPathComponent("e1.srt"))
    try writeVideo(at: rootBShow.appendingPathComponent("e1.mkv"))
    try writeSRT("token zeta", at: rootBShow.appendingPathComponent("e1.srt"))

    let t2 = Date(timeIntervalSince1970: 1_700_000_000.500)
    let result2 = try indexer.index(folder: rootB, into: indexingDB, batchTimestamp: t2)
    if let libraryID = result2.libraryID {
        try libraryDB.refreshPresentationAfterIndexedContentChange(libraryID: libraryID)
    }

    let rootsAB = [rootA, rootB]

    // 1. Display Title, episode order, representative subtitle, File, File Info, and Search subtitle order
    let show1Detail = try #require(try libraryDB.completeLibraryFolderDetail(folderPath: show1.mediaPath))
    #expect(show1Detail.videos.map(\.videoName) == ["ep01.mkv", "ep01 copy.mp4"])
    #expect(show1Detail.videos.map(\.displayTitle) == ["Ave Mujica - 01", "Ave Mujica - 02"])
    #expect(URL.fromMediaPath(show1Detail.videos[0].subtitlePath).lastPathComponent == "ep01.scjp.ass")

    let eligible = try coverDB.libraryCoverEligibleVideos(under: [show1])
    #expect(eligible.map(\.videoName) == ["ep01.mkv", "ep01 copy.mp4"])
    #expect(URL.fromMediaPath(eligible[0].subtitlePath).lastPathComponent == "ep01.scjp.ass")

    let expectedSubNames = [
        "ep01.scjp.ass",
        "ep01.scjp.ssa",
        "ep01.scjp.srt",
        "ep01.scjp copy.srt",
        "ep01.scjp copy 2.srt"
    ]
    let fileObjects = try contentDB.objects(in: show1.mediaPath)
    #expect(fileObjects.map(\.videoName) == ["ep01.mkv", "ep01 copy.mp4"])
    #expect(fileObjects[0].subtitles.map(\.name) == expectedSubNames)

    let pairedInfo = try libraryDB.fileDetailPairedItems(forVideoPath: ep01Video.mediaPath)
    #expect(pairedInfo.first?.isVideo == true)
    #expect(pairedInfo.dropFirst().map(\.name) == expectedSubNames)

    let searchShow1 = try searchDB.searchPage("token", limit: 20, under: [show1])
    #expect(searchShow1.results.map { URL.fromMediaPath($0.subtitlePath).lastPathComponent } == expectedSubNames + ["ep01 copy.srt"])

    // 2. Same-name folders and natural numeric ordering across Library, Search, Recent Never Played, and File subfolders
    let summaries = try libraryDB.completeLibraryFolderSummaries(under: rootsAB)
    let expectedDefaultPaths = [
        show1.mediaPath,
        show2.mediaPath,
        rootBSame.mediaPath,
        season2.mediaPath,
        season10.mediaPath,
        rootBShow.mediaPath
    ]
    #expect(summaries.map(\.folderPath) == expectedDefaultPaths)

    let recentNeverPlayed = try libraryDB.recentLibraryWatching(
        under: rootsAB,
        limit: Int.max,
        includesNeverPlayed: true
    )
    #expect(recentNeverPlayed.map(\.folderPath) == expectedDefaultPaths)

    let searchAll = try searchDB.searchPage("token", limit: 50, under: rootsAB)
    var seenSearchFolders: [String] = []
    for result in searchAll.results {
        let folderPath = URL.fromMediaPath(result.subtitlePath).deletingLastPathComponent().mediaPath
        if seenSearchFolders.last != folderPath {
            seenSearchFolders.append(folderPath)
        }
    }
    #expect(seenSearchFolders == expectedDefaultPaths)

    let rootASubfolders = try contentDB.subfolders(under: rootA)
    #expect(rootASubfolders.map(\.folderPath) == [
        show1.mediaPath,
        show2.mediaPath,
        season2.mediaPath,
        season10.mediaPath
    ])

    // 3. Batch timestamp stability & Oldest/Latest strict reversal
    let oldest = summaries.sorted(by: .oldestAdded, selectedRoots: rootsAB)
    let latest = summaries.sorted(by: .latestAdded, selectedRoots: rootsAB)
    #expect(oldest.map(\.folderPath) == [
        show1.mediaPath,
        show2.mediaPath,
        season2.mediaPath,
        season10.mediaPath,
        rootBSame.mediaPath,
        rootBShow.mediaPath
    ])
    #expect(latest == Array(oldest.reversed()))

    // Re-index after modifying a subtitle inside an existing folder at t3: original created_at must NOT drift!
    let modifiedSub = show1.appendingPathComponent("ep01.scjp.srt")
    try writeSRT("token srt modified with longer text", at: modifiedSub)
    let t3 = Date(timeIntervalSince1970: 1_700_000_005.000)
    let result3 = try indexer.index(folder: rootA, into: indexingDB, batchTimestamp: t3)
    if let libraryID = result3.libraryID {
        try libraryDB.refreshPresentationAfterIndexedContentChange(libraryID: libraryID)
    }

    let summariesAfterModify = try libraryDB.completeLibraryFolderSummaries(under: rootsAB)
    #expect(summariesAfterModify.sorted(by: .oldestAdded, selectedRoots: rootsAB).map(\.folderPath) == oldest.map(\.folderPath))
    #expect(summariesAfterModify.sorted(by: .latestAdded, selectedRoots: rootsAB).map(\.folderPath) == latest.map(\.folderPath))

    // Add a brand-new subfolder under RootA and re-index at t4: new subfolder gets t4 and leads Latest Added
    let newSubfolder = rootA.appendingPathComponent("Alpha New", isDirectory: true)
    try writeVideo(at: newSubfolder.appendingPathComponent("e1.mkv"))
    try writeSRT("token new", at: newSubfolder.appendingPathComponent("e1.srt"))
    let t4 = Date(timeIntervalSince1970: 1_700_000_010.000)
    let result4 = try indexer.index(folder: rootA, into: indexingDB, batchTimestamp: t4)
    if let libraryID = result4.libraryID {
        try libraryDB.refreshPresentationAfterIndexedContentChange(libraryID: libraryID)
    }

    let summariesAfterNewSub = try libraryDB.completeLibraryFolderSummaries(under: rootsAB)
    let latestAfterNewSub = summariesAfterNewSub.sorted(by: .latestAdded, selectedRoots: rootsAB)
    let oldestAfterNewSub = summariesAfterNewSub.sorted(by: .oldestAdded, selectedRoots: rootsAB)
    #expect(latestAfterNewSub.first?.folderPath == newSubfolder.mediaPath)
    #expect(latestAfterNewSub == Array(oldestAfterNewSub.reversed()))

    // 4. Child added first, then parent wraps child: earlier child keeps original created_at & leads same-name order
    let wrapParent = container.appendingPathComponent("WrapParent", isDirectory: true)
    let wrapChildDeep = wrapParent.appendingPathComponent("Nested/Shared", isDirectory: true)
    let wrapSiblingShallow = wrapParent.appendingPathComponent("Shared", isDirectory: true)
    try writeVideo(at: wrapChildDeep.appendingPathComponent("e1.mkv"))
    try writeSRT("wrap token deep", at: wrapChildDeep.appendingPathComponent("e1.srt"))
    try writeVideo(at: wrapSiblingShallow.appendingPathComponent("e1.mkv"))
    try writeSRT("wrap token shallow", at: wrapSiblingShallow.appendingPathComponent("e1.srt"))

    let tChild = Date(timeIntervalSince1970: 1_700_000_020.000)
    let childResult = try indexer.index(folder: wrapChildDeep, into: indexingDB, batchTimestamp: tChild)
    if let libraryID = childResult.libraryID {
        try libraryDB.refreshPresentationAfterIndexedContentChange(libraryID: libraryID)
    }

    let tParent = Date(timeIntervalSince1970: 1_700_000_030.000)
    let parentResult = try indexer.index(folder: wrapParent, into: indexingDB, batchTimestamp: tParent)
    if let libraryID = parentResult.libraryID {
        try libraryDB.refreshPresentationAfterIndexedContentChange(libraryID: libraryID)
    }

    let childBeforeParentRoots = [wrapChildDeep, wrapParent]
    let wrapSummaries = try libraryDB.completeLibraryFolderSummaries(under: childBeforeParentRoots)
    // Default order: earlier child row comes before parent-brought sibling
    #expect(wrapSummaries.map(\.folderPath) == [wrapChildDeep.mediaPath, wrapSiblingShallow.mediaPath])
    // Oldest/Latest Added: child keeps tChild < sibling's tParent
    #expect(
        wrapSummaries.sorted(by: .oldestAdded, selectedRoots: childBeforeParentRoots).map(\.folderPath)
            == [wrapChildDeep.mediaPath, wrapSiblingShallow.mediaPath]
    )
    #expect(
        wrapSummaries.sorted(by: .latestAdded, selectedRoots: childBeforeParentRoots).map(\.folderPath)
            == [wrapSiblingShallow.mediaPath, wrapChildDeep.mediaPath]
    )

    // 5. Remote host root (empty path) resolves host display name consistently across Library, Recent, Search, and Filter
    let remoteHostRoot = URL.fromMediaPath("webdav://nas.local")
    let remoteVideo = URL.fromMediaPath("webdav://nas.local/ep01.mkv")
    let remoteSub = URL.fromMediaPath("webdav://nas.local/ep01.srt")
    try indexingDB.replaceEntries(
        subtitleFile: remoteSub,
        videoFile: remoteVideo,
        entries: [databaseTestEntry(text: "remote host token")]
    )
    try libraryDB.refreshPresentationAfterIndexedContentChange()

    let remoteSummaries = try libraryDB.completeLibraryFolderSummaries(under: [remoteHostRoot])
    #expect(remoteSummaries.map(\.folderTitle) == ["nas.local"])
    let remoteRecent = try libraryDB.recentLibraryWatching(
        under: [remoteHostRoot],
        limit: Int.max,
        includesNeverPlayed: true
    )
    #expect(remoteRecent.map(\.folderTitle) == ["nas.local"])
    let remoteSearch = try searchDB.searchPage("remote host token", limit: 10, under: [remoteHostRoot])
    #expect(remoteSearch.results.map(\.displayTitle) == ["nas.local - 01"])
    let remoteFilterOptions = CueFacetFolderOption.listed(
        emptyDistribution: try searchDB.cueFacetDistribution(),
        snapshot: nil,
        selectedRoots: [remoteHostRoot]
    ).filter { $0.path == remoteHostRoot.mediaPath }
    #expect(remoteFilterOptions.map(\.title) == ["nas.local"])
}


