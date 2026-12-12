import AppKit
@testable import CueSeekerCore
import CueSeekerPlayback
import Foundation
import Testing
@testable import CueSeekerApp

@Suite(.serialized)
struct PlaybackSubtitleFocusKeyboardActionTests {
@Test
func subtitleFocusClipboardWritesExactCueText() throws {
    let pasteboard = NSPasteboard(name: .init("SubtitleFocus-\(UUID().uuidString)"))
    defer { pasteboard.releaseGlobally() }
    let text = "  first line  \n\nthird line"

    #expect(CueClipboard.copy(text, to: pasteboard))
    #expect(pasteboard.string(forType: .string) == text)
    #expect(!CueClipboard.copy("", to: pasteboard))
}

@Test
func subtitleFocusClipboardWritesPlainMarkdownCueLinkOnly() throws {
    let pasteboard = NSPasteboard(
        name: .init("SubtitleFocus-Markdown-\(UUID().uuidString)")
    )
    defer { pasteboard.releaseGlobally() }
    let cueText = "  first line  \n\nthird line"

    #expect(CueClipboard.copyDeepLink(
        cueText: cueText,
        cueID: 42,
        to: pasteboard
    ))
    #expect(
        pasteboard.string(forType: .string)
            == "[first line third line](cueseeker://cue?id=42)"
    )
    #expect(pasteboard.data(forType: .html) == nil)
    #expect(pasteboard.data(forType: .rtf) == nil)
    #expect(!CueClipboard.copyDeepLink(
        cueText: cueText,
        cueID: 0,
        to: pasteboard
    ))
    #expect(CueClipboard.copyDeepLink(
        cueText: "first\r\nsecond\rthird\u{2028}fourth\u{2029}fifth",
        cueID: 42,
        to: pasteboard
    ))
    #expect(
        pasteboard.string(forType: .string)
            == "[first second third fourth fifth](cueseeker://cue?id=42)"
    )
    #expect(CueClipboard.copyDeepLink(
        cueText: "slash\\ brackets[] angle<> emphasis*_ code` strike~ entity& pipe|",
        cueID: 42,
        to: pasteboard
    ))
    #expect(
        pasteboard.string(forType: .string)
            == "[slash\\\\ brackets\\[\\] angle\\<\\> emphasis\\*\\_ code\\` strike\\~ entity\\& pipe\\|](cueseeker://cue?id=42)"
    )
    #expect(CueClipboard.copyDeepLink(
        cueText: " \t\u{00A0}\r\n\u{3000} ",
        cueID: 42,
        to: pasteboard
    ))
    #expect(
        pasteboard.string(forType: .string)
            == "[Cue #42](cueseeker://cue?id=42)"
    )
}

@Test
func subtitleFocusActionContextPreservesExactCueIdentityAndContent() {
    let cue = SubtitleFocusCue(
        id: 42,
        cueGroupID: 7,
        ordinal: 6,
        eventIndex: 123,
        displayOrder: 2,
        startMilliseconds: 1_234,
        endMilliseconds: 2_345,
        content: "  first line  \n\nthird line"
    )
    let context = keyboardActionContext(cue: cue)

    #expect(context.cueTextSelection.cueGroupID == 7)
    #expect(context.cueTextSelection.cueLineID == 42)
    #expect(context.cueTextSelection.cueEventIndex == 123)
    #expect(context.cueTextSelection.cueDisplayOrder == 2)
    #expect(context.cueTextSelection.startMilliseconds == 1_234)
    #expect(context.cueTextSelection.endMilliseconds == 2_345)
    #expect(context.cueTextSelection.lines == ["  first line  ", "", "third line"])
    #expect(context.cueTextSelection.text == "  first line  \n\nthird line")
}

@MainActor
@Test
func playbackOverlayEnterQueuesPlayWhileSpaceRemainsInactive() async throws {
    try await withKeyboardActionApp { app, _ in
        let session = try #require(app.playback.beginSubtitleFocusSession(
            openSnapshot: keyboardActionOpenSnapshot(wasPlaying: false)
        ))
        #expect(session.publishInitialSnapshot(
            keyboardActionSnapshot(),
            token: session.token
        ))
        session.noteCueReelMotion(true)

        #expect(app.handlePlaybackKeyDown(keyCode: 49, modifierFlagsRawValue: 0))
        #expect(session.pendingKeyboardAction == nil)

        #expect(app.handlePlaybackKeyDown(keyCode: 36, modifierFlagsRawValue: 0))
        #expect(session.pendingKeyboardAction == .playFromThisCue)
        #expect(app.handlePlaybackKeyDown(
            keyCode: 36,
            modifierFlagsRawValue: 0,
            isRepeat: true
        ))
        #expect(app.playback.subtitleFocusSession === session)
        #expect(session.pendingKeyboardAction == .playFromThisCue)
        #expect(session.activeKeyboardAction == nil)
        #expect(session.currentSnapshot?.selectedOrdinal == 12)
        #expect(app.playback.playbackViewModel?.feedback == nil)
    }
}

@MainActor
@Test
func playbackCommandPanelPersistsSearchQueryAndReusesValidSearchSnapshot() async throws {
    try await withKeyboardActionApp { app, _ in
        app.indexing.selectedFolders = [URL(fileURLWithPath: "/Media")]
        app.updateSearchQuery("keyboard action")
        await app.search.searchTask?.value

        #expect(app.search.searchStatus == .completed)
        #expect(!app.search.isCountOnlySearchSnapshot)
        #expect(app.search.loadedSearchResultCount == 30)
        let loadedGenerationBeforePanel = app.search.resultListGeneration
        let loadedTotalBeforePanel = app.search.exactSearchResultTotalCount(
            matchingQuery: "keyboard action"
        )
        #expect(loadedTotalBeforePanel == 30)

        app.playback.isPlaybackSurfaceExpanded = true
        #expect(app.presentPlaybackCommandPanel())
        #expect(app.playback.commandPanelPresentation?.page == .root)
        #expect(app.playback.commandPanelPresentation?.query == "keyboard action")
        #expect(app.search.searchQuery == "keyboard action")
        #expect(app.search.searchTask == nil || app.search.searchStatus == .completed)
        #expect(!app.search.isCountOnlySearchSnapshot)
        #expect(app.search.loadedSearchResultCount == 30)
        #expect(app.search.resultListGeneration == loadedGenerationBeforePanel)

        app.updatePlaybackCommandPanelQuery("keyboard action cue 1")
        #expect(app.search.searchQuery == "keyboard action cue 1")
        #expect(app.playback.commandPanelPresentation?.query == "keyboard action cue 1")
        await app.search.searchTask?.value

        #expect(app.presentPlaybackCommandPanelPage(.recentVideos))
        #expect(app.playback.commandPanelPresentation?.page == .recentVideos)
        #expect(app.returnPlaybackCommandPanelToRoot())
        #expect(app.playback.commandPanelPresentation?.page == .root)
        #expect(app.playback.commandPanelPresentation?.query == "keyboard action cue 1")

        #expect(app.playback.dismissPlaybackCommandPanelFromUser())
        #expect(app.search.searchQuery == "keyboard action cue 1")
        #expect(app.presentPlaybackCommandPanel())
        #expect(app.playback.commandPanelPresentation?.query == "keyboard action cue 1")

        app.updatePlaybackCommandPanelQuery("")
        #expect(app.search.searchQuery.isEmpty)
        #expect(app.playback.dismissPlaybackCommandPanelFromUser())
        #expect(app.presentPlaybackCommandPanel())
        #expect(app.playback.commandPanelPresentation?.query.isEmpty == true)
        #expect(app.search.searchQuery.isEmpty)
    }
}

