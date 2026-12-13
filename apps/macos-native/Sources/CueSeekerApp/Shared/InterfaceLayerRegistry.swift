import AppKit
import SwiftUI

/// The main window's stacked interface layers, lowest first, following the
/// layer list in `docs/human/design/UI Application Rules.md` (界面层级).
///
/// The workbench page is the base everything else stacks on, so it is never
/// registered; it counts as always open. The playback page is routed over the
/// whole workbench, which is how "one page covers another" exists at all: while
/// it is open every workbench surface is covered, and the playback overlays
/// stack above it in the order the design lists.
///
/// Menus are deliberately not a case. A menu belongs to the layer that opened
/// it and sits only above that layer, so the registry records open menus by
/// their owning layer instead of ranking them.
///
/// The Settings window and the system menu bar are separate windows and are
/// not part of this list.
enum InterfaceLayer: Int, CaseIterable, Comparable {
    /// 工作台页面 — the base.
    case workbenchPage
    /// 播放页视频与控制条, routed over the whole workbench.
    case playbackPage
    /// Playback Overlay and its same-layer modules (Current, Playlist,
    /// Collage Editor). The workbench Selection Action Overlay is not
    /// registered today: no coverage question is asked about it.
    case playbackOverlay
    /// Command Panel, above the Playback Overlay.
    case commandPanel
    /// Whatever the dialog layer inside the main window is drawing: Edit
    /// Cover, the Excerpt List Editor, Rename, Filter, Export to Anki, the
    /// Task panel and Confirmation.
    case dialog
    /// A second-level dialog stacked above another dialog (for example,
    /// Confirmation or Task Info over the Task panel).
    case stackedDialog

    var isDialog: Bool {
        self == .dialog || self == .stackedDialog
    }

    static func < (lhs: InterfaceLayer, rhs: InterfaceLayer) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

enum InterfaceSublayer: Int, Comparable, Hashable {
    case content = 0, overlaySidebar = 1
    static func < (lhs: InterfaceSublayer, rhs: InterfaceSublayer) -> Bool { lhs.rawValue < rhs.rawValue }
}

struct WindowOcclusionRegion: Equatable {
    let hostLayer: InterfaceLayer
    let minimumUnoccludedSublayer: InterfaceSublayer
    let windowRect: CGRect

    func occludes(_ windowPoint: CGPoint, on layer: InterfaceLayer, sublayer: InterfaceSublayer = .content) -> Bool {
        layer == hostLayer && sublayer < minimumUnoccludedSublayer && windowRect.contains(windowPoint)
    }
}

/// The one place that answers "is this layer covered" and "must this layer
/// keep its picture". Each layer's open state stays with the module that owns
/// it; the module reports transitions here, and every surface that used to
/// keep a coverage flag of its own asks this registry instead.
@MainActor
final class InterfaceLayerRegistry: ObservableObject {
    /// The one menu event implementation. It lives on the registry because
    /// every place that reports or asks about layers is also where menus are
    /// opened, so the existing plumbing reaches both.
    private(set) lazy var menuGate = MenuGate(interfaceLayers: self)

    @Published private(set) var openLayers: Set<InterfaceLayer> = []
    /// Open menus counted by owning layer. A count rather than a flag: a
    /// right-click relay opens the next menu before the previous one has
    /// finished closing.
    @Published private(set) var openMenuCounts: [InterfaceLayer: Int] = [:]
    weak var window: NSWindow?
    /// The size of the dialog that owns input, or nil while no dialog is open.
    /// Dialogs are centred in the main window, so this is where it keeps the
    /// keyboard.
    var topDialogSize: CGSize?
    private(set) var windowOcclusionRegions: [String: WindowOcclusionRegion] = [:]
    var hasWindowOcclusionRegions: Bool { !windowOcclusionRegions.isEmpty }

    private let defaultSurface: TooltipSurface
    private var layerOpenTransitionSnapshots: [InterfaceLayer: [InterfaceLayer: UInt64]] = [:]

    init(surface: TooltipSurface = .main) { self.defaultSurface = surface }

    var hasOpenDialog: Bool {
        openLayers.contains { $0.isDialog }
    }

    private var tooltipSurface: TooltipSurface? {
        (window as? CueSeekerWindow)?.tooltipSurface
    }

    private var effectiveSurface: TooltipSurface { tooltipSurface ?? defaultSurface }

