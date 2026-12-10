import SwiftUI

/// The title row every dialog opens with. The close button is not part of it:
/// it hangs off the dialog's own top-right corner instead, so its box can no
/// longer stretch this row and push the title down.
struct WorkbenchDialogHeader: View {
    let title: String

    var body: some View {
        WorkbenchSelectableText(
            title,
            fullCopyText: title,
            fontSize: WorkbenchControlMetrics.redesignDialogTitleFontSize,
            weight: WorkbenchControlMetrics.redesignFontWeightDialogTitle,
            color: WorkbenchRedesignColors.textPrimary,
            lineLimit: 1,
            truncationMode: .tail,
            alignment: .leading,
            truncationTooltipScenarioID: "truncated.dialog.title"
        )
        .padding(
            .trailing,
            WorkbenchControlMetrics.redesignDialogCloseGlyphInk + WorkbenchControlMetrics.redesignSpacing3
        )
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension View {
    /// Hangs a dialog's close button off the container's top-right corner.
    /// The offsets are measured from the glyph's ink rather than the button's
    /// box, so the X lands on the same inset as the title, the body text and
    /// the buttons below it.
    /// A dialog with no Cancel button lets Escape press this one instead.
    func workbenchDialogCloseButton(
        isEnabled: Bool = true,
        closesOnEscape: Bool = false,
        onClose: @escaping () -> Void
    ) -> some View {
        overlay(alignment: .topTrailing) {
            WorkbenchDialogCloseButtonOverlay(
                isCloseEnabled: isEnabled,
                closesOnEscape: closesOnEscape,
                onClose: onClose
            )
        }
    }
}

private struct WorkbenchDialogCloseButtonOverlay: View {
    let isCloseEnabled: Bool
    let closesOnEscape: Bool
    let onClose: () -> Void

    private let localizationRevision = AppLocalizationRevisionStore.shared.revision
    @ObservedObject private var localizationObserver = AppLocalizationRevisionStore.shared

    var body: some View {
        let _ = (localizationRevision, localizationObserver.revision)
        WorkbenchIconButton(
            icon: .x,
            iconSize: WorkbenchControlMetrics.redesignDialogCloseIconSize,
            boxSize: WorkbenchControlMetrics.redesignDialogCloseButtonSize,
            cornerRadius: WorkbenchControlMetrics.redesignDialogCloseButtonRadius,
            section: 0,
            group: 1,
            accessibilityNodeID: AccessibilityNodeID.dialogClose,
            action: onClose
        )
        .disabled(!isCloseEnabled)
        .workbenchTooltip(
            scenarioID: "dialog.header.close",
            label: L("common.close"),
            shortcut: .fixed("Esc")
        )
        .keyboardShortcut(closesOnEscape ? .cancelAction : nil)
        .accessibilityLabel(L("common.close"))
        .padding(.top, WorkbenchControlMetrics.redesignDialogCloseAnchorInset)
        .padding(.trailing, WorkbenchControlMetrics.redesignDialogCloseAnchorInset)
    }
}

/// Shared detail dialog shell (`L-06.8 File Detail Dialog Layout`, `L-06.11 Task Detail Dialog Layout`).
struct WorkbenchDetailDialogContainer<Content: View>: View {
    let dialogTitle: String
    let icon: AppIcon
    let headerTitle: String
    let headerLazyItemID: AnyHashable?
    let lazyTextItems: [WorkbenchLazyTextItem]?
    let onClose: () -> Void
    let content: Content

    @State private var languageRevision = 0

    init(
        dialogTitle: String,
        icon: AppIcon,
        headerTitle: String,
        headerLazyItemID: AnyHashable? = nil,
        lazyTextItems: [WorkbenchLazyTextItem]? = nil,
        onClose: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) {
        self.dialogTitle = dialogTitle
        self.icon = icon
        self.headerTitle = headerTitle
        self.headerLazyItemID = headerLazyItemID
        self.lazyTextItems = lazyTextItems
        self.onClose = onClose
        self.content = content()
    }

    var body: some View {
        let _ = languageRevision
        WorkbenchDialogContainer(
            title: dialogTitle,
            width: WorkbenchControlMetrics.redesignDialogWidthXLarge,
            spacing: WorkbenchControlMetrics.redesignSpacing4,
            layoutMode: lazyTextItems != nil
                ? .fixedHeight(WorkbenchControlMetrics.redesignDialogMaxHeight)
                : .scrollFitContent(),
            closesOnEscape: true,
            lazyTextItems: lazyTextItems,
            onClose: onClose
        ) {
            VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing4) {
                WorkbenchDetailHeaderRow(icon: icon, title: headerTitle)
                    .workbenchLazyItemID(headerLazyItemID)
                content
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .cueSeekerAppLanguageChanged)) { _ in
            languageRevision &+= 1
        }
    }
}

/// Shared 40×40 icon + title header row for detail dialogs (`--spacing-4` gap).
struct WorkbenchDetailHeaderRow: View {
    let icon: AppIcon
    let title: String

