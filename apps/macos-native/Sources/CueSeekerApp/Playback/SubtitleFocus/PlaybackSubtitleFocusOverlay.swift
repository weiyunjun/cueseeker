import CueSeekerCore
import CueSeekerPlayback
import Foundation
import SwiftUI

struct PlaybackSubtitleFocusLayer: View {
    @ObservedObject var session: PlaybackSubtitleFocusSessionStore
    let onExecuteAction: (PlaybackSubtitleFocusActionExecution) -> Bool
    let onRequestAction: (PlaybackSubtitleFocusAction) -> Void
    let onOpenLibraryEpisode: (CompleteLibraryVideoPresentation) -> Bool
    let onCopySelectedText: (String) -> Void
    let onSearchSelectedText: (String) -> Void
    let onReturn: () -> Void

    init(
        session: PlaybackSubtitleFocusSessionStore,
        onExecuteAction: ((PlaybackSubtitleFocusActionExecution) -> Bool)? = nil,
        onRequestAction: @escaping (PlaybackSubtitleFocusAction) -> Void = {
            _ in
        },
        onCopySelectedText: @escaping (String) -> Void = { _ in },
        onSearchSelectedText: @escaping (String) -> Void = { _ in },
        onOpenLibraryEpisode:
            @escaping (CompleteLibraryVideoPresentation) -> Bool = {
                _ in false
            },
        onReturn: @escaping () -> Void = {}
    ) {
        self.session = session
        self.onExecuteAction = onExecuteAction ?? { execution in
            session.finishKeyboardAction(execution)
        }
        self.onRequestAction = onRequestAction
        self.onCopySelectedText = onCopySelectedText
        self.onSearchSelectedText = onSearchSelectedText
        self.onOpenLibraryEpisode = onOpenLibraryEpisode
        self.onReturn = onReturn
    }

    var body: some View {
        switch session.state {
        case .closed, .opening:
            EmptyView()
        case .cueSelection(let snapshot):
            overlay(
                snapshot: snapshot,
                cues: session.completeCueBatch?.cues ?? snapshot.cues
            )
        case .subtitleLeftLibrary:
            overlay(snapshot: nil, cues: [])
        }
    }

    private func overlay(
        snapshot: SubtitleFocusSnapshot?,
        cues: [SubtitleFocusCue]
    ) -> PlaybackOverlay {
        PlaybackOverlay(
            session: session,
            snapshot: snapshot,
            cues: cues,
            onExecuteAction: onExecuteAction,
            onRequestAction: onRequestAction,
            onCopySelectedText: onCopySelectedText,
            onSearchSelectedText: onSearchSelectedText,
            onOpenLibraryEpisode: onOpenLibraryEpisode,
            onReturn: onReturn
        )
    }
}

@MainActor
final class PlaybackPageTransitionTracker<Destination: Equatable> {
    private var lastTarget: Destination?
    private var lastPresented: Destination?
    private var lastRecorded: Destination?
    private var asyncPrepared: Destination?
    private var preparationTask: Task<Void, Never>?

    deinit {
        preparationTask?.cancel()
    }

    func resolvedDestination(
        for target: Destination?,
        isReady: (Destination) -> Bool
    ) -> Destination? {
        if lastTarget != target {
            lastTarget = target
            asyncPrepared = nil
        }
        guard let target else {
            lastPresented = nil
            return nil
        }
        if asyncPrepared == target || isReady(target) {
            lastPresented = target
            return target
        }
        return lastPresented
    }

    func reset() {
        preparationTask?.cancel()
        preparationTask = nil
        lastTarget = nil
        lastPresented = nil
        lastRecorded = nil
        asyncPrepared = nil
    }

