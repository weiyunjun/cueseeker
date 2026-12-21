import AppKit
import Combine
import Foundation
import Testing
@testable import CueSeekerCore
@testable import CueSeekerApp

@MainActor
@Test
func excerptListEditorTracksDirtyStateAndExactValidationMessages() {
    let session = ExcerptListEditorSession(mode: .newList)
    #expect(!session.hasUnsavedChanges)

    session.name = String(repeating: "N", count: 31)
    session.listDescription = String(repeating: "D", count: 101)
    #expect(session.hasUnsavedChanges)
    session.apply(validation: ExcerptListValidation(
        nameError: .nameTooLong(maximumCharacters: 30, currentCharacters: 31),
        descriptionError: .descriptionTooLong(
            maximumCharacters: 100,
            currentCharacters: 101
        )
    ))
    #expect(
        session.nameValidationMessage
            == "Excerpt list name must be 30 characters or fewer."
    )
    #expect(
        session.descriptionValidationMessage
            == "Description must be 100 characters or fewer."
    )

    session.apply(validation: ExcerptListValidation(
        nameError: .duplicateName,
        descriptionError: nil
    ))
    #expect(
        session.nameValidationMessage
            == "An excerpt list with this name already exists."
    )
    #expect(session.descriptionValidationMessage == nil)

    session.apply(validation: ExcerptListValidation(
        nameError: .emptyName,
        descriptionError: nil
    ))
    #expect(session.nameValidationMessage == "Enter an excerpt list name.")
}

@MainActor
@Test
func appCoordinatorCreatesEditsAndDeletesExcerptListsFromEditorSessions() async throws {
    let suiteName = "CueSeekerExcerptListEditorTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(
            "CueSeekerExcerptListEditorTests-\(UUID().uuidString)",
            isDirectory: true
        )
    let databaseURL = directory.appendingPathComponent("CueSeeker.sqlite")
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        try? FileManager.default.removeItem(at: directory)
    }
    try FileManager.default.createDirectory(
        at: directory,
        withIntermediateDirectories: true
    )

    _ = NSApplication.shared
    let app = AppCoordinator(userDefaults: userDefaults, databaseURL: databaseURL)
    app.indexing.selectedFolders = [URL(fileURLWithPath: "/Media/Anime", isDirectory: true)]
    let database = try #require(app.excerpt.database)
    app.excerpt.reloadListOverview()
    try await waitForExcerptListEditorTasks(app)
    #expect(app.excerpt.hasLoadedListOverview)
    #expect(app.excerpt.listOverview.lists.isEmpty)
    #expect(app.excerpt.recentListSummaries.isEmpty)

    var loadedStates: [Bool] = []
    let loadedStateCancellable = app.excerpt.$hasLoadedListOverview
        .dropFirst()
        .sink { loadedStates.append($0) }
    defer { loadedStateCancellable.cancel() }

    app.excerpt.beginCreatingExcerptList()
    let newSession = try #require(app.excerpt.listEditorSession)
    newSession.name = "Study"
    newSession.listDescription = "Review later"
    app.excerpt.saveExcerptListEditor(newSession)
    try await waitForExcerptListEditorTasks(app)

    let created = try #require(try database.excerptLists().first {
        $0.name == "Study"
    })
    #expect(created.description == "Review later")
    #expect(app.excerpt.listEditorSession == nil)
    #expect(app.excerpt.listOverview.lists.map(\.id) == [created.id])
    #expect(app.excerpt.recentListSummaries.map(\.id) == [created.id])
    #expect(app.excerpt.recentListSummaries.first?.list.recentPlayedAt == nil)
    #expect(!loadedStates.contains(false))

    app.excerpt.beginCreatingExcerptList()
    let secondSession = try #require(app.excerpt.listEditorSession)
    secondSession.name = "Archive"
    app.excerpt.saveExcerptListEditor(secondSession)
    try await waitForExcerptListEditorTasks(app)
    let second = try #require(try database.excerptLists().first {
        $0.name == "Archive"
    })
    #expect(app.excerpt.listOverview.lists.map(\.id) == [created.id, second.id])
    #expect(app.excerpt.recentListSummaries.map(\.id) == [second.id, created.id])

    app.excerpt.presentEditExcerptListEditor(created)
    let editSession = try #require(app.excerpt.listEditorSession)
    #expect(!editSession.hasUnsavedChanges)
    editSession.name = "Study Queue"
    editSession.listDescription = ""
    app.excerpt.saveExcerptListEditor(editSession)
    try await waitForExcerptListEditorTasks(app)

    let updated = try #require(try database.excerptList(id: created.id))
    #expect(updated.name == "Study Queue")
    #expect(updated.description.isEmpty)
    #expect(app.excerpt.listOverview.lists.first?.list == updated)
    #expect(app.excerpt.recentListSummaries.map(\.id) == [updated.id, second.id])
    #expect(!loadedStates.contains(false))

    #expect(app.deleteExcerptList(id: second.id))
    try await waitForExcerptListEditorTasks(app)
    #expect(try database.excerptLists().map(\.id) == [updated.id])
    #expect(app.excerpt.listOverview.lists.map(\.id) == [updated.id])
    #expect(app.excerpt.recentListSummaries.map(\.id) == [updated.id])
    #expect(!loadedStates.contains(false))

    // Deleting the last remaining Excerpt List is allowed and leaves 0 lists.
    #expect(app.deleteExcerptList(id: updated.id))
    try await waitForExcerptListEditorTasks(app)
    #expect(try database.excerptLists().isEmpty)
    #expect(app.excerpt.listOverview.lists.isEmpty)
    #expect(app.excerpt.recentListSummaries.isEmpty)
    #expect(!loadedStates.contains(false))
}

