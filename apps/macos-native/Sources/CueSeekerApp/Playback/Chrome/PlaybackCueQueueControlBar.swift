import AppKit
import SwiftUI

/// Cue queue playback control bar positioned above the left side of the player
/// progress bar during Search and Excerpt cue queue playback.
@MainActor
struct PlaybackCueQueueControlBar: View {
    // Observed so labels and tooltips update immediately when language changes.
    @EnvironmentObject private var localization: AppLocalizationStore
    @ObservedObject var settings: SettingsStore
    let progress: (numerator: String, denominator: String)

    var body: some View {
        let isAutoPauseEnabled = settings.autoPauseAfterCueFinishesEnabled
        let isAutoSwitchEnabled = settings.autoSwitchToNextCuesInPlaylistEnabled

        HStack(spacing: PlaybackChromeMetrics.cueQueueBarItemGap) {
            (
                Text(verbatim: progress.numerator)
                    .foregroundColor(PlaybackTheme.textPrimary)
                + Text(verbatim: "/\(progress.denominator)")
                    .foregroundColor(PlaybackTheme.textSecondary)
            )
            .font(
                .system(
                    size: PlaybackChromeMetrics.timeFontSize,
                    weight: .semibold,
                    design: .monospaced
                )
            )
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.leading, PlaybackChromeMetrics.cueQueueProgressLeadingPadding)
            .frame(height: PlaybackChromeMetrics.cueQueueControlHeight)
            .allowsHitTesting(false)

            PlaybackCueQueueToggleButton(
                label: L("playback.auto_pause"),
                isOn: isAutoPauseEnabled,
                isDisabled: false,
                accessibilityNodeID: AccessibilityNodeID.playerAutoPause,
                accessibilityLabel: L("settings.play.auto_pause"),
                action: {
                    settings.autoPauseAfterCueFinishesEnabled.toggle()
                }
            )
            .workbenchTooltip(
                scenarioID: "player.control.auto_pause",
                label: L("settings.play.auto_pause")
            )

            PlaybackCueQueueToggleButton(
                label: L("playback.auto_switch"),
                isOn: isAutoSwitchEnabled,
                isDisabled: !isAutoPauseEnabled,
                accessibilityNodeID: AccessibilityNodeID.playerAutoSwitch,
                accessibilityLabel: L("settings.play.auto_switch"),
                action: {
                    settings.autoSwitchToNextCuesInPlaylistEnabled.toggle()
                }
            )
            .workbenchTooltip(
                scenarioID: "player.control.auto_switch",
                label: isAutoPauseEnabled
                    ? L("settings.play.auto_switch")
                    : L("tooltip.disabled.settings.play.auto_switch")
            )

            PlaybackCueQueueGapStepper(
                gapMilliseconds: settings.autoSwitchCueSequenceGapMilliseconds,
                isEnabled: isAutoSwitchEnabled,
                canDecrease: settings.canDecreaseAutoSwitchCueSequenceGap,
                canIncrease: settings.canIncreaseAutoSwitchCueSequenceGap,
                onDecrease: {
                    settings.decreaseAutoSwitchCueSequenceGapMilliseconds()
                },
                onIncrease: {
                    settings.increaseAutoSwitchCueSequenceGapMilliseconds()
                }
            )
        }
        .padding(PlaybackChromeMetrics.cueQueueBarPadding)
        .frame(height: PlaybackChromeMetrics.cueQueueBarHeight)
        .background(
            RoundedRectangle(
                cornerRadius: PlaybackChromeMetrics.cueQueueBarRadius,
                style: .continuous
            )
            .fill(PlaybackTheme.menuBackground)
        )
        .contentShape(
            RoundedRectangle(
                cornerRadius: PlaybackChromeMetrics.cueQueueBarRadius,
                style: .continuous
            )
        )
        .onTapGesture {}
        .playerInteractiveRegion()
        .environment(\.workbenchAccessibilitySection, 1)
    }
}

