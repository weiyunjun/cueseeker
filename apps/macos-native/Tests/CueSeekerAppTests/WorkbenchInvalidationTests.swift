import AppKit
@testable import CueSeekerCore
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import CueSeekerApp

@Suite("Workbench Invalidation Handling", .serialized)
struct WorkbenchInvalidationTests {

    @MainActor
    @Test
    func recentAndLibraryDeferReloadWhileActiveUntilReappearance() async throws {
        try await withWorkbenchInvalidationTestApp { app in
            app.activateWorkbenchPanelMode(.recentWatching)
            app.library.refreshRecentWatching()
            app.library.refreshLoadedTestRecentWatching()
            #expect(app.library.recentNeedsReloadAfterIndexedMutation)

            app.activateWorkbenchPanelMode(.testLibrary)
            app.library.refreshLibrary()
            app.library.refreshCompleteLibrary()
            #expect(app.library.libraryNeedsReloadAfterIndexedMutation)

            app.refreshRecentOnReappearanceIfNeeded()
            #expect(!app.library.recentNeedsReloadAfterIndexedMutation)

            app.library.refreshLibraryOnReappearanceIfNeeded()
            #expect(!app.library.libraryNeedsReloadAfterIndexedMutation)
        }
    }

    @MainActor
    @Test
    func initialLibraryHydrationProceedsWhileInLibraryPanelMode() async throws {
        try await withWorkbenchInvalidationTestApp { app in
            app.indexing.selectedFolders = [URL(fileURLWithPath: "/Media/Show")]
            app.activateWorkbenchPanelMode(.testLibrary)

            #expect(app.library.completeLibraryStatus == .idle)
            #expect(!app.library.libraryNeedsReloadAfterIndexedMutation)

            app.library.hydrateCompleteLibraryAsync()

            #expect(!app.library.libraryNeedsReloadAfterIndexedMutation)
            #expect(app.library.completeLibraryStatus == .loading || app.library.completeLibraryStatus == .completed)
            await app.library.completeLibraryTask?.value
            #expect(app.library.completeLibraryStatus == .completed)
        }
    }

    @MainActor
    @Test
    func heldWorkbenchRoutePreservesKnownRouteAcrossMutationsUntilDeparture() async throws {
        try await withWorkbenchInvalidationTestApp { app in
            app.indexing.selectedFolders = [URL(fileURLWithPath: "/Media/Show")]
            app.library.completeLibraryFolderSummaries = [
                CompleteLibraryFolderSummaryPresentation(
                    folderPath: "/Media/Show",
                    folderTitle: "Show",
                    coverPath: nil,
                    coverRevision: nil,
                    episodeCount: 1
                )
            ]
            app.library.completeLibraryStatus = .completed

            let goneFolder = WorkbenchRoute.libraryFolder(folderPath: "/Media/Gone")
            let goneFileFolder = WorkbenchRoute.fileFolder(rootPath: "/Media/Gone")
            let goneFileFiles = WorkbenchRoute.fileFiles(rootPath: "/Media/Gone", folderPath: "/Media/Gone/Sub")

            // Without hold, removed routes read as unknown
            #expect(!app.workbenchLayout.route.isHeld(goneFolder))
            #expect(!app.workbenchLayout.route.isHeld(goneFileFolder))
            #expect(!app.workbenchLayout.route.isHeld(goneFileFiles))
            #expect(app.library.isLibraryFolderMissing("/Media/Gone", selectedFolders: app.indexing.selectedFolders))
            #expect(app.indexing.isRootFolderMissing("/Media/Gone"))

            // When held, active routes are protected from premature invalidation
            app.workbenchLayout.route.heldWorkbenchRoute = goneFolder
            #expect(app.workbenchLayout.route.isHeld(goneFolder))

            // Navigating away clears the hold and reconciles
            app.navigateWorkbench(to: .library)
            #expect(app.workbenchLayout.route.heldWorkbenchRoute == nil)
            #expect(!app.workbenchLayout.route.isHeld(goneFolder))
            #expect(app.library.isLibraryFolderMissing("/Media/Gone", selectedFolders: app.indexing.selectedFolders))
        }
    }

