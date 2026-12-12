import AppKit
import Carbon.HIToolbox
import SwiftUI

enum SettingsShortcutsMetrics {
    /// --width-shortcut-field: room for ⇧ and a key, or the recording
    /// placeholder and its Inline Clear.
    static let fieldWidth: CGFloat = 144
}

/// Settings / Shortcuts. See `docs/human/requirements/20260912-Feature-Playback
/// Keyboard Shortcut Rebinding.md` and `docs/human/requirements/20260914-UI-
/// Settings Categories Merge And Grouped Card Layout.md`.
struct SettingsShortcutsCategory: View {
    // Observed so the copy below is re-read when the language changes.
    @EnvironmentObject private var localization: AppLocalizationStore
    @EnvironmentObject private var settingsStore: SettingsStore
    @EnvironmentObject private var shortcuts: PlaybackShortcutStore
    @Environment(\.workbenchAccessibility) private var workbenchAccessibility
    @ObservedObject var recorder: PlaybackShortcutRecorder

    var body: some View {
        VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing6) {
            group(L("settings.shortcuts.section.general"), .general)
            group(L("settings.shortcuts.section.playback"), .playback)
            group(L("settings.shortcuts.section.overlay"), .overlay)
        }
        .onDisappear {
            settingsStore.shortcutRecorder.stop()
        }
    }

    private func group(_ title: String, _ group: PlaybackShortcutGroup) -> some View {
        let actions = PlaybackShortcutAction.allCases.filter { $0.group == group }

        return SettingsGroup(title: title) {
            ForEach(actions) { action in
                if action != actions.first {
                    SettingsRowDivider()
                }
                row(action)
            }
        }
    }

    /// The name, then the key field with its Restore Default button. A message
    /// takes a line below the field only while there is one, so the row grows
    /// for it and shrinks back.
    private func row(_ action: PlaybackShortcutAction) -> some View {
        let keymap = shortcuts.keymap
        let isDefault = keymap.isDefault(action)
        let isRecording = recorder.recordingAction == action
        let message = isRecording
            ? nil
            : conflictMessage(keymap.conflicts(for: action))

        return SettingsRow {
            SettingsRowLabel(title: action.title)
                .layoutPriority(1)
        } trailing: {
            VStack(alignment: .trailing, spacing: WorkbenchControlMetrics.redesignSpacing1) {
                HStack(spacing: WorkbenchControlMetrics.redesignSpacing1) {
                    if !isDefault {
                        WorkbenchIconButton(
                            icon: .arrowCounterClockwise,
                            iconSize: WorkbenchControlMetrics.redesignDialogCloseIconSize,
                            boxSize: WorkbenchControlMetrics.redesignDialogCloseButtonSize,
                            accessibilityNodeID: "settings.shortcuts.restore.\(action.rawValue)",
                            action: {
                                recorder.stop()
                                shortcuts.reset(action)
                            }
                        )
                        .workbenchTooltip(
                            scenarioID: "settings.shortcuts.restore_default",
                            label: L("tooltip.settings.shortcuts.restore_default")
                        )
                    }

                    PlaybackShortcutField(
                        key: keymap.key(for: action),
                        isRecording: isRecording,
                        recordingPreviewKeycaps: isRecording ? recorder.previewKeycaps : [],
                        hasError: message != nil,
                        accessibilityNodeID: "settings.shortcuts.field.\(action.rawValue)",
                        onStart: { anchor in
                            recorder.start(
                                action,
                                anchor: anchor,
                                accessibility: workbenchAccessibility,
                                settingsStore: settingsStore
                            ) { key in
                                shortcuts.set(key, for: action)
                            }
                        },
                        onClear: {
                            recorder.stop()
                            shortcuts.set(nil, for: action)
                        }
                    )
                }

                // Starts under the field; a message longer than the field runs
                // back toward the name and wraps within the remaining width.
                WorkbenchValidationMessage(
                    text: message,
                    reservesLine: false,
                    expandsToMaxWidth: false,
                    minWidth: SettingsShortcutsMetrics.fieldWidth
                )
            }
            // The name stays level with the field while a message shows.
            .alignmentGuide(VerticalAlignment.center) { _ in
                WorkbenchControlMetrics.redesignFieldHeight / 2
            }
        }
    }

    private func conflictMessage(_ conflicts: [PlaybackShortcutAction]) -> String? {
        guard !conflicts.isEmpty else {
            return nil
        }
        let names = conflicts
            .map { L("settings.shortcuts.quoted_name", $0.title) }
            .joined(separator: L("settings.shortcuts.name_separator"))
        return L("settings.shortcuts.conflict", names)
    }
}