private struct PlaybackCueQueueToggleButton: View {
    let label: String
    let isOn: Bool
    let isDisabled: Bool
    let accessibilityNodeID: String
    let accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        Button {
            guard !isDisabled else {
                return
            }
            action()
        } label: {
            Text(label)
                .font(
                    .system(
                        size: PlaybackChromeMetrics.cueQueueToggleFontSize,
                        weight: .semibold
                    )
                )
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, PlaybackChromeMetrics.cueQueueToggleHorizontalPadding)
                .frame(height: PlaybackChromeMetrics.cueQueueControlHeight)
                .workbenchControlAccessibility(
                    nodeID: accessibilityNodeID,
                    isEnabled: !isDisabled,
                    cornerRadius: PlaybackChromeMetrics.cueQueueControlRadius,
                    isPlayerChrome: true,
                    onActivate: {
                        guard !isDisabled else { return false }
                        action()
                        return true
                    }
                )
                .contentShape(
                    RoundedRectangle(
                        cornerRadius: PlaybackChromeMetrics.cueQueueControlRadius,
                        style: .continuous
                    )
                )
        }
        .buttonStyle(
            PlaybackCueQueueToggleButtonStyle(isOn: isOn)
        )
        .disabled(isDisabled)
        .focusable(false)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(isOn ? "1" : "0")
    }
}

private struct PlaybackCueQueueToggleButtonStyle: ButtonStyle {
    let isOn: Bool
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    private var shape: RoundedRectangle {
        RoundedRectangle(
            cornerRadius: PlaybackChromeMetrics.cueQueueControlRadius,
            style: .continuous
        )
    }

    func makeBody(configuration: Configuration) -> some View {
        let isPressed = configuration.isPressed
        configuration.label
            .foregroundStyle(foregroundColor(isPressed: isPressed))
            .background(shape.fill(backgroundColor(isPressed: isPressed)))
            .overlay(
                shape.strokeBorder(
                    borderColor(isPressed: isPressed),
                    lineWidth: WorkbenchControlMetrics.redesignControlBorderWidth
                )
            )
            .cueSeekerInteractiveControl()
            .onPointerHover { isHovered = $0 }
            .syncButtonPressHover(isPressed, isHovered: $isHovered)
    }

    private func foregroundColor(isPressed: Bool) -> Color {
        guard isEnabled else {
            return PlaybackTheme.textTertiary
        }
        return (isOn || isHovered || isPressed)
            ? PlaybackTheme.textPrimary
            : PlaybackTheme.textSecondary
    }

    private func backgroundColor(isPressed: Bool) -> Color {
        guard isEnabled else {
            return Color.clear
        }
        if isOn {
            if isPressed {
                return PlaybackTheme.cueToggleSelectedPressedBackground
            }
            return isHovered
                ? PlaybackTheme.cueToggleSelectedHoverBackground
                : PlaybackTheme.cueToggleSelectedBackground
        }
        if isPressed {
            return PlaybackTheme.cueTogglePressedBackground
        }
        return isHovered ? PlaybackTheme.cueToggleHoverBackground : Color.clear
    }

    private func borderColor(isPressed: Bool) -> Color {
        guard isEnabled else {
            return PlaybackTheme.cueToggleDisabledBorder
        }
        if isOn {
            return (isHovered || isPressed)
                ? PlaybackTheme.cueToggleSelectedHoverBorder
                : PlaybackTheme.cueToggleSelectedBorder
        }
        return (isHovered || isPressed)
            ? PlaybackTheme.cueToggleHoverBorder
            : PlaybackTheme.cueToggleBorder
    }
}

private struct PlaybackCueQueueGapStepper: View {
    let gapMilliseconds: Int
    let isEnabled: Bool
    let canDecrease: Bool
    let canIncrease: Bool
    let onDecrease: () -> Void
    let onIncrease: () -> Void
    private let localizationRevision = AppLocalizationRevisionStore.shared.revision
    @ObservedObject private var localizationObserver = AppLocalizationRevisionStore.shared

