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
/// pure geometry content-container isolation, unified FlowSortKey interval selection (`[low, high]`),
/// edge auto-scrolling, clipboard serialization (`\t`/`\n`/fullCopyText), and same-window mutual exclusion.
@MainActor
final class WorkbenchStaticTextSelectionCoordinator: NSObject {
    static let shared = WorkbenchStaticTextSelectionCoordinator()
    private static let dragThreshold: CGFloat = 3.0
    private static let autoScrollInterval: TimeInterval = 1.0 / 30.0
    private static let lazyItemStride: Int = 1024

    private struct WeakBox<Object: AnyObject> {
        weak var value: Object?
        init(_ value: Object? = nil) {
            self.value = value
        }
    }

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

    private struct FlowPosition: Comparable {
        let key: FlowSortKey
        let offset: Int

        static func < (lhs: Self, rhs: Self) -> Bool {
            (lhs.key, lhs.offset) < (rhs.key, rhs.offset)
        }
    }

    private struct ScrollEdgeGate {
        var blocksUpward: Bool
        var blocksDownward: Bool
    }

    @MainActor
    private struct FlowCursor {
        enum Target {
            case mounted(WeakBox<WorkbenchSelectableTextNSView>, WeakBox<NSScrollView>?)
            case lazyItem(scrollView: WeakBox<NSScrollView>, itemID: AnyHashable, lineIndex: Int)
            case scrollBoundary(scrollView: WeakBox<NSScrollView>, isLeading: Bool)
            case tableCell(
                coordinator: WeakBox<SubtitleTableView.Coordinator>,
                row: SubtitleTableTextRow,
                columnIndex: Int
            )
        }

        let target: Target
        let utf16Offset: Int

        var mountedView: WorkbenchSelectableTextNSView? {
            if case .mounted(let box, _) = target { return box.value }
            return nil
        }

        var tableCoordinator: SubtitleTableView.Coordinator? {
            if case .tableCell(let box, _, _) = target { return box.value }
            return nil
        }

        var tablePosition: SubtitleTableTextPosition? {
            guard case .tableCell(_, let row, let columnIndex) = target else { return nil }
            return SubtitleTableTextPosition(row: row, columnIndex: columnIndex, utf16Offset: utf16Offset)
        }

        var scrollView: NSScrollView? {
            switch target {
            case .mounted(_, let svBox): return svBox?.value ?? mountedView?.enclosingScrollView
            case .lazyItem(let svBox, _, _), .scrollBoundary(let svBox, _): return svBox.value
            case .tableCell(let box, _, _): return box.value?.scrollView
            }
        }
    }

    private struct FlowAnchor {
        let start: FlowCursor
        let end: FlowCursor
    }

    private struct FlowSelection {
        let scope: StaticTextFlowScope
        var low: FlowCursor
        var high: FlowCursor
    }

    private struct FlowScrollViewport {
        let scrollView: NSScrollView
        let visualRect: CGRect
        let visualTopY: CGFloat
        let lazyItems: [WorkbenchLazyTextItem]?
    }

    @MainActor
    private struct FlowTableNode {
        let coordinator: SubtitleTableView.Coordinator
        let containerTopY: CGFloat
        let containerVisualRect: CGRect
        let containerWindowRect: CGRect
        let headerVisualRect: CGRect?
        let bodyVisualRect: CGRect?
        let bodyWindowRect: CGRect?
        let hasPageChrome: Bool
        let firstPosition: SubtitleTableTextPosition
        let lastPosition: SubtitleTableTextPosition

        var leadSortKey: FlowSortKey {
            FlowSortKey(containerTopY: containerTopY, containerSubRank: 2, innerMinY: -2, innerMinX: 0)
        }

        var trailSortKey: FlowSortKey {
            FlowSortKey(
                containerTopY: containerTopY,
                containerSubRank: 2,
                innerMinY: .greatestFiniteMagnitude,
                innerMinX: .greatestFiniteMagnitude
            )
        }

        var interactiveMinY: CGFloat {
            headerVisualRect?.minY ?? bodyVisualRect?.minY ?? containerVisualRect.minY
        }

        var interactiveMaxY: CGFloat {
            if coordinator.rowCount > 0, let bodyVisualRect {
                return bodyVisualRect.maxY
            }
            return headerVisualRect?.maxY ?? containerVisualRect.maxY
        }
    }

    private struct FlowNodeMetrics {
        let containerID: ObjectIdentifier?
        let sortKey: FlowSortKey
        let innerMaxY: CGFloat
        let innerMaxX: CGFloat
        let isVisible: Bool
        var allowsInvisiblePeerMerge: Bool { containerID != nil }
    }

    private struct FlowNode {
        let view: WorkbenchSelectableTextNSView
        let scrollView: NSScrollView?
        var metrics: FlowNodeMetrics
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

        var visibleMinX: CGFloat { visibleVisualLineRects.map(\.minX).min() ?? visualBounds.minX }
        var visibleMaxX: CGFloat { visibleVisualLineRects.map(\.maxX).max() ?? visualBounds.maxX }
        var visibleMinY: CGFloat { visibleVisualLineRects.map(\.minY).min() ?? visualBounds.minY }
        var visibleMaxY: CGFloat { visibleVisualLineRects.map(\.maxY).max() ?? visualBounds.maxY }
    }

    private struct FlowSnapshot {
        let window: NSWindow
        let scope: StaticTextFlowScope
        let refHeight: CGFloat
        let nodes: [FlowNode]
        let flatViews: [WorkbenchSelectableTextNSView]
        let visibleRows: [(nodes: [FlowNode], minY: CGFloat, maxY: CGFloat)]
        let scrollViewports: [FlowScrollViewport]
        let tables: [FlowTableNode]
    }

    private struct ArmedContainerDragSession {
        weak var window: CueSeekerWindow?
        let container: ContentContainer
        let startWindowPoint: CGPoint
        var explicitTableCoordinator: WeakBox<SubtitleTableView.Coordinator>? = nil
        var explicitTableAnchor: SubtitleTableTextPosition? = nil
        var defersConsumptionUntilActivated: Bool = false
        var onDragActivate: (@MainActor () -> Void)? = nil
        weak var originRowCardProbe: WorkbenchCardInteractionProbeView? = nil
    }

    private struct ActiveFlowDragSession {
        weak var window: NSWindow?
        let scope: StaticTextFlowScope
        let startWindowPoint: CGPoint
        var latestWindowPoint: CGPoint
        let clickCount: Int
        let anchor: FlowAnchor
        var scrollEdgeGates: [ObjectIdentifier: ScrollEdgeGate] = [:]
        var bodyEdgeGates: [ObjectIdentifier: ScrollEdgeGate] = [:]
    }

    private struct RegisteredTableEntry {
        weak var coordinator: SubtitleTableView.Coordinator?
        weak var hostView: NSView?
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
            case .popoverMenu(let kind):
                return kind != .colorPicker
            case .settingsContent, .workbenchPage, .playbackPage, .playbackOverlay,
                 .commandPanel, .dialog:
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
        case clickableSelectableText(WorkbenchSelectableTextNSView)
        case clickableRowCard(WorkbenchCardInteractionProbeView)
        case selectableStaticText(WorkbenchSelectableTextNSView)
        case dedicatedTableSurface
        case dedicatedReelSurface
        case nonInteractiveBlank
    }

    private final class WindowState {
        let windowID: ObjectIdentifier
        weak var window: NSWindow?
        var selection: FlowSelection?
        var highlightedViewRanges: [ObjectIdentifier: (ref: WeakBox<WorkbenchSelectableTextNSView>, range: NSRange)] = [:]
        var canonicalSortKeys: [ObjectIdentifier: FlowSortKey] = [:]
        var canonicalSortKeyRefHeight: CGFloat = 0
        var armedDragSession: ArmedContainerDragSession?
        var activeDragSession: ActiveFlowDragSession?
        var autoScrollTimer: Timer?

        init(window: NSWindow) {
            self.windowID = ObjectIdentifier(window)
            self.window = window
        }
    }

    private var windowStates: [ObjectIdentifier: WindowState] = [:]
    private var tableEntries: [RegisteredTableEntry] = []