@MainActor
@Test
func deletingActiveLastExcerptListNavigatesBackToEmptyOnboardingAndClearsSearchDraft() async throws {
    let suiteName = "CueSeekerExcerptLastListOnboardingTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(
            "CueSeekerExcerptLastListOnboardingTests-\(UUID().uuidString)",
            isDirectory: true
        )
    let databaseURL = directory.appendingPathComponent("CueSeeker.sqlite")
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        try? FileManager.default.removeItem(at: directory)
    }
    try FileManager.default.createDirectory(
        at: directory,
        withIntermediateDirectories: true
    )

    _ = NSApplication.shared
    let app = AppCoordinator(userDefaults: userDefaults, databaseURL: databaseURL)
    app.indexing.selectedFolders = [URL(fileURLWithPath: "/Media/Anime", isDirectory: true)]
    let database = try #require(app.excerpt.database)
    let onlyList = try database.createExcerptList(name: "Only List")

    app.navigateWorkbench(to: .excerpt)
    app.excerpt.reloadListOverview()
    try await waitForExcerptListEditorTasks(app)
    #expect(app.excerpt.listOverview.lists.map(\.id) == [onlyList.id])
    #expect(!(app.indexing.selectedFolders.isEmpty && app.workbenchLayout.route.heldNoFolderSurface != .excerptOverview))

    app.excerpt.overviewSearchDraft = "Only"
    app.openExcerptList(id: onlyList.id)
    await app.excerpt.tableRowsTask?.value
    #expect(app.workbenchLayout.currentRoute == .excerptList(id: onlyList.id))
    #expect(app.workbenchLayout.selectedExcerptListID == onlyList.id)

    #expect(app.deleteExcerptList(id: onlyList.id))
    try await waitForExcerptListEditorTasks(app)

    #expect(app.workbenchLayout.currentRoute == .excerpt)
    #expect(app.workbenchLayout.selectedExcerptListID == nil)
    #expect(app.excerpt.listOverview.lists.isEmpty)
    #expect(app.excerpt.recentListSummaries.isEmpty)
    #expect(app.excerpt.overviewSearchDraft.isEmpty)
    #expect(!(app.indexing.selectedFolders.isEmpty && app.workbenchLayout.route.heldNoFolderSurface != .excerptOverview))
}

