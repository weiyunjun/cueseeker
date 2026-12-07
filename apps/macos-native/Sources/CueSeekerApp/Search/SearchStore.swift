import Combine
import Foundation
import CueSeekerCore

struct SearchIndexedCueMutationToken: Equatable {
    let generation: UInt64
}

enum SearchReappearanceRefreshMode: Equatable {
    case none
    case pruneRemovedItems
    case rerunSearch

    func merging(
        _ other: SearchReappearanceRefreshMode
    ) -> SearchReappearanceRefreshMode {
        switch (self, other) {
        case (.rerunSearch, _), (_, .rerunSearch):
            return .rerunSearch
        case (.pruneRemovedItems, _), (_, .pruneRemovedItems):
            return .pruneRemovedItems
        case (.none, .none):
            return .none
        }
    }
}

enum SearchTableProjectionSource: Equatable {
    case residentSearch(revision: UInt64)
}

struct SearchStorePrebuiltCompletion: Sendable {
    let cueIDs: [Int64]
    let contentByCueID: [Int64: CueContent]
    let rankByCueID: [Int64: Int]
    let facetDistribution: CueFacetDistribution?
}

@MainActor
final class SearchStore: ObservableObject {
    nonisolated static let searchNavigationPanelRadius = 120

    private let cueContentStore: CueContentStore
    private var cueContentChangesCancellable: AnyCancellable?
    let databaseURL: URL?
    private var _database: SearchDatabase?
    private let allowsLazyDatabaseOpen: Bool
    var database: SearchDatabase? {
        if _database == nil, allowsLazyDatabaseOpen, let databaseURL { _database = try? SearchDatabase(path: databaseURL) }
        return _database
    }
    private(set) var searchTask: Task<Void, Never>?
    private(set) var navigationTask: Task<Void, Never>?
    private(set) var resultListGeneration: UInt64 = 0
    private(set) var folderScopeGeneration: UInt64 = 0
    private(set) var folderScopePaths: [String] = []
    private(set) var loadedGlobalResultCount = 0
    private(set) var nextGlobalCursor: SubtitleSearchCursor?
    private var isTableProjectionResponseActive = true
    private var pendingCueContentChange: CueContentStoreChange?
    private(set) var loadedSearchResultCueIDs: [Int64] = []
    private(set) var searchRankByCueID: [Int64: Int] = [:]
    private(set) var tableProjectionRevision: UInt64 = 0
    let tableRowStore: TableSandboxRowModelStore
    private(set) var tableProjectionSource: SearchTableProjectionSource?
    private var indexedCueMutationGeneration: UInt64 = 0
    private var activeIndexedCueMutationGeneration: UInt64?
    var externalRetainedCueIDsProvider: (() -> Set<Int64>)?
    var onLoadNextSearchPage: ((_ query: String, _ cursor: SubtitleSearchCursor) -> Void)?

    @Published private(set) var indexedCueDataRevision: UInt64 = 0
    @Published private(set) var searchQuery = ""
    private(set) var searchStatus: SearchStatus = .idle
    private(set) var searchResultCueIDs: [Int64] = []
    private(set) var searchResultTotalCount = 0
    private(set) var searchFileSummaries: [SubtitleSearchFileSummary] = []
    private(set) var searchCountState: SubtitleSearchCountState = .exact
    private(set) var searchKnownResultCount = 0
    private(set) var searchKnownFileCount = 0
    private(set) var hasMoreSearchResults = false
    @Published private(set) var resultRevision: UInt64 = 0
    private(set) var isPlaybackPruningActive = false
    var isCountOnlySearchSnapshot = false
    private(set) var searchSnapshotMutationRevision: UInt64 = 0
    private(set) var pendingReappearanceRefreshMode: SearchReappearanceRefreshMode = .none
    @Published private(set) var activeFilterSet = SubtitleSearchFilterSet()
    /// Every match of the query with its facet values, in display order, once
    /// the search has completed. The option counts are derived from it with
    /// the usual rule; it is dropped with the result list.
    @Published private(set) var searchFacetSnapshot: CueFacetSnapshot?
    @Published private(set) var emptySearchFacetDistribution: CueFacetDistribution?
    @Published private(set) var searchFacetFilter = CueFacetFilter()
    @Published private(set) var searchSortOrder: SearchSortOrder = .default
    /// The four option-count cards for the current filter: each card ignores its
    /// own selections and applies the other three.
    @Published private(set) var searchFacetDistribution: CueFacetDistribution?
    private(set) var searchNavigationSnapshot: SearchNavigationSnapshot?
    private(set) var selectedSearchResult: SubtitleSearchResult?
    var tableViewportAnchor: TableViewportAnchor?
    var tableSelectionState = TableSandboxRowSelectionState()
    var tableSelectionEntryIDs: [Int] = []

