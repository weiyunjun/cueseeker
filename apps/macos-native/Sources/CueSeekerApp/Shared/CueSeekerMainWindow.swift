import AppKit
import CueSeekerCore

struct WindowKeyDownOutcome: Equatable, Sendable {
    let handled: Bool
    let preservesTooltip: Bool

    static let unhandled = WindowKeyDownOutcome(handled: false, preservesTooltip: false)
    static func consumed(preservesTooltip: Bool = false) -> WindowKeyDownOutcome {
        WindowKeyDownOutcome(handled: true, preservesTooltip: preservesTooltip)
    }
}

@MainActor
enum AccessibilityKeyDownTooltipDecision {
    static func isBareNonRepeatEscape(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function])
        return event.keyCode == 53 && !event.isARepeat && flags.isEmpty
    }

    static func outcome(
        for event: NSEvent,
        handled: Bool,
        wasAccessibilityActive: Bool,
        isAccessibilityActiveNow: Bool,
        isSelectAreaFocusedNow: Bool = false
    ) -> WindowKeyDownOutcome {
        guard handled else { return .unhandled }
        return .consumed(preservesTooltip: preservesTooltip(
            keyCode: event.keyCode,
            modifierFlags: event.modifierFlags,
            isRepeat: event.isARepeat,
            wasAccessibilityActive: wasAccessibilityActive,
            isAccessibilityActiveNow: isAccessibilityActiveNow,
            isSelectAreaFocusedNow: isSelectAreaFocusedNow
        ))
    }

    static func preservesTooltip(
        keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags,
        isRepeat: Bool,
        wasAccessibilityActive: Bool,
        isAccessibilityActiveNow: Bool,
        isSelectAreaFocusedNow: Bool
    ) -> Bool {
        let flags = modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function])
        guard flags.intersection([.command, .control, .option]).isEmpty else { return false }
        if keyCode == MenuGate.tabKeyCode { return isAccessibilityActiveNow && !isSelectAreaFocusedNow }
        return keyCode == 53 && !flags.contains(.shift) && !isRepeat && wasAccessibilityActive && !isAccessibilityActiveNow
    }
}

/// Base window for CueSeeker windows (Main Window and Settings Window),
/// managing unified keyboard/key-equivalent/IME routing, text input focus
/// cancellation on outside clicks, and accessibility focus clearing on mouse down.
class CueSeekerWindow: NSWindow {
    private struct FocusedTextInputSnapshot {
        weak var targetView: NSView?
        var selectedRange: NSRange
        var scrollOrigin: CGPoint?
    }

    private var savedFocusSnapshot: FocusedTextInputSnapshot?
    @MainActor var hasPendingEditableFocusSnapshot: Bool { savedFocusSnapshot != nil }
    private weak var preservedVisualFocusTarget: WorkbenchNativeSecureTextField?
    private var isTransitioningResignKey = false
    private var isTransitioningBecomeKey = false
    private var isRestoringFocusSnapshot = false
    private var isAppDeactivating = false
    /// True synchronously while `super.sendEvent` dispatches a keyDown that began with active marked text.
    private(set) var isDispatchingMarkedTextKeyDown = false
    /// Set by the App once the interface layer registry exists.
    var isFocusLocked: () -> Bool = { false }
    weak var interfaceLayers: InterfaceLayerRegistry?
    /// Clears any active keyboard/controller accessibility focus when the user clicks with the mouse.
    var onMouseDownClearAccessibility: (() -> Void)?
    /// Hook run on pre-dispatch mouse down before view delivery (e.g. ending Settings shortcut recording).
    var onPreDispatchMouseDown: ((NSEvent) -> Void)?
    /// Unified window-level keyDown router evaluated before AppKit view dispatch.
    var onKeyDown: ((NSEvent) -> WindowKeyDownOutcome)?
    /// Unified window-level key equivalent router (shortcut recording & playback ⌘ shortcuts).
    var onPerformKeyEquivalent: ((NSEvent) -> Bool)?
    /// Notifies listeners (e.g. Player UI idle-hide) of pointer drag movement across window dispatch and nested tracking loops.
    var onPointerDragged: (() -> Void)?

