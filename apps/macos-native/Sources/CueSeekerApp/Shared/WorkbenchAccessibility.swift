import AppKit
import CueSeekerCore
import CueSeekerPlayback
import SwiftUI

enum SchemaWorkbenchSelectionActionID: String, Hashable {
    case exportToAnki = "anki"
    case copyDeepLinks = "copy-deep-links"
    case copyTable = "copy-table"
    case saveToExcerpt = "save-to-excerpt"
    case moveTo = "move-to"
    case duplicateTo = "duplicate-to"
    case removeExcerpt = "remove-excerpt"
    case delete = "delete"
}

enum WorkbenchDialogAccessibilityID: String, Equatable, Hashable {
    case editCover = "editCover"
    case excerptListEditor = "excerptListEditor"
    case rename = "rename"
    case webdav = "webdav"
    case smb = "smb"
    case ftp = "ftp"
    case nfs = "nfs"
    case ankiExport = "ankiExport"
    case filter = "filter"
    case confirmation = "confirmation"
    case settingsConfirmation = "settingsConfirmation"
    case fileDetail = "fileDetail"
    case taskPanel = "taskPanel"
    case taskDetail = "taskDetail"
}

enum AccessibilityWindowDomain: Hashable { case mainDialog, settings }

enum AccessibilityScope: Hashable {
    case settingsPage
    case settingsColorPopover(SettingsSubtitleCategory.ColorFieldID)
    case dialog(WorkbenchDialogAccessibilityID)

    var windowDomain: AccessibilityWindowDomain {
        switch self {
        case .settingsPage, .settingsColorPopover, .dialog(.settingsConfirmation): .settings
        case .dialog: .mainDialog
        }
    }
}

struct ScopedTextInputKey: Hashable {
    let scope: AccessibilityScope
    let nodeID: String
}

typealias SettingsAccessibilityFocusState = ScopedTextInputKey

enum AccessibilityNodeID {
    static let dialogClose = "dialog.close"
    static let settingsAboutUpdateAction = "settings.about.updateAction"
    static let remoteAddress = "remote.address"
    static let remotePort = "remote.port"
    static let remoteUsername = "remote.username"
    static let remotePassword = "remote.password"
    static let ankiFileName = "anki.fileName"
    static let ankiLocation = "anki.location"
    static let renameNewName = "rename.newName"
    static func remoteFolderCard(_ itemID: String) -> String { "remote.folder.card.\(itemID)" }
    static func remoteFolderEnter(_ itemID: String) -> String { "remote.folder.enter.\(itemID)" }
    static func taskCardAction(_ cardID: String) -> String { "task.card.action.\(cardID)" }

    static func remoteFolderItemID(from nodeID: String) -> String? {
        for prefix in ["remote.folder.card.", "remote.folder.enter."] where nodeID.hasPrefix(prefix) {
            return String(nodeID.dropFirst(prefix.count))
        }
        return nil
    }

    static func taskCardID(from nodeID: String) -> String? {
        nodeID.hasPrefix("task.card.action.") ? String(nodeID.dropFirst("task.card.action.".count)) : nil
    }
}

enum AccessibilityGeometryPayload: Equatable { case node(String), range([String]) }

struct AccessibilityGeometryItem: Equatable {
    let payload: AccessibilityGeometryPayload
    let section: Int
    let containerID: ObjectIdentifier?
    let containerFrame: CGRect?
    let group: Int
    let frame: CGRect
    let subOrder: Int
}

enum WorkbenchAccessibilityTarget: Hashable {
    // Topbar (L-01.2)
    case topbarSidebarToggle
    case topbarBackButton
    case topbarForwardButton
    case topbarRecentSegment(WorkbenchRecentSection)
    case topbarTaskButton
    case topbarSettingsButton

    // Sidebar (L-01.1)
    case sidebarItem(WorkbenchPanelMode)

    // Cover Summary Card (Library Detail & Excerpt Detail)
    case coverSummaryPrimaryButton
    case coverSummaryEditCoverButton
    case coverSummaryMoreButton

    // Toolbar (Library Overview, Excerpt Overview, Search & Excerpt Detail)
    case toolbarSearchField
    case toolbarSearchClearButton
    case toolbarFilterButton
    case toolbarSortButton
    case excerptNewListButton
    case toolbarExitSelectButton
    case toolbarSelectionAction(SchemaWorkbenchSelectionActionID)

    // Subtitle Table (Search & Excerpt Detail)
    case tableHeaderCheckbox
    case tableRowCheckbox(Int)
    case tableRowCueText(Int)
    case tableRowActionButton(Int)

    // Card Grids (Recent, Library Overview & Detail, Excerpt Overview)
    case mediaCard(String)
    case mediaCardActionButton(String)

    // No-Folder Onboarding & File Page (Level 1 / 2 / 3)
    case noFolderGoToFileButton
    case fileAddFolderButton
    case fileIndexNowButton
    case fileStatusIndicatorText
    case fileBreadcrumb(String)
    case fileCard(String)
    case fileCardActionButton(String)
    case fileRowActionButton(String)

    var mediaCardID: String? {
        switch self {
        case .mediaCard(let id), .mediaCardActionButton(let id):
            return id
        default:
            return nil
        }
    }

    var isTableTarget: Bool {
        switch self {
        case .tableHeaderCheckbox, .tableRowCheckbox, .tableRowCueText, .tableRowActionButton:
            return true
        default:
            return false
        }
    }

    var tableRowIndex: Int? {
        switch self {
        case .tableRowCheckbox(let row), .tableRowCueText(let row), .tableRowActionButton(let row):
            return row
        default:
            return nil
        }
    }
}

enum PlaybackAccessibilitySurface: Equatable, Hashable {
    case playerStage
    case playbackOverlay
    case commandPanel(PlaybackCommandPanelPage)
}

enum PlaybackAccessibilityTarget: Equatable, Hashable {
    // L-07 Player Stage - Topbar (L-07.1)
    case playerReturn
    case playerCommandPanel
    case playerTask
    case playerSettings

    // L-07 Player Stage - Cue Queue Control Bar (L-07.2)
    case playerAutoPause
    case playerAutoSwitch
    case playerAutoSwitchGapDecrease
    case playerAutoSwitchGapIncrease

    // L-07 Player Stage - Bottom Control Bar (L-07.2)
    case playerPlayPause
    case playerPrevious
    case playerNext
    case playerMute
    case playerPlaybackOverlay
    case playerRepeat
    case playerCopyScreenshot
    case playerSubtitlesMenu
    case playerSpeedMenu
    case playerMoreMenu
    case playerFullscreen

    // L-08 Playback Overlay - Topbar (L-08.1)
    case overlayReturn
    case overlayTab(PlaybackOverlayModule)
    case overlayCommandPanel
    case overlayTask
    case overlaySettings

    // L-08 Playback Overlay - Video Playlist Content (L-08.2)
    case overlayVideoCard(String)
    case overlayVideoCardActionButton(String)

    // L-08 Playback Overlay - Bottom Bar (L-08.3)
    case overlayFooterAction(PlaybackCueFooterActionID)

    // L-09 Command Panel - Root (L-09.1)
    case commandPanelSearchField
    case commandPanelSearchClearButton
    case commandPanelRootOption(Int)

    // L-09 Command Panel - Secondary Header (L-09.2)
    case commandPanelBackButton
    case commandPanelFilterButton
    case commandPanelSortButton

    // L-09 Command Panel - Recent Videos / Excerpt Lists Grid (L-09.2)
    case commandPanelGoToFileButton
    case commandPanelRecentCard(String)
    case commandPanelRecentCardActionButton(String)

    // L-09 Command Panel - Footer (L-09.1 / L-09.2 / L-09.3)
    case commandPanelFooterAction(PlaybackCueFooterActionID)

