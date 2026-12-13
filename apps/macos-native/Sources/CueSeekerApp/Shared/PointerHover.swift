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

    var isSuppressedByKeyboardOrController: Bool { !suppressedSurfaces.isEmpty }
    var isDiscreteSizeTransitionActive: Bool { !activeDiscreteTransitionSurfaces.isEmpty }

    func isSuppressedByKeyboardOrController(for surface: TooltipSurface) -> Bool {
        suppressedSurfaces.contains(surface)
    }

    func isTransitionHoverSuppressed(for surface: TooltipSurface) -> Bool {
        activeDiscreteTransitionSurfaces.contains(surface)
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

    func isHoverSuppressed(for surface: TooltipSurface) -> Bool { isScrolling || isSuppressed(for: surface) }

    func isHoverSuppressed(in window: NSWindow?) -> Bool { isScrolling || isSuppressed(in: window) }

    func isHoverBlocked(for surface: TooltipSurface) -> Bool {
        isHoverSuppressed(for: surface) || AppCursorVisibility.isCursorHidden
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

    func noteScrolled(for surface: TooltipSurface? = nil) {
        if !isScrolling {
            isScrolling = true
            scrollWakeOriginScreenLocation = NSEvent.mouseLocation
        }
        TooltipCenter.shared.hideImmediately(for: surface, reason: .scroll)
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: Self.debounceNanoseconds)
            guard !Task.isCancelled else { return }
            self?.settleScroll()
        }
    }

    func suppressHoverUntilMouseMoves(for surface: TooltipSurface? = nil) {
        let targets = targetSurfaces(for: surface)
        let location = NSEvent.mouseLocation
        var newlySuppressed = false
        for target in targets {
            wakeOriginScreenLocations[target] = location
            if suppressedSurfaces.insert(target).inserted {
                newlySuppressed = true
            }
        }
        if newlySuppressed {
            PointerHoverSession.evaluateExposedWindows(for: surface)
        }
        if targets.contains(.main) {
            CardHighlightModel.syncAllForPointerStateChange()
        }
        AppPointerShape.noteKeyboardOrControllerSuppressedHover(for: surface)
        TooltipCenter.shared.hideImmediately(for: surface)
        NotificationCenter.default.post(
            name: .cueSeekerHoverSuppressed,
            object: nil,
            userInfo: surface.map { ["surface": $0] }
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
        for surface: TooltipSurface? = nil,
        in explicitWindow: NSWindow? = nil
    ) {
        let run: () -> Void = { [weak self, weak explicitWindow] in
            guard let self,
                  !self.isScrolling,
                  !AppCursorVisibility.isCursorHidden
            else { return }
            let resolvedSurface = surface ?? (explicitWindow as? CueSeekerWindow)?.tooltipSurface
            if let resolvedSurface {
                guard !self.isSuppressed(for: resolvedSurface) else { return }
            } else {
                guard self.suppressedSurfaces.isEmpty && !self.isDiscreteSizeTransitionActive else { return }
            }
            let windows = self.matchingWindows(for: surface, in: explicitWindow).filter {
                !$0.isWindowChromeDragging
                    && !self.isSuppressed(for: $0.tooltipSurface)
                    && $0.interfaceLayers?.hasUncoveredOpenMenu != true
            }
            guard !windows.isEmpty else {
                if explicitWindow == nil && (surface == nil || surface == .main) && !self.isSuppressed(for: .main) {
                    CardHighlightModel.syncAllForPointerStateChange()
                }
                return
            }
            for cueWindow in windows {
                self.recalculateHoverState(
                    in: cueWindow,
                    for: cueWindow.tooltipSurface,
                    postNotification: true,
                    recheckCards: cueWindow.tooltipSurface == .main
                )
            }
        }
        run()
        Task { @MainActor in run() }
    }

    private func matchingWindows(
        for surface: TooltipSurface?,
        in explicitWindow: NSWindow? = nil
    ) -> [CueSeekerWindow] {
        if let explicitWindow {
            return (explicitWindow as? CueSeekerWindow).map { [$0] } ?? []
        }
        return (NSApp?.windows ?? []).compactMap { $0 as? CueSeekerWindow }.filter {
            surface == nil || $0.tooltipSurface == surface
        }
    }

    func noteSelectionMovedByKeyboardOrController(for surface: TooltipSurface? = nil) {
        suppressHoverUntilMouseMoves(for: surface)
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
        debounceTask?.cancel()
        debounceTask = nil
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
        debounceTask?.cancel()
        debounceTask = nil
        scrollWakeOriginScreenLocation = nil
        if isScrolling { isScrolling = false }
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
                  surface.map({ !activeDiscreteTransitionSurfaces.contains($0) }) ?? !isDiscreteSizeTransitionActive,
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

    private static var registeredSessions: [ObjectIdentifier: WeakBox] = [:]
    private static var activeHoverSessions: [ObjectIdentifier: WeakBox] = [:]
    private static var windowPressContexts: [ObjectIdentifier: WindowPressContext] = [:]
    private static var scheduledWindowLayoutSyncIDs: Set<ObjectIdentifier> = []
    private static var cachedTopmostWindowNumber: Int?

    private static func liveSessions() -> [PointerHoverSession] {
        registeredSessions = registeredSessions.filter { $0.value.value != nil }
        return registeredSessions.values.compactMap(\.value)
    }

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
        let originIDs: Set<ObjectIdentifier>?
        if duringPress {
            guard let state = windowPressContexts[ObjectIdentifier(window)]?.state, !state.blocksAllHover else {
                return false
            }
            originIDs = state.originSessionIDs
        } else {
            originIDs = nil
        }
        return liveSessions().contains { session in
            session.showsHand
                && !session.isFrozen
                && session.probeView?.window === window
                && session.gate.deliveredIsHovered
                && (originIDs?.contains(ObjectIdentifier(session)) ?? true)
        }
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
            for session in liveSessions() {
                guard session.probeView?.window === window,
                      !session.isFrozen,
                      !session.isTooltip,
                      !isIndependentSecondaryPress || session.gate.deliveredIsHovered,
                      session.hasVisibleOpacity,
                      !session.isWindowPointOccluded(windowPoint),
                      session.probeLocalPointIfInside(windowPoint) != nil
                else { continue }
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
        for session in liveSessions() where session.probeView?.window === window && !session.isFrozen && session.hasActiveHover {
            session.clearHoverForInterfaceSwitch()
        }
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
        for session in liveSessions() where !session.isFrozen && !session.isTooltip && session.probeView?.window === window {
            if originIDs.contains(ObjectIdentifier(session))
                || session.hasActiveHover
                || clearsAllNonFrozen
                || (isMenuDrag && session.ignoresLayerFreeze)
            {
                session.evaluate(atWindowPoint: windowPoint)
            }
        }
    }

    static func topmostWindowNumber() -> Int {
        if let cached = cachedTopmostWindowNumber {
            return cached
        }
        AppPointerShape.installRestoreIfNeeded()
        let resolved = NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0)
        cachedTopmostWindowNumber = resolved
        return resolved
    }

    static func invalidateTopmostWindowCache() {
        cachedTopmostWindowNumber = nil
    }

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
        for session in liveSessions() {
            if let window = session.probeView?.window {
                if let surface, (window as? CueSeekerWindow)?.tooltipSurface != surface {
                    continue
                }
                windowsByID[ObjectIdentifier(window)] = window
            } else if (session.hasActiveHover || includeFrozen) && (includeFrozen || !session.isFrozen) {
                if let surface, session.resolvedSurface != surface { continue }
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
        guard liveSessions().contains(where: { $0.probeView?.window === window && !$0.isFrozen && $0.hasActiveHover }) else { return }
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
        guard !window.isWindowChromeDragging else { return }
        let isScrolling = scrollState.isScrolling
        let isCursorHidden = AppCursorVisibility.isCursorHidden
        let isSuppressedByKeyboard = scrollState.isSuppressed(in: window)
        let serverOwnsWindow = !forceOutside && (menuOnly || isTopmostWindowOwner(window, topWindowNumber: serverTopWindowNumber))
        let windowPoint = serverOwnsWindow ? (explicitWindowPoint ?? window.mouseLocationOutsideOfEventStream) : nil
        let effectiveForceOutside = !serverOwnsWindow || forceOutside
        var enterCandidates: [(session: PointerHoverSession, candidate: PointerHoverValue)] = []

        // Phase 1 (Leave): clear all sessions that no longer contain the single point before firing any Enter.
        for session in liveSessions() where session.probeView?.window === window {
            if session.isDisappeared { continue }
            if menuOnly && (session.isFrozen || session.isTooltip || !session.ignoresLayerFreeze) { continue }
            if session.isFrozen {
                if includeFrozen {
                    session.applyGate(isScrolling: isScrolling, isCursorHidden: isCursorHidden, isSuppressedByKeyboard: isSuppressedByKeyboard)
                }
                continue
            }
            if !effectiveForceOutside, isScrolling || isCursorHidden || isSuppressedByKeyboard {
                session.applyGate(isScrolling: isScrolling, isCursorHidden: isCursorHidden, isSuppressedByKeyboard: isSuppressedByKeyboard)
                continue
            }
            guard let candidate = session.singlePointCandidate(in: window, atWindowPoint: windowPoint, forceOutside: effectiveForceOutside) else {
                continue
            }
            if candidate.isHovered {
                enterCandidates.append((session, candidate))
            } else {
                session.applyGate(candidate, isScrolling: effectiveForceOutside ? false : isScrolling, isCursorHidden: isCursorHidden, isSuppressedByKeyboard: isSuppressedByKeyboard)
            }
        }

        // Phase 2 (Enter): notify surfaces containing the single pointer coordinate.
        for (session, candidate) in enterCandidates {
            let wasHovered = session.gate.deliveredIsHovered
            let previousRect = session.lastSyncedWindowRect
            session.applyGate(candidate, isScrolling: isScrolling, isCursorHidden: isCursorHidden, isSuppressedByKeyboard: isSuppressedByKeyboard)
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
        guard !activeHoverSessions.isEmpty else { return }
        activeHoverSessions = activeHoverSessions.filter { $0.value.value?.hasActiveHover == true }
        for box in activeHoverSessions.values {
            guard let session = box.value,
                  let window = session.probeView?.window,
                  !window.isWindowChromeDragging,
                  (window as? CueSeekerWindow)?.isSizeTransitionFrozen() != true,
                  session.currentVisibleWindowRect() != session.lastSyncedWindowRect
            else { continue }
            session.scheduleSyncIfNeeded()
        }
    }

    static func syncFrozenStates(in registry: InterfaceLayerRegistry) {
        var affectedWindows: [ObjectIdentifier: NSWindow] = [:]
        var unfrozenTrackLocations: [ObjectIdentifier: PointerHoverValue] = [:]
        var hasDetachedHover = false
        for session in liveSessions() {
            guard session.registry === registry || (!session.ignoresLayerFreeze && session.registry == nil) else {
                continue
            }
            let wasFrozen = session.isFrozen
            let frozen = session.ignoresLayerFreeze
                ? registry.isCovered(session.layer)
                : registry.isFrozen(session.layer)
            session.hasInitializedFreeze = true
            session.isFrozen = frozen
            guard wasFrozen != frozen || (frozen && session.hasActiveHover) else { continue }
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
        for session in liveSessions() {
            guard (registry == nil || session.registry == nil || session.registry === registry),
                  session.layer == layer
            else {
                continue
            }
            if session.isFrozen {
                session.setFrozen(false)
                session.setFrozen(true)
            } else if let window = session.probeView?.window {
                unfrozenWindows[ObjectIdentifier(window)] = window
            } else {
                session.evaluate()
            }
        }
        for window in unfrozenWindows.values {
            evaluateWindow(window)
        }
    }

    static func clearHoverForSurfaceTransition(_ surface: TooltipSurface) {
        for session in liveSessions() where session.resolvedSurface == surface {
            session.clearHoverForInterfaceSwitch()
        }
    }

    private static func canRunWindowLayoutSync(for window: NSWindow) -> Bool {
        let scrollState = PointerHoverScrollState.shared
        return !window.isWindowChromeDragging
            && (window as? CueSeekerWindow)?.isSizeTransitionFrozen() != true
            && !scrollState.isHoverBlocked(in: window)
            && !hasActivePress(in: window)
    }

    private static func scheduleWindowLayoutSyncIfNeeded(for window: NSWindow) {
        guard canRunWindowLayoutSync(for: window) else { return }
        let key = ObjectIdentifier(window)
        guard scheduledWindowLayoutSyncIDs.insert(key).inserted else { return }
        Task { @MainActor [weak window] in
            scheduledWindowLayoutSyncIDs.remove(key)
            guard let window, canRunWindowLayoutSync(for: window) else { return }
            evaluateWindow(window)
            if (window as? CueSeekerWindow)?.tooltipSurface != .settings {
                CardHighlightModel.syncAllForPointerStateChange()
            }
            if NSApp?.isActive == true { AppPointerShape.reevaluate(in: window) }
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
    var windowHitRect: (() -> CGRect?)?
    var viewportClipWindowRect: (() -> CGRect?)?
    var onDisappear: (() -> Void)?
    var onBoundsChanged: (() -> Void)?
    weak var probeView: NSView?
    private weak var lastWindow: NSWindow?
    private var hasInitializedFreeze = false
    private var isDisappeared = false
    private var lastSyncedWindowRect: CGRect?
    private var isBoundsSyncScheduled = false
    private var boundsSyncGeneration: UInt64 = 0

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
                Self.scheduleWindowLayoutSyncIfNeeded(for: window)
                return
            }
            lastSyncedWindowRect = currentVisibleWindowRect()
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
            if self.hasActiveHover { self.lastSyncedWindowRect = self.currentVisibleWindowRect() }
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

    private var hasVisibleOpacity: Bool {
        guard let probeView else { return false }
        var view: NSView? = probeView
        while let current = view {
            if current.isHidden || current.alphaValue <= 0.001 { return false }
            view = current.superview
        }
        var layer = probeView.layer
        while let current = layer {
            if current.isHidden || current.opacity <= 0.001 { return false }
            layer = current.superlayer
        }
        return true
    }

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
        in window: NSWindow,
        atWindowPoint windowPoint: CGPoint?,
        forceOutside: Bool
    ) -> PointerHoverValue? {
        let rawValue: PointerHoverValue
        if !forceOutside,
           let windowPoint,
           !isWindowPointOccluded(windowPoint),
           let localPoint = probeLocalPointIfInside(windowPoint)
        {
            rawValue = tracksLocation ? .located(localPoint) : .hovered
        } else {
            rawValue = .outside
        }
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
        if let delivered { emitDelivery(delivered) }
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
            emitDelivery(hadDelivered)
        }
    }

    func handleViewDisappeared() {
        isDisappeared = true
        boundsSyncGeneration &+= 1
        isBoundsSyncScheduled = false
        onDisappear?()
        clearDeliveredHoverAndReevaluate(in: probeView?.window ?? lastWindow)
    }

    func unregisterActiveHoverTracking() {
        Self.activeHoverSessions.removeValue(forKey: ObjectIdentifier(self))
        lastSyncedWindowRect = nil
    }

    func syncActiveHoverTracking() {
        let key = ObjectIdentifier(self)
        if hasActiveHover {
            Self.activeHoverSessions[key] = WeakBox(value: self)
            lastSyncedWindowRect = currentVisibleWindowRect()
        } else {
            Self.activeHoverSessions.removeValue(forKey: key)
            lastSyncedWindowRect = nil
        }
    }

    func currentVisibleWindowRect() -> CGRect? {
        guard let probeView, let window = probeView.window, !probeView.isHiddenOrHasHiddenAncestor,
              probeView.bounds.width > 0, probeView.bounds.height > 0
        else { return nil }
        var resolvedRect: CGRect
        if let windowHitRect {
            guard let rect = windowHitRect(), !rect.isNull, !rect.isEmpty else { return nil }
            resolvedRect = rect.standardized
        } else {
            let visibleBounds = probeView.bounds.intersection(probeView.visibleRect)
            guard !visibleBounds.isEmpty else { return nil }
            resolvedRect = probeView.convert(visibleBounds, to: nil).standardized
        }
        if let clipRect = viewportClipWindowRect?() {
            resolvedRect = resolvedRect.intersection(clipRect)
            guard !resolvedRect.isNull, !resolvedRect.isEmpty else { return nil }
        }
        if let layers = registry ?? (window as? CueSeekerWindow)?.interfaceLayers {
            guard let unoccluded = layers.unoccludedWindowRect(resolvedRect, on: layer, sublayer: sublayer) else {
                return nil
            }
            resolvedRect = unoccluded
        }
        return resolvedRect
    }

    func isWindowPointOccluded(_ explicitWindowPoint: CGPoint? = nil) -> Bool {
        guard let window = probeView?.window,
              let layers = registry ?? (window as? CueSeekerWindow)?.interfaceLayers
        else { return false }
        return layers.isPointOccluded(explicitWindowPoint ?? window.mouseLocationOutsideOfEventStream, on: layer, sublayer: sublayer)
    }

    private func probeLocalPointIfInside(_ windowPoint: CGPoint) -> CGPoint? {
        guard let probeView, probeView.window != nil else { return nil }
        let localPoint = probeView.convert(windowPoint, from: nil)
        if windowHitRect == nil {
            guard probeView.bounds.width > 0,
                  probeView.bounds.height > 0,
                  probeView.bounds.insetBy(dx: -0.5, dy: -0.5).contains(localPoint)
            else {
                return nil
            }
        }
        guard let rect = currentVisibleWindowRect(), rect.contains(windowPoint) else { return nil }
        return localPoint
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

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        session?.scheduleSyncIfNeeded(detachedOnly: window == nil)
    }

    override func viewDidHide() {
        super.viewDidHide()
        session?.scheduleSyncIfNeeded()
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        session?.scheduleSyncIfNeeded()
    }

    override func setFrameSize(_ newSize: NSSize) {
        let oldSize = frame.size
        super.setFrameSize(newSize)
        if oldSize != newSize { session?.scheduleSyncIfNeeded() }
    }

    override func setFrameOrigin(_ newOrigin: NSPoint) {
        let oldOrigin = frame.origin
        super.setFrameOrigin(newOrigin)
        if oldOrigin != newOrigin { session?.scheduleSyncIfNeeded() }
    }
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