@MainActor
@Test
func deletingActiveLastExcerptListUpdatesNoFolderHoldAndReclaimsPendingMutationState() async throws {
    let suiteName = "CueSeekerExcerptZeroFolderHoldTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(
            "CueSeekerExcerptZeroFolderHoldTests-\(UUID().uuidString)",
            isDirectory: true
        )
    let databaseURL = directory.appendingPathComponent("CueSeeker.sqlite")
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        try? FileManager.default.removeItem(at: directory)
    }
    try FileManager.default.createDirectory(
        at: directory,
        withIntermediateDirectories: true
    )

    _ = NSApplication.shared
    let app = AppCoordinator(userDefaults: userDefaults, databaseURL: databaseURL)
    let folder = URL(fileURLWithPath: "/Media/Anime", isDirectory: true)
    let indexingDatabase = try #require(app.indexingDatabase)
    let excerptDatabase = try #require(app.excerpt.database)
    try indexingDatabase.replaceEntries(
        subtitleFile: folder.appendingPathComponent("EP01.srt"),
        videoFile: folder.appendingPathComponent("EP01.mkv"),
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:02,000",
                startMilliseconds: 1_000,
                endMilliseconds: 2_000,
                text: "Removed folder cue"
            )
        ]
    )
    let cue = try #require(try SearchDatabase(path: databaseURL).searchPage("Removed", limit: 10).results.first)
    let cueContent = try #require(try app.cueContentDatabase?.cueContents(forCueIDs: [cue.entryID]).first)
    app.cueContent.install([cueContent])

    let coverDirectory = directory
        .appendingPathComponent("Covers/Excerpt/Display/v1", isDirectory: true)
    try FileManager.default.createDirectory(at: coverDirectory, withIntermediateDirectories: true)
    let coverURL = coverDirectory.appendingPathComponent("custom-list-cover.jpg")
    try Data([0xFF, 0xD8, 0xFF, 0xD9]).write(to: coverURL)

    // 1. Excerpt Level 1 with existing card: removing last folder does NOT hold
    // no-folder surface, and deleting the last list immediately shows Go to Files,
    // reclaims pending cue content cache, and removes the custom cover file.
    app.indexing.selectedFolders = [folder]
    let onlyList = try excerptDatabase.createExcerptList(name: "Only List", coverPath: coverURL.path)
    app.navigateWorkbench(to: .excerpt)
    app.excerpt.reloadListOverview()
    try await waitForExcerptListEditorTasks(app)
    #expect(app.excerpt.listOverview.lists.map(\.id) == [onlyList.id])

    app.excerpt.prepareForIndexedContentMutation(under: [folder])
    app.holdActiveNoFolderWorkbenchSurfaceBeforeLastFolderRemoval()
    app.indexing.removeFolder(folder)
    app.excerpt.markReloadNeededAfterIndexedContentMutation()
    #expect(app.workbenchLayout.route.heldNoFolderSurface == nil)
    #expect(app.excerpt.needsReloadAfterIndexedContentMutation)

    #expect(app.deleteExcerptList(id: onlyList.id))
    #expect(app.excerpt.listOverview.lists.isEmpty)
    #expect(app.excerpt.recentListSummaries.isEmpty)
    #expect(app.workbenchLayout.route.heldNoFolderSurface == nil)
    #expect(!app.excerpt.needsReloadAfterIndexedContentMutation)
    #expect(app.excerpt.pendingContentRemovalFolders.isEmpty)
    #expect(app.cueContent.content(for: cue.entryID) == nil)
    #expect(app.indexing.selectedFolders.isEmpty && app.workbenchLayout.route.heldNoFolderSurface != .excerptOverview)
    try await waitForExcerptListEditorTasks(app)
    #expect(try excerptDatabase.excerptLists().isEmpty)
    #expect(!FileManager.default.fileExists(atPath: coverURL.path))

    // 2. Excerpt Level 1 with 0 lists: removing last folder keeps frozen on
    // normal empty state; creating a list then deleting it immediately clears
    // the hold without racing a pre-delete overview reload.
    app.indexing.selectedFolders = [folder]
    app.holdActiveNoFolderWorkbenchSurfaceBeforeLastFolderRemoval()
    app.indexing.removeFolder(folder)
    app.excerpt.prepareForIndexedContentMutation(under: [folder])
    #expect(app.workbenchLayout.route.heldNoFolderSurface == .excerptOverview)

    app.excerpt.beginCreatingExcerptList()
    let session = try #require(app.excerpt.listEditorSession)
    session.name = "Temporary List"
    app.excerpt.saveExcerptListEditor(session)
    try await waitForExcerptListEditorTasks(app)
    let created = try #require(app.excerpt.listOverview.lists.first)
    #expect(app.workbenchLayout.route.heldNoFolderSurface == .excerptOverview)

    #expect(app.deleteExcerptList(id: created.id))
    #expect(app.excerpt.listOverview.lists.isEmpty)
    #expect(app.workbenchLayout.route.heldNoFolderSurface == nil)
    #expect(!app.excerpt.needsReloadAfterIndexedContentMutation)
    #expect(app.excerpt.listOverviewTask == nil)
    try await waitForExcerptListEditorTasks(app)
    #expect(app.excerpt.listOverview.lists.isEmpty)
    #expect(try excerptDatabase.excerptLists().isEmpty)

    // 3. Recent -> Excerpt Lists: 0 lists freezes on regular empty state,
    // while existing card does not hold and deleting the last list switches
    // immediately to Go to Files.
    app.indexing.selectedFolders = [folder]
    app.workbenchLayout.selectRecentSection(.excerpts)
    app.navigateWorkbench(to: .recent)
    app.holdActiveNoFolderWorkbenchSurfaceBeforeLastFolderRemoval()
    app.indexing.removeFolder(folder)
    #expect(app.workbenchLayout.route.heldNoFolderSurface == .recent(.excerpts))

    app.workbenchLayout.route.clearHeldNoFolderSurface()
    app.indexing.selectedFolders = [folder]
    let recentList = try excerptDatabase.createExcerptList(name: "Recent Only")
    app.excerpt.reloadListOverview()
    try await waitForExcerptListEditorTasks(app)
    app.excerpt.prepareForIndexedContentMutation(under: [folder])
    app.holdActiveNoFolderWorkbenchSurfaceBeforeLastFolderRemoval()
    app.indexing.removeFolder(folder)
    #expect(app.workbenchLayout.route.heldNoFolderSurface == nil)

    #expect(app.deleteExcerptList(id: recentList.id))
    #expect(app.excerpt.recentListSummaries.isEmpty)
    #expect(!app.excerpt.needsReloadAfterIndexedContentMutation)
    #expect(app.indexing.selectedFolders.isEmpty && app.workbenchLayout.route.heldNoFolderSurface != .recent(.excerpts))
    try await waitForExcerptListEditorTasks(app)
    #expect(try excerptDatabase.excerptLists().isEmpty)
}

