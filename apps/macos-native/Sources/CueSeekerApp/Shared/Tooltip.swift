import AppKit
import Combine
import CueSeekerCore
import SwiftUI

enum TooltipSurface: Equatable, Hashable, CaseIterable, Sendable {
    case main
    case settings
}

enum TooltipShortcut: Equatable, Sendable {
    case none
    case fixed(String)
    case action(PlaybackShortcutAction)

    private static let modifierCharacters: Set<Character> = ["⌃", "⌥", "⇧", "⌘"]

    @MainActor
    func resolvedKeycaps(keymap: PlaybackShortcutKeymap) -> [PlaybackCueFooterKeycap] {
        switch self {
        case .none:
            return []
        case .fixed(let text):
            return Self.parseFixedKeycaps(text)
        case .action(let action):
            return keymap.effectiveKey(for: action)?.keycaps ?? []
        }
    }

    private static func parseFixedKeycaps(_ raw: String) -> [PlaybackCueFooterKeycap] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return []
        }
        var caps: [PlaybackCueFooterKeycap] = []
        var remainder = Substring(trimmed)
        while let first = remainder.first, modifierCharacters.contains(first) {
            caps.append(.text(String(first)))
            remainder = remainder.dropFirst()
        }
        let mainKey = String(remainder).trimmingCharacters(in: .whitespacesAndNewlines)
        if mainKey == "↩" {
            caps.append(.returnKey)
        } else if !mainKey.isEmpty {
            caps.append(.text(mainKey))
        }
        return caps
    }
}

enum TooltipContent: Equatable {
    case standard(label: String, shortcut: TooltipShortcut)
    case cueState(SubtitleTableCueState)

    var isEmpty: Bool {
        switch self {
        case .standard(let label, _):
            return label.isEmpty
        case .cueState(let state):
            return state == .normal
        }
    }
}

struct TooltipActiveItem: Equatable {
    let targetID: UUID
    let surface: TooltipSurface
    let scenarioID: String
    var anchorRect: CGRect
    var content: TooltipContent
    var isPlayerChrome: Bool = false
}

enum TooltipGeometry {
    static let gap: CGFloat = WorkbenchControlMetrics.redesignSpacing2
    static let windowSafeMargin: CGFloat = WorkbenchControlMetrics.redesignSpacing2
    static let topSafeMargin: CGFloat = max(
        windowSafeMargin,
        WorkbenchControlMetrics.redesignAppTopbarHeight
    )
    static let maxWidth: CGFloat = WorkbenchControlMetrics.redesignTooltipMaxWidth
    static let truncatedTextMaxWidth: CGFloat = max(
        0,
        maxWidth - WorkbenchControlMetrics.redesignControlPaddingX * 2
    )
    static let inlineShortcutSpacing: CGFloat = 6
    static let keycapTrailingPadding: CGFloat =
        (WorkbenchControlMetrics.redesignHeight - WorkbenchControlMetrics.redesignKeycapHeight) / 2
    static let keycapSpacing: CGFloat = WorkbenchControlMetrics.redesignSpacing1

    static func frame(
        anchor: CGRect,
        size: CGSize,
        visibleRect: CGRect
    ) -> CGRect {
        let minX = visibleRect.minX + windowSafeMargin
        let maxX = max(minX, visibleRect.maxX - windowSafeMargin - size.width)
        let minY = visibleRect.minY + topSafeMargin
        let maxY = max(minY, visibleRect.maxY - windowSafeMargin - size.height)

        let preferredX = anchor.midX - size.width / 2
        let x = min(max(preferredX, minX), maxX)

        let preferredTopY = anchor.minY - gap - size.height
        let y: CGFloat
        if preferredTopY >= minY {
            y = min(preferredTopY, maxY)
        } else {
            let preferredBottomY = anchor.maxY + gap
            y = min(max(preferredBottomY, minY), maxY)
        }

        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }
}

enum TooltipSuppressionReason: Equatable {
    case interaction
    case scroll
}

struct TooltipHoveredTarget: Equatable {
    var item: TooltipActiveItem
    var hoverDelay: TimeInterval
    var targetID: UUID { item.targetID }
}

