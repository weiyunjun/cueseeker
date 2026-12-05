import AppKit
import Foundation
import Testing
@testable import CueSeekerCore
@testable import CueSeekerApp

@MainActor
@Test
func removeExcerptDoesNotHydrateLegacyPresentationWhenTableOnly() async throws {
    let suiteName = "CueSeekerExcerptPresentationTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let fixtureRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerExcerptPresentationTests-\(UUID().uuidString)", isDirectory: true)
    let databaseURL = fixtureRoot
        .appendingPathComponent("CueSeekerExcerptPresentationTests.sqlite")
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
    let excerptDatabase = try #require(app.excerpt.database)
    let first = try makeExcerpt(
        in: database,
        id: 1,
        content: "first saved cue"
    )
    _ = try makeExcerpt(
        in: database,
        id: 2,
        content: "second saved cue"
    )

    #expect(try excerptDatabase.excerpts().count == 2)
    #expect(app.excerpt.residentRelations.isEmpty)

    #expect(app.excerpt.removeExcerpt(first, reloadPresentation: true))
    try await waitForExcerptTasksToFinish(app)

    #expect(try excerptDatabase.excerpts().count == 1)
    #expect(app.excerpt.residentRelations.isEmpty)
    #expect(!app.excerpt.tableHasLoadedInitialPage)
}

@MainActor
@Test
func excerptOverviewAndTableLoadingFollowTheSelectedList() async throws {
    let suiteName = "CueSeekerExcerptListRoutingTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let fixtureRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent(
            "CueSeekerExcerptListRoutingTests-\(UUID().uuidString)",
            isDirectory: true
        )
    let databaseURL = fixtureRoot.appendingPathComponent("CueSeeker.sqlite")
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
    let indexingDatabase = try #require(app.indexingDatabase)
    let excerptDatabase = try #require(app.excerpt.database)
    let defaultList = try excerptDatabase.createExcerptList(
        name: "Default",
        createdAt: Date(timeIntervalSince1970: 100)
    )
    let secondList = try excerptDatabase.createExcerptList(
        name: "Second",
        createdAt: Date(timeIntervalSince1970: 200)
    )
    let defaultItem = try makeExcerpt(
        in: indexingDatabase,
        id: 10,
        content: "Default list cue",
        listID: defaultList.id
    )
    let secondItem = try makeExcerpt(
        in: indexingDatabase,
        id: 20,
        content: "Second list cue",
        listID: secondList.id
    )
    let secondCueID = try #require(try excerptDatabase.cueID(forExcerptID: secondItem.id))
    try excerptDatabase.recordRecentExcerptPlayback(
        listID: secondList.id,
        cueID: secondCueID,
        playedAt: Date(timeIntervalSince1970: 300)
    )

    app.excerpt.reloadListOverview()
    try await waitForExcerptTasksToFinish(app)
    #expect(app.excerpt.listOverview.lists.map(\.id) == [defaultList.id, secondList.id])
    #expect(app.excerpt.listOverview.lists.map(\.cueCount) == [1, 1])
    #expect(app.excerpt.listOverview.uniqueCueCount == 2)
    #expect(app.excerpt.recentListSummaries.map(\.id) == [secondList.id, defaultList.id])
    #expect(app.excerpt.recentListSummaries.first?.resumeExcerpt?.id == secondItem.id)
    #expect(app.excerpt.recentListSummaries.last?.resumeExcerpt == nil)

    app.openExcerptList(id: defaultList.id)
    try await waitForExcerptTasksToFinish(app)
    #expect(app.workbenchLayout.selectedExcerptListID == defaultList.id)
    #expect(app.excerpt.activeListID == defaultList.id)
    #expect(app.excerpt.residentRelations.map(\.id) == [defaultItem.id])

    app.showExcerptListOverview()
    #expect(app.workbenchLayout.selectedExcerptListID == nil)
    #expect(app.excerpt.activeListID == defaultList.id)
    #expect(app.excerpt.residentRelations.map(\.id) == [defaultItem.id])
    #expect(app.excerpt.listOverviewTask == nil)

    app.openExcerptList(id: secondList.id)
    try await waitForExcerptTasksToFinish(app)
    #expect(app.workbenchLayout.selectedExcerptListID == secondList.id)
    #expect(app.excerpt.activeListID == secondList.id)
    #expect(app.excerpt.activeListSummary?.list.id == secondList.id)
    #expect(app.excerpt.activeListSummary?.list.name == secondList.name)
    #expect(app.excerpt.activeListSummary?.cueCount == 1)
    #expect(app.excerpt.activeListSummary?.resumeExcerpt?.id == secondItem.id)
    #expect(app.excerpt.activeListHasPlayableContent)
    #expect(app.excerpt.residentRelations.map(\.id) == [secondItem.id])

    app.showExcerptListOverview()
    try await waitForExcerptTasksToFinish(app)
    #expect(app.workbenchLayout.selectedExcerptListID == nil)
    #expect(app.excerpt.activeListID == secondList.id)

    let emptyList = try excerptDatabase.createExcerptList(
        name: "Empty",
        createdAt: Date(timeIntervalSince1970: 400)
    )
    app.excerpt.reloadListOverview()
    try await waitForExcerptTasksToFinish(app)
    #expect(app.excerpt.recentListSummaries.map(\.id) == [secondList.id, defaultList.id, emptyList.id])
    #expect(app.excerpt.recentListSummaries.last?.cueCount == 0)
    #expect(app.excerpt.recentListSummaries.last?.list.recentPlayedAt == nil)
    app.openExcerptList(id: emptyList.id)
    try await waitForExcerptTasksToFinish(app)
    #expect(app.excerpt.activeListSummary?.cueCount == 0)
    #expect(app.excerpt.activeListSummary?.resumeExcerpt == nil)
    #expect(!app.excerpt.activeListHasPlayableContent)
}

