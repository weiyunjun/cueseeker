import SwiftUI

/// The App's entries in a top bar's trailing region: Task, then Settings, at
/// `--spacing-1`. The Workbench top bar, the player top bar and the Playback
/// Overlay's top bar all show the same pair, so what belongs to the App rather
/// than to the page is in the same place on every page. A bar that draws the
/// pair on another surface passes that surface's own colors.
struct TopbarAppEntries: View {
    @EnvironmentObject private var appState: AppCoordinator
    // Observed so the entries' labels are re-read when the language changes.
    @EnvironmentObject private var localization: AppLocalizationStore
    var showsCommandPanel: Bool = false
    var iconColor: Color? = nil
    var openIconColor: Color? = nil
    var hoverBackground: Color = WorkbenchRedesignColors.bgHover
    var pressedBackground: Color = WorkbenchRedesignColors.bgPressed
    var openBackground: Color? = nil
    var countBackground: Color = WorkbenchRedesignColors.badgeNeutralBg
    var countHoverBackground: Color? = nil
    var countPressedBackground: Color? = nil
    var countTextColor: Color = WorkbenchRedesignColors.textSecondary
    var isPlayerChrome: Bool = false
    var commandPanelNodeID: String? = nil
    var taskNodeID: String? = nil
    var settingsNodeID: String? = nil
    var isAccessibilityEnabled: Bool = true

    var body: some View {
        HStack(spacing: WorkbenchControlMetrics.redesignSpacing1) {
            if showsCommandPanel {
                CommandPanelEntryButton(
                    playbackRouteVisibility: appState.playback.routeVisibility,
                    iconColor: iconColor,
                    openIconColor: openIconColor,
                    hoverBackground: hoverBackground,
                    pressedBackground: pressedBackground,
                    openBackground: openBackground,
                    isPlayerChrome: isPlayerChrome,
                    accessibilityNodeID: commandPanelNodeID,
                    isAccessibilityEnabled: isAccessibilityEnabled
                ) {
                    appState.performUserInitiatedAppCommand {
                        _ = appState.presentPlaybackCommandPanel()
                    }
                }
                .playerInteractiveRegion()
            }

            TaskEntryButton(
                tasks: appState.tasks,
                iconColor: iconColor,
                openIconColor: openIconColor,
                hoverBackground: hoverBackground,
                pressedBackground: pressedBackground,
                openBackground: openBackground,
                countBackground: countBackground,
                countHoverBackground: countHoverBackground,
                countPressedBackground: countPressedBackground,
                countTextColor: countTextColor,
                isPlayerChrome: isPlayerChrome,
                accessibilityNodeID: taskNodeID,
                isAccessibilityEnabled: isAccessibilityEnabled
            ) {
                appState.performUserInitiatedAppCommand {
                    appState.tasks.openPanel()
                }
            }
            .playerInteractiveRegion()

            SettingsEntryButton(
                layoutState: appState.workbenchLayout,
                iconColor: iconColor,
                openIconColor: openIconColor,
                hoverBackground: hoverBackground,
                pressedBackground: pressedBackground,
                openBackground: openBackground,
                isPlayerChrome: isPlayerChrome,
                accessibilityNodeID: settingsNodeID,
                isAccessibilityEnabled: isAccessibilityEnabled
            ) {
                appState.performUserInitiatedAppCommand {
                    NotificationCenter.default.post(name: .cueSeekerShowSettings, object: nil)
                }
            }
            .playerInteractiveRegion()
        }
    }
}

struct CommandPanelEntryButton: View {
    @ObservedObject var playbackRouteVisibility: PlaybackRouteVisibilityStore
    var iconColor: Color? = nil
    var openIconColor: Color? = nil
    var hoverBackground: Color = WorkbenchRedesignColors.bgHover
    var pressedBackground: Color = WorkbenchRedesignColors.bgPressed
    var openBackground: Color? = nil
    var isPlayerChrome: Bool = false
    var accessibilityNodeID: String? = nil
    var isAccessibilityEnabled: Bool = true
    let onOpen: () -> Void
    private let localizationRevision = AppLocalizationRevisionStore.shared.revision
    @ObservedObject private var localizationObserver = AppLocalizationRevisionStore.shared

    var body: some View {
        let _ = (localizationRevision, localizationObserver.revision)
        WorkbenchIconButton(
            icon: .magnifyingGlass,
            isOpen: playbackRouteVisibility.isCommandPanelPresented,
            isPlayerChrome: isPlayerChrome,
            hoverBackground: hoverBackground,
            pressedBackground: pressedBackground,
            openBackground: openBackground,
            iconColor: iconColor,
            openIconColor: openIconColor,
            accessibilityNodeID: accessibilityNodeID,
            isAccessibilityEnabled: isAccessibilityEnabled,
            action: onOpen
        )
        .workbenchTooltip(
            scenarioID: "topbar.entry.command_panel",
            label: L("settings.shortcuts.action.openCommandPanel"),
            shortcut: .action(.openCommandPanel)
        )
        .accessibilityLabel(L("settings.shortcuts.action.openCommandPanel"))
        .accessibilityIdentifier("topbar-command-panel-button")
    }
}

/// The Settings window's entry. It is the Task entry's component and states:
/// an Icon Button that stays lit for as long as the window it opens is open,
/// including while that window sits in the Dock. Like the Task entry it
/// observes the store that carries its state, handed to it by the caller.
struct SettingsEntryButton: View {
    @ObservedObject var layoutState: WorkbenchLayoutState
    var iconColor: Color? = nil
    var openIconColor: Color? = nil
    var hoverBackground: Color = WorkbenchRedesignColors.bgHover
    var pressedBackground: Color = WorkbenchRedesignColors.bgPressed
    var openBackground: Color? = nil
    var isPlayerChrome: Bool = false
    var accessibilityNodeID: String? = nil
    var isAccessibilityEnabled: Bool = true
    let onOpen: () -> Void
    private let localizationRevision = AppLocalizationRevisionStore.shared.revision
    @ObservedObject private var localizationObserver = AppLocalizationRevisionStore.shared

    var body: some View {
        let _ = (localizationRevision, localizationObserver.revision)
        WorkbenchIconButton(
            icon: .gear,
            isOpen: layoutState.isSettingsWindowOpen,
            isPlayerChrome: isPlayerChrome,
            hoverBackground: hoverBackground,
            pressedBackground: pressedBackground,
            openBackground: openBackground,
            iconColor: iconColor,
            openIconColor: openIconColor,
            accessibilityNodeID: accessibilityNodeID,
            isAccessibilityEnabled: isAccessibilityEnabled,
            action: onOpen
        )
        .workbenchTooltip(
            scenarioID: "topbar.entry.settings",
            label: L("topbar.settings"),
            shortcut: .fixed("⌘,")
        )
        .accessibilityLabel(L("topbar.settings"))
        .accessibilityIdentifier("topbar-settings-button")
    }
}
