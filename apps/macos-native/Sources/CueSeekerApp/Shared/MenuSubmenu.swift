import AppKit
import CoreGraphics
import SwiftUI

/// Which trigger's submenu is open and how the pointer may cross to it, for
/// any menu whose items open submenus. `Parent` names the triggers.
@MainActor
final class MenuSubmenuState<Parent: Hashable>: ObservableObject {
    static var hoverOpenDelayNanoseconds: UInt64 { 100_000_000 }

    @Published private(set) var openParent: Parent?
    private(set) var opensSubmenuHighlightingFirstItem = false
    var onOpenParentChange: ((Parent?) -> Void)?
    weak var parentHighlight: MenuHighlightModel?
    /// Set while the pointer is crossing to the open submenu. The items it
    /// merely passes over on the way do not take the highlight or close
    /// anything until the crossing ends.
    private(set) var isPointerInSafeArea = false
    private var parentItemFrames: [Parent: CGRect] = [:]
    private var safeAreaAnchor: CGPoint?
    private var safeAreaVelocitySample: (point: CGPoint, timestamp: TimeInterval)?
    /// Whether the pointer's last sideways step went toward the submenu. A
    /// step straight up or down keeps what the one before it said.
    private var isMovingTowardSubmenu = true
    private var lastPointerLocation: CGPoint?
    private var safeAreaTimeout: Task<Void, Never>?
    private var pendingHoverOpen: (trigger: Parent, task: Task<Void, Never>)?
    private var pendingCrossingSettleTask: Task<Void, Never>?
    /// Set when a click or a key opens the submenu. Until the pointer really
    /// moves, what the items report is the submenu appearing under a pointer
    /// that stands still, not the pointer going anywhere.
    private var waitsForPointerMove = false
    /// The item under the pointer as the items last reported it, whether or
    /// not that report has taken effect yet.
    private var hoveredItem: HoveredItem?

    private struct HoveredItem {
        let position: Int
        let trigger: Parent?
        let highlight: MenuHighlightModel?
    }

    /// Every item of the menu reports its hover here. `trigger` is the submenu
    /// an enabled trigger opens and nil for every other item; `highlight` is
    /// the menu's highlight, nil for items that never take it.
    ///
    /// While the pointer is crossing to the submenu, or has not moved since a
    /// click or a key opened it, the report is only remembered. It takes
    /// effect once the pointer's own rules apply again.
    func noteItemHover(
        _ isHovered: Bool,
        at position: Int,
        trigger: Parent?,
        highlight: MenuHighlightModel?
    ) {
        if let highlight {
            parentHighlight = highlight
        }
        let item = HoveredItem(
            position: position,
            trigger: trigger,
            highlight: highlight
        )
        if isHovered {
            hoveredItem = item
        } else if hoveredItem?.position == position {
            hoveredItem = nil
        }
        if (highlight ?? parentHighlight)?.isSuppressedByKeyboard == true {
            cancelPendingHoverOpen()
            highlight?.noteHover(isHovered, at: position)
            return
        }
        guard !isPointerInSafeArea, !waitsForPointerMove else {
            highlight?.noteHover(isHovered, at: position)
            return
        }
        if isHovered {
            cancelPendingCrossingSettle()
        }
        apply(item, isHovered: isHovered)
    }

    func open(_ action: Parent, highlightsFirstSubmenuItem: Bool = false) {
        cancelPendingHoverOpen()
        cancelPendingCrossingSettle()
        if openParent != nil, openParent != action {
            parentHighlight?.setPinnedPosition(nil)
            updateOpenParent(nil)
        }
        if let parentHighlight {
            let position = parentHighlight.activeTriggerPosition ?? parentHighlight.highlightedPosition
            parentHighlight.clearAccessibility()
            if let position {
                parentHighlight.selectPosition(position)
                parentHighlight.setPinnedPosition(position)
            }
        }
        opensSubmenuHighlightingFirstItem = highlightsFirstSubmenuItem
        updateOpenParent(action)
        waitsForPointerMove = true
        PointerHoverScrollState.shared.noteSelectionMovedByKeyboardOrController(
            for: parentHighlight?.surface ?? .main
        )
    }

    @discardableResult
    func closeSubmenu() -> Bool {
        cancelPendingHoverOpen()
        cancelPendingCrossingSettle()
        guard openParent != nil else {
            return false
        }
        parentHighlight?.unpinKeepingHighlight()
        updateOpenParent(nil)
        waitsForPointerMove = true
        PointerHoverScrollState.shared.noteSelectionMovedByKeyboardOrController(
            for: parentHighlight?.surface ?? .main
        )
        return true
    }