@MainActor
@Test
func playbackCommandPanelResolvesPasteCurrentCueAcrossPlaybackAndOverlayStates() async throws {
    try await withKeyboardActionApp { app, database in
        let source = keyboardActionSource()
        let libraryDatabase = try #require(app.library.libraryDatabase)
        let playbackDatabase = try #require(app.playback.playbackSubtitleDatabase)
        let recordedSubtitles = try #require(
            try libraryDatabase.videoSubtitles(
                forVideoFile: URL(fileURLWithPath: source.videoPath)
            )
        )
        let recordedSubtitle = try #require(recordedSubtitles.subtitles.first)
        app.indexing.selectedFolders = [URL(fileURLWithPath: "/Media")]
        app.playback.playbackSubtitle = recordedSubtitle
        app.playback.isPlaybackSurfaceExpanded = true

        // DB default cue rule: active -> nearest previous -> first cue
        let gapSubtitleURL = URL(fileURLWithPath: "/Media/Gap-Test.srt")
        let gapVideoURL = URL(fileURLWithPath: "/Media/Gap-Test.mkv")
        try database.replaceEntries(
            subtitleFile: gapSubtitleURL,
            videoFile: gapVideoURL,
            entries: [
                SubtitleEntry(
                    sequenceNumber: 1,
                    startTimecode: "00:00:05,000",
                    endTimecode: "00:00:08,000",
                    startMilliseconds: 5_000,
                    endMilliseconds: 8_000,
                    text: "first cue"
                ),
                SubtitleEntry(
                    sequenceNumber: 2,
                    startTimecode: "00:00:12,000",
                    endTimecode: "00:00:15,000",
                    startMilliseconds: 12_000,
                    endMilliseconds: 15_000,
                    text: "second cue"
                ),
            ]
        )
        let gapSubtitleID = try #require(
            try libraryDatabase.videoSubtitles(
                forVideoFile: gapVideoURL
            )?.subtitles.first?.subtitleFileID
        )
        #expect(
            try playbackDatabase.subtitleFocusDefaultCueText(
                forSubtitleFileID: gapSubtitleID,
                atMilliseconds: 2_000
            ) == "first cue"
        )
        #expect(
            try playbackDatabase.subtitleFocusDefaultCueText(
                forSubtitleFileID: gapSubtitleID,
                atMilliseconds: 6_500
            ) == "first cue"
        )
        #expect(
            try playbackDatabase.subtitleFocusDefaultCueText(
                forSubtitleFileID: gapSubtitleID,
                atMilliseconds: 10_000
            ) == "first cue"
        )
        #expect(
            try playbackDatabase.subtitleFocusDefaultCueText(
                forSubtitleFileID: gapSubtitleID,
                atMilliseconds: 13_000
            ) == "second cue"
        )

        // Normal playback with subtitles hidden still resolves current default cue.
        app.playback.playbackViewModel?.setSubtitlesVisible(false, showsFeedback: false)
        #expect(app.playback.playbackViewModel?.areSubtitlesVisible == false)
        #expect(app.presentPlaybackCommandPanel())
        #expect(
            app.playback.commandPanelPresentation?.currentCueText
                == "keyboard action cue 0"
        )
        #expect(
            app.playback.commandPanelPresentation?.rootOptions
                == [.pasteCurrentCue, .recentVideos, .recentExcerpts, .returnToWorkbench, .exitCueSeeker]
        )
        #expect(app.playback.dismissPlaybackCommandPanelFromUser())

        // Overlay open: Current focuses raw multiline cue and snapshots it while panel is open.
        let overlaySource = SubtitleFocusSourceIdentity(
            subtitleFileID: recordedSubtitle.subtitleFileID,
            videoPath: source.videoPath,
            subtitlePath: source.subtitlePath,
            subtitleFormat: source.subtitleFormat
        )
        let session = try #require(app.playback.beginSubtitleFocusSession(
            openSnapshot: PlaybackSubtitleFocusOpenSnapshot(
                source: overlaySource,
                timestampMilliseconds: 15_500,
                wasPlaying: false
            ),
            availableModules: PlaybackOverlayModule.allCases,
            libraryStore: PlaybackLibrarySessionStore(
                libraryStore: app.library,
                folderPath: "/Media"
            )
        ))
        #expect(session.publishInitialSnapshot(
            keyboardActionSnapshot(lines: ["focused first", "focused second"]),
            token: session.token
        ))
        #expect(app.presentPlaybackCommandPanel())
        #expect(
            app.playback.commandPanelPresentation?.currentCueText
                == "focused first\nfocused second"
        )
        // Mutating the overlay selection while Command Panel stays open keeps snapshot stable.
        #expect(session.commitReelSelection(PlaybackVirtualReelSelectionCommit(
            datasetID: AnyHashable(PlaybackOverlayModule.current.rawValue),
            generation: UInt64(session.token.sessionGeneration),
            ordinal: 11
        )))
        #expect(
            app.playback.commandPanelPresentation?.currentCueText
                == "focused first\nfocused second"
        )
        #expect(app.playback.dismissPlaybackCommandPanelFromUser())

        // Overlay open: Collage focuses selected Collage cue.
        #expect(session.selectModule(.collage))
        #expect(session.commitReelSelection(PlaybackVirtualReelSelectionCommit(
            datasetID: AnyHashable(PlaybackOverlayModule.collage.rawValue),
            generation: UInt64(session.token.sessionGeneration),
            ordinal: 11
        )))
        #expect(session.collageSnapshot?.selectedCue?.ordinal == 11)
        #expect(app.presentPlaybackCommandPanel())
        #expect(
            app.playback.commandPanelPresentation?.currentCueText
                == "keyboard action cue 11"
        )
        #expect(app.playback.dismissPlaybackCommandPanelFromUser())

        // Overlay open: Video Playlist uses current video's default cue rule instead of card selection.
        #expect(session.selectModule(.playlist))
        #expect(session.libraryStore != nil)
        #expect(app.presentPlaybackCommandPanel())
        #expect(
            app.playback.commandPanelPresentation?.currentCueText
                == "keyboard action cue 15"
        )
        #expect(app.playback.dismissPlaybackCommandPanelFromUser())
        #expect(app.playback.dismissPlaybackSubtitleFocusFromUser())

        // Cue Playlist tab focuses selected playlist cue.
        let playlistItem = PlaybackPlaylistItem(
            searchResult: keyboardActionPlaylistSearchResult(
                id: 1_001,
                videoPath: source.videoPath,
                subtitlePath: source.subtitlePath,
                startMilliseconds: 12_000,
                content: "playlist first\nplaylist second"
            ),
            ordinal: 0
        )
        let (playlistSession, _) = try await beginKeyboardActionPlaylistSession(
            app: app,
            item: playlistItem
        )
        #expect(app.presentPlaybackCommandPanel())
        #expect(
            app.playback.commandPanelPresentation?.currentCueText
                == "playlist first\nplaylist second"
        )
        #expect(app.playback.subtitleFocusSession === playlistSession)
        #expect(app.playback.dismissPlaybackCommandPanelFromUser())
        #expect(app.playback.dismissPlaybackSubtitleFocusFromUser())

        // Subtitle removed from database hides Paste Current Cue option.
        try database.replaceEntries(
            subtitleFile: URL(fileURLWithPath: source.subtitlePath),
            videoFile: URL(fileURLWithPath: source.videoPath),
            entries: []
        )
        #expect(app.presentPlaybackCommandPanel())
        #expect(app.playback.commandPanelPresentation?.currentCueText == nil)
        #expect(
            app.playback.commandPanelPresentation?.rootOptions
                == [.recentVideos, .recentExcerpts, .returnToWorkbench, .exitCueSeeker]
        )
    }
}

