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

    private(set) var selectedID: String?
    @Published private(set) var hoveredID: String?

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

    /// Whether `id` is either `Select`ed or `Hover`ed.
    func isHighlighted(_ id: String) -> Bool {
        selectedID == id || hoveredID == id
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

    /// Resets both `Select` and `Hover` when switching between sub-interfaces
    /// hosted by the same view.
    func reset() {
        if selectedID != nil && hoveredID == nil {
            objectWillChange.send()
        }
        selectedID = nil
        hoveredID = nil
        rawHoveredID = nil
        hoveredActionButtonCardID = nil
    }

    /// Freezes or unfreezes `Hover` updates when a menu or covering layer opens
    /// or closes.
    func setFrozen(_ isFrozen: Bool) {
        guard self.isFrozen != isFrozen else {
            return
        }
        self.isFrozen = isFrozen
        if !isFrozen, !isScrolling, !isSuppressedByKeyboard {
            syncHoveredID()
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
        hoveredID = AppCursorVisibility.isCursorHidden ? nil : id
    }

    func clearHoverOnDisappear() {
        rawHoveredID = nil
        hoveredActionButtonCardID = nil
        if hoveredID != nil {
            hoveredID = nil
        }
    }

    private func noteSelectionMovedByKeyboardOrController(clearsFrozenHover: Bool = false) {
        guard clearsFrozenHover || !isFrozen else {
            return
        }
        rawHoveredID = nil
        hoveredActionButtonCardID = nil
        if hoveredID != nil {
            hoveredID = nil
        }
    }

    private func syncForPointerStateChange() {
        if AppCursorVisibility.isCursorHidden {
            if hoveredID != nil {
                hoveredID = nil
            }
            return
        }
        guard !isFrozen, !isScrolling, !isSuppressedByKeyboard else {
            return
        }
        syncHoveredID()
    }

    private func syncHoveredID() {
        let next = AppCursorVisibility.isCursorHidden ? nil : rawHoveredID
        if hoveredID != next {
            hoveredID = next
        }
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
