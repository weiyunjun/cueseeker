import AppKit
import Combine
@testable import CueSeekerCore
import Foundation
import SwiftUI
import Testing
@testable import CueSeekerApp

@Suite
@MainActor
struct FileRouteNavigationTests {
    @Test
    func fileThreeLevelNavigationAndHistoryFlow() {
        let suiteName = "FileRouteNavigationTests-\(UUID().uuidString)"
        let defaults = UserDefaults.temporary(suiteName: suiteName)!
        defer { defaults.removePersistentDomainAndPlist(forName: suiteName) }
        let layoutState = WorkbenchLayoutState(userDefaults: defaults)

        // 1. Initial navigation to File (Level 1)
        layoutState.navigate(to: .file)
        #expect(layoutState.currentRoute == .file)
        #expect(layoutState.panelMode == .file)
        #expect(layoutState.selectedFileRootPath == nil)
        #expect(layoutState.selectedFileFolderPath == nil)

        // 2. Drill down to Level 2 (Subfolders)
        let rootPath = "/Volumes/Media/Anime"
        layoutState.navigate(to: .fileFolder(rootPath: rootPath))
        #expect(layoutState.currentRoute == .fileFolder(rootPath: rootPath))
        #expect(layoutState.panelMode == .file)
        #expect(layoutState.selectedFileRootPath == rootPath)
        #expect(layoutState.selectedFileFolderPath == nil)
        #expect(layoutState.route.canGoBack)

        // 3. Drill down to Level 3 (Files)
        let folderPath = "/Volumes/Media/Anime/SeriesA"
        layoutState.navigate(to: .fileFiles(rootPath: rootPath, folderPath: folderPath))
        #expect(layoutState.currentRoute == .fileFiles(rootPath: rootPath, folderPath: folderPath))
        #expect(layoutState.panelMode == .file)
        #expect(layoutState.selectedFileRootPath == rootPath)
        #expect(layoutState.selectedFileFolderPath == folderPath)

        // 4. Go Back: Level 3 -> Level 2
        layoutState.goBack()
        #expect(layoutState.currentRoute == .fileFolder(rootPath: rootPath))
        #expect(layoutState.selectedFileRootPath == rootPath)
        #expect(layoutState.selectedFileFolderPath == nil)
        #expect(layoutState.route.canGoForward)

        // 5. Go Back: Level 2 -> Level 1
        layoutState.goBack()
        #expect(layoutState.currentRoute == .file)
        #expect(layoutState.selectedFileRootPath == nil)
        #expect(layoutState.selectedFileFolderPath == nil)

        // 6. Go Forward: Level 1 -> Level 2
        layoutState.goForward()
        #expect(layoutState.currentRoute == .fileFolder(rootPath: rootPath))

        // 7. Go Forward: Level 2 -> Level 3
        layoutState.goForward()
        #expect(layoutState.currentRoute == .fileFiles(rootPath: rootPath, folderPath: folderPath))
    }

    @Test
    func fileSidebarSwitchingBehavior() {
        let suiteName = "FileRouteNavigationTests-\(UUID().uuidString)"
        let defaults = UserDefaults.temporary(suiteName: suiteName)!
        defer { defaults.removePersistentDomainAndPlist(forName: suiteName) }
        let layoutState = WorkbenchLayoutState(userDefaults: defaults)

        let rootPath = "/Volumes/Media/Anime"
        let folderPath = "/Volumes/Media/Anime/SeriesA"
        layoutState.navigate(to: .fileFiles(rootPath: rootPath, folderPath: folderPath))
        #expect(layoutState.currentRoute == .fileFiles(rootPath: rootPath, folderPath: folderPath))
        #expect(layoutState.panelMode == .file)

        // 1. While on File level 3, clicking File in sidebar does not re-navigate (panelMode == .file)
        if layoutState.panelMode != .file {
            layoutState.navigate(to: .firstLevel(of: .file))
        }
        #expect(layoutState.currentRoute == .fileFiles(rootPath: rootPath, folderPath: folderPath))

        // 2. Switching to another sidebar mode (e.g. Search)
        layoutState.navigate(to: .firstLevel(of: .search))
        #expect(layoutState.currentRoute == .search)
        #expect(layoutState.panelMode == .search)

        // 3. From Search, clicking File in sidebar navigates to Level 1 (.file)
        layoutState.navigate(to: .firstLevel(of: .file))
        #expect(layoutState.currentRoute == .file)
        #expect(layoutState.panelMode == .file)
    }

    @Test
    func fileBreadcrumbResolution() {
        let rootTitle = "All Folders"

        // 1. Level 1: No breadcrumb nodes (header is rendered directly in Level 1)
        let level1Nodes = FileBreadcrumbResolver.nodes(
            for: .file,
            rootTitle: rootTitle
        )
        #expect(level1Nodes.isEmpty)

        // 2. Level 2 (Local folder): All Folders > Anime
        let localRootPath = "/Volumes/Media/Anime"
        let level2SingleFolderNodes = FileBreadcrumbResolver.nodes(
            for: .fileFolder(rootPath: localRootPath),
            rootTitle: rootTitle
        )
        #expect(level2SingleFolderNodes.count == 2)
        #expect(level2SingleFolderNodes[0].id == "all")
        #expect(level2SingleFolderNodes[0].title == "All Folders")
        #expect(level2SingleFolderNodes[0].destination == .file)
        #expect(level2SingleFolderNodes[1].id == "root")
        #expect(level2SingleFolderNodes[1].title == "Anime")
        #expect(level2SingleFolderNodes[1].destination == nil)

        // 3. Level 2 (WebDAV): All Folders > MyCloud
        let webdavRootPath = "https://dav.example.com/dav/MyCloud"
        let level2WebDAVNodes = FileBreadcrumbResolver.nodes(
            for: .fileFolder(rootPath: webdavRootPath),
            rootTitle: rootTitle
        )
        #expect(level2WebDAVNodes.count == 2)
        #expect(level2WebDAVNodes[0].id == "all")
        #expect(level2WebDAVNodes[0].title == "All Folders")
        #expect(level2WebDAVNodes[0].destination == .file)
        #expect(level2WebDAVNodes[1].id == "root")
        #expect(level2WebDAVNodes[1].title == "MyCloud")
        #expect(level2WebDAVNodes[1].destination == nil)

        // 4. Level 3: All Folders > Anime > SeriesA
        let folderPath = "/Volumes/Media/Anime/SeriesA"
        let level3Nodes = FileBreadcrumbResolver.nodes(
            for: .fileFiles(rootPath: localRootPath, folderPath: folderPath),
            rootTitle: rootTitle
        )
        #expect(level3Nodes.count == 3)
        #expect(level3Nodes[0].id == "all")
        #expect(level3Nodes[0].title == "All Folders")
        #expect(level3Nodes[0].destination == .file)
        #expect(level3Nodes[1].id == "root")
        #expect(level3Nodes[1].title == "Anime")
        #expect(level3Nodes[1].destination == .fileFolder(rootPath: localRootPath))
        #expect(level3Nodes[2].id == "folder")
        #expect(level3Nodes[2].title == "SeriesA")
        #expect(level3Nodes[2].destination == nil)
    }