    var isPlayerStageTarget: Bool {
        switch self {
        case .playerReturn,
             .playerCommandPanel,
             .playerTask,
             .playerSettings,
             .playerAutoPause,
             .playerAutoSwitch,
             .playerAutoSwitchGapDecrease,
             .playerAutoSwitchGapIncrease,
             .playerPlayPause,
             .playerPrevious,
             .playerNext,
             .playerMute,
             .playerPlaybackOverlay,
             .playerRepeat,
             .playerCopyScreenshot,
             .playerSubtitlesMenu,
             .playerSpeedMenu,
             .playerMoreMenu,
             .playerFullscreen:
            return true
        default:
            return false
        }
    }

    var overlayVideoCardID: String? {
        switch self {
        case .overlayVideoCard(let id), .overlayVideoCardActionButton(let id):
            return id
        default:
            return nil
        }
    }

    var commandPanelRecentCardID: String? {
        switch self {
        case .commandPanelRecentCard(let id), .commandPanelRecentCardActionButton(let id):
            return id
        default:
            return nil
        }
    }

    var commandPanelRootOptionOrdinal: Int? {
        switch self {
        case .commandPanelRootOption(let ordinal):
            return ordinal
        default:
            return nil
        }
    }
}

enum MainWindowAccessibilityFocus: Equatable {
    case workbench(WorkbenchAccessibilityTarget)
    case scoped(scope: AccessibilityScope, nodeID: String)
    case playback(surface: PlaybackAccessibilitySurface, target: PlaybackAccessibilityTarget)
}

enum AccessibilityActionScope: Hashable {
    case mediaCard
    case fileCard
    case playbackOverlayCard
    case commandPanelCard
}

@MainActor
final class WorkbenchAccessibilityCoordinator: ObservableObject {
    @Published private(set) var mainFocus: MainWindowAccessibilityFocus?
    @Published private(set) var settingsFocus: SettingsAccessibilityFocusState?

    var onMainFocusChanged: ((MainWindowAccessibilityFocus?) -> Void)?

    /// Current column count of the active Workbench card grid (`Recent`,
    /// `Library` Overview & Detail, `Excerpt` Overview), updated by
    /// `LibraryOverviewGrid` layout.
    var cardGridColumnCount: Int = 1

    /// Current SubtitleTableView coordinator when `Search` or `Excerpt` Detail
    /// is mounted on the Workbench page.
    weak var activeSubtitleTableCoordinator: SubtitleTableView.Coordinator?

    /// Weak reference to the active Workbench search field's native text field,
    /// so focusing `.toolbarSearchField` places the insertion point inside it
    /// and leaving `.toolbarSearchField` resigns first responder.
    weak var activeSearchTextField: WorkbenchNativeSingleLineTextField?

    private struct ScopedActionKey: Hashable {
        let scope: AccessibilityActionScope
        let id: String
    }

    private struct RegisteredCardMenuOpener {
        let ownerToken: ObjectIdentifier?
        let openMenu: () -> Void
    }

    private var cardMenuOpeners: [ScopedActionKey: RegisteredCardMenuOpener] = [:]

    /// Closure registered by the active `SchemaWorkbenchSortMenuHost` to toggle
    /// its sort menu when `.toolbarSortButton` is activated.
    var onToggleToolbarSortMenu: (() -> Void)?

    /// Closure registered by `SchemaWorkbenchSearchToolbar` to open the Filter
    /// dialog when `.toolbarFilterButton` is activated.
    var onOpenToolbarFilterDialog: (() -> Void)?

    /// Closure registered by `SchemaWorkbenchSearchToolbar` to exit batch
    /// selection mode when `.toolbarExitSelectButton` is activated.
    var onExitTableSelectionMode: (() -> Void)?

    /// Closure registered by `SchemaWorkbenchSearchToolbar` to perform a batch
    /// selection action when `.toolbarSelectionAction(id)` is activated.
    var onPerformSelectionAction: ((SchemaWorkbenchSelectionActionID) -> Void)?

    /// Closure registered by `SchemaWorkbenchSearchToolbar` to handle unmodified
    /// single-key selection shortcuts while batch selection mode is active.
    var onPerformSelectionShortcutKeyCode: ((UInt16, Bool) -> Bool)?

    /// Whether the active Workbench table (`Search` or `Excerpt` Detail) is
    /// currently in batch selection mode (`Select Mode`).
    var isTableInSelectionMode: Bool = false

    /// Closure registered by `WorkbenchLibraryView` or `WorkbenchExcerptTableView`
    /// to toggle the Cover Summary `More` menu when `.coverSummaryMoreButton` is activated.
    var onToggleCoverSummaryMoreMenu: (() -> Void)?

    /// Closure registered by `WorkbenchFileView` to toggle the `Add Folder`
    /// menu when `.fileAddFolderButton` is activated.
    var onToggleFileAddFolderMenu: (() -> Void)?

    @MainActor
    fileprivate struct RegisteredNode {
        let ownerToken: ObjectIdentifier
        weak var view: AccessibilityProbeView?
        var section: Int
        var group: Int
        var subOrder: Int
        var isEnabled: Bool
        var isTextInput: Bool
        var onVisualFocusChange: (Bool) -> Void
        var onActivate: () -> Bool
    }

    @MainActor
    fileprivate struct RegisteredRange {
        let ownerToken: ObjectIdentifier
        weak var view: AccessibilityProbeView?
        var section: Int
        var group: Int
        var subOrder: Int
        var slotIDs: [String]
        var reveal: (_ nodeID: String, _ forward: Bool) -> Void
    }

    private struct RegisteredTextInput {
        let ownerToken: ObjectIdentifier?
        let isEnabled: () -> Bool
        let setFocused: (Bool) -> Void
        let isCurrentlyFocused: () -> Bool
    }

    private var mountedNodes: [AccessibilityScope: [String: RegisteredNode]] = [:]
    private var ranges: [AccessibilityScope: [String: RegisteredRange]] = [:]
    private var textInputs: [ScopedTextInputKey: RegisteredTextInput] = [:]
    private var activeTextInputs: Set<ScopedTextInputKey> = []
    private var pendingReconcileScopes: Set<AccessibilityScope> = []

    /// Explicit window hosts wired by AppDelegate so background unfocus never depends on activeKeyWindow.
    weak var mainWindow: NSWindow?
    weak var settingsWindow: NSWindow?

    /// Weak reference to the Command Panel Root search field's native text field.
    weak var activeCommandPanelSearchTextField: WorkbenchNativeSingleLineTextField?

    /// Closures registered by `PlaybackCommandPanelSearchResults` for Filter and Sort triggers.
    var onOpenCommandPanelFilterDialog: (() -> Void)?
    var onToggleCommandPanelSortMenu: (() -> Void)?

    // MARK: - Window-Scoped Focus Queries

    var isActive: Bool {
        focusedTarget != nil
    }

    var focusedTarget: WorkbenchAccessibilityTarget? {
        if case .workbench(let target) = mainFocus {
            return target
        }
        return nil
    }

    var isDialogActive: Bool {
        if case .scoped = mainFocus {
            return true
        }
        return false
    }

    var activeDialogID: WorkbenchDialogAccessibilityID? {
        if case .scoped(.dialog(let id), _) = mainFocus {
            return id
        }
        return nil
    }

    var isSettingsActive: Bool {
        guard let scope = settingsFocus?.scope else {
            return false
        }
        switch scope {
        case .settingsPage, .settingsColorPopover:
            return true
        case .dialog:
            return false
        }
    }

    var isSettingsDialogActive: Bool {
        settingsFocus?.scope == .dialog(.settingsConfirmation)
    }

    var isPlaybackActive: Bool {
        focusedPlaybackTarget != nil
    }

