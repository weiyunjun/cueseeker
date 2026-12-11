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
    private let localizationRevision = AppLocalizationRevisionStore.shared.revision
    @ObservedObject private var localizationObserver = AppLocalizationRevisionStore.shared

    var body: some View {
        let _ = (localizationRevision, localizationObserver.revision)
        Button(action: action) {
            ViewThatFits(in: .horizontal) {
                chipCapsule(isTruncated: false)

                chipCapsule(isTruncated: true)
                    .workbenchTooltip(
                        scenarioID: "truncated.filter.chip_label",
                        label: title
                    )
            }
            .frame(maxWidth: WorkbenchControlMetrics.redesignFilterChipMaxWidth)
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
        .buttonStyle(PressableButtonStyle(isPressed: $isPressed, isHovered: $isHovered))
        .focusable(false)
        .onPointerHover { isHovered = $0 }
        .accessibilityLabel(title)
        .accessibilityValue(accessibilityValue)
    }

    private func chipCapsule(isTruncated: Bool) -> some View {
        HStack(spacing: WorkbenchControlMetrics.redesignSpacing2) {
            // The name gives way to the chip's width; the count never does.
            Text(title)
                .font(.system(size: WorkbenchControlMetrics.redesignFontSizeBody))
                .foregroundStyle(titleColor)
                .lineLimit(1)
                .truncationMode(.tail)
                .fixedSize(horizontal: !isTruncated, vertical: false)

            countView
        }
        .padding(.horizontal, WorkbenchControlMetrics.redesignControlPaddingX)
        .frame(height: WorkbenchControlMetrics.redesignFilterChipHeight)
        .background(shape.fill(backgroundColor))
        .overlay(shape.strokeBorder(borderColor, lineWidth: 1))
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
