import Foundation
import CueSeekerCore

private struct SearchStorePageLoad: Sendable {
    let page: SubtitleSearchPage
    /// The rows the scan reported batch by batch before its page.
    var reportedResults: [SubtitleSearchResult] = []
    var prebuiltCompletion: SearchStorePrebuiltCompletion?
    let databaseSearchMilliseconds: Double
}

struct TableSandboxSearchHydrationPage: Equatable, Sendable {
    let range: Range<Int>
    let results: [SubtitleSearchResult]
    let totalRowCount: Int
}

/// The rows the scan reports while it runs, collected on its own thread. The
/// first page is taken from them as soon as it is complete; the rest reach the
/// table once, with the completed result.
private final class SearchReportedRows: @unchecked Sendable {
    var results: [SubtitleSearchResult] = []
}

private final class SearchInterruptibleReadHandle: @unchecked Sendable {
    private let lock = NSLock()
    private let database: SearchDatabase
    private var token: UInt64 = 0
    private var isCancelled = false

    init(database: SearchDatabase) {
        self.database = database
    }

    func begin() throws -> UInt64 {
        lock.lock()
        defer { lock.unlock() }
        if isCancelled {
            throw CancellationError()
        }
        let assigned = database.beginInterruptibleRead()
        token = assigned
        return assigned
    }

    func end(_ assigned: UInt64) {
        lock.lock()
        if token == assigned {
            token = 0
        }
        lock.unlock()
        database.endInterruptibleRead(token: assigned)
    }

    func cancel() {
        lock.lock()
        isCancelled = true
        let activeToken = token
        lock.unlock()
        if activeToken != 0 {
            database.interruptRead(token: activeToken)
        }
    }
}

@MainActor
extension SearchStore {
    nonisolated static let searchPageSize = 100
    /// The most rows one read by cue ID asks for, as many as a scan batch.
    static let searchRowReadBatchSize = 5_000
    static let searchPrefetchThreshold = 10
    static let searchInputDebounceNanoseconds: UInt64 = 100_000_000

