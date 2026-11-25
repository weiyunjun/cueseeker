import AppKit
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var appState: AppCoordinator

    var body: some View {
        ContentRootView(
            appState: appState,
            fullscreenManager: appState.playback.playbackFullscreenManager,
            playbackRouteVisibility: appState.playback.routeVisibility
        )
    }
}

private struct ContentRootView: View {
    let appState: AppCoordinator
    @ObservedObject var fullscreenManager: PlaybackFullscreenManager
    @ObservedObject var playbackRouteVisibility: PlaybackRouteVisibilityStore
    @EnvironmentObject private var settingsStore: SettingsStore
    @EnvironmentObject private var layoutState: WorkbenchLayoutState

    private var hidesWorkbenchChrome: Bool {
        fullscreenManager.isFullscreen
            || playbackRouteVisibility.isPlaybackPageVisible
    }

    var body: some View {
        let isCompactWindow = layoutState.isCompactWindow
        let isWorkbenchDockedSidebarVisible = !isCompactWindow
            && layoutState.isSidebarVisible
        let isDockedSidebarVisible = !hidesWorkbenchChrome
            && isWorkbenchDockedSidebarVisible
        let sidebarOpenFraction: CGFloat = layoutState.isSidebarVisible ? 1 : 0
        let dockedSidebarFraction: CGFloat = isWorkbenchDockedSidebarVisible ? 1 : 0
        let isOcclusionProbeActive: Bool = {
            guard !hidesWorkbenchChrome, isCompactWindow, layoutState.isSidebarVisible else { return false }
            if let transition = layoutState.discreteSizeTransition {
                return transition.endCompactWindow && transition.endSidebarVisible
            }
            return true
        }()

        ZStack(alignment: .topLeading) {
            WorkbenchRedesignColors.bgCanvas
                .ignoresSafeArea()

            WorkbenchShellLayout(
                sidebarOpenFraction: sidebarOpenFraction,
                dockedSidebarFraction: dockedSidebarFraction,
                hidesWorkbenchChrome: hidesWorkbenchChrome,
                discreteTransition: layoutState.discreteSizeTransition
            ) {
                WorkbenchWorkspaceView(
                    playbackRouteVisibility: playbackRouteVisibility,
                    workbenchTopInset: AppShellLayout.topBarHeight
                )
                .environment(
                    \.isWorkbenchSidebarVisible,
                    isWorkbenchDockedSidebarVisible
                )
                .zIndex(hidesWorkbenchChrome ? 1 : 0)

                WindowOcclusionRegionProbe(
                    isActive: isOcclusionProbeActive,
                    interfaceLayers: appState.interfaceLayers
                )

                AppSidebar()
                    .environment(
                        \.workbenchAccessibilityScope,
                        (!hidesWorkbenchChrome && layoutState.isSidebarVisible) ? .workbench : nil
                    )
                    .environment(\.workbenchAccessibilitySection, 1)
                    .interfaceSublayer(.overlaySidebar)
                    .zIndex(hidesWorkbenchChrome ? 0 : AppShellLayout.sidebarZIndex)
                    .opacity(hidesWorkbenchChrome ? 0 : 1)
                    .allowsHitTesting(!hidesWorkbenchChrome && layoutState.isSidebarVisible)
                    .accessibilityHidden(hidesWorkbenchChrome || !layoutState.isSidebarVisible)

                WorkbenchSidebarOverlayChrome(
                    sidebarOpenFraction: sidebarOpenFraction,
                    dockedSidebarFraction: dockedSidebarFraction,
                    hidesWorkbenchChrome: hidesWorkbenchChrome,
                    discreteTransition: layoutState.discreteSizeTransition
                )
                .allowsHitTesting(false)
                .zIndex(hidesWorkbenchChrome ? 0 : AppShellLayout.sidebarZIndex + 0.1)

                if !hidesWorkbenchChrome {
                    AppTopBar(
                        isDockedSidebarVisible: isDockedSidebarVisible
                    )
                    .environment(\.workbenchAccessibilityScope, .workbench)
                    .environment(\.workbenchAccessibilitySection, 0)
                    .zIndex(AppShellLayout.topBarZIndex)
                }
            }
            .clipped()

            ContentDialogLayerHost(
                appState: appState,
                confirmation: appState.confirmation,
                tasks: appState.tasks,
                libraryDialogs: appState.library.dialogs,
                listEditorDialog: appState.excerpt.listEditorDialog,
                libraryStore: appState.library,
                excerptStore: appState.excerpt,
                isPlaybackPageVisible: hidesWorkbenchChrome
            )
            .zIndex(AppShellLayout.dialogLayerZIndex)

            ContentToastLayerHost(
                center: appState.toast,
                playbackRouteVisibility: playbackRouteVisibility,
                isPlaybackPageVisible: hidesWorkbenchChrome
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .zIndex(AppShellLayout.toastLayerZIndex)

            TooltipOverlayView(surface: .main)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .zIndex(AppShellLayout.tooltipLayerZIndex)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(
            InterfaceLayerCoverageBridge(layers: appState.interfaceLayers)
        )
        .environment(\.workbenchAccessibility, appState.workbenchAccessibility)
        .environmentObject(appState.workbenchAccessibility)
        .environmentObject(settingsStore.playbackShortcuts)
        .environment(\.isAppFullscreen, layoutState.isAppFullscreen)
        .environment(\.workbenchDiscreteSizeTransition, layoutState.discreteSizeTransition)
        .environment(\.isSizeTransitionFrozen, layoutState.isVideoSizeTransitionInProgress)
        // The playback page must not decide the Sidebar's state. While
        // it is up the width is not tested at all, and the return to
        // the Workbench tests the width that is in effect by then.
        .onChange(of: hidesWorkbenchChrome) { hidesChrome in
            guard !hidesChrome, let currentWindow = appState.interfaceLayers.window else {
                return
            }
            _ = layoutState.syncCompactWindow(
                width: currentWindow.frame.width,
                collapsesSidebar: true
            )
        }
        .ignoresSafeArea(.container, edges: .top)
        .frame(
            minWidth: AppShellLayout.minimumWindowWidth,
            minHeight: AppShellLayout.minimumWindowHeight,
            alignment: .topLeading
        )
    }
}

private struct WorkbenchShellLayout: Layout {
    var sidebarOpenFraction: CGFloat
    var dockedSidebarFraction: CGFloat
    let hidesWorkbenchChrome: Bool
    let discreteTransition: DiscreteSizeTransition?

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(sidebarOpenFraction, dockedSidebarFraction) }
        set { sidebarOpenFraction = newValue.first; dockedSidebarFraction = newValue.second }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews _: Subviews, cache _: inout ()) -> CGSize {
        CGSize(
            width: proposal.width ?? AppShellLayout.defaultWindowWidth,
            height: proposal.height ?? AppShellLayout.minimumWindowHeight
        )
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        guard subviews.count >= 3 else { return }
        let (openFrac, dockedFrac): (CGFloat, CGFloat) = if hidesWorkbenchChrome {
            (0, 0)
        } else if let transition = discreteTransition, transition.kind == .windowZoom {
            (transition.sidebarOpenFraction(for: bounds.size), transition.dockedSidebarFraction(for: bounds.size))
        } else {
            (min(max(sidebarOpenFraction, 0), 1), min(max(dockedSidebarFraction, 0), 1))
        }

        let workspaceLeading = hidesWorkbenchChrome ? 0 : AppShellLayout.sidebarWidth * dockedFrac
        subviews[0].place(
            at: CGPoint(x: bounds.minX + workspaceLeading, y: bounds.minY),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: max(0, bounds.width - workspaceLeading), height: bounds.height)
        )

