import AppKit
import Foundation
import SwiftUI

extension Notification.Name {
    static let cueSeekerScrollDebounceSettled = Notification.Name(
        "CueSeekerScrollDebounceSettled"
    )
    static let cueSeekerHoverSuppressed = Notification.Name(
        "CueSeekerHoverSuppressed"
    )
    static let cueSeekerMousePressEnded = Notification.Name(
        "CueSeekerMousePressEnded"
    )
}

/// Pure screen-coordinate displacement gate matching `cmdk` / `useListNavigation`
/// stationary-pointer filtering: rejects zero-delta pseudo-moves synthesized by
/// scroll reflow or view mounting until physical pointer displacement meets threshold.
enum PointerDisplacementGate {
    static let wakeMovementThreshold: CGFloat = 0.5

    static func hasMovedAtLeastWakeThreshold(from origin: CGPoint, to current: CGPoint) -> Bool {
        hypot(current.x - origin.x, current.y - origin.y) >= wakeMovementThreshold
    }
}

/// Coordinates the 300ms scroll-end debounce, hover suppression, and wake
/// checkpoint state for pointer hover, tooltip, and pointer shape updates.
@MainActor
final class PointerHoverScrollState {
    static let shared = PointerHoverScrollState()
    static let debounceNanoseconds: UInt64 = 300_000_000

    private(set) var isScrolling = false
    private(set) var suppressedSurfaces: Set<TooltipSurface> = []
    private(set) var activeDiscreteTransitionSurfaces: Set<TooltipSurface> = []
    private var wakeOriginScreenLocations: [TooltipSurface: CGPoint] = [:]
    private var scrollWakeOriginScreenLocation: CGPoint?
    private(set) var pointerMoveGeneration: UInt64 = 0
    private var debounceTask: Task<Void, Never>?
    private var scrollDebounceDeadlineNs: UInt64 = 0
    private var didHideTooltipForScrollSurfaces: Set<TooltipSurface> = []
    private var didHideTooltipForAllSurfaces = false
    private var pendingWindowHoverSyncs: [ObjectIdentifier: (postNotification: Bool, allowsActivePress: Bool)] = [:]
    nonisolated(unsafe) private var focusObserverTokens: [NSObjectProtocol] = []

    init() {
        let center = NotificationCenter.default
        for name in [
            NSApplication.didBecomeActiveNotification,
            NSWindow.didBecomeKeyNotification,
            NSApplication.didResignActiveNotification,
            NSWindow.didResignKeyNotification,
            NSWindow.willCloseNotification,
        ] {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { notification in
                MainActor.assumeIsolated {
                    let window = notification.object as? NSWindow
                    PointerHoverSession.invalidateTopmostWindowCache()
                    if name == NSApplication.didResignActiveNotification
                        || name == NSWindow.didResignKeyNotification
                        || name == NSWindow.willCloseNotification
                    {
                        PointerHoverSession.endPressIfNeeded(
                            in: name == NSApplication.didResignActiveNotification ? nil : window,
                            clearsHover: true
                        )
                        if name == NSWindow.willCloseNotification, let cueWindow = window as? CueSeekerWindow {
                            TooltipCenter.shared.dismiss(for: cueWindow.tooltipSurface)
                        }
                        return
                    }
                    PointerHoverSession.evaluateExposedWindows()
                    if NSApp?.isActive == true { AppPointerShape.reevaluate(in: window) }
                    NotificationCenter.default.post(name: .cueSeekerScrollDebounceSettled, object: window)
                }
            }
            focusObserverTokens.append(token)
        }
    }

    func isSuppressed(for surface: TooltipSurface) -> Bool {
        suppressedSurfaces.contains(surface) || activeDiscreteTransitionSurfaces.contains(surface)
    }

    func isSuppressed(in window: NSWindow?) -> Bool {
        if let surface = (window as? CueSeekerWindow)?.tooltipSurface {
            return isSuppressed(for: surface)
        }
        return !suppressedSurfaces.isEmpty
    }

    func isHoverSuppressed(in window: NSWindow?) -> Bool { isScrolling || isSuppressed(in: window) }

    func isHoverBlocked(for surface: TooltipSurface) -> Bool {
        isScrolling || isSuppressed(for: surface) || AppCursorVisibility.isCursorHidden
    }

    func isHoverBlocked(in window: NSWindow?) -> Bool {
        isHoverSuppressed(in: window) || AppCursorVisibility.isCursorHidden
    }

    private func targetSurfaces(for surface: TooltipSurface?) -> [TooltipSurface] {
        surface.map { [$0] } ?? TooltipSurface.allCases
    }

    func setDiscreteSizeTransitionActive(
        _ isActive: Bool,
        for surface: TooltipSurface = .main
    ) {
        if isActive {
            guard activeDiscreteTransitionSurfaces.insert(surface).inserted else { return }
            PointerHoverSession.clearHoverForSurfaceTransition(surface)
            if surface == .main { CardHighlightModel.syncAllForPointerStateChange(clearsFrozenHover: true) }
            for cueWindow in matchingWindows(for: surface) {
                cueWindow.pointerController.noteKeyboardOrControllerSuppressedHover()
            }
            TooltipCenter.shared.hideImmediately(for: surface)
            NotificationCenter.default.post(
                name: .cueSeekerHoverSuppressed,
                object: nil,
                userInfo: ["clearsFrozenHover": true, "surface": surface]
            )
        } else {
            guard activeDiscreteTransitionSurfaces.remove(surface) != nil else { return }
            TooltipCenter.shared.hideImmediately(for: surface)
            recalculateHoverAfterInterfaceChange(for: surface)
        }
    }

    func clearTransitionHoverSuppression(for surface: TooltipSurface) {
        activeDiscreteTransitionSurfaces.remove(surface)
    }

    @discardableResult
    func capturePointerMoveCheckpoint(for surface: TooltipSurface? = nil) -> UInt64 {
        let location = NSEvent.mouseLocation
        for target in targetSurfaces(for: surface) {
            wakeOriginScreenLocations[target] = location
        }
        return pointerMoveGeneration
    }

    private func invalidateWindowHoverGeometry(in window: NSWindow? = nil, for surface: TooltipSurface? = nil) {
        if let cueWindow = window as? CueSeekerWindow { cueWindow.invalidateHoverGeometry(); return }
        for case let cueWindow as CueSeekerWindow in NSApp?.windows ?? [] where surface == nil || cueWindow.tooltipSurface == surface {
            cueWindow.invalidateHoverGeometry()
        }
    }

    private func resetScrollDebounceState() {
        debounceTask?.cancel(); debounceTask = nil; scrollDebounceDeadlineNs = 0
        didHideTooltipForScrollSurfaces.removeAll(keepingCapacity: true); didHideTooltipForAllSurfaces = false
    }

