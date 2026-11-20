import AppKit
import CueSeekerCore

/// Base window for CueSeeker windows (Main Window and Settings Window),
/// managing text input focus cancellation on outside clicks and accessibility
/// focus clearing on mouse down.
class CueSeekerWindow: NSWindow {
    private(set) var hasUserFocusedTextInput = false
    /// Set by the App once the interface layer registry exists.
    var isFocusLocked: () -> Bool = { false }
    weak var interfaceLayers: InterfaceLayerRegistry?
    /// Clears any active keyboard/controller accessibility focus when the user clicks with the mouse.
    var onMouseDownClearAccessibility: (() -> Void)?

    static var activeKeyWindow: NSWindow? {
        NSApp?.keyWindow ?? NSApp?.mainWindow
    }

    var shouldPreserveCurrentFocusOnBecomeKey: Bool {
        guard hasFocusedTextInput else {
            return false
        }
        if hasUserFocusedTextInput {
            return true
        }
        if let field = activeFocusedTextField as? WorkbenchNativeSingleLineTextField {
            return MainActor.assumeIsolated {
                field.preservesFocusOnWindowBecomeKey
            }
        }
        return false
    }

    func refreshFocusedTextInputInsertionPoint() {
        let activeEditor: NSTextView? = {
            if let textView = firstResponder as? NSTextView {
                return textView
            }
            if let control = firstResponder as? NSControl,
               let textView = control.currentEditor() as? NSTextView {
                return textView
            }
            return nil
        }()
        guard let activeEditor else {
            return
        }
        activeEditor.updateInsertionPointStateAndRestartTimer(true)
        activeEditor.needsDisplay = true
    }