    private func finishLocalOverlayClose(
        revealing layer: InterfaceLayer,
        snapshotGeneration: UInt64,
        canUnsuppress: Bool
    ) {
        let scrollState = PointerHoverScrollState.shared
        let shouldUnsuppress = canUnsuppress
            && !(effectiveSurface == .main && scrollState.isAwaitingWorkbenchTransitionPresentation)
            && scrollState.layerContentTransitionGeneration(for: effectiveSurface, layer: layer) == snapshotGeneration
        if shouldUnsuppress {
            scrollState.clearSuppressionForOverlayClose(for: tooltipSurface, recalculate: false)
        }
        syncHoverFreezeStates()
        if shouldUnsuppress {
            scrollState.clearSuppressionForOverlayClose(for: tooltipSurface, recalculate: true)
        }
        if canUnsuppress {
            AppPointerShape.reevaluateAfterInterfaceChange()
        }
    }

    func setWindowOcclusionRegion(_ region: WindowOcclusionRegion?, forKey key: String) {
        let normalized = region.flatMap { !$0.windowRect.isNull && !$0.windowRect.isEmpty ? $0 : nil }
        guard windowOcclusionRegions[key] != normalized else { return }
        if let normalized { windowOcclusionRegions[key] = normalized } else { windowOcclusionRegions.removeValue(forKey: key) }
        Task { @MainActor [weak self] in
            guard self != nil else { return }
            PointerHoverSession.evaluateExposedWindows()
            AppPointerShape.reevaluate()
        }
    }

    func isPointOccluded(_ windowPoint: CGPoint, on layer: InterfaceLayer, sublayer: InterfaceSublayer = .content) -> Bool {
        windowOcclusionRegions.values.contains { $0.occludes(windowPoint, on: layer, sublayer: sublayer) }
    }

    func unoccludedWindowRect(_ rect: CGRect, on layer: InterfaceLayer, sublayer: InterfaceSublayer = .content) -> CGRect? {
        var result = rect.standardized
        guard !result.isNull, !result.isEmpty else { return nil }
        for region in windowOcclusionRegions.values where region.hostLayer == layer && sublayer < region.minimumUnoccludedSublayer {
            let occ = region.windowRect.standardized
            guard occ.intersects(result) else { continue }
            if occ.contains(result) { return nil }
            if occ.minY <= result.minY + 0.01 && occ.maxY >= result.maxY - 0.01 {
                if occ.minX <= result.minX + 0.01 { result = CGRect(x: occ.maxX, y: result.minY, width: result.maxX - occ.maxX, height: result.height) }
                else if occ.maxX >= result.maxX - 0.01 { result.size.width = occ.minX - result.minX }
            } else if occ.minX <= result.minX + 0.01 && occ.maxX >= result.maxX - 0.01 {
                if occ.minY <= result.minY + 0.01 { result = CGRect(x: result.minX, y: occ.maxY, width: result.width, height: result.maxY - occ.maxY) }
                else if occ.maxY >= result.maxY - 0.01 { result.size.height = occ.minY - result.minY }
            }
            guard !result.isNull, result.width > 0.01, result.height > 0.01 else { return nil }
        }
        return result
    }

    func setOpen(_ layer: InterfaceLayer, _ isOpen: Bool) {
        guard openLayers.contains(layer) != isOpen else {
            return
        }
        let isFullWindowSwitch = layer == .playbackPage || layer == .playbackOverlay
        if isOpen {
            openLayers.insert(layer)
            if !isFullWindowSwitch {
                layerOpenTransitionSnapshots[layer] = PointerHoverScrollState.shared
                    .layerContentTransitionGenerationsSnapshot(for: effectiveSurface)
            }
            menuGate.dismissOpenMenus(below: layer)
            if isFullWindowSwitch {
                WorkbenchStaticTextSelectionCoordinator.shared.clearReadOnlySelections(
                    in: window,
                    belowLayer: layer
                )
            }
            if layer.isDialog || layer == .playbackPage {
                givePageFocusUp()
            }
            if isFullWindowSwitch {
                PointerHoverScrollState.shared.suppressHoverUntilMouseMoves(
                    for: tooltipSurface,
                    clearsFrozenHover: true
                )
            }
            syncHoverFreezeStates()
            if !isFullWindowSwitch {
                PointerHoverScrollState.shared.suppressHoverUntilMouseMoves(for: tooltipSurface)
            }
            AppPointerShape.reevaluateAfterInterfaceChange()
        } else {
            openLayers.remove(layer)
            let openSnapshot = layerOpenTransitionSnapshots.removeValue(forKey: layer)
            if layer != .workbenchPage {
                WorkbenchStaticTextSelectionCoordinator.shared.clearReadOnlySelections(
                    in: window,
                    onOrAboveLayer: layer
                )
            }
            if layer.isDialog && !hasOpenDialog {
                topDialogSize = nil
            }
            if isFullWindowSwitch {
                PointerHoverScrollState.shared.suppressHoverUntilMouseMoves(
                    for: tooltipSurface,
                    clearsFrozenHover: true
                )
                AppPointerShape.reevaluateAfterInterfaceChange()
                syncHoverFreezeStates()
            } else {
                TooltipCenter.shared.dismiss(for: tooltipSurface)
                let revealedLayer = openLayers.max() ?? .workbenchPage
                finishLocalOverlayClose(
                    revealing: revealedLayer,
                    snapshotGeneration: openSnapshot?[revealedLayer] ?? 0,
                    canUnsuppress: revealedLayer < layer && !isFrozen(revealedLayer)
                )
            }
        }
    }

