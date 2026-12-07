import Foundation
import AppKit
import Darwin
import ImageIO
import Testing
import UniformTypeIdentifiers
import CueSeekerCore
@testable import CueSeekerApp

@MainActor
@Test
func appStartupDoesNotRunDatabaseMaintenanceWhenIdle() async throws {
    let suiteName = "CueSeekerAppStartupTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let databaseURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerAppStartupTests-\(UUID().uuidString)")
        .appendingPathExtension("sqlite")
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        removeTemporaryDatabase(at: databaseURL)
        try? FileManager.default.removeItem(atPath: databaseURL.path + "-wal")
        try? FileManager.default.removeItem(atPath: databaseURL.path + "-shm")
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    let preparedDatabase = try IndexingDatabase(path: databaseURL)
    try preparedDatabase.replaceEntries(
        subtitleFile: URL(fileURLWithPath: "/Media/Startup.srt"),
        videoFile: URL(fileURLWithPath: "/Media/Startup.mkv"),
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:02,000",
                startMilliseconds: 1_000,
                endMilliseconds: 2_000,
                text: "startup search should stay available"
            )
        ]
    )
    #expect(try SearchDatabase(path: databaseURL).searchResultCount("startup") == 1)

    _ = NSApplication.shared
    let app = AppCoordinator(userDefaults: userDefaults, databaseURL: databaseURL)

    #expect(try #require(app.search.database).searchResultCount("startup") == 1)
    #expect(app.indexing.databaseStorageStats == nil)
}

@MainActor
@Test
func explicitIndexFolderKeepsSearchAndLibraryReady() async throws {
    let suiteName = "CueSeekerAppExplicitIndexTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let fixtureRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerAppExplicitIndexTests-\(UUID().uuidString)", isDirectory: true)
    let databaseURL = fixtureRoot
        .appendingPathComponent("CueSeekerAppExplicitIndexTests")
        .appendingPathExtension("sqlite")
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        try? FileManager.default.removeItem(at: fixtureRoot)
    }

    try FileManager.default.createDirectory(
        at: fixtureRoot,
        withIntermediateDirectories: true
    )
    try """
    1
    00:00:01,000 --> 00:00:02,000
    explicit indexing keeps search ready

    """.write(
        to: fixtureRoot.appendingPathComponent("Episode.srt"),
        atomically: true,
        encoding: .utf8
    )
    #expect(FileManager.default.createFile(
        atPath: fixtureRoot.appendingPathComponent("Episode.mkv").path,
        contents: Data()
    ))

    _ = NSApplication.shared
    let app = AppCoordinator(userDefaults: userDefaults, databaseURL: databaseURL)

    app.addFolder(fixtureRoot)
    await app.tasks.waitUntilIdle()
    await app.library.libraryTask?.value
    await app.indexing.databaseStorageStatsTask?.value

    let page = try #require(app.search.database).searchVisiblePage(
        "explicit",
        limit: 10,
        cursor: .start,
        under: [fixtureRoot]
    )
    #expect(page.results.count == 1)
    #expect(page.results[0].content == "explicit indexing keeps search ready")
    #expect(page.fileSummaries.count == 1)
    #expect(app.library.libraryVideos.count == 1)
    #expect(app.library.libraryFolderGroups.count == 1)
    #expect(app.indexing.databaseStorageStats != nil)
}

