import Foundation
import CueSeekerCore

@MainActor
extension AppCoordinator {
    /// Starts an Add Folder. The folder joins the root list only once its task
    /// completes, so one that does not finish leaves the list as it was.
    func addFolder(_ folder: URL) {
        addFolders([folder])
    }

    func addFolders(_ folders: [URL]) {
        guard !folders.isEmpty else {
            return
        }
        guard !indexing.databaseMaintenanceStatus.isCompacting else {
            startupError = L("status.compaction_running")
            return
        }

        indexing.clearTransientNotice()
        tasks.enqueueAddFolders(folders.map(\.standardizedMediaURL))
    }

    /// Starts a Remove Folder. The confirmation came before this; the root
    /// leaves the list only once its task completes.
    func removeFolder(_ folder: URL) {
        guard !indexing.databaseMaintenanceStatus.isCompacting else {
            startupError = L("status.compaction_running")
            return
        }

        guard indexingDatabase != nil else {
            startupError = L("status.database_not_initialized")
            return
        }

        startupError = nil
        indexing.clearTransientNotice()
        tasks.enqueueRemoveFolder(folder.standardizedMediaURL)
    }

    /// Starts Index All over the outermost root of every group, resolving the
    /// live target roots when the task starts running.
    func indexAllFolders() {
        guard !indexing.databaseMaintenanceStatus.isCompacting else {
            startupError = L("status.compaction_running")
            return
        }

        guard !indexing.selectedFolders.isEmpty else {
            return
        }

        indexing.clearTransientNotice()
        tasks.enqueueIndexAll()
    }

    /// Starts Index This Folder over the selected root folder.
    func indexFolder(_ folder: URL) {
        guard !indexing.databaseMaintenanceStatus.isCompacting else {
            startupError = L("status.compaction_running")
            return
        }

        let normalized = folder.standardizedMediaURL
        guard indexing.containsFolder(normalized) else {
            return
        }

        indexing.clearTransientNotice()
        tasks.enqueueIndexFolder(normalized)
    }

    /// Hands the queue the library task runners once the indexing store and
    /// cross-domain stores are initialized.
    func configureLibraryTaskRunners() {
        tasks.resolveIndexAllFolders = { [weak indexing] in
            LibraryRootGroups.representatives(of: indexing?.selectedFolders ?? [])
        }
        tasks.runIndex = { [weak indexing] folders, onProgress in
            try await IndexingStore.runIndex(
                folders: folders,
                isAllFolders: true,
                onProgress: onProgress,
                store: indexing
            )
        }
        tasks.runIndexFolder = { [weak indexing] folders, onProgress in
            try await IndexingStore.runIndex(
                folders: folders,
                isAllFolders: false,
                onProgress: onProgress,
                store: indexing
            )
        }
        tasks.runAddFolder = { [weak self] folders, onProgress in
            guard let self, let folder = folders.first else {
                throw CancellationError()
            }
            return try await self.performFolderAddition(folder, onProgress: onProgress)
        }
        tasks.runRemoveFolder = { [weak self] folder in
            guard let self else {
                throw CancellationError()
            }
            try await self.performFolderRemoval(folder)
        }
        tasks.onCancelQueuedAddFolder = { [weak self] folder in
            guard let self else { return }
            if !self.indexing.containsFolder(folder) {
                self.indexing.remoteRouter.removeConfiguration(for: folder)
            }
        }
        tasks.onCompleteFileStatusTask = { [weak self] taskID in
            self?.indexing.recordLastUpdatedTaskID(taskID)
        }
    }

