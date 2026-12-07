import AppKit
import Combine
import Foundation
import SwiftUI
import CueSeekerCore
import CueSeekerPlayback

/// Workflow coordinator. Holds references to the per-domain stores (settings,
/// indexing, workbenchLayout, excerpt, library, search, playback) and owns the
/// orchestration methods that span multiple domains. Per-domain @Published
/// state and derived display properties live on the respective stores;
/// AppCoordinator's own @Published surface is intentionally minimal
/// (`startupError` only) so views observing the stores get scoped invalidation.
@MainActor
final class AppCoordinator: ObservableObject {
    @Published var startupError: String?
    let settings: SettingsStore
    let indexing: IndexingStore
    let excerpt: ExcerptStore
    let library: LibraryStore
    let search: SearchStore
    let cueContent: CueContentStore
    let playback: PlaybackStore
    let toast = ToastCenter()
    let confirmation = ConfirmationCenter()
    var isBlockingConfirmationPresented: Bool {
        confirmation.session != nil || settings.confirmation.session != nil
    }
    let filterDialog = CueFacetFilterDialogCenter()
    let tasks: TaskQueueStore
    let interfaceLayers = InterfaceLayerRegistry()
    let workbenchAccessibility = WorkbenchAccessibilityCoordinator()
    var settingsCancellables: Set<AnyCancellable> = []
    private var interfaceLayerCancellables: Set<AnyCancellable> = []

    let databaseURL: URL
    var indexingDatabase: IndexingDatabase?
    let cueContentDatabase: CueContentDatabase?
    let taskRecordDatabase: TaskRecordDatabase?
    let workbenchLayout: WorkbenchLayoutState

    var hasPlaybackSelection: Bool {
        currentPlaybackVideoPath != nil
    }

    var isPlaybackPageVisible: Bool {
        hasPlaybackSelection && playback.isPlaybackSurfaceExpanded
    }

    var currentPlaybackVideoPath: String? {
        library.selectedLibraryVideo?.videoPath ?? search.selectedSearchResult?.videoPath ?? excerpt.selectedExcerpt?.videoPath
    }

    var currentPlaybackTitle: String {
        library.selectedLibraryVideo?.videoName
            ?? search.selectedSearchResult?.videoName
            ?? excerpt.selectedExcerpt?.videoName
            ?? L("playback.no_video_selected")
    }

    /// The player topbar shows the actual video filename (with extension) from
    /// the recorded media path without touching disk, so external renames or
    /// moves keep the recorded filename intact.
    func playbackTopbarFileName(
        forVideoPath videoPath: String,
        fallbackVideoName: String = ""
    ) -> String {
        let trimmedPath = videoPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let fileName = trimmedPath.isEmpty
            ? ""
            : URL.fromMediaPath(trimmedPath).lastPathComponent
                .trimmingCharacters(in: .whitespacesAndNewlines)
        return (!fileName.isEmpty && fileName != "/") ? fileName : fallbackVideoName
    }

    func resolvedPlaybackTopbarTitle(
        forVideoPath videoPath: String,
        fallbackVideoName: String = ""
    ) -> (displayTitle: String, baseName: String, preservedSuffix: String) {
        let displayTitle = playbackTopbarFileName(
            forVideoPath: videoPath,
            fallbackVideoName: fallbackVideoName
        )
        let subtitleNames = playback.recordedSubtitles(forVideoPath: videoPath)?
            .subtitles
            .map { LibraryRenamer.lastPathComponent(of: $0.subtitlePath) }
            ?? []
        let split = LibraryFileGroupNaming.splitVideoFileName(
            videoName: displayTitle,
            subtitleNames: subtitleNames
        )
        return (displayTitle, split.baseName, split.preservedSuffix)
    }

    func setPlaybackChromeSnapshot(
        displayTitle: String,
        displayTitleBaseName: String? = nil,
        displayTitlePreservedSuffix: String? = nil,
        canGoPrevious: Bool,
        canGoNext: Bool
    ) {
        let resolvedBaseName: String
        let resolvedPreservedSuffix: String
        if let displayTitleBaseName, let displayTitlePreservedSuffix {
            resolvedBaseName = displayTitleBaseName
            resolvedPreservedSuffix = displayTitlePreservedSuffix
        } else if displayTitle == playback.chromeSnapshot.displayTitle {
            resolvedBaseName = playback.chromeSnapshot.displayTitleBaseName
            resolvedPreservedSuffix = playback.chromeSnapshot.displayTitlePreservedSuffix
        } else {
            let split = LibraryFileGroupNaming.splitVideoFileName(
                videoName: displayTitle,
                subtitleNames: []
            )
            resolvedBaseName = split.baseName
            resolvedPreservedSuffix = split.preservedSuffix
        }
        let isCueQueue = isCueQueuePlaybackActive
        let cueQueueTotalCount = isCueQueue
            ? (playback.playlistSource?.boundary.totalCount ?? 0)
            : 0
        let cueQueueCurrentPosition: Int?
        if isCueQueue,
           !currentPlaybackItemLeftLibrary,
           let source = playback.playlistSource,
           let position = playback.playlistPosition,
           position.datasetID == source.boundary.datasetID,
           position.ordinal >= 0,
           position.ordinal < source.boundary.totalCount {
            cueQueueCurrentPosition = position.ordinal + 1
        } else {
            cueQueueCurrentPosition = nil
        }
        let cueQueueSource = isCueQueue ? playback.playlistSource?.cueQueueSource : nil
        playback.setChromeSnapshot(
            PlaybackChromeSnapshot(
                displayTitle: displayTitle,
                displayTitleBaseName: resolvedBaseName,
                displayTitlePreservedSuffix: resolvedPreservedSuffix,
                canGoPrevious: canGoPrevious,
                canGoNext: canGoNext,
                hasPlaybackSelection: currentPlaybackVideoPath != nil,
                isCueQueuePlayback: isCueQueue,
                isVideoPlaylist: isLibraryPlaybackActive,
                cueQueueCurrentPosition: cueQueueCurrentPosition,
                cueQueueTotalCount: cueQueueTotalCount,
                cueQueueSource: cueQueueSource
            )
        )
    }