@MainActor
@Test
func recentExcerptPlaybackRefreshesCommandPanelBeforeKeyboardNavigation() async throws {
    let suiteName = "CueSeekerRecentExcerptCommandPanelTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let fixtureRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent(
            "CueSeekerRecentExcerptCommandPanelTests-\(UUID().uuidString)",
            isDirectory: true
        )
    let databaseURL = fixtureRoot.appendingPathComponent("CueSeeker.sqlite")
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
    let indexingDatabase = try #require(app.indexingDatabase)
    let excerptDatabase = try #require(app.excerpt.database)
    let firstList = try excerptDatabase.createExcerptList(
        name: "Default",
        createdAt: Date(timeIntervalSince1970: 100)
    )
    let secondList = try excerptDatabase.createExcerptList(
        name: "Second",
        createdAt: Date(timeIntervalSince1970: 200)
    )
    let firstItem = try makeExcerpt(
        in: indexingDatabase,
        id: 40,
        content: "First list cue",
        listID: firstList.id
    )
    let secondItem = try makeExcerpt(
        in: indexingDatabase,
        id: 41,
        content: "Second list cue",
        listID: secondList.id
    )

    let firstCueID = try #require(try excerptDatabase.cueID(forExcerptID: firstItem.id))
    let secondCueID = try #require(try excerptDatabase.cueID(forExcerptID: secondItem.id))

    app.excerpt.recordRecentExcerptPlayback(listID: firstList.id, cueID: firstCueID)
    #expect(app.excerpt.recentListSummaries.map(\.id) == [firstList.id])

    app.excerpt.recordRecentExcerptPlayback(listID: secondList.id, cueID: secondCueID)
    #expect(app.excerpt.recentListSummaries.map(\.id) == [secondList.id, firstList.id])
    #expect(app.excerpt.recentListSummaries.first?.resumeExcerpt?.id == secondItem.id)

    app.excerpt.selectedExcerpt = secondItem
    app.playback.isPlaybackSurfaceExpanded = true
    #expect(app.presentPlaybackCommandPanel())
    #expect(app.presentPlaybackCommandPanelPage(.recentExcerpts))
    #expect(app.playback.commandPanelPresentation?.selectedOrdinal == 0)
    #expect(app.playback.movePlaybackCommandPanelSelection(1))
    #expect(app.playback.commandPanelPresentation?.selectedOrdinal == 1)

    app.excerpt.listOverviewTask?.cancel()
    await app.excerpt.listOverviewTask?.value
}

