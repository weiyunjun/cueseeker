import AppKit
import Foundation
import Testing
@testable import CueSeekerApp
@testable import CueSeekerCore

private func taskQueueTestDatabaseURL() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerTaskQueueTests-\(UUID().uuidString)")
        .appendingPathExtension("sqlite")
}

/// An export that never finishes on its own, so a test can look at a queue
/// while a task is genuinely running.
private let neverFinishingExport: TaskExportRunner = { _, _, _, _ in
    try await Task.sleep(nanoseconds: .max)
}

private let neverFinishingRename: TaskRenameRunner = { _, _ in
    try await Task.sleep(nanoseconds: .max)
}

private let neverFinishingIndex: TaskIndexRunner = { _, _ in
    try await Task.sleep(nanoseconds: .max)
    return .zero
}

private let neverFinishingRemoveFolder: TaskRemoveFolderRunner = { _ in
    try await Task.sleep(nanoseconds: .max)
}

@MainActor
private func makeTaskQueueStore(
    runExport: @escaping TaskExportRunner = neverFinishingExport,
    runRename: @escaping TaskRenameRunner = neverFinishingRename,
    runIndex: @escaping TaskIndexRunner = neverFinishingIndex,
    runAddFolder: @escaping TaskIndexRunner = neverFinishingIndex,
    runRemoveFolder: @escaping TaskRemoveFolderRunner = neverFinishingRemoveFolder,
    resolveIndexAllFolders: (() -> [URL])? = { [showRootFolder] }
) throws -> (TaskQueueStore, URL) {
    let databaseURL = taskQueueTestDatabaseURL()
    try DatabaseBootstrap.prepare(at: databaseURL)
    let database = try TaskRecordDatabase(path: databaseURL)
    let store = TaskQueueStore(
        database: database,
        runExport: runExport,
        runRename: runRename,
        runIndex: runIndex,
        runAddFolder: runAddFolder,
        runRemoveFolder: runRemoveFolder
    )
    store.resolveIndexAllFolders = resolveIndexAllFolders
    return (store, databaseURL)
}

private let showRootFolder = URL(fileURLWithPath: "/Videos/Show")

private let showFolderRename = LibraryRenameRequest.folder(
    path: "/Videos/Show",
    newName: "Show Renamed"
)

/// Runs the main actor until `condition` holds, so a test can wait on the
/// queue's own completion instead of guessing at a delay.
@MainActor
private func waitUntil(
    _ condition: () -> Bool,
    iterations: Int = 1_000
) async {
    for _ in 0..<iterations where !condition() {
        await Task.yield()
    }
}

/// An export of a file the folder rename above would move.
private func showEpisodeExportItems() -> [AnkiExportItem] {
    [
        AnkiExportItem(
            deckDisplayTitle: "Show",
            videoPath: "/Videos/Show/EP01.mkv",
            startMilliseconds: 0,
            endMilliseconds: 500,
            text: "line",
            displayTitle: "Show",
            timeRange: "",
            cueGroupOtherTexts: [],
            cueID: nil,
            subtitlePath: ""
        )
    ]
}

private func exportItems(_ count: Int) -> [AnkiExportItem] {
    (0..<count).map { index in
        AnkiExportItem(
            deckDisplayTitle: "Deck",
            videoPath: "/Videos/episode.mkv",
            startMilliseconds: index * 1_000,
            endMilliseconds: index * 1_000 + 500,
            text: "line \(index)",
            displayTitle: "Deck",
            timeRange: "",
            cueGroupOtherTexts: [],
            cueID: nil,
            subtitlePath: ""
        )
    }
}

/// The queue's whole point: a second export waits rather than starting a
/// competing ffmpeg pipeline.
@MainActor
@Test
func secondExportWaitsWhileTheFirstRuns() throws {
    let (store, databaseURL) = try makeTaskQueueStore()
    defer { removeTemporaryDatabase(at: databaseURL) }

    store.enqueueAnkiExport(
        items: exportItems(2),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/First.apkg")
    )
    store.enqueueAnkiExport(
        items: exportItems(3),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/Second.apkg")
    )

    #expect(store.current.map(\.record.state) == [.running, .queued])
    #expect(store.remainingTaskCount == 2)
}

@MainActor
@Test
func currentKeepsTheOrderTasksWereStartedIn() throws {
    let (store, databaseURL) = try makeTaskQueueStore()
    defer { removeTemporaryDatabase(at: databaseURL) }

    for index in 1...3 {
        store.enqueueAnkiExport(
            items: exportItems(index),
            options: AnkiExportOptions(),
            destinationURL: URL(fileURLWithPath: "/Exports/Deck\(index).apkg")
        )
    }

    #expect(store.current.map(\.record.fileName) == [
        "Deck1.apkg", "Deck2.apkg", "Deck3.apkg"
    ])
}

@MainActor
@Test
func aQueuedTaskCarriesWhatItWillWrite() throws {
    let (store, databaseURL) = try makeTaskQueueStore()
    defer { removeTemporaryDatabase(at: databaseURL) }

    store.enqueueAnkiExport(
        items: exportItems(80),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Users/reader/Exports/Deck.apkg")
    )

    let record = try #require(store.current.first?.record)
    #expect(record.fileName == "Deck.apkg")
    #expect(record.folderPath == "/Users/reader/Exports")
    #expect(record.itemCount == 80)
}

/// Removing a queued task never has to wait for anything, so it lands in
/// Incomplete immediately with the reason the reader gave it.
@MainActor
@Test
func removingAQueuedTaskRecordsItAsCancelled() throws {
    let (store, databaseURL) = try makeTaskQueueStore()
    defer { removeTemporaryDatabase(at: databaseURL) }

    store.enqueueAnkiExport(
        items: exportItems(1),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/First.apkg")
    )
    store.enqueueAnkiExport(
        items: exportItems(1),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/Second.apkg")
    )
    let queued = try #require(store.current.last)

    store.removeCurrentTask(id: queued.id)

    #expect(store.current.map(\.record.fileName) == ["First.apkg"])
    #expect(store.incomplete.map(\.fileName) == ["Second.apkg"])
    #expect(store.incomplete.first?.displayErrorMessage == L("task.error.cancelled"))
    #expect(store.remainingTaskCount == 1)
}

@MainActor
@Test
func deletingARecordRemovesItFromTheHistoryAndTheDatabase() async throws {
    let (store, databaseURL) = try makeTaskQueueStore()
    defer { removeTemporaryDatabase(at: databaseURL) }

    store.enqueueAnkiExport(
        items: exportItems(1),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/First.apkg")
    )
    store.enqueueAnkiExport(
        items: exportItems(1),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/Second.apkg")
    )
    let queued = try #require(store.current.last)
    store.removeCurrentTask(id: queued.id)

    store.deleteRecord(id: queued.id)

    #expect(store.incomplete.isEmpty)
    let database = try TaskRecordDatabase(path: databaseURL)
    let expectedIDs = [store.current.first?.id]
    await waitUntil {
        (try? database.records().map(\.id)) == expectedIDs
    }
    #expect(try database.records().map(\.id) == expectedIDs)
}

/// What a launch after a crash or a quit has to show.
@MainActor
@Test
func aLaunchClosesOutWhateverThePreviousOneLeftRunning() throws {
    let databaseURL = taskQueueTestDatabaseURL()
    defer { removeTemporaryDatabase(at: databaseURL) }
    try DatabaseBootstrap.prepare(at: databaseURL)

    let firstLaunch = TaskQueueStore(
        database: try TaskRecordDatabase(path: databaseURL),
        runExport: neverFinishingExport
    )
    firstLaunch.enqueueAnkiExport(
        items: exportItems(1),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/Running.apkg")
    )
    firstLaunch.enqueueAnkiExport(
        items: exportItems(1),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/Queued.apkg")
    )

    let secondLaunch = TaskQueueStore(
        database: try TaskRecordDatabase(path: databaseURL),
        runExport: neverFinishingExport
    )
    secondLaunch.loadPersistedRecords()

    #expect(secondLaunch.current.isEmpty)
    #expect(secondLaunch.completed.isEmpty)
    #expect(secondLaunch.incomplete.map(\.fileName) == [
        "Queued.apkg", "Running.apkg"
    ])
    #expect(
        secondLaunch.incomplete.allSatisfy {
            $0.displayErrorMessage == L("task.error.interrupted")
        }
    )
}

@MainActor
@Test
func openingThePanelLandsOnCompletedWhenIdleAndCurrentWhenActive() throws {
    let (store, databaseURL) = try makeTaskQueueStore()
    defer { removeTemporaryDatabase(at: databaseURL) }

    store.openPanel()
    #expect(store.isPanelOpen)
    #expect(store.selectedTab == .completed)

    store.selectedTab = .current
    store.closePanel()
    store.openPanel()
    #expect(store.selectedTab == .completed)

    store.closePanel()
    store.enqueueAnkiExport(
        items: exportItems(1),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/Active.apkg")
    )
    store.openPanel()
    #expect(store.isPanelOpen)
    #expect(store.selectedTab == .current)
}

/// The badge counts what is left to do, and disappears once nothing is.
@MainActor
@Test
func theRemainingCountIsRunningPlusQueued() throws {
    let (store, databaseURL) = try makeTaskQueueStore()
    defer { removeTemporaryDatabase(at: databaseURL) }

    #expect(store.remainingTaskCount == 0)

    store.enqueueAnkiExport(
        items: exportItems(1),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/First.apkg")
    )
    store.enqueueAnkiExport(
        items: exportItems(1),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/Second.apkg")
    )
    #expect(store.remainingTaskCount == 2)

    store.removeCurrentTask(id: try #require(store.current.last).id)
    #expect(store.remainingTaskCount == 1)
}

@MainActor
@Test
func aFinishedExportMovesToCompletedAndLetsTheNextOneStart() async throws {
    let (store, databaseURL) = try makeTaskQueueStore(runExport: { _, _, _, _ in })
    defer { removeTemporaryDatabase(at: databaseURL) }

    store.enqueueAnkiExport(
        items: exportItems(1),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/First.apkg")
    )
    store.enqueueAnkiExport(
        items: exportItems(1),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/Second.apkg")
    )

    await store.waitUntilIdle()

    #expect(store.completed.map(\.fileName) == ["Second.apkg", "First.apkg"])
    #expect(store.incomplete.isEmpty)
    #expect(store.remainingTaskCount == 0)

    let relaunched = TaskQueueStore(database: try TaskRecordDatabase(path: databaseURL))
    relaunched.loadPersistedRecords()
    #expect(relaunched.completed.map(\.fileName) == ["Second.apkg", "First.apkg"])
}

@MainActor
@Test
func aFailedExportMovesToIncompleteCarryingItsError() async throws {
    let (store, databaseURL) = try makeTaskQueueStore(runExport: { _, _, _, _ in
        throw AnkiPackageExportError.ffmpegNotFound
    })
    defer { removeTemporaryDatabase(at: databaseURL) }

    store.enqueueAnkiExport(
        items: exportItems(1),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/First.apkg")
    )

    await waitUntil { store.current.isEmpty }

    #expect(store.completed.isEmpty)
    #expect(store.incomplete.map(\.fileName) == ["First.apkg"])
    #expect(
        store.incomplete.first?.displayErrorMessage
            == AnkiPackageExportError.ffmpegNotFound.description
    )
}

