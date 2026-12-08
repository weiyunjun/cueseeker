import AppKit
import Foundation
import CueSeekerCore

/// The Task panel's three tabs.
enum TaskQueueTab: String, CaseIterable, Identifiable {
    case current
    case completed
    case incomplete

    var id: String { rawValue }

    var label: String {
        switch self {
        case .current:
            L("task.tab.current")
        case .completed:
            L("task.tab.completed")
        case .incomplete:
            L("task.tab.incomplete")
        }
    }
}

/// What a task will do once it reaches the front of the queue.
///
/// Memory only. A task never resumes across launches — an interrupted one goes
/// to Incomplete — so nothing here has to survive one, and the cues a queued
/// export is holding never reach the database.
enum TaskWork {
    case ankiExport(items: [AnkiExportItem], options: AnkiExportOptions, destinationURL: URL)
    case rename(LibraryRenameRequest)
    /// Index All, resolving the current library roots when the task starts running.
    case index
    /// Index This Folder, over a single root folder.
    case indexFolder(URL)
    case addFolder(URL)
    case removeFolder(URL)
}

/// Which tasks have to wait for each other.
///
/// An export reads the media files and writes its own package. Index, Add
/// Folder, Remove Folder and the renames all take the library's absolute
/// paths as identity and write the indexing database, so they are one
/// category and an export is another. The two categories run side by side.
enum TaskCategory {
    case export
    case library
}

/// The four stages of an Index, as the reader sees them.
///
/// Each stage owns a fixed share of the bar rather than a share of the real
/// time: the shares would otherwise have to be guessed before the folder has
/// been scanned, and a second Index of unchanged files has nothing to do in
/// the last three stages anyway.
enum TaskIndexStage: Equatable, Sendable {
    case scanningFiles
    case indexingSubtitles
    case readingVideoInfo
    case generatingCovers

    var weight: Double {
        switch self {
        case .scanningFiles:
            0.2
        case .indexingSubtitles:
            0.4
        case .readingVideoInfo:
            0.2
        case .generatingCovers:
            0.2
        }
    }

    /// Where the stage begins — the weights before it, written out so the bar
    /// lands on the numbers the requirement names rather than on what adding
    /// fractions leaves behind.
    var start: Double {
        switch self {
        case .scanningFiles:
            0
        case .indexingSubtitles:
            0.2
        case .readingVideoInfo:
            0.6
        case .generatingCovers:
            0.8
        }
    }

    var label: String {
        switch self {
        case .scanningFiles:
            L("index.stage.scanning")
        case .indexingSubtitles:
            L("index.stage.subtitles")
        case .readingVideoInfo:
            L("index.stage.video_info")
        case .generatingCovers:
            L("index.stage.covers")
        }
    }
}

/// How far a running Index has got: which stage it is in, which folder it is
/// working on, and how far through that stage (sliced sequentially across
/// folders in `.generatingCovers`).
struct TaskIndexProgress: Equatable, Sendable {
    var stage = TaskIndexStage.scanningFiles
    var folderName = ""
    var stageCompleted = 0
    var stageTotal = 0
    var stageSliceIndex = 0
    var stageSliceCount = 1

    /// Each stage owns its fixed share (`0-20%`, `20-60%`, `60-80%`, `80-100%`),
    /// advancing monotonically across sequential folder slices within a stage.
    var fraction: Double {
        let slices = max(1, stageSliceCount)
        let sliceIndex = max(0, min(slices - 1, stageSliceIndex))
        let withinStage = (Double(sliceIndex) + stageFraction) / Double(slices)
        return min(1, stage.start + stage.weight * withinStage)
    }

    /// The stage, the folder it is working on, and the stage's own count. The
    /// scan has no count to show: it only knows how many files there are once
    /// it has finished.
    var label: String {
        var parts = [stage.label]
        if !folderName.isEmpty {
            parts.append(folderName)
        }
        if stage != .scanningFiles, stageTotal > 0 {
            parts.append("\(stageCompleted) / \(stageTotal)")
        }
        return parts.joined(separator: "  ")
    }

    private var stageFraction: Double {
        guard stageTotal > 0 else {
            return 0
        }
        return min(1, Double(stageCompleted) / Double(stageTotal))
    }
}

/// The two stages of a rename task. Each is half of its progress bar.
enum TaskRenameStage: Equatable {
    case checkingConflicts
    case renaming

    var fraction: Double {
        switch self {
        case .checkingConflicts:
            0
        case .renaming:
            0.5
        }
    }

    var label: String {
        switch self {
        case .checkingConflicts:
            L("rename.stage.checking")
        case .renaming:
            L("rename.stage.renaming")
        }
    }
}

/// How far the running task has got.
///
/// Its own object rather than a field on the entry, because progress moves
/// once per exported card. Only the running card's progress row observes it,
/// so a tick re-reads that row instead of rebuilding the panel, its tabs and
/// every other card.
@MainActor
final class TaskProgressModel: ObservableObject {
    @Published var exportedCount = 0
    @Published var failedCount = 0
    @Published fileprivate(set) var renameStage = TaskRenameStage.checkingConflicts
    @Published fileprivate(set) var indexProgress = TaskIndexProgress()
}

private final class ExportProgressBox: @unchecked Sendable {
    private let lock = NSLock()
    private var latest = AnkiExportResult(succeededCount: 0, failedCount: 0)

    func store(_ value: AnkiExportResult) {
        lock.lock()
        latest = value
        lock.unlock()
    }

    func load() -> AnkiExportResult {
        lock.lock()
        defer { lock.unlock() }
        return latest
    }
}

/// Runs one export. The queue calls this rather than the exporter directly so
/// its own behaviour — one at a time, what a finished task becomes, what a
/// cancelled one records — can be exercised without ffmpeg and a real video.
typealias TaskExportRunner = @Sendable (
    _ items: [AnkiExportItem],
    _ options: AnkiExportOptions,
    _ destinationURL: URL,
    _ onItemExported: @escaping @Sendable (AnkiExportResult) -> Void
) async throws -> Void

