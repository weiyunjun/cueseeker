import AppKit
import Carbon.HIToolbox

// The keyboard shortcuts of the video page, the Playback Overlay and the
// Command Panel that Settings / Shortcuts can rebind. Keys that are not listed
// here — Esc, Tab, and the arrows and Return where they move and confirm — stay
// fixed. See `docs/human/requirements/20260912-Feature-Playback Keyboard
// Shortcut Rebinding.md`.
//
// Only the keyboard reads these bindings: a game controller keeps pressing the
// default keys.

/// One key, optionally with modifiers (⌘, ⌥, ⌃, ⇧). Return and the keypad's Enter are one key.
struct PlaybackShortcutKey: Codable, Hashable, Sendable {
    let keyCode: UInt16
    let command: Bool
    let option: Bool
    let control: Bool
    let shift: Bool

    init(
        keyCode: UInt16,
        command: Bool = false,
        option: Bool = false,
        control: Bool = false,
        shift: Bool = false
    ) {
        self.keyCode = keyCode == UInt16(kVK_ANSI_KeypadEnter)
            ? UInt16(kVK_Return)
            : keyCode
        self.command = command
        self.option = option
        self.control = control
        self.shift = shift
    }

    enum CodingKeys: String, CodingKey {
        case keyCode
        case command
        case option
        case control
        case shift
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawKeyCode = try container.decode(UInt16.self, forKey: .keyCode)
        self.keyCode = rawKeyCode == UInt16(kVK_ANSI_KeypadEnter)
            ? UInt16(kVK_Return)
            : rawKeyCode
        self.command = try container.decodeIfPresent(Bool.self, forKey: .command) ?? false
        self.option = try container.decodeIfPresent(Bool.self, forKey: .option) ?? false
        self.control = try container.decodeIfPresent(Bool.self, forKey: .control) ?? false
        self.shift = try container.decodeIfPresent(Bool.self, forKey: .shift) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(keyCode, forKey: .keyCode)
        if command { try container.encode(true, forKey: .command) }
        if option { try container.encode(true, forKey: .option) }
        if control { try container.encode(true, forKey: .control) }
        if shift { try container.encode(true, forKey: .shift) }
    }

    static let standardModifiersMask: NSEvent.ModifierFlags = [
        .command,
        .option,
        .control,
        .shift,
    ]

    static func normalizedModifiers(
        _ modifierFlags: NSEvent.ModifierFlags
    ) -> NSEvent.ModifierFlags {
        modifierFlags.intersection(standardModifiersMask)
    }

    init(
        keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags
    ) {
        let flags = Self.normalizedModifiers(modifierFlags)
        self.init(
            keyCode: keyCode,
            command: flags.contains(.command),
            option: flags.contains(.option),
            control: flags.contains(.control),
            shift: flags.contains(.shift)
        )
    }