    var activePlaybackSurface: PlaybackAccessibilitySurface? {
        if case .playback(let surface, _) = mainFocus {
            return surface
        }
        return nil
    }

    var focusedPlaybackTarget: PlaybackAccessibilityTarget? {
        if case .playback(_, let target) = mainFocus {
            return target
        }
        return nil
    }

    var isWorkbenchSelectAreaFocused: Bool {
        focusedTarget?.mediaCardID != nil
    }

    var isPlaybackSelectAreaFocused: Bool {
        guard let target = focusedPlaybackTarget else {
            return false
        }
        return target.overlayVideoCardID != nil
            || target.commandPanelRecentCardID != nil
            || target.commandPanelRootOptionOrdinal != nil
    }

    var focusedCardID: String? {
        focusedTarget?.mediaCardID
    }

    func isFocused(_ target: WorkbenchAccessibilityTarget) -> Bool {
        mainFocus == .workbench(target)
    }

    func isPlaybackFocused(_ target: PlaybackAccessibilityTarget) -> Bool {
        focusedPlaybackTarget == target
    }

    func focusedNodeID(in scope: AccessibilityScope) -> String? {
        switch scope.windowDomain {
        case .mainDialog:
            guard case .scoped(let focusedScope, let nodeID) = mainFocus,
                  focusedScope == scope
            else {
                return nil
            }
            return nodeID
        case .settings:
            guard let settingsFocus, settingsFocus.scope == scope else {
                return nil
            }
            return settingsFocus.nodeID
        }
    }

    func isScopedNodeFocused(_ nodeID: String, in scope: AccessibilityScope) -> Bool {
        focusedNodeID(in: scope) == nodeID
    }

    func isFocusedNodeTextInput(in scope: AccessibilityScope) -> Bool {
        guard let nodeID = focusedNodeID(in: scope) else {
            return false
        }
        if mountedNodes[scope]?[nodeID]?.isTextInput == true {
            return true
        }
        return textInputs[ScopedTextInputKey(scope: scope, nodeID: nodeID)] != nil
    }

    // MARK: - Unified Cyclic Stepping, Reconcile & Input State Machine

    static func nextCyclicTarget<Target: Equatable>(
        in targets: [Target],
        current: Target?,
        forward: Bool
    ) -> Target? {
        guard !targets.isEmpty else {
            return nil
        }
        if let current, let index = targets.firstIndex(of: current) {
            let nextIndex = forward
                ? (index + 1) % targets.count
                : (index - 1 + targets.count) % targets.count
            return targets[nextIndex]
        }
        return forward ? targets.first : targets.last
    }

    static func handleAccessibilityKeyDown(
        keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags,
        isRepeat: Bool,
        hasMarkedText: Bool,
        isActive: Bool,
        isFocusedTextInput: Bool,
        activatesTextInputOnReturn: Bool = false,
        swallowsUnfocusedReturn: Bool = false,
        moveFocus: (_ forward: Bool) -> Bool,
        clearFocusRing: () -> Bool,
        onSecondaryExit: () -> Bool = { false },
        onActivateFocused: () -> Bool
    ) -> Bool? {
        guard !hasMarkedText else {
            return false
        }
        let flags = modifierFlags
            .intersection(.deviceIndependentFlagsMask)
            .subtracting([.capsLock, .numericPad, .function])
        let disallowed: NSEvent.ModifierFlags = [.command, .control, .option]
        guard flags.intersection(disallowed).isEmpty else {
            return nil
        }

        switch keyCode {
        case MenuGate.tabKeyCode:
            return moveFocus(!flags.contains(.shift))

        case 53: // Esc
            guard !flags.contains(.shift) else {
                return nil
            }
            guard !isRepeat else {
                return true
            }
            if isActive {
                _ = clearFocusRing()
                return true
            }
            return onSecondaryExit()

        case 49, 36, 76: // Space, Return, Keypad Enter
            guard !flags.contains(.shift) else {
                return nil
            }
            guard isActive else {
                if (keyCode == 36 || keyCode == 76) && swallowsUnfocusedReturn {
                    return true
                }
                return nil
            }
            if isFocusedTextInput {
                if (keyCode == 36 || keyCode == 76) && activatesTextInputOnReturn {
                    if !isRepeat {
                        _ = onActivateFocused()
                    }
                    return true
                }
                return false
            }
            if !isRepeat {
                _ = onActivateFocused()
            }
            return true

        default:
            return nil
        }
    }

    @discardableResult
    static func handleAccessibilityControllerButton(
        _ button: ControllerButton,
        isRepeat: Bool,
        hasMarkedText: Bool,
        isActive: Bool,
        moveFocus: (_ forward: Bool) -> Bool,
        clearFocusRing: () -> Bool,
        onSecondaryExit: () -> Bool = { false },
        onActivateFocused: () -> Bool
    ) -> Bool? {
        guard !hasMarkedText else {
            return false
        }
        switch button {
        case .rightShoulder:
            return moveFocus(true)
        case .leftShoulder:
            return moveFocus(false)
        case .east:
            guard !isRepeat else {
                return true
            }
            if isActive {
                _ = clearFocusRing()
                return true
            }
            return onSecondaryExit()
        case .south:
            guard isActive else {
                return nil
            }
            guard !isRepeat else {
                return true
            }
            _ = onActivateFocused()
            return true
        default:
            return nil
        }
    }

    // MARK: - Window-Scoped Focus Mutations

    func setMainFocus(
        _ next: MainWindowAccessibilityFocus?,
        isTargetEnabled: Bool = true
    ) {
        _ = isTargetEnabled
        guard let next else {
            _ = clearMainFocus(keepTextInputFocus: true)
            return
        }
        let previous = mainFocus
        if mainFocus != next {
            mainFocus = next
        }

        if case .workbench = previous, case .workbench = next {
            // Stay in workbench domain.
        } else if case .workbench = previous {
            CardHighlightModel.broadcastWorkbenchAccessibilitySelectedCardChanged(nil)
            activeSubtitleTableCoordinator?.syncWorkbenchAccessibilityFocus(nil)
        }

        if case .scoped(let oldScope, let oldNodeID) = previous {
            let staysSameNode: Bool = {
                if case .scoped(let newScope, let newNodeID) = next {
                    return oldScope == newScope && oldNodeID == newNodeID
                }
                return false
            }()
            if !staysSameNode {
                mountedNodes[oldScope]?[oldNodeID]?.onVisualFocusChange(false)
            }
            if case .scoped = next {
                // Scoped text inputs are synced by setScopedFocus.
            } else {
                unfocusAllTextInputs(in: .mainDialog)
            }
        }

        if case .playback = previous {
            if case .playback = next {
                // Command panel search field is synced below.
            } else {
                resignCommandPanelSearchFieldIfNeeded()
            }
        }

        switch next {
        case .workbench(let target):
            if target.mediaCardID != nil {
                PointerHoverScrollState.shared.noteSelectionMovedByKeyboardOrController()
            }
            CardHighlightModel.broadcastWorkbenchAccessibilitySelectedCardChanged(target.mediaCardID)
            syncNativeSearchFieldFocus(to: target)
            activeSubtitleTableCoordinator?.syncWorkbenchAccessibilityFocus(target)

        case .scoped:
            break

        case .playback(_, let target):
            syncCommandPanelSearchFieldFocus(to: target)
        }

        onMainFocusChanged?(mainFocus)
    }