/// The key field: the shortcut's keycaps aligned trailing, or while recording
/// the leading placeholder and trailing Inline Clear. Default and Empty states
/// stay borderless and transparent until hovered or pressed; Recording uses the
/// control fill and focus border, and Error keeps the danger border.
struct PlaybackShortcutField: View {
    let key: PlaybackShortcutKey?
    let isRecording: Bool
    var recordingPreviewKeycaps: [PlaybackCueFooterKeycap] = []
    let hasError: Bool
    var accessibilityNodeID: String? = nil
    let onStart: (MenuAnchorHandle) -> Void
    let onClear: () -> Void

    @State private var anchor = MenuAnchorHandle()
    @State private var isHovered = false
    @State private var isPressed = false
    private let localizationRevision = AppLocalizationRevisionStore.shared.revision
    @ObservedObject private var localizationObserver = AppLocalizationRevisionStore.shared

    var resolvedContentAlignment: Alignment {
        isRecording ? .leading : .trailing
    }

    func resolvedContainerBackground(
        isHovered: Bool,
        isPressed: Bool = false
    ) -> Color {
        if isRecording {
            return WorkbenchRedesignColors.bgControl
        }
        if isPressed {
            return WorkbenchRedesignColors.bgPressed
        }
        if isHovered {
            return WorkbenchRedesignColors.bgHover
        }
        return Color.clear
    }

    var resolvedContainerBorderColor: Color? {
        if hasError {
            return WorkbenchRedesignColors.dangerText
        }
        if isRecording {
            return WorkbenchRedesignColors.borderFocus
        }
        return nil
    }

    func resolvedKeycapBackground(
        isHovered: Bool,
        isPressed: Bool = false
    ) -> Color {
        guard !isRecording else {
            return WorkbenchRedesignColors.popoverSurfaceKeycapBg
        }
        if isPressed {
            return WorkbenchRedesignColors.popoverSurfaceKeycapPressedBg
        }
        if isHovered {
            return WorkbenchRedesignColors.popoverSurfaceKeycapHoverBg
        }
        return WorkbenchRedesignColors.popoverSurfaceKeycapBg
    }

    var body: some View {
        let _ = (localizationRevision, localizationObserver.revision)
        ZStack(alignment: .trailing) {
            Button {
                onStart(anchor)
            } label: {
                // The box keeps its size when a cleared shortcut leaves it empty.
                Color.clear
                    .frame(
                        width: SettingsShortcutsMetrics.fieldWidth,
                        height: WorkbenchControlMetrics.redesignFieldHeight
                    )
                    .overlay(alignment: resolvedContentAlignment) {
                        content
                            .padding(
                                .horizontal,
                                WorkbenchControlMetrics.redesignFieldPaddingX
                            )
                    }
                    .background(
                        RoundedRectangle(
                            cornerRadius: WorkbenchControlMetrics.redesignFieldRadius,
                            style: .continuous
                        )
                        .fill(
                            resolvedContainerBackground(
                                isHovered: isHovered,
                                isPressed: isPressed
                            )
                        )
                    )
                    .overlay {
                        if let borderColor = resolvedContainerBorderColor {
                            RoundedRectangle(
                                cornerRadius: WorkbenchControlMetrics.redesignFieldRadius,
                                style: .continuous
                            )
                            .strokeBorder(
                                borderColor,
                                lineWidth: (isRecording && !hasError)
                                    ? WorkbenchControlMetrics.redesignFocusBorderWidth
                                    : WorkbenchControlMetrics.redesignControlBorderWidth
                            )
                        }
                    }
                    .workbenchControlAccessibility(
                        nodeID: accessibilityNodeID,
                        cornerRadius: WorkbenchControlMetrics.redesignFieldRadius,
                        onActivate: {
                            onStart(anchor)
                            return true
                        }
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableButtonStyle(isPressed: $isPressed, isHovered: $isHovered))
            .focusable(false)

            // Laid over the field rather than inside its button, so a press on
            // it clears instead of starting the recording again. Its glyph
            // lines up with the field's own content inset.
            if isRecording {
                WorkbenchInlineClearButton(action: onClear)
                    .workbenchTooltip(
                        scenarioID: "input.shortcut.clear",
                        label: L("tooltip.input.shortcut.clear")
                    )
                    .padding(
                        .trailing,
                        WorkbenchControlMetrics.redesignFieldPaddingX
                            - (WorkbenchControlMetrics.redesignInlineClearButtonSize
                                - WorkbenchControlMetrics.inlineClearIconSize) / 2
                    )
            }
        }
        .onPointerHover { isHovered = $0 }
        .background(MenuAnchorProbe(handle: anchor))
    }

    @ViewBuilder
    private var content: some View {
        if isRecording {
            if !recordingPreviewKeycaps.isEmpty {
                keycapRow(recordingPreviewKeycaps)
            } else {
                Text(L("settings.shortcuts.placeholder"))
                    .font(.system(
                        size: WorkbenchControlMetrics.redesignFontSizeControl,
                        weight: .regular
                    ))
                    .foregroundStyle(WorkbenchRedesignColors.textPlaceholder)
                    .lineLimit(1)
            }
        } else if let key {
            keycapRow(key.keycaps)
        }
    }

    private func keycapRow(_ keycaps: [PlaybackCueFooterKeycap]) -> some View {
        HStack(spacing: WorkbenchControlMetrics.redesignSpacing1) {
            ForEach(keycaps.indices, id: \.self) { index in
                PlaybackCueFooterKeycapView(
                    keycap: keycaps[index],
                    background: resolvedKeycapBackground(
                        isHovered: isHovered,
                        isPressed: isPressed
                    )
                )
            }
        }
        .foregroundStyle(WorkbenchRedesignColors.textMuted)
    }
}

/// Records one shortcut at a time. While it records, every key pressed in the
/// Settings window is its own — the App menu's shortcuts too — and a press
/// anywhere but the field ends the recording, as Esc does, without a change.
@MainActor
final class PlaybackShortcutRecorder: ObservableObject {
    @Published private(set) var recordingAction: PlaybackShortcutAction?
    @Published private(set) var previewModifiers: NSEvent.ModifierFlags = []
    var isRecording: Bool { recordingAction != nil }
    var previewKeycaps: [PlaybackCueFooterKeycap] {
        guard isRecording else { return [] }
        return PlaybackShortcutKey.modifierKeycaps(for: previewModifiers)
    }

