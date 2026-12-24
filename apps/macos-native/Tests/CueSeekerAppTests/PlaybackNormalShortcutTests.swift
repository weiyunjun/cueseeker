import AppKit
import Carbon.HIToolbox
import Combine
import CueSeekerCore
import CueSeekerPlayback
import Foundation
import Testing
@testable import CueSeekerApp

@Suite(.serialized)
@MainActor
struct PlaybackNormalShortcutTests {
@Test
func selectedTextCopyUsesRequiredToast() throws {
    try withNormalPlaybackApp { app, _ in
        let viewModel = try #require(app.playback.playbackViewModel)
        app.playback.copyPlaybackSelectedText("selected text")

        #expect(app.toast.visibleItems.last?.request.message == "Selected Text Copied")
        #expect(app.toast.visibleItems.last?.request.icon == .copy)
        #expect(viewModel.feedback == nil)
    }
}

@MainActor
@Test
func normalPlaybackQToggleSubtitlesWhileSAndCDoNothing() throws {
    try withNormalPlaybackApp { app, database in
        let excerptDatabase = try #require(app.excerpt.database)
        let viewModel = try #require(app.playback.playbackViewModel)

        #expect(viewModel.areSubtitlesVisible)
        #expect(app.handlePlaybackKeyDown(keyCode: 12, modifierFlagsRawValue: 0))
        #expect(!viewModel.areSubtitlesVisible)
        #expect(viewModel.feedback?.text == "Subtitles Off")

        let feedbackAfterQ = viewModel.feedback
        #expect(!app.handlePlaybackKeyDown(keyCode: 1, modifierFlagsRawValue: 0))
        #expect(!app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_G), modifierFlagsRawValue: 0))

        #expect(!viewModel.areSubtitlesVisible)
        #expect(viewModel.feedback == feedbackAfterQ)
        #expect(try excerptDatabase.excerpts().count == 0)
    }
}

@MainActor
@Test
func playbackStageSpeedMuteReturnShortcutsAndControllerWestAntiRegression() throws {
    try withNormalPlaybackApp { app, _ in
        let viewModel = try #require(app.playback.playbackViewModel)
        app.playback.isPlaybackSurfaceExpanded = true
        app.settings.setPlaybackSpeedInterval(0.12)

        // Controller West (Square) stays inert on pure video playback stage even though C defaults to speedUp
        #expect(!app.playback.handlePlaybackControllerInput(.button(.west)))
        #expect(viewModel.playbackSpeed == 1.0)

        // C increases speed by configured interval; X decreases speed
        #expect(app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_C), modifierFlagsRawValue: 0))
        #expect(viewModel.playbackSpeed == 1.12)
        #expect(viewModel.feedback?.text == "1.12×")
        #expect(app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_X), modifierFlagsRawValue: 0))
        #expect(viewModel.playbackSpeed == 1.0)
        #expect(viewModel.feedback?.text == "1×")

        // Z toggles 1× / previous non-1× speed once per press (repeat consumed without toggling back)
        #expect(app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_Z), modifierFlagsRawValue: 0))
        #expect(viewModel.playbackSpeed == 1.12)
        #expect(app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_Z), modifierFlagsRawValue: 0, isRepeat: true))
        #expect(viewModel.playbackSpeed == 1.12)
        #expect(app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_Z), modifierFlagsRawValue: 0))
        #expect(viewModel.playbackSpeed == 1.0)

        // M toggles mute / unmute
        viewModel.setVolume(60, showsFeedback: false)
        #expect(app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_M), modifierFlagsRawValue: 0))
        #expect(viewModel.volume == 0)
        #expect(app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_M), modifierFlagsRawValue: 0))
        #expect(viewModel.volume == 60)

        // ⌘Esc does NOT return to workbench while Command Panel or Playback Overlay is open
        #expect(app.presentPlaybackCommandPanel())
        #expect(!app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_Escape),
            modifierFlagsRawValue: NSEvent.ModifierFlags.command.rawValue
        ))
        #expect(app.playback.isPlaybackSurfaceExpanded)
        #expect(app.playback.dismissPlaybackCommandPanelFromUser())

