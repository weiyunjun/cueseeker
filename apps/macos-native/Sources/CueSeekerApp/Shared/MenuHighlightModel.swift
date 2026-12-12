import AppKit
import SwiftUI

/// Manages the unified highlight state (`highlightedPosition`) for an open
/// popup menu or submenu surface, following
/// `docs/human/requirements/20261022-UI-Unify Popup Menu Hover And Select And
/// Suppress Hover After Keyboard Or Controller Navigation.md`.
///
/// - Popup menus and submenus open with no item highlighted by default
///   (`highlightedPosition == nil`).
/// - Pointer hover and keyboard / controller directional navigation share the
///   same `highlightedPosition` state and render using the unified `Hover`
///   visual style.
/// - Moving the highlight via keyboard or controller increments
///   `keyboardMoveCount` (so a scrollable menu brings the item into view) and
///   suppresses pointer hover until the mouse actually moves.
@MainActor
final class MenuHighlightModel: ObservableObject {
    private final class WeakBox {
        weak var value: MenuHighlightModel?
        init(_ value: MenuHighlightModel) {
            self.value = value
        }
    }

    private static var instances: [WeakBox] = []

    @discardableResult
    static func syncAllForPointerMove(wasGloballySuppressed: Bool) -> Bool {
        instances.removeAll { $0.value == nil }
        var didWake = false
        for box in instances {
            if box.value?.syncForPointerMove(wasGloballySuppressed: wasGloballySuppressed) == true {
                didWake = true
            }
        }
        return didWake
    }

    @discardableResult
    static func clearInitialHoverCheckpoints() -> Bool {
        instances.removeAll { $0.value == nil }
        var didClear = false
        for box in instances {
            if box.value?.clearInitialHoverCheckpoint() == true {
                didClear = true
            }
        }
        return didClear
    }

    static func syncAllForPointerStateChange() {
        instances.removeAll { $0.value == nil }
        for box in instances {
            box.value?.syncForPointerStateChange()
        }
    }

    @Published private(set) var highlightedPosition: Int?
    @Published private(set) var accessibilityPosition: Int?

    var selectedPosition: Int? {
        highlightedPosition
    }

    var hoveredPosition: Int? {
        highlightedPosition
    }

    var activeTriggerPosition: Int? {
        accessibilityPosition ?? highlightedPosition
    }

    var revealPosition: Int? {
        accessibilityPosition ?? highlightedPosition
    }

    var isAccessibilityActive: Bool {
        accessibilityPosition != nil
    }

    /// Bumped by every keyboard / controller move so a scrolling menu can bring
    /// the newly highlighted item into view.
    @Published private(set) var keyboardMoveCount = 0

    private(set) var selectablePositions: [Int] = []
    private(set) var isOpen = false
    private var isScrolling: Bool {
        PointerHoverScrollState.shared.isScrolling
    }
    var isSuppressedByKeyboard: Bool {
        PointerHoverScrollState.shared.isSuppressedByKeyboardOrController || initialHoverCheckpoint != nil
    }
    private var initialHoverCheckpoint: UInt64?
    private(set) var pinnedPosition: Int?
    private var rawHoveredPosition: Int?

    init() {
        Self.instances.removeAll { $0.value == nil }
        Self.instances.append(WeakBox(self))
    }

    func isSelected(_ position: Int) -> Bool {
        highlightedPosition == position
    }

    func isHovered(_ position: Int) -> Bool {
        highlightedPosition == position
    }

    func isAccessibilityFocused(_ position: Int) -> Bool {
        accessibilityPosition == position
    }

    /// Opens the surface with no item highlighted by default (`highlightedPosition == nil`,
    /// `accessibilityPosition == nil`).
    func open(
        selectablePositions: [Int],
        initiallySuppressed: Bool = false
    ) {
        self.selectablePositions = selectablePositions
        isOpen = true
        if initiallySuppressed, !PointerHoverScrollState.shared.isSuppressedByKeyboardOrController {
            initialHoverCheckpoint = PointerHoverScrollState.shared.capturePointerMoveCheckpoint()
        } else {
            initialHoverCheckpoint = nil
        }
        pinnedPosition = nil
        rawHoveredPosition = nil
        highlightedPosition = nil
        accessibilityPosition = nil
    }

