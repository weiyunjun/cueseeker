import AppKit
@testable import CueSeekerCore
import Foundation
import Testing
@testable import CueSeekerApp

@Suite
struct PlaybackSearchOverlayTests {
@MainActor
@Test
func selectedTextSearchUsesPersistedFilterAndReusesAnOpenCommandPanel() throws {
    _ = NSApplication.shared
    let suiteName = "PlaybackSelectedTextSearch-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let databaseURL = FileManager.default.temporaryDirectory
        .appendingPathComponent(
            "playback-selected-text-search-\(UUID().uuidString).sqlite"
        )
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        removeTemporaryDatabase(at: databaseURL)
    }
    let persistedFilter = CueFacetFilter(languages: [.japanese])
    SettingsStore(userDefaults: userDefaults).searchFacetFilter = persistedFilter
    let app = AppCoordinator(
        userDefaults: userDefaults,
        databaseURL: databaseURL
    )
    app.search.selectResult(
        playbackSharedSearchResult(id: 9_001, rank: 0)
    )
    app.activePlaybackSource = .search
    app.playback.isPlaybackSurfaceExpanded = true

    #expect(app.presentPlaybackCommandPanel())
    app.searchPlaybackSelectedText("first\r\nsecond")
    #expect(app.search.searchFacetFilter == persistedFilter)
    #expect(app.playback.commandPanelPresentation?.page == .searchResults)
    #expect(app.playback.commandPanelPresentation?.query == "first second")
    #expect(app.search.searchQuery == "first second")

    app.searchPlaybackSelectedText("replacement")
    #expect(app.playback.commandPanelPresentation?.page == .searchResults)
    #expect(app.playback.commandPanelPresentation?.query == "replacement")
    #expect(app.search.searchQuery == "replacement")
}

@MainActor
@Test
func playbackCommandPanelSearchPersistsWorkbenchFacetResultsAfterDismissal()
    throws
{
    _ = NSApplication.shared
    let suiteName = "PlaybackFormalSearchFilter-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let databaseURL = FileManager.default.temporaryDirectory
        .appendingPathComponent(
            "playback-formal-search-filter-\(UUID().uuidString).sqlite"
        )
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        removeTemporaryDatabase(at: databaseURL)
    }
    let app = AppCoordinator(
        userDefaults: userDefaults,
        databaseURL: databaseURL
    )
    let facetFilter = CueFacetFilter(
        durations: [.underOneSecond]
    )
    let included = playbackSharedSearchResult(id: 8_001, rank: 0)
    let excluded = playbackSharedSearchResult(id: 8_002, rank: 1)
    app.search.updateSearchFacetFilter(facetFilter)
    app.search.selectResult(included)
    app.playback.isPlaybackSurfaceExpanded = true
    #expect(app.presentPlaybackCommandPanelSearch(
        query: "shared",
        startsSearch: false
    ))

    let generation = app.search.prepareSearch(
        appending: false,
        filterSet: SubtitleSearchFilterSet()
    )
    let snapshot = CueFacetSnapshot(
        cueIDs: [included.entryID, excluded.entryID],
        durationFacets: [.underOneSecond, .fiveSecondsOrMore],
        characterFacets: [.oneToTen, .oneToTen],
        languageFacets: [[], []],
        watchStateFacets: [.unwatched, .unwatched],
        folderFacets: Array(repeating: "/Media", count: ([included.entryID, excluded.entryID]).count)
    )
    // The scan matched both cues; the filter kept only the first as a result.
    #expect(app.search.commitExactSearchPage(
        SubtitleSearchPage(
            results: [included],
            cueIDs: [included.entryID],
            totalCount: 1,
            fileSummaries: [],
            facetSnapshot: snapshot
        ),
        generation: generation
    ))
    app.synchronizePlaybackCommandPanelSearchResults()

    #expect(app.search.searchQuery == "shared")
    #expect(app.search.searchFacetFilter == facetFilter)
    #expect(app.search.searchResults.map(\.entryID) == [8_001])
    #expect(app.playback.commandPanelSearchWindow?.snapshot.totalCount == 1)

    #expect(app.playback.dismissPlaybackCommandPanelFromUser())
    #expect(app.search.searchQuery == "shared")
    #expect(app.search.searchFacetFilter == facetFilter)
    #expect(app.search.searchResults.map(\.entryID) == [8_001])
}