    func startSearch(
        query: String,
        cursor: SubtitleSearchCursor,
        appending: Bool,
        debounce: Bool,
        folders: [URL],
        languageFilter: SubtitleSearchLanguageFilter,
        watchStateFilter: SubtitleSearchWatchStateFilter,
        databaseIsCompacting: Bool,
        shouldClearSelectionWhenUnavailable: Bool,
        filterSetOverride: SubtitleSearchFilterSet? = nil,
        isContextCurrent: @escaping @MainActor () -> Bool,
        onResultsChanged: @escaping @MainActor (UInt64) -> Void,
        onFirstPageResolved: @escaping @MainActor (SubtitleSearchResult?) -> Bool
    ) {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let pageSize = Self.searchPageSize
        let offset = cursor.offset
        let filterSet = appending
            ? resultFilterSet
            : (filterSetOverride ?? activeFilterSet)
        let filterSignature = filterSet.cacheSignature
        let scopeGeneration = folderScopeGeneration
        let generation = prepareSearch(
            appending: appending,
            filterSet: filterSet
        )
        let facetFilter = resultFacetFilter
        let sortOrder = resultSortOrder

        if !appending {
            resetResultLoadingState()
        }

        guard !trimmedQuery.isEmpty else {
            markSearchIdle()
            reclaimUnusedCueContent()
            _ = onFirstPageResolved(nil)
            return
        }

        guard !folders.isEmpty else {
            markSearchCompleted()
            if shouldClearSelectionWhenUnavailable {
                selectResult(nil)
            }
            reclaimUnusedCueContent()
            _ = onFirstPageResolved(nil)
            return
        }

        markSearchInProgress()

        guard !databaseIsCompacting else {
            markSearchFailed(L("status.compaction_running"))
            _ = onFirstPageResolved(nil)
            return
        }

        guard let database else {
            markSearchFailed(L("status.database_not_initialized"))
            _ = onFirstPageResolved(nil)
            return
        }

        replaceSearchTask(Task { [weak self] in
            guard let self else { return }
            do {
                if debounce {
                    try await Task.sleep(
                        nanoseconds: Self.searchInputDebounceNanoseconds
                    )
                }

                let (firstPages, firstPageContinuation) = AsyncStream.makeStream(
                    of: SearchStorePageLoad.self
                )
                let interruptHandle = SearchInterruptibleReadHandle(database: database)
                // Not `async let`: in release builds Swift 6.1 frees an async let
                // with a result this large out of order, and the runtime aborts
                // the App as the search finishes.
                let scan = Task.detached(priority: .userInitiated) {
                    defer { firstPageContinuation.finish() }
                    let started = Self.timingNow()
                    let interruptToken = try interruptHandle.begin()
                    defer { interruptHandle.end(interruptToken) }
                    guard !appending else {
                        let page = try database.searchVisiblePage(
                            trimmedQuery,
                            limit: pageSize,
                            cursor: cursor,
                            under: folders,
                            languageFilter: languageFilter,
                            watchStateFilter: watchStateFilter,
                            filterSet: filterSet,
                            facetFilter: facetFilter,
                            sortOrder: sortOrder
                        )
                        return SearchStorePageLoad(
                            page: page,
                            databaseSearchMilliseconds:
                                Self.elapsedMilliseconds(since: started)
                        )
                    }
                    // One scan reads every match. Its first page reaches the table
                    // as soon as the scan has found it, and the rest once, with the
                    // completed result.
                    let reportedRows = SearchReportedRows()
                    let page = try database.searchPage(
                        trimmedQuery,
                        limit: pageSize,
                        cursor: .start,
                        under: folders,
                        languageFilter: languageFilter,
                        watchStateFilter: watchStateFilter,
                        filterSet: filterSet,
                        facetFilter: facetFilter,
                        sortOrder: sortOrder,
                        progress: { progress in
                            let hadFirstPage = reportedRows.results.count >= pageSize
                            reportedRows.results += progress.results
                            guard !hadFirstPage, reportedRows.results.count >= pageSize else {
                                return
                            }
                            firstPageContinuation.yield(SearchStorePageLoad(
                                page: SubtitleSearchPage(
                                    results: Array(reportedRows.results.prefix(pageSize)),
                                    totalCount: pageSize,
                                    fileSummaries: progress.fileSummaries,
                                    countSnapshot: .exactProgress(
                                        knownResultCount: pageSize,
                                        knownFileCount: progress.knownFileCount
                                    ),
                                    nextCursor: SubtitleSearchCursor(offset: pageSize),
                                    pageMode: .visibleWindow
                                ),
                                databaseSearchMilliseconds:
                                    Self.elapsedMilliseconds(since: started)
                            ))
                        }
                    )
                    let facetDistribution = page.facetSnapshot?.filteredCueIDs(
                        using: facetFilter,
                        sortOrder: sortOrder,
                        limit: page.facetSnapshot?.cueIDs.count ?? 0
                    ).distribution
                    let prebuiltCompletion: SearchStorePrebuiltCompletion?
                    let remainingReportedResults: [SubtitleSearchResult]
                    if page.renderableResultsOffset == reportedRows.results.count {
                        let totalLoaded = reportedRows.results.count + page.renderableResults.count
                        var cueIDs: [Int64] = []
                        cueIDs.reserveCapacity(totalLoaded)
                        var contentByCueID: [Int64: CueContent] = [:]
                        contentByCueID.reserveCapacity(totalLoaded)
                        var rankByCueID: [Int64: Int] = [:]
                        rankByCueID.reserveCapacity(totalLoaded)
                        for result in reportedRows.results {
                            let cueID = result.entryID
                            cueIDs.append(cueID)
                            contentByCueID[cueID] = result.cueContent
                            rankByCueID[cueID] = result.searchRank
                        }
                        for result in page.renderableResults {
                            let cueID = result.entryID
                            cueIDs.append(cueID)
                            contentByCueID[cueID] = result.cueContent
                            rankByCueID[cueID] = result.searchRank
                        }
                        reportedRows.results.removeAll()
                        prebuiltCompletion = SearchStorePrebuiltCompletion(
                            cueIDs: cueIDs,
                            contentByCueID: contentByCueID,
                            rankByCueID: rankByCueID,
                            facetDistribution: facetDistribution
                        )
                        remainingReportedResults = []
                    } else {
                        prebuiltCompletion = facetDistribution.map {
                            SearchStorePrebuiltCompletion(
                                cueIDs: [],
                                contentByCueID: [:],
                                rankByCueID: [:],
                                facetDistribution: $0
                            )
                        }
                        remainingReportedResults = reportedRows.results
                    }
                    return SearchStorePageLoad(
                        page: page,
                        reportedResults: remainingReportedResults,
                        prebuiltCompletion: prebuiltCompletion,
                        databaseSearchMilliseconds:
                            Self.elapsedMilliseconds(since: started)
                    )
                }

                @MainActor func isCurrent() -> Bool {
                    generation == self.resultListGeneration
                        && self.searchQuery.trimmingCharacters(
                            in: .whitespacesAndNewlines
                        ) == trimmedQuery
                        && self.resultFilterSetSignature == filterSignature
                        && isContextCurrent()
                }

                var publishedFirstPage = false
                let pageLoad = try await withTaskCancellationHandler {
                    for await firstPage in firstPages where isCurrent() {
                        self.commitVisibleSearchPage(firstPage.page, appending: false, offset: 0)
                        onResultsChanged(generation)
                        publishedFirstPage = true
                        _ = onFirstPageResolved(firstPage.page.results.first)
                    }
                    return try await scan.value
                } onCancel: {
                    interruptHandle.cancel()
                    firstPageContinuation.finish()
                    scan.cancel()
                }
                let page = pageLoad.page

                guard !Task.isCancelled else {
                    return
                }
                guard isCurrent() else {
                    return
                }

                if appending {
                    self.commitVisibleSearchPage(page, appending: true, offset: offset)
                } else {
                    self.commitExactSearchPage(
                        page,
                        reportedResults: pageLoad.reportedResults,
                        prebuiltCompletion: pageLoad.prebuiltCompletion,
                        generation: generation
                    )
                }
                onResultsChanged(generation)

                if appending {
                    AppLogger.shared.debug(
                        .search,
                        "Search page loaded",
                        fields: [
                            AppLogger.queryLogField(value: trimmedQuery),
                            ("offset", "\(offset)"),
                            ("loaded", "\(self.loadedSearchResultCueIDs.count)"),
                            ("total", "\(self.searchResultTotalCount)"),
                            ("db_ms", String(format: "%.1f", pageLoad.databaseSearchMilliseconds))
                        ]
                    )
                } else {
                    AppLogger.shared.info(
                        .search,
                        "Search completed",
                        fields: [
                            AppLogger.queryLogField(value: trimmedQuery),
                            ("results", "\(self.searchResultTotalCount)"),
                            ("files", "\(self.searchFileSummaries.count)"),
                            ("sort", sortOrder.rawValue),
                            ("filtered", "\(!facetFilter.isEmpty)"),
                            ("db_ms", String(format: "%.1f", pageLoad.databaseSearchMilliseconds))
                        ]
                    )
                }

                if !publishedFirstPage {
                    _ = onFirstPageResolved(page.results.first)
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled,
                      self.acceptsFolderScope(
                        folders,
                        generation: scopeGeneration
                      )
                else {
                    return
                }
                if !appending {
                    self.resetResultLoadingState()
                }
                let message = String(describing: error)
                self.markSearchFailed(message, hasMore: false)
                AppLogger.shared.error(
                    .search,
                    "Search failed",
                    fields: [
                        AppLogger.queryLogField(value: trimmedQuery),
                        ("error", message)
                    ]
                )
                _ = onFirstPageResolved(nil)
            }
        })
    }

    func startCountOnlySearch(
        query: String,
        debounce: Bool,
        folders: [URL],
        languageFilter: SubtitleSearchLanguageFilter,
        watchStateFilter: SubtitleSearchWatchStateFilter,
        databaseIsCompacting: Bool,
        shouldClearSelectionWhenUnavailable: Bool,
        filterSetOverride: SubtitleSearchFilterSet? = nil,
        isContextCurrent: @escaping @MainActor () -> Bool
    ) {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filterSet = filterSetOverride ?? activeFilterSet
        let filterSignature = filterSet.cacheSignature
        let scopeGeneration = folderScopeGeneration
        let generation = prepareSearch(
            appending: false,
            filterSet: filterSet
        )
        let facetFilter = resultFacetFilter

        resetResultLoadingState()

        guard !trimmedQuery.isEmpty else {
            markSearchIdle()
            reclaimUnusedCueContent()
            return
        }

        guard !folders.isEmpty else {
            markSearchCompleted()
            if shouldClearSelectionWhenUnavailable {
                selectResult(nil)
            }
            reclaimUnusedCueContent()
            return
        }

        isCountOnlySearchSnapshot = true
        markPendingReappearanceRefresh(.rerunSearch)
        markSearchInProgress()

        guard !databaseIsCompacting else {
            markSearchFailed(L("status.compaction_running"), hasMore: false)
            return
        }

        guard let database else {
            markSearchFailed(L("status.database_not_initialized"), hasMore: false)
            return
        }

        replaceSearchTask(Task { [weak self] in
            guard let self else { return }
            do {
                if debounce {
                    try await Task.sleep(
                        nanoseconds: Self.searchInputDebounceNanoseconds
                    )
                }
                let interruptHandle = SearchInterruptibleReadHandle(database: database)
                let scan = Task.detached(priority: .userInitiated) {
                    let started = Self.timingNow()
                    let interruptToken = try interruptHandle.begin()
                    defer { interruptHandle.end(interruptToken) }
                    let totalCount = try database.searchResultCount(
                        trimmedQuery,
                        under: folders,
                        languageFilter: languageFilter,
                        watchStateFilter: watchStateFilter,
                        filterSet: filterSet,
                        facetFilter: facetFilter
                    )
                    let elapsedMs = Self.elapsedMilliseconds(since: started)
                    return (totalCount: totalCount, databaseSearchMilliseconds: elapsedMs)
                }

                let result = try await withTaskCancellationHandler {
                    try await scan.value
                } onCancel: {
                    interruptHandle.cancel()
                    scan.cancel()
                }

                guard !Task.isCancelled,
                      generation == self.resultListGeneration,
                      self.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines) == trimmedQuery,
                      self.resultFilterSetSignature == filterSignature,
                      isContextCurrent()
                else {
                    return
                }

                self.commitCountOnlySearch(
                    totalCount: result.totalCount,
                    generation: generation
                )
                AppLogger.shared.info(
                    .search,
                    "Search count completed",
                    fields: [
                        AppLogger.queryLogField(value: trimmedQuery),
                        ("results", "\(result.totalCount)"),
                        ("filtered", "\(!facetFilter.isEmpty)"),
                        ("db_ms", String(format: "%.1f", result.databaseSearchMilliseconds))
                    ]
                )
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled,
                      self.acceptsFolderScope(folders, generation: scopeGeneration)
                else {
                    return
                }
                self.resetResultLoadingState()
                let message = String(describing: error)
                self.markSearchFailed(message, hasMore: false)
            }
        })
    }