    @discardableResult
    func clearMainFocus(keepTextInputFocus: Bool = true) -> Bool {
        let previous = mainFocus
        let hadFocus = previous != nil
        if hadFocus {
            mainFocus = nil
        }
        if case .workbench = previous {
            CardHighlightModel.broadcastWorkbenchAccessibilitySelectedCardChanged(nil)
            activeSubtitleTableCoordinator?.syncWorkbenchAccessibilityFocus(nil)
        }
        if case .scoped(let oldScope, let oldNodeID) = previous {
            mountedNodes[oldScope]?[oldNodeID]?.onVisualFocusChange(false)
        }
        if !keepTextInputFocus {
            unfocusAllTextInputs(in: .mainDialog)
            if let field = activeCommandPanelSearchTextField, field.isCurrentlyFocused {
                _ = field.window?.makeFirstResponder(nil)
            }
        }
        if hadFocus {
            onMainFocusChanged?(nil)
        }
        return hadFocus
    }

    @discardableResult
    func reconcileMainFocus<Target: Equatable>(
        matching extract: (MainWindowAccessibilityFocus) -> Target?,
        validTargets: [Target],
        keepTextInputFocus: Bool = true
    ) -> Bool {
        guard let currentFocus = mainFocus,
              let currentTarget = extract(currentFocus),
              !validTargets.contains(currentTarget)
        else {
            return false
        }
        return clearMainFocus(keepTextInputFocus: keepTextInputFocus)
    }

    @discardableResult
    func clearSettingsFocus(keepTextInputFocus: Bool = true) -> Bool {
        let previous = settingsFocus
        let hadFocus = previous != nil
        if hadFocus {
            settingsFocus = nil
        }
        if let previous {
            mountedNodes[previous.scope]?[previous.nodeID]?.onVisualFocusChange(false)
        }
        if !keepTextInputFocus {
            unfocusAllTextInputs(in: .settings)
        }
        return hadFocus
    }

    func clearScopedFocus(in domain: AccessibilityWindowDomain, keepTextInputFocus: Bool = true) -> Bool {
        switch domain {
        case .mainDialog: clearMainFocus(keepTextInputFocus: keepTextInputFocus)
        case .settings: clearSettingsFocus(keepTextInputFocus: keepTextInputFocus)
        }
    }

    // MARK: - Hybrid Node & Range Focus Discovery

    static func resolveOrderedNodeIDs(from items: [AccessibilityGeometryItem]) -> [String] {
        let validItems = items.filter { item in
            guard !item.frame.isNull, item.frame.width > 0, item.frame.height > 0 else { return false }
            if case .range(let slots) = item.payload, slots.isEmpty { return false }
            return true
        }
        guard !validItems.isEmpty else { return [] }

        var result: [String] = []
        let appendPayload: (AccessibilityGeometryPayload) -> Void = { payload in
            switch payload {
            case .node(let id): result.append(id)
            case .range(let slotIDs): result.append(contentsOf: slotIDs)
            }
        }
        let byVisualRowPos: (CGRect, Int, CGRect, Int) -> Bool = { lRect, lSub, rRect, rSub in
            if abs(lRect.minX - rRect.minX) > 0.5 { return lRect.minX < rRect.minX }
            return lSub != rSub ? lSub < rSub : lRect.minY < rRect.minY
        }

        for section in Set(validItems.map(\.section)).sorted() {
            let sectionItems = validItems.filter { $0.section == section }
            let containerBuckets = Dictionary(grouping: sectionItems.compactMap { item -> (ObjectIdentifier, AccessibilityGeometryItem)? in
                item.containerID.map { ($0, item) }
            }, by: \.0).mapValues { $0.map(\.1) }

            var blocks: [(rect: CGRect, single: AccessibilityGeometryItem?, items: [AccessibilityGeometryItem])] = sectionItems
                .filter { $0.containerID == nil }
                .map { ($0.frame, $0, [$0]) }
            for itemsInBox in containerBuckets.values {
                let rect = itemsInBox.first?.containerFrame
                    ?? itemsInBox.dropFirst().reduce(itemsInBox[0].frame) { $0.union($1.frame) }
                blocks.append((rect, nil, itemsInBox))
            }

            for row in clusterIntoRows(blocks, rect: \.rect) {
                let sortedBlocks = row.sorted { lhs, rhs in
                    if let l = lhs.single, let r = rhs.single, l.group != r.group { return l.group < r.group }
                    return byVisualRowPos(lhs.rect, lhs.single?.subOrder ?? 0, rhs.rect, rhs.single?.subOrder ?? 0)
                }
                for block in sortedBlocks {
                    if let single = block.single {
                        appendPayload(single.payload)
                        continue
                    }
                    for group in Set(block.items.map(\.group)).sorted() {
                        for itemRow in clusterIntoRows(block.items.filter { $0.group == group }, rect: \.frame) {
                            itemRow.sorted { byVisualRowPos($0.frame, $0.subOrder, $1.frame, $1.subOrder) }.forEach { appendPayload($0.payload) }
                        }
                    }
                }
            }
        }
        return result
    }

    private static func clusterIntoRows<T>(_ items: [T], rect: (T) -> CGRect) -> [[T]] {
        let preSorted = items.sorted { lhs, rhs in
            let (a, b) = (rect(lhs), rect(rhs))
            if abs(a.midY - b.midY) > 0.5 { return a.midY < b.midY }
            if abs(a.minY - b.minY) > 0.5 { return a.minY < b.minY }
            return a.minX < b.minX
        }
        var rows: [[T]] = [], anchors: [CGRect] = []
        for item in preSorted {
            let r = rect(item)
            let sameRow = anchors.last.map { a in
                let minH = min(a.height, r.height)
                let overlapY = max(0, min(a.maxY, r.maxY) - max(a.minY, r.minY))
                return (minH > 0 && overlapY >= minH * 0.5) || abs(a.midY - r.midY) <= 4.0
            } ?? false
            if sameRow { rows[rows.count - 1].append(item) } else { rows.append([item]); anchors.append(r) }
        }
        return rows
    }

    static func isRectVisibleInViewport(bounds: CGRect, visibleRect: CGRect) -> Bool {
        guard bounds.width > 0, bounds.height > 0, !visibleRect.isNull, !visibleRect.isEmpty else { return false }
        let clipped = bounds.intersection(visibleRect)
        guard !clipped.isNull, !clipped.isEmpty else { return false }
        return clipped.width >= min(bounds.width, 8) * 0.5 && clipped.height >= min(bounds.height, 8) * 0.5
    }

    static func isProbeVisibleInViewport(_ view: NSView) -> Bool {
        guard view.window != nil, !view.isHiddenOrHasHiddenAncestor, view.bounds.width > 0, view.bounds.height > 0 else { return false }
        var visible = view.bounds.intersection(view.visibleRect), ancestor = view.superview
        while let current = ancestor {
            if let sv = current as? NSScrollView {
                visible = visible.intersection(view.convert(sv.contentView.bounds, from: sv.contentView))
            }
            ancestor = current.superview
        }
        return isRectVisibleInViewport(bounds: view.bounds, visibleRect: visible)
    }

    static func shouldPreserveScopedFocus(
        currentScope: AccessibilityScope?, currentNodeID: String?, activeScope: AccessibilityScope?,
        mountedNodeIDs: Set<String>, rangeSlotIDs: Set<String>
    ) -> Bool {
        guard let currentScope, let currentNodeID, currentScope == activeScope else { return false }
        return mountedNodeIDs.contains(currentNodeID) || rangeSlotIDs.contains(currentNodeID)
    }

    private static func flippedRect(for view: NSView, in rootView: NSView) -> CGRect {
        let converted = view.convert(view.bounds, to: rootView)
        let minY = rootView.isFlipped ? converted.minY : (rootView.bounds.height - converted.maxY)
        return CGRect(x: converted.minX, y: minY, width: converted.width, height: converted.height)
    }

