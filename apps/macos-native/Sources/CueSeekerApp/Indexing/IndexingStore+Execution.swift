import Foundation
import CueSeekerCore
import CueSeekerPlayback

private struct CompletedFolderIndex: Sendable {
    let result: SubtitleIndexingResult
    let auxiliaryFailures: [IndexingAuxiliaryFailure]
    let refreshedAuxiliaryData: Bool
}

/// What one Index run needs from the store, read once before it starts
/// so the run itself never has to come back to the main actor for it.
private struct IndexRunContext: Sendable {
    let database: IndexingDatabase
    let libraryDatabase: LibraryDatabase
    let coverDatabase: LibraryCoverDatabase
    let coverDirectory: URL
    let displayRenditionCommitToken: LibraryCoverDisplayRenditionCommitToken
    let remoteRouter: RemoteMediaRouter
}

/// Structured task-level failure thrown by library indexing and removal paths.
enum LibraryTaskFailure: LocalizedError {
    case databaseNotInitialized
    case folderIndexRemovalFailed(Error)

    var errorDescription: String? {
        switch self {
        case .databaseNotInitialized:
            return "Database is not initialized"
        case .folderIndexRemovalFailed(let error):
            return "Failed to remove folder index: \(appErrorMessage(for: error))"
        }
    }
}

