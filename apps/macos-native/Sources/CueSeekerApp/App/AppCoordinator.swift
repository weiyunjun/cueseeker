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
    static let playbackVolumeKey = "playbackVolume"
    static let playbackLastNonzeroVolumeKey = "playbackLastNonzeroVolume"
    static let playbackSpeedKey = "playbackSpeed"
    static let playbackSubtitlesVisibleKey = "playbackSubtitlesVisible"
    static let assSubtitlePreparationCueLimit = 8
    static let searchNavigationPanelRadius = 120
    nonisolated static let playbackSubtitleWindowRadius = 80
    static let databaseCompactionMinimumReclaimableBytes: Int64 = 100 * 1024 * 1024
    static let databaseCompactionMinimumFreelistRatio = 0.25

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
    let settingsInterfaceLayers = InterfaceLayerRegistry()
    let workbenchAccessibility = WorkbenchAccessibilityCoordinator()
    var settingsCancellables: Set<AnyCancellable> = []
    private var interfaceLayerCancellables: Set<AnyCancellable> = []
    var activeDialogSessionCancellable: AnyCancellable?
    var activeDialogSessionObjectID: ObjectIdentifier?

    let databaseURL: URL
    let playbackSubtitleFocusDatabaseReader: PlaybackSubtitleFocusDatabaseReader
    let playbackSubtitleRenderCacheReader: PlaybackSubtitleRenderCacheReader
    var indexingDatabase: IndexingDatabase?
    let playbackSubtitleDatabase: PlaybackSubtitleDatabase?
    let cueContentDatabase: CueContentDatabase?
    let taskRecordDatabase: TaskRecordDatabase?
    let workbenchLayout: WorkbenchLayoutState
    let playbackFullscreenManager = PlaybackFullscreenManager()
    var playbackPlayer: PlaybackPlayer? {
        player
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

    static func makeExcerptFileGroups(
        from excerpts: [Excerpt],
        collapsedGroupPaths: Set<String>
    ) -> [ExcerptFileGroup] {
        let excerptsByPath = Dictionary(grouping: excerpts, by: \.subtitlePath)
        // Every excerpt of one subtitle carries its video's Display Title.
        let displayTitlesByPath = excerptsByPath.compactMapValues { $0.first?.displayTitle }

        return excerptsByPath.keys.sorted { lhs, rhs in
            let lhsDisplayTitle = displayTitlesByPath[lhs] ?? URL.fromMediaPath(lhs).lastPathComponent
            let rhsDisplayTitle = displayTitlesByPath[rhs] ?? URL.fromMediaPath(rhs).lastPathComponent
            let displayTitleComparison = SubtitleDisplayTitleResolver.compareDisplayTitles(lhsDisplayTitle, rhsDisplayTitle)
            if displayTitleComparison != .orderedSame {
                return displayTitleComparison == .orderedAscending
            }

            return lhs.localizedStandardCompare(rhs) == .orderedAscending
        }
        .map { path in
            ExcerptFileGroup(
                subtitlePath: path,
                subtitleDisplayTitle: displayTitlesByPath[path] ?? URL.fromMediaPath(path).lastPathComponent,
                excerpts: (excerptsByPath[path] ?? []).sorted(by: Self.excerptSort),
                isCollapsed: collapsedGroupPaths.contains(path)
            )
        }
    }

    var hasLibraryFolderGroups: Bool {
        !library.libraryFolderGroups.isEmpty
    }

    var hasPlaybackSelection: Bool {
        currentPlaybackVideoPath != nil
    }

    var isPlaybackPageVisible: Bool {
        hasPlaybackSelection && playback.isPlaybackSurfaceExpanded
    }

    var currentPlaybackVideoPath: String? {
        library.selectedLibraryVideo?.videoPath ?? search.selectedSearchResult?.videoPath ?? excerpt.selectedExcerpt?.videoPath
    }

    var currentPlaybackSubtitlePath: String? {
        playbackSubtitle?.subtitlePath
            ?? library.selectedLibraryVideo?.subtitlePath
            ?? search.selectedSearchResult?.subtitlePath
            ?? excerpt.selectedExcerpt?.subtitlePath
    }

    var currentPlaybackSubtitleFileID: Int64? {
        playbackSubtitle?.subtitleFileID
            ?? library.selectedLibraryVideo?.subtitleFileID
            ?? search.selectedSearchResult?.subtitleFileID
            ?? excerpt.selectedExcerpt?.subtitleFileID
    }

    var currentPlaybackSubtitleFormat: SubtitleFormat? {
        playbackSubtitle?.format
            ?? library.selectedLibraryVideo?.subtitleFormat
            ?? search.selectedSearchResult?.subtitleFormat
            ?? excerpt.selectedExcerpt?.subtitleFormat
    }

    var currentPlaybackTitle: String {
        library.selectedLibraryVideo?.videoName
            ?? search.selectedSearchResult?.videoName
            ?? excerpt.selectedExcerpt?.videoName
            ?? L("playback.no_video_selected")
    }

    /// The player's title is the video's Display Title as the database holds
    /// it. Nothing here looks at the disk, so a video or subtitle renamed or
    /// moved outside the App keeps its title. See
    /// `docs/human/requirements/20260921-Bug-Missing Files Treated As Missing
    /// Database Records.md`.
    func playbackDisplayTitle(
        forVideoPath videoPath: String,
        videoName: String,
        knownDisplayTitles: [String?]
    ) -> String {
        let storedDisplayTitle = resolvedStoredPlaybackDisplayTitle(
            forVideoPath: videoPath
        )
        return ([storedDisplayTitle] + knownDisplayTitles)
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
            ?? videoName
    }

    func playbackDisplayTitle(
        for selectedLibraryVideo: LibraryVideo,
        providedDisplayTitle: String? = nil
    ) -> String {
        playbackDisplayTitle(
            forVideoPath: selectedLibraryVideo.videoPath,
            videoName: selectedLibraryVideo.videoName,
            knownDisplayTitles: [providedDisplayTitle]
        )
    }

    func playbackDisplayTitle(
        for selectedSearchResult: SubtitleSearchResult,
        providedDisplayTitle: String? = nil
    ) -> String {
        playbackDisplayTitle(
            forVideoPath: selectedSearchResult.videoPath,
            videoName: selectedSearchResult.videoName,
            knownDisplayTitles: [providedDisplayTitle, selectedSearchResult.displayTitle]
        )
    }

    func playbackDisplayTitle(
        for selectedExcerpt: Excerpt,
        providedDisplayTitle: String? = nil
    ) -> String {
        playbackDisplayTitle(
            forVideoPath: selectedExcerpt.videoPath,
            videoName: selectedExcerpt.videoName,
            knownDisplayTitles: [providedDisplayTitle, selectedExcerpt.displayTitle]
        )
    }

    func setPlaybackChromeSnapshot(
        displayTitle: String,
        canGoPrevious: Bool,
        canGoNext: Bool
    ) {
        playback.setChromeSnapshot(
            PlaybackChromeSnapshot(
                displayTitle: displayTitle,
                canGoPrevious: canGoPrevious,
                canGoNext: canGoNext,
                hasPlaybackSelection: currentPlaybackVideoPath != nil,
                isCueQueuePlayback: isCueQueuePlaybackActive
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

    func goPrevious() {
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

    func goNext() {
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

    var isPlaybackFullscreenToggleDisabled: Bool {
        currentPlaybackVideoPath == nil
            || workbenchLayout.isVideoSizeTransitionInProgress
            || playbackFullscreenManager.isTransitioning
    }

    var isDatabaseCompactionRecommended: Bool {
        guard let stats = indexing.databaseStorageStats else {
            return false
        }

        return stats.freelistBytes >= Self.databaseCompactionMinimumReclaimableBytes
            && stats.freelistRatio >= Self.databaseCompactionMinimumFreelistRatio
    }

    var canCompactDatabase: Bool {
        indexingDatabase != nil
            && !tasks.hasLibraryTask
            && !indexing.folderRemovalStatus.isRemoving
            && !indexing.databaseMaintenanceStatus.isCompacting
            && !search.isSearching
            && library.libraryStatus != .loading
            && library.recentWatchingStatus != .loading
            && library.testRecentWatchingStatus != .loading
            && library.completeLibraryStatus != .loading
    }

    let userDefaults: UserDefaults
    var player: PlaybackPlayer?
    var startupDatabaseTask: Task<Void, Never>?
    var heldWorkbenchRoute: WorkbenchRoute?
    var playbackSubtitleFocusInitialLoadTask: Task<Void, Never>?
    var playbackSubtitleFocusCompleteLoadTask: Task<Void, Never>?
    var playbackSubtitleFocusActionTask: Task<Void, Never>?
    var playbackSubtitleFocusActionGeneration = 0
    var databaseStorageStatsTask: Task<Void, Never>?
    var databaseCompactionTask: Task<Void, Never>?
    var videoSizeTransitionTask: Task<Void, Never>?
    var windowFrameBeforeUserZoom: NSRect?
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
    /// The subtitle playing when it is not the one the opened item names: the
    /// video's default subtitle after a Library open, or the subtitle picked
    /// in the More menu. Every open sets or clears it; Repeat leaves it.
    var playbackSubtitle: VideoSubtitle?
    var currentCueAutoStopReached = false
    var cuePlaybackGeneration = 0
    var activeCueAutoPauseBoundary: PlaybackAutoStopBoundary?
    var cueAutoPauseArmed = false
    var activePlaylistCueSettings: PlaylistCueEffectiveSettings?
    var activePlaylistCuePosition: PlaybackPlaylistPosition?
    var libraryPlaybackCompletedMilestoneVideoPath: String?
    var libraryPlaybackFinishMetadata: SubtitlePlaybackFinishMetadata?
    var pendingLibraryPlaybackHistoryPresentationVideoPaths: Set<String> = []
    var autoSwitchCueSequenceTask: Task<Void, Never>?
    var autoSwitchCueSequenceGeneration = 0
    struct CachedVideoPlaybackMetadata {
        var codec: String?
        var defaultAudioTrackIndex: Int
        var expectedVideoSize: CGSize?
        var hasLoadedCodecAndAudioTrack = false
        var storedDisplayTitle: String?
        var hasLoadedStoredDisplayTitle = false
    }

    struct PrecheckedPlaybackMediaAvailability: Sendable {
        var videoMediaPath: String?
        var videoExists: Bool?
        var subtitleMediaPath: String?
        var isSubtitleReadable: Bool?

        func videoExistence(forMediaPath mediaPath: String) -> Bool? {
            guard videoMediaPath == mediaPath else {
                return nil
            }
            return videoExists
        }

        func subtitleReadability(forMediaPath mediaPath: String) -> Bool? {
            guard subtitleMediaPath == mediaPath else {
                return nil
            }
            return isSubtitleReadable
        }
    }

    var playbackOpenTask: Task<Void, Never>?
    var playbackOpenGeneration: UInt = 0
    var precheckedPlaybackMediaAvailability: PrecheckedPlaybackMediaAvailability?
    var cachedVideoPlaybackMetadataByMediaPath: [String: CachedVideoPlaybackMetadata] = [:]
    var cachedVideoPlaybackMetadataRevision: UInt64 = 0
    var pendingURLSchemeDirectPlayIntent: URLSchemeDirectPlayIntent?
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
        playbackSubtitleFocusDatabaseReader = PlaybackSubtitleFocusDatabaseReader(
            databaseURL: resolvedDatabaseURL
        )
        playbackSubtitleRenderCacheReader = PlaybackSubtitleRenderCacheReader(
            databaseURL: resolvedDatabaseURL
        )

        userDefaults.register(defaults: [
            "workbenchSidebarVisible": true,
            Self.playbackVolumeKey: 100.0,
            Self.playbackLastNonzeroVolumeKey: 100.0,
            Self.playbackSpeedKey: 1.0,
            Self.playbackSubtitlesVisibleKey: true
        ])
        let workbenchLayout = WorkbenchLayoutState(userDefaults: userDefaults)
        self.workbenchLayout = workbenchLayout
        settings = SettingsStore(userDefaults: userDefaults)
        let indexing = IndexingStore(userDefaults: userDefaults)
        self.indexing = indexing
        let cueContentStore = CueContentStore()
        cueContent = cueContentStore
        playback = PlaybackStore(
            userDefaults: userDefaults,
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
        self.playbackSubtitleDatabase = openedPlaybackSubtitleDatabase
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
        library.selectedFoldersProvider = { [indexing] in
            indexing.selectedFolders
        }
        library.panelModeProvider = { [workbenchLayout] in
            workbenchLayout.panelMode
        }
        library.heldWorkbenchRouteProvider = { [weak self] in
            self?.heldWorkbenchRoute
        }
        library.isIndexingBusyProvider = { [indexing] in
            indexing.indexingStatus.isIndexing
                || indexing.folderRemovalStatus.isRemoving
                || indexing.databaseMaintenanceStatus.isCompacting
        }
        library.onWatchStateChanged = { [weak self] in
            guard let self else { return }
            self.excerpt.refreshForLibraryWatchStateChange(
                settings: self.settings,
                normalizeFacetFilter: self.search.normalizedFacetFilter,
                onProjectionApplied: { [weak self] in
                    self?.refreshExcerptPlaybackPlaylistSource()
                }
            )
        }
        library.onWillPresentFileDetailDialog = { [weak self] in
            self?.interfaceLayers.setOpen(.dialog, true)
        }
        library.onDidUpdateFileDetailDialog = { [weak self] isOpen in
            guard let self else { return }
            if isOpen {
                self.reconcileWorkbenchAccessibilityFocus()
                self.reconcileDialogAccessibilityFocus()
            } else {
                self.reconcileDialogAccessibilityFocus()
                self.reconcileWorkbenchAccessibilityFocus()
            }
        }
        settings.onCategorySwitchCleanup = { [weak workbenchAccessibility] in
            workbenchAccessibility?.unfocusAllTextInputs(in: .settings)
        }
        workbenchAccessibility.onMainFocusChanged = { [weak self] focus in
            guard let self else { return }
            let isPlayerStageFocused: Bool
            if case .playback(.playerStage, _) = focus {
                isPlayerStageFocused = true
            } else {
                isPlayerStageFocused = false
            }
            self.playback.chromeVisibility.setAccessibilityFocused(isPlayerStageFocused)
            if case .dialog = focus {
                self.updateActiveDialogSessionSubscriptionIfNeeded()
            } else {
                self.activeDialogSessionObjectID = nil
                self.activeDialogSessionCancellable = nil
            }
        }
        search.externalRetainedCueIDsProvider = { [weak self] in
            self?.externalRetainedCueIDsForSearchReclamation() ?? []
        }
        playback.onPlaylistSourceDidChange = { [weak self] in
            self?.search.reclaimUnusedCueContent()
        }
        configureAnkiExportRunner()
        configureRenameRunner()
        configureLibraryTaskRunners()
        workbenchLayout.route.onHeldNoFolderSurfaceInvalidated = { [weak self] in
            self?.applyZeroFolderUnfreezeCleanupIfNeeded()
        }
        workbenchLayout.route.onRecentSectionChanged = { [weak self] in
            guard let self else { return }
            self.refreshExcerptOnReappearanceIfNeeded()
            self.refreshRecentOnReappearanceIfNeeded()
        }

        if let initialError {
            let errorText = Self.errorMessage(for: initialError)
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
        discardUnfinishedFolderAdditions(tasks.loadPersistedRecords())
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

        Publishers.MergeMany([
            interfaceLayers.objectWillChange.eraseToAnyPublisher(),
            settingsInterfaceLayers.objectWillChange.eraseToAnyPublisher(),
            workbenchLayout.objectWillChange.eraseToAnyPublisher(),
            workbenchLayout.route.objectWillChange.eraseToAnyPublisher(),
            settings.objectWillChange.eraseToAnyPublisher(),
            settings.playbackShortcuts.objectWillChange.eraseToAnyPublisher(),
            settings.confirmation.objectWillChange.eraseToAnyPublisher(),
            search.objectWillChange.eraseToAnyPublisher(),
            library.objectWillChange.eraseToAnyPublisher(),
            library.fileDetailDialog.objectWillChange.eraseToAnyPublisher(),
            library.remoteFolderDialog.objectWillChange.eraseToAnyPublisher(),
            excerpt.objectWillChange.eraseToAnyPublisher(),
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
                guard let self else { return }
                _ = search.updateFolderScope(folders)
            }
            .store(in: &settingsCancellables)

        // The remembered save target is answered from the store, and settings
        // keep whatever it currently is — both the list a save just went to and
        // the nil left behind when that list is deleted.
        excerpt.$recentSaveListID
            .removeDuplicates()
            .sink { [settings] listID in
                settings.setRecentExcerptSaveListID(listID)
            }
            .store(in: &settingsCancellables)

        playback.$playlistSource
            .dropFirst()
            .sink { [weak self] source in
                guard let self else {
                    return
                }
                guard let source,
                      case .excerpt = source.origin
                else {
                    self.excerpt.playbackNavigationScopeIDs = nil
                    self.excerpt.playbackNavigationSnapshot = nil
                    return
                }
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
                self?.player?.decodeMode = mode
            }
            .store(in: &settingsCancellables)

        settings.$srtSubtitleStyle
            .sink { [weak self] style in
                self?.player?.srtSubtitleStyle = style
                self?.playback.srtSubtitleStyle = style
            }
            .store(in: &settingsCancellables)

        settings.$hdrScreenshotEnabled
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] enabled in
                PlaybackPlayer.setHDRScreenshotEnabled(enabled)
                self?.playback.playbackViewModel?.invalidateTimelineThumbnailCache()
                self?.playback.subtitleFocusSession?.refreshCollagePreview()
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

    func beginTitlebarZoomTransitionFromUser(window: NSWindow) -> Bool {
        let targetFrame: NSRect
        if window.isZoomed, let windowFrameBeforeUserZoom {
            targetFrame = windowFrameBeforeUserZoom
            self.windowFrameBeforeUserZoom = nil
        } else {
            windowFrameBeforeUserZoom = window.frame
            targetFrame = window.screen?.visibleFrame ?? window.frame
        }

        return beginVideoSizeTransition(duration: Self.animationResizeDuration(
            for: window,
            targetFrame: targetFrame
        ))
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
        if let held = heldWorkbenchRoute, held != route {
            heldWorkbenchRoute = nil
        }
        switch route {
        case .excerpt:
            if excerpt.hasLoadedListOverview,
               excerpt.listOverview.lists.isEmpty,
               !excerpt.overviewSearchDraft.isEmpty {
                excerpt.overviewSearchDraft = ""
            }
            refreshExcerptOnReappearanceIfNeeded()
            excerpt.loadListOverviewIfNeeded()
        case .excerptList(let id):
            guard !isWorkbenchRouteUnknown(route) else {
                return
            }
            let listTitle = excerpt.listOverview.lists.first(where: { $0.id == id })?.list.name
                ?? (try? excerpt.database?.excerptList(id: id))?.name
                ?? ""
            ExcerptOpenPerformanceTracker.beginOpen(listID: id, title: listTitle)
            refreshExcerptOnReappearanceIfNeeded()
            excerpt.setActiveListID(id)
            excerpt.updateTableFacetFilter(
                settings.excerptFacetFilter(forListID: id)
            )
            excerpt.updateTableSortOrder(
                settings.excerptSortOrder(forListID: id)
            )
            reloadExcerptTableRows()
        case .recent:
            refreshExcerptOnReappearanceIfNeeded()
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

    /// Whether the page a history entry points to is gone: a Excerpt list that
    /// was deleted, or a Library folder that is no longer indexed. Unknown is
    /// never claimed before the store that would know has loaded.
    func isWorkbenchRouteUnknown(_ route: WorkbenchRoute) -> Bool {
        if route == heldWorkbenchRoute {
            return false
        }
        switch route {
        case .libraryFolder(let folderPath):
            guard library.completeLibraryStatus == .completed
                || (library.completeLibraryRevision > 0 && indexing.selectedFolders.isEmpty)
            else {
                return false
            }
            if !indexing.selectedFolders.contains(where: { Self.path(folderPath, isUnder: $0) }) {
                return true
            }
            return !library.completeLibraryFolderSummaries.contains {
                $0.folderPath == folderPath
            }
        case .excerptList(let id):
            return excerpt.hasLoadedListOverview
                && !excerpt.listOverview.lists.contains { $0.id == id }
        case .fileFolder(let rootPath):
            return !indexing.selectedFolders.contains { $0.mediaPath == rootPath }
        case .fileFiles(let rootPath, _):
            return !indexing.selectedFolders.contains { $0.mediaPath == rootPath }
        case .search, .recent, .library, .file, .excerpt:
            return false
        }
    }

    func toggleWorkbenchSidebarVisibilityFromUser() {
        withAnimation(.easeInOut(duration: AppShellLayout.sidePanelAnimationDuration)) {
            workbenchLayout.toggleSidebarVisibility()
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
        guard indexing.selectedFolders.contains(where: { Self.path(videoPath, isUnder: $0) }),
              let subtitles = try? library.libraryDatabase?.videoSubtitles(
                forVideoFile: URL.fromMediaPath(videoPath)
              )
        else {
            return true
        }
        return subtitles.subtitles.isEmpty
    }

    static func path(_ path: String, isUnder folder: URL) -> Bool {
        MediaFolderPathMatching.path(path, isUnder: folder)
    }

    static func pathMatchesPrefixes(_ path: String, prefixes: [String]) -> Bool {
        MediaFolderPathMatching.pathMatchesPrefixes(path, prefixes: prefixes)
    }

    static func folderPathPrefixes(for folder: URL) -> [String] {
        MediaFolderPathMatching.folderPathPrefixes(for: folder)
    }

    static func normalizedFolderPath(_ path: String) -> String {
        MediaFolderPathMatching.normalizedFolderPath(path)
    }

    static func excerptSort(_ lhs: Excerpt, _ rhs: Excerpt) -> Bool {
        if lhs.createdAt != rhs.createdAt {
            return lhs.createdAt > rhs.createdAt
        }

        return lhs.id > rhs.id
    }

    nonisolated func aggregate(
        _ result: SubtitleIndexingResult,
        into aggregateResult: inout SubtitleIndexingResult
    ) {
        aggregateResult.scannedSubtitleFiles += result.scannedSubtitleFiles
        aggregateResult.indexedSubtitleFiles += result.indexedSubtitleFiles
        aggregateResult.indexedSubtitleEntries += result.indexedSubtitleEntries
        aggregateResult.skippedUnchangedSubtitleFiles += result.skippedUnchangedSubtitleFiles
        aggregateResult.skippedMissingVideo += result.skippedMissingVideo
        aggregateResult.skippedUnreadableSubtitle += result.skippedUnreadableSubtitle
        aggregateResult.failedFiles.append(contentsOf: result.failedFiles)
        aggregateResult.changedSubtitlePaths = Array(
            Set(aggregateResult.changedSubtitlePaths)
                .union(result.changedSubtitlePaths)
        ).sorted()
        aggregateResult.affectedVideoPaths = Array(
            Set(aggregateResult.affectedVideoPaths)
                .union(result.affectedVideoPaths)
        ).sorted()
        aggregateResult.affectedFolderPaths = Array(
            Set(aggregateResult.affectedFolderPaths)
                .union(result.affectedFolderPaths)
        ).sorted()
        aggregateResult.clearedCueChangeNotices =
            aggregateResult.clearedCueChangeNotices
            || result.clearedCueChangeNotices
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

    static func availableDiskSpaceBytes(for databaseURL: URL) -> Int64? {
        let directory = databaseURL.deletingLastPathComponent()
        let attributes = try? FileManager.default.attributesOfFileSystem(forPath: directory.path)
        return (attributes?[.systemFreeSize] as? NSNumber)?.int64Value
    }

    static func formattedBytes(_ bytes: Int64) -> String {
        FileSizeFormatter.format(bytes: bytes)
    }

    nonisolated static func errorMessage(for error: Error) -> String {
        if let localized = error as? LocalizedError,
           let description = localized.errorDescription,
           !description.isEmpty {
            return description
        }
        return String(describing: error)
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
        reconcilePlaybackAccessibilityFocus()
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
}