    func noteScrolled(for surface: TooltipSurface? = nil) {
        invalidateWindowHoverGeometry(for: surface)
        if !isScrolling {
            isScrolling = true
            scrollWakeOriginScreenLocation = NSEvent.mouseLocation
            didHideTooltipForScrollSurfaces.removeAll(keepingCapacity: true); didHideTooltipForAllSurfaces = false
        }
        if let surface {
            if !didHideTooltipForAllSurfaces && didHideTooltipForScrollSurfaces.insert(surface).inserted {
                TooltipCenter.shared.hideImmediately(for: surface, reason: .scroll)
            }
        } else if !didHideTooltipForAllSurfaces {
            didHideTooltipForAllSurfaces = true
            TooltipCenter.shared.hideImmediately(for: nil, reason: .scroll)
        }
        scrollDebounceDeadlineNs = DispatchTime.now().uptimeNanoseconds &+ Self.debounceNanoseconds
        guard debounceTask == nil else { return }
        debounceTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled {
                let now = DispatchTime.now().uptimeNanoseconds
                if now >= self.scrollDebounceDeadlineNs { self.debounceTask = nil; self.settleScroll(); return }
                try? await Task.sleep(nanoseconds: self.scrollDebounceDeadlineNs - now)
            }
        }
    }

    func suppressHoverUntilMouseMoves(for surface: TooltipSurface) {
        wakeOriginScreenLocations[surface] = NSEvent.mouseLocation
        if suppressedSurfaces.insert(surface).inserted {
            PointerHoverSession.evaluateExposedWindows(for: surface)
        }
        if surface == .main {
            CardHighlightModel.syncAllForPointerStateChange()
        }
        AppPointerShape.noteKeyboardOrControllerSuppressedHover(for: surface)
        TooltipCenter.shared.hideImmediately(for: surface)
        NotificationCenter.default.post(
            name: .cueSeekerHoverSuppressed,
            object: nil,
            userInfo: ["surface": surface]
        )
    }

    func clearSuppressionForOverlayClose(
        for surface: TooltipSurface? = nil,
        recalculate: Bool = true
    ) {
        let targets = targetSurfaces(for: surface)
        for target in targets {
            wakeOriginScreenLocations.removeValue(forKey: target)
            suppressedSurfaces.remove(target)
        }
        let didUnsuppressMenus = MenuHighlightModel.clearInitialHoverCheckpoints(for: surface)
        if recalculate,
           !isScrolling,
           !AppCursorVisibility.isCursorHidden,
           targets.contains(where: { !activeDiscreteTransitionSurfaces.contains($0) })
        {
            recalculateHoverState(
                for: surface,
                postNotification: true,
                recheckCards: targets.contains(.main),
                recheckMenus: didUnsuppressMenus
            )
        }
    }

    func refreshHoverAfterInterfaceChange(
        for surface: TooltipSurface,
        in explicitWindow: NSWindow? = nil
    ) {
        let hasOpenMenu = matchingWindows(for: surface, in: explicitWindow)
            .contains { $0.interfaceLayers?.hasUncoveredOpenMenu == true }
        if !hasOpenMenu {
            clearSuppressionForOverlayClose(for: surface, recalculate: false)
        }
        TooltipCenter.shared.hideImmediately(for: surface)
        if !hasOpenMenu {
            recalculateHoverAfterInterfaceChange(for: surface, in: explicitWindow)
        }
    }

    func recalculateHoverAfterInterfaceChange(
        for surface: TooltipSurface,
        in explicitWindow: NSWindow? = nil
    ) {
        guard !isHoverBlocked(for: surface) else { return }
        let matched = matchingWindows(for: surface, in: explicitWindow)
        guard !matched.isEmpty else {
            if explicitWindow == nil && surface == .main {
                CardHighlightModel.syncAllForPointerStateChange()
            }
            return
        }
        for cueWindow in matched where canRunWindowHoverSync(for: cueWindow, allowsActivePress: true) {
            recalculateHoverState(
                in: cueWindow,
                for: surface,
                postNotification: true,
                recheckCards: surface == .main
            )
            scheduleWindowHoverSyncIfNeeded(
                for: cueWindow,
                postNotification: true,
                allowsActivePress: true
            )
        }
    }

    private func canRunWindowHoverSync(for window: NSWindow, allowsActivePress: Bool) -> Bool {
        !window.isWindowChromeDragging
            && (window as? CueSeekerWindow)?.isSizeTransitionFrozen() != true
            && !isHoverBlocked(in: window)
            && (window as? CueSeekerWindow)?.interfaceLayers?.hasUncoveredOpenMenu != true
            && (allowsActivePress || !PointerHoverSession.hasActivePress(in: window))
    }

    func scheduleWindowHoverSyncIfNeeded(
        for window: NSWindow,
        postNotification: Bool = false,
        allowsActivePress: Bool = false
    ) {
        let key = ObjectIdentifier(window)
        if var pending = pendingWindowHoverSyncs[key] {
            pending.postNotification = pending.postNotification || postNotification
            pending.allowsActivePress = pending.allowsActivePress || allowsActivePress
            pendingWindowHoverSyncs[key] = pending
            return
        }
        guard canRunWindowHoverSync(for: window, allowsActivePress: allowsActivePress) else { return }
        pendingWindowHoverSyncs[key] = (postNotification, allowsActivePress)
        Task { @MainActor [weak self, weak window] in
            guard let self, let pending = self.pendingWindowHoverSyncs.removeValue(forKey: key) else { return }
            guard let window, self.canRunWindowHoverSync(for: window, allowsActivePress: pending.allowsActivePress) else { return }
            let surface = (window as? CueSeekerWindow)?.tooltipSurface ?? .main
            self.recalculateHoverState(
                in: window,
                for: surface,
                postNotification: pending.postNotification,
                recheckCards: surface == .main
            )
        }
    }

    private func matchingWindows(
        for surface: TooltipSurface,
        in explicitWindow: NSWindow? = nil
    ) -> [CueSeekerWindow] {
        if let explicitWindow {
            return (explicitWindow as? CueSeekerWindow).map { [$0] } ?? []
        }
        return (NSApp?.windows ?? []).compactMap { $0 as? CueSeekerWindow }.filter {
            $0.tooltipSurface == surface
        }
    }

    @discardableResult
    func notePointerMoved(
        atScreenLocation screenLocation: CGPoint? = nil,
        for surface: TooltipSurface? = nil,
        deferWindowEvaluation: Bool = false
    ) -> Bool {
        let isUnsuppressedResult: () -> Bool = {
            surface.map { !self.suppressedSurfaces.contains($0) } ?? self.suppressedSurfaces.isEmpty
        }
        if let screenLocation,
           wakeOriginScreenLocations.values.contains(where: {
               !PointerDisplacementGate.hasMovedAtLeastWakeThreshold(from: $0, to: screenLocation)
           })
        {
            return isUnsuppressedResult()
        }
        if let screenLocation,
           isScrolling,
           let scrollOrigin = scrollWakeOriginScreenLocation,
           !PointerDisplacementGate.hasMovedAtLeastWakeThreshold(from: scrollOrigin, to: screenLocation)
        {
            return isUnsuppressedResult()
        }
        wakeOriginScreenLocations.removeAll()
        scrollWakeOriginScreenLocation = nil
        pointerMoveGeneration &+= 1

        let previouslySuppressed = suppressedSurfaces
        let wasSuppressed = !previouslySuppressed.isEmpty
        let wasScrolling = isScrolling
        resetScrollDebounceState()
        isScrolling = false
        suppressedSurfaces.removeAll()

        let didWakeMenu = MenuHighlightModel.syncAllForPointerMove(
            previouslySuppressedSurfaces: previouslySuppressed
        )
        if !deferWindowEvaluation {
            if wasSuppressed || wasScrolling {
                recalculateHoverState(postNotification: true, recheckCards: true, recheckMenus: false)
            } else if didWakeMenu, NSApp?.isActive == true {
                AppPointerShape.reevaluate()
            }
        } else if wasSuppressed || wasScrolling {
            CardHighlightModel.syncAllForPointerStateChange()
            NotificationCenter.default.post(name: .cueSeekerScrollDebounceSettled, object: nil)
        }
        return true
    }

    private func recalculateHoverState(
        in window: NSWindow? = nil,
        for surface: TooltipSurface? = nil,
        postNotification: Bool,
        recheckCards: Bool,
        recheckMenus: Bool = false
    ) {
        let resolvedSurface = surface ?? (window as? CueSeekerWindow)?.tooltipSurface
        invalidateWindowHoverGeometry(in: window, for: resolvedSurface)
        if let window {
            PointerHoverSession.evaluateWindow(window)
        } else {
            PointerHoverSession.evaluateExposedWindows(for: resolvedSurface)
        }
        if recheckCards { CardHighlightModel.syncAllForPointerStateChange() }
        if recheckMenus { MenuHighlightModel.syncAllForPointerStateChange(for: resolvedSurface) }
        if postNotification {
            if let window {
                NotificationCenter.default.post(name: .cueSeekerScrollDebounceSettled, object: window)
            } else if let resolvedSurface {
                for cueWindow in matchingWindows(for: resolvedSurface) {
                    NotificationCenter.default.post(name: .cueSeekerScrollDebounceSettled, object: cueWindow)
                }
            } else {
                NotificationCenter.default.post(name: .cueSeekerScrollDebounceSettled, object: nil)
            }
        }
        if NSApp?.isActive == true { AppPointerShape.reevaluate(in: window, for: resolvedSurface) }
    }

    func settleScroll(recalculate: Bool = true) {
        resetScrollDebounceState()
        scrollWakeOriginScreenLocation = nil
        if isScrolling { isScrolling = false; invalidateWindowHoverGeometry() }
        guard recalculate else { return }
        let unsuppressedSurfaces = TooltipSurface.allCases.filter { !isSuppressed(for: $0) }
        guard !unsuppressedSurfaces.isEmpty else { return }
        if unsuppressedSurfaces.count == TooltipSurface.allCases.count {
            recalculateHoverState(postNotification: true, recheckCards: true, recheckMenus: true)
            TooltipCenter.shared.noteScrollDebounceSettled()
        } else {
            for surface in unsuppressedSurfaces {
                recalculateHoverState(
                    for: surface,
                    postNotification: true,
                    recheckCards: surface == .main,
                    recheckMenus: true
                )
                TooltipCenter.shared.noteScrollDebounceSettled(for: surface)
            }
        }
    }

    func noteCursorHiddenChanged(_ isHidden: Bool) {
        if isHidden { TooltipCenter.shared.hideImmediately() }
        PointerHoverSession.evaluateExposedWindows(includeFrozen: isHidden)
        CardHighlightModel.syncAllForPointerStateChange()
        MenuHighlightModel.syncAllForPointerStateChange()
        if isHidden { AppPointerShape.reset() } else { AppPointerShape.reevaluate() }
    }

    func syncAfterMouseButtonReleased(
        atScreenLocation screenLocation: CGPoint,
        in window: NSWindow? = nil,
        recheckCards: Bool = false
    ) {
        guard !AppCursorVisibility.isCursorHidden else { return }
        let surface = (window as? CueSeekerWindow)?.tooltipSurface
        let origin = if let surface {
            wakeOriginScreenLocations[surface]
        } else {
            wakeOriginScreenLocations.values.first
        }
        let didMovePastThreshold = origin.map {
            PointerDisplacementGate.hasMovedAtLeastWakeThreshold(from: $0, to: screenLocation)
        } ?? false
        if isHoverSuppressed(in: window) {
            guard !isScrolling,
                  surface.map({ !activeDiscreteTransitionSurfaces.contains($0) }) ?? activeDiscreteTransitionSurfaces.isEmpty,
                  didMovePastThreshold
            else { return }
            _ = notePointerMoved(atScreenLocation: screenLocation, for: surface)
            TooltipCenter.shared.notePointerMoved(for: surface)
            return
        }
        if didMovePastThreshold {
            _ = notePointerMoved(atScreenLocation: screenLocation, for: surface, deferWindowEvaluation: true)
        }
        recalculateHoverState(in: window, for: surface, postNotification: true, recheckCards: recheckCards)
        TooltipCenter.shared.notePointerMoved(for: surface)
    }
}

