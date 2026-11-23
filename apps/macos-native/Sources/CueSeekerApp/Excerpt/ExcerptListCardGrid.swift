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
    @Environment(\.interfaceLayerContext) private var layerContext
    @Environment(\.isWorkbenchSidebarVisible) private var isWorkbenchSidebarVisible
    @Environment(\.mediaCardGridContainerWidth) private var containerWidth
    @Environment(\.workbenchScrollProxy) private var scrollProxy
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

    @ViewBuilder
    private func grid(
        openContextMenu: @escaping ([LibraryCardContextMenuItem], CGPoint, String) -> Void
    ) -> some View {
        let isWorkbench = layerContext.layer == .workbenchPage && !highlight.keepsCurrentWhenPointerLeaves
        let columnCount = LibraryOverviewGrid<EmptyCollection<ExcerptListSummary>, EmptyView>.resolvedColumnCount(
            containerWidth: containerWidth,
            isWorkbenchPage: isWorkbench,
            isSidebarVisible: isWorkbenchSidebarVisible
        )
        let gridDescriptor: WorkbenchMediaGridDescriptor = {
            if groupsByRecentSection {
                let grouped = sections
                return WorkbenchMediaGridDescriptor(
                    items: grouped.flatMap { $0.items.map { .init(cardID: String($0.id), isAvailable: true) } },
                    columnCount: columnCount,
                    sectionItemCounts: grouped.map { $0.items.count }
                )
            }
            return WorkbenchMediaGridDescriptor(
                items: summaries.map { .init(cardID: String($0.id), isAvailable: true) },
                columnCount: columnCount
            )
        }()
        let rangeID = groupsByRecentSection ? "workbench.recent.excerpts" : "workbench.excerpt.lists"
        let revealCard: (_ nodeID: String, _ forward: Bool) -> Void = { nodeID, forward in
            if let cardID = AccessibilityNodeID.workbenchMediaCardID(from: nodeID) {
                scrollProxy?.scrollTo(cardID, anchor: forward ? .bottom : .top)
            }
        }
        if groupsByRecentSection {
            VStack(
                alignment: .leading,
                spacing: WorkbenchControlMetrics.redesignSpacing3
            ) {
                ForEach(sections, id: \.section) { group in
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
            .workbenchAccessibilityFocusRange(
                id: rangeID,
                source: isWorkbench ? .grid(gridDescriptor) : .slots([]),
                reveal: revealCard
            )
            .onPreferenceChange(LibraryItemFramePreferenceKey.self) { frames in
                guard itemFrameCoordinateSpace != nil else {
                    return
                }
                onItemFramesChange(frames)
            }
        } else {
            sectionGrid(summaries: summaries, openContextMenu: openContextMenu)
                .workbenchAccessibilityFocusRange(
                    id: rangeID,
                    source: isWorkbench ? .grid(gridDescriptor) : .slots([]),
                    reveal: revealCard
                )
                .onPreferenceChange(LibraryItemFramePreferenceKey.self) { frames in
                    guard itemFrameCoordinateSpace != nil else {
                        return
                    }
                    onItemFramesChange(frames)
                }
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
            .background {
                if let itemFrameCoordinateSpace {
                    GeometryReader { proxy in
                        Color.clear.preference(
                            key: LibraryItemFramePreferenceKey.self,
                            value: [
                                String(summary.id): proxy.frame(
                                    in: .named(itemFrameCoordinateSpace)
                                )
                            ]
                        )
                    }
                }
            }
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
        WorkbenchAccessibilityReader { accessibility in
            let isWorkbench = layerContext.layer == .workbenchPage && !highlight.keepsCurrentWhenPointerLeaves
            let isCommandPanel = layerContext.layer == .commandPanel
            let _ = isWorkbench ? highlight.syncSelectedDuringRender(accessibility?.focusedWorkbenchSelectedCardID) : ()
            let _ = isCommandPanel
                ? syncAccessibilityAction(accessibility, layer: layerContext.layer)
                : ()
            let isCardFocused = isCommandPanel && accessibility?.isPlaybackFocused(.commandPanelRecentCard(cardID)) == true
            let isActionFocused = isCommandPanel && accessibility?.isPlaybackFocused(.commandPanelRecentCardActionButton(cardID)) == true

            LibraryOverviewCardSurface(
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
