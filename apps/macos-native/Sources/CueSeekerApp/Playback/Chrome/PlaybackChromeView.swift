import AppKit
import CueSeekerCore
import SwiftUI

@MainActor
struct PlaybackChromeControls {
    var isVideoPlaylist: Bool = false
    let canGoPrevious: Bool
    let goPrevious: () -> Void
    let togglePlayPause: () -> Void
    let canGoNext: Bool
    let goNext: () -> Void
    var openPlaybackOverlay: () -> Void = {}
    let repeatCurrentCue: () -> Void
    let isFullscreen: Bool
    let isFullscreenToggleDisabled: Bool
    let toggleFullscreen: () -> Void
    let toggleSubtitleMenu: () -> Void
    let toggleMoreMenu: () -> Void
}

@MainActor
extension PlaybackChromeControls {
    static func appState(
        _ appState: AppCoordinator,
        snapshot: PlaybackChromeSnapshot,
        isFullscreen: Bool,
        isFullscreenToggleDisabled: Bool,
        fullscreenAction: (() -> Void)? = nil
    ) -> PlaybackChromeControls {
        PlaybackChromeControls(
            isVideoPlaylist: snapshot.isVideoPlaylist,
            canGoPrevious: snapshot.canGoPrevious,
            goPrevious: { appState.playback.cancelHoldFreezeSession(); appState.goPrevious() },
            togglePlayPause: appState.togglePlaybackFromUser,
            canGoNext: snapshot.canGoNext,
            goNext: { appState.playback.cancelHoldFreezeSession(); appState.goNext() },
            openPlaybackOverlay: { _ = appState.openPlaybackSubtitleFocusFromUser() },
            repeatCurrentCue: { _ = appState.playback.repeatCurrentPlaylistCue() },
            isFullscreen: isFullscreen,
            isFullscreenToggleDisabled: isFullscreenToggleDisabled,
            toggleFullscreen: fullscreenAction ?? {
                appState.playback.togglePlaybackFullscreenFromUser()
            },
            toggleSubtitleMenu: { appState.playback.togglePlaybackSubtitleMenu() },
            toggleMoreMenu: { appState.playback.togglePlaybackMoreMenu() }
        )
    }
}