/// Runs one rename: the conflict check, then the renames and the database
/// update. Reports the stage it enters. The coordinator supplies it, because
/// the check has to know what is playing and the pages have to be refreshed
/// afterwards; the queue only orders and records.
typealias TaskRenameRunner = @Sendable (
    _ request: LibraryRenameRequest,
    _ onStage: @escaping @Sendable (TaskRenameStage) -> Void
) async throws -> Void

struct TaskIndexResult: Equatable, Sendable {
    let folderCount: Int
    let videoCount: Int
    let subtitleCount: Int

    init(folderCount: Int = 0, videoCount: Int, subtitleCount: Int) {
        self.folderCount = folderCount
        self.videoCount = videoCount
        self.subtitleCount = subtitleCount
    }

    static let zero = TaskIndexResult(folderCount: 0, videoCount: 0, subtitleCount: 0)
}

/// Indexes the given folders and answers the in-library deduplicated video and
/// subtitle counts within the task's target scope, which Task Info displays.
typealias TaskIndexRunner = @Sendable (
    _ folders: [URL],
    _ onProgress: @escaping @Sendable (TaskIndexProgress) -> Void
) async throws -> TaskIndexResult

/// Removes one root folder. One database transaction with nothing to report
/// on the way, so it has no progress. Supplied by the coordinator.
typealias TaskRemoveFolderRunner = @Sendable (_ folder: URL) async throws -> Void

/// Why an export was refused when it came to start.
enum AnkiExportRefusal: Error {
    case renameRunning
}

extension TaskRecordKind {
    /// The four library operations that drive the File page status indicator
    /// (`Index All`, `Index`, `Add Folder`, `Remove Folder`). Rename and Anki
    /// Export do not affect the File page status indicator.
    var isFileStatusTask: Bool {
        switch self {
        case .index, .addFolder, .removeFolder:
            true
        case .ankiExport, .renameFolder, .renameFiles:
            false
        }
    }

    /// Whether the topbar task entry progress bar shows determinate fill for
    /// this task kind (`Export to Anki`, `Index All`, `Index`, `Add Folder`)
    /// rather than reciprocating indeterminate motion (`Remove Folder`,
    /// `Rename Folder`, `Rename Files`).
    var hasDeterminateEntryProgress: Bool {
        switch self {
        case .ankiExport, .index, .addFolder:
            true
        case .removeFolder, .renameFolder, .renameFiles:
            false
        }
    }
}

struct TaskRunningProgressSample: Equatable {
    let kind: TaskRecordKind
    let fraction: Double
}

enum TaskEntryProgressState: Equatable {
    case idle
    case determinate(Double)
    case indeterminate

    var determinateFraction: Double? {
        if case .determinate(let fraction) = self {
            return fraction
        }
        return nil
    }

    static func resolve(runningSamples: [TaskRunningProgressSample]) -> TaskEntryProgressState {
        guard !runningSamples.isEmpty else {
            return .idle
        }
        var determinateSum = 0.0
        var determinateCount = 0
        for sample in runningSamples where sample.kind.hasDeterminateEntryProgress {
            let clamped = sample.fraction.isFinite ? max(0, min(1, sample.fraction)) : 0
            determinateSum += clamped
            determinateCount += 1
        }
        if determinateCount > 0 {
            return .determinate(determinateSum / Double(determinateCount))
        }
        return .indeterminate
    }
}

/// One task in the Current tab: the durable record, the work it is holding,
/// and — while it runs — how far it has got.
struct TaskQueueEntry: Identifiable {
    var record: TaskRecord
    let work: TaskWork
    let progress: TaskProgressModel

    var id: Int64 { record.id }

    var category: TaskCategory {
        switch work {
        case .ankiExport:
            .export
        case .rename, .index, .indexFolder, .addFolder, .removeFolder:
            .library
        }
    }

    /// A running rename or root-folder removal is one database transaction
    /// that either completes or rolls back, so there is no point within it at
    /// which stopping leaves anything consistent.
    var canBeRemovedWhileRunning: Bool {
        switch work {
        case .ankiExport, .index, .indexFolder, .addFolder:
            true
        case .rename, .removeFolder:
            false
        }
    }
}

/// The App's one task queue.
///
/// One export and one library task can run at once. Exports queue behind each
/// other: two at once would have two ffmpeg pipelines competing for the same
/// disk. A library task — Index, Add Folder, Remove Folder or a rename — never
/// queues: while one exists no other is taken, because one waiting behind
/// another would act on a root list or on paths that the first has changed.
///
/// Current is memory-backed and Completed/Incomplete are read once at launch,
/// because that is the only shape in which the two agree: a queued task holds
/// cues that are never written down, so a record that outlives its process can
/// only be history.
@MainActor
final class TaskQueueStore: ObservableObject {
    /// Running and queued, oldest first.
    @Published private(set) var current: [TaskQueueEntry] = []
    @Published private(set) var completed: [TaskRecord] = []
    @Published private(set) var incomplete: [TaskRecord] = []
    @Published private(set) var isPanelOpen = false
    /// Which tab the panel shows. Not persisted, and resolved on every open.
    @Published var selectedTab: TaskQueueTab = .current {
        didSet {
            if selectedTab != oldValue {
                PointerHoverScrollState.shared.suppressHoverUntilMouseMoves()
                AppPointerShape.reevaluateAfterInterfaceChange()
            }
            if isPanelOpen {
                markTabReadIfNeeded(selectedTab)
            }
        }
    }
    /// The task record currently shown in the Task Info dialog, if any.
    @Published private(set) var detailTaskID: Int64?
    /// The open Export to Anki dialog, whose Export queues its task here.
    @Published var ankiExportSession: AnkiExportSession?
    /// The currently running library task that drives the File page status indicator.
    @Published private(set) var activeFileStatusTaskID: Int64?
    /// The most recently finished library task that produced a temporary File page notice.
    @Published private(set) var lastFileStatusNoticeTaskID: Int64?
    /// The most recently completed library task that produced a File page update timestamp.
    @Published private(set) var lastCompletedFileStatusTaskID: Int64?

    /// Running plus queued tasks currently in the queue.
    var remainingTaskCount: Int { current.count }

    /// Entries currently executing (queued tasks excluded).
    var runningEntries: [TaskQueueEntry] {
        current.filter { $0.record.state == .running }
    }

    var unreadCompletedCount: Int {
        completed.reduce(0) { $0 + ($1.isUnread ? 1 : 0) }
    }

