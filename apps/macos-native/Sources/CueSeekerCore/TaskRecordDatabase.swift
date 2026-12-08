import Foundation

/// Where a task sits. `running` and `queued` are what the Current tab shows;
/// the other two are the history the Completed and Incomplete tabs show.
public enum TaskRecordState: String, Sendable, CaseIterable {
    case running
    case queued
    case completed
    case incomplete
}

/// The work a task performs.
public enum TaskRecordKind: String, Sendable {
    case ankiExport = "anki_export"
    case renameFolder = "rename_folder"
    case renameFiles = "rename_files"
    case index
    case addFolder = "add_folder"
    case removeFolder = "remove_folder"
}

public struct TaskRecord: Identifiable, Equatable, Sendable {
    public let id: Int64
    public let kind: TaskRecordKind
    public let fileName: String
    public let folderPath: String
    public let itemCount: Int
    public let folderCount: Int
    public let videoCount: Int
    public let failedCount: Int
    public let state: TaskRecordState
    public let errorMessage: String?
    public let createdAt: Date
    /// When the task entered the `.running` state, or `nil` while still queued
    /// or if cancelled before it ever began running.
    public let startedAt: Date?
    /// When the task entered the state it is in. The history tabs show it.
    public let stateChangedAt: Date
    /// What a rename task moves, as absolute paths before and after; the
    /// folders an Index, Add Folder or Remove Folder works on. Empty for an
    /// export.
    public let oldPaths: [String]
    public let newPaths: [String]
    public let isUnread: Bool

    public init(
        id: Int64,
        kind: TaskRecordKind,
        fileName: String,
        folderPath: String,
        itemCount: Int,
        folderCount: Int = 0,
        videoCount: Int = 0,
        failedCount: Int = 0,
        state: TaskRecordState,
        errorMessage: String?,
        createdAt: Date,
        startedAt: Date? = nil,
        stateChangedAt: Date,
        oldPaths: [String] = [],
        newPaths: [String] = [],
        isUnread: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.fileName = fileName
        self.folderPath = folderPath
        self.itemCount = itemCount
        self.folderCount = folderCount
        self.videoCount = videoCount
        self.failedCount = failedCount
        self.state = state
        self.errorMessage = errorMessage
        self.createdAt = createdAt
        self.startedAt = startedAt
        self.stateChangedAt = stateChangedAt
        self.oldPaths = oldPaths
        self.newPaths = newPaths
        self.isUnread = isUnread
    }

    public var ankiSucceededCount: Int {
        guard state != .incomplete else {
            return 0
        }
        return max(0, itemCount - ankiFailedCount)
    }

    public var ankiFailedCount: Int {
        guard state != .incomplete else {
            return max(0, itemCount)
        }
        return max(0, min(failedCount, max(0, itemCount)))
    }

    public func withMediaCounts(folderCount: Int = 0, videoCount: Int, itemCount: Int) -> TaskRecord {
        TaskRecord(
            id: id,
            kind: kind,
            fileName: fileName,
            folderPath: folderPath,
            itemCount: itemCount,
            folderCount: folderCount,
            videoCount: videoCount,
            failedCount: failedCount,
            state: state,
            errorMessage: errorMessage,
            createdAt: createdAt,
            startedAt: startedAt,
            stateChangedAt: stateChangedAt,
            oldPaths: oldPaths,
            newPaths: newPaths,
            isUnread: isUnread
        )
    }

    public func withOldPaths(_ oldPaths: [String]) -> TaskRecord {
        TaskRecord(
            id: id,
            kind: kind,
            fileName: fileName,
            folderPath: folderPath,
            itemCount: itemCount,
            folderCount: folderCount,
            videoCount: videoCount,
            failedCount: failedCount,
            state: state,
            errorMessage: errorMessage,
            createdAt: createdAt,
            startedAt: startedAt,
            stateChangedAt: stateChangedAt,
            oldPaths: oldPaths,
            newPaths: newPaths,
            isUnread: isUnread
        )
    }

    public func withFailedCount(_ failedCount: Int) -> TaskRecord {
        TaskRecord(
            id: id,
            kind: kind,
            fileName: fileName,
            folderPath: folderPath,
            itemCount: itemCount,
            folderCount: folderCount,
            videoCount: videoCount,
            failedCount: failedCount,
            state: state,
            errorMessage: errorMessage,
            createdAt: createdAt,
            startedAt: startedAt,
            stateChangedAt: stateChangedAt,
            oldPaths: oldPaths,
            newPaths: newPaths,
            isUnread: isUnread
        )
    }

    public func withState(
        _ state: TaskRecordState,
        errorMessage: String?,
        changedAt: Date,
        isUnread: Bool? = nil,
        oldPaths: [String]? = nil
    ) -> TaskRecord {
        TaskRecord(
            id: id,
            kind: kind,
            fileName: fileName,
            folderPath: folderPath,
            itemCount: itemCount,
            folderCount: folderCount,
            videoCount: videoCount,
            failedCount: (kind == .ankiExport && state == .incomplete) ? itemCount : failedCount,
            state: state,
            errorMessage: errorMessage,
            createdAt: createdAt,
            startedAt: state == .running ? (startedAt ?? changedAt) : startedAt,
            stateChangedAt: changedAt,
            oldPaths: oldPaths ?? self.oldPaths,
            newPaths: newPaths,
            isUnread: isUnread ?? self.isUnread
        )
    }