    @Test
    func fileFolderGroupingProtocolIconsAndDecodedWebDAVSubtitles() {
        let localURL1 = URL(fileURLWithPath: "/Volumes/Media/Anime")
        let localURL2 = URL(fileURLWithPath: "/Volumes/Media/Movies")
        let encodedWebDAVAddress = "http://192.168.1.173:5244/dav/115/%E4%BA%91%E4%B8%8B%E8%BD%BD/%5BDHR%26Airota%5D%5BKonoSuba%5D/%E4%B8%BA%E7%BE%8E%E5%A5%BD%E7%9A%84%E4%B8%96%E7%95%8C%E7%8C%AE%E4%B8%8A%E7%A5%9D%E7%A6%8F%EF%BC%81S1"
        let webdavURL = URL.fromMediaPath(encodedWebDAVAddress)

        // 1. Folder protocol icon resolution (Local -> .folder, WebDAV -> .folderWebdav) and reserved protocol badges
        #expect(FileFolderGroupingResolver.folderIcon(for: localURL1) == .folder)
        #expect(FileFolderGroupingResolver.folderIcon(for: webdavURL) == .folderWebdav)
        #expect(FileFolderGroupingResolver.folderIcon(forFolderPath: "/Volumes/Media/Anime/Season1") == .folder)
        #expect(FileFolderGroupingResolver.folderIcon(forFolderPath: encodedWebDAVAddress) == .folderWebdav)
        #expect(AppIcon.folder.folderProtocolBadge == nil)
        #expect(AppIcon.folderWebdav.folderProtocolBadge == "DAV")
        #expect(AppIcon.folderSmb.folderProtocolBadge == "SMB")
        #expect(AppIcon.folderFtp.folderProtocolBadge == "FTP")
        #expect(AppIcon.folderNfs.folderProtocolBadge == "NFS")

        // 3. Decoded human-readable WebDAV subtitle on Level 1 & Level 2
        let expectedDecoded = "http://192.168.1.173:5244/dav/115/云下载/[DHR&Airota][KonoSuba]/为美好的世界献上祝福！S1"
        #expect(FileFolderGroupingResolver.rootSubtitle(for: localURL1) == "/Volumes/Media/Anime")
        #expect(FileFolderGroupingResolver.rootSubtitle(for: webdavURL) == expectedDecoded)
        #expect(FileFolderGroupingResolver.subfolderSubtitle(for: encodedWebDAVAddress) == expectedDecoded)

        // 4. Level 2 partition unwraps direct content folder entry and preserves subfolders + direct episode groups
        let rootPath = "/Volumes/Media/Anime"
        let directFolder = IndexedContentFolder(
            id: 1,
            relativePath: "",
            folderPath: rootPath,
            objects: []
        )
        let subFolder = IndexedContentFolder(
            id: 2,
            relativePath: "Ave Mujica",
            folderPath: "/Volumes/Media/Anime/Ave Mujica",
            objects: []
        )
        let directEpisode = IndexedContentObject(
            id: 10,
            displayTitle: "Ave Mujica - EP01",
            videoPath: "/Volumes/Media/Anime/EP01.mkv",
            videoName: "EP01.mkv",
            fileSize: 1024,
            subtitles: []
        )
        let emptyEpisode = IndexedContentObject(
            id: 11,
            displayTitle: "Empty",
            videoPath: "",
            videoName: "",
            fileSize: 0,
            subtitles: []
        )

        let partition = FileFolderGroupingResolver.level2Partition(
            folders: [directFolder, subFolder],
            objects: [directEpisode, emptyEpisode],
            rootPath: rootPath
        )
        #expect(partition.subfolders.count == 1)
        #expect(partition.subfolders[0].id == 2)
        #expect(partition.subfolders[0].folderPath == "/Volumes/Media/Anime/Ave Mujica")
        #expect(partition.directEpisodeGroups.count == 1)
        #expect(partition.directEpisodeGroups[0].id == 10)
        #expect(partition.directEpisodeGroups[0].displayTitle == "Ave Mujica - EP01")
    }

    @Test
    func indexingStoreLastUpdatedDatePersistence() {
        _ = NSApplication.shared
        let suiteName = "IndexingStoreTests-\(UUID().uuidString)"
        let defaults = UserDefaults.temporary(suiteName: suiteName)!
        let statusSuite = "IndexingStatusTest-\(UUID().uuidString)"
        let statusDefaults = UserDefaults.temporary(suiteName: statusSuite)!
        defer {
            defaults.removePersistentDomainAndPlist(forName: suiteName)
            statusDefaults.removePersistentDomainAndPlist(forName: statusSuite)
        }
        let store = IndexingStore(userDefaults: defaults)
        #expect(store.lastUpdatedDate == nil)
        #expect(store.lastIndexedDate == nil)

        let now = Date(timeIntervalSince1970: 1727856000) // Fixed timestamp for determinism
        store.recordLastUpdatedDate(now)
        #expect(store.lastUpdatedDate == now)
        #expect(store.lastIndexedDate == now)

        // Rehydration test
        let restoredStore = IndexingStore(userDefaults: defaults)
        #expect(restoredStore.lastUpdatedDate == now)
        #expect(restoredStore.lastIndexedDate == now)

        // Status transition test
        let newStore = IndexingStore(userDefaults: statusDefaults)
        #expect(newStore.lastUpdatedDate == nil)
        newStore.indexingStatus = .completedAll(folderCount: 1, SubtitleIndexingResult())
        #expect(newStore.lastUpdatedDate != nil)
    }