    private func pruneDeadWindowStates() {
        windowStates = windowStates.filter { $0.value.window != nil }
        tableEntries.removeAll { $0.coordinator == nil || $0.hostView == nil }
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

    private func invalidateHighlightedViews(
        in state: WindowState,
        matching predicate: ((WorkbenchSelectableTextNSView) -> Bool)? = nil
    ) {
        if let predicate {
            state.highlightedViewRanges = state.highlightedViewRanges.filter { _, entry in
                guard let view = entry.ref.value else { return false }
                if predicate(view) {
                    view.needsDisplay = true
                    return false
                }
                return true
            }
        } else {
            state.highlightedViewRanges.values.forEach { $0.ref.value?.needsDisplay = true }
            state.highlightedViewRanges.removeAll()
        }
    }

    private static func isScrollViewEligible(
        _ scrollView: NSScrollView,
        in window: NSWindow,
        scope: StaticTextFlowScope,
        forCopy: Bool
    ) -> Bool {
        guard scope.windowNumber == window.windowNumber,
              scrollView.window === window,
              !scrollView.isHiddenOrHasHiddenAncestor
        else { return false }
        let layers = (window as? CueSeekerWindow)?.interfaceLayers
        if forCopy {
            if scope.layer == .workbenchPage, layers?.isOpen(.playbackPage) == true {
                return false
            }
            return true
        }
        if layers?.isCovered(scope.layer) == true {
            return false
        }
        if let mainWindow = window as? CueSeekerMainWindow {
            if mainWindow.isBehindDialog(scrollView) { return false }
            if mainWindow.isWorkbenchCovered(), scope.layer == .workbenchPage { return false }
        }
        return true
    }

    private func hasRetainableSelection(in state: WindowState) -> Bool {
        guard let window = state.window, state.selection != nil else { return false }
        return canCopySelection(in: window)
    }

    var isDraggingSelection: Bool {
        pruneDeadWindowStates()
        return windowStates.values.contains {
            $0.activeDragSession?.window?.contentView != nil
        }
    }

    var activeDragWindow: NSWindow? {
        pruneDeadWindowStates()
        for state in windowStates.values {
            if let dragWindow = state.activeDragSession?.window, dragWindow.contentView != nil {
                return dragWindow
            }
        }
        return nil
    }

    func isDraggingFlowSelection(in window: NSWindow?) -> Bool {
        guard let window, let state = existingState(for: window) else { return false }
        return state.activeDragSession?.window === window && window.contentView != nil
    }

    func hasArmedOrActiveFlowDrag(in window: NSWindow?) -> Bool {
        guard let window, let state = existingState(for: window) else { return false }
        return state.armedDragSession != nil || state.activeDragSession != nil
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

    func registerTableSelectionTarget(
        _ coordinator: SubtitleTableView.Coordinator,
        hostView: NSView
    ) {
        tableEntries.removeAll { $0.coordinator == nil || $0.hostView == nil || $0.coordinator === coordinator }
        tableEntries.append(RegisteredTableEntry(coordinator: coordinator, hostView: hostView))
    }

    func unregisterTableSelectionTarget(
        _ coordinator: SubtitleTableView.Coordinator
    ) {
        cancelActiveDragIfNeeded(for: coordinator)
        handleTableTextInvalidated(for: coordinator)
        tableEntries.removeAll { $0.coordinator == nil || $0.coordinator === coordinator }
    }

    func cancelActiveDragIfNeeded(for coordinator: SubtitleTableView.Coordinator) {
        for state in windowStates.values {
            let cancelsArmed = state.armedDragSession?.explicitTableCoordinator?.value === coordinator
            let cancelsActive = state.activeDragSession?.anchor.start.tableCoordinator === coordinator
                || state.activeDragSession?.anchor.end.tableCoordinator === coordinator
            guard cancelsArmed || cancelsActive else { continue }
            if cancelsArmed { state.armedDragSession = nil }
            if cancelsActive {
                stopAutoScroll(in: state)
                let dragWindow = state.activeDragSession?.window
                state.activeDragSession = nil
                dragWindow.map { AppPointerShape.reevaluate(in: $0) }
            }
        }
    }

    private func tablesInWindow(_ window: NSWindow) -> [SubtitleTableView.Coordinator] {
        tableEntries.removeAll { $0.coordinator == nil || $0.hostView == nil }
        return tableEntries.compactMap { entry in
            guard let coordinator = entry.coordinator, entry.hostView?.window === window else { return nil }
            return coordinator
        }
    }

    func clearReadOnlySelections(
        in window: NSWindow?,
        belowLayer upperLayer: InterfaceLayer? = nil,
        onOrAboveLayer lowerBoundLayer: InterfaceLayer? = nil,
        clearStatic: Bool = true,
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
        reapplyCursor: Bool
    ) {
        stopAutoScroll(in: state)
        let previousDragWindow = state.activeDragSession?.window
        state.armedDragSession = nil
        state.activeDragSession = nil
        if reapplyCursor, let previousDragWindow {
            AppPointerShape.reevaluate(in: previousDragWindow)
        }
    }

    func cancelDragSessions(in window: NSWindow, reapplyCursor: Bool = false) {
        guard let state = existingState(for: window) else { return }
        resetActiveDrags(in: state, reapplyCursor: reapplyCursor)
    }

    private func syncRenderedTables(
        in window: NSWindow?,
        matchingLayer predicate: ((InterfaceLayer) -> Bool)? = nil
    ) {
        guard let window else { return }
        for table in tablesInWindow(window) {
            if let predicate, !predicate(table.interfaceLayerContext.layer) {
                continue
            }
            table.applyFlowTextSelection(nil)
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
            state.selection = nil
            state.canonicalSortKeys.removeAll()
            invalidateHighlightedViews(in: state)
            syncRenderedTables(in: state.window)
            return
        }
        func matchesLayer(_ layer: InterfaceLayer) -> Bool {
            (upperLayer.map { layer < $0 } ?? true) && (lowerBoundLayer.map { layer >= $0 } ?? true)
        }
        if let session = state.activeDragSession, matchesLayer(session.scope.layer) {
            stopAutoScroll(in: state)
            state.activeDragSession = nil
        }
        if let armed = state.armedDragSession, let armedLayer = armed.container.interfaceLayer, matchesLayer(armedLayer) {
            state.armedDragSession = nil
        }
        if let selection = state.selection, matchesLayer(selection.scope.layer) {
            state.selection = nil
            state.canonicalSortKeys.removeAll()
            invalidateHighlightedViews(in: state)
            syncRenderedTables(in: state.window, matchingLayer: matchesLayer)
        } else {
            invalidateHighlightedViews(in: state) { matchesLayer($0.interfaceLayerContext.layer) }
            syncRenderedTables(in: state.window, matchingLayer: matchesLayer)
        }
    }

    private func trimOrClearSelection(
        in state: WindowState,
        selection: inout FlowSelection,
        invLow: Bool,
        invHigh: Bool,
        leadKey: FlowSortKey,
        trailKey: FlowSortKey,
        excludingView: WorkbenchSelectableTextNSView? = nil,
        excludingScrollView: NSScrollView? = nil,
        excludingPinnedToolbarIn: WorkbenchPageScrollbar? = nil
    ) {
        guard !invLow || !invHigh,
              let window = state.window,
              let root = window.contentView
        else {
            clearStaticFlowState(in: state, reapplyCursor: false)
            return
        }
        let refHeight = max(1, window.frame.height)
        let survivingViews: [(view: WorkbenchSelectableTextNSView, key: FlowSortKey)] = Self.collectFlowViews(in: root, forCopy: true).views.compactMap { v in
            guard v.flowScope == selection.scope,
                  v.textLengthUTF16 > 0,
                  v !== excludingView,
                  excludingScrollView == nil || v.enclosingScrollView !== excludingScrollView,
                  excludingPinnedToolbarIn == nil
                      || !(v.pageScrollbar === excludingPinnedToolbarIn && v.pageChromeRole == .pinnedToolbar)
            else { return nil }
            if state.canonicalSortKeys[ObjectIdentifier(v)] == nil { v.prepareLayoutForFlow() }
            return resolveSortKey(for: v, state: state, refHeight: refHeight).map { (v, $0) }
        }.sorted { $0.key < $1.key }

        if invHigh,
           let lowPos = flowPosition(for: selection.low, in: window, state: state, refHeight: refHeight),
           let lastOuter = survivingViews.last(where: { $0.key >= lowPos.key && $0.key < leadKey })
        {
            selection.high = cursor(for: lastOuter.view, utf16Offset: lastOuter.view.textLengthUTF16)
        } else if invLow,
                  let highPos = flowPosition(for: selection.high, in: window, state: state, refHeight: refHeight),
                  let firstOuter = survivingViews.first(where: { $0.key <= highPos.key && $0.key > trailKey })
        {
            selection.low = cursor(for: firstOuter.view, utf16Offset: 0)
        } else {
            clearStaticFlowState(in: state, reapplyCursor: false)
            return
        }

        state.selection = selection
        invalidateHighlightedViews(in: state)
        if !hasRetainableSelection(in: state) {
            clearStaticFlowState(in: state, reapplyCursor: false)
        }
    }

    func handleTableTextInvalidated(for tableCoordinator: SubtitleTableView.Coordinator) {
        tableCoordinator.applyFlowTextSelection(nil)
        for state in windowStates.values {
            cancelActiveDragIfNeeded(for: tableCoordinator)
            guard let window = state.window, var selection = state.selection else { continue }
            let lowIsTable = selection.low.tableCoordinator === tableCoordinator
            let highIsTable = selection.high.tableCoordinator === tableCoordinator
            guard lowIsTable || highIsTable else { continue }

            guard !(lowIsTable && highIsTable),
                  let container = tableCoordinator.container
            else {
                clearStaticFlowState(in: state, reapplyCursor: false)
                continue
            }
            let refHeight = max(1, window.frame.height)
            let tableTopY = Self.tableContainerTopY(for: container, refHeight: refHeight)
            let tableLead = Self.tableSortKey(containerTopY: tableTopY, row: .header, columnIndex: 0)
            let tableTrail = FlowSortKey(
                containerTopY: tableTopY,
                containerSubRank: 2,
                innerMinY: .greatestFiniteMagnitude,
                innerMinX: .greatestFiniteMagnitude
            )
            let excludedScrollbar = tableCoordinator.isSelectionMode ? tableCoordinator.pageScrollbar : nil
            trimOrClearSelection(
                in: state,
                selection: &selection,
                invLow: lowIsTable,
                invHigh: highIsTable,
                leadKey: tableLead,
                trailKey: tableTrail,
                excludingPinnedToolbarIn: excludedScrollbar
            )
        }
    }

    func handleViewUnmounted(_ view: WorkbenchSelectableTextNSView) {
        let viewID = ObjectIdentifier(view)
        for state in windowStates.values {
            let hadHighlight = state.highlightedViewRanges.removeValue(forKey: viewID) != nil
            let dragRefs = state.activeDragSession?.anchor.start.mountedView === view
                || state.activeDragSession?.anchor.end.mountedView === view
            let isLow = state.selection?.low.mountedView === view
            let isHigh = state.selection?.high.mountedView === view
            guard hadHighlight || dragRefs || isLow || isHigh else { continue }
            if dragRefs {
                stopAutoScroll(in: state)
                let dragWindow = state.activeDragSession?.window
                state.activeDragSession = nil
                dragWindow.map { AppPointerShape.reevaluate(in: $0) }
            }
            guard isLow || isHigh else { continue }
            guard var selection = state.selection,
                  let unmountedKey = state.canonicalSortKeys[viewID]
            else {
                clearStaticFlowState(in: state, reapplyCursor: false)
                continue
            }
            trimOrClearSelection(
                in: state,
                selection: &selection,
                invLow: isLow,
                invHigh: isHigh,
                leadKey: unmountedKey,
                trailKey: unmountedKey,
                excludingView: view
            )
        }
    }

    func handleViewTextChanged(_ view: WorkbenchSelectableTextNSView) {
        guard let window = view.window, let state = existingState(for: window) else { return }
        let refsDrag = state.activeDragSession?.anchor.start.mountedView === view
            || state.activeDragSession?.anchor.end.mountedView === view
        let refsSel = state.selection?.low.mountedView === view || state.selection?.high.mountedView === view
        if refsDrag || refsSel {
            clearStaticFlowState(in: state, reapplyCursor: false)
        } else if state.highlightedViewRanges[ObjectIdentifier(view)] != nil {
            view.needsDisplay = true
        }
    }

    func handleScrollViewDetached(_ scrollView: NSScrollView) {
        invalidateSelection(for: scrollView) { $0.scrollView === scrollView }
    }

    func handleLazyItemsChanged(
        in scrollView: NSScrollView,
        oldItems: [WorkbenchLazyTextItem]?,
        newItems: [WorkbenchLazyTextItem]?
    ) {
        guard oldItems != newItems else { return }
        let bridge = WorkbenchScrollViewBridge.bridge(for: scrollView)
        invalidateSelection(for: scrollView) { cursor in
            switch cursor.target {
            case .lazyItem(let svBox, let itemID, let lineIndex):
                guard svBox.value === scrollView else { return false }
                guard let idx = bridge?.lazyItemIndex(for: itemID),
                      let newItems, idx < newItems.count,
                      (0 ..< newItems[idx].lines.count).contains(lineIndex)
                else { return true }
                guard let oldLines = oldItems?.first(where: { $0.id == itemID })?.lines,
                      (0 ..< oldLines.count).contains(lineIndex)
                else { return false }
                return oldLines[lineIndex] != newItems[idx].lines[lineIndex]
            case .scrollBoundary(let svBox, _):
                return svBox.value === scrollView && (newItems?.isEmpty ?? true)
            case .mounted:
                return cursor.scrollView === scrollView && (newItems?.isEmpty ?? true)
            case .tableCell:
                return false
            }
        }
    }

    private func invalidateSelection(for scrollView: NSScrollView, isInvalidCursor: (FlowCursor) -> Bool) {
        for state in windowStates.values {
            if let drag = state.activeDragSession, isInvalidCursor(drag.anchor.start) || isInvalidCursor(drag.anchor.end) {
                stopAutoScroll(in: state)
                state.activeDragSession = nil
                drag.window.map { AppPointerShape.reevaluate(in: $0) }
            }
            guard let window = state.window, var selection = state.selection else { continue }
            let invLow = isInvalidCursor(selection.low)
            let invHigh = isInvalidCursor(selection.high)
            guard invLow || invHigh else { continue }

            guard !((invLow && invHigh) || (selection.low.scrollView === scrollView && selection.high.scrollView === scrollView)) else {
                clearStaticFlowState(in: state, reapplyCursor: false)
                continue
            }

            let refHeight = max(1, window.frame.height)
            let svLead = Self.scrollBoundarySortKey(scrollView: scrollView, isLeading: true, refHeight: refHeight)
            let svTrail = Self.scrollBoundarySortKey(scrollView: scrollView, isLeading: false, refHeight: refHeight)
            trimOrClearSelection(
                in: state,
                selection: &selection,
                invLow: invLow,
                invHigh: invHigh,
                leadKey: svLead,
                trailKey: svTrail,
                excludingScrollView: scrollView
            )
        }
    }

    func selectedRange(for view: WorkbenchSelectableTextNSView) -> NSRange? {
        guard let window = view.window,
              let state = windowStates[ObjectIdentifier(window)],
              let selection = state.selection,
              view.flowScope == selection.scope,
              (state.activeDragSession != nil ? view.canInteract : view.canRetainSelection),
              view.textLengthUTF16 > 0
        else { return nil }

        let refHeight = max(1, window.frame.height)
        guard let lowPos = flowPosition(for: selection.low, in: window, state: state, refHeight: refHeight),
              let highPos = flowPosition(for: selection.high, in: window, state: state, refHeight: refHeight),
              let viewKey = resolveSortKey(for: view, state: state, refHeight: refHeight)
        else { return nil }

        let range = Self.intersectSelectionRange(textLengthUTF16: view.textLengthUTF16, key: viewKey, low: lowPos, high: highPos)
        let viewID = ObjectIdentifier(view)
        if let range {
            state.highlightedViewRanges[viewID] = (WeakBox(view), range)
        } else {
            state.highlightedViewRanges.removeValue(forKey: viewID)
        }
        return range
    }

    // MARK: - Multi-Click Node Mouse Tracking

    private func activateMultiClickDragSession(
        in window: NSWindow,
        scope: StaticTextFlowScope,
        startWindowPoint: CGPoint,
        clickCount: Int,
        startCursor: FlowCursor,
        endCursor: FlowCursor
    ) {
        let state = state(for: window)
        state.selection = FlowSelection(scope: scope, low: startCursor, high: endCursor)
        var dragSession = ActiveFlowDragSession(
            window: window,
            scope: scope,
            startWindowPoint: startWindowPoint,
            latestWindowPoint: startWindowPoint,
            clickCount: clickCount,
            anchor: FlowAnchor(start: startCursor, end: endCursor)
        )
        if let snapshot = buildFlowSnapshot(in: window, preferredScope: scope, allowEmptyMounted: true) {
            syncScrollEdgeGates(in: &dragSession, window: window, snapshot: snapshot)
        }
        state.activeDragSession = dragSession
        PointerHoverSession.markTextSelectionActivated(
            in: window,
            allowsLiveHover: true,
            atWindowPoint: startWindowPoint
        )
        AppPointerShape.pointerMoved(in: window, at: startWindowPoint)
    }

    func prepareMultiClickDrag(
        in view: WorkbenchSelectableTextNSView,
        startWindowPoint: CGPoint,
        clickCount: Int,
        initialAnchorRange: NSRange?
    ) {
        guard clickCount >= 2, let window = view.window else { return }
        let state = state(for: window)
        resetActiveDrags(in: state, reapplyCursor: true)
        clearReadOnlySelections(in: window)

        guard let initialAnchorRange, initialAnchorRange.length > 0, let scope = view.flowScope else { return }
        state.highlightedViewRanges[ObjectIdentifier(view)] = (WeakBox(view), initialAnchorRange)
        view.needsDisplay = true
        activateMultiClickDragSession(
            in: window,
            scope: scope,
            startWindowPoint: startWindowPoint,
            clickCount: clickCount,
            startCursor: cursor(for: view, utf16Offset: initialAnchorRange.location),
            endCursor: cursor(for: view, utf16Offset: NSMaxRange(initialAnchorRange))
        )
    }

    func armTableDrag(
        coordinator: SubtitleTableView.Coordinator,
        startWindowPoint: CGPoint,
        anchor: SubtitleTableTextPosition,
        clearsExistingSelectionImmediately: Bool = true,
        defersConsumptionUntilActivated: Bool = false,
        onDragActivate: (@MainActor () -> Void)? = nil
    ) {
        guard let window = coordinator.container?.window ?? coordinator.headerView?.window else { return }
        let state = state(for: window)
        resetActiveDrags(in: state, reapplyCursor: false)
        if clearsExistingSelectionImmediately {
            clearReadOnlySelections(in: window)
        }
        state.armedDragSession = ArmedContainerDragSession(
            window: window as? CueSeekerWindow,
            container: container(for: coordinator.interfaceLayerContext.layer, in: window),
            startWindowPoint: startWindowPoint,
            explicitTableCoordinator: WeakBox(coordinator),
            explicitTableAnchor: anchor,
            defersConsumptionUntilActivated: defersConsumptionUntilActivated,
            onDragActivate: onDragActivate
        )
    }

    func beginTableMultiClickDrag(
        coordinator: SubtitleTableView.Coordinator,
        startWindowPoint: CGPoint,
        clickCount: Int,
        range: (start: SubtitleTableTextPosition, end: SubtitleTableTextPosition)
    ) {
        guard clickCount >= 2,
              let window = coordinator.container?.window ?? coordinator.headerView?.window,
              let scope = coordinator.flowScope
        else { return }
        let state = state(for: window)
        resetActiveDrags(in: state, reapplyCursor: false)
        clearReadOnlySelections(in: window)

        coordinator.applyFlowTextSelection((range.start, range.end))
        activateMultiClickDragSession(
            in: window,
            scope: scope,
            startWindowPoint: startWindowPoint,
            clickCount: clickCount,
            startCursor: cursor(for: coordinator, position: range.start),
            endCursor: cursor(for: coordinator, position: range.end)
        )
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
        guard contentFrame.contains(windowPoint) else {
            return .nonContentChrome
        }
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
            if let size = layers.topDialogSize, size.width > 0, size.height > 0, centeredRect(size).contains(windowPoint) {
                return .dialog(activeDialogLayer)
            }
            return topOffset < WorkbenchControlMetrics.redesignAppTopbarHeight ? .nonContentChrome : .modalBackdrop
        }

        guard let mainWindow = window as? CueSeekerMainWindow else {
            if topOffset < WorkbenchControlMetrics.redesignAppTopbarHeight {
                return .nonContentChrome
            }
            return leadingOffset < WorkbenchControlMetrics.redesignSettingsSidebarWidth ? .settingsSidebar : .settingsContent
        }

        if let layers = mainWindow.interfaceLayers {
            if layers.isOpen(.commandPanel) {
                let panelSize = WorkbenchControlMetrics.commandPanelSize(in: contentFrame.size)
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
                    if isInsideHotspot {
                        return selectable.isSelectable
                            ? .clickableSelectableText(selectable)
                            : .interactiveControl
                    }
                    return .nonInteractiveBlank
                }
                if let cardProbe = WorkbenchCardInteractionProbeView.activeClickableCard(
                    atWindowPoint: windowPoint,
                    in: window
                ) {
                    return .clickableRowCard(cardProbe)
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
                let isCheckboxHit = headerView.interactiveCheckboxHitRectInHeader?.contains(headerPoint) == true
                if headerView.coordinator?.isSelectionMode != true, !isCheckboxHit {
                    return .dedicatedTableSurface
                }
                return .interactiveControl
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
        if let cardProbe = WorkbenchCardInteractionProbeView.activeClickableCard(
            atWindowPoint: windowPoint,
            in: window
        ) {
            return .clickableRowCard(cardProbe)
        }
        return .nonInteractiveBlank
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

        let onDragActivate: (@MainActor () -> Void)?
        let originRowCardProbe: WorkbenchCardInteractionProbeView?
        switch hitKind {
        case .scrollbar, .interactiveControl, .dedicatedReelSurface, .dedicatedTableSurface:
            return
        case .selectableStaticText where event.clickCount >= 2:
            return
        case .editableTextInput:
            guard clickedContainer.allowsExternalTextDrag else { return }
            clearReadOnlySelections(in: window)
            return
        case .clickableSelectableText(let selectable):
            guard clickedContainer.allowsExternalTextDrag else { return }
            onDragActivate = { [weak selectable] in selectable?.cancelPendingTap() }
            originRowCardProbe = nil
        case .clickableRowCard(let probe):
            guard clickedContainer.allowsExternalTextDrag else { return }
            onDragActivate = nil
            originRowCardProbe = probe
        case .selectableStaticText, .nonInteractiveBlank:
            guard clickedContainer.allowsExternalTextDrag else { return }
            clearReadOnlySelections(in: window)
            onDragActivate = nil
            originRowCardProbe = nil
        }

        guard contentFrame.width > 0,
              contentFrame.height > 0,
              contentFrame.contains(windowPoint)
        else {
            return
        }

        if let mainWindow = window as? CueSeekerMainWindow,
           mainWindow.isFocusLocked(),
           !Self.collectFlowViews(in: contentView, forCopy: false).views.contains(where: \.allowsMenuModalInteraction)
        {
            return
        }

        state.armedDragSession = ArmedContainerDragSession(
            window: window,
            container: clickedContainer,
            startWindowPoint: windowPoint,
            onDragActivate: onDragActivate,
            originRowCardProbe: originRowCardProbe
        )
    }

    func handleWindowLeftMouseDragged(
        window: CueSeekerWindow,
        event: NSEvent
    ) -> WindowMouseEventDisposition {
        let currentWindowPoint = event.locationInWindow
        let state = state(for: window)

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
              window.contentView != nil
        else {
            state.armedDragSession = nil
            return .passthrough
        }

        let consumesWhileArmed = armed.explicitTableAnchor != nil && !armed.defersConsumptionUntilActivated

        guard hypot(
            currentWindowPoint.x - armed.startWindowPoint.x,
            currentWindowPoint.y - armed.startWindowPoint.y
        ) >= Self.dragThreshold else {
            return consumesWhileArmed ? .consume : .passthrough
        }

        guard let snapshot = buildFlowSnapshot(in: window, preferredScope: nil, container: armed.container) else {
            return .passthrough
        }
        guard let focusPos = project(windowPoint: currentWindowPoint, in: snapshot) else {
            return consumesWhileArmed ? .consume : .passthrough
        }
        let anchorCursor: FlowCursor? = {
            if let explicitCoord = armed.explicitTableCoordinator?.value,
               let explicitAnchor = armed.explicitTableAnchor,
               explicitCoord.isEligibleForFlowSelection(forCopy: false)
            {
                let focusTablePos =
                    focusPos.tableCoordinator === explicitCoord ? focusPos.tablePosition : nil
                let resolvedAnchor = explicitCoord.resolvedArmedDragAnchor(
                    explicitAnchor,
                    startWindowPoint: armed.startWindowPoint,
                    focusWindowPoint: currentWindowPoint,
                    focusPosition: focusTablePos
                )
                return cursor(for: explicitCoord, position: resolvedAnchor)
            }
            return project(windowPoint: armed.startWindowPoint, in: snapshot)
        }()
        guard let anchorPos = anchorCursor,
              hasNonEmptyFlowSelection(from: anchorPos, to: focusPos, in: snapshot)
        else {
            return consumesWhileArmed ? .consume : .passthrough
        }

        state.armedDragSession = nil
        let anchor = FlowAnchor(start: anchorPos, end: anchorPos)
        clearReadOnlySelections(in: window)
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
        armed.onDragActivate?()
        PointerHoverSession.markTextSelectionActivated(
            in: window,
            allowsLiveHover: true,
            atWindowPoint: currentWindowPoint
        )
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

    func handleWindowLeftMouseUp(
        window: CueSeekerWindow,
        event: NSEvent
    ) -> WindowMouseEventDisposition {
        guard let state = existingState(for: window) else {
            return .passthrough
        }
        let armed = state.armedDragSession
        state.armedDragSession = nil

        guard let dragSession = state.activeDragSession else {
            if let probe = armed?.originRowCardProbe {
                if probe.containsClickableBody(atWindowPoint: event.locationInWindow, in: window) {
                    probe.onCardTap?()
                }
                return .consume
            }
            let consumedArmedTableDrag = armed?.explicitTableAnchor != nil
                && armed?.defersConsumptionUntilActivated != true
            return consumedArmedTableDrag ? .consume : .passthrough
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
        AppPointerShape.pointerMoved(in: window, at: currentWindowPoint)
        if !hasRetainableSelection(in: state) {
            clearStaticFlowState(in: state, reapplyCursor: false)
        }

        return .consume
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

    private struct AutoScrollCandidate {
        let scrollView: NSScrollView
        let viewportWindowRect: CGRect
        let bodyEdgeWindowRect: CGRect?
        weak var tableCoordinator: SubtitleTableView.Coordinator?
        let hasPageChrome: Bool
        let headerMinWindowY: CGFloat?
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
        (window as? CueSeekerWindow)?.invalidateHoverGeometry()
        step.tableCoordinator?.didAutoScrollFromFlowCoordinator()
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
        PointerHoverSession.syncLiveHoverDuringTextDrag(in: window, atWindowPoint: session.latestWindowPoint)
        AppPointerShape.pointerMoved(in: window, at: session.latestWindowPoint)
        if resolveAutoScrollStep(in: state) == nil {
            stopAutoScroll(in: state)
        }
        return true
    }

    private func scrollableCandidates(
        in window: NSWindow,
        session: ActiveFlowDragSession,
        snapshot: FlowSnapshot
    ) -> [AutoScrollCandidate] {
        var seen = Set<ObjectIdentifier>()
        var candidates: [AutoScrollCandidate] = []

        for table in snapshot.tables {
            guard let sv = table.coordinator.scrollView,
                  sv.window === window,
                  !sv.isHiddenOrHasHiddenAncestor,
                  seen.insert(ObjectIdentifier(sv)).inserted
            else {
                continue
            }
            let viewport: CGRect = if table.hasPageChrome {
                table.containerWindowRect
            } else {
                table.bodyWindowRect
                    ?? sv.contentView.convert(sv.contentView.bounds, to: nil).standardized
            }
            guard !viewport.isNull, !viewport.isEmpty else { continue }
            let bodyEdgeRect: CGRect? = table.hasPageChrome ? table.bodyWindowRect : nil
            let headerMinY: CGFloat? = table.headerVisualRect.map { snapshot.refHeight - $0.maxY }
            candidates.append(
                AutoScrollCandidate(
                    scrollView: sv,
                    viewportWindowRect: viewport,
                    bodyEdgeWindowRect: bodyEdgeRect,
                    tableCoordinator: table.coordinator,
                    hasPageChrome: table.hasPageChrome,
                    headerMinWindowY: headerMinY
                )
            )
        }

        let anchorViews = [session.anchor.start.mountedView].compactMap { $0 }
        for view in anchorViews + snapshot.flatViews {
            guard let resolved = Self.resolveScrollableViewport(for: view),
                  seen.insert(ObjectIdentifier(resolved.scrollView)).inserted
            else {
                continue
            }
            candidates.append(
                AutoScrollCandidate(
                    scrollView: resolved.scrollView,
                    viewportWindowRect: resolved.viewportWindowRect,
                    bodyEdgeWindowRect: nil,
                    tableCoordinator: nil,
                    hasPageChrome: false,
                    headerMinWindowY: nil
                )
            )
        }
        let extraScrollViews = [session.anchor.start.scrollView].compactMap { $0 }
            + snapshot.scrollViewports.map(\.scrollView)
        for scrollView in extraScrollViews where
            scrollView.window === window
            && !scrollView.isHiddenOrHasHiddenAncestor
            && seen.insert(ObjectIdentifier(scrollView)).inserted
        {
            let clipView = scrollView.contentView
            let viewport = clipView.convert(clipView.bounds, to: nil).standardized
            if !viewport.isNull, !viewport.isEmpty {
                candidates.append(
                    AutoScrollCandidate(
                        scrollView: scrollView,
                        viewportWindowRect: viewport,
                        bodyEdgeWindowRect: nil,
                        tableCoordinator: nil,
                        hasPageChrome: false,
                        headerMinWindowY: nil
                    )
                )
            }
        }
        return candidates
    }

    private static func updatedEdgeGate(
        _ existing: ScrollEdgeGate?,
        startPoint: CGPoint,
        latestPoint: CGPoint,
        viewport: CGRect
    ) -> ScrollEdgeGate {
        let edgeZone = SubtitleTableTextDragAutoScrollGeometry.edgeZone
        var gate = existing ?? ScrollEdgeGate(
            blocksUpward: startPoint.y >= viewport.maxY - edgeZone,
            blocksDownward: startPoint.y <= viewport.minY + edgeZone
        )
        if gate.blocksUpward && latestPoint.y < viewport.maxY - edgeZone {
            gate.blocksUpward = false
        }
        if gate.blocksDownward && latestPoint.y > viewport.minY + edgeZone {
            gate.blocksDownward = false
        }
        return gate
    }

    private func syncScrollEdgeGates(
        in session: inout ActiveFlowDragSession,
        window: NSWindow,
        snapshot: FlowSnapshot
    ) {
        for candidate in scrollableCandidates(in: window, session: session, snapshot: snapshot) {
            let scrollID = ObjectIdentifier(candidate.scrollView)
            session.scrollEdgeGates[scrollID] = Self.updatedEdgeGate(
                session.scrollEdgeGates[scrollID],
                startPoint: session.startWindowPoint,
                latestPoint: session.latestWindowPoint,
                viewport: candidate.viewportWindowRect
            )
            if let bodyRect = candidate.bodyEdgeWindowRect, !bodyRect.isEmpty {
                session.bodyEdgeGates[scrollID] = Self.updatedEdgeGate(
                    session.bodyEdgeGates[scrollID],
                    startPoint: session.startWindowPoint,
                    latestPoint: session.latestWindowPoint,
                    viewport: bodyRect
                )
            }
        }
    }

    private func resolveAutoScrollStep(in state: WindowState) -> (
        scrollView: NSScrollView,
        tableCoordinator: SubtitleTableView.Coordinator?,
        nextClipOrigin: CGPoint
    )? {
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
            var allowsVerticalScrolling = true
            if !candidate.hasPageChrome,
               let headerMinY = candidate.headerMinWindowY,
               case .tableCell(let coordBox, .header, _) = session.anchor.start.target,
               coordBox.value === candidate.tableCoordinator
            {
                allowsVerticalScrolling = session.latestWindowPoint.y < headerMinY
            }
            var nextTopDown = SubtitleTableTextDragAutoScrollGeometry.nextOrigin(
                pointer: session.latestWindowPoint,
                viewport: candidate.viewportWindowRect,
                currentOrigin: currentTopDown,
                contentSize: contentSize,
                viewportSize: visibleRect.size,
                allowsVerticalScrolling: allowsVerticalScrolling
            )
            let scrollID = ObjectIdentifier(candidate.scrollView)
            if let gate = session.scrollEdgeGates[scrollID] {
                if gate.blocksUpward && nextTopDown.y < currentTopDown.y {
                    nextTopDown.y = currentTopDown.y
                }
                if gate.blocksDownward && nextTopDown.y > currentTopDown.y {
                    nextTopDown.y = currentTopDown.y
                }
            }
            if allowsVerticalScrolling,
               nextTopDown.y == currentTopDown.y,
               let bodyRect = candidate.bodyEdgeWindowRect,
               !bodyRect.isEmpty,
               session.latestWindowPoint.y <= bodyRect.maxY,
               session.bodyEdgeGates[scrollID]?.blocksUpward != true
            {
                let bodyNextY = SubtitleTableTextDragAutoScrollGeometry.nextOrigin(
                    pointer: session.latestWindowPoint,
                    viewport: bodyRect,
                    currentOrigin: currentTopDown,
                    contentSize: contentSize,
                    viewportSize: visibleRect.size,
                    allowsVerticalScrolling: true
                ).y
                if bodyNextY < currentTopDown.y {
                    nextTopDown.y = bodyNextY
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
            return (candidate.scrollView, candidate.tableCoordinator, nextClipOrigin)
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
        if let selectable = view as? WorkbenchSelectableTextNSView,
           selectable.pageChromeRole != nil,
           let pageScrollbar = selectable.pageScrollbar,
           pageScrollbar.hasScrollableHeader,
           let scrollView = pageScrollbar.attachedScrollView,
           let viewport = pageScrollbar.pageViewportWindowRect,
           !viewport.isNull,
           !viewport.isEmpty
        {
            return (scrollView, viewport)
        }
        return nil
    }

    // MARK: - Continuous Flow Snapshot, Projection & Selection Application

    private static func scrollVisualTopY(for scrollView: NSScrollView, refHeight: CGFloat) -> CGFloat {
        refHeight - scrollView.contentView.convert(scrollView.contentView.bounds, to: nil).standardized.maxY
    }

    private static func lazySortKey(
        scrollView: NSScrollView,
        itemIndex: Int,
        lineIndex: Int,
        joinsLinesWithTab: Bool = false,
        refHeight: CGFloat
    ) -> FlowSortKey {
        if joinsLinesWithTab {
            return FlowSortKey(
                containerTopY: scrollVisualTopY(for: scrollView, refHeight: refHeight),
                containerSubRank: 1,
                innerMinY: CGFloat(itemIndex * lazyItemStride),
                innerMinX: CGFloat(lineIndex * 10)
            )
        }
        return FlowSortKey(
            containerTopY: scrollVisualTopY(for: scrollView, refHeight: refHeight),
            containerSubRank: 1,
            innerMinY: CGFloat(itemIndex * lazyItemStride + lineIndex),
            innerMinX: 0
        )
    }

    private static func scrollBoundarySortKey(scrollView: NSScrollView, isLeading: Bool, refHeight: CGFloat) -> FlowSortKey {
        FlowSortKey(containerTopY: scrollVisualTopY(for: scrollView, refHeight: refHeight), containerSubRank: 1, innerMinY: isLeading ? -.greatestFiniteMagnitude : .greatestFiniteMagnitude, innerMinX: 0)
    }

    private static func tableContainerTopY(for container: NSView, refHeight: CGFloat) -> CGFloat {
        refHeight - container.convert(container.bounds, to: nil).standardized.maxY
    }

    private static func tableSortKey(
        containerTopY: CGFloat,
        row: SubtitleTableTextRow,
        columnIndex: Int
    ) -> FlowSortKey {
        let rowRank: CGFloat = switch row {
        case .header: -1
        case .body(let r): CGFloat(r)
        }
        return FlowSortKey(
            containerTopY: containerTopY,
            containerSubRank: 2,
            innerMinY: rowRank,
            innerMinX: CGFloat(columnIndex)
        )
    }

    private static func tableFlowPosition(
        containerTopY: CGFloat,
        position: SubtitleTableTextPosition
    ) -> FlowPosition {
        FlowPosition(
            key: tableSortKey(containerTopY: containerTopY, row: position.row, columnIndex: position.columnIndex),
            offset: max(0, position.utf16Offset)
        )
    }

    private static func computeMetrics(
        for view: WorkbenchSelectableTextNSView,
        localLineRects: [CGRect],
        visualBounds: CGRect,
        firstVisualLine: CGRect,
        isVisible: Bool,
        refHeight: CGFloat
    ) -> (scrollView: NSScrollView?, metrics: FlowNodeMetrics) {
        if let scrollView = view.enclosingScrollView, let docView = scrollView.documentView {
            if let itemID = view.lazyItemID,
               let bridge = WorkbenchScrollViewBridge.bridge(for: scrollView),
               let itemIndex = bridge.lazyItemIndex(for: itemID)
            {
                let joinsWithTab = bridge.lazyTextItems?[itemIndex].joinsLinesWithTab == true
                let key = lazySortKey(
                    scrollView: scrollView,
                    itemIndex: itemIndex,
                    lineIndex: view.lazyLineIndex,
                    joinsLinesWithTab: joinsWithTab,
                    refHeight: refHeight
                )
                return (
                    scrollView,
                    FlowNodeMetrics(
                        containerID: ObjectIdentifier(scrollView),
                        sortKey: key,
                        innerMaxY: joinsWithTab ? key.innerMinY + 1 : key.innerMinY,
                        innerMaxX: joinsWithTab ? key.innerMinX + 1 : 0,
                        isVisible: isVisible
                    )
                )
            }
            let docLine = WorkbenchSelectableTextNSView.topDownRect(view.convert(localLineRects[0], to: docView), in: docView)
            let docBounds = WorkbenchSelectableTextNSView.topDownRect(view.convert(view.bounds, to: docView), in: docView)
            let key = FlowSortKey(containerTopY: scrollVisualTopY(for: scrollView, refHeight: refHeight), containerSubRank: 1, innerMinY: docLine.minY, innerMinX: docBounds.minX)
            return (
                scrollView,
                FlowNodeMetrics(
                    containerID: ObjectIdentifier(scrollView),
                    sortKey: key,
                    innerMaxY: docLine.maxY,
                    innerMaxX: docBounds.maxX,
                    isVisible: isVisible
                )
            )
        }
        if let role = view.pageChromeRole,
           let pageScrollbar = view.pageScrollbar,
           pageScrollbar.hasScrollableHeader,
           let vpRect = pageScrollbar.pageViewportWindowRect
        {
            let pageTopY = refHeight - vpRect.maxY
            let subRank: Int
            let innerMinY: CGFloat
            let innerMaxY: CGFloat
            let containerToken: AnyObject
            switch role {
            case .scrollableSummary:
                subRank = 0
                let shiftY = pageScrollbar.visualSummaryShiftY
                innerMinY = (firstVisualLine.minY - pageTopY) + shiftY
                innerMaxY = (firstVisualLine.maxY - pageTopY) + shiftY
                containerToken = pageScrollbar.summaryFlowContainerToken
            case .pinnedToolbar:
                subRank = 1
                let toolbarTopY = pageTopY + pageScrollbar.pinnedToolbarOriginY
                innerMinY = firstVisualLine.minY - toolbarTopY
                innerMaxY = firstVisualLine.maxY - toolbarTopY
                containerToken = pageScrollbar.toolbarFlowContainerToken
            }
            let key = FlowSortKey(
                containerTopY: pageTopY,
                containerSubRank: subRank,
                innerMinY: innerMinY,
                innerMinX: visualBounds.minX
            )
            return (
                nil,
                FlowNodeMetrics(
                    containerID: ObjectIdentifier(containerToken),
                    sortKey: key,
                    innerMaxY: innerMaxY,
                    innerMaxX: visualBounds.maxX,
                    isVisible: isVisible
                )
            )
        }
        let key = FlowSortKey(containerTopY: firstVisualLine.minY, containerSubRank: 0, innerMinY: firstVisualLine.minY, innerMinX: visualBounds.minX)
        return (
            nil,
            FlowNodeMetrics(
                containerID: nil,
                sortKey: key,
                innerMaxY: firstVisualLine.maxY,
                innerMaxX: visualBounds.maxX,
                isVisible: isVisible
            )
        )
    }

    private func resolveSortKey(
        for view: WorkbenchSelectableTextNSView,
        state: WindowState?,
        snapshotNodes: [ObjectIdentifier: FlowNode]? = nil,
        refHeight: CGFloat
    ) -> FlowSortKey? {
        let viewID = ObjectIdentifier(view)
        if let node = snapshotNodes?[viewID] { return node.sortKey }
        if let itemID = view.lazyItemID,
           let sv = view.enclosingScrollView,
           let bridge = WorkbenchScrollViewBridge.bridge(for: sv),
           let idx = bridge.lazyItemIndex(for: itemID)
        {
            let joinsWithTab = bridge.lazyTextItems?[idx].joinsLinesWithTab == true
            return Self.lazySortKey(
                scrollView: sv,
                itemIndex: idx,
                lineIndex: view.lazyLineIndex,
                joinsLinesWithTab: joinsWithTab,
                refHeight: refHeight
            )
        }
        if let state, abs(state.canonicalSortKeyRefHeight - refHeight) < 0.5, let cached = state.canonicalSortKeys[viewID] {
            return cached
        }
        let localLines = view.lineUsedRects()
        guard let firstLocalLine = localLines.first else { return nil }
        let visualBounds = Self.toVisualRect(view.convert(view.bounds, to: nil).standardized, refHeight: refHeight)
        let firstVisual = Self.toVisualRect(view.convert(firstLocalLine, to: nil).standardized, refHeight: refHeight)
        return Self.computeMetrics(for: view, localLineRects: localLines, visualBounds: visualBounds, firstVisualLine: firstVisual, isVisible: true, refHeight: refHeight).metrics.sortKey
    }

    private func flowPosition(
        for cursor: FlowCursor,
        in window: NSWindow,
        state: WindowState?,
        snapshotNodes: [ObjectIdentifier: FlowNode]? = nil,
        refHeight: CGFloat
    ) -> FlowPosition? {
        switch cursor.target {
        case .mounted(let viewBox, _):
            guard let view = viewBox.value, view.window === window,
                  let key = resolveSortKey(for: view, state: state, snapshotNodes: snapshotNodes, refHeight: refHeight)
            else { return nil }
            return FlowPosition(key: key, offset: min(max(0, cursor.utf16Offset), view.textLengthUTF16))
        case .lazyItem(let svBox, let itemID, let lineIndex):
            guard let sv = svBox.value, sv.window === window, !sv.isHiddenOrHasHiddenAncestor,
                  let bridge = WorkbenchScrollViewBridge.bridge(for: sv),
                  let items = bridge.lazyTextItems,
                  let idx = bridge.lazyItemIndex(for: itemID),
                  (0 ..< items[idx].lines.count).contains(lineIndex)
            else { return nil }
            let key = Self.lazySortKey(
                scrollView: sv,
                itemIndex: idx,
                lineIndex: lineIndex,
                joinsLinesWithTab: items[idx].joinsLinesWithTab,
                refHeight: refHeight
            )
            let len = (items[idx].lines[lineIndex] as NSString).length
            return FlowPosition(key: key, offset: min(max(0, cursor.utf16Offset), len))
        case .scrollBoundary(let svBox, let isLeading):
            guard let sv = svBox.value, sv.window === window, !sv.isHiddenOrHasHiddenAncestor else { return nil }
            return FlowPosition(key: Self.scrollBoundarySortKey(scrollView: sv, isLeading: isLeading, refHeight: refHeight), offset: 0)
        case .tableCell(let coordBox, let row, let columnIndex):
            guard let coord = coordBox.value,
                  let container = coord.container,
                  container.window === window
            else { return nil }
            let containerTopY = Self.tableContainerTopY(for: container, refHeight: refHeight)
            let key = Self.tableSortKey(containerTopY: containerTopY, row: row, columnIndex: columnIndex)
            return FlowPosition(key: key, offset: max(0, cursor.utf16Offset))
        }
    }

    private func cursor(for view: WorkbenchSelectableTextNSView, utf16Offset: Int) -> FlowCursor {
        let clampedOffset = min(max(0, utf16Offset), view.textLengthUTF16)
        let sv = view.enclosingScrollView
        if let itemID = view.lazyItemID, let sv,
           WorkbenchScrollViewBridge.bridge(for: sv)?.lazyItemIndex(for: itemID) != nil
        {
            return FlowCursor(target: .lazyItem(scrollView: WeakBox(sv), itemID: itemID, lineIndex: view.lazyLineIndex), utf16Offset: clampedOffset)
        }
        return FlowCursor(target: .mounted(WeakBox(view), sv.map(WeakBox.init)), utf16Offset: clampedOffset)
    }

    private func cursor(
        for coordinator: SubtitleTableView.Coordinator,
        position: SubtitleTableTextPosition
    ) -> FlowCursor {
        FlowCursor(
            target: .tableCell(
                coordinator: WeakBox(coordinator),
                row: position.row,
                columnIndex: position.columnIndex
            ),
            utf16Offset: position.utf16Offset
        )
    }

    private func buildFlowSnapshot(
        in window: NSWindow,
        preferredScope: StaticTextFlowScope?,
        container targetContainer: ContentContainer? = nil,
        forCopy: Bool = false,
        allowEmptyMounted: Bool = false
    ) -> FlowSnapshot? {
        guard let contentView = window.contentView else { return nil }

        let collected = Self.collectFlowViews(in: contentView, forCopy: forCopy)
        let interactiveViews = collected.views.filter {
            $0.prepareLayoutForFlow()
            return $0.textLengthUTF16 > 0 && !$0.lineUsedRects().isEmpty
        }
        let eligibleLazyScrolls = collected.lazyScrollViews.compactMap { sv -> (scrollView: NSScrollView, scope: StaticTextFlowScope)? in
            guard let bridge = WorkbenchScrollViewBridge.bridge(for: sv), bridge.lazyTextItems != nil else { return nil }
            let scrollScope = bridge.flowScope(in: window)
            return Self.isScrollViewEligible(sv, in: window, scope: scrollScope, forCopy: forCopy) ? (sv, scrollScope) : nil
        }
        let eligibleTables = tablesInWindow(window).compactMap { coord -> (coordinator: SubtitleTableView.Coordinator, scope: StaticTextFlowScope)? in
            guard coord.isEligibleForFlowSelection(forCopy: forCopy),
                  let tableScope = coord.flowScope
            else { return nil }
            return (coord, tableScope)
        }

        let refHeight = max(1, window.frame.height)
        func emptySnapshot(for scope: StaticTextFlowScope) -> FlowSnapshot? {
            allowEmptyMounted ? FlowSnapshot(window: window, scope: scope, refHeight: refHeight, nodes: [], flatViews: [], visibleRows: [], scrollViewports: [], tables: []) : nil
        }

        let candidateViews = targetContainer.map { target in
            interactiveViews.filter { $0.flowScope.map { scope($0, belongsTo: target, in: window) } ?? false }
        } ?? interactiveViews
        let candidateScrolls = targetContainer.map { target in
            eligibleLazyScrolls.filter { scope($0.scope, belongsTo: target, in: window) }
        } ?? eligibleLazyScrolls
        let candidateTables = targetContainer.map { target in
            eligibleTables.filter { scope($0.scope, belongsTo: target, in: window) }
        } ?? eligibleTables

        let resolvedScope: StaticTextFlowScope
        if let preferredScope,
           allowEmptyMounted
            || candidateViews.contains(where: { $0.flowScope == preferredScope })
            || candidateScrolls.contains(where: { $0.scope == preferredScope })
            || candidateTables.contains(where: { $0.scope == preferredScope })
        {
            resolvedScope = preferredScope
        } else if let topScope = (candidateViews.compactMap(\.flowScope) + candidateScrolls.map(\.scope) + candidateTables.map(\.scope)).max(by: { $0.priorityRank < $1.priorityRank }) {
            resolvedScope = topScope
        } else {
            return nil
        }

        let scopedViews = candidateViews.filter { $0.flowScope == resolvedScope }
        let scopedLazyScrolls = candidateScrolls.filter { $0.scope == resolvedScope }.map(\.scrollView)
        let scopedTableCoords = candidateTables.filter { $0.scope == resolvedScope }.map(\.coordinator)
        guard !scopedViews.isEmpty || !scopedLazyScrolls.isEmpty || !scopedTableCoords.isEmpty else {
            return emptySnapshot(for: resolvedScope)
        }

        let state = existingState(for: window)
        let activeSession = state?.activeDragSession
        var rawNodes: [FlowNode] = []
        rawNodes.reserveCapacity(scopedViews.count)

        for view in scopedViews {
            let localLineRects = view.lineUsedRects()
            guard !localLineRects.isEmpty else { continue }
            let visualBounds = Self.toVisualRect(view.convert(view.bounds, to: nil).standardized, refHeight: refHeight)
            let visualLines = localLineRects.map { Self.toVisualRect(view.convert($0, to: nil).standardized, refHeight: refHeight) }
            let clipVisualRect = view.visibleWindowClipRect().map { Self.toVisualRect($0, refHeight: refHeight) }
            let visibleVisualLines: [CGRect] = clipVisualRect.map { clip in
                visualLines.compactMap { line in
                    let clipped = line.intersection(clip)
                    return (!clipped.isNull && clipped.width > 0.5 && clipped.height > 0.5) ? clipped : nil
                }
            } ?? []
            let isVisible = !visibleVisualLines.isEmpty
            if view.enclosingScrollView == nil {
                let viewID = ObjectIdentifier(view)
                let isScrollableDetailChrome = view.pageChromeRole != nil
                    && view.pageScrollbar?.hasScrollableHeader == true
                let isRetained = isScrollableDetailChrome
                    || (state?.highlightedViewRanges[viewID] != nil)
                    || activeSession?.anchor.start.mountedView === view
                    || activeSession?.anchor.end.mountedView === view
                    || state?.selection?.low.mountedView === view
                    || state?.selection?.high.mountedView === view
                guard isVisible || isRetained else { continue }
            }
            let resolved = Self.computeMetrics(for: view, localLineRects: localLineRects, visualBounds: visualBounds, firstVisualLine: visualLines[0], isVisible: isVisible, refHeight: refHeight)
            rawNodes.append(FlowNode(view: view, scrollView: resolved.scrollView, metrics: resolved.metrics, visualBounds: visualBounds, visibleVisualLineRects: visibleVisualLines))
        }

        var seenScrollIDs = Set<ObjectIdentifier>()
        var scrollViewports: [FlowScrollViewport] = []
        for sv in rawNodes.compactMap(\.scrollView) + scopedLazyScrolls {
            guard seenScrollIDs.insert(ObjectIdentifier(sv)).inserted else { continue }
            let rect = sv.contentView.convert(sv.contentView.bounds, to: nil).standardized
            guard !rect.isNull, !rect.isEmpty else { continue }
            let visualRect = Self.toVisualRect(rect, refHeight: refHeight)
            scrollViewports.append(FlowScrollViewport(scrollView: sv, visualRect: visualRect, visualTopY: visualRect.minY, lazyItems: WorkbenchScrollViewBridge.bridge(for: sv)?.lazyTextItems))
        }
        scrollViewports.sort { ($0.visualTopY, $0.visualRect.minX) < ($1.visualTopY, $1.visualRect.minX) }

        var tables: [FlowTableNode] = []
        for coord in scopedTableCoords {
            guard let container = coord.container,
                  let geom = coord.flowWindowGeometry(),
                  let firstPos = coord.firstSelectableTextPosition(),
                  let lastPos = coord.lastSelectableTextPosition()
            else { continue }
            let containerTopY = Self.tableContainerTopY(for: container, refHeight: refHeight)
            let containerVisual = Self.toVisualRect(geom.containerRect, refHeight: refHeight)
            let headerVisual = geom.headerRect.map { Self.toVisualRect($0, refHeight: refHeight) }
            let bodyVisual = geom.bodyRect.map { Self.toVisualRect($0, refHeight: refHeight) }
            tables.append(
                FlowTableNode(
                    coordinator: coord,
                    containerTopY: containerTopY,
                    containerVisualRect: containerVisual,
                    containerWindowRect: geom.containerRect,
                    headerVisualRect: headerVisual,
                    bodyVisualRect: bodyVisual,
                    bodyWindowRect: geom.bodyRect,
                    hasPageChrome: geom.hasPageChrome,
                    firstPosition: firstPos,
                    lastPosition: lastPos
                )
            )
        }
        tables.sort { ($0.containerTopY, $0.containerVisualRect.minX) < ($1.containerTopY, $1.containerVisualRect.minX) }

        guard !rawNodes.isEmpty || !scrollViewports.isEmpty || !tables.isEmpty else {
            return emptySnapshot(for: resolvedScope)
        }

        let rowGroups = Self.groupedFlowRowItems(from: rawNodes, metrics: \.metrics)
        var sortedNodes: [FlowNode] = []
        sortedNodes.reserveCapacity(rawNodes.count)
        var groupRanges: [Range<Int>] = []
        groupRanges.reserveCapacity(rowGroups.count)
        for group in rowGroups {
            let startIdx = sortedNodes.count
            let rowMinY = group.map(\.sortKey.innerMinY).min() ?? 0
            for var node in group {
                if node.view.lazyItemID == nil {
                    let old = node.metrics
                    let k = old.sortKey
                    let normKey = FlowSortKey(
                        containerTopY: old.containerID == nil ? rowMinY : k.containerTopY,
                        containerSubRank: k.containerSubRank,
                        innerMinY: rowMinY,
                        innerMinX: k.innerMinX
                    )
                    node.metrics = FlowNodeMetrics(
                        containerID: old.containerID,
                        sortKey: normKey,
                        innerMaxY: old.innerMaxY,
                        innerMaxX: old.innerMaxX,
                        isVisible: old.isVisible
                    )
                }
                sortedNodes.append(node)
            }
            groupRanges.append(startIdx ..< sortedNodes.count)
        }

        if let state {
            if abs(state.canonicalSortKeyRefHeight - refHeight) >= 0.5 {
                state.canonicalSortKeys.removeAll()
                state.canonicalSortKeyRefHeight = refHeight
            }
            for node in sortedNodes where node.view.lazyItemID == nil {
                state.canonicalSortKeys[ObjectIdentifier(node.view)] = node.sortKey
            }
        }

        let visibleRows = groupRanges.compactMap { range -> (nodes: [FlowNode], minY: CGFloat, maxY: CGFloat)? in
            let visibleNodes = sortedNodes[range].filter(\.metrics.isVisible)
            guard !visibleNodes.isEmpty else { return nil }
            return (visibleNodes, visibleNodes.map(\.visibleMinY).min() ?? 0, visibleNodes.map(\.visibleMaxY).max() ?? 0)
        }
        return FlowSnapshot(
            window: window,
            scope: resolvedScope,
            refHeight: refHeight,
            nodes: sortedNodes,
            flatViews: sortedNodes.map(\.view),
            visibleRows: visibleRows,
            scrollViewports: scrollViewports,
            tables: tables
        )
    }

    private func projectStaticRows(
        _ rows: [(nodes: [FlowNode], minY: CGFloat, maxY: CGFloat)],
        point p: CGPoint,
        windowPoint: CGPoint,
        refHeight: CGFloat
    ) -> FlowCursor? {
        guard let firstRow = rows.first, let firstNode = firstRow.nodes.first,
              let lastRow = rows.last, let lastNode = lastRow.nodes.last
        else { return nil }

        func hitCursor(for view: WorkbenchSelectableTextNSView) -> FlowCursor {
            cursor(for: view, utf16Offset: view.utf16Offset(at: view.convert(windowPoint, from: nil)))
        }
        if p.y < firstRow.minY { return cursor(for: firstNode.view, utf16Offset: Self.firstVisibleLineStartOffset(for: firstNode, refHeight: refHeight)) }
        if p.y > lastRow.maxY { return cursor(for: lastNode.view, utf16Offset: lastNode.view.textLengthUTF16) }

        for row in rows {
            if p.y < row.minY {
                let target = row.nodes[0]
                return cursor(for: target.view, utf16Offset: Self.firstVisibleLineStartOffset(for: target, refHeight: refHeight))
            }
            if p.y <= row.maxY {
                if row.nodes.count == 1 { return hitCursor(for: row.nodes[0].view) }
                let covering = row.nodes.filter { $0.visibleMaxY >= p.y - 2 }
                let peers = covering.isEmpty ? row.nodes : covering
                if p.x < peers[0].visibleMinX { return hitCursor(for: peers[0].view) }
                for index in peers.indices {
                    if p.x <= peers[index].visibleMaxX { return hitCursor(for: peers[index].view) }
                    if index + 1 < peers.count, p.x < peers[index + 1].visibleMinX {
                        let nextPeer = peers[index + 1]
                        return cursor(for: nextPeer.view, utf16Offset: Self.firstVisibleLineStartOffset(for: nextPeer, refHeight: refHeight))
                    }
                }
                return hitCursor(for: peers[peers.count - 1].view)
            }
        }
        return cursor(for: lastNode.view, utf16Offset: lastNode.view.textLengthUTF16)
    }

    private func project(windowPoint: CGPoint, in snapshot: FlowSnapshot) -> FlowCursor? {
        let p = CGPoint(x: windowPoint.x, y: snapshot.refHeight - windowPoint.y)

        if let table = snapshot.tables.first {
            let aboveRows = snapshot.visibleRows.filter { $0.nodes[0].sortKey < table.leadSortKey }
            let belowRows = snapshot.visibleRows.filter { $0.nodes[0].sortKey > table.trailSortKey }
            let tableMinY = table.interactiveMinY
            let tableMaxY = table.interactiveMaxY
            if p.y < tableMinY {
                if !aboveRows.isEmpty {
                    if p.y <= aboveRows.last!.maxY {
                        return projectStaticRows(aboveRows, point: p, windowPoint: windowPoint, refHeight: snapshot.refHeight)
                    }
                    return cursor(for: table.coordinator, position: table.firstPosition)
                }
                let pos = table.coordinator.textPosition(atWindowPoint: windowPoint, requiresTextHit: false)
                    ?? table.firstPosition
                return cursor(for: table.coordinator, position: pos)
            }
            if p.y <= tableMaxY || belowRows.isEmpty {
                let fallback = p.y > tableMaxY ? table.lastPosition : table.firstPosition
                let pos = table.coordinator.textPosition(atWindowPoint: windowPoint, requiresTextHit: false) ?? fallback
                return cursor(for: table.coordinator, position: pos)
            }
            return projectStaticRows(belowRows, point: p, windowPoint: windowPoint, refHeight: snapshot.refHeight)
        }

        if let sv = snapshot.scrollViewports.first(where: { $0.visualRect.minY <= p.y && p.y <= $0.visualRect.maxY }),
           !snapshot.visibleRows.contains(where: { $0.nodes.contains { $0.scrollView === sv.scrollView } })
        {
            let nearBottom: Bool = {
                guard let doc = sv.scrollView.documentView else { return false }
                let vis = sv.scrollView.documentVisibleRect
                let maxOff = max(0, doc.frame.height - vis.height)
                let curY = doc.isFlipped ? (vis.minY - doc.frame.minY) : (doc.frame.maxY - vis.maxY)
                return maxOff > 1 && curY > maxOff * 0.5
            }()
            return FlowCursor(target: .scrollBoundary(scrollView: WeakBox(sv.scrollView), isLeading: !nearBottom), utf16Offset: 0)
        }

        if let nextSV = snapshot.scrollViewports.first(where: { p.y < $0.visualRect.minY }),
           !snapshot.visibleRows.contains(where: { !$0.nodes.contains { $0.scrollView === nextSV.scrollView } && $0.minY < nextSV.visualRect.minY && $0.maxY >= p.y })
        {
            return FlowCursor(target: .scrollBoundary(scrollView: WeakBox(nextSV.scrollView), isLeading: true), utf16Offset: 0)
        }

        if let prevSV = snapshot.scrollViewports.last(where: { p.y > $0.visualRect.maxY }),
           !snapshot.visibleRows.contains(where: { !$0.nodes.contains { $0.scrollView === prevSV.scrollView } && $0.maxY > prevSV.visualRect.maxY && $0.minY <= p.y })
        {
            return FlowCursor(target: .scrollBoundary(scrollView: WeakBox(prevSV.scrollView), isLeading: false), utf16Offset: 0)
        }

        return projectStaticRows(snapshot.visibleRows, point: p, windowPoint: windowPoint, refHeight: snapshot.refHeight)
    }

    private static func firstVisibleLineStartOffset(for node: FlowNode, refHeight: CGFloat) -> Int {
        guard !node.visibleVisualLineRects.isEmpty else { return 0 }
        let sampleVisualY = min(node.visibleMinY + 0.25, (node.visibleMinY + node.visibleMaxY) * 0.5)
        let sampleWindowPoint = CGPoint(x: node.visibleMinX - 1, y: refHeight - sampleVisualY)
        return node.view.utf16Offset(at: node.view.convert(sampleWindowPoint, from: nil))
    }

    private static func intersectSelectionRange(textLengthUTF16: Int, key: FlowSortKey, low: FlowPosition, high: FlowPosition) -> NSRange? {
        guard textLengthUTF16 > 0, low < high, key >= low.key, key <= high.key else { return nil }
        let start = (key == low.key) ? min(max(0, low.offset), textLengthUTF16) : 0
        let end = (key == high.key) ? min(max(0, high.offset), textLengthUTF16) : textLengthUTF16
        return end > start ? NSRange(location: start, length: end - start) : nil
    }

    private func mountedView(for cursor: FlowCursor, in snapshot: FlowSnapshot) -> WorkbenchSelectableTextNSView? {
        switch cursor.target {
        case .mounted(let box, _): return box.value
        case .lazyItem(let svBox, let itemID, let lineIndex):
            guard let sv = svBox.value else { return nil }
            return snapshot.nodes.first { $0.scrollView === sv && $0.view.lazyItemID == itemID && $0.view.lazyLineIndex == lineIndex }?.view
        case .scrollBoundary, .tableCell: return nil
        }
    }

    private func resolveSelectionBounds(
        anchor: FlowAnchor,
        focus: FlowCursor,
        clickCount: Int,
        in snapshot: FlowSnapshot,
        state: WindowState?
    ) -> (low: FlowCursor, high: FlowCursor, lowPos: FlowPosition, highPos: FlowPosition)? {
        let nodeMap = Dictionary(uniqueKeysWithValues: snapshot.nodes.map { (ObjectIdentifier($0.view), $0) })
        guard let anchorStartPos = flowPosition(for: anchor.start, in: snapshot.window, state: state, snapshotNodes: nodeMap, refHeight: snapshot.refHeight),
              let anchorEndPos = flowPosition(for: anchor.end, in: snapshot.window, state: state, snapshotNodes: nodeMap, refHeight: snapshot.refHeight),
              let focusBasePos = flowPosition(for: focus, in: snapshot.window, state: state, snapshotNodes: nodeMap, refHeight: snapshot.refHeight)
        else { return nil }

        let (focusStartOffset, focusEndOffset): (Int, Int)
        if clickCount >= 3 {
            switch focus.target {
            case .scrollBoundary, .tableCell:
                (focusStartOffset, focusEndOffset) = (focusBasePos.offset, focusBasePos.offset)
            case .lazyItem(let svBox, let itemID, let lineIndex):
                if let sv = svBox.value, let bridge = WorkbenchScrollViewBridge.bridge(for: sv),
                   let items = bridge.lazyTextItems, let idx = bridge.lazyItemIndex(for: itemID),
                   (0 ..< items[idx].lines.count).contains(lineIndex)
                {
                    (focusStartOffset, focusEndOffset) = (0, (items[idx].lines[lineIndex] as NSString).length)
                } else {
                    (focusStartOffset, focusEndOffset) = (focusBasePos.offset, focusBasePos.offset)
                }
            case .mounted(let box, _):
                (focusStartOffset, focusEndOffset) = (0, box.value?.textLengthUTF16 ?? 0)
            }
        } else if clickCount == 2, let focusView = mountedView(for: focus, in: snapshot) {
            let word = focusView.wordRange(at: focusBasePos.offset)
            (focusStartOffset, focusEndOffset) = (word.location, NSMaxRange(word))
        } else {
            (focusStartOffset, focusEndOffset) = (focusBasePos.offset, focusBasePos.offset)
        }

        let focusStartPos = FlowPosition(key: focusBasePos.key, offset: focusStartOffset)
        let focusEndPos = FlowPosition(key: focusBasePos.key, offset: focusEndOffset)
        let lowCursor = focusStartPos < anchorStartPos ? FlowCursor(target: focus.target, utf16Offset: focusStartOffset) : anchor.start
        let highCursor = anchorEndPos < focusEndPos ? FlowCursor(target: focus.target, utf16Offset: focusEndOffset) : anchor.end
        return (lowCursor, highCursor, min(anchorStartPos, focusStartPos), max(anchorEndPos, focusEndPos))
    }

    private static func selectedPieces(
        in snapshot: FlowSnapshot,
        low: FlowPosition,
        high: FlowPosition,
        forCopy: Bool,
        stopAfterFirst: Bool = false
    ) -> [(metrics: FlowNodeMetrics, text: String, prefersNewlineSeparator: Bool)] {
        guard low < high else { return [] }
        var pieces: [(metrics: FlowNodeMetrics, text: String, prefersNewlineSeparator: Bool)] = []
        for node in snapshot.nodes where node.view.lazyItemID == nil && (!forCopy || node.view.canRetainSelection) {
            guard let range = intersectSelectionRange(textLengthUTF16: node.view.textLengthUTF16, key: node.sortKey, low: low, high: high),
                  let text = WorkbenchSelectableTextNSView.extractSelectedText(from: node.view.text, fullCopyText: node.view.fullCopyText, range: range),
                  !text.isEmpty
            else { continue }
            pieces.append((node.metrics, text, node.view.prefersNewlineHorizontalCopySeparator))
            if stopAfterFirst { return pieces }
        }
        for sv in snapshot.scrollViewports {
            guard let items = sv.lazyItems else { continue }
            for (itemIndex, item) in items.enumerated() {
                for (lineIndex, line) in item.lines.enumerated() {
                    let utf16Len = (line as NSString).length
                    guard utf16Len > 0 else { continue }
                    let key = item.joinsLinesWithTab
                        ? FlowSortKey(
                            containerTopY: sv.visualTopY,
                            containerSubRank: 1,
                            innerMinY: CGFloat(itemIndex * lazyItemStride),
                            innerMinX: CGFloat(lineIndex * 10)
                        )
                        : FlowSortKey(
                            containerTopY: sv.visualTopY,
                            containerSubRank: 1,
                            innerMinY: CGFloat(itemIndex * lazyItemStride + lineIndex),
                            innerMinX: 0
                        )
                    guard let range = intersectSelectionRange(textLengthUTF16: utf16Len, key: key, low: low, high: high),
                          let text = WorkbenchSelectableTextNSView.extractSelectedText(from: line, fullCopyText: nil, range: range),
                          !text.isEmpty
                    else { continue }
                    let metrics = FlowNodeMetrics(
                        containerID: ObjectIdentifier(sv.scrollView),
                        sortKey: key,
                        innerMaxY: item.joinsLinesWithTab ? key.innerMinY + 1 : key.innerMinY,
                        innerMaxX: item.joinsLinesWithTab ? key.innerMinX + 1 : 0,
                        isVisible: false
                    )
                    pieces.append((metrics, text, false))
                    if stopAfterFirst { return pieces }
                }
            }
        }
        return pieces
    }

    nonisolated static func joinHorizontalRowPieces(
        _ pieces: [(text: String, prefersNewlineSeparator: Bool)]
    ) -> String {
        guard let first = pieces.first else { return "" }
        var result = first.text
        for index in 1..<pieces.count {
            let separator = (pieces[index - 1].prefersNewlineSeparator && pieces[index].prefersNewlineSeparator)
                ? "\n"
                : "\t"
            result.append(separator)
            result.append(pieces[index].text)
        }
        return result
    }

    private func tableSelectionRange(
        for table: FlowTableNode,
        low: FlowCursor,
        high: FlowCursor,
        lowPos: FlowPosition,
        highPos: FlowPosition
    ) -> (start: SubtitleTableTextPosition, end: SubtitleTableTextPosition)? {
        let firstFlow = Self.tableFlowPosition(containerTopY: table.containerTopY, position: table.firstPosition)
        let lastFlow = Self.tableFlowPosition(containerTopY: table.containerTopY, position: table.lastPosition)
        guard lowPos < highPos, lowPos < lastFlow, firstFlow < highPos else {
            return nil
        }
        let startPos: SubtitleTableTextPosition = (lowPos <= firstFlow)
            ? table.firstPosition
            : (low.tablePosition ?? table.firstPosition)
        let endPos: SubtitleTableTextPosition = (highPos >= lastFlow)
            ? table.lastPosition
            : (high.tablePosition ?? table.lastPosition)
        guard startPos < endPos else { return nil }
        return (startPos, endPos)
    }

    private func hasNonEmptyFlowSelection(from anchor: FlowCursor, to focus: FlowCursor, in snapshot: FlowSnapshot) -> Bool {
        guard let bounds = resolveSelectionBounds(anchor: FlowAnchor(start: anchor, end: anchor), focus: focus, clickCount: 1, in: snapshot, state: existingState(for: snapshot.window)) else {
            return false
        }
        if !Self.selectedPieces(in: snapshot, low: bounds.lowPos, high: bounds.highPos, forCopy: false, stopAfterFirst: true).isEmpty {
            return true
        }
        return snapshot.tables.contains { table in
            guard let range = tableSelectionRange(for: table, low: bounds.low, high: bounds.high, lowPos: bounds.lowPos, highPos: bounds.highPos) else {
                return false
            }
            var tableSel = SubtitleTableTextSelectionState()
            tableSel.begin(at: range.start)
            tableSel.updateFocus(to: range.end)
            return table.coordinator.canCopyTableTextSelection(for: tableSel)
        }
    }

    private func applyFlowSelection(
        in state: WindowState,
        anchor: FlowAnchor,
        focus: FlowCursor,
        clickCount: Int,
        in snapshot: FlowSnapshot
    ) {
        guard let bounds = resolveSelectionBounds(anchor: anchor, focus: focus, clickCount: clickCount, in: snapshot, state: state) else {
            return
        }
        state.selection = FlowSelection(scope: snapshot.scope, low: bounds.low, high: bounds.high)

        let previousRanges = state.highlightedViewRanges
        var nextRanges: [ObjectIdentifier: (ref: WeakBox<WorkbenchSelectableTextNSView>, range: NSRange)] = [:]
        var activeIDs = Set<ObjectIdentifier>()
        for node in snapshot.nodes {
            let view = node.view
            let viewID = ObjectIdentifier(view)
            activeIDs.insert(viewID)
            if let range = Self.intersectSelectionRange(textLengthUTF16: view.textLengthUTF16, key: node.sortKey, low: bounds.lowPos, high: bounds.highPos) {
                nextRanges[viewID] = (WeakBox(view), range)
                if previousRanges[viewID]?.range != range { view.needsDisplay = true }
            } else if previousRanges[viewID] != nil {
                view.needsDisplay = true
            }
        }
        for (oldID, oldEntry) in previousRanges where !activeIDs.contains(oldID) {
            oldEntry.ref.value?.needsDisplay = true
        }
        state.highlightedViewRanges = nextRanges

        let tablesByID = Dictionary(uniqueKeysWithValues: snapshot.tables.map { (ObjectIdentifier($0.coordinator), $0) })
        for tableCoord in tablesInWindow(snapshot.window) {
            if let tableNode = tablesByID[ObjectIdentifier(tableCoord)] {
                let range = tableSelectionRange(
                    for: tableNode,
                    low: bounds.low,
                    high: bounds.high,
                    lowPos: bounds.lowPos,
                    highPos: bounds.highPos
                )
                tableCoord.applyFlowTextSelection(range)
            } else {
                tableCoord.applyFlowTextSelection(nil)
            }
        }
    }

    private static func toVisualRect(_ windowRect: CGRect, refHeight: CGFloat) -> CGRect {
        CGRect(x: windowRect.minX, y: refHeight - windowRect.maxY, width: windowRect.width, height: windowRect.height)
    }

    // MARK: - Collection & Clipboard Serialization

    private static func collectFlowViews(
        in rootView: NSView,
        forCopy: Bool
    ) -> (views: [WorkbenchSelectableTextNSView], lazyScrollViews: [NSScrollView]) {
        var views: [WorkbenchSelectableTextNSView] = []
        var lazyScrollViews: [NSScrollView] = []
        func visit(_ view: NSView) {
            guard view.window != nil, !view.isHidden, view.alphaValue > 0 else { return }
            if let selectable = view as? WorkbenchSelectableTextNSView {
                if forCopy ? selectable.canRetainSelection : selectable.canInteract { views.append(selectable) }
                return
            }
            if let sv = view as? NSScrollView, WorkbenchScrollViewBridge.bridge(for: sv)?.lazyTextItems != nil {
                lazyScrollViews.append(sv)
            }
            view.subviews.forEach(visit)
        }
        visit(rootView)
        return (views, lazyScrollViews)
    }

    private enum CopyPayload {
        case staticText(String)
        case table(
            coordinator: SubtitleTableView.Coordinator,
            selection: SubtitleTableTextSelectionState,
            leadingStaticText: String?
        )
    }

    private func resolveCopyPayload(in window: NSWindow?) -> CopyPayload? {
        guard let window,
              let state = windowStates[ObjectIdentifier(window)],
              let selection = state.selection,
              let snapshot = buildFlowSnapshot(in: window, preferredScope: selection.scope, forCopy: true, allowEmptyMounted: true),
              snapshot.scope == selection.scope
        else { return nil }

        let nodeMap = Dictionary(uniqueKeysWithValues: snapshot.nodes.map { (ObjectIdentifier($0.view), $0) })
        guard let lowPos = flowPosition(for: selection.low, in: window, state: state, snapshotNodes: nodeMap, refHeight: snapshot.refHeight),
              let highPos = flowPosition(for: selection.high, in: window, state: state, snapshotNodes: nodeMap, refHeight: snapshot.refHeight),
              lowPos < highPos
        else { return nil }

        let staticPieces = Self.selectedPieces(in: snapshot, low: lowPos, high: highPos, forCopy: true)
        let staticLines = Self.groupedFlowRowItems(from: staticPieces, metrics: \.metrics)
            .map { row in
                Self.joinHorizontalRowPieces(row.map { ($0.text, $0.prefersNewlineSeparator) })
            }
        let staticText = staticLines.joined(separator: "\n")

        for table in snapshot.tables where table.coordinator.isEligibleForFlowSelection(forCopy: true) {
            guard let range = tableSelectionRange(
                for: table,
                low: selection.low,
                high: selection.high,
                lowPos: lowPos,
                highPos: highPos
            ) else { continue }
            var tableSel = SubtitleTableTextSelectionState()
            tableSel.begin(at: range.start)
            tableSel.updateFocus(to: range.end)
            if table.coordinator.canCopyTableTextSelection(for: tableSel) {
                return .table(
                    coordinator: table.coordinator,
                    selection: tableSel,
                    leadingStaticText: staticText.isEmpty ? nil : staticText
                )
            }
        }

        return staticText.isEmpty ? nil : .staticText(staticText)
    }

    func canCopySelection(in window: NSWindow?) -> Bool {
        resolveCopyPayload(in: window) != nil
    }

    @discardableResult
    func copySelection(in window: NSWindow?, to pasteboard: NSPasteboard = .general) -> Bool {
        guard let payload = resolveCopyPayload(in: window) else { return false }
        switch payload {
        case .staticText(let text):
            pasteboard.clearContents()
            return pasteboard.setString(text, forType: .string)
        case .table(let coordinator, let tableSelection, let leadingStaticText):
            return coordinator.copyTableTextSelection(
                tableSelection,
                leadingStaticText: leadingStaticText,
                to: pasteboard
            )
        }
    }

    private static func groupedFlowRowItems<Item>(from items: [Item], metrics: (Item) -> FlowNodeMetrics) -> [[Item]] {
        let sorted = items.map { ($0, metrics($0)) }.sorted { $0.1.sortKey < $1.1.sortKey }
        var groups: [(containerID: ObjectIdentifier?, firstBandMinY: CGFloat, firstBandMaxY: CGFloat, minX: CGFloat, maxX: CGFloat, allVisible: Bool, items: [(Item, FlowNodeMetrics)])] = []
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

    @objc private func handleAppDidResignActive(_ notification: Notification) {
        pruneDeadWindowStates()
        for state in windowStates.values {
            resetActiveDrags(in: state, reapplyCursor: true)
        }
    }

    @objc private func handleWindowDidResignKey(_ notification: Notification) {
        guard let resignedWindow = notification.object as? NSWindow,
              let state = existingState(for: resignedWindow)
        else {
            return
        }
        resetActiveDrags(in: state, reapplyCursor: true)
    }

    @objc private func handleWindowWillClose(_ notification: Notification) {
        guard let closingWindow = notification.object as? NSWindow else {
            return
        }
        clearReadOnlySelections(in: closingWindow)
        windowStates.removeValue(forKey: ObjectIdentifier(closingWindow))
    }
}
