import Combine
@testable import CueSeekerCore
@testable import CueSeekerPlayback
import Foundation
import Testing
@testable import CueSeekerApp

@MainActor
@Test
func timelineInteractionStateDoesNotInvalidatePlaybackStore() {
    withTemporaryUserDefaults { userDefaults in
        let store = PlaybackStore(userDefaults: userDefaults)
        var playbackStoreInvalidations = 0
        var timelineInvalidations = 0
        var scrubTimeInvalidations = 0

        let playbackStoreCancellable = store.objectWillChange.sink {
            playbackStoreInvalidations += 1
        }
        let timelineCancellable = store.timeline.objectWillChange.sink {
            timelineInvalidations += 1
        }
        let scrubTimeCancellable = store.timeline.scrubTimeStore.objectWillChange.sink {
            scrubTimeInvalidations += 1
        }

        store.isTimelineScrubbing = true
        store.timelineScrubTime = 12.5

        #expect(playbackStoreInvalidations == 0)
        #expect(timelineInvalidations == 1)
        #expect(scrubTimeInvalidations == 1)
        #expect(store.isTimelineScrubbing)
        #expect(store.timelineScrubTime == 12.5)

        withExtendedLifetime(playbackStoreCancellable) {}
        withExtendedLifetime(timelineCancellable) {}
        withExtendedLifetime(scrubTimeCancellable) {}
    }
}

@MainActor
@Test
func playbackStoreOpensPlaylistOverlayAtLogicalPlayingItem() throws {
    let suiteName = "CueSeekerPlaylistPositionTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
    }
    let targetOrdinal = 73
    var requestedOrdinals: [Int] = []
    let source = PlaybackPlaylistSource(kind: .search, totalCount: 100) {
        ordinal in
        requestedOrdinals.append(ordinal)
        guard ordinal >= 0, ordinal < 100 else {
            return nil
        }
        return PlaybackPlaylistItem(
            searchResult: SubtitleSearchResult(
                entryID: Int64(1_000 + ordinal),
                subtitlePath: "/subtitle/\(ordinal).srt",
                subtitleFormat: .srt,
                videoPath: "/video/\(ordinal).mkv",
                videoName: "\(ordinal).mkv",
                startMilliseconds: ordinal * 1_000,
                endMilliseconds: ordinal * 1_000 + 500,
                content: "cue-\(ordinal)",
                cueLines: ["cue-\(ordinal)"]
            ),
            ordinal: ordinal
        )
    }
    let store = PlaybackStore(userDefaults: userDefaults)
    store.setPlaylistSource(source)
    #expect(store.setPlaylistPosition(
        itemIdentity: .search(Int64(1_000 + targetOrdinal)),
        ordinal: targetOrdinal
    ))

    let session = try #require(store.beginSubtitleFocusSession(
        openSnapshot: PlaybackSubtitleFocusOpenSnapshot(
            source: SubtitleFocusSourceIdentity(
                videoPath: "/video/\(targetOrdinal).mkv",
                subtitlePath: "/subtitle/\(targetOrdinal).srt",
                subtitleFormat: .srt
            ),
            timestampMilliseconds: targetOrdinal * 1_000,
            wasPlaying: false
        )
    ))

    #expect(session.playlistWindow?.selectedOrdinal == targetOrdinal)
    #expect(session.playlistWindow?.selectedItemIdentity
        == .search(Int64(1_000 + targetOrdinal)))
    #expect(session.selectedModule == .playlist)
    #expect(requestedOrdinals == [targetOrdinal, targetOrdinal])
    store.releaseSubtitleFocusSession(session)
}

@MainActor
@Test
func playbackStoreUsesTheLibrarySessionStoreAsTheMediaPlaylistSource() throws {
    let suiteName = "CueSeekerMediaPlaylistTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
    }
    let store = PlaybackStore(userDefaults: userDefaults)
    let library = LibraryStore()
    let openSnapshot = PlaybackSubtitleFocusOpenSnapshot(
        source: SubtitleFocusSourceIdentity(
            videoPath: "/video/current.mkv",
            subtitlePath: "/subtitle/current.srt",
            subtitleFormat: .srt
        ),
        timestampMilliseconds: 1_000,
        wasPlaying: false
    )

    let libraryStore = PlaybackLibrarySessionStore(
        libraryStore: library,
        folderPath: "/video"
    )
    let librarySession = try #require(store.beginSubtitleFocusSession(
        openSnapshot: openSnapshot,
        libraryStore: libraryStore
    ))
    #expect(librarySession.availableModules == [.current, .playlist, .collage])
    #expect(librarySession.selectedModule == .current)
    #expect(librarySession.libraryStore === libraryStore)
    store.releaseSubtitleFocusSession(librarySession)
}

