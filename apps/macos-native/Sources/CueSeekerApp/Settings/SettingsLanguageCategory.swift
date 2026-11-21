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
                    kind: .excerptDestinationMenu,
                    gap: WorkbenchControlMetrics.redesignSpacing1,
                    boundary: .dropdown(),
                    shrinksToFit: true,
                    prefersTrailingAlignment: true,
                    selectablePositions: Array(AppLanguage.allCases.indices),
                    telemetry: (menuID: "settings_language_menu", trigger: "dropdown_button"),
                    measureSize: { maxHeight, _ in
                        SettingsLanguageMenu.panelSize(maximumHeight: maxHeight)
                    },
                    onActivate: { position in
                        guard AppLanguage.allCases.indices.contains(position) else {
                            return
                        }
                        localization.set(AppLanguage.allCases[position])
                    }
                )
            },
            content: { layout, highlight, dismiss in
                SettingsLanguageMenu(
                    selectedLanguage: localization.language,
                    maximumHeight: layout.maximumHeight,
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
    static let panelSize = panelSize(maximumHeight: MenuMetrics.maximumHeight)

    static func panelSize(maximumHeight: CGFloat) -> CGSize {
        let unclippedHeight = CGFloat(AppLanguage.allCases.count)
            * WorkbenchControlMetrics.redesignMenuItemHeight
            + MenuMetrics.padding * 2
        let reservesStrip = unclippedHeight > floor(maximumHeight)
        let width = WorkbenchControlMetrics.redesignSettingsPopupWidth
            + (reservesStrip ? MenuMetrics.scrollbarStrip : 0)
        let height = max(0, min(unclippedHeight, floor(maximumHeight)))
        return CGSize(width: width, height: height)
    }

    let selectedLanguage: AppLanguage
    var maximumHeight: CGFloat = MenuMetrics.maximumHeight
    @ObservedObject var highlight: MenuHighlightModel
    let onSelect: (AppLanguage) -> Void
    private let localizationRevision = AppLocalizationRevisionStore.shared.revision
    @ObservedObject private var localizationObserver = AppLocalizationRevisionStore.shared

    var body: some View {
        let _ = (localizationRevision, localizationObserver.revision)
        WorkbenchPopoverPanel(
            maximumHeight: maximumHeight,
            checkedPosition: AppLanguage.allCases.firstIndex(of: selectedLanguage),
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
