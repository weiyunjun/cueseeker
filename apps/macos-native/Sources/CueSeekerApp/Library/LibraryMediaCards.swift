import CoreGraphics
import CueSeekerCore
import SwiftUI

struct RecentWatchingGrid: View {
    @EnvironmentObject private var appState: AppCoordinator
    @EnvironmentObject private var localization: AppLocalizationStore
    @Environment(\.libraryCardContextMenuOpen) private var pageContextMenuOpen
    let items: [RecentLibraryWatchingPresentation]
    @ObservedObject var highlight: CardHighlightModel
    let onOpen: (RecentLibraryWatchingPresentation) -> Void

    var body: some View {
        Group {
            if let pageContextMenuOpen {
                sectionedGrid(openContextMenu: pageContextMenuOpen)
            } else {
                LibraryCardContextMenuHost { sectionedGrid(openContextMenu: $0) }
            }
        }
        .workbenchMediaCardGridHost()
    }

    private func sectionedGrid(
        openContextMenu: @escaping ([LibraryCardContextMenuItem], CGPoint, String) -> Void
    ) -> some View {
        let sections = RecentTimeSection.group(
            items,
            timestamp: \.updatedAt
        )
        let orderedItems = sections.flatMap(\.items)
        let gridSections = sections.map { LibraryGridSection(id: $0.section.rawValue, title: $0.section.localizedTitle, itemCount: $0.items.count) }
        return LibraryOverviewGrid(
            items: orderedItems,
            sections: gridSections,
            pinnedCardID: highlight.selectedID,
            itemTitle: \.folderTitle
        ) { item in
            LibraryVideoCard(
                content: LibraryVideoCardContent(item),
                highlight: highlight,
                isSelected: highlight.isSelected(item.id),
                actions: .appState(appState),
                openContextMenu: openContextMenu,
                onOpen: { onOpen(item) }
            )
            .id(item.id)
        }
        .workbenchMediaGridAccessibility(
            rangeID: "workbench.recent.videos",
            highlight: highlight,
            orderedCardIDs: orderedItems.map(\.id),
            sectionItemCounts: gridSections.map(\.itemCount)
        )
    }
}

private struct LibraryVideoCardGrid<Item: Identifiable & Equatable>: View
where Item.ID == String {
    @EnvironmentObject private var appState: AppCoordinator
    /// Set when the page already hosts the menu at its own root. The grid then
    /// uses that host, so the menu covers the whole page instead of only the
    /// grid it was opened from.
    @Environment(\.libraryCardContextMenuOpen) private var pageContextMenuOpen
    let items: [Item]
    @ObservedObject var highlight: CardHighlightModel
    let content: (Item) -> LibraryVideoCardContent
    var scrollTarget: LibraryGridScrollTarget<String>? = nil
    let onOpen: (Item) -> Void

    var body: some View {
        if let pageContextMenuOpen {
            grid(openContextMenu: pageContextMenuOpen)
        } else {
            LibraryCardContextMenuHost { grid(openContextMenu: $0) }
        }
    }

    private func grid(
        openContextMenu: @escaping ([LibraryCardContextMenuItem], CGPoint, String) -> Void
    ) -> some View {
        LibraryOverviewGrid(
            items: items,
            pinnedCardID: highlight.selectedID,
            itemTitle: { content($0).folderTitle },
            scrollTarget: scrollTarget
        ) { item in
            LibraryVideoCard(
                content: content(item),
                highlight: highlight,
                isSelected: highlight.isSelected(item.id),
                actions: .appState(appState),
                openContextMenu: openContextMenu,
                onOpen: { onOpen(item) }
            )
            .id(item.id)
        }
        .workbenchMediaGridAccessibility(
            rangeID: "workbench.library.episodes",
            highlight: highlight,
            orderedCardIDs: items.map(\.id)
        )
    }
}

@MainActor
struct LibraryCardActionHandlers {
    let playFolder: (String) -> Void
    let revealFile: (String) -> Void
    let openFolder: (String) -> Void
    let viewVideoInFile: (String) -> Void
    let viewFolderInFile: (String) -> Void
    let showVideoInfo: (String) -> Void
    let showFolderInfo: (String) -> Void
    let changeCover: (LibraryUserCoverTarget, String?, String?) -> Void
    let markVideo: (LibraryVideo, LibraryWatchState) -> Void
    let markFolder: (String, LibraryWatchState) -> Void

