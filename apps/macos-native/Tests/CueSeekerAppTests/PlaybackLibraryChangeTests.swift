import Foundation
import AppKit
import Testing
@testable import CueSeekerCore
@testable import CueSeekerApp

/// Playback when an Add Folder, Index or Remove Folder changes the database
/// under it. See `docs/human/requirements/20260925-Feature-Playback Continues
/// When Content Leaves The Database.md`.

@MainActor
@Test
func aHeldPlaylistKeepsItsItemsRenumberedAndNoLongerFollowsTheStores() {
    let results = (1...3).map { libraryChangeSearchResult(entryID: Int64($0)) }
    let source = PlaybackPlaylistSource(
        origin: .search(resultListGeneration: 1),
        totalCount: results.count
    ) { ordinal in
        PlaybackPlaylistItem(searchResult: results[ordinal], ordinal: ordinal)
    }

    source.holdItems([
        try! #require(source.item(at: 0)),
        try! #require(source.item(at: 2)),
    ])

    #expect(source.isHeld)
    #expect(source.boundary.totalCount == 2)
    #expect(source.item(at: 1)?.identity == .search(3))
    #expect(source.item(at: 1)?.ordinal == 1)
    #expect(!source.replaceResidentItems(totalCount: 3) { _ in nil })
    #expect(!source.updateBoundary(totalCount: 5))
    #expect(source.boundary.totalCount == 2)
}

@MainActor
@Test
func previousAndNextFromASearchResultTheLibraryDroppedGoToTheFirstResultStillInIt() async throws {
    try await withLibraryChangeApp { app, database in
        app.playback.ensurePlayerInitialized()
        for name in ["A", "B", "C"] {
            try indexLibraryChangeVideo(name, in: database)
        }
        let results = try SearchDatabase(path: database.path)
            .searchPage("placeholder", limit: 100)
            .results
            .sorted { $0.videoPath < $1.videoPath }
        #expect(results.map(\.videoName) == ["A.mkv", "B.mkv", "C.mkv"])
        app.search.replaceResultState(
            results: results,
            status: app.search.searchStatus,
            totalCount: results.count,
            fileSummaries: [],
            countState: .exact,
            knownResultCount: results.count,
            knownFileCount: results.count,
            hasMore: false
        )
        app.openSearchResult(
            results[1],
            playbackSearchPromotion: PlaybackSearchPromotion(
                query: "placeholder",
                scopePaths: [],
                selectedOrdinal: 1
            )
        )
        #expect(app.playback.playlistSource?.boundary.totalCount == 3)
        #expect(app.playback.chromeSnapshot.formattedCueQueueProgress == "2/3")

        // A and B leave the library; B plays on.
        app.holdPlaybackBeforeIndexedContentChange()
        try emptyLibraryChangeSubtitle("A", in: database)
        try emptyLibraryChangeSubtitle("B", in: database)
        app.reconcilePlaybackAfterIndexedContentChange()

        #expect(app.currentPlaybackItemLeftLibrary)
        #expect(app.search.selectedSearchResult?.entryID == results[1].entryID)
        #expect(app.playback.playlistSource?.boundary.totalCount == 1)
        #expect(app.playback.chromeSnapshot.formattedCueQueueProgress == "-/1")
        #expect(app.playback.chromeSnapshot.canGoPrevious)
        #expect(app.playback.chromeSnapshot.canGoNext)

        // Previous goes to the first result still in the library, C.
        app.goPrevious()
        #expect(app.search.selectedSearchResult?.entryID == results[2].entryID)
        #expect(!app.currentPlaybackItemLeftLibrary)
        #expect(app.playback.playlistPosition?.ordinal == 0)
        #expect(app.playback.chromeSnapshot.formattedCueQueueProgress == "1/1")

        // C leaves too: there is nowhere to go.
        app.holdPlaybackBeforeIndexedContentChange()
        try emptyLibraryChangeSubtitle("C", in: database)
        app.reconcilePlaybackAfterIndexedContentChange()

        #expect(app.currentPlaybackItemLeftLibrary)
        #expect(app.playback.playlistSource?.boundary.totalCount == 0)
        #expect(app.playback.chromeSnapshot.formattedCueQueueProgress == "-/0")
        #expect(!app.playback.chromeSnapshot.canGoNext)
        app.goNext()
        #expect(app.search.selectedSearchResult?.entryID == results[2].entryID)
        #expect(
            app.playback.playbackViewModel?.feedback?.text
                == "No Available Cues"
        )
    }
}