/// Hover for a visual effect, reported only while the surface's layer owns
/// input, the cursor is visible, and scroll debounce is not active.
extension View {
    func onPointerHover(
        showsHand: Bool = false,
        ignoresLayerFreeze: Bool = false,
        _ action: @escaping (Bool) -> Void
    ) -> some View {
        onPointerHoverSession(showsHand: showsHand, ignoresLayerFreeze: ignoresLayerFreeze) { _, isHovered in
            action(isHovered)
        }
    }

    func onPointerHoverSession(
        showsHand: Bool = false,
        ignoresLayerFreeze: Bool = false,
        isTooltip: Bool = false,
        _ action: @escaping (PointerHoverSession, Bool) -> Void
    ) -> some View {
        modifier(PointerHoverModifier(
            showsHand: showsHand,
            ignoresLayerFreeze: ignoresLayerFreeze,
            isTooltip: isTooltip,
            onSessionHover: action
        ))
    }

    func onPointerHoverLocation(_ action: @escaping (CGPoint?) -> Void) -> some View {
        modifier(PointerHoverModifier(tracksLocation: true, onLocation: action))
    }
}

enum PointerHoverValue: Equatable {
    case outside
    case hovered
    case located(CGPoint)

    var isHovered: Bool {
        self != .outside
    }

    var location: CGPoint? {
        if case .located(let point) = self {
            return point
        }
        return nil
    }
}

/// Unified hover delivery gate for both boolean (`onPointerHover`) and
/// continuous-coordinate (`onPointerHoverLocation`) surfaces.
struct PointerHoverGate: Equatable {
    private var reportedValue: PointerHoverValue = .outside
    private(set) var deliveredValue: PointerHoverValue = .outside

    var deliveredIsHovered: Bool {
        deliveredValue.isHovered
    }

    var hasActiveHover: Bool {
        reportedValue != .outside || deliveredValue != .outside
    }

    /// Records what the pointer did and returns what the surface should be
    /// told, or nil when it should be told nothing.
    mutating func report(
        _ value: PointerHoverValue,
        isFrozen: Bool,
        isScrolling: Bool = false,
        isCursorHidden: Bool = false,
        isSuppressedByKeyboard: Bool = false
    ) -> PointerHoverValue? {
        reportedValue = value
        return delivery(
            isFrozen: isFrozen,
            isScrolling: isScrolling,
            isCursorHidden: isCursorHidden,
            isSuppressedByKeyboard: isSuppressedByKeyboard
        )
    }

    /// Returns what the surface should be told now that the freeze, scroll,
    /// cursor visibility, or keyboard suppression state changed.
    mutating func freezeChanged(
        isFrozen: Bool,
        isScrolling: Bool = false,
        isCursorHidden: Bool = false,
        isSuppressedByKeyboard: Bool = false
    ) -> PointerHoverValue? {
        delivery(
            isFrozen: isFrozen,
            isScrolling: isScrolling,
            isCursorHidden: isCursorHidden,
            isSuppressedByKeyboard: isSuppressedByKeyboard
        )
    }

    private mutating func delivery(
        isFrozen: Bool,
        isScrolling: Bool,
        isCursorHidden: Bool,
        isSuppressedByKeyboard: Bool
    ) -> PointerHoverValue? {
        if isCursorHidden {
            guard deliveredValue != .outside else {
                return nil
            }
            deliveredValue = .outside
            return .outside
        }
        if isSuppressedByKeyboard {
            guard !isFrozen, deliveredValue != .outside else {
                return nil
            }
            deliveredValue = .outside
            return .outside
        }
        guard !isFrozen, !isScrolling else {
            return nil
        }
        guard deliveredValue != reportedValue else {
            return nil
        }
        deliveredValue = reportedValue
        return reportedValue
    }
}

/// Pure press-drag hover policy for one window while at least one mouse button is held down.
struct PointerHoverPressState: Equatable {
    /// Menu-modal left-press ownership started through the window's single input entry.
    enum MenuDragKind: Equatable {
        case menuItem
        case menuScrollbar
        case anchorControl
        case descriptionPopover
        case colorPicker
    }

    var pressedButtonsMask: Int
    var blocksAllHover: Bool
    var originSessionIDs: Set<ObjectIdentifier>
    var allowsLiveHoverDuringTextDrag = false
    var suppressesCardHandShape = false
    var hasEditableTextPress = false
    var menuDragKind: MenuDragKind? = nil
    var consumedByDismiss = false
    var isScrollbarDrag = false

    var isMenuDrag: Bool {
        menuDragKind == .menuItem
    }

    var isContinuousTextDragLiveHoverActive: Bool {
        allowsLiveHoverDuringTextDrag && !blocksAllHover
    }

    var blocksExternalSurfaceHover: Bool {
        pressedButtonsMask != 0
            && (!consumedByDismiss || blocksAllHover)
            && !isContinuousTextDragLiveHoverActive
    }

    var keepsMenuArrowPointer: Bool {
        blocksAllHover
            || menuDragKind == .menuItem
            || menuDragKind == .menuScrollbar
            || menuDragKind == .anchorControl
    }

    func allowsHover(
        for sessionID: ObjectIdentifier,
        isTooltip: Bool,
        isFrozen: Bool,
        ignoresLayerFreeze: Bool = false
    ) -> Bool {
        if isFrozen { return true }
        if isTooltip || menuDragKind == .menuScrollbar {
            return false
        }
        if isContinuousTextDragLiveHoverActive {
            return true
        }
        if !blocksAllHover && menuDragKind == .menuItem && ignoresLayerFreeze {
            return true
        }
        return originSessionIDs.contains(sessionID)
    }

    mutating func blockAllHover() {
        blocksAllHover = true
        originSessionIDs.removeAll()
        allowsLiveHoverDuringTextDrag = false
        suppressesCardHandShape = false
        hasEditableTextPress = false
        menuDragKind = nil
    }

    mutating func updatePressedButtonsMask(_ mask: Int) {
        pressedButtonsMask = mask
        if (mask & ~1) != 0 {
            blockAllHover()
        }
    }

    mutating func handleSessionHoverEvaluation(sessionID: ObjectIdentifier, isInside: Bool) {
        if blocksAllHover, !isInside {
            originSessionIDs.remove(sessionID)
        }
    }
}

@MainActor
final class PointerHoverSession: ObservableObject {
    private struct WeakBox {
        weak var value: PointerHoverSession?
    }

    private struct WindowPressContext {
        weak var window: NSWindow?
        var state: PointerHoverPressState
        let pressOriginWindowPoint: CGPoint
        weak var pointerShapeTargetView: NSView?
    }

    private static let topmostWindowThrottleInterval: TimeInterval = 0.05
    private static var registeredSessions: [ObjectIdentifier: WeakBox] = [:]
    private static var activeHoverSessions: [ObjectIdentifier: WeakBox] = [:]
    private static var windowPressContexts: [ObjectIdentifier: WindowPressContext] = [:]
    private static var cachedTopmostWindowNumber: Int?
    private static var cachedTopmostWindowTimestamp: TimeInterval = 0

    private static func forEachLiveSession(_ body: (PointerHoverSession) -> Void) {
        var hasDead = false
        for box in registeredSessions.values { if let s = box.value { body(s) } else { hasDead = true } }
        if hasDead { registeredSessions = registeredSessions.filter { $0.value.value != nil } }
    }

    private static func activeUnfrozenHoverSessions(in window: NSWindow) -> [PointerHoverSession] {
        activeHoverSessions.values.compactMap { box in
            guard let s = box.value, s.probeView?.window === window, !s.isFrozen, s.hasActiveHover else { return nil }
            return s
        }
    }

    static func beginScrollbarDrag(in window: NSWindow) {
        let key = ObjectIdentifier(window)
        if var context = windowPressContexts[key] {
            let preservedMenuScrollbar = context.state.menuDragKind == .menuScrollbar ? PointerHoverPressState.MenuDragKind.menuScrollbar : nil
            context.state.blockAllHover(); context.state.menuDragKind = preservedMenuScrollbar; context.state.isScrollbarDrag = true
            context.pointerShapeTargetView = nil; windowPressContexts[key] = context
        } else {
            let state = PointerHoverPressState(pressedButtonsMask: max(1, Int(NSEvent.pressedMouseButtons)), blocksAllHover: true, originSessionIDs: [], isScrollbarDrag: true)
            windowPressContexts[key] = WindowPressContext(window: window, state: state, pressOriginWindowPoint: window.mouseLocationOutsideOfEventStream, pointerShapeTargetView: nil)
        }
        let toClear = activeUnfrozenHoverSessions(in: window)
        for session in toClear { session.applyGate(.outside, isScrolling: false, isCursorHidden: false, isSuppressedByKeyboard: false) }
        if !toClear.isEmpty { CardHighlightModel.syncAllForPointerStateChange() }
        AppPointerShape.reset(in: window)
    }