@MainActor
@Test
func playbackStoreErrorBannerLifecycleUpdatesImmediately() {
    withTemporaryUserDefaults { userDefaults in
        let store = PlaybackStore(userDefaults: userDefaults)
        #expect(store.errorMessages.isEmpty)

        store.showError("Not in library", on: .notInLibrary)
        #expect(store.errorMessages[.notInLibrary] == "Not in library")

        store.showError("Video load failed", on: .video)
        #expect(store.errorMessages[.video] == "Video load failed")
        #expect(store.errorMessages[.notInLibrary] == "Not in library")

        store.clearError(on: .notInLibrary)
        #expect(store.errorMessages[.notInLibrary] == nil)
        #expect(store.errorMessages[.video] == "Video load failed")

        store.clearAllErrors()
        #expect(store.errorMessages.isEmpty)
    }
}

private func withTemporaryUserDefaults(_ body: (UserDefaults) -> Void) {
    let suiteName = "CueSeekerAppTests-\(UUID().uuidString)"
    let userDefaults = UserDefaults.temporary(suiteName: suiteName)!
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
    }

    body(userDefaults)
}


@MainActor
@Test
func appCoordinatorSubtitleAvailabilityAndErrorBannerDistinguishReadableCachedRemoteAndStaleFailures() throws {
    let suiteName = "CueSeekerSubtitleErrorBannerTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent(suiteName, isDirectory: true)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    let databaseURL = tempDir.appendingPathComponent("CueSeeker.sqlite")
    let remoteCachedURL = try #require(URL(string: "http://nas.local:5244/dav/\(suiteName)/Episode01.ass"))
    defer {
        WebDAVSubtitleCache.shared.removeCachedSubtitle(for: remoteCachedURL)
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        removeTemporaryDatabase(at: databaseURL)
        try? FileManager.default.removeItem(at: tempDir)
    }

    let app = AppCoordinator(userDefaults: userDefaults, databaseURL: databaseURL)
    let videoURL = tempDir.appendingPathComponent("Episode01.mkv")
    let missingSubtitleURL = tempDir.appendingPathComponent("MissingEpisode01.ass")

    // 1. Missing local subtitle immediately shows top-left subtitle error banner and returns nil.
    let missingResolved = app.playback.loadablePlaybackSubtitleSource(
        PlaybackSubtitleSource(url: missingSubtitleURL, format: .ass, matchedVideoURL: videoURL)
    )
    #expect(missingResolved == nil)
    #expect(app.playback.errorMessages[.subtitle]?.contains(missingSubtitleURL.mediaPath) == true)

    // 2. Cached remote WebDAV subtitle passes ensureSubtitleAvailable, clears previous subtitle error, and returns source.
    _ = try WebDAVSubtitleCache.shared.storeSubtitleData(Data("[Script Info]\n".utf8), for: remoteCachedURL)
    #expect(WebDAVSubtitleCache.shared.ensureSubtitleAvailable(for: remoteCachedURL))
    let cachedRemoteSource = PlaybackSubtitleSource(url: remoteCachedURL, format: .ass, matchedVideoURL: videoURL)
    let remoteResolved = app.playback.loadablePlaybackSubtitleSource(cachedRemoteSource)
    #expect(remoteResolved?.url == remoteCachedURL)
    #expect(app.playback.errorMessages[.subtitle] == nil)

    // 3. Renderer source-load failure shows error only when URL matches currentPlaybackSubtitlePath (stale failures ignored).
    let activePath = tempDir.appendingPathComponent("ActiveCorrupt.ass").path
    let staleURL = tempDir.appendingPathComponent("StaleReplaced.ass")
    app.playback.playbackSubtitle = VideoSubtitle(
        subtitleFileID: 1,
        subtitlePath: activePath,
        format: .ass
    )
    app.playback.handleSubtitleSourceLoadFailure(staleURL)
    #expect(app.playback.errorMessages[.subtitle] == nil)

    app.playback.handleSubtitleSourceLoadFailure(URL(fileURLWithPath: activePath))
    #expect(app.playback.errorMessages[.subtitle]?.contains(activePath) == true)
}

