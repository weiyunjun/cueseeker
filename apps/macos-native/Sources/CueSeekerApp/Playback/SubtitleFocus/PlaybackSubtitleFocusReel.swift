import AppKit
import CueSeekerCore
import SwiftUI

struct PlaybackSelectedTextMenuPresentation: Identifiable, Equatable {
    let id: UUID
    let text: String
    let ordinal: Int
    let pointInCue: CGPoint
    var anchorRevision: UInt64 = 0
}

@MainActor
final class PlaybackSelectedTextMenuHostController: ObservableObject {
    @Published var presentation: PlaybackSelectedTextMenuPresentation?
    weak var container: PlaybackSubtitleFocusReelContainerView?

    func syncOpen(
        container: PlaybackSubtitleFocusReelContainerView,
        presentation: PlaybackSelectedTextMenuPresentation
    ) {
        self.container = container
        self.presentation = presentation
    }

    func bumpAnchorRevision() {
        guard var current = presentation else { return }
        current.anchorRevision &+= 1
        presentation = current
    }

    func clear(id: UUID) {
        guard presentation?.id == id else { return }
        presentation = nil
    }
}

struct PlaybackSubtitleFocusReelRepresentable: View {
    enum Source {
        case cueSlice(
            cues: [SubtitleFocusCue],
            totalCount: Int,
            displayTitle: String,
            datasetID: String,
            contentGeneration: UInt64
        )
        case windowStore(
            PlaybackCueResultSessionWindowStore,
            showsCueGroup: Bool
        )
    }

    let source: Source
    let selectedOrdinal: Int?
    let keyboardNavigationRequest: PlaybackSubtitleFocusKeyboardNavigationRequest?
    let reducesMotion: Bool
    let isInteractionEnabled: Bool
    let cancelsWheelMotion: Bool
    var collageSelectedCueIDs: Set<Int64>? = nil
    var collageCanSelectAnotherCue = true
    let onCommitSelection: (PlaybackVirtualReelSelectionCommit) -> Bool
    var onToggleCollageCueSelection: (Int) -> Void = { _ in }
    let onCopySelectedText: (String) -> Void
    let onSearchSelectedText: (String) -> Void
    let allowsNativeWheelInput: () -> Bool
    let allowsNativeScrollbarInput: () -> Bool
    var onScrollbarDraggingChanged: (Bool) -> Void = { _ in }
    var onMotionChanged: (Bool) -> Void = { _ in }
    var interfaceLayers: InterfaceLayerRegistry?
    var menuOwner: InterfaceLayer = .playbackOverlay
    var isCoveredByHigherLayer = false

    @ObservedObject private var localizationObserver = AppLocalizationRevisionStore.shared
    @StateObject private var selectedTextMenuController = PlaybackSelectedTextMenuHostController()

    var body: some View {
        let _ = localizationObserver.revision
        PlaybackSubtitleFocusReelNSView(
            source: source,
            selectedOrdinal: selectedOrdinal,
            keyboardNavigationRequest: keyboardNavigationRequest,
            reducesMotion: reducesMotion,
            isInteractionEnabled: isInteractionEnabled,
            cancelsWheelMotion: cancelsWheelMotion,
            collageSelectedCueIDs: collageSelectedCueIDs,
            collageCanSelectAnotherCue: collageCanSelectAnotherCue,
            onCommitSelection: onCommitSelection,
            onToggleCollageCueSelection: onToggleCollageCueSelection,
            onCopySelectedText: onCopySelectedText,
            onSearchSelectedText: onSearchSelectedText,
            allowsNativeWheelInput: allowsNativeWheelInput,
            allowsNativeScrollbarInput: allowsNativeScrollbarInput,
            onScrollbarDraggingChanged: onScrollbarDraggingChanged,
            onMotionChanged: onMotionChanged,
            interfaceLayers: interfaceLayers,
            menuOwner: menuOwner,
            isCoveredByHigherLayer: isCoveredByHigherLayer,
            selectedTextMenuController: selectedTextMenuController
        )
        .workbenchPopover(
            item: $selectedTextMenuController.presentation,
            owner: menuOwner,
            menuGate: interfaceLayers?.menuGate,
            configuration: { presentation in
                let container = selectedTextMenuController.container
                return WorkbenchPopoverConfiguration(
                    anchor: .dynamicWindowRect(
                        placement: { [weak container] in
                            container?.selectedTextAnchorWindowRect(
                                ordinal: presentation.ordinal,
                                pointInCue: presentation.pointInCue
                            )
                        }
                    ),
                    kind: .selectedTextMenu,
                    gap: WorkbenchControlMetrics.redesignSpacing1,
                    edgeInset: 0,
                    boundary: .viewport,
                    selectablePositions: [0, 1],
                    initiallySuppressed: false,
                    telemetry: ("selected_text_menu", "text_selection"),
                    onActivate: { position in
                        container?.activateSelectedTextAction(at: position, presentation: presentation)
                    },
                    onDismiss: { [weak container] in
                        container?.handleSelectedTextMenuDismissedFromHost()
                    }
                )
            },
            content: { presentation, _, highlight, dismiss in
                PlaybackSelectedTextMenu(
                    highlight: highlight,
                    items: [
                        PlaybackSelectedTextMenu.Item(
                            title: L("playback.copy_selected_text"),
                            icon: .copy
                        ),
                        PlaybackSelectedTextMenu.Item(
                            title: L("playback.search_selected_text"),
                            icon: .magnifyingGlass
                        ),
                    ],
                    onActivate: { position in
                        dismiss()
                        selectedTextMenuController.container?.activateSelectedTextAction(
                            at: position,
                            presentation: presentation
                        )
                    }
                )
            }
        )
    }
}

private struct PlaybackSubtitleFocusReelNSView: NSViewRepresentable {
    @MainActor
    final class Coordinator {
        private enum Backing {
            case cueSlice(PlaybackCueResultReelAdapter)
            case windowStore(
                PlaybackCueResultSessionWindowStore,
                PlaybackCueResultReelAdapter
            )
        }

        private var backing: Backing?