    /// The page gives its focus up as a dialog opens, the way it does for a
    /// menu, so nothing it had focused comes back when the dialog closes. A
    /// field giving its focus up redraws the window at once, and this runs
    /// while the window is still drawing the dialog in: given up here, that
    /// redraw could read a stale state. So the focus is given up on the next
    /// turn, and only while the page still holds it: a dialog that focused its
    /// own field on appearing keeps it.
    static func editableInputLayer(for responder: NSResponder) -> InterfaceLayer? {
        if let field = responder as? any WorkbenchManagedSingleLineTextField {
            return field.interfaceLayer
        }
        if let container = responder as? WorkbenchTextAreaContainerView {
            return container.interfaceLayer
        }
        if let textView = responder as? WorkbenchTextAreaNativeTextView {
            return textView.interfaceLayer
        }
        return nil
    }

    private func givePageFocusUp() {
        guard let window,
              let pageFocus = Self.focusOwner(in: window)
        else {
            return
        }
        if let layer = Self.editableInputLayer(for: pageFocus),
           layer.isDialog,
           !isCovered(layer) {
            return
        }
        Task { @MainActor in
            guard Self.focusOwner(in: window) === pageFocus else {
                return
            }
            if let layer = Self.editableInputLayer(for: pageFocus),
               layer.isDialog,
               !self.isCovered(layer) {
                return
            }
            if let mainWindow = window as? CueSeekerMainWindow,
               let view = pageFocus as? NSView,
               !mainWindow.isBehindDialog(pageFocus),
               mainWindow.isUncovered(view) {
                return
            }
            window.makeFirstResponder(nil)
        }
    }

    /// The control that holds the window's keyboard, or nil when nothing does.
    /// Every text field in a window edits through the one field editor, so
    /// the field it is editing answers for it.
    private static func focusOwner(in window: NSWindow) -> NSResponder? {
        guard let responder = window.firstResponder, responder !== window else {
            return nil
        }
        if let editor = responder as? NSTextView,
           editor.isFieldEditor,
           let field = editor.delegate as? NSResponder {
            return field
        }
        return responder
    }

    /// Registers an open menu. The owner holds the token while its menu is
    /// open; releasing it — on dismissal, or by being torn down with the menu
    /// still open — takes the menu out of the registry, so no teardown path
    /// can leave a menu registered forever.
    func registerOpenMenu(ownedBy owner: InterfaceLayer) -> OpenMenuToken {
        let ownerGeneration = PointerHoverScrollState.shared.layerContentTransitionGeneration(
            for: effectiveSurface,
            layer: owner
        )
        openMenuCounts[owner, default: 0] += 1
        syncHoverFreezeStates()
        PointerHoverScrollState.shared.suppressHoverUntilMouseMoves(for: tooltipSurface)
        return OpenMenuToken(registry: self, owner: owner, ownerTransitionGeneration: ownerGeneration)
    }

    fileprivate func menuDidClose(ownedBy owner: InterfaceLayer, ownerTransitionGeneration: UInt64) {
        guard let count = openMenuCounts[owner] else {
            return
        }
        openMenuCounts[owner] = count <= 1 ? nil : count - 1
        finishLocalOverlayClose(
            revealing: owner,
            snapshotGeneration: ownerTransitionGeneration,
            canUnsuppress: isOpen(owner) && !isFrozen(owner)
        )
    }

    private func syncHoverFreezeStates() {
        PointerHoverSession.syncFrozenStates(in: self)
        CardHighlightModel.syncFrozenStates(in: self)
    }

    func isOpen(_ layer: InterfaceLayer) -> Bool {
        layer == .workbenchPage || openLayers.contains(layer)
    }

