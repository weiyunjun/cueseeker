import SwiftUI
import AppKit

struct WorkbenchInlineClearButton: View {
    var isEnabled: Bool = true
    var subOrder: Int = 0
    var accessibilityNodeID: String? = nil
    var onAccessibilityActivate: (() -> Void)? = nil
    var action: () -> Void

    @State private var isHovered = false
    @State private var isPressed = false

    var body: some View {
        Button(action: action) {
            AppIconImage(.x, size: WorkbenchControlMetrics.inlineClearSymbolFontSizeMacOS) // --size-inline-clear-symbol-font-size-macos: 11pt
                .frame(width: WorkbenchControlMetrics.inlineClearIconSize, height: WorkbenchControlMetrics.inlineClearIconSize) // --size-inline-clear-icon: 16px
                .foregroundStyle(isEnabled ? WorkbenchRedesignColors.textSecondary : WorkbenchRedesignColors.textDisabled)
                .frame(width: WorkbenchControlMetrics.redesignInlineClearButtonSize, height: WorkbenchControlMetrics.redesignInlineClearButtonSize)
                .background(
                    RoundedRectangle(cornerRadius: WorkbenchControlMetrics.redesignInlineClearButtonRadius, style: .continuous)
                        .fill(backgroundColor)
                )
                .workbenchControlAccessibility(
                    nodeID: accessibilityNodeID,
                    subOrder: subOrder,
                    isEnabled: isEnabled,
                    cornerRadius: WorkbenchControlMetrics.redesignInlineClearButtonRadius,
                    onActivate: {
                        if let onAccessibilityActivate {
                            onAccessibilityActivate()
                        } else {
                            action()
                        }
                        return true
                    }
                )
        }
        .buttonStyle(PressableButtonStyle(isPressed: $isPressed, isHovered: $isHovered))
        .disabled(!isEnabled)
        .focusable(false)
        .onPointerHover { isHovered = $0 }
    }

    private var backgroundColor: Color {
        guard isEnabled else {
            return Color.clear
        }
        if isPressed {
            return WorkbenchRedesignColors.bgPressed
        }
        if isHovered {
            return WorkbenchRedesignColors.bgHover
        }
        return Color.clear
    }
}

struct WorkbenchSearchField: View {
    let placeholder: String
    @Binding var text: String
    var autofocus: Bool
    var selectsAllOnAutofocus: Bool
    var trailingStatusText: String?
    var accessibilityNodeID: String?
    var clearAccessibilityNodeID: String?
    var onSubmit: (() -> Void)?
    var onMoveUp: (() -> Bool)?
    var onMoveDown: (() -> Bool)?
    var onCancel: (() -> Bool)?

