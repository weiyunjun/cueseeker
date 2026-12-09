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
    case workbench
    case playerStage
    case playbackOverlay
    case commandPanel(PlaybackCommandPanelPage)
    case settingsPage
    case settingsColorPopover(SettingsSubtitleCategory.ColorFieldID)
    case dialog(WorkbenchDialogAccessibilityID)

    var windowDomain: AccessibilityWindowDomain {
        switch self {
        case .settingsPage, .settingsColorPopover, .dialog(.settingsConfirmation): .settings
        case .workbench, .playerStage, .playbackOverlay, .commandPanel, .dialog: .mainDialog
        }
    }

    var isPlayback: Bool {
        switch self {
        case .playerStage, .playbackOverlay, .commandPanel: true
        case .workbench, .settingsPage, .settingsColorPopover, .dialog: false
        }
    }
}

struct ScopedAccessibilityFocus: Hashable {
    let scope: AccessibilityScope
    let nodeID: String
}

typealias ScopedTextInputKey = ScopedAccessibilityFocus
typealias MainWindowAccessibilityFocus = ScopedAccessibilityFocus
typealias SettingsAccessibilityFocusState = ScopedAccessibilityFocus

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

    static let workbenchNoFolderGoToFile = "workbench.empty.noFolderGoToFile"
    static let workbenchToolbarSearchField = "workbench.toolbar.searchField"
    static let workbenchToolbarSearchClear = "workbench.toolbar.searchClear"
    static let workbenchToolbarSort = "workbench.toolbar.sort"
    static let workbenchExcerptNewList = "workbench.excerpt.newList"

    static func workbenchFileCard(_ path: String) -> String { "workbench.file.card.\(path)" }
    static func workbenchFileCardMore(_ path: String) -> String { "workbench.file.cardMore.\(path)" }
    static func workbenchFileRowMore(_ path: String) -> String { "workbench.file.rowMore.\(path)" }

    static func workbenchMediaCard(_ cardID: String) -> String { "workbench.media.card.\(cardID)" }
    static func workbenchMediaCardMore(_ cardID: String) -> String { "workbench.media.cardMore.\(cardID)" }

    static let workbenchTableHeaderCheckbox = "workbench.table.header.checkbox"
    static func workbenchTableRowCheckbox(_ row: Int) -> String { "workbench.table.row.\(row).checkbox" }
    static func workbenchTableRowCueText(_ row: Int) -> String { "workbench.table.row.\(row).cues" }
    static func workbenchTableRowActionButton(_ row: Int) -> String { "workbench.table.row.\(row).action" }

    static let playerReturn = "player.topbar.return"
    static let playerCommandPanel = "player.topbar.commandPanel"
    static let playerTask = "player.topbar.task"
    static let playerSettings = "player.topbar.settings"
    static let playerAutoPause = "player.cueQueue.autoPause"
    static let playerAutoSwitch = "player.cueQueue.autoSwitch"
    static let playerAutoSwitchGapDecrease = "player.cueQueue.gapDecrease"
    static let playerAutoSwitchGapIncrease = "player.cueQueue.gapIncrease"
    static let playerTimeMode = "player.controls.timeMode"
    static let playerPlayPause = "player.controls.playPause"
    static let playerPrevious = "player.controls.previous"
    static let playerNext = "player.controls.next"
    static let playerMute = "player.controls.mute"
    static let playerPlaybackOverlay = "player.controls.playbackOverlay"
    static let playerRepeat = "player.controls.repeat"
    static let playerCopyScreenshot = "player.controls.copyScreenshot"
    static let playerSubtitlesMenu = "player.controls.subtitles"
    static let playerSpeedMenu = "player.controls.speed"
    static let playerMoreMenu = "player.controls.more"
    static let playerFullscreen = "player.controls.fullscreen"

    static let overlayReturn = "overlay.topbar.return"
    static let overlayCommandPanel = "overlay.topbar.commandPanel"
    static let overlayTask = "overlay.topbar.task"
    static let overlaySettings = "overlay.topbar.settings"
    static func overlayTab(_ module: PlaybackOverlayModule) -> String { "overlay.tab.\(module.rawValue)" }

    static let commandPanelSearchField = "commandPanel.searchField"
    static let commandPanelSearchClear = "commandPanel.searchClear"
    static let commandPanelRootOptionsRange = "commandPanel.root.options"
    static func commandPanelRootOption(_ ordinal: Int) -> String { "commandPanel.root.option.\(ordinal)" }
    static let commandPanelBack = "commandPanel.secondary.back"
    static let commandPanelFilter = "commandPanel.search.filter"
    static let commandPanelSort = "commandPanel.search.sort"
    static let commandPanelGoToFile = "commandPanel.empty.goToFile"
    static func playbackFooterAction(surface: PlaybackCueFooterSurface, actionID: PlaybackCueFooterActionID) -> String {
        "playback.footer.\(surface == .playbackOverlay ? "overlay" : "commandPanel").\(actionID.rawValue)"
    }

    static func commandPanelRootOptionOrdinal(from nodeID: String) -> Int? {
        guard nodeID.hasPrefix("commandPanel.root.option.") else { return nil }
        return Int(nodeID.dropFirst("commandPanel.root.option.".count))
    }

    static func remoteFolderItemID(from nodeID: String) -> String? {
        for prefix in ["remote.folder.card.", "remote.folder.enter."] where nodeID.hasPrefix(prefix) {
            return String(nodeID.dropFirst(prefix.count))
        }
        return nil
    }

    static func taskCardID(from nodeID: String) -> String? {
        nodeID.hasPrefix("task.card.action.") ? String(nodeID.dropFirst("task.card.action.".count)) : nil
    }

    static func workbenchFileItemPath(from nodeID: String) -> String? {
        for prefix in ["workbench.file.card.", "workbench.file.cardMore.", "workbench.file.rowMore."]
            where nodeID.hasPrefix(prefix)
        {
            return String(nodeID.dropFirst(prefix.count))
        }
        return nil
    }

    static func workbenchMediaCardID(from nodeID: String) -> String? {
        for prefix in ["workbench.media.card.", "workbench.media.cardMore."]
            where nodeID.hasPrefix(prefix)
        {
            return String(nodeID.dropFirst(prefix.count))
        }
        return nil
    }

    static func workbenchMediaParentCardNodeID(for nodeID: String) -> String? {
        let prefix = "workbench.media.cardMore."
        guard nodeID.hasPrefix(prefix) else { return nil }
        return workbenchMediaCard(String(nodeID.dropFirst(prefix.count)))
    }
}

enum AccessibilityGeometryPayload: Equatable {
    case node(String)
    case range(AccessibilityRangeSource)

    static func range(_ slots: [String]) -> Self { .range(.slots(slots)) }
    var isEmpty: Bool { switch self { case .node: false; case .range(let s): s.isEmpty } }
    func contains(_ id: String) -> Bool { switch self { case .node(let n): n == id; case .range(let s): s.contains(id) } }
    func firstSlotID() -> String? { switch self { case .node(let id): id; case .range(let s): s.firstSlotID() } }
    func lastSlotID() -> String? { switch self { case .node(let id): id; case .range(let s): s.lastSlotID() } }
    func step(from id: String, forward: Bool) -> String? { switch self { case .node: nil; case .range(let s): s.step(from: id, forward: forward) } }
}

struct AccessibilityGeometryItem: Equatable {
    let payload: AccessibilityGeometryPayload
    let section: Int
    let containerID: ObjectIdentifier?
    let containerFrame: CGRect?
    let group: Int
    let frame: CGRect
    let subOrder: Int
}

enum SubtitleTableAccessibilitySlot: Equatable {
    case headerCheckbox
    case rowCheckbox(Int)
    case rowCueText(Int)
    case rowActionButton(Int)

    var nodeID: String {
        switch self {
        case .headerCheckbox: AccessibilityNodeID.workbenchTableHeaderCheckbox
        case .rowCheckbox(let row): AccessibilityNodeID.workbenchTableRowCheckbox(row)
        case .rowCueText(let row): AccessibilityNodeID.workbenchTableRowCueText(row)
        case .rowActionButton(let row): AccessibilityNodeID.workbenchTableRowActionButton(row)
        }
    }