@MainActor
@Test
func aPlaylistShownThroughADatabaseChangeDropsWhatLeftOnlyOnceTheOverlayCloses() async throws {
    try await withLibraryChangeApp { app, database in
        app.playback.ensurePlayerInitialized()
        for name in ["A", "B"] {
            try indexLibraryChangeVideo(name, in: database)
        }
        let results = try SearchDatabase(path: database.path)
            .searchPage("placeholder", limit: 100)
            .results
            .sorted { $0.videoPath < $1.videoPath }
        app.search.replaceResultState(
            results: results,
            status: app.search.searchStatus,
            totalCount: results.count,
            fileSummaries: [],
            countState: .exact,
            knownResultCount: results.count,
            knownFileCount: results.count,
            hasMore: false
        )
        app.openSearchResult(
            results[0],
            playbackSearchPromotion: PlaybackSearchPromotion(
                query: "placeholder",
                scopePaths: [],
                selectedOrdinal: 0
            )
        )
        app.playback.presentCommandPanel(
            PlaybackCommandPanelPresentation(
                page: .root,
                query: "",
                selectedOrdinal: nil,
                resumesPlaybackOnDismiss: false
            )
        )

        app.holdPlaybackBeforeIndexedContentChange()
        try emptyLibraryChangeSubtitle("B", in: database)
        app.reconcilePlaybackAfterIndexedContentChange()

        #expect(!app.currentPlaybackItemLeftLibrary)
        #expect(app.playbackAwaitsLibraryReconcile)
        #expect(app.playback.playlistSource?.boundary.totalCount == 2)

        app.playback.dismissCommandPanel()
        app.reconcilePlaybackPlaylistIfAwaiting()

        #expect(!app.playbackAwaitsLibraryReconcile)
        #expect(app.playback.playlistSource?.boundary.totalCount == 1)
        #expect(app.playback.playlistPosition?.ordinal == 0)
        #expect(!app.playback.chromeSnapshot.canGoNext)
    }
}

@MainActor
@Test
func nextFromATombstonedExcerptGoesToTheFirstExcerptStillInTheLibrary() async throws {
    try await withLibraryChangeApp { app, database in
        app.playback.ensurePlayerInitialized()
        let excerptDatabase = try ExcerptDatabase(path: database.path)
        let defaultList = try excerptDatabase.createExcerptList(name: "Default")
        var excerpts: [Excerpt] = []
        var cueIDs: [Int64] = []
        for name in ["A", "B", "C"] {
            try indexLibraryChangeVideo(name, in: database)
            let selection = try #require(
                try PlaybackSubtitleDatabase(path: database.path).cueTextSelection(
                    forSubtitleFile: URL(fileURLWithPath: "/Media/\(name).srt"),
                    atMilliseconds: 1_500
                )
            )
            cueIDs.append(try #require(selection.cueLineID))
            excerpts.append(
                try excerptDatabase.upsertExcerpt(
                    selection: selection,
                    listID: defaultList.id
                )
            )
        }
        app.openExcerpt(
            excerpts[1],
            cueID: cueIDs[1],
            navigationCueIDs: cueIDs,
            sourceListID: defaultList.id,
            playlistSelectedOrdinal: 1
        )
        #expect(app.playback.playlistSource?.boundary.totalCount == 3)

        // The cues of A and B go to the tombstone; B plays on.
        app.holdPlaybackBeforeIndexedContentChange()
        try emptyLibraryChangeSubtitle("A", in: database)
        try emptyLibraryChangeSubtitle("B", in: database)
        app.reconcilePlaybackAfterIndexedContentChange()

        #expect(app.currentPlaybackItemLeftLibrary)
        #expect(app.excerpt.selectedPlaybackCueID == cueIDs[1])
        #expect(app.playback.playlistSource?.boundary.totalCount == 1)

        app.goNext()
        #expect(app.excerpt.selectedPlaybackCueID == cueIDs[2])
        #expect(!app.currentPlaybackItemLeftLibrary)
        #expect(app.playback.playlistPosition?.ordinal == 0)

        // C leaves too: navigating an Excerpt playlist with 0 available items shows "No Available Excerpts".
        app.holdPlaybackBeforeIndexedContentChange()
        try emptyLibraryChangeSubtitle("C", in: database)
        app.reconcilePlaybackAfterIndexedContentChange()

        #expect(app.currentPlaybackItemLeftLibrary)
        #expect(app.playback.playlistSource?.boundary.totalCount == 0)
        #expect(!app.playback.chromeSnapshot.canGoNext)
        app.goNext()
        #expect(app.excerpt.selectedPlaybackCueID == cueIDs[2])
        #expect(
            app.playback.playbackViewModel?.feedback?.text
                == "No Available Cues"
        )
        #expect(app.playback.playbackViewModel?.feedback?.icon == .warning)
    }
}