@MainActor
@Test
func playbackCommandPanelPasteCurrentCueUpdatesQueryResetsSelectionAndPreservesClipboard() async throws {
    try await withKeyboardActionApp { app, _ in
        let source = keyboardActionSource()
        let libraryDatabase = try #require(app.library.libraryDatabase)
        let recordedSubtitle = try #require(
            try libraryDatabase.videoSubtitles(
                forVideoFile: URL(fileURLWithPath: source.videoPath)
            )?.subtitles.first
        )
        app.indexing.selectedFolders = [URL(fileURLWithPath: "/Media")]
        app.playback.playbackSubtitle = recordedSubtitle
        app.playback.isPlaybackSurfaceExpanded = true

        let sentinelClipboard = "unchanged-clipboard-\(UUID().uuidString)"
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(sentinelClipboard, forType: .string)

        let session = try #require(app.playback.beginSubtitleFocusSession(
            openSnapshot: PlaybackSubtitleFocusOpenSnapshot(
                source: SubtitleFocusSourceIdentity(
                    subtitleFileID: recordedSubtitle.subtitleFileID,
                    videoPath: source.videoPath,
                    subtitlePath: source.subtitlePath,
                    subtitleFormat: source.subtitleFormat
                ),
                timestampMilliseconds: 12_500,
                wasPlaying: false
            )
        ))
        #expect(session.publishInitialSnapshot(
            keyboardActionSnapshot(lines: ["line one", "line two"]),
            token: session.token
        ))

        let rootScope = AccessibilityScope.commandPanel(.root)
        var searchFocused = true
        var searchFocusEvents: [(focused: Bool, selectsAll: Bool)] = []
        app.workbenchAccessibility.registerTextInput(
            AccessibilityNodeID.commandPanelSearchField,
            in: rootScope,
            setFocused: { focused, selectsAll in
                searchFocused = focused
                searchFocusEvents.append((focused, selectsAll))
            },
            isCurrentlyFocused: { searchFocused }
        )

        #expect(app.presentPlaybackCommandPanel())
        #expect(app.playback.commandPanelPresentation?.selectedRootOption == .pasteCurrentCue)

        // Triggering Paste Current Cue under accessibility clears ring, restores select-all focus,
        // normalizes multiline cue, resets selection to Search (0), leaves pasteboard untouched, and shows no toast.
        app.workbenchAccessibility.setScopedFocus(
            AccessibilityNodeID.commandPanelRootOption(0),
            in: rootScope
        )
        #expect(!searchFocused)
        #expect(app.openSelectedPlaybackCommandPanelItem())
        #expect(app.workbenchAccessibility.mainFocus == nil)
        #expect(searchFocused)
        #expect(searchFocusEvents.last?.focused == true && searchFocusEvents.last?.selectsAll == true)
        #expect(app.playback.commandPanelPresentation?.query == "line one line two")
        #expect(app.search.searchQuery == "line one line two")
        #expect(app.playback.commandPanelPresentation?.selectedOrdinal == 0)
        #expect(app.playback.commandPanelPresentation?.selectedRootOption == .search)
        #expect(NSPasteboard.general.string(forType: .string) == sentinelClipboard)
        #expect(app.toast.visibleItems.isEmpty)

        // Even when query already matches the current cue and selection sits on Paste Current Cue (ordinal 1),
        // triggering Paste Current Cue still resets selectedOrdinal back to 0 (Search).
        app.playback.selectPlaybackCommandPanelItem(at: 1)
        #expect(app.playback.commandPanelPresentation?.selectedRootOption == .pasteCurrentCue)
        #expect(app.openSelectedPlaybackCommandPanelItem())
        #expect(app.playback.commandPanelPresentation?.query == "line one line two")
        #expect(app.playback.commandPanelPresentation?.selectedOrdinal == 0)
        #expect(app.playback.commandPanelPresentation?.selectedRootOption == .search)
        #expect(NSPasteboard.general.string(forType: .string) == sentinelClipboard)
        #expect(app.toast.visibleItems.isEmpty)

        // Re-invoking Open Command Panel while already on .root with accessibility focus on a lower item
        // clears accessibility focus and requests select-all focus on the search field.
        searchFocusEvents.removeAll()
        app.workbenchAccessibility.setScopedFocus(
            AccessibilityNodeID.commandPanelRootOption(2),
            in: rootScope
        )
        #expect(!searchFocused)
        #expect(app.presentPlaybackCommandPanel())
        #expect(app.workbenchAccessibility.mainFocus == nil)
        #expect(searchFocused)
        #expect(searchFocusEvents.last?.focused == true && searchFocusEvents.last?.selectsAll == true)
        #expect(app.playback.commandPanelPresentation?.selectedOrdinal == 0)

        // Overlong current cue is silently truncated at 512 characters.
        let overlongCue = String(repeating: "あ", count: 600)
        if var presentation = app.playback.commandPanelPresentation {
            presentation.currentCueText = overlongCue
            app.playback.presentCommandPanel(presentation)
        }
        #expect(app.pastePlaybackCommandPanelCurrentCue())
        #expect(app.playback.commandPanelPresentation?.query == String(repeating: "あ", count: 512))
        #expect(app.playback.commandPanelPresentation?.selectedOrdinal == 0)
    }
}

@MainActor
@Test
func playbackCommandPanelReturnToWorkbenchClosesPanelOverlayAndPreservesWorkbenchRoute() async throws {
    try await withKeyboardActionApp { app, _ in
        app.navigateWorkbench(to: .library, trigger: "test")
        app.playback.isPlaybackSurfaceExpanded = true
        let session = try #require(app.playback.beginSubtitleFocusSession(
            openSnapshot: keyboardActionOpenSnapshot(wasPlaying: false)
        ))
        #expect(session.publishInitialSnapshot(
            keyboardActionSnapshot(),
            token: session.token
        ))
        #expect(app.presentPlaybackCommandPanel())
        let options = try #require(app.playback.commandPanelPresentation?.rootOptions)
        let returnOrdinal = try #require(options.firstIndex(of: .returnToWorkbench))
        app.playback.selectPlaybackCommandPanelItem(at: returnOrdinal)
        app.workbenchAccessibility.setScopedFocus(
            AccessibilityNodeID.commandPanelRootOption(returnOrdinal),
            in: .commandPanel(.root)
        )

        #expect(app.openSelectedPlaybackCommandPanelItem())
        #expect(app.playback.commandPanelPresentation == nil)
        #expect(app.playback.subtitleFocusSession == nil)
        #expect(!app.playback.isPlaybackSurfaceExpanded)
        #expect(app.workbenchAccessibility.mainFocus == nil)
        #expect(app.workbenchLayout.currentRoute == .library)
    }
}

@MainActor
@Test
func playbackCommandPanelRootLiveSearchUpdatesExactCountAndLoadsResultsOnDemand() async throws {
    try await withKeyboardActionApp { app, _ in
        app.indexing.selectedFolders = [URL(fileURLWithPath: "/Media")]
        app.playback.isPlaybackSurfaceExpanded = true
        #expect(app.presentPlaybackCommandPanel())

        app.updatePlaybackCommandPanelQuery("keyboard action  ")
        #expect(app.search.searchQuery == "keyboard action  ")
        #expect(app.search.searchStatus == .searching)
        #expect(
            app.search.exactSearchResultTotalCount(
                matchingQuery: "keyboard action  "
            ) == nil
        )

        await app.search.searchTask?.value
        #expect(app.search.searchStatus == .completed)
        #expect(app.search.isCountOnlySearchSnapshot)
        #expect(app.search.loadedSearchResultCount == 0)
        #expect(app.search.searchFacetSnapshot == nil)
        #expect(
            app.search.exactSearchResultTotalCount(
                matchingQuery: "keyboard action  "
            ) == 30
        )
        #expect(
            app.search.exactSearchResultTotalCount(
                matchingQuery: "different query"
            ) == nil
        )

        let countOnlyGeneration = app.search.resultListGeneration
        #expect(app.submitPlaybackCommandPanelSearch())
        #expect(app.playback.commandPanelPresentation?.page == .searchResults)
        #expect(app.search.resultListGeneration > countOnlyGeneration)
        await app.search.searchTask?.value
        #expect(!app.search.isCountOnlySearchSnapshot)
        #expect(app.search.searchFacetSnapshot != nil)
        #expect(app.playback.commandPanelSearchWindow?.snapshot.totalCount == 30)
        #expect(app.playback.commandPanelSearchWindow?.snapshot.loadedItemCount == 30)

        // Unfiltered zero-hit live count directly settles as completed empty results with
        // an empty facet snapshot, avoiding both Calculating hangs and second scans.
        #expect(app.returnPlaybackCommandPanelToRoot())
        app.updatePlaybackCommandPanelQuery("definitely-not-a-matching-cue")
        await app.search.searchTask?.value
        #expect(!app.search.isCountOnlySearchSnapshot)
        #expect(app.search.searchFacetSnapshot == .empty)
        #expect(!app.search.isFacetSnapshotCalculating)
        #expect(
            app.search.exactSearchResultTotalCount(
                matchingQuery: "definitely-not-a-matching-cue"
            ) == 0
        )
        let zeroCountGeneration = app.search.resultListGeneration
        app.refreshSearchOnReappearanceIfNeeded()
        #expect(app.search.resultListGeneration == zeroCountGeneration)
        #expect(app.submitPlaybackCommandPanelSearch())
        #expect(app.playback.commandPanelPresentation?.page == .searchResults)
        #expect(app.search.resultListGeneration == zeroCountGeneration)
        #expect(!app.search.isCountOnlySearchSnapshot)
        #expect(app.search.searchFacetSnapshot == .empty)
        #expect(app.playback.commandPanelSearchWindow?.snapshot.totalCount == 0)

        // Exiting Playback after a Root count-only search automatically loads
        // full search results when Workbench Search reappears.
        #expect(app.returnPlaybackCommandPanelToRoot())
        app.updatePlaybackCommandPanelQuery("keyboard action cue 1")
        await app.search.searchTask?.value
        #expect(app.search.isCountOnlySearchSnapshot)
        #expect(app.search.loadedSearchResultCount == 0)
        app.refreshSearchOnReappearanceIfNeeded()
        await app.search.searchTask?.value
        #expect(!app.search.isCountOnlySearchSnapshot)
        #expect(app.search.loadedSearchResultCount > 0)
        #expect(app.search.searchFacetSnapshot != nil)
    }
}