    @Test
    func databaseOperationNoticesAndLifecycle() {
        let suiteName = "DatabaseOperationNotices-\(UUID().uuidString)"
        let defaults = UserDefaults.temporary(suiteName: suiteName)!
        defer { defaults.removePersistentDomainAndPlist(forName: suiteName) }
        let store = IndexingStore(userDefaults: defaults)

        let testFolder = URL(fileURLWithPath: "/Volumes/Media/Anime")

        // 1. Indexing completion sets operationNotice and lastUpdatedDate
        store.indexingStatus = .completed(testFolder, SubtitleIndexingResult())
        #expect(store.operationNotice == .indexed(folderName: "Anime"))
        #expect(store.lastUpdatedDate != nil)

        // 2. Clear transient notice resets operationNotice
        store.clearTransientNotice()
        #expect(store.operationNotice == nil)

        // 3. Indexing all completion sets operationNotice
        store.indexingStatus = .completedAll(folderCount: 3, SubtitleIndexingResult())
        #expect(store.operationNotice == .indexedAll)

        // 4. Index failure sets operationNotice
        store.indexingStatus = .failed(testFolder, "disk error")
        #expect(store.operationNotice == .indexFailed(folderName: "Anime"))

        // 5. Folder removal sets operationNotice
        store.removedFolderNotice = testFolder
        #expect(store.operationNotice == .removed(folderName: "Anime"))

        // 6. Clearing notice
        store.clearTransientNotice()
        #expect(store.operationNotice == nil)
        #expect(store.removedFolderNotice == nil)
    }

    @Test
    func fileStatusResolverAllDatabaseOperationsAndTransitions() {
        let testFolder = URL(fileURLWithPath: "/Volumes/Media/Movies")
        let now = Date(timeIntervalSince1970: 1727856000)

        // 1. In Progress: Folder removal
        let removalProgress = FileStatusResolver.resolve(
            indexingStatus: .idle,
            folderRemovalStatus: .removing(testFolder),
            operationNotice: nil,
            lastUpdatedDate: now
        )
        if case .inProgress(let text) = removalProgress {
            #expect(text.contains("Movies"))
        } else {
            Issue.record("Expected inProgress for removal, got \(removalProgress)")
        }

        // 2. In Progress: Indexing single folder
        let indexingProgress = FileStatusResolver.resolve(
            indexingStatus: .indexing(testFolder),
            folderRemovalStatus: .idle,
            operationNotice: nil,
            lastUpdatedDate: now
        )
        if case .inProgress(let text) = indexingProgress {
            #expect(text.contains("Movies"))
        } else {
            Issue.record("Expected inProgress for indexing, got \(indexingProgress)")
        }

        // 3. Completed: Indexed folder
        let indexedCompleted = FileStatusResolver.resolve(
            indexingStatus: .idle,
            folderRemovalStatus: .idle,
            operationNotice: .indexed(folderName: "Movies"),
            lastUpdatedDate: now
        )
        if case .completed(let text) = indexedCompleted {
            #expect(text.contains("Movies"))
        } else {
            Issue.record("Expected completed for indexed notice, got \(indexedCompleted)")
        }

        // 4. Completed: Removed folder
        let removedCompleted = FileStatusResolver.resolve(
            indexingStatus: .idle,
            folderRemovalStatus: .idle,
            operationNotice: .removed(folderName: "Movies"),
            lastUpdatedDate: now
        )
        if case .completed(let text) = removedCompleted {
            #expect(text.contains("Movies"))
        } else {
            Issue.record("Expected completed for removed notice, got \(removedCompleted)")
        }

        // 5. Failed: Removal failed
        let removalFailed = FileStatusResolver.resolve(
            indexingStatus: .idle,
            folderRemovalStatus: .idle,
            operationNotice: .removalFailed(folderName: "Movies"),
            lastUpdatedDate: now
        )
        if case .failed(let text) = removalFailed {
            #expect(text.contains("Movies"))
        } else {
            Issue.record("Expected failed for removalFailed notice, got \(removalFailed)")
        }

        // 6. Idle: With last updated timestamp formatted as yyyy-MM-dd HH:mm:ss
        let idleWithDate = FileStatusResolver.resolve(
            indexingStatus: .idle,
            folderRemovalStatus: .idle,
            operationNotice: nil,
            lastUpdatedDate: now
        )
        if case .idle(let text) = idleWithDate {
            let formattedExpected = FileStatusResolver.dateFormatter.string(from: now)
            #expect(text.contains(formattedExpected))
            #expect(FileStatusResolver.dateFormatter.dateFormat == "yyyy-MM-dd HH:mm:ss")
        } else {
            Issue.record("Expected idle with date, got \(idleWithDate)")
        }

        // 7. Idle: Never updated
        let idleNever = FileStatusResolver.resolve(
            indexingStatus: .idle,
            folderRemovalStatus: .idle,
            operationNotice: nil,
            lastUpdatedDate: nil
        )
        if case .idle(let text) = idleNever {
            #expect(text.hasSuffix("-"))
            #expect(!text.contains("--"))
        } else {
            Issue.record("Expected idle never with '-', got \(idleNever)")
        }
    }

    @Test
    func fileOnDemandStoreCachingAndInvalidation() {
        let store = LibraryStore()

        let rootPath = "/Volumes/Media/Anime"
        let folderPath = "/Volumes/Media/Anime/SeriesA"

        // 1. Initial state is empty and idle
        #expect(store.fileSubfolders(for: rootPath).isEmpty)
        #expect(store.fileSubfolderStatus(for: rootPath) == .idle)
        #expect(store.fileObjects(for: folderPath).isEmpty)
        #expect(store.fileObjectStatus(for: folderPath) == .idle)

        // 2. Populate cache
        let dummyFolder = IndexedContentFolder(
            id: 10,
            relativePath: "SeriesA",
            folderPath: folderPath,
            objects: []
        )
        store.fileSubfoldersByRootPath[rootPath] = [dummyFolder]
        store.fileSubfolderStatusByRootPath[rootPath] = .completed

        let dummyObject = IndexedContentObject(
            id: 100,
            displayTitle: "Episode 1",
            videoPath: "\(folderPath)/EP01.mkv",
            videoName: "EP01.mkv",
            fileSize: 1024,
            subtitles: []
        )
        store.fileObjectsByFolderPath[folderPath] = [dummyObject]
        store.fileObjectStatusByFolderPath[folderPath] = .completed

        // 3. Test standardized path lookup (e.g. with trailing slash)
        #expect(store.fileSubfolders(for: "\(rootPath)/").count == 1)
        #expect(store.fileSubfolderStatus(for: "\(rootPath)/") == .completed)
        #expect(store.fileObjects(for: "\(folderPath)/").count == 1)
        #expect(store.fileObjectStatus(for: "\(folderPath)/") == .completed)

        // 4. Invalidation clears cache and bumps revision
        let initialRevision = store.fileTreeRevision
        store.fileSubfoldersByRootPath.removeAll(keepingCapacity: false)
        store.fileObjectsByFolderPath.removeAll(keepingCapacity: false)
        store.fileSubfolderStatusByRootPath.removeAll(keepingCapacity: false)
        store.fileObjectStatusByFolderPath.removeAll(keepingCapacity: false)
        store.fileTreeRevision += 1

        #expect(store.fileTreeRevision == initialRevision + 1)
        #expect(store.fileSubfolders(for: rootPath).isEmpty)
        #expect(store.fileObjects(for: folderPath).isEmpty)
        #expect(store.fileSubfolderStatus(for: rootPath) == .idle)
        #expect(store.fileObjectStatus(for: folderPath) == .idle)
    }

