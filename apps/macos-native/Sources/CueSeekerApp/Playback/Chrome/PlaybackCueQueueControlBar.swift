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
    let source: PlaybackCueQueueSource?

    var body: some View {
        let isAutoPauseEnabled = settings.autoPauseAfterCueFinishesEnabled
        let isAutoSwitchEnabled = settings.autoSwitchToNextCuesInPlaylistEnabled
        let isPinned = settings.isCueQueueControlBarPinned
        let pinTooltipLabel = isPinned
            ? L("tooltip.player.cue_queue.unpin")
            : L("tooltip.player.cue_queue.pin")

        HStack(alignment: .center, spacing: PlaybackChromeMetrics.cueQueueBarColumnGap) {
            (
                Text(verbatim: progress.numerator)
                    .foregroundColor(PlaybackTheme.textPrimary)
                + Text(verbatim: "/\(progress.denominator)")
                    .foregroundColor(PlaybackTheme.textSecondary)
            )
            .font(
                .system(
                    size: PlaybackChromeMetrics.cueQueueProgressFontSize,
                    weight: .semibold,
                    design: .monospaced
                )
            )
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.leading, PlaybackChromeMetrics.cueQueueProgressLeadingPadding)
            .frame(maxHeight: .infinity, alignment: .center)
            .allowsHitTesting(false)

            PlaybackCueQueueRowsLayout(spacing: PlaybackChromeMetrics.cueQueueBarRowGap) {
                HStack(spacing: PlaybackChromeMetrics.cueQueueTopRowGap) {
                    if let source {
                        sourceRow(for: source)
                    } else {
                        Spacer(minLength: 0)
                    }

                    PlaybackCueQueuePinButton(
                        isPinned: isPinned,
                        accessibilityLabel: pinTooltipLabel,
                        action: {
                            settings.isCueQueueControlBarPinned.toggle()
                        }
                    )
                    .workbenchTooltip(
                        scenarioID: "player.control.cue_queue_pin",
                        label: pinTooltipLabel
                    )
                }
                .frame(height: PlaybackChromeMetrics.cueQueueControlHeight)
                .environment(\.workbenchAccessibilityGroup, 0)

                HStack(spacing: PlaybackChromeMetrics.cueQueueBarItemGap) {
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
                .frame(height: PlaybackChromeMetrics.cueQueueControlHeight)
                .environment(\.workbenchAccessibilityGroup, 1)
            }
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

    private func sourceRow(for source: PlaybackCueQueueSource) -> some View {
        let sourceLabel = L("playback.cue_queue.source_label")
        // Full-width CJK colon already carries optical trailing whitespace;
        // ASCII "Source:" adds --spacing-1 (4px) before the category icon.
        let labelTrailingGap: CGFloat = sourceLabel.hasSuffix("：")
            ? 0
            : PlaybackChromeMetrics.cueQueueSourceGap

        return HStack(spacing: 0) {
            Text(sourceLabel)
                .font(
                    .system(
                        size: PlaybackChromeMetrics.cueQueueSourceFontSize,
                        weight: .medium
                    )
                )
                .foregroundStyle(PlaybackTheme.textSecondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.trailing, labelTrailingGap)

            AppIconImage(
                source.icon,
                size: PlaybackChromeMetrics.cueQueueSourceIconSize
            )
            .foregroundStyle(PlaybackTheme.textSecondary)
            .padding(.trailing, PlaybackChromeMetrics.cueQueueSourceGap)

            Text(verbatim: source.displayText)
                .font(
                    .system(
                        size: PlaybackChromeMetrics.cueQueueSourceFontSize,
                        weight: .medium
                    )
                )
                .foregroundStyle(PlaybackTheme.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
                .workbenchTruncatedTextTooltip(
                    scenarioID: "truncated.player.cue_queue_source",
                    text: source.displayText,
                    font: .systemFont(
                        ofSize: PlaybackChromeMetrics.cueQueueSourceFontSize,
                        weight: .medium
                    )
                )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: PlaybackChromeMetrics.cueQueueControlHeight)
        .allowsHitTesting(false)
    }
}

/// Stacks the cue queue top row (source + pin) above the bottom controls row,
/// locking the top row's width strictly to the bottom row's intrinsic width so
/// long source names tail-truncate instead of widening the control bar.
private struct PlaybackCueQueueRowsLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        guard subviews.count == 2 else {
            return .zero
        }
        let bottomSize = subviews[1].sizeThatFits(.unspecified)
        let topSize = subviews[0].sizeThatFits(
            ProposedViewSize(width: bottomSize.width, height: nil)
        )
        return CGSize(
            width: bottomSize.width,
            height: topSize.height + spacing + bottomSize.height
        )
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        guard subviews.count == 2 else {
            return
        }
        let bottomSize = subviews[1].sizeThatFits(.unspecified)
        let topSize = subviews[0].sizeThatFits(
            ProposedViewSize(width: bounds.width, height: nil)
        )
        subviews[0].place(
            at: CGPoint(x: bounds.minX, y: bounds.minY),
            proposal: ProposedViewSize(width: bounds.width, height: topSize.height)
        )
        subviews[1].place(
            at: CGPoint(x: bounds.minX, y: bounds.minY + topSize.height + spacing),
            proposal: ProposedViewSize(width: bounds.width, height: bottomSize.height)
        )
    }
}

private struct PlaybackCueQueuePinButton: View {
    let isPinned: Bool
    let accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            AppIconImage(
                .pushPin,
                size: PlaybackChromeMetrics.cueQueuePinIconSize,
                weight: isPinned ? .fill : .regular
            )
            .frame(
                width: PlaybackChromeMetrics.cueQueueControlHeight,
                height: PlaybackChromeMetrics.cueQueueControlHeight
            )
            .workbenchControlAccessibility(
                nodeID: AccessibilityNodeID.playerCueQueuePin,
                isEnabled: true,
                cornerRadius: PlaybackChromeMetrics.cueQueueControlRadius,
                isPlayerChrome: true,
                onActivate: {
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
        .buttonStyle(PlaybackCueQueuePinButtonStyle(isPinned: isPinned))
        .focusable(false)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(isPinned ? "1" : "0")
    }
}

private struct PlaybackCueQueuePinButtonStyle: ButtonStyle {
    let isPinned: Bool
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        let isPressed = configuration.isPressed
        configuration.label
            .foregroundStyle(foregroundColor(isPressed: isPressed))
            .background(
                RoundedRectangle(
                    cornerRadius: PlaybackChromeMetrics.cueQueueControlRadius,
                    style: .continuous
                )
                .fill(backgroundColor(isPressed: isPressed))
            )
            .cueSeekerInteractiveControl()
            .onPointerHover { isHovered = $0 }
            .syncButtonPressHover(isPressed, isHovered: $isHovered)
    }

    private func foregroundColor(isPressed: Bool) -> Color {
        (isPinned || isHovered || isPressed)
            ? PlaybackTheme.textPrimary
            : PlaybackTheme.textSecondary
    }

    private func backgroundColor(isPressed: Bool) -> Color {
        if isPinned {
            if isPressed {
                return PlaybackTheme.cueToggleSelectedPressedBackground
            }
            return isHovered
                ? PlaybackTheme.cueToggleSelectedHoverBackground
                : PlaybackTheme.cueToggleSelectedBackground
        }
        if isPressed {
            return PlaybackTheme.controlPressedBackground
        }
        return isHovered ? PlaybackTheme.controlHoverBackground : Color.clear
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