struct PlaybackChromeBottomGradient: View {
    var body: some View {
        LinearGradient(
            colors: [
                PlaybackTheme.topbarGradientEnd,
                PlaybackTheme.topbarGradientStart,
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .allowsHitTesting(false)
    }
}

@MainActor
struct PlaybackChromeView: View {
    // Observed so the copy below is re-read when the language changes.
    @EnvironmentObject private var localization: AppLocalizationStore
    @Environment(\.isPlayerUIVisible) private var isPlayerUIVisible
    @ObservedObject var playback: PlaybackStore
    let settings: SettingsStore
    let viewModel: PlaybackViewModel
    let timeline: PlaybackTimelineInteractionStore
    let controls: PlaybackChromeControls
    var showsBackgroundGradient: Bool = true
    var subtitleButtonAnchor = MenuAnchorHandle()
    var speedButtonAnchor = MenuAnchorHandle()
    var moreButtonAnchor = MenuAnchorHandle()

    var body: some View {
        chromeSurface
            .frame(height: PlaybackChromeMetrics.height, alignment: .bottom)
            .onDisappear {
                playback.closeSpeedMenu()
                playback.closeSubtitleMenu()
            }
    }

    /// Toggling the menu goes through the store, which also seeds the highlight
    /// with the speed already in effect.
    private var isSpeedMenuVisibleBinding: Binding<Bool> {
        Binding(
            get: { playback.isSpeedMenuOpen },
            set: { isVisible in
                if isVisible {
                    playback.openSpeedMenu()
                } else {
                    playback.closeSpeedMenu()
                }
            }
        )
    }

    private var chromeSurface: some View {
        VStack(spacing: 0) {
            scrubberRow

            HStack(spacing: 0) {
                leftGroup

                Spacer(minLength: 0)

                rightGroup
            }
            .padding(.horizontal, PlaybackChromeMetrics.chromeHorizontalPadding)
            .frame(height: PlaybackChromeMetrics.bottomControlsRowHeight)
            .padding(.bottom, PlaybackChromeMetrics.chromeBottomPadding)
            .environment(\.workbenchAccessibilityGroup, 1)
        }
        .environment(\.workbenchAccessibilitySection, 2)
        .background(
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {}
        )
        .padding(.top, PlaybackChromeMetrics.timeButtonTopOverflow)
        .playerInteractiveRegion()
        .padding(.top, PlaybackChromeMetrics.progressTopPadding - PlaybackChromeMetrics.timeButtonTopOverflow)
        .background(
            Group {
                if showsBackgroundGradient {
                    PlaybackChromeBottomGradient()
                }
            }
        )
    }

    private var scrubberRow: some View {
        GeometryReader { rowGeometry in
            HStack(spacing: 0) {
                if isPlayerUIVisible {
                    PlaybackProgressLeadingAndScrubber(
                        viewModel: viewModel,
                        timeline: timeline,
                        scrubTimeStore: timeline.scrubTimeStore,
                        windowWidth: rowGeometry.size.width
                    )
                    .padding(
                        .trailing,
                        PlaybackChromeMetrics.progressTimeGap - PlaybackChromeMetrics.timeButtonHorizontalPadding
                    )
                } else {
                    Spacer(minLength: 0)
                }

                PlaybackRightTimeModeButton(
                    viewModel: viewModel,
                    scrubTimeStore: timeline.scrubTimeStore,
                    settings: settings,
                    isPlayerUIVisible: isPlayerUIVisible,
                    accessibilityLabel: L("playback.time_display_mode")
                )
            }
            .frame(height: PlaybackChromeMetrics.progressHitAreaHeight, alignment: .center)
            .padding(.leading, PlaybackChromeMetrics.progressRowHorizontalPadding)
            .padding(
                .trailing,
                PlaybackChromeMetrics.progressRowHorizontalPadding - PlaybackChromeMetrics.timeButtonHorizontalPadding
            )
            .coordinateSpace(name: PlaybackProgressScrubber.windowCoordinateSpaceName)
        }
        .frame(height: PlaybackChromeMetrics.progressHitAreaHeight)
        .environment(\.workbenchAccessibilityGroup, 0)
    }

    private var previousTooltipLabel: String {
        if controls.isVideoPlaylist {
            return controls.canGoPrevious
                ? L("tooltip.player.previous.video")
                : L("tooltip.player.previous.video.disabled")
        }
        return controls.canGoPrevious
            ? L("tooltip.player.previous.cue")
            : L("tooltip.player.previous.cue.disabled")
    }

    private var nextTooltipLabel: String {
        if controls.isVideoPlaylist {
            return controls.canGoNext
                ? L("tooltip.player.next.video")
                : L("tooltip.player.next.video.disabled")
        }
        return controls.canGoNext
            ? L("tooltip.player.next.cue")
            : L("tooltip.player.next.cue.disabled")
    }

    private var leftGroup: some View {
        HStack(spacing: PlaybackChromeMetrics.controlsGap) {
            PlaybackPlayPauseChromeButton(
                viewModel: viewModel,
                action: controls.togglePlayPause
            )

            PlaybackChromeIconButton(
                icon: .skipBack,
                iconWeight: .fill,
                isDisabled: !controls.canGoPrevious,
                accessibilityNodeID: AccessibilityNodeID.playerPrevious,
                accessibilityLabel: L("playback.previous_video"),
                action: controls.goPrevious
            )
            .workbenchTooltip(
                scenarioID: "player.control.previous",
                label: previousTooltipLabel,
                shortcut: controls.canGoPrevious ? .action(.previous) : .none
            )

            PlaybackChromeIconButton(
                icon: .skipForward,
                iconWeight: .fill,
                isDisabled: !controls.canGoNext,
                accessibilityNodeID: AccessibilityNodeID.playerNext,
                accessibilityLabel: L("playback.next_video"),
                action: controls.goNext
            )
            .workbenchTooltip(
                scenarioID: "player.control.next",
                label: nextTooltipLabel,
                shortcut: controls.canGoNext ? .action(.next) : .none
            )

            PlaybackVolumeControl(
                viewModel: viewModel,
                timeline: timeline
            )
        }
    }

    private var rightGroup: some View {
        HStack(spacing: PlaybackChromeMetrics.controlsGap) {
            PlaybackChromeIconButton(
                icon: .list,
                accessibilityNodeID: AccessibilityNodeID.playerPlaybackOverlay,
                accessibilityLabel: L("tooltip.player.playback_overlay"),
                action: controls.openPlaybackOverlay
            )
            .workbenchTooltip(
                scenarioID: "player.control.playback_overlay",
                label: L("tooltip.player.playback_overlay"),
                shortcut: .action(.openPlaybackOverlay)
            )

            PlaybackChromeIconButton(
                icon: .repeatIcon,
                accessibilityNodeID: AccessibilityNodeID.playerRepeat,
                accessibilityLabel: L("playback.repeat"),
                action: controls.repeatCurrentCue
            )
            .workbenchTooltip(
                scenarioID: "player.control.repeat",
                label: L("playback.repeat"),
                shortcut: .action(.repeatCue)
            )

            PlaybackChromeIconButton(
                icon: .camera,
                accessibilityNodeID: AccessibilityNodeID.playerCopyScreenshot,
                accessibilityLabel: L("playback.copy_screenshot"),
                action: viewModel.copyCurrentFrameScreenshot
            )
            .workbenchTooltip(
                scenarioID: "player.control.copy_screenshot",
                label: L("tooltip.player.copy_screenshot"),
                shortcut: .action(.copyScreenshot)
            )

            PlaybackSubtitlesChromeButton(
                viewModel: viewModel,
                isOpen: playback.subtitleMenu != nil,
                accessibilityLabel: L("playback.subtitles"),
                action: controls.toggleSubtitleMenu
            )
            .background(MenuAnchorProbe(handle: subtitleButtonAnchor))

            speedControl

            PlaybackChromeIconButton(
                icon: .dotsThreeVertical,
                isOpen: playback.moreMenu != nil,
                accessibilityNodeID: AccessibilityNodeID.playerMoreMenu,
                accessibilityLabel: L("playback.more"),
                action: controls.toggleMoreMenu
            )
            .background(MenuAnchorProbe(handle: moreButtonAnchor))

            PlaybackChromeIconButton(
                icon: controls.isFullscreen ? .cornersIn : .cornersOut,
                isDisabled: controls.isFullscreenToggleDisabled,
                accessibilityNodeID: AccessibilityNodeID.playerFullscreen,
                accessibilityLabel: L("playback.fullscreen"),
                action: controls.toggleFullscreen
            )
            .workbenchTooltip(
                scenarioID: "player.control.fullscreen",
                label: controls.isFullscreenToggleDisabled
                    ? L("tooltip.player.fullscreen.disabled")
                    : (controls.isFullscreen
                        ? L("tooltip.player.fullscreen.exit")
                        : L("tooltip.player.fullscreen.enter")),
                shortcut: controls.isFullscreenToggleDisabled ? .none : .action(.toggleFullscreen)
            )
        }
    }

    private var speedControl: some View {
        PlaybackSpeedChromeButton(
            viewModel: viewModel,
            isSpeedMenuVisible: isSpeedMenuVisibleBinding
        )
        .workbenchTooltip(
            scenarioID: "player.control.speed",
            isActive: !playback.isSpeedMenuOpen,
            label: L("tooltip.player.speed")
        )
        .background(MenuAnchorProbe(handle: speedButtonAnchor))
    }
}

private struct PlaybackPlayPauseChromeButton: View {
    @ObservedObject var viewModel: PlaybackViewModel
    let action: () -> Void
    private let localizationRevision = AppLocalizationRevisionStore.shared.revision
    @ObservedObject private var localizationObserver = AppLocalizationRevisionStore.shared

    var body: some View {
        let _ = (localizationRevision, localizationObserver.revision)
        let label = viewModel.isPlaying ? L("playback.pause") : L("playback.play")
        PlaybackChromeIconButton(
            icon: viewModel.isPlaying ? .pause : .play,
            iconWeight: .fill,
            accessibilityNodeID: AccessibilityNodeID.playerPlayPause,
            accessibilityLabel: label,
            action: action
        )
        .workbenchTooltip(
            scenarioID: "player.control.play_pause",
            label: label,
            shortcut: .action(.playPause)
        )
    }
}

private struct PlaybackSubtitlesChromeButton: View {
    @ObservedObject var viewModel: PlaybackViewModel
    let isOpen: Bool
    let accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        PlaybackChromeIconButton(
            icon: viewModel.areSubtitlesVisible ? .subtitles : .subtitlesSlash,
            isOpen: isOpen,
            accessibilityNodeID: AccessibilityNodeID.playerSubtitlesMenu,
            accessibilityLabel: accessibilityLabel,
            action: action
        )
    }
}

extension PlaybackChromeMetrics {
    static func displayedSeconds(for rawTime: Double) -> Int {
        MediaDetailFormatter.playbackDisplayedSeconds(for: rawTime)
    }

