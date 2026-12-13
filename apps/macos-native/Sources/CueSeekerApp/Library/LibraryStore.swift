import Foundation
import CueSeekerCore
import CueSeekerPlayback

@MainActor
final class FileDetailDialogSession: ObservableObject, Identifiable {
    enum DetailKind: Equatable {
        case folder(FileDetailFolderInfo)
        case video(FileDetailVideoInfo)
        case subtitle(FileDetailSubtitleInfo)
    }

    let id = UUID()
    let pairedItems: [FileDetailPairedItem]
    @Published private(set) var kind: DetailKind
    @Published private(set) var selectedIndex: Int

    init(kind: DetailKind) {
        self.kind = kind
        switch kind {
        case .folder:
            self.pairedItems = []
            self.selectedIndex = 0
        case .video(let info):
            self.pairedItems = [.video(info)]
            self.selectedIndex = 0
        case .subtitle(let info):
            self.pairedItems = [.subtitle(info)]
            self.selectedIndex = 0
        }
    }

    init(pairedItems: [FileDetailPairedItem], initialSelectedIndex: Int = 0) {
        precondition(!pairedItems.isEmpty, "pairedItems must not be empty")
        let clampedIndex = min(max(0, initialSelectedIndex), pairedItems.count - 1)
        self.pairedItems = pairedItems
        self.selectedIndex = clampedIndex
        self.kind = Self.detailKind(for: pairedItems[clampedIndex])
    }

    var isFileDetail: Bool {
        switch kind {
        case .folder:
            return false
        case .video, .subtitle:
            return true
        }
    }

    var dialogTitle: String {
        switch kind {
        case .folder:
            return L("file_detail.folder_title")
        case .video, .subtitle:
            return L("file_detail.title")
        }
    }

    var fileName: String {
        switch kind {
        case .folder(let info):
            return info.name
        case .video(let info):
            return info.name
        case .subtitle(let info):
            return info.name
        }
    }

    var icon: AppIcon {
        switch kind {
        case .folder(let info):
            return FileFolderGroupingResolver.folderIcon(forFolderPath: info.path)
        case .video:
            return .video
        case .subtitle:
            return .subtitles
        }
    }

    var selectedItemID: String {
        switch kind {
        case .folder(let info):
            return "folder:\(info.path)"
        case .video(let info):
            return "video:\(info.path)"
        case .subtitle(let info):
            return "subtitle:\(info.path)"
        }
    }

    func selectItem(at index: Int) {
        guard pairedItems.indices.contains(index) else { return }
        selectedIndex = index
        kind = Self.detailKind(for: pairedItems[index])
    }

    private static func detailKind(for item: FileDetailPairedItem) -> DetailKind {
        switch item {
        case .video(let info):
            return .video(info)
        case .subtitle(let info):
            return .subtitle(info)
        }
    }
}

@MainActor
final class LibraryDialogCenter: ObservableObject {
    @Published var coverEditingSession: LibraryCoverEditingSession?
    @Published var renameSession: LibraryRenameSession?
    @Published var fileDetailSession: FileDetailDialogSession?
    @Published var remoteFolderSession: RemoteFolderDialogSessionBase?

    weak var coordinator: AppCoordinator?
    weak var libraryStore: LibraryStore?
    var remoteRouter = RemoteMediaRouter()

    func requestFolderRename(_ folder: IndexedContentFolder) {
        let folderInfo = libraryStore?.folderDetailInfo(forSubfolderPath: folder.folderPath)
        renameSession = LibraryRenameSession(folder: folder, folderInfo: folderInfo)
    }

    func requestRootFolderRename(_ url: URL) {
        let folderInfo = libraryStore?.folderDetailInfo(forRootFolder: url)
        renameSession = LibraryRenameSession(rootFolder: url, folderInfo: folderInfo)
    }

    func requestFileGroupRename(_ object: IndexedContentObject) {
        guard let session = LibraryRenameSession(object: object) else {
            return
        }
        renameSession = session
    }

