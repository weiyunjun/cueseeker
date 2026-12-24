import AppKit
import CueSeekerCore
import Foundation
import Testing
@testable import CueSeekerApp

@MainActor
@Test
func urlSchemeCueDeepLinkBuildsOneItemPlaylistAndReturnsToSearch() async throws {
    let fixture = try makeURLSchemeCuePlaybackFixture("OneItemPlaylist")
    defer { fixture.cleanup() }
    fixture.app.addFolder(fixture.root)
    await fixture.app.tasks.waitUntilIdle()
    await fixture.app.library.completeLibraryTask?.value
    guard case .completed = fixture.app.indexing.indexingStatus else {
        Issue.record("Fixture indexing did not complete: \(fixture.app.indexing.indexingStatus)")
        return
    }

    let searchDatabase = try #require(fixture.app.search.database)
    let cueID = try #require(
        try searchDatabase.allCuesVisiblePage(
            limit: 1,
            cursor: .start
        ).results.first?.entryID
    )
    let resolvedResult = try #require(try searchDatabase.cuePlaybackResult(cueID: cueID))
    #expect(resolvedResult.entryID == cueID)
    #expect(try searchDatabase.cuePlaybackResult(cueID: Int64.max) == nil)

    fixture.app.workbenchLayout.navigate(to: .excerpt)
    var presentationReadyCount = 0
    fixture.app.handleURLSchemeCommand(.cue(id: cueID)) {
        presentationReadyCount += 1
    }
    let lookupTask = try #require(fixture.app.urlSchemeCueLookupTask)
    await lookupTask.value

    #expect(presentationReadyCount == 1)
    #expect(fixture.app.pendingURLSchemeCuePlaybackIntent == nil)
    #expect(fixture.app.search.selectedSearchResult?.entryID == cueID)
    #expect(fixture.app.playback.isPlaybackSurfaceExpanded)
    #expect(fixture.app.workbenchLayout.panelMode == .excerpt)

    let source = try #require(fixture.app.playback.playlistSource)
    let position = try #require(fixture.app.playback.playlistPosition)
    #expect(source.origin == .cue(cueID: cueID))
    #expect(source.cueQueueSource == .deepLink)
    #expect(fixture.app.playback.chromeSnapshot.cueQueueSource == .deepLink)
    #expect(fixture.app.playback.chromeSnapshot.cueQueueSource?.icon == .linkSimple)
    #expect(fixture.app.playback.chromeSnapshot.cueQueueSource?.displayText == "Deep Link")
    #expect(source.boundary.totalCount == 1)
    #expect(position.datasetID == source.boundary.datasetID)
    #expect(position.itemIdentity == .search(cueID))
    #expect(position.ordinal == 0)
    let item = try #require(source.item(at: 0))
    #expect(item.primaryCueIdentity == .cue(cueID))
    #expect(item.primaryCueText == "direct cue target with enough searchable text")
    #expect(source.item(at: 1) == nil)
    #expect(!fixture.app.canGoPrevious)
    #expect(!fixture.app.canGoNext)

    let overlaySession = try #require(fixture.app.playback.beginSubtitleFocusSession(
        openSnapshot: PlaybackSubtitleFocusOpenSnapshot(
            source: SubtitleFocusSourceIdentity(
                videoPath: resolvedResult.videoPath,
                subtitlePath: resolvedResult.subtitlePath,
                subtitleFormat: resolvedResult.subtitleFormat
            ),
            timestampMilliseconds: resolvedResult.startMilliseconds,
            wasPlaying: false
        )
    ))
    #expect(overlaySession.availableModules.contains(.playlist))
    #expect(overlaySession.playlistWindow?.snapshot.totalCount == 1)
    #expect(overlaySession.playlistWindow?.selectedOrdinal == 0)
    #expect(overlaySession.playlistWindow?.item(at: 0)?.primaryCueIdentity == .cue(cueID))

    fixture.app.stopPlayback()
    #expect(fixture.app.workbenchLayout.panelMode == .excerpt)
    #expect(!fixture.app.playback.isPlaybackSurfaceExpanded)
}

@MainActor
@Test
func urlSchemeUnavailableCueShowsToastAndPreservesStateAndRunningSearch() async throws {
    let fixture = try makeURLSchemeCuePlaybackFixture("Unavailable")
    defer { fixture.cleanup() }
    fixture.app.workbenchLayout.navigate(to: .excerpt)
    fixture.app.search.updateQuery("keep me")
    let runningSearchTask = Task<Void, Never> {
        try? await Task.sleep(for: .seconds(10))
    }
    fixture.app.search.replaceSearchTask(runningSearchTask)
    defer { runningSearchTask.cancel() }

    var presentationReadyCount = 0
    fixture.app.handleURLSchemeCommand(.cue(id: Int64.max)) {
        presentationReadyCount += 1
    }
    let lookupTask = try #require(fixture.app.urlSchemeCueLookupTask)
    await lookupTask.value

    #expect(presentationReadyCount == 1)
    #expect(fixture.app.pendingURLSchemeCuePlaybackIntent == nil)
    #expect(fixture.app.toast.visibleItems.last?.request == DeepLinkToastRequest.cueNotInLibrary)
    #expect(!runningSearchTask.isCancelled)
    #expect(fixture.app.workbenchLayout.panelMode == .excerpt)
    #expect(fixture.app.search.searchQuery == "keep me")
    #expect(!fixture.app.isPlaybackPageVisible)
    #expect(fixture.app.playback.playlistSource == nil)
}