/// Pure delay-group state machine aligned with `FloatingDelayGroup`: manages
/// initial hover delay, timestamp-based cross-target skip window, and
/// interaction-driven suppression/wake without event monitors.
struct TooltipDelayGroupState: Equatable {
    private(set) var activeItem: TooltipActiveItem?
    private(set) var hoveredTarget: TooltipHoveredTarget?
    private(set) var suppressedTargetID: UUID?
    private(set) var suppressionReason: TooltipSuppressionReason?
    private(set) var suppressedAtMoveGeneration: UInt64?
    private(set) var lastHoverDismissedAt: Date?

    func isWithinSkipWindow(
        at now: Date = Date(),
        skipWindowDelay: TimeInterval = TooltipCenter.defaultSkipWindowDelay
    ) -> Bool {
        activeItem != nil || lastHoverDismissedAt.map { now.timeIntervalSince($0) <= skipWindowDelay } == true
    }

    /// Returns `true` to schedule delayed show, `false` to cancel any pending
    /// hover task, or `nil` when the same hovered target only updated geometry/copy.
    mutating func hoverBegan(
        _ target: TooltipHoveredTarget,
        isBlocked: Bool,
        isSuppressed: Bool,
        currentMoveGeneration: UInt64 = 0,
        now: Date = Date(),
        skipWindowDelay: TimeInterval = TooltipCenter.defaultSkipWindowDelay
    ) -> Bool? {
        guard !target.item.content.isEmpty,
              target.item.anchorRect.width > 0, target.item.anchorRect.height > 0
        else {
            _ = hoverEnded(targetID: target.targetID, allowSkipWindow: false, now: now)
            return false
        }
        if isBlocked || isSuppressed {
            if hoveredTarget?.targetID != target.targetID {
                let preservedInteractionGeneration = suppressionReason == .interaction
                    ? suppressedAtMoveGeneration
                    : nil
                dismiss()
                if let preservedInteractionGeneration {
                    suppressionReason = .interaction
                    suppressedAtMoveGeneration = preservedInteractionGeneration
                }
            } else {
                lastHoverDismissedAt = nil
            }
            return false
        }
        if hoveredTarget?.targetID == target.targetID {
            hoveredTarget = target
            if activeItem?.targetID == target.targetID { activeItem = target.item }
            return nil
        }

        let preservesStationaryInteraction = suppressionReason == .interaction
            && suppressedAtMoveGeneration == currentMoveGeneration
        if preservesStationaryInteraction {
            suppressedTargetID = target.targetID
        } else if suppressedTargetID != target.targetID {
            suppressedTargetID = nil
            suppressionReason = nil
            suppressedAtMoveGeneration = nil
        }
        hoveredTarget = target
        let shouldSkipDelay = isWithinSkipWindow(at: now, skipWindowDelay: skipWindowDelay)
        lastHoverDismissedAt = nil

        guard suppressedTargetID != target.targetID else {
            activeItem = nil
            return false
        }
        activeItem = shouldSkipDelay ? target.item : nil
        return !shouldSkipDelay
    }

    @discardableResult
    mutating func updateAnchor(
        targetID: UUID, anchorRect: CGRect, content: TooltipContent? = nil, now: Date = Date()
    ) -> Bool {
        guard var current = hoveredTarget, current.targetID == targetID else { return false }
        let nextContent = content ?? current.item.content
        guard !nextContent.isEmpty, anchorRect.width > 0, anchorRect.height > 0 else {
            return hoverEnded(targetID: targetID, allowSkipWindow: false, now: now)
        }
        current.item.anchorRect = anchorRect
        current.item.content = nextContent
        hoveredTarget = current
        if activeItem?.targetID == targetID { activeItem = current.item }
        return false
    }

    @discardableResult
    mutating func hoverEnded(targetID: UUID, allowSkipWindow: Bool, now: Date = Date()) -> Bool {
        if suppressedTargetID == targetID {
            suppressedTargetID = nil
            suppressionReason = nil
            suppressedAtMoveGeneration = nil
        }
        let didClearHovered = hoveredTarget?.targetID == targetID
        if didClearHovered { hoveredTarget = nil }
        if activeItem?.targetID == targetID {
            activeItem = nil
            lastHoverDismissedAt = allowSkipWindow ? now : nil
        } else if !allowSkipWindow && hoveredTarget == nil && activeItem == nil {
            lastHoverDismissedAt = nil
        }
        return didClearHovered
    }