    static func appState(_ appState: AppCoordinator) -> LibraryCardActionHandlers {
        LibraryCardActionHandlers(
            playFolder: { _ = appState.openLibraryFolderSummaryPlayback(forFolderPath: $0) },
            revealFile: { appState.library.revealFile(atPath: $0) },
            openFolder: { appState.library.openFolder(atPath: $0) },
            viewVideoInFile: { appState.openLibraryVideoInFile(videoPath: $0) },
            viewFolderInFile: { appState.openLibraryFolderInFile(folderPath: $0) },
            showVideoInfo: { appState.library.requestVideoDetail(for: $0) },
            showFolderInfo: { appState.library.requestFolderDetail(for: $0) },
            changeCover: { target, coverPath, coverRevision in
                appState.library.beginChangingLibraryCover(
                    target: target,
                    currentCoverPath: coverPath,
                    currentCoverRevision: coverRevision
                )
            },
            markVideo: { appState.library.markLibraryVideo($0, as: $1) },
            markFolder: { appState.library.markCompleteLibraryFolder(folderPath: $0, as: $1) }
        )
    }
}

struct LibraryVideoCardContent {
    let videoPath: String
    let folderTitle: String
    let episodeNumber: Int
    let positionMilliseconds: Int
    let duration: Double?
    let coverPath: String?
    let coverRevision: String?
    let watchStatus: LibraryWatchStatus
    let hasPlaybackHistory: Bool
    let libraryVideo: LibraryVideo

    init(_ item: RecentLibraryWatchingPresentation) {
        videoPath = item.videoPath
        folderTitle = item.folderTitle
        episodeNumber = item.episodeNumber
        positionMilliseconds = item.positionMilliseconds
        duration = item.playbackDuration ?? item.duration
        coverPath = item.coverPath
        coverRevision = item.coverRevision
        watchStatus = LibraryWatchStatus(item.watchState)
        hasPlaybackHistory = !item.updatedAt.isEmpty
        libraryVideo = item.libraryVideo
    }

    init(
        folderTitle: String,
        video: CompleteLibraryVideoPresentation
    ) {
        videoPath = video.videoPath
        self.folderTitle = folderTitle
        episodeNumber = video.episodeNumber
        positionMilliseconds = video.positionMilliseconds
        duration = video.playbackDuration ?? video.duration
        coverPath = video.coverPath
        coverRevision = video.coverRevision
        watchStatus = LibraryWatchStatus(video.watchState)
        hasPlaybackHistory = video.historyUpdatedAt.map { !$0.isEmpty } ?? false
        libraryVideo = video.libraryVideo
    }
}

struct LibraryVideoCard: View {
    @EnvironmentObject private var localization: AppLocalizationStore
    @Environment(\.interfaceLayers) private var interfaceLayers
    @Environment(\.interfaceLayerContext) private var layerContext
    @Environment(\.libraryCardContextMenuToggleAnchor) private var toggleAnchorMenu
    @Environment(\.libraryCardContextMenuAnchorOwner) private var anchorMenuOwnerID
    let content: LibraryVideoCardContent
    let highlight: CardHighlightModel
    let isSelected: Bool
    let actions: LibraryCardActionHandlers
    let openContextMenu: ([LibraryCardContextMenuItem], CGPoint, String) -> Void
    let onOpen: () -> Void

    @State private var moreMenuAnchor = MenuAnchorHandle()

    private var cardID: String {
        content.videoPath
    }

    private var isMoreMenuOpen: Bool {
        anchorMenuOwnerID == cardID
    }