private func playbackSharedSearchResult(
    id: Int64,
    rank: Int
) -> SubtitleSearchResult {
    SubtitleSearchResult(
        entryID: id,
        cueGroupID: id + 10_000,
        cueEventIndex: Int(id),
        cueDisplayOrder: 0,
        primaryGroupIndex: 0,
        subtitlePath: "/Media/Shared.srt",
        subtitleFormat: .srt,
        videoPath: "/Media/Shared.mkv",
        videoName: "Shared.mkv",
        startMilliseconds: rank * 1_000,
        endMilliseconds: rank * 1_000 + 900,
        content: "shared result \(rank)",
        cueLines: ["shared result \(rank)"],
        cueGroupLines: ["shared result \(rank)"],
        searchRank: rank
    )
}

@MainActor
@Test
func commandPanelPointerSelectionMovesTheRootHighlightWithinBounds() throws {
    _ = NSApplication.shared
    let suiteName = "PlaybackCommandPanelPointerSelection-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let databaseURL = FileManager.default.temporaryDirectory
        .appendingPathComponent(
            "playback-command-panel-pointer-\(UUID().uuidString).sqlite"
        )
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        removeTemporaryDatabase(at: databaseURL)
    }
    let app = AppCoordinator(
        userDefaults: userDefaults,
        databaseURL: databaseURL
    )
    app.search.selectResult(playbackSharedSearchResult(id: 9_101, rank: 0))
    app.activePlaybackSource = .search
    app.playback.isPlaybackSurfaceExpanded = true

    #expect(app.presentPlaybackCommandPanel())
    #expect(app.playback.commandPanelPresentation?.selectedOrdinal == 0)

    // An empty query with no current cue leaves four rows:
    // Recent Videos, Recent Excerpt Lists, Return to Workbench, and Exit CueSeeker.
    app.playback.selectPlaybackCommandPanelItem(at: 3)
    #expect(app.playback.commandPanelPresentation?.selectedOrdinal == 3)

    // Out-of-range ordinals are ignored rather than clearing the highlight.
    app.playback.selectPlaybackCommandPanelItem(at: 4)
    #expect(app.playback.commandPanelPresentation?.selectedOrdinal == 3)
    app.playback.selectPlaybackCommandPanelItem(at: -1)
    #expect(app.playback.commandPanelPresentation?.selectedOrdinal == 3)

    // A query adds the search row, so the fifth position becomes reachable.
    app.updatePlaybackCommandPanelQuery("query")
    #expect(app.playback.commandPanelPresentation?.selectedOrdinal == 0)
    app.playback.selectPlaybackCommandPanelItem(at: 4)
    #expect(app.playback.commandPanelPresentation?.selectedOrdinal == 4)
}

