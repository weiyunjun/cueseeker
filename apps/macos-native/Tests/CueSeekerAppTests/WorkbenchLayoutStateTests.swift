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

            // Cross-breakpoint zoom with larger vertical delta keeps topbar (`height: 45`) and shell (`height: 1030`)
            // docked fractions identical at the same pass width.
            let tallShrink = DiscreteSizeTransition(
                kind: .windowZoom,
                startWindowSize: CGSize(width: 900, height: 1400),
                endWindowSize: CGSize(width: 745, height: 660),
                startCompactWindow: false,
                endCompactWindow: true,
                startSidebarVisible: true,
                endSidebarVisible: false
            )
            let midWidth: CGFloat = 822.5
            #expect(abs(tallShrink.dockedSidebarFraction(for: CGSize(width: midWidth, height: 1030)) - 0.5) < 0.001)
            #expect(abs(tallShrink.dockedSidebarFraction(for: CGSize(width: midWidth, height: 45)) - 0.5) < 0.001)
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
    func windowTilingEndpointMatcherCalibratesBareEdgeMarginsQuarterProportionsAndTitlebarDragRestore() {
        let mainMin = CGSize(width: 600, height: 560)

        // Bottom Dock + top menu bar, bare physical left/right screen edges (`7pt` outer, `4pt` center half-gap -> `745pt` halves, `1498pt` fill).
        let laptopScreen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let laptopVisible = CGRect(x: 0, y: 70, width: 1512, height: 874)
        let laptopMetrics = WindowTilingEndpointMatcher.tiledMetrics(
            visibleFrame: laptopVisible,
            screenFrame: laptopScreen,
            minSize: mainMin,
            margin: 8
        )
        #expect(laptopMetrics.leftMargin == 7 && laptopMetrics.rightMargin == 7)
        #expect(laptopMetrics.bottomMargin == 8 && laptopMetrics.topMargin == 8)
        #expect(laptopMetrics.fullWidth == 1498)
        #expect(laptopMetrics.leftHalfWidth == 745 && laptopMetrics.rightHalfWidth == 745)
        #expect(laptopMetrics.fullHeight == 858)

        // Left Dock (`64pt`) + top menu bar (`25pt`), bare right & bottom physical screen edges:
        // left half (`8 + 4 = 12` inset) vs right half (`7 + 4 = 11` inset) and top vs bottom halves differ by `1pt`.
        let leftDockScreen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let leftDockVisible = CGRect(x: 64, y: 0, width: 1856, height: 1055)
        let asymMetrics = WindowTilingEndpointMatcher.tiledMetrics(
            visibleFrame: leftDockVisible,
            screenFrame: leftDockScreen,
            minSize: CGSize(width: 400, height: 300),
            margin: 8
        )
        #expect(asymMetrics.leftMargin == 8 && asymMetrics.rightMargin == 7)
        #expect(asymMetrics.bottomMargin == 7 && asymMetrics.topMargin == 8)
        #expect(asymMetrics.fullWidth == 1841)
        #expect(asymMetrics.leftHalfWidth == 916 && asymMetrics.rightHalfWidth == 917)
        #expect(asymMetrics.fullHeight == 1040)
        #expect(asymMetrics.topHalfHeight == 515 && asymMetrics.bottomHalfHeight == 516)

        // First-frame direction distinguishes asymmetric Left Half (`916`) vs Right Half (`917`).
        let centeredStart = CGRect(x: 500, y: 160, width: 1200, height: 760)
        #expect(WindowTilingEndpointMatcher.matchEndpoint(
            startSize: centeredStart.size,
            startFrame: centeredStart,
            currentFrame: CGRect(x: 476, y: 152, width: 1186, height: 774),
            visibleFrame: leftDockVisible,
            screenFrame: leftDockScreen,
            minSize: mainMin,
            margin: 8
        ) == CGSize(width: 916, height: 1040))
        #expect(WindowTilingEndpointMatcher.matchEndpoint(
            startSize: centeredStart.size,
            startFrame: centeredStart,
            currentFrame: CGRect(x: 522, y: 152, width: 1186, height: 774),
            visibleFrame: leftDockVisible,
            screenFrame: leftDockScreen,
            minSize: mainMin,
            margin: 8
        ) == CGSize(width: 917, height: 1040))

        // Proportional height distance distinguishes Half vs Quarter tiles without requiring `stepDy < -1.5`:
        // 1. Sub-pixel first-frame vertical shrink (`710 -> 709.4`, `stepDy = -0.6`) toward Top-Left Quarter (`1269 x 695`).
        let desktopScreen = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        let desktopVisible = CGRect(x: 0, y: 0, width: 2560, height: 1415)
        let nearQuarterStart = CGRect(x: 300, y: 520, width: 1600, height: 710)
        #expect(WindowTilingEndpointMatcher.matchEndpoint(
            startSize: nearQuarterStart.size,
            startFrame: nearQuarterStart,
            currentFrame: CGRect(x: 288, y: 528, width: 1586.8, height: 709.4),
            visibleFrame: desktopVisible,
            screenFrame: desktopScreen,
            minSize: mainMin,
            margin: 8
        ) == CGSize(width: 1269, height: 695))
        // 2. Window shorter than quarter height (`600 -> 696`, `stepDy > 0`) snapping to Bottom-Right Quarter (`1269 x 696`) vs Right Half (`1269 x 1400`).
        let shortStart = CGRect(x: 900, y: 80, width: 1600, height: 600)
        #expect(WindowTilingEndpointMatcher.matchEndpoint(
            startSize: shortStart.size,
            startFrame: shortStart,
            currentFrame: CGRect(x: 915, y: 77, width: 1586.8, height: 603.8),
            visibleFrame: desktopVisible,
            screenFrame: desktopScreen,
            minSize: mainMin,
            margin: 8
        ) == CGSize(width: 1269, height: 696))
        #expect(WindowTilingEndpointMatcher.matchEndpoint(
            startSize: shortStart.size,
            startFrame: shortStart,
            currentFrame: CGRect(x: 915, y: 77, width: 1586.8, height: 632.0),
            visibleFrame: desktopVisible,
            screenFrame: desktopScreen,
            minSize: mainMin,
            margin: 8
        ) == CGSize(width: 1269, height: 1400))

        // Passing through an unrelated `untiled` size (`780 x 858`) on Frame 1 while expanding from Left Half (`745 x 858`)
        // to Fill (`1498 x 858`) does not self-lock `matchEndpoint` to nil.
        #expect(WindowTilingEndpointMatcher.matchEndpoint(
            startSize: CGSize(width: 745, height: 858),
            startFrame: CGRect(x: 7, y: 78, width: 745, height: 858),
            currentFrame: CGRect(x: 7, y: 78, width: 780, height: 858),
            visibleFrame: laptopVisible,
            screenFrame: laptopScreen,
            minSize: mainMin,
            margin: 8,
            untiledSizes: [CGSize(width: 780, height: 858)]
        ) == CGSize(width: 1498, height: 858))

        // Titlebar drag-away restore matches saved untiled size even when width delta is tiny (`1498 -> 1496`) and height shrinks.
        #expect(WindowTilingEndpointMatcher.matchEndpoint(
            startSize: CGSize(width: 1498, height: 858),
            startFrame: CGRect(x: 7, y: 78, width: 1498, height: 858),
            currentFrame: CGRect(x: 12, y: 96, width: 1496, height: 842),
            visibleFrame: laptopVisible,
            screenFrame: laptopScreen,
            minSize: mainMin,
            margin: 8,
            untiledSizes: [CGSize(width: 1496, height: 720)],
            isTitlebarDragRestore: true
        ) == CGSize(width: 1496, height: 720))

        // Untiled window spanning full `visibleFrame` (`1856 x 1055`, `15pt` wider than `Fill` `1841 x 1040` on Left-Dock screen)
        // dragged upward into menu bar resolves to `Fill` (`1841 x 1040`) instead of falling through to a half-screen tile,
        // across centered, horizontally-shifted-left, and horizontally-shifted-right drag origins.
        let centeredVisibleStart = CGRect(x: 64, y: 32, width: 1856, height: 1055)
        #expect(WindowTilingEndpointMatcher.matchEndpoint(
            startSize: centeredVisibleStart.size,
            startFrame: centeredVisibleStart,
            currentFrame: CGRect(x: 65.6, y: 27.0, width: 1853.0, height: 1052.0),
            visibleFrame: leftDockVisible,
            screenFrame: leftDockScreen,
            minSize: mainMin,
            margin: 8,
            untiledSizes: [centeredVisibleStart.size]
        ) == CGSize(width: 1841, height: 1040))

        let shiftedLeftVisibleStart = CGRect(x: -76, y: 32, width: 1856, height: 1055)
        #expect(WindowTilingEndpointMatcher.matchEndpoint(
            startSize: shiftedLeftVisibleStart.size,
            startFrame: shiftedLeftVisibleStart,
            currentFrame: CGRect(x: -46.4, y: 27.0, width: 1853.0, height: 1052.0),
            visibleFrame: leftDockVisible,
            screenFrame: leftDockScreen,
            minSize: mainMin,
            margin: 8,
            untiledSizes: [centeredVisibleStart.size]
        ) == CGSize(width: 1841, height: 1040))

        let shiftedRightVisibleStart = CGRect(x: 224, y: 32, width: 1856, height: 1055)
        #expect(WindowTilingEndpointMatcher.matchEndpoint(
            startSize: shiftedRightVisibleStart.size,
            startFrame: shiftedRightVisibleStart,
            currentFrame: CGRect(x: 193.6, y: 27.0, width: 1853.0, height: 1052.0),
            visibleFrame: leftDockVisible,
            screenFrame: leftDockScreen,
            minSize: mainMin,
            margin: 8,
            untiledSizes: [centeredVisibleStart.size]
        ) == CGSize(width: 1841, height: 1040))

        // When already within arrival tolerance of `Fill`, returns nil rather than falling through to a half-screen tile.
        #expect(WindowTilingEndpointMatcher.matchEndpoint(
            startSize: centeredVisibleStart.size,
            startFrame: centeredVisibleStart,
            currentFrame: CGRect(x: 71.2, y: 7.8, width: 1842.5, height: 1041.0),
            visibleFrame: leftDockVisible,
            screenFrame: leftDockScreen,
            minSize: mainMin,
            margin: 8,
            untiledSizes: [centeredVisibleStart.size]
        ) == nil)

        // Integer-rounded AppKit first frames (`(dMinX = 0, dMaxX = -2)`, `(dMinX = +2, dMaxX = 0)`, and in-place Menu Fill)
        // on `1504x846` (Left Dock `62pt` -> `visibleFrame = (62, 0, 1442, 821)` -> `Fill = 1427x806`) and `1920x1080`
        // (`Fill = 1841x1040`) consistently lock onto `Fill` instead of collapsing into a degenerate `0.2%`-progress half-tile.
        let scaledScreen = CGRect(x: 0, y: 0, width: 1504, height: 846)
        let scaledVisible = CGRect(x: 62, y: 0, width: 1442, height: 821)
        let scaledDragUpStart = CGRect(x: 62, y: 18, width: 1442, height: 821)
        let scaledInPlaceStart = CGRect(x: 62, y: 0, width: 1442, height: 821)
        for (startRect, firstFrame) in [
            (scaledDragUpStart, CGRect(x: 62, y: 16, width: 1440, height: 819)),
            (scaledDragUpStart, CGRect(x: 64, y: 16, width: 1440, height: 819)),
            (scaledInPlaceStart, CGRect(x: 62, y: 0, width: 1440, height: 821)),
            (scaledInPlaceStart, CGRect(x: 64, y: 1, width: 1440, height: 819)),
        ] {
            #expect(WindowTilingEndpointMatcher.matchEndpoint(
                startSize: startRect.size,
                startFrame: startRect,
                currentFrame: firstFrame,
                visibleFrame: scaledVisible,
                screenFrame: scaledScreen,
                minSize: mainMin,
                margin: 8,
                untiledSizes: [scaledInPlaceStart.size]
            ) == CGSize(width: 1427, height: 806))
        }

        // `1429x806` (5-column docked threshold `1428pt`) does NOT settle early against `1427x806` under `inLiveResize` `0.5pt` tolerance.
        #expect(!WindowTilingEndpointMatcher.isAtTarget(
            CGSize(width: 1429, height: 806),
            start: scaledInPlaceStart.size,
            target: CGSize(width: 1427, height: 806),
            tolerance: 0.5
        ))
        #expect(WindowTilingEndpointMatcher.isAtTarget(
            CGSize(width: 1427, height: 806),
            start: scaledInPlaceStart.size,
            target: CGSize(width: 1427, height: 806),
            tolerance: 0.5
        ))

        let hdDragUpStart = CGRect(x: 64, y: 24, width: 1856, height: 1055)
        let hdInPlaceStart = CGRect(x: 64, y: 0, width: 1856, height: 1055)
        for (startRect, firstFrame) in [
            (hdDragUpStart, CGRect(x: 64, y: 21, width: 1854, height: 1053)),
            (hdDragUpStart, CGRect(x: 66, y: 21, width: 1854, height: 1053)),
            (hdInPlaceStart, CGRect(x: 64, y: 0, width: 1854, height: 1055)),
            (hdInPlaceStart, CGRect(x: 66, y: 1, width: 1854, height: 1053)),
        ] {
            #expect(WindowTilingEndpointMatcher.matchEndpoint(
                startSize: startRect.size,
                startFrame: startRect,
                currentFrame: firstFrame,
                visibleFrame: leftDockVisible,
                screenFrame: leftDockScreen,
                minSize: mainMin,
                margin: 8,
                untiledSizes: [hdInPlaceStart.size]
            ) == CGSize(width: 1841, height: 1040))
        }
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

    @Test
    func discreteSizeTransitionSupportsAllFourKindsAndUnifiedRegionEndpoints() {
        #expect(!DiscreteSizeTransition.Kind.sidebarToggle.isWindowGeometryDriven)
        #expect(DiscreteSizeTransition.Kind.windowZoom.isWindowGeometryDriven)
        #expect(DiscreteSizeTransition.Kind.windowTiling.isWindowGeometryDriven)
        #expect(DiscreteSizeTransition.Kind.fullscreen.isWindowGeometryDriven)

        let compactZoom = DiscreteSizeTransition(
            kind: .fullscreen,
            startWindowSize: CGSize(width: 1000, height: 640),
            endWindowSize: CGSize(width: 1440, height: 900),
            startCompactWindow: false,
            endCompactWindow: false,
            startSidebarVisible: true,
            endSidebarVisible: true
        )
        let workbenchGrid = compactZoom.regionEndpoints(for: .workbenchMediaCardGrid)
        #expect(workbenchGrid.startMaxColumns == WorkbenchControlMetrics.redesignLibraryRecentGridMaxColumnsWithSidebar)
        #expect(workbenchGrid.endMaxColumns == WorkbenchControlMetrics.redesignLibraryRecentGridMaxColumnsWithSidebar)
        #expect(!workbenchGrid.hasEqualWidth)

        let overlayGridGrow = DiscreteSizeTransition(
            kind: .windowTiling,
            startWindowSize: CGSize(width: 900, height: 700),
            endWindowSize: CGSize(width: 1440, height: 900),
            startCompactWindow: false,
            endCompactWindow: false,
            startSidebarVisible: true,
            endSidebarVisible: true
        ).regionEndpoints(for: .playbackOverlayMediaCardGrid)
        #expect(overlayGridGrow.startWidth == 836)
        #expect(overlayGridGrow.endWidth == 1376)
        #expect(overlayGridGrow.startMaxColumns == WorkbenchControlMetrics.redesignLibraryRecentGridMaxColumnsWithoutSidebar)
        #expect(!overlayGridGrow.hasEqualWidth)

        let cappedTransition = DiscreteSizeTransition(
            kind: .fullscreen,
            startWindowSize: CGSize(width: 1100, height: 700),
            endWindowSize: CGSize(width: 1440, height: 900),
            startCompactWindow: false,
            endCompactWindow: false,
            startSidebarVisible: true,
            endSidebarVisible: true
        )
        let panelCapped = cappedTransition.regionEndpoints(for: .commandPanelContent)
        #expect(panelCapped.hasEqualWidth)
        #expect(panelCapped.hasEqualEndpoints)
        #expect(panelCapped.startWidth == 680)
    }

    @Test
    func sidebarMotionStateProgressesAndConvergesWithLayoutChanges() {
        let midDocked = WorkbenchSidebarMotionState.interpolatedFractions(
            startOpen: 1,
            startDocked: 1,
            targetOpen: 0,
            targetDocked: 0,
            elapsed: DiscreteSizeTransition.sidebarToggleDuration / 2,
            duration: DiscreteSizeTransition.sidebarToggleDuration
        )
        #expect(!midDocked.isFinished)
        #expect(abs(midDocked.open - 0.5) < 0.001)
        #expect(abs(midDocked.docked - 0.5) < 0.001)

        let quarterOverlay = WorkbenchSidebarMotionState.interpolatedFractions(
            startOpen: 0,
            startDocked: 0,
            targetOpen: 1,
            targetDocked: 0,
            elapsed: DiscreteSizeTransition.sidebarToggleDuration * 0.25,
            duration: DiscreteSizeTransition.sidebarToggleDuration
        )
        #expect(!quarterOverlay.isFinished)
        #expect(quarterOverlay.open > 0 && quarterOverlay.open < 0.25)
        #expect(quarterOverlay.docked == 0)

        let finished = WorkbenchSidebarMotionState.interpolatedFractions(
            startOpen: 0,
            startDocked: 0,
            targetOpen: 1,
            targetDocked: 1,
            elapsed: DiscreteSizeTransition.sidebarToggleDuration,
            duration: DiscreteSizeTransition.sidebarToggleDuration
        )
        #expect(finished.isFinished)
        #expect(finished.open == 1 && finished.docked == 1)

        withTemporaryWorkbenchLayoutUserDefaults { userDefaults in
            let layoutState = WorkbenchLayoutState(userDefaults: userDefaults)
            #expect(layoutState.sidebarMotion.openFraction == 1)
            #expect(layoutState.sidebarMotion.dockedFraction == 1)

            layoutState.toggleSidebarVisibility()
            #expect(layoutState.sidebarMotion.openFraction == 0)
            #expect(layoutState.sidebarMotion.dockedFraction == 0)

            layoutState.toggleSidebarVisibility()
            #expect(layoutState.sidebarMotion.openFraction == 1)
            #expect(layoutState.sidebarMotion.dockedFraction == 1)

            // Entering compact width auto-collapses both sidebar fractions; manual reopen in compact keeps docked at 0.
            #expect(layoutState.syncCompactWindow(width: 720, collapsesSidebar: true))
            #expect(layoutState.sidebarMotion.openFraction == 0)
            #expect(layoutState.sidebarMotion.dockedFraction == 0)

            layoutState.toggleSidebarVisibility()
            #expect(layoutState.sidebarMotion.openFraction == 1)
            #expect(layoutState.sidebarMotion.dockedFraction == 0)

            // Cancelling sidebar motion (e.g. hiding chrome or preempting with fullscreen) settles immediately.
            #expect(layoutState.beginDiscreteSidebarToggleTransition(windowSize: CGSize(width: 720, height: 640)))
            #expect(!layoutState.isSidebarVisible)
            #expect(layoutState.isVideoSizeTransitionInProgress)
            layoutState.cancelSidebarMotionIfNeeded()
            #expect(!layoutState.isVideoSizeTransitionInProgress)
            #expect(layoutState.sidebarMotion.openFraction == 0)
            #expect(layoutState.sidebarMotion.dockedFraction == 0)
        }
    }

    @Test
    func windowSizeTransitionStateHandlesFullscreenReplacementSettingsIsomorphismAndIdempotentEnd() {
        withTemporaryWorkbenchLayoutUserDefaults { userDefaults in
            let layoutState = WorkbenchLayoutState(userDefaults: userDefaults)
            #expect(layoutState.beginDiscreteSidebarToggleTransition(windowSize: CGSize(width: 1000, height: 640)))
            #expect(layoutState.isVideoSizeTransitionInProgress)

            // Non-fullscreen transitions cannot preempt an active non-fullscreen transition.
            #expect(!layoutState.beginDiscreteZoomTransition(
                kind: .windowZoom,
                startWindowSize: CGSize(width: 1000, height: 640),
                endWindowSize: CGSize(width: 1200, height: 700),
                hidesWorkbenchChrome: false
            ))

            // System fullscreen replaces an in-flight sidebar/zoom transition and rejects duplicate fullscreen.
            #expect(layoutState.beginDiscreteZoomTransition(
                kind: .fullscreen,
                startWindowSize: CGSize(width: 1000, height: 640),
                endWindowSize: CGSize(width: 1440, height: 900),
                hidesWorkbenchChrome: false
            ))
            #expect(layoutState.discreteSizeTransition?.kind == .fullscreen)
            #expect(layoutState.discreteSizeTransition?.endWindowSize == CGSize(width: 1440, height: 900))
            #expect(!layoutState.beginDiscreteZoomTransition(
                kind: .fullscreen,
                startWindowSize: CGSize(width: 1000, height: 640),
                endWindowSize: CGSize(width: 1440, height: 900),
                hidesWorkbenchChrome: false
            ))

            layoutState.endVideoSizeTransition()
            layoutState.endVideoSizeTransition()
            #expect(!layoutState.isVideoSizeTransitionInProgress)
            #expect(layoutState.discreteSizeTransition == nil)

            let settings = SettingsStore(userDefaults: userDefaults)
            #expect(settings.beginDiscreteSizeTransition(
                kind: .windowTiling,
                startWindowSize: CGSize(width: 880, height: 640),
                endWindowSize: CGSize(width: 1200, height: 900)
            ))
            #expect(settings.isWindowSizeTransitionInProgress)
            #expect(settings.discreteSizeTransition?.kind == .windowTiling)
            settings.endDiscreteSizeTransition()
            #expect(!settings.isWindowSizeTransitionInProgress)
            #expect(settings.discreteSizeTransition == nil)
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