    var modifierFlags: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if command { flags.insert(.command) }
        if option { flags.insert(.option) }
        if control { flags.insert(.control) }
        if shift { flags.insert(.shift) }
        return flags
    }

    /// Return and the arrows, which confirm and move in the Playback Overlay
    /// and the Command Panel.
    var isNavigationKey: Bool {
        switch Int(keyCode) {
        case kVK_Return, kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow:
            true
        default:
            false
        }
    }

    static func isModifierKey(keyCode: UInt16) -> Bool {
        switch Int(keyCode) {
        case kVK_Command,
             kVK_RightCommand,
             kVK_Shift,
             kVK_CapsLock,
             kVK_Option,
             kVK_Control,
             kVK_RightShift,
             kVK_RightOption,
             kVK_RightControl,
             kVK_Function:
            true
        default:
            false
        }
    }

    /// Exact system and window menu reservations that cannot be rebound
    /// (`⌘Q`, `⌘,`, `⌘W`, `⌘M`, `⌘H`, `⌥⌘H`, `⌃⌘F`, ``⌘` ``, `⌥⌘Esc`).
    var isSystemOrWindowKey: Bool {
        switch (Int(keyCode), modifierFlags) {
        case (kVK_ANSI_Q, .command),
             (kVK_ANSI_Comma, .command),
             (kVK_ANSI_W, .command),
             (kVK_ANSI_M, .command),
             (kVK_ANSI_H, .command),
             (kVK_ANSI_Grave, .command),
             (kVK_ANSI_H, [.command, .option]),
             (kVK_ANSI_F, [.control, .command]),
             (kVK_Escape, [.option, .command]):
            true
        default:
            false
        }
    }

    /// Whether a focused editable text input claims this key before Workbench
    /// application shortcuts: bare/Shift/Option/Option+Shift keys, standard
    /// Command editing/cursor keys, and native macOS Control editing keys.
    var isReservedForFocusedTextInput: Bool {
        if !command && !control {
            return true
        }
        if command && !control && !option {
            switch Int(keyCode) {
            case kVK_ANSI_A, kVK_ANSI_C, kVK_ANSI_V, kVK_ANSI_X,
                 kVK_Delete, kVK_ForwardDelete:
                return !shift
            case kVK_ANSI_Z,
                 kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow:
                return true
            default:
                return false
            }
        }
        if control && !command && !option && !shift {
            switch Int(keyCode) {
            case kVK_ANSI_A, kVK_ANSI_E, kVK_ANSI_K, kVK_ANSI_D,
                 kVK_ANSI_H, kVK_ANSI_B, kVK_ANSI_F:
                return true
            default:
                return false
            }
        }
        return false
    }

    /// Modifier keycaps in standard Apple order (`⌃ ⌥ ⇧ ⌘`).
    @MainActor
    static func modifierKeycaps(
        for modifierFlags: NSEvent.ModifierFlags
    ) -> [PlaybackCueFooterKeycap] {
        let flags = normalizedModifiers(modifierFlags)
        var caps: [PlaybackCueFooterKeycap] = []
        if flags.contains(.control) { caps.append(.text("⌃")) }
        if flags.contains(.option) { caps.append(.text("⌥")) }
        if flags.contains(.shift) { caps.append(.text("⇧")) }
        if flags.contains(.command) { caps.append(.text("⌘")) }
        return caps
    }

    /// What the key is drawn as: modifiers in standard Apple order (⌃ ⌥ ⇧ ⌘) and the key itself.
    @MainActor
    var keycaps: [PlaybackCueFooterKeycap] {
        guard let main = Self.keycap(forKeyCode: keyCode) else {
            return []
        }
        return Self.modifierKeycaps(for: modifierFlags) + [main]
    }

    /// The key's own keycap, or nil for an unmapped or unprintable key.
    @MainActor
    static func keycap(forKeyCode keyCode: UInt16) -> PlaybackCueFooterKeycap? {
        switch Int(keyCode) {
        case kVK_Return, kVK_ANSI_KeypadEnter:
            .returnKey
        case kVK_Escape:
            .text("Esc")
        case kVK_Tab:
            .text("Tab")
        case kVK_Space:
            .text("Space")
        case kVK_Delete:
            .text("⌫")
        case kVK_ForwardDelete:
            .text("⌦")
        case kVK_LeftArrow:
            .text("←")
        case kVK_RightArrow:
            .text("→")
        case kVK_UpArrow:
            .text("↑")
        case kVK_DownArrow:
            .text("↓")
        case kVK_Home:
            .text("Home")
        case kVK_End:
            .text("End")
        case kVK_PageUp:
            .text("Page Up")
        case kVK_PageDown:
            .text("Page Down")
        case kVK_F1:
            .text("F1")
        case kVK_F2:
            .text("F2")
        case kVK_F3:
            .text("F3")
        case kVK_F4:
            .text("F4")
        case kVK_F5:
            .text("F5")
        case kVK_F6:
            .text("F6")
        case kVK_F7:
            .text("F7")
        case kVK_F8:
            .text("F8")
        case kVK_F9:
            .text("F9")
        case kVK_F10:
            .text("F10")
        case kVK_F11:
            .text("F11")
        case kVK_F12:
            .text("F12")
        default:
            typedCharacter(forKeyCode: keyCode).map { .text($0.uppercased()) }
        }
    }

    /// The character the key types in the current keyboard layout without any
    /// modifier, so a key is labelled the way it is printed on the keyboard.
    @MainActor
    private static func typedCharacter(forKeyCode keyCode: UInt16) -> String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?
                .takeRetainedValue(),
              let property = TISGetInputSourceProperty(
                source,
                kTISPropertyUnicodeKeyLayoutData
              )
        else {
            return nil
        }
        let layoutData = Unmanaged<CFData>.fromOpaque(property)
            .takeUnretainedValue() as Data
        var deadKeyState: UInt32 = 0
        var characters = [UniChar](repeating: 0, count: 4)
        var length = 0
        let status = layoutData.withUnsafeBytes { buffer -> OSStatus in
            guard let layout = buffer.bindMemory(to: UCKeyboardLayout.self)
                .baseAddress
            else {
                return OSStatus(paramErr)
            }
            return UCKeyTranslate(
                layout,
                keyCode,
                UInt16(kUCKeyActionDisplay),
                0,
                UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysBit),
                &deadKeyState,
                characters.count,
                &length,
                &characters
            )
        }
        guard status == noErr, length > 0 else {
            return nil
        }
        let text = String(utf16CodeUnits: characters, count: length)
        let typesSomething = text.unicodeScalars.allSatisfy { scalar in
            !CharacterSet.controlCharacters.contains(scalar)
                && !CharacterSet.whitespacesAndNewlines.contains(scalar)
                // AppKit's private-use range for function and cursor keys.
                && !(0xF700...0xF8FF).contains(scalar.value)
        }
        return typesSomething ? text : nil
    }
}

