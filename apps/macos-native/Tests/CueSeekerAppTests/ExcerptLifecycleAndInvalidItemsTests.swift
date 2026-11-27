import Foundation
import AppKit
import Testing
@testable import CueSeekerCore
@testable import CueSeekerApp

@MainActor
struct ExcerptLifecycleAndInvalidItemsTests {
    @Test
    func excerptRemainsIntactDuringTaskAndDefersReloadUntilReappearance() async throws {
        try await withExcerptTestApp { app, database in
            // Set up a video and an excerpt
            try indexExcerptVideo("Episode1", in: database)
            let excerptDB = try #require(app.excerpt.database)
            let list = try excerptDB.createExcerptList(name: "Favorites", description: "")
            let cue = try #require(try SearchDatabase(path: database.path).searchPage("placeholder", limit: 10).results.first)
            _ = try excerptDB.upsertExcerpt(cueID: cue.entryID, listID: list.id)
            app.excerpt.setActiveListID(list.id)
            app.excerpt.reloadTableRows()
            await app.excerpt.tableRowsTask?.value
            app.excerpt.reloadListOverview()
            await app.excerpt.listOverviewTask?.value

            let initialListCount = app.excerpt.listOverview.lists.count
            #expect(initialListCount >= 1)
            #expect(app.excerpt.tableRowStore.snapshot.totalRowCount == 1)

            // Simulate task start (prepareExcerptForIndexedContentMutation)
            app.excerpt.prepareForIndexedContentMutation(under: [URL(fileURLWithPath: "/Media")])
            // During task: must not be cleared
            #expect(app.excerpt.listOverview.lists.count == initialListCount)
            #expect(app.excerpt.tableRowStore.snapshot.totalRowCount == 1)
            #expect(app.excerpt.needsReloadAfterIndexedContentMutation == true)

            // Task finishes (reloadExcerptAfterIndexedContentMutation)
            app.excerpt.markReloadNeededAfterIndexedContentMutation()
            // Right after task completes: must NOT immediately reload
            #expect(app.excerpt.needsReloadAfterIndexedContentMutation == true)

            // Now interface reappears (e.g. user navigates to excerpt list)
            app.excerpt.refreshOnReappearanceIfNeeded()
            #expect(app.excerpt.needsReloadAfterIndexedContentMutation == false)
        }
    }

    @Test
    func openingInvalidExcerptShowsNotInLibraryErrorAndStopsPlayer() async throws {
        try await withExcerptTestApp { app, database in
            app.playback.ensurePlayerInitialized()
            try indexExcerptVideo("Episode1", in: database)
            let excerptDB = try #require(app.excerpt.database)
            let list = try excerptDB.createExcerptList(name: "Favorites", description: "")
            let cue = try #require(try SearchDatabase(path: database.path).searchPage("placeholder", limit: 10).results.first)
            let saved = try excerptDB.upsertExcerpt(cueID: cue.entryID, listID: list.id)

            // Now remove the video from library so cue becomes invalid
            try database.replaceEntries(
                subtitleFile: URL(fileURLWithPath: "/Media/Episode1.srt"),
                videoFile: URL(fileURLWithPath: "/Media/Episode1.mkv"),
                entries: []
            )

            // Attempt to play the excerpt
            app.openExcerpt(saved)

            #expect(app.currentPlaybackItemLeftLibrary == true)
            #expect(app.playback.playbackStatus == .loadFailed)
            #expect(app.playback.errorMessages[.notInLibrary] == "This item is no longer in the library")
            #expect(app.playback.isPlaybackSurfaceExpanded == true)
            #expect(app.playback.playlistPosition == nil)
            #expect(app.playback.playbackViewModel?.feedback?.text == "No Available Excerpts")
            #expect(app.playback.playbackViewModel?.feedback?.icon == .warning)

            // Exiting playback dismisses error banner
            app.stopPlayback()
            #expect(app.playback.errorMessages[.notInLibrary] == nil)
        }
    }

    @Test
    func openingInvalidExcerptWithTableScopeAndNonZeroOrdinalDoesNotCrash() async throws {
        try await withExcerptTestApp { app, database in
            app.playback.ensurePlayerInitialized()
            try indexExcerptVideo("Episode1", in: database)
            let excerptDB = try #require(app.excerpt.database)
            let list = try excerptDB.createExcerptList(name: "Favorites", description: "")
            let cue = try #require(try SearchDatabase(path: database.path).searchPage("placeholder", limit: 10).results.first)
            let saved = try excerptDB.upsertExcerpt(cueID: cue.entryID, listID: list.id)

            // Remove video from library
            try database.replaceEntries(
                subtitleFile: URL(fileURLWithPath: "/Media/Episode1.srt"),
                videoFile: URL(fileURLWithPath: "/Media/Episode1.mkv"),
                entries: []
            )

            // Pass non-zero ordinal like a table click on an item that has left library
            app.openExcerpt(
                saved,
                cueID: cue.entryID,
                navigationCueIDs: [cue.entryID],
                sourceListID: list.id,
                playlistSelectedOrdinal: 1,
                displayTitle: "Episode1"
            )

            #expect(app.currentPlaybackItemLeftLibrary == true)
            #expect(app.playback.playbackStatus == .loadFailed)
            #expect(app.playback.errorMessages[.notInLibrary] == "This item is no longer in the library")
            #expect(app.playback.isPlaybackSurfaceExpanded == true)
            #expect(app.playback.player != nil)
            #expect(app.playback.playbackViewModel != nil)
            #expect(app.playback.playlistPosition == nil)
            #expect(app.playback.playlistSource != nil)
            #expect(app.openPlaybackSubtitleFocusFromUser() == true)
            #expect(app.playback.subtitleFocusSession != nil)
            #expect(app.playback.errorMessages[.notInLibrary] == nil)
        }
    }