    var unreadIncompleteCount: Int {
        incomplete.reduce(0) { $0 + ($1.isUnread ? 1 : 0) }
    }

    /// Total unread finished tasks shown in the topbar task entry badge.
    var unreadTaskCount: Int {
        unreadCompletedCount + unreadIncompleteCount
    }

    func unreadCount(for tab: TaskQueueTab) -> Int {
        switch tab {
        case .current:
            0
        case .completed:
            unreadCompletedCount
        case .incomplete:
            unreadIncompleteCount
        }
    }

    func currentEntryProgressState() -> TaskEntryProgressState {
        TaskEntryProgressState.resolve(
            runningSamples: runningEntries.map {
                TaskRunningProgressSample(
                    kind: $0.record.kind,
                    fraction: $0.record.runningProgressFraction(progress: $0.progress)
                )
            }
        )
    }

    func preferredOpeningTab() -> TaskQueueTab {
        if !current.isEmpty {
            return .current
        }
        if unreadCompletedCount > 0 {
            return .completed
        }
        if unreadIncompleteCount > 0 {
            return .incomplete
        }
        return .current
    }

    /// Whether an Index, Add Folder, Remove Folder or rename exists, which is
    /// when no other of them can be started.
    var hasLibraryTask: Bool { current.contains { $0.category == .library } }

    private let database: TaskRecordDatabase?
    private let writeQueue = DispatchQueue(
        label: "app.cueseeker.task-record-writer",
        qos: .utility
    )
    var runExport: TaskExportRunner
    var runRename: TaskRenameRunner
    var runIndex: TaskIndexRunner
    var runIndexFolder: TaskIndexRunner
    var runAddFolder: TaskIndexRunner
    var runRemoveFolder: TaskRemoveFolderRunner
    var resolveIndexAllFolders: (() -> [URL])?
    var onCancelQueuedAddFolder: ((URL) -> Void)?
    var onCompleteFileStatusTask: ((Int64) -> Void)?
    private weak var ankiExportSettings: SettingsStore?
    /// The running tasks by record id, at most one per category.
    private var runningTasks: [Int64: Task<Void, Never>] = [:]
    /// Tasks the reader removed while they were running. The running task ends
    /// on whatever error the cancellation produced, and this is how the outcome
    /// is recorded as the removal it actually was.
    private var cancelledTaskIDs: Set<Int64> = []
    private var lastHistoryChangedAt: Date = .distantPast

    nonisolated static let ankiExportRunner: TaskExportRunner = { items, options, destinationURL, onItemExported in
        _ = try await AnkiPackageExporter.export(
            items: items,
            options: options,
            to: destinationURL,
            onProgress: onItemExported
        )
    }

    init(
        database: TaskRecordDatabase?,
        runExport: @escaping TaskExportRunner = TaskQueueStore.ankiExportRunner,
        runRename: @escaping TaskRenameRunner = { _, _ in
            throw LibraryRenameError.databaseUpdateFailed("The rename runner is not configured.")
        },
        runIndex: @escaping TaskIndexRunner = { _, _ in
            throw LibraryRenameError.databaseUpdateFailed("The index runner is not configured.")
        },
        runIndexFolder: TaskIndexRunner? = nil,
        runAddFolder: @escaping TaskIndexRunner = { _, _ in
            throw LibraryRenameError.databaseUpdateFailed("The add folder runner is not configured.")
        },
        runRemoveFolder: @escaping TaskRemoveFolderRunner = { _ in
            throw LibraryRenameError.databaseUpdateFailed("The remove folder runner is not configured.")
        }
    ) {
        self.database = database
        self.runExport = runExport
        self.runRename = runRename
        self.runIndex = runIndex
        self.runIndexFolder = runIndexFolder ?? runIndex
        self.runAddFolder = runAddFolder
        self.runRemoveFolder = runRemoveFolder
    }

    deinit {
        writeQueue.sync {}
    }

    /// Reads the history, after closing out whatever the previous launch left
    /// open. See `TaskRecordDatabase.markUnfinishedTasksIncomplete`. Answers
    /// the folders of the Add Folder tasks it closed out, whose indexed content
    /// has to be taken back the way a removed one's is.
    @discardableResult
    func loadPersistedRecords() -> [URL] {
        guard let database else {
            return []
        }

        do {
            let unfinishedFolderAdditions = try database.records()
                .filter { $0.kind == .addFolder && ($0.state == .running || $0.state == .queued) }
                .compactMap { $0.oldPaths.first.map { URL.fromMediaPath($0) } }
            try database.markUnfinishedTasksIncomplete(
                message: TaskErrorCodec.interruptedPayload
            )
            let records = try database.records()
            completed = records.filter { $0.state == .completed }
            incomplete = records.filter { $0.state == .incomplete }
            if lastCompletedFileStatusTaskID == nil {
                lastCompletedFileStatusTaskID = completed.first(where: { $0.kind.isFileStatusTask })?.id
            }
            return unfinishedFolderAdditions
        } catch {
            AppLogger.shared.error(
                .database,
                "Failed to read task records",
                details: "error=\"\(error.localizedDescription)\""
            )
            return []
        }
    }

    // MARK: - Queue

    func enqueueAnkiExport(
        items: [AnkiExportItem],
        options: AnkiExportOptions,
        destinationURL: URL
    ) {
        guard !items.isEmpty, let database else {
            return
        }

        do {
            let record = try database.insertQueuedTask(
                kind: .ankiExport,
                fileName: destinationURL.lastPathComponent,
                folderPath: destinationURL.deletingLastPathComponent().path,
                itemCount: items.count
            )
            current.append(
                TaskQueueEntry(
                    record: record,
                    work: .ankiExport(items: items, options: options, destinationURL: destinationURL),
                    progress: TaskProgressModel()
                )
            )
            AppLogger.shared.info(
                .export,
                "Anki export task queued",
                details: "id=\(record.id) file=\"\(record.fileName)\" cards=\(items.count)"
            )
            startEligibleTasks()
        } catch {
            AppLogger.shared.error(
                .export,
                "Failed to queue Anki export",
                details: "file=\"\(destinationURL.lastPathComponent)\" error=\"\(error.localizedDescription)\""
            )
        }
    }