/// Indexes one folder through the four stages. A removed task stops once the
/// file or cover in hand is done; what earlier stages published stays.
///
/// The folder's subtitles are published at the end of the second stage.
/// Before that a removed task throws and leaves the folder as it was; after
/// it, the stages still to come are skipped but the folder's presentation is
/// still brought up to what was published, so the pages can show it.
private func performFolderIndex(
    folder: URL,
    batchTimestamp: Date,
    database: IndexingDatabase,
    libraryDatabase: LibraryDatabase,
    coverDatabase: LibraryCoverDatabase,
    coverDirectory: URL,
    displayRenditionCommitToken: LibraryCoverDisplayRenditionCommitToken,
    remoteRouter: RemoteMediaRouter,
    onProgress: @escaping @Sendable (TaskIndexStage, Int, Int) -> Void
) async throws -> CompletedFolderIndex {
    let folderStart = Date()
    onProgress(.scanningFiles, 0, 0)
    let result = try SubtitleIndexer(
        subtitleCache: remoteRouter.subtitleCache,
        webdavClient: remoteRouter.webdavClient,
        smbClient: remoteRouter.smbClient,
        ftpClient: remoteRouter.ftpClient,
        nfsClient: remoteRouter.nfsClient
    ).index(
        folder: folder,
        into: database,
        batchTimestamp: batchTimestamp
    ) { indexed, total in
        onProgress(.indexingSubtitles, indexed, total)
    }

    var auxiliaryFailures: [IndexingAuxiliaryFailure] = []
    var refreshedAuxiliaryData = false
    var metadataUpdatedVideoPaths: Set<String> = []
    onProgress(.readingVideoInfo, 0, result.pendingVideoMetadataPaths.count)
    if !Task.isCancelled && !result.pendingVideoMetadataPaths.isEmpty {
        do {
            let metadataResult =
                try PlaybackVideoMetadataIndexer().indexDurations(
                    videoFiles: result.pendingVideoMetadataPaths.map {
                        URL.fromMediaPath($0)
                    },
                    into: libraryDatabase
                ) { read, total in
                    onProgress(.readingVideoInfo, read, total)
                }
            metadataUpdatedVideoPaths = Set(metadataResult.updatedVideoPaths)
            refreshedAuxiliaryData = !metadataResult.updatedVideoPaths.isEmpty
            if let firstFailure = metadataResult.failures.first {
                auxiliaryFailures.append(
                    IndexingAuxiliaryFailure(
                        kind: .videoMetadata,
                        message: L(
                            "status.video_metadata_failed",
                            metadataResult.failures.count,
                            firstFailure.reason
                        )
                    )
                )
            }
        } catch is CancellationError where Task.isCancelled {
            // Removed: the videos read so far are kept, the rest are skipped.
        } catch {
            auxiliaryFailures.append(
                IndexingAuxiliaryFailure(
                    kind: .videoMetadata,
                    message: L("status.video_metadata_refresh_failed", error.localizedDescription)
                )
            )
        }
    }

    if !Task.isCancelled {
        onProgress(.generatingCovers, 0, 0)
        do {
            let coverResult = try await LibraryCoverIndexer(
                configuration: .init(
                    maxConcurrentVideos: LibraryCoverIndexer.recommendedMaxConcurrentVideos(
                        for: folder
                    ),
                    coverDirectory: coverDirectory,
                    displayRenditionCommitToken: displayRenditionCommitToken
                )
            ).indexCovers(
                under: folder,
                affectedVideoPaths: Set(result.affectedVideoPaths).union(metadataUpdatedVideoPaths),
                affectedFolderPaths: Set(result.affectedFolderPaths),
                into: coverDatabase
            ) { generated, total in
                onProgress(.generatingCovers, generated, total)
            }
            if coverResult.generatedCoverCount > 0 || coverResult.generatedDisplayCoverCount > 0 {
                refreshedAuxiliaryData = true
            }
            if coverResult.failedCoverCount > 0 || coverResult.failedDisplayCoverCount > 0 {
                auxiliaryFailures.append(
                    IndexingAuxiliaryFailure(
                        kind: .automaticCover,
                        message: L(
                            "status.cover_generation_failed_counts",
                            coverResult.failedCoverCount,
                            coverResult.failedDisplayCoverCount
                        )
                    )
                )
            }
        } catch is CancellationError where Task.isCancelled {
            // Removed: the covers already made are kept, the rest are skipped.
        } catch {
            auxiliaryFailures.append(
                IndexingAuxiliaryFailure(
                    kind: .automaticCover,
                    message: L("status.cover_generation_failed", error.localizedDescription)
                )
            )
        }
    }

    if let libraryID = result.libraryID {
        do {
            switch result.presentationRefreshRequest {
            case .none:
                break
            case .affectedFolders(let folderPaths):
                try libraryDatabase.refreshPresentationAfterIndexedContentChange(
                    affectedFolderPaths: Set(folderPaths),
                    clearingRetryForLibraryID: libraryID
                )
                refreshedAuxiliaryData = true
            case .fullLibrary:
                try libraryDatabase.refreshPresentationAfterIndexedContentChange(
                    libraryID: libraryID
                )
                refreshedAuxiliaryData = true
            }
        } catch {
            auxiliaryFailures.append(
                IndexingAuxiliaryFailure(
                    kind: .libraryPresentation,
                    message: L("status.library_presentation_failed", error.localizedDescription)
                )
            )
        }
    }

    let elapsedMs = max(0, Date().timeIntervalSince(folderStart) * 1000.0)
    let folderLabel = IndexingStore.displayName(for: folder)
    AppLogger.shared.info(
        .task,
        "Folder index finished",
        details: "folder=\"\(folderLabel)\" scanned=\(result.scannedSubtitleFiles) indexed_files=\(result.indexedSubtitleFiles) indexed_cues=\(result.indexedSubtitleEntries) skipped_unchanged=\(result.skippedUnchangedSubtitleFiles) skipped_missing_video=\(result.skippedMissingVideo) skipped_unreadable=\(result.skippedUnreadableSubtitle) failed=\(result.failedFiles.count) elapsed_ms=\(String(format: "%.1f", elapsedMs))"
    )
    for failure in auxiliaryFailures {
        AppLogger.shared.warn(
            .task,
            "Folder index auxiliary warning",
            details: "folder=\"\(folderLabel)\" message=\"\(failure.message)\""
        )
    }

    return CompletedFolderIndex(
        result: result,
        auxiliaryFailures: auxiliaryFailures,
        refreshedAuxiliaryData: refreshedAuxiliaryData
    )
}

@MainActor
extension IndexingStore {
    nonisolated static func runRename(
        _ request: LibraryRenameRequest,
        onStage: @escaping @Sendable (TaskRenameStage) -> Void,
        store: IndexingStore?
    ) async throws {
        guard let store else {
            throw CancellationError()
        }
        let (database, remoteRouter) = await MainActor.run {
            (store.indexingDatabase, store.remoteRouter)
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
            store.coordinator?.applyCompletedRename(plan)
        }
    }

