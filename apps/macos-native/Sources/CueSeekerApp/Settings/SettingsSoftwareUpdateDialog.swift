import CueSeekerCore
import SwiftUI

/// In-app Software Update modal dialog hosted in the Settings window.
struct SettingsSoftwareUpdateDialog: View {
    let session: SettingsStore.SoftwareUpdateDialogSession
    @ObservedObject var settingsStore: SettingsStore
    @EnvironmentObject private var localization: AppLocalizationStore

    private var isInstalling: Bool { session.phase == .installing }

    private var primaryButtonState: (title: String, showsSpinner: Bool, isDisabled: Bool) {
        switch session.phase {
        case .readOnlyLocation: (L("settings.about.update.action.download"), false, true)
        case .readyToDownload: (L("settings.about.update.action.download"), false, false)
        case .downloading: (L("settings.about.update.action.downloading"), true, true)
        case .downloadFailed, .installFailed: (L("settings.about.update.action.retry"), false, false)
        case .downloaded: (L("settings.about.update.action.update"), false, false)
        case .installing: (L("settings.about.update.action.updating"), true, true)
        }
    }

    var body: some View {
        let _ = localization.language
        let primary = primaryButtonState
        let cardShape = RoundedRectangle(cornerRadius: WorkbenchControlMetrics.redesignSettingsGroupRadius, style: .continuous)
        let notesText = session.manifest.notes.localizedText(for: AppLocalization.activeLocalizationIdentifier)

        WorkbenchDialogContainer(
            title: L("settings.about.update.title"),
            width: WorkbenchControlMetrics.redesignDialogWidthLarge,
            spacing: WorkbenchControlMetrics.redesignSpacing4,
            layoutMode: .fixedHeight(WorkbenchControlMetrics.redesignFilterDialogHeight, wrapsInDefaultScrollView: false),
            isCloseEnabled: !isInstalling,
            closesOnEscape: !isInstalling,
            reservesScrollFocusRingClearance: false,
            onClose: { settingsStore.closeSoftwareUpdateDialogIfAllowed() }
        ) {
            VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing4) {
                HStack(alignment: .center, spacing: WorkbenchControlMetrics.redesignSpacing3) {
                    Image(nsImage: settingsStore.aboutAppIconImage)
                        .resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                        .frame(width: WorkbenchControlMetrics.redesignDetailFileIconContainerSize, height: WorkbenchControlMetrics.redesignDetailFileIconContainerSize)
                        .accessibilityHidden(true)

                    WorkbenchSelectableText(
                        "\(L("app.name")) \(session.manifest.version.displayString)",
                        fontSize: WorkbenchControlMetrics.redesignFontSizeSectionTitle,
                        weight: .semibold, monospacedDigits: true,
                        color: WorkbenchRedesignColors.textPrimary, lineLimit: 1, alignment: .leading
                    )
                    .fixedSize(horizontal: true, vertical: true)

                    Spacer(minLength: WorkbenchControlMetrics.redesignSpacing3)

                    WorkbenchSelectableText(
                        GitHubReleaseUpdateChecker.formatDecimalMegabytes(session.manifest.byteSize),
                        fontSize: WorkbenchControlMetrics.redesignFontSizeBody, monospacedDigits: true,
                        color: WorkbenchRedesignColors.textMuted, lineLimit: 1, alignment: .trailing
                    )
                    .fixedSize(horizontal: true, vertical: true)
                }

                VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing2) {
                    WorkbenchSelectableText(
                        L("settings.about.update.release_notes"),
                        fontSize: WorkbenchControlMetrics.redesignFontSizeBody, weight: .semibold,
                        color: WorkbenchRedesignColors.textPrimary, lineLimit: 1, alignment: .leading
                    )
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, WorkbenchControlMetrics.redesignSpacing4)

                    WorkbenchScrollView(.vertical) {
                        WorkbenchSelectableText(
                            notesText,
                            fontSize: WorkbenchControlMetrics.redesignFontSizeBody, weight: .regular,
                            color: WorkbenchRedesignColors.textPrimary, lineLimit: nil, lineHeight: 22, alignment: .leading
                        )
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .padding(.vertical, 14)
                        .padding(.leading, WorkbenchControlMetrics.redesignSpacing4)
                        .padding(.trailing, WorkbenchControlMetrics.redesignSpacing5)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(cardShape.fill(WorkbenchRedesignColors.tableBg))
                    .clipShape(cardShape)
                    .overlay(cardShape.strokeBorder(WorkbenchRedesignColors.borderControl, lineWidth: WorkbenchControlMetrics.redesignControlBorderWidth))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .padding(.horizontal, WorkbenchControlMetrics.redesignDialogInset)
        } footer: {
            VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing4) {
                footerStatusSection
                HStack(spacing: WorkbenchControlMetrics.redesignSpacing4) {
                    Spacer(minLength: 0)
                    WorkbenchButton(
                        title: L("common.cancel"), variant: .neutral,
                        accessibilityNodeID: AccessibilityNodeID.softwareUpdateCancel, section: 1, group: 0,
                        action: { settingsStore.closeSoftwareUpdateDialogIfAllowed() }
                    )
                    .disabled(isInstalling)

                    WorkbenchButton(
                        title: primary.title, showsSpinner: primary.showsSpinner, variant: .primary,
                        accessibilityNodeID: AccessibilityNodeID.softwareUpdatePrimary, section: 1, group: 0,
                        action: { settingsStore.performSoftwareUpdatePrimaryAction() }
                    )
                    .disabled(primary.isDisabled)
                }
            }
        }
    }

    @ViewBuilder
    private var footerStatusSection: some View {
        switch session.phase {
        case .readyToDownload: EmptyView()
        case .readOnlyLocation: warningRow(L("settings.about.update.error.read_only_location"))
        case .downloading(let received, let total): progressSection(receivedBytes: received, totalBytes: total, errorMessage: nil)
        case .downloadFailed(let received, let total):
            progressSection(receivedBytes: received, totalBytes: total, errorMessage: L("settings.about.update.error.download_failed"))
        case .downloaded, .installing:
            progressSection(receivedBytes: session.manifest.byteSize, totalBytes: session.manifest.byteSize, errorMessage: nil)
        case .installFailed: warningRow(L("settings.about.update.error.install_failed"))
        }
    }

    private func progressSection(receivedBytes: Int64, totalBytes: Int64, errorMessage: String?) -> some View {
        let total = max(Int64(1), totalBytes)
        let received = min(max(Int64(0), receivedBytes), total)
        let fraction = Double(received) / Double(total)
        let percent = min(100, max(0, Int((fraction * 100).rounded())))
        let sizeText = "\(GitHubReleaseUpdateChecker.formatDecimalMegabytes(received)) / \(GitHubReleaseUpdateChecker.formatDecimalMegabytes(total))"
        return VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing2) {
            HStack(alignment: .firstTextBaseline, spacing: WorkbenchControlMetrics.redesignSpacing3) {
                WorkbenchSelectableText(
                    sizeText, fontSize: WorkbenchControlMetrics.redesignFontSizeCaption, weight: .medium,
                    monospacedDigits: true, color: WorkbenchRedesignColors.textSecondary, lineLimit: 1, alignment: .leading
                )
                .fixedSize(horizontal: true, vertical: true)
                Spacer(minLength: 0)
                WorkbenchSelectableText(
                    "\(percent)%", fontSize: WorkbenchControlMetrics.redesignFontSizeCaption, weight: .medium,
                    monospacedDigits: true, color: WorkbenchRedesignColors.textMuted, lineLimit: 1, alignment: .trailing
                )
                .fixedSize(horizontal: true, vertical: true)
            }
            WorkbenchProgressBar(fraction: fraction)
            if let errorMessage { warningRow(errorMessage) }
        }
    }

    private func warningRow(_ message: String) -> some View {
        HStack(alignment: .top, spacing: WorkbenchControlMetrics.redesignSpacing2) {
            AppIconImage(.warning, size: WorkbenchControlMetrics.redesignToastIconSize)
                .foregroundStyle(WorkbenchRedesignColors.dangerText)
                .accessibilityHidden(true)
            WorkbenchSelectableText(
                message, fontSize: WorkbenchControlMetrics.redesignFontSizeCaption, weight: .regular,
                color: WorkbenchRedesignColors.dangerText, lineLimit: nil, alignment: .leading
            )
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}
