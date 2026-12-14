import CoreGraphics
import CueSeekerCore
import SwiftUI

@MainActor
private final class LibraryCardActionRelay<Item> {
    var handlers: LibraryCardActionHandlers?
    var openContextMenu: ([LibraryCardContextMenuItem], CGPoint, String) -> Void = { _, _, _ in }
    var onOpen: (Item) -> Void = { _ in }
}

struct RecentWatchingGrid: View {
    @EnvironmentObject private var appState: AppCoordinator
    @EnvironmentObject private var localization: AppLocalizationStore
    @Environment(\.interfaceLayerContext) private var layerContext
    @Environment(\.libraryCardContextMenuOpen) private var pageContextMenuOpen
    let items: [RecentLibraryWatchingPresentation]
    @ObservedObject var highlight: CardHighlightModel
    let onOpen: (RecentLibraryWatchingPresentation) -> Void
    @State private var actionRelay = LibraryCardActionRelay<RecentLibraryWatchingPresentation>()

    var body: some View {
        Group {
            if layerContext.layer != .workbenchPage {
                sectionedGrid(openContextMenu: { _, _, _ in })
            } else if let pageContextMenuOpen {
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
        let _ = {
            if actionRelay.handlers == nil { actionRelay.handlers = .appState(appState) }
            actionRelay.openContextMenu = openContextMenu
            actionRelay.onOpen = onOpen
        }()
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
                item: item,
                content: LibraryVideoCardContent(item),
                language: localization.language,
                highlight: highlight,
                isSelected: highlight.isSelected(item.id),
                actionRelay: actionRelay
            )
            .equatable()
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
    @EnvironmentObject private var localization: AppLocalizationStore
    @Environment(\.interfaceLayerContext) private var layerContext
    /// Set when the page already hosts the menu at its own root. The grid then
    /// uses that host, so the menu covers the whole page instead of only the
    /// grid it was opened from.
    @Environment(\.libraryCardContextMenuOpen) private var pageContextMenuOpen
    let items: [Item]
    @ObservedObject var highlight: CardHighlightModel
    let content: (Item) -> LibraryVideoCardContent
    var scrollTarget: LibraryGridScrollTarget<String>? = nil
    let onOpen: (Item) -> Void
    @State private var actionRelay = LibraryCardActionRelay<Item>()

    var body: some View {
        if layerContext.layer != .workbenchPage {
            grid(openContextMenu: { _, _, _ in })
        } else if let pageContextMenuOpen {
            grid(openContextMenu: pageContextMenuOpen)
        } else {
            LibraryCardContextMenuHost { grid(openContextMenu: $0) }
        }
    }

    private func grid(
        openContextMenu: @escaping ([LibraryCardContextMenuItem], CGPoint, String) -> Void
    ) -> some View {
        let _ = {
            if actionRelay.handlers == nil { actionRelay.handlers = .appState(appState) }
            actionRelay.openContextMenu = openContextMenu
            actionRelay.onOpen = onOpen
        }()
        return LibraryOverviewGrid(
            items: items,
            pinnedCardID: highlight.selectedID,
            itemTitle: { content($0).folderTitle },
            scrollTarget: scrollTarget
        ) { item in
            LibraryVideoCard(
                item: item,
                content: content(item),
                language: localization.language,
                highlight: highlight,
                isSelected: highlight.isSelected(item.id),
                actionRelay: actionRelay
            )
            .equatable()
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
    let hasFolderPlaybackHistory: (String) -> Bool
    let playFolder: (String) -> Void
    let revealFile: (String) -> Void
    let viewVideoInFile: (String) -> Void
    let viewFolderInFile: (String) -> Void
    let showVideoInfo: (String) -> Void
    let showFolderInfo: (String) -> Void
    let changeCover: (LibraryUserCoverTarget, String?, String?) -> Void
    let markVideo: (LibraryVideo, LibraryWatchState) -> Void
    let markFolder: (String, LibraryWatchState) -> Void

    static func appState(_ appState: AppCoordinator) -> LibraryCardActionHandlers {
        LibraryCardActionHandlers(
            hasFolderPlaybackHistory: { appState.library.hasFolderPlaybackHistory(forFolderPath: $0) },
            playFolder: { _ = appState.openLibraryFolderSummaryPlayback(forFolderPath: $0) },
            revealFile: { appState.library.revealFile(atPath: $0) },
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

extension RecentLibraryWatchingPresentation {
    var hasPlaybackHistory: Bool {
        !updatedAt.isEmpty
    }
}

extension CompleteLibraryVideoPresentation {
    var hasPlaybackHistory: Bool {
        historyUpdatedAt.map { !$0.isEmpty } ?? false
    }
}

private struct LibraryVideoCardContent: Equatable {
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
        hasPlaybackHistory = item.hasPlaybackHistory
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
        hasPlaybackHistory = video.hasPlaybackHistory
        libraryVideo = video.libraryVideo
    }
}

enum LibraryVideoCardMenu {
    @MainActor
    static func items(
        videoPath: String,
        coverPath: String?,
        coverRevision: String?,
        libraryVideo: LibraryVideo,
        hasPlaybackHistory: Bool,
        actions: LibraryCardActionHandlers,
        includesPlaybackAction: Bool = true,
        includesViewInFile: Bool = true,
        includesShortcutActions: Bool = false,
        onOpen: @escaping () -> Void = {}
    ) -> [LibraryCardContextMenuItem] {
        var items: [LibraryCardContextMenuItem] = []
        if includesPlaybackAction {
            items.append(
                LibraryCardContextMenuItem(
                    title: hasPlaybackHistory ? L("library.resume") : L("library.play"),
                    icon: .play,
                    iconWeight: .fill,
                    action: onOpen
                )
            )
        }
        let trimmedVideoPath = videoPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedVideoPath.isEmpty && !trimmedVideoPath.isRemoteMediaPath {
            items.append(
                LibraryCardContextMenuItem(
                    title: L("library.open_folder"),
                    icon: .finder,
                    shortcutAction: includesShortcutActions ? .revealInFinder : nil
                ) {
                    actions.revealFile(trimmedVideoPath)
                }
            )
        }
        if includesViewInFile {
            items.append(
                LibraryCardContextMenuItem(title: L("library.view_in_file"), icon: .folder) {
                    actions.viewVideoInFile(videoPath)
                }
            )
        }
        items.append(contentsOf: [
            LibraryCardContextMenuItem(
                title: L("file_detail.get_info"),
                icon: .info,
                shortcutAction: includesShortcutActions ? .getInfo : nil
            ) {
                actions.showVideoInfo(videoPath)
            },
            .divider(),
            LibraryCardContextMenuItem(
                title: LibraryCoverContextMenuItem.title,
                icon: LibraryCoverContextMenuItem.icon,
                shortcutAction: includesShortcutActions ? .editCover : nil
            ) {
                actions.changeCover(
                    .video(path: videoPath),
                    coverPath,
                    coverRevision
                )
            },
            LibraryCardContextMenuItem(
                title: L("library.mark_finished"),
                icon: .checkCircle,
                shortcutAction: includesShortcutActions ? .markAsFinished : nil
            ) {
                actions.markVideo(libraryVideo, .finished)
            },
            LibraryCardContextMenuItem(
                title: L("library.mark_unwatched"),
                icon: .circle,
                shortcutAction: includesShortcutActions ? .markAsUnwatched : nil
            ) {
                actions.markVideo(libraryVideo, .unwatched)
            },
            LibraryCardContextMenuItem(
                title: L("library.mark_watching"),
                icon: .playCircle,
                shortcutAction: includesShortcutActions ? .markAsWatching : nil
            ) {
                actions.markVideo(libraryVideo, .watching)
            }
        ])
        return items
    }
}

private struct LibraryVideoCard<Item: Equatable>: View, Equatable {
    @Environment(\.interfaceLayers) private var interfaceLayers
    @Environment(\.interfaceLayerContext) private var layerContext
    @Environment(\.libraryCardContextMenuToggleAnchor) private var toggleAnchorMenu
    @Environment(\.libraryCardContextMenuAnchorOwner) private var anchorMenuOwnerID
    let item: Item
    let content: LibraryVideoCardContent
    let language: AppLanguage
    let highlight: CardHighlightModel
    let isSelected: Bool
    let actionRelay: LibraryCardActionRelay<Item>

    @State private var moreMenuAnchor = MenuAnchorHandle()

    static func == (lhs: LibraryVideoCard, rhs: LibraryVideoCard) -> Bool {
        lhs.item == rhs.item
            && lhs.content == rhs.content
            && lhs.language == rhs.language
            && lhs.isSelected == rhs.isSelected
            && lhs.highlight === rhs.highlight
            && lhs.actionRelay === rhs.actionRelay
    }

    private var cardID: String {
        content.videoPath
    }

    private var allowsCardMenu: Bool {
        layerContext.layer == .workbenchPage
    }

    private var isMoreMenuOpen: Bool {
        allowsCardMenu && anchorMenuOwnerID == cardID
    }

    var body: some View {
        LibraryOverviewCardSurface(
            highlight: highlight,
            cardID: cardID,
            isSelected: isSelected,
            isMoreMenuOpen: isMoreMenuOpen,
            accessibilityNodeID: AccessibilityNodeID.workbenchMediaCard(cardID),
            moreAccessibilityNodeID: allowsCardMenu ? AccessibilityNodeID.workbenchMediaCardMore(cardID) : nil,
            moreMenuAnchor: allowsCardMenu ? moreMenuAnchor : nil,
            rightClickEnabled: allowsCardMenu,
            onRightClick: allowsCardMenu ? { point in
                highlight.notePress(id: cardID)
                actionRelay.openContextMenu(contextMenuItems, point, cardID)
            } : nil,
            onOpenMoreMenu: allowsCardMenu ? {
                highlight.notePress(id: cardID)
                toggleAnchorMenu?(contextMenuItems, moreMenuAnchor, cardID)
            } : nil,
            onAccessibilityActivateMoreMenu: allowsCardMenu ? {
                toggleAnchorMenu?(contextMenuItems, moreMenuAnchor, cardID)
            } : nil,
            action: {
                PointerHoverSession.resyncHoverForMenuRelay(
                    on: layerContext.layer,
                    in: interfaceLayers
                )
                highlight.notePress(id: cardID)
                actionRelay.onOpen(item)
            },
            onAccessibilityActivate: {
                actionRelay.onOpen(item)
            }
        ) {
            VStack(alignment: .leading, spacing: WorkbenchLibraryMetrics.recentCardGap) {
                LibraryCoverWithProgress(
                    coverPath: content.coverPath,
                    coverRevision: content.coverRevision,
                    positionMilliseconds: content.positionMilliseconds,
                    duration: content.duration
                )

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

    private var contextMenuItems: [LibraryCardContextMenuItem] {
        guard let actions = actionRelay.handlers else { return [] }
        return LibraryVideoCardMenu.items(
            videoPath: content.videoPath,
            coverPath: content.coverPath,
            coverRevision: content.coverRevision,
            libraryVideo: content.libraryVideo,
            hasPlaybackHistory: content.hasPlaybackHistory,
            actions: actions,
            includesPlaybackAction: true,
            includesViewInFile: true,
            includesShortcutActions: false,
            onOpen: { actionRelay.onOpen(item) }
        )
    }

    private var episodeLabel: String {
        String(format: "EP%02d", content.episodeNumber)
    }
}

struct CompleteLibraryFolderGrid: View {
    @EnvironmentObject private var appState: AppCoordinator
    @EnvironmentObject private var localization: AppLocalizationStore
    @Environment(\.libraryCardContextMenuOpen) private var pageContextMenuOpen
    let folders: [CompleteLibraryFolderSummaryPresentation]
    @ObservedObject var highlight: CardHighlightModel
    let onOpen: (CompleteLibraryFolderSummaryPresentation) -> Void
    @State private var actionRelay = LibraryCardActionRelay<CompleteLibraryFolderSummaryPresentation>()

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
        let _ = {
            if actionRelay.handlers == nil { actionRelay.handlers = .appState(appState) }
            actionRelay.openContextMenu = openContextMenu
            actionRelay.onOpen = onOpen
        }()
        return LibraryOverviewGrid(
            items: folders,
            pinnedCardID: highlight.selectedID,
            itemTitle: \.folderTitle
        ) { folder in
            LibraryFolderCard(
                folder: folder,
                language: localization.language,
                highlight: highlight,
                isSelected: highlight.isSelected(folder.id),
                actionRelay: actionRelay
            )
            .equatable()
            .id(folder.id)
        }
        .workbenchMediaGridAccessibility(
            rangeID: "workbench.library.folders",
            highlight: highlight,
            orderedCardIDs: folders.map(\.id)
        )
    }
}

struct LibraryFolderCard: View, Equatable {
    @Environment(\.interfaceLayers) private var interfaceLayers
    @Environment(\.interfaceLayerContext) private var layerContext
    @Environment(\.libraryCardContextMenuToggleAnchor) private var toggleAnchorMenu
    @Environment(\.libraryCardContextMenuAnchorOwner) private var anchorMenuOwnerID
    let folder: CompleteLibraryFolderSummaryPresentation
    let language: AppLanguage
    let highlight: CardHighlightModel
    let isSelected: Bool
    fileprivate let actionRelay: LibraryCardActionRelay<CompleteLibraryFolderSummaryPresentation>

    @State private var moreMenuAnchor = MenuAnchorHandle()

    static func == (lhs: LibraryFolderCard, rhs: LibraryFolderCard) -> Bool {
        lhs.folder == rhs.folder
            && lhs.language == rhs.language
            && lhs.isSelected == rhs.isSelected
            && lhs.highlight === rhs.highlight
            && lhs.actionRelay === rhs.actionRelay
    }

    private var cardID: String {
        folder.id
    }

    private var isMoreMenuOpen: Bool {
        anchorMenuOwnerID == cardID
    }

    var body: some View {
        LibraryOverviewCardSurface(
            highlight: highlight,
            cardID: cardID,
            isSelected: isSelected,
            isMoreMenuOpen: isMoreMenuOpen,
            accessibilityNodeID: AccessibilityNodeID.workbenchMediaCard(cardID),
            moreAccessibilityNodeID: AccessibilityNodeID.workbenchMediaCardMore(cardID),
            moreMenuAnchor: moreMenuAnchor,
            rightClickEnabled: true,
            onRightClick: { point in
                highlight.notePress(id: cardID)
                actionRelay.openContextMenu(folderContextMenuItems(), point, cardID)
            },
            onOpenMoreMenu: {
                highlight.notePress(id: cardID)
                toggleAnchorMenu?(folderContextMenuItems(), moreMenuAnchor, cardID)
            },
            onAccessibilityActivateMoreMenu: {
                toggleAnchorMenu?(folderContextMenuItems(), moreMenuAnchor, cardID)
            },
            action: {
                PointerHoverSession.resyncHoverForMenuRelay(
                    on: layerContext.layer,
                    in: interfaceLayers
                )
                highlight.notePress(id: cardID)
                actionRelay.onOpen(folder)
            },
            onAccessibilityActivate: {
                actionRelay.onOpen(folder)
            }
        ) {
            LibraryOverviewCardContent(title: folder.folderTitle) {
                LibraryCoverWithBadge(
                    coverPath: folder.coverPath,
                    coverRevision: folder.coverRevision,
                    badgeText: libraryVideoAndSubtitleCountText(
                        videoCount: folder.episodeCount,
                        subtitleCount: folder.subtitleCount
                    )
                )
            }
        }
        .accessibilityLabel(folder.folderTitle)
    }

    private func folderContextMenuItems() -> [LibraryCardContextMenuItem] {
        guard let actions = actionRelay.handlers else { return [] }
        return Self.contextMenuItems(
            for: folder,
            hasPlaybackHistory: actions.hasFolderPlaybackHistory(folder.folderPath),
            actions: actions
        )
    }

    static func contextMenuItems(
        for folder: CompleteLibraryFolderSummaryPresentation,
        hasPlaybackHistory: Bool = false,
        actions: LibraryCardActionHandlers,
        includesPlaybackAction: Bool = true,
        includesOpenFolder: Bool = true,
        includesViewInFile: Bool = true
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
        if includesOpenFolder && !folder.folderPath.isRemoteMediaPath {
            items.append(
                LibraryCardContextMenuItem(title: L("library.open_folder"), icon: .finder) {
                    actions.revealFile(folder.folderPath)
                }
            )
        }
        if includesViewInFile {
            items.append(
                LibraryCardContextMenuItem(title: L("library.view_in_file"), icon: .folder) {
                    actions.viewFolderInFile(folder.folderPath)
                }
            )
        }
        items.append(contentsOf: [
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
                    message: L("library.empty")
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
