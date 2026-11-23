import AppKit
import CueSeekerPlayback
import SwiftUI

private struct SettingsSubtitleColorSwatch: View {
    let color: Color

    var body: some View {
        let shape = RoundedRectangle(
            cornerRadius: WorkbenchControlMetrics.redesignSettingsColorSwatchRadius,
            style: .continuous
        )
        shape
            .fill(color)
            .overlay(
                shape.strokeBorder(
                    WorkbenchRedesignColors.settingsColorSwatchInnerStroke,
                    lineWidth: WorkbenchControlMetrics.redesignControlBorderWidth
                )
            )
    }
}

/// Stage-3 C-02.3 Color Well trigger swatch button.
struct SettingsSubtitleColorTrigger: View {
    let color: SRTSubtitleStyle.Color
    let accessibilityLabel: String
    let isOpen: Bool
    var accessibilityNodeID: String? = nil
    let action: () -> Void

    @State private var isHovered = false
    @State private var isPressed = false

    var body: some View {
        Button(action: action) {
            SettingsSubtitleColorSwatch(color: color.opaqueSwiftUIColor)
                .padding(WorkbenchControlMetrics.redesignSpacing1)
                .frame(
                    width: WorkbenchControlMetrics.redesignSettingsColorTriggerWidth,
                    height: WorkbenchControlMetrics.redesignFieldHeight
                )
                .background(
                    RoundedRectangle(
                        cornerRadius: WorkbenchControlMetrics.redesignCornerRadius,
                        style: .continuous
                    )
                    .fill(
                        isPressed
                            ? WorkbenchRedesignColors.bgPressed
                            : ((isOpen || isHovered)
                                ? WorkbenchRedesignColors.bgHover
                                : Color.clear)
                    )
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle(isPressed: $isPressed, isHovered: $isHovered))
        .focusable(false)
        .accessibilityLabel(accessibilityLabel)
        .workbenchControlAccessibility(
            nodeID: accessibilityNodeID,
            cornerRadius: WorkbenchControlMetrics.redesignCornerRadius,
            onActivate: {
                action()
                return true
            }
        )
        .onPointerHover { isHovered = $0 }
    }
}

/// A hex color input inside the color popover: a solid preview swatch on the
/// left and a fixed `#` prefix with a 3- or 6-digit hex input on the right.
struct SettingsSubtitleColorField: View {
    static let presetHexColors: [String] = [
        "FFFFFF", "FFFF00", "00FFFF", "00FF00", "FF9900", "FF3B30",
        "000000", "8E8E93", "007AFF", "AF52DE", "FF2D55", "5856D6",
    ]

    @Binding var color: SRTSubtitleStyle.Color
    let accessibilityLabel: String
    var fieldID: SettingsSubtitleCategory.ColorFieldID = .textColor
    var onApplyPreset: ((String) -> Void)? = nil
    var onBindApplyPreset: ((@escaping (String) -> Void) -> Void)? = nil

    @State private var draft = ""
    @State private var lastCommittedHex = "FFFFFF"
    @State private var isNativeFocused = false
    @State private var fieldRef = WorkbenchSingleLineFieldReference()
    @Environment(\.workbenchAccessibility) private var workbenchAccessibility
    @Environment(\.resolvedWorkbenchAccessibilityScope) private var accessibilityScope

