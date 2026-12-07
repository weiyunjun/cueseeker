import Combine
import Foundation
import CueSeekerCore

enum DatabaseOperationNotice: Equatable {
    case indexed(folderName: String)
    case indexedAll
    case removed(folderName: String)
    case indexFailed(folderName: String)
    case removalFailed(folderName: String)
}

@MainActor
final class IndexingStore: ObservableObject {
    private static let selectedFolderPathsKey = "selectedFolderPaths"
    private static let lastUpdatedTimestampKey = "lastUpdatedTimestamp"
    private static let legacyLastIndexedTimestampKey = "lastIndexedTimestamp"
    private static let lastUpdatedTaskIDKey = "lastUpdatedTaskID"

    nonisolated static func displayName(for folder: URL) -> String {
        RemoteMediaRouter.shared.displayName(for: folder)
    }

    @Published var selectedFolders: [URL]
    @Published var indexingStatus: IndexingStatus = .idle {
        didSet {
            switch indexingStatus {
            case .completed(let folder, _):
                recordLastUpdatedDate(Date())
                operationNotice = .indexed(folderName: Self.displayName(for: folder))
            case .completedAll:
                recordLastUpdatedDate(Date())
                operationNotice = .indexedAll
            case .failed(let folder, _):
                operationNotice = .indexFailed(folderName: Self.displayName(for: folder))
            default:
                break
            }
        }
    }
    @Published var lastUpdatedDate: Date?
    @Published private(set) var lastUpdatedTaskID: Int64?
    var hasPersistedLastUpdatedTaskID: Bool {
        userDefaults.object(forKey: Self.lastUpdatedTaskIDKey) != nil
    }
    var lastIndexedDate: Date? {
        lastUpdatedDate
    }
    @Published var operationNotice: DatabaseOperationNotice?
    @Published var auxiliaryFailures: [IndexingAuxiliaryFailure] = []
    @Published var folderRemovalStatus: LibraryFolderRemovalStatus = .idle
    @Published var removedFolderNotice: URL? {
        didSet {
            if let folder = removedFolderNotice {
                recordLastUpdatedDate(Date())
                operationNotice = .removed(folderName: Self.displayName(for: folder))
            }
        }
    }
    @Published var databaseStorageStats: DatabaseStorageStats?
    @Published var databaseMaintenanceStatus: DatabaseMaintenanceStatus = .idle

    var isDatabaseOperationActive: Bool {
        indexingStatus.isIndexing || folderRemovalStatus.isRemoving
    }

    var isDatabaseCompactionRecommended: Bool {
        databaseStorageStats?.isCompactionRecommended ?? false
    }

    weak var coordinator: AppCoordinator?
    private let userDefaults: UserDefaults
    private var _indexingDatabase: IndexingDatabase?
    private var _libraryDatabase: LibraryDatabase?
    private var _libraryCoverDatabase: LibraryCoverDatabase?
    var indexingDatabase: IndexingDatabase? { get { _indexingDatabase ?? coordinator?.indexingDatabase } set { _indexingDatabase = newValue } }
    var libraryDatabase: LibraryDatabase? { get { _libraryDatabase ?? coordinator?.library.libraryDatabase } set { _libraryDatabase = newValue } }
    var libraryCoverDatabase: LibraryCoverDatabase? { get { _libraryCoverDatabase ?? coordinator?.library.libraryCoverDatabase } set { _libraryCoverDatabase = newValue } }
    var libraryCoverDirectory: URL = FileManager.default.temporaryDirectory
    var databaseURL: URL?
    var remoteRouter = RemoteMediaRouter()
    var databaseStorageStatsTask: Task<Void, Never>?
    var databaseCompactionTask: Task<Void, Never>?
    weak var tasks: TaskQueueStore?
    weak var toast: ToastCenter?

    init(userDefaults: UserDefaults) {
        self.userDefaults = userDefaults
        self.selectedFolders = Self.loadSelectedFolders(from: userDefaults)
        let timestamp = userDefaults.double(forKey: Self.lastUpdatedTimestampKey)
        if timestamp > 0 {
            self.lastUpdatedDate = Date(timeIntervalSince1970: timestamp)
        } else {
            let legacyTimestamp = userDefaults.double(forKey: Self.legacyLastIndexedTimestampKey)
            self.lastUpdatedDate = legacyTimestamp > 0 ? Date(timeIntervalSince1970: legacyTimestamp) : nil
        }
        if let storedTaskID = userDefaults.object(forKey: Self.lastUpdatedTaskIDKey) as? NSNumber {
            self.lastUpdatedTaskID = storedTaskID.int64Value
        }
    }