    @Test
    func invalidExcerptKeepsPlaylistSourceAndAllowsNavigatingToSurvivingExcerpt() async throws {
        try await withExcerptTestApp { app, database in
            app.playback.ensurePlayerInitialized()
            try indexExcerptVideo("Episode1", in: database)
            try indexExcerptVideo("Episode2", in: database)
            let excerptDB = try #require(app.excerpt.database)
            let list = try excerptDB.createExcerptList(name: "Favorites", description: "")
            let cue1 = try #require(try SearchDatabase(path: database.path).searchPage("Episode1", limit: 10).results.first)
            let cue2 = try #require(try SearchDatabase(path: database.path).searchPage("Episode2", limit: 10).results.first)
            let saved1 = try excerptDB.upsertExcerpt(cueID: cue1.entryID, listID: list.id)
            let saved2 = try excerptDB.upsertExcerpt(cueID: cue2.entryID, listID: list.id)

            app.excerpt.setActiveListID(list.id)
            app.excerpt.reloadTableRows()
            await app.excerpt.tableRowsTask?.value

            // Remove only Episode1 from library
            try database.replaceEntries(
                subtitleFile: URL(fileURLWithPath: "/Media/Episode1.srt"),
                videoFile: URL(fileURLWithPath: "/Media/Episode1.mkv"),
                entries: []
            )

            // Open invalid excerpt 1
            app.openExcerpt(
                saved1,
                cueID: cue1.entryID,
                navigationCueIDs: [cue1.entryID, cue2.entryID],
                sourceListID: list.id,
                playlistSelectedOrdinal: 0,
                displayTitle: "Episode1"
            )

            #expect(app.currentPlaybackItemLeftLibrary == true)
            #expect(app.playback.playbackStatus == .loadFailed)
            #expect(app.playback.playlistSource != nil)
            #expect(app.playback.playlistSource?.boundary.totalCount == 1)
            #expect(app.playback.playlistSource?.item(at: 0)?.identity == .excerpt(cue2.entryID))
            #expect(app.playback.errorMessages[.notInLibrary] == "This item is no longer in the library")

            // Navigate to next available excerpt (Episode2)
            app.goNext()

            #expect(app.currentPlaybackItemLeftLibrary == false)
            #expect(app.excerpt.selectedPlaybackCueID == cue2.entryID)
            #expect(app.excerpt.selectedExcerpt?.content == saved2.content)
            #expect(app.canGoPrevious == false)
            #expect(app.canGoNext == false)
            #expect(app.playback.errorMessages[.notInLibrary] == nil)
        }
    }

    @Test
    func invalidExcerptMoveAndDuplicateAreIntercepted() async throws {
        try await withExcerptTestApp { app, database in
            try indexExcerptVideo("Episode1", in: database)
            let excerptDB = try #require(app.excerpt.database)
            let list1 = try excerptDB.createExcerptList(name: "List1", description: "")
            let list2 = try excerptDB.createExcerptList(name: "List2", description: "")
            let cue = try #require(try SearchDatabase(path: database.path).searchPage("placeholder", limit: 10).results.first)
            let saved = try excerptDB.upsertExcerpt(cueID: cue.entryID, listID: list1.id)

            // Remove video from library so cue becomes invalid
            try database.replaceEntries(
                subtitleFile: URL(fileURLWithPath: "/Media/Episode1.srt"),
                videoFile: URL(fileURLWithPath: "/Media/Episode1.mkv"),
                entries: []
            )

            // Attempt to move
            let moveSuccess = app.excerpt.moveExcerpt(saved, toListID: list2.id, listName: list2.name)
            #expect(moveSuccess == false)
            #expect(app.toast.visibleItems.last?.request == TableToastRequest.cueNotInLibrary)

            // Attempt to duplicate
            let dupSuccess = app.excerpt.duplicateExcerpt(saved, toListID: list2.id, listName: list2.name)
            #expect(dupSuccess == false)
            #expect(app.toast.visibleItems.last?.request == TableToastRequest.cueNotInLibrary)

            // Attempt beginCreatingExcerptList with pending transfer
            app.excerpt.beginCreatingExcerptList(
                pendingTransfer: ExcerptListEditorPendingTransfer(
                    action: .moveToList,
                    target: .excerpt(saved)
                )
            )
            #expect(app.excerpt.listEditorSession == nil)
            #expect(app.toast.visibleItems.last?.request == TableToastRequest.cueNotInLibrary)
        }
    }

    @Test
    func residentExcerptTableProjectionCountsOnlyValidCuesInFilterDistributionWhileKeepingUnavailableRows() async throws {
        try await withExcerptTestApp { app, database in
            try indexExcerptVideo("Episode1", in: database)
            try indexExcerptVideo("Episode2", in: database)
            let excerptDB = try #require(app.excerpt.database)
            let list = try excerptDB.createExcerptList(name: "MixedList", description: "")
            let cue1 = try #require(try SearchDatabase(path: database.path).searchPage("Episode1", limit: 10).results.first)
            let cue2 = try #require(try SearchDatabase(path: database.path).searchPage("Episode2", limit: 10).results.first)
            _ = try excerptDB.upsertExcerpt(cueID: cue1.entryID, listID: list.id)
            _ = try excerptDB.upsertExcerpt(cueID: cue2.entryID, listID: list.id)

            // Make Episode1 unavailable
            try database.replaceEntries(
                subtitleFile: URL(fileURLWithPath: "/Media/Episode1.srt"),
                videoFile: URL(fileURLWithPath: "/Media/Episode1.mkv"),
                entries: []
            )

            app.excerpt.setActiveListID(list.id)
            app.excerpt.reloadTableRows()
            await app.excerpt.tableRowsTask?.value
            app.excerpt.reloadListOverview()
            await app.excerpt.listOverviewTask?.value

            let listSummary = try #require(app.excerpt.listOverview.lists.first(where: { $0.id == list.id }))
            #expect(listSummary.cueCount == 1)

            let projection = app.excerpt.residentExcerptTableProjection(
                searchText: "",
                facetFilter: CueFacetFilter()
            )
            #expect(projection.relations.count == 2)
            #expect(projection.distribution.totalCount == 1)
            #expect(app.excerpt.tableRowStore.snapshot.displayIndex(forRow: 0) == nil)
            #expect(app.excerpt.tableRowStore.snapshot.displayIndex(forRow: 1) == 1)
        }
    }

    @Test
    func activeSearchOrFilterActionUnfreezesExcerptTableAfterIndexedContentMutation() async throws {
        try await withExcerptTestApp { app, database in
            try indexExcerptVideo("Episode1", in: database)
            try indexExcerptVideo("Episode2", in: database)
            let excerptDB = try #require(app.excerpt.database)
            let list = try excerptDB.createExcerptList(name: "FreezeList", description: "")
            let cue1 = try #require(try SearchDatabase(path: database.path).searchPage("Episode1", limit: 10).results.first)
            let cue2 = try #require(try SearchDatabase(path: database.path).searchPage("Episode2", limit: 10).results.first)
            _ = try excerptDB.upsertExcerpt(cueID: cue1.entryID, listID: list.id)
            _ = try excerptDB.upsertExcerpt(cueID: cue2.entryID, listID: list.id)

            app.excerpt.setActiveListID(list.id)
            app.excerpt.reloadTableRows()
            await app.excerpt.tableRowsTask?.value
            #expect(app.excerpt.tableRowStore.snapshot.unavailableRows.isEmpty)

            // Background mutation makes Episode1 unavailable while page is frozen
            app.excerpt.prepareForIndexedContentMutation(under: [URL(fileURLWithPath: "/Media")])
            try database.replaceEntries(
                subtitleFile: URL(fileURLWithPath: "/Media/Episode1.srt"),
                videoFile: URL(fileURLWithPath: "/Media/Episode1.mkv"),
                entries: []
            )
            app.excerpt.markReloadNeededAfterIndexedContentMutation()
            #expect(app.excerpt.needsReloadAfterIndexedContentMutation == true)
            #expect(app.excerpt.tableRowStore.snapshot.unavailableRows.isEmpty)

            // Active search input unfreezes and pulls latest DB state
            app.excerpt.updateSearchQuery("placeholder")
            await app.excerpt.tableRowsTask?.value
            await app.excerpt.listOverviewTask?.value

            #expect(app.excerpt.needsReloadAfterIndexedContentMutation == false)
            #expect(app.excerpt.tableRowStore.snapshot.unavailableRows == [0])
        }
    }