    @discardableResult
    private func closeSubmenuForPointerExit() -> Bool {
        cancelPendingCrossingSettle()
        guard openParent != nil else {
            return false
        }
        parentHighlight?.setPinnedPosition(nil)
        updateOpenParent(nil)
        return true
    }

    func updateParentItemFrames(
        _ frames: [Parent: CGRect]
    ) {
        guard parentItemFrames != frames else {
            return
        }
        parentItemFrames = frames
        if openParent != nil {
            objectWillChange.send()
        }
    }

    /// Routes keyboard / controller keys across a parent menu and its active
    /// single-level submenu: Right / Return / Space on an enabled trigger opens
    /// the submenu, Left closes an open submenu keeping parent highlight,
    /// Tab / Shift+Tab / Up / Down act on the topmost open surface, and
    /// Esc / controller circle clears accessibility focus first, then closes
    /// only the submenu before dismissing the parent menu.
    func handleMenuKey(
        keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags = [],
        isRepeat: Bool,
        parentHighlight: MenuHighlightModel,
        submenuHighlight: MenuHighlightModel,
        submenuTriggerForPosition: (Int) -> Parent?,
        onActivateParent: (Int) -> Void,
        onActivateSubmenu: (Parent, Int) -> Void,
        onDismiss: () -> Void
    ) -> Bool {
        let flags = PlaybackShortcutKey.normalizedModifiers(modifierFlags)
        if keyCode == MenuGate.tabKeyCode {
            let targetHighlight = openParent != nil ? submenuHighlight : parentHighlight
            let handled = targetHighlight.handleStandardMenuKey(
                keyCode: keyCode,
                modifierFlags: flags,
                onActivate: {},
                onDismiss: {}
            )
            if handled { cancelPendingHoverOpen() }
            return handled
        }
        guard flags.isEmpty else {
            return false
        }
        if let activeParent = openParent {
            switch keyCode {
            case 123:
                if !isRepeat {
                    _ = closeSubmenu()
                }
                return true
            case 124:
                return true
            case 125, 126:
                return submenuHighlight.handleStandardMenuKey(
                    keyCode: keyCode,
                    modifierFlags: flags,
                    onActivate: {},
                    onDismiss: {}
                )
            case 36, 76, 49:
                guard !isRepeat,
                      let position = submenuHighlight.activeTriggerPosition,
                      submenuHighlight.selectablePositions.contains(position)
                else {
                    return true
                }
                onActivateSubmenu(activeParent, position)
                return true
            case 53:
                guard !isRepeat else {
                    return true
                }
                if submenuHighlight.clearAccessibility() {
                    return true
                }
                _ = closeSubmenu()
                return true
            default:
                return false
            }
        }

        switch keyCode {
        case 124, 125, 126, 36, 76, 49, 53: cancelPendingHoverOpen()
        default: break
        }
        switch keyCode {
        case 124:
            if !isRepeat,
               let position = parentHighlight.activeTriggerPosition,
               parentHighlight.selectablePositions.contains(position),
               let trigger = submenuTriggerForPosition(position)
            {
                open(trigger, highlightsFirstSubmenuItem: true)
            }
            return true
        case 123:
            return true
        case 125, 126:
            return parentHighlight.handleStandardMenuKey(
                keyCode: keyCode,
                modifierFlags: flags,
                onActivate: {},
                onDismiss: {}
            )
        case 36, 76, 49:
            guard !isRepeat,
                  let position = parentHighlight.activeTriggerPosition,
                  parentHighlight.selectablePositions.contains(position)
            else {
                return true
            }
            if let trigger = submenuTriggerForPosition(position) {
                open(trigger, highlightsFirstSubmenuItem: true)
            } else {
                onActivateParent(position)
            }
            return true
        case 53:
            guard !isRepeat else {
                return true
            }
            if parentHighlight.clearAccessibility() {
                return true
            }
            onDismiss()
            return true
        default:
            return false
        }
    }

    func parentItemFrame(
        for action: Parent
    ) -> CGRect? {
        parentItemFrames[action]
    }

