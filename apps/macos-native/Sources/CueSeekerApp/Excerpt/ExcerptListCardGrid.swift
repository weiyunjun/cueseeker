import CoreGraphics
import CueSeekerCore
import SwiftUI

/// The one Excerpt list card grid. The Excerpt page, both Recent interfaces and
/// the Command Panel show the same card with the same menu, so they all come
/// through here instead of each building their own.
struct ExcerptListCardGrid: View {
    @EnvironmentObject private var appState: AppCoordinator
    @EnvironmentObject private var localization: AppLocalizationStore
    @Environment(\.interfaceLayerContext) private var layerContext
    /// Set when the page already hosts the menu at its own root. The grid then
    /// uses that host, so the menu covers the whole page instead of only the
    /// grid it was opened from.
    @Environment(\.libraryCardContextMenuOpen) private var pageContextMenuOpen
    let summaries: [ExcerptListSummary]
    @ObservedObject var highlight: CardHighlightModel
    var groupsByRecentSection: Bool = false
    var onPlay: ((ExcerptListSummary) -> Void)? = nil
    let onOpen: (ExcerptListSummary) -> Void

    private var sections: [(section: RecentTimeSection, items: [ExcerptListSummary])] {
        RecentTimeSection.group(summaries, timestamp: \.list.recentPlayedAt)
    }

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
        let grouped = groupsByRecentSection ? sections : []
        let orderedSummaries = groupsByRecentSection ? grouped.flatMap(\.items) : summaries
        let gridSections: [LibraryGridSection]? = groupsByRecentSection
            ? grouped.map { LibraryGridSection(id: $0.section.rawValue, title: $0.section.localizedTitle, itemCount: $0.items.count) }
            : nil

        return LibraryOverviewGrid(
            items: orderedSummaries,
            sections: gridSections,
            pinnedCardID: highlight.selectedID,
            itemTitle: \.list.name
        ) { summary in
            let cardID = String(summary.id)
            let onViewInExcerpt: (() -> Void)? = (groupsByRecentSection && layerContext.layer == .workbenchPage)
                ? { appState.openRecentExcerptListInExcerpt(id: summary.id) }
                : nil
            ExcerptListCard(
                summary: summary,
                highlight: highlight,
                isSelected: highlight.isSelected(cardID),
                onOpen: { onOpen(summary) },
                onPlay: { (onPlay ?? onOpen)(summary) },
                onViewInExcerpt: onViewInExcerpt,
                onEdit: { appState.excerpt.presentEditExcerptListEditor(summary.list) },
                onDelete: { requestDeletion(of: summary) },
                openContextMenu: openContextMenu
            )
            .id(cardID)
        }
        .workbenchMediaGridAccessibility(
            rangeID: groupsByRecentSection ? "workbench.recent.excerpts" : "workbench.excerpt.lists",
            highlight: highlight,
            orderedCardIDs: orderedSummaries.map { String($0.id) },
            sectionItemCounts: gridSections?.map(\.itemCount)
        )
    }

    private func requestDeletion(of summary: ExcerptListSummary) {
        appState.confirmation.session = WorkbenchConfirmationSession(
            title: L("excerpt.delete_list"),
            message: L("excerpt.delete_list.message", summary.list.name),
            destructiveTitle: L("excerpt.delete"),
            cancelTitle: L("common.cancel"),
            onDestructive: {
                if appState.deleteExcerptList(id: summary.id) {
                    appState.confirmation.session = nil
                }
            },
            onCancel: {
                appState.confirmation.session = nil
            }
        )
    }

    static func contextMenuItems(
        for summary: ExcerptListSummary,
        onPlay: @escaping () -> Void,
        onViewInExcerpt: (() -> Void)?,
        onEdit: @escaping () -> Void,
        onDelete: @escaping () -> Void
    ) -> [LibraryCardContextMenuItem] {
        var items: [LibraryCardContextMenuItem] = [
            LibraryCardContextMenuItem(
                title: summary.canResumePlayback ? L("library.resume") : L("library.play"),
                icon: .play,
                iconWeight: .fill,
                isEnabled: summary.cueCount > 0,
                action: onPlay
            )
        ]
        if let onViewInExcerpt {
            items.append(
                LibraryCardContextMenuItem(
                    title: L("excerpt.view_in_excerpt"),
                    icon: .bookmarkSimple,
                    action: onViewInExcerpt
                )
            )
        }
        items.append(contentsOf: [
            .divider(),
            LibraryCardContextMenuItem(
                title: L("excerpt.edit_list"),
                icon: .pencilSimple,
                action: onEdit
            ),
            .divider(),
            LibraryCardContextMenuItem(
                title: L("excerpt.delete_list"),
                icon: .trash,
                isDestructive: true,
                action: onDelete
            ),
        ])
        return items
    }
}

private struct ExcerptListCard: View {
    @EnvironmentObject private var localization: AppLocalizationStore
    @Environment(\.interfaceLayers) private var interfaceLayers
    @Environment(\.interfaceLayerContext) private var layerContext
    @Environment(\.libraryCardContextMenuToggleAnchor) private var toggleAnchorMenu
    @Environment(\.libraryCardContextMenuAnchorOwner) private var anchorMenuOwnerID
    let summary: ExcerptListSummary
    let highlight: CardHighlightModel
    let isSelected: Bool
    let onOpen: () -> Void
    let onPlay: () -> Void
    let onViewInExcerpt: (() -> Void)?
    let onEdit: () -> Void
    let onDelete: () -> Void
    let openContextMenu: ([LibraryCardContextMenuItem], CGPoint, String) -> Void

    @State private var moreMenuAnchor = MenuAnchorHandle()

    private var cardID: String {
        String(summary.id)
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
                LibraryOverviewCardContent(
                    title: summary.list.name,
                    description: summary.list.description
                ) {
                    cover(isMoreButtonVisible: isPointerHovered || isMoreMenuOpen)
                }
            }
            .accessibilityLabel(summary.list.name)
        }
    }

    private func cover(isMoreButtonVisible: Bool) -> some View {
        LibraryCoverFrame(clipsToCornerRadius: false) {
            ExcerptListCoverView(coverPath: summary.list.coverPath) {
                LibraryCoverBadge(
                    text: summary.cueCount == 1
                        ? L("excerpt.cue_count.one")
                        : L("excerpt.cue_count.other", summary.cueCount)
                )
            }
            .allowsHitTesting(false)
        }
        .libraryCoverMoreOverlay(
            isVisible: isMoreButtonVisible, isOpen: isMoreMenuOpen, isCardSelected: isSelected,
            accessibilityNodeID: AccessibilityNodeID.workbenchMediaCardMore(cardID),
            anchor: moreMenuAnchor,
            onHoverChange: { highlight.noteActionButtonHover($0, id: cardID) },
            onAccessibilityActivate: { toggleAnchorMenu?(contextMenuItems, moreMenuAnchor, cardID) },
            action: { highlight.notePress(id: cardID); toggleAnchorMenu?(contextMenuItems, moreMenuAnchor, cardID) }
        )
    }

    private var contextMenuItems: [LibraryCardContextMenuItem] {
        ExcerptListCardGrid.contextMenuItems(
            for: summary,
            onPlay: onPlay,
            onViewInExcerpt: onViewInExcerpt,
            onEdit: onEdit,
            onDelete: onDelete
        )
    }
}
