import AppKit
import Foundation
import Testing
import CueSeekerCore
@testable import CueSeekerApp

@MainActor
@Test
func urlSchemeSearchPreservesFacetFilterForcesSearchRouteAndBumpsFocusRequest() throws {
    let fixture = try makeURLSchemeRoutingFixture("PreserveFilterAndFocus")
    defer { fixture.cleanup() }
    let app = fixture.app
    let facetFilter = CueFacetFilter(languages: [.japanese])
    app.settings.searchFacetFilter = facetFilter
    app.workbenchLayout.navigate(to: .excerpt)
    app.search.updateActiveFilterSet(SubtitleSearchFilterSet(rules: [
        SubtitleSearchFilterRule(
            field: .display,
            operatorID: .contains,
            value: "old filter"
        )
    ]))
    let initialFocusCount = app.search.searchFieldFocusRequestCount
    var presentationReadyCount = 0
    app.handleURLSchemeCommand(.search(keyword: "大丈夫")) {
        presentationReadyCount += 1
    }

    #expect(presentationReadyCount == 1)
    #expect(app.workbenchLayout.panelMode == .search)
    #expect(app.search.searchQuery == "大丈夫")
    #expect(app.search.activeFilterSet.isEffectivelyEmpty)
    #expect(app.search.searchFacetFilter == facetFilter)
    #expect(app.settings.searchFacetFilter == facetFilter)
    #expect(app.search.searchFieldFocusRequestCount == initialFocusCount + 1)

    // Same-keyword re-entry while already on Search still bumps focus request.
    app.handleURLSchemeCommand(.search(keyword: "大丈夫")) {
        presentationReadyCount += 1
    }
    #expect(presentationReadyCount == 2)
    #expect(app.search.searchFieldFocusRequestCount == initialFocusCount + 2)
}

@MainActor
@Test
func urlSchemeSearchOpensOrUpdatesCommandPanelResultsForActivePlayback() throws {
    let fixture = try makeURLSchemeRoutingFixture("OpenOverlaySearch")
    defer { fixture.cleanup() }
    let playingResult = makeURLSchemeSearchResult(
        id: 1,
        content: "existing playback"
    )
    fixture.app.playback.ensurePlayerInitialized()
    fixture.app.search.selectResult(playingResult)
    fixture.app.activePlaybackSource = .search
    fixture.app.playback.isPlaybackSurfaceExpanded = true
    fixture.app.playback.playbackStatus = .paused

    let oldSearchTask = Task<Void, Never> {
        try? await Task.sleep(nanoseconds: 10_000_000_000)
    }
    fixture.app.search.replaceSearchTask(oldSearchTask)

    fixture.app.handleURLSchemeCommand(.search(keyword: "replacement"))

    #expect(oldSearchTask.isCancelled)
    let commandPanel = try #require(
        fixture.app.playback.commandPanelPresentation
    )
    #expect(commandPanel.page == .searchResults)
    #expect(commandPanel.query == "replacement")
    #expect(fixture.app.playback.subtitleFocusSession == nil)
    #expect(fixture.app.isPlaybackPageVisible)
    #expect(fixture.app.search.selectedSearchResult == playingResult)
    #expect(fixture.app.search.searchQuery == "replacement")

    // With Command Panel already open, another search Deep Link updates it in place.
    fixture.app.handleURLSchemeCommand(.search(keyword: "updated"))
    #expect(fixture.app.playback.commandPanelPresentation?.page == .searchResults)
    #expect(fixture.app.playback.commandPanelPresentation?.query == "updated")
    #expect(fixture.app.search.searchQuery == "updated")
}

@MainActor
@Test
func urlSchemeSearchOpensCommandPanelOverPlaybackOverlayWithoutDismissingOverlay() throws {
    let fixture = try makeURLSchemeRoutingFixture("OverPlaybackOverlay")
    defer { fixture.cleanup() }
    let playingResult = makeURLSchemeSearchResult(id: 2, content: "overlay playback")
    fixture.app.workbenchLayout.navigate(to: .excerpt)
    fixture.app.search.selectResult(playingResult)
    fixture.app.playback.isPlaybackSurfaceExpanded = true
    let session = try installURLSchemePlaybackOverlaySession(
        app: fixture.app,
        result: playingResult
    )

    var presentationReadyCount = 0
    fixture.app.handleURLSchemeCommand(.search(keyword: "query")) {
        presentationReadyCount += 1
    }

    #expect(presentationReadyCount == 1)
    #expect(fixture.app.playback.commandPanelPresentation?.page == .searchResults)
    #expect(fixture.app.playback.commandPanelPresentation?.query == "query")
    #expect(session.selectedModule == .current)
    #expect(fixture.app.playback.subtitleFocusSession === session)
    #expect(fixture.app.workbenchLayout.panelMode == .excerpt)
}

