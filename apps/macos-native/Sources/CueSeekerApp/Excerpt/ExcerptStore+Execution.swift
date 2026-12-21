import AppKit
import Foundation
import CueSeekerCore

enum ExcerptListPlaybackResolution {
    case resolved(target: Excerpt, cueID: Int64, cueIDs: [Int64], listID: Int64, ordinal: Int)
    case noAvailableExcerpts
}

@MainActor
extension ExcerptStore {
    // MARK: - List Overview & Playback Resolution

    func loadListOverviewIfNeeded() {
        guard !hasLoadedListOverview, listOverviewTask == nil else {
            return
        }
        reloadListOverview()
    }

    func loadListOverviewSynchronouslyIfNeeded() {
        guard !hasLoadedListOverview, let database else { return }
        listOverviewTask?.cancel()
        listOverviewTask = nil
        do {
            installListOverview(try database.excerptListOverview())
            installRecentListSummaries(try database.recentExcerptListSummaries())
        } catch {
            AppLogger.shared.error(.database, "Failed to load Excerpt list overview", fields: [("error", error.localizedDescription)])
        }
    }

    func reloadListOverview() {
        listOverviewTask?.cancel()
        guard let databaseURL else {
            if !hasLoadedListOverview {
                installListOverview(ExcerptListOverview(lists: [], uniqueCueCount: 0))
                installRecentListSummaries([])
            }
            return
        }
        let readTask = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let database = try ExcerptDatabase(path: databaseURL, access: .readOnly)
            let overview = try database.excerptListOverview()
            try Task.checkCancellation()
            return (overview, try database.recentExcerptListSummaries())
        }
        listOverviewTask = Task { @MainActor [weak self] in
            guard let self else { readTask.cancel(); return }
            defer { self.listOverviewTask = nil }
            do {
                let snapshot = try await withTaskCancellationHandler { try await readTask.value } onCancel: { readTask.cancel() }
                try Task.checkCancellation()
                self.installListOverview(snapshot.0)
                self.installRecentListSummaries(snapshot.1)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else {
                    return
                }
                AppLogger.shared.error(
                    .database,
                    "Failed to load Excerpt list overview",
                    fields: [("error", error.localizedDescription)]
                )
                if !self.hasLoadedListOverview {
                    self.installListOverview(
                        ExcerptListOverview(lists: [], uniqueCueCount: 0)
                    )
                    self.installRecentListSummaries([])
                }
            }
        }
    }

    func resolveListPlayback(
        listID: Int64
    ) -> ExcerptListPlaybackResolution? {
        guard let database else { return nil }
        do {
            guard let persistedList = try database.excerptList(id: listID) else {
                return .noAvailableExcerpts
            }
            let snapshot = try database.excerptResidentSnapshot(listID: listID)
            cueContentStore.install(snapshot.cueContents)
            let resolvedByID = Dictionary(
                uniqueKeysWithValues: snapshot.resolvedExcerpts.map { ($0.id, $0) }
            )
            let cueContentsByID = Dictionary(
                uniqueKeysWithValues: snapshot.cueContents.map { ($0.cueID, $0) }
            )
            let sortOrder = settings?.excerptSortOrder(forListID: listID) ?? .earliestDateAdded
            let facetFilter = settings?.excerptFacetFilter(forListID: listID) ?? CueFacetFilter()
            let projectedRelations = Self.projectRelations(
                baseRelations: snapshot.relations(for: sortOrder),
                resolvedExcerptsByID: resolvedByID,
                facetSnapshot: snapshot.facetSnapshot,
                searchText: tableSearchQuery(forListID: listID),
                facetFilter: facetFilter,
                includeDistribution: false,
                normalizeFacetFilter: resolvedFacetFilter,
                cueContentProvider: { [cueContentStore] cueID in
                    cueContentsByID[cueID] ?? cueContentStore.content(for: cueID)
                }
            ).relations
            let playableRelations = projectedRelations.filter {
                resolvedByID[$0.id]?.isValid == true
            }
            let cueIDs = playableRelations.map(\.cueID)
            guard !cueIDs.isEmpty else {
                return .noAvailableExcerpts
            }
            let ordinal = persistedList.recentCueID.flatMap {
                cueIDs.firstIndex(of: $0)
            } ?? 0
            let targetRelation = playableRelations[ordinal]
            let target: Excerpt
            if let content = cueContentsByID[targetRelation.cueID]
                ?? cueContentStore.content(for: targetRelation.cueID) {
                target = Excerpt(
                    cueContent: content,
                    createdAt: targetRelation.createdAt
                )
            } else if let fallback = resolvedByID[targetRelation.id] {
                target = fallback
            } else {
                return .noAvailableExcerpts
            }
            return .resolved(
                target: target,
                cueID: targetRelation.cueID,
                cueIDs: cueIDs,
                listID: listID,
                ordinal: ordinal
            )
        } catch {
            AppLogger.shared.error(
                .database,
                "Failed to open Excerpt list playback",
                fields: [("list_id", "\(listID)"), ("error", error.localizedDescription)]
            )
            return nil
        }
    }

    // MARK: - Excerpt List Editor Lifecycle, Validation, Cover Import & Saving

    func beginCreatingExcerptList(
        pendingTransfer: ExcerptListEditorPendingTransfer? = nil
    ) {
        if let pendingTransfer {
            switch pendingTransfer.target {
            case .excerpt(let item):
                guard item.isValid, (coordinator?.excerptIDsInLibrary(among: [item.id]) ?? []).contains(item.id) else {
                    toast?.show(TableToastRequest.cueNotInLibrary(count: 1))
                    return
                }
            case .excerpts(let items):
                let validIDs = coordinator?.excerptIDsInLibrary(among: items.map(\.id)) ?? []
                guard items.contains(where: { $0.isValid && validIDs.contains($0.id) }) else {
                    toast?.show(TableToastRequest.cueNotInLibrary(count: max(1, items.count)))
                    return
                }
            case .cue:
                break
            case .cues(let cueIDs):
                let validIDs = coordinator?.cueIDsInLibrary(among: cueIDs) ?? []
                guard !validIDs.isEmpty else {
                    toast?.show(TableToastRequest.cueNotInLibrary(count: max(1, cueIDs.count)))
                    return
                }
            }
        }
        guard listEditorSession == nil else {
            return
        }
        let startedAt = DebugInteractionLatencyProbe.now()
        listEditorSession = ExcerptListEditorSession(
            mode: .newList,
            pendingTransfer: pendingTransfer
        )
        DebugInteractionLatencyProbe.beginDialogOpen(
            dialogID: "excerpt_list_editor_new",
            trigger: "create_excerpt_list",
            startedAt: startedAt,
            syncPrepFinishedAt: DebugInteractionLatencyProbe.now()
        )
    }

    func presentEditExcerptListEditor(_ list: ExcerptList) {
        let startedAt = DebugInteractionLatencyProbe.now()
        guard listEditorSession == nil else {
            return
        }
        listEditorSession = ExcerptListEditorSession(mode: .edit(list))
        DebugInteractionLatencyProbe.beginDialogOpen(
            dialogID: "excerpt_list_editor_edit",
            trigger: "edit_excerpt_list",
            startedAt: startedAt,
            syncPrepFinishedAt: DebugInteractionLatencyProbe.now()
        )
    }

    func closeExcerptListEditor() {
        guard listEditorSession?.isSaving != true else {
            return
        }
        listCoverImportTask?.cancel()
        listCoverImportTask = nil
        listEditorSession = nil
    }

    func beginAddingCues(toListID listID: Int64) {
        guard addCuesSession == nil else {
            return
        }
        addCuesSession = ExcerptAddCuesSession(listID: listID)
    }

    func closeAddCuesDialog() {
        guard addCuesSession?.isSubmitting != true else {
            return
        }
        addCuesTask?.cancel()
        addCuesTask = nil
        addCuesSession = nil
    }

    func confirmAddCues(_ session: ExcerptAddCuesSession) {
        guard addCuesSession?.id == session.id, !session.isSubmitting else {
            return
        }
        let extractedCueIDs = CueDeepLink.extractCueIDs(from: session.rawText)
        guard !extractedCueIDs.isEmpty else {
            session.validationError = .noValidDeepLinks
            return
        }
        guard let databaseURL else {
            session.validationError = .databaseUpdateFailed
            return
        }

        session.validationError = nil
        session.isSubmitting = true
        if coordinator?.workbenchAccessibility.mainFocus?.scope == .dialog(.excerptAddCues) {
            _ = coordinator?.workbenchAccessibility.clearMainFocus(keepTextInputFocus: false)
        }

        let listID = session.listID
        let pendingMutationTask = mutationTask
        let pendingListSaveTask = listSaveTask
        addCuesTask?.cancel()
        addCuesTask = Task { @MainActor [weak self, weak session] in
            defer {
                if let self, self.addCuesSession?.id == session?.id {
                    session?.isSubmitting = false
                }
                self?.addCuesTask = nil
            }
            await pendingMutationTask?.value
            await pendingListSaveTask?.value
            guard let self, let session, self.addCuesSession?.id == session.id else {
                return
            }

            let hadIndexedMutationBeforeDB = self.needsReloadAfterIndexedContentMutation
            let mutationGenerationBeforeDB = self.indexedContentMutationGeneration
            do {
                let outcome: (
                    result: ExcerptAddCuesResult,
                    overview: ExcerptListOverview?,
                    recentSummaries: [ExcerptListSummary]?,
                    residentSnapshot: ExcerptResidentSnapshot?
                ) = try await AppCoordinator.runCancellableDetached(priority: .userInitiated) {
                    let db = try ExcerptDatabase(path: databaseURL)
                    let result = try db.addLiveCues(cueIDs: extractedCueIDs, toListID: listID)
                    guard !result.insertedCueIDs.isEmpty else {
                        return (result, nil, nil, nil)
                    }
                    return (
                        result,
                        try db.excerptListOverview(),
                        try db.recentExcerptListSummaries(),
                        try db.excerptResidentSnapshot(listID: listID)
                    )
                }

                guard self.addCuesSession?.id == session.id else {
                    return
                }
                let result = outcome.result
                if result.insertedCueIDs.isEmpty {
                    session.validationError = result.skippedDuplicateCueIDs.isEmpty
                        ? .noMatchingCuesInLibrary
                        : .allCuesAlreadyExist(count: result.skippedDuplicateCueIDs.count)
                    return
                }

                let newIndexedMutationArrived =
                    self.indexedContentMutationGeneration != mutationGenerationBeforeDB
                self.listOverviewTask?.cancel()
                self.listOverviewTask = nil
                self.tableRowsTask?.cancel()
                self.tableRowsTask = nil

                if hadIndexedMutationBeforeDB && !newIndexedMutationArrived {
                    self.needsReloadAfterIndexedContentMutation = false
                    self.drainPendingIndexedContentRemovalFolders()
                    self.markTableRowsStale()
                } else {
                    self.invalidateCachedResidentSnapshot(forListID: listID)
                }

                if let overview = outcome.overview {
                    self.installListOverview(overview)
                }
                if let recentSummaries = outcome.recentSummaries {
                    self.installRecentListSummaries(recentSummaries)
                }
                if let residentSnapshot = outcome.residentSnapshot {
                    self.cueContentStore.install(residentSnapshot.cueContents)
                    if self.activeListID == listID {
                        self.installResidentSnapshot(
                            residentSnapshot,
                            listID: listID,
                            dataRevision: self.tableDataRevision
                        )
                        self.beginTableResultProjection()
                        self.applyResidentExcerptTableProjection(
                            resultSnapshotID: self.tableResultSnapshotID,
                            searchText: self.tableSearchDraft,
                            facetFilter: self.tableFacetFilter,
                            sortOrder: self.tableSortOrder,
                            listID: listID,
                            dataRevision: self.tableDataRevision
                        )
                    }
                }

                session.isSubmitting = false
                self.addCuesSession = nil
                self.coordinator?.reconcileDialogAccessibilityFocus()
                if newIndexedMutationArrived {
                    self.refreshOnReappearanceIfNeeded()
                }
                self.toast?.show(
                    ExcerptToastRequest.addCuesSucceeded(count: result.insertedCueIDs.count)
                )
                AppLogger.shared.info(
                    .excerpt,
                    "Cues added to excerpt list via deep links",
                    fields: [
                        ("list_id", "\(listID)"),
                        ("added", "\(result.insertedCueIDs.count)"),
                        ("skipped_duplicates", "\(result.skippedDuplicateCueIDs.count)"),
                        ("missing", "\(result.missingCueIDs.count)")
                    ]
                )
            } catch is CancellationError {
                return
            } catch ExcerptListMutationError.listNotFound {
                guard self.addCuesSession?.id == session.id else { return }
                session.validationError = .listNotFound
            } catch {
                guard self.addCuesSession?.id == session.id else { return }
                AppLogger.shared.error(
                    .database,
                    "Failed to add cues to excerpt list via deep links",
                    fields: [("list_id", "\(listID)"), ("error", error.localizedDescription)]
                )
                session.validationError = .databaseUpdateFailed
            }
        }
    }

    func validateExcerptListEditor(_ session: ExcerptListEditorSession) {
        guard listEditorSession?.id == session.id,
              let database
        else {
            return
        }
        do {
            session.apply(validation: try database.validateExcerptList(
                name: session.name,
                description: session.listDescription,
                excludingListID: session.mode.editedList?.id
            ))
        } catch {
            AppLogger.shared.warn(
                .database,
                "Failed to validate Excerpt list",
                fields: [("error", error.localizedDescription)]
            )
        }
    }

    func beginChoosingExcerptListCover(_ session: ExcerptListEditorSession) {
        let startedAt = DebugInteractionLatencyProbe.now()
        guard listEditorSession?.id == session.id,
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
                trigger: "excerpt_list_choose_cover",
                mode: "sheet_or_modal",
                startedAt: startedAt,
                panelPresentedAt: panelPresentedAt,
                didSelect: response == .OK
            )
            guard let self,
                  let session,
                  response == .OK,
                  let sourceURL = panel.url,
                  self.listEditorSession?.id == session.id
            else {
                return
            }
            self.importExcerptListEditorCover(from: sourceURL, for: session)
        }

        SystemSheetPresentation.presentFilePanel(panel, completionHandler: completion)
    }

    func importExcerptListEditorCover(
        from sourceURL: URL,
        for session: ExcerptListEditorSession
    ) {
        let startedAt = DebugInteractionLatencyProbe.now()
        listCoverImportTask?.cancel()
        listCoverImportTask = Task { @MainActor [weak self, weak session] in
            guard let self, let session else {
                return
            }
            do {
                let source = try await Task.detached(priority: .userInitiated) {
                    try LibraryUserCoverProcessor.loadSource(at: sourceURL)
                }.value
                try Task.checkCancellation()
                guard self.listEditorSession?.id == session.id else {
                    return
                }
                let asyncLoadFinishedAt = DebugInteractionLatencyProbe.now()
                session.selectCoverSource(source)
                DebugInteractionLatencyProbe.recordDialogInternalTransition(
                    dialogID: "excerpt_list_editor",
                    transition: "enter_crop_editor",
                    trigger: "choose_image",
                    startedAt: startedAt,
                    syncPrepFinishedAt: startedAt,
                    asyncLoadFinishedAt: asyncLoadFinishedAt
                )
            } catch is CancellationError {
                return
            } catch {
                AppLogger.shared.error(
                    .database,
                    "Failed to load Excerpt list cover",
                    fields: [("file", sourceURL.lastPathComponent), ("error", error.localizedDescription)]
                )
            }
        }
    }

    func saveExcerptListEditor(_ session: ExcerptListEditorSession) {
        guard listEditorSession?.id == session.id, !session.isSaving else {
            return
        }
        validateExcerptListEditor(session)
        guard session.nameValidationMessage == nil,
              session.descriptionValidationMessage == nil
        else {
            return
        }
        guard let database, let databaseURL else {
            return
        }

        session.isSaving = true
        let source = session.selectedCoverSource
        let cropRect = session.cropRect
        let oldCoverPath = session.originalCoverPath
        let mode = session.mode
        let name = session.name
        let description = session.listDescription
        listSaveTask?.cancel()
        listSaveTask = Task { @MainActor [weak self, weak session] in
            guard let self, let session else {
                return
            }
            var publishedCoverPath: String?
            do {
                if let source {
                    publishedCoverPath = try await self.coverStorage.publish(
                        source: source,
                        cropRect: cropRect
                    )
                }
                let coverPath = publishedCoverPath ?? oldCoverPath
                let savedList: ExcerptList = try await AppCoordinator.runCancellableDetached(
                    priority: .userInitiated
                ) {
                    let db = try ExcerptDatabase(path: databaseURL)
                    switch mode {
                    case .newList:
                        return try db.createExcerptList(
                            name: name,
                            description: description,
                            coverPath: coverPath
                        )
                    case .edit(let list):
                        return try db.updateExcerptList(
                            id: list.id,
                            name: name,
                            description: description,
                            coverPath: coverPath
                        )
                    }
                }

                if publishedCoverPath != nil, oldCoverPath != nil {
                    do {
                        try await self.coverStorage.remove(path: oldCoverPath)
                    } catch {
                        AppLogger.shared.warn(
                            .database,
                            "Failed to remove replaced Excerpt list cover",
                            fields: [("error", error.localizedDescription)]
                        )
                    }
                }
                guard self.listEditorSession?.id == session.id else {
                    return
                }
                session.isSaving = false
                self.listEditorSession = nil
                switch mode {
                case .newList:
                    AppLogger.shared.info(
                        .excerpt,
                        "Excerpt list created",
                        fields: [
                            ("list_id", "\(savedList.id)"),
                            ("name", savedList.name),
                            ("has_cover", "\(savedList.coverPath != nil)")
                        ]
                    )
                case .edit:
                    AppLogger.shared.info(
                        .excerpt,
                        "Excerpt list updated",
                        fields: [
                            ("list_id", "\(savedList.id)"),
                            ("name", savedList.name),
                            ("has_cover", "\(savedList.coverPath != nil)")
                        ]
                    )
                }
                if !self.upsertListSummary(savedList) {
                    self.reloadListOverview()
                }
                if let pendingTransfer = session.pendingTransfer {
                    self.runExcerptListEditorPendingTransfer(
                        pendingTransfer,
                        toListID: savedList.id,
                        listName: savedList.name
                    )
                }
            } catch is CancellationError {
                if let publishedCoverPath {
                    try? await self.coverStorage.remove(path: publishedCoverPath)
                }
                if self.listEditorSession?.id == session.id {
                    session.isSaving = false
                }
            } catch {
                if let publishedCoverPath {
                    try? await self.coverStorage.remove(path: publishedCoverPath)
                }
                guard self.listEditorSession?.id == session.id else {
                    return
                }
                session.isSaving = false
                if let validationError = error as? ExcerptListValidationError {
                    let validation = try? database.validateExcerptList(
                        name: session.name,
                        description: session.listDescription,
                        excludingListID: session.mode.editedList?.id
                    )
                    if let validation {
                        session.apply(validation: validation)
                    } else {
                        AppLogger.shared.warn(
                            .database,
                            "Failed to revalidate Excerpt list",
                            fields: [("error", "\(validationError)")]
                        )
                    }
                } else {
                    AppLogger.shared.error(
                        .database,
                        "Failed to save Excerpt list",
                        fields: [("error", error.localizedDescription)]
                    )
                }
            }
            self.listSaveTask = nil
        }
    }

    @discardableResult
    func deleteExcerptList(id: Int64) -> Bool {
        guard database != nil, let databaseURL else {
            return false
        }
        settings?.removeExcerptListSettings(forListID: id)
        if activeListID == id {
            setActiveListID(nil)
            updateTableFacetFilter(CueFacetFilter())
            updateTableSortOrder(.earliestDateAdded)
        }
        let currentUniqueCount = listOverview.uniqueCueCount
        let deletedSummary = listOverview.lists.first(where: { $0.id == id })
        let removedCueCount = deletedSummary?.cueCount ?? 0
        let estimatedUniqueCount = max(0, currentUniqueCount - removedCueCount)
        removeListSummary(id: id, uniqueCueCount: estimatedUniqueCount)
        if !hasLoadedListOverview {
            reloadListOverview()
        }
        AppLogger.shared.info(
            .excerpt,
            "Excerpt list deleted",
            fields: [
                ("list_id", "\(id)"),
                ("name", deletedSummary?.list.name),
                ("cues", "\(removedCueCount)")
            ]
        )

        listSaveTask?.cancel()
        listSaveTask = Task { @MainActor [weak self] in
            defer { self?.listSaveTask = nil }
            do {
                let (deleted, uniqueCueCount) = try await AppCoordinator.runCancellableDetached(
                    priority: .userInitiated
                ) {
                    let db = try ExcerptDatabase(path: databaseURL)
                    let list = try db.deleteExcerptList(id: id)
                    let count = try db.uniqueExcerptCueCount()
                    return (list, count)
                }
                guard let self, !self.needsReloadAfterIndexedContentMutation else { return }
                if !self.removeListSummary(id: id, uniqueCueCount: uniqueCueCount),
                   !self.hasLoadedListOverview || self.listOverviewTask != nil {
                    self.reloadListOverview()
                }
                if let coverPath = deleted.coverPath {
                    do {
                        try await self.coverStorage.remove(path: coverPath)
                    } catch {
                        AppLogger.shared.warn(
                            .database,
                            "Failed to remove deleted Excerpt list cover",
                            fields: [("error", error.localizedDescription)]
                        )
                    }
                }
            } catch {
                AppLogger.shared.error(
                    .database,
                    "Failed to delete Excerpt list in background",
                    fields: [("list_id", "\(id)"), ("error", error.localizedDescription)]
                )
                self?.reloadListOverview()
            }
        }
        return true
    }

    // MARK: - Table Row Hydration, Projection, Filter/Sort/Search & Reappearance

    func loadTableRowsIfNeeded() {
        guard tableRowsTask == nil else {
            return
        }
        let snapshot = tableRowStore.snapshot
        guard !tableHasLoadedInitialPage
                || snapshot.totalRowCount != tableResultRowCount
                || tableRowsNeedReload
        else {
            return
        }
        reloadTableRows()
    }

    func reloadTableRows() {
        guard let listID = activeListID
                ?? (try? database?.firstExcerptListID())
        else {
            clearTableRowsForReload()
            markTableRowsLoaded(totalSavedRowCount: 0)
            return
        }

        tableRowsTask?.cancel()
        let wasActiveListIDNil = activeListID == nil
        setActiveListID(listID)
        if wasActiveListIDNil, let settings {
            updateTableFacetFilter(
                settings.excerptFacetFilter(forListID: listID)
            )
            updateTableSortOrder(
                settings.excerptSortOrder(forListID: listID)
            )
        }

        let resultSnapshotID = tableResultSnapshotID
        let searchText = tableSearchDraft
        let facetFilter = tableFacetFilter
        let sortOrder = tableSortOrder
        let dataRevision = tableDataRevision
        if residentDataRevision == dataRevision,
           residentListID == listID {
            applyResidentExcerptTableProjection(
                resultSnapshotID: resultSnapshotID,
                searchText: searchText,
                facetFilter: facetFilter,
                sortOrder: sortOrder,
                listID: listID,
                dataRevision: dataRevision
            )
            ExcerptOpenPerformanceTracker.recordDataReady(
                listID: listID,
                count: residentRelations.count,
                cacheHit: true
            )
            return
        }

        guard let databaseURL else {
            markTableRowsLoaded(totalSavedRowCount: 0)
            return
        }

        tableRowsTask = Task { @MainActor [weak self] in
            guard let self else {
                return
            }
            defer {
                if self.tableResultSnapshotID == resultSnapshotID {
                    self.tableRowsTask = nil
                }
            }

            do {
                let residentSnapshot = try await AppCoordinator.runCancellableDetached(
                    priority: .userInitiated
                ) {
                    try ExcerptDatabase(
                        path: databaseURL,
                        access: .readOnly
                    ).excerptResidentSnapshot(listID: listID)
                }
                guard self.excerptTableRequestMatches(
                    resultSnapshotID: resultSnapshotID,
                    searchText: searchText,
                    facetFilter: facetFilter,
                    sortOrder: sortOrder,
                    listID: listID,
                    dataRevision: dataRevision
                ) else {
                    ExcerptOpenPerformanceTracker.cancelOpen(listID: listID)
                    return
                }
                self.cueContentStore.install(residentSnapshot.cueContents)
                self.installResidentSnapshot(
                    residentSnapshot,
                    listID: listID,
                    dataRevision: dataRevision
                )
                self.applyResidentExcerptTableProjection(
                    resultSnapshotID: resultSnapshotID,
                    searchText: searchText,
                    facetFilter: facetFilter,
                    sortOrder: sortOrder,
                    listID: listID,
                    dataRevision: dataRevision
                )
                ExcerptOpenPerformanceTracker.recordDataReady(
                    listID: listID,
                    count: residentSnapshot.relations.count,
                    cacheHit: false
                )
            } catch is CancellationError {
                ExcerptOpenPerformanceTracker.cancelOpen(listID: listID)
                return
            } catch {
                guard !Task.isCancelled else { return }
                AppLogger.shared.error(
                    .database,
                    "Failed to load resident Excerpt data",
                    fields: [("list_id", "\(listID)"), ("error", error.localizedDescription)]
                )
                ExcerptOpenPerformanceTracker.cancelOpen(listID: listID)
                if self.excerptTableRequestMatches(
                    resultSnapshotID: resultSnapshotID,
                    searchText: searchText,
                    facetFilter: facetFilter,
                    sortOrder: sortOrder,
                    listID: listID,
                    dataRevision: dataRevision
                ) {
                    self.markTableRowsLoaded(totalSavedRowCount: 0)
                }
            }
        }
    }

    func prepareForIndexedContentMutation(under folders: [URL]) {
        needsReloadAfterIndexedContentMutation = true
        indexedContentMutationGeneration += 1
        pendingContentRemovalFolders.append(contentsOf: folders)
    }

    func markReloadNeededAfterIndexedContentMutation() {
        needsReloadAfterIndexedContentMutation = true
        indexedContentMutationGeneration += 1
    }

    func refreshOnReappearanceIfNeeded() {
        guard needsReloadAfterIndexedContentMutation else {
            return
        }
        needsReloadAfterIndexedContentMutation = false
        drainPendingIndexedContentRemovalFolders()
        markTableRowsStale()
        reloadListOverview()
        reloadTableRows()
    }

    private func drainPendingIndexedContentRemovalFolders() {
        let folders = pendingContentRemovalFolders
        pendingContentRemovalFolders.removeAll()
        guard !folders.isEmpty else { return }
        cueContentStore.remove { content in
            folders.contains { folder in
                MediaFolderPathMatching.path(content.subtitlePath, isUnder: folder)
            }
        }
    }

    func refreshForLibraryWatchStateChange() {
        guard residentDataRevision != nil else { return }
        markTableRowsStale()
        reloadTableRows()
    }

    private func resolvedFacetFilter(_ filter: CueFacetFilter) -> CueFacetFilter {
        coordinator?.search.normalizedFacetFilter(filter) ?? filter
    }

    func applyCompletedRename(
        _ steps: [LibraryRenameStep],
        normalizeFacetFilter overrideNormalizer: ((CueFacetFilter) -> CueFacetFilter)? = nil
    ) {
        let normalizer = overrideNormalizer ?? resolvedFacetFilter
        let rewrittenFilter = normalizer(
            tableFacetFilter.rewritingFolderPaths(steps)
        )
        _ = updateTableFacetFilter(rewrittenFilter)
        let cachedCueIDs = cueContentStore.cachedCueIDs
        if let databaseURL,
           !cachedCueIDs.isEmpty,
           let updatedContents = try? CueContentDatabase(path: databaseURL)
               .cueContents(forCueIDs: cachedCueIDs),
           !updatedContents.isEmpty {
            cueContentStore.install(updatedContents)
        }
        applyRename(steps, cueContentStore: cueContentStore)
        if hasLoadedListOverview, let database {
            if let overview = try? database.excerptListOverview() {
                installListOverview(overview)
            }
            if let summaries = try? database.recentExcerptListSummaries() {
                installRecentListSummaries(summaries)
            }
        }
        reloadListOverview()
    }

    func updateFacetFilter(_ filter: CueFacetFilter) {
        guard updateTableFacetFilter(filter),
              let listID = activeListID
        else {
            return
        }
        AppLogger.shared.info(
            .excerpt,
            "Excerpt filter updated",
            fields: [
                ("list_id", "\(listID)"),
                ("filtered", "\(!filter.isEmpty)")
            ]
        )
        settings?.setExcerptFacetFilter(filter, forListID: listID)
        if needsReloadAfterIndexedContentMutation {
            refreshOnReappearanceIfNeeded()
            return
        }
        let dataRevision = tableDataRevision
        guard residentDataRevision == dataRevision,
              residentListID == listID
        else {
            reloadTableRows()
            return
        }

        beginTableResultProjection()
        applyResidentExcerptTableProjection(
            resultSnapshotID: tableResultSnapshotID,
            searchText: tableSearchDraft,
            facetFilter: filter,
            sortOrder: tableSortOrder,
            listID: listID,
            dataRevision: dataRevision
        )
    }

    func updateSortOrder(_ sortOrder: ExcerptSortOrder) {
        guard updateTableSortOrder(sortOrder),
              let listID = activeListID
        else {
            return
        }
        AppLogger.shared.info(
            .excerpt,
            "Excerpt sort order updated",
            fields: [
                ("list_id", "\(listID)"),
                ("sort", sortOrder.rawValue)
            ]
        )
        settings?.setExcerptSortOrder(sortOrder, forListID: listID)
        if needsReloadAfterIndexedContentMutation {
            refreshOnReappearanceIfNeeded()
            return
        }
        let dataRevision = tableDataRevision
        guard residentDataRevision == dataRevision,
              residentListID == listID
        else {
            reloadTableRows()
            return
        }

        beginTableResultProjection()
        applyResidentExcerptTableProjection(
            resultSnapshotID: tableResultSnapshotID,
            searchText: tableSearchDraft,
            facetFilter: tableFacetFilter,
            sortOrder: sortOrder,
            listID: listID,
            dataRevision: dataRevision
        )
    }

    func updateSearchQuery(_ searchText: String) {
        guard updateTableSearchDraft(searchText) else {
            return
        }
        let normalizedSearchText = tableSearchDraft
        if needsReloadAfterIndexedContentMutation {
            refreshOnReappearanceIfNeeded()
            return
        }
        guard let listID = activeListID else {
            reloadTableRows()
            return
        }
        let dataRevision = tableDataRevision
        guard residentDataRevision == dataRevision,
              residentListID == listID
        else {
            reloadTableRows()
            return
        }

        beginTableResultProjection()
        applyResidentExcerptTableProjection(
            resultSnapshotID: tableResultSnapshotID,
            searchText: normalizedSearchText,
            facetFilter: tableFacetFilter,
            sortOrder: tableSortOrder,
            listID: listID,
            dataRevision: dataRevision
        )
    }

    /// The Excerpt table's rows for a search text and a selection, with the
    /// counts by the usual rule. The table installs them; the Filter dialog
    /// reads them for a selection it has not handed to the table yet.
    func residentExcerptTableProjection(
        searchText: String,
        facetFilter: CueFacetFilter,
        sortOrder: ExcerptSortOrder? = nil,
        includeDistribution: Bool = true
    ) -> (relations: [ExcerptRelation], distribution: CueFacetDistribution) {
        let resolvedSortOrder = sortOrder ?? tableSortOrder
        return Self.projectRelations(
            baseRelations: residentRelations(for: resolvedSortOrder),
            resolvedExcerptsByID: residentExcerptsByID,
            facetSnapshot: residentFacetSnapshot,
            searchText: searchText,
            facetFilter: facetFilter,
            includeDistribution: includeDistribution,
            normalizeFacetFilter: resolvedFacetFilter,
            cueContentProvider: { [cueContentStore] cueID in
                cueContentStore.content(for: cueID)
            }
        )
    }

    static func projectRelations(
        baseRelations: [ExcerptRelation],
        resolvedExcerptsByID: [Int64: Excerpt],
        facetSnapshot: CueFacetSnapshot?,
        searchText: String,
        facetFilter: CueFacetFilter,
        includeDistribution: Bool = true,
        normalizeFacetFilter: (CueFacetFilter) -> CueFacetFilter = { $0 },
        cueContentProvider: (Int64) -> CueContent?
    ) -> (relations: [ExcerptRelation], distribution: CueFacetDistribution) {
        let trimmedSearchText = searchText.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        let normalizedFilter = normalizeFacetFilter(facetFilter)
        if trimmedSearchText.isEmpty, normalizedFilter.isEmpty, !includeDistribution {
            return (baseRelations, .zero)
        }

        let matchingCueIDs: Set<Int64>?
        if normalizedFilter.isEmpty {
            matchingCueIDs = nil
        } else if let facetSnapshot {
            matchingCueIDs = Set(
                facetSnapshot.filteredCueIDs(
                    using: normalizedFilter,
                    limit: facetSnapshot.cueIDs.count
                ).cueIDs
            )
        } else {
            matchingCueIDs = []
        }

        let needsSearchMatch = !trimmedSearchText.isEmpty
        var validSearchMatchingCueIDs = Set<Int64>()
        if includeDistribution {
            validSearchMatchingCueIDs.reserveCapacity(baseRelations.count)
        }

        let projectedRelations: [ExcerptRelation]
        if !needsSearchMatch, matchingCueIDs == nil {
            var missingAnyResolved = false
            for relation in baseRelations {
                guard let resolved = resolvedExcerptsByID[relation.id] else {
                    missingAnyResolved = true
                    continue
                }
                if resolved.isValid {
                    validSearchMatchingCueIDs.insert(relation.cueID)
                }
            }
            projectedRelations = missingAnyResolved
                ? baseRelations.filter { resolvedExcerptsByID[$0.id] != nil }
                : baseRelations
        } else {
            projectedRelations = baseRelations.filter { relation in
                guard let resolved = resolvedExcerptsByID[relation.id] else {
                    return false
                }
                if !includeDistribution,
                   let matchingCueIDs,
                   !matchingCueIDs.contains(relation.cueID) {
                    return false
                }
                let matchesSearch = !needsSearchMatch
                    || SubtitleSearchQueryMatcher.matches(
                        cueContentProvider(relation.cueID)?.content ?? resolved.content,
                        query: trimmedSearchText
                    )
                if includeDistribution, matchesSearch, resolved.isValid {
                    validSearchMatchingCueIDs.insert(relation.cueID)
                }
                if let matchingCueIDs, !matchingCueIDs.contains(relation.cueID) {
                    return false
                }
                return matchesSearch
            }
        }

        guard includeDistribution else {
            return (projectedRelations, .zero)
        }
        let validFacetSnapshot = facetSnapshot?.keeping(
            cueIDs: validSearchMatchingCueIDs
        ) ?? .empty
        let validDistribution = validFacetSnapshot.filteredCueIDs(
            using: normalizedFilter,
            limit: validFacetSnapshot.cueIDs.count
        ).distribution
        return (projectedRelations, validDistribution)
    }

    func applyResidentExcerptTableProjection(
        resultSnapshotID: UUID,
        searchText: String,
        facetFilter: CueFacetFilter,
        sortOrder: ExcerptSortOrder,
        listID: Int64,
        dataRevision: Int
    ) {
        guard excerptTableRequestMatches(
            resultSnapshotID: resultSnapshotID,
            searchText: searchText,
            facetFilter: facetFilter,
            sortOrder: sortOrder,
            listID: listID,
            dataRevision: dataRevision
        ) else {
            return
        }

        let relations = residentExcerptTableProjection(
            searchText: searchText,
            facetFilter: facetFilter,
            sortOrder: sortOrder,
            includeDistribution: false
        ).relations
        let trimmedSearchText = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedSearchText.isEmpty {
            AppLogger.shared.info(
                .excerpt,
                "Excerpt search applied",
                fields: [
                    ("list_id", "\(listID)"),
                    AppLogger.queryLogField(value: trimmedSearchText),
                    ("results", "\(relations.count)"),
                    ("total", "\(residentRelations.count)")
                ]
            )
        }
        installTableResultExcerptIDs(relations.map(\.id))
        markTableRowsLoaded(
            totalSavedRowCount: residentRelations.count
        )
        tableRowStore.updateResidentExcerptRelations(
            relations,
            resolvedExcerptsByID: residentExcerptsByID,
            cueContentProvider: { [cueContentStore] cueID in
                cueContentStore.content(for: cueID)
            },
            cueContentRevision: cueContentStore.revision
        )
    }

    func excerptTableRequestMatches(
        resultSnapshotID: UUID,
        searchText: String,
        facetFilter: CueFacetFilter,
        sortOrder: ExcerptSortOrder,
        listID: Int64,
        dataRevision: Int
    ) -> Bool {
        !Task.isCancelled
            && tableResultSnapshotID == resultSnapshotID
            && tableSearchDraft == searchText
            && tableFacetFilter == facetFilter
            && tableSortOrder == sortOrder
            && activeListID == listID
            && tableDataRevision == dataRevision
    }

    // MARK: - Excerpt CRUD Mutations & Optimistic Recent Playback Updates

    private func reportExcerptSave(
        _ request: ToastRequest,
        _ report: ExcerptSaveReport
    ) {
        switch report {
        case .toast:
            toast?.show(request)
        case .playbackFeedback:
            coordinator?.playback.playbackViewModel?.showExcerptSaveFeedback(
                message: request.message,
                icon: request.icon,
                iconWeight: request.iconWeight,
                durationMilliseconds: UInt64(request.duration * 1_000)
            )
        }
    }

    private func reportExcerptCueNotInLibrary(count: Int, report: ExcerptSaveReport) {
        switch report {
        case .toast:
            if count <= 1 {
                toast?.show(TableToastRequest.cueNotInLibrary)
            } else {
                toast?.show(TableToastRequest.cueNotInLibrary(count: count))
            }
        case .playbackFeedback:
            coordinator?.playback.playbackViewModel?.showNotInLibraryFeedback()
        }
    }

    private func runExcerptListEditorPendingTransfer(
        _ transfer: ExcerptListEditorPendingTransfer,
        toListID destinationListID: Int64,
        listName: String
    ) {
        switch (transfer.action, transfer.target) {
        case (.saveToExcerpt, .cue(let cueID)):
            saveExcerpt(
                cueID: cueID,
                toListID: destinationListID,
                listName: listName,
                report: transfer.report
            )
        case (.saveToExcerpt, .cues(let cueIDs)):
            saveExcerpts(
                cueIDs: cueIDs,
                toListID: destinationListID,
                listName: listName,
                report: transfer.report
            )
        case (.moveToList, .excerpt(let item)):
            _ = moveExcerpt(
                item,
                toListID: destinationListID,
                listName: listName
            )
        case (.moveToList, .excerpts(let items)):
            _ = moveExcerpts(
                items,
                toListID: destinationListID,
                listName: listName
            )
        case (.duplicateToList, .excerpt(let item)):
            _ = duplicateExcerpt(
                item,
                toListID: destinationListID,
                listName: listName
            )
        case (.duplicateToList, .excerpts(let items)):
            _ = duplicateExcerpts(
                items,
                toListID: destinationListID,
                listName: listName
            )
        default:
            break
        }
    }

    @discardableResult
    func saveExcerpt(
        cueID: Int64,
        toListID destinationListID: Int64,
        listName: String,
        report: ExcerptSaveReport
    ) -> Bool {
        if coordinator?.isCueInLibrary(cueID) != true {
            reportExcerptCueNotInLibrary(count: 1, report: report)
            return false
        }
        guard let database, let databaseURL else {
            reportExcerptSave(ExcerptToastRequest.saveFailed(listName: listName), report)
            return false
        }
        let destination: ExcerptList
        do {
            guard let availableDestination = try database.excerptList(
                id: destinationListID
            ) else {
                reportExcerptSave(
                    ExcerptToastRequest.destinationUnavailable(listName: listName),
                    report
                )
                return false
            }
            destination = availableDestination
        } catch {
            AppLogger.shared.error(
                .database,
                "Failed to resolve Excerpt save destination",
                fields: [("list_id", "\(destinationListID)"), ("error", error.localizedDescription)]
            )
            reportExcerptSave(ExcerptToastRequest.saveFailed(listName: listName), report)
            return false
        }

        do {
            guard try database.excerpt(
                cueID: cueID,
                listID: destinationListID
            ) == nil else {
                reportExcerptSave(
                    ExcerptToastRequest.destinationAlreadyContainsCue(listName: destination.name),
                    report
                )
                return false
            }
            invalidateCachedResidentSnapshot(forListID: destinationListID)
            if !adjustListCueCounts(
                [destinationListID: 1],
                addedCueIDsByListID: [destinationListID: [cueID]],
                editedListOrder: [destinationListID]
            ) {
                reloadListOverview()
            }
            reportExcerptSave(
                ExcerptToastRequest.saveSucceeded(listName: destination.name),
                report
            )
            AppLogger.shared.info(
                .excerpt,
                "Excerpt saved to list",
                fields: [
                    ("cue_id", "\(cueID)"),
                    ("list_id", "\(destinationListID)"),
                    ("list", destination.name)
                ]
            )

            mutationTask?.cancel()
            mutationTask = Task { @MainActor [weak self] in
                defer { self?.mutationTask = nil }
                do {
                    let (uniqueCueCount, recentSummaries) = try await AppCoordinator.runCancellableDetached(priority: .userInitiated) {
                        let db = try ExcerptDatabase(path: databaseURL)
                        _ = try db.upsertExcerpt(cueID: cueID, listID: destinationListID)
                        return (try db.uniqueExcerptCueCount(), try db.recentExcerptListSummaries())
                    }
                    guard let self, !self.needsReloadAfterIndexedContentMutation else { return }
                    self.invalidateCachedResidentSnapshot(forListID: destinationListID)
                    _ = self.adjustListCueCounts([destinationListID: 0], uniqueCueCount: uniqueCueCount)
                    self.installRecentListSummaries(recentSummaries)
                    self.syncOverviewListMetadata(from: recentSummaries)
                } catch {
                    AppLogger.shared.error(
                        .database,
                        "Failed to save Excerpt in background",
                        fields: [("cue_id", "\(cueID)"), ("list_id", "\(destinationListID)"), ("error", error.localizedDescription)]
                    )
                    guard let self else { return }
                    self.reportExcerptSave(
                        ExcerptToastRequest.saveFailed(listName: destination.name),
                        report
                    )
                    self.reloadListOverview()
                }
            }
            return true
        } catch {
            AppLogger.shared.error(
                .database,
                "Failed to save Excerpt",
                fields: [("cue_id", "\(cueID)"), ("list_id", "\(destinationListID)"), ("error", error.localizedDescription)]
            )
            reportExcerptSave(
                ExcerptToastRequest.saveFailed(listName: destination.name),
                report
            )
        }
        return false
    }

    @discardableResult
    func saveExcerpts(
        cueIDs: [Int64],
        toListID destinationListID: Int64,
        listName: String,
        report: ExcerptSaveReport = .toast
    ) -> Bool {
        let inLibrarySet = coordinator?.cueIDsInLibrary(among: cueIDs) ?? []
        var seenCueIDs = Set<Int64>()
        let validCueIDs = cueIDs.filter {
            inLibrarySet.contains($0) && seenCueIDs.insert($0).inserted
        }
        guard !validCueIDs.isEmpty else {
            reportExcerptCueNotInLibrary(count: max(1, cueIDs.count), report: report)
            return false
        }
        guard let database, let databaseURL else {
            reportExcerptSave(ExcerptToastRequest.saveFailed(listName: listName), report)
            return false
        }
        let destination: ExcerptList
        do {
            guard let availableDestination = try database.excerptList(
                id: destinationListID
            ) else {
                reportExcerptSave(
                    ExcerptToastRequest.destinationUnavailable(listName: listName),
                    report
                )
                return false
            }
            destination = availableDestination
        } catch {
            AppLogger.shared.error(
                .database,
                "Failed to resolve Excerpt batch save destination",
                fields: [("list_id", "\(destinationListID)"), ("error", error.localizedDescription)]
            )
            reportExcerptSave(ExcerptToastRequest.saveFailed(listName: listName), report)
            return false
        }

        do {
            let existingSet = try database.existingCueIDs(
                inListID: destinationListID,
                among: validCueIDs
            )
            let insertedCueIDs = validCueIDs.filter { !existingSet.contains($0) }
            guard !insertedCueIDs.isEmpty else {
                reportExcerptSave(
                    ExcerptToastRequest.destinationAlreadyContainsCue(listName: destination.name),
                    report
                )
                return false
            }
            invalidateCachedResidentSnapshot(forListID: destinationListID)
            if !adjustListCueCounts(
                [destinationListID: insertedCueIDs.count],
                addedCueIDsByListID: [destinationListID: Set(insertedCueIDs)],
                editedListOrder: [destinationListID]
            ) {
                reloadListOverview()
            }
            reportExcerptSave(
                ExcerptToastRequest.saveSucceeded(listName: destination.name),
                report
            )
            AppLogger.shared.info(
                .excerpt,
                "Excerpts saved to list",
                fields: [
                    ("count", "\(insertedCueIDs.count)"),
                    ("skipped", "\(validCueIDs.count - insertedCueIDs.count)"),
                    ("list_id", "\(destinationListID)"),
                    ("list", destination.name)
                ]
            )

            mutationTask?.cancel()
            mutationTask = Task { @MainActor [weak self] in
                defer { self?.mutationTask = nil }
                do {
                    let (uniqueCueCount, recentSummaries) = try await AppCoordinator.runCancellableDetached(priority: .userInitiated) {
                        let db = try ExcerptDatabase(path: databaseURL)
                        _ = try db.upsertExcerpts(cueIDs: insertedCueIDs, listID: destinationListID)
                        return (try db.uniqueExcerptCueCount(), try db.recentExcerptListSummaries())
                    }
                    guard let self, !self.needsReloadAfterIndexedContentMutation else { return }
                    self.invalidateCachedResidentSnapshot(forListID: destinationListID)
                    _ = self.adjustListCueCounts([destinationListID: 0], uniqueCueCount: uniqueCueCount)
                    self.installRecentListSummaries(recentSummaries)
                    self.syncOverviewListMetadata(from: recentSummaries)
                } catch {
                    AppLogger.shared.error(
                        .database,
                        "Failed to save Excerpts in background",
                        fields: [("count", "\(insertedCueIDs.count)"), ("list_id", "\(destinationListID)"), ("error", error.localizedDescription)]
                    )
                    guard let self else { return }
                    self.reportExcerptSave(
                        ExcerptToastRequest.saveFailed(listName: destination.name),
                        report
                    )
                    self.reloadListOverview()
                }
            }
            return true
        } catch {
            AppLogger.shared.error(
                .database,
                "Failed to save Excerpts",
                fields: [("count", "\(validCueIDs.count)"), ("list_id", "\(destinationListID)"), ("error", error.localizedDescription)]
            )
            reportExcerptSave(
                ExcerptToastRequest.saveFailed(listName: destination.name),
                report
            )
        }
        return false
    }

    @discardableResult
    func moveExcerpt(
        _ item: Excerpt,
        toListID destinationListID: Int64,
        listName: String
    ) -> Bool {
        guard item.isValid, (coordinator?.excerptIDsInLibrary(among: [item.id]) ?? []).contains(item.id) else {
            toast?.show(TableToastRequest.cueNotInLibrary)
            return false
        }
        guard let database, let databaseURL else {
            toast?.show(ExcerptToastRequest.moveFailed)
            return false
        }
        let destination: ExcerptList
        do {
            guard let availableDestination = try database.excerptList(
                id: destinationListID
            ) else {
                toast?.show(
                    ExcerptToastRequest.destinationUnavailable(listName: listName)
                )
                return false
            }
            destination = availableDestination
        } catch {
            AppLogger.shared.error(
                .database,
                "Failed to resolve Excerpt move destination",
                fields: [("list_id", "\(destinationListID)"), ("error", error.localizedDescription)]
            )
            toast?.show(ExcerptToastRequest.moveFailed)
            return false
        }

        let relation = residentRelations.first(where: { $0.id == item.id })
            ?? (try? database.excerptRelation(id: item.id))
        if let relation,
           let exists = try? database.excerptRelationExists(cueID: relation.cueID, listID: destinationListID),
           exists {
            toast?.show(
                ExcerptToastRequest.destinationAlreadyContainsCue(listName: destination.name)
            )
            return false
        }

        invalidateCachedResidentSnapshot(forListID: destinationListID)
        let sourceListID = activeListID
        removeExcerptFromCurrentProjection(id: item.id)
        let didUpdateOverview = sourceListID.map { sourceID in
            let cueIDSet: Set<Int64> = relation.map { [$0.cueID] } ?? []
            return adjustListCueCounts(
                [
                    sourceID: -1,
                    destinationListID: 1,
                ],
                addedCueIDsByListID: cueIDSet.isEmpty ? [:] : [destinationListID: cueIDSet],
                removedCueIDsByListID: cueIDSet.isEmpty ? [:] : [sourceID: cueIDSet],
                editedListOrder: [sourceID, destinationListID]
            )
        } ?? false
        if !didUpdateOverview {
            reloadListOverview()
        }
        toast?.show(ExcerptToastRequest.moveSucceeded(listName: destination.name))
        AppLogger.shared.info(
            .excerpt,
            "Excerpt moved to list",
            fields: [
                ("excerpt_id", "\(item.id)"),
                ("from_list_id", sourceListID.map { "\($0)" }),
                ("to_list_id", "\(destinationListID)"),
                ("to_list", destination.name)
            ]
        )

        let itemID = item.id
        let destinationName = destination.name
        mutationTask?.cancel()
        mutationTask = Task { @MainActor [weak self] in
            defer { self?.mutationTask = nil }
            do {
                let recentSummaries = try await AppCoordinator.runCancellableDetached(priority: .userInitiated) {
                    let db = try ExcerptDatabase(path: databaseURL)
                    _ = try db.moveExcerpt(id: itemID, toListID: destinationListID)
                    return try db.recentExcerptListSummaries()
                }
                guard let self, !self.needsReloadAfterIndexedContentMutation else { return }
                self.installRecentListSummaries(recentSummaries)
                self.syncOverviewListMetadata(from: recentSummaries)
            } catch ExcerptTransferError.destinationUnavailable {
                self?.toast?.show(ExcerptToastRequest.destinationUnavailable(listName: destinationName))
                self?.reloadListOverview()
                self?.reloadTableRows()
            } catch ExcerptTransferError.destinationAlreadyContainsCue {
                self?.toast?.show(ExcerptToastRequest.destinationAlreadyContainsCue(listName: destinationName))
                self?.reloadListOverview()
                self?.reloadTableRows()
            } catch {
                AppLogger.shared.error(
                    .database,
                    "Failed to move Excerpt in background",
                    fields: [("excerpt_id", "\(itemID)"), ("list_id", "\(destinationListID)"), ("error", error.localizedDescription)]
                )
                self?.toast?.show(ExcerptToastRequest.moveFailed)
                self?.reloadListOverview()
                self?.reloadTableRows()
            }
        }
        return true
    }

    @discardableResult
    func moveExcerpts(
        _ items: [Excerpt],
        toListID destinationListID: Int64,
        listName: String
    ) -> Bool {
        let inLibrarySet = coordinator?.excerptIDsInLibrary(among: items.map(\.id)) ?? []
        var seenIDs = Set<Int64>()
        let validItems = items.filter {
            $0.isValid && inLibrarySet.contains($0.id) && seenIDs.insert($0.id).inserted
        }
        guard !validItems.isEmpty else {
            toast?.show(TableToastRequest.cueNotInLibrary(count: max(1, items.count)))
            return false
        }
        guard let database, let databaseURL else {
            toast?.show(ExcerptToastRequest.moveFailed)
            return false
        }
        let destination: ExcerptList
        do {
            guard let availableDestination = try database.excerptList(
                id: destinationListID
            ) else {
                toast?.show(
                    ExcerptToastRequest.destinationUnavailable(listName: listName)
                )
                return false
            }
            destination = availableDestination
        } catch {
            AppLogger.shared.error(
                .database,
                "Failed to resolve Excerpt batch move destination",
                fields: [("list_id", "\(destinationListID)"), ("error", error.localizedDescription)]
            )
            toast?.show(ExcerptToastRequest.moveFailed)
            return false
        }

        let relationByID = resolvedRelationsByID(for: validItems.map(\.id), database: database)
        let candidateCueIDs = validItems.compactMap { relationByID[$0.id]?.cueID }
        let existingDestinationCueIDs = (try? database.existingCueIDs(
            inListID: destinationListID,
            among: candidateCueIDs
        )) ?? []

        var plannedCueIDs = existingDestinationCueIDs
        var itemsToMove: [Excerpt] = []
        var movedCueIDs = Set<Int64>()
        for item in validItems {
            if let relation = relationByID[item.id] {
                guard plannedCueIDs.insert(relation.cueID).inserted else {
                    continue
                }
                itemsToMove.append(item)
                movedCueIDs.insert(relation.cueID)
            } else {
                itemsToMove.append(item)
            }
        }
        guard !itemsToMove.isEmpty else {
            toast?.show(
                ExcerptToastRequest.destinationAlreadyContainsCue(listName: destination.name)
            )
            return false
        }

        invalidateCachedResidentSnapshot(forListID: destinationListID)
        let sourceListID = activeListID
        removeExcerptsFromCurrentProjection(ids: Set(itemsToMove.map(\.id)))
        let moveCount = itemsToMove.count
        let didUpdateOverview = sourceListID.map { sourceID in
            adjustListCueCounts(
                [
                    sourceID: -moveCount,
                    destinationListID: moveCount,
                ],
                addedCueIDsByListID: movedCueIDs.isEmpty ? [:] : [destinationListID: movedCueIDs],
                removedCueIDsByListID: movedCueIDs.isEmpty ? [:] : [sourceID: movedCueIDs],
                editedListOrder: [sourceID, destinationListID]
            )
        } ?? false
        if !didUpdateOverview {
            reloadListOverview()
        }
        toast?.show(ExcerptToastRequest.moveSucceeded(listName: destination.name))
        AppLogger.shared.info(
            .excerpt,
            "Excerpts moved to list",
            fields: [
                ("count", "\(moveCount)"),
                ("skipped", "\(validItems.count - moveCount)"),
                ("from_list_id", sourceListID.map { "\($0)" }),
                ("to_list_id", "\(destinationListID)"),
                ("to_list", destination.name)
            ]
        )

        let moveIDs = itemsToMove.map(\.id)
        let destinationName = destination.name
        mutationTask?.cancel()
        mutationTask = Task { @MainActor [weak self] in
            defer { self?.mutationTask = nil }
            do {
                let recentSummaries = try await AppCoordinator.runCancellableDetached(priority: .userInitiated) {
                    let db = try ExcerptDatabase(path: databaseURL)
                    _ = try db.moveExcerpts(ids: moveIDs, toListID: destinationListID)
                    return try db.recentExcerptListSummaries()
                }
                guard let self, !self.needsReloadAfterIndexedContentMutation else { return }
                self.installRecentListSummaries(recentSummaries)
                self.syncOverviewListMetadata(from: recentSummaries)
            } catch ExcerptTransferError.destinationUnavailable {
                self?.toast?.show(ExcerptToastRequest.destinationUnavailable(listName: destinationName))
                self?.reloadListOverview()
                self?.reloadTableRows()
            } catch ExcerptTransferError.destinationAlreadyContainsCue {
                self?.toast?.show(ExcerptToastRequest.destinationAlreadyContainsCue(listName: destinationName))
                self?.reloadListOverview()
                self?.reloadTableRows()
            } catch {
                AppLogger.shared.error(
                    .database,
                    "Failed to move Excerpts in background",
                    fields: [("count", "\(moveIDs.count)"), ("list_id", "\(destinationListID)"), ("error", error.localizedDescription)]
                )
                self?.toast?.show(ExcerptToastRequest.moveFailed)
                self?.reloadListOverview()
                self?.reloadTableRows()
            }
        }
        return true
    }

    @discardableResult
    func duplicateExcerpt(
        _ item: Excerpt,
        toListID destinationListID: Int64,
        listName: String
    ) -> Bool {
        guard item.isValid, (coordinator?.excerptIDsInLibrary(among: [item.id]) ?? []).contains(item.id) else {
            toast?.show(TableToastRequest.cueNotInLibrary)
            return false
        }
        guard let database, let databaseURL else {
            toast?.show(ExcerptToastRequest.duplicateFailed)
            return false
        }
        let destination: ExcerptList
        do {
            guard let availableDestination = try database.excerptList(
                id: destinationListID
            ) else {
                toast?.show(
                    ExcerptToastRequest.destinationUnavailable(listName: listName)
                )
                return false
            }
            destination = availableDestination
        } catch {
            AppLogger.shared.error(
                .database,
                "Failed to resolve Excerpt duplicate destination",
                fields: [("list_id", "\(destinationListID)"), ("error", error.localizedDescription)]
            )
            toast?.show(ExcerptToastRequest.duplicateFailed)
            return false
        }

        let relation = residentRelations.first(where: { $0.id == item.id })
            ?? (try? database.excerptRelation(id: item.id))
        if let relation,
           let exists = try? database.excerptRelationExists(cueID: relation.cueID, listID: destinationListID),
           exists {
            toast?.show(
                ExcerptToastRequest.destinationAlreadyContainsCue(listName: destination.name)
            )
            return false
        }

        invalidateCachedResidentSnapshot(forListID: destinationListID)
        let addedCueIDs: [Int64: Set<Int64>] = relation.map { [destinationListID: [$0.cueID]] } ?? [:]
        if !adjustListCueCounts(
            [destinationListID: 1],
            addedCueIDsByListID: addedCueIDs,
            editedListOrder: [destinationListID]
        ) {
            reloadListOverview()
        }
        toast?.show(ExcerptToastRequest.duplicateSucceeded(listName: destination.name))
        AppLogger.shared.info(
            .excerpt,
            "Excerpt duplicated to list",
            fields: [
                ("excerpt_id", "\(item.id)"),
                ("to_list_id", "\(destinationListID)"),
                ("to_list", destination.name)
            ]
        )

        let itemID = item.id
        let destinationName = destination.name
        mutationTask?.cancel()
        mutationTask = Task { @MainActor [weak self] in
            defer { self?.mutationTask = nil }
            do {
                let recentSummaries = try await AppCoordinator.runCancellableDetached(priority: .userInitiated) {
                    let db = try ExcerptDatabase(path: databaseURL)
                    _ = try db.duplicateExcerpt(id: itemID, toListID: destinationListID)
                    return try db.recentExcerptListSummaries()
                }
                guard let self, !self.needsReloadAfterIndexedContentMutation else { return }
                self.installRecentListSummaries(recentSummaries)
                self.syncOverviewListMetadata(from: recentSummaries)
            } catch ExcerptTransferError.destinationUnavailable {
                self?.toast?.show(ExcerptToastRequest.destinationUnavailable(listName: destinationName))
                self?.reloadListOverview()
            } catch ExcerptTransferError.destinationAlreadyContainsCue {
                self?.toast?.show(ExcerptToastRequest.destinationAlreadyContainsCue(listName: destinationName))
                self?.reloadListOverview()
            } catch {
                AppLogger.shared.error(
                    .database,
                    "Failed to duplicate Excerpt in background",
                    fields: [("excerpt_id", "\(itemID)"), ("list_id", "\(destinationListID)"), ("error", error.localizedDescription)]
                )
                self?.toast?.show(ExcerptToastRequest.duplicateFailed)
                self?.reloadListOverview()
            }
        }
        return true
    }

    @discardableResult
    func duplicateExcerpts(
        _ items: [Excerpt],
        toListID destinationListID: Int64,
        listName: String
    ) -> Bool {
        let inLibrarySet = coordinator?.excerptIDsInLibrary(among: items.map(\.id)) ?? []
        var seenIDs = Set<Int64>()
        let validItems = items.filter {
            $0.isValid && inLibrarySet.contains($0.id) && seenIDs.insert($0.id).inserted
        }
        guard !validItems.isEmpty else {
            toast?.show(TableToastRequest.cueNotInLibrary(count: max(1, items.count)))
            return false
        }
        guard let database, let databaseURL else {
            toast?.show(ExcerptToastRequest.duplicateFailed)
            return false
        }
        let destination: ExcerptList
        do {
            guard let availableDestination = try database.excerptList(
                id: destinationListID
            ) else {
                toast?.show(
                    ExcerptToastRequest.destinationUnavailable(listName: listName)
                )
                return false
            }
            destination = availableDestination
        } catch {
            AppLogger.shared.error(
                .database,
                "Failed to resolve Excerpt batch duplicate destination",
                fields: [("list_id", "\(destinationListID)"), ("error", error.localizedDescription)]
            )
            toast?.show(ExcerptToastRequest.duplicateFailed)
            return false
        }

        let relationByID = resolvedRelationsByID(for: validItems.map(\.id), database: database)
        let candidateCueIDs = validItems.compactMap { relationByID[$0.id]?.cueID }
        let existingDestinationCueIDs = (try? database.existingCueIDs(
            inListID: destinationListID,
            among: candidateCueIDs
        )) ?? []

        var plannedCueIDs = existingDestinationCueIDs
        var itemsToDuplicate: [Excerpt] = []
        var duplicatedCueIDs = Set<Int64>()
        for item in validItems {
            if let relation = relationByID[item.id] {
                guard plannedCueIDs.insert(relation.cueID).inserted else {
                    continue
                }
                itemsToDuplicate.append(item)
                duplicatedCueIDs.insert(relation.cueID)
            } else {
                itemsToDuplicate.append(item)
            }
        }
        guard !itemsToDuplicate.isEmpty else {
            toast?.show(
                ExcerptToastRequest.destinationAlreadyContainsCue(listName: destination.name)
            )
            return false
        }

        invalidateCachedResidentSnapshot(forListID: destinationListID)
        let duplicateCount = itemsToDuplicate.count
        let addedCueIDs: [Int64: Set<Int64>] = duplicatedCueIDs.isEmpty
            ? [:]
            : [destinationListID: duplicatedCueIDs]
        if !adjustListCueCounts(
            [destinationListID: duplicateCount],
            addedCueIDsByListID: addedCueIDs,
            editedListOrder: [destinationListID]
        ) {
            reloadListOverview()
        }
        toast?.show(ExcerptToastRequest.duplicateSucceeded(listName: destination.name))
        AppLogger.shared.info(
            .excerpt,
            "Excerpts duplicated to list",
            fields: [
                ("count", "\(duplicateCount)"),
                ("skipped", "\(validItems.count - duplicateCount)"),
                ("to_list_id", "\(destinationListID)"),
                ("to_list", destination.name)
            ]
        )

        let duplicateIDs = itemsToDuplicate.map(\.id)
        let destinationName = destination.name
        mutationTask?.cancel()
        mutationTask = Task { @MainActor [weak self] in
            defer { self?.mutationTask = nil }
            do {
                let recentSummaries = try await AppCoordinator.runCancellableDetached(priority: .userInitiated) {
                    let db = try ExcerptDatabase(path: databaseURL)
                    _ = try db.duplicateExcerpts(ids: duplicateIDs, toListID: destinationListID)
                    return try db.recentExcerptListSummaries()
                }
                guard let self, !self.needsReloadAfterIndexedContentMutation else { return }
                self.installRecentListSummaries(recentSummaries)
                self.syncOverviewListMetadata(from: recentSummaries)
            } catch ExcerptTransferError.destinationUnavailable {
                self?.toast?.show(ExcerptToastRequest.destinationUnavailable(listName: destinationName))
                self?.reloadListOverview()
            } catch ExcerptTransferError.destinationAlreadyContainsCue {
                self?.toast?.show(ExcerptToastRequest.destinationAlreadyContainsCue(listName: destinationName))
                self?.reloadListOverview()
            } catch {
                AppLogger.shared.error(
                    .database,
                    "Failed to duplicate Excerpts in background",
                    fields: [("count", "\(duplicateIDs.count)"), ("list_id", "\(destinationListID)"), ("error", error.localizedDescription)]
                )
                self?.toast?.show(ExcerptToastRequest.duplicateFailed)
                self?.reloadListOverview()
            }
        }
        return true
    }

    @discardableResult
    func removeExcerpt(_ item: Excerpt, reloadPresentation: Bool = true) -> Bool {
        removeExcerpts([item], reloadPresentation: reloadPresentation)
    }

    @discardableResult
    func removeExcerpts(_ items: [Excerpt], reloadPresentation: Bool = true) -> Bool {
        var seenIDs = Set<Int64>()
        let uniqueItems = items.filter { seenIDs.insert($0.id).inserted }
        guard !uniqueItems.isEmpty else {
            return false
        }
        guard let database, let databaseURL else {
            coordinator?.playback.playbackViewModel?.showExcerptFeedback(.unavailable)
            return false
        }

        _ = reloadPresentation
        let sourceListID = activeListID
        let validItems = uniqueItems.filter(\.isValid)
        let relationByID = resolvedRelationsByID(for: validItems.map(\.id), database: database)
        let removedCueIDSet = Set(validItems.compactMap { relationByID[$0.id]?.cueID })
        let cueCountDelta = -validItems.count

        removeExcerptsFromCurrentProjection(ids: Set(uniqueItems.map(\.id)))
        if let sourceListID {
            let removedCueIDs: [Int64: Set<Int64>] = removedCueIDSet.isEmpty
                ? [:]
                : [sourceListID: removedCueIDSet]
            _ = adjustListCueCounts(
                [sourceListID: cueCountDelta],
                removedCueIDsByListID: removedCueIDs,
                editedListOrder: [sourceListID]
            )
        } else if !needsReloadAfterIndexedContentMutation {
            reloadListOverview()
        }
        coordinator?.playback.playbackViewModel?.showExcerptFeedback(.removed)
        AppLogger.shared.info(
            .excerpt,
            uniqueItems.count == 1 ? "Excerpt removed from list" : "Excerpts removed from list",
            fields: [
                ("count", "\(uniqueItems.count)"),
                ("list_id", sourceListID.map { "\($0)" })
            ]
        )

        let itemIDs = uniqueItems.map(\.id)
        mutationTask?.cancel()
        mutationTask = Task { @MainActor [weak self] in
            defer { self?.mutationTask = nil }
            do {
                let (uniqueCueCount, recentSummaries) = try await AppCoordinator.runCancellableDetached(priority: .userInitiated) {
                    let database = try ExcerptDatabase(path: databaseURL)
                    _ = try database.removeExcerpts(ids: itemIDs)
                    return (try database.uniqueExcerptCueCount(), try database.recentExcerptListSummaries())
                }
                guard let self, !self.needsReloadAfterIndexedContentMutation else { return }
                if let sourceListID {
                    _ = self.adjustListCueCounts([sourceListID: 0], uniqueCueCount: uniqueCueCount)
                }
                self.installRecentListSummaries(recentSummaries)
                self.syncOverviewListMetadata(from: recentSummaries)
            } catch {
                AppLogger.shared.error(
                    .database,
                    "Failed to remove Excerpt in background",
                    fields: [("count", "\(itemIDs.count)"), ("error", error.localizedDescription)]
                )
                guard let self else { return }
                self.coordinator?.playback.playbackViewModel?.showExcerptFeedback(.unavailable)
                self.reloadListOverview()
                self.reloadTableRows()
            }
        }
        return true
    }

    private func resolvedRelationsByID(
        for excerptIDs: [Int64],
        database: ExcerptDatabase
    ) -> [Int64: ExcerptRelation] {
        guard !excerptIDs.isEmpty else { return [:] }
        var map = Dictionary(
            uniqueKeysWithValues: residentRelations.map { ($0.id, $0) }
        )
        let missingIDs = excerptIDs.filter { map[$0] == nil }
        if !missingIDs.isEmpty,
           let fetched = try? database.excerptRelations(ids: missingIDs) {
            for relation in fetched {
                map[relation.id] = relation
            }
        }
        return map
    }

    func recordRecentExcerptPlayback(listID: Int64, cueID: Int64) {
        guard let database, let databaseURL, !isExcerptListMissing(listID) else {
            return
        }
        if residentListID == listID,
           residentDataRevision != nil,
           !residentRelations.contains(where: {
               $0.cueID == cueID && residentExcerptsByID[$0.id]?.isValid == true
           }) {
            return
        }
        let playedAt = Date()
        guard let list = try? database.excerptList(id: listID),
              let resolvedExcerpt = try? database.excerpt(cueID: cueID, listID: listID),
              resolvedExcerpt.isValid
        else {
            return
        }
        try? database.recordRecentExcerptPlayback(
            listID: listID,
            cueID: cueID,
            playedAt: playedAt
        )
        let existingSummary = recentListSummaries.first(where: { $0.id == list.id })
            ?? listOverview.lists.first(where: { $0.id == list.id })
        let cueCount = existingSummary?.cueCount ?? 1
        let playedList = ExcerptList(
            id: list.id,
            name: list.name,
            description: list.description,
            coverPath: list.coverPath,
            createdAt: list.createdAt,
            editedAt: list.editedAt,
            recentCueID: cueID,
            recentSortOrder: "created_at_desc",
            recentPlayedAt: ISO8601DateFormatter().string(from: playedAt)
        )
        let resumePosition: Int = {
            if residentListID == list.id, residentDataRevision != nil {
                let playableCueIDs = residentRelations.compactMap { rel -> Int64? in
                    residentExcerptsByID[rel.id]?.isValid == true ? rel.cueID : nil
                }
                if let idx = playableCueIDs.firstIndex(of: cueID) {
                    return idx + 1
                }
            }
            if let relations = try? database.excerptRelations(listID: list.id),
               let idx = relations.firstIndex(where: { $0.cueID == cueID }) {
                return idx + 1
            }
            return existingSummary?.resumePosition ?? 1
        }()
        let newSummary = ExcerptListSummary(
            list: playedList,
            cueCount: cueCount,
            validCueIDs: existingSummary?.validCueIDs ?? [],
            resumeExcerpt: resolvedExcerpt,
            resumePosition: resumePosition
        )
        var updated = recentListSummaries.filter { $0.id != list.id }
        updated.insert(newSummary, at: 0)
        installRecentListSummaries(updated)
        syncOverviewListMetadata(from: updated)

        Task { @MainActor [weak self] in
            do {
                let summaries = try await AppCoordinator.runCancellableDetached(priority: .utility) {
                    try ExcerptDatabase(path: databaseURL, access: .readOnly)
                        .recentExcerptListSummaries()
                }
                guard let self, !self.needsReloadAfterIndexedContentMutation else { return }
                let filteredSummaries = summaries.filter { !self.isExcerptListMissing($0.id) }
                self.listOverviewTask?.cancel()
                self.installRecentListSummaries(filteredSummaries)
                self.syncOverviewListMetadata(from: filteredSummaries)
            } catch {
                AppLogger.shared.warn(
                    .database,
                    "Failed to record recent Excerpt playback",
                    fields: [
                        ("list_id", "\(listID)"),
                        ("cue_id", "\(cueID)"),
                        ("error", error.localizedDescription)
                    ]
                )
            }
        }
    }
}