        let sidebarTop = bounds.minY + AppShellLayout.topBarHeight
        let sidebarHeight = max(0, bounds.height - AppShellLayout.topBarHeight)
        let sidebarProposal = ProposedViewSize(width: AppShellLayout.sidebarWidth, height: sidebarHeight)
        let sidebarX = bounds.minX - AppShellLayout.sidebarWidth * (1 - openFrac)
        subviews[1].place(at: CGPoint(x: bounds.minX, y: sidebarTop), anchor: .topLeading, proposal: sidebarProposal)
        subviews[2].place(at: CGPoint(x: sidebarX, y: sidebarTop), anchor: .topLeading, proposal: sidebarProposal)
        if subviews.count >= 4 {
            subviews[3].place(
                at: CGPoint(x: sidebarX, y: sidebarTop),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: bounds.width, height: sidebarHeight)
            )
        }
        if subviews.count >= 5 {
            subviews[4].place(
                at: bounds.origin,
                anchor: .topLeading,
                proposal: ProposedViewSize(width: bounds.width, height: AppShellLayout.topBarHeight)
            )
        }
    }
}

private struct WorkbenchSidebarOverlayChrome: View, Animatable {
    var sidebarOpenFraction: CGFloat
    var dockedSidebarFraction: CGFloat
    let hidesWorkbenchChrome: Bool
    let discreteTransition: DiscreteSizeTransition?

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(sidebarOpenFraction, dockedSidebarFraction) }
        set { sidebarOpenFraction = newValue.first; dockedSidebarFraction = newValue.second }
    }

    var body: some View {
        if hidesWorkbenchChrome {
            Color.clear
        } else if let t = discreteTransition, t.kind == .windowZoom {
            if t.startCompactWindow, t.startSidebarVisible, !t.endCompactWindow {
                GeometryReader { proxy in
                    let s = CGSize(width: proxy.size.width, height: proxy.size.height + AppShellLayout.topBarHeight)
                    decoration(max(0, t.sidebarOpenFraction(for: s) - t.dockedSidebarFraction(for: s)))
                }
            } else {
                decoration((t.startCompactWindow && t.startSidebarVisible) ? 1 : 0)
            }
        } else {
            decoration(max(0, min(max(sidebarOpenFraction, 0), 1) - min(max(dockedSidebarFraction, 0), 1)))
        }
    }

    @ViewBuilder
    private func decoration(_ opacity: CGFloat) -> some View {
        if opacity > 0.001 {
            Color.clear
                .frame(width: AppShellLayout.sidebarWidth)
                .frame(maxHeight: .infinity)
                .overlay(alignment: .trailing) {
                    Rectangle().fill(WorkbenchRedesignColors.borderMuted).frame(width: AppShellLayout.sidebarBorderWidth)
                }
                .shadowToken(WorkbenchRedesignColors.shadowPopover, cornerRadius: 0)
                .compositingGroup()
                .opacity(Double(min(opacity, 1)))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            Color.clear
        }
    }
}

