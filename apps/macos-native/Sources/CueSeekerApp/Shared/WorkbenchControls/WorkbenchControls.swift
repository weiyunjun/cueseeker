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
                        text = SearchInputNormalizer.singleLine($0)
                    }
                ),
                placeholderColor: WorkbenchRedesignColors.textPlaceholder,
                textColor: isEnabled
                    ? WorkbenchRedesignColors.textPrimary
                    : WorkbenchRedesignColors.textDisabled,
                fontSize: WorkbenchControlMetrics.redesignFontSizeControl,
                autofocus: autofocus && !isAutofocusBlockedByScope,
                selectsAllOnAutofocus: false,
                accessibilityLabel: placeholder,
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
    enum Surface: Equatable {
        case workbench
        case overlaySurface
        case rowAction
        case coverOverlay
        case playerChrome

        var defaultBackground: Color {
            switch self {
            case .coverOverlay:
                WorkbenchRedesignColors.libraryCoverActionBg
            case .workbench, .overlaySurface, .rowAction, .playerChrome:
                .clear
            }
        }

        var hoverBackground: Color {
            switch self {
            case .workbench:
                WorkbenchRedesignColors.bgHover
            case .overlaySurface:
                WorkbenchRedesignColors.overlaySurfaceShortcutButtonHoverBg
            case .rowAction:
                WorkbenchRedesignColors.rowSelected
            case .coverOverlay:
                WorkbenchRedesignColors.libraryCoverActionBgHover
            case .playerChrome:
                PlaybackTheme.controlHoverBackground
            }
        }

        var pressedBackground: Color {
            switch self {
            case .workbench:
                WorkbenchRedesignColors.bgPressed
            case .overlaySurface:
                WorkbenchRedesignColors.overlaySurfaceShortcutButtonPressedBg
            case .rowAction:
                WorkbenchRedesignColors.rowActionBgPressed
            case .coverOverlay:
                WorkbenchRedesignColors.libraryCoverActionBgPressed
            case .playerChrome:
                PlaybackTheme.controlPressedBackground
            }
        }

        var openBackground: Color? {
            switch self {
            case .coverOverlay:
                WorkbenchRedesignColors.libraryCoverActionBgHover
            case .workbench, .overlaySurface, .rowAction, .playerChrome:
                nil
            }
        }

        var iconColor: Color {
            switch self {
            case .coverOverlay:
                WorkbenchRedesignColors.libraryTimeBadgeText
            case .playerChrome:
                PlaybackTheme.textPrimary
            case .workbench, .overlaySurface, .rowAction:
                WorkbenchRedesignColors.textSecondary
            }
        }

        var openIconColor: Color? {
            switch self {
            case .coverOverlay:
                WorkbenchRedesignColors.libraryTimeBadgeText
            case .workbench, .overlaySurface, .rowAction, .playerChrome:
                nil
            }
        }
    }

    let icon: AppIcon
    var iconWeight: AppIconWeight? = nil
    /// The button stays lit for as long as the menu or panel it hangs off is
    /// open, and for as long as the mode it switches on is on. Lit looks the
    /// same as hover, the way a shortcut button does.
    var isOpen: Bool = false
    var surface: Surface = .workbench
    var isPlayerChrome: Bool? = nil
    /// Default resting background when not hovered, pressed, or open.
    var defaultBackground: Color? = nil
    /// Hover is read against the surface the button sits on, so a button drawn
    /// on another surface passes that surface's own step; the Workbench
    /// surface's is the default.
    var hoverBackground: Color? = nil
    /// Pressed advances one step beyond hover on the surface the button sits on.
    var pressedBackground: Color? = nil
    /// Open uses a translucent accent tint background by default, distinguishing
    /// the active state from hover. Surfaces like the player top bar pass their
    /// own open background step.
    var openBackground: Color? = nil
    /// The icon is read against the surface too: on the video page it takes
    /// the player's text color, because the Workbench's secondary text is dark
    /// on a dark video in Light appearance.
    var iconColor: Color? = nil
    /// Open uses the dynamic accent icon color by default, distinguishing
    /// the active state from hover. Surfaces like the player top bar can pass
    /// their own open icon color step if needed.
    var openIconColor: Color? = nil
    /// Blocks hover, press, and activation while an upper interface layer
    /// freezes this control without switching its visual appearance to disabled.
    var isFrozen: Bool = false
    /// When non-nil, the button stays hidden until revealed by hover/focus/open,
    /// while keeping hit-testing alive across an in-flight drag-out press.
    var isRevealed: Bool? = nil
    /// Card-level right-click menus keep the row highlighted while suppressing
    /// hover fill on the secondary dots button.
    var suppressesHoverHighlight: Bool = false
    /// Dialog close buttons carry a smaller glyph than the rest of the icon
    /// buttons; everything else keeps the shared control icon size.
    var iconSize: CGFloat? = nil
    /// Dialog close buttons also carry a smaller box, so their hover block stays
    /// in proportion to the smaller glyph; everything else keeps the shared one.
    var boxSize: CGFloat? = nil
    var cornerRadius: CGFloat = WorkbenchControlMetrics.redesignCornerRadius
    /// The Task entry's or the Filter trigger's count, drawn beside the glyph
    /// inside the button, so hover and Open cover it and a click on it is a
    /// click on the button. At zero nothing is drawn and the box stays square.
    var count: Int = 0
    /// The count badge is filled with the accent color with white text for clear
    /// contrast across surfaces. A disabled button greys the count with its glyph.
    var countBackground: Color = WorkbenchRedesignColors.badgeNeutralBg
    var countHoverBackground: Color? = nil
    var countPressedBackground: Color? = nil
    var countTextColor: Color = WorkbenchRedesignColors.textSecondary
    var section: Int? = nil
    var group: Int? = nil
    var accessibilityNodeID: String? = nil
    var isAccessibilityEnabled: Bool = true
    var onAccessibilityFocusChange: ((Bool) -> Void)? = nil
    var onHoverChange: ((Bool) -> Void)? = nil
    var onPressChange: ((Bool) -> Void)? = nil
    var onAccessibilityActivate: (() -> Void)? = nil
    var onAccessibilityActivateResult: (() -> Bool)? = nil
    var action: (() -> Void)? = nil

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false
    @State private var isPressed = false
    @State private var isPressLatched = false
    @State private var isAccessibilityFocused = false

    var body: some View {
        Group {
            if let action {
                let pressedBinding = Binding(
                    get: { isPressed },
                    set: { isPressed = isFrozen ? false : $0 }
                )
                let hoveredBinding = Binding(
                    get: { isHovered },
                    set: { isHovered = isFrozen ? false : $0 }
                )
                Button(action: {
                    guard !isFrozen else { return }
                    action()
                }) {
                    label
                }
                .buttonStyle(PressableButtonStyle(isPressed: pressedBinding, isHovered: hoveredBinding))
                .focusable(false)
                .onPointerHover { hovered in
                    let effectiveHovered = isFrozen ? false : hovered
                    isHovered = effectiveHovered
                    onHoverChange?(effectiveHovered)
                }
                .onChange(of: isFrozen) { frozen in
                    guard frozen else { return }
                    let wasLatched = isPressed || isPressLatched
                    isHovered = false; isPressed = false; isPressLatched = false
                    onHoverChange?(false)
                    if wasLatched { onPressChange?(false) }
                }
                .onChange(of: isPressed) { pressed in
                    let nextLatched = pressed || (isPressLatched && PointerHoverSession.hasActivePrimaryButtonPress())
                    if isPressLatched != nextLatched {
                        isPressLatched = nextLatched
                        onPressChange?(nextLatched)
                    }
                }
                .background {
                    if isPressLatched {
                        Color.clear
                            .onReceive(NotificationCenter.default.publisher(for: .cueSeekerMousePressEnded)) { _ in
                                isPressed = false
                                if isPressLatched { isPressLatched = false; onPressChange?(false) }
                            }
                    }
                }
                .onDisappear {
                    isHovered = false; isAccessibilityFocused = false; isPressLatched = false; isPressed = false
                    onPressChange?(false)
                }
                .cueSeekerInteractiveControl()
                .opacity(showsRevealButton ? 1 : 0)
                .allowsHitTesting(showsRevealButton || isPressed || isPressLatched)
            } else {
                label
            }
        }
    }

    private var showsRevealButton: Bool {
        guard let isRevealed else { return true }
        return isRevealed || isOpen || isAccessibilityFocused || isPressed
    }

    private var label: some View {
        Group {
            if count > 0 {
                HStack(spacing: WorkbenchControlMetrics.redesignTaskCountBadgeGap) {
                    glyph
                    TaskCountBadge(
                        count: count,
                        background: resolvedCountBackgroundColor,
                        textColor: isEnabled
                            ? countTextColor
                            : (effectiveIsPlayerChrome ? PlaybackTheme.textTertiary : WorkbenchRedesignColors.textDisabled)
                    )
                }
                // The count ends as far from the button's edge as the glyph
                // sits from its top.
                .padding(.horizontal, (boxLength - glyphLength) / 2)
                .frame(height: boxLength)
            } else {
                glyph
                    .frame(width: boxLength, height: boxLength)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(redesignBackgroundColor)
        )
        .workbenchControlAccessibility(
            nodeID: accessibilityNodeID,
            section: section,
            group: group,
            isEnabled: isAccessibilityEnabled && isEnabled && !isFrozen,
            cornerRadius: cornerRadius,
            focusRingStyle: surface == .coverOverlay
                ? .coverAction
                : (effectiveIsPlayerChrome ? .playerChrome : .standard),
            onAccessibilityFocusChange: { focused in
                isAccessibilityFocused = focused
                onAccessibilityFocusChange?(focused)
            },
            onActivate: {
                guard !isFrozen else { return false }
                if let onAccessibilityActivateResult {
                    return onAccessibilityActivateResult()
                }
                if let onAccessibilityActivate {
                    onAccessibilityActivate()
                    return true
                }
                guard let action else { return false }
                action()
                return true
            }
        )
        .contentShape(Rectangle())
    }

    private var glyph: some View {
        AppIconImage(icon, size: glyphLength, weight: iconWeight)
            .foregroundStyle(redesignIconColor)
    }

    private var glyphLength: CGFloat {
        iconSize ?? WorkbenchControlMetrics.redesignControlIconSize
    }

    private var boxLength: CGFloat {
        boxSize ?? WorkbenchControlMetrics.redesignIconButtonSize
    }

    private var effectiveIsPlayerChrome: Bool {
        isPlayerChrome ?? (surface == .playerChrome)
    }

    private var effectiveDefaultBackground: Color {
        defaultBackground ?? surface.defaultBackground
    }

    private var effectiveHoverBackground: Color {
        guard !suppressesHoverHighlight else { return .clear }
        return hoverBackground ?? surface.hoverBackground
    }

    private var effectivePressedBackground: Color {
        pressedBackground ?? surface.pressedBackground
    }

    private var effectiveOpenBackground: Color? {
        openBackground ?? surface.openBackground
    }

    var redesignIconColor: Color {
        guard isEnabled else {
            return effectiveIsPlayerChrome ? PlaybackTheme.textTertiary : WorkbenchRedesignColors.textDisabled
        }
        if isOpen {
            return openIconColor ?? surface.openIconColor ?? iconColor ?? surface.iconColor
        }
        return iconColor ?? surface.iconColor
    }

    private var redesignBackgroundColor: Color {
        guard isEnabled else {
            return Color.clear
        }
        if isPressed {
            return effectivePressedBackground
        }
        if isOpen {
            return effectiveOpenBackground ?? (hoverBackground ?? surface.hoverBackground)
        }
        if isHovered {
            return effectiveHoverBackground
        }
        return effectiveDefaultBackground
    }

    private var resolvedCountBackgroundColor: Color {
        guard isEnabled else {
            return countBackground.opacity(0.35)
        }
        if isPressed {
            return countPressedBackground ?? countBackground
        }
        if isOpen || isHovered {
            return countHoverBackground ?? countBackground
        }
        return countBackground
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

                if let onSelect = item.onSelect {
                    BreadcrumbLink(
                        title: item.title,
                        accessibilityNodeID: item.accessibilityNodeID,
                        action: onSelect
                    )
                } else {
                    Text(item.title)
                        .font(.system(
                            size: WorkbenchControlMetrics.redesignFontSizeBody,
                            weight: WorkbenchControlMetrics.redesignFontWeightControl
                        ))
                        .foregroundStyle(WorkbenchRedesignColors.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
        }
        .lineLimit(1)
        .cueSeekerInteractiveControl()
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct BreadcrumbLink: View {
    let title: String
    var accessibilityNodeID: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(
                    size: WorkbenchControlMetrics.redesignFontSizeBody,
                    weight: WorkbenchControlMetrics.redesignFontWeightControl
                ))
                .foregroundStyle(WorkbenchRedesignColors.textSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .workbenchControlAccessibility(
                    nodeID: accessibilityNodeID,
                    cornerRadius: WorkbenchControlMetrics.redesignFieldRadius,
                    onActivate: {
                        action()
                        return true
                    }
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(StaticButtonStyle())
        .focusable(false)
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

extension View {
    /// Aligns an asymmetric trailing icon button's visible stroke ink flush
    /// with dialog bounds after `.workbenchTooltip(...)` so the hover probe
    /// and anchor keep covering the full button box.
    func workbenchTrailingInkAligned(
        _ icon: AppIcon,
        iconSize: CGFloat = WorkbenchControlMetrics.redesignControlIconSize,
        boxSize: CGFloat = WorkbenchControlMetrics.redesignIconButtonSize
    ) -> some View {
        padding(
            .trailing,
            -WorkbenchControlMetrics.iconButtonTrailingInkSlack(
                for: icon,
                iconSize: iconSize,
                boxSize: boxSize
            )
        )
    }
}
