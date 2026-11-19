import Foundation
import Testing
@testable import CueSeekerCore
@testable import CueSeekerApp

@Test
func tableSandboxExcerptDateAddedDisplayConvertsUTCToLocalTime() throws {
    let shanghaiTimeZone = try #require(TimeZone(identifier: "Asia/Shanghai"))
    let utcTimeZone = try #require(TimeZone(identifier: "UTC"))

    #expect(
        tableSandboxExcerptDateAddedDisplayText(
            for: "2026-07-23T18:20:49Z",
            timeZone: shanghaiTimeZone
        ) == "2026-07-24 02:20:49"
    )
    #expect(
        tableSandboxExcerptDateAddedDisplayText(
            for: "2026-07-23T18:20:49Z",
            timeZone: utcTimeZone
        ) == "2026-07-23 18:20:49"
    )
    #expect(
        tableSandboxExcerptDateAddedDisplayText(
            for: "not-an-iso-timestamp",
            timeZone: shanghaiTimeZone
        ) == "not-an-iso-timestamp"
    )
    #expect(
        excerptListCreatedDateDisplayText(
            for: "2026-07-23T18:20:49Z",
            timeZone: shanghaiTimeZone
        ) == "2026-07-24"
    )
    #expect(
        excerptListCreatedDateDisplayText(
            for: "2026-07-23T18:20:49Z",
            timeZone: utcTimeZone
        ) == "2026-07-23"
    )
    #expect(
        excerptListCreatedDateDisplayText(
            for: "2026-07-23 18:20:49",
            timeZone: shanghaiTimeZone
        ) == "2026-07-23"
    )
}

@Test
func sharedDateFormattersStayAccurateAcrossConcurrentTimeZoneCalls() async throws {
    let utc = try #require(TimeZone(identifier: "UTC"))
    let shanghai = try #require(TimeZone(identifier: "Asia/Shanghai"))
    let losAngeles = try #require(TimeZone(identifier: "America/Los_Angeles"))
    let timestamp = "2026-07-23T18:20:49Z"
    let date = try #require(ISO8601DateFormatter().date(from: timestamp))

    await withTaskGroup(of: Bool.self) { group in
        for iteration in 0..<120 {
            group.addTask {
                switch iteration % 3 {
                case 0:
                    return tableSandboxExcerptDateAddedDisplayText(for: timestamp, timeZone: utc) == "2026-07-23 18:20:49"
                        && tableSandboxExcerptDateAddedDisplayText(for: date, timeZone: utc) == "2026-07-23 18:20:49"
                        && excerptListCreatedDateDisplayText(for: timestamp, timeZone: utc) == "2026-07-23"
                case 1:
                    return tableSandboxExcerptDateAddedDisplayText(for: timestamp, timeZone: shanghai) == "2026-07-24 02:20:49"
                        && tableSandboxExcerptDateAddedDisplayText(for: date, timeZone: shanghai) == "2026-07-24 02:20:49"
                        && excerptListCreatedDateDisplayText(for: timestamp, timeZone: shanghai) == "2026-07-24"
                default:
                    return tableSandboxExcerptDateAddedDisplayText(for: timestamp, timeZone: losAngeles) == "2026-07-23 11:20:49"
                        && tableSandboxExcerptDateAddedDisplayText(for: date, timeZone: losAngeles) == "2026-07-23 11:20:49"
                        && excerptListCreatedDateDisplayText(for: timestamp, timeZone: losAngeles) == "2026-07-23"
                }
            }
        }
        for await matched in group {
            #expect(matched)
        }
    }
}

@MainActor
@Test
func tableSandboxRowModelStoreProjectsResidentExcerptRowsWithoutMaterializingCollection() {
    let store = TableSandboxRowModelStore()
    let relations = (1...10_000).map { value in
        ExcerptRelation(
            id: Int64(value),
            listID: ExcerptListIdentity.defaultListID,
            cueID: Int64(value),
            createdAt: "2026-07-21T12:00:00Z"
        )
    }
    let selectedCue = residentCueContent(cueID: 10_000, content: "Last resident Cue")
    store.updateResidentExcerptRelations(
        relations,
        cueContentProvider: { cueID in
            cueID == selectedCue.cueID ? selectedCue : residentCueContent(
                cueID: cueID,
                content: "Cue \(cueID)"
            )
        }
    )

    #expect(store.snapshot.totalRowCount == 10_000)
    #expect(store.snapshot.loadedReferenceCount == 10_000)
    #expect(store.snapshot.row(at: 9_999)?.primaryCueText == "Last resident Cue")
    #expect(store.snapshot.excerpt(entryID: 10_000)?.content == "Last resident Cue")
    #expect(store.snapshot.rowIndex(entryID: 10_000) == 9_999)
}

