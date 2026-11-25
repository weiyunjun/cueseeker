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
    func compactWindowBreakpointCollapsesOnceBelowThreshold() {
        withTemporaryWorkbenchLayoutUserDefaults { userDefaults in
            let layoutState = WorkbenchLayoutState(userDefaults: userDefaults)
            #expect(layoutState.isSidebarVisible)

            let threshold = AppShellLayout.sidebarAutoCollapseWindowWidth
            #expect(!AppShellLayout.isCompactWindow(width: threshold))
            #expect(!layoutState.collapseSidebarForCompactWindowIfNeeded(isCompactWindow: false))
            #expect(layoutState.isSidebarVisible)

            #expect(AppShellLayout.isCompactWindow(width: threshold - 1))
            #expect(layoutState.collapseSidebarForCompactWindowIfNeeded(isCompactWindow: true))
            #expect(!layoutState.isSidebarVisible)
            #expect(!layoutState.collapseSidebarForCompactWindowIfNeeded(isCompactWindow: true))
            #expect(!layoutState.collapseSidebarForCompactWindowIfNeeded(isCompactWindow: false))
            #expect(!layoutState.isSidebarVisible)

            let reloaded = WorkbenchLayoutState(userDefaults: userDefaults)
            #expect(!reloaded.isSidebarVisible)
        }
    }

    @Test
    func syncCompactWindowRetainsOverlaySidebarInsideCompactRangeAndCollapsesOnlyOnCrossingEdge() {
        withTemporaryWorkbenchLayoutUserDefaults { userDefaults in
            let initialCompact = WorkbenchLayoutState(userDefaults: userDefaults)
            #expect(initialCompact.syncCompactWindow(width: 720, collapsesSidebar: true))
            #expect(initialCompact.isCompactWindow)
            #expect(!initialCompact.isSidebarVisible)

            // Manually expanding the overlay sidebar in `< 840px` survives compact width/height resizes.
            initialCompact.toggleSidebarVisibility()
            #expect(initialCompact.isSidebarVisible)
            #expect(!initialCompact.syncCompactWindow(width: 780, collapsesSidebar: true))
            #expect(!initialCompact.syncCompactWindow(width: 660, collapsesSidebar: true))
            #expect(initialCompact.isSidebarVisible)

            // Widening across `840px` keeps the expanded sidebar open as docked.
            #expect(!initialCompact.syncCompactWindow(width: 960, collapsesSidebar: true))
            #expect(!initialCompact.isCompactWindow)
            #expect(initialCompact.isSidebarVisible)

            // Shrinking back across `840px` triggers auto-collapse once; widening again stays collapsed.
            #expect(initialCompact.syncCompactWindow(width: 820, collapsesSidebar: true))
            #expect(initialCompact.isCompactWindow)
            #expect(!initialCompact.isSidebarVisible)
            #expect(!initialCompact.syncCompactWindow(width: 960, collapsesSidebar: true))
            #expect(!initialCompact.isSidebarVisible)

            // Shrinking during Playback (`collapsesSidebar: false`) defers auto-collapse until Workbench return.
            initialCompact.setSidebarVisible(true)
            #expect(!initialCompact.syncCompactWindow(width: 1000, collapsesSidebar: true))
            #expect(!initialCompact.syncCompactWindow(width: 700, collapsesSidebar: false))
            #expect(initialCompact.isSidebarVisible)
            #expect(initialCompact.syncCompactWindow(width: 700, collapsesSidebar: true))
            #expect(!initialCompact.isSidebarVisible)
        }
    }

    @Test
    func discreteZoomTransitionDefersSidebarCommitUntilSettleAndSupportsPureHeightAndCompactRetention() {
        withTemporaryWorkbenchLayoutUserDefaults { userDefaults in
            let layoutState = WorkbenchLayoutState(userDefaults: userDefaults)
            _ = layoutState.syncCompactWindow(width: 1200, collapsesSidebar: true)
            #expect(layoutState.isSidebarVisible)
            #expect(!layoutState.isCompactWindow)

            // Wide docked -> compact shrink keeps sidebar visible on Frame 1 and interpolates to collapsed.
            #expect(layoutState.beginDiscreteZoomTransition(
                startWindowSize: CGSize(width: 1200, height: 800),
                endWindowSize: CGSize(width: 700, height: 800),
                hidesWorkbenchChrome: false
            ))
            #expect(layoutState.isSidebarVisible)
            #expect(!layoutState.isCompactWindow)
            let shrink = layoutState.discreteSizeTransition!
            #expect(shrink.startSidebarVisible && !shrink.endSidebarVisible)
            #expect(shrink.startDockedSidebarVisible && !shrink.endDockedSidebarVisible)
            #expect(abs(shrink.sidebarOpenFraction(for: CGSize(width: 950, height: 800)) - 0.5) < 0.001)
            #expect(abs(shrink.dockedSidebarFraction(for: CGSize(width: 950, height: 800)) - 0.5) < 0.001)

            layoutState.endDiscreteZoomTransition(finalWindowWidth: 700, hidesWorkbenchChrome: false)
            #expect(layoutState.discreteSizeTransition == nil)
            #expect(layoutState.isCompactWindow)
            #expect(!layoutState.isSidebarVisible)

            // Manually opened compact overlay sidebar stays open across `< 840px` tiling AND across `>= 840px` expansion.
            layoutState.toggleSidebarVisibility()
            #expect(layoutState.beginDiscreteZoomTransition(
                startWindowSize: CGSize(width: 700, height: 800),
                endWindowSize: CGSize(width: 640, height: 900),
                hidesWorkbenchChrome: false
            ))
            #expect(layoutState.discreteSizeTransition?.endSidebarVisible == true)
            layoutState.endDiscreteZoomTransition(finalWindowWidth: 640, hidesWorkbenchChrome: false)
            #expect(layoutState.isSidebarVisible)

            #expect(layoutState.beginDiscreteZoomTransition(
                startWindowSize: CGSize(width: 640, height: 900),
                endWindowSize: CGSize(width: 1040, height: 900),
                hidesWorkbenchChrome: false
            ))
            let expand = layoutState.discreteSizeTransition!
            #expect(expand.startSidebarVisible && expand.endSidebarVisible)
            #expect(!expand.startDockedSidebarVisible && expand.endDockedSidebarVisible)
            #expect(abs(expand.sidebarOpenFraction(for: CGSize(width: 840, height: 900)) - 1.0) < 0.001)
            #expect(abs(expand.dockedSidebarFraction(for: CGSize(width: 840, height: 900)) - 0.5) < 0.001)
            layoutState.endDiscreteZoomTransition(finalWindowWidth: 1040, hidesWorkbenchChrome: false)
            #expect(!layoutState.isCompactWindow)
            #expect(layoutState.isSidebarVisible)

            // Pure-height zoom uses vertical delta for progress.
            let pureHeight = DiscreteSizeTransition(
                kind: .windowZoom,
                startWindowSize: CGSize(width: 880, height: 640),
                endWindowSize: CGSize(width: 880, height: 900),
                startCompactWindow: false,
                endCompactWindow: false,
                startSidebarVisible: true,
                endSidebarVisible: true
            )
            #expect(abs(pureHeight.progress(for: CGSize(width: 880, height: 770)) - 0.5) < 0.001)
        }
    }

    @Test
    func windowTilingEndpointMatcherResolvesMarginsMinSizeDirectJumpsAndEdgeDisambiguation() {
        let visibleFrame = CGRect(x: 0, y: 0, width: 1512, height: 944)
        let mainMin = CGSize(width: 600, height: 560)
        let settingsMin = CGSize(width: 880, height: 420)

        let margined = WindowTilingEndpointMatcher.tiledCandidateSizes(
            visibleFrame: visibleFrame,
            minSize: mainMin,
            margin: 8
        )
        #expect(margined[0] == CGSize(width: 1496, height: 928))
        #expect(margined[1] == CGSize(width: 744, height: 928))
        // Quarter / horizontal-half height `(944 - 24) / 2 = 460` clamps up to main window minHeight `560`.
        #expect(margined[2] == CGSize(width: 1496, height: 560))
        #expect(margined[3] == CGSize(width: 744, height: 560))

        // Settings minWidth `880` clamps left/right half width up to `880`.
        let settingsTiles = WindowTilingEndpointMatcher.tiledCandidateSizes(
            visibleFrame: visibleFrame,
            minSize: settingsMin,
            margin: 0
        )
        #expect(settingsTiles[1] == CGSize(width: 880, height: 944))

        // Single-frame jump directly to target returns nil.
        #expect(WindowTilingEndpointMatcher.matchEndpoint(
            startSize: CGSize(width: 1000, height: 720),
            currentFrame: CGRect(x: 8, y: 8, width: 744, height: 928),
            visibleFrame: visibleFrame,
            minSize: mainMin,
            margin: 8
        ) == nil)

        // Frame 1 moving from `(1000, 720)` toward Left Half `(744, 928)`.
        #expect(WindowTilingEndpointMatcher.matchEndpoint(
            startSize: CGSize(width: 1000, height: 720),
            currentFrame: CGRect(x: 120, y: 80, width: 974, height: 741),
            visibleFrame: visibleFrame,
            minSize: mainMin,
            margin: 8,
            untiledSizes: [CGSize(width: 1000, height: 720)]
        ) == CGSize(width: 744, height: 928))

        // Full `visibleFrame` `(1512, 944)` dragged past bottom screen edge to right screen edge and released:
        // height fluctuates upward or settles early while width shrinks slightly -> still locks onto Right Half `(744, 928)`.
        let offscreenRightStart = CGRect(x: 340, y: -140, width: 1512, height: 944)
        #expect(WindowTilingEndpointMatcher.matchEndpoint(
            startSize: offscreenRightStart.size,
            startFrame: offscreenRightStart,
            currentFrame: CGRect(x: 348, y: -108, width: 1509, height: 948),
            visibleFrame: visibleFrame,
            minSize: mainMin,
            margin: 8,
            untiledSizes: [CGSize(width: 1180, height: 760)]
        ) == CGSize(width: 744, height: 928))
        #expect(WindowTilingEndpointMatcher.matchEndpoint(
            startSize: offscreenRightStart.size,
            startFrame: offscreenRightStart,
            currentFrame: CGRect(x: 360, y: 8, width: 1508, height: 928),
            visibleFrame: visibleFrame,
            minSize: mainMin,
            margin: 8,
            untiledSizes: [CGSize(width: 1180, height: 760)]
        ) == CGSize(width: 744, height: 928))

        // Dominant-axis target arrival tolerates non-dominant vertical spring lag once width reaches Right Half.
        #expect(WindowTilingEndpointMatcher.isAtTarget(
            CGSize(width: 744, height: 936),
            start: offscreenRightStart.size,
            target: CGSize(width: 744, height: 928)
        ))

        // Holding titlebar while dragging away from Right Half `(744, 928)` locks directly onto untiled restoration size.
        #expect(WindowTilingEndpointMatcher.matchEndpoint(
            startSize: CGSize(width: 744, height: 928),
            startFrame: CGRect(x: 760, y: 8, width: 744, height: 928),
            currentFrame: CGRect(x: 688, y: 24, width: 752, height: 926),
            visibleFrame: visibleFrame,
            minSize: mainMin,
            margin: 8,
            untiledSizes: [CGSize(width: 1180, height: 760)],
            isTitlebarDragRestore: true
        ) == CGSize(width: 1180, height: 760))

        // Edge disambiguation from Left Half `(744, 928)` when untiled is `(1100, 928)` vs Fill `(1496, 928)`:
        // 1. Pinned at `minX = 8` resolves to Fill `(1496, 928)`.
        #expect(WindowTilingEndpointMatcher.matchEndpoint(
            startSize: CGSize(width: 744, height: 928),
            startFrame: CGRect(x: 8, y: 8, width: 744, height: 928),
            currentFrame: CGRect(x: 8, y: 8, width: 800, height: 928),
            visibleFrame: visibleFrame,
            minSize: mainMin,
            margin: 8,
            untiledSizes: [CGSize(width: 1100, height: 928)]
        ) == CGSize(width: 1496, height: 928))
        // 2. Unpinned `minX = 96` (Menu Return to Previous Size) resolves to untiled `(1100, 928)`.
        #expect(WindowTilingEndpointMatcher.matchEndpoint(
            startSize: CGSize(width: 744, height: 928),
            startFrame: CGRect(x: 8, y: 8, width: 744, height: 928),
            currentFrame: CGRect(x: 96, y: 8, width: 800, height: 928),
            visibleFrame: visibleFrame,
            minSize: mainMin,
            margin: 8,
            untiledSizes: [CGSize(width: 1100, height: 928)]
        ) == CGSize(width: 1100, height: 928))
    }

    @Test
    func pointerHoverScrollStateIsolatesPerSurfaceDiscreteTransitions() {
        let state = PointerHoverScrollState.shared
        state.setDiscreteSizeTransitionActive(false, for: .main)
        state.setDiscreteSizeTransitionActive(false, for: .settings)
        state.clearSuppressionForOverlayClose(recalculate: false)
        defer {
            state.setDiscreteSizeTransitionActive(false, for: .main)
            state.setDiscreteSizeTransitionActive(false, for: .settings)
            state.clearSuppressionForOverlayClose(recalculate: false)
        }

        let origin = CGPoint(x: 300, y: 300)
        state.setDiscreteSizeTransitionActive(true, for: .settings, atScreenLocation: origin)
        #expect(state.isTransitionHoverSuppressed(for: .settings))
        #expect(!state.isTransitionHoverSuppressed(for: .main))

        // Moving pointer while `.settings` transition is active keeps `.settings` suppressed.
        _ = state.notePointerMoved(atScreenLocation: CGPoint(x: 320, y: 300), deferWindowEvaluation: true)
        #expect(state.isTransitionHoverSuppressed(for: .settings))
        #expect(!state.isTransitionHoverSuppressed(for: .main))

        // Settling `.settings` keeps stationary pointer suppressed until >= 0.5pt movement.
        let settlePoint = CGPoint(x: 320, y: 300)
        state.setDiscreteSizeTransitionActive(false, for: .settings, atScreenLocation: settlePoint)
        _ = state.notePointerMoved(atScreenLocation: CGPoint(x: 320.2, y: 300), deferWindowEvaluation: true)
        #expect(state.isTransitionHoverSuppressed(for: .settings))

        _ = state.notePointerMoved(atScreenLocation: CGPoint(x: 321.0, y: 300), deferWindowEvaluation: true)
        #expect(!state.isTransitionHoverSuppressed(for: .settings))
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