    func close() {
        isOpen = false
        selectablePositions = []
        highlightedPosition = nil
        accessibilityPosition = nil
        pinnedPosition = nil
        rawHoveredPosition = nil
        initialHoverCheckpoint = nil
    }

    /// Moves `highlightedPosition` by `offset` and reports whether the surface
    /// consumed the key. When `highlightedPosition` is `nil`, moving up
    /// (`offset < 0`) highlights the last selectable item and moving down
    /// (`offset > 0`) highlights the first selectable item. When an item is
    /// already highlighted, movement stops at the first and last selectable
    /// positions instead of wrapping. If accessibility is currently active,
    /// `accessibilityPosition` follows the new `highlightedPosition`.
    @discardableResult
    func moveHighlight(by offset: Int) -> Bool {
        PointerHoverScrollState.shared.noteSelectionMovedByKeyboardOrController()
        guard !selectablePositions.isEmpty else {
            return false
        }
        guard offset != 0 else {
            return true
        }
        let targetIndex: Int
        if let current = (highlightedPosition ?? accessibilityPosition)
            .flatMap({ selectablePositions.firstIndex(of: $0) }) {
            targetIndex = min(
                max(0, current + offset),
                selectablePositions.count - 1
            )
        } else {
            targetIndex = offset < 0 ? (selectablePositions.count - 1) : 0
        }
        let nextPosition = selectablePositions[targetIndex]
        highlightedPosition = nextPosition
        if accessibilityPosition != nil {
            accessibilityPosition = nextPosition
        }
        keyboardMoveCount += 1
        return true
    }

    /// Moves accessibility focus (`accessibilityPosition`) forward (`Tab` / `R1`)
    /// or backward (`Shift + Tab` / `L1`) across `selectablePositions` (skipping
    /// disabled menu items and dividers), wrapping around at both ends and keeping
    /// `highlightedPosition` synchronized.
    @discardableResult
    func moveAccessibility(forward: Bool) -> Bool {
        PointerHoverScrollState.shared.noteSelectionMovedByKeyboardOrController()
        guard !selectablePositions.isEmpty else {
            return false
        }
        let targetIndex: Int
        if let current = accessibilityPosition,
           let currentIndex = selectablePositions.firstIndex(of: current) {
            if forward {
                targetIndex = (currentIndex + 1) % selectablePositions.count
            } else {
                targetIndex = (currentIndex - 1 + selectablePositions.count) % selectablePositions.count
            }
        } else {
            targetIndex = forward ? 0 : (selectablePositions.count - 1)
        }
        let nextPosition = selectablePositions[targetIndex]
        accessibilityPosition = nextPosition
        highlightedPosition = nextPosition
        keyboardMoveCount += 1
        return true
    }

    /// Exits accessibility mode on this menu surface, keeping `highlightedPosition`
    /// unchanged. Returns `true` if accessibility was active and cleared.
    @discardableResult
    func clearAccessibility() -> Bool {
        guard accessibilityPosition != nil else {
            return false
        }
        accessibilityPosition = nil
        return true
    }

    /// Standard keyboard/controller handler for a single-level menu.
    func handleStandardMenuKey(
        keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags = [],
        onActivate: () -> Void,
        onDismiss: () -> Void
    ) -> Bool {
        let flags = PlaybackShortcutKey.normalizedModifiers(modifierFlags)
        if keyCode == MenuGate.tabKeyCode {
            if flags.isEmpty {
                _ = moveAccessibility(forward: true)
                return true
            }
            if flags == .shift {
                _ = moveAccessibility(forward: false)
                return true
            }
            return false
        }
        guard flags.isEmpty else {
            return false
        }
        switch keyCode {
        case 53:
            if clearAccessibility() {
                return true
            }
            onDismiss()
            return true
        case 126:
            _ = moveHighlight(by: -1)
            return true
        case 125:
            _ = moveHighlight(by: 1)
            return true
        case 123, 124:
            return true
        case 36, 76, 49:
            onActivate()
            return true
        default:
            return false
        }
    }

