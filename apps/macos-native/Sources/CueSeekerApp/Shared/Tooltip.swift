import AppKit
import Combine
import CueSeekerCore
import SwiftUI

enum TooltipSurface: Equatable, Sendable {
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

    static func isTextTruncated(
        intrinsicWidth: CGFloat,
        renderedWidth: CGFloat
    ) -> Bool {
        renderedWidth > 0 && intrinsicWidth > renderedWidth + 0.5
    }

    /// Inserts zero-width break opportunities only inside long path lines or
    /// oversized non-CJK unspaced tokens so character-level wrapping avoids
    /// overflow and ragged whitespace while leaving normal prose and CJK
    /// kinsoku line breaking untouched.
    static func wrappingDisplayText(
        for text: String,
        maxWidth: CGFloat = truncatedTextMaxWidth,
        font: NSFont = .systemFont(
            ofSize: WorkbenchControlMetrics.redesignFontSizeControl,
            weight: .medium
        )
    ) -> String {
        guard maxWidth > 0, !text.isEmpty else { return text }
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let lines = text.components(separatedBy: "\n")
        var didModify = false
        let processed = lines.map { line -> String in
            guard !line.isEmpty else { return line }
            let naturalWidth = (line as NSString).size(withAttributes: attributes).width
            guard naturalWidth > maxWidth else { return line }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let isPathLine = trimmed.hasPrefix("/")
                || trimmed.hasPrefix("~/")
                || trimmed.isRemoteMediaPath
            let wrapped = insertBreakOpportunities(
                in: line,
                isPathLine: isPathLine,
                maxRunWidth: maxWidth * 0.5,
                attributes: attributes
            )
            if wrapped != line { didModify = true }
            return wrapped
        }
        return didModify ? processed.joined(separator: "\n") : text
    }

    private static func insertBreakOpportunities(
        in line: String,
        isPathLine: Bool,
        maxRunWidth: CGFloat,
        attributes: [NSAttributedString.Key: Any]
    ) -> String {
        var result = ""
        result.reserveCapacity(line.count)
        var run: [Character] = []

        func flushRun() {
            guard !run.isEmpty else { return }
            let token = String(run)
            if run.count >= 2
                && (isPathLine || (token as NSString).size(withAttributes: attributes).width > maxRunWidth)
            {
                result.append(run.map(String.init).joined(separator: "\u{200B}"))
            } else {
                result.append(token)
            }
            run.removeAll(keepingCapacity: true)
        }

        for ch in line {
            if isNonCJKBreakResistant(ch) {
                run.append(ch)
            } else {
                flushRun()
                result.append(ch)
            }
        }
        flushRun()
        return result
    }

    private static func isNonCJKBreakResistant(_ character: Character) -> Bool {
        if character.isWhitespace { return false }
        for scalar in character.unicodeScalars {
            let v = scalar.value
            if (0x3000...0x30FF).contains(v)
                || (0x3400...0x4DBF).contains(v)
                || (0x4E00...0x9FFF).contains(v)
                || (0xAC00...0xD7AF).contains(v)
                || (0xF900...0xFAFF).contains(v)
                || (0xFF00...0xFFEF).contains(v)
                || (0x20000...0x2FA1F).contains(v)
                || v == 0x2018 || v == 0x2019 || v == 0x201C || v == 0x201D
                || v == 0x2014 || v == 0x2026
            {
                return false
            }
        }
        return true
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
                dismiss()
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

        if suppressedTargetID != target.targetID {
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
        } else {
            suppressionReason = nil
            suppressedAtMoveGeneration = nil
        }
    }

    mutating func pointerMoved(
        currentMoveGeneration: UInt64, isBlocked: Bool, isSuppressed: Bool, hasPendingHoverTask: Bool
    ) -> TooltipHoveredTarget? {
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

    @Published private(set) var activeItem: TooltipActiveItem?
    private var state = TooltipDelayGroupState()
    var hoveredTarget: HoveredTarget? { state.hoveredTarget }
    var suppressedTargetID: UUID? { state.suppressedTargetID }
    private var hoverTask: Task<Void, Never>?

    init() {}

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
            hoverEnded(targetID: targetID, allowSkipWindow: allowSkipWindow && isActive && !isHovered)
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
        if let shouldSchedule = state.hoverBegan(
            target,
            isBlocked: isBlocked,
            isSuppressed: isSuppressed(for: surface)
        ) {
            cancelHoverTask()
            if shouldSchedule { scheduleShow(for: target) }
        }
        syncActiveItem()
    }

    func updateAnchor(targetID: UUID, anchorRect: CGRect, content: TooltipContent? = nil) {
        if state.updateAnchor(targetID: targetID, anchorRect: anchorRect, content: content) { cancelHoverTask() }
        syncActiveItem()
    }

