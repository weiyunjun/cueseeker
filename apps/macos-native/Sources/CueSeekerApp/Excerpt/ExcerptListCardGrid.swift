import CoreGraphics
import CueSeekerCore
import SwiftUI

/// The one Excerpt list card grid. The Excerpt page, both Recent interfaces and
/// the Command Panel show the same card with the same menu, so they all come
/// through here instead of each building their own.
struct ExcerptListCardGrid: View {
    @EnvironmentObject private var appState: AppCoordinator
    @EnvironmentObject private var localization: AppLocalizationStore
    /// Set when the page already hosts the menu at its own root. The grid then
    /// uses that host, so the menu covers the whole page instead of only the
    /// grid it was opened from.
    @Environment(\.libraryCardContextMenuOpen) private var pageContextMenuOpen
    let summaries: [ExcerptListSummary]
    @ObservedObject var highlight: CardHighlightModel
    var groupsByRecentSection: Bool = false
    var itemFrameCoordinateSpace: String? = nil
    var onItemFramesChange: ([String: CGRect]) -> Void = { _ in }
    let onOpen: (ExcerptListSummary) -> Void

    private var sections: [(section: RecentTimeSection, items: [ExcerptListSummary])] {
        RecentTimeSection.group(summaries, timestamp: \.list.recentPlayedAt)
    }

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
        let grouped = groupsByRecentSection ? sections : []
        let orderedCardIDs = groupsByRecentSection
            ? grouped.flatMap { $0.items.map { String($0.id) } }
            : summaries.map { String($0.id) }

        return Group {
            if groupsByRecentSection {
                VStack(
                    alignment: .leading,
                    spacing: WorkbenchControlMetrics.redesignSpacing3
                ) {
                    ForEach(grouped, id: \.section) { group in
                        VStack(
                            alignment: .leading,
                            spacing: WorkbenchControlMetrics.redesignSpacing3
                        ) {
                            RecentSectionTitleView(title: group.section.localizedTitle)
                            sectionGrid(
                                summaries: group.items,
                                openContextMenu: openContextMenu
                            )
                        }
                    }
                }
            } else {
                sectionGrid(summaries: summaries, openContextMenu: openContextMenu)
            }
        }
        .workbenchMediaGridAccessibility(
            rangeID: groupsByRecentSection ? "workbench.recent.excerpts" : "workbench.excerpt.lists",
            highlight: highlight,
            orderedCardIDs: orderedCardIDs,
            sectionItemCounts: groupsByRecentSection ? grouped.map { $0.items.count } : nil
        )
        .onPreferenceChange(LibraryItemFramePreferenceKey.self) { frames in
            guard itemFrameCoordinateSpace != nil else {
                return
            }
            onItemFramesChange(frames)
        }
    }

    private func sectionGrid(
        summaries: [ExcerptListSummary],
        openContextMenu: @escaping ([LibraryCardContextMenuItem], CGPoint, String) -> Void
    ) -> some View {
        LibraryOverviewGrid(items: summaries, itemTitle: \.list.name) { summary in
            let cardID = String(summary.id)
            ExcerptListCard(
                summary: summary,
                highlight: highlight,
                isSelected: highlight.isSelected(cardID),
                isHovered: highlight.isHovered(cardID),
                onOpen: { onOpen(summary) },
                onEdit: { appState.excerpt.presentEditExcerptListEditor(summary.list) },
                onDelete: { requestDeletion(of: summary) },
                openContextMenu: openContextMenu
            )
            .libraryItemFrameReporter(id: String(summary.id), in: itemFrameCoordinateSpace)
            .id(String(summary.id))
        }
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
}

private struct ExcerptListCard: View {
    @EnvironmentObject private var localization: AppLocalizationStore
    @Environment(\.interfaceLayers) private var interfaceLayers
    @Environment(\.interfaceLayerContext) private var layerContext
    @Environment(\.libraryCardContextMenuToggleAnchor) private var toggleAnchorMenu
    @Environment(\.libraryCardContextMenuAnchorOwner) private var anchorMenuOwnerID
    let summary: ExcerptListSummary
    @ObservedObject var highlight: CardHighlightModel
    let isSelected: Bool
    let isHovered: Bool
    let onOpen: () -> Void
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

    private var isMoreButtonVisible: Bool {
        highlight.isPointerHovered(cardID) || isMoreMenuOpen
    }

    var body: some View {
        if layerContext.layer == .workbenchPage && !highlight.keepsCurrentWhenPointerLeaves {
            cardView(accessibility: nil)
        } else {
            WorkbenchAccessibilityReader { accessibility in
                cardView(accessibility: accessibility)
            }
        }
    }

