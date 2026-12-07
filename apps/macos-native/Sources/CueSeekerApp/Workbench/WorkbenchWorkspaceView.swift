import AppKit
import Foundation
import SwiftUI
import CueSeekerCore

enum WorkbenchPresentedSurface: Equatable {
    case search
    case recent(WorkbenchRecentSection)
    case libraryRoot
    case libraryFolder(folderPath: String)
    case file
    case excerptOverview
    case excerptList(id: Int64)

    @MainActor
    static func current(from routeState: WorkbenchRouteState) -> WorkbenchPresentedSurface {
        switch routeState.panelMode {
        case .search:
            return .search
        case .recentWatching:
            return .recent(routeState.selectedRecentSection)
        case .testLibrary:
            if let folderPath = routeState.selectedLibraryFolderPath {
                return .libraryFolder(folderPath: folderPath)
            }
            return .libraryRoot
        case .file:
            return .file
        case .excerpt:
            if let listID = routeState.selectedExcerptListID {
                return .excerptList(id: listID)
            }
            return .excerptOverview
        }
    }

    var recentSection: WorkbenchRecentSection {
        if case .recent(let section) = self {
            return section
        }
        return .videos
    }

    var libraryFolderPath: String? {
        if case .libraryFolder(let folderPath) = self {
            return folderPath
        }
        return nil
    }

    var excerptListID: Int64? {
        if case .excerptList(let id) = self {
            return id
        }
        return nil
    }

    var diagnosticLabel: String {
        switch self {
        case .search:
            return "search"
        case .recent(.videos):
            return "recent_videos"
        case .recent(.excerpts):
            return "recent_excerpts"
        case .libraryRoot:
            return "library_overview"
        case .libraryFolder:
            return "library_directory"
        case .file:
            return "file"
        case .excerptOverview:
            return "excerpt_overview"
        case .excerptList:
            return "excerpt_detail"
        }
    }
}

private struct WorkbenchSurfacePreparationTrigger: Equatable {
    let surface: WorkbenchPresentedSurface
    let transitionRevision: UInt64
}

private struct WorkbenchCoveredFreezeLayout: Layout {
    let isFrozen: Bool

    struct Cache {
        var frozenSize: CGSize?
    }

    func makeCache(subviews: Subviews) -> Cache {
        Cache()
    }

    private static func sanitized(_ dimension: CGFloat?) -> CGFloat {
        guard let dimension, dimension.isFinite else { return 0 }
        return max(0, dimension)
    }

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout Cache
    ) -> CGSize {
        CGSize(
            width: Self.sanitized(proposal.width),
            height: Self.sanitized(proposal.height)
        )
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout Cache
    ) {
        guard let subview = subviews.first else { return }
        let liveSize = CGSize(
            width: Self.sanitized(bounds.width),
            height: Self.sanitized(bounds.height)
        )
        let targetSize: CGSize
        if isFrozen, let cached = cache.frozenSize {
            targetSize = cached
        } else {
            targetSize = liveSize
            if liveSize.width > 0, liveSize.height > 0 {
                cache.frozenSize = liveSize
            }
        }
        subview.place(
            at: bounds.origin,
            anchor: .topLeading,
            proposal: ProposedViewSize(targetSize)
        )
    }
}

struct WorkbenchWorkspaceView: View {
    @EnvironmentObject private var appState: AppCoordinator
    @EnvironmentObject private var routeState: WorkbenchRouteState
    @ObservedObject var playbackRouteVisibility: PlaybackRouteVisibilityStore
    var workbenchTopInset: CGFloat = 0
    @State private var transitionTracker = SurfacePresentationTransitionTracker<WorkbenchPresentedSurface>()
    @State private var asyncPreparedRevision: UInt64 = 0

    private var targetSurface: WorkbenchPresentedSurface {
        WorkbenchPresentedSurface.current(from: routeState)
    }

    private var surfacePreparationTrigger: WorkbenchSurfacePreparationTrigger {
        WorkbenchSurfacePreparationTrigger(
            surface: targetSurface,
            transitionRevision: routeState.transitionRevision
        )
    }

