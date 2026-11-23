import SwiftUI

/// Standard selectable facet filter chip (`C-02.5 Filter Chip`) with a live count
/// or a still capsule placeholder before counts finish loading.
struct WorkbenchFilterChip: View {
    let title: String
    let count: Int?
    let isSelected: Bool
    var accessibilityNodeID: String? = nil
    let action: () -> Void

    @State private var isHovered = false
    @State private var isPressed = false
    @State private var isTitleTruncated = false
    private let localizationRevision = AppLocalizationRevisionStore.shared.revision
    @ObservedObject private var localizationObserver = AppLocalizationRevisionStore.shared

    var body: some View {
        let _ = (localizationRevision, localizationObserver.revision)
        Button(action: action) {
            label
        }
        .buttonStyle(PressableButtonStyle(isPressed: $isPressed, isHovered: $isHovered))
        .focusable(false)
        .onPointerHover { isHovered = $0 }
        .workbenchTooltip(
            scenarioID: "truncated.filter.chip_label",
            isActive: isTitleTruncated,
            label: title,
            wrapsText: true
        )
        .accessibilityLabel(title)
        .accessibilityValue(accessibilityValue)
    }

    private var label: some View {
        HStack(spacing: WorkbenchControlMetrics.redesignSpacing2) {
            // The name gives way to the chip's width; the count never does.
            Text(title)
                .font(.system(size: WorkbenchControlMetrics.redesignFontSizeBody))
                .foregroundStyle(titleColor)
                .lineLimit(1)
                .truncationMode(.tail)
                .onTextTruncationChange(
                    text: title,
                    font: .systemFont(ofSize: WorkbenchControlMetrics.redesignFontSizeBody, weight: .regular)
                ) { truncated in
                    if isTitleTruncated != truncated {
                        isTitleTruncated = truncated
                    }
                }

            countView
        }
        .padding(.horizontal, WorkbenchControlMetrics.redesignControlPaddingX)
        .frame(maxWidth: WorkbenchControlMetrics.redesignFilterChipMaxWidth)
        .frame(height: WorkbenchControlMetrics.redesignFilterChipHeight)
        .background(shape.fill(backgroundColor))
        .overlay(shape.strokeBorder(borderColor, lineWidth: 1))
        .workbenchControlAccessibility(
            nodeID: accessibilityNodeID,
            cornerRadius: WorkbenchControlMetrics.redesignCornerRadius,
            onActivate: {
                action()
                return true
            }
        )
        .contentShape(shape)
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(
            cornerRadius: WorkbenchControlMetrics.redesignCornerRadius,
            style: .continuous
        )
    }

    @ViewBuilder
    private var countView: some View {
        if let count {
            Text(String(count))
                .font(.system(size: WorkbenchControlMetrics.redesignFontSizeCaption))
                .foregroundStyle(countColor)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        } else {
            Capsule()
                .fill(WorkbenchRedesignColors.borderControl)
                .frame(
                    width: WorkbenchControlMetrics.redesignFilterChipCountPlaceholderWidth,
                    height: WorkbenchControlMetrics.redesignFilterChipCountPlaceholderHeight
                )
        }
    }

    private var accessibilityValue: String {
        guard let count else {
            return L("facet.calculating")
        }
        let state = isSelected ? L("facet.selected") : L("facet.not_selected")
        return "\(count), \(state)"
    }

    private var titleColor: Color {
        isSelected
            ? WorkbenchRedesignColors.filterChipSelectedContent
            : WorkbenchRedesignColors.textPrimary
    }

    private var countColor: Color {
        isSelected
            ? WorkbenchRedesignColors.filterChipSelectedContent
            : WorkbenchRedesignColors.textSecondary
    }

    private var backgroundColor: Color {
        if isSelected {
            if isPressed {
                return WorkbenchRedesignColors.filterChipSelectedBgPressed
            }
            if isHovered {
                return WorkbenchRedesignColors.filterChipSelectedBgHover
            }
            return WorkbenchRedesignColors.filterChipSelectedBg
        }
        if isPressed {
            return WorkbenchRedesignColors.bgPressed
        }
        return isHovered ? WorkbenchRedesignColors.bgHover : WorkbenchRedesignColors.bgControl
    }

    private var borderColor: Color {
        if isSelected {
            return WorkbenchRedesignColors.filterChipSelectedContent
        }
        return (isPressed || isHovered)
            ? WorkbenchRedesignColors.borderControlHover
            : WorkbenchRedesignColors.borderControl
    }
}