    var tableRowIndex: Int? {
        switch self {
        case .headerCheckbox: nil
        case .rowCheckbox(let row), .rowCueText(let row), .rowActionButton(let row): row
        }
    }

    init?(nodeID: String) {
        if nodeID == AccessibilityNodeID.workbenchTableHeaderCheckbox { self = .headerCheckbox; return }
        let prefix = "workbench.table.row."
        guard nodeID.hasPrefix(prefix) else { return nil }
        let rest = nodeID.dropFirst(prefix.count)
        guard let dot = rest.firstIndex(of: "."), let row = Int(rest[..<dot]), row >= 0 else { return nil }
        switch rest[rest.index(after: dot)...] {
        case "checkbox": self = .rowCheckbox(row)
        case "cues": self = .rowCueText(row)
        case "action": self = .rowActionButton(row)
        default: return nil
        }
    }
}

struct SubtitleTableAccessibilityRange: Equatable {
    let hasHeaderSelectAll: Bool
    let rowCount: Int
    let isSelectionMode: Bool
    let unavailableRows: Set<Int>

    var isEmpty: Bool { firstSlotID() == nil }

    private func slotsInRow(_ row: Int) -> [SubtitleTableAccessibilitySlot] {
        guard row >= 0, row < rowCount else { return [] }
        let isUnavailable = unavailableRows.contains(row)
        if isSelectionMode { return isUnavailable ? [] : [.rowCheckbox(row)] }
        return isUnavailable ? [.rowActionButton(row)] : [.rowCheckbox(row), .rowCueText(row), .rowActionButton(row)]
    }

    private func nearestRowSlots(from startRow: Int, forward: Bool) -> [SubtitleTableAccessibilitySlot] {
        guard rowCount > 0 else { return [] }
        let rows: AnySequence<Int> = forward
            ? (startRow < rowCount ? AnySequence(max(0, startRow)..<rowCount) : AnySequence([]))
            : (startRow >= 0 ? AnySequence((0...min(startRow, rowCount - 1)).reversed()) : AnySequence([]))
        for row in rows {
            let slots = slotsInRow(row)
            if !slots.isEmpty { return slots }
        }
        return []
    }

    func contains(_ nodeID: String) -> Bool {
        guard let slot = SubtitleTableAccessibilitySlot(nodeID: nodeID) else { return false }
        if case .headerCheckbox = slot { return hasHeaderSelectAll }
        return slot.tableRowIndex.map { slotsInRow($0).contains(slot) } ?? false
    }

    func firstSlotID() -> String? {
        hasHeaderSelectAll ? AccessibilityNodeID.workbenchTableHeaderCheckbox : nearestRowSlots(from: 0, forward: true).first?.nodeID
    }

    func lastSlotID() -> String? {
        nearestRowSlots(from: rowCount - 1, forward: false).last?.nodeID
            ?? (hasHeaderSelectAll ? AccessibilityNodeID.workbenchTableHeaderCheckbox : nil)
    }

    func step(from nodeID: String, forward: Bool) -> String? {
        guard let slot = SubtitleTableAccessibilitySlot(nodeID: nodeID), contains(nodeID) else { return nil }
        if case .headerCheckbox = slot {
            return forward ? nearestRowSlots(from: 0, forward: true).first?.nodeID : nil
        }
        guard let row = slot.tableRowIndex else { return nil }
        let rowSlots = slotsInRow(row)
        guard let idx = rowSlots.firstIndex(of: slot) else { return nil }
        let nextIdx = forward ? idx + 1 : idx - 1
        if rowSlots.indices.contains(nextIdx) { return rowSlots[nextIdx].nodeID }
        if forward { return nearestRowSlots(from: row + 1, forward: true).first?.nodeID }
        return nearestRowSlots(from: row - 1, forward: false).last?.nodeID
            ?? (hasHeaderSelectAll ? AccessibilityNodeID.workbenchTableHeaderCheckbox : nil)
    }
}

struct WorkbenchMediaGridDescriptor: Equatable {
    let orderedCardIDs: [String]
    let availableCardIDs: Set<String>
    let columnCount: Int
    let maxColumns: Int?
    let sectionItemCounts: [Int]?
    let slotIDs: [String]

    init(
        orderedCardIDs: [String],
        availableCardIDs: Set<String>,
        columnCount: Int,
        maxColumns: Int? = nil,
        sectionItemCounts: [Int]? = nil
    ) {
        self.orderedCardIDs = orderedCardIDs
        self.availableCardIDs = availableCardIDs
        self.columnCount = max(1, columnCount)
        self.maxColumns = maxColumns
        self.sectionItemCounts = sectionItemCounts
        self.slotIDs = orderedCardIDs.flatMap { cardID in
            availableCardIDs.contains(cardID)
                ? [AccessibilityNodeID.workbenchMediaCard(cardID), AccessibilityNodeID.workbenchMediaCardMore(cardID)]
                : []
        }
    }

    func selectedCardID(for nodeID: String) -> String? {
        guard let cardID = AccessibilityNodeID.workbenchMediaCardID(from: nodeID),
              availableCardIDs.contains(cardID), orderedCardIDs.contains(cardID)
        else { return nil }
        return cardID
    }

    @MainActor
    func targetCardNodeID(
        from nodeID: String,
        direction: PlaybackMediaSelectionDirection,
        liveContainerWidth: CGFloat? = nil
    ) -> String? {
        let resolvedColumns: Int = if let maxColumns, let liveContainerWidth, liveContainerWidth > 0 {
            LibraryMediaCardGridLayout.gridColumnCount(containerWidth: liveContainerWidth, maxColumns: maxColumns)
        } else {
            columnCount
        }
        guard let cardID = AccessibilityNodeID.workbenchMediaCardID(from: nodeID),
              let idx = orderedCardIDs.firstIndex(of: cardID),
              let next = PlaybackMediaSelectionStore.targetIndex(
                  from: idx, direction: direction, orderedItemIDs: orderedCardIDs,
                  availableItemIDs: availableCardIDs, columnCount: resolvedColumns, sectionItemCounts: sectionItemCounts
              )
        else { return nil }
        return AccessibilityNodeID.workbenchMediaCard(orderedCardIDs[next])
    }
}

enum AccessibilityRangeSource: Equatable {
    case slots([String], grid: WorkbenchMediaGridDescriptor? = nil)
    case subtitleTable(SubtitleTableAccessibilityRange)

    static func grid(_ descriptor: WorkbenchMediaGridDescriptor) -> Self { .slots(descriptor.slotIDs, grid: descriptor) }
    var gridDescriptor: WorkbenchMediaGridDescriptor? { if case .slots(_, let g) = self { return g }; return nil }
    var isEmpty: Bool { switch self { case .slots(let ids, _): ids.isEmpty; case .subtitleTable(let t): t.isEmpty } }
    func contains(_ id: String) -> Bool { switch self { case .slots(let ids, _): ids.contains(id); case .subtitleTable(let t): t.contains(id) } }
    func firstSlotID() -> String? { switch self { case .slots(let ids, _): ids.first; case .subtitleTable(let t): t.firstSlotID() } }
    func lastSlotID() -> String? { switch self { case .slots(let ids, _): ids.last; case .subtitleTable(let t): t.lastSlotID() } }
    func step(from id: String, forward: Bool) -> String? {
        switch self {
        case .slots(let ids, _):
            guard let i = ids.firstIndex(of: id) else { return nil }
            let next = forward ? i + 1 : i - 1
            return ids.indices.contains(next) ? ids[next] : nil
        case .subtitleTable(let t):
            return t.step(from: id, forward: forward)
        }
    }
}

@MainActor
final class WorkbenchAccessibilityCoordinator: ObservableObject {
    @Published private(set) var mainFocus: MainWindowAccessibilityFocus?
    @Published private(set) var settingsFocus: SettingsAccessibilityFocusState?

    var onMainFocusChanged: ((MainWindowAccessibilityFocus?) -> Void)?