@MainActor
@Test
func tableSandboxRowModelStoreProjectsExcerptLifecycleStatesAndExactSnapshot() {
    let store = TableSandboxRowModelStore()
    let unavailableRelation = ExcerptRelation(
        id: 7,
        listID: ExcerptListIdentity.defaultListID,
        cueID: 42,
        createdAt: "2026-07-21T12:00:00Z"
    )
    let changedRelation = ExcerptRelation(
        id: 8,
        listID: ExcerptListIdentity.defaultListID,
        cueID: 43,
        createdAt: "2026-07-21T12:01:00Z"
    )
    let unavailable = Excerpt(
        id: unavailableRelation.id,
        subtitlePath: "/tmp/CueSeeker/Series/episode.ass",
        subtitleFormat: .ass,
        videoPath: "/tmp/CueSeeker/Series/episode.mkv",
        videoName: "Episode.mkv",
        displayTitle: "Series - 03",
        startMilliseconds: 1_000,
        endMilliseconds: 2_000,
        content: "Primary\nmultiline",
        cueGroupContent: [
            "Primary\nmultiline",
            "Sibling",
        ].joined(separator: Excerpt.cueGroupContentSeparator),
        isValid: false,
        unavailableReason: .cueMissing,
        createdAt: unavailableRelation.createdAt
    )
    let changed = Excerpt(
        id: changedRelation.id,
        subtitlePath: "/tmp/CueSeeker/Series/episode.ass",
        subtitleFormat: .ass,
        videoPath: "/tmp/CueSeeker/Series/episode.mkv",
        videoName: "Episode",
        startMilliseconds: 3_000,
        endMilliseconds: 4_000,
        content: "Current",
        isValid: true,
        contentChange: ExcerptCueContentChange(
            previousContent: "Previous",
            currentContent: "Current"
        ),
        createdAt: changedRelation.createdAt
    )

    store.updateResidentExcerptRelations(
        [unavailableRelation, changedRelation],
        resolvedExcerptsByID: [
            unavailable.id: unavailable,
            changed.id: changed,
        ],
        cueContentProvider: { cueID in
            cueID == changedRelation.cueID
                ? residentCueContent(cueID: cueID, content: "Current")
                : nil
        }
    )

    let unavailableRow = store.snapshot.row(at: 0)
    #expect(unavailableRow?.displayTitle == "Series - 03")
    #expect(unavailableRow?.primaryCueText == "Primary\nmultiline")
    #expect(unavailableRow?.cueGroupTexts == ["Primary\nmultiline", "Sibling"])
    #expect(unavailableRow?.cueState == .unavailable(.cueMissing))
    // A changed Cue still plays, so only the unavailable row is unselectable.
    #expect(store.snapshot.unavailableRows == [0])
    #expect(
        store.snapshot.row(at: 1)?.cueState
            == .contentChanged(previous: "Previous", current: "Current")
    )
}

@MainActor
@Test
func tableSandboxRowModelStoreProjectsSearchCueIDsWithoutMaterializingRows() {
    let cueStore = CueContentStore()
    let results = (1...10_000).map { value in
        SubtitleSearchResult(
            cueContent: residentCueContent(
                cueID: Int64(value),
                content: "Search Cue \(value)"
            ),
            searchRank: value - 1
        )
    }
    cueStore.install(results.map(\.cueContent))
    let store = TableSandboxRowModelStore()

    store.updateResidentSearchResults(
        results,
        cueContentProvider: { cueStore.content(for: $0) }
    )

    #expect(store.snapshot.totalRowCount == 10_000)
    #expect(store.snapshot.loadedReferenceCount == 10_000)
    #expect(store.snapshot.row(at: 9_999)?.primaryCueText == "Search Cue 10000")
    #expect(store.snapshot.searchResult(entryID: 10_000)?.searchRank == 9_999)
    #expect(store.snapshot.rowIndex(entryID: 10_000) == 9_999)
}