    mutating func hideImmediately(
        moveGenerationCheckpoint: UInt64,
        reason: TooltipSuppressionReason = .interaction
    ) {
        lastHoverDismissedAt = nil
        activeItem = nil
        if let currentTargetID = hoveredTarget?.targetID {
            let preservesInteraction = suppressedTargetID == currentTargetID
                && suppressionReason == .interaction
                && reason == .scroll
            suppressedTargetID = currentTargetID
            suppressionReason = preservesInteraction ? .interaction : reason
            suppressedAtMoveGeneration = moveGenerationCheckpoint
        } else if reason == .interaction {
            suppressedTargetID = nil
            suppressionReason = .interaction
            suppressedAtMoveGeneration = moveGenerationCheckpoint
        } else if suppressionReason != .interaction {
            suppressedTargetID = nil
            suppressionReason = nil
            suppressedAtMoveGeneration = nil
        }
    }

    mutating func clearInteractionSuppression() {
        guard suppressionReason == .interaction else { return }
        suppressedTargetID = nil
        suppressionReason = nil
        suppressedAtMoveGeneration = nil
    }

    mutating func pointerMoved(
        currentMoveGeneration: UInt64, isBlocked: Bool, isSuppressed: Bool, hasPendingHoverTask: Bool
    ) -> TooltipHoveredTarget? {
        if suppressedTargetID == nil,
           let checkpoint = suppressedAtMoveGeneration,
           currentMoveGeneration != checkpoint
        {
            suppressionReason = nil
            suppressedAtMoveGeneration = nil
        }
        guard !isBlocked, !isSuppressed,
              let target = hoveredTarget, suppressedTargetID == target.targetID,
              suppressedAtMoveGeneration.map({ currentMoveGeneration != $0 }) ?? true
        else { return nil }
        suppressedTargetID = nil
        suppressionReason = nil
        suppressedAtMoveGeneration = nil
        lastHoverDismissedAt = nil
        return (activeItem == nil && !hasPendingHoverTask) ? target : nil
    }

    mutating func scrollDebounceSettled(
        isBlocked: Bool, isSuppressed: Bool, hasPendingHoverTask: Bool
    ) -> TooltipHoveredTarget? {
        guard !isBlocked, !isSuppressed,
              let target = hoveredTarget,
              suppressedTargetID == target.targetID,
              suppressionReason == .scroll
        else { return nil }
        suppressedTargetID = nil
        suppressionReason = nil
        suppressedAtMoveGeneration = nil
        lastHoverDismissedAt = nil
        return (activeItem == nil && !hasPendingHoverTask) ? target : nil
    }

    mutating func completeScheduledShow(for targetID: UUID, isBlocked: Bool, isSuppressed: Bool) {
        guard !isBlocked, !isSuppressed,
              let current = hoveredTarget, current.targetID == targetID, suppressedTargetID != targetID
        else { return }
        activeItem = current.item
    }

    mutating func dismiss() {
        lastHoverDismissedAt = nil
        hoveredTarget = nil
        suppressedTargetID = nil
        suppressionReason = nil
        suppressedAtMoveGeneration = nil
        activeItem = nil
    }
}

@MainActor
final class TooltipCenter: ObservableObject {
    static let shared = TooltipCenter()
    nonisolated static let defaultHoverDelay: TimeInterval = WorkbenchControlMetrics.redesignTooltipHoverDelay
    nonisolated static let defaultSkipWindowDelay: TimeInterval = WorkbenchControlMetrics.redesignTooltipSkipWindowDelay

    typealias HoveredTarget = TooltipHoveredTarget

    @Published private(set) var activeItems: [TooltipSurface: TooltipActiveItem] = [:]
    private var states: [TooltipSurface: TooltipDelayGroupState] = [:]
    private var hoverTasks: [TooltipSurface: Task<Void, Never>] = [:]

    init() {}

    func activeItem(for surface: TooltipSurface) -> TooltipActiveItem? {
        activeItems[surface]
    }

    func hoveredTarget(for surface: TooltipSurface) -> HoveredTarget? {
        states[surface]?.hoveredTarget
    }

    func suppressedTargetID(for surface: TooltipSurface) -> UUID? {
        states[surface]?.suppressedTargetID
    }

    private func targetSurfaces(for surface: TooltipSurface?) -> [TooltipSurface] {
        surface.map { [$0] } ?? TooltipSurface.allCases
    }