@MainActor
@Test
func excerptTransfersRefreshPresentationAndPublishRegisteredToasts() async throws {
    let suiteName = "CueSeekerExcerptTransferPresentationTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let fixtureRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent(
            "CueSeekerExcerptTransferPresentationTests-\(UUID().uuidString)",
            isDirectory: true
        )
    let databaseURL = fixtureRoot.appendingPathComponent("CueSeeker.sqlite")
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
    let indexingDatabase = try #require(app.indexingDatabase)
    let excerptDatabase = try #require(app.excerpt.database)
    let defaultList = try excerptDatabase.createExcerptList(
        name: "Default",
        createdAt: Date(timeIntervalSince1970: 100)
    )
    let destination = try excerptDatabase.createExcerptList(
        name: "Destination",
        createdAt: Date(timeIntervalSince1970: 200)
    )
    let movedSource = try makeExcerpt(
        in: indexingDatabase,
        id: 30,
        content: "Move this cue",
        listID: defaultList.id
    )
    let duplicatedSource = try makeExcerpt(
        in: indexingDatabase,
        id: 31,
        content: "Duplicate this cue",
        listID: defaultList.id
    )
    app.excerpt.reloadListOverview()
    try await waitForExcerptTasksToFinish(app)
    app.openExcerptList(id: defaultList.id)
    try await waitForExcerptTasksToFinish(app)
    #expect(app.excerpt.tableHasLoadedInitialPage)
    #expect(app.excerpt.tableRowStore.snapshot.totalRowCount == 2)

    #expect(app.excerpt.moveExcerpt(
        movedSource,
        toListID: destination.id,
        listName: destination.name
    ))
    try await waitForExcerptTasksToFinish(app)
    #expect(try excerptDatabase.excerptRelation(id: movedSource.id) == nil)
    #expect(app.toast.visibleItems.last?.request == ExcerptToastRequest.moveSucceeded(
        listName: destination.name
    ))
    #expect(app.excerpt.tableHasLoadedInitialPage)
    #expect(app.excerpt.tableRowStore.snapshot.totalRowCount == 1)
    #expect(app.excerpt.listOverview.lists.first {
        $0.id == ExcerptListIdentity.defaultListID
    }?.cueCount == 1)
    #expect(app.excerpt.listOverview.lists.first {
        $0.id == destination.id
    }?.cueCount == 1)

    #expect(app.excerpt.duplicateExcerpt(
        duplicatedSource,
        toListID: destination.id,
        listName: destination.name
    ))
    try await waitForExcerptTasksToFinish(app)
    #expect(try excerptDatabase.excerptRelation(id: duplicatedSource.id) != nil)
    #expect(app.toast.visibleItems.last?.request == ExcerptToastRequest.duplicateSucceeded(
        listName: destination.name
    ))
    #expect(app.excerpt.tableRowStore.snapshot.totalRowCount == 1)
    #expect(app.excerpt.listOverview.lists.first {
        $0.id == destination.id
    }?.cueCount == 2)

    #expect(!app.excerpt.duplicateExcerpt(
        duplicatedSource,
        toListID: destination.id,
        listName: destination.name
    ))
    try await waitForExcerptTasksToFinish(app)
    #expect(
        app.toast.visibleItems.last?.request
            == ExcerptToastRequest.destinationAlreadyContainsCue(
                listName: destination.name
            )
    )

    _ = try excerptDatabase.deleteExcerptList(id: destination.id)
    // The list is gone, so the only name left is the one the menu displayed.
    #expect(!app.excerpt.moveExcerpt(
        duplicatedSource,
        toListID: destination.id,
        listName: destination.name
    ))
    #expect(
        app.toast.visibleItems.last?.request
            == ExcerptToastRequest.destinationUnavailable(
                listName: destination.name
            )
    )
    try await waitForExcerptTasksToFinish(app)
}

@MainActor
@Test
func excerptTableRowsAndOverviewLoadDuringIndexing() async throws {
    let suiteName = "CueSeekerExcerptIndexingTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let fixtureRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerExcerptIndexingTests-\(UUID().uuidString)", isDirectory: true)
    let databaseURL = fixtureRoot.appendingPathComponent("CueSeeker.sqlite")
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
    let indexingDatabase = try #require(app.indexingDatabase)
    let excerptDatabase = try #require(app.excerpt.database)
    let defaultList = try excerptDatabase.createExcerptList(name: "Default")
    let item = try makeExcerpt(
        in: indexingDatabase,
        id: 42,
        content: "Persisted excerpt during indexing",
        listID: defaultList.id
    )

    // Simulate indexing is in progress
    let indexingFolder = URL(fileURLWithPath: "/Media/ActiveFolder")
    app.indexing.indexingStatus = .indexing(indexingFolder)
    #expect(app.indexing.indexingStatus.isIndexing)

    // Verify overview loads during indexing
    app.excerpt.reloadListOverview()
    try await waitForExcerptTasksToFinish(app)
    #expect(app.excerpt.hasLoadedListOverview)
    #expect(app.excerpt.listOverview.lists.map(\.id) == [defaultList.id])

    // Verify excerpt table rows load during indexing
    app.openExcerptList(id: defaultList.id)
    try await waitForExcerptTasksToFinish(app)
    #expect(app.excerpt.tableHasLoadedInitialPage)
    #expect(app.excerpt.residentRelations.map(\.id) == [item.id])
    #expect(app.excerpt.tableRowStore.snapshot.totalRowCount == 1)
}