private enum ToastHostSurface: Equatable {
    case workbench
    case playbackOverlay
    case commandPanel
}

private struct ContentToastLayerHost: View {
    @ObservedObject var center: ToastCenter
    @ObservedObject var playbackRouteVisibility: PlaybackRouteVisibilityStore
    let isPlaybackPageVisible: Bool

    private var activeSurface: ToastHostSurface? {
        if !isPlaybackPageVisible {
            return .workbench
        }
        if playbackRouteVisibility.isCommandPanelPresented {
            return .commandPanel
        }
        if playbackRouteVisibility.isSubtitleFocusOverlayPresented {
            return .playbackOverlay
        }
        return nil
    }

    var body: some View {
        Group {
            switch activeSurface {
            case .workbench:
                ToastStackView(
                    center: center,
                    trailingPadding: WorkbenchControlMetrics.redesignSpacing6,
                    bottomPadding: WorkbenchControlMetrics.redesignSpacing6
                )
            case .playbackOverlay:
                ToastStackView(
                    center: center,
                    trailingPadding: WorkbenchControlMetrics.redesignSpacing8,
                    bottomPadding: center.cueFooterHeight(for: .playbackOverlay)
                        + WorkbenchControlMetrics.redesignSpacing3
                )
            case .commandPanel:
                GeometryReader { geometry in
                    let paddings = commandPanelPaddings(for: geometry.size)
                    ToastStackView(
                        center: center,
                        trailingPadding: paddings.trailing,
                        bottomPadding: paddings.bottom
                    )
                    .frame(width: geometry.size.width, height: geometry.size.height)
                }
            case nil:
                Color.clear
                    .allowsHitTesting(false)
            }
        }
        .onChange(of: activeSurface) { _ in
            center.dismissAll()
        }
    }