    private var isBlocked: Bool {
        PointerHoverSession.hasActivePress()
            || WorkbenchStaticTextSelectionCoordinator.shared.isDraggingSelection
    }

    private func isSuppressed(for surface: TooltipSurface) -> Bool {
        PointerHoverScrollState.shared.isHoverBlocked
            || PointerHoverScrollState.shared.isTransitionHoverSuppressed(for: surface)
    }

    static func anchorRect(in window: NSWindow?, windowRect: CGRect?) -> CGRect? {
        guard let contentHeight = window?.contentView?.bounds.height,
              let windowRect, !windowRect.isNull, windowRect.width > 0, windowRect.height > 0
        else { return nil }
        return CGRect(
            x: windowRect.minX, y: contentHeight - windowRect.maxY,
            width: windowRect.width, height: windowRect.height
        )
    }

    func syncHover(
        targetID: UUID, isHovered: Bool, isActive: Bool,
        surface: TooltipSurface = .main, scenarioID: String?,
        window: NSWindow?, windowRect: CGRect?,
        content: TooltipContent, hoverDelay: TimeInterval = TooltipCenter.defaultHoverDelay,
        isPlayerChrome: Bool = false, allowSkipWindow: Bool = true
    ) {
        guard isHovered, isActive, let scenarioID, !scenarioID.isEmpty,
              let anchorRect = Self.anchorRect(in: window, windowRect: windowRect) else {
            hoverEnded(
                targetID: targetID,
                surface: surface,
                allowSkipWindow: allowSkipWindow && isActive && !isHovered
            )
            return
        }
        hoverBegan(
            targetID: targetID, surface: surface, scenarioID: scenarioID,
            anchorRect: anchorRect, content: content, hoverDelay: hoverDelay, isPlayerChrome: isPlayerChrome
        )
    }

    func hoverBegan(
        targetID: UUID, surface: TooltipSurface = .main, scenarioID: String,
        anchorRect: CGRect, content: TooltipContent,
        hoverDelay: TimeInterval = TooltipCenter.defaultHoverDelay, isPlayerChrome: Bool = false
    ) {
        let target = HoveredTarget(
            item: TooltipActiveItem(
                targetID: targetID, surface: surface, scenarioID: scenarioID,
                anchorRect: anchorRect, content: content, isPlayerChrome: isPlayerChrome
            ),
            hoverDelay: hoverDelay
        )
        let shouldSchedule = states[surface, default: TooltipDelayGroupState()].hoverBegan(
            target,
            isBlocked: isBlocked,
            isSuppressed: isSuppressed(for: surface),
            currentMoveGeneration: PointerHoverScrollState.shared.pointerMoveGeneration
        )
        if let shouldSchedule {
            cancelHoverTask(for: surface)
            if shouldSchedule { scheduleShow(for: target) }
        }
        syncActiveItem(for: surface)
    }

    func updateAnchor(
        targetID: UUID,
        surface: TooltipSurface? = nil,
        anchorRect: CGRect,
        content: TooltipContent? = nil
    ) {
        for targetSurface in targetSurfaces(for: surface) {
            if states[targetSurface]?.updateAnchor(
                targetID: targetID,
                anchorRect: anchorRect,
                content: content
            ) == true {
                cancelHoverTask(for: targetSurface)
            }
            syncActiveItem(for: targetSurface)
        }
    }

    func hoverEnded(
        targetID: UUID,
        surface: TooltipSurface? = nil,
        allowSkipWindow: Bool = true
    ) {
        for targetSurface in targetSurfaces(for: surface) {
            if states[targetSurface]?.hoverEnded(
                targetID: targetID,
                allowSkipWindow: allowSkipWindow
            ) == true {
                cancelHoverTask(for: targetSurface)
            }
            syncActiveItem(for: targetSurface)
        }
    }

    func hideImmediately(
        for surface: TooltipSurface? = nil,
        reason: TooltipSuppressionReason = .interaction
    ) {
        let checkpoint = PointerHoverScrollState.shared.capturePointerMoveCheckpoint()
        for targetSurface in targetSurfaces(for: surface) {
            cancelHoverTask(for: targetSurface)
            states[targetSurface, default: TooltipDelayGroupState()].hideImmediately(
                moveGenerationCheckpoint: checkpoint,
                reason: reason
            )
            syncActiveItem(for: targetSurface)
        }
    }

