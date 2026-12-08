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
    func pointerHoverScrollStateClearsClosedSurfaceWithoutDisturbingOtherWindow() {
        let state = PointerHoverScrollState.shared
        state.clearTransitionHoverSuppression(for: .main)
        state.clearTransitionHoverSuppression(for: .settings)
        state.clearSuppressionForOverlayClose(recalculate: false)
        defer {
            state.clearTransitionHoverSuppression(for: .main)
            state.clearTransitionHoverSuppression(for: .settings)
            state.clearSuppressionForOverlayClose(recalculate: false)
        }

        let origin = CGPoint(x: 400, y: 400)
        state.setDiscreteSizeTransitionActive(true, for: .main, atScreenLocation: origin)
        state.setDiscreteSizeTransitionActive(true, for: .settings, atScreenLocation: origin)
        state.setDiscreteSizeTransitionActive(false, for: .settings, atScreenLocation: origin)
        #expect(state.isTransitionHoverSuppressed(for: .settings))
        #expect(state.isTransitionHoverSuppressed(for: .main))

        state.clearTransitionHoverSuppression(for: .settings)
        #expect(!state.isTransitionHoverSuppressed(for: .settings))
        #expect(!state.activeDiscreteTransitionSurfaces.contains(.settings))
        #expect(state.isTransitionHoverSuppressed(for: .main))
        #expect(state.activeDiscreteTransitionSurfaces.contains(.main))

        state.setDiscreteSizeTransitionActive(true, for: .settings, atScreenLocation: origin)
        #expect(state.activeDiscreteTransitionSurfaces.contains(.settings))
        state.clearTransitionHoverSuppression(for: .settings)
        #expect(!state.activeDiscreteTransitionSurfaces.contains(.settings))
        #expect(!state.isTransitionHoverSuppressed(for: .settings))

        state.clearTransitionHoverSuppression(for: .main)
        #expect(!state.isDiscreteSizeTransitionActive)
        #expect(!state.isTransitionHoverSuppressed(for: .main))
    }

    @Test
    func discreteSizeTransitionSupportsAllKindsAndUnifiedRegionEndpoints() {
        #expect(!DiscreteSizeTransition.Kind.sidebarToggle.isWindowGeometryDriven)
        #expect(DiscreteSizeTransition.Kind.windowZoom.isWindowGeometryDriven)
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
            kind: .windowZoom,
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

        let midOverlayToDocked = WorkbenchSidebarMotionState.interpolatedFractions(
            startOpen: 1,
            startDocked: 0,
            targetOpen: 1,
            targetDocked: 1,
            elapsed: DiscreteSizeTransition.sidebarToggleDuration / 2,
            duration: DiscreteSizeTransition.sidebarToggleDuration
        )
        #expect(!midOverlayToDocked.isFinished)
        #expect(abs(midOverlayToDocked.open - 1.0) < 0.001)
        #expect(abs(midOverlayToDocked.docked - 0.5) < 0.001)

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

            // Entering compact width auto-collapses both sidebar fractions; manual reopen in compact keeps docked at 0,
            // and widening across `840px` converges dockedFraction to 1.
            #expect(layoutState.syncCompactWindow(width: 720, collapsesSidebar: true))
            #expect(layoutState.sidebarMotion.openFraction == 0)
            #expect(layoutState.sidebarMotion.dockedFraction == 0)

            layoutState.toggleSidebarVisibility()
            #expect(layoutState.sidebarMotion.openFraction == 1)
            #expect(layoutState.sidebarMotion.dockedFraction == 0)

            #expect(!layoutState.syncCompactWindow(width: 960, collapsesSidebar: true))
            #expect(layoutState.sidebarMotion.openFraction == 1)
            #expect(layoutState.sidebarMotion.dockedFraction == 1)

            // Cancelling sidebar motion (e.g. hiding chrome or preempting with fullscreen) settles immediately.
            #expect(layoutState.beginDiscreteSidebarToggleTransition(windowSize: CGSize(width: 960, height: 640)))
            #expect(!layoutState.isSidebarVisible)
            #expect(layoutState.isVideoSizeTransitionInProgress)
            layoutState.cancelSidebarMotionIfNeeded()
            #expect(!layoutState.isVideoSizeTransitionInProgress)
            #expect(layoutState.sidebarMotion.openFraction == 0)
            #expect(layoutState.sidebarMotion.dockedFraction == 0)
        }
    }

    @Test
    func sidebarMotionDefersCompletionToNextMainTurnAndIgnoresStaleGenerations() async {
        let motion = WorkbenchSidebarMotionState(openFraction: 1, dockedFraction: 0)
        let initialGeneration = motion.animationGeneration
        var finishCount = 0

        #expect(motion.beginAnimation(
            toOpen: 0,
            toDocked: 0,
            duration: DiscreteSizeTransition.sidebarToggleDuration
        ) {
            finishCount += 1
        })
        #expect(motion.animationGeneration == initialGeneration + 1)

        motion.advanceFrame(elapsed: DiscreteSizeTransition.sidebarToggleDuration * 0.5)
        #expect(abs(motion.openFraction - 0.5) < 0.001)
        #expect(finishCount == 0)

        motion.advanceFrame(elapsed: DiscreteSizeTransition.sidebarToggleDuration)
        #expect(abs(motion.openFraction - 0.5) < 0.001)
        #expect(finishCount == 0)

        await drainMainQueueTurn()
        #expect(motion.openFraction == 0)
        #expect(motion.dockedFraction == 0)
        #expect(finishCount == 1)

        var staleSnapCompleted = false
        #expect(motion.beginAnimation(
            toOpen: 1,
            toDocked: 1,
            duration: DiscreteSizeTransition.sidebarToggleDuration
        ) {
            staleSnapCompleted = true
        })
        motion.advanceFrame(elapsed: DiscreteSizeTransition.sidebarToggleDuration * 0.25)
        motion.advanceFrame(elapsed: DiscreteSizeTransition.sidebarToggleDuration)
        motion.snap(open: 0, docked: 0)
        await drainMainQueueTurn()
        #expect(!staleSnapCompleted)
        #expect(motion.openFraction == 0)
        #expect(motion.dockedFraction == 0)

        var staleRestartCompleted = false
        var activeRestartCompleted = false
        #expect(motion.beginAnimation(
            toOpen: 1,
            toDocked: 0,
            duration: DiscreteSizeTransition.sidebarToggleDuration
        ) {
            staleRestartCompleted = true
        })
        motion.advanceFrame(elapsed: DiscreteSizeTransition.sidebarToggleDuration)
        #expect(motion.beginAnimation(
            toOpen: 0.5,
            toDocked: 0.5,
            duration: DiscreteSizeTransition.sidebarToggleDuration
        ) {
            activeRestartCompleted = true
        })
        motion.advanceFrame(elapsed: DiscreteSizeTransition.sidebarToggleDuration * 0.5)
        await drainMainQueueTurn()
        #expect(!staleRestartCompleted)
        #expect(!activeRestartCompleted)
        #expect(abs(motion.openFraction - 0.25) < 0.001)
        #expect(abs(motion.dockedFraction - 0.25) < 0.001)
    }

    private func drainMainQueueTurn() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async {
                continuation.resume()
            }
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
            #expect(settings.beginWindowSizeTransition(isFullscreen: false))
            #expect(settings.isWindowSizeTransitionInProgress)
            #expect(PointerHoverScrollState.shared.isTransitionHoverSuppressed(for: .settings))
            #expect(!settings.beginWindowSizeTransition(isFullscreen: false))
            #expect(settings.beginWindowSizeTransition(isFullscreen: true))
            #expect(!settings.beginWindowSizeTransition(isFullscreen: true))
            #expect(!settings.beginWindowSizeTransition(isFullscreen: false))
            #expect(settings.isWindowSizeTransitionInProgress)
            settings.endWindowSizeTransition()
            settings.endWindowSizeTransition()
            #expect(!settings.isWindowSizeTransitionInProgress)
        }
    }

    @Test
    func transitionBeginAndEndCommitStateBeforeObjectWillChangeAndInvokeOnCompletedAfterSettle() {
        withTemporaryWorkbenchLayoutUserDefaults { userDefaults in
            let layoutState = WorkbenchLayoutState(userDefaults: userDefaults)
            var observedDuringNotify: [(isTransitioning: Bool, kind: DiscreteSizeTransition.Kind?)] = []
            let cancellable = layoutState.objectWillChange.sink {
                observedDuringNotify.append((
                    layoutState.isVideoSizeTransitionInProgress,
                    layoutState.discreteSizeTransition?.kind
                ))
            }

            var completedSnapshot: (isTransitioning: Bool, kind: DiscreteSizeTransition.Kind?)?
            #expect(layoutState.beginDiscreteSidebarToggleTransition(
                windowSize: CGSize(width: 1100, height: 720),
                duration: 1.0,
                onCompleted: {
                    completedSnapshot = (
                        layoutState.isVideoSizeTransitionInProgress,
                        layoutState.discreteSizeTransition?.kind
                    )
                }
            ))
            #expect(!observedDuringNotify.isEmpty)
            #expect(observedDuringNotify.allSatisfy { $0.isTransitioning && $0.kind == .sidebarToggle })
            #expect(completedSnapshot == nil)

            // Rejected duplicate begin does not emit spurious objectWillChange.
            let countBeforeRejectedBegin = observedDuringNotify.count
            #expect(!layoutState.beginDiscreteZoomTransition(
                kind: .windowZoom,
                startWindowSize: CGSize(width: 1100, height: 720),
                endWindowSize: CGSize(width: 1300, height: 800),
                hidesWorkbenchChrome: false
            ))
            #expect(observedDuringNotify.count == countBeforeRejectedBegin)

            observedDuringNotify.removeAll()
            layoutState.endVideoSizeTransition()
            #expect(observedDuringNotify.count == 1)
            #expect(observedDuringNotify[0].isTransitioning == false)
            #expect(observedDuringNotify[0].kind == nil)
            #expect(completedSnapshot?.isTransitioning == false)
            #expect(completedSnapshot?.kind == nil)

            // Idempotent second end emits no redundant notification.
            observedDuringNotify.removeAll()
            layoutState.endVideoSizeTransition()
            #expect(observedDuringNotify.isEmpty)

            // Zoom begin & end also expose committed state synchronously inside objectWillChange.
            #expect(layoutState.beginDiscreteZoomTransition(
                kind: .windowZoom,
                startWindowSize: CGSize(width: 1100, height: 720),
                endWindowSize: CGSize(width: 1400, height: 900),
                hidesWorkbenchChrome: false
            ))
            #expect(observedDuringNotify.count == 1)
            #expect(observedDuringNotify[0].isTransitioning == true)
            #expect(observedDuringNotify[0].kind == .windowZoom)

            observedDuringNotify.removeAll()
            layoutState.endDiscreteZoomTransition(finalWindowWidth: 1400, hidesWorkbenchChrome: false)
            #expect(!observedDuringNotify.isEmpty)
            #expect(observedDuringNotify.allSatisfy { !$0.isTransitioning && $0.kind == nil })

            withExtendedLifetime(cancellable) {}
        }
    }

    @Test
    func dialogAndCommandPanelUnifiedMarginsAndHeightClamping() {
        #expect(WorkbenchControlMetrics.redesignAppTopbarHeight == 45)
        #expect(WorkbenchControlMetrics.redesignWorkbenchTopbarHeight == 45)
        #expect(WorkbenchControlMetrics.redesignDialogMaxHeight == 720)
        #expect(WorkbenchControlMetrics.redesignCommandPanelMaxHeight == 720)
        #expect(WorkbenchControlMetrics.redesignDialogWindowHorizontalMargin == 24)
        #expect(WorkbenchControlMetrics.redesignDialogWindowTopbarGap == 24)
        #expect(WorkbenchControlMetrics.redesignDialogWindowVerticalMargin == 69)

        let mainMinAvailable = WorkbenchControlMetrics.dialogAvailableSize(
            in: CGSize(width: 600, height: 560)
        )
        #expect(mainMinAvailable == CGSize(width: 552, height: 422))
        #expect((560 - mainMinAvailable.height) / 2 - WorkbenchControlMetrics.redesignAppTopbarHeight == 24)

        let wideAvailable = WorkbenchControlMetrics.dialogAvailableSize(
            in: CGSize(width: 1200, height: 900)
        )
        #expect(wideAvailable == CGSize(width: 1152, height: 762))

        let settingsMinAvailable = WorkbenchControlMetrics.dialogAvailableSize(
            in: CGSize(width: 880, height: 420)
        )
        #expect(settingsMinAvailable == CGSize(width: 832, height: 282))
        #expect((420 - settingsMinAvailable.height) / 2 - WorkbenchControlMetrics.redesignAppTopbarHeight == 24)

        #expect(WorkbenchControlMetrics.dialogAvailableSize(in: CGSize(width: 20, height: 100)) == .zero)
        #expect(WorkbenchControlMetrics.dialogAvailableSize(in: CGSize(width: CGFloat.infinity, height: CGFloat.nan)) == .zero)

        // Fixed-height dialogs clamp to min(targetHeight, 720, availableHeight).
        #expect(WorkbenchControlMetrics.resolvedFixedDialogHeight(
            targetHeight: WorkbenchControlMetrics.redesignTaskPanelHeight,
            availableHeight: mainMinAvailable.height
        ) == 422)
        #expect(WorkbenchControlMetrics.resolvedFixedDialogHeight(
            targetHeight: WorkbenchControlMetrics.redesignTaskPanelHeight,
            availableHeight: wideAvailable.height
        ) == 500)
        #expect(WorkbenchControlMetrics.resolvedFixedDialogHeight(
            targetHeight: WorkbenchControlMetrics.redesignFilterDialogHeight,
            availableHeight: mainMinAvailable.height
        ) == 422)
        #expect(WorkbenchControlMetrics.resolvedFixedDialogHeight(
            targetHeight: WorkbenchControlMetrics.redesignFilterDialogHeight,
            availableHeight: wideAvailable.height
        ) == 600)
        #expect(WorkbenchControlMetrics.resolvedFixedDialogHeight(
            targetHeight: 900,
            availableHeight: 1000
        ) == 720)

        // Content-fitting dialogs cap at min(720, availableHeight).
        #expect(WorkbenchControlMetrics.resolvedScrollFitDialogMaxHeight(availableHeight: mainMinAvailable.height) == 422)
        #expect(WorkbenchControlMetrics.resolvedScrollFitDialogMaxHeight(availableHeight: settingsMinAvailable.height) == 282)
        #expect(WorkbenchControlMetrics.resolvedScrollFitDialogMaxHeight(availableHeight: wideAvailable.height) == 720)
        #expect(WorkbenchControlMetrics.resolvedScrollFitDialogMaxHeight(availableHeight: .infinity) == 720)

        // Filter (X-Large 720) and Command Panel stay identically wide across arbitrary window widths.
        for windowWidth: CGFloat in [600, 650, 720, 767, 768, 880, 1000, 1200] {
            let windowSize = CGSize(width: windowWidth, height: 900)
            let available = WorkbenchControlMetrics.dialogAvailableSize(in: windowSize)
            let filterWidth = WorkbenchControlMetrics.resolvedDialogWidth(
                targetWidth: WorkbenchControlMetrics.redesignDialogWidthXLarge,
                availableWidth: available.width
            )
            let commandPanel = WorkbenchControlMetrics.commandPanelSize(in: windowSize)
            #expect(filterWidth == commandPanel.width)
            #expect(filterWidth == min(720, windowWidth - 48))
            #expect(commandPanel.height == 720)
        }
        #expect(WorkbenchControlMetrics.commandPanelSize(in: CGSize(width: 600, height: 560)) == CGSize(width: 552, height: 422))

        // Excerpt List Editor 2-column threshold stays at windowWidth >= 768 (availableWidth >= 720).
        #expect(WorkbenchControlMetrics.dialogAvailableSize(in: CGSize(width: 767, height: 800)).width == 719)
        #expect(WorkbenchControlMetrics.dialogAvailableSize(in: CGSize(width: 768, height: 800)).width == 720)
    }

    @Test
    func commandPanelMediaCardGridUsesUnifiedMarginsAndColumnCounts() {
        let minWidth = LibraryMediaCardGridLayout.containerWidth(
            windowWidth: 600,
            surface: .commandPanel,
            isWorkbenchDockedSidebarVisible: false
        )
        #expect(minWidth == 512)
        #expect(LibraryMediaCardGridLayout.gridColumnCount(
            containerWidth: minWidth,
            maxColumns: WorkbenchControlMetrics.redesignLibraryRecentGridMaxColumnsWithoutSidebar
        ) == 2)
        #expect(LibraryMediaCardGridLayout.estimatedViewportHeight(
            windowHeight: 560,
            surface: .commandPanel
        ) == 316)

        for windowSize in [CGSize(width: 768, height: 858), CGSize(width: 1200, height: 900)] {
            let wideWidth = LibraryMediaCardGridLayout.containerWidth(
                windowWidth: windowSize.width,
                surface: .commandPanel,
                isWorkbenchDockedSidebarVisible: false
            )
            #expect(wideWidth == 680)
            #expect(LibraryMediaCardGridLayout.gridColumnCount(
                containerWidth: wideWidth,
                maxColumns: WorkbenchControlMetrics.redesignLibraryRecentGridMaxColumnsWithoutSidebar
            ) == 3)
            #expect(LibraryMediaCardGridLayout.estimatedViewportHeight(
                windowHeight: windowSize.height,
                surface: .commandPanel
            ) == 614)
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