    @MainActor
    @Test
    func openingInvalidLibraryVideoStopsPlayerAndShowsNotInLibraryError() async throws {
        try await withWorkbenchInvalidationTestApp { app in
            let invalidVideo = LibraryVideo(
                videoPath: "/Media/Missing/Episode1.mp4",
                videoName: "Episode1.mp4",
                duration: 120.0,
                subtitlePath: "/Media/Missing/Episode1.srt",
                subtitleFormat: .srt
            )

            app.openLibraryVideo(invalidVideo)

            #expect(app.currentPlaybackItemLeftLibrary)
            #expect(app.playback.playbackStatus == .loadFailed)
            #expect(app.playback.errorMessages[.notInLibrary] != nil)
        }
    }

    @MainActor
    @Test
    func libraryFolderStaysHeldDuringFolderRemovalUntilDeparture() async throws {
        try await withWorkbenchInvalidationTestApp { app in
            let folderURL = URL(fileURLWithPath: "/Media/Show")
            app.indexing.selectedFolders = [folderURL]
            app.library.completeLibraryFolderSummaries = [
                CompleteLibraryFolderSummaryPresentation(
                    folderPath: "/Media/Show",
                    folderTitle: "Show",
                    coverPath: nil,
                    coverRevision: nil,
                    episodeCount: 1
                )
            ]
            app.library.completeLibraryStatus = .completed

            // User navigates to Level 2
            app.activateWorkbenchPanelMode(.testLibrary)
            app.navigateWorkbench(to: .libraryFolder(folderPath: "/Media/Show"))

            // Folder removal mutation finishes
            app.holdActiveWorkbenchRouteBeforeContentMutation()
            #expect(app.workbenchLayout.route.heldWorkbenchRoute == .libraryFolder(folderPath: "/Media/Show"))

            app.indexing.removeFolder(folderURL)
            app.clearSearchAndPlaybackState(under: folderURL)
            app.library.refreshLibrary()
            app.library.refreshCompleteLibrary()

            // Level 2 remains held: summaries preserved, route known
            let heldShowRoute = WorkbenchRoute.libraryFolder(folderPath: "/Media/Show")
            #expect(app.workbenchLayout.route.isHeld(heldShowRoute))
            #expect(app.library.completeLibraryFolderSummaries.contains { $0.folderPath == "/Media/Show" })
            #expect(app.library.libraryNeedsReloadAfterIndexedMutation)

            // Returning to Level 1 clears hold and cleanses summaries
            app.navigateWorkbench(to: .library)
            await app.library.completeLibraryTask?.value
            #expect(app.workbenchLayout.route.heldWorkbenchRoute == nil)
            #expect(!app.library.libraryNeedsReloadAfterIndexedMutation)
            #expect(app.library.completeLibraryFolderSummaries.isEmpty)
            #expect(!app.workbenchLayout.route.isHeld(heldShowRoute))
            #expect(app.library.isLibraryFolderMissing("/Media/Show", selectedFolders: app.indexing.selectedFolders))
        }
    }

    @MainActor
    @Test
    func workbenchSurfaceTransitionWaitsForStoreHydrationBeforeMarkingSurfaceReady() async throws {
        try await withWorkbenchInvalidationTestApp { app in
            app.indexing.selectedFolders = [URL(fileURLWithPath: "/Media/Show")]

            #expect(!app.isWorkbenchSurfaceReadyForPresentation(.recent(.videos)))
            #expect(!app.isWorkbenchSurfaceReadyForPresentation(.libraryRoot))
            #expect(!app.isWorkbenchSurfaceReadyForPresentation(.excerptOverview))

            await app.prepareWorkbenchSurfaceForPresentation(.recent(.videos))
            #expect(app.isWorkbenchSurfaceReadyForPresentation(.recent(.videos)))

            await app.prepareWorkbenchSurfaceForPresentation(.libraryRoot)
            #expect(app.isWorkbenchSurfaceReadyForPresentation(.libraryRoot))

            await app.prepareWorkbenchSurfaceForPresentation(.excerptOverview)
            #expect(app.isWorkbenchSurfaceReadyForPresentation(.excerptOverview))
        }
    }