    /// Indexes the folders one after another and answers how many subtitle
    /// files were indexed.
    ///
    /// A removed task stops once the file or cover in hand is done and keeps
    /// what earlier folders already published; a folder that fails ends the
    /// run and reports itself, as the File page always showed it.
    nonisolated static func runIndex(
        folders: [URL],
        isAllFolders: Bool,
        isForFolderAddition: Bool = false,
        onProgress: @escaping @Sendable (TaskIndexProgress) -> Void,
        store: IndexingStore?
    ) async throws -> Int {
        guard let store, let firstFolder = folders.first else {
            throw CancellationError()
        }

        let context = await MainActor.run { () -> IndexRunContext? in
            guard let database = store.indexingDatabase,
                  let libraryDatabase = store.libraryDatabase,
                  let coverDatabase = store.libraryCoverDatabase
            else {
                store.indexingStatus = .failed(
                    firstFolder,
                    L("status.database_not_initialized")
                )
                return nil
            }

            store.removedFolderNotice = nil
            store.auxiliaryFailures = []
            store.indexingStatus = IndexingStatus.running(
                for: folders,
                at: 0,
                isAllFolders: isAllFolders
            )
            return IndexRunContext(
                database: database,
                libraryDatabase: libraryDatabase,
                coverDatabase: coverDatabase,
                coverDirectory: store.libraryCoverDirectory,
                displayRenditionCommitToken: store.coordinator?.library.libraryDisplayRenditionCommitGate.beginGeneration()
                    ?? LibraryCoverDisplayRenditionCommitGate().beginGeneration(),
                remoteRouter: store.remoteRouter
            )
        }

        guard let context else {
            throw LibraryTaskFailure.databaseNotInitialized
        }

        let batchTimestamp = Date()
        var aggregateResult: SubtitleIndexingResult?
        var auxiliaryFailures: [IndexingAuxiliaryFailure] = []
        var refreshedAuxiliaryData = false
        var indexedSubtitleFiles = 0

        for (offset, folder) in folders.enumerated() {
            if Task.isCancelled {
                break
            }

            await MainActor.run {
                store.indexingStatus = IndexingStatus.running(
                    for: folders,
                    at: offset,
                    isAllFolders: isAllFolders
                )
            }

            let folderName = IndexingStore.displayName(for: folder)

            do {
                let completed = try await performFolderIndex(
                    folder: folder,
                    batchTimestamp: batchTimestamp,
                    database: context.database,
                    libraryDatabase: context.libraryDatabase,
                    coverDatabase: context.coverDatabase,
                    coverDirectory: context.coverDirectory,
                    displayRenditionCommitToken: context.displayRenditionCommitToken,
                    remoteRouter: context.remoteRouter
                ) { stage, stageCompleted, stageTotal in
                    onProgress(
                        TaskIndexProgress(
                            stage: stage,
                            folderName: folderName,
                            completedFolders: offset,
                            totalFolders: folders.count,
                            stageCompleted: stageCompleted,
                            stageTotal: stageTotal
                        )
                    )
                }

                auxiliaryFailures.append(contentsOf: completed.auxiliaryFailures)
                refreshedAuxiliaryData = refreshedAuxiliaryData || completed.refreshedAuxiliaryData
                indexedSubtitleFiles += completed.result.indexedSubtitleFiles
                if var currentResult = aggregateResult {
                    currentResult.formUnion(completed.result)
                    aggregateResult = currentResult
                } else {
                    aggregateResult = completed.result
                }
            } catch is CancellationError {
                break
            } catch {
                if !isForFolderAddition,
                   let aggregateResult,
                   !aggregateResult.changedSubtitlePaths.isEmpty {
                    await store.prepareForAutomaticDatabaseCompaction()
                    try? context.database.compactStorage()
                }
                let message = appErrorMessage(for: error)
                await store.finishIndexRun(
                    aggregateResult,
                    folders: folders,
                    auxiliaryFailures: auxiliaryFailures,
                    refreshedAuxiliaryData: refreshedAuxiliaryData,
                    status: .failed(folder, message)
                )
                throw error
            }
        }

        guard !Task.isCancelled, let aggregateResult else {
            if !isForFolderAddition,
               let aggregateResult,
               !aggregateResult.changedSubtitlePaths.isEmpty {
                await store.prepareForAutomaticDatabaseCompaction()
                try? context.database.compactStorage()
            }
            await store.finishIndexRun(
                aggregateResult,
                folders: folders,
                auxiliaryFailures: auxiliaryFailures,
                refreshedAuxiliaryData: refreshedAuxiliaryData,
                status: .idle
            )
            throw CancellationError()
        }

        if !aggregateResult.changedSubtitlePaths.isEmpty {
            await store.prepareForAutomaticDatabaseCompaction()
            try? context.database.compactStorage()
        }

        await store.finishIndexRun(
            aggregateResult,
            folders: folders,
            auxiliaryFailures: auxiliaryFailures,
            refreshedAuxiliaryData: refreshedAuxiliaryData,
            status: IndexingStatus.completed(
                for: folders,
                result: aggregateResult,
                isAllFolders: isAllFolders
            )
        )
        return indexedSubtitleFiles
    }

