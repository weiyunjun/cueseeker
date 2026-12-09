import AppKit
import CoreText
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

        PlaybackCueQueueRowsLayout(spacing: PlaybackChromeMetrics.cueQueueBarRowGap) {
            HStack(alignment: .center, spacing: 0) {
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

                if let source {
                    Spacer(minLength: PlaybackChromeMetrics.cueQueueInfoRowGap)
                    sourceRow(for: source)
                } else {
                    Spacer(minLength: 0)
                }
            }
            .padding(.leading, PlaybackChromeMetrics.cueQueueProgressLeadingPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: PlaybackChromeMetrics.cueQueueInfoRowHeight)
            .allowsHitTesting(false)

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

    struct SourceLabelMetrics {
        let line: CTLine
        let width: CGFloat
        let ascent: CGFloat
        let descent: CGFloat

        var contentSize: CGSize {
            CGSize(width: ceil(width), height: ceil(ascent + descent))
        }
    }

    static func sourceLabelNSFont(for locale: Locale = AppLocalization.locale) -> NSFont {
        let size = PlaybackChromeMetrics.cueQueueSourceFontSize
        let identifier = locale.identifier.replacingOccurrences(of: "_", with: "-")
        let fontName: String?
        if identifier.hasPrefix("zh-Hant") {
            fontName = "PingFangTC-Medium"
        } else if identifier.hasPrefix("zh-Hans") {
            fontName = "PingFangSC-Medium"
        } else {
            fontName = nil
        }
        guard let fontName, let baseFont = NSFont(name: fontName, size: size) else {
            return .systemFont(ofSize: size, weight: .medium)
        }
        let descriptor = baseFont.fontDescriptor.addingAttributes([
            .featureSettings: [[
                NSFontDescriptor.FeatureKey.typeIdentifier: kTextSpacingType,
                NSFontDescriptor.FeatureKey.selectorIdentifier: kMonospacedTextSelector,
            ]]
        ])
        return NSFont(descriptor: descriptor, size: size) ?? baseFont
    }

    static func makeSourceLabelLine(
        text: String,
        locale: Locale = AppLocalization.locale
    ) -> SourceLabelMetrics {
        let attributed = NSAttributedString(
            string: text,
            attributes: [
                .font: sourceLabelNSFont(for: locale),
                .foregroundColor: NSColor.white.withAlphaComponent(0.62),
            ]
        )
        let line = CTLineCreateWithAttributedString(attributed)
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
        return SourceLabelMetrics(line: line, width: width, ascent: ascent, descent: descent)
    }

    private func sourceRow(for source: PlaybackCueQueueSource) -> some View {
        let locale = AppLocalization.locale
        let sourceLabel = L("playback.cue_queue.source_label")
        // Full-width CJK colon already carries optical trailing whitespace;
        // ASCII "Source:" adds --spacing-1 (4px) before the category icon.
        let labelTrailingGap: CGFloat = sourceLabel.hasSuffix("：")
            ? 0
            : PlaybackChromeMetrics.cueQueueSourceGap

        return HStack(spacing: 0) {
            PlaybackCueQueueSourceLabelView(text: sourceLabel, locale: locale)
                .fixedSize()
                .padding(.trailing, labelTrailingGap)

            AppIconImage(
                source.icon,
                size: PlaybackChromeMetrics.cueQueueSourceIconSize
            )
            .padding(.trailing, PlaybackChromeMetrics.cueQueueSourceGap)

            Text(verbatim: source.displayText)
                .font(
                    .system(
                        size: PlaybackChromeMetrics.cueQueueSourceFontSize,
                        weight: .medium
                    )
                )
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
        .foregroundStyle(PlaybackTheme.textSecondary)
        .environment(\.locale, locale)
    }
}

private struct PlaybackCueQueueSourceLabelView: NSViewRepresentable {
    let text: String
    let locale: Locale

    func makeNSView(context: Context) -> PlaybackCueQueueSourceLabelNSView {
        PlaybackCueQueueSourceLabelNSView(text: text, locale: locale)
    }

    func updateNSView(_ nsView: PlaybackCueQueueSourceLabelNSView, context: Context) {
        nsView.update(text: text, locale: locale)
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        nsView: PlaybackCueQueueSourceLabelNSView,
        context: Context
    ) -> CGSize? {
        nsView.intrinsicContentSize
    }
}

private final class PlaybackCueQueueSourceLabelNSView: NSView {
    private var text: String
    private var localeIdentifier: String
    private var metrics: PlaybackCueQueueControlBar.SourceLabelMetrics

    init(text: String, locale: Locale) {
        self.text = text
        self.localeIdentifier = locale.identifier
        self.metrics = PlaybackCueQueueControlBar.makeSourceLabelLine(
            text: text,
            locale: locale
        )
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    override var intrinsicContentSize: NSSize {
        metrics.contentSize
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    func update(text: String, locale: Locale) {
        guard self.text != text || self.localeIdentifier != locale.identifier else {
            return
        }
        self.text = text
        self.localeIdentifier = locale.identifier
        self.metrics = PlaybackCueQueueControlBar.makeSourceLabelLine(
            text: text,
            locale: locale
        )
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let cgContext = NSGraphicsContext.current?.cgContext else {
            return
        }
        cgContext.saveGState()
        cgContext.textMatrix = .identity
        let lineHeight = metrics.ascent + metrics.descent
        cgContext.textPosition = CGPoint(
            x: 0,
            y: (bounds.height - lineHeight) * 0.5 + metrics.descent
        )
        CTLineDraw(metrics.line, cgContext)
        cgContext.restoreGState()
    }
}

/// Stacks the read-only info row (progress + source) above the bottom controls
/// row, locking the top row's width strictly to the bottom row's intrinsic
/// width so progress digit changes and long source names never widen the bar.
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

private struct PlaybackCueQueueToggleButton: View {
    let label: String
    let isOn: Bool
    let isDisabled: Bool
    let accessibilityNodeID: String
    let accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        let showsChecked = isOn && !isDisabled
        Button {
            guard !isDisabled else {
                return
            }
            action()
        } label: {
            HStack(spacing: WorkbenchControlMetrics.redesignSpacing1) {
                AppIconImage(
                    showsChecked ? .checkCircle : .circle,
                    size: PlaybackChromeMetrics.cueQueueToggleIconSize,
                    weight: showsChecked ? .fill : .regular
                )
                Text(label)
                    .font(
                        .system(
                            size: PlaybackChromeMetrics.cueQueueToggleFontSize,
                            weight: WorkbenchControlMetrics.redesignFontWeightControl
                        )
                    )
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.leading, WorkbenchControlMetrics.redesignSpacing1)
            .padding(.trailing, WorkbenchControlMetrics.redesignSpacing2)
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
            PlaybackCueQueueToggleButtonStyle(isOn: showsChecked)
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
        guard isEnabled else {
            return PlaybackTheme.textTertiary
        }
        if isHovered || isPressed {
            return PlaybackTheme.textPrimary
        }
        return isOn ? PlaybackTheme.cueControlActive : PlaybackTheme.textSecondary
    }

    private func backgroundColor(isPressed: Bool) -> Color {
        guard isEnabled else {
            return Color.clear
        }
        if isPressed {
            return PlaybackTheme.cueTogglePressedBackground
        }
        return isHovered ? PlaybackTheme.cueToggleHoverBackground : Color.clear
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
        let shape = RoundedRectangle(
            cornerRadius: PlaybackChromeMetrics.cueQueueControlRadius,
            style: .continuous
        )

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

            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(verbatim: "\(gapMilliseconds)")
                    .font(
                        .system(
                            size: PlaybackChromeMetrics.timeFontSize,
                            weight: .semibold,
                            design: .monospaced
                        )
                    )
                    .monospacedDigit()
                    .foregroundStyle(
                        isEnabled
                            ? PlaybackTheme.cueControlActive
                            : PlaybackTheme.textTertiary
                    )
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .center)

                Text(verbatim: "ms")
                    .font(
                        .system(
                            size: PlaybackChromeMetrics.timeFontSize,
                            weight: .regular
                        )
                    )
                    .foregroundStyle(
                        isEnabled
                            ? PlaybackTheme.textSecondary
                            : PlaybackTheme.textTertiary
                    )
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.trailing, WorkbenchControlMetrics.redesignSpacing2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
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
        .padding(.horizontal, WorkbenchControlMetrics.redesignNumberStepperPadding)
        .frame(
            width: PlaybackChromeMetrics.cueQueueGapStepperWidth(
                maximumMilliseconds: SettingsStore.autoSwitchCueSequenceGapMaximumMilliseconds
            ),
            height: PlaybackChromeMetrics.cueQueueControlHeight
        )
        .background(
            shape
                .fill(
                    isEnabled
                        ? PlaybackTheme.cueStepperBackground
                        : PlaybackTheme.cueStepperDisabledBackground
                )
                .overlay(
                    shape.strokeBorder(
                        isEnabled
                            ? PlaybackTheme.cueStepperBorder
                            : PlaybackTheme.cueStepperDisabledBorder,
                        lineWidth: WorkbenchControlMetrics.redesignControlBorderWidth
                    )
                )
        )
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
                width: PlaybackChromeMetrics.cueQueueStepperButtonSize,
                height: PlaybackChromeMetrics.cueQueueStepperButtonSize
            )
            .workbenchControlAccessibility(
                nodeID: accessibilityNodeID,
                isEnabled: !isDisabled,
                cornerRadius: WorkbenchControlMetrics.redesignNumberStepperButtonRadius,
                isPlayerChrome: true,
                onActivate: {
                    guard !isDisabled else { return false }
                    action()
                    return true
                }
            )
            .contentShape(
                RoundedRectangle(
                    cornerRadius: WorkbenchControlMetrics.redesignNumberStepperButtonRadius,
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
        let isPressed = configuration.isPressed
        configuration.label
            .foregroundStyle(foregroundColor(isPressed: isPressed))
            .background(
                RoundedRectangle(
                    cornerRadius: WorkbenchControlMetrics.redesignNumberStepperButtonRadius,
                    style: .continuous
                )
                .fill(backgroundColor(isPressed: isPressed))
            )
            .cueSeekerInteractiveControl()
            .onPointerHover { isHovered = $0 }
            .syncButtonPressHover(isPressed, isHovered: $isHovered)
    }

    private func foregroundColor(isPressed: Bool) -> Color {
        guard isEnabled else {
            return PlaybackTheme.textTertiary
        }
        return (isHovered || isPressed)
            ? PlaybackTheme.textPrimary
            : PlaybackTheme.textSecondary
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
