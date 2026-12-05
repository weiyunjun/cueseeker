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
    func isWorkbenchSurfaceReadyForPresentation(
        _ surface: WorkbenchPresentedSurface
    ) -> Bool {
        switch surface {
        case .search, .file:
            return true
        case .excerptList(let listID):
            guard !excerpt.needsReloadAfterIndexedContentMutation else { return false }
            if isUnheldMissingExcerptList(listID) { return true }
            guard excerpt.hasLoadedListOverview else { return false }
            return LibraryCoverImagePipeline.areCoversReady(for: firstScreenExcerptListCoverKeys(listID: listID))
        case .recent(let section):
            guard !library.recentNeedsReloadAfterIndexedMutation else {
                return false
            }
            switch section {
            case .videos:
                if indexing.selectedFolders.isEmpty {
                    return library.testRecentWatchingStatus == .idle
                        && library.testRecentWatchingItems.isEmpty
                }
                guard library.testRecentWatchingStatus.isResolved else {
                    return false
                }
                return LibraryCoverImagePipeline.areCoversReady(for: firstScreenRecentVideoCoverKeys())
            case .excerpts:
                guard excerpt.hasLoadedListOverview,
                      !excerpt.needsReloadAfterIndexedContentMutation
                else {
                    return false
                }
                return LibraryCoverImagePipeline.areCoversReady(for: firstScreenRecentExcerptCoverKeys())
            }
        case .libraryRoot:
            guard !library.libraryNeedsReloadAfterIndexedMutation else {
                return false
            }
            if indexing.selectedFolders.isEmpty {
                return library.completeLibraryStatus == .idle
                    && library.completeLibraryFolderSummaries.isEmpty
            }
            guard library.completeLibraryStatus.isResolved else {
                return false
            }
            return LibraryCoverImagePipeline.areCoversReady(for: firstScreenLibraryRootCoverKeys())
        case .libraryFolder(let folderPath):
            guard !library.libraryNeedsReloadAfterIndexedMutation else {
                return false
            }
            if !workbenchLayout.route.isHeld(.libraryFolder(folderPath: folderPath)),
               library.isLibraryFolderMissing(folderPath, selectedFolders: indexing.selectedFolders) {
                return true
            }
            guard library.completeLibraryStatus.isResolved else {
                return false
            }
            guard let folder = library.completeLibraryFolderSummaries.first(where: {
                $0.folderPath == folderPath
            }) else {
                return library.completeLibraryStatus.isFailed
            }
            let detailStatus = library.completeLibraryFolderDetailStatusesByPath[folderPath] ?? .idle
            if detailStatus.isFailed {
                return true
            }
            guard let detail = library.completeLibraryFolderDetailsByPath[folderPath],
                  detail.folderPath == folderPath
            else {
                return false
            }
            return LibraryCoverImagePipeline.areCoversReady(
                for: firstScreenLibraryFolderCoverKeys(folder: folder, detail: detail)
            )
        case .excerptOverview:
            guard excerpt.hasLoadedListOverview,
                  !excerpt.needsReloadAfterIndexedContentMutation
            else {
                return false
            }
            return LibraryCoverImagePipeline.areCoversReady(for: firstScreenExcerptOverviewCoverKeys())
        }
    }

    @discardableResult
    func prepareWorkbenchSurfaceForPresentation(
        _ surface: WorkbenchPresentedSurface
    ) async -> (dataReadyAt: UInt64, coverStats: LibraryCoverPrewarmStats) {
        switch surface {
        case .search, .file:
            return (DebugInteractionLatencyProbe.now(), .zero)
        case .excerptList(let listID):
            return await prepareExcerptAndPrewarm { isUnheldMissingExcerptList(listID) ? [] : firstScreenExcerptListCoverKeys(listID: listID) }
        case .recent(let section):
            excerpt.refreshOnReappearanceIfNeeded()
            refreshRecentOnReappearanceIfNeeded()
            switch section {
            case .videos:
                library.hydrateTestRecentWatchingAsync()
                if !library.testRecentWatchingStatus.isResolved {
                    await library.testRecentWatchingTask?.value
                }
                let dataReadyAt = DebugInteractionLatencyProbe.now()
                guard !Task.isCancelled else { return (dataReadyAt, .zero) }
                let stats = await LibraryCoverImagePipeline.shared.prewarm(
                    keys: firstScreenRecentVideoCoverKeys()
                )
                return (dataReadyAt, stats)
            case .excerpts:
                return await prepareExcerptAndPrewarm { firstScreenRecentExcerptCoverKeys() }
            }
        case .libraryRoot:
            library.refreshLibraryOnReappearanceIfNeeded()
            library.hydrateCompleteLibraryAsync()
            library.hydrateTestRecentWatchingAsync()
            if !library.completeLibraryStatus.isResolved {
                await library.completeLibraryTask?.value
            }
            let dataReadyAt = DebugInteractionLatencyProbe.now()
            guard !Task.isCancelled else { return (dataReadyAt, .zero) }
            let stats = await LibraryCoverImagePipeline.shared.prewarm(
                keys: firstScreenLibraryRootCoverKeys()
            )
            return (dataReadyAt, stats)
        case .libraryFolder(let folderPath):
            library.refreshLibraryOnReappearanceIfNeeded()
            library.hydrateCompleteLibraryAsync()
            library.hydrateTestRecentWatchingAsync()
            if !library.completeLibraryStatus.isResolved {
                await library.completeLibraryTask?.value
            }
            guard !Task.isCancelled else {
                return (DebugInteractionLatencyProbe.now(), .zero)
            }
            guard workbenchLayout.route.isHeld(.libraryFolder(folderPath: folderPath))
                    || !library.isLibraryFolderMissing(folderPath, selectedFolders: indexing.selectedFolders),
                  library.completeLibraryFolderSummaries.contains(where: {
                      $0.folderPath == folderPath
                  })
            else {
                return (DebugInteractionLatencyProbe.now(), .zero)
            }
            library.hydrateCompleteLibraryFolderDetailAsync(folderPath: folderPath)
            if library.completeLibraryFolderDetailsByPath[folderPath] == nil {
                await library.completeLibraryFolderDetailTasks[folderPath]?.value
            }
            let dataReadyAt = DebugInteractionLatencyProbe.now()
            guard !Task.isCancelled else { return (dataReadyAt, .zero) }
            guard let folder = library.completeLibraryFolderSummaries.first(where: {
                $0.folderPath == folderPath
            }),
                  let detail = library.completeLibraryFolderDetailsByPath[folderPath]
            else {
                return (dataReadyAt, .zero)
            }
            let stats = await LibraryCoverImagePipeline.shared.prewarm(
                keys: firstScreenLibraryFolderCoverKeys(folder: folder, detail: detail)
            )
            return (dataReadyAt, stats)
        case .excerptOverview:
            return await prepareExcerptAndPrewarm { firstScreenExcerptOverviewCoverKeys() }
        }
    }

    private func prepareExcerptAndPrewarm(keys: () -> [LibraryCoverImageKey]) async -> (UInt64, LibraryCoverPrewarmStats) {
        excerpt.refreshOnReappearanceIfNeeded()
        excerpt.loadListOverviewIfNeeded()
        if !excerpt.hasLoadedListOverview { await excerpt.listOverviewTask?.value }
        let dataReadyAt = DebugInteractionLatencyProbe.now()
        guard !Task.isCancelled else { return (dataReadyAt, .zero) }
        let resolvedKeys = keys()
        guard !resolvedKeys.isEmpty else { return (dataReadyAt, .zero) }
        return (dataReadyAt, await LibraryCoverImagePipeline.shared.prewarm(keys: resolvedKeys))
    }

    func cachedFirstScreenCoverStats(
        for surface: WorkbenchPresentedSurface
    ) -> LibraryCoverPrewarmStats {
        let keys: [LibraryCoverImageKey]
        switch surface {
        case .search, .file:
            return .zero
        case .excerptList(let listID):
            guard !isUnheldMissingExcerptList(listID) else { return .zero }
            keys = firstScreenExcerptListCoverKeys(listID: listID)
        case .recent(.videos):
            keys = firstScreenRecentVideoCoverKeys()
        case .recent(.excerpts):
            keys = firstScreenRecentExcerptCoverKeys()
        case .libraryRoot:
            keys = firstScreenLibraryRootCoverKeys()
        case .libraryFolder(let folderPath):
            guard let folder = library.completeLibraryFolderSummaries.first(where: {
                $0.folderPath == folderPath
            }),
                  let detail = library.completeLibraryFolderDetailsByPath[folderPath]
            else {
                return .zero
            }
            keys = firstScreenLibraryFolderCoverKeys(folder: folder, detail: detail)
        case .excerptOverview:
            keys = firstScreenExcerptOverviewCoverKeys()
        }
        return LibraryCoverImagePipeline.cachedPrewarmStats(for: keys)
    }

    private func firstScreenRecentVideoCoverKeys() -> [LibraryCoverImageKey] {
        let orderedItems = RecentTimeSection.group(
            library.testRecentWatchingItems,
            timestamp: \.updatedAt
        ).flatMap(\.items)
        return LibraryCoverImagePipeline.boundedUniqueKeys(
            from: orderedItems.compactMap {
                LibraryCoverImageKey.current(
                    path: $0.coverPath,
                    revision: $0.coverRevision
                )
            }
        )
    }

    private func firstScreenRecentExcerptCoverKeys() -> [LibraryCoverImageKey] {
        let orderedItems = RecentTimeSection.group(excerpt.recentListSummaries, timestamp: \.list.recentPlayedAt).flatMap(\.items)
        return LibraryCoverImagePipeline.boundedUniqueKeys(from: orderedItems.compactMap { excerptCoverKey(path: $0.list.coverPath) })
    }

    private func firstScreenLibraryRootCoverKeys() -> [LibraryCoverImageKey] {
        LibraryCoverImagePipeline.boundedUniqueKeys(
            from: library.displayedCompleteLibraryFolderSummaries.compactMap {
                LibraryCoverImageKey.current(
                    path: $0.coverPath,
                    revision: $0.coverRevision
                )
            }
        )
    }

    static func libraryFolderPrewarmVideoIndices(
        videoCount: Int,
        targetIndex: Int?,
        columnCount: Int,
        limit: Int = LibraryCoverImagePipeline.firstScreenPrewarmLimit
    ) -> [Int] {
        guard videoCount > 0, limit > 0 else {
            return []
        }
        let cappedLimit = min(videoCount, limit)
        guard let targetIndex, (0..<videoCount).contains(targetIndex) else {
            return Array(0..<cappedLimit)
        }
        let cols = max(1, columnCount)
        let targetRowStart = (targetIndex / cols) * cols
        let maxStart = max(0, videoCount - cappedLimit)
        let start = min(targetRowStart, (maxStart / cols) * cols)
        let end = min(videoCount, start + cappedLimit)
        return Array(start..<end)
    }

    private func firstScreenLibraryFolderCoverKeys(
        folder: CompleteLibraryFolderSummaryPresentation,
        detail: CompleteLibraryFolderDetailPresentation
    ) -> [LibraryCoverImageKey] {
        var keys: [LibraryCoverImageKey] = []
        if let folderKey = LibraryCoverImageKey.current(
            path: folder.coverPath,
            revision: folder.coverRevision
        ) {
            keys.append(folderKey)
        }
        let targetIndex: Int? = {
            guard let pending = library.pendingLibraryEpisodeScrollTarget,
                  pending.matches(folderPath: detail.folderPath)
            else {
                return nil
            }
            return detail.videos.firstIndex {
                URL.fromMediaPath($0.videoPath).mediaPath == pending.videoPath
            }
        }()
        let isDockedSidebarVisible = !workbenchLayout.isCompactWindow && workbenchLayout.isSidebarVisible
        let containerWidth = LibraryMediaCardGridLayout.containerWidth(
            windowWidth: interfaceLayers.window?.frame.width ?? AppShellLayout.defaultWindowWidth,
            surface: .workbench,
            isWorkbenchDockedSidebarVisible: isDockedSidebarVisible
        )
        let maxColumns = isDockedSidebarVisible
            ? WorkbenchControlMetrics.redesignLibraryRecentGridMaxColumnsWithSidebar
            : WorkbenchControlMetrics.redesignLibraryRecentGridMaxColumnsWithoutSidebar
        let columnCount = LibraryMediaCardGridLayout.gridColumnCount(
            containerWidth: containerWidth,
            maxColumns: maxColumns
        )
        let videoIndices = Self.libraryFolderPrewarmVideoIndices(
            videoCount: detail.videos.count,
            targetIndex: targetIndex,
            columnCount: columnCount,
            limit: max(0, LibraryCoverImagePipeline.firstScreenPrewarmLimit - keys.count)
        )
        keys.append(
            contentsOf: videoIndices.compactMap { index in
                let video = detail.videos[index]
                return LibraryCoverImageKey.current(
                    path: video.coverPath,
                    revision: video.coverRevision
                )
            }
        )
        return LibraryCoverImagePipeline.boundedUniqueKeys(from: keys)
    }

    private func firstScreenExcerptOverviewCoverKeys() -> [LibraryCoverImageKey] {
        LibraryCoverImagePipeline.boundedUniqueKeys(from: excerpt.displayedListSummaries.compactMap { excerptCoverKey(path: $0.list.coverPath) })
    }

    private func isUnheldMissingExcerptList(_ listID: Int64) -> Bool {
        !workbenchLayout.route.isHeld(.excerptList(id: listID)) && excerpt.isExcerptListMissing(listID)
    }

    private func firstScreenExcerptListCoverKeys(listID: Int64) -> [LibraryCoverImageKey] {
        excerptCoverKey(path: excerpt.listOverview.lists.first(where: { $0.id == listID })?.list.coverPath).map { [$0] } ?? []
    }

    private func excerptCoverKey(path: String?) -> LibraryCoverImageKey? {
        guard let path, !path.isEmpty else { return nil }
        return LibraryCoverImageKey(path: path, revision: path)
    }
}
