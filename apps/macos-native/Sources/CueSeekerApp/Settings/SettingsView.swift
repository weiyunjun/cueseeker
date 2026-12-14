import AppKit
import SwiftUI

enum SettingsCategory: String, CaseIterable, Identifiable, Hashable {
    case general
    case play
    case shortcuts
    case subtitle
    case about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general:
            L("settings.category.general")
        case .play:
            L("settings.category.play")
        case .shortcuts:
            L("settings.category.shortcuts")
        case .subtitle:
            L("settings.category.subtitle")
        case .about:
            L("settings.category.about")
        }
    }

    var icon: AppIcon {
        switch self {
        case .general:
            .gearFine
        case .play:
            .play
        case .shortcuts:
            .keyboard
        case .subtitle:
            .subtitles
        case .about:
            .info
        }
    }

    /// Play is the one category whose glyph reads as a solid mark.
    var iconWeight: AppIconWeight? {
        self == .play ? .fill : nil
    }
}

struct SettingsView: View {
    @EnvironmentObject private var settingsStore: SettingsStore
    // Observed so the category titles are re-read when the language changes.
    @EnvironmentObject private var localization: AppLocalizationStore
    @EnvironmentObject private var workbenchAccessibility: WorkbenchAccessibilityCoordinator
    @Environment(\.interfaceLayers) private var environmentInterfaceLayers
    @State private var isLanguageMenuOpen = false
    @State private var languageTriggerAnchor = MenuAnchorHandle()
    @State private var isDefaultCurrentCueMenuOpen = false
    @State private var defaultCurrentCueTriggerAnchor = MenuAnchorHandle()

    private var selectedCategory: SettingsCategory {
        settingsStore.selectedSettingsCategory
    }

    private var activeInterfaceLayers: InterfaceLayerRegistry {
        environmentInterfaceLayers ?? settingsStore.interfaceLayers
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                settingsTopbar
                    .environment(\.workbenchAccessibilitySection, 0)

                HStack(spacing: 0) {
                    categoryList
                        .environment(\.workbenchAccessibilitySection, 1)
                        .frame(width: WorkbenchControlMetrics.redesignSettingsSidebarWidth)

                    Rectangle()
                        .fill(WorkbenchRedesignColors.borderDivider)
                        .frame(width: WorkbenchControlMetrics.redesignControlBorderWidth)

                    SettingsPage {
                        selectedContent
                    }
                    .environment(\.workbenchAccessibilitySection, 2)
                    // Each category opens scrolled to its top.
                    .id(selectedCategory)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .settingsLanguagePopover(
                        isPresented: $isLanguageMenuOpen,
                        anchor: languageTriggerAnchor,
                        localization: localization
                    )
                    .settingsDefaultCurrentCuePopover(
                        isPresented: $isDefaultCurrentCueMenuOpen,
                        anchor: defaultCurrentCueTriggerAnchor,
                        settingsStore: settingsStore
                    )
                    .onChange(of: selectedCategory) { _ in
                        isLanguageMenuOpen = false
                        isDefaultCurrentCueMenuOpen = false
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            SettingsDialogLayerHost(
                settingsStore: settingsStore,
                confirmation: settingsStore.confirmation
            )
                .zIndex(AppShellLayout.dialogLayerZIndex)

            TooltipOverlayView(surface: .settings)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .zIndex(400)
        }
        .environmentObject(settingsStore.playbackShortcuts)
        .environment(\.workbenchAccessibility, workbenchAccessibility)
        .environment(\.workbenchAccessibilityScope, .settingsPage)
        .modifier(InterfaceLayerCoverageBridge(layers: activeInterfaceLayers))
        .ignoresSafeArea(.container, edges: .top)
        .background(WorkbenchRedesignColors.bgSurface)
    }

    private var settingsTopbar: some View {
        TitlebarBackgroundView(backgroundColor: WorkbenchRedesignColors.NS.bgSurface)
            .overlay(alignment: .leading) {
                HStack(spacing: WorkbenchControlMetrics.redesignSpacing2) {
                    HStack(spacing: WorkbenchControlMetrics.redesignSpacing1) {
                        backButton
                        forwardButton
                    }

                    Text(selectedCategory.title)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .workbenchTruncatedTooltip(
                            scenarioID: "truncated.settings.topbar.title",
                            label: selectedCategory.title
                        )
                        .font(.system(
                            size: WorkbenchControlMetrics.redesignFontSizeSectionTitle,
                            weight: .semibold
                        ))
                        .foregroundStyle(WorkbenchRedesignColors.textPrimary)
                        .allowsHitTesting(false)

                    Spacer(minLength: 0)
                }
                .padding(
                    .leading,
                    WorkbenchControlMetrics.redesignSettingsSidebarWidth
                        + WorkbenchControlMetrics.redesignControlBorderWidth
                        + WorkbenchControlMetrics.redesignSpacing6
                )
                .padding(
                    .trailing,
                    WorkbenchControlMetrics.redesignAppTopbarContentTrailingPadding
                )
            }
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(WorkbenchRedesignColors.borderDivider)
                    .frame(height: WorkbenchControlMetrics.redesignControlBorderWidth)
                    .allowsHitTesting(false)
            }
            .frame(height: WorkbenchControlMetrics.redesignAppTopbarHeight)
    }

