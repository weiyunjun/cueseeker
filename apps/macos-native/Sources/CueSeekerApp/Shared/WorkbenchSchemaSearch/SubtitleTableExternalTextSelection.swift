import AppKit
import SwiftUI

@MainActor
protocol SubtitleTableExternalTextSelectionTarget: AnyObject {
    var externalTextSelectionWindowRect: CGRect? { get }
    var canBeginExternalTextSelection: Bool { get }
    var canCopyTableTextSelection: Bool { get }

    func beginExternalTextSelection(
        startWindowPoint: CGPoint,
        currentWindowPoint: CGPoint
    ) -> Bool
    func updateExternalTextSelection(windowPoint: CGPoint) -> Bool
    func endExternalTextSelection(windowPoint: CGPoint) -> Bool
    func cancelExternalTextSelection()
    func clearTextSelection()
    @discardableResult
    func copyTableTextSelectionForWindow(to pasteboard: NSPasteboard) -> Bool
}

@MainActor
final class CueSeekerNativeDragRegionView: NSView {
    private static let registeredRegions = NSHashTable<CueSeekerNativeDragRegionView>.weakObjects()

    var isActive = true
    weak var interfaceLayers: InterfaceLayerRegistry?
    var layerContext = InterfaceLayerContext()

    static func containsActiveRegion(atWindowPoint point: CGPoint, in window: NSWindow) -> Bool {
        registeredRegions.allObjects.contains {
            $0.window === window && $0.contains(windowPoint: point)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            Self.registeredRegions.add(self)
        } else {
            Self.registeredRegions.remove(self)
        }
    }

    func unregisterFromRegistry() {
        Self.registeredRegions.remove(self)
    }

    func contains(windowPoint: CGPoint) -> Bool {
        let resolvedLayers = interfaceLayers ?? (window as? CueSeekerWindow)?.interfaceLayers
        guard isActive,
              let window,
              !layerContext.isCovered,
              !layerContext.isFrozen,
              resolvedLayers?.isCovered(layerContext.layer) != true,
              resolvedLayers?.isPointOccluded(
                  windowPoint,
                  on: layerContext.layer,
                  sublayer: layerContext.sublayer
              ) != true,
              !isHiddenOrHasHiddenAncestor,
              alphaValue > 0.001,
              bounds.width > 0,
              bounds.height > 0
        else {
            return false
        }

        let localPoint = convert(windowPoint, from: nil)
        guard bounds.contains(localPoint) else {
            return false
        }

        let contentLayer = window.contentView?.layer
        var currentLayer = layer
        while let checkedLayer = currentLayer {
            guard !checkedLayer.isHidden, checkedLayer.opacity > 0.001 else {
                return false
            }
            if checkedLayer === contentLayer {
                break
            }
            currentLayer = checkedLayer.superlayer
        }

        var current: NSView? = self
        while let ancestor = current {
            guard !ancestor.isHidden, ancestor.alphaValue > 0.001 else {
                return false
            }
            if let clipViewport = ancestor.superview as? any WorkbenchSelectableTextClipViewport,
               let index = clipViewport.subviews.firstIndex(of: ancestor)
            {
                for sibling in clipViewport.subviews[(index + 1)...] {
                    guard clipViewport.isOpaqueTextOccluder(sibling),
                          !sibling.isHidden,
                          sibling.alphaValue > 0.001
                    else {
                        continue
                    }
                    let siblingPoint = sibling.convert(windowPoint, from: nil)
                    if sibling.bounds.contains(siblingPoint) {
                        return false
                    }
                }
            }
            if ancestor is NSClipView
                || ancestor is NSScrollView
                || ancestor is any WorkbenchSelectableTextClipViewport
                || ancestor === window.contentView
                || ancestor.layer?.masksToBounds == true
            {
                let ancestorPoint = ancestor.convert(windowPoint, from: nil)
                guard ancestor.bounds.contains(ancestorPoint) else {
                    return false
                }
            }
            if ancestor === window.contentView {
                break
            }
            current = ancestor.superview
        }

        return true
    }

    override func hitTest(_: NSPoint) -> NSView? {
        nil
    }
}

private struct CueSeekerNativeDragRegion: NSViewRepresentable {
    let isActive: Bool

    @Environment(\.interfaceLayers) private var interfaceLayers
    @Environment(\.interfaceLayerContext) private var layerContext
    @Environment(\.isPlayerUIVisible) private var isPlayerUIVisible

    private var effectivelyActive: Bool {
        isActive
            && isPlayerUIVisible
            && !layerContext.isCovered
            && !layerContext.isFrozen
            && interfaceLayers?.isCovered(layerContext.layer) != true
    }

    func makeNSView(context _: Context) -> CueSeekerNativeDragRegionView {
        let view = CueSeekerNativeDragRegionView()
        applyState(to: view)
        return view
    }

    func updateNSView(_ nsView: CueSeekerNativeDragRegionView, context _: Context) {
        applyState(to: nsView)
    }

    static func dismantleNSView(_ nsView: CueSeekerNativeDragRegionView, coordinator _: ()) {
        nsView.unregisterFromRegistry()
    }

    private func applyState(to view: CueSeekerNativeDragRegionView) {
        view.isActive = effectivelyActive
        view.interfaceLayers = interfaceLayers
        view.layerContext = layerContext
    }
}

extension View {
    func cueSeekerNativeDragRegion(isActive: Bool = true) -> some View {
        background(
            CueSeekerNativeDragRegion(isActive: isActive)
                .allowsHitTesting(false)
        )
    }

    func cueSeekerInteractiveControl(isActive: Bool = true) -> some View {
        cueSeekerNativeDragRegion(isActive: isActive)
    }
}

@MainActor
enum SubtitleTableTextSelectionHitTesting {
    static func enclosingControl(of hitView: NSView?) -> NSControl? {
        var candidate = hitView
        while let view = candidate {
            if let control = view as? NSControl {
                return control
            }
            candidate = view.superview
        }
        return nil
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
            if let selectable = view as? WorkbenchSelectableTextNSView, selectable.canInteract {
                return true
            }
            if let draggable = view as? DraggableNSView, draggable.allowsHitTesting {
                return true
            }
            if let dragRegion = view as? CueSeekerNativeDragRegionView,
               dragRegion.contains(windowPoint: point)
            {
                return true
            }
            if view is NSControl
                || view is WorkbenchSingleLineContainerOverlayView
                || view is WorkbenchTextAreaContainerView
                || view is PlaybackCollagePreviewScrollContainerView
                || view is NSScroller
                || view is TableScrollbarOverlayView
            {
                return true
            }
            if let textView = view as? NSTextView,
               textView.isEditable || textView.isSelectable
            {
                return true
            }
            candidate = view.superview
        }

        if let window,
           CueSeekerNativeDragRegionView.containsActiveRegion(atWindowPoint: point, in: window)
        {
            return true
        }
        return false
    }
}