@MainActor
@Test
func playbackCommandPanelFilteredZeroCountRecomputesFullFacetSnapshotOnSubmitAndReappearance() async throws {
    try await withKeyboardActionApp { app, _ in
        app.indexing.selectedFolders = [URL(fileURLWithPath: "/Media")]
        let zeroMatchingDurationFilter = CueFacetFilter(durations: [.fiveSecondsOrMore])
        app.applySearchFacetFilter(zeroMatchingDurationFilter)
        await app.search.searchTask?.value
        app.playback.isPlaybackSurfaceExpanded = true
        #expect(app.presentPlaybackCommandPanel())

        // (a) Submitting Return from Command Panel Root when filtered count is 0 runs full search
        //     to populate true facet counts and allow Reset to restore all hits.
        app.updatePlaybackCommandPanelQuery("keyboard action")
        await app.search.searchTask?.value
        #expect(app.search.isCountOnlySearchSnapshot)
        #expect(app.search.exactSearchResultTotalCount(matchingQuery: "keyboard action") == 0)

        #expect(app.submitPlaybackCommandPanelSearch())
        await app.search.searchTask?.value
        #expect(!app.search.isCountOnlySearchSnapshot)
        #expect(app.search.searchFacetSnapshot?.cueIDs.count == 30)
        #expect(app.search.searchResultTotalCount == 0)

        app.applySearchFacetFilter(CueFacetFilter())
        await app.search.searchTask?.value
        #expect(app.search.searchResultTotalCount == 30)
        #expect(app.search.loadedSearchResultCount == 30)

        // (b) Returning to Workbench Search without pressing Return also refreshes full facet counts
        //     when a filter kept a zero-hit live count in count-only mode.
        #expect(app.returnPlaybackCommandPanelToRoot())
        app.applySearchFacetFilter(zeroMatchingDurationFilter)
        await app.search.searchTask?.value

        app.updatePlaybackCommandPanelQuery("keyboard action cue 1")
        await app.search.searchTask?.value
        #expect(app.search.isCountOnlySearchSnapshot)
        #expect(app.search.exactSearchResultTotalCount(matchingQuery: "keyboard action cue 1") == 0)

        #expect(app.playback.dismissPlaybackCommandPanelFromUser())
        app.refreshSearchOnReappearanceIfNeeded()
        await app.search.searchTask?.value
        #expect(!app.search.isCountOnlySearchSnapshot)
        let unfilteredFacetCount = try #require(app.search.searchFacetSnapshot?.cueIDs.count)
        #expect(unfilteredFacetCount > 0)
        #expect(app.search.searchResultTotalCount == 0)

        app.applySearchFacetFilter(CueFacetFilter())
        await app.search.searchTask?.value
        #expect(app.search.searchResultTotalCount == unfilteredFacetCount)
        #expect(app.search.loadedSearchResultCount == unfilteredFacetCount)
    }
}

@MainActor
@Test
func playbackCommandPanelFirstPageRendersImmediatelyWithoutResettingOnExactCompletion() async throws {
    try await withKeyboardActionApp { app, _ in
        let source = keyboardActionSource()
        let results = (0..<150).map { ordinal in
            keyboardActionPlaylistSearchResult(
                id: Int64(500 + ordinal),
                videoPath: source.videoPath,
                subtitlePath: source.subtitlePath,
                startMilliseconds: (ordinal + 1) * 1_000,
                content: "command cue \(ordinal)"
            )
        }
        let firstPageResults = Array(results.prefix(100))

        app.playback.isPlaybackSurfaceExpanded = true
        #expect(app.presentPlaybackCommandPanelSearch(
            query: "command",
            startsSearch: false
        ))
        let generation = app.search.prepareSearch(
            appending: false,
            filterSet: SubtitleSearchFilterSet()
        )

        let didComplete = app.search.commitVisibleSearchPage(
            SubtitleSearchPage(
                results: firstPageResults,
                totalCount: 100,
                fileSummaries: [],
                countSnapshot: .exactProgress(
                    knownResultCount: 100,
                    knownFileCount: 1
                ),
                nextCursor: SubtitleSearchCursor(offset: 100),
                pageMode: .visibleWindow
            ),
            appending: false,
            offset: 0
        )
        #expect(!didComplete)
        app.synchronizePlaybackCommandPanelSearchResults()

        #expect(
            app.search.exactSearchResultTotalCount(matchingQuery: "command")
                == nil
        )
        let previewWindow = try #require(
            app.playback.commandPanelSearchWindow
        )
        #expect(previewWindow.snapshot.totalCount == 100)
        #expect(!previewWindow.snapshot.isComplete)
        #expect(previewWindow.selectedOrdinal == 0)
        let firstPageGeneration = previewWindow.snapshot.generation

        #expect(app.playback.restoreCommandPanelSearchSelection(at: 2))
        #expect(previewWindow.selectedOrdinal == 2)
        #expect(
            app.playback.commandPanelSearchKeyboardNavigationRequest?
                .targetOrdinal == 2
        )

        #expect(app.search.commitExactSearchPage(
            SubtitleSearchPage(
                results: Array(results.dropFirst(100)),
                renderableResultsOffset: 100,
                cueIDs: results.map(\.entryID),
                totalCount: 150,
                fileSummaries: [],
                countSnapshot: .exact(totalCount: 150, fileSummaryCount: 1)
            ),
            reportedResults: firstPageResults,
            generation: generation
        ))
        app.synchronizePlaybackCommandPanelSearchResults()

        #expect(
            app.search.exactSearchResultTotalCount(matchingQuery: "command")
                == 150
        )
        #expect(previewWindow.snapshot.totalCount == 150)
        #expect(previewWindow.snapshot.isComplete)
        #expect(previewWindow.snapshot.generation == firstPageGeneration)
        #expect(previewWindow.selectedOrdinal == 2)
        #expect(
            app.playback.commandPanelSearchKeyboardNavigationRequest?
                .targetOrdinal == 2
        )
    }
}

@MainActor
@Test
func playbackCommandPanelDatabaseSearchOpensCompletePlaylistOverlay() async throws {
    try await withKeyboardActionApp { app, _ in
        app.indexing.selectedFolders = [URL(fileURLWithPath: "/Media")]
        app.search.updateSearchFacetFilter(CueFacetFilter(
            durations: [.underOneSecond]
        ))
        app.playback.ensurePlayerInitialized()
        app.playback.isPlaybackSurfaceExpanded = true

        #expect(app.presentPlaybackCommandPanelSearch(
            query: "keyboard action",
            startsSearch: true
        ))
        await app.search.searchTask?.value
        app.synchronizePlaybackCommandPanelSearchResults()

        #expect(app.search.searchResults.count == 30)
        #expect(app.search.searchResults.count == 30)
        let selectedResult = try #require(
            app.search.searchResults.dropFirst().first
        )
        #expect(app.requestPlaybackCommandPanelSearchAction(
            .playFromThisCue,
            ordinal: 1
        ))
        app.refreshSearchPlaybackPlaylistSource(
            resultListGeneration: app.search.resultListGeneration
        )

        app.playback.playbackStatus = .paused
        #expect(app.handlePlaybackKeyDown(
            keyCode: 36,
            modifierFlagsRawValue: 0
        ))
        let session = try #require(app.playback.subtitleFocusSession)
        #expect(session.availableModules == [.current, .playlist, .collage])
        await app.playback.playbackSubtitleFocusInitialLoadTask?.value
        #expect(session.selectedModule == .playlist)

        let playlistWindow = try #require(session.playlistWindow)
        #expect(playlistWindow.snapshot.totalCount == 30)
        #expect(playlistWindow.selectedOrdinal == 1)
        #expect(
            playlistWindow.item(at: 1)?.identity
                == .search(selectedResult.entryID)
        )

        for expectedOrdinal in 2...3 {
            #expect(session.requestKeyboardNavigation(.forward))
            let request = try #require(session.keyboardNavigationRequest)
            #expect(request.targetOrdinal == expectedOrdinal)
            let datasetID = try #require(playlistWindow.reelDatasetID)
            #expect(session.commitReelSelection(
                PlaybackVirtualReelSelectionCommit(
                    datasetID: AnyHashable(datasetID),
                    generation: playlistWindow.snapshot.generation,
                    ordinal: expectedOrdinal
                ),
                module: .playlist
            ))
            #expect(playlistWindow.selectedOrdinal == expectedOrdinal)
        }
    }
}

@MainActor
@Test
func subtitleFocusCopyKeyCopiesExactCueAndKeepsPausedSession() async throws {
    try await withKeyboardActionApp { app, _ in
        let session = try #require(app.playback.beginSubtitleFocusSession(
            openSnapshot: keyboardActionOpenSnapshot(wasPlaying: true)
        ))
        let snapshot = keyboardActionSnapshot(
            lines: ["  exact first  ", "", "exact third"]
        )
        #expect(session.publishInitialSnapshot(snapshot, token: session.token))
        NSPasteboard.general.clearContents()

        #expect(app.handlePlaybackKeyDown(keyCode: 8, modifierFlagsRawValue: 0))
        #expect(NSPasteboard.general.string(forType: .string) == "  exact first  \n\nexact third")
        #expect(app.playback.subtitleFocusSession === session)
        #expect(session.activeKeyboardAction == nil)
        #expect(session.currentSnapshot?.selectedOrdinal == 12)
        #expect(app.playback.playbackStatus == .paused)
        #expect(app.toast.visibleItems.last?.request.message == "Cue Text Copied")
        #expect(app.playback.playbackViewModel?.feedback == nil)

        #expect(app.handlePlaybackKeyDown(keyCode: 7, modifierFlagsRawValue: 0))
        #expect(
            NSPasteboard.general.string(forType: .string)
                == "[exact first exact third](cueseeker://cue?id=13)"
        )
        #expect(
            app.toast.visibleItems.last?.request.message
                == "Deep Link Copied"
        )
        #expect(app.playback.playbackViewModel?.feedback == nil)

        #expect(app.handlePlaybackKeyDown(
            keyCode: 8,
            modifierFlagsRawValue: 0,
            isRepeat: true
        ))
        #expect(session.activeKeyboardAction == nil)
    }
}