    func hoverEnded(targetID: UUID, allowSkipWindow: Bool = true) {
        if state.hoverEnded(targetID: targetID, allowSkipWindow: allowSkipWindow) { cancelHoverTask() }
        syncActiveItem()
    }

    func hideImmediately(reason: TooltipSuppressionReason = .interaction) {
        cancelHoverTask()
        state.hideImmediately(
            moveGenerationCheckpoint: PointerHoverScrollState.shared.capturePointerMoveCheckpoint(),
            reason: reason
        )
        syncActiveItem()
    }

    func notePointerMoved() {
        guard let surface = state.hoveredTarget?.item.surface else { return }
        if let target = state.pointerMoved(
            currentMoveGeneration: PointerHoverScrollState.shared.pointerMoveGeneration,
            isBlocked: isBlocked,
            isSuppressed: isSuppressed(for: surface),
            hasPendingHoverTask: hoverTask != nil
        ) {
            scheduleShow(for: target)
        }
    }

    func noteScrollDebounceSettled() {
        guard let surface = state.hoveredTarget?.item.surface else { return }
        if let target = state.scrollDebounceSettled(
            isBlocked: isBlocked,
            isSuppressed: isSuppressed(for: surface),
            hasPendingHoverTask: hoverTask != nil
        ) {
            scheduleShow(for: target)
        }
    }

    func dismissFromUserInteraction() { hideImmediately() }

    func dismiss() {
        cancelHoverTask()
        state.dismiss()
        syncActiveItem()
    }

    func dismissIfSurfaceMatches(_ surface: TooltipSurface) {
        guard state.hoveredTarget?.item.surface == surface || state.activeItem?.surface == surface else { return }
        dismiss()
    }

    private func cancelHoverTask() {
        hoverTask?.cancel()
        hoverTask = nil
    }

    private func syncActiveItem() {
        if activeItem != state.activeItem { activeItem = state.activeItem }
    }

