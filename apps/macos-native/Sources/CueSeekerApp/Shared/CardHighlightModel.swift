import AppKit
import SwiftUI

/// Manages separate `Select` (`selectedID`) and `Hover` (`hoveredID`) states
/// for a cover card grid, following
/// `docs/human/requirements/20261021-UI-Separate Hover And Select States And
/// Unify Pointer Rules.md` and
/// `docs/human/requirements/20261031-UI-Keyboard And Controller Accessibility
/// Across Workbench Dialogs Settings And Playback.md`.
///
/// - Playback cover card grids (`keepsCurrentWhenPointerLeaves == true`:
///   Playback Overlay Video Playlist, Command Panel Recent Videos / Recent
///   Excerpt Lists) maintain a mandatory persistent `Select` (`selectedID`),
///   driven by default initialization and keyboard / controller navigation.
/// - Workbench cover card grids (`keepsCurrentWhenPointerLeaves == false`:
///   Recent, Library Level 1/2, Excerpt Level 1) do not have a mandatory
///   persistent `Select`: `selectedID` is set only while the accessibility
///   focus ring is inside the card grid (on the card whole or its `dots-three`
///   action button) and clears to `nil` as soon as the focus ring leaves the
///   card grid or accessibility exits.
/// - `Hover` (`hoveredID`) reflects the card currently under the visible pointer
///   whenever the layer is not frozen, scroll debounce (`300ms`) is not active,
///   and keyboard / controller `Select` linkage suppression
///   (`isSuppressedByKeyboard`) is not active.
/// - `Hover` and `Select` never stack visually: when a card is both `Select`ed
///   and `Hover`ed, `isSelected(_:)` is true and `isHovered(_:)` is false so
///   only the `Select` visual style is displayed.
@MainActor
final class CardHighlightModel: ObservableObject {
    private final class WeakBox {
        weak var value: CardHighlightModel?
        init(_ value: CardHighlightModel) {
            self.value = value
        }
    }

    private static var instances: [WeakBox] = []

    static func broadcastWorkbenchAccessibilitySelectedCardChanged(_ cardID: String?) {
        instances.removeAll { $0.value == nil }
        for box in instances {
            guard let model = box.value, !model.keepsCurrentWhenPointerLeaves else {
                continue
            }
            model.setSelected(cardID)
        }
    }

    static func syncAllForPointerStateChange(clearsFrozenHover: Bool = false) {
        instances.removeAll { $0.value == nil }
        let isSuppressed = PointerHoverScrollState.shared.isSuppressedByKeyboardOrController
        for box in instances {
            guard let model = box.value else {
                continue
            }
            if clearsFrozenHover || isSuppressed {
                model.noteSelectionMovedByKeyboardOrController(
                    clearsFrozenHover: clearsFrozenHover
                )
            } else {
                model.syncForPointerStateChange()
            }
        }
    }

    static func syncFrozenStates(in registry: InterfaceLayerRegistry) {
        instances.removeAll { $0.value == nil }
        for box in instances {
            guard let model = box.value,
                  model.registry == nil || model.registry === registry
            else {
                continue
            }
            model.setFrozen(registry.isFrozen(model.layer))
        }
    }

    static func hasActiveHandCard(in window: NSWindow) -> Bool {
        instances.removeAll { $0.value == nil }
        let windowRegistry = (window as? CueSeekerWindow)?.interfaceLayers
        return instances.contains { box in
            guard let model = box.value else {
                return false
            }
            if let windowRegistry, let modelRegistry = model.registry, modelRegistry !== windowRegistry {
                return false
            }
            return model.activeHandCardHovered
        }
    }

    final class HoverSubscription {
        nonisolated(unsafe) private weak var model: CardHighlightModel?
        private let cardID: String
        private let token: UInt64

        fileprivate init(model: CardHighlightModel, cardID: String, token: UInt64) {
            self.model = model
            self.cardID = cardID
            self.token = token
        }