    func finishIndexRun(
        _ aggregateResult: SubtitleIndexingResult?,
        folders: [URL],
        auxiliaryFailures: [IndexingAuxiliaryFailure],
        refreshedAuxiliaryData: Bool,
        status: IndexingStatus
    ) {
        indexingStatus = status
        self.auxiliaryFailures = auxiliaryFailures

        guard let aggregateResult else {
            return
        }
        coordinator?.applyCompletedIndexRun(
            aggregateResult,
            folders: folders,
            refreshedAuxiliaryData: refreshedAuxiliaryData
        )
    }

    /// Takes back what the Add Folder tasks the previous launch left
    /// unfinished had indexed. Runs before any page is shown, so none sees it.
    @discardableResult
    func discardUnfinishedFolderAdditions(_ folders: [URL]) -> Bool {
        guard let indexingDatabase, !folders.isEmpty else {
            return false
        }

        for folder in folders
        where LibraryRootGroups.coveringRoot(of: folder, in: selectedFolders) == nil {
            do {
                try indexingDatabase.removeIndexedFolder(
                    folder,
                    keepingNestedRoots: LibraryRootGroups.representatives(
                        inside: folder,
                        of: selectedFolders
                    )
                )
                RemoteMediaRouter.shared.removeConfiguration(for: folder)
            } catch {
                AppLogger.shared.warn(
                    .task,
                    "Failed to roll back unfinished folder addition",
                    details: "folder=\"\(IndexingStore.displayName(for: folder))\" error=\"\(error.localizedDescription)\""
                )
            }
        }
        return true
    }

    func fileStatusTargetTaskID(for statusInfo: FileStatusInfo) -> Int64? {
        guard let tasks else {
            return nil
        }
        switch statusInfo {
        case .inProgress:
            return tasks.activeFileStatusTaskID
                ?? tasks.current.first(where: { $0.record.kind.isFileStatusTask })?.id
        case .completed, .failed:
            return tasks.lastFileStatusNoticeTaskID
                ?? tasks.activeFileStatusTaskID
        case .idle:
            guard lastUpdatedDate != nil else {
                return nil
            }
            return lastUpdatedTaskID
                ?? tasks.lastCompletedFileStatusTaskID
        }
    }

    @discardableResult
    func openCurrentFileStatusTaskDetail() -> Bool {
        guard canOpenFileStatusTaskDetail else {
            return false
        }
        openFileStatusTaskDetail(for: currentFileStatusInfo)
        return true
    }

    func openFileStatusTaskDetail(for statusInfo: FileStatusInfo) {
        if case .idle = statusInfo, lastUpdatedDate == nil {
            return
        }
        guard let tasks,
              let taskID = fileStatusTargetTaskID(for: statusInfo),
              tasks.taskDetailSnapshot(for: taskID) != nil
        else {
            toast?.show(TaskToastRequest.taskRecordNotFound)
            return
        }
        tasks.openTaskDetail(id: taskID)
    }

