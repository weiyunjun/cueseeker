import SwiftUI
import CueSeekerCore

/// The Task panel's dedicated topbar entry across Workbench (`L-01.2`),
/// Video Player (`L-07.1`), and Playback Overlay (`L-08.2`).
///
/// Decouples running state (a bottom bordered progress bar that extends the
/// visual button downward from 32px to 35px while keeping the outer layout
/// slot locked at 32px so icons, badges, and adjacent topbar buttons never
/// shift) from unread finished history count (trailing `TaskCountBadge`).
struct TaskEntryButton: View {
    @ObservedObject var tasks: TaskQueueStore
    /// Surface colors supplied by the hosting topbar (Workbench defaults).
    var iconColor: Color? = nil
    var openIconColor: Color? = nil
    var hoverBackground: Color = WorkbenchRedesignColors.bgHover
    var pressedBackground: Color = WorkbenchRedesignColors.bgPressed
    var openBackground: Color? = nil
    var countBackground: Color = WorkbenchRedesignColors.badgeNeutralBg
    var countHoverBackground: Color? = nil
    var countPressedBackground: Color? = nil
    var countTextColor: Color = WorkbenchRedesignColors.textSecondary
    var isPlayerChrome: Bool = false
    var accessibilityNodeID: String? = nil
    let onOpen: () -> Void

    private let localizationRevision = AppLocalizationRevisionStore.shared.revision
    @ObservedObject private var localizationObserver = AppLocalizationRevisionStore.shared
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false
    @State private var isPressed = false

    var body: some View {
        let _ = (localizationRevision, localizationObserver.revision)
        let runningEntries = tasks.runningEntries
        let isRunning = !runningEntries.isEmpty
        let unreadCount = tasks.unreadTaskCount
        let boxSize = WorkbenchControlMetrics.redesignIconButtonSize
        let iconSize = WorkbenchControlMetrics.redesignControlIconSize
        let edgeInset = (boxSize - iconSize) / 2
        let cornerRadius = WorkbenchControlMetrics.redesignCornerRadius
        let visualHeight = isRunning
            ? WorkbenchControlMetrics.redesignTaskEntryButtonRunningHeight
            : boxSize

        Button(action: onOpen) {
            ZStack(alignment: .topLeading) {
                ZStack(alignment: .top) {
                    AppIconImage(.taskList, size: iconSize)
                        .foregroundStyle(resolvedIconColor)
                        .padding(.top, edgeInset)

                    if isRunning {
                        TaskEntryProgressBar(
                            runningEntries: runningEntries,
                            color: resolvedIconColor,
                            isPlayerChrome: isPlayerChrome
                        )
                        .padding(.top, WorkbenchControlMetrics.redesignTaskEntryProgressTopOffset)
                    }
                }
                .frame(width: iconSize, alignment: .top)
                .padding(.leading, edgeInset)

                if unreadCount > 0 {
                    TaskCountBadge(
                        count: unreadCount,
                        background: resolvedCountBackgroundColor,
                        textColor: resolvedCountTextColor,
                        style: .superscript
                    )
                    .padding(.leading, WorkbenchControlMetrics.redesignTaskEntryBadgeLeadingOffset)
                    .padding(.top, WorkbenchControlMetrics.redesignTaskCountBadgeSuperscriptTopInset)
                    .padding(.trailing, WorkbenchControlMetrics.redesignSpacing1)
                }
            }
            .frame(minWidth: boxSize, alignment: .leading)
            .frame(height: visualHeight, alignment: .top)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(resolvedBackgroundColor)
            )
            .workbenchControlAccessibility(
                nodeID: accessibilityNodeID,
                isEnabled: isEnabled,
                cornerRadius: cornerRadius,
                isPlayerChrome: isPlayerChrome,
                onActivate: {
                    onOpen()
                    return true
                }
            )
            .fixedSize(horizontal: true, vertical: false)
            .contentShape(Rectangle())
            .onPointerHover { isHovered = $0 }
            .workbenchTooltip(
                scenarioID: "topbar.entry.tasks",
                label: L("task.entry"),
                shortcut: .action(.openTasks)
            )
        }
        .buttonStyle(PressableButtonStyle(isPressed: $isPressed, isHovered: $isHovered))
        .focusable(false)
        .onDisappear {
            isHovered = false
            isPressed = false
        }
        .frame(height: boxSize, alignment: .top)
        .accessibilityLabel(L("task.entry"))
        .accessibilityIdentifier("task-entry-button")
    }

    private var resolvedIconColor: Color {
        guard isEnabled else {
            return isPlayerChrome ? PlaybackTheme.textTertiary : WorkbenchRedesignColors.textDisabled
        }
        let restingColor = iconColor ?? (isPlayerChrome ? PlaybackTheme.textPrimary : WorkbenchRedesignColors.textSecondary)
        if tasks.isPanelOpen {
            return openIconColor ?? restingColor
        }
        return restingColor
    }

    private var resolvedBackgroundColor: Color {
        guard isEnabled else {
            return .clear
        }
        if isPressed {
            return pressedBackground
        }
        if tasks.isPanelOpen {
            return openBackground ?? hoverBackground
        }
        if isHovered {
            return hoverBackground
        }
        return .clear
    }

    private var resolvedCountBackgroundColor: Color {
        guard isEnabled else {
            return countBackground.opacity(0.35)
        }
        if isPressed {
            return countPressedBackground ?? countBackground
        }
        if tasks.isPanelOpen || isHovered {
            return countHoverBackground ?? countBackground
        }
        return countBackground
    }

    private var resolvedCountTextColor: Color {
        guard isEnabled else {
            return isPlayerChrome ? PlaybackTheme.textTertiary : WorkbenchRedesignColors.textDisabled
        }
        return countTextColor
    }
}