    private static func outermostEnclosingScrollView(for view: NSView, upTo rootView: NSView) -> NSScrollView? {
        var outermost: NSScrollView?, current = view.superview
        while let ancestor = current, ancestor !== rootView {
            if let sv = ancestor as? NSScrollView { outermost = sv }
            current = ancestor.superview
        }
        return outermost
    }

    fileprivate func registerMountedNode(_ nodeID: String, in scope: AccessibilityScope, node: RegisteredNode) {
        mountedNodes[scope, default: [:]][nodeID] = node
    }

    fileprivate func unregisterMountedNode(_ nodeID: String, in scope: AccessibilityScope, ownerToken: ObjectIdentifier) {
        guard mountedNodes[scope]?[nodeID]?.ownerToken == ownerToken else { return }
        mountedNodes[scope]?.removeValue(forKey: nodeID)
        if mountedNodes[scope]?.isEmpty == true { mountedNodes.removeValue(forKey: scope) }
        if isScopedNodeFocused(nodeID, in: scope) { scheduleReconcileScope(scope) }
    }

    fileprivate func registerRange(_ rangeID: String, in scope: AccessibilityScope, range: RegisteredRange) {
        ranges[scope, default: [:]][rangeID] = range
        if let focusedID = focusedNodeID(in: scope), mountedNodes[scope]?[focusedID] == nil, !range.slotIDs.isEmpty {
            scheduleReconcileScope(scope)
        }
    }

    fileprivate func unregisterRange(_ rangeID: String, in scope: AccessibilityScope, ownerToken: ObjectIdentifier) {
        guard ranges[scope]?[rangeID]?.ownerToken == ownerToken else { return }
        ranges[scope]?.removeValue(forKey: rangeID)
        if ranges[scope]?.isEmpty == true { ranges.removeValue(forKey: scope) }
        if currentScopedFocus(in: scope.windowDomain)?.scope == scope { scheduleReconcileScope(scope) }
    }

    private func scheduleReconcileScope(_ scope: AccessibilityScope) {
        guard pendingReconcileScopes.insert(scope).inserted else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.pendingReconcileScopes.remove(scope)
            if self.currentScopedFocus(in: scope.windowDomain)?.scope == scope {
                self.reconcileScopedFocus(for: scope, in: scope.windowDomain)
            }
        }
    }

    private func currentScopedFocus(in domain: AccessibilityWindowDomain) -> (scope: AccessibilityScope, nodeID: String)? {
        switch domain {
        case .mainDialog:
            if case .scoped(let scope, let nodeID) = mainFocus { return (scope, nodeID) }
            return nil
        case .settings:
            return settingsFocus.map { ($0.scope, $0.nodeID) }
        }
    }

    private static func isViewLiveInWindow(_ view: NSView?) -> Bool { view.map { $0.window != nil && !$0.isHiddenOrHasHiddenAncestor } ?? false }

    func snapshotOrderedNodeIDs(for scope: AccessibilityScope) -> [String] {
        let targetWindow = scope.windowDomain == .mainDialog ? mainWindow : settingsWindow
        var geometryItems: [AccessibilityGeometryItem] = [], claimedIDs: Set<String> = []

        func appendGeometry(view: NSView?, section: Int, group: Int, subOrder: Int, payload: AccessibilityGeometryPayload) {
            guard let view, let attachWindow = view.window, targetWindow == nil || attachWindow === targetWindow,
                  !view.isHiddenOrHasHiddenAncestor, let rootView = attachWindow.contentView else { return }
            let frame = Self.flippedRect(for: view, in: rootView)
            guard frame.width > 0, frame.height > 0 else { return }
            let scroll = Self.outermostEnclosingScrollView(for: view, upTo: rootView)
            geometryItems.append(AccessibilityGeometryItem(
                payload: payload, section: section, containerID: scroll.map(ObjectIdentifier.init),
                containerFrame: scroll.map { Self.flippedRect(for: $0, in: rootView) },
                group: group, frame: frame, subOrder: subOrder
            ))
        }

        for range in (ranges[scope] ?? [:]).values where !range.slotIDs.isEmpty {
            let before = geometryItems.count
            appendGeometry(view: range.view, section: range.section, group: range.group, subOrder: range.subOrder, payload: .range(range.slotIDs))
            if geometryItems.count > before { claimedIDs.formUnion(range.slotIDs) }
        }
        for (nodeID, node) in mountedNodes[scope] ?? [:] where !claimedIDs.contains(nodeID) {
            appendGeometry(view: node.view, section: node.section, group: node.group, subOrder: node.subOrder, payload: .node(nodeID))
        }
        return Self.resolveOrderedNodeIDs(from: geometryItems)
    }

    @discardableResult
    func reconcileScopedFocus(for activeScope: AccessibilityScope?, in domain: AccessibilityWindowDomain) -> Bool {
        guard let current = currentScopedFocus(in: domain) else { return false }
        let keep = activeScope.map { active in
            let mounted = Set((mountedNodes[active] ?? [:]).compactMap { Self.isViewLiveInWindow($0.value.view) ? $0.key : nil })
            let rangeSlots = Set((ranges[active] ?? [:]).values.filter { Self.isViewLiveInWindow($0.view) }.flatMap(\.slotIDs))
            return Self.shouldPreserveScopedFocus(
                currentScope: current.scope, currentNodeID: current.nodeID, activeScope: active,
                mountedNodeIDs: mounted, rangeSlotIDs: rangeSlots
            )
        } ?? false
        return keep ? false : clearScopedFocus(in: domain, keepTextInputFocus: activeScope == current.scope)
    }

    func setScopedFocus(_ nodeID: String?, in scope: AccessibilityScope, forwardRevealHint: Bool = true) {
        guard let nodeID else { _ = clearScopedFocus(in: scope.windowDomain, keepTextInputFocus: true); return }
        let previous = currentScopedFocus(in: scope.windowDomain)
        switch scope.windowDomain {
        case .mainDialog:
            setMainFocus(.scoped(scope: scope, nodeID: nodeID))
        case .settings:
            let next = SettingsAccessibilityFocusState(scope: scope, nodeID: nodeID)
            if settingsFocus != next { settingsFocus = next }
            if let previous, (previous.scope, previous.nodeID) != (scope, nodeID) {
                mountedNodes[previous.scope]?[previous.nodeID]?.onVisualFocusChange(false)
            }
        }
        let key = ScopedTextInputKey(scope: scope, nodeID: nodeID), node = mountedNodes[scope]?[nodeID]
        if (node?.isTextInput == true) || (textInputs[key] != nil) {
            focusTextInput(key, isEnabled: node?.isEnabled ?? textInputs[key]?.isEnabled() ?? true)
        } else {
            unfocusAllTextInputs(in: scope.windowDomain)
        }
        if let node {
            if previous?.scope != scope || previous?.nodeID != nodeID { node.onVisualFocusChange(true) }
            node.view?.revealNodeOrContainerInEnclosingScrollView()
        } else if let range = ranges[scope]?.values.first(where: { $0.slotIDs.contains(nodeID) }) {
            range.reveal(nodeID, forwardRevealHint)
        }
    }

    @discardableResult
    func moveScopedFocus(forward: Bool, in scope: AccessibilityScope) -> Bool {
        guard let nextID = Self.nextCyclicTarget(in: snapshotOrderedNodeIDs(for: scope), current: focusedNodeID(in: scope), forward: forward) else {
            _ = clearScopedFocus(in: scope.windowDomain, keepTextInputFocus: true)
            return false
        }
        setScopedFocus(nextID, in: scope, forwardRevealHint: forward)
        return true
    }

    @discardableResult
    func activateFocusedNode(in scope: AccessibilityScope) -> Bool {
        guard let nodeID = focusedNodeID(in: scope), let node = mountedNodes[scope]?[nodeID],
              let view = node.view, Self.isProbeVisibleInViewport(view), node.isEnabled else { return false }
        let key = ScopedTextInputKey(scope: scope, nodeID: nodeID)
        if node.isTextInput || textInputs[key] != nil { focusTextInput(key, isEnabled: node.isEnabled); return true }
        return node.onActivate()
    }

    // MARK: - Unified Text Input & Card Action Registries

    func registerTextInput(
        _ nodeID: String, in scope: AccessibilityScope, ownerToken: ObjectIdentifier? = nil,
        isEnabled: @escaping () -> Bool = { true }, setFocused: @escaping (Bool) -> Void, isCurrentlyFocused: @escaping () -> Bool
    ) {
        let key = ScopedTextInputKey(scope: scope, nodeID: nodeID)
        textInputs[key] = RegisteredTextInput(ownerToken: ownerToken, isEnabled: isEnabled, setFocused: setFocused, isCurrentlyFocused: isCurrentlyFocused)
        if isCurrentlyFocused() { activeTextInputs.insert(key) }
    }

    func unregisterTextInput(_ nodeID: String, in scope: AccessibilityScope, ownerToken: ObjectIdentifier? = nil) {
        let key = ScopedTextInputKey(scope: scope, nodeID: nodeID)
        if let ownerToken, let existingToken = textInputs[key]?.ownerToken, existingToken != ownerToken { return }
        textInputs.removeValue(forKey: key); activeTextInputs.remove(key)
    }

    func setTextInputActive(_ nodeID: String, in scope: AccessibilityScope, isActive: Bool) {
        let key = ScopedTextInputKey(scope: scope, nodeID: nodeID)
        if isActive { activeTextInputs.insert(key) } else { activeTextInputs.remove(key) }
    }

    func isTextInputActive(_ nodeID: String, in scope: AccessibilityScope) -> Bool {
        let key = ScopedTextInputKey(scope: scope, nodeID: nodeID)
        return textInputs[key]?.isCurrentlyFocused() == true || activeTextInputs.contains(key)
    }

    func isAnyTextInputFocused(in domain: AccessibilityWindowDomain) -> Bool {
        activeTextInputs.contains { $0.scope.windowDomain == domain }
            || textInputs.contains { $0.key.scope.windowDomain == domain && $0.value.isCurrentlyFocused() }
    }

    func focusTextInput(_ key: ScopedTextInputKey, isEnabled: Bool = true) {
        guard isEnabled else { unfocusAllTextInputs(in: key.scope.windowDomain); return }
        unfocusAllTextInputs(in: key.scope.windowDomain, except: key)
        activeTextInputs.insert(key)
        textInputs[key]?.setFocused(true)
    }

    func focusTextInput(nodeID: String, in scope: AccessibilityScope, isEnabled: Bool = true) {
        focusTextInput(ScopedTextInputKey(scope: scope, nodeID: nodeID), isEnabled: isEnabled)
    }

    func unfocusAllTextInputs(in domain: AccessibilityWindowDomain, except keptKey: ScopedTextInputKey? = nil, inWindow explicitWindow: NSWindow? = nil) {
        for key in Set(activeTextInputs.filter { $0.scope.windowDomain == domain }).union(textInputs.keys.filter { $0.scope.windowDomain == domain })
            where key != keptKey
        {
            activeTextInputs.remove(key); textInputs[key]?.setFocused(false)
        }
        let targetWindow = explicitWindow ?? (domain == .mainDialog ? mainWindow : settingsWindow)
        if keptKey == nil, let targetWindow,
           targetWindow.firstResponder is NSText || targetWindow.firstResponder is NSTextField
               || (targetWindow as? CueSeekerWindow)?.hasPendingEditableFocusSnapshot == true
        { _ = targetWindow.makeFirstResponder(nil) }
    }

    func registerCardAction(scope: AccessibilityActionScope, id: String, ownerToken: ObjectIdentifier? = nil, openMenu: @escaping () -> Void) {
        cardMenuOpeners[ScopedActionKey(scope: scope, id: id)] = RegisteredCardMenuOpener(ownerToken: ownerToken, openMenu: openMenu)
    }

    func unregisterCardAction(scope: AccessibilityActionScope, id: String, ownerToken: ObjectIdentifier? = nil) {
        let key = ScopedActionKey(scope: scope, id: id)
        if let ownerToken, let existingToken = cardMenuOpeners[key]?.ownerToken, existingToken != ownerToken { return }
        cardMenuOpeners.removeValue(forKey: key)
    }

    @discardableResult
    func activateCardAction(scope: AccessibilityActionScope, id: String) -> Bool {
        guard let entry = cardMenuOpeners[ScopedActionKey(scope: scope, id: id)] else { return false }
        entry.openMenu(); return true
    }

    // MARK: - Native Search Field Focus Linkage

    private func resignCommandPanelSearchFieldIfNeeded() {
        if let field = activeCommandPanelSearchTextField, field.isCurrentlyFocused {
            _ = field.window?.makeFirstResponder(nil)
        }
    }

    private func syncCommandPanelSearchFieldFocus(to next: PlaybackAccessibilityTarget) {
        if next == .commandPanelSearchField {
            activeCommandPanelSearchTextField?.focusFromAccessibility()
            DispatchQueue.main.async { [weak self] in
                guard let self, self.focusedPlaybackTarget == .commandPanelSearchField else { return }
                self.activeCommandPanelSearchTextField?.focusFromAccessibility()
            }
        } else {
            resignCommandPanelSearchFieldIfNeeded()
        }
    }

    private func syncNativeSearchFieldFocus(to next: WorkbenchAccessibilityTarget) {
        if next == .toolbarSearchField {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.focusedTarget == .toolbarSearchField else { return }
                self.activeSearchTextField?.focusFromAccessibility()
            }
        } else if let field = activeSearchTextField, field.isCurrentlyFocused {
            _ = field.window?.makeFirstResponder(nil)
        }
    }
}

