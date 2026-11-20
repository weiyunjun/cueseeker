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

enum SettingsNumberFieldID: String, Equatable, Hashable {
    case autoSwitchGap
    case subtitleSize
    case subtitleLetterSpacing
    case subtitleLineSpacing
    case subtitleMarginX
    case subtitleMarginY
    case subtitleOutlineWidth
    case subtitleBackgroundOpacity
    case subtitleBlur
    case subtitleShadowOpacity
    case subtitleShadowOffset
}

enum SettingsTextInputKind: Equatable, Hashable {
    case numberField(SettingsNumberFieldID)
    case subtitleColorField(SettingsSubtitleCategory.ColorFieldID)

    var settingsTarget: SettingsAccessibilityTarget {
        switch self {
        case .numberField(let id):
            return .numberField(id)
        case .subtitleColorField(let id):
            return .subtitleColorField(id)
        }
    }
}

enum SettingsAccessibilityTarget: Equatable, Hashable {
    // Topbar (L-02.1)
    case topbarBackButton
    case topbarForwardButton

    // Sidebar (L-02.2)
    case sidebarCategory(SettingsCategory)

    // General
    case appearanceMode(AppAppearanceMode)
    case hdrScreenshot
    case searchShowCueGroup
    case languageDropdown
    case deepLinkPlayFirstSearchResult

    // Play
    case playAutoPause
    case playAutoSwitch
    case numberField(SettingsNumberFieldID)
    case decodeMode(PlaybackDecodeMode)

    // Shortcuts (L-02.4)
    case shortcutRestoreDefault(PlaybackShortcutAction)

    // Subtitle (L-02.5)
    case subtitleFontDropdown
    case subtitleBold
    case subtitleItalic
    case subtitleColorTrigger(SettingsSubtitleCategory.ColorFieldID)
    case subtitleColorField(SettingsSubtitleCategory.ColorFieldID)
    case subtitleColorPreset(SettingsSubtitleCategory.ColorFieldID, Int)
    case subtitleHorizontalAlignment(SRTSubtitleStyle.HorizontalAlignment)
    case subtitleVerticalAlignment(SRTSubtitleStyle.VerticalAlignment)
    case subtitleBorderType(SRTSubtitleStyle.BorderType)
    case subtitleRestoreDefaults

    // About (L-02.6)
    case aboutUpdateAction
    case aboutRepositoryLink

    var textInputKind: SettingsTextInputKind? {
        switch self {
        case .numberField(let id):
            return .numberField(id)
        case .subtitleColorField(let id):
            return .subtitleColorField(id)
        default:
            return nil
        }
    }

    var colorWellID: SettingsSubtitleCategory.ColorFieldID? {
        switch self {
        case .subtitleColorField(let id), .subtitleColorPreset(let id, _):
            return id
        default:
            return nil
        }
    }
}

enum WorkbenchDialogTextInputKind: String, Equatable, Hashable {
    case excerptEditorName
    case excerptEditorDescription
    case renameNewName
    case remoteAddress
    case remotePort
    case remoteUsername
    case remotePassword
    case ankiFileName
    case ankiLocation

    var dialogTarget: WorkbenchDialogAccessibilityTarget {
        switch self {
        case .excerptEditorName:
            return .excerptEditorNameField
        case .excerptEditorDescription:
            return .excerptEditorDescriptionField
        case .renameNewName:
            return .renameNewNameField
        case .remoteAddress:
            return .remoteAddressField
        case .remotePort:
            return .remotePortField
        case .remoteUsername:
            return .remoteUsernameField
        case .remotePassword:
            return .remotePasswordField
        case .ankiFileName:
            return .ankiFileNameField
        case .ankiLocation:
            return .ankiLocationField
        }
    }
}