        @MainActor
        func matches(model: CardHighlightModel, cardID: String) -> Bool {
            self.model === model && self.cardID == cardID
        }

        @MainActor
        func cancel() {
            guard let model else { return }
            self.model = nil
            model.unsubscribeHover(token: token, for: cardID)
        }

        deinit {
            guard let model else { return }
            let (cardID, token) = (cardID, token)
            if Thread.isMainThread {
                MainActor.assumeIsolated { model.unsubscribeHover(token: token, for: cardID) }
            } else {
                Task { @MainActor [weak model] in model?.unsubscribeHover(token: token, for: cardID) }
            }
        }
    }

    private(set) var selectedID: String?
    private(set) var hoveredID: String?
    private var hoverSubscribersByID: [String: [(token: UInt64, handler: (Bool) -> Void)]] = [:]
    private var nextHoverSubscriberToken: UInt64 = 0

    weak var registry: InterfaceLayerRegistry?
    var layer: InterfaceLayer = .workbenchPage

    /// Workbench card grids animate `Hover` background transitions (`0.12s`),
    /// whereas Playback card grids (`Playback Overlay` and `Command Panel`)
    /// switch `Hover` and `Select` backgrounds immediately without animation.
    var animatesHoverBackground: Bool {
        !keepsCurrentWhenPointerLeaves
    }

    let keepsCurrentWhenPointerLeaves: Bool

    private(set) var isFrozen = false
    var isSuppressedByKeyboard: Bool {
        PointerHoverScrollState.shared.isSuppressedByKeyboardOrController
    }
    private var isScrolling: Bool {
        PointerHoverScrollState.shared.isScrolling
    }
    private var rawHoveredID: String?
    private var rawHoveredShowsHand = true
    private var hoveredActionButtonCardID: String?

    var activeHandCardHovered: Bool {
        !isFrozen
            && !isSuppressedByKeyboard
            && !isScrolling
            && !AppCursorVisibility.isCursorHidden
            && hoveredID != nil
            && rawHoveredShowsHand
            && hoveredActionButtonCardID != hoveredID
    }

    init(keepsCurrentWhenPointerLeaves: Bool = false) {
        self.keepsCurrentWhenPointerLeaves = keepsCurrentWhenPointerLeaves
        Self.instances.removeAll { $0.value == nil }
        Self.instances.append(WeakBox(self))
    }

    /// Whether `id` is in the `Select` state.
    func isSelected(_ id: String) -> Bool {
        selectedID == id
    }

    /// Whether `id` should display the `Hover` visual style. When `id` is both
    /// `Select`ed and `Hover`ed, `Select` takes visual priority and this returns
    /// `false`.
    func isHovered(_ id: String) -> Bool {
        hoveredID == id && selectedID != id
    }

    /// Whether the pointer is currently hovering `id`, regardless of whether
    /// `id` is also in the `Select` state. Used for hover-only controls such as
    /// the cover card `...` button.
    func isPointerHovered(_ id: String) -> Bool {
        hoveredID == id
    }

    /// Updates the `Select` state (`selectedID`) from the interface's default
    /// selection or keyboard / controller navigation.
    func setSelected(_ id: String?) {
        guard selectedID != id else {
            return
        }
        objectWillChange.send()
        selectedID = id
    }

    /// Synchronizes `selectedID` during a view render pass when the parent view
    /// already derives selection from external state, avoiding a 1-frame delay
    /// from `.onAppear` / `.onChange` without publishing during view updates.
    func syncSelectedDuringRender(_ id: String?) {
        guard selectedID != id else {
            return
        }
        selectedID = id
    }

    /// Subscribes a single card ID to targeted pointer-hover transitions without
    /// triggering grid-wide `objectWillChange` broadcasts.
    func subscribeHover(for id: String, handler: @escaping (Bool) -> Void) -> HoverSubscription {
        nextHoverSubscriberToken &+= 1
        let token = nextHoverSubscriberToken
        hoverSubscribersByID[id, default: []].append((token: token, handler: handler))
        return HoverSubscription(model: self, cardID: id, token: token)
    }