    static func endScrollbarDragFlagIfNeeded(in window: NSWindow?) { if let window { windowPressContexts[ObjectIdentifier(window)]?.state.isScrollbarDrag = false } }
    static func hasActiveScrollbarDrag(in window: NSWindow) -> Bool { windowPressContexts[ObjectIdentifier(window)]?.state.isScrollbarDrag == true }
    static func updateScrollbarDragMaskIfNeeded(in window: NSWindow, buttonMask: Int) { windowPressContexts[ObjectIdentifier(window)]?.state.pressedButtonsMask = buttonMask != 0 ? buttonMask : 1 }
    static func suppressCardHandShapeDuringPress(in window: NSWindow?) { if let window { windowPressContexts[ObjectIdentifier(window)]?.state.suppressesCardHandShape = true } }

    static func hasActivePress(in window: NSWindow? = nil) -> Bool {
        window.map { windowPressContexts[ObjectIdentifier($0)] != nil } ?? !windowPressContexts.isEmpty
    }

    static func hasActivePrimaryButtonPress(in window: NSWindow? = nil) -> Bool {
        window.map { ((pressState(in: $0)?.pressedButtonsMask ?? 0) & 1) != 0 }
            ?? windowPressContexts.values.contains { ($0.state.pressedButtonsMask & 1) != 0 }
    }

    static func hasActiveExternalPress(in window: NSWindow) -> Bool {
        pressState(in: window)?.blocksExternalSurfaceHover == true
    }

    static func noteButtonReleasedPreDispatch(releasingMask: Int, in window: NSWindow) {
        guard releasingMask != 0 else { return }
        windowPressContexts[ObjectIdentifier(window)]?.state.pressedButtonsMask &= ~releasingMask
    }

    static func pressState(in window: NSWindow) -> PointerHoverPressState? {
        windowPressContexts[ObjectIdentifier(window)]?.state
    }

    static func pressedPointerShapeTarget(in window: NSWindow) -> NSView? {
        windowPressContexts[ObjectIdentifier(window)]?.pointerShapeTargetView
    }

    static func hasActiveHandSession(in window: NSWindow, duringPress: Bool = false) -> Bool {
        guard !activeHoverSessions.isEmpty else { return false }
        let originIDs: Set<ObjectIdentifier>?
        if duringPress {
            guard let state = windowPressContexts[ObjectIdentifier(window)]?.state, !state.blocksAllHover else {
                return false
            }
            originIDs = state.originSessionIDs
        } else {
            originIDs = nil
        }
        for box in activeHoverSessions.values {
            guard let session = box.value,
                  session.showsHand,
                  !session.isFrozen,
                  session.probeView?.window === window,
                  session.gate.deliveredIsHovered,
                  originIDs?.contains(ObjectIdentifier(session)) ?? true
            else { continue }
            return true
        }
        return false
    }

    static func hasActiveNonMenuDragPress(in window: NSWindow? = nil) -> Bool {
        if let window {
            guard let state = pressState(in: window) else { return false }
            return !state.isMenuDrag || state.blocksAllHover
        }
        return windowPressContexts.values.contains {
            !$0.state.isMenuDrag || $0.state.blocksAllHover
        }
    }

    static func beginPress(
        in window: NSWindow,
        atWindowPoint windowPoint: CGPoint,
        buttonMask: Int,
        menuDragKind: PointerHoverPressState.MenuDragKind? = nil,
        consumedByDismiss: Bool = false
    ) {
        let key = ObjectIdentifier(window)
        let resolvedMask = buttonMask != 0 ? buttonMask : 1
        if windowPressContexts[key] != nil {
            if updateExistingPressMask(key: key, resolvedMask: resolvedMask) {
                syncSessionsDuringPress(in: window, atWindowPoint: windowPoint, clearsAllNonFrozen: true)
            }
            return
        }
        let blocksAllHover = (resolvedMask & ~1) != 0
        let isIndependentSecondaryPress = blocksAllHover && (resolvedMask & 1) == 0
        let effectiveMenuDragKind: PointerHoverPressState.MenuDragKind? =
            (!blocksAllHover && !consumedByDismiss) ? menuDragKind : nil
        var originIDs: Set<ObjectIdentifier> = []
        var nonLocationCount = 0
        if (!blocksAllHover && effectiveMenuDragKind != .menuScrollbar) || isIndependentSecondaryPress {
            forEachLiveSession { session in
                if let cachedWid = session.cachedGeometryWindowID, cachedWid != key { return }
                guard session.probeView?.window === window,
                      !session.isFrozen,
                      !session.isTooltip,
                      !isIndependentSecondaryPress || session.gate.deliveredIsHovered,
                      let rect = session.currentVisibleWindowRect(),
                      rect.contains(windowPoint),
                      session.hasVisibleOpacity,
                      !session.isWindowPointOccluded(windowPoint)
                else { return }
                originIDs.insert(ObjectIdentifier(session))
                if !blocksAllHover, !session.tracksLocation { nonLocationCount += 1 }
            }
        }
        let targetView: NSView? = switch effectiveMenuDragKind {
        case .menuItem, .menuScrollbar, .anchorControl:
            nil
        case .colorPicker, .descriptionPopover:
            AppPointerShape.pointerShapeTarget(in: window, atWindowPoint: windowPoint, modalMenuOnly: true)
        case nil:
            blocksAllHover ? nil : AppPointerShape.pointerShapeTarget(in: window, atWindowPoint: windowPoint)
        }
        let state = PointerHoverPressState(
            pressedButtonsMask: resolvedMask,
            blocksAllHover: blocksAllHover,
            originSessionIDs: originIDs,
            suppressesCardHandShape: !blocksAllHover && effectiveMenuDragKind == nil && nonLocationCount > 1 && targetView == nil,
            hasEditableTextPress: !consumedByDismiss && AppPointerShape.isEditableTextTarget(targetView),
            menuDragKind: effectiveMenuDragKind,
            consumedByDismiss: consumedByDismiss
        )
        windowPressContexts[key] = WindowPressContext(
            window: window,
            state: state,
            pressOriginWindowPoint: windowPoint,
            pointerShapeTargetView: targetView
        )
        syncSessionsDuringPress(
            in: window,
            atWindowPoint: windowPoint,
            clearsAllNonFrozen: blocksAllHover && !isIndependentSecondaryPress
        )
    }

    static func handleWindowMouseDragged(in window: NSWindow, at windowPoint: CGPoint, buttonMask: Int) {
        let key = ObjectIdentifier(window)
        let resolvedMask = buttonMask != 0 ? buttonMask : 1
        if var context = windowPressContexts[key] {
            var didEscalate = updateExistingPressMask(key: key, resolvedMask: resolvedMask)
            if !didEscalate {
                context = windowPressContexts[key] ?? context
                if context.state.consumedByDismiss,
                   !context.state.blocksAllHover,
                   PointerDisplacementGate.hasMovedAtLeastWakeThreshold(
                       from: context.pressOriginWindowPoint,
                       to: windowPoint
                   )
                {
                    context.state.blockAllHover()
                    context.pointerShapeTargetView = nil
                    windowPressContexts[key] = context
                    didEscalate = true
                }
            }
            syncSessionsDuringPress(in: window, atWindowPoint: windowPoint, clearsAllNonFrozen: didEscalate)
            if didEscalate {
                CardHighlightModel.syncAllForPointerStateChange()
                NotificationCenter.default.post(name: .cueSeekerScrollDebounceSettled, object: window)
            }
            return
        }
        let fallbackState = PointerHoverPressState(
            pressedButtonsMask: resolvedMask,
            blocksAllHover: (resolvedMask & ~1) != 0,
            originSessionIDs: []
        )
        windowPressContexts[key] = WindowPressContext(
            window: window,
            state: fallbackState,
            pressOriginWindowPoint: windowPoint,
            pointerShapeTargetView: nil
        )
        syncSessionsDuringPress(in: window, atWindowPoint: windowPoint, clearsAllNonFrozen: true)
    }

    @discardableResult
    private static func updateExistingPressMask(key: ObjectIdentifier, resolvedMask: Int) -> Bool {
        guard var context = windowPressContexts[key], context.state.pressedButtonsMask != resolvedMask else {
            return false
        }
        let wasBlocked = context.state.blocksAllHover
        let hadOrigins = !context.state.originSessionIDs.isEmpty
        context.state.updatePressedButtonsMask(resolvedMask)
        if context.state.blocksAllHover { context.pointerShapeTargetView = nil }
        windowPressContexts[key] = context
        return (!wasBlocked && context.state.blocksAllHover)
            || (hadOrigins && context.state.originSessionIDs.isEmpty)
    }

    static func clearMenuDragIfNeeded(in window: NSWindow?) {
        guard let window else { return }
        let key = ObjectIdentifier(window)
        guard var context = windowPressContexts[key], context.state.menuDragKind != nil else { return }
        context.state.blockAllHover()
        context.pointerShapeTargetView = nil
        windowPressContexts[key] = context
    }