@MainActor
@Test
func nextFromALibraryVideoTheLibraryDroppedGoesToTheFirstVideoOfItsFolder() async throws {
    try await withLibraryChangeApp { app, database in
        app.playback.ensurePlayerInitialized()
        for name in ["A", "B"] {
            try indexLibraryChangeVideo(name, in: database)
        }
        try LibraryDatabase(path: database.path)
            .refreshPresentationAfterIndexedContentChange()
        let media = URL(fileURLWithPath: "/Media")
        app.indexing.appendFolder(media)
        let videos = try #require(app.library.libraryDatabase).libraryVideos(under: [media])
        let videoA = try #require(videos.first { $0.videoPath == "/Media/A.mkv" })
        let videoB = try #require(videos.first { $0.videoPath == "/Media/B.mkv" })
        app.library.libraryPlaybackNavigationVideos = videos
        app.openLibraryVideo(videoB)
        // What the play step that follows the open sets, on a later turn.
        app.activePlaybackSource = .library(videoPath: videoB.videoPath)

        // B leaves the library with its only subtitle and plays on.
        _ = try database.publishLibraryIndex(
            PreparedLibraryIndex(
                folder: media,
                changedFiles: [],
                bindingRefreshes: [],
                missingVideoSubtitleFiles: [],
                keptSubtitlePaths: ["/Media/A.srt"]
            )
        )
        try LibraryDatabase(path: database.path)
            .refreshPresentationAfterIndexedContentChange()
        app.reconcilePlaybackAfterIndexedContentChange()

        #expect(app.currentPlaybackItemLeftLibrary)
        #expect(app.library.selectedLibraryVideo == videoB)
        #expect(app.playback.chromeSnapshot.canGoNext)

        app.goNext()
        #expect(app.library.selectedLibraryVideo?.videoPath == videoA.videoPath)
        #expect(!app.currentPlaybackItemLeftLibrary)

        // A leaves too: there is no video left in the folder.
        _ = try database.publishLibraryIndex(
            PreparedLibraryIndex(
                folder: media,
                changedFiles: [],
                bindingRefreshes: [],
                missingVideoSubtitleFiles: [],
                keptSubtitlePaths: []
            )
        )
        try LibraryDatabase(path: database.path)
            .refreshPresentationAfterIndexedContentChange()
        app.reconcilePlaybackAfterIndexedContentChange()

        #expect(!app.playback.chromeSnapshot.canGoPrevious)
        app.goPrevious()
        #expect(app.library.selectedLibraryVideo?.videoPath == videoA.videoPath)
        #expect(
            app.playback.playbackViewModel?.feedback?.text
                == "No Available Videos"
        )
    }
}

@MainActor
@Test
func theOverlayOpensOnASubtitleTheLibraryDroppedAndStillOffersThePlaylist() async throws {
    try await withLibraryChangeApp { app, database in
        app.playback.ensurePlayerInitialized()
        let results = try playLibraryChangeSearch(["A", "B"], selecting: 0, app: app, database: database)
        app.playback.playbackStatus = .paused

        // A leaves the library with its subtitle; B stays.
        app.holdPlaybackBeforeIndexedContentChange()
        _ = try database.publishLibraryIndex(
            PreparedLibraryIndex(
                folder: URL(fileURLWithPath: "/Media"),
                changedFiles: [],
                bindingRefreshes: [],
                missingVideoSubtitleFiles: [],
                keptSubtitlePaths: ["/Media/B.srt"]
            )
        )
        app.reconcilePlaybackAfterIndexedContentChange()
        #expect(app.currentPlaybackItemLeftLibrary)

        #expect(app.openPlaybackSubtitleFocusFromUser())
        let session = try #require(app.playback.subtitleFocusSession)
        #expect(session.state == .subtitleLeftLibrary)
        #expect(session.availableModules == [.current, .playlist, .collage])
        #expect(session.playlistWindow?.snapshot.totalCount == 1)
        #expect(session.playlistWindow?.item(at: 0)?.identity == .search(results[1].entryID))
        #expect(session.selectModule(.current))
        #expect(session.selectModule(.playlist))
        app.playback.invalidatePlaybackSubtitleFocusForSourceReplacement()
    }
}

@MainActor
@Test
func anOpenOverlayKeepsItsPlaylistAndRefusesWhatLeftTheLibrary() async throws {
    try await withLibraryChangeApp { app, database in
        app.playback.ensurePlayerInitialized()
        let results = try playLibraryChangeSearch(["A", "B"], selecting: 0, app: app, database: database)
        let session = try #require(app.playback.beginSubtitleFocusSession(
            openSnapshot: PlaybackSubtitleFocusOpenSnapshot(
                source: SubtitleFocusSourceIdentity(
                    subtitleFileID: results[0].subtitleFileID,
                    videoPath: results[0].videoPath,
                    subtitlePath: results[0].subtitlePath,
                    subtitleFormat: results[0].subtitleFormat
                ),
                timestampMilliseconds: 1_500,
                wasPlaying: false
            )
        ))
        let window = try #require(session.playlistWindow)

        // B leaves the library while the overlay shows it.
        app.holdPlaybackBeforeIndexedContentChange()
        _ = try database.publishLibraryIndex(
            PreparedLibraryIndex(
                folder: URL(fileURLWithPath: "/Media"),
                changedFiles: [],
                bindingRefreshes: [],
                missingVideoSubtitleFiles: [],
                keptSubtitlePaths: ["/Media/A.srt"]
            )
        )
        app.reconcilePlaybackAfterIndexedContentChange()

        #expect(app.playbackAwaitsLibraryReconcile)
        #expect(window.snapshot.totalCount == 2)
        #expect(window.restoreSelection(
            itemIdentity: .search(results[1].entryID),
            at: 1
        ))

        for action in [PlaybackSubtitleFocusAction.copyCueMarkdownLink, .excerpt] {
            guard case .ready(let execution) = session.requestKeyboardAction(action) else {
                Issue.record("Expected \(action) to be ready")
                return
            }
            #expect(app.executePlaybackSubtitleFocusAction(execution))
            #expect(app.toast.visibleItems.last?.request.message == "Cue Not in Library")
            #expect(app.playback.excerptDestinationMenu == nil)
        }

        guard case .ready(let play) = session.requestKeyboardAction(.playFromThisCue) else {
            Issue.record("Expected Play to be ready")
            return
        }
        #expect(app.executePlaybackSubtitleFocusAction(play))
        #expect(app.playback.subtitleFocusSession == nil)
        #expect(
            app.playback.errorMessages[.notInLibrary]
                == "This item is no longer in the library."
        )
        #expect(app.currentPlaybackItemLeftLibrary == true)

        // Previous and Next find the first item still in the library
        app.goNext()
        #expect(app.search.selectedSearchResult?.entryID == results[0].entryID)
        app.reconcilePlaybackPlaylistIfAwaiting()
        #expect(app.playback.playlistSource?.boundary.totalCount == 1)
    }
}

