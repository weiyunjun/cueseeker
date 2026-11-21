import AppKit
import SwiftUI

/// Settings / General's Language group.
struct SettingsLanguageCategory: View {
    private enum LanguageMenuItem: Identifiable, Equatable {
        case language
        var id: Self { self }
    }

    @EnvironmentObject private var localization: AppLocalizationStore
    @Environment(\.workbenchAccessibility) private var workbenchAccessibility

    @State private var activeLanguageMenu: LanguageMenuItem?
    @State private var languageTriggerAnchor = MenuAnchorHandle()

    private var isLanguageMenuOpen: Bool {
        activeLanguageMenu != nil
    }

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
            item: $activeLanguageMenu,
            configuration: { _ in
                WorkbenchPopoverConfiguration(
                    anchor: languageTriggerAnchor,
                    kind: .cardMenu,
                    gap: WorkbenchControlMetrics.redesignSpacing1,
                    shrinksToFit: false,
                    fallbackContainerSize: CGSize(
                        width: WorkbenchControlMetrics.redesignSettingsWindowWidth
                            - WorkbenchControlMetrics.redesignSettingsSidebarWidth,
                        height: WorkbenchControlMetrics.redesignSettingsWindowHeight
                            - WorkbenchControlMetrics.redesignSettingsTitlebarHeight
                    ),
                    fallbackAnchorFrame: CGRect(
                        x: 0,
                        y: 0,
                        width: WorkbenchControlMetrics.redesignSettingsPopupWidth,
                        height: WorkbenchControlMetrics.redesignFieldHeight
                    ),
                    selectablePositions: Array(AppLanguage.allCases.indices),
                    telemetry: (menuID: "settings_language_menu", trigger: "dropdown_button"),
                    measureSize: { _, _ in
                        SettingsLanguageMenu.panelSize
                    },
                    handleKey: { keyCode, isRepeat, highlight, dismiss in
                        highlight.handleStandardMenuKey(
                            keyCode: keyCode,
                            onActivate: {
                                guard !isRepeat,
                                      let position = highlight.activeTriggerPosition,
                                      AppLanguage.allCases.indices.contains(position)
                                else {
                                    return
                                }
                                let chosen = AppLanguage.allCases[position]
                                dismiss()
                                localization.set(chosen)
                            },
                            onDismiss: {
                                if !isRepeat {
                                    dismiss()
                                }
                            }
                        )
                    }
                )
            },
            content: { _, _, highlight, dismiss in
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
            activeLanguageMenu = nil
        }
    }

    private func toggleLanguageMenu() {
        if isLanguageMenuOpen {
            activeLanguageMenu = nil
        } else {
            _ = workbenchAccessibility?.clearSettingsFocus(keepTextInputFocus: false)
            activeLanguageMenu = .language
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
