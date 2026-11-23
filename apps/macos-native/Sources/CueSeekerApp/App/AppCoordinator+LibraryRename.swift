import Foundation
import CueSeekerCore

@MainActor
extension AppCoordinator {
    // MARK: - The dialog

    func requestFolderRename(_ folder: IndexedContentFolder) {
        library.renameSession = LibraryRenameSession(folder: folder)
    }

    func requestRootFolderRename(_ url: URL) {
        library.renameSession = LibraryRenameSession(rootFolder: url)
    }

    func requestFileGroupRename(_ object: IndexedContentObject) {
        guard let session = LibraryRenameSession(object: object) else {
            return
        }
        library.renameSession = session
    }

    /// Queues the rename the dialog holds and closes it. The dialog has
    /// already applied the name rules; the disk and the database are checked
    /// by the task itself when it starts.
    func confirmRename(_ session: LibraryRenameSession) {
        guard library.renameSession?.id == session.id else {
            return
        }
        guard session.validate() else {
            workbenchAccessibility.focusTextInput(
                nodeID: AccessibilityNodeID.renameNewName,
                in: .dialog(.rename)
            )
            return
        }
        tasks.enqueueRename(
            session.request,
            oldPaths: session.oldPaths,
            newPaths: session.newPaths
        )
        library.renameSession = nil
    }

    func closeRenameDialog() {
        library.renameSession = nil
    }

    // MARK: - The task

    /// Hands the queue the runner it cannot build itself: the two stages
    /// against the indexing database and the page refresh once the paths move.
    func configureRenameRunner() {
        tasks.runRename = { [weak self] request, onStage in
            try await AppCoordinator.runRename(request, onStage: onStage, coordinator: self)
        }
    }

    nonisolated private static func runRename(
        _ request: LibraryRenameRequest,
        onStage: @escaping @Sendable (TaskRenameStage) -> Void,
        coordinator: AppCoordinator?
    ) async throws {
        guard let coordinator else {
            throw CancellationError()
        }
        let (database, remoteRouter) = await MainActor.run {
            (
                coordinator.indexingDatabase,
                coordinator.remoteRouter
            )
        }
        guard let database else {
            throw LibraryTaskFailure.databaseNotInitialized
        }

        let renamer = LibraryRenamer(
            database: database,
            webdavClient: remoteRouter.webdavClient,
            webdavConfigurationStore: remoteRouter.webdavConfigurationStore,
            webdavSubtitleCache: remoteRouter.subtitleCache,
            smbClient: remoteRouter.smbClient,
            smbConfigurationStore: remoteRouter.smbConfigurationStore,
            ftpClient: remoteRouter.ftpClient,
            ftpConfigurationStore: remoteRouter.ftpConfigurationStore,
            nfsClient: remoteRouter.nfsClient,
            nfsConfigurationStore: remoteRouter.nfsConfigurationStore
        )
        let plan = try await Task.detached(priority: .userInitiated) {
            try renamer.checkConflicts(request)
        }.value
        onStage(.renaming)
        try await Task.detached(priority: .userInitiated) {
            try renamer.perform(plan)
        }.value
        await MainActor.run {
            coordinator.applyCompletedRename(plan)
        }
    }

    /// The paths moved: the root list, File routes, facet filters, and resident
    /// page states follow the new paths in place without a full re-search.
    private func applyCompletedRename(_ plan: LibraryRenamePlan) {
        invalidateCachedVideoPlaybackMetadata()
        if case .folder = plan.request, let step = plan.steps.first {
            indexing.replaceFolderPathPrefix(step.oldPath, with: step.newPath)
            _ = search.updateFolderScope(indexing.selectedFolders)
        }
        workbenchLayout.rewriteFolderPaths(plan.steps)
        heldWorkbenchRoute = heldWorkbenchRoute?.rewritingFolderPaths(plan.steps)

        settings.rewriteFacetFilterFolderPaths(plan.steps)
        search.applyRename(plan.steps, databaseURL: databaseURL)
        settings.searchFacetFilter = search.searchFacetFilter
        excerpt.applyCompletedRename(
            plan.steps,
            normalizeFacetFilter: search.normalizedFacetFilter
        )

        library.invalidateFileTreeCache(force: true)
        switch workbenchLayout.currentRoute {
        case .fileFolder(let rootPath):
            library.loadFileSubfolders(rootPath: rootPath)
        case .fileFiles(let rootPath, let folderPath):
            library.loadFileSubfolders(rootPath: rootPath)
            library.loadFileObjects(folderPath: folderPath)
        default:
            break
        }

        let folders = indexing.selectedFolders
        var updatedLibrary = false
        var updatedRecentWatching = false
        var updatedTestRecentWatching = false
        var updatedCompleteLibrary = false
        if let libraryDatabase = library.libraryDatabase {
            if let snapshot = try? libraryDatabase.libraryPresentation(under: folders) {
                library.libraryTask?.cancel()
                library.applyLibraryPresentation(snapshot)
                library.libraryStatus = .completed
                updatedLibrary = true
            }
            if let snapshot = try? libraryDatabase.recentLibraryWatching(under: folders) {
                library.recentWatchingTask?.cancel()
                library.applyRecentWatching(snapshot)
                library.recentWatchingStatus = .completed
                updatedRecentWatching = true
            }
            if library.testRecentWatchingStatus != .idle || !library.testRecentWatchingItems.isEmpty,
               let snapshot = try? libraryDatabase.recentLibraryWatching(
                   under: folders,
                   limit: Int.max,
                   includesNeverPlayed: true
               ) {
                library.testRecentWatchingTask?.cancel()
                library.applyTestRecentWatching(snapshot)
                library.testRecentWatchingStatus = .completed
                updatedTestRecentWatching = true
            }
            if let snapshot = try? libraryDatabase.completeLibraryFolderSummaries(under: folders) {
                library.completeLibraryTask?.cancel()
                library.applyCompleteLibrary(snapshot)
                library.completeLibraryStatus = .completed
                updatedCompleteLibrary = true
            }
        }
        if !updatedLibrary {
            library.refreshLibrary(force: true)
        }
        if !updatedRecentWatching {
            library.refreshRecentWatching(force: true)
        }
        if !updatedTestRecentWatching {
            library.refreshLoadedTestRecentWatching(force: true)
        }
        if !updatedCompleteLibrary {
            library.refreshCompleteLibrary(force: true)
        }
    }
}
