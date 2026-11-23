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
final class FileDetailDialogCenter: ObservableObject {
    @Published var session: FileDetailDialogSession?
}

@MainActor
final class LibraryCoverEditingDialogCenter: ObservableObject {
    @Published var session: LibraryCoverEditingSession?
}

@MainActor
final class LibraryRenameDialogCenter: ObservableObject {
    @Published var session: LibraryRenameSession?
}

@MainActor
final class RemoteFolderDialogCenter: ObservableObject {
    @Published var activeSession: RemoteFolderDialogSessionBase?

    var webdavSession: WebDAVFolderDialogSession? { activeSession as? WebDAVFolderDialogSession }
    var smbSession: SMBFolderDialogSession? { activeSession as? SMBFolderDialogSession }
    var ftpSession: FTPFolderDialogSession? { activeSession as? FTPFolderDialogSession }
    var nfsSession: NFSFolderDialogSession? { activeSession as? NFSFolderDialogSession }
}

@MainActor
final class LibraryStore: ObservableObject {
    let userDefaults: UserDefaults
    var libraryCoverDirectory: URL
    var libraryDatabase: LibraryDatabase?
    var indexedContentDatabase: IndexedContentDatabase?
    var libraryCoverDatabase: LibraryCoverDatabase?
    var libraryUserCoverService: LibraryUserCoverService?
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
    let libraryDisplayRenditionCommitGate: LibraryCoverDisplayRenditionCommitGate = LibraryCoverDisplayRenditionCommitGate()
    var libraryDisplayRenditionTask: Task<Void, Never>?
    var libraryDisplayRenditionAttemptedScopeKey: String?
    var libraryDisplayRenditionGeneration = 0
    var libraryCoverImportTask: Task<Void, Never>?
    var libraryCoverSaveTask: Task<Void, Never>?
    var libraryPlaybackHistoryTask: Task<Void, Never>?

    var selectedFoldersProvider: () -> [URL] = { [] }
    var panelModeProvider: () -> WorkbenchPanelMode = { .search }
    weak var routeState: WorkbenchRouteState?
    var isIndexingBusyProvider: () -> Bool = { false }
    var onWatchStateChanged: () -> Void = {}
    var onWillPresentFileDetailDialog: () -> Void = {}
    var onDidUpdateFileDetailDialog: (_ isOpen: Bool) -> Void = { _ in }

    init(
        userDefaults: UserDefaults? = nil,
        libraryCoverDirectory: URL = FileManager.default.temporaryDirectory,
        libraryDatabase: LibraryDatabase? = nil,
        indexedContentDatabase: IndexedContentDatabase? = nil,
        libraryCoverDatabase: LibraryCoverDatabase? = nil,
        libraryUserCoverService: LibraryUserCoverService? = nil,
        libraryPlaybackHistoryWriter: LibraryPlaybackHistoryWriter = LibraryPlaybackHistoryWriter(database: nil)
    ) {
        let resolvedUserDefaults = userDefaults ?? ApplicationPersistence.sharedUserDefaults()
        self.userDefaults = resolvedUserDefaults
        self.libraryCoverDirectory = libraryCoverDirectory
        self.libraryDatabase = libraryDatabase
        self.indexedContentDatabase = indexedContentDatabase
        self.libraryCoverDatabase = libraryCoverDatabase
        self.libraryUserCoverService = libraryUserCoverService
        self.libraryPlaybackHistoryWriter = libraryPlaybackHistoryWriter
        let savedSortOrder = resolvedUserDefaults.string(forKey: Self.sortOrderUserDefaultsKey)
        self.sortOrder = savedSortOrder.flatMap(LibrarySortOrder.init(rawValue:)) ?? .default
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
        completeLibraryFolderSummaries.sorted(by: sortOrder)
    }

