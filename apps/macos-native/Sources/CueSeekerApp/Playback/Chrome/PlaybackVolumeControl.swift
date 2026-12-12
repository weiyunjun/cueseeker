import SwiftUI

struct PlaybackVolumeControl: View {
    @ObservedObject var viewModel: PlaybackViewModel
    @ObservedObject var timeline: PlaybackTimelineInteractionStore
    @State private var isHovered = false
    @State private var isSpeakerPressed = false
    private let localizationRevision = AppLocalizationRevisionStore.shared.revision
    @ObservedObject private var localizationObserver = AppLocalizationRevisionStore.shared

    var body: some View {
        let _ = (localizationRevision, localizationObserver.revision)
        let isExpanded = isHovered || timeline.isDraggingVolume
        HStack(spacing: 0) {
            Button {
                viewModel.toggleMute()
            } label: {
                AppIconImage(
                    volumeIcon,
                    size: WorkbenchControlMetrics.redesignControlIconSize
                )
                .foregroundStyle(PlaybackTheme.textPrimary)
                .frame(
                    width: WorkbenchControlMetrics.redesignIconButtonSize,
                    height: WorkbenchControlMetrics.redesignIconButtonSize
                )
                .background(
                    RoundedRectangle(
                        cornerRadius: WorkbenchControlMetrics.redesignCornerRadius,
                        style: .continuous
                    )
                    .fill(
                        isSpeakerPressed && !timeline.isDraggingVolume
                            ? PlaybackTheme.controlPressedBackground
                            : Color.clear
                    )
                )
                .workbenchControlAccessibility(
                    nodeID: AccessibilityNodeID.playerMute,
                    cornerRadius: WorkbenchControlMetrics.redesignCornerRadius,
                    isPlayerChrome: true,
                    onActivate: {
                        viewModel.toggleMute()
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
            .buttonStyle(PressableButtonStyle(isPressed: $isSpeakerPressed))
            .allowsHitTesting(!timeline.isDraggingVolume)
            .focusable(false)
            .workbenchTooltip(
                scenarioID: "player.control.mute",
                label: viewModel.volume <= 0 ? L("tooltip.player.unmute") : L("playback.mute"),
                shortcut: .action(.toggleMute)
            )
            .accessibilityLabel(L("playback.mute"))

            if isExpanded {
                HStack(spacing: WorkbenchControlMetrics.redesignSpacing1) {
                    PlaybackVolumeSlider(
                        volume: Binding(
                            get: { viewModel.volume },
                            set: { viewModel.setVolume($0, showsFeedback: false) }
                        ),
                        timeline: timeline
                    )
                    .frame(
                        width: PlaybackChromeMetrics.volumeSliderWidth,
                        height: WorkbenchControlMetrics.redesignIconButtonSize
                    )

                    Text("\(Int(viewModel.volume.rounded()))%")
                        .font(.system(
                            size: PlaybackChromeMetrics.timeFontSize,
                            weight: .semibold,
                            design: .monospaced
                        ))
                        .foregroundStyle(PlaybackTheme.textPrimary)
                        .monospacedDigit()
                        .frame(
                            width: PlaybackChromeMetrics.volumeValueWidth,
                            alignment: .trailing
                        )
                }
                .padding(.trailing, PlaybackChromeMetrics.volumeTrailingPadding)
                .transition(.opacity)
            }
        }
        .frame(
            width: isExpanded
                ? PlaybackChromeMetrics.volumeExpandedWidth
                : WorkbenchControlMetrics.redesignIconButtonSize,
            height: WorkbenchControlMetrics.redesignIconButtonSize,
            alignment: .leading
        )
        .background(
            RoundedRectangle(
                cornerRadius: WorkbenchControlMetrics.redesignCornerRadius,
                style: .continuous
            )
            .fill(
                isExpanded
                    ? PlaybackTheme.controlHoverBackground
                    : Color.clear
            )
        )
        .onPointerHover { hovering in
            withAnimation(.easeInOut(duration: PlaybackChromeMetrics.volumeExpandDuration)) {
                isHovered = hovering
            }
        }
    }

    private var volumeIcon: AppIcon {
        viewModel.volume <= 0 ? .speakerX : .speakerHigh
    }
}

private struct PlaybackVolumeSlider: View {
    @Binding var volume: Double
    let timeline: PlaybackTimelineInteractionStore

    var body: some View {
        GeometryReader { geometry in
            let width = max(0, geometry.size.width)
            let progress = min(max(volume / 100, 0), 1)
            let thumbSize = PlaybackChromeMetrics.volumeThumbSize
            let trackHeight = PlaybackChromeMetrics.progressTrackHeight

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(PlaybackTheme.progressTrack)
                    .frame(height: trackHeight)

                Capsule()
                    .fill(PlaybackTheme.errorContent)
                    .frame(width: width * progress, height: trackHeight)

                Circle()
                    .fill(PlaybackTheme.errorContent)
                    .frame(width: thumbSize, height: thumbSize)
                    .offset(x: max(0, (width - thumbSize) * progress))
            }
            .frame(height: WorkbenchControlMetrics.redesignIconButtonSize, alignment: .center)
            .contentShape(Rectangle())
            .cueSeekerNativeDragRegion()
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        timeline.isDraggingVolume = true
                        volume = Double(min(max(value.location.x / max(width, 1), 0), 1)) * 100
                    }
                    .onEnded { _ in
                        timeline.isDraggingVolume = false
                    }
            )
        }
        .background {
            if timeline.isDraggingVolume {
                Color.clear
                    .onReceive(NotificationCenter.default.publisher(for: .cueSeekerMousePressEnded)) { _ in
                        timeline.isDraggingVolume = false
                    }
            }
        }
        .onDisappear {
            timeline.isDraggingVolume = false
        }
    }
}
