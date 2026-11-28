import SwiftUI

struct PlaybackVideoStage: View {
    let playbackSurface: AnyView
    let appState: AppCoordinator
    @ObservedObject var fullscreenManager: PlaybackFullscreenManager
    @ObservedObject var chrome: PlaybackChromeVisibilityModel
    /// A playback layer is open above the stage. The window controls stay
    /// shown for it even while the Player UI is hidden.
    let isLayerOpen: Bool
    let onClose: () -> Void
    @EnvironmentObject private var playback: PlaybackStore
    @EnvironmentObject private var layoutState: WorkbenchLayoutState
    @Environment(\.isDialogOpen) private var isDialogOpen
    @Environment(\.isSizeTransitionFrozen) private var isSizeTransitionFrozen
    @ObservedObject private var localizationObserver = AppLocalizationRevisionStore.shared
    @StateObject private var moreSubmenuState = MenuSubmenuState<PlaybackMoreSubmenu>()
    @State private var subtitleButtonAnchor = MenuAnchorHandle()
    @State private var speedButtonAnchor = MenuAnchorHandle()
    @State private var moreButtonAnchor = MenuAnchorHandle()

    var body: some View {
        let chromeSnapshot = playback.chromeSnapshot
        let isFullscreenToggleDisabled = !chromeSnapshot.hasPlaybackSelection
            || layoutState.isVideoSizeTransitionInProgress
            || fullscreenManager.isTransitioning
        // Fullscreen keeps the bar; only the window controls leave, to the
        // system titlebar.
        let isPlayerUIVisible = chrome.isPlayerUIVisible
        let areWindowControlsVisible = isPlayerUIVisible || isLayerOpen
        let isSameWindowLayerOpen = isLayerOpen || isDialogOpen

        ZStack(alignment: .topLeading) {
            Color.black

            playbackSurface
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(false)

            Button {
                guard !isSizeTransitionFrozen else { return }
                appState.workbenchLayout.clearSearchFocus()
                appState.togglePlaybackFromUser()
            } label: {
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(StaticButtonStyle())
            .focusable(false)
            .padding(
                .top,
                isPlayerUIVisible ? WorkbenchControlMetrics.redesignAppTopbarHeight : 0
            )
            .padding(
                .bottom,
                isPlayerUIVisible ? PlaybackChromeMetrics.bottomControlRegionHeight : 0
            )
            .allowsHitTesting(!isSizeTransitionFrozen)

            LiquidGlassVideoTopBar(
                title: chromeSnapshot.displayTitle,
                onReturn: onClose
            )
            .frame(maxWidth: .infinity)
            .frame(height: WorkbenchControlMetrics.redesignAppTopbarHeight)
            .opacity(isPlayerUIVisible ? 1 : 0)
            .allowsHitTesting(isPlayerUIVisible)
            .accessibilityHidden(!isPlayerUIVisible)
            .environment(\.isPlayerUIVisible, isPlayerUIVisible)

            if let viewModel = playback.playbackViewModel {
                PlaybackChromeBottomGradient()
                    .frame(maxWidth: .infinity)
                    .frame(height: PlaybackChromeMetrics.height)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .opacity(isPlayerUIVisible ? 1 : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                if chromeSnapshot.isCueQueuePlayback {
                    PlaybackCueQueueControlBar(
                        settings: appState.settings,
                        progress: chromeSnapshot.cueQueueProgress
                    )
                        .padding(.leading, WorkbenchControlMetrics.redesignSpacing5)
                        .padding(
                            .bottom,
                            PlaybackChromeMetrics.bottomControlRegionHeight
                                + PlaybackChromeMetrics.cueQueueBarBottomGap
                        )
                        .frame(
                            maxWidth: .infinity,
                            maxHeight: .infinity,
                            alignment: .bottomLeading
                        )
                        .opacity(isPlayerUIVisible ? 1 : 0)
                        .allowsHitTesting(isPlayerUIVisible)
                        .accessibilityHidden(!isPlayerUIVisible)
                        .environment(\.isPlayerUIVisible, isPlayerUIVisible)
                }

                PlaybackChromeView(
                    playback: playback,
                    viewModel: viewModel,
                    timeline: playback.timeline,
                    controls: .appState(
                        appState,
                        snapshot: chromeSnapshot,
                        isFullscreen: fullscreenManager.isFullscreen,
                        isFullscreenToggleDisabled: isFullscreenToggleDisabled
                    ),
                    showsBackgroundGradient: false,
                    subtitleButtonAnchor: subtitleButtonAnchor,
                    speedButtonAnchor: speedButtonAnchor,
                    moreButtonAnchor: moreButtonAnchor
                )
                .frame(maxWidth: .infinity)
                .frame(height: PlaybackChromeMetrics.height, alignment: .bottom)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .opacity(isPlayerUIVisible ? 1 : 0)
                .allowsHitTesting(isPlayerUIVisible)
                .accessibilityHidden(!isPlayerUIVisible)
                .environment(\.isPlayerUIVisible, isPlayerUIVisible)
            }

            PlaybackChromeTrackingView(
                onViewChanged: { chrome.updatePlayerAreaView($0) },
                onEntered: { chrome.pointerEnteredPlayerArea(view: $0) },
                onMoved: { chrome.pointerMovedInPlayerArea(view: $0) },
                onExited: { chrome.pointerExitedPlayerArea(view: $0) }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false)
        }
        .environment(\.workbenchAccessibilityScope, .playerStage)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
        // Laid over the whole stage, ahead of the clickable controls'
        // report below, so its items report among them.
        .workbenchPopover(
            item: stageMenuBinding,
            submenuState: moreSubmenuState,
            owner: .playbackPage,
            menuGate: playback.interfaceLayers.menuGate,
            configuration: { stageMenu in
                stageMenuConfiguration(for: stageMenu)
            },
            submenuConfiguration: { stageMenu in
                stageSubmenuConfiguration(for: stageMenu)
            },
            content: { stageMenu, layout, highlight, dismiss in
                stageMenuContent(
                    for: stageMenu,
                    layout: layout,
                    highlight: highlight,
                    dismiss: dismiss
                )
            },
            submenuContent: { stageMenu, openParent, layout, _, submenuHighlight, dismiss in
                stageSubmenuContent(
                    for: stageMenu,
                    openParent: openParent,
                    layout: layout,
                    highlight: submenuHighlight,
                    dismiss: dismiss
                )
            }
        )
        // The clickable controls report their frames: the pointer resting
        // on one keeps the Player UI.
        .overlayPreferenceValue(PlayerInteractiveRegionKey.self) { anchors in
            if chrome.isPlayerUIVisible, !anchors.isEmpty {
                GeometryReader { proxy in
                    let frames = anchors.map { proxy[$0] }
                    Color.clear
                        .onAppear { chrome.setInteractiveFrames(frames) }
                        .onChange(of: frames) { chrome.setInteractiveFrames($0) }
                }
                .allowsHitTesting(false)
            } else {
                Color.clear
                    .allowsHitTesting(false)
                    .onAppear { chrome.setInteractiveFrames([]) }
            }
        }
        .onAppear {
            chrome.enterVideoPage()
            chrome.setLayerOpen(isSameWindowLayerOpen)
            playback.pointerVisibility.setVisible(chrome.isPointerVisible)
            AppWindowControls.place(.playback(isVisible: areWindowControlsVisible))
            playback.playbackPageDidAppear()
        }
        .onChange(of: playback.playbackStatus) { status in
            // The subtitle and More menus list the open video's tracks;
            // another video opening takes the menus with it.
            if status.isOpening {
                playback.closeSubtitleMenu()
                playback.closeMoreMenu()
            }
        }
        .onDisappear {
            playback.closeSubtitleMenu()
            playback.closeMoreMenu()
            chrome.leaveVideoPage()
            playback.pointerVisibility.setVisible(false)
            AppWindowControls.place(.workbench)
        }
        .onChange(of: areWindowControlsVisible) { isVisible in
            AppWindowControls.place(.playback(isVisible: isVisible))
        }
        .onChange(of: isSameWindowLayerOpen) { isOpen in
            chrome.setLayerOpen(isOpen)
        }
        .onReceive(playback.timeline.$isScrubbing) { isScrubbing in
            chrome.setDragging(isScrubbing || playback.timeline.isDraggingVolume)
        }
        .onReceive(playback.timeline.$isDraggingVolume) { isDraggingVolume in
            chrome.setDragging(playback.timeline.isScrubbing || isDraggingVolume)
        }
        .onChange(of: chrome.isPlayerUIVisible) { isVisible in
            // A hidden Player UI takes its menus and tooltips with it.
            if !isVisible {
                chrome.setInteractiveFrames([])
                playback.closeSpeedMenu()
                playback.closeSubtitleMenu()
                playback.closeMoreMenu()
                TooltipCenter.shared.dismiss()
            }
        }
        .onChange(of: chrome.isPointerVisible) { isVisible in
            playback.pointerVisibility.setVisible(isVisible)
        }
        .onChange(of: fullscreenManager.state) { newState in
            if newState == .enteringSystemFullscreen || newState == .activeFullscreen {
                chrome.enteringFullscreen()
            }
        }
    }

    private enum StageMenuItem: Identifiable, Equatable {
        case speed(selectedSpeed: Double, localeRevision: Int)
        case subtitle(menu: PlaybackSubtitleMenu, localeRevision: Int)
        case more(menu: PlaybackMoreMenu, localeRevision: Int)

        var id: String {
            switch self {
            case .speed: return "speed"
            case .subtitle: return "subtitle"
            case .more: return "more"
            }
        }
    }

    private var stageMenuBinding: Binding<StageMenuItem?> {
        let localeRevision = localizationObserver.revision
        return Binding(
            get: {
                if playback.isSpeedMenuOpen,
                   let viewModel = playback.playbackViewModel
                {
                    return .speed(selectedSpeed: viewModel.playbackSpeed, localeRevision: localeRevision)
                }
                if let menu = playback.subtitleMenu {
                    return .subtitle(menu: menu, localeRevision: localeRevision)
                }
                if let menu = playback.moreMenu {
                    return .more(menu: menu, localeRevision: localeRevision)
                }
                return nil
            },
            set: { next in
                if next == nil {
                    closeActiveStageMenu()
                }
            }
        )
    }

    private var suppressesStageMenuInteraction: Bool {
        playback.interfaceLayers.isOpen(.commandPanel)
    }

    private func closeActiveStageMenu() {
        playback.closeSpeedMenu()
        playback.closeSubtitleMenu()
        playback.closeMoreMenu()
    }

    private func stageMenuConfiguration(for stageMenu: StageMenuItem) -> WorkbenchPopoverConfiguration {
        switch stageMenu {
        case .speed:
            return WorkbenchPopoverConfiguration(
                anchor: .handle(speedButtonAnchor),
                kind: .playerSpeedMenu,
                gap: PlaybackChromeMetrics.speedMenuGap,
                boundary: .stageAboveAnchor(),
                selectablePositions: Array(PlaybackViewModel.speedPresets.indices),
                initiallySuppressed: true,
                marksPlayerInteractiveRegion: true,
                telemetry: ("player_speed_menu", "chrome_speed_button"),
                onActivate: { position in
                    let presets = PlaybackViewModel.speedPresets
                    guard presets.indices.contains(position) else { return }
                    playback.playbackViewModel?.setSpeed(presets[position])
                    playback.closeSpeedMenu()
                },
                onDismiss: {
                    playback.closeSpeedMenu()
                }
            )

        case .subtitle(let menu, _):
            let suppresses = suppressesStageMenuInteraction
            return WorkbenchPopoverConfiguration(
                anchor: .handle(subtitleButtonAnchor),
                kind: .playerSubtitleMenu,
                gap: PlaybackChromeMetrics.speedMenuGap,
                boundary: .stageAboveAnchor(),
                selectablePositions: menu.selectablePositions,
                initiallySuppressed: true,
                marksPlayerInteractiveRegion: true,
                telemetry: ("player_subtitle_menu", "chrome_subtitle_button"),
                resolveWrappedSizeAndLayout: { roomWidth, boundsHeight, anchorWidth in
                    let dummyHighlight = MenuHighlightModel()
                    return PlaybackChromeSubtitleMenuPanel.measureLayout(
                        menu: menu,
                        roomWidth: roomWidth,
                        boundsHeight: boundsHeight,
                        anchorWidth: anchorWidth,
                        suppressesInteraction: suppresses,
                        highlight: dummyHighlight
                    )
                },
                onActivate: { position in
                    guard menu.selectablePositions.contains(position) else { return }
                    playback.selectPlaybackSubtitleMenuItem(position)
                    playback.closeSubtitleMenu()
                },
                onDismiss: {
                    playback.closeSubtitleMenu()
                }
            )

        case .more:
            return WorkbenchPopoverConfiguration(
                anchor: .handle(moreButtonAnchor),
                kind: .playerMoreMenu,
                gap: PlaybackChromeMetrics.speedMenuGap,
                boundary: .stageAboveAnchor(),
                selectablePositions: [PlaybackMoreSubmenu.audioTrack.rawValue],
                initiallySuppressed: true,
                marksPlayerInteractiveRegion: true,
                telemetry: ("player_more_menu", "chrome_more_button"),
                onDismiss: {
                    playback.closeMoreMenu()
                }
            )
        }
    }

    private func stageSubmenuConfiguration(
        for stageMenu: StageMenuItem
    ) -> WorkbenchPopoverSubmenuConfiguration<PlaybackMoreSubmenu>? {
        guard case .more(let menu, _) = stageMenu else {
            return nil
        }
        let suppresses = suppressesStageMenuInteraction
        return WorkbenchPopoverSubmenuConfiguration(
            selectablePositions: { _ in Array(menu.audioTracks.names.indices) },
            allPositions: { _ in
                let count = menu.audioTracks.names.count
                return count == 0 ? [0] : Array(0..<count)
            },
            initiallySuppressed: true,
            submenuTriggerForPosition: { position in
                PlaybackMoreSubmenu(rawValue: position)
            },
            onActivateSubmenu: { _, index in
                playback.selectPlaybackAudioTrack(index)
                playback.closeMoreMenu()
            },
            resolveSubmenuLayout: { parentMenuFrame, triggerFrame, visibleRect, _, submenuHighlight in
                PlaybackChromeAudioTrackSubmenu.resolveLayout(
                    menu: menu,
                    parentMenuFrame: parentMenuFrame,
                    triggerFrame: triggerFrame,
                    visibleRect: visibleRect,
                    suppressesInteraction: suppresses,
                    highlight: submenuHighlight
                )
            }
        )
    }

    @ViewBuilder
    private func stageMenuContent(
        for stageMenu: StageMenuItem,
        layout: WorkbenchPopoverLayout,
        highlight: MenuHighlightModel,
        dismiss: @escaping () -> Void
    ) -> some View {
        switch stageMenu {
        case .speed(let selectedSpeed, _):
            PlaybackChromeSpeedMenu(
                selectedSpeed: selectedSpeed,
                maximumHeight: layout.maximumHeight,
                suppressesInteraction: suppressesStageMenuInteraction,
                highlight: highlight,
                onSelect: { speed in
                    dismiss()
                    playback.playbackViewModel?.setSpeed(speed)
                }
            )

        case .subtitle(let menu, _):
            PlaybackChromeSubtitleMenuPanel(
                menu: menu,
                maximumHeight: layout.maximumHeight,
                itemWidth: layout.wrappedItemWidth,
                suppressesInteraction: suppressesStageMenuInteraction,
                highlight: highlight,
                onSelect: { position in
                    dismiss()
                    playback.selectPlaybackSubtitleMenuItem(position)
                }
            )

        case .more:
            PlaybackChromeMorePanel(
                submenuState: moreSubmenuState,
                suppressesInteraction: suppressesStageMenuInteraction,
                highlight: highlight
            )
        }
    }

    @ViewBuilder
    private func stageSubmenuContent(
        for stageMenu: StageMenuItem,
        openParent _: PlaybackMoreSubmenu,
        layout: WorkbenchPopoverLayout,
        highlight: MenuHighlightModel,
        dismiss: @escaping () -> Void
    ) -> some View {
        if case .more(let menu, _) = stageMenu {
            PlaybackChromeAudioTrackSubmenu(
                menu: menu,
                maximumHeight: layout.maximumHeight,
                itemWidth: layout.wrappedItemWidth,
                suppressesInteraction: suppressesStageMenuInteraction,
                highlight: highlight,
                onSelect: { index in
                    dismiss()
                    playback.selectPlaybackAudioTrack(index)
                }
            )
        }
    }
}
