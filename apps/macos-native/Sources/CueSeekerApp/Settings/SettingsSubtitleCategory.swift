import CueSeekerPlayback
import SwiftUI

/// Settings / Subtitle: how SRT subtitles look and where they sit. See
/// `docs/human/requirements/20260913-Feature-SRT Subtitle Style And Position
/// Settings.md`, `docs/human/requirements/20260914-UI-Settings Categories
/// Merge And Grouped Card Layout.md`,
/// `docs/human/requirements/20261016-UI-Subtitle Settings Simplification And
/// Controls Refinement.md`, and
/// `docs/human/requirements/20261024-UI-Subtitle Font Menu Redesign And
/// Performance Optimization.md`.
struct SettingsSubtitleCategory: View {
    private enum SubtitlePopoverItem: Identifiable, Equatable {
        case font
        case color(ColorFieldID)

        var id: String {
            switch self {
            case .font:
                "font"
            case .color(let fieldID):
                "color:\(fieldID.rawValue)"
            }
        }
    }

    enum ColorFieldID: String, Hashable, CaseIterable {
        case textColor
        case outlineColor
        case backgroundColor
        case shadowColor

        var styleKeyPath: WritableKeyPath<SRTSubtitleStyle, SRTSubtitleStyle.Color> {
            switch self {
            case .textColor: \.textColor
            case .outlineColor: \.outlineColor
            case .backgroundColor: \.backgroundColor
            case .shadowColor: \.shadowColor
            }
        }

        var accessibilityLabel: String {
            switch self {
            case .textColor: L("settings.subtitle.color")
            case .outlineColor: L("settings.subtitle.outline_color")
            case .backgroundColor: L("settings.subtitle.background_color")
            case .shadowColor: L("settings.subtitle.shadow_color")
            }
        }
    }

    // Observed so the copy below is re-read when the language changes.
    @EnvironmentObject private var localization: AppLocalizationStore
    @EnvironmentObject private var settingsStore: SettingsStore
    @Environment(\.workbenchAccessibility) private var workbenchAccessibility

    @State private var isFontMenuOpen = false
    @State private var fontTriggerAnchor = MenuAnchorHandle()
    @State private var colorTriggerAnchors: [ColorFieldID: MenuAnchorHandle] = Dictionary(
        uniqueKeysWithValues: ColorFieldID.allCases.map { ($0, MenuAnchorHandle()) }
    )
    @State private var availableFonts: [SettingsSubtitleFontOption] = []

    private var activePopoverBinding: Binding<SubtitlePopoverItem?> {
        Binding(
            get: {
                if let colorFieldID = settingsStore.activeSubtitleColorPopover {
                    return .color(colorFieldID)
                }
                return isFontMenuOpen ? .font : nil
            },
            set: { newValue in
                switch newValue {
                case .font:
                    cleanupColorPopoverState()
                    isFontMenuOpen = true
                case .color(let fieldID):
                    isFontMenuOpen = false
                    openColorPopover(for: fieldID)
                case nil:
                    isFontMenuOpen = false
                    cleanupColorPopoverState()
                }
            }
        )
    }

    private var isColorPopoverAccessibilityFocused: Bool {
        if case .settingsColorPopover = workbenchAccessibility?.settingsFocus?.scope {
            return true
        }
        return false
    }