@MainActor
@Test
func libraryAndRecentStartupSkipDisplayCoverBackfillUnrelatedConnectionsAndQueries() async throws {
    let suiteName = "CueSeekerLazyStartupTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let fixtureRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerLazyStartupTests-\(UUID().uuidString)", isDirectory: true)
    let mediaDirectory = fixtureRoot.appendingPathComponent("Media", isDirectory: true)
    let databaseURL = fixtureRoot.appendingPathComponent("CueSeeker.sqlite")
    let masterURL = fixtureRoot
        .appendingPathComponent("Covers/Videos", isDirectory: true)
        .appendingPathComponent("legacy-master.jpg")
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        try? FileManager.default.removeItem(at: fixtureRoot)
    }

    try FileManager.default.createDirectory(at: mediaDirectory, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(
        at: masterURL.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    let subtitleURL = mediaDirectory.appendingPathComponent("Episode 1.srt")
    let videoURL = mediaDirectory.appendingPathComponent("Episode 1.mkv")
    try Data("subtitle".utf8).write(to: subtitleURL)
    try Data("not-a-video".utf8).write(to: videoURL)
    try writeStartupTestJPEG(width: 1_440, height: 1_080, to: masterURL)

    let candidateVideoFileID: Int64 = try {
        try DatabaseBootstrap.prepare(at: databaseURL)
        let preparedDatabase = try IndexingDatabase(path: databaseURL)
        let preparedLibraryDatabase = try LibraryDatabase(path: databaseURL)
        let preparedCoverDatabase = try LibraryCoverDatabase(path: databaseURL)
        let preparedExcerptDatabase = try ExcerptDatabase(path: databaseURL)
        try preparedDatabase.replaceEntries(
            subtitleFile: subtitleURL,
            videoFile: videoURL,
            entries: [
                SubtitleEntry(
                    sequenceNumber: 1,
                    startTimecode: "00:00:01,000",
                    endTimecode: "00:00:02,000",
                    startMilliseconds: 1_000,
                    endMilliseconds: 2_000,
                    text: "lazy startup search and excerpt line"
                )
            ]
        )
        try preparedLibraryDatabase.refreshPresentationAfterIndexedContentChange()
        try preparedLibraryDatabase.upsertLibraryPlaybackHistory(
            videoFile: videoURL,
            positionMilliseconds: 1_000,
            duration: 100
        )
        let candidate = try #require(
            try preparedCoverDatabase.libraryCoverEligibleVideos(under: [mediaDirectory]).first
        )
        try preparedCoverDatabase.upsertLibraryVideoCover(
            videoFileID: candidate.videoFileID,
            masterCoverPath: masterURL.path,
            sourceTimeMilliseconds: 1_000,
            score: 80,
            algorithmVersion: 1,
            generatedFileSize: candidate.fileSize,
            generatedDuration: candidate.duration,
            status: .generated,
            errorMessage: nil
        )
        _ = try preparedExcerptDatabase.createExcerptList(name: "Saved List")
        return candidate.videoFileID
    }()

    userDefaults.set([mediaDirectory.path], forKey: "selectedFolderPaths")
    _ = NSApplication.shared

    for mode in [WorkbenchPanelMode.testLibrary, WorkbenchPanelMode.recentWatching] {
        userDefaults.set(mode.rawValue, forKey: "workbenchPanelMode")
        let baselineFDs = openFileDescriptorCount(for: databaseURL)
        let app = AppCoordinator(userDefaults: userDefaults, databaseURL: databaseURL)

        // Only TaskRecordDatabase + LibraryDatabase should be open at init (2 connections).
        let startupFDs = openFileDescriptorCount(for: databaseURL) - baselineFDs
        #expect(startupFDs == 2)
        #expect(app.search.emptySearchFacetDistribution == nil)
        #expect(!app.excerpt.hasLoadedListOverview)
        #expect(app.excerpt.activeListID == nil)
        #expect(app.excerpt.listOverviewTask == nil)
        #expect(app.library.completeLibraryTask == nil)
        #expect(app.library.testRecentWatchingTask == nil)

        // Hydrating Recent and Library must NOT trigger legacy display cover backfill.
        app.library.hydrateTestRecentWatchingAsync()
        app.library.hydrateCompleteLibraryAsync()
        await app.library.testRecentWatchingTask?.value
        await app.library.completeLibraryTask?.value
        #expect(app.library.testRecentWatchingItems.count == 1)
        #expect(app.library.completeLibraryFolderSummaries.count == 1)
        #expect(openFileDescriptorCount(for: databaseURL) - baselineFDs == 2)

        // Pre-rename cover adoption skips in O(1) without opening ExcerptDatabase when Shiori dir is absent.
        AppCoordinator.adoptPreRenameExcerptCoversIfNeeded(
            coverDirectory: app.library.libraryCoverDirectory,
            databaseURL: databaseURL,
            isDatabaseBootstrapped: app.isDatabaseBootstrapped
        )
        #expect(openFileDescriptorCount(for: databaseURL) - baselineFDs == 2)

        // On-demand access transparently opens each module's connection and preserves behavior.
        #expect(
            try app.library.libraryCoverDatabase?.libraryVideoCover(forVideoFileID: candidateVideoFileID)?
                .displayCoverPath == nil
        )
        #expect(try #require(app.search.database).searchResultCount("lazy") == 1)
        app.navigateWorkbench(to: .search)
        #expect(app.search.emptySearchFacetDistribution != nil)
        await app.excerpt.listOverviewTask?.value
        #expect(app.excerpt.hasLoadedListOverview)
        #expect(app.excerpt.saveDestinations.map(\.title) == ["Saved List"])
        #expect(app.library.indexedContentDatabase != nil)
        #expect(app.playback.playbackSubtitleDatabase != nil)
        #expect(app.cueContentDatabase != nil)
        #expect(app.indexing.indexingDatabase != nil)
        #expect(app.indexing.libraryDatabase != nil)
        #expect(app.indexing.libraryCoverDatabase != nil)
        #expect(app.playback.libraryDatabase != nil)
    }
}

