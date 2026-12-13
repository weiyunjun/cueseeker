import Foundation
import Testing
@testable import CueSeekerCore

private func makeTaskRecordDatabase() throws -> (TaskRecordDatabase, URL) {
    let databaseURL = temporaryDatabaseURL()
    try DatabaseBootstrap.prepare(at: databaseURL)
    return (try TaskRecordDatabase(path: databaseURL), databaseURL)
}

@Test
func migratedSchemaCarriesTheTaskRecordTable() throws {
    let databaseURL = temporaryDatabaseURL()
    defer { removeTemporaryDatabase(at: databaseURL) }

    try DatabaseBootstrap.prepare(at: databaseURL)

    #expect(try sqliteTableExists("task_records", databaseURL: databaseURL))
    #expect(
        try sqliteColumnNames(in: "task_records", databaseURL: databaseURL) == [
            "id", "kind", "file_name", "folder_path", "item_count", "video_count", "folder_count",
            "state", "error_message", "created_at", "state_changed_at",
            "old_paths", "new_paths", "started_at", "failed_count", "is_unread", "change_details"
        ]
    )
}

@Test
func queuedTaskIsReadBackWithWhatItWillWrite() throws {
    let (database, databaseURL) = try makeTaskRecordDatabase()
    defer { removeTemporaryDatabase(at: databaseURL) }

    let inserted = try database.insertQueuedTask(
        kind: .ankiExport,
        fileName: "Deck.apkg",
        folderPath: "/Users/reader/Exports",
        itemCount: 80
    )

    let records = try database.records()
    #expect(records.count == 1)
    #expect(records.first?.id == inserted.id)
    #expect(records.first?.kind == .ankiExport)
    #expect(records.first?.fileName == "Deck.apkg")
    #expect(records.first?.folderPath == "/Users/reader/Exports")
    #expect(records.first?.itemCount == 80)
    #expect(records.first?.state == .queued)
    #expect(records.first?.errorMessage == nil)
    #expect(records.first?.startedAt == nil)
}

@Test
func recordsComeBackNewestFirst() throws {
    let (database, databaseURL) = try makeTaskRecordDatabase()
    defer { removeTemporaryDatabase(at: databaseURL) }

    for index in 1...3 {
        _ = try database.insertQueuedTask(
            kind: .ankiExport,
            fileName: "Deck\(index).apkg",
            folderPath: "/Exports",
            itemCount: index,
            createdAt: Date(timeIntervalSince1970: Double(index))
        )
    }

    #expect(try database.records().map(\.fileName) == [
        "Deck3.apkg", "Deck2.apkg", "Deck1.apkg"
    ])
}

@Test
func recordsOrderByLatestStateChangeBeforeID() throws {
    let (database, databaseURL) = try makeTaskRecordDatabase()
    defer { removeTemporaryDatabase(at: databaseURL) }

    let first = try database.insertQueuedTask(
        kind: .ankiExport,
        fileName: "First.apkg",
        folderPath: "/Exports",
        itemCount: 1,
        createdAt: Date(timeIntervalSince1970: 10)
    )
    let second = try database.insertQueuedTask(
        kind: .ankiExport,
        fileName: "Second.apkg",
        folderPath: "/Exports",
        itemCount: 1,
        createdAt: Date(timeIntervalSince1970: 20)
    )

    try database.updateState(
        id: second.id,
        to: .completed,
        changedAt: Date(timeIntervalSince1970: 30)
    )
    try database.updateState(
        id: first.id,
        to: .completed,
        changedAt: Date(timeIntervalSince1970: 30.005)
    )

    #expect(try database.records().map(\.fileName) == [
        "First.apkg", "Second.apkg"
    ])
}

@Test
func stateAndErrorAreWrittenThrough() throws {
    let (database, databaseURL) = try makeTaskRecordDatabase()
    defer { removeTemporaryDatabase(at: databaseURL) }

    let record = try database.insertQueuedTask(
        kind: .ankiExport,
        fileName: "Deck.apkg",
        folderPath: "/Exports",
        itemCount: 10
    )
    try database.updateState(
        id: record.id,
        to: .incomplete,
        errorMessage: "Cancelled by user"
    )

    #expect(try database.records().first?.state == .incomplete)
    #expect(try database.records().first?.errorMessage == "Cancelled by user")

    try database.updateState(id: record.id, to: .completed)
    #expect(try database.records().first?.state == .completed)
    #expect(try database.records().first?.errorMessage == nil)
}