    static func markTextSelectionActivated(
        in window: NSWindow?,
        allowsLiveHover: Bool = true,
        atWindowPoint explicitWindowPoint: CGPoint? = nil
    ) {
        guard let window else { return }
        let key = ObjectIdentifier(window)
        guard var context = windowPressContexts[key] else { return }
        let windowPoint = explicitWindowPoint ?? window.mouseLocationOutsideOfEventStream
        if allowsLiveHover && !context.state.blocksAllHover {
            guard !context.state.allowsLiveHoverDuringTextDrag else { return }
            context.state.allowsLiveHoverDuringTextDrag = true
            windowPressContexts[key] = context
            syncLiveHoverDuringTextDrag(in: window, atWindowPoint: windowPoint)
        } else {
            syncSessionsDuringPress(in: window, atWindowPoint: windowPoint)
            SubtitleTableView.Coordinator.clearHoverIfNeededForExit(in: window)
        }
    }

    static func syncLiveHoverDuringTextDrag(in window: NSWindow, atWindowPoint windowPoint: CGPoint) {
        guard pressState(in: window)?.isContinuousTextDragLiveHoverActive == true else { return }
        evaluateWindow(window, atWindowPoint: windowPoint)
        CardHighlightModel.syncAllForPointerStateChange()
        SubtitleTableView.Coordinator.evaluatePointerMoved(in: window, atWindowPoint: windowPoint)
    }

    static func endPressIfNeeded(in window: NSWindow? = nil, clearsHover: Bool) {
        if let window {
            guard windowPressContexts.removeValue(forKey: ObjectIdentifier(window)) != nil else { return }
            finishPress(in: window, clearsHover: clearsHover)
            return
        }
        guard !windowPressContexts.isEmpty else { return }
        let entries = Array(windowPressContexts.values)
        windowPressContexts.removeAll()
        for entry in entries {
            if let activeWindow = entry.window {
                finishPress(in: activeWindow, clearsHover: clearsHover)
            } else {
                NotificationCenter.default.post(name: .cueSeekerMousePressEnded, object: nil, userInfo: ["clearsHover": clearsHover])
            }
        }
    }

    private static func finishPress(in window: NSWindow, clearsHover: Bool) {
        NotificationCenter.default.post(name: .cueSeekerMousePressEnded, object: window, userInfo: ["clearsHover": clearsHover])
        guard clearsHover else { return }
        for session in activeUnfrozenHoverSessions(in: window) { session.clearHoverForInterfaceSwitch() }
        CardHighlightModel.syncAllForPointerStateChange()
        PlaybackSubtitleFocusReelDocumentView.clearActiveTextDrag(in: window)
        AppPointerShape.reset(in: window)
    }

    private static func syncSessionsDuringPress(
        in window: NSWindow,
        atWindowPoint windowPoint: CGPoint?,
        clearsAllNonFrozen: Bool = false
    ) {
        let state = windowPressContexts[ObjectIdentifier(window)]?.state
        if !clearsAllNonFrozen, state?.isContinuousTextDragLiveHoverActive == true {
            evaluateWindow(window, atWindowPoint: windowPoint)
            return
        }
        let originIDs = state?.originSessionIDs ?? []
        let isMenuDrag = state?.isMenuDrag == true && state?.blocksAllHover != true
        var targets: [PointerHoverSession] = []
        let windowID = ObjectIdentifier(window)
        forEachLiveSession { session in
            if let cachedWid = session.cachedGeometryWindowID, cachedWid != windowID { return }
            guard !session.isFrozen, !session.isTooltip, session.probeView?.window === window else { return }
            if originIDs.contains(ObjectIdentifier(session))
                || session.hasActiveHover
                || clearsAllNonFrozen
                || (isMenuDrag && session.ignoresLayerFreeze)
            {
                targets.append(session)
            }
        }
        for session in targets {
            session.evaluate(atWindowPoint: windowPoint)
        }
    }

    static func topmostWindowNumber() -> Int {
        AppPointerShape.installRestoreIfNeeded()
        let screenPoint = NSEvent.mouseLocation
        let appWindows = NSApp?.windows ?? []
        let containsCueWindow = appWindows.contains {
            ($0 is CueSeekerWindow) && $0.isVisible && !$0.isMiniaturized && $0.windowNumber > 0 && $0.frame.contains(screenPoint)
        }
        guard containsCueWindow else { return 0 }
        if NSApp?.isActive == true, let key = NSApp?.keyWindow as? CueSeekerWindow,
           key.isVisible, !key.isMiniaturized, key.windowNumber > 0, key.attachedSheet == nil,
           key.isMouseInsideTrackingArea, key.frame.contains(screenPoint)
        {
            let blocks: (NSWindow) -> Bool = { $0.isVisible && !$0.isMiniaturized && !$0.ignoresMouseEvents && $0.frame.contains(screenPoint) }
            let overlapped = appWindows.contains { $0 !== key && blocks($0) } || (key.childWindows?.contains(where: blocks) == true)
            if !overlapped { return key.windowNumber }
        }
        let now = ProcessInfo.processInfo.systemUptime
        if let cached = cachedTopmostWindowNumber, now - cachedTopmostWindowTimestamp < topmostWindowThrottleInterval { return cached }
        let resolved = NSWindow.windowNumber(at: screenPoint, belowWindowWithWindowNumber: 0)
        cachedTopmostWindowNumber = resolved; cachedTopmostWindowTimestamp = now
        return resolved
    }

    static func invalidateTopmostWindowCache() { cachedTopmostWindowNumber = nil; cachedTopmostWindowTimestamp = 0 }

    static func isTopmostWindowOwner(_ window: NSWindow, topWindowNumber: Int? = nil) -> Bool {
        guard window.windowNumber > 0 else { return false }
        let top = topWindowNumber ?? topmostWindowNumber()
        return window.isVisible && !window.isMiniaturized && window.windowNumber == top
    }

    /// Single-point Leave-then-Enter evaluation across registered windows
    /// (optionally filtered to `surface`) according to topmost WindowServer ownership.
    static func evaluateExposedWindows(
        for surface: TooltipSurface? = nil,
        includeFrozen: Bool = false
    ) {
        let serverTopWindowNumber = topmostWindowNumber()
        var windowsByID: [ObjectIdentifier: NSWindow] = [:]
        var detachedSessions: [PointerHoverSession] = []
        let isCursorHidden = AppCursorVisibility.isCursorHidden
        forEachLiveSession { session in
            if let window = session.probeView?.window {
                if let surface, (window as? CueSeekerWindow)?.tooltipSurface != surface {
                    return
                }
                windowsByID[ObjectIdentifier(window)] = window
            } else if (session.hasActiveHover || includeFrozen) && (includeFrozen || !session.isFrozen) {
                if let surface, session.resolvedSurface != surface { return }
                detachedSessions.append(session)
            }
        }
        for session in detachedSessions {
            session.applyGate(
                .outside,
                isScrolling: false,
                isCursorHidden: isCursorHidden,
                isSuppressedByKeyboard: PointerHoverScrollState.shared.isSuppressed(for: session.resolvedSurface)
            )
        }
        for window in windowsByID.values {
            let isExposedOwner = isTopmostWindowOwner(window, topWindowNumber: serverTopWindowNumber)
            evaluateWindow(
                window,
                atWindowPoint: isExposedOwner ? window.mouseLocationOutsideOfEventStream : nil,
                forceOutside: !isExposedOwner,
                includeFrozen: includeFrozen,
                serverTopWindowNumber: serverTopWindowNumber
            )
        }
    }

    /// Clears unfrozen hover sessions in `window` when `window` is no longer
    /// the topmost exposed owner under the pointer.
    static func evaluateWindowIfNeededForExit(_ window: NSWindow) {
        guard !activeHoverSessions.isEmpty,
              activeHoverSessions.values.contains(where: {
                  guard let session = $0.value else { return false }
                  return session.probeView?.window === window && !session.isFrozen && session.hasActiveHover
              })
        else { return }
        evaluateWindow(window, atWindowPoint: nil, forceOutside: true)
    }