        let session = try #require(app.playback.beginSubtitleFocusSession(
            openSnapshot: PlaybackSubtitleFocusOpenSnapshot(
                source: SubtitleFocusSourceIdentity(
                    videoPath: "/Media/Normal-Playback.mkv",
                    subtitlePath: "/Media/Normal-Playback.srt",
                    subtitleFormat: .srt
                ),
                timestampMilliseconds: 1_000,
                wasPlaying: false
            )
        ))
        #expect(!app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_Escape),
            modifierFlagsRawValue: NSEvent.ModifierFlags.command.rawValue
        ))
        #expect(app.playback.isPlaybackSurfaceExpanded)
        app.playback.releaseSubtitleFocusSession(session)

        // ⌘Esc on pure video playback stage returns to workbench
        #expect(app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_Escape),
            modifierFlagsRawValue: NSEvent.ModifierFlags.command.rawValue
        ))
        #expect(!app.playback.isPlaybackSurfaceExpanded)
        #expect(app.currentPlaybackVideoPath == nil)
    }
}

@MainActor
@Test
func normalPlaybackBarePCopiesScreenshotWhileShiftPDoesNothing() throws {
    try withNormalPlaybackApp { app, _ in
        let viewModel = try #require(app.playback.playbackViewModel)

        #expect(app.handlePlaybackKeyDown(keyCode: 35, modifierFlagsRawValue: 0))
        #expect(viewModel.feedback == nil)

        #expect(app.handlePlaybackKeyDown(
            keyCode: 35,
            modifierFlagsRawValue: 0,
            isRepeat: true
        ))

        #expect(!app.handlePlaybackKeyDown(
            keyCode: 35,
            modifierFlagsRawValue: NSEvent.ModifierFlags.shift.rawValue
        ))
    }
}

@MainActor
@Test
func timelineScrubbingConsumesBarePWithoutTakingScreenshot() throws {
    try withNormalPlaybackApp { app, _ in
        let viewModel = try #require(app.playback.playbackViewModel)
        app.playback.isTimelineScrubbing = true

        #expect(app.handlePlaybackKeyDown(keyCode: 35, modifierFlagsRawValue: 0))
        #expect(viewModel.feedback == nil)
    }
}

@MainActor
@Test
func screenshotCopiedUsesToastRequestWithCameraIconAndLightDuration() {
    let request = PlaybackToastRequest.screenshotCopied

    #expect(request.scenarioID == "playback.feedback.screenshot_copied")
    #expect(request.icon == .camera)
    #expect(request.message == "Screenshot Copied")
    #expect(request.duration == ToastDuration.light)
}

@MainActor
@Test
func replayCurrentCueCopyMatchesRequirements() {
    #expect(PlaybackShortcutAction.repeatCue.title == "Replay Current Cue")
}

@MainActor
@Test
func normalPlaybackBareRAndTriangleConsumeUnavailableRepeatSilently() throws {
    try withNormalPlaybackApp { app, _ in
        let viewModel = try #require(app.playback.playbackViewModel)
        app.playback.isPlaybackSurfaceExpanded = true

        #expect(app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_ANSI_R),
            modifierFlagsRawValue: 0
        ))
        #expect(app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_ANSI_R),
            modifierFlagsRawValue: 0,
            isRepeat: true
        ))
        #expect(!app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_ANSI_R),
            modifierFlagsRawValue: NSEvent.ModifierFlags.shift.rawValue
        ))
        #expect(app.playback.handlePlaybackControllerInput(.button(.north)))
        #expect(viewModel.feedback == nil)
    }
}

@MainActor
@Test
func playbackControllerInputDoesNotHidePointerVisibility() throws {
    try withNormalPlaybackApp { app, _ in
        app.playback.isPlaybackSurfaceExpanded = true
        app.playback.pointerVisibility.setVisible(true)
        #expect(app.playback.pointerVisibility.isVisible)

        #expect(app.playback.handlePlaybackControllerInput(.button(.north)))
        #expect(app.playback.pointerVisibility.isVisible)

        #expect(app.playback.handlePlaybackControllerInput(.direction(.right, source: .directionalPad, isRepeat: false)))
        #expect(app.playback.pointerVisibility.isVisible)
    }
}

