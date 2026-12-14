import AppKit
import Carbon.HIToolbox
import CueSeekerCore
import QuartzCore

private final class PointerMoveFrameProxy: NSObject {
    weak var window: CueSeekerWindow?
    init(_ window: CueSeekerWindow) { self.window = window }
    @objc func tick(_ sender: AnyObject) {
        MainActor.assumeIsolated {
            if let window { window.flushPendingPointerMoved() }
            else if #available(macOS 14.0, *), let link = sender as? CADisplayLink { link.invalidate() }
        }
    }
}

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
        let flags = PlaybackShortcutKey.normalizedModifiers(event.modifierFlags)
        return event.keyCode == UInt16(kVK_Escape) && !event.isARepeat && flags.isEmpty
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
        let flags = PlaybackShortcutKey.normalizedModifiers(modifierFlags)
        guard flags.intersection([.command, .control, .option]).isEmpty else { return false }
        if keyCode == MenuGate.tabKeyCode { return isAccessibilityActiveNow && !isSelectAreaFocusedNow }
        return keyCode == UInt16(kVK_Escape) && !flags.contains(.shift) && !isRepeat && wasAccessibilityActive && !isAccessibilityActiveNow
    }
}

/// Base window for CueSeeker windows (Main Window and Settings Window),
/// managing unified keyboard/key-equivalent/IME routing, text input focus
/// cancellation on outside clicks, and accessibility focus clearing on mouse down.
class CueSeekerWindow: NSWindow {
    @MainActor
    lazy var singleLineFieldEditor: WorkbenchSingleLineFieldEditor = {
        let editor = WorkbenchSingleLineFieldEditor()
        editor.isFieldEditor = true
        editor.isRichText = false
        editor.importsGraphics = false
        editor.allowsUndo = true
        editor.usesFontPanel = false
        _ = editor.layoutManager
        return editor
    }()

    private weak var pendingSecureFocusTarget: WorkbenchNativeSecureTextField?
    private var pendingSecureSelectedRange = NSRange(location: 0, length: 0)
    private var hadEditableFocusBeforeResignKey = false
    private var suppressesBecomeKeyAutoFocus = false
    @MainActor var hasPendingEditableFocusSnapshot: Bool { pendingSecureFocusTarget != nil }
    /// Returns whether the Command Panel root search field currently holds focus without open overlays/menus.
    var isCommandPanelRootSearchFocused: () -> Bool = { false }
    /// True synchronously while `super.sendEvent` dispatches a keyDown that began with active marked text.
    private(set) var isDispatchingMarkedTextKeyDown = false
    /// Set by the App once the interface layer registry exists.
    var isFocusLocked: () -> Bool = { false }
    weak var interfaceLayers: InterfaceLayerRegistry?
    private struct DeferredLeftMouseDown {
        let event: NSEvent
        let shouldClearInputAndAccessibility: Bool
    }

    nonisolated static let windowResizeEdgeBand: CGFloat = 6

    /// Clears any active keyboard/controller accessibility focus when the user clicks with the mouse.
    /// `clickedInsideFocusedTextInput` is true when a content-area left press landed inside the currently focused text input.
    var onMouseDownClearAccessibility: ((_ clickedInsideFocusedTextInput: Bool) -> Void)?
    private var deferredLeftMouseDown: DeferredLeftMouseDown?
    private var didStartWindowChromeDragDuringSendEvent = false
    private(set) var isPerformingWindowDrag = false
    private(set) var isLiveResizing = false
    private(set) var hoverGeometryGeneration: UInt64 = 0
    private(set) var isMouseInsideTrackingArea = false

    @MainActor
    func invalidateHoverGeometry() {
        hoverGeometryGeneration &+= 1
    }
    /// Hook run on pre-dispatch mouse down before view delivery (e.g. ending Settings shortcut recording).
    /// Returns true when pre-dispatch intercepted an active modal/recording session.
    var onPreDispatchMouseDown: ((NSEvent) -> Bool)?
    /// Hook run on window-level modifier flag changes (e.g. live modifier preview while recording shortcuts).
    var onFlagsChanged: ((NSEvent) -> Void)?
    /// Standard mouse side buttons (3 = Back, 4 = Forward) in Workbench and Settings windows.
    var onMouseSideNavigation: ((_ isForward: Bool) -> Bool)?
    /// Notifies listeners when held keyboard keys/modifiers change (e.g. playback hold-freeze release).
    var onKeyboardHoldStateChanged: ((_ activationState: ShortcutModifierActivationState, _ modifierFlags: NSEvent.ModifierFlags) -> Void)?
    private(set) var keyboardActivationState = ShortcutModifierActivationState()
    nonisolated(unsafe) private var keyboardStateMonitor: Any?
    /// Window-scoped close gate matching the window's close button (independent of titlebar visibility).
    var isWindowCloseAllowed: () -> Bool = { true }
    /// Unified window-level keyDown router evaluated before AppKit view dispatch.
    var onKeyDown: ((NSEvent) -> WindowKeyDownOutcome)?
    /// Window-level resignKey / app resign-active observer (e.g. releasing held inputs on focus loss).
    var onResignKey: (() -> Void)?
    /// Unified window-level key equivalent router (shortcut recording & playback ⌘ shortcuts).
    var onPerformKeyEquivalent: ((NSEvent) -> Bool)?
    /// Notifies listeners (e.g. Player UI idle-hide) of pointer drag movement across window dispatch and nested tracking loops.
    var onPointerDragged: (() -> Void)?
    /// Notifies listeners (e.g. Player UI post-resize outer grace band) of window pointer motion.
    var onPointerMoved: (() -> Void)?
    /// Notifies listeners when a window-chrome drag (live resize or titlebar move) begins or ends.
    var onWindowChromeDragChanged: ((_ isActive: Bool, _ isResize: Bool) -> Void)?
    var isSizeTransitionFrozen: () -> Bool = { false }
    var onBeginAnimatedFrameTransition: (_ startSize: CGSize, _ endSize: CGSize) -> Bool = { _, _ in false }
    var onEndAnimatedFrameTransition: (_ finalSize: CGSize) -> Void = { _ in }

