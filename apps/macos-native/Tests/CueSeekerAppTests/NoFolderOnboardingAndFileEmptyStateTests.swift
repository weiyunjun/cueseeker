import Foundation
@testable import CueSeekerCore
import Testing
@testable import CueSeekerApp

@Suite(.serialized)
@MainActor
struct NoFolderOnboardingAndFileEmptyStateTests {
    private func makeTestEnvironment(
        name: String = UUID().uuidString
    ) throws -> (suiteName: String, userDefaults: UserDefaults, rootDir: URL, databaseURL: URL) {
        let suiteName = "NoFolderOnboardingTests-\(name)"
        let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
        let rootDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("NoFolderOnboardingTests-\(name)", isDirectory: true)
        try FileManager.default.createDirectory(at: rootDir, withIntermediateDirectories: true)
        let databaseURL = rootDir.appendingPathComponent("CueSeeker.sqlite")
        return (suiteName, userDefaults, rootDir, databaseURL)
    }

    @Test
    func firstLaunchOpensFilePagePersistsItAndSubsequentLaunchesRestoreLastPrimaryPageUnlessDatabaseIsRecreated() throws {
        let env = try makeTestEnvironment()
        defer {
            env.userDefaults.removePersistentDomainAndPlist(forName: env.suiteName)
            try? FileManager.default.removeItem(at: env.rootDir)
        }

        // Verify DatabaseBootstrap reports fresh schema creation vs existing database accurately.
        let bootstrapProbeURL = env.rootDir.appendingPathComponent("BootstrapProbe.sqlite")
        #expect(try DatabaseBootstrap.prepare(at: bootstrapProbeURL).didCreateSchema)
        #expect(try !DatabaseBootstrap.prepare(at: bootstrapProbeURL).didCreateSchema)

        // 1. Brand-new launch (no saved primary page record + newly created SQLite database)
        // opens directly on File Level 1 and persists "file".
        #expect(env.userDefaults.string(forKey: "workbenchPanelMode") == nil)
        let firstApp = AppCoordinator(userDefaults: env.userDefaults, databaseURL: env.databaseURL)
        #expect(firstApp.indexing.selectedFolders.isEmpty)
        #expect(firstApp.workbenchLayout.panelMode == .file)
        #expect(firstApp.workbenchLayout.currentRoute == .file)
        #expect(firstApp.workbenchLayout.route.history == [.file])
        #expect(!firstApp.workbenchLayout.route.canGoBack)
        #expect(!firstApp.workbenchLayout.route.canGoForward)
        #expect(env.userDefaults.string(forKey: "workbenchPanelMode") == WorkbenchPanelMode.file.rawValue)

        // 2. Subsequent launch without switching pages keeps opening on File.
        let secondApp = AppCoordinator(userDefaults: env.userDefaults, databaseURL: env.databaseURL)
        #expect(secondApp.workbenchLayout.panelMode == .file)
        #expect(secondApp.workbenchLayout.currentRoute == .file)

        // 3. Switching to Search or Excerpt and relaunching restores the last visited primary page.
        secondApp.activateWorkbenchPanelMode(.search)
        #expect(secondApp.workbenchLayout.currentRoute == .search)
        #expect(env.userDefaults.string(forKey: "workbenchPanelMode") == WorkbenchPanelMode.search.rawValue)

        let thirdApp = AppCoordinator(userDefaults: env.userDefaults, databaseURL: env.databaseURL)
        #expect(thirdApp.workbenchLayout.panelMode == .search)
        #expect(thirdApp.workbenchLayout.currentRoute == .search)

        thirdApp.activateWorkbenchPanelMode(.excerpt)
        let fourthApp = AppCoordinator(userDefaults: env.userDefaults, databaseURL: env.databaseURL)
        #expect(fourthApp.workbenchLayout.panelMode == .excerpt)
        #expect(fourthApp.workbenchLayout.currentRoute == .excerpt)

        // 4. Deleting the local SQLite database while UserDefaults still holds "search"
        // triggers fresh schema initialization on launch and resets initial page & persistence to File.
        fourthApp.activateWorkbenchPanelMode(.search)
        #expect(env.userDefaults.string(forKey: "workbenchPanelMode") == WorkbenchPanelMode.search.rawValue)
        let reinitializedDBURL = env.rootDir.appendingPathComponent("ReinitializedCueSeeker.sqlite")
        let fifthApp = AppCoordinator(userDefaults: env.userDefaults, databaseURL: reinitializedDBURL)
        #expect(fifthApp.workbenchLayout.panelMode == .file)
        #expect(fifthApp.workbenchLayout.currentRoute == .file)
        #expect(fifthApp.workbenchLayout.route.history == [.file])
        #expect(!fifthApp.workbenchLayout.route.canGoBack)
        #expect(env.userDefaults.string(forKey: "workbenchPanelMode") == WorkbenchPanelMode.file.rawValue)
    }
}