    func clearInteractionSuppression(for surface: TooltipSurface? = nil) {
        for targetSurface in targetSurfaces(for: surface) {
            states[targetSurface]?.clearInteractionSuppression()
        }
    }

    func notePointerMoved(for surface: TooltipSurface? = nil) {
        let currentMoveGeneration = PointerHoverScrollState.shared.pointerMoveGeneration
        for targetSurface in targetSurfaces(for: surface) {
            if let target = states[targetSurface]?.pointerMoved(
                currentMoveGeneration: currentMoveGeneration,
                isBlocked: isBlocked,
                isSuppressed: isSuppressed(for: targetSurface),
                hasPendingHoverTask: hoverTasks[targetSurface] != nil
            ) {
                scheduleShow(for: target)
            }
        }
    }

    func noteScrollDebounceSettled(for surface: TooltipSurface? = nil) {
        for targetSurface in targetSurfaces(for: surface) {
            if let target = states[targetSurface]?.scrollDebounceSettled(
                isBlocked: isBlocked,
                isSuppressed: isSuppressed(for: targetSurface),
                hasPendingHoverTask: hoverTasks[targetSurface] != nil
            ) {
                scheduleShow(for: target)
            }
        }
    }

    func dismissFromUserInteraction(for surface: TooltipSurface? = nil) {
        hideImmediately(for: surface)
    }

    func dismiss(for surface: TooltipSurface) {
        cancelHoverTask(for: surface)
        states[surface, default: TooltipDelayGroupState()].dismiss()
        syncActiveItem(for: surface)
    }

    private func cancelHoverTask(for surface: TooltipSurface) {
        hoverTasks[surface]?.cancel()
        hoverTasks[surface] = nil
    }

    private func syncActiveItem(for surface: TooltipSurface) {
        let next = states[surface]?.activeItem
        if activeItems[surface] != next {
            activeItems[surface] = next
        }
    }

    private func scheduleShow(for target: HoveredTarget) {
        let surface = target.item.surface
        cancelHoverTask(for: surface)
        let delayNanoseconds = UInt64(max(0, target.hoverDelay) * 1_000_000_000)
        let targetID = target.targetID
        hoverTasks[surface] = Task { [weak self] in
            if delayNanoseconds > 0 { try? await Task.sleep(nanoseconds: delayNanoseconds) }
            guard !Task.isCancelled, let self else { return }
            self.hoverTasks[surface] = nil
            self.states[surface, default: TooltipDelayGroupState()].completeScheduledShow(
                for: targetID,
                isBlocked: self.isBlocked,
                isSuppressed: self.isSuppressed(for: surface)
            )
            self.syncActiveItem(for: surface)
        }
    }
}

private struct IsPlayerUIVisibleKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var isPlayerUIVisible: Bool {
        get { self[IsPlayerUIVisibleKey.self] }
        set { self[IsPlayerUIVisibleKey.self] = newValue }
    }
}

private struct TooltipOverlayLayout: Layout {
    let anchorRect: CGRect

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        guard let subview = subviews.first else { return }
        let bubbleSize = subview.sizeThatFits(.unspecified)
        let frame = TooltipGeometry.frame(
            anchor: anchorRect,
            size: bubbleSize,
            visibleRect: CGRect(origin: .zero, size: bounds.size)
        )
        subview.place(
            at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
            anchor: .topLeading,
            proposal: ProposedViewSize(bubbleSize)
        )
    }
}

struct TooltipOverlayView: View {
    let surface: TooltipSurface
    @ObservedObject var center: TooltipCenter = .shared
    @EnvironmentObject private var shortcuts: PlaybackShortcutStore
    @EnvironmentObject private var localization: AppLocalizationStore