    var body: some View {
        CardPointerHoverScope(model: highlight, cardID: cardID) { isPointerHovered in
            LibraryOverviewCardSurface(
                isSelected: isSelected,
                isHovered: isPointerHovered && !isSelected,
                animatesHover: highlight.animatesHoverBackground,
                accessibilityNodeID: AccessibilityNodeID.workbenchMediaCard(cardID),
                onHoverChange: { highlight.noteHover($0, id: cardID, showsHand: true) },
                rightClickEnabled: true,
                onRightClick: { point in
                    highlight.notePress(id: cardID)
                    openContextMenu(contextMenuItems, point, cardID)
                },
                action: {
                    PointerHoverSession.resyncHoverForMenuRelay(
                        on: layerContext.layer,
                        in: interfaceLayers
                    )
                    highlight.notePress(id: cardID)
                    onOpen()
                },
                onAccessibilityActivate: {
                    onOpen()
                }
            ) {
                VStack(alignment: .leading, spacing: WorkbenchLibraryMetrics.recentCardGap) {
                    cover(isMoreButtonVisible: isPointerHovered || isMoreMenuOpen)

                    LibraryMediaCardTitleSlot(title: content.folderTitle)

                    HStack(spacing: WorkbenchControlMetrics.redesignSpacing2) {
                        Text(episodeLabel)
                            .font(.system(size: WorkbenchLibraryMetrics.metaSize, weight: .medium))
                            .foregroundStyle(WorkbenchRedesignColors.textMuted)
                            .monospacedDigit()

                        WatchStatusBadge(status: content.watchStatus)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .allowsHitTesting(false)
                }
            }
            .accessibilityLabel(
                "\(content.folderTitle), \(episodeLabel), \(content.watchStatus.title)"
            )
        }
    }

    private func cover(isMoreButtonVisible: Bool) -> some View {
        LibraryCoverWithProgress(
            coverPath: content.coverPath,
            coverRevision: content.coverRevision,
            positionMilliseconds: content.positionMilliseconds,
            duration: content.duration,
            showsMoreButton: isMoreButtonVisible,
            isMoreMenuOpen: isMoreMenuOpen,
            isCardSelected: isSelected,
            moreButtonNodeID: AccessibilityNodeID.workbenchMediaCardMore(cardID),
            moreMenuAnchor: moreMenuAnchor,
            onMoreHoverChange: { isButtonHovered in
                highlight.noteActionButtonHover(isButtonHovered, id: cardID)
            },
            onToggleMoreMenu: {
                highlight.notePress(id: cardID)
                toggleAnchorMenu?(contextMenuItems, moreMenuAnchor, cardID)
            },
            onAccessibilityActivateMoreMenu: {
                toggleAnchorMenu?(contextMenuItems, moreMenuAnchor, cardID)
            }
        )
    }

    private var contextMenuItems: [LibraryCardContextMenuItem] {
        Self.contextMenuItems(
            for: content,
            includesViewInFile: layerContext.layer == .workbenchPage,
            actions: actions,
            onOpen: onOpen
        )
    }

    static func contextMenuItems(
        for content: LibraryVideoCardContent,
        includesViewInFile: Bool,
        actions: LibraryCardActionHandlers,
        onOpen: @escaping () -> Void
    ) -> [LibraryCardContextMenuItem] {
        var items: [LibraryCardContextMenuItem] = [
            LibraryCardContextMenuItem(
                title: content.hasPlaybackHistory ? L("library.resume") : L("library.play"),
                icon: .play,
                iconWeight: .fill,
                action: onOpen
            ),
            LibraryCardContextMenuItem(title: L("library.open_folder"), icon: .folder) {
                actions.revealFile(content.videoPath)
            }
        ]
        if includesViewInFile {
            items.append(
                LibraryCardContextMenuItem(title: L("library.view_in_file"), icon: .folder) {
                    actions.viewVideoInFile(content.videoPath)
                }
            )
        }
        items.append(contentsOf: [
            LibraryCardContextMenuItem(title: L("file_detail.get_info"), icon: .info) {
                actions.showVideoInfo(content.videoPath)
            },
            .divider(),
            LibraryCardContextMenuItem(
                title: LibraryCoverContextMenuItem.title,
                icon: LibraryCoverContextMenuItem.icon
            ) {
                actions.changeCover(
                    .video(path: content.videoPath),
                    content.coverPath,
                    content.coverRevision
                )
            },
            LibraryCardContextMenuItem(title: L("library.mark_finished"), icon: .checkCircle) {
                actions.markVideo(content.libraryVideo, .finished)
            },
            LibraryCardContextMenuItem(title: L("library.mark_unwatched"), icon: .circle) {
                actions.markVideo(content.libraryVideo, .unwatched)
            },
            LibraryCardContextMenuItem(title: L("library.mark_watching"), icon: .playCircle) {
                actions.markVideo(content.libraryVideo, .watching)
            }
        ])
        return items
    }

    private var episodeLabel: String {
        String(format: "EP%02d", content.episodeNumber)
    }
}

struct CompleteLibraryFolderGrid: View {
    @EnvironmentObject private var appState: AppCoordinator
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.libraryCardContextMenuOpen) private var pageContextMenuOpen
    let folders: [CompleteLibraryFolderSummaryPresentation]
    @ObservedObject var highlight: CardHighlightModel
    let onOpen: (CompleteLibraryFolderSummaryPresentation) -> Void