    /// Where the pointer moved to, told by the menu gate rather than waited
    /// for from the menu's own views: an open menu's barrier spends the moves
    /// that land outside it, and those moves are what AppKit needs to notice a
    /// pointer leaving. Only real moves are told. Every frame is in the
    /// container's space.
    func notePointer(
        _ point: CGPoint,
        timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime,
        parentMenuFrame: CGRect,
        triggerFrame: CGRect?,
        submenuFrame: CGRect?
    ) {
        let previousPointerLocation = lastPointerLocation
        guard openParent != nil else {
            lastPointerLocation = point
            waitsForPointerMove = false
            clearSafeArea()
            cancelPendingCrossingSettle()
            if !parentMenuFrame.contains(point) { cancelPendingHoverOpen() }
            return
        }
        guard let triggerFrame, let submenuFrame else { return }
        lastPointerLocation = point
        if safeAreaAnchor == nil, let previousPointerLocation, triggerFrame.contains(previousPointerLocation) {
            safeAreaAnchor = previousPointerLocation
        }
        if let previousPointerLocation, point.x != previousPointerLocation.x {
            isMovingTowardSubmenu = (submenuFrame.midX >= parentMenuFrame.midX)
                == (point.x > previousPointerLocation.x)
        }
        let didClearWait = waitsForPointerMove
        waitsForPointerMove = false
        if triggerFrame.contains(point) {
            // The crossing starts wherever the pointer last stood on the
            // trigger, so the safe area follows it along that item.
            clearSafeArea()
            cancelPendingCrossingSettle()
            safeAreaAnchor = point
            isMovingTowardSubmenu = true
            if didClearWait { schedulePendingCrossingSettle() }
            return
        }
        if submenuFrame.contains(point) {
            // Arrived: there is nothing left to cross.
            clearSafeArea()
            cancelPendingCrossingSettle()
            return
        }
        if MenuSubmenuSafeArea.containsInCorridor(
            point,
            triggerFrame: triggerFrame,
            parentMenuFrame: parentMenuFrame,
            submenuFrame: submenuFrame
        ) {
            let preservedAnchor = safeAreaAnchor
            clearSafeArea()
            cancelPendingCrossingSettle()
            let isRight = submenuFrame.midX >= parentMenuFrame.midX
            safeAreaAnchor = preservedAnchor ?? CGPoint(
                x: isRight ? triggerFrame.maxX : triggerFrame.minX,
                y: point.y
            )
            isMovingTowardSubmenu = false
            return
        }
        if isMovingTowardSubmenu,
           MenuSubmenuSafeArea.contains(
               point,
               anchor: safeAreaAnchor,
               parentMenuFrame: parentMenuFrame,
               submenuFrame: submenuFrame
           ),
           safeAreaVelocitySample.map({
               !MenuSubmenuSafeArea.isMovingSlowly(from: $0.point, at: $0.timestamp, to: point, at: timestamp)
           }) ?? true {
            cancelPendingCrossingSettle()
            isPointerInSafeArea = true
            safeAreaVelocitySample = (point, timestamp)
            restartSafeAreaTimeout()
            return
        }
        // Out of the area, turned away, or slowed below the crossing speed:
        // the crossing is over until the pointer comes back to the trigger.
        clearSafeArea()
        if !parentMenuFrame.contains(point) {
            cancelPendingCrossingSettle()
            closeSubmenuForPointerExit()
        } else {
            // MenuGate runs notePointer before PointerHoverSession refreshes
            // hoveredItem; defer settling until after that pass so exiting
            // onto another item or non-corridor padding never flashes or stalls.
            schedulePendingCrossingSettle()
        }
    }

    func reset() {
        cancelPendingHoverOpen()
        cancelPendingCrossingSettle()
        hoveredItem = nil
        lastPointerLocation = nil
        parentHighlight?.setPinnedPosition(nil)
        updateOpenParent(nil)
        clearSafeArea()
    }

    /// Hovering a trigger waits `hoverOpenDelayNanoseconds` before opening the
    /// first submenu, while switching from an already open submenu stays
    /// immediate. Any other item closes the submenu immediately.
    private func apply(_ item: HoveredItem, isHovered: Bool) {
        item.highlight?.noteHover(isHovered, at: item.position)
        guard let trigger = item.trigger else {
            if isHovered {
                cancelPendingHoverOpen()
                parentHighlight?.setPinnedPosition(nil)
                updateOpenParent(nil)
            }
            return
        }
        guard isHovered else {
            if pendingHoverOpen?.trigger == trigger { cancelPendingHoverOpen() }
            return
        }
        guard openParent != nil else {
            schedulePendingHoverOpen(item, trigger: trigger)
            return
        }
        if openParent != trigger {
            parentHighlight?.setPinnedPosition(nil)
            updateOpenParent(nil)
        }
        openFromHover(item, trigger: trigger)
    }