@MainActor
@Test
func tableSandboxSearchProjectionReloadsWhenCanonicalCueContentChanges() {
    let cueStore = CueContentStore()
    let original = residentCueContent(cueID: 42, content: "Original Cue")
    let changed = residentCueContent(cueID: 42, content: "Changed Cue")
    cueStore.install([original])
    let store = TableSandboxRowModelStore()
    store.updateResidentSearchReferences(
        cueIDs: [original.cueID],
        ranksByCueID: [original.cueID: 0],
        cueContentProvider: { cueStore.content(for: $0) },
        cueContentRevision: cueStore.revision,
        sourceRevision: 1
    )
    let originalVersion = store.snapshot.version
    cueStore.install([changed])
    store.updateResidentSearchReferences(
        cueIDs: [original.cueID],
        ranksByCueID: [original.cueID: 0],
        cueContentProvider: { cueStore.content(for: $0) },
        cueContentRevision: cueStore.revision,
        sourceRevision: 1
    )

    #expect(store.snapshot.version == originalVersion + 1)
    #expect(store.snapshot.update == .reload)
    #expect(store.snapshot.row(at: 0)?.primaryCueText == "Changed Cue")
}

@MainActor
@Test
func searchStorePrebuiltCompletionAppendsBeyondFirstPageWithoutFullTableReload() {
    let cueStore = CueContentStore()
    let searchStore = SearchStore(cueContentStore: cueStore)
    searchStore.activateResidentSearchTableProjection()

    let totalCount = 500
    let firstPageCount = 100
    let allResults = (0..<totalCount).map { rank in
        SubtitleSearchResult(
            cueContent: residentCueContent(
                cueID: Int64(rank + 1),
                content: "Cue \(rank + 1)"
            ),
            searchRank: rank
        )
    }
    let firstPage = SubtitleSearchPage(
        results: Array(allResults.prefix(firstPageCount)),
        totalCount: firstPageCount,
        fileSummaries: [],
        countSnapshot: .exactProgress(
            knownResultCount: firstPageCount,
            knownFileCount: 1
        ),
        nextCursor: SubtitleSearchCursor(offset: firstPageCount),
        pageMode: .visibleWindow
    )
    let generation = searchStore.prepareSearch(
        appending: false,
        filterSet: SubtitleSearchFilterSet()
    )
    searchStore.commitVisibleSearchPage(firstPage, appending: false, offset: 0)
    #expect(searchStore.tableRowStore.snapshot.totalRowCount == firstPageCount)
    #expect(searchStore.tableRowStore.snapshot.update == .append(0..<firstPageCount))

    let cueIDs = allResults.map(\.entryID)
    let contentByCueID = Dictionary(
        uniqueKeysWithValues: allResults.map { ($0.entryID, $0.cueContent) }
    )
    let rankByCueID = Dictionary(
        uniqueKeysWithValues: allResults.map { ($0.entryID, $0.searchRank) }
    )
    let facetSnapshot = CueFacetSnapshot(
        cueIDs: cueIDs,
        durationFacets: Array(repeating: .oneToUnderThreeSeconds, count: totalCount),
        characterFacets: Array(repeating: .oneToTen, count: totalCount),
        languageFacets: Array(repeating: [.japanese], count: totalCount),
        watchStateFacets: Array(repeating: .unwatched, count: totalCount),
        folderFacets: Array(repeating: "/Media", count: totalCount)
    )
    let precomputedDistribution = facetSnapshot.distribution
    let completedPage = SubtitleSearchPage(
        results: Array(allResults.prefix(firstPageCount)),
        renderableResults: Array(allResults.dropFirst(firstPageCount)),
        renderableResultsOffset: firstPageCount,
        cueIDs: cueIDs,
        totalCount: totalCount,
        fileSummaries: [],
        countSnapshot: .exact(
            totalCount: totalCount,
            fileSummaryCount: 1
        ),
        nextCursor: nil,
        pageMode: .exact,
        facetSnapshot: facetSnapshot
    )
    let prebuiltCompletion = SearchStorePrebuiltCompletion(
        cueIDs: cueIDs,
        contentByCueID: contentByCueID,
        rankByCueID: rankByCueID,
        facetDistribution: precomputedDistribution
    )

    let didCommit = searchStore.commitExactSearchPage(
        completedPage,
        prebuiltCompletion: prebuiltCompletion,
        generation: generation
    )

    #expect(didCommit)
    #expect(searchStore.loadedSearchResultCount == totalCount)
    #expect(searchStore.tableRowStore.snapshot.totalRowCount == totalCount)
    #expect(
        searchStore.tableRowStore.snapshot.update
            == .append(firstPageCount..<totalCount)
    )
    #expect(searchStore.tableRowStore.snapshot.row(at: totalCount - 1)?.primaryCueText == "Cue \(totalCount)")
    #expect(searchStore.searchFacetDistribution == precomputedDistribution)
}