    /// Requirement 4.4: answers a changed selection from the completed result's
    /// snapshot and hands the table the whole result at once. The rows whose
    /// contents are not in memory, the matches outside the old selection, are
    /// read by cue ID first. Returns false when the search has not completed,
    /// in which case a search must run.
    func applyProjectedFacetFilter(
        _ filter: CueFacetFilter,
        sortOrder: SearchSortOrder? = nil,
        folders: [URL],
        languageFilter: SubtitleSearchLanguageFilter,
        watchStateFilter: SubtitleSearchWatchStateFilter,
        onResultsChanged: @escaping @MainActor (UInt64) -> Void
    ) -> Bool {
        let normalizedFilter = normalizedFacetFilter(filter)
        let resolvedSortOrder = sortOrder ?? searchSortOrder
        guard (searchFacetFilter != normalizedFilter
                || resultFacetFilter != normalizedFilter
                || searchSortOrder != resolvedSortOrder
                || resultSortOrder != resolvedSortOrder),
              searchFacetSnapshot != nil
        else {
            return false
        }
        let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let projection = projectSearchFacetFilter(
            filter,
            sortOrder: resolvedSortOrder
        ) else {
            return false
        }
        let generation = resultListGeneration
        let started = Self.timingNow()
        let missingCueIDs = projection.cueIDs.filter { cachedCueContent(for: $0) == nil }

        func commit() {
            guard commitProjectedSearchResult(
                cueIDs: projection.cueIDs,
                distribution: projection.distribution,
                generation: generation
            ) else {
                return
            }
            onResultsChanged(generation)
            let elapsedMs = Self.elapsedMilliseconds(since: started)
            AppLogger.shared.info(
                .search,
                "Search filter/sort applied",
                fields: [
                    AppLogger.queryLogField(value: trimmedQuery),
                    ("results", "\(searchResultTotalCount)"),
                    ("files", "\(searchFileSummaries.count)"),
                    ("sort", resolvedSortOrder.rawValue),
                    ("filtered", "\(!normalizedFilter.isEmpty)"),
                    ("elapsed_ms", String(format: "%.1f", elapsedMs))
                ]
            )
        }

        guard !missingCueIDs.isEmpty else {
            commit()
            return true
        }
        replaceSearchTask(Task { [weak self] in
            guard let self else { return }
            for lowerBound in stride(from: 0, to: missingCueIDs.count, by: Self.searchRowReadBatchSize) {
                let range = lowerBound..<min(lowerBound + Self.searchRowReadBatchSize, missingCueIDs.count)
                guard await self.loadSearchRows(
                    range: range,
                    folders: folders,
                    languageFilter: languageFilter,
                    watchStateFilter: watchStateFilter,
                    orderedCueIDs: missingCueIDs
                ) != nil,
                    !Task.isCancelled
                else {
                    return
                }
            }
            commit()
        })
        return true
    }