@MainActor
@Test
func theRunningTaskReportsHowManyCardsAreDone() async throws {
    let (store, databaseURL) = try makeTaskQueueStore(runExport: { items, _, _, onItemExported in
        for index in items.indices {
            onItemExported(AnkiExportResult(succeededCount: index + 1))
        }
    })
    defer { removeTemporaryDatabase(at: databaseURL) }

    store.enqueueAnkiExport(
        items: exportItems(4),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/First.apkg")
    )
    let progress = try #require(store.current.first?.progress)

    await waitUntil { progress.exportedCount == 4 }

    #expect(progress.exportedCount == 4)
}

/// Removing a running task ends it, and the record says the reader removed it
/// rather than repeating whatever error the cancellation produced on the way
/// down.
@MainActor
@Test
func removingARunningTaskStopsItAndRecordsTheRemoval() async throws {
    let (store, databaseURL) = try makeTaskQueueStore()
    defer { removeTemporaryDatabase(at: databaseURL) }

    store.enqueueAnkiExport(
        items: exportItems(1),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/First.apkg")
    )
    let running = try #require(store.current.first)
    #expect(running.record.state == .running)

    store.removeCurrentTask(id: running.id)
    await waitUntil { store.current.isEmpty }

    #expect(store.incomplete.map(\.fileName) == ["First.apkg"])
    #expect(store.incomplete.first?.displayErrorMessage == L("task.error.cancelled"))
}

/// Removing the running task must not strand the queue behind it.
@MainActor
@Test
func theQueueKeepsGoingAfterTheRunningTaskIsRemoved() async throws {
    let (store, databaseURL) = try makeTaskQueueStore()
    defer { removeTemporaryDatabase(at: databaseURL) }

    store.enqueueAnkiExport(
        items: exportItems(1),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/First.apkg")
    )
    store.enqueueAnkiExport(
        items: exportItems(1),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/Second.apkg")
    )
    let running = try #require(store.current.first)

    store.removeCurrentTask(id: running.id)
    await waitUntil { store.current.count == 1 }

    #expect(store.current.map(\.record.fileName) == ["Second.apkg"])
    #expect(store.current.first?.record.state == .running)
}

/// The rename's two stages each reach the panel, and the finished task keeps
/// the paths it was queued with.
@MainActor
@Test
func aRenameReportsItsStagesAndCompletes() async throws {
    let (store, databaseURL) = try makeTaskQueueStore(runRename: { _, onStage in
        onStage(.renaming)
    })
    defer { removeTemporaryDatabase(at: databaseURL) }

    store.enqueueRename(
        showFolderRename,
        oldPaths: ["/Videos/Show"],
        newPaths: ["/Videos/Show Renamed"]
    )
    let progress = try #require(store.current.first?.progress)
    #expect(store.current.first?.record.kind == .renameFolder)

    await waitUntil { store.current.isEmpty }

    #expect(progress.renameStage == .renaming)
    #expect(store.completed.map(\.kind) == [.renameFolder])
    #expect(store.completed.first?.oldPaths == ["/Videos/Show"])
    #expect(store.completed.first?.newPaths == ["/Videos/Show Renamed"])
}

@MainActor
@Test
func aRefusedRenameCarriesTheConflictItHit() async throws {
    let (store, databaseURL) = try makeTaskQueueStore(runRename: { _, _ in
        throw LibraryRenameConflict.destinationExists(name: "Show Renamed")
    })
    defer { removeTemporaryDatabase(at: databaseURL) }

    store.enqueueRename(showFolderRename, oldPaths: ["/Videos/Show"], newPaths: ["/Videos/Show Renamed"])
    await waitUntil { store.current.isEmpty }

    #expect(store.incomplete.first?.displayErrorMessage == L("rename.error.exists", "Show Renamed"))
}

@MainActor
@Test
func aRenameProceedsWithoutBeingBlockedByExports() async throws {
    let (store, databaseURL) = try makeTaskQueueStore(runRename: { _, _ in })
    defer { removeTemporaryDatabase(at: databaseURL) }

    store.enqueueAnkiExport(
        items: showEpisodeExportItems(),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/Show.apkg")
    )
    store.enqueueRename(showFolderRename, oldPaths: ["/Videos/Show"], newPaths: ["/Videos/Show Renamed"])

    await waitUntil { !store.completed.isEmpty }

    #expect(store.completed.map(\.kind) == [.renameFolder])
    #expect(store.incomplete.isEmpty)
}

/// An export that comes to start while a rename is moving its files gives way.
@MainActor
@Test
func anExportGivesWayToARunningRenameOfItsFiles() async throws {
    let (store, databaseURL) = try makeTaskQueueStore()
    defer { removeTemporaryDatabase(at: databaseURL) }

    store.enqueueRename(showFolderRename, oldPaths: ["/Videos/Show"], newPaths: ["/Videos/Show Renamed"])
    store.enqueueAnkiExport(
        items: showEpisodeExportItems(),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/Show.apkg")
    )

    await waitUntil { !store.incomplete.isEmpty }

    #expect(store.incomplete.map(\.fileName) == ["Show.apkg"])
    #expect(store.incomplete.first?.displayErrorMessage == L("anki_export.error.rename_running"))
    #expect(store.current.map(\.record.kind) == [.renameFolder])
}

/// The two categories do not wait for each other: an export writes its own
/// package while an Index writes the library.
@MainActor
@Test
func anExportAndAnIndexRunTogether() throws {
    let (store, databaseURL) = try makeTaskQueueStore()
    defer { removeTemporaryDatabase(at: databaseURL) }

    store.enqueueAnkiExport(
        items: exportItems(1),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/First.apkg")
    )
    store.enqueueIndexAll()

    #expect(store.current.map(\.record.state) == [.running, .running])
    #expect(store.current.map(\.record.kind) == [.ankiExport, .index])
}

/// While one library task exists no other is taken, and nothing queues; the
/// queue itself refuses, whatever the pages show.
@MainActor
@Test
func aLibraryTaskRefusesEveryOtherWhileItExists() throws {
    let (store, databaseURL) = try makeTaskQueueStore()
    defer { removeTemporaryDatabase(at: databaseURL) }

    #expect(store.enqueueIndexAll())
    #expect(store.hasLibraryTask)

    #expect(!store.enqueueIndexAll())
    #expect(!store.enqueueAddFolder(URL(fileURLWithPath: "/Videos/Other")))
    #expect(!store.enqueueRemoveFolder(showRootFolder))
    #expect(!store.enqueueRename(
        showFolderRename,
        oldPaths: ["/Videos/Show"],
        newPaths: ["/Videos/Show Renamed"]
    ))

    store.enqueueAnkiExport(
        items: exportItems(1),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/First.apkg")
    )
    #expect(store.current.map(\.record.kind) == [.index, .ankiExport])
    #expect(store.current.map(\.record.state) == [.running, .running])
}

@MainActor
@Test
func aLibraryTaskCanStartOnceTheLastOneEnds() async throws {
    let (store, databaseURL) = try makeTaskQueueStore(
        runIndex: { _, _ in .zero },
        runRemoveFolder: { _ in }
    )
    defer { removeTemporaryDatabase(at: databaseURL) }

    store.enqueueIndexAll()
    await waitUntil { store.current.isEmpty }
    #expect(store.enqueueRemoveFolder(showRootFolder))
    await waitUntil { store.current.isEmpty }

    #expect(store.completed.map(\.kind) == [.removeFolder, .index])
    #expect(store.completed.first?.oldPaths == ["/Videos/Show"])
    #expect(!store.hasLibraryTask)
}

/// Index and Add Folder can be removed while they run; the record says the
/// reader removed them.
@MainActor
@Test
func aRunningIndexOrAddFolderCanBeRemoved() async throws {
    let (store, databaseURL) = try makeTaskQueueStore()
    defer { removeTemporaryDatabase(at: databaseURL) }

    store.enqueueIndexAll()
    let index = try #require(store.current.first)
    #expect(index.record.state == .running)
    store.removeCurrentTask(id: index.id)
    await waitUntil { store.current.isEmpty }

    store.enqueueAddFolder(URL(fileURLWithPath: "/Videos/Other"))
    let addition = try #require(store.current.first)
    #expect(addition.record.state == .running)
    store.removeCurrentTask(id: addition.id)
    await waitUntil { store.current.isEmpty }

    #expect(store.incomplete.map(\.kind) == [.addFolder, .index])
    #expect(store.incomplete.allSatisfy { $0.displayErrorMessage == L("task.error.cancelled") })
}

/// A folder removal is one transaction: once it runs it cannot be stopped.
@MainActor
@Test
func aRunningFolderRemovalCannotBeRemoved() throws {
    let (store, databaseURL) = try makeTaskQueueStore()
    defer { removeTemporaryDatabase(at: databaseURL) }

    store.enqueueRemoveFolder(showRootFolder)
    let running = try #require(store.current.first)
    #expect(running.record.state == .running)
    #expect(!running.canBeRemovedWhileRunning)

    store.removeCurrentTask(id: running.id)

    #expect(store.current.map(\.id) == [running.id])
    #expect(store.incomplete.isEmpty)
}