@MainActor
@Test
func openExcerptListTriggersPerformanceTrackingAndCompletesOnVisibleRows() async throws {
    let suiteName = "CueSeekerExcerptPerformanceIntegrationTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let fixtureRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent(
            "CueSeekerExcerptPerformanceIntegrationTests-\(UUID().uuidString)",
            isDirectory: true
        )
    let databaseURL = fixtureRoot.appendingPathComponent("CueSeeker.sqlite")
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
    let indexingDatabase = try #require(app.indexingDatabase)
    let excerptDatabase = try #require(app.excerpt.database)
    try SQLiteDatabase(path: databaseURL).execute(
        """
        INSERT INTO excerpt_lists(id, name, normalized_name, description, created_at)
        VALUES (8900, '__perf_seed__', '__perf_seed__', '', '2026-01-01T00:00:00Z');
        """
    )
    let list = try excerptDatabase.createExcerptList(
        name: "Tracked List",
        createdAt: Date()
    )
    try excerptDatabase.deleteExcerptList(id: 8900)
    _ = try makeExcerpt(
        in: indexingDatabase,
        id: 101,
        content: "Tracked cue item",
        listID: list.id
    )

    app.openExcerptList(id: list.id)
    try await waitForExcerptTasksToFinish(app)

    #expect(app.excerpt.residentRelations.count == 1)
}