    /// Two-phase single-point Leave-then-Enter evaluation for sessions in `window`.
    static func evaluateWindow(
        _ window: NSWindow,
        atWindowPoint explicitWindowPoint: CGPoint? = nil,
        forceOutside: Bool = false,
        includeFrozen: Bool = false,
        menuOnly: Bool = false,
        serverTopWindowNumber: Int? = nil
    ) {
        let scrollState = PointerHoverScrollState.shared
        guard !window.isWindowChromeDragging, forceOutside || !hasActiveScrollbarDrag(in: window) else { return }
        let isScrolling = scrollState.isScrolling
        let isCursorHidden = AppCursorVisibility.isCursorHidden
        let isSuppressedByKeyboard = scrollState.isSuppressed(in: window)
        let serverOwnsWindow = !forceOutside && (menuOnly || isTopmostWindowOwner(window, topWindowNumber: serverTopWindowNumber))
        let windowPoint = serverOwnsWindow ? (explicitWindowPoint ?? window.mouseLocationOutsideOfEventStream) : nil
        let effectiveForceOutside = !serverOwnsWindow || forceOutside
        let windowID = ObjectIdentifier(window), generation = (window as? CueSeekerWindow)?.hoverGeometryGeneration ?? .max
        let hasWindowPress = windowPressContexts[windowID] != nil
        let canFastPath = !effectiveForceOutside && !isScrolling && !isCursorHidden && !isSuppressedByKeyboard && generation != .max
        var leaveCandidates: [(session: PointerHoverSession, candidate: PointerHoverValue?, isScrolling: Bool)] = []
        var enterCandidates: [(session: PointerHoverSession, candidate: PointerHoverValue)] = []

        forEachLiveSession { session in
            guard !session.isDisappeared else { return }
            if menuOnly && (session.isFrozen || session.isTooltip || !session.ignoresLayerFreeze) { return }
            if let cachedWid = session.cachedGeometryWindowID {
                if cachedWid != windowID { return }
                if canFastPath, !session.isFrozen, let windowPoint, session.cachedGeometryGeneration == generation,
                   session.cachedVisibleWindowRect?.contains(windowPoint) != true, !session.hasActiveHover, !hasWindowPress
                { return }
            }
            guard session.probeView?.window === window else { return }
            if session.isFrozen {
                if includeFrozen && session.hasActiveHover { leaveCandidates.append((session, nil, isScrolling)) }
                return
            }
            if !effectiveForceOutside, isScrolling || isCursorHidden || isSuppressedByKeyboard {
                if session.hasActiveHover { leaveCandidates.append((session, nil, isScrolling)) }
                return
            }
            guard let candidate = session.singlePointCandidate(in: window, atWindowPoint: windowPoint, forceOutside: effectiveForceOutside, windowID: windowID, generation: generation, hasWindowPress: hasWindowPress) else { return }
            if candidate.isHovered { enterCandidates.append((session, candidate)) }
            else if session.hasActiveHover { leaveCandidates.append((session, candidate, effectiveForceOutside ? false : isScrolling)) }
        }

        // Phase 1 (Leave): clear all sessions that no longer contain the single point before firing any Enter.
        for (session, candidate, effectiveScrolling) in leaveCandidates {
            session.applyGate(
                candidate,
                isScrolling: effectiveScrolling,
                isCursorHidden: isCursorHidden,
                isSuppressedByKeyboard: isSuppressedByKeyboard
            )
        }

        // Phase 2 (Enter): notify surfaces containing the single pointer coordinate.
        for (session, candidate) in enterCandidates {
            let wasHovered = session.gate.deliveredIsHovered
            let previousRect = session.lastSyncedWindowRect
            session.applyGate(candidate, isScrolling: isScrolling, isCursorHidden: isCursorHidden, isSuppressedByKeyboard: isSuppressedByKeyboard)
            if session.gate.deliveredIsHovered {
                session.onHoverWindowPoint?(windowPoint)
            }
            if session.isTooltip,
               wasHovered,
               session.gate.deliveredIsHovered,
               previousRect != session.lastSyncedWindowRect || session.isBoundsSyncScheduled
            {
                session.onBoundsChanged?()
            }
        }
    }

    static func syncActiveHoverWindowRectsIfNeeded() {
        guard !PointerHoverScrollState.shared.isScrolling, !activeHoverSessions.isEmpty else { return }
        var hasDead = false
        for box in activeHoverSessions.values {
            guard let s = box.value, s.hasActiveHover else { hasDead = true; continue }
            guard !s.isFrozen, !s.isBoundsSyncScheduled, let w = s.probeView?.window, !w.isWindowChromeDragging else { continue }
            if let cueWindow = w as? CueSeekerWindow {
                guard !cueWindow.isSizeTransitionFrozen(), !hasActiveScrollbarDrag(in: cueWindow) else { continue }
                let wid = ObjectIdentifier(cueWindow), gen = cueWindow.hoverGeometryGeneration
                if s.cachedGeometryWindowID == wid, s.lastSyncedGeometryGeneration == gen { continue }
                let rect = s.currentVisibleWindowRect(in: cueWindow, windowID: wid, generation: gen)
                s.lastSyncedGeometryGeneration = gen
                if rect != s.lastSyncedWindowRect { s.lastSyncedWindowRect = rect; s.scheduleSyncIfNeeded() }
            } else if !hasActiveScrollbarDrag(in: w), s.currentVisibleWindowRect(useCache: false) != s.lastSyncedWindowRect {
                s.scheduleSyncIfNeeded()
            }
        }
        if hasDead { activeHoverSessions = activeHoverSessions.filter { $0.value.value?.hasActiveHover == true } }
    }

    static func syncFrozenStates(in registry: InterfaceLayerRegistry) {
        var affectedWindows: [ObjectIdentifier: NSWindow] = [:]
        var unfrozenTrackLocations: [ObjectIdentifier: PointerHoverValue] = [:]
        var hasDetachedHover = false
        forEachLiveSession { session in
            guard session.registry === registry || (!session.ignoresLayerFreeze && session.registry == nil) else {
                return
            }
            let wasFrozen = session.isFrozen
            let frozen = session.ignoresLayerFreeze
                ? registry.isCovered(session.layer)
                : registry.isFrozen(session.layer)
            session.hasInitializedFreeze = true
            session.isFrozen = frozen
            guard wasFrozen != frozen || (frozen && session.hasActiveHover) else { return }
            if session.tracksLocation && wasFrozen && !frozen && session.gate.deliveredIsHovered {
                unfrozenTrackLocations[ObjectIdentifier(session)] = session.gate.deliveredValue
            }
            if let window = session.probeView?.window {
                affectedWindows[ObjectIdentifier(window)] = window
            } else if session.hasActiveHover {
                hasDetachedHover = true
            }
        }
        if hasDetachedHover {
            evaluateExposedWindows(for: registry.tooltipSurface)
        } else {
            for window in affectedWindows.values {
                evaluateWindow(window)
            }
        }
        if !PointerHoverScrollState.shared.isHoverBlocked(for: registry.tooltipSurface) {
            for (sessionID, previousDelivered) in unfrozenTrackLocations {
                guard let session = registeredSessions[sessionID]?.value,
                      !session.isFrozen,
                      session.gate.deliveredValue == previousDelivered,
                      let location = previousDelivered.location
                else { continue }
                session.locationAction?(location)
            }
        }
    }

    static func resyncHoverForMenuRelay(
        on layer: InterfaceLayer,
        in registry: InterfaceLayerRegistry? = nil
    ) {
        var unfrozenWindows: [ObjectIdentifier: NSWindow] = [:]
        var frozenSessions: [PointerHoverSession] = []
        var detachedSessions: [PointerHoverSession] = []
        forEachLiveSession { session in
            guard (registry == nil || session.registry == nil || session.registry === registry),
                  session.layer == layer
            else {
                return
            }
            if session.isFrozen {
                frozenSessions.append(session)
            } else if let window = session.probeView?.window {
                unfrozenWindows[ObjectIdentifier(window)] = window
            } else {
                detachedSessions.append(session)
            }
        }
        for session in frozenSessions {
            session.setFrozen(false)
            session.setFrozen(true)
        }
        for session in detachedSessions {
            session.evaluate()
        }
        for window in unfrozenWindows.values {
            evaluateWindow(window)
        }
    }

    static func clearHoverForSurfaceTransition(_ surface: TooltipSurface) {
        var targets: [PointerHoverSession] = []
        forEachLiveSession { session in
            if session.resolvedSurface == surface && session.hasActiveHover {
                targets.append(session)
            }
        }
        for session in targets {
            session.clearHoverForInterfaceSwitch()
        }
    }

    let id = UUID()
    var gate = PointerHoverGate()
    weak var registry: InterfaceLayerRegistry?
    var layer: InterfaceLayer = .workbenchPage
    var sublayer: InterfaceSublayer = .content
    var isFrozen = false
    var ignoresLayerFreeze = false
    var tracksLocation = false
    var showsHand = false
    var isTooltip = false
    var action: ((Bool) -> Void)?
    var locationAction: ((CGPoint?) -> Void)?
    var onHoverWindowPoint: ((CGPoint?) -> Void)?
    var windowHitRect: (() -> CGRect?)?
    var viewportClipWindowRect: (() -> CGRect?)?
    var onDisappear: (() -> Void)?
    var onBoundsChanged: (() -> Void)?
    weak var probeView: NSView? { didSet { if probeView !== oldValue { invalidateGeometryCache() } } }
    private weak var lastWindow: NSWindow?
    private var hasInitializedFreeze = false
    private var isDisappeared = false
    private var lastSyncedWindowRect: CGRect?
    private var lastSyncedGeometryGeneration: UInt64 = .max
    private var cachedVisibleWindowRect: CGRect?
    private var cachedGeometryWindowID: ObjectIdentifier?
    private var cachedGeometryGeneration: UInt64 = .max
    private var isBoundsSyncScheduled = false
    private var boundsSyncGeneration: UInt64 = 0

    func invalidateGeometryCache() {
        cachedGeometryWindowID = nil; cachedGeometryGeneration = .max; cachedVisibleWindowRect = nil; lastSyncedGeometryGeneration = .max
    }

    private var hasActiveHover: Bool {
        gate.hasActiveHover
    }

    private var resolvedSurface: TooltipSurface {
        ((probeView?.window ?? lastWindow) as? CueSeekerWindow)?.tooltipSurface
            ?? registry?.tooltipSurface
            ?? .main
    }

    init() {
        Self.registeredSessions[ObjectIdentifier(self)] = WeakBox(value: self)
    }