    public func withUnread(_ isUnread: Bool) -> TaskRecord {
        TaskRecord(
            id: id,
            kind: kind,
            fileName: fileName,
            folderPath: folderPath,
            itemCount: itemCount,
            folderCount: folderCount,
            videoCount: videoCount,
            failedCount: failedCount,
            state: state,
            errorMessage: errorMessage,
            createdAt: createdAt,
            startedAt: startedAt,
            stateChangedAt: stateChangedAt,
            oldPaths: oldPaths,
            newPaths: newPaths,
            isUnread: isUnread
        )
    }
}

/// The task queue's durable side.
///
/// Progress is deliberately not stored. It changes once per exported card and
/// means nothing to a later launch, which never resumes a task; writing it
/// would put the database in the path of every progress tick for no answer it
/// could give back. What a later launch does have to answer — that a task
/// existed, what it was writing, and how it ended — is what lives here.
///
/// A running or queued row is therefore a claim by a process that is still
/// alive. If the App never gets to finish that row, the next launch finds it
/// and closes it out; see `markUnfinishedTasksIncomplete`.
public final class TaskRecordDatabase: @unchecked Sendable {
    private static let selectSQL = """
        SELECT id,
               kind,
               file_name,
               folder_path,
               item_count,
               state,
               error_message,
               created_at,
               state_changed_at,
               old_paths,
               new_paths,
               started_at,
               failed_count,
               is_unread,
               video_count,
               folder_count
        FROM task_records
        """

    private let database: SQLiteDatabase

    public init(
        path: URL,
        access: DatabaseConnectionAccess = .readWrite
    ) throws {
        database = try SQLiteDatabase(path: path, access: access)
    }

    /// Every task, newest state change first. One read at launch is enough: the
    /// store keeps the list in memory afterwards and writes through to here.
    public func records() throws -> [TaskRecord] {
        let statement = try database.prepare(
            "\(Self.selectSQL) ORDER BY state_changed_at DESC, id DESC;"
        )
        var records: [TaskRecord] = []
        while try statement.step() {
            if let record = Self.record(from: statement) {
                records.append(record)
            }
        }
        return records.sorted { lhs, rhs in
            if lhs.stateChangedAt != rhs.stateChangedAt {
                return lhs.stateChangedAt > rhs.stateChangedAt
            }
            return lhs.id > rhs.id
        }
    }

    public func insertQueuedTask(
        kind: TaskRecordKind,
        fileName: String,
        folderPath: String,
        itemCount: Int,
        folderCount: Int = 0,
        videoCount: Int = 0,
        oldPaths: [String] = [],
        newPaths: [String] = [],
        createdAt: Date = Date()
    ) throws -> TaskRecord {
        let timestamp = Self.timestamp(from: createdAt)
        let statement = try database.prepare(
            """
            INSERT INTO task_records(
                kind, file_name, folder_path, item_count, folder_count, video_count,
                state, error_message, created_at, state_changed_at,
                old_paths, new_paths
            )
            VALUES (?, ?, ?, ?, ?, ?, ?, NULL, ?, ?, ?, ?);
            """
        )
        try statement.bind(kind.rawValue, at: 1)
        try statement.bind(fileName, at: 2)
        try statement.bind(folderPath, at: 3)
        try statement.bind(itemCount, at: 4)
        try statement.bind(folderCount, at: 5)
        try statement.bind(videoCount, at: 6)
        try statement.bind(TaskRecordState.queued.rawValue, at: 7)
        try statement.bind(timestamp, at: 8)
        try statement.bind(timestamp, at: 9)
        try statement.bind(oldPaths.isEmpty ? nil : oldPaths.joined(separator: "\n"), at: 10)
        try statement.bind(newPaths.isEmpty ? nil : newPaths.joined(separator: "\n"), at: 11)
        try statement.run()

        return TaskRecord(
            id: database.lastInsertRowID(),
            kind: kind,
            fileName: fileName,
            folderPath: folderPath,
            itemCount: itemCount,
            folderCount: folderCount,
            videoCount: videoCount,
            state: .queued,
            errorMessage: nil,
            createdAt: createdAt,
            stateChangedAt: createdAt,
            oldPaths: oldPaths,
            newPaths: newPaths
        )
    }

    private static func paths(from value: String?) -> [String] {
        guard let value, !value.isEmpty else {
            return []
        }
        return value.components(separatedBy: "\n")
    }