    private func cardView(accessibility: WorkbenchAccessibilityCoordinator?) -> some View {
        let isWorkbench = layerContext.layer == .workbenchPage && !highlight.keepsCurrentWhenPointerLeaves
        let isCommandPanel = layerContext.layer == .commandPanel
        let _ = isCommandPanel
            ? syncAccessibilityAction(accessibility, layer: layerContext.layer)
            : ()
        let isCardFocused = isCommandPanel && accessibility?.isPlaybackFocused(.commandPanelRecentCard(cardID)) == true
        let isActionFocused = isCommandPanel && accessibility?.isPlaybackFocused(.commandPanelRecentCardActionButton(cardID)) == true

        return LibraryOverviewCardSurface(
            isSelected: highlight.isSelected(cardID),
            isHovered: highlight.isHovered(cardID),
            isFocused: isCardFocused,
            animatesHover: highlight.animatesHoverBackground,
            accessibilityNodeID: isWorkbench ? AccessibilityNodeID.workbenchMediaCard(cardID) : nil,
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
                cover(isWorkbench: isWorkbench, isActionFocused: isActionFocused)
            }
        }
        .workbenchAccessibilityRevealContainer()
        .onPointerHover { highlight.noteHover($0, id: cardID) }
        .libraryCardContextMenuTrigger(
            isEnabled: true,
            ownerID: cardID,
            items: { contextMenuItems },
            openContextMenu: { items, point, ownerID in
                highlight.notePress(id: cardID)
                openContextMenu(items, point, ownerID)
            }
        )
        .onAppear {
            guard isCommandPanel else { return }
            syncAccessibilityAction(accessibility, layer: layerContext.layer)
        }
        .onDisappear {
            guard let scope = accessibilityActionScope(for: layerContext.layer) else {
                return
            }
            accessibility?.unregisterCardAction(
                scope: scope,
                id: cardID,
                ownerToken: ObjectIdentifier(moreMenuAnchor)
            )
        }
        .accessibilityLabel(summary.list.name)
    }

    private func accessibilityActionScope(for layer: InterfaceLayer) -> AccessibilityActionScope? {
        switch layer {
        case .commandPanel:
            return .commandPanelCard
        default:
            return nil
        }
    }

    private func syncAccessibilityAction(
        _ accessibility: WorkbenchAccessibilityCoordinator?,
        layer: InterfaceLayer
    ) {
        guard let scope = accessibilityActionScope(for: layer) else {
            return
        }
        let anchor = moreMenuAnchor
        let id = cardID
        let toggle = toggleAnchorMenu
        accessibility?.registerCardAction(
            scope: scope,
            id: id,
            ownerToken: ObjectIdentifier(anchor)
        ) {
            toggle?(contextMenuItems, anchor, id)
        }
    }

    private func cover(isWorkbench: Bool, isActionFocused: Bool) -> some View {
        LibraryCoverFrame {
            ZStack(alignment: .bottomLeading) {
                ExcerptListCoverView(coverPath: summary.list.coverPath) {
                    LibraryCoverBadge(
                        text: summary.cueCount == 1
                            ? L("excerpt.cue_count.one")
                            : L("excerpt.cue_count.other", summary.cueCount)
                    )
                }
                .allowsHitTesting(false)

                LibraryCoverMoreButton(
                    isVisible: isMoreButtonVisible || isActionFocused,
                    isOpen: isMoreMenuOpen,
                    isFocused: isActionFocused,
                    accessibilityNodeID: isWorkbench ? AccessibilityNodeID.workbenchMediaCardMore(cardID) : nil,
                    anchor: moreMenuAnchor,
                    onHoverChange: { isButtonHovered in
                        highlight.noteActionButtonHover(isButtonHovered, id: cardID)
                    },
                    onAccessibilityActivate: {
                        toggleAnchorMenu?(contextMenuItems, moreMenuAnchor, cardID)
                    },
                    action: {
                        highlight.notePress(id: cardID)
                        toggleAnchorMenu?(contextMenuItems, moreMenuAnchor, cardID)
                    }
                )
            }
        }
    }

    private var contextMenuItems: [LibraryCardContextMenuItem] {
        [
            LibraryCardContextMenuItem(
                title: L("excerpt.edit_list"),
                icon: .pencilSimple,
                action: onEdit
            ),
            LibraryCardContextMenuItem(
                title: L("excerpt.delete_list"),
                icon: .trash,
                action: onDelete
            ),
        ]
    }
}
