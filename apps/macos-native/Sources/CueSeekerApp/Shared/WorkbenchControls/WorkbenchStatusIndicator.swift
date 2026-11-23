import SwiftUI

/// Unified status indicator and metric label used across Workbench pages:
/// Search result count, Library folder count, File last updated status, and Excerpt overview count.
///
/// See `docs/human/requirements/20261007-UI-Workbench Status Label And Table Header Refinements.md`.
struct WorkbenchStatusIndicator: View {
    var text: String
    var icon: AppIcon? = nil
    var textColor: Color = WorkbenchRedesignColors.textSecondary
    var iconColor: Color = WorkbenchRedesignColors.textSecondary
    var iconCustomView: AnyView? = nil
    var isTextFocused: Bool = false
    var accessibilityNodeID: String? = nil
    var onTapText: (() -> Void)? = nil
    @State private var isTextHovered = false

    init(
        _ text: String,
        icon: AppIcon? = nil,
        textColor: Color = WorkbenchRedesignColors.textSecondary,
        iconColor: Color = WorkbenchRedesignColors.textSecondary,
        isTextFocused: Bool = false,
        accessibilityNodeID: String? = nil,
        onTapText: (() -> Void)? = nil
    ) {
        self.text = text
        self.icon = icon
        self.textColor = textColor
        self.iconColor = iconColor
        self.iconCustomView = nil
        self.isTextFocused = isTextFocused
        self.accessibilityNodeID = accessibilityNodeID
        self.onTapText = onTapText
    }

    init(
        _ text: String,
        iconCustomView: AnyView,
        textColor: Color = WorkbenchRedesignColors.textSecondary,
        isTextFocused: Bool = false,
        accessibilityNodeID: String? = nil,
        onTapText: (() -> Void)? = nil
    ) {
        self.text = text
        self.icon = nil
        self.textColor = textColor
        self.iconColor = textColor
        self.iconCustomView = iconCustomView
        self.isTextFocused = isTextFocused
        self.accessibilityNodeID = accessibilityNodeID
        self.onTapText = onTapText
    }

    init(
        text: String,
        icon: AppIcon? = nil,
        textColor: Color = WorkbenchRedesignColors.textSecondary,
        iconColor: Color = WorkbenchRedesignColors.textSecondary,
        iconCustomView: AnyView? = nil,
        isTextFocused: Bool = false,
        accessibilityNodeID: String? = nil,
        onTapText: (() -> Void)? = nil
    ) {
        self.text = text
        self.icon = icon
        self.textColor = textColor
        self.iconColor = iconColor
        self.iconCustomView = iconCustomView
        self.isTextFocused = isTextFocused
        self.accessibilityNodeID = accessibilityNodeID
        self.onTapText = onTapText
    }

    var body: some View {
        let isClickable = onTapText != nil
        HStack(spacing: WorkbenchControlMetrics.redesignSpacing2) {
            if let iconCustomView {
                iconCustomView
            } else if let icon {
                AppIconImage(icon, size: WorkbenchControlMetrics.redesignButtonIconSize)
                    .foregroundStyle(iconColor)
            }

            textLabel(showsUnderline: isClickable && isTextHovered, onTap: onTapText)
                .workbenchControlAccessibility(
                    nodeID: accessibilityNodeID,
                    isEnabled: accessibilityNodeID != nil ? isClickable : nil,
                    legacyIsFocused: isTextFocused,
                    cornerRadius: WorkbenchControlMetrics.redesignFieldRadius,
                    onActivate: {
                        guard let onTapText else { return false }
                        onTapText()
                        return true
                    }
                )
                .contentShape(Rectangle())
                .onPointerHover(showsHand: isClickable) { isHovered in
                    isTextHovered = isClickable && isHovered
                }
                .onChange(of: isClickable) { clickable in
                    if !clickable {
                        isTextHovered = false
                    }
                }
                .onDisappear {
                    isTextHovered = false
                }
        }
        .frame(height: WorkbenchControlMetrics.redesignHeight)
    }

    private func textLabel(showsUnderline: Bool, onTap: (() -> Void)?) -> some View {
        WorkbenchSelectableText(
            text,
            fontSize: WorkbenchControlMetrics.redesignFontSizeBody,
            weight: WorkbenchControlMetrics.redesignFontWeightControl,
            color: textColor,
            lineLimit: 1,
            lineHeight: WorkbenchControlMetrics.redesignLineHeightStatusIndicator,
            truncationMode: .tail,
            preferredPointerShape: onTap != nil ? .grab : .iBeam,
            showsUnderline: showsUnderline,
            onTap: onTap
        )
    }
}