    private func openFromHover(_ item: HoveredItem, trigger: Parent) {
        item.highlight?.clearAccessibility()
        item.highlight?.setPinnedPosition(item.position)
        opensSubmenuHighlightingFirstItem = false
        updateOpenParent(trigger)
    }

    private func schedulePendingHoverOpen(_ item: HoveredItem, trigger: Parent) {
        guard pendingHoverOpen?.trigger != trigger else { return }
        cancelPendingHoverOpen()
        pendingHoverOpen = (trigger, Task { [weak self] in
            try? await Task.sleep(nanoseconds: Self.hoverOpenDelayNanoseconds)
            guard !Task.isCancelled, let self, self.pendingHoverOpen?.trigger == trigger else { return }
            self.pendingHoverOpen = nil
            guard self.openParent == nil, !self.waitsForPointerMove,
                  !PointerHoverScrollState.shared.isScrolling,
                  self.parentHighlight?.isSuppressedByKeyboard != true,
                  let current = self.hoveredItem,
                  current.position == item.position, current.trigger == trigger
            else { return }
            self.openFromHover(current, trigger: trigger)
        })
    }

    private func cancelPendingHoverOpen() {
        pendingHoverOpen?.task.cancel()
        pendingHoverOpen = nil
    }

    /// The crossing ended: apply whichever item the pointer now rests on,
    /// and resting on no item (including non-corridor parent padding) closes
    /// the submenu and clears parent highlight.
    private func settleCrossing() {
        if let hoveredItem {
            apply(hoveredItem, isHovered: true)
        } else {
            closeSubmenuForPointerExit()
        }
    }

    private func restartSafeAreaTimeout() {
        safeAreaTimeout?.cancel()
        safeAreaTimeout = Task { [weak self] in
            try? await Task.sleep(
                nanoseconds: MenuSubmenuSafeArea.pointerRestLimitNanoseconds
            )
            guard !Task.isCancelled, let self else { return }
            self.safeAreaTimeout = nil
            guard self.isPointerInSafeArea,
                  self.parentHighlight?.isSuppressedByKeyboard != true else {
                return
            }
            // The pointer stopped inside the area instead of crossing it.
            self.clearSafeArea()
            self.settleCrossing()
        }
    }

    private func clearSafeArea() {
        safeAreaAnchor = nil
        safeAreaVelocitySample = nil
        isPointerInSafeArea = false
        safeAreaTimeout?.cancel()
        safeAreaTimeout = nil
    }

    private func schedulePendingCrossingSettle() {
        pendingCrossingSettleTask?.cancel()
        pendingCrossingSettleTask = Task { @MainActor [weak self] in
            self?.settlePendingCrossingIfNeeded()
        }
    }

    private func cancelPendingCrossingSettle() {
        pendingCrossingSettleTask?.cancel()
        pendingCrossingSettleTask = nil
    }

    private func settlePendingCrossingIfNeeded() {
        guard !Task.isCancelled, pendingCrossingSettleTask != nil else {
            return
        }
        pendingCrossingSettleTask = nil
        guard openParent != nil,
              !isPointerInSafeArea,
              !waitsForPointerMove,
              parentHighlight?.isSuppressedByKeyboard != true
        else {
            return
        }
        settleCrossing()
    }

    private func updateOpenParent(_ action: Parent?) {
        guard openParent != action else {
            return
        }
        let startedAt = ProcessInfo.processInfo.systemUptime
        openParent = action
        if action == nil {
            opensSubmenuHighlightingFirstItem = false
            waitsForPointerMove = false
            clearSafeArea()
            cancelPendingCrossingSettle()
        } else {
            isMovingTowardSubmenu = true
        }
        onOpenParentChange?(action)
        if let action {
            DebugInteractionLatencyProbe.recordPopoverOpen(
                menuID: "submenu_\(action)",
                owner: "submenu",
                trigger: "open_submenu",
                startedAt: startedAt
            )
        }
    }
}

/// The area the pointer may cross without the open submenu closing: a direct
/// horizontal corridor from the trigger across parent padding to the submenu,
/// plus a 4-point trapezoid from where the pointer left to the submenu's near
/// edge so diagonal crossing over sibling items stays protected.
enum MenuSubmenuSafeArea {
    /// How long the pointer may stand still inside the area before it counts
    /// as having stopped there rather than crossing it.
    static let pointerRestLimitNanoseconds: UInt64 = 50_000_000

    /// Minimum crossing speed inside the safe area (0.1 pt/ms = 100 pt/s).
    static let minimumPointerSpeedPointsPerSecond: CGFloat = 100