    var body: some View {
        Group {
            if let pageContextMenuOpen {
                grid(openContextMenu: pageContextMenuOpen)
            } else {
                LibraryCardContextMenuHost { grid(openContextMenu: $0) }
            }
        }
        .workbenchMediaCardGridHost()
    }

    private func grid(
        openContextMenu: @escaping ([LibraryCardContextMenuItem], CGPoint, String) -> Void
    ) -> some View {
        LibraryOverviewGrid(
            items: folders,
            pinnedCardID: highlight.selectedID,
            itemTitle: \.folderTitle
        ) { folder in
            LibraryFolderCard(
                folder: folder,
                hasPlaybackHistory: library.recentWatchingItem(forFolderPath: folder.folderPath) != nil,
                highlight: highlight,
                isSelected: highlight.isSelected(folder.id),
                actions: .appState(appState),
                openContextMenu: openContextMenu
            ) {
                onOpen(folder)
            }
            .id(folder.id)
        }
        .workbenchMediaGridAccessibility(
            rangeID: "workbench.library.folders",
            highlight: highlight,
            orderedCardIDs: folders.map(\.id)
        )
    }
}

struct LibraryFolderCard: View {
    @EnvironmentObject private var localization: AppLocalizationStore
    @Environment(\.interfaceLayers) private var interfaceLayers
    @Environment(\.interfaceLayerContext) private var layerContext
    @Environment(\.libraryCardContextMenuToggleAnchor) private var toggleAnchorMenu
    @Environment(\.libraryCardContextMenuAnchorOwner) private var anchorMenuOwnerID
    let folder: CompleteLibraryFolderSummaryPresentation
    let hasPlaybackHistory: Bool
    let highlight: CardHighlightModel
    let isSelected: Bool
    let actions: LibraryCardActionHandlers
    let openContextMenu: ([LibraryCardContextMenuItem], CGPoint, String) -> Void
    let onOpen: () -> Void

    @State private var moreMenuAnchor = MenuAnchorHandle()

    private var cardID: String {
        folder.id
    }

    private var isMoreMenuOpen: Bool {
        anchorMenuOwnerID == cardID
    }

    var body: some View {
        CardPointerHoverScope(model: highlight, cardID: cardID) { isPointerHovered in
            LibraryOverviewCardSurface(
                isSelected: isSelected,
                isHovered: isPointerHovered && !isSelected,
                animatesHover: highlight.animatesHoverBackground,
                accessibilityNodeID: AccessibilityNodeID.workbenchMediaCard(cardID),
                onHoverChange: { highlight.noteHover($0, id: cardID) },
                rightClickEnabled: true,
                onRightClick: { point in
                    highlight.notePress(id: cardID)
                    openContextMenu(folderContextMenuItems, point, cardID)
                },
                action: {
                    PointerHoverSession.resyncHoverForMenuRelay(
                        on: layerContext.layer,
                        in: interfaceLayers
                    )
                    highlight.notePress(id: cardID)
                    onOpen()
                },
                onAccessibilityActivate: {
                    onOpen()
                }
            ) {
                LibraryOverviewCardContent(title: folder.folderTitle) {
                    cover(isMoreButtonVisible: isPointerHovered || isMoreMenuOpen)
                }
            }
            .accessibilityLabel(folder.folderTitle)
        }
    }