    @Test
    func removingExcerptWhileFrozenAdjustsCountByDisplayedValidityAndPreservesFrozenState() async throws {
        try await withExcerptTestApp { app, database in
            try indexExcerptVideo("Episode1", in: database)
            try indexExcerptVideo("Episode2", in: database)
            let excerptDB = try #require(app.excerpt.database)
            let list = try excerptDB.createExcerptList(name: "FrozenRemoveList", description: "")
            let cue1 = try #require(try SearchDatabase(path: database.path).searchPage("Episode1", limit: 10).results.first)
            let cue2 = try #require(try SearchDatabase(path: database.path).searchPage("Episode2", limit: 10).results.first)
            let saved1 = try excerptDB.upsertExcerpt(cueID: cue1.entryID, listID: list.id)
            let saved2 = try excerptDB.upsertExcerpt(cueID: cue2.entryID, listID: list.id)

            // Make saved1 already unavailable before opening the page
            try database.replaceEntries(
                subtitleFile: URL(fileURLWithPath: "/Media/Episode1.srt"),
                videoFile: URL(fileURLWithPath: "/Media/Episode1.mkv"),
                entries: []
            )

            app.excerpt.setActiveListID(list.id)
            app.excerpt.reloadTableRows()
            await app.excerpt.tableRowsTask?.value
            app.excerpt.reloadListOverview()
            await app.excerpt.listOverviewTask?.value

            #expect(app.excerpt.listOverview.lists.first(where: { $0.id == list.id })?.cueCount == 1)

            // Freeze page and make saved2 unavailable in background
            app.excerpt.prepareForIndexedContentMutation(under: [URL(fileURLWithPath: "/Media")])
            try database.replaceEntries(
                subtitleFile: URL(fileURLWithPath: "/Media/Episode2.srt"),
                videoFile: URL(fileURLWithPath: "/Media/Episode2.mkv"),
                entries: []
            )
            app.excerpt.markReloadNeededAfterIndexedContentMutation()

            // Removing saved1 (already displayed as unavailable) does not decrement valid count
            let displayedUnavailable = try #require(app.excerpt.tableRowStore.snapshot.excerpt(entryID: Int(saved1.id)))
            #expect(!displayedUnavailable.isValid)
            #expect(app.excerpt.removeExcerpt(displayedUnavailable, reloadPresentation: false))
            await app.excerpt.mutationTask?.value
            #expect(app.excerpt.listOverview.lists.first(where: { $0.id == list.id })?.cueCount == 1)
            #expect(app.excerpt.needsReloadAfterIndexedContentMutation == true)

            // Removing saved2 (displayed as valid on frozen screen) decrements valid count by 1
            let displayedValid = try #require(app.excerpt.tableRowStore.snapshot.excerpt(entryID: Int(saved2.id)))
            #expect(displayedValid.isValid)
            #expect(app.excerpt.removeExcerpt(displayedValid, reloadPresentation: false))
            await app.excerpt.mutationTask?.value
            #expect(app.excerpt.listOverview.lists.first(where: { $0.id == list.id })?.cueCount == 0)
            #expect(app.excerpt.needsReloadAfterIndexedContentMutation == true)
        }
    }

    @Test
    func openingExcerptListPlaybackInterceptsEmptyAndAllUnavailableListsWithoutUpdatingRecentPlayedAt() async throws {
        try await withExcerptTestApp { app, database in
            app.playback.ensurePlayerInitialized()
            try indexExcerptVideo("Episode1", in: database)
            let excerptDB = try #require(app.excerpt.database)
            let emptyList = try excerptDB.createExcerptList(
                name: "NeverPlayedEmpty",
                description: "",
                createdAt: Date(timeIntervalSince1970: 100)
            )
            let playedList = try excerptDB.createExcerptList(
                name: "AllUnavailablePlayback",
                description: "",
                createdAt: Date(timeIntervalSince1970: 200)
            )
            let cue = try #require(try SearchDatabase(path: database.path).searchPage("Episode1", limit: 10).results.first)
            let saved = try excerptDB.upsertExcerpt(cueID: cue.entryID, listID: playedList.id)
            let pastPlayedAt = Date(timeIntervalSince1970: 1_700_000_000)
            let expectedPlayedAt = ISO8601DateFormatter().string(from: pastPlayedAt)
            try excerptDB.recordRecentExcerptPlayback(
                listID: playedList.id,
                cueID: cue.entryID,
                playedAt: pastPlayedAt
            )

            app.openExcerptList(id: playedList.id)
            await app.excerpt.tableRowsTask?.value
            app.excerpt.reloadListOverview()
            await app.excerpt.listOverviewTask?.value

            // 1. Empty list is included in Recent (Never Played) and intercepted on click without updating recentPlayedAt
            let emptyRecentSummary = try #require(app.excerpt.recentListSummaries.first(where: { $0.id == emptyList.id }))
            #expect(emptyRecentSummary.list.recentPlayedAt == nil)
            app.openExcerptListPlayback(emptyRecentSummary)
            #expect(app.playback.isPlaybackSurfaceExpanded == false)
            #expect(app.toast.visibleItems.last?.request == PlaybackToastRequest.noAvailableExcerpts)
            #expect(try excerptDB.excerptList(id: emptyList.id)?.recentPlayedAt == nil)

            // 2. Frozen Excerpt Detail Play (resumeExcerpt == nil) and Resume (resumeExcerpt != nil) buttons,
            //    as well as Workbench Recent click, intercept when background changes leave 0 valid excerpts
            let frozenResumeSummary = try #require(app.excerpt.activeListSummary)
            #expect(frozenResumeSummary.cueCount == 1)
            #expect(frozenResumeSummary.resumeExcerpt?.id == saved.id)
            let frozenPlaySummary = ExcerptListSummary(
                list: frozenResumeSummary.list,
                cueCount: frozenResumeSummary.cueCount,
                resumeExcerpt: nil,
                resumePosition: nil
            )

            app.excerpt.prepareForIndexedContentMutation(under: [URL(fileURLWithPath: "/Media")])
            try database.replaceEntries(
                subtitleFile: URL(fileURLWithPath: "/Media/Episode1.srt"),
                videoFile: URL(fileURLWithPath: "/Media/Episode1.mkv"),
                entries: []
            )
            app.excerpt.markReloadNeededAfterIndexedContentMutation()

            app.toast.dismissAll()
            app.openExcerptListPlayback(frozenPlaySummary)
            #expect(app.playback.isPlaybackSurfaceExpanded == false)
            #expect(app.toast.visibleItems.last?.request == PlaybackToastRequest.noAvailableExcerpts)
            #expect(try excerptDB.excerptList(id: playedList.id)?.recentPlayedAt == expectedPlayedAt)

            app.toast.dismissAll()
            app.openExcerptListPlayback(frozenResumeSummary)
            #expect(app.playback.isPlaybackSurfaceExpanded == false)
            #expect(app.toast.visibleItems.last?.request == PlaybackToastRequest.noAvailableExcerpts)
            #expect(try excerptDB.excerptList(id: playedList.id)?.recentPlayedAt == expectedPlayedAt)

            app.toast.dismissAll()
            app.openExcerptListPlayback(frozenResumeSummary)
            #expect(app.playback.isPlaybackSurfaceExpanded == false)
            #expect(app.toast.visibleItems.last?.request == PlaybackToastRequest.noAvailableExcerpts)
            #expect(try excerptDB.excerptList(id: playedList.id)?.recentPlayedAt == expectedPlayedAt)

            // 3. Reconciled Excerpt Detail hides progress/resume and disables Play, while Recent retains playedList in its played group
            app.excerpt.refreshOnReappearanceIfNeeded()
            await app.excerpt.tableRowsTask?.value
            await app.excerpt.listOverviewTask?.value

            #expect(app.excerpt.activeListSummary?.cueCount == 0)
            #expect(app.excerpt.activeListSummary?.resumeExcerpt == nil)
            #expect(app.excerpt.activeListSummary?.resumePosition == nil)
            #expect(app.excerpt.activeListHasPlayableContent == false)
            #expect(app.excerpt.recentListSummaries.map(\.id) == [playedList.id, emptyList.id])
            #expect(app.excerpt.recentListSummaries.first?.cueCount == 0)
            #expect(app.excerpt.recentListSummaries.first?.list.recentPlayedAt == expectedPlayedAt)
        }
    }

