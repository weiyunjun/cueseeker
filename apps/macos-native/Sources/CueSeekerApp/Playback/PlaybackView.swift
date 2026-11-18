import AppKit
import QuartzCore
import SwiftUI
import CueSeekerPlayback

struct PlaybackView: View {
    let player: PlaybackPlayer?
    let viewModel: PlaybackViewModel?

    var body: some View {
        if let player, let viewModel {
            PlaybackVideoView(
                player: player,
                viewModel: viewModel
            )
        } else {
            Color.black
        }
    }
}

struct PlaybackVideoView: View {
    let player: PlaybackPlayer
    let viewModel: PlaybackViewModel

    var body: some View {
        ZStack {
            // S5.2: the dedicated full-window video page (ADR-0013) makes the
            // 69861f2 fullscreen render-sync band-aid unnecessary; the render
            // host is laid out by normal AppKit layout passes. No fullscreen
            // state is threaded into the render wrapper.
            PlaybackRenderViewWrapper(player: player)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // The feedback HUD is hosted by PlaybackPageView above the centered
            // overlay panel (doc 12 §11/§13.4, doc 11 §6); it is intentionally
            // not in this render-surface ZStack so the panel cannot occlude it.
        }
    }
}

struct PlaybackRenderViewWrapper: NSViewRepresentable {
    let player: PlaybackPlayer

    func makeNSView(context: Context) -> NSView {
        return PlaybackRenderHostView(player: player)
    }

    // S5.2: no fullscreen-transition resync. The singleton render host stays
    // in the one window hierarchy and is laid out by normal AppKit layout
    // passes (ADR-0013 structural resolution); the 69861f2 band-aid is removed.
    func updateNSView(_ nsView: NSView, context: Context) {
    }
}

private final class PlaybackRenderHostView: NSView {
    private let renderView: NSView

    init(player: PlaybackPlayer) {
        self.renderView = player.renderView
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        attachRenderView()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()

        if window != nil, renderView.superview == nil {
            attachRenderView()
        }
    }

    override func layout() {
        super.layout()

        synchronizeRenderViewFrame()
    }

    private func attachRenderView() {
        guard renderView.superview !== self else {
            return
        }

        renderView.removeFromSuperview()
        addSubview(renderView)
        renderView.frame = bounds
        renderView.needsLayout = true
        renderView.layoutSubtreeIfNeeded()
    }

    private func synchronizeRenderViewFrame() {
        guard renderView.superview === self else {
            return
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        renderView.frame = bounds
        renderView.needsLayout = true
        renderView.layoutSubtreeIfNeeded()
        CATransaction.commit()
    }
}
