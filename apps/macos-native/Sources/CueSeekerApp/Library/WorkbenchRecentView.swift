import CueSeekerCore
import SwiftUI

struct WorkbenchRecentView: View {
    // Observed so the tab labels below are re-read when the language changes.
    @EnvironmentObject private var localization: AppLocalizationStore
    @EnvironmentObject private var appState: AppCoordinator
    @EnvironmentObject private var indexing: IndexingStore
    @EnvironmentObject private var routeState: WorkbenchRouteState
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var excerpt: ExcerptStore
    @EnvironmentObject private var playbackRouteVisibility: PlaybackRouteVisibilityStore
    var presentedSection: WorkbenchRecentSection? = nil

    private var activeSection: WorkbenchRecentSection {
        presentedSection ?? routeState.selectedRecentSection
    }

    private var hasNonEmptyActiveCards: Bool {
        switch activeSection {
        case .videos: !library.testRecentWatchingItems.isEmpty
        case .excerpts: !excerpt.recentListSummaries.isEmpty
        }
    }

    var body: some View {
        // The menu belongs to the page, not to one tab of it, so the page
        // hosts it.
        LibraryCardContextMenuHost(
            interfaceID: activeSection.rawValue
        ) { _ in
            if hasNonEmptyActiveCards {
                WorkbenchScrollView(
                    accessibilityRevealTopInset: WorkbenchControlMetrics.redesignWorkbenchPageTopPadding,
                    accessibilityRevealBottomInset: WorkbenchControlMetrics.redesignWorkbenchPageBottomPadding
                ) {
                    Group {
                        switch activeSection {
                        case .videos:
                            WorkbenchCardHighlightScope { highlight in
                                RecentWatchingGrid(
                                    items: library.testRecentWatchingItems,
                                    highlight: highlight,
                                    onOpen: { item in
                                        Task {
                                            await appState.openRecentLibraryWatching(item)
                                        }
                                    }
                                )
                            }
                        case .excerpts:
                            WorkbenchCardHighlightScope { highlight in
                                ExcerptListCardGrid(
                                    summaries: excerpt.recentListSummaries,
                                    highlight: highlight,
                                    groupsByRecentSection: true
                                ) { summary in
                                    appState.openExcerptListPlayback(summary)
                                }
                            }
                        }
                    }
                    .padding(.top, WorkbenchControlMetrics.redesignWorkbenchPageTopPadding)
                    .padding(.bottom, WorkbenchControlMetrics.redesignWorkbenchPageBottomPadding)
                    .frame(
                        minWidth: AppShellLayout.pageContentMinimumWidth,
                        maxWidth: .infinity,
                        alignment: .topLeading
                    )
                }
            } else {
                switch activeSection {
                case .videos:
                    recentVideosEmptyContent(status: library.testRecentWatchingStatus)
                case .excerpts:
                    recentExcerptsEmptyContent
                }
            }
        }
        .background(WorkbenchRedesignColors.bgSurface)
        .onChange(of: activeSection) { _ in
            excerpt.refreshOnReappearanceIfNeeded()
            appState.refreshRecentOnReappearanceIfNeeded()
        }
        .task(id: activeSection) {
            if activeSection == .videos { library.hydrateTestRecentWatchingAsync() }
            else { excerpt.loadListOverviewIfNeeded() }
        }
        .onAppear {
            appState.refreshRecentOnReappearanceIfNeeded()
        }
        .onChange(of: playbackRouteVisibility.isPlaybackPageVisible) { isVisible in
            if !isVisible {
                excerpt.refreshOnReappearanceIfNeeded()
                appState.refreshRecentOnReappearanceIfNeeded()
            }
        }
    }

    @ViewBuilder
    private func recentVideosEmptyContent(status: LibraryStatus) -> some View {
        if case .failed(let message) = status {
            WorkbenchEmptyHint(icon: .videoQuestion, message: message)
                .workbenchFullPageEmptyPadding()
        } else if indexing.selectedFolders.isEmpty,
                  routeState.heldNoFolderSurface != .recent(.videos) {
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
            .workbenchFullPageEmptyPadding()
        } else if status == .completed || indexing.selectedFolders.isEmpty {
            WorkbenchEmptyHint(
                icon: .video,
                message: L("library.recent_watching_empty")
            )
            .workbenchFullPageEmptyPadding()
        } else {
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private var recentExcerptsEmptyContent: some View {
        if excerpt.hasLoadedListOverview,
           indexing.selectedFolders.isEmpty,
           routeState.heldNoFolderSurface != .recent(.excerpts) {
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
            .workbenchFullPageEmptyPadding()
        } else if excerpt.hasLoadedListOverview {
            WorkbenchEmptyHint(
                icon: .excerpt,
                message: L("library.recent_excerpts_empty")
            )
            .workbenchFullPageEmptyPadding()
        } else {
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

extension RecentTimeSection {
    var localizedTitle: String {
        switch self {
        case .last7Days:
            return L("recent.section.last_7_days")
        case .last30Days:
            return L("recent.section.last_30_days")
        case .earlier:
            return L("recent.section.earlier")
        case .neverPlayed:
            return L("recent.section.never_played")
        }
    }
}

struct RecentSectionTitleView: View {
    let title: String

    var body: some View {
        WorkbenchSelectableText(
            title,
            fontSize: WorkbenchControlMetrics.redesignFontSizeSectionTitle,
            weight: .semibold,
            color: WorkbenchRedesignColors.textPrimary,
            lineLimit: 1,
            truncationMode: .tail
        )
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(
            .horizontal,
            WorkbenchControlMetrics.redesignLibraryMediaCardHoverPadding
        )
    }
}