    static func formattedRightTime(
        currentSeconds: Int,
        duration: Double,
        showsRemainingTime: Bool
    ) -> String {
        let totalSeconds = displayedSeconds(for: duration)
        if showsRemainingTime {
            let remainingSeconds = max(0, totalSeconds - max(0, currentSeconds))
            let formatted = MediaDetailFormatter.formattedPlaybackTime(
                seconds: remainingSeconds,
                videoDurationSeconds: totalSeconds
            )
            return "-\(formatted)"
        }
        return MediaDetailFormatter.formattedPlaybackTime(
            seconds: totalSeconds,
            videoDurationSeconds: totalSeconds
        )
    }
}

private struct PlaybackProgressLeadingAndScrubber: View {
    @ObservedObject var viewModel: PlaybackViewModel
    @ObservedObject var timeline: PlaybackTimelineInteractionStore
    @ObservedObject var scrubTimeStore: PlaybackTimelineScrubTimeStore
    let windowWidth: CGFloat?

    var body: some View {
        let durationSeconds = PlaybackChromeMetrics.displayedSeconds(for: viewModel.duration)
        let currentSeconds = PlaybackChromeMetrics.displayedSeconds(
            for: scrubTimeStore.scrubTime ?? viewModel.displayedCurrentTime
        )
        HStack(spacing: PlaybackChromeMetrics.progressTimeGap) {
            ZStack(alignment: .leading) {
                Text(verbatim: MediaDetailFormatter.playbackTimeSlotPlaceholder(
                    videoDurationSeconds: durationSeconds,
                    includesNegativeSign: false
                ))
                .hidden()
                .accessibilityHidden(true)

                Text(verbatim: MediaDetailFormatter.formattedPlaybackTime(
                    seconds: currentSeconds,
                    videoDurationSeconds: durationSeconds
                ))
            }
            .font(.system(
                size: PlaybackChromeMetrics.timeFontSize,
                weight: .semibold,
                design: .monospaced
            ))
            .monospacedDigit()
            .foregroundStyle(PlaybackTheme.textPrimary)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)

            PlaybackProgressScrubber(
                viewModel: viewModel,
                timeline: timeline,
                windowWidth: windowWidth
            )
        }
        .frame(height: PlaybackChromeMetrics.progressHitAreaHeight)
    }
}