    @Test("Playback overlay library playlist and command panel recent pages wait for readiness before presentation")
    @MainActor
    func playbackOverlayAndCommandPanelWaitForReadinessBeforePresentation() async throws {
        try await withWorkbenchInvalidationTestApp { app in
            let folderURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("PlaybackTransitionReady-\(UUID().uuidString)")
            app.indexing.selectedFolders = [folderURL]

            #expect(app.playback.isPlaybackCommandPanelPageReadyForPresentation(.root))
            #expect(app.playback.isPlaybackCommandPanelPageReadyForPresentation(.searchResults))
            #expect(!app.playback.isPlaybackCommandPanelPageReadyForPresentation(.recentVideos))
            #expect(!app.playback.isPlaybackCommandPanelPageReadyForPresentation(.recentExcerpts))

            await app.preparePlaybackCommandPanelPageForPresentation(.recentVideos)
            #expect(app.playback.isPlaybackCommandPanelPageReadyForPresentation(.recentVideos))

            await app.preparePlaybackCommandPanelPageForPresentation(.recentExcerpts)
            #expect(app.playback.isPlaybackCommandPanelPageReadyForPresentation(.recentExcerpts))

            let librarySession = app.makePlaybackLibrarySessionStore(
                folderPath: folderURL.path,
                initialVideoPath: folderURL.appendingPathComponent("Episode1.mkv").path
            )
            #expect(!librarySession.isReadyForPresentation)
            await librarySession.prepareForPresentation()
            #expect(librarySession.isReadyForPresentation)
        }
    }

    @Test("Cover-bearing surfaces require first-screen covers ready or run bounded prewarm before sync readiness")
    @MainActor
    func coverSurfacesRequireFirstScreenCoversOrBoundedPrewarmBeforeSyncReadiness() async throws {
        try await withWorkbenchInvalidationTestApp { app in
            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("CueSeekerPrewarmGateTests-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
            let folderCoverURL = tempDir.appendingPathComponent("folder.jpg")
            let episodeCoverURL = tempDir.appendingPathComponent("episode.jpg")
            let excerptCoverURL = tempDir.appendingPathComponent("excerpt.jpg")
            let missingCoverPath = tempDir.appendingPathComponent("missing.jpg").path
            try writeInvalidationTestJPEG(width: 64, height: 36, to: folderCoverURL)
            try writeInvalidationTestJPEG(width: 64, height: 36, to: episodeCoverURL)
            try writeInvalidationTestJPEG(width: 64, height: 36, to: excerptCoverURL)
            defer {
                try? FileManager.default.removeItem(at: tempDir)
            }

            let folderPath = "/Media/UncachedShow"
            let folderCoverKey = try #require(
                LibraryCoverImageKey.current(path: folderCoverURL.path, revision: "rev-folder")
            )
            let episodeCoverKey = try #require(
                LibraryCoverImageKey.current(path: episodeCoverURL.path, revision: "rev-ep1")
            )
            let excerptCoverKey = try #require(
                LibraryCoverImageKey.current(path: excerptCoverURL.path, revision: excerptCoverURL.path)
            )
            await LibraryCoverImagePipeline.shared.remove(path: folderCoverURL.path)
            await LibraryCoverImagePipeline.shared.remove(path: episodeCoverURL.path)
            await LibraryCoverImagePipeline.shared.remove(path: excerptCoverURL.path)
            await LibraryCoverImagePipeline.shared.remove(path: missingCoverPath)

            app.indexing.selectedFolders = [URL(fileURLWithPath: folderPath)]
            app.library.completeLibraryFolderSummaries = [
                CompleteLibraryFolderSummaryPresentation(
                    folderPath: folderPath,
                    folderTitle: "UncachedShow",
                    coverPath: folderCoverURL.path,
                    coverRevision: "rev-folder",
                    episodeCount: 1
                )
            ]
            app.library.completeLibraryStatus = .completed
            let episode = CompleteLibraryVideoPresentation(
                videoFileID: 1,
                subtitleFileID: 2,
                videoPath: "\(folderPath)/EP01.mkv",
                videoName: "EP01.mkv",
                fileSize: 1_024,
                videoCodec: "hevc",
                videoWidth: 1920,
                videoHeight: 1080,
                frameRate: 24,
                duration: 1_200,
                subtitlePath: "\(folderPath)/EP01.srt",
                subtitleFormat: .srt,
                displayTitle: "EP01",
                fileExtension: "mkv",
                episodeNumber: 1,
                positionMilliseconds: 0,
                playbackDuration: nil,
                startedAt: nil,
                completedAt: nil,
                historyUpdatedAt: nil,
                coverPath: episodeCoverURL.path,
                coverRevision: "rev-ep1"
            )
            app.library.completeLibraryFolderDetailsByPath[folderPath] = CompleteLibraryFolderDetailPresentation(
                folderPath: folderPath,
                folderTitle: "UncachedShow",
                videos: [episode],
                subtitleCount: 1
            )
            app.library.completeLibraryFolderDetailStatusesByPath[folderPath] = .completed
            app.library.testRecentWatchingItems = [
                RecentLibraryWatchingPresentation(
                    videoFileID: 1,
                    subtitleFileID: 2,
                    videoPath: episode.videoPath,
                    videoName: episode.videoName,
                    duration: episode.duration,
                    subtitlePath: episode.subtitlePath,
                    subtitleFormat: episode.subtitleFormat,
                    displayTitle: episode.displayTitle,
                    fileExtension: episode.fileExtension,
                    folderPath: folderPath,
                    folderTitle: "UncachedShow",
                    episodeNumber: 1,
                    positionMilliseconds: 60_000,
                    playbackDuration: 1_200,
                    startedAt: "2026-12-08T00:00:00Z",
                    completedAt: nil,
                    updatedAt: "2026-12-08T00:00:00Z",
                    coverPath: episodeCoverURL.path,
                    coverRevision: "rev-ep1"
                )
            ]
            app.library.testRecentWatchingStatus = .completed