    @Test
    func fileStatusTaskDetailTargetMappingAndDeletedRecordToast() async throws {
        defer { AppLocalization.apply(.english) }
        AppLocalization.apply(.english)

        let suiteName = "FileStatusTaskDetailTests-\(UUID().uuidString)"
        let defaults = UserDefaults.temporary(suiteName: suiteName)!
        let databaseURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("CueSeekerFileStatusTaskDetailTests-\(UUID().uuidString)")
            .appendingPathExtension("sqlite")
        defer {
            defaults.removePersistentDomainAndPlist(forName: suiteName)
            try? FileManager.default.removeItem(at: databaseURL)
            try? FileManager.default.removeItem(at: URL(fileURLWithPath: databaseURL.path + "-wal"))
            try? FileManager.default.removeItem(at: URL(fileURLWithPath: databaseURL.path + "-shm"))
        }

        let app = AppCoordinator(userDefaults: defaults, databaseURL: databaseURL)

        // 1. TaskRecordKind.isFileStatusTask classification (4 library tasks vs Rename/Export)
        #expect(TaskRecordKind.index.isFileStatusTask == true)
        #expect(TaskRecordKind.addFolder.isFileStatusTask == true)
        #expect(TaskRecordKind.removeFolder.isFileStatusTask == true)
        #expect(TaskRecordKind.ankiExport.isFileStatusTask == false)
        #expect(TaskRecordKind.renameFolder.isFileStatusTask == false)
        #expect(TaskRecordKind.renameFiles.isFileStatusTask == false)

        // 2. Never indexed state (Last Updated: --) is non-interactive: no task target, no dialog, no toast
        #expect(app.indexing.lastUpdatedDate == nil)
        #expect(app.indexing.fileStatusTargetTaskID(for: .idle("Last Updated: --")) == nil)
        app.indexing.openFileStatusTaskDetail(for: .idle("Last Updated: --"))
        #expect(app.tasks.detailTaskID == nil)
        #expect(app.toast.visibleItems.isEmpty)

        // 3. In Progress state opens the currently running File status task without opening TaskPanel
        app.tasks.runIndexFolder = { _, _ in
            try await Task.sleep(nanoseconds: 3_600_000_000_000)
            return 0
        }
        _ = app.tasks.enqueueIndexFolder(URL(fileURLWithPath: "/Volumes/Media/Anime"))
        let runningEntry = try #require(app.tasks.current.first)
        #expect(app.tasks.activeFileStatusTaskID == runningEntry.id)
        #expect(app.indexing.fileStatusTargetTaskID(for: .inProgress("Indexing Anime...")) == runningEntry.id)

        app.indexing.openFileStatusTaskDetail(for: .inProgress("Indexing Anime..."))
        #expect(app.tasks.detailTaskID == runningEntry.id)
        #expect(app.tasks.isPanelOpen == false)

        app.tasks.removeCurrentTask(id: runningEntry.id)
        await app.tasks.waitUntilIdle()
        app.tasks.closeTaskDetail()

        // 4. Completed task updates both lastFileStatusNoticeTaskID and indexing.lastUpdatedTaskID
        app.tasks.runIndexFolder = { _, _ in 5 }
        app.indexing.recordLastUpdatedDate(Date(timeIntervalSince1970: 1_727_856_000))
        _ = app.tasks.enqueueIndexFolder(URL(fileURLWithPath: "/Volumes/Media/Anime"))
        await app.tasks.waitUntilIdle()
        let completedRecord = try #require(app.tasks.completed.first)
        #expect(app.tasks.lastFileStatusNoticeTaskID == completedRecord.id)
        #expect(app.indexing.lastUpdatedTaskID == completedRecord.id)

        app.indexing.openFileStatusTaskDetail(for: .completed("Indexed Anime"))
        #expect(app.tasks.detailTaskID == completedRecord.id)
        app.tasks.closeTaskDetail()

        // 5. Subsequent failed task becomes the Failed notice target, while Idle still targets the completed task
        struct TestFailure: LocalizedError {
            var errorDescription: String? { "disk error" }
        }
        app.tasks.runRemoveFolder = { _ in
            throw TestFailure()
        }
        app.tasks.enqueueRemoveFolder(URL(fileURLWithPath: "/Volumes/Media/Movies"))
        await app.tasks.waitUntilIdle()
        let failedRecord = try #require(app.tasks.incomplete.first(where: { $0.id != runningEntry.id }))
        #expect(app.tasks.lastFileStatusNoticeTaskID == failedRecord.id)
        #expect(app.indexing.lastUpdatedTaskID == completedRecord.id)

        app.indexing.openFileStatusTaskDetail(for: .failed("Failed to remove Movies"))
        #expect(app.tasks.detailTaskID == failedRecord.id)

        app.tasks.closeTaskDetail()
        app.indexing.openFileStatusTaskDetail(for: .idle("Last Updated: 24-10-02 16:00"))
        #expect(app.tasks.detailTaskID == completedRecord.id)

        // 6. Deleting the task record and clicking the status text shows warning toast instead of opening Task Info
        app.tasks.closeTaskDetail()
        app.tasks.deleteRecord(id: completedRecord.id)
        app.indexing.openFileStatusTaskDetail(for: .idle("Last Updated: 24-10-02 16:00"))
        #expect(app.tasks.detailTaskID == nil)
        let toastRequest = try #require(app.toast.visibleItems.last?.request)
        #expect(toastRequest.scenarioID == "task.detail.record_not_found")
        #expect(toastRequest.icon == .warning)
        #expect(toastRequest.duration == ToastDuration.alert)
        #expect(toastRequest.message == "Task record no longer exists")
    }