enum WorkbenchDialogAccessibilityTarget: Equatable, Hashable {
    case dialogCloseButton
    // L-06.1 Edit Cover Dialog
    case editCoverChooseImage
    case editCoverCancel
    case editCoverSave
    // L-06.2 Excerpt List Editor Dialog
    case excerptEditorChooseImage
    case excerptEditorNameField
    case excerptEditorDescriptionField
    case excerptEditorCancel
    case excerptEditorSave
    // L-06.3 Rename Dialog
    case renameNewNameField
    case renameCancel
    case renameConfirm
    // L-06.4 Remote Folder Dialogs (WebDAV / SMB / FTP / NFS)
    case remoteAddressField
    case remotePortField
    case remoteUsernameField
    case remotePasswordField
    case remoteCancel
    case remoteConnect
    case remoteBreadcrumb(String)
    case remoteFolderCard(String)
    case remoteFolderEnterButton(String)
    case remoteBack
    case remoteAdd
    // L-06.5 Export to Anki Dialog
    case ankiAddFront
    case ankiRemoveItem(AnkiExportSide, AnkiCardItem)
    case ankiAddBack
    case ankiFileNameField
    case ankiLocationField
    case ankiChooseFolderButton
    case ankiCancel
    case ankiExport
    // L-06.6 Filter Dialog
    case filterChip(CueFacetKind, String)
    case filterReset
    case filterCancel
    case filterShow
    // L-06.7 Confirmation Dialog
    case confirmationAction(String)
    // L-06.8 File Detail Dialog
    case fileDetailPairedSwitcher
    // L-06.9 Task Panel
    case taskPanelTab(TaskQueueTab)
    case taskCardActionButton(String)

    var dialogTextInputKind: WorkbenchDialogTextInputKind? {
        switch self {
        case .excerptEditorNameField:
            return .excerptEditorName
        case .excerptEditorDescriptionField:
            return .excerptEditorDescription
        case .renameNewNameField:
            return .renameNewName
        case .remoteAddressField:
            return .remoteAddress
        case .remotePortField:
            return .remotePort
        case .remoteUsernameField:
            return .remoteUsername
        case .remotePasswordField:
            return .remotePassword
        case .ankiFileNameField:
            return .ankiFileName
        case .ankiLocationField:
            return .ankiLocation
        default:
            return nil
        }
    }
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
    case dialog(id: WorkbenchDialogAccessibilityID, target: WorkbenchDialogAccessibilityTarget)
    case playback(surface: PlaybackAccessibilitySurface, target: PlaybackAccessibilityTarget)
}

enum SettingsWindowAccessibilityFocus: Equatable {
    case page(SettingsAccessibilityTarget)
    case dialog(WorkbenchDialogAccessibilityTarget)
}

enum AccessibilityActionScope: Hashable {
    case mediaCard
    case fileCard
    case taskCard
    case playbackOverlayCard
    case commandPanelCard
}

enum AccessibilityTextInputDomain: Hashable {
    case dialog
    case settings
}

enum AccessibilityTextInputKey: Hashable {
    case dialog(WorkbenchDialogTextInputKind)
    case settings(SettingsTextInputKind)

    var domain: AccessibilityTextInputDomain {
        switch self {
        case .dialog:
            return .dialog
        case .settings:
            return .settings
        }
    }
}

@MainActor
final class WorkbenchAccessibilityCoordinator: ObservableObject {
    @Published private(set) var mainFocus: MainWindowAccessibilityFocus?
    @Published private(set) var settingsFocus: SettingsWindowAccessibilityFocus?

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

    private struct RegisteredTextInput {
        let ownerToken: ObjectIdentifier?
        let setFocused: (Bool) -> Void
        let isCurrentlyFocused: () -> Bool
    }

    private var textInputs: [AccessibilityTextInputKey: RegisteredTextInput] = [:]
    private var activeTextInputs: Set<AccessibilityTextInputKey> = []

    /// Closures registered by `AnkiExportDialog` for activating the Front / Back `+` buttons.
    var onTriggerAnkiAddFront: (() -> Void)?
    var onTriggerAnkiAddBack: (() -> Void)?

    /// Closure registered by `WorkbenchFileDetailDialog` to open the paired
    /// file switcher dropdown menu when `.fileDetailPairedSwitcher` is activated.
    var onToggleFileDetailPairedMenu: (() -> Void)?

