import AppKit
import SwiftUI

enum WindowMouseEventDisposition {
    case passthrough
    case consume
}

enum StaticTextFlowScope: Hashable {
    case menuModalPopover(windowNumber: Int, layer: InterfaceLayer)
    case dialog(windowNumber: Int, layer: InterfaceLayer, dialogID: WorkbenchDialogAccessibilityID?)
    case surface(windowNumber: Int, layer: InterfaceLayer)

    var windowNumber: Int {
        switch self {
        case .menuModalPopover(let wn, _), .dialog(let wn, _, _), .surface(let wn, _):
            return wn
        }
    }

    var layer: InterfaceLayer {
        switch self {
        case .menuModalPopover(_, let layer), .dialog(_, let layer, _), .surface(_, let layer):
            return layer
        }
    }

    var priorityRank: Int {
        switch self {
        case .menuModalPopover:
            return 1_000
        case .dialog(_, let layer, _):
            return 500 + layer.rawValue
        case .surface(_, let layer):
            return layer.rawValue
        }
    }
}

/// Global coordinator managing per-window continuous static text flow selection,
/// pure geometry content-container isolation, LazyVStack offscreen fragment retention,
/// edge auto-scrolling, clipboard serialization (`\t`/`\n`/fullCopyText), and same-window mutual exclusion.
@MainActor
final class WorkbenchStaticTextSelectionCoordinator: NSObject {
    static let shared = WorkbenchStaticTextSelectionCoordinator()
    private static let dragThreshold: CGFloat = 3.0
    private static let autoScrollInterval: TimeInterval = 1.0 / 30.0

    private struct WeakBox<Object: AnyObject> {
        weak var value: Object?
        init(_ value: Object? = nil) {
            self.value = value
        }
    }

    typealias DocPositionSnapshot = WorkbenchSelectableTextNSView.CachedScrollDocumentMetadata

    private struct FlowSortKey: Comparable {
        let containerTopY: CGFloat
        let containerSubRank: Int
        let innerMinY: CGFloat
        let innerMinX: CGFloat

        static func < (lhs: Self, rhs: Self) -> Bool {
            (lhs.containerTopY, lhs.containerSubRank, lhs.innerMinY, lhs.innerMinX)
                < (rhs.containerTopY, rhs.containerSubRank, rhs.innerMinY, rhs.innerMinX)
        }
    }

    private struct ScrollEdgeGate {
        var blocksUpward: Bool
        var blocksDownward: Bool
    }

    struct FlowCursor {
        weak var view: WorkbenchSelectableTextNSView?
        let utf16Offset: Int
        var docSnapshot: DocPositionSnapshot?
    }

    struct FlowAnchor {
        let start: FlowCursor
        let end: FlowCursor
    }

    private struct OffscreenSelectedFragment {
        let doc: DocPositionSnapshot
        var range: NSRange

        var selectedText: String? {
            WorkbenchSelectableTextNSView.extractSelectedText(
                from: doc.text,
                fullCopyText: doc.fullCopyText,
                range: range
            )
        }
    }

    private struct FlowNodeMetrics {
        let containerID: ObjectIdentifier?
        let sortKey: FlowSortKey
        let innerMaxY: CGFloat
        let innerMaxX: CGFloat
        let isVisible: Bool
        var allowsInvisiblePeerMerge: Bool { sortKey.containerSubRank == 1 }
    }

    private struct FlowNode {
        let view: WorkbenchSelectableTextNSView
        let metrics: FlowNodeMetrics
        let visualBounds: CGRect
        let visibleVisualLineRects: [CGRect]

        var sortKey: FlowSortKey { metrics.sortKey }
        var containerID: ObjectIdentifier? { metrics.containerID }
        var containerTopY: CGFloat { metrics.sortKey.containerTopY }
        var containerSubRank: Int { metrics.sortKey.containerSubRank }
        var innerSortMinY: CGFloat { metrics.sortKey.innerMinY }
        var innerSortMaxY: CGFloat { metrics.innerMaxY }
        var innerSortMinX: CGFloat { metrics.sortKey.innerMinX }
        var innerSortMaxX: CGFloat { metrics.innerMaxX }

        var visibleMinX: CGFloat {
            visibleVisualLineRects.map(\.minX).min() ?? visualBounds.minX
        }

        var visibleMaxX: CGFloat {
            visibleVisualLineRects.map(\.maxX).max() ?? visualBounds.maxX
        }

        var visibleMinY: CGFloat {
            visibleVisualLineRects.map(\.minY).min() ?? visualBounds.minY
        }

        var visibleMaxY: CGFloat {
            visibleVisualLineRects.map(\.maxY).max() ?? visualBounds.maxY
        }
    }

    private struct FlowSnapshot {
        let window: NSWindow
        let scope: StaticTextFlowScope
        let refHeight: CGFloat
        let nodes: [FlowNode]
        let flatViews: [WorkbenchSelectableTextNSView]
        let visibleRows: [(nodes: [FlowNode], minY: CGFloat, maxY: CGFloat)]
    }

    private struct ArmedContainerDragSession {
        weak var window: CueSeekerWindow?
        let container: ContentContainer
        let startWindowPoint: CGPoint
    }

    private struct ActiveFlowDragSession {
        weak var window: NSWindow?
        let scope: StaticTextFlowScope
        let startWindowPoint: CGPoint
        var latestWindowPoint: CGPoint
        let clickCount: Int
        let anchor: FlowAnchor
        var scrollEdgeGates: [ObjectIdentifier: ScrollEdgeGate] = [:]
    }

    private struct ExternalTableTargetEntry {
        weak var target: (any SubtitleTableExternalTextSelectionTarget)?
        weak var hostView: NSView?
    }

    private struct ActiveExternalTableDragSession {
        weak var target: (any SubtitleTableExternalTextSelectionTarget)?
        weak var window: CueSeekerWindow?
    }

    private enum ContentContainer: Equatable {
        case nonContentChrome
        case modalBackdrop
        case workbenchSidebar
        case settingsSidebar
        case settingsContent
        case workbenchPage
        case playbackPage
        case playbackOverlay
        case commandPanel
        case dialog(InterfaceLayer)
        case popoverMenu(MenuGate.Kind)

        var allowsExternalTextDrag: Bool {
            switch self {
            case .nonContentChrome, .modalBackdrop, .workbenchSidebar, .settingsSidebar:
                return false
            case .settingsContent, .workbenchPage, .playbackPage, .playbackOverlay,
                 .commandPanel, .dialog, .popoverMenu:
                return true
            }
        }

        var interfaceLayer: InterfaceLayer? {
            switch self {
            case .workbenchPage: return .workbenchPage
            case .playbackPage: return .playbackPage
            case .playbackOverlay: return .playbackOverlay
            case .commandPanel: return .commandPanel
            case .dialog(let layer): return layer
            default: return nil
            }
        }
    }

    private enum LeftClickHitKind {
        case scrollbar
        case editableTextInput
        case interactiveControl
        case selectableStaticText(WorkbenchSelectableTextNSView)
        case dedicatedTableSurface
        case dedicatedReelSurface
        case nonInteractiveBlank
    }

    private final class WindowState {
        let windowID: ObjectIdentifier
        weak var window: NSWindow?
        var selectedViewRefs: [WeakBox<WorkbenchSelectableTextNSView>] = []
        var offscreenFragments: [OffscreenSelectedFragment] = []
        var activeScope: StaticTextFlowScope?
        var armedDragSession: ArmedContainerDragSession?
        var activeDragSession: ActiveFlowDragSession?
        var activeExternalTableDragSession: ActiveExternalTableDragSession?
        var autoScrollTimer: Timer?

        init(window: NSWindow) {
            self.windowID = ObjectIdentifier(window)
            self.window = window
        }
    }

    private var windowStates: [ObjectIdentifier: WindowState] = [:]
    private var externalTableEntries: [ExternalTableTargetEntry] = []

    private func pruneDeadWindowStates() {
        windowStates = windowStates.filter { $0.value.window != nil }
        externalTableEntries.removeAll { $0.target == nil || $0.hostView == nil }
    }

    private func state(for window: NSWindow) -> WindowState {
        pruneDeadWindowStates()
        let key = ObjectIdentifier(window)
        if let existing = windowStates[key] {
            return existing
        }
        let created = WindowState(window: window)
        windowStates[key] = created
        return created
    }

    private func existingState(for window: NSWindow?) -> WindowState? {
        guard let window else { return nil }
        pruneDeadWindowStates()
        return windowStates[ObjectIdentifier(window)]
    }

    private func liveSelectedViews(in state: WindowState) -> [WorkbenchSelectableTextNSView] {
        guard let window = state.window else { return [] }
        return state.selectedViewRefs.compactMap { ref in
            guard let view = ref.value, view.window === window, view.hasSelection else {
                return nil
            }
            return view
        }
    }

    private func pruneOffscreenFragments(in state: WindowState) {
        guard let window = state.window else {
            state.offscreenFragments.removeAll()
            return
        }
        state.offscreenFragments.removeAll { !isValidOffscreenFragment($0, in: window) }
    }