@MainActor
@Test
func normalPlaybackFollowsTheReboundKeyWhileTheControllerKeepsTheDefault() throws {
    try withNormalPlaybackApp { app, _ in
        let viewModel = try #require(app.playback.playbackViewModel)
        app.settings.playbackShortcuts.set(
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_V), shift: true),
            for: .toggleSubtitles
        )

        #expect(!app.handlePlaybackKeyDown(keyCode: 12, modifierFlagsRawValue: 0))
        #expect(!app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_ANSI_V),
            modifierFlagsRawValue: 0
        ))
        #expect(viewModel.areSubtitlesVisible)

        #expect(app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_ANSI_V),
            modifierFlagsRawValue: NSEvent.ModifierFlags.shift.rawValue
        ))
        #expect(!viewModel.areSubtitlesVisible)

        // The controller's thumbstick still presses Q.
        app.playback.isPlaybackSurfaceExpanded = true
        #expect(app.playback.handlePlaybackControllerInput(.button(.leftThumbstick)))
        #expect(viewModel.areSubtitlesVisible)
    }
}

@MainActor
@Test
func normalPlaybackConflictingKeyRunsNeitherShortcut() throws {
    try withNormalPlaybackApp { app, _ in
        let viewModel = try #require(app.playback.playbackViewModel)
        app.settings.playbackShortcuts.set(
            PlaybackShortcutKey(keyCode: UInt16(kVK_Space)),
            for: .toggleSubtitles
        )

        #expect(!app.handlePlaybackKeyDown(keyCode: 49, modifierFlagsRawValue: 0))
        #expect(viewModel.areSubtitlesVisible)
        #expect(viewModel.feedback == nil)

        app.settings.playbackShortcuts.reset(.toggleSubtitles)
        #expect(app.handlePlaybackKeyDown(keyCode: 12, modifierFlagsRawValue: 0))
        #expect(!viewModel.areSubtitlesVisible)
    }
}

@MainActor
private func withNormalPlaybackApp(
    _ body: (AppCoordinator, IndexingDatabase) throws -> Void
) throws {
    let suiteName = "CueSeekerNormalPlaybackShortcutTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let fixtureRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent(
            "CueSeekerNormalPlaybackShortcutTests-\(UUID().uuidString)",
            isDirectory: true
        )
    let databaseURL = fixtureRoot.appendingPathComponent("normal-shortcuts.sqlite")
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
    app.search.selectResult(SubtitleSearchResult(
        entryID: 1,
        subtitlePath: "/Media/Normal-Playback.srt",
        subtitleFormat: .srt,
        videoPath: "/Media/Normal-Playback.mkv",
        videoName: "Normal Playback",
        startMilliseconds: 1_000,
        endMilliseconds: 2_000,
        content: "normal playback cue",
        cueLines: ["normal playback cue"]
    ))
    app.playback.playbackViewModel = PlaybackViewModel(player: PlaybackPlayer())
    app.playback.setTestPlaybackReady(playing: false)
    try body(app, database)
}

@MainActor
@Test
func openCommandPanelTakesWheelAndScrollbarFromThePlaybackOverlay() throws {
    try withNormalPlaybackApp { app, _ in
        app.playback.isPlaybackSurfaceExpanded = true
        let session = try #require(app.playback.beginSubtitleFocusSession(
            openSnapshot: PlaybackSubtitleFocusOpenSnapshot(
                source: SubtitleFocusSourceIdentity(
                    videoPath: "/Media/Normal-Playback.mkv",
                    subtitlePath: "/Media/Normal-Playback.srt",
                    subtitleFormat: .srt
                ),
                timestampMilliseconds: 1_000,
                wasPlaying: false
            )
        ))
        #expect(session.allowsNativeWheelInput())

        #expect(app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_ANSI_K),
            modifierFlagsRawValue: 0
        ))
        #expect(!session.allowsNativeWheelInput())
        #expect(!session.allowsNativeScrollbarInput())

        #expect(app.handlePlaybackKeyDown(keyCode: 53, modifierFlagsRawValue: 0))
        #expect(session.allowsNativeWheelInput())
    }
}