private struct PlaybackRightTimeModeButton: View {
    let viewModel: PlaybackViewModel
    let scrubTimeStore: PlaybackTimelineScrubTimeStore
    @ObservedObject var settings: SettingsStore
    let isPlayerUIVisible: Bool
    let accessibilityLabel: String

    @State private var isHovered = false
    @State private var isPressed = false

    var body: some View {
        let toggleTimeMode = { settings.showsPlayerRemainingTime.toggle() }
        let shape = RoundedRectangle(
            cornerRadius: PlaybackChromeMetrics.cueQueueControlRadius,
            style: .continuous
        )
        let fillColor = isPressed
            ? PlaybackTheme.cueTogglePressedBackground
            : (isHovered ? PlaybackTheme.cueToggleHoverBackground : Color.clear)
        Button(action: toggleTimeMode) {
            Group {
                if isPlayerUIVisible {
                    PlaybackRightTimeDisplayText(
                        viewModel: viewModel,
                        scrubTimeStore: scrubTimeStore,
                        showsRemainingTime: settings.showsPlayerRemainingTime
                    )
                } else {
                    PlaybackRightTimeDisplayText.slot(
                        currentSeconds: 0,
                        duration: 0,
                        showsRemainingTime: settings.showsPlayerRemainingTime
                    )
                }
            }
            .font(.system(
                size: PlaybackChromeMetrics.timeFontSize,
                weight: .semibold,
                design: .monospaced
            ))
            .monospacedDigit()
            .foregroundStyle(PlaybackTheme.textPrimary)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, PlaybackChromeMetrics.timeButtonHorizontalPadding)
            .frame(height: PlaybackChromeMetrics.timeButtonHeight)
            .background(shape.fill(fillColor))
            .workbenchControlAccessibility(
                nodeID: AccessibilityNodeID.playerTimeMode,
                cornerRadius: PlaybackChromeMetrics.cueQueueControlRadius,
                isPlayerChrome: true,
                onActivate: {
                    toggleTimeMode()
                    return true
                }
            )
            .contentShape(shape)
        }
        .buttonStyle(PressableButtonStyle(isPressed: $isPressed, isHovered: $isHovered))
        .focusable(false)
        .accessibilityLabel(accessibilityLabel)
        .fixedSize(horizontal: true, vertical: false)
        .onPointerHover { isHovered = $0 }
        .frame(height: PlaybackChromeMetrics.progressHitAreaHeight, alignment: .center)
        .onChange(of: isPlayerUIVisible) { visible in
            if !visible {
                isHovered = false
                isPressed = false
            }
        }
    }
}