    /// Whether a higher layer is open above `layer`. Menus do not count here:
    /// a menu covers no layer, it only freezes the content of its own.
    func isCovered(_ layer: InterfaceLayer) -> Bool {
        openLayers.contains { $0 > layer }
    }

    /// Whether `layer` must keep the picture it had: a higher layer covers it,
    /// or a menu is open at or above it. A frozen surface keeps its current
    /// item, highlight and selection, and stops following the pointer.
    func isFrozen(_ layer: InterfaceLayer) -> Bool {
        isCovered(layer) || openMenuCounts.keys.contains { $0 >= layer }
    }

    /// Every layer that must keep its picture, so a surface can ask about the
    /// layer it is on rather than about the page underneath it. The same card
    /// grid appears on the workbench page, in the Command Panel and in the
    /// Playback Overlay, and each of those must answer for itself.
    var frozenLayers: Set<InterfaceLayer> {
        Set(InterfaceLayer.allCases.filter(isFrozen))
    }

    /// Every layer something else owns input above, answered the same way.
    var coveredLayers: Set<InterfaceLayer> {
        Set(InterfaceLayer.allCases.filter(isCovered))
    }

    /// Whether a menu that nothing covers is open. The main window's focus
    /// barrier asks this: while such a menu owns input, nothing underneath may
    /// take the keyboard back.
    var hasUncoveredOpenMenu: Bool {
        openMenuCounts.keys.contains { !isCovered($0) }
    }

    /// Whether a menu owned by `owner` is covered. A menu sits only above its
    /// own layer, so whatever covers that layer covers the menu with it.
    func isMenuCovered(ownedBy owner: InterfaceLayer) -> Bool {
        isCovered(owner)
    }

    /// See `registerOpenMenu(ownedBy:)`.
    final class OpenMenuToken {
        nonisolated(unsafe) private weak var registry: InterfaceLayerRegistry?
        private let owner: InterfaceLayer
        private let ownerTransitionGeneration: UInt64

        fileprivate init(registry: InterfaceLayerRegistry, owner: InterfaceLayer, ownerTransitionGeneration: UInt64) {
            self.registry = registry
            self.owner = owner
            self.ownerTransitionGeneration = ownerTransitionGeneration
        }

        deinit {
            // Menu owners live on the main actor, so the token is released
            // there too.
            let (registry, owner, generation) = (registry, owner, ownerTransitionGeneration)
            MainActor.assumeIsolated {
                registry?.menuDidClose(ownedBy: owner, ownerTransitionGeneration: generation)
            }
        }
    }
}

private struct InterfaceLayersKey: EnvironmentKey {
    static let defaultValue: InterfaceLayerRegistry? = nil
}

private struct IsWorkbenchPageCoveredKey: EnvironmentKey {
    static let defaultValue = false
}

private struct InterfaceLayerContextKey: EnvironmentKey {
    static let defaultValue = InterfaceLayerContext()
}

private struct IsDialogOpenKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// The registry, for surfaces that report menu transitions or need a
    /// direct answer. nil in hierarchies outside the main window.
    var interfaceLayers: InterfaceLayerRegistry? {
        get { self[InterfaceLayersKey.self] }
        set { self[InterfaceLayersKey.self] = newValue }
    }

    /// Whether something above the workbench page owns input — the playback
    /// page or a dialog. Cursor effects, menu-open triggers and external text
    /// selection stop while covered.
    var isWorkbenchPageCovered: Bool {
        get { self[IsWorkbenchPageCoveredKey.self] }
        set { self[IsWorkbenchPageCoveredKey.self] = newValue }
    }

    /// Which layer this subtree is on, and which layers must keep their
    /// picture. Ask it whether the surface reading it is frozen.
    var interfaceLayerContext: InterfaceLayerContext {
        get { self[InterfaceLayerContextKey.self] }
        set { self[InterfaceLayerContextKey.self] = newValue }
    }

    /// Whether a dialog is open. The player reads it as the loss of its focus,
    /// which a dialog in its own window used to take from the main window.
    var isDialogOpen: Bool {
        get { self[IsDialogOpenKey.self] }
        set { self[IsDialogOpenKey.self] = newValue }
    }
}

/// Publishes the registry's answers as plain environment values, so consumers
/// re-render only when an answer actually changes rather than on every
/// registry write.
struct InterfaceLayerCoverageBridge: ViewModifier {
    @ObservedObject var layers: InterfaceLayerRegistry

    func body(content: Content) -> some View {
        content
            .environment(\.interfaceLayers, layers)
            .environment(
                \.isWorkbenchPageCovered,
                layers.isCovered(.workbenchPage)
            )
            .environment(
                \.interfaceLayerContext,
                InterfaceLayerContext(
                    coveredLayers: layers.coveredLayers,
                    frozenLayers: layers.frozenLayers
                )
            )
            .environment(\.isDialogOpen, layers.hasOpenDialog)
    }
}