/// Visual groups shown in Settings / Shortcuts.
enum PlaybackShortcutGroup: Sendable {
    /// General shortcuts shared across Workbench, Task Panel, and Playback surfaces.
    case general
    /// The video page with nothing open over it.
    case playback
    /// The Playback Overlay and the Command Panel.
    case overlay
}

/// Mutually exclusive interactive surfaces where shortcuts can fire. Two
/// shortcuts conflict if and only if their active surfaces overlap.
struct PlaybackShortcutSurface: OptionSet, Hashable, Sendable {
    let rawValue: UInt16

    static let workbench = Self(rawValue: 1 << 0)
    static let workbenchRecent = Self(rawValue: 1 << 1)
    static let taskPanel = Self(rawValue: 1 << 2)
    static let playbackStage = Self(rawValue: 1 << 3)
    static let playbackOverlayCurrent = Self(rawValue: 1 << 4)
    static let playbackOverlayCuePlaylist = Self(rawValue: 1 << 5)
    static let playbackOverlayVideoPlaylist = Self(rawValue: 1 << 6)
    static let playbackOverlayCollage = Self(rawValue: 1 << 7)
    static let commandPanelSearch = Self(rawValue: 1 << 8)
    static let commandPanelRecentVideos = Self(rawValue: 1 << 9)
    static let commandPanelRecentExcerpts = Self(rawValue: 1 << 10)
    static let settingsWindow = Self(rawValue: 1 << 11)

