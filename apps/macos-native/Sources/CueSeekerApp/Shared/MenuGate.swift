import AppKit
import SwiftUI

/// The one implementation of menu event handling.
///
/// Every open menu registers here as a client, and the gate owns the whole of
/// what an open menu does to the App: the event monitor, arrow keys, Enter and
/// Esc, the outside press (through `MenuOutsidePress`), the wheel, and the
/// barrier that keeps everything else from reaching the interface underneath
/// (through `MenuInputBarrier`). A menu covered by a higher layer — the
/// registry answers — stays on screen and takes no input. Clients only describe
/// their menu: which layer owns it, which menu it is, where it is, what its
/// keys do, and how it dismisses.
///
/// Clients are processed in the order their menus opened, each seeing the
/// event only if the ones before it passed it on — the same contract the
/// separate `NSEvent` monitors had, collapsed into one implementation.
@MainActor
final class MenuGate {
    static let tabKeyCode: UInt16 = 48
    static let shiftTabKeyCode: UInt16 = 0xFE30

    /// The menus the design names, and the only things it lets them differ in:
    /// whether the playback key owner also offers it keys, whether its surface
    /// scrolls, and whether it keeps the text selection. A caller states which
    /// menu it is opening and nothing else, so a menu added later cannot
    /// quietly invent a modality of its own.
    enum Kind {
        case tableRowMenu
        case cardMenu
        case selectedTextMenu
        case playerSpeedMenu
        case playerSubtitleMenu
        case playerMoreMenu
        case excerptDestinationMenu
        case coverSummaryDescriptionPopover
        case colorPicker

        /// Whether the menu surface spends the wheel itself. When it does not,
        /// the gate spends a wheel over the menu so nothing moves underneath
        /// it.
        var takesWheel: Bool {
            switch self {
            case .tableRowMenu, .selectedTextMenu, .excerptDestinationMenu, .playerSubtitleMenu, .playerMoreMenu, .coverSummaryDescriptionPopover:
                true
            case .cardMenu, .playerSpeedMenu, .colorPicker:
                false
            }
        }

        /// Whether the playback key owner offers this menu keys through
        /// `routeKey`, and spends the keys no open menu takes. Keyboard keys
        /// reach that owner only after the gate's monitor — a local monitor
        /// installed later runs first, so the gate sees a key before the
        /// App-wide playback monitor does — but a game controller's input
        /// never passes a monitor at all; the router is what lets it drive a
        /// menu, and the owner's block is what keeps it from the functions
        /// underneath.
        var receivesKeysFromRouter: Bool {
            self != .tableRowMenu && self != .colorPicker
        }

        /// 选中文字菜单 hangs off the very selection it would clear, so it is
        /// the one menu that keeps the selection and clears it on the way out
        /// instead.
        var clearsTextSelection: Bool {
            self != .selectedTextMenu
        }
    }

    struct Client {
        let owner: InterfaceLayer
        let kind: Kind
        /// The window the menu lives in. While unknown, a press counts as
        /// this window's, so a menu can never become impossible to close.
        var window: () -> NSWindow?
        let isPointerOnMenu: (NSEvent) -> Bool
        /// A press here is left to the control that toggles the menu (the
        /// speed button), so the toggle does not run twice.
        var isPointerOnAnchorControl: ((NSEvent) -> Bool)?
        /// Where the pointer is, on every move in this window. The barrier
        /// spends the moves that land outside the menu, and AppKit only works
        /// out that a pointer left a tracking area while it is delivering
        /// them — so a menu that waits to be told it was left is never told.
        /// The gate already has the answer for its own decision; this hands
        /// it over. Tracking-area crossings and cursor updates are not moves:
        /// AppKit also sends them when a view appears under a pointer that
        /// stands still, and they would say the pointer went somewhere.
        var notePointer: ((NSEvent) -> Void)?
        /// Returns whether the key was spent on the menu.
        let handleKey: (_ keyCode: UInt16, _ isRepeat: Bool) -> Bool
        /// forwarding: the press closed the menu and travels on, so whatever
        /// it lands on can open its own menu in the same press.
        let dismiss: (_ forwarding: Bool) -> Void
    }

