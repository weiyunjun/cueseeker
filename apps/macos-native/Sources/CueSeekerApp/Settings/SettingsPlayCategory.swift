import SwiftUI

/// Settings / Play's Play group.
struct SettingsPlayCategory: View {
    // Observed so the copy below is re-read when the language changes.
    @EnvironmentObject private var localization: AppLocalizationStore
    @EnvironmentObject private var settingsStore: SettingsStore

    var body: some View {
        SettingsGroup(title: L("settings.category.play")) {
            SettingsRow(L("settings.play.auto_pause")) {
                Toggle("", isOn: $settingsStore.autoPauseAfterCueFinishesEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .focusable(false)
                    .workbenchAccessibilityNode(
                        id: "settings.play.autoPause",
                        isCapsule: true,
                        onActivate: {
                            settingsStore.autoPauseAfterCueFinishesEnabled.toggle()
                            return true
                        }
                    )
            }

            SettingsRowDivider()

            SettingsRow(L("settings.play.auto_switch")) {
                Toggle("", isOn: $settingsStore.autoSwitchToNextCuesInPlaylistEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .focusable(false)
                    .workbenchAccessibilityNode(
                        id: "settings.play.autoSwitch",
                        isCapsule: true,
                        onActivate: {
                            settingsStore.autoSwitchToNextCuesInPlaylistEnabled.toggle()
                            return true
                        }
                    )
                    .disabled(!settingsStore.autoPauseAfterCueFinishesEnabled)
                    .workbenchTooltip(
                        scenarioID: "disabled.settings.play.auto_switch",
                        surface: .settings,
                        isActive: !settingsStore.autoPauseAfterCueFinishesEnabled,
                        label: L("tooltip.disabled.settings.play.auto_switch")
                    )
            }

            SettingsRowDivider()

            SettingsRow(L("settings.play.auto_switch_gap")) {
                WorkbenchNumberField(
                    value: Binding(
                        get: { settingsStore.autoSwitchCueSequenceGapMilliseconds },
                        set: { settingsStore.setAutoSwitchCueSequenceGapMilliseconds($0) }
                    ),
                    minimum: SettingsStore.autoSwitchCueSequenceGapMinimumMilliseconds,
                    maximum: SettingsStore.autoSwitchCueSequenceGapMaximumMilliseconds,
                    placeholder: "\(SettingsStore.autoSwitchCueSequenceGapDefaultMilliseconds)",
                    unit: "ms",
                    accessibilityNodeID: "settings.play.autoSwitchGap"
                )
                .frame(width: WorkbenchControlMetrics.redesignSettingsNumberFieldWidth)
            }
        }
    }
}