    private var activeSurface: WorkbenchPresentedSurface? {
        _ = asyncPreparedRevision
        return transitionTracker.resolvedDestination(
            for: targetSurface,
            isReady: appState.isWorkbenchSurfaceReadyForPresentation
        )
    }

    var body: some View {
        let showsPlaybackRoute = playbackRouteVisibility.isPlaybackPageVisible

        ZStack(alignment: .topLeading) {
            WorkbenchCoveredFreezeLayout(isFrozen: showsPlaybackRoute) {
                mainContent(freezesGridTransition: showsPlaybackRoute)
                    .environment(\.isLibraryCoverDecodeActive, !showsPlaybackRoute)
                    .environment(\.workbenchAccessibilityScope, showsPlaybackRoute ? nil : .workbench)
                    .environment(\.workbenchAccessibilitySection, 2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .padding(.top, workbenchTopInset)
            }
            .allowsHitTesting(!showsPlaybackRoute)
            .accessibilityHidden(showsPlaybackRoute)

            if showsPlaybackRoute {
                PlaybackLayoutEnvironmentHost(layoutState: appState.workbenchLayout) {
                    PlaybackPageView(
                        playbackSurface: AnyView(playbackSurface),
                        appState: appState,
                        onClose: {
                            appState.workbenchLayout.clearSearchFocus()
                            appState.stopPlayback()
                        }
                    )
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .zIndex(10)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
        // This is where the playback page is routed over the whole
        // workbench, so this is where that layer is registered.
        .onAppear {
            PointerHoverScrollState.shared.setWorkbenchTransitionTrackingActive(
                !showsPlaybackRoute
            )
            scheduleSurfacePreparationIfNeeded(for: surfacePreparationTrigger)
            appState.interfaceLayers.setOpen(
                .playbackPage,
                showsPlaybackRoute
            )
        }
        .onChange(of: surfacePreparationTrigger) { newTrigger in
            scheduleSurfacePreparationIfNeeded(for: newTrigger)
        }
        .onChange(of: asyncPreparedRevision) { _ in
            guard activeSurface == targetSurface else {
                return
            }
            let revision = routeState.transitionRevision
            DispatchQueue.main.async {
                PointerHoverScrollState.shared.completeWorkbenchTransitionSuppression(
                    through: revision
                )
            }
        }
        .onDisappear {
            PointerHoverScrollState.shared.setWorkbenchTransitionTrackingActive(false)
            transitionTracker.cancelPreparation()
            #if DEBUG
            DebugGridScrollDiagnostics.cancelWorkbenchNavigationTracking()
            #endif
        }
        .onChange(of: showsPlaybackRoute) { isOpen in
            PointerHoverScrollState.shared.setWorkbenchTransitionTrackingActive(!isOpen)
            appState.interfaceLayers.setOpen(.playbackPage, isOpen)
            if isOpen {
                LibraryCoverImagePipeline.shared.cancelPrewarm(domain: "workbench")
            } else {
                LibraryCoverDecodeEpoch.next()
            }
        }
    }

    private func scheduleSurfacePreparationIfNeeded(
        for trigger: WorkbenchSurfacePreparationTrigger
    ) {
        let surface = trigger.surface
        let transitionRevision = trigger.transitionRevision
        transitionTracker.schedulePreparationIfNeeded(
            for: surface,
            domain: "workbench",
            readyTrigger: "surface_ready",
            asyncTrigger: "async_prepare",
            diagnosticLabel: { $0?.diagnosticLabel ?? "none" },
            isReady: appState.isWorkbenchSurfaceReadyForPresentation,
            cachedCoverStats: appState.cachedFirstScreenCoverStats,
            preservesInFlightPrewarm: appState.hasInitialLaunchPreparation,
            consumePreparedMetrics: appState.consumeCompletedInitialLaunchPreparation,
            prepare: appState.prepareWorkbenchSurfaceForPresentation,
            onImmediateReady: {
                DispatchQueue.main.async {
                    PointerHoverScrollState.shared.completeWorkbenchTransitionSuppression(
                        through: transitionRevision
                    )
                }
            },
            onPrepared: {
                asyncPreparedRevision &+= 1
            },
            onPresentationCommitted: { coverStats in
                appState.notifyInitialFirstScreenCommitted(coverStats: coverStats)
            }
        )
    }

    @ViewBuilder
    private func mainContent(freezesGridTransition: Bool) -> some View {
        if let surface = activeSurface {
            Group {
                switch surface {
                case .excerptOverview:
                    WorkbenchMediaGridLayoutEnvironmentHost(
                        layoutState: appState.workbenchLayout,
                        freezesTransition: freezesGridTransition
                    ) {
                        workbenchExcerptSurface(selectedListID: nil)
                    }
                case .excerptList(let listID):
                    workbenchExcerptSurface(selectedListID: listID)
                case .recent(let section):
                    WorkbenchMediaGridLayoutEnvironmentHost(
                        layoutState: appState.workbenchLayout,
                        freezesTransition: freezesGridTransition
                    ) {
                        WorkbenchRecentView(presentedSection: section)
                    }
                case .libraryRoot, .libraryFolder:
                    WorkbenchMediaGridLayoutEnvironmentHost(
                        layoutState: appState.workbenchLayout,
                        freezesTransition: freezesGridTransition
                    ) {
                        WorkbenchLibraryView(presentedFolderPath: surface.libraryFolderPath)
                    }
                case .file:
                    WorkbenchFileView(tasks: appState.tasks)
                case .search:
                    workbenchSearchSurface
                }
            }
            #if DEBUG
            .environment(\.workbenchDiagnosticSurfaceLabel, surface.diagnosticLabel)
            #endif
        } else {
            WorkbenchRedesignColors.bgSurface
                .ignoresSafeArea()
        }
    }

    private var playbackSurface: some View {
        PlaybackView(
            player: appState.playback.playbackPlayer,
            viewModel: playbackRouteVisibility.playbackViewModel
        )
    }

    private var workbenchSearchSurface: some View {
        ZStack {
            Color(nsColor: .textBackgroundColor)
                .ignoresSafeArea()

            WorkbenchSearchView(
                rowStore: appState.search.tableRowStore,
                isTableResponseActive: !playbackRouteVisibility.isPlaybackPageVisible
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func workbenchExcerptSurface(selectedListID: Int64?) -> some View {
        ZStack {
            Color(nsColor: .textBackgroundColor)
                .ignoresSafeArea()

            if let listID = selectedListID {
                WorkbenchExcerptListSurfaceView(
                    listID: listID,
                    isTableResponseActive: !playbackRouteVisibility.isPlaybackPageVisible
                )
            } else {
                ExcerptListOverviewView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

}

private struct WorkbenchMediaGridLayoutEnvironmentHost<Content: View>: View {
    @ObservedObject var layoutState: WorkbenchLayoutState
    let freezesTransition: Bool
    let content: Content

    init(
        layoutState: WorkbenchLayoutState,
        freezesTransition: Bool,
        @ViewBuilder content: () -> Content
    ) {
        self.layoutState = layoutState
        self.freezesTransition = freezesTransition
        self.content = content()
    }

    var body: some View {
        content
            .environment(
                \.isWorkbenchSidebarVisible,
                !layoutState.isCompactWindow && layoutState.isSidebarVisible
            )
            .environment(
                \.workbenchDiscreteSizeTransition,
                freezesTransition ? nil : layoutState.discreteSizeTransition
            )
    }
}

private struct PlaybackLayoutEnvironmentHost<Content: View>: View {
    @ObservedObject var layoutState: WorkbenchLayoutState
    let content: Content

    init(
        layoutState: WorkbenchLayoutState,
        @ViewBuilder content: () -> Content
    ) {
        self.layoutState = layoutState
        self.content = content()
    }

    var body: some View {
        content
            .environment(\.isAppFullscreen, layoutState.isAppFullscreen)
            .environment(\.workbenchDiscreteSizeTransition, layoutState.discreteSizeTransition)
    }
}

private struct WorkbenchExcerptListSurfaceView: View {
    @EnvironmentObject private var localization: AppLocalizationStore
    @EnvironmentObject private var routeState: WorkbenchRouteState
    // Observed so a Excerpt detail turns into the unknown page when its list
    // leaves the overview.
    @EnvironmentObject private var excerptStore: ExcerptStore
    let listID: Int64
    let isTableResponseActive: Bool

    var body: some View {
        if !routeState.isHeld(.excerptList(id: listID)),
           excerptStore.isExcerptListMissing(listID) {
            WorkbenchEmptyHint(
                icon: .excerptQuestion,
                message: L("excerpt.list.not_found")
            )
            .workbenchPageInlinePadding()
        } else {
            WorkbenchExcerptTableView(
                isTableResponseActive: isTableResponseActive
            )
        }
    }
}

@MainActor
extension AppCoordinator {
    var resolvedMainWindowSize: CGSize {
        let candidate = interfaceLayers.window?.contentView?.bounds.size
            ?? interfaceLayers.window?.frame.size
            ?? initialLaunchWindowSize
        if let candidate,
           candidate.width.isFinite, candidate.width > 0,
           candidate.height.isFinite, candidate.height > 0 {
            return candidate
        }
        return LibraryMediaCardGridLayout.defaultPrewarmWindowSize
    }

    func beginInitialLaunchPreparation(windowSize: CGSize, launchStartedAt: UInt64? = nil) {
        guard startupError == nil else { return }
        initialLaunchWindowSize = windowSize
        _ = workbenchLayout.syncCompactWindow(width: windowSize.width, collapsesSidebar: true)
        let surface = WorkbenchPresentedSurface.current(from: workbenchLayout.route)
        let startedAt = launchStartedAt ?? DebugInteractionLatencyProbe.processLaunchStartedAt ?? DebugInteractionLatencyProbe.now()
        DebugInteractionLatencyProbe.beginNavigation(domain: "workbench", from: "launch", to: surface.diagnosticLabel, trigger: "app_launch", startedAt: startedAt)
        DebugInteractionLatencyProbe.markNavigationSyncPrepFinished(domain: "workbench", to: surface.diagnosticLabel)
        guard !isWorkbenchSurfaceReadyForPresentation(surface) else { return }
        if case .inFlight(_, let previous) = initialLaunchPreparation { previous.cancel() }
        let task = Task<(dataReadyAt: UInt64, coverStats: LibraryCoverPrewarmStats)?, Never> { @MainActor [weak self] in
            guard let self else { return nil }
            let metrics = await self.executeWorkbenchSurfacePreparation(surface)
            guard !Task.isCancelled, case .inFlight(surface, _) = self.initialLaunchPreparation else { return nil }
            self.initialLaunchPreparation = .completed(surface, dataReadyAt: metrics.dataReadyAt, coverStats: metrics.coverStats)
            return metrics
        }
        initialLaunchPreparation = .inFlight(surface, task)
    }

    func cancelInitialLaunchPreparation() {
        guard let previous = initialLaunchPreparation else { return }
        initialLaunchPreparation = nil
        if case .inFlight(_, let task) = previous { task.cancel() }
        LibraryCoverImagePipeline.shared.cancelPrewarm(domain: "workbench")
        library.cancelDatabaseReadTasksBeforeIndexing()
        if !excerpt.hasLoadedListOverview { excerpt.listOverviewTask?.cancel(); excerpt.listOverviewTask = nil }
        DebugInteractionLatencyProbe.cancelPendingNavigation(domain: "workbench")
    }

    func hasInitialLaunchPreparation(for surface: WorkbenchPresentedSurface) -> Bool {
        switch initialLaunchPreparation {
        case .inFlight(surface, _), .completed(surface, _, _): return true
        default: return false
        }
    }

    func consumeCompletedInitialLaunchPreparation(
        for surface: WorkbenchPresentedSurface
    ) -> (dataReadyAt: UInt64, coverStats: LibraryCoverPrewarmStats)? {
        guard case .completed(surface, let dataReadyAt, let coverStats) = initialLaunchPreparation else { return nil }
        initialLaunchPreparation = nil
        return (dataReadyAt, coverStats)
    }

    func notifyInitialFirstScreenCommitted(coverStats: LibraryCoverPrewarmStats) {
        guard let callback = onInitialFirstScreenSettled else { return }
        onInitialFirstScreenSettled = nil
        let trigger = { DispatchQueue.main.async { MainActor.assumeIsolated { callback() } } }
        if coverStats.asyncPendingCount > 0, let batchID = coverStats.batchID {
            DispatchQueue.main.async { DebugInteractionLatencyProbe.whenNavigationCoverBatchSettles(batchID: batchID, perform: trigger) }
        } else {
            trigger()
        }
    }

    private var isWorkbenchDockedSidebarVisibleForPrewarm: Bool {
        !workbenchLayout.isCompactWindow && workbenchLayout.isSidebarVisible
    }

    private static var workbenchOverviewTopChromeHeight: CGFloat {
        WorkbenchControlMetrics.redesignWorkbenchPageTopPadding
            + WorkbenchControlMetrics.redesignHeight
            + WorkbenchControlMetrics.redesignSpacing4
    }

    func isWorkbenchSurfaceReadyForPresentation(
        _ surface: WorkbenchPresentedSurface
    ) -> Bool {
        if case .completed(surface, _, _) = initialLaunchPreparation { return true }
        switch surface {
        case .search, .file:
            return true
        case .excerptList(let listID):
            guard !excerpt.needsReloadAfterIndexedContentMutation else { return false }
            if isUnheldMissingExcerptList(listID) { return true }
            return excerpt.hasLoadedListOverview && areWorkbenchSurfaceCoversReady(surface)
        case .recent(let section):
            guard !library.recentNeedsReloadAfterIndexedMutation else { return false }
            switch section {
            case .videos:
                if indexing.selectedFolders.isEmpty {
                    return library.testRecentWatchingStatus == .idle
                        && library.testRecentWatchingItems.isEmpty
                }
                return library.testRecentWatchingStatus.isResolved
                    && areWorkbenchSurfaceCoversReady(surface)
            case .excerpts:
                return excerpt.hasLoadedListOverview
                    && !excerpt.needsReloadAfterIndexedContentMutation
                    && areWorkbenchSurfaceCoversReady(surface)
            }
        case .libraryRoot:
            guard !library.libraryNeedsReloadAfterIndexedMutation else { return false }
            if indexing.selectedFolders.isEmpty {
                return library.completeLibraryStatus == .idle
                    && library.completeLibraryFolderSummaries.isEmpty
            }
            return library.completeLibraryStatus.isResolved
                && areWorkbenchSurfaceCoversReady(surface)
        case .libraryFolder(let folderPath):
            guard !library.libraryNeedsReloadAfterIndexedMutation else { return false }
            if !workbenchLayout.route.isHeld(.libraryFolder(folderPath: folderPath)),
               library.isLibraryFolderMissing(folderPath, selectedFolders: indexing.selectedFolders) {
                return true
            }
            guard library.completeLibraryStatus.isResolved else { return false }
            guard library.completeLibraryFolderSummaries.contains(where: {
                $0.folderPath == folderPath
            }) else {
                return library.completeLibraryStatus.isFailed
            }
            if (library.completeLibraryFolderDetailStatusesByPath[folderPath] ?? .idle).isFailed {
                return true
            }
            guard let detail = library.completeLibraryFolderDetailsByPath[folderPath],
                  detail.folderPath == folderPath
            else {
                return false
            }
            return areWorkbenchSurfaceCoversReady(surface)
        case .excerptOverview:
            return excerpt.hasLoadedListOverview
                && !excerpt.needsReloadAfterIndexedContentMutation
                && areWorkbenchSurfaceCoversReady(surface)
        }
    }

    @discardableResult
    func prepareWorkbenchSurfaceForPresentation(
        _ surface: WorkbenchPresentedSurface
    ) async -> (dataReadyAt: UInt64, coverStats: LibraryCoverPrewarmStats) {
        if let completed = consumeCompletedInitialLaunchPreparation(for: surface) { return completed }
        if case .inFlight(surface, let inFlightTask) = initialLaunchPreparation {
            let result = await withTaskCancellationHandler {
                await inFlightTask.value
            } onCancel: {
                Task { @MainActor [weak self] in self?.cancelInitialLaunchPreparation() }
            }
            if let result {
                _ = consumeCompletedInitialLaunchPreparation(for: surface)
                return result
            }
            guard !Task.isCancelled else { return (DebugInteractionLatencyProbe.now(), .zero) }
        }
        return await executeWorkbenchSurfacePreparation(surface)
    }

    private func executeWorkbenchSurfacePreparation(
        _ surface: WorkbenchPresentedSurface
    ) async -> (dataReadyAt: UInt64, coverStats: LibraryCoverPrewarmStats) {
        switch surface {
        case .search, .file:
            return (DebugInteractionLatencyProbe.now(), .zero)
        case .excerptList, .excerptOverview:
            excerpt.refreshOnReappearanceIfNeeded()
            excerpt.loadListOverviewIfNeeded()
            if !excerpt.hasLoadedListOverview {
                await excerpt.listOverviewTask?.value
            }
        case .recent(let section):
            excerpt.refreshOnReappearanceIfNeeded()
            refreshRecentOnReappearanceIfNeeded()
            switch section {
            case .videos:
                library.hydrateTestRecentWatchingAsync()
                if !library.testRecentWatchingStatus.isResolved {
                    await library.testRecentWatchingTask?.value
                }
            case .excerpts:
                excerpt.loadListOverviewIfNeeded()
                if !excerpt.hasLoadedListOverview {
                    await excerpt.listOverviewTask?.value
                }
            }
        case .libraryRoot:
            library.refreshLibraryOnReappearanceIfNeeded()
            library.hydrateCompleteLibraryAsync()
            if !library.completeLibraryStatus.isResolved {
                await library.completeLibraryTask?.value
            }
        case .libraryFolder(let folderPath):
            library.refreshLibraryOnReappearanceIfNeeded()
            library.hydrateCompleteLibraryAsync()
            if !library.completeLibraryStatus.isResolved {
                await library.completeLibraryTask?.value
            }
            guard !Task.isCancelled else {
                return (DebugInteractionLatencyProbe.now(), .zero)
            }
            guard workbenchLayout.route.isHeld(.libraryFolder(folderPath: folderPath))
                    || !library.isLibraryFolderMissing(folderPath, selectedFolders: indexing.selectedFolders),
                  library.completeLibraryFolderSummaries.contains(where: { $0.folderPath == folderPath })
            else {
                return (DebugInteractionLatencyProbe.now(), .zero)
            }
            library.hydrateCompleteLibraryFolderDetailAsync(folderPath: folderPath)
            if library.completeLibraryFolderDetailsByPath[folderPath] == nil {
                await library.completeLibraryFolderDetailTasks[folderPath]?.value
            }
        }

        let dataReadyAt = DebugInteractionLatencyProbe.now()
        guard !Task.isCancelled else {
            return (dataReadyAt, .zero)
        }
        let stats = await LibraryCoverImagePipeline.shared.prewarmVisibleCovers(
            keys: firstScreenCoverKeys(for: surface),
            domain: "workbench"
        )
        return (dataReadyAt, stats)
    }

    func cachedFirstScreenCoverStats(
        _ surface: WorkbenchPresentedSurface
    ) -> LibraryCoverPrewarmStats {
        LibraryCoverImagePipeline.shared.cachedPrewarmStats(for: firstScreenCoverKeys(for: surface))
    }

    private func areWorkbenchSurfaceCoversReady(
        _ surface: WorkbenchPresentedSurface
    ) -> Bool {
        LibraryCoverImagePipeline.shared.areCoversReady(firstScreenCoverKeys(for: surface))
    }

    private func firstScreenCoverKeys(
        for surface: WorkbenchPresentedSurface
    ) -> [LibraryCoverImageKey] {
        let windowSize = resolvedMainWindowSize
        let sidebarVisible = isWorkbenchDockedSidebarVisibleForPrewarm
        switch surface {
        case .search, .file:
            return []
        case .recent(.videos):
            return LibraryMediaCardGridLayout.firstScreenVisibleCoverKeys(
                in: library.testRecentWatchingItems, timestamp: \.updatedAt,
                windowSize: windowSize, surface: .workbench,
                isWorkbenchDockedSidebarVisible: sidebarVisible,
                topChromeHeight: WorkbenchLibraryMetrics.pageTopPadding
            ) { LibraryCoverImageKey.current(path: $0.coverPath, revision: $0.coverRevision) }
        case .recent(.excerpts):
            return LibraryMediaCardGridLayout.firstScreenVisibleCoverKeys(
                in: excerpt.recentListSummaries, timestamp: \.list.recentPlayedAt,
                windowSize: windowSize, surface: .workbench,
                isWorkbenchDockedSidebarVisible: sidebarVisible,
                topChromeHeight: WorkbenchLibraryMetrics.pageTopPadding
            ) { LibraryCoverImageKey.current(path: $0.list.coverPath, revision: $0.list.coverPath) }
        case .libraryRoot:
            return LibraryMediaCardGridLayout.firstScreenVisibleCoverKeys(
                in: library.displayedCompleteLibraryFolderSummaries,
                windowSize: windowSize, surface: .workbench,
                isWorkbenchDockedSidebarVisible: sidebarVisible,
                topChromeHeight: Self.workbenchOverviewTopChromeHeight
            ) { LibraryCoverImageKey.current(path: $0.coverPath, revision: $0.coverRevision) }
        case .libraryFolder(let folderPath):
            let folder = library.completeLibraryFolderSummaries.first { $0.folderPath == folderPath }
            var keys = LibraryCoverImageKey.current(path: folder?.coverPath, revision: folder?.coverRevision).map { [$0] } ?? []
            guard let detail = library.completeLibraryFolderDetailsByPath[folderPath],
                  detail.folderPath == folderPath, !detail.videos.isEmpty else { return keys }
            let gridWidth = LibraryMediaCardGridLayout.containerWidth(
                windowWidth: windowSize.width, surface: .workbench, isWorkbenchDockedSidebarVisible: sidebarVisible
            )
            let topChromeHeight = WorkbenchControlMetrics.redesignCoverSummaryDetailTopPadding
                + CoverSummaryCardLayout.height(forCardWidth: max(0, gridWidth - WorkbenchControlMetrics.redesignLibraryMediaCardHoverPadding * 2))
                + WorkbenchControlMetrics.redesignCoverSummaryToolbarGap
            let targetIndex: Int? = library.pendingLibraryEpisodeScrollTarget.flatMap { pending in
                pending.matches(folderPath: detail.folderPath)
                    ? detail.videos.firstIndex { URL.fromMediaPath($0.videoPath).mediaPath == pending.videoPath }
                    : nil
            }
            keys.append(contentsOf: LibraryMediaCardGridLayout.firstScreenVisibleCoverKeys(
                in: detail.videos, windowSize: windowSize, surface: .workbench,
                isWorkbenchDockedSidebarVisible: sidebarVisible, topChromeHeight: topChromeHeight,
                targetIndex: targetIndex, alignsTargetToTop: true
            ) { LibraryCoverImageKey.current(path: $0.coverPath, revision: $0.coverRevision) })
            return keys
        case .excerptOverview:
            return LibraryMediaCardGridLayout.firstScreenVisibleCoverKeys(
                in: excerpt.displayedListSummaries, windowSize: windowSize, surface: .workbench,
                isWorkbenchDockedSidebarVisible: sidebarVisible, topChromeHeight: Self.workbenchOverviewTopChromeHeight
            ) { LibraryCoverImageKey.current(path: $0.list.coverPath, revision: $0.list.coverPath) }
        case .excerptList(let listID):
            let summary = excerpt.listOverview.lists.first(where: { $0.id == listID })
                ?? (excerpt.activeListID == listID ? excerpt.activeListSummary : nil)
            return LibraryCoverImageKey.current(path: summary?.list.coverPath, revision: summary?.list.coverPath).map { [$0] } ?? []
        }
    }

    private func isUnheldMissingExcerptList(_ listID: Int64) -> Bool {
        !workbenchLayout.route.isHeld(.excerptList(id: listID)) && excerpt.isExcerptListMissing(listID)
    }
}