    /// Indexes a new root and coordinates cross-store refreshes (zero-folder
    /// surface unfreeze, library/excerpt/search/command-panel reconciliation),
    /// rejecting roots with zero valid video-subtitle pairs without entering
    /// `selectedFolders` or showing extra dialogs, or rolling back unfinished
    /// additions.
    private func performFolderAddition(
        _ folder: URL,
        onProgress: @escaping @Sendable (TaskIndexProgress) -> Void
    ) async throws -> TaskIndexResult {
        let wasZeroFoldersBeforeAddition = indexing.selectedFolders.isEmpty
        let hadHeldCommandPanelPageBeforeAddition = playback.commandPanelHeldPage != nil
        if let coveringRoot = LibraryRootGroups.coveringRoot(of: folder, in: indexing.selectedFolders) {
            if indexing.containsFolder(folder) {
                let existing = (try? library.libraryDatabase?.indexedMediaCounts(under: [folder]))
                    ?? IndexedMediaCounts(videoCount: 0, subtitleCount: 0)
                return TaskIndexResult(
                    videoCount: existing.videoCount,
                    subtitleCount: existing.subtitleCount
                )
            }

            let existing = (try? library.libraryDatabase?.indexedMediaCounts(under: [folder]))
                ?? IndexedMediaCounts(videoCount: 0, subtitleCount: 0)
            if existing.subtitleCount > 0 {
                try? indexingDatabase?.recordCoveredRootFolderAddition(folder, coveredBy: coveringRoot)
                indexing.appendFolder(folder)
                workbenchLayout.route.clearHeldNoFolderSurface()
                return TaskIndexResult(
                    videoCount: existing.videoCount,
                    subtitleCount: existing.subtitleCount
                )
            }

            do {
                let counts = try await IndexingStore.runIndex(
                    folders: [folder],
                    isAllFolders: false,
                    isForFolderAddition: true,
                    onProgress: onProgress,
                    store: indexing
                )
                guard counts.subtitleCount > 0 else {
                    cleanupRejectedFolderAddition(folder)
                    return .zero
                }
                try? indexingDatabase?.recordCoveredRootFolderAddition(folder, coveredBy: coveringRoot)
                indexing.appendFolder(folder)
                workbenchLayout.route.clearHeldNoFolderSurface()
                if case .completed(_, let result) = indexing.indexingStatus,
                   result.hasIndexedContentChanges || result.requiresExcerptRefresh {
                    holdActiveWorkbenchRouteBeforeContentMutation()
                    refreshLibraryAfterAuxiliaryDataMutation()
                }
                return counts
            } catch {
                cleanupRejectedFolderAddition(folder)
                throw error
            }
        }

        do {
            let counts = try await IndexingStore.runIndex(
                folders: [folder],
                isAllFolders: false,
                isForFolderAddition: true,
                onProgress: onProgress,
                store: indexing
            )
            guard counts.subtitleCount > 0 else {
                cleanupRejectedFolderAddition(folder)
                return .zero
            }

            indexing.appendFolder(folder)
            workbenchLayout.route.clearHeldNoFolderSurface()
            let hasPublishedChanges: Bool
            if case .completed(_, let result) = indexing.indexingStatus {
                hasPublishedChanges = result.hasIndexedContentChanges || result.requiresExcerptRefresh
            } else {
                hasPublishedChanges = false
            }
            if wasZeroFoldersBeforeAddition {
                if !hadHeldCommandPanelPageBeforeAddition {
                    playback.clearCommandPanelHeldEmptyRecentPage()
                }
                library.libraryNeedsReloadAfterIndexedMutation = false
                library.recentNeedsReloadAfterIndexedMutation = false
                library.refreshLibrary()
                library.refreshRecentWatching(force: true)
                library.refreshTestRecentWatching()
                library.refreshCompleteLibrary(force: true)
                excerpt.reloadListOverview()
                if workbenchLayout.currentRoute == .search,
                   !search.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    refreshCurrentSearch(clearExistingResults: true)
                }
                playback.synchronizePlaybackCommandPanelSelection()
                reconcileWorkbenchAccessibilityFocus()
                playback.reconcileAccessibilityFocus()
            } else if hasPublishedChanges {
                holdActiveWorkbenchRouteBeforeContentMutation()
                // The pages refreshed when the index published, before the folder
                // was in the scope they read.
                refreshLibraryAfterAuxiliaryDataMutation()
            }
            return counts
        } catch {
            do {
                indexing.prepareForAutomaticDatabaseCompaction()
                _ = try await libraryFolderRemovalExecutor.removeFolder(
                    folder,
                    keepingNestedRoots: LibraryRootGroups.representatives(
                        inside: folder,
                        of: indexing.selectedFolders
                    ),
                    databaseURL: databaseURL
                )
            } catch {
                AppLogger.shared.warn(
                    .task,
                    "Failed to roll back unfinished folder addition",
                    details: "folder=\"\(IndexingStore.displayName(for: folder))\" error=\"\(error.localizedDescription)\""
                )
            }
            if !indexing.containsFolder(folder) {
                indexing.remoteRouter.removeConfiguration(for: folder)
            }
            search.reloadEmptySearchFacetDistribution()
            throw error
        }
    }

    private func cleanupRejectedFolderAddition(_ folder: URL) {
        try? indexingDatabase?.cleanupEmptyRootFolders([folder])
        if !indexing.containsFolder(folder) {
            indexing.remoteRouter.removeConfiguration(for: folder)
        }
    }

    /// Removes a root folder and coordinates playback, search, excerpt, and
    /// library store updates around the removal.
    private func performFolderRemoval(_ folder: URL) async throws {
        let remainingRoots = indexing.selectedFolders.filter { $0.mediaPath != folder.mediaPath }
        guard LibraryRootGroups.coveringRoot(of: folder, in: remainingRoots) == nil else {
            holdActiveFileRouteIfRemovingRoot(folder)
            try? indexingDatabase?.removeRootFolderMetadata(folder)
            indexing.removeFolder(folder)
            indexing.remoteRouter.removeConfiguration(for: folder)
            indexing.removedFolderNotice = folder
            return
        }

        guard indexingDatabase != nil else {
            throw LibraryTaskFailure.databaseNotInitialized
        }

        let searchMutationToken = search.beginIndexedCueDataMutation()

        indexing.removedFolderNotice = nil
        indexing.folderRemovalStatus = .removing(folder)
        indexing.prepareForAutomaticDatabaseCompaction()
        let prefixes = MediaFolderPathMatching.folderPathPrefixes(for: folder)
        if let currentPath = currentPlaybackVideoPath,
           MediaFolderPathMatching.pathMatchesPrefixes(currentPath, prefixes: prefixes) {
            currentPlaybackItemLeftLibrary = true
            stopLibraryPlaybackHistoryTracking()
        }
        pendingLibraryPlaybackHistoryPresentationVideoPaths = pendingLibraryPlaybackHistoryPresentationVideoPaths.filter {
            !MediaFolderPathMatching.pathMatchesPrefixes($0, prefixes: prefixes)
        }
        holdPlaybackBeforeIndexedContentChange()

        let didRemoveIndexedContent: Bool
        do {
            didRemoveIndexedContent = try await libraryFolderRemovalExecutor.removeFolder(
                folder,
                keepingNestedRoots: LibraryRootGroups.representatives(
                    inside: folder,
                    of: remainingRoots
                ),
                databaseURL: databaseURL
            )
        } catch {
            indexing.folderRemovalStatus = .idle
            search.completeIndexedCueDataMutation(
                searchMutationToken,
                refreshMode: .none,
                didMutateIndexedContent: false
            )
            restoreCurrentSearchAfterIndexedCueMutationFailure(
                reloadFromDatabase: false
            )
            let message = L(
                "status.folder_index_removal_failed",
                appErrorMessage(for: error)
            )
            startupError = message
            indexing.operationNotice = .removalFailed(
                folderName: IndexingStore.displayName(for: folder)
            )
            throw LibraryTaskFailure.folderIndexRemovalFailed(error)
        }

        guard didRemoveIndexedContent else {
            if remainingRoots.isEmpty {
                holdActiveNoFolderWorkbenchSurfaceBeforeLastFolderRemoval()
            }
            holdActiveFileRouteIfRemovingRoot(folder)
            try? indexingDatabase?.removeRootFolderMetadata(folder)
            indexing.removeFolder(folder)
            indexing.remoteRouter.removeConfiguration(for: folder)
            reconcilePlaybackAfterIndexedContentChange()
            indexing.folderRemovalStatus = .idle
            search.completeIndexedCueDataMutation(
                searchMutationToken,
                refreshMode: .none,
                didMutateIndexedContent: false
            )
            indexing.removedFolderNotice = folder
            return
        }

        excerpt.prepareForIndexedContentMutation(under: [folder])
        if remainingRoots.isEmpty {
            holdActiveNoFolderWorkbenchSurfaceBeforeLastFolderRemoval()
        }
        holdActiveWorkbenchRouteBeforeContentMutation()
        indexing.removeFolder(folder)
        indexing.remoteRouter.removeConfiguration(for: folder)
        clearSearchAndPlaybackState(under: folder)
        reconcilePlaybackAfterIndexedContentChange()
        indexing.folderRemovalStatus = .idle
        excerpt.markReloadNeededAfterIndexedContentMutation()
        search.completeIndexedCueDataMutation(
            searchMutationToken,
            refreshMode: .pruneRemovedItems
        )
        indexing.removedFolderNotice = folder
        library.refreshLibrary()
        library.refreshRecentWatching()
        library.refreshLoadedTestRecentWatching()
        library.refreshCompleteLibrary()
        indexing.refreshDatabaseStorageStats()
        library.invalidateFileTreeCache()
    }

    /// Reconciles playback, search, excerpt, and library stores after an index
    /// run finishes, automatically evicting any existing root folders whose
    /// in-library valid pair count dropped to zero.
    func applyCompletedIndexRun(
        _ aggregateResult: SubtitleIndexingResult,
        folders: [URL],
        isForFolderAddition: Bool = false,
        refreshedAuxiliaryData: Bool
    ) {
        let evictedRoots: [URL]
        if isForFolderAddition {
            evictedRoots = []
        } else {
            evictedRoots = emptySelectedRootsAfterIndex(under: folders)
        }

        let changesIndexedContent = aggregateResult.hasIndexedContentChanges
            || aggregateResult.requiresExcerptRefresh
            || !evictedRoots.isEmpty
        if changesIndexedContent {
            holdPlaybackBeforeIndexedContentChange()
        }

        if !evictedRoots.isEmpty {
            try? indexingDatabase?.cleanupEmptyRootFolders(evictedRoots)
            let evictedPaths = Set(evictedRoots.map(\.mediaPath))
            let remainingRoots = indexing.selectedFolders.filter { !evictedPaths.contains($0.mediaPath) }
            if remainingRoots.isEmpty {
                holdActiveNoFolderWorkbenchSurfaceBeforeLastFolderRemoval()
            }
            for root in evictedRoots {
                holdActiveFileRouteIfRemovingRoot(root)
                indexing.removeFolder(root)
                indexing.remoteRouter.removeConfiguration(for: root)
            }
        }

        applyPublishedIndexMutation(
            aggregateResult,
            excerptFallbackFolders: folders,
            evictedRoots: evictedRoots
        )
        if changesIndexedContent {
            reconcilePlaybackAfterIndexedContentChange()
        }
        if !evictedRoots.isEmpty {
            reconcileWorkbenchAccessibilityFocus()
            playback.reconcileAccessibilityFocus()
        } else if refreshedAuxiliaryData && !aggregateResult.hasIndexedContentChanges {
            refreshLibraryAfterAuxiliaryDataMutation()
        }
    }

    private func emptySelectedRootsAfterIndex(under indexedFolders: [URL]) -> [URL] {
        guard let libraryDatabase = library.libraryDatabase else {
            return []
        }
        let candidateRoots = indexing.selectedFolders.filter { root in
            indexedFolders.contains { target in
                LibraryRootGroups.holds(target, root) || LibraryRootGroups.holds(root, target)
            }
        }
        return candidateRoots.filter { root in
            let counts = (try? libraryDatabase.indexedMediaCounts(under: [root]))
                ?? IndexedMediaCounts(videoCount: 0, subtitleCount: 0)
            return counts.subtitleCount == 0
        }
    }

    func applyPublishedIndexMutation(
        _ result: SubtitleIndexingResult,
        excerptFallbackFolders: [URL],
        evictedRoots: [URL] = []
    ) {
        if result.requiresExcerptRefresh {
            let affectedFolders = result.affectedFolderPaths.isEmpty
                ? excerptFallbackFolders
                : result.affectedFolderPaths.map {
                    URL.fromMediaPath($0)
                }
            excerpt.prepareForIndexedContentMutation(
                under: affectedFolders
            )
            excerpt.markReloadNeededAfterIndexedContentMutation()
        }

        guard result.hasIndexedContentChanges || !evictedRoots.isEmpty else {
            return
        }
        library.cancelDatabaseReadTasksBeforeIndexing()
        let searchMutationToken = search.beginIndexedCueDataMutation()
        let foldersToClear = Array(
            Set(result.affectedFolderPaths).union(evictedRoots.map(\.mediaPath))
        ).sorted()
        for folderPath in foldersToClear {
            clearSearchAndPlaybackState(
                under: URL.fromMediaPath(folderPath)
            )
        }
        search.completeIndexedCueDataMutation(
            searchMutationToken,
            refreshMode: .rerunSearch
        )
        holdActiveWorkbenchRouteBeforeContentMutation()
        library.refreshLibrary()
        library.refreshRecentWatching()
        library.refreshLoadedTestRecentWatching()
        library.refreshCompleteLibrary()
        indexing.refreshDatabaseStorageStats()
        library.invalidateFileTreeCache()
    }

    private func refreshLibraryAfterAuxiliaryDataMutation() {
        playback.invalidateCachedVideoPlaybackMetadata()
        holdActiveWorkbenchRouteBeforeContentMutation()
        library.refreshLibrary()
        library.refreshRecentWatching()
        library.refreshLoadedTestRecentWatching()
        library.refreshCompleteLibrary()
        library.invalidateFileTreeCache()
    }

    func holdActiveWorkbenchRouteBeforeContentMutation() {
        if workbenchLayout.currentRoute != .file {
            workbenchLayout.route.heldWorkbenchRoute = workbenchLayout.currentRoute
        }
    }

    private func holdActiveFileRouteIfRemovingRoot(_ folder: URL) {
        switch workbenchLayout.currentRoute {
        case .fileFolder(let rootPath), .fileFiles(let rootPath, _):
            if rootPath == folder.mediaPath {
                workbenchLayout.route.heldWorkbenchRoute = workbenchLayout.currentRoute
            }
        default:
            break
        }
    }

    func restoreCurrentSearchAfterIndexedCueMutationFailure(
        reloadFromDatabase: Bool = true
    ) {
        guard !search.searchQuery.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).isEmpty else {
            return
        }
        search.activateResidentSearchTableProjection()
        guard reloadFromDatabase else {
            return
        }
        refreshCurrentSearch(clearExistingResults: true)
    }

    var canCompactDatabase: Bool {
        hasIndexingDatabase
            && !tasks.hasLibraryTask
            && !indexing.folderRemovalStatus.isRemoving
            && !indexing.databaseMaintenanceStatus.isCompacting
            && !search.isSearching
            && library.libraryStatus != .loading
            && library.recentWatchingStatus != .loading
            && library.testRecentWatchingStatus != .loading
            && library.completeLibraryStatus != .loading
    }

    func requestCompactDatabaseConfirmation() {
        guard canCompactDatabase else {
            return
        }
        settings.confirmation.session = WorkbenchConfirmationSession(
            title: L("settings.maintenance.compact_title"),
            message: L("settings.maintenance.compact_message"),
            destructiveTitle: L("settings.maintenance.compact_confirm"),
            cancelTitle: L("common.cancel"),
            onDestructive: { [weak self] in
                guard let self else { return }
                self.compactDatabaseStorage()
                self.settings.confirmation.session = nil
            },
            onCancel: { [weak self] in
                self?.settings.confirmation.session = nil
            }
        )
    }

    func compactDatabaseStorage() {
        guard !indexing.databaseMaintenanceStatus.isCompacting else {
            return
        }
        guard !indexing.folderRemovalStatus.isRemoving else {
            indexing.databaseMaintenanceStatus = .failed(L("status.folder_removal_running"))
            return
        }
        // Compaction is a developer option and stays out of the queue, so it is
        // the one that stands aside for every library task.
        guard !tasks.hasLibraryTask else {
            indexing.databaseMaintenanceStatus = .failed(L("status.indexing_running"))
            return
        }
        guard !search.isSearching else {
            indexing.databaseMaintenanceStatus = .failed(L("status.search_running"))
            return
        }
        guard library.libraryStatus != .loading else {
            indexing.databaseMaintenanceStatus = .failed(L("status.library_loading"))
            return
        }
        guard library.completeLibraryStatus != .loading else {
            indexing.databaseMaintenanceStatus = .failed(L("status.complete_library_loading"))
            return
        }
        indexing.performDatabaseCompaction { [weak library] in
            library?.cancelDatabaseReadTasksBeforeIndexing()
        }
    }
}