private struct WorkbenchAccessibilityCoordinatorKey: EnvironmentKey { static let defaultValue: WorkbenchAccessibilityCoordinator? = nil }
private struct WorkbenchDialogAccessibilityIDKey: EnvironmentKey { static let defaultValue: WorkbenchDialogAccessibilityID? = nil }
private struct WorkbenchAccessibilityScopeKey: EnvironmentKey { static let defaultValue: AccessibilityScope? = nil }
private struct WorkbenchAccessibilitySectionKey: EnvironmentKey { static let defaultValue: Int = 1 }
private struct WorkbenchAccessibilityGroupKey: EnvironmentKey { static let defaultValue: Int = 0 }
private struct WorkbenchAccessibilityRevealContainerKey: EnvironmentKey { static let defaultValue: AccessibilityRevealContainerBox? = nil }

@MainActor
final class AccessibilityRevealContainerBox {
    weak var view: NSView?
}

extension EnvironmentValues {
    var workbenchAccessibility: WorkbenchAccessibilityCoordinator? {
        get { self[WorkbenchAccessibilityCoordinatorKey.self] }
        set { self[WorkbenchAccessibilityCoordinatorKey.self] = newValue }
    }
    var workbenchDialogID: WorkbenchDialogAccessibilityID? {
        get { self[WorkbenchDialogAccessibilityIDKey.self] }
        set { self[WorkbenchDialogAccessibilityIDKey.self] = newValue }
    }
    var workbenchAccessibilityScope: AccessibilityScope? {
        get { self[WorkbenchAccessibilityScopeKey.self] }
        set { self[WorkbenchAccessibilityScopeKey.self] = newValue }
    }
    var workbenchAccessibilitySection: Int {
        get { self[WorkbenchAccessibilitySectionKey.self] }
        set { self[WorkbenchAccessibilitySectionKey.self] = newValue }
    }
    var workbenchAccessibilityGroup: Int {
        get { self[WorkbenchAccessibilityGroupKey.self] }
        set { self[WorkbenchAccessibilityGroupKey.self] = newValue }
    }
    var workbenchAccessibilityRevealContainer: AccessibilityRevealContainerBox? {
        get { self[WorkbenchAccessibilityRevealContainerKey.self] }
        set { self[WorkbenchAccessibilityRevealContainerKey.self] = newValue }
    }
    var resolvedWorkbenchAccessibilityScope: AccessibilityScope? {
        workbenchAccessibilityScope ?? workbenchDialogID.map(AccessibilityScope.dialog)
    }
}