@MainActor
@Test
func deletingActiveLastExcerptListFromDetailAfterFolderRemovalCancelsPreDeleteOverviewRace() async throws {
    let suiteName = "CueSeekerExcerptDetailDeleteRaceTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(
            "CueSeekerExcerptDetailDeleteRaceTests-\(UUID().uuidString)",
            isDirectory: true
        )
    let databaseURL = directory.appendingPathComponent("CueSeeker.sqlite")
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        try? FileManager.default.removeItem(at: directory)
    }
    try FileManager.default.createDirectory(
        at: directory,
        withIntermediateDirectories: true
    )

    _ = NSApplication.shared
    let app = AppCoordinator(userDefaults: userDefaults, databaseURL: databaseURL)
    let folder = URL(fileURLWithPath: "/Media/Show", isDirectory: true)
    app.indexing.selectedFolders = [folder]
    let indexingDatabase = try #require(app.indexingDatabase)
    let excerptDatabase = try #require(app.excerpt.database)
    try indexingDatabase.replaceEntries(
        subtitleFile: folder.appendingPathComponent("EP01.srt"),
        videoFile: folder.appendingPathComponent("EP01.mkv"),
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:02,000",
                startMilliseconds: 1_000,
                endMilliseconds: 2_000,
                text: "Detail race cue"
            )
        ]
    )
    let cue = try #require(try SearchDatabase(path: databaseURL).searchPage("Detail", limit: 10).results.first)
    let listA = try excerptDatabase.createExcerptList(name: "List A")
    let listB = try excerptDatabase.createExcerptList(name: "List B")
    _ = try excerptDatabase.upsertExcerpt(cueID: cue.entryID, listID: listA.id)
    _ = try excerptDatabase.upsertExcerpt(cueID: cue.entryID, listID: listB.id)

    app.navigateWorkbench(to: .excerpt)
    app.excerpt.reloadListOverview()
    try await waitForExcerptListEditorTasks(app)
    #expect(app.excerpt.listOverview.lists.map(\.id) == [listA.id, listB.id])
    #expect(app.excerpt.listOverview.lists.first(where: { $0.id == listB.id })?.cueCount == 1)

    // 1. Staying on List A detail while folder removal invalidates cues, then deleting List A:
    // the pre-delete overview reload started on navigation back to .excerpt is cancelled,
    // List A never flashes back, and List B refreshes to 0 valid cues after SQLite commit.
    app.openExcerptList(id: listA.id)
    await app.excerpt.tableRowsTask?.value
    _ = try indexingDatabase.publishLibraryIndex(
        PreparedLibraryIndex(
            folder: folder,
            changedFiles: [],
            bindingRefreshes: [],
            missingVideoSubtitleFiles: [],
            keptSubtitlePaths: []
        )
    )
    app.excerpt.prepareForIndexedContentMutation(under: [folder])
    app.holdActiveWorkbenchRouteBeforeContentMutation()
    app.excerpt.markReloadNeededAfterIndexedContentMutation()

    var observedOverviewListIDs: [[Int64]] = []
    let overviewCancellable = app.excerpt.$listOverview
        .dropFirst()
        .sink { observedOverviewListIDs.append($0.lists.map(\.id)) }
    defer { overviewCancellable.cancel() }

    #expect(app.deleteExcerptList(id: listA.id))
    #expect(app.workbenchLayout.currentRoute == .excerpt)
    #expect(app.excerpt.listOverview.lists.map(\.id) == [listB.id])
    try await waitForExcerptListEditorTasks(app)

    #expect(!observedOverviewListIDs.contains { $0.contains(listA.id) })
    #expect(app.excerpt.listOverview.lists.map(\.id) == [listB.id])
    #expect(app.excerpt.listOverview.lists.first?.cueCount == 0)

    // 2. Staying on the final List B detail while last folder is removed, then deleting List B:
    // navigates back to .excerpt, cancels pre-delete overview reload, never flashes List B,
    // and stably lands on Go to Files no-folder onboarding.
    app.openExcerptList(id: listB.id)
    await app.excerpt.tableRowsTask?.value
    app.excerpt.prepareForIndexedContentMutation(under: [folder])
    app.holdActiveNoFolderWorkbenchSurfaceBeforeLastFolderRemoval()
    app.holdActiveWorkbenchRouteBeforeContentMutation()
    app.indexing.removeFolder(folder)
    app.excerpt.markReloadNeededAfterIndexedContentMutation()

    observedOverviewListIDs.removeAll()
    #expect(app.deleteExcerptList(id: listB.id))
    #expect(app.workbenchLayout.currentRoute == .excerpt)
    #expect(app.excerpt.listOverview.lists.isEmpty)
    #expect(app.workbenchLayout.route.heldNoFolderSurface == nil)
    #expect(!app.excerpt.needsReloadAfterIndexedContentMutation)
    try await waitForExcerptListEditorTasks(app)

    #expect(!observedOverviewListIDs.contains { $0.contains(listB.id) })
    #expect(app.excerpt.listOverview.lists.isEmpty)
    #expect(app.indexing.selectedFolders.isEmpty && app.workbenchLayout.route.heldNoFolderSurface != .excerptOverview)
}

