import AppKit
@testable import CueSeekerCore
import Foundation
import Testing
@testable import CueSeekerApp

@MainActor
@Test
func historyEntriesReadAsUnknownOnlyOnceTheirStoreKnowsThePageIsGone() throws {
    _ = NSApplication.shared
    let suiteName = "WorkbenchRouteUnknown-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    let databaseURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("\(suiteName).sqlite")
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        removeTemporaryDatabase(at: databaseURL)
    }
    let app = AppCoordinator(userDefaults: userDefaults, databaseURL: databaseURL)

    let goneFolder = WorkbenchRoute.libraryFolder(folderPath: "/Media/Gone")
    let keptFolder = WorkbenchRoute.libraryFolder(folderPath: "/Media/Show")
    let isUnknown: (WorkbenchRoute) -> Bool = { route in
        guard !app.workbenchLayout.route.isHeld(route) else { return false }
        switch route {
        case .libraryFolder(let folderPath):
            return app.library.isLibraryFolderMissing(folderPath, selectedFolders: app.indexing.selectedFolders)
        case .excerptList(let id):
            return app.excerpt.isExcerptListMissing(id)
        case .fileFolder(let rootPath), .fileFiles(let rootPath, _):
            return app.indexing.isRootFolderMissing(rootPath)
        case .search, .recent, .library, .file, .excerpt:
            return false
        }
    }
    #expect(!isUnknown(goneFolder))
    app.library.completeLibraryFolderSummaries = [
        CompleteLibraryFolderSummaryPresentation(
            folderPath: "/Media/Show",
            folderTitle: "Show",
            coverPath: nil,
            coverRevision: nil,
            episodeCount: 1
        ),
    ]
    app.indexing.selectedFolders = [URL(fileURLWithPath: "/Media/Show")]
    app.library.completeLibraryStatus = .loading
    #expect(!isUnknown(goneFolder))
    app.library.completeLibraryStatus = .completed
    #expect(isUnknown(goneFolder))
    #expect(!isUnknown(keptFolder))

    let goneList = WorkbenchRoute.excerptList(id: 99)
    #expect(!isUnknown(goneList))
    app.excerpt.installListOverview(
        ExcerptListOverview(lists: [], uniqueCueCount: 0)
    )
    #expect(isUnknown(goneList))

    let goneFileFolder = WorkbenchRoute.fileFolder(rootPath: "/Media/Gone")
    let keptFileFolder = WorkbenchRoute.fileFolder(rootPath: "/Media/Show")
    let goneFileFiles = WorkbenchRoute.fileFiles(rootPath: "/Media/Gone", folderPath: "/Media/Gone/Sub")
    let keptFileFiles = WorkbenchRoute.fileFiles(rootPath: "/Media/Show", folderPath: "/Media/Show/Sub")
    #expect(isUnknown(goneFileFolder))
    #expect(!isUnknown(keptFileFolder))
    #expect(isUnknown(goneFileFiles))
    #expect(!isUnknown(keptFileFiles))

    for route in [WorkbenchRoute.search, .recent, .library, .file, .excerpt] {
        #expect(!isUnknown(route))
    }
}

@MainActor
@Test
func appTopBarPageTitleRemainsFixedForLibraryAndExcerptAcrossLevels() {
    #expect(AppTopBar.pageTitle(for: .library) == L("sidebar.library"))
    #expect(AppTopBar.pageTitle(for: .libraryFolder(folderPath: "/Media/Show")) == L("sidebar.library"))
    #expect(AppTopBar.pageTitle(for: .libraryFolder(folderPath: "/Media/Gone")) == L("sidebar.library"))
    #expect(AppTopBar.pageTitle(for: .excerpt) == L("sidebar.excerpt"))
    #expect(AppTopBar.pageTitle(for: .excerptList(id: 1)) == L("sidebar.excerpt"))
    #expect(AppTopBar.pageTitle(for: .excerptList(id: 99)) == L("sidebar.excerpt"))
}

@Test
func missingRouteLocalizationStringsAreAvailable() {
    let folderNotFound = L("library.folder.not_found")
    #expect(!folderNotFound.isEmpty)
    #expect(folderNotFound != "library.folder.not_found")

    let listNotFound = L("excerpt.list.not_found")
    #expect(!listNotFound.isEmpty)
    #expect(listNotFound != "excerpt.list.not_found")
}