struct WorkbenchAccessibilityReader<Content: View>: View {
    @Environment(\.workbenchAccessibility) private var coordinator
    @ViewBuilder let content: (WorkbenchAccessibilityCoordinator?) -> Content

    var body: some View {
        if let coordinator {
            ObservedCoordinatorView(coordinator: coordinator, content: content)
        } else {
            content(nil)
        }
    }

    private struct ObservedCoordinatorView: View {
        @ObservedObject var coordinator: WorkbenchAccessibilityCoordinator
        @ViewBuilder let content: (WorkbenchAccessibilityCoordinator?) -> Content
        var body: some View { content(coordinator) }
    }
}

private extension NSView {
    func revealAccessibilityInEnclosingScrollView() {
        guard window != nil, bounds.width > 0, bounds.height > 0,
              let scrollView = enclosingScrollView,
              let documentView = scrollView.documentView
        else { return }
        let clipView = scrollView.contentView
        let rect = documentView.convert(bounds, from: self).insetBy(dx: -6, dy: -6)
        let visible = clipView.documentVisibleRect
        guard visible.height > 0 else { return }
        let maxOriginY = max(0, documentView.bounds.height - visible.height)
        var targetOriginY = visible.origin.y
        if rect.minY < visible.minY {
            targetOriginY = max(0, rect.minY)
        } else if rect.maxY > visible.maxY {
            targetOriginY = min(maxOriginY, max(0, rect.maxY - visible.height))
        }
        if abs(targetOriginY - visible.origin.y) > 0.5 {
            clipView.scroll(to: CGPoint(x: visible.origin.x, y: targetOriginY))
            scrollView.reflectScrolledClipView(clipView)
        }
    }
}

struct WorkbenchAccessibilityScrollRevealProbe: NSViewRepresentable {
    let isFocused: Bool
    init(isFocused: Bool) { self.isFocused = isFocused }
    init(isActive: Bool) { self.isFocused = isActive }

    func makeNSView(context _: Context) -> ProbeView {
        let view = ProbeView()
        view.update(isFocused: isFocused)
        return view
    }
    func updateNSView(_ nsView: ProbeView, context _: Context) { nsView.update(isFocused: isFocused) }

    final class ProbeView: NSView {
        private var wasFocused = false
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        func update(isFocused: Bool) {
            let becameFocused = isFocused && !wasFocused
            wasFocused = isFocused
            guard becameFocused else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.wasFocused else { return }
                self.revealAccessibilityInEnclosingScrollView()
            }
        }
    }
}

fileprivate enum AccessibilityProbeKind {
    case node(isEnabled: Bool, isTextInput: Bool, revealContainer: AccessibilityRevealContainerBox?, onVisualFocusChange: (Bool) -> Void, onActivate: () -> Bool)
    case range(slotIDs: [String], reveal: (_ nodeID: String, _ forward: Bool) -> Void)
}

@MainActor
fileprivate final class AccessibilityProbeView: NSView {
    weak var coordinator: WorkbenchAccessibilityCoordinator?
    var scope: AccessibilityScope?
    var entryID = "", section = 1, group = 0, subOrder = 0
    var kind: AccessibilityProbeKind = .range(slotIDs: [], reveal: { _, _ in })
    private var registeredScope: AccessibilityScope?, registeredID: String?, registeredAsRange = false

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { unregister(); return }
        syncRegistration()
        if case .node = kind {
            DispatchQueue.main.async { [weak self] in self?.syncNodeFocusAfterAttach() }
        }
    }

    func syncRegistration() {
        guard window != nil, let coordinator, let scope, !entryID.isEmpty else { unregister(); return }
        let isRange: Bool = { if case .range = kind { return true }; return false }()
        if registeredScope != scope || registeredID != entryID || registeredAsRange != isRange { unregister() }
        registeredScope = scope; registeredID = entryID; registeredAsRange = isRange
        switch kind {
        case .node(let isEnabled, let isTextInput, _, let onVisualFocusChange, let onActivate):
            coordinator.registerMountedNode(entryID, in: scope, node: .init(
                ownerToken: ObjectIdentifier(self), view: self, section: section, group: group, subOrder: subOrder,
                isEnabled: isEnabled, isTextInput: isTextInput, onVisualFocusChange: onVisualFocusChange, onActivate: onActivate
            ))
        case .range(let slotIDs, let reveal):
            coordinator.registerRange(entryID, in: scope, range: .init(
                ownerToken: ObjectIdentifier(self), view: self, section: section, group: group, subOrder: subOrder,
                slotIDs: slotIDs, reveal: reveal
            ))
        }
    }

    func unregister() {
        if let coordinator, let oldScope = registeredScope, let oldID = registeredID {
            let token = ObjectIdentifier(self)
            if registeredAsRange { coordinator.unregisterRange(oldID, in: oldScope, ownerToken: token) }
            else { coordinator.unregisterMountedNode(oldID, in: oldScope, ownerToken: token) }
        }
        registeredScope = nil; registeredID = nil
    }

    func revealNodeOrContainerInEnclosingScrollView() {
        if case .node(_, _, let box, _, _) = kind, let container = box?.view { container.revealAccessibilityInEnclosingScrollView() }
        else { revealAccessibilityInEnclosingScrollView() }
    }

    private func syncNodeFocusAfterAttach() {
        guard case .node(_, _, _, let onVisualFocusChange, _) = kind else { return }
        guard window != nil, let coordinator, let scope else { onVisualFocusChange(false); return }
        let focused = coordinator.isScopedNodeFocused(entryID, in: scope)
        onVisualFocusChange(focused)
        if focused { revealNodeOrContainerInEnclosingScrollView() }
    }
}

private struct AccessibilityProbeRepresentable: NSViewRepresentable {
    let coordinator: WorkbenchAccessibilityCoordinator?, scope: AccessibilityScope?, entryID: String
    let section: Int, group: Int, subOrder: Int, kind: AccessibilityProbeKind

    func makeNSView(context: Context) -> AccessibilityProbeView {
        let view = AccessibilityProbeView(); updateNSView(view, context: context); return view
    }
    func updateNSView(_ nsView: AccessibilityProbeView, context _: Context) {
        nsView.coordinator = coordinator; nsView.scope = scope; nsView.entryID = entryID
        nsView.section = section; nsView.group = group; nsView.subOrder = subOrder; nsView.kind = kind
        if nsView.window != nil { nsView.syncRegistration() } else { nsView.unregister() }
    }
    static func dismantleNSView(_ nsView: AccessibilityProbeView, coordinator _: Void) {
        nsView.unregister(); nsView.kind = .range(slotIDs: [], reveal: { _, _ in })
    }
}

private struct AccessibilityRevealContainerProbe: NSViewRepresentable {
    let box: AccessibilityRevealContainerBox
    final class ContainerView: NSView { override func hitTest(_ point: NSPoint) -> NSView? { nil } }
    func makeNSView(context _: Context) -> ContainerView { let v = ContainerView(); box.view = v; return v }
    func updateNSView(_ nsView: ContainerView, context _: Context) { box.view = nsView }
    static func dismantleNSView(_ nsView: ContainerView, coordinator _: Void) { nsView.removeFromSuperview() }
}

