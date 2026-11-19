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

/// Coordinates the 300ms scroll-end debounce, hover suppression, and wake
/// checkpoint state for pointer hover, tooltip, and pointer shape updates.
@MainActor
final class PointerHoverScrollState {
    static let shared = PointerHoverScrollState()
    static let debounceNanoseconds: UInt64 = 300_000_000
    static let wakeMovementThreshold: CGFloat = 0.5

    private(set) var isScrolling = false
    private(set) var isSuppressedByKeyboardOrController = false
    private var wakeOriginScreenLocation: CGPoint?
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
                        return
                    }
                    PointerHoverSession.syncWindowFocusChanged(in: window)
                    if NSApp?.isActive == true {
                        AppPointerShape.reevaluate()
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
        }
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
        hypot(current.x - origin.x, current.y - origin.y) >= wakeMovementThreshold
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
            PointerHoverSession.syncScrollSettled()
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
    func notePointerMoved(atScreenLocation screenLocation: CGPoint? = nil) -> Bool {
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
        wakeOriginScreenLocation = nil
        pointerMoveGeneration &+= 1

        let wasSuppressed = isSuppressedByKeyboardOrController
        let wasScrolling = isScrolling
        debounceTask?.cancel()
        debounceTask = nil
        isScrolling = false
        isSuppressedByKeyboardOrController = false

        let didWakeMenu = MenuHighlightModel.syncAllForPointerMove(wasGloballySuppressed: wasSuppressed)
        if wasSuppressed || wasScrolling {
            recalculateHoverState(
                postNotification: true,
                recheckCards: true,
                recheckMenus: false
            )
        } else if didWakeMenu, NSApp?.isActive == true {
            AppPointerShape.reevaluate()
        }
        return true
    }

    private func recalculateHoverState(
        postNotification: Bool,
        recheckCards: Bool,
        recheckMenus: Bool = false
    ) {
        if recheckCards {
            CardHighlightModel.syncAllForPointerStateChange()
        }
        if recheckMenus {
            MenuHighlightModel.syncAllForPointerStateChange()
        }
        PointerHoverSession.syncScrollSettled()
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
        PointerHoverSession.syncScrollSettled(includeFrozen: isHidden)
        CardHighlightModel.syncAllForPointerStateChange()
        MenuHighlightModel.syncAllForPointerStateChange()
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
        return registeredSessions.values.contains { box in
            guard let session = box.value,
                  session.showsHand,
                  session.probeView?.window === window,
                  state.originSessionIDs.contains(ObjectIdentifier(session))
            else { return false }
            return session.hasActiveHover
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
        if let cueWindow = window as? CueSeekerWindow, !AppPointerShape.manages(cueWindow) {
            cueWindow.lockCursorRectsForPressIfNeeded()
        }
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
        (window as? CueSeekerWindow)?.endPressCursorRectsLockIfNeeded()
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
        if AppPointerShape.manages(window) { AppPointerShape.reset() }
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

    static func syncMenuSessionsPointerMoved(in window: NSWindow, at windowPoint: CGPoint) {
        registeredSessions = registeredSessions.filter { $0.value.value != nil }
        for box in registeredSessions.values {
            guard let session = box.value,
                  !session.isFrozen,
                  !session.isTooltip,
                  session.ignoresLayerFreeze,
                  session.probeView?.window === window,
                  session.hasActiveHover || session.probeLocalPointIfInside(windowPoint) != nil
            else {
                continue
            }
            session.handleStateChanged(atWindowPoint: windowPoint)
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
        for box in registeredSessions.values {
            guard let session = box.value,
                  session.registry === registry || (!session.ignoresLayerFreeze && session.registry == nil)
            else {
                continue
            }
            let frozen = session.ignoresLayerFreeze
                ? registry.isCovered(session.layer)
                : registry.isFrozen(session.layer)
            session.setFrozen(frozen)
        }
    }

    static func resyncHoverForMenuRelay(
        on layer: InterfaceLayer,
        in registry: InterfaceLayerRegistry? = nil
    ) {
        registeredSessions = registeredSessions.filter { $0.value.value != nil }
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
            } else {
                session.handleStateChanged()
            }
        }
    }

    static func broadcastClearHoverForInterfaceSwitch() {
        registeredSessions = registeredSessions.filter { $0.value.value != nil }
        for box in registeredSessions.values {
            box.value?.clearHoverForInterfaceSwitch()
        }
    }

    static func syncScrollSettled(includeFrozen: Bool = false) {
        registeredSessions = registeredSessions.filter { $0.value.value != nil }
        for box in registeredSessions.values {
            guard let session = box.value,
                  includeFrozen || !session.isFrozen,
                  session.probeView?.window != nil || session.hasActiveHover
            else {
                continue
            }
            session.handleStateChanged()
        }
    }

    static func syncWindowFocusChanged(in window: NSWindow? = nil) {
        registeredSessions = registeredSessions.filter { $0.value.value != nil }
        for box in registeredSessions.values {
            guard let session = box.value else {
                continue
            }
            if let window,
               let sessionWindow = session.probeView?.window,
               sessionWindow !== window {
                continue
            }
            session.handleStateChanged()
        }
    }

    static func syncWindowOcclusionPointerMoved(in window: NSWindow, at windowPoint: CGPoint) {
        registeredSessions = registeredSessions.filter { $0.value.value != nil }
        for box in registeredSessions.values {
            guard let session = box.value, !session.isFrozen, session.probeView?.window === window,
                  session.hasActiveHover || session.probeLocalPointIfInside(windowPoint) != nil
            else { continue }
            session.handleStateChanged(atWindowPoint: windowPoint)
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
        let id = self.id
        let showsHand = self.showsHand
        let key = ObjectIdentifier(self)
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                Self.registeredSessions.removeValue(forKey: key)
                Self.activeHoverSessions.removeValue(forKey: key)
                if showsHand {
                    AppPointerShape.noteCardHover(
                        false,
                        id: id.uuidString,
                        showsHand: true,
                        followsPointer: false
                    )
                }
            }
        } else {
            Task { @MainActor in
                Self.registeredSessions.removeValue(forKey: key)
                Self.activeHoverSessions.removeValue(forKey: key)
                if showsHand {
                    AppPointerShape.noteCardHover(
                        false,
                        id: id.uuidString,
                        showsHand: true,
                        followsPointer: false
                    )
                }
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

    private func syncPointerHandShape(_ isHovered: Bool, followsPointer: Bool) {
        guard showsHand else {
            return
        }
        AppPointerShape.noteCardHover(
            isHovered,
            id: id.uuidString,
            showsHand: true,
            followsPointer: followsPointer
        )
    }

    func clearPointerHandShape() {
        guard showsHand else {
            return
        }
        AppPointerShape.noteCardHover(
            false,
            id: id.uuidString,
            showsHand: true,
            followsPointer: false
        )
    }

    func handleProbeBoundsChanged() {
        guard hasActiveHover else { return }
        handleStateChanged()
    }

    func scheduleBoundsChangedSyncIfNeeded() {
        guard hasActiveHover else { return }
        lastSyncedWindowRect = currentVisibleWindowRect()
        guard !isBoundsSyncScheduled else { return }
        isBoundsSyncScheduled = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isBoundsSyncScheduled = false
            guard self.hasActiveHover else { return }
            self.lastSyncedWindowRect = self.currentVisibleWindowRect()
            self.handleProbeBoundsChanged()
            if self.hasActiveHover { self.onBoundsChanged?() }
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
        if isFrozen {
            clearPointerHandShape()
        }
        if !isFrozen, (tracksLocation || wasFrozen || gate.hasActiveHover) {
            let hadActiveHover = gate.hasActiveHover
            let scrollState = PointerHoverScrollState.shared
            let isCursorHidden = AppCursorVisibility.isCursorHidden
            let sample = currentPointerSampleInView()
            if sample != .unavailable {
                let nextValue: PointerHoverValue = switch sample {
                case .inside(let localPoint):
                    tracksLocation ? .located(localPoint) : .hovered
                case .outside, .unavailable:
                    .outside
                }
                let isInside = nextValue.isHovered
                if !tracksLocation {
                    (probeView as? PointerHoverProbeView)?.setAssumesMouseInside(isInside)
                    if !scrollState.isSuppressedByKeyboardOrController {
                        let canFollowPointer = !scrollState.isScrolling && !isCursorHidden
                        syncPointerHandShape(isInside, followsPointer: canFollowPointer)
                    }
                }
                let delivered = gate.report(
                    nextValue,
                    isFrozen: false,
                    isScrolling: scrollState.isScrolling,
                    isCursorHidden: isCursorHidden,
                    isSuppressedByKeyboard: scrollState.isSuppressedByKeyboardOrController
                )
                syncActiveHoverTracking()
                if let delivered {
                    emitDelivery(delivered)
                } else if tracksLocation,
                          isInside,
                          wasFrozen,
                          !scrollState.isScrolling,
                          !isCursorHidden,
                          !scrollState.isSuppressedByKeyboardOrController {
                    emitDelivery(nextValue)
                } else if hadActiveHover, !isInside {
                    emitDelivery(.outside)
                }
                return
            }
        }
        guard wasFrozen != isFrozen else {
            return
        }
        handleStateChanged()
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

    private func deliverEvaluatedHover(
        _ value: PointerHoverValue,
        isFrozen: Bool,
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
        if let delivered { emitDelivery(delivered) }
    }

    func report(_ value: PointerHoverValue, atWindowPoint windowPoint: CGPoint? = nil) {
        let resolvedPoint = windowPoint ?? probeView?.window?.mouseLocationOutsideOfEventStream
        guard let pressFiltered = resolvePressFilteredValue(candidate: value, windowPoint: resolvedPoint) else { return }
        let effectiveValue: PointerHoverValue =
            pressFiltered.isHovered && !isWindowPointOccluded(resolvedPoint) ? pressFiltered : .outside
        if !tracksLocation, !effectiveValue.isHovered, let probe = probeView as? PointerHoverProbeView {
            probe.setAssumesMouseInside(false)
        }
        let scrollState = PointerHoverScrollState.shared
        let isCursorHidden = AppCursorVisibility.isCursorHidden
        if !tracksLocation, !isFrozen, !scrollState.isSuppressedByKeyboardOrController {
            syncPointerHandShape(effectiveValue.isHovered, followsPointer: !scrollState.isScrolling && !isCursorHidden)
        }
        deliverEvaluatedHover(
            effectiveValue,
            isFrozen: isFrozen,
            isScrolling: scrollState.isScrolling,
            isCursorHidden: isCursorHidden,
            isSuppressedByKeyboard: scrollState.isSuppressedByKeyboardOrController
        )
    }

    func handleWindowMouseMoved(locationInWindow: CGPoint) {
        guard probeView?.window != nil,
              !isWindowPointOccluded(locationInWindow),
              let localPoint = probeLocalPointIfInside(locationInWindow)
        else {
            report(.outside)
            return
        }
        report(.located(localPoint), atWindowPoint: locationInWindow)
    }

    func handleStateChanged(atWindowPoint explicitWindowPoint: CGPoint? = nil) {
        if isTooltip, !isFrozen, let window = probeView?.window, Self.hasActivePress(in: window) { return }
        let scrollState = PointerHoverScrollState.shared
        let isCursorHidden = AppCursorVisibility.isCursorHidden
        if !isFrozen,
           !scrollState.isScrolling,
           !isCursorHidden,
           !scrollState.isSuppressedByKeyboardOrController {
            let windowPoint = explicitWindowPoint ?? probeView?.window?.mouseLocationOutsideOfEventStream
            let sample = currentPointerSampleInView(atWindowPoint: windowPoint)
            if sample != .unavailable {
                let rawValue: PointerHoverValue = switch sample {
                case .inside(let localPoint): tracksLocation ? .located(localPoint) : .hovered
                case .outside, .unavailable: .outside
                }
                guard let nextValue = resolvePressFilteredValue(candidate: rawValue, windowPoint: windowPoint) else { return }
                if nextValue != .outside || !tracksLocation || gate.hasActiveHover {
                    if !tracksLocation {
                        (probeView as? PointerHoverProbeView)?.setAssumesMouseInside(nextValue.isHovered)
                        syncPointerHandShape(nextValue.isHovered, followsPointer: true)
                    }
                    deliverEvaluatedHover(nextValue, isFrozen: false, isScrolling: false, isCursorHidden: false, isSuppressedByKeyboard: false)
                    return
                }
            }
        }
        let delivered = gate.freezeChanged(
            isFrozen: isFrozen,
            isScrolling: scrollState.isScrolling,
            isCursorHidden: isCursorHidden,
            isSuppressedByKeyboard: scrollState.isSuppressedByKeyboardOrController
        )
        if !tracksLocation {
            if isFrozen || scrollState.isSuppressedByKeyboardOrController || isCursorHidden {
                syncPointerHandShape(false, followsPointer: !isFrozen && !isCursorHidden)
            } else if let delivered, !scrollState.isScrolling {
                syncPointerHandShape(delivered.isHovered, followsPointer: true)
            }
        }
        syncActiveHoverTracking()
        if let delivered {
            emitDelivery(delivered)
        }
    }

    func clearHoverForInterfaceSwitch() {
        clearPointerHandShape()
        if !tracksLocation, let probe = probeView as? PointerHoverProbeView {
            probe.setAssumesMouseInside(false)
        }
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
        if let probe = probeView as? PointerHoverProbeView {
            probe.setAssumesMouseInside(false)
        }
        let hadDeliveredHover = !tracksLocation && gate.deliveredIsHovered
        gate = PointerHoverGate()
        unregisterActiveHoverTracking()
        if hadDeliveredHover {
            action?(false)
        }
    }

    func unregisterActiveHoverTracking() {
        clearPointerHandShape()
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
        guard NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0) == window.windowNumber else {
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

final class PointerHoverProbeView: NSView {
    weak var session: PointerHoverSession?
    private(set) var assumesMouseInside = false
    var tracksLocation = false {
        didSet {
            if oldValue != tracksLocation {
                updateTrackingAreas()
            }
        }
    }

    func setAssumesMouseInside(_ value: Bool) {
        guard assumesMouseInside != value else {
            return
        }
        assumesMouseInside = value
        updateTrackingAreas()
    }

    override var isFlipped: Bool {
        true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func setFrameSize(_ newSize: NSSize) {
        let oldSize = frame.size
        super.setFrameSize(newSize)
        if oldSize != newSize { session?.scheduleBoundsChangedSyncIfNeeded() }
    }

    override func setFrameOrigin(_ newOrigin: NSPoint) {
        let oldOrigin = frame.origin
        super.setFrameOrigin(newOrigin)
        if oldOrigin != newOrigin { session?.scheduleBoundsChangedSyncIfNeeded() }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        var options: NSTrackingArea.Options = [.mouseEnteredAndExited, .activeAlways, .inVisibleRect]
        if tracksLocation || session?.windowHitRect != nil {
            options.insert(.mouseMoved)
        }
        if assumesMouseInside {
            options.insert(.assumeInside)
        }
        addTrackingArea(NSTrackingArea(rect: .zero, options: options, owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) {
        reportTrackingPointer(locationInWindow: event.locationInWindow)
    }

    override func mouseMoved(with event: NSEvent) {
        guard tracksLocation || session?.windowHitRect != nil else { return }
        reportTrackingPointer(locationInWindow: event.locationInWindow)
    }

    override func mouseExited(with event: NSEvent) {
        setAssumesMouseInside(false)
        session?.report(.outside)
    }

    private func reportTrackingPointer(locationInWindow: CGPoint) {
        if tracksLocation {
            session?.handleWindowMouseMoved(locationInWindow: locationInWindow)
            return
        }
        let inside = (session?.windowHitRect?()?.contains(locationInWindow) ?? true)
            && session?.isWindowPointOccluded(locationInWindow) != true
        setAssumesMouseInside(inside)
        session?.report(inside ? .hovered : .outside, atWindowPoint: locationInWindow)
    }
}

private struct PointerHoverProbe: NSViewRepresentable {
    let session: PointerHoverSession
    var tracksLocation = false

    func makeNSView(context: Context) -> PointerHoverProbeView {
        let view = PointerHoverProbeView()
        view.session = session
        view.tracksLocation = tracksLocation
        session.probeView = view
        return view
    }

    func updateNSView(_ nsView: PointerHoverProbeView, context: Context) {
        nsView.session = session
        nsView.tracksLocation = tracksLocation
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
            .background(PointerHoverProbe(session: session, tracksLocation: tracksLocation))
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
                if !newShowsHand {
                    session.clearPointerHandShape()
                }
                session.showsHand = newShowsHand
            }
            .onDisappear {
                session.handleViewDisappeared()
            }
    }
}