    var body: some View {
        let style = settingsStore.srtSubtitleStyle
        let systemFontTitle = L("settings.subtitle.system_font")

        VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing6) {
            SettingsGroup(title: L("settings.subtitle.section.text")) {
                row(L("settings.subtitle.font"), isFirst: true) {
                    WorkbenchSettingsPopupTrigger(
                        title: SettingsStore.subtitleFontTitle(style.fontName, availableFonts: availableFonts),
                        isOpen: isFontMenuOpen,
                        accessibilityNodeID: "settings.subtitle.fontDropdown"
                    ) {
                        toggleFontMenu()
                    }
                    .background(MenuAnchorProbe(handle: fontTriggerAnchor))
                }
                row(L("settings.subtitle.size")) {
                    numberField(\.size, minimum: SRTSubtitleStyle.minimumSize, maximum: SettingsSubtitleBounds.sizeMaximum, unit: "px", fieldID: "subtitleSize", label: L("settings.subtitle.size"))
                }
                row(L("settings.subtitle.style")) {
                    HStack(spacing: WorkbenchControlMetrics.redesignSpacing6) {
                        checkbox(L("settings.subtitle.bold"), \.isBold, nodeID: "settings.subtitle.bold")
                        checkbox(L("settings.subtitle.italic"), \.isItalic, nodeID: "settings.subtitle.italic")
                    }
                }
                row(L("settings.subtitle.color")) {
                    colorTrigger(for: .textColor)
                }
                row(L("settings.subtitle.letter_spacing")) {
                    numberField(\.letterSpacing, minimum: SettingsSubtitleBounds.spacingMinimum, maximum: SettingsSubtitleBounds.spacingMaximum, unit: "px", fieldID: "subtitleLetterSpacing", label: L("settings.subtitle.letter_spacing"))
                }
                row(L("settings.subtitle.line_spacing")) {
                    numberField(\.lineSpacing, minimum: SettingsSubtitleBounds.spacingMinimum, maximum: SettingsSubtitleBounds.spacingMaximum, unit: "px", fieldID: "subtitleLineSpacing", label: L("settings.subtitle.line_spacing"))
                }
            }

            SettingsGroup(title: L("settings.subtitle.section.position")) {
                row(L("settings.subtitle.horizontal"), isFirst: true) {
                    segmentedControl(\.horizontalAlignment, nodeIDPrefix: "settings.subtitle.horizontal")
                }
                row(L("settings.subtitle.margin_x")) {
                    numberField(\.marginX, minimum: SettingsSubtitleBounds.marginMinimum, maximum: SettingsSubtitleBounds.marginMaximum, unit: "px", fieldID: "subtitleMarginX", label: L("settings.subtitle.margin_x"))
                }
                row(L("settings.subtitle.vertical")) {
                    segmentedControl(\.verticalAlignment, nodeIDPrefix: "settings.subtitle.vertical")
                }
                row(L("settings.subtitle.margin_y")) {
                    numberField(\.marginY, minimum: SettingsSubtitleBounds.marginMinimum, maximum: SettingsSubtitleBounds.marginMaximum, unit: "px", fieldID: "subtitleMarginY", label: L("settings.subtitle.margin_y"))
                }
            }

            SettingsGroup(title: L("settings.subtitle.section.border")) {
                row(L("settings.subtitle.border_type"), isFirst: true) {
                    segmentedControl(\.borderType, nodeIDPrefix: "settings.subtitle.borderType")
                }
                if style.borderType == .outline {
                    row(L("settings.subtitle.outline_color")) {
                        colorTrigger(for: .outlineColor)
                    }
                    row(L("settings.subtitle.outline_width")) {
                        numberField(\.outlineWidth, minimum: SettingsSubtitleBounds.effectMinimum, maximum: SettingsSubtitleBounds.effectMaximum, unit: "px", fieldID: "subtitleOutlineWidth", label: L("settings.subtitle.outline_width"))
                    }
                } else {
                    row(L("settings.subtitle.background_color")) {
                        colorTrigger(for: .backgroundColor)
                    }
                    row(L("settings.subtitle.background_opacity")) {
                        opacityField(\.backgroundColor, fieldID: "subtitleBackgroundOpacity", label: L("settings.subtitle.background_opacity"))
                    }
                }
                row(L("settings.subtitle.blur")) {
                    numberField(\.blur, minimum: SettingsSubtitleBounds.effectMinimum, maximum: SettingsSubtitleBounds.effectMaximum, unit: nil, fieldID: "subtitleBlur", label: L("settings.subtitle.blur"))
                }
            }

            SettingsGroup(title: L("settings.subtitle.section.shadow")) {
                row(L("settings.subtitle.shadow_color"), isFirst: true) {
                    colorTrigger(for: .shadowColor)
                }
                row(L("settings.subtitle.shadow_opacity")) {
                    opacityField(\.shadowColor, fieldID: "subtitleShadowOpacity", label: L("settings.subtitle.shadow_opacity"))
                }
                row(L("settings.subtitle.shadow_offset")) {
                    numberField(\.shadowOffset, minimum: SettingsSubtitleBounds.effectMinimum, maximum: SettingsSubtitleBounds.effectMaximum, unit: "px", fieldID: "subtitleShadowOffset", label: L("settings.subtitle.shadow_offset"))
                }
            }

            HStack(spacing: 0) {
                Spacer(minLength: 0)

                WorkbenchButton(
                    title: L("settings.subtitle.restore_defaults"),
                    icon: .arrowCounterClockwise,
                    accessibilityNodeID: "settings.subtitle.restoreDefaults"
                ) {
                    closeAllPopovers()
                    _ = workbenchAccessibility?.clearSettingsFocus(keepTextInputFocus: false)
                    settingsStore.restoreDefaultSubtitleStyle()
                }
                .disabled(style == SRTSubtitleStyle())
                .workbenchTooltip(
                    scenarioID: "disabled.settings.subtitle.restore_defaults",
                    surface: .settings,
                    isActive: style == SRTSubtitleStyle(),
                    label: L("tooltip.disabled.settings.subtitle.restore_defaults")
                )
            }
        }
        .workbenchPopover(
            item: activePopoverBinding,
            configuration: { item in
                popoverConfiguration(for: item, systemFontTitle: systemFontTitle)
            },
            content: { item, layout, highlight, dismiss in
                switch item {
                case .font:
                    let metrics = SettingsSubtitleFontMenu.measureMetrics(
                        systemFontTitle: systemFontTitle,
                        availableFonts: availableFonts
                    )
                    SettingsSubtitleFontMenu(
                        systemFontTitle: systemFontTitle,
                        availableFonts: availableFonts,
                        selectedFontName: style.fontName,
                        maximumHeight: layout.maximumHeight,
                        itemStackWidth: metrics.itemStackWidth,
                        dividerHeight: metrics.dividerHeight,
                        highlight: highlight,
                        onSelect: { option in
                            dismiss()
                            selectFontOption(option)
                        }
                    )
                case .color(let fieldID):
                    SettingsSubtitleColorPresetsPopover(
                        color: colorBinding(for: fieldID),
                        accessibilityLabel: fieldID.accessibilityLabel,
                        fieldID: fieldID,
                        onSelectPreset: { presetHex in
                            applyPresetColor(presetHex, for: fieldID)
                        }
                    )
                }
            }
        )
        .onAppear {
            if availableFonts.isEmpty {
                availableFonts = SettingsStore.loadSystemFonts()
            }
        }
        .onChange(of: style.borderType) { _ in
            if settingsStore.activeSubtitleColorPopover == .outlineColor
                || settingsStore.activeSubtitleColorPopover == .backgroundColor
            {
                cleanupColorPopoverState()
            }
        }
        .onDisappear {
            closeAllPopovers()
        }
    }

    private func popoverConfiguration(
        for item: SubtitlePopoverItem,
        systemFontTitle: String
    ) -> WorkbenchPopoverConfiguration {
        switch item {
        case .font:
            let fonts = availableFonts
            let metrics = SettingsSubtitleFontMenu.measureMetrics(
                systemFontTitle: systemFontTitle,
                availableFonts: fonts
            )
            return WorkbenchPopoverConfiguration(
                anchor: .handle(fontTriggerAnchor),
                kind: .excerptDestinationMenu,
                gap: WorkbenchControlMetrics.redesignSpacing1,
                boundary: .dropdown(),
                shrinksToFit: true,
                prefersTrailingAlignment: true,
                selectablePositions: Array(0...fonts.count),
                initiallySuppressed: true,
                telemetry: (menuID: "settings_subtitle_font_menu", trigger: "dropdown_button"),
                measureSize: { maxHeight, _ in
                    SettingsSubtitleFontMenu.panelSize(
                        availableFontCount: fonts.count,
                        itemStackWidth: metrics.itemStackWidth,
                        dividerHeight: metrics.dividerHeight,
                        maximumHeight: maxHeight
                    )
                },
                onActivate: { position in
                    guard let option = SettingsSubtitleFontMenu.option(
                        at: position,
                        availableFonts: fonts,
                        systemFontTitle: systemFontTitle
                    ) else {
                        return
                    }
                    selectFontOption(option)
                }
            )

        case .color(let fieldID):
            return WorkbenchPopoverConfiguration(
                anchor: .handle(colorTriggerAnchors[fieldID] ?? MenuAnchorHandle()),
                kind: .colorPicker,
                gap: WorkbenchControlMetrics.redesignSpacing1,
                edgeInset: WorkbenchControlMetrics.redesignSpacing2,
                shrinksToFit: false,
                prefersTrailingAlignment: true,
                telemetry: (
                    menuID: "settings_subtitle_color_popover_\(fieldID.rawValue)",
                    trigger: "color_swatch"
                ),
                measureSize: { _, _ in SettingsSubtitleColorPresetsPopover.panelSize },
                onDismiss: { cleanupColorPopoverState() }
            )
        }
    }

    private func toggleColorPopover(for id: ColorFieldID) {
        if settingsStore.activeSubtitleColorPopover == id {
            cleanupColorPopoverState()
        } else {
            openColorPopover(for: id)
        }
    }

    private func openColorPopover(for id: ColorFieldID) {
        _ = workbenchAccessibility?.clearSettingsFocus(keepTextInputFocus: false)
        isFontMenuOpen = false
        if settingsStore.activeSubtitleColorPopover != id {
            settingsStore.activeSubtitleColorPopover = id
        }
    }

    private func cleanupColorPopoverState() {
        guard settingsStore.activeSubtitleColorPopover != nil || isColorPopoverAccessibilityFocused else {
            return
        }
        workbenchAccessibility?.unfocusAllTextInputs(in: .settings)
        if isColorPopoverAccessibilityFocused {
            _ = workbenchAccessibility?.clearSettingsFocus(keepTextInputFocus: false)
        }
        if settingsStore.activeSubtitleColorPopover != nil {
            settingsStore.activeSubtitleColorPopover = nil
        }
    }

    private func toggleFontMenu() {
        if isFontMenuOpen {
            isFontMenuOpen = false
        } else {
            _ = workbenchAccessibility?.clearSettingsFocus(keepTextInputFocus: false)
            cleanupColorPopoverState()
            if availableFonts.isEmpty {
                availableFonts = SettingsStore.loadSystemFonts()
            }
            isFontMenuOpen = true
        }
    }

    private func selectFontOption(_ option: SettingsSubtitleFontOption) {
        DebugInteractionLatencyProbe.measureMenuItemAction(
            menuID: "settings_subtitle_font_menu",
            item: option.title
        ) {
            settingsStore.srtSubtitleStyle.fontName = SettingsStore.resolvedFontName(for: option)
        }
    }

    private func closeAllPopovers() {
        cleanupColorPopoverState()
        isFontMenuOpen = false
    }

    /// A row, with the line above it unless it opens its card.
    @ViewBuilder
    private func row<Content: View>(
        _ title: String,
        isFirst: Bool = false,
        @ViewBuilder content: () -> Content
    ) -> some View {
        if !isFirst {
            SettingsRowDivider()
        }
        SettingsRow(title) {
            content()
        }
    }

    private func numberField(
        _ keyPath: WritableKeyPath<SRTSubtitleStyle, Double>,
        minimum: Double,
        maximum: Double,
        unit: String?,
        fieldID: String,
        label: String
    ) -> some View {
        WorkbenchNumberField(
            value: Binding(
                get: { Int(settingsStore.srtSubtitleStyle[keyPath: keyPath].rounded()) },
                set: { settingsStore.srtSubtitleStyle[keyPath: keyPath] = Double($0) }
            ),
            minimum: Int(minimum.rounded()),
            maximum: Int(maximum.rounded()),
            unit: unit,
            accessibilityLabel: label,
            accessibilityNodeID: "settings.subtitle.\(fieldID)"
        )
    }

    private func opacityField(
        _ colorKeyPath: WritableKeyPath<SRTSubtitleStyle, SRTSubtitleStyle.Color>,
        fieldID: String,
        label: String
    ) -> some View {
        WorkbenchNumberField(
            value: Binding(
                get: {
                    Int((settingsStore.srtSubtitleStyle[keyPath: colorKeyPath].alpha * 100).rounded())
                },
                set: { percentage in
                    let clamped = min(
                        max(Double(percentage), SettingsSubtitleBounds.opacityMinimum),
                        SettingsSubtitleBounds.opacityMaximum
                    )
                    settingsStore.srtSubtitleStyle[keyPath: colorKeyPath].alpha = clamped / 100.0
                }
            ),
            minimum: Int(SettingsSubtitleBounds.opacityMinimum.rounded()),
            maximum: Int(SettingsSubtitleBounds.opacityMaximum.rounded()),
            unit: "%",
            accessibilityLabel: label,
            accessibilityNodeID: "settings.subtitle.\(fieldID)"
        )
    }

    private func colorTrigger(for id: ColorFieldID) -> some View {
        SettingsSubtitleColorTrigger(
            color: settingsStore.srtSubtitleStyle[keyPath: id.styleKeyPath],
            accessibilityLabel: id.accessibilityLabel,
            isOpen: settingsStore.activeSubtitleColorPopover == id,
            accessibilityNodeID: "settings.subtitle.color.\(id.rawValue)"
        ) {
            toggleColorPopover(for: id)
        }
        .background(MenuAnchorProbe(handle: colorTriggerAnchors[id] ?? MenuAnchorHandle()))
    }

    private func colorBinding(for id: ColorFieldID) -> Binding<SRTSubtitleStyle.Color> {
        let keyPath = id.styleKeyPath
        return Binding(
            get: { settingsStore.srtSubtitleStyle[keyPath: keyPath] },
            set: { settingsStore.srtSubtitleStyle[keyPath: keyPath] = $0 }
        )
    }

    private func applyPresetColor(_ presetHex: String, for id: ColorFieldID) {
        DebugInteractionLatencyProbe.measureMenuItemAction(
            menuID: "settings_subtitle_color_popover_\(id.rawValue)",
            item: presetHex
        ) {
            settingsStore.applySubtitlePresetColor(presetHex, for: id)
        }
    }

    private func checkbox(
        _ title: String,
        _ keyPath: WritableKeyPath<SRTSubtitleStyle, Bool>,
        nodeID: String
    ) -> some View {
        let isChecked = settingsStore.srtSubtitleStyle[keyPath: keyPath]

        return Button {
            settingsStore.srtSubtitleStyle[keyPath: keyPath].toggle()
        } label: {
            HStack(spacing: WorkbenchControlMetrics.redesignSpacing2) {
                WorkbenchCheckboxGlyph(
                    state: isChecked ? .checked : .unchecked,
                    isEnabled: true,
                    size: WorkbenchControlMetrics.redesignCheckboxSize
                )
                .workbenchAccessibilityNode(
                    id: nodeID,
                    isCircular: true,
                    onActivate: {
                        settingsStore.srtSubtitleStyle[keyPath: keyPath].toggle()
                        return true
                    }
                )

                Text(title)
                    .font(.system(size: WorkbenchControlMetrics.redesignFontSizeBody))
                    .foregroundStyle(WorkbenchRedesignColors.textPrimary)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(StaticButtonStyle())
        .focusable(false)
    }

    private func segmentedControl<Option: SettingsSubtitleOption>(
        _ keyPath: WritableKeyPath<SRTSubtitleStyle, Option>,
        nodeIDPrefix: String
    ) -> some View {
        WorkbenchSegmentedControl(
            options: Array(Option.allCases),
            selection: Binding(
                get: { settingsStore.srtSubtitleStyle[keyPath: keyPath] },
                set: { settingsStore.srtSubtitleStyle[keyPath: keyPath] = $0 }
            ),
            title: \.title,
            accessibilityLabel: \.title,
            accessibilityNodeID: { "\(nodeIDPrefix).\(String(describing: $0))" }
        )
    }
}

enum SettingsSubtitleBounds {
    static let sizeMaximum: Double = 200
    static let spacingMinimum: Double = 0
    static let spacingMaximum: Double = 100
    static let marginMinimum: Double = 0
    static let marginMaximum: Double = 500
    static let effectMinimum: Double = 0
    static let effectMaximum: Double = 50
    static let opacityMinimum: Double = 0
    static let opacityMaximum: Double = 100
}

private protocol SettingsSubtitleOption: Hashable, CaseIterable {
    var title: String { get }
}

extension SRTSubtitleStyle.BorderType: SettingsSubtitleOption {
    fileprivate var title: String {
        switch self {
        case .outline: L("settings.subtitle.border_type.outline")
        case .backgroundBox: L("settings.subtitle.border_type.background_box")
        }
    }
}

extension SRTSubtitleStyle.HorizontalAlignment: SettingsSubtitleOption {
    fileprivate var title: String {
        switch self {
        case .left: L("settings.subtitle.left")
        case .center: L("settings.subtitle.center")
        case .right: L("settings.subtitle.right")
        }
    }
}

extension SRTSubtitleStyle.VerticalAlignment: SettingsSubtitleOption {
    fileprivate var title: String {
        switch self {
        case .top: L("settings.subtitle.top")
        case .center: L("settings.subtitle.center")
        case .bottom: L("settings.subtitle.bottom")
        }
    }
}