    deinit {
        let key = ObjectIdentifier(self)
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                Self.registeredSessions.removeValue(forKey: key)
                Self.activeHoverSessions.removeValue(forKey: key)
            }
        } else {
            Task { @MainActor in
                Self.registeredSessions.removeValue(forKey: key)
                Self.activeHoverSessions.removeValue(forKey: key)
            }
        }
    }

    private func emitDelivery(_ value: PointerHoverValue) {
        if tracksLocation {
            locationAction?(value.location)
        } else {
            action?(value.isHovered)
        }
    }

    private func clearDeliveredHoverAndReevaluate(in window: NSWindow?) {
        let hadDeliveredHover = !tracksLocation && gate.deliveredIsHovered
        gate = PointerHoverGate()
        unregisterActiveHoverTracking()
        guard hadDeliveredHover else { return }
        onHoverWindowPoint?(nil)
        action?(false)
        if !isTooltip { AppPointerShape.reevaluate(in: window) }
    }

    func scheduleSyncIfNeeded(detachedOnly: Bool = false) {
        if let window = probeView?.window {
            lastWindow = window
            guard !window.isWindowChromeDragging, (window as? CueSeekerWindow)?.isSizeTransitionFrozen() != true else { return }
        }
        if !detachedOnly {
            guard !isDisappeared else { return }
            if !hasActiveHover {
                guard !isFrozen,
                      !PointerHoverScrollState.shared.isHoverBlocked(for: resolvedSurface),
                      let window = probeView?.window
                else { return }
                PointerHoverScrollState.shared.scheduleWindowHoverSyncIfNeeded(for: window)
                return
            }
            lastSyncedWindowRect = currentVisibleWindowRect(); lastSyncedGeometryGeneration = cachedGeometryGeneration
        } else {
            guard hasActiveHover else { return }
        }
        guard !isBoundsSyncScheduled else { return }
        isBoundsSyncScheduled = true
        let generation = boundsSyncGeneration
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isBoundsSyncScheduled = false
            guard self.boundsSyncGeneration == generation else { return }
            if detachedOnly {
                if self.probeView?.window == nil, self.hasActiveHover {
                    self.clearDeliveredHoverAndReevaluate(in: self.lastWindow)
                }
                return
            }
            guard !self.isDisappeared,
                  self.probeView?.window?.isWindowChromeDragging != true,
                  self.hasActiveHover || (!self.isFrozen && !PointerHoverScrollState.shared.isHoverBlocked(for: self.resolvedSurface))
            else { return }
            let wasHovered = self.gate.deliveredIsHovered
            if self.hasActiveHover { self.lastSyncedWindowRect = self.currentVisibleWindowRect(); self.lastSyncedGeometryGeneration = self.cachedGeometryGeneration }
            self.evaluate()
            if self.hasActiveHover { self.onBoundsChanged?() }
            if !self.isTooltip, wasHovered != self.gate.deliveredIsHovered {
                AppPointerShape.reevaluate(in: self.probeView?.window ?? self.lastWindow)
            }
        }
    }

    func initializeIfNeeded(isFrozen: Bool) {
        guard !hasInitializedFreeze else { return }
        hasInitializedFreeze = true
        self.isFrozen = isFrozen
    }

    func configure(
        registry: InterfaceLayerRegistry?,
        layerContext: InterfaceLayerContext,
        tracksLocation: Bool = false,
        showsHand: Bool = false,
        ignoresLayerFreeze: Bool = false,
        isTooltip: Bool = false
    ) {
        let ignoresFreeze = !tracksLocation && ignoresLayerFreeze
        self.tracksLocation = tracksLocation
        self.showsHand = showsHand
        self.isTooltip = isTooltip
        self.ignoresLayerFreeze = ignoresFreeze
        self.registry = registry
        self.layer = layerContext.layer
        self.sublayer = layerContext.sublayer
        let frozen = ignoresFreeze
            ? (registry?.isCovered(layerContext.layer) ?? layerContext.isCovered)
            : (registry?.isFrozen(layerContext.layer) ?? layerContext.isFrozen)
        initializeIfNeeded(isFrozen: frozen)
    }

    func syncOnAppear(registry: InterfaceLayerRegistry?, layerContext: InterfaceLayerContext) {
        isDisappeared = false
        invalidateGeometryCache()
        self.registry = registry
        self.layer = layerContext.layer
        self.sublayer = layerContext.sublayer
        syncFreezeChange(fallback: ignoresLayerFreeze ? layerContext.isCovered : layerContext.isFrozen)
        syncActiveHoverTracking()
        if let window = probeView?.window {
            lastWindow = window
            scheduleSyncIfNeeded()
        }
    }

    func syncFreezeChange(fallback: Bool) {
        setFrozen(ignoresLayerFreeze ? (registry?.isCovered(layer) ?? fallback) : (registry?.isFrozen(layer) ?? fallback))
    }

    func setFrozen(_ isFrozen: Bool) {
        let wasFrozen = self.isFrozen
        hasInitializedFreeze = true
        self.isFrozen = isFrozen
        guard wasFrozen != isFrozen || tracksLocation || gate.hasActiveHover else {
            return
        }
        evaluate(reemitTracksLocationOnUnfreeze: tracksLocation && wasFrozen && !isFrozen)
    }

    static func hasVisibleOpacity(_ target: NSView) -> Bool {
        var view: NSView? = target
        while let current = view { if current.isHidden || current.alphaValue <= 0.001 { return false }; view = current.superview }
        var layer = target.layer
        while let current = layer { if current.isHidden || current.opacity <= 0.001 { return false }; layer = current.superlayer }
        return true
    }

    private var hasVisibleOpacity: Bool { probeView.map(Self.hasVisibleOpacity) ?? false }

    private func resolvePressFilteredValue(candidate value: PointerHoverValue, windowPoint: CGPoint?) -> PointerHoverValue? {
        guard let window = probeView?.window,
              var context = Self.windowPressContexts[ObjectIdentifier(window)]
        else { return value }
        if isTooltip { return isFrozen ? value : nil }
        guard context.state.allowsHover(
            for: ObjectIdentifier(self),
            isTooltip: false,
            isFrozen: isFrozen,
            ignoresLayerFreeze: ignoresLayerFreeze
        ) else {
            return .outside
        }
        if value.isHovered, isWindowPointOccluded(windowPoint) { return .outside }
        context.state.handleSessionHoverEvaluation(sessionID: ObjectIdentifier(self), isInside: value.isHovered)
        Self.windowPressContexts[ObjectIdentifier(window)] = context
        return value
    }

    private func singlePointCandidate(
        in window: NSWindow, atWindowPoint windowPoint: CGPoint?, forceOutside: Bool,
        windowID: ObjectIdentifier? = nil, generation: UInt64? = nil, hasWindowPress: Bool? = nil
    ) -> PointerHoverValue? {
        let wid = windowID ?? ObjectIdentifier(window)
        let gen = generation ?? (window as? CueSeekerWindow)?.hoverGeometryGeneration ?? .max
        let rawValue: PointerHoverValue
        if !forceOutside, let windowPoint,
           let rect = currentVisibleWindowRect(in: window, windowID: wid, generation: gen),
           rect.contains(windowPoint), probeView?.window === window, !isWindowPointOccluded(windowPoint)
        {
            if tracksLocation {
                guard let probeView else { return nil }
                rawValue = .located(probeView.convert(windowPoint, from: nil))
            } else {
                rawValue = .hovered
            }
        } else {
            rawValue = .outside
        }
        if !rawValue.isHovered && !hasActiveHover && !(hasWindowPress ?? (Self.windowPressContexts[wid] != nil)) { return .outside }
        return resolvePressFilteredValue(candidate: rawValue, windowPoint: windowPoint)
    }

    private func applyGate(
        _ value: PointerHoverValue? = nil,
        isScrolling: Bool,
        isCursorHidden: Bool,
        isSuppressedByKeyboard: Bool
    ) {
        let delivered = if let value {
            gate.report(
                value,
                isFrozen: isFrozen,
                isScrolling: isScrolling,
                isCursorHidden: isCursorHidden,
                isSuppressedByKeyboard: isSuppressedByKeyboard
            )
        } else {
            gate.freezeChanged(
                isFrozen: isFrozen,
                isScrolling: isScrolling,
                isCursorHidden: isCursorHidden,
                isSuppressedByKeyboard: isSuppressedByKeyboard
            )
        }
        syncActiveHoverTracking()
        if let delivered {
            if !delivered.isHovered {
                onHoverWindowPoint?(nil)
            }
            emitDelivery(delivered)
        }
    }

    func evaluate(atWindowPoint explicitWindowPoint: CGPoint? = nil, reemitTracksLocationOnUnfreeze: Bool = false) {
        guard !isDisappeared else { return }
        guard probeView?.window?.isWindowChromeDragging != true else { return }
        let scrollState = PointerHoverScrollState.shared
        let isScrolling = scrollState.isScrolling
        let isCursorHidden = AppCursorVisibility.isCursorHidden
        let isSuppressedByKeyboard = scrollState.isSuppressed(in: probeView?.window)
        guard !isFrozen, !isScrolling, !isCursorHidden, !isSuppressedByKeyboard else {
            applyGate(isScrolling: isScrolling, isCursorHidden: isCursorHidden, isSuppressedByKeyboard: isSuppressedByKeyboard)
            return
        }
        guard let window = probeView?.window else {
            if hasActiveHover {
                applyGate(.outside, isScrolling: false, isCursorHidden: false, isSuppressedByKeyboard: false)
            }
            return
        }
        let serverOwnsWindow = Self.isTopmostWindowOwner(window)
        let windowPoint = serverOwnsWindow ? (explicitWindowPoint ?? window.mouseLocationOutsideOfEventStream) : nil
        guard let candidate = singlePointCandidate(in: window, atWindowPoint: windowPoint, forceOutside: !serverOwnsWindow) else {
            return
        }
        let previousDelivered = gate.deliveredValue
        applyGate(candidate, isScrolling: false, isCursorHidden: false, isSuppressedByKeyboard: false)
        if gate.deliveredIsHovered {
            onHoverWindowPoint?(windowPoint)
        }
        if reemitTracksLocationOnUnfreeze, tracksLocation, candidate.isHovered, previousDelivered == candidate {
            emitDelivery(candidate)
        }
    }

    func clearHoverForInterfaceSwitch() {
        let isCursorHidden = AppCursorVisibility.isCursorHidden
        let isScrolling = PointerHoverScrollState.shared.isScrolling
        let hadDelivered = gate.freezeChanged(
            isFrozen: false,
            isScrolling: false,
            isCursorHidden: isCursorHidden,
            isSuppressedByKeyboard: true
        )
        _ = gate.report(
            .outside,
            isFrozen: isFrozen,
            isScrolling: isScrolling,
            isCursorHidden: isCursorHidden,
            isSuppressedByKeyboard: true
        )
        syncActiveHoverTracking()
        if let hadDelivered {
            if !hadDelivered.isHovered {
                onHoverWindowPoint?(nil)
            }
            emitDelivery(hadDelivered)
        }
    }

    func handleViewDisappeared() {
        isDisappeared = true
        invalidateGeometryCache()
        boundsSyncGeneration &+= 1
        isBoundsSyncScheduled = false
        onDisappear?()
        clearDeliveredHoverAndReevaluate(in: probeView?.window ?? lastWindow)
    }

    func unregisterActiveHoverTracking() {
        Self.activeHoverSessions.removeValue(forKey: ObjectIdentifier(self))
        lastSyncedWindowRect = nil; lastSyncedGeometryGeneration = .max
    }

    func syncActiveHoverTracking() {
        let key = ObjectIdentifier(self)
        if hasActiveHover {
            Self.activeHoverSessions[key] = WeakBox(value: self)
            lastSyncedWindowRect = currentVisibleWindowRect(); lastSyncedGeometryGeneration = cachedGeometryGeneration
        } else {
            Self.activeHoverSessions.removeValue(forKey: key)
            lastSyncedWindowRect = nil; lastSyncedGeometryGeneration = .max
        }
    }

    func currentVisibleWindowRect(in explicitWindow: NSWindow? = nil, windowID explicitWindowID: ObjectIdentifier? = nil, generation explicitGeneration: UInt64? = nil, useCache: Bool = true) -> CGRect? {
        guard let window = explicitWindow ?? probeView?.window else { invalidateGeometryCache(); return nil }
        let windowID = explicitWindowID ?? ObjectIdentifier(window)
        let generation = explicitGeneration ?? (window as? CueSeekerWindow)?.hoverGeometryGeneration ?? .max
        if useCache, generation != .max, cachedGeometryWindowID == windowID, cachedGeometryGeneration == generation { return cachedVisibleWindowRect }
        guard let probeView, probeView.window === window else { invalidateGeometryCache(); return nil }
        var resolvedRect: CGRect?
        if !probeView.isHiddenOrHasHiddenAncestor, probeView.bounds.width > 0, probeView.bounds.height > 0 {
            var candidate: CGRect?
            if let windowHitRect {
                if let rect = windowHitRect(), !rect.isNull, !rect.isEmpty { candidate = rect.standardized }
            } else {
                let visibleBounds = probeView.bounds.intersection(probeView.visibleRect)
                if !visibleBounds.isEmpty { candidate = probeView.convert(visibleBounds, to: nil).standardized }
            }
            if var rect = candidate {
                if let clipRect = viewportClipWindowRect?() { rect = rect.intersection(clipRect) }
                if !rect.isNull, !rect.isEmpty {
                    if let layers = registry ?? (window as? CueSeekerWindow)?.interfaceLayers {
                        resolvedRect = layers.unoccludedWindowRect(rect, on: layer, sublayer: sublayer)
                    } else {
                        resolvedRect = rect
                    }
                }
            }
        }
        if generation != .max { cachedGeometryWindowID = windowID; cachedGeometryGeneration = generation; cachedVisibleWindowRect = resolvedRect }
        return resolvedRect
    }

    func isWindowPointOccluded(_ explicitWindowPoint: CGPoint? = nil) -> Bool {
        guard let window = probeView?.window,
              let layers = registry ?? (window as? CueSeekerWindow)?.interfaceLayers
        else { return false }
        return layers.isPointOccluded(explicitWindowPoint ?? window.mouseLocationOutsideOfEventStream, on: layer, sublayer: sublayer)
    }
}