@MainActor
@Test
func commandPanelSearchSynchronizesFilterAndSortWithWorkbenchAndResetsSelection()
    throws
{
    _ = NSApplication.shared
    let suiteName = "PlaybackCommandPanelFilterSort-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let databaseURL = FileManager.default.temporaryDirectory
        .appendingPathComponent(
            "playback-command-panel-filter-sort-\(UUID().uuidString).sqlite"
        )
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        removeTemporaryDatabase(at: databaseURL)
    }

    let app = AppCoordinator(
        userDefaults: userDefaults,
        databaseURL: databaseURL
    )
    let first = SubtitleSearchResult(
        entryID: 7_001,
        cueGroupID: 17_001,
        cueEventIndex: 1,
        cueDisplayOrder: 0,
        primaryGroupIndex: 0,
        subtitlePath: "/Media/Episode02.srt",
        subtitleFormat: .srt,
        videoPath: "/Media/Episode02.mkv",
        videoName: "Episode02.mkv",
        displayTitle: "Episode 02",
        startMilliseconds: 1_000,
        endMilliseconds: 1_800,
        content: "short line",
        cueLines: ["short line"],
        cueGroupLines: ["short line"],
        searchRank: 0
    )
    let second = SubtitleSearchResult(
        entryID: 7_002,
        cueGroupID: 17_002,
        cueEventIndex: 2,
        cueDisplayOrder: 0,
        primaryGroupIndex: 0,
        subtitlePath: "/Media/Episode01.srt",
        subtitleFormat: .srt,
        videoPath: "/Media/Episode01.mkv",
        videoName: "Episode01.mkv",
        displayTitle: "Episode 01",
        startMilliseconds: 2_000,
        endMilliseconds: 8_000,
        content: "a much longer subtitle line for testing",
        cueLines: ["a much longer subtitle line for testing"],
        cueGroupLines: ["a much longer subtitle line for testing"],
        searchRank: 1
    )

    app.search.selectResult(first)
    app.activePlaybackSource = .search
    app.playback.isPlaybackSurfaceExpanded = true
    #expect(app.presentPlaybackCommandPanelSearch(
        query: "line",
        startsSearch: false
    ))

    let generation = app.search.prepareSearch(
        appending: false,
        filterSet: SubtitleSearchFilterSet()
    )
    let snapshot = CueFacetSnapshot(
        cueIDs: [first.entryID, second.entryID],
        durationFacets: [.underOneSecond, .fiveSecondsOrMore],
        characterFacets: [.oneToTen, .thirtyOneOrMore],
        characterWidths: [10, 39],
        languageFacets: [[.english], [.japanese]],
        watchStateFacets: [.unwatched, .watching],
        folderFacets: ["/Media", "/Media"]
    )
    #expect(app.search.commitExactSearchPage(
        SubtitleSearchPage(
            results: [first, second],
            cueIDs: [first.entryID, second.entryID],
            totalCount: 2,
            fileSummaries: [],
            facetSnapshot: snapshot
        ),
        generation: generation
    ))
    app.synchronizePlaybackCommandPanelSearchResults()

    // Move selection to the second result and hold a stale page snapshot.
    #expect(app.playback.commandPanelSearchKeyboardNavigationRequest == nil)
    #expect(app.playback.movePlaybackCommandPanelSelection(1))
    #expect(app.playback.commandPanelSearchWindow?.selectedOrdinal == 1)
    #expect(
        app.playback.commandPanelSearchKeyboardNavigationRequest?.targetOrdinal == 1
    )
    #expect(
        app.playback.commandPanelSearchKeyboardNavigationRequest?.direction == .forward
    )
    let firstNavigationSequence = try #require(
        app.playback.commandPanelSearchKeyboardNavigationRequest?.sequence
    )
    #expect(app.playback.movePlaybackCommandPanelSelection(1))
    #expect(
        app.playback.commandPanelSearchKeyboardNavigationRequest?.sequence
            == firstNavigationSequence
    )
    app.playback.holdCommandPanelPage(
        .searchResults(totalCount: 99)
    )

    // Changing Sort from Command Panel Search Results updates both SearchStore
    // and SettingsStore, clears the held page, reorders the preview, and resets
    // the selection to the first item.
    app.updateSearchSortOrder(.mostCharacters)
    #expect(app.search.searchSortOrder == .mostCharacters)
    #expect(app.settings.searchSortOrder == .mostCharacters)
    #expect(app.playback.commandPanelHeldPage == nil)
    #expect(app.search.searchResults.map(\.entryID) == [second.entryID, first.entryID])
    #expect(app.playback.commandPanelSearchWindow?.snapshot.totalCount == 2)
    #expect(app.playback.commandPanelSearchWindow?.item(at: 0)?.identity == .search(second.entryID))
    #expect(app.playback.commandPanelSearchWindow?.selectedOrdinal == 0)
    #expect(app.playback.commandPanelSearchKeyboardNavigationRequest == nil)
    #expect(app.playback.movePlaybackCommandPanelSelection(-1))
    #expect(app.playback.commandPanelSearchKeyboardNavigationRequest == nil)

    // Move selection to ordinal 1 again, then apply a Facet Filter.
    #expect(app.playback.movePlaybackCommandPanelSelection(1))
    #expect(app.playback.commandPanelSearchWindow?.selectedOrdinal == 1)
    #expect(
        app.playback.commandPanelSearchKeyboardNavigationRequest?.targetOrdinal == 1
    )

    let japaneseFilter = CueFacetFilter(languages: [.japanese])
    app.applySearchFacetFilter(japaneseFilter)
    #expect(app.search.searchFacetFilter == japaneseFilter)
    #expect(app.settings.searchFacetFilter == japaneseFilter)
    #expect(app.search.searchResults.map(\.entryID) == [second.entryID])
    #expect(app.playback.commandPanelSearchWindow?.snapshot.totalCount == 1)
    #expect(app.playback.commandPanelSearchWindow?.selectedOrdinal == 0)
}