@MainActor
@Test
func urlSchemeInvalidLinksShowToastWithoutMutatingStateOrCancellingSearch() throws {
    let fixture = try makeURLSchemeRoutingFixture("InvalidLinks")
    defer { fixture.cleanup() }
    let app = fixture.app
    app.workbenchLayout.navigate(to: .excerpt)
    app.search.updateQuery("keep me")
    let runningSearchTask = Task<Void, Never> {
        try? await Task.sleep(nanoseconds: 10_000_000_000)
    }
    app.search.replaceSearchTask(runningSearchTask)
    defer { runningSearchTask.cancel() }

    var presentationReadyCount = 0
    app.handleURLSchemeURLString("cueseeker://iwsjfisajfisdaj") {
        presentationReadyCount += 1
    }
    #expect(presentationReadyCount == 1)
    #expect(app.toast.visibleItems.last?.request == DeepLinkToastRequest.invalid)
    #expect(!runningSearchTask.isCancelled)
    #expect(app.workbenchLayout.panelMode == .excerpt)
    #expect(app.search.searchQuery == "keep me")

    app.handleURLSchemeURLString("cueseeker://search?q=%00") {
        presentationReadyCount += 1
    }
    #expect(presentationReadyCount == 2)
    #expect(app.toast.visibleItems.last?.request == DeepLinkToastRequest.invalid)
    #expect(!runningSearchTask.isCancelled)
    #expect(app.workbenchLayout.panelMode == .excerpt)
    #expect(app.search.searchQuery == "keep me")
}

@MainActor
@Test
func urlSchemeMainWindowModalDialogInterceptsWithoutBlockingIndependentSettings() throws {
    let fixture = try makeURLSchemeRoutingFixture("ModalInterception")
    defer { fixture.cleanup() }
    let app = fixture.app
    app.workbenchLayout.navigate(to: .excerpt)
    app.search.updateQuery("existing")
    let runningSearchTask = Task<Void, Never> {
        try? await Task.sleep(nanoseconds: 10_000_000_000)
    }
    app.search.replaceSearchTask(runningSearchTask)
    defer { runningSearchTask.cancel() }

    app.tasks.openPanel()
    #expect(app.hasOpenMainWindowModalDialog)

    var presentationReadyCount = 0
    app.handleURLSchemeURLString("cueseeker://search?q=blocked") {
        presentationReadyCount += 1
    }
    #expect(presentationReadyCount == 1)
    #expect(app.toast.visibleItems.last?.request == DeepLinkToastRequest.closeDialogFirst)
    #expect(app.tasks.isPanelOpen)
    #expect(app.workbenchLayout.panelMode == .excerpt)
    #expect(app.search.searchQuery == "existing")
    #expect(!runningSearchTask.isCancelled)

    app.handleURLSchemeURLString("cueseeker://cue?id=42") {
        presentationReadyCount += 1
    }
    #expect(presentationReadyCount == 2)
    #expect(app.toast.visibleItems.last?.request == DeepLinkToastRequest.closeDialogFirst)
    #expect(app.pendingURLSchemeCuePlaybackIntent == nil)
    #expect(!runningSearchTask.isCancelled)

    // Invalid links still report Invalid Deep Link even while a modal dialog is open.
    app.handleURLSchemeURLString("cueseeker://unknown") {
        presentationReadyCount += 1
    }
    #expect(presentationReadyCount == 3)
    #expect(app.toast.visibleItems.last?.request == DeepLinkToastRequest.invalid)

    // Independent Settings window dialog state must never block main-window deep links.
    app.tasks.closePanel()
    app.settings.interfaceLayers.setOpen(.dialog, true)
    #expect(!app.hasOpenMainWindowModalDialog)
    app.handleURLSchemeURLString("cueseeker://search?q=allowed") {
        presentationReadyCount += 1
    }
    #expect(presentationReadyCount == 4)
    #expect(app.workbenchLayout.panelMode == .search)
    #expect(app.search.searchQuery == "allowed")
}

@MainActor
private func makeURLSchemeRoutingFixture(
    _ name: String
) throws -> (app: AppCoordinator, cleanup: () -> Void) {
    let suiteName = "URLSchemeSearchRoutingTests-\(name)-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let databaseURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("URLSchemeSearchRoutingTests-\(name)-\(UUID().uuidString).sqlite")
    _ = NSApplication.shared
    let app = AppCoordinator(userDefaults: userDefaults, databaseURL: databaseURL)
    return (
        app,
        {
            userDefaults.removePersistentDomainAndPlist(forName: suiteName)
            removeTemporaryDatabase(at: databaseURL)
        }
    )
}

private func makeURLSchemeSearchResult(id: Int64, content: String) -> SubtitleSearchResult {
    SubtitleSearchResult(
        entryID: id,
        subtitlePath: "/Media/Episode.srt",
        subtitleFormat: .srt,
        videoPath: "/Media/Episode.mkv",
        videoName: "Episode.mkv",
        startMilliseconds: 1_000,
        endMilliseconds: 2_000,
        content: content,
        cueLines: [content]
    )
}

@MainActor
private func installURLSchemePlaybackOverlaySession(
    app: AppCoordinator,
    result: SubtitleSearchResult
) throws -> PlaybackSubtitleFocusSessionStore {
    app.activePlaybackSource = .search
    let source = SubtitleFocusSourceIdentity(
        videoPath: result.videoPath,
        subtitlePath: result.subtitlePath,
        subtitleFormat: result.subtitleFormat
    )
    return try #require(app.playback.beginSubtitleFocusSession(
        openSnapshot: PlaybackSubtitleFocusOpenSnapshot(
            source: source,
            timestampMilliseconds: result.startMilliseconds,
            wasPlaying: false
        )
    ))
}