@MainActor
@Test
func openingInvalidSearchResultEntersPlaybackWithStoppedPlayerAndNotInLibraryError() async throws {
    try await withLibraryChangeApp { app, database in
        app.playback.ensurePlayerInitialized()
        let results = try playLibraryChangeSearch(["A", "B"], selecting: 0, app: app, database: database)
        // B leaves the library
        _ = try database.publishLibraryIndex(
            PreparedLibraryIndex(
                folder: URL(fileURLWithPath: "/Media"),
                changedFiles: [],
                bindingRefreshes: [],
                missingVideoSubtitleFiles: [],
                keptSubtitlePaths: ["/Media/A.srt"]
            )
        )

        // Try to open B directly (which is now invalid / out of library)
        app.openSearchResult(results[1])

        #expect(app.playback.isPlaybackSurfaceExpanded == true)
        #expect(app.currentPlaybackItemLeftLibrary == true)
        #expect(app.playback.playbackStatus == .loadFailed)
        #expect(
            app.playback.errorMessages[.notInLibrary]
                == "This item is no longer in the library."
        )
        // Playlist must only contain A (valid item)
        #expect(app.playback.playlistSource?.boundary.totalCount == 1)

        // Next / Previous navigates to the first valid result (A)
        app.goNext()
        #expect(app.search.selectedSearchResult?.entryID == results[0].entryID)
        #expect(app.currentPlaybackItemLeftLibrary == false)
    }
}

@MainActor
@Test
func aHeldLibraryPlaylistKeepsTheFolderItShowed() async throws {
    try await withLibraryChangeApp { app, database in
        for name in ["A", "B"] {
            try indexLibraryChangeVideo(name, in: database)
        }
        try LibraryDatabase(path: database.path)
            .refreshPresentationAfterIndexedContentChange()
        let libraryDatabase = try #require(app.library.libraryDatabase)
        let detail = try #require(
            try libraryDatabase.completeLibraryFolderDetail(folderPath: "/Media")
        )
        let library = LibraryStore()
        library.completeLibraryFolderDetailsByPath = ["/Media": detail]
        let store = PlaybackLibrarySessionStore(libraryStore: library, folderPath: "/Media")

        store.holdDetail()
        library.completeLibraryFolderDetailsByPath = [:]

        #expect(store.isHoldingDetail)
        #expect(store.detail == detail)
        #expect(store.detailStatus == .completed)
    }
}

@MainActor
@Test
func libraryOverlayOpenedAfterFolderLeavesDatabaseShowsPlaylistEmptyHintAndDoesNotHang() async throws {
    try await withLibraryChangeApp { app, database in
        app.playback.ensurePlayerInitialized()
        try indexLibraryChangeVideo("A", in: database)
        try LibraryDatabase(path: database.path)
            .refreshPresentationAfterIndexedContentChange()
        let libraryDatabase = try #require(app.library.libraryDatabase)
        let detail = try #require(
            try libraryDatabase.completeLibraryFolderDetail(folderPath: "/Media")
        )
        let video = detail.videos[0].libraryVideo
        app.openLibraryVideo(video)
        app.activePlaybackSource = .library(videoPath: video.videoPath)
        app.playback.playbackStatus = .paused

        app.holdPlaybackBeforeIndexedContentChange()
        _ = try database.publishLibraryIndex(
            PreparedLibraryIndex(
                folder: URL(fileURLWithPath: "/Media"),
                changedFiles: [],
                bindingRefreshes: [],
                missingVideoSubtitleFiles: [],
                keptSubtitlePaths: []
            )
        )
        app.reconcilePlaybackAfterIndexedContentChange()
        app.library.removeCompleteLibraryPresentation(under: URL(fileURLWithPath: "/Media"))

        #expect(app.currentPlaybackItemLeftLibrary)

        #expect(app.openPlaybackSubtitleFocusFromUser())
        let session = try #require(app.playback.subtitleFocusSession)
        #expect(session.selectModule(.playlist))
        let libraryStore = try #require(session.libraryStore)
        await app.library.completeLibraryFolderDetailTasks["/Media"]?.value

        #expect(libraryStore.detail == nil)
        #expect(libraryStore.detailStatus != .loading)

        #expect(session.selectModule(.current))
        #expect(session.selectModule(.playlist))
        #expect(libraryStore.detailStatus != .loading)

        app.playback.invalidatePlaybackSubtitleFocusForSourceReplacement()
    }
}