    private func resetResultLoadingState() {
        cancelNavigationTask()
        _ = clearResults()
    }

    func loadSearchRows(
        range: Range<Int>,
        folders: [URL],
        languageFilter: SubtitleSearchLanguageFilter,
        watchStateFilter: SubtitleSearchWatchStateFilter,
        orderedCueIDs: [Int64]? = nil
    ) async -> TableSandboxSearchHydrationPage? {
        let scopeGeneration = folderScopeGeneration
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let filterSet = resultFilterSet
        let filterSignature = filterSet.cacheSignature
        guard !query.isEmpty,
              !folders.isEmpty,
              acceptsFolderScope(folders, generation: scopeGeneration),
              database != nil,
              let databaseURL
        else {
            return nil
        }

        let facetFilter = resultFacetFilter
        let sortOrder = resultSortOrder
        let sourceCueIDs = orderedCueIDs ?? searchResultCueIDs
        let totalCount = orderedCueIDs?.count ?? searchResultTotalCount
        guard totalCount > 0 else { return nil }
        let lowerBound = min(max(0, range.lowerBound), totalCount)
        let upperBound = min(max(lowerBound, range.upperBound), totalCount)
        guard lowerBound < upperBound else { return nil }

        if sourceCueIDs.count >= upperBound {
            let requestedCueIDs = Array(sourceCueIDs[lowerBound..<upperBound])
            let fileSummaries = searchFileSummaries
            do {
                let page = try await Self.runCancellableDetached(
                    priority: .userInitiated
                ) {
                    let pageDatabase = try SearchDatabase(
                        path: databaseURL,
                        access: .readOnly
                    )
                    let window = SubtitleSearchResultIDIndexWindow(
                        cueIDs: requestedCueIDs,
                        offset: lowerBound,
                        totalCount: totalCount,
                        fileSummaries: fileSummaries,
                        countSnapshot: .exact(
                            totalCount: totalCount,
                            fileSummaryCount: fileSummaries.count
                        ),
                        appliedCursor: SubtitleSearchCursor(offset: lowerBound),
                        nextCursor: upperBound < totalCount
                            ? SubtitleSearchCursor(offset: upperBound)
                            : nil
                    )
                    return try pageDatabase.searchIndexedVisiblePage(from: window)
                }
                guard !Task.isCancelled,
                      let page,
                      acceptsFolderScope(
                        folders,
                        generation: scopeGeneration
                      ),
                      searchQuery.trimmingCharacters(
                        in: .whitespacesAndNewlines
                      ) == query,
                      resultFilterSetSignature == filterSignature,
                      (orderedCueIDs != nil || searchResultCueIDs.count >= upperBound)
                else {
                    return nil
                }
                cacheHydratedResults(page.results)
                return TableSandboxSearchHydrationPage(
                    range: lowerBound..<(lowerBound + page.results.count),
                    results: page.results,
                    totalRowCount: totalCount
                )
            } catch {
                return nil
            }
        }

        let fallbackUpperBound = max(
            loadedGlobalResultCount + Self.searchPageSize,
            Self.searchPageSize
        )
        guard upperBound <= fallbackUpperBound else { return nil }
        do {
            let page = try await Self.runCancellableDetached(
                priority: .userInitiated
            ) {
                let pageDatabase = try SearchDatabase(
                    path: databaseURL,
                    access: .readOnly
                )
                return try pageDatabase.searchVisiblePage(
                    query,
                    limit: upperBound - lowerBound,
                    cursor: SubtitleSearchCursor(offset: lowerBound),
                    under: folders,
                    languageFilter: languageFilter,
                    watchStateFilter: watchStateFilter,
                    filterSet: filterSet,
                    facetFilter: facetFilter,
                    sortOrder: sortOrder
                )
            }
            guard !Task.isCancelled,
                  acceptsFolderScope(
                    folders,
                    generation: scopeGeneration
                  ),
                  searchQuery.trimmingCharacters(
                    in: .whitespacesAndNewlines
                  ) == query,
                  resultFilterSetSignature == filterSignature
            else {
                return nil
            }
            cacheHydratedResults(page.results)
            return TableSandboxSearchHydrationPage(
                range: lowerBound..<(lowerBound + page.results.count),
                results: page.results,
                totalRowCount: max(totalCount, page.totalCount)
            )
        } catch {
            return nil
        }
    }