    private func unsubscribeHover(token: UInt64, for id: String) {
        guard var subscribers = hoverSubscribersByID[id] else { return }
        subscribers.removeAll { $0.token == token }
        if subscribers.isEmpty {
            hoverSubscribersByID.removeValue(forKey: id)
        } else {
            hoverSubscribersByID[id] = subscribers
        }
    }

    private func setHoveredID(_ next: String?) {
        let previous = hoveredID
        guard previous != next else { return }
        hoveredID = next
        if let previous, let subscribers = hoverSubscribersByID[previous] {
            for subscriber in subscribers { subscriber.handler(false) }
        }
        if let next, let subscribers = hoverSubscribersByID[next] {
            for subscriber in subscribers { subscriber.handler(true) }
        }
    }

    /// Resets both `Select` and `Hover` when switching between sub-interfaces
    /// hosted by the same view.
    func reset() {
        if selectedID != nil {
            objectWillChange.send()
            selectedID = nil
        }
        clearHoverOnDisappear()
    }

    /// Freezes or unfreezes `Hover` updates when a menu or covering layer opens
    /// or closes.
    func setFrozen(_ isFrozen: Bool) {
        guard self.isFrozen != isFrozen else {
            return
        }
        self.isFrozen = isFrozen
        if !isFrozen {
            if isSuppressedByKeyboard {
                noteSelectionMovedByKeyboardOrController()
            } else if !isScrolling {
                syncHoveredID()
            }
        }
    }

    /// From a card's hover callback.
    func noteHover(_ isHovered: Bool, id: String, showsHand: Bool = true) {
        if isHovered {
            rawHoveredID = id
            rawHoveredShowsHand = showsHand
            if hoveredActionButtonCardID != id {
                hoveredActionButtonCardID = nil
            }
        } else if rawHoveredID == id {
            rawHoveredID = nil
            if hoveredActionButtonCardID == id {
                hoveredActionButtonCardID = nil
            }
        }
        guard !isFrozen, !isScrolling, !isSuppressedByKeyboard else {
            return
        }
        syncHoveredID()
    }

    /// From a card's internal action button (`...`) hover callback. Keeps the
    /// card hovered while switching the pointer from `Grab` to `Arrow`.
    func noteActionButtonHover(_ isHovered: Bool, id: String) {
        let previous = hoveredActionButtonCardID
        if isHovered {
            hoveredActionButtonCardID = id
        } else if hoveredActionButtonCardID == id {
            hoveredActionButtonCardID = nil
        }
        guard previous != hoveredActionButtonCardID,
              rawHoveredID == id,
              !isFrozen,
              !isSuppressedByKeyboard,
              !isScrolling
        else {
            return
        }
        AppPointerShape.reevaluate()
    }

    /// From a right-click or left-click on a card. Updates `Hover` immediately
    /// to the pressed card without altering `Select` (`selectedID`).
    func notePress(id: String) {
        rawHoveredID = id
        rawHoveredShowsHand = true
        hoveredActionButtonCardID = nil
        setHoveredID(AppCursorVisibility.isCursorHidden ? nil : id)
    }

    func clearHoverOnDisappear() {
        let hadHovered = hoveredID != nil
        rawHoveredID = nil
        hoveredActionButtonCardID = nil
        setHoveredID(nil)
        if hadHovered {
            AppPointerShape.reevaluate(in: registry?.window)
        }
    }

    private func noteSelectionMovedByKeyboardOrController(clearsFrozenHover: Bool = false) {
        guard clearsFrozenHover || !isFrozen else {
            return
        }
        rawHoveredID = nil
        hoveredActionButtonCardID = nil
        setHoveredID(nil)
    }

    private func syncForPointerStateChange() {
        if AppCursorVisibility.isCursorHidden {
            setHoveredID(nil)
            return
        }
        guard !isFrozen, !isScrolling, !isSuppressedByKeyboard else {
            return
        }
        syncHoveredID()
    }