    var body: some View {
        let _ = localization.language
        if let item = center.activeItem(for: surface) {
            TooltipOverlayLayout(anchorRect: item.anchorRect) {
                tooltipContent(for: item)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("workbench-tooltip-\(item.scenarioID)")
            }
            .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func tooltipContent(for item: TooltipActiveItem) -> some View {
        switch item.content {
        case .standard(let label, let shortcut):
            TooltipStandardBubbleView(
                label: label,
                keycaps: shortcut.resolvedKeycaps(keymap: shortcuts.keymap),
                isPlayerChrome: item.isPlayerChrome
            )
        case .cueState(let state):
            TooltipStandardBubbleView(
                label: state.tooltipMessage ?? "",
                keycaps: [],
                isPlayerChrome: item.isPlayerChrome
            )
        }
    }
}

private struct TooltipWrappingTextLayout: Layout {
    let maxWidth: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        guard let subview = subviews.first else {
            return .zero
        }
        let naturalSize = subview.sizeThatFits(.unspecified)
        let allowedWidth = min(maxWidth, proposal.width ?? maxWidth)
        guard naturalSize.width > allowedWidth, allowedWidth > 0 else {
            return naturalSize
        }
        let wrappedSize = subview.sizeThatFits(
            ProposedViewSize(width: allowedWidth, height: nil)
        )
        return CGSize(
            width: min(allowedWidth, ceil(wrappedSize.width)),
            height: wrappedSize.height
        )
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        guard let subview = subviews.first else {
            return
        }
        subview.place(
            at: bounds.origin,
            anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
        )
    }
}

struct TooltipStandardBubbleView: View {
    let label: String
    let keycaps: [PlaybackCueFooterKeycap]
    let isPlayerChrome: Bool

    init(
        label: String,
        keycaps: [PlaybackCueFooterKeycap] = [],
        isPlayerChrome: Bool = false
    ) {
        self.label = label
        self.keycaps = keycaps
        self.isPlayerChrome = isPlayerChrome
    }

    var resolvedLabelColor: Color {
        isPlayerChrome ? PlaybackTheme.textPrimary : WorkbenchRedesignColors.tooltipText
    }

    var resolvedKeycapBackground: Color {
        isPlayerChrome ? PlaybackTheme.keycapBackground : WorkbenchRedesignColors.popoverSurfaceKeycapBg
    }

    var resolvedKeycapForeground: Color {
        isPlayerChrome ? PlaybackTheme.textPrimary : WorkbenchRedesignColors.textMuted
    }

    var showsSurfaceBorder: Bool {
        !isPlayerChrome
    }

    var body: some View {
        Group {
            if keycaps.isEmpty {
                TooltipWrappingTextLayout(maxWidth: TooltipGeometry.truncatedTextMaxWidth) {
                    Text(label)
                        .font(.system(
                            size: WorkbenchControlMetrics.redesignFontSizeControl,
                            weight: WorkbenchControlMetrics.redesignFontWeightControl
                        ))
                        .foregroundStyle(resolvedLabelColor)
                        .multilineTextAlignment(.leading)
                }
                .padding(.horizontal, WorkbenchControlMetrics.redesignControlPaddingX)
                .padding(.vertical, WorkbenchControlMetrics.redesignTooltipVerticalPadding)
                .frame(minHeight: WorkbenchControlMetrics.redesignHeight)
            } else {
                HStack(spacing: TooltipGeometry.inlineShortcutSpacing) {
                    Text(label)
                        .font(.system(
                            size: WorkbenchControlMetrics.redesignFontSizeControl,
                            weight: WorkbenchControlMetrics.redesignFontWeightControl
                        ))
                        .foregroundStyle(resolvedLabelColor)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)

                    HStack(spacing: TooltipGeometry.keycapSpacing) {
                        ForEach(keycaps.indices, id: \.self) { index in
                            PlaybackCueFooterKeycapView(
                                keycap: keycaps[index],
                                background: resolvedKeycapBackground
                            )
                        }
                    }
                    .foregroundStyle(resolvedKeycapForeground)
                    .fixedSize(horizontal: true, vertical: false)
                }
                .padding(.leading, WorkbenchControlMetrics.redesignControlPaddingX)
                .padding(.trailing, TooltipGeometry.keycapTrailingPadding)
                .frame(height: WorkbenchControlMetrics.redesignHeight)
            }
        }
        .background(
            TooltipSurfaceBackground(
                cornerRadius: WorkbenchControlMetrics.redesignCornerRadius,
                isPlayerChrome: isPlayerChrome
            )
        )
    }
}