    static let allWorkbench: Self = [.workbench, .workbenchRecent]
    static let allPlaybackOverlay: Self = [
        .playbackOverlayCurrent,
        .playbackOverlayCuePlaylist,
        .playbackOverlayVideoPlaylist,
        .playbackOverlayCollage,
    ]
    static let allCueSurfaces: Self = [
        .playbackOverlayCurrent,
        .playbackOverlayCuePlaylist,
        .commandPanelSearch,
    ]
    static let allVideoSurfaces: Self = [
        .playbackOverlayVideoPlaylist,
        .commandPanelRecentVideos,
    ]
    static let allCommandPanelSecondary: Self = [
        .commandPanelSearch,
        .commandPanelRecentVideos,
        .commandPanelRecentExcerpts,
    ]
    static let allMoreMenuSurfaces: Self = [
        .allCueSurfaces,
        .allVideoSurfaces,
        .commandPanelRecentExcerpts,
    ]
}

/// Every rebindable shortcut, in the order Settings lists them.
enum PlaybackShortcutAction: String, CaseIterable, Identifiable, Sendable {
    case toggleSidebar
    case navigateBack
    case navigateForward
    case openTasks
    case previousTab
    case nextTab
    case playPause
    case seekBackward
    case seekForward
    case volumeUp
    case volumeDown
    case toggleMute
    case togglePlaybackSpeed
    case speedUp
    case speedDown
    case previous
    case next
    case toggleSubtitles
    case repeatCue
    case copyScreenshot
    case toggleFullscreen
    case openPlaybackOverlay
    case returnToWorkbench
    case openCommandPanel
    case saveToExcerpt
    case quickSaveToExcerpt
    case openMoreMenu
    case revealInFinder
    case copyCueText
    case copyCueGroupText
    case copyDeepLink
    case copyCueGroupDeepLink
    case getInfo
    case editCover
    case markAsFinished
    case markAsUnwatched
    case markAsWatching
    case editExcerptList
    case copyCollage
    case exportCollage

    var id: String { rawValue }

    var title: String {
        L("settings.shortcuts.action.\(rawValue)")
    }

    var supportsPlaybackHoldFreeze: Bool {
        [.seekBackward, .seekForward, .previous, .next].contains(self)
    }

    /// Only continuous playback seek, navigation, volume, and speed actions
    /// accept key repeat; all other shortcuts fire once per physical key press.
    var allowsKeyRepeat: Bool {
        switch self {
        case .seekBackward, .seekForward, .previous, .next,
             .volumeUp, .volumeDown, .speedUp, .speedDown:
            true
        default:
            false
        }
    }

    var group: PlaybackShortcutGroup {
        switch self {
        case .toggleSidebar, .navigateBack, .navigateForward,
             .openTasks, .previousTab, .nextTab:
            .general
        case .openCommandPanel, .saveToExcerpt, .quickSaveToExcerpt, .openMoreMenu, .revealInFinder,
             .copyCueText, .copyCueGroupText, .copyDeepLink, .copyCueGroupDeepLink, .getInfo,
             .editCover, .markAsFinished, .markAsUnwatched, .markAsWatching,
             .editExcerptList, .copyCollage, .exportCollage:
            .overlay
        default:
            .playback
        }
    }

    /// The exact topmost surfaces where this shortcut answers.
    var surfaces: PlaybackShortcutSurface {
        switch self {
        case .toggleSidebar:
            .allWorkbench
        case .navigateBack, .navigateForward:
            [.allWorkbench, .settingsWindow]
        case .openTasks:
            [.allWorkbench, .playbackStage, .allPlaybackOverlay]
        case .previousTab, .nextTab:
            [.workbenchRecent, .taskPanel, .allPlaybackOverlay]
        case .openCommandPanel:
            [.playbackStage, .allPlaybackOverlay, .allCommandPanelSecondary]
        case .playPause, .seekBackward, .seekForward, .volumeUp, .volumeDown,
             .toggleMute, .togglePlaybackSpeed, .speedUp, .speedDown,
             .previous, .next, .toggleSubtitles, .repeatCue, .copyScreenshot,
             .toggleFullscreen, .openPlaybackOverlay, .returnToWorkbench,
             .quickSaveToExcerpt:
            .playbackStage
        case .saveToExcerpt, .copyCueText, .copyDeepLink:
            .allCueSurfaces
        case .openMoreMenu:
            .allMoreMenuSurfaces
        case .revealInFinder:
            [.allCueSurfaces, .allVideoSurfaces]
        case .copyCueGroupText, .copyCueGroupDeepLink:
            [.playbackOverlayCuePlaylist, .commandPanelSearch]
        case .getInfo, .editCover, .markAsFinished, .markAsUnwatched, .markAsWatching:
            .allVideoSurfaces
        case .editExcerptList:
            .commandPanelRecentExcerpts
        case .copyCollage, .exportCollage:
            .playbackOverlayCollage
        }
    }