@MainActor
@Test
func excerptListsKeepIndependentSearchFilterAndSortStateAndUseEarliestDateAddedTieBreaker() async throws {
    let suiteName = "CueSeekerExcerptSortingAndPerListStateTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let fixtureRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent(suiteName, isDirectory: true)
    let databaseURL = fixtureRoot.appendingPathComponent("CueSeeker.sqlite")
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
    let indexingDatabase = try #require(app.indexingDatabase)
    let excerptDatabase = try #require(app.excerpt.database)
    for index in 1...5 {
        _ = try excerptDatabase.createExcerptList(
            name: "Placeholder \(index)",
            createdAt: Date(timeIntervalSince1970: Double(index))
        )
    }
    let firstList = try excerptDatabase.createExcerptList(
        name: "First Isolated List",
        createdAt: Date(timeIntervalSince1970: 400)
    )
    let secondList = try excerptDatabase.createExcerptList(
        name: "Second Isolated List",
        createdAt: Date(timeIntervalSince1970: 500)
    )

    let itemA = try makeExcerpt(
        in: indexingDatabase,
        id: 201,
        content: "alpha ab", // width 8, earliest
        listID: firstList.id,
        createdAt: Date(timeIntervalSince1970: 100)
    )
    let itemB = try makeExcerpt(
        in: indexingDatabase,
        id: 202,
        content: "alpha longest text", // width 18, middle
        listID: firstList.id,
        createdAt: Date(timeIntervalSince1970: 200)
    )
    let itemC = try makeExcerpt(
        in: indexingDatabase,
        id: 203,
        content: "alpha xy", // width 8 (tie with itemA), latest
        listID: firstList.id,
        createdAt: Date(timeIntervalSince1970: 300)
    )
    let secondItem1 = try makeExcerpt(
        in: indexingDatabase,
        id: 204,
        content: "beta short",
        listID: secondList.id,
        createdAt: Date(timeIntervalSince1970: 150)
    )
    let secondItem2 = try makeExcerpt(
        in: indexingDatabase,
        id: 205,
        content: "beta much longer line",
        listID: secondList.id,
        createdAt: Date(timeIntervalSince1970: 250)
    )

    app.openExcerptList(id: firstList.id)
    try await waitForExcerptTasksToFinish(app)

    // Default sort order is Earliest Date Added (created_at ASC, id ASC).
    #expect(app.excerpt.tableSortOrder == .earliestDateAdded)
    #expect(app.excerpt.tableResultExcerptIDs == [itemA.id, itemB.id, itemC.id])

    // Latest Date Added sorts by created_at DESC, id DESC (strict reverse of Earliest Date Added).
    app.excerpt.updateSortOrder(.latestDateAdded)
    #expect(app.excerpt.tableResultExcerptIDs == [itemC.id, itemB.id, itemA.id])

    // Same-timestamp batch-saved items keep insertion order in Earliest Date Added and reverse in Latest Date Added.
    let sameTimestamp = Date(timeIntervalSince1970: 500)
    let batchItem1 = try makeExcerpt(
        in: indexingDatabase,
        id: 206,
        content: "batch first",
        listID: secondList.id,
        createdAt: sameTimestamp
    )
    let batchItem2 = try makeExcerpt(
        in: indexingDatabase,
        id: 207,
        content: "batch second",
        listID: secondList.id,
        createdAt: sameTimestamp
    )
    let batchItem3 = try makeExcerpt(
        in: indexingDatabase,
        id: 208,
        content: "batch third",
        listID: secondList.id,
        createdAt: sameTimestamp
    )
    app.openExcerptList(id: secondList.id)
    try await waitForExcerptTasksToFinish(app)
    #expect(app.excerpt.tableSortOrder == .earliestDateAdded)
    #expect(app.excerpt.tableResultExcerptIDs == [
        secondItem1.id,
        secondItem2.id,
        batchItem1.id,
        batchItem2.id,
        batchItem3.id
    ])
    app.excerpt.updateSortOrder(.latestDateAdded)
    #expect(app.excerpt.tableResultExcerptIDs == [
        batchItem3.id,
        batchItem2.id,
        batchItem1.id,
        secondItem2.id,
        secondItem1.id
    ])
    app.excerpt.updateSortOrder(.earliestDateAdded)

    // Switch back to First List to continue verifying Most/Fewest Characters.
    app.openExcerptList(id: firstList.id)
    try await waitForExcerptTasksToFinish(app)

    // Most Characters sorts by characterWidth DESC and breaks ties by Earliest Date Added (itemA before itemC).
    app.excerpt.updateSortOrder(.mostCharacters)
    #expect(app.excerpt.tableResultExcerptIDs == [itemB.id, itemA.id, itemC.id])

    // Fewest Characters sorts by characterWidth ASC and breaks ties by Earliest Date Added (itemA before itemC).
    app.excerpt.updateSortOrder(.fewestCharacters)
    #expect(app.excerpt.tableResultExcerptIDs == [itemA.id, itemC.id, itemB.id])

    // Set search query and filter on First List.
    app.excerpt.updateSearchQuery("alpha")
    app.excerpt.updateFacetFilter(CueFacetFilter(characters: [.oneToTen]))
    #expect(app.excerpt.tableSearchDraft == "alpha")
    #expect(app.excerpt.tableResultExcerptIDs == [itemA.id, itemC.id])

    // Switch to Second List: search query, filter, and sort order are independent.
    app.openExcerptList(id: secondList.id)
    try await waitForExcerptTasksToFinish(app)
    #expect(app.excerpt.tableSearchDraft == "")
    #expect(app.excerpt.tableFacetFilter == CueFacetFilter())
    #expect(app.excerpt.tableSortOrder == .earliestDateAdded)
    #expect(app.excerpt.tableResultExcerptIDs == [
        secondItem1.id,
        secondItem2.id,
        batchItem1.id,
        batchItem2.id,
        batchItem3.id
    ])

    app.excerpt.updateSearchQuery("longer")
    app.excerpt.updateSortOrder(.mostCharacters)
    #expect(app.excerpt.tableSearchDraft == "longer")
    #expect(app.excerpt.tableResultExcerptIDs == [secondItem2.id])

    // Switch back to First List: its session search draft, filter, and sort order are preserved.
    app.openExcerptList(id: firstList.id)
    try await waitForExcerptTasksToFinish(app)
    #expect(app.excerpt.tableSearchDraft == "alpha")
    #expect(app.excerpt.tableFacetFilter == CueFacetFilter(characters: [.oneToTen]))
    #expect(app.excerpt.tableSortOrder == .fewestCharacters)
    #expect(app.excerpt.tableResultExcerptIDs == [itemA.id, itemC.id])

    // Simulate app restart: filter and sort order are persisted per list, while search query resets to empty.
    let restartedApp = AppCoordinator(userDefaults: userDefaults, databaseURL: databaseURL)
    restartedApp.openExcerptList(id: firstList.id)
    try await waitForExcerptTasksToFinish(restartedApp)
    #expect(restartedApp.excerpt.tableSearchDraft == "")
    #expect(restartedApp.excerpt.tableFacetFilter == CueFacetFilter(characters: [.oneToTen]))
    #expect(restartedApp.excerpt.tableSortOrder == .fewestCharacters)

    restartedApp.openExcerptList(id: secondList.id)
    try await waitForExcerptTasksToFinish(restartedApp)
    #expect(restartedApp.excerpt.tableSearchDraft == "")
    #expect(restartedApp.excerpt.tableFacetFilter == CueFacetFilter())
    #expect(restartedApp.excerpt.tableSortOrder == .mostCharacters)
}

