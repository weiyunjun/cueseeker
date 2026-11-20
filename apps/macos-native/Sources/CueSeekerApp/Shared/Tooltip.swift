import AppKit
import Combine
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
    case standard(label: String, shortcut: TooltipShortcut, wrapsText: Bool)
    case cueState(SubtitleTableCueState)

    var isEmpty: Bool {
        switch self {
        case .standard(let label, _, _):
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
    static let maxWidth: CGFloat = WorkbenchControlMetrics.redesignTooltipMaxWidth
    static let truncatedTextMaxWidth: CGFloat = max(
        0,
        maxWidth - WorkbenchControlMetrics.redesignControlPaddingX * 2
    )
    static let inlineShortcutSpacing: CGFloat = WorkbenchControlMetrics.redesignSpacing2
    static let keycapSpacing: CGFloat = WorkbenchControlMetrics.redesignSpacing1

    static func frame(
        anchor: CGRect,
        size: CGSize,
        visibleRect: CGRect
    ) -> CGRect {
        let minX = visibleRect.minX + windowSafeMargin
        let maxX = max(minX, visibleRect.maxX - windowSafeMargin - size.width)
        let minY = visibleRect.minY + windowSafeMargin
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
}

struct TooltipHoveredTarget: Equatable {
    var item: TooltipActiveItem
    var hoverDelay: TimeInterval
    var targetID: UUID { item.targetID }
}

/// Pure delay-group state machine aligned with `FloatingDelayGroup`: manages
/// initial hover delay, cross-target instant-phase skip window (`isInstantPhase`),
/// and interaction-driven suppression/reset without event monitors.
struct TooltipDelayGroupState: Equatable {
    enum Effect: Equatable {
        case none
        case cancelHoverTask
        case cancelAllTasks
        case scheduleShow(TooltipHoveredTarget)
        case startSkipWindowTimeout
    }

    private(set) var activeItem: TooltipActiveItem?
    private(set) var hoveredTarget: TooltipHoveredTarget?
    private(set) var suppressedTargetID: UUID?
    private(set) var suppressedAtMoveGeneration: UInt64?
    private(set) var isInstantPhase = false

    mutating func hoverBegan(
        _ target: TooltipHoveredTarget,
        isBlocked: Bool,
        isSuppressed: Bool
    ) -> Effect {
        guard !target.item.content.isEmpty,
              target.item.anchorRect.width > 0,
              target.item.anchorRect.height > 0
        else {
            return hoverEnded(targetID: target.targetID, allowSkipWindow: false)
        }
        if isBlocked || isSuppressed {
            if hoveredTarget?.targetID != target.targetID {
                return dismiss()
            }
            isInstantPhase = false
            return .cancelAllTasks
        }
        if hoveredTarget?.targetID == target.targetID {
            hoveredTarget = target
            if activeItem?.targetID == target.targetID {
                activeItem = target.item
            }
            return .none
        }

        if suppressedTargetID != target.targetID {
            suppressedTargetID = nil
            suppressedAtMoveGeneration = nil
        }
        hoveredTarget = target

        guard suppressedTargetID != target.targetID else {
            activeItem = nil
            isInstantPhase = false
            return .cancelAllTasks
        }
        if activeItem != nil || isInstantPhase {
            activeItem = target.item
            isInstantPhase = true
            return .cancelAllTasks
        }
        activeItem = nil
        return .scheduleShow(target)
    }

    mutating func updateAnchor(
        targetID: UUID,
        anchorRect: CGRect,
        content: TooltipContent? = nil
    ) -> Effect {
        guard var current = hoveredTarget, current.targetID == targetID else {
            return .none
        }
        let nextContent = content ?? current.item.content
        guard !nextContent.isEmpty, anchorRect.width > 0, anchorRect.height > 0 else {
            return hoverEnded(targetID: targetID, allowSkipWindow: false)
        }
        current.item.anchorRect = anchorRect
        current.item.content = nextContent
        hoveredTarget = current
        if activeItem?.targetID == targetID {
            activeItem = current.item
        }
        return .none
    }

    mutating func hoverEnded(targetID: UUID, allowSkipWindow: Bool) -> Effect {
        if suppressedTargetID == targetID {
            suppressedTargetID = nil
            suppressedAtMoveGeneration = nil
        }
        var didClearHovered = false
        if hoveredTarget?.targetID == targetID {
            hoveredTarget = nil
            didClearHovered = true
        }
        if activeItem?.targetID == targetID {
            activeItem = nil
            if allowSkipWindow {
                isInstantPhase = true
                return .startSkipWindowTimeout
            }
            isInstantPhase = false
            return .cancelAllTasks
        }
        if !allowSkipWindow && hoveredTarget == nil && activeItem == nil {
            isInstantPhase = false
            return .cancelAllTasks
        }
        return didClearHovered ? .cancelHoverTask : .none
    }

    mutating func hideImmediately(moveGenerationCheckpoint: UInt64) -> Effect {
        isInstantPhase = false
        activeItem = nil
        if let currentTargetID = hoveredTarget?.targetID {
            suppressedTargetID = currentTargetID
            suppressedAtMoveGeneration = moveGenerationCheckpoint
        } else {
            suppressedAtMoveGeneration = nil
        }
        return .cancelAllTasks
    }

    mutating func pointerMoved(
        currentMoveGeneration: UInt64,
        isBlocked: Bool,
        isSuppressed: Bool,
        hasPendingHoverTask: Bool
    ) -> Effect {
        guard !isBlocked, !isSuppressed,
              let target = hoveredTarget,
              suppressedTargetID == target.targetID
        else {
            return .none
        }
        if let suppressedAtMoveGeneration,
           currentMoveGeneration == suppressedAtMoveGeneration
        {
            return .none
        }
        suppressedTargetID = nil
        suppressedAtMoveGeneration = nil
        if activeItem == nil && !hasPendingHoverTask {
            return .scheduleShow(target)
        }
        return .none
    }

    mutating func completeScheduledShow(
        for targetID: UUID,
        isBlocked: Bool,
        isSuppressed: Bool
    ) {
        guard !isBlocked,
              !isSuppressed,
              let current = hoveredTarget,
              current.targetID == targetID,
              suppressedTargetID != targetID
        else {
            return
        }
        activeItem = current.item
        isInstantPhase = true
    }

    mutating func completeSkipWindowTimeout() {
        guard activeItem == nil else {
            return
        }
        isInstantPhase = false
    }

    mutating func dismiss() -> Effect {
        isInstantPhase = false
        hoveredTarget = nil
        suppressedTargetID = nil
        suppressedAtMoveGeneration = nil
        activeItem = nil
        return .cancelAllTasks
    }
}

@MainActor
final class TooltipCenter: ObservableObject {
    static let shared = TooltipCenter()
    nonisolated static let defaultHoverDelay: TimeInterval =
        WorkbenchControlMetrics.redesignTooltipHoverDelay
    nonisolated static let defaultSkipWindowDelay: TimeInterval =
        WorkbenchControlMetrics.redesignTooltipSkipWindowDelay

    typealias HoveredTarget = TooltipHoveredTarget

    @Published private(set) var activeItem: TooltipActiveItem?
    private var state = TooltipDelayGroupState()
    var hoveredTarget: HoveredTarget? { state.hoveredTarget }
    var suppressedTargetID: UUID? { state.suppressedTargetID }
    var isInstantPhase: Bool { state.isInstantPhase }
    private var hoverTask: Task<Void, Never>?
    private var skipWindowTask: Task<Void, Never>?

    init() {}

    private var isBlocked: Bool {
        PointerHoverSession.hasActivePress()
            || WorkbenchStaticTextSelectionCoordinator.shared.isDraggingSelection
            || SubtitleTableActiveTextDragState.isDraggingSelection
    }

    private var isSuppressed: Bool {
        PointerHoverScrollState.shared.isHoverBlocked
    }

    static func anchorRect(in window: NSWindow?, windowRect: CGRect?) -> CGRect? {
        guard let contentHeight = window?.contentView?.bounds.height,
              let windowRect, !windowRect.isNull, windowRect.width > 0, windowRect.height > 0
        else { return nil }
        return CGRect(
            x: windowRect.minX,
            y: contentHeight - windowRect.maxY,
            width: windowRect.width,
            height: windowRect.height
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
        targetID: UUID,
        surface: TooltipSurface = .main,
        scenarioID: String,
        anchorRect: CGRect,
        content: TooltipContent,
        hoverDelay: TimeInterval = TooltipCenter.defaultHoverDelay,
        isPlayerChrome: Bool = false
    ) {
        let item = TooltipActiveItem(
            targetID: targetID, surface: surface, scenarioID: scenarioID,
            anchorRect: anchorRect, content: content, isPlayerChrome: isPlayerChrome
        )
        let target = HoveredTarget(item: item, hoverDelay: hoverDelay)
        let effect = state.hoverBegan(target, isBlocked: isBlocked, isSuppressed: isSuppressed)
        apply(effect)
    }

    func updateAnchor(targetID: UUID, anchorRect: CGRect, content: TooltipContent? = nil) {
        let effect = state.updateAnchor(targetID: targetID, anchorRect: anchorRect, content: content)
        apply(effect)
    }

    func hoverEnded(targetID: UUID, allowSkipWindow: Bool = true) {
        let effect = state.hoverEnded(targetID: targetID, allowSkipWindow: allowSkipWindow)
        apply(effect)
    }

    func hideImmediately() {
        let checkpoint = PointerHoverScrollState.shared.capturePointerMoveCheckpoint()
        let effect = state.hideImmediately(moveGenerationCheckpoint: checkpoint)
        apply(effect)
    }

    func notePointerMoved() {
        let effect = state.pointerMoved(
            currentMoveGeneration: PointerHoverScrollState.shared.pointerMoveGeneration,
            isBlocked: isBlocked,
            isSuppressed: isSuppressed,
            hasPendingHoverTask: hoverTask != nil
        )
        apply(effect)
    }

    func dismissFromUserInteraction() {
        hideImmediately()
    }

    func dismiss() {
        let effect = state.dismiss()
        apply(effect)
    }

    func dismissIfSurfaceMatches(_ surface: TooltipSurface) {
        guard state.hoveredTarget?.item.surface == surface
            || state.activeItem?.surface == surface
        else {
            return
        }
        dismiss()
    }

    private func apply(_ effect: TooltipDelayGroupState.Effect) {
        switch effect {
        case .none:
            break
        case .cancelHoverTask:
            hoverTask?.cancel()
            hoverTask = nil
        case .cancelAllTasks:
            hoverTask?.cancel()
            hoverTask = nil
            skipWindowTask?.cancel()
            skipWindowTask = nil
        case .scheduleShow(let target):
            hoverTask?.cancel()
            hoverTask = nil
            skipWindowTask?.cancel()
            skipWindowTask = nil
            scheduleShow(for: target)
        case .startSkipWindowTimeout:
            hoverTask?.cancel()
            hoverTask = nil
            scheduleSkipWindowTimeout()
        }
        if activeItem != state.activeItem {
            activeItem = state.activeItem
        }
    }

    private func scheduleShow(for target: HoveredTarget) {
        let delayNanoseconds = UInt64(max(0, target.hoverDelay) * 1_000_000_000)
        let targetID = target.targetID
        hoverTask = Task { [weak self] in
            if delayNanoseconds > 0 {
                try? await Task.sleep(nanoseconds: delayNanoseconds)
            }
            guard !Task.isCancelled, let self else { return }
            self.hoverTask = nil
            self.state.completeScheduledShow(
                for: targetID,
                isBlocked: self.isBlocked,
                isSuppressed: self.isSuppressed
            )
            if self.activeItem != self.state.activeItem {
                self.activeItem = self.state.activeItem
            }
        }
    }

    private func scheduleSkipWindowTimeout() {
        skipWindowTask?.cancel()
        let delayNanoseconds = UInt64(max(0, Self.defaultSkipWindowDelay) * 1_000_000_000)
        skipWindowTask = Task { [weak self] in
            if delayNanoseconds > 0 {
                try? await Task.sleep(nanoseconds: delayNanoseconds)
            }
            guard !Task.isCancelled, let self else { return }
            self.skipWindowTask = nil
            self.state.completeSkipWindowTimeout()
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
        case .standard(let label, let shortcut, let wrapsText):
            TooltipStandardBubbleView(
                label: label,
                keycaps: shortcut.resolvedKeycaps(keymap: keymap),
                wrapsText: wrapsText,
                isPlayerChrome: item.isPlayerChrome
            )
        case .cueState(let state):
            TooltipStandardBubbleView(
                label: state.tooltipMessage ?? "",
                keycaps: [],
                wrapsText: false,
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
        return CGSize(width: allowedWidth, height: wrappedSize.height)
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
    let wrapsText: Bool
    let isPlayerChrome: Bool

    init(
        label: String,
        keycaps: [PlaybackCueFooterKeycap] = [],
        wrapsText: Bool,
        isPlayerChrome: Bool = false
    ) {
        self.label = label
        self.keycaps = keycaps
        self.wrapsText = wrapsText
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
            if wrapsText {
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

                    if !keycaps.isEmpty {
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
                }
                .padding(.horizontal, WorkbenchControlMetrics.redesignControlPaddingX)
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
        TooltipCenter.shared.syncHover(
            targetID: session.id, isHovered: session.gate.deliveredIsHovered,
            isActive: spec.isActive, surface: spec.surface, scenarioID: spec.scenarioID,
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
    let font: NSFont
    @State private var isTruncated = false

    func body(content: Content) -> some View {
        content
            .onTextTruncationChange(text: text, font: font) { if isTruncated != $0 { isTruncated = $0 } }
            .workbenchTooltip(scenarioID: scenarioID, surface: surface, isActive: isTruncated, label: text, wrapsText: true)
    }
}

extension View {
    func workbenchTooltip(
        scenarioID: String,
        surface: TooltipSurface = .main,
        isActive: Bool = true,
        label: String,
        shortcut: TooltipShortcut = .none,
        wrapsText: Bool = false,
        hoverDelay: TimeInterval = TooltipCenter.defaultHoverDelay
    ) -> some View {
        modifier(
            TooltipModifier(
                scenarioID: scenarioID,
                surface: surface,
                isActive: isActive,
                content: .standard(
                    label: label,
                    shortcut: shortcut,
                    wrapsText: wrapsText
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
        font: NSFont
    ) -> some View {
        modifier(
            TruncatedTextTooltipModifier(
                scenarioID: scenarioID,
                surface: surface,
                text: text,
                font: font
            )
        )
    }
}