@MainActor
@Test
func tableSandboxExcerptProjectionReloadsWhenCanonicalCueContentChanges() {
    let cueStore = CueContentStore()
    let original = residentCueContent(cueID: 42, content: "Original Excerpt Cue")
    let changed = residentCueContent(cueID: 42, content: "Changed Excerpt Cue")
    cueStore.install([original])
    let store = TableSandboxRowModelStore()
    let relations = [
        ExcerptRelation(
            id: 7,
            listID: ExcerptListIdentity.defaultListID,
            cueID: 42,
            createdAt: "2026-07-21T12:00:00Z"
        ),
    ]

    store.updateResidentExcerptRelations(
        relations,
        cueContentProvider: { cueStore.content(for: $0) },
        cueContentRevision: cueStore.revision
    )
    let originalVersion = store.snapshot.version
    cueStore.install([changed])
    store.updateResidentExcerptRelations(
        relations,
        cueContentProvider: { cueStore.content(for: $0) },
        cueContentRevision: cueStore.revision
    )

    #expect(store.snapshot.version == originalVersion + 1)
    #expect(store.snapshot.update == .reload)
    #expect(store.snapshot.row(at: 0)?.primaryCueText == "Changed Excerpt Cue")
}

@MainActor
@Test
func excerptStoreExcludesUnavailableRowsOnlyFromPlaybackScope() {
    let store = ExcerptStore()
    store.setActiveListID(ExcerptListIdentity.defaultListID)
    let relations = [
        ExcerptRelation(
            id: 1,
            listID: ExcerptListIdentity.defaultListID,
            cueID: 101,
            createdAt: "2026-07-21T12:00:00Z"
        ),
        ExcerptRelation(
            id: 2,
            listID: ExcerptListIdentity.defaultListID,
            cueID: 102,
            createdAt: "2026-07-21T12:01:00Z"
        ),
    ]
    let available = Excerpt(
        id: 1,
        subtitlePath: "/tmp/CueSeeker/Series/episode-1.ass",
        subtitleFormat: .ass,
        videoPath: "/tmp/CueSeeker/Series/episode-1.mkv",
        videoName: "episode-1.mkv",
        startMilliseconds: 1_000,
        endMilliseconds: 2_000,
        content: "Available",
        isValid: true,
        createdAt: "2026-06-23T12:00:00Z"
    )
    let unavailable = Excerpt(
        id: 2,
        subtitlePath: "/tmp/CueSeeker/Series/missing.ass",
        subtitleFormat: .ass,
        videoPath: "/tmp/CueSeeker/Series/missing.mkv",
        videoName: "Missing",
        startMilliseconds: 1_000,
        endMilliseconds: 2_000,
        content: "Unavailable",
        isValid: false,
        unavailableReason: .videoMissing,
        createdAt: relations[1].createdAt
    )

    store.installResidentSnapshot(
        ExcerptResidentSnapshot(
            relations: relations,
            resolvedExcerpts: [available, unavailable],
            cueContents: [],
            facetSnapshot: CueFacetSnapshot(
                cueIDs: [101, 102],
                durationFacets: [.oneToUnderThreeSeconds, .oneToUnderThreeSeconds],
                characterFacets: [.oneToTen, .elevenToTwenty],
                languageFacets: [[.japanese], [.unknown]],
                watchStateFacets: [.watching, .unwatched],
                folderFacets: Array(repeating: "/Media", count: ([101, 102]).count)
            )
        ),
        dataRevision: 1
    )
    store.installTableResultExcerptIDs([1, 2])

    #expect(store.tableResultRowCount == 2)
    #expect(store.tableResultExcerptIDs == [1, 2])
    #expect(store.playbackTableResultExcerptIDs == [1])
    #expect(store.residentFacetProjection(
        using: CueFacetFilter(languages: [.japanese])
    ).excerptIDs == [1])

    store.removeExcerptFromCurrentProjection(id: 1)

    #expect(store.residentFacetSnapshot?.distribution.totalCount == 1)
    #expect(store.residentFacetProjection(using: CueFacetFilter()).excerptIDs == [2])
}

