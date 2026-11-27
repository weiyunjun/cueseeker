import SwiftUI
import AppKit

struct TitlebarBackgroundView: NSViewRepresentable {
    var backgroundColor: NSColor
    var allowsHitTesting: Bool = true
    @Environment(\.isSizeTransitionFrozen) private var isSizeTransitionFrozen

    init(
        backgroundColor: Color,
        allowsHitTesting: Bool = true
    ) {
        self.backgroundColor = NSColor(backgroundColor)
        self.allowsHitTesting = allowsHitTesting
    }

    init(
        backgroundColor: NSColor,
        allowsHitTesting: Bool = true
    ) {
        self.backgroundColor = backgroundColor
        self.allowsHitTesting = allowsHitTesting
    }

    func makeNSView(context: Context) -> DraggableNSView {
        let view = DraggableNSView()
        view.wantsLayer = true
        view.backgroundColor = backgroundColor
        view.allowsHitTesting = allowsHitTesting
        view.isFrozen = isSizeTransitionFrozen
        return view
    }

    func updateNSView(_ nsView: DraggableNSView, context: Context) {
        nsView.backgroundColor = backgroundColor
        nsView.allowsHitTesting = allowsHitTesting
        nsView.isFrozen = isSizeTransitionFrozen
    }
}

final class DraggableNSView: NSView {
    var allowsHitTesting = true
    var isFrozen = false
    var backgroundColor: NSColor = .clear {
        didSet {
            updateBackgroundColor()
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        allowsHitTesting ? super.hitTest(point) : nil
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateBackgroundColor()
    }

    override func mouseDown(with event: NSEvent) {
        guard !isFrozen,
              (window as? CueSeekerWindow)?.isSizeTransitionFrozen() != true
        else {
            return
        }
        if event.clickCount == 2 {
            // Respect user's System Settings for double clicking the title bar.
            // Values are typically "Maximize", "Minimize", or missing (defaults to Zoom/Maximize).
            let action = UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") ?? "Maximize"
            
            if action == "Maximize" {
                guard let window,
                      window.styleMask.contains(.resizable),
                      window.standardWindowButton(.zoomButton)?.isEnabled == true
                else {
                    return
                }
                window.zoom(nil)
            } else if action == "Minimize" {
                self.window?.miniaturize(nil)
            }
        } else {
            // For a single click/drag, initiate native window dragging.
            (self.window as? CueSeekerWindow)?.isTitlebarDragActive = true
            self.window?.performDrag(with: event)
        }
    }

    private func updateBackgroundColor() {
        var resolvedColor: CGColor?
        effectiveAppearance.performAsCurrentDrawingAppearance {
            resolvedColor = backgroundColor.cgColor
        }
        layer?.backgroundColor = resolvedColor
    }
}
