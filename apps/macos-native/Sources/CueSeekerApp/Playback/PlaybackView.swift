import AppKit
import QuartzCore
import SwiftUI
import CueSeekerPlayback

struct PlaybackView: View {
    let player: PlaybackPlayer?
    let viewModel: PlaybackViewModel?

    var body: some View {
        if let player, viewModel != nil {
            PlaybackRenderViewWrapper(player: player)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Color.black
        }
    }
}

struct PlaybackRenderViewWrapper: NSViewRepresentable {
    let player: PlaybackPlayer

    func makeNSView(context: Context) -> NSView {
        PlaybackRenderHostView(player: player)
    }

    func updateNSView(_ nsView: NSView, context: Context) {
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        nsView: NSView,
        context: Context
    ) -> CGSize? {
        let width = (proposal.width?.isFinite == true) ? max(0, proposal.width!) : 0
        let height = (proposal.height?.isFinite == true) ? max(0, proposal.height!) : 0
        return CGSize(width: width, height: height)
    }
}

private final class PlaybackRenderHostView: NSView {
    private let renderView: NSView

    init(player: PlaybackPlayer) {
        self.renderView = player.renderView
        super.init(frame: .zero)
        autoresizesSubviews = false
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

        guard renderView.superview === self, renderView.frame != bounds else {
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        renderView.frame = bounds
        renderView.needsLayout = true
        CATransaction.commit()
    }

    private func attachRenderView() {
        guard renderView.superview !== self else {
            return
        }

        renderView.removeFromSuperview()
        renderView.autoresizingMask = []
        addSubview(renderView)
        if !bounds.isEmpty, renderView.frame != bounds {
            renderView.frame = bounds
            renderView.needsLayout = true
        }
        needsLayout = true
    }
}
