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
    static let wakeMovementThreshold: CGFloat = PointerDisplacementGate.wakeMovementThreshold

    private(set) var isScrolling = false
    private(set) var isSuppressedByKeyboardOrController = false
    private var wakeOriginScreenLocation: CGPoint?
    private var scrollWakeOriginScreenLocation: CGPoint?
    private(set) var pointerMoveGeneration: UInt64 = 0
    private var isWorkbenchTransitionTrackingActive = false
    private var pendingWorkbenchTransitionRevision: UInt64 = 0
    private var completedWorkbenchTransitionRevision: UInt64 = 0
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
            let token = center.addObserver(
                forName: name,
                object: nil,
                queue: .main
            ) { notification in
                MainActor.assumeIsolated {
                    let window = notification.object as? NSWindow
                    if name == NSApplication.didResignActiveNotification
                        || name == NSWindow.didResignKeyNotification
                        || name == NSWindow.willCloseNotification
                    {
                        PointerHoverSession.endPressIfNeeded(
                            in: name == NSApplication.didResignActiveNotification ? nil : window,
                            clearsHover: true
                        )
                        if name == NSWindow.willCloseNotification, let cueWindow = window as? CueSeekerWindow {
                            TooltipCenter.shared.dismissIfSurfaceMatches(cueWindow.tooltipSurface)
                        }
                        return
                    }
                    PointerHoverSession.evaluateExposedWindows()
                    if NSApp?.isActive == true {
                        AppPointerShape.reevaluate(in: window)
                    }
                }
            }
            focusObserverTokens.append(token)
        }
    }

    var isHoverSuppressed: Bool {
        isScrolling || isSuppressedByKeyboardOrController
    }

    var isHoverBlocked: Bool {
        isHoverSuppressed || AppCursorVisibility.isCursorHidden
    }

    var isAwaitingWorkbenchTransitionPresentation: Bool {
        isWorkbenchTransitionTrackingActive
            && pendingWorkbenchTransitionRevision != completedWorkbenchTransitionRevision
    }

    func setWorkbenchTransitionTrackingActive(_ isActive: Bool) {
        isWorkbenchTransitionTrackingActive = isActive
        if !isActive {
            completedWorkbenchTransitionRevision = pendingWorkbenchTransitionRevision
        }
    }

    @discardableResult
    func beginWorkbenchTransitionSuppression() -> UInt64 {
        suppressHoverUntilMouseMoves(clearsFrozenHover: true)
        guard isWorkbenchTransitionTrackingActive else {
            return completedWorkbenchTransitionRevision
        }
        pendingWorkbenchTransitionRevision &+= 1
        return pendingWorkbenchTransitionRevision
    }

    func completeWorkbenchTransitionSuppression(through revision: UInt64) {
        guard isWorkbenchTransitionTrackingActive,
              revision > completedWorkbenchTransitionRevision
        else {
            return
        }
        completedWorkbenchTransitionRevision = min(revision, pendingWorkbenchTransitionRevision)
        if !isAwaitingWorkbenchTransitionPresentation, isSuppressedByKeyboardOrController {
            wakeOriginScreenLocation = NSEvent.mouseLocation
        }
    }

    @discardableResult
    func capturePointerMoveCheckpoint() -> UInt64 {
        if !isAwaitingWorkbenchTransitionPresentation {
            wakeOriginScreenLocation = NSEvent.mouseLocation
        }
        return pointerMoveGeneration
    }

    func noteScrolled() {
        if !isScrolling {
            isScrolling = true
            scrollWakeOriginScreenLocation = NSEvent.mouseLocation
        }
        TooltipCenter.shared.dismissFromUserInteraction()
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: Self.debounceNanoseconds)
            guard !Task.isCancelled else {
                return
            }
            self?.settleScroll()
        }
    }

    private static func hasMovedAtLeastWakeThreshold(from origin: CGPoint, to current: CGPoint) -> Bool {
        PointerDisplacementGate.hasMovedAtLeastWakeThreshold(from: origin, to: current)
    }

    func suppressHoverUntilMouseMoves(clearsFrozenHover: Bool = false) {
        wakeOriginScreenLocation = NSEvent.mouseLocation
        let didChange = !isSuppressedByKeyboardOrController
        if didChange {
            isSuppressedByKeyboardOrController = true
        }
        if clearsFrozenHover {
            PointerHoverSession.broadcastClearHoverForInterfaceSwitch()
        } else if didChange {
            PointerHoverSession.evaluateExposedWindows()
        }
        CardHighlightModel.syncAllForPointerStateChange(clearsFrozenHover: clearsFrozenHover)
        AppPointerShape.noteKeyboardOrControllerSuppressedHover()
        TooltipCenter.shared.hideImmediately()
        NotificationCenter.default.post(
            name: .cueSeekerHoverSuppressed,
            object: nil,
            userInfo: clearsFrozenHover ? ["clearsFrozenHover": true] : nil
        )
    }

    func clearSuppressionForOverlayClose(recalculate: Bool = true) {
        wakeOriginScreenLocation = nil
        completedWorkbenchTransitionRevision = pendingWorkbenchTransitionRevision
        isSuppressedByKeyboardOrController = false
        let didUnsuppressMenus = MenuHighlightModel.clearInitialHoverCheckpoints()
        if recalculate, !isScrolling, !AppCursorVisibility.isCursorHidden {
            recalculateHoverState(
                postNotification: true,
                recheckCards: true,
                recheckMenus: didUnsuppressMenus
            )
        }
    }

    func noteSelectionMovedByKeyboardOrController() {
        suppressHoverUntilMouseMoves()
    }

    @discardableResult
    func notePointerMoved(
        atScreenLocation screenLocation: CGPoint? = nil,
        deferWindowEvaluation: Bool = false
    ) -> Bool {
        if isAwaitingWorkbenchTransitionPresentation {
            if let screenLocation {
                wakeOriginScreenLocation = screenLocation
            }
            return !isSuppressedByKeyboardOrController
        }
        if let screenLocation,
           let origin = wakeOriginScreenLocation,
           !Self.hasMovedAtLeastWakeThreshold(from: origin, to: screenLocation)
        {
            return !isSuppressedByKeyboardOrController
        }
        if let screenLocation,
           isScrolling,
           let scrollOrigin = scrollWakeOriginScreenLocation,
           !Self.hasMovedAtLeastWakeThreshold(from: scrollOrigin, to: screenLocation)
        {
            return !isSuppressedByKeyboardOrController
        }
        wakeOriginScreenLocation = nil
        scrollWakeOriginScreenLocation = nil
        pointerMoveGeneration &+= 1

        let wasSuppressed = isSuppressedByKeyboardOrController
        let wasScrolling = isScrolling
        debounceTask?.cancel()
        debounceTask = nil
        isScrolling = false
        isSuppressedByKeyboardOrController = false

        let didWakeMenu = MenuHighlightModel.syncAllForPointerMove(wasGloballySuppressed: wasSuppressed)
        if !deferWindowEvaluation {
            if wasSuppressed || wasScrolling {
                recalculateHoverState(
                    postNotification: true,
                    recheckCards: true,
                    recheckMenus: false
                )
            } else if didWakeMenu, NSApp?.isActive == true {
                AppPointerShape.reevaluate()
            }
        } else if wasSuppressed || wasScrolling {
            CardHighlightModel.syncAllForPointerStateChange()
            NotificationCenter.default.post(
                name: .cueSeekerScrollDebounceSettled,
                object: nil
            )
        }
        return true
    }

    private func recalculateHoverState(
        postNotification: Bool,
        recheckCards: Bool,
        recheckMenus: Bool = false
    ) {
        PointerHoverSession.evaluateExposedWindows()
        if recheckCards {
            CardHighlightModel.syncAllForPointerStateChange()
        }
        if recheckMenus {
            MenuHighlightModel.syncAllForPointerStateChange()
        }
        if postNotification {
            NotificationCenter.default.post(
                name: .cueSeekerScrollDebounceSettled,
                object: nil
            )
        }
        if NSApp?.isActive == true {
            AppPointerShape.reevaluate()
        }
    }

    func settleScroll() {
        debounceTask?.cancel()
        debounceTask = nil
        scrollWakeOriginScreenLocation = nil
        if isScrolling {
            isScrolling = false
        }
        guard !isSuppressedByKeyboardOrController else {
            return
        }
        recalculateHoverState(
            postNotification: true,
            recheckCards: true,
            recheckMenus: true
        )
    }

    func noteCursorHiddenChanged(_ isHidden: Bool) {
        if isHidden {
            TooltipCenter.shared.hideImmediately()
        }
        PointerHoverSession.evaluateExposedWindows(includeFrozen: isHidden)
        CardHighlightModel.syncAllForPointerStateChange()
        MenuHighlightModel.syncAllForPointerStateChange()
        if isHidden {
            AppPointerShape.reset()
        } else {
            AppPointerShape.reevaluate()
        }
    }

    func syncAfterMouseButtonReleased(atScreenLocation screenLocation: CGPoint) {
        guard !AppCursorVisibility.isCursorHidden else {
            return
        }
        if isHoverSuppressed {
            guard !isScrolling,
                  !isAwaitingWorkbenchTransitionPresentation,
                  let origin = wakeOriginScreenLocation,
                  Self.hasMovedAtLeastWakeThreshold(from: origin, to: screenLocation)
            else {
                return
            }
            _ = notePointerMoved(atScreenLocation: screenLocation)
            return
        }
        recalculateHoverState(
            postNotification: true,
            recheckCards: false
        )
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
        onPointerHoverSession(
            showsHand: showsHand,
            ignoresLayerFreeze: ignoresLayerFreeze
        ) { _, isHovered in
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
        modifier(PointerHoverModifier(
            tracksLocation: true,
            onLocation: action
        ))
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
    var pressedButtonsMask: Int
    var blocksAllHover: Bool
    var originSessionIDs: Set<ObjectIdentifier>
    var hasActivatedTextSelection = false
    var suppressesCardHandShape = false
    var hasEditableTextPress = false
    var isMenuDrag = false

    func allowsHover(
        for sessionID: ObjectIdentifier,
        isTooltip: Bool,
        isFrozen: Bool,
        ignoresLayerFreeze: Bool = false
    ) -> Bool {
        if isFrozen { return true }
        if isTooltip || blocksAllHover { return false }
        if isMenuDrag && ignoresLayerFreeze { return true }
        return originSessionIDs.contains(sessionID)
    }

    mutating func updatePressedButtonsMask(_ mask: Int) {
        pressedButtonsMask = mask
        if (mask & ~1) != 0 {
            blocksAllHover = true
            originSessionIDs.removeAll()
            suppressesCardHandShape = false
            hasEditableTextPress = false
            isMenuDrag = false
        }
    }

    mutating func handleSessionHoverEvaluation(sessionID: ObjectIdentifier, isInside: Bool) {
        if hasActivatedTextSelection, !isInside {
            originSessionIDs.remove(sessionID)
        }
    }
}

@MainActor
final class PointerHoverSession: ObservableObject {
    private enum ProbeSample: Equatable {
        case unavailable
        case outside
        case inside(CGPoint)
    }

    private struct WeakBox {
        weak var value: PointerHoverSession?
    }

    private struct WindowPressContext {
        weak var window: NSWindow?
        var state: PointerHoverPressState
        weak var pointerShapeTargetView: NSView?
    }

    private static var registeredSessions: [ObjectIdentifier: WeakBox] = [:]
    private static var activeHoverSessions: [ObjectIdentifier: WeakBox] = [:]
    private static var windowPressContexts: [ObjectIdentifier: WindowPressContext] = [:]

    static func hasActivePress(in window: NSWindow? = nil) -> Bool {
        if let window { return windowPressContexts[ObjectIdentifier(window)] != nil }
        return !windowPressContexts.isEmpty
    }

    static func pressState(in window: NSWindow) -> PointerHoverPressState? {
        windowPressContexts[ObjectIdentifier(window)]?.state
    }

    static func pressedPointerShapeTarget(in window: NSWindow) -> NSView? {
        windowPressContexts[ObjectIdentifier(window)]?.pointerShapeTargetView
    }

    static func shouldOverrideHandCardsDuringPress(in window: NSWindow) -> Bool {
        guard let state = windowPressContexts[ObjectIdentifier(window)]?.state else { return false }
        return state.suppressesCardHandShape || state.blocksAllHover || state.hasEditableTextPress
    }

    static func hasActivePressedHandHover(in window: NSWindow) -> Bool {
        guard let state = windowPressContexts[ObjectIdentifier(window)]?.state, !state.blocksAllHover else {
            return false
        }
        registeredSessions = registeredSessions.filter { $0.value.value != nil }
        return registeredSessions.values.contains { box in
            guard let session = box.value,
                  session.showsHand,
                  !session.isFrozen,
                  session.probeView?.window === window,
                  state.originSessionIDs.contains(ObjectIdentifier(session))
            else { return false }
            return session.gate.deliveredIsHovered
        }
    }

    static func hasActiveHandSession(in window: NSWindow) -> Bool {
        registeredSessions = registeredSessions.filter { $0.value.value != nil }
        return registeredSessions.values.contains { box in
            guard let session = box.value,
                  session.showsHand,
                  !session.isFrozen,
                  session.probeView?.window === window
            else { return false }
            return session.gate.deliveredIsHovered
        }
    }

    static func hasActiveNonMenuDragPress(in window: NSWindow? = nil) -> Bool {
        if let window {
            guard let state = pressState(in: window) else { return false }
            return !state.isMenuDrag || state.blocksAllHover
        }
        return windowPressContexts.values.contains { !$0.state.isMenuDrag || $0.state.blocksAllHover }
    }

    static func beginPress(
        in window: NSWindow,
        atWindowPoint windowPoint: CGPoint,
        buttonMask: Int,
        isMenuDrag: Bool = false
    ) {
        let key = ObjectIdentifier(window)
        let resolvedMask = buttonMask != 0 ? buttonMask : 1
        if windowPressContexts[key] != nil {
            updateExistingPressMask(key: key, window: window, windowPoint: windowPoint, resolvedMask: resolvedMask)
            return
        }
        registeredSessions = registeredSessions.filter { $0.value.value != nil }
        let blocksAllHover = (resolvedMask & ~1) != 0
        let effectiveIsMenuDrag = isMenuDrag && !blocksAllHover && (resolvedMask & 1) != 0
        var originIDs: Set<ObjectIdentifier> = []
        var nonLocationCount = 0
        if !blocksAllHover {
            for box in registeredSessions.values {
                guard let session = box.value,
                      session.probeView?.window === window,
                      !session.isFrozen,
                      !session.isTooltip,
                      session.hasVisibleOpacity,
                      !session.isWindowPointOccluded(windowPoint),
                      session.probeLocalPointIfInside(windowPoint) != nil
                else { continue }
                originIDs.insert(ObjectIdentifier(session))
                if !session.tracksLocation { nonLocationCount += 1 }
            }
        }
        let targetView = (blocksAllHover || effectiveIsMenuDrag)
            ? nil
            : AppPointerShape.pointerShapeTarget(in: window, atWindowPoint: windowPoint)
        let state = PointerHoverPressState(
            pressedButtonsMask: resolvedMask,
            blocksAllHover: blocksAllHover,
            originSessionIDs: originIDs,
            suppressesCardHandShape: !blocksAllHover && !effectiveIsMenuDrag && nonLocationCount > 1 && targetView == nil,
            hasEditableTextPress: !blocksAllHover && !effectiveIsMenuDrag && AppPointerShape.isEditableTextTarget(targetView),
            isMenuDrag: effectiveIsMenuDrag
        )
        windowPressContexts[key] = WindowPressContext(window: window, state: state, pointerShapeTargetView: targetView)
        syncSessionsDuringPress(in: window, atWindowPoint: windowPoint, clearsAllNonFrozen: blocksAllHover)
    }

    static func handleWindowMouseDragged(in window: NSWindow, at windowPoint: CGPoint, buttonMask: Int) {
        let key = ObjectIdentifier(window)
        let resolvedMask = buttonMask != 0 ? buttonMask : 1
        if windowPressContexts[key] != nil {
            let cleared = updateExistingPressMask(
                key: key,
                window: window,
                windowPoint: windowPoint,
                resolvedMask: resolvedMask
            )
            syncSessionsDuringPress(in: window, atWindowPoint: windowPoint, clearsAllNonFrozen: cleared)
            return
        }
        let fallbackState = PointerHoverPressState(
            pressedButtonsMask: resolvedMask,
            blocksAllHover: (resolvedMask & ~1) != 0,
            originSessionIDs: []
        )
        windowPressContexts[key] = WindowPressContext(window: window, state: fallbackState, pointerShapeTargetView: nil)
        syncSessionsDuringPress(in: window, atWindowPoint: windowPoint, clearsAllNonFrozen: true)
    }

    @discardableResult
    private static func updateExistingPressMask(
        key: ObjectIdentifier,
        window: NSWindow,
        windowPoint: CGPoint,
        resolvedMask: Int
    ) -> Bool {
        guard var context = windowPressContexts[key], context.state.pressedButtonsMask != resolvedMask else {
            return false
        }
        let wasBlocked = context.state.blocksAllHover
        context.state.updatePressedButtonsMask(resolvedMask)
        if context.state.blocksAllHover { context.pointerShapeTargetView = nil }
        windowPressContexts[key] = context
        return !wasBlocked && context.state.blocksAllHover
    }

    static func markTextSelectionActivated(in window: NSWindow?) {
        guard let window else { return }
        let key = ObjectIdentifier(window)
        guard var context = windowPressContexts[key], !context.state.hasActivatedTextSelection else { return }
        context.state.hasActivatedTextSelection = true
        windowPressContexts[key] = context
        syncSessionsDuringPress(in: window, atWindowPoint: window.mouseLocationOutsideOfEventStream)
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
        registeredSessions = registeredSessions.filter { $0.value.value != nil }
        for box in registeredSessions.values {
            guard let session = box.value, session.probeView?.window === window, !session.isFrozen, session.hasActiveHover else {
                continue
            }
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
        registeredSessions = registeredSessions.filter { $0.value.value != nil }
        let state = windowPressContexts[ObjectIdentifier(window)]?.state
        let originIDs = state?.originSessionIDs ?? []
        let isMenuDrag = state?.isMenuDrag == true && state?.blocksAllHover != true
        for box in registeredSessions.values {
            guard let session = box.value, !session.isFrozen, !session.isTooltip, session.probeView?.window === window else {
                continue
            }
            if originIDs.contains(ObjectIdentifier(session))
                || session.hasActiveHover
                || clearsAllNonFrozen
                || (isMenuDrag && session.ignoresLayerFreeze)
            {
                session.handleStateChanged(atWindowPoint: windowPoint)
            }
        }
    }

    /// Evaluates open-menu sessions that ignore layer freeze against a relayed
    /// menu pointer coordinate using Leave-then-Enter ordering.
    static func syncMenuSessionsPointerMoved(in window: NSWindow, at windowPoint: CGPoint) {
        registeredSessions = registeredSessions.filter { $0.value.value != nil }
        let scrollState = PointerHoverScrollState.shared
        let isScrolling = scrollState.isScrolling
        let isCursorHidden = AppCursorVisibility.isCursorHidden
        let isSuppressedByKeyboard = scrollState.isSuppressedByKeyboardOrController
        var enterCandidates: [(session: PointerHoverSession, candidate: PointerHoverValue)] = []

        for box in registeredSessions.values {
            guard let session = box.value,
                  !session.isFrozen,
                  !session.isTooltip,
                  session.ignoresLayerFreeze,
                  session.probeView?.window === window
            else {
                continue
            }
            if isScrolling || isCursorHidden || isSuppressedByKeyboard {
                session.applyGateFreezeOrSuppression(
                    isFrozen: false,
                    isScrolling: isScrolling,
                    isCursorHidden: isCursorHidden,
                    isSuppressedByKeyboard: isSuppressedByKeyboard
                )
                continue
            }
            guard let candidate = session.singlePointCandidate(
                in: window,
                atWindowPoint: windowPoint,
                forceOutside: false
            ) else {
                continue
            }
            if candidate.isHovered {
                enterCandidates.append((session, candidate))
            } else {
                session.deliverSinglePointCandidate(
                    candidate,
                    isScrolling: false,
                    isCursorHidden: false,
                    isSuppressedByKeyboard: false
                )
            }
        }
        for (session, candidate) in enterCandidates {
            session.deliverSinglePointCandidate(
                candidate,
                isScrolling: false,
                isCursorHidden: false,
                isSuppressedByKeyboard: false
            )
        }
    }

    /// Single-point Leave-then-Enter evaluation across every registered window
    /// according to topmost WindowServer ownership at `NSEvent.mouseLocation`.
    static func evaluateExposedWindows(includeFrozen: Bool = false) {
        registeredSessions = registeredSessions.filter { $0.value.value != nil }
        let screenLocation = NSEvent.mouseLocation
        let serverTopWindowNumber = NSWindow.windowNumber(at: screenLocation, belowWindowWithWindowNumber: 0)
        var windowsByID: [ObjectIdentifier: NSWindow] = [:]
        var detachedSessions: [PointerHoverSession] = []
        let scrollState = PointerHoverScrollState.shared
        let isCursorHidden = AppCursorVisibility.isCursorHidden
        let isSuppressedByKeyboard = scrollState.isSuppressedByKeyboardOrController
        for box in registeredSessions.values {
            guard let session = box.value else { continue }
            if let window = session.probeView?.window {
                windowsByID[ObjectIdentifier(window)] = window
            } else if session.hasActiveHover || includeFrozen {
                detachedSessions.append(session)
            }
        }
        for session in detachedSessions {
            guard includeFrozen || !session.isFrozen else { continue }
            session.deliverSinglePointCandidate(
                .outside,
                isScrolling: false,
                isCursorHidden: isCursorHidden,
                isSuppressedByKeyboard: isSuppressedByKeyboard
            )
        }
        for window in windowsByID.values {
            let isExposedOwner = window.isVisible
                && !window.isMiniaturized
                && window.windowNumber == serverTopWindowNumber
            evaluateWindow(
                window,
                atWindowPoint: isExposedOwner ? window.mouseLocationOutsideOfEventStream : nil,
                forceOutside: !isExposedOwner,
                includeFrozen: includeFrozen
            )
        }
    }

    /// Clears unfrozen hover sessions in `window` when `window` is no longer
    /// the topmost exposed owner under the pointer.
    static func evaluateWindowIfNeededForExit(_ window: NSWindow) {
        registeredSessions = registeredSessions.filter { $0.value.value != nil }
        let hasActiveHover = registeredSessions.values.contains { box in
            guard let session = box.value, session.probeView?.window === window, !session.isFrozen else {
                return false
            }
            return session.hasActiveHover
        }
        guard hasActiveHover else { return }
        evaluateWindow(window, atWindowPoint: nil, forceOutside: true)
    }

    /// Two-phase single-point Leave-then-Enter evaluation for all sessions in `window`.
    static func evaluateWindow(
        _ window: NSWindow,
        atWindowPoint explicitWindowPoint: CGPoint? = nil,
        forceOutside: Bool = false,
        includeFrozen: Bool = false
    ) {
        registeredSessions = registeredSessions.filter { $0.value.value != nil }
        let scrollState = PointerHoverScrollState.shared
        let isScrolling = scrollState.isScrolling
        let isCursorHidden = AppCursorVisibility.isCursorHidden
        let isSuppressedByKeyboard = scrollState.isSuppressedByKeyboardOrController
        let serverOwnsWindow = !forceOutside
            && window.isVisible
            && !window.isMiniaturized
            && NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0) == window.windowNumber
        let windowPoint = serverOwnsWindow ? (explicitWindowPoint ?? window.mouseLocationOutsideOfEventStream) : nil
        let effectiveForceOutside = !serverOwnsWindow || forceOutside
        var enterCandidates: [(session: PointerHoverSession, candidate: PointerHoverValue)] = []

        // Phase 1 (Leave): clear all sessions that no longer contain the single point before firing any Enter.
        for box in registeredSessions.values {
            guard let session = box.value, session.probeView?.window === window else { continue }
            if session.isFrozen {
                if includeFrozen {
                    session.applyGateFreezeOrSuppression(
                        isFrozen: true,
                        isScrolling: isScrolling,
                        isCursorHidden: isCursorHidden,
                        isSuppressedByKeyboard: isSuppressedByKeyboard
                    )
                }
                continue
            }
            if !effectiveForceOutside, (isScrolling || isCursorHidden || isSuppressedByKeyboard) {
                session.applyGateFreezeOrSuppression(
                    isFrozen: false,
                    isScrolling: isScrolling,
                    isCursorHidden: isCursorHidden,
                    isSuppressedByKeyboard: isSuppressedByKeyboard
                )
                continue
            }
            guard let candidate = session.singlePointCandidate(
                in: window,
                atWindowPoint: windowPoint,
                forceOutside: effectiveForceOutside
            ) else {
                continue
            }
            if candidate.isHovered {
                enterCandidates.append((session, candidate))
            } else {
                session.deliverSinglePointCandidate(
                    candidate,
                    isScrolling: effectiveForceOutside ? false : isScrolling,
                    isCursorHidden: isCursorHidden,
                    isSuppressedByKeyboard: isSuppressedByKeyboard
                )
            }
        }

        // Phase 2 (Enter): notify surfaces containing the single pointer coordinate.
        for (session, candidate) in enterCandidates {
            session.deliverSinglePointCandidate(
                candidate,
                isScrolling: isScrolling,
                isCursorHidden: isCursorHidden,
                isSuppressedByKeyboard: isSuppressedByKeyboard
            )
        }
    }

    static func syncActiveHoverWindowRectsIfNeeded() {
        guard !activeHoverSessions.isEmpty else { return }
        activeHoverSessions = activeHoverSessions.filter { $0.value.value?.hasActiveHover == true }
        for box in activeHoverSessions.values {
            guard let session = box.value,
                  session.currentVisibleWindowRect() != session.lastSyncedWindowRect
            else { continue }
            session.scheduleBoundsChangedSyncIfNeeded()
        }
    }

    static func syncFrozenStates(in registry: InterfaceLayerRegistry) {
        registeredSessions = registeredSessions.filter { $0.value.value != nil }
        var affectedWindows: [ObjectIdentifier: NSWindow] = [:]
        var unfrozenTrackLocations: [ObjectIdentifier: PointerHoverValue] = [:]
        var hasDetachedHover = false
        for box in registeredSessions.values {
            guard let session = box.value,
                  session.registry === registry || (!session.ignoresLayerFreeze && session.registry == nil)
            else {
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
            evaluateExposedWindows()
        } else {
            for window in affectedWindows.values {
                evaluateWindow(window)
            }
        }
        if !PointerHoverScrollState.shared.isHoverBlocked {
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
        registeredSessions = registeredSessions.filter { $0.value.value != nil }
        var unfrozenWindows: [ObjectIdentifier: NSWindow] = [:]
        for box in registeredSessions.values {
            guard let session = box.value,
                  (registry == nil || session.registry == nil || session.registry === registry),
                  session.layer == layer
            else {
                continue
            }
            let remainedFrozen = session.isFrozen
            if remainedFrozen {
                session.setFrozen(false)
                session.setFrozen(true)
            } else if let window = session.probeView?.window {
                unfrozenWindows[ObjectIdentifier(window)] = window
            } else {
                session.handleStateChanged()
            }
        }
        for window in unfrozenWindows.values {
            evaluateWindow(window)
        }
    }

    static func broadcastClearHoverForInterfaceSwitch() {
        registeredSessions = registeredSessions.filter { $0.value.value != nil }
        for box in registeredSessions.values {
            box.value?.clearHoverForInterfaceSwitch()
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
    var onDisappear: (() -> Void)?
    var onBoundsChanged: (() -> Void)?
    weak var probeView: NSView?
    private var hasInitializedFreeze = false
    private var lastSyncedWindowRect: CGRect?
    private var isBoundsSyncScheduled = false

    private var hasActiveHover: Bool {
        gate.hasActiveHover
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

    func handleProbeBoundsChanged() {
        handleStateChanged()
    }

    func scheduleBoundsChangedSyncIfNeeded() {
        guard hasActiveHover else { return }
        scheduleInitialOrBoundsSyncIfNeeded()
    }

    func scheduleInitialOrBoundsSyncIfNeeded() {
        guard hasActiveHover || (!isFrozen && !PointerHoverScrollState.shared.isHoverBlocked) else {
            return
        }
        lastSyncedWindowRect = currentVisibleWindowRect()
        guard !isBoundsSyncScheduled else { return }
        isBoundsSyncScheduled = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isBoundsSyncScheduled = false
            guard self.hasActiveHover || (!self.isFrozen && !PointerHoverScrollState.shared.isHoverBlocked) else {
                return
            }
            let wasHovered = self.gate.deliveredIsHovered
            self.lastSyncedWindowRect = self.currentVisibleWindowRect()
            self.handleProbeBoundsChanged()
            if self.hasActiveHover {
                self.onBoundsChanged?()
            }
            if self.showsHand, wasHovered != self.gate.deliveredIsHovered, let window = self.probeView?.window {
                AppPointerShape.reevaluate(in: window)
            }
        }
    }

    func handleProbeDetachedFromWindow() {
        guard hasActiveHover else { return }
        Task { @MainActor [weak self] in
            guard let self, self.probeView?.window == nil, self.hasActiveHover else { return }
            let wasHovered = self.gate.deliveredIsHovered
            self.handleStateChanged()
            if self.showsHand, wasHovered != self.gate.deliveredIsHovered {
                AppPointerShape.reevaluate()
            }
        }
    }

    func initializeIfNeeded(isFrozen: Bool) {
        guard !hasInitializedFreeze else {
            return
        }
        hasInitializedFreeze = true
        self.isFrozen = isFrozen
    }

    func setFrozen(_ isFrozen: Bool) {
        let wasFrozen = self.isFrozen
        hasInitializedFreeze = true
        self.isFrozen = isFrozen
        guard wasFrozen != isFrozen || tracksLocation || gate.hasActiveHover else {
            return
        }
        handleStateChanged(reemitTracksLocationOnUnfreeze: tracksLocation && wasFrozen && !isFrozen)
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

    fileprivate func singlePointCandidate(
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

    fileprivate func deliverSinglePointCandidate(
        _ value: PointerHoverValue,
        isScrolling: Bool,
        isCursorHidden: Bool,
        isSuppressedByKeyboard: Bool
    ) {
        let delivered = gate.report(
            value,
            isFrozen: isFrozen,
            isScrolling: isScrolling,
            isCursorHidden: isCursorHidden,
            isSuppressedByKeyboard: isSuppressedByKeyboard
        )
        syncActiveHoverTracking()
        if let delivered {
            emitDelivery(delivered)
        }
    }

    fileprivate func applyGateFreezeOrSuppression(
        isFrozen: Bool,
        isScrolling: Bool,
        isCursorHidden: Bool,
        isSuppressedByKeyboard: Bool
    ) {
        let delivered = gate.freezeChanged(
            isFrozen: isFrozen,
            isScrolling: isScrolling,
            isCursorHidden: isCursorHidden,
            isSuppressedByKeyboard: isSuppressedByKeyboard
        )
        syncActiveHoverTracking()
        if let delivered {
            emitDelivery(delivered)
        }
    }

    func handleStateChanged(
        atWindowPoint explicitWindowPoint: CGPoint? = nil,
        reemitTracksLocationOnUnfreeze: Bool = false
    ) {
        if isTooltip, !isFrozen, let window = probeView?.window, Self.hasActivePress(in: window) { return }
        let scrollState = PointerHoverScrollState.shared
        let isCursorHidden = AppCursorVisibility.isCursorHidden
        if !isFrozen,
           !scrollState.isScrolling,
           !isCursorHidden,
           !scrollState.isSuppressedByKeyboardOrController {
            let window = probeView?.window
            let windowPoint = explicitWindowPoint ?? window?.mouseLocationOutsideOfEventStream
            let sample = currentPointerSampleInView(atWindowPoint: windowPoint)
            let rawValue: PointerHoverValue = switch sample {
            case .inside(let localPoint): tracksLocation ? .located(localPoint) : .hovered
            case .outside, .unavailable: .outside
            }
            if sample != .unavailable || hasActiveHover {
                guard let nextValue = resolvePressFilteredValue(candidate: rawValue, windowPoint: windowPoint) else { return }
                let delivered = gate.report(
                    nextValue,
                    isFrozen: false,
                    isScrolling: false,
                    isCursorHidden: false,
                    isSuppressedByKeyboard: false
                )
                syncActiveHoverTracking()
                if let delivered {
                    emitDelivery(delivered)
                } else if reemitTracksLocationOnUnfreeze, tracksLocation, nextValue.isHovered {
                    emitDelivery(nextValue)
                }
                return
            }
        }
        applyGateFreezeOrSuppression(
            isFrozen: isFrozen,
            isScrolling: scrollState.isScrolling,
            isCursorHidden: isCursorHidden,
            isSuppressedByKeyboard: scrollState.isSuppressedByKeyboardOrController
        )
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
        onDisappear?()
        let window = probeView?.window
        let hadDeliveredHover = !tracksLocation && gate.deliveredIsHovered
        let wasShowsHand = showsHand && gate.deliveredIsHovered
        gate = PointerHoverGate()
        unregisterActiveHoverTracking()
        if hadDeliveredHover {
            action?(false)
        }
        if wasShowsHand, let window {
            AppPointerShape.reevaluate(in: window)
        }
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

    private func currentVisibleWindowRect() -> CGRect? {
        guard let probeView, probeView.window != nil, !probeView.isHiddenOrHasHiddenAncestor,
              probeView.bounds.width > 0, probeView.bounds.height > 0
        else { return nil }
        if let windowHitRect {
            guard let rect = windowHitRect(), !rect.isNull, !rect.isEmpty else { return nil }
            return rect.standardized
        }
        let visibleBounds = probeView.bounds.intersection(probeView.visibleRect)
        return visibleBounds.isEmpty ? nil : probeView.convert(visibleBounds, to: nil).standardized
    }

    func isWindowPointOccluded(_ explicitWindowPoint: CGPoint? = nil) -> Bool {
        guard let window = probeView?.window,
              let layers = registry ?? (window as? CueSeekerWindow)?.interfaceLayers
        else { return false }
        return layers.isPointOccluded(explicitWindowPoint ?? window.mouseLocationOutsideOfEventStream, on: layer, sublayer: sublayer)
    }

    private func probeLocalPointIfInside(_ windowPoint: CGPoint) -> CGPoint? {
        guard let rect = currentVisibleWindowRect(), rect.contains(windowPoint) else { return nil }
        return probeView?.convert(windowPoint, from: nil)
    }

    private func currentPointerSampleInView(atWindowPoint explicitWindowPoint: CGPoint? = nil) -> ProbeSample {
        guard let window = probeView?.window else { return .unavailable }
        guard window.isVisible,
              !window.isMiniaturized,
              NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0) == window.windowNumber
        else {
            return .outside
        }
        let locationInWindow = explicitWindowPoint ?? window.mouseLocationOutsideOfEventStream
        guard !isWindowPointOccluded(locationInWindow),
              let localPoint = probeLocalPointIfInside(locationInWindow)
        else {
            return .outside
        }
        return .inside(localPoint)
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
        if window != nil {
            session?.scheduleInitialOrBoundsSyncIfNeeded()
        } else {
            session?.handleProbeDetachedFromWindow()
        }
    }

    override func viewDidHide() {
        super.viewDidHide()
        session?.scheduleInitialOrBoundsSyncIfNeeded()
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        session?.scheduleInitialOrBoundsSyncIfNeeded()
    }

    override func setFrameSize(_ newSize: NSSize) {
        let oldSize = frame.size
        super.setFrameSize(newSize)
        if oldSize != newSize { session?.scheduleInitialOrBoundsSyncIfNeeded() }
    }

    override func setFrameOrigin(_ newOrigin: NSPoint) {
        let oldOrigin = frame.origin
        super.setFrameOrigin(newOrigin)
        if oldOrigin != newOrigin { session?.scheduleInitialOrBoundsSyncIfNeeded() }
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
    @StateObject private var session = PointerHoverSession()

    private var observedLayerFreeze: Bool {
        !tracksLocation && ignoresLayerFreeze ? layerContext.isCovered : layerContext.isFrozen
    }

    private var effectiveIsFrozen: Bool {
        if !tracksLocation, ignoresLayerFreeze {
            return interfaceLayers?.isCovered(layerContext.layer) ?? layerContext.isCovered
        }
        return interfaceLayers?.isFrozen(layerContext.layer) ?? layerContext.isFrozen
    }

    private func syncSessionConfiguration() {
        session.tracksLocation = tracksLocation
        session.showsHand = showsHand
        session.isTooltip = isTooltip
        session.ignoresLayerFreeze = !tracksLocation && ignoresLayerFreeze
        session.registry = interfaceLayers
        session.layer = layerContext.layer
        session.sublayer = layerContext.sublayer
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
        let isFrozen = effectiveIsFrozen
        let _ = {
            syncSessionConfiguration()
            session.initializeIfNeeded(isFrozen: isFrozen)
        }()
        content
            .background(PointerHoverProbe(session: session))
            .onAppear {
                syncSessionConfiguration()
                session.setFrozen(effectiveIsFrozen)
                session.syncActiveHoverTracking()
            }
            .onChange(of: observedLayerFreeze) { isFrozen in
                // SwiftUI's single-argument onChange can invoke a closure from the
                // previous render pass; read the live session state instead of
                // re-writing session.action from a stale modifier snapshot.
                let resolved = session.ignoresLayerFreeze
                    ? (session.registry?.isCovered(session.layer) ?? isFrozen)
                    : (session.registry?.isFrozen(session.layer) ?? isFrozen)
                session.setFrozen(resolved)
            }
            .onChange(of: showsHand) { newShowsHand in
                session.showsHand = newShowsHand
                AppPointerShape.reevaluate(in: session.probeView?.window)
            }
            .onDisappear {
                session.handleViewDisappeared()
            }
    }
}