    /// Held by a menu owner while its menu is open. Releasing it — on
    /// dismissal, or by the owner being torn down with the menu open —
    /// removes the client and its registry entry, so no teardown path can
    /// leave a menu registered.
    final class Session {
        nonisolated(unsafe) private weak var gate: MenuGate?
        private let id: UUID
        // Held so the menu stays registered exactly as long as the session is
        // open: released on close, or with the session itself.
        private var registration: InterfaceLayerRegistry.OpenMenuToken?

        fileprivate init(
            gate: MenuGate,
            id: UUID,
            registration: InterfaceLayerRegistry.OpenMenuToken?
        ) {
            self.gate = gate
            self.id = id
            self.registration = registration
        }

        @MainActor
        func close() {
            gate?.close(id: id)
            registration = nil
        }

        deinit {
            // Menu owners live on the main actor, so the session is released
            // there too.
            let gate = gate
            let id = id
            MainActor.assumeIsolated {
                gate?.close(id: id)
            }
        }
    }

    enum ActiveDragKind: Equatable {
        case menuItem
        case menuScrollbar
        case anchorControl
        case descriptionPopover
        case colorPicker
    }

    private unowned let interfaceLayers: InterfaceLayerRegistry
    private var clients: [(id: UUID, client: Client)] = []
    nonisolated(unsafe) private var eventMonitor: Any?
    nonisolated(unsafe) private var lifecycleObserverTokens: [NSObjectProtocol] = []
    /// Which kind of drag is active from a left mouse down on an uncovered menu
    /// or its open anchor control until all buttons release or focus resigns.
    private var activeDragKind: ActiveDragKind?

    var isTrackingMenuItemDrag: Bool {
        activeDragKind == .menuItem
    }

    private var isTrackingActiveDrag: Bool {
        activeDragKind != nil
    }

    init(interfaceLayers: InterfaceLayerRegistry) {
        self.interfaceLayers = interfaceLayers
    }