    var defaultKey: PlaybackShortcutKey? {
        switch self {
        case .toggleSidebar:
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_B), command: true)
        case .navigateBack:
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_LeftBracket), command: true)
        case .navigateForward:
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_RightBracket), command: true)
        case .openTasks:
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_T))
        case .previousTab:
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_Q))
        case .nextTab:
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_E))
        case .openCommandPanel:
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_K))
        case .playPause:
            PlaybackShortcutKey(keyCode: UInt16(kVK_Space))
        case .seekBackward:
            PlaybackShortcutKey(keyCode: UInt16(kVK_LeftArrow))
        case .seekForward:
            PlaybackShortcutKey(keyCode: UInt16(kVK_RightArrow))
        case .volumeUp:
            PlaybackShortcutKey(keyCode: UInt16(kVK_UpArrow))
        case .volumeDown:
            PlaybackShortcutKey(keyCode: UInt16(kVK_DownArrow))
        case .toggleMute:
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_M))
        case .togglePlaybackSpeed:
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_Z))
        case .speedUp:
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_C))
        case .speedDown:
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_X))
        case .previous:
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_A))
        case .next:
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_D))
        case .toggleSubtitles:
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_Q))
        case .repeatCue:
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_R))
        case .copyScreenshot:
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_P))
        case .toggleFullscreen:
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_F))
        case .openPlaybackOverlay:
            PlaybackShortcutKey(keyCode: UInt16(kVK_Return))
        case .returnToWorkbench:
            PlaybackShortcutKey(keyCode: UInt16(kVK_Escape), command: true)
        case .saveToExcerpt:
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_S))
        case .quickSaveToExcerpt:
            nil
        case .openMoreMenu:
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_M))
        case .revealInFinder:
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_F))
        case .copyCueText:
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_C))
        case .copyCueGroupText:
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_G))
        case .copyDeepLink:
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_X))
        case .copyCueGroupDeepLink:
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_D))
        case .getInfo:
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_I))
        case .editCover:
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_C))
        case .markAsFinished:
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_1))
        case .markAsUnwatched:
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_2))
        case .markAsWatching:
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_3))
        case .editExcerptList:
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_E))
        case .copyCollage:
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_P))
        case .exportCollage:
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_S))
        }
    }

    /// The key a press records for this shortcut, or nil if the key is excluded or unsupported.
    /// Bare Esc cancels recording in the recorder; Shift+Esc and reserved system keys are ignored,
    /// while non-reserved ⌘/⌃/⌥ Esc combinations are allowed.
    @MainActor
    func recordedKey(
        keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags
    ) -> PlaybackShortcutKey? {
        guard !PlaybackShortcutKey.isModifierKey(keyCode: keyCode) else {
            return nil
        }

        let key = PlaybackShortcutKey(keyCode: keyCode, modifierFlags: modifierFlags)

        if Int(key.keyCode) == kVK_Escape, !key.command, !key.option, !key.control {
            return nil
        }

        guard !key.isSystemOrWindowKey else {
            return nil
        }

        if Int(key.keyCode) == kVK_Tab, !key.command, !key.option, !key.control {
            return nil
        }

        if surfaces != .playbackStage, key.isNavigationKey, key.modifierFlags.isEmpty {
            return nil
        }

        guard PlaybackShortcutKey.keycap(forKeyCode: key.keyCode) != nil else {
            return nil
        }

        return key
    }
}