    override init(
        contentRect: NSRect,
        styleMask style: NSWindow.StyleMask,
        backing backingStoreType: NSWindow.BackingStoreType,
        defer flag: Bool
    ) {
        super.init(
            contentRect: contentRect,
            styleMask: style,
            backing: backingStoreType,
            defer: flag
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleApplicationWillResignActive(_:)),
            name: NSApplication.willResignActiveNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleApplicationDidResignActive(_:)),
            name: NSApplication.didResignActiveNotification,
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func handleApplicationWillResignActive(_ notification: Notification) {
        MainActor.assumeIsolated {
            isAppDeactivating = true
            if isKeyWindow {
                captureFocusSnapshotIfNeeded()
            }
        }
    }

    @objc private func handleApplicationDidResignActive(_ notification: Notification) {
        MainActor.assumeIsolated {
            isAppDeactivating = false
        }
    }

    static var activeKeyWindow: NSWindow? {
        NSApp?.keyWindow ?? NSApp?.mainWindow
    }

    private var activeEditableTextView: NSTextView? {
        (firstResponder as? NSTextView) ?? ((firstResponder as? NSControl)?.currentEditor() as? NSTextView)
    }

    @MainActor
    func hasUncoveredMarkedText() -> Bool {
        guard let textView = activeEditableTextView, textView.isEditable else { return false }
        if let mainWindow = self as? CueSeekerMainWindow, mainWindow.isWorkbenchCovered(), !mainWindow.isUncovered(textView) {
            return false
        }
        return textView.hasMarkedText()
    }

    @MainActor
    func preservesVisualFocus(for field: any WorkbenchManagedSingleLineTextField) -> Bool {
        guard !isKeyWindow || isTransitioningResignKey || isAppDeactivating else {
            return false
        }
        guard let secureField = field as? WorkbenchNativeSecureTextField else {
            return false
        }
        return preservedVisualFocusTarget === secureField
            || savedFocusSnapshot?.targetView === secureField
    }

    func refreshFocusedTextInputInsertionPoint() {
        guard let activeEditor = activeEditableTextView else {
            return
        }
        activeEditor.updateInsertionPointStateAndRestartTimer(true)
        activeEditor.needsDisplay = true
    }

    override func resignKey() {
        isTransitioningResignKey = true
        MainActor.assumeIsolated { captureFocusSnapshotIfNeeded() }
        super.resignKey()
        isTransitioningResignKey = false
    }