            let createdList = try ExcerptDatabase(path: app.databaseURL).createExcerptList(
                name: "Uncached Excerpt",
                description: "",
                coverPath: excerptCoverURL.path
            )
            try SQLiteDatabase(path: app.databaseURL).execute(
                "UPDATE excerpt_lists SET recent_played_at = '2026-12-08T00:00:00Z' WHERE id = \(createdList.id);"
            )
            app.excerpt.loadListOverviewIfNeeded()
            await app.excerpt.listOverviewTask?.value

            let librarySession = app.makePlaybackLibrarySessionStore(
                folderPath: folderPath,
                initialVideoPath: episode.videoPath
            )

            // Lightweight data is in memory, but uncached covers must prevent bypassing bounded prewarm.
            #expect(!app.isWorkbenchSurfaceReadyForPresentation(.libraryRoot))
            #expect(!app.isWorkbenchSurfaceReadyForPresentation(.libraryFolder(folderPath: folderPath)))
            #expect(!app.isWorkbenchSurfaceReadyForPresentation(.recent(.videos)))
            #expect(!app.isWorkbenchSurfaceReadyForPresentation(.recent(.excerpts)))
            #expect(!app.isWorkbenchSurfaceReadyForPresentation(.excerptOverview))
            #expect(!app.isWorkbenchSurfaceReadyForPresentation(.excerptList(id: createdList.id)))
            #expect(!app.playback.isPlaybackCommandPanelPageReadyForPresentation(.recentVideos))
            #expect(!app.playback.isPlaybackCommandPanelPageReadyForPresentation(.recentExcerpts))
            #expect(!librarySession.isReadyForPresentation)

            // Running bounded prewarm decodes first-screen covers into memory cache and unlocks sync readiness.
            _ = await app.prepareWorkbenchSurfaceForPresentation(.libraryFolder(folderPath: folderPath))
            #expect(LibraryCoverImagePipeline.shared.cachedImage(for: folderCoverKey) != nil)
            #expect(LibraryCoverImagePipeline.shared.cachedImage(for: episodeCoverKey) != nil)
            #expect(app.isWorkbenchSurfaceReadyForPresentation(.libraryRoot))
            #expect(app.isWorkbenchSurfaceReadyForPresentation(.libraryFolder(folderPath: folderPath)))
            #expect(app.isWorkbenchSurfaceReadyForPresentation(.recent(.videos)))
            #expect(app.playback.isPlaybackCommandPanelPageReadyForPresentation(.recentVideos))
            #expect(librarySession.isReadyForPresentation)

            _ = await app.prepareWorkbenchSurfaceForPresentation(.excerptList(id: createdList.id))
            #expect(LibraryCoverImagePipeline.shared.cachedImage(for: excerptCoverKey) != nil)
            #expect(app.isWorkbenchSurfaceReadyForPresentation(.excerptList(id: createdList.id)))
            #expect(app.isWorkbenchSurfaceReadyForPresentation(.excerptOverview))
            #expect(app.isWorkbenchSurfaceReadyForPresentation(.recent(.excerpts)))
            #expect(app.playback.isPlaybackCommandPanelPageReadyForPresentation(.recentExcerpts))