@MainActor
@Test
func commandPanelSearchFromNonSearchPageKeepsWorkbenchSearchQueryAndTableStateSynchronized()
    throws
{
    _ = NSApplication.shared
    let suiteName = "PlaybackCommandPanelNonSearchSync-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let databaseURL = FileManager.default.temporaryDirectory
        .appendingPathComponent(
            "playback-command-panel-non-search-sync-\(UUID().uuidString).sqlite"
        )
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        removeTemporaryDatabase(at: databaseURL)
    }
    let app = AppCoordinator(
        userDefaults: userDefaults,
        databaseURL: databaseURL
    )
    let oldResult = playbackSharedSearchResult(id: 6_001, rank: 0)
    let newResult = playbackSharedSearchResult(id: 6_002, rank: 0)

    app.navigateWorkbench(to: .search)
    app.search.updateQuery("hello")
    app.search.replaceResidentResults([oldResult])
    app.search.tableViewportAnchor = TableViewportAnchor(entryID: 6_001, rowIndex: 0)
    var oldSelection = TableSandboxRowSelectionState()
    oldSelection.toggleAll(rowCount: 1)
    app.search.tableSelectionState = oldSelection
    app.search.tableSelectionEntryIDs = [6_001]

    // Switch away to Recent and enter Playback.
    app.navigateWorkbench(to: .recent)
    app.search.selectResult(oldResult)
    app.playback.isPlaybackSurfaceExpanded = true
    app.search.setTableProjectionResponseActive(false)

    // Search a new keyword in Command Panel and adjust Filter / Sort.
    #expect(app.presentPlaybackCommandPanelSearch(
        query: "world",
        startsSearch: false
    ))
    let generation = app.search.prepareSearch(
        appending: false,
        filterSet: SubtitleSearchFilterSet()
    )
    let snapshot = CueFacetSnapshot(
        cueIDs: [newResult.entryID],
        durationFacets: [.underOneSecond],
        characterFacets: [.oneToTen],
        characterWidths: [5],
        languageFacets: [[.japanese]],
        watchStateFacets: [.unwatched],
        folderFacets: ["/Media"]
    )
    #expect(app.search.commitExactSearchPage(
        SubtitleSearchPage(
            results: [newResult],
            cueIDs: [newResult.entryID],
            totalCount: 1,
            fileSummaries: [],
            facetSnapshot: snapshot
        ),
        generation: generation
    ))
    app.updateSearchSortOrder(.mostCharacters)
    app.applySearchFacetFilter(CueFacetFilter(languages: [.japanese]))

    // Close Playback and return to the Search page.
    _ = app.playback.dismissPlaybackCommandPanelFromUser()
    app.playback.isPlaybackSurfaceExpanded = false
    app.navigateWorkbench(to: .search)
    app.search.setTableProjectionResponseActive(true)
    app.search.activateResidentSearchTableProjection()

    #expect(app.search.searchQuery == "world")
    #expect(app.search.searchSortOrder == .mostCharacters)
    #expect(app.search.searchFacetFilter == CueFacetFilter(languages: [.japanese]))
    #expect(app.search.tableViewportAnchor == nil)
    #expect(app.search.tableSelectionEntryIDs.isEmpty)
    #expect(app.search.tableRowStore.snapshot.orderedEntryIDs == [6_002])
}