/// Index and Add Folder only know how much they indexed once they have run,
/// so the count reaches the record at the end.
@MainActor
@Test
func aFinishedIndexRecordsWhatItIndexed() async throws {
    let (store, databaseURL) = try makeTaskQueueStore(
        runIndex: { _, _ in TaskIndexResult(folderCount: 6, videoCount: 18, subtitleCount: 42) },
        runAddFolder: { _, _ in TaskIndexResult(folderCount: 2, videoCount: 3, subtitleCount: 7) }
    )
    defer { removeTemporaryDatabase(at: databaseURL) }

    store.enqueueIndexAll()
    #expect(store.current.first?.record.oldPaths == ["/Videos/Show"])
    await waitUntil { store.current.isEmpty }
    store.enqueueAddFolder(URL(fileURLWithPath: "/Videos/Other"))
    await waitUntil { store.current.isEmpty }

    #expect(store.completed.map(\.folderCount) == [2, 6])
    #expect(store.completed.map(\.videoCount) == [3, 18])
    #expect(store.completed.map(\.itemCount) == [7, 42])
    let database = try TaskRecordDatabase(path: databaseURL)
    #expect(try database.records().map(\.folderCount).sorted() == [2, 6])
    #expect(try database.records().map(\.videoCount).sorted() == [3, 18])
    #expect(try database.records().map(\.itemCount).sorted() == [7, 42])
}

/// An Add Folder the previous launch left unfinished is handed back, so the
/// coordinator can take back what it indexed.
@MainActor
@Test
func relaunchAnswersTheFolderAdditionsItClosedOut() throws {
    let databaseURL = taskQueueTestDatabaseURL()
    defer { removeTemporaryDatabase(at: databaseURL) }
    try DatabaseBootstrap.prepare(at: databaseURL)

    let firstLaunch = TaskQueueStore(
        database: try TaskRecordDatabase(path: databaseURL),
        runAddFolder: neverFinishingIndex
    )
    firstLaunch.enqueueAddFolder(URL(fileURLWithPath: "/Videos/Added"))

    let secondLaunch = TaskQueueStore(database: try TaskRecordDatabase(path: databaseURL))
    let unfinished = secondLaunch.loadPersistedRecords()

    #expect(unfinished == [URL(fileURLWithPath: "/Videos/Added")])
    #expect(secondLaunch.incomplete.map(\.kind) == [.addFolder])
    #expect(secondLaunch.incomplete.first?.displayErrorMessage == L("task.error.interrupted"))
    #expect(secondLaunch.loadPersistedRecords().isEmpty)
}

/// The bar allocates fixed ranges per stage (`0-20%`, `20-60%`, `60-80%`, `80-100%`)
/// and slices `.generatingCovers` monotonically across target folders inside `0.8...1.0`.
@MainActor
@Test
func theIndexBarDividesStagesMonotonicallyIncludingMultiFolderCoverSlices() {
    let timeline: [TaskIndexProgress] = [
        TaskIndexProgress(stage: .scanningFiles, folderName: "Alpha", stageCompleted: 0, stageTotal: 2),
        TaskIndexProgress(stage: .scanningFiles, folderName: "Beta", stageCompleted: 1, stageTotal: 2),
        TaskIndexProgress(stage: .indexingSubtitles, folderName: "Alpha", stageCompleted: 0, stageTotal: 4),
        TaskIndexProgress(stage: .indexingSubtitles, folderName: "Alpha", stageCompleted: 2, stageTotal: 4),
        TaskIndexProgress(stage: .indexingSubtitles, folderName: "Beta", stageCompleted: 4, stageTotal: 4),
        TaskIndexProgress(stage: .readingVideoInfo, folderName: "Alpha", stageCompleted: 0, stageTotal: 2),
        TaskIndexProgress(stage: .readingVideoInfo, folderName: "Alpha", stageCompleted: 1, stageTotal: 2),
        TaskIndexProgress(stage: .readingVideoInfo, folderName: "Beta", stageCompleted: 2, stageTotal: 2),
        TaskIndexProgress(stage: .generatingCovers, folderName: "Alpha", stageCompleted: 0, stageTotal: 0, stageSliceIndex: 0, stageSliceCount: 2),
        TaskIndexProgress(stage: .generatingCovers, folderName: "Alpha", stageCompleted: 0, stageTotal: 4, stageSliceIndex: 0, stageSliceCount: 2),
        TaskIndexProgress(stage: .generatingCovers, folderName: "Alpha", stageCompleted: 2, stageTotal: 4, stageSliceIndex: 0, stageSliceCount: 2),
        TaskIndexProgress(stage: .generatingCovers, folderName: "Alpha", stageCompleted: 4, stageTotal: 4, stageSliceIndex: 0, stageSliceCount: 2),
        TaskIndexProgress(stage: .generatingCovers, folderName: "Beta", stageCompleted: 0, stageTotal: 0, stageSliceIndex: 1, stageSliceCount: 2),
        TaskIndexProgress(stage: .generatingCovers, folderName: "Beta", stageCompleted: 1, stageTotal: 2, stageSliceIndex: 1, stageSliceCount: 2),
        TaskIndexProgress(stage: .generatingCovers, folderName: "Beta", stageCompleted: 2, stageTotal: 2, stageSliceIndex: 1, stageSliceCount: 2),
    ]

    let fractions = timeline.map(\.fraction)
    #expect(fractions.first == 0)
    #expect(fractions.last == 1)
    for (previous, current) in zip(fractions, fractions.dropFirst()) {
        #expect(current >= previous - 1e-12)
    }

    let coverFractions = timeline
        .filter { $0.stage == .generatingCovers }
        .map(\.fraction)
    #expect(coverFractions.allSatisfy { $0 >= 0.8 - 1e-12 && $0 <= 1.0 + 1e-12 })
    #expect(abs(coverFractions[0] - 0.8) < 1e-12)
    #expect(abs(coverFractions[2] - 0.85) < 1e-12)
    #expect(abs(coverFractions[3] - 0.9) < 1e-12)
    #expect(abs(coverFractions[4] - 0.9) < 1e-12)
    #expect(abs(coverFractions[5] - 0.95) < 1e-12)
    #expect(abs(coverFractions[6] - 1.0) < 1e-12)

    // A stage with nothing to do sits at its own start and is stepped over.
    #expect(TaskIndexProgress(stage: .readingVideoInfo).fraction == 0.6)
    #expect(
        TaskIndexProgress(
            stage: .generatingCovers,
            folderName: "Anime",
            stageCompleted: 12,
            stageTotal: 40,
            stageSliceIndex: 1,
            stageSliceCount: 2
        ).label == "\(L("index.stage.covers"))  Anime  12 / 40"
    )
    #expect(
        TaskIndexProgress(stage: .scanningFiles, folderName: "Anime").label
            == "\(L("index.stage.scanning"))  Anime"
    )
}

@MainActor
@Test
func aRunningRenameCannotBeRemoved() throws {
    let (store, databaseURL) = try makeTaskQueueStore()
    defer { removeTemporaryDatabase(at: databaseURL) }

    store.enqueueRename(showFolderRename, oldPaths: ["/Videos/Show"], newPaths: ["/Videos/Show Renamed"])
    let running = try #require(store.current.first)
    #expect(running.record.state == .running)

    store.removeCurrentTask(id: running.id)

    #expect(store.current.map(\.id) == [running.id])
    #expect(store.incomplete.isEmpty)
}

@MainActor
@Test
func taskRecordTitlesAndIconsFollowRedesignSpecification() throws {
    let ankiRecord = TaskRecord(
        id: 1,
        kind: .ankiExport,
        fileName: "japanese_core_2k.apkg",
        folderPath: "/Exports",
        itemCount: 500,
        state: .queued,
        errorMessage: nil,
        createdAt: Date(),
        stateChangedAt: Date()
    )
    #expect(ankiRecord.icon == .ankiStar)
    #expect(ankiRecord.titleActionPrefix == "Export to Anki: ")
    #expect(ankiRecord.titleTargetName == "japanese_core_2k.apkg")
    #expect(ankiRecord.displayTitle == "Export to Anki: japanese_core_2k.apkg")

    let renameFolderRecord = TaskRecord(
        id: 2,
        kind: .renameFolder,
        fileName: "Season 01 [FLAC]",
        folderPath: "",
        itemCount: 1,
        state: .queued,
        errorMessage: nil,
        createdAt: Date(),
        stateChangedAt: Date(),
        oldPaths: ["/Videos/Season 01"],
        newPaths: ["/Videos/Season 01 [FLAC]"]
    )
    #expect(renameFolderRecord.icon == .pencilSimple)
    #expect(renameFolderRecord.titleActionPrefix == "Rename Folder: ")
    #expect(renameFolderRecord.titleTargetName == "Season 01 [FLAC]")
    #expect(renameFolderRecord.displayTitle == "Rename Folder: Season 01 [FLAC]")

    let renameFilesRecord = TaskRecord(
        id: 3,
        kind: .renameFiles,
        fileName: "ep01-remastered",
        folderPath: "",
        itemCount: 2,
        state: .queued,
        errorMessage: nil,
        createdAt: Date(),
        stateChangedAt: Date(),
        oldPaths: ["/Videos/ep01.mkv", "/Videos/ep01.srt"],
        newPaths: ["/Videos/ep01-remastered.mkv", "/Videos/ep01-remastered.srt"]
    )
    #expect(renameFilesRecord.icon == .pencilSimple)
    #expect(renameFilesRecord.titleActionPrefix == "Rename Files: ")
    #expect(renameFilesRecord.titleTargetName == "ep01-remastered")
    #expect(renameFilesRecord.displayTitle == "Rename Files: ep01-remastered")

    let indexRecord = TaskRecord(
        id: 4,
        kind: .index,
        fileName: "",
        folderPath: "",
        itemCount: 0,
        state: .running,
        errorMessage: nil,
        createdAt: Date(),
        stateChangedAt: Date(),
        oldPaths: ["/Videos/Anime"]
    )
    #expect(indexRecord.icon == .arrowClockwise)
    #expect(indexRecord.titleActionPrefix == "Index All")
    #expect(indexRecord.titleTargetName == "")
    #expect(indexRecord.displayTitle == "Index All")

    let indexFolderRecord = TaskRecord(
        id: 7,
        kind: .index,
        fileName: "Anime",
        folderPath: "",
        itemCount: 0,
        state: .running,
        errorMessage: nil,
        createdAt: Date(),
        stateChangedAt: Date(),
        oldPaths: ["/Videos/Anime"]
    )
    #expect(indexFolderRecord.icon == .arrowClockwise)
    #expect(indexFolderRecord.titleActionPrefix == "Index: ")
    #expect(indexFolderRecord.titleTargetName == "Anime")
    #expect(indexFolderRecord.displayTitle == "Index: Anime")

    let addFolderRecord = TaskRecord(
        id: 5,
        kind: .addFolder,
        fileName: "Documentary 2026",
        folderPath: "",
        itemCount: 0,
        state: .queued,
        errorMessage: nil,
        createdAt: Date(),
        stateChangedAt: Date(),
        oldPaths: ["/Videos/Documentary 2026"]
    )
    #expect(addFolderRecord.icon == .folderPlus)
    #expect(addFolderRecord.titleActionPrefix == "Add Folder: ")
    #expect(addFolderRecord.titleTargetName == "Documentary 2026")
    #expect(addFolderRecord.displayTitle == "Add Folder: Documentary 2026")

    let removeFolderRecord = TaskRecord(
        id: 6,
        kind: .removeFolder,
        fileName: "OldArchiveFolder",
        folderPath: "",
        itemCount: 0,
        state: .completed,
        errorMessage: nil,
        createdAt: Date(),
        stateChangedAt: Date(),
        oldPaths: ["/Videos/OldArchiveFolder"]
    )
    #expect(removeFolderRecord.icon == .folderMinus)
    #expect(removeFolderRecord.titleActionPrefix == "Remove: ")
    #expect(removeFolderRecord.titleTargetName == "OldArchiveFolder")
    #expect(removeFolderRecord.displayTitle == "Remove: OldArchiveFolder")
}

