import AppKit
import SwiftUI

private struct AppFullscreenKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// The window is in system fullscreen, so the system titlebar owns the
    /// window controls and a page's own bar starts at its own padding instead
    /// of reserving their band.
    var isAppFullscreen: Bool {
        get { self[AppFullscreenKey.self] }
        set { self[AppFullscreenKey.self] = newValue }
    }
}

/// The one owner of the native window controls: close, minimize and zoom.
///
/// The three buttons stay in AppKit's own titlebar, so everything AppKit gives
/// them stays native — the hover glyphs of the group, the zoom button's tiling
/// menu, the Option behaviours — and nothing has to be put back after a sheet
/// or a resize re-tiles the titlebar. Two private `NSWindow` setters place
/// them: the titlebar height centres the group in the top bar, and the group
/// offset moves it in to the bar's inset. Both were measured to survive sheets,
/// resizes and hiding; see the implementation record.
///
/// The place is the same on every page — inset `--spacing-6`, centred in
/// `--height-app-topbar` — and only the visibility follows the page. Pages
/// report their state here and place nothing themselves.
///
/// See `docs/human/requirements/20260903-UI-Native Window Controls Across
/// Workbench And Playback.md`.
@MainActor
enum AppWindowControls {
    enum Placement: Equatable {
        /// The Workbench: always shown.
        case workbench
        /// The playback page: shown with the Player UI, and kept shown while a
        /// playback layer is open.
        case playback(isVisible: Bool)

        fileprivate var isHidden: Bool {
            if case .playback(let isVisible) = self {
                return !isVisible
            }
            return false
        }
    }

    /// From the close button's leading edge to the zoom button's trailing
    /// edge, native spacing included. Layouts reserve this much after the
    /// inset; there is no token for it.
    private(set) static var clusterWidth: CGFloat = 0

    private struct WindowState {
        weak var window: NSWindow?
        var placement: Placement = .workbench
        /// The system owns the titlebar in fullscreen; placements wait until it
        /// is handed back.
        var isSystemTitlebar = false
        var nativeLeadingEdge: CGFloat
        var nativeTitlebarHeight: CGFloat
        weak var fullscreenHostWindow: NSWindow?
    }

    enum FullscreenChromePhase {
        case willEnter
        case didEnter
        case willExit
        case didExit
        case didFailToEnter
        case didFailToExit
    }

    private static weak var primaryWindow: NSWindow?
    private static var states: [ObjectIdentifier: WindowState] = [:]
    /// Cached native measurements from a freshly constructed standard window so
    /// re-attaching a cached window (such as Settings) never treats customized
    /// offsets as native defaults.
    private static var nativeBaseline: (leadingEdge: CGFloat, titlebarHeight: CGFloat)?