/// Pure geometric probe view with zero `NSTrackingArea` allocations: single-point
/// hit testing uses its visible window rectangle, while view lifecycle/geometry
/// changes trigger coalesced re-evaluation on the owning window.
final class PointerHoverProbeView: NSView {
    weak var session: PointerHoverSession?

    override var isFlipped: Bool {
        true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); session?.invalidateGeometryCache(); session?.scheduleSyncIfNeeded(detachedOnly: window == nil) }
    override func viewDidHide() { super.viewDidHide(); session?.invalidateGeometryCache(); session?.scheduleSyncIfNeeded() }
    override func viewDidUnhide() { super.viewDidUnhide(); session?.invalidateGeometryCache(); session?.scheduleSyncIfNeeded() }
    override func setFrameSize(_ newSize: NSSize) { let c = frame.size != newSize; super.setFrameSize(newSize); if c { session?.invalidateGeometryCache(); session?.scheduleSyncIfNeeded() } }
    override func setFrameOrigin(_ newOrigin: NSPoint) { let c = frame.origin != newOrigin; super.setFrameOrigin(newOrigin); if c { session?.invalidateGeometryCache(); session?.scheduleSyncIfNeeded() } }
}

private struct PointerHoverProbe: NSViewRepresentable {
    let session: PointerHoverSession

    func makeNSView(context: Context) -> PointerHoverProbeView {
        let view = PointerHoverProbeView()
        view.session = session
        session.probeView = view
        return view
    }

    func updateNSView(_ nsView: PointerHoverProbeView, context: Context) {
        nsView.session = session
        session.probeView = nsView
    }

    static func dismantleNSView(_ nsView: PointerHoverProbeView, coordinator _: Void) {
        nsView.session?.handleViewDisappeared()
        nsView.session = nil
    }
}

extension View {
    func syncPointerHoverSessionLifecycle(
        _ session: PointerHoverSession,
        registry: InterfaceLayerRegistry?,
        layerContext: InterfaceLayerContext,
        observedFreeze: Bool
    ) -> some View {
        onAppear { session.syncOnAppear(registry: registry, layerContext: layerContext) }
            .onChange(of: observedFreeze) { session.syncFreezeChange(fallback: $0) }
            .onDisappear { session.handleViewDisappeared() }
    }
}

private struct PointerHoverModifier: ViewModifier {
    var tracksLocation = false
    var showsHand = false
    var ignoresLayerFreeze = false
    var isTooltip = false
    var onSessionHover: ((PointerHoverSession, Bool) -> Void)? = nil
    var onLocation: ((CGPoint?) -> Void)? = nil
    @Environment(\.interfaceLayers) private var interfaceLayers
    @Environment(\.interfaceLayerContext) private var layerContext
    @Environment(\.workbenchPageChromeRole) private var pageChromeRole
    @Environment(\.workbenchPageScrollbar) private var pageScrollbar
    @StateObject private var session = PointerHoverSession()

    private var observedLayerFreeze: Bool {
        !tracksLocation && ignoresLayerFreeze ? layerContext.isCovered : layerContext.isFrozen
    }

    private func syncSessionConfiguration() {
        session.configure(
            registry: interfaceLayers,
            layerContext: layerContext,
            tracksLocation: tracksLocation,
            showsHand: showsHand,
            ignoresLayerFreeze: ignoresLayerFreeze,
            isTooltip: isTooltip
        )
        if pageChromeRole == .scrollableSummary, let pageScrollbar {
            session.viewportClipWindowRect = { [weak pageScrollbar] in
                pageScrollbar?.pageViewportWindowRect
            }
        } else {
            session.viewportClipWindowRect = nil
        }
        if tracksLocation {
            session.locationAction = onLocation
        } else {
            session.action = { [weak session] isHovered in
                guard let session, let onSessionHover else { return }
                onSessionHover(session, isHovered)
            }
        }
    }

    func body(content: Content) -> some View {
        let _ = syncSessionConfiguration()
        content
            .background(PointerHoverProbe(session: session))
            .syncPointerHoverSessionLifecycle(
                session,
                registry: interfaceLayers,
                layerContext: layerContext,
                observedFreeze: observedLayerFreeze
            )
            .onChange(of: showsHand) { newShowsHand in
                session.showsHand = newShowsHand
                AppPointerShape.reevaluate(in: session.probeView?.window)
            }
    }
}
