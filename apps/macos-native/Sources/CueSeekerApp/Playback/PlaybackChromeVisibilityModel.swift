import AppKit
import SwiftUI

/// The playback page's only owner of Player UI visibility and of the pointer.
///
/// Authoritative rules: `docs/human/requirements/20260912-UI-Player UI And
/// Pointer Visibility Rules.md`, mirrored in
/// `docs/product/12_liquid_glass_ux_mapping.md` §10.4.
///
/// Player UI is the top bar, the bottom control bar and their menus. A hidden
/// pointer always means a hidden Player UI. The pointer is hidden only while
/// this model governs it: the playback window has focus, no same-window layer
/// is open, and the pointer is inside the player area. Leaving governance
/// shows the pointer; the Player UI comes back only with pointer movement
/// inside the governed area.
///
/// The idle countdown is a condition, not an event. It runs while the window
/// has focus, the pointer is inside the player area and on no clickable
/// control, no layer is open, no drag of the progress bar or the volume
/// slider is in progress, and there is still something to hide. Any change re-evaluates it; pointer movement restarts
/// it. Clicks, the wheel and the keyboard are not movement.
@MainActor
final class PlaybackChromeVisibilityModel: ObservableObject {
    @Published private(set) var isPlayerUIVisible = true
    @Published private(set) var isPointerVisible = true

    /// AppKit answers these in the App; tests answer them directly.
    var hasWindowFocus: (NSWindow) -> Bool = {
        NSApp.isActive && $0.isKeyWindow
    }
    var pointerScreenLocation: () -> NSPoint = { NSEvent.mouseLocation }
    var isPointerOverPlayerWindow: (NSWindow, NSPoint) -> Bool = { window, screenPoint in
        NSWindow.windowNumber(
            at: screenPoint,
            belowWindowWithWindowNumber: 0
        ) == window.windowNumber
    }

    /// Pure geometry check for the post-resize outer grace band immediately
    /// outside the non-fullscreen window frame.
    nonisolated static func isPointInOuterResizeGraceBand(
        _ screenPoint: CGPoint,
        windowFrame: CGRect,
        isFullScreen: Bool,
        bandWidth: CGFloat = CueSeekerWindow.windowResizeEdgeBand
    ) -> Bool {
        guard !isFullScreen,
              bandWidth > 0,
              !windowFrame.isNull,
              !windowFrame.isEmpty
        else {
            return false
        }
        return !windowFrame.contains(screenPoint)
            && windowFrame.insetBy(dx: -bandWidth, dy: -bandWidth).contains(screenPoint)
    }

    /// Pure WindowServer Z-order check: a point is unoccluded above `windowNumber`
    /// iff either `windowNumber` itself is topmost or the topmost window at that
    /// point is the same window found below `windowNumber`.
    nonisolated static func isUnoccludedAboveWindow(
        windowNumber: Int,
        topmostWindowNumberAtPoint: Int,
        windowNumberBelowTarget: Int
    ) -> Bool {
        guard windowNumber > 0 else { return false }
        return topmostWindowNumberAtPoint == windowNumber
            || topmostWindowNumberAtPoint == windowNumberBelowTarget
    }

    private static let windowControlButtons: [NSWindow.ButtonType] = [
        .closeButton, .miniaturizeButton, .zoomButton
    ]

    private var idleTask: Task<Void, Never>?
    private var cursorHiddenByPlayer = false
    private var focusObservers: [NSObjectProtocol] = []
    private weak var playerAreaView: NSView?
    private weak var playerWindow: NSWindow?
    /// A Playback Overlay, Command Panel or in-window dialog is open above the
    /// page: the pointer is shown and the Player UI's state and countdown are
    /// frozen until it closes.
    private var isLayerOpen = false
    /// A Player Chrome menu (Subtitles, Speed, or More) is open on the stage.
    private(set) var isMenuOpen = false
    /// Player UI accessibility focus is active on a Player Chrome control.
    private(set) var isAccessibilityFocused = false
    private var isDragging = false
    private var isWindowChromeDragging = false
    private var isPostResizeOuterGraceActive = false
    /// The clickable controls of the Player UI, in the player area's
    /// top-left-origin coordinates. The window controls are asked from AppKit.
    private var interactiveFrames: [CGRect] = []

    var isIdleCountdownRunning: Bool {
        idleTask != nil
    }