    private func scheduleShow(for target: HoveredTarget) {
        cancelHoverTask()
        let delayNanoseconds = UInt64(max(0, target.hoverDelay) * 1_000_000_000)
        let targetID = target.targetID
        let surface = target.item.surface
        hoverTask = Task { [weak self] in
            if delayNanoseconds > 0 { try? await Task.sleep(nanoseconds: delayNanoseconds) }
            guard !Task.isCancelled, let self else { return }
            self.hoverTask = nil
            self.state.completeScheduledShow(
                for: targetID,
                isBlocked: self.isBlocked,
                isSuppressed: self.isSuppressed(for: surface)
            )
            self.syncActiveItem()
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

private struct TooltipMeasuredSizeKey: PreferenceKey {
    static var defaultValue: CGSize { .zero }

    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let next = nextValue()
        if next.width > 0 && next.height > 0 {
            value = next
        }
    }
}

struct TooltipOverlayView: View {
    let surface: TooltipSurface
    @ObservedObject var center: TooltipCenter = .shared
    @EnvironmentObject private var shortcuts: PlaybackShortcutStore
    @EnvironmentObject private var localization: AppLocalizationStore

    var body: some View {
        GeometryReader { proxy in
            if let item = center.activeItem, item.surface == surface {
                TooltipActiveBubbleView(
                    item: item,
                    visibleSize: proxy.size,
                    keymap: shortcuts.keymap
                )
                .id(item.targetID)
            }
        }
        .allowsHitTesting(false)
    }
}

private struct TooltipActiveBubbleView: View {
    let item: TooltipActiveItem
    let visibleSize: CGSize
    let keymap: PlaybackShortcutKeymap
    @State private var measuredSize: CGSize = .zero
    private let localizationRevision = AppLocalizationRevisionStore.shared.revision
    @ObservedObject private var localizationObserver = AppLocalizationRevisionStore.shared

    var body: some View {
        let _ = (localizationRevision, localizationObserver.revision)
        let frame = TooltipGeometry.frame(
            anchor: item.anchorRect,
            size: measuredSize,
            visibleRect: CGRect(origin: .zero, size: visibleSize)
        )

        tooltipContent
            .id(localizationObserver.revision)
            .background(
                GeometryReader { bubbleProxy in
                    Color.clear.preference(
                        key: TooltipMeasuredSizeKey.self,
                        value: bubbleProxy.size
                    )
                }
            )
            .onPreferenceChange(TooltipMeasuredSizeKey.self) { newSize in
                if newSize.width > 0 && newSize.height > 0 && measuredSize != newSize {
                    measuredSize = newSize
                }
            }
            .position(x: frame.midX, y: frame.midY)
            .opacity(measuredSize.width > 0 && measuredSize.height > 0 ? 1 : 0)
            .allowsHitTesting(false)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("workbench-tooltip-\(item.scenarioID)")
            .onReceive(NotificationCenter.default.publisher(for: .cueSeekerAppLanguageChanged)) { _ in
                measuredSize = .zero
            }
    }

    @ViewBuilder
    private var tooltipContent: some View {
        switch item.content {
        case .standard(let label, let shortcut):
            TooltipStandardBubbleView(
                label: label,
                keycaps: shortcut.resolvedKeycaps(keymap: keymap),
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
                let displayLabel = TooltipGeometry.wrappingDisplayText(
                    for: label,
                    maxWidth: TooltipGeometry.truncatedTextMaxWidth
                )
                TooltipWrappingTextLayout(maxWidth: TooltipGeometry.truncatedTextMaxWidth) {
                    Text(displayLabel)
                        .font(.system(
                            size: WorkbenchControlMetrics.redesignFontSizeControl,
                            weight: WorkbenchControlMetrics.redesignFontWeightControl
                        ))
                        .foregroundStyle(resolvedLabelColor)
                        .multilineTextAlignment(.leading)
                        .accessibilityLabel(label)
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
        session.onDisappear = {
            TooltipCenter.shared.hoverEnded(targetID: targetID, allowSkipWindow: false)
        }
        session.onBoundsChanged = { [weak session] in
            guard let probe = session?.probeView,
                  let anchor = TooltipCenter.anchorRect(in: probe.window, windowRect: probe.convert(probe.bounds, to: nil))
            else { return }
            TooltipCenter.shared.updateAnchor(targetID: targetID, anchorRect: anchor)
        }
    }

    private static func sync(session: PointerHoverSession, spec: Spec, allowSkipWindow: Bool) {
        let probe = session.probeView
        let resolvedSurface = (probe?.window as? CueSeekerWindow)?.tooltipSurface ?? spec.surface
        TooltipCenter.shared.syncHover(
            targetID: session.id, isHovered: session.gate.deliveredIsHovered,
            isActive: spec.isActive, surface: resolvedSurface, scenarioID: spec.scenarioID,
            window: probe?.window, windowRect: probe.map { $0.convert($0.bounds, to: nil) },
            content: spec.content, hoverDelay: spec.hoverDelay,
            isPlayerChrome: spec.isPlayerChrome, allowSkipWindow: allowSkipWindow
        )
    }
}

private struct TextTruncationObserverModifier: ViewModifier {
    let text: String
    let font: NSFont
    let onChange: (Bool) -> Void
    @State private var renderedWidth: CGFloat = 0

    func body(content: Content) -> some View {
        let intrinsic = text.isEmpty ? 0 : (text as NSString).size(withAttributes: [.font: font]).width
        content
            .background(GeometryReader { proxy in
                Color.clear
                    .onAppear { renderedWidth = proxy.size.width; report(intrinsic: intrinsic) }
                    .onChange(of: proxy.size.width) { renderedWidth = $0; report(intrinsic: intrinsic) }
            })
            .onChange(of: intrinsic) { report(intrinsic: $0) }
    }

    private func report(intrinsic: CGFloat) {
        onChange(TooltipGeometry.isTextTruncated(intrinsicWidth: intrinsic, renderedWidth: renderedWidth))
    }
}

private struct TruncatedTextTooltipModifier: ViewModifier {
    let scenarioID: String
    let surface: TooltipSurface
    let text: String
    let fullText: String?
    let font: NSFont
    @State private var isTruncated = false

    private var hasSyntheticTruncation: Bool {
        guard let fullText, !fullText.isEmpty else { return false }
        return fullText != text
    }

    func body(content: Content) -> some View {
        content
            .onTextTruncationChange(text: text, font: font) { if isTruncated != $0 { isTruncated = $0 } }
            .workbenchTooltip(
                scenarioID: scenarioID,
                surface: surface,
                isActive: isTruncated || hasSyntheticTruncation,
                label: fullText ?? text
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

    func onTextTruncationChange(
        text: String,
        font: NSFont,
        perform action: @escaping (Bool) -> Void
    ) -> some View {
        modifier(
            TextTruncationObserverModifier(
                text: text,
                font: font,
                onChange: action
            )
        )
    }

    func workbenchTruncatedTextTooltip(
        scenarioID: String,
        surface: TooltipSurface = .main,
        text: String,
        fullText: String? = nil,
        font: NSFont
    ) -> some View {
        modifier(
            TruncatedTextTooltipModifier(
                scenarioID: scenarioID,
                surface: surface,
                text: text,
                fullText: fullText,
                font: font
            )
        )
    }
}