    override func zoom(_ sender: Any?) {
        guard !MainActor.assumeIsolated({ isSizeTransitionFrozen() }) else { return }
        super.zoom(sender)
    }

    fileprivate var diagnosticWindowLabel: String {
        tooltipSurface == .settings ? "settings" : "main"
    }

    override func displayIfNeeded() {
        #if DEBUG
        if self is CueSeekerMainWindow,
           inLiveResize || MainActor.assumeIsolated({ isSizeTransitionFrozen() })
        {
            DebugGridScrollDiagnostics.notifyEffectiveHUDFrame(isContinuousTransition: true)
        }
        #endif
        DebugInteractionLatencyProbe.measureWindowDisplay(window: diagnosticWindowLabel) {
            super.displayIfNeeded()
        }
    }

    override func setFrame(_ frameRect: NSRect, display flag: Bool, animate animateFlag: Bool) {
        guard animateFlag, isVisible, !isMiniaturized, !styleMask.contains(.fullScreen),
              !MainActor.assumeIsolated({ isSizeTransitionFrozen() }),
              abs(frameRect.width - frame.width) > 0.5 || abs(frameRect.height - frame.height) > 0.5,
              MainActor.assumeIsolated({ onBeginAnimatedFrameTransition(frame.size, frameRect.size) })
        else {
            super.setFrame(frameRect, display: flag, animate: animateFlag)
            MainActor.assumeIsolated { invalidateHoverGeometry() }
            return
        }
        super.setFrame(frameRect, display: flag, animate: true)
        MainActor.assumeIsolated {
            invalidateHoverGeometry()
            onEndAnimatedFrameTransition(frame.size)
        }
    }