    public func updateState(
        id: Int64,
        to state: TaskRecordState,
        errorMessage: String? = nil,
        changedAt: Date = Date(),
        isUnread: Bool? = nil,
        oldPaths: [String]? = nil
    ) throws {
        let statement = try database.prepare(
            """
            UPDATE task_records
            SET state = ?,
                error_message = ?,
                state_changed_at = ?,
                started_at = COALESCE(started_at, ?),
                failed_count = CASE
                    WHEN ? = 'incomplete' AND kind = 'anki_export' THEN item_count
                    ELSE failed_count
                END,
                is_unread = COALESCE(?, is_unread),
                old_paths = CASE
                    WHEN ? = 1 THEN ?
                    ELSE old_paths
                END
            WHERE id = ?;
            """
        )
        let changedTimestamp = Self.timestamp(from: changedAt)
        try statement.bind(state.rawValue, at: 1)
        try statement.bind(errorMessage, at: 2)
        try statement.bind(changedTimestamp, at: 3)
        try statement.bind(state == .running ? changedTimestamp : nil, at: 4)
        try statement.bind(state.rawValue, at: 5)
        try statement.bind(isUnread.map { $0 ? 1 : 0 }, at: 6)
        try statement.bind(oldPaths != nil ? 1 : 0, at: 7)
        try statement.bind(oldPaths.flatMap { $0.isEmpty ? nil : $0.joined(separator: "\n") }, at: 8)
        try statement.bind(id, at: 9)
        try statement.run()
    }

    public func updateMediaCounts(id: Int64, folderCount: Int = 0, videoCount: Int, itemCount: Int) throws {
        let statement = try database.prepare(
            "UPDATE task_records SET folder_count = ?, video_count = ?, item_count = ? WHERE id = ?;"
        )
        try statement.bind(folderCount, at: 1)
        try statement.bind(videoCount, at: 2)
        try statement.bind(itemCount, at: 3)
        try statement.bind(id, at: 4)
        try statement.run()
    }

    public func updateFailedCount(id: Int64, to failedCount: Int) throws {
        let statement = try database.prepare(
            "UPDATE task_records SET failed_count = ? WHERE id = ?;"
        )
        try statement.bind(failedCount, at: 1)
        try statement.bind(id, at: 2)
        try statement.run()
    }

    public func deleteRecord(id: Int64) throws {
        let statement = try database.prepare("DELETE FROM task_records WHERE id = ?;")
        try statement.bind(id, at: 1)
        try statement.run()
    }

    @discardableResult
    public func markRecordsRead(in state: TaskRecordState) throws -> Int {
        let statement = try database.prepare(
            """
            UPDATE task_records
            SET is_unread = 0
            WHERE state = ? AND is_unread != 0;
            """
        )
        try statement.bind(state.rawValue, at: 1)
        try statement.run()
        return database.changesCount()
    }

    /// Closes out what the previous launch left open. A row still marked
    /// running or queued belongs to a process that is gone, so it never
    /// finished; the queue does not resume across launches.
    @discardableResult
    public func markUnfinishedTasksIncomplete(
        message: String,
        at date: Date = Date()
    ) throws -> Int {
        let statement = try database.prepare(
            """
            UPDATE task_records
            SET state = ?,
                error_message = ?,
                state_changed_at = ?,
                is_unread = 1,
                failed_count = CASE
                    WHEN kind = 'anki_export' THEN item_count
                    ELSE failed_count
                END
            WHERE state IN (?, ?);
            """
        )
        try statement.bind(TaskRecordState.incomplete.rawValue, at: 1)
        try statement.bind(message, at: 2)
        try statement.bind(Self.timestamp(from: date), at: 3)
        try statement.bind(TaskRecordState.running.rawValue, at: 4)
        try statement.bind(TaskRecordState.queued.rawValue, at: 5)
        try statement.run()
        return database.changesCount()
    }

    private static func record(from statement: SQLiteStatement) -> TaskRecord? {
        guard let kind = TaskRecordKind(rawValue: statement.stringColumn(1)),
              let state = TaskRecordState(rawValue: statement.stringColumn(5)),
              let createdAt = date(from: statement.stringColumn(7))
        else {
            return nil
        }

        return TaskRecord(
            id: statement.int64Column(0),
            kind: kind,
            fileName: statement.stringColumn(2),
            folderPath: statement.stringColumn(3),
            itemCount: statement.intColumn(4),
            folderCount: statement.intColumn(15),
            videoCount: statement.intColumn(14),
            failedCount: statement.intColumn(12),
            state: state,
            errorMessage: statement.nullableStringColumn(6),
            createdAt: createdAt,
            startedAt: statement.nullableStringColumn(11).flatMap(date(from:)),
            stateChangedAt: date(from: statement.stringColumn(8)) ?? createdAt,
            oldPaths: paths(from: statement.nullableStringColumn(9)),
            newPaths: paths(from: statement.nullableStringColumn(10)),
            isUnread: statement.intColumn(13) != 0
        )
    }

    private static func timestamp(from date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    private static func date(from value: String) -> Date? {
        let fractionalFormatter = ISO8601DateFormatter()
        fractionalFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractionalFormatter.date(from: value) {
            return date
        }
        return ISO8601DateFormatter().date(from: value)
    }
}