    func loadAllCueRows(
        range: Range<Int>,
        folders: [URL]
    ) async -> TableSandboxSearchHydrationPage? {
        let scopeGeneration = folderScopeGeneration
        let filterSet = activeFilterSet
        let filterSignature = filterSet.cacheSignature
        guard !folders.isEmpty,
              acceptsFolderScope(folders, generation: scopeGeneration),
              database != nil,
              let databaseURL
        else {
            return nil
        }
        let lowerBound = max(0, range.lowerBound)
        let upperBound = max(lowerBound, range.upperBound)
        guard lowerBound < upperBound else { return nil }

        do {
            let page = try await Self.runCancellableDetached(
                priority: .userInitiated
            ) {
                let pageDatabase = try SearchDatabase(
                    path: databaseURL,
                    access: .readOnly
                )
                return try pageDatabase.allCuesVisiblePage(
                    limit: upperBound - lowerBound,
                    cursor: SubtitleSearchCursor(offset: lowerBound),
                    under: folders,
                    filterSet: filterSet
                )
            }
            guard !Task.isCancelled,
                  acceptsFolderScope(
                    folders,
                    generation: scopeGeneration
                  ),
                  activeFilterSetSignature == filterSignature
            else {
                return nil
            }
            cacheHydratedResults(page.results)
            return TableSandboxSearchHydrationPage(
                range: lowerBound..<(lowerBound + page.results.count),
                results: page.results,
                totalRowCount: page.totalCount
            )
        } catch {
            return nil
        }
    }