    deinit {
        for token in lifecycleObserverTokens {
            NotificationCenter.default.removeObserver(token)
        }
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
        }
    }

    func isOpen(_ kind: Kind) -> Bool {
        clients.contains { $0.client.kind == kind }
    }

    func open(_ client: Client) -> Session {
        let id = UUID()
        let isFirstMenu = clients.isEmpty
        clients.append((id: id, client: client))
        installMonitorIfNeeded()
        let session = Session(
            gate: self,
            id: id,
            registration: interfaceLayers.registerOpenMenu(
                ownedBy: client.owner
            )
        )
        if isFirstMenu {
            let targetWindow = client.window() ?? CueSeekerWindow.activeKeyWindow
            applyBarrier(to: targetWindow)
        }
        if client.kind.clearsTextSelection {
            NotificationCenter.default.post(
                name: .cueSeekerClearTextSelection,
                object: nil
            )
        }
        DebugInteractionLatencyProbe.recordMenuGateOpen(
            kind: String(describing: client.kind),
            owner: String(describing: client.owner)
        )
        return session
    }

    private func close(id: UUID) {
        let targetWindow = clients.first(where: { $0.id == id })?.client.window()
        clients.removeAll { $0.id == id }
        activeDragKind = nil
        if clients.isEmpty {
            removeMonitor()
            AppPointerShape.reevaluate(in: targetWindow)
        }
        DebugInteractionLatencyProbe.clearActiveMenuContext()
    }

    /// Everything an open menu switches off in its window, applied once.
    ///
    /// The pointer goes back to the arrow: `AppPointerShape` owns the shape
    /// and ignores movement while a menu owns input. The keyboard is nobody's:
    /// the focus is cancelled, and `CueSeekerMainWindow` refuses to hand it
    /// back while a menu is open, so a field cannot take it again on its own.
    private func applyBarrier(to window: NSWindow?) {
        AppPointerShape.reset(in: window)
        window?.makeFirstResponder(nil)
    }

    /// Whether an open menu bans scrolling where it can still be seen.
    ///
    /// 菜单模态 6 — any open menu bans scrolling for the whole window — is
    /// applied here for every surface that takes the wheel from an `NSEvent`
    /// monitor of its own. A monitor never sees hit testing, and one installed
    /// before the gate's sees the wheel before the gate can spend it, so such a
    /// surface has to ask the gate to stand aside instead. The question is
    /// about menus, not about who opened them: a reel that only recognised its
    /// own menu kept scrolling under the footer's.
    var bansScrolling: Bool {
        clients.contains { entry in
            !interfaceLayers.isMenuCovered(ownedBy: entry.client.owner)
        }
    }

    var hasOpenUncoveredMenu: Bool {
        bansScrolling
    }

    var isOnlyUncoveredMenuColorPicker: Bool {
        let uncovered = clients.filter {
            !interfaceLayers.isMenuCovered(ownedBy: $0.client.owner)
        }
        return !uncovered.isEmpty && uncovered.allSatisfy { $0.client.kind == .colorPicker }
    }

    /// Keys the playback key owner offers the open menus before seeking,
    /// volume, cue navigation and Command Panel navigation see them. Returns
    /// whether a menu spent the key.
    func routeKey(_ keyCode: UInt16, isRepeat: Bool) -> Bool {
        for (_, client) in clients {
            guard client.kind.receivesKeysFromRouter,
                  !interfaceLayers.isMenuCovered(ownedBy: client.owner)
            else {
                continue
            }
            if client.handleKey(keyCode, isRepeat) {
                return true
            }
        }
        return false
    }

    /// Routes game controller inputs to any uncovered open menu (including
    /// Workbench table row menus).
    func routeControllerKey(_ keyCode: UInt16, isRepeat: Bool) -> Bool {
        for (_, client) in clients {
            guard !interfaceLayers.isMenuCovered(ownedBy: client.owner) else {
                continue
            }
            if client.handleKey(keyCode, isRepeat) {
                return true
            }
        }
        return false
    }

    private func installMonitorIfNeeded() {
        installLifecycleObserversIfNeeded()
        guard eventMonitor == nil else {
            return
        }
        eventMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [
                .keyDown,
                .leftMouseDown, .rightMouseDown, .otherMouseDown,
                .leftMouseUp, .rightMouseUp, .otherMouseUp,
                .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
                .mouseMoved, .mouseEntered, .mouseExited, .cursorUpdate,
                .scrollWheel,
            ]
        ) { [weak self] event in
            var routed: NSEvent? = event
            MainActor.assumeIsolated {
                routed = self?.route(event)
            }
            return routed
        }
    }

    private func removeMonitor() {
        removeLifecycleObservers()
        guard let eventMonitor else {
            return
        }
        NSEvent.removeMonitor(eventMonitor)
        self.eventMonitor = nil
    }

    private func installLifecycleObserversIfNeeded() {
        guard lifecycleObserverTokens.isEmpty else { return }
        let center = NotificationCenter.default
        for name in [
            NSApplication.didResignActiveNotification,
            NSWindow.didResignKeyNotification,
            NSWindow.willCloseNotification,
        ] {
            lifecycleObserverTokens.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                MainActor.assumeIsolated {
                    guard let self, self.activeDragKind != nil else { return }
                    let window = notification.object as? NSWindow
                    if name == NSApplication.didResignActiveNotification || window == nil
                        || self.clients.contains(where: { $0.client.window() == nil || $0.client.window() === window }) {
                        self.activeDragKind = nil
                    }
                }
            })
        }
    }

    private func removeLifecycleObservers() {
        lifecycleObserverTokens.forEach(NotificationCenter.default.removeObserver)
        lifecycleObserverTokens.removeAll()
    }

    func route(_ event: NSEvent) -> NSEvent? {
        noteDragTrackingBeforeRouting(event)
        var routed: NSEvent? = event
        for (_, client) in clients {
            guard let current = routed else {
                break
            }
            routed = route(current, to: client)
        }
        noteDragTrackingAfterRouting(event)
        return routed
    }

    private func noteDragTrackingBeforeRouting(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            guard (NSEvent.pressedMouseButtons & ~1) == 0 else {
                activeDragKind = nil
                return
            }
            for entry in clients {
                let client = entry.client
                let menuWindow = client.window() ?? event.window
                guard !interfaceLayers.isMenuCovered(ownedBy: client.owner),
                      event.window != nil,
                      !MenuOutsidePress.isFromAnotherWindow(event, menuWindow: menuWindow)
                else {
                    continue
                }
                if client.isPointerOnMenu(event) {
                    if client.kind == .coverSummaryDescriptionPopover {
                        activeDragKind = .descriptionPopover
                    } else if client.kind == .colorPicker {
                        activeDragKind = .colorPicker
                    } else if Self.isPointerOnMenuScrollbar(in: menuWindow, at: event.locationInWindow) {
                        activeDragKind = .menuScrollbar
                    } else {
                        activeDragKind = .menuItem
                    }
                    return
                }
                if client.isPointerOnAnchorControl?(event) == true {
                    activeDragKind = .anchorControl
                    return
                }
            }
            activeDragKind = nil
        case .rightMouseDown, .otherMouseDown:
            activeDragKind = nil
        default:
            break
        }
    }

    private func noteDragTrackingAfterRouting(_ event: NSEvent) {
        switch event.type {
        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            activeDragKind = nil
        default:
            break
        }
    }

    private static func isPointerOnMenuScrollbar(
        in window: NSWindow?,
        at windowPoint: CGPoint
    ) -> Bool {
        guard let contentView = window?.contentView else {
            return false
        }
        let hitPoint = contentView.superview?.convert(windowPoint, from: nil) ?? windowPoint
        var current = contentView.hitTest(hitPoint)
        while let view = current {
            if view is TableScrollbarOverlayView || view is NSScroller {
                return true
            }
            current = view.superview
        }
        return false
    }

    private func route(_ event: NSEvent, to client: Client) -> NSEvent? {
        // A covered menu stays on screen and takes no input; the layer above
        // it owns the event.
        guard !interfaceLayers.isMenuCovered(ownedBy: client.owner) else {
            return event
        }

        let menuWindow = client.window() ?? event.window
        let isFromAnotherWindow = MenuOutsidePress.isFromAnotherWindow(
            event,
            menuWindow: menuWindow
        )

        switch event.type {
        case .keyDown:
            if client.kind == .colorPicker {
                if isFromAnotherWindow
                    || event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command)
                {
                    return event
                }
                let responder = menuWindow?.firstResponder
                let hasFocusedInput = (responder as? NSTextView)?.isEditable == true
                    || responder is NSTextField
                if hasFocusedInput
                    || [Self.tabKeyCode, 53, 49, 36, 76].contains(event.keyCode)
                {
                    return event
                }
                TooltipCenter.shared.dismissFromUserInteraction()
                return nil
            }
            let effectiveKeyCode: UInt16
            if event.keyCode == Self.tabKeyCode,
               event.modifierFlags
                   .intersection(.deviceIndependentFlagsMask)
                   .contains(.shift) {
                effectiveKeyCode = Self.shiftTabKeyCode
            } else {
                effectiveKeyCode = event.keyCode
            }
            if !isFromAnotherWindow,
               client.handleKey(effectiveKeyCode, event.isARepeat) {
                TooltipCenter.shared.dismissFromUserInteraction()
                return nil
            }
            let passes = MenuInputBarrier.passesKey(
                isFromAnotherWindow: isFromAnotherWindow,
                isShortcut: event.modifierFlags
                    .intersection(.deviceIndependentFlagsMask)
                    .contains(.command)
            )
            if !passes {
                TooltipCenter.shared.dismissFromUserInteraction()
            }
            return passes ? event : nil

        case .scrollWheel:
            guard !isFromAnotherWindow else {
                return event
            }
            if client.isPointerOnMenu(event) {
                // The menu is the one surface that may still scroll; a menu
                // that cannot scroll spends the wheel so nothing moves
                // underneath it.
                return client.kind.takesWheel ? event : nil
            }
            // 菜单模态 6: the rest of the window does not scroll.
            return nil

        case .leftMouseDown, .rightMouseDown:
            if !isFromAnotherWindow {
                MenuHighlightModel.broadcastMouseDown()
            }
            switch MenuOutsidePress.decide(
                event,
                menuWindow: menuWindow,
                isPointerOnMenu: { client.isPointerOnMenu(event) }
            ) {
            case .leaveToOtherWindow, .leaveToMenu:
                return event
            case .consumeOnMenu:
                if !isFromAnotherWindow, client.kind == .colorPicker {
                    (menuWindow as? CueSeekerWindow)?.onMouseDownClearAccessibility?()
                }
                return nil
            case .dismissAndForward:
                client.dismiss(true)
                return event
            case .dismissAndConsume:
                if client.isPointerOnAnchorControl?(event) == true {
                    return event
                }
                client.dismiss(false)
                return nil
            }

        case .otherMouseDown, .leftMouseUp, .rightMouseUp, .otherMouseUp:
            // The middle press never closes a menu, and a release belongs to
            // the press it completes. Outside the menu both are spent.
            return MenuInputBarrier.passesNonDismissingButton(
                isFromAnotherWindow: isFromAnotherWindow,
                isPointerOnMenu: client.isPointerOnMenu(event),
                isPointerOnAnchorControl:
                    client.isPointerOnAnchorControl?(event) == true,
                isTrackingActiveDrag: isTrackingActiveDrag
            ) ? event : nil

        default:
            // Pointer motion, tracking area crossings, cursor updates and
            // drags.
            var pointerDidWake = true
            if !isFromAnotherWindow {
                if event.type == .mouseMoved || event.type == .leftMouseDragged {
                    pointerDidWake = PointerHoverScrollState.shared.notePointerMoved(
                        atScreenLocation: NSEvent.mouseLocation
                    )
                } else if event.type == .rightMouseDragged {
                    PointerHoverScrollState.shared.notePointerMoved()
                }
            }
            let isPointerOnMenu = client.isPointerOnMenu(event)
            let isSuppressedPointerMotion =
                (event.type == .mouseMoved || event.type == .leftMouseDragged) && !pointerDidWake
            let allowsNotePointer: Bool = switch event.type {
            case .leftMouseDragged:
                activeDragKind == .menuItem
            case .rightMouseDragged, .otherMouseDragged, .mouseEntered, .mouseExited, .cursorUpdate:
                false
            default:
                true
            }
            if !isFromAnotherWindow,
               !isSuppressedPointerMotion,
               allowsNotePointer
            {
                // Another window's event carries that window's coordinates,
                // which say nothing about where this menu is.
                client.notePointer?(event)
                if client.kind != .coverSummaryDescriptionPopover,
                   let menuWindow
                {
                    PointerHoverSession.evaluateWindow(
                        menuWindow,
                        atWindowPoint: event.locationInWindow,
                        menuOnly: true
                    )
                }
            }
            let passes = MenuInputBarrier.passesPointerTracking(
                isTrackingAreaCrossing: event.type == .mouseEntered
                    || event.type == .mouseExited,
                isFromAnotherWindow: isFromAnotherWindow,
                isPointerOnMenu: isPointerOnMenu,
                isTrackingActiveDrag: isTrackingActiveDrag
            )
            if !isFromAnotherWindow,
               (client.kind == .coverSummaryDescriptionPopover && activeDragKind != .descriptionPopover)
                || (client.kind == .colorPicker && activeDragKind != .colorPicker),
               event.type == .mouseMoved
                || event.type == .leftMouseDragged
                || event.type == .rightMouseDragged,
               !passes
            {
                AppPointerShape.reset(in: menuWindow)
            }
            return passes ? event : nil
        }
    }
}