@MainActor
@Test
func precomputedExcerptSortOrdersStayAccurateOverThousandPlusItemsWithFilteringSearchingAndRemovals() async throws {
    let suiteName = "CueSeekerExcerptPrecomputedSortTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let fixtureRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent(suiteName, isDirectory: true)
    let databaseURL = fixtureRoot.appendingPathComponent("CueSeeker.sqlite")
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
    let indexingDatabase = try #require(app.indexingDatabase)
    let excerptDatabase = try #require(app.excerpt.database)
    let list = try excerptDatabase.createExcerptList(
        name: "Large Precomputed Sort List",
        createdAt: Date(timeIntervalSince1970: 100)
    )

    let totalCount = 1_200
    let entries = (0..<totalCount).map { index in
        let text: String
        switch index % 6 {
        case 0:
            text = "k \(index % 10)"
        case 1:
            text = "needle a"
        case 2:
            text = "other b"
        case 3:
            text = "needle medium line"
        case 4:
            text = "needle xy"
        default:
            text = "needle \(String(repeating: "z", count: 15))"
        }
        let start = (index + 1) * 1_000
        return SubtitleEntry(
            sequenceNumber: index + 1,
            startTimecode: "00:00:01,000",
            endTimecode: "00:00:02,000",
            startMilliseconds: start,
            endMilliseconds: start + 800,
            text: text
        )
    }
    try indexingDatabase.replaceEntries(
        subtitleFile: URL(fileURLWithPath: "/Media/LargePrecomputedSort.srt"),
        videoFile: URL(fileURLWithPath: "/Media/LargePrecomputedSort.mkv"),
        entries: entries
    )

    var cueIDs: [Int64] = []
    cueIDs.reserveCapacity(totalCount)
    let statement = try SQLiteDatabase(path: databaseURL).prepare(
        "SELECT id FROM subtitle_cue_lines ORDER BY event_index ASC;"
    )
    while try statement.step() {
        cueIDs.append(statement.int64Column(0))
    }
    #expect(cueIDs.count == totalCount)

    let batchSize = totalCount / 3
    for batch in 0..<3 {
        let start = batch * batchSize
        let end = batch == 2 ? totalCount : start + batchSize
        _ = try excerptDatabase.upsertExcerpts(
            cueIDs: Array(cueIDs[start..<end]),
            listID: list.id,
            createdAt: Date(timeIntervalSince1970: Double(1_000 + batch * 100))
        )
    }

    app.openExcerptList(id: list.id)
    try await waitForExcerptTasksToFinish(app)

    let earliestRelations = app.excerpt.residentRelations
    #expect(earliestRelations.count == totalCount)
    let earliestIDs = earliestRelations.map(\.id)
    let latestIDs = Array(earliestIDs.reversed())
    let widthByID = app.excerpt.residentExcerptsByID.mapValues(\.characterWidth)
    let earliestOrdinalByID = Dictionary(
        uniqueKeysWithValues: earliestIDs.enumerated().map { ($1, $0) }
    )
    let mostIDs = earliestIDs.sorted { lhs, rhs in
        let lhsWidth = widthByID[lhs] ?? 0
        let rhsWidth = widthByID[rhs] ?? 0
        if lhsWidth != rhsWidth {
            return lhsWidth > rhsWidth
        }
        return (earliestOrdinalByID[lhs] ?? 0) < (earliestOrdinalByID[rhs] ?? 0)
    }
    let fewestIDs = earliestIDs.sorted { lhs, rhs in
        let lhsWidth = widthByID[lhs] ?? 0
        let rhsWidth = widthByID[rhs] ?? 0
        if lhsWidth != rhsWidth {
            return lhsWidth < rhsWidth
        }
        return (earliestOrdinalByID[lhs] ?? 0) < (earliestOrdinalByID[rhs] ?? 0)
    }

    let expectedByOrder: [(ExcerptSortOrder, [Int64])] = [
        (.earliestDateAdded, earliestIDs),
        (.latestDateAdded, latestIDs),
        (.mostCharacters, mostIDs),
        (.fewestCharacters, fewestIDs),
    ]
    for (order, expectedIDs) in expectedByOrder {
        app.excerpt.updateSortOrder(order)
        #expect(app.excerpt.tableResultExcerptIDs == expectedIDs)
        #expect(app.excerpt.tableRowStore.snapshot.orderedEntryIDs.map(Int64.init) == expectedIDs)
    }

    // Combined search + facet filter preserves each precomputed sort order.
    let characterFilter = CueFacetFilter(characters: [.oneToTen])
    app.excerpt.updateSearchQuery("needle")
    app.excerpt.updateFacetFilter(characterFilter)
    let matchingSet = Set(
        earliestRelations.compactMap { relation -> Int64? in
            guard let excerpt = app.excerpt.residentExcerptsByID[relation.id],
                  excerpt.content.contains("needle"),
                  CueCharacterFacet(characterCount: excerpt.characterWidth) == .oneToTen
            else {
                return nil
            }
            return relation.id
        }
    )
    #expect(matchingSet.count == 400)
    for (order, expectedIDs) in expectedByOrder {
        app.excerpt.updateSortOrder(order)
        let filteredExpected = expectedIDs.filter { matchingSet.contains($0) }
        #expect(app.excerpt.tableResultExcerptIDs == filteredExpected)
        let projection = app.excerpt.residentExcerptTableProjection(
            searchText: "needle",
            facetFilter: characterFilter,
            sortOrder: order
        )
        #expect(projection.relations.map(\.id) == filteredExpected)
        #expect(projection.distribution.totalCount == 400)
    }

    // Removing items preserves all 4 cached sequences without resorting.
    app.excerpt.updateSearchQuery("")
    app.excerpt.updateFacetFilter(CueFacetFilter())
    let removedIDs: Set<Int64> = [
        earliestIDs[0],
        earliestIDs[1],
        earliestIDs[405],
        earliestIDs[803],
        earliestIDs[totalCount - 1],
    ]
    let removedExcerpts = removedIDs.compactMap { app.excerpt.residentExcerptsByID[$0] }
    #expect(app.excerpt.removeExcerpts(removedExcerpts))
    try await waitForExcerptTasksToFinish(app)

    for (order, expectedIDs) in expectedByOrder {
        app.excerpt.updateSortOrder(order)
        let remainingExpected = expectedIDs.filter { !removedIDs.contains($0) }
        #expect(app.excerpt.tableResultExcerptIDs == remainingExpected)
        #expect(app.excerpt.tableRowStore.snapshot.orderedEntryIDs.map(Int64.init) == remainingExpected)
    }
}