@MainActor
@Test
func savingCueWhenZeroListsExistShowsOnlyNewListAndSavesIntoCreatedList() async throws {
    let suiteName = "CueSeekerExcerptZeroListSaveTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(
            "CueSeekerExcerptZeroListSaveTests-\(UUID().uuidString)",
            isDirectory: true
        )
    let databaseURL = directory.appendingPathComponent("CueSeeker.sqlite")
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        try? FileManager.default.removeItem(at: directory)
    }
    try FileManager.default.createDirectory(
        at: directory,
        withIntermediateDirectories: true
    )

    _ = NSApplication.shared
    let app = AppCoordinator(userDefaults: userDefaults, databaseURL: databaseURL)
    let indexingDatabase = try #require(app.indexingDatabase)
    let excerptDatabase = try #require(app.excerpt.database)
    try indexingDatabase.replaceEntries(
        subtitleFile: URL(fileURLWithPath: "/Media/FirstSave.srt"),
        videoFile: URL(fileURLWithPath: "/Media/FirstSave.mkv"),
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:02,000",
                startMilliseconds: 1_000,
                endMilliseconds: 2_000,
                text: "First cue with zero lists"
            )
        ]
    )
    let cue = try #require(try SearchDatabase(path: databaseURL).searchPage("First", limit: 10).results.first)

    app.excerpt.reloadListOverview()
    try await waitForExcerptListEditorTasks(app)
    #expect(app.excerpt.destinationLists().isEmpty)
    #expect(ExcerptDestinationMenu.selectablePositions(destinationCount: app.excerpt.destinationLists().count) == [0])

    app.excerpt.beginCreatingExcerptList(
        pendingTransfer: ExcerptListEditorPendingTransfer(
            action: .saveToExcerpt,
            target: .cue(cue.entryID),
            report: .toast
        )
    )
    let session = try #require(app.excerpt.listEditorSession)
    session.name = "First Created"
    app.excerpt.saveExcerptListEditor(session)
    try await waitForExcerptListEditorTasks(app)
    await app.excerpt.mutationTask?.value

    let created = try #require(try excerptDatabase.excerptLists().first)
    #expect(created.name == "First Created")
    #expect(try excerptDatabase.excerpt(cueID: cue.entryID, listID: created.id) != nil)
    #expect(app.toast.visibleItems.last?.request == ExcerptToastRequest.saveSucceeded(listName: "First Created"))
    #expect(app.excerpt.listOverview.lists.map(\.id) == [created.id])
    #expect(app.excerpt.listOverview.lists.first?.cueCount == 1)
    #expect(app.excerpt.recentListSummaries.map(\.id) == [created.id])
    #expect(app.excerpt.recentListSummaries.first?.list.recentPlayedAt == nil)
}

@MainActor
private func waitForExcerptListEditorTasks(_ app: AppCoordinator) async throws {
    for _ in 0..<200 {
        if app.excerpt.listSaveTask == nil, app.excerpt.listOverviewTask == nil {
            return
        }
        try await Task.sleep(nanoseconds: 10_000_000)
    }
    Issue.record("Timed out waiting for Excerpt list editor tasks")
}
