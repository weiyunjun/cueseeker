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
        let shouldEnterSystemFullscreen = !window.styleMask.contains(.fullScreen)
        state = shouldEnterSystemFullscreen
            ? .enteringSystemFullscreen
            : .activeFullscreen

        window.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)

        guard shouldEnterSystemFullscreen else {
            activatePlaybackPresentation()
            return true
        }

        window.toggleFullScreen(nil)
        return true
    }

    /// A system fullscreen the manager did not start — the zoom button's
    /// tiling menu, View -> Enter Full Screen (⌃⌘F), or a window that was
    /// fullscreen before the video opened. Fullscreen means the window's
    /// fullscreen, whoever entered it, so the page adopts it.
    @discardableResult
    func adoptSystemFullscreen(window: NSWindow, entering: Bool) -> Bool {
        guard state == .windowed, fullscreenWindow == nil else {
            return false
        }

        fullscreenWindow = window
        if entering {
            state = .enteringSystemFullscreen
        } else {
            state = .activeFullscreen
            activatePlaybackPresentation()
        }
        return true
    }

    /// `fromUser`: F, the player's fullscreen button, or controller R3 leaves
    /// the window's system fullscreen. Leaving the playback page (`fromUser: false`)
    /// only clears playback fullscreen presentation and preserves the window's
    /// current system fullscreen state.
    @discardableResult
    func exitFullscreen(fromUser: Bool = false) -> Bool {
        guard state != .windowed || fullscreenWindow != nil else {
            return false
        }

        guard !state.isTransitioning || !fromUser else {
            return false
        }

        if fromUser,
           let window = fullscreenWindow,
           window.styleMask.contains(.fullScreen) {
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