    @State private var isNativeFocused = false
    @State private var fieldRef = WorkbenchSingleLineFieldReference()
    private let localizationRevision = AppLocalizationRevisionStore.shared.revision
    @ObservedObject private var localizationObserver = AppLocalizationRevisionStore.shared
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.workbenchAccessibility) private var workbenchAccessibility
    @Environment(\.resolvedWorkbenchAccessibilityScope) private var accessibilityScope

    init(
        placeholder: String,
        text: Binding<String>,
        autofocus: Bool = false,
        selectsAllOnAutofocus: Bool = false,
        trailingStatusText: String? = nil,
        accessibilityNodeID: String? = AccessibilityNodeID.workbenchToolbarSearchField,
        clearAccessibilityNodeID: String? = AccessibilityNodeID.workbenchToolbarSearchClear,
        onSubmit: (() -> Void)? = nil,
        onMoveUp: (() -> Bool)? = nil,
        onMoveDown: (() -> Bool)? = nil,
        onCancel: (() -> Bool)? = nil
    ) {
        self.placeholder = placeholder
        _text = text
        self.autofocus = autofocus
        self.selectsAllOnAutofocus = selectsAllOnAutofocus
        self.trailingStatusText = trailingStatusText
        self.accessibilityNodeID = accessibilityNodeID
        self.clearAccessibilityNodeID = clearAccessibilityNodeID
        self.onSubmit = onSubmit
        self.onMoveUp = onMoveUp
        self.onMoveDown = onMoveDown
        self.onCancel = onCancel
    }

    var body: some View {
        let _ = (localizationRevision, localizationObserver.revision)
        let scopedSearchNodeID = accessibilityScope != nil ? accessibilityNodeID : nil
        let scopedClearNodeID = accessibilityScope != nil ? clearAccessibilityNodeID : nil
        let isAutofocusBlockedByScope: Bool = {
            guard let accessibilityScope, let scopedSearchNodeID,
                  let focusedID = workbenchAccessibility?.focusedNodeID(in: accessibilityScope)
            else { return false }
            return focusedID != scopedSearchNodeID
        }()
        HStack(spacing: WorkbenchControlMetrics.redesignSpacing2) {
            AppIconImage(.magnifyingGlass, size: WorkbenchControlMetrics.redesignControlIconSize)
                .foregroundStyle(isEnabled ? WorkbenchRedesignColors.textSecondary : WorkbenchRedesignColors.textDisabled)

            WorkbenchSingleLineTextInput(
                placeholder: placeholder,
                text: Binding(
                    get: { text },
                    set: {
                        text = SearchInputNormalizer.searchQuery($0)
                    }
                ),
                placeholderColor: WorkbenchRedesignColors.textPlaceholder,
                textColor: isEnabled
                    ? WorkbenchRedesignColors.textPrimary
                    : WorkbenchRedesignColors.textDisabled,
                fontSize: WorkbenchControlMetrics.redesignFontSizeControl,
                autofocus: autofocus && !isAutofocusBlockedByScope,
                selectsAllOnAutofocus: selectsAllOnAutofocus,
                accessibilityLabel: placeholder,
                maxCharacterCount: SearchInputNormalizer.maxSearchQueryCharacterCount,
                onFocusChange: { focused in
                    isNativeFocused = focused
                    workbenchAccessibility?.syncTextInputActive(
                        scopedSearchNodeID,
                        in: accessibilityScope,
                        isActive: focused
                    )
                },
                onBindTextField: { field in
                    fieldRef.field = field
                    workbenchAccessibility?.bindTextInput(
                        scopedSearchNodeID,
                        in: accessibilityScope,
                        host: field,
                        isEnabled: isEnabled
                    ) { _ in }
                },
                onSubmit: onSubmit,
                onMoveUp: onMoveUp,
                onMoveDown: onMoveDown,
                onCancel: onCancel
            )

            if let trailingStatusText,
               !trailingStatusText.isEmpty {
                Text(trailingStatusText)
                    .font(.system(
                        size: WorkbenchControlMetrics.redesignFontSizeControl,
                        weight: .regular
                    ))
                    .foregroundStyle(WorkbenchRedesignColors.textMuted)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }

            if !text.isEmpty {
                WorkbenchInlineClearButton(
                    isEnabled: isEnabled,
                    subOrder: 1,
                    accessibilityNodeID: scopedClearNodeID,
                    onAccessibilityActivate: {
                        if let accessibilityScope {
                            _ = workbenchAccessibility?.clearScopedFocus(
                                in: accessibilityScope.windowDomain,
                                keepTextInputFocus: true
                            )
                        }
                        if let field = fieldRef.field as? WorkbenchNativeSingleLineTextField {
                            field.clearTextAndFocus()
                        } else {
                            text = ""
                        }
                    }
                ) {
                    if let field = fieldRef.field as? WorkbenchNativeSingleLineTextField {
                        field.clearTextAndFocus()
                    } else {
                        text = ""
                    }
                }
                .workbenchTooltip(
                    scenarioID: "input.search.clear",
                    isActive: isEnabled,
                    label: L("tooltip.input.search.clear")
                )
            }
        }
        .padding(.horizontal, WorkbenchControlMetrics.redesignControlPaddingX)
        .frame(height: WorkbenchControlMetrics.redesignSearchHeight)
        .background(
            RoundedRectangle(cornerRadius: WorkbenchControlMetrics.redesignSearchRadius, style: .continuous)
                .fill(isEnabled ? WorkbenchRedesignColors.bgControl : WorkbenchRedesignColors.bgDisabled)
        )
        .overlay(
            RoundedRectangle(cornerRadius: WorkbenchControlMetrics.redesignSearchRadius, style: .continuous)
                .strokeBorder(
                    isNativeFocused ? WorkbenchRedesignColors.borderFocus : (isEnabled ? WorkbenchRedesignColors.borderControl : WorkbenchRedesignColors.borderDisabled),
                    lineWidth: (isEnabled && isNativeFocused)
                        ? WorkbenchControlMetrics.redesignFocusBorderWidth
                        : WorkbenchControlMetrics.redesignControlBorderWidth
                )
                .allowsHitTesting(false)
        )
        .workbenchControlAccessibility(
            nodeID: scopedSearchNodeID,
            subOrder: 0,
            isEnabled: isEnabled,
            isTextInput: true,
            cornerRadius: WorkbenchControlMetrics.redesignSearchRadius,
            onActivate: {
                fieldRef.field?.focusFromAccessibility(selectsAll: true)
                return true
            }
        )
        .overlay(
            WorkbenchSingleLineContainerOverlay(
                fieldReference: fieldRef,
                isEnabled: isEnabled,
                trailingExclusionSize: !text.isEmpty
                    ? NSSize(
                        width: WorkbenchControlMetrics.redesignInlineClearButtonSize,
                        height: WorkbenchControlMetrics.redesignInlineClearButtonSize
                    )
                    : nil,
                trailingExclusionRightInset: WorkbenchControlMetrics.redesignControlPaddingX
            )
        )
        .onDisappear {
            workbenchAccessibility?.unregisterTextInput(
                scopedSearchNodeID,
                in: accessibilityScope,
                ownerToken: fieldRef.field.map(ObjectIdentifier.init)
            )
        }
    }
}