@MainActor
@Test
func anOpenCommandPanelPageKeepsWhatItListedUntilItIsLeft() async throws {
    try await withLibraryChangeApp { app, database in
        app.playback.ensurePlayerInitialized()
        _ = try playLibraryChangeSearch(["B"], selecting: 0, app: app, database: database)
        // A was never indexed: the library does not hold it.
        app.library.recentWatchingItems = [libraryChangeRecentVideo("A")]
        app.playback.presentCommandPanel(
            PlaybackCommandPanelPresentation(
                page: .recentVideos,
                query: "",
                selectedOrdinal: 0,
                resumesPlaybackOnDismiss: false
            )
        )

        app.holdPlaybackBeforeIndexedContentChange()
        app.library.recentWatchingItems = []

        #expect(app.library.commandPanelRecentVideos(heldPage: app.playback.commandPanelHeldPage).map(\.videoPath) == ["/Media/A.mkv"])
        #expect(app.openPlaybackCommandPanelRecentVideo(at: 0))
        #expect(app.playback.commandPanelPresentation?.page == .recentVideos)
        #expect(
            app.playback.errorMessages[.notInLibrary]
                == "This item is no longer in the library."
        )

        #expect(app.returnPlaybackCommandPanelToRoot())
        #expect(app.library.commandPanelRecentVideos(heldPage: app.playback.commandPanelHeldPage).isEmpty)
    }
}

@MainActor
@Test
func anOpenCommandPanelPageKeepsWhatItListedAndUnfreezesNoFolderOnboardingAfterDeletingLastExcerptList() async throws {
    try await withLibraryChangeApp { app, database in
        app.playback.ensurePlayerInitialized()
        let folder = URL(fileURLWithPath: "/Media", isDirectory: true)
        app.indexing.selectedFolders = [folder]
        _ = try playLibraryChangeSearch(["A"], selecting: 0, app: app, database: database)
        let excerptDatabase = try #require(app.excerpt.database)
        let list1 = try excerptDatabase.createExcerptList(name: "First")
        let list2 = try excerptDatabase.createExcerptList(name: "Second")
        app.excerpt.reloadListOverview()
        await app.excerpt.listOverviewTask?.value
        #expect(app.excerpt.hasLoadedListOverview)
        #expect(app.excerpt.recentListSummaries.count == 2)

        // Timing 1: Command Panel -> Recent Excerpt Lists opened BEFORE last folder removal.
        app.playback.presentCommandPanel(
            PlaybackCommandPanelPresentation(
                page: .recentExcerpts,
                query: "",
                selectedOrdinal: 0,
                resumesPlaybackOnDismiss: false
            )
        )
        app.holdPlaybackBeforeIndexedContentChange()
        app.excerpt.prepareForIndexedContentMutation(under: [folder])
        app.indexing.removeFolder(folder)
        app.excerpt.markReloadNeededAfterIndexedContentMutation()

        #expect(app.excerpt.commandPanelRecentExcerpts(heldPage: app.playback.commandPanelHeldPage).count == 2)
        // Deleting the first list keeps the remaining list held and frozen.
        #expect(app.deleteExcerptList(id: list1.id))
        #expect(app.excerpt.commandPanelRecentExcerpts(heldPage: app.playback.commandPanelHeldPage).map(\.id) == [list2.id])
        #expect(app.playback.commandPanelHeldPage != nil)
        #expect(app.excerpt.needsReloadAfterIndexedContentMutation)
        #expect(!app.excerpt.isCommandPanelRecentExcerptsLoading(heldPage: app.playback.commandPanelHeldPage))
        await app.excerpt.listSaveTask?.value

        // Deleting the last list clears both commandPanelHeldPage and pending reload state,
        // switching immediately to Go to Files (never regular empty state or blank loading).
        #expect(app.deleteExcerptList(id: list2.id))
        #expect(app.playback.commandPanelHeldPage == nil)
        #expect(!app.excerpt.needsReloadAfterIndexedContentMutation)
        #expect(!app.excerpt.isCommandPanelRecentExcerptsLoading(heldPage: app.playback.commandPanelHeldPage))
        #expect(app.excerpt.commandPanelRecentExcerpts(heldPage: app.playback.commandPanelHeldPage).isEmpty)
        #expect(app.indexing.selectedFolders.isEmpty)
        await app.excerpt.listSaveTask?.value

        // Timing 2: Command Panel -> Recent Excerpt Lists opened WHILE last folder removal was running
        // (no held snapshot captured), then removal finishes and user deletes the last list.
        app.indexing.selectedFolders = [folder]
        let list3 = try excerptDatabase.createExcerptList(name: "Third")
        app.excerpt.reloadListOverview()
        await app.excerpt.listOverviewTask?.value
        _ = app.playback.dismissCommandPanel()
        app.playback.presentCommandPanel(
            PlaybackCommandPanelPresentation(
                page: .recentExcerpts,
                query: "",
                selectedOrdinal: 0,
                resumesPlaybackOnDismiss: false
            )
        )
        #expect(app.playback.commandPanelHeldPage == nil)
        app.excerpt.prepareForIndexedContentMutation(under: [folder])
        app.indexing.removeFolder(folder)
        app.excerpt.markReloadNeededAfterIndexedContentMutation()

        #expect(app.deleteExcerptList(id: list3.id))
        #expect(app.playback.commandPanelHeldPage == nil)
        #expect(!app.excerpt.needsReloadAfterIndexedContentMutation)
        #expect(!app.excerpt.isCommandPanelRecentExcerptsLoading(heldPage: app.playback.commandPanelHeldPage))
        #expect(app.excerpt.commandPanelRecentExcerpts(heldPage: app.playback.commandPanelHeldPage).isEmpty)
        #expect(app.indexing.selectedFolders.isEmpty)
        await app.excerpt.listSaveTask?.value

        // Anti-regression 1: 0 excerpt lists before last folder removal keeps frozen on .recentExcerpts([]).
        app.indexing.selectedFolders = [folder]
        _ = app.playback.dismissCommandPanel()
        app.playback.presentCommandPanel(
            PlaybackCommandPanelPresentation(
                page: .recentExcerpts,
                query: "",
                selectedOrdinal: 0,
                resumesPlaybackOnDismiss: false
            )
        )
        app.holdPlaybackBeforeIndexedContentChange()
        app.indexing.removeFolder(folder)
        #expect(app.playback.commandPanelHeldPage == .recentExcerpts([]))
        #expect(!app.excerpt.isCommandPanelRecentExcerptsLoading(heldPage: app.playback.commandPanelHeldPage))

        // Anti-regression 2: deleting last list while a folder still exists shows regular empty state.
        app.indexing.selectedFolders = [folder]
        let list4 = try excerptDatabase.createExcerptList(name: "Fourth")
        app.excerpt.reloadListOverview()
        await app.excerpt.listOverviewTask?.value
        _ = app.playback.dismissCommandPanel()
        app.playback.presentCommandPanel(
            PlaybackCommandPanelPresentation(
                page: .recentExcerpts,
                query: "",
                selectedOrdinal: 0,
                resumesPlaybackOnDismiss: false
            )
        )
        #expect(app.deleteExcerptList(id: list4.id))
        #expect(app.playback.commandPanelHeldPage == nil)
        #expect(!app.excerpt.isCommandPanelRecentExcerptsLoading(heldPage: app.playback.commandPanelHeldPage))
        #expect(app.excerpt.commandPanelRecentExcerpts(heldPage: app.playback.commandPanelHeldPage).isEmpty)
        #expect(!app.indexing.selectedFolders.isEmpty)
        await app.excerpt.listSaveTask?.value
    }
}