    /// Closures registered by Settings dropdown triggers (`General` -> `Language`,
    /// `Subtitle` -> `Font`) and `Subtitle` color picker triggers/presets.
    var onToggleSettingsLanguageMenu: (() -> Void)?
    var onToggleSettingsSubtitleFontMenu: (() -> Void)?
    var onToggleSettingsSubtitleColorPopover: ((SettingsSubtitleCategory.ColorFieldID) -> Void)?
    var onSelectSettingsSubtitleColorPreset: ((SettingsSubtitleCategory.ColorFieldID, String) -> Void)?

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
        focusedDialogTarget != nil
    }

    var activeDialogID: WorkbenchDialogAccessibilityID? {
        if case .dialog(let id, _) = mainFocus {
            return id
        }
        return nil
    }

    var focusedDialogTarget: WorkbenchDialogAccessibilityTarget? {
        if case .dialog(_, let target) = mainFocus {
            return target
        }
        return nil
    }

    var isSettingsActive: Bool {
        focusedSettingsTarget != nil
    }

    var focusedSettingsTarget: SettingsAccessibilityTarget? {
        if case .page(let target) = settingsFocus {
            return target
        }
        return nil
    }

    var isSettingsDialogActive: Bool {
        focusedSettingsDialogTarget != nil
    }

    var focusedSettingsDialogTarget: WorkbenchDialogAccessibilityTarget? {
        if case .dialog(let target) = settingsFocus {
            return target
        }
        return nil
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

    func isSettingsFocused(_ target: SettingsAccessibilityTarget) -> Bool {
        settingsFocus == .page(target)
    }

    func isSettingsDialogFocused(_ target: WorkbenchDialogAccessibilityTarget) -> Bool {
        settingsFocus == .dialog(target)
    }

    func isDialogFocused(
        _ target: WorkbenchDialogAccessibilityTarget,
        dialogID: WorkbenchDialogAccessibilityID? = nil
    ) -> Bool {
        if dialogID == .settingsConfirmation {
            return settingsFocus == .dialog(target)
        }
        guard case .dialog(let activeID, let activeTarget) = mainFocus,
              activeTarget == target
        else {
            return false
        }
        if let dialogID {
            return activeID == dialogID
        }
        return true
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

        if case .dialog = previous {
            if case .dialog = next {
                // Dialog text inputs are synced below.
            } else {
                unfocusAllTextInputs(in: .dialog)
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

        case .dialog(_, let target):
            if let inputKind = target.dialogTextInputKind {
                focusTextInput(.dialog(inputKind), isEnabled: isTargetEnabled)
            } else {
                unfocusAllTextInputs(in: .dialog)
            }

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
        if !keepTextInputFocus {
            unfocusAllTextInputs(in: .dialog)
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

    func setSettingsFocus(
        _ next: SettingsWindowAccessibilityFocus?,
        isTargetEnabled: Bool = true
    ) {
        guard let next else {
            _ = clearSettingsFocus(keepTextInputFocus: true)
            return
        }
        if settingsFocus != next {
            settingsFocus = next
        }
        switch next {
        case .page(let target):
            if let inputKind = target.textInputKind {
                focusTextInput(.settings(inputKind), isEnabled: isTargetEnabled)
            } else {
                unfocusAllTextInputs(in: .settings)
            }
        case .dialog:
            unfocusAllTextInputs(in: .settings)
        }
    }

    @discardableResult
    func clearSettingsFocus(keepTextInputFocus: Bool = true) -> Bool {
        let hadFocus = settingsFocus != nil
        if hadFocus {
            settingsFocus = nil
        }
        if !keepTextInputFocus {
            unfocusAllTextInputs(in: .settings)
        }
        return hadFocus
    }

    @discardableResult
    func reconcileSettingsFocus<Target: Equatable>(
        matching extract: (SettingsWindowAccessibilityFocus) -> Target?,
        validTargets: [Target],
        keepTextInputFocus: Bool = true
    ) -> Bool {
        guard let currentFocus = settingsFocus,
              let currentTarget = extract(currentFocus),
              !validTargets.contains(currentTarget)
        else {
            return false
        }
        return clearSettingsFocus(keepTextInputFocus: keepTextInputFocus)
    }

    // MARK: - Unified Text Input Registry (Dialog & Settings)

    func registerTextInput(
        _ key: AccessibilityTextInputKey,
        ownerToken: ObjectIdentifier? = nil,
        setFocused: @escaping (Bool) -> Void,
        isCurrentlyFocused: @escaping () -> Bool
    ) {
        textInputs[key] = RegisteredTextInput(
            ownerToken: ownerToken,
            setFocused: setFocused,
            isCurrentlyFocused: isCurrentlyFocused
        )
        if isCurrentlyFocused() {
            activeTextInputs.insert(key)
        }
    }

    func unregisterTextInput(
        _ key: AccessibilityTextInputKey,
        ownerToken: ObjectIdentifier? = nil
    ) {
        if let ownerToken,
           let existing = textInputs[key],
           let existingToken = existing.ownerToken,
           existingToken != ownerToken {
            return
        }
        textInputs.removeValue(forKey: key)
        activeTextInputs.remove(key)
    }

    func setTextInputActive(_ key: AccessibilityTextInputKey, isActive: Bool) {
        if isActive {
            activeTextInputs.insert(key)
        } else {
            activeTextInputs.remove(key)
        }
    }

    func isTextInputActive(_ key: AccessibilityTextInputKey) -> Bool {
        if let entry = textInputs[key], entry.isCurrentlyFocused() {
            return true
        }
        return activeTextInputs.contains(key)
    }

    func isAnyTextInputFocused(in domain: AccessibilityTextInputDomain) -> Bool {
        if activeTextInputs.contains(where: { $0.domain == domain }) {
            return true
        }
        return textInputs.contains { key, entry in
            key.domain == domain && entry.isCurrentlyFocused()
        }
    }

    func focusTextInput(_ key: AccessibilityTextInputKey, isEnabled: Bool = true) {
        guard isEnabled else {
            unfocusAllTextInputs(in: key.domain)
            return
        }
        unfocusAllTextInputs(in: key.domain, except: key)
        activeTextInputs.insert(key)
        textInputs[key]?.setFocused(true)
    }

    func unfocusTextInput(_ key: AccessibilityTextInputKey) {
        activeTextInputs.remove(key)
        textInputs[key]?.setFocused(false)
    }

    func unfocusAllTextInputs(
        in domain: AccessibilityTextInputDomain,
        except keptKey: AccessibilityTextInputKey? = nil
    ) {
        let domainKeys = Set(activeTextInputs.filter { $0.domain == domain })
            .union(textInputs.keys.filter { $0.domain == domain })
        for key in domainKeys where key != keptKey {
            activeTextInputs.remove(key)
            textInputs[key]?.setFocused(false)
        }
        if keptKey == nil,
           let window = CueSeekerWindow.activeKeyWindow,
           (window.firstResponder is NSText || window.firstResponder is NSTextField)
        {
            let matchesDomain = (domain == .dialog && window is CueSeekerMainWindow)
                || (domain == .settings && !(window is CueSeekerMainWindow))
            if matchesDomain {
                _ = window.makeFirstResponder(nil)
            }
        }
    }

    // MARK: - Unified Scoped Card Menu Action Registry

    func registerCardAction(
        scope: AccessibilityActionScope,
        id: String,
        ownerToken: ObjectIdentifier? = nil,
        openMenu: @escaping () -> Void
    ) {
        let key = ScopedActionKey(scope: scope, id: id)
        cardMenuOpeners[key] = RegisteredCardMenuOpener(
            ownerToken: ownerToken,
            openMenu: openMenu
        )
    }

    func unregisterCardAction(
        scope: AccessibilityActionScope,
        id: String,
        ownerToken: ObjectIdentifier? = nil
    ) {
        let key = ScopedActionKey(scope: scope, id: id)
        if let ownerToken,
           let existing = cardMenuOpeners[key],
           let existingToken = existing.ownerToken,
           existingToken != ownerToken {
            return
        }
        cardMenuOpeners.removeValue(forKey: key)
    }

    @discardableResult
    func activateCardAction(
        scope: AccessibilityActionScope,
        id: String
    ) -> Bool {
        guard let entry = cardMenuOpeners[ScopedActionKey(scope: scope, id: id)] else {
            return false
        }
        entry.openMenu()
        return true
    }

    // MARK: - Native Search Field Focus Linkage

    @discardableResult
    func resignActiveSearchTextFieldIfFocused() -> Bool {
        guard let field = activeSearchTextField, field.isCurrentlyFocused else {
            return false
        }
        _ = field.window?.makeFirstResponder(nil)
        return true
    }

    private func resignCommandPanelSearchFieldIfNeeded() {
        if let field = activeCommandPanelSearchTextField, field.isCurrentlyFocused {
            _ = field.window?.makeFirstResponder(nil)
        } else {
            let activeWindow = NSApplication.shared.keyWindow
                ?? NSApplication.shared.windows.first { $0 is CueSeekerMainWindow }
            if let textView = activeWindow?.firstResponder as? NSTextView,
               textView.isEditable
            {
                _ = activeWindow?.makeFirstResponder(nil)
            }
        }
    }

    private func syncCommandPanelSearchFieldFocus(to next: PlaybackAccessibilityTarget) {
        if next == .commandPanelSearchField {
            activeCommandPanelSearchTextField?.focusFromAccessibility()
            DispatchQueue.main.async { [weak self] in
                guard let self,
                      self.focusedPlaybackTarget == .commandPanelSearchField
                else {
                    return
                }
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

private struct WorkbenchAccessibilityCoordinatorKey: EnvironmentKey {
    static let defaultValue: WorkbenchAccessibilityCoordinator? = nil
}

private struct WorkbenchDialogAccessibilityIDKey: EnvironmentKey {
    static let defaultValue: WorkbenchDialogAccessibilityID? = nil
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

        var body: some View {
            content(coordinator)
        }
    }
}

struct WorkbenchAccessibilityScrollRevealProbe: NSViewRepresentable {
    let isFocused: Bool

    init(isFocused: Bool) {
        self.isFocused = isFocused
    }

    init(isActive: Bool) {
        self.isFocused = isActive
    }

    func makeNSView(context _: Context) -> ProbeView {
        let view = ProbeView()
        view.update(isFocused: isFocused)
        return view
    }

    func updateNSView(_ nsView: ProbeView, context _: Context) {
        nsView.update(isFocused: isFocused)
    }

    final class ProbeView: NSView {
        private var wasFocused = false

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }

        func update(isFocused: Bool) {
            let becameFocused = isFocused && !wasFocused
            wasFocused = isFocused
            guard becameFocused else { return }
            DispatchQueue.main.async { [weak self] in
                self?.revealInEnclosingScrollView()
            }
        }

        private func revealInEnclosingScrollView() {
            guard wasFocused,
                  bounds.width > 0,
                  bounds.height > 0,
                  let scrollView = enclosingScrollView,
                  let documentView = scrollView.documentView
            else {
                return
            }
            let clipView = scrollView.contentView
            let rectInDocument = documentView.convert(bounds, from: self).insetBy(dx: -6, dy: -6)
            let visible = clipView.documentVisibleRect
            guard visible.height > 0 else { return }
            var targetOriginY = visible.origin.y
            if rectInDocument.minY < visible.minY {
                targetOriginY = max(0, rectInDocument.minY)
            } else if rectInDocument.maxY > visible.maxY {
                targetOriginY = max(0, rectInDocument.maxY - visible.height)
            }
            if abs(targetOriginY - visible.origin.y) > 0.5 {
                clipView.scroll(to: CGPoint(x: visible.origin.x, y: targetOriginY))
                scrollView.reflectScrolledClipView(clipView)
            }
        }
    }
}

extension View {
    func workbenchAccessibilityFocusRing(
        isFocused: Bool,
        cornerRadius: CGFloat = WorkbenchControlMetrics.redesignCornerRadius,
        isCircular: Bool = false,
        isCapsule: Bool = false,
        isPlayerChrome: Bool = false
    ) -> some View {
        let expansion = WorkbenchControlMetrics.redesignFocusRingPathExpansion
        let lineWidth = WorkbenchControlMetrics.redesignFocusRingWidth
        let color = isPlayerChrome ? PlaybackTheme.focusRing : WorkbenchRedesignColors.focusRing
        return self
            .background {
                if isFocused {
                    WorkbenchAccessibilityScrollRevealProbe(isFocused: true)
                }
            }
            .overlay {
                if isFocused {
                    if isCircular {
                        Circle()
                            .stroke(color, lineWidth: lineWidth)
                            .padding(-expansion)
                            .allowsHitTesting(false)
                    } else if isCapsule {
                        Capsule(style: .continuous)
                            .stroke(color, lineWidth: lineWidth)
                            .padding(-expansion)
                            .allowsHitTesting(false)
                    } else {
                        RoundedRectangle(
                            cornerRadius: cornerRadius + expansion,
                            style: .continuous
                        )
                        .stroke(color, lineWidth: lineWidth)
                        .padding(-expansion)
                        .allowsHitTesting(false)
                    }
                }
            }
    }
}
