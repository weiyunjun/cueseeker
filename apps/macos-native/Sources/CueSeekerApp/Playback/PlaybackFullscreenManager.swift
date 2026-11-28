import AppKit
import SwiftUI
import CueSeekerPlayback

@MainActor
enum PlaybackFullscreenState: Equatable {
    case windowed
    case enteringSystemFullscreen
    case activeFullscreen
    case exitingSystemFullscreen

    var isTransitioning: Bool {
        switch self {
        case .enteringSystemFullscreen, .exitingSystemFullscreen:
            return true
        case .windowed, .activeFullscreen:
            return false
        }
    }
}

@MainActor
final class PlaybackFullscreenManager: ObservableObject {
    @Published private(set) var state: PlaybackFullscreenState = .windowed
    @Published private(set) var isVideoOnlyPresentationVisible = false

    private weak var fullscreenWindow: NSWindow?
    private var didEnterSystemFullscreenForPlayback = false

    var isFullscreen: Bool {
        isVideoOnlyPresentationVisible
    }

    var isTransitioning: Bool {
        state.isTransitioning
    }

    @discardableResult
    func toggleFullscreen(player: PlaybackPlayer) -> Bool {
        switch state {
        case .windowed:
            return enterFullscreen(player: player)
        case .activeFullscreen:
            return exitFullscreen(fromUser: true)
        case .enteringSystemFullscreen, .exitingSystemFullscreen:
            return false
        }
    }

    @discardableResult
    func enterFullscreen(player: PlaybackPlayer) -> Bool {
        guard state == .windowed, fullscreenWindow == nil else {
            return false
        }

        guard let window = player.renderView.window
            ?? NSApplication.shared.keyWindow
            ?? NSApplication.shared.mainWindow
        else {
            return false
        }

        fullscreenWindow = window
        didEnterSystemFullscreenForPlayback = !window.styleMask.contains(.fullScreen)
        state = didEnterSystemFullscreenForPlayback
            ? .enteringSystemFullscreen
            : .activeFullscreen

        window.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)

        guard didEnterSystemFullscreenForPlayback else {
            activatePlaybackPresentation()
            return true
        }

        window.toggleFullScreen(nil)
        return true
    }

    /// A system fullscreen the manager did not start — the zoom button's
    /// tiling menu, or a window that was fullscreen before the video opened.
    /// Fullscreen means the window's fullscreen, whoever entered it, so the
    /// page adopts it. `entering`: the transition has just begun and the
    /// delegate's callbacks finish it like the manager's own; leaving the
    /// page later leaves fullscreen too. Not entering: the window is already
    /// fullscreen, the presentation starts now, and leaving the page keeps
    /// the window as the Workbench had it.
    @discardableResult
    func adoptSystemFullscreen(window: NSWindow, entering: Bool) -> Bool {
        guard state == .windowed, fullscreenWindow == nil else {
            return false
        }

        fullscreenWindow = window
        didEnterSystemFullscreenForPlayback = entering
        if entering {
            state = .enteringSystemFullscreen
        } else {
            state = .activeFullscreen
            activatePlaybackPresentation()
        }
        return true
    }

    /// `fromUser`: F, Escape, the player's button or the zoom button. The
    /// user leaves the window's fullscreen whoever entered it. Leaving the
    /// page instead undoes only a fullscreen that playback entered.
    @discardableResult
    func exitFullscreen(fromUser: Bool = false) -> Bool {
        guard state != .windowed || fullscreenWindow != nil else {
            return false
        }

        guard !state.isTransitioning || !fromUser else {
            return false
        }

        let window = fullscreenWindow

        if let window,
           window.styleMask.contains(.fullScreen),
           fromUser || didEnterSystemFullscreenForPlayback {
            state = .exitingSystemFullscreen
            window.toggleFullScreen(nil)
            return true
        }

        finishExitFullscreen()
        return true
    }

    private func finishExitFullscreen() {
        guard state != .windowed || fullscreenWindow != nil else {
            return
        }

        isVideoOnlyPresentationVisible = false
        fullscreenWindow = nil
        didEnterSystemFullscreenForPlayback = false
        state = .windowed
    }

    func windowWillEnterFullScreen(_ notification: Notification) {
        guard notification.object as? NSWindow === fullscreenWindow else { return }
        guard state == .enteringSystemFullscreen else { return }

        activatePlaybackPresentation()
    }

    func windowDidEnterFullScreen(_ notification: Notification) {
        guard notification.object as? NSWindow === fullscreenWindow else { return }
        guard state == .enteringSystemFullscreen else { return }

        state = .activeFullscreen
    }

    func windowWillExitFullScreen(_ notification: Notification) {
        guard notification.object as? NSWindow === fullscreenWindow else { return }
        guard state == .activeFullscreen || state == .exitingSystemFullscreen else { return }

        state = .exitingSystemFullscreen
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        guard notification.object as? NSWindow === fullscreenWindow else { return }
        guard state == .exitingSystemFullscreen else { return }

        finishExitFullscreen()
    }

    func windowDidFailToEnterFullScreen(_ window: NSWindow) {
        guard window === fullscreenWindow else {
            return
        }
        guard state == .enteringSystemFullscreen else {
            return
        }

        finishExitFullscreen()
    }

    func windowDidFailToExitFullScreen(_ window: NSWindow) {
        guard window === fullscreenWindow else {
            return
        }
        guard state == .exitingSystemFullscreen else {
            return
        }

        state = .activeFullscreen
    }

    func windowWillClose(_ notification: Notification) {
        guard notification.object as? NSWindow === fullscreenWindow else { return }

        finishExitFullscreen()
    }

    private func activatePlaybackPresentation() {
        isVideoOnlyPresentationVisible = true
    }
}