@MainActor
@Test
func enqueueingLibraryTasksPopulatesFileNameForTitles() throws {
    let (store, databaseURL) = try makeTaskQueueStore()
    defer { removeTemporaryDatabase(at: databaseURL) }

    store.enqueueRename(
        .folder(path: "/Videos/Original", newName: "RenamedFolder"),
        oldPaths: ["/Videos/Original"],
        newPaths: ["/Videos/RenamedFolder"]
    )
    let folderTask = try #require(store.current.first)
    #expect(folderTask.record.fileName == "RenamedFolder")
    #expect(folderTask.record.titleTargetName == "RenamedFolder")
}

@MainActor
@Test
func enqueueIndexFolderPopulatesFolderNameAndRunsSingleFolderRunner() async throws {
    let (store, databaseURL) = try makeTaskQueueStore()
    defer { removeTemporaryDatabase(at: databaseURL) }

    var indexedFolders: [URL] = []
    store.runIndexFolder = { folders, _ in
        indexedFolders = folders
        return TaskIndexResult(folderCount: 1, videoCount: 2, subtitleCount: 3)
    }

    #expect(store.enqueueIndexFolder(showRootFolder))
    let running = try #require(store.current.first)
    #expect(running.record.kind == .index)
    #expect(running.record.fileName == "Show")
    #expect(running.record.displayTitle == "Index: Show")
    #expect(running.record.oldPaths == ["/Videos/Show"])
    #expect(running.canBeRemovedWhileRunning)
    #expect(!store.enqueueIndexAll())

    await waitUntil { store.current.isEmpty }
    #expect(indexedFolders == [showRootFolder.standardizedMediaURL])
    #expect(store.completed.first?.displayTitle == "Index: Show")
    #expect(store.completed.first?.folderCount == 1)
    #expect(store.completed.first?.videoCount == 2)
    #expect(store.completed.first?.itemCount == 3)
}

@MainActor
@Test
func enqueueAddFoldersStartsFirstAndQueuesRemainingInOrder() async throws {
    let (holdingStore, holdingDBURL) = try makeTaskQueueStore()
    defer { removeTemporaryDatabase(at: holdingDBURL) }

    let accepted = holdingStore.enqueueAddFolders([
        URL(fileURLWithPath: "/WebDAV/Anime/Season 1"),
        URL(fileURLWithPath: "/WebDAV/Anime/Season 2"),
        URL(fileURLWithPath: "/WebDAV/Anime/OVA")
    ])
    #expect(accepted)
    #expect(holdingStore.current.count == 3)
    #expect(holdingStore.current.map(\.record.fileName) == ["Season 1", "Season 2", "OVA"])
    #expect(holdingStore.current.map(\.record.state) == [.running, .queued, .queued])

    var cancelledQueuedFolders: [String] = []
    holdingStore.onCancelQueuedAddFolder = { url in
        cancelledQueuedFolders.append(url.path)
    }
    holdingStore.removeCurrentTask(id: holdingStore.current[2].id)
    #expect(cancelledQueuedFolders == ["/WebDAV/Anime/OVA"])
    #expect(holdingStore.current.count == 2)

    let (finishingStore, finishingDBURL) = try makeTaskQueueStore(
        runAddFolder: { _, _ in TaskIndexResult(videoCount: 1, subtitleCount: 1) }
    )
    defer { removeTemporaryDatabase(at: finishingDBURL) }

    #expect(finishingStore.enqueueAddFolders([
        URL(fileURLWithPath: "/WebDAV/Anime/Season 1"),
        URL(fileURLWithPath: "/WebDAV/Anime/Season 2")
    ]))
    await waitUntil { finishingStore.current.isEmpty }
    #expect(finishingStore.completed.map(\.fileName) == ["Season 2", "Season 1"])
}

@MainActor
@Test
func taskRecordTypeTitleAndDetailHelpersFollowSpecification() async throws {
    defer { AppLocalization.apply(.english) }
    AppLocalization.apply(.english)

    let now = Date()
    let ankiRecord = TaskRecord(
        id: 1,
        kind: .ankiExport,
        fileName: "japanese_core_2k.apkg",
        folderPath: "/Exports",
        itemCount: 4,
        state: .running,
        errorMessage: nil,
        createdAt: now,
        startedAt: now,
        stateChangedAt: now
    )
    #expect(ankiRecord.typeTitle == "Export to Anki")
    #expect(ankiRecord.statusDetailText == "In Progress")

    let renameFolderRecord = TaskRecord(
        id: 2,
        kind: .renameFolder,
        fileName: "Season 01 [FLAC]",
        folderPath: "",
        itemCount: 1,
        state: .queued,
        errorMessage: nil,
        createdAt: now,
        stateChangedAt: now,
        oldPaths: ["/Videos/Season 01"],
        newPaths: ["/Videos/Season 01 [FLAC]"]
    )
    #expect(renameFolderRecord.typeTitle == "Rename Folder")
    #expect(renameFolderRecord.statusDetailText == "Queued")

    let renameFilesFromOldPath = TaskRecord(
        id: 3,
        kind: .renameFiles,
        fileName: "ep01-remastered",
        folderPath: "",
        itemCount: 2,
        state: .completed,
        errorMessage: nil,
        createdAt: now,
        startedAt: now,
        stateChangedAt: now,
        oldPaths: ["/Videos/Anime/ep01.mkv", "/Videos/Anime/ep01.srt"],
        newPaths: ["/Videos/Anime/ep01-remastered.mkv", "/Videos/Anime/ep01-remastered.srt"]
    )
    #expect(renameFilesFromOldPath.typeTitle == "Rename Files")
    #expect(renameFilesFromOldPath.statusDetailText == "Completed")
    #expect(renameFilesFromOldPath.renameFilesLocation == "/Videos/Anime")

    let renameFilesExplicitFolder = TaskRecord(
        id: 31,
        kind: .renameFiles,
        fileName: "ep01",
        folderPath: "/Custom/Location",
        itemCount: 1,
        state: .completed,
        errorMessage: nil,
        createdAt: now,
        startedAt: now,
        stateChangedAt: now
    )
    #expect(renameFilesExplicitFolder.renameFilesLocation == "/Custom/Location")

    let renameFilesEmptyLocation = TaskRecord(
        id: 32,
        kind: .renameFiles,
        fileName: "ep01",
        folderPath: "",
        itemCount: 0,
        state: .incomplete,
        errorMessage: "Failed",
        createdAt: now,
        stateChangedAt: now
    )
    #expect(renameFilesEmptyLocation.renameFilesLocation == "-")
    #expect(renameFilesEmptyLocation.statusDetailText == "Incomplete")

    let indexAllRecord = TaskRecord(
        id: 4,
        kind: .index,
        fileName: "",
        folderPath: "",
        itemCount: 0,
        state: .running,
        errorMessage: nil,
        createdAt: now,
        startedAt: now,
        stateChangedAt: now,
        oldPaths: ["/Videos/Anime", "/Videos/Movies"]
    )
    #expect(indexAllRecord.typeTitle == "Index All")

    let indexFolderRecord = TaskRecord(
        id: 5,
        kind: .index,
        fileName: "Anime",
        folderPath: "",
        itemCount: 0,
        state: .running,
        errorMessage: nil,
        createdAt: now,
        startedAt: now,
        stateChangedAt: now,
        oldPaths: ["/Videos/Anime"]
    )
    #expect(indexFolderRecord.typeTitle == "Index")

    let addFolderRecord = TaskRecord(
        id: 6,
        kind: .addFolder,
        fileName: "Documentary 2026",
        folderPath: "",
        itemCount: 0,
        state: .running,
        errorMessage: nil,
        createdAt: now,
        startedAt: now,
        stateChangedAt: now,
        oldPaths: ["/Videos/Documentary 2026"]
    )
    #expect(addFolderRecord.typeTitle == "Add Folder")

    let removeFolderRecord = TaskRecord(
        id: 7,
        kind: .removeFolder,
        fileName: "OldArchiveFolder",
        folderPath: "",
        itemCount: 0,
        state: .running,
        errorMessage: nil,
        createdAt: now,
        startedAt: now,
        stateChangedAt: now,
        oldPaths: ["/Videos/OldArchiveFolder"]
    )
    #expect(removeFolderRecord.typeTitle == "Remove Folder")

    let zeroItemAnkiRecord = ankiRecord.withMediaCounts(videoCount: 0, itemCount: 0)
    let defaultProgress = TaskProgressModel()
    #expect(zeroItemAnkiRecord.runningProgressFraction(progress: defaultProgress) == 0)
    #expect(removeFolderRecord.runningStageText(progress: defaultProgress) == L("task.progress.removing"))
    #expect(removeFolderRecord.runningProgressFraction(progress: defaultProgress) == 0)

    let (store, databaseURL) = try makeTaskQueueStore(
        runExport: { _, _, _, onItemExported in
            onItemExported(2)
        },
        runRename: { _, onStage in
            onStage(.renaming)
        }
    )
    defer { removeTemporaryDatabase(at: databaseURL) }

    store.enqueueAnkiExport(
        items: exportItems(4),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/First.apkg")
    )
    store.enqueueRename(
        showFolderRename,
        oldPaths: ["/Videos/Show"],
        newPaths: ["/Videos/Show Renamed"]
    )

    let runningExport = try #require(store.current.first(where: { $0.record.kind == .ankiExport }))
    let runningRename = try #require(store.current.first(where: { $0.record.kind == .renameFolder }))
    await store.waitUntilIdle()

    #expect(runningExport.record.runningStageText(progress: runningExport.progress) == L("task.progress.exported.other", 2, 4, 0))
    #expect(runningExport.record.runningProgressFraction(progress: runningExport.progress) == 0.5)
    #expect(runningRename.record.runningStageText(progress: runningRename.progress) == TaskRenameStage.renaming.label)
    #expect(runningRename.record.runningProgressFraction(progress: runningRename.progress) == 0.5)
    #expect(indexFolderRecord.runningStageText(progress: defaultProgress) == defaultProgress.indexProgress.label)
    #expect(indexFolderRecord.runningProgressFraction(progress: defaultProgress) == defaultProgress.indexProgress.fraction)
}