    /// Validates the typed name, then performs the conflict check, disk/remote
    /// rename, and database update asynchronously in place inside the dialog.
    func confirmRename(_ session: LibraryRenameSession) {
        guard renameSession?.id == session.id, !session.isSubmitting else {
            return
        }
        guard session.validate() else {
            return
        }
        guard let coordinator, let database = coordinator.indexingDatabase else {
            session.validationError = LibraryTaskFailure.databaseNotInitialized
            return
        }
        guard !coordinator.tasks.hasLibraryTask else {
            session.validationError = LibraryRenameError.databaseUpdateFailed
            return
        }

        let request = session.request
        let remoteRouter = self.remoteRouter
        session.isSubmitting = true
        if coordinator.workbenchAccessibility.mainFocus?.scope == .dialog(.rename) {
            _ = coordinator.workbenchAccessibility.clearMainFocus(keepTextInputFocus: true)
        }
        let startedAt = Date()
        Task { [weak self, weak session, weak coordinator] in
            defer {
                session?.isSubmitting = false
            }
            do {
                let renamer = LibraryRenamer(database: database, remoteRouter: remoteRouter)
                let plan = try await Task.detached(priority: .userInitiated) {
                    let plan = try renamer.checkConflicts(request)
                    try renamer.perform(plan)
                    return plan
                }.value
                guard let self, let session, self.renameSession?.id == session.id else {
                    return
                }
                coordinator?.applyCompletedRename(plan)
                let elapsedMs = max(0, Date().timeIntervalSince(startedAt) * 1000.0)
                AppLogger.shared.info(
                    .library,
                    "In-dialog rename completed",
                    details: "steps=\(plan.steps.count) elapsed_ms=\(String(format: "%.1f", elapsedMs))"
                )
                self.renameSession = nil
                coordinator?.reconcileDialogAccessibilityFocus()
            } catch {
                guard let self, let session, self.renameSession?.id == session.id else {
                    return
                }
                let elapsedMs = max(0, Date().timeIntervalSince(startedAt) * 1000.0)
                AppLogger.shared.warn(
                    .library,
                    "In-dialog rename failed",
                    details: "elapsed_ms=\(String(format: "%.1f", elapsedMs)) error=\"\(String(describing: error))\""
                )
                session.validationError = error
            }
        }
    }

    func closeRenameDialog() {
        guard renameSession?.isSubmitting != true else {
            return
        }
        renameSession = nil
    }
}

struct EpisodeScrollTarget: Equatable, Sendable {
    let requestID: UUID
    let folderPath: String
    let videoPath: String

    init(requestID: UUID = UUID(), folderPath: String, videoPath: String) {
        self.requestID = requestID
        self.folderPath = MediaFolderPathMatching.normalizedFolderPath(
            URL.fromMediaPath(folderPath).mediaPath
        )
        self.videoPath = URL.fromMediaPath(videoPath).mediaPath
    }

    func matches(folderPath otherFolderPath: String) -> Bool {
        MediaFolderPathMatching.normalizedFolderPath(
            URL.fromMediaPath(otherFolderPath).mediaPath
        ) == folderPath
    }
}

struct FileScrollTarget: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case rootFolder(folderPath: String)
        case subfolder(rootPath: String, folderPath: String)
        case episode(folderPath: String, videoPath: String)
    }

    let requestID: UUID
    let kind: Kind

    init(requestID: UUID = UUID(), kind: Kind) {
        self.requestID = requestID
        self.kind = kind
    }

    static func rootFolder(folderPath: String) -> Self {
        Self(kind: .rootFolder(folderPath: URL.fromMediaPath(folderPath).mediaPath))
    }

    static func subfolder(rootPath: String, folderPath: String) -> Self {
        Self(kind: .subfolder(
            rootPath: URL.fromMediaPath(rootPath).mediaPath,
            folderPath: URL.fromMediaPath(folderPath).mediaPath
        ))
    }

    static func episode(folderPath: String, videoPath: String) -> Self {
        Self(kind: .episode(
            folderPath: URL.fromMediaPath(folderPath).mediaPath,
            videoPath: URL.fromMediaPath(videoPath).mediaPath
        ))
    }

    var videoPath: String? {
        if case .episode(_, let videoPath) = kind { return videoPath }
        return nil
    }

    func matchesRootList() -> Bool {
        if case .rootFolder = kind { return true }
        return false
    }

    func matchesFileFolder(rootPath: String) -> Bool {
        let normalized = MediaFolderPathMatching.normalizedFolderPath(
            URL.fromMediaPath(rootPath).mediaPath
        )
        switch kind {
        case .subfolder(let targetRoot, _):
            return MediaFolderPathMatching.normalizedFolderPath(targetRoot) == normalized
        case .episode(let folderPath, _):
            return MediaFolderPathMatching.normalizedFolderPath(folderPath) == normalized
        case .rootFolder:
            return false
        }
    }

    func matchesFileFiles(folderPath: String) -> Bool {
        guard case .episode(let targetFolder, _) = kind else { return false }
        return MediaFolderPathMatching.normalizedFolderPath(targetFolder)
            == MediaFolderPathMatching.normalizedFolderPath(URL.fromMediaPath(folderPath).mediaPath)
    }
}

