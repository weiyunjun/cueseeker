import AppKit
import SwiftUI

/// Where a menu's anchor control is, answered across hosting boundaries.
///
/// A button that lives in one `NSHostingView` cannot hand its frame to a menu
/// host in another through SwiftUI coordinate spaces: each hierarchy's
/// "global" space is its own root. The shared window is the one space both
/// sides can reach, so a probe view sits behind each side and the anchor
/// converts through it on demand.
@MainActor
final class MenuAnchorHandle {
    fileprivate(set) weak var view: NSView?
    private var rectInViewProvider: (() -> CGRect?)?

    func bind(view: NSView?, rectInView: (() -> CGRect?)? = nil) { self.view = view; self.rectInViewProvider = rectInView }
    func unbind(view: NSView) { if self.view === view { self.view = nil; self.rectInViewProvider = nil } }
    private var anchorRectInView: CGRect? { view.map { rectInViewProvider?() ?? $0.bounds } }

    /// This anchor's frame in `host`'s top-left-down space, or nil while
    /// either side is off screen or they are not in the same window.
    func frame(in host: MenuAnchorHandle) -> CGRect? {
        guard let view, let hostView = host.view,
              let window = view.window, hostView.window === window,
              let localRect = anchorRectInView
        else {
            return nil
        }
        return hostView.convert(view.convert(localRect, to: nil), from: nil)
    }

    /// This anchor's frame in the window's own space, or nil while it is off
    /// screen. Callers that already work in AppKit window points, such as the
    /// table's pointer handling, compare against this directly.
    var windowFrame: CGRect? {
        guard let view, view.window != nil, let localRect = anchorRectInView else { return nil }
        return view.convert(localRect, to: nil)
    }

    var bounds: CGRect? {
        anchorRectInView
    }

    var window: NSWindow? {
        view?.window
    }

    /// The visible bounds of the enclosing scroll viewport (when mounted inside
    /// an `NSScrollView`), falling back to this handle's own bounds or the
    /// window content area, expressed in this handle's top-left-down space.
    func visibleContainerRect() -> CGRect? {
        guard let view, view.window != nil else {
            return nil
        }
        if let scrollView = view.enclosingScrollView {
            let clipView = scrollView.contentView
            let converted = view.convert(clipView.bounds, from: clipView)
            if !converted.isEmpty {
                return converted
            }
        }
        if !view.bounds.isEmpty {
            return view.bounds
        }
        if let contentView = view.window?.contentView {
            let converted = view.convert(contentView.bounds, from: contentView)
            if !converted.isEmpty {
                return converted
            }
        }
        return nil
    }

    /// The window's content area in this handle's own top-left-down space, or
    /// nil while it is off screen. A menu hung off a control whose own surface
    /// is not mounted as a handle places itself against this instead.
    var windowBounds: CGRect? {
        guard let view, let contentView = view.window?.contentView else {
            return nil
        }
        return view.convert(contentView.bounds, from: contentView)
    }

    /// Converts a window-coordinate point into this handle's top-left-down
    /// coordinate space, or nil while detached from a window.
    func point(fromWindow windowPoint: CGPoint) -> CGPoint? {
        guard let view, view.window != nil else {
            return nil
        }
        return view.convert(windowPoint, from: nil)
    }

    /// Converts a window-coordinate rectangle into this handle's top-left-down
    /// coordinate space, or nil while detached from a window.
    func rect(fromWindow windowRect: CGRect) -> CGRect? {
        guard let view, view.window != nil else {
            return nil
        }
        return view.convert(windowRect, from: nil)
    }
}

/// Mount as the background of the anchor control, or of the surface a menu is
/// placed in, at exactly the area the handle should describe.
struct MenuAnchorProbe: NSViewRepresentable {
    let handle: MenuAnchorHandle
    var onMoveToWindow: (() -> Void)? = nil

    func makeNSView(context _: Context) -> ProbeView {
        let view = ProbeView()
        view.handle = handle
        view.onMoveToWindow = onMoveToWindow
        if view.window != nil || handle.view?.window == nil {
            handle.bind(view: view)
        }
        return view
    }

    func updateNSView(_ nsView: ProbeView, context _: Context) {
        nsView.handle = handle
        nsView.onMoveToWindow = onMoveToWindow
        if nsView.window != nil || handle.view?.window == nil {
            handle.bind(view: nsView)
        }
    }

    final class ProbeView: NSView {
        weak var handle: MenuAnchorHandle?
        var onMoveToWindow: (() -> Void)?

        /// SwiftUI measures top-left down; answering in the same direction
        /// keeps every "below the anchor" below it.
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil {
                handle?.bind(view: self)
                onMoveToWindow?()
            } else {
                handle?.unbind(view: self)
            }
        }
    }
}