    private func isValidOffscreenFragment(
        _ fragment: OffscreenSelectedFragment,
        in window: NSWindow
    ) -> Bool {
        guard fragment.range.length > 0,
              fragment.doc.scope.windowNumber == window.windowNumber,
              let scrollView = fragment.doc.scrollView,
              scrollView.window === window,
              !scrollView.isHiddenOrHasHiddenAncestor
        else {
            return false
        }
        if let cueWindow = window as? CueSeekerWindow,
           let layers = cueWindow.interfaceLayers,
           layers.isCovered(fragment.doc.scope.layer)
        {
            return false
        }
        if let mainWindow = window as? CueSeekerMainWindow {
            if mainWindow.isBehindDialog(scrollView) {
                return false
            }
            if mainWindow.isWorkbenchCovered(), fragment.doc.scope.layer == .workbenchPage {
                return false
            }
        }
        return true
    }

    func hasOffscreenSelections(in window: NSWindow) -> Bool {
        windowStates[ObjectIdentifier(window)]?.offscreenFragments.isEmpty == false
    }

    private func hasRetainableSelection(in state: WindowState) -> Bool {
        pruneOffscreenFragments(in: state)
        return liveSelectedViews(in: state).contains { $0.canRetainSelection }
            || !state.offscreenFragments.isEmpty
    }

    var isDraggingSelection: Bool {
        pruneDeadWindowStates()
        return windowStates.values.contains {
            $0.activeDragSession?.window?.contentView != nil
                || $0.activeExternalTableDragSession?.window?.contentView != nil
        }
    }

    var activeDragWindow: NSWindow? {
        pruneDeadWindowStates()
        for state in windowStates.values {
            if let dragWindow = state.activeDragSession?.window, dragWindow.contentView != nil {
                return dragWindow
            }
            if let externalWindow = state.activeExternalTableDragSession?.window, externalWindow.contentView != nil {
                return externalWindow
            }
        }
        return nil
    }