@MainActor
@Test
func urlSchemeCueBlockedWhileCommandPanelIsOpen() throws {
    let fixture = try makeURLSchemeCuePlaybackFixture("BlockedByCommandPanel")
    defer { fixture.cleanup() }
    let existingResult = SubtitleSearchResult(
        entryID: 1,
        subtitlePath: "/Media/Episode.srt",
        subtitleFormat: .srt,
        videoPath: "/Media/Episode.mkv",
        videoName: "Episode.mkv",
        startMilliseconds: 1_000,
        endMilliseconds: 2_000,
        content: "existing",
        cueLines: ["existing"]
    )
    fixture.app.playback.ensurePlayerInitialized()
    fixture.app.search.selectResult(existingResult)
    fixture.app.activePlaybackSource = .search
    fixture.app.playback.isPlaybackSurfaceExpanded = true
    fixture.app.playback.setTestPlaybackReady(playing: false)
    #expect(fixture.app.presentPlaybackCommandPanel())

    let runningSearchTask = Task<Void, Never> {
        try? await Task.sleep(for: .seconds(10))
    }
    fixture.app.search.replaceSearchTask(runningSearchTask)
    defer { runningSearchTask.cancel() }

    var presentationReadyCount = 0
    fixture.app.handleURLSchemeCommand(.cue(id: 123)) {
        presentationReadyCount += 1
    }

    #expect(presentationReadyCount == 1)
    #expect(fixture.app.toast.visibleItems.last?.request == DeepLinkToastRequest.closeCommandPanelFirst)
    #expect(fixture.app.playback.commandPanelPresentation != nil)
    #expect(fixture.app.pendingURLSchemeCuePlaybackIntent == nil)
    #expect(!runningSearchTask.isCancelled)
    #expect(fixture.app.search.selectedSearchResult == existingResult)
}

@MainActor
@Test
func urlSchemeValidCueDismissesPlaybackOverlayAndSwitchesSource() async throws {
    let fixture = try makeURLSchemeCuePlaybackFixture("DismissOverlay")
    defer { fixture.cleanup() }
    fixture.app.addFolder(fixture.root)
    await fixture.app.tasks.waitUntilIdle()
    await fixture.app.library.completeLibraryTask?.value
    let searchDatabase = try #require(fixture.app.search.database)
    let results = try searchDatabase.allCuesVisiblePage(limit: 2, cursor: .start).results
    let first = try #require(results.first)
    let second = try #require(results.dropFirst().first)

    fixture.app.openSearchResult(first)
    _ = try #require(fixture.app.playback.beginSubtitleFocusSession(
        openSnapshot: PlaybackSubtitleFocusOpenSnapshot(
            source: SubtitleFocusSourceIdentity(
                videoPath: first.videoPath,
                subtitlePath: first.subtitlePath,
                subtitleFormat: first.subtitleFormat
            ),
            timestampMilliseconds: first.startMilliseconds,
            wasPlaying: false
        )
    ))
    #expect(fixture.app.playback.subtitleFocusSession != nil)

    fixture.app.handleURLSchemeCommand(.cue(id: second.entryID))
    let lookupTask = try #require(fixture.app.urlSchemeCueLookupTask)
    await lookupTask.value

    #expect(fixture.app.playback.subtitleFocusSession == nil)
    #expect(fixture.app.search.selectedSearchResult?.entryID == second.entryID)
    #expect(fixture.app.playback.playlistSource?.origin == .cue(cueID: second.entryID))
}

@MainActor
@Test
func newURLSchemeCommandCancelsPendingCueLookup() throws {
    let fixture = try makeURLSchemeCuePlaybackFixture("Cancellation")
    defer { fixture.cleanup() }
    let pendingTask = Task<Void, Never> {
        try? await Task.sleep(for: .seconds(10))
    }
    fixture.app.pendingURLSchemeCuePlaybackIntent = URLSchemeCuePlaybackIntent(
        id: UUID(),
        cueID: 1
    )
    fixture.app.urlSchemeCueLookupTask = pendingTask

    fixture.app.handleURLSchemeCommand(.search(keyword: "replacement"))

    #expect(pendingTask.isCancelled)
    #expect(fixture.app.pendingURLSchemeCuePlaybackIntent == nil)
    #expect(fixture.app.urlSchemeCueLookupTask == nil)
    #expect(fixture.app.search.searchQuery == "replacement")
}