/// The freeze question answered from where the surface actually is.
///
/// A card grid is reused above the page it was written for: the Command Panel
/// and the Playback Overlay both show one. Asking the workbench page's answer
/// there reads back "frozen" the moment those layers open, which is exactly
/// when their own cards are the ones the reader is pointing at.
struct InterfaceLayerContext: Equatable {
    var layer: InterfaceLayer = .workbenchPage
    var sublayer: InterfaceSublayer = .content
    var coveredLayers: Set<InterfaceLayer> = []
    var frozenLayers: Set<InterfaceLayer> = []

    /// Whether something above the surface reading this owns input. Its own
    /// menus and pointer interactions stop while covered.
    var isCovered: Bool {
        coveredLayers.contains(layer)
    }

    /// Whether the surface reading this must keep the picture it had.
    var isFrozen: Bool {
        frozenLayers.contains(layer)
    }
}

extension View {
    /// Says which layer everything inside belongs to. A layer that hosts
    /// content written for the page below it must claim it.
    func interfaceLayer(_ layer: InterfaceLayer) -> some View {
        modifier(InterfaceLayerModifier(layer: layer))
    }

    func interfaceSublayer(_ sublayer: InterfaceSublayer) -> some View {
        modifier(InterfaceLayerModifier(sublayer: sublayer))
    }
}

/// The one way to hand main-window content to a separately hosted
/// `NSHostingView`.
///
/// The SwiftUI environment stops at a hosting boundary, so content given to
/// its own hosting view reads a nil registry and a default layer context that
/// is never frozen — its hover gates go silently blind. Non-menu surfaces wrap
/// their root view with `bridgedRootView`, while separately hosted menu
/// surfaces (offscreen measurement or AppKit-hosted menus) use
/// `bridgedMenuRootView` so `ignoresLayerFreeze` rows and scrollbars track
/// `isCovered(owner)` accurately without inheriting the frozen state of `owner`
/// itself.
@MainActor
enum InterfaceLayerHosting {
    static func bridgedRootView(
        _ view: AnyView,
        layers: InterfaceLayerRegistry?,
        context: InterfaceLayerContext,
        workbenchAccessibility: WorkbenchAccessibilityCoordinator? = nil,
        workbenchAccessibilityScope: AccessibilityScope? = nil,
        workbenchAccessibilitySection: Int? = nil,
        workbenchAccessibilityGroup: Int? = nil
    ) -> AnyView {
        var wrapped = AnyView(
            view
                .environment(\.interfaceLayers, layers)
                .environment(\.interfaceLayerContext, context)
                .environment(\.workbenchAccessibility, workbenchAccessibility)
        )
        if let workbenchAccessibilityScope {
            wrapped = AnyView(wrapped.environment(\.workbenchAccessibilityScope, workbenchAccessibilityScope))
        }
        if let workbenchAccessibilitySection {
            wrapped = AnyView(wrapped.environment(\.workbenchAccessibilitySection, workbenchAccessibilitySection))
        }
        if let workbenchAccessibilityGroup {
            wrapped = AnyView(wrapped.environment(\.workbenchAccessibilityGroup, workbenchAccessibilityGroup))
        }
        return wrapped
    }

    static func bridgedMenuRootView<Content: View>(
        _ view: Content,
        layers: InterfaceLayerRegistry?,
        owner: InterfaceLayer,
        workbenchAccessibility: WorkbenchAccessibilityCoordinator? = nil
    ) -> AnyView {
        let context = InterfaceLayerContext(
            layer: owner,
            coveredLayers: layers?.coveredLayers ?? [],
            frozenLayers: layers?.frozenLayers ?? []
        )
        return bridgedRootView(
            AnyView(view),
            layers: layers,
            context: context,
            workbenchAccessibility: workbenchAccessibility
        )
    }
}

private struct InterfaceLayerModifier: ViewModifier {
    var layer: InterfaceLayer? = nil
    var sublayer: InterfaceSublayer? = nil
    @Environment(\.interfaceLayerContext) private var context

    func body(content: Content) -> some View {
        content.environment(
            \.interfaceLayerContext,
            InterfaceLayerContext(
                layer: layer ?? context.layer,
                sublayer: sublayer ?? (layer != nil ? .content : context.sublayer),
                coveredLayers: context.coveredLayers,
                frozenLayers: context.frozenLayers
            )
        )
    }
}