@MainActor
@Test
func subtitleFocusExcerptKeySavesIdempotentlyAndKeepsPausedSession() async throws {
    try await withKeyboardActionApp { app, database in
        let excerptDatabase = try #require(app.excerpt.database)
        let session = try #require(app.playback.beginSubtitleFocusSession(
            openSnapshot: keyboardActionOpenSnapshot(wasPlaying: true)
        ))
        let snapshot = keyboardActionSnapshot(
            lines: ["  exact first  ", "", "exact third"]
        )
        #expect(session.publishInitialSnapshot(snapshot, token: session.token))
        let tableRevisionBefore = app.excerpt.tableDataRevision

        #expect(app.handlePlaybackKeyDown(keyCode: 1, modifierFlagsRawValue: 0))
        #expect(session.activeKeyboardAction == nil)
        #expect(try await saveThroughExcerptDestinationMenu(app))

        let saved = try #require(try excerptDatabase.excerpt(
            subtitleFile: URL(fileURLWithPath: keyboardActionSource().subtitlePath),
            startMilliseconds: 12_000,
            endMilliseconds: 12_900
        ))
        #expect(saved.content == "keyboard action cue 12")
        #expect(try excerptDatabase.excerpts().count == 1)
        #expect(app.excerpt.tableDataRevision == tableRevisionBefore)
        #expect(app.playback.subtitleFocusSession === session)
        #expect(session.currentSnapshot?.selectedOrdinal == 12)
        #expect(app.playback.playbackStatus == .paused)

        // The same cue and the same list a second time writes nothing more.
        #expect(app.handlePlaybackKeyDown(keyCode: 1, modifierFlagsRawValue: 0))
        #expect(!(try await saveThroughExcerptDestinationMenu(app)))

        #expect(try excerptDatabase.excerpts().count == 1)
        #expect(app.excerpt.tableDataRevision == tableRevisionBefore)
        #expect(app.playback.subtitleFocusSession === session)
        #expect(app.playback.playbackStatus == .paused)
    }
}

@MainActor
@Test
func subtitleFocusExcerptIdentityDistinguishesSameTimeSiblingCues() async throws {
    try await withKeyboardActionApp { app, database in
        let excerptDatabase = try #require(app.excerpt.database)
        let session = try #require(app.playback.beginSubtitleFocusSession(
            openSnapshot: keyboardActionOpenSnapshot(wasPlaying: false)
        ))
        var cues = (6..<16).map { keyboardActionCue(ordinal: $0) }
        let firstCue = keyboardActionSiblingCue(
            id: 13,
            ordinal: 12,
            eventIndex: 120,
            displayOrder: 0,
            content: "same-time first"
        )
        let secondCue = keyboardActionSiblingCue(
            id: 14,
            ordinal: 13,
            eventIndex: 121,
            displayOrder: 1,
            content: "same-time second"
        )
        cues[6] = firstCue
        cues[7] = secondCue
        let snapshot = SubtitleFocusSnapshot(
            totalCount: 20,
            selectedOrdinal: 12,
            cues: cues
        )
        #expect(session.publishInitialSnapshot(snapshot, token: session.token))
        let tableRevisionBefore = app.excerpt.tableDataRevision

        #expect(app.handlePlaybackKeyDown(keyCode: 1, modifierFlagsRawValue: 0))
        #expect(try await saveThroughExcerptDestinationMenu(app))
        #expect(app.excerpt.tableDataRevision == tableRevisionBefore)
        #expect(session.commitReelSelection(PlaybackVirtualReelSelectionCommit(
            datasetID: AnyHashable(PlaybackOverlayModule.current.rawValue),
            generation: UInt64(session.token.sessionGeneration),
            ordinal: 13
        )))

        #expect(app.handlePlaybackKeyDown(keyCode: 1, modifierFlagsRawValue: 0))
        #expect(try await saveThroughExcerptDestinationMenu(app))
        #expect(app.excerpt.tableDataRevision == tableRevisionBefore)

        let savedFirst = try #require(try excerptDatabase.excerpt(cueID: firstCue.id))
        let savedSecond = try #require(try excerptDatabase.excerpt(cueID: secondCue.id))
        #expect(savedFirst.id != savedSecond.id)
        #expect(savedFirst.content == "keyboard action cue 12")
        #expect(savedSecond.content == "keyboard action cue 13")
        #expect(try excerptDatabase.excerpts().count == 2)

        #expect(app.handlePlaybackKeyDown(keyCode: 1, modifierFlagsRawValue: 0))
        #expect(!(try await saveThroughExcerptDestinationMenu(app)))
        #expect(try excerptDatabase.excerpts().count == 2)
        #expect(app.excerpt.tableDataRevision == tableRevisionBefore)
        #expect(session.currentSnapshot?.selectedCue == secondCue)
        #expect(app.playback.playbackStatus == .paused)
    }
}

@MainActor
@Test
func subtitleFocusDownThenExcerptSavesTheFinalSettledCue() async throws {
    try await withKeyboardActionApp { app, database in
        let excerptDatabase = try #require(app.excerpt.database)
        let session = try #require(app.playback.beginSubtitleFocusSession(
            openSnapshot: keyboardActionOpenSnapshot(wasPlaying: false)
        ))
        #expect(session.publishInitialSnapshot(
            keyboardActionSnapshot(),
            token: session.token
        ))

        #expect(session.requestKeyboardNavigation(.forward))
        let navigation = try #require(session.keyboardNavigationRequest)
        #expect(session.requestKeyboardAction(.excerpt) == .deferred)
        session.noteCueReelMotion(true)
        #expect(session.commitReelSelection(PlaybackVirtualReelSelectionCommit(
            datasetID: AnyHashable(navigation.contentDatasetID),
            generation: navigation.contentGeneration,
            ordinal: navigation.targetOrdinal
        )))
        session.noteCueReelMotion(false)
        let execution = try #require(
            session.consumeDeferredKeyboardActionIfReady()
        )

        #expect(execution.context.cue.ordinal == 13)
        #expect(app.executePlaybackSubtitleFocusAction(execution))
        #expect(session.activeKeyboardAction == nil)
        #expect(try await saveThroughExcerptDestinationMenu(app))

        #expect(try excerptDatabase.excerpt(cueID: 13) == nil)
        let saved = try #require(try excerptDatabase.excerpt(cueID: 14))
        #expect(saved.content == "keyboard action cue 13")
        #expect(app.playback.subtitleFocusSession === session)
        #expect(session.currentSnapshot?.selectedOrdinal == 13)
        #expect(app.playback.playbackStatus == .paused)
    }
}

@MainActor
@Test
func playbackPlaylistExcerptItemWithoutACueIdentityOpensNoDestinationMenu() async throws {
    try await withKeyboardActionApp { app, database in
        let excerptDatabase = try #require(app.excerpt.database)
        let excerpt = Excerpt(
            id: 801,
            subtitlePath: "/subtitle/playlist-excerpt.ass",
            subtitleFormat: .ass,
            videoPath: "/video/playlist-excerpt.mkv",
            videoName: "playlist-excerpt.mkv",
            startMilliseconds: 31_000,
            endMilliseconds: 31_900,
            content: "existing playlist excerpt",
            isValid: true,
            createdAt: "2026-07-15T00:00:00Z"
        )
        let item = PlaybackPlaylistItem(
            excerpt: excerpt,
            cuePresentation: nil,
            ordinal: 0
        )
        let (session, window) = try await beginKeyboardActionPlaylistSession(
            app: app,
            item: item
        )

        #expect(app.handlePlaybackKeyDown(keyCode: 1, modifierFlagsRawValue: 0))

        // Nothing identifies the cue, so there is no destination to offer and
        // nothing to write.
        #expect(app.playback.excerptDestinationMenu == nil)
        #expect(app.toast.visibleItems.last?.request.message == "No Subtitle")
        #expect(app.playback.playbackViewModel?.feedback == nil)
        #expect(try excerptDatabase.excerpts().count == 0)
        #expect(session.activeKeyboardAction == nil)
        #expect(app.playback.subtitleFocusSession === session)
        #expect(window.selectedOrdinal == 0)
    }
}

