import AppKit
import CueSeekerCore
import CueSeekerPlayback
import SwiftUI

/// Settings / Playback: General Playback and Cue Queue Playback groups.
struct SettingsPlayCategory: View {
    // Observed so the copy below is re-read when the language changes.
    @EnvironmentObject private var localization: AppLocalizationStore
    @EnvironmentObject private var settingsStore: SettingsStore
    @Environment(\.workbenchAccessibility) private var workbenchAccessibility

    @Binding var isDefaultCurrentCueMenuOpen: Bool
    let defaultCurrentCueTriggerAnchor: MenuAnchorHandle

    var body: some View {
        VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing6) {
            SettingsGroup(title: L("settings.play.section.general")) {
                SettingsRow(L("settings.play.seek_forward_interval")) {
                    WorkbenchNumberField(
                        value: Binding(
                            get: { settingsStore.seekForwardIntervalSeconds },
                            set: { settingsStore.setSeekForwardIntervalSeconds($0) }
                        ),
                        minimum: SettingsStore.seekIntervalMinimumSeconds,
                        maximum: SettingsStore.seekIntervalMaximumSeconds,
                        step: SettingsStore.seekIntervalStepSeconds,
                        unit: "s",
                        accessibilityLabel: L("settings.play.seek_forward_interval"),
                        accessibilityNodeID: "settings.play.seekForwardInterval"
                    )
                }

                SettingsRowDivider()

                SettingsRow(L("settings.play.seek_backward_interval")) {
                    WorkbenchNumberField(
                        value: Binding(
                            get: { settingsStore.seekBackwardIntervalSeconds },
                            set: { settingsStore.setSeekBackwardIntervalSeconds($0) }
                        ),
                        minimum: SettingsStore.seekIntervalMinimumSeconds,
                        maximum: SettingsStore.seekIntervalMaximumSeconds,
                        step: SettingsStore.seekIntervalStepSeconds,
                        unit: "s",
                        accessibilityLabel: L("settings.play.seek_backward_interval"),
                        accessibilityNodeID: "settings.play.seekBackwardInterval"
                    )
                }

                SettingsRowDivider()

                SettingsRow(L("settings.play.playback_speed_interval")) {
                    WorkbenchNumberField(
                        value: Binding(
                            get: { settingsStore.playbackSpeedInterval },
                            set: { settingsStore.setPlaybackSpeedInterval($0) }
                        ),
                        minimum: SettingsStore.playbackSpeedIntervalMinimum,
                        maximum: SettingsStore.playbackSpeedIntervalMaximum,
                        step: SettingsStore.playbackSpeedIntervalStep,
                        unit: "×",
                        accessibilityLabel: L("settings.play.playback_speed_interval"),
                        accessibilityNodeID: "settings.play.playbackSpeedInterval"
                    )
                }

                SettingsRowDivider()

                SettingsRow(L("settings.play.default_current_cue")) {
                    WorkbenchSettingsPopupTrigger(
                        title: settingsStore.defaultCurrentCuePreference.displayName,
                        isOpen: isDefaultCurrentCueMenuOpen,
                        accessibilityNodeID: "settings.play.defaultCurrentCueDropdown"
                    ) {
                        toggleDefaultCurrentCueMenu()
                    }
                    .background(MenuAnchorProbe(handle: defaultCurrentCueTriggerAnchor))
                }

                SettingsRowDivider()

                SettingsRow(L("settings.play.auto_play_next_video")) {
                    Toggle("", isOn: $settingsStore.autoPlayNextVideoEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .focusable(false)
                        .workbenchAccessibilityNode(
                            id: "settings.play.autoPlayNextVideo",
                            isCapsule: true,
                            onActivate: {
                                settingsStore.autoPlayNextVideoEnabled.toggle()
                                return true
                            }
                        )
                }

                SettingsRowDivider()

                SettingsRow(L("settings.decode.decoder")) {
                    WorkbenchSegmentedControl(
                        options: PlaybackDecodeMode.allCases,
                        selection: $settingsStore.playbackDecodeMode,
                        title: Self.decodeModeDisplayName(for:),
                        accessibilityLabel: { L("settings.decode.accessibility", Self.decodeModeDisplayName(for: $0)) },
                        accessibilityNodeID: { "settings.decode.mode.\($0.rawValue)" }
                    )
                }
            }

            SettingsGroup(title: L("settings.play.section.cue_queue")) {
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
                        step: SettingsStore.autoSwitchCueSequenceGapStepMilliseconds,
                        unit: "ms",
                        accessibilityLabel: L("settings.play.auto_switch_gap"),
                        accessibilityNodeID: "settings.play.autoSwitchGap"
                    )
                    .disabled(!settingsStore.autoSwitchToNextCuesInPlaylistEnabled)
                    .workbenchTooltip(
                        scenarioID: "disabled.settings.play.auto_switch_gap",
                        isActive: !settingsStore.autoSwitchToNextCuesInPlaylistEnabled,
                        label: L("tooltip.player.auto_switch_gap.disabled")
                    )
                }
            }
        }
        .onDisappear {
            isDefaultCurrentCueMenuOpen = false
        }
    }

    private static func decodeModeDisplayName(for mode: PlaybackDecodeMode) -> String {
        switch mode {
        case .hardware:
            L("settings.decode.hardware")
        case .software:
            L("settings.decode.software")
        }
    }

    private func toggleDefaultCurrentCueMenu() {
        if isDefaultCurrentCueMenuOpen {
            isDefaultCurrentCueMenuOpen = false
        } else {
            _ = workbenchAccessibility?.clearSettingsFocus(keepTextInputFocus: false)
            isDefaultCurrentCueMenuOpen = true
        }
    }
}