@MainActor
@Test
func excerptListSummaryResumePredicateAndCardMenuWorkAcrossOverviewAndRecent() async throws {
    defer { AppLocalization.apply(.english) }
    AppLocalization.apply(.english)

    let suiteName = "CueSeekerExcerptMenuResumeTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let fixtureRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent(suiteName, isDirectory: true)
    let databaseURL = fixtureRoot.appendingPathComponent("CueSeeker.sqlite")
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        try? FileManager.default.removeItem(at: fixtureRoot)
    }
    try FileManager.default.createDirectory(at: fixtureRoot, withIntermediateDirectories: true)

    _ = NSApplication.shared
    let app = AppCoordinator(userDefaults: userDefaults, databaseURL: databaseURL)
    let indexingDatabase = try #require(app.indexingDatabase)
    let excerptDatabase = try #require(app.excerpt.database)

    let emptyList = try excerptDatabase.createExcerptList(name: "Empty", createdAt: Date(timeIntervalSince1970: 100))
    let unplayedList = try excerptDatabase.createExcerptList(name: "Unplayed", createdAt: Date(timeIntervalSince1970: 200))
    let playedList = try excerptDatabase.createExcerptList(name: "Played", createdAt: Date(timeIntervalSince1970: 300))

    _ = try makeExcerpt(in: indexingDatabase, id: 501, content: "unplayed cue", listID: unplayedList.id)
    let playedExcerpt = try makeExcerpt(in: indexingDatabase, id: 502, content: "played cue", listID: playedList.id)
    let playedCueID = try #require(try excerptDatabase.cueID(forExcerptID: playedExcerpt.id))
    try excerptDatabase.recordRecentExcerptPlayback(
        listID: playedList.id,
        cueID: playedCueID,
        playedAt: Date(timeIntervalSince1970: 400)
    )

    let overview = try excerptDatabase.excerptListOverview()
    let recent = try excerptDatabase.recentExcerptListSummaries()

    let overviewEmpty = try #require(overview.lists.first { $0.id == emptyList.id })
    let overviewUnplayed = try #require(overview.lists.first { $0.id == unplayedList.id })
    let overviewPlayed = try #require(overview.lists.first { $0.id == playedList.id })
    let recentEmpty = try #require(recent.first { $0.id == emptyList.id })
    let recentUnplayed = try #require(recent.first { $0.id == unplayedList.id })
    let recentPlayed = try #require(recent.first { $0.id == playedList.id })

    // Overview populates validCueIDs (resumeExcerpt == nil); Recent populates resumeExcerpt (validCueIDs empty).
    #expect(overviewPlayed.resumeExcerpt == nil && overviewPlayed.validCueIDs.contains(playedCueID))
    #expect(recentPlayed.resumeExcerpt != nil && recentPlayed.validCueIDs.isEmpty)

    #expect(!overviewEmpty.canResumePlayback && !recentEmpty.canResumePlayback)
    #expect(!overviewUnplayed.canResumePlayback && !recentUnplayed.canResumePlayback)
    #expect(overviewPlayed.canResumePlayback && recentPlayed.canResumePlayback)

    // Removing the played cue invalidates resume while keeping remaining playable cues as Play.
    _ = try makeExcerpt(in: indexingDatabase, id: 503, content: "second cue", listID: playedList.id)
    _ = try excerptDatabase.removeExcerpt(id: playedExcerpt.id)
    let overviewAfterRemove = try excerptDatabase.excerptListOverview()
    let recentAfterRemove = try excerptDatabase.recentExcerptListSummaries()
    #expect(try #require(overviewAfterRemove.lists.first { $0.id == playedList.id }).canResumePlayback == false)
    #expect(try #require(recentAfterRemove.first { $0.id == playedList.id }).canResumePlayback == false)

    // Menu structure: empty (disabled Play), Recent (Resume + View in Excerpt), Overview/Command Panel (Resume without View in Excerpt).
    let emptyMenu = ExcerptListCardGrid.contextMenuItems(
        for: overviewEmpty,
        onPlay: {},
        onViewInExcerpt: nil,
        onEdit: {},
        onDelete: {}
    )
    #expect(emptyMenu.map { $0.isDivider ? "---" : $0.title } == [
        "Play", "---", "Edit Excerpt List", "---", "Delete Excerpt List",
    ])
    #expect(!emptyMenu[0].isEnabled)
    #expect(emptyMenu[0].icon == .play && emptyMenu[0].iconWeight == .fill)
    #expect(emptyMenu[4].isDestructive)
    #expect(WorkbenchCardMenuItem.selectablePositions(in: emptyMenu) == [2, 4])

    let recentPlayedMenu = ExcerptListCardGrid.contextMenuItems(
        for: recentPlayed,
        onPlay: {},
        onViewInExcerpt: {},
        onEdit: {},
        onDelete: {}
    )
    #expect(recentPlayedMenu.map { $0.isDivider ? "---" : $0.title } == [
        "Resume", "View in Excerpt", "---", "Edit Excerpt List", "---", "Delete Excerpt List",
    ])
    #expect(recentPlayedMenu[0].isEnabled)
    #expect(recentPlayedMenu[5].isDestructive)
    #expect(WorkbenchCardMenuItem.selectablePositions(in: recentPlayedMenu) == [0, 1, 3, 5])

    let overviewPlayedMenu = ExcerptListCardGrid.contextMenuItems(
        for: overviewPlayed,
        onPlay: {},
        onViewInExcerpt: nil,
        onEdit: {},
        onDelete: {}
    )
    #expect(overviewPlayedMenu.map { $0.isDivider ? "---" : $0.title } == [
        "Resume", "---", "Edit Excerpt List", "---", "Delete Excerpt List",
    ])
    #expect(overviewPlayedMenu[0].isEnabled)
    #expect(WorkbenchCardMenuItem.selectablePositions(in: overviewPlayedMenu) == [0, 2, 4])
}