            // Simulated LRU eviction drops sync readiness back to false so re-entry runs bounded prewarm again.
            await LibraryCoverImagePipeline.shared.remove(path: episodeCoverURL.path)
            #expect(!app.isWorkbenchSurfaceReadyForPresentation(.libraryFolder(folderPath: folderPath)))
            #expect(!librarySession.isReadyForPresentation)
            #expect(!app.playback.isPlaybackCommandPanelPageReadyForPresentation(.recentVideos))

            _ = await librarySession.prepareForPresentation()
            #expect(librarySession.isReadyForPresentation)

            await LibraryCoverImagePipeline.shared.remove(path: episodeCoverURL.path)
            _ = await app.preparePlaybackCommandPanelPageForPresentation(.recentVideos)
            #expect(app.playback.isPlaybackCommandPanelPageReadyForPresentation(.recentVideos))

            // Missing/unreadable cover fails cleanly during prewarm and is then marked ready without re-blocking.
            app.library.completeLibraryFolderSummaries = [
                CompleteLibraryFolderSummaryPresentation(
                    folderPath: folderPath,
                    folderTitle: "UncachedShow",
                    coverPath: missingCoverPath,
                    coverRevision: "rev-missing",
                    episodeCount: 1
                )
            ]
            #expect(!app.isWorkbenchSurfaceReadyForPresentation(.libraryRoot))
            _ = await app.prepareWorkbenchSurfaceForPresentation(.libraryRoot)
            #expect(app.isWorkbenchSurfaceReadyForPresentation(.libraryRoot))

