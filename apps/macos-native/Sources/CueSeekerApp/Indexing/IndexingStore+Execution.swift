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
    let databaseURL: URL?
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
    case insufficientLocalStorageSpace

    var errorDescription: String? {
        switch self {
        case .databaseNotInitialized:
            return "Database is not initialized"
        case .folderIndexRemovalFailed(let error):
            return "Failed to remove folder index: \(appErrorMessage(for: error))"
        case .insufficientLocalStorageSpace:
            return "Not enough local storage space."
        }
    }
}

private func availableLocalDiskSpaceBytes(for url: URL) -> Int64? {
    var cursor = url.hasDirectoryPath ? url : url.deletingLastPathComponent()
    let fm = FileManager.default
    while !fm.fileExists(atPath: cursor.path) {
        let parent = cursor.deletingLastPathComponent()
        if parent.path == cursor.path { break }
        cursor = parent
    }
    return (try? fm.attributesOfFileSystem(forPath: cursor.path)[.systemFreeSize] as? NSNumber)?.int64Value
}

private func verifySufficientLocalStorage(
    databaseURL: URL?,
    coverDirectory: URL,
    preparedCovers: LibraryCoverCandidateScorer.PreparedCovers
) throws {
    let coverBytes: Int64 = preparedCovers.generationResults.reduce(Int64(0)) {
        $0 + Int64($1.masterData?.count ?? 0) + Int64($1.displayRendition?.data.count ?? 0)
    } + preparedCovers.displayBackfills.reduce(Int64(0)) { $0 + Int64($1.encodedRendition?.data.count ?? 0) }
    let headroom: Int64 = 16 * 1024 * 1024
    if let databaseURL {
        let sizeOf: (URL) -> Int64 = { (try? FileManager.default.attributesOfItem(atPath: $0.path)[.size] as? NSNumber)?.int64Value ?? 0 }
        let dbBytes = sizeOf(databaseURL) + sizeOf(URL(fileURLWithPath: databaseURL.path + "-wal"))
        if let dbFree = availableLocalDiskSpaceBytes(for: databaseURL), dbFree < max(headroom, dbBytes + headroom) {
            throw LibraryTaskFailure.insufficientLocalStorageSpace
        }
    }
    if let coverFree = availableLocalDiskSpaceBytes(for: coverDirectory), coverFree < max(headroom, coverBytes + headroom) {
        throw LibraryTaskFailure.insufficientLocalStorageSpace
    }
}