@MainActor
@Test
func earlyInitialLaunchPreparationReusesCompletedOrInFlightWorkAndCancelsOnURLScheme() async throws {
    let suiteName = "CueSeekerEarlyLaunchPrepTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let fixtureRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerEarlyLaunchPrepTests-\(UUID().uuidString)", isDirectory: true)
    let mediaDirectory = fixtureRoot.appendingPathComponent("Media", isDirectory: true)
    let databaseURL = fixtureRoot.appendingPathComponent("CueSeeker.sqlite")
    let coverURL = fixtureRoot
        .appendingPathComponent("Covers/Display/v1", isDirectory: true)
        .appendingPathComponent("ep1.jpg")
    defer {
        DebugInteractionLatencyProbe.reset()
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        try? FileManager.default.removeItem(at: fixtureRoot)
    }

    try FileManager.default.createDirectory(at: mediaDirectory, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(
        at: coverURL.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    let subtitleURL = mediaDirectory.appendingPathComponent("Episode 1.srt")
    let videoURL = mediaDirectory.appendingPathComponent("Episode 1.mkv")
    try Data("subtitle".utf8).write(to: subtitleURL)
    try Data("not-a-video".utf8).write(to: videoURL)
    try writeStartupTestJPEG(width: 512, height: 288, to: coverURL)

    try DatabaseBootstrap.prepare(at: databaseURL)
    let indexingDB = try IndexingDatabase(path: databaseURL)
    let libraryDB = try LibraryDatabase(path: databaseURL)
    let coverDB = try LibraryCoverDatabase(path: databaseURL)
    try indexingDB.replaceEntries(
        subtitleFile: subtitleURL,
        videoFile: videoURL,
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:02,000",
                startMilliseconds: 1_000,
                endMilliseconds: 2_000,
                text: "early launch reuse cue"
            )
        ]
    )
    try libraryDB.refreshPresentationAfterIndexedContentChange()
    let candidate = try #require(try coverDB.libraryCoverEligibleVideos(under: [mediaDirectory]).first)
    try coverDB.upsertLibraryVideoCover(
        videoFileID: candidate.videoFileID,
        masterCoverPath: coverURL.path,
        displayCoverPath: coverURL.path,
        displayProfileVersion: LibraryCoverDisplayProfileVersion.current,
        sourceTimeMilliseconds: 1_000,
        score: 90,
        algorithmVersion: 1,
        generatedFileSize: candidate.fileSize,
        generatedDuration: candidate.duration,
        status: .generated,
        errorMessage: nil
    )
    try libraryDB.refreshPresentationAfterIndexedContentChange()
    await LibraryCoverImagePipeline.shared.removeAll()

    userDefaults.set([mediaDirectory.path], forKey: "selectedFolderPaths")
    userDefaults.set(WorkbenchPanelMode.testLibrary.rawValue, forKey: "workbenchPanelMode")
    _ = NSApplication.shared

    // 1. Initial window frame honors screen visibleFrame with minimum floor and falls back cleanly.
    let screenFrame = AppDelegate.resolvedInitialMainWindowFrame(
        visibleFrame: NSRect(x: 40, y: 20, width: 1_440, height: 900)
    )
    #expect(screenFrame == NSRect(x: 40, y: 20, width: 1_440, height: 900))
    let clampedSmallFrame = AppDelegate.resolvedInitialMainWindowFrame(
        visibleFrame: NSRect(x: 0, y: 0, width: 320, height: 240)
    )
    #expect(clampedSmallFrame.width == AppShellLayout.minimumWindowWidth)
    #expect(clampedSmallFrame.height == AppShellLayout.minimumWindowHeight)
    let fallbackFrame = AppDelegate.resolvedInitialMainWindowFrame(visibleFrame: nil)
    #expect(fallbackFrame.size == NSSize(width: AppShellLayout.defaultWindowWidth, height: 720))

    // 2. Completed early launch prep makes surface immediately ready and fires first-screen settled hook.
    let completedApp = AppCoordinator(userDefaults: userDefaults, databaseURL: databaseURL)
    var settledCallbackCount = 0
    completedApp.onInitialFirstScreenSettled = {
        settledCallbackCount += 1
    }
    completedApp.beginInitialLaunchPreparation(windowSize: CGSize(width: 1_440, height: 900))
    if case .inFlight(_, let task) = completedApp.initialLaunchPreparation { _ = await task.value }
    #expect(completedApp.isWorkbenchSurfaceReadyForPresentation(.libraryRoot))
    #expect(completedApp.hasInitialLaunchPreparation(for: .libraryRoot))

    let tracker = SurfacePresentationTransitionTracker<WorkbenchPresentedSurface>()
    var immediateReadyCalled = false
    tracker.schedulePreparationIfNeeded(
        for: .libraryRoot,
        domain: "workbench",
        readyTrigger: "surface_ready",
        asyncTrigger: "async_prepare",
        diagnosticLabel: { $0?.diagnosticLabel ?? "none" },
        isReady: completedApp.isWorkbenchSurfaceReadyForPresentation,
        cachedCoverStats: completedApp.cachedFirstScreenCoverStats,
        preservesInFlightPrewarm: completedApp.hasInitialLaunchPreparation,
        consumePreparedMetrics: completedApp.consumeCompletedInitialLaunchPreparation,
        prepare: completedApp.prepareWorkbenchSurfaceForPresentation,
        onImmediateReady: { immediateReadyCalled = true },
        onPrepared: {},
        onPresentationCommitted: { completedApp.notifyInitialFirstScreenCommitted(coverStats: $0) }
    )
    #expect(immediateReadyCalled)
    #expect(!completedApp.hasInitialLaunchPreparation(for: .libraryRoot))
    try await Task.sleep(nanoseconds: 50_000_000)
    #expect(settledCallbackCount == 1)

    // 3. In-flight early launch prep is seamlessly reused without double hydration.
    await LibraryCoverImagePipeline.shared.removeAll()
    let inFlightApp = AppCoordinator(userDefaults: userDefaults, databaseURL: databaseURL)
    inFlightApp.beginInitialLaunchPreparation(windowSize: CGSize(width: 1_440, height: 900))
    #expect(inFlightApp.hasInitialLaunchPreparation(for: .libraryRoot))
    let adopted = await inFlightApp.prepareWorkbenchSurfaceForPresentation(.libraryRoot)
    #expect(inFlightApp.library.completeLibraryRevision == 1)
    #expect(adopted.coverStats.totalCount == 1)
    #expect(!inFlightApp.hasInitialLaunchPreparation(for: .libraryRoot))

    // 4. URL Scheme deep link cancels early launch prep and routes directly to target.
    await LibraryCoverImagePipeline.shared.removeAll()
    let deepLinkApp = AppCoordinator(userDefaults: userDefaults, databaseURL: databaseURL)
    deepLinkApp.beginInitialLaunchPreparation(windowSize: CGSize(width: 1_440, height: 900))
    #expect(deepLinkApp.hasInitialLaunchPreparation(for: .libraryRoot))
    deepLinkApp.handleURLSchemeURLString("cueseeker://search?q=reuse")
    #expect(deepLinkApp.initialLaunchPreparation == nil)
    #expect(!deepLinkApp.hasInitialLaunchPreparation(for: .libraryRoot))
    #expect(deepLinkApp.workbenchLayout.currentRoute == .search)
    #expect(deepLinkApp.search.emptySearchFacetDistribution != nil)
    await deepLinkApp.search.searchTask?.value
    #expect(deepLinkApp.search.searchResults.count == 1)
}