    private static let buttons: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]

    static func attach(to window: NSWindow, isPrimary: Bool = false) {
        if isPrimary || primaryWindow == nil {
            primaryWindow = window
        }
        if clusterWidth == 0,
           let close = window.standardWindowButton(.closeButton),
           let zoom = window.standardWindowButton(.zoomButton)
        {
            clusterWidth = zoom.frame.maxX - close.frame.minX
        }
        let id = ObjectIdentifier(window)
        let existing = states[id]
        let baseline: (leadingEdge: CGFloat, titlebarHeight: CGFloat)
        if let existing {
            baseline = (existing.nativeLeadingEdge, existing.nativeTitlebarHeight)
        } else if let cached = nativeBaseline {
            baseline = cached
        } else {
            let measured = (
                leadingEdge: window.standardWindowButton(.closeButton)?.frame.minX ?? 0,
                titlebarHeight: window.frame.height - window.contentLayoutRect.height
            )
            nativeBaseline = measured
            baseline = measured
        }
        states[id] = WindowState(
            window: window,
            placement: existing?.placement ?? .workbench,
            isSystemTitlebar: window.styleMask.contains(.fullScreen),
            nativeLeadingEdge: baseline.leadingEdge,
            nativeTitlebarHeight: baseline.titlebarHeight,
            fullscreenHostWindow: existing?.fullscreenHostWindow
        )
        apply(to: id)
    }

    static func detach(from window: NSWindow) {
        states.removeValue(forKey: ObjectIdentifier(window))
        if primaryWindow === window {
            primaryWindow = nil
        }
    }

    static func place(_ placement: Placement) {
        guard let primaryWindow else {
            return
        }
        let id = ObjectIdentifier(primaryWindow)
        guard var state = states[id], state.placement != placement else {
            return
        }
        state.placement = placement
        states[id] = state
        apply(to: id)
    }

    /// The red light is unavailable only while a Confirmation is open. No
    /// dialog is a system sheet any more, so nothing else disables it; see
    /// `docs/human/requirements/20260911-UI-In-Window Dialogs And Only
    /// Confirmation Blocks Closing.md`.
    static func setCloseEnabled(_ isEnabled: Bool, for targetWindow: NSWindow? = nil) {
        (targetWindow ?? primaryWindow)?.standardWindowButton(.closeButton)?.isEnabled = isEnabled
    }

    private static func titlebarContainerView(for targetWindow: NSWindow) -> NSView? {
        guard let closeButton = targetWindow.standardWindowButton(.closeButton),
              let container = closeButton.superview?.superview,
              container !== targetWindow.contentView?.superview
        else {
            return nil
        }
        return container
    }

    private static func resolvedFullscreenHostWindow(for targetWindow: NSWindow) -> NSWindow? {
        let id = ObjectIdentifier(targetWindow)
        if let host = targetWindow.standardWindowButton(.closeButton)?.window, host !== targetWindow {
            states[id]?.fullscreenHostWindow = host
            return host
        }
        return states[id]?.fullscreenHostWindow
    }

    // MARK: - Fullscreen
    //
    // Window buttons are hidden through enter and exit transitions. On exit
    // only, both the window's titlebar container and its auxiliary fullscreen
    // host (`NSToolbarFullScreenWindow`) are hidden/cleared so AppKit's
    // menu-bar slide never flashes a light bar or separator across the top
    // edge, while keeping desktop green-button hover tracking intact on enter.

    static func applyFullscreenChrome(_ phase: FullscreenChromePhase, for targetWindow: NSWindow) {
        let id = ObjectIdentifier(targetWindow)
        if var state = states[id] {
            switch phase {
            case .willEnter:
                state.isSystemTitlebar = true
                states[id] = state
                setNative(hidden: true, for: state)
            case .didEnter, .didFailToExit:
                setNative(hidden: false, for: state)
            case .willExit:
                setNative(hidden: true, for: state)
            case .didExit, .didFailToEnter:
                state.isSystemTitlebar = false
                states[id] = state
                apply(to: id)
            }
        } else {
            let isHidden = (phase == .willEnter || phase == .willExit)
            for type in buttons {
                targetWindow.standardWindowButton(type)?.isHidden = isHidden
            }
        }

        switch phase {
        case .willEnter:
            break
        case .willExit:
            titlebarContainerView(for: targetWindow)?.isHidden = true
            if let host = resolvedFullscreenHostWindow(for: targetWindow) {
                host.alphaValue = 0
                host.isOpaque = false
                host.backgroundColor = .clear
                host.contentView?.isHidden = true
            }
        case .didEnter:
            if let host = resolvedFullscreenHostWindow(for: targetWindow) {
                host.alphaValue = 1
                host.contentView?.isHidden = false
            }
        case .didFailToExit:
            titlebarContainerView(for: targetWindow)?.isHidden = false
            if let host = resolvedFullscreenHostWindow(for: targetWindow) {
                host.alphaValue = 1
                host.contentView?.isHidden = false
            }
        case .didExit, .didFailToEnter:
            titlebarContainerView(for: targetWindow)?.isHidden = false
            states[id]?.fullscreenHostWindow = nil
        }
    }

    private static func apply(to id: ObjectIdentifier) {
        guard let state = states[id], !state.isSystemTitlebar else {
            return
        }
        set(
            inset: WorkbenchControlMetrics.redesignSpacing6,
            height: WorkbenchControlMetrics.redesignWindowControlsBandHeight,
            hidden: state.placement.isHidden,
            for: state
        )
    }

    private static func setNative(hidden: Bool, for state: WindowState) {
        set(
            inset: state.nativeLeadingEdge,
            height: state.nativeTitlebarHeight,
            hidden: hidden,
            for: state
        )
    }

    private static func set(inset: CGFloat, height: CGFloat, hidden: Bool, for state: WindowState) {
        guard let window = state.window else {
            return
        }
        for type in buttons {
            window.standardWindowButton(type)?.isHidden = hidden
        }
        // Without the setters the buttons keep their native place; nothing
        // else is tried.
        guard window.responds(to: #selector(TitlebarPlacing.setTitlebarHeight(_:))),
              window.responds(to: #selector(TitlebarPlacing.setStandardWindowButtonGroupOffset(_:)))
        else {
            return
        }
        let placing = unsafeBitCast(window, to: TitlebarPlacing.self)
        placing.setTitlebarHeight(height)
        placing.setStandardWindowButtonGroupOffset(
            NSSize(width: inset - state.nativeLeadingEdge, height: 0)
        )
    }
}

/// The two private `NSWindow` setters, measured on macOS 15.5.
@objc private protocol TitlebarPlacing {
    @objc(setTitlebarHeight:) func setTitlebarHeight(_ height: CGFloat)
    @objc(setStandardWindowButtonGroupOffset:) func setStandardWindowButtonGroupOffset(_ offset: NSSize)
}

@MainActor
enum SystemSheetPresentation {
    private static func targetWindow() -> NSWindow? {
        NSApplication.shared.keyWindow ?? NSApplication.shared.mainWindow
    }

    static func presentFilePanel(
        _ panel: NSOpenPanel,
        completionHandler: @escaping (NSApplication.ModalResponse) -> Void
    ) {
        presentSheetModal(
            present: { window, handler in
                panel.beginSheetModal(for: window, completionHandler: handler)
            },
            fallback: { panel.runModal() },
            completionHandler: completionHandler
        )
    }

    static func presentAlert(
        _ alert: NSAlert,
        completionHandler: @escaping (NSApplication.ModalResponse) -> Void
    ) {
        presentSheetModal(
            present: { window, handler in
                alert.beginSheetModal(for: window, completionHandler: handler)
            },
            fallback: { alert.runModal() },
            completionHandler: completionHandler
        )
    }

    private static func presentSheetModal(
        present: (NSWindow, @escaping (NSApplication.ModalResponse) -> Void) -> Void,
        fallback: () -> NSApplication.ModalResponse,
        completionHandler: @escaping (NSApplication.ModalResponse) -> Void
    ) {
        guard let window = targetWindow() else {
            completionHandler(fallback())
            return
        }
        present(window, completionHandler)
    }
}