struct WorkbenchButton: View {
    enum Variant {
        case neutral
        case coverSummary
        case primary
        case destructive
    }

    var title: String? = nil
    var icon: AppIcon? = nil
    var iconWeight: AppIconWeight? = nil
    /// A spinner in the icon's place, while the button waits for what its
    /// title needs.
    var showsSpinner: Bool = false
    var variant: Variant = .neutral
    var count: Int = 0
    var countBackground: Color = WorkbenchRedesignColors.badgeNeutralBg
    var countTextColor: Color = WorkbenchRedesignColors.textSecondary
    var isOpen: Bool = false
    var height: CGFloat? = nil
    var accessibilityNodeID: String? = nil
    var section: Int? = nil
    var group: Int? = nil
    var onAccessibilityFocusChange: ((Bool) -> Void)? = nil
    var action: () -> Void

    @State private var isHovered = false
    @State private var isPressed = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            content
                .padding(.horizontal, horizontalPadding)
                .frame(width: boxWidth, height: boxHeight)
                .background(
                    RoundedRectangle(cornerRadius: WorkbenchControlMetrics.redesignCornerRadius, style: .continuous)
                        .fill(backgroundColor)
                )
                .overlay {
                    if showsBorder {
                        RoundedRectangle(cornerRadius: WorkbenchControlMetrics.redesignCornerRadius, style: .continuous)
                            .strokeBorder(borderColor, lineWidth: 1)
                    }
                }
                .opacity(contentOpacity)
                .workbenchControlAccessibility(
                    nodeID: accessibilityNodeID,
                    section: section,
                    group: group,
                    isEnabled: isEnabled,
                    cornerRadius: WorkbenchControlMetrics.redesignCornerRadius,
                    isPlayerChrome: variant == .coverSummary,
                    onAccessibilityFocusChange: onAccessibilityFocusChange,
                    onActivate: {
                        action()
                        return true
                    }
                )
                .fixedSize(horizontal: true, vertical: false)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle(isPressed: $isPressed, isHovered: $isHovered))
        .focusable(false)
        .onPointerHover { isHovered = $0 }
    }

    private var content: some View {
        HStack(spacing: contentSpacing) {
            if showsSpinner {
                WorkbenchSpinner()
            } else if let icon {
                AppIconImage(icon, size: iconSize, weight: iconWeight)
                    .foregroundStyle(foregroundColor)
            }

            if let title, !title.isEmpty {
                Text(title)
                    .font(.system(
                        size: WorkbenchControlMetrics.redesignFontSizeControl,
                        weight: WorkbenchControlMetrics.redesignFontWeightControl
                    ))
                    .foregroundStyle(foregroundColor)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }

            if count > 0 {
                TaskCountBadge(
                    count: count,
                    background: isEnabled ? countBackground : countBackground.opacity(0.35),
                    textColor: countTextColor
                )
            }
        }
    }

    private var hasTitle: Bool {
        guard let title else { return false }
        return !title.isEmpty
    }

    private var showsBorder: Bool {
        variant != .primary
    }

    private var boxHeight: CGFloat {
        height ?? WorkbenchControlMetrics.redesignHeight
    }

    private var boxWidth: CGFloat? {
        if !hasTitle && count == 0 {
            return boxHeight
        }
        return nil
    }

    private var horizontalPadding: CGFloat {
        if !hasTitle && count == 0 {
            return 0
        }
        if !hasTitle && count > 0 {
            return (boxHeight - WorkbenchControlMetrics.redesignControlIconSize) / 2
        }
        return WorkbenchControlMetrics.redesignControlPaddingX
    }

    private var contentSpacing: CGFloat {
        if !hasTitle && count > 0 {
            return WorkbenchControlMetrics.redesignTaskCountBadgeGap
        }
        return WorkbenchControlMetrics.redesignSpacing2
    }

    private var iconSize: CGFloat {
        if variant == .primary || hasTitle {
            return WorkbenchControlMetrics.redesignButtonIconSize
        }
        return WorkbenchControlMetrics.redesignControlIconSize
    }

    private var contentOpacity: Double {
        if variant == .coverSummary && !isEnabled {
            return WorkbenchControlMetrics.redesignCoverSummaryButtonDisabledOpacity
        }
        return 1
    }

    private var foregroundColor: Color {
        switch variant {
        case .coverSummary:
            return WorkbenchRedesignColors.coverSummaryText
        case .primary:
            return isEnabled ? WorkbenchRedesignColors.primaryButtonText : WorkbenchRedesignColors.textDisabled
        case .destructive:
            return isEnabled ? WorkbenchRedesignColors.dangerText : WorkbenchRedesignColors.textDisabled
        case .neutral:
            return isEnabled ? WorkbenchRedesignColors.textSecondary : WorkbenchRedesignColors.textDisabled
        }
    }

    private var backgroundColor: Color {
        switch variant {
        case .coverSummary:
            let opacity: Double
            if isPressed && isEnabled {
                opacity = WorkbenchControlMetrics.redesignCoverSummaryButtonPressedBackgroundOpacity
            } else if (isOpen || isHovered) && isEnabled {
                opacity = WorkbenchControlMetrics.redesignCoverSummaryButtonHoverBackgroundOpacity
            } else {
                opacity = WorkbenchControlMetrics.redesignCoverSummaryButtonBackgroundOpacity
            }
            return WorkbenchRedesignColors.coverSummaryText.opacity(opacity)
        case .primary:
            guard isEnabled else {
                return WorkbenchRedesignColors.bgDisabled
            }
            if isPressed {
                return WorkbenchRedesignColors.primaryButtonBgPressed
            }
            if isHovered {
                return WorkbenchRedesignColors.primaryButtonBgHover
            }
            return WorkbenchRedesignColors.primaryButtonBg
        case .destructive:
            guard isEnabled else {
                return WorkbenchRedesignColors.bgDisabled
            }
            if isPressed {
                return WorkbenchRedesignColors.dangerBgPressed
            }
            if isOpen || isHovered {
                return WorkbenchRedesignColors.dangerBgHover
            }
            return WorkbenchRedesignColors.bgControl
        case .neutral:
            guard isEnabled else {
                return WorkbenchRedesignColors.bgDisabled
            }
            if isPressed {
                return WorkbenchRedesignColors.bgPressed
            }
            if isOpen || isHovered {
                return WorkbenchRedesignColors.bgHover
            }
            return WorkbenchRedesignColors.bgControl
        }
    }

    private var borderColor: Color {
        switch variant {
        case .coverSummary:
            return WorkbenchRedesignColors.coverSummaryText.opacity(
                WorkbenchControlMetrics.redesignCoverSummaryButtonBorderOpacity
            )
        case .primary:
            return Color.clear
        case .destructive:
            guard isEnabled else {
                return WorkbenchRedesignColors.borderDisabled
            }
            return (isPressed || isOpen || isHovered)
                ? WorkbenchRedesignColors.dangerBorderHover
                : WorkbenchRedesignColors.dangerBorder
        case .neutral:
            guard isEnabled else {
                return WorkbenchRedesignColors.borderDisabled
            }
            return (isPressed || isOpen || isHovered)
                ? WorkbenchRedesignColors.borderControlHover
                : WorkbenchRedesignColors.borderControl
        }
    }
}

