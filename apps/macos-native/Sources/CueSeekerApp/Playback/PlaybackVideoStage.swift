import SwiftUI

struct PlaybackVideoStage: View {
    let playbackSurface: AnyView
    @ObservedObject var appState: AppCoordinator
    @ObservedObject var fullscreenManager: PlaybackFullscreenManager
    @ObservedObject var chrome: PlaybackChromeVisibilityModel
    /// A playback layer is open above the stage. The window controls stay
    /// shown for it even while the Player UI is hidden.
    let isLayerOpen: Bool
    let onClose: () -> Void
    @EnvironmentObject private var playback: PlaybackStore
    @EnvironmentObject private var layoutState: WorkbenchLayoutState
    @Environment(\.isDialogOpen) private var isDialogOpen
    @ObservedObject private var localizationObserver = AppLocalizationRevisionStore.shared
    @StateObject private var moreSubmenuState = MenuSubmenuState<PlaybackMoreSubmenu>()
    @State private var subtitleButtonAnchor = MenuAnchorHandle()
    @State private var speedButtonAnchor = MenuAnchorHandle()
    @State private var moreButtonAnchor = MenuAnchorHandle()

    var body: some View {
        GeometryReader { geometry in
            let stageSize = geometry.size
            let frame = aspectFitFrame(
                containerSize: stageSize,
                aspectRatio: videoAspectRatio
            )
            let chromeSnapshot = playback.chromeSnapshot
            let isFullscreenToggleDisabled = !chromeSnapshot.hasPlaybackSelection
                || layoutState.isVideoSizeTransitionInProgress
                || fullscreenManager.isTransitioning
            // Fullscreen keeps the bar; only the window controls leave, to the
            // system titlebar.
            let isTopBarVisible = chrome.isPlayerUIVisible
            let isBottomChromeVisible = chrome.isPlayerUIVisible
            let areWindowControlsVisible = chrome.isPlayerUIVisible || isLayerOpen
            let isSameWindowLayerOpen = isLayerOpen || isDialogOpen
            let stageTapRect = PlaybackChromeMetrics.stageTapInteractiveRect(
                stageSize: stageSize,
                isPlayerUIVisible: chrome.isPlayerUIVisible
            )

            ZStack(alignment: .topLeading) {
                Color.black

                playbackSurface
                    .frame(width: frame.width, height: frame.height)
                    .background(Color.black)
                    .position(x: frame.midX, y: frame.midY)
                    .allowsHitTesting(false)

                Button {
                    appState.workbenchLayout.clearSearchFocus()
                    appState.togglePlaybackFromUser()
                } label: {
                    Color.clear
                        .frame(width: stageTapRect.width, height: stageTapRect.height)
                        .contentShape(Rectangle())
                }
                .buttonStyle(StaticButtonStyle())
                .focusable(false)
                .position(x: stageTapRect.midX, y: stageTapRect.midY)

                LiquidGlassVideoTopBar(
                    title: chromeSnapshot.displayTitle,
                    onReturn: onClose
                )
                .frame(
                    width: stageSize.width,
                    height: WorkbenchControlMetrics.redesignAppTopbarHeight
                )
                .position(
                    x: stageSize.width / 2,
                    y: WorkbenchControlMetrics.redesignAppTopbarHeight / 2
                )
                .opacity(isTopBarVisible ? 1 : 0)
                .allowsHitTesting(isTopBarVisible)
                .accessibilityHidden(!isTopBarVisible)
                .environment(\.isPlayerUIVisible, isTopBarVisible)

                if let viewModel = playback.playbackViewModel {
                    let chromeWidth = max(0, stageSize.width - PlaybackChromeMetrics.horizontalInset * 2)
                    let chromeCenterY = max(
                        PlaybackChromeMetrics.height / 2,
                        stageSize.height - PlaybackChromeMetrics.bottomInset - PlaybackChromeMetrics.height / 2
                    )

                    PlaybackChromeBottomGradient()
                        .frame(
                            width: chromeWidth,
                            height: PlaybackChromeMetrics.height
                        )
                        .position(
                            x: stageSize.width / 2,
                            y: chromeCenterY
                        )
                        .opacity(isBottomChromeVisible ? 1 : 0)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)

                    if chromeSnapshot.isCueQueuePlayback {
                        HStack(spacing: 0) {
                            PlaybackCueQueueControlBar(settings: appState.settings)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, PlaybackChromeMetrics.chromeHorizontalPadding)
                        .frame(
                            width: chromeWidth,
                            height: PlaybackChromeMetrics.cueQueueBarHeight,
                            alignment: .leading
                        )
                        .position(
                            x: stageSize.width / 2,
                            y: PlaybackChromeMetrics.cueQueueBarCenterY(stageHeight: stageSize.height)
                        )
                        .opacity(isBottomChromeVisible ? 1 : 0)
                        .allowsHitTesting(isBottomChromeVisible)
                        .accessibilityHidden(!isBottomChromeVisible)
                        .environment(\.isPlayerUIVisible, isBottomChromeVisible)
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
                    .frame(
                        width: chromeWidth,
                        height: PlaybackChromeMetrics.height,
                        alignment: .bottom
                    )
                    .position(
                        x: stageSize.width / 2,
                        y: chromeCenterY
                    )
                    .opacity(isBottomChromeVisible ? 1 : 0)
                    .allowsHitTesting(isBottomChromeVisible)
                    .accessibilityHidden(!isBottomChromeVisible)
                    .environment(\.isPlayerUIVisible, isBottomChromeVisible)
                }

                PlaybackChromeTrackingView(
                    onViewChanged: { chrome.updatePlayerAreaView($0) },
                    onEntered: { chrome.pointerEnteredPlayerArea(view: $0) },
                    onMoved: { chrome.pointerMovedInPlayerArea(view: $0) },
                    onExited: { chrome.pointerExitedPlayerArea(view: $0) }
                )
                .frame(width: stageSize.width, height: stageSize.height)
                .allowsHitTesting(false)
            }
            .frame(width: stageSize.width, height: stageSize.height)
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
                GeometryReader { proxy in
                    let frames = anchors.map { proxy[$0] }
                    Color.clear
                        .onAppear { chrome.setInteractiveFrames(frames) }
                        .onChange(of: frames) { chrome.setInteractiveFrames($0) }
                }
                .allowsHitTesting(false)
            }
            .onAppear {
                chrome.enterVideoPage()
                chrome.setLayerOpen(isSameWindowLayerOpen)
                playback.pointerVisibility.setVisible(chrome.isPointerVisible)
                AppWindowControls.place(.playback(isVisible: areWindowControlsVisible))
                appState.playbackPageDidAppear()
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
                    appState.selectPlaybackSubtitleMenuItem(position)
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
    ) -> WorkbenchPopoverSubmenuConfiguration<PlaybackMoreSubmenu> {
        switch stageMenu {
        case .speed:
            return WorkbenchPopoverSubmenuConfiguration(
                selectablePositions: { _ in [] },
                submenuTriggerForPosition: { _ in nil },
                onActivateParent: { position in
                    let presets = PlaybackViewModel.speedPresets
                    guard presets.indices.contains(position) else { return }
                    playback.playbackViewModel?.setSpeed(presets[position])
                    playback.closeSpeedMenu()
                },
                onActivateSubmenu: { _, _ in }
            )

        case .subtitle(let menu, _):
            return WorkbenchPopoverSubmenuConfiguration(
                selectablePositions: { _ in [] },
                submenuTriggerForPosition: { _ in nil },
                onActivateParent: { position in
                    guard menu.selectablePositions.contains(position) else { return }
                    appState.selectPlaybackSubtitleMenuItem(position)
                    playback.closeSubtitleMenu()
                },
                onActivateSubmenu: { _, _ in }
            )

        case .more(let menu, _):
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
                    appState.selectPlaybackAudioTrack(index)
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
                    appState.selectPlaybackSubtitleMenuItem(position)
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
                    appState.selectPlaybackAudioTrack(index)
                }
            )
        }
    }

    private var videoAspectRatio: CGFloat {
        let ratio = CGFloat(playback.playbackViewModel?.videoAspectRatio ?? 16 / 9)
        return ratio.isFinite && ratio > 0 ? ratio : 16 / 9
    }

    private func aspectFitFrame(containerSize: CGSize, aspectRatio: CGFloat) -> CGRect {
        guard containerSize.width > 0, containerSize.height > 0 else {
            return .zero
        }

        let containerRatio = containerSize.width / containerSize.height
        let frameSize: CGSize
        if containerRatio > aspectRatio {
            let height = containerSize.height
            frameSize = CGSize(width: height * aspectRatio, height: height)
        } else {
            let width = containerSize.width
            frameSize = CGSize(width: width, height: width / aspectRatio)
        }

        return CGRect(
            x: (containerSize.width - frameSize.width) / 2,
            y: (containerSize.height - frameSize.height) / 2,
            width: frameSize.width,
            height: frameSize.height
        )
    }
}
