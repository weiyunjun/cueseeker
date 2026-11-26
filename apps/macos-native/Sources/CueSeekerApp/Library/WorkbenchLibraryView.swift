import AppKit
import CoreGraphics
import CueSeekerCore
import SwiftUI

struct WorkbenchLibraryView: View {
    // Observed so the copy below is re-read when the language changes.
    @EnvironmentObject private var localization: AppLocalizationStore
    @EnvironmentObject private var appState: AppCoordinator
    @EnvironmentObject private var indexing: IndexingStore
    @EnvironmentObject private var routeState: WorkbenchRouteState
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.workbenchDiscreteSizeTransition) private var discreteSizeTransition
    private let presentedFolderPath: String?
    private let usesPresentedFolderPath: Bool
    /// The folder list and one folder's detail are two interfaces sharing this
    /// view, so entering the detail starts with nothing lit.
    @StateObject private var highlight = CardHighlightModel(
        keepsCurrentWhenPointerLeaves: false
    )

    @State private var folderSummaryMoreMenuAnchor = MenuAnchorHandle()

    init() {
        self.presentedFolderPath = nil
        self.usesPresentedFolderPath = false
    }

    init(presentedFolderPath: String?) {
        self.presentedFolderPath = presentedFolderPath
        self.usesPresentedFolderPath = true
    }

    private var activeFolderPath: String? {
        usesPresentedFolderPath ? presentedFolderPath : routeState.selectedLibraryFolderPath
    }

    var body: some View {
        Group {
            if let folderPath = activeFolderPath {
                LibraryCardContextMenuHost(
                    interfaceID: folderPath
                ) { _, toggleAnchorMenu, activeMenuOwnerID in
                    if let selectedFolder,
                       let folderDetail,
                       folderDetail.folderPath == selectedFolder.folderPath,
                       !folderDetail.videos.isEmpty,
                       (routeState.isHeld(.libraryFolder(folderPath: folderPath))
                        || !library.isLibraryFolderMissing(folderPath, selectedFolders: indexing.selectedFolders))
                    {
                        WorkbenchScrollView {
                            folderDetailStack(
                                folder: selectedFolder,
                                detail: folderDetail,
                                episodesEmptyMinHeight: 0,
                                toggleAnchorMenu: toggleAnchorMenu,
                                activeMenuOwnerID: activeMenuOwnerID
                            )
                            .padding(
                                .top,
                                WorkbenchControlMetrics.redesignCoverSummaryDetailTopPadding
                            )
                            .padding(
                                .bottom,
                                WorkbenchLibraryMetrics.pageBottomPadding
                            )
                            .frame(
                                minWidth: AppShellLayout.pageContentMinimumWidth,
                                maxWidth: .infinity,
                                alignment: .topLeading
                            )
                        }
                    } else {
                        GeometryReader { geometry in
                            WorkbenchScrollView {
                                folderPageContent(
                                    folderPath: folderPath,
                                    viewportSize: geometry.size,
                                    toggleAnchorMenu: toggleAnchorMenu,
                                    activeMenuOwnerID: activeMenuOwnerID
                                )
                                    .padding(
                                        .top,
                                        WorkbenchControlMetrics.redesignCoverSummaryDetailTopPadding
                                    )
                                    .padding(
                                        .bottom,
                                        WorkbenchLibraryMetrics.pageBottomPadding
                                    )
                                    .frame(
                                        width: geometry.size.width,
                                        alignment: .topLeading
                                    )
                                    .frame(
                                        minHeight: geometry.size.height,
                                        alignment: .topLeading
                                    )
                            }
                        }
                    }
                }
            } else {
                completeLibraryOverview
            }
        }
        .background(WorkbenchRedesignColors.bgSurface)
        .cardHighlightFreeze(highlight)
        .onChange(of: activeFolderPath) { _ in
            highlight.reset()
        }
        .task {
            library.hydrateCompleteLibraryAsync()
            library.hydrateTestRecentWatchingAsync()
        }
        .task(id: folderDetailTaskID) {
            guard let folderPath = selectedFolder?.folderPath else {
                return
            }
            library.hydrateCompleteLibraryFolderDetailAsync(
                folderPath: folderPath
            )
        }
        .onAppear {
            library.refreshLibraryOnReappearanceIfNeeded()
        }
    }

    @ViewBuilder
    private var completeLibraryOverview: some View {
        if !library.completeLibraryFolderSummaries.isEmpty {
            let displayedFolders = library.displayedCompleteLibraryFolderSummaries
            let folderCount = displayedFolders.count
            let countText = folderCount == 1
                ? L("library.folder_count.one")
                : L("library.folder_count.other", folderCount)

            LibraryOverviewLayout(
                searchPlaceholder: L("library.overview.search_placeholder"),
                searchText: $library.overviewSearchDraft,
                sortOptions: LibrarySortOrder.workbenchSortOptions,
                selectedSortOptionID: library.sortOrder.rawValue,
                onSelectSortOption: { optionID in
                    if routeState.heldNoFolderSurface == .libraryRoot, indexing.selectedFolders.isEmpty {
                        if let order = LibrarySortOrder(rawValue: optionID) {
                            library.sortOrder = order
                        }
                        appState.unfreezeNoFolderWorkbenchSurfaceIfNeeded(for: .libraryRoot)
                        return
                    }
                    if let order = LibrarySortOrder(rawValue: optionID) {
                        library.sortOrder = order
                    }
                },
                summaryText: countText,
                emptySearchMessage: displayedFolders.isEmpty
                    ? L("library.overview.search_no_results")
                    : nil
            ) {
                CompleteLibraryFolderGrid(
                    folders: displayedFolders,
                    highlight: highlight,
                    onOpen: { folder in
                        appState.navigateWorkbench(
                            to: .libraryFolder(folderPath: folder.folderPath)
                        )
                    }
                )
            }
            .onChange(of: library.overviewSearchDraft) { _ in
                if routeState.heldNoFolderSurface == .libraryRoot, indexing.selectedFolders.isEmpty {
                    appState.unfreezeNoFolderWorkbenchSurfaceIfNeeded(for: .libraryRoot)
                }
            }
        } else if case .failed(let message) = library.completeLibraryStatus {
            completeLibraryFullPageState { emptyMinHeight in
                WorkbenchEmptyHint(icon: .videoQuestion, message: message)
                    .frame(minHeight: emptyMinHeight)
                    .workbenchPageInlinePadding()
            }
        } else if library.completeLibraryFolderSummaries.isEmpty,
                  indexing.selectedFolders.isEmpty,
                  routeState.heldNoFolderSurface != .libraryRoot {
            completeLibraryFullPageState { emptyMinHeight in
                WorkbenchEmptyHint(
                    icon: .folderHint,
                    message: L("onboarding.no_folder.message"),
                    actionTitle: L("onboarding.no_folder.go_to_file"),
                    actionIcon: .folder,
                    actionNodeID: AccessibilityNodeID.workbenchNoFolderGoToFile,
                    action: {
                        appState.goToFileFromNoFolderOnboarding()
                    }
                )
                .frame(minHeight: emptyMinHeight)
                .workbenchPageInlinePadding()
            }
        } else if library.completeLibraryStatus == .completed || indexing.selectedFolders.isEmpty {
            completeLibraryFullPageState { emptyMinHeight in
                WorkbenchEmptyHint(icon: .video, message: L("library.empty"))
                    .frame(minHeight: emptyMinHeight)
                    .workbenchPageInlinePadding()
            }
        } else {
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func completeLibraryFullPageState<StateContent: View>(
        @ViewBuilder content: @escaping (CGFloat) -> StateContent
    ) -> some View {
        GeometryReader { geometry in
            let emptyMinHeight = max(
                0,
                geometry.size.height
                    - WorkbenchControlMetrics.redesignWorkbenchPageTopPadding
                    - WorkbenchControlMetrics.redesignWorkbenchPageBottomPadding
            )
            WorkbenchScrollView {
                content(emptyMinHeight)
                    .padding(
                        .top,
                        WorkbenchControlMetrics.redesignWorkbenchPageTopPadding
                    )
                    .padding(
                        .bottom,
                        WorkbenchControlMetrics.redesignWorkbenchPageBottomPadding
                    )
                    .frame(
                        width: geometry.size.width,
                        alignment: .topLeading
                    )
                    .frame(
                        minHeight: geometry.size.height,
                        alignment: .topLeading
                    )
            }
        }
    }

    /// The history can point at a folder that is no longer indexed; the page
    /// then says so instead of waiting for a detail that will never load.
    @ViewBuilder
    private func folderPageContent(
        folderPath: String,
        viewportSize: CGSize,
        toggleAnchorMenu: @escaping ([LibraryCardContextMenuItem], MenuAnchorHandle, String) -> Void,
        activeMenuOwnerID: String?
    ) -> some View {
        let pageEmptyMinHeight = max(
            0,
            viewportSize.height
                - WorkbenchControlMetrics.redesignCoverSummaryDetailTopPadding
                - WorkbenchLibraryMetrics.pageBottomPadding
        )
        if !routeState.isHeld(.libraryFolder(folderPath: folderPath)),
           library.isLibraryFolderMissing(folderPath, selectedFolders: indexing.selectedFolders) {
            WorkbenchEmptyHint(
                icon: .videoQuestion,
                message: L("library.folder.not_found")
            )
            .frame(minHeight: pageEmptyMinHeight)
            .workbenchPageInlinePadding()
        } else if let selectedFolder {
            folderDetailContent(
                for: selectedFolder,
                viewportSize: viewportSize,
                pageEmptyMinHeight: pageEmptyMinHeight,
                toggleAnchorMenu: toggleAnchorMenu,
                activeMenuOwnerID: activeMenuOwnerID
            )
        } else {
            Color.clear
                .frame(maxWidth: .infinity, minHeight: pageEmptyMinHeight)
        }
    }

    @ViewBuilder
    private func folderDetailContent(
        for folder: CompleteLibraryFolderSummaryPresentation,
        viewportSize: CGSize,
        pageEmptyMinHeight: CGFloat,
        toggleAnchorMenu: @escaping ([LibraryCardContextMenuItem], MenuAnchorHandle, String) -> Void,
        activeMenuOwnerID: String?
    ) -> some View {
        if let folderDetail, folderDetail.folderPath == folder.folderPath {
            let contentWidth = max(
                0,
                viewportSize.width
                    - WorkbenchControlMetrics.redesignWorkbenchPageHorizontalPadding
                    - WorkbenchControlMetrics.redesignWorkbenchPageTrailingPadding
            )
            let episodesEmptyMinHeight = max(
                0,
                pageEmptyMinHeight
                    - CoverSummaryCardLayout.height(
                        forCardWidth: contentWidth,
                        discreteTransition: discreteSizeTransition
                    )
                    - WorkbenchControlMetrics.redesignCoverSummaryToolbarGap
            )
            folderDetailStack(
                folder: folder,
                detail: folderDetail,
                episodesEmptyMinHeight: episodesEmptyMinHeight,
                toggleAnchorMenu: toggleAnchorMenu,
                activeMenuOwnerID: activeMenuOwnerID
            )
        } else if case .failed(let message) = folderDetailStatus {
            WorkbenchEmptyHint(icon: .videoQuestion, message: message)
                .frame(minHeight: pageEmptyMinHeight)
                .workbenchPageInlinePadding()
        } else {
            Color.clear
                .frame(maxWidth: .infinity, minHeight: pageEmptyMinHeight)
        }
    }

    private func folderDetailStack(
        folder: CompleteLibraryFolderSummaryPresentation,
        detail: CompleteLibraryFolderDetailPresentation,
        episodesEmptyMinHeight: CGFloat,
        toggleAnchorMenu: @escaping ([LibraryCardContextMenuItem], MenuAnchorHandle, String) -> Void,
        activeMenuOwnerID: String?
    ) -> some View {
        VStack(
            alignment: .leading,
            spacing: WorkbenchControlMetrics.redesignCoverSummaryToolbarGap
        ) {
            folderCoverSummary(
                folder: folder,
                detail: detail,
                toggleAnchorMenu: toggleAnchorMenu,
                activeMenuOwnerID: activeMenuOwnerID
            )
                .environment(\.workbenchAccessibilityGroup, 0)
                .workbenchPageInlinePadding()

            CompleteLibraryEpisodeGrid(
                folderTitle: detail.folderTitle,
                videos: detail.videos,
                highlight: highlight,
                emptyMinHeight: episodesEmptyMinHeight,
                onOpen: { video in
                    library.prepareLibraryNavigationVideos(detail.videos)
                    appState.openLibraryVideo(
                        video.libraryVideo,
                        displayTitle: video.displayTitle
                    )
                }
            )
            .environment(\.workbenchAccessibilityGroup, 1)
        }
    }

    private func folderCoverSummary(
        folder: CompleteLibraryFolderSummaryPresentation,
        detail: CompleteLibraryFolderDetailPresentation,
        toggleAnchorMenu: @escaping ([LibraryCardContextMenuItem], MenuAnchorHandle, String) -> Void,
        activeMenuOwnerID: String?
    ) -> some View {
        let recentItem = library.recentWatchingItem(forFolderPath: detail.folderPath)
        let itemCount = detail.videos.count
        let moreMenuOwnerID = "cover-summary-more:\(folder.id)"
        let progress = recentItem.map { item in
            LibraryCoverProgressPresentation(
                positionMilliseconds: item.positionMilliseconds,
                duration: item.playbackDuration ?? item.duration
            ).coverSummaryProgress(episodeNumber: item.episodeNumber)
        }

        return CoverSummaryCard(
            title: detail.folderTitle,
            supportingContent: libraryFolderCoverSummarySupportingContent(
                itemCount: itemCount,
                folderPath: detail.folderPath,
                onOpenPath: {
                    library.openFolder(atPath: detail.folderPath)
                }
            ),
            progress: progress,
            actionKind: recentItem == nil ? .play : .resume,
            isActionEnabled: library.isFolderSummaryPlaybackEnabled(forFolderPath: detail.folderPath),
            action: {
                appState.openLibraryFolderSummaryPlayback(forFolderPath: detail.folderPath)
            },
            secondaryAction: CoverSummarySecondaryAction(
                title: L("library.view_in_file"),
                icon: .folder,
                action: {
                    appState.openLibraryFolderInFile(folderPath: detail.folderPath)
                }
            ),
            moreMenuAnchor: folderSummaryMoreMenuAnchor,
            isMoreMenuOpen: activeMenuOwnerID == moreMenuOwnerID,
            onToggleMoreMenu: {
                toggleAnchorMenu(
                    LibraryFolderCard.contextMenuItems(
                        for: folder,
                        actions: .appState(appState)
                    ),
                    folderSummaryMoreMenuAnchor,
                    moreMenuOwnerID
                )
            }
        ) {
            LibraryCachedCoverImage(
                coverPath: folder.coverPath,
                coverRevision: folder.coverRevision,
                imageVerticalAlignment: .center,
                placeholderIcon: .folder
            )
        }
    }

    private var folderDetailTaskID: String {
        guard let selectedFolder else {
            return ""
        }
        return "\(selectedFolder.folderPath)|\(library.completeLibraryRevision)"
    }

}

private extension WorkbenchLibraryView {
    /// The route names the folder by path; the summary is read live, so a
    /// re-index that changes the cover or the count shows without a reload.
    var selectedFolder: CompleteLibraryFolderSummaryPresentation? {
        activeFolderPath.flatMap { folderPath in
            library.completeLibraryFolderSummaries.first {
                $0.folderPath == folderPath
            }
        }
    }

    var folderDetail: CompleteLibraryFolderDetailPresentation? {
        selectedFolder.flatMap {
            library.completeLibraryFolderDetailsByPath[$0.folderPath]
        }
    }

    var folderDetailStatus: LibraryStatus {
        guard let selectedFolder else {
            return .idle
        }
        return library.completeLibraryFolderDetailStatusesByPath[
            selectedFolder.folderPath
        ] ?? .idle
    }
}

enum WorkbenchLibraryMetrics {
    static let pageTopPadding =
        WorkbenchControlMetrics.redesignWorkbenchPageTopPadding
    static let pageBottomPadding =
        WorkbenchControlMetrics.redesignWorkbenchPageBottomPadding
    static let sectionSpacing = WorkbenchControlMetrics.redesignSpacing4

    static let recentCardGap = WorkbenchControlMetrics.redesignSpacing2

    static let coverHoverDuration = WorkbenchControlMetrics.redesignLibraryCoverHoverDuration

    static let progressBarHeight = WorkbenchControlMetrics.redesignLibraryProgressBarHeight
    static let timeBadgeRadius = WorkbenchControlMetrics.redesignLibraryTimeBadgeRadius
    static let timeBadgeHorizontalPadding = WorkbenchControlMetrics.redesignLibraryTimeBadgeHorizontalPadding
    static let timeBadgeVerticalPadding = WorkbenchControlMetrics.redesignLibraryTimeBadgeVerticalPadding
    static let timeBadgeInset: CGFloat = 6

    static let titleSize = WorkbenchControlMetrics.redesignFontSizeLibraryTitle
    static let metaSize = WorkbenchControlMetrics.redesignFontSizeLibraryMeta
    static let timeBadgeSize = WorkbenchControlMetrics.redesignFontSizeLibraryTimeBadge
}

func libraryFolderCoverSummarySupportingContent(
    itemCount: Int,
    folderPath: String,
    onOpenPath: @escaping () -> Void = {}
) -> CoverSummarySupportingContent {
    let interaction: CoverSummarySecondaryMetadataInteraction = folderPath.isRemoteMediaPath
        ? .none
        : .clickablePath(id: folderPath, action: onOpenPath)
    return .metadata(
        primary: L("library.video_subtitle_count", itemCount, itemCount),
        secondary: folderPath,
        secondaryInteraction: interaction
    )
}

