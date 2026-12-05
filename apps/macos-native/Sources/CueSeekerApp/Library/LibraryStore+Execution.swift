import AppKit
import Foundation
import CueSeekerCore
import CueSeekerPlayback

@MainActor
extension LibraryStore {
    private var selectedFolders: [URL] {
        coordinator?.indexing.selectedFolders ?? []
    }

    func beginChangingLibraryCover(
        target: LibraryUserCoverTarget,
        currentCoverPath: String?,
        currentCoverRevision: String?
    ) {
        let startedAt = DebugInteractionLatencyProbe.now()
        guard coverEditingSession == nil else {
            return
        }

        coverEditingSession = LibraryCoverEditingSession(
            target: target,
            currentCoverPath: currentCoverPath,
            currentCoverRevision: currentCoverRevision
        )
        DebugInteractionLatencyProbe.beginDialogOpen(
            dialogID: "library_edit_cover",
            trigger: "change_cover",
            startedAt: startedAt,
            syncPrepFinishedAt: DebugInteractionLatencyProbe.now()
        )
    }

    func beginChoosingLibraryCover(_ session: LibraryCoverEditingSession) {
        let startedAt = DebugInteractionLatencyProbe.now()
        guard coverEditingSession?.id == session.id,
              !session.isSaving
        else {
            return
        }

        let panel = NSOpenPanel()
        let delegate = LibraryCoverOpenPanelDelegate()
        panel.delegate = delegate
        panel.title = L("cover.choose_cover_image")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.resolvesAliases = true
        panel.allowedContentTypes = LibraryCoverOpenPanelPolicy.allowedContentTypes
        panel.allowsOtherFileTypes = false
        let panelPresentedAt = DebugInteractionLatencyProbe.now()

        let completion: (NSApplication.ModalResponse) -> Void = {
            [weak self, weak session, delegate] response in
            _ = delegate
            DebugInteractionLatencyProbe.recordSystemFilePanel(
                panelType: "NSOpenPanel",
                trigger: "library_choose_cover",
                mode: "sheet_or_modal",
                startedAt: startedAt,
                panelPresentedAt: panelPresentedAt,
                didSelect: response == .OK
            )
            guard let self,
                  let session,
                  response == .OK,
                  let sourceURL = panel.url,
                  self.coverEditingSession?.id == session.id
            else {
                return
            }

            let cropTransitionStartedAt = DebugInteractionLatencyProbe.now()
            self.libraryCoverImportTask?.cancel()
            self.libraryCoverImportTask = Task { [weak self, weak session] in
                do {
                    let source = try await Task.detached(priority: .userInitiated) {
                        try LibraryUserCoverProcessor.loadSource(at: sourceURL)
                    }.value
                    try Task.checkCancellation()
                    guard let self,
                          let session,
                          self.coverEditingSession?.id == session.id
                    else {
                        return
                    }
                    let asyncLoadFinishedAt = DebugInteractionLatencyProbe.now()
                    session.selectSource(source)
                    DebugInteractionLatencyProbe.recordDialogInternalTransition(
                        dialogID: "library_edit_cover",
                        transition: "enter_crop_editor",
                        trigger: "choose_image",
                        startedAt: cropTransitionStartedAt,
                        syncPrepFinishedAt: cropTransitionStartedAt,
                        asyncLoadFinishedAt: asyncLoadFinishedAt
                    )
                } catch is CancellationError {
                    return
                } catch {
                    AppLogger.shared.error(
                        .database,
                        "Failed to load Library cover source",
                        details: "error=\"\(error.localizedDescription)\""
                    )
                }
            }
        }

        SystemSheetPresentation.presentFilePanel(panel, completionHandler: completion)
    }

    func cancelLibraryCoverEditing() {
        guard coverEditingSession?.isSaving != true else {
            return
        }
        libraryCoverImportTask?.cancel()
        libraryCoverImportTask = nil
        coverEditingSession = nil
    }

    func saveLibraryCoverEditing(_ session: LibraryCoverEditingSession) {
        guard coverEditingSession?.id == session.id,
              !session.isSaving,
              let source = session.selectedSource,
              let libraryUserCoverService
        else {
            return
        }

        session.isSaving = true
        libraryCoverSaveTask = Task { [weak self, weak session] in
            guard let self, let session else {
                return
            }
            do {
                let result = try await libraryUserCoverService.save(
                    source: source,
                    cropRect: session.cropRect,
                    target: session.target
                )
                guard self.coverEditingSession?.id == session.id else {
                    return
                }
                self.applyLibraryUserCoverSave(result, target: session.target)
                AppLogger.shared.info(
                    .library,
                    "Library custom cover saved",
                    fields: [("target", session.target.invalidationDescription)]
                )
                session.isSaving = false
                self.coverEditingSession = nil
            } catch {
                guard self.coverEditingSession?.id == session.id else {
                    return
                }
                session.isSaving = false
                AppLogger.shared.error(
                    .database,
                    "Failed to save Library cover",
                    details: "error=\"\(error.localizedDescription)\""
                )
            }
        }
    }

    func applyLibraryUserCoverSave(
        _ result: LibraryUserCoverSaveResult,
        target: LibraryUserCoverTarget
    ) {
        applyUserCoverSave(result, target: target)
    }

    func refreshLibrary(
        force: Bool = false,
        preservesExistingSnapshot: Bool = false
    ) {
        if !force && routeState?.panelMode == .testLibrary {
            libraryNeedsReloadAfterIndexedMutation = true
            return
        }
        libraryTask?.cancel()

        let folders = selectedFolders
        guard !folders.isEmpty else {
            applyLibraryPresentation([])
            libraryStatus = .idle
            return
        }

        let hasExistingSnapshot = libraryStatus == .completed
            || !libraryVideos.isEmpty
            || !libraryFolderGroups.isEmpty
        if !preservesExistingSnapshot || !hasExistingSnapshot {
            libraryStatus = .loading
        }
        guard let database = libraryDatabase else {
            applyLibraryPresentation([])
            libraryStatus = .failed(L("status.database_not_initialized"))
            return
        }
        libraryTask = Task { [weak self] in
            do {
                let snapshot = try await Task.detached(priority: .userInitiated) {
                    return try database.libraryPresentation(under: folders)
                }.value

                guard !Task.isCancelled else {
                    return
                }

                self?.applyLibraryPresentation(snapshot)
                if self?.libraryStatus != .completed {
                    self?.libraryStatus = .completed
                }
            } catch {
                guard !Task.isCancelled else {
                    return
                }

                self?.applyLibraryPresentation([])
                self?.libraryStatus = .failed(appErrorMessage(for: error))
            }
        }
    }

    func hydrateLibraryAsync() {
        let folders = selectedFolders
        guard !folders.isEmpty else {
            if libraryStatus != .idle
                || !libraryVideos.isEmpty
                || !libraryFolderGroups.isEmpty
            {
                applyLibraryPresentation([])
                libraryStatus = .idle
            }
            return
        }
        guard libraryStatus != .completed,
              let database = libraryDatabase,
              libraryStatus != .loading
        else {
            return
        }

        libraryStatus = .loading
        libraryTask?.cancel()
        libraryTask = Task { [weak self] in
            do {
                let snapshot = try await Task.detached(priority: .userInitiated) {
                    try database.libraryPresentation(under: folders)
                }.value

                guard !Task.isCancelled else { return }

                self?.applyLibraryPresentation(snapshot)
                self?.libraryStatus = .completed
            } catch {
                guard !Task.isCancelled else { return }
                AppLogger.shared.error(
                    .database,
                    "Failed to hydrate Library asynchronously",
                    details: "error=\"\(error.localizedDescription)\""
                )
                self?.libraryStatus = .failed(appErrorMessage(for: error))
            }
        }
    }

    func hydrateRecentWatchingAsync() {
        ensureLibraryDisplayRenditionsAsync()
        if selectedFolders.isEmpty {
            if recentWatchingStatus != .idle || !recentWatchingItems.isEmpty {
                refreshRecentWatching(force: true)
            }
            return
        }
        guard recentWatchingStatus != .completed else {
            return
        }
        if case .loading = recentWatchingStatus, recentWatchingTask != nil {
            return
        }
        refreshRecentWatching(force: true)
    }