/// Lightweight progress bar isolated from `TaskEntryButton` and parent topbars
/// so high-frequency `TaskProgressModel` ticks only redraw this 19×4.5px bar.
private struct TaskEntryProgressBar: View {
    let runningEntries: [TaskQueueEntry]
    let color: Color
    let isPlayerChrome: Bool

    var body: some View {
        let determinateEntries = runningEntries.filter { $0.record.kind.hasDeterminateEntryProgress }
        switch determinateEntries.count {
        case 0:
            TaskEntryIndeterminateProgressBar(
                color: color,
                isPlayerChrome: isPlayerChrome
            )
        case 1:
            let entry = determinateEntries[0]
            TaskEntrySingleProgressObserver(
                record: entry.record,
                progress: entry.progress,
                color: color
            )
            .id(entry.id)
        default:
            let first = determinateEntries[0]
            let second = determinateEntries[1]
            TaskEntryDualProgressObserver(
                firstRecord: first.record,
                firstProgress: first.progress,
                secondRecord: second.record,
                secondProgress: second.progress,
                color: color
            )
            .id("\(first.id)-\(second.id)")
        }
    }
}

private struct TaskEntrySingleProgressObserver: View {
    let record: TaskRecord
    @ObservedObject var progress: TaskProgressModel
    let color: Color

    var body: some View {
        TaskEntryDeterminateProgressView(
            fraction: record.runningProgressFraction(progress: progress),
            color: color
        )
    }
}

private struct TaskEntryDualProgressObserver: View {
    let firstRecord: TaskRecord
    @ObservedObject var firstProgress: TaskProgressModel
    let secondRecord: TaskRecord
    @ObservedObject var secondProgress: TaskProgressModel
    let color: Color

    var body: some View {
        let fraction = TaskEntryProgressState.resolve(runningSamples: [
            TaskRunningProgressSample(
                kind: firstRecord.kind,
                fraction: firstRecord.runningProgressFraction(progress: firstProgress)
            ),
            TaskRunningProgressSample(
                kind: secondRecord.kind,
                fraction: secondRecord.runningProgressFraction(progress: secondProgress)
            ),
        ]).determinateFraction ?? 0
        TaskEntryDeterminateProgressView(
            fraction: fraction,
            color: color
        )
    }
}

private struct TaskEntryDeterminateProgressView: View {
    let fraction: Double
    let color: Color