    func prepareForAutomaticDatabaseCompaction() {
        databaseStorageStatsTask?.cancel()
        databaseStorageStatsTask = nil
        if case .loadingStats = databaseMaintenanceStatus {
            databaseMaintenanceStatus = .idle
        }
        coordinator?.library.cancelDatabaseReadTasksBeforeIndexing()
    }

    func refreshDatabaseStorageStats() {
        guard !folderRemovalStatus.isRemoving,
              !databaseMaintenanceStatus.isCompacting
        else {
            return
        }

        databaseStorageStatsTask?.cancel()
        guard indexingDatabase != nil, let databaseURL else {
            databaseMaintenanceStatus = .failed(L("status.database_not_initialized"))
            return
        }

        databaseMaintenanceStatus = .loadingStats
        databaseStorageStatsTask = Task {
            do {
                let stats = try await Task.detached(priority: .utility) {
                    let maintenance = try DatabaseMaintenanceDatabase(
                        path: databaseURL,
                        access: .readOnly
                    )
                    return try maintenance.storageStats()
                }.value

                guard !Task.isCancelled else {
                    return
                }

                databaseStorageStats = stats
                databaseMaintenanceStatus = .idle
            } catch {
                guard !Task.isCancelled else {
                    return
                }

                databaseMaintenanceStatus = .failed(appErrorMessage(for: error))
            }
        }
    }

    func performDatabaseCompaction(beforeCompacting: () -> Void) {
        guard indexingDatabase != nil, let databaseURL else {
            databaseMaintenanceStatus = .failed(L("status.database_not_initialized"))
            return
        }

        let statsBefore: DatabaseStorageStats
        do {
            let maintenance = try DatabaseMaintenanceDatabase(
                path: databaseURL,
                access: .readOnly
            )
            statsBefore = try maintenance.storageStats()
        } catch {
            databaseMaintenanceStatus = .failed(appErrorMessage(for: error))
            return
        }

        if let availableBytes = Self.availableDiskSpaceBytes(for: databaseURL),
           !statsBefore.hasEnoughDiskSpaceForCompaction(availableBytes: availableBytes) {
            databaseMaintenanceStatus = .failed(L("status.not_enough_disk_space"))
            return
        }

        databaseStorageStatsTask?.cancel()
        beforeCompacting()
        databaseStorageStats = statsBefore
        databaseMaintenanceStatus = .compacting
        AppLogger.shared.info(
            .database,
            "Database compaction started",
            details: "db_bytes=\(statsBefore.databaseFileBytes) wal_bytes=\(statsBefore.walFileBytes) freelist_bytes=\(statsBefore.freelistBytes)"
        )

        databaseCompactionTask = Task {
            do {
                let statsAfter = try await Task.detached(priority: .utility) {
                    let maintenance = try DatabaseMaintenanceDatabase(path: databaseURL)
                    try maintenance.compactStorage()
                    return try maintenance.storageStats()
                }.value

                guard !Task.isCancelled else {
                    return
                }

                databaseStorageStats = statsAfter
                let bytesBefore = statsBefore.databaseFileBytes + statsBefore.walFileBytes
                let bytesAfter = statsAfter.databaseFileBytes + statsAfter.walFileBytes
                let reclaimedBytes = max(0, bytesBefore - bytesAfter)
                AppLogger.shared.info(
                    .database,
                    "Database compaction completed",
                    details: "reclaimed_bytes=\(reclaimedBytes) db_bytes=\(statsAfter.databaseFileBytes)"
                )
                databaseMaintenanceStatus = .completed(
                    L("status.reclaimed", FileSizeFormatter.format(bytes: reclaimedBytes))
                )
            } catch {
                guard !Task.isCancelled else {
                    return
                }

                let errorText = appErrorMessage(for: error)
                AppLogger.shared.error(
                    .database,
                    "Database compaction failed",
                    details: "error=\"\(errorText)\""
                )
                databaseMaintenanceStatus = .failed(errorText)
            }
        }
    }

    private static func availableDiskSpaceBytes(for databaseURL: URL) -> Int64? {
        let directory = databaseURL.deletingLastPathComponent()
        let attributes = try? FileManager.default.attributesOfFileSystem(forPath: directory.path)
        return (attributes?[.systemFreeSize] as? NSNumber)?.int64Value
    }
}