    @Test
    func batchSaveMoveDuplicateAndRemoveExcerptsHandlePartialDuplicatesStrictSkipAndSelectionRemap() async throws {
        try await withExcerptTestApp { app, database in
            try indexExcerptVideo("Episode1", in: database)
            try indexExcerptVideo("Episode2", in: database)
            try indexExcerptVideo("Episode3", in: database)
            let excerptDB = try #require(app.excerpt.database)
            let listA = try excerptDB.createExcerptList(name: "ListA", description: "")
            let listB = try excerptDB.createExcerptList(name: "ListB", description: "")
            let listC = try excerptDB.createExcerptList(name: "ListC", description: "")

            let searchDB = try SearchDatabase(path: database.path)
            let cue1 = try #require(try searchDB.searchPage("Episode1", limit: 10).results.first)
            let cue2 = try #require(try searchDB.searchPage("Episode2", limit: 10).results.first)
            let cue3 = try #require(try searchDB.searchPage("Episode3", limit: 10).results.first)

            app.excerpt.reloadListOverview()
            await app.excerpt.listOverviewTask?.value

            // 1. Batch save cue1, cue2, cue3 to ListA
            #expect(app.excerpt.saveExcerpts(
                cueIDs: [cue1.entryID, cue2.entryID, cue3.entryID],
                toListID: listA.id,
                listName: listA.name
            ))
            await app.excerpt.mutationTask?.value
            #expect(app.toast.visibleItems.last?.request == ExcerptToastRequest.saveSucceeded(listName: listA.name))
            #expect(try excerptDB.excerptRelations(listID: listA.id).map(\.cueID) == [cue1.entryID, cue2.entryID, cue3.entryID])