    private func commandPanelPaddings(
        for windowSize: CGSize
    ) -> (trailing: CGFloat, bottom: CGFloat) {
        let panelWidth = min(
            WorkbenchControlMetrics.redesignCommandPanelMaxWidth,
            max(
                0,
                windowSize.width
                    - WorkbenchControlMetrics.redesignCommandPanelViewportInset * 2
            )
        )
        let panelHeight = min(
            WorkbenchControlMetrics.redesignCommandPanelMaxHeight,
            max(
                0,
                windowSize.height
                    - WorkbenchControlMetrics.redesignCommandPanelViewportInset * 2
            )
        )
        let panelHorizontalInset = max(0, (windowSize.width - panelWidth) / 2)
        let panelVerticalInset = max(0, (windowSize.height - panelHeight) / 2)
        return (
            panelHorizontalInset + WorkbenchControlMetrics.redesignSpacing5,
            panelVerticalInset
                + center.cueFooterHeight(for: .commandPanel)
                + WorkbenchControlMetrics.redesignSpacing3
        )
    }
}

private struct ContentDialogLayerHost: View {
    let appState: AppCoordinator
    @ObservedObject var confirmation: ConfirmationCenter
    /// Observed because the window root presents the Task panel, so the dialog
    /// layer has to be re-read when the panel opens or closes.
    @ObservedObject var tasks: TaskQueueStore
    @ObservedObject var libraryDialogs: LibraryDialogCenter
    @ObservedObject var listEditorDialog: ExcerptListEditorDialogCenter
    @EnvironmentObject private var filterDialog: CueFacetFilterDialogCenter
    let libraryStore: LibraryStore
    let excerptStore: ExcerptStore
    let isPlaybackPageVisible: Bool

    /// The dialogs, bottom first. Only a Confirmation stacks on another one:
    /// the Task panel raises its confirmations here, as every page does.
    var body: some View {
        WorkbenchDialogLayer(
            baseDialogIDs: baseDialogIDs,
            stackedDialogIDs: stackedDialogIDs,
            topBandHeight: isPlaybackPageVisible
                ? WorkbenchControlMetrics.redesignAppTopbarHeight
                : AppShellLayout.topBarHeight
        ) {
            if let session = libraryDialogs.coverEditingSession {
                LibraryEditCoverDialog(
                    session: session,
                    onChooseImage: {
                        libraryStore.beginChoosingLibraryCover(session)
                    },
                    onCancel: libraryStore.cancelLibraryCoverEditing,
                    onSave: {
                        libraryStore.saveLibraryCoverEditing(session)
                    }
                )
                .environment(\.workbenchDialogID, .editCover)
                .workbenchDialog()
            }

            if let session = listEditorDialog.session {
                ExcerptListEditorDialog(
                    session: session,
                    onChooseImage: {
                        excerptStore.beginChoosingExcerptListCover(session)
                    },
                    onValidate: {
                        excerptStore.validateExcerptListEditor(session)
                    },
                    onSave: {
                        excerptStore.saveExcerptListEditor(session)
                    },
                    onClose: excerptStore.closeExcerptListEditor
                )
                .environment(\.workbenchDialogID, .excerptListEditor)
                .workbenchDialog()
            }

            if let session = libraryDialogs.renameSession {
                LibraryRenameDialog(
                    session: session,
                    onConfirm: {
                        libraryDialogs.confirmRename(session)
                    },
                    onClose: libraryDialogs.closeRenameDialog
                )
                .environment(\.workbenchDialogID, .rename)
                .workbenchDialog()
            }

            if let session = libraryDialogs.remoteFolderSession {
                remoteFolderDialogView(for: session)
                    .environment(\.workbenchDialogID, session.accessibilityDialogID)
                    .workbenchDialog()
            }

            if let session = libraryDialogs.fileDetailSession {
                WorkbenchFileDetailDialog(
                    session: session,
                    menuGate: appState.interfaceLayers.menuGate,
                    onClose: libraryStore.closeFileDetailDialog
                )
                .environment(\.workbenchDialogID, .fileDetail)
                .workbenchDialog()
            }

            if let session = filterDialog.session {
                Group {
                    switch session.source {
                    case .search:
                        SearchFacetFilterDialog(
                            session: session,
                            search: appState.search,
                            onClose: closeFilterDialog
                        )
                    case .excerpt:
                        ExcerptFacetFilterDialog(
                            session: session,
                            excerptStore: excerptStore,
                            onClose: closeFilterDialog
                        )
                    }
                }
                .environment(\.workbenchDialogID, .filter)
                .workbenchDialog()
            }

            if let session = tasks.ankiExportSession {
                AnkiExportDialog(
                    session: session,
                    menuGate: appState.interfaceLayers.menuGate,
                    onChooseFolder: {
                        tasks.beginChoosingAnkiExportFolder(session)
                    },
                    onExport: {
                        tasks.confirmAnkiExport(session)
                    },
                    onClose: tasks.closeAnkiExportDialog
                )
                .environment(\.workbenchDialogID, .ankiExport)
                .workbenchDialog()
            }

            if tasks.isPanelOpen {
                TaskPanel(tasks: tasks, confirmation: confirmation)
                    .environment(\.workbenchDialogID, .taskPanel)
                    .workbenchDialog()
            }

            if let detailTaskID = tasks.detailTaskID,
               let snapshot = tasks.taskDetailSnapshot(for: detailTaskID)
            {
                TaskDetailDialog(
                    record: snapshot.record,
                    progress: snapshot.progress,
                    onClose: tasks.closeTaskDetail
                )
                .environment(\.workbenchDialogID, .taskDetail)
                .workbenchDialog(level: 2)
            }

            if let session = confirmation.session {
                WorkbenchConfirmationDialog(
                    session: session,
                    onClose: { confirmation.session = nil }
                )
                .environment(\.workbenchDialogID, .confirmation)
                .workbenchDialog(level: 2)
            }
        }
    }