    var body: some View {
        let nodeID = "settings.subtitle.hex.\(fieldID.rawValue)"
        HStack(spacing: WorkbenchControlMetrics.redesignSpacing2) {
            SettingsSubtitleColorSwatch(color: color.opaqueSwiftUIColor)
                .frame(
                    width: WorkbenchControlMetrics.redesignSettingsColorSwatchSize,
                    height: WorkbenchControlMetrics.redesignSettingsColorSwatchSize
                )

            HStack(spacing: WorkbenchControlMetrics.redesignSettingsColorPrefixGap) {
                Text("#")
                    .font(.system(
                        size: WorkbenchControlMetrics.redesignFontSizeControl,
                        weight: .regular
                    ))
                    .foregroundStyle(WorkbenchRedesignColors.textMuted)
                    .fixedSize()

                WorkbenchSingleLineTextInput(
                    placeholder: "",
                    text: Binding(
                        get: { draft },
                        set: { newValue in
                            draft = newValue
                            applyDraft(newValue)
                        }
                    ),
                    placeholderColor: WorkbenchRedesignColors.textPlaceholder,
                    textColor: WorkbenchRedesignColors.textPrimary,
                    fontSize: WorkbenchControlMetrics.redesignFontSizeControl,
                    alignment: .left,
                    usesMonospacedDigits: true,
                    allowsMenuModalInteraction: true,
                    accessibilityLabel: accessibilityLabel,
                    normalizeDraft: Self.normalizeDraft,
                    resolveTextEdit: Self.resolveHexEdit,
                    onFocusChange: { focused in
                        isNativeFocused = focused
                        workbenchAccessibility?.syncTextInputActive(
                            nodeID,
                            in: accessibilityScope,
                            isActive: focused
                        )
                    },
                    onBindTextField: { field in
                        fieldRef.field = field
                        workbenchAccessibility?.bindTextInput(
                            nodeID,
                            in: accessibilityScope,
                            host: field,
                            isEnabled: true
                        ) { focused in
                            isNativeFocused = focused
                        }
                    },
                    onEditingEnded: commitDraft,
                    onSubmit: nil
                )
            }
        }
        .workbenchSingleLineFieldContainer(
            fieldReference: fieldRef,
            isFocused: isNativeFocused,
            isEnabled: true,
            accessibilityNodeID: nodeID
        )
        .onAppear {
            let initial = Self.hexString(for: color)
            draft = initial
            lastCommittedHex = initial
            onBindApplyPreset? { presetHex in
                applyPresetSynchronously(presetHex)
            }
        }
        .onDisappear {
            if draft != lastCommittedHex {
                commitDraft()
            }
            workbenchAccessibility?.unregisterTextInput(
                nodeID,
                in: accessibilityScope,
                ownerToken: fieldRef.field.map(ObjectIdentifier.init)
            )
        }
        .onChange(of: color) { newColor in
            // If updated externally (e.g. preset swatch click or Restore Defaults)
            // and current committed hex does not match newColor's RGB, sync draft.
            if !Self.hexMatchesColor(lastCommittedHex, color: newColor) {
                let updatedHex = Self.hexString(for: newColor)
                lastCommittedHex = updatedHex
                draft = updatedHex
            } else if !isNativeFocused && draft != lastCommittedHex {
                draft = lastCommittedHex
            }
        }
    }

    private func applyPresetSynchronously(_ presetHex: String) {
        let normalized = Self.normalizeDraft(presetHex)
        guard normalized.count == 6 else {
            return
        }
        // Sync draft and clear IME markedText BEFORE resigning first responder so
        // controlTextDidEndEditing -> commitDraft() never overwrites with stale text.
        lastCommittedHex = normalized
        draft = normalized
        if let field = fieldRef.field as? WorkbenchNativeSingleLineTextField {
            field.replaceTextAndClearMarkedText(normalized)
        }
        if let onApplyPreset {
            onApplyPreset(normalized)
        } else if let rgb = Self.parseRGB(fromHex: normalized) {
            updateColorRGB(rgb)
        }
        isNativeFocused = false
        workbenchAccessibility?.syncTextInputActive(
            "settings.subtitle.hex.\(fieldID.rawValue)",
            in: accessibilityScope,
            isActive: false
        )
        if let field = fieldRef.field, field.isCurrentlyFocused {
            _ = field.window?.makeFirstResponder(nil)
        }
    }

    private static func filterHexSegment(_ raw: String) -> String {
        let prefix = raw.prefix { $0 != "." && !$0.isNewline }
        let hexChars = prefix.compactMap { character -> Character? in
            guard character.isASCII, character.isHexDigit else {
                return nil
            }
            return Character(character.uppercased())
        }
        return String(hexChars)
    }

    static func normalizeDraft(_ draft: String) -> String {
        String(filterHexSegment(draft).prefix(6))
    }

    static func resolveHexEdit(
        current: String,
        affectedRange: NSRange,
        replacement: String
    ) -> WorkbenchSingleLineEditResult {
        if replacement.isEmpty {
            return .allow
        }

        let currentNSString = current as NSString
        let safeLocation = min(max(0, affectedRange.location), currentNSString.length)
        let safeLength = min(max(0, affectedRange.length), currentNSString.length - safeLocation)
        let safeRange = NSRange(location: safeLocation, length: safeLength)

        let filteredHex = filterHexSegment(replacement)
        guard !filteredHex.isEmpty else {
            return .reject
        }

        let remainingLength = currentNSString.length - safeRange.length
        let availableSlots = max(0, 6 - remainingLength)
        guard availableSlots > 0 else {
            return .reject
        }

        let inserted = String(filteredHex.prefix(availableSlots))
        let prefix = currentNSString.substring(to: safeRange.location)
        let suffix = currentNSString.substring(from: safeRange.location + safeRange.length)
        let updated = prefix + inserted + suffix
        if inserted == replacement
            && updated == currentNSString.replacingCharacters(in: safeRange, with: replacement)
        {
            return .allow
        }
        let cursorLocation = (prefix as NSString).length + (inserted as NSString).length
        return .replace(text: updated, cursorLocation: cursorLocation)
    }

