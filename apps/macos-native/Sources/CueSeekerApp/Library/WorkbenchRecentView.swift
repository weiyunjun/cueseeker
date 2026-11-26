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
    /// One highlight for the page: only one card may be lit at a time.
    @StateObject private var highlight = CardHighlightModel(
        keepsCurrentWhenPointerLeaves: false
    )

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
                WorkbenchScrollView {
                    activeSectionStack(emptyMinHeight: 0)
                        .frame(
                            minWidth: AppShellLayout.pageContentMinimumWidth,
                            maxWidth: .infinity,
                            alignment: .topLeading
                        )
                }
            } else {
                GeometryReader { geometry in
                    WorkbenchScrollView {
                        let emptyMinHeight = max(
                            0,
                            geometry.size.height
                                - WorkbenchLibraryMetrics.pageTopPadding
                                - WorkbenchLibraryMetrics.pageBottomPadding
                        )
                        activeSectionStack(emptyMinHeight: emptyMinHeight)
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
        .background(WorkbenchRedesignColors.bgSurface)
        .cardHighlightFreeze(highlight)
        .onChange(of: activeSection) { _ in
            highlight.reset()
            excerpt.refreshOnReappearanceIfNeeded()
            appState.refreshRecentOnReappearanceIfNeeded()
        }
        .task {
            library.hydrateTestRecentWatchingAsync()
            excerpt.loadListOverviewIfNeeded()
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

    private func activeSectionStack(emptyMinHeight: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: WorkbenchLibraryMetrics.sectionSpacing) {
            switch activeSection {
            case .videos:
                recentVideosContent(
                    status: library.testRecentWatchingStatus,
                    items: library.testRecentWatchingItems,
                    emptyMinHeight: emptyMinHeight
                )
            case .excerpts:
                recentExcerptsContent(
                    excerpt.recentListSummaries,
                    emptyMinHeight: emptyMinHeight
                )
            }
        }
        .padding(.top, WorkbenchLibraryMetrics.pageTopPadding)
        .padding(.bottom, WorkbenchLibraryMetrics.pageBottomPadding)
    }

    @ViewBuilder
    private func recentVideosContent(
        status: LibraryStatus,
        items: [RecentLibraryWatchingPresentation],
        emptyMinHeight: CGFloat
    ) -> some View {
        if !items.isEmpty {
            RecentWatchingGrid(
                items: items,
                highlight: highlight,
                onOpen: { item in
                    Task {
                        await appState.openRecentLibraryWatching(item)
                    }
                }
            )
        } else if case .failed(let message) = status {
            WorkbenchEmptyHint(icon: .videoQuestion, message: message)
                .frame(minHeight: emptyMinHeight)
                .workbenchPageInlinePadding()
        } else if library.testRecentWatchingItems.isEmpty,
                  indexing.selectedFolders.isEmpty,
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
            .frame(minHeight: emptyMinHeight)
            .workbenchPageInlinePadding()
        } else if status == .completed || indexing.selectedFolders.isEmpty {
            WorkbenchEmptyHint(
                icon: .video,
                message: L("library.recent_watching_empty")
            )
            .frame(minHeight: emptyMinHeight)
            .workbenchPageInlinePadding()
        } else {
            Color.clear
                .frame(maxWidth: .infinity, minHeight: emptyMinHeight)
        }
    }

    @ViewBuilder
    private func recentExcerptsContent(
        _ summaries: [ExcerptListSummary],
        emptyMinHeight: CGFloat
    ) -> some View {
        if !summaries.isEmpty {
            ExcerptListCardGrid(
                summaries: summaries,
                highlight: highlight,
                groupsByRecentSection: true
            ) { summary in
                appState.openExcerptListPlayback(summary)
            }
        } else if excerpt.hasLoadedListOverview,
                  excerpt.recentListSummaries.isEmpty,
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
            .frame(minHeight: emptyMinHeight)
            .workbenchPageInlinePadding()
        } else if excerpt.hasLoadedListOverview {
            WorkbenchEmptyHint(
                icon: .excerpt,
                message: L("library.recent_excerpts_empty")
            )
            .frame(minHeight: emptyMinHeight)
            .workbenchPageInlinePadding()
        } else {
            Color.clear
                .frame(maxWidth: .infinity, minHeight: emptyMinHeight)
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
