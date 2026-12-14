import CoreGraphics
import CueSeekerCore
import SwiftUI

@MainActor
private final class ExcerptListCardActionRelay {
    weak var appState: AppCoordinator?
    var onOpen: (ExcerptListSummary) -> Void = { _ in }
    var onPlay: (ExcerptListSummary) -> Void = { _ in }
    var openContextMenu: ([LibraryCardContextMenuItem], CGPoint, String) -> Void = { _, _, _ in }
}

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
    @State private var actionRelay = ExcerptListCardActionRelay()

    private var sections: [(section: RecentTimeSection, items: [ExcerptListSummary])] {
        RecentTimeSection.group(summaries, timestamp: \.list.recentPlayedAt)
    }

    var body: some View {
        Group {
            if layerContext.layer != .workbenchPage {
                grid(openContextMenu: { _, _, _ in })
            } else if let pageContextMenuOpen {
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
            actionRelay.appState = appState
            actionRelay.onOpen = onOpen
            actionRelay.onPlay = onPlay ?? onOpen
            actionRelay.openContextMenu = openContextMenu
        }()
        let grouped = groupsByRecentSection ? sections : []
        let orderedSummaries = groupsByRecentSection ? grouped.flatMap(\.items) : summaries
        let gridSections: [LibraryGridSection]? = groupsByRecentSection
            ? grouped.map { LibraryGridSection(id: $0.section.rawValue, title: $0.section.localizedTitle, itemCount: $0.items.count) }
            : nil
        let showsViewInExcerpt = groupsByRecentSection && layerContext.layer == .workbenchPage

        return LibraryOverviewGrid(
            items: orderedSummaries,
            sections: gridSections,
            pinnedCardID: highlight.selectedID,
            itemTitle: \.list.name
        ) { summary in
            let cardID = String(summary.id)
            ExcerptListCard(
                summary: summary,
                language: localization.language,
                highlight: highlight,
                isSelected: highlight.isSelected(cardID),
                showsViewInExcerpt: showsViewInExcerpt,
                actionRelay: actionRelay
            )
            .equatable()
            .id(cardID)
        }
        .workbenchMediaGridAccessibility(
            rangeID: groupsByRecentSection ? "workbench.recent.excerpts" : "workbench.excerpt.lists",
            highlight: highlight,
            orderedCardIDs: orderedSummaries.map { String($0.id) },
            sectionItemCounts: gridSections?.map(\.itemCount)
        )
    }

    @MainActor
    static func menuItems(
        for summary: ExcerptListSummary,
        includesPlaybackAction: Bool = true,
        includesShortcutActions: Bool = false,
        onPlay: @escaping () -> Void = {},
        onViewInExcerpt: (() -> Void)? = nil,
        onEdit: @escaping () -> Void,
        onDelete: @escaping () -> Void
    ) -> [LibraryCardContextMenuItem] {
        var items: [LibraryCardContextMenuItem] = []
        if includesPlaybackAction {
            items.append(
                LibraryCardContextMenuItem(
                    title: summary.canResumePlayback ? L("library.resume") : L("library.play"),
                    icon: .play,
                    iconWeight: .fill,
                    isEnabled: summary.cueCount > 0,
                    action: onPlay
                )
            )
            if let onViewInExcerpt {
                items.append(
                    LibraryCardContextMenuItem(
                        title: L("excerpt.view_in_excerpt"),
                        icon: .bookmarkSimple,
                        action: onViewInExcerpt
                    )
                )
            }
            items.append(.divider())
        }
        items.append(contentsOf: [
            LibraryCardContextMenuItem(
                title: L("excerpt.edit_list"),
                icon: .pencilSimple,
                shortcutAction: includesShortcutActions ? .editExcerptList : nil,
                action: onEdit
            ),
            .divider(),
            LibraryCardContextMenuItem(
                id: "excerpt.delete_list",
                title: L("excerpt.delete_list"),
                icon: .trash,
                isDestructive: true,
                action: onDelete
            ),
        ])
        return items
    }
}

private struct ExcerptListCard: View, Equatable {
    @Environment(\.interfaceLayers) private var interfaceLayers
    @Environment(\.interfaceLayerContext) private var layerContext
    @Environment(\.libraryCardContextMenuToggleAnchor) private var toggleAnchorMenu
    @Environment(\.libraryCardContextMenuAnchorOwner) private var anchorMenuOwnerID
    let summary: ExcerptListSummary
    let language: AppLanguage
    let highlight: CardHighlightModel
    let isSelected: Bool
    let showsViewInExcerpt: Bool
    let actionRelay: ExcerptListCardActionRelay

    @State private var moreMenuAnchor = MenuAnchorHandle()

    static func == (lhs: ExcerptListCard, rhs: ExcerptListCard) -> Bool {
        lhs.summary == rhs.summary
            && lhs.language == rhs.language
            && lhs.isSelected == rhs.isSelected
            && lhs.showsViewInExcerpt == rhs.showsViewInExcerpt
            && lhs.highlight === rhs.highlight
            && lhs.actionRelay === rhs.actionRelay
    }

    private var cardID: String {
        String(summary.id)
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
                actionRelay.onOpen(summary)
            },
            onAccessibilityActivate: {
                actionRelay.onOpen(summary)
            }
        ) {
            LibraryOverviewCardContent(
                title: summary.list.name,
                description: summary.list.description
            ) {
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
            }
        }
        .accessibilityLabel(summary.list.name)
    }

    private var contextMenuItems: [LibraryCardContextMenuItem] {
        ExcerptListCardGrid.menuItems(
            for: summary,
            includesPlaybackAction: true,
            includesShortcutActions: false,
            onPlay: { actionRelay.onPlay(summary) },
            onViewInExcerpt: showsViewInExcerpt
                ? { actionRelay.appState?.openRecentExcerptListInExcerpt(id: summary.id) }
                : nil,
            onEdit: { actionRelay.appState?.excerpt.presentEditExcerptListEditor(summary.list) },
            onDelete: { actionRelay.appState?.requestExcerptListDeletion(of: summary) }
        )
    }
}