    static func parseRGB(fromHex hex: String) -> (red: Double, green: Double, blue: Double)? {
        let normalized = normalizeDraft(hex)
        var value: UInt64 = 0
        guard Scanner(string: normalized).scanHexInt64(&value) else {
            return nil
        }
        switch normalized.count {
        case 3:
            let r = Double((value >> 8) & 0xF) * 17.0 / 255.0
            let g = Double((value >> 4) & 0xF) * 17.0 / 255.0
            let b = Double(value & 0xF) * 17.0 / 255.0
            return (r, g, b)
        case 6:
            let r = Double((value >> 16) & 0xFF) / 255.0
            let g = Double((value >> 8) & 0xFF) / 255.0
            let b = Double(value & 0xFF) / 255.0
            return (r, g, b)
        default:
            return nil
        }
    }

    static func hexString(for color: SRTSubtitleStyle.Color) -> String {
        let r = Int((min(max(color.red, 0), 1) * 255).rounded())
        let g = Int((min(max(color.green, 0), 1) * 255).rounded())
        let b = Int((min(max(color.blue, 0), 1) * 255).rounded())
        return String(format: "%02X%02X%02X", r, g, b)
    }

    static func hexMatchesColor(_ hex: String, color: SRTSubtitleStyle.Color) -> Bool {
        guard let parsed = parseRGB(fromHex: hex) else {
            return false
        }
        let parsedColor = SRTSubtitleStyle.Color(
            red: parsed.red,
            green: parsed.green,
            blue: parsed.blue,
            alpha: 1
        )
        return hexString(for: parsedColor) == hexString(for: color)
    }

    private func applyDraft(_ rawDraft: String) {
        let normalized = Self.normalizeDraft(rawDraft)
        guard normalized == rawDraft else {
            draft = normalized
            return
        }
        guard normalized.count == 6,
              let rgb = Self.parseRGB(fromHex: normalized)
        else {
            return
        }
        lastCommittedHex = normalized
        updateColorRGB(rgb)
    }

    private func commitDraft() {
        let normalized = Self.normalizeDraft(draft)
        switch normalized.count {
        case 6:
            if let rgb = Self.parseRGB(fromHex: normalized) {
                lastCommittedHex = normalized
                draft = normalized
                updateColorRGB(rgb)
            }
        case 4, 5:
            let truncated3 = String(normalized.prefix(3))
            if let rgb = Self.parseRGB(fromHex: truncated3) {
                lastCommittedHex = truncated3
                draft = truncated3
                updateColorRGB(rgb)
            }
        case 3:
            if let rgb = Self.parseRGB(fromHex: normalized) {
                lastCommittedHex = normalized
                draft = normalized
                updateColorRGB(rgb)
            }
        default:
            draft = lastCommittedHex
        }
    }

    private func updateColorRGB(_ rgb: (red: Double, green: Double, blue: Double)) {
        guard abs(color.red - rgb.red) > 0.0001
            || abs(color.green - rgb.green) > 0.0001
            || abs(color.blue - rgb.blue) > 0.0001
        else {
            return
        }
        color = SRTSubtitleStyle.Color(
            red: rgb.red,
            green: rgb.green,
            blue: rgb.blue,
            alpha: color.alpha
        )
    }
}

struct SettingsSubtitleColorPresetsPopover: View {
    @Binding var color: SRTSubtitleStyle.Color
    let accessibilityLabel: String
    var fieldID: SettingsSubtitleCategory.ColorFieldID = .textColor
    let onSelectPreset: (String) -> Void

    @State private var applyPresetToInput: ((String) -> Void)?

    static var gridWidth: CGFloat {
        let columns = CGFloat(WorkbenchControlMetrics.redesignSettingsColorPresetColumns)
        let slot = WorkbenchControlMetrics.redesignSettingsColorPresetSlotSize
        let gap = WorkbenchControlMetrics.redesignSpacing1
        return columns * slot + (columns - 1) * gap
    }

    static var gridHeight: CGFloat {
        let columns = WorkbenchControlMetrics.redesignSettingsColorPresetColumns
        let rowCount = CGFloat((SettingsSubtitleColorField.presetHexColors.count + columns - 1) / columns)
        let slot = WorkbenchControlMetrics.redesignSettingsColorPresetSlotSize
        let gap = WorkbenchControlMetrics.redesignSpacing1
        return rowCount * slot + max(0, rowCount - 1) * gap
    }

    static var panelSize: CGSize {
        let width = gridWidth + WorkbenchControlMetrics.redesignSpacing3 * 2
        let height = WorkbenchControlMetrics.redesignSpacing3
            + gridHeight
            + WorkbenchControlMetrics.redesignSpacing2
            + WorkbenchControlMetrics.redesignFieldHeight
            + WorkbenchControlMetrics.redesignSpacing4
        return CGSize(width: width, height: height)
    }