struct WorkbenchPrimaryButton: View {
    let title: String
    var icon: AppIcon? = nil
    var iconWeight: AppIconWeight? = nil
    /// A spinner in the icon's place, while the button waits for what its
    /// title needs.
    var showsSpinner: Bool = false
    var accessibilityNodeID: String? = nil
    var action: () -> Void

    var body: some View {
        WorkbenchButton(
            title: title,
            icon: icon,
            iconWeight: iconWeight,
            showsSpinner: showsSpinner,
            variant: .primary,
            accessibilityNodeID: accessibilityNodeID,
            action: action
        )
    }
}

struct WorkbenchDestructiveButton: View {
    let title: String
    var icon: AppIcon? = nil
    var accessibilityNodeID: String? = nil
    var action: () -> Void

    var body: some View {
        WorkbenchButton(
            title: title,
            icon: icon,
            variant: .destructive,
            accessibilityNodeID: accessibilityNodeID,
            action: action
        )
    }
}

struct WorkbenchBadge: View {
    let title: String
    let foregroundColor: Color
    let fillColor: Color
    let borderColor: Color

    @Environment(\.isEnabled) private var isEnabled

    var resolvedForegroundColor: Color {
        isEnabled ? foregroundColor : WorkbenchRedesignColors.textDisabled
    }