@MainActor
@Test
func nonRepeatingPlaybackActionsFireOnceWhileContinuousActionsRepeat() throws {
    try withNormalPlaybackApp { app, _ in
        let viewModel = try #require(app.playback.playbackViewModel)
        #expect(viewModel.areSubtitlesVisible)

        // Holding Q toggles subtitles once; repeats are consumed without flipping back
        #expect(app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_Q), modifierFlagsRawValue: 0))
        #expect(!viewModel.areSubtitlesVisible)
        #expect(app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_ANSI_Q),
            modifierFlagsRawValue: 0,
            isRepeat: true
        ))
        #expect(!viewModel.areSubtitlesVisible)

        // Holding Up arrow continuously adjusts volume
        let volumeBefore = viewModel.volume
        #expect(app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_UpArrow),
            modifierFlagsRawValue: NSEvent.ModifierFlags([.numericPad, .function]).rawValue
        ))
        #expect(app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_UpArrow),
            modifierFlagsRawValue: NSEvent.ModifierFlags([.numericPad, .function]).rawValue,
            isRepeat: true
        ))
        #expect(viewModel.volume == min(100, volumeBefore + 10) || volumeBefore == 100)
    }
}

@MainActor
@Test
func playbackOverlayCommandPanelUnboundKeysAndShiftModifiersReturnUnhandled() throws {
    try withNormalPlaybackApp { app, _ in
        app.playback.isPlaybackSurfaceExpanded = true
        let session = try #require(app.playback.beginSubtitleFocusSession(
            openSnapshot: PlaybackSubtitleFocusOpenSnapshot(
                source: SubtitleFocusSourceIdentity(
                    videoPath: "/Media/Normal-Playback.mkv",
                    subtitlePath: "/Media/Normal-Playback.srt",
                    subtitleFormat: .srt
                ),
                timestampMilliseconds: 1_000,
                wasPlaying: false
            ),
            availableModules: PlaybackOverlayModule.allCases
        ))
        #expect(session.publishInitialSnapshot(
            SubtitleFocusSnapshot(
                totalCount: 1,
                selectedOrdinal: 0,
                cues: [
                    SubtitleFocusCue(
                        id: 1,
                        cueGroupID: 1,
                        ordinal: 0,
                        eventIndex: 0,
                        displayOrder: 0,
                        startMilliseconds: 1_000,
                        endMilliseconds: 2_000,
                        content: "normal playback cue"
                    ),
                ]
            ),
            token: session.token
        ))

        // Overlay Current: unbound key Z and Shift+Return / Shift+Down return false (system beep)
        #expect(!app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_Z), modifierFlagsRawValue: 0))
        #expect(!app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_Return),
            modifierFlagsRawValue: NSEvent.ModifierFlags.shift.rawValue
        ))
        #expect(!app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_DownArrow),
            modifierFlagsRawValue: NSEvent.ModifierFlags.shift.rawValue
        ))

        // Overlay Collage: unbound key Z returns false
        #expect(session.selectModule(.collage))
        #expect(!app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_Z), modifierFlagsRawValue: 0))

        // Command Panel Root with search focused: Shift+Up/Down and Shift+Return return false to text editor
        #expect(app.presentPlaybackCommandPanel())
        let rootSelectionBefore = app.playback.commandPanelPresentation?.selectedOrdinal
        let focusedSearch = PlaybackKeyboardTextInputState(isEditableFocused: true, hasMarkedText: false)
        #expect(!app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_DownArrow),
            modifierFlagsRawValue: NSEvent.ModifierFlags.shift.rawValue,
            textInputState: focusedSearch
        ))
        #expect(!app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_UpArrow),
            modifierFlagsRawValue: NSEvent.ModifierFlags.shift.rawValue,
            textInputState: focusedSearch
        ))
        #expect(!app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_Return),
            modifierFlagsRawValue: NSEvent.ModifierFlags.shift.rawValue,
            textInputState: focusedSearch
        ))
        #expect(app.playback.commandPanelPresentation?.page == .root)
        #expect(app.playback.commandPanelPresentation?.selectedOrdinal == rootSelectionBefore)

        // Command Panel secondary page: unbound Z, S (not Search Results), and Shift+Return return false
        #expect(app.presentPlaybackCommandPanelPage(.recentVideos))
        let unfocused = PlaybackKeyboardTextInputState(isEditableFocused: false, hasMarkedText: false)
        #expect(!app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_ANSI_Z),
            modifierFlagsRawValue: 0,
            textInputState: unfocused
        ))
        #expect(!app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_ANSI_S),
            modifierFlagsRawValue: 0,
            textInputState: unfocused
        ))
        #expect(!app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_Return),
            modifierFlagsRawValue: NSEvent.ModifierFlags.shift.rawValue,
            textInputState: unfocused
        ))
        #expect(app.playback.commandPanelPresentation?.page == .recentVideos)

        // Blocking open menu prevents custom Cmd shortcuts from penetrating to playback
        #expect(app.playback.dismissPlaybackCommandPanelFromUser())
        app.settings.playbackShortcuts.set(
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_K), command: true),
            for: .openCommandPanel
        )
        let menuSession = app.interfaceLayers.menuGate.open(
            MenuGate.Client(
                owner: .playbackOverlay,
                kind: .excerptDestinationMenu,
                window: { nil },
                isPointerOnMenu: { _ in false },
                handleKey: { _, _, _ in false },
                dismiss: { _ in }
            )
        )
        #expect(!app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_ANSI_K),
            modifierFlagsRawValue: NSEvent.ModifierFlags.command.rawValue
        ))
        #expect(app.playback.commandPanelPresentation == nil)
        menuSession.close()
    }
}