private func openFileDescriptorCount(for fileURL: URL) -> Int {
    let expectedPath = fileURL.standardizedFileURL.resolvingSymlinksInPath().path
    var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
    var count = 0
    for fd: Int32 in 0..<512 {
        if fcntl(fd, F_GETPATH, &buffer) != -1 {
            let path = URL(fileURLWithPath: String(cString: buffer))
                .standardizedFileURL
                .resolvingSymlinksInPath()
                .path
            if path == expectedPath {
                count += 1
            }
        }
    }
    return count
}

@MainActor
@Test
func cancelDatabaseReadsResetsLibraryLoadingStates() throws {
    let suiteName = "CueSeekerLibraryCancelTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let databaseURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerLibraryCancelTests-\(UUID().uuidString)")
        .appendingPathExtension("sqlite")
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        removeTemporaryDatabase(at: databaseURL)
        try? FileManager.default.removeItem(atPath: databaseURL.path + "-wal")
        try? FileManager.default.removeItem(atPath: databaseURL.path + "-shm")
    }

    _ = NSApplication.shared
    let app = AppCoordinator(userDefaults: userDefaults, databaseURL: databaseURL)
    app.library.recentWatchingStatus = .loading
    app.library.testRecentWatchingStatus = .loading
    app.library.completeLibraryStatus = .loading

    app.library.cancelDatabaseReadTasksBeforeIndexing()

    #expect(app.library.recentWatchingStatus == .idle)
    #expect(app.library.testRecentWatchingStatus == .idle)
    #expect(app.library.completeLibraryStatus == .idle)
    #expect(app.canCompactDatabase)
}

private func writeStartupTestJPEG(width: Int, height: Int, to url: URL) throws {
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
    context.setFillColor(red: 0.12, green: 0.42, blue: 0.78, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let image = try #require(context.makeImage())
    let destination = try #require(
        CGImageDestinationCreateWithURL(
            url as CFURL,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        )
    )
    CGImageDestinationAddImage(
        destination,
        image,
        [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary
    )
    #expect(CGImageDestinationFinalize(destination))
}
