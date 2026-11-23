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
    case settingsPage
    case settingsColorPopover(SettingsSubtitleCategory.ColorFieldID)
    case dialog(WorkbenchDialogAccessibilityID)

    var windowDomain: AccessibilityWindowDomain {
        switch self {
        case .settingsPage, .settingsColorPopover, .dialog(.settingsConfirmation): .settings
        case .workbench, .dialog: .mainDialog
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

    static let workbenchTopbarSidebarToggle = "workbench.topbar.sidebarToggle"
    static let workbenchTopbarBack = "workbench.topbar.back"
    static let workbenchTopbarForward = "workbench.topbar.forward"
    static func workbenchTopbarRecentSegment(_ section: WorkbenchRecentSection) -> String {
        "workbench.topbar.recent.\(section.rawValue)"
    }
    static let workbenchTopbarTasks = "workbench.topbar.tasks"
    static let workbenchTopbarSettings = "workbench.topbar.settings"
    static func workbenchSidebarItem(_ mode: WorkbenchPanelMode) -> String { "workbench.sidebar.\(mode.rawValue)" }

    static let workbenchNoFolderGoToFile = "workbench.empty.noFolderGoToFile"
    static let workbenchToolbarSearchField = "workbench.toolbar.searchField"
    static let workbenchToolbarSearchClear = "workbench.toolbar.searchClear"
    static let workbenchToolbarFilter = "workbench.toolbar.filter"
    static let workbenchToolbarSort = "workbench.toolbar.sort"
    static let workbenchToolbarExitSelection = "workbench.toolbar.exitSelection"
    static func workbenchToolbarSelectionAction(_ actionID: String) -> String {
        "workbench.toolbar.selection.\(actionID)"
    }
    static let workbenchExcerptNewList = "workbench.excerpt.newList"
    static let workbenchCoverSummaryPrimary = "workbench.coverSummary.primary"
    static let workbenchCoverSummarySecondary = "workbench.coverSummary.secondary"
    static let workbenchCoverSummaryMore = "workbench.coverSummary.more"

    static let workbenchFileAddFolder = "workbench.file.addFolder"
    static let workbenchFileIndexAll = "workbench.file.indexAll"
    static let workbenchFileStatusIndicator = "workbench.file.statusIndicator"
    static func workbenchFileBreadcrumb(_ id: String) -> String { "workbench.file.breadcrumb.\(id)" }
    static func workbenchFileCard(_ path: String) -> String { "workbench.file.card.\(path)" }
    static func workbenchFileCardMore(_ path: String) -> String { "workbench.file.cardMore.\(path)" }
    static func workbenchFileRowMore(_ path: String) -> String { "workbench.file.rowMore.\(path)" }

    static func workbenchMediaCard(_ cardID: String) -> String { "workbench.media.card.\(cardID)" }
    static func workbenchMediaCardMore(_ cardID: String) -> String { "workbench.media.cardMore.\(cardID)" }

    static let workbenchTableHeaderCheckbox = "workbench.table.header.checkbox"
    static func workbenchTableRowCheckbox(_ row: Int) -> String { "workbench.table.row.\(row).checkbox" }
    static func workbenchTableRowCueText(_ row: Int) -> String { "workbench.table.row.\(row).cues" }
    static func workbenchTableRowActionButton(_ row: Int) -> String { "workbench.table.row.\(row).action" }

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

@MainActor
protocol WorkbenchAccessibilityScrollableViewport: NSView {
    func visibleAccessibilityRect(in descendant: NSView) -> CGRect
    func revealAccessibilityDescendant(_ descendant: NSView)
}

enum SubtitleTableAccessibilitySlot: Equatable {
    case headerCheckbox
    case rowCheckbox(Int)
    case rowCueText(Int)
    case rowActionButton(Int)

    var nodeID: String {
        switch self {
        case .headerCheckbox:
            AccessibilityNodeID.workbenchTableHeaderCheckbox
        case .rowCheckbox(let row):
            AccessibilityNodeID.workbenchTableRowCheckbox(row)
        case .rowCueText(let row):
            AccessibilityNodeID.workbenchTableRowCueText(row)
        case .rowActionButton(let row):
            AccessibilityNodeID.workbenchTableRowActionButton(row)
        }
    }

    var tableRowIndex: Int? {
        switch self {
        case .headerCheckbox:
            nil
        case .rowCheckbox(let row), .rowCueText(let row), .rowActionButton(let row):
            row
        }
    }

    init?(nodeID: String) {
        if nodeID == AccessibilityNodeID.workbenchTableHeaderCheckbox {
            self = .headerCheckbox
            return
        }
        let prefix = "workbench.table.row."
        guard nodeID.hasPrefix(prefix) else { return nil }
        let remainder = nodeID.dropFirst(prefix.count)
        guard let dotIndex = remainder.firstIndex(of: "."),
              let row = Int(remainder[..<dotIndex]),
              row >= 0
        else {
            return nil
        }
        switch remainder[remainder.index(after: dotIndex)...] {
        case "checkbox":
            self = .rowCheckbox(row)
        case "cues":
            self = .rowCueText(row)
        case "action":
            self = .rowActionButton(row)
        default:
            return nil
        }
    }
}

struct SubtitleTableAccessibilityRange: Equatable {
    let hasHeaderSelectAll: Bool
    let rowCount: Int
    let isSelectionMode: Bool
    let unavailableRows: Set<Int>

    var isEmpty: Bool {
        firstSlotID() == nil
    }

    func contains(_ nodeID: String) -> Bool {
        guard let slot = SubtitleTableAccessibilitySlot(nodeID: nodeID) else { return false }
        return contains(slot)
    }

    func contains(_ slot: SubtitleTableAccessibilitySlot) -> Bool {
        switch slot {
        case .headerCheckbox:
            return hasHeaderSelectAll
        case .rowCheckbox(let row):
            return row >= 0 && row < rowCount && !unavailableRows.contains(row)
        case .rowCueText(let row):
            return !isSelectionMode && row >= 0 && row < rowCount && !unavailableRows.contains(row)
        case .rowActionButton(let row):
            return !isSelectionMode && row >= 0 && row < rowCount
        }
    }

    func firstSlotID() -> String? {
        if hasHeaderSelectAll {
            return AccessibilityNodeID.workbenchTableHeaderCheckbox
        }
        return firstRowSlot(from: 0)?.nodeID
    }

    func lastSlotID() -> String? {
        if isSelectionMode {
            if let row = lastSelectableRow(upTo: rowCount - 1) {
                return AccessibilityNodeID.workbenchTableRowCheckbox(row)
            }
        } else if rowCount > 0 {
            return AccessibilityNodeID.workbenchTableRowActionButton(rowCount - 1)
        }
        return hasHeaderSelectAll ? AccessibilityNodeID.workbenchTableHeaderCheckbox : nil
    }

    func step(from nodeID: String, forward: Bool) -> String? {
        guard let slot = SubtitleTableAccessibilitySlot(nodeID: nodeID),
              contains(slot)
        else {
            return nil
        }
        if forward {
            return nextSlot(after: slot)?.nodeID
        }
        return previousSlot(before: slot)?.nodeID
    }

    private func firstSelectableRow(from startRow: Int) -> Int? {
        guard startRow < rowCount else { return nil }
        for row in max(0, startRow)..<rowCount where !unavailableRows.contains(row) {
            return row
        }
        return nil
    }

    private func lastSelectableRow(upTo endRow: Int) -> Int? {
        guard endRow >= 0 else { return nil }
        for row in (0...min(endRow, rowCount - 1)).reversed() where !unavailableRows.contains(row) {
            return row
        }
        return nil
    }

    private func firstRowSlot(from startRow: Int) -> SubtitleTableAccessibilitySlot? {
        guard startRow < rowCount else { return nil }
        if isSelectionMode {
            return firstSelectableRow(from: startRow).map { .rowCheckbox($0) }
        }
        return unavailableRows.contains(startRow)
            ? .rowActionButton(startRow)
            : .rowCheckbox(startRow)
    }

    private func nextSlot(after slot: SubtitleTableAccessibilitySlot) -> SubtitleTableAccessibilitySlot? {
        switch slot {
        case .headerCheckbox:
            return firstRowSlot(from: 0)
        case .rowCheckbox(let row):
            if isSelectionMode {
                return firstSelectableRow(from: row + 1).map { .rowCheckbox($0) }
            }
            return .rowCueText(row)
        case .rowCueText(let row):
            return .rowActionButton(row)
        case .rowActionButton(let row):
            return firstRowSlot(from: row + 1)
        }
    }

    private func previousSlot(before slot: SubtitleTableAccessibilitySlot) -> SubtitleTableAccessibilitySlot? {
        switch slot {
        case .headerCheckbox:
            return nil
        case .rowCheckbox(let row):
            if isSelectionMode {
                if let prevRow = lastSelectableRow(upTo: row - 1) {
                    return .rowCheckbox(prevRow)
                }
            } else if row > 0 {
                return .rowActionButton(row - 1)
            }
            return hasHeaderSelectAll ? .headerCheckbox : nil
        case .rowCueText(let row):
            return .rowCheckbox(row)
        case .rowActionButton(let row):
            if !unavailableRows.contains(row) {
                return .rowCueText(row)
            }
            if row > 0 {
                return .rowActionButton(row - 1)
            }
            return hasHeaderSelectAll ? .headerCheckbox : nil
        }
    }
}

struct WorkbenchMediaGridDescriptor: Equatable {
    struct Item: Equatable {
        let cardID: String
        let isAvailable: Bool

        var cardNodeID: String { AccessibilityNodeID.workbenchMediaCard(cardID) }
        var moreNodeID: String? { isAvailable ? AccessibilityNodeID.workbenchMediaCardMore(cardID) : nil }
    }

    let items: [Item]
    let columnCount: Int
    let sectionItemCounts: [Int]?

    init(
        items: [Item],
        columnCount: Int,
        sectionItemCounts: [Int]? = nil
    ) {
        self.items = items
        self.columnCount = max(1, columnCount)
        self.sectionItemCounts = sectionItemCounts
    }

    var isEmpty: Bool { items.isEmpty }

    func contains(_ nodeID: String) -> Bool {
        guard let cardID = AccessibilityNodeID.workbenchMediaCardID(from: nodeID),
              let item = items.first(where: { $0.cardID == cardID })
        else {
            return false
        }
        return nodeID == item.cardNodeID || nodeID == item.moreNodeID
    }

    func selectedCardID(for nodeID: String) -> String? {
        guard let cardID = AccessibilityNodeID.workbenchMediaCardID(from: nodeID),
              let item = items.first(where: { $0.cardID == cardID }),
              nodeID == item.cardNodeID || nodeID == item.moreNodeID
        else {
            return nil
        }
        return item.isAvailable ? cardID : nil
    }

    func firstSlotID() -> String? {
        items.first?.cardNodeID
    }

    func lastSlotID() -> String? {
        guard let last = items.last else { return nil }
        return last.moreNodeID ?? last.cardNodeID
    }

    func step(from nodeID: String, forward: Bool) -> String? {
        guard let cardID = AccessibilityNodeID.workbenchMediaCardID(from: nodeID),
              let idx = items.firstIndex(where: { $0.cardID == cardID })
        else {
            return nil
        }
        let item = items[idx]
        if nodeID == item.cardNodeID {
            if forward {
                return item.moreNodeID ?? (items.indices.contains(idx + 1) ? items[idx + 1].cardNodeID : nil)
            }
            guard items.indices.contains(idx - 1) else { return nil }
            let prev = items[idx - 1]
            return prev.moreNodeID ?? prev.cardNodeID
        }
        if nodeID == item.moreNodeID {
            if forward {
                return items.indices.contains(idx + 1) ? items[idx + 1].cardNodeID : nil
            }
            return item.cardNodeID
        }
        return nil
    }

    var slotsForExpansion: [String] {
        var result: [String] = []
        result.reserveCapacity(items.count * 2)
        for item in items {
            result.append(item.cardNodeID)
            if let moreNodeID = item.moreNodeID {
                result.append(moreNodeID)
            }
        }
        return result
    }

    @MainActor
    func targetCardNodeID(
        from nodeID: String,
        direction: PlaybackMediaSelectionDirection
    ) -> String? {
        guard let currentCardID = AccessibilityNodeID.workbenchMediaCardID(from: nodeID),
              let currentIndex = items.firstIndex(where: { $0.cardID == currentCardID })
        else {
            return nil
        }
        let orderedCardIDs = items.map(\.cardID)
        let availableIDs = Set(items.lazy.filter(\.isAvailable).map(\.cardID))
        guard let targetIndex = PlaybackMediaSelectionStore.targetIndex(
            from: currentIndex,
            direction: direction,
            orderedItemIDs: orderedCardIDs,
            availableItemIDs: availableIDs,
            columnCount: columnCount,
            sectionItemCounts: sectionItemCounts
        ) else {
            return nil
        }
        return items[targetIndex].cardNodeID
    }
}

enum AccessibilityRangeSource: Equatable {
    case slots([String])
    case grid(WorkbenchMediaGridDescriptor)
    case subtitleTable(SubtitleTableAccessibilityRange)

    var isEmpty: Bool {
        switch self {
        case .slots(let ids): ids.isEmpty
        case .grid(let grid): grid.isEmpty
        case .subtitleTable(let table): table.isEmpty
        }
    }

    var slotsForExpansion: [String] {
        switch self {
        case .slots(let ids):
            return ids
        case .grid(let grid):
            return grid.slotsForExpansion
        case .subtitleTable(let table):
            guard !table.isEmpty else { return [] }
            var ids: [String] = []
            if table.hasHeaderSelectAll {
                ids.append(AccessibilityNodeID.workbenchTableHeaderCheckbox)
            }
            for row in 0..<table.rowCount {
                let isUnavailable = table.unavailableRows.contains(row)
                if table.isSelectionMode {
                    if !isUnavailable {
                        ids.append(AccessibilityNodeID.workbenchTableRowCheckbox(row))
                    }
                } else {
                    if !isUnavailable {
                        ids.append(AccessibilityNodeID.workbenchTableRowCheckbox(row))
                        ids.append(AccessibilityNodeID.workbenchTableRowCueText(row))
                    }
                    ids.append(AccessibilityNodeID.workbenchTableRowActionButton(row))
                }
            }
            return ids
        }
    }

    func contains(_ nodeID: String) -> Bool {
        switch self {
        case .slots(let ids): ids.contains(nodeID)
        case .grid(let grid): grid.contains(nodeID)
        case .subtitleTable(let table): table.contains(nodeID)
        }
    }

    func firstSlotID() -> String? {
        switch self {
        case .slots(let ids): ids.first
        case .grid(let grid): grid.firstSlotID()
        case .subtitleTable(let table): table.firstSlotID()
        }
    }

    func lastSlotID() -> String? {
        switch self {
        case .slots(let ids): ids.last
        case .grid(let grid): grid.lastSlotID()
        case .subtitleTable(let table): table.lastSlotID()
        }
    }

    func step(from nodeID: String, forward: Bool) -> String? {
        switch self {
        case .slots(let ids):
            return Self.step(in: ids, from: nodeID, forward: forward)
        case .grid(let grid):
            return grid.step(from: nodeID, forward: forward)
        case .subtitleTable(let table):
            return table.step(from: nodeID, forward: forward)
        }
    }

    private static func step(in ids: [String], from nodeID: String, forward: Bool) -> String? {
        guard let index = ids.firstIndex(of: nodeID) else { return nil }
        let nextIndex = forward ? index + 1 : index - 1
        return ids.indices.contains(nextIndex) ? ids[nextIndex] : nil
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
    case scoped(scope: AccessibilityScope, nodeID: String)
    case playback(surface: PlaybackAccessibilitySurface, target: PlaybackAccessibilityTarget)
}

enum AccessibilityActionScope: Hashable {
    case playbackOverlayCard
    case commandPanelCard
}

@MainActor
final class WorkbenchAccessibilityCoordinator: ObservableObject {
    @Published private(set) var mainFocus: MainWindowAccessibilityFocus?
    @Published private(set) var settingsFocus: SettingsAccessibilityFocusState?

    var onMainFocusChanged: ((MainWindowAccessibilityFocus?) -> Void)?

    private struct ScopedActionKey: Hashable {
        let scope: AccessibilityActionScope
        let id: String
    }

    private struct RegisteredCardMenuOpener {
        let ownerToken: ObjectIdentifier?
        let openMenu: () -> Void
    }

    private var cardMenuOpeners: [ScopedActionKey: RegisteredCardMenuOpener] = [:]

    /// Closure registered by `SchemaWorkbenchSearchToolbar` to exit batch
    /// selection mode via single-key secondary exit.
    var onExitTableSelectionMode: (() -> Void)?

    /// Closure registered by `SchemaWorkbenchSearchToolbar` to handle unmodified
    /// single-key selection shortcuts while batch selection mode is active.
    var onPerformSelectionShortcutKeyCode: ((UInt16, Bool) -> Bool)?

    /// Whether the active Workbench table (`Search` or `Excerpt` Detail) is
    /// currently in batch selection mode (`Select Mode`).
    var isTableInSelectionMode: Bool = false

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
        isWorkbenchActive
    }

    var isWorkbenchActive: Bool {
        if case .scoped(.workbench, _) = mainFocus {
            return true
        }
        return false
    }

    var isDialogActive: Bool {
        if case .scoped(.dialog, _) = mainFocus {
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
        case .dialog, .workbench:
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

    var focusedWorkbenchSelectedCardID: String? {
        guard case .scoped(.workbench, let nodeID) = mainFocus else {
            return nil
        }
        return mediaGridRange(containing: nodeID, in: .workbench)?.descriptor.selectedCardID(for: nodeID)
    }

    var isWorkbenchSelectAreaFocused: Bool {
        guard case .scoped(.workbench, let nodeID) = mainFocus else {
            return false
        }
        return mediaGridRange(containing: nodeID, in: .workbench) != nil
    }

    var isPlaybackSelectAreaFocused: Bool {
        guard let target = focusedPlaybackTarget else {
            return false
        }
        return target.overlayVideoCardID != nil
            || target.commandPanelRecentCardID != nil
            || target.commandPanelRootOptionOrdinal != nil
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

    private func mediaGridRange(
        containing nodeID: String,
        in scope: AccessibilityScope
    ) -> (descriptor: WorkbenchMediaGridDescriptor, reveal: (_ nodeID: String, _ forward: Bool) -> Void)? {
        for range in (ranges[scope] ?? [:]).values {
            if case .grid(let descriptor) = range.source, descriptor.contains(nodeID) {
                return (descriptor, range.reveal)
            }
        }
        return nil
    }

    private func syncMainScopedTransition(
        from previous: MainWindowAccessibilityFocus?,
        to next: MainWindowAccessibilityFocus?
    ) {
        let prevScoped: (scope: AccessibilityScope, nodeID: String)? = {
            if case .scoped(let s, let id) = previous { return (s, id) }
            return nil
        }()
        let nextScoped: (scope: AccessibilityScope, nodeID: String)? = {
            if case .scoped(let s, let id) = next { return (s, id) }
            return nil
        }()

        let isSameScopedFocus = prevScoped?.scope == nextScoped?.scope && prevScoped?.nodeID == nextScoped?.nodeID

        if let prevScoped, !isSameScopedFocus {
            mountedNodes[prevScoped.scope]?[prevScoped.nodeID]?.onVisualFocusChange(false)
            for range in (ranges[prevScoped.scope] ?? [:]).values where range.source.contains(prevScoped.nodeID) {
                if let nextScoped, nextScoped.scope == prevScoped.scope, range.source.contains(nextScoped.nodeID) {
                    continue
                }
                range.onFocusChange?(nil)
            }
        }

        if let nextScoped {
            for range in (ranges[nextScoped.scope] ?? [:]).values where range.source.contains(nextScoped.nodeID) {
                range.onFocusChange?(nextScoped.nodeID)
            }
            if nextScoped.scope == .workbench {
                if let grid = mediaGridRange(containing: nextScoped.nodeID, in: .workbench) {
                    if !isSameScopedFocus {
                        PointerHoverScrollState.shared.noteSelectionMovedByKeyboardOrController()
                    }
                    CardHighlightModel.broadcastWorkbenchAccessibilitySelectedCardChanged(
                        grid.descriptor.selectedCardID(for: nextScoped.nodeID)
                    )
                } else {
                    CardHighlightModel.broadcastWorkbenchAccessibilitySelectedCardChanged(nil)
                }
            } else if prevScoped?.scope == .workbench {
                CardHighlightModel.broadcastWorkbenchAccessibilitySelectedCardChanged(nil)
            }
        } else if prevScoped?.scope == .workbench {
            CardHighlightModel.broadcastWorkbenchAccessibilitySelectedCardChanged(nil)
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

        if case .scoped = previous {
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
        syncMainScopedTransition(from: previous, to: nil)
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

    private struct GeometryEntry<Payload> {
        let payload: Payload
        let section: Int
        let containerID: ObjectIdentifier?
        let containerFrame: CGRect?
        let group: Int
        let frame: CGRect
        let subOrder: Int
    }

    private static func orderedGeometryPayloads<Payload>(from validItems: [GeometryEntry<Payload>]) -> [Payload] {
        guard !validItems.isEmpty else { return [] }
        var result: [Payload] = []
        let byVisualRowPos: (CGRect, Int, CGRect, Int) -> Bool = { lRect, lSub, rRect, rSub in
            if abs(lRect.minX - rRect.minX) > 0.5 { return lRect.minX < rRect.minX }
            return lSub != rSub ? lSub < rSub : lRect.minY < rRect.minY
        }

        for section in Set(validItems.map(\.section)).sorted() {
            let sectionItems = validItems.filter { $0.section == section }
            let containerBuckets = Dictionary(grouping: sectionItems.compactMap { item -> (ObjectIdentifier, GeometryEntry<Payload>)? in
                item.containerID.map { ($0, item) }
            }, by: \.0).mapValues { $0.map(\.1) }

            var blocks: [(rect: CGRect, single: GeometryEntry<Payload>?, items: [GeometryEntry<Payload>])] = sectionItems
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
        let validItems = items.compactMap { item -> GeometryEntry<AccessibilityGeometryPayload>? in
            guard !item.frame.isNull, item.frame.width > 0, item.frame.height > 0 else { return nil }
            if case .range(let slots) = item.payload, slots.isEmpty { return nil }
            return GeometryEntry(
                payload: item.payload,
                section: item.section,
                containerID: item.containerID,
                containerFrame: item.containerFrame,
                group: item.group,
                frame: item.frame,
                subOrder: item.subOrder
            )
        }
        var result: [String] = []
        for payload in orderedGeometryPayloads(from: validItems) {
            switch payload {
            case .node(let id): result.append(id)
            case .range(let slotIDs): result.append(contentsOf: slotIDs)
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
            } else if let customViewport = current as? any WorkbenchAccessibilityScrollableViewport {
                visible = visible.intersection(customViewport.visibleAccessibilityRect(in: view))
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
        let previousSource = ranges[scope]?[rangeID]?.source
        ranges[scope, default: [:]][rangeID] = range
        if let focusedID = focusedNodeID(in: scope) {
            let droppedFromUpdatedRange = previousSource?.contains(focusedID) == true && !range.source.contains(focusedID)
            let newlyCoveredByRange = mountedNodes[scope]?[focusedID] == nil && range.source.contains(focusedID)
            if droppedFromUpdatedRange || newlyCoveredByRange {
                scheduleReconcileScope(scope)
            }
        }
    }

    fileprivate func unregisterRange(_ rangeID: String, in scope: AccessibilityScope, ownerToken: ObjectIdentifier) {
        guard ranges[scope]?[rangeID]?.ownerToken == ownerToken else { return }
        let removedSource = ranges[scope]?.removeValue(forKey: rangeID)?.source
        if ranges[scope]?.isEmpty == true { ranges.removeValue(forKey: scope) }
        if let current = currentScopedFocus(in: scope.windowDomain), current.scope == scope {
            if let removedSource, removedSource.contains(current.nodeID) {
                scheduleReconcileScope(scope)
            }
        }
    }

    func registerVirtualRange(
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
        registerRange(
            rangeID,
            in: scope,
            range: RegisteredRange(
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
        )
    }

    func unregisterVirtualRange(
        _ rangeID: String,
        in scope: AccessibilityScope,
        ownerToken: ObjectIdentifier
    ) {
        unregisterRange(rangeID, in: scope, ownerToken: ownerToken)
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

    private enum OrderedFocusBlock {
        case node(String)
        case range(AccessibilityRangeSource)

        var isEmpty: Bool {
            switch self {
            case .node: false
            case .range(let source): source.isEmpty
            }
        }

        func contains(_ nodeID: String) -> Bool {
            switch self {
            case .node(let id): id == nodeID
            case .range(let source): source.contains(nodeID)
            }
        }

        func firstSlotID() -> String? {
            switch self {
            case .node(let id): id
            case .range(let source): source.firstSlotID()
            }
        }

        func lastSlotID() -> String? {
            switch self {
            case .node(let id): id
            case .range(let source): source.lastSlotID()
            }
        }

        func step(from nodeID: String, forward: Bool) -> String? {
            switch self {
            case .node: nil
            case .range(let source): source.step(from: nodeID, forward: forward)
            }
        }
    }

    private func snapshotOrderedBlocks(for scope: AccessibilityScope) -> [OrderedFocusBlock] {
        let targetWindow = scope.windowDomain == .mainDialog ? mainWindow : settingsWindow
        var geometryItems: [GeometryEntry<OrderedFocusBlock>] = []
        var activeRanges: [AccessibilityRangeSource] = []

        func appendGeometry(view: NSView?, section: Int, group: Int, subOrder: Int, payload: OrderedFocusBlock) -> Bool {
            guard let view, let attachWindow = view.window, targetWindow == nil || attachWindow === targetWindow,
                  !view.isHiddenOrHasHiddenAncestor, let rootView = attachWindow.contentView else { return false }
            let frame = Self.flippedRect(for: view, in: rootView)
            guard frame.width > 0, frame.height > 0 else { return false }
            let scroll = Self.outermostEnclosingScrollView(for: view, upTo: rootView)
            geometryItems.append(GeometryEntry(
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
        for (nodeID, node) in mountedNodes[scope] ?? [:] where !activeRanges.contains(where: { $0.contains(nodeID) }) {
            _ = appendGeometry(view: node.view, section: node.section, group: node.group, subOrder: node.subOrder, payload: .node(nodeID))
        }
        return Self.orderedGeometryPayloads(from: geometryItems)
    }

    private static func nextNodeID(in blocks: [OrderedFocusBlock], current: String?, forward: Bool) -> String? {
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

    func snapshotOrderedNodeIDs(for scope: AccessibilityScope) -> [String] {
        var result: [String] = []
        for block in snapshotOrderedBlocks(for: scope) {
            switch block {
            case .node(let id): result.append(id)
            case .range(let source): result.append(contentsOf: source.slotsForExpansion)
            }
        }
        return result
    }

    @discardableResult
    func reconcileScopedFocus(for activeScope: AccessibilityScope?, in domain: AccessibilityWindowDomain) -> Bool {
        guard let current = currentScopedFocus(in: domain) else { return false }
        let keep: Bool = {
            guard let activeScope, current.scope == activeScope else { return false }
            if let node = mountedNodes[activeScope]?[current.nodeID], Self.isViewLiveInWindow(node.view) {
                return true
            }
            return (ranges[activeScope] ?? [:]).values.contains {
                Self.isViewLiveInWindow($0.view) && $0.source.contains(current.nodeID)
            }
        }()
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
        } else if let range = ranges[scope]?.values.first(where: { $0.source.contains(nodeID) }) {
            range.reveal(nodeID, forwardRevealHint)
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
    func moveWorkbenchGridFocus(_ direction: PlaybackMediaSelectionDirection) -> Bool {
        guard case .scoped(.workbench, let currentID) = mainFocus,
              let grid = mediaGridRange(containing: currentID, in: .workbench)
        else {
            return false
        }
        PointerHoverScrollState.shared.noteSelectionMovedByKeyboardOrController()
        if let nextCardNodeID = grid.descriptor.targetCardNodeID(from: currentID, direction: direction) {
            setScopedFocus(
                nextCardNodeID,
                in: .workbench,
                forwardRevealHint: direction == .down || direction == .right
            )
        }
        return true
    }

    @discardableResult
    func activateFocusedNode(in scope: AccessibilityScope) -> Bool {
        guard let nodeID = focusedNodeID(in: scope) else { return false }
        if let node = mountedNodes[scope]?[nodeID] {
            guard let view = node.view, Self.isProbeVisibleInViewport(view), node.isEnabled else { return false }
            let key = ScopedTextInputKey(scope: scope, nodeID: nodeID)
            if node.isTextInput || textInputs[key] != nil { focusTextInput(key, isEnabled: node.isEnabled); return true }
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

    func isAnyDialogTextInputFocused(in domain: AccessibilityWindowDomain) -> Bool {
        func isDialog(_ scope: AccessibilityScope) -> Bool {
            if case .dialog = scope { return true }
            return false
        }
        return activeTextInputs.contains { $0.scope.windowDomain == domain && isDialog($0.scope) }
            || textInputs.contains { $0.key.scope.windowDomain == domain && isDialog($0.key.scope) && $0.value.isCurrentlyFocused() }
    }

    func unfocusAllDialogTextInputs(in domain: AccessibilityWindowDomain) {
        let dialogKeys = Set(activeTextInputs.union(textInputs.keys)).filter { key in
            guard key.scope.windowDomain == domain else { return false }
            if case .dialog = key.scope { return true }
            return false
        }
        guard !dialogKeys.isEmpty else { return }
        for key in dialogKeys {
            activeTextInputs.remove(key)
            textInputs[key]?.setFocused(false)
        }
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
        var ancestor = superview
        while let current = ancestor {
            if let viewport = current as? any WorkbenchAccessibilityScrollableViewport {
                viewport.revealAccessibilityDescendant(self)
                return
            }
            ancestor = current.superview
        }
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
    case range(
        source: AccessibilityRangeSource,
        reveal: (_ nodeID: String, _ forward: Bool) -> Void,
        onFocusChange: ((_ nodeID: String?) -> Void)?,
        onActivateSlot: ((_ nodeID: String) -> Bool)?
    )
}

@MainActor
fileprivate final class AccessibilityProbeView: NSView {
    weak var coordinator: WorkbenchAccessibilityCoordinator?
    var scope: AccessibilityScope?
    var entryID = "", section = 1, group = 0, subOrder = 0
    var kind: AccessibilityProbeKind = .range(source: .slots([]), reveal: { _, _ in }, onFocusChange: nil, onActivateSlot: nil)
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
        case .range(let source, let reveal, let onFocusChange, let onActivateSlot):
            coordinator.registerRange(entryID, in: scope, range: .init(
                ownerToken: ObjectIdentifier(self), view: self, section: section, group: group, subOrder: subOrder,
                source: source, reveal: reveal, onFocusChange: onFocusChange, onActivateSlot: onActivateSlot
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
        nsView.unregister()
        nsView.kind = .range(source: .slots([]), reveal: { _, _ in }, onFocusChange: nil, onActivateSlot: nil)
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
    let id: String
    let section: Int?
    let group: Int?
    let subOrder: Int
    let source: AccessibilityRangeSource
    let reveal: (_ nodeID: String, _ forward: Bool) -> Void
    let onFocusChange: ((_ nodeID: String?) -> Void)?
    let onActivateSlot: ((_ nodeID: String) -> Bool)?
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
                    kind: .range(
                        source: source,
                        reveal: reveal,
                        onFocusChange: onFocusChange,
                        onActivateSlot: onActivateSlot
                    )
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
        workbenchAccessibilityFocusRange(
            id: id, section: section, group: group, subOrder: subOrder,
            source: .slots(slots), reveal: reveal
        )
    }

    func workbenchAccessibilityFocusRange(
        id: String, section: Int? = nil, group: Int? = nil, subOrder: Int = 0,
        source: AccessibilityRangeSource,
        reveal: @escaping (_ nodeID: String, _ forward: Bool) -> Void,
        onFocusChange: ((_ nodeID: String?) -> Void)? = nil,
        onActivateSlot: ((_ nodeID: String) -> Bool)? = nil
    ) -> some View {
        modifier(WorkbenchAccessibilityRangeModifier(
            id: id, section: section, group: group, subOrder: subOrder,
            source: source, reveal: reveal, onFocusChange: onFocusChange, onActivateSlot: onActivateSlot
        ))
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