/// A running or queued row belongs to a process that is gone, so the next
/// launch must close it out rather than show it as still working.
@Test
func unfinishedTasksFromAPreviousLaunchBecomeIncomplete() throws {
    let (database, databaseURL) = try makeTaskRecordDatabase()
    defer { removeTemporaryDatabase(at: databaseURL) }

    let running = try database.insertQueuedTask(
        kind: .ankiExport,
        fileName: "Running.apkg",
        folderPath: "/Exports",
        itemCount: 10,
        createdAt: Date(timeIntervalSince1970: 10)
    )
    try database.updateState(
        id: running.id,
        to: .running,
        changedAt: Date(timeIntervalSince1970: 11)
    )
    _ = try database.insertQueuedTask(
        kind: .ankiExport,
        fileName: "Queued.apkg",
        folderPath: "/Exports",
        itemCount: 20,
        createdAt: Date(timeIntervalSince1970: 12)
    )
    let finished = try database.insertQueuedTask(
        kind: .ankiExport,
        fileName: "Done.apkg",
        folderPath: "/Exports",
        itemCount: 30,
        createdAt: Date(timeIntervalSince1970: 13)
    )
    try database.updateState(
        id: finished.id,
        to: .completed,
        changedAt: Date(timeIntervalSince1970: 14)
    )

    let closed = try database.markUnfinishedTasksIncomplete(
        message: "Interrupted",
        at: Date(timeIntervalSince1970: 20)
    )

    #expect(closed == 2)
    let records = try database.records()
    #expect(records.map(\.fileName) == ["Queued.apkg", "Running.apkg", "Done.apkg"])
    #expect(records.map(\.state) == [.incomplete, .incomplete, .completed])
    #expect(records[0].errorMessage == "Interrupted")
    #expect(records[1].errorMessage == "Interrupted")
    #expect(records[2].errorMessage == nil)
    #expect(records[0].startedAt == nil)
    #expect(records[1].startedAt == Date(timeIntervalSince1970: 11))
}

@Test
func startedAtIsSetOnRunningAndPreservedThroughCompletionOrIncomplete() throws {
    let (database, databaseURL) = try makeTaskRecordDatabase()
    defer { removeTemporaryDatabase(at: databaseURL) }

    let createdTime = Date(timeIntervalSince1970: 100)
    let startedTime = Date(timeIntervalSince1970: 105)
    let completedTime = Date(timeIntervalSince1970: 120)

    let cancelledWhileQueued = try database.insertQueuedTask(
        kind: .ankiExport,
        fileName: "QueuedCancelled.apkg",
        folderPath: "/Exports",
        itemCount: 5,
        createdAt: createdTime
    )
    try database.updateState(
        id: cancelledWhileQueued.id,
        to: .incomplete,
        errorMessage: "Cancelled by user",
        changedAt: startedTime
    )

    let completed = try database.insertQueuedTask(
        kind: .index,
        fileName: "",
        folderPath: "/Media/Show",
        itemCount: 0,
        oldPaths: ["/Media/Show"],
        createdAt: createdTime
    )
    try database.updateState(
        id: completed.id,
        to: .running,
        changedAt: startedTime,
        oldPaths: ["/Media/Show", "/Media/Other"]
    )
    try database.updateMediaCounts(id: completed.id, folderCount: 4, videoCount: 7, itemCount: 12)
    try database.updateState(
        id: completed.id,
        to: .completed,
        changedAt: completedTime
    )

    let recordsByID = Dictionary(
        uniqueKeysWithValues: try database.records().map { ($0.id, $0) }
    )
    #expect(recordsByID[cancelledWhileQueued.id]?.startedAt == nil)
    #expect(recordsByID[completed.id]?.startedAt == startedTime)
    #expect(recordsByID[completed.id]?.stateChangedAt == completedTime)
    #expect(recordsByID[completed.id]?.folderCount == 4)
    #expect(recordsByID[completed.id]?.videoCount == 7)
    #expect(recordsByID[completed.id]?.itemCount == 12)
    #expect(recordsByID[completed.id]?.oldPaths == ["/Media/Show", "/Media/Other"])

    let inMemoryQueued = cancelledWhileQueued.withState(
        .incomplete,
        errorMessage: "Cancelled by user",
        changedAt: startedTime
    )
    #expect(inMemoryQueued.startedAt == nil)

    let inMemoryRunning = completed
        .withState(.running, errorMessage: nil, changedAt: startedTime)
        .withMediaCounts(folderCount: 4, videoCount: 7, itemCount: 12)
        .withState(.completed, errorMessage: nil, changedAt: completedTime)
    #expect(inMemoryRunning.startedAt == startedTime)
    #expect(inMemoryRunning.stateChangedAt == completedTime)
    #expect(inMemoryRunning.folderCount == 4)
    #expect(inMemoryRunning.videoCount == 7)
}