@MainActor
@Test
func quickSaveToExcerptInSearchExcerptAndDeepLinkQueuePlaybackFollowsSortSeekAndGuards() async throws {
    try await withQuickSavePlaybackApp { app, database in
        let excerptDB = try #require(app.excerpt.database)
        let listA = try excerptDB.createExcerptList(name: "Alpha List")
        let listB = try excerptDB.createExcerptList(name: "Beta List")
        let results = try indexQuickSaveCues(in: database, databaseURL: app.databaseURL)
        let cue1 = results[0]
        let cue2 = results[1]

        // Bind S to Quick Save to Excerpt List (no conflict with Save to Excerpt List).
        app.settings.playbackShortcuts.set(
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_S)),
            for: .quickSaveToExcerpt
        )

        // Start Search queue playback on cue1 with overviewSearchDraft filtering out Beta List.
        app.excerpt.overviewSortOrder = .latestEdited
        app.excerpt.overviewSearchDraft = "Alpha"
        app.search.replaceResultState(
            results: results,
            status: app.search.searchStatus,
            totalCount: results.count,
            fileSummaries: [],
            countState: .exact,
            knownResultCount: results.count,
            knownFileCount: 1,
            hasMore: false
        )
        app.openSearchResult(
            cue1,
            playbackSearchPromotion: PlaybackSearchPromotion(
                query: "quick save",
                scopePaths: [],
                selectedOrdinal: 0
            )
        )
        app.playback.cancelPendingPlaybackOpenTask()
        app.playback.playbackViewModel?.setVolume(0, showsFeedback: false)
        app.playback.setTestPlaybackReady(playing: false)

        // Pressing S saves cue1 to Beta List (first in latestEdited order despite search draft).
        #expect(app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_S), modifierFlagsRawValue: 0))
        await app.excerpt.mutationTask?.value
        #expect(app.toast.visibleItems.last?.request == ExcerptToastRequest.saveSucceeded(listName: listB.name))
        #expect(try excerptDB.excerpt(cueID: cue1.entryID, listID: listB.id) != nil)
        #expect(try excerptDB.excerpt(cueID: cue1.entryID, listID: listA.id) == nil)
        #expect(app.playback.playlistSource?.boundary.totalCount == results.count)

        // Key repeat is silently consumed without firing another toast or save.
        let toastCountAfterSave = app.toast.visibleItems.count
        #expect(app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_ANSI_S),
            modifierFlagsRawValue: 0,
            isRepeat: true
        ))
        #expect(app.toast.visibleItems.count == toastCountAfterSave)

        // Pressing S again on the same cue warns already exists without modifying editedAt.
        let editedAtBeforeDuplicate = try #require(try excerptDB.excerptList(id: listB.id)).editedAt
        #expect(app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_S), modifierFlagsRawValue: 0))
        #expect(app.toast.visibleItems.last?.request == ExcerptToastRequest.destinationAlreadyContainsCue(listName: listB.name))
        #expect(try #require(try excerptDB.excerptList(id: listB.id)).editedAt == editedAtBeforeDuplicate)

        // Seeking inside the video (or jumping to another cue's time via Overlay Current) still saves the queue cue (cue1).
        app.excerpt.overviewSortOrder = .oldestCreated // Now Alpha List is first.
        app.playback.playbackViewModel?.duration = 30
        app.playback.playbackViewModel?.preparePresentationTransition(to: Double(cue2.startMilliseconds) / 1_000)
        #expect(app.playback.playbackViewModel?.currentTime == Double(cue2.startMilliseconds) / 1_000)
        #expect(app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_S), modifierFlagsRawValue: 0))
        await app.excerpt.mutationTask?.value
        #expect(app.toast.visibleItems.last?.request == ExcerptToastRequest.saveSucceeded(listName: listA.name))
        #expect(try excerptDB.excerpt(cueID: cue1.entryID, listID: listA.id) != nil)
        #expect(try excerptDB.excerpt(cueID: cue2.entryID, listID: listA.id) == nil)

        // Advancing queue to cue2 updates the target cue, and works even in missing-file black-screen (.loadFailed) state.
        app.goNext()
        app.playback.cancelPendingPlaybackOpenTask()
        app.playback.setTestPlaybackLoadFailed()
        #expect(app.search.selectedSearchResult?.entryID == cue2.entryID)
        #expect(app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_S), modifierFlagsRawValue: 0))
        await app.excerpt.mutationTask?.value
        #expect(app.toast.visibleItems.last?.request == ExcerptToastRequest.saveSucceeded(listName: listA.name))
        #expect(try excerptDB.excerpt(cueID: cue2.entryID, listID: listA.id) != nil)

        // Excerpt queue playback saves current queue cue to first destination list without altering playback queue.
        app.excerpt.overviewSortOrder = .oldestEdited // Beta List has earlier editedAt than Alpha List.
        let excerptCue2 = try #require(try excerptDB.excerpt(cueID: cue2.entryID, listID: listA.id))
        app.openExcerpt(
            excerptCue2,
            cueID: cue2.entryID,
            navigationCueIDs: [cue1.entryID, cue2.entryID],
            sourceListID: listA.id,
            sourceListName: listA.name,
            playlistSelectedOrdinal: 1
        )
        app.playback.cancelPendingPlaybackOpenTask()
        app.playback.setTestPlaybackReady(playing: false)
        #expect(app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_S), modifierFlagsRawValue: 0))
        await app.excerpt.mutationTask?.value
        #expect(app.toast.visibleItems.last?.request == ExcerptToastRequest.saveSucceeded(listName: listB.name))
        #expect(try excerptDB.excerpt(cueID: cue2.entryID, listID: listB.id) != nil)
        #expect(app.playback.playlistSource?.boundary.totalCount == 2)

        // Deep Link single-cue queue playback saves the deep-linked cue.
        let listC = try excerptDB.createExcerptList(name: "Gamma List")
        _ = app.excerpt.upsertListSummary(listC)
        app.excerpt.overviewSortOrder = .latestCreated // Gamma List is first.
        app.openSearchResult(
            cue2,
            playlistSourceOverride: app.makeCueDeepLinkPlaybackPlaylistSource(result: cue2)
        )
        app.playback.cancelPendingPlaybackOpenTask()
        app.playback.setTestPlaybackReady(playing: false)
        #expect(app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_S), modifierFlagsRawValue: 0))
        await app.excerpt.mutationTask?.value
        #expect(app.toast.visibleItems.last?.request == ExcerptToastRequest.saveSucceeded(listName: listC.name))
        #expect(try excerptDB.excerpt(cueID: cue2.entryID, listID: listC.id) != nil)
    }
}