    /// Starts a rename. The paths are what the reader saw when they asked;
    /// the conflict check reads the disk and the database again when the task
    /// actually starts.
    @discardableResult
    func enqueueRename(
        _ request: LibraryRenameRequest,
        oldPaths: [String],
        newPaths: [String]
    ) -> Bool {
        let kind: TaskRecordKind
        let fileName: String
        switch request {
        case .folder(_, let newName):
            kind = .renameFolder
            fileName = newName
        case .fileGroup(_, let newBaseName):
            kind = .renameFiles
            fileName = newBaseName
        }
        return enqueueLibraryTask(
            kind: kind,
            fileName: fileName,
            itemCount: oldPaths.count,
            oldPaths: oldPaths,
            newPaths: newPaths,
            work: .rename(request)
        )
    }

    /// Starts Index All, resolving the current library root representatives when
    /// the task transitions to running.
    @discardableResult
    func enqueueIndexAll() -> Bool {
        enqueueLibraryTask(
            kind: .index,
            fileName: "",
            itemCount: 0,
            oldPaths: [],
            work: .index
        )
    }

    /// Starts Index This Folder over one root folder. The count it will show is
    /// only known once it has run, so the record starts at zero.
    @discardableResult
    func enqueueIndexFolder(_ folder: URL) -> Bool {
        let normalized = folder.standardizedMediaURL
        return enqueueLibraryTask(
            kind: .index,
            fileName: IndexingStore.displayName(for: normalized),
            itemCount: 0,
            oldPaths: [normalized.mediaPath],
            work: .indexFolder(normalized)
        )
    }

    @discardableResult
    func enqueueAddFolder(_ folder: URL) -> Bool {
        enqueueAddFolders([folder])
    }

    @discardableResult
    func enqueueAddFolders(_ folders: [URL]) -> Bool {
        guard !folders.isEmpty, let database, !hasLibraryTask else {
            return false
        }

        do {
            for folder in folders {
                let normalized = folder.standardizedMediaURL
                let record = try database.insertQueuedTask(
                    kind: .addFolder,
                    fileName: IndexingStore.displayName(for: normalized),
                    folderPath: "",
                    itemCount: 0,
                    oldPaths: [normalized.mediaPath],
                    newPaths: []
                )
                current.append(
                    TaskQueueEntry(
                        record: record,
                        work: .addFolder(normalized),
                        progress: TaskProgressModel()
                    )
                )
                AppLogger.shared.info(
                    .task,
                    "Task queued",
                    details: "id=\(record.id) kind=\(record.kind.rawValue) target=\"\(record.fileName)\""
                )
            }
            startEligibleTasks()
            return true
        } catch {
            AppLogger.shared.error(
                .task,
                "Failed to queue task",
                details: "kind=\(TaskRecordKind.addFolder.rawValue) error=\"\(error.localizedDescription)\""
            )
            return false
        }
    }

    @discardableResult
    func enqueueRemoveFolder(_ folder: URL) -> Bool {
        enqueueLibraryTask(
            kind: .removeFolder,
            fileName: IndexingStore.displayName(for: folder),
            itemCount: 0,
            oldPaths: [folder.mediaPath],
            work: .removeFolder(folder)
        )
    }

    /// A library task is only taken while no other exists, so it starts at
    /// once. This is the rule; the File page's disabled controls only show it.
    private func enqueueLibraryTask(
        kind: TaskRecordKind,
        fileName: String = "",
        itemCount: Int,
        oldPaths: [String],
        newPaths: [String] = [],
        work: TaskWork
    ) -> Bool {
        guard let database, !hasLibraryTask else {
            return false
        }

        do {
            let record = try database.insertQueuedTask(
                kind: kind,
                fileName: fileName,
                folderPath: "",
                itemCount: itemCount,
                oldPaths: oldPaths,
                newPaths: newPaths
            )
            current.append(
                TaskQueueEntry(
                    record: record,
                    work: work,
                    progress: TaskProgressModel()
                )
            )
            AppLogger.shared.info(
                .task,
                "Task queued",
                details: "id=\(record.id) kind=\(record.kind.rawValue) target=\"\(record.fileName)\" items=\(itemCount)"
            )
            startEligibleTasks()
            return true
        } catch {
            AppLogger.shared.error(
                .task,
                "Failed to queue task",
                details: "kind=\(kind.rawValue) error=\"\(error.localizedDescription)\""
            )
            return false
        }
    }

    /// Takes a task out of Current. A running export, Index or Add Folder is
    /// cancelled first and recorded when it actually stops; a queued task never
    /// started, so it moves straight across. A running rename or folder removal
    /// is not removable; see `canBeRemovedWhileRunning`.
    func removeCurrentTask(id: Int64) {
        guard let entry = current.first(where: { $0.id == id }) else {
            return
        }

        guard entry.record.state == .running else {
            if case .addFolder(let folder) = entry.work {
                onCancelQueuedAddFolder?(folder)
            }
            moveToHistory(
                id: id,
                state: .incomplete,
                errorMessage: TaskErrorCodec.cancelledPayload
            )
            return
        }

        guard entry.canBeRemovedWhileRunning else {
            return
        }
        cancelledTaskIDs.insert(id)
        runningTasks[id]?.cancel()
    }

    func deleteRecord(id: Int64) {
        if detailTaskID == id {
            detailTaskID = nil
        }
        completed.removeAll { $0.id == id }
        incomplete.removeAll { $0.id == id }
        let database = self.database
        writeQueue.async {
            do {
                try database?.deleteRecord(id: id)
            } catch {
                AppLogger.shared.error(
                    .database,
                    "Failed to delete task record",
                    details: "id=\(id) error=\"\(error.localizedDescription)\""
                )
            }
        }
    }

    // MARK: - Panel

    func openPanel() {
        let targetTab = preferredOpeningTab()
        isPanelOpen = true
        if selectedTab != targetTab {
            selectedTab = targetTab
        } else {
            markTabReadIfNeeded(targetTab)
        }
    }

    func closePanel() {
        detailTaskID = nil
        isPanelOpen = false
    }