@MainActor
@Test
func ankiExportTracksSucceededAndFailedCountsAcrossRunningCompletedAndIncompleteStates() async throws {
    let (store, databaseURL) = try makeTaskQueueStore(
        runExport: { items, _, destinationURL, onProgress in
            if destinationURL.lastPathComponent == "AllFailed.apkg" {
                onProgress(AnkiExportResult(succeededCount: 0, failedCount: items.count))
                throw AnkiPackageExportError.allCardsFailed
            }
            onProgress(AnkiExportResult(succeededCount: 2, failedCount: 1))
            onProgress(AnkiExportResult(succeededCount: 8, failedCount: 2))
        }
    )
    defer { removeTemporaryDatabase(at: databaseURL) }

    // Check running stage text and progress fraction when some cards fail.
    let progress = TaskProgressModel()
    let sampleRunningRecord = TaskRecord(
        id: 1,
        kind: .ankiExport,
        fileName: "Sample.apkg",
        folderPath: "/Exports",
        itemCount: 10,
        state: .running,
        errorMessage: nil,
        createdAt: Date(),
        startedAt: Date(),
        stateChangedAt: Date()
    )
    progress.exportedCount = 3
    progress.failedCount = 1
    #expect(
        sampleRunningRecord.runningStageText(progress: progress)
            == L("task.progress.exported.other", 3, 10, 1)
    )
    #expect(sampleRunningRecord.runningProgressFraction(progress: progress) == 0.4)

    store.enqueueAnkiExport(
        items: exportItems(10),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/Partial.apkg")
    )
    store.enqueueAnkiExport(
        items: exportItems(10),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/AllFailed.apkg")
    )
    await store.waitUntilIdle()

    let completedRecord = try #require(store.completed.first(where: { $0.fileName == "Partial.apkg" }))
    #expect(completedRecord.itemCount == 10)
    #expect(completedRecord.failedCount == 2)
    #expect(completedRecord.ankiSucceededCount == 8)
    #expect(completedRecord.ankiFailedCount == 2)

    let failedRecord = try #require(store.incomplete.first(where: { $0.fileName == "AllFailed.apkg" }))
    #expect(failedRecord.itemCount == 10)
    #expect(failedRecord.failedCount == 10)
    #expect(failedRecord.ankiSucceededCount == 0)
    #expect(failedRecord.ankiFailedCount == 10)
    #expect(failedRecord.displayErrorMessage == L("export.error.all_cards_failed"))

    // Reopening from the database preserves both completed and incomplete counts.
    let reopenedDatabase = try TaskRecordDatabase(path: databaseURL)
    let reopenedStore = TaskQueueStore(database: reopenedDatabase)
    reopenedStore.loadPersistedRecords()
    let reopenedCompleted = try #require(reopenedStore.completed.first(where: { $0.fileName == "Partial.apkg" }))
    #expect(reopenedCompleted.ankiSucceededCount == 8)
    #expect(reopenedCompleted.ankiFailedCount == 2)
    let reopenedFailed = try #require(reopenedStore.incomplete.first(where: { $0.fileName == "AllFailed.apkg" }))
    #expect(reopenedFailed.ankiSucceededCount == 0)
    #expect(reopenedFailed.ankiFailedCount == 10)
}

@MainActor
@Test
func taskDetailSelectionAndSnapshotTrackLiveTransitionsAndCleanup() async throws {
    let (store, databaseURL) = try makeTaskQueueStore()
    defer { removeTemporaryDatabase(at: databaseURL) }

    // Unknown ID is ignored.
    store.openTaskDetail(id: 999_999)
    #expect(store.detailTaskID == nil)
    #expect(store.taskDetailSnapshot(for: 999_999) == nil)

    store.enqueueAnkiExport(
        items: exportItems(2),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/First.apkg")
    )
    store.enqueueAnkiExport(
        items: exportItems(3),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/Second.apkg")
    )

    let firstID = try #require(store.current.first?.id)
    let secondID = try #require(store.current.last?.id)

    // Open detail on the second task while it is queued.
    store.openTaskDetail(id: secondID)
    #expect(store.detailTaskID == secondID)
    let queuedSnapshot = try #require(store.taskDetailSnapshot(for: secondID))
    #expect(queuedSnapshot.record.state == .queued)
    #expect(queuedSnapshot.progress != nil)

    // Remove first task -> second task transitions from queued to running while detail stays open.
    store.removeCurrentTask(id: firstID)
    await waitUntil { store.current.first?.id == secondID && store.current.first?.record.state == .running }

    #expect(store.detailTaskID == secondID)
    let runningSnapshot = try #require(store.taskDetailSnapshot(for: secondID))
    #expect(runningSnapshot.record.state == .running)
    #expect(runningSnapshot.progress != nil)

    // Enqueue a third task that will finish immediately once started, then remove second task.
    store.runExport = { _, _, _, _ in }
    store.enqueueAnkiExport(
        items: exportItems(1),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/Third.apkg")
    )
    let thirdID = try #require(store.current.last?.id)

    // Removing second task transitions it from running to incomplete while detailTaskID remains secondID,
    // and lets third task start and complete into Completed.
    store.removeCurrentTask(id: secondID)
    await waitUntil { store.current.isEmpty }

    #expect(store.detailTaskID == secondID)
    let incompleteSnapshot = try #require(store.taskDetailSnapshot(for: secondID))
    #expect(incompleteSnapshot.record.state == .incomplete)
    #expect(incompleteSnapshot.progress == nil)

    store.openTaskDetail(id: thirdID)
    #expect(store.detailTaskID == thirdID)
    let completedSnapshot = try #require(store.taskDetailSnapshot(for: thirdID))
    #expect(completedSnapshot.record.state == .completed)
    #expect(completedSnapshot.progress == nil)

    // Deleting a different record keeps detailTaskID intact; deleting the viewed record clears it.
    store.deleteRecord(id: firstID)
    #expect(store.detailTaskID == thirdID)
    store.deleteRecord(id: thirdID)
    #expect(store.detailTaskID == nil)
    #expect(store.taskDetailSnapshot(for: thirdID) == nil)

    // closeTaskDetail() and closePanel() both clear detailTaskID.
    store.openPanel()
    store.openTaskDetail(id: secondID)
    #expect(store.detailTaskID == secondID)
    store.closeTaskDetail()
    #expect(store.detailTaskID == nil)

    store.openTaskDetail(id: secondID)
    #expect(store.detailTaskID == secondID)
    store.closePanel()
    #expect(store.detailTaskID == nil)
    #expect(!store.isPanelOpen)
}

@MainActor
@Test
func startedAtIsNilWhileQueuedSetWhenRunningAndPreservedInHistory() async throws {
    let (store, databaseURL) = try makeTaskQueueStore()
    defer { removeTemporaryDatabase(at: databaseURL) }

    store.enqueueAnkiExport(
        items: exportItems(1),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/First.apkg")
    )
    store.enqueueAnkiExport(
        items: exportItems(1),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/Second.apkg")
    )
    store.enqueueAnkiExport(
        items: exportItems(1),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/Third.apkg")
    )

    let firstEntry = try #require(store.current.first)
    let secondEntry = try #require(store.current.dropFirst().first)
    let thirdEntry = try #require(store.current.last)

    #expect(firstEntry.record.state == .running)
    let firstStartedAt = try #require(firstEntry.record.startedAt)
    #expect(secondEntry.record.state == .queued)
    #expect(secondEntry.record.startedAt == nil)
    #expect(thirdEntry.record.state == .queued)
    #expect(thirdEntry.record.startedAt == nil)

    // Cancelling a queued task leaves startedAt as nil in Incomplete.
    store.removeCurrentTask(id: thirdEntry.id)
    let cancelledQueued = try #require(store.incomplete.first(where: { $0.id == thirdEntry.id }))
    #expect(cancelledQueued.startedAt == nil)

    // Configure the next export to complete immediately, then cancel the running first task.
    store.runExport = { _, _, _, _ in }
    store.removeCurrentTask(id: firstEntry.id)
    await waitUntil { store.current.isEmpty }

    // Cancelling the running first task preserves its startedAt in Incomplete.
    let cancelledRunning = try #require(store.incomplete.first(where: { $0.id == firstEntry.id }))
    #expect(cancelledRunning.startedAt == firstStartedAt)

    // Completing the second task preserves its non-nil startedAt in Completed.
    let completedSecond = try #require(store.completed.first(where: { $0.id == secondEntry.id }))
    #expect(completedSecond.startedAt != nil)
}

