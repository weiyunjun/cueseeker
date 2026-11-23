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

struct WorkbenchWorkspaceView: View {
    @EnvironmentObject private var appState: AppCoordinator
    @EnvironmentObject private var routeState: WorkbenchRouteState
    @ObservedObject var playbackRouteVisibility: PlaybackRouteVisibilityStore
    var workbenchLeadingInset: CGFloat = 0
    var workbenchTopInset: CGFloat = 0
    @Environment(\.colorScheme) private var colorScheme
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
        GeometryReader { geometry in
                let showsPlaybackRoute = playbackRouteVisibility.isPlaybackPageVisible
                let workbenchWidth = max(0, geometry.size.width - workbenchLeadingInset)
                let workbenchHeight = max(0, geometry.size.height - workbenchTopInset)

                ZStack(alignment: .topLeading) {
                    mainContent
                        .environment(\.workbenchAccessibilityScope, showsPlaybackRoute ? nil : .workbench)
                        .environment(\.workbenchAccessibilitySection, 2)
                        .frame(width: workbenchWidth, height: workbenchHeight)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .clipped()
                        .padding(.leading, workbenchLeadingInset)
                        .padding(.top, workbenchTopInset)
                        .allowsHitTesting(!showsPlaybackRoute)
                        .accessibilityHidden(showsPlaybackRoute)

                    if showsPlaybackRoute {
                        PlaybackPageView(
                            playbackSurface: AnyView(playbackSurface),
                            appState: appState,
                            onClose: {
                                appState.workbenchLayout.clearSearchFocus()
                                appState.stopPlayback()
                            }
                        )
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .zIndex(10)
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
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
                }
                .onChange(of: showsPlaybackRoute) { isOpen in
                    PointerHoverScrollState.shared.setWorkbenchTransitionTrackingActive(!isOpen)
                    appState.interfaceLayers.setOpen(.playbackPage, isOpen)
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
    private var mainContent: some View {
        if let surface = activeSurface {
            switch surface {
            case .excerptOverview, .excerptList:
                workbenchExcerptSurface(selectedListID: surface.excerptListID)
            case .recent(let section):
                WorkbenchRecentView(presentedSection: section)
            case .libraryRoot, .libraryFolder:
                WorkbenchLibraryView(presentedFolderPath: surface.libraryFolderPath)
            case .file:
                WorkbenchFileView(tasks: appState.tasks)
            case .search:
                workbenchSearchSurface
            }
        } else {
            WorkbenchRedesignColors.bgSurface
                .ignoresSafeArea()
        }
    }

    private var playbackSurface: some View {
        PlaybackView(
            player: appState.playbackPlayer,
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
                    searchStore: appState.search,
                    isTableResponseActive: !playbackRouteVisibility.isPlaybackPageVisible
                )
            } else {
                ExcerptListOverviewView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

}

private struct WorkbenchExcerptListSurfaceView: View {
    @EnvironmentObject private var localization: AppLocalizationStore
    @EnvironmentObject private var routeState: WorkbenchRouteState
    // Observed so a Excerpt detail turns into the unknown page when its list
    // leaves the overview.
    @EnvironmentObject private var excerptStore: ExcerptStore
    let listID: Int64
    let searchStore: SearchStore
    let isTableResponseActive: Bool

    var body: some View {
        if routeState.isRouteUnknown(
            .excerptList(id: listID),
            hasLoadedExcerptOverview: excerptStore.hasLoadedListOverview,
            excerptLists: excerptStore.listOverview.lists
        ) {
            WorkbenchEmptyHint(
                icon: .excerptQuestion,
                message: L("excerpt.list.not_found")
            )
            .workbenchPageInlinePadding()
        } else {
            WorkbenchExcerptTableView(
                searchStore: searchStore,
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
        case .search, .file, .excerptList:
            return true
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
            if workbenchLayout.route.isRouteUnknown(
                .libraryFolder(folderPath: folderPath),
                indexing: indexing,
                library: library,
                excerpt: excerpt
            ) {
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
        case .search, .file, .excerptList:
            return (DebugInteractionLatencyProbe.now(), .zero)
        case .recent(let section):
            refreshExcerptOnReappearanceIfNeeded()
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
                excerpt.loadListOverviewIfNeeded()
                if !excerpt.hasLoadedListOverview {
                    await excerpt.listOverviewTask?.value
                }
                let dataReadyAt = DebugInteractionLatencyProbe.now()
                guard !Task.isCancelled else { return (dataReadyAt, .zero) }
                let stats = await LibraryCoverImagePipeline.shared.prewarm(
                    keys: firstScreenRecentExcerptCoverKeys()
                )
                return (dataReadyAt, stats)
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
            guard !workbenchLayout.route.isRouteUnknown(
                .libraryFolder(folderPath: folderPath),
                indexing: indexing,
                library: library,
                excerpt: excerpt
            ),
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
            refreshExcerptOnReappearanceIfNeeded()
            excerpt.loadListOverviewIfNeeded()
            if !excerpt.hasLoadedListOverview {
                await excerpt.listOverviewTask?.value
            }
            let dataReadyAt = DebugInteractionLatencyProbe.now()
            guard !Task.isCancelled else { return (dataReadyAt, .zero) }
            let stats = await LibraryCoverImagePipeline.shared.prewarm(
                keys: firstScreenExcerptOverviewCoverKeys()
            )
            return (dataReadyAt, stats)
        }
    }

    func cachedFirstScreenCoverStats(
        for surface: WorkbenchPresentedSurface
    ) -> LibraryCoverPrewarmStats {
        let keys: [LibraryCoverImageKey]
        switch surface {
        case .search, .file, .excerptList:
            return .zero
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
        let orderedItems = RecentTimeSection.group(
            excerpt.recentListSummaries,
            timestamp: \.list.recentPlayedAt
        ).flatMap(\.items)
        return LibraryCoverImagePipeline.boundedUniqueKeys(
            from: orderedItems.compactMap { summary in
                guard let path = summary.list.coverPath, !path.isEmpty else {
                    return nil
                }
                return LibraryCoverImageKey(path: path, revision: path)
            }
        )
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
        keys.append(
            contentsOf: detail.videos.compactMap {
                LibraryCoverImageKey.current(
                    path: $0.coverPath,
                    revision: $0.coverRevision
                )
            }
        )
        return LibraryCoverImagePipeline.boundedUniqueKeys(from: keys)
    }

    private func firstScreenExcerptOverviewCoverKeys() -> [LibraryCoverImageKey] {
        LibraryCoverImagePipeline.boundedUniqueKeys(
            from: excerpt.displayedListSummaries.compactMap { summary in
                guard let path = summary.list.coverPath, !path.isEmpty else {
                    return nil
                }
                return LibraryCoverImageKey(path: path, revision: path)
            }
        )
    }
}