/// Tracks each currently held main key's monotonically shrinking allowed
/// modifier set so combos activate only when their modifiers were already held
/// on the initial non-repeat press, while modifier releases can fall back.
struct ShortcutModifierActivationState: Equatable, Sendable {
    private(set) var allowedModifiersByKeyCode: [UInt16: NSEvent.ModifierFlags] = [:]

    mutating func noteKeyDown(
        keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags,
        isRepeat: Bool
    ) {
        guard !PlaybackShortcutKey.isModifierKey(keyCode: keyCode) else { return }
        let cleaned = PlaybackShortcutKey.normalizedModifiers(modifierFlags)
        if isRepeat {
            let existing = allowedModifiersByKeyCode[keyCode] ?? []
            allowedModifiersByKeyCode[keyCode] = existing.intersection(cleaned)
        } else {
            allowedModifiersByKeyCode[keyCode] = cleaned
        }
    }

    mutating func noteKeyUp(keyCode: UInt16) {
        guard !PlaybackShortcutKey.isModifierKey(keyCode: keyCode) else { return }
        allowedModifiersByKeyCode.removeValue(forKey: keyCode)
    }

    mutating func noteFlagsChanged(modifierFlags: NSEvent.ModifierFlags) {
        let cleaned = PlaybackShortcutKey.normalizedModifiers(modifierFlags)
        for keyCode in allowedModifiersByKeyCode.keys {
            allowedModifiersByKeyCode[keyCode]?.formIntersection(cleaned)
        }
    }

    mutating func reset() {
        allowedModifiersByKeyCode.removeAll()
    }

    func allows(
        keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags,
        isRepeat: Bool
    ) -> Bool {
        let cleaned = PlaybackShortcutKey.normalizedModifiers(modifierFlags)
        guard !cleaned.isEmpty else {
            return true
        }
        guard let allowed = allowedModifiersByKeyCode[keyCode] else {
            return !isRepeat
        }
        return cleaned.isSubset(of: allowed)
    }

    func hasActivePlaybackHoldFreezeKey(
        modifierFlags: NSEvent.ModifierFlags,
        shortcuts: PlaybackShortcutKeymap
    ) -> Bool {
        let cleaned = PlaybackShortcutKey.normalizedModifiers(modifierFlags)
        return allowedModifiersByKeyCode.contains { keyCode, allowed in
            guard cleaned.isSubset(of: allowed) else { return false }
            let key = PlaybackShortcutKey(keyCode: keyCode, modifierFlags: cleaned)
            return shortcuts.action(for: key, in: .playbackStage)?.supportsPlaybackHoldFreeze == true
        }
    }
}

/// Every shortcut's key: the default, unless the user changed or cleared it.
struct PlaybackShortcutKeymap: Equatable, Sendable {
    /// The user's changes. A nil key is a cleared shortcut; a shortcut that is
    /// not listed keeps its default key.
    private(set) var overrides: [PlaybackShortcutAction: PlaybackShortcutKey?] = [:]

    static let defaults = PlaybackShortcutKeymap()

    func key(for action: PlaybackShortcutAction) -> PlaybackShortcutKey? {
        if let override = overrides[action] {
            return override
        }
        return action.defaultKey
    }

    func isDefault(_ action: PlaybackShortcutAction) -> Bool {
        !overrides.keys.contains(action)
    }

    mutating func set(
        _ key: PlaybackShortcutKey?,
        for action: PlaybackShortcutAction
    ) {
        if key == action.defaultKey {
            overrides.removeValue(forKey: action)
        } else {
            overrides.updateValue(key, forKey: action)
        }
    }

    mutating func reset(_ action: PlaybackShortcutAction) {
        overrides.removeValue(forKey: action)
    }