/// Registers one open menu with the gate for a SwiftUI-hosted menu, keeping
/// the client's geometry and closures fresh across renders the way the old
/// monitor views kept theirs. Mount it exactly while the menu is open.
///
/// `menuFrame` and `anchorFrame` are in this view's own top-left-down
/// coordinate space, so place it over the same area the frames are measured
/// in. The hosting window and the pointer hit tests are supplied by this
/// view.
struct MenuGateClientView: NSViewRepresentable {
    let gate: MenuGate?
    let owner: InterfaceLayer
    let kind: MenuGate.Kind
    let menuFrame: CGRect
    /// The open submenu, which counts as part of the menu.
    var submenuFrame: CGRect?
    var anchorFrame: CGRect?
    /// Where the pointer is, in this view's space, on every move.
    var notePointer: ((CGPoint) -> Void)?
    var handleKey: (_ keyCode: UInt16, _ isRepeat: Bool) -> Bool = { _, _ in
        false
    }
    let dismiss: (_ forwarding: Bool) -> Void

    func makeNSView(context _: Context) -> ClientView {
        ClientView()
    }

    func updateNSView(_ nsView: ClientView, context _: Context) {
        nsView.update(gate: gate, representable: self)
    }

    static func dismantleNSView(_ nsView: ClientView, coordinator _: ()) {
        nsView.closeSession()
    }