@MainActor
@Test
func commandPanelSearchResultsKeepTheirRowsAndRefuseWhatLeftTheLibrary() async throws {
    try await withLibraryChangeApp { app, database in
        app.playback.ensurePlayerInitialized()
        let results = try playLibraryChangeSearch(["A", "B"], selecting: 0, app: app, database: database)
        #expect(app.presentPlaybackCommandPanelSearch(query: "placeholder", startsSearch: false))
        #expect(app.playback.commandPanelSearchWindow?.snapshot.totalCount == 2)

        // B leaves the library; the search behind the page moves on.
        app.holdPlaybackBeforeIndexedContentChange()
        _ = try database.publishLibraryIndex(
            PreparedLibraryIndex(
                folder: URL(fileURLWithPath: "/Media"),
                changedFiles: [],
                bindingRefreshes: [],
                missingVideoSubtitleFiles: [],
                keptSubtitlePaths: ["/Media/A.srt"]
            )
        )
        app.reconcilePlaybackAfterIndexedContentChange()
        app.search.replaceResultState(
            results: [results[0]],
            status: app.search.searchStatus,
            totalCount: 1,
            fileSummaries: [],
            countState: .exact,
            knownResultCount: 1,
            knownFileCount: 1,
            hasMore: false
        )
        app.synchronizePlaybackCommandPanelSearchResults()
        #expect(app.playback.commandPanelSearchWindow?.snapshot.totalCount == 2)

        #expect(app.requestPlaybackCommandPanelSearchAction(.copyCueMarkdownLink, ordinal: 1))
        #expect(app.toast.visibleItems.last?.request.message == "Cue Not in Library")
        #expect(app.requestPlaybackCommandPanelSearchAction(.playFromThisCue, ordinal: 1))
        #expect(app.playback.commandPanelPresentation?.page == .searchResults)
        #expect(app.search.selectedSearchResult?.entryID == results[0].entryID)
        #expect(
            app.playback.errorMessages[.notInLibrary]
                == "This item is no longer in the library."
        )
    }
}