@MainActor
@Test
func appCoordinatorReusesSingleSubtitleRenderCacheReaderAcrossEpisodesAndResolvesExpectedVideoSize() async throws {
    let suiteName = "CueSeekerAppRenderCacheReuseTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent(suiteName, isDirectory: true)
    let mediaDir = tempDir.appendingPathComponent("Season1", isDirectory: true)
    try FileManager.default.createDirectory(at: mediaDir, withIntermediateDirectories: true)
    let databaseURL = tempDir.appendingPathComponent("CueSeeker.sqlite")
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        removeTemporaryDatabase(at: databaseURL)
        try? FileManager.default.removeItem(at: tempDir)
    }

    let episodeSpecs: [(name: String, width: Int, height: Int, codec: String)] = [
        ("Episode01", 1920, 1080, "h264"),
        ("Episode02", 1920, 800, "hevc"),
        ("Episode03", 1280, 720, "av1")
    ]
    var episodePairs: [(videoURL: URL, subtitleURL: URL, width: Int, height: Int, codec: String)] = []
    for (idx, spec) in episodeSpecs.enumerated() {
        let videoURL = mediaDir.appendingPathComponent("\(spec.name).mkv")
        let subtitleURL = mediaDir.appendingPathComponent("\(spec.name).ass")
        try Data("video-\(idx)".utf8).write(to: videoURL)
        let assScript = """
        [Script Info]
        ScriptType: v4.00+
        PlayResX: \(spec.width)
        PlayResY: \(spec.height)

        [V4+ Styles]
        Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
        Style: Default,Helvetica,38,&H00FFFFFF,&H000000FF,&H00000000,&H64000000,0,0,0,0,100,100,0,0,1,2,1,2,20,20,24,1

        [Events]
        Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
        Dialogue: 0,0:00:00.20,0:00:03.50,Default,,0,0,0,,Episode \(idx + 1) Opening Cue
        """
        try Data(assScript.utf8).write(to: subtitleURL)
        episodePairs.append((videoURL, subtitleURL, spec.width, spec.height, spec.codec))
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    do {
        let indexingDB = try IndexingDatabase(path: databaseURL)
        let indexResult = try SubtitleIndexer().index(folder: mediaDir, into: indexingDB)
        #expect(indexResult.indexedSubtitleFiles == 3)
        #expect(indexResult.failedFiles.isEmpty)

        let libraryDB = try LibraryDatabase(path: databaseURL)
        for pair in episodePairs {
            try libraryDB.updateVideoMetadata(
                videoFile: pair.videoURL,
                duration: 120.0,
                videoWidth: pair.width,
                videoHeight: pair.height,
                frameRate: 24.0,
                videoCodec: pair.codec,
                audioTracks: []
            )
        }
    }

    let app = AppCoordinator(userDefaults: userDefaults, databaseURL: databaseURL)

    let renderContainer = PlaybackRenderContainerView()
    renderContainer.frame = CGRect(x: 0, y: 0, width: 640, height: 360)

    for pair in episodePairs {
        let openMetadata = app.playback.resolvedOpenVideoPlaybackMetadata(forVideoPath: pair.videoURL.path)
        #expect(openMetadata.codec == pair.codec)
        #expect(openMetadata.expectedVideoSize == CGSize(width: pair.width, height: pair.height))

        let source = try #require(
            app.playback.playbackSubtitleSource(
                forSubtitleFile: pair.subtitleURL,
                format: .ass,
                videoPath: pair.videoURL.path,
                startingAtMilliseconds: 500,
                fallbackEndMilliseconds: 3_500
            )
        )
        let provider = try #require(source.renderCacheProvider)
        let reader = try #require(provider as? PlaybackSubtitleRenderCacheReader)
        let expectedReader = try #require(app.playback.playbackSubtitleRenderCacheReader)
        #expect(provider.cacheScopeID == expectedReader.cacheScopeID)
        #expect(reader.cacheScopeID == expectedReader.cacheScopeID)

        _ = renderContainer.commitSubtitlePresentation(
            source: source,
            videoSize: CGSize(width: pair.width, height: pair.height),
            milliseconds: 500,
            isVisible: true
        )
        let deadline = Date().addingTimeInterval(3.0)
        while renderContainer.currentASSSubtitleFrame()?.surface == nil && Date() < deadline {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        #expect(renderContainer.currentASSSubtitleFrame()?.surface != nil)
    }
}

