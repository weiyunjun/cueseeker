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
    private let presentedFolderPath: String?
    private let usesPresentedFolderPath: Bool
    /// The folder list and one folder's detail are two interfaces sharing this
    /// view, so entering the detail starts with nothing lit.
    @StateObject private var highlight = CardHighlightModel(
        keepsCurrentWhenPointerLeaves: false
    )
    @StateObject private var detailScrollBridge = WorkbenchScrollViewBridge()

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
                    ZStack(alignment: .topLeading) {
                        folderPageContent(
                            folderPath: folderPath,
                            toggleAnchorMenu: toggleAnchorMenu,
                            activeMenuOwnerID: activeMenuOwnerID
                        )
                    }
                    .frame(
                        minWidth: AppShellLayout.pageContentMinimumWidth,
                        maxWidth: .infinity,
                        maxHeight: .infinity,
                        alignment: .topLeading
                    )
                    .workbenchScrollbarOverlay(detailScrollBridge)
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
        WorkbenchOptionalViewportReader(isActive: true) { size in
            let emptyMinHeight = max(
                0,
                size.height
                    - WorkbenchControlMetrics.redesignWorkbenchPageTopPadding
                    - WorkbenchControlMetrics.redesignWorkbenchPageBottomPadding
            )
            WorkbenchScrollView {
                content(emptyMinHeight)
                    .padding(.top, WorkbenchControlMetrics.redesignWorkbenchPageTopPadding)
                    .padding(.bottom, WorkbenchControlMetrics.redesignWorkbenchPageBottomPadding)
                    .frame(
                        minWidth: AppShellLayout.pageContentMinimumWidth,
                        maxWidth: .infinity,
                        minHeight: size.height,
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
        toggleAnchorMenu: @escaping ([LibraryCardContextMenuItem], MenuAnchorHandle, String) -> Void,
        activeMenuOwnerID: String?
    ) -> some View {
        if !routeState.isHeld(.libraryFolder(folderPath: folderPath)),
           library.isLibraryFolderMissing(folderPath, selectedFolders: indexing.selectedFolders) {
            folderEmptyPage(message: L("library.folder.not_found"))
        } else if let selectedFolder,
                  let folderDetail,
                  folderDetail.folderPath == selectedFolder.folderPath {
            folderDetailStack(
                folder: selectedFolder,
                detail: folderDetail,
                toggleAnchorMenu: toggleAnchorMenu,
                activeMenuOwnerID: activeMenuOwnerID
            )
        } else if selectedFolder != nil, case .failed(let message) = folderDetailStatus {
            folderEmptyPage(message: message)
        } else {
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func folderEmptyPage(message: String) -> some View {
        WorkbenchEmptyHint(icon: .videoQuestion, message: message)
            .padding(.top, WorkbenchControlMetrics.redesignCoverSummaryDetailTopPadding)
            .padding(.bottom, WorkbenchLibraryMetrics.pageBottomPadding)
            .workbenchPageInlinePadding()
    }

    private func folderDetailStack(
        folder: CompleteLibraryFolderSummaryPresentation,
        detail: CompleteLibraryFolderDetailPresentation,
        toggleAnchorMenu: @escaping ([LibraryCardContextMenuItem], MenuAnchorHandle, String) -> Void,
        activeMenuOwnerID: String?
    ) -> some View {
        let topFocusClearance = WorkbenchControlMetrics.redesignSpacing1

        return VStack(alignment: .leading, spacing: 0) {
            folderCoverSummary(
                folder: folder,
                detail: detail,
                toggleAnchorMenu: toggleAnchorMenu,
                activeMenuOwnerID: activeMenuOwnerID
            )
            .environment(\.workbenchAccessibilityGroup, 0)
            .workbenchPageInlinePadding()
            .padding(.top, WorkbenchControlMetrics.redesignCoverSummaryDetailTopPadding)
            .padding(.bottom, WorkbenchControlMetrics.redesignCoverSummaryToolbarGap - topFocusClearance)
            .background(WorkbenchRedesignColors.bgSurface)

            if detail.videos.isEmpty {
                WorkbenchEmptyHint(icon: .video, message: L("library.empty"))
                    .padding(.top, topFocusClearance)
                    .padding(.bottom, WorkbenchLibraryMetrics.pageBottomPadding)
                    .workbenchPageInlinePadding()
            } else {
                let episodeScrollTarget: LibraryGridScrollTarget<String>? = {
                    guard let pending = library.pendingLibraryEpisodeScrollTarget,
                          pending.matches(folderPath: detail.folderPath),
                          let matchedVideo = detail.videos.first(where: {
                              URL.fromMediaPath($0.videoPath).mediaPath == pending.videoPath
                          })
                    else {
                        return nil
                    }
                    return LibraryGridScrollTarget(
                        requestID: pending.requestID,
                        itemID: matchedVideo.id,
                        onConsumed: {
                            library.consumePendingLibraryEpisodeScrollTarget(requestID: pending.requestID)
                        }
                    )
                }()
                WorkbenchScrollView(bridge: detailScrollBridge) {
                    CompleteLibraryEpisodeGrid(
                        folderTitle: detail.folderTitle,
                        videos: detail.videos,
                        highlight: highlight,
                        scrollTarget: episodeScrollTarget,
                        onOpen: { video in
                            library.prepareLibraryNavigationVideos(detail.videos)
                            appState.openLibraryVideo(
                                video.libraryVideo,
                                displayTitle: video.displayTitle
                            )
                        }
                    )
                    .environment(\.workbenchAccessibilityGroup, 1)
                    .padding(.top, topFocusClearance)
                    .padding(.bottom, WorkbenchLibraryMetrics.pageBottomPadding)
                    .frame(
                        minWidth: AppShellLayout.pageContentMinimumWidth,
                        maxWidth: .infinity,
                        alignment: .topLeading
                    )
                }
                .id(detail.folderPath)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func folderCoverSummary(
        folder: CompleteLibraryFolderSummaryPresentation,
        detail: CompleteLibraryFolderDetailPresentation,
        toggleAnchorMenu: @escaping ([LibraryCardContextMenuItem], MenuAnchorHandle, String) -> Void,
        activeMenuOwnerID: String?
    ) -> some View {
        let recentItem = detail.recentWatchingPresentation(includesNeverPlayed: false)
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
                videoCount: detail.videos.count,
                subtitleCount: detail.subtitleCount,
                folderPath: detail.folderPath,
                onOpenPath: {
                    library.revealFile(atPath: detail.folderPath)
                }
            ),
            progress: progress,
            actionKind: recentItem == nil ? .play : .resume,
            isActionEnabled: !detail.videos.isEmpty,
            action: {
                appState.openLibraryFolderSummaryPlayback(forFolderPath: detail.folderPath)
            },
            secondaryAction: CoverSummarySecondaryAction(
                title: L("library.open_folder"),
                icon: .folder,
                action: {
                    library.revealFile(atPath: detail.folderPath)
                }
            ),
            moreMenuAnchor: folderSummaryMoreMenuAnchor,
            isMoreMenuOpen: activeMenuOwnerID == moreMenuOwnerID,
            onToggleMoreMenu: {
                toggleAnchorMenu(
                    LibraryFolderCard.contextMenuItems(
                        for: folder,
                        actions: .appState(appState),
                        includesPlaybackAction: false,
                        includesOpenFolder: false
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
    videoCount: Int,
    subtitleCount: Int,
    folderPath: String,
    onOpenPath: @escaping () -> Void = {}
) -> CoverSummarySupportingContent {
    let interaction: CoverSummarySecondaryMetadataInteraction = folderPath.isRemoteMediaPath
        ? .staticPath
        : .clickablePath(id: folderPath, action: onOpenPath)
    let safeVideoCount = max(0, videoCount)
    let safeSubtitleCount = max(0, subtitleCount)
    let videoText = safeVideoCount == 1
        ? L("library.video_count.one")
        : L("library.video_count.other", safeVideoCount)
    let subtitleText = safeSubtitleCount == 1
        ? L("library.subtitle_count.one")
        : L("library.subtitle_count.other", safeSubtitleCount)
    return .metadata(
        primary: "\(videoText)  \(subtitleText)",
        secondary: folderPath,
        secondaryInteraction: interaction
    )
}