    final class ClientView: NSView {
        private var session: MenuGate.Session?
        private var isDismissed = false
        private(set) var menuFrame = CGRect.zero
        private var submenuFrame: CGRect?
        private var anchorFrame: CGRect?
        private var notePointer: ((CGPoint) -> Void)?
        private var handleKey: (UInt16, Bool) -> Bool = { _, _ in false }
        private var dismiss: (Bool) -> Void = { _ in }

        override var isFlipped: Bool {
            true
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window, session != nil {
                window.makeFirstResponder(nil)
            }
        }

        fileprivate func update(
            gate: MenuGate?,
            representable: MenuGateClientView
        ) {
            if isDismissed, menuFrame != representable.menuFrame {
                isDismissed = false
            }
            menuFrame = representable.menuFrame
            submenuFrame = representable.submenuFrame
            anchorFrame = representable.anchorFrame
            notePointer = representable.notePointer
            handleKey = representable.handleKey
            dismiss = representable.dismiss
            guard session == nil, !isDismissed else {
                return
            }
            session = gate?.open(
                MenuGate.Client(
                    owner: representable.owner,
                    kind: representable.kind,
                    window: { [weak self] in self?.window },
                    isPointerOnMenu: { [weak self] event in
                        guard let self else {
                            return false
                        }
                        let point = self.convert(event.locationInWindow, from: nil)
                        return self.menuFrame.contains(point)
                            || self.submenuFrame?.contains(point) == true
                    },
                    isPointerOnAnchorControl: { [weak self] event in
                        guard let self, let anchorFrame = self.anchorFrame
                        else {
                            return false
                        }
                        return anchorFrame.contains(
                            self.convert(event.locationInWindow, from: nil)
                        )
                    },
                    notePointer: { [weak self] event in
                        guard let self else {
                            return
                        }
                        self.notePointer?(
                            self.convert(event.locationInWindow, from: nil)
                        )
                    },
                    handleKey: { [weak self] keyCode, isRepeat in
                        self?.handleKey(keyCode, isRepeat) ?? false
                    },
                    dismiss: { [weak self] forwarding in
                        self?.isDismissed = true
                        self?.closeSession()
                        self?.dismiss(forwarding)
                    }
                )
            )
        }

