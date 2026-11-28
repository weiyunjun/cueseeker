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

    private final class WeakHostWindow {
        weak var value: NSWindow?
        init(_ value: NSWindow) { self.value = value }
    }

    enum FullscreenChromePhase {
        case willEnter
        case didEnter
        case willExit
        case didExit
        case didFailToEnter
        case didFailToExit
    }

    private static weak var window: NSWindow?
    private static var fullscreenHostWindows: [ObjectIdentifier: WeakHostWindow] = [:]
    private static var placement: Placement = .workbench
    /// The system owns the titlebar in fullscreen; placements wait until it
    /// is handed back.
    private static var isSystemTitlebar = false
    private static var nativeLeadingEdge: CGFloat = 0
    private static var nativeTitlebarHeight: CGFloat = 0

    private static let buttons: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]

    static func attach(to window: NSWindow) {
        self.window = window
        if let close = window.standardWindowButton(.closeButton),
           let zoom = window.standardWindowButton(.zoomButton) {
            nativeLeadingEdge = close.frame.minX
            clusterWidth = zoom.frame.maxX - close.frame.minX
        }
        nativeTitlebarHeight = window.frame.height - window.contentLayoutRect.height
        apply()
    }

    static func place(_ placement: Placement) {
        guard self.placement != placement else {
            return
        }
        self.placement = placement
        apply()
    }

    /// The red light is unavailable only while a Confirmation is open. No
    /// dialog is a system sheet any more, so nothing else disables it; see
    /// `docs/human/requirements/20260911-UI-In-Window Dialogs And Only
    /// Confirmation Blocks Closing.md`.
    static func setCloseEnabled(_ isEnabled: Bool, for targetWindow: NSWindow? = nil) {
        (targetWindow ?? window)?.standardWindowButton(.closeButton)?.isEnabled = isEnabled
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
            fullscreenHostWindows[id] = WeakHostWindow(host)
            return host
        }
        return fullscreenHostWindows[id]?.value
    }

    static func clearFullscreenHostWindow(for targetWindow: NSWindow) {
        fullscreenHostWindows.removeValue(forKey: ObjectIdentifier(targetWindow))
    }

    // MARK: - Fullscreen
    //
    // Window buttons are hidden through enter and exit transitions. On exit
    // only, both the window's titlebar container and its auxiliary fullscreen
    // host (`NSToolbarFullScreenWindow`) are hidden/cleared so AppKit's
    // menu-bar slide never flashes a light bar or separator across the top
    // edge, while keeping desktop green-button hover tracking intact on enter.

    static func applyFullscreenChrome(_ phase: FullscreenChromePhase, for targetWindow: NSWindow) {
        let isHidden = (phase == .willEnter || phase == .willExit)
        if targetWindow === window {
            switch phase {
            case .willEnter:
                isSystemTitlebar = true
                setNative(hidden: true)
            case .didEnter, .didFailToExit:
                setNative(hidden: false)
            case .willExit:
                setNative(hidden: true)
            case .didExit, .didFailToEnter:
                isSystemTitlebar = false
                apply()
            }
        } else {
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
            fullscreenHostWindows.removeValue(forKey: ObjectIdentifier(targetWindow))
        }
    }

    private static func apply() {
        guard !isSystemTitlebar else {
            return
        }
        set(
            inset: WorkbenchControlMetrics.redesignSpacing6,
            height: WorkbenchControlMetrics.redesignWindowControlsBandHeight,
            hidden: placement.isHidden
        )
    }

    private static func setNative(hidden: Bool) {
        set(inset: nativeLeadingEdge, height: nativeTitlebarHeight, hidden: hidden)
    }

    private static func set(inset: CGFloat, height: CGFloat, hidden: Bool) {
        guard let window else {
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
        placing.setStandardWindowButtonGroupOffset(NSSize(width: inset - nativeLeadingEdge, height: 0))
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