    init(
        cueContentStore: CueContentStore? = nil,
        databaseURL: URL? = nil,
        database: SearchDatabase? = nil,
        allowsLazyDatabaseOpen: Bool = false
    ) {
        let resolvedCueContentStore = cueContentStore ?? CueContentStore()
        self.cueContentStore = resolvedCueContentStore
        self.databaseURL = databaseURL
        self._database = database
        self.allowsLazyDatabaseOpen = allowsLazyDatabaseOpen
        if let database {
            emptySearchFacetDistribution = try? database.cueFacetDistribution()
        }
        tableRowStore = TableSandboxRowModelStore()
        cueContentChangesCancellable = resolvedCueContentStore.changes.sink {
            [weak self] change in
            self?.receiveCueContentChange(change)
        }
    }

    var loadedSearchResultCount: Int {
        loadedSearchResultCueIDs.count
    }

    func loadedSearchResult(forCueID cueID: Int64, fallbackRank: Int? = nil) -> SubtitleSearchResult? {
        guard let cueContent = cueContentStore.content(for: cueID) else {
            return nil
        }
        return SubtitleSearchResult(
            cueContent: cueContent,
            searchRank: searchRankByCueID[cueID] ?? fallbackRank ?? 0
        )
    }

    func loadedSearchResult(at index: Int) -> SubtitleSearchResult? {
        guard loadedSearchResultCueIDs.indices.contains(index) else {
            return nil
        }
        return loadedSearchResult(
            forCueID: loadedSearchResultCueIDs[index],
            fallbackRank: index
        )
    }

    func loadedSearchResultIndex(forCueID cueID: Int64) -> Int? {
        if let rank = searchRankByCueID[cueID],
           loadedSearchResultCueIDs.indices.contains(rank),
           loadedSearchResultCueIDs[rank] == cueID {
            return rank
        }
        return loadedSearchResultCueIDs.firstIndex(of: cueID)
    }

    var searchResults: [SubtitleSearchResult] {
        loadedSearchResultCueIDs.compactMap { cueID in
            loadedSearchResult(forCueID: cueID)
        }
    }

    func exactSearchResultTotalCount(matchingQuery query: String? = nil) -> Int? {
        let trimmedQuery = searchQuery.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmedQuery.isEmpty else {
            return nil
        }
        if let query {
            let requestedQuery = query.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            guard !requestedQuery.isEmpty, requestedQuery == trimmedQuery else {
                return nil
            }
        }
        guard searchStatus == .completed,
              searchCountState == .exact
        else {
            return nil
        }
        return max(searchResultTotalCount, loadedSearchResultCueIDs.count)
    }