    private var baseDialogIDs: [AnyHashable] {
        var ids: [AnyHashable] = []
        if let session = libraryDialogs.coverEditingSession {
            ids.append("edit_cover:\(session.id)")
        }
        if let session = listEditorDialog.session {
            ids.append("excerpt_list_editor:\(session.id)")
        }
        if let session = libraryDialogs.renameSession {
            ids.append("rename:\(session.id)")
        }
        if let session = libraryDialogs.remoteFolderSession {
            ids.append("\(session.protocolKind.rawValue)_folder:\(session.id)")
        }
        if let session = libraryDialogs.fileDetailSession {
            ids.append("file_detail:\(session.id)")
        }
        if let session = filterDialog.session {
            ids.append("filter:\(session.id)")
        }
        if let session = tasks.ankiExportSession {
            ids.append("anki_export:\(session.id)")
        }
        if tasks.isPanelOpen {
            ids.append("task_panel")
        }
        return ids
    }

    private var stackedDialogIDs: [AnyHashable] {
        var ids: [AnyHashable] = []
        if let detailTaskID = tasks.detailTaskID,
           tasks.taskDetailSnapshot(for: detailTaskID) != nil
        {
            ids.append("task_detail:\(detailTaskID)")
        }
        if let session = confirmation.session {
            ids.append("confirmation:\(session.id)")
        }
        return ids
    }

    private func closeFilterDialog() {
        filterDialog.session = nil
    }

    private func remoteFolderDialogView(for session: RemoteFolderDialogSessionBase) -> some View {
        RemoteFolderDialog(
            session: session,
            onConfirm: { libraryDialogs.confirmRemoteFolderDialog(session) },
            onClose: libraryDialogs.closeRemoteFolderDialog,
            onBack: { libraryDialogs.navigateBackInRemoteFolderDialog(session) },
            onOpenFolder: { libraryDialogs.openRemoteSubfolder($0, in: session) },
            onSelectBreadcrumb: { libraryDialogs.navigateRemoteBreadcrumb(to: $0, in: session) }
        )
    }
}

struct AppTopBar: View {
    let isDockedSidebarVisible: Bool
    @EnvironmentObject private var appState: AppCoordinator
    @EnvironmentObject private var layoutState: WorkbenchLayoutState
    @EnvironmentObject private var routeState: WorkbenchRouteState
    // Observed so the labels below are re-read when the language changes.
    @EnvironmentObject private var localization: AppLocalizationStore