    // MARK: - Lifecycle

    func enterVideoPage() {
        isWindowChromeDragging = false
        isPostResizeOuterGraceActive = false
        startObservingFocus()
        setPlayerUIVisible(true)
        setPointerVisible(true)
        reevaluate()
    }

    func leaveVideoPage() {
        isWindowChromeDragging = false
        isPostResizeOuterGraceActive = false
        cancelIdleCountdown()
        stopObservingFocus()
        releaseCursor()
        playerAreaView = nil
        playerWindow = nil
    }

    /// Entering fullscreen hides both at once unless accessibility focus is
    /// holding the Player UI visible.
    func enteringFullscreen() {
        isWindowChromeDragging = false
        isPostResizeOuterGraceActive = false
        cancelIdleCountdown()
        setPlayerUIVisible(isAccessibilityFocused)
        setPointerVisible(false)
        applyCursorOwnership()
    }

    // MARK: - Inputs

    func updatePlayerAreaView(_ view: NSView) {
        playerAreaView = view
        if let window = view.window {
            playerWindow = window
        }
        reevaluate()
    }

    /// Enter and exit only refresh the live picture: layout and fullscreen
    /// changes emit them without physical pointer motion, and the pointer's
    /// real position is read when deciding.
    func pointerEnteredPlayerArea(view: NSView) {
        updatePlayerAreaView(view)
    }

    func pointerExitedPlayerArea(view: NSView) {
        updatePlayerAreaView(view)
    }

    func pointerMovedInPlayerArea(view: NSView) {
        updatePlayerAreaView(view)
        pointerMoved()
    }

    /// Same-window layers: Playback Overlay, Command Panel and dialogs.
    /// Opening a layer freezes the Player UI state and cancels the idle
    /// countdown without actively unhiding a hidden pointer; moving the
    /// pointer while the layer is open unhides it.
    func setLayerOpen(_ isOpen: Bool) {
        guard isLayerOpen != isOpen else {
            return
        }
        isLayerOpen = isOpen
        if isOpen {
            isPostResizeOuterGraceActive = false
            cancelIdleCountdown()
            applyCursorOwnership()
        } else {
            reevaluate()
        }
    }

    func setMenuOpen(_ isOpen: Bool) {
        guard isMenuOpen != isOpen else {
            return
        }
        isMenuOpen = isOpen
        if isOpen {
            cancelIdleCountdown()
            setPlayerUIVisible(true)
            applyCursorOwnership()
        } else {
            reevaluate()
        }
    }

    /// Wakes and holds the Player UI while accessibility focus sits on any
    /// Player UI control, without actively unhiding a hidden pointer. Leaving
    /// accessibility re-evaluates against the live pointer and window state.
    func setAccessibilityFocused(_ isFocused: Bool) {
        guard isAccessibilityFocused != isFocused else {
            return
        }
        isAccessibilityFocused = isFocused
        cancelIdleCountdown()
        if isFocused {
            setPlayerUIVisible(true)
            applyCursorOwnership()
        } else {
            if playerWindow == nil, !isPointerVisible, !isLayerOpen, !isMenuOpen {
                setPlayerUIVisible(false)
            }
            reevaluate()
        }
    }

    /// The progress bar or the volume slider is being dragged.
    func setDragging(_ isDragging: Bool) {
        guard self.isDragging != isDragging else {
            return
        }
        self.isDragging = isDragging
        reevaluate()
    }

    func setInteractiveFrames(_ frames: [CGRect]) {
        guard interactiveFrames != frames else {
            return
        }
        interactiveFrames = frames
        reevaluate()
    }

    /// The window's or the App's focus changed.
    func focusChanged() {
        reevaluate()
    }

    /// Drag events forwarded from the window's unified dispatch / nested tracking loop.
    func notePointerDragged() {
        pointerMoved()
    }

    /// Window-level drag (manual edge resize or titlebar move) start/end hook.
    func setWindowChromeDragging(_ isActive: Bool, isResize: Bool) {
        if isActive {
            isWindowChromeDragging = true
            isPostResizeOuterGraceActive = false
            reevaluate()
            return
        }
        guard isWindowChromeDragging else {
            return
        }
        isWindowChromeDragging = false
        guard playerWindow != nil else {
            isPostResizeOuterGraceActive = false
            return
        }
        isPostResizeOuterGraceActive = isResize
            && !isPlayerWindowFullScreen
            && !isLayerOpen
            && !isPointerInPlayerArea
            && isPointerInPostResizeOuterGraceBand
        cancelIdleCountdown()
        reevaluate()
    }