    static func isMovingSlowly(
        from previousPoint: CGPoint,
        at previousTimestamp: TimeInterval,
        to point: CGPoint,
        at timestamp: TimeInterval
    ) -> Bool {
        let dt = timestamp - previousTimestamp
        guard dt > 0 else { return false }
        let dx = point.x - previousPoint.x
        let dy = point.y - previousPoint.y
        let threshold = CGFloat(dt) * minimumPointerSpeedPointsPerSecond
        return dx * dx + dy * dy < threshold * threshold
    }

    /// Direct horizontal corridor bridging the trigger's near edge to the
    /// submenu's near edge (with 1pt overlap on each side) across the trigger's
    /// vertical span, covering the parent menu's near padding and any gap.
    static func containsInCorridor(
        _ point: CGPoint,
        triggerFrame: CGRect,
        parentMenuFrame: CGRect,
        submenuFrame: CGRect
    ) -> Bool {
        guard submenuFrame.width > 0, submenuFrame.height > 0,
              point.y >= triggerFrame.minY, point.y <= triggerFrame.maxY
        else { return false }
        let isRight = submenuFrame.midX >= parentMenuFrame.midX
        let minX = isRight ? triggerFrame.maxX - 1 : submenuFrame.maxX - 1
        let maxX = isRight ? submenuFrame.minX + 1 : triggerFrame.minX + 1
        return maxX > minX && point.x >= minX && point.x <= maxX
    }

    static func contains(
        _ point: CGPoint,
        anchor: CGPoint?,
        parentMenuFrame: CGRect,
        submenuFrame: CGRect
    ) -> Bool {
        guard let anchor, submenuFrame.width > 0, submenuFrame.height > 0 else {
            return false
        }
        let isRight = submenuFrame.midX >= parentMenuFrame.midX
        let edgeX = isRight ? submenuFrame.minX : submenuFrame.maxX
        let anchorX = isRight ? anchor.x - 1 : anchor.x + 1
        guard isRight ? anchorX < edgeX : anchorX > edgeX else {
            return false
        }
        return quadContains(
            point,
            CGPoint(x: anchorX, y: anchor.y - 2),
            CGPoint(x: edgeX, y: submenuFrame.minY),
            CGPoint(x: edgeX, y: submenuFrame.maxY),
            CGPoint(x: anchorX, y: anchor.y + 2)
        )
    }

    private static func quadContains(
        _ point: CGPoint,
        _ a: CGPoint,
        _ b: CGPoint,
        _ c: CGPoint,
        _ d: CGPoint
    ) -> Bool {
        let d1 = cross(point, a, b)
        let d2 = cross(point, b, c)
        let d3 = cross(point, c, d)
        let d4 = cross(point, d, a)
        let hasNegative = d1 < 0 || d2 < 0 || d3 < 0 || d4 < 0
        let hasPositive = d1 > 0 || d2 > 0 || d3 > 0 || d4 > 0
        return !(hasNegative && hasPositive)
    }

    private static func cross(
        _ point: CGPoint,
        _ a: CGPoint,
        _ b: CGPoint
    ) -> CGFloat {
        (point.x - b.x) * (a.y - b.y) - (a.x - b.x) * (point.y - b.y)
    }
}

enum MenuSubmenuGeometry {
    static let horizontalGap: CGFloat = 0

    static func frame(
        parentMenuFrame: CGRect,
        parentItemFrame: CGRect,
        submenuSize: CGSize,
        visibleRect: CGRect,
        edgeInset: CGFloat = 0
    ) -> CGRect {
        let minX = visibleRect.minX + edgeInset
        let maxX = max(minX, visibleRect.maxX - edgeInset)
        let minY = visibleRect.minY + edgeInset
        let maxY = max(minY, visibleRect.maxY - edgeInset)
        let availableHeight = max(0, maxY - minY)

        let width = max(0, submenuSize.width)
        // A submenu never flips to the other side of its parent. When the
        // boundary cannot hold it, it gives up height and scrolls the rest.
        let height = max(0, min(submenuSize.height, availableHeight))

        var x = parentMenuFrame.maxX + horizontalGap
        if x + width > maxX {
            x = parentMenuFrame.minX - horizontalGap - width
        }
        if maxX - width > minX {
            x = max(minX, min(x, maxX - width))
        } else {
            x = minX
        }

        var y = parentMenuFrame.minY + parentItemFrame.minY - MenuMetrics.padding
        if y < minY {
            y = minY
        }
        if y + height > maxY {
            y = max(minY, maxY - height)
        }

        return CGRect(x: x, y: y, width: width, height: height)
    }
}