    func selectPosition(_ position: Int) {
        guard selectablePositions.contains(position) else {
            return
        }
        if highlightedPosition != position {
            highlightedPosition = position
        }
    }

    /// Pins the highlighted item on the parent menu while a submenu triggered
    /// by `position` is open.
    func setPinnedPosition(_ position: Int?) {
        let validated = position.flatMap { selectablePositions.contains($0) ? $0 : nil }
        guard pinnedPosition != validated else {
            return
        }
        pinnedPosition = validated
        if let validated {
            if highlightedPosition != validated {
                highlightedPosition = validated
            }
        } else if !isScrolling, !isSuppressedByKeyboard {
            syncHoveredPosition()
        }
    }

    /// Unpins the parent trigger when its submenu is closed by keyboard,
    /// preserving the trigger item's highlight until the pointer moves.
    func unpinKeepingHighlight() {
        let pinned = pinnedPosition
        pinnedPosition = nil
        accessibilityPosition = nil
        if let pinned, highlightedPosition != pinned {
            highlightedPosition = pinned
        }
    }

    func noteHover(_ isHovered: Bool, at position: Int) {
        if isHovered {
            rawHoveredPosition = selectablePositions.contains(position) ? position : nil
        } else if rawHoveredPosition == position {
            rawHoveredPosition = nil
        }
        guard !isScrolling, !isSuppressedByKeyboard else {
            return
        }
        syncHoveredPosition()
    }

    func updatePointerHover(position: Int?) {
        rawHoveredPosition = position.flatMap {
            selectablePositions.contains($0) ? $0 : nil
        }
        guard !isScrolling, !isSuppressedByKeyboard else {
            return
        }
        syncHoveredPosition()
    }

    private func clearInitialHoverCheckpoint() -> Bool {
        guard initialHoverCheckpoint != nil else {
            return false
        }
        initialHoverCheckpoint = nil
        return true
    }

    private func syncForPointerMove(wasGloballySuppressed: Bool) -> Bool {
        guard isOpen else {
            return false
        }
        let hadInitialCheckpoint = initialHoverCheckpoint != nil
        if let checkpoint = initialHoverCheckpoint,
           PointerHoverScrollState.shared.pointerMoveGeneration != checkpoint
        {
            initialHoverCheckpoint = nil
        }
        let wasLocallySuppressed = hadInitialCheckpoint && initialHoverCheckpoint == nil
        let wasSuppressed = wasGloballySuppressed || wasLocallySuppressed
        if wasSuppressed, rawHoveredPosition == nil {
            return true
        }
        if !isSuppressedByKeyboard, !isScrolling {
            syncHoveredPosition()
        }
        return wasSuppressed
    }

    private func syncForPointerStateChange() {
        guard isOpen else {
            return
        }
        if AppCursorVisibility.isCursorHidden {
            if !isSuppressedByKeyboard, pinnedPosition == nil, highlightedPosition != nil {
                highlightedPosition = nil
            }
        } else if !isScrolling, !isSuppressedByKeyboard {
            syncHoveredPosition()
        }
    }

    private func syncHoveredPosition() {
        if let pinnedPosition {
            if highlightedPosition != pinnedPosition {
                highlightedPosition = pinnedPosition
            }
            return
        }
        let next: Int?
        if AppCursorVisibility.isCursorHidden {
            next = nil
        } else if let rawHoveredPosition, selectablePositions.contains(rawHoveredPosition) {
            next = rawHoveredPosition
        } else {
            next = nil
        }
        if highlightedPosition != next {
            highlightedPosition = next
        }
    }
}