    var body: some View {
        AppTopbarLayout(
            isDockedSidebarVisible: isDockedSidebarVisible,
            isAppFullscreen: layoutState.isAppFullscreen
        ) {
            HStack(spacing: WorkbenchControlMetrics.redesignAppTopbarContentAfterToggleGap) {
                // Back and Forward are one pair, closer to each other than
                // to what stands on either side of them.
                HStack(spacing: WorkbenchControlMetrics.redesignSpacing1) {
                    backButton
                    forwardButton
                }

                if let pageTitle {
                    WorkbenchPageTitle(pageTitle)
                }
            }
        } trailingContent: {
            TopbarAppEntries(
                hoverBackground: WorkbenchRedesignColors.overlaySurfaceShortcutButtonHoverBg,
                pressedBackground: WorkbenchRedesignColors.overlaySurfaceShortcutButtonPressedBg,
                countBackground: WorkbenchRedesignColors.overlaySurfaceKeycapBg,
                countHoverBackground: WorkbenchRedesignColors.overlaySurfaceKeycapHoverBg,
                countPressedBackground: WorkbenchRedesignColors.overlaySurfaceKeycapPressedBg,
                taskNodeID: "workbench.topbar.tasks",
                settingsNodeID: "workbench.topbar.settings"
            )
        } centerContent: {
            if routeState.currentRoute == .recent {
                recentSegmentedControl
            }
        } sidebarToggle: {
            sidebarToggle
                .interfaceSublayer(.overlaySidebar)
        }
    }

    @ViewBuilder
    private var recentSegmentedControl: some View {
        WorkbenchTabs(
            items: WorkbenchRecentSection.allCases.map {
                .init(
                    value: $0,
                    label: $0.shortLabel,
                    accessibilityIdentifier: "recent-segment-\($0.rawValue)",
                    accessibilityNodeID: "workbench.topbar.recent.\($0.rawValue)"
                )
            },
            selection: routeState.selectedRecentSection
        ) { section in
            layoutState.selectRecentSection(section)
        }
    }

    private var backButton: some View {
        WorkbenchIconButton(
            icon: .caretLeft,
            surface: .overlaySurface,
            accessibilityNodeID: "workbench.topbar.back",
            action: {
                appState.performUserInitiatedAppCommand {
                    appState.goBackInWorkbench()
                }
            }
        )
        .disabled(!routeState.canGoBack)
        .workbenchTooltip(
            scenarioID: "topbar.navigation.back",
            label: routeState.canGoBack
                ? L("topbar.back")
                : L("tooltip.topbar.back.disabled")
        )
        .accessibilityLabel(L("topbar.back"))
        .accessibilityIdentifier("topbar-back")
    }

    private var pageTitle: String? {
        Self.pageTitle(for: routeState.currentRoute)
    }

    static func pageTitle(for route: WorkbenchRoute) -> String? {
        switch route {
        case .search:
            L("sidebar.search")
        case .recent:
            L("sidebar.recent")
        case .library, .libraryFolder:
            L("sidebar.library")
        case .file, .fileFolder, .fileFiles:
            L("sidebar.file")
        case .excerpt, .excerptList:
            L("sidebar.excerpt")
        }
    }

    private var forwardButton: some View {
        WorkbenchIconButton(
            icon: .caretRight,
            surface: .overlaySurface,
            accessibilityNodeID: "workbench.topbar.forward",
            action: {
                appState.performUserInitiatedAppCommand {
                    appState.goForwardInWorkbench()
                }
            }
        )
        .disabled(!routeState.canGoForward)
        .workbenchTooltip(
            scenarioID: "topbar.navigation.forward",
            label: routeState.canGoForward
                ? L("topbar.forward")
                : L("tooltip.topbar.forward.disabled")
        )
        .accessibilityLabel(L("topbar.forward"))
        .accessibilityIdentifier("topbar-forward")
    }

