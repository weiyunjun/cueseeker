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
            videoDuration: Double? = nil,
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

    @ObservedObject private var localizationObserver = AppLocalizationRevisionStore.shared
    @StateObject private var selectedTextMenuController = PlaybackSelectedTextMenuHostController()

    var body: some View {
        let _ = localizationObserver.revision
        PlaybackSubtitleFocusReelNSView(
            parent: self,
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
                    measureSize: { maximumHeight, _ in
                        WorkbenchCardMenuPopover.panelSize(
                            for: Self.selectedTextMenuItems(
                                presentation: presentation,
                                container: container
                            ),
                            minWidth: 0,
                            maximumHeight: maximumHeight
                        )
                    },
                    onActivate: { position in
                        container?.activateSelectedTextAction(at: position, presentation: presentation)
                    },
                    onDismiss: { [weak container] in
                        container?.handleSelectedTextMenuDismissedFromHost()
                    }
                )
            },
            content: { presentation, layout, highlight, dismiss in
                let container = selectedTextMenuController.container
                WorkbenchCardMenuPopover(
                    items: Self.selectedTextMenuItems(
                        presentation: presentation,
                        container: container
                    ),
                    highlight: highlight,
                    maximumHeight: layout.maximumHeight,
                    minWidth: 0,
                    onDismiss: dismiss
                )
            }
        )
    }

    private static func selectedTextMenuItems(
        presentation: PlaybackSelectedTextMenuPresentation,
        container: PlaybackSubtitleFocusReelContainerView?
    ) -> [WorkbenchCardMenuItem] {
        [
            WorkbenchCardMenuItem(
                title: L("playback.copy_selected_text"),
                icon: .copy
            ) {
                container?.activateSelectedTextAction(at: 0, presentation: presentation)
            },
            WorkbenchCardMenuItem(
                title: L("playback.search_selected_text"),
                icon: .magnifyingGlass
            ) {
                container?.activateSelectedTextAction(at: 1, presentation: presentation)
            },
        ]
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
                let videoDuration,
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
                    videoDuration: videoDuration,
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

    let parent: PlaybackSubtitleFocusReelRepresentable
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
        let adapter = coordinator.resolvedAdapter(for: parent.source)
        view.selectedTextMenuController = selectedTextMenuController
        view.onCommitSelection = parent.onCommitSelection
        view.onToggleCollageCueSelection = parent.onToggleCollageCueSelection
        view.onCopySelectedText = parent.onCopySelectedText
        view.onSearchSelectedText = parent.onSearchSelectedText
        view.allowsNativeWheelInput = parent.allowsNativeWheelInput
        view.allowsNativeScrollbarInput = parent.allowsNativeScrollbarInput
        view.onScrollbarDraggingChanged = parent.onScrollbarDraggingChanged
        view.onMotionChanged = parent.onMotionChanged
        view.interfaceLayers = parent.interfaceLayers
        view.menuOwner = parent.menuOwner
        view.update(
            contentAdapter: adapter,
            selectedOrdinal: parent.selectedOrdinal,
            keyboardNavigationRequest: parent.keyboardNavigationRequest,
            reducesMotion: parent.reducesMotion,
            isInteractionEnabled: parent.isInteractionEnabled,
            cancelsWheelMotion: parent.cancelsWheelMotion,
            collageSelectedCueIDs: parent.collageSelectedCueIDs,
            collageCanSelectAnotherCue: parent.collageCanSelectAnotherCue
        )
    }
}

// MARK: - Window Copy & Selected Text Menu Anchoring

extension PlaybackSubtitleFocusReelContainerView {
    static func clearTextSelection(
        in window: NSWindow?,
        minLayer: InterfaceLayer? = nil,
        maxLayer: InterfaceLayer? = nil,
        exceptDocument: PlaybackSubtitleFocusReelDocumentView? = nil
    ) {
        guard let window else { return }
        pruneDeadContainers()
        for box in registeredContainers {
            guard let container = box.value,
                  container.window === window
            else {
                continue
            }
            if let minLayer, container.menuOwner < minLayer {
                continue
            }
            if let maxLayer, container.menuOwner > maxLayer {
                continue
            }
            if let exceptDocument, container.documentView === exceptDocument {
                continue
            }
            container.dismissSelectedTextActions()
        }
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

    static func registerContainer(_ container: PlaybackSubtitleFocusReelContainerView) {
        pruneDeadContainers()
        if !registeredContainers.contains(where: { $0.value === container }) {
            registeredContainers.append(WeakReelContainerBox(value: container))
        }
    }

    static func unregisterContainer(_ container: PlaybackSubtitleFocusReelContainerView) {
        registeredContainers.removeAll { $0.value == nil || $0.value === container }
    }

    static func mountedContainer(
        datasetID: AnyHashable,
        generation: UInt64,
        menuOwner: InterfaceLayer
    ) -> PlaybackSubtitleFocusReelContainerView? {
        pruneDeadContainers()
        return registeredContainers.compactMap(\.value).first {
            $0.window != nil && $0.menuOwner == menuOwner && $0.isVisibleInWindowHierarchy
                && $0.matchesMountedDataset(datasetID: datasetID, generation: generation)
        }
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
              isInteractionEnabled || isSelectedTextMenuOpen
        else {
            return false
        }
        if let resolvedLayers = interfaceLayers ?? (window as? CueSeekerWindow)?.interfaceLayers {
            if menuOwner == .workbenchPage, resolvedLayers.isOpen(.playbackPage) {
                return false
            }
            if menuOwner == .playbackPage, resolvedLayers.isOpen(.playbackOverlay) {
                return false
            }
        }
        return true
    }

    func presentSelectedTextActions(
        text: String,
        ordinal: Int,
        pointInCue: CGPoint
    ) {
        guard let selectedTextMenuController else {
            return
        }
        // The Scrollbar is outside the menu, so it stops answering the pointer
        // for as long as the menu is up.
        isScrollbarInteractionFrozen = true

        selectedTextMenuController.syncOpen(
            container: self,
            presentation: PlaybackSelectedTextMenuPresentation(
                id: UUID(),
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
    func repositionSelectedTextMenu() {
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
    func dismissSelectedTextActions(deferred: Bool = false) {
        if deferred {
            let previousID = selectedTextMenuController?.presentation?.id
            isScrollbarInteractionFrozen = false
            documentView.discardTextSelection()
            if let previousID {
                Task { @MainActor [weak self] in
                    self?.selectedTextMenuController?.clear(id: previousID)
                }
            }
        } else {
            clearSelectedTextMenuState()
        }
    }

    func handleSelectedTextMenuDismissedFromHost() {
        clearSelectedTextMenuState()
    }

    private func clearSelectedTextMenuState() {
        isScrollbarInteractionFrozen = false
        documentView.discardTextSelection()
        selectedTextMenuController?.presentation = nil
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
}