    private var backButton: some View {
        WorkbenchIconButton(
            icon: .caretLeft,
            iconSize: WorkbenchControlMetrics.redesignDialogCloseIconSize,
            boxSize: WorkbenchControlMetrics.redesignDialogCloseButtonSize,
            accessibilityNodeID: "settings.topbar.back",
            action: {
                let startedAt = DebugInteractionLatencyProbe.now()
                let previousCategory = settingsStore.selectedSettingsCategory
                if settingsStore.goBackInSettings() {
                    DebugInteractionLatencyProbe.completeImmediateNavigation(
                        domain: "settings",
                        from: "settings_\(previousCategory.rawValue)",
                        to: "settings_\(settingsStore.selectedSettingsCategory.rawValue)",
                        trigger: "settings_topbar_back",
                        startedAt: startedAt
                    )
                }
            }
        )
        .disabled(!settingsStore.canGoBackInSettings)
        .workbenchTooltip(
            scenarioID: "topbar.navigation.back",
            label: settingsStore.canGoBackInSettings
                ? L("topbar.back")
                : L("tooltip.topbar.back.disabled"),
            shortcut: settingsStore.canGoBackInSettings ? .action(.navigateBack) : .none
        )
        .accessibilityLabel(L("topbar.back"))
        .accessibilityIdentifier("settings-topbar-back")
    }

    private var forwardButton: some View {
        WorkbenchIconButton(
            icon: .caretRight,
            iconSize: WorkbenchControlMetrics.redesignDialogCloseIconSize,
            boxSize: WorkbenchControlMetrics.redesignDialogCloseButtonSize,
            accessibilityNodeID: "settings.topbar.forward",
            action: {
                let startedAt = DebugInteractionLatencyProbe.now()
                let previousCategory = settingsStore.selectedSettingsCategory
                if settingsStore.goForwardInSettings() {
                    DebugInteractionLatencyProbe.completeImmediateNavigation(
                        domain: "settings",
                        from: "settings_\(previousCategory.rawValue)",
                        to: "settings_\(settingsStore.selectedSettingsCategory.rawValue)",
                        trigger: "settings_topbar_forward",
                        startedAt: startedAt
                    )
                }
            }
        )
        .disabled(!settingsStore.canGoForwardInSettings)
        .workbenchTooltip(
            scenarioID: "topbar.navigation.forward",
            label: settingsStore.canGoForwardInSettings
                ? L("topbar.forward")
                : L("tooltip.topbar.forward.disabled"),
            shortcut: settingsStore.canGoForwardInSettings ? .action(.navigateForward) : .none
        )
        .accessibilityLabel(L("topbar.forward"))
        .accessibilityIdentifier("settings-topbar-forward")
    }

    private func selectCategory(_ category: SettingsCategory, trigger: String) {
        let startedAt = DebugInteractionLatencyProbe.now()
        let previousCategory = settingsStore.selectedSettingsCategory
        if settingsStore.navigateSettingsCategory(to: category) {
            DebugInteractionLatencyProbe.completeImmediateNavigation(
                domain: "settings",
                from: "settings_\(previousCategory.rawValue)",
                to: "settings_\(category.rawValue)",
                trigger: trigger,
                startedAt: startedAt
            )
        }
    }