        func resolvedAdapter(
            for source: PlaybackSubtitleFocusReelRepresentable.Source
        ) -> PlaybackCueResultReelAdapter {
            switch source {
            case .cueSlice(
                let cues,
                let totalCount,
                let displayTitle,
                let datasetID,
                let contentGeneration
            ):
                let adapter: PlaybackCueResultReelAdapter
                if case .cueSlice(let existing) = backing {
                    adapter = existing
                } else {
                    adapter = PlaybackCueResultReelAdapter()
                    backing = .cueSlice(adapter)
                }
                adapter.update(
                    cues: cues,
                    totalCount: totalCount,
                    displayTitle: displayTitle,
                    datasetID: datasetID,
                    generation: contentGeneration
                )
                return adapter
            case .windowStore(let windowStore, let showsCueGroup):
                let adapter: PlaybackCueResultReelAdapter
                if case .windowStore(let existingStore, let existingAdapter) = backing,
                   existingStore === windowStore {
                    adapter = existingAdapter
                } else {
                    adapter = PlaybackCueResultReelAdapter(
                        windowStore: windowStore,
                        showsCueGroup: showsCueGroup
                    )
                    backing = .windowStore(windowStore, adapter)
                }
                _ = adapter.setShowsCueGroup(showsCueGroup)
                return adapter
            }
        }
    }

    let source: PlaybackSubtitleFocusReelRepresentable.Source
    let selectedOrdinal: Int?
    let keyboardNavigationRequest: PlaybackSubtitleFocusKeyboardNavigationRequest?
    let reducesMotion: Bool
    let isInteractionEnabled: Bool
    let cancelsWheelMotion: Bool
    var collageSelectedCueIDs: Set<Int64>? = nil
    var collageCanSelectAnotherCue = true
    let onCommitSelection: (PlaybackVirtualReelSelectionCommit) -> Bool
    var onToggleCollageCueSelection: (Int) -> Void = { _ in }
    let onCopySelectedText: (String) -> Void
    let onSearchSelectedText: (String) -> Void
    let allowsNativeWheelInput: () -> Bool
    let allowsNativeScrollbarInput: () -> Bool
    var onScrollbarDraggingChanged: (Bool) -> Void = { _ in }
    var onMotionChanged: (Bool) -> Void = { _ in }
    var interfaceLayers: InterfaceLayerRegistry?
    var menuOwner: InterfaceLayer = .playbackOverlay
    var isCoveredByHigherLayer = false
    let selectedTextMenuController: PlaybackSelectedTextMenuHostController

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> PlaybackSubtitleFocusReelContainerView {
        let view = PlaybackSubtitleFocusReelContainerView()
        update(view, coordinator: context.coordinator)
        return view
    }

    func updateNSView(
        _ nsView: PlaybackSubtitleFocusReelContainerView,
        context: Context
    ) {
        update(nsView, coordinator: context.coordinator)
    }

    static func dismantleNSView(
        _ nsView: PlaybackSubtitleFocusReelContainerView,
        coordinator: Coordinator
    ) {
        nsView.invalidate()
    }

    private func update(
        _ view: PlaybackSubtitleFocusReelContainerView,
        coordinator: Coordinator
    ) {
        let adapter = coordinator.resolvedAdapter(for: source)
        view.selectedTextMenuController = selectedTextMenuController
        view.onCommitSelection = onCommitSelection
        view.onToggleCollageCueSelection = onToggleCollageCueSelection
        view.onCopySelectedText = onCopySelectedText
        view.onSearchSelectedText = onSearchSelectedText
        view.allowsNativeWheelInput = allowsNativeWheelInput
        view.allowsNativeScrollbarInput = allowsNativeScrollbarInput
        view.onScrollbarDraggingChanged = onScrollbarDraggingChanged
        view.onMotionChanged = onMotionChanged
        view.interfaceLayers = interfaceLayers
        view.menuOwner = menuOwner
        view.isCoveredByHigherLayer = isCoveredByHigherLayer
        view.update(
            contentAdapter: adapter,
            selectedOrdinal: selectedOrdinal,
            keyboardNavigationRequest: keyboardNavigationRequest,
            reducesMotion: reducesMotion,
            isInteractionEnabled: isInteractionEnabled,
            cancelsWheelMotion: cancelsWheelMotion,
            collageSelectedCueIDs: collageSelectedCueIDs,
            collageCanSelectAnotherCue: collageCanSelectAnotherCue
        )
    }
}

final class PlaybackSubtitleFocusReelContainerView: NSView {
    private struct ContentToken: Equatable {
        let datasetID: AnyHashable
        let generation: UInt64
    }

    private enum AnimatedScrollTarget: Equatable {
        case keyboard(
            request: PlaybackSubtitleFocusKeyboardNavigationRequest,
            contentGeneration: UInt64
        )
        case nativeSelection(
            targetOrdinal: Int,
            contentGeneration: UInt64
        )

        var targetOrdinal: Int {
            switch self {
            case .keyboard(let request, _):
                request.targetOrdinal
            case .nativeSelection(let targetOrdinal, _):
                targetOrdinal
            }
        }

        var contentGeneration: UInt64 {
            switch self {
            case .keyboard(_, let contentGeneration),
                 .nativeSelection(_, let contentGeneration):
                contentGeneration
            }
        }

        var isKeyboard: Bool {
            if case .keyboard = self {
                return true
            }
            return false
        }
    }

    var onCommitSelection: (PlaybackVirtualReelSelectionCommit) -> Bool = {
        _ in false
    }
    var onToggleCollageCueSelection: (Int) -> Void = { _ in }
    var onCopySelectedText: (String) -> Void = { _ in }
    var onSearchSelectedText: (String) -> Void = { _ in }
    var allowsNativeWheelInput: () -> Bool = { false }
    var allowsNativeScrollbarInput: () -> Bool = { false }
    var onScrollbarDraggingChanged: (Bool) -> Void = { _ in }
    var onMotionChanged: (Bool) -> Void = { _ in }
    /// The registry whose gate handles the selected-text menu's events, and
    /// which layer this reel's menu belongs to: the Playback Overlay for the
    /// overlay's reels, the Command Panel for the panel's.
    private struct WeakReelContainerBox {
        weak var value: PlaybackSubtitleFocusReelContainerView?
    }

    private static var registeredContainers: [WeakReelContainerBox] = []

    var interfaceLayers: InterfaceLayerRegistry?
    var menuOwner: InterfaceLayer = .playbackOverlay
    /// True while a higher surface covers this reel. Its menu keeps its place
    /// on screen and stops answering keys and presses: those belong to whatever
    /// is on top. Hit testing already stops at the covering surface, but an
    /// `NSEvent` monitor never sees hit testing, so the reel is told directly.
    var isCoveredByHigherLayer = false