@MainActor
final class LibraryStore: ObservableObject {
    let userDefaults: UserDefaults
    let databaseURL: URL?
    var libraryCoverDirectory: URL
    private var _libraryDatabase: LibraryDatabase?
    private var _indexedContentDatabase: IndexedContentDatabase?
    private var _libraryCoverDatabase: LibraryCoverDatabase?
    private var _libraryUserCoverService: LibraryUserCoverService?
    private func lazyOpen<T>(_ storage: inout T?, _ open: (URL) throws -> T) -> T? {
        if storage == nil, let databaseURL { storage = try? open(databaseURL) }
        return storage
    }
    var libraryDatabase: LibraryDatabase? { lazyOpen(&_libraryDatabase) { try LibraryDatabase(path: $0) } }
    var indexedContentDatabase: IndexedContentDatabase? { lazyOpen(&_indexedContentDatabase) { try IndexedContentDatabase(path: $0) } }
    var libraryCoverDatabase: LibraryCoverDatabase? { lazyOpen(&_libraryCoverDatabase) { try LibraryCoverDatabase(path: $0) } }
    var libraryUserCoverService: LibraryUserCoverService? {
        if _libraryUserCoverService == nil, let db = libraryCoverDatabase {
            _libraryUserCoverService = LibraryUserCoverService(database: db, coverDirectory: libraryCoverDirectory)
        }
        return _libraryUserCoverService
    }
    var libraryPlaybackHistoryWriter: LibraryPlaybackHistoryWriter
    var recentNeedsReloadAfterIndexedMutation = false
    var libraryNeedsReloadAfterIndexedMutation = false
    var fileNeedsReloadAfterIndexedMutation = false
    var libraryTask: Task<Void, Never>?
    var recentWatchingTask: Task<Void, Never>?
    var testRecentWatchingTask: Task<Void, Never>?
    var completeLibraryTask: Task<Void, Never>?
    var completeLibraryFolderDetailTasks: [String: Task<Void, Never>] = [:]
    var completeLibraryFolderDetailRequestIDs: [String: UUID] = [:]
    var completeLibraryFolderDetailGeneration: UInt64 = 0
    var fileSubfolderTasks: [String: Task<Void, Never>] = [:]
    var fileObjectTasks: [String: Task<Void, Never>] = [:]
    var libraryCoverImportTask: Task<Void, Never>?
    var libraryCoverSaveTask: Task<Void, Never>?
    var libraryPlaybackHistoryTask: Task<Void, Never>?

    weak var coordinator: AppCoordinator?
    weak var routeState: WorkbenchRouteState?
    weak var toast: ToastCenter?

    init(
        userDefaults: UserDefaults? = nil,
        databaseURL: URL? = nil,
        libraryCoverDirectory: URL = FileManager.default.temporaryDirectory,
        libraryDatabase: LibraryDatabase? = nil,
        libraryPlaybackHistoryWriter: LibraryPlaybackHistoryWriter = LibraryPlaybackHistoryWriter(database: nil)
    ) {
        let resolvedUserDefaults = userDefaults ?? ApplicationPersistence.sharedUserDefaults()
        self.userDefaults = resolvedUserDefaults
        self.databaseURL = databaseURL
        self.libraryCoverDirectory = libraryCoverDirectory
        self._libraryDatabase = libraryDatabase
        self.libraryPlaybackHistoryWriter = libraryPlaybackHistoryWriter
        let savedSortOrder = resolvedUserDefaults.string(forKey: Self.sortOrderUserDefaultsKey)
        self.sortOrder = savedSortOrder.flatMap(LibrarySortOrder.init(rawValue:)) ?? .default
        self.dialogs.libraryStore = self
    }

    @Published var libraryStatus: LibraryStatus = .idle
    @Published var libraryVideos: [LibraryVideo] = []
    @Published var libraryFolderGroups: [LibraryFolderGroup] = []
    var libraryPresentationRevision = 0
    @Published var recentWatchingStatus: LibraryStatus = .idle
    @Published var recentWatchingItems: [RecentLibraryWatchingPresentation] = []
    var recentWatchingRevision = 0
    @Published var testRecentWatchingStatus: LibraryStatus = .idle
    @Published var testRecentWatchingItems: [RecentLibraryWatchingPresentation] = []
    var testRecentWatchingRevision = 0
    @Published var completeLibraryStatus: LibraryStatus = .idle
    @Published var completeLibraryFolderSummaries: [CompleteLibraryFolderSummaryPresentation] = []
    @Published var overviewSearchDraft = ""
    private static let sortOrderUserDefaultsKey = "library_overview_sort_order"