@MainActor
@Test
func excerptStoreKeepsTableStateAndRowsForViewRemounts() {
    let store = ExcerptStore()
    store.tableSearchDraft = "tomori"
    let relation = ExcerptRelation(
        id: 1,
        listID: ExcerptListIdentity.defaultListID,
        cueID: 1,
        createdAt: "2026-06-23T12:00:00Z"
    )
    let cue = residentCueContent(cueID: 1, content: "cached excerpt")
    store.tableRowStore.updateResidentExcerptRelations(
        [relation],
        cueContentProvider: { $0 == 1 ? cue : nil }
    )
    store.tableResultRowCount = 37
    store.tableViewportAnchor = TableViewportAnchor(entryID: 1, rowIndex: 0)
    var selection = TableSandboxRowSelectionState()
    selection.toggleAll(rowCount: 1)
    store.tableSelectionState = selection
    store.tableSelectionEntryIDs = [1]
    store.markTableRowsLoaded(totalSavedRowCount: 1)

    #expect(store.tableSearchDraft == "tomori")
    #expect(store.tableHasLoadedInitialPage)
    #expect(store.tableTotalSavedRowCount == 1)
    #expect(store.tableResultRowCount == 37)
    #expect(store.tableViewportAnchor == TableViewportAnchor(entryID: 1, rowIndex: 0))
    #expect(store.tableSelectionState.headerState(rowCount: 1) == .checked)
    #expect(store.tableSelectionEntryIDs == [1])
    #expect(store.tableRowStore.snapshot.row(at: 0)?.cues == "cached excerpt")
}

@MainActor
@Test
func excerptStoreInvalidatesTableRowsWithoutResettingControls() {
    let store = ExcerptStore()
    store.tableSearchDraft = "soyo"
    let relation = ExcerptRelation(
        id: 1,
        listID: ExcerptListIdentity.defaultListID,
        cueID: 1,
        createdAt: "2026-06-23T12:00:00Z"
    )
    let cue = residentCueContent(cueID: 1, content: "old excerpt")
    store.tableRowStore.updateResidentExcerptRelations(
        [relation],
        cueContentProvider: { $0 == 1 ? cue : nil }
    )
    store.tableResultRowCount = 12
    store.markTableRowsLoaded(totalSavedRowCount: 1)

    store.invalidateTableRows()

    #expect(store.tableSearchDraft == "soyo")
    #expect(!store.tableHasLoadedInitialPage)
    #expect(store.tableTotalSavedRowCount == 0)
    #expect(store.tableResultRowCount == 0)
    #expect(store.tableRowStore.snapshot.totalRowCount == 0)
    #expect(store.tableRowStore.snapshot.row(at: 0) == nil)
}

