import AppKit
import SwiftUI

/// Settings / About page: project overview, version, update check, contact links, and licenses.
struct SettingsAboutCategory: View {
    private static let homepageURL = URL(string: "https://github.com/weiyunjun/cueseeker")!
    private static let issuesURL = URL(string: "https://github.com/weiyunjun/cueseeker/issues")!
    private static let emailURL = URL(string: "mailto:shanmoweiyunjun@gmail.com")!
    private static let bilibiliURL = URL(string: "https://space.bilibili.com/3546707295996650")!
    private static let xURL = URL(string: "https://x.com/weiyunjun")!
    private static let licenseURL = URL(string: "https://github.com/weiyunjun/cueseeker/blob/main/LICENSE")!
    private static let thirdPartyLicensesURL = URL(string: "https://github.com/weiyunjun/cueseeker/blob/main/THIRD_PARTY_LICENSES.md")!

    @EnvironmentObject private var localization: AppLocalizationStore
    @EnvironmentObject private var settingsStore: SettingsStore

    var body: some View {
        // Read localization language to force body evaluation when switching languages.
        let _ = localization.language
        VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing6) {
            projectInfoSection

            SettingsGroup {
                SettingsRow(L("settings.about.version.title")) {
                    WorkbenchSelectableText(
                        settingsStore.appShortVersion,
                        fontSize: WorkbenchControlMetrics.redesignFontSizeBody,
                        monospacedDigits: true,
                        color: WorkbenchRedesignColors.textSecondary,
                        lineLimit: 1,
                        alignment: .trailing
                    )
                    .fixedSize(horizontal: true, vertical: true)
                }

                SettingsRowDivider()

                SettingsRow(L("settings.about.update.title")) {
                    HStack(spacing: WorkbenchControlMetrics.redesignSpacing3) {
                        updateStatusIndicator
                        updateActionButton
                    }
                }

                SettingsRowDivider()

                SettingsRow(L("settings.about.homepage.title")) {
                    WorkbenchButton(
                        title: "GitHub",
                        icon: .githubLogo,
                        accessibilityNodeID: "settings.about.homepage",
                        action: { NSWorkspace.shared.open(Self.homepageURL) }
                    )
                }

                SettingsRowDivider()

                SettingsRow(L("settings.about.issues.title")) {
                    WorkbenchButton(
                        title: "GitHub Issues",
                        accessibilityNodeID: "settings.about.issues",
                        action: { NSWorkspace.shared.open(Self.issuesURL) }
                    )
                }

                SettingsRowDivider()

                SettingsRow(L("settings.about.contact.title")) {
                    HStack(spacing: WorkbenchControlMetrics.redesignSpacing1) {
                        contactIconButton(
                            icon: .envelopeSimple,
                            label: L("settings.about.contact.email"),
                            id: "settings.about.contact.email",
                            url: Self.emailURL
                        )
                        contactIconButton(
                            icon: .bilibiliLogo,
                            label: L("settings.about.contact.bilibili"),
                            id: "settings.about.contact.bilibili",
                            url: Self.bilibiliURL
                        )
                        contactIconButton(
                            icon: .xLogo,
                            label: "X",
                            id: "settings.about.contact.x",
                            url: Self.xURL
                        )
                    }
                }

                SettingsRowDivider()

                SettingsRow(L("settings.about.license.title")) {
                    HStack(spacing: WorkbenchControlMetrics.redesignSpacing4) {
                        SettingsAboutExternalLink(
                            title: "MIT License",
                            accessibilityNodeID: "settings.about.licenseLink",
                            url: Self.licenseURL
                        )
                        SettingsAboutExternalLink(
                            title: L("settings.about.third_party_licenses.link"),
                            accessibilityNodeID: "settings.about.thirdPartyLicensesLink",
                            url: Self.thirdPartyLicensesURL
                        )
                    }
                }
            }
        }
    }

    private func contactIconButton(
        icon: AppIcon,
        label: String,
        id: String,
        url: URL
    ) -> some View {
        WorkbenchIconButton(
            icon: icon,
            accessibilityNodeID: id,
            action: { NSWorkspace.shared.open(url) }
        )
        .workbenchTooltip(scenarioID: id, label: label, shortcut: .none)
        .accessibilityLabel(label)
    }

    private var projectInfoSection: some View {
        VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing4) {
            VStack(alignment: .center, spacing: WorkbenchControlMetrics.redesignSpacing3) {
                Image(nsImage: settingsStore.aboutAppIconImage)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(
                        width: WorkbenchControlMetrics.redesignAboutAppIconSize,
                        height: WorkbenchControlMetrics.redesignAboutAppIconSize
                    )
                    .accessibilityHidden(true)

                WorkbenchSelectableText(
                    L("app.name"),
                    fontSize: WorkbenchControlMetrics.redesignFontSizePageTitle,
                    weight: WorkbenchControlMetrics.redesignFontWeightPageTitle,
                    color: WorkbenchRedesignColors.textPrimary,
                    lineLimit: 1,
                    alignment: .center
                )
                .fixedSize(horizontal: true, vertical: true)
            }
            .frame(maxWidth: .infinity)

            WorkbenchSelectableText(
                L("settings.about.description"),
                fontSize: WorkbenchControlMetrics.redesignFontSizeBody,
                weight: .regular,
                color: WorkbenchRedesignColors.textSecondary,
                lineLimit: nil,
                lineHeight: WorkbenchControlMetrics.redesignLineHeightCoverSummaryDescription,
                alignment: .leading
            )
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, WorkbenchControlMetrics.redesignSpacing4)
        }
    }

    @ViewBuilder
    private var updateStatusIndicator: some View {
        switch settingsStore.releaseUpdateState {
        case .idle, .checking:
            EmptyView()
        case .upToDate:
            WorkbenchStatusIndicator(
                L("settings.about.update.up_to_date"),
                icon: .checkCircle,
                textColor: WorkbenchRedesignColors.textSecondary,
                iconColor: WorkbenchRedesignColors.textSecondary
            )
        case .available(let version, _):
            WorkbenchStatusIndicator(
                L("settings.about.update.available", version),
                icon: nil,
                textColor: WorkbenchRedesignColors.textActive
            )
        case .failed:
            WorkbenchStatusIndicator(
                L("settings.about.update.failed"),
                icon: .warning,
                textColor: WorkbenchRedesignColors.dangerText,
                iconColor: WorkbenchRedesignColors.dangerText
            )
        }
    }

    private var updateActionButton: some View {
        let title: String
        let icon: AppIcon?
        let showsSpinner: Bool
        let isPrimary: Bool
        let isDisabled: Bool
        let action: () -> Void

        switch settingsStore.releaseUpdateState {
        case .idle, .upToDate, .failed:
            title = L("settings.about.update.check")
            icon = .arrowClockwise
            showsSpinner = false
            isPrimary = false
            isDisabled = false
            action = { settingsStore.checkForUpdates() }
        case .checking:
            title = L("settings.about.update.checking")
            icon = nil
            showsSpinner = true
            isPrimary = false
            isDisabled = true
            action = {}
        case .available(let version, let releaseURL):
            title = L("settings.about.update.download", version)
            icon = .linkSimple
            showsSpinner = false
            isPrimary = true
            isDisabled = false
            action = { NSWorkspace.shared.open(releaseURL) }
        }

        return WorkbenchButton(
            title: title,
            icon: icon,
            showsSpinner: showsSpinner,
            variant: isPrimary ? .primary : .neutral,
            accessibilityNodeID: AccessibilityNodeID.settingsAboutUpdateAction,
            action: action
        )
        .disabled(isDisabled)
    }
}