private struct WorkbenchAccessibilityFocusRingShape: View {
    let cornerRadius: CGFloat, isCircular: Bool, isCapsule: Bool, isPlayerChrome: Bool
    var body: some View {
        let exp = WorkbenchControlMetrics.redesignFocusRingPathExpansion
        let lw = WorkbenchControlMetrics.redesignFocusRingWidth
        let color = isPlayerChrome ? PlaybackTheme.focusRing : WorkbenchRedesignColors.focusRing
        Group {
            if isCircular { Circle().stroke(color, lineWidth: lw) }
            else if isCapsule { Capsule(style: .continuous).stroke(color, lineWidth: lw) }
            else { RoundedRectangle(cornerRadius: cornerRadius + exp, style: .continuous).stroke(color, lineWidth: lw) }
        }
        .padding(-exp)
        .allowsHitTesting(false)
    }
}

private struct WorkbenchAccessibilityNodeModifier: ViewModifier {
    let id: String?, section: Int?, group: Int?, subOrder: Int, isEnabledOverride: Bool?, isTextInput: Bool
    let legacyIsFocused: Bool, cornerRadius: CGFloat, isCircular: Bool, isCapsule: Bool, isPlayerChrome: Bool
    let onAccessibilityFocusChange: ((Bool) -> Void)?, onActivate: () -> Bool

    @Environment(\.workbenchAccessibility) private var coordinator
    @Environment(\.resolvedWorkbenchAccessibilityScope) private var scope
    @Environment(\.workbenchAccessibilitySection) private var envSection
    @Environment(\.workbenchAccessibilityGroup) private var envGroup
    @Environment(\.workbenchAccessibilityRevealContainer) private var revealContainer
    @Environment(\.isEnabled) private var envIsEnabled
    @State private var isProbeFocused = false

    func body(content: Content) -> some View {
        if let scope, let id, !id.isEmpty {
            content
                .background {
                    AccessibilityProbeRepresentable(
                        coordinator: coordinator, scope: scope, entryID: id,
                        section: section ?? envSection, group: group ?? envGroup, subOrder: subOrder,
                        kind: .node(
                            isEnabled: isEnabledOverride ?? envIsEnabled, isTextInput: isTextInput,
                            revealContainer: revealContainer,
                            onVisualFocusChange: { focused in
                                if isProbeFocused != focused { isProbeFocused = focused }
                                onAccessibilityFocusChange?(focused)
                            },
                            onActivate: onActivate
                        )
                    )
                }
                .overlay {
                    if isProbeFocused {
                        WorkbenchAccessibilityFocusRingShape(cornerRadius: cornerRadius, isCircular: isCircular, isCapsule: isCapsule, isPlayerChrome: isPlayerChrome)
                    }
                }
                .onAppear {
                    if let coordinator {
                        let focused = coordinator.isScopedNodeFocused(id, in: scope)
                        if isProbeFocused != focused { isProbeFocused = focused }
                        onAccessibilityFocusChange?(focused)
                    }
                }
                .onDisappear { if isProbeFocused { isProbeFocused = false; onAccessibilityFocusChange?(false) } }
        } else {
            content.workbenchAccessibilityFocusRing(isFocused: legacyIsFocused, cornerRadius: cornerRadius, isCircular: isCircular, isCapsule: isCapsule, isPlayerChrome: isPlayerChrome)
        }
    }
}

private struct WorkbenchAccessibilityRangeModifier: ViewModifier {
    let id: String, section: Int?, group: Int?, subOrder: Int, slotIDs: [String], reveal: (_ nodeID: String, _ forward: Bool) -> Void
    @Environment(\.workbenchAccessibility) private var coordinator
    @Environment(\.resolvedWorkbenchAccessibilityScope) private var scope
    @Environment(\.workbenchAccessibilitySection) private var envSection
    @Environment(\.workbenchAccessibilityGroup) private var envGroup

    func body(content: Content) -> some View {
        content.background {
            if let scope {
                AccessibilityProbeRepresentable(
                    coordinator: coordinator, scope: scope, entryID: id,
                    section: section ?? envSection, group: group ?? envGroup, subOrder: subOrder,
                    kind: .range(slotIDs: slotIDs, reveal: reveal)
                )
            }
        }
    }
}

private struct WorkbenchAccessibilityRevealContainerModifier: ViewModifier {
    @State private var box = AccessibilityRevealContainerBox()
    func body(content: Content) -> some View {
        content.background(AccessibilityRevealContainerProbe(box: box)).environment(\.workbenchAccessibilityRevealContainer, box)
    }
}

extension View {
    func workbenchAccessibilityNode(
        id: String, section: Int? = nil, group: Int? = nil, subOrder: Int = 0,
        isEnabled: Bool? = nil, isTextInput: Bool = false,
        cornerRadius: CGFloat = WorkbenchControlMetrics.redesignCornerRadius,
        isCircular: Bool = false, isCapsule: Bool = false,
        onAccessibilityFocusChange: ((Bool) -> Void)? = nil,
        onActivate: @escaping () -> Bool = { false }
    ) -> some View {
        workbenchControlAccessibility(
            nodeID: id, section: section, group: group, subOrder: subOrder, isEnabled: isEnabled,
            isTextInput: isTextInput, cornerRadius: cornerRadius, isCircular: isCircular, isCapsule: isCapsule,
            onAccessibilityFocusChange: onAccessibilityFocusChange, onActivate: onActivate
        )
    }

    func workbenchAccessibilityFocusRange(
        id: String, section: Int? = nil, group: Int? = nil, subOrder: Int = 0,
        slots: [String], reveal: @escaping (_ nodeID: String, _ forward: Bool) -> Void
    ) -> some View {
        modifier(WorkbenchAccessibilityRangeModifier(id: id, section: section, group: group, subOrder: subOrder, slotIDs: slots, reveal: reveal))
    }

    func workbenchAccessibilityRevealContainer() -> some View {
        modifier(WorkbenchAccessibilityRevealContainerModifier())
    }

    func workbenchControlAccessibility(
        nodeID: String?, section: Int? = nil, group: Int? = nil, subOrder: Int = 0,
        isEnabled: Bool? = nil, isTextInput: Bool = false, legacyIsFocused: Bool = false,
        cornerRadius: CGFloat = WorkbenchControlMetrics.redesignCornerRadius,
        isCircular: Bool = false, isCapsule: Bool = false, isPlayerChrome: Bool = false,
        onAccessibilityFocusChange: ((Bool) -> Void)? = nil,
        onActivate: @escaping () -> Bool = { false }
    ) -> some View {
        modifier(WorkbenchAccessibilityNodeModifier(
            id: nodeID, section: section, group: group, subOrder: subOrder, isEnabledOverride: isEnabled,
            isTextInput: isTextInput, legacyIsFocused: legacyIsFocused, cornerRadius: cornerRadius,
            isCircular: isCircular, isCapsule: isCapsule, isPlayerChrome: isPlayerChrome,
            onAccessibilityFocusChange: onAccessibilityFocusChange, onActivate: onActivate
        ))
    }

    func workbenchAccessibilityFocusRing(
        isFocused: Bool, cornerRadius: CGFloat = WorkbenchControlMetrics.redesignCornerRadius,
        isCircular: Bool = false, isCapsule: Bool = false, isPlayerChrome: Bool = false
    ) -> some View {
        self
            .background { if isFocused { WorkbenchAccessibilityScrollRevealProbe(isFocused: true) } }
            .overlay {
                if isFocused {
                    WorkbenchAccessibilityFocusRingShape(cornerRadius: cornerRadius, isCircular: isCircular, isCapsule: isCapsule, isPlayerChrome: isPlayerChrome)
                }
            }
    }
}