    var body: some View {
        let width = WorkbenchControlMetrics.redesignTaskEntryProgressBarWidth
        let height = WorkbenchControlMetrics.redesignTaskEntryProgressBarHeight
        let borderWidth = WorkbenchControlMetrics.redesignControlBorderWidth
        let innerWidth = max(0, width - borderWidth * 2)
        let clamped = fraction.isFinite ? max(0, min(1, fraction)) : 0
        let fillWidth: CGFloat = clamped <= 0
            ? 0
            : (clamped >= 1 ? width : borderWidth + innerWidth * CGFloat(clamped))

        ZStack(alignment: .leading) {
            if fillWidth > 0 {
                Rectangle()
                    .fill(color)
                    .frame(width: fillWidth, height: height)
            }
        }
        .frame(width: width, height: height, alignment: .leading)
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .strokeBorder(color, lineWidth: borderWidth)
        )
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct TaskEntryIndeterminateProgressBar: View {
    let color: Color
    let isPlayerChrome: Bool

    @Environment(\.isPlayerUIVisible) private var isPlayerUIVisible
    @State private var animationOrigin = Date()

    var body: some View {
        let width = WorkbenchControlMetrics.redesignTaskEntryProgressBarWidth
        let height = WorkbenchControlMetrics.redesignTaskEntryProgressBarHeight
        let borderWidth = WorkbenchControlMetrics.redesignControlBorderWidth
        let innerWidth = max(0, width - borderWidth * 2)
        let innerHeight = max(0, height - borderWidth * 2)
        let sliderWidth = innerWidth * WorkbenchControlMetrics.redesignTaskEntryProgressIndeterminateWidthFraction
        let maxTravel = max(0, innerWidth - sliderWidth)
        let duration = WorkbenchControlMetrics.redesignTaskEntryProgressIndeterminateDuration
        let cycle = duration * 2

        TimelineView(.animation(paused: isPlayerChrome && !isPlayerUIVisible)) { context in
            let elapsed = context.date.timeIntervalSince(animationOrigin)
            let rawPhase = elapsed.truncatingRemainder(dividingBy: cycle)
            let phase = rawPhase < 0 ? rawPhase + cycle : rawPhase
            let linear = phase <= duration
                ? phase / duration
                : 2 - (phase / duration)
            let eased = UnitBezier.easeInEaseOut.value(at: linear)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(color)
                    .frame(width: sliderWidth, height: innerHeight)
                    .offset(x: borderWidth + maxTravel * CGFloat(eased))
            }
            .frame(width: width, height: height, alignment: .leading)
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(color, lineWidth: borderWidth)
            )
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A count beside an icon or a group name. A circle as wide as it is tall at
/// one digit, and a capsule with padding on either side once there are more,
/// with half-circle ends either way. The holder picks the fill and the
/// number's color.
struct TaskCountBadge: View {
    enum Style {
        case regular
        case compact
        case superscript
    }

    let count: Int
    var background: Color = WorkbenchRedesignColors.badgeNeutralBg
    var textColor: Color = WorkbenchRedesignColors.textSecondary
    var style: Style = .regular

    var body: some View {
        let metrics = WorkbenchControlMetrics.self
        let (height, padding, fontSize): (CGFloat, CGFloat, CGFloat) = switch style {
        case .regular:
            (
                metrics.redesignControlIconSize,
                metrics.redesignTaskCountBadgeHorizontalPadding,
                metrics.redesignFontSizeTaskCountBadge
            )
        case .compact:
            (
                metrics.redesignTaskCountBadgeCompactHeight,
                metrics.redesignTaskCountBadgeCompactHorizontalPadding,
                metrics.redesignFontSizeCaption
            )
        case .superscript:
            (
                metrics.redesignTaskCountBadgeSuperscriptHeight,
                metrics.redesignTaskCountBadgeSuperscriptHorizontalPadding,
                metrics.redesignFontSizeTaskCountBadgeSuperscript
            )
        }
        Text(String(count))
            .font(.system(
                size: fontSize,
                weight: metrics.redesignFontWeightTaskCountBadge
            ))
            .foregroundStyle(textColor)
            .padding(.horizontal, count < 10 ? 0 : padding)
            .frame(minWidth: height)
            .frame(height: height)
            .background(Capsule().fill(background))
            .accessibilityIdentifier("task-count-badge")
    }
}