    private func markTabReadIfNeeded(_ tab: TaskQueueTab) {
        switch tab {
        case .current:
            return
        case .completed:
            guard completed.contains(where: \.isUnread) else { return }
            completed = completed.map { $0.isUnread ? $0.withUnread(false) : $0 }
            markRecordsRead(in: .completed)
        case .incomplete:
            guard incomplete.contains(where: \.isUnread) else { return }
            incomplete = incomplete.map { $0.isUnread ? $0.withUnread(false) : $0 }
            markRecordsRead(in: .incomplete)
        }
    }

    private func markRecordsRead(in state: TaskRecordState) {
        let database = self.database
        writeQueue.async {
            do {
                try database?.markRecordsRead(in: state)
            } catch {
                AppLogger.shared.error(
                    .database,
                    "Failed to mark task records read",
                    details: "state=\(state.rawValue) error=\"\(error.localizedDescription)\""
                )
            }
        }
    }

    func openTaskDetail(id: Int64) {
        guard taskDetailSnapshot(for: id) != nil else {
            return
        }
        detailTaskID = id
    }

    func closeTaskDetail() {
        detailTaskID = nil
    }

    func taskDetailSnapshot(for id: Int64) -> (record: TaskRecord, progress: TaskProgressModel?)? {
        if let entry = current.first(where: { $0.id == id }) {
            return (entry.record, entry.progress)
        }
        if let record = completed.first(where: { $0.id == id }) {
            return (record, nil)
        }
        if let record = incomplete.first(where: { $0.id == id }) {
            return (record, nil)
        }
        return nil
    }

    // MARK: - Running

    /// Starts every queued task whose category is free, oldest first. Called
    /// on every enqueue and every finish, so this is the only place that
    /// decides a task may run.
    private func startEligibleTasks() {
        var busyCategories = Set(
            current
                .filter { $0.record.state == .running }
                .map(\.category)
        )
        var startableIDs: [Int64] = []

        for entry in current
        where entry.record.state == .queued && !busyCategories.contains(entry.category) {
            busyCategories.insert(entry.category)
            startableIDs.append(entry.id)
        }

        for id in startableIDs {
            start(id: id)
        }
    }

    private func start(id: Int64) {
        guard let index = current.firstIndex(where: { $0.id == id }),
              current[index].record.state == .queued
        else {
            return
        }

        let entry = current[index]
        let resolvedIndexAllFolders: [URL]?
        let lockedOldPaths: [String]?
        if case .index = entry.work {
            let folders = (resolveIndexAllFolders?() ?? []).map(\.standardizedMediaURL)
            resolvedIndexAllFolders = folders
            lockedOldPaths = folders.map(\.mediaPath)
        } else {
            resolvedIndexAllFolders = nil
            lockedOldPaths = nil
        }

        setState(.running, at: index, oldPaths: lockedOldPaths)
        let startedEntry = current[index]
        if startedEntry.record.kind.isFileStatusTask {
            activeFileStatusTaskID = startedEntry.id
        }
        let logCategory: AppLogCategory = startedEntry.record.kind == .ankiExport ? .export : .task
        AppLogger.shared.info(
            logCategory,
            "Task started",
            details: "id=\(startedEntry.id) kind=\(startedEntry.record.kind.rawValue) target=\"\(startedEntry.record.fileName)\""
        )

        switch startedEntry.work {
        case .ankiExport(let items, let options, let destinationURL):
            // A rename moving these files would pull them out from under the
            // export halfway through.
            guard !runningRenameUses(items) else {
                refuse(id: startedEntry.id, reason: AnkiExportRefusal.renameRunning)
                return
            }
            let progress = startedEntry.progress
            let runExport = runExport
            let progressBox = ExportProgressBox()
            run(id: startedEntry.id) {
                try await runExport(items, options, destinationURL) { exportProgress in
                    progressBox.store(exportProgress)
                    Task { @MainActor in
                        progress.exportedCount = exportProgress.succeededCount
                        progress.failedCount = exportProgress.failedCount
                    }
                }
                let finalProgress = progressBox.load()
                await MainActor.run {
                    progress.exportedCount = finalProgress.succeededCount
                    progress.failedCount = finalProgress.failedCount
                }
                return nil
            }
        case .rename(let request):
            let progress = startedEntry.progress
            let runRename = runRename
            run(id: startedEntry.id) {
                try await runRename(request) { stage in
                    Task { @MainActor in
                        progress.renameStage = stage
                    }
                }
                return nil
            }
        case .index:
            let folders = resolvedIndexAllFolders ?? []
            if folders.isEmpty {
                run(id: startedEntry.id) { .zero }
            } else {
                runIndexing(startedEntry, folders: folders, runner: runIndex)
            }
        case .indexFolder(let folder):
            runIndexing(startedEntry, folders: [folder], runner: runIndexFolder)
        case .addFolder(let folder):
            runIndexing(startedEntry, folders: [folder], runner: runAddFolder)
        case .removeFolder(let folder):
            let runRemoveFolder = runRemoveFolder
            run(id: startedEntry.id) {
                try await runRemoveFolder(folder)
                return nil
            }
        }
    }

    private func runIndexing(
        _ entry: TaskQueueEntry,
        folders: [URL],
        runner: @escaping TaskIndexRunner
    ) {
        let progress = entry.progress
        run(id: entry.id) {
            try await runner(folders) { indexProgress in
                Task { @MainActor in
                    progress.indexProgress = indexProgress
                }
            }
        }
    }

    /// Runs a task's work and records how it ended. Indexing tasks answer their
    /// in-library video and subtitle counts.
    private func run(id: Int64, work: @escaping @Sendable () async throws -> TaskIndexResult?) {
        runningTasks[id] = Task { [weak self] in
            var failure: String?
            var mediaCounts: TaskIndexResult?
            do {
                #if DEBUG
                do {
                    try await Self.waitForDebugTaskDelay()
                } catch {
                    if let entry = self?.current.first(where: { $0.id == id }),
                       case .addFolder(let folder) = entry.work {
                        self?.onCancelQueuedAddFolder?(folder)
                    }
                    throw error
                }
                #endif
                mediaCounts = try await work()
            } catch {
                failure = TaskErrorCodec.encoded(for: error)
            }
            self?.finishRunningTask(id: id, failure: failure, mediaCounts: mediaCounts)
        }
    }