            // Saving the exact same 3 cues again to ListA shows already-exists warning
            #expect(!app.excerpt.saveExcerpts(
                cueIDs: [cue1.entryID, cue2.entryID, cue3.entryID],
                toListID: listA.id,
                listName: listA.name
            ))
            #expect(app.toast.visibleItems.last?.request == ExcerptToastRequest.destinationAlreadyContainsCue(listName: listA.name))

            // Pre-populate cue2 into ListB so moving [cue1, cue2, cue3] from ListA -> ListB has a partial duplicate
            _ = try excerptDB.upsertExcerpt(cueID: cue2.entryID, listID: listB.id)
            app.excerpt.reloadListOverview()
            await app.excerpt.listOverviewTask?.value

            app.excerpt.setActiveListID(listA.id)
            app.excerpt.reloadTableRows()
            await app.excerpt.tableRowsTask?.value

            let itemsInA = try excerptDB.excerpts(listID: listA.id)
            #expect(itemsInA.count == 3)

            // Select all 3 rows in ListA
            var selection = TableSandboxRowSelectionState()
            selection.toggleAll(rowCount: 3)
            app.excerpt.tableSelectionState = selection
            app.excerpt.tableSelectionEntryIDs = app.excerpt.tableRowStore.snapshot.orderedEntryIDs

            // 2. Batch duplicate [item1, item2] to ListB -> partial duplicate succeeds and skips item2
            #expect(app.excerpt.duplicateExcerpts(
                [itemsInA[0], itemsInA[1]],
                toListID: listC.id,
                listName: listC.name
            ))
            await app.excerpt.mutationTask?.value
            #expect(app.toast.visibleItems.last?.request == ExcerptToastRequest.duplicateSucceeded(listName: listC.name))
            #expect(try excerptDB.excerptRelations(listID: listC.id).map(\.cueID) == [cue1.entryID, cue2.entryID])

            // 3. Batch move all 3 items from ListA to ListB -> strict skip keeps cue2 in ListA and checked at row 0!
            #expect(app.excerpt.moveExcerpts(
                itemsInA,
                toListID: listB.id,
                listName: listB.name
            ))
            await app.excerpt.mutationTask?.value
            #expect(app.toast.visibleItems.last?.request == ExcerptToastRequest.moveSucceeded(listName: listB.name))
            #expect(try excerptDB.excerptRelations(listID: listA.id).map(\.cueID) == [cue2.entryID])
            #expect(try excerptDB.excerptRelations(listID: listB.id).map(\.cueID) == [cue2.entryID, cue1.entryID, cue3.entryID])

            // Remaining row in ListA (cue2) stays checked at its new row index 0
            #expect(app.excerpt.tableRowStore.snapshot.totalRowCount == 1)
            #expect(app.excerpt.tableSelectionState.selectedRows(rowCount: 1) == [0])

            // Attempting to move the remaining duplicate item to ListB again shows already-exists warning and leaves it in ListA
            let survivingItem = try #require(try excerptDB.excerpts(listID: listA.id).first)
            #expect(!app.excerpt.moveExcerpts(
                [survivingItem],
                toListID: listB.id,
                listName: listB.name
            ))
            #expect(app.toast.visibleItems.last?.request == ExcerptToastRequest.destinationAlreadyContainsCue(listName: listB.name))
            #expect(try excerptDB.excerptRelations(listID: listA.id).count == 1)

            // 4. Batch remove from ListB removes all items and clears selection
            app.excerpt.setActiveListID(listB.id)
            app.excerpt.reloadTableRows()
            await app.excerpt.tableRowsTask?.value
            let itemsInB = try excerptDB.excerpts(listID: listB.id)
            #expect(itemsInB.count == 3)

            var selectionB = TableSandboxRowSelectionState()
            selectionB.toggleAll(rowCount: 3)
            app.excerpt.tableSelectionState = selectionB
            app.excerpt.tableSelectionEntryIDs = app.excerpt.tableRowStore.snapshot.orderedEntryIDs

            #expect(app.excerpt.removeExcerpts(itemsInB, reloadPresentation: false))
            await app.excerpt.mutationTask?.value
            #expect(try excerptDB.excerptRelations(listID: listB.id).isEmpty)
            #expect(app.excerpt.tableRowStore.snapshot.totalRowCount == 0)
            #expect(app.excerpt.tableSelectionState.selectedCount(rowCount: 0) == 0)
        }
    }

    @Test
    func batchNewListPendingTransferSavesOrMovesSelectedItemsToNewlyCreatedList() async throws {
        try await withExcerptTestApp { app, database in
            try indexExcerptVideo("Episode1", in: database)
            try indexExcerptVideo("Episode2", in: database)
            let excerptDB = try #require(app.excerpt.database)
            let searchDB = try SearchDatabase(path: database.path)
            let cue1 = try #require(try searchDB.searchPage("Episode1", limit: 10).results.first)
            let cue2 = try #require(try searchDB.searchPage("Episode2", limit: 10).results.first)

            app.excerpt.reloadListOverview()
            await app.excerpt.listOverviewTask?.value

            // Create new list from batch Save to Excerpt List (.cues)
            app.excerpt.beginCreatingExcerptList(
                pendingTransfer: ExcerptListEditorPendingTransfer(
                    action: .saveToExcerpt,
                    target: .cues([cue1.entryID, cue2.entryID])
                )
            )
            let session = try #require(app.excerpt.listEditorSession)
            session.name = "BatchSavedList"
            app.excerpt.saveExcerptListEditor(session)
            await app.excerpt.listSaveTask?.value
            await app.excerpt.mutationTask?.value

            let savedList = try #require(try excerptDB.excerptLists().first(where: { $0.name == "BatchSavedList" }))
            #expect(try excerptDB.excerptRelations(listID: savedList.id).map(\.cueID) == [cue1.entryID, cue2.entryID])

            // Create new list from batch Move to ... (.excerpts)
            let savedItems = try excerptDB.excerpts(listID: savedList.id)
            app.excerpt.setActiveListID(savedList.id)
            app.excerpt.reloadTableRows()
            await app.excerpt.tableRowsTask?.value

            app.excerpt.beginCreatingExcerptList(
                pendingTransfer: ExcerptListEditorPendingTransfer(
                    action: .moveToList,
                    target: .excerpts(savedItems)
                )
            )
            let moveSession = try #require(app.excerpt.listEditorSession)
            moveSession.name = "BatchMovedList"
            app.excerpt.saveExcerptListEditor(moveSession)
            await app.excerpt.listSaveTask?.value
            await app.excerpt.mutationTask?.value

            let movedList = try #require(try excerptDB.excerptLists().first(where: { $0.name == "BatchMovedList" }))
            #expect(try excerptDB.excerptRelations(listID: savedList.id).isEmpty)
            #expect(try excerptDB.excerptRelations(listID: movedList.id).map(\.cueID) == [cue1.entryID, cue2.entryID])
        }
    }

    @Test
    func selectionToolbarActionsAndWrappingHeightFollowSpec() {
        let searchActions = SchemaWorkbenchSelectionAction.searchActions(
            exportToAnki: {},
            copyDeepLinks: {},
            copyTable: {},
            saveDestinations: [],
            saveToExcerptList: { _ in },
            createListForSave: {}
        )
        #expect(searchActions.map(\.id) == ["anki", "copy-deep-links", "copy-table", "save-to-excerpt"])
        #expect(searchActions.map(\.keyLabel) == ["A", "D", "T", "S"])
        #expect(searchActions.last?.destinationMenu != nil)

        let excerptActions = SchemaWorkbenchSelectionAction.excerptActions(
            exportToAnki: {},
            copyDeepLinks: {},
            copyTable: {},
            destinations: [],
            moveToExcerptList: { _ in },
            createListForMove: {},
            duplicateToExcerptList: { _ in },
            createListForDuplicate: {},
            removeExcerpts: {}
        )
        #expect(excerptActions.map(\.id) == ["anki", "copy-deep-links", "copy-table", "move-to", "duplicate-to", "remove-excerpt"])
        #expect(excerptActions.map(\.keyLabel) == ["A", "D", "T", "M", "C", "R"])
        #expect(excerptActions.last?.style == .destructive)

        let itemSizes = Array(
            repeating: CGSize(width: 140, height: WorkbenchControlMetrics.redesignHeight),
            count: excerptActions.count
        )
        let wideFlow = WrappingFlowLayout.measure(
            in: 1_400,
            sizes: itemSizes,
            horizontalSpacing: WorkbenchControlMetrics.redesignSpacing4,
            verticalSpacing: SchemaWorkbenchStyle.toolbarRowSpacing
        )
        let narrowFlow = WrappingFlowLayout.measure(
            in: 420,
            sizes: itemSizes,
            horizontalSpacing: WorkbenchControlMetrics.redesignSpacing4,
            verticalSpacing: SchemaWorkbenchStyle.toolbarRowSpacing
        )
        #expect(wideFlow.height == WorkbenchControlMetrics.redesignHeight)
        #expect(narrowFlow.height > wideFlow.height)
    }

    @Test
    func listCoverSummaryAndUnifiedPlaybackResolveSearchFilterSortAndTemporaryFallback() async throws {
        try await withExcerptTestApp { app, database in
            try database.replaceEntries(
                subtitleFile: URL(fileURLWithPath: "/Media/Alpha.srt"),
                videoFile: URL(fileURLWithPath: "/Media/Alpha.mkv"),
                entries: [
                    SubtitleEntry(
                        sequenceNumber: 1,
                        startTimecode: "00:00:01,000",
                        endTimecode: "00:00:02,000",
                        startMilliseconds: 1_000,
                        endMilliseconds: 2_000,
                        text: "alpha short"
                    ),
                ]
            )
            try database.replaceEntries(
                subtitleFile: URL(fileURLWithPath: "/Media/Beta.srt"),
                videoFile: URL(fileURLWithPath: "/Media/Beta.mkv"),
                entries: [
                    SubtitleEntry(
                        sequenceNumber: 1,
                        startTimecode: "00:00:01,000",
                        endTimecode: "00:00:06,000",
                        startMilliseconds: 1_000,
                        endMilliseconds: 6_000,
                        text: "beta target much longer cue"
                    ),
                ]
            )

            let excerptDB = try #require(app.excerpt.database)
            let list = try excerptDB.createExcerptList(name: "StudyList", description: "")
            let cueA = try #require(try SearchDatabase(path: database.path).searchPage("alpha", limit: 10).results.first)
            let cueB = try #require(try SearchDatabase(path: database.path).searchPage("beta", limit: 10).results.first)
            let savedA = try excerptDB.upsertExcerpt(
                cueID: cueA.entryID,
                listID: list.id,
                createdAt: Date(timeIntervalSince1970: 100)
            )
            let savedB = try excerptDB.upsertExcerpt(
                cueID: cueB.entryID,
                listID: list.id,
                createdAt: Date(timeIntervalSince1970: 200)
            )

            // Saving alone never sets target excerpt: defaults to Play #1 / 2
            app.excerpt.setActiveListID(list.id)
            app.excerpt.reloadTableRows()
            await app.excerpt.tableRowsTask?.value
            app.excerpt.reloadListOverview()
            await app.excerpt.listOverviewTask?.value

            var summary = try #require(app.excerpt.activeListSummary)
            #expect(summary.cueCount == 2)
            #expect(summary.list.recentCueID == nil)
            var state = app.excerpt.activeListCoverSummaryState(for: summary)
            #expect(state.actionKind == .play)
            #expect(state.isActionEnabled == true)
            #expect(state.targetExcerpt?.id == savedA.id)
            #expect(state.position == 1)
            #expect(state.totalCount == 2)

            // Record playback of savedB -> Resume #2 / 2
            let playedAt = Date(timeIntervalSince1970: 1_700_000_000)
            try excerptDB.recordRecentExcerptPlayback(
                listID: list.id,
                cueID: cueB.entryID,
                playedAt: playedAt
            )
            app.excerpt.reloadListOverview()
            await app.excerpt.listOverviewTask?.value

            summary = try #require(app.excerpt.activeListSummary)
            state = app.excerpt.activeListCoverSummaryState(for: summary)
            #expect(state.actionKind == .resume)
            #expect(state.targetExcerpt?.id == savedB.id)
            #expect(state.position == 2)
            #expect(state.totalCount == 2)

            // Changing sort order to mostCharacters puts savedB first -> Resume #1 / 2 and scope [cueB, cueA]
            app.settings.setExcerptSortOrder(.mostCharacters, forListID: list.id)
            app.excerpt.updateSortOrder(.mostCharacters)
            summary = try #require(app.excerpt.activeListSummary)
            state = app.excerpt.activeListCoverSummaryState(for: summary)
            #expect(state.actionKind == .resume)
            #expect(state.targetExcerpt?.id == savedB.id)
            #expect(state.position == 1)
            #expect(state.totalCount == 2)
            if case .resolved(let target, let cueID, let cueIDs, let resolvedListID, let ordinal) = app.excerpt.resolveListPlayback(listID: list.id) {
                #expect(target.content == savedB.content)
                #expect(cueID == cueB.entryID)
                #expect(cueIDs == [cueB.entryID, cueA.entryID])
                #expect(resolvedListID == list.id)
                #expect(ordinal == 0)
            } else {
                Issue.record("Expected resolved playback for sorted Resume list")
            }

            // Runtime search excludes savedB while savedA matches -> temporary Play #1 / 1 without clearing DB target
            app.excerpt.updateSearchQuery("alpha")
            summary = try #require(app.excerpt.activeListSummary)
            #expect(summary.cueCount == 2)
            state = app.excerpt.activeListCoverSummaryState(for: summary)
            #expect(state.actionKind == .play)
            #expect(state.isActionEnabled == true)
            #expect(state.targetExcerpt?.id == savedA.id)
            #expect(state.position == 1)
            #expect(state.totalCount == 1)
            #expect(try excerptDB.excerptList(id: list.id)?.recentCueID == cueB.entryID)
            if case .resolved(let target, let cueID, let cueIDs, let resolvedListID, let ordinal) = app.excerpt.resolveListPlayback(listID: list.id) {
                #expect(target.content == savedA.content)
                #expect(cueID == cueA.entryID)
                #expect(cueIDs == [cueA.entryID])
                #expect(resolvedListID == list.id)
                #expect(ordinal == 0)
            } else {
                Issue.record("Expected temporary fallback resolution to savedA")
            }

            // Persisted facet filter excluding target while keeping savedA -> temporary Play #1 / 1 without clearing DB target
            app.excerpt.updateSearchQuery("")
            let targetExcludingFilter = CueFacetFilter(durations: [.oneToUnderThreeSeconds])
            app.settings.setExcerptFacetFilter(targetExcludingFilter, forListID: list.id)
            app.excerpt.updateFacetFilter(targetExcludingFilter)
            summary = try #require(app.excerpt.activeListSummary)
            #expect(summary.cueCount == 2)
            state = app.excerpt.activeListCoverSummaryState(for: summary)
            #expect(state.actionKind == .play)
            #expect(state.isActionEnabled == true)
            #expect(state.targetExcerpt?.id == savedA.id)
            #expect(state.position == 1)
            #expect(state.totalCount == 1)
            #expect(try excerptDB.excerptList(id: list.id)?.recentCueID == cueB.entryID)

            // Persisted facet filter leaving yy = 0 -> Disabled + .noAvailableExcerpts
            let strictFilter = CueFacetFilter(durations: [.fiveSecondsOrMore], characters: [.oneToTen])
            app.settings.setExcerptFacetFilter(strictFilter, forListID: list.id)
            app.excerpt.updateFacetFilter(strictFilter)
            summary = try #require(app.excerpt.activeListSummary)
            #expect(summary.cueCount == 2)
            state = app.excerpt.activeListCoverSummaryState(for: summary)
            #expect(state.actionKind == .play)
            #expect(state.isActionEnabled == false)
            #expect(state.targetExcerpt == nil)
            #expect(state.totalCount == 0)
            if case .noAvailableExcerpts = app.excerpt.resolveListPlayback(listID: list.id) {
                // Expected interception when filtered yy = 0
            } else {
                Issue.record("Expected .noAvailableExcerpts when filtered sequence is empty")
            }

            // Clearing filter restores savedB Resume state automatically
            let emptyFilter = CueFacetFilter()
            app.settings.setExcerptFacetFilter(emptyFilter, forListID: list.id)
            app.excerpt.updateFacetFilter(emptyFilter)
            summary = try #require(app.excerpt.activeListSummary)
            state = app.excerpt.activeListCoverSummaryState(for: summary)
            #expect(state.actionKind == .resume)
            #expect(state.isActionEnabled == true)
            #expect(state.targetExcerpt?.id == savedB.id)
            #expect(state.position == 1)
            #expect(state.totalCount == 2)
        }
    }

    @Test
    func removingTargetExcerptWhileFrozenRevertsCoverSummaryToPlaySynchronouslyAndPreservesPlayedAt() async throws {
        try await withExcerptTestApp { app, database in
            try indexExcerptVideo("Episode1", in: database)
            try indexExcerptVideo("Episode2", in: database)
            let excerptDB = try #require(app.excerpt.database)
            let list = try excerptDB.createExcerptList(name: "FrozenTargetRemove", description: "")
            let cue1 = try #require(try SearchDatabase(path: database.path).searchPage("Episode1", limit: 10).results.first)
            let cue2 = try #require(try SearchDatabase(path: database.path).searchPage("Episode2", limit: 10).results.first)
            let saved1 = try excerptDB.upsertExcerpt(
                cueID: cue1.entryID,
                listID: list.id,
                createdAt: Date(timeIntervalSince1970: 100)
            )
            let saved2 = try excerptDB.upsertExcerpt(
                cueID: cue2.entryID,
                listID: list.id,
                createdAt: Date(timeIntervalSince1970: 200)
            )
            let playedAt = Date(timeIntervalSince1970: 1_700_000_000)
            let expectedPlayedAt = ISO8601DateFormatter().string(from: playedAt)
            try excerptDB.recordRecentExcerptPlayback(
                listID: list.id,
                cueID: cue2.entryID,
                playedAt: playedAt
            )

            app.excerpt.setActiveListID(list.id)
            app.excerpt.reloadTableRows()
            await app.excerpt.tableRowsTask?.value
            app.excerpt.reloadListOverview()
            await app.excerpt.listOverviewTask?.value

            app.excerpt.prepareForIndexedContentMutation(under: [URL(fileURLWithPath: "/Media")])
            app.excerpt.markReloadNeededAfterIndexedContentMutation()

            let displayedTarget = try #require(app.excerpt.tableRowStore.snapshot.excerpt(entryID: Int(saved2.id)))
            #expect(app.excerpt.removeExcerpt(displayedTarget, reloadPresentation: false))

            let summaryImmediately = try #require(app.excerpt.activeListSummary)
            #expect(summaryImmediately.list.recentCueID == nil)
            #expect(summaryImmediately.list.recentPlayedAt == expectedPlayedAt)
            #expect(summaryImmediately.cueCount == 1)
            let stateImmediately = app.excerpt.activeListCoverSummaryState(for: summaryImmediately)
            #expect(stateImmediately.actionKind == .play)
            #expect(stateImmediately.isActionEnabled == true)
            #expect(stateImmediately.targetExcerpt?.id == saved1.id)
            #expect(stateImmediately.position == 1)
            #expect(stateImmediately.totalCount == 1)

            await app.excerpt.mutationTask?.value
            let persisted = try #require(try excerptDB.excerptList(id: list.id))
            #expect(persisted.recentCueID == nil)
            #expect(persisted.recentPlayedAt == expectedPlayedAt)
        }
    }

    @Test
    func savingToSourceListDuringExcerptPlaybackKeepsQueueSnapshotFrozenRefreshesTableAfterCommitAndUpdatesOnReopen() async throws {
        try await withExcerptTestApp { app, database in
            app.playback.ensurePlayerInitialized()
            for name in ["Episode1", "Episode2", "Episode3"] {
                try indexExcerptVideo(name, in: database)
            }
            let excerptDB = try #require(app.excerpt.database)
            let list = try excerptDB.createExcerptList(name: "QueueSnapshotList", description: "")
            let searchDB = try SearchDatabase(path: database.path)
            let cue1 = try #require(try searchDB.searchPage("Episode1", limit: 10).results.first)
            let cue2 = try #require(try searchDB.searchPage("Episode2", limit: 10).results.first)
            let cue3 = try #require(try searchDB.searchPage("Episode3", limit: 10).results.first)
            _ = try excerptDB.upsertExcerpt(
                cueID: cue1.entryID,
                listID: list.id,
                createdAt: Date(timeIntervalSince1970: 100)
            )
            _ = try excerptDB.upsertExcerpt(
                cueID: cue2.entryID,
                listID: list.id,
                createdAt: Date(timeIntervalSince1970: 200)
            )

            app.excerpt.reloadListOverview()
            await app.excerpt.listOverviewTask?.value
            app.openExcerptList(id: list.id)
            await app.excerpt.tableRowsTask?.value
            #expect(app.excerpt.tableRowStore.snapshot.totalRowCount == 2)

            let initialSummary = try #require(app.excerpt.activeListSummary)
            app.openExcerptListPlayback(initialSummary)
            let initialSource = try #require(app.playback.playlistSource)
            #expect(initialSource.boundary.totalCount == 2)
            #expect(initialSource.activeExcerptCueIDs == [cue1.entryID, cue2.entryID])
            #expect(app.canOpenPreviousExcerpt == false)
            #expect(app.canOpenNextExcerpt == true)

            // Save cue3 to the same list while playing. Even if table reloads before mutationTask finishes,
            // mutationTask completion invalidates the list snapshot and advances tableDataRevision again.
            #expect(app.excerpt.saveExcerpt(
                cueID: cue3.entryID,
                toListID: list.id,
                listName: list.name,
                report: .playbackFeedback
            ))
            let revisionBeforeCommit = app.excerpt.tableDataRevision
            await app.excerpt.mutationTask?.value
            #expect(app.excerpt.tableDataRevision > revisionBeforeCommit)
            #expect(app.excerpt.tableRowsNeedReload == true)

            // Secondary table reload pulls all 3 cues and updates Cover Summary denominator,
            // without mutating the active 2-cue playback queue.
            app.excerpt.reloadTableRows()
            await app.excerpt.tableRowsTask?.value
            #expect(app.excerpt.tableRowStore.snapshot.totalRowCount == 3)
            let updatedSummary = try #require(app.excerpt.activeListSummary)
            let summaryState = app.excerpt.activeListCoverSummaryState(for: updatedSummary)
            #expect(summaryState.totalCount == 3)

            #expect(app.playback.playlistSource === initialSource)
            #expect(initialSource.boundary.totalCount == 2)
            app.openNextExcerpt()
            #expect(app.excerpt.selectedPlaybackCueID == cue2.entryID)
            #expect(app.canOpenNextExcerpt == false)
            app.excerpt.recordRecentExcerptPlayback(listID: list.id, cueID: cue2.entryID)
            #expect(app.excerpt.recentListSummaries.first?.list.recentCueID == cue2.entryID)

            // Re-selecting the list in Command Panel -> Recent Excerpt Lists replaces the queue with all 3 cues.
            app.playback.presentCommandPanel(
                PlaybackCommandPanelPresentation(
                    page: .recentExcerpts,
                    query: "",
                    selectedOrdinal: 0,
                    resumesPlaybackOnDismiss: false
                )
            )
            #expect(app.openPlaybackCommandPanelRecentExcerpt(at: 0))
            let replacedSource = try #require(app.playback.playlistSource)
            #expect(replacedSource !== initialSource)
            #expect(replacedSource.boundary.totalCount == 3)
            #expect(replacedSource.activeExcerptCueIDs == [cue1.entryID, cue2.entryID, cue3.entryID])
            #expect(app.excerpt.selectedPlaybackCueID == cue2.entryID)
            #expect(app.canOpenPreviousExcerpt == true)
            #expect(app.canOpenNextExcerpt == true)
        }
    }

    @Test
    func deletingSourceExcerptListPreservesActivePlaybackQueueCueContentAndActionsWithoutWritingBackProgress() async throws {
        try await withExcerptTestApp { app, database in
            app.playback.ensurePlayerInitialized()
            for name in ["Episode1", "Episode2", "Episode3"] {
                try indexExcerptVideo(name, in: database)
            }
            let excerptDB = try #require(app.excerpt.database)
            let sourceList = try excerptDB.createExcerptList(name: "ToBeDeleted", description: "")
            let backupList = try excerptDB.createExcerptList(name: "BackupTarget", description: "")
            let searchDB = try SearchDatabase(path: database.path)
            let cue1 = try #require(try searchDB.searchPage("Episode1", limit: 10).results.first)
            let cue2 = try #require(try searchDB.searchPage("Episode2", limit: 10).results.first)
            let cue3 = try #require(try searchDB.searchPage("Episode3", limit: 10).results.first)
            for (offset, cue) in [cue1, cue2, cue3].enumerated() {
                _ = try excerptDB.upsertExcerpt(
                    cueID: cue.entryID,
                    listID: sourceList.id,
                    createdAt: Date(timeIntervalSince1970: Double(100 + offset * 10))
                )
            }

            app.navigateWorkbench(to: .excerpt)
            app.excerpt.reloadListOverview()
            await app.excerpt.listOverviewTask?.value
            app.openExcerptList(id: sourceList.id)
            await app.excerpt.tableRowsTask?.value
            #expect(app.workbenchLayout.currentRoute == .excerptList(id: sourceList.id))

            let summary = try #require(app.excerpt.activeListSummary)
            app.openExcerptListPlayback(summary)
            #expect(app.isPlaybackPageVisible)
            let queueCueIDs = [cue1.entryID, cue2.entryID, cue3.entryID]
            #expect(app.playback.playlistSource?.activeExcerptCueIDs == queueCueIDs)

            // Delete the source Excerpt List while playing (as in Command Panel -> Recent Excerpt Lists).
            app.workbenchLayout.route.heldWorkbenchRoute = .excerptList(id: sourceList.id)
            #expect(app.deleteExcerptList(id: sourceList.id))
            await app.excerpt.listSaveTask?.value
            #expect(try excerptDB.excerptList(id: sourceList.id) == nil)
            #expect(app.workbenchLayout.currentRoute == .excerptList(id: sourceList.id))
            #expect(!app.workbenchLayout.route.isHeld(.excerptList(id: sourceList.id)))
            #expect(app.excerpt.isExcerptListMissing(sourceList.id))

            // Search reclamation must retain all active Excerpt queue cues in CueContentStore.
            app.search.reclaimUnusedCueContent()
            #expect(app.externalRetainedCueIDsForSearchReclamation().isSuperset(of: queueCueIDs))
            for cueID in queueCueIDs {
                #expect(app.cueContent.content(for: cueID) != nil)
            }

            // Playlist window still exposes all 3 cues with full action contexts (save to another list, copy, play).
            let source = try #require(app.playback.playlistSource)
            let window = try #require(source.makeSessionWindowStore(
                initialPosition: app.playback.playlistPosition
            ))
            #expect(window.snapshot.totalCount == 3)
            let thirdItem = try #require(window.item(at: 2))
            #expect(thirdItem.cueID == cue3.entryID)
            #expect(thirdItem.actionContext?.cue.id == cue3.entryID)
            #expect(app.excerpt.saveExcerpt(
                cueID: try #require(thirdItem.cueID),
                toListID: backupList.id,
                listName: backupList.name,
                report: .playbackFeedback
            ))
            await app.excerpt.mutationTask?.value
            #expect(try excerptDB.excerpt(cueID: cue3.entryID, listID: backupList.id) != nil)

            // Previous / Next navigation works over the snapshot and skips progress write-back for the deleted list.
            app.openNextExcerpt()
            #expect(app.excerpt.selectedPlaybackCueID == cue2.entryID)
            app.openNextExcerpt()
            #expect(app.excerpt.selectedPlaybackCueID == cue3.entryID)
            app.openPreviousExcerpt()
            #expect(app.excerpt.selectedPlaybackCueID == cue2.entryID)
            app.excerpt.recordRecentExcerptPlayback(listID: sourceList.id, cueID: cue2.entryID)
            #expect(try excerptDB.excerptList(id: sourceList.id) == nil)
            #expect(!app.excerpt.recentListSummaries.contains(where: { $0.id == sourceList.id }))

            // Exiting Playback reveals the invalid Excerpt List page; topbar Back returns to Excerpt overview.
            app.stopPlayback()
            #expect(!app.isPlaybackPageVisible)
            #expect(app.workbenchLayout.currentRoute == .excerptList(id: sourceList.id))
            #expect(app.isWorkbenchSurfaceReadyForPresentation(.excerptList(id: sourceList.id)))
            app.goBackInWorkbench()
            #expect(app.workbenchLayout.currentRoute == .excerpt)
        }
    }
}

// MARK: - Test Fixture

private func indexExcerptVideo(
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

@MainActor
private func withExcerptTestApp(
    _ body: @MainActor (AppCoordinator, IndexingDatabase) async throws -> Void
) async throws {
    let suiteName = "CueSeekerExcerptTestApp-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let databaseURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerExcerptTestApp-\(UUID().uuidString)")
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