@Test
func deletedRecordDoesNotComeBack() throws {
    let (database, databaseURL) = try makeTaskRecordDatabase()
    defer { removeTemporaryDatabase(at: databaseURL) }

    let record = try database.insertQueuedTask(
        kind: .ankiExport,
        fileName: "Deck.apkg",
        folderPath: "/Exports",
        itemCount: 10
    )
    try database.deleteRecord(id: record.id)

    #expect(try database.records().isEmpty)
}

/// Reopening is the part that matters: the history is what a later launch
/// reads, so it has to survive the connection that wrote it.
@Test
func historySurvivesReopeningTheDatabase() throws {
    let databaseURL = temporaryDatabaseURL()
    defer { removeTemporaryDatabase(at: databaseURL) }
    try DatabaseBootstrap.prepare(at: databaseURL)

    let writer = try TaskRecordDatabase(path: databaseURL)
    let record = try writer.insertQueuedTask(
        kind: .ankiExport,
        fileName: "Deck.apkg",
        folderPath: "/Exports",
        itemCount: 5
    )
    try writer.updateState(id: record.id, to: .completed)

    let reader = try TaskRecordDatabase(path: databaseURL)
    #expect(try reader.records().map(\.state) == [.completed])
}

@Test
func legacyRenameTaskRecordsAreSilentlyIgnoredOnReadAtSchema72() throws {
    let (database, databaseURL) = try makeTaskRecordDatabase()
    defer { removeTemporaryDatabase(at: databaseURL) }

    #expect(DatabaseBootstrap.currentSchemaVersion == 74)

    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        INSERT INTO task_records(kind, file_name, folder_path, item_count, state, error_message, created_at, state_changed_at, old_paths, new_paths, is_unread)
        VALUES
          ('rename_folder', 'Show Renamed', '', 1, 'completed', NULL, '2026-12-01T00:00:00Z', '2026-12-01T00:00:01Z', '/Show', '/Show Renamed', 1),
          ('rename_files', 'EP09', '', 2, 'incomplete', 'Failed', '2026-12-01T00:00:02Z', '2026-12-01T00:00:03Z', '/Show/EP01.mkv', '/Show/EP09.mkv', 1),
          ('rename_folder', 'InFlight', '', 1, 'running', NULL, '2026-12-01T00:00:04Z', '2026-12-01T00:00:04Z', '/A', '/B', 0);
        """
    )
    let active = try database.insertQueuedTask(
        kind: .ankiExport,
        fileName: "Deck.apkg",
        folderPath: "/Exports",
        itemCount: 3
    )

    let records = try database.records()
    #expect(records.map(\.id) == [active.id])
    #expect(records.map(\.kind) == [.ankiExport])
}

@Test
func ankiExportRecordPersistsFailedCountAndDerivesSucceededAndFailedCounts() throws {
    let (database, databaseURL) = try makeTaskRecordDatabase()
    defer { removeTemporaryDatabase(at: databaseURL) }

    let partial = try database.insertQueuedTask(
        kind: .ankiExport,
        fileName: "Partial.apkg",
        folderPath: "/Exports",
        itemCount: 10
    )
    try database.updateFailedCount(id: partial.id, to: 2)
    try database.updateState(id: partial.id, to: .completed)

    let cancelled = try database.insertQueuedTask(
        kind: .ankiExport,
        fileName: "Cancelled.apkg",
        folderPath: "/Exports",
        itemCount: 10
    )
    try database.updateState(id: cancelled.id, to: .incomplete, errorMessage: "Cancelled by user")

    let interrupted = try database.insertQueuedTask(
        kind: .ankiExport,
        fileName: "Interrupted.apkg",
        folderPath: "/Exports",
        itemCount: 6
    )
    try database.markUnfinishedTasksIncomplete(message: "Interrupted")

    let recordsByID = Dictionary(
        uniqueKeysWithValues: try database.records().map { ($0.id, $0) }
    )
    let savedPartial = try #require(recordsByID[partial.id])
    #expect(savedPartial.itemCount == 10)
    #expect(savedPartial.failedCount == 2)
    #expect(savedPartial.ankiSucceededCount == 8)
    #expect(savedPartial.ankiFailedCount == 2)

    let savedCancelled = try #require(recordsByID[cancelled.id])
    #expect(savedCancelled.itemCount == 10)
    #expect(savedCancelled.failedCount == 10)
    #expect(savedCancelled.ankiSucceededCount == 0)
    #expect(savedCancelled.ankiFailedCount == 10)

    let savedInterrupted = try #require(recordsByID[interrupted.id])
    #expect(savedInterrupted.itemCount == 6)
    #expect(savedInterrupted.failedCount == 6)
    #expect(savedInterrupted.ankiSucceededCount == 0)
    #expect(savedInterrupted.ankiFailedCount == 6)
}

@Test
func unreadFlagsPersistAcrossReopenAndClearPerHistoryState() throws {
    let databaseURL = temporaryDatabaseURL()
    defer { removeTemporaryDatabase(at: databaseURL) }
    try DatabaseBootstrap.prepare(at: databaseURL)

    let writer = try TaskRecordDatabase(path: databaseURL)
    let readDone = try writer.insertQueuedTask(
        kind: .ankiExport,
        fileName: "ReadDone.apkg",
        folderPath: "/Exports",
        itemCount: 3,
        createdAt: Date(timeIntervalSince1970: 10)
    )
    try writer.updateState(
        id: readDone.id,
        to: .completed,
        changedAt: Date(timeIntervalSince1970: 11),
        isUnread: false
    )

    let unreadDone = try writer.insertQueuedTask(
        kind: .ankiExport,
        fileName: "UnreadDone.apkg",
        folderPath: "/Exports",
        itemCount: 4,
        createdAt: Date(timeIntervalSince1970: 12)
    )
    try writer.updateState(
        id: unreadDone.id,
        to: .completed,
        changedAt: Date(timeIntervalSince1970: 13),
        isUnread: true
    )

    let unfinished = try writer.insertQueuedTask(
        kind: .index,
        fileName: "Show",
        folderPath: "",
        itemCount: 0,
        createdAt: Date(timeIntervalSince1970: 14)
    )
    try writer.updateState(
        id: unfinished.id,
        to: .running,
        changedAt: Date(timeIntervalSince1970: 15)
    )

    let closedCount = try writer.markUnfinishedTasksIncomplete(
        message: "Interrupted",
        at: Date(timeIntervalSince1970: 20)
    )
    #expect(closedCount == 1)

    let reopened = try TaskRecordDatabase(path: databaseURL)
    let initialByID = Dictionary(uniqueKeysWithValues: try reopened.records().map { ($0.id, $0) })
    #expect(initialByID[readDone.id]?.isUnread == false)
    #expect(initialByID[unreadDone.id]?.isUnread == true)
    #expect(initialByID[unfinished.id]?.state == .incomplete)
    #expect(initialByID[unfinished.id]?.isUnread == true)

    let clearedCompleted = try reopened.markRecordsRead(in: .completed)
    #expect(clearedCompleted == 1)

    let afterCompletedClear = Dictionary(uniqueKeysWithValues: try reopened.records().map { ($0.id, $0) })
    #expect(afterCompletedClear[unreadDone.id]?.isUnread == false)
    #expect(afterCompletedClear[unfinished.id]?.isUnread == true)

    let clearedIncomplete = try reopened.markRecordsRead(in: .incomplete)
    #expect(clearedIncomplete == 1)
    #expect(try reopened.records().allSatisfy { !$0.isUnread })
}

@Test
func changeDetailsRoundTripAndDistinguishEmptySnapshotFromLegacyNil() throws {
    let (database, databaseURL) = try makeTaskRecordDatabase()
    defer { removeTemporaryDatabase(at: databaseURL) }

    let withDiff = try database.insertQueuedTask(
        kind: .index,
        fileName: "Show",
        folderPath: "",
        itemCount: 0,
        oldPaths: ["/Media/Show"]
    )
    let details = TaskIndexChangeDetails(
        addedFolders: ["/Media/Show/Season 2"],
        removedFolders: ["/Media/Show/OVA"],
        addedVideos: ["/Media/Show/Season 2/EP01.mkv"],
        removedVideos: ["/Media/Show/OVA/Special.mkv"],
        modifiedVideos: ["/Media/Show/Season 1/EP01.mkv"],
        addedSubtitles: ["/Media/Show/Season 2/EP01.srt"],
        removedSubtitles: ["/Media/Show/OVA/Special.srt"],
        modifiedSubtitles: ["/Media/Show/Season 1/EP02.srt"]
    )
    try database.updateMediaCounts(
        id: withDiff.id,
        folderCount: 2,
        videoCount: 3,
        itemCount: 3,
        changeDetails: details
    )

    let zeroDiff = try database.insertQueuedTask(
        kind: .index,
        fileName: "Unchanged",
        folderPath: "",
        itemCount: 0,
        oldPaths: ["/Media/Unchanged"]
    )
    try database.updateMediaCounts(
        id: zeroDiff.id,
        folderCount: 1,
        videoCount: 1,
        itemCount: 1,
        changeDetails: TaskIndexChangeDetails()
    )

    let legacyNil = try database.insertQueuedTask(
        kind: .index,
        fileName: "Legacy",
        folderPath: "",
        itemCount: 0,
        oldPaths: ["/Media/Legacy"]
    )
    try database.updateMediaCounts(id: legacyNil.id, folderCount: 1, videoCount: 2, itemCount: 2)

    let reloaded = Dictionary(
        uniqueKeysWithValues: try TaskRecordDatabase(path: databaseURL).records().map { ($0.id, $0) }
    )
    #expect(reloaded[withDiff.id]?.changeDetails == details)
    #expect(reloaded[zeroDiff.id]?.changeDetails == TaskIndexChangeDetails())
    #expect(reloaded[zeroDiff.id]?.changeDetails?.isEmpty == true)
    #expect(reloaded[legacyNil.id]?.changeDetails == nil)
}

@Test
func markRecordReadClearsOnlyTargetUnreadRecordAndPersistsAcrossReopen() throws {
    let databaseURL = temporaryDatabaseURL()
    defer { removeTemporaryDatabase(at: databaseURL) }
    try DatabaseBootstrap.prepare(at: databaseURL)

    let writer = try TaskRecordDatabase(path: databaseURL)
    let firstDone = try writer.insertQueuedTask(
        kind: .index,
        fileName: "First",
        folderPath: "",
        itemCount: 0,
        createdAt: Date(timeIntervalSince1970: 10)
    )
    try writer.updateState(id: firstDone.id, to: .completed, changedAt: Date(timeIntervalSince1970: 11), isUnread: true)

    let secondDone = try writer.insertQueuedTask(
        kind: .index,
        fileName: "Second",
        folderPath: "",
        itemCount: 0,
        createdAt: Date(timeIntervalSince1970: 12)
    )
    try writer.updateState(id: secondDone.id, to: .completed, changedAt: Date(timeIntervalSince1970: 13), isUnread: true)

    let failed = try writer.insertQueuedTask(
        kind: .removeFolder,
        fileName: "Failed",
        folderPath: "",
        itemCount: 0,
        createdAt: Date(timeIntervalSince1970: 14)
    )
    try writer.updateState(
        id: failed.id,
        to: .incomplete,
        errorMessage: "Failed",
        changedAt: Date(timeIntervalSince1970: 15),
        isUnread: true
    )

    #expect(try writer.markRecordRead(id: firstDone.id) == 1)
    #expect(try writer.markRecordRead(id: firstDone.id) == 0)

    let afterFirst = Dictionary(uniqueKeysWithValues: try TaskRecordDatabase(path: databaseURL).records().map { ($0.id, $0) })
    #expect(afterFirst[firstDone.id]?.isUnread == false)
    #expect(afterFirst[secondDone.id]?.isUnread == true)
    #expect(afterFirst[failed.id]?.isUnread == true)

    #expect(try writer.markRecordRead(id: failed.id) == 1)
    let afterSecond = Dictionary(uniqueKeysWithValues: try TaskRecordDatabase(path: databaseURL).records().map { ($0.id, $0) })
    #expect(afterSecond[firstDone.id]?.isUnread == false)
    #expect(afterSecond[secondDone.id]?.isUnread == true)
    #expect(afterSecond[failed.id]?.isUnread == false)
}