    override func becomeKey() {
        _ = MainActor.assumeIsolated { PointerHoverScrollState.shared }
        isTransitioningBecomeKey = true
        let staleSecureTarget = preservedVisualFocusTarget
        let snapshot = MainActor.assumeIsolated { resolvedValidFocusSnapshotForBecomeKey() }
        savedFocusSnapshot = nil
        preservedVisualFocusTarget = nil
        super.becomeKey()
        isTransitioningBecomeKey = false

        MainActor.assumeIsolated {
            if let snapshot {
                if let staleSecureTarget, staleSecureTarget !== snapshot.targetView {
                    staleSecureTarget.didEndEditingCleanup()
                    staleSecureTarget.onFocusChange?(false)
                }
                restoreFocusedTextInput(from: snapshot)
            } else {
                if let staleSecureTarget {
                    staleSecureTarget.didEndEditingCleanup()
                    staleSecureTarget.onFocusChange?(false)
                }
                if hasFocusedTextInput {
                    _ = makeFirstResponder(nil)
                }
            }
        }
        refreshFocusedTextInputInsertionPoint()
    }

    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        if isTransitioningBecomeKey && !isRestoringFocusSnapshot {
            // Suppress AppKit's speculative super.becomeKey() initial-first-responder assignment
            // so we neither flash wrong fields nor clear completed read-only selections (S-02 / S-17).
            if let responder, responder !== self {
                return false
            }
        }
        if responder == nil {
            let accepted = super.makeFirstResponder(nil)
            if accepted, !isTransitioningResignKey, !isAppDeactivating, !isTransitioningBecomeKey {
                MainActor.assumeIsolated {
                    clearSavedFocusSnapshotAndNotify()
                }
            }
            return accepted
        }
        guard !isFocusLocked() || Self.allowsFirstResponderWhenFocusLocked(responder, in: self) else {
            return false
        }
        let accepted = super.makeFirstResponder(responder)
        if accepted {
            refreshFocusedTextInputInsertionPoint()
            MainActor.assumeIsolated {
                if !isKeyWindow && !isTransitioningResignKey && !isAppDeactivating && !isTransitioningBecomeKey {
                    updateSavedFocusSnapshotForBackgroundChange(responder: responder)
                }
                if hasFocusedTextInput && !isRestoringFocusSnapshot {
                    WorkbenchStaticTextSelectionCoordinator.shared.clearReadOnlySelections(in: self)
                }
            }
        }
        return accepted
    }

    @MainActor
    private func currentEditableFocusSnapshot() -> FocusedTextInputSnapshot? {
        guard let responder = firstResponder, responder !== self else {
            return nil
        }
        if let textAreaView = responder as? WorkbenchTextAreaNativeTextView,
           textAreaView.window === self,
           isEditableTargetValidForSnapshot(textAreaView)
        {
            return FocusedTextInputSnapshot(
                targetView: textAreaView,
                selectedRange: textAreaView.selectedRange(),
                scrollOrigin: textAreaView.enclosingScrollView?.contentView.bounds.origin
            )
        }
        if let field = activeFocusedTextField,
           let managedField = field as? any WorkbenchManagedSingleLineTextField,
           managedField.window === self,
           isEditableTargetValidForSnapshot(managedField)
        {
            let editor = managedField.currentEditor() as? NSTextView
            let selectedRange = editor?.selectedRange() ?? NSRange(location: 0, length: 0)
            let scrollOrigin = (editor?.superview as? NSClipView)?.bounds.origin
            return FocusedTextInputSnapshot(
                targetView: managedField,
                selectedRange: selectedRange,
                scrollOrigin: scrollOrigin
            )
        }
        return nil
    }

    @MainActor
    private func isEditableTargetValidForSnapshot(_ view: NSView) -> Bool {
        guard view.window === self, !view.isHiddenOrHasHiddenAncestor else {
            return false
        }
        if let control = view as? NSControl {
            guard control.isEnabled else { return false }
        }
        if let textField = view as? NSTextField {
            guard textField.isEditable else { return false }
        }
        if let textView = view as? NSTextView {
            guard textView.isEditable else { return false }
        }
        if isFocusLocked() && !Self.allowsFirstResponderDuringMenuModality(view) {
            return false
        }
        if let mainWindow = self as? CueSeekerMainWindow {
            if mainWindow.isBehindDialog(view) {
                return false
            }
            if mainWindow.isWorkbenchCovered(), !mainWindow.isUncovered(view) {
                return false
            }
        }
        return true
    }

    @MainActor
    private func captureFocusSnapshotIfNeeded() {
        if let current = currentEditableFocusSnapshot() {
            savedFocusSnapshot = current
            if let secureField = current.targetView as? WorkbenchNativeSecureTextField {
                preservedVisualFocusTarget = secureField
            }
            return
        }
        // Keep previously captured snapshot when AppKit already tore down NSSecureTextView during deactivation.
        guard savedFocusSnapshot == nil else { return }
        savedFocusSnapshot = nil
        preservedVisualFocusTarget = nil
    }

    @MainActor
    private func resolvedValidFocusSnapshotForBecomeKey() -> FocusedTextInputSnapshot? {
        if let snapshot = savedFocusSnapshot,
           let targetView = snapshot.targetView,
           isEditableTargetValidForSnapshot(targetView)
        {
            return snapshot
        }
        return currentEditableFocusSnapshot()
    }

    @MainActor
    private func clearSavedFocusSnapshotAndNotify() {
        let previousSecure = preservedVisualFocusTarget
        savedFocusSnapshot = nil
        preservedVisualFocusTarget = nil
        if let previousSecure, !previousSecure.isCurrentlyFocused {
            previousSecure.didEndEditingCleanup()
            previousSecure.onFocusChange?(false)
        }
    }

    @MainActor
    private func updateSavedFocusSnapshotForBackgroundChange(responder: NSResponder?) {
        guard let responder, responder !== self else { return }
        if let current = currentEditableFocusSnapshot() {
            let previousSecure = preservedVisualFocusTarget
            savedFocusSnapshot = current
            let newSecure = current.targetView as? WorkbenchNativeSecureTextField
            preservedVisualFocusTarget = newSecure
            if let previousSecure, previousSecure !== newSecure, !previousSecure.isCurrentlyFocused {
                previousSecure.didEndEditingCleanup()
                previousSecure.onFocusChange?(false)
            }
        } else {
            clearSavedFocusSnapshotAndNotify()
        }
    }

    @MainActor
    private func restoreFocusedTextInput(from snapshot: FocusedTextInputSnapshot) {
        guard let target = snapshot.targetView else { return }
        isRestoringFocusSnapshot = true
        defer { isRestoringFocusSnapshot = false }

        if let textAreaView = target as? WorkbenchTextAreaNativeTextView {
            if firstResponder !== textAreaView {
                guard makeFirstResponder(textAreaView) else { return }
            }
            let length = (textAreaView.string as NSString).length
            let loc = min(max(0, snapshot.selectedRange.location), length)
            let len = min(max(0, snapshot.selectedRange.length), length - loc)
            let clamped = NSRange(location: loc, length: len)
            textAreaView.setSelectedRange(clamped)
            if let origin = snapshot.scrollOrigin,
               let clipView = textAreaView.enclosingScrollView?.contentView,
               let docView = textAreaView.enclosingScrollView?.documentView
            {
                let maxY = max(0, docView.bounds.height - clipView.bounds.height)
                clipView.scroll(to: CGPoint(x: 0, y: min(max(0, origin.y), maxY)))
                textAreaView.enclosingScrollView?.reflectScrolledClipView(clipView)
            } else {
                textAreaView.scrollRangeToVisible(clamped)
            }
            textAreaView.onFirstResponderChange(true)
            return
        }

        if let field = target as? any WorkbenchManagedSingleLineTextField {
            if !field.isCurrentlyFocused {
                let customCell = field.cell as? any WorkbenchSingleLineEditableCell
                let previousSelectAll = customCell?.selectsAllOnEditSessionStart ?? false
                customCell?.selectsAllOnEditSessionStart = false
                let accepted = makeFirstResponder(field)
                customCell?.selectsAllOnEditSessionStart = previousSelectAll
                guard accepted else { return }
            }
            if let editor = field.currentEditor() as? NSTextView {
                field.applyTextStyle(to: editor)
                let length = (editor.string as NSString).length
                let loc = min(max(0, snapshot.selectedRange.location), length)
                let len = min(max(0, snapshot.selectedRange.length), length - loc)
                let clamped = NSRange(location: loc, length: len)
                editor.setSelectedRange(clamped)
                if let origin = snapshot.scrollOrigin,
                   let clipView = editor.superview as? NSClipView
                {
                    let maxX = max(0, editor.bounds.width - clipView.bounds.width)
                    clipView.scroll(to: CGPoint(x: min(max(0, origin.x), maxX), y: origin.y))
                } else {
                    editor.scrollRangeToVisible(clamped)
                }
            }
            field.onFocusChange?(true)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return super.performKeyEquivalent(with: event) }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function])
        if let onPerformKeyEquivalent, MainActor.assumeIsolated({ onPerformKeyEquivalent(event) }) {
            MainActor.assumeIsolated { TooltipCenter.shared.dismissFromUserInteraction() }
            return true
        }
        // Bare/Shift Esc routes exclusively through sendEvent's modal barrier so
        // SwiftUI `.keyboardShortcut(.cancelAction)` never bypasses IME, focus rings, or menus.
        if event.keyCode == 53 && flags.intersection([.command, .control, .option]).isEmpty {
            return false
        }
        if flags.contains(.command) {
            MainActor.assumeIsolated { TooltipCenter.shared.dismissFromUserInteraction() }
        }
        if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "a" || event.keyCode == 0 {
            guard MainActor.assumeIsolated({ AppCoordinator.isEditableTextInputFocused(in: self) }) else { return false }
        }
        if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "c" || event.keyCode == 8,
           MainActor.assumeIsolated({ Self.copyActiveSelection(in: self) })
        {
            return true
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
        guard let window,
              !AppCoordinator.isEditableTextInputFocused(in: window)
        else {
            return false
        }
        return WorkbenchStaticTextSelectionCoordinator.shared.canCopySelection(in: window)
            || PlaybackSubtitleFocusReelContainerView.canCopySelection(in: window)
    }

    @MainActor
    @discardableResult
    static func copyActiveSelection(
        in window: NSWindow?,
        to pasteboard: NSPasteboard = .general
    ) -> Bool {
        guard let window,
              !AppCoordinator.isEditableTextInputFocused(in: window)
        else {
            return false
        }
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
                _ = PointerHoverScrollState.shared.notePointerMoved(atScreenLocation: NSEvent.mouseLocation)
                handleMouseDraggedSync(for: event)
            } else if event.isPressUpEvent {
                PointerHoverSession.noteButtonReleasedPreDispatch(releasingMask: event.pressedButtonBit, in: self)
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
            } else if event.type == .keyDown {
                isDispatchingMarkedTextKeyDown = MainActor.assumeIsolated { hasUncoveredMarkedText() }
                defer { isDispatchingMarkedTextKeyDown = false }
                super.sendEvent(event)
            } else {
                super.sendEvent(event)
            }
            if event.isPressDragEvent {
                MainActor.assumeIsolated { handleMouseDraggedSync(for: event) }
            }
        }
        MainActor.assumeIsolated { handleSendEventPostDispatch(event) }
    }

    @MainActor
    private func handleSendEventPreDispatch(_ event: NSEvent) -> Bool {
        if event.type == .keyDown {
            var preservesTooltip = false
            defer {
                if !preservesTooltip { TooltipCenter.shared.dismissFromUserInteraction() }
            }
            if hasUncoveredMarkedText() { return true }
            let outcome = onKeyDown?(event) ?? .unhandled
            preservesTooltip = outcome.preservesTooltip
            return !outcome.handled
        }
        if [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type) {
            onPreDispatchMouseDown?(event)
            TooltipCenter.shared.dismissFromUserInteraction()
        }
        let pressState = PointerHoverSession.pressState(in: self)
        let pointerDidWake: Bool = switch event.type {
        case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .mouseMoved:
            PointerHoverScrollState.shared.notePointerMoved(
                atScreenLocation: NSEvent.mouseLocation,
                deferWindowEvaluation: true
            )
        default:
            true
        }
        let pressedButtonsMask = event.isPressUpEvent
            ? Int(NSEvent.pressedMouseButtons)
            : (Int(NSEvent.pressedMouseButtons) | event.pressedButtonBit)
        let menuOutcome = interfaceLayers?.menuGate.routeWindowEvent(
            event,
            in: self,
            activeMenuDragKind: pressState?.menuDragKind,
            pointerDidWake: pointerDidWake,
            pressedButtonsMask: pressedButtonsMask
        ) ?? .passthrough()

        switch event.type {
        case .scrollWheel:
            guard menuOutcome.shouldForward else {
                TooltipCenter.shared.dismissFromUserInteraction()
                return false
            }
            PointerHoverScrollState.shared.noteScrolled()
            return true

        case .leftMouseDown:
            if case .consumedByDismiss = menuOutcome {
                beginWindowPress(for: event, consumedByDismiss: true)
                TooltipCenter.shared.dismissFromUserInteraction()
                AppPointerShape.pointerMoved(in: self, at: event.locationInWindow)
            } else if case .passthrough(let menuDragKind) = menuOutcome {
                beginWindowPress(for: event, menuDragKind: menuDragKind)
                if menuDragKind == nil || menuDragKind == .descriptionPopover || menuDragKind == .colorPicker {
                    WorkbenchStaticTextSelectionCoordinator.shared.handleWindowLeftMouseDown(window: self, event: event)
                }
            }
            cancelFocusedTextInputIfOutside(at: event.locationInWindow)
            onMouseDownClearAccessibility?()
            return menuOutcome.shouldForward

        case .rightMouseDown:
            if case .consumed(let clearsAccessibility) = menuOutcome {
                beginWindowPress(for: event, consumedByDismiss: true)
                if clearsAccessibility { onMouseDownClearAccessibility?() }
                return false
            }
            onMouseDownClearAccessibility?()
            if isOccludedWorkbenchPoint(event.locationInWindow)
                || isPointInsideFocusedTextInput(at: event.locationInWindow)
            {
                beginWindowPress(for: event)
                return false
            }
            if !PointerHoverSession.hasActivePress(in: self),
               WorkbenchCardRightClickMonitor.dispatchRightMouseDown(event, in: self)
            {
                return false
            }
            beginWindowPress(for: event)
            return true

        case .otherMouseDown:
            guard menuOutcome.shouldForward else {
                beginWindowPress(for: event, consumedByDismiss: true)
                return false
            }
            beginWindowPress(for: event)
            onMouseDownClearAccessibility?()
            return true

        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            PointerHoverSession.noteButtonReleasedPreDispatch(releasingMask: event.pressedButtonBit, in: self)
            guard pressState?.consumedByDismiss != true, menuOutcome.shouldForward else { return false }
            if event.type == .leftMouseUp,
               case .consume = WorkbenchStaticTextSelectionCoordinator.shared.handleWindowLeftMouseUp(window: self, event: event)
            {
                return false
            }
            return true

        case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            if pressState?.consumedByDismiss == true
                || !menuOutcome.shouldForward
                || (event.type == .leftMouseDragged
                    && WorkbenchStaticTextSelectionCoordinator.shared.handleWindowLeftMouseDragged(window: self, event: event) == .consume)
            {
                handleMouseDraggedSync(for: event)
                return false
            }
            return true

        case .mouseMoved, .mouseEntered, .mouseExited, .cursorUpdate:
            return menuOutcome.shouldForward

        default:
            return true
        }
    }

    @MainActor
    private func handleSendEventPostDispatch(_ event: NSEvent) {
        if event.isPressUpEvent {
            finishMouseButtonReleaseIfNeeded(releasingMask: event.pressedButtonBit)
        } else if event.type == .mouseMoved, PointerHoverSession.hasActivePress(in: self) {
            finishMouseButtonReleaseIfNeeded()
        }
        if event.type == .leftMouseDown || event.type == .rightMouseDown {
            if hasFocusedTextInput { refreshFocusedTextInputInsertionPoint() }
        }
    }

    @MainActor
    private func beginWindowPress(
        for event: NSEvent,
        menuDragKind: PointerHoverPressState.MenuDragKind? = nil,
        consumedByDismiss: Bool = false
    ) {
        let mask = Int(NSEvent.pressedMouseButtons) | event.pressedButtonBit
        PointerHoverSession.beginPress(
            in: self,
            atWindowPoint: event.locationInWindow,
            buttonMask: mask,
            menuDragKind: menuDragKind,
            consumedByDismiss: consumedByDismiss
        )
    }

    @MainActor
    private func handleMouseDraggedSync(for event: NSEvent) {
        let mask = Int(NSEvent.pressedMouseButtons) | event.pressedButtonBit
        PointerHoverSession.handleWindowMouseDragged(in: self, at: event.locationInWindow, buttonMask: mask)
        AppPointerShape.pointerMoved(in: self, at: event.locationInWindow)
        onPointerDragged?()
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
        let shouldKeepFocus = MainActor.assumeIsolated {
            !isOccludedWorkbenchPoint(windowPoint) && (
                isPointInsideFocusedTextInput(at: windowPoint)
                    || isWindowBorderOrTitlebarInteraction(at: windowPoint)
                    || isScrollbarHit(at: windowPoint)
                    || EditableFocusPreservingView.containsActiveRegion(atWindowPoint: windowPoint, in: self)
            )
        }
        if !shouldKeepFocus {
            _ = makeFirstResponder(nil)
        }
    }

    @MainActor
    func containsPointInOpenCenteredOverlay(
        _ windowPoint: NSPoint,
        in contentRect: CGRect
    ) -> Bool {
        guard interfaceLayers?.hasOpenDialog == true,
              let dialogSize = interfaceLayers?.topDialogSize
        else {
            return false
        }
        let dialogRect = CGRect(
            x: contentRect.minX + (contentRect.width - dialogSize.width) / 2,
            y: contentRect.minY + (contentRect.height - dialogSize.height) / 2,
            width: dialogSize.width,
            height: dialogSize.height
        )
        return dialogRect.contains(windowPoint)
    }

    @MainActor
    private func isWindowBorderOrTitlebarInteraction(at windowPoint: NSPoint) -> Bool {
        if let closeButton = standardWindowButton(.closeButton),
           !closeButton.isHiddenOrHasHiddenAncestor,
           closeButton.convert(closeButton.bounds, to: nil).contains(windowPoint)
        {
            return false
        }
        for buttonType: NSWindow.ButtonType in [.miniaturizeButton, .zoomButton] {
            if let button = standardWindowButton(buttonType),
               !button.isHiddenOrHasHiddenAncestor,
               button.convert(button.bounds, to: nil).contains(windowPoint)
            {
                return button.isEnabled
            }
        }
        guard let contentView else {
            return false
        }
        let contentRect = contentView.convert(contentView.bounds, to: nil)
        if !contentRect.contains(windowPoint) {
            return true
        }
        if containsPointInOpenCenteredOverlay(windowPoint, in: contentRect) {
            return false
        }
        if CueSeekerNativeDragRegionView.containsActiveRegion(atWindowPoint: windowPoint, in: self) {
            return false
        }
        return containsVisibleDraggableView(at: windowPoint, in: contentView)
    }

    @MainActor
    private func containsVisibleDraggableView(at windowPoint: NSPoint, in view: NSView) -> Bool {
        guard !view.isHidden,
              view.alphaValue > 0.001,
              view.layer?.isHidden != true,
              (view.layer?.opacity ?? 1) > 0.001
        else {
            return false
        }
        if let draggable = view as? DraggableNSView {
            guard draggable.allowsHitTesting else { return false }
            let localPoint = draggable.convert(windowPoint, from: nil)
            return draggable.bounds.intersection(draggable.visibleRect).contains(localPoint)
        }
        for subview in view.subviews.reversed() {
            if containsVisibleDraggableView(at: windowPoint, in: subview) {
                return true
            }
        }
        return false
    }

    @MainActor
    private func isScrollbarHit(at windowPoint: NSPoint) -> Bool {
        guard let contentView else { return false }
        let hitView = contentView.superview?.hitTest(windowPoint)
            ?? contentView.hitTest(contentView.convert(windowPoint, from: nil))
        var current = hitView
        while let view = current {
            if view is TableScrollbarOverlayView || view is NSScroller {
                return true
            }
            if view === contentView {
                break
            }
            current = view.superview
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

    fileprivate static func allowsFirstResponderDuringMenuModality(_ responder: NSResponder?) -> Bool {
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
        in _: CueSeekerWindow
    ) -> Bool {
        allowsFirstResponderDuringMenuModality(responder)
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

    /// Whether the Workbench docked sidebar occupies the leading column at the given content width.
    var isWorkbenchDockedSidebarVisible: (CGFloat) -> Bool = { _ in false }

    @MainActor
    override func containsPointInOpenCenteredOverlay(
        _ windowPoint: NSPoint,
        in contentRect: CGRect
    ) -> Bool {
        if super.containsPointInOpenCenteredOverlay(windowPoint, in: contentRect) {
            return true
        }
        guard interfaceLayers?.isOpen(.commandPanel) == true else {
            return false
        }
        let panelWidth = min(
            WorkbenchControlMetrics.redesignCommandPanelMaxWidth,
            max(0, contentRect.width - WorkbenchControlMetrics.redesignCommandPanelViewportInset * 2)
        )
        let panelHeight = min(
            WorkbenchControlMetrics.redesignCommandPanelMaxHeight,
            max(0, contentRect.height - WorkbenchControlMetrics.redesignCommandPanelViewportInset * 2)
        )
        let panelRect = CGRect(
            x: contentRect.minX + (contentRect.width - panelWidth) / 2,
            y: contentRect.minY + (contentRect.height - panelHeight) / 2,
            width: panelWidth,
            height: panelHeight
        )
        return panelRect.contains(windowPoint)
    }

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
            if let container = sequence(first: textView as NSView, next: \.superview)
                .first(where: { $0 is WorkbenchTextAreaContainerView }) {
                return container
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

    @MainActor
    private static func editableInputInterfaceLayer(for view: NSView) -> InterfaceLayer? {
        if let field = view as? any WorkbenchManagedSingleLineTextField {
            return field.interfaceLayer
        }
        if let container = view as? WorkbenchTextAreaContainerView {
            return container.interfaceLayer
        }
        if let textView = view as? WorkbenchTextAreaNativeTextView {
            return textView.interfaceLayer
        }
        return nil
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
        if let selectable = view as? WorkbenchSelectableTextNSView,
           selectable.interfaceLayerContext.layer.isDialog,
           !isLayerCovered(selectable.interfaceLayerContext.layer)
        {
            return false
        }
        if let inputLayer = MainActor.assumeIsolated({ Self.editableInputInterfaceLayer(for: view) }),
           inputLayer.isDialog,
           !isLayerCovered(inputLayer)
        {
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
        if let inputLayer = MainActor.assumeIsolated({ Self.editableInputInterfaceLayer(for: target) }),
           inputLayer > .workbenchPage,
           !isLayerCovered(inputLayer),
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
    var isPressDragEvent: Bool { [.leftMouseDragged, .rightMouseDragged, .otherMouseDragged].contains(type) }
    var isPressUpEvent: Bool { [.leftMouseUp, .rightMouseUp, .otherMouseUp].contains(type) }
    var pressedButtonBit: Int {
        switch type {
        case .leftMouseDown, .leftMouseUp, .leftMouseDragged: 1
        case .rightMouseDown, .rightMouseUp, .rightMouseDragged: 2
        case .otherMouseDown, .otherMouseUp, .otherMouseDragged: 1 << min(max(buttonNumber, 2), 30)
        default: 0
        }
    }
}