@MainActor
@Test
func taskErrorsPersistAsPayloadsAndSwitchLanguagesDynamicallyAcrossReload() async throws {
    defer { AppLocalization.apply(.english) }
    AppLocalization.apply(.simplifiedChinese)

    let databaseURL = taskQueueTestDatabaseURL()
    defer { removeTemporaryDatabase(at: databaseURL) }
    try DatabaseBootstrap.prepare(at: databaseURL)
    #expect(DatabaseBootstrap.currentSchemaVersion == 72)

    let cases: [(name: String, error: Error, requiredArgs: [String])] = [
        ("AllFailed.apkg", AnkiPackageExportError.allCardsFailed, []),
        ("ProcessExit.apkg", AnkiPackageExportError.processFailed("ffmpeg", 2), ["ffmpeg", "2"]),
        ("RenameConflict", LibraryRenameConflict.destinationExists(name: "Show Renamed"), ["Show Renamed"]),
        ("LocalMissing", SubtitleFileScanningError.volumeDisconnected("/Volumes/External/Missing"), ["/Volumes/External/Missing"]),
        ("VideoMatch", SubtitleIndexingError.incomplete(
            path: "/Videos/Show",
            stage: .videoMatching,
            cause: .scanning(.diskIOError("/Videos/Show"))
        ), ["/Videos/Show"]),
        ("WebDAV503", SubtitleIndexingError.incomplete(
            path: "webdav://nas/Shows",
            stage: .libraryScan,
            cause: .webdav(.httpError(statusCode: 503))
        ), ["503", "webdav://nas/Shows"]),
        ("SMBAuth", SubtitleIndexingError.incomplete(
            path: "smb://nas/Shows",
            stage: .libraryScan,
            cause: .smb(.authenticationFailed)
        ), ["SMB", "smb://nas/Shows"]),
        ("FTPExists", FTPError.targetAlreadyExists, ["FTP"]),
        ("NFSDenied", NFSError.authenticationFailed, ["NFS"]),
        ("RemoveFail", LibraryTaskFailure.folderIndexRemovalFailed(SQLiteDatabaseError.executeFailed("disk full")), ["disk full"]),
    ]

    let store = TaskQueueStore(
        database: try TaskRecordDatabase(path: databaseURL),
        runExport: { _, _, url, _ in
            if url.lastPathComponent == "Hold.apkg" {
                try await Task.sleep(nanoseconds: .max)
            }
            if let match = cases.first(where: { $0.name == url.lastPathComponent }) {
                throw match.error
            }
        },
        runRename: { _, _ in throw LibraryRenameConflict.destinationExists(name: "Show Renamed") },
        runIndex: { folders, _ in
            let target = folders.first?.path ?? ""
            if let match = cases.first(where: { target.hasSuffix($0.name) }) {
                throw match.error
            }
            return .zero
        },
        runRemoveFolder: { _ in throw LibraryTaskFailure.folderIndexRemovalFailed(SQLiteDatabaseError.executeFailed("disk full")) }
    )

    store.enqueueAnkiExport(items: exportItems(1), options: AnkiExportOptions(), destinationURL: URL(fileURLWithPath: "/Exports/AllFailed.apkg"))
    store.enqueueAnkiExport(items: exportItems(1), options: AnkiExportOptions(), destinationURL: URL(fileURLWithPath: "/Exports/ProcessExit.apkg"))
    await store.waitUntilIdle()
    store.enqueueRename(showFolderRename, oldPaths: ["/Videos/Show"], newPaths: ["/Videos/Show Renamed"])
    await store.waitUntilIdle()
    for name in ["LocalMissing", "VideoMatch", "WebDAV503", "SMBAuth", "FTPExists", "NFSDenied"] {
        store.resolveIndexAllFolders = { [URL(fileURLWithPath: "/Test/\(name)")] }
        store.enqueueIndexAll()
        await store.waitUntilIdle()
    }
    store.enqueueRemoveFolder(showRootFolder)
    await store.waitUntilIdle()

    // Leave one queued export and one running export to exercise relaunch closeout and cancellation.
    store.enqueueAnkiExport(items: exportItems(1), options: AnkiExportOptions(), destinationURL: URL(fileURLWithPath: "/Exports/Hold.apkg"))
    store.enqueueAnkiExport(items: exportItems(1), options: AnkiExportOptions(), destinationURL: URL(fileURLWithPath: "/Exports/Cancelled.apkg"))
    let queuedID = try #require(store.current.last?.id)
    store.removeCurrentTask(id: queuedID)

    let reloaded = TaskQueueStore(database: try TaskRecordDatabase(path: databaseURL))
    reloaded.loadPersistedRecords()
    #expect(reloaded.incomplete.count == cases.count + 2)

    let holdRecord = try #require(reloaded.incomplete.first { $0.fileName == "Hold.apkg" })
    let cancelledRecord = try #require(reloaded.incomplete.first { $0.fileName == "Cancelled.apkg" })

    for language in [AppLanguage.english, .simplifiedChinese, .traditionalChinese] {
        AppLocalization.apply(language)
        #expect(holdRecord.displayErrorMessage == L("task.error.interrupted"))
        #expect(cancelledRecord.displayErrorMessage == L("task.error.cancelled"))
        for item in cases {
            let record = reloaded.incomplete.first { $0.fileName == item.name || $0.oldPaths.first?.hasSuffix(item.name) == true || ($0.kind == .renameFolder && item.name == "RenameConflict") || ($0.kind == .removeFolder && item.name == "RemoveFail") }
            let resolved = try #require(record?.displayErrorMessage)
            #expect(!resolved.hasPrefix("{"))
            for arg in item.requiredArgs {
                #expect(resolved.contains(arg), "Missing arg \(arg) in \(language): \(resolved)")
            }
        }
    }

    // Verify outputs actually switch across all three languages for representative records.
    let renderAcrossLanguages: (TaskRecord) -> [String?] = { record in
        [AppLanguage.english, .simplifiedChinese, .traditionalChinese].map { lang in
            AppLocalization.apply(lang)
            return record.displayErrorMessage
        }
    }
    for target in [holdRecord, cancelledRecord, try #require(reloaded.incomplete.first { $0.fileName == "ProcessExit.apkg" }), try #require(reloaded.incomplete.first { $0.oldPaths.first?.hasSuffix("WebDAV503") == true })] {
        let rendered = renderAcrossLanguages(target)
        #expect(Set(rendered.compactMap { $0 }).count == 3)
    }
}

@Test
func legacyAndMalformedTaskErrorPayloadsFallbackSafely() {
    defer { AppLocalization.apply(.english) }
    AppLocalization.apply(.simplifiedChinese)

    let deepNested = (0..<5).reduce("base error") { inner, _ in
        TaskErrorCodec.encoded(key: "status.folder_index_removal_failed", args: [inner])
    }
    let fallbackInputs = [
        "Cancelled by user",
        "{legacy plain text without json structure}",
        #"{"cueSeekerTaskError":99,"key":"task.error.cancelled"}"#,
        #"{"cueSeekerTaskError":1,"key":"task.error.nonexistent_key"}"#,
        #"{"cueSeekerTaskError":1,"key":"rename.error.exists"}"#,
        #"{"cueSeekerTaskError":1,"key":"task.error.cancelled","args":["extra"]}"#,
        #"{"cueSeekerTaskError":1,"key":"task.progress.exported.other","args":["1","2"]}"#,
        #"{"cueSeekerTaskError":1,"key":"export.error.process_exit","args":["ffmpeg","not_an_int"]}"#,
    ]
    for input in fallbackInputs {
        #expect(TaskErrorCodec.displayText(for: input) == input)
    }
    let renderedDeep = TaskErrorCodec.displayText(for: deepNested)
    #expect(renderedDeep.contains(#""cueSeekerTaskError":1"#))
}

@Test
func taskErrorDiagnosticLogTextUsesReadableEnglishWithoutRawJSON() {
    defer { AppLocalization.apply(.english) }
    AppLocalization.apply(.simplifiedChinese)

    let samples: [Error] = [
        AnkiPackageExportError.processFailed("ffmpeg", 1),
        SubtitleIndexingError.incomplete(path: "webdav://nas/Shows", stage: .libraryScan, cause: .webdav(.httpError(statusCode: 404))),
        LibraryTaskFailure.folderIndexRemovalFailed(WebDAVError.authenticationFailed),
    ]
    for error in samples {
        let encoded = TaskErrorCodec.encoded(for: error)
        let logText = TaskErrorCodec.englishText(for: encoded)
        #expect(!logText.hasPrefix("{"))
        #expect(!logText.contains("cueSeekerTaskError"))
    }
    #expect(TaskErrorCodec.englishText(for: TaskErrorCodec.encoded(for: AnkiPackageExportError.processFailed("ffmpeg", 1))) == "ffmpeg failed (code 1).")
}