    /// Closure registered by `SchemaWorkbenchSearchToolbar` to exit batch
    /// selection mode via single-key secondary exit.
    var onExitTableSelectionMode: (() -> Void)?

    /// Whether the active Workbench table (`Search` or `Excerpt` Detail) is
    /// currently in batch selection mode (`Select Mode`).
    var isTableInSelectionMode: Bool = false

    @MainActor
    struct RegisteredNode {
        let ownerToken: ObjectIdentifier
        weak var view: NSView?
        var revealBox: AccessibilityRevealContainerBox?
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
        weak var view: NSView?
        var section: Int
        var group: Int
        var subOrder: Int
        var source: AccessibilityRangeSource
        var reveal: (_ nodeID: String, _ forward: Bool) -> Void
        var onFocusChange: ((_ nodeID: String?) -> Void)?
        var onActivateSlot: ((_ nodeID: String) -> Bool)?
    }

    private struct RegisteredTextInput {
        let ownerToken: ObjectIdentifier?
        weak var host: (any WorkbenchAccessibilityTextInputHost)?
        let isEnabled: () -> Bool
        let setFocused: (_ focused: Bool, _ selectsAll: Bool) -> Void
        let isCurrentlyFocused: () -> Bool
    }

    private var mountedNodes: [AccessibilityScope: [String: RegisteredNode]] = [:]
    private var ranges: [AccessibilityScope: [String: RegisteredRange]] = [:]
    private var textInputs: [ScopedTextInputKey: RegisteredTextInput] = [:]
    private var activeTextInputs: Set<ScopedTextInputKey> = []
    private var pendingTextInputFocus: [ScopedTextInputKey: Bool] = [:]
    private var pendingReconcileScopes: Set<AccessibilityScope> = []
    private var pendingUnmountedRevealFocus: ScopedAccessibilityFocus?

    /// Explicit window hosts wired by AppDelegate so background unfocus never depends on activeKeyWindow.
    weak var mainWindow: NSWindow?
    weak var settingsWindow: NSWindow?

    // MARK: - Window-Scoped Focus Queries

    var isActive: Bool {
        isWorkbenchActive
    }

    var isWorkbenchActive: Bool {
        mainFocus?.scope == .workbench
    }

    var isDialogActive: Bool {
        if case .dialog = mainFocus?.scope {
            return true
        }
        return false
    }

    var activeDialogID: WorkbenchDialogAccessibilityID? {
        if case .dialog(let id) = mainFocus?.scope {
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
        case .dialog, .workbench, .playerStage, .playbackOverlay, .commandPanel:
            return false
        }
    }

    var isSettingsDialogActive: Bool {
        settingsFocus?.scope == .dialog(.settingsConfirmation)
    }

    var isPlaybackActive: Bool {
        mainFocus?.scope.isPlayback == true
    }

    var focusedPlaybackScope: AccessibilityScope? {
        guard let scope = mainFocus?.scope, scope.isPlayback else {
            return nil
        }
        return scope
    }

    var focusedWorkbenchSelectedCardID: String? {
        guard let current = mainFocus, current.scope == .workbench else {
            return nil
        }
        return mediaGridDescriptor(containing: current.nodeID, in: .workbench)?.selectedCardID(for: current.nodeID)
    }

    func isSelectAreaFocused(in scope: AccessibilityScope) -> Bool {
        guard let current = mainFocus, current.scope == scope else {
            return false
        }
        if mediaGridDescriptor(containing: current.nodeID, in: scope) != nil {
            return true
        }
        if scope == .commandPanel(.root),
           AccessibilityNodeID.commandPanelRootOptionOrdinal(from: current.nodeID) != nil
        {
            return true
        }
        return false
    }

    var isWorkbenchSelectAreaFocused: Bool {
        isSelectAreaFocused(in: .workbench)
    }

    var isPlaybackSelectAreaFocused: Bool {
        guard let scope = focusedPlaybackScope else {
            return false
        }
        return isSelectAreaFocused(in: scope)
    }