    func refreshPlaybackChromeSnapshot(displayTitle: String) {
        setPlaybackChromeSnapshot(
            displayTitle: displayTitle,
            canGoPrevious: canGoPrevious,
            canGoNext: canGoNext
        )
    }

    func refreshPlaybackChromeSnapshotForVideo(
        videoPath: String,
        fallbackVideoName: String = ""
    ) {
        let title = resolvedPlaybackTopbarTitle(
            forVideoPath: videoPath,
            fallbackVideoName: fallbackVideoName
        )
        setPlaybackChromeSnapshot(
            displayTitle: title.displayTitle,
            displayTitleBaseName: title.baseName,
            displayTitlePreservedSuffix: title.preservedSuffix,
            canGoPrevious: canGoPrevious,
            canGoNext: canGoNext
        )
    }

    func clearPlaybackChromeSnapshot() {
        playback.clearChromeSnapshot()
    }

    var isCueQueuePlaybackActive: Bool {
        (activePlaybackSource == .search || activePlaybackSource == .excerpt)
            && library.selectedLibraryVideo == nil
            && (search.selectedSearchResult != nil || excerpt.selectedExcerpt != nil)
    }

    var isLibraryPlaybackActive: Bool {
        if case .library = activePlaybackSource {
            return true
        }

        return false
    }

    var isSearchPlaybackActive: Bool {
        activePlaybackSource == .search
    }

    var canOpenPreviousLibraryVideo: Bool {
        libraryAdjacentVideo(offset: -1) != nil
    }

    var canOpenNextLibraryVideo: Bool {
        libraryAdjacentVideo(offset: 1) != nil
    }

    var canOpenPreviousSearchResult: Bool {
        guard isSearchPlaybackActive,
              !isCueDeepLinkPlaybackSource,
              let selectedSearchResult = search.selectedSearchResult
        else {
            return false
        }

        if let context = activePlaybackSearchPlaylistContext {
            let ordinal = context.selectedOrdinal
            let totalCount = playback.playlistSource?.boundary.totalCount ?? 0
            return ordinal > 0 && ordinal < totalCount
        }

        if let searchNavigationSnapshot = search.searchNavigationSnapshot {
            return searchNavigationSnapshot.previous != nil
        }

        return selectedSearchResult.searchRank > 0
    }

    var canOpenNextSearchResult: Bool {
        guard isSearchPlaybackActive,
              !isCueDeepLinkPlaybackSource,
              let selectedSearchResult = search.selectedSearchResult
        else {
            return false
        }

        if let context = activePlaybackSearchPlaylistContext {
            let ordinal = context.selectedOrdinal
            let totalCount = playback.playlistSource?.boundary.totalCount ?? 0
            return ordinal + 1 < totalCount
        }

        if let searchNavigationSnapshot = search.searchNavigationSnapshot {
            return searchNavigationSnapshot.next != nil
        }

        let totalCount = max(search.searchResultTotalCount, search.loadedSearchResultCount)
        return selectedSearchResult.searchRank + 1 < totalCount
    }

    // MARK: - Unified Navigation

    var canGoPrevious: Bool {
        if currentPlaybackItemLeftLibrary {
            return hasAvailablePlaybackItem
        }
        switch activePlaybackSource {
        case .search:
            return canOpenPreviousSearchResult
        case .library:
            return canOpenPreviousLibraryVideo
        case .excerpt:
            return canOpenPreviousExcerpt
        case .none:
            return false
        }
    }

    func goPrevious(withinHoldFreeze: Bool = false) {
        if !withinHoldFreeze {
            playback.cancelHoldFreezeSession()
        }
        switch activePlaybackSource {
        case .search:
            openAdjacentSearchResult(.previous)
        case .library:
            openPreviousLibraryVideo()
        case .excerpt:
            openPreviousExcerpt()
        case .none:
            break
        }
    }

    var canGoNext: Bool {
        if currentPlaybackItemLeftLibrary {
            return hasAvailablePlaybackItem
        }
        switch activePlaybackSource {
        case .search:
            return canOpenNextSearchResult
        case .library:
            return canOpenNextLibraryVideo
        case .excerpt:
            return canOpenNextExcerpt
        case .none:
            return false
        }
    }

    func goNext(withinHoldFreeze: Bool = false) {
        if !withinHoldFreeze {
            playback.cancelHoldFreezeSession()
        }
        switch activePlaybackSource {
        case .search:
            openAdjacentSearchResult(.next)
        case .library:
            openNextLibraryVideo()
        case .excerpt:
            openNextExcerpt()
        case .none:
            break
        }
    }

    let userDefaults: UserDefaults
    var activePlaybackSource: ActivePlaybackSource = .none {
        didSet {
            if activePlaybackSource != .search {
                search.resetPlaybackPruning()
            }
        }
    }
    /// An Add Folder, Index or Remove Folder took the item playing out of the
    /// library. It plays on; previous, next and Auto Switch go to the first
    /// item the library still holds. Every open clears it.
    var currentPlaybackItemLeftLibrary = false
    /// A database change came while the Playback Overlay or the Command Panel
    /// was open, and the playlist keeps what they showed until both close.
    var playbackAwaitsLibraryReconcile = false
    var libraryPlaybackCompletedMilestoneVideoPath: String?
    var libraryPlaybackFinishMetadata: SubtitlePlaybackFinishMetadata?
    var pendingLibraryPlaybackHistoryPresentationVideoPaths: Set<String> = []
    var pendingURLSchemeCuePlaybackIntent: URLSchemeCuePlaybackIntent?
    var urlSchemeCueLookupTask: Task<Void, Never>?
    let libraryFolderRemovalExecutor: any LibraryFolderRemovalExecuting
    let remoteRouter: RemoteMediaRouter