private func makeExcerpt(
    in database: IndexingDatabase,
    id: Int,
    content: String,
    listID: Int64? = nil,
    createdAt: Date = Date()
) throws -> Excerpt {
    let subtitleFile = URL(fileURLWithPath: "/Media/Excerpt-\(id).srt")
    let videoFile = URL(fileURLWithPath: "/Media/Excerpt-\(id).mkv")
    try database.replaceEntries(
        subtitleFile: subtitleFile,
        videoFile: videoFile,
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:02,000",
                startMilliseconds: 1_000,
                endMilliseconds: 2_000,
                text: content
            )
        ]
    )
    let selection = try #require(try PlaybackSubtitleDatabase(path: database.path).cueTextSelection(
        forSubtitleFile: subtitleFile,
        atMilliseconds: 1_500
    ))
    let excerptDatabase = try ExcerptDatabase(path: database.path)
    if listID == nil, try excerptDatabase.firstExcerptListID() == nil {
        _ = try excerptDatabase.createExcerptList(name: "Default")
    }
    return try excerptDatabase.upsertExcerpt(
        selection: selection,
        listID: listID,
        createdAt: createdAt
    )
}

@MainActor
private func waitForExcerptTasksToFinish(_ app: AppCoordinator) async throws {
    for _ in 0..<200 {
        if app.excerpt.listOverviewTask == nil, app.excerpt.tableRowsTask == nil, app.excerpt.mutationTask == nil {
            return
        }
        try await Task.sleep(nanoseconds: 10_000_000)
    }
    Issue.record("Timed out waiting for Excerpt list tasks")
}