    var body: some View {
        let columns = WorkbenchControlMetrics.redesignSettingsColorPresetColumns
        let presets = SettingsSubtitleColorField.presetHexColors
        let rowCount = (presets.count + columns - 1) / columns

        VStack(spacing: WorkbenchControlMetrics.redesignSpacing2) {
            VStack(spacing: WorkbenchControlMetrics.redesignSpacing1) {
                ForEach(0..<rowCount, id: \.self) { rowIndex in
                    HStack(spacing: WorkbenchControlMetrics.redesignSpacing1) {
                        ForEach(0..<columns, id: \.self) { columnIndex in
                            let index = rowIndex * columns + columnIndex
                            if index < presets.count {
                                let hex = presets[index]
                                SettingsSubtitleColorPresetButton(
                                    hex: hex,
                                    nodeID: "settings.subtitle.preset.\(fieldID.rawValue).\(index)",
                                    isSelected: SettingsSubtitleColorField.hexMatchesColor(hex, color: color),
                                    onSelect: { selectPreset(hex) }
                                )
                            }
                        }
                    }
                }
            }

            SettingsSubtitleColorField(
                color: $color,
                accessibilityLabel: accessibilityLabel,
                fieldID: fieldID,
                onApplyPreset: onSelectPreset,
                onBindApplyPreset: { applier in
                    applyPresetToInput = applier
                }
            )
            .padding(.horizontal, WorkbenchControlMetrics.redesignSpacing1)
        }
        .padding(.top, WorkbenchControlMetrics.redesignSpacing3)
        .padding(.horizontal, WorkbenchControlMetrics.redesignSpacing3)
        .padding(.bottom, WorkbenchControlMetrics.redesignSpacing4)
        .frame(width: Self.panelSize.width, height: Self.panelSize.height)
        .background(
            RoundedRectangle(
                cornerRadius: WorkbenchControlMetrics.redesignMenuRadius,
                style: .continuous
            )
            .fill(WorkbenchRedesignColors.bgPopover)
            .shadowToken(
                WorkbenchRedesignColors.shadowPopover,
                cornerRadius: WorkbenchControlMetrics.redesignMenuRadius
            )
        )
        .overlay(
            RoundedRectangle(
                cornerRadius: WorkbenchControlMetrics.redesignMenuRadius,
                style: .continuous
            )
            .strokeBorder(
                WorkbenchRedesignColors.borderMuted,
                lineWidth: WorkbenchControlMetrics.redesignControlBorderWidth
            )
        )
        .environment(\.workbenchAccessibilityScope, .settingsColorPopover(fieldID))
    }

    private func selectPreset(_ hex: String) {
        if let applyPresetToInput {
            applyPresetToInput(hex)
        } else {
            onSelectPreset(hex)
        }
    }
}

private struct SettingsSubtitleColorPresetButton: View {
    let hex: String
    let nodeID: String
    let isSelected: Bool
    let onSelect: () -> Void

    @State private var isAccessibilityFocused = false

    var body: some View {
        Button(action: onSelect) {
            ZStack {
                if isSelected && !isAccessibilityFocused {
                    RoundedRectangle(
                        cornerRadius: WorkbenchControlMetrics.redesignSettingsColorPresetSlotRadius,
                        style: .continuous
                    )
                    .strokeBorder(
                        WorkbenchRedesignColors.settingsColorSwatchSelectedRing,
                        lineWidth: WorkbenchControlMetrics.redesignSettingsColorSwatchSelectedRingWidth
                    )
                }

                SettingsSubtitleColorSwatch(color: Color(nsColor: .hex(hex)))
                    .frame(
                        width: WorkbenchControlMetrics.redesignSettingsColorPresetSwatchSize,
                        height: WorkbenchControlMetrics.redesignSettingsColorPresetSwatchSize
                    )
                    .workbenchAccessibilityNode(
                        id: nodeID,
                        cornerRadius: WorkbenchControlMetrics.redesignSettingsColorSwatchRadius,
                        onAccessibilityFocusChange: { isAccessibilityFocused = $0 },
                        onActivate: {
                            onSelect()
                            return true
                        }
                    )
            }
            .frame(
                width: WorkbenchControlMetrics.redesignSettingsColorPresetSlotSize,
                height: WorkbenchControlMetrics.redesignSettingsColorPresetSlotSize
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(StaticButtonStyle())
        .focusable(false)
    }
}

private extension SRTSubtitleStyle.Color {
    var opaqueSwiftUIColor: SwiftUI.Color {
        SwiftUI.Color(nsColor: NSColor(
            srgbRed: CGFloat(red),
            green: CGFloat(green),
            blue: CGFloat(blue),
            alpha: 1
        ))
    }
}