/// Runs one atomic single-folder Index pipeline: scans, parses subtitles, probes
/// videos, and generates covers in memory outside any SQLite write transaction,
/// then verifies cancellation, local volume online status, and local disk space
/// at 95% before entering the irreversible Stage 5 commit and optimization step.
private func performFolderIndex(
    folder: URL,
    batchTimestamp: Date,
    database: IndexingDatabase,
    databaseURL: URL?,
    libraryDatabase: LibraryDatabase,
    coverDatabase: LibraryCoverDatabase,
    coverDirectory: URL,
    displayRenditionCommitToken: LibraryCoverDisplayRenditionCommitToken,
    remoteRouter: RemoteMediaRouter,
    onBeforeCompaction: (@Sendable () async -> Void)? = nil,
    onProgress: @escaping @Sendable (TaskIndexProgress) -> Void
) async throws -> CompletedFolderIndex {
    let runStart = Date()
    onProgress(TaskIndexProgress(stage: .scanningFiles))

    let watchdog = IndexReadWatchdog(folder: folder)
    watchdog.start()
    defer { watchdog.stop() }

    let indexer = SubtitleIndexer(
        subtitleCache: remoteRouter.subtitleCache,
        webdavClient: remoteRouter.webdavClient,
        smbClient: remoteRouter.smbClient,
        ftpClient: remoteRouter.ftpClient,
        nfsClient: remoteRouter.nfsClient,
        videoPlayabilityProbe: { videoFile in
            try PlaybackVideoMetadataIndexer.probePlayableVideo(
                for: videoFile,
                remoteRouter: remoteRouter,
                verifyLocalFile: false
            )
        }
    )

    guard let preparedBatch = try await watchdog.runDetached({
        try indexer.prepareIndex(
            folders: [folder],
            into: database,
            batchTimestamp: batchTimestamp,
            onStageProgress: { stage, _, completed, total in
                switch stage {
                case .scanningFiles:
                    onProgress(TaskIndexProgress(stage: .scanningFiles, scannedFolderCount: completed))
                case .indexingSubtitles:
                    onProgress(TaskIndexProgress(stage: .indexingSubtitles, stageCompleted: completed, stageTotal: total))
                case .readingVideoInfo:
                    onProgress(TaskIndexProgress(stage: .readingVideoInfo, stageCompleted: completed, stageTotal: total))
                }
            }
        )
    }) else {
        throw SubtitleIndexingError.noValidPairs(path: folder.mediaPath)
    }

    var auxiliaryFailures: [IndexingAuxiliaryFailure] = []
    let coverIndexer = LibraryCoverIndexer(
        configuration: .init(
            maxConcurrentVideos: LibraryCoverIndexer.recommendedMaxConcurrentVideos(
                for: folder
            ),
            coverDirectory: coverDirectory,
            displayRenditionCommitToken: displayRenditionCommitToken
        )
    )

    onProgress(TaskIndexProgress(stage: .generatingCovers))

    let verifyRootReachable: @Sendable () throws -> Void = {
        if folder.isRemoteMediaURL {
            try remoteRouter.verifyRootDirectoryReachable(at: folder)
        } else {
            try indexer.validateLocalVolumes(for: preparedBatch)
        }
    }

    let preparedCovers = try await coverIndexer.prepareCovers(
        videos: preparedBatch.coverCandidateVideos,
        affectedVideoPaths: preparedBatch.reprobedVideoPaths,
        from: coverDatabase,
        remoteRouter: remoteRouter,
        watchdog: watchdog,
        verifyRootReachable: verifyRootReachable
    ) { generated, total in
        onProgress(
            TaskIndexProgress(
                stage: .generatingCovers,
                stageCompleted: generated,
                stageTotal: total
            )
        )
    }

    // Pre-Stage-5 gate at 95%: verify cancellation, local volume connectivity,
    // and local disk space before crossing the irreversible commit boundary.
    if let abortError = watchdog.currentAbortError() {
        throw abortError
    }
    try Task.checkCancellation()
    try await watchdog.runDetached {
        try indexer.validateLocalVolumes(for: preparedBatch)
    }
    try verifySufficientLocalStorage(
        databaseURL: databaseURL,
        coverDirectory: coverDirectory,
        preparedCovers: preparedCovers
    )
    watchdog.stop()

    guard TaskCommitCutoffContext.current?.tryBeginCommit() ?? true else {
        throw CancellationError()
    }

    onProgress(TaskIndexProgress(stage: .optimizingDatabase))

    let result = try indexer.commitPreparedIndex(preparedBatch, into: database)
    var refreshedAuxiliaryData = result.refreshedVideoMetadata

    do {
        let coverResult = try coverIndexer.commitPreparedCovers(
            preparedCovers,
            under: [folder],
            affectedFolderPaths: Set(result.affectedFolderPaths),
            into: coverDatabase
        )
        if coverResult.generatedCoverCount > 0 || coverResult.generatedDisplayCoverCount > 0 {
            refreshedAuxiliaryData = true
        }
        if coverResult.failedCoverCount > 0 || coverResult.failedDisplayCoverCount > 0 {
            auxiliaryFailures.append(
                IndexingAuxiliaryFailure(
                    kind: .automaticCover,
                    message: "Automatic cover generation failed for \(coverResult.failedCoverCount) cover(s) and \(coverResult.failedDisplayCoverCount) display rendition(s)."
                )
            )
        }
    } catch {
        auxiliaryFailures.append(
            IndexingAuxiliaryFailure(
                kind: .automaticCover,
                message: "Automatic cover generation failed: \(error.localizedDescription)"
            )
        )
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
                    message: "Library presentation refresh failed: \(error.localizedDescription)"
                )
            )
        }
    }

    if !result.changedSubtitlePaths.isEmpty {
        onProgress(
            TaskIndexProgress(
                stage: .optimizingDatabase,
                stageCompleted: 1,
                stageTotal: 2
            )
        )
        await onBeforeCompaction?()
        try? database.compactStorage()
    }
    onProgress(
        TaskIndexProgress(
            stage: .optimizingDatabase,
            stageCompleted: 1,
            stageTotal: 1
        )
    )

    let elapsedMs = max(0, Date().timeIntervalSince(runStart) * 1000.0)
    AppLogger.shared.info(
        .task,
        "Folder index finished",
        details: "folder=\"\(IndexingStore.displayName(for: folder))\" scanned=\(result.scannedSubtitleFiles) indexed_files=\(result.indexedSubtitleFiles) indexed_cues=\(result.indexedSubtitleEntries) skipped_unchanged=\(result.skippedUnchangedSubtitleFiles) skipped_missing_video=\(result.skippedMissingVideo) skipped_unreadable=\(result.skippedUnreadableSubtitle) failed=\(result.failedFiles.count) elapsed_ms=\(String(format: "%.1f", elapsedMs))"
    )
    for failure in auxiliaryFailures {
        AppLogger.shared.warn(
            .task,
            "Folder index auxiliary warning",
            details: "folder=\"\(IndexingStore.displayName(for: folder))\" message=\"\(failure.message)\""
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
    /// Indexes one folder atomically (scanning, subtitle parsing, video probing,
    /// and in-memory cover generation happen before any SQLite write transaction)
    /// and returns the resulting deduplicated media counts and change details.
    nonisolated static func runIndex(
        folder: URL,
        isForFolderAddition: Bool = false,
        onProgress: @escaping @Sendable (TaskIndexProgress) -> Void,
        store: IndexingStore?
    ) async throws -> TaskIndexResult {
        guard let store else {
            throw CancellationError()
        }

        let context = await MainActor.run { () -> IndexRunContext? in
            guard let database = store.indexingDatabase,
                  let libraryDatabase = store.libraryDatabase,
                  let coverDatabase = store.libraryCoverDatabase
            else {
                store.indexingStatus = .failed(
                    folder,
                    L("status.database_not_initialized")
                )
                return nil
            }

            store.operationNotice = nil
            store.removedFolderNotice = nil
            store.auxiliaryFailures = []
            store.indexingStatus = .indexing(folder)
            return IndexRunContext(
                database: database,
                databaseURL: store.databaseURL,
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
            completed = try await performFolderIndex(
                folder: folder,
                batchTimestamp: batchTimestamp,
                database: context.database,
                databaseURL: context.databaseURL,
                libraryDatabase: context.libraryDatabase,
                coverDatabase: context.coverDatabase,
                coverDirectory: context.coverDirectory,
                displayRenditionCommitToken: context.displayRenditionCommitToken,
                remoteRouter: context.remoteRouter,
                onBeforeCompaction: {
                    await store.prepareForAutomaticDatabaseCompaction()
                },
                onProgress: onProgress
            )
        } catch is CancellationError {
            await store.finishIndexRun(
                nil,
                folder: folder,
                isForFolderAddition: isForFolderAddition,
                auxiliaryFailures: [],
                refreshedAuxiliaryData: false,
                status: .idle
            )
            throw CancellationError()
        } catch {
            let message = appErrorMessage(for: error)
            await store.finishIndexRun(
                nil,
                folder: folder,
                isForFolderAddition: isForFolderAddition,
                auxiliaryFailures: [],
                refreshedAuxiliaryData: false,
                status: .failed(folder, message)
            )
            throw error
        }

        await store.finishIndexRun(
            completed.result,
            folder: folder,
            isForFolderAddition: isForFolderAddition,
            auxiliaryFailures: completed.auxiliaryFailures,
            refreshedAuxiliaryData: completed.refreshedAuxiliaryData,
            status: .completed(folder, completed.result)
        )
        return TaskIndexResult(
            folderCount: completed.result.mediaCounts.folderCount,
            videoCount: completed.result.mediaCounts.videoCount,
            subtitleCount: completed.result.mediaCounts.subtitleCount,
            changeDetails: completed.result.changeDetails
        )
    }

    func finishIndexRun(
        _ aggregateResult: SubtitleIndexingResult?,
        folder: URL,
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
            folder: folder,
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
        coordinator?.library.cancelDatabaseReadTasksBeforeIndexing()
    }
}