    @Test
    func remoteFolderDialogsIsolateInvalidationsAndLazyFileCardActionsRespectOwnerToken() {
        let suiteName = "RemoteDialogIsolationTests-\(UUID().uuidString)"
        let defaults = UserDefaults.temporary(suiteName: suiteName)!
        let databaseURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("CueSeekerRemoteDialogIsolationTests-\(UUID().uuidString)")
            .appendingPathExtension("sqlite")
        defer {
            defaults.removePersistentDomainAndPlist(forName: suiteName)
            try? FileManager.default.removeItem(at: databaseURL)
            try? FileManager.default.removeItem(at: URL(fileURLWithPath: databaseURL.path + "-wal"))
            try? FileManager.default.removeItem(at: URL(fileURLWithPath: databaseURL.path + "-shm"))
        }

        let app = AppCoordinator(userDefaults: defaults, databaseURL: databaseURL)
        var libraryInvalidationCount = 0
        var remoteDialogInvalidationCount = 0
        let libraryCancellable = app.library.objectWillChange.sink { _ in
            libraryInvalidationCount += 1
        }
        let remoteDialogCancellable = app.library.dialogs.objectWillChange.sink { _ in
            remoteDialogInvalidationCount += 1
        }
        _ = (libraryCancellable, remoteDialogCancellable)

        app.library.dialogs.openRemoteFolderDialog(for: .webdav)
        #expect(app.library.webdavDialogSession != nil)
        #expect(libraryInvalidationCount == 0)
        #expect(remoteDialogInvalidationCount == 1)

        app.library.dialogs.closeRemoteFolderDialog()
        #expect(app.library.webdavDialogSession == nil)
        #expect(libraryInvalidationCount == 0)
        #expect(remoteDialogInvalidationCount == 2)

        // Verify lazy-stack ownerToken prevents stale unregister from removing a newer range
        let coordinator = WorkbenchAccessibilityCoordinator()
        let firstOwnerObject = NSObject()
        let secondOwnerObject = NSObject()
        let firstOwner = ObjectIdentifier(firstOwnerObject)
        let secondOwner = ObjectIdentifier(secondOwnerObject)
        let secondCard = AccessibilityNodeID.workbenchMediaCard("folder-2")
        coordinator.registerRange(
            "workbench.media.grid",
            in: .workbench,
            ownerToken: firstOwner,
            view: nil,
            section: 2,
            source: .grid(.init(orderedCardIDs: ["folder-1"], availableCardIDs: ["folder-1"], columnCount: 2)),
            reveal: { _, _ in }
        )
        coordinator.registerRange(
            "workbench.media.grid",
            in: .workbench,
            ownerToken: secondOwner,
            view: nil,
            section: 2,
            source: .grid(.init(orderedCardIDs: ["folder-2"], availableCardIDs: ["folder-2"], columnCount: 2)),
            reveal: { _, _ in }
        )
        coordinator.setScopedFocus(secondCard, in: .workbench)
        coordinator.unregisterRange("workbench.media.grid", in: .workbench, ownerToken: firstOwner)
        #expect(coordinator.focusedWorkbenchSelectedCardID == "folder-2")
        coordinator.unregisterRange("workbench.media.grid", in: .workbench, ownerToken: secondOwner)
    }

    @Test
    func fileCardSubtitleFormatterFormatsRichMetadataAndOmitsNullsPreservingZerosAcrossLanguages() {
        defer { AppLocalization.apply(.english) }
        AppLocalization.apply(.english)

        let completeVideo = IndexedContentObject(
            id: 1,
            displayTitle: "Show - 01",
            videoPath: "/Media/Show/EP01.mkv",
            videoName: "EP01.mkv",
            fileSize: 831_650_000,
            videoWidth: 1920,
            videoHeight: 1080,
            videoCodec: "hevc",
            duration: 1422.0
        )
        #expect(
            FileCardSubtitleFormatter.videoSubtitle(for: completeVideo)
                == "1080P  HEVC  23:42  831.65 MB"
        )

        let partialNullVideo = IndexedContentObject(
            id: 2,
            displayTitle: "Show - 02",
            videoPath: "/Media/Show/EP02.mkv",
            videoName: "EP02.mkv",
            fileSize: nil,
            videoWidth: nil,
            videoHeight: nil,
            videoCodec: nil,
            duration: 185.0
        )
        #expect(FileCardSubtitleFormatter.videoSubtitle(for: partialNullVideo) == "03:05")