    #if DEBUG
    /// Waits the seconds in `CUESEEKER_DEBUG_TASK_DELAY_SECONDS` once a task is
    /// running so edge-case interactions can be accepted in the App without
    /// touching Release builds or unstarted/refused tasks.
    nonisolated static func waitForDebugTaskDelay(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) async throws {
        if let seconds = environment["CUESEEKER_DEBUG_TASK_DELAY_SECONDS"]
            .flatMap({ Double($0.trimmingCharacters(in: .whitespacesAndNewlines)) }),
           seconds.isFinite,
           seconds > 0 {
            try await Task.sleep(nanoseconds: UInt64(min(seconds, 86_400) * 1_000_000_000))
        }
    }
    #endif

    /// Recorded on the next turn rather than here, so a refusal reaches the
    /// same path a task that failed at once would.
    private func refuse(id: Int64, reason: Error) {
        runningTasks[id] = Task { [weak self] in
            self?.finishRunningTask(id: id, failure: TaskErrorCodec.encoded(for: reason))
        }
    }

    private func runningRenameUses(_ items: [AnkiExportItem]) -> Bool {
        current.contains { entry in
            guard entry.record.state == .running,
                  case .rename(let request) = entry.work
            else {
                return false
            }
            return items.contains { request.involves(videoPath: $0.videoPath) }
        }
    }

    private func finishRunningTask(id: Int64, failure: String?, mediaCounts: TaskIndexResult? = nil) {
        defer { runningTasks[id] = nil }
        let entrySnapshot = current.first(where: { $0.id == id })
        let isFileStatusTask = entrySnapshot?.record.kind.isFileStatusTask == true
        if activeFileStatusTaskID == id {
            activeFileStatusTaskID = nil
        }

        if let mediaCounts, let index = current.firstIndex(where: { $0.id == id }) {
            current[index].record = current[index].record.withMediaCounts(
                folderCount: mediaCounts.folderCount,
                videoCount: mediaCounts.videoCount,
                itemCount: mediaCounts.subtitleCount
            )
            let database = self.database
            writeQueue.async {
                do {
                    try database?.updateMediaCounts(
                        id: id,
                        folderCount: mediaCounts.folderCount,
                        videoCount: mediaCounts.videoCount,
                        itemCount: mediaCounts.subtitleCount
                    )
                } catch {
                    AppLogger.shared.error(
                        .database,
                        "Failed to update task media counts",
                        details: "id=\(id) error=\"\(error.localizedDescription)\""
                    )
                }
            }
        }

        if failure == nil,
           cancelledTaskIDs.contains(id) == false,
           let index = current.firstIndex(where: { $0.id == id }),
           current[index].record.kind == .ankiExport {
            let failedCount = current[index].progress.failedCount
            current[index].record = current[index].record.withFailedCount(failedCount)
            let database = self.database
            writeQueue.async {
                do {
                    try database?.updateFailedCount(id: id, to: failedCount)
                } catch {
                    AppLogger.shared.error(
                        .database,
                        "Failed to update task failed count",
                        details: "id=\(id) error=\"\(error.localizedDescription)\""
                    )
                }
            }
        }

        let kindLabel = entrySnapshot?.record.kind.rawValue ?? "unknown"
        let targetName = entrySnapshot?.record.fileName ?? ""
        let resolvedItems = mediaCounts?.subtitleCount ?? entrySnapshot?.record.itemCount ?? 0
        let logCategory: AppLogCategory = entrySnapshot?.record.kind == .ankiExport ? .export : .task
        let elapsedMs = entrySnapshot.map {
            max(0, Date().timeIntervalSince($0.record.startedAt ?? $0.record.createdAt) * 1000.0)
        } ?? 0

        if cancelledTaskIDs.remove(id) != nil {
            // Whatever the task threw on the way down, the reader removed it;
            // that is what the record has to say.
            AppLogger.shared.warn(
                logCategory,
                "Task cancelled",
                details: "id=\(id) kind=\(kindLabel) target=\"\(targetName)\" elapsed_ms=\(String(format: "%.1f", elapsedMs))"
            )
            moveToHistory(
                id: id,
                state: .incomplete,
                errorMessage: TaskErrorCodec.cancelledPayload
            )
        } else if let failure {
            if isFileStatusTask {
                lastFileStatusNoticeTaskID = id
            }
            let logError = TaskErrorCodec.englishText(for: failure)
            AppLogger.shared.error(
                logCategory,
                "Task failed",
                details: "id=\(id) kind=\(kindLabel) target=\"\(targetName)\" elapsed_ms=\(String(format: "%.1f", elapsedMs)) error=\"\(logError)\""
            )
            moveToHistory(id: id, state: .incomplete, errorMessage: failure)
        } else {
            if isFileStatusTask {
                lastFileStatusNoticeTaskID = id
                lastCompletedFileStatusTaskID = id
                onCompleteFileStatusTask?(id)
            }
            AppLogger.shared.info(
                logCategory,
                "Task completed",
                details: "id=\(id) kind=\(kindLabel) target=\"\(targetName)\" items=\(resolvedItems) elapsed_ms=\(String(format: "%.1f", elapsedMs))"
            )
            moveToHistory(id: id, state: .completed, errorMessage: nil)
        }

        startEligibleTasks()
    }

    /// Waits until nothing is running. For tests, which drive the queue
    /// directly and have to know when its work is over.
    func waitUntilIdle() async {
        while let task = runningTasks.values.first {
            await task.value
        }
        await withCheckedContinuation { continuation in
            writeQueue.async {
                continuation.resume()
            }
        }
    }

    private func moveToHistory(
        id: Int64,
        state: TaskRecordState,
        errorMessage: String?
    ) {
        guard let index = current.firstIndex(where: { $0.id == id }) else {
            return
        }

        let changedAt = max(Date(), lastHistoryChangedAt.addingTimeInterval(0.001))
        lastHistoryChangedAt = changedAt
        let targetTab: TaskQueueTab = state == .completed ? .completed : .incomplete
        let isUnread = !(isPanelOpen && selectedTab == targetTab)
        let record = current[index].record.withState(
            state,
            errorMessage: errorMessage,
            changedAt: changedAt,
            isUnread: isUnread
        )
        current.remove(at: index)

        if state == .completed {
            completed.insert(record, at: 0)
        } else {
            incomplete.insert(record, at: 0)
        }

        write(
            id: id,
            state: state,
            errorMessage: errorMessage,
            changedAt: changedAt,
            isUnread: isUnread
        )
    }

