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
    @StateObject private var recorder = PlaybackShortcutRecorder()

    var body: some View {
        VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing6) {
            group(L("settings.category.shortcuts"), .global)
            group(L("settings.shortcuts.section.playback"), .playback)
            group(L("settings.shortcuts.section.overlay"), .overlay)
        }
        // A key reaches a recording shortcut one of two ways: the App menu's
        // shortcuts go to the window as key equivalents before any key-down
        // monitor sees them, and every other key comes through the monitor.
        .background(WindowKeyDownMonitor { recorder.handleKey($0) })
        .background(PlaybackShortcutKeyEquivalentCatcher { recorder.handleKey($0) })
        .onChange(of: recorder.recordingAction) { recordingAction in
            let isRecording = recordingAction != nil
            settingsStore.isShortcutRecording = isRecording
            if isRecording {
                _ = workbenchAccessibility?.clearSettingsFocus(keepTextInputFocus: false)
                settingsStore.activeSubtitleColorPopover = nil
            }
        }
        .onDisappear {
            recorder.stop()
            settingsStore.isShortcutRecording = false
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

        return SettingsRow(action.title) {
            VStack(alignment: .trailing, spacing: WorkbenchControlMetrics.redesignSpacing1) {
                HStack(spacing: WorkbenchControlMetrics.redesignSpacing1) {
                    if !isDefault {
                        WorkbenchAccessibilityReader { accessibility in
                            WorkbenchIconButton(
                                icon: .arrowCounterClockwise,
                                isFocused: accessibility?.isSettingsFocused(.shortcutRestoreDefault(action)) == true,
                                iconSize: WorkbenchControlMetrics.redesignDialogCloseIconSize,
                                boxSize: WorkbenchControlMetrics.redesignDialogCloseButtonSize
                            ) {
                                recorder.stop()
                                shortcuts.reset(action)
                            }
                            .workbenchTooltip(
                                scenarioID: "settings.shortcuts.restore_default",
                                surface: .settings,
                                label: L("tooltip.settings.shortcuts.restore_default")
                            )
                        }
                    }

                    PlaybackShortcutField(
                        key: keymap.key(for: action),
                        isRecording: isRecording,
                        hasError: message != nil,
                        onStart: { anchor in
                            recorder.start(action, anchor: anchor) { key in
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
                // back toward the name instead of past the card.
                if let message {
                    WorkbenchValidationMessage(text: message)
                        .fixedSize()
                        .frame(
                            minWidth: SettingsShortcutsMetrics.fieldWidth,
                            alignment: .leading
                        )
                }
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
    let hasError: Bool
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
                                lineWidth: WorkbenchControlMetrics.redesignControlBorderWidth
                            )
                        }
                    }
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
                        surface: .settings,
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
            Text(L("settings.shortcuts.placeholder"))
                .font(.system(
                    size: WorkbenchControlMetrics.redesignFontSizeControl,
                    weight: .regular
                ))
                .foregroundStyle(WorkbenchRedesignColors.textPlaceholder)
                .lineLimit(1)
        } else if let key {
            HStack(spacing: WorkbenchControlMetrics.redesignSpacing1) {
                ForEach(key.keycaps.indices, id: \.self) { index in
                    PlaybackCueFooterKeycapView(
                        keycap: key.keycaps[index],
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
}

/// Records one shortcut at a time. While it records, every key pressed in the
/// Settings window is its own — the App menu's shortcuts too — and a press
/// anywhere but the field ends the recording, as Esc does, without a change.
@MainActor
final class PlaybackShortcutRecorder: ObservableObject {
    @Published private(set) var recordingAction: PlaybackShortcutAction?

    private var anchor: MenuAnchorHandle?
    private var record: ((PlaybackShortcutKey) -> Void)?
    private var pressMonitor: Any?
    private var resignKeyObserver: NSObjectProtocol?

    func start(
        _ action: PlaybackShortcutAction,
        anchor: MenuAnchorHandle,
        record: @escaping (PlaybackShortcutKey) -> Void
    ) {
        stop()
        WorkbenchStaticTextSelectionCoordinator.shared.clearSelection()
        recordingAction = action
        self.anchor = anchor
        self.record = record

        pressMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            MainActor.assumeIsolated {
                self?.handlePress(event)
            }
            return event
        }
        // Leaving the window — another App, another window, closing it — ends
        // the recording too.
        resignKeyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: anchor.view?.window,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.stop()
            }
        }
    }

    func stop() {
        if let pressMonitor {
            NSEvent.removeMonitor(pressMonitor)
        }
        pressMonitor = nil
        if let resignKeyObserver {
            NotificationCenter.default.removeObserver(resignKeyObserver)
        }
        resignKeyObserver = nil
        anchor = nil
        record = nil
        if recordingAction != nil {
            recordingAction = nil
        }
    }

    /// Takes a key pressed in the Settings window while a shortcut records:
    /// Esc cancels, an allowed key is written, any excluded key is silently ignored.
    /// Returns whether the key was spent.
    func handleKey(_ event: NSEvent) -> Bool {
        guard let action = recordingAction,
              let window = anchor?.view?.window,
              event.window === window
        else {
            return false
        }
        TooltipCenter.shared.dismissFromUserInteraction()
        if Int(event.keyCode) == kVK_Escape {
            stop()
            return true
        }
        if let key = action.recordedKey(
            keyCode: event.keyCode,
            modifierFlags: event.modifierFlags
        ) {
            record?(key)
            stop()
        }
        return true
    }

    private func handlePress(_ event: NSEvent) {
        guard recordingAction != nil else {
            return
        }
        if let view = anchor?.view,
           event.window === view.window,
           let frame = anchor?.windowFrame,
           frame.contains(event.locationInWindow) {
            return
        }
        stop()
    }
}

/// Offers the window's key equivalents to `handle` before the App menu gets
/// them. A key it does not spend goes on as usual.
struct PlaybackShortcutKeyEquivalentCatcher: NSViewRepresentable {
    let handle: (NSEvent) -> Bool

    func makeNSView(context _: Context) -> CatcherView {
        CatcherView()
    }

    func updateNSView(_ nsView: CatcherView, context _: Context) {
        nsView.handle = handle
    }

    final class CatcherView: NSView {
        var handle: ((NSEvent) -> Bool)?

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            handle?(event) ?? false
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }
    }
}