@MainActor
@Test
func playbackPlaylistEnterDispatchesSelectedTargetAndDestroysOverlaySession() async throws {
    try await withKeyboardActionApp { app, _ in
        // A cue the library holds: one it no longer holds does not play.
        let result = keyboardActionPlaylistSearchResult(
            id: 14,
            videoPath: "/video/playlist-target.mkv",
            subtitlePath: "/subtitle/playlist-target.ass",
            startMilliseconds: 41_000,
            content: "playlist play target"
        )
        let item = PlaybackPlaylistItem(searchResult: result, ordinal: 0)
        let (session, _) = try await beginKeyboardActionPlaylistSession(
            app: app,
            item: item
        )

        let execution: PlaybackSubtitleFocusActionExecution
        switch session.requestKeyboardAction(.playFromThisCue) {
        case .ready(let readyExecution):
            execution = readyExecution
        case .deferred, .rejected:
            Issue.record("Expected an immediately ready Playlist play action")
            return
        }
        #expect(app.executePlaybackSubtitleFocusAction(execution))
        app.playback.cancelPendingPlaybackOpenTask()

        #expect(app.playback.subtitleFocusSession == nil)
        #expect(session.state == .closed)
        #expect(app.search.selectedSearchResult == result)
        #expect(app.playback.playbackViewModel?.feedback == nil)
    }
}

@MainActor
@Test
func playbackOverlayPlayActionUsesExactCueThenDestroysSession() async throws {
    try await withKeyboardActionApp { app, _ in
        let session = try #require(app.playback.beginSubtitleFocusSession(
            openSnapshot: keyboardActionOpenSnapshot(wasPlaying: false)
        ))
        #expect(session.publishInitialSnapshot(
            keyboardActionSnapshot(),
            token: session.token
        ))
        let execution: PlaybackSubtitleFocusActionExecution
        switch session.requestKeyboardAction(.playFromThisCue) {
        case .ready(let readyExecution):
            execution = readyExecution
        case .deferred, .rejected:
            Issue.record("Expected an immediately ready play action")
            return
        }
        var receivedContext: PlaybackSubtitleFocusActionContext?
        app.settings.autoPauseAfterCueFinishesEnabled = true
        app.playback.beginCueAutoStopPlayback()
        app.playback.activateCueAutoStopBoundary(PlaybackAutoStopBoundary(
            startMilliseconds: 10_000,
            endMilliseconds: 20_000
        ))
        let itemGeneration = app.playback.cuePlaybackGeneration

        let didExecute = app.executePlaybackSubtitleFocusAction(
            execution,
            playCurrentCue: { context in
                #expect(app.playback.subtitleFocusSession == nil)
                #expect(session.state == .closed)
                #expect(!session.isActive)
                receivedContext = context
                app.playback.handleCueAutoPauseSeekCommitted(
                    toMilliseconds: context.cue.startMilliseconds
                )
                return true
            }
        )

        #expect(didExecute)
        #expect(receivedContext == execution.context)
        #expect(receivedContext?.cue.startMilliseconds == 12_000)
        #expect(app.playback.cuePlaybackGeneration == itemGeneration)
        #expect(app.playback.autoSwitchGapState == .nonGap)
        #expect(app.playback.activeCueAutoPauseBoundary?.endMilliseconds == 20_000)
        #expect(app.playback.cueAutoPauseState == .armed)
        #expect(app.playback.subtitleFocusSession == nil)
        #expect(session.state == .closed)
        #expect(app.playback.playbackStatus == .playing)
        #expect(app.playback.playbackViewModel?.feedback == nil)
    }
}

@MainActor
@Test
func subtitleFocusExcerptOpensTheDestinationMenuAndSavingRemembersTheList() async throws {
    try await withKeyboardActionApp { app, _ in
        let session = try #require(app.playback.beginSubtitleFocusSession(
            openSnapshot: keyboardActionOpenSnapshot(wasPlaying: false)
        ))
        #expect(session.publishInitialSnapshot(
            keyboardActionSnapshot(),
            token: session.token
        ))
        let execution: PlaybackSubtitleFocusActionExecution
        switch session.requestKeyboardAction(.excerpt) {
        case .ready(let readyExecution):
            execution = readyExecution
        case .deferred, .rejected:
            Issue.record("Expected an immediately ready Excerpt action")
            return
        }

        #expect(app.executePlaybackSubtitleFocusAction(execution))

        let menu = try #require(app.playback.excerptDestinationMenu)
        #expect(menu.surface == .playbackOverlay)
        #expect(menu.cueID == execution.context.cue.id)
        // Nothing is written by opening the menu, and the player says nothing
        // either: the result is a Toast once a destination is chosen.
        #expect(app.playback.playbackViewModel?.feedback == nil)

        // The same key again closes the menu it opened.
        switch session.requestKeyboardAction(.excerpt) {
        case .ready(let readyExecution):
            #expect(app.executePlaybackSubtitleFocusAction(readyExecution))
        case .deferred, .rejected:
            Issue.record("Expected the second Excerpt action to be ready")
            return
        }
        #expect(app.playback.excerptDestinationMenu == nil)

        let tableRevisionBefore = app.excerpt.tableDataRevision
        app.excerpt.markTableRowsLoaded(totalSavedRowCount: 7)

        #expect(app.excerpt.saveExcerpt(
            cueID: execution.context.cue.id,
            toListID: ExcerptListIdentity.defaultListID,
            listName: app.excerpt.listName(id: ExcerptListIdentity.defaultListID),
            report: .toast
        ))
        await app.excerpt.mutationTask?.value

        #expect(app.excerpt.tableDataRevision == tableRevisionBefore)
        #expect(!app.excerpt.tableRowsNeedReload)
        #expect(app.excerpt.tableTotalSavedRowCount == 7)
        #expect(app.excerpt.recentSaveListID == ExcerptListIdentity.defaultListID)
        #expect(app.settings.recentExcerptSaveListID == ExcerptListIdentity.defaultListID)
    }
}

/// What the footer's menu does when a destination is picked: the cue the menu
/// carries is written to that list through the one saver every surface shares.
@MainActor
@discardableResult
private func saveThroughExcerptDestinationMenu(
    _ app: AppCoordinator,
    toListID listID: Int64 = ExcerptListIdentity.defaultListID
) async throws -> Bool {
    let menu = try #require(app.playback.excerptDestinationMenu)
    let saved = app.excerpt.saveExcerpt(
        cueID: menu.cueID,
        toListID: listID,
        listName: app.excerpt.listName(id: listID),
        report: .toast
    )
    await app.excerpt.mutationTask?.value
    app.playback.closeExcerptDestinationMenu()
    return saved
}

@MainActor
private func withKeyboardActionApp(
    _ body: (AppCoordinator, IndexingDatabase) async throws -> Void
) async throws {
    let suiteName = "CueSeekerSubtitleFocusKeyboardActionTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let fixtureRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent(
            "CueSeekerSubtitleFocusKeyboardActionTests-\(UUID().uuidString)",
            isDirectory: true
        )
    let databaseURL = fixtureRoot.appendingPathComponent("keyboard-actions.sqlite")
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        try? FileManager.default.removeItem(at: fixtureRoot)
    }
    try FileManager.default.createDirectory(
        at: fixtureRoot,
        withIntermediateDirectories: true
    )

    _ = NSApplication.shared
    let app = AppCoordinator(userDefaults: userDefaults, databaseURL: databaseURL)
    let database = try #require(app.indexingDatabase)
    _ = try app.excerpt.database?.createExcerptList(name: "Default")
    app.excerpt.reloadListOverview()
    await app.excerpt.listOverviewTask?.value
    let source = keyboardActionSource()
    try database.replaceEntries(
        subtitleFile: URL(fileURLWithPath: source.subtitlePath),
        videoFile: URL(fileURLWithPath: source.videoPath),
        entries: (0..<30).map { ordinal in
            let startMilliseconds = ordinal == 13 ? 12_000 : ordinal * 1_000
            return SubtitleEntry(
                sequenceNumber: ordinal + 1,
                startTimecode: "\(startMilliseconds)",
                endTimecode: "\(startMilliseconds + 900)",
                startMilliseconds: startMilliseconds,
                endMilliseconds: startMilliseconds + 900,
                text: "keyboard action cue \(ordinal)"
            )
        }
    )
    app.search.selectResult(SubtitleSearchResult(
        entryID: 1,
        subtitlePath: source.subtitlePath,
        subtitleFormat: source.subtitleFormat,
        videoPath: source.videoPath,
        videoName: "Keyboard Action Video",
        startMilliseconds: 12_000,
        endMilliseconds: 12_900,
        content: "selected cue",
        cueLines: ["selected cue"]
    ))
    app.playback.playbackViewModel = PlaybackViewModel(player: PlaybackPlayer())
    app.playback.playbackStatus = .paused
    try await body(app, database)
}