    func hydrateTestRecentWatchingAsync() {
        ensureLibraryDisplayRenditionsAsync()
        if selectedFolders.isEmpty {
            if testRecentWatchingStatus != .idle || !testRecentWatchingItems.isEmpty {
                refreshTestRecentWatching()
            }
            return
        }
        guard testRecentWatchingStatus != .completed else {
            return
        }
        if case .loading = testRecentWatchingStatus, testRecentWatchingTask != nil {
            return
        }
        refreshTestRecentWatching()
    }

    func hydrateCompleteLibraryAsync() {
        ensureLibraryDisplayRenditionsAsync()
        if selectedFolders.isEmpty {
            if completeLibraryStatus != .idle
                || !completeLibraryFolderSummaries.isEmpty
            {
                refreshCompleteLibrary(force: true)
            }
            return
        }
        guard completeLibraryStatus != .completed else {
            return
        }
        if case .loading = completeLibraryStatus, completeLibraryTask != nil {
            return
        }
        refreshCompleteLibrary(force: true)
    }

    func ensureLibraryDisplayRenditionsAsync() {
        let folders = selectedFolders
        let isIndexingBusy = coordinator.map {
            $0.indexing.indexingStatus.isIndexing
                || $0.indexing.folderRemovalStatus.isRemoving
                || $0.indexing.databaseMaintenanceStatus.isCompacting
        } ?? false
        guard !folders.isEmpty,
              let database = libraryCoverDatabase,
              !isIndexingBusy
        else {
            return
        }

        let scopeKey = libraryDisplayRenditionScopeKey(for: folders)
        guard libraryDisplayRenditionAttemptedScopeKey != scopeKey,
              libraryDisplayRenditionTask == nil
        else {
            return
        }

        let commitToken = libraryDisplayRenditionCommitGate.beginGeneration()
        libraryDisplayRenditionGeneration += 1
        let generation = libraryDisplayRenditionGeneration
        let coverDirectory = libraryCoverDirectory
        libraryDisplayRenditionTask = Task { [weak self] in
            let worker = Task.detached(priority: .utility) {
                try await LibraryCoverDisplayRenditionIndexer(
                    configuration: .init(
                        coverDirectory: coverDirectory,
                        maxConcurrentRenditions: 4,
                        commitToken: commitToken
                    )
                ).backfillDisplayRenditions(under: folders, into: database)
            }

            do {
                let result = try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: {
                    worker.cancel()
                }

                guard let self,
                      !Task.isCancelled,
                      self.libraryDisplayRenditionGeneration == generation
                else {
                    return
                }
                self.libraryDisplayRenditionTask = nil
                self.libraryDisplayRenditionAttemptedScopeKey = scopeKey
                let presentationChangeCount = result.generatedDisplayCoverCount
                    + result.clearedInvalidDisplayCoverCount
                guard presentationChangeCount > 0 else {
                    return
                }
                if self.recentWatchingStatus != .idle {
                    self.refreshRecentWatching(preservesExistingSnapshot: true)
                }
                if self.testRecentWatchingStatus != .idle {
                    self.refreshTestRecentWatching(preservesExistingSnapshot: true)
                }
                if self.completeLibraryStatus != .idle {
                    self.refreshCompleteLibrary(preservesExistingSnapshot: true)
                }
            } catch {
                guard let self,
                      self.libraryDisplayRenditionGeneration == generation
                else {
                    return
                }
                self.libraryDisplayRenditionTask = nil
                guard !(error is CancellationError) else {
                    return
                }
                AppLogger.shared.warn(
                    .database,
                    "Failed to backfill Library display renditions",
                    details: "error=\"\(error.localizedDescription)\""
                )
            }
        }
    }

    func cancelLibraryDisplayRenditionTask() {
        libraryDisplayRenditionTask?.cancel()
        libraryDisplayRenditionCommitGate.invalidateCurrentGeneration()
        libraryDisplayRenditionGeneration += 1
        libraryDisplayRenditionTask = nil
        libraryDisplayRenditionAttemptedScopeKey = nil
    }

    func libraryDisplayRenditionScopeKey(for folders: [URL]) -> String {
        let paths = folders
            .map(\.mediaPath)
            .sorted()
            .joined(separator: "\n")
        return "v\(LibraryCoverDisplayProfile.current.version)\n\(paths)"
    }

    func refreshRecentWatching(
        force: Bool = false,
        preservesExistingSnapshot: Bool = false
    ) {
        if !force && routeState?.panelMode == .recentWatching {
            recentNeedsReloadAfterIndexedMutation = true
            return
        }
        recentWatchingTask?.cancel()

        let folders = selectedFolders
        guard !folders.isEmpty else {
            applyRecentWatching([])
            recentWatchingStatus = .idle
            return
        }

        guard let database = libraryDatabase else {
            applyRecentWatching([])
            recentWatchingStatus = .failed(L("status.database_not_initialized"))
            return
        }

        let hasExistingSnapshot = recentWatchingStatus == .completed || !recentWatchingItems.isEmpty
        if !preservesExistingSnapshot || !hasExistingSnapshot {
            recentWatchingStatus = .loading
        }
        recentWatchingTask = Task { [weak self] in
            do {
                let snapshot = try await Task.detached(priority: .userInitiated) {
                    try database.recentLibraryWatching(under: folders)
                }.value

                guard !Task.isCancelled else { return }

                self?.applyRecentWatching(snapshot)
                if self?.recentWatchingStatus != .completed {
                    self?.recentWatchingStatus = .completed
                }
            } catch {
                guard !Task.isCancelled else { return }
                AppLogger.shared.error(
                    .database,
                    "Failed to hydrate recent Library watching",
                    details: "error=\"\(error.localizedDescription)\""
                )
                self?.applyRecentWatching([])
                self?.recentWatchingStatus = .failed(appErrorMessage(for: error))
            }
        }
    }

    func refreshTestRecentWatching(preservesExistingSnapshot: Bool = false) {
        testRecentWatchingTask?.cancel()

        let folders = selectedFolders
        guard !folders.isEmpty else {
            applyTestRecentWatching([])
            testRecentWatchingStatus = .idle
            return
        }

        guard let database = libraryDatabase else {
            applyTestRecentWatching([])
            testRecentWatchingStatus = .failed(L("status.database_not_initialized"))
            return
        }

        let hasExistingSnapshot = testRecentWatchingStatus == .completed || !testRecentWatchingItems.isEmpty
        if !preservesExistingSnapshot || !hasExistingSnapshot {
            testRecentWatchingStatus = .loading
        }
        testRecentWatchingTask = Task { [weak self] in
            do {
                let snapshot = try await Task.detached(priority: .userInitiated) {
                    try database.recentLibraryWatching(
                        under: folders,
                        limit: Int.max,
                        includesNeverPlayed: true
                    )
                }.value

                guard !Task.isCancelled else { return }

                self?.applyTestRecentWatching(snapshot)
                if self?.testRecentWatchingStatus != .completed {
                    self?.testRecentWatchingStatus = .completed
                }
            } catch {
                guard !Task.isCancelled else { return }
                AppLogger.shared.error(
                    .database,
                    "Failed to hydrate Test Recent Watching",
                    details: "error=\"\(error.localizedDescription)\""
                )
                self?.applyTestRecentWatching([])
                self?.testRecentWatchingStatus = .failed(appErrorMessage(for: error))
            }
        }
    }

    func refreshLoadedTestRecentWatching(
        force: Bool = false,
        preservesExistingSnapshot: Bool = false
    ) {
        guard testRecentWatchingStatus != .idle || !testRecentWatchingItems.isEmpty else {
            return
        }
        if !force && routeState?.panelMode == .recentWatching {
            recentNeedsReloadAfterIndexedMutation = true
            return
        }
        refreshTestRecentWatching(preservesExistingSnapshot: preservesExistingSnapshot)
    }