@MainActor
@Test
func commandPanelHeldSearchResultsRetainCueContentPastFirstHundredDuringReclamation() async throws {
    let allResults: [SubtitleSearchResult] = (0..<150).map { ordinal in
        libraryChangeSearchResult(entryID: Int64(30_000 + ordinal))
    }
    try await withLibraryChangeApp { app, _ in
        app.search.replaceResultState(
            results: allResults,
            orderedCueIDs: allResults.map(\.entryID),
            status: .completed,
            totalCount: allResults.count,
            fileSummaries: [],
            countState: .exact,
            knownResultCount: allResults.count,
            knownFileCount: 1,
            hasMore: false
        )
        app.search.selectResult(allResults[0])
        app.activePlaybackSource = .search
        app.playback.isPlaybackSurfaceExpanded = true
        #expect(app.presentPlaybackCommandPanelSearch(query: "cue", startsSearch: false))
        #expect(app.playback.commandPanelSearchWindow?.snapshot.totalCount == 150)

        // Freeze the Command Panel search results before underlying search state changes.
        app.holdPlaybackBeforeIndexedContentChange()
        _ = app.search.clearResults()
        _ = app.search.reclaimUnusedCueContent()

        let tailCueID = allResults[149].entryID
        #expect(app.externalRetainedCueIDsForSearchReclamation().contains(tailCueID))
        #expect(app.playback.commandPanelSearchWindow?.item(at: 149)?.primaryCueText == "cue \(tailCueID)")

        // Closing the Command Panel releases its retained search cues so reclamation frees them.
        _ = app.playback.dismissCommandPanel()
        #expect(!app.externalRetainedCueIDsForSearchReclamation().contains(tailCueID))
        #expect(app.search.cachedCueContent(for: tailCueID) == nil)
    }
}

@MainActor
@Test
func aRecentExcerptListWithNothingLeftInTheLibrarySaysSoAndStaysOpen() async throws {
    try await withLibraryChangeApp { app, database in
        app.playback.ensurePlayerInitialized()
        _ = try playLibraryChangeSearch(["A", "B"], selecting: 1, app: app, database: database)
        let excerptDatabase = try #require(app.excerpt.database)
        let list = try excerptDatabase.createExcerptList(name: "Favorites")
        let selection = try #require(
            try PlaybackSubtitleDatabase(path: database.path).cueTextSelection(
                forSubtitleFile: URL(fileURLWithPath: "/Media/A.srt"),
                atMilliseconds: 1_500
            )
        )
        _ = try excerptDatabase.upsertExcerpt(selection: selection, listID: list.id)
        let pastPlayedAt = Date(timeIntervalSince1970: 1_700_000_000)
        let expectedPlayedAt = ISO8601DateFormatter().string(from: pastPlayedAt)
        try excerptDatabase.recordRecentExcerptPlayback(
            listID: list.id,
            cueID: try #require(selection.cueLineID),
            playedAt: pastPlayedAt
        )
        app.excerpt.installRecentListSummaries(
            try excerptDatabase.recentExcerptListSummaries()
        )
        _ = try database.publishLibraryIndex(
            PreparedLibraryIndex(
                folder: URL(fileURLWithPath: "/Media"),
                changedFiles: [],
                bindingRefreshes: [],
                missingVideoSubtitleFiles: [],
                keptSubtitlePaths: ["/Media/B.srt"]
            )
        )
        let summariesAfterRemoval = try excerptDatabase.recentExcerptListSummaries()
        #expect(summariesAfterRemoval.map(\.id) == [list.id])
        #expect(summariesAfterRemoval.first?.cueCount == 0)
        #expect(summariesAfterRemoval.first?.list.recentPlayedAt == expectedPlayedAt)

        app.playback.presentCommandPanel(
            PlaybackCommandPanelPresentation(
                page: .recentExcerpts,
                query: "",
                selectedOrdinal: 0,
                resumesPlaybackOnDismiss: false
            )
        )

        #expect(app.openPlaybackCommandPanelRecentExcerpt(at: 0))
        #expect(app.playback.commandPanelPresentation?.page == .recentExcerpts)
        #expect(
            app.toast.visibleItems.last?.request
                == PlaybackToastRequest.noAvailableCues
        )
        #expect(
            app.toast.visibleItems.last?.request.message
                == "No Available Cues"
        )
        #expect(try excerptDatabase.excerptList(id: list.id)?.recentPlayedAt == expectedPlayedAt)
    }
}