@Test
func workbenchSortOptionsResolveTitlesAcrossSearchCommandPanelAndExcerpt() {
    let searchOptions = SearchSortOrder.workbenchSortOptions
    #expect(searchOptions.map(\.id) == [
        SearchSortOrder.default.rawValue,
        SearchSortOrder.shortestDuration.rawValue,
        SearchSortOrder.longestDuration.rawValue,
        SearchSortOrder.fewestCharacters.rawValue,
        SearchSortOrder.mostCharacters.rawValue,
    ])
    for order in SearchSortOrder.allCases {
        #expect(
            searchOptions.resolvedSortTitle(for: order.rawValue) == order.title
        )
    }
    #expect(
        searchOptions.resolvedSortTitle(for: "unknown-sort-id")
            == SearchSortOrder.default.title
    )

    let excerptOptions = ExcerptSortOrder.workbenchSortOptions
    #expect(excerptOptions.map(\.id) == [
        ExcerptSortOrder.earliestDateAdded.rawValue,
        ExcerptSortOrder.latestDateAdded.rawValue,
        ExcerptSortOrder.shortestDuration.rawValue,
        ExcerptSortOrder.longestDuration.rawValue,
        ExcerptSortOrder.fewestCharacters.rawValue,
        ExcerptSortOrder.mostCharacters.rawValue,
    ])
    for order in ExcerptSortOrder.allCases {
        #expect(
            excerptOptions.resolvedSortTitle(for: order.rawValue) == order.title
        )
    }
    #expect(
        excerptOptions.resolvedSortTitle(for: "unknown-sort-id")
            == ExcerptSortOrder.earliestDateAdded.title
    )

    let libraryOptions = LibrarySortOrder.workbenchSortOptions
    #expect(libraryOptions.map(\.id) == [
        LibrarySortOrder.default.rawValue,
        LibrarySortOrder.latestAdded.rawValue,
        LibrarySortOrder.oldestAdded.rawValue,
        LibrarySortOrder.fewestVideos.rawValue,
        LibrarySortOrder.mostVideos.rawValue,
        LibrarySortOrder.fewestSubtitles.rawValue,
        LibrarySortOrder.mostSubtitles.rawValue,
    ])
    for order in LibrarySortOrder.allCases {
        #expect(
            libraryOptions.resolvedSortTitle(for: order.rawValue) == order.title
        )
    }

    let emptyOptions: [SchemaWorkbenchSortOption] = []
    #expect(
        emptyOptions.resolvedSortTitle(for: "any") == L("search.sort.default")
    )
}