@MainActor
private func beginKeyboardActionPlaylistSession(
    app: AppCoordinator,
    item: PlaybackPlaylistItem
) async throws -> (
    PlaybackSubtitleFocusSessionStore,
    PlaybackPlaylistSessionWindowStore
) {
    let source = PlaybackPlaylistSource(
        kind: item.target.playbackPlaylistSourceKind,
        totalCount: 1
    ) { ordinal in
        ordinal == 0 ? item : nil
    }
    app.playback.setPlaylistSource(source)
    let session = try #require(app.playback.beginSubtitleFocusSession(
        openSnapshot: keyboardActionOpenSnapshot(wasPlaying: false)
    ))
    #expect(session.publishInitialSnapshot(
        keyboardActionSnapshot(),
        token: session.token
    ))
    let window = try #require(session.playlistWindow)
    #expect(window.snapshot.loadedItemCount == 1)
    #expect(session.selectedModule == .playlist)
    return (session, window)
}

private func keyboardActionPlaylistSearchResult(
    id: Int64,
    videoPath: String,
    subtitlePath: String,
    startMilliseconds: Int,
    content: String,
    displayTitle: String = "",
    cueGroupLines: [String]? = nil
) -> SubtitleSearchResult {
    SubtitleSearchResult(
        entryID: id,
        cueGroupID: id + 1,
        cueEventIndex: Int(id),
        cueDisplayOrder: 0,
        primaryGroupIndex: 0,
        subtitlePath: subtitlePath,
        subtitleFormat: .ass,
        videoPath: videoPath,
        videoName: URL(fileURLWithPath: videoPath).lastPathComponent,
        displayTitle: displayTitle,
        startMilliseconds: startMilliseconds,
        endMilliseconds: startMilliseconds + 900,
        content: content,
        cueLines: [content],
        cueGroupLines: cueGroupLines ?? [content],
        searchRank: 0
    )
}
@Test
func playlistItemCueGroupCopyTextPreservesSourceOrder() {
    let result = SubtitleSearchResult(
        entryID: 55,
        cueGroupID: 56,
        cueEventIndex: 2,
        cueDisplayOrder: 1,
        primaryGroupIndex: 1,
        subtitlePath: "/Media/Show.ass",
        subtitleFormat: .ass,
        videoPath: "/Media/Show.mkv",
        videoName: "Show.mkv",
        displayTitle: "Show",
        startMilliseconds: 10_000,
        endMilliseconds: 12_000,
        content: "Second line",
        cueLines: ["Second line"],
        cueGroupLines: ["First line", "Second line", "Third line"],
        searchRank: 0
    )
    let item = PlaybackPlaylistItem(searchResult: result, ordinal: 0)
    #expect(item.primaryCueText == "Second line")
    #expect(item.additionalCueTexts == ["First line", "Third line"])
    #expect(item.cueGroupCopyText == "First line\nSecond line\nThird line")
}