    var displayedCompleteLibraryFolderSummaries: [CompleteLibraryFolderSummaryPresentation] {
        completeLibraryFolderSummaries.filteredAndSorted(
            matching: overviewSearchDraft,
            by: sortOrder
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
    let coverEditingDialog = LibraryCoverEditingDialogCenter()
    var coverEditingSession: LibraryCoverEditingSession? {
        get { coverEditingDialog.session }
        set { coverEditingDialog.session = newValue }
    }
    let renameDialog = LibraryRenameDialogCenter()
    var renameSession: LibraryRenameSession? {
        get { renameDialog.session }
        set { renameDialog.session = newValue }
    }
    let remoteFolderDialog = RemoteFolderDialogCenter()
    var webdavDialogSession: WebDAVFolderDialogSession? {
        get { remoteFolderDialog.webdavSession }
        set { remoteFolderDialog.activeSession = newValue }
    }
    var smbDialogSession: SMBFolderDialogSession? {
        get { remoteFolderDialog.smbSession }
        set { remoteFolderDialog.activeSession = newValue }
    }
    var ftpDialogSession: FTPFolderDialogSession? {
        get { remoteFolderDialog.ftpSession }
        set { remoteFolderDialog.activeSession = newValue }
    }
    var nfsDialogSession: NFSFolderDialogSession? {
        get { remoteFolderDialog.nfsSession }
        set { remoteFolderDialog.activeSession = newValue }
    }
    let fileDetailDialog = FileDetailDialogCenter()
    var fileDetailSession: FileDetailDialogSession? {
        get { fileDetailDialog.session }
        set { fileDetailDialog.session = newValue }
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
    func showsNoFolderLibraryOnboarding(
        indexing: IndexingStore,
        routeState: WorkbenchRouteState
    ) -> Bool {
        guard completeLibraryFolderSummaries.isEmpty else {
            return false
        }
        if case .failed = completeLibraryStatus {
            return false
        }
        return indexing.selectedFolders.isEmpty
            && routeState.heldNoFolderSurface != .libraryRoot
    }

    func showsNoFolderRecentWatchingOnboarding(
        indexing: IndexingStore,
        routeState: WorkbenchRouteState
    ) -> Bool {
        guard testRecentWatchingItems.isEmpty else {
            return false
        }
        if case .failed = testRecentWatchingStatus {
            return false
        }
        return indexing.selectedFolders.isEmpty
            && routeState.heldNoFolderSurface != .recent(.videos)
    }

    func recentWatchingItem(forFolderPath folderPath: String) -> RecentLibraryWatchingPresentation? {
        testRecentWatchingItems.first {
            $0.folderPath == folderPath && !$0.updatedAt.isEmpty
        }
    }

    func isFolderSummaryPlaybackEnabled(forFolderPath folderPath: String) -> Bool {
        guard let detail = completeLibraryFolderDetailsByPath[folderPath] else {
            return false
        }
        // A video the database holds can always be opened; a file missing on
        // disk is the player's load failure, not a reason to refuse entry.
        return recentWatchingItem(forFolderPath: folderPath) != nil || !detail.videos.isEmpty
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
        indexing: IndexingStore
    ) -> Bool {
        if case .recentVideos = heldPage {
            return false
        }
        if testRecentWatchingStatus == .loading || recentNeedsReloadAfterIndexedMutation {
            return true
        }
        if indexing.selectedFolders.isEmpty {
            return false
        }
        return !testRecentWatchingStatus.isResolved && testRecentWatchingItems.isEmpty
    }

    func showsCommandPanelNoFolderRecentVideosOnboarding(
        heldPage: PlaybackCommandPanelHeldPage?,
        indexing: IndexingStore
    ) -> Bool {
        heldPage == nil
            && !isCommandPanelRecentVideosLoading(heldPage: heldPage, indexing: indexing)
            && commandPanelRecentVideos(heldPage: heldPage).isEmpty
            && indexing.selectedFolders.isEmpty
    }
}