    /// The shortcuts that share this one's key in a surface where both answer.
    func conflicts(for action: PlaybackShortcutAction) -> [PlaybackShortcutAction] {
        guard let key = key(for: action) else {
            return []
        }
        return PlaybackShortcutAction.allCases.filter { other in
            other != action
                && !other.surfaces.isDisjoint(with: action.surfaces)
                && self.key(for: other) == key
        }
    }

    /// The key the shortcut answers to right now: nil while it is cleared or
    /// while its key is in conflict, when the key does nothing for any side.
    func effectiveKey(for action: PlaybackShortcutAction) -> PlaybackShortcutKey? {
        conflicts(for: action).isEmpty ? key(for: action) : nil
    }

    /// The shortcut active on `surface` that a press of `key` runs.
    func action(
        for key: PlaybackShortcutKey,
        in surface: PlaybackShortcutSurface
    ) -> PlaybackShortcutAction? {
        PlaybackShortcutAction.allCases.first { action in
            !action.surfaces.isDisjoint(with: surface) && effectiveKey(for: action) == key
        }
    }

    /// Shared window-level shortcut gate across Main Workbench, Task Panel, and Settings windows.
    @MainActor
    func dispatchWindowShortcut(
        keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags,
        isRepeat: Bool,
        in surface: PlaybackShortcutSurface,
        isEditableFocused: Bool = false,
        respectsTextInput: Bool = true,
        window: NSWindow? = nil,
        perform: (PlaybackShortcutAction) -> Bool
    ) -> Bool {
        let flags = PlaybackShortcutKey.normalizedModifiers(modifierFlags)
        let key = PlaybackShortcutKey(keyCode: keyCode, modifierFlags: flags)
        guard !key.isSystemOrWindowKey else { return false }
        if respectsTextInput {
            if isEditableFocused, key.isReservedForFocusedTextInput { return false }
            if flags == .command,
               keyCode == UInt16(kVK_ANSI_C),
               CueSeekerWindow.canCopyTextSelection(in: window) {
                return false
            }
        }
        guard (window as? CueSeekerWindow)?.keyboardActivationState.allows(
            keyCode: keyCode,
            modifierFlags: flags,
            isRepeat: isRepeat
        ) ?? true else { return false }
        guard let action = action(for: key, in: surface) else { return false }
        guard !isRepeat || action.allowsKeyRepeat else { return true }
        return perform(action)
    }
}

/// The keymap as Settings changes it, kept across launches.
@MainActor
final class PlaybackShortcutStore: ObservableObject {
    private static let userDefaultsKey = "playbackShortcutOverrides"

    @Published private(set) var keymap: PlaybackShortcutKeymap

    private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults) {
        self.userDefaults = userDefaults
        self.keymap = Self.load(from: userDefaults)
    }

    func set(_ key: PlaybackShortcutKey?, for action: PlaybackShortcutAction) {
        keymap.set(key, for: action)
        save()
    }

    func reset(_ action: PlaybackShortcutAction) {
        keymap.reset(action)
        save()
    }

    private func save() {
        let stored = Dictionary(
            uniqueKeysWithValues: keymap.overrides.map { ($0.key.rawValue, $0.value) }
        )
        guard !stored.isEmpty,
              let data = try? JSONEncoder().encode(stored)
        else {
            userDefaults.removeObject(forKey: Self.userDefaultsKey)
            return
        }
        userDefaults.set(data, forKey: Self.userDefaultsKey)
    }

    private static func load(from userDefaults: UserDefaults) -> PlaybackShortcutKeymap {
        guard let data = userDefaults.data(forKey: userDefaultsKey),
              let stored = try? JSONDecoder().decode(
                [String: PlaybackShortcutKey?].self,
                from: data
              )
        else {
            return .defaults
        }
        var keymap = PlaybackShortcutKeymap()
        for (rawValue, key) in stored {
            if let action = PlaybackShortcutAction(rawValue: rawValue) {
                keymap.set(key, for: action)
            }
        }
        return keymap
    }
}