    @Published var sortOrder: LibrarySortOrder = .default {
        didSet {
            userDefaults.set(sortOrder.rawValue, forKey: Self.sortOrderUserDefaultsKey)
        }
    }

    var sortedCompleteLibraryFolderSummaries: [CompleteLibraryFolderSummaryPresentation] {
        completeLibraryFolderSummaries.sorted(
            by: sortOrder,
            selectedRoots: coordinator?.indexing.selectedFolders ?? []
        )
    }

    var displayedCompleteLibraryFolderSummaries: [CompleteLibraryFolderSummaryPresentation] {
        completeLibraryFolderSummaries.filteredAndSorted(
            matching: overviewSearchDraft,
            by: sortOrder,
            selectedRoots: coordinator?.indexing.selectedFolders ?? []
        )
    }
    @Published var completeLibraryFolderDetailsByPath:
        [String: CompleteLibraryFolderDetailPresentation] = [:]
    @Published var completeLibraryFolderDetailStatusesByPath:
        [String: LibraryStatus] = [:]
    @Published var completeLibraryRevision = 0
    @Published var fileSubfoldersByRootPath: [String: [IndexedContentFolder]] = [:]
    @Published var fileObjectsByFolderPath: [String: [IndexedContentObject]] = [:]
    @Published var fileSubfolderStatusByRootPath: [String: LibraryStatus] = [:]
    @Published var fileObjectStatusByFolderPath: [String: LibraryStatus] = [:]
    @Published var fileTreeRevision = 0
    @Published var pendingLibraryEpisodeScrollTarget: EpisodeScrollTarget?
    @Published var pendingFileScrollTarget: FileScrollTarget?

    func consumePendingLibraryEpisodeScrollTarget(requestID: UUID) {
        guard pendingLibraryEpisodeScrollTarget?.requestID == requestID else {
            return
        }
        pendingLibraryEpisodeScrollTarget = nil
    }

    func consumePendingFileScrollTarget(requestID: UUID) {
        guard pendingFileScrollTarget?.requestID == requestID else {
            return
        }
        pendingFileScrollTarget = nil
    }

    func fileSubfolders(for rootPath: String) -> [IndexedContentFolder] {
        let standardized = URL.fromMediaPath(rootPath).mediaPath
        return fileSubfoldersByRootPath[rootPath] ?? fileSubfoldersByRootPath[standardized] ?? []
    }

    func fileSubfolderStatus(for rootPath: String) -> LibraryStatus {
        let standardized = URL.fromMediaPath(rootPath).mediaPath
        return fileSubfolderStatusByRootPath[rootPath] ?? fileSubfolderStatusByRootPath[standardized] ?? .idle
    }

    func fileObjects(for folderPath: String) -> [IndexedContentObject] {
        let standardized = URL.fromMediaPath(folderPath).mediaPath
        return fileObjectsByFolderPath[folderPath] ?? fileObjectsByFolderPath[standardized] ?? []
    }

    func fileObjectStatus(for folderPath: String) -> LibraryStatus {
        let standardized = URL.fromMediaPath(folderPath).mediaPath
        return fileObjectStatusByFolderPath[folderPath] ?? fileObjectStatusByFolderPath[standardized] ?? .idle
    }
    var libraryPlaybackHistoryRevision = 0
    var selectedLibraryVideo: LibraryVideo?
    let dialogs = LibraryDialogCenter()
    var coverEditingSession: LibraryCoverEditingSession? {
        get { dialogs.coverEditingSession }
        set { dialogs.coverEditingSession = newValue }
    }
    var renameSession: LibraryRenameSession? {
        get { dialogs.renameSession }
        set { dialogs.renameSession = newValue }
    }
    var webdavDialogSession: WebDAVFolderDialogSession? {
        get { dialogs.remoteFolderSession as? WebDAVFolderDialogSession }
        set { dialogs.remoteFolderSession = newValue }
    }
    var smbDialogSession: SMBFolderDialogSession? {
        get { dialogs.remoteFolderSession as? SMBFolderDialogSession }
        set { dialogs.remoteFolderSession = newValue }
    }
    var ftpDialogSession: FTPFolderDialogSession? {
        get { dialogs.remoteFolderSession as? FTPFolderDialogSession }
        set { dialogs.remoteFolderSession = newValue }
    }
    var nfsDialogSession: NFSFolderDialogSession? {
        get { dialogs.remoteFolderSession as? NFSFolderDialogSession }
        set { dialogs.remoteFolderSession = newValue }
    }
    var fileDetailSession: FileDetailDialogSession? {
        get { dialogs.fileDetailSession }
        set { dialogs.fileDetailSession = newValue }
    }
    var libraryPlaybackNavigationVideos: [LibraryVideo] = []