    private func setState(
        _ state: TaskRecordState,
        at index: Int,
        oldPaths: [String]? = nil
    ) {
        let changedAt = Date()
        var updated = current[index].record.withState(
            state,
            errorMessage: current[index].record.errorMessage,
            changedAt: changedAt
        )
        if let oldPaths {
            updated = updated.withOldPaths(oldPaths)
        }
        current[index].record = updated
        write(
            id: updated.id,
            state: state,
            errorMessage: updated.errorMessage,
            changedAt: changedAt,
            oldPaths: oldPaths
        )
    }

    private func write(
        id: Int64,
        state: TaskRecordState,
        errorMessage: String?,
        changedAt: Date,
        isUnread: Bool? = nil,
        oldPaths: [String]? = nil
    ) {
        let database = self.database
        writeQueue.async {
            do {
                try database?.updateState(
                    id: id,
                    to: state,
                    errorMessage: errorMessage,
                    changedAt: changedAt,
                    isUnread: isUnread,
                    oldPaths: oldPaths
                )
            } catch {
                AppLogger.shared.error(
                    .database,
                    "Failed to update task record",
                    details: "id=\(id) state=\(state.rawValue) error=\"\(error.localizedDescription)\""
                )
            }
        }
    }
}

extension TaskRecord {
    var icon: AppIcon {
        switch kind {
        case .ankiExport:
            return .ankiStar
        case .renameFolder, .renameFiles:
            return .pencilSimple
        case .index:
            return .arrowClockwise
        case .addFolder:
            return .folderPlus
        case .removeFolder:
            return .folderMinus
        }
    }

    var displayTitle: String {
        "\(titleActionPrefix)\(titleTargetName)"
    }

    private static func cardCountText(_ count: Int) -> String {
        count == 1 ? L("task.card_count.one") : L("task.card_count.other", count)
    }

    var queuedSummaryText: String {
        switch kind {
        case .ankiExport:
            return "\(L("task.status.queued"))  \(Self.cardCountText(itemCount))"
        case .renameFolder, .renameFiles, .index, .addFolder, .removeFolder:
            return L("task.status.queued")
        }
    }

    var historySubtitleText: String {
        let time = tableSandboxExcerptDateAddedDisplayText(for: stateChangedAt)
        switch kind {
        case .ankiExport:
            let displayedCardCount = state == .completed ? ankiSucceededCount : itemCount
            return "\(Self.cardCountText(displayedCardCount))  \(time)"
        case .renameFolder, .index, .addFolder, .removeFolder:
            return time
        case .renameFiles:
            return "\(L("task.files_count", itemCount))  \(time)"
        }
    }

    var titleActionPrefix: String {
        switch kind {
        case .ankiExport:
            return L("task.title.anki_export")
        case .renameFolder:
            return L("task.title.rename_folder")
        case .renameFiles:
            return L("task.title.rename_files")
        case .index:
            return fileName.isEmpty ? L("task.title.index") : L("task.title.index_folder")
        case .addFolder:
            return L("task.title.add_folder")
        case .removeFolder:
            return L("task.title.remove")
        }
    }

    var titleTargetName: String {
        switch kind {
        case .ankiExport:
            return fileName
        case .renameFolder:
            if !fileName.isEmpty {
                return fileName
            }
            return LibraryRenamer.lastPathComponent(of: newPaths.first ?? "")
        case .renameFiles:
            if !fileName.isEmpty {
                return fileName
            }
            return (LibraryRenamer.lastPathComponent(of: newPaths.first ?? "") as NSString).deletingPathExtension
        case .index:
            return fileName
        case .addFolder, .removeFolder:
            if !fileName.isEmpty {
                return fileName
            }
            return IndexingStore.displayName(for: URL.fromMediaPath(oldPaths.first ?? ""))
        }
    }

    var typeTitle: String {
        switch kind {
        case .ankiExport:
            return L("task.name.anki_export")
        case .renameFolder:
            return L("rename.folder")
        case .renameFiles:
            return L("rename.files")
        case .index:
            return fileName.isEmpty ? L("task.title.index") : L("task.name.index")
        case .addFolder:
            return L("task.name.add_folder")
        case .removeFolder:
            return L("task.name.remove_folder")
        }
    }

    var statusDetailText: String {
        switch state {
        case .running:
            return L("task_detail.status.in_progress")
        case .queued:
            return L("task_detail.status.queued")
        case .completed:
            return L("task_detail.status.completed")
        case .incomplete:
            return L("task_detail.status.incomplete")
        }
    }

    var renameFilesLocation: String {
        if !folderPath.isEmpty {
            return folderPath
        }
        if let firstOldPath = oldPaths.first, !firstOldPath.isEmpty {
            return LibraryRenamer.parentPath(of: firstOldPath)
        }
        return "-"
    }

    var removeConfirmationMessage: String {
        switch kind {
        case .ankiExport:
            return L("task.confirm.remove.message", fileName)
        case .index:
            return L("task.confirm.remove.index")
        case .addFolder:
            return L("task.confirm.remove.add_folder", fileName)
        case .renameFolder, .renameFiles, .removeFolder:
            return ""
        }
    }

    var deleteConfirmationMessage: String {
        kind == .ankiExport
            ? L("task.confirm.delete.message", fileName)
            : L("task.confirm.delete.other")
    }

    @MainActor
    func runningStageText(progress: TaskProgressModel) -> String {
        switch kind {
        case .ankiExport:
            return itemCount == 1
                ? L("task.progress.exported.one", progress.exportedCount, progress.failedCount)
                : L("task.progress.exported.other", progress.exportedCount, itemCount, progress.failedCount)
        case .renameFolder, .renameFiles:
            return progress.renameStage.label
        case .index, .addFolder:
            return progress.indexProgress.label
        case .removeFolder:
            return L("task.progress.removing")
        }
    }