@MainActor
@Test
func exitingPlaybackOfVideoThatLeftLibraryDoesNotSaveHistoryOrPolluteDatabase() async throws {
    try await withLibraryChangeApp { app, database in
        app.playback.ensurePlayerInitialized()
        try indexLibraryChangeVideo("A", in: database)
        try LibraryDatabase(path: database.path)
            .refreshPresentationAfterIndexedContentChange()
        let media = URL(fileURLWithPath: "/Media")
        app.indexing.appendFolder(media)
        let videos = try #require(app.library.libraryDatabase).libraryVideos(under: [media])
        let videoA = try #require(videos.first { $0.videoPath == "/Media/A.mkv" })
        app.library.libraryPlaybackNavigationVideos = videos
        app.openLibraryVideo(videoA)
        app.activePlaybackSource = .library(videoPath: videoA.videoPath)

        let playbackViewModel = try #require(app.playback.playbackViewModel)
        let player = try #require(app.playback.player)
        playbackViewModel.player(player, didUpdateTimePosition: 45.0)
        playbackViewModel.player(player, didUpdateDuration: 100.0)
        await Task.yield()

        // Video leaves the library while playing.
        _ = try database.publishLibraryIndex(
            PreparedLibraryIndex(
                folder: media,
                changedFiles: [],
                bindingRefreshes: [],
                missingVideoSubtitleFiles: [],
                keptSubtitlePaths: []
            )
        )
        try LibraryDatabase(path: database.path)
            .refreshPresentationAfterIndexedContentChange()
        app.reconcilePlaybackAfterIndexedContentChange()
        #expect(app.currentPlaybackItemLeftLibrary)

        // User exits playback.
        app.stopPlayback()
        app.library.libraryPlaybackHistoryWriter.flush()

        // Verify that database does not retain history or orphan records.
        let videoURL = URL(fileURLWithPath: videoA.videoPath)
        #expect(try app.library.libraryDatabase?.libraryPlaybackHistory(forVideoFile: videoURL) == nil)

        // Re-adding the folder should initialize the video with 0 progress and unwatched status.
        try indexLibraryChangeVideo("A", in: database)
        try LibraryDatabase(path: database.path)
            .refreshPresentationAfterIndexedContentChange()
        let readdedVideos = try #require(app.library.libraryDatabase).libraryVideos(under: [media])
        let readdedVideoA = try #require(readdedVideos.first { $0.videoPath == "/Media/A.mkv" })
        #expect(try app.library.libraryDatabase?.libraryPlaybackHistory(forVideoFile: videoURL) == nil)
        #expect(app.library.libraryResumePositionMilliseconds(for: readdedVideoA) == 0)
        let detail = try #require(
            try LibraryDatabase(path: database.path)
                .completeLibraryFolderDetail(folderPath: media.path)
        )
        #expect(detail.videos.first?.watchState == .unwatched)
    }
}

private func libraryChangeRecentVideo(_ name: String) -> RecentLibraryWatchingPresentation {
    RecentLibraryWatchingPresentation(
        videoFileID: 1,
        subtitleFileID: 1,
        videoPath: "/Media/\(name).mkv",
        videoName: "\(name).mkv",
        duration: 100,
        subtitlePath: "/Media/\(name).srt",
        subtitleFormat: .srt,
        displayTitle: name,
        fileExtension: "mkv",
        folderPath: "/Media",
        folderTitle: "Media",
        episodeNumber: 1,
        positionMilliseconds: 0,
        playbackDuration: 100,
        watchState: .unwatched,
        updatedAt: "2026-09-25T00:00:00Z",
        coverPath: nil,
        coverRevision: nil
    )
}

/// Indexes one video per name, makes them the search results, and plays the
/// one at `selecting` as a Search playlist.
@MainActor
private func playLibraryChangeSearch(
    _ names: [String],
    selecting ordinal: Int,
    app: AppCoordinator,
    database: IndexingDatabase
) throws -> [SubtitleSearchResult] {
    for name in names {
        try indexLibraryChangeVideo(name, in: database)
    }
    let results = try SearchDatabase(path: database.path)
        .searchPage("placeholder", limit: 100)
        .results
        .sorted { $0.videoPath < $1.videoPath }
    app.search.replaceResultState(
        results: results,
        status: app.search.searchStatus,
        totalCount: results.count,
        fileSummaries: [],
        countState: .exact,
        knownResultCount: results.count,
        knownFileCount: results.count,
        hasMore: false
    )
    app.openSearchResult(
        results[ordinal],
        playbackSearchPromotion: PlaybackSearchPromotion(
            query: "placeholder",
            scopePaths: [],
            selectedOrdinal: ordinal
        )
    )
    return results
}

private func libraryChangeSearchResult(entryID: Int64) -> SubtitleSearchResult {
    SubtitleSearchResult(
        entryID: entryID,
        subtitlePath: "/Media/\(entryID).srt",
        subtitleFormat: .srt,
        videoPath: "/Media/\(entryID).mkv",
        videoName: "\(entryID).mkv",
        startMilliseconds: 1_000,
        endMilliseconds: 2_000,
        content: "cue \(entryID)",
        cueLines: ["cue \(entryID)"]
    )
}

private func indexLibraryChangeVideo(
    _ basename: String,
    in database: IndexingDatabase
) throws {
    try database.replaceEntries(
        subtitleFile: URL(fileURLWithPath: "/Media/\(basename).srt"),
        videoFile: URL(fileURLWithPath: "/Media/\(basename).mkv"),
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:02,000",
                startMilliseconds: 1_000,
                endMilliseconds: 2_000,
                text: "placeholder \(basename)"
            )
        ]
    )
}

/// The subtitle stays matched to its video but no longer has the cue.
private func emptyLibraryChangeSubtitle(
    _ basename: String,
    in database: IndexingDatabase
) throws {
    try database.replaceEntries(
        subtitleFile: URL(fileURLWithPath: "/Media/\(basename).srt"),
        videoFile: URL(fileURLWithPath: "/Media/\(basename).mkv"),
        entries: []
    )
}

@MainActor
private func withLibraryChangeApp(
    _ body: @MainActor (AppCoordinator, IndexingDatabase) async throws -> Void
) async throws {
    let suiteName = "CueSeekerLibraryChangeTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let databaseURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerLibraryChangeTests-\(UUID().uuidString)")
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