@MainActor
@Test
func playbackSubtitleMenuSelectionAppliesAfterMenuDismissal() throws {
    let suiteName = "CueSeekerSubtitleMenuSelectionTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent(suiteName, isDirectory: true)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    let databaseURL = tempDir.appendingPathComponent("CueSeeker.sqlite")
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        removeTemporaryDatabase(at: databaseURL)
        try? FileManager.default.removeItem(at: tempDir)
    }

    let videoURL = tempDir.appendingPathComponent("Episode01.mkv")
    let sub1URL = tempDir.appendingPathComponent("Episode01.sc.srt")
    let sub2URL = tempDir.appendingPathComponent("Episode01.jp.srt")
    let srtBody = Data("1\n00:00:00,500 --> 00:00:02,000\nHello\n".utf8)
    try srtBody.write(to: sub1URL)
    try srtBody.write(to: sub2URL)

    let sub1 = VideoSubtitle(subtitleFileID: 101, subtitlePath: sub1URL.path, format: .srt)
    let sub2 = VideoSubtitle(subtitleFileID: 102, subtitlePath: sub2URL.path, format: .srt)

    let app = AppCoordinator(userDefaults: userDefaults, databaseURL: databaseURL)
    let player = PlaybackPlayer()
    player.setVolume(0)
    let viewModel = PlaybackViewModel(player: player)
    app.playback.playbackViewModel = viewModel
    app.playback.playbackStatus = .paused
    app.playback.playbackSubtitle = sub1
    app.search.selectResult(SubtitleSearchResult(
        entryID: 1,
        subtitlePath: sub1URL.path,
        subtitleFormat: .srt,
        videoPath: videoURL.path,
        videoName: "Episode01",
        startMilliseconds: 500,
        endMilliseconds: 2_000,
        content: "Hello",
        cueLines: ["Hello"]
    ))

    func openAndDismissMenu(currentIndex: Int, areVisible: Bool) -> PlaybackSubtitleMenu {
        let menu = PlaybackSubtitleMenu(
            records: [sub1, sub2],
            subtitles: PlaybackMoreMenuList(
                names: [".sc.srt", ".jp.srt"],
                currentIndex: currentIndex
            ),
            areSubtitlesVisible: areVisible
        )
        app.playback.openSubtitleMenu(menu)
        app.playback.closeSubtitleMenu()
        #expect(app.playback.subtitleMenu == nil)
        return menu
    }

    // 1. Visible -> Off hides subtitles and shows Subtitles Off HUD even after menu dismissal.
    let offMenu = openAndDismissMenu(currentIndex: 0, areVisible: true)
    app.playback.selectPlaybackSubtitleMenuItem(offMenu.offPosition, in: offMenu)
    #expect(!viewModel.areSubtitlesVisible)
    #expect(viewModel.feedback?.text == L("playback.hud.subtitles_off"))

    // 2. Hidden -> Off (already checked) is a no-op with no new HUD.
    let feedbackBeforeNoOpOff = viewModel.feedback
    let alreadyOffMenu = openAndDismissMenu(currentIndex: 0, areVisible: false)
    app.playback.selectPlaybackSubtitleMenuItem(alreadyOffMenu.offPosition, in: alreadyOffMenu)
    #expect(!viewModel.areSubtitlesVisible)
    #expect(viewModel.feedback == feedbackBeforeNoOpOff)

    // 3. Hidden -> Same subtitle restores visibility and shows Subtitles On HUD.
    let restoreMenu = openAndDismissMenu(currentIndex: 0, areVisible: false)
    app.playback.selectPlaybackSubtitleMenuItem(0, in: restoreMenu)
    #expect(viewModel.areSubtitlesVisible)
    #expect(app.playback.playbackSubtitle?.subtitleFileID == sub1.subtitleFileID)
    #expect(viewModel.feedback?.text == L("playback.hud.subtitles_on"))

    // 4. Visible -> Same subtitle (already checked) is a no-op with no new HUD.
    let feedbackBeforeNoOpSame = viewModel.feedback
    let sameVisibleMenu = openAndDismissMenu(currentIndex: 0, areVisible: true)
    app.playback.selectPlaybackSubtitleMenuItem(0, in: sameVisibleMenu)
    #expect(viewModel.areSubtitlesVisible)
    #expect(app.playback.playbackSubtitle?.subtitleFileID == sub1.subtitleFileID)
    #expect(viewModel.feedback == feedbackBeforeNoOpSame)

    // 5. Visible -> Different subtitle switches track and shows Subtitle Switched HUD.
    let switchVisibleMenu = openAndDismissMenu(currentIndex: 0, areVisible: true)
    app.playback.selectPlaybackSubtitleMenuItem(1, in: switchVisibleMenu)
    #expect(viewModel.areSubtitlesVisible)
    #expect(app.playback.playbackSubtitle?.subtitleFileID == sub2.subtitleFileID)
    #expect(viewModel.feedback?.text == L("playback.hud.subtitle_switched"))

    // 6. Hidden -> Different subtitle switches track, enables subtitles, and shows Subtitle Switched HUD.
    viewModel.setSubtitlesVisible(false, showsFeedback: false)
    let switchHiddenMenu = openAndDismissMenu(currentIndex: 1, areVisible: false)
    app.playback.selectPlaybackSubtitleMenuItem(0, in: switchHiddenMenu)
    #expect(viewModel.areSubtitlesVisible)
    #expect(app.playback.playbackSubtitle?.subtitleFileID == sub1.subtitleFileID)
    #expect(viewModel.feedback?.text == L("playback.hud.subtitle_switched"))
}