    private var sidebarToggle: some View {
        WorkbenchIconButton(
            icon: .sidebarSimple,
            surface: .overlaySurface,
            boxSize: AppShellLayout.sidebarToggleSize,
            accessibilityNodeID: "workbench.topbar.sidebarToggle",
            action: {
                appState.performUserInitiatedAppCommand {
                    appState.toggleWorkbenchSidebarVisibilityFromUser()
                }
            }
        )
        .workbenchTooltip(
            scenarioID: "topbar.sidebar.toggle",
            label: sidebarToggleLabel
        )
        .accessibilityLabel(sidebarToggleLabel)
    }

    private var sidebarToggleLabel: String {
        layoutState.isSidebarVisible
            ? L("topbar.hide_sidebar")
            : L("topbar.show_sidebar")
    }
}

private struct WindowOcclusionRegionProbe: NSViewRepresentable {
    let isActive: Bool
    let interfaceLayers: InterfaceLayerRegistry

    func makeNSView(context: Context) -> ProbeView { ProbeView() }
    func updateNSView(_ nsView: ProbeView, context: Context) { nsView.sync(isActive: isActive, interfaceLayers: interfaceLayers) }
    static func dismantleNSView(_ nsView: ProbeView, coordinator: Void) { nsView.sync(isActive: false, interfaceLayers: nsView.interfaceLayers) }

    final class ProbeView: NSView {
        private var isActive = false
        private(set) weak var interfaceLayers: InterfaceLayerRegistry?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func layout() { super.layout(); report() }
        override func setFrameSize(_ newSize: NSSize) { super.setFrameSize(newSize); report() }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); report() }

        func sync(isActive: Bool, interfaceLayers: InterfaceLayerRegistry?) {
            self.isActive = isActive
            self.interfaceLayers = interfaceLayers
            report()
        }

        private func report() {
            if let mainWindow = window as? CueSeekerMainWindow { mainWindow.interfaceLayers = interfaceLayers }
            let region = (isActive && window != nil && bounds.width > 0 && bounds.height > 0)
                ? WindowOcclusionRegion(hostLayer: .workbenchPage, minimumUnoccludedSublayer: .overlaySidebar, windowRect: convert(bounds, to: nil).standardized)
                : nil
            interfaceLayers?.setWindowOcclusionRegion(region, forKey: "overlaySidebar")
        }
    }
}

private struct AppSidebar: View {
    @EnvironmentObject private var appState: AppCoordinator
    @EnvironmentObject private var routeState: WorkbenchRouteState
    // Observed so the labels below are re-read when the language changes.
    @EnvironmentObject private var localization: AppLocalizationStore

    private static let navigationModes: [WorkbenchPanelMode] = [
        .search, .recentWatching, .testLibrary, .file, .excerpt,
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Self.navigationModes, id: \.self) { mode in
                AppSidebarNavigationItem(
                    mode: mode,
                    isSelected: routeState.panelMode == mode
                ) {
                    appState.performUserInitiatedAppCommand {
                        appState.activateWorkbenchPanelMode(mode)
                    }
                }
            }
        }
        .padding(.top, WorkbenchControlMetrics.redesignAppSidebarVerticalPadding)
        .padding(.horizontal, WorkbenchControlMetrics.redesignAppSidebarHorizontalPadding)
        .padding(.bottom, WorkbenchControlMetrics.redesignAppSidebarVerticalPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(WorkbenchRedesignColors.appSidebarBg)
        // The Sidebar no longer lists the Excerpt lists, but this is still the
        // earliest place the overview is loaded, and the Excerpt table's
        // move-to-list destinations read it without loading it themselves.
        .task {
            appState.excerpt.loadListOverviewIfNeeded()
        }
    }
}

private struct AppSidebarNavigationItem: View {
    @Environment(\.isSizeTransitionFrozen) private var isFrozen
    let mode: WorkbenchPanelMode
    let isSelected: Bool
    let onSelect: () -> Void
    private let localizationRevision = AppLocalizationRevisionStore.shared.revision
    @ObservedObject private var localizationObserver = AppLocalizationRevisionStore.shared