    var body: some View {
        let _ = (localizationRevision, localizationObserver.revision)
        let decreaseLabel = L(
            "tooltip.player.auto_switch_gap.decrease",
            SettingsStore.autoSwitchCueSequenceGapStepMilliseconds
        )
        let decreaseDisabledLabel = L(
            "tooltip.player.auto_switch_gap.decrease.disabled",
            SettingsStore.autoSwitchCueSequenceGapMinimumMilliseconds
        )
        let increaseLabel = L(
            "tooltip.player.auto_switch_gap.increase",
            SettingsStore.autoSwitchCueSequenceGapStepMilliseconds
        )
        let increaseDisabledLabel = L(
            "tooltip.player.auto_switch_gap.increase.disabled",
            SettingsStore.autoSwitchCueSequenceGapMaximumMilliseconds
        )
        let gapText = "\(gapMilliseconds) ms"

        HStack(spacing: 0) {
            PlaybackCueQueueStepperIconButton(
                icon: .minus,
                isDisabled: !isEnabled || !canDecrease,
                accessibilityNodeID: AccessibilityNodeID.playerAutoSwitchGapDecrease,
                accessibilityLabel: decreaseLabel,
                action: onDecrease
            )
            .workbenchTooltip(
                scenarioID: "player.control.auto_switch_gap.decrease",
                isActive: isEnabled,
                label: canDecrease ? decreaseLabel : decreaseDisabledLabel
            )

            (
                Text(verbatim: "\(gapMilliseconds)")
                    .foregroundColor(
                        isEnabled ? PlaybackTheme.textPrimary : PlaybackTheme.textTertiary
                    )
                + Text(verbatim: " ms")
                    .foregroundColor(
                        isEnabled ? PlaybackTheme.textSecondary : PlaybackTheme.textTertiary
                    )
            )
            .font(
                .system(
                    size: PlaybackChromeMetrics.timeFontSize,
                    weight: .semibold,
                    design: .monospaced
                )
            )
            .monospacedDigit()
            .lineLimit(1)
            .frame(
                width: PlaybackChromeMetrics.cueQueueGapValueWidth(
                    maximumMilliseconds: SettingsStore.autoSwitchCueSequenceGapMaximumMilliseconds
                ),
                height: PlaybackChromeMetrics.cueQueueControlHeight,
                alignment: .center
            )
            .allowsHitTesting(false)
            .accessibilityLabel(L("settings.play.auto_switch_gap"))
            .accessibilityValue(gapText)

            PlaybackCueQueueStepperIconButton(
                icon: .plus,
                isDisabled: !isEnabled || !canIncrease,
                accessibilityNodeID: AccessibilityNodeID.playerAutoSwitchGapIncrease,
                accessibilityLabel: increaseLabel,
                action: onIncrease
            )
            .workbenchTooltip(
                scenarioID: "player.control.auto_switch_gap.increase",
                isActive: isEnabled,
                label: canIncrease ? increaseLabel : increaseDisabledLabel
            )
        }
        .frame(height: PlaybackChromeMetrics.cueQueueControlHeight)
        .workbenchTooltip(
            scenarioID: "player.control.auto_switch_gap.disabled",
            isActive: !isEnabled,
            label: L("tooltip.player.auto_switch_gap.disabled")
        )
    }
}

private struct PlaybackCueQueueStepperIconButton: View {
    let icon: AppIcon
    let isDisabled: Bool
    let accessibilityNodeID: String
    let accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        Button {
            guard !isDisabled else {
                return
            }
            action()
        } label: {
            AppIconImage(
                icon,
                size: PlaybackChromeMetrics.cueQueueStepperIconSize
            )
            .frame(
                width: PlaybackChromeMetrics.cueQueueControlHeight,
                height: PlaybackChromeMetrics.cueQueueControlHeight
            )
            .workbenchControlAccessibility(
                nodeID: accessibilityNodeID,
                isEnabled: !isDisabled,
                cornerRadius: PlaybackChromeMetrics.cueQueueControlRadius,
                isPlayerChrome: true,
                onActivate: {
                    guard !isDisabled else { return false }
                    action()
                    return true
                }
            )
            .contentShape(
                RoundedRectangle(
                    cornerRadius: PlaybackChromeMetrics.cueQueueControlRadius,
                    style: .continuous
                )
            )
        }
        .buttonStyle(PlaybackCueQueueStepperIconButtonStyle())
        .disabled(isDisabled)
        .focusable(false)
        .accessibilityLabel(accessibilityLabel)
    }
}

private struct PlaybackCueQueueStepperIconButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(
                isEnabled ? PlaybackTheme.textPrimary : PlaybackTheme.textTertiary
            )
            .background(
                RoundedRectangle(
                    cornerRadius: PlaybackChromeMetrics.cueQueueControlRadius,
                    style: .continuous
                )
                .fill(backgroundColor(isPressed: configuration.isPressed))
            )
            .cueSeekerInteractiveControl()
            .onPointerHover { isHovered = $0 }
            .syncButtonPressHover(configuration.isPressed, isHovered: $isHovered)
    }

    private func backgroundColor(isPressed: Bool) -> Color {
        guard isEnabled else {
            return Color.clear
        }
        if isPressed {
            return PlaybackTheme.controlPressedBackground
        }
        if isHovered {
            return PlaybackTheme.controlHoverBackground
        }
        return Color.clear
    }
}
