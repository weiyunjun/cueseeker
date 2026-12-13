import AppKit
import SwiftUI

/// Manages the unified highlight state (`highlightedPosition`) for an open
/// popup menu or submenu surface, following
/// `docs/human/requirements/20261022-UI-Unify Popup Menu Hover And Select And
/// Suppress Hover After Keyboard Or Controller Navigation.md`.
///
/// - Pointer-opened popup menus and submenus open with no item highlighted
///   (`highlightedPosition == nil`).
/// - Keyboard/controller/accessibility-opened menus and submenus open with the
///   first selectable item highlighted (`highlightedPosition == selectablePositions.first`,
///   `accessibilityPosition == nil`) while suppressing stationary pointer hover
///   until the mouse actually moves.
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
    private static var armedNonPointerMenuOpenToken: UInt64?
    private static var nextArmedNonPointerMenuOpenToken: UInt64 = 0

    static func armNextMenuOpenAsNonPointer() {
        nextArmedNonPointerMenuOpenToken &+= 1
        let token = nextArmedNonPointerMenuOpenToken
        armedNonPointerMenuOpenToken = token
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            if armedNonPointerMenuOpenToken == token {
                armedNonPointerMenuOpenToken = nil
            }
        }
    }

    @discardableResult
    static func consumeArmedNonPointerMenuOpen() -> Bool {
        guard armedNonPointerMenuOpenToken != nil else {
            return false
        }
        armedNonPointerMenuOpenToken = nil
        return true
    }

    static func clearArmedNonPointerMenuOpen() {
        armedNonPointerMenuOpenToken = nil
    }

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

    private(set) var highlightedPosition: Int?
    private(set) var accessibilityPosition: Int?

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
    private(set) var selectableItemIDs: [Int: String] = [:]
    private(set) var isOpen = false
    private var isScrolling: Bool {
        PointerHoverScrollState.shared.isScrolling
    }
    var isSuppressedByKeyboard: Bool {
        PointerHoverScrollState.shared.isSuppressedByKeyboardOrController
            || initialHoverCheckpoint != nil
            || keyboardInitialHighlightCheckpoint != nil
    }
    private var initialHoverCheckpoint: UInt64?
    private var keyboardInitialHighlightCheckpoint: UInt64?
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

    /// Opens the surface. Pointer opens leave `highlightedPosition == nil`;
    /// keyboard/accessibility/controller opens (`highlightsFirstItem == true`)
    /// highlight the first selectable item without activating accessibility
    /// focus and suppress stationary pointer hover until real mouse movement.
    func open(
        selectablePositions: [Int],
        selectableItemIDs: [Int: String] = [:],
        initiallySuppressed: Bool = false,
        highlightsFirstItem: Bool = false
    ) {
        self.selectablePositions = selectablePositions
        self.selectableItemIDs = selectableItemIDs
        isOpen = true
        let initialHighlight = highlightsFirstItem ? selectablePositions.first : nil
        if initialHighlight != nil {
            PointerHoverScrollState.shared.noteSelectionMovedByKeyboardOrController()
            keyboardInitialHighlightCheckpoint = PointerHoverScrollState.shared.capturePointerMoveCheckpoint()
            initialHoverCheckpoint = nil
        } else {
            keyboardInitialHighlightCheckpoint = nil
            if initiallySuppressed, !PointerHoverScrollState.shared.isSuppressedByKeyboardOrController {
                initialHoverCheckpoint = PointerHoverScrollState.shared.capturePointerMoveCheckpoint()
            } else {
                initialHoverCheckpoint = nil
            }
        }
        pinnedPosition = nil
        rawHoveredPosition = nil
        setPositions(highlighted: initialHighlight, accessibility: nil)
    }

    func updateSelectablePositions(
        _ newPositions: [Int],
        selectableItemIDs newItemIDs: [Int: String] = [:],
        notifies: Bool = true
    ) {
        guard newPositions != selectablePositions || newItemIDs != selectableItemIDs else { return }
        let oldItemIDs = selectableItemIDs
        let newPositionByID = Dictionary(newPositions.compactMap { p in newItemIDs[p].map { ($0, p) } }, uniquingKeysWith: { first, _ in first })
        let newPositionSet = Set(newPositions)
        let remap: (Int?) -> Int? = { pos in
            guard let pos else { return nil }
            if let oldID = oldItemIDs[pos] { return newPositionByID[oldID] }
            return newPositionSet.contains(pos) ? pos : nil
        }
        selectablePositions = newPositions
        selectableItemIDs = newItemIDs
        pinnedPosition = remap(pinnedPosition)
        rawHoveredPosition = remap(rawHoveredPosition)
        setPositions(highlighted: remap(highlightedPosition), accessibility: remap(accessibilityPosition), notifies: notifies)
    }

    func close() {
        isOpen = false
        selectablePositions = []
        selectableItemIDs = [:]
        pinnedPosition = nil
        rawHoveredPosition = nil
        initialHoverCheckpoint = nil
        keyboardInitialHighlightCheckpoint = nil
        setPositions(highlighted: nil, accessibility: nil)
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
        setPositions(
            highlighted: nextPosition,
            accessibility: accessibilityPosition != nil ? nextPosition : nil
        )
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
        setPositions(highlighted: nextPosition, accessibility: nextPosition)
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
        setPositions(highlighted: highlightedPosition, accessibility: nil)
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
        setPositions(highlighted: position, accessibility: accessibilityPosition)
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
            setPositions(highlighted: validated, accessibility: accessibilityPosition)
        } else if !isScrolling, !isSuppressedByKeyboard {
            syncHoveredPosition()
        }
    }

    /// Unpins the parent trigger when its submenu is closed by keyboard,
    /// preserving the trigger item's highlight until the pointer moves.
    func unpinKeepingHighlight() {
        let pinned = pinnedPosition
        pinnedPosition = nil
        setPositions(
            highlighted: pinned ?? highlightedPosition,
            accessibility: nil
        )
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
        let hadInitialCheckpoint = initialHoverCheckpoint != nil || keyboardInitialHighlightCheckpoint != nil
        if let checkpoint = initialHoverCheckpoint,
           PointerHoverScrollState.shared.pointerMoveGeneration != checkpoint
        {
            initialHoverCheckpoint = nil
        }
        if let checkpoint = keyboardInitialHighlightCheckpoint,
           PointerHoverScrollState.shared.pointerMoveGeneration != checkpoint
        {
            keyboardInitialHighlightCheckpoint = nil
        }
        let wasLocallySuppressed = hadInitialCheckpoint
            && initialHoverCheckpoint == nil
            && keyboardInitialHighlightCheckpoint == nil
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
            if !isSuppressedByKeyboard, pinnedPosition == nil {
                setPositions(highlighted: nil, accessibility: accessibilityPosition)
            }
        } else if !isScrolling, !isSuppressedByKeyboard {
            syncHoveredPosition()
        }
    }

    private func syncHoveredPosition() {
        if let pinnedPosition {
            setPositions(highlighted: pinnedPosition, accessibility: accessibilityPosition)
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
        setPositions(highlighted: next, accessibility: accessibilityPosition)
    }

    private func setPositions(highlighted: Int?, accessibility: Int?, notifies: Bool = true) {
        guard highlightedPosition != highlighted || accessibilityPosition != accessibility else { return }
        if notifies { objectWillChange.send() }
        highlightedPosition = highlighted
        accessibilityPosition = accessibility
    }
}