    private var anchor: MenuAnchorHandle?
    private var record: ((PlaybackShortcutKey) -> Void)?
    private var resignKeyObserver: NSObjectProtocol?

    func start(
        _ action: PlaybackShortcutAction,
        anchor: MenuAnchorHandle,
        accessibility: WorkbenchAccessibilityCoordinator? = nil,
        settingsStore: SettingsStore? = nil,
        initialModifierFlags: NSEvent.ModifierFlags? = nil,
        record: @escaping (PlaybackShortcutKey) -> Void
    ) {
        stop()
        anchor.view?.window?.makeFirstResponder(nil)
        _ = accessibility?.clearSettingsFocus(keepTextInputFocus: false)
        settingsStore?.activeSubtitleColorPopover = nil
        recordingAction = action
        previewModifiers = PlaybackShortcutKey.normalizedModifiers(
            initialModifierFlags ?? (anchor.view?.window != nil ? NSEvent.modifierFlags : [])
        )
        self.anchor = anchor
        self.record = record

        // Leaving the window — another App, another window, closing it — ends
        // the recording too.
        if let window = anchor.view?.window {
            resignKeyObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didResignKeyNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.stop()
                }
            }
        }
    }

    func stop() {
        if let resignKeyObserver {
            NotificationCenter.default.removeObserver(resignKeyObserver)
        }
        resignKeyObserver = nil
        anchor = nil
        record = nil
        if !previewModifiers.isEmpty {
            previewModifiers = []
        }
        if recordingAction != nil {
            recordingAction = nil
        }
    }

    func updatePreviewModifiers(_ modifierFlags: NSEvent.ModifierFlags) {
        guard isRecording else { return }
        let cleaned = PlaybackShortcutKey.normalizedModifiers(modifierFlags)
        if previewModifiers != cleaned {
            previewModifiers = cleaned
        }
    }

    func handleFlagsChanged(_ event: NSEvent) {
        guard isRecording,
              let window = anchor?.view?.window,
              event.window === window
        else {
            return
        }
        updatePreviewModifiers(event.modifierFlags)
    }

    /// Takes a key pressed in the Settings window while a shortcut records:
    /// bare Esc cancels, Shift+Esc and reserved keys are silently ignored,
    /// and an allowed key (including non-reserved ⌘/⌃/⌥ Esc combos) is written.
    func handleKey(_ event: NSEvent) -> Bool {
        guard recordingAction != nil,
              let window = anchor?.view?.window,
              event.window === window
        else {
            return false
        }
        return handleKeyInput(
            keyCode: event.keyCode,
            modifierFlags: event.modifierFlags
        )
    }

    @discardableResult
    func handleKeyInput(
        keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags
    ) -> Bool {
        guard let action = recordingAction else {
            return false
        }
        let cleaned = PlaybackShortcutKey.normalizedModifiers(modifierFlags)
        updatePreviewModifiers(cleaned)
        if Int(keyCode) == kVK_Escape, cleaned.isEmpty {
            stop()
            return true
        }
        if let key = action.recordedKey(
            keyCode: keyCode,
            modifierFlags: cleaned
        ) {
            record?(key)
            stop()
        }
        return true
    }

    @discardableResult
    func handlePress(_ event: NSEvent) -> Bool {
        guard recordingAction != nil else {
            return false
        }
        if let view = anchor?.view,
           event.window === view.window,
           let frame = anchor?.windowFrame,
           frame.contains(event.locationInWindow) {
            return true
        }
        stop()
        return true
    }
}
