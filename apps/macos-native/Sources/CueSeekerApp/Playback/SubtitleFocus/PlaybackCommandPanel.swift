import AppKit
import CueSeekerCore
import SwiftUI

struct PlaybackCommandPanel: View {
    // Observed so the copy below is re-read when the language changes.
    @EnvironmentObject private var localization: AppLocalizationStore
    @EnvironmentObject private var pointerVisibility:
        PlaybackPointerVisibilityStore
    @Environment(\.displayScale) private var displayScale
    let appState: AppCoordinator
    @ObservedObject var playback: PlaybackStore
    let indexingStore: IndexingStore
    let searchStore: SearchStore
    let libraryStore: LibraryStore
    let excerptStore: ExcerptStore
    @State private var transitionTracker = SurfacePresentationTransitionTracker<PlaybackCommandPanelPage>()
    @State private var asyncPreparedPageRevision: UInt64 = 0

    private func activePage(
        for presentation: PlaybackCommandPanelPresentation
    ) -> PlaybackCommandPanelPage {
        _ = asyncPreparedPageRevision
        return transitionTracker.resolvedDestination(
            for: presentation.page,
            isReady: playback.isPlaybackCommandPanelPageReadyForPresentation
        ) ?? .root
    }

    var body: some View {
        GeometryReader { proxy in
            let panelSize = WorkbenchControlMetrics.commandPanelSize(in: proxy.size)
            ZStack {
                WorkbenchRedesignColors.commandPanelScrim

                if playback.commandPanelPresentation != nil {
                    TitlebarBackgroundView(
                        backgroundColor: Color.clear
                    )
                    .frame(height: WorkbenchControlMetrics.redesignAppTopbarHeight)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }

                if let presentation = playback.commandPanelPresentation {
                    panelOverlay(presentation: presentation, panelSize: panelSize)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .contentShape(Rectangle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            schedulePagePreparationIfNeeded(
                for: playback.commandPanelPresentation?.page
            )
        }
        .onChange(of: playback.commandPanelPresentation?.page) { newPage in
            schedulePagePreparationIfNeeded(for: newPage)
        }
        .onDisappear {
            transitionTracker.reset()
        }
    }

    @ViewBuilder
    private func panelOverlay(
        presentation: PlaybackCommandPanelPresentation,
        panelSize: CGSize
    ) -> some View {
        let presentedPage = activePage(for: presentation)
        let panelShape = RoundedRectangle(
            cornerRadius: PlaybackCommandPanelMetrics.cornerRadius,
            style: .circular
        )
        panelPageContent(
            for: presentedPage,
            presentation: presentation
        )
        .frame(width: panelSize.width, height: panelSize.height)
        // The panel reuses grids written for the workbench page.
        // They must answer for this layer, not for the page the
        // panel is covering.
        .interfaceLayer(.commandPanel)
        .environment(\.workbenchAccessibilityScope, .commandPanel(presentedPage))
        .environment(\.workbenchMediaAccessibilitySelectHandler) { cardID in
            playback.selectPlaybackCommandPanelRecentCardFromAccessibility(cardID)
        }
        .background(WorkbenchRedesignColors.bgDialog)
        .clipShape(panelShape)
        .overlay(
            panelShape
                .strokeBorder(
                    WorkbenchRedesignColors.dialogEdgeHighlight,
                    lineWidth: 1
                )
                .allowsHitTesting(false)
        )
        // One device pixel wide, left showing strictly outside the
        // circular panel shape so it never overlaps the panel or
        // its translucent interior edge highlight.
        .background(
            panelShape
                .inset(by: -1 / displayScale)
                .fill(WorkbenchRedesignColors.dialogOutline)
                .clipShape(
                    WorkbenchExteriorClipShape(
                        cornerRadius: PlaybackCommandPanelMetrics.cornerRadius,
                        outset: 1 / displayScale + 1,
                        cornerStyle: .circular
                    ),
                    style: FillStyle(eoFill: true)
                )
        )
        .shadowToken(
            WorkbenchRedesignColors.shadowDialog,
            cornerRadius: PlaybackCommandPanelMetrics.cornerRadius
        )
        .playbackFooterPopovers(surface: .commandPanel)
    }

    @ViewBuilder
    private func panelPageContent(
        for presentedPage: PlaybackCommandPanelPage,
        presentation: PlaybackCommandPanelPresentation
    ) -> some View {
        switch presentedPage {
        case .root:
            PlaybackCommandPanelRoot(
                presentation: presentation,
                searchStore: searchStore,
                allowsHover: pointerVisibility.isVisible,
                onSelect: {
                    playback
                        .selectPlaybackCommandPanelItem(at: $0)
                },
                query: Binding(
                    get: { presentation.query },
                    set: {
                        appState
                            .updatePlaybackCommandPanelQuery($0)
                    }
                ),
                onSubmitSearch: {
                    appState
                        .submitPlaybackCommandPanelSearch()
                },
                onPasteCurrentCue: {
                    appState
                        .pastePlaybackCommandPanelCurrentCue()
                },
                onOpenPage: {
                    appState.presentPlaybackCommandPanelPage($0)
                },
                onReturnToWorkbench: {
                    appState.returnToWorkbenchFromPlaybackCommandPanel()
                },
                onExitCueSeeker: {
                    appState.exitCueSeekerFromPlaybackCommandPanel()
                },
                onClose: {
                    _ = playback.dismissPlaybackCommandPanelFromUser()
                },
                onOpenSelectedItem: openSelectedItem,
                onAccessibilitySelectOption: {
                    playback
                        .selectPlaybackCommandPanelRootOptionFromAccessibility(
                            $0
                        )
                }
            )
        case .searchResults:
            PlaybackCommandPanelSearchResults(
                presentation: presentation,
                searchStore: searchStore,
                heldPage: playback.commandPanelHeldPage,
                inheritedSearchTotalCount:
                    playback.commandPanelInheritedSearchTotalCount,
                windowStore:
                    playback.commandPanelSearchWindow,
                keyboardNavigationRequest:
                    playback.commandPanelSearchKeyboardNavigationRequest,
                onBack: {
                    appState.returnPlaybackCommandPanelToRoot()
                },
                onApplyFacetFilter:
                    appState.applySearchFacetFilter,
                onUpdateSortOrder:
                    appState.updateSearchSortOrder,
                onCommitSelection: {
                    playback
                        .commitPlaybackCommandPanelSearchReelSelection(
                            $0
                        )
                },
                onCopySelectedText:
                    playback.copyPlaybackSelectedText,
                onSearchSelectedText:
                    appState.searchPlaybackSelectedText,
                onRequestAction: { action in
                    _ = appState
                        .requestPlaybackCommandPanelSearchAction(
                            action
                        )
                }
            )
        case .recentVideos:
            PlaybackCommandPanelRecentVideos(
                selection: playback.commandPanelRecentCardSelection,
                libraryStore: libraryStore,
                indexingStore: indexingStore,
                heldPage: playback.commandPanelHeldPage,
                onGoToFile: {
                    appState.openFileFromPlaybackCommandPanel()
                },
                onBack: {
                    appState.returnPlaybackCommandPanelToRoot()
                },
                onSynchronize: {
                    playback
                        .synchronizePlaybackCommandPanelSelection()
                },
                onOpen: {
                    appState.openPlaybackCommandPanelRecentVideo(
                        at: $0
                    )
                },
                onOpenSelectedItem: openSelectedItem,
                onMore: {
                    appState.toggleCommandPanelRecentVideoMoreMenu()
                }
            )
        case .recentExcerpts:
            PlaybackCommandPanelRecentExcerpts(
                selection: playback.commandPanelRecentCardSelection,
                excerptStore: excerptStore,
                indexingStore: indexingStore,
                heldPage: playback.commandPanelHeldPage,
                onGoToFile: {
                    appState.openFileFromPlaybackCommandPanel()
                },
                onBack: {
                    appState.returnPlaybackCommandPanelToRoot()
                },
                onSynchronize: {
                    playback
                        .synchronizePlaybackCommandPanelSelection()
                },
                onOpen: {
                    appState.openPlaybackCommandPanelRecentExcerpt(
                        at: $0
                    )
                },
                onOpenSelectedItem: openSelectedItem,
                onMore: {
                    appState.toggleCommandPanelRecentExcerptMoreMenu()
                }
            )
        }
    }

    private func schedulePagePreparationIfNeeded(
        for page: PlaybackCommandPanelPage?
    ) {
        transitionTracker.schedulePreparationIfNeeded(
            for: page,
            domain: "command_panel",
            readyTrigger: "command_panel_ready",
            asyncTrigger: "command_panel_async_prepare",
            diagnosticLabel: { $0?.diagnosticLabel ?? "closed" },
            isReady: playback.isPlaybackCommandPanelPageReadyForPresentation,
            cachedCoverStats: playback.cachedCommandPanelCoverStats,
            prepare: appState.preparePlaybackCommandPanelPageForPresentation,
            onPrepared: {
                asyncPreparedPageRevision &+= 1
            }
        )
    }

    /// The footer's Open button and Return run the same path.
    private func openSelectedItem() {
        _ = appState.openSelectedPlaybackCommandPanelItem()
    }
}

private enum PlaybackCommandPanelMetrics {
    static let cornerRadius =
        WorkbenchControlMetrics.redesignDialogCornerRadius
    static let contentInset =
        WorkbenchControlMetrics.redesignSpacing5
    static let rowHeight =
        WorkbenchControlMetrics.redesignCommandPanelItemHeight
    static let rowRadius =
        WorkbenchControlMetrics.redesignMenuItemRadius
    static let headerHeight =
        WorkbenchControlMetrics.redesignCommandPanelHeaderHeight
}

private struct PlaybackCommandPanelRoot: View {
    @EnvironmentObject private var localization: AppLocalizationStore
    @Environment(\.workbenchAccessibility) private var workbenchAccessibility
    let presentation: PlaybackCommandPanelPresentation
    @ObservedObject var searchStore: SearchStore
    let allowsHover: Bool
    let onSelect: (Int) -> Void
    @Binding var query: String
    let onSubmitSearch: () -> Bool
    let onPasteCurrentCue: () -> Bool
    let onOpenPage: (PlaybackCommandPanelPage) -> Bool
    let onReturnToWorkbench: () -> Bool
    let onExitCueSeeker: () -> Bool
    let onClose: () -> Void
    let onOpenSelectedItem: () -> Void
    let onAccessibilitySelectOption: (Int) -> Void

    var body: some View {
        VStack(spacing: 0) {
            WorkbenchSearchField(
                placeholder: L("playback.command_panel.search_placeholder"),
                text: $query,
                autofocus: true,
                selectsAllOnAutofocus: true,
                accessibilityNodeID: AccessibilityNodeID.commandPanelSearchField,
                clearAccessibilityNodeID: AccessibilityNodeID.commandPanelSearchClear,
                onSubmit: {
                    guard workbenchAccessibility?.isPlaybackActive != true else { return }
                    onOpenSelectedItem()
                }
            )
            .environment(\.workbenchAccessibilitySection, 0)
            .padding(.top, PlaybackCommandPanelMetrics.contentInset)
            .padding(.horizontal, PlaybackCommandPanelMetrics.contentInset)
            .padding(.bottom, PlaybackCommandPanelMetrics.contentInset)

            WorkbenchScrollView(
                accessibilityRevealTopInset: 0,
                accessibilityRevealBottomInset: PlaybackCommandPanelMetrics.contentInset
            ) {
                VStack(spacing: 0) {
                    ForEach(
                        Array(presentation.rootOptions.enumerated()),
                        id: \.offset
                    ) { ordinal, option in
                        let isSelected = presentation.selectedOrdinal == ordinal
                        let optionNodeID = AccessibilityNodeID.commandPanelRootOption(ordinal)
                        switch option {
                        case .search:
                            PlaybackCommandPanelRootRow(
                                icon: .magnifyingGlass,
                                title: L("sidebar.search"),
                                detail: query,
                                trailingText: searchResultCountText,
                                isSelected: isSelected,
                                allowsHover: allowsHover,
                                accessibilityNodeID: optionNodeID
                            ) {
                                _ = onSubmitSearch()
                            }
                        case .pasteCurrentCue:
                            PlaybackCommandPanelRootRow(
                                icon: .clipboard,
                                title: L("playback.command_panel.paste_current_cue"),
                                detail: presentation.currentCueText.map(
                                    SearchInputNormalizer.singleLine
                                ),
                                trailingText: nil,
                                isSelected: isSelected,
                                allowsHover: allowsHover,
                                accessibilityNodeID: optionNodeID
                            ) {
                                _ = onPasteCurrentCue()
                            }
                        case .recentVideos:
                            PlaybackCommandPanelRootRow(
                                icon: .video,
                                title: L("sidebar.recent_videos"),
                                detail: nil,
                                trailingText: nil,
                                isSelected: isSelected,
                                allowsHover: allowsHover,
                                accessibilityNodeID: optionNodeID
                            ) {
                                _ = onOpenPage(.recentVideos)
                            }
                        case .recentExcerpts:
                            PlaybackCommandPanelRootRow(
                                icon: .bookmarkSimple,
                                title: L("sidebar.recent_excerpts"),
                                detail: nil,
                                trailingText: nil,
                                isSelected: isSelected,
                                allowsHover: allowsHover,
                                accessibilityNodeID: optionNodeID
                            ) {
                                _ = onOpenPage(.recentExcerpts)
                            }
                        case .returnToWorkbench:
                            PlaybackCommandPanelRootRow(
                                icon: .arrowUUpLeft,
                                title: L("playback.command_panel.return_to_workbench"),
                                detail: nil,
                                trailingText: nil,
                                isSelected: isSelected,
                                allowsHover: allowsHover,
                                accessibilityNodeID: optionNodeID
                            ) {
                                _ = onReturnToWorkbench()
                            }
                        case .exitCueSeeker:
                            PlaybackCommandPanelRootRow(
                                icon: .power,
                                title: L("playback.command_panel.exit_cueseeker"),
                                detail: nil,
                                trailingText: nil,
                                isSelected: isSelected,
                                allowsHover: allowsHover,
                                accessibilityNodeID: optionNodeID
                            ) {
                                _ = onExitCueSeeker()
                            }
                        }
                    }
                }
                .environment(\.workbenchAccessibilitySection, 1)
                .workbenchAccessibilityFocusRange(
                    id: AccessibilityNodeID.commandPanelRootOptionsRange,
                    section: 1,
                    source: .slots(
                        presentation.rootOptions.indices.map(
                            AccessibilityNodeID.commandPanelRootOption
                        )
                    ),
                    onFocusChange: { nodeID in
                        guard let nodeID,
                              let ordinal = AccessibilityNodeID.commandPanelRootOptionOrdinal(from: nodeID)
                        else {
                            return
                        }
                        onAccessibilitySelectOption(ordinal)
                    }
                )
                .padding(.bottom, PlaybackCommandPanelMetrics.contentInset)
                .padding(.horizontal, PlaybackCommandPanelMetrics.contentInset)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            PlaybackCueFooter(
                surface: .commandPanel,
                status: nil,
                actions: [
                    .close(perform: onClose),
                    .primary(
                        id: .open,
                        title: presentation.selectedRootOption == .pasteCurrentCue
                            ? L("menu.edit.paste")
                            : L("playback.open"),
                        perform: onOpenSelectedItem
                    ),
                ]
            )
            .padding(.horizontal, PlaybackCommandPanelMetrics.contentInset)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(WorkbenchRedesignColors.borderDivider)
                    .frame(height: WorkbenchControlMetrics.redesignControlBorderWidth)
                    .allowsHitTesting(false)
            }
        }
    }

    private var searchResultCountText: String? {
        searchStore.exactSearchResultTotalCount(matchingQuery: query)
            .map(schemaWorkbenchResultCountText)
    }
}

private struct PlaybackCommandPanelRootRow: View {
    let icon: AppIcon
    let title: String
    let detail: String?
    let trailingText: String?
    let isSelected: Bool
    let allowsHover: Bool
    let accessibilityNodeID: String
    let action: () -> Void
    @State private var isHovered = false
    @State private var revealBox = AccessibilityRevealContainerBox()

    /// Hover only counts while the pointer is visible, and never stacks on top
    /// of `Select` (`isSelected`).
    private var isHoverActive: Bool {
        allowsHover && isHovered && !isSelected
    }

    private var backgroundFill: Color {
        if isSelected {
            return WorkbenchRedesignColors.menuItemSelectedBg
        }
        if isHoverActive {
            return WorkbenchRedesignColors.bgHover
        }
        return .clear
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: WorkbenchControlMetrics.redesignSpacing3) {
                AppIconImage(icon, size: WorkbenchControlMetrics.redesignControlIconSize)
                    .frame(
                        width: WorkbenchControlMetrics.redesignControlIconSize,
                        height: WorkbenchControlMetrics.redesignControlIconSize
                    )

                if let detail {
                    Text(title)
                        .font(.system(
                            size: WorkbenchControlMetrics.redesignFontSizeBody,
                            weight: .medium
                        ))
                        .fixedSize(horizontal: true, vertical: false)

                    Text(detail)
                        .font(.system(
                            size: WorkbenchControlMetrics.redesignFontSizeBody,
                            weight: .regular
                        ))
                        .foregroundStyle(WorkbenchRedesignColors.textMuted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text(title)
                        .font(.system(
                            size: WorkbenchControlMetrics.redesignFontSizeBody,
                            weight: .medium
                        ))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if let trailingText {
                    Text(trailingText)
                        .font(.system(
                            size: WorkbenchControlMetrics.redesignFontSizeBody,
                            weight: .regular
                        ))
                        .foregroundStyle(WorkbenchRedesignColors.textMuted)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .foregroundStyle(WorkbenchRedesignColors.textPrimary)
            .padding(.horizontal, WorkbenchControlMetrics.redesignSpacing3)
            .frame(
                maxWidth: .infinity,
                minHeight: PlaybackCommandPanelMetrics.rowHeight,
                maxHeight: PlaybackCommandPanelMetrics.rowHeight
            )
            .background {
                RoundedRectangle(
                    cornerRadius: PlaybackCommandPanelMetrics.rowRadius,
                    style: .continuous
                )
                .fill(backgroundFill)
            }
            .background(AccessibilityRevealAnchor(box: revealBox))
            .workbenchControlAccessibility(
                nodeID: accessibilityNodeID,
                cornerRadius: PlaybackCommandPanelMetrics.rowRadius,
                focusRingStyle: .inner,
                onActivate: {
                    action()
                    return true
                }
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(StaticButtonStyle())
        .focusable(false)
        .onPointerHover { isHovered = $0 }
        .onChange(of: isSelected) { selected in
            if selected {
                revealBox.view?.revealAccessibilityInEnclosingScrollView()
            }
        }
    }
}

private struct PlaybackCommandPanelSecondaryHeader<Trailing: View>: View {
    @EnvironmentObject private var localization: AppLocalizationStore
    let title: String
    let onBack: () -> Bool
    let trailing: Trailing

    init(
        title: String,
        onBack: @escaping () -> Bool,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.onBack = onBack
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: WorkbenchControlMetrics.redesignSpacing3) {
            WorkbenchIconButton(
                icon: .arrowLeft,
                group: 0,
                accessibilityNodeID: AccessibilityNodeID.commandPanelBack,
                onAccessibilityActivateResult: onBack,
                action: {
                    _ = onBack()
                }
            )
            .workbenchTooltip(
                scenarioID: "command_panel.header.back",
                label: L("tooltip.command_panel.back"),
                shortcut: .fixed("Esc")
            )
            .accessibilityLabel(L("playback.back"))

            HStack(spacing: 0) {
                WorkbenchSelectableText(
                    title,
                    fullCopyText: title,
                    fontSize: WorkbenchControlMetrics.redesignFontSizeBody,
                    weight: .semibold,
                    color: WorkbenchRedesignColors.textPrimary,
                    lineLimit: 1,
                    truncationMode: .tail,
                    truncationTooltipScenarioID: "truncated.command_panel.secondary_title"
                )

                Spacer(minLength: 0)
            }

            trailing
                .environment(\.workbenchAccessibilityGroup, 1)
        }
        .padding(.horizontal, PlaybackCommandPanelMetrics.contentInset)
        .frame(height: PlaybackCommandPanelMetrics.headerHeight)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(WorkbenchRedesignColors.borderDivider)
                .frame(height: WorkbenchControlMetrics.redesignControlBorderWidth)
                .allowsHitTesting(false)
        }
        .environment(\.workbenchAccessibilitySection, 0)
    }
}

private extension PlaybackCommandPanelSecondaryHeader where Trailing == EmptyView {
    init(
        title: String,
        onBack: @escaping () -> Bool
    ) {
        self.init(
            title: title,
            onBack: onBack,
            trailing: { EmptyView() }
        )
    }
}

private struct PlaybackCommandPanelSearchResults: View {
    let presentation: PlaybackCommandPanelPresentation
    @ObservedObject var searchStore: SearchStore
    let heldPage: PlaybackCommandPanelHeldPage?
    let inheritedSearchTotalCount: PlaybackCommandPanelInheritedSearchTotalCount?
    let windowStore: PlaybackCueResultSessionWindowStore?
    let keyboardNavigationRequest: PlaybackSubtitleFocusKeyboardNavigationRequest?
    let onBack: () -> Bool
    let onApplyFacetFilter: (CueFacetFilter) -> Void
    let onUpdateSortOrder: (SearchSortOrder) -> Void
    let onCommitSelection: (PlaybackVirtualReelSelectionCommit) -> Bool
    let onCopySelectedText: (String) -> Void
    let onSearchSelectedText: (String) -> Void
    let onRequestAction: (PlaybackSubtitleFocusAction) -> Void

    // Observed so the copy below is re-read when the language changes.
    @EnvironmentObject private var localization: AppLocalizationStore
    @EnvironmentObject private var filterDialog: CueFacetFilterDialogCenter
    @EnvironmentObject private var cueGroupPresentation:
        CueGroupPresentationStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var sortOptions: [SchemaWorkbenchSortOption] {
        SearchSortOrder.workbenchSortOptions
    }

    private var selectedSortOptionID: String {
        searchStore.searchSortOrder.rawValue
    }

    private var isFilterDialogOpen: Bool {
        filterDialog.session?.source == .search
    }

    private var filterSelectionCount: Int {
        searchStore.searchFacetFilter.selectedOptionCount(
            emptyDistribution: searchStore.emptySearchFacetDistribution,
            snapshot: searchStore.searchFacetSnapshot
        )
    }

    var body: some View {
        SchemaWorkbenchSortMenuHost(
            sortOptions: sortOptions,
            selectedSortOptionID: selectedSortOptionID,
            onSelectSortOption: selectSortOption,
            isFilterDialogOpen: isFilterDialogOpen
        ) { sortMenu in
            VStack(spacing: 0) {
                PlaybackCommandPanelSecondaryHeader(
                    title: presentation.query,
                    onBack: onBack
                ) {
                    SchemaWorkbenchFilterAndSortControls(
                        filterSelectionCount: filterSelectionCount,
                        isFilterDialogOpen: isFilterDialogOpen,
                        sortTitle: sortMenu.sortTitle,
                        isSortMenuOpen: sortMenu.isSortMenuOpen,
                        filterNodeID: AccessibilityNodeID.commandPanelFilter,
                        sortNodeID: AccessibilityNodeID.commandPanelSort,
                        sortButtonAnchor: sortMenu.sortButtonAnchor,
                        onFilter: {
                            openFilterDialog(dismissSortMenu: sortMenu.dismissSortMenu)
                        },
                        onSort: sortMenu.toggleSortMenu
                    )
                }

                Group {
                    if let windowStore {
                        PlaybackCommandPanelSearchReel(
                            windowStore: windowStore,
                            isSearching: searchStore.isSearching,
                            showsCueGroup: cueGroupPresentation.isEnabled,
                            keyboardNavigationRequest: keyboardNavigationRequest,
                            reducesMotion: reduceMotion,
                            onCommitSelection: onCommitSelection,
                            onCopySelectedText: onCopySelectedText,
                            onSearchSelectedText: onSearchSelectedText
                        )
                    } else if !searchStore.isSearching {
                        WorkbenchEmptyHint(
                            icon: .searchNoResults,
                            message: L("table.search_no_results")
                        )
                        .padding(.horizontal, PlaybackCommandPanelMetrics.contentInset)
                    } else {
                        Color.clear
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                PlaybackCueFooter(
                    surface: .commandPanel,
                    status: resultStatus,
                    actions: (windowStore?.snapshot.totalCount ?? 0) > 0
                        ? PlaybackCueFooterAction.cueActions(
                            playTitle: L("playback.play"),
                            request: onRequestAction
                        )
                        : []
                )
                .padding(.leading, PlaybackSubtitleFocusMetrics.contentInset)
                .padding(.trailing, PlaybackCommandPanelMetrics.contentInset)
                .frame(maxWidth: .infinity)
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(WorkbenchRedesignColors.borderDivider)
                        .frame(height: WorkbenchControlMetrics.redesignControlBorderWidth)
                        .allowsHitTesting(false)
                }
            }
        }
        .onDisappear {
            closeFilterDialog()
        }
    }

    private func openFilterDialog(dismissSortMenu: () -> Void) {
        dismissSortMenu()
        filterDialog.session = CueFacetFilterDialogSession(
            source: .search,
            filter: searchStore.searchFacetFilter,
            apply: { [onApplyFacetFilter] newFilter in
                onApplyFacetFilter(newFilter)
            }
        )
    }

    private func closeFilterDialog() {
        guard filterDialog.session?.source == .search else { return }
        filterDialog.session = nil
    }

    private func selectSortOption(_ optionID: String) {
        guard let order = SearchSortOrder(rawValue: optionID),
              searchStore.searchSortOrder != order
        else {
            return
        }
        onUpdateSortOrder(order)
    }

    private var resultStatus: String? {
        guard let totalCount = PlaybackStore.resolveCommandPanelSearchResultTotalCount(
            matchingQuery: presentation.query,
            searchStore: searchStore,
            heldPage: heldPage,
            inheritedTotalCount: inheritedSearchTotalCount
        ) else {
            return nil
        }
        return PlaybackCueFooterStatus.searchResults(totalCount: totalCount)
    }
}

private struct PlaybackCommandPanelSearchReel: View {
    @EnvironmentObject private var localization: AppLocalizationStore
    @ObservedObject var windowStore: PlaybackCueResultSessionWindowStore
    @Environment(\.interfaceLayers) private var interfaceLayers
    @Environment(\.interfaceLayerContext) private var layerContext
    let isSearching: Bool
    let showsCueGroup: Bool
    let keyboardNavigationRequest: PlaybackSubtitleFocusKeyboardNavigationRequest?
    let reducesMotion: Bool
    let onCommitSelection: (PlaybackVirtualReelSelectionCommit) -> Bool
    let onCopySelectedText: (String) -> Void
    let onSearchSelectedText: (String) -> Void

    var body: some View {
        if windowStore.snapshot.totalCount == 0 {
            if !isSearching {
                WorkbenchEmptyHint(
                    icon: .searchNoResults,
                    message: L("table.search_no_results")
                )
                .padding(.horizontal, PlaybackCommandPanelMetrics.contentInset)
            } else {
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            PlaybackSubtitleFocusReelRepresentable(
                source: .windowStore(windowStore, showsCueGroup: showsCueGroup),
                selectedOrdinal: windowStore.selectedOrdinal,
                keyboardNavigationRequest: keyboardNavigationRequest,
                reducesMotion: reducesMotion,
                isInteractionEnabled: true,
                cancelsWheelMotion: false,
                onCommitSelection: onCommitSelection,
                onCopySelectedText: onCopySelectedText,
                onSearchSelectedText: onSearchSelectedText,
                // A dialog drawn over the panel owns the wheel, even where it lies
                // over the reel; the reel lets it through untouched.
                allowsNativeWheelInput: { [isCovered = layerContext.isCovered] in !isCovered },
                allowsNativeScrollbarInput: { true },
                interfaceLayers: interfaceLayers,
                menuOwner: .commandPanel
            )
            .id("command-search:\(windowStore.reelDatasetID ?? "empty")")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
        }
    }
}

/// The Command Panel's two Recent pages. They differ only in their title, the
/// card grid they show and the count in the footer; grid walking, scrolling and
/// highlight ownership are the same for both, so one page serves them.
private struct PlaybackCommandPanelRecentCards<Grid: View>: View {
    let title: String
    @ObservedObject var selection: PlaybackMediaSelectionStore
    /// In display order, so the panel's ordinal and the card the pointer is on
    /// name the same item.
    let itemIDs: [String]
    let isLoading: Bool
    let emptyIcon: AppEmptyStateIcon
    let emptyMessage: String
    var emptyActionTitle: String? = nil
    var emptyActionIcon: AppIcon? = nil
    var emptyActionNodeID: String? = nil
    var onEmptyAction: (() -> Void)? = nil
    let footerStatus: String?
    let primaryActionTitle: String
    let onBack: () -> Bool
    let onSynchronize: () -> Void
    let onOpenSelectedItem: () -> Void
    let onMore: () -> Void
    @ViewBuilder let grid: (_ highlight: CardHighlightModel) -> Grid

    var body: some View {
        let _ = selection.highlight.syncSelectedDuringRender(selection.selectedItemID)

        VStack(spacing: 0) {
            PlaybackCommandPanelSecondaryHeader(
                title: title,
                onBack: onBack
            )

            Group {
                if itemIDs.isEmpty {
                    if isLoading {
                        Color.clear
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        WorkbenchEmptyHint(
                            icon: emptyIcon,
                            message: emptyMessage,
                            actionTitle: emptyActionTitle,
                            actionIcon: emptyActionIcon,
                            actionNodeID: emptyActionNodeID,
                            action: onEmptyAction
                        )
                        .padding(.horizontal, PlaybackCommandPanelMetrics.contentInset)
                    }
                } else {
                    WorkbenchScrollView(
                        accessibilityRevealTopInset: PlaybackCommandPanelMetrics.contentInset,
                        accessibilityRevealBottomInset: PlaybackCommandPanelMetrics.contentInset
                    ) {
                        grid(selection.highlight)
                            .background(alignment: .topLeading) {
                                PlaybackMediaScrollPositionBridge(
                                    selection: selection,
                                    restoresScrollOffset: false,
                                    horizontalPadding: PlaybackCommandPanelMetrics.contentInset
                                )
                                .frame(width: 0, height: 0)
                            }
                            .padding(
                                .horizontal,
                                PlaybackCommandPanelMetrics.contentInset
                            )
                            .padding(
                                .vertical,
                                PlaybackCommandPanelMetrics.contentInset
                            )
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            PlaybackCueFooter(
                surface: .commandPanel,
                status: isLoading && itemIDs.isEmpty ? nil : footerStatus,
                actions: itemIDs.isEmpty
                    ? []
                    : PlaybackCueFooterAction.mediaActions(
                        playTitle: primaryActionTitle,
                        onPlay: onOpenSelectedItem,
                        onMore: onMore
                    )
            )
            .padding(.leading, PlaybackSubtitleFocusMetrics.contentInset)
            .padding(.trailing, PlaybackCommandPanelMetrics.contentInset)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(WorkbenchRedesignColors.borderDivider)
                    .frame(height: WorkbenchControlMetrics.redesignControlBorderWidth)
                    .allowsHitTesting(false)
            }
        }
        .cardHighlightFreeze(selection.highlight)
        .onAppear {
            onSynchronize()
        }
        .onChange(of: itemIDs) { _ in
            onSynchronize()
        }
    }
}

private struct PlaybackCommandPanelRecentVideos: View {
    @EnvironmentObject private var localization: AppLocalizationStore
    @ObservedObject var selection: PlaybackMediaSelectionStore
    @ObservedObject var libraryStore: LibraryStore
    @ObservedObject var indexingStore: IndexingStore
    let heldPage: PlaybackCommandPanelHeldPage?
    let onGoToFile: () -> Void
    let onBack: () -> Bool
    let onSynchronize: () -> Void
    let onOpen: (Int) -> Void
    let onOpenSelectedItem: () -> Void
    let onMore: () -> Void

    var body: some View {
        let items = libraryStore.commandPanelRecentVideos(heldPage: heldPage)
        let selectedItem = selection.selectedItemID.flatMap { selectedID in
            items.first { $0.id == selectedID }
        } ?? items.first
        let isLoading = libraryStore.isCommandPanelRecentVideosLoading(
            heldPage: heldPage,
            hasSelectedFolders: !indexingStore.selectedFolders.isEmpty
        )
        let showsNoFolderOnboarding = heldPage == nil
            && !isLoading
            && items.isEmpty
            && indexingStore.selectedFolders.isEmpty
        PlaybackCommandPanelRecentCards(
            title: L("sidebar.recent_videos"),
            selection: selection,
            itemIDs: items.map(\.id),
            isLoading: isLoading,
            emptyIcon: showsNoFolderOnboarding ? .folderHint : .video,
            emptyMessage: showsNoFolderOnboarding
                ? L("onboarding.no_folder.message")
                : L("library.recent_watching_empty"),
            emptyActionTitle: showsNoFolderOnboarding
                ? L("onboarding.no_folder.go_to_file")
                : nil,
            emptyActionIcon: showsNoFolderOnboarding ? .folder : nil,
            emptyActionNodeID: showsNoFolderOnboarding
                ? AccessibilityNodeID.commandPanelGoToFile
                : nil,
            onEmptyAction: showsNoFolderOnboarding ? onGoToFile : nil,
            footerStatus: PlaybackCueFooterStatus.videos(totalCount: items.count),
            primaryActionTitle: selectedItem?.hasPlaybackHistory == true
                ? L("library.resume")
                : L("library.play"),
            onBack: onBack,
            onSynchronize: onSynchronize,
            onOpenSelectedItem: onOpenSelectedItem,
            onMore: onMore
        ) { highlight in
            RecentWatchingGrid(
                items: items,
                highlight: highlight
            ) { item in
                if let ordinal = items.firstIndex(where: { $0.id == item.id }) {
                    onOpen(ordinal)
                }
            }
            #if DEBUG
            .environment(\.workbenchDiagnosticSurfaceLabel, "command_panel_recent_videos")
            #endif
        }
    }
}

private struct PlaybackCommandPanelRecentExcerpts: View {
    @EnvironmentObject private var localization: AppLocalizationStore
    @ObservedObject var selection: PlaybackMediaSelectionStore
    @ObservedObject var excerptStore: ExcerptStore
    @ObservedObject var indexingStore: IndexingStore
    let heldPage: PlaybackCommandPanelHeldPage?
    let onGoToFile: () -> Void
    let onBack: () -> Bool
    let onSynchronize: () -> Void
    let onOpen: (Int) -> Void
    let onOpenSelectedItem: () -> Void
    let onMore: () -> Void

    var body: some View {
        let summaries = excerptStore.commandPanelRecentExcerpts(heldPage: heldPage)
        let selectedSummary = selection.selectedItemID.flatMap { selectedID in
            summaries.first { String($0.id) == selectedID }
        } ?? summaries.first
        let isLoading = excerptStore.isCommandPanelRecentExcerptsLoading(heldPage: heldPage)
        let showsNoFolderOnboarding = heldPage == nil
            && !isLoading
            && summaries.isEmpty
            && indexingStore.selectedFolders.isEmpty
        PlaybackCommandPanelRecentCards(
            title: L("sidebar.recent_excerpts"),
            selection: selection,
            itemIDs: summaries.map { String($0.id) },
            isLoading: isLoading,
            emptyIcon: showsNoFolderOnboarding ? .folderHint : .excerpt,
            emptyMessage: showsNoFolderOnboarding
                ? L("onboarding.no_folder.message")
                : L("library.recent_excerpts_empty"),
            emptyActionTitle: showsNoFolderOnboarding
                ? L("onboarding.no_folder.go_to_file")
                : nil,
            emptyActionIcon: showsNoFolderOnboarding ? .folder : nil,
            emptyActionNodeID: showsNoFolderOnboarding
                ? AccessibilityNodeID.commandPanelGoToFile
                : nil,
            onEmptyAction: showsNoFolderOnboarding ? onGoToFile : nil,
            footerStatus: PlaybackCueFooterStatus.excerptLists(totalCount: summaries.count),
            primaryActionTitle: selectedSummary?.canResumePlayback == true
                ? L("library.resume")
                : L("library.play"),
            onBack: onBack,
            onSynchronize: onSynchronize,
            onOpenSelectedItem: onOpenSelectedItem,
            onMore: onMore
        ) { highlight in
            ExcerptListCardGrid(
                summaries: summaries,
                highlight: highlight,
                groupsByRecentSection: true
            ) { summary in
                if let ordinal = summaries.firstIndex(where: {
                    $0.id == summary.id
                }) {
                    onOpen(ordinal)
                }
            }
            #if DEBUG
            .environment(\.workbenchDiagnosticSurfaceLabel, "command_panel_recent_excerpts")
            #endif
        }
    }
}