    init(
        userDefaults: UserDefaults? = nil,
        databaseURL: URL? = nil,
        libraryFolderRemovalExecutor: any LibraryFolderRemovalExecuting = LibraryFolderRemovalExecutor(),
        webdavClient: WebDAVClient = .shared,
        smbClient: SMBClient = .shared,
        ftpClient: FTPClient = .shared,
        nfsClient: NFSClient = .shared
    ) {
        let userDefaults = userDefaults ?? ApplicationPersistence.sharedUserDefaults()
        self.userDefaults = userDefaults
        let resolvedDatabaseURL = databaseURL ?? Self.defaultDatabaseURL()
        let resolvedLibraryCoverDirectory = resolvedDatabaseURL
            .deletingLastPathComponent()
            .appendingPathComponent("Covers", isDirectory: true)
        self.databaseURL = resolvedDatabaseURL
        self.libraryFolderRemovalExecutor = libraryFolderRemovalExecutor
        self.remoteRouter = RemoteMediaRouter(
            webdavClient: webdavClient,
            smbClient: smbClient,
            ftpClient: ftpClient,
            nfsClient: nfsClient
        )

        let workbenchLayout = WorkbenchLayoutState(userDefaults: userDefaults)
        self.workbenchLayout = workbenchLayout
        settings = SettingsStore(userDefaults: userDefaults)
        let indexing = IndexingStore(userDefaults: userDefaults)
        self.indexing = indexing
        let cueContentStore = CueContentStore()
        cueContent = cueContentStore
        playback = PlaybackStore(
            userDefaults: userDefaults,
            databaseURL: resolvedDatabaseURL,
            interfaceLayers: interfaceLayers,
            toast: toast
        )

        var openedDatabase: IndexingDatabase?
        var openedSearchDatabase: SearchDatabase?
        var openedPlaybackSubtitleDatabase: PlaybackSubtitleDatabase?
        var openedCueContentDatabase: CueContentDatabase?
        var openedLibraryDatabase: LibraryDatabase?
        var openedIndexedContentDatabase: IndexedContentDatabase?
        var openedLibraryCoverDatabase: LibraryCoverDatabase?
        var openedExcerptDatabase: ExcerptDatabase?
        var openedTaskRecordDatabase: TaskRecordDatabase?
        var openedLibraryPlaybackHistoryDatabase: LibraryDatabase?
        var initialError: Error?
        do {
            try Self.prepareDatabaseDirectory(for: self.databaseURL)
            let bootstrapResult = try DatabaseBootstrap.prepare(at: self.databaseURL)
            if bootstrapResult.didCreateSchema {
                workbenchLayout.resetInitialRouteToFile()
            }
            let database = try IndexingDatabase(path: self.databaseURL)
            openedDatabase = database
            openedSearchDatabase = try SearchDatabase(path: self.databaseURL)
            openedPlaybackSubtitleDatabase = try PlaybackSubtitleDatabase(path: self.databaseURL)
            openedCueContentDatabase = try CueContentDatabase(path: self.databaseURL)
            openedLibraryDatabase = try LibraryDatabase(path: self.databaseURL)
            openedLibraryPlaybackHistoryDatabase = try? LibraryDatabase(path: self.databaseURL)
            openedIndexedContentDatabase = try IndexedContentDatabase(path: self.databaseURL)
            openedLibraryCoverDatabase = try LibraryCoverDatabase(path: self.databaseURL)
            openedExcerptDatabase = try ExcerptDatabase(path: self.databaseURL)
            openedTaskRecordDatabase = try TaskRecordDatabase(path: self.databaseURL)
            initialError = nil
        } catch {
            openedDatabase = nil
            openedSearchDatabase = nil
            openedPlaybackSubtitleDatabase = nil
            openedCueContentDatabase = nil
            openedLibraryDatabase = nil
            openedLibraryPlaybackHistoryDatabase = nil
            openedIndexedContentDatabase = nil
            openedLibraryCoverDatabase = nil
            openedExcerptDatabase = nil
            openedTaskRecordDatabase = nil
            initialError = error
        }
        if let openedExcerptDatabase {
            do {
                try ExcerptListCoverStorage.adoptPreRenameCovers(
                    coverDirectory: resolvedLibraryCoverDirectory,
                    database: openedExcerptDatabase
                )
            } catch {
                AppLogger.shared.warn(
                    .database,
                    "Failed to adopt pre-rename Excerpt list covers",
                    details: "error=\"\(error.localizedDescription)\""
                )
            }
        }

        self.indexingDatabase = openedDatabase
        search = SearchStore(
            databaseURL: resolvedDatabaseURL,
            database: openedSearchDatabase
        )
        search.updateSearchFacetFilter(settings.searchFacetFilter)
        search.updateSearchSortOrder(settings.searchSortOrder)
        _ = search.updateFolderScope(indexing.selectedFolders)
        self.cueContentDatabase = openedCueContentDatabase
        library = LibraryStore(
            userDefaults: userDefaults,
            libraryCoverDirectory: resolvedLibraryCoverDirectory,
            libraryDatabase: openedLibraryDatabase,
            indexedContentDatabase: openedIndexedContentDatabase,
            libraryCoverDatabase: openedLibraryCoverDatabase,
            libraryUserCoverService: openedLibraryCoverDatabase.map { database in
                LibraryUserCoverService(
                    database: database,
                    coverDirectory: resolvedLibraryCoverDirectory
                )
            },
            libraryPlaybackHistoryWriter: LibraryPlaybackHistoryWriter(
                database: openedLibraryPlaybackHistoryDatabase ?? openedLibraryDatabase
            )
        )
        excerpt = ExcerptStore(
            cueContentStore: cueContentStore,
            userDefaults: userDefaults,
            databaseURL: resolvedDatabaseURL,
            database: openedExcerptDatabase,
            coverStorage: ExcerptListCoverStorage(
                coverDirectory: resolvedLibraryCoverDirectory
            )
        )
        self.taskRecordDatabase = openedTaskRecordDatabase
        self.tasks = TaskQueueStore(database: openedTaskRecordDatabase)
        indexing.coordinator = self
        indexing.indexingDatabase = openedDatabase
        indexing.libraryDatabase = openedLibraryDatabase
        indexing.libraryCoverDatabase = openedLibraryCoverDatabase
        indexing.libraryCoverDirectory = resolvedLibraryCoverDirectory
        indexing.databaseURL = resolvedDatabaseURL
        indexing.remoteRouter = remoteRouter
        indexing.tasks = tasks
        indexing.toast = toast

        library.coordinator = self
        library.routeState = workbenchLayout.route
        library.toast = toast
        library.dialogs.coordinator = self
        library.dialogs.remoteRouter = remoteRouter

        settings.accessibility = workbenchAccessibility
        settings.onCategorySwitchCleanup = { [weak workbenchAccessibility] in
            workbenchAccessibility?.unfocusAllTextInputs(in: .settings)
        }
        workbenchAccessibility.onMainFocusChanged = { [weak self] focus in
            guard let self else { return }
            self.playback.chromeVisibility.setAccessibilityFocused(focus?.scope == .playerStage)
        }
        search.externalRetainedCueIDsProvider = { [weak self] in
            self?.externalRetainedCueIDsForSearchReclamation() ?? []
        }
        search.onLoadNextSearchPage = { [weak self] query, cursor in
            self?.startSearch(
                query: query,
                cursor: cursor,
                appending: true,
                debounce: false
            )
        }

        excerpt.coordinator = self
        excerpt.settings = settings
        excerpt.toast = toast

        playback.coordinator = self
        playback.libraryDatabase = openedLibraryDatabase
        playback.playbackSubtitleDatabase = openedPlaybackSubtitleDatabase
        playback.settings = settings
        playback.workbenchLayout = workbenchLayout
        playback.workbenchAccessibility = workbenchAccessibility
        tasks.configureAnkiExport(
            settings: settings,
            libraryDatabase: openedLibraryDatabase,
            cueContentDatabase: openedCueContentDatabase
        )
        tasks.runRename = { [weak indexing] request, onStage in
            try await IndexingStore.runRename(request, onStage: onStage, store: indexing)
        }
        configureLibraryTaskRunners()
        workbenchLayout.route.onHeldNoFolderSurfaceInvalidated = { [weak self] in
            self?.applyZeroFolderUnfreezeCleanupIfNeeded()
        }
        workbenchLayout.route.onRecentSectionChanged = { [weak self] in
            guard let self else { return }
            self.excerpt.refreshOnReappearanceIfNeeded()
            self.refreshRecentOnReappearanceIfNeeded()
        }

        if let initialError {
            let errorText = appErrorMessage(for: initialError)
            AppLogger.shared.error(
                .database,
                "Database initialization failed",
                details: "error=\"\(errorText)\""
            )
            startupError = errorText
            return
        }

        guard openedDatabase != nil else {
            return
        }

        let initialExcerptListID = try? openedExcerptDatabase?.firstExcerptListID()
        excerpt.setActiveListID(initialExcerptListID)
        if let initialExcerptListID {
            excerpt.updateTableFacetFilter(
                settings.excerptFacetFilter(forListID: initialExcerptListID)
            )
            excerpt.updateTableSortOrder(
                settings.excerptSortOrder(forListID: initialExcerptListID)
            )
        }
        excerpt.setRecentSaveListID(settings.recentExcerptSaveListID)
        if indexing.discardUnfinishedFolderAdditions(tasks.loadPersistedRecords()) {
            search.reloadEmptySearchFacetDistribution()
        }
        if indexing.lastUpdatedDate != nil,
           !indexing.hasPersistedLastUpdatedTaskID,
           let latestCompletedTaskID = tasks.lastCompletedFileStatusTaskID {
            indexing.recordLastUpdatedTaskID(latestCompletedTaskID)
        }
        setupSettingsObservers()
        setupInterfaceLayerObservers()
        AppLogger.shared.info(
            .app,
            "Workbench initialized",
            details: "folders=\(indexing.selectedFolders.count) panel=\(workbenchLayout.panelMode.rawValue)"
        )
    }