struct TooltipSurfaceBackground: View {
    let cornerRadius: CGFloat
    var isPlayerChrome = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        if isPlayerChrome {
            shape
                .fill(PlaybackTheme.menuBackground)
                .shadow(
                    color: PlaybackTheme.overlayShadowColor,
                    radius: PlaybackTheme.overlayShadowRadius,
                    y: PlaybackTheme.overlayShadowYOffset
                )
        } else {
            shape
                .fill(WorkbenchRedesignColors.tooltipBg)
                .shadowToken(
                    WorkbenchRedesignColors.shadowPopover,
                    cornerRadius: cornerRadius
                )
                .overlay(
                    shape.strokeBorder(
                        WorkbenchRedesignColors.tooltipBorder,
                        lineWidth: WorkbenchControlMetrics.redesignControlBorderWidth
                    )
                )
        }
    }
}

private struct TooltipModifier: ViewModifier {
    private struct Spec: Equatable {
        let isActive: Bool
        let surface: TooltipSurface
        let scenarioID: String
        let content: TooltipContent
        let hoverDelay: TimeInterval
        let isPlayerChrome: Bool
    }

    private final class SpecBox {
        var spec: Spec?
    }

    let scenarioID: String
    let surface: TooltipSurface
    let isActive: Bool
    let content: TooltipContent
    let hoverDelay: TimeInterval

    @Environment(\.interfaceLayerContext) private var layerContext
    @Environment(\.isPlayerUIVisible) private var isPlayerUIVisible
    @State private var hoverSession: PointerHoverSession?
    @State private var specBox = SpecBox()

    private var spec: Spec {
        Spec(
            isActive: isActive && !content.isEmpty && !layerContext.isFrozen && isPlayerUIVisible,
            surface: surface,
            scenarioID: scenarioID,
            content: content,
            hoverDelay: hoverDelay,
            isPlayerChrome: layerContext.layer == .playbackPage
        )
    }

    func body(content viewContent: Content) -> some View {
        let current = spec
        specBox.spec = current
        return viewContent
            .onPointerHoverSession(isTooltip: true) { session, isHovered in
                if isHovered {
                    hoverSession = session
                    Self.bind(session: session)
                }
                Self.sync(
                    session: session,
                    spec: specBox.spec ?? current,
                    allowSkipWindow: true
                )
                if !isHovered { hoverSession = nil }
            }
            .onChange(of: current) { next in
                specBox.spec = next
                if let hoverSession {
                    Self.sync(session: hoverSession, spec: next, allowSkipWindow: false)
                }
            }
    }

    private static func bind(session: PointerHoverSession) {
        guard session.onDisappear == nil else { return }
        let targetID = session.id
        session.onDisappear = { [weak session] in
            let surface = (session?.probeView?.window as? CueSeekerWindow)?.tooltipSurface
            TooltipCenter.shared.hoverEnded(targetID: targetID, surface: surface, allowSkipWindow: false)
        }
        session.onBoundsChanged = { [weak session] in
            guard let session,
                  let window = session.probeView?.window,
                  let anchor = TooltipCenter.anchorRect(in: window, windowRect: session.currentVisibleWindowRect())
            else { return }
            let surface = (window as? CueSeekerWindow)?.tooltipSurface
            TooltipCenter.shared.updateAnchor(targetID: targetID, surface: surface, anchorRect: anchor)
        }
    }

    private static func sync(session: PointerHoverSession, spec: Spec, allowSkipWindow: Bool) {
        let window = session.probeView?.window
        let resolvedSurface = (window as? CueSeekerWindow)?.tooltipSurface ?? spec.surface
        TooltipCenter.shared.syncHover(
            targetID: session.id, isHovered: session.gate.deliveredIsHovered,
            isActive: spec.isActive, surface: resolvedSurface, scenarioID: spec.scenarioID,
            window: window, windowRect: session.currentVisibleWindowRect(),
            content: spec.content, hoverDelay: spec.hoverDelay,
            isPlayerChrome: spec.isPlayerChrome, allowSkipWindow: allowSkipWindow
        )
    }
}

extension View {
    func workbenchTooltip(
        scenarioID: String,
        surface: TooltipSurface = .main,
        isActive: Bool = true,
        label: String,
        shortcut: TooltipShortcut = .none,
        hoverDelay: TimeInterval = TooltipCenter.defaultHoverDelay
    ) -> some View {
        modifier(
            TooltipModifier(
                scenarioID: scenarioID,
                surface: surface,
                isActive: isActive,
                content: .standard(
                    label: label,
                    shortcut: shortcut
                ),
                hoverDelay: hoverDelay
            )
        )
    }
}
