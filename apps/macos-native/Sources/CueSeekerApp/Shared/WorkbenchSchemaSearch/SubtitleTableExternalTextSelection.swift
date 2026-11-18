import AppKit
import SwiftUI

@MainActor
protocol SubtitleTableExternalTextSelectionTarget: AnyObject {
    var externalTextSelectionWindowRect: CGRect? { get }
    var canBeginExternalTextSelection: Bool { get }

    func beginExternalTextSelection(
        startWindowPoint: CGPoint,
        currentWindowPoint: CGPoint
    ) -> Bool
    func updateExternalTextSelection(windowPoint: CGPoint) -> Bool
    func endExternalTextSelection(windowPoint: CGPoint) -> Bool
    func cancelExternalTextSelection()
}

@MainActor
final class CueSeekerNativeDragRegionView: NSView {
    var isActive = true

    func contains(windowPoint: CGPoint) -> Bool {
        guard isActive, window != nil else {
            return false
        }
        let localPoint = convert(windowPoint, from: nil)
        return bounds.contains(localPoint)
    }

    override func hitTest(_: NSPoint) -> NSView? {
        nil
    }
}

private struct CueSeekerNativeDragRegion: NSViewRepresentable {
    let isActive: Bool

    @Environment(\.interfaceLayerContext) private var layerContext
    @Environment(\.isPlayerUIVisible) private var isPlayerUIVisible

    private var effectivelyActive: Bool {
        isActive && !layerContext.isFrozen && isPlayerUIVisible
    }

    func makeNSView(context _: Context) -> CueSeekerNativeDragRegionView {
        let view = CueSeekerNativeDragRegionView()
        view.isActive = effectivelyActive
        return view
    }

    func updateNSView(_ nsView: CueSeekerNativeDragRegionView, context _: Context) {
        nsView.isActive = effectivelyActive
    }
}

extension View {
    func cueSeekerNativeDragRegion(isActive: Bool = true) -> some View {
        background(
            CueSeekerNativeDragRegion(isActive: isActive)
                .allowsHitTesting(false)
        )
    }
}

@MainActor
enum SubtitleTableTextSelectionHitTesting {
    nonisolated static let offscreenMouseLocation = CGPoint(x: -10_000, y: -10_000)

    static func enclosingEnabledControl(of hitView: NSView?) -> NSControl? {
        var candidate = hitView
        while let view = candidate {
            if let control = view as? NSControl, control.isEnabled {
                return control
            }
            candidate = view.superview
        }
        return nil
    }

    static func offscreenMouseEvent(
        from event: NSEvent,
        type: NSEvent.EventType,
        locationInWindow: CGPoint = offscreenMouseLocation
    ) -> NSEvent? {
        NSEvent.mouseEvent(
            with: type,
            location: locationInWindow,
            modifierFlags: event.modifierFlags,
            timestamp: event.timestamp,
            windowNumber: event.windowNumber,
            context: nil,
            eventNumber: event.eventNumber,
            clickCount: 1,
            pressure: type == .leftMouseUp ? 0 : 1
        )
    }

    static func cancelOriginatingControlPress(
        hitView: NSView?,
        control: NSControl?,
        in window: NSWindow?,
        triggerEvent: NSEvent
    ) {
        NotificationCenter.default.post(
            name: .cueSeekerCancelControlPress,
            object: window ?? control?.window ?? hitView?.window
        )
        if let control {
            control.cell?.isHighlighted = false
            control.needsDisplay = true
            return
        }
        guard let hitView else { return }
        if let dragEvent = offscreenMouseEvent(
            from: triggerEvent,
            type: .leftMouseDragged
        ) {
            hitView.mouseDragged(with: dragEvent)
        }
        if let upEvent = offscreenMouseEvent(
            from: triggerEvent,
            type: .leftMouseUp
        ) {
            hitView.mouseUp(with: upEvent)
        }
    }

    static func ownsDragOrTextInputGesture(
        _ hitView: NSView?,
        atWindowPoint point: CGPoint,
        in window: NSWindow?
    ) -> Bool {
        if let window {
            for buttonType: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
                guard let button = window.standardWindowButton(buttonType),
                      !button.isHidden
                else {
                    continue
                }
                if hitView === button
                    || (hitView?.isDescendant(of: button) == true)
                    || button.convert(button.bounds, to: nil).contains(point)
                {
                    return true
                }
            }
        }

        var candidate = hitView
        while let view = candidate {
            if let draggable = view as? DraggableNSView, draggable.allowsHitTesting {
                return true
            }
            if let dragRegion = view as? CueSeekerNativeDragRegionView, dragRegion.isActive {
                return true
            }
            if let selectable = view as? WorkbenchSelectableTextNSView, selectable.canInteract {
                return true
            }
            if let overlay = view as? WorkbenchSingleLineContainerOverlayView,
               overlay.isEnabled,
               overlay.onPressRelease == nil
            {
                return true
            }
            if let textView = view as? NSTextView,
               textView.isEditable || textView.isSelectable
            {
                return true
            }
            if let textField = view as? NSTextField,
               textField.isEditable || textField.isSelectable
            {
                return true
            }
            if view is NSScroller
                || view is TableScrollbarOverlayView
                || view is NSSlider
            {
                return true
            }
            candidate = view.superview
        }

        if let rootView = window?.contentView,
           containsActiveNativeDragRegion(atWindowPoint: point, in: rootView)
        {
            return true
        }
        return false
    }

    private static func containsActiveNativeDragRegion(
        atWindowPoint point: CGPoint,
        in rootView: NSView
    ) -> Bool {
        guard rootView.window != nil,
              !rootView.isHiddenOrHasHiddenAncestor,
              rootView.alphaValue > 0,
              windowBounds(of: rootView).contains(point)
        else {
            return false
        }
        if let dragRegion = rootView as? CueSeekerNativeDragRegionView,
           dragRegion.contains(windowPoint: point)
        {
            return true
        }
        return rootView.subviews.reversed().contains {
            containsActiveNativeDragRegion(atWindowPoint: point, in: $0)
        }
    }

    private static func windowBounds(of view: NSView) -> CGRect {
        var rect = view.convert(view.bounds, to: nil).standardized
        var ancestor = view.superview
        while !rect.isNull, !rect.isEmpty, let current = ancestor {
            guard !current.isHidden, current.alphaValue > 0 else {
                return .null
            }
            rect = rect.intersection(
                current.convert(current.bounds, to: nil).standardized
            )
            ancestor = current.superview
        }
        return rect
    }
}