        func closeSession() {
            session?.close()
            session = nil
        }
    }
}

// MARK: - Outside Press & Input Barrier

/// What an open menu does with a mouse press that did not land on it.
///
/// One answer for every menu in the App, so a press means the same thing
/// wherever it lands. A press that belongs to another window is none of the
/// menu's business. Within the menu's own window the left button is spent
/// closing the menu, and the right button closes it and travels on, so whatever
/// it lands on can open its own menu in the same press — the way macOS hands a
/// right-click from one menu straight to the next.
///
/// An event with no window of its own — the system menu bar is the one that
/// matters here — is treated as the menu's own surface, because the reader is
/// still working inside this app.
enum MenuOutsidePress {
    enum Decision {
        /// Another window owns the press. The menu neither closes nor takes it.
        case leaveToOtherWindow
        /// The press is on the menu itself.
        case leaveToMenu
        /// The press is on the menu itself, and the menu spends it without closing.
        case consumeOnMenu
        /// Close the menu; the press is spent doing it.
        case dismissAndConsume
        /// Close the menu and let the press go on.
        case dismissAndForward
    }

    static func isFromAnotherWindow(
        _ event: NSEvent,
        menuWindow: NSWindow?
    ) -> Bool {
        guard let eventWindow = event.window else {
            return false
        }
        return eventWindow !== menuWindow
    }