@MainActor
@Test
func commandPanelSearchExtendsBeyondFirstHundredInSameGenerationWithoutInterruptingNavigation()
    throws
{
    _ = NSApplication.shared
    let suiteName = "PlaybackCommandPanelUnlimitedSearch-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let databaseURL = FileManager.default.temporaryDirectory
        .appendingPathComponent(
            "playback-command-panel-unlimited-\(UUID().uuidString).sqlite"
        )
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        removeTemporaryDatabase(at: databaseURL)
    }
    let app = AppCoordinator(
        userDefaults: userDefaults,
        databaseURL: databaseURL
    )
    let allResults = (0..<150).map { ordinal in
        playbackSharedSearchResult(id: Int64(20_000 + ordinal), rank: ordinal)
    }
    let firstScreen = Array(allResults.prefix(SearchStore.searchPageSize))

    app.search.selectResult(allResults[0])
    app.activePlaybackSource = .search
    app.playback.isPlaybackSurfaceExpanded = true
    #expect(app.presentPlaybackCommandPanelSearch(
        query: "shared",
        startsSearch: false
    ))

    let generation = app.search.prepareSearch(
        appending: false,
        filterSet: SubtitleSearchFilterSet()
    )
    // First screen of 100 arrives while background scan continues.
    _ = app.search.commitVisibleSearchPage(
        SubtitleSearchPage(
            results: firstScreen,
            totalCount: firstScreen.count,
            fileSummaries: [],
            countSnapshot: .exactProgress(
                knownResultCount: firstScreen.count,
                knownFileCount: 1
            ),
            nextCursor: SubtitleSearchCursor(offset: firstScreen.count),
            pageMode: .visibleWindow
        ),
        appending: false,
        offset: 0
    )
    app.synchronizePlaybackCommandPanelSearchResults()

    let window = try #require(app.playback.commandPanelSearchWindow)
    #expect(window.snapshot.totalCount == 100)
    #expect(!window.snapshot.isComplete)
    #expect(app.playback.movePlaybackCommandPanelSelection(15))
    #expect(window.selectedOrdinal == 15)
    let firstSnapshot = window.snapshot
    let inFlightKeyboardRequest = try #require(
        app.playback.commandPanelSearchKeyboardNavigationRequest
    )

    // Full 150 results finish with identical 100-item prefix.
    #expect(app.search.commitExactSearchPage(
        SubtitleSearchPage(
            results: allResults,
            cueIDs: allResults.map(\.entryID),
            totalCount: allResults.count,
            fileSummaries: []
        ),
        generation: generation
    ))
    app.synchronizePlaybackCommandPanelSearchResults()

    #expect(app.playback.commandPanelSearchWindow === window)
    #expect(window.snapshot.datasetID == firstSnapshot.datasetID)
    #expect(window.snapshot.generation == firstSnapshot.generation)
    #expect(window.snapshot.revision == firstSnapshot.revision + 1)
    #expect(window.snapshot.totalCount == 150)
    #expect(window.snapshot.isComplete)
    #expect(window.selectedOrdinal == 15)
    #expect(window.selectedItemIdentity == .search(allResults[15].entryID))
    #expect(app.playback.commandPanelSearchKeyboardNavigationRequest == inFlightKeyboardRequest)
    #expect(window.item(at: 149)?.identity == .search(allResults[149].entryID))
    #expect(app.requestPlaybackCommandPanelSearchAction(.copyCueText, ordinal: 149))
}