@MainActor
@Test
func playbackFooterMoreMenuDualMenuShortcutsCueGroupToggleAndEmptyStates() async throws {
    try await withKeyboardActionApp { app, _ in
        let source = keyboardActionSource()
        let libraryDatabase = try #require(app.library.libraryDatabase)
        let recordedSubtitle = try #require(
            try libraryDatabase.videoSubtitles(
                forVideoFile: URL(fileURLWithPath: source.videoPath)
            )?.subtitles.first
        )
        app.indexing.selectedFolders = [URL(fileURLWithPath: "/Media")]
        app.playback.playbackSubtitle = recordedSubtitle
        app.playback.isPlaybackSurfaceExpanded = true

        // 1. Current (local): More menu includes Reveal + divider + Copy Cue + Copy Deep Link, never Copy Cue Group Text.
        let currentSession = try #require(app.playback.beginSubtitleFocusSession(
            openSnapshot: PlaybackSubtitleFocusOpenSnapshot(
                source: SubtitleFocusSourceIdentity(
                    subtitleFileID: recordedSubtitle.subtitleFileID,
                    videoPath: source.videoPath,
                    subtitlePath: source.subtitlePath,
                    subtitleFormat: source.subtitleFormat
                ),
                timestampMilliseconds: 12_500,
                wasPlaying: false
            )
        ))
        #expect(currentSession.publishInitialSnapshot(
            keyboardActionSnapshot(lines: ["Current cue text"]),
            token: currentSession.token
        ))
        // Copy Cue Group Text (G = keyCode 5) is unbound on Current
        #expect(!app.handlePlaybackKeyDown(keyCode: 5, modifierFlagsRawValue: 0))
        // Press M (keyCode 46) opens More menu
        #expect(app.handlePlaybackKeyDown(keyCode: 46, modifierFlagsRawValue: 0))
        let currentMore = try #require(app.playback.footerMoreMenu)
        #expect(currentMore.surface == .playbackOverlay)
        #expect(currentMore.shortcutSurface == .playbackOverlayCurrent)
        #expect(currentMore.items.compactMap(\.shortcutAction) == [
            .revealInFinder, .copyCueText, .copyDeepLink,
        ])
        #expect(currentMore.items[1].isDivider)

        // While More is open, pressing S (keyCode 1) closes More and opens Save to Excerpt List
        #expect(app.handlePlaybackKeyDown(keyCode: 1, modifierFlagsRawValue: 0))
        #expect(app.playback.footerMoreMenu == nil)
        #expect(app.playback.excerptDestinationMenu?.surface == .playbackOverlay)

        // While Save to Excerpt List is open, pressing M switches back to More
        #expect(app.handlePlaybackKeyDown(keyCode: 46, modifierFlagsRawValue: 0))
        #expect(app.playback.excerptDestinationMenu == nil)
        #expect(app.playback.footerMoreMenu?.surface == .playbackOverlay)

        // While More is open, pressing G (hidden on Current) keeps More open
        #expect(app.handlePlaybackKeyDown(keyCode: 5, modifierFlagsRawValue: 0))
        #expect(app.playback.footerMoreMenu != nil)

        // While More is open, DS5 West (☐ -> default C) closes More and copies cue text
        NSPasteboard.general.clearContents()
        #expect(app.playback.handlePlaybackControllerInput(.button(.west, isRepeat: false)))
        #expect(app.playback.footerMoreMenu == nil)
        #expect(NSPasteboard.general.string(forType: .string) == "Current cue text")
        #expect(app.playback.dismissPlaybackSubtitleFocusFromUser())

        // 2. Subtitle Playlist (remote + Show Cue Group toggle):
        let remoteItem = PlaybackPlaylistItem(
            searchResult: keyboardActionPlaylistSearchResult(
                id: 9_001,
                videoPath: "https://example.com/dav/Show.mkv",
                subtitlePath: "https://example.com/dav/Show.ass",
                startMilliseconds: 12_000,
                content: "Line B",
                cueGroupLines: ["Line A", "Line B", "Line C"]
            ),
            ordinal: 0
        )
        let (_, _) = try await beginKeyboardActionPlaylistSession(app: app, item: remoteItem)

        // Remote subtitle: Reveal in Finder (F = keyCode 3) returns false when closed
        #expect(!app.handlePlaybackKeyDown(keyCode: 3, modifierFlagsRawValue: 0))

        // Show Cue Group OFF: Copy Cue Group Text (G) returns false when closed
        app.settings.cueGroupPresentation.set(false)
        #expect(!app.handlePlaybackKeyDown(keyCode: 5, modifierFlagsRawValue: 0))

        // Open More menu with Show Cue Group ON: omits Reveal + divider, includes Copy Cue Group Text before Copy Deep Link
        app.settings.cueGroupPresentation.set(true)
        #expect(app.handlePlaybackKeyDown(keyCode: 46, modifierFlagsRawValue: 0))
        let playlistMore = try #require(app.playback.footerMoreMenu)
        #expect(playlistMore.items.compactMap(\.shortcutAction) == [
            .copyCueText, .copyCueGroupText, .copyDeepLink,
        ])
        #expect(playlistMore.items.allSatisfy { !$0.isDivider })

        // Toggling Show Cue Group keeps More open and removes/inserts Copy Cue Group Text in place.
        app.settings.cueGroupPresentation.set(false)
        #expect(app.playback.footerMoreMenu?.openID == playlistMore.openID)
        #expect(playlistMore.items.compactMap(\.shortcutAction) == [
            .copyCueText, .copyDeepLink,
        ])
        // Pressing G while Copy Cue Group Text is removed does not close or fire the action.
        NSPasteboard.general.clearContents()
        #expect(app.handlePlaybackKeyDown(keyCode: 5, modifierFlagsRawValue: 0))
        #expect(app.playback.footerMoreMenu?.openID == playlistMore.openID)
        #expect(NSPasteboard.general.string(forType: .string) == nil)

        app.settings.cueGroupPresentation.set(true)
        #expect(app.playback.footerMoreMenu?.openID == playlistMore.openID)
        #expect(playlistMore.items.compactMap(\.shortcutAction) == [
            .copyCueText, .copyCueGroupText, .copyDeepLink,
        ])

        // Switching language while More is open keeps it open, refreshes titles live, and preserves semantic IDs.
        let englishPlaylistIDs = WorkbenchCardMenuItem.selectableItemIDs(in: playlistMore.items)
        let englishCopyCueTitle = playlistMore.items[0].title
        app.settings.localization.set(.simplifiedChinese)
        #expect(app.playback.footerMoreMenu?.openID == playlistMore.openID)
        #expect(playlistMore.items[0].title != englishCopyCueTitle)
        #expect(WorkbenchCardMenuItem.selectableItemIDs(in: playlistMore.items) == englishPlaylistIDs)
        app.settings.localization.set(.english)

        // Plain Cmd+C yields to text copy when an editable input is focused even if Copy Cue Text is rebound to Cmd+C while More is open.
        let cmdCKey = PlaybackShortcutKey(keyCode: 8, modifierFlags: .command)
        app.settings.playbackShortcuts.set(cmdCKey, for: .copyCueText)
        NSPasteboard.general.clearContents()
        #expect(!app.handlePlaybackKeyDown(
            keyCode: 8,
            modifierFlagsRawValue: NSEvent.ModifierFlags.command.rawValue,
            textInputState: .init(isEditableFocused: true, hasMarkedText: false)
        ))
        #expect(app.playback.footerMoreMenu?.openID == playlistMore.openID)
        #expect(NSPasteboard.general.string(forType: .string) == nil)
        #expect(app.handlePlaybackKeyDown(
            keyCode: 8,
            modifierFlagsRawValue: NSEvent.ModifierFlags.command.rawValue,
            textInputState: .init(isEditableFocused: false, hasMarkedText: false)
        ))
        #expect(app.playback.footerMoreMenu == nil)
        #expect(NSPasteboard.general.string(forType: .string) == "Line B")
        app.settings.playbackShortcuts.reset(.copyCueText)

        // Open Save to Excerpt List via shortcut, then toggle Show Cue Group -> stays open
        app.settings.cueGroupPresentation.set(true)
        let localItem = PlaybackPlaylistItem(
            searchResult: keyboardActionPlaylistSearchResult(
                id: 1,
                videoPath: source.videoPath,
                subtitlePath: source.subtitlePath,
                startMilliseconds: 12_000,
                content: "Line B",
                cueGroupLines: ["Line A", "Line B", "Line C"]
            ),
            ordinal: 0
        )
        #expect(app.playback.dismissPlaybackSubtitleFocusFromUser())
        let (_, _) = try await beginKeyboardActionPlaylistSession(app: app, item: localItem)
        #expect(app.handlePlaybackKeyDown(keyCode: 1, modifierFlagsRawValue: 0))
        #expect(app.playback.excerptDestinationMenu?.surface == .playbackOverlay)
        app.settings.cueGroupPresentation.set(false)
        #expect(app.playback.excerptDestinationMenu?.surface == .playbackOverlay)

        // With Show Cue Group ON while Save to Excerpt List is open, pressing G closes menu and copies full group in source order
        app.settings.cueGroupPresentation.set(true)
        NSPasteboard.general.clearContents()
        #expect(app.handlePlaybackKeyDown(keyCode: 5, modifierFlagsRawValue: 0))
        #expect(app.playback.excerptDestinationMenu == nil)
        #expect(NSPasteboard.general.string(forType: .string) == "Line A\nLine B\nLine C")
        #expect(app.toast.visibleItems.last?.request.message == L("toast.table.cue_group_text_copied"))
        #expect(app.playback.dismissPlaybackSubtitleFocusFromUser())

        // 3. Empty Command Panel secondary pages reject action shortcuts & Return
        #expect(app.presentPlaybackCommandPanel())
        #expect(app.presentPlaybackCommandPanelPage(.recentVideos))
        #expect(app.playback.playbackCommandPanelItemCount(for: .recentVideos) == 0)
        for keyCode: UInt16 in [46, 1, 8, 3, 36] {
            #expect(!app.handlePlaybackKeyDown(keyCode: keyCode, modifierFlagsRawValue: 0))
        }
        #expect(app.playback.footerMoreMenu == nil)

        #expect(app.returnPlaybackCommandPanelToRoot())
        #expect(app.presentPlaybackCommandPanelPage(.recentExcerpts))
        // Non-empty Recent Excerpt Lists: More menu has Edit Excerpt List (E) + divider + Delete (no shortcut)
        if let firstListID = app.excerpt.commandPanelRecentExcerpts(heldPage: nil).first?.id {
            #expect(app.handlePlaybackKeyDown(keyCode: 46, modifierFlagsRawValue: 0))
            let excerptMore = try #require(app.playback.footerMoreMenu)
            #expect(excerptMore.shortcutSurface == .commandPanelRecentExcerpts)
            #expect(excerptMore.items.count == 3)
            #expect(excerptMore.items[0].shortcutAction == .editExcerptList)
            #expect(excerptMore.items[1].isDivider)
            #expect(excerptMore.items[2].isDestructive)
            #expect(excerptMore.items[2].shortcutAction == nil)
            // Pressing M again closes More menu
            #expect(app.handlePlaybackKeyDown(keyCode: 46, modifierFlagsRawValue: 0))
            #expect(app.playback.footerMoreMenu == nil)

            // Remove all excerpt lists to verify 0-item empty state rejects M, E, Return
            #expect(app.deleteExcerptList(id: firstListID))
            #expect(app.returnPlaybackCommandPanelToRoot())
            #expect(app.presentPlaybackCommandPanelPage(.recentExcerpts))
        }
        #expect(app.playback.playbackCommandPanelItemCount(for: .recentExcerpts) == 0)
        for keyCode: UInt16 in [46, 14, 36] {
            #expect(!app.handlePlaybackKeyDown(keyCode: keyCode, modifierFlagsRawValue: 0))
        }
        #expect(app.playback.footerMoreMenu == nil)
        #expect(app.playback.dismissPlaybackCommandPanelFromUser())
    }
}
}

private extension PlaybackPlaylistItemTarget {
    var playbackPlaylistSourceKind: PlaybackPlaylistSourceKind {
        switch self {
        case .search:
            .search
        case .excerpt:
            .excerpt
        }
    }
}

private func keyboardActionOpenSnapshot(
    wasPlaying: Bool
) -> PlaybackSubtitleFocusOpenSnapshot {
    PlaybackSubtitleFocusOpenSnapshot(
        source: keyboardActionSource(),
        timestampMilliseconds: 12_500,
        wasPlaying: wasPlaying
    )
}

private func keyboardActionSource() -> SubtitleFocusSourceIdentity {
    SubtitleFocusSourceIdentity(
        videoPath: "/Media/Keyboard-Actions.mkv",
        subtitlePath: "/Media/Keyboard-Actions.srt",
        subtitleFormat: .srt
    )
}

private func keyboardActionSnapshot(
    lines: [String]? = nil
) -> SubtitleFocusSnapshot {
    SubtitleFocusSnapshot(
        totalCount: 20,
        selectedOrdinal: 12,
        cues: (6..<16).map { ordinal in
            keyboardActionCue(
                ordinal: ordinal,
                lines: ordinal == 12 ? lines : nil
            )
        }
    )
}

private func keyboardActionCue(
    ordinal: Int,
    lines: [String]? = nil
) -> SubtitleFocusCue {
    SubtitleFocusCue(
        id: Int64(ordinal + 1),
        cueGroupID: Int64(ordinal + 1_001),
        ordinal: ordinal,
        eventIndex: ordinal,
        displayOrder: 0,
        startMilliseconds: ordinal * 1_000,
        endMilliseconds: ordinal * 1_000 + 900,
        content: lines?.joined(separator: "\n") ?? "keyboard action cue \(ordinal)"
    )
}

private func keyboardActionSiblingCue(
    id: Int64,
    ordinal: Int,
    eventIndex: Int,
    displayOrder: Int,
    content: String
) -> SubtitleFocusCue {
    SubtitleFocusCue(
        id: id,
        cueGroupID: 500,
        ordinal: ordinal,
        eventIndex: eventIndex,
        displayOrder: displayOrder,
        startMilliseconds: 12_000,
        endMilliseconds: 12_900,
        content: content
    )
}

private func keyboardActionContext(
    cue: SubtitleFocusCue
) -> PlaybackSubtitleFocusActionContext {
    PlaybackSubtitleFocusActionContext(
        source: keyboardActionSource(),
        cue: cue
    )
}