@MainActor
@Test
func tableSandboxRowsSnapshotPrecomputesSelectableCountAndDisplayIndexMapping() {
    let store = TableSandboxRowModelStore()
    #expect(store.snapshot.selectableRowCount == 0)
    #expect(!store.snapshot.hasSelectableRows)
    #expect(store.snapshot.displayIndex(forRow: 0) == nil)

    // All-available search snapshot uses O(1) index + 1 without dictionary allocation.
    let cueStore = CueContentStore()
    let searchResults = (1...3).map { value in
        SubtitleSearchResult(
            cueContent: residentCueContent(cueID: Int64(value), content: "Cue \(value)"),
            searchRank: value - 1
        )
    }
    cueStore.install(searchResults.map(\.cueContent))
    store.updateResidentSearchResults(
        searchResults,
        cueContentProvider: { cueStore.content(for: $0) }
    )
    #expect(store.snapshot.unavailableRows.isEmpty)
    #expect(store.snapshot.selectableRowCount == 3)
    #expect(store.snapshot.hasSelectableRows)
    #expect(store.snapshot.displayIndex(forRow: -1) == nil)
    #expect(store.snapshot.displayIndex(forRow: 0) == 1)
    #expect(store.snapshot.displayIndex(forRow: 2) == 3)
    #expect(store.snapshot.displayIndex(forRow: 3) == nil)

    // Mixed available and unavailable excerpt rows skip unavailable rows in numbering.
    let relations = (1...4).map { value in
        ExcerptRelation(
            id: Int64(value),
            listID: ExcerptListIdentity.defaultListID,
            cueID: Int64(value),
            createdAt: "2026-07-21T12:00:00Z"
        )
    }
    let unavailable1 = Excerpt(
        id: 1,
        subtitlePath: "/tmp/CueSeeker/Series/ep1.ass",
        subtitleFormat: .ass,
        videoPath: "/tmp/CueSeeker/Series/ep1.mkv",
        videoName: "ep1.mkv",
        startMilliseconds: 1_000,
        endMilliseconds: 2_000,
        content: "Missing 1",
        isValid: false,
        unavailableReason: .videoMissing,
        createdAt: "2026-07-21T12:00:00Z"
    )
    let unavailable3 = Excerpt(
        id: 3,
        subtitlePath: "/tmp/CueSeeker/Series/ep3.ass",
        subtitleFormat: .ass,
        videoPath: "/tmp/CueSeeker/Series/ep3.mkv",
        videoName: "ep3.mkv",
        startMilliseconds: 1_000,
        endMilliseconds: 2_000,
        content: "Missing 3",
        isValid: false,
        unavailableReason: .cueMissing,
        createdAt: "2026-07-21T12:00:00Z"
    )
    store.updateResidentExcerptRelations(
        relations,
        resolvedExcerptsByID: [1: unavailable1, 3: unavailable3],
        cueContentProvider: { cueID in
            (cueID == 2 || cueID == 4)
                ? residentCueContent(cueID: cueID, content: "Available \(cueID)")
                : nil
        }
    )
    #expect(store.snapshot.unavailableRows == [0, 2])
    #expect(store.snapshot.selectableRowCount == 2)
    #expect(store.snapshot.hasSelectableRows)
    #expect(store.snapshot.displayIndex(forRow: 0) == nil)
    #expect(store.snapshot.displayIndex(forRow: 1) == 1)
    #expect(store.snapshot.displayIndex(forRow: 2) == nil)
    #expect(store.snapshot.displayIndex(forRow: 3) == 2)
    #expect(store.snapshot.row(at: 1)?.displayIndex == 1)
    #expect(store.snapshot.row(at: 3)?.displayIndex == 2)

    // All-unavailable excerpt snapshot reports zero selectable rows.
    store.updateResidentExcerptRelations(
        [relations[0], relations[2]],
        resolvedExcerptsByID: [1: unavailable1, 3: unavailable3],
        cueContentProvider: { _ in nil }
    )
    #expect(store.snapshot.unavailableRows == [0, 1])
    #expect(store.snapshot.selectableRowCount == 0)
    #expect(!store.snapshot.hasSelectableRows)
    #expect(store.snapshot.displayIndex(forRow: 0) == nil)
    #expect(store.snapshot.displayIndex(forRow: 1) == nil)
}