    /// Window-level `.mouseMoved` hook used to re-evaluate the post-resize outer grace band immediately.
    func noteWindowPointerMoved() {
        guard isPostResizeOuterGraceActive else {
            return
        }
        if isPointerInPlayerArea {
            isPostResizeOuterGraceActive = false
            pointerMoved()
            return
        }
        if isLayerOpen || isMenuOpen || !isPointerInPostResizeOuterGraceBand {
            isPostResizeOuterGraceActive = false
        } else {
            cancelIdleCountdown()
        }
        reevaluate()
    }

    // MARK: - Decision

    private func pointerMoved() {
        guard isPointerInPlayerArea else {
            return
        }
        isPostResizeOuterGraceActive = false
        setPointerVisible(true)
        applyCursorOwnership()
        guard !isLayerOpen else {
            return
        }
        setPlayerUIVisible(true)
        cancelIdleCountdown()
        reevaluate()
    }

    private func reevaluate() {
        guard playerWindow != nil else {
            return
        }
        if isActiveWindowChromeDrag {
            cancelIdleCountdown()
            setPointerVisible(true)
            if !isLayerOpen {
                setPlayerUIVisible(true)
            }
            applyCursorOwnership()
            return
        }
        if isPostResizeOuterGraceActive,
           isPointerInPlayerArea || !isPointerInPostResizeOuterGraceBand
        {
            isPostResizeOuterGraceActive = false
        }
        if isAccessibilityFocused {
            cancelIdleCountdown()
            setPlayerUIVisible(true)
            if !hasFocus || !isPointerInPlayerArea {
                setPointerVisible(true)
            }
            applyCursorOwnership()
            return
        }
        if !isPointerInEffectivePlayerArea {
            // Outside the unoccluded player area (including under a covering
            // window) the Player UI is hidden and the pointer is shown.
            cancelIdleCountdown()
            if !isLayerOpen && !isMenuOpen {
                setPlayerUIVisible(false)
            }
            setPointerVisible(true)
            applyCursorOwnership()
            return
        }
        if !hasFocus {
            setPointerVisible(true)
        }
        guard !isLayerOpen && !isMenuOpen else {
            cancelIdleCountdown()
            applyCursorOwnership()
            return
        }
        if !isPointerVisible {
            cancelIdleCountdown()
            setPlayerUIVisible(false)
            applyCursorOwnership()
            return
        }
        applyCursorOwnership()
        if isIdleCountdownDue {
            startIdleCountdownIfNeeded()
        } else {
            cancelIdleCountdown()
        }
    }

    private var isPlayerWindowFullScreen: Bool {
        playerWindow?.styleMask.contains(.fullScreen) == true
    }

    private var isActiveWindowChromeDrag: Bool {
        isWindowChromeDragging && !isPlayerWindowFullScreen
    }

    private var hasFocus: Bool {
        guard let playerWindow else {
            return false
        }
        return hasWindowFocus(playerWindow)
    }

    private var isPointerInEffectivePlayerArea: Bool {
        isPointerInPlayerArea || (isPostResizeOuterGraceActive && isPointerInPostResizeOuterGraceBand)
    }

    private var canRunIdleCountdown: Bool {
        !isLayerOpen
            && !isMenuOpen
            && !isAccessibilityFocused
            && !isActiveWindowChromeDrag
            && isPointerInEffectivePlayerArea
    }

    private var isIdleCountdownDue: Bool {
        canRunIdleCountdown
            && !isDragging
            && !isPointerOnInteractiveControl
            && (isPlayerUIVisible || (hasFocus && isPointerInPlayerArea && isPointerVisible))
    }

    private var pointerLocationInPlayerArea: CGPoint? {
        guard let view = playerAreaView, let window = playerWindow else {
            return nil
        }
        let windowPoint = window.convertPoint(fromScreen: pointerScreenLocation())
        return view.convert(windowPoint, from: nil)
    }

    private var isPointerInPlayerArea: Bool {
        guard let view = playerAreaView,
              let window = playerWindow,
              isPointerOverPlayerWindow(window, pointerScreenLocation()),
              let point = pointerLocationInPlayerArea
        else {
            return false
        }
        return view.bounds.contains(point)
    }