    @MainActor
    func runningProgressFraction(progress: TaskProgressModel) -> Double {
        switch kind {
        case .ankiExport:
            guard itemCount > 0 else { return 0 }
            return min(1, Double(progress.exportedCount + progress.failedCount) / Double(itemCount))
        case .renameFolder, .renameFiles:
            return progress.renameStage.fraction
        case .index, .addFolder:
            return progress.indexProgress.fraction
        case .removeFolder:
            return 0
        }
    }
}

@MainActor
extension TaskQueueStore {
    func configureAnkiExport(
        settings: SettingsStore,
        libraryDatabase: @escaping @MainActor () -> LibraryDatabase?,
        cueContentDatabase: @escaping @MainActor () -> CueContentDatabase?
    ) {
        ankiExportSettings = settings
        runExport = { items, options, destinationURL, onItemExported in
            let (resolvedLibraryDatabase, resolvedCueContentDatabase) = await MainActor.run {
                (libraryDatabase(), cueContentDatabase())
            }
            let resolvedItems = AnkiPackageExporter.resolveDefaultAudioTracks(
                in: items,
                using: resolvedLibraryDatabase,
                cueContentDatabase: resolvedCueContentDatabase
            )
            try await TaskQueueStore.ankiExportRunner(
                resolvedItems,
                options,
                destinationURL,
                onItemExported
            )
        }
    }

    func exportSearchResultsToAnki(_ selection: [(result: SubtitleSearchResult, row: SubtitleTableRow)]) {
        openAnkiExportDialog(selection.map { result, row in
            AnkiPackageExporter.ankiExportItem(
                for: result,
                row: row,
                deckDisplayTitle: result.displayTitle
            )
        })
    }

    func exportExcerptsToAnki(_ selection: [(excerpt: Excerpt, row: SubtitleTableRow)]) {
        openAnkiExportDialog(selection.map { excerpt, row in
            AnkiPackageExporter.ankiExportItem(
                for: excerpt,
                row: row,
                deckDisplayTitle: excerpt.displayTitle
            )
        })
    }

    /// Opens the dialog on the choices the reader left it with last time.
    private func openAnkiExportDialog(_ items: [AnkiExportItem]) {
        let startedAt = DebugInteractionLatencyProbe.now()
        guard !items.isEmpty else {
            return
        }

        let folderURL = ankiExportFolderURL()
        let settings = ankiExportSettings
        ankiExportSession = AnkiExportSession(
            items: items,
            options: settings?.ankiExportOptions ?? AnkiExportOptions(),
            folderURL: folderURL,
            onOptionsChange: { [weak settings] options in
                settings?.ankiExportOptions = options
            }
        )
        DebugInteractionLatencyProbe.beginDialogOpen(
            dialogID: "anki_export",
            trigger: "open_anki_export",
            startedAt: startedAt,
            syncPrepFinishedAt: DebugInteractionLatencyProbe.now()
        )
    }

    /// The folder last chosen, or Downloads when none was or it is gone.
    private func ankiExportFolderURL() -> URL {
        var isDirectory: ObjCBool = false
        guard let path = ankiExportSettings?.ankiExportFolderPath,
              FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
              isDirectory.boolValue
        else {
            return URL.downloadsDirectory
        }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    func closeAnkiExportDialog() {
        ankiExportSession = nil
    }

    func beginChoosingAnkiExportFolder(_ session: AnkiExportSession) {
        let startedAt = DebugInteractionLatencyProbe.now()
        guard ankiExportSession?.id == session.id else {
            return
        }

        let panel = NSOpenPanel()
        panel.title = L("anki_export.choose_folder")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.directoryURL = session.folderURL
        let panelPresentedAt = DebugInteractionLatencyProbe.now()

        let completion: (NSApplication.ModalResponse) -> Void = { [weak self, weak session] response in
            DebugInteractionLatencyProbe.recordSystemFilePanel(
                panelType: "NSOpenPanel",
                trigger: "anki_export_choose_folder",
                mode: "sheet_or_modal",
                startedAt: startedAt,
                panelPresentedAt: panelPresentedAt,
                didSelect: response == .OK
            )
            guard let self,
                  let session,
                  response == .OK,
                  let folderURL = panel.url,
                  self.ankiExportSession?.id == session.id
            else {
                return
            }
            session.folderURL = folderURL
            self.ankiExportSettings?.ankiExportFolderPath = folderURL.path
        }

        SystemSheetPresentation.presentFilePanel(panel, completionHandler: completion)
    }

    /// Queues the export. A file already at the destination is replaced only
    /// once the reader says so in the system's own warning.
    func confirmAnkiExport(_ session: AnkiExportSession) {
        guard ankiExportSession?.id == session.id else {
            return
        }
        guard session.validate() else {
            return
        }

        let destinationURL = session.destinationURL
        guard FileManager.default.fileExists(atPath: destinationURL.path) else {
            enqueueAnkiExport(session, to: destinationURL)
            return
        }

        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = L("anki_export.replace.title", destinationURL.lastPathComponent)
        alert.informativeText = L(
            "anki_export.replace.message",
            FileManager.default.displayName(atPath: session.folderURL.path)
        )
        // Added first, so it stands on the right; Return does not press it, so
        // no key replaces a file by accident.
        let replaceButton = alert.addButton(withTitle: L("anki_export.replace.confirm"))
        replaceButton.hasDestructiveAction = true
        replaceButton.keyEquivalent = ""
        let cancelButton = alert.addButton(withTitle: L("common.cancel"))
        cancelButton.keyEquivalent = "\u{1b}"

        let completion: (NSApplication.ModalResponse) -> Void = { [weak self, weak session] response in
            guard let self, let session, response == .alertFirstButtonReturn else {
                return
            }
            self.enqueueAnkiExport(session, to: destinationURL)
        }

        SystemSheetPresentation.presentAlert(alert, completionHandler: completion)
    }

    private func enqueueAnkiExport(_ session: AnkiExportSession, to destinationURL: URL) {
        guard ankiExportSession?.id == session.id else {
            return
        }

        ankiExportSettings?.ankiExportFolderPath = session.folderURL.path
        ankiExportSession = nil
        enqueueAnkiExport(
            items: session.items,
            options: session.options,
            destinationURL: destinationURL
        )
    }
}