@MainActor
@Test
func tableSandboxRowModelStoreReusesExcerptsAndRemapsUnavailableRowsOnSortOrderSwitch() {
    let store = TableSandboxRowModelStore()
    let totalCount = 1_200
    let unavailableIDs: Set<Int64> = [50, 900]
    let relations = (1...totalCount).map { value in
        ExcerptRelation(
            id: Int64(value),
            listID: ExcerptListIdentity.defaultListID,
            cueID: Int64(value),
            createdAt: "2026-07-21T12:00:00Z"
        )
    }
    var cueContentsByID: [Int64: CueContent] = [:]
    var resolvedExcerptsByID: [Int64: Excerpt] = [:]
    cueContentsByID.reserveCapacity(totalCount)
    resolvedExcerptsByID.reserveCapacity(totalCount)
    for relation in relations {
        let isUnavailable = unavailableIDs.contains(relation.id)
        let text = isUnavailable ? "Unavailable \(relation.id)" : "Cue \(relation.id)"
        let excerpt = Excerpt(
            id: relation.id,
            subtitlePath: "/tmp/CueSeeker/Series/ep-\(relation.id).ass",
            subtitleFormat: .ass,
            videoPath: "/tmp/CueSeeker/Series/ep-\(relation.id).mkv",
            videoName: "ep-\(relation.id).mkv",
            startMilliseconds: 1_000,
            endMilliseconds: 2_000,
            content: text,
            isValid: !isUnavailable,
            unavailableReason: isUnavailable ? .videoMissing : nil,
            createdAt: relation.createdAt
        )
        resolvedExcerptsByID[relation.id] = excerpt
        if !isUnavailable {
            cueContentsByID[relation.cueID] = residentCueContent(cueID: relation.cueID, content: text)
        }
    }

    store.updateResidentExcerptRelations(
        relations,
        resolvedExcerptsByID: resolvedExcerptsByID,
        cueContentProvider: { cueContentsByID[$0] },
        cueContentRevision: 1
    )
    let initialVersion = store.snapshot.version
    #expect(store.snapshot.totalRowCount == totalCount)
    #expect(store.snapshot.unavailableRows == [49, 899])
    #expect(store.snapshot.selectableRowCount == totalCount - 2)

    let reversedRelations = Array(relations.reversed())
    store.updateResidentExcerptRelations(
        reversedRelations,
        resolvedExcerptsByID: resolvedExcerptsByID,
        cueContentProvider: { cueContentsByID[$0] },
        cueContentRevision: 1
    )
    #expect(store.snapshot.version == initialVersion + 1)
    #expect(store.snapshot.update == .reload)
    #expect(store.snapshot.totalRowCount == totalCount)
    #expect(store.snapshot.row(at: 0)?.id == totalCount)
    #expect(store.snapshot.row(at: totalCount - 1)?.id == 1)
    #expect(store.snapshot.excerpt(entryID: totalCount)?.content == "Cue \(totalCount)")
    #expect(store.snapshot.excerpt(entryID: 50)?.unavailableReason == .videoMissing)
    #expect(store.snapshot.rowIndex(entryID: 900) == 300)
    #expect(store.snapshot.rowIndex(entryID: 50) == 1_150)
    #expect(store.snapshot.unavailableRows == [300, 1_150])
    #expect(store.snapshot.displayIndex(forRow: 300) == nil)
    #expect(store.snapshot.displayIndex(forRow: 301) == 301)

    // Reapplying identical relation order and excerpt map produces no redundant snapshot reload.
    store.updateResidentExcerptRelations(
        reversedRelations,
        resolvedExcerptsByID: resolvedExcerptsByID,
        cueContentProvider: { cueContentsByID[$0] },
        cueContentRevision: 1
    )
    #expect(store.snapshot.version == initialVersion + 1)

    store.removeResidentExcerpts(ids: [50, Int64(totalCount)])
    #expect(store.snapshot.totalRowCount == totalCount - 2)
    #expect(store.snapshot.excerpt(entryID: 50) == nil)
    #expect(store.snapshot.excerpt(entryID: totalCount) == nil)
    #expect(store.snapshot.rowIndex(entryID: 900) == 299)
    #expect(store.snapshot.unavailableRows == [299])
    #expect(store.snapshot.selectableRowCount == totalCount - 3)
}

private func residentCueContent(cueID: Int64, content: String) -> CueContent {
    CueContent(
        cueID: cueID,
        cueGroupID: cueID,
        cueEventIndex: Int(cueID),
        cueDisplayOrder: Int(cueID),
        primaryGroupIndex: 0,
        subtitlePath: "/tmp/CueSeeker/Series/episode-\(cueID).ass",
        subtitleFormat: .ass,
        videoPath: "/tmp/CueSeeker/Series/episode-\(cueID).mkv",
        videoName: "episode-\(cueID).mkv",
        displayTitle: "Episode \(cueID)",
        timeRange: "00:01 - 00:02",
        startMilliseconds: 1_000,
        endMilliseconds: 2_000,
        content: content,
        cueLines: [content],
        cueGroupLines: [content],
        languages: [.japanese],
    )
}