        let zeroByteVideo = IndexedContentObject(
            id: 3,
            displayTitle: "Show - 03",
            videoPath: "/Media/Show/EP03.mkv",
            videoName: "EP03.mkv",
            fileSize: 0,
            videoWidth: 3840,
            videoHeight: 1600,
            videoCodec: "h264",
            duration: 3930.0
        )
        #expect(
            FileCardSubtitleFormatter.videoSubtitle(for: zeroByteVideo)
                == "4K  AVC  01:05:30  0 B"
        )

        let completeSubtitle = IndexedContentSubtitle(
            id: 10,
            path: "/Media/Show/EP01.ass",
            name: "EP01.ass",
            fileSize: 128_400,
            rawCueCount: 523,
            validCueCount: 500
        )
        #expect(
            FileCardSubtitleFormatter.subtitleSubtitle(for: completeSubtitle)
                == "523 raw cues  500 valid cues  128.40 KB"
        )

        let singularSubtitle = IndexedContentSubtitle(
            id: 11,
            path: "/Media/Show/EP02.srt",
            name: "EP02.srt",
            fileSize: 0,
            rawCueCount: 1,
            validCueCount: 1
        )
        #expect(
            FileCardSubtitleFormatter.subtitleSubtitle(for: singularSubtitle)
                == "1 raw cue  1 valid cue  0 B"
        )

        let zeroAndNullSubtitle = IndexedContentSubtitle(
            id: 12,
            path: "/Media/Show/EP03.srt",
            name: "EP03.srt",
            fileSize: nil,
            rawCueCount: nil,
            validCueCount: 0
        )
        #expect(
            FileCardSubtitleFormatter.subtitleSubtitle(for: zeroAndNullSubtitle)
                == "0 valid cues"
        )

        AppLocalization.apply(.simplifiedChinese)
        #expect(
            FileCardSubtitleFormatter.subtitleSubtitle(for: completeSubtitle)
                == "523 条原始台词  500 条有效台词  128.40 KB"
        )
        #expect(
            FileCardSubtitleFormatter.subtitleSubtitle(for: singularSubtitle)
                == "1 条原始台词  1 条有效台词  0 B"
        )
        #expect(
            FileCardSubtitleFormatter.subtitleSubtitle(for: zeroAndNullSubtitle)
                == "0 条有效台词"
        )

        AppLocalization.apply(.traditionalChinese)
        #expect(
            FileCardSubtitleFormatter.subtitleSubtitle(for: completeSubtitle)
                == "523 條原始台詞  500 條有效台詞  128.40 KB"
        )
        #expect(
            FileCardSubtitleFormatter.subtitleSubtitle(for: singularSubtitle)
                == "1 條原始台詞  1 條有效台詞  0 B"
        )
        #expect(
            FileCardSubtitleFormatter.subtitleSubtitle(for: zeroAndNullSubtitle)
                == "0 條有效台詞"
        )
    }

    @Test
    func videoCardSubtitleInsertsHighestPriorityHDRAndRespondsToLocale() {
        let dvObject = IndexedContentObject(
            id: 1,
            displayTitle: "Movie",
            videoPath: "/Media/Movie.mkv",
            videoName: "Movie.mkv",
            fileSize: 18_420_000_000,
            videoWidth: 3840,
            videoHeight: 2160,
            videoCodec: "hevc",
            duration: 7100.0,
            hdrMetadata: VideoHDRMetadata(
                standards: [.hlg, .hdr10, .hdr10Plus, .dolbyVision],
                dolbyVisionProfile: 8,
                dolbyVisionCompatibilityID: 1
            )
        )
        #expect(
            FileCardSubtitleFormatter.videoSubtitle(for: dvObject, locale: Locale(identifier: "en"))
                == "4K  Dolby Vision  HEVC  01:58:20  18.42 GB"
        )
        #expect(
            FileCardSubtitleFormatter.videoSubtitle(for: dvObject, locale: Locale(identifier: "zh-Hans"))
                == "4K  杜比视界  HEVC  01:58:20  18.42 GB"
        )
        #expect(
            FileCardSubtitleFormatter.videoSubtitle(for: dvObject, locale: Locale(identifier: "zh-Hant"))
                == "4K  杜比視界  HEVC  01:58:20  18.42 GB"
        )

        let hdr10PlusObject = IndexedContentObject(
            id: 2,
            displayTitle: "Show - 01",
            videoPath: "/Media/Show01.mkv",
            videoName: "Show01.mkv",
            fileSize: 1_850_000_000,
            videoWidth: 3840,
            videoHeight: 2160,
            videoCodec: "hevc",
            duration: 1422.0,
            hdrMetadata: VideoHDRMetadata(standards: [.hdr10, .hdr10Plus])
        )
        #expect(
            FileCardSubtitleFormatter.videoSubtitle(for: hdr10PlusObject, locale: Locale(identifier: "zh-Hans"))
                == "4K  HDR10+  HEVC  23:42  1.85 GB"
        )

        let hlgOnlyObject = IndexedContentObject(
            id: 3,
            displayTitle: "Broadcast",
            videoPath: "/Media/Broadcast.ts",
            videoName: "Broadcast.ts",
            fileSize: nil,
            videoWidth: 1920,
            videoHeight: 1080,
            videoCodec: "hevc",
            duration: 300.0,
            hdrMetadata: VideoHDRMetadata(standards: [.hlg])
        )
        #expect(
            FileCardSubtitleFormatter.videoSubtitle(for: hlgOnlyObject, locale: Locale(identifier: "en"))
                == "1080P  HLG  HEVC  05:00"
        )
    }

    @Test
    func directLibraryFolderPathsCrossSurfaceNavigationAndStaleToasts() async throws {
        defer { AppLocalization.apply(.english) }
        AppLocalization.apply(.english)

        let fixtureRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CueSeekerCrossSurfaceNavTests-\(UUID().uuidString)", isDirectory: true)
        let rootDirectAndSub = fixtureRoot.appendingPathComponent("RootDirectAndSub", isDirectory: true)
        let subOfDirectRoot = rootDirectAndSub.appendingPathComponent("Season 1", isDirectory: true)
        let rootSubOnly = fixtureRoot.appendingPathComponent("RootSubOnly", isDirectory: true)
        let subOfSubOnlyRoot = rootSubOnly.appendingPathComponent("Season 1", isDirectory: true)
        let rootEmpty = fixtureRoot.appendingPathComponent("RootEmpty", isDirectory: true)
        let databaseURL = fixtureRoot.appendingPathComponent("CueSeeker.sqlite")
        let suiteName = "CueSeekerCrossSurfaceNavTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults.temporary(suiteName: suiteName))

        try FileManager.default.createDirectory(at: subOfDirectRoot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: subOfSubOnlyRoot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: rootEmpty, withIntermediateDirectories: true)
        defer {
            defaults.removePersistentDomainAndPlist(forName: suiteName)
            try? FileManager.default.removeItem(at: fixtureRoot)
        }

        let srt = "1\n00:00:01,000 --> 00:00:02,000\nHello\n"
        let directVideoURL = rootDirectAndSub.appendingPathComponent("Direct01.mkv")
        let directSubURL = rootDirectAndSub.appendingPathComponent("Direct01.srt")
        let nestedVideoURL = subOfDirectRoot.appendingPathComponent("EP01.mkv")
        let nestedAssURL = subOfDirectRoot.appendingPathComponent("EP01.ass")
        let nestedSrtURL = subOfDirectRoot.appendingPathComponent("EP01.en.srt")
        let subOnlyVideoURL = subOfSubOnlyRoot.appendingPathComponent("SubOnly01.mkv")
        let subOnlySrtURL = subOfSubOnlyRoot.appendingPathComponent("SubOnly01.srt")

        for url in [directVideoURL, nestedVideoURL, subOnlyVideoURL] {
            try Data("v".utf8).write(to: url)
        }
        for url in [directSubURL, nestedAssURL, nestedSrtURL, subOnlySrtURL] {
            try srt.write(to: url, atomically: true, encoding: .utf8)
        }

        let app = AppCoordinator(userDefaults: defaults, databaseURL: databaseURL)
        let indexingDB = try #require(app.indexingDatabase)
        let libraryDB = try #require(app.library.libraryDatabase)
        for root in [rootDirectAndSub, rootSubOnly, rootEmpty] {
            let result = try SubtitleIndexer().index(folder: root, into: indexingDB)
            try libraryDB.refreshPresentationAfterIndexedContentChange(
                affectedFolderPaths: Set(result.affectedFolderPaths)
            )
        }

        app.indexing.selectedFolders = [
            rootDirectAndSub.standardizedMediaURL,
            rootSubOnly.standardizedMediaURL,
            rootEmpty.standardizedMediaURL,
        ]
        await app.library.directVideoFolderPathsTask?.value

        // File level-1 direct video folder membership distinguishes direct-video roots from subfolder-only and empty roots.
        #expect(app.library.hasDirectIndexedVideos(inFolderPath: rootDirectAndSub.mediaPath))
        #expect(!app.library.hasDirectIndexedVideos(inFolderPath: rootSubOnly.mediaPath))
        #expect(!app.library.hasDirectIndexedVideos(inFolderPath: rootEmpty.mediaPath))

        // 1. Folder View in Library: direct-video root succeeds; subfolder-only root stays on route and warns.
        app.navigateWorkbench(to: .file)
        app.openFileFolderInLibrary(folderPath: rootSubOnly.mediaPath)
        #expect(app.workbenchLayout.currentRoute == .file)
        #expect(app.toast.visibleItems.last?.request == LibraryToastRequest.folderNotInLibrary)

        app.toast.dismissAll()
        app.openFileFolderInLibrary(folderPath: rootDirectAndSub.mediaPath)
        #expect(app.workbenchLayout.currentRoute == .libraryFolder(folderPath: rootDirectAndSub.mediaPath))
        #expect(app.library.pendingLibraryEpisodeScrollTarget == nil)

        // 2. Video & Subtitle View in Library stage one-shot episode scroll target and clear it on history back.
        app.openFileVideoInLibrary(videoPath: nestedVideoURL.mediaPath)
        #expect(app.workbenchLayout.currentRoute == .libraryFolder(folderPath: subOfDirectRoot.mediaPath))
        #expect(app.library.pendingLibraryEpisodeScrollTarget?.videoPath == nestedVideoURL.mediaPath)
        app.goBackInWorkbench()
        #expect(app.library.pendingLibraryEpisodeScrollTarget == nil)

        app.openFileSubtitleInLibrary(
            subtitlePath: nestedSrtURL.mediaPath,
            videoPath: nestedVideoURL.mediaPath
        )
        #expect(app.workbenchLayout.currentRoute == .libraryFolder(folderPath: subOfDirectRoot.mediaPath))
        #expect(app.library.pendingLibraryEpisodeScrollTarget?.videoPath == nestedVideoURL.mediaPath)

        // 3. Video View in File jumps to Level 2 (root direct) or Level 3 (subfolder) with one-shot scroll target.
        app.openLibraryVideoInFile(videoPath: directVideoURL.mediaPath)
        #expect(app.workbenchLayout.currentRoute == .fileFolder(rootPath: rootDirectAndSub.mediaPath))
        #expect(app.library.pendingFileScrollTarget?.videoPath == directVideoURL.mediaPath)

        app.openLibraryVideoInFile(videoPath: nestedVideoURL.mediaPath)
        #expect(
            app.workbenchLayout.currentRoute == .fileFiles(
                rootPath: rootDirectAndSub.mediaPath,
                folderPath: subOfDirectRoot.mediaPath
            )
        )
        #expect(app.library.pendingFileScrollTarget?.videoPath == nestedVideoURL.mediaPath)
        app.goBackInWorkbench()
        #expect(app.library.pendingFileScrollTarget == nil)

        // 4. Recent Excerpt List View in Excerpt navigates when live and warns when deleted.
        let excerptDB = try #require(app.excerpt.database)
        let list = try excerptDB.createExcerptList(name: "Favorites")
        app.navigateWorkbench(to: .recent)
        app.openRecentExcerptListInExcerpt(id: list.id)
        #expect(app.workbenchLayout.currentRoute == .excerptList(id: list.id))

        app.navigateWorkbench(to: .recent)
        app.toast.dismissAll()
        app.openRecentExcerptListInExcerpt(id: 999_999)
        #expect(app.workbenchLayout.currentRoute == .recent)
        #expect(app.toast.visibleItems.last?.request == LibraryToastRequest.excerptListNotInLibrary)

        // 5. Stale video & subtitle cross-surface jumps do not navigate and show exact warning Toasts.
        app.toast.dismissAll()
        app.openLibraryVideoInFile(videoPath: rootDirectAndSub.appendingPathComponent("Removed.mkv").mediaPath)
        #expect(app.workbenchLayout.currentRoute == .recent)
        #expect(app.toast.visibleItems.last?.request == LibraryToastRequest.videoNotInLibrary)

        app.toast.dismissAll()
        app.openFileVideoInLibrary(
            videoPath: rootDirectAndSub.appendingPathComponent("Removed.mkv").mediaPath
        )
        #expect(app.workbenchLayout.currentRoute == .recent)
        #expect(app.toast.visibleItems.last?.request == LibraryToastRequest.videoNotInLibrary)

        app.toast.dismissAll()
        app.openFileSubtitleInLibrary(
            subtitlePath: subOfDirectRoot.appendingPathComponent("Removed.srt").mediaPath,
            videoPath: nestedVideoURL.mediaPath
        )
        #expect(app.workbenchLayout.currentRoute == .recent)
        #expect(app.toast.visibleItems.last?.request == LibraryToastRequest.subtitleNotInLibrary)
    }

    @Test
    func cardMenuDividersFilterSelectablePositionsAndMatchAllLibraryAndFileMenus() {
        defer { AppLocalization.apply(.english) }
        AppLocalization.apply(.english)

        // 1. Two dividers + disabled item: unique IDs, filtered selectablePositions, exact index mapping.
        let sampleItems: [WorkbenchCardMenuItem] = [
            WorkbenchCardMenuItem(title: "Disabled", isEnabled: false) {},
            WorkbenchCardMenuItem(title: "Enabled A") {},
            .divider(),
            WorkbenchCardMenuItem(title: "Enabled B") {},
            .divider(),
            WorkbenchCardMenuItem(title: "Destructive", isDestructive: true) {},
        ]
        #expect(sampleItems[2].isDivider && !sampleItems[2].isSelectable)
        #expect(sampleItems[4].isDivider && !sampleItems[4].isSelectable)
        #expect(sampleItems[2].id != sampleItems[4].id)
        #expect(WorkbenchCardMenuItem.selectablePositions(in: sampleItems) == [1, 3, 5])

        // 2. File Level 1 (with & without direct indexed videos), Level 2 subfolder, Level 2/3 episode rows.
        let rootWithDirect = WorkbenchFileView.rootFolderMenuItems(
            includesViewInLibrary: true,
            isFolderOperationBlocked: true,
            onOpenFolder: {},
            onViewInLibrary: {},
            onGetInfo: {},
            onIndexFolder: {},
            onRenameFolder: {},
            onRemoveFolder: {}
        )
        #expect(rootWithDirect.map { $0.isDivider ? "---" : $0.title } == [
            "Open Folder", "View in Library", "Get Info",
            "---",
            "Index Folder", "Rename Folder",
            "---",
            "Remove Folder",
        ])
        #expect(rootWithDirect[0].icon == .folder)
        #expect(rootWithDirect[7].isDestructive)
        #expect(WorkbenchCardMenuItem.selectablePositions(in: rootWithDirect) == [0, 1, 2])

        let rootWithoutDirect = WorkbenchFileView.rootFolderMenuItems(
            includesViewInLibrary: false,
            isFolderOperationBlocked: false,
            onOpenFolder: {},
            onViewInLibrary: {},
            onGetInfo: {},
            onIndexFolder: {},
            onRenameFolder: {},
            onRemoveFolder: {}
        )
        #expect(rootWithoutDirect.map { $0.isDivider ? "---" : $0.title } == [
            "Open Folder", "Get Info",
            "---",
            "Index Folder", "Rename Folder",
            "---",
            "Remove Folder",
        ])
        #expect(WorkbenchCardMenuItem.selectablePositions(in: rootWithoutDirect) == [0, 1, 3, 4, 6])

        let subfolderItems = WorkbenchFileView.subfolderMenuItems(
            isFolderOperationBlocked: false,
            onOpenFolder: {},
            onViewInLibrary: {},
            onGetInfo: {},
            onRenameFolder: {}
        )
        #expect(subfolderItems.map { $0.isDivider ? "---" : $0.title } == [
            "Open Folder", "View in Library", "Get Info", "---", "Rename Folder",
        ])
        #expect(subfolderItems[0].icon == .folder)
        #expect(WorkbenchCardMenuItem.selectablePositions(in: subfolderItems) == [0, 1, 2, 4])

        let unplayedRow = WorkbenchFileView.episodeRowMenuItems(
            hasPlaybackHistory: false,
            isFolderOperationBlocked: false,
            onPlay: {},
            onOpenFolder: {},
            onViewInLibrary: {},
            onGetInfo: {},
            onRenameFiles: {}
        )
        let playedRow = WorkbenchFileView.episodeRowMenuItems(
            hasPlaybackHistory: true,
            isFolderOperationBlocked: false,
            onPlay: {},
            onOpenFolder: {},
            onViewInLibrary: {},
            onGetInfo: {},
            onRenameFiles: {}
        )
        #expect(unplayedRow.map { $0.isDivider ? "---" : $0.title } == [
            "Play", "Open Folder", "View in Library", "Get Info", "---", "Rename Files",
        ])
        #expect(playedRow.first?.title == "Resume")
        #expect(playedRow.first?.icon == .play && playedRow.first?.iconWeight == .fill)
        #expect(playedRow[1].icon == .folder)

        // 3. Library Folder Card (Level 1) & Library Cover Summary (Level 2 ...).
        let noopActions = LibraryCardActionHandlers(
            playFolder: { _ in },
            revealFile: { _ in },
            openFolder: { _ in },
            viewVideoInFile: { _ in },
            viewFolderInFile: { _ in },
            showVideoInfo: { _ in },
            showFolderInfo: { _ in },
            changeCover: { _, _, _ in },
            markVideo: { _, _ in },
            markFolder: { _, _ in }
        )
        let folder = CompleteLibraryFolderSummaryPresentation(
            folderPath: "/Media/Show",
            folderTitle: "Show",
            coverPath: nil,
            coverRevision: nil,
            episodeCount: 2
        )
        let folderLevel1 = LibraryFolderCard.contextMenuItems(
            for: folder,
            hasPlaybackHistory: true,
            actions: noopActions
        )
        #expect(folderLevel1.map { $0.isDivider ? "---" : $0.title } == [
            "Resume", "Open Folder", "View in File", "Get Info",
            "---",
            "Edit Cover", "Mark All as Finished", "Mark All as Unwatched", "Mark All as Watching",
        ])
        #expect(folderLevel1[0].icon == .play && folderLevel1[0].iconWeight == .fill)
        #expect(folderLevel1[1].icon == .folder && folderLevel1[2].icon == .folder)

        let folderLevel2More = LibraryFolderCard.contextMenuItems(
            for: folder,
            hasPlaybackHistory: true,
            actions: noopActions,
            includesPlaybackAction: false,
            includesOpenFolder: false
        )
        #expect(folderLevel2More.map { $0.isDivider ? "---" : $0.title } == [
            "View in File", "Get Info",
            "---",
            "Edit Cover", "Mark All as Finished", "Mark All as Unwatched", "Mark All as Watching",
        ])
        #expect(folderLevel2More[0].icon == .folder)

        // 4. Video Card across Workbench vs Command Panel / Playback Overlay, and Play vs Resume.
        let unplayedVideo = CompleteLibraryVideoPresentation(
            videoFileID: 1,
            subtitleFileID: 1,
            videoPath: "/Media/Show/EP01.mkv",
            videoName: "EP01.mkv",
            fileSize: nil,
            videoCodec: nil,
            videoWidth: nil,
            videoHeight: nil,
            frameRate: nil,
            duration: 1200,
            subtitlePath: "/Media/Show/EP01.srt",
            subtitleFormat: .srt,
            displayTitle: "Show - 01",
            fileExtension: "mkv",
            episodeNumber: 1,
            positionMilliseconds: 0,
            playbackDuration: nil,
            startedAt: nil,
            completedAt: nil,
            historyUpdatedAt: "",
            coverPath: nil,
            coverRevision: nil
        )
        let playedRecent = RecentLibraryWatchingPresentation(
            videoFileID: 2,
            subtitleFileID: 2,
            videoPath: "/Media/Show/EP02.mkv",
            videoName: "EP02.mkv",
            duration: 1200,
            subtitlePath: "/Media/Show/EP02.srt",
            subtitleFormat: .srt,
            displayTitle: "Show - 02",
            fileExtension: "mkv",
            folderPath: "/Media/Show",
            folderTitle: "Show",
            episodeNumber: 2,
            positionMilliseconds: 30_000,
            playbackDuration: 1200,
            startedAt: "2026-12-05T10:00:00Z",
            completedAt: nil,
            updatedAt: "2026-12-05T10:00:00Z",
            coverPath: nil,
            coverRevision: nil
        )
        let workbenchVideoMenu = LibraryVideoCard.contextMenuItems(
            for: LibraryVideoCardContent(folderTitle: "Show", video: unplayedVideo),
            includesViewInFile: true,
            actions: noopActions,
            onOpen: {}
        )
        #expect(workbenchVideoMenu.map { $0.isDivider ? "---" : $0.title } == [
            "Play", "Open Folder", "View in File", "Get Info",
            "---",
            "Edit Cover", "Mark as Finished", "Mark as Unwatched", "Mark as Watching",
        ])
        #expect(workbenchVideoMenu[0].icon == .play && workbenchVideoMenu[0].iconWeight == .fill)
        #expect(workbenchVideoMenu[1].icon == .folder && workbenchVideoMenu[2].icon == .folder)

        let overlayVideoMenu = LibraryVideoCard.contextMenuItems(
            for: LibraryVideoCardContent(playedRecent),
            includesViewInFile: false,
            actions: noopActions,
            onOpen: {}
        )
        #expect(overlayVideoMenu.map { $0.isDivider ? "---" : $0.title } == [
            "Resume", "Open Folder", "Get Info",
            "---",
            "Edit Cover", "Mark as Finished", "Mark as Unwatched", "Mark as Watching",
        ])
        #expect(overlayVideoMenu[0].icon == .play && overlayVideoMenu[0].iconWeight == .fill)
        #expect(overlayVideoMenu[1].icon == .folder)
    }
}