@MainActor
@Test
func quickSaveToExcerptRejectsNonQueuePlaybackUpperLayersAndHandlesEmptyListsOrMissingCue() async throws {
    try await withQuickSavePlaybackApp { app, database in
        let excerptDB = try #require(app.excerpt.database)
        let listA = try excerptDB.createExcerptList(name: "Only List")
        let results = try indexQuickSaveCues(in: database, databaseURL: app.databaseURL)
        let cue1 = results[0]

        app.settings.playbackShortcuts.set(
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_S)),
            for: .quickSaveToExcerpt
        )

        // 1. Non-queue playback (Library video): returns false (system beep), no toast, no save.
        let libraryVideo = LibraryVideo(
            subtitleFileID: cue1.subtitleFileID,
            videoPath: cue1.videoPath,
            videoName: cue1.videoName,
            duration: 30,
            subtitlePath: cue1.subtitlePath,
            subtitleFormat: cue1.subtitleFormat
        )
        app.openLibraryVideo(libraryVideo)
        app.playback.cancelPendingPlaybackOpenTask()
        app.playback.playbackViewModel?.setVolume(0, showsFeedback: false)
        app.playback.setTestPlaybackReady(playing: false)
        #expect(!app.isCueQueuePlaybackActive)
        #expect(!app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_S), modifierFlagsRawValue: 0))
        #expect(!app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_S), modifierFlagsRawValue: 0, isRepeat: true))
        #expect(app.toast.visibleItems.isEmpty)
        #expect(try excerptDB.excerpts().isEmpty)

        // Switch to Search queue playback for shielding and error-state checks.
        app.openSearchResult(
            cue1,
            playlistSourceOverride: app.makeCueDeepLinkPlaybackPlaylistSource(result: cue1)
        )
        app.playback.cancelPendingPlaybackOpenTask()
        app.playback.setTestPlaybackReady(playing: false)

        // 2. Timeline scrubbing consumes without saving.
        app.playback.isTimelineScrubbing = true
        #expect(app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_S), modifierFlagsRawValue: 0))
        app.playback.isTimelineScrubbing = false
        #expect(app.toast.visibleItems.isEmpty)

        // 3. Focused text input shields quick save.
        let focusedInput = PlaybackKeyboardTextInputState(isEditableFocused: true, hasMarkedText: false)
        #expect(!app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_ANSI_S),
            modifierFlagsRawValue: 0,
            textInputState: focusedInput
        ))
        #expect(app.toast.visibleItems.isEmpty)

        // 4. Open modal Dialog (Task Panel) shields quick save.
        app.tasks.openPanel()
        #expect(!app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_S), modifierFlagsRawValue: 0))
        app.tasks.closePanel()
        #expect(app.toast.visibleItems.isEmpty)

        // 5. Open Command Panel shields quick save.
        #expect(app.presentPlaybackCommandPanel())
        #expect(!app.handlePlaybackKeyDown(
            keyCode: UInt16(kVK_ANSI_S),
            modifierFlagsRawValue: 0,
            textInputState: focusedInput
        ))
        #expect(app.playback.dismissPlaybackCommandPanelFromUser())
        #expect(app.toast.visibleItems.isEmpty)

        // 6. Open Playback Overlay Current routes S to Save to Excerpt List menu instead of quick save.
        let session = try #require(app.playback.beginSubtitleFocusSession(
            openSnapshot: PlaybackSubtitleFocusOpenSnapshot(
                source: SubtitleFocusSourceIdentity(
                    subtitleFileID: cue1.subtitleFileID,
                    videoPath: cue1.videoPath,
                    subtitlePath: cue1.subtitlePath,
                    subtitleFormat: cue1.subtitleFormat
                ),
                timestampMilliseconds: cue1.startMilliseconds,
                wasPlaying: false
            ),
            availableModules: PlaybackOverlayModule.allCases
        ))
        #expect(session.publishInitialSnapshot(
            SubtitleFocusSnapshot(
                totalCount: 1,
                selectedOrdinal: 0,
                cues: [
                    SubtitleFocusCue(
                        id: cue1.entryID,
                        cueGroupID: cue1.entryID,
                        ordinal: 0,
                        eventIndex: 0,
                        displayOrder: 0,
                        startMilliseconds: cue1.startMilliseconds,
                        endMilliseconds: cue1.endMilliseconds,
                        content: cue1.content
                    ),
                ]
            ),
            token: session.token
        ))
        #expect(app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_S), modifierFlagsRawValue: 0))
        #expect(app.playback.excerptDestinationMenu?.surface == .playbackOverlay)
        #expect(app.toast.visibleItems.isEmpty)
        #expect(try excerptDB.excerpts().isEmpty)
        app.playback.closeExcerptDestinationMenu()
        app.playback.releaseSubtitleFocusSession(session)

        // 7. Blocking stage menu shields quick save (MenuGate swallows bare keys; no save or toast).
        let stageMenu = app.interfaceLayers.menuGate.open(
            MenuGate.Client(
                owner: .playbackPage,
                kind: .playerMoreMenu,
                window: { nil },
                isPointerOnMenu: { _ in false },
                handleKey: { _, _, _ in false },
                dismiss: { _ in }
            )
        )
        #expect(app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_S), modifierFlagsRawValue: 0))
        stageMenu.close()
        #expect(app.toast.visibleItems.isEmpty)
        #expect(try excerptDB.excerpts().isEmpty)

        // 8. Controller buttons never trigger Quick Save to Excerpt List even when keyboard binds S.
        #expect(app.playback.handlePlaybackControllerInput(.button(.north)))
        #expect(app.toast.visibleItems.isEmpty)
        #expect(try excerptDB.excerpts().isEmpty)

        // 9. Zero excerpt lists shows No Available Excerpt Lists warning Toast without opening create dialog.
        _ = app.deleteExcerptList(id: listA.id)
        await app.excerpt.listSaveTask?.value
        #expect(app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_S), modifierFlagsRawValue: 0))
        #expect(app.toast.visibleItems.last?.request == ExcerptToastRequest.noAvailableLists)
        #expect(app.excerpt.listEditorSession == nil)

        // 10. Cue not in library takes priority over zero excerpt lists and shows Cue Not in Library Toast.
        try database.replaceEntries(
            subtitleFile: URL(fileURLWithPath: cue1.subtitlePath),
            videoFile: URL(fileURLWithPath: cue1.videoPath),
            entries: []
        )
        #expect(app.handlePlaybackKeyDown(keyCode: UInt16(kVK_ANSI_S), modifierFlagsRawValue: 0))
        #expect(app.toast.visibleItems.last?.request == PlaybackToastRequest.cueNotInLibrary)
        #expect(app.excerpt.listEditorSession == nil)
    }
}