@MainActor
@Test
func ankiExportSingleCardPluralizationAndHistoricalErrorPayloadsDecodeAcrossLanguages() {
    defer { AppLocalization.apply(.english) }
    AppLocalization.apply(.english)

    let singleCardQueued = TaskRecord(
        id: 101,
        kind: .ankiExport,
        fileName: "One.apkg",
        folderPath: "/Exports",
        itemCount: 1,
        state: .queued,
        errorMessage: nil,
        createdAt: Date(),
        startedAt: nil,
        stateChangedAt: Date()
    )
    #expect(singleCardQueued.queuedSummaryText == "Queued  1 card")

    let singleCardProgress = TaskProgressModel()
    singleCardProgress.exportedCount = 0
    singleCardProgress.failedCount = 1
    #expect(singleCardQueued.runningStageText(progress: singleCardProgress) == "0 / 1 card exported, 1 failed")

    let singleCardCompleted = TaskRecord(
        id: 102,
        kind: .ankiExport,
        fileName: "One.apkg",
        folderPath: "/Exports",
        itemCount: 1,
        failedCount: 0,
        state: .completed,
        errorMessage: nil,
        createdAt: Date(),
        startedAt: Date(),
        stateChangedAt: Date()
    )
    #expect(singleCardCompleted.historySubtitleText.hasPrefix("1 card  "))

    let enBundle = AppLocalization.bundle(for: .english)
    let zhHansBundle = AppLocalization.bundle(for: .simplifiedChinese)
    let zhHantBundle = AppLocalization.bundle(for: .traditionalChinese)

    // Single-card failure vs historical persisted multi-card failure payload.
    let encodedSingleFail = TaskErrorCodec.encoded(for: AnkiPackageExportError.singleCardFailed)
    let legacyAllFailed = #"{"cueSeekerTaskError":1,"key":"export.error.all_cards_failed"}"#
    #expect(TaskErrorCodec.displayText(for: encodedSingleFail, bundle: enBundle) == "Failed to export card.")
    #expect(TaskErrorCodec.displayText(for: legacyAllFailed, bundle: enBundle) == "All cards failed to export.")

    // Unified packageWriteFailed and historical 4 SQLite write error keys decode through package_write.
    let packageWritePayloads = [
        TaskErrorCodec.encoded(for: AnkiPackageExportError.packageWriteFailed("disk full")),
    ] + [
        "export.error.database_execute",
        "export.error.database_prepare",
        "export.error.database_bind",
        "export.error.database_write",
    ].map { #"{"cueSeekerTaskError":1,"key":"\#($0)","args":["disk full"]}"# }
    for payload in packageWritePayloads {
        #expect(TaskErrorCodec.displayText(for: payload, bundle: enBundle) == "Couldn’t write Anki package data: disk full")
        #expect(TaskErrorCodec.displayText(for: payload, bundle: zhHansBundle) == "无法写入 Anki 导出数据：disk full")
        #expect(TaskErrorCodec.displayText(for: payload, bundle: zhHantBundle) == "無法寫入 Anki 匯出資料：disk full")
    }

    // Historical indexing incomplete payload retains args=[cause, path] ordering (%2$@ path, %1$@ cause).
    let legacyScanPayload = #"{"cueSeekerTaskError":1,"key":"task.error.indexing.library_scan_incomplete","args":["Permission denied.","/Media"]}"#
    let legacyMatchPayload = #"{"cueSeekerTaskError":1,"key":"task.error.indexing.video_matching_incomplete","args":["Permission denied.","/Media"]}"#
    #expect(TaskErrorCodec.displayText(for: legacyScanPayload, bundle: enBundle) == "Couldn’t finish scanning “/Media”. Index was not updated: Permission denied.")
    #expect(TaskErrorCodec.displayText(for: legacyMatchPayload, bundle: enBundle) == "Couldn’t finish matching videos in “/Media”. Index was not updated: Permission denied.")
    #expect(TaskErrorCodec.displayText(for: legacyScanPayload, bundle: zhHansBundle) == "未能完成扫描“/Media”，索引未更新：Permission denied.")
    #expect(TaskErrorCodec.displayText(for: legacyMatchPayload, bundle: zhHansBundle) == "未能完成匹配“/Media”中的视频，索引未更新：Permission denied.")
    #expect(TaskErrorCodec.displayText(for: legacyScanPayload, bundle: zhHantBundle) == "未能完成掃描「/Media」，索引未更新：Permission denied.")
    #expect(TaskErrorCodec.displayText(for: legacyMatchPayload, bundle: zhHantBundle) == "未能完成配對「/Media」中的影片，索引未更新：Permission denied.")
}

#if DEBUG
@Test
func debugTaskDelayIgnoresUnsetOrNonPositiveValuesAndHonorsPositiveAndCancelledWaits() async throws {
    let nonWaitingEnvironments: [[String: String]] = [
        [:],
        ["CUESEEKER_DEBUG_TASK_DELAY_SECONDS": ""],
        ["CUESEEKER_DEBUG_TASK_DELAY_SECONDS": "   "],
        ["CUESEEKER_DEBUG_TASK_DELAY_SECONDS": "0"],
        ["CUESEEKER_DEBUG_TASK_DELAY_SECONDS": "-3"],
        ["CUESEEKER_DEBUG_TASK_DELAY_SECONDS": "abc"],
        ["CUESEEKER_DEBUG_TASK_DELAY_SECONDS": "NaN"],
        ["CUESEEKER_DEBUG_TASK_DELAY_SECONDS": "Infinity"],
    ]
    for env in nonWaitingEnvironments {
        let start = ContinuousClock.now
        try await TaskQueueStore.waitForDebugTaskDelay(environment: env)
        #expect(ContinuousClock.now - start < .milliseconds(100))
    }

    let positiveStart = ContinuousClock.now
    try await TaskQueueStore.waitForDebugTaskDelay(
        environment: ["CUESEEKER_DEBUG_TASK_DELAY_SECONDS": " 0.05 "]
    )
    #expect(ContinuousClock.now - positiveStart >= .milliseconds(40))

    let cancelledWait = Task {
        try await TaskQueueStore.waitForDebugTaskDelay(
            environment: ["CUESEEKER_DEBUG_TASK_DELAY_SECONDS": "15"]
        )
    }
    cancelledWait.cancel()
    await #expect(throws: CancellationError.self) {
        try await cancelledWait.value
    }
}
#endif

@Test
func entryProgressStateResolvesDeterminateIndeterminateAndMixedConcurrencyRules() {
    #expect(TaskEntryProgressState.resolve(runningSamples: []) == .idle)

    // 0% determinate task renders empty frame immediately.
    #expect(
        TaskEntryProgressState.resolve(runningSamples: [
            TaskRunningProgressSample(kind: .ankiExport, fraction: 0)
        ]) == .determinate(0)
    )

    // Single determinate task.
    #expect(
        TaskEntryProgressState.resolve(runningSamples: [
            TaskRunningProgressSample(kind: .index, fraction: 0.45)
        ]) == .determinate(0.45)
    )

    // Two concurrent determinate tasks take their arithmetic mean.
    #expect(
        TaskEntryProgressState.resolve(runningSamples: [
            TaskRunningProgressSample(kind: .ankiExport, fraction: 0.2),
            TaskRunningProgressSample(kind: .addFolder, fraction: 0.8),
        ]) == .determinate(0.5)
    )

    // Indeterminate-only tasks reciprocate.
    for kind: TaskRecordKind in [.removeFolder, .renameFolder, .renameFiles] {
        #expect(
            TaskEntryProgressState.resolve(runningSamples: [
                TaskRunningProgressSample(kind: kind, fraction: 0.5)
            ]) == .indeterminate
        )
    }

    // Mixed concurrent: ignore indeterminate while any determinate task is running.
    #expect(
        TaskEntryProgressState.resolve(runningSamples: [
            TaskRunningProgressSample(kind: .ankiExport, fraction: 0.3),
            TaskRunningProgressSample(kind: .removeFolder, fraction: 0),
        ]) == .determinate(0.3)
    )
    #expect(
        TaskEntryProgressState.resolve(runningSamples: [
            TaskRunningProgressSample(kind: .ankiExport, fraction: 0.6),
            TaskRunningProgressSample(kind: .renameFolder, fraction: 0.5),
        ]) == .determinate(0.6)
    )
}

@MainActor
@Test
func liveQueueEntryProgressIgnoresQueuedTasksAndTransitionsMixedToIndeterminate() async throws {
    let (exportGateStream, exportGateContinuation) = AsyncStream<Void>.makeStream()
    let (removeGateStream, removeGateContinuation) = AsyncStream<Void>.makeStream()
    defer {
        exportGateContinuation.finish()
        removeGateContinuation.finish()
    }

    let (store, databaseURL) = try makeTaskQueueStore(
        runExport: { _, _, _, onItemExported in
            onItemExported(AnkiExportResult(succeededCount: 2, failedCount: 0))
            for await _ in exportGateStream {
                break
            }
        },
        runRemoveFolder: { _ in
            for await _ in removeGateStream {
                break
            }
        }
    )
    defer { removeTemporaryDatabase(at: databaseURL) }

    #expect(store.currentEntryProgressState() == .idle)

    // Queue 2 exports (only first runs; second is queued and excluded) + 1 removeFolder (indeterminate).
    store.enqueueAnkiExport(
        items: exportItems(4),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/First.apkg")
    )
    store.enqueueAnkiExport(
        items: exportItems(4),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/Second.apkg")
    )
    store.enqueueRemoveFolder(showRootFolder)

    await waitUntil { store.current.first?.progress.exportedCount == 2 }
    // Running export is at 50% (2/4), queued export at 0% is ignored, running removeFolder is ignored.
    #expect(store.currentEntryProgressState() == .determinate(0.5))

    // Remove the queued export so only the running export and running removeFolder remain.
    if let queuedExport = store.current.first(where: { $0.record.fileName == "Second.apkg" }) {
        store.removeCurrentTask(id: queuedExport.id)
    }

    // Finish the determinate export while removeFolder continues -> switches seamlessly to indeterminate.
    exportGateContinuation.yield()
    await waitUntil { store.current.count == 1 && store.current.first?.record.kind == .removeFolder }
    #expect(store.current.count == 1)
    #expect(store.currentEntryProgressState() == .indeterminate)

    removeGateContinuation.yield()
    await store.waitUntilIdle()
    #expect(store.currentEntryProgressState() == .idle)
}