    func refreshCompleteLibrary(
        force: Bool = false,
        preservesExistingSnapshot: Bool = false
    ) {
        if !force && routeState?.panelMode == .testLibrary {
            libraryNeedsReloadAfterIndexedMutation = true
            return
        }
        completeLibraryTask?.cancel()

        let folders = selectedFolders
        guard !folders.isEmpty else {
            applyCompleteLibrary([])
            completeLibraryStatus = .idle
            return
        }

        guard let database = libraryDatabase else {
            applyCompleteLibrary([])
            completeLibraryStatus = .failed(L("status.database_not_initialized"))
            return
        }

        let hasExistingSnapshot = completeLibraryStatus == .completed
            || !completeLibraryFolderSummaries.isEmpty
        let shouldPreserveExistingSnapshot = preservesExistingSnapshot && hasExistingSnapshot
        if !shouldPreserveExistingSnapshot {
            completeLibraryStatus = .loading
        }
        let startedAt = DispatchTime.now().uptimeNanoseconds
        completeLibraryTask = Task { [weak self] in
            do {
                let snapshot = try await Task.detached(priority: .userInitiated) {
                    try database.completeLibraryFolderSummaries(under: folders)
                }.value

                guard !Task.isCancelled else { return }

                let elapsedMs = Double(DispatchTime.now().uptimeNanoseconds - startedAt) / 1_000_000
                AppLogger.shared.info(
                    .library,
                    "Library overview loaded",
                    fields: [
                        ("folders", "\(snapshot.count)"),
                        ("elapsed_ms", String(format: "%.1f", elapsedMs))
                    ]
                )
                self?.applyCompleteLibrary(
                    snapshot,
                    preservesUnchangedFolderDetails: shouldPreserveExistingSnapshot
                )
                if self?.completeLibraryStatus != .completed {
                    self?.completeLibraryStatus = .completed
                }
            } catch {
                guard !Task.isCancelled else { return }
                AppLogger.shared.error(
                    .database,
                    "Failed to hydrate Complete Library",
                    details: "error=\"\(error.localizedDescription)\""
                )
                self?.applyCompleteLibrary([])
                self?.completeLibraryStatus = .failed(appErrorMessage(for: error))
            }
        }
    }

    func refreshLibraryOnReappearanceIfNeeded() {
        guard libraryNeedsReloadAfterIndexedMutation else {
            return
        }
        libraryNeedsReloadAfterIndexedMutation = false
        refreshLibrary(force: true, preservesExistingSnapshot: true)
        refreshCompleteLibrary(force: true, preservesExistingSnapshot: true)
    }

    func loadCompleteLibraryFolderDetail(
        folderPath: String
    ) async throws -> CompleteLibraryFolderDetailPresentation? {
        try Task.checkCancellation()
        guard let database = libraryDatabase else {
            throw NSError(
                domain: "CueSeeker.Library",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: L("status.database_not_initialized")]
            )
        }