    func applyAllCueSearchPage(_ page: TableSandboxSearchHydrationPage) {
        let hasMore = page.range.upperBound < page.totalRowCount
        replaceResultState(
            results: page.results,
            orderedCueIDs: page.results.map(\.entryID),
            status: .completed,
            totalCount: page.totalRowCount,
            fileSummaries: searchFileSummaries,
            countState: .exact,
            knownResultCount: page.totalRowCount,
            knownFileCount: 0,
            hasMore: hasMore,
            loadedResultCount: page.results.count,
            nextCursor: hasMore
                ? SubtitleSearchCursor(offset: page.range.upperBound)
                : nil
        )
    }

    nonisolated private static func timingNow() -> UInt64 {
        DispatchTime.now().uptimeNanoseconds
    }

    nonisolated private static func elapsedMilliseconds(since startNanoseconds: UInt64) -> Double {
        let now = DispatchTime.now().uptimeNanoseconds
        guard now >= startNanoseconds else { return 0 }
        return Double(now - startNanoseconds) / 1_000_000.0
    }

    nonisolated private static func runCancellableDetached<T: Sendable>(
        priority: TaskPriority,
        operation: @Sendable @escaping () throws -> T
    ) async throws -> T {
        let task = Task.detached(priority: priority, operation: operation)
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    // MARK: - Single-Domain Paging, Pruning & Navigation Snapshots

    var searchNavigationTotalCount: Int {
        max(
            searchNavigationSnapshot?.totalCount ?? 0,
            searchResultTotalCount,
            loadedSearchResultCount
        )
    }

    func resetTableSelectionAndAnchorForFilterOrSortChange() {
        tableViewportAnchor = nil
        tableSelectionState = TableSandboxRowSelectionState()
        tableSelectionEntryIDs = []
    }

    func loadMoreSearchResultsIfNeeded(currentResult result: SubtitleSearchResult) {
        guard hasMoreSearchResults, !isSearching else {
            return
        }

        let loadedCount = loadedSearchResultCount
        guard let index = loadedSearchResultIndex(forCueID: result.entryID),
              index >= loadedCount - Self.searchPrefetchThreshold
        else {
            return
        }

        loadMoreSearchResultsIfNeeded()
    }

    func loadMoreSearchResultsIfNeeded() {
        guard hasMoreSearchResults, !isSearching else {
            return
        }

        guard let cursor = nextGlobalCursor else {
            return
        }

        onLoadNextSearchPage?(searchQuery, cursor)
    }

    func searchCandidateCueIDsForPruning() -> [Int64] {
        var candidateCueIDs = searchResultCueIDs.isEmpty
            ? loadedSearchResultCueIDs
            : searchResultCueIDs
        if let snapshotCueIDs = searchFacetSnapshot?.cueIDs,
           !snapshotCueIDs.isEmpty {
            candidateCueIDs.append(contentsOf: snapshotCueIDs)
        }
        return candidateCueIDs
    }

    func loadedSearchNavigationSnapshot(
        anchor: SearchNavigationAnchor,
        radius: Int = SearchStore.searchNavigationPanelRadius,
        validCueIDsProvider: ([Int64]) -> Set<Int64>
    ) -> SearchNavigationSnapshot? {
        let cueIDs: [Int64]
        let usesDirectSearchIndex: Bool
        if hasMutatedSinceSearchSnapshot {
            let liveCueIDs = validCueIDsProvider(loadedSearchResultCueIDs)
            cueIDs = loadedSearchResultCueIDs.filter { liveCueIDs.contains($0) }
            usesDirectSearchIndex = false
        } else {
            cueIDs = loadedSearchResultCueIDs
            usesDirectSearchIndex = true
        }
        guard !cueIDs.isEmpty else {
            return nil
        }

        let currentIndex: Int?
        if let selectedEntryID = anchor.selectedEntryID {
            currentIndex = usesDirectSearchIndex
                ? loadedSearchResultIndex(forCueID: selectedEntryID)
                : cueIDs.firstIndex(of: selectedEntryID)
        } else if let selectedSearchRank = anchor.selectedSearchRank {
            if usesDirectSearchIndex, cueIDs.indices.contains(selectedSearchRank) {
                currentIndex = selectedSearchRank
            } else {
                currentIndex = cueIDs.firstIndex {
                    loadedSearchResult(forCueID: $0)?.searchRank == selectedSearchRank
                }
            }
        } else {
            currentIndex = nil
        }

        let boundedRadius = max(1, radius)
        let sliceRange: Range<Int>
        if let currentIndex {
            let lowerBound = max(0, currentIndex - boundedRadius)
            let upperBound = min(cueIDs.count, currentIndex + boundedRadius + 1)
            sliceRange = lowerBound..<upperBound
        } else {
            sliceRange = 0..<min(cueIDs.count, (boundedRadius * 2) + 1)
        }
        let neighborhood = sliceRange.compactMap { index in
            loadedSearchResult(
                forCueID: cueIDs[index],
                fallbackRank: index
            )
        }

        let previous = currentIndex.flatMap { index in
            index > 0
                ? loadedSearchResult(
                    forCueID: cueIDs[index - 1],
                    fallbackRank: index - 1
                )
                : nil
        }
        let current = currentIndex.flatMap { index in
            loadedSearchResult(
                forCueID: cueIDs[index],
                fallbackRank: index
            )
        }
        let next = currentIndex.flatMap { index in
            index + 1 < cueIDs.count
                ? loadedSearchResult(
                    forCueID: cueIDs[index + 1],
                    fallbackRank: index + 1
                )
                : nil
        }

        return SearchNavigationSnapshot(
            totalCount: max(searchResultTotalCount, cueIDs.count),
            currentIndex: current?.searchRank,
            neighborhood: neighborhood,
            previous: previous,
            current: current,
            next: next
        )
    }

    func loadedSearchNavigationSnapshot(
        containing result: SubtitleSearchResult,
        totalCount: Int,
        radius: Int
    ) -> SearchNavigationSnapshot? {
        let loadedCount = loadedSearchResultCount
        guard let currentIndex = loadedSearchResultIndex(forCueID: result.entryID),
              let current = loadedSearchResult(at: currentIndex)
        else {
            return nil
        }

        let boundedRadius = max(1, radius)
        let lowerBound = max(0, currentIndex - boundedRadius)
        let upperBound = min(loadedCount, currentIndex + boundedRadius + 1)
        let neighborhood = (lowerBound..<upperBound).compactMap {
            loadedSearchResult(at: $0)
        }
        let previous = currentIndex > 0 ? loadedSearchResult(at: currentIndex - 1) : nil
        let next = currentIndex + 1 < loadedCount ? loadedSearchResult(at: currentIndex + 1) : nil

        return SearchNavigationSnapshot(
            totalCount: max(totalCount, loadedCount),
            currentIndex: current.searchRank,
            neighborhood: neighborhood,
            previous: previous,
            current: current,
            next: next
        )
    }

    func searchNavigationSnapshot(
        containing result: SubtitleSearchResult,
        in results: [SubtitleSearchResult],
        totalCount: Int,
        radius: Int
    ) -> SearchNavigationSnapshot? {
        let loadedResults = results.sorted { lhs, rhs in
            lhs.searchRank < rhs.searchRank
        }
        guard let currentIndex = loadedResults.firstIndex(where: { $0.entryID == result.entryID }) else {
            return nil
        }

        let boundedRadius = max(1, radius)
        let lowerBound = max(0, currentIndex - boundedRadius)
        let upperBound = min(loadedResults.count, currentIndex + boundedRadius + 1)
        let previous = currentIndex > 0 ? loadedResults[currentIndex - 1] : nil
        let current = loadedResults[currentIndex]
        let next = currentIndex + 1 < loadedResults.count ? loadedResults[currentIndex + 1] : nil

        return SearchNavigationSnapshot(
            totalCount: max(totalCount, loadedResults.count),
            currentIndex: current.searchRank,
            neighborhood: Array(loadedResults[lowerBound..<upperBound]),
            previous: previous,
            current: current,
            next: next
        )
    }
}