    func schedulePreparationIfNeeded(
        for destination: Destination?,
        domain: String,
        readyTrigger: String,
        asyncTrigger: String,
        diagnosticLabel: (Destination?) -> String,
        isReady: (Destination) -> Bool,
        cachedCoverStats: (Destination) -> LibraryCoverPrewarmStats,
        prepare: @escaping (Destination) async -> (
            dataReadyAt: UInt64,
            coverStats: LibraryCoverPrewarmStats
        ),
        onPrepared: @escaping () -> Void
    ) {
        let preparationStartedAt = DebugInteractionLatencyProbe.now()
        let previousLabel = diagnosticLabel(lastRecorded)
        let targetLabel = diagnosticLabel(destination)
        let didChange = lastRecorded != destination
            || DebugInteractionLatencyProbe.hasPendingNavigation(domain: domain)
        preparationTask?.cancel()
        preparationTask = nil
        guard let destination else {
            reset()
            return
        }
        if isReady(destination) {
            lastPresented = destination
            lastRecorded = destination
            if didChange {
                let swapAt = DebugInteractionLatencyProbe.now()
                DebugInteractionLatencyProbe.recordNavigationPreparation(
                    domain: domain,
                    from: previousLabel,
                    to: targetLabel,
                    fallbackTrigger: readyTrigger,
                    preparationStartedAt: preparationStartedAt,
                    dataReadyAt: swapAt,
                    coverStats: cachedCoverStats(destination),
                    containerSwapAt: swapAt
                )
            }
            return
        }
        preparationTask = Task { @MainActor [weak self] in
            let metrics = await prepare(destination)
            guard let self, !Task.isCancelled else {
                return
            }
            let swapAt = DebugInteractionLatencyProbe.now()
            self.preparationTask = nil
            self.lastTarget = destination
            self.asyncPrepared = destination
            self.lastPresented = destination
            self.lastRecorded = destination
            onPrepared()
            DebugInteractionLatencyProbe.recordNavigationPreparation(
                domain: domain,
                from: previousLabel,
                to: targetLabel,
                fallbackTrigger: asyncTrigger,
                preparationStartedAt: preparationStartedAt,
                dataReadyAt: metrics.dataReadyAt,
                coverStats: metrics.coverStats,
                containerSwapAt: swapAt
            )
        }
    }
}

struct PlaybackOverlay: View {
    // Observed so the copy below is re-read when the language changes.
    @EnvironmentObject private var localization: AppLocalizationStore
    @Environment(\.isPlaybackOverlayCovered) private var isCoveredByHigherLayer
    @ObservedObject var session: PlaybackSubtitleFocusSessionStore
    /// Nil when the subtitle Current opened on is no longer in the library.
    let snapshot: SubtitleFocusSnapshot?
    let cues: [SubtitleFocusCue]
    let onExecuteAction: (PlaybackSubtitleFocusActionExecution) -> Bool
    let onRequestAction: (PlaybackSubtitleFocusAction) -> Void
    let onCopySelectedText: (String) -> Void
    let onSearchSelectedText: (String) -> Void
    let onOpenLibraryEpisode: (CompleteLibraryVideoPresentation) -> Bool
    let onReturn: () -> Void
    @State private var moduleTransitionTracker = PlaybackPageTransitionTracker<PlaybackOverlayModule>()
    @State private var asyncPreparedModuleRevision: UInt64 = 0

    private func isModuleReadyForPresentation(
        _ module: PlaybackOverlayModule
    ) -> Bool {
        guard module == .playlist,
              let libraryStore = session.libraryStore
        else {
            return true
        }
        return libraryStore.isReadyForPresentation
    }

    private var activeModule: PlaybackOverlayModule? {
        _ = asyncPreparedModuleRevision
        return moduleTransitionTracker.resolvedDestination(
            for: session.selectedModule,
            isReady: isModuleReadyForPresentation
        )
    }