extension SubtitleFocusDefaultCuePreference {
    var displayName: String {
        switch self {
        case .first:
            L("settings.play.default_current_cue.first")
        case .last:
            L("settings.play.default_current_cue.last")
        }
    }
}

extension View {
    func settingsDefaultCurrentCuePopover(
        isPresented: Binding<Bool>,
        anchor: MenuAnchorHandle,
        settingsStore: SettingsStore
    ) -> some View {
        workbenchPopover(
            isPresented: isPresented,
            configuration: {
                WorkbenchPopoverConfiguration(
                    anchor: .handle(anchor),
                    kind: .excerptDestinationMenu,
                    gap: WorkbenchControlMetrics.redesignSpacing1,
                    boundary: .dropdown(),
                    shrinksToFit: true,
                    prefersTrailingAlignment: true,
                    selectablePositions: Array(SubtitleFocusDefaultCuePreference.allCases.indices),
                    initiallySuppressed: true,
                    telemetry: (
                        menuID: "settings_default_current_cue_menu",
                        trigger: "dropdown_button"
                    ),
                    measureSize: { maxHeight, _ in
                        SettingsDefaultCurrentCueMenu.panelSize(maximumHeight: maxHeight)
                    },
                    onActivate: { position in
                        guard SubtitleFocusDefaultCuePreference.allCases.indices.contains(position) else {
                            return
                        }
                        settingsStore.defaultCurrentCuePreference =
                            SubtitleFocusDefaultCuePreference.allCases[position]
                    }
                )
            },
            content: { layout, highlight, dismiss in
                SettingsDefaultCurrentCueMenu(
                    selectedPreference: settingsStore.defaultCurrentCuePreference,
                    maximumHeight: layout.maximumHeight,
                    highlight: highlight,
                    onSelect: { preference in
                        dismiss()
                        settingsStore.defaultCurrentCuePreference = preference
                    }
                )
            }
        )
    }
}

struct SettingsDefaultCurrentCueMenu: View {
    @MainActor
    private static var cachedItemStackWidth: (titles: [String], width: CGFloat)?

    @MainActor
    static func itemStackWidth(
        for titles: [String] = SubtitleFocusDefaultCuePreference.allCases.map(\.displayName)
    ) -> CGFloat {
        if let cached = cachedItemStackWidth, cached.titles == titles {
            return cached.width
        }
        let minimumWidth = WorkbenchControlMetrics.redesignSettingsPopupWidth - MenuMetrics.padding * 2
        let rowHost = NSHostingView(
            rootView: VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(titles.enumerated()), id: \.offset) { _, title in
                    WorkbenchPopoverRow(
                        title: title,
                        showsCheckmarkSlot: true
                    )
                }
            }
            .fixedSize()
        )
        rowHost.layoutSubtreeIfNeeded()
        let width = max(minimumWidth, ceil(rowHost.fittingSize.width))
        cachedItemStackWidth = (titles, width)
        return width
    }

    @MainActor
    static func panelSize(
        maximumHeight: CGFloat = MenuMetrics.maximumHeight,
        titles: [String] = SubtitleFocusDefaultCuePreference.allCases.map(\.displayName)
    ) -> CGSize {
        MenuMetrics.panelSize(
            itemStackWidth: itemStackWidth(for: titles),
            contentHeight: CGFloat(SubtitleFocusDefaultCuePreference.allCases.count)
                * WorkbenchControlMetrics.redesignMenuItemHeight,
            maximumHeight: maximumHeight
        )
    }

    let selectedPreference: SubtitleFocusDefaultCuePreference
    var maximumHeight: CGFloat = MenuMetrics.maximumHeight
    @ObservedObject var highlight: MenuHighlightModel
    let onSelect: (SubtitleFocusDefaultCuePreference) -> Void
    private let localizationRevision = AppLocalizationRevisionStore.shared.revision
    @ObservedObject private var localizationObserver = AppLocalizationRevisionStore.shared

    var body: some View {
        let _ = (localizationRevision, localizationObserver.revision)
        let resolvedItemStackWidth = Self.itemStackWidth()
        WorkbenchPopoverPanel(
            maximumHeight: maximumHeight,
            checkedPosition: SubtitleFocusDefaultCuePreference.allCases.firstIndex(of: selectedPreference),
            highlight: highlight
        ) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(
                    Array(SubtitleFocusDefaultCuePreference.allCases.enumerated()),
                    id: \.element.id
                ) { position, preference in
                    WorkbenchPopoverRow(
                        title: preference.displayName,
                        isSelected: selectedPreference == preference,
                        isHighlighted: highlight.isSelected(position),
                        isRowHovered: highlight.isHovered(position),
                        isAccessibilityFocused: highlight.isAccessibilityFocused(position),
                        showsCheckmarkSlot: true,
                        action: {
                            onSelect(preference)
                        },
                        onHoverChange: { isHovered in
                            highlight.noteHover(isHovered, at: position)
                        }
                    )
                    .workbenchMenuRow(position)
                }
            }
            .frame(width: resolvedItemStackWidth, alignment: .leading)
        }
    }
}