    private override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAppDidResignActive(_:)),
            name: NSApplication.didResignActiveNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleWindowDidResignKey(_:)),
            name: NSWindow.didResignKeyNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleWindowWillClose(_:)),
            name: NSWindow.willCloseNotification,
            object: nil
        )
    }

    func registerExternalSelectionTarget(
        _ target: any SubtitleTableExternalTextSelectionTarget,
        hostView: NSView
    ) {
        externalTableEntries.removeAll { $0.target == nil || $0.hostView == nil || $0.target === target }
        externalTableEntries.append(ExternalTableTargetEntry(target: target, hostView: hostView))
    }

    func unregisterExternalSelectionTarget(
        _ target: any SubtitleTableExternalTextSelectionTarget
    ) {
        cancelExternalSelection(for: target)
        externalTableEntries.removeAll { $0.target == nil || $0.target === target }
    }

    func cancelExternalSelection(
        for target: any SubtitleTableExternalTextSelectionTarget
    ) {
        for state in windowStates.values {
            guard state.activeExternalTableDragSession?.target === target else { continue }
            let dragWindow = state.activeExternalTableDragSession?.window
            state.activeExternalTableDragSession = nil
            target.cancelExternalTextSelection()
            if let dragWindow {
                AppPointerShape.reevaluate(in: dragWindow)
            }
        }
    }

    private func externalTableTarget(in window: NSWindow) -> ExternalTableTargetEntry? {
        externalTableEntries.removeAll { $0.target == nil || $0.hostView == nil }
        return externalTableEntries.first { $0.hostView?.window === window }
    }

    func canCopyRegisteredExternalTableTextSelection(in window: NSWindow?) -> Bool {
        guard let window,
              let target = externalTableTarget(in: window)?.target
        else {
            return false
        }
        return target.canCopyTableTextSelection
    }

    @discardableResult
    func copyRegisteredExternalTableTextSelection(
        in window: NSWindow?,
        to pasteboard: NSPasteboard = .general
    ) -> Bool {
        guard let window,
              let target = externalTableTarget(in: window)?.target
        else {
            return false
        }
        return target.copyTableTextSelectionForWindow(to: pasteboard)
    }

    func clearRegisteredExternalTableTextSelection(in window: NSWindow) {
        externalTableTarget(in: window)?.target?.clearTextSelection()
    }

    func clearReadOnlySelections(
        in window: NSWindow?,
        belowLayer upperLayer: InterfaceLayer? = nil,
        onOrAboveLayer lowerBoundLayer: InterfaceLayer? = nil,
        clearStatic: Bool = true,
        clearTable: Bool = true,
        clearReel: Bool = true,
        exceptReelDocument: PlaybackSubtitleFocusReelDocumentView? = nil
    ) {
        guard let window else { return }
        if clearStatic, let state = existingState(for: window) {
            if upperLayer == nil && lowerBoundLayer == nil {
                clearStaticFlowState(in: state, reapplyCursor: false)
            } else {
                clearStaticFlowState(
                    in: state,
                    belowLayer: upperLayer,
                    onOrAboveLayer: lowerBoundLayer
                )
            }
        }
        if clearTable {
            if upperLayer == nil && lowerBoundLayer == nil {
                clearRegisteredExternalTableTextSelection(in: window)
            } else if let entry = externalTableTarget(in: window),
                      let tableLayer = (entry.target as? SubtitleTableView.Coordinator)?.interfaceLayerContext.layer
            {
                let matchesUpper = upperLayer.map { tableLayer < $0 } ?? true
                let matchesLower = lowerBoundLayer.map { tableLayer >= $0 } ?? true
                if matchesUpper && matchesLower {
                    entry.target?.clearTextSelection()
                }
            }
        }
        if clearReel {
            let maxLayer = upperLayer.flatMap { InterfaceLayer(rawValue: $0.rawValue - 1) }
            PlaybackSubtitleFocusReelContainerView.clearTextSelection(
                in: window,
                minLayer: lowerBoundLayer,
                maxLayer: maxLayer,
                exceptDocument: exceptReelDocument
            )
        }
    }

    private func resetActiveDrags(
        in state: WindowState,
        reapplyCursor: Bool,
        cancelExternalTarget: Bool = false
    ) {
        stopAutoScroll(in: state)
        let previousDragWindow = state.activeDragSession?.window ?? state.activeExternalTableDragSession?.window
        state.armedDragSession = nil
        state.activeDragSession = nil
        cancelActiveExternalTableDrag(in: state)
        if cancelExternalTarget, let window = state.window {
            externalTableTarget(in: window)?.target?.cancelExternalTextSelection()
            AppPointerShape.reevaluate(in: window)
        } else if reapplyCursor, let previousDragWindow {
            AppPointerShape.reevaluate(in: previousDragWindow)
        }
    }

    private func clearScopeIfIdle(in state: WindowState) {
        if state.selectedViewRefs.isEmpty,
           state.offscreenFragments.isEmpty,
           state.activeDragSession == nil
        {
            state.activeScope = nil
        }
    }

    private func clearStaticFlowState(
        in state: WindowState,
        belowLayer upperLayer: InterfaceLayer? = nil,
        onOrAboveLayer lowerBoundLayer: InterfaceLayer? = nil,
        reapplyCursor: Bool = true
    ) {
        if upperLayer == nil && lowerBoundLayer == nil {
            resetActiveDrags(in: state, reapplyCursor: reapplyCursor)
            state.activeScope = nil
            state.offscreenFragments.removeAll()
            let refs = state.selectedViewRefs
            state.selectedViewRefs.removeAll()
            for ref in refs {
                ref.value?.clearSelection(notifyCoordinator: false)
            }
            return
        }

        func matchesLayer(_ layer: InterfaceLayer) -> Bool {
            let matchesUpper = upperLayer.map { layer < $0 } ?? true
            let matchesLower = lowerBoundLayer.map { layer >= $0 } ?? true
            return matchesUpper && matchesLower
        }

        if let session = state.activeDragSession, matchesLayer(session.scope.layer) {
            stopAutoScroll(in: state)
            state.activeDragSession = nil
        }
        if let armed = state.armedDragSession,
           let armedLayer = armed.container.interfaceLayer,
           matchesLayer(armedLayer)
        {
            state.armedDragSession = nil
        }
        if let activeScope = state.activeScope, matchesLayer(activeScope.layer) {
            state.activeScope = nil
        }
        state.offscreenFragments.removeAll { matchesLayer($0.doc.scope.layer) }
        var keptRefs: [WeakBox<WorkbenchSelectableTextNSView>] = []
        for ref in state.selectedViewRefs {
            guard let view = ref.value else { continue }
            if matchesLayer(view.interfaceLayerContext.layer) {
                view.clearSelection(notifyCoordinator: false)
            } else if view.hasSelection {
                keptRefs.append(ref)
            }
        }
        state.selectedViewRefs = keptRefs
    }

    func unregister(_ view: WorkbenchSelectableTextNSView) {
        for state in windowStates.values {
            let owned = state.selectedViewRefs.contains { $0.value === view }
                || state.activeDragSession?.anchor.start.view === view
                || state.activeDragSession?.anchor.end.view === view
            guard owned else { continue }
            state.selectedViewRefs.removeAll { $0.value == nil || $0.value === view }
            if state.activeDragSession?.anchor.start.view === view
                || state.activeDragSession?.anchor.end.view === view
            {
                stopAutoScroll(in: state)
                let dragWindow = state.activeDragSession?.window
                state.activeDragSession = nil
                if let dragWindow {
                    AppPointerShape.reevaluate(in: dragWindow)
                }
            }
            clearScopeIfIdle(in: state)
        }
    }

    func handleViewUnmounted(_ view: WorkbenchSelectableTextNSView) {
        let targetState = existingState(for: view.cachedScrollDocumentMetadata?.window ?? view.window)
            ?? windowStates.values.first { state in
                state.selectedViewRefs.contains { $0.value === view }
                    || state.activeDragSession?.anchor.start.view === view
                    || state.activeDragSession?.anchor.end.view === view
            }
        guard let state = targetState else { return }

        state.selectedViewRefs.removeAll { $0.value == nil || $0.value === view }

        let meta = view.cachedScrollDocumentMetadata
        if view.hasSelection,
           let selectedRange = view.selectedRange,
           let meta,
           let scrollView = meta.scrollView,
           let window = state.window,
           scrollView.window === window,
           !scrollView.isHiddenOrHasHiddenAncestor
        {
            state.offscreenFragments.removeAll {
                $0.doc.scrollView === scrollView
                    && $0.doc.scope == meta.scope
                    && abs($0.doc.docLineMinY - meta.docLineMinY) <= 1.0
                    && abs($0.doc.docBoundsMinX - meta.docBoundsMinX) <= 1.0
            }
            state.offscreenFragments.append(
                OffscreenSelectedFragment(doc: meta, range: selectedRange)
            )
            state.activeScope = meta.scope
            view.clearSelection(notifyCoordinator: false)
            Task { @MainActor [weak self, weak window] in
                guard let self, let window, let delayedState = self.existingState(for: window) else {
                    return
                }
                self.pruneOffscreenFragments(in: delayedState)
                self.clearScopeIfIdle(in: delayedState)
            }
        } else {
            view.clearSelection(notifyCoordinator: false)
            clearScopeIfIdle(in: state)
        }
    }

    func restoreOffscreenSelectionIfNeeded(
        for view: WorkbenchSelectableTextNSView,
        allowDisplayInvalidation: Bool = true
    ) {
        guard let window = view.window,
              let state = windowStates[ObjectIdentifier(window)],
              !state.offscreenFragments.isEmpty,
              let scrollView = view.enclosingScrollView,
              let scope = view.flowScope,
              view.canRetainSelection
        else {
            return
        }
        pruneOffscreenFragments(in: state)
        guard !state.offscreenFragments.isEmpty else { return }
        view.refreshScrollDocumentMetadata()
        guard let meta = view.cachedScrollDocumentMetadata else { return }

        let candidates = state.offscreenFragments.enumerated().filter { _, fragment in
            fragment.doc.scrollView === scrollView
                && fragment.doc.scope == scope
                && fragment.doc.text == view.text
                && fragment.doc.fullCopyText == view.fullCopyText
                && abs(fragment.doc.docBoundsMinX - meta.docBoundsMinX) <= 8.0
                && abs(fragment.doc.docLineMinY - meta.docLineMinY) <= 28.0
        }
        guard let best = candidates.min(by: {
            abs($0.element.doc.docLineMinY - meta.docLineMinY)
                < abs($1.element.doc.docLineMinY - meta.docLineMinY)
        }) else {
            return
        }
        let fragment = state.offscreenFragments.remove(at: best.offset)
        view.setFlowSelectedRange(
            fragment.range,
            allowDisplayInvalidation: allowDisplayInvalidation
        )
        if !state.selectedViewRefs.contains(where: { $0.value === view }) {
            state.selectedViewRefs.append(WeakBox(view))
        }
        state.activeScope = scope
    }

    // MARK: - Multi-Click Node Mouse Tracking

    func prepareMultiClickDrag(
        in view: WorkbenchSelectableTextNSView,
        startWindowPoint: CGPoint,
        clickCount: Int,
        initialAnchorRange: NSRange?
    ) {
        guard clickCount >= 2, let window = view.window else { return }
        let state = state(for: window)
        resetActiveDrags(in: state, reapplyCursor: true)
        clearSelectedViews(in: state, except: view)
        state.offscreenFragments.removeAll()
        clearRegisteredExternalTableTextSelection(in: window)
        PlaybackSubtitleFocusReelContainerView.clearTextSelection(in: window)
        state.activeScope = view.flowScope
        view.refreshScrollDocumentMetadata()

        let docSnap = view.cachedScrollDocumentMetadata
        if let initialAnchorRange, initialAnchorRange.length > 0 {
            state.selectedViewRefs = [WeakBox(view)]
            if let scope = view.flowScope {
                let anchor = FlowAnchor(
                    start: FlowCursor(view: view, utf16Offset: initialAnchorRange.location, docSnapshot: docSnap),
                    end: FlowCursor(view: view, utf16Offset: NSMaxRange(initialAnchorRange), docSnapshot: docSnap)
                )
                state.activeDragSession = ActiveFlowDragSession(
                    window: window,
                    scope: scope,
                    startWindowPoint: startWindowPoint,
                    latestWindowPoint: startWindowPoint,
                    clickCount: clickCount,
                    anchor: anchor
                )
                PointerHoverSession.markTextSelectionActivated(in: window)
                AppPointerShape.pointerMoved(in: window, at: startWindowPoint)
            }
        } else {
            state.selectedViewRefs.removeAll()
        }
    }

    // MARK: - Window External Drag Entry & Container Isolation

    private func resolveContentContainer(
        atWindowPoint windowPoint: CGPoint,
        event: NSEvent,
        in window: CueSeekerWindow
    ) -> ContentContainer {
        for buttonType: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
            if let button = window.standardWindowButton(buttonType),
               !button.isHidden,
               button.convert(button.bounds, to: nil).contains(windowPoint)
            {
                return .nonContentChrome
            }
        }
        guard let contentView = window.contentView else {
            return .nonContentChrome
        }
        let contentFrame = contentView.convert(contentView.bounds, to: nil).standardized
        let topOffset = contentFrame.maxY - windowPoint.y
        let leadingOffset = windowPoint.x - contentFrame.minX
        func centeredRect(_ size: CGSize) -> CGRect {
            CGRect(
                x: contentFrame.midX - size.width / 2,
                y: contentFrame.midY - size.height / 2,
                width: size.width,
                height: size.height
            ).insetBy(dx: -1, dy: -1)
        }

        if let menuGate = window.interfaceLayers?.menuGate {
            for kind: MenuGate.Kind in [.coverSummaryDescriptionPopover, .colorPicker] where
                menuGate.activeMenuContainsWindowPoint(kind: kind, event: event, in: window)
            {
                return .popoverMenu(kind)
            }
        }

        if let layers = window.interfaceLayers, layers.hasOpenDialog {
            let activeDialogLayer: InterfaceLayer = layers.isOpen(.stackedDialog) ? .stackedDialog : .dialog
            let dialogTopBandHeight: CGFloat = (window is CueSeekerMainWindow)
                ? (layers.isOpen(.playbackPage)
                    ? WorkbenchControlMetrics.redesignAppTopbarHeight
                    : AppShellLayout.topBarHeight)
                : WorkbenchControlMetrics.redesignSettingsTitlebarHeight
            if let size = layers.topDialogSize, size.width > 0, size.height > 0, centeredRect(size).contains(windowPoint) {
                return .dialog(activeDialogLayer)
            }
            return topOffset < dialogTopBandHeight ? .nonContentChrome : .modalBackdrop
        }

        guard let mainWindow = window as? CueSeekerMainWindow else {
            if topOffset < WorkbenchControlMetrics.redesignSettingsTitlebarHeight {
                return .nonContentChrome
            }
            return leadingOffset < WorkbenchControlMetrics.redesignSettingsSidebarWidth ? .settingsSidebar : .settingsContent
        }

        if let layers = mainWindow.interfaceLayers {
            if layers.isOpen(.commandPanel) {
                let panelSize = CGSize(
                    width: min(
                        WorkbenchControlMetrics.redesignCommandPanelMaxWidth,
                        max(0, contentFrame.width - WorkbenchControlMetrics.redesignCommandPanelViewportInset * 2)
                    ),
                    height: min(
                        WorkbenchControlMetrics.redesignCommandPanelMaxHeight,
                        max(0, contentFrame.height - WorkbenchControlMetrics.redesignCommandPanelViewportInset * 2)
                    )
                )
                if centeredRect(panelSize).contains(windowPoint) {
                    return .commandPanel
                }
                return topOffset < WorkbenchControlMetrics.redesignAppTopbarHeight ? .nonContentChrome : .modalBackdrop
            }
            if layers.isOpen(.playbackOverlay) {
                return topOffset < WorkbenchControlMetrics.redesignAppTopbarHeight ? .nonContentChrome : .playbackOverlay
            }
            if layers.isOpen(.playbackPage) {
                return topOffset < WorkbenchControlMetrics.redesignAppTopbarHeight ? .nonContentChrome : .playbackPage
            }
        }

        if topOffset < AppShellLayout.topBarHeight {
            return .nonContentChrome
        }
        if mainWindow.isOccludedWorkbenchPoint(windowPoint)
            || (mainWindow.isWorkbenchDockedSidebarVisible(contentFrame.width)
                && leadingOffset < AppShellLayout.sidebarWidth)
        {
            return .workbenchSidebar
        }
        return .workbenchPage
    }

    private func container(
        for layer: InterfaceLayer,
        in window: NSWindow,
        isMenuModalPopover: Bool = false
    ) -> ContentContainer {
        if isMenuModalPopover {
            return .popoverMenu(.coverSummaryDescriptionPopover)
        }
        if !(window is CueSeekerMainWindow), !layer.isDialog {
            return .settingsContent
        }
        switch layer {
        case .workbenchPage: return .workbenchPage
        case .playbackPage: return .playbackPage
        case .playbackOverlay: return .playbackOverlay
        case .commandPanel: return .commandPanel
        case .dialog, .stackedDialog: return .dialog(layer)
        }
    }

    private func scope(
        _ scope: StaticTextFlowScope,
        belongsTo targetContainer: ContentContainer,
        in window: NSWindow
    ) -> Bool {
        let isPopover: Bool = {
            if case .menuModalPopover = scope { return true }
            return false
        }()
        return container(for: scope.layer, in: window, isMenuModalPopover: isPopover) == targetContainer
    }

    private func classifyLeftClickHit(
        _ hitView: NSView?,
        atWindowPoint windowPoint: CGPoint,
        in window: CueSeekerWindow
    ) -> LeftClickHitKind {
        var candidate = hitView
        while let view = candidate {
            if view is TableScrollbarOverlayView || view is NSScroller {
                return .scrollbar
            }
            if view is WorkbenchSingleLineContainerOverlayView
                || view is WorkbenchTextAreaContainerView
            {
                return .editableTextInput
            }
            if let field = view as? NSTextField, field.isEditable {
                return .editableTextInput
            }
            if let textView = view as? NSTextView, textView.isEditable {
                return .editableTextInput
            }
            if let selectable = view as? WorkbenchSelectableTextNSView, selectable.canInteract {
                if selectable.onTap != nil {
                    let isInsideHotspot = selectable.tapContainsWindowPoint?(windowPoint) ?? true
                    return isInsideHotspot ? .interactiveControl : .nonInteractiveBlank
                }
                return .selectableStaticText(selectable)
            }
            if let documentView = view as? SubtitleVirtualTableDocumentView {
                if documentView.coordinator?.isInteractiveControlHit(atWindowPoint: windowPoint) == true {
                    return .interactiveControl
                }
                if documentView.coordinator?.containsOccupiedBodyWindowPoint(windowPoint) == true {
                    return .dedicatedTableSurface
                }
            }
            if let headerView = view as? SubtitleVirtualTableHeaderView {
                let headerPoint = headerView.convert(windowPoint, from: nil)
                if headerView.shouldRouteTextSelectionMouseDown(at: headerPoint, excluding: nil) {
                    return .dedicatedTableSurface
                }
                return .interactiveControl
            }
            if view is SubtitleTableHeaderTextOverlayView {
                return .dedicatedTableSurface
            }
            if view is PlaybackSubtitleFocusReelDocumentView {
                return .dedicatedReelSurface
            }
            if view is NSControl {
                return .interactiveControl
            }
            if let dragRegion = view as? CueSeekerNativeDragRegionView,
               dragRegion.contains(windowPoint: windowPoint)
            {
                return .interactiveControl
            }
            if let draggable = view as? DraggableNSView, draggable.allowsHitTesting {
                return .interactiveControl
            }
            candidate = view.superview
        }

        if CueSeekerNativeDragRegionView.containsActiveRegion(atWindowPoint: windowPoint, in: window) {
            return .interactiveControl
        }
        return .nonInteractiveBlank
    }

    private func clearSameContainerSelections(
        in window: CueSeekerWindow,
        matching clickedContainer: ContentContainer
    ) {
        if let state = existingState(for: window) {
            let staticScope = state.activeScope
                ?? liveSelectedViews(in: state).first?.flowScope
                ?? state.offscreenFragments.first?.doc.scope
            if let staticScope, scope(staticScope, belongsTo: clickedContainer, in: window) {
                clearStaticFlowState(in: state, reapplyCursor: false)
            }
        }
        if let entry = externalTableTarget(in: window),
           let tableLayer = (entry.target as? SubtitleTableView.Coordinator)?.interfaceLayerContext.layer,
           container(for: tableLayer, in: window) == clickedContainer
        {
            entry.target?.clearTextSelection()
        }
        if let layer = clickedContainer.interfaceLayer {
            PlaybackSubtitleFocusReelContainerView.clearTextSelection(
                in: window,
                minLayer: layer,
                maxLayer: layer
            )
        }
    }

    func handleWindowLeftMouseDown(window: CueSeekerWindow, event: NSEvent) {
        let windowPoint = event.locationInWindow
        let state = state(for: window)
        resetActiveDrags(in: state, reapplyCursor: true)

        guard let contentView = window.contentView else {
            return
        }

        let contentFrame = contentView.convert(contentView.bounds, to: nil).standardized
        let hitView = contentView.superview?.hitTest(windowPoint)
            ?? contentView.hitTest(contentView.convert(windowPoint, from: nil))

        let clickedContainer = resolveContentContainer(atWindowPoint: windowPoint, event: event, in: window)
        let hitKind = classifyLeftClickHit(hitView, atWindowPoint: windowPoint, in: window)

        switch hitKind {
        case .scrollbar, .interactiveControl, .dedicatedReelSurface, .dedicatedTableSurface:
            return
        case .selectableStaticText where event.clickCount >= 2:
            return
        case .editableTextInput:
            clearSameContainerSelections(in: window, matching: clickedContainer)
            return
        case .selectableStaticText, .nonInteractiveBlank:
            clearSameContainerSelections(in: window, matching: clickedContainer)
        }

        guard clickedContainer.allowsExternalTextDrag,
              contentFrame.width > 0,
              contentFrame.height > 0,
              contentFrame.contains(windowPoint),
              !SubtitleTableActiveTextDragState.isDraggingSelection
        else {
            return
        }

        if let mainWindow = window as? CueSeekerMainWindow,
           mainWindow.isFocusLocked(),
           !Self.collectFlowViews(in: contentView, forCopy: false).contains(where: \.allowsMenuModalInteraction)
        {
            return
        }

        state.armedDragSession = ArmedContainerDragSession(
            window: window,
            container: clickedContainer,
            startWindowPoint: windowPoint
        )
    }

    func handleWindowLeftMouseDragged(
        window: CueSeekerWindow,
        event: NSEvent
    ) -> WindowMouseEventDisposition {
        let currentWindowPoint = event.locationInWindow
        let state = state(for: window)

        if let tableDrag = state.activeExternalTableDragSession {
            guard tableDrag.window === window,
                  let target = tableDrag.target,
                  target.updateExternalTextSelection(windowPoint: currentWindowPoint)
            else {
                cancelActiveExternalTableDrag(in: state)
                return .passthrough
            }
            PointerHoverScrollState.shared.notePointerMoved(atScreenLocation: NSEvent.mouseLocation)
            AppPointerShape.pointerMoved(in: window, at: currentWindowPoint)
            return .consume
        }

        if var dragSession = state.activeDragSession {
            guard dragSession.window === window,
                  let snapshot = buildFlowSnapshot(in: window, preferredScope: dragSession.scope, allowEmptyMounted: true)
            else {
                clearStaticFlowState(in: state, reapplyCursor: false)
                AppPointerShape.pointerMoved(in: window, at: currentWindowPoint)
                return .passthrough
            }
            dragSession.latestWindowPoint = currentWindowPoint
            syncScrollEdgeGates(in: &dragSession, window: window, snapshot: snapshot)
            state.activeDragSession = dragSession

            if let focus = project(windowPoint: currentWindowPoint, in: snapshot) {
                applyFlowSelection(
                    in: state,
                    anchor: dragSession.anchor,
                    focus: focus,
                    clickCount: dragSession.clickCount,
                    in: snapshot
                )
            }
            updateAutoScrollState(in: state)
            AppPointerShape.pointerMoved(in: window, at: currentWindowPoint)
            return .consume
        }

        guard let armed = state.armedDragSession else {
            return .passthrough
        }
        guard armed.window === window,
              window.contentView != nil,
              !SubtitleTableActiveTextDragState.isDraggingSelection
        else {
            state.armedDragSession = nil
            return .passthrough
        }

        guard hypot(
            currentWindowPoint.x - armed.startWindowPoint.x,
            currentWindowPoint.y - armed.startWindowPoint.y
        ) >= Self.dragThreshold else {
            return .passthrough
        }

        if let snapshot = buildFlowSnapshot(in: window, preferredScope: nil, container: armed.container),
           var anchorPos = project(windowPoint: armed.startWindowPoint, in: snapshot),
           let focusPos = project(windowPoint: currentWindowPoint, in: snapshot),
           hasNonEmptyFlowSelection(from: anchorPos, to: focusPos, in: snapshot)
        {
            state.armedDragSession = nil
            if let anchorView = anchorPos.view {
                anchorView.refreshScrollDocumentMetadata()
                anchorPos.docSnapshot = anchorView.cachedScrollDocumentMetadata
            }
            let anchor = FlowAnchor(start: anchorPos, end: anchorPos)
            state.activeScope = snapshot.scope
            clearRegisteredExternalTableTextSelection(in: window)
            PlaybackSubtitleFocusReelContainerView.clearTextSelection(in: window)
            var dragSession = ActiveFlowDragSession(
                window: window,
                scope: snapshot.scope,
                startWindowPoint: armed.startWindowPoint,
                latestWindowPoint: currentWindowPoint,
                clickCount: 1,
                anchor: anchor
            )
            syncScrollEdgeGates(in: &dragSession, window: window, snapshot: snapshot)
            state.activeDragSession = dragSession
            PointerHoverSession.markTextSelectionActivated(in: window)
            applyFlowSelection(
                in: state,
                anchor: anchor,
                focus: focusPos,
                clickCount: 1,
                in: snapshot
            )
            updateAutoScrollState(in: state)
            AppPointerShape.pointerMoved(in: window, at: currentWindowPoint)
            return .consume
        }

        if armed.container == .workbenchPage,
           let entry = externalTableTarget(in: window),
           let tableTarget = entry.target,
           let hostView = entry.hostView,
           !hostView.isHiddenOrHasHiddenAncestor,
           tableTarget.canBeginExternalTextSelection,
           beginExternalTableDrag(
               in: state,
               target: tableTarget,
               armed: armed,
               currentWindowPoint: currentWindowPoint
           )
        {
            return .consume
        }

        return .passthrough
    }

    func handleWindowLeftMouseUp(
        window: CueSeekerWindow,
        event: NSEvent
    ) -> WindowMouseEventDisposition {
        guard let state = existingState(for: window) else {
            return .passthrough
        }
        state.armedDragSession = nil

        if let tableDrag = state.activeExternalTableDragSession {
            state.activeExternalTableDragSession = nil
            let currentWindowPoint = event.locationInWindow
            if tableDrag.window === window, let target = tableDrag.target {
                let handled = target.endExternalTextSelection(windowPoint: currentWindowPoint)
                if !handled {
                    target.cancelExternalTextSelection()
                }
            } else {
                tableDrag.target?.cancelExternalTextSelection()
            }
            AppPointerShape.pointerMoved(in: window, at: currentWindowPoint)
            return .consume
        }

        guard let dragSession = state.activeDragSession else {
            return .passthrough
        }

        let currentWindowPoint = event.locationInWindow
        if dragSession.window === window,
           let snapshot = buildFlowSnapshot(in: window, preferredScope: dragSession.scope, allowEmptyMounted: true),
           let focus = project(windowPoint: currentWindowPoint, in: snapshot)
        {
            applyFlowSelection(
                in: state,
                anchor: dragSession.anchor,
                focus: focus,
                clickCount: dragSession.clickCount,
                in: snapshot
            )
        }
        stopAutoScroll(in: state)
        state.activeDragSession = nil
        state.selectedViewRefs.forEach { $0.value?.resetTrackingMouse() }
        AppPointerShape.pointerMoved(in: window, at: currentWindowPoint)
        if !hasRetainableSelection(in: state) {
            clearStaticFlowState(in: state, reapplyCursor: false)
        }

        return .consume
    }

    private func beginExternalTableDrag(
        in state: WindowState,
        target: any SubtitleTableExternalTextSelectionTarget,
        armed: ArmedContainerDragSession,
        currentWindowPoint: CGPoint
    ) -> Bool {
        guard let window = armed.window,
              target.beginExternalTextSelection(
                  startWindowPoint: armed.startWindowPoint,
                  currentWindowPoint: currentWindowPoint
              )
        else {
            return false
        }
        state.armedDragSession = nil
        state.activeExternalTableDragSession = ActiveExternalTableDragSession(
            target: target,
            window: window
        )
        PointerHoverSession.markTextSelectionActivated(in: window)
        PointerHoverScrollState.shared.notePointerMoved(atScreenLocation: NSEvent.mouseLocation)
        AppPointerShape.pointerMoved(in: window, at: currentWindowPoint)
        return true
    }

    private func cancelActiveExternalTableDrag(in state: WindowState) {
        guard let tableDrag = state.activeExternalTableDragSession else {
            return
        }
        state.activeExternalTableDragSession = nil
        tableDrag.target?.cancelExternalTextSelection()
    }

    // MARK: - Viewport Edge Auto-Scroll

    private func updateAutoScrollState(in state: WindowState) {
        guard resolveAutoScrollStep(in: state) != nil else {
            stopAutoScroll(in: state)
            return
        }
        guard state.autoScrollTimer == nil else {
            return
        }
        let timer = Timer(
            timeInterval: Self.autoScrollInterval,
            target: self,
            selector: #selector(handleAutoScrollTimerTick(_:)),
            userInfo: nil,
            repeats: true
        )
        state.autoScrollTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func stopAutoScroll(in state: WindowState) {
        state.autoScrollTimer?.invalidate()
        state.autoScrollTimer = nil
    }

    @objc private func handleAutoScrollTimerTick(_ timer: Timer) {
        pruneDeadWindowStates()
        guard let state = windowStates.values.first(where: { $0.autoScrollTimer === timer }) else {
            timer.invalidate()
            return
        }
        if state.activeDragSession?.window.map({ !PointerHoverSession.hasActivePrimaryButtonPress(in: $0) }) ?? true {
            stopAutoScroll(in: state)
            if let session = state.activeDragSession {
                let window = session.window
                let lastPoint = session.latestWindowPoint
                state.activeDragSession = nil
                if let window {
                    AppPointerShape.pointerMoved(in: window, at: lastPoint)
                }
                if !hasRetainableSelection(in: state) {
                    clearStaticFlowState(in: state, reapplyCursor: false)
                }
            }
            return
        }
        _ = stepAutoScroll(in: state)
    }

    private func stepAutoScroll(in state: WindowState) -> Bool {
        guard let session = state.activeDragSession,
              let window = session.window,
              let step = resolveAutoScrollStep(in: state)
        else {
            stopAutoScroll(in: state)
            return false
        }

        let clipView = step.scrollView.contentView
        clipView.scroll(to: step.nextClipOrigin)
        step.scrollView.reflectScrolledClipView(clipView)
        window.contentView?.layoutSubtreeIfNeeded()

        if let snapshot = buildFlowSnapshot(in: window, preferredScope: session.scope, allowEmptyMounted: true),
           let focus = project(windowPoint: session.latestWindowPoint, in: snapshot)
        {
            applyFlowSelection(
                in: state,
                anchor: session.anchor,
                focus: focus,
                clickCount: session.clickCount,
                in: snapshot
            )
        }
        if resolveAutoScrollStep(in: state) == nil {
            stopAutoScroll(in: state)
        }
        return true
    }

    private func scrollableCandidates(
        in window: NSWindow,
        session: ActiveFlowDragSession,
        snapshot: FlowSnapshot
    ) -> [(scrollView: NSScrollView, viewportWindowRect: CGRect)] {
        var seen = Set<ObjectIdentifier>()
        var candidates: [(scrollView: NSScrollView, viewportWindowRect: CGRect)] = []
        let anchorViews = [session.anchor.start.view].compactMap { $0 }
        for view in anchorViews + snapshot.flatViews {
            guard let resolved = Self.resolveScrollableViewport(for: view),
                  seen.insert(ObjectIdentifier(resolved.scrollView)).inserted
            else {
                continue
            }
            candidates.append(resolved)
        }
        if let anchorScrollView = session.anchor.start.docSnapshot?.scrollView,
           anchorScrollView.window === window,
           !anchorScrollView.isHiddenOrHasHiddenAncestor,
           seen.insert(ObjectIdentifier(anchorScrollView)).inserted
        {
            let clipView = anchorScrollView.contentView
            let viewport = clipView.convert(clipView.bounds, to: nil).standardized
            if !viewport.isNull, !viewport.isEmpty {
                candidates.append((anchorScrollView, viewport))
            }
        }
        return candidates
    }

    private func syncScrollEdgeGates(
        in session: inout ActiveFlowDragSession,
        window: NSWindow,
        snapshot: FlowSnapshot
    ) {
        let edgeZone = SubtitleTableTextDragAutoScrollGeometry.edgeZone
        for candidate in scrollableCandidates(in: window, session: session, snapshot: snapshot) {
            let scrollID = ObjectIdentifier(candidate.scrollView)
            let viewport = candidate.viewportWindowRect
            var gate = session.scrollEdgeGates[scrollID] ?? ScrollEdgeGate(
                blocksUpward: session.startWindowPoint.y >= viewport.maxY - edgeZone,
                blocksDownward: session.startWindowPoint.y <= viewport.minY + edgeZone
            )
            if gate.blocksUpward && session.latestWindowPoint.y < viewport.maxY - edgeZone {
                gate.blocksUpward = false
            }
            if gate.blocksDownward && session.latestWindowPoint.y > viewport.minY + edgeZone {
                gate.blocksDownward = false
            }
            session.scrollEdgeGates[scrollID] = gate
        }
    }

    private func resolveAutoScrollStep(in state: WindowState) -> (scrollView: NSScrollView, nextClipOrigin: CGPoint)? {
        guard var session = state.activeDragSession,
              let window = session.window,
              let snapshot = buildFlowSnapshot(in: window, preferredScope: session.scope, allowEmptyMounted: true)
        else {
            return nil
        }

        syncScrollEdgeGates(in: &session, window: window, snapshot: snapshot)
        state.activeDragSession = session

        for candidate in scrollableCandidates(in: window, session: session, snapshot: snapshot) {
            guard let documentView = candidate.scrollView.documentView else {
                continue
            }
            let visibleRect = candidate.scrollView.documentVisibleRect
            let contentSize = documentView.frame.size
            guard contentSize.height > visibleRect.height + 0.5
                || contentSize.width > visibleRect.width + 0.5
            else {
                continue
            }
            let currentTopDown = CGPoint(
                x: visibleRect.minX - documentView.frame.minX,
                y: documentView.isFlipped
                    ? (visibleRect.minY - documentView.frame.minY)
                    : (documentView.frame.maxY - visibleRect.maxY)
            )
            var nextTopDown = SubtitleTableTextDragAutoScrollGeometry.nextOrigin(
                pointer: session.latestWindowPoint,
                viewport: candidate.viewportWindowRect,
                currentOrigin: currentTopDown,
                contentSize: contentSize,
                viewportSize: visibleRect.size,
                allowsVerticalScrolling: true
            )
            if let gate = session.scrollEdgeGates[ObjectIdentifier(candidate.scrollView)] {
                if gate.blocksUpward && nextTopDown.y < currentTopDown.y {
                    nextTopDown.y = currentTopDown.y
                }
                if gate.blocksDownward && nextTopDown.y > currentTopDown.y {
                    nextTopDown.y = currentTopDown.y
                }
            }
            let delta = hypot(nextTopDown.x - currentTopDown.x, nextTopDown.y - currentTopDown.y)
            guard delta > 0.01 else {
                continue
            }
            let nextClipOrigin = CGPoint(
                x: documentView.frame.minX + nextTopDown.x,
                y: documentView.isFlipped
                    ? (documentView.frame.minY + nextTopDown.y)
                    : (documentView.frame.maxY - visibleRect.height - nextTopDown.y)
            )
            return (candidate.scrollView, nextClipOrigin)
        }
        return nil
    }

    private static func resolveScrollableViewport(
        for view: NSView
    ) -> (scrollView: NSScrollView, viewportWindowRect: CGRect)? {
        if let scrollView = view.enclosingScrollView {
            let clipView = scrollView.contentView
            let viewport = clipView.convert(clipView.bounds, to: nil).standardized
            guard !viewport.isNull, !viewport.isEmpty else { return nil }
            return (scrollView, viewport)
        }
        var current = view.superview
        while let ancestor = current {
            if let clipViewport = ancestor as? any WorkbenchSelectableTextClipViewport,
               let scrollView = clipViewport.textSelectionAssociatedScrollView
            {
                let viewport = clipViewport.convert(clipViewport.bounds, to: nil).standardized
                guard !viewport.isNull, !viewport.isEmpty else { return nil }
                return (scrollView, viewport)
            }
            current = ancestor.superview
        }
        return nil
    }

    private static func enclosingClipViewportChild(
        for view: NSView
    ) -> (viewport: any WorkbenchSelectableTextClipViewport, child: NSView)? {
        var current = view.superview
        while let ancestor = current {
            if let clipViewport = ancestor.superview as? any WorkbenchSelectableTextClipViewport {
                return (clipViewport, ancestor)
            }
            current = ancestor.superview
        }
        return nil
    }

    // MARK: - Continuous Flow Snapshot, Projection & Selection Application

    private func buildFlowSnapshot(
        in window: NSWindow,
        preferredScope: StaticTextFlowScope?,
        container targetContainer: ContentContainer? = nil,
        forCopy: Bool = false,
        allowEmptyMounted: Bool = false
    ) -> FlowSnapshot? {
        guard let contentView = window.contentView else {
            return nil
        }

        let interactiveViews = Self.collectFlowViews(in: contentView, forCopy: forCopy).filter { selectable in
            selectable.prepareLayoutForFlow()
            return selectable.textLengthUTF16 > 0 && !selectable.lineUsedRects().isEmpty
        }

        let refHeight = max(1, window.frame.height)
        func emptySnapshot(for scope: StaticTextFlowScope) -> FlowSnapshot? {
            allowEmptyMounted
                ? FlowSnapshot(window: window, scope: scope, refHeight: refHeight, nodes: [], flatViews: [], visibleRows: [])
                : nil
        }

        let candidateViews: [WorkbenchSelectableTextNSView]
        if let targetContainer {
            candidateViews = interactiveViews.filter { view in
                guard let viewScope = view.flowScope else { return false }
                return scope(viewScope, belongsTo: targetContainer, in: window)
            }
        } else {
            candidateViews = interactiveViews
        }

        let resolvedScope: StaticTextFlowScope
        if let preferredScope,
           allowEmptyMounted || candidateViews.contains(where: { $0.flowScope == preferredScope })
        {
            resolvedScope = preferredScope
        } else {
            guard let topScope = candidateViews
                .compactMap(\.flowScope)
                .max(by: { $0.priorityRank < $1.priorityRank })
            else {
                return nil
            }
            resolvedScope = topScope
        }

        let scopedViews = candidateViews.filter { $0.flowScope == resolvedScope }
        guard !scopedViews.isEmpty else {
            return emptySnapshot(for: resolvedScope)
        }

        let state = existingState(for: window)
        let activeSession = state?.activeDragSession
        var rawNodes: [FlowNode] = []
        rawNodes.reserveCapacity(scopedViews.count)

        for view in scopedViews {
            let localLineRects = view.lineUsedRects()
            guard let firstLocalLine = localLineRects.first else { continue }

            let visualBounds = Self.toVisualRect(view.convert(view.bounds, to: nil).standardized, refHeight: refHeight)
            let visualLines = localLineRects.map {
                Self.toVisualRect(view.convert($0, to: nil).standardized, refHeight: refHeight)
            }
            let clipVisualRect = view.visibleWindowClipRect().map { Self.toVisualRect($0, refHeight: refHeight) }
            let visibleVisualLines: [CGRect] = clipVisualRect.map { clip in
                visualLines.compactMap { line in
                    let clipped = line.intersection(clip)
                    return (!clipped.isNull && clipped.width > 0.5 && clipped.height > 0.5) ? clipped : nil
                }
            } ?? []
            let isVisible = !visibleVisualLines.isEmpty
            let metrics: FlowNodeMetrics
            if let scrollView = view.enclosingScrollView,
               let docView = scrollView.documentView
            {
                view.refreshScrollDocumentMetadata()
                let scrollWindowRect = scrollView.contentView.convert(scrollView.contentView.bounds, to: nil).standardized
                let docLine = WorkbenchSelectableTextNSView.topDownRect(view.convert(firstLocalLine, to: docView), in: docView)
                let docBounds = WorkbenchSelectableTextNSView.topDownRect(view.convert(view.bounds, to: docView), in: docView)
                metrics = FlowNodeMetrics(
                    containerID: ObjectIdentifier(scrollView),
                    sortKey: FlowSortKey(
                        containerTopY: refHeight - scrollWindowRect.maxY,
                        containerSubRank: 1,
                        innerMinY: docLine.minY,
                        innerMinX: docBounds.minX
                    ),
                    innerMaxY: docLine.maxY,
                    innerMaxX: docBounds.maxX,
                    isVisible: isVisible
                )
            } else {
                let isRetained = view.hasSelection
                    || activeSession?.anchor.start.view === view
                    || activeSession?.anchor.end.view === view
                guard isVisible || isRetained else { continue }
                if let (clipViewport, viewportChild) = Self.enclosingClipViewportChild(for: view) {
                    let viewportWindowRect = clipViewport.convert(clipViewport.bounds, to: nil).standardized
                    let childTop = clipViewport.isFlipped
                        ? viewportChild.frame.minY
                        : (clipViewport.bounds.maxY - viewportChild.frame.maxY)
                    let childLine = WorkbenchSelectableTextNSView.topDownRect(view.convert(firstLocalLine, to: viewportChild), in: viewportChild)
                    let childBounds = WorkbenchSelectableTextNSView.topDownRect(view.convert(view.bounds, to: viewportChild), in: viewportChild)
                    metrics = FlowNodeMetrics(
                        containerID: ObjectIdentifier(viewportChild),
                        sortKey: FlowSortKey(
                            containerTopY: refHeight - viewportWindowRect.maxY,
                            containerSubRank: 2,
                            innerMinY: childTop + childLine.minY,
                            innerMinX: viewportChild.frame.minX + childBounds.minX
                        ),
                        innerMaxY: childTop + childLine.maxY,
                        innerMaxX: viewportChild.frame.minX + childBounds.maxX,
                        isVisible: isVisible
                    )
                } else {
                    let firstVisualLine = visualLines[0]
                    metrics = FlowNodeMetrics(
                        containerID: nil,
                        sortKey: FlowSortKey(
                            containerTopY: firstVisualLine.minY,
                            containerSubRank: 0,
                            innerMinY: firstVisualLine.minY,
                            innerMinX: visualBounds.minX
                        ),
                        innerMaxY: firstVisualLine.maxY,
                        innerMaxX: visualBounds.maxX,
                        isVisible: isVisible
                    )
                }
            }
            rawNodes.append(FlowNode(
                view: view,
                metrics: metrics,
                visualBounds: visualBounds,
                visibleVisualLineRects: visibleVisualLines
            ))
        }

        guard !rawNodes.isEmpty else {
            return emptySnapshot(for: resolvedScope)
        }

        let rowGroups = Self.groupedFlowRowItems(from: rawNodes, metrics: \.metrics)
        let sortedNodes = rowGroups.flatMap { $0 }
        let visibleRows = rowGroups.compactMap { group -> (nodes: [FlowNode], minY: CGFloat, maxY: CGFloat)? in
            let visibleNodes = group.filter(\.metrics.isVisible)
            guard !visibleNodes.isEmpty else { return nil }
            return (visibleNodes, visibleNodes.map(\.visibleMinY).min() ?? 0, visibleNodes.map(\.visibleMaxY).max() ?? 0)
        }

        return FlowSnapshot(
            window: window,
            scope: resolvedScope,
            refHeight: refHeight,
            nodes: sortedNodes,
            flatViews: sortedNodes.map(\.view),
            visibleRows: visibleRows
        )
    }

    private func project(
        windowPoint: CGPoint,
        in snapshot: FlowSnapshot
    ) -> FlowCursor? {
        let rows = snapshot.visibleRows
        guard let firstRow = rows.first,
              let firstNode = firstRow.nodes.first,
              let lastRow = rows.last,
              let lastNode = lastRow.nodes.last
        else {
            return nil
        }

        let p = CGPoint(x: windowPoint.x, y: snapshot.refHeight - windowPoint.y)
        func hitCursor(for view: WorkbenchSelectableTextNSView) -> FlowCursor {
            FlowCursor(view: view, utf16Offset: view.utf16Offset(at: view.convert(windowPoint, from: nil)))
        }

        if p.y < firstRow.minY {
            return FlowCursor(view: firstNode.view, utf16Offset: Self.firstVisibleLineStartOffset(for: firstNode, refHeight: snapshot.refHeight))
        }
        if p.y > lastRow.maxY {
            return FlowCursor(view: lastNode.view, utf16Offset: lastNode.view.textLengthUTF16)
        }

        for row in rows {
            if p.y < row.minY {
                let target = row.nodes[0]
                return FlowCursor(view: target.view, utf16Offset: Self.firstVisibleLineStartOffset(for: target, refHeight: snapshot.refHeight))
            }
            if p.y <= row.maxY {
                if row.nodes.count == 1 {
                    return hitCursor(for: row.nodes[0].view)
                }
                let coveringPeers = row.nodes.filter { $0.visibleMaxY >= p.y - 2 }
                let peers = coveringPeers.isEmpty ? row.nodes : coveringPeers
                if p.x < peers[0].visibleMinX {
                    return hitCursor(for: peers[0].view)
                }
                for index in peers.indices {
                    if p.x <= peers[index].visibleMaxX {
                        return hitCursor(for: peers[index].view)
                    }
                    if index + 1 < peers.count, p.x < peers[index + 1].visibleMinX {
                        let nextPeer = peers[index + 1]
                        return FlowCursor(view: nextPeer.view, utf16Offset: Self.firstVisibleLineStartOffset(for: nextPeer, refHeight: snapshot.refHeight))
                    }
                }
                return hitCursor(for: peers[peers.count - 1].view)
            }
        }

        return FlowCursor(view: lastNode.view, utf16Offset: lastNode.view.textLengthUTF16)
    }

    private static func firstVisibleLineStartOffset(for node: FlowNode, refHeight: CGFloat) -> Int {
        guard !node.visibleVisualLineRects.isEmpty else { return 0 }
        let sampleVisualY = min(
            node.visibleMinY + 0.25,
            (node.visibleMinY + node.visibleMaxY) * 0.5
        )
        let sampleWindowPoint = CGPoint(
            x: node.visibleMinX - 1,
            y: refHeight - sampleVisualY
        )
        return node.view.utf16Offset(at: node.view.convert(sampleWindowPoint, from: nil))
    }

    private func hasNonEmptyFlowSelection(
        from anchor: FlowCursor,
        to focus: FlowCursor,
        in snapshot: FlowSnapshot
    ) -> Bool {
        let ranges = resolvedNodeSelectionRanges(
            anchor: FlowAnchor(start: anchor, end: anchor),
            focus: focus,
            clickCount: 1,
            in: snapshot
        )
        return ranges.contains { ($0?.length ?? 0) > 0 }
    }

    private func applyFlowSelection(
        in state: WindowState,
        anchor: FlowAnchor,
        focus: FlowCursor,
        clickCount: Int,
        in snapshot: FlowSnapshot
    ) {
        let ranges = resolvedNodeSelectionRanges(
            anchor: anchor,
            focus: focus,
            clickCount: clickCount,
            in: snapshot
        )
        let activeSet = Set(snapshot.flatViews.map(ObjectIdentifier.init))
        for ref in state.selectedViewRefs {
            if let existing = ref.value, !activeSet.contains(ObjectIdentifier(existing)) {
                existing.setFlowSelectedRange(nil)
            }
        }

        var nextSelected: [WeakBox<WorkbenchSelectableTextNSView>] = []
        for (index, view) in snapshot.flatViews.enumerated() {
            let range = ranges[index]
            view.setFlowSelectedRange(range)
            if let range, range.length > 0 {
                nextSelected.append(WeakBox(view))
            }
        }
        state.selectedViewRefs = nextSelected
        reconcileOffscreenFragmentsDuringDrag(
            in: state,
            anchor: anchor,
            focus: focus,
            in: snapshot
        )
        state.activeScope = (nextSelected.isEmpty && state.offscreenFragments.isEmpty)
            ? state.activeDragSession?.scope
            : snapshot.scope
    }

    private static func sortKey(
        for doc: DocPositionSnapshot,
        refHeight: CGFloat
    ) -> FlowSortKey? {
        guard let scrollView = doc.scrollView, scrollView.window != nil else {
            return nil
        }
        let scrollWindowRect = scrollView.contentView
            .convert(scrollView.contentView.bounds, to: nil)
            .standardized
        return FlowSortKey(
            containerTopY: refHeight - scrollWindowRect.maxY,
            containerSubRank: 1,
            innerMinY: doc.docLineMinY,
            innerMinX: doc.docBoundsMinX
        )
    }

    private func reconcileOffscreenFragmentsDuringDrag(
        in state: WindowState,
        anchor: FlowAnchor,
        focus: FlowCursor,
        in snapshot: FlowSnapshot
    ) {
        pruneOffscreenFragments(in: state)
        guard !state.offscreenFragments.isEmpty else {
            return
        }
        let flatNodes = snapshot.nodes

        func resolveSortKey(for cursor: FlowCursor) -> FlowSortKey? {
            if let mounted = flatNodes.first(where: { $0.view === cursor.view }) {
                return mounted.sortKey
            }
            if let doc = cursor.docSnapshot {
                return Self.sortKey(for: doc, refHeight: snapshot.refHeight)
            }
            return nil
        }

        guard let anchorKey = resolveSortKey(for: anchor.start),
              let focusKey = resolveSortKey(for: focus)
        else {
            state.offscreenFragments.removeAll()
            return
        }
        let focusBeforeAnchor = focusKey < anchorKey
        let lowKey = focusBeforeAnchor ? focusKey : anchorKey
        let highKey = focusBeforeAnchor ? anchorKey : focusKey
        let isAnchorOffscreen = anchor.start.view == nil
            || !snapshot.flatViews.contains(where: { $0 === anchor.start.view })
        let anchorDoc = anchor.start.docSnapshot

        var updated: [OffscreenSelectedFragment] = []
        var sawOffscreenAnchor = false
        for var fragment in state.offscreenFragments {
            guard fragment.doc.scope == snapshot.scope,
                  let fKey = Self.sortKey(for: fragment.doc, refHeight: snapshot.refHeight)
            else {
                continue
            }
            let isAnchorFragment: Bool = {
                guard let anchorDoc else { return false }
                return fragment.doc.scrollView === anchorDoc.scrollView
                    && fragment.doc.text == anchorDoc.text
                    && fragment.doc.fullCopyText == anchorDoc.fullCopyText
                    && abs(fragment.doc.docLineMinY - anchorDoc.docLineMinY) <= 28.0
                    && abs(fragment.doc.docBoundsMinX - anchorDoc.docBoundsMinX) <= 8.0
            }()
            if isAnchorFragment {
                guard isAnchorOffscreen else { continue }
                sawOffscreenAnchor = true
                let len = (fragment.doc.text as NSString).length
                if focusBeforeAnchor {
                    let endOffset = min(max(0, anchor.end.utf16Offset), len)
                    if endOffset > 0 {
                        fragment.range = NSRange(location: 0, length: endOffset)
                        updated.append(fragment)
                    }
                } else {
                    let startOffset = min(max(0, anchor.start.utf16Offset), len)
                    if len - startOffset > 0 {
                        fragment.range = NSRange(location: startOffset, length: len - startOffset)
                        updated.append(fragment)
                    }
                }
            } else if fKey >= lowKey && fKey <= highKey {
                let isAlreadyMounted = flatNodes.contains { node in
                    node.view.enclosingScrollView === fragment.doc.scrollView
                        && abs(node.innerSortMinY - fragment.doc.docLineMinY) <= 4.0
                        && abs(node.innerSortMinX - fragment.doc.docBoundsMinX) <= 4.0
                        && node.view.text == fragment.doc.text
                }
                guard !isAlreadyMounted else { continue }
                let len = (fragment.doc.text as NSString).length
                if len > 0 {
                    fragment.range = NSRange(location: 0, length: len)
                    updated.append(fragment)
                }
            }
        }

        if isAnchorOffscreen && !sawOffscreenAnchor,
           let anchorDoc,
           Self.sortKey(for: anchorDoc, refHeight: snapshot.refHeight) != nil
        {
            let len = (anchorDoc.text as NSString).length
            let startOffset = min(max(0, anchor.start.utf16Offset), len)
            let endOffset = min(max(0, anchor.end.utf16Offset), len)
            let range: NSRange = focusBeforeAnchor
                ? NSRange(location: 0, length: endOffset)
                : NSRange(location: startOffset, length: max(0, len - startOffset))
            if range.length > 0 {
                updated.append(OffscreenSelectedFragment(doc: anchorDoc, range: range))
            }
        }
        state.offscreenFragments = updated
    }

    private func resolvedNodeSelectionRanges(
        anchor: FlowAnchor,
        focus: FlowCursor,
        clickCount: Int,
        in snapshot: FlowSnapshot
    ) -> [NSRange?] {
        let views = snapshot.flatViews
        guard !views.isEmpty else { return [] }
        let nodes = snapshot.nodes

        func slotPosition(of cursor: FlowCursor) -> (slot: Int, offset: Int)? {
            if let cursorView = cursor.view,
               let idx = views.firstIndex(where: { $0 === cursorView })
            {
                let clamped = min(max(0, cursor.utf16Offset), views[idx].textLengthUTF16)
                return (idx * 2 + 1, clamped)
            }
            guard let doc = cursor.docSnapshot,
                  let cursorKey = Self.sortKey(for: doc, refHeight: snapshot.refHeight)
            else {
                return nil
            }
            if let insertIdx = nodes.firstIndex(where: { $0.sortKey > cursorKey }) {
                return (insertIdx * 2, 0)
            }
            return (nodes.count * 2, 0)
        }

        guard let anchorStart = slotPosition(of: anchor.start),
              let anchorEnd = slotPosition(of: anchor.end),
              let rawFocusIdx = focus.view.flatMap({ view in views.firstIndex(where: { $0 === view }) })
        else {
            return Array(repeating: nil, count: views.count)
        }
        let clampedRawOffset = min(max(0, focus.utf16Offset), views[rawFocusIdx].textLengthUTF16)
        let rawFocusSlot = rawFocusIdx * 2 + 1

        let focusStart: (slot: Int, offset: Int)
        let focusEnd: (slot: Int, offset: Int)
        let focusView = views[rawFocusIdx]
        if clickCount >= 3 {
            focusStart = (rawFocusSlot, 0)
            focusEnd = (rawFocusSlot, focusView.textLengthUTF16)
        } else if clickCount == 2 {
            let word = focusView.wordRange(at: clampedRawOffset)
            focusStart = (rawFocusSlot, word.location)
            focusEnd = (rawFocusSlot, NSMaxRange(word))
        } else {
            focusStart = (rawFocusSlot, clampedRawOffset)
            focusEnd = (rawFocusSlot, clampedRawOffset)
        }

        let low = anchorStart < focusStart ? anchorStart : focusStart
        let high = anchorEnd < focusEnd ? focusEnd : anchorEnd

        return views.indices.map { idx in
            let slot = idx * 2 + 1
            let length = views[idx].textLengthUTF16
            guard length > 0, slot >= low.slot, slot <= high.slot else {
                return nil
            }
            if low.slot == high.slot {
                let span = high.offset - low.offset
                return span > 0 ? NSRange(location: low.offset, length: span) : nil
            }
            if slot == low.slot {
                let span = length - low.offset
                return span > 0 ? NSRange(location: low.offset, length: span) : nil
            }
            if slot == high.slot {
                return high.offset > 0 ? NSRange(location: 0, length: high.offset) : nil
            }
            return NSRange(location: 0, length: length)
        }
    }

    private func clearSelectedViews(in state: WindowState, except keptView: WorkbenchSelectableTextNSView?) {
        for ref in state.selectedViewRefs {
            guard let view = ref.value, view !== keptView else { continue }
            view.clearSelection(notifyCoordinator: false)
        }
    }

    private static func toVisualRect(_ windowRect: CGRect, refHeight: CGFloat) -> CGRect {
        CGRect(
            x: windowRect.minX,
            y: refHeight - windowRect.maxY,
            width: windowRect.width,
            height: windowRect.height
        )
    }

    // MARK: - Collection & Clipboard Serialization

    private static func collectFlowViews(
        in rootView: NSView,
        forCopy: Bool
    ) -> [WorkbenchSelectableTextNSView] {
        var views: [WorkbenchSelectableTextNSView] = []
        func visit(_ view: NSView) {
            guard view.window != nil, !view.isHidden, view.alphaValue > 0 else {
                return
            }
            if let selectable = view as? WorkbenchSelectableTextNSView {
                let eligible = forCopy ? selectable.canRetainSelection : selectable.canInteract
                if eligible {
                    views.append(selectable)
                }
                return
            }
            for subview in view.subviews {
                visit(subview)
            }
        }
        visit(rootView)
        return views
    }

    func canCopySelection(in window: NSWindow?) -> Bool {
        serializedSelectionText(for: window) != nil
    }

    @discardableResult
    func copySelection(
        in window: NSWindow?,
        to pasteboard: NSPasteboard = .general
    ) -> Bool {
        guard let text = serializedSelectionText(for: window) else {
            return false
        }
        pasteboard.clearContents()
        return pasteboard.setString(text, forType: .string)
    }

    private static func groupedFlowRowItems<Item>(
        from items: [Item],
        metrics: (Item) -> FlowNodeMetrics
    ) -> [[Item]] {
        let sorted = items.map { ($0, metrics($0)) }.sorted { $0.1.sortKey < $1.1.sortKey }
        var groups: [(
            containerID: ObjectIdentifier?,
            firstBandMinY: CGFloat,
            firstBandMaxY: CGFloat,
            minX: CGFloat,
            maxX: CGFloat,
            allVisible: Bool,
            items: [(Item, FlowNodeMetrics)]
        )] = []
        for (item, m) in sorted {
            if let lastIdx = groups.indices.last,
               groups[lastIdx].containerID == m.containerID,
               (m.allowsInvisiblePeerMerge || (m.isVisible && groups[lastIdx].allVisible))
            {
                let g = groups[lastIdx]
                let vOverlap = min(g.firstBandMaxY, m.innerMaxY) - max(g.firstBandMinY, m.sortKey.innerMinY)
                let minHeight = min(max(0, g.firstBandMaxY - g.firstBandMinY), max(0, m.innerMaxY - m.sortKey.innerMinY))
                let hOverlap = min(g.maxX, m.innerMaxX) - max(g.minX, m.sortKey.innerMinX)
                if minHeight > 0, vOverlap >= minHeight * 0.35, hOverlap < 4 {
                    groups[lastIdx].items.append((item, m))
                    groups[lastIdx].items.sort { $0.1.sortKey.innerMinX < $1.1.sortKey.innerMinX }
                    groups[lastIdx].firstBandMinY = min(g.firstBandMinY, m.sortKey.innerMinY)
                    groups[lastIdx].firstBandMaxY = max(g.firstBandMaxY, m.innerMaxY)
                    groups[lastIdx].minX = min(g.minX, m.sortKey.innerMinX)
                    groups[lastIdx].maxX = max(g.maxX, m.innerMaxX)
                    continue
                }
            }
            groups.append((m.containerID, m.sortKey.innerMinY, m.innerMaxY, m.sortKey.innerMinX, m.innerMaxX, m.isVisible, [(item, m)]))
        }
        return groups.map { $0.items.map(\.0) }
    }

    private func serializedSelectionText(for window: NSWindow?) -> String? {
        guard let window, let state = existingState(for: window) else { return nil }
        pruneOffscreenFragments(in: state)
        let matchingViews = liveSelectedViews(in: state).filter(\.canRetainSelection)
        guard !matchingViews.isEmpty || !state.offscreenFragments.isEmpty else {
            return nil
        }

        let preferredScope = state.activeScope
            ?? matchingViews.first?.flowScope
            ?? state.offscreenFragments.first?.doc.scope
        let refHeight = max(1, window.frame.height)
        var pieces: [(metrics: FlowNodeMetrics, text: String)] = []

        if let snapshot = buildFlowSnapshot(
            in: window,
            preferredScope: preferredScope,
            forCopy: true,
            allowEmptyMounted: true
        ) {
            for node in snapshot.nodes {
                guard node.view.canRetainSelection,
                      let text = node.view.selectedText,
                      !text.isEmpty
                else {
                    continue
                }
                pieces.append((node.metrics, text))
            }
        }

        for fragment in state.offscreenFragments {
            if let preferredScope, fragment.doc.scope != preferredScope {
                continue
            }
            guard let scrollView = fragment.doc.scrollView,
                  let sortKey = Self.sortKey(for: fragment.doc, refHeight: refHeight),
                  let text = fragment.selectedText,
                  !text.isEmpty
            else {
                continue
            }
            pieces.append((
                FlowNodeMetrics(
                    containerID: ObjectIdentifier(scrollView),
                    sortKey: sortKey,
                    innerMaxY: fragment.doc.docLineMaxY,
                    innerMaxX: fragment.doc.docBoundsMaxX,
                    isVisible: false
                ),
                text
            ))
        }

        if !pieces.isEmpty {
            let lines = Self.groupedFlowRowItems(from: pieces, metrics: \.metrics)
                .map { $0.map(\.text).joined(separator: "\t") }
            if !lines.isEmpty {
                return lines.joined(separator: "\n")
            }
        }

        let fallbackPieces = matchingViews.compactMap(\.selectedText).filter { !$0.isEmpty }
        guard !fallbackPieces.isEmpty else {
            return nil
        }
        return fallbackPieces.joined(separator: "\n")
    }

    @objc private func handleAppDidResignActive(_ notification: Notification) {
        pruneDeadWindowStates()
        for state in windowStates.values {
            resetActiveDrags(in: state, reapplyCursor: true, cancelExternalTarget: true)
        }
    }

    @objc private func handleWindowDidResignKey(_ notification: Notification) {
        guard let resignedWindow = notification.object as? NSWindow,
              let state = existingState(for: resignedWindow)
        else {
            return
        }
        resetActiveDrags(in: state, reapplyCursor: true, cancelExternalTarget: true)
    }

    @objc private func handleWindowWillClose(_ notification: Notification) {
        guard let closingWindow = notification.object as? NSWindow else {
            return
        }
        clearReadOnlySelections(in: closingWindow)
        windowStates.removeValue(forKey: ObjectIdentifier(closingWindow))
    }
}