    override func becomeKey() {
        super.becomeKey()
        refreshFocusedTextInputInsertionPoint()
    }

    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        guard responder != nil else {
            hasUserFocusedTextInput = false
            return super.makeFirstResponder(responder)
        }
        MainActor.assumeIsolated {
            if !WorkbenchStaticTextSelectionCoordinator.shared.isResponderOwnedByActiveSelection(responder) {
                WorkbenchStaticTextSelectionCoordinator.shared.clearSelection()
            }
        }
        guard !isFocusLocked() || Self.allowsFirstResponderWhenFocusLocked(responder, in: self) else {
            return false
        }
        let accepted = super.makeFirstResponder(responder)
        if accepted {
            refreshFocusedTextInputInsertionPoint()
        }
        return accepted
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown {
            MainActor.assumeIsolated {
                TooltipCenter.shared.dismissFromUserInteraction()
            }
            let flags = event.modifierFlags
                .intersection(.deviceIndependentFlagsMask)
                .subtracting([.numericPad, .function])
            if flags == .command,
               event.charactersIgnoringModifiers?.lowercased() == "a" || event.keyCode == 0
            {
                let isEditableFocused = MainActor.assumeIsolated {
                    AppCoordinator.isEditableTextInputFocused(in: self)
                }
                guard isEditableFocused else {
                    return false
                }
            }
            if flags.subtracting([.capsLock]) == .command,
               event.charactersIgnoringModifiers?.lowercased() == "c" || event.keyCode == 8
            {
                let copied = MainActor.assumeIsolated {
                    Self.copyActiveSelection(in: self)
                }
                if copied {
                    return true
                }
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    @IBAction func copy(_ sender: Any?) {
        _ = MainActor.assumeIsolated {
            Self.copyActiveSelection(in: self)
        }
    }

    override func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(NSText.copy(_:)) {
            return MainActor.assumeIsolated {
                Self.canCopyActiveSelection(in: self)
            }
        }
        return super.validateMenuItem(menuItem)
    }

    @MainActor
    static func canCopyActiveSelection(in window: NSWindow?) -> Bool {
        WorkbenchStaticTextSelectionCoordinator.shared.canCopySelection(in: window)
            || PlaybackSubtitleFocusReelContainerView.canCopySelection(in: window)
    }

    @MainActor
    @discardableResult
    static func copyActiveSelection(
        in window: NSWindow?,
        to pasteboard: NSPasteboard = .general
    ) -> Bool {
        if WorkbenchStaticTextSelectionCoordinator.shared.copySelection(
            in: window,
            to: pasteboard
        ) {
            return true
        }
        return PlaybackSubtitleFocusReelContainerView.copySelection(
            in: window,
            to: pasteboard
        )
    }

    var preservesNativeIBeamDuringHoverSuppression: Bool { true }
    var tooltipSurface: TooltipSurface { .settings }
    @MainActor lazy var pointerController = AppPointerShape.WindowController(window: self)
    private var isDispatchingSendEventMouseMove = false

    override func nextEvent(
        matching mask: NSEvent.EventTypeMask,
        until expiration: Date?,
        inMode mode: RunLoop.Mode,
        dequeue deqFlag: Bool
    ) -> NSEvent? {
        let event = super.nextEvent(matching: mask, until: expiration, inMode: mode, dequeue: deqFlag)
        if deqFlag, let event {
            handleNestedTrackedEventIfNeeded(event)
        }
        return event
    }

    override func trackEvents(
        matching mask: NSEvent.EventTypeMask,
        timeout: TimeInterval,
        mode: RunLoop.Mode,
        handler trackingHandler: (NSEvent?, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {
        super.trackEvents(matching: mask, timeout: timeout, mode: mode) { event, stop in
            if let event {
                handleNestedTrackedEventIfNeeded(event)
            }
            trackingHandler(event, stop)
        }
    }

    private func handleNestedTrackedEventIfNeeded(_ event: NSEvent) {
        MainActor.assumeIsolated {
            guard PointerHoverSession.hasActivePress(in: self) else { return }
            if event.isPressDragEvent {
                handleMouseDraggedSync(atWindowPoint: event.locationInWindow)
            } else if event.isPressUpEvent {
                finishMouseButtonReleaseIfNeeded(releasingMask: event.pressedButtonBit)
            }
        }
    }

    @MainActor
    func handleRootTrackingPointerEvent(_ event: NSEvent, respectDispatchGuard: Bool = false) {
        guard !respectDispatchGuard || !isDispatchingSendEventMouseMove else { return }
        _ = PointerHoverScrollState.shared.notePointerMoved(
            atScreenLocation: NSEvent.mouseLocation,
            deferWindowEvaluation: true
        )
        handleUnifiedPointerMoved(atWindowPoint: event.locationInWindow)
    }

    @MainActor
    func handleRootTrackingMouseExited(_ event: NSEvent) {
        guard !PointerHoverSession.hasActivePress(in: self) else { return }
        let serverTop = NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0)
        if serverTop == windowNumber {
            PointerHoverSession.evaluateWindow(self, atWindowPoint: event.locationInWindow)
            AppPointerShape.pointerMoved(in: self, at: event.locationInWindow)
        } else {
            PointerHoverSession.evaluateWindowIfNeededForExit(self)
            AppPointerShape.reset(in: self)
        }
        TooltipCenter.shared.dismissIfSurfaceMatches(tooltipSurface)
    }

    @MainActor
    private func handleUnifiedPointerMoved(atWindowPoint windowPoint: CGPoint) {
        PointerHoverSession.evaluateWindow(self, atWindowPoint: windowPoint)
        AppPointerShape.pointerMoved(in: self, at: windowPoint)
        if !PointerHoverScrollState.shared.isHoverSuppressed {
            TooltipCenter.shared.notePointerMoved()
        }
    }

    override func sendEvent(_ event: NSEvent) {
        let shouldDispatch = MainActor.assumeIsolated { handleSendEventPreDispatch(event) }
        if shouldDispatch {
            if event.type == .mouseMoved {
                isDispatchingSendEventMouseMove = true
                super.sendEvent(event)
                isDispatchingSendEventMouseMove = false
                MainActor.assumeIsolated {
                    handleUnifiedPointerMoved(atWindowPoint: event.locationInWindow)
                }
            } else {
                super.sendEvent(event)
            }
            if event.isPressDragEvent {
                MainActor.assumeIsolated { handleMouseDraggedSync(atWindowPoint: event.locationInWindow) }
            }
        }
        MainActor.assumeIsolated { handleSendEventPostDispatch(event) }
    }

    @MainActor
    private func handleSendEventPreDispatch(_ event: NSEvent) -> Bool {
        if event.isPressDownEvent || event.type == .keyDown {
            TooltipCenter.shared.dismissFromUserInteraction()
        }
        let pressState = PointerHoverSession.pressState(in: self)
        switch event.type {
        case .scrollWheel:
            if interfaceLayers?.menuGate.shouldConsumeScrollWheel(event, in: self) == true {
                TooltipCenter.shared.dismissFromUserInteraction()
                return false
            }
            PointerHoverScrollState.shared.noteScrolled()
            return true

        case .leftMouseDown:
            let outcome = interfaceLayers?.menuGate.handleMouseDown(event, in: self)
                ?? .passthrough(menuDragKind: nil)
            switch outcome {
            case .consumedByDismiss:
                beginWindowPress(for: event, consumedByDismiss: true)
                AppPointerShape.pointerMoved(in: self, at: event.locationInWindow)
                WorkbenchStaticTextSelectionCoordinator.shared.clearSelection()
                WorkbenchStaticTextSelectionCoordinator.shared.clearRegisteredExternalTableTextSelection(in: self)
                cancelFocusedTextInputIfOutside(at: event.locationInWindow)
                onMouseDownClearAccessibility?()
                return false
            case .consumedOnMenu(let clearsAccessibility):
                beginWindowPress(for: event, consumedByDismiss: true)
                if clearsAccessibility { onMouseDownClearAccessibility?() }
                return false
            case .passthrough(let menuDragKind):
                beginWindowPress(for: event, menuDragKind: menuDragKind)
                if menuDragKind == nil || menuDragKind == .descriptionPopover {
                    WorkbenchStaticTextSelectionCoordinator.shared.clearRegisteredExternalTableTextSelection(in: self)
                }
                if isOccludedWorkbenchPoint(event.locationInWindow)
                    || (menuDragKind != nil && menuDragKind != .descriptionPopover && menuDragKind != .colorPicker)
                {
                    WorkbenchStaticTextSelectionCoordinator.shared.clearSelection()
                } else {
                    WorkbenchStaticTextSelectionCoordinator.shared.handleWindowLeftMouseDown(window: self, event: event)
                }
                cancelFocusedTextInputIfOutside(at: event.locationInWindow)
                onMouseDownClearAccessibility?()
                return true
            }

        case .rightMouseDown:
            if case .consumedOnMenu(let clearsAccessibility) = interfaceLayers?.menuGate.handleMouseDown(event, in: self) {
                beginWindowPress(for: event, consumedByDismiss: true)
                if clearsAccessibility { onMouseDownClearAccessibility?() }
                return false
            }
            WorkbenchStaticTextSelectionCoordinator.shared.clearSelection()
            onMouseDownClearAccessibility?()
            if isOccludedWorkbenchPoint(event.locationInWindow) {
                if hasFocusedTextInput { _ = makeFirstResponder(nil) }
                beginWindowPress(for: event)
                return false
            }
            if isPointInsideFocusedTextInput(at: event.locationInWindow) {
                beginWindowPress(for: event)
                return false
            }
            cancelFocusedTextInputIfOutside(at: event.locationInWindow)
            if handleRightMouseDownOnUnfocusedTextInput(with: event) {
                beginWindowPress(for: event)
                return false
            }
            if !PointerHoverSession.hasActivePress(in: self),
               WorkbenchCardRightClickMonitor.dispatchRightMouseDown(event, in: self)
            {
                PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
                if PointerHoverScrollState.shared.isScrolling {
                    PointerHoverScrollState.shared.settleScroll()
                }
                PointerHoverSession.evaluateWindow(self, atWindowPoint: event.locationInWindow)
                return false
            }
            beginWindowPress(for: event)
            return true

        case .otherMouseDown:
            let passes = interfaceLayers?.menuGate.shouldForwardNonDismissingButton(
                event,
                in: self,
                activeMenuDragKind: pressState?.menuDragKind
            ) != false
            guard passes else {
                beginWindowPress(for: event, consumedByDismiss: true)
                return false
            }
            beginWindowPress(for: event)
            WorkbenchStaticTextSelectionCoordinator.shared.clearSelection()
            onMouseDownClearAccessibility?()
            return true

        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            let passesMenu = interfaceLayers?.menuGate.shouldForwardNonDismissingButton(
                event,
                in: self,
                activeMenuDragKind: pressState?.menuDragKind
            ) != false
            guard pressState?.consumedByDismiss != true, passesMenu else { return false }
            if event.type == .leftMouseUp,
               case .consume = WorkbenchStaticTextSelectionCoordinator.shared.handleWindowLeftMouseUp(window: self, event: event)
            {
                return false
            }
            return true

        case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            let pointerDidWake = switch event.type {
            case .leftMouseDragged:
                PointerHoverScrollState.shared.notePointerMoved(atScreenLocation: NSEvent.mouseLocation, deferWindowEvaluation: true)
            case .rightMouseDragged:
                PointerHoverScrollState.shared.notePointerMoved(deferWindowEvaluation: true)
            default:
                true
            }
            let passesMenu = interfaceLayers?.menuGate.shouldForwardPointerTracking(
                event,
                in: self,
                pointerDidWake: pointerDidWake,
                activeMenuDragKind: pressState?.menuDragKind
            ) != false
            if pressState?.consumedByDismiss == true || !passesMenu {
                handleMouseDraggedSync(atWindowPoint: event.locationInWindow)
                return false
            }
            if event.type == .leftMouseDragged,
               case .consume = WorkbenchStaticTextSelectionCoordinator.shared.handleWindowLeftMouseDragged(window: self, event: event)
            {
                handleMouseDraggedSync(atWindowPoint: event.locationInWindow)
                return false
            }
            return true

        case .mouseMoved, .mouseEntered, .mouseExited, .cursorUpdate:
            let pointerDidWake = event.type == .mouseMoved
                ? PointerHoverScrollState.shared.notePointerMoved(atScreenLocation: NSEvent.mouseLocation, deferWindowEvaluation: true)
                : true
            return interfaceLayers?.menuGate.shouldForwardPointerTracking(
                event,
                in: self,
                pointerDidWake: pointerDidWake,
                activeMenuDragKind: pressState?.menuDragKind
            ) != false

        default:
            return true
        }
    }

    @MainActor
    private func handleSendEventPostDispatch(_ event: NSEvent) {
        if event.isPressUpEvent {
            finishMouseButtonReleaseIfNeeded(releasingMask: event.pressedButtonBit)
        } else if PointerHoverSession.hasActivePress(in: self) {
            finishMouseButtonReleaseIfNeeded()
        }
        if event.type == .leftMouseDown || event.type == .rightMouseDown {
            hasUserFocusedTextInput = hasFocusedTextInput
            if hasFocusedTextInput { refreshFocusedTextInputInsertionPoint() }
        }
    }

    @MainActor
    private func beginWindowPress(
        for event: NSEvent,
        menuDragKind: PointerHoverPressState.MenuDragKind? = nil,
        consumedByDismiss: Bool = false
    ) {
        let mask = NSEvent.pressedMouseButtons != 0 ? Int(NSEvent.pressedMouseButtons) : event.pressedButtonBit
        PointerHoverSession.beginPress(
            in: self,
            atWindowPoint: event.locationInWindow,
            buttonMask: mask,
            menuDragKind: menuDragKind,
            consumedByDismiss: consumedByDismiss
        )
    }

    @MainActor
    private func handleMouseDraggedSync(atWindowPoint windowPoint: CGPoint) {
        let mask = Int(NSEvent.pressedMouseButtons)
        _ = PointerHoverScrollState.shared.notePointerMoved(atScreenLocation: NSEvent.mouseLocation)
        PointerHoverSession.handleWindowMouseDragged(in: self, at: windowPoint, buttonMask: mask)
        AppPointerShape.pointerMoved(in: self, at: windowPoint)
    }

    @MainActor
    private func finishMouseButtonReleaseIfNeeded(releasingMask: Int = 0) {
        guard (Int(NSEvent.pressedMouseButtons) & ~releasingMask) == 0 else { return }
        PointerHoverSession.endPressIfNeeded(in: self, clearsHover: false)
        PointerHoverScrollState.shared.syncAfterMouseButtonReleased(atScreenLocation: NSEvent.mouseLocation)
    }

    @MainActor
    func isOccludedWorkbenchPoint(_ windowPoint: CGPoint) -> Bool { false }

    func cancelFocusedTextInputIfOutside(at windowPoint: NSPoint) {
        guard hasFocusedTextInput else {
            return
        }
        if MainActor.assumeIsolated({ isOccludedWorkbenchPoint(windowPoint) }) || !isPointInsideFocusedTextInput(at: windowPoint) {
            _ = makeFirstResponder(nil)
        }
    }

    private func handleRightMouseDownOnUnfocusedTextInput(with event: NSEvent) -> Bool {
        guard let root = contentView,
              let hit = root.superview?.hitTest(event.locationInWindow) ?? root.hitTest(root.convert(event.locationInWindow, from: nil))
        else {
            return false
        }
        if let overlay = hit as? WorkbenchSingleLineContainerOverlayView {
            overlay.rightMouseDown(with: event)
            return true
        }
        if let field = hit as? any WorkbenchManagedSingleLineTextField {
            field.rightMouseDown(with: event)
            return true
        }
        if let textAreaView = hit as? WorkbenchTextAreaNativeTextView {
            textAreaView.rightMouseDown(with: event)
            return true
        }
        return false
    }

    private var hasFocusedTextInput: Bool {
        guard let responder = firstResponder else {
            return false
        }
        if responder is WorkbenchTextAreaNativeTextView
            || responder is any WorkbenchManagedSingleLineTextField {
            return true
        }
        if let textView = responder as? NSTextView,
           textView.isFieldEditor {
            return true
        }
        return false
    }

    private var activeFocusedTextField: NSTextField? {
        guard let responder = firstResponder else {
            return nil
        }
        if let field = responder as? NSTextField {
            return field
        }
        if let textView = responder as? NSTextView {
            if let delegateField = textView.delegate as? NSTextField {
                return delegateField
            }
            return sequence(first: textView as NSView, next: \.superview)
                .compactMap({ $0 as? NSTextField })
                .first
        }
        return nil
    }

    private func isPointInsideFocusedTextInput(at windowPoint: NSPoint) -> Bool {
        guard let responder = firstResponder else {
            return false
        }
        if let root = contentView,
           Self.containsPointInCompanionView(windowPoint, in: root) {
            return true
        }
        if let textAreaView = responder as? WorkbenchTextAreaNativeTextView {
            if let container = sequence(first: textAreaView as NSView, next: \.superview)
                .compactMap({ $0 as? WorkbenchTextAreaContainerView })
                .first {
                return container.containsWindowPoint(windowPoint)
            }
            let localPoint = textAreaView.convert(windowPoint, from: nil)
            return textAreaView.bounds.contains(localPoint)
        }
        guard let activeField = activeFocusedTextField else {
            return false
        }
        if let managedField = activeField as? any WorkbenchManagedSingleLineTextField,
           let overlay = managedField.containerOverlay,
           !overlay.isHiddenOrHasHiddenAncestor {
            return overlay.containsWindowPoint(windowPoint)
        }
        let localPoint = activeField.convert(windowPoint, from: nil)
        return activeField.bounds.contains(localPoint)
    }

    private static func containsPointInCompanionView(
        _ windowPoint: NSPoint,
        in view: NSView
    ) -> Bool {
        if let companion = view as? FocusedTextInputCompanionView,
           companion.containsWindowPoint(windowPoint) {
            return true
        }
        for subview in view.subviews {
            if containsPointInCompanionView(windowPoint, in: subview) {
                return true
            }
        }
        return false
    }
    fileprivate static func allowsFirstResponderDuringMenuModality(_ responder: NSResponder?) -> Bool {
        if let selectableText = responder as? WorkbenchSelectableTextNSView {
            return MainActor.assumeIsolated {
                selectableText.allowsMenuModalInteraction && selectableText.canInteract
            }
        }
        let field = (responder as? WorkbenchNativeSingleLineTextField)
            ?? (responder as? NSTextView).flatMap { textView -> WorkbenchNativeSingleLineTextField? in
                guard textView.isFieldEditor else { return nil }
                return ((textView.delegate as AnyObject?) as? WorkbenchNativeSingleLineTextField)
                    ?? sequence(first: textView as NSView, next: \.superview)
                        .compactMap { $0 as? WorkbenchNativeSingleLineTextField }.first
            }
        guard let field else { return false }
        return MainActor.assumeIsolated {
            field.allowsMenuModalInteraction && field.isEnabled && field.isEditable
                && (field.window as? CueSeekerWindow)?.interfaceLayers?.hasOpenDialog != true
        }
    }

    fileprivate static func allowsFirstResponderWhenFocusLocked(
        _ responder: NSResponder?,
        in window: CueSeekerWindow
    ) -> Bool {
        if allowsFirstResponderDuringMenuModality(responder) {
            return true
        }
        guard !(window is CueSeekerMainWindow),
              let selectableText = responder as? WorkbenchSelectableTextNSView
        else {
            return false
        }
        return MainActor.assumeIsolated {
            selectableText.interfaceLayerContext.layer.isDialog && selectableText.canInteract
        }
    }
}

/// The main window, which refuses to hand the keyboard to anything while a
/// menu owns input, or to anything outside the open dialog.
///
/// Cancelling the focus when a menu opens is not enough on its own: a field
/// that autofocuses when it appears, or any other code that asks for focus,
/// takes it straight back and starts swallowing keystrokes again underneath
/// the menu. The refusal lives here because `makeFirstResponder` is the one
/// door focus comes through, so no caller has to know a menu is open.
///
/// A covered menu owns nothing — the layer above it does — so the refusal
/// follows the registry's answer rather than the mere existence of a menu.
///
/// See `docs/human/requirements/20260826-UI-Menu Modality Input Barrier And
/// Focus Cancellation.md`.
final class CueSeekerMainWindow: CueSeekerWindow {
    /// The size of the dialog that owns input, or nil while none is open. Set
    /// by the App. A dialog used to be a window of its own, where the keyboard
    /// could not leave it; drawn in this window, it is kept in here instead.
    /// See `docs/human/requirements/20260911-UI-In-Window Dialogs And Only
    /// Confirmation Blocks Closing.md`.
    var dialogSize: () -> CGSize? = { nil }

    /// The zoom button, the View menu and the shortcut all arrive here. On the
    /// playback page an entry is the page's, so it goes through the same gate
    /// as the player's own fullscreen button. Returns whether it did.
    var handlesFullscreenRequest: () -> Bool = { false }

    /// A window already in fullscreen leaves it the system's way, whoever put
    /// it there — the tiling menu included. The gate decides entries only.
    override func toggleFullScreen(_ sender: Any?) {
        guard styleMask.contains(.fullScreen) || !handlesFullscreenRequest() else {
            return
        }
        super.toggleFullScreen(sender)
    }

    override var preservesNativeIBeamDuringHoverSuppression: Bool { false }
    override var tooltipSurface: TooltipSurface { .main }

    @MainActor
    override func isOccludedWorkbenchPoint(_ windowPoint: CGPoint) -> Bool {
        guard let interfaceLayers, !interfaceLayers.isCovered(.workbenchPage) else { return false }
        return interfaceLayers.isPointOccluded(windowPoint, on: .workbenchPage)
    }

    /// Whether a higher layer (such as the playback page or a dialog) covers
    /// the workbench page. When false, the workbench page is the base active
    /// layer and its views are never blocked by layer coverage.
    var isWorkbenchCovered: () -> Bool = { false }

    /// Whether a specific interface layer is currently covered by a higher open layer.
    var isLayerCovered: (InterfaceLayer) -> Bool = { _ in false }

    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        // Giving the focus up is always allowed; that is how the menu cancels
        // it in the first place.
        guard responder != nil else {
            return super.makeFirstResponder(responder)
        }
        guard (!isFocusLocked() || Self.allowsFirstResponderDuringMenuModality(responder)),
              !isBehindDialog(responder)
        else {
            return false
        }
        if isWorkbenchCovered(), let view = focusTargetView(for: responder) {
            guard isUncovered(view) else {
                return false
            }
        }
        return super.makeFirstResponder(responder)
    }

    /// Tab and Shift-Tab cycle only among visible, uncovered fields in this
    /// window, passing over everything that a higher layer (like a dialog or
    /// the playback page) covers.
    override func selectKeyView(following view: NSView) {
        guard dialogSize() != nil || isWorkbenchCovered() else {
            return super.selectKeyView(following: view)
        }
        selectUncoveredKeyView(from: view, step: \.nextValidKeyView)
    }

    override func selectKeyView(preceding view: NSView) {
        guard dialogSize() != nil || isWorkbenchCovered() else {
            return super.selectKeyView(preceding: view)
        }
        selectUncoveredKeyView(from: view, step: \.previousValidKeyView)
    }

    private func selectUncoveredKeyView(from view: NSView, step: (NSView) -> NSView?) {
        var visited: Set<ObjectIdentifier> = []
        let start = focusTargetView(for: view) ?? view
        var candidate = step(start)
        while let next = candidate, visited.insert(ObjectIdentifier(next)).inserted {
            if !isBehindDialog(next), isUncovered(next) {
                _ = makeFirstResponder(next)
                return
            }
            candidate = step(next)
        }
    }

    /// The control a field editor or scrollable text view edits on behalf of.
    /// A single-line field editor grows its own bounds to the width of the
    /// text pasted into it, while the control hosting it keeps the field's
    /// frame inside the dialog.
    private func focusTargetView(for responder: NSResponder?) -> NSView? {
        guard let view = responder as? NSView else {
            return nil
        }
        if let textView = view as? NSTextView {
            if let control = sequence(first: textView as NSView, next: \.superview)
                .first(where: { $0 is NSControl }) {
                return control
            }
            if let delegateView = textView.delegate as? NSView {
                return delegateView
            }
            if let scrollView = textView.enclosingScrollView {
                return scrollView
            }
            if let clipView = textView.superview {
                return clipView
            }
        }
        return view
    }

    /// Whether `responder` is a view of this window that lies outside the open
    /// dialog. Every dialog is centred in the window.
    func isBehindDialog(_ responder: NSResponder?) -> Bool {
        guard let size = dialogSize(),
              let view = focusTargetView(for: responder),
              view.window === self,
              let content = contentView
        else {
            return false
        }
        let dialog = CGRect(
            x: (content.bounds.width - size.width) / 2,
            y: (content.bounds.height - size.height) / 2,
            width: size.width,
            height: size.height
        )
        let allowedBounds = dialog.insetBy(
            dx: -2,
            dy: -(WorkbenchDialogMotion.distance + 2)
        )
        return !allowedBounds.contains(content.convert(view.bounds, from: view))
    }

    /// Whether nothing is drawn over the middle of `view`, so a field that lies
    /// within a covered layer or behind a dialog is passed over too.
    func isUncovered(_ view: NSView) -> Bool {
        let target = focusTargetView(for: view) ?? view
        guard target.window === self else {
            return false
        }
        guard !target.isHiddenOrHasHiddenAncestor else {
            return false
        }
        if let field = target as? WorkbenchNativeSingleLineTextField,
           field.interfaceLayer > .workbenchPage,
           !isLayerCovered(field.interfaceLayer),
           !isBehindDialog(target) {
            return true
        }
        if let selectableText = target as? WorkbenchSelectableTextNSView,
           selectableText.interfaceLayerContext.layer > .workbenchPage,
           !isLayerCovered(selectableText.interfaceLayerContext.layer),
           !selectableText.isFrozenOrCovered,
           !isBehindDialog(target) {
            return true
        }
        guard let content = contentView, let frame = content.superview else {
            return true
        }
        let middle = target.convert(NSPoint(x: target.bounds.midX, y: target.bounds.midY), to: frame)
        guard let hit = content.hitTest(middle) else {
            return false
        }
        return hit === target
            || hit.isDescendant(of: target)
            || (hit !== content && target.isDescendant(of: hit))
    }
}

private extension NSEvent {
    var isPressDownEvent: Bool {
        type == .leftMouseDown || type == .rightMouseDown || type == .otherMouseDown
    }

    var isPressDragEvent: Bool {
        type == .leftMouseDragged || type == .rightMouseDragged || type == .otherMouseDragged
    }

    var isPressUpEvent: Bool {
        type == .leftMouseUp || type == .rightMouseUp || type == .otherMouseUp
    }

    var pressedButtonBit: Int {
        switch type {
        case .leftMouseDown, .leftMouseUp, .leftMouseDragged:
            1
        case .rightMouseDown, .rightMouseUp, .rightMouseDragged:
            2
        case .otherMouseDown, .otherMouseUp, .otherMouseDragged:
            1 << min(max(buttonNumber, 2), 30)
        default:
            0
        }
    }
}