    var body: some View {
        ZStack {
            PlaybackTheme.subtitleFocusOverlayBackground

            PlaybackSubtitleFocusPointerShield()

            VStack(spacing: 0) {
                PlaybackOverlayTopBar(
                    modules: session.availableModules,
                    selectedModule: session.selectedModule,
                    onSelect: session.selectModule,
                    onReturn: onReturn
                )
                .frame(height: WorkbenchControlMetrics.redesignAppTopbarHeight)

                moduleContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .interfaceLayer(.playbackOverlay)
        .playbackExcerptDestinationPopover(surface: .playbackOverlay)
        .onAppear {
            scheduleModulePreparationIfNeeded(for: session.selectedModule)
        }
        .onChange(of: session.selectedModule) { newModule in
            scheduleModulePreparationIfNeeded(for: newModule)
        }
        .onDisappear {
            moduleTransitionTracker.reset()
        }
    }

    private func scheduleModulePreparationIfNeeded(
        for module: PlaybackOverlayModule?
    ) {
        moduleTransitionTracker.schedulePreparationIfNeeded(
            for: module,
            domain: "playback_overlay",
            readyTrigger: "overlay_module_ready",
            asyncTrigger: "overlay_module_async_prepare",
            diagnosticLabel: session.diagnosticLabel,
            isReady: isModuleReadyForPresentation,
            cachedCoverStats: { destination in
                destination == .playlist
                    ? (session.libraryStore?.cachedFirstScreenCoverStats ?? .zero)
                    : .zero
            },
            prepare: { _ in
                guard let libraryStore = session.libraryStore else {
                    return (DebugInteractionLatencyProbe.now(), .zero)
                }
                return await libraryStore.prepareForPresentation()
            },
            onPrepared: {
                asyncPreparedModuleRevision &+= 1
            }
        )
    }

    @ViewBuilder
    private var moduleContent: some View {
        let presentedModule = activeModule
        if presentedModule == .current {
            currentSubtitleOverlay
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if presentedModule == .collage {
            if let collageSnapshot = session.collageSnapshot,
               let previewStore = session.collagePreviewStore ?? session.ensureCollagePreviewStoreIfNeeded() {
                PlaybackCollageEditor(
                    plan: session.collageSelectionPlan,
                    totalCueCount: collageSnapshot.totalCount,
                    previewStore: previewStore,
                    onCopy: { _ = session.copyCurrentCollage() },
                    onExport: { _ = session.exportCurrentCollage() },
                    onSelect: { _ = session.toggleFocusedCollageCueSelection() },
                    onJumpToCue: { _ = session.jumpToCollageCue(ordinal: $0) }
                ) {
                    collageSubtitleOverlay(snapshot: collageSnapshot)
                }
            } else {
                WorkbenchEmptyHint(
                    icon: .subtitleQuestion,
                    message: L("playback.current.left_library")
                )
                .padding(.horizontal, PlaybackSubtitleFocusMetrics.contentInset)
                .background(PlaybackTheme.subtitleFocusOverlayBackground)
            }
        } else if presentedModule == .playlist {
            if let libraryStore = session.libraryStore {
                PlaybackLibraryOverlay(
                    store: libraryStore,
                    onOpenEpisode: onOpenLibraryEpisode
                )
            } else if let playlistWindow = session.playlistWindow {
                PlaybackSubtitlePlaylist(
                    session: session,
                    windowStore: playlistWindow,
                    onExecuteAction: onExecuteAction,
                    onRequestAction: onRequestAction,
                    onCopySelectedText: onCopySelectedText,
                    onSearchSelectedText: onSearchSelectedText
                )
            } else {
                // The playlist kept nothing the library still holds.
                WorkbenchEmptyHint(
                    icon: .subtitleQuestion,
                    message: L("playback.playlist.left_library")
                )
                .padding(.horizontal, PlaybackSubtitleFocusMetrics.contentInset)
                .background(PlaybackTheme.subtitleFocusOverlayBackground)
            }
        } else {
            PlaybackTheme.subtitleFocusOverlayBackground
                .contentShape(Rectangle())
        }
    }

    @ViewBuilder
    private var currentSubtitleOverlay: some View {
        if let snapshot {
            currentSubtitleOverlay(snapshot: snapshot)
        } else {
            WorkbenchEmptyHint(
                icon: .subtitleQuestion,
                message: L("playback.current.left_library")
            )
            .padding(.horizontal, PlaybackSubtitleFocusMetrics.contentInset)
            .background(PlaybackTheme.subtitleFocusOverlayBackground)
        }
    }

    private func currentSubtitleOverlay(
        snapshot: SubtitleFocusSnapshot
    ) -> some View {
        VStack(spacing: 0) {
            PlaybackCueReelOverlay(
                session: session,
                module: .current,
                source: .cueSlice(
                    cues: cues,
                    totalCount: snapshot.totalCount,
                    displayTitle: currentDisplayTitle,
                    datasetID: PlaybackOverlayModule.current.rawValue,
                    contentGeneration: UInt64(
                        max(0, session.token.sessionGeneration)
                    )
                ),
                selectedOrdinal: snapshot.selectedOrdinal,
                onCopySelectedText: onCopySelectedText,
                onSearchSelectedText: onSearchSelectedText,
                onExecuteAction: onExecuteAction
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            PlaybackOverlayCueFooter(
                totalCount: snapshot.totalCount,
                onRequestAction: onRequestAction
            )
        }
    }

    private func collageSubtitleOverlay(
        snapshot: SubtitleFocusSnapshot
    ) -> some View {
        PlaybackCueReelOverlay(
            session: session,
            module: .collage,
            source: .cueSlice(
                cues: session.completeCueBatch?.cues ?? snapshot.cues,
                totalCount: snapshot.totalCount,
                displayTitle: currentDisplayTitle,
                datasetID: PlaybackOverlayModule.collage.rawValue,
                contentGeneration: UInt64(
                    max(0, session.token.sessionGeneration)
                )
            ),
            selectedOrdinal: snapshot.selectedOrdinal,
            collageSelectionPlan: session.collageSelectionPlan,
            onCopySelectedText: onCopySelectedText,
            onSearchSelectedText: onSearchSelectedText,
            onExecuteAction: onExecuteAction
        )
    }

    private var currentDisplayTitle: String {
        session.openSnapshot.videoPresentation?.displayTitle
            ?? URL.fromMediaPath(session.openSnapshot.source.videoPath)
                .deletingPathExtension()
                .lastPathComponent
    }

}

enum PlaybackCollageEditorLayout {
    static func columnWidth(totalWidth: CGFloat) -> CGFloat {
        max(0, totalWidth / 2)
    }
}

private struct PlaybackCollageEditor<SubtitleContent: View>: View {
    @EnvironmentObject private var localization: AppLocalizationStore
    let plan: SubtitleCollageSelectionPlan
    let totalCueCount: Int
    @ObservedObject var previewStore: PlaybackCollagePreviewStore
    let onCopy: () -> Void
    let onExport: () -> Void
    let onSelect: () -> Void
    let onJumpToCue: (Int) -> Void
    let subtitleContent: SubtitleContent
    @State private var footerHeight = PlaybackCueFooterMetrics.minimumHeight

    init(
        plan: SubtitleCollageSelectionPlan,
        totalCueCount: Int,
        previewStore: PlaybackCollagePreviewStore,
        onCopy: @escaping () -> Void,
        onExport: @escaping () -> Void,
        onSelect: @escaping () -> Void,
        onJumpToCue: @escaping (Int) -> Void,
        @ViewBuilder subtitleContent: () -> SubtitleContent
    ) {
        self.plan = plan
        self.totalCueCount = totalCueCount
        self.previewStore = previewStore
        self.onCopy = onCopy
        self.onExport = onExport
        self.onSelect = onSelect
        self.onJumpToCue = onJumpToCue
        self.subtitleContent = subtitleContent()
    }

    var body: some View {
        GeometryReader { geometry in
            let columnWidth = PlaybackCollageEditorLayout.columnWidth(
                totalWidth: geometry.size.width
            )
            let contentHeight = max(0, geometry.size.height - footerHeight)
            ZStack(alignment: .top) {
                HStack(spacing: 0) {
                    PlaybackCollagePreviewPane(
                        store: previewStore,
                        isEmpty: plan.selectedCueCount == 0,
                        onJumpToCue: onJumpToCue
                    )
                    .frame(width: columnWidth, height: contentHeight)
                    // On the Overlay's layer, like the top bar: the preview asks
                    // whether it is frozen from where it actually is.
                    .interfaceLayer(.playbackOverlay)
                    .cueSeekerInteractiveControl(isActive: plan.selectedCueCount > 0)

                    subtitleContent
                        .frame(width: columnWidth, height: contentHeight)
                        .cueSeekerInteractiveControl()
                }
                .frame(
                    width: geometry.size.width,
                    height: contentHeight,
                    alignment: .leading
                )
            }
            .frame(
                width: geometry.size.width,
                height: geometry.size.height,
                alignment: .top
            )
            .overlay(alignment: .bottom) {
                PlaybackCueFooter(
                    surface: .playbackOverlay,
                    status: PlaybackCueFooterStatus.collageCues(
                        selectedCount: plan.selectedCueCount,
                        totalCount: totalCueCount
                    ),
                    actions: PlaybackCueFooterAction.collageActions(
                        onCopy: onCopy,
                        onExport: onExport,
                        onSelect: onSelect
                    )
                )
                .padding(
                    .horizontal,
                    PlaybackSubtitleFocusMetrics.contentInset
                )
                .frame(width: geometry.size.width)
                .onPreferenceChange(PlaybackCueFooterHeightKey.self) {
                    footerHeight = $0
                }
            }
        }
    }
}

struct PlaybackOverlayTopBar: View {
    // Observed so the tab labels are re-read when the language changes: the
    // bar's own inputs do not change with it, so without this SwiftUI would
    // leave the bar as it was.
    @EnvironmentObject private var localization: AppLocalizationStore
    let modules: [PlaybackOverlayModule]
    let selectedModule: PlaybackOverlayModule?
    let onSelect: (PlaybackOverlayModule) -> Bool
    let onReturn: () -> Void

    var body: some View {
        TitlebarBackgroundView(
            backgroundColor: Color.clear,
            onDoubleClickZoom: { window in
                NotificationCenter.default.post(
                    name: .topbarTitlebarZoomRequested,
                    object: window
                )
                return true
            }
        )
        .overlay {
            WorkbenchAccessibilityReader { accessibility in
                let isReturnFocused = accessibility?.isPlaybackFocused(.overlayReturn) == true
                let focusedTab: PlaybackOverlayModule? = {
                    guard let target = accessibility?.focusedPlaybackTarget,
                          accessibility?.activePlaybackSurface == .playbackOverlay,
                          case .overlayTab(let module) = target
                    else {
                        return nil
                    }
                    return module
                }()
                let isCommandPanelFocused = accessibility?.isPlaybackFocused(.overlayCommandPanel) == true
                let isTaskFocused = accessibility?.isPlaybackFocused(.overlayTask) == true
                let isSettingsFocused = accessibility?.isPlaybackFocused(.overlaySettings) == true

                WorkbenchAdaptiveHeaderBar(
                    leadingInset: 0,
                    trailingInset: WorkbenchControlMetrics.redesignAppTopbarContentTrailingPadding,
                    minimumGap: WorkbenchControlMetrics.redesignSpacing3,
                    keepsCenterOnMidline: false
                ) {
                    PlaybackReturnButton(
                        hoverBackground: WorkbenchRedesignColors
                            .overlaySurfaceShortcutButtonHoverBg,
                        pressedBackground: WorkbenchRedesignColors
                            .overlaySurfaceShortcutButtonPressedBg,
                        scenarioID: "playback_overlay.topbar.return",
                        tooltipLabel: L("tooltip.playback_overlay.return_to_playback"),
                        tooltipShortcut: .fixed("Esc"),
                        accessibilityLabel: L("tooltip.playback_overlay.return_to_playback"),
                        isFocused: isReturnFocused,
                        action: onReturn
                    )
                } center: {
                    WorkbenchTabs(
                        items: modules.map {
                            .init(
                                value: $0,
                                label: $0.label,
                                accessibilityIdentifier: "playback-view-\($0.rawValue)"
                            )
                        },
                        selection: selectedModule ?? modules.first ?? .current,
                        focusedValue: focusedTab
                    ) { module in
                        _ = onSelect(module)
                    }
                } trailing: {
                    TopbarAppEntries(
                        showsCommandPanel: true,
                        hoverBackground: WorkbenchRedesignColors
                            .overlaySurfaceShortcutButtonHoverBg,
                        pressedBackground: WorkbenchRedesignColors
                            .overlaySurfaceShortcutButtonPressedBg,
                        countBackground: WorkbenchRedesignColors
                            .overlaySurfaceKeycapBg,
                        countHoverBackground: WorkbenchRedesignColors
                            .overlaySurfaceKeycapHoverBg,
                        countPressedBackground: WorkbenchRedesignColors
                            .overlaySurfaceKeycapPressedBg,
                        isCommandPanelFocused: isCommandPanelFocused,
                        isTaskFocused: isTaskFocused,
                        isSettingsFocused: isSettingsFocused
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PlaybackTheme.overlayTopbarBackground)
        // On the Overlay's layer, like the footer: read from the page
        // underneath, the bar's buttons would count as frozen for as long as
        // playback is open and never take a hover.
        .interfaceLayer(.playbackOverlay)
    }
}

private struct PlaybackOverlayCueFooter: View {
    @EnvironmentObject private var localization: AppLocalizationStore
    let totalCount: Int
    let onRequestAction: (PlaybackSubtitleFocusAction) -> Void

    var body: some View {
        PlaybackCueFooter(
            surface: .playbackOverlay,
            status: PlaybackCueFooterStatus.cues(totalCount: totalCount),
            actions: PlaybackCueFooterAction.cueActions(
                playTitle: L("playback.play"),
                request: onRequestAction
            )
        )
        .frame(maxWidth: PlaybackSubtitleFocusMetrics.contentMaxWidth)
        .padding(.horizontal, PlaybackSubtitleFocusMetrics.contentInset)
        .frame(maxWidth: .infinity)
    }
}

private struct PlaybackSubtitlePlaylist: View {
    @EnvironmentObject private var localization: AppLocalizationStore
    @EnvironmentObject private var cueGroupPresentation: CueGroupPresentationStore
    @ObservedObject var session: PlaybackSubtitleFocusSessionStore
    @ObservedObject var windowStore: PlaybackPlaylistSessionWindowStore
    let onExecuteAction: (PlaybackSubtitleFocusActionExecution) -> Bool
    let onRequestAction: (PlaybackSubtitleFocusAction) -> Void
    let onCopySelectedText: (String) -> Void
    let onSearchSelectedText: (String) -> Void

    var body: some View {
        VStack(spacing: 0) {
            if windowStore.snapshot.totalCount == 0 {
                WorkbenchEmptyHint(
                    icon: .subtitleQuestion,
                    message: L("playback.playlist.left_library")
                )
                .padding(.horizontal, PlaybackSubtitleFocusMetrics.contentInset)
                .background(PlaybackTheme.subtitleFocusOverlayBackground)
            } else {
                PlaybackCueReelOverlay(
                    session: session,
                    module: .playlist,
                    source: .windowStore(
                        windowStore,
                        showsCueGroup: cueGroupPresentation.isEnabled
                    ),
                    selectedOrdinal: windowStore.selectedOrdinal,
                    snapshotTrigger: windowStore.snapshot,
                    onCopySelectedText: onCopySelectedText,
                    onSearchSelectedText: onSearchSelectedText,
                    onExecuteAction: onExecuteAction
                )
                .id(
                    "\(PlaybackOverlayModule.playlist.rawValue):\(windowStore.reelDatasetID ?? "empty")"
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            PlaybackOverlayCueFooter(
                totalCount: windowStore.snapshot.totalCount,
                onRequestAction: onRequestAction
            )
        }
    }
}

private struct PlaybackCueReelOverlay: View {
    @ObservedObject var session: PlaybackSubtitleFocusSessionStore
    let module: PlaybackOverlayModule
    let source: PlaybackSubtitleFocusReelRepresentable.Source
    let selectedOrdinal: Int?
    var snapshotTrigger: PlaybackVirtualReelSnapshot? = nil
    var collageSelectionPlan: SubtitleCollageSelectionPlan? = nil
    let onCopySelectedText: (String) -> Void
    let onSearchSelectedText: (String) -> Void
    let onExecuteAction: (PlaybackSubtitleFocusActionExecution) -> Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isPlaybackOverlayCovered) private var isCoveredByHigherLayer
    @Environment(\.interfaceLayers) private var interfaceLayers
    @State private var deferredActionTask: Task<Void, Never>?

    var body: some View {
        GeometryReader { geometry in
            let viewportSize = geometry.size
            let reelViewportHeight = max(
                0,
                viewportSize.height - PlaybackSubtitleFocusMetrics.contentInset * 2
            )
            let blocksInteraction = session.pendingKeyboardAction != nil
                || session.activeKeyboardAction != nil
                || session.keyboardNavigationRequest != nil

            ZStack(alignment: .top) {
                PlaybackTheme.subtitleFocusOverlayBackground
                    .allowsHitTesting(false)

                PlaybackSubtitleFocusReelRepresentable(
                    source: source,
                    selectedOrdinal: selectedOrdinal,
                    keyboardNavigationRequest: session.keyboardNavigationRequest,
                    reducesMotion: reduceMotion,
                    isInteractionEnabled: !blocksInteraction,
                    cancelsWheelMotion: session.keyboardNavigationRequest != nil,
                    collageSelectedCueIDs: collageSelectionPlan.map {
                        Set($0.selectedCues.map(\.id))
                    },
                    collageCanSelectAnotherCue: collageSelectionPlan?
                        .canSelectAnotherCue ?? true,
                    onCommitSelection: commitReelSelection,
                    onToggleCollageCueSelection: {
                        _ = session.toggleCollageCueSelection(at: $0)
                    },
                    onCopySelectedText: onCopySelectedText,
                    onSearchSelectedText: onSearchSelectedText,
                    allowsNativeWheelInput: session.allowsNativeWheelInput,
                    allowsNativeScrollbarInput: session.allowsNativeScrollbarInput,
                    onScrollbarDraggingChanged: { isDragging in
                        session.noteScrollbarDragging(isDragging, module: module)
                        if !isDragging {
                            scheduleDeferredActionIfReady()
                        }
                    },
                    onMotionChanged: { isActive in
                        session.noteCueReelMotion(isActive, module: module)
                        if !isActive {
                            scheduleDeferredActionIfReady()
                        }
                    },
                    interfaceLayers: interfaceLayers,
                    menuOwner: .playbackOverlay,
                    isCoveredByHigherLayer: isCoveredByHigherLayer
                )
                .frame(
                    width: viewportSize.width,
                    height: reelViewportHeight,
                    alignment: .top
                )
                .offset(y: PlaybackSubtitleFocusMetrics.contentInset)
            }
            .frame(width: viewportSize.width, height: viewportSize.height)
            .clipped()
            .contentShape(Rectangle())
        }
        .onDisappear {
            deferredActionTask?.cancel()
            deferredActionTask = nil
            session.noteCueReelMotion(false, module: module)
            session.noteScrollbarDragging(false, module: module)
        }
        .onChange(of: snapshotTrigger) { _ in
            scheduleDeferredActionIfReady()
        }
    }

    private func commitReelSelection(
        _ commit: PlaybackVirtualReelSelectionCommit
    ) -> Bool {
        let didCommit = session.commitReelSelection(commit, module: module)
        if didCommit {
            scheduleDeferredActionIfReady()
        }
        return didCommit
    }

    private func scheduleDeferredActionIfReady() {
        deferredActionTask?.cancel()
        deferredActionTask = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled else {
                return
            }
            executeDeferredActionIfReady()
        }
    }

    private func executeDeferredActionIfReady() {
        guard let execution = session.consumeDeferredKeyboardActionIfReady(
            module: module
        ) else {
            return
        }
        _ = onExecuteAction(execution)
    }
}

private struct PlaybackSubtitleFocusPointerShield: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        PlaybackSubtitleFocusPointerShieldView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

private final class PlaybackSubtitleFocusPointerShieldView: NSView {
    override var isOpaque: Bool {
        false
    }

    override var acceptsFirstResponder: Bool {
        false
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func mouseDown(with event: NSEvent) {
        // The complete overlay owns pointer clicks, including its content
        // insets. Cue navigation remains exclusively wheel/scrollbar driven.
    }
}