@MainActor
private func withQuickSavePlaybackApp(
    _ body: @MainActor (AppCoordinator, IndexingDatabase) async throws -> Void
) async throws {
    let suiteName = "CueSeekerQuickSavePlaybackTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let fixtureRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent(
            "CueSeekerQuickSavePlaybackTests-\(UUID().uuidString)",
            isDirectory: true
        )
    let databaseURL = fixtureRoot.appendingPathComponent("quick-save.sqlite")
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
    app.playback.ensurePlayerInitialized()
    app.playback.playbackViewModel?.setVolume(0, showsFeedback: false)
    let database = try #require(app.indexingDatabase)
    try await body(app, database)
}

private func indexQuickSaveCues(
    in database: IndexingDatabase,
    databaseURL: URL
) throws -> [SubtitleSearchResult] {
    try database.replaceEntries(
        subtitleFile: URL(fileURLWithPath: "/Media/QuickSave.srt"),
        videoFile: URL(fileURLWithPath: "/Media/QuickSave.mkv"),
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:02,000",
                startMilliseconds: 1_000,
                endMilliseconds: 2_000,
                text: "quick save first cue"
            ),
            SubtitleEntry(
                sequenceNumber: 2,
                startTimecode: "00:00:05,000",
                endTimecode: "00:00:06,000",
                startMilliseconds: 5_000,
                endMilliseconds: 6_000,
                text: "quick save second cue"
            ),
        ]
    )
    let results = try SearchDatabase(path: databaseURL)
        .searchPage("quick save", limit: 10)
        .results
        .sorted { $0.startMilliseconds < $1.startMilliseconds }
    #expect(results.count == 2)
    return results
}
}
