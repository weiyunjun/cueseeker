import AppKit
import SwiftUI

/// The one implementation of menu event handling.
///
/// Every open menu registers here as a client, and the gate owns the whole of
/// what an open menu does to its window: arrow keys, Enter and Esc, the outside
/// press (through `MenuOutsidePress`), the wheel, and the barrier that keeps
/// everything else from reaching the interface underneath (through
/// `MenuInputBarrier`). Opening a higher interface layer dismisses menus on
/// lower layers; clients only describe their menu: which layer owns it, which
/// menu it is, where it is, what its keys do, and how it dismisses.
///
/// Clients are processed in the order their menus opened, each seeing the
/// event only if the ones before it passed it on — the same contract the
/// separate `NSEvent` monitors had, collapsed into one implementation.
@MainActor
final class MenuGate {
    static let tabKeyCode: UInt16 = 48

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
        case playbackFooterMoreMenu
        case coverSummaryDescriptionPopover
        case colorPicker

        /// Whether the menu surface spends the wheel itself. When it does not,
        /// the gate spends a wheel over the menu so nothing moves underneath
        /// it.
        var takesWheel: Bool {
            switch self {
            case .cardMenu, .tableRowMenu, .selectedTextMenu, .excerptDestinationMenu,
                 .playbackFooterMoreMenu, .playerSubtitleMenu, .playerMoreMenu,
                 .coverSummaryDescriptionPopover:
                true
            case .playerSpeedMenu, .colorPicker:
                false
            }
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
        let handleKey: (_ keyCode: UInt16, _ modifierFlags: NSEvent.ModifierFlags, _ isRepeat: Bool) -> Bool
        /// Optional handler for menu-specific controller buttons (such as `.west` / `.north`
        /// on Category 1 playback footer menus). Returning `false` or omitting keeps
        /// the button modally blocked.
        var handleControllerButton: ((_ button: ControllerButton, _ isRepeat: Bool) -> Bool)? = nil
        /// Clears accessibility focus on this menu surface when a non-scrollbar
        /// left press or dismissing outside press occurs in its own window.
        var clearAccessibility: (() -> Void)? = nil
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
            let gate = gate
            self.gate = nil
            registration = nil
            gate?.close(id: id)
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

    enum WindowEventOutcome: Equatable {
        case passthrough(menuDragKind: PointerHoverPressState.MenuDragKind? = nil)
        case consumedByDismiss
        case consumed

        var shouldForward: Bool {
            if case .passthrough = self { return true }
            return false
        }
    }

    private struct Entry {
        let id: UUID
        let client: Client
        weak var session: Session?
    }

    private unowned let interfaceLayers: InterfaceLayerRegistry
    private var clients: [Entry] = []

    init(interfaceLayers: InterfaceLayerRegistry) {
        self.interfaceLayers = interfaceLayers
    }

    func isOpen(_ kind: Kind) -> Bool {
        clients.contains { $0.client.kind == kind }
    }

    func activeMenuContainsWindowPoint(
        kind: Kind,
        event: NSEvent,
        in window: NSWindow
    ) -> Bool {
        clients.contains { entry in
            let client = entry.client
            let menuWindow = client.window() ?? window
            return client.kind == kind
                && menuWindow === window
                && !interfaceLayers.isMenuCovered(ownedBy: client.owner)
                && client.isPointerOnMenu(event)
        }
    }

    func open(_ client: Client) -> Session {
        let id = UUID()
        let isFirstMenu = clients.isEmpty
        let session = Session(
            gate: self,
            id: id,
            registration: interfaceLayers.registerOpenMenu(
                ownedBy: client.owner
            )
        )
        clients.append(Entry(id: id, client: client, session: session))
        if isFirstMenu, let targetWindow = client.window() {
            applyBarrier(to: targetWindow)
        }
        DebugInteractionLatencyProbe.recordMenuGateOpen(
            kind: String(describing: client.kind),
            owner: String(describing: client.owner)
        )
        return session
    }

    func dismissOpenMenus(below layer: InterfaceLayer) {
        dismissOpenMenus { $0.owner < layer }
    }

    func dismissAllOpenMenus() {
        dismissOpenMenus { _ in true }
    }

    private func dismissOpenMenus(where predicate: (Client) -> Bool) {
        let targets = clients.filter { predicate($0.client) }
        for entry in targets where clients.contains(where: { $0.id == entry.id }) {
            entry.session?.close()
            close(id: entry.id)
            entry.client.dismiss(false)
        }
    }

    private func close(id: UUID) {
        guard let index = clients.firstIndex(where: { $0.id == id }) else {
            return
        }
        let targetWindow = clients[index].client.window()
        clients.remove(at: index)
        if clients.isEmpty {
            PointerHoverSession.clearMenuDragIfNeeded(in: targetWindow)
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
    func applyBarrier(to window: NSWindow?) {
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
        clients.contains { !interfaceLayers.isMenuCovered(ownedBy: $0.client.owner) }
    }

    var isOnlyUncoveredMenuColorPicker: Bool {
        let uncovered = clients.filter { !interfaceLayers.isMenuCovered(ownedBy: $0.client.owner) }
        return !uncovered.isEmpty && uncovered.allSatisfy { $0.client.kind == .colorPicker }
    }

    /// Whether any uncovered blocking menu (excluding Color Well popovers)
    /// currently owns non-⌘ keyboard input for this window.
    var hasBlockingOpenMenu: Bool {
        clients.contains { $0.client.kind != .colorPicker && !interfaceLayers.isMenuCovered(ownedBy: $0.client.owner) }
    }

    @discardableResult
    private func dispatchMenuKey(
        _ keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags,
        isRepeat: Bool
    ) -> Bool {
        for entry in clients {
            let client = entry.client
            guard client.kind != .colorPicker,
                  !interfaceLayers.isMenuCovered(ownedBy: client.owner)
            else {
                continue
            }
            if client.handleKey(keyCode, modifierFlags, isRepeat) {
                return true
            }
        }
        return false
    }

    /// Routes window keyboard input to any uncovered blocking menu.
    /// Returns `true` when an open menu consumes the key.
    func handleKeyDown(
        keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags,
        isRepeat: Bool
    ) -> Bool {
        guard hasBlockingOpenMenu else {
            return false
        }
        let flags = PlaybackShortcutKey.normalizedModifiers(modifierFlags)
        let handled = dispatchMenuKey(
            keyCode,
            modifierFlags: flags,
            isRepeat: isRepeat
        )
        return handled || !MenuInputBarrier.passesKey(isShortcut: flags.contains(.command))
    }

    /// Routes game controller inputs to any uncovered blocking menu.
    func routeControllerKey(
        _ keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags = [],
        isRepeat: Bool
    ) -> Bool {
        dispatchMenuKey(
            keyCode,
            modifierFlags: modifierFlags,
            isRepeat: isRepeat
        )
    }

    @discardableResult
    private func dispatchControllerButton(
        _ button: ControllerButton,
        isRepeat: Bool
    ) -> Bool {
        for entry in clients {
            let client = entry.client
            guard client.kind != .colorPicker,
                  !interfaceLayers.isMenuCovered(ownedBy: client.owner)
            else {
                continue
            }
            if client.handleControllerButton?(button, isRepeat) == true {
                return true
            }
        }
        return false
    }

    @discardableResult
    func routeControllerInput(_ input: ControllerInput) -> Bool {
        guard hasBlockingOpenMenu else {
            return false
        }
        switch input {
        case .direction(let direction, _, let isRepeat):
            let keyCode: UInt16 = switch direction {
            case .up: 126
            case .down: 125
            case .left: 123
            case .right: 124
            }
            _ = routeControllerKey(keyCode, isRepeat: isRepeat)
            return true

        case .button(let button, let isRepeat):
            switch button {
            case .rightShoulder:
                _ = routeControllerKey(Self.tabKeyCode, isRepeat: isRepeat)
            case .leftShoulder:
                _ = routeControllerKey(Self.tabKeyCode, modifierFlags: [.shift], isRepeat: isRepeat)
            case .south:
                _ = routeControllerKey(36, isRepeat: isRepeat)
            case .east:
                _ = routeControllerKey(53, isRepeat: isRepeat)
            case .west, .north:
                _ = dispatchControllerButton(button, isRepeat: isRepeat)
            default:
                break
            }
            return true
        }
    }

    func routeWindowEvent(
        _ event: NSEvent,
        in window: NSWindow,
        activeMenuDragKind: PointerHoverPressState.MenuDragKind? = nil,
        pointerDidWake: Bool = true,
        pressedButtonsMask: Int = 0
    ) -> WindowEventOutcome {
        guard !clients.isEmpty else { return .passthrough() }
        var shouldForward = true
        for entry in clients {
            let client = entry.client
            let menuWindow = client.window() ?? window
            guard !interfaceLayers.isMenuCovered(ownedBy: client.owner),
                  !MenuOutsidePress.isFromAnotherWindow(event, menuWindow: menuWindow)
            else { continue }
            switch event.type {
            case .scrollWheel:
                // 菜单模态 6: non-scrollable menus and areas outside the menu swallow the wheel.
                return (!client.isPointerOnMenu(event) || !client.kind.takesWheel) ? .consumed : .passthrough()

            case .leftMouseDown, .rightMouseDown:
                let hasSecondaryButtons = (pressedButtonsMask & ~1) != 0
                switch MenuOutsidePress.decide(event, menuWindow: menuWindow, isPointerOnMenu: { client.isPointerOnMenu(event) }) {
                case .leaveToOtherWindow:
                    continue
                case .leaveToMenu:
                    let isScrollbar = Self.isPointerOnMenuScrollbar(in: menuWindow, at: event.locationInWindow)
                    if !isScrollbar {
                        client.clearAccessibility?()
                    }
                    guard !hasSecondaryButtons else { return .passthrough() }
                    let dragKind: PointerHoverPressState.MenuDragKind = switch client.kind {
                    case .coverSummaryDescriptionPopover: .descriptionPopover
                    case .colorPicker: .colorPicker
                    default: isScrollbar ? .menuScrollbar : .menuItem
                    }
                    return .passthrough(menuDragKind: dragKind)
                case .consumeOnMenu:
                    return .consumed
                case .dismissAndForward:
                    client.clearAccessibility?()
                    client.dismiss(true)
                case .dismissAndConsume:
                    client.clearAccessibility?()
                    if client.isPointerOnAnchorControl?(event) == true {
                        return .passthrough(menuDragKind: hasSecondaryButtons ? nil : .anchorControl)
                    }
                    client.dismiss(false)
                    return .consumedByDismiss
                }

            case .otherMouseDown, .leftMouseUp, .rightMouseUp, .otherMouseUp:
                if !MenuInputBarrier.passesNonDismissingButton(
                    isFromAnotherWindow: false,
                    isPointerOnMenu: client.isPointerOnMenu(event),
                    isPointerOnAnchorControl: client.isPointerOnAnchorControl?(event) == true,
                    isTrackingActiveDrag: activeMenuDragKind != nil
                ) {
                    return .consumed
                }

            case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
                 .mouseMoved, .mouseEntered, .mouseExited, .cursorUpdate:
                let isPointerOnMenu = client.isPointerOnMenu(event)
                let isMotionOrDrag = event.type == .mouseMoved || event.type == .leftMouseDragged || event.type == .rightMouseDragged
                let isSuppressedMotion = (event.type == .mouseMoved || event.type == .leftMouseDragged) && !pointerDidWake
                let allowsNotePointer = event.type == .leftMouseDragged ? activeMenuDragKind == .menuItem : event.type == .mouseMoved
                if !isSuppressedMotion, allowsNotePointer {
                    client.notePointer?(event)
                    if client.kind != .coverSummaryDescriptionPopover {
                        PointerHoverSession.evaluateWindow(menuWindow, atWindowPoint: event.locationInWindow, menuOnly: true)
                    }
                }
                let passes = MenuInputBarrier.passesPointerTracking(
                    isTrackingAreaCrossing: event.type == .mouseEntered || event.type == .mouseExited,
                    isFromAnotherWindow: false,
                    isPointerOnMenu: isPointerOnMenu,
                    isTrackingActiveDrag: activeMenuDragKind != nil
                )
                if !passes,
                   isMotionOrDrag,
                   (client.kind == .coverSummaryDescriptionPopover && activeMenuDragKind != .descriptionPopover)
                    || (client.kind == .colorPicker && activeMenuDragKind != .colorPicker)
                {
                    AppPointerShape.reset(in: menuWindow)
                }
                if !passes { shouldForward = false }

            default:
                return .passthrough()
            }
        }
        return shouldForward ? .passthrough() : .consumed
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
    let openID: UUID
    let menuFrame: CGRect
    /// The open submenu, which counts as part of the menu.
    var submenuFrame: CGRect?
    var anchorFrame: CGRect?
    /// Where the pointer is, in this view's space, on every move.
    var notePointer: ((CGPoint) -> Void)?
    var handleKey: (_ keyCode: UInt16, _ modifierFlags: NSEvent.ModifierFlags, _ isRepeat: Bool) -> Bool = { _, _, _ in
        false
    }
    var handleControllerButton: ((_ button: ControllerButton, _ isRepeat: Bool) -> Bool)? = nil
    var clearAccessibility: (() -> Void)? = nil
    let dismiss: (_ forwarding: Bool) -> Void
    var onClientViewReady: ((ClientView) -> Void)? = nil

    func makeNSView(context _: Context) -> ClientView {
        ClientView()
    }

    func updateNSView(_ nsView: ClientView, context _: Context) {
        onClientViewReady?(nsView)
        nsView.update(gate: gate, representable: self)
    }

    static func dismantleNSView(_ nsView: ClientView, coordinator _: ()) {
        nsView.closeSession()
    }

    final class ClientView: NSView {
        private weak var gate: MenuGate?
        private var session: MenuGate.Session?
        private var didApplyBarrier = false
        private var currentOpenID: UUID?
        private var isDismissed = false
        private(set) var menuFrame = CGRect.zero
        private var submenuFrame: CGRect?
        private var anchorFrame: CGRect?
        private var notePointer: ((CGPoint) -> Void)?
        private var handleKey: (UInt16, NSEvent.ModifierFlags, Bool) -> Bool = { _, _, _ in false }
        private var handleControllerButton: ((ControllerButton, Bool) -> Bool)?
        private var clearAccessibility: (() -> Void)?
        private var dismiss: (Bool) -> Void = { _ in }

        override var isFlipped: Bool {
            true
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window, session != nil, !didApplyBarrier {
                gate?.applyBarrier(to: window)
                didApplyBarrier = true
            }
        }

        fileprivate func update(
            gate: MenuGate?,
            representable: MenuGateClientView
        ) {
            self.gate = gate
            if currentOpenID != representable.openID {
                currentOpenID = representable.openID
                isDismissed = false
            }
            menuFrame = representable.menuFrame
            submenuFrame = representable.submenuFrame
            anchorFrame = representable.anchorFrame
            notePointer = representable.notePointer
            handleKey = representable.handleKey
            handleControllerButton = representable.handleControllerButton
            clearAccessibility = representable.clearAccessibility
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
                    handleKey: { [weak self] keyCode, modifierFlags, isRepeat in
                        self?.handleKey(keyCode, modifierFlags, isRepeat) ?? false
                    },
                    handleControllerButton: { [weak self] button, isRepeat in
                        self?.handleControllerButton?(button, isRepeat) ?? false
                    },
                    clearAccessibility: { [weak self] in
                        self?.clearAccessibility?()
                    },
                    dismiss: { [weak self] forwarding in
                        self?.closeSession()
                        self?.dismiss(forwarding)
                    }
                )
            )
            didApplyBarrier = session != nil && window != nil
        }

        func closeSession() {
            isDismissed = true
            session?.close()
            session = nil
            didApplyBarrier = false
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
    static func passesKey(isShortcut: Bool) -> Bool {
        isShortcut
    }
}