    private var isPointerInPostResizeOuterGraceBand: Bool {
        guard let window = playerWindow,
              !window.styleMask.contains(.fullScreen)
        else {
            return false
        }
        let screenPoint = pointerScreenLocation()
        guard Self.isPointInOuterResizeGraceBand(
            screenPoint,
            windowFrame: window.frame,
            isFullScreen: false
        ) else {
            return false
        }
        let topNumber = NSWindow.windowNumber(
            at: screenPoint,
            belowWindowWithWindowNumber: 0
        )
        let belowNumber = NSWindow.windowNumber(
            at: screenPoint,
            belowWindowWithWindowNumber: window.windowNumber
        )
        return Self.isUnoccludedAboveWindow(
            windowNumber: window.windowNumber,
            topmostWindowNumberAtPoint: topNumber,
            windowNumberBelowTarget: belowNumber
        )
    }

    /// Clickable controls only: the shown Player UI's controls and the window
    /// controls. A hidden control is not clickable.
    private var isPointerOnInteractiveControl: Bool {
        if isPlayerUIVisible,
           let point = pointerLocationInPlayerArea,
           interactiveFrames.contains(where: { $0.contains(point) }) {
            return true
        }
        guard let window = playerWindow else {
            return false
        }
        let screenPoint = pointerScreenLocation()
        return Self.windowControlButtons.contains { type in
            guard let button = window.standardWindowButton(type),
                  !button.isHiddenOrHasHiddenAncestor,
                  let buttonWindow = button.window else {
                return false
            }
            let frame = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
            return frame.contains(screenPoint)
        }
    }

    // MARK: - Countdown

    private func startIdleCountdownIfNeeded() {
        guard idleTask == nil else {
            return
        }
        idleTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(PlaybackChromeMetrics.idleHideDuration))
            guard !Task.isCancelled else {
                return
            }
            self?.idleElapsed()
        }
    }

    private func cancelIdleCountdown() {
        idleTask?.cancel()
        idleTask = nil
    }

    /// The countdown's end. Internal so tests need not wait for it.
    func idleElapsed() {
        cancelIdleCountdown()
        guard isIdleCountdownDue else {
            return
        }
        isPostResizeOuterGraceActive = false
        setPlayerUIVisible(false)
        if hasFocus && isPointerInPlayerArea {
            setPointerVisible(false)
        } else {
            setPointerVisible(true)
        }
        applyCursorOwnership()
    }

    // MARK: - State

    private func setPlayerUIVisible(_ isVisible: Bool) {
        guard isPlayerUIVisible != isVisible else {
            return
        }
        isPlayerUIVisible = isVisible
    }

    private func setPointerVisible(_ isVisible: Bool) {
        guard isPointerVisible != isVisible else {
            return
        }
        isPointerVisible = isVisible
    }

    // MARK: - Cursor ownership

    private func applyCursorOwnership() {
        if !isPointerVisible, hasFocus, isPointerInPlayerArea {
            hideCursor()
        } else {
            releaseCursor()
        }
    }

    private func releaseCursor() {
        guard cursorHiddenByPlayer else {
            return
        }
        cursorHiddenByPlayer = false
        AppCursorVisibility.setHidden(false)
    }

    private func hideCursor() {
        guard !cursorHiddenByPlayer else {
            return
        }
        cursorHiddenByPlayer = true
        AppCursorVisibility.setHidden(true)
    }

    // MARK: - Observers

    private func startObservingFocus() {
        guard focusObservers.isEmpty else {
            return
        }
        let center = NotificationCenter.default
        // Settings and other non-player windows become key windows without the
        // App resigning active, so focus listens to both window and
        // application changes.
        for name in [
            NSWindow.didBecomeKeyNotification,
            NSWindow.didResignKeyNotification,
            NSApplication.didBecomeActiveNotification,
            NSApplication.didResignActiveNotification,
        ] {
            focusObservers.append(
                center.addObserver(
                    forName: name,
                    object: nil,
                    queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated { self?.focusChanged() }
                }
            )
        }
    }

    private func stopObservingFocus() {
        focusObservers.forEach { NotificationCenter.default.removeObserver($0) }
        focusObservers.removeAll()
    }
}