    var displayedSearchFacetDistribution: CueFacetDistribution {
        guard !searchQuery.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).isEmpty else {
            return .zero
        }
        return searchFacetDistribution ?? .zero
    }

    var isDatabaseAvailable: Bool {
        database != nil
    }

    private func setLoadedSearchResults(
        _ results: [SubtitleSearchResult],
        orderedCueIDs: [Int64]? = nil
    ) {
        cueContentStore.install(results.map(\.cueContent), publishesChange: false)
        let nextCueIDs = results.map(\.entryID)
        let nextRanks = Dictionary(uniqueKeysWithValues: results.map {
            ($0.entryID, $0.searchRank)
        })
        let projectionChanged = loadedSearchResultCueIDs != nextCueIDs
            || searchRankByCueID != nextRanks
        loadedSearchResultCueIDs = nextCueIDs
        searchRankByCueID = nextRanks
        if projectionChanged {
            tableProjectionRevision &+= 1
        }

        if let orderedCueIDs {
            searchResultCueIDs = orderedCueIDs
        } else if results.isEmpty {
            searchResultCueIDs = []
        } else if searchResultCueIDs.isEmpty
                    || !Set(loadedSearchResultCueIDs).isSubset(
                        of: Set(searchResultCueIDs)
                    ) {
            searchResultCueIDs = loadedSearchResultCueIDs
        }

        if case .residentSearch = tableProjectionSource {
            activateResidentSearchTableProjection()
        }
    }

    /// Adds results whose first rank is `offset`. Rows already loaded at those
    /// ranks are kept when they are the same cues and only the rest is appended;
    /// otherwise the loaded rows from `offset` on are replaced. Results that
    /// would leave a gap after the loaded rows are ignored.
    private func mergeLoadedSearchResults(
        _ results: [SubtitleSearchResult],
        startingAt offset: Int
    ) {
        let loadedCount = loadedSearchResultCueIDs.count
        guard offset >= 0, offset <= loadedCount else {
            return
        }
        let overlap = loadedCount - offset
        let overlapMatches = overlap <= results.count
            && results.prefix(overlap).map(\.entryID)
                .elementsEqual(loadedSearchResultCueIDs[offset...])
        if offset == 0 && !overlapMatches {
            setLoadedSearchResults(results)
            return
        }
        let skip = overlapMatches ? overlap : 0
        if !overlapMatches {
            for cueID in loadedSearchResultCueIDs[offset...] {
                searchRankByCueID.removeValue(forKey: cueID)
            }
            loadedSearchResultCueIDs.removeSubrange(offset...)
        }
        let newResults = results.dropFirst(skip)
        guard !newResults.isEmpty else {
            return
        }
        cueContentStore.install(newResults.map(\.cueContent), publishesChange: false)
        loadedSearchResultCueIDs.append(contentsOf: newResults.map(\.entryID))
        for result in newResults {
            searchRankByCueID[result.entryID] = result.searchRank
        }
        tableProjectionRevision &+= 1
        if case .residentSearch = tableProjectionSource {
            activateResidentSearchTableProjection()
        }
    }

    func cacheHydratedResults(_ results: [SubtitleSearchResult]) {
        cueContentStore.install(results.map(\.cueContent), publishesChange: false)
    }

    func cachedCueContent(for cueID: Int64) -> CueContent? {
        cueContentStore.content(for: cueID)
    }

    @discardableResult
    func reclaimUnusedCueContent() -> Int {
        guard cueContentStore.count > 0 else {
            return 0
        }
        return cueContentStore.reclaimUnused(retaining: retainedCueIDs())
    }

    private func retainedCueIDs() -> Set<Int64> {
        var retained = externalRetainedCueIDsProvider?() ?? []
        let searchCount = max(loadedSearchResultCueIDs.count, searchResultCueIDs.count)
        let facetCount = searchFacetSnapshot?.cueIDs.count ?? 0
        retained.reserveCapacity(retained.count + max(searchCount, facetCount) + 1)
        retained.formUnion(loadedSearchResultCueIDs)
        retained.formUnion(searchResultCueIDs)
        if let facetCueIDs = searchFacetSnapshot?.cueIDs {
            retained.formUnion(facetCueIDs)
        }
        if let selectedCueID = selectedSearchResult?.entryID {
            retained.insert(selectedCueID)
        }
        return retained
    }

    var cachedCueContentRevision: UInt64 {
        cueContentStore.revision
    }

    func activateResidentSearchTableProjection() {
        setTableProjectionSource(.residentSearch(revision: tableProjectionRevision))
        guard isTableProjectionResponseActive else {
            return
        }
        synchronizeResidentSearchTableProjection()
    }

    /// Stores the filter the next search runs with. Returns whether it changed;
    /// a changed selection drops the counts, and the next search produces them
    /// again.
    @discardableResult
    func updateSearchFacetFilter(_ filter: CueFacetFilter) -> Bool {
        let filter = normalizedFacetFilter(filter)
        guard searchFacetFilter != filter else { return false }
        searchFacetFilter = filter
        setSearchFacetSnapshot(nil)
        return true
    }

    @discardableResult
    func updateSearchSortOrder(_ sortOrder: SearchSortOrder) -> Bool {
        guard searchSortOrder != sortOrder else { return false }
        searchSortOrder = sortOrder
        return true
    }

    /// A Folder selection that leaves out every listed folder is no
    /// selection. The listed folders are the library's, known once the
    /// database is; Search and every Excerpt list share them.
    func normalizedFacetFilter(_ filter: CueFacetFilter) -> CueFacetFilter {
        guard let distribution = emptySearchFacetDistribution else { return filter }
        return filter.normalizingFolders(listed: distribution.folderCounts.keys)
    }

    private func refreshSearchFacetDistribution() {
        guard let searchFacetSnapshot else {
            searchFacetDistribution = nil
            return
        }
        searchFacetDistribution = searchFacetSnapshot.filteredCueIDs(
            using: searchFacetFilter,
            sortOrder: searchSortOrder,
            limit: searchFacetSnapshot.cueIDs.count
        ).distribution
    }

    func setSearchFacetSnapshot(
        _ snapshot: CueFacetSnapshot?,
        precomputedDistribution: CueFacetDistribution? = nil
    ) {
        searchFacetSnapshot = snapshot
        if snapshot != nil, let precomputedDistribution {
            searchFacetDistribution = precomputedDistribution
            return
        }
        refreshSearchFacetDistribution()
    }

    /// Requirement 4.4: once the search has completed, a changed selection is
    /// answered from the snapshot instead of a new search. The selection and a
    /// new result list generation take effect at once; the result, the
    /// snapshot's matching rows in display order with the counts by the usual
    /// rule, is installed whole once every row's contents are in memory.
    /// Returns the projection, or nil when a search is needed instead.
    func projectSearchFacetFilter(
        _ filter: CueFacetFilter,
        sortOrder: SearchSortOrder? = nil
    ) -> (cueIDs: [Int64], distribution: CueFacetDistribution)? {
        let filter = normalizedFacetFilter(filter)
        let resolvedSortOrder = sortOrder ?? searchSortOrder
        guard searchFacetFilter != filter
                || resultFacetFilter != filter
                || searchSortOrder != resolvedSortOrder
                || resultSortOrder != resolvedSortOrder,
              let snapshot = searchFacetSnapshot
        else {
            return nil
        }
        searchFacetFilter = filter
        resultFacetFilter = filter
        searchSortOrder = resolvedSortOrder
        resultSortOrder = resolvedSortOrder
        cancelQueryTasks()
        advanceResultListGeneration()
        let projection = snapshot.filteredCueIDs(
            using: filter,
            sortOrder: resolvedSortOrder,
            limit: snapshot.cueIDs.count
        )
        return (projection.cueIDs, projection.distribution)
    }

    /// Installs a projected result whole: every row, the total and the counts.
    /// Returns false when the result list has moved on or a row's contents are
    /// not in memory.
    @discardableResult
    func commitProjectedSearchResult(
        cueIDs: [Int64],
        distribution: CueFacetDistribution,
        generation: UInt64
    ) -> Bool {
        guard generation == resultListGeneration,
              let contents = cueContentStore.contents(for: cueIDs)
        else {
            return false
        }
        searchFacetDistribution = distribution
        replaceResultState(
            results: contents.enumerated().map { rank, content in
                SubtitleSearchResult(cueContent: content, searchRank: rank)
            },
            orderedCueIDs: cueIDs,
            status: .completed,
            totalCount: cueIDs.count,
            fileSummaries: searchFileSummaries,
            countState: .exact,
            knownResultCount: cueIDs.count,
            knownFileCount: searchKnownFileCount,
            hasMore: false
        )
        return true
    }

    func setTableProjectionResponseActive(_ isActive: Bool) {
        guard isTableProjectionResponseActive != isActive else {
            return
        }
        isTableProjectionResponseActive = isActive
        guard isActive else {
            return
        }
        if let pendingCueContentChange {
            self.pendingCueContentChange = nil
            refreshReferencedCueContent(pendingCueContentChange)
        }
        if case .residentSearch = tableProjectionSource {
            synchronizeResidentSearchTableProjection()
        }
    }

    private func synchronizeResidentSearchTableProjection() {
        tableRowStore.updateResidentSearchReferences(
            cueIDs: loadedSearchResultCueIDs,
            ranksByCueID: searchRankByCueID,
            cueContentProvider: { [cueContentStore] cueID in
                cueContentStore.content(for: cueID)
            },
            cueContentRevision: cueContentStore.revision,
            sourceRevision: tableProjectionRevision
        )
    }

    private func receiveCueContentChange(_ change: CueContentStoreChange) {
        guard isTableProjectionResponseActive else {
            pendingCueContentChange = pendingCueContentChange?.merging(change)
                ?? change
            return
        }
        refreshReferencedCueContent(change)
    }

    private func refreshReferencedCueContent(_ change: CueContentStoreChange) {
        tableRowStore.refreshReferencedCueContent(change)
    }

    func clearTableProjectionSource() {
        setTableProjectionSource(nil)
    }

    @discardableResult
    func beginIndexedCueDataMutation() -> SearchIndexedCueMutationToken {
        indexedCueMutationGeneration &+= 1
        let token = SearchIndexedCueMutationToken(
            generation: indexedCueMutationGeneration
        )
        activeIndexedCueMutationGeneration = token.generation
        if case .residentSearch = tableProjectionSource {
            return token
        }
        setTableProjectionSource(nil)
        tableRowStore.updateResidentSearchReferences(
            cueIDs: [],
            ranksByCueID: [:],
            cueContentProvider: { [cueContentStore] cueID in
                cueContentStore.content(for: cueID)
            },
            cueContentRevision: cueContentStore.revision
        )
        return token
    }

    @discardableResult
    func completeIndexedCueDataMutation(
        _ token: SearchIndexedCueMutationToken,
        refreshMode: SearchReappearanceRefreshMode = .pruneRemovedItems,
        didMutateIndexedContent: Bool = true
    ) -> Bool {
        guard token.generation == activeIndexedCueMutationGeneration else {
            return false
        }
        activeIndexedCueMutationGeneration = nil
        guard didMutateIndexedContent else {
            return true
        }
        reloadEmptySearchFacetDistribution()
        indexedCueDataRevision &+= 1
        markPendingReappearanceRefresh(refreshMode)
        return true
    }

    func markPendingReappearanceRefresh(_ mode: SearchReappearanceRefreshMode) {
        pendingReappearanceRefreshMode = pendingReappearanceRefreshMode.merging(mode)
    }

    func consumePendingReappearanceRefresh() -> SearchReappearanceRefreshMode {
        let mode = pendingReappearanceRefreshMode
        pendingReappearanceRefreshMode = .none
        return mode
    }

    func clearPendingReappearanceRefresh() {
        pendingReappearanceRefreshMode = .none
    }

    func ensureEmptySearchFacetDistributionLoaded() {
        if emptySearchFacetDistribution == nil { reloadEmptySearchFacetDistribution() }
    }

    func reloadEmptySearchFacetDistribution() {
        emptySearchFacetDistribution = try? database?.cueFacetDistribution()
        // Folders may have gone with the indexed content.
        searchFacetFilter = normalizedFacetFilter(searchFacetFilter)
    }

    private func setTableProjectionSource(_ source: SearchTableProjectionSource?) {
        guard tableProjectionSource != source else {
            return
        }
        tableProjectionSource = source
    }

    private(set) var resultFilterSet = SubtitleSearchFilterSet()
    /// The facet filter the current result list was searched with.
    private(set) var resultFacetFilter = CueFacetFilter()
    private(set) var resultSortOrder: SearchSortOrder = .default

    func updateQuery(_ query: String) {
        let normalizedQuery = SearchInputNormalizer.searchQuery(query)
        guard normalizedQuery != searchQuery else { return }
        let trimmedChanged = normalizedQuery.trimmingCharacters(
            in: .whitespacesAndNewlines
        ) != searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        searchQuery = normalizedQuery
        if trimmedChanged {
            tableViewportAnchor = nil
            tableSelectionState = TableSandboxRowSelectionState()
            tableSelectionEntryIDs = []
            setSearchFacetSnapshot(nil)
        }
    }

    func markSearchIdle() {
        commitResultMutation {
            searchStatus = .idle
        }
    }

    func markSearchInProgress() {
        commitResultMutation {
            searchStatus = .searching
        }
    }

    func markSearchCompleted() {
        commitResultMutation {
            searchStatus = .completed
        }
    }

    func markSearchFailed(_ message: String, hasMore: Bool? = nil) {
        commitResultMutation {
            searchStatus = .failed(message)
            if let hasMore {
                hasMoreSearchResults = hasMore
            }
        }
    }

    func updateActiveFilterSet(_ filterSet: SubtitleSearchFilterSet) {
        activeFilterSet = filterSet
    }

    func updateNavigationSnapshot(_ snapshot: SearchNavigationSnapshot?) {
        searchNavigationSnapshot = snapshot
    }

    func selectResult(_ result: SubtitleSearchResult?) {
        selectedSearchResult = result
    }

    @discardableResult
    func prepareSearch(
        appending: Bool,
        filterSet: SubtitleSearchFilterSet
    ) -> UInt64 {
        if !appending {
            pendingReappearanceRefreshMode = .none
            resultListGeneration &+= 1
            resultFilterSet = filterSet
            resultFacetFilter = searchFacetFilter
            resultSortOrder = searchSortOrder
            // The counts belong to the result list: the new search carries its
            // own rows and counts.
            setSearchFacetSnapshot(nil)
        }
        searchTask?.cancel()
        return resultListGeneration
    }

    @discardableResult
    func advanceResultListGeneration() -> UInt64 {
        resultListGeneration &+= 1
        return resultListGeneration
    }

    func replaceSearchTask(_ task: Task<Void, Never>?) {
        searchTask = task
    }

    func replaceNavigationTask(_ task: Task<Void, Never>?) {
        navigationTask = task
    }

    func cancelQueryTasks() {
        searchTask?.cancel()
        searchTask = nil
    }

    func cancelAllSearchTasks() {
        cancelQueryTasks()
        navigationTask?.cancel()
        navigationTask = nil
    }

    func cancelNavigationTask() {
        navigationTask?.cancel()
        navigationTask = nil
    }

    func updateFolderScope(_ folders: [URL]) -> Bool {
        let paths = Self.normalizedFolderPaths(folders)
        guard paths != folderScopePaths else {
            return false
        }
        folderScopePaths = paths
        folderScopeGeneration &+= 1
        cancelNavigationTask()
        return false
    }

    func acceptsFolderScope(
        _ folders: [URL],
        generation: UInt64
    ) -> Bool {
        generation == folderScopeGeneration
            && Self.normalizedFolderPaths(folders) == folderScopePaths
    }

    private static func normalizedFolderPaths(_ folders: [URL]) -> [String] {
        folders.map(\.mediaPath)
    }

    func replaceResultState(
        results: [SubtitleSearchResult],
        orderedCueIDs: [Int64]? = nil,
        status: SearchStatus,
        totalCount: Int,
        fileSummaries: [SubtitleSearchFileSummary],
        countState: SubtitleSearchCountState,
        knownResultCount: Int,
        knownFileCount: Int,
        hasMore: Bool,
        loadedResultCount: Int? = nil,
        nextCursor: SubtitleSearchCursor? = nil
    ) {
        commitResultMutation {
            isCountOnlySearchSnapshot = false
            setLoadedSearchResults(results, orderedCueIDs: orderedCueIDs)
            searchStatus = status
            searchResultTotalCount = totalCount
            searchFileSummaries = fileSummaries
            searchCountState = countState
            searchKnownResultCount = knownResultCount
            searchKnownFileCount = knownFileCount
            hasMoreSearchResults = hasMore
            loadedGlobalResultCount = loadedResultCount ?? results.count
            nextGlobalCursor = nextCursor
        }
    }

    @discardableResult
    func commitVisibleSearchPage(
        _ page: SubtitleSearchPage,
        appending: Bool,
        offset: Int
    ) -> Bool {
        var completesSearch = false
        commitResultMutation {
            isCountOnlySearchSnapshot = false
            let loadedResultCount: Int
            if appending {
                let existingIDs = Set(searchResults.map(\.entryID))
                let combined = searchResults + page.results.filter {
                    !existingIDs.contains($0.entryID)
                }
                setLoadedSearchResults(combined)
                loadedResultCount = max(
                    loadedGlobalResultCount,
                    offset + page.results.count
                )
            } else {
                setLoadedSearchResults(page.results)
                loadedResultCount = page.results.count
            }
            let preserveExactMetadata = appending
                && searchCountState == .exact
                && page.countState != .exact
            if preserveExactMetadata {
                searchKnownResultCount = max(
                    searchKnownResultCount,
                    page.knownResultCount
                )
                searchKnownFileCount = max(
                    searchKnownFileCount,
                    page.knownFileCount
                )
            } else {
                searchResultTotalCount = page.totalCount
                searchFileSummaries = page.fileSummaries
                searchCountState = page.countState
                searchKnownResultCount = page.knownResultCount
                searchKnownFileCount = page.knownFileCount
            }
            if let facetSnapshot = page.facetSnapshot {
                setSearchFacetSnapshot(facetSnapshot)
            }
            hasMoreSearchResults = page.hasMore
            loadedGlobalResultCount = loadedResultCount
            nextGlobalCursor = page.nextCursor
            completesSearch = page.countState == .exact || preserveExactMetadata
            searchStatus = completesSearch ? .completed : .searching
        }
        return completesSearch
    }

    /// Installs the completed result in one change: the rows the scan reported
    /// while it ran, followed by the rows of its page.
    @discardableResult
    func commitExactSearchPage(
        _ page: SubtitleSearchPage,
        reportedResults: [SubtitleSearchResult] = [],
        prebuiltCompletion: SearchStorePrebuiltCompletion? = nil,
        generation: UInt64
    ) -> Bool {
        guard generation == resultListGeneration else {
            return false
        }
        var didReclaimDuringPrebuiltInstall = false
        commitResultMutation {
            isCountOnlySearchSnapshot = false
            let loadedResultCount: Int
            if let prebuiltCompletion,
               !prebuiltCompletion.cueIDs.isEmpty {
                let isUnchangedPrefixOnly = loadedSearchResultCueIDs == prebuiltCompletion.cueIDs
                    && searchRankByCueID.count == prebuiltCompletion.rankByCueID.count
                if !isUnchangedPrefixOnly {
                    var extraRetained = externalRetainedCueIDsProvider?() ?? []
                    if let selectedCueID = selectedSearchResult?.entryID {
                        extraRetained.insert(selectedCueID)
                    }
                    if let facetCueIDs = page.facetSnapshot?.cueIDs,
                       facetCueIDs.count != prebuiltCompletion.cueIDs.count {
                        extraRetained.formUnion(facetCueIDs)
                    }
                    if page.cueIDs.count != prebuiltCompletion.cueIDs.count {
                        extraRetained.formUnion(page.cueIDs)
                    }
                    cueContentStore.installPrebuilt(
                        prebuiltCompletion.contentByCueID,
                        publishesChange: false,
                        reclaimingOutside: extraRetained
                    )
                    didReclaimDuringPrebuiltInstall = true
                    loadedSearchResultCueIDs = prebuiltCompletion.cueIDs
                    searchRankByCueID = prebuiltCompletion.rankByCueID
                    tableProjectionRevision &+= 1
                    if case .residentSearch = tableProjectionSource {
                        activateResidentSearchTableProjection()
                    }
                }
                loadedResultCount = loadedSearchResultCueIDs.count
            } else {
                let results = reportedResults + page.renderableResults
                if !results.isEmpty {
                    mergeLoadedSearchResults(
                        results,
                        startingAt: page.renderableResultsOffset - reportedResults.count
                    )
                    loadedResultCount = loadedSearchResultCueIDs.count
                } else {
                    loadedResultCount = loadedGlobalResultCount
                }
            }
            searchResultCueIDs = page.cueIDs
            let hasMore = loadedResultCount < page.totalCount
            searchResultTotalCount = page.totalCount
            searchFileSummaries = page.fileSummaries
            searchCountState = page.countState
            searchKnownResultCount = page.knownResultCount
            searchKnownFileCount = page.knownFileCount
            hasMoreSearchResults = hasMore
            loadedGlobalResultCount = loadedResultCount
            nextGlobalCursor = hasMore
                ? (nextGlobalCursor
                    ?? SubtitleSearchCursor(offset: loadedResultCount))
                : nil
            if let facetSnapshot = page.facetSnapshot {
                let precomputedDistribution = (
                    searchFacetFilter == resultFacetFilter
                        && searchSortOrder == resultSortOrder
                ) ? prebuiltCompletion?.facetDistribution : nil
                setSearchFacetSnapshot(
                    facetSnapshot,
                    precomputedDistribution: precomputedDistribution
                )
            }
            searchStatus = .completed
            updateSearchSnapshotMutationRevision()
        }
        if !didReclaimDuringPrebuiltInstall {
            reclaimUnusedCueContent()
        }
        return true
    }

    @discardableResult
    func commitCountOnlySearch(
        totalCount: Int,
        generation: UInt64
    ) -> Bool {
        guard generation == resultListGeneration else {
            return false
        }
        let resolvedTotalCount = max(0, totalCount)
        let isUnfilteredZeroMatch = resolvedTotalCount == 0
            && resultFacetFilter.isEmpty
            && searchFacetFilter.isEmpty
        commitResultMutation {
            setLoadedSearchResults([], orderedCueIDs: [])
            isCountOnlySearchSnapshot = !isUnfilteredZeroMatch
            searchResultTotalCount = resolvedTotalCount
            searchFileSummaries = []
            searchCountState = .exact
            searchKnownResultCount = resolvedTotalCount
            searchKnownFileCount = 0
            hasMoreSearchResults = false
            loadedGlobalResultCount = 0
            nextGlobalCursor = nil
            searchNavigationSnapshot = nil
            if isUnfilteredZeroMatch {
                setSearchFacetSnapshot(.empty, precomputedDistribution: .zero)
            }
            searchStatus = .completed
            updateSearchSnapshotMutationRevision()
        }
        reclaimUnusedCueContent()
        pendingReappearanceRefreshMode = isUnfilteredZeroMatch ? .none : .rerunSearch
        return true
    }

    func activatePlaybackPruning() {
        isPlaybackPruningActive = true
    }

    func resetPlaybackPruning() {
        isPlaybackPruningActive = false
    }

    func updateSearchSnapshotMutationRevision() {
        searchSnapshotMutationRevision = indexedCueDataRevision
    }

    var hasMutatedSinceSearchSnapshot: Bool {
        indexedCueDataRevision != searchSnapshotMutationRevision
    }

    @discardableResult
    func pruneInvalidSearchResults(liveCueIDs: Set<Int64>) -> Bool {
        activatePlaybackPruning()
        if pendingReappearanceRefreshMode == .pruneRemovedItems {
            pendingReappearanceRefreshMode = .none
        }
        let previousLoaded = loadedSearchResultCueIDs
        let newLoaded = previousLoaded.filter { liveCueIDs.contains($0) }
        let previousAll = searchResultCueIDs
        let newAll = previousAll.filter { liveCueIDs.contains($0) }
        let snapshotChanged = searchFacetSnapshot.map {
            $0.cueIDs.contains { !liveCueIDs.contains($0) }
        } ?? false

        guard newLoaded.count != previousLoaded.count
            || newAll.count != previousAll.count
            || snapshotChanged
        else {
            return false
        }

        commitResultMutation {
            loadedSearchResultCueIDs = newLoaded
            for cueID in previousLoaded where !liveCueIDs.contains(cueID) {
                searchRankByCueID.removeValue(forKey: cueID)
            }
            searchResultCueIDs = newAll
            searchResultTotalCount = newAll.count
            searchKnownResultCount = newAll.count
            tableProjectionRevision &+= 1

            if let snapshot = searchFacetSnapshot {
                setSearchFacetSnapshot(snapshot.keeping(cueIDs: liveCueIDs))
            }

            if case .residentSearch = tableProjectionSource {
                activateResidentSearchTableProjection()
            }
        }
        return true
    }

    func applyRename(
        _ steps: [LibraryRenameStep],
        databaseURL: URL? = nil
    ) {
        if let distribution = try? database?.cueFacetDistribution() {
            emptySearchFacetDistribution = distribution
        } else {
            emptySearchFacetDistribution = emptySearchFacetDistribution?.rewritingFolderPaths(steps)
        }
        searchFacetFilter = normalizedFacetFilter(
            searchFacetFilter.rewritingFolderPaths(steps)
        )
        resultFacetFilter = normalizedFacetFilter(
            resultFacetFilter.rewritingFolderPaths(steps)
        )
        if let snapshot = searchFacetSnapshot {
            setSearchFacetSnapshot(snapshot.rewritingFolderPaths(steps))
        }
        let resolvedDatabaseURL = databaseURL ?? self.databaseURL
        let cachedCueIDs = cueContentStore.cachedCueIDs
        if let resolvedDatabaseURL,
           !cachedCueIDs.isEmpty,
           let updatedContents = try? CueContentDatabase(path: resolvedDatabaseURL)
               .cueContents(forCueIDs: cachedCueIDs),
           !updatedContents.isEmpty {
            cueContentStore.install(updatedContents)
        }
        if let selected = selectedSearchResult {
            let updatedContent = cueContentStore.content(for: selected.entryID)
                ?? resolvedDatabaseURL.flatMap {
                    try? CueContentDatabase(path: $0).cueContents(forCueIDs: [selected.entryID]).first
                }
            if let updatedContent {
                selectedSearchResult = SubtitleSearchResult(
                    cueContent: updatedContent,
                    searchRank: searchRankByCueID[selected.entryID] ?? selected.searchRank
                )
            }
        }
        commitResultMutation {
            tableProjectionRevision &+= 1
            if case .residentSearch = tableProjectionSource {
                activateResidentSearchTableProjection()
            }
        }
    }

    @discardableResult
    func clearResults() -> Int {
        resetPlaybackPruning()
        pendingReappearanceRefreshMode = .none
        updateSearchSnapshotMutationRevision()
        let releasedRows = isCountOnlySearchSnapshot
            ? max(loadedSearchResultCount, searchResultCueIDs.count)
            : max(
                loadedSearchResultCount,
                searchResultCueIDs.count,
                searchResultTotalCount
            )
        commitResultMutation {
            isCountOnlySearchSnapshot = false
            setLoadedSearchResults([], orderedCueIDs: [])
            searchResultTotalCount = 0
            searchFileSummaries = []
            searchCountState = .exact
            searchKnownResultCount = 0
            searchKnownFileCount = 0
            hasMoreSearchResults = false
            loadedGlobalResultCount = 0
            nextGlobalCursor = nil
            searchNavigationSnapshot = nil
        }
        return releasedRows
    }

    private func commitResultMutation(_ mutation: () -> Void) {
        mutation()
        resultRevision &+= 1
    }

    var isSearching: Bool {
        if case .searching = searchStatus {
            return true
        }
        return false
    }

    var isFacetSnapshotCalculating: Bool {
        !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && searchFacetSnapshot == nil
    }

    var activeFilterSetSignature: String {
        activeFilterSet.cacheSignature
    }

    var resultFilterSetSignature: String {
        resultFilterSet.cacheSignature
    }

}