    var resolvedFillColor: Color {
        isEnabled ? fillColor : WorkbenchRedesignColors.bgDisabled
    }

    var resolvedBorderColor: Color {
        isEnabled ? borderColor : WorkbenchRedesignColors.borderDisabled
    }

    var body: some View {
        let shape = RoundedRectangle(
            cornerRadius: WorkbenchControlMetrics.redesignChipRadius,
            style: .continuous
        )
        Text(title)
            .font(.system(
                size: WorkbenchControlMetrics.redesignFontSizeCaption,
                weight: WorkbenchControlMetrics.redesignFontWeightControl
            ))
            .foregroundStyle(resolvedForegroundColor)
            .padding(.horizontal, WorkbenchControlMetrics.redesignChipHorizontalPadding)
            .padding(.vertical, WorkbenchControlMetrics.redesignChipVerticalPadding)
            .background(
                shape.fill(resolvedFillColor)
            )
            .overlay(
                shape.strokeBorder(
                    resolvedBorderColor,
                    lineWidth: WorkbenchControlMetrics.redesignControlBorderWidth
                )
            )
    }
}

struct WorkbenchIconButton: View {
    let icon: AppIcon
    /// The button stays lit for as long as the menu or panel it hangs off is
    /// open, and for as long as the mode it switches on is on.
    var isOpen: Bool = false
    var isPlayerChrome: Bool = false
    var hoverBackground: Color = WorkbenchRedesignColors.bgHover
    var pressedBackground: Color = WorkbenchRedesignColors.bgPressed
    var openBackground: Color? = nil
    var iconColor: Color? = nil
    var openIconColor: Color? = nil
    var iconSize: CGFloat? = nil
    var boxSize: CGFloat? = nil
    var cornerRadius: CGFloat = WorkbenchControlMetrics.redesignCornerRadius
    var section: Int? = nil
    var group: Int? = nil
    var accessibilityNodeID: String? = nil
    var onAccessibilityActivateResult: (() -> Bool)? = nil
    var action: (() -> Void)? = nil

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false
    @State private var isPressed = false

    var body: some View {
        if let action {
            Button(action: action) { label }
                .buttonStyle(PressableButtonStyle(isPressed: $isPressed, isHovered: $isHovered))
                .focusable(false)
                .onPointerHover { isHovered = $0 }
                .onDisappear { isHovered = false; isPressed = false }
                .cueSeekerInteractiveControl()
        } else {
            label
        }
    }