    static func decide(
        _ event: NSEvent,
        menuWindow: NSWindow?,
        isPointerOnMenu: () -> Bool
    ) -> Decision {
        if let eventWindow = event.window {
            guard eventWindow === menuWindow else {
                return .leaveToOtherWindow
            }
            if isPointerOnMenu() {
                return event.type == .rightMouseDown
                    ? .consumeOnMenu
                    : .leaveToMenu
            }
        }
        return event.type == .rightMouseDown
            ? .dismissAndForward
            : .dismissAndConsume
    }
}

/// What still reaches the interface while a menu is open.
///
/// The modality used to be a sum of promises: the gate forwarded the four event
/// types it knew about, and every surface underneath was expected to ask, on
/// its own, whether a menu was open before answering the pointer. A surface
/// that forgot — or one written later — answered anyway, which is how a search
/// field kept taking keystrokes and an I-beam kept appearing under an open
/// menu.
///
/// So the question is answered here instead, once, where events enter the App:
/// while a menu is open, everything that did not land on it is spent, and only
/// what the design names as an exception travels on. A control added later
/// cannot opt out of a message it never receives.
///
/// See `docs/human/requirements/20260826-UI-Menu Modality Input Barrier And
/// Focus Cancellation.md`.
enum MenuInputBarrier {
    /// Pointer motion and cursor updates. Only the menu sees them, so nothing
    /// underneath lights up and nothing states a cursor shape of its own — the
    /// arrow set when the menu opened stays.
    ///
    /// A drag that began on the menu keeps its events wherever the pointer
    /// travels, the way dragging a scrollbar thumb past its track does.
    ///
    /// A crossing into or out of a tracking area always travels on, because it
    /// is not input at all: it is how AppKit records which areas the pointer is
    /// inside, and that record is only ever written when the crossing is
    /// delivered. Spending one leaves the window believing the pointer is
    /// somewhere it is not, and AppKit then stops sending that area any motion
    /// — for good, because the correction it is waiting for is the very
    /// crossing it never saw. Leaving the App with a menu open and coming back
    /// with the pointer elsewhere produces exactly one such crossing, which is
    /// how the whole interface stopped answering the pointer and stayed that
    /// way after the menu had closed.
    ///
    /// Nothing underneath lights up from a crossing either: the freeze is what
    /// holds those surfaces still, and every one of them already asks it before
    /// acting.
    ///
    /// See `docs/human/requirements/20260827-Bug-Menu Hover Dies After
    /// Switching Apps.md`.
    static func passesPointerTracking(
        isTrackingAreaCrossing: Bool,
        isFromAnotherWindow: Bool,
        isPointerOnMenu: Bool,
        isTrackingActiveDrag: Bool
    ) -> Bool {
        isTrackingAreaCrossing || isFromAnotherWindow || isPointerOnMenu
            || isTrackingActiveDrag
    }

    /// The button events that must never close the menu: every release, and the
    /// middle press the design leaves alone. Outside the menu they are spent,
    /// so nothing underneath completes a click it never began.
    static func passesNonDismissingButton(
        isFromAnotherWindow: Bool,
        isPointerOnMenu: Bool,
        isPointerOnAnchorControl: Bool,
        isTrackingActiveDrag: Bool
    ) -> Bool {
        isFromAnotherWindow || isPointerOnMenu || isPointerOnAnchorControl
            || isTrackingActiveDrag
    }

    /// A key the open menus did not spend. Shortcuts are unaffected by an open
    /// menu, so they travel on; a plain key stops here rather than reaching
    /// whatever holds focus — and rather than drawing the beep an unhandled key
    /// would earn now that the menu cancelled the focus.
    static func passesKey(
        isFromAnotherWindow: Bool,
        isShortcut: Bool
    ) -> Bool {
        isFromAnotherWindow || isShortcut
    }
}