    func applyUserCoverSave(
        _ result: LibraryUserCoverSaveResult,
        target: LibraryUserCoverTarget
    ) {
        switch target {
        case .video(let videoPath):
            let recentItems = recentWatchingItems.map { item in
                item.videoPath == videoPath
                    ? item.replacingCover(
                        path: result.displayCoverPath,
                        revision: result.coverRevision
                    )
                    : item
            }
            if recentItems != recentWatchingItems {
                recentWatchingItems = recentItems
            }

            let testRecentItems = testRecentWatchingItems.map { item in
                item.videoPath == videoPath
                    ? item.replacingCover(
                        path: result.displayCoverPath,
                        revision: result.coverRevision
                    )
                    : item
            }
            if testRecentItems != testRecentWatchingItems {
                testRecentWatchingItems = testRecentItems
            }

            var detailsByPath = completeLibraryFolderDetailsByPath
            for (folderPath, detail) in detailsByPath
            where detail.videos.contains(where: { $0.videoPath == videoPath }) {
                detailsByPath[folderPath] = detail.replacingVideoCover(
                    videoPath: videoPath,
                    coverPath: result.displayCoverPath,
                    coverRevision: result.coverRevision
                )
            }
            if detailsByPath != completeLibraryFolderDetailsByPath {
                completeLibraryFolderDetailsByPath = detailsByPath
            }

        case .folder(let folderPath):
            let summaries = completeLibraryFolderSummaries.map { folder in
                folder.folderPath == folderPath
                    ? folder.replacingCover(
                        path: result.displayCoverPath,
                        revision: result.coverRevision
                    )
                    : folder
            }
            if summaries != completeLibraryFolderSummaries {
                completeLibraryFolderSummaries = summaries
            }
        }
    }
}

extension LibrarySortOrder {
    public var title: String {
        switch self {
        case .default:
            return L("library.sort.default")
        case .latestAdded:
            return L("library.sort.latest_added")
        case .oldestAdded:
            return L("library.sort.oldest_added")
        case .fewestVideos:
            return L("library.sort.fewest_videos")
        case .mostVideos:
            return L("library.sort.most_videos")
        }
    }

    static var workbenchSortOptions: [SchemaWorkbenchSortOption] {
        allCases.map { SchemaWorkbenchSortOption(id: $0.rawValue, title: $0.title) }
    }
}

enum FileFolderGroupingResolver {
    static func folderIcon(for folder: URL) -> AppIcon {
        folderIcon(forProtocol: folder.remoteMediaProtocol)
    }

    static func folderIcon(forFolderPath folderPath: String) -> AppIcon {
        folderIcon(forProtocol: folderPath.remoteMediaProtocol)
    }

    private static func folderIcon(forProtocol protocolKind: RemoteMediaProtocol?) -> AppIcon {
        switch protocolKind {
        case .webdav:
            return .folderWebdav
        case .smb:
            return .folderSmb
        case .ftp:
            return .folderFtp
        case .nfs:
            return .folderNfs
        case nil:
            return .folder
        }
    }

    static func rootSubtitle(for folder: URL) -> String {
        if folder.isRemoteMediaURL {
            let rawAddress = RemoteMediaRouter.shared.configuredAddress(for: folder) ?? folder.mediaPath
            return RemoteAddressParser.decodedDisplayAddress(rawAddress)
        }
        return folder.path
    }

    static func subfolderSubtitle(for folderPath: String) -> String {
        if folderPath.isRemoteMediaPath {
            return RemoteAddressParser.decodedDisplayAddress(folderPath)
        }
        return folderPath
    }