@MainActor
@Test
func commandPanelSearchFooterInheritsRootExactCountWhileFullResultsLoadAndSyncsOnCompletion()
    throws
{
    _ = NSApplication.shared
    let suiteName = "PlaybackCommandPanelInheritCount-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let databaseURL = FileManager.default.temporaryDirectory
        .appendingPathComponent(
            "playback-command-panel-inherit-count-\(UUID().uuidString).sqlite"
        )
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        removeTemporaryDatabase(at: databaseURL)
    }
    let app = AppCoordinator(
        userDefaults: userDefaults,
        databaseURL: databaseURL
    )
    app.indexing.selectedFolders = [URL(fileURLWithPath: "/Media")]
    let allResults = (0..<152).map { ordinal in
        playbackSharedSearchResult(id: Int64(25_000 + ordinal), rank: ordinal)
    }
    let firstScreen = Array(allResults.prefix(SearchStore.searchPageSize))
    app.search.selectResult(allResults[0])
    app.activePlaybackSource = .search
    app.playback.isPlaybackSurfaceExpanded = true

    #expect(app.presentPlaybackCommandPanel())
    app.updatePlaybackCommandPanelQuery("shared")
    app.search.cancelQueryTasks()
    #expect(app.search.commitCountOnlySearch(
        totalCount: 150,
        generation: app.search.resultListGeneration
    ))
    #expect(app.search.isCountOnlySearchSnapshot)
    #expect(app.search.exactSearchResultTotalCount(matchingQuery: "shared") == 150)

    // Pressing Return immediately carries over the root exact count while the
    // full search runs and keeps the reel incomplete (scrollbar hidden).
    #expect(app.submitPlaybackCommandPanelSearch())
    app.search.cancelQueryTasks()
    let searchGeneration = app.search.resultListGeneration
    #expect(app.playback.commandPanelPresentation?.page == .searchResults)
    #expect(app.playback.commandPanelSearchWindow?.snapshot.isComplete == false)
    #expect(
        app.playback.commandPanelInheritedSearchTotalCount
            == PlaybackCommandPanelInheritedSearchTotalCount(
                totalCount: 150,
                resultListGeneration: searchGeneration
            )
    )
    #expect(
        PlaybackStore.resolveCommandPanelSearchResultTotalCount(
            matchingQuery: "shared",
            searchStore: app.search,
            heldPage: app.playback.commandPanelHeldPage,
            inheritedTotalCount: app.playback.commandPanelInheritedSearchTotalCount
        ) == 150
    )

    // First screen of 100 renders while inherited 150 stays visible and reel stays incomplete.
    _ = app.search.commitVisibleSearchPage(
        SubtitleSearchPage(
            results: firstScreen,
            totalCount: firstScreen.count,
            fileSummaries: [],
            countSnapshot: .exactProgress(
                knownResultCount: firstScreen.count,
                knownFileCount: 1
            ),
            nextCursor: SubtitleSearchCursor(offset: firstScreen.count),
            pageMode: .visibleWindow
        ),
        appending: false,
        offset: 0
    )
    app.synchronizePlaybackCommandPanelSearchResults()
    #expect(app.playback.commandPanelSearchWindow?.snapshot.totalCount == 100)
    #expect(app.playback.commandPanelSearchWindow?.snapshot.isComplete == false)
    #expect(
        PlaybackStore.resolveCommandPanelSearchResultTotalCount(
            matchingQuery: "shared",
            searchStore: app.search,
            heldPage: app.playback.commandPanelHeldPage,
            inheritedTotalCount: app.playback.commandPanelInheritedSearchTotalCount
        ) == 150
    )

    // Exact completion replaces the inherited total with the latest exact count and clears inherited state.
    #expect(app.search.commitExactSearchPage(
        SubtitleSearchPage(
            results: allResults,
            cueIDs: allResults.map(\.entryID),
            totalCount: allResults.count,
            fileSummaries: []
        ),
        generation: searchGeneration
    ))
    app.synchronizePlaybackCommandPanelSearchResults()
    #expect(app.playback.commandPanelSearchWindow?.snapshot.totalCount == 152)
    #expect(app.playback.commandPanelSearchWindow?.snapshot.isComplete == true)
    #expect(app.playback.commandPanelInheritedSearchTotalCount == nil)
    #expect(
        PlaybackStore.resolveCommandPanelSearchResultTotalCount(
            matchingQuery: "shared",
            searchStore: app.search,
            heldPage: app.playback.commandPanelHeldPage,
            inheritedTotalCount: app.playback.commandPanelInheritedSearchTotalCount
        ) == 152
    )
}