private struct PlaybackRightTimeDisplayText: View {
    @ObservedObject var viewModel: PlaybackViewModel
    @ObservedObject var scrubTimeStore: PlaybackTimelineScrubTimeStore
    let showsRemainingTime: Bool

    var body: some View {
        Self.slot(
            currentSeconds: PlaybackChromeMetrics.displayedSeconds(
                for: scrubTimeStore.scrubTime ?? viewModel.displayedCurrentTime
            ),
            duration: viewModel.duration,
            showsRemainingTime: showsRemainingTime
        )
    }

    @ViewBuilder
    static func slot(currentSeconds: Int, duration: Double, showsRemainingTime: Bool) -> some View {
        ZStack(alignment: .trailing) {
            Text(verbatim: MediaDetailFormatter.playbackTimeSlotPlaceholder(
                videoDurationSeconds: PlaybackChromeMetrics.displayedSeconds(for: duration),
                includesNegativeSign: true
            ))
            .hidden()
            .accessibilityHidden(true)

            Text(verbatim: PlaybackChromeMetrics.formattedRightTime(
                currentSeconds: currentSeconds,
                duration: duration,
                showsRemainingTime: showsRemainingTime
            ))
        }
    }
}

private struct PlaybackSpeedChromeButton: View {
    @ObservedObject var viewModel: PlaybackViewModel
    @Binding var isSpeedMenuVisible: Bool
    private let localizationRevision = AppLocalizationRevisionStore.shared.revision
    @ObservedObject private var localizationObserver = AppLocalizationRevisionStore.shared

    var body: some View {
        let _ = (localizationRevision, localizationObserver.revision)
        Button {
            isSpeedMenuVisible.toggle()
        } label: {
            Text(PlaybackViewModel.formatSpeed(viewModel.playbackSpeed))
                .font(.system(size: PlaybackChromeMetrics.timeFontSize, weight: .semibold))
                .monospacedDigit()
                .padding(.horizontal, PlaybackChromeMetrics.speedButtonHorizontalPadding)
                .frame(height: WorkbenchControlMetrics.redesignIconButtonSize)
                .workbenchControlAccessibility(
                    nodeID: AccessibilityNodeID.playerSpeedMenu,
                    cornerRadius: WorkbenchControlMetrics.redesignCornerRadius,
                    isPlayerChrome: true,
                    onActivate: {
                        isSpeedMenuVisible.toggle()
                        return true
                    }
                )
                .contentShape(
                    RoundedRectangle(
                        cornerRadius: WorkbenchControlMetrics.redesignCornerRadius,
                        style: .continuous
                    )
                )
        }
        .buttonStyle(
            PlaybackSpeedChromeButtonStyle(
                isOpen: isSpeedMenuVisible
            )
        )
        .focusable(false)
        .accessibilityLabel(L("playback.speed"))
        .fixedSize(horizontal: true, vertical: false)
        .frame(
            height: WorkbenchControlMetrics.redesignIconButtonSize,
            alignment: .center
        )
    }
}

private struct PlaybackSpeedChromeButtonStyle: ButtonStyle {
    var isOpen = false
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(foregroundColor)
            .background(
                RoundedRectangle(
                    cornerRadius: WorkbenchControlMetrics.redesignCornerRadius,
                    style: .continuous
                )
                .fill(backgroundColor(isPressed: configuration.isPressed))
            )
            .cueSeekerInteractiveControl()
            .onPointerHover { isHovered = $0 }
            .syncButtonPressHover(configuration.isPressed, isHovered: $isHovered)
    }

    private var foregroundColor: Color {
        isEnabled ? PlaybackTheme.textPrimary : PlaybackTheme.textTertiary
    }

    private func backgroundColor(isPressed: Bool) -> Color {
        guard isEnabled else {
            return Color.clear
        }
        if isPressed {
            return PlaybackTheme.controlPressedBackground
        }
        if isHovered || isOpen {
            return PlaybackTheme.controlHoverBackground
        }
        return Color.clear
    }
}