    func focusedNodeID(in scope: AccessibilityScope) -> String? {
        switch scope.windowDomain {
        case .mainDialog:
            guard let mainFocus, mainFocus.scope == scope else {
                return nil
            }
            return mainFocus.nodeID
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

    private func mediaGridEntry(
        containing nodeID: String,
        in scope: AccessibilityScope
    ) -> (descriptor: WorkbenchMediaGridDescriptor, view: NSView?)? {
        for range in (ranges[scope] ?? [:]).values where range.source.contains(nodeID) {
            if let descriptor = range.source.gridDescriptor {
                return (descriptor, range.view)
            }
        }
        return nil
    }

    private func mediaGridDescriptor(
        containing nodeID: String,
        in scope: AccessibilityScope
    ) -> WorkbenchMediaGridDescriptor? {
        mediaGridEntry(containing: nodeID, in: scope)?.descriptor
    }

    private func syncMainScopedTransition(
        from previous: MainWindowAccessibilityFocus?,
        to next: MainWindowAccessibilityFocus?
    ) {
        let isSameScopedFocus = previous == next

        if let previous, !isSameScopedFocus {
            mountedNodes[previous.scope]?[previous.nodeID]?.onVisualFocusChange(false)
            for range in (ranges[previous.scope] ?? [:]).values where range.source.contains(previous.nodeID) {
                if let next, next.scope == previous.scope, range.source.contains(next.nodeID) { continue }
                range.onFocusChange?(nil)
            }
        }
        if let next {
            for range in (ranges[next.scope] ?? [:]).values where range.source.contains(next.nodeID) {
                range.onFocusChange?(next.nodeID)
            }
        }
        if next?.scope == .workbench || previous?.scope == .workbench {
            let selectedCardID: String? = {
                guard let next, next.scope == .workbench,
                      let descriptor = mediaGridDescriptor(containing: next.nodeID, in: .workbench)
                else { return nil }
                if !isSameScopedFocus { PointerHoverScrollState.shared.noteSelectionMovedByKeyboardOrController() }
                return descriptor.selectedCardID(for: next.nodeID)
            }()
            CardHighlightModel.broadcastWorkbenchAccessibilitySelectedCardChanged(selectedCardID)
        }
    }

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
        syncMainScopedTransition(from: previous, to: next)
        onMainFocusChanged?(mainFocus)
    }

    @discardableResult
    func clearMainFocus(keepTextInputFocus: Bool = true) -> Bool {
        if pendingUnmountedRevealFocus?.scope.windowDomain == .mainDialog {
            pendingUnmountedRevealFocus = nil
        }
        let previous = mainFocus
        let hadFocus = previous != nil
        if hadFocus {
            mainFocus = nil
        }
        syncMainScopedTransition(from: previous, to: nil)
        if !keepTextInputFocus {
            unfocusAllTextInputs(in: .mainDialog)
        }
        if hadFocus {
            onMainFocusChanged?(nil)
        }
        return hadFocus
    }

    @discardableResult
    func clearSettingsFocus(keepTextInputFocus: Bool = true) -> Bool {
        if pendingUnmountedRevealFocus?.scope.windowDomain == .settings {
            pendingUnmountedRevealFocus = nil
        }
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

    private static func orderedBlocks(from items: [AccessibilityGeometryItem]) -> [AccessibilityGeometryPayload] {
        let validItems = items.filter { item in
            !item.frame.isNull && item.frame.width > 0 && item.frame.height > 0 && !item.payload.isEmpty
        }
        guard !validItems.isEmpty else { return [] }
        var result: [AccessibilityGeometryPayload] = []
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
                        result.append(single.payload)
                        continue
                    }
                    for group in Set(block.items.map(\.group)).sorted() {
                        for itemRow in clusterIntoRows(block.items.filter { $0.group == group }, rect: \.frame) {
                            itemRow.sorted { byVisualRowPos($0.frame, $0.subOrder, $1.frame, $1.subOrder) }.forEach {
                                result.append($0.payload)
                            }
                        }
                    }
                }
            }
        }
        return result
    }

    static func resolveOrderedNodeIDs(from items: [AccessibilityGeometryItem]) -> [String] {
        var result: [String] = []
        for payload in orderedBlocks(from: items) {
            switch payload {
            case .node(let id): result.append(id)
            case .range(.slots(let slotIDs, _)): result.append(contentsOf: slotIDs)
            case .range(.subtitleTable): break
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

    static func isProbeVisibleInViewport(
        _ view: NSView,
        revealBox: AccessibilityRevealContainerBox? = nil
    ) -> Bool {
        guard view.window != nil, !view.isHiddenOrHasHiddenAncestor, view.bounds.width > 0, view.bounds.height > 0 else { return false }
        var visible = view.bounds.intersection(view.visibleRect), ancestor = view.superview
        while let current = ancestor {
            if let sv = current as? NSScrollView {
                visible = visible.intersection(view.convert(sv.contentView.bounds, from: sv.contentView))
            }
            ancestor = current.superview
        }
        if let customWindowRect = revealBox?.visibleWindowRect?() {
            visible = visible.intersection(view.convert(customWindowRect, from: nil))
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

    func registerMountedNode(_ nodeID: String, in scope: AccessibilityScope, node: RegisteredNode) {
        mountedNodes[scope, default: [:]][nodeID] = node
        if !node.isEnabled && isScopedNodeFocused(nodeID, in: scope) {
            scheduleReconcileScope(scope)
        }
    }

    func unregisterMountedNode(_ nodeID: String, in scope: AccessibilityScope, ownerToken: ObjectIdentifier) {
        guard mountedNodes[scope]?[nodeID]?.ownerToken == ownerToken else { return }
        mountedNodes[scope]?.removeValue(forKey: nodeID)
        if mountedNodes[scope]?.isEmpty == true { mountedNodes.removeValue(forKey: scope) }
        if isScopedNodeFocused(nodeID, in: scope) { scheduleReconcileScope(scope) }
    }

    func registerRange(
        _ rangeID: String,
        in scope: AccessibilityScope,
        ownerToken: ObjectIdentifier,
        view: NSView?,
        section: Int,
        group: Int = 0,
        subOrder: Int = 0,
        source: AccessibilityRangeSource,
        reveal: @escaping (_ nodeID: String, _ forward: Bool) -> Void,
        onFocusChange: ((_ nodeID: String?) -> Void)? = nil,
        onActivateSlot: ((_ nodeID: String) -> Bool)? = nil
    ) {
        let previousSource = ranges[scope]?[rangeID]?.source
        ranges[scope, default: [:]][rangeID] = RegisteredRange(
            ownerToken: ownerToken,
            view: view,
            section: section,
            group: group,
            subOrder: subOrder,
            source: source,
            reveal: reveal,
            onFocusChange: onFocusChange,
            onActivateSlot: onActivateSlot
        )
        if let focusedID = focusedNodeID(in: scope) {
            let droppedFromUpdatedRange = previousSource?.contains(focusedID) == true && !source.contains(focusedID)
            let newlyCoveredByRange = mountedNodes[scope]?[focusedID] == nil && source.contains(focusedID)
            if droppedFromUpdatedRange || newlyCoveredByRange {
                scheduleReconcileScope(scope)
            }
        }
    }

    func unregisterRange(_ rangeID: String, in scope: AccessibilityScope, ownerToken: ObjectIdentifier) {
        guard ranges[scope]?[rangeID]?.ownerToken == ownerToken else { return }
        let removedSource = ranges[scope]?.removeValue(forKey: rangeID)?.source
        if ranges[scope]?.isEmpty == true { ranges.removeValue(forKey: scope) }
        if let current = currentScopedFocus(in: scope.windowDomain), current.scope == scope {
            if let removedSource, removedSource.contains(current.nodeID) {
                scheduleReconcileScope(scope)
            }
        }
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

    private func currentScopedFocus(in domain: AccessibilityWindowDomain) -> ScopedAccessibilityFocus? {
        switch domain {
        case .mainDialog: mainFocus
        case .settings: settingsFocus
        }
    }

    private static func isViewLiveInWindow(_ view: NSView?) -> Bool { view.map { $0.window != nil && !$0.isHiddenOrHasHiddenAncestor } ?? false }

    private func snapshotOrderedBlocks(for scope: AccessibilityScope) -> [AccessibilityGeometryPayload] {
        let targetWindow = scope.windowDomain == .mainDialog ? mainWindow : settingsWindow
        var geometryItems: [AccessibilityGeometryItem] = []
        var activeRanges: [AccessibilityRangeSource] = []

        func appendGeometry(view: NSView?, section: Int, group: Int, subOrder: Int, payload: AccessibilityGeometryPayload) -> Bool {
            guard let view, let attachWindow = view.window, targetWindow == nil || attachWindow === targetWindow,
                  !view.isHiddenOrHasHiddenAncestor, let rootView = attachWindow.contentView else { return false }
            let frame = Self.flippedRect(for: view, in: rootView)
            guard frame.width > 0, frame.height > 0 else { return false }
            let scroll = Self.outermostEnclosingScrollView(for: view, upTo: rootView)
            geometryItems.append(AccessibilityGeometryItem(
                payload: payload, section: section, containerID: scroll.map(ObjectIdentifier.init),
                containerFrame: scroll.map { Self.flippedRect(for: $0, in: rootView) },
                group: group, frame: frame, subOrder: subOrder
            ))
            return true
        }

        for range in (ranges[scope] ?? [:]).values where !range.source.isEmpty {
            if appendGeometry(
                view: range.view, section: range.section, group: range.group, subOrder: range.subOrder,
                payload: .range(range.source)
            ) {
                activeRanges.append(range.source)
            }
        }
        for (nodeID, node) in mountedNodes[scope] ?? [:]
            where node.isEnabled && !activeRanges.contains(where: { $0.contains(nodeID) })
        {
            _ = appendGeometry(view: node.view, section: node.section, group: node.group, subOrder: node.subOrder, payload: .node(nodeID))
        }
        return Self.orderedBlocks(from: geometryItems)
    }

    private static func nextNodeID(in blocks: [AccessibilityGeometryPayload], current: String?, forward: Bool) -> String? {
        let nonEmpty = blocks.filter { !$0.isEmpty }
        guard !nonEmpty.isEmpty else { return nil }
        if let current, let idx = nonEmpty.firstIndex(where: { $0.contains(current) }) {
            if let stepped = nonEmpty[idx].step(from: current, forward: forward) {
                return stepped
            }
            let nextIdx = forward ? (idx + 1) % nonEmpty.count : (idx - 1 + nonEmpty.count) % nonEmpty.count
            return forward ? nonEmpty[nextIdx].firstSlotID() : nonEmpty[nextIdx].lastSlotID()
        }
        return forward ? nonEmpty.first?.firstSlotID() : nonEmpty.last?.lastSlotID()
    }

    @discardableResult
    func reconcileScopedFocus(for activeScope: AccessibilityScope?, in domain: AccessibilityWindowDomain) -> Bool {
        guard let current = currentScopedFocus(in: domain) else { return false }
        let keep: Bool = {
            guard let activeScope, current.scope == activeScope else { return false }
            if let node = mountedNodes[activeScope]?[current.nodeID] {
                return Self.isViewLiveInWindow(node.view) && node.isEnabled
            }
            return (ranges[activeScope] ?? [:]).values.contains {
                Self.isViewLiveInWindow($0.view) && $0.source.contains(current.nodeID)
            }
        }()
        return keep ? false : clearScopedFocus(in: domain, keepTextInputFocus: activeScope == current.scope)
    }

    func clearWorkbenchSidebarFocusIfNeeded() {
        guard let current = mainFocus,
              current.scope == .workbench,
              mountedNodes[.workbench]?[current.nodeID]?.section == 1
                  || current.nodeID.hasPrefix("workbench.sidebar.")
        else { return }
        _ = clearMainFocus(keepTextInputFocus: true)
    }

    func consumePendingUnmountedReveal(
        for nodeID: String,
        in scope: AccessibilityScope
    ) -> Bool {
        guard pendingUnmountedRevealFocus == ScopedAccessibilityFocus(scope: scope, nodeID: nodeID),
              isScopedNodeFocused(nodeID, in: scope)
        else {
            return false
        }
        pendingUnmountedRevealFocus = nil
        return true
    }

    @discardableResult
    func revealIfPendingAfterMount(
        for nodeID: String,
        in scope: AccessibilityScope,
        targetView: NSView?,
        performReveal: () -> Void
    ) -> Bool {
        guard let targetView,
              targetView.window != nil,
              targetView.bounds.width > 0,
              targetView.bounds.height > 0,
              let scrollView = targetView.enclosingScrollView,
              scrollView.documentVisibleRect.height > 0,
              consumePendingUnmountedReveal(for: nodeID, in: scope)
        else {
            return false
        }
        performReveal()
        return true
    }

    private static func canRevealMountedNode(_ node: RegisteredNode) -> Bool {
        let targetView = node.revealBox?.reveal != nil ? node.view : (node.revealBox?.view ?? node.view)
        guard let targetView else { return false }
        return isViewLiveInWindow(targetView) && targetView.bounds.height > 0
    }

    func setScopedFocus(_ nodeID: String?, in scope: AccessibilityScope, forwardRevealHint: Bool = true) {
        guard let nodeID else { _ = clearScopedFocus(in: scope.windowDomain, keepTextInputFocus: true); return }
        if pendingUnmountedRevealFocus?.scope.windowDomain == scope.windowDomain {
            pendingUnmountedRevealFocus = nil
        }
        let previous = currentScopedFocus(in: scope.windowDomain)
        let nextFocus = ScopedAccessibilityFocus(scope: scope, nodeID: nodeID)
        switch scope.windowDomain {
        case .mainDialog:
            setMainFocus(nextFocus)
        case .settings:
            if settingsFocus != nextFocus { settingsFocus = nextFocus }
            if let previous, previous != nextFocus {
                mountedNodes[previous.scope]?[previous.nodeID]?.onVisualFocusChange(false)
            }
        }
        let node = mountedNodes[scope]?[nodeID]
        if (node?.isTextInput == true) || (textInputs[nextFocus] != nil) {
            focusTextInput(
                nextFocus,
                isEnabled: node?.isEnabled ?? textInputs[nextFocus]?.isEnabled() ?? true,
                selectsAll: true
            )
        } else {
            unfocusAllTextInputs(in: scope.windowDomain)
        }
        if let node, previous != nextFocus { node.onVisualFocusChange(true) }
        if let mediaGridRange = ranges[scope]?.values.first(where: {
            $0.source.gridDescriptor != nil && $0.source.contains(nodeID)
        }) {
            mediaGridRange.reveal(nodeID, forwardRevealHint)
        } else if let node, Self.canRevealMountedNode(node) {
            revealMountedNode(node)
        } else if let parentID = AccessibilityNodeID.workbenchMediaParentCardNodeID(for: nodeID),
                  let parentNode = mountedNodes[scope]?[parentID],
                  let parentView = parentNode.revealBox?.view ?? parentNode.view,
                  Self.isViewLiveInWindow(parentView),
                  parentView.bounds.height > 0
        {
            revealMountedNode(parentNode)
        } else if let range = ranges[scope]?.values.first(where: { $0.source.contains(nodeID) }) {
            pendingUnmountedRevealFocus = nextFocus
            range.reveal(nodeID, forwardRevealHint)
        }
    }

    private func revealMountedNode(_ node: RegisteredNode) {
        if let customReveal = node.revealBox?.reveal, let targetView = node.view {
            customReveal(targetView)
        } else {
            (node.revealBox?.view ?? node.view)?.revealAccessibilityInEnclosingScrollView()
        }
    }

    @discardableResult
    func moveScopedFocus(forward: Bool, in scope: AccessibilityScope) -> Bool {
        guard let nextID = Self.nextNodeID(in: snapshotOrderedBlocks(for: scope), current: focusedNodeID(in: scope), forward: forward) else {
            _ = clearScopedFocus(in: scope.windowDomain, keepTextInputFocus: true)
            return false
        }
        setScopedFocus(nextID, in: scope, forwardRevealHint: forward)
        return true
    }

    @discardableResult
    func moveMediaGridFocus(
        _ direction: PlaybackMediaSelectionDirection,
        in scope: AccessibilityScope = .workbench
    ) -> Bool {
        guard let currentID = focusedNodeID(in: scope),
              let entry = mediaGridEntry(containing: currentID, in: scope)
        else {
            return false
        }
        PointerHoverScrollState.shared.noteSelectionMovedByKeyboardOrController()
        if let nextCardNodeID = entry.descriptor.targetCardNodeID(
            from: currentID,
            direction: direction,
            liveContainerWidth: entry.view?.bounds.width
        ) {
            setScopedFocus(
                nextCardNodeID,
                in: scope,
                forwardRevealHint: direction == .down || direction == .right
            )
        }
        return true
    }

    @discardableResult
    func activateFocusedNode(in scope: AccessibilityScope) -> Bool {
        guard let nodeID = focusedNodeID(in: scope) else { return false }
        if let node = mountedNodes[scope]?[nodeID] {
            guard let view = node.view, Self.isProbeVisibleInViewport(view, revealBox: node.revealBox), node.isEnabled else { return false }
            let key = ScopedTextInputKey(scope: scope, nodeID: nodeID)
            if node.isTextInput || textInputs[key] != nil {
                if !isTextInputActive(nodeID, in: scope) {
                    focusTextInput(key, isEnabled: node.isEnabled, selectsAll: true)
                }
                return true
            }
            return node.onActivate()
        }
        for range in (ranges[scope] ?? [:]).values where range.source.contains(nodeID) {
            guard let view = range.view,
                  Self.isProbeVisibleInViewport(view),
                  let activate = range.onActivateSlot
            else {
                continue
            }
            return activate(nodeID)
        }
        return false
    }

    // MARK: - Unified Text Input Registry

    func registerTextInput(
        _ nodeID: String, in scope: AccessibilityScope, ownerToken: ObjectIdentifier? = nil,
        host: (any WorkbenchAccessibilityTextInputHost)? = nil,
        isEnabled: @escaping () -> Bool = { true },
        setFocused: @escaping (_ focused: Bool, _ selectsAll: Bool) -> Void,
        isCurrentlyFocused: @escaping () -> Bool
    ) {
        let key = ScopedTextInputKey(scope: scope, nodeID: nodeID)
        textInputs[key] = RegisteredTextInput(ownerToken: ownerToken, host: host, isEnabled: isEnabled, setFocused: setFocused, isCurrentlyFocused: isCurrentlyFocused)
        if let focusedID = focusedNodeID(in: scope), focusedID != nodeID {
            activeTextInputs.remove(key); pendingTextInputFocus.removeValue(forKey: key)
            if isCurrentlyFocused() { setFocused(false, false) }
            return
        }
        if let selectsAll = pendingTextInputFocus.removeValue(forKey: key) {
            if isEnabled() { activeTextInputs.insert(key); setFocused(true, selectsAll) } else { activeTextInputs.remove(key) }
            return
        }
        if isCurrentlyFocused() { activeTextInputs.insert(key) }
    }

    func unregisterTextInput(_ nodeID: String, in scope: AccessibilityScope, ownerToken: ObjectIdentifier? = nil) {
        let key = ScopedTextInputKey(scope: scope, nodeID: nodeID)
        if let ownerToken, let existingToken = textInputs[key]?.ownerToken, existingToken != ownerToken { return }
        textInputs.removeValue(forKey: key); activeTextInputs.remove(key)
    }

    func setTextInputActive(_ nodeID: String, in scope: AccessibilityScope, isActive: Bool) {
        let key = ScopedTextInputKey(scope: scope, nodeID: nodeID)
        if isActive { activeTextInputs.insert(key) } else { activeTextInputs.remove(key); pendingTextInputFocus.removeValue(forKey: key) }
    }

    func isTextInputActive(_ nodeID: String, in scope: AccessibilityScope) -> Bool {
        let key = ScopedTextInputKey(scope: scope, nodeID: nodeID)
        return textInputs[key]?.isCurrentlyFocused() == true || activeTextInputs.contains(key)
    }

    func isTextInputRegistered(_ nodeID: String, in scope: AccessibilityScope) -> Bool {
        textInputs[ScopedTextInputKey(scope: scope, nodeID: nodeID)] != nil
    }

    func textInputHost(_ nodeID: String, in scope: AccessibilityScope) -> (any WorkbenchAccessibilityTextInputHost)? {
        textInputs[ScopedTextInputKey(scope: scope, nodeID: nodeID)]?.host
    }

    private static func matchesTextScope(_ scope: AccessibilityScope, dialogOnly: Bool) -> Bool {
        if !dialogOnly { return true }
        if case .dialog = scope { return true }
        return false
    }

    func isAnyTextInputFocused(in domain: AccessibilityWindowDomain, dialogOnly: Bool = false) -> Bool {
        activeTextInputs.contains { $0.scope.windowDomain == domain && Self.matchesTextScope($0.scope, dialogOnly: dialogOnly) }
            || textInputs.contains { $0.key.scope.windowDomain == domain && Self.matchesTextScope($0.key.scope, dialogOnly: dialogOnly) && $0.value.isCurrentlyFocused() }
    }

    func focusTextInput(_ key: ScopedTextInputKey, isEnabled: Bool = true, selectsAll: Bool = true) {
        guard isEnabled else { unfocusAllTextInputs(in: key.scope.windowDomain); return }
        unfocusAllTextInputs(in: key.scope.windowDomain, except: key)
        activeTextInputs.insert(key)
        if let textInput = textInputs[key] {
            pendingTextInputFocus.removeValue(forKey: key)
            textInput.setFocused(true, selectsAll)
        } else {
            pendingTextInputFocus[key] = selectsAll
        }
    }

    func focusTextInput(nodeID: String, in scope: AccessibilityScope, isEnabled: Bool = true, selectsAll: Bool = true) {
        focusTextInput(ScopedTextInputKey(scope: scope, nodeID: nodeID), isEnabled: isEnabled, selectsAll: selectsAll)
    }

    @discardableResult
    func exitAccessibilityFromUserEscape(in scope: AccessibilityScope) -> Bool {
        let previousNodeID = focusedNodeID(in: scope)
        let cleared = clearScopedFocus(in: scope.windowDomain, keepTextInputFocus: true)
        guard cleared else { return false }
        if scope == .workbench, previousNodeID == AccessibilityNodeID.workbenchToolbarSearchClear {
            focusTextInput(
                nodeID: AccessibilityNodeID.workbenchToolbarSearchField,
                in: .workbench,
                selectsAll: false
            )
        } else if scope == .commandPanel(.root) {
            focusTextInput(
                nodeID: AccessibilityNodeID.commandPanelSearchField,
                in: .commandPanel(.root),
                selectsAll: true
            )
        }
        return true
    }

    func unfocusAllTextInputs(in domain: AccessibilityWindowDomain, dialogOnly: Bool = false, except keptKey: ScopedTextInputKey? = nil, inWindow explicitWindow: NSWindow? = nil) {
        for key in Set(activeTextInputs).union(textInputs.keys).union(pendingTextInputFocus.keys)
            where key.scope.windowDomain == domain && Self.matchesTextScope(key.scope, dialogOnly: dialogOnly) && key != keptKey
        {
            activeTextInputs.remove(key); pendingTextInputFocus.removeValue(forKey: key); textInputs[key]?.setFocused(false, false)
        }
        guard !dialogOnly, keptKey == nil else { return }
        let targetWindow = explicitWindow ?? (domain == .mainDialog ? mainWindow : settingsWindow)
        if let targetWindow,
           targetWindow.firstResponder is NSText || targetWindow.firstResponder is NSTextField
               || (targetWindow as? CueSeekerWindow)?.hasPendingEditableFocusSnapshot == true
        { _ = targetWindow.makeFirstResponder(nil) }
    }

    func handleScopedKeyDown(
        _ event: NSEvent,
        scope: AccessibilityScope,
        in window: NSWindow?,
        hasMarkedText: Bool,
        swallowsUnfocusedReturn: Bool = false,
        includesWindowTextFocusCheck: Bool = false,
        onSecondaryExit: () -> Bool
    ) -> (handled: Bool?, wasActive: Bool, isFocusedTextInput: Bool) {
        if AccessibilityKeyDownTooltipDecision.isBareNonRepeatEscape(event) {
            _ = reconcileScopedFocus(for: scope, in: scope.windowDomain)
        }
        let wasActive = focusedNodeID(in: scope) != nil
        let isFocusedTextInput = isFocusedNodeTextInput(in: scope)
            || (includesWindowTextFocusCheck && (
                isAnyTextInputFocused(in: scope.windowDomain)
                    || CueSeekerWindow.isEditableTextInputFocused(in: window)
            ))
        let handled = Self.handleAccessibilityKeyDown(
            keyCode: event.keyCode,
            modifierFlags: event.modifierFlags,
            isRepeat: event.isARepeat,
            hasMarkedText: hasMarkedText,
            isActive: wasActive,
            isFocusedTextInput: isFocusedTextInput,
            swallowsUnfocusedReturn: swallowsUnfocusedReturn,
            moveFocus: { moveScopedFocus(forward: $0, in: scope) },
            clearFocusRing: { exitAccessibilityFromUserEscape(in: scope) },
            onSecondaryExit: onSecondaryExit,
            onActivateFocused: { activateFocusedNode(in: scope) }
        )
        return (handled: handled, wasActive: wasActive, isFocusedTextInput: isFocusedTextInput)
    }

    @discardableResult
    func handleScopedControllerButton(
        _ button: ControllerButton,
        isRepeat: Bool,
        scope: AccessibilityScope,
        window: NSWindow?,
        onSecondaryExit: () -> Bool
    ) -> Bool {
        let hasMarkedText = CueSeekerWindow.hasMarkedTextInFocusedEditor(in: window)
        if !hasMarkedText {
            _ = reconcileScopedFocus(for: scope, in: scope.windowDomain)
        }
        return Self.handleAccessibilityControllerButton(
            button,
            isRepeat: isRepeat,
            hasMarkedText: hasMarkedText,
            isActive: focusedNodeID(in: scope) != nil,
            moveFocus: { moveScopedFocus(forward: $0, in: scope) },
            clearFocusRing: { exitAccessibilityFromUserEscape(in: scope) },
            onSecondaryExit: onSecondaryExit,
            onActivateFocused: { activateFocusedNode(in: scope) }
        ) ?? false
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
    var visibleWindowRect: (() -> CGRect?)?
    var reveal: ((NSView) -> Void)?
    private var anchorLayoutHandlers: [ObjectIdentifier: () -> Void] = [:]

    func setAnchorLayoutHandler(for token: ObjectIdentifier, _ handler: (() -> Void)?) {
        anchorLayoutHandlers[token] = handler
    }

    func notifyAnchorDidLayout() {
        for handler in anchorLayoutHandlers.values {
            handler()
        }
    }
}

struct AccessibilityRevealAnchor: NSViewRepresentable {
    let box: AccessibilityRevealContainerBox

    func makeNSView(context _: Context) -> AnchorView {
        let view = AnchorView()
        view.box = box
        box.view = view
        return view
    }

    func updateNSView(_ nsView: AnchorView, context _: Context) {
        nsView.box = box
        box.view = nsView
    }

    static func dismantleNSView(_ nsView: AnchorView, coordinator _: Void) {
        if let box = nsView.box, box.view === nsView { box.view = nil }
    }

    final class AnchorView: NSView {
        weak var box: AccessibilityRevealContainerBox?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func layout() {
            super.layout()
            if window != nil, bounds.width > 0, bounds.height > 0 {
                box?.notifyAnchorDidLayout()
            }
        }
    }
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

extension NSView {
    func revealAccessibilityInEnclosingScrollView() {
        guard window != nil, bounds.width > 0, bounds.height > 0,
              let scrollView = enclosingScrollView, let documentView = scrollView.documentView
        else { return }
        let visible = scrollView.documentVisibleRect
        let viewportHeight = visible.height, contentHeight = documentView.bounds.height
        guard viewportHeight > 0, contentHeight > 0,
              let range = WorkbenchScrollViewController.topDownVerticalRange(
                  rectInDocument: documentView.convert(bounds, from: self),
                  documentBounds: documentView.bounds, isDocumentFlipped: documentView.isFlipped
              )
        else { return }
        let revealInsets = scrollView.workbenchAccessibilityRevealInsets
        let currentOffset = scrollView.scrollbarVerticalOffset(visibleRect: visible, documentView: documentView)
        guard let targetOffset = WorkbenchScrollViewController.verticalOffset(
            rowMinY: range.minY, rowMaxY: range.maxY,
            alignment: .minimal(topPadding: revealInsets.top, bottomPadding: revealInsets.bottom),
            currentOffset: currentOffset, contentHeight: contentHeight, viewportHeight: viewportHeight
        ), abs(targetOffset - currentOffset) > 0.25 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        scrollView.setScrollbarVerticalOffset(targetOffset)
        CATransaction.commit()
    }
}

fileprivate enum AccessibilityProbeKind {
    case node(isEnabled: Bool, isTextInput: Bool, revealContainer: AccessibilityRevealContainerBox?, onVisualFocusChange: (Bool) -> Void, onActivate: () -> Bool)
    case range(source: AccessibilityRangeSource, reveal: (_ nodeID: String, _ forward: Bool) -> Void, onFocusChange: ((_ nodeID: String?) -> Void)?)
}

@MainActor
fileprivate final class AccessibilityProbeView: NSView {
    weak var coordinator: WorkbenchAccessibilityCoordinator?
    var scope: AccessibilityScope?
    var entryID = "", section = 1, group = 0, subOrder = 0
    var kind: AccessibilityProbeKind = .range(source: .slots([]), reveal: { _, _ in }, onFocusChange: nil)
    private var registeredScope: AccessibilityScope?, registeredID: String?, registeredAsRange = false
    private weak var observedRevealBox: AccessibilityRevealContainerBox?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { unregister(); return }
        syncRegistration()
        if case .node = kind {
            DispatchQueue.main.async { [weak self] in self?.syncNodeFocusAfterAttach() }
        }
    }

    override func layout() {
        super.layout()
        _ = revealIfPendingAfterMount()
    }

    override func viewWillDraw() {
        super.viewWillDraw()
        _ = revealIfPendingAfterMount()
    }

    func syncRegistration() {
        guard window != nil, let coordinator, let scope, !entryID.isEmpty else { unregister(); return }
        let isRange: Bool = { if case .range = kind { return true }; return false }()
        if registeredScope != scope || registeredID != entryID || registeredAsRange != isRange { unregister() }
        registeredScope = scope; registeredID = entryID; registeredAsRange = isRange
        switch kind {
        case .node(let isEnabled, let isTextInput, let revealBox, let onVisualFocusChange, let onActivate):
            let token = ObjectIdentifier(self)
            if observedRevealBox !== revealBox {
                observedRevealBox?.setAnchorLayoutHandler(for: token, nil)
                observedRevealBox = revealBox
                revealBox?.setAnchorLayoutHandler(for: token) { [weak self] in
                    _ = self?.revealIfPendingAfterMount()
                }
            }
            coordinator.registerMountedNode(entryID, in: scope, node: .init(
                ownerToken: token, view: self, revealBox: revealBox, section: section, group: group, subOrder: subOrder,
                isEnabled: isEnabled, isTextInput: isTextInput, onVisualFocusChange: onVisualFocusChange, onActivate: onActivate
            ))
        case .range(let source, let reveal, let onFocusChange):
            observedRevealBox?.setAnchorLayoutHandler(for: ObjectIdentifier(self), nil)
            observedRevealBox = nil
            coordinator.registerRange(
                entryID, in: scope, ownerToken: ObjectIdentifier(self), view: self,
                section: section, group: group, subOrder: subOrder, source: source, reveal: reveal, onFocusChange: onFocusChange
            )
        }
    }

    func unregister() {
        observedRevealBox?.setAnchorLayoutHandler(for: ObjectIdentifier(self), nil)
        observedRevealBox = nil
        if let coordinator, let oldScope = registeredScope, let oldID = registeredID {
            let token = ObjectIdentifier(self)
            if registeredAsRange { coordinator.unregisterRange(oldID, in: oldScope, ownerToken: token) }
            else { coordinator.unregisterMountedNode(oldID, in: oldScope, ownerToken: token) }
        }
        registeredScope = nil; registeredID = nil
    }

    func revealNodeOrContainerInEnclosingScrollView() {
        if case .node(_, _, let box, _, _) = kind {
            if let customReveal = box?.reveal {
                customReveal(self)
                return
            }
            if let container = box?.view {
                container.revealAccessibilityInEnclosingScrollView()
                return
            }
        }
        revealAccessibilityInEnclosingScrollView()
    }

    @discardableResult
    private func revealIfPendingAfterMount() -> Bool {
        guard case .node(_, _, let box, _, _) = kind,
              let coordinator,
              let scope
        else {
            return false
        }
        let targetView: NSView? = box?.reveal != nil ? self : (box?.view ?? self)
        return coordinator.revealIfPendingAfterMount(for: entryID, in: scope, targetView: targetView) {
            revealNodeOrContainerInEnclosingScrollView()
        }
    }

    private func syncNodeFocusAfterAttach() {
        guard case .node(_, _, _, let onVisualFocusChange, _) = kind else { return }
        guard window != nil, let coordinator, let scope else { onVisualFocusChange(false); return }
        let focused = coordinator.isScopedNodeFocused(entryID, in: scope)
        onVisualFocusChange(focused)
        if focused { _ = revealIfPendingAfterMount() }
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
        nsView.unregister()
        nsView.kind = .range(source: .slots([]), reveal: { _, _ in }, onFocusChange: nil)
    }
}

enum WorkbenchAccessibilityFocusRingStyle: Equatable {
    case standard
    case inner
    case playerChrome
    case coverAction
}

struct WorkbenchAccessibilityFocusRingShape: View {
    let cornerRadius: CGFloat
    var isCircular = false
    var isCapsule = false
    var style: WorkbenchAccessibilityFocusRingStyle = .standard

    var body: some View {
        let lw = WorkbenchControlMetrics.redesignFocusRingWidth
        switch style {
        case .standard, .playerChrome:
            let exp = WorkbenchControlMetrics.redesignFocusRingPathExpansion
            let color = style == .playerChrome ? PlaybackTheme.focusRing : WorkbenchRedesignColors.focusRing
            Group {
                if isCircular { Circle().stroke(color, lineWidth: lw) }
                else if isCapsule { Capsule(style: .continuous).stroke(color, lineWidth: lw) }
                else { RoundedRectangle(cornerRadius: cornerRadius + exp, style: .continuous).stroke(color, lineWidth: lw) }
            }
            .padding(-exp)
            .allowsHitTesting(false)
        case .inner:
            Group {
                if isCircular { Circle().strokeBorder(WorkbenchRedesignColors.focusRing, lineWidth: lw) }
                else if isCapsule { Capsule(style: .continuous).strokeBorder(WorkbenchRedesignColors.focusRing, lineWidth: lw) }
                else { RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(WorkbenchRedesignColors.focusRing, lineWidth: lw) }
            }
            .allowsHitTesting(false)
        case .coverAction:
            let backingWidth = WorkbenchControlMetrics.redesignControlBorderWidth
            let outerOutset = lw + backingWidth
            ZStack {
                RoundedRectangle(cornerRadius: cornerRadius + outerOutset, style: .continuous)
                    .strokeBorder(WorkbenchRedesignColors.libraryCoverActionFocusRingBacking, lineWidth: backingWidth)
                    .padding(-outerOutset)
                RoundedRectangle(cornerRadius: cornerRadius + lw, style: .continuous)
                    .strokeBorder(WorkbenchRedesignColors.libraryCoverActionFocusRing, lineWidth: lw)
                    .padding(-lw)
            }
            .allowsHitTesting(false)
        }
    }
}

private struct WorkbenchAccessibilityNodeModifier: ViewModifier {
    let id: String?, section: Int?, group: Int?, subOrder: Int, isEnabledOverride: Bool?, isTextInput: Bool
    let cornerRadius: CGFloat, isCircular: Bool, isCapsule: Bool, style: WorkbenchAccessibilityFocusRingStyle
    let onAccessibilityFocusChange: ((Bool) -> Void)?, onActivate: () -> Bool

    @Environment(\.workbenchAccessibility) private var coordinator
    @Environment(\.resolvedWorkbenchAccessibilityScope) private var scope
    @Environment(\.workbenchAccessibilitySection) private var envSection
    @Environment(\.workbenchAccessibilityGroup) private var envGroup
    @Environment(\.workbenchAccessibilityRevealContainer) private var revealContainer
    @Environment(\.isEnabled) private var envIsEnabled
    @State private var isProbeFocused = false

    func body(content: Content) -> some View {
        let isActive = scope != nil && id?.isEmpty == false
        content
            .background {
                Group {
                    if let scope, let id, !id.isEmpty {
                        AccessibilityProbeRepresentable(
                            coordinator: coordinator, scope: scope, entryID: id,
                            section: section ?? envSection, group: group ?? envGroup, subOrder: subOrder,
                            kind: .node(
                                isEnabled: (isEnabledOverride ?? true) && envIsEnabled, isTextInput: isTextInput,
                                revealContainer: revealContainer,
                                onVisualFocusChange: { focused in
                                    if isProbeFocused != focused { isProbeFocused = focused }
                                    onAccessibilityFocusChange?(focused)
                                },
                                onActivate: onActivate
                            )
                        )
                        .onAppear {
                            guard let coordinator else { return }
                            let focused = coordinator.isScopedNodeFocused(id, in: scope)
                            if isProbeFocused != focused { isProbeFocused = focused }
                            onAccessibilityFocusChange?(focused)
                        }
                        .onDisappear { if isProbeFocused { isProbeFocused = false; onAccessibilityFocusChange?(false) } }
                    }
                }
                .transaction { if !isActive { $0.animation = nil } }
            }
            .overlay {
                if isActive, isProbeFocused {
                    WorkbenchAccessibilityFocusRingShape(cornerRadius: cornerRadius, isCircular: isCircular, isCapsule: isCapsule, style: style)
                }
            }
            .onChange(of: isActive) { if !$0, isProbeFocused { isProbeFocused = false; onAccessibilityFocusChange?(false) } }
    }
}

private struct WorkbenchAccessibilityRangeModifier: ViewModifier {
    let id: String, section: Int?, group: Int?, subOrder: Int
    let source: AccessibilityRangeSource
    let reveal: (_ nodeID: String, _ forward: Bool, _ scrollProxy: ScrollViewProxy?) -> Void
    let onFocusChange: ((_ nodeID: String?) -> Void)?
    @Environment(\.workbenchAccessibility) private var coordinator
    @Environment(\.resolvedWorkbenchAccessibilityScope) private var scope
    @Environment(\.workbenchAccessibilitySection) private var envSection
    @Environment(\.workbenchAccessibilityGroup) private var envGroup
    @Environment(\.workbenchScrollProxy) private var scrollProxy

    func body(content: Content) -> some View {
        content.background {
            if let scope {
                AccessibilityProbeRepresentable(
                    coordinator: coordinator, scope: scope, entryID: id,
                    section: section ?? envSection, group: group ?? envGroup, subOrder: subOrder,
                    kind: .range(source: source, reveal: { reveal($0, $1, scrollProxy) }, onFocusChange: onFocusChange)
                )
            }
        }
    }
}

private struct WorkbenchAccessibilityRevealContainerModifier: ViewModifier {
    @State private var revealBox = AccessibilityRevealContainerBox()

    func body(content: Content) -> some View {
        content
            .environment(\.workbenchAccessibilityRevealContainer, revealBox)
            .background(AccessibilityRevealAnchor(box: revealBox))
    }
}

extension View {
    func workbenchAccessibilityRevealContainer() -> some View {
        modifier(WorkbenchAccessibilityRevealContainerModifier())
    }

    func workbenchAccessibilityNode(
        id: String, section: Int? = nil, group: Int? = nil, subOrder: Int = 0,
        isEnabled: Bool? = nil, isTextInput: Bool = false,
        cornerRadius: CGFloat = WorkbenchControlMetrics.redesignCornerRadius,
        isCircular: Bool = false, isCapsule: Bool = false, isPlayerChrome: Bool = false,
        onAccessibilityFocusChange: ((Bool) -> Void)? = nil,
        onActivate: @escaping () -> Bool = { false }
    ) -> some View {
        workbenchControlAccessibility(
            nodeID: id, section: section, group: group, subOrder: subOrder, isEnabled: isEnabled,
            isTextInput: isTextInput, cornerRadius: cornerRadius, isCircular: isCircular, isCapsule: isCapsule,
            isPlayerChrome: isPlayerChrome, onAccessibilityFocusChange: onAccessibilityFocusChange, onActivate: onActivate
        )
    }

    func workbenchAccessibilityFocusRange(
        id: String, section: Int? = nil, group: Int? = nil, subOrder: Int = 0,
        source: AccessibilityRangeSource,
        onFocusChange: ((_ nodeID: String?) -> Void)? = nil,
        reveal: @escaping (_ nodeID: String, _ forward: Bool) -> Void = { _, _ in }
    ) -> some View {
        modifier(WorkbenchAccessibilityRangeModifier(
            id: id, section: section, group: group, subOrder: subOrder,
            source: source, reveal: { id, forward, _ in reveal(id, forward) }, onFocusChange: onFocusChange
        ))
    }

    func workbenchAccessibilityFocusRange(
        id: String, section: Int? = nil, group: Int? = nil, subOrder: Int = 0,
        slots: [String],
        onFocusChange: ((_ nodeID: String?) -> Void)? = nil,
        reveal: @escaping (_ nodeID: String, _ forward: Bool) -> Void = { _, _ in }
    ) -> some View {
        workbenchAccessibilityFocusRange(
            id: id, section: section, group: group, subOrder: subOrder,
            source: .slots(slots), onFocusChange: onFocusChange, reveal: reveal
        )
    }

    func workbenchAccessibilityFocusRange(
        id: String, section: Int? = nil, group: Int? = nil, subOrder: Int = 0,
        source: AccessibilityRangeSource,
        onFocusChange: ((_ nodeID: String?) -> Void)? = nil,
        revealItemID: @escaping (String) -> String?
    ) -> some View {
        modifier(WorkbenchAccessibilityRangeModifier(
            id: id, section: section, group: group, subOrder: subOrder,
            source: source,
            reveal: { nodeID, forward, scrollProxy in
                if let itemID = revealItemID(nodeID) {
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        scrollProxy?.scrollTo(itemID, anchor: forward ? .bottom : .top)
                    }
                }
            },
            onFocusChange: onFocusChange
        ))
    }

    func workbenchControlAccessibility(
        nodeID: String?, section: Int? = nil, group: Int? = nil, subOrder: Int = 0,
        isEnabled: Bool? = nil, isTextInput: Bool = false,
        cornerRadius: CGFloat = WorkbenchControlMetrics.redesignCornerRadius,
        isCircular: Bool = false, isCapsule: Bool = false, isPlayerChrome: Bool = false,
        focusRingStyle: WorkbenchAccessibilityFocusRingStyle? = nil,
        onAccessibilityFocusChange: ((Bool) -> Void)? = nil,
        onActivate: @escaping () -> Bool = { false }
    ) -> some View {
        modifier(WorkbenchAccessibilityNodeModifier(
            id: nodeID, section: section, group: group, subOrder: subOrder, isEnabledOverride: isEnabled,
            isTextInput: isTextInput, cornerRadius: cornerRadius,
            isCircular: isCircular, isCapsule: isCapsule,
            style: focusRingStyle ?? (isPlayerChrome ? .playerChrome : .standard),
            onAccessibilityFocusChange: onAccessibilityFocusChange, onActivate: onActivate
        ))
    }
}
