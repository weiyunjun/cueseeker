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

/// Runs one atomic multi-folder Index pipeline: scans, parses subtitles, and
/// probes videos across all target folders outside any SQLite write transaction,
/// commits once atomically, then handles legacy metadata retry (if any), cover
/// generation, and presentation refreshes.
private func performBatchIndex(
    folders: [URL],
    batchTimestamp: Date,
    database: IndexingDatabase,
    libraryDatabase: LibraryDatabase,
    coverDatabase: LibraryCoverDatabase,
    coverDirectory: URL,
    displayRenditionCommitToken: LibraryCoverDisplayRenditionCommitToken,
    remoteRouter: RemoteMediaRouter,
    onProgress: @escaping @Sendable (TaskIndexProgress) -> Void
) async throws -> CompletedFolderIndex {
    let runStart = Date()
    let initialFolderName = folders.first.map(IndexingStore.displayName(for:)) ?? ""
    onProgress(
        TaskIndexProgress(
            stage: .scanningFiles,
            folderName: initialFolderName,
            completedFolders: 0,
            totalFolders: 1,
            stageCompleted: 0,
            stageTotal: folders.count
        )
    )

    let result = try SubtitleIndexer(
        subtitleCache: remoteRouter.subtitleCache,
        webdavClient: remoteRouter.webdavClient,
        smbClient: remoteRouter.smbClient,
        ftpClient: remoteRouter.ftpClient,
        nfsClient: remoteRouter.nfsClient,
        videoPlayabilityProbe: { videoFile in
            try PlaybackVideoMetadataIndexer.probePlayableVideo(
                for: videoFile,
                remoteRouter: remoteRouter
            )
        }
    ).index(
        folders: folders,
        into: database,
        batchTimestamp: batchTimestamp
    ) { stage, folder, completed, total in
        let mappedStage: TaskIndexStage = switch stage {
        case .scanningFiles: .scanningFiles
        case .indexingSubtitles: .indexingSubtitles
        case .readingVideoInfo: .readingVideoInfo
        }
        onProgress(
            TaskIndexProgress(
                stage: mappedStage,
                folderName: IndexingStore.displayName(for: folder),
                completedFolders: 0,
                totalFolders: 1,
                stageCompleted: completed,
                stageTotal: total
            )
        )
    }

    var auxiliaryFailures: [IndexingAuxiliaryFailure] = []
    var refreshedAuxiliaryData = false
    var metadataUpdatedVideoPaths: Set<String> = []
    if !Task.isCancelled && !result.pendingVideoMetadataPaths.isEmpty {
        do {
            let metadataResult =
                try PlaybackVideoMetadataIndexer().indexDurations(
                    videoFiles: result.pendingVideoMetadataPaths.map {
                        URL.fromMediaPath($0)
                    },
                    into: libraryDatabase
                ) { read, total in
                    onProgress(
                        TaskIndexProgress(
                            stage: .readingVideoInfo,
                            folderName: initialFolderName,
                            completedFolders: 0,
                            totalFolders: 1,
                            stageCompleted: read,
                            stageTotal: total
                        )
                    )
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
            // Cancelled after publication: keep what was already committed.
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
        let affectedVideoSet = Set(result.affectedVideoPaths).union(metadataUpdatedVideoPaths)
        let affectedFolderSet = Set(result.affectedFolderPaths)
        for (offset, folder) in folders.enumerated() {
            guard !Task.isCancelled else { break }
            let folderName = IndexingStore.displayName(for: folder)
            onProgress(
                TaskIndexProgress(
                    stage: .generatingCovers,
                    folderName: folderName,
                    completedFolders: offset,
                    totalFolders: max(1, folders.count),
                    stageCompleted: 0,
                    stageTotal: 0
                )
            )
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
                    affectedVideoPaths: affectedVideoSet,
                    affectedFolderPaths: affectedFolderSet,
                    into: coverDatabase
                ) { generated, total in
                    onProgress(
                        TaskIndexProgress(
                            stage: .generatingCovers,
                            folderName: folderName,
                            completedFolders: offset,
                            totalFolders: max(1, folders.count),
                            stageCompleted: generated,
                            stageTotal: total
                        )
                    )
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
                break
            } catch {
                auxiliaryFailures.append(
                    IndexingAuxiliaryFailure(
                        kind: .automaticCover,
                        message: L("status.cover_generation_failed", error.localizedDescription)
                    )
                )
            }
        }
    }

    for libraryID in result.libraryIDs {
        let request = result.presentationRefreshRequestsByLibraryID[libraryID] ?? .none
        do {
            switch request {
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

    let elapsedMs = max(0, Date().timeIntervalSince(runStart) * 1000.0)
    AppLogger.shared.info(
        .task,
        "Folder index finished",
        details: "folders=\(folders.count) scanned=\(result.scannedSubtitleFiles) indexed_files=\(result.indexedSubtitleFiles) indexed_cues=\(result.indexedSubtitleEntries) skipped_unchanged=\(result.skippedUnchangedSubtitleFiles) skipped_missing_video=\(result.skippedMissingVideo) skipped_unreadable=\(result.skippedUnreadableSubtitle) failed=\(result.failedFiles.count) elapsed_ms=\(String(format: "%.1f", elapsedMs))"
    )
    for failure in auxiliaryFailures {
        AppLogger.shared.warn(
            .task,
            "Folder index auxiliary warning",
            details: "folders=\(folders.count) message=\"\(failure.message)\""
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

    /// Indexes all target folders atomically (scanning, subtitle parsing, and
    /// video probing happen outside SQLite write transactions, followed by a
    /// single atomic DB commit) and returns the deduplicated in-library video
    /// and subtitle counts within `folders`.
    nonisolated static func runIndex(
        folders: [URL],
        isAllFolders: Bool,
        isForFolderAddition: Bool = false,
        onProgress: @escaping @Sendable (TaskIndexProgress) -> Void,
        store: IndexingStore?
    ) async throws -> TaskIndexResult {
        guard let store else {
            throw CancellationError()
        }
        guard let firstFolder = folders.first else {
            return .zero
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
                displayRenditionCommitToken: LibraryCoverDisplayRenditionCommitGate().beginGeneration(),
                remoteRouter: store.remoteRouter
            )
        }

        guard let context else {
            throw LibraryTaskFailure.databaseNotInitialized
        }

        let batchTimestamp = Date()
        let completed: CompletedFolderIndex
        do {
            completed = try await performBatchIndex(
                folders: folders,
                batchTimestamp: batchTimestamp,
                database: context.database,
                libraryDatabase: context.libraryDatabase,
                coverDatabase: context.coverDatabase,
                coverDirectory: context.coverDirectory,
                displayRenditionCommitToken: context.displayRenditionCommitToken,
                remoteRouter: context.remoteRouter,
                onProgress: onProgress
            )
        } catch is CancellationError {
            await store.finishIndexRun(
                nil,
                folders: folders,
                isForFolderAddition: isForFolderAddition,
                auxiliaryFailures: [],
                refreshedAuxiliaryData: false,
                status: .idle
            )
            throw CancellationError()
        } catch {
            let failedFolder: URL
            if case let SubtitleIndexingError.incomplete(path, _, _) = error {
                failedFolder = folders.first(where: { $0.mediaPath == path })
                    ?? URL.fromMediaPath(path)
            } else {
                failedFolder = firstFolder
            }
            let message = appErrorMessage(for: error)
            await store.finishIndexRun(
                nil,
                folders: folders,
                isForFolderAddition: isForFolderAddition,
                auxiliaryFailures: [],
                refreshedAuxiliaryData: false,
                status: .failed(failedFolder, message)
            )
            throw error
        }

        if Task.isCancelled {
            if !isForFolderAddition,
               !completed.result.changedSubtitlePaths.isEmpty {
                await store.prepareForAutomaticDatabaseCompaction()
                try? context.database.compactStorage()
            }
            await store.finishIndexRun(
                isForFolderAddition ? nil : completed.result,
                folders: folders,
                isForFolderAddition: isForFolderAddition,
                auxiliaryFailures: completed.auxiliaryFailures,
                refreshedAuxiliaryData: completed.refreshedAuxiliaryData,
                status: .idle
            )
            throw CancellationError()
        }

        if !completed.result.changedSubtitlePaths.isEmpty {
            await store.prepareForAutomaticDatabaseCompaction()
            try? context.database.compactStorage()
        }

        await store.finishIndexRun(
            completed.result,
            folders: folders,
            isForFolderAddition: isForFolderAddition,
            auxiliaryFailures: completed.auxiliaryFailures,
            refreshedAuxiliaryData: completed.refreshedAuxiliaryData,
            status: IndexingStatus.completed(
                for: folders,
                result: completed.result,
                isAllFolders: isAllFolders
            )
        )
        let counts = (try? context.libraryDatabase.indexedMediaCounts(under: folders))
            ?? IndexedMediaCounts(videoCount: 0, subtitleCount: 0)
        return TaskIndexResult(
            videoCount: counts.videoCount,
            subtitleCount: counts.subtitleCount
        )
    }

    func finishIndexRun(
        _ aggregateResult: SubtitleIndexingResult?,
        folders: [URL],
        isForFolderAddition: Bool = false,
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
            isForFolderAddition: isForFolderAddition,
            refreshedAuxiliaryData: refreshedAuxiliaryData
        )
    }

    /// Takes back what the Add Folder tasks the previous launch left
    /// unfinished had indexed. Runs before any page is shown, so none sees it.
    @discardableResult
    func discardUnfinishedFolderAdditions(_ folders: [URL]) -> Bool {
        guard !folders.isEmpty, let indexingDatabase else {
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