    private func cover(isMoreButtonVisible: Bool) -> some View {
        LibraryCoverWithBadge(
            coverPath: folder.coverPath,
            coverRevision: folder.coverRevision,
            badgeText: episodeCountText,
            showsMoreButton: isMoreButtonVisible,
            isMoreMenuOpen: isMoreMenuOpen,
            isCardSelected: isSelected,
            moreButtonNodeID: AccessibilityNodeID.workbenchMediaCardMore(cardID),
            moreMenuAnchor: moreMenuAnchor,
            onMoreHoverChange: { isButtonHovered in
                highlight.noteActionButtonHover(isButtonHovered, id: cardID)
            },
            onToggleMoreMenu: {
                highlight.notePress(id: cardID)
                toggleAnchorMenu?(folderContextMenuItems, moreMenuAnchor, cardID)
            },
            onAccessibilityActivateMoreMenu: {
                toggleAnchorMenu?(folderContextMenuItems, moreMenuAnchor, cardID)
            }
        )
    }

    private var folderContextMenuItems: [LibraryCardContextMenuItem] {
        Self.contextMenuItems(
            for: folder,
            hasPlaybackHistory: hasPlaybackHistory,
            actions: actions
        )
    }

    static func contextMenuItems(
        for folder: CompleteLibraryFolderSummaryPresentation,
        hasPlaybackHistory: Bool = false,
        actions: LibraryCardActionHandlers,
        includesPlaybackAction: Bool = true,
        includesOpenFolder: Bool = true
    ) -> [LibraryCardContextMenuItem] {
        var items: [LibraryCardContextMenuItem] = []
        if includesPlaybackAction {
            items.append(
                LibraryCardContextMenuItem(
                    title: hasPlaybackHistory ? L("library.resume") : L("library.play"),
                    icon: .play,
                    iconWeight: .fill
                ) {
                    actions.playFolder(folder.folderPath)
                }
            )
        }
        if includesOpenFolder {
            items.append(
                LibraryCardContextMenuItem(title: L("library.open_folder"), icon: .folder) {
                    actions.openFolder(folder.folderPath)
                }
            )
        }
        items.append(contentsOf: [
            LibraryCardContextMenuItem(title: L("library.view_in_file"), icon: .folder) {
                actions.viewFolderInFile(folder.folderPath)
            },
            LibraryCardContextMenuItem(title: L("file_detail.get_info"), icon: .info) {
                actions.showFolderInfo(folder.folderPath)
            },
            .divider(),
            LibraryCardContextMenuItem(
                title: LibraryCoverContextMenuItem.title,
                icon: LibraryCoverContextMenuItem.icon
            ) {
                actions.changeCover(
                    .folder(path: folder.folderPath),
                    folder.coverPath,
                    folder.coverRevision
                )
            },
            LibraryCardContextMenuItem(title: L("library.mark_all_finished"), icon: .checkCircle) {
                actions.markFolder(folder.folderPath, .finished)
            },
            LibraryCardContextMenuItem(title: L("library.mark_all_unwatched"), icon: .circle) {
                actions.markFolder(folder.folderPath, .unwatched)
            },
            LibraryCardContextMenuItem(title: L("library.mark_all_watching"), icon: .playCircle) {
                actions.markFolder(folder.folderPath, .watching)
            }
        ])
        return items
    }

    private var episodeCountText: String {
        folder.episodeCount == 1
            ? L("library.episode_count.one")
            : L("library.episode_count.other", folder.episodeCount)
    }
}

struct CompleteLibraryEpisodeGrid: View {
    @EnvironmentObject private var localization: AppLocalizationStore
    let folderTitle: String
    let videos: [CompleteLibraryVideoPresentation]
    let highlight: CardHighlightModel
    var scrollTarget: LibraryGridScrollTarget<String>? = nil
    let onOpen: (CompleteLibraryVideoPresentation) -> Void

    var body: some View {
        Group {
            if videos.isEmpty {
                WorkbenchEmptyHint(
                    icon: .video,
                    message: L("library.episodes_empty")
                )
            } else {
                LibraryVideoCardGrid(
                    items: videos,
                    highlight: highlight,
                    content: {
                        LibraryVideoCardContent(
                            folderTitle: folderTitle,
                            video: $0
                        )
                    },
                    scrollTarget: scrollTarget,
                    onOpen: onOpen
                )
            }
        }
        .workbenchMediaCardGridHost()
    }
}