@MainActor
@Test
func urlSchemeCuePreservesMenusWhenMissingOrBlockedAndDismissesBeforeValidPlayback() async throws {
    let fixture = try makeURLSchemeCuePlaybackFixture("MenuDismissal")
    defer { fixture.cleanup() }
    let app = fixture.app
    app.addFolder(fixture.root)
    await app.tasks.waitUntilIdle()
    await app.library.completeLibraryTask?.value
    let searchDatabase = try #require(app.search.database)
    let results = try searchDatabase.allCuesVisiblePage(limit: 2, cursor: .start).results
    let first = try #require(results.first)
    let second = try #require(results.dropFirst().first)

    func openMenu(
        owner: InterfaceLayer,
        kind: MenuGate.Kind = .cardMenu,
        onDismiss: @escaping () -> Void
    ) -> MenuGate.Session {
        app.interfaceLayers.menuGate.open(
            MenuGate.Client(
                owner: owner,
                kind: kind,
                window: { nil },
                isPointerOnMenu: { _ in false },
                handleKey: { _, _, _ in false },
                dismiss: { _ in onDismiss() }
            )
        )
    }

    // Missing CueID leaves open menus untouched.
    var missingDismissCount = 0
    let missingSession = openMenu(owner: .workbenchPage) { missingDismissCount += 1 }
    app.handleURLSchemeCommand(.cue(id: Int64.max))
    let missingLookup = try #require(app.urlSchemeCueLookupTask)
    await missingLookup.value
    #expect(app.toast.visibleItems.last?.request == DeepLinkToastRequest.cueNotInLibrary)
    #expect(missingDismissCount == 0)
    #expect(app.interfaceLayers.hasUncoveredOpenMenu)
    missingSession.close()

    // Command Panel interception keeps Command Panel menus intact.
    app.openSearchResult(first)
    #expect(app.presentPlaybackCommandPanel())
    var commandPanelDismissCount = 0
    let commandPanelSession = openMenu(owner: .commandPanel, kind: .excerptDestinationMenu) {
        commandPanelDismissCount += 1
    }
    app.handleURLSchemeCommand(.cue(id: second.entryID))
    #expect(app.toast.visibleItems.last?.request == DeepLinkToastRequest.closeCommandPanelFirst)
    #expect(commandPanelDismissCount == 0)
    #expect(app.interfaceLayers.hasUncoveredOpenMenu)
    commandPanelSession.close()
    _ = app.playback.dismissPlaybackCommandPanelFromUser()
    app.stopPlayback()

    // Valid CueID from Workbench synchronously dismisses open menus before playback starts.
    var workbenchDismissCount = 0
    let workbenchSession = openMenu(owner: .workbenchPage) { workbenchDismissCount += 1 }
    app.handleURLSchemeCommand(.cue(id: first.entryID))
    let validWorkbenchLookup = try #require(app.urlSchemeCueLookupTask)
    await validWorkbenchLookup.value
    #expect(workbenchDismissCount == 1)
    #expect(!app.interfaceLayers.hasUncoveredOpenMenu)
    #expect(app.playback.isPlaybackSurfaceExpanded)
    #expect(app.search.selectedSearchResult?.entryID == first.entryID)
    workbenchSession.close()

    // Valid CueID while already on Player dismisses open Player menus before switching cue.
    var playerMenuDismissCount = 0
    let playerMenuSession = openMenu(owner: .playbackPage, kind: .playerMoreMenu) {
        playerMenuDismissCount += 1
    }
    app.handleURLSchemeCommand(.cue(id: second.entryID))
    let validPlayerLookup = try #require(app.urlSchemeCueLookupTask)
    await validPlayerLookup.value
    #expect(playerMenuDismissCount == 1)
    #expect(!app.interfaceLayers.hasUncoveredOpenMenu)
    #expect(app.search.selectedSearchResult?.entryID == second.entryID)
    playerMenuSession.close()
}

@MainActor
private func makeURLSchemeCuePlaybackFixture(
    _ name: String
) throws -> (
    app: AppCoordinator,
    root: URL,
    cleanup: () -> Void
) {
    let suiteName = "URLSchemeCuePlaybackTests-\(name)-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("URLSchemeCuePlaybackTests-\(name)-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try """
    1
    00:00:01,000 --> 00:00:02,000
    direct cue target with enough searchable text

    2
    00:00:03,000 --> 00:00:04,000
    other cue with enough searchable text

    """.write(
        to: root.appendingPathComponent("Episode.srt"),
        atomically: true,
        encoding: .utf8
    )
    #expect(FileManager.default.createFile(
        atPath: root.appendingPathComponent("Episode.mkv").path,
        contents: TestPlayableVideoFixtures.playableMKVData
    ))
    _ = NSApplication.shared
    let app = AppCoordinator(
        userDefaults: userDefaults,
        databaseURL: root.appendingPathComponent("CueSeeker.sqlite")
    )
    return (
        app,
        root,
        {
            userDefaults.removePersistentDomainAndPlist(forName: suiteName)
            try? FileManager.default.removeItem(at: root)
        }
    )
}