    static func level2Partition(
        folders: [IndexedContentFolder],
        objects: [IndexedContentObject],
        rootPath: String
    ) -> (subfolders: [IndexedContentFolder], directEpisodeGroups: [IndexedContentObject]) {
        let standardizedRoot = URL.fromMediaPath(rootPath).mediaPath
        let subfolders = folders.filter { folder in
            !folder.relativePath.isEmpty
                && URL.fromMediaPath(folder.folderPath).mediaPath != standardizedRoot
        }
        let directEpisodeGroups = displayableEpisodeGroups(from: objects)
        return (subfolders: subfolders, directEpisodeGroups: directEpisodeGroups)
    }

    static func displayableEpisodeGroups(
        from objects: [IndexedContentObject]
    ) -> [IndexedContentObject] {
        objects.filter { !$0.videoPath.isEmpty || !$0.subtitles.isEmpty }
    }
}

struct FileBreadcrumbNode: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let destination: WorkbenchRoute?
}

enum FileBreadcrumbResolver {
    static func nodes(
        for route: WorkbenchRoute,
        rootTitle: String
    ) -> [FileBreadcrumbNode] {
        switch route {
        case .fileFolder(let rootPath):
            let rootURL = URL.fromMediaPath(rootPath)
            let allNode = FileBreadcrumbNode(
                id: "all",
                title: rootTitle,
                destination: .file
            )
            let rootName = IndexingStore.displayName(for: rootURL)
            let rootNode = FileBreadcrumbNode(
                id: "root",
                title: rootName,
                destination: nil
            )
            return [allNode, rootNode]

        case .fileFiles(let rootPath, let folderPath):
            let rootURL = URL.fromMediaPath(rootPath)
            let allNode = FileBreadcrumbNode(
                id: "all",
                title: rootTitle,
                destination: .file
            )
            let rootName = IndexingStore.displayName(for: rootURL)
            let rootNode = FileBreadcrumbNode(
                id: "root",
                title: rootName,
                destination: .fileFolder(rootPath: rootPath)
            )
            let folderName = URL.fromMediaPath(folderPath).lastPathComponent
            let folderNode = FileBreadcrumbNode(
                id: "folder",
                title: folderName,
                destination: nil
            )
            return [allNode, rootNode, folderNode]

        default:
            return []
        }
    }
}

extension FileCardSubtitleFormatter {
    static func videoSubtitle(for object: IndexedContentObject) -> String {
        videoSubtitle(for: object, locale: AppLocalization.locale)
    }

    static func subtitleSubtitle(for subtitle: IndexedContentSubtitle) -> String {
        subtitleSubtitle(
            for: subtitle,
            formatRawCues: { count in
                count == 1
                    ? L("file.card.raw_cue_count.one")
                    : L("file.card.raw_cue_count.other", count)
            },
            formatValidCues: { count in
                count == 1
                    ? L("file.card.valid_cue_count.one")
                    : L("file.card.valid_cue_count.other", count)
            }
        )
    }
}

@MainActor
extension LibraryStore {
    func isLibraryFolderMissing(
        _ folderPath: String,
        selectedFolders: [URL]
    ) -> Bool {
        guard completeLibraryStatus == .completed
            || (completeLibraryRevision > 0 && selectedFolders.isEmpty)
        else {
            return false
        }
        if !selectedFolders.contains(where: {
            MediaFolderPathMatching.path(folderPath, isUnder: $0)
        }) {
            return true
        }
        return !completeLibraryFolderSummaries.contains {
            $0.folderPath == folderPath
        }
    }

    func hasFolderPlaybackHistory(forFolderPath folderPath: String) -> Bool {
        libraryPlaybackHistoryWriter.flush()
        let detail = completeLibraryFolderDetailsByPath[folderPath]
            ?? (try? libraryDatabase?.completeLibraryFolderDetail(folderPath: folderPath))
        return detail?.recentWatchingPresentation(includesNeverPlayed: false) != nil
    }

    func commandPanelRecentVideos(
        heldPage: PlaybackCommandPanelHeldPage?
    ) -> [RecentLibraryWatchingPresentation] {
        if case .recentVideos(let items) = heldPage {
            return items
        }
        return testRecentWatchingItems
    }

    func isCommandPanelRecentVideosLoading(
        heldPage: PlaybackCommandPanelHeldPage?,
        hasSelectedFolders: Bool
    ) -> Bool {
        if case .recentVideos = heldPage {
            return false
        }
        if testRecentWatchingStatus == .loading || recentNeedsReloadAfterIndexedMutation {
            return true
        }
        if !hasSelectedFolders {
            return false
        }
        return !testRecentWatchingStatus.isResolved && testRecentWatchingItems.isEmpty
    }
}
