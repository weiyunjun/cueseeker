import Combine
import Foundation
import Testing
@testable import CueSeekerApp

@Suite
@MainActor
struct WorkbenchLayoutStateTests {
    @Test
    func workbenchLayoutStateDefaultsMigrateLegacyModeAndPersistAcrossReloads() {
        withTemporaryWorkbenchLayoutUserDefaults { userDefaults in
            let initial = WorkbenchLayoutState(userDefaults: userDefaults)
            #expect(initial.panelMode == .file)
            #expect(initial.currentRoute == .file)
            #expect(userDefaults.string(forKey: "workbenchPanelMode") == WorkbenchPanelMode.file.rawValue)
            #expect(initial.isSidebarVisible)

            initial.navigate(to: .library)
            initial.toggleSidebarVisibility()

            let reloaded = WorkbenchLayoutState(userDefaults: userDefaults)
            #expect(reloaded.panelMode == .testLibrary)
            #expect(!reloaded.isSidebarVisible)

            reloaded.navigate(to: .excerptList(id: 42))
            reloaded.selectRecentSection(.excerpts)
            #expect(reloaded.selectedExcerptListID == 42)
            #expect(reloaded.selectedRecentSection == .excerpts)

            let reloadedAfterSessionOnly = WorkbenchLayoutState(userDefaults: userDefaults)
            #expect(reloadedAfterSessionOnly.panelMode == .excerpt)
            #expect(reloadedAfterSessionOnly.selectedExcerptListID == nil)
            #expect(reloadedAfterSessionOnly.selectedRecentSection == .videos)
        }

        withTemporaryWorkbenchLayoutUserDefaults { userDefaults in
            userDefaults.set("library", forKey: "workbenchPanelMode")
            let migrated = WorkbenchLayoutState(userDefaults: userDefaults)
            #expect(migrated.panelMode == .search)
        }
    }

    @Test
    func workbenchLayoutStateDoesNotInvalidateRouteOnRedundantNavigationOrSidebarToggle() {
        withTemporaryWorkbenchLayoutUserDefaults { userDefaults in
            let layoutState = WorkbenchLayoutState(userDefaults: userDefaults)
            layoutState.navigate(to: .library)

            var routeInvalidations = 0
            var layoutInvalidations = 0
            let routeCancellable = layoutState.route.objectWillChange.sink {
                routeInvalidations += 1
            }
            let layoutCancellable = layoutState.objectWillChange.sink {
                layoutInvalidations += 1
            }

            layoutState.navigate(to: .library)
            #expect(routeInvalidations == 0)
            #expect(layoutState.panelMode == .testLibrary)

            layoutState.toggleSidebarVisibility()
            #expect(routeInvalidations == 0)
            #expect(layoutInvalidations == 1)
            #expect(layoutState.panelMode == .testLibrary)

            withExtendedLifetime(routeCancellable) {}
            withExtendedLifetime(layoutCancellable) {}
        }
    }

    @Test
    func workbenchHistoryStepsThroughPagesAndDropsForwardOnNewNavigation() {
        withTemporaryWorkbenchLayoutUserDefaults { userDefaults in
            let layoutState = WorkbenchLayoutState(userDefaults: userDefaults)
            #expect(layoutState.currentRoute == .file)
            #expect(!layoutState.route.canGoBack)
            #expect(!layoutState.route.canGoForward)

            layoutState.navigate(to: .recent)
            layoutState.navigate(to: .library)
            layoutState.navigate(to: .libraryFolder(folderPath: "/Media/Show"))
            #expect(layoutState.panelMode == .testLibrary)
            #expect(layoutState.selectedLibraryFolderPath == "/Media/Show")
            #expect(layoutState.route.canGoBack)
            #expect(!layoutState.route.canGoForward)

            layoutState.goBack()
            #expect(layoutState.currentRoute == .library)
            #expect(layoutState.selectedLibraryFolderPath == nil)
            #expect(layoutState.route.canGoForward)
            layoutState.goBack()
            layoutState.goBack()
            #expect(layoutState.currentRoute == .file)
            #expect(!layoutState.route.canGoBack)
            layoutState.goBack()
            #expect(layoutState.currentRoute == .file)

            layoutState.goForward()
            layoutState.goForward()
            layoutState.goForward()
            #expect(layoutState.currentRoute == .libraryFolder(folderPath: "/Media/Show"))
            #expect(!layoutState.route.canGoForward)

            layoutState.goBack()
            layoutState.navigate(to: .excerpt)
            #expect(layoutState.currentRoute == .excerpt)
            #expect(!layoutState.route.canGoForward)
            #expect(layoutState.route.history == [.file, .recent, .library, .excerpt])

            layoutState.navigate(to: .excerpt)
            #expect(layoutState.route.history.count == 4)

            layoutState.navigate(to: .excerptList(id: 42))
            #expect(layoutState.selectedExcerptListID == 42)
            layoutState.goBack()
            #expect(layoutState.selectedExcerptListID == nil)
            #expect(layoutState.panelMode == .excerpt)
        }
    }

    @Test
    func compactWindowBreakpointGuardsZeroWidthAndCollapsesOnceBelowThreshold() {
        withTemporaryWorkbenchLayoutUserDefaults { userDefaults in
            let layoutState = WorkbenchLayoutState(userDefaults: userDefaults)
            #expect(layoutState.isSidebarVisible)

            #expect(AppShellLayout.resolvedCompactWindowState(width: 0) == nil)
            #expect(AppShellLayout.resolvedCompactWindowState(width: -10) == nil)

            let threshold = AppShellLayout.sidebarAutoCollapseWindowWidth
            let wideCompact = AppShellLayout.resolvedCompactWindowState(width: threshold)
            #expect(wideCompact == false)
            #expect(!layoutState.collapseSidebarForCompactWindowIfNeeded(isCompactWindow: wideCompact ?? false))
            #expect(layoutState.isSidebarVisible)

            let narrowCompact = AppShellLayout.resolvedCompactWindowState(width: threshold - 1)
            #expect(narrowCompact == true)
            #expect(layoutState.collapseSidebarForCompactWindowIfNeeded(isCompactWindow: narrowCompact ?? false))
            #expect(!layoutState.isSidebarVisible)
            #expect(!layoutState.collapseSidebarForCompactWindowIfNeeded(isCompactWindow: true))
            #expect(!layoutState.collapseSidebarForCompactWindowIfNeeded(isCompactWindow: false))
            #expect(!layoutState.isSidebarVisible)

            let reloaded = WorkbenchLayoutState(userDefaults: userDefaults)
            #expect(!reloaded.isSidebarVisible)
        }
    }

    private func withTemporaryWorkbenchLayoutUserDefaults(_ body: (UserDefaults) -> Void) {
        let wasSuppressed = PointerHoverScrollState.shared.isSuppressedByKeyboardOrController
        let suiteName = "CueSeekerWorkbenchLayoutStateTests-\(UUID().uuidString)"
        let userDefaults = UserDefaults.temporary(suiteName: suiteName)!
        defer {
            if !wasSuppressed {
                PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
            }
            userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        }

        body(userDefaults)
    }
}