/// What the Filter dialog shows of Search. The search changes on every row it
/// adds; this changes only when a count, the total or the calculating state
/// does.
struct SearchFacetDialogSearchState: Equatable {
    let isQueryEmpty: Bool
    let searchFilter: CueFacetFilter
    let searchCounts: CueFacetFilterCounts
    /// Every match of the query with its facet values, once the search has
    /// completed.
    let completeSnapshot: CueFacetSnapshot?
    let availableLanguages: [SubtitleLanguageCode]
    let availableFolders: [CueFacetFolderOption]

    @MainActor
    init(_ search: SearchStore) {
        isQueryEmpty = search.searchQuery
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty
        searchFilter = search.searchFacetFilter
        searchCounts = CueFacetFilterCounts(
            distribution: search.displayedSearchFacetDistribution,
            isCalculating: search.isFacetSnapshotCalculating,
            totalCount: search.searchStatus == .completed
                && search.searchCountState == .exact
                ? search.searchResultTotalCount
                : nil
        )
        completeSnapshot = search.searchFacetSnapshot
        availableLanguages = SubtitleLanguageCode.listed(
            emptyDistribution: search.emptySearchFacetDistribution,
            snapshot: search.searchFacetSnapshot
        )
        availableFolders = CueFacetFolderOption.listed(
            emptyDistribution: search.emptySearchFacetDistribution,
            snapshot: search.searchFacetSnapshot,
            selectedRoots: search.folderScopePaths.map(URL.fromMediaPath)
        )
    }

    func counts(for selection: CueFacetFilter) -> CueFacetFilterCounts {
        CueFacetFilterCounts.search(
            selection: selection,
            searchFilter: searchFilter,
            isQueryEmpty: isQueryEmpty,
            searchCounts: searchCounts,
            completeDistribution: { selection in
                completeSnapshot.map { snapshot in
                    snapshot.filteredCueIDs(
                        using: selection,
                        limit: snapshot.cueIDs.count
                    ).distribution
                }
            }
        )
    }
}