    private let scrollView = PlaybackSubtitleFocusNativeScrollView()
    private let documentView = PlaybackSubtitleFocusReelDocumentView()
    private let scrollbarView = PlaybackSubtitleFocusNativeScrollbarView()
    weak var selectedTextMenuController: PlaybackSelectedTextMenuHostController?
    private var activeSelectedTextMenuID: UUID?
    private var isUpdatingFromRepresentable = false
    private var isSelectedTextMenuOpen: Bool { activeSelectedTextMenuID != nil }
    private var mountedContentAdapter:
        (any PlaybackVirtualReelContentAdapter)?
    private var contentSnapshot: PlaybackVirtualReelSnapshot?
    private var totalCount = 0
    private var selectedOrdinal: Int?
    private var fractionalOrdinal: CGFloat = 0
    private var hasInitializedPosition = false
    private var loadedOrdinalRange: Range<Int> = 0..<0
    private var isInteractionEnabled = true
    private var reducesMotion = false
    private var hasCompleteItemCollection = false
    private var lastViewportSize: CGSize = .zero
    private var lastHandledKeyboardToken: ContentToken?
    private var lastHandledKeyboardSequence = 0
    private var activeAnimatedTarget: AnimatedScrollTarget?
    private var hasUncommittedScrollbarPreview = false
    private var preciseGestureStartOrdinal: Int?
    private var wheelState = PlaybackSubtitleFocusNativeWheelState()
    private var preciseSettleTask: Task<Void, Never>?
    nonisolated(unsafe) private var eventMonitor: Any?
    private var isScrollbarDragging = false
    private var reportedMotionActive = false
    private lazy var scrollAnimator: PlaybackSubtitleFocusReelPositionAnimator = {
        let animator = PlaybackSubtitleFocusReelPositionAnimator(
            onUpdate: { [weak self] position in
                self?.handleScrollAnimatorTick(position: position)
            },
            onCompletion: { [weak self] in
                self?.completeAnimatedScroll()
            }
        )
        animator.hostView = self
        return animator
    }()

    private func syncExternalScrollAnimatorState() {
        documentView.isDrivenByExternalScrollAnimator =
            scrollAnimator.hasActiveTimer
    }

    private func handleScrollAnimatorTick(position: CGFloat) {
        setFractionalOrdinal(position)
        documentView.stepFocusTransitions(at: ProcessInfo.processInfo.systemUptime)
    }

    override var isFlipped: Bool {
        true
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)

        scrollView.drawsBackground = false
        scrollView.hasHorizontalScroller = false
        scrollView.hasVerticalScroller = false
        scrollView.horizontalScrollElasticity = .none
        scrollView.verticalScrollElasticity = .none
        scrollView.autohidesScrollers = true
        scrollView.documentView = documentView
        addSubview(scrollView)

        documentView.onToggleCollageCueSelection = { [weak self] ordinal in
            self?.onToggleCollageCueSelection(ordinal)
        }
        documentView.onPresentSelectedTextActions = { [weak self] text, ordinal, pointInCue in
            self?.presentSelectedTextActions(
                text: text,
                ordinal: ordinal,
                pointInCue: pointInCue
            )
        }
        documentView.onDismissSelectedTextActions = { [weak self] in
            self?.dismissSelectedTextActions()
        }