    private func syncHoveredID() {
        setHoveredID(AppCursorVisibility.isCursorHidden ? nil : rawHoveredID)
    }
}

/// Subscribes a single cover card to pointer-hover transitions for `cardID`
/// without invalidating its owning page, grid, or sibling cards.
struct CardPointerHoverScope<Content: View>: View {
    private final class SubscriptionBox {
        var subscription: CardHighlightModel.HoverSubscription?
    }

    let model: CardHighlightModel
    let cardID: String
    @ViewBuilder let content: (_ isPointerHovered: Bool) -> Content

    @State private var isPointerHovered: Bool
    @State private var subscriptionBox = SubscriptionBox()

    init(
        model: CardHighlightModel,
        cardID: String,
        @ViewBuilder content: @escaping (_ isPointerHovered: Bool) -> Content
    ) {
        self.model = model
        self.cardID = cardID
        self.content = content
        _isPointerHovered = State(initialValue: model.isPointerHovered(cardID))
    }

    private var effectiveIsPointerHovered: Bool {
        // Read `@State` unconditionally so SwiftUI always registers the body
        // dependency even before `.onAppear` establishes the subscription.
        let stateHovered = isPointerHovered
        if let subscription = subscriptionBox.subscription,
           subscription.matches(model: model, cardID: cardID)
        {
            return stateHovered
        }
        return model.isPointerHovered(cardID)
    }

    var body: some View {
        content(effectiveIsPointerHovered)
            .onAppear { rebind() }
            .onChange(of: cardID) { _ in rebind() }
            .onChange(of: ObjectIdentifier(model)) { _ in rebind() }
            .onDisappear {
                subscriptionBox.subscription?.cancel()
                subscriptionBox.subscription = nil
            }
    }

    private func rebind() {
        subscriptionBox.subscription?.cancel()
        let current = model.isPointerHovered(cardID)
        if isPointerHovered != current { isPointerHovered = current }
        let hoveredBinding = $isPointerHovered
        subscriptionBox.subscription = model.subscribeHover(for: cardID) { hovered in
            if hoveredBinding.wrappedValue != hovered { hoveredBinding.wrappedValue = hovered }
        }
    }
}

/// Hosts an isolated `CardHighlightModel` bound to the owning view subtree's
/// lifetime so switching sub-interfaces never races `reset()` against mounted
/// cards' hover sessions.
struct WorkbenchCardHighlightScope<Content: View>: View {
    @StateObject private var highlight = CardHighlightModel(
        keepsCurrentWhenPointerLeaves: false
    )
    @ViewBuilder let content: (_ highlight: CardHighlightModel) -> Content

    var body: some View {
        content(highlight)
            .cardHighlightFreeze(highlight)
    }
}

extension View {
    /// Keeps one interface's highlight model in step with the freeze answer of
    /// the layer that interface is on. Apply it inside `interfaceLayer(_:)` so
    /// it reads the layer the cards are actually on.
    func cardHighlightFreeze(_ model: CardHighlightModel) -> some View {
        modifier(CardHighlightFreezeModifier(model: model))
    }
}

private struct CardHighlightFreezeModifier: ViewModifier {
    let model: CardHighlightModel
    @Environment(\.interfaceLayers) private var interfaceLayers
    @Environment(\.interfaceLayerContext) private var layerContext

    func body(content: Content) -> some View {
        content
            .onAppear {
                model.registry = interfaceLayers
                model.layer = layerContext.layer
                model.setFrozen(layerContext.isFrozen)
            }
            .onChange(of: layerContext.layer) { layer in
                model.registry = interfaceLayers
                model.layer = layer
            }
            .onChange(of: layerContext.isFrozen) { isFrozen in
                model.registry = interfaceLayers
                model.setFrozen(isFrozen)
            }
            .onDisappear {
                model.clearHoverOnDisappear()
            }
    }
}