    /// The dialog layer registers itself from the dialogs it draws. What is
    /// left here is the one rule a store decides: a Confirmation is the one
    /// dialog that keeps the App open, and it is always the top one. The quit
    /// half of the rule is the App delegate's.
    private func setupInterfaceLayerObservers() {
        confirmation.$session
            .map { $0 == nil }
            .removeDuplicates()
            .sink { isClosable in
                AppWindowControls.setCloseEnabled(isClosable)
            }
            .store(in: &interfaceLayerCancellables)

        workbenchLayout.$isSidebarVisible
            .removeDuplicates()
            .sink { [weak self] isVisible in
                if !isVisible {
                    self?.workbenchAccessibility.clearWorkbenchSidebarFocusIfNeeded()
                }
            }
            .store(in: &interfaceLayerCancellables)

        Publishers.MergeMany([
            interfaceLayers.objectWillChange.eraseToAnyPublisher(),
            settings.interfaceLayers.objectWillChange.eraseToAnyPublisher(),
            workbenchLayout.objectWillChange.eraseToAnyPublisher(),
            workbenchLayout.route.objectWillChange.eraseToAnyPublisher(),
            settings.objectWillChange.eraseToAnyPublisher(),
            settings.playbackShortcuts.objectWillChange.eraseToAnyPublisher(),
            settings.confirmation.objectWillChange.eraseToAnyPublisher(),
            search.objectWillChange.eraseToAnyPublisher(),
            library.objectWillChange.eraseToAnyPublisher(),
            library.dialogs.objectWillChange.eraseToAnyPublisher(),
            excerpt.objectWillChange.eraseToAnyPublisher(),
            excerpt.listEditorDialog.objectWillChange.eraseToAnyPublisher(),
            indexing.objectWillChange.eraseToAnyPublisher(),
            tasks.objectWillChange.eraseToAnyPublisher(),
            playback.objectWillChange.eraseToAnyPublisher(),
            confirmation.objectWillChange.eraseToAnyPublisher(),
            filterDialog.objectWillChange.eraseToAnyPublisher()
        ])
        .sink { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.reconcileActiveAccessibilityFocusIfNeeded()
            }
        }
        .store(in: &interfaceLayerCancellables)
    }

    func setupSettingsObservers() {
        indexing.$selectedFolders
            .dropFirst()
            .sink { [weak self] folders in
                _ = self?.search.updateFolderScope(folders)
            }
            .store(in: &settingsCancellables)

        search.$emptySearchFacetDistribution
            .assign(to: &excerpt.$libraryFacetDistribution)

        // The remembered save target is answered from the store, and settings
        // keep whatever it currently is — both the list a save just went to and
        // the nil left behind when that list is deleted.
        excerpt.$recentSaveListID
            .removeDuplicates()
            .sink { [settings] listID in
                settings.setRecentExcerptSaveListID(listID)
            }
            .store(in: &settingsCancellables)

        // A playlist the Playback Overlay or the Command Panel kept showing
        // through a database change drops what left the library once both are
        // closed: on the next turn, after whatever closed them has opened its
        // item.
        playback.$subtitleFocusSession
            .map { $0 == nil }
            .combineLatest(playback.$commandPanelPresentation.map { $0 == nil })
            .filter { $0 && $1 }
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.reconcilePlaybackPlaylistIfAwaiting()
                }
            }
            .store(in: &settingsCancellables)

        playback.$playlistSource
            .map { source -> AnyPublisher<PlaybackPlaylistSourceBoundary?, Never> in
                guard let source else {
                    return Just(nil).eraseToAnyPublisher()
                }
                return source.$boundary
                    .map(Optional.some)
                    .eraseToAnyPublisher()
            }
            .switchToLatest()
            .sink { [weak self] boundary in
                self?.playbackPlaylistBoundaryDidChange(boundary)
            }
            .store(in: &settingsCancellables)

        settings.$playbackDecodeMode
            .dropFirst()
            .sink { [weak self] mode in
                AppLogger.shared.info(
                    .playback,
                    "Decode mode setting changed",
                    details: "mode=\(mode.rawValue)"
                )
                self?.playback.player?.decodeMode = mode
            }
            .store(in: &settingsCancellables)

        settings.$srtSubtitleStyle
            .sink { [weak self] style in
                self?.playback.player?.srtSubtitleStyle = style
                self?.playback.srtSubtitleStyle = style
            }
            .store(in: &settingsCancellables)

        settings.$autoPauseAfterCueFinishesEnabled
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] isEnabled in
                self?.playback.handleAutoPauseSettingChanged(isEnabled)
            }
            .store(in: &settingsCancellables)

        settings.$autoSwitchToNextCuesInPlaylistEnabled
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] isEnabled in
                self?.playback.handleAutoSwitchSettingChanged(isEnabled)
            }
            .store(in: &settingsCancellables)

    }

    nonisolated static func runCancellableDetached<T: Sendable>(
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


    func performUserInitiatedAppCommand(_ action: () -> Void) {
        workbenchLayout.clearSearchFocus()
        action()
    }

    /// A Sidebar item opens its section's first level. On its own section it
    /// does nothing, whichever level is open.
    func activateWorkbenchPanelMode(_ mode: WorkbenchPanelMode) {
        if workbenchLayout.panelMode == mode {
            return
        }

        navigateWorkbench(
            to: .firstLevel(of: mode),
            trigger: "sidebar_mode_\(mode.rawValue)"
        )
    }

    var currentWorkbenchDiagnosticLabel: String {
        workbenchLayout.currentRoute.diagnosticLabel(
            recentSection: workbenchLayout.selectedRecentSection,
            fileSection: workbenchLayout.selectedFileSection
        )
    }

    /// Shows a Workbench page as one step of the history.
    func navigateWorkbench(
        to route: WorkbenchRoute,
        trigger: String = "route_navigate"
    ) {
        let startedAt = DebugInteractionLatencyProbe.now()
        let previousRoute = workbenchLayout.currentRoute
        guard previousRoute != route else {
            return
        }
        let fromLabel = previousRoute.diagnosticLabel(
            recentSection: workbenchLayout.selectedRecentSection,
            fileSection: workbenchLayout.selectedFileSection
        )
        let toLabel = route.diagnosticLabel(
            recentSection: workbenchLayout.selectedRecentSection,
            fileSection: workbenchLayout.selectedFileSection
        )
        let staysWithinFileSurface = previousRoute.panelMode == .file && route.panelMode == .file
        if !staysWithinFileSurface {
            DebugInteractionLatencyProbe.beginNavigation(
                domain: "workbench",
                from: fromLabel,
                to: toLabel,
                trigger: trigger,
                startedAt: startedAt
            )
        }

        AppLogger.shared.debug(
            .app,
            "Workbench route changed",
            fields: logRouteFields(for: route)
        )
        workbenchLayout.navigate(to: route)
        prepareWorkbenchRoute(route)

        if staysWithinFileSurface {
            DebugInteractionLatencyProbe.completeImmediateNavigation(
                domain: "workbench",
                from: fromLabel,
                to: toLabel,
                trigger: trigger,
                startedAt: startedAt
            )
        } else {
            DebugInteractionLatencyProbe.markNavigationSyncPrepFinished(domain: "workbench")
        }
    }

    private func logRouteFields(for route: WorkbenchRoute, navigation: String? = nil) -> [(String, String?)] {
        var fields: [(String, String?)] = []
        if let navigation {
            fields.append(("navigation", navigation))
        }
        switch route {
        case .search:
            fields.append(("route", "search"))
        case .recent:
            fields.append(("route", "recent"))
        case .library:
            fields.append(("route", "library"))
        case .libraryFolder(let folderPath):
            fields.append(("route", "libraryFolder"))
            fields.append(("folder", URL.fromMediaPath(folderPath).lastPathComponent))
        case .file:
            fields.append(("route", "file"))
        case .fileFolder(let rootPath):
            fields.append(("route", "fileFolder"))
            fields.append(("root", URL.fromMediaPath(rootPath).lastPathComponent))
        case .fileFiles(let rootPath, let folderPath):
            fields.append(("route", "fileFiles"))
            fields.append(("root", URL.fromMediaPath(rootPath).lastPathComponent))
            fields.append(("folder", URL.fromMediaPath(folderPath).lastPathComponent))
        case .excerpt:
            fields.append(("route", "excerpt"))
        case .excerptList(let id):
            let listName = excerpt.listOverview.lists.first(where: { $0.id == id })?.list.name
            fields.append(("route", "excerptList"))
            fields.append(("list_id", "\(id)"))
            fields.append(("list", listName))
        }
        return fields
    }

    func goBackInWorkbench() {
        let startedAt = DebugInteractionLatencyProbe.now()
        guard workbenchLayout.route.canGoBack else {
            return
        }
        library.pendingLibraryEpisodeScrollTarget = nil
        library.pendingFileScrollTarget = nil
        let previousRoute = workbenchLayout.currentRoute
        let fromLabel = currentWorkbenchDiagnosticLabel

        workbenchLayout.goBack()
        let currentRoute = workbenchLayout.currentRoute
        let toLabel = currentWorkbenchDiagnosticLabel
        let staysWithinFileSurface = previousRoute.panelMode == .file && currentRoute.panelMode == .file
        if !staysWithinFileSurface {
            DebugInteractionLatencyProbe.beginNavigation(
                domain: "workbench",
                from: fromLabel,
                to: toLabel,
                trigger: "history_back",
                startedAt: startedAt
            )
        }
        AppLogger.shared.debug(
            .app,
            "Workbench route changed",
            fields: logRouteFields(for: currentRoute, navigation: "back")
        )
        prepareWorkbenchRoute(currentRoute)
        if staysWithinFileSurface {
            DebugInteractionLatencyProbe.completeImmediateNavigation(
                domain: "workbench",
                from: fromLabel,
                to: toLabel,
                trigger: "history_back",
                startedAt: startedAt
            )
        } else {
            DebugInteractionLatencyProbe.markNavigationSyncPrepFinished(domain: "workbench")
        }
    }

    func goForwardInWorkbench() {
        let startedAt = DebugInteractionLatencyProbe.now()
        guard workbenchLayout.route.canGoForward else {
            return
        }
        library.pendingLibraryEpisodeScrollTarget = nil
        library.pendingFileScrollTarget = nil
        let previousRoute = workbenchLayout.currentRoute
        let fromLabel = currentWorkbenchDiagnosticLabel

        workbenchLayout.goForward()
        let currentRoute = workbenchLayout.currentRoute
        let toLabel = currentWorkbenchDiagnosticLabel
        let staysWithinFileSurface = previousRoute.panelMode == .file && currentRoute.panelMode == .file
        if !staysWithinFileSurface {
            DebugInteractionLatencyProbe.beginNavigation(
                domain: "workbench",
                from: fromLabel,
                to: toLabel,
                trigger: "history_forward",
                startedAt: startedAt
            )
        }
        AppLogger.shared.debug(
            .app,
            "Workbench route changed",
            fields: logRouteFields(for: currentRoute, navigation: "forward")
        )
        prepareWorkbenchRoute(currentRoute)
        if staysWithinFileSurface {
            DebugInteractionLatencyProbe.completeImmediateNavigation(
                domain: "workbench",
                from: fromLabel,
                to: toLabel,
                trigger: "history_forward",
                startedAt: startedAt
            )
        } else {
            DebugInteractionLatencyProbe.markNavigationSyncPrepFinished(domain: "workbench")
        }
    }

    /// The data a page needs that its own view does not load: the Excerpt
    /// overview, and the list a Excerpt detail shows in its table.
    private func prepareWorkbenchRoute(_ route: WorkbenchRoute) {
        switch route {
        case .libraryFolder(let folderPath):
            library.pendingFileScrollTarget = nil
            if let pending = library.pendingLibraryEpisodeScrollTarget,
               !pending.matches(folderPath: folderPath) {
                library.pendingLibraryEpisodeScrollTarget = nil
            }
        case .fileFolder(let rootPath):
            library.pendingLibraryEpisodeScrollTarget = nil
            if let pending = library.pendingFileScrollTarget,
               !pending.matches(folderPath: rootPath) {
                library.pendingFileScrollTarget = nil
            }
        case .fileFiles(_, let folderPath):
            library.pendingLibraryEpisodeScrollTarget = nil
            if let pending = library.pendingFileScrollTarget,
               !pending.matches(folderPath: folderPath) {
                library.pendingFileScrollTarget = nil
            }
        default:
            library.pendingLibraryEpisodeScrollTarget = nil
            library.pendingFileScrollTarget = nil
        }

        switch route {
        case .excerpt:
            if excerpt.hasLoadedListOverview,
               excerpt.listOverview.lists.isEmpty,
               !excerpt.overviewSearchDraft.isEmpty {
                excerpt.overviewSearchDraft = ""
            }
            excerpt.refreshOnReappearanceIfNeeded()
            excerpt.loadListOverviewIfNeeded()
        case .excerptList(let id):
            guard workbenchLayout.route.isHeld(route)
                || !excerpt.isExcerptListMissing(id)
            else {
                return
            }
            let listTitle = excerpt.listOverview.lists.first(where: { $0.id == id })?.list.name
                ?? (try? excerpt.database?.excerptList(id: id))?.name
                ?? ""
            ExcerptOpenPerformanceTracker.beginOpen(listID: id, title: listTitle)
            excerpt.refreshOnReappearanceIfNeeded()
            excerpt.setActiveListID(id)
            excerpt.updateTableFacetFilter(
                settings.excerptFacetFilter(forListID: id)
            )
            excerpt.updateTableSortOrder(
                settings.excerptSortOrder(forListID: id)
            )
            excerpt.reloadTableRows()
        case .recent:
            excerpt.refreshOnReappearanceIfNeeded()
            refreshRecentOnReappearanceIfNeeded()
        case .library:
            library.refreshLibraryOnReappearanceIfNeeded()
        case .file, .fileFolder, .fileFiles:
            library.refreshFileOnReappearanceIfNeeded()
        case .search:
            refreshSearchOnReappearanceIfNeeded()
        case .libraryFolder:
            break
        }
    }

    var currentWindowDiagnosticSurfaceLabel: String {
        if playback.isPlaybackPageVisible || playback.playbackFullscreenManager.isFullscreen {
            if let page = playback.commandPanelPresentation?.page {
                return page.diagnosticLabel
            }
            if let focus = playback.subtitleFocusSession {
                return focus.selectedModule.map { focus.diagnosticLabel(for: $0) } ?? "playback_overlay"
            }
            return "playback_stage"
        }
        return currentWorkbenchDiagnosticLabel
    }

    func toggleWorkbenchSidebarVisibilityFromUser() {
        let window = interfaceLayers.window
        let windowSize = window?.frame.size
            ?? CGSize(width: AppShellLayout.defaultWindowWidth, height: AppShellLayout.minimumWindowHeight)
        let surface = currentWindowDiagnosticSurfaceLabel
        var transaction = Transaction()
        transaction.disablesAnimations = true
        let started = withTransaction(transaction) {
            workbenchLayout.beginDiscreteSidebarToggleTransition(
                windowSize: windowSize,
                duration: DiscreteSizeTransition.sidebarToggleDuration,
                nsWindow: window,
                onCompleted: { [weak self] in
                    let finalSize = self?.interfaceLayers.window?.frame.size ?? windowSize
                    DebugInteractionLatencyProbe.endSizeTransition(window: "main", endSize: finalSize)
                }
            )
        }
        guard started else {
            return
        }
        if workbenchLayout.isVideoSizeTransitionInProgress {
            DebugInteractionLatencyProbe.beginSizeTransition(
                window: "main",
                trigger: DiscreteSizeTransition.Kind.sidebarToggle.rawValue,
                surface: surface,
                startSize: windowSize
            )
        }
    }


    func clearSearchAndPlaybackState(under folder: URL) {
        library.removeLibraryPresentation(under: folder)
        library.removeCompleteLibraryPresentation(under: folder)
        // What plays keeps playing, also once its video has left the library.
    }

    /// Whether a video is no longer in the library: outside every root, or
    /// without an active subtitle match in the database. A video whose
    /// database row cannot be read counts as gone.
    func libraryHasLost(videoPath: String) -> Bool {
        guard indexing.selectedFolders.contains(where: { MediaFolderPathMatching.path(videoPath, isUnder: $0) }),
              let subtitles = try? library.libraryDatabase?.videoSubtitles(
                forVideoFile: URL.fromMediaPath(videoPath)
              )
        else {
            return true
        }
        return subtitles.subtitles.isEmpty
    }

    nonisolated static func defaultDatabaseURL(
        for configuration: AppBuildConfiguration = .current,
        baseApplicationSupportDirectoryURL: URL? = nil
    ) -> URL {
        if ApplicationInfo.isRunningInUnitTestProcess && baseApplicationSupportDirectoryURL == nil {
            return ApplicationInfo.unitTestApplicationSupportDirectoryURL
                .appendingPathComponent(UUID().uuidString, isDirectory: true)
                .appendingPathComponent("CueSeeker.sqlite")
        }
        return ApplicationInfo.applicationSupportDirectoryURL(
            for: configuration,
            baseApplicationSupportDirectoryURL: baseApplicationSupportDirectoryURL
        )
        .appendingPathComponent("CueSeeker.sqlite")
    }

    static func prepareDatabaseDirectory(for databaseURL: URL) throws {
        try FileManager.default.createDirectory(
            at: databaseURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
    }

    // MARK: - No-Folder Onboarding & File Empty State

    func goToFileFromNoFolderOnboarding() {
        navigateWorkbench(to: .file, trigger: "no_folder_go_to_file")
        reconcileWorkbenchAccessibilityFocus()
    }

    func openFileFromPlaybackCommandPanel() {
        _ = playback.dismissCommandPanel()
        workbenchLayout.clearSearchFocus()
        stopPlayback()
        navigateWorkbench(to: .file, trigger: "command_panel_go_to_file")
        playback.reconcileAccessibilityFocus()
        reconcileWorkbenchAccessibilityFocus()
    }

    var currentNoFolderHoldSurface: WorkbenchNoFolderHoldSurface? {
        switch workbenchLayout.currentRoute {
        case .search:
            return .search
        case .recent:
            return .recent(workbenchLayout.selectedRecentSection)
        case .library:
            return .libraryRoot
        case .excerpt:
            return .excerptOverview
        case .libraryFolder, .file, .fileFolder, .fileFiles, .excerptList:
            return nil
        }
    }

    func holdActiveNoFolderWorkbenchSurfaceBeforeLastFolderRemoval() {
        guard !isPlaybackPageVisible else {
            workbenchLayout.route.clearHeldNoFolderSurface()
            return
        }
        workbenchLayout.route.holdNoFolderSurface(currentNoFolderHoldSurface)
    }

    func unfreezeNoFolderWorkbenchSurfaceIfNeeded(
        for triggerSurface: WorkbenchNoFolderHoldSurface? = nil
    ) {
        guard let held = workbenchLayout.route.heldNoFolderSurface else {
            return
        }
        if let triggerSurface, held != triggerSurface {
            return
        }
        workbenchLayout.route.clearHeldNoFolderSurface()
        applyZeroFolderUnfreezeCleanupIfNeeded()
    }

    func applyZeroFolderUnfreezeCleanupIfNeeded() {
        guard indexing.selectedFolders.isEmpty else {
            return
        }
        _ = search.clearResults()
        search.setSearchFacetSnapshot(nil)
        search.reclaimUnusedCueContent()
        _ = search.consumePendingReappearanceRefresh()
        library.overviewSearchDraft = ""
        if excerpt.listOverview.lists.isEmpty, !excerpt.overviewSearchDraft.isEmpty {
            excerpt.overviewSearchDraft = ""
        }
        library.libraryNeedsReloadAfterIndexedMutation = false
        library.refreshCompleteLibrary(force: true)
        library.recentNeedsReloadAfterIndexedMutation = false
        library.refreshTestRecentWatching()
        library.refreshRecentWatching(force: true)
        excerpt.reloadListOverview()
        reconcileWorkbenchAccessibilityFocus()
    }

    /// Synchronizes cross-module paths after an in-place rename without
    /// rebuilding the full library search index.
    func applyCompletedRename(_ plan: LibraryRenamePlan) {
        playback.invalidateCachedVideoPlaybackMetadata()
        if case .folder = plan.request, let step = plan.steps.first {
            indexing.replaceFolderPathPrefix(step.oldPath, with: step.newPath)
            _ = search.updateFolderScope(indexing.selectedFolders)
        }
        workbenchLayout.rewriteFolderPaths(plan.steps)

        settings.rewriteFacetFilterFolderPaths(plan.steps)
        if let excerptCueID = excerpt.selectedPlaybackCueID,
           let updated = try? cueContentDatabase?.cueContents(forCueIDs: [excerptCueID]),
           !updated.isEmpty {
            cueContent.install(updated)
        }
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
        library.reloadPresentationsAfterRename(under: indexing.selectedFolders)
        let rewriteVideo: (LibraryVideo) -> LibraryVideo = { video in
            let videoPath = LibraryRenamer.rewrittenPath(video.videoPath, steps: plan.steps)
            let subtitlePath = LibraryRenamer.rewrittenPath(video.subtitlePath, steps: plan.steps)
            guard videoPath != video.videoPath || subtitlePath != video.subtitlePath else { return video }
            return LibraryVideo(
                videoFileID: video.videoFileID,
                subtitleFileID: video.subtitleFileID,
                videoPath: videoPath,
                videoName: self.playbackTopbarFileName(forVideoPath: videoPath, fallbackVideoName: video.videoName),
                duration: video.duration,
                subtitlePath: subtitlePath,
                subtitleFormat: video.subtitleFormat
            )
        }
        if let selectedVideo = library.selectedLibraryVideo {
            library.selectedLibraryVideo = rewriteVideo(selectedVideo)
        }
        if !library.libraryPlaybackNavigationVideos.isEmpty {
            library.libraryPlaybackNavigationVideos = library.libraryPlaybackNavigationVideos.map(rewriteVideo)
        }
        if case .library(let videoPath) = activePlaybackSource {
            let rewritten = LibraryRenamer.rewrittenPath(videoPath, steps: plan.steps)
            if rewritten != videoPath { activePlaybackSource = .library(videoPath: rewritten) }
        }
        if let subtitle = playback.playbackSubtitle {
            let rewritten = LibraryRenamer.rewrittenPath(subtitle.subtitlePath, steps: plan.steps)
            if rewritten != subtitle.subtitlePath {
                playback.playbackSubtitle = VideoSubtitle(
                    subtitleFileID: subtitle.subtitleFileID,
                    subtitlePath: rewritten,
                    format: subtitle.format
                )
            }
        }
        if let videoPath = currentPlaybackVideoPath {
            refreshPlaybackChromeSnapshotForVideo(
                videoPath: videoPath,
                fallbackVideoName: currentPlaybackTitle
            )
        }
    }
}