@MainActor
@Test
func unreadCountsPersistAcrossRestartFollowAutoLandingPriorityAndSkipViewedTab() async throws {
    let databaseURL = taskQueueTestDatabaseURL()
    defer { removeTemporaryDatabase(at: databaseURL) }
    try DatabaseBootstrap.prepare(at: databaseURL)

    let (holdGateStream, holdGateContinuation) = AsyncStream<Void>.makeStream()
    defer { holdGateContinuation.finish() }

    let store = TaskQueueStore(
        database: try TaskRecordDatabase(path: databaseURL),
        runExport: { _, _, url, _ in
            if url.lastPathComponent == "Fail.apkg" {
                throw AnkiPackageExportError.ffmpegNotFound
            }
            if url.lastPathComponent == "Hold.apkg" {
                for await _ in holdGateStream {
                    break
                }
            }
        }
    )

    // Running/queued tasks do not count toward unread badge.
    store.enqueueAnkiExport(
        items: exportItems(1),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/Hold.apkg")
    )
    #expect(store.remainingTaskCount == 1)
    #expect(store.unreadTaskCount == 0)

    // Manually cancelling a running task while panel is closed increments Incomplete unread.
    store.removeCurrentTask(id: try #require(store.current.first?.id))
    await store.waitUntilIdle()
    #expect(store.unreadCompletedCount == 0)
    #expect(store.unreadIncompleteCount == 1)
    #expect(store.unreadTaskCount == 1)

    // Normal completion increments Completed unread; failure increments Incomplete unread.
    store.enqueueAnkiExport(
        items: exportItems(1),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/Done.apkg")
    )
    store.enqueueAnkiExport(
        items: exportItems(1),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/Fail.apkg")
    )
    await store.waitUntilIdle()
    #expect(store.unreadCompletedCount == 1)
    #expect(store.unreadIncompleteCount == 2)
    #expect(store.unreadTaskCount == 3)

    // Simulate a process crash leaving a running row in SQLite, then relaunch.
    let crashDB = try TaskRecordDatabase(path: databaseURL)
    let interrupted = try crashDB.insertQueuedTask(
        kind: .ankiExport,
        fileName: "Interrupted.apkg",
        folderPath: "/Exports",
        itemCount: 1
    )
    try crashDB.updateState(id: interrupted.id, to: .running)

    let relaunched = TaskQueueStore(
        database: try TaskRecordDatabase(path: databaseURL),
        runExport: { _, _, _, _ in }
    )
    relaunched.loadPersistedRecords()
    #expect(relaunched.unreadCompletedCount == 1)
    #expect(relaunched.unreadIncompleteCount == 3)
    #expect(relaunched.unreadTaskCount == 4)

    // Idle queue always lands on Completed, clearing Completed unread while keeping Incomplete unread visible.
    relaunched.openPanel()
    #expect(relaunched.selectedTab == .completed)
    #expect(relaunched.unreadCompletedCount == 0)
    #expect(relaunched.unreadIncompleteCount == 3)
    #expect(relaunched.unreadTaskCount == 3)

    // Completing a task while panel is open on Completed does NOT increment unread.
    relaunched.enqueueAnkiExport(
        items: exportItems(1),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/ViewedDone.apkg")
    )
    await relaunched.waitUntilIdle()
    #expect(relaunched.unreadCompletedCount == 0)
    #expect(relaunched.unreadTaskCount == 3)

    // Closing and reopening with only Incomplete unread still lands on Completed and preserves Incomplete unread.
    relaunched.closePanel()
    relaunched.openPanel()
    #expect(relaunched.selectedTab == .completed)
    #expect(relaunched.unreadIncompleteCount == 3)
    #expect(relaunched.unreadTaskCount == 3)

    // Switching explicitly to Incomplete clears its unread badge to 0.
    relaunched.selectedTab = .incomplete
    #expect(relaunched.unreadIncompleteCount == 0)
    #expect(relaunched.unreadTaskCount == 0)

    // Cleared state persists across another relaunch, and idle open with zero unread still lands on Completed.
    await relaunched.waitUntilIdle()
    let thirdLaunch = TaskQueueStore(
        database: try TaskRecordDatabase(path: databaseURL),
        runExport: neverFinishingExport
    )
    thirdLaunch.loadPersistedRecords()
    #expect(thirdLaunch.unreadTaskCount == 0)
    thirdLaunch.openPanel()
    #expect(thirdLaunch.selectedTab == .completed)

    // Current tasks take priority over unread Completed when opening the panel.
    let (busyGateStream, busyGateContinuation) = AsyncStream<Void>.makeStream()
    defer { busyGateContinuation.finish() }
    let doneStore = TaskQueueStore(
        database: try TaskRecordDatabase(path: databaseURL),
        runExport: { _, _, url, _ in
            if url.lastPathComponent == "Hold2.apkg" {
                for await _ in busyGateStream {
                    break
                }
            }
        }
    )
    doneStore.enqueueAnkiExport(
        items: exportItems(1),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/UnreadWhileBusy.apkg")
    )
    await doneStore.waitUntilIdle()
    #expect(doneStore.unreadCompletedCount == 1)
    doneStore.enqueueAnkiExport(
        items: exportItems(1),
        options: AnkiExportOptions(),
        destinationURL: URL(fileURLWithPath: "/Exports/Hold2.apkg")
    )
    doneStore.openPanel()
    #expect(doneStore.selectedTab == .current)
    #expect(doneStore.unreadCompletedCount == 1)

    // Switching to Completed clears its unread badge immediately.
    doneStore.selectedTab = .completed
    #expect(doneStore.unreadCompletedCount == 0)
    #expect(doneStore.unreadTaskCount == 0)

    busyGateContinuation.yield()
    await doneStore.waitUntilIdle()
}

@Test
func workbenchTabsLayoutPreservesBadgeMinimumWidthsUnderNarrowProposals() {
    let naturalWidths: [CGFloat] = [70, 127, 129]
    let minimumWidths: [CGFloat] = [16, 51, 51]
    let gap: CGFloat = 16

    // Plenty of space keeps natural widths.
    #expect(
        WorkbenchTabsLayout.resolveTabWidths(
            naturalWidths: naturalWidths,
            minimumWidths: minimumWidths,
            availableWidth: 420,
            gap: gap
        ) == naturalWidths
    )

    // Moderately narrow shrinks label portions proportionally while staying above badge minimums.
    let narrowed = WorkbenchTabsLayout.resolveTabWidths(
        naturalWidths: naturalWidths,
        minimumWidths: minimumWidths,
        availableWidth: 260,
        gap: gap
    )
    let narrowedTotal = narrowed.reduce(0, +) + gap * 2
    #expect(abs(narrowedTotal - 260) < 0.01)
    for (width, minimum) in zip(narrowed, minimumWidths) {
        #expect(width >= minimum)
    }

    // Extreme narrow width clamps strictly at badge-preserving minimums.
    #expect(
        WorkbenchTabsLayout.resolveTabWidths(
            naturalWidths: naturalWidths,
            minimumWidths: minimumWidths,
            availableWidth: 100,
            gap: gap
        ) == minimumWidths
    )
}

@Test
func workbenchTabsUpwardHitExtensionAlignsWithIconButtonsWithoutShiftingTextOrHeader() {
    let iconButtonSize = WorkbenchControlMetrics.redesignIconButtonSize
    let topbarHeight = WorkbenchControlMetrics.redesignAppTopbarHeight
    let iconButtonTop = (topbarHeight - iconButtonSize) / 2
    let indicatorExtent = PlaybackOverlayMetrics.tabIndicatorGap + PlaybackOverlayMetrics.tabIndicatorHeight
    let badgeBottomInTab = WorkbenchControlMetrics.redesignTaskCountBadgeSuperscriptTopInset
        + WorkbenchControlMetrics.redesignTaskCountBadgeSuperscriptHeight

    // English (~17pt) and CJK (~20pt) tab labels both extend upward to 6.5pt without moving text/indicator.
    for (labelHeight, titleHeight): (CGFloat, CGFloat) in [(17, 24), (20, 28)] {
        let contentHeight = labelHeight + indicatorExtent
        let topExtension = WorkbenchTabsLayout.topHitExtension(forLabelHeight: labelHeight)
        let tabHeight = contentHeight + topExtension
        let slotHeight = WorkbenchTabsLayout.slotHeight(tabHeights: [tabHeight])

        #expect(abs(topExtension - (iconButtonSize - contentHeight) / 2) < 0.001)
        #expect(abs(slotHeight - iconButtonSize) < 0.001)
        #expect(badgeBottomInTab < topExtension + labelHeight)

        // 45pt topbar (Recent / Playback Overlay): top edge aligns at 6.5pt; text and bottom stay unshifted.
        let topbarSlotMinY = (topbarHeight - slotHeight) / 2
        let legacyTopbarTextY = (topbarHeight - contentHeight) / 2
        #expect(abs(topbarSlotMinY - iconButtonTop) < 0.001)
        #expect(abs((topbarSlotMinY + topExtension) - legacyTopbarTextY) < 0.001)
        #expect(abs((topbarSlotMinY + tabHeight) - (legacyTopbarTextY + contentHeight)) < 0.001)

        // TaskPanel dialog header: title, list start, and tab text/indicator stay unshifted with non-negative hit box.
        let topInset = WorkbenchControlMetrics.redesignDialogTopPadding
        let bottomInset = WorkbenchControlMetrics.redesignSpacing4 - WorkbenchControlMetrics.redesignSpacing1
        let headerHeight = topInset + titleHeight + bottomInset
        let rowMidY = topInset + titleHeight / 2
        let dialogSlotMinY = rowMidY - slotHeight / 2
        let legacyDialogTextY = topInset + (titleHeight - contentHeight) / 2
        #expect(dialogSlotMinY > 0)
        #expect(dialogSlotMinY + tabHeight < headerHeight)
        #expect(abs((dialogSlotMinY + topExtension) - legacyDialogTextY) < 0.001)
        #expect(abs((dialogSlotMinY + tabHeight) - (legacyDialogTextY + contentHeight)) < 0.001)
    }

    // Oversized labels clamp top extension at 0 without shrinking the slot.
    #expect(WorkbenchTabsLayout.topHitExtension(forLabelHeight: 30) == 0)
    #expect(WorkbenchTabsLayout.slotHeight(tabHeights: [36]) == 36)
}

@MainActor
@Test
func indexAllResolvesTargetFoldersDynamicallyOnStartAndHandlesEmptyRoots() async throws {
    let databaseURL = taskQueueTestDatabaseURL()
    defer { removeTemporaryDatabase(at: databaseURL) }
    try DatabaseBootstrap.prepare(at: databaseURL)

    var dynamicRoots: [URL] = [
        URL(fileURLWithPath: "/Videos/Alpha"),
        URL(fileURLWithPath: "/Videos/Beta")
    ]
    var observedRunFolders: [[URL]] = []
    let store = TaskQueueStore(
        database: try TaskRecordDatabase(path: databaseURL),
        runIndex: { folders, _ in
            await MainActor.run { observedRunFolders.append(folders) }
            return TaskIndexResult(folderCount: 3, videoCount: 4, subtitleCount: 6)
        }
    )
    store.resolveIndexAllFolders = { dynamicRoots }

    #expect(store.enqueueIndexAll())
    await store.waitUntilIdle()

    #expect(observedRunFolders.count == 1)
    #expect(observedRunFolders[0].map(\.path) == ["/Videos/Alpha", "/Videos/Beta"])
    let firstRecord = try #require(store.completed.first)
    #expect(firstRecord.oldPaths == ["/Videos/Alpha", "/Videos/Beta"])
    #expect(firstRecord.folderCount == 3)
    #expect(firstRecord.videoCount == 4)
    #expect(firstRecord.itemCount == 6)

    // When all roots are gone before Index All starts, it locks empty targets and completes with 0/0/0.
    dynamicRoots = []
    #expect(store.enqueueIndexAll())
    await store.waitUntilIdle()

    #expect(observedRunFolders.count == 1)
    let emptyRecord = try #require(store.completed.first)
    #expect(emptyRecord.oldPaths.isEmpty)
    #expect(emptyRecord.startedAt != nil)
    #expect(emptyRecord.folderCount == 0)
    #expect(emptyRecord.videoCount == 0)
    #expect(emptyRecord.itemCount == 0)

    // Persisted oldPaths, folderCount, and videoCount survive database reload.
    let reloaded = TaskQueueStore(database: try TaskRecordDatabase(path: databaseURL))
    reloaded.loadPersistedRecords()
    #expect(reloaded.completed.count == 2)
    #expect(reloaded.completed.first?.oldPaths.isEmpty == true)
    #expect(reloaded.completed.first?.folderCount == 0)
    #expect(reloaded.completed.last?.oldPaths == ["/Videos/Alpha", "/Videos/Beta"])
    #expect(reloaded.completed.last?.folderCount == 3)
    #expect(reloaded.completed.last?.videoCount == 4)
    #expect(reloaded.completed.last?.itemCount == 6)
}