@MainActor
@Test
func commandPanelInheritedRootCountInvalidatesAcrossIncompleteRootFilterSortSelectedTextFailureHoldAndExit()
    throws
{
    _ = NSApplication.shared
    let suiteName = "PlaybackCommandPanelInheritInvalidate-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let databaseURL = FileManager.default.temporaryDirectory
        .appendingPathComponent(
            "playback-command-panel-inherit-invalidate-\(UUID().uuidString).sqlite"
        )
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        removeTemporaryDatabase(at: databaseURL)
    }
    let app = AppCoordinator(
        userDefaults: userDefaults,
        databaseURL: databaseURL
    )
    app.indexing.selectedFolders = [URL(fileURLWithPath: "/Media")]
    let firstScreen = (0..<SearchStore.searchPageSize).map { ordinal in
        playbackSharedSearchResult(id: Int64(26_000 + ordinal), rank: ordinal)
    }
    app.search.selectResult(firstScreen[0])
    app.activePlaybackSource = .search
    app.playback.isPlaybackSurfaceExpanded = true

    func resolvedTotal(query: String = "shared") -> Int? {
        PlaybackStore.resolveCommandPanelSearchResultTotalCount(
            matchingQuery: query,
            searchStore: app.search,
            heldPage: app.playback.commandPanelHeldPage,
            inheritedTotalCount: app.playback.commandPanelInheritedSearchTotalCount
        )
    }

    func enterFromCompletedRootCount(query: String = "shared", count: Int = 150) {
        _ = app.playback.dismissCommandPanel()
        #expect(app.presentPlaybackCommandPanel())
        app.updatePlaybackCommandPanelQuery(query)
        app.search.cancelQueryTasks()
        let rootGeneration = app.search.prepareSearch(
            appending: false,
            filterSet: SubtitleSearchFilterSet()
        )
        #expect(app.search.commitCountOnlySearch(
            totalCount: count,
            generation: rootGeneration
        ))
        #expect(app.submitPlaybackCommandPanelSearch())
        app.search.cancelQueryTasks()
        #expect(resolvedTotal(query: query) == count)
    }

    // 1. Pressing Return before root count-only completes does not inherit a total.
    #expect(app.presentPlaybackCommandPanel())
    app.updatePlaybackCommandPanelQuery("unfinished")
    app.search.cancelQueryTasks()
    #expect(app.search.isSearching)
    #expect(app.submitPlaybackCommandPanelSearch())
    app.search.cancelQueryTasks()
    #expect(app.playback.commandPanelInheritedSearchTotalCount == nil)
    #expect(resolvedTotal(query: "unfinished") == nil)

    // 2. Changing Filter during full load immediately drops the inherited count.
    enterFromCompletedRootCount()
    app.applySearchFacetFilter(CueFacetFilter(languages: [.japanese]))
    app.search.cancelQueryTasks()
    #expect(app.playback.commandPanelInheritedSearchTotalCount == nil)
    #expect(resolvedTotal() == nil)

    // 3. Changing Sort during full load immediately drops the inherited count.
    enterFromCompletedRootCount()
    app.updateSearchSortOrder(.mostCharacters)
    app.search.cancelQueryTasks()
    #expect(app.playback.commandPanelInheritedSearchTotalCount == nil)
    #expect(resolvedTotal() == nil)

    // 4. Selected-text re-search from the results page clears the inherited count.
    enterFromCompletedRootCount()
    app.searchPlaybackSelectedText("another")
    app.search.cancelQueryTasks()
    #expect(app.playback.commandPanelInheritedSearchTotalCount == nil)
    #expect(resolvedTotal(query: "another") == nil)

    // 5. Search failure hides the inherited count.
    enterFromCompletedRootCount()
    app.search.markSearchFailed("db error", hasMore: false)
    #expect(resolvedTotal() == nil)

    // 6. Index mutation during full load invalidates the inherited count.
    enterFromCompletedRootCount()
    let mutationToken = app.search.beginIndexedCueDataMutation()
    #expect(app.search.completeIndexedCueDataMutation(mutationToken))
    #expect(resolvedTotal() == nil)

    // 7. Library-change Hold while loading freezes only the loaded 100 rows, never leaking 150.
    enterFromCompletedRootCount()
    _ = app.search.commitVisibleSearchPage(
        SubtitleSearchPage(
            results: firstScreen,
            totalCount: firstScreen.count,
            fileSummaries: [],
            countSnapshot: .exactProgress(
                knownResultCount: firstScreen.count,
                knownFileCount: 1
            ),
            nextCursor: SubtitleSearchCursor(offset: firstScreen.count),
            pageMode: .visibleWindow
        ),
        appending: false,
        offset: 0
    )
    app.synchronizePlaybackCommandPanelSearchResults()
    #expect(resolvedTotal() == 150)
    app.holdPlaybackBeforeIndexedContentChange()
    #expect(app.playback.commandPanelHeldPage == .searchResults(totalCount: 100))
    #expect(app.playback.commandPanelInheritedSearchTotalCount == nil)
    #expect(resolvedTotal() == 100)

    // 8. Returning to root clears inherited state.
    enterFromCompletedRootCount()
    #expect(app.returnPlaybackCommandPanelToRoot())
    #expect(app.playback.commandPanelInheritedSearchTotalCount == nil)

    // 9. Dismissing the Command Panel clears inherited state.
    enterFromCompletedRootCount()
    #expect(app.playback.dismissCommandPanel() != nil)
    #expect(app.playback.commandPanelInheritedSearchTotalCount == nil)
}
}