    var body: some View {
        HStack(alignment: .center, spacing: WorkbenchControlMetrics.redesignSpacing4) {
            WorkbenchCardIcon(
                icon: icon,
                size: WorkbenchControlMetrics.redesignDetailFileIconContainerSize
            )

            WorkbenchSelectableText(
                title,
                fullCopyText: title,
                fontSize: WorkbenchControlMetrics.redesignFontSizeBody,
                weight: WorkbenchControlMetrics.redesignFontWeightControl,
                color: WorkbenchRedesignColors.textPrimary,
                lineLimit: 2,
                lineHeight: WorkbenchControlMetrics.redesignDetailFileTitleLineHeight,
                truncationMode: .tail,
                alignment: .leading,
                truncationTooltipScenarioID: "truncated.detail_dialog.header_title"
            )
            .fixedSize(horizontal: false, vertical: true)
            .frame(
                maxWidth: .infinity,
                maxHeight: 2 * WorkbenchControlMetrics.redesignDetailFileTitleLineHeight,
                alignment: .leading
            )
        }
    }
}

/// Shared key-value / custom-trailing row for detail dialogs.
struct WorkbenchDetailRow<Trailing: View>: View {
    let label: String
    let isIndex: Bool
    let singleLineLabel: Bool
    let alignment: VerticalAlignment
    let trailing: Trailing

    init(
        label: String,
        isIndex: Bool = false,
        singleLineLabel: Bool = false,
        alignment: VerticalAlignment = .top,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.label = label
        self.isIndex = isIndex
        self.singleLineLabel = singleLineLabel
        self.alignment = alignment
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: alignment, spacing: WorkbenchControlMetrics.redesignSpacing4) {
            WorkbenchSelectableText(
                label,
                fontSize: WorkbenchControlMetrics.redesignFontSizeBody,
                color: WorkbenchRedesignColors.textSecondary,
                lineLimit: singleLineLabel ? 1 : nil,
                alignment: .leading,
                lazyLineIndex: 0
            )
            .fixedSize(horizontal: singleLineLabel, vertical: true)
            .frame(
                minWidth: isIndex
                    ? WorkbenchControlMetrics.redesignDetailIndexLabelMinWidth
                    : WorkbenchControlMetrics.redesignDetailLabelMinWidth,
                alignment: .leading
            )
            .layoutPriority(singleLineLabel ? 1 : 0)

            Spacer(minLength: WorkbenchControlMetrics.redesignSpacing4)

            trailing
        }
        .padding(WorkbenchControlMetrics.redesignSpacing4)
    }
}

struct WorkbenchDetailValueText: View {
    let value: String
    let valueColor: Color

    var body: some View {
        WorkbenchSelectableText(
            value,
            fontSize: WorkbenchControlMetrics.redesignFontSizeBody,
            monospacedDigits: true,
            color: valueColor,
            lineLimit: nil,
            alignment: .leading,
            lazyLineIndex: 1
        )
        .fixedSize(horizontal: false, vertical: true)
    }
}

extension WorkbenchDetailRow where Trailing == WorkbenchDetailValueText {
    init(
        label: String,
        value: String,
        isIndex: Bool = false,
        singleLineLabel: Bool = false,
        valueColor: Color = WorkbenchRedesignColors.textPrimary
    ) {
        self.init(label: label, isIndex: isIndex, singleLineLabel: singleLineLabel, alignment: .top) {
            WorkbenchDetailValueText(value: value, valueColor: valueColor)
        }
    }
}

typealias FileDetailRow = WorkbenchDetailRow<WorkbenchDetailValueText>

/// Shared `#1, #2...` indexed list rows for detail dialogs, showing `#1  None` when empty.
struct WorkbenchDetailIndexedRows: View {
    let values: [String]
    @State private var languageRevision = 0

    var body: some View {
        let _ = languageRevision
        Group {
            if values.isEmpty {
                WorkbenchDetailRow(label: "#1", value: L("file_detail.none"), isIndex: true)
            } else {
                ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                    if index > 0 {
                        SettingsRowDivider()
                    }
                    WorkbenchDetailRow(
                        label: "#\(index + 1)",
                        value: value,
                        isIndex: true
                    )
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .cueSeekerAppLanguageChanged)) { _ in
            languageRevision &+= 1
        }
    }
}

/// Shared capsule progress bar (`C-09.3 Progress Indicator / Bar`).
struct WorkbenchProgressBar: View {
    let fraction: Double

    private var clampedFraction: Double {
        max(0, min(1, fraction))
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(WorkbenchRedesignColors.libraryProgressTrack)

                Capsule()
                    .fill(WorkbenchRedesignColors.libraryProgressFill)
                    .frame(width: max(0, min(proxy.size.width, proxy.size.width * clampedFraction)))
            }
            .frame(height: WorkbenchControlMetrics.redesignTaskProgressBarHeight)
            .frame(maxHeight: .infinity, alignment: .center)
        }
        .frame(height: WorkbenchControlMetrics.redesignTaskProgressBarHeight)
    }
}