        scrollbarView.appearanceMode = .inherited
        scrollbarView.presentationProvider = { [weak self] in
            self?.scrollbarMetrics.presentation
        }
        scrollbarView.allowsInteraction = { [weak self] in
            self?.allowsNativeScrollbarInput() == true
        }
        scrollbarView.onDrag = { [weak self] event in
            self?.handleScrollbarDrag(event)
        }
        scrollbarView.onDragStateChanged = { [weak self] isDragging in
            self?.handleScrollbarDraggingChanged(isDragging)
        }
        addSubview(scrollbarView)
        scrollAnimator.hostView = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    override func layout() {
        super.layout()
        let nextViewportSize = bounds.size
        if isScrollbarDragging,
           lastViewportSize != .zero,
           nextViewportSize != lastViewportSize {
            cancelActiveScrollbarDrag()
        }
        if lastViewportSize != .zero,
           nextViewportSize != lastViewportSize,
           !isMotionActive,
           let selectedOrdinal {
            fractionalOrdinal = CGFloat(selectedOrdinal)
        }
        lastViewportSize = nextViewportSize
        scrollView.frame = bounds
        scrollbarView.frame = bounds
        updateDocumentGeometry()
        if !isMotionActive {
            synchronizeFractionalOrdinalIfIdle()
        }
        updateScrollbarPresentation()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            Self.unregisterContainer(self)
            removeEventMonitor()
            NotificationCenter.default.removeObserver(
                self,
                name: .cueSeekerClearTextSelection,
                object: nil
            )
            dismissSelectedTextActions()
            resetWheelInteraction(requiresNewGesture: true)
        } else {
            Self.registerContainer(self)
            installEventMonitorIfNeeded()
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(appClearTextSelection),
                name: .cueSeekerClearTextSelection,
                object: nil
            )
        }
    }

    /// A menu opening anywhere in the App takes every selection with it, so the
    /// reel drops its own — and the menu hanging off it — when one does.
    @objc private func appClearTextSelection(_ notification: Notification) {
        if let sender = notification.object as? NSView, sender === documentView {
            return
        }
        dismissSelectedTextActions()
    }

    /// Non-empty selected cue text eligible for silent window copy (`Cmd + C` / `Edit -> Copy`).
    var selectedTextForCopy: String? {
        guard isUncoveredForTextCopy else {
            return nil
        }
        return documentView.selectedText
    }

    var canCopySelectedText: Bool {
        selectedTextForCopy != nil
    }

    @discardableResult
    func copySelectedTextToPasteboard(
        _ pasteboard: NSPasteboard = .general
    ) -> Bool {
        guard let text = selectedTextForCopy else {
            return false
        }
        return CueClipboard.copy(text, to: pasteboard)
    }

    static var hasUncoveredSelection: Bool {
        pruneDeadContainers()
        return registeredContainers.contains { $0.value?.canCopySelectedText == true }
    }

    static func canCopySelection(in window: NSWindow?) -> Bool {
        activeContainerForCopy(in: window) != nil
    }

    @discardableResult
    static func copySelection(
        in window: NSWindow?,
        to pasteboard: NSPasteboard = .general
    ) -> Bool {
        guard let container = activeContainerForCopy(in: window) else {
            return false
        }
        return container.copySelectedTextToPasteboard(pasteboard)
    }

    private static func registerContainer(_ container: PlaybackSubtitleFocusReelContainerView) {
        pruneDeadContainers()
        if !registeredContainers.contains(where: { $0.value === container }) {
            registeredContainers.append(WeakReelContainerBox(value: container))
        }
    }

    private static func unregisterContainer(_ container: PlaybackSubtitleFocusReelContainerView) {
        registeredContainers.removeAll { $0.value == nil || $0.value === container }
    }

    private static func pruneDeadContainers() {
        registeredContainers.removeAll { $0.value == nil }
    }

    private static func activeContainerForCopy(
        in window: NSWindow?
    ) -> PlaybackSubtitleFocusReelContainerView? {
        guard let window else {
            return nil
        }
        pruneDeadContainers()
        return registeredContainers
            .compactMap(\.value)
            .filter { $0.window === window && $0.canCopySelectedText }
            .sorted { $0.menuOwner.rawValue > $1.menuOwner.rawValue }
            .first
    }

    private var isVisibleInWindowHierarchy: Bool {
        guard !isHiddenOrHasHiddenAncestor else {
            return false
        }
        var current: NSView? = self
        while let view = current {
            if view.isHidden || view.alphaValue <= 0.001 {
                return false
            }
            current = view.superview
        }
        return true
    }

    private var isUncoveredForTextCopy: Bool {
        guard let window,
              mountedContentAdapter != nil,
              isVisibleInWindowHierarchy,
              !isCoveredByHigherLayer,
              isInteractionEnabled || isSelectedTextMenuOpen
        else {
            return false
        }
        if let interfaceLayers {
            if interfaceLayers.isCovered(menuOwner) {
                return false
            }
            // Allow this reel's own `selectedTextMenu` while blocking if an
            // unrelated menu freezes the layer.
            if interfaceLayers.isFrozen(menuOwner), !isSelectedTextMenuOpen {
                return false
            }
        }
        if let mainWindow = window as? CueSeekerMainWindow {
            if mainWindow.isBehindDialog(self) || mainWindow.dialogSize() != nil {
                return false
            }
            if menuOwner == .workbenchPage, mainWindow.isWorkbenchCovered() {
                return false
            }
        }
        return true
    }

    func update(
        contentAdapter: any PlaybackVirtualReelContentAdapter,
        selectedOrdinal: Int?,
        keyboardNavigationRequest: PlaybackSubtitleFocusKeyboardNavigationRequest?,
        reducesMotion: Bool,
        isInteractionEnabled: Bool,
        cancelsWheelMotion: Bool,
        collageSelectedCueIDs: Set<Int64>? = nil,
        collageCanSelectAnotherCue: Bool = true
    ) {
        isUpdatingFromRepresentable = true
        defer { isUpdatingFromRepresentable = false }
        let snapshot = contentAdapter.snapshot
        if let contentSnapshot,
           contentSnapshot.datasetID == snapshot.datasetID,
           (snapshot.generation < contentSnapshot.generation
               || (snapshot.generation == contentSnapshot.generation
                   && (
                       snapshot.revision < contentSnapshot.revision
                           || (snapshot.revision == contentSnapshot.revision
                               && snapshot != contentSnapshot)
                           || snapshot.totalCount != contentSnapshot.totalCount
                   ))) {
            rejectIncomingContentAdapter(contentAdapter)
            return
        }
        guard snapshot.isValid else {
            rejectIncomingContentAdapter(contentAdapter)
            return
        }
        let previousSnapshot = contentSnapshot
        let changesDataset = previousSnapshot.map {
            !$0.belongsToSameDataset(as: snapshot)
        } ?? false
        let activeTargetOrdinal = activeAnimatedTarget?.targetOrdinal
            ?? preciseGestureStartOrdinal
        let removesActiveTarget = activeTargetOrdinal.map {
            !snapshot.loadedOrdinalRange.contains($0)
        } ?? false
        if changesDataset || removesActiveTarget {
            cancelMotionForContentReplacement()
        }
        if changesDataset {
            contentAdapter.invalidateMeasurements()
            hasInitializedPosition = false
        }
        contentSnapshot = snapshot
        mountedContentAdapter = contentAdapter
        self.totalCount = snapshot.totalCount
        let previousSelectedOrdinal = self.selectedOrdinal
        if let selectedOrdinal, snapshot.totalCount > 0 {
            let resolvedSelectedOrdinal = min(
                max(0, selectedOrdinal),
                snapshot.totalCount - 1
            )
            if snapshot.loadedOrdinalRange.contains(resolvedSelectedOrdinal) {
                self.selectedOrdinal = resolvedSelectedOrdinal
            } else {
                self.selectedOrdinal = nil
            }
        } else {
            self.selectedOrdinal = nil
        }
        loadedOrdinalRange = snapshot.loadedOrdinalRange
        hasCompleteItemCollection = snapshot.isComplete
        self.reducesMotion = reducesMotion
        let wasInteractionEnabled = self.isInteractionEnabled
        self.isInteractionEnabled = isInteractionEnabled
        let wasInitialized = hasInitializedPosition
        let willBeginKeyboardNavigation = validPendingKeyboardNavigationToken(
            for: keyboardNavigationRequest
        ) != nil
        // A keyboard motion already in flight owns the reel: wheel and
        // scrollbar input are gated off, and repeating the cancel would put
        // the highlight back on the committed row mid-motion.
        if cancelsWheelMotion, activeAnimatedTarget?.isKeyboard != true {
            cancelActiveScrollbarDrag()
            resetWheelInteraction(
                requiresNewGesture: true,
                restoresSelectionImmediately: !willBeginKeyboardNavigation
            )
        } else if wasInteractionEnabled, !isInteractionEnabled {
            suspendWheelInputForSuppression()
        }
        documentView.updateContent(contentAdapter)
        documentView.updateCollageSelection(
            selectedCueIDs: collageSelectedCueIDs,
            canSelectAnotherCue: collageCanSelectAnotherCue
        )
        if !hasInitializedPosition,
           let selectedOrdinal = self.selectedOrdinal {
            fractionalOrdinal = CGFloat(selectedOrdinal)
            hasInitializedPosition = true
        } else if previousSelectedOrdinal != self.selectedOrdinal,
                  !isMotionActive,
                  !willBeginKeyboardNavigation,
                  let selectedOrdinal = self.selectedOrdinal {
            fractionalOrdinal = CGFloat(selectedOrdinal)
        }
        fractionalOrdinal = boundedLoadedFractionalOrdinal(fractionalOrdinal)
        updateDocumentGeometry()
        updateScrollbarPresentation()
        if changesDataset || !wasInitialized {
            documentView.setImmediateSelection(self.selectedOrdinal)
        } else if isScrollbarDragging, hasUncommittedScrollbarPreview {
            documentView.updateSelection(currentLayout.nearestOrdinal)
        } else if !isMotionActive, !willBeginKeyboardNavigation {
            documentView.updateSelection(self.selectedOrdinal)
            synchronizeFractionalOrdinalIfIdle()
        }
        handleKeyboardNavigation(
            keyboardNavigationRequest,
            reducesMotion: reducesMotion
        )
    }

    private func rejectIncomingContentAdapter(
        _ contentAdapter: any PlaybackVirtualReelContentAdapter
    ) {
        if let mountedContentAdapter,
           mountedContentAdapter === contentAdapter {
            resetForInvalidContent(contentAdapter)
        } else {
            contentAdapter.invalidate()
        }
    }

    private func resetForInvalidContent(
        _ contentAdapter: any PlaybackVirtualReelContentAdapter
    ) {
        cancelMotionForContentReplacement()
        if let mountedContentAdapter,
           mountedContentAdapter !== contentAdapter {
            contentAdapter.invalidate()
        }
        contentSnapshot = nil
        mountedContentAdapter = nil
        totalCount = 0
        selectedOrdinal = nil
        fractionalOrdinal = 0
        loadedOrdinalRange = 0..<0
        hasCompleteItemCollection = false
        hasInitializedPosition = false
        documentView.invalidate()
        updateDocumentGeometry()
        updateScrollbarPresentation()
    }

    private func cancelMotionForContentReplacement() {
        scrollAnimator.cancel()
        syncExternalScrollAnimatorState()
        cancelPreciseSettle()
        wheelState.reset(requiresNewGesture: true)
        activeAnimatedTarget = nil
        hasUncommittedScrollbarPreview = false
        preciseGestureStartOrdinal = nil
        documentView.setImmediateSelection(selectedOrdinal)
        if isScrollbarDragging {
            isScrollbarDragging = false
            onScrollbarDraggingChanged(false)
        }
        updateScrollbarInteractionAvailability()
        if reportedMotionActive {
            reportedMotionActive = false
            onMotionChanged(false)
        }
    }

    func invalidate() {
        if reportedMotionActive {
            onMotionChanged(false)
        }
        onCommitSelection = { _ in false }
        onToggleCollageCueSelection = { _ in }
        onCopySelectedText = { _ in }
        onSearchSelectedText = { _ in }
        allowsNativeWheelInput = { false }
        allowsNativeScrollbarInput = { false }
        if isScrollbarDragging {
            onScrollbarDraggingChanged(false)
        }
        onScrollbarDraggingChanged = { _ in }
        onMotionChanged = { _ in }
        scrollAnimator.cancel()
        syncExternalScrollAnimatorState()
        cancelPreciseSettle()
        dismissSelectedTextActions(deferred: true)
        removeEventMonitor()
        wheelState.reset()
        activeAnimatedTarget = nil
        hasUncommittedScrollbarPreview = false
        preciseGestureStartOrdinal = nil
        scrollbarView.onDrag = { _ in }
        scrollbarView.onDragStateChanged = nil
        scrollbarView.presentationProvider = { nil }
        scrollbarView.allowsInteraction = { false }
        scrollbarView.isPresented = false
        isScrollbarDragging = false
        lastViewportSize = .zero
        reportedMotionActive = false
        contentSnapshot = nil
        mountedContentAdapter = nil
        selectedOrdinal = nil
        fractionalOrdinal = 0
        loadedOrdinalRange = 0..<0
        totalCount = 0
        hasCompleteItemCollection = false
        hasInitializedPosition = false
        lastHandledKeyboardToken = nil
        lastHandledKeyboardSequence = 0
        isInteractionEnabled = false
        documentView.invalidate()
        scrollView.documentView = nil
    }

    private func presentSelectedTextActions(
        text: String,
        ordinal: Int,
        pointInCue: CGPoint
    ) {
        guard let selectedTextMenuController else {
            return
        }
        // The Scrollbar is outside the menu, so it stops answering the pointer
        // for as long as the menu is up.
        scrollbarView.isInteractionFrozen = true

        let id = UUID()
        activeSelectedTextMenuID = id
        selectedTextMenuController.syncOpen(
            container: self,
            presentation: PlaybackSelectedTextMenuPresentation(
                id: id,
                text: text,
                ordinal: ordinal,
                pointInCue: pointInCue
            )
        )
    }

    /// Where the menu hangs off, in this view's coordinates, as the reel lays
    /// its cues out now.
    private func selectedTextAnchor(
        ordinal: Int,
        pointInCue: CGPoint
    ) -> CGPoint? {
        guard let cueOrigin = documentView.cueContentOrigin(at: ordinal) else {
            return nil
        }
        return convert(
            CGPoint(
                x: cueOrigin.x + pointInCue.x,
                y: cueOrigin.y + pointInCue.y
            ),
            from: documentView
        )
    }

    /// Live window-coordinate anchor point for rigid scroll/relayout translation.
    func selectedTextAnchorWindowRect(
        ordinal: Int,
        pointInCue: CGPoint
    ) -> CGRect? {
        guard window != nil,
              let localPoint = selectedTextAnchor(ordinal: ordinal, pointInCue: pointInCue)
        else {
            return nil
        }
        return CGRect(origin: convert(localPoint, to: nil), size: .zero)
    }

    /// Pure translation, run whenever the reel moves. The side was chosen when
    /// the menu opened and is never revisited. A cue carried outside the
    /// laid-out window leaves the menu where it last was, on its way out.
    private func repositionSelectedTextMenu() {
        guard isSelectedTextMenuOpen else {
            return
        }
        if isUpdatingFromRepresentable {
            Task { @MainActor [weak self] in
                guard let self, self.isSelectedTextMenuOpen else { return }
                self.selectedTextMenuController?.bumpAnchorRevision()
            }
        } else {
            selectedTextMenuController?.bumpAnchorRevision()
        }
    }

    /// Closes the menu and takes the selection it hangs off with it.
    private func dismissSelectedTextActions(deferred: Bool = false) {
        let previousID = clearSelectedTextMenuState()
        guard let previousID else { return }
        if deferred {
            Task { @MainActor [weak self] in
                self?.selectedTextMenuController?.clear(id: previousID)
            }
        } else {
            selectedTextMenuController?.clear(id: previousID)
        }
    }

    func handleSelectedTextMenuDismissedFromHost() {
        _ = clearSelectedTextMenuState()
    }

    private func clearSelectedTextMenuState() -> UUID? {
        let previousID = activeSelectedTextMenuID
        activeSelectedTextMenuID = nil
        scrollbarView.isInteractionFrozen = false
        documentView.discardTextSelection()
        return previousID
    }

    func activateSelectedTextAction(
        at position: Int,
        presentation: PlaybackSelectedTextMenuPresentation
    ) {
        switch position {
        case 0:
            DebugInteractionLatencyProbe.measureMenuItemAction(
                menuID: "selected_text_menu",
                item: "copy_selected_text"
            ) {
                dismissSelectedTextActions()
                onCopySelectedText(presentation.text)
            }
        case 1:
            DebugInteractionLatencyProbe.measureMenuItemAction(
                menuID: "selected_text_menu",
                item: "search_selected_text"
            ) {
                dismissSelectedTextActions()
                onSearchSelectedText(presentation.text)
            }
        default:
            break
        }
    }

    private func updateDocumentGeometry() {
        let layout = PlaybackSubtitleFocusVirtualReelLayout(
            viewportSize: scrollView.contentSize,
            totalCount: totalCount,
            loadedOrdinalRange: loadedOrdinalRange,
            fractionalOrdinal: fractionalOrdinal,
            usesFullWidth: documentView.isEditingCollage
        )
        documentView.updateLocalLayout(layout)
        if documentView.frame.size != layout.viewportSize {
            documentView.frame = CGRect(origin: .zero, size: layout.viewportSize)
        }
        if scrollView.contentView.bounds.origin != .zero {
            scrollView.contentView.scroll(to: .zero)
        }
        repositionSelectedTextMenu()
    }

    private func synchronizeFractionalOrdinalIfIdle() {
        guard !isMotionActive,
              let selectedOrdinal
        else {
            return
        }
        setFractionalOrdinal(CGFloat(selectedOrdinal))
    }

    private var currentLayout: PlaybackSubtitleFocusVirtualReelLayout {
        PlaybackSubtitleFocusVirtualReelLayout(
            viewportSize: scrollView.contentSize,
            totalCount: totalCount,
            loadedOrdinalRange: loadedOrdinalRange,
            fractionalOrdinal: fractionalOrdinal,
            usesFullWidth: documentView.isEditingCollage
        )
    }

    private var scrollbarMetrics: PlaybackSubtitleFocusNativeScrollbarMetrics {
        PlaybackSubtitleFocusNativeScrollbarMetrics(
            totalCount: totalCount,
            fractionalOrdinal: fractionalOrdinal,
            visibleCueCapacity: documentView.visibleCueCenterCapacity
        )
    }

    private func updateScrollbarPresentation() {
        scrollbarView.isPresented = scrollbarMetrics.presentation.vertical != nil
        updateScrollbarInteractionAvailability()
        scrollbarView.scrollbarMetricsDidChange()
    }

    private func updateScrollbarInteractionAvailability() {
        scrollbarView.acceptsInteraction = isInteractionEnabled
            && hasCompleteItemCollection
            && selectedOrdinal != nil
            && activeAnimatedTarget == nil
            && preciseGestureStartOrdinal == nil
    }

    private func cancelActiveScrollbarDrag() {
        guard isScrollbarDragging else {
            return
        }
        let restoresPresentation = scrollbarMetrics.presentation.vertical != nil
        scrollbarView.isPresented = false
        if isScrollbarDragging {
            handleScrollbarDrag(TableScrollbarDragEvent(
                axis: .vertical,
                phase: .cancelled,
                positionFraction: scrollbarMetrics.presentation.vertical?
                    .positionFraction ?? 0
            ))
            handleScrollbarDraggingChanged(false)
        }
        scrollbarView.isPresented = restoresPresentation
    }

    private func setFractionalOrdinal(
        _ position: CGFloat,
        refreshesScrollbar: Bool = true
    ) {
        let boundedPosition = boundedLoadedFractionalOrdinal(position)
        guard abs(fractionalOrdinal - boundedPosition) > 0.000_001 else {
            if refreshesScrollbar {
                scrollbarView.scrollbarMetricsDidChange()
            }
            return
        }
        fractionalOrdinal = boundedPosition
        updateDocumentGeometry()
        if refreshesScrollbar {
            scrollbarView.scrollbarMetricsDidChange()
        }
    }

    private func validPendingKeyboardNavigationToken(
        for request: PlaybackSubtitleFocusKeyboardNavigationRequest?
    ) -> ContentToken? {
        guard let request,
              let contentSnapshot,
              AnyHashable(request.contentDatasetID) == contentSnapshot.datasetID,
              request.contentGeneration == contentSnapshot.generation,
              request.targetOrdinal >= 0,
              request.targetOrdinal < totalCount,
              loadedOrdinalRange.contains(request.targetOrdinal)
        else {
            return nil
        }
        let token = ContentToken(
            datasetID: contentSnapshot.datasetID,
            generation: request.contentGeneration
        )
        let lastSequence = lastHandledKeyboardToken == token
            ? lastHandledKeyboardSequence
            : 0
        guard request.sequence > lastSequence else {
            return nil
        }
        return token
    }

    private func handleKeyboardNavigation(
        _ request: PlaybackSubtitleFocusKeyboardNavigationRequest?,
        reducesMotion: Bool
    ) {
        guard let request,
              let snapshot = contentSnapshot,
              let token = validPendingKeyboardNavigationToken(for: request)
        else {
            return
        }
        lastHandledKeyboardToken = token
        lastHandledKeyboardSequence = request.sequence
        cancelPreciseSettle()
        wheelState.finishPreciseGesture()
        preciseGestureStartOrdinal = nil
        startAnimatedScroll(
            to: .keyboard(
                request: request,
                contentGeneration: snapshot.generation
            ),
            beginsNavigationSelection: true
        )
    }

    private func startAnimatedScroll(
        to target: AnimatedScrollTarget,
        beginsNavigationSelection: Bool
    ) {
        activeAnimatedTarget = target
        if beginsNavigationSelection {
            documentView.beginNavigationSelection(
                target.targetOrdinal,
                reducesMotion: reducesMotion
            )
        } else {
            documentView.updateSelection(target.targetOrdinal)
        }
        updateMotionGatingAndNotify()
        scrollAnimator.retarget(
            from: fractionalOrdinal,
            to: CGFloat(target.targetOrdinal),
            duration: PlaybackSubtitleFocusMetrics
                .resolvedReelTransitionDuration(reducesMotion: reducesMotion)
        )
        syncExternalScrollAnimatorState()
    }

    private func completeAnimatedScroll() {
        syncExternalScrollAnimatorState()
        guard let activeTarget = activeAnimatedTarget,
              activeTarget.contentGeneration == contentSnapshot?.generation
        else {
            activeAnimatedTarget = nil
            updateMotionGatingAndNotify()
            return
        }
        let targetOrdinal = activeTarget.targetOrdinal
        let didCommit = selectionCommit(for: targetOrdinal).map(
            onCommitSelection
        ) ?? false
        activeAnimatedTarget = nil
        if didCommit {
            selectedOrdinal = targetOrdinal
        } else if selectedOrdinal != nil {
            documentView.setImmediateSelection(selectedOrdinal)
        } else {
            restoreSelectedSelection()
        }
        updateMotionGatingAndNotify()
        if !didCommit, selectedOrdinal != nil {
            synchronizeFractionalOrdinalIfIdle()
        }
    }

    func handleScrollbarDraggingChanged(_ isDragging: Bool) {
        guard isScrollbarDragging != isDragging else {
            return
        }
        if isDragging {
            guard scrollbarView.acceptsInteraction else {
                return
            }
            guard allowsNativeScrollbarInput() else {
                return
            }
            resetWheelInteraction(requiresNewGesture: true)
            hasUncommittedScrollbarPreview = false
            isScrollbarDragging = true
            onScrollbarDraggingChanged(true)
            updateMotionGatingAndNotify()
        } else {
            isScrollbarDragging = false
            onScrollbarDraggingChanged(false)
            if hasUncommittedScrollbarPreview {
                restoreSelectedSelection()
            }
            updateMotionGatingAndNotify()
            scrollbarView.scrollbarMetricsDidChange()
        }
    }

    func handleScrollbarDrag(_ event: TableScrollbarDragEvent) {
        guard event.axis == .vertical,
              hasCompleteItemCollection,
              isScrollbarDragging
        else {
            return
        }

        switch event.phase {
        case .began:
            break
        case .changed:
            if applyScrollbarPositionFraction(
                event.positionFraction,
                refreshesScrollbar: false
            ) {
                hasUncommittedScrollbarPreview = true
            }
        case .ended:
            hasUncommittedScrollbarPreview = false
            if applyScrollbarPositionFraction(
                event.positionFraction,
                refreshesScrollbar: true
            ) {
                settleScrollbarDrag()
            }
        case .cancelled:
            if activeAnimatedTarget?.isKeyboard != true {
                scrollAnimator.cancel()
                syncExternalScrollAnimatorState()
                activeAnimatedTarget = nil
            }
            restoreSelectedSelection()
            updateMotionGatingAndNotify()
        }
    }

    private func applyScrollbarPositionFraction(
        _ positionFraction: CGFloat,
        refreshesScrollbar: Bool
    ) -> Bool {
        let metrics = scrollbarMetrics
        let position = metrics.fractionalOrdinal(for: positionFraction)
        let targetOrdinal = min(
            max(0, Int(position.rounded())),
            max(0, totalCount - 1)
        )
        guard loadedOrdinalRange.contains(targetOrdinal) else {
            return false
        }
        let previousFractionalOrdinal = fractionalOrdinal
        setFractionalOrdinal(position, refreshesScrollbar: refreshesScrollbar)
        let didMove = abs(fractionalOrdinal - previousFractionalOrdinal) > 0.000_001
        if didMove {
            documentView.beginNavigationSelection(
                currentLayout.nearestOrdinal,
                reducesMotion: reducesMotion
            )
        } else {
            documentView.updateSelection(currentLayout.nearestOrdinal)
        }
        return true
    }

    private func restoreSelectedSelection() {
        hasUncommittedScrollbarPreview = false
        guard let targetOrdinal = selectedOrdinal,
              loadedOrdinalRange.contains(targetOrdinal)
        else {
            selectedOrdinal = nil
            documentView.setImmediateSelection(nil)
            updateScrollbarPresentation()
            return
        }
        fractionalOrdinal = CGFloat(targetOrdinal)
        hasInitializedPosition = true
        documentView.setImmediateSelection(targetOrdinal)
        updateDocumentGeometry()
        updateScrollbarPresentation()
    }

    private func settleScrollbarDrag() {
        guard let snapshot = contentSnapshot else {
            return
        }
        let targetOrdinal = currentLayout.nearestOrdinal
        startAnimatedScroll(
            to: .nativeSelection(
                targetOrdinal: targetOrdinal,
                contentGeneration: snapshot.generation
            ),
            beginsNavigationSelection: false
        )
    }

    private func installEventMonitorIfNeeded() {
        guard eventMonitor == nil else {
            return
        }
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) {
            [weak self] event in
            guard let self,
                  let window = self.window,
                  event.window === window
            else {
                return event
            }
            let point = self.convert(event.locationInWindow, from: nil)
            let isInside = self.bounds.contains(point)
            // An open menu hands the wheel to the menu gate, which bans
            // scrolling for the whole window and leaves the menu its own. The
            // reel must not spend the wheel first: this monitor was installed
            // before the gate's, so it sees the event first. Every menu the
            // gate holds counts, not only this reel's own: the footer's
            // `Save to Excerpt` menu is opened by another surface, and a reel
            // that recognised only its own selected-text menu went on scrolling
            // under it. A menu the gate reports as covered bans nothing — the
            // surface above it decides.
            if self.interfaceLayers?.menuGate.bansScrolling == true {
                return event
            }
            guard self.allowsNativeWheelInput() else {
                if self.isWheelMotionActive {
                    self.suspendWheelInputForSuppression()
                    return nil
                }
                // A reel that is not taking wheel input must not swallow it
                // either. Its rectangle still covers whatever is stacked on
                // top, so swallowing here would starve the overlay above it;
                // passing the event on lets that surface's own monitor take it.
                return event
            }
            let sample = PlaybackSubtitleFocusScrollSample(
                deltaY: event.scrollingDeltaY,
                isPrecise: event.hasPreciseScrollingDeltas,
                phase: Self.scrollPhase(from: event.phase),
                momentumPhase: Self.scrollPhase(from: event.momentumPhase),
                isInside: isInside
            )
            let output = self.wheelState.consume(
                sample,
                isEnabled: self.isInteractionEnabled
            )
            guard output.shouldConsume else {
                return event
            }
            PointerHoverScrollState.shared.noteScrolled()
            self.handleWheelOutput(output)
            return nil
        }
    }

    private func removeEventMonitor() {
        guard let eventMonitor else {
            return
        }
        NSEvent.removeMonitor(eventMonitor)
        self.eventMonitor = nil
    }

    private func handleWheelOutput(
        _ output: PlaybackSubtitleFocusNativeWheelOutput
    ) {
        switch output.mode {
        case .none:
            break
        case .discrete(let direction, let stepCount):
            handleDiscreteWheel(direction: direction, stepCount: stepCount)
        case .precise(let deltaY, let beginsGesture):
            handlePreciseWheel(deltaY: deltaY, beginsGesture: beginsGesture)
        }

        switch output.settleDirective {
        case .none:
            break
        case .cancel:
            cancelPreciseSettle()
        case .debounce:
            schedulePreciseSettle()
        case .immediate:
            settlePreciseWheel()
        }
    }

    private func handleDiscreteWheel(
        direction: SubtitleFocusNavigationDirection,
        stepCount: Int
    ) {
        cancelPreciseSettle()
        wheelState.finishPreciseGesture()
        guard let snapshot = contentSnapshot,
              let startOrdinal = activeAnimatedTarget?.targetOrdinal ?? selectedOrdinal
        else {
            return
        }
        let delta = direction == .backward ? -stepCount : stepCount
        let targetOrdinal = min(
            max(0, startOrdinal + delta),
            max(0, totalCount - 1)
        )
        guard targetOrdinal != startOrdinal,
              loadedOrdinalRange.contains(targetOrdinal)
        else {
            return
        }

        preciseGestureStartOrdinal = nil
        startAnimatedScroll(
            to: .nativeSelection(
                targetOrdinal: targetOrdinal,
                contentGeneration: snapshot.generation
            ),
            beginsNavigationSelection: true
        )
    }

    private func handlePreciseWheel(
        deltaY: CGFloat,
        beginsGesture: Bool
    ) {
        guard selectedOrdinal != nil,
              totalCount > 0,
              !loadedOrdinalRange.isEmpty
        else {
            return
        }
        if beginsGesture || preciseGestureStartOrdinal == nil {
            cancelPreciseSettle()
            scrollAnimator.cancel()
            syncExternalScrollAnimatorState()
            activeAnimatedTarget = nil
            preciseGestureStartOrdinal = currentLayout.nearestOrdinal
        }

        let previousFractionalOrdinal = fractionalOrdinal
        let position = documentView.fractionalOrdinal(
            afterMovingBy: -deltaY,
            from: fractionalOrdinal
        )
        setFractionalOrdinal(position)
        let didMove = abs(fractionalOrdinal - previousFractionalOrdinal) > 0.000_001
        if didMove {
            documentView.beginNavigationSelection(
                currentLayout.nearestOrdinal,
                reducesMotion: reducesMotion
            )
        } else {
            documentView.updateSelection(currentLayout.nearestOrdinal)
        }
        updateMotionGatingAndNotify()
    }

    private func schedulePreciseSettle() {
        preciseSettleTask?.cancel()
        let generation = contentSnapshot?.generation
        preciseSettleTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 80_000_000)
            guard let self,
                  !Task.isCancelled,
                  self.contentSnapshot?.generation == generation
            else {
                return
            }
            self.preciseSettleTask = nil
            self.settlePreciseWheel()
        }
    }

    private func cancelPreciseSettle() {
        preciseSettleTask?.cancel()
        preciseSettleTask = nil
    }

    private func settlePreciseWheel() {
        cancelPreciseSettle()
        wheelState.finishPreciseGesture()
        guard selectedOrdinal != nil,
              !loadedOrdinalRange.isEmpty,
              preciseGestureStartOrdinal != nil,
              let snapshot = contentSnapshot
        else {
            return
        }

        let targetOrdinal = currentLayout.nearestOrdinal
        preciseGestureStartOrdinal = nil
        startAnimatedScroll(
            to: .nativeSelection(
                targetOrdinal: targetOrdinal,
                contentGeneration: snapshot.generation
            ),
            beginsNavigationSelection: false
        )
    }

    private func resetWheelInteraction(
        requiresNewGesture: Bool,
        restoresSelectionImmediately: Bool = true
    ) {
        cancelPreciseSettle()
        wheelState.reset(requiresNewGesture: requiresNewGesture)
        if activeAnimatedTarget?.isKeyboard != true {
            scrollAnimator.cancel()
            syncExternalScrollAnimatorState()
            activeAnimatedTarget = nil
        }
        preciseGestureStartOrdinal = nil
        if restoresSelectionImmediately {
            documentView.setImmediateSelection(selectedOrdinal)
        }
        updateMotionGatingAndNotify()
        if restoresSelectionImmediately {
            synchronizeFractionalOrdinalIfIdle()
        }
    }

    private func suspendWheelInputForSuppression() {
        cancelPreciseSettle()
        wheelState.reset(requiresNewGesture: true)
        if preciseGestureStartOrdinal != nil {
            settlePreciseWheel()
        }
    }

    private func selectionCommit(
        for ordinal: Int
    ) -> PlaybackVirtualReelSelectionCommit? {
        guard let contentSnapshot,
              contentSnapshot.loadedOrdinalRange.contains(ordinal)
        else {
            return nil
        }
        return PlaybackVirtualReelSelectionCommit(
            datasetID: contentSnapshot.datasetID,
            generation: contentSnapshot.generation,
            ordinal: ordinal
        )
    }

    private func boundedLoadedFractionalOrdinal(_ ordinal: CGFloat) -> CGFloat {
        PlaybackSubtitleFocusVirtualReelLayout.clampedFractionalOrdinal(
            ordinal,
            to: loadedOrdinalRange
        )
    }

    private static func scrollPhase(
        from phase: NSEvent.Phase
    ) -> PlaybackSubtitleFocusScrollSample.Phase {
        if phase.contains(.began) {
            return .began
        }
        if phase.contains(.changed)
            || phase.contains(.mayBegin)
            || phase.contains(.stationary) {
            return .changed
        }
        if phase.contains(.ended) {
            return .ended
        }
        if phase.contains(.cancelled) {
            return .cancelled
        }
        return .none
    }

    private var isWheelMotionActive: Bool {
        preciseGestureStartOrdinal != nil
            || activeAnimatedTarget?.isKeyboard == false
    }

    private var isMotionActive: Bool {
        activeAnimatedTarget != nil
            || preciseGestureStartOrdinal != nil
            || isScrollbarDragging
            || scrollAnimator.isRunning
    }

    private func updateMotionGatingAndNotify() {
        updateScrollbarInteractionAvailability()
        let isActive = isMotionActive
        guard reportedMotionActive != isActive else {
            return
        }
        reportedMotionActive = isActive
        onMotionChanged(isActive)
    }
}

private final class PlaybackSubtitleFocusNativeScrollView: NSScrollView {
    override func scrollWheel(with event: NSEvent) {
        nextResponder?.scrollWheel(with: event)
    }
}

private final class PlaybackSubtitleFocusNativeScrollbarView:
    TableScrollbarOverlayView
{
    var allowsInteraction: () -> Bool = { false }
    var acceptsInteraction = false

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard acceptsInteraction, allowsInteraction() else {
            return nil
        }
        return super.hitTest(point)
    }
}