        return try await AppCoordinator.runCancellableDetached(priority: .userInitiated) {
            try database.completeLibraryFolderDetail(folderPath: folderPath)
        }
    }

    func completeLibraryFolderDetailFromStore(
        folderPath: String
    ) async -> CompleteLibraryFolderDetailPresentation? {
        if let detail = completeLibraryFolderDetailsByPath[folderPath] {
            return detail
        }
        hydrateCompleteLibraryFolderDetailAsync(folderPath: folderPath)
        await completeLibraryFolderDetailTasks[folderPath]?.value
        guard !Task.isCancelled else {
            return nil
        }
        return completeLibraryFolderDetailsByPath[folderPath]
    }

    func hydrateCompleteLibraryFolderDetailAsync(folderPath: String) {
        guard completeLibraryFolderDetailsByPath[folderPath] == nil,
              completeLibraryFolderDetailTasks[folderPath] == nil
        else {
            return
        }

        startCompleteLibraryFolderDetailLoad(
            folderPath: folderPath,
            preservesExistingSnapshot: false
        )
    }

    func refreshCompleteLibraryFolderDetailsPreservingSnapshots(
        affectedVideoPaths: Set<String>
    ) {
        guard !affectedVideoPaths.isEmpty else {
            return
        }

        let affectedFolderPaths = completeLibraryFolderDetailsByPath
            .compactMap { folderPath, detail in
                detail.videos.contains(where: {
                    affectedVideoPaths.contains($0.videoPath)
                }) ? folderPath : nil
            }

        for folderPath in affectedFolderPaths {
            startCompleteLibraryFolderDetailLoad(
                folderPath: folderPath,
                preservesExistingSnapshot: true
            )
        }
    }

    func startCompleteLibraryFolderDetailLoad(
        folderPath: String,
        preservesExistingSnapshot: Bool
    ) {
        if preservesExistingSnapshot {
            completeLibraryFolderDetailTasks[folderPath]?.cancel()
        } else if completeLibraryFolderDetailTasks[folderPath] != nil {
            return
        }

        let generation = completeLibraryFolderDetailGeneration
        let requestID = UUID()
        completeLibraryFolderDetailRequestIDs[folderPath] = requestID
        if !preservesExistingSnapshot {
            completeLibraryFolderDetailStatusesByPath[folderPath] = .loading
        }
        completeLibraryFolderDetailTasks[folderPath] = Task { @MainActor [weak self] in
            guard let self else {
                return
            }
            defer {
                if self.completeLibraryFolderDetailGeneration == generation,
                   self.completeLibraryFolderDetailRequestIDs[folderPath] == requestID
                {
                    self.completeLibraryFolderDetailTasks[folderPath] = nil
                    self.completeLibraryFolderDetailRequestIDs[folderPath] = nil
                }
            }

            do {
                let detail = try await self.loadCompleteLibraryFolderDetail(
                    folderPath: folderPath
                )
                guard !Task.isCancelled,
                      self.completeLibraryFolderDetailGeneration == generation,
                      self.completeLibraryFolderDetailRequestIDs[folderPath] == requestID
                else {
                    return
                }
                guard let detail else {
                    if preservesExistingSnapshot,
                       self.completeLibraryFolderDetailsByPath[folderPath] != nil
                    {
                        return
                    }
                    self.completeLibraryFolderDetailStatusesByPath[folderPath]
                        = .failed(L("status.folder_detail_unavailable"))
                    return
                }
                if self.completeLibraryFolderDetailsByPath[folderPath] != detail {
                    self.completeLibraryFolderDetailsByPath[folderPath] = detail
                }
                if self.completeLibraryFolderDetailStatusesByPath[folderPath] != .completed {
                    self.completeLibraryFolderDetailStatusesByPath[folderPath]
                        = .completed
                }
                if !preservesExistingSnapshot {
                    AppLogger.shared.info(
                        .library,
                        "Library folder episodes loaded",
                        fields: [
                            ("folder", URL.fromMediaPath(folderPath).lastPathComponent),
                            ("videos", "\(detail.videos.count)")
                        ]
                    )
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled,
                      self.completeLibraryFolderDetailGeneration == generation,
                      self.completeLibraryFolderDetailRequestIDs[folderPath] == requestID
                else {
                    return
                }
                if preservesExistingSnapshot,
                   self.completeLibraryFolderDetailsByPath[folderPath] != nil
                {
                    AppLogger.shared.warn(
                        .database,
                        "Failed to refresh Complete Library folder detail",
                        details: "error=\"\(error.localizedDescription)\""
                    )
                    return
                }
                self.completeLibraryFolderDetailStatusesByPath[folderPath]
                    = .failed(appErrorMessage(for: error))
            }
        }
    }

    func invalidateCompleteLibraryFolderDetails() {
        completeLibraryFolderDetailGeneration &+= 1
        for task in completeLibraryFolderDetailTasks.values {
            task.cancel()
        }
        completeLibraryFolderDetailTasks.removeAll(keepingCapacity: false)
        completeLibraryFolderDetailRequestIDs.removeAll(keepingCapacity: false)
        completeLibraryFolderDetailsByPath = [:]
        completeLibraryFolderDetailStatusesByPath = [:]
    }

    func prepareLibraryNavigationVideos(_ videos: [CompleteLibraryVideoPresentation]) {
        libraryPlaybackNavigationVideos = videos.map(\.libraryVideo)
    }

    func prepareRecentLibraryNavigation(for item: RecentLibraryWatchingPresentation) async {
        if let folderDetail = await completeLibraryFolderDetailFromStore(
            folderPath: item.folderPath
        ) {
            guard !Task.isCancelled else {
                return
            }
            prepareLibraryNavigationVideos(folderDetail.videos)
            return
        }

        guard !Task.isCancelled else {
            return
        }
        if !libraryPlaybackNavigationVideos.contains(where: { $0.videoPath == item.videoPath }) {
            libraryPlaybackNavigationVideos = libraryVideos
        }
    }

    func markLibraryVideo(_ video: LibraryVideo, as state: LibraryWatchState) {
        markLibraryVideos([video], as: state)
    }

    func markCompleteLibraryFolder(folderPath: String, as state: LibraryWatchState) {
        Task { [weak self] in
            guard let self else {
                return
            }
            guard let detail = await self.completeLibraryFolderDetailFromStore(
                folderPath: folderPath
            ) else {
                return
            }
            self.markLibraryVideos(detail.videos.map(\.libraryVideo), as: state)
        }
    }

    func markLibraryVideos(_ videos: [LibraryVideo], as state: LibraryWatchState) {
        let snapshots = videos.map { video in
            LibraryWatchStateSnapshot(
                videoPath: video.videoPath,
                duration: video.duration,
                state: state
            )
        }
        guard !snapshots.isEmpty else {
            return
        }
        AppLogger.shared.info(
            .library,
            "Library watch state updated",
            fields: [
                ("videos", "\(videos.count)"),
                ("state", "\(state)"),
                ("first", videos.first.map { URL.fromMediaPath($0.videoPath).lastPathComponent })
            ]
        )

        let writer = libraryPlaybackHistoryWriter
        let affectedVideoPaths = Set(snapshots.map(\.videoPath))
        Task { [weak self] in
            await Task.detached(priority: .userInitiated) {
                writer.setWatchStatesAndWait(snapshots)
            }.value

            await MainActor.run {
                guard let self else {
                    return
                }
                self.refreshLibraryPlaybackHistoryPresentations(
                    affectedVideoPaths: affectedVideoPaths
                )
            }
        }
    }

    func refreshLibraryPlaybackHistoryPresentations(
        affectedVideoPaths: Set<String>
    ) {
        guard !affectedVideoPaths.isEmpty else {
            return
        }

        libraryPlaybackHistoryRevision += 1
        let immediateUpdate = applyImmediatePlaybackHistoryPresentationUpdates(
            affectedVideoPaths: affectedVideoPaths
        )
        syncCachedFileObjectsPlaybackHistory(
            for: affectedVideoPaths,
            updatedDetailsByFolderPath: immediateUpdate.updatedDetailsByFolderPath
        )
        if !immediateUpdate.didUpdateAllCachedFolderDetailsInPlace {
            refreshCompleteLibraryFolderDetailsPreservingSnapshots(
                affectedVideoPaths: affectedVideoPaths
            )
        }
        if !immediateUpdate.didUpdateRecentWatchingInPlace {
            refreshRecentWatching(force: true, preservesExistingSnapshot: true)
        }
        if !immediateUpdate.didUpdateTestRecentWatchingInPlace {
            refreshLoadedTestRecentWatching(force: true, preservesExistingSnapshot: true)
        }
        if immediateUpdate.didChangeWatchState {
            coordinator?.excerpt.refreshForLibraryWatchStateChange()
        }
    }

    private struct ImmediatePlaybackHistoryPresentationUpdateResult {
        let didChangeWatchState: Bool
        let didUpdateAllCachedFolderDetailsInPlace: Bool
        let didUpdateRecentWatchingInPlace: Bool
        let didUpdateTestRecentWatchingInPlace: Bool
        let updatedDetailsByFolderPath: [String: CompleteLibraryFolderDetailPresentation]
    }

    private func applyImmediatePlaybackHistoryPresentationUpdates(
        affectedVideoPaths: Set<String>
    ) -> ImmediatePlaybackHistoryPresentationUpdateResult {
        var previousWatchStatesByVideoPath: [String: LibraryWatchState] = [:]
        for detail in completeLibraryFolderDetailsByPath.values {
            for video in detail.videos where affectedVideoPaths.contains(video.videoPath) {
                previousWatchStatesByVideoPath[video.videoPath] = video.watchState
            }
        }
        for item in testRecentWatchingItems where affectedVideoPaths.contains(item.videoPath) {
            if previousWatchStatesByVideoPath[item.videoPath] == nil {
                previousWatchStatesByVideoPath[item.videoPath] = item.watchState
            }
        }
        for item in recentWatchingItems where affectedVideoPaths.contains(item.videoPath) {
            if previousWatchStatesByVideoPath[item.videoPath] == nil {
                previousWatchStatesByVideoPath[item.videoPath] = item.watchState
            }
        }

        var affectedFolderPaths = Set(
            affectedVideoPaths.map {
                URL.fromMediaPath($0).deletingLastPathComponent().mediaPath
            }
        )
        for (folderPath, detail) in completeLibraryFolderDetailsByPath
        where detail.videos.contains(where: { affectedVideoPaths.contains($0.videoPath) }) {
            affectedFolderPaths.insert(folderPath)
        }

        guard let database = libraryDatabase,
              affectedFolderPaths.count <= 4
        else {
            return ImmediatePlaybackHistoryPresentationUpdateResult(
                didChangeWatchState: true,
                didUpdateAllCachedFolderDetailsInPlace: false,
                didUpdateRecentWatchingInPlace: false,
                didUpdateTestRecentWatchingInPlace: false,
                updatedDetailsByFolderPath: [:]
            )
        }

        let selectedFolders = selectedFolders
        let selectedPrefixes = selectedFolders.flatMap { MediaFolderPathMatching.folderPathPrefixes(for: $0) }
        var didChangeWatchState = previousWatchStatesByVideoPath.count < affectedVideoPaths.count
        var updatedDetailsByFolderPath: [String: CompleteLibraryFolderDetailPresentation] = [:]

        for folderPath in affectedFolderPaths {
            let resolvedDetail: CompleteLibraryFolderDetailPresentation?
            if let existingDetail = completeLibraryFolderDetailsByPath[folderPath] {
                var historiesByVideoPath: [String: LibraryPlaybackHistory?] = [:]
                var failedLookup = false
                for video in existingDetail.videos where affectedVideoPaths.contains(video.videoPath) {
                    do {
                        let history = try database.libraryPlaybackHistory(
                            forVideoFile: URL.fromMediaPath(video.videoPath)
                        )
                        historiesByVideoPath[video.videoPath] = .some(history)
                    } catch {
                        failedLookup = true
                        break
                    }
                }
                resolvedDetail = failedLookup
                    ? (try? database.completeLibraryFolderDetail(folderPath: folderPath))
                    : existingDetail.replacingPlaybackHistories(historiesByVideoPath)
            } else {
                resolvedDetail = try? database.completeLibraryFolderDetail(folderPath: folderPath)
            }
            guard let detail = resolvedDetail else {
                didChangeWatchState = true
                continue
            }
            updatedDetailsByFolderPath[folderPath] = detail
            for video in detail.videos where affectedVideoPaths.contains(video.videoPath) {
                if previousWatchStatesByVideoPath[video.videoPath] != video.watchState {
                    didChangeWatchState = true
                }
            }
            if completeLibraryFolderDetailsByPath[folderPath] != nil {
                if completeLibraryFolderDetailsByPath[folderPath] != detail {
                    completeLibraryFolderDetailsByPath[folderPath] = detail
                }
                if completeLibraryFolderDetailStatusesByPath[folderPath] != .completed {
                    completeLibraryFolderDetailStatusesByPath[folderPath] = .completed
                }
            }
        }

        let didUpdateAllFolders = updatedDetailsByFolderPath.count == affectedFolderPaths.count
        guard !updatedDetailsByFolderPath.isEmpty, !selectedPrefixes.isEmpty else {
            return ImmediatePlaybackHistoryPresentationUpdateResult(
                didChangeWatchState: didChangeWatchState,
                didUpdateAllCachedFolderDetailsInPlace: didUpdateAllFolders,
                didUpdateRecentWatchingInPlace: false,
                didUpdateTestRecentWatchingInPlace: false,
                updatedDetailsByFolderPath: updatedDetailsByFolderPath
            )
        }

        var didUpdateRecentInPlace = false
        if recentWatchingStatus == .completed || !recentWatchingItems.isEmpty {
            let previousCount = recentWatchingItems.count
            var updatedRecent = recentWatchingItems
            var changed = false
            var removedAny = false
            for (folderPath, detail) in updatedDetailsByFolderPath {
                let isInScope = detail.videos.contains {
                    MediaFolderPathMatching.pathMatchesPrefixes($0.subtitlePath, prefixes: selectedPrefixes)
                }
                let candidate = isInScope
                    ? detail.recentWatchingPresentation(includesNeverPlayed: false)
                    : nil
                if let index = updatedRecent.firstIndex(where: { $0.folderPath == folderPath }) {
                    if let candidate {
                        if updatedRecent[index] != candidate {
                            updatedRecent[index] = candidate
                            changed = true
                        }
                    } else {
                        updatedRecent.remove(at: index)
                        changed = true
                        removedAny = true
                    }
                } else if let candidate {
                    updatedRecent.append(candidate)
                    changed = true
                }
            }
            if changed {
                updatedRecent.sort {
                    MediaSorting.compareRecentWatching($0, $1, selectedRoots: selectedFolders)
                }
                if updatedRecent.count > 12 {
                    updatedRecent = Array(updatedRecent.prefix(12))
                }
                if recentWatchingItems != updatedRecent {
                    recentWatchingItems = updatedRecent
                }
            }
            didUpdateRecentInPlace = didUpdateAllFolders
                && recentWatchingStatus == .completed
                && !(removedAny && previousCount >= 12 && updatedRecent.count < 12)
        }

        var didUpdateTestRecentInPlace = false
        if testRecentWatchingStatus == .completed || !testRecentWatchingItems.isEmpty {
            var updatedTestRecent = testRecentWatchingItems
            var changed = false
            for (folderPath, detail) in updatedDetailsByFolderPath {
                let isInScope = detail.videos.contains {
                    MediaFolderPathMatching.pathMatchesPrefixes($0.subtitlePath, prefixes: selectedPrefixes)
                }
                let candidate = isInScope
                    ? detail.recentWatchingPresentation(includesNeverPlayed: true)
                    : nil
                if let index = updatedTestRecent.firstIndex(where: { $0.folderPath == folderPath }) {
                    if let candidate {
                        if updatedTestRecent[index] != candidate {
                            updatedTestRecent[index] = candidate
                            changed = true
                        }
                    } else {
                        updatedTestRecent.remove(at: index)
                        changed = true
                    }
                } else if let candidate {
                    updatedTestRecent.append(candidate)
                    changed = true
                }
            }
            if changed {
                updatedTestRecent.sort {
                    MediaSorting.compareRecentWatching($0, $1, selectedRoots: selectedFolders)
                }
                if testRecentWatchingItems != updatedTestRecent {
                    testRecentWatchingItems = updatedTestRecent
                }
            }
            didUpdateTestRecentInPlace = didUpdateAllFolders
                && testRecentWatchingStatus == .completed
        }

        return ImmediatePlaybackHistoryPresentationUpdateResult(
            didChangeWatchState: didChangeWatchState,
            didUpdateAllCachedFolderDetailsInPlace: didUpdateAllFolders,
            didUpdateRecentWatchingInPlace: didUpdateRecentInPlace,
            didUpdateTestRecentWatchingInPlace: didUpdateTestRecentInPlace,
            updatedDetailsByFolderPath: updatedDetailsByFolderPath
        )
    }

    private func syncCachedFileObjectsPlaybackHistory(
        for affectedVideoPaths: Set<String>,
        updatedDetailsByFolderPath: [String: CompleteLibraryFolderDetailPresentation]
    ) {
        guard !fileObjectsByFolderPath.isEmpty, !affectedVideoPaths.isEmpty else {
            return
        }
        let standardizedAffectedPaths = Set(
            affectedVideoPaths.map { URL.fromMediaPath($0).mediaPath }
        )
        var historyByStandardizedPath: [String: Bool] = [:]
        for detail in updatedDetailsByFolderPath.values {
            for video in detail.videos {
                let standardizedVideoPath = URL.fromMediaPath(video.videoPath).mediaPath
                if standardizedAffectedPaths.contains(standardizedVideoPath) {
                    historyByStandardizedPath[standardizedVideoPath] =
                        video.historyUpdatedAt.map { !$0.isEmpty } ?? false
                }
            }
        }

        var updatedByFolder = fileObjectsByFolderPath
        var didChange = false
        for (folderKey, objects) in fileObjectsByFolderPath {
            var folderChanged = false
            let updatedObjects = objects.map { object -> IndexedContentObject in
                let standardizedVideoPath = URL.fromMediaPath(object.videoPath).mediaPath
                guard standardizedAffectedPaths.contains(standardizedVideoPath) else {
                    return object
                }
                let hasHistory: Bool
                if let resolved = historyByStandardizedPath[standardizedVideoPath] {
                    hasHistory = resolved
                } else {
                    let history = try? libraryDatabase?.libraryPlaybackHistory(
                        forVideoFile: URL.fromMediaPath(object.videoPath)
                    )
                    hasHistory = history.map { !$0.updatedAt.isEmpty } ?? false
                    historyByStandardizedPath[standardizedVideoPath] = hasHistory
                }
                guard object.hasPlaybackHistory != hasHistory else {
                    return object
                }
                folderChanged = true
                return object.withPlaybackHistory(hasHistory)
            }
            if folderChanged {
                updatedByFolder[folderKey] = updatedObjects
                didChange = true
            }
        }
        if didChange {
            fileObjectsByFolderPath = updatedByFolder
        }
    }

    static func makeLibraryFolderGroups(
        from snapshot: [LibraryFolderPresentation]
    ) -> [LibraryFolderGroup] {
        snapshot.map { folder in
            LibraryFolderGroup(
                folderPath: folder.folderPath,
                folderTitle: folder.folderTitle,
                videos: folder.videos.map { row in
                    LibraryVideoRow(
                        video: row.libraryVideo,
                        displayTitle: row.displayTitle,
                        fileExtension: row.fileExtension,
                        duration: row.duration
                    )
                }
            )
        }
    }

    func applyLibraryPresentation(_ snapshot: [LibraryFolderPresentation]) {
        let groups = Self.makeLibraryFolderGroups(from: snapshot)
        libraryFolderGroups = groups
        libraryVideos = groups.flatMap { group in
            group.videos.map(\.video)
        }
        libraryPlaybackNavigationVideos = libraryVideos
        libraryPresentationRevision += 1
    }

    func applyRecentWatching(_ snapshot: [RecentLibraryWatchingPresentation]) {
        if recentWatchingItems != snapshot {
            recentWatchingItems = snapshot
        }
        recentWatchingRevision += 1
    }

    func applyTestRecentWatching(_ snapshot: [RecentLibraryWatchingPresentation]) {
        if testRecentWatchingItems != snapshot {
            testRecentWatchingItems = snapshot
        }
        testRecentWatchingRevision += 1
    }

    func applyCompleteLibrary(
        _ snapshot: [CompleteLibraryFolderSummaryPresentation],
        preservesUnchangedFolderDetails: Bool = false
    ) {
        if preservesUnchangedFolderDetails {
            pruneCompleteLibraryFolderDetails(against: snapshot)
        } else {
            invalidateCompleteLibraryFolderDetails()
        }
        if completeLibraryFolderSummaries != snapshot {
            completeLibraryFolderSummaries = snapshot
        }
        let updatedDirectPaths = Set(
            snapshot.map {
                MediaFolderPathMatching.normalizedFolderPath(
                    URL.fromMediaPath($0.folderPath).mediaPath
                )
            }
        )
        if directVideoFolderPaths != updatedDirectPaths {
            directVideoFolderPaths = updatedDirectPaths
        }
        completeLibraryRevision += 1
    }

    private func pruneCompleteLibraryFolderDetails(
        against snapshot: [CompleteLibraryFolderSummaryPresentation]
    ) {
        let previousSummariesByPath = Dictionary(
            uniqueKeysWithValues: completeLibraryFolderSummaries.map { ($0.folderPath, $0) }
        )
        let nextSummariesByPath = Dictionary(
            uniqueKeysWithValues: snapshot.map { ($0.folderPath, $0) }
        )
        let cachedPaths = Set(completeLibraryFolderDetailsByPath.keys)
            .union(completeLibraryFolderDetailStatusesByPath.keys)
            .union(completeLibraryFolderDetailTasks.keys)
        for folderPath in cachedPaths {
            guard let nextSummary = nextSummariesByPath[folderPath],
                  let previousSummary = previousSummariesByPath[folderPath],
                  nextSummary == previousSummary
            else {
                completeLibraryFolderDetailTasks[folderPath]?.cancel()
                completeLibraryFolderDetailTasks.removeValue(forKey: folderPath)
                completeLibraryFolderDetailRequestIDs.removeValue(forKey: folderPath)
                completeLibraryFolderDetailsByPath.removeValue(forKey: folderPath)
                completeLibraryFolderDetailStatusesByPath.removeValue(forKey: folderPath)
                continue
            }
            if let cachedDetail = completeLibraryFolderDetailsByPath[folderPath],
               cachedDetail.videos.count != nextSummary.episodeCount
            {
                completeLibraryFolderDetailTasks[folderPath]?.cancel()
                completeLibraryFolderDetailTasks.removeValue(forKey: folderPath)
                completeLibraryFolderDetailRequestIDs.removeValue(forKey: folderPath)
                completeLibraryFolderDetailsByPath.removeValue(forKey: folderPath)
                completeLibraryFolderDetailStatusesByPath.removeValue(forKey: folderPath)
            }
        }
    }

    func removeLibraryPresentation(under folder: URL) {
        if routeState?.panelMode == .testLibrary || routeState?.heldWorkbenchRoute != nil {
            libraryNeedsReloadAfterIndexedMutation = true
            return
        }
        let prefixes = MediaFolderPathMatching.folderPathPrefixes(for: folder)
        let groups = libraryFolderGroups.filter { group in
            !group.videos.contains { MediaFolderPathMatching.pathMatchesPrefixes($0.video.videoPath, prefixes: prefixes) }
        }
        libraryFolderGroups = groups
        libraryVideos = groups.flatMap { group in
            group.videos.map(\.video)
        }
        libraryPlaybackNavigationVideos = libraryVideos
        libraryPresentationRevision += 1
    }

    func removeCompleteLibraryPresentation(under folder: URL) {
        if routeState?.panelMode == .testLibrary || routeState?.heldWorkbenchRoute != nil {
            libraryNeedsReloadAfterIndexedMutation = true
            return
        }
        invalidateCompleteLibraryFolderDetails()
        let prefixes = MediaFolderPathMatching.folderPathPrefixes(for: folder)
        completeLibraryFolderSummaries = completeLibraryFolderSummaries.filter { group in
            !MediaFolderPathMatching.pathMatchesPrefixes(group.folderPath, prefixes: prefixes)
        }
        let filteredDirectPaths = directVideoFolderPaths.filter {
            !MediaFolderPathMatching.pathMatchesPrefixes($0, prefixes: prefixes)
        }
        if directVideoFolderPaths != filteredDirectPaths {
            directVideoFolderPaths = filteredDirectPaths
        }
        completeLibraryRevision += 1
    }

    /// Cancels in-flight library read tasks and resets `.loading` states
    /// before indexing, removal, or database compaction runs.
    func cancelDatabaseReadTasksBeforeIndexing() {
        cancelLibraryDisplayRenditionTask()
        libraryTask?.cancel()
        libraryTask = nil
        recentWatchingTask?.cancel()
        recentWatchingTask = nil
        testRecentWatchingTask?.cancel()
        testRecentWatchingTask = nil
        completeLibraryTask?.cancel()
        completeLibraryTask = nil
        directVideoFolderPathsTask?.cancel()
        directVideoFolderPathsTask = nil

        if case .loading = libraryStatus {
            libraryStatus = libraryVideos.isEmpty ? .idle : .completed
        }
        if case .loading = recentWatchingStatus {
            recentWatchingStatus = recentWatchingItems.isEmpty ? .idle : .completed
        }
        if case .loading = testRecentWatchingStatus {
            testRecentWatchingStatus = testRecentWatchingItems.isEmpty ? .idle : .completed
        }
        if case .loading = completeLibraryStatus {
            completeLibraryStatus = completeLibraryFolderSummaries.isEmpty ? .idle : .completed
        }
    }

    // MARK: - File Tree On-Demand Loading & Invalidation

    /// Loads subfolders and root-level direct content objects under a specific root folder on demand.
    func loadFileSubfolders(rootPath: String) {
        let standardized = URL.fromMediaPath(rootPath).mediaPath
        guard let database = indexedContentDatabase else {
            fileSubfolderStatusByRootPath[standardized] = .failed(L("status.database_not_initialized"))
            return
        }
        if fileSubfoldersByRootPath[standardized] == nil {
            let rootURL = URL.fromMediaPath(standardized)
            do {
                let subfolders = try database.subfolders(under: rootURL)
                fileSubfoldersByRootPath[standardized] = subfolders
                fileSubfolderStatusByRootPath[standardized] = .completed
            } catch {
                fileSubfoldersByRootPath[standardized] = []
                fileSubfolderStatusByRootPath[standardized] = .failed(appErrorMessage(for: error))
            }
        }
        loadFileObjects(folderPath: standardized)
    }

    /// Loads objects (videos and subtitles) in a specific folder on demand.
    func loadFileObjects(folderPath: String) {
        let standardized = URL.fromMediaPath(folderPath).mediaPath
        guard let database = indexedContentDatabase else {
            fileObjectStatusByFolderPath[standardized] = .failed(L("status.database_not_initialized"))
            return
        }
        guard fileObjectsByFolderPath[standardized] == nil else {
            return
        }

        do {
            let objects = try database.objects(in: standardized)
            fileObjectsByFolderPath[standardized] = objects
            fileObjectStatusByFolderPath[standardized] = .completed
        } catch {
            fileObjectsByFolderPath[standardized] = []
            fileObjectStatusByFolderPath[standardized] = .failed(appErrorMessage(for: error))
        }
    }

    /// Hydrates subfolders under a specific root folder on demand off the main thread when not yet cached.
    func hydrateFileSubfoldersAsync(rootPath: String) {
        let standardized = URL.fromMediaPath(rootPath).mediaPath
        guard let database = indexedContentDatabase else {
            fileSubfolderStatusByRootPath[standardized] = .failed(L("status.database_not_initialized"))
            return
        }

        let hasSubfoldersCached = fileSubfoldersByRootPath[standardized] != nil
            || fileSubfoldersByRootPath[rootPath] != nil
        let hasObjectsCached = fileObjectsByFolderPath[standardized] != nil
            || fileObjectsByFolderPath[rootPath] != nil

        if hasSubfoldersCached {
            if !hasObjectsCached {
                hydrateFileObjectsAsync(folderPath: standardized)
            }
            return
        }

        guard fileSubfolderTasks[standardized] == nil else {
            return
        }

        let revision = fileTreeRevision
        fileSubfolderStatusByRootPath[standardized] = .loading
        if !hasObjectsCached {
            fileObjectStatusByFolderPath[standardized] = .loading
        }

        let rootURL = URL.fromMediaPath(standardized)
        fileSubfolderTasks[standardized] = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.fileTreeRevision == revision {
                    self.fileSubfolderTasks[standardized] = nil
                }
            }

            do {
                let (subfolders, directObjects) = try await AppCoordinator.runCancellableDetached(priority: .userInitiated) {
                    let loadedSubfolders = try database.subfolders(under: rootURL)
                    let loadedObjects = try database.objects(in: standardized)
                    return (loadedSubfolders, loadedObjects)
                }
                guard !Task.isCancelled, self.fileTreeRevision == revision else {
                    return
                }
                self.fileSubfoldersByRootPath[standardized] = subfolders
                self.fileSubfolderStatusByRootPath[standardized] = .completed
                self.fileObjectsByFolderPath[standardized] = directObjects
                self.fileObjectStatusByFolderPath[standardized] = .completed
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, self.fileTreeRevision == revision else {
                    return
                }
                let message = appErrorMessage(for: error)
                self.fileSubfoldersByRootPath[standardized] = []
                self.fileSubfolderStatusByRootPath[standardized] = .failed(message)
                self.fileObjectsByFolderPath[standardized] = []
                self.fileObjectStatusByFolderPath[standardized] = .failed(message)
            }
        }
    }

    /// Hydrates objects (videos and subtitles) in a specific folder on demand off the main thread when not yet cached.
    func hydrateFileObjectsAsync(folderPath: String) {
        let standardized = URL.fromMediaPath(folderPath).mediaPath
        guard let database = indexedContentDatabase else {
            fileObjectStatusByFolderPath[standardized] = .failed(L("status.database_not_initialized"))
            return
        }
        guard fileObjectsByFolderPath[standardized] == nil,
              fileObjectsByFolderPath[folderPath] == nil,
              fileObjectTasks[standardized] == nil
        else {
            return
        }

        let revision = fileTreeRevision
        fileObjectStatusByFolderPath[standardized] = .loading
        fileObjectTasks[standardized] = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.fileTreeRevision == revision {
                    self.fileObjectTasks[standardized] = nil
                }
            }

            do {
                let objects = try await AppCoordinator.runCancellableDetached(priority: .userInitiated) {
                    try database.objects(in: standardized)
                }
                guard !Task.isCancelled, self.fileTreeRevision == revision else {
                    return
                }
                self.fileObjectsByFolderPath[standardized] = objects
                self.fileObjectStatusByFolderPath[standardized] = .completed
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, self.fileTreeRevision == revision else {
                    return
                }
                self.fileObjectsByFolderPath[standardized] = []
                self.fileObjectStatusByFolderPath[standardized] = .failed(appErrorMessage(for: error))
            }
        }
    }

    /// Invalidates on-demand file subfolders and objects caches when library data mutates.
    func invalidateFileTreeCache(force: Bool = false) {
        if !force, let held = routeState?.heldWorkbenchRoute {
            switch held {
            case .fileFolder, .fileFiles:
                fileNeedsReloadAfterIndexedMutation = true
                return
            default:
                break
            }
        }
        for task in fileSubfolderTasks.values {
            task.cancel()
        }
        fileSubfolderTasks.removeAll(keepingCapacity: false)
        for task in fileObjectTasks.values {
            task.cancel()
        }
        fileObjectTasks.removeAll(keepingCapacity: false)
        fileSubfoldersByRootPath.removeAll(keepingCapacity: false)
        fileObjectsByFolderPath.removeAll(keepingCapacity: false)
        fileSubfolderStatusByRootPath.removeAll(keepingCapacity: false)
        fileObjectStatusByFolderPath.removeAll(keepingCapacity: false)
        fileTreeRevision += 1
        refreshDirectVideoFolderPathsAsync()
    }

    /// Refreshes the lightweight set of folder paths that directly contain
    /// paired indexed videos, keeping `File` level-1 root menus off SQLite during render.
    func refreshDirectVideoFolderPathsAsync(under foldersOverride: [URL]? = nil) {
        directVideoFolderPathsTask?.cancel()
        directVideoFolderPathsTask = nil

        let selectedFolders = foldersOverride ?? coordinator?.indexing.selectedFolders ?? []
        guard !selectedFolders.isEmpty, let database = libraryDatabase else {
            if !directVideoFolderPaths.isEmpty {
                directVideoFolderPaths = []
            }
            return
        }

        let revision = fileTreeRevision
        directVideoFolderPathsTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.fileTreeRevision == revision {
                    self.directVideoFolderPathsTask = nil
                }
            }
            do {
                let paths = try await AppCoordinator.runCancellableDetached(priority: .userInitiated) {
                    try database.directLibraryFolderPaths(under: selectedFolders)
                }
                guard !Task.isCancelled,
                      self.fileTreeRevision == revision,
                      self.coordinator?.indexing.selectedFolders == selectedFolders
                else {
                    return
                }
                if self.directVideoFolderPaths != paths {
                    self.directVideoFolderPaths = paths
                }
            } catch is CancellationError {
                return
            } catch {
                AppLogger.shared.warn(
                    .database,
                    "Failed to refresh direct library folder paths",
                    details: "error=\"\(error.localizedDescription)\""
                )
            }
        }
    }

    func refreshFileOnReappearanceIfNeeded() {
        guard fileNeedsReloadAfterIndexedMutation else {
            return
        }
        fileNeedsReloadAfterIndexedMutation = false
        invalidateFileTreeCache(force: true)
    }

    // MARK: - File Detail Dialog

    func folderDetailInfo(forRootFolder folder: URL) -> FileDetailFolderInfo {
        let folderPath = folder.isRemoteMediaURL
            ? folder.mediaPath
            : MediaFolderPathMatching.normalizedFolderPath(folder.path)
        return folderDetailInfo(
            path: folderPath,
            name: IndexingStore.displayName(for: folder),
            isRootFolder: true
        )
    }

    func folderDetailInfo(forSubfolderPath folderPath: String) -> FileDetailFolderInfo {
        let standardizedPath = folderPath.isRemoteMediaPath
            ? URL.fromMediaPath(folderPath).standardizedMediaURL.mediaPath
            : MediaFolderPathMatching.normalizedFolderPath(folderPath)
        let name = folderPath.isRemoteMediaPath
            ? URL.fromMediaPath(standardizedPath).lastPathComponent
            : (standardizedPath as NSString).lastPathComponent
        return folderDetailInfo(
            path: standardizedPath,
            name: name,
            isRootFolder: false
        )
    }

    private func folderDetailInfo(
        path: String,
        name: String,
        isRootFolder: Bool
    ) -> FileDetailFolderInfo {
        (try? libraryDatabase?.fileDetailFolderInfo(
            for: path,
            name: name,
            isRootFolder: isRootFolder
        )) ?? FileDetailFolderInfo(
            path: path,
            name: name,
            isRootFolder: isRootFolder,
            folderCount: 0,
            videoCount: 0,
            subtitleCount: 0,
            addedAt: nil,
            updatedAt: nil
        )
    }

    static func matchingRootFolder(
        forFolderPath folderPath: String,
        in selectedFolders: [URL]
    ) -> URL? {
        let normalizedTarget = MediaFolderPathMatching.normalizedFolderPath(
            URL.fromMediaPath(folderPath).mediaPath
        )
        return selectedFolders.first { root in
            MediaFolderPathMatching.normalizedFolderPath(root.mediaPath) == normalizedTarget
        }
    }

    func requestFolderDetail(for folderPath: String) {
        if let rootFolder = Self.matchingRootFolder(
            forFolderPath: folderPath,
            in: coordinator?.indexing.selectedFolders ?? []
        ) {
            requestRootFolderDetail(for: rootFolder)
        } else {
            requestSubfolderDetail(for: folderPath)
        }
    }

    func requestRootFolderDetail(for folder: URL) {
        let startedAt = DebugInteractionLatencyProbe.now()
        requestFolderDetail(
            info: folderDetailInfo(forRootFolder: folder),
            logKind: "root_folder",
            dialogID: "file_detail_root_folder",
            startedAt: startedAt
        )
    }

    func requestSubfolderDetail(for folderPath: String) {
        let startedAt = DebugInteractionLatencyProbe.now()
        requestFolderDetail(
            info: folderDetailInfo(forSubfolderPath: folderPath),
            logKind: "subfolder",
            dialogID: "file_detail_subfolder",
            startedAt: startedAt
        )
    }

    private func requestFolderDetail(
        info: FileDetailFolderInfo,
        logKind: String,
        dialogID: String,
        startedAt: UInt64
    ) {
        AppLogger.shared.info(
            .library,
            "File detail opened",
            fields: [("kind", logKind), ("name", info.name)]
        )
        presentFileDetailDialog(
            FileDetailDialogSession(kind: .folder(info)),
            dialogID: dialogID,
            startedAt: startedAt
        )
    }

    func requestVideoDetail(for videoPath: String) {
        let startedAt = DebugInteractionLatencyProbe.now()
        AppLogger.shared.info(
            .library,
            "File detail opened",
            fields: [("kind", "video"), ("file", URL.fromMediaPath(videoPath).lastPathComponent)]
        )
        let session: FileDetailDialogSession
        if let libraryDatabase,
           let items = try? libraryDatabase.fileDetailPairedItems(forVideoPath: videoPath),
           !items.isEmpty {
            let initialIndex = items.firstIndex(where: { $0.isVideo && $0.path == videoPath }) ?? 0
            session = FileDetailDialogSession(
                pairedItems: items,
                initialSelectedIndex: initialIndex
            )
        } else {
            let url = URL.fromMediaPath(videoPath)
            let info = FileDetailVideoInfo(
                path: videoPath,
                name: url.lastPathComponent,
                fileSize: 0,
                duration: nil,
                videoWidth: nil,
                videoHeight: nil,
                frameRate: nil,
                videoCodec: nil,
                videoBitDepth: nil,
                videoPixelFormat: nil,
                audioTracks: [],
                subtitles: [],
                createdAt: nil,
                modifiedAt: nil
            )
            session = FileDetailDialogSession(kind: .video(info))
        }
        presentFileDetailDialog(
            session,
            dialogID: "file_detail_video",
            startedAt: startedAt
        )
    }

    func requestSubtitleDetail(for subtitlePath: String) {
        let startedAt = DebugInteractionLatencyProbe.now()
        AppLogger.shared.info(
            .library,
            "File detail opened",
            fields: [("kind", "subtitle"), ("file", URL.fromMediaPath(subtitlePath).lastPathComponent)]
        )
        let session: FileDetailDialogSession
        if let libraryDatabase,
           let items = try? libraryDatabase.fileDetailPairedItems(forSubtitlePath: subtitlePath),
           !items.isEmpty {
            let initialIndex = items.firstIndex(where: { !$0.isVideo && $0.path == subtitlePath }) ?? 0
            session = FileDetailDialogSession(
                pairedItems: items,
                initialSelectedIndex: initialIndex
            )
        } else {
            let url = URL.fromMediaPath(subtitlePath)
            let info = FileDetailSubtitleInfo(
                path: subtitlePath,
                name: url.lastPathComponent,
                fileSize: 0,
                format: SubtitleFormat(fileExtension: url.pathExtension) ?? .srt,
                encoding: "-",
                cueCount: 0,
                rawCueCount: 0,
                associatedVideoPath: nil,
                createdAt: nil,
                modifiedAt: nil
            )
            session = FileDetailDialogSession(kind: .subtitle(info))
        }
        presentFileDetailDialog(
            session,
            dialogID: "file_detail_subtitle",
            startedAt: startedAt
        )
    }

    private func presentFileDetailDialog(
        _ session: FileDetailDialogSession,
        dialogID: String,
        startedAt: UInt64
    ) {
        coordinator?.interfaceLayers.setOpen(.dialog, true)
        fileDetailSession = session
        coordinator?.syncDialogVisibilityAccessibilityFocus(isOpen: true)
        DebugInteractionLatencyProbe.beginDialogOpen(
            dialogID: dialogID,
            trigger: "get_info",
            startedAt: startedAt,
            syncPrepFinishedAt: DebugInteractionLatencyProbe.now()
        )
    }

    func closeFileDetailDialog() {
        fileDetailSession = nil
        if coordinator?.hasOpenBaseDialog == false {
            coordinator?.interfaceLayers.setOpen(.dialog, false)
        }
        coordinator?.syncDialogVisibilityAccessibilityFocus(isOpen: false)
    }

    /// Refreshes the four library presentations immediately after a rename
    /// updates indexed paths so pages show the new titles without a full reload.
    func reloadPresentationsAfterRename(under folders: [URL]) {
        var updatedLibrary = false
        var updatedRecentWatching = false
        var updatedTestRecentWatching = false
        var updatedCompleteLibrary = false
        if let libraryDatabase {
            if let snapshot = try? libraryDatabase.libraryPresentation(under: folders) {
                libraryTask?.cancel()
                applyLibraryPresentation(snapshot)
                libraryStatus = .completed
                updatedLibrary = true
            }
            if let snapshot = try? libraryDatabase.recentLibraryWatching(under: folders) {
                recentWatchingTask?.cancel()
                applyRecentWatching(snapshot)
                recentWatchingStatus = .completed
                updatedRecentWatching = true
            }
            if testRecentWatchingStatus != .idle || !testRecentWatchingItems.isEmpty,
               let snapshot = try? libraryDatabase.recentLibraryWatching(
                   under: folders,
                   limit: Int.max,
                   includesNeverPlayed: true
               ) {
                testRecentWatchingTask?.cancel()
                applyTestRecentWatching(snapshot)
                testRecentWatchingStatus = .completed
                updatedTestRecentWatching = true
            }
            if let snapshot = try? libraryDatabase.completeLibraryFolderSummaries(under: folders) {
                completeLibraryTask?.cancel()
                applyCompleteLibrary(snapshot)
                completeLibraryStatus = .completed
                updatedCompleteLibrary = true
            }
        }
        if !updatedLibrary {
            refreshLibrary(force: true)
        }
        if !updatedRecentWatching {
            refreshRecentWatching(force: true)
        }
        if !updatedTestRecentWatching {
            refreshLoadedTestRecentWatching(force: true)
        }
        if !updatedCompleteLibrary {
            refreshCompleteLibrary(force: true)
        }
    }

    // MARK: - Single-Domain Playback Navigation, History & Local File Reveal

    func openFolder(atPath path: String) {
        guard !path.isRemoteMediaPath else {
            toast?.show(LibraryToastRequest.remoteFolderOpenUnsupported)
            return
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: path, isDirectory: true))
    }

    func revealFile(atPath path: String) {
        guard !path.isRemoteMediaPath else {
            toast?.show(LibraryToastRequest.remoteFolderOpenUnsupported)
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([
            URL(fileURLWithPath: path)
        ])
    }

    func libraryPlaybackHistory(for video: LibraryVideo) -> LibraryPlaybackHistory? {
        guard let database = libraryDatabase else {
            return nil
        }
        libraryPlaybackHistoryWriter.flush()
        do {
            return try database.libraryPlaybackHistory(
                forVideoFile: URL.fromMediaPath(video.videoPath)
            )
        } catch {
            AppLogger.shared.error(
                .database,
                "Failed to load Library playback history",
                details: "error=\"\(error.localizedDescription)\""
            )
            return nil
        }
    }

    func libraryResumePositionMilliseconds(for video: LibraryVideo) -> Int {
        LibraryPlaybackIntentResolver.startPositionMilliseconds(
            history: libraryPlaybackHistory(for: video)
        )
    }

    func libraryNavigationAvailability(for video: LibraryVideo) -> (previous: Bool, next: Bool) {
        (
            previous: libraryAdjacentVideo(to: video, offset: -1) != nil,
            next: libraryAdjacentVideo(to: video, offset: 1) != nil
        )
    }

    func libraryAdjacentVideo(to selectedLibraryVideo: LibraryVideo, offset: Int) -> LibraryVideo? {
        let navigationVideos = libraryPlaybackNavigationVideos.contains {
            $0.videoPath == selectedLibraryVideo.videoPath
        }
            ? libraryPlaybackNavigationVideos
            : libraryVideos
        guard let currentIndex = navigationVideos.firstIndex(where: {
            $0.videoPath == selectedLibraryVideo.videoPath
        }) else {
            return nil
        }

        let targetIndex = currentIndex + offset
        guard navigationVideos.indices.contains(targetIndex) else {
            return nil
        }

        return navigationVideos[targetIndex]
    }
}