@MainActor
@Test
func playbackSubtitleMenuUsesUnambiguousSharedGroupSuffixesAndSafeFallback() throws {
    let suiteName = "CueSeekerSubtitleMenuSuffixTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent(suiteName, isDirectory: true)
    let mediaDir = tempDir.appendingPathComponent("Season1", isDirectory: true)
    try FileManager.default.createDirectory(at: mediaDir, withIntermediateDirectories: true)
    let databaseURL = tempDir.appendingPathComponent("CueSeeker.sqlite")
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        removeTemporaryDatabase(at: databaseURL)
        try? FileManager.default.removeItem(at: tempDir)
    }

    let srtBody = Data("1\n00:00:00,500 --> 00:00:02,000\nHello\n".utf8)
    let assBody = Data("""
    [Script Info]
    ScriptType: v4.00+

    [V4+ Styles]
    Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
    Style: Default,Helvetica,38,&H00FFFFFF,&H000000FF,&H00000000,&H64000000,0,0,0,0,100,100,0,0,1,2,1,2,20,20,24,1

    [Events]
    Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
    Dialogue: 0,0:00:00.50,0:00:02.00,Default,,0,0,0,,Hello
    """.utf8)

    func writeFile(_ name: String, data: Data) throws -> URL {
        let url = mediaDir.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    let dottedVideo = try writeFile("Show.S01E01.mkv", data: Data("v".utf8))
    let dottedAss = try writeFile("Show.S01E01.ass", data: assBody)
    _ = try writeFile("Show.S01E01.zh.srt", data: srtBody)

    let spacedVideo = try writeFile("EP01.mkv", data: Data("v".utf8))
    let spacedAss = try writeFile("EP01.scjp.ass", data: assBody)
    _ = try writeFile("EP01.scjp copy.srt", data: srtBody)
    _ = try writeFile("EP01.scjp copy 2.srt", data: srtBody)

    let crossVideo = try writeFile("EP02.1080p.mkv", data: Data("v".utf8))
    let crossAss = try writeFile("EP02.ass", data: assBody)
    _ = try writeFile("EP02.1080p.zh.srt", data: srtBody)

    try DatabaseBootstrap.prepare(at: databaseURL)
    let indexingDB = try IndexingDatabase(path: databaseURL)
    let indexResult = try SubtitleIndexer().index(folder: mediaDir, into: indexingDB)
    #expect(indexResult.failedFiles.isEmpty)

    let app = AppCoordinator(userDefaults: userDefaults, databaseURL: databaseURL)

    func subtitleMenuNames(for videoURL: URL, subtitleURL: URL, format: SubtitleFormat) -> [String]? {
        app.playback.closeSubtitleMenu()
        app.search.selectResult(SubtitleSearchResult(
            entryID: 1,
            subtitlePath: subtitleURL.path,
            subtitleFormat: format,
            videoPath: videoURL.path,
            videoName: videoURL.lastPathComponent,
            startMilliseconds: 500,
            endMilliseconds: 2_000,
            content: "Hello",
            cueLines: ["Hello"]
        ))
        app.playback.togglePlaybackSubtitleMenu()
        return app.playback.subtitleMenu?.subtitles.names
    }

    #expect(subtitleMenuNames(for: dottedVideo, subtitleURL: dottedAss, format: .ass) == [".ass", ".zh.srt"])
    #expect(
        subtitleMenuNames(for: spacedVideo, subtitleURL: spacedAss, format: .ass)
            == [".scjp.ass", ".scjp copy.srt", ".scjp copy 2.srt"]
    )
    #expect(
        subtitleMenuNames(for: crossVideo, subtitleURL: crossAss, format: .ass)
            == [".ass", ".1080p.zh.srt"]
    )

    // Unindexed video produces an empty subtitle list safely with `Off` checked.
    let unindexedVideo = mediaDir.appendingPathComponent("Missing.mkv")
    let unindexedSub = mediaDir.appendingPathComponent("Missing.srt")
    #expect(subtitleMenuNames(for: unindexedVideo, subtitleURL: unindexedSub, format: .srt) == [])
    #expect(app.playback.subtitleMenu?.checkedPosition == app.playback.subtitleMenu?.offPosition)
}