    var body: some View {
        let _ = (localizationRevision, localizationObserver.revision)
        Button(action: {
            guard !isFrozen else { return }
            onSelect()
        }) {
            AppSidebarItemLabel(
                icon: mode.icon,
                label: mode.sidebarLabel,
                isSelected: isSelected
            )
        }
        .buttonStyle(StaticButtonStyle())
        .background(
            RoundedRectangle(
                cornerRadius: WorkbenchControlMetrics.redesignAppSidebarItemRadius,
                style: .continuous
            )
            .fill(
                isSelected
                    ? WorkbenchRedesignColors.appSidebarItemSelectedBg
                    : Color.clear
            )
        )
        .workbenchControlAccessibility(
            nodeID: "workbench.sidebar.\(mode.rawValue)",
            isEnabled: !isFrozen,
            cornerRadius: WorkbenchControlMetrics.redesignAppSidebarItemRadius,
            onActivate: {
                guard !isFrozen else { return false }
                onSelect()
                return true
            }
        )
        .focusable(false)
        .accessibilityLabel(mode.sidebarLabel)
    }
}

private struct AppSidebarItemLabel: View {
    let icon: AppIcon
    let label: String
    let isSelected: Bool

    var body: some View {
        HStack(spacing: WorkbenchControlMetrics.redesignSpacing3) {
            AppIconImage(icon, size: WorkbenchControlMetrics.redesignAppSidebarItemIconSize)
                .foregroundStyle(iconColor)

            Text(label)
                .font(.system(size: WorkbenchControlMetrics.redesignFontSizeAppSidebarItem, weight: .regular))
                .foregroundStyle(textColor)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, WorkbenchControlMetrics.redesignAppSidebarItemHorizontalPadding)
        .frame(
            maxWidth: .infinity,
            minHeight: WorkbenchControlMetrics.redesignAppSidebarItemHeight,
            maxHeight: WorkbenchControlMetrics.redesignAppSidebarItemHeight
        )
        .contentShape(Rectangle())
    }

    private var iconColor: Color {
        isSelected
            ? WorkbenchRedesignColors.appSidebarItemSelectedContent
            : WorkbenchRedesignColors.textSecondary
    }

    private var textColor: Color {
        isSelected
            ? WorkbenchRedesignColors.appSidebarItemSelectedContent
            : WorkbenchRedesignColors.textPrimary
    }
}

enum AppShellLayout {
    static let defaultWindowWidth = WorkbenchControlMetrics.redesignWindowDefaultWidth
    static let minimumWindowWidth = WorkbenchControlMetrics.redesignWindowMinimumWidth
    /// Lower bound for Workbench page content: the right region width when the
    /// window is at its minimum with the sidebar collapsed or overlaid.
    static let pageContentMinimumWidth = minimumWindowWidth
    static let minimumWindowHeight = WorkbenchControlMetrics.redesignWindowMinimumHeight
    /// Below this window width (`< 840px`), keeping the sidebar docked would
    /// push the page below its 600px minimum width, so the sidebar auto-collapses
    /// and opens as a full-height overlay when toggled manually.
    static let sidebarAutoCollapseWindowWidth = pageContentMinimumWidth + sidebarWidth
    static let topBarHeight = WorkbenchControlMetrics.redesignWorkbenchTopbarHeight
    static let sidePanelAnimationDuration = WorkbenchControlMetrics.redesignSidebarMotionDuration
    static let sidebarBorderWidth = WorkbenchControlMetrics.redesignBorderHairlineWidth

    static let sidebarZIndex: Double = 2
    static let topBarZIndex: Double = 3
    static let dialogLayerZIndex: Double = 200
    static let toastLayerZIndex: Double = 300
    static let tooltipLayerZIndex: Double = 400

    static func isCompactWindow(width: CGFloat) -> Bool {
        width < sidebarAutoCollapseWindowWidth
    }

    static let modeControlsOuterPadding = WorkbenchControlMetrics.redesignSpacing3
    /// After the window controls: their inset, their measured width, then the
    /// gap to the toggle.
    @MainActor static var collapsedLeadingToggleX: CGFloat {
        WorkbenchControlMetrics.redesignSpacing6
            + AppWindowControls.clusterWidth
            + WorkbenchControlMetrics.redesignAppTopbarToggleGapAfterWindowControls
    }

    static let sidebarWidth = WorkbenchControlMetrics.redesignAppSidebarWidth
    static let sidebarToggleSize = WorkbenchControlMetrics.redesignIconButtonSize
}