    private var categoryList: some View {
        VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing1) {
            ForEach(SettingsCategory.allCases) { category in
                let isSelected = selectedCategory == category

                Button {
                    selectCategory(category, trigger: "settings_sidebar_click")
                } label: {
                    HStack(spacing: WorkbenchControlMetrics.redesignSpacing3) {
                        AppIconImage(
                            category.icon,
                            size: WorkbenchControlMetrics.redesignAppSidebarItemIconSize,
                            weight: category.iconWeight
                        )
                            .foregroundStyle(
                                isSelected
                                    ? WorkbenchRedesignColors.appSidebarItemSelectedContent
                                    : WorkbenchRedesignColors.textSecondary
                            )

                        Text(category.title)
                            .font(.system(
                                size: WorkbenchControlMetrics.redesignFontSizeAppSidebarItem,
                                weight: .regular
                            ))
                            .foregroundStyle(
                                isSelected
                                    ? WorkbenchRedesignColors.appSidebarItemSelectedContent
                                    : WorkbenchRedesignColors.textPrimary
                            )

                        Spacer(minLength: 0)
                    }
                    .padding(
                        .horizontal,
                        WorkbenchControlMetrics.redesignAppSidebarItemHorizontalPadding
                    )
                    .frame(
                        maxWidth: .infinity,
                        minHeight: WorkbenchControlMetrics.redesignAppSidebarItemHeight,
                        maxHeight: WorkbenchControlMetrics.redesignAppSidebarItemHeight,
                        alignment: .leading
                    )
                    .background(
                        RoundedRectangle(
                            cornerRadius: WorkbenchControlMetrics.redesignAppSidebarItemRadius,
                            style: .continuous
                        )
                        .fill(
                            isSelected
                                ? WorkbenchRedesignColors.appSidebarItemSelectedBg
                                : Color.clear
                        )
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(StaticButtonStyle())
                .focusable(false)
                .workbenchAccessibilityNode(
                    id: "settings.sidebar.\(category.rawValue)",
                    isEnabled: true,
                    cornerRadius: WorkbenchControlMetrics.redesignAppSidebarItemRadius,
                    onActivate: {
                        selectCategory(category, trigger: "settings_sidebar_accessibility")
                        return true
                    }
                )
            }
        }
        .padding(.top, WorkbenchControlMetrics.redesignSpacing5)
        .padding(.horizontal, WorkbenchControlMetrics.redesignAppSidebarHorizontalPadding)
        .padding(.bottom, WorkbenchControlMetrics.redesignSpacing5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(WorkbenchRedesignColors.appSidebarBg)
    }

    /// The groups on the selected category's page.
    @ViewBuilder
    private var selectedContent: some View {
        switch selectedCategory {
        case .general:
            SettingsAppearanceCategory()
            SettingsSearchCategory()
            SettingsLanguageCategory(
                isLanguageMenuOpen: $isLanguageMenuOpen,
                languageTriggerAnchor: languageTriggerAnchor
            )
        case .play:
            SettingsPlayCategory(
                isDefaultCurrentCueMenuOpen: $isDefaultCurrentCueMenuOpen,
                defaultCurrentCueTriggerAnchor: defaultCurrentCueTriggerAnchor
            )
        case .shortcuts:
            SettingsShortcutsCategory(recorder: settingsStore.shortcutRecorder)
        case .subtitle:
            SettingsSubtitleCategory()
        case .about:
            SettingsAboutCategory()
        }
    }
}

private struct SettingsDialogLayerHost: View {
    @ObservedObject var settingsStore: SettingsStore
    @ObservedObject var confirmation: ConfirmationCenter

    var body: some View {
        WorkbenchDialogLayer(
            baseDialogIDs: settingsStore.softwareUpdateDialogSession.map {
                ["settings_software_update:\($0.id)"]
            } ?? [],
            stackedDialogIDs: confirmation.session.map { ["settings_confirmation:\($0.id)"] } ?? []
        ) {
            if let updateSession = settingsStore.softwareUpdateDialogSession {
                SettingsSoftwareUpdateDialog(
                    session: updateSession,
                    settingsStore: settingsStore
                )
                .environment(\.workbenchDialogID, .softwareUpdate)
                .environment(\.workbenchAccessibilityScope, .dialog(.softwareUpdate))
                .workbenchDialog(level: 1)
            }
            if let session = confirmation.session {
                WorkbenchConfirmationDialog(
                    session: session,
                    onClose: { confirmation.session = nil }
                )
                .environment(\.workbenchDialogID, .settingsConfirmation)
                .environment(\.workbenchAccessibilityScope, .dialog(.settingsConfirmation))
                .workbenchDialog(level: 2)
            }
        }
        .background(
            SettingsWindowCloseButtonSyncView(
                isCloseEnabled: !settingsStore.isSettingsWindowCloseBlocked
            )
            .frame(width: 0, height: 0)
        )
    }
}

private struct SettingsWindowCloseButtonSyncView: NSViewRepresentable {
    let isCloseEnabled: Bool

    func makeNSView(context _: Context) -> SyncView {
        let view = SyncView()
        view.wantsLayer = true
        view.isCloseEnabled = isCloseEnabled
        return view
    }

    func updateNSView(_ nsView: SyncView, context _: Context) {
        nsView.isCloseEnabled = isCloseEnabled
        nsView.applyToWindow()
    }

    final class SyncView: NSView {
        var isCloseEnabled = true

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            applyToWindow()
        }

        func applyToWindow() {
            if !isCloseEnabled {
                window?.makeFirstResponder(nil)
            }
            window?.standardWindowButton(.closeButton)?.isEnabled = isCloseEnabled
        }
    }
}