private struct SettingsAboutExternalLink: View {
    let title: String
    let accessibilityNodeID: String
    let url: URL

    @State private var isHovered = false
    @State private var hoverSession: PointerHoverSession?

    private func openURL() {
        NSWorkspace.shared.open(url)
    }

    var body: some View {
        let hotspotContainsWindowPoint: ((CGPoint) -> Bool)? = hoverSession.map { session in
            { windowPoint in
                session.currentVisibleWindowRect(useCache: false)?.contains(windowPoint) ?? false
            }
        }
        HStack(spacing: 0) {
            WorkbenchSelectableText(
                title,
                fontSize: WorkbenchControlMetrics.redesignFontSizeControl,
                weight: WorkbenchControlMetrics.redesignFontWeightControl,
                color: WorkbenchRedesignColors.textSecondary,
                lineLimit: 1,
                preferredPointerShape: .grab,
                showsUnderline: isHovered,
                onTap: openURL,
                tapContainsWindowPoint: hotspotContainsWindowPoint
            )
            .fixedSize(horizontal: true, vertical: true)

            HStack(spacing: 0) {
                Color.clear
                    .frame(
                        width: WorkbenchControlMetrics.redesignSpacing2,
                        height: WorkbenchControlMetrics.redesignButtonIconSize
                    )

                AppIconImage(
                    .arrowSquareOut,
                    size: WorkbenchControlMetrics.redesignButtonIconSize
                )
                .foregroundStyle(WorkbenchRedesignColors.textSecondary)
                .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
            .overlay(
                SettingsLinkIconTapArea(
                    hotspotContainsWindowPoint: hotspotContainsWindowPoint,
                    onTap: openURL
                )
            )
            .cueSeekerInteractiveControl()
        }
        .contentShape(Rectangle())
        .onPointerHoverSession(showsHand: true) { session, hovered in
            hoverSession = session
            isHovered = hovered
        }
        .onDisappear { isHovered = false }
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isLink)
        .workbenchAccessibilityNode(
            id: accessibilityNodeID,
            cornerRadius: WorkbenchControlMetrics.redesignFieldRadius,
            onActivate: {
                openURL()
                return true
            }
        )
    }
}

/// Non-drag click surface for the non-text icon segment of an external link hotspot.
private struct SettingsLinkIconTapArea: NSViewRepresentable {
    let hotspotContainsWindowPoint: ((CGPoint) -> Bool)?
    let onTap: () -> Void

    func makeNSView(context: Context) -> SettingsLinkIconTapNSView {
        let view = SettingsLinkIconTapNSView()
        view.hotspotContainsWindowPoint = hotspotContainsWindowPoint
        view.onTap = onTap
        return view
    }

    func updateNSView(_ nsView: SettingsLinkIconTapNSView, context: Context) {
        nsView.hotspotContainsWindowPoint = hotspotContainsWindowPoint
        nsView.onTap = onTap
    }
}

@MainActor
private final class SettingsLinkIconTapNSView: NSView {
    var hotspotContainsWindowPoint: ((CGPoint) -> Bool)?
    var onTap: (() -> Void)?
    private var isTrackingPress = false

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { isTrackingPress = true }

    override func mouseDragged(with event: NSEvent) {
        if !isTrackingPress { super.mouseDragged(with: event) }
    }

    override func mouseUp(with event: NSEvent) {
        guard isTrackingPress else { super.mouseUp(with: event); return }
        isTrackingPress = false
        let windowPoint = event.locationInWindow
        if hotspotContainsWindowPoint?(windowPoint) ?? bounds.contains(convert(windowPoint, from: nil)) {
            onTap?()
        }
    }
}