    override var acceptsMouseMovedEvents: Bool {
        get { super.acceptsMouseMovedEvents }
        set {
            if !super.acceptsMouseMovedEvents {
                super.acceptsMouseMovedEvents = true
            }
        }
    }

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
        isReleasedWhenClosed = false
        super.acceptsMouseMovedEvents = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleApplicationWillResignActive(_:)),
            name: NSApplication.willResignActiveNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleWillStartLiveResize(_:)),
            name: NSWindow.willStartLiveResizeNotification,
            object: self
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDidEndLiveResize(_:)),
            name: NSWindow.didEndLiveResizeNotification,
            object: self
        )
        keyboardStateMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.keyDown, .keyUp, .flagsChanged]
        ) { [weak self] event in
            MainActor.assumeIsolated { self?.observeKeyboardStateEvent(event) }
            return event
        }
    }

    private var pendingPointerMoveWindowPoint: CGPoint?
    nonisolated(unsafe) private var pointerMoveDisplayLink: AnyObject?
    nonisolated(unsafe) private var pointerMoveFallbackTimer: Timer?

    deinit {
        NotificationCenter.default.removeObserver(self)
        if let keyboardStateMonitor { NSEvent.removeMonitor(keyboardStateMonitor) }
        if #available(macOS 14.0, *), let link = pointerMoveDisplayLink as? CADisplayLink { link.invalidate() }
        pointerMoveFallbackTimer?.invalidate()
    }

    @MainActor
    func allowsKeyboardActivation(for event: NSEvent, flags: NSEvent.ModifierFlags) -> Bool {
        keyboardActivationState.allows(
            keyCode: event.keyCode,
            modifierFlags: flags,
            isRepeat: event.isARepeat
        )
    }

    @MainActor
    private func observeKeyboardStateEvent(_ event: NSEvent) {
        guard isKeyWindow, event.window == nil || event.window === self else { return }
        switch event.type {
        case .keyDown:
            keyboardActivationState.noteKeyDown(
                keyCode: event.keyCode,
                modifierFlags: event.modifierFlags,
                isRepeat: event.isARepeat
            )
        case .keyUp:
            keyboardActivationState.noteKeyUp(keyCode: event.keyCode)
            onKeyboardHoldStateChanged?(keyboardActivationState, event.modifierFlags)
        case .flagsChanged:
            keyboardActivationState.noteFlagsChanged(modifierFlags: event.modifierFlags)
            onKeyboardHoldStateChanged?(keyboardActivationState, event.modifierFlags)
        default:
            break
        }
    }

    override func performDrag(with event: NSEvent) {
        MainActor.assumeIsolated {
            beginWindowChromeDrag(isResize: false)
        }
        defer {
            MainActor.assumeIsolated {
                endWindowChromeDrag(isResize: false)
            }
        }
        super.performDrag(with: event)
    }

    @objc private func handleWillStartLiveResize(_ notification: Notification) {
        MainActor.assumeIsolated {
            beginWindowChromeDrag(isResize: true)
        }
    }

    @objc private func handleDidEndLiveResize(_ notification: Notification) {
        MainActor.assumeIsolated {
            endWindowChromeDrag(isResize: true)
        }
    }

    @MainActor
    private func beginWindowChromeDrag(isResize: Bool) {
        cancelPendingPointerMove()
        didStartWindowChromeDragDuringSendEvent = true
        if isResize {
            isLiveResizing = true
        } else {
            isPerformingWindowDrag = true
        }
        TooltipCenter.shared.hideImmediately(for: tooltipSurface)
        invalidateHoverGeometry()
        pointerController.invalidateAppliedCursorShape()
        WorkbenchStaticTextSelectionCoordinator.shared.cancelDragSessions(in: self, reapplyCursor: false)
        onWindowChromeDragChanged?(true, isResize)
    }

    @MainActor
    private func endWindowChromeDrag(isResize: Bool) {
        if isResize {
            isLiveResizing = false
        } else {
            isPerformingWindowDrag = false
        }
        invalidateHoverGeometry()
        pointerController.invalidateAppliedCursorShape()
        wasInNativeChromeHotzone = isResize || isNativeChromeHotzone(at: mouseLocationOutsideOfEventStream)
        WorkbenchStaticTextSelectionCoordinator.shared.cancelDragSessions(in: self, reapplyCursor: false)
        PointerHoverSession.invalidateTopmostWindowCache()
        let remainingButtonsMask = Int(NSEvent.pressedMouseButtons)
            & ~(NSApp?.currentEvent?.type == .leftMouseUp ? 1 : 0)
        if remainingButtonsMask == 0 {
            PointerHoverSession.endPressIfNeeded(in: self, clearsHover: false)
        }
        onWindowChromeDragChanged?(false, isResize)
        if !PointerHoverSession.hasActivePress(in: self) {
            PointerHoverScrollState.shared.syncAfterMouseButtonReleased(
                atScreenLocation: NSEvent.mouseLocation,
                in: self,
                recheckCards: true
            )
        }
    }

    @objc private func handleApplicationWillResignActive(_ notification: Notification) {
        MainActor.assumeIsolated {
            isMouseInsideTrackingArea = false
            wasInNativeChromeHotzone = false
            pointerController.invalidateAppliedCursorShape()
            if isKeyWindow {
                captureFocusStateBeforeResign()
            }
            keyboardActivationState.reset()
            onResignKey?()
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
        guard let secureField = field as? WorkbenchNativeSecureTextField else {
            return false
        }
        return pendingSecureFocusTarget === secureField
    }

    func refreshFocusedTextInputInsertionPoint() {
        guard let activeEditor = activeEditableTextView else {
            return
        }
        activeEditor.updateInsertionPointStateAndRestartTimer(true)
        activeEditor.needsDisplay = true
    }

    override func resignKey() {
        MainActor.assumeIsolated {
            isMouseInsideTrackingArea = false
            pointerController.invalidateAppliedCursorShape()
            captureFocusStateBeforeResign()
            keyboardActivationState.reset()
            onResignKey?()
        }
        super.resignKey()
    }

    override func becomeKey() {
        _ = MainActor.assumeIsolated { PointerHoverScrollState.shared }
        let hadEditableFocus = MainActor.assumeIsolated {
            hadEditableFocusBeforeResignKey || hasFocusedTextInput
        }
        let secureTarget = pendingSecureFocusTarget
        let secureRange = pendingSecureSelectedRange
        hadEditableFocusBeforeResignKey = false
        pendingSecureFocusTarget = nil
        pendingSecureSelectedRange = NSRange(location: 0, length: 0)

        suppressesBecomeKeyAutoFocus = !hadEditableFocus || secureTarget != nil
        super.becomeKey()
        suppressesBecomeKeyAutoFocus = false

        MainActor.assumeIsolated {
            if let secureTarget {
                restoreSecureFocusAfterBecomeKey(secureTarget, savedRange: secureRange)
            } else if !hadEditableFocus {
                if hasFocusedTextInput {
                    _ = makeFirstResponder(nil)
                }
            } else if let activeResponder = activeEditableTargetView,
                      !isEditableTargetValid(activeResponder)
            {
                _ = makeFirstResponder(nil)
            }
        }
        refreshFocusedTextInputInsertionPoint()
    }

    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        if suppressesBecomeKeyAutoFocus, let responder, responder !== self {
            // Suppress AppKit's speculative super.becomeKey() initial-first-responder assignment
            // so we neither flash wrong fields nor clear completed read-only selections (S-02 / S-17).
            return false
        }
        if responder == nil {
            let accepted = super.makeFirstResponder(nil)
            if accepted, pendingSecureFocusTarget != nil {
                MainActor.assumeIsolated {
                    clearPendingSecureFocusAndNotify()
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
                if responder !== self,
                   let pendingSecure = pendingSecureFocusTarget,
                   (activeFocusedTextField as? WorkbenchNativeSecureTextField) !== pendingSecure
                {
                    clearPendingSecureFocusAndNotify()
                }
                if hasFocusedTextInput {
                    WorkbenchStaticTextSelectionCoordinator.shared.clearReadOnlySelections(in: self)
                }
            }
        }
        return accepted
    }

    @MainActor
    private var activeEditableTargetView: NSView? {
        if let textAreaView = firstResponder as? WorkbenchTextAreaNativeTextView,
           textAreaView.window === self
        {
            return textAreaView
        }
        if let field = activeFocusedTextField, field.window === self {
            return field
        }
        return nil
    }

    @MainActor
    private func isEditableTargetValid(_ view: NSView) -> Bool {
        guard view.window === self, !view.isHiddenOrHasHiddenAncestor else {
            return false
        }
        if let control = view as? NSControl, !control.isEnabled {
            return false
        }
        if let textField = view as? NSTextField, !textField.isEditable {
            return false
        }
        if let textView = view as? NSTextView, !textView.isEditable {
            return false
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
    private func captureFocusStateBeforeResign() {
        if hasFocusedTextInput {
            hadEditableFocusBeforeResignKey = true
        }
        guard pendingSecureFocusTarget == nil else { return }
        if let secureField = activeFocusedTextField as? WorkbenchNativeSecureTextField,
           isEditableTargetValid(secureField)
        {
            pendingSecureFocusTarget = secureField
            let editor = secureField.currentEditor() as? NSTextView
            pendingSecureSelectedRange = editor?.selectedRange() ?? NSRange(location: 0, length: 0)
        }
    }

    @MainActor
    private func clearPendingSecureFocusAndNotify() {
        guard let previousSecure = pendingSecureFocusTarget else { return }
        pendingSecureFocusTarget = nil
        pendingSecureSelectedRange = NSRange(location: 0, length: 0)
        if !previousSecure.isCurrentlyFocused {
            previousSecure.didEndEditingCleanup()
            previousSecure.onFocusChange?(false)
        }
    }

    @MainActor
    private func isCurrentLeftMouseDownInside(_ secureField: WorkbenchNativeSecureTextField) -> Bool {
        guard let event = NSApp?.currentEvent,
              event.type == .leftMouseDown,
              event.window === self
        else {
            return false
        }
        let hitTarget: NSView = (secureField.containerOverlay?.window === self ? secureField.containerOverlay : nil)
            ?? secureField
        let localPoint = hitTarget.convert(event.locationInWindow, from: nil)
        return hitTarget.bounds.contains(localPoint)
    }

    @MainActor
    private func restoreSecureFocusAfterBecomeKey(
        _ secureField: WorkbenchNativeSecureTextField,
        savedRange: NSRange
    ) {
        guard isEditableTargetValid(secureField) else {
            secureField.didEndEditingCleanup()
            secureField.onFocusChange?(false)
            return
        }
        if isCurrentLeftMouseDownInside(secureField) {
            // Left-clicking directly into the background password field discards the prior
            // dot selection and lets the activating mouseDown position the caret cleanly.
            return
        }
        if !secureField.isCurrentlyFocused {
            let customCell = secureField.cell as? any WorkbenchSingleLineEditableCell
            let previousSelectAll = customCell?.selectsAllOnEditSessionStart ?? false
            customCell?.selectsAllOnEditSessionStart = false
            let accepted = makeFirstResponder(secureField)
            customCell?.selectsAllOnEditSessionStart = previousSelectAll
            guard accepted else {
                secureField.didEndEditingCleanup()
                secureField.onFocusChange?(false)
                return
            }
        }
        if let editor = secureField.currentEditor() as? NSTextView {
            secureField.applyTextStyle(to: editor)
            let length = (editor.string as NSString).length
            let loc = min(max(0, savedRange.location), length)
            let len = min(max(0, savedRange.length), length - loc)
            let clamped = NSRange(location: loc, length: len)
            editor.setSelectedRange(clamped)
            editor.scrollRangeToVisible(clamped)
        }
        secureField.onFocusChange?(true)
    }

    @MainActor
    var canPerformWindowClose: Bool {
        styleMask.contains(.closable)
            && attachedSheet == nil
            && isWindowCloseAllowed()
    }

    override func performClose(_ sender: Any?) {
        let allowed = MainActor.assumeIsolated { canPerformWindowClose }
        guard allowed else {
            NSSound.beep()
            return
        }
        if delegate?.windowShouldClose?(self) == false {
            return
        }
        close()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return super.performKeyEquivalent(with: event) }
        MainActor.assumeIsolated { flushPendingPointerMoved() }
        let flags = PlaybackShortcutKey.normalizedModifiers(event.modifierFlags)
        if let onPerformKeyEquivalent, MainActor.assumeIsolated({ onPerformKeyEquivalent(event) }) {
            MainActor.assumeIsolated { TooltipCenter.shared.hideImmediately(for: tooltipSurface) }
            return true
        }
        // Unhandled Esc (bare or modified) routes exclusively through sendEvent's modal barrier so
        // SwiftUI `.keyboardShortcut(.cancelAction)` never bypasses IME, focus rings, or menus.
        if event.keyCode == UInt16(kVK_Escape) {
            return false
        }
        // Block default ⌘. cancellation so it neither exits fullscreen nor triggers
        // SwiftUI `.keyboardShortcut(.cancelAction)` (custom ⌘. bindings run above).
        if flags == .command, event.keyCode == UInt16(kVK_ANSI_Period) {
            MainActor.assumeIsolated { TooltipCenter.shared.hideImmediately(for: tooltipSurface) }
            return true
        }
        if flags.contains(.command) {
            MainActor.assumeIsolated { TooltipCenter.shared.hideImmediately(for: tooltipSurface) }
        }
        if flags == .command, event.keyCode == UInt16(kVK_ANSI_A) {
            guard MainActor.assumeIsolated({ Self.isEditableTextInputFocused(in: self) }) else { return false }
        }
        if flags == .command, event.keyCode == UInt16(kVK_ANSI_C),
           MainActor.assumeIsolated({ Self.copyActiveSelection(in: self) })
        {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) {}

    @IBAction func copy(_ sender: Any?) {
        _ = MainActor.assumeIsolated {
            Self.copyActiveSelection(in: self)
        }
    }

    override func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(NSWindow.performClose(_:)) {
            return MainActor.assumeIsolated { canPerformWindowClose }
        }
        if menuItem.action == #selector(NSText.copy(_:)) {
            return MainActor.assumeIsolated {
                Self.canCopyActiveSelection(in: self)
            }
        }
        if menuItem.action == #selector(NSWindow.toggleFullScreen(_:)) {
            let allowedBySuper = super.validateMenuItem(menuItem)
            return MainActor.assumeIsolated {
                menuItem.title = L(
                    styleMask.contains(.fullScreen)
                        ? "menu.view.exit_full_screen"
                        : "menu.view.enter_full_screen"
                )
                return allowedBySuper && !isSizeTransitionFrozen()
            }
        }
        return super.validateMenuItem(menuItem)
    }

    @MainActor
    static func canCopyActiveSelection(in window: NSWindow?) -> Bool {
        guard let window,
              !Self.isEditableTextInputFocused(in: window)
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
              !Self.isEditableTextInputFocused(in: window)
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
    private var wasInNativeChromeHotzone = false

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
            if event.isPressDragEvent || event.isPressUpEvent { flushPendingPointerMoved() }
            guard PointerHoverSession.hasActivePress(in: self) else { return }
            if event.isPressDragEvent {
                _ = PointerHoverScrollState.shared.notePointerMoved(
                    atScreenLocation: NSEvent.mouseLocation,
                    for: tooltipSurface
                )
                handleMouseDraggedSync(for: event)
            } else if event.isPressUpEvent {
                PointerHoverSession.noteButtonReleasedPreDispatch(releasingMask: event.pressedButtonBit, in: self)
                finishMouseButtonReleaseIfNeeded(releasingMask: event.pressedButtonBit)
            }
        }
    }

    @MainActor
    func handleRootTrackingMouseEntered(_ event: NSEvent) {
        isMouseInsideTrackingArea = true
        PointerHoverSession.invalidateTopmostWindowCache()
        handleRootTrackingPointerEvent(event)
    }

    @MainActor
    func handleRootTrackingPointerEvent(_ event: NSEvent, respectDispatchGuard: Bool = false) {
        isMouseInsideTrackingArea = true
        guard !respectDispatchGuard || !isDispatchingSendEventMouseMove, !isWindowChromeDragging else { return }
        _ = PointerHoverScrollState.shared.notePointerMoved(
            atScreenLocation: NSEvent.mouseLocation,
            for: tooltipSurface,
            deferWindowEvaluation: true
        )
        scheduleCoalescedPointerMoved(atWindowPoint: event.locationInWindow)
    }

    @MainActor
    func handleRootTrackingMouseExited(_ event: NSEvent) {
        flushPendingPointerMoved()
        isMouseInsideTrackingArea = false
        guard !PointerHoverSession.hasActivePress(in: self), !isWindowChromeDragging else { return }
        PointerHoverSession.invalidateTopmostWindowCache()
        let isOwner = PointerHoverSession.isTopmostWindowOwner(self)
        let pt: CGPoint? = isOwner ? event.locationInWindow : nil
        TableScrollbarOverlayView.syncPointerMoved(in: self, atWindowPoint: pt)
        PlaybackCollagePreviewScrollContainerView.syncPointerMoved(in: self, atWindowPoint: pt)
        if isOwner {
            PointerHoverSession.evaluateWindow(self, atWindowPoint: event.locationInWindow)
            SubtitleTableView.Coordinator.evaluatePointerMoved(in: self, atWindowPoint: event.locationInWindow)
            AppPointerShape.pointerMoved(in: self, at: event.locationInWindow)
        } else {
            PointerHoverSession.evaluateWindowIfNeededForExit(self)
            SubtitleTableView.Coordinator.clearHoverIfNeededForExit(in: self)
            AppPointerShape.reset(in: self)
            if TooltipCenter.shared.activeItem(for: tooltipSurface) != nil
                || TooltipCenter.shared.hoveredTarget(for: tooltipSurface) != nil
            {
                TooltipCenter.shared.dismiss(for: tooltipSurface)
            }
        }
    }

    @MainActor
    private func scheduleCoalescedPointerMoved(atWindowPoint windowPoint: CGPoint) {
        guard !isWindowChromeDragging else { cancelPendingPointerMove(); return }
        pendingPointerMoveWindowPoint = windowPoint
        if #available(macOS 14.0, *) {
            if let link = pointerMoveDisplayLink as? CADisplayLink { if link.isPaused { link.isPaused = false }; return }
            if isVisible {
                let link = displayLink(target: PointerMoveFrameProxy(self), selector: #selector(PointerMoveFrameProxy.tick(_:)))
                link.add(to: .main, forMode: .common); link.isPaused = false; pointerMoveDisplayLink = link; return
            }
        }
        guard pointerMoveFallbackTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / Double(max(60, screen?.maximumFramesPerSecond ?? 60)), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.flushPendingPointerMoved() }
        }
        timer.tolerance = 0; RunLoop.main.add(timer, forMode: .common); pointerMoveFallbackTimer = timer
    }

    @MainActor
    fileprivate func flushPendingPointerMoved() {
        let point = pendingPointerMoveWindowPoint
        cancelPendingPointerMove()
        if let point { handleUnifiedPointerMoved(atWindowPoint: point) }
    }

    @MainActor
    private func cancelPendingPointerMove() {
        pendingPointerMoveWindowPoint = nil
        if #available(macOS 14.0, *), let link = pointerMoveDisplayLink as? CADisplayLink, !link.isPaused { link.isPaused = true }
        pointerMoveFallbackTimer?.invalidate(); pointerMoveFallbackTimer = nil
    }

    @MainActor
    private func handleUnifiedPointerMoved(atWindowPoint windowPoint: CGPoint) {
        guard !isWindowChromeDragging else { return }
        PointerHoverSession.evaluateWindow(self, atWindowPoint: windowPoint)
        SubtitleTableView.Coordinator.evaluatePointerMoved(in: self, atWindowPoint: windowPoint)
        TableScrollbarOverlayView.syncPointerMoved(in: self, atWindowPoint: windowPoint)
        PlaybackChromeTrackingNSView.syncPointerMoved(in: self, atWindowPoint: windowPoint)
        PlaybackCollagePreviewScrollContainerView.syncPointerMoved(in: self, atWindowPoint: windowPoint)
        AppPointerShape.pointerMoved(in: self, at: windowPoint)
        onPointerMoved?()
        if !PointerHoverScrollState.shared.isHoverSuppressed(in: self) {
            TooltipCenter.shared.notePointerMoved(for: tooltipSurface)
        }
    }

    override func sendEvent(_ event: NSEvent) {
        let shouldDispatch = MainActor.assumeIsolated { handleSendEventPreDispatch(event) }
        if event.type == .mouseMoved {
            let (forwardSuper, didLeaveChrome) = MainActor.assumeIsolated { () -> (Bool, Bool) in
                let inChrome = isNativeChromeHotzone(at: event.locationInWindow)
                let didLeave = wasInNativeChromeHotzone && !inChrome
                wasInNativeChromeHotzone = inChrome
                return (inChrome || didLeave, didLeave)
            }
            if forwardSuper { isDispatchingSendEventMouseMove = true; super.sendEvent(event); isDispatchingSendEventMouseMove = false }
            MainActor.assumeIsolated {
                if didLeaveChrome { PointerHoverSession.invalidateTopmostWindowCache(); pointerController.invalidateAppliedCursorShape() }
                if shouldDispatch {
                    isMouseInsideTrackingArea = true
                    if didLeaveChrome { cancelPendingPointerMove(); handleUnifiedPointerMoved(atWindowPoint: event.locationInWindow) }
                    else { scheduleCoalescedPointerMoved(atWindowPoint: event.locationInWindow) }
                } else {
                    cancelPendingPointerMove(); TableScrollbarOverlayView.syncPointerMoved(in: self, atWindowPoint: event.locationInWindow)
                    if didLeaveChrome { pointerController.reevaluate(at: event.locationInWindow) }
                }
            }
        } else if shouldDispatch {
            if event.type == .keyDown {
                isDispatchingMarkedTextKeyDown = MainActor.assumeIsolated { hasUncoveredMarkedText() }
                defer { isDispatchingMarkedTextKeyDown = false }
                super.sendEvent(event)
            } else {
                super.sendEvent(event)
            }
            if event.isPressDragEvent { MainActor.assumeIsolated { handleMouseDraggedSync(for: event) } }
        } else if event.type == .cursorUpdate, MainActor.assumeIsolated({ wasInNativeChromeHotzone || isNativeChromeHotzone(at: event.locationInWindow) }) {
            super.sendEvent(event)
        }
        MainActor.assumeIsolated { handleSendEventPostDispatch(event) }
    }

    @MainActor
    private func handleSendEventPreDispatch(_ event: NSEvent) -> Bool {
        if [.leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseUp, .rightMouseUp, .otherMouseUp,
            .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .scrollWheel, .keyDown, .mouseExited].contains(event.type) {
            flushPendingPointerMoved()
        }
        if event.type == .flagsChanged {
            onFlagsChanged?(event)
            return true
        }
        if event.type == .keyDown {
            var preservesTooltip = false
            defer {
                if !preservesTooltip {
                    TooltipCenter.shared.hideImmediately(for: tooltipSurface)
                }
            }
            if hasUncoveredMarkedText() { return true }
            let outcome = onKeyDown?(event) ?? .unhandled
            preservesTooltip = outcome.preservesTooltip
            return !outcome.handled
        }
        var didInterceptInPreDispatch = false
        if [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type) {
            PointerHoverSession.invalidateTopmostWindowCache()
            MenuHighlightModel.clearArmedNonPointerMenuOpen()
            if !isSizeTransitionFrozen() {
                didInterceptInPreDispatch = onPreDispatchMouseDown?(event) ?? false
            }
            TooltipCenter.shared.hideImmediately(for: tooltipSurface)
        }
        let pressState = PointerHoverSession.pressState(in: self)
        let pointerDidWake: Bool = switch event.type {
        case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .mouseMoved:
            isWindowChromeDragging
                ? !PointerHoverScrollState.shared.suppressedSurfaces.contains(tooltipSurface)
                : PointerHoverScrollState.shared.notePointerMoved(
                    atScreenLocation: NSEvent.mouseLocation,
                    for: tooltipSurface,
                    deferWindowEvaluation: true
                )
        default:
            true
        }
        let pressedButtonsMask = event.type == .mouseMoved ? 0
            : (event.isPressUpEvent
                ? Int(NSEvent.pressedMouseButtons)
                : (Int(NSEvent.pressedMouseButtons) | event.pressedButtonBit))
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
                TooltipCenter.shared.hideImmediately(for: tooltipSurface)
                return false
            }
            PointerHoverScrollState.shared.noteScrolled(for: tooltipSurface)
            return true

        case .leftMouseDown:
            deferredLeftMouseDown = nil
            didStartWindowChromeDragDuringSendEvent = false
            if isSizeTransitionFrozen() {
                let point = event.locationInWindow
                let closeHit = standardWindowButton(.closeButton).map {
                    $0.isEnabled && !$0.isHiddenOrHasHiddenAncestor && $0.convert($0.bounds, to: nil).contains(point)
                } ?? false
                let passthrough = (!isOccludedWorkbenchPoint(point) && isPointInsideFocusedTextInput(at: point))
                    || closeHit
                beginWindowPress(for: event, consumedByDismiss: !passthrough)
                return passthrough
            }
            let point = event.locationInWindow
            if case .consumedByDismiss = menuOutcome {
                beginWindowPress(for: event, consumedByDismiss: true)
                AppPointerShape.pointerMoved(in: self, at: point)
                cancelFocusedTextInputIfOutside(at: point)
                onMouseDownClearAccessibility?(false)
                return false
            }
            if case .passthrough(let menuDragKind) = menuOutcome {
                beginWindowPress(for: event, menuDragKind: menuDragKind)
                let isBorderOrTitlebar = menuDragKind == nil && isWindowBorderOrTitlebarInteraction(at: point)
                let isResizeEdge = menuDragKind == nil && !isBorderOrTitlebar && isWindowResizeEdgeCandidate(at: point)
                let shouldRouteTextSelection = !isBorderOrTitlebar
                    && (menuDragKind == nil || menuDragKind == .descriptionPopover || menuDragKind == .colorPicker)
                let keepsAccessibility = menuDragKind == .menuScrollbar
                    || isBorderOrTitlebar
                    || isScrollbarHit(at: point)
                if isResizeEdge {
                    deferredLeftMouseDown = DeferredLeftMouseDown(
                        event: event,
                        shouldClearInputAndAccessibility: !keepsAccessibility
                    )
                } else {
                    if shouldRouteTextSelection {
                        WorkbenchStaticTextSelectionCoordinator.shared.handleWindowLeftMouseDown(window: self, event: event)
                    }
                    if !keepsAccessibility {
                        clearInputAndAccessibilityForLeftMouseDown(at: point)
                    }
                }
                return true
            }
            return false

        case .rightMouseDown:
            if case .consumed = menuOutcome {
                beginWindowPress(for: event, consumedByDismiss: true)
                return false
            }
            if isSizeTransitionFrozen() {
                beginWindowPress(for: event, consumedByDismiss: true)
                return false
            }
            if isOccludedWorkbenchPoint(event.locationInWindow)
                || isPointInsideFocusedTextInput(at: event.locationInWindow)
            {
                beginWindowPress(for: event)
                return false
            }
            if !PointerHoverSession.hasActivePress(in: self),
               WorkbenchCardInteractionProbeView.dispatchRightMouseDown(event, in: self)
            {
                onMouseDownClearAccessibility?(false)
                return false
            }
            beginWindowPress(for: event)
            return true

        case .otherMouseDown:
            guard menuOutcome.shouldForward, !isSizeTransitionFrozen(), !didInterceptInPreDispatch else {
                beginWindowPress(for: event, consumedByDismiss: true)
                return false
            }
            if !PointerHoverSession.hasActivePress(in: self),
               handleOtherMouseDown(event)
            {
                beginWindowPress(for: event, consumedByDismiss: true)
                return false
            }
            beginWindowPress(for: event)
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
        if event.type == .leftMouseDown {
            let consumedLeftMouseUpSynchronously = NSApp?.currentEvent?.type == .leftMouseUp
            let wasWindowChromeDrag = didStartWindowChromeDragDuringSendEvent
                || isWindowChromeDragging
                || consumedLeftMouseUpSynchronously
            didStartWindowChromeDragDuringSendEvent = false
            if let deferred = deferredLeftMouseDown {
                deferredLeftMouseDown = nil
                if !wasWindowChromeDrag {
                    if !WorkbenchStaticTextSelectionCoordinator.shared.hasArmedOrActiveFlowDrag(in: self) {
                        WorkbenchStaticTextSelectionCoordinator.shared.handleWindowLeftMouseDown(
                            window: self,
                            event: deferred.event
                        )
                    }
                    if deferred.shouldClearInputAndAccessibility {
                        clearInputAndAccessibilityForLeftMouseDown(at: deferred.event.locationInWindow)
                    }
                }
            }
            if consumedLeftMouseUpSynchronously {
                pointerController.invalidateAppliedCursorShape()
                wasInNativeChromeHotzone = wasInNativeChromeHotzone || isNativeChromeHotzone(at: event.locationInWindow)
                WorkbenchStaticTextSelectionCoordinator.shared.cancelDragSessions(in: self, reapplyCursor: false)
                if PointerHoverSession.hasActivePress(in: self) {
                    finishMouseButtonReleaseIfNeeded(releasingMask: event.pressedButtonBit)
                }
            }
        }
        if event.isPressUpEvent {
            finishMouseButtonReleaseIfNeeded(releasingMask: event.pressedButtonBit)
        } else if event.type == .mouseMoved, PointerHoverSession.hasActivePress(in: self) {
            finishMouseButtonReleaseIfNeeded()
        }
    }

    @MainActor
    private func clearInputAndAccessibilityForLeftMouseDown(at point: NSPoint) {
        let clickedInsideFocusedTextInput = !isOccludedWorkbenchPoint(point)
            && isPointInsideFocusedTextInput(at: point)
        cancelFocusedTextInputIfOutside(at: point)
        onMouseDownClearAccessibility?(clickedInsideFocusedTextInput)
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
        if PointerHoverSession.hasActiveScrollbarDrag(in: self) {
            PointerHoverSession.updateScrollbarDragMaskIfNeeded(in: self, buttonMask: mask)
            onPointerDragged?()
            return
        }
        PointerHoverSession.handleWindowMouseDragged(in: self, at: event.locationInWindow, buttonMask: mask)
        if PointerHoverSession.pressState(in: self)?.isContinuousTextDragLiveHoverActive == true {
            CardHighlightModel.syncAllForPointerStateChange()
            SubtitleTableView.Coordinator.evaluatePointerMoved(in: self, atWindowPoint: event.locationInWindow)
        }
        AppPointerShape.pointerMoved(in: self, at: event.locationInWindow)
        onPointerDragged?()
    }

    @MainActor
    private func finishMouseButtonReleaseIfNeeded(releasingMask: Int = 0) {
        guard (Int(NSEvent.pressedMouseButtons) & ~releasingMask) == 0 else { return }
        pointerController.invalidateAppliedCursorShape()
        PointerHoverSession.endPressIfNeeded(in: self, clearsHover: false)
        PointerHoverScrollState.shared.syncAfterMouseButtonReleased(
            atScreenLocation: NSEvent.mouseLocation,
            in: self,
            recheckCards: true
        )
    }

    @MainActor
    func isOccludedWorkbenchPoint(_ windowPoint: CGPoint) -> Bool { false }

    @MainActor
    func handleOtherMouseDown(_ event: NSEvent) -> Bool {
        switch event.buttonNumber {
        case 3:
            return onMouseSideNavigation?(false) ?? false
        case 4:
            return onMouseSideNavigation?(true) ?? false
        default:
            return false
        }
    }

    func cancelFocusedTextInputIfOutside(at windowPoint: NSPoint) {
        guard hasFocusedTextInput else {
            return
        }
        let shouldKeepFocus = MainActor.assumeIsolated {
            if isCommandPanelRootSearchFocused() {
                return true
            }
            return !isOccludedWorkbenchPoint(windowPoint) && (
                isPointInsideFocusedTextInput(at: windowPoint)
                    || isWindowBorderOrTitlebarInteraction(at: windowPoint)
                    || isScrollbarHit(at: windowPoint)
            )
        }
        if !shouldKeepFocus {
            _ = makeFirstResponder(nil)
        }
    }

    @MainActor
    private func containsPointInOpenDialog(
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

    static func isWindowResizeEdgeCandidate(
        at windowPoint: CGPoint,
        contentRect: CGRect,
        isResizable: Bool,
        isFullScreen: Bool,
        includeOuterBand: Bool = false
    ) -> Bool {
        guard isResizable, !isFullScreen, !contentRect.isEmpty else { return false }
        if !contentRect.contains(windowPoint) {
            return includeOuterBand && contentRect.insetBy(dx: -12, dy: -12).contains(windowPoint)
        }
        let left = windowPoint.x - contentRect.minX, right = contentRect.maxX - windowPoint.x
        let bottom = windowPoint.y - contentRect.minY, top = contentRect.maxY - windowPoint.y
        return left <= windowResizeEdgeBand || right <= windowResizeEdgeBand
            || bottom <= windowResizeEdgeBand || top <= windowResizeEdgeBand
            || ((left <= 14 || right <= 14) && (bottom <= 14 || top <= 14))
    }

    static func isNativeChromeHotzone(at windowPoint: CGPoint, contentRect: CGRect, trafficLightBounds: CGRect?, isResizable: Bool, isFullScreen: Bool) -> Bool {
        guard !isFullScreen else { return false }
        if trafficLightBounds?.insetBy(dx: -8, dy: -8).contains(windowPoint) == true { return true }
        return isWindowResizeEdgeCandidate(at: windowPoint, contentRect: contentRect, isResizable: isResizable, isFullScreen: false, includeOuterBand: true)
    }

    @MainActor
    private func visibleTrafficLightBounds() -> CGRect? {
        guard !styleMask.contains(.fullScreen) else { return nil }
        let union = ([.closeButton, .miniaturizeButton, .zoomButton] as [NSWindow.ButtonType]).reduce(CGRect.null) { acc, type in
            guard let b = standardWindowButton(type), b.window === self, !b.isHiddenOrHasHiddenAncestor else { return acc }
            return acc.union(b.convert(b.bounds, to: nil))
        }
        return union.isNull ? nil : union
    }

    @MainActor
    func isWindowResizeEdgeCandidate(at windowPoint: NSPoint, includeOuterBand: Bool = false) -> Bool {
        guard visibleTrafficLightBounds()?.contains(windowPoint) != true, let contentView else { return false }
        return Self.isWindowResizeEdgeCandidate(at: windowPoint, contentRect: contentView.convert(contentView.bounds, to: nil), isResizable: styleMask.contains(.resizable), isFullScreen: styleMask.contains(.fullScreen), includeOuterBand: includeOuterBand)
    }

    @MainActor
    private func isNativeChromeHotzone(at windowPoint: NSPoint) -> Bool {
        guard attachedSheet == nil else { return true }
        return Self.isNativeChromeHotzone(at: windowPoint, contentRect: contentView.map { $0.convert($0.bounds, to: nil) } ?? .zero, trafficLightBounds: visibleTrafficLightBounds(), isResizable: styleMask.contains(.resizable), isFullScreen: styleMask.contains(.fullScreen))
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
        if containsPointInOpenDialog(windowPoint, in: contentRect) {
            return false
        }
        if CueSeekerNativeDragRegionView.containsActiveRegion(atWindowPoint: windowPoint, in: self) {
            return false
        }
        var candidate = contentView.superview?.hitTest(windowPoint)
            ?? contentView.hitTest(contentView.convert(windowPoint, from: nil))
        while let view = candidate {
            if let draggable = view as? DraggableNSView, draggable.allowsHitTesting {
                return true
            }
            if view === contentView {
                break
            }
            candidate = view.superview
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

    @MainActor
    static func dropCoveredFirstResponderIfNeeded() {
        // If a covered view somehow holds first responder, drop the orphaned focus
        // so covered fields cannot receive keystrokes.
        let activeWindow = NSApplication.shared.keyWindow
            ?? NSApplication.shared.windows.first { $0 is CueSeekerMainWindow }
        if let window = activeWindow as? CueSeekerMainWindow,
           let view = window.firstResponder as? NSView,
           window.isWorkbenchCovered(),
           !window.isUncovered(view) {
            _ = window.makeFirstResponder(nil)
        }
    }

    @MainActor
    static func isEditableTextInputFocused(in window: NSWindow? = nil) -> Bool {
        let activeWindow = window
            ?? activeKeyWindow
            ?? NSApplication.shared.windows.first { $0 is CueSeekerMainWindow }
        guard let firstResponder = activeWindow?.firstResponder else {
            return false
        }

        if let mainWindow = activeWindow as? CueSeekerMainWindow,
           mainWindow.isBehindDialog(firstResponder) {
            return false
        }

        if let view = firstResponder as? NSView {
            if let mainWindow = view.window as? CueSeekerMainWindow,
               mainWindow.isWorkbenchCovered(),
               !mainWindow.isUncovered(view) {
                return false
            }
        }

        if let textView = firstResponder as? NSTextView {
            return textView.isEditable
        }

        if let textField = firstResponder as? NSTextField {
            return textField.isEditable
        }

        if let view = firstResponder as? NSView {
            return view.ancestorOrSelfContainsEditableTextInput
        }

        return false
    }

    @MainActor
    static func canCopyTextSelection(in window: NSWindow? = nil) -> Bool {
        if let targetWindow = window ?? activeKeyWindow {
            return canCopyActiveSelection(in: targetWindow)
        }
        return false
    }

    @MainActor
    static func hasMarkedTextInFocusedEditor(in window: NSWindow? = nil) -> Bool {
        let activeWindow = window
            ?? activeKeyWindow
            ?? NSApplication.shared.windows.first { $0 is CueSeekerMainWindow }
        if let cueWindow = activeWindow as? CueSeekerWindow {
            return cueWindow.hasUncoveredMarkedText()
        }
        return (activeWindow?.firstResponder as? NSTextView)?.hasMarkedText() ?? false
    }
}

private extension NSView {
    var ancestorOrSelfContainsEditableTextInput: Bool {
        if let textView = self as? NSTextView {
            return textView.isEditable
        }

        if let textField = self as? NSTextField {
            return textField.isEditable
        }

        var ancestor = superview
        while let current = ancestor {
            if let textView = current as? NSTextView {
                return textView.isEditable
            }

            if let textField = current as? NSTextField {
                return textField.isEditable
            }
            ancestor = current.superview
        }

        return false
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
        if let inputLayer = MainActor.assumeIsolated({ InterfaceLayerRegistry.editableInputLayer(for: view) }),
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
        if let inputLayer = MainActor.assumeIsolated({ InterfaceLayerRegistry.editableInputLayer(for: target) }),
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

extension NSWindow {
    @MainActor
    var isWindowChromeDragging: Bool {
        if let cueWindow = self as? CueSeekerWindow,
           cueWindow.isPerformingWindowDrag || cueWindow.isLiveResizing
        {
            return true
        }
        return inLiveResize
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
