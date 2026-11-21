import AppKit
import SwiftUI

/// Settings / General's Language group.
struct SettingsLanguageCategory: View {
    @EnvironmentObject private var localization: AppLocalizationStore
    @Environment(\.workbenchAccessibility) private var workbenchAccessibility

    @State private var isLanguageMenuOpen = false
    @State private var languageTriggerAnchor = MenuAnchorHandle()

    var body: some View {
        SettingsGroup(title: L("settings.category.language")) {
            SettingsRow(L("settings.language.field")) {
                WorkbenchAccessibilityReader { accessibility in
                    SettingsSubtitleFontTrigger(
                        title: localization.language.displayName,
                        isOpen: isLanguageMenuOpen,
                        isFocused: accessibility?.isSettingsFocused(.languageDropdown) == true
                    ) {
                        toggleLanguageMenu()
                    }
                    .background(MenuAnchorProbe(handle: languageTriggerAnchor))
                }
            }
        }
        .workbenchPopover(
            isPresented: $isLanguageMenuOpen,
            configuration: {
                WorkbenchPopoverConfiguration(
                    anchor: languageTriggerAnchor,
                    kind: .cardMenu,
                    gap: WorkbenchControlMetrics.redesignSpacing1,
                    shrinksToFit: false,
                    selectablePositions: Array(AppLanguage.allCases.indices),
                    telemetry: (menuID: "settings_language_menu", trigger: "dropdown_button"),
                    measureSize: { _, _ in
                        SettingsLanguageMenu.panelSize
                    },
                    onActivate: { position in
                        guard AppLanguage.allCases.indices.contains(position) else {
                            return
                        }
                        localization.set(AppLanguage.allCases[position])
                    }
                )
            },
            content: { _, highlight, dismiss in
                SettingsLanguageMenu(
                    selectedLanguage: localization.language,
                    highlight: highlight,
                    onSelect: { language in
                        dismiss()
                        localization.set(language)
                    }
                )
            }
        )
        .onAppear {
            workbenchAccessibility?.onToggleSettingsLanguageMenu = {
                toggleLanguageMenu()
            }
        }
        .onDisappear {
            workbenchAccessibility?.onToggleSettingsLanguageMenu = nil
            isLanguageMenuOpen = false
        }
    }

    private func toggleLanguageMenu() {
        if isLanguageMenuOpen {
            isLanguageMenuOpen = false
        } else {
            _ = workbenchAccessibility?.clearSettingsFocus(keepTextInputFocus: false)
            isLanguageMenuOpen = true
        }
    }
}

struct SettingsLanguageMenu: View {
    static let itemStackWidth =
        WorkbenchControlMetrics.redesignSettingsPopupWidth - MenuMetrics.padding * 2
    static let panelSize = CGSize(
        width: WorkbenchControlMetrics.redesignSettingsPopupWidth,
        height: CGFloat(AppLanguage.allCases.count) * WorkbenchControlMetrics.redesignMenuItemHeight
            + MenuMetrics.padding * 2
    )

    let selectedLanguage: AppLanguage
    @ObservedObject var highlight: MenuHighlightModel
    let onSelect: (AppLanguage) -> Void
    private let localizationRevision = AppLocalizationRevisionStore.shared.revision
    @ObservedObject private var localizationObserver = AppLocalizationRevisionStore.shared

    var body: some View {
        let _ = (localizationRevision, localizationObserver.revision)
        WorkbenchPopoverPanel(
            maximumHeight: MenuMetrics.maximumHeight,
            highlight: highlight
        ) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(AppLanguage.allCases.enumerated()), id: \.element.id) { position, language in
                    WorkbenchPopoverRow(
                        title: language.displayName,
                        isSelected: selectedLanguage == language,
                        isHighlighted: highlight.isSelected(position),
                        isRowHovered: highlight.isHovered(position),
                        isAccessibilityFocused: highlight.isAccessibilityFocused(position),
                        showsCheckmarkSlot: true,
                        action: {
                            onSelect(language)
                        },
                        onHoverChange: { isHovered in
                            highlight.noteHover(isHovered, at: position)
                        }
                    )
                    .id(position)
                }
            }
            .frame(width: Self.itemStackWidth, alignment: .leading)
        }
    }
}