    private var label: some View {
        let boxLength = boxSize ?? WorkbenchControlMetrics.redesignIconButtonSize
        let isCircular = cornerRadius >= boxLength / 2
        return AppIconImage(icon, size: iconSize ?? WorkbenchControlMetrics.redesignControlIconSize)
            .foregroundStyle(redesignIconColor)
            .frame(width: boxLength, height: boxLength)
            .background {
                if isCircular {
                    Circle().fill(redesignBackgroundColor)
                } else {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(redesignBackgroundColor)
                }
            }
            .workbenchControlAccessibility(
                nodeID: accessibilityNodeID,
                section: section,
                group: group,
                isEnabled: isEnabled,
                cornerRadius: cornerRadius,
                isCircular: isCircular,
                focusRingStyle: isPlayerChrome ? .playerChrome : .standard,
                onActivate: {
                    if let onAccessibilityActivateResult { return onAccessibilityActivateResult() }
                    guard let action else { return false }
                    action()
                    return true
                }
            )
            .contentShape(Rectangle())
    }

    var redesignIconColor: Color {
        guard isEnabled else {
            return isPlayerChrome ? PlaybackTheme.textTertiary : WorkbenchRedesignColors.textDisabled
        }
        let fallback = isPlayerChrome ? PlaybackTheme.textPrimary : WorkbenchRedesignColors.textSecondary
        return isOpen ? (openIconColor ?? iconColor ?? fallback) : (iconColor ?? fallback)
    }

    private var redesignBackgroundColor: Color {
        guard isEnabled else { return .clear }
        if isPressed { return pressedBackground }
        if isOpen { return openBackground ?? hoverBackground }
        return isHovered ? hoverBackground : .clear
    }
}

/// Toast and Playback Feedback both put the icon in its own column and wrap the
/// message beside it. The icon belongs to the first line, not to the block: on
/// the block's centre it would float into the gap between lines as soon as a
/// message wraps.
extension VerticalAlignment {
    private enum FeedbackFirstLineCenter: AlignmentID {
        static func defaultValue(in dimensions: ViewDimensions) -> CGFloat {
            dimensions[VerticalAlignment.center]
        }
    }

    static let feedbackFirstLineCenter = VerticalAlignment(FeedbackFirstLineCenter.self)
}

struct WorkbenchBreadcrumbItem: Identifiable, Equatable {
    let id: String
    let title: String
    var accessibilityNodeID: String? = nil
    let onSelect: (() -> Void)?

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.title == rhs.title && lhs.accessibilityNodeID == rhs.accessibilityNodeID
    }
}

/// Shared C-05.6 Breadcrumb navigation bar with clickable ancestor links and a truncated tail leaf.
struct WorkbenchBreadcrumbBar: View {
    let items: [WorkbenchBreadcrumbItem]

    var body: some View {
        HStack(spacing: WorkbenchControlMetrics.redesignSpacing2) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 {
                    AppIconImage(
                        .caretRight,
                        size: WorkbenchControlMetrics.redesignBreadcrumbSeparatorSize
                    )
                    .foregroundStyle(WorkbenchRedesignColors.textMuted)
                }

                let isLink = item.onSelect != nil
                let nodeView = WorkbenchSelectableText(
                    item.title,
                    fontSize: WorkbenchControlMetrics.redesignFontSizeBody,
                    weight: WorkbenchControlMetrics.redesignFontWeightControl,
                    color: isLink
                        ? WorkbenchRedesignColors.textSecondary
                        : WorkbenchRedesignColors.textPrimary,
                    lineLimit: 1,
                    truncationMode: .tail,
                    preferredPointerShape: isLink ? .arrow : .iBeam,
                    showsUnderline: false,
                    onTap: item.onSelect,
                    truncationTooltipScenarioID: "truncated.breadcrumb.item",
                    prefersNewlineHorizontalCopySeparator: true
                )
                if let onSelect = item.onSelect {
                    nodeView
                        .workbenchControlAccessibility(
                            nodeID: item.accessibilityNodeID,
                            cornerRadius: WorkbenchControlMetrics.redesignFieldRadius,
                            onActivate: {
                                onSelect()
                                return true
                            }
                        )
                } else {
                    nodeView
                }
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct WorkbenchCardIcon: View {
    let icon: AppIcon
    var size: CGFloat = WorkbenchControlMetrics.redesignCardIconContainerSize

    var body: some View {
        AppAccentDuotoneIconView(icon: icon, size: size)
            .frame(width: size, height: size)
    }
}