            await LibraryCoverImagePipeline.shared.remove(path: folderCoverURL.path)
            await LibraryCoverImagePipeline.shared.remove(path: episodeCoverURL.path)
            await LibraryCoverImagePipeline.shared.remove(path: excerptCoverURL.path)
            await LibraryCoverImagePipeline.shared.remove(path: missingCoverPath)
        }
    }

    @MainActor
    @Test
    func backgroundAuxiliaryVideoMetadataMutationInvalidatesAndRefreshesFileTreeCache() async throws {
        try await withWorkbenchInvalidationTestApp { app in
            let rootURL = URL(fileURLWithPath: "/Media")
            let folderPath = "/Media/Show"
            let videoPath = "/Media/Show/EP01.mkv"
            let subtitlePath = "/Media/Show/EP01.ass"
            let databaseURL = app.databaseURL

            try SQLiteDatabase(path: databaseURL).execute(
                """
                INSERT INTO search_paths(id, type, path, created_at, updated_at)
                VALUES (1, 'local', '/Media', '2026-11-14T00:00:00Z', '2026-11-14T00:00:00Z');

                INSERT INTO library_root_folders(path, created_at, updated_at)
                VALUES ('/Media', '2026-11-14T00:00:00Z', '2026-11-14T00:00:00Z');

                INSERT INTO library_folders(id, library_id, relative_path)
                VALUES (10, 1, 'Show');

                INSERT INTO video_files(
                    id, library_id, folder_id, relative_path, path, video_name, file_size
                ) VALUES (
                    100, 1, 10, 'Show/EP01.mkv', '\(videoPath)', 'EP01.mkv', 831650000
                );

                INSERT INTO subtitle_files(
                    id, library_id, folder_id, relative_path, subtitle_path,
                    format, file_size, raw_cue_count, indexed_at
                ) VALUES (
                    200, 1, 10, 'Show/EP01.ass', '\(subtitlePath)',
                    'ass', 128400, 12, '2026-11-14T00:00:00Z'
                );

                INSERT INTO subtitle_video_matches(
                    subtitle_file_id, video_file_id, match_method, confidence, is_active
                ) VALUES (200, 100, 'same-directory-basename', 1.0, 1);

                INSERT INTO library_video_rows(
                    video_path, video_file_id, subtitle_file_id, video_name, duration,
                    subtitle_path, subtitle_format, folder_path, folder_title,
                    display_title, file_extension, folder_order, video_order, updated_at
                ) VALUES (
                    '\(videoPath)', 100, 200, 'EP01.mkv', NULL,
                    '\(subtitlePath)', 'ass', '\(folderPath)', 'Show',
                    'Show - 01', 'mkv', 0, 0, '2026-11-14T00:00:00Z'
                );
                """
            )
            app.indexing.selectedFolders = [rootURL]

            // Populate File page cache before video metadata enrichment runs
            app.library.loadFileObjects(folderPath: folderPath)
            let initialObjects = app.library.fileObjects(for: folderPath)
            #expect(initialObjects.count == 1)
            #expect(initialObjects[0].videoWidth == nil)
            #expect(initialObjects[0].videoCodec == nil)
            #expect(initialObjects[0].duration == nil)
            #expect(FileCardSubtitleFormatter.videoSubtitle(for: initialObjects[0]) == "831.65 MB")

            // Backfill video metadata in SQLite as background indexing does
            let libraryDB = try LibraryDatabase(path: databaseURL)
            try libraryDB.updateVideoMetadata(
                videoFile: URL(fileURLWithPath: videoPath),
                duration: 1422.0,
                videoWidth: 1920,
                videoHeight: 1080,
                frameRate: 23.976,
                videoCodec: "hevc",
                videoBitDepth: 10,
                videoPixelFormat: "yuv420p10le",
                containerFormat: "matroska",
                audioTracks: []
            )

            // Non-File route: finishing auxiliary-only index run must immediately invalidate cache
            let revisionBefore = app.library.fileTreeRevision
            app.navigateWorkbench(to: .library)
            app.indexing.finishIndexRun(
                SubtitleIndexingResult(),
                folders: [rootURL],
                auxiliaryFailures: [],
                refreshedAuxiliaryData: true,
                status: .completed(rootURL, SubtitleIndexingResult())
            )
            #expect(app.library.fileObjectsByFolderPath[folderPath] == nil)
            #expect(app.library.fileTreeRevision == revisionBefore + 1)

            // Reloading File objects reflects the enriched video metadata
            app.library.loadFileObjects(folderPath: folderPath)
            let refreshedObjects = app.library.fileObjects(for: folderPath)
            #expect(refreshedObjects.count == 1)
            #expect(
                FileCardSubtitleFormatter.videoSubtitle(for: refreshedObjects[0])
                    == "1080P  HEVC  23:42  831.65 MB"
            )

            // Active Level 3 File route defers until reappearance and then reloads fresh metadata
            try libraryDB.updateVideoMetadata(
                videoFile: URL(fileURLWithPath: videoPath),
                duration: 3930.0,
                videoWidth: 3840,
                videoHeight: 2160,
                frameRate: 24.0,
                videoCodec: "av1",
                videoBitDepth: 10,
                videoPixelFormat: "yuv420p10le",
                containerFormat: "matroska",
                audioTracks: []
            )
            app.navigateWorkbench(to: .fileFiles(rootPath: rootURL.mediaPath, folderPath: folderPath))
            app.indexing.finishIndexRun(
                SubtitleIndexingResult(),
                folders: [rootURL],
                auxiliaryFailures: [],
                refreshedAuxiliaryData: true,
                status: .completed(rootURL, SubtitleIndexingResult())
            )
            #expect(app.library.fileNeedsReloadAfterIndexedMutation)

            app.navigateWorkbench(to: .fileFolder(rootPath: rootURL.mediaPath))
            #expect(!app.library.fileNeedsReloadAfterIndexedMutation)
            #expect(app.library.fileObjectsByFolderPath[folderPath] == nil)

            app.library.hydrateFileObjectsAsync(folderPath: folderPath)
            await app.library.fileObjectTasks[URL.fromMediaPath(folderPath).mediaPath]?.value
            #expect(
                FileCardSubtitleFormatter.videoSubtitle(for: app.library.fileObjects(for: folderPath)[0])
                    == "4K  AV1  01:05:30  831.65 MB"
            )
        }
    }
}

@MainActor
private func withWorkbenchInvalidationTestApp(
    _ body: @MainActor (AppCoordinator) async throws -> Void
) async throws {
    let suiteName = "WorkbenchInvalidationTestApp-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let databaseURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("WorkbenchInvalidationTestApp-\(UUID().uuidString)")
        .appendingPathExtension("sqlite")
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        removeTemporaryDatabase(at: databaseURL)
        try? FileManager.default.removeItem(atPath: databaseURL.path + "-wal")
        try? FileManager.default.removeItem(atPath: databaseURL.path + "-shm")
    }

    _ = NSApplication.shared
    let app = AppCoordinator(userDefaults: userDefaults, databaseURL: databaseURL)
    try await body(app)
}

private func writeInvalidationTestJPEG(width: Int, height: Int, to url: URL) throws {
    let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try #require(
        CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    )
    context.setFillColor(red: 0.22, green: 0.44, blue: 0.78, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let image = try #require(context.makeImage())
    let destination = try #require(
        CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
    )
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
}