    func recordLastUpdatedDate(_ date: Date, taskID: Int64? = nil) {
        lastUpdatedDate = date
        userDefaults.set(date.timeIntervalSince1970, forKey: Self.lastUpdatedTimestampKey)
        userDefaults.set(date.timeIntervalSince1970, forKey: Self.legacyLastIndexedTimestampKey)
        if let taskID {
            recordLastUpdatedTaskID(taskID)
        }
    }

    func recordLastUpdatedTaskID(_ taskID: Int64) {
        lastUpdatedTaskID = taskID
        userDefaults.set(taskID, forKey: Self.lastUpdatedTaskIDKey)
    }

    func recordLastIndexedDate(_ date: Date) {
        recordLastUpdatedDate(date)
    }

    func clearTransientNotice() {
        operationNotice = nil
        removedFolderNotice = nil
    }

    func appendFolder(_ folder: URL) {
        selectedFolders.append(folder)
        persistSelectedFolders()
    }

    func removeFolder(_ folder: URL) {
        selectedFolders.removeAll { $0 == folder }
        persistSelectedFolders()
    }

    /// A root that was renamed in the App, or sits inside a folder that was,
    /// keeps its place in the list under its new path.
    func replaceFolderPathPrefix(_ oldPath: String, with newPath: String) {
        selectedFolders = selectedFolders.map { folder in
            if let rewritten = LibraryRenamer.rewrite(folder.mediaPath, from: oldPath, to: newPath) {
                return URL.fromMediaPath(rewritten)
            }
            return folder
        }
        persistSelectedFolders()
    }

    private func persistSelectedFolders() {
        userDefaults.set(
            selectedFolders.map(\.mediaPath),
            forKey: Self.selectedFolderPathsKey
        )
    }

    private static func loadSelectedFolders(from userDefaults: UserDefaults) -> [URL] {
        userDefaults
            .stringArray(forKey: selectedFolderPathsKey)?
            .map { URL.fromMediaPath($0) } ?? []
    }

    var currentFileStatusInfo: FileStatusInfo {
        FileStatusResolver.resolve(
            indexingStatus: indexingStatus,
            folderRemovalStatus: folderRemovalStatus,
            operationNotice: operationNotice,
            lastUpdatedDate: lastUpdatedDate
        )
    }

    var canOpenFileStatusTaskDetail: Bool {
        if case .idle = currentFileStatusInfo, lastUpdatedDate == nil {
            return false
        }
        return true
    }

    var showsFileZeroFolderStatusIndicator: Bool {
        switch currentFileStatusInfo {
        case .inProgress, .failed:
            return true
        case .idle, .completed:
            return false
        }
    }

    func isRootFolderMissing(_ rootPath: String) -> Bool {
        !selectedFolders.contains { $0.mediaPath == rootPath }
    }
}

enum FileStatusInfo: Equatable {
    case completed(String)
    case inProgress(String)
    case failed(String)
    case idle(String)
}

enum FileStatusResolver {
    static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    static func resolve(
        indexingStatus: IndexingStatus,
        folderRemovalStatus: LibraryFolderRemovalStatus,
        operationNotice: DatabaseOperationNotice?,
        lastUpdatedDate: Date?
    ) -> FileStatusInfo {
        if case .removing(let folder) = folderRemovalStatus {
            return .inProgress(L("file.status.removing", IndexingStore.displayName(for: folder)))
        }

        switch indexingStatus {
        case .indexing(let folder):
            return .inProgress(L("file.status.indexing", IndexingStore.displayName(for: folder)))
        case .indexingAll:
            return .inProgress(L("file.status.indexing_all"))
        default:
            break
        }

        if let notice = operationNotice {
            switch notice {
            case .indexed(let folderName):
                return .completed(L("file.status.indexed", folderName))
            case .indexedAll:
                return .completed(L("file.status.indexed_all"))
            case .removed(let folderName):
                return .completed(L("file.status.removed", folderName))
            case .indexFailed(let folderName):
                return .failed(L("file.status.failed", folderName))
            case .removalFailed(let folderName):
                return .failed(L("file.status.removal_failed", folderName))
            }
        }

        if let date = lastUpdatedDate {
            return .idle(L("file.status.last_updated", dateFormatter.string(from: date)))
        } else {
            return .idle(L("file.status.last_updated_never"))
        }
    }
}
