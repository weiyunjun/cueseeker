import AppKit
import SwiftUI

enum CoverSummarySecondaryMetadataInteraction: Equatable {
    case none
    case clickablePath(id: String, action: () -> Void)
    case expandableDescription(fullText: String)

    static func == (
        lhs: CoverSummarySecondaryMetadataInteraction,
        rhs: CoverSummarySecondaryMetadataInteraction
    ) -> Bool {
        switch (lhs, rhs) {
        case (.none, .none):
            true
        case (.clickablePath(let lhsID, _), .clickablePath(let rhsID, _)):
            lhsID == rhsID
        case (.expandableDescription(let lhsText), .expandableDescription(let rhsText)):
            lhsText == rhsText
        default:
            false
        }
    }
}

enum CoverSummarySupportingContent: Equatable {
    case description(String)
    case metadata(
        primary: String,
        secondary: String,
        secondaryInteraction: CoverSummarySecondaryMetadataInteraction = .none
    )
}

struct CoverSummaryProgress: Equatable {
    let labelText: String
    let fraction: Double
    let fullCopyText: String?

    init(labelText: String, fraction: Double, fullCopyText: String? = nil) {
        self.labelText = labelText
        self.fraction = min(1, max(0, fraction))
        self.fullCopyText = fullCopyText
    }
}

struct CoverSummarySecondaryAction {
    let title: String
    let icon: AppIcon
    let action: () -> Void
}

enum CoverSummaryActionKind: Equatable {
    case play
    case resume

    var title: String {
        switch self {
        case .play:
            L("library.play")
        case .resume:
            L("library.resume")
        }
    }
}

/// Which of the two accepted Cover Summary forms the available width resolves to.
enum CoverSummaryCardForm: Equatable {
    /// Cover on the leading side, content beside it, no backdrop or scrim.
    case split
    /// Cover fills the card at 16:9, content sits over the scrim.
    case backdrop

    var coverRadius: CGFloat {
        switch self {
        case .split: WorkbenchControlMetrics.redesignLibraryCoverRadius
        case .backdrop: WorkbenchControlMetrics.redesignCoverSummaryRadius
        }
    }

    var titleColor: Color {
        switch self {
        case .split: WorkbenchRedesignColors.textPrimary
        case .backdrop: WorkbenchRedesignColors.coverSummaryText
        }
    }

    var supportingColor: Color {
        switch self {
        case .split:
            WorkbenchRedesignColors.textSecondary
        case .backdrop:
            WorkbenchRedesignColors.coverSummaryText.opacity(
                WorkbenchControlMetrics.redesignCoverSummaryDescriptionOpacity
            )
        }
    }

    var progressTrackColor: Color {
        switch self {
        case .split: WorkbenchRedesignColors.borderControl
        case .backdrop: WorkbenchRedesignColors.coverSummaryText.opacity(0.24)
        }
    }

    var progressFillColor: Color {
        switch self {
        case .split: WorkbenchRedesignColors.accent
        case .backdrop: WorkbenchRedesignColors.coverSummaryText
        }
    }
}

struct CoverSummaryCardLayout: Equatable {
    let form: CoverSummaryCardForm
    let cardHeight: CGFloat
    let coverFrame: CGRect
    let contentFrame: CGRect
    let scrimEndLocation: CGFloat

    /// Card height for a given available width. Callers that own the page scroll
    /// geometry resolve the header height through this instead of a constant.
    static func height(forCardWidth width: CGFloat) -> CGFloat {
        resolve(containerWidth: width).cardHeight
    }

    static func resolve(containerWidth: CGFloat) -> CoverSummaryCardLayout {
        let width = max(0, containerWidth)
        return width >= WorkbenchControlMetrics.redesignCoverSummarySplitMinimumWidth
            ? splitLayout(width: width)
            : backdropLayout(width: width)
    }

    @MainActor
    static let secondaryMetadataTopOffset: CGFloat = {
        let host = NSHostingView(
            rootView: Text("Ag")
                .font(
                    .system(
                        size: WorkbenchControlMetrics.redesignFontSizeCoverSummaryTitle,
                        weight: WorkbenchControlMetrics.redesignFontWeightCoverSummaryTitle
                    )
                )
        )
        return host.fittingSize.height
            + WorkbenchControlMetrics.redesignCoverSummaryTitleMetaGap
            + WorkbenchControlMetrics.redesignLineHeightCoverSummaryDescription
            + WorkbenchControlMetrics.redesignCoverSummaryMetaLinesGap
    }()

    private static func splitLayout(width: CGFloat) -> CoverSummaryCardLayout {
        let coverWidth = WorkbenchControlMetrics.redesignCoverSummarySplitCoverWidth
        let coverHeight = WorkbenchControlMetrics.redesignCoverSummarySplitCoverHeight
        let contentX = coverWidth + WorkbenchControlMetrics.redesignCoverSummarySplitGap

        return CoverSummaryCardLayout(
            form: .split,
            cardHeight: coverHeight,
            coverFrame: CGRect(x: 0, y: 0, width: coverWidth, height: coverHeight),
            contentFrame: CGRect(
                x: contentX,
                y: 0,
                width: max(0, width - contentX),
                height: coverHeight
            ),
            scrimEndLocation: 1
        )
    }

    static func backdropScrimEndLocation(forWidth width: CGFloat) -> CGFloat {
        backdropLayout(width: max(0, width)).scrimEndLocation
    }

    private static func backdropLayout(width: CGFloat) -> CoverSummaryCardLayout {
        let height = WorkbenchControlMetrics.redesignCoverSummaryBackdropHeight
        let padding = WorkbenchControlMetrics.redesignCoverSummaryContentPadding
        let availableWidth = max(0, width - padding * 2)
        let preferredWidth = width
            * WorkbenchControlMetrics.redesignCoverSummaryContentPreferredFraction
        let boundedWidth = min(
            WorkbenchControlMetrics.redesignCoverSummaryContentMaxWidth,
            max(
                WorkbenchControlMetrics.redesignCoverSummaryContentMinWidth,
                preferredWidth
            )
        )
        // The content column matches the split form's height, so the text and
        // action area does not resize when the form changes.
        let contentFrame = CGRect(
            x: padding,
            y: WorkbenchControlMetrics.redesignCoverSummaryBackdropBlockPadding,
            width: min(availableWidth, boundedWidth),
            height: WorkbenchControlMetrics.redesignCoverSummarySplitCoverHeight
        )
        let protectedWidth = contentFrame.maxX + padding
        let contentFraction = width > 0 ? protectedWidth / width : 1

        return CoverSummaryCardLayout(
            form: .backdrop,
            cardHeight: height,
            coverFrame: CGRect(x: 0, y: 0, width: width, height: height),
            contentFrame: contentFrame,
            scrimEndLocation: min(
                1,
                max(
                    WorkbenchControlMetrics.redesignCoverSummaryScrimTransparentLocation,
                    contentFraction
                )
            )
        )
    }
}

struct CoverSummaryDescriptionPopoverLayout: Equatable {
    let frame: CGRect
    let textWidth: CGFloat
    let textHeight: CGFloat
    let maxHeight: CGFloat
    let needsScroll: Bool

    static func resolve(
        contentFrame: CGRect,
        descriptionTopOffset: CGFloat,
        descriptionText: String,
        font: NSFont = .systemFont(
            ofSize: WorkbenchControlMetrics.redesignFontSizeBody,
            weight: .regular
        )
    ) -> CoverSummaryDescriptionPopoverLayout {
        let paddingX = WorkbenchControlMetrics.redesignCoverSummaryDescriptionPopoverPaddingX
        let paddingY = WorkbenchControlMetrics.redesignCoverSummaryDescriptionPopoverPaddingY
        let lineHeight = WorkbenchControlMetrics.redesignLineHeightCoverSummaryDescription
        let clampedTop = min(max(0, descriptionTopOffset), contentFrame.height)
        // C-07.1 Scrollbar is Overlay (Reserved Gutter: None), so the text wrapping
        // width is always the full contentFrame.width.
        let textWidth = max(0, contentFrame.width)
        let popoverWidth = textWidth + paddingX * 2
        // The container expands outward by paddingY (8px) above the first line of text
        // and caps its bottom outer edge at contentFrame.maxY (Action Row bottom edge).
        let maxHeight = max(0, (contentFrame.height - clampedTop) + paddingY)
        let naturalTextHeight = max(
            lineHeight,
            WorkbenchSelectableTextNSView.measuredMultilineHeight(
                for: descriptionText,
                font: font,
                lineHeight: lineHeight,
                width: textWidth
            )
        )
        let unscrolledTotalHeight = naturalTextHeight + paddingY * 2
        let needsScroll = unscrolledTotalHeight > maxHeight + 0.5
        let height = min(maxHeight, unscrolledTotalHeight)

        return CoverSummaryDescriptionPopoverLayout(
            frame: CGRect(
                x: contentFrame.minX - paddingX,
                y: contentFrame.minY + clampedTop - paddingY,
                width: popoverWidth,
                height: height
            ),
            textWidth: textWidth,
            textHeight: naturalTextHeight,
            maxHeight: maxHeight,
            needsScroll: needsScroll
        )
    }

    static func isDescriptionExpandable(
        singleLineText: String,
        fullText: String,
        availableWidth: CGFloat,
        font: NSFont = .systemFont(
            ofSize: WorkbenchControlMetrics.redesignFontSizeBody,
            weight: .regular
        )
    ) -> Bool {
        let trimmed = fullText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed.rangeOfCharacter(from: .newlines) != nil {
            return true
        }
        guard availableWidth > 0 else { return false }
        let naturalWidth = WorkbenchSelectableTextNSView.measuredSingleLineWidth(
            for: singleLineText,
            font: font
        )
        return availableWidth < naturalWidth - 1.5
    }
}

private final class CoverSummaryActionHandlers {
    var action: () -> Void = {}
    var secondaryAction: (() -> Void)?
    var onToggleMoreMenu: (() -> Void)?
    var onClickablePath: (() -> Void)?
    var onOpenDescriptionPopover: ((String) -> Void)?
    var onDismissDescriptionPopover: (() -> Void)?
}

struct CoverSummaryCard<Cover: View>: View {
    private enum DescriptionExpandability {
        case never
        case always
        case belowWidth(CGFloat)

        init(supportingContent: CoverSummarySupportingContent) {
            guard case .metadata(_, let secondary, .expandableDescription(let fullText)) = supportingContent else {
                self = .never
                return
            }
            let trimmed = fullText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                self = .never
                return
            }
            if trimmed.rangeOfCharacter(from: .newlines) != nil {
                self = .always
                return
            }
            let naturalWidth = WorkbenchSelectableTextNSView.measuredSingleLineWidth(
                for: secondary,
                font: .systemFont(
                    ofSize: WorkbenchControlMetrics.redesignFontSizeBody,
                    weight: .regular
                )
            )
            self = .belowWidth(naturalWidth - 1.5)
        }

        func isExpandable(forContentWidth contentWidth: CGFloat) -> Bool {
            switch self {
            case .never:
                false
            case .always:
                true
            case .belowWidth(let threshold):
                contentWidth > 0 && contentWidth < threshold
            }
        }
    }

    let title: String
    let supportingContent: CoverSummarySupportingContent
    let progress: CoverSummaryProgress?
    let actionKind: CoverSummaryActionKind
    let isActionEnabled: Bool
    let action: () -> Void
    let secondaryAction: CoverSummarySecondaryAction?
    let moreMenuAnchor: MenuAnchorHandle?
    let isMoreMenuOpen: Bool
    let onToggleMoreMenu: (() -> Void)?
    let cover: Cover
    private let descriptionExpandability: DescriptionExpandability

    @Environment(\.workbenchAccessibility) private var workbenchAccessibility
    @Environment(\.interfaceLayerContext) private var interfaceLayerContext
    @State private var isDescriptionPopoverOpen = false
    @State private var languageRevision = 0
    @State private var actionHandlers = CoverSummaryActionHandlers()

    init(
        title: String,
        supportingContent: CoverSummarySupportingContent,
        progress: CoverSummaryProgress? = nil,
        actionKind: CoverSummaryActionKind,
        isActionEnabled: Bool,
        action: @escaping () -> Void,
        secondaryAction: CoverSummarySecondaryAction? = nil,
        moreMenuAnchor: MenuAnchorHandle? = nil,
        isMoreMenuOpen: Bool = false,
        onToggleMoreMenu: (() -> Void)? = nil,
        @ViewBuilder cover: @escaping () -> Cover
    ) {
        self.title = title
        self.supportingContent = supportingContent
        self.progress = progress
        self.actionKind = actionKind
        self.isActionEnabled = isActionEnabled
        self.action = action
        self.secondaryAction = secondaryAction
        self.moreMenuAnchor = moreMenuAnchor
        self.isMoreMenuOpen = isMoreMenuOpen
        self.onToggleMoreMenu = onToggleMoreMenu
        self.cover = cover()
        self.descriptionExpandability = DescriptionExpandability(
            supportingContent: supportingContent
        )
    }

    var body: some View {
        let _ = languageRevision
        let _ = syncActionHandlers()
        CoverSummaryCardHeightLayout {
            GeometryReader { proxy in
                let layout = CoverSummaryCardLayout.resolve(containerWidth: proxy.size.width)
                let resolvedForm = layout.form
                let resolvedExpandable = descriptionExpandability.isExpandable(
                    forContentWidth: layout.contentFrame.width
                )
                let popoverItem = resolvedDescriptionPopoverItem(
                    layout: layout,
                    isExpandable: resolvedExpandable
                )

                CoverSummaryCardPlacementLayout {
                    // One cover instance serves both forms. Keeping it out of any form
                    // branch preserves its view identity, so a width change reuses the
                    // already decoded image instead of rebuilding the cover and falling
                    // back to its placeholder for a few frames.
                    ZStack(alignment: .topLeading) {
                        cover
                            .environment(
                                \.hidesCoverPlaceholderIcon,
                                resolvedForm == .backdrop
                            )
                            .environment(
                                \.libraryCoverCornerRadius,
                                resolvedForm.coverRadius
                            )

                        if resolvedForm == .backdrop {
                            CoverSummaryBackdropScrim(
                                cornerRadius: CoverSummaryCardForm.backdrop.coverRadius
                            )
                        }
                    }
                    .allowsHitTesting(false)

                    CoverSummaryContentColumn(
                        title: title,
                        supportingContent: supportingContent,
                        progress: progress,
                        actionKind: actionKind,
                        isActionEnabled: isActionEnabled,
                        secondaryActionTitle: secondaryAction?.title,
                        secondaryActionIcon: secondaryAction?.icon,
                        hasMoreMenu: onToggleMoreMenu != nil,
                        moreMenuAnchor: moreMenuAnchor,
                        isMoreMenuOpen: isMoreMenuOpen,
                        form: resolvedForm,
                        canExpandDescription: resolvedExpandable,
                        isDescriptionPopoverOpen: isDescriptionPopoverOpen,
                        languageRevision: languageRevision,
                        actionHandlers: actionHandlers
                    )
                    .equatable()
                }
                .overlay {
                    CoverSummaryDescriptionPopoverHost(
                        popoverItem: popoverItem,
                        interfaceLayerContext: interfaceLayerContext,
                        actionHandlers: actionHandlers
                    )
                    .equatable()
                }
                .onChange(of: resolvedExpandable) { isExpandable in
                    if !isExpandable {
                        isDescriptionPopoverOpen = false
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: supportingContent) { _ in
            isDescriptionPopoverOpen = false
        }
        .onDisappear {
            isDescriptionPopoverOpen = false
        }
        .onReceive(NotificationCenter.default.publisher(for: .cueSeekerAppLanguageChanged)) { _ in
            languageRevision &+= 1
        }
    }

    private func syncActionHandlers() {
        actionHandlers.action = action
        actionHandlers.secondaryAction = secondaryAction?.action
        actionHandlers.onToggleMoreMenu = onToggleMoreMenu
        if case .metadata(_, _, .clickablePath(_, let pathAction)) = supportingContent {
            actionHandlers.onClickablePath = pathAction
        } else {
            actionHandlers.onClickablePath = nil
        }
        actionHandlers.onOpenDescriptionPopover = { trigger in
            openDescriptionPopover(trigger: trigger)
        }
        actionHandlers.onDismissDescriptionPopover = {
            isDescriptionPopoverOpen = false
        }
    }

    private func resolvedDescriptionPopoverItem(
        layout: CoverSummaryCardLayout,
        isExpandable: Bool
    ) -> CoverSummaryDescriptionPopoverItem? {
        guard isDescriptionPopoverOpen,
              isExpandable,
              let fullText = expandableDescriptionFullText
        else {
            return nil
        }
        return CoverSummaryDescriptionPopoverItem(
            fullText: fullText,
            form: layout.form,
            layout: CoverSummaryDescriptionPopoverLayout.resolve(
                contentFrame: layout.contentFrame,
                descriptionTopOffset: CoverSummaryCardLayout.secondaryMetadataTopOffset,
                descriptionText: fullText
            )
        )
    }

    private var expandableDescriptionFullText: String? {
        guard case .metadata(_, _, .expandableDescription(let fullText)) = supportingContent,
              !fullText.isEmpty
        else {
            return nil
        }
        return fullText
    }

    private func openDescriptionPopover(trigger: String) {
        let startedAt = DebugInteractionLatencyProbe.now()
        DebugInteractionLatencyProbe.markMenuTriggerContext(
            menuID: "cover_summary_description_popover",
            trigger: trigger,
            kind: "popover",
            startedAt: startedAt,
            measureMilliseconds: 0
        )
        _ = workbenchAccessibility?.clearMainFocus(keepTextInputFocus: false)
        isDescriptionPopoverOpen = true
    }
}

private struct CoverSummaryContentColumn: View, Equatable {
    let title: String
    let supportingContent: CoverSummarySupportingContent
    let progress: CoverSummaryProgress?
    let actionKind: CoverSummaryActionKind
    let isActionEnabled: Bool
    let secondaryActionTitle: String?
    let secondaryActionIcon: AppIcon?
    let hasMoreMenu: Bool
    let moreMenuAnchor: MenuAnchorHandle?
    let isMoreMenuOpen: Bool
    let form: CoverSummaryCardForm
    let canExpandDescription: Bool
    let isDescriptionPopoverOpen: Bool
    let languageRevision: Int
    let actionHandlers: CoverSummaryActionHandlers

    @State private var isSecondaryMetadataHovered = false

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.title == rhs.title
            && lhs.supportingContent == rhs.supportingContent
            && lhs.progress == rhs.progress
            && lhs.actionKind == rhs.actionKind
            && lhs.isActionEnabled == rhs.isActionEnabled
            && lhs.secondaryActionTitle == rhs.secondaryActionTitle
            && lhs.secondaryActionIcon == rhs.secondaryActionIcon
            && lhs.hasMoreMenu == rhs.hasMoreMenu
            && lhs.moreMenuAnchor === rhs.moreMenuAnchor
            && lhs.isMoreMenuOpen == rhs.isMoreMenuOpen
            && lhs.form == rhs.form
            && lhs.canExpandDescription == rhs.canExpandDescription
            && lhs.isDescriptionPopoverOpen == rhs.isDescriptionPopoverOpen
            && lhs.languageRevision == rhs.languageRevision
            && lhs.actionHandlers === rhs.actionHandlers
    }

    var body: some View {
        let _ = languageRevision
        let supportingColor = form.supportingColor
        VStack(alignment: .leading, spacing: 0) {
            VStack(
                alignment: .leading,
                spacing: WorkbenchControlMetrics.redesignCoverSummaryTitleMetaGap
            ) {
                WorkbenchSelectableText(
                    title,
                    fontSize: WorkbenchControlMetrics.redesignFontSizeCoverSummaryTitle,
                    weight: WorkbenchControlMetrics.redesignFontWeightCoverSummaryTitle,
                    color: form.titleColor,
                    lineLimit: 1,
                    truncationMode: .tail
                )

                supportingContentView(color: supportingColor)
            }

            // Both forms give the column the same height, so the action row
            // always sits at its bottom-leading corner.
            Spacer(minLength: 0)

            VStack(
                alignment: .leading,
                spacing: WorkbenchControlMetrics.redesignCoverSummaryProgressActionsGap
            ) {
                if let progress {
                    progressView(progress, textColor: supportingColor)
                }

                actionRow
            }
        }
        .onChange(of: canExpandDescription) { isExpandable in
            if !isExpandable {
                isSecondaryMetadataHovered = false
            }
        }
    }

    private func progressView(
        _ progress: CoverSummaryProgress,
        textColor: Color
    ) -> some View {
        let clampedFraction = min(1, max(0, progress.fraction))
        let trackWidth = WorkbenchControlMetrics.redesignCoverSummaryProgressWidth
        let trackHeight = WorkbenchControlMetrics.redesignCoverSummaryProgressTrackHeight

        return VStack(
            alignment: .leading,
            spacing: WorkbenchControlMetrics.redesignCoverSummaryProgressLabelGap
        ) {
            WorkbenchSelectableText(
                progress.labelText,
                fullCopyText: progress.fullCopyText,
                fontSize: WorkbenchControlMetrics.redesignFontSizeCaption,
                weight: .medium,
                monospacedDigits: true,
                color: textColor,
                lineLimit: 1,
                truncationMode: .tail
            )
            .frame(maxWidth: trackWidth, alignment: .leading)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(form.progressTrackColor)

                Capsule()
                    .fill(form.progressFillColor)
                    .frame(width: trackWidth * clampedFraction)
            }
            .frame(width: trackWidth, height: trackHeight)
        }
    }

    private var buttonVariant: WorkbenchButton.Variant {
        form == .backdrop ? .coverSummary : .neutral
    }

    private var actionRow: some View {
        HStack(spacing: WorkbenchControlMetrics.redesignSpacing4) {
            WorkbenchButton(
                title: actionKind.title,
                icon: .play,
                iconWeight: .fill,
                variant: form == .backdrop ? .coverSummary : .primary,
                accessibilityNodeID: "workbench.coverSummary.primary",
                action: { actionHandlers.action() }
            )
            .disabled(!isActionEnabled)
            .workbenchTooltip(
                scenarioID: "disabled.cover_summary.no_playable_content",
                isActive: !isActionEnabled,
                label: L("tooltip.disabled.cover_summary.no_playable_content")
            )

            if let secondaryActionTitle, let secondaryActionIcon {
                WorkbenchButton(
                    title: secondaryActionTitle,
                    icon: secondaryActionIcon,
                    variant: buttonVariant,
                    accessibilityNodeID: "workbench.coverSummary.secondary",
                    action: { actionHandlers.secondaryAction?() }
                )
            }

            if hasMoreMenu {
                WorkbenchButton(
                    icon: .dotsThree,
                    variant: buttonVariant,
                    isOpen: isMoreMenuOpen,
                    accessibilityNodeID: "workbench.coverSummary.more",
                    action: { actionHandlers.onToggleMoreMenu?() }
                )
                .background {
                    if let moreMenuAnchor {
                        MenuAnchorProbe(handle: moreMenuAnchor)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func supportingContentView(color: Color) -> some View {
        switch supportingContent {
        case .description(let description):
            supportingText(description, color: color, lineLimit: 2)
        case .metadata(let primary, let secondary, let secondaryInteraction):
            VStack(
                alignment: .leading,
                spacing: WorkbenchControlMetrics.redesignCoverSummaryMetaLinesGap
            ) {
                supportingText(primary, color: color, lineLimit: 1)
                secondarySupportingText(
                    secondary,
                    color: color,
                    interaction: secondaryInteraction
                )
            }
        }
    }

    @ViewBuilder
    private func secondarySupportingText(
        _ text: String,
        color: Color,
        interaction: CoverSummarySecondaryMetadataInteraction
    ) -> some View {
        switch interaction {
        case .none:
            supportingText(text, color: color, lineLimit: 1)

        case .clickablePath:
            WorkbenchSelectableText(
                text,
                fontSize: WorkbenchControlMetrics.redesignFontSizeBody,
                weight: .regular,
                color: color,
                lineLimit: 1,
                lineHeight: WorkbenchControlMetrics.redesignLineHeightCoverSummaryDescription,
                truncationMode: .tail,
                preferredPointerShape: .grab,
                showsUnderline: isSecondaryMetadataHovered,
                onTap: { actionHandlers.onClickablePath?() }
            )
            .workbenchControlAccessibility(
                nodeID: "workbench.coverSummary.path",
                cornerRadius: WorkbenchControlMetrics.redesignFieldRadius,
                isPlayerChrome: form == .backdrop,
                onActivate: {
                    actionHandlers.onClickablePath?()
                    return true
                }
            )
            .contentShape(Rectangle())
            .onPointerHover(showsHand: true) { isHovered in
                isSecondaryMetadataHovered = isHovered
            }
            .onDisappear {
                isSecondaryMetadataHovered = false
            }

        case .expandableDescription(let fullText):
            if canExpandDescription {
                WorkbenchSelectableText(
                    text,
                    fullCopyText: fullText,
                    fontSize: WorkbenchControlMetrics.redesignFontSizeBody,
                    weight: .regular,
                    color: color,
                    lineLimit: 1,
                    lineHeight: WorkbenchControlMetrics.redesignLineHeightCoverSummaryDescription,
                    truncationMode: .tail,
                    preferredPointerShape: .grab,
                    showsUnderline: isSecondaryMetadataHovered && !isDescriptionPopoverOpen,
                    onTap: {
                        isSecondaryMetadataHovered = false
                        actionHandlers.onOpenDescriptionPopover?("description_click")
                    }
                )
                .workbenchControlAccessibility(
                    nodeID: "workbench.coverSummary.description",
                    isEnabled: !isDescriptionPopoverOpen,
                    cornerRadius: WorkbenchControlMetrics.redesignFieldRadius,
                    isPlayerChrome: form == .backdrop,
                    onActivate: {
                        isSecondaryMetadataHovered = false
                        actionHandlers.onOpenDescriptionPopover?("accessibility_activate")
                        return true
                    }
                )
                .opacity(isDescriptionPopoverOpen ? 0 : 1)
                .contentShape(Rectangle())
                .onPointerHover(showsHand: true) { isHovered in
                    isSecondaryMetadataHovered = isHovered
                }
                .onDisappear {
                    isSecondaryMetadataHovered = false
                }
            } else {
                supportingText(text, color: color, lineLimit: 1)
            }
        }
    }

    private func supportingText(
        _ text: String,
        color: Color,
        lineLimit: Int
    ) -> some View {
        WorkbenchSelectableText(
            text,
            fontSize: WorkbenchControlMetrics.redesignFontSizeBody,
            weight: .regular,
            color: color,
            lineLimit: lineLimit,
            lineHeight: WorkbenchControlMetrics.redesignLineHeightCoverSummaryDescription,
            truncationMode: .tail
        )
    }
}

private struct CoverSummaryDescriptionPopoverHost: View, Equatable {
    private static let escapeKeyCode: UInt16 = 53

    let popoverItem: CoverSummaryDescriptionPopoverItem?
    let interfaceLayerContext: InterfaceLayerContext
    let actionHandlers: CoverSummaryActionHandlers

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.popoverItem == rhs.popoverItem
            && lhs.interfaceLayerContext == rhs.interfaceLayerContext
            && lhs.actionHandlers === rhs.actionHandlers
    }

    var body: some View {
        let binding = Binding<CoverSummaryDescriptionPopoverItem?>(
            get: { popoverItem },
            set: { next in
                if next == nil {
                    actionHandlers.onDismissDescriptionPopover?()
                }
            }
        )
        Color.clear
            .allowsHitTesting(false)
            .workbenchPopover(
                item: binding,
                configuration: { item in
                    WorkbenchPopoverConfiguration(
                        anchor: .hostFrame(item.layout.frame),
                        kind: .coverSummaryDescriptionPopover,
                        handleKey: { keyCode, _, _, dismiss in
                            if keyCode == Self.escapeKeyCode {
                                dismiss()
                                return true
                            }
                            return false
                        }
                    )
                },
                content: { item, _, _, _ in
                    CoverSummaryDescriptionDetailPopover(
                        fullText: item.fullText,
                        form: item.form,
                        textColor: item.form.supportingColor,
                        layout: item.layout,
                        interfaceLayerContext: interfaceLayerContext
                    )
                }
            )
    }
}

private struct CoverSummaryDescriptionPopoverItem: Identifiable, Equatable {
    let fullText: String
    let form: CoverSummaryCardForm
    let layout: CoverSummaryDescriptionPopoverLayout

    var id: Bool { true }
}

private struct CoverSummaryDescriptionDetailPopover: View {
    let fullText: String
    let form: CoverSummaryCardForm
    let textColor: Color
    let layout: CoverSummaryDescriptionPopoverLayout
    let interfaceLayerContext: InterfaceLayerContext

    private var popoverCornerRadius: CGFloat {
        WorkbenchControlMetrics.redesignCornerRadius
    }

    private var popoverShape: RoundedRectangle {
        RoundedRectangle(
            cornerRadius: popoverCornerRadius,
            style: .continuous
        )
    }

    private var scrollbarAppearanceMode: TableScrollbarAppearanceMode {
        switch form {
        case .split:
            .inherited
        case .backdrop:
            .playerChrome
        }
    }

    /// A menu surface belongs to the layer it freezes, so its own scrollbar and
    /// selectable text are only frozen when a higher layer covers that layer.
    private var popoverChildLayerContext: InterfaceLayerContext {
        InterfaceLayerContext(
            layer: interfaceLayerContext.layer,
            coveredLayers: interfaceLayerContext.coveredLayers,
            frozenLayers: interfaceLayerContext.coveredLayers
        )
    }

    var body: some View {
        WorkbenchScrollView(
            .vertical,
            scrollbarInset: TableScrollbarPrimitiveMetrics.inset,
            scrollbarAppearanceMode: scrollbarAppearanceMode
        ) {
            WorkbenchSelectableText(
                fullText,
                fontSize: WorkbenchControlMetrics.redesignFontSizeBody,
                weight: .regular,
                color: textColor,
                lineLimit: nil,
                lineHeight: WorkbenchControlMetrics.redesignLineHeightCoverSummaryDescription,
                alignment: .leading,
                isSelectable: true,
                preferredPointerShape: .iBeam,
                allowsMenuModalInteraction: true
            )
            .frame(
                width: layout.textWidth,
                height: layout.textHeight,
                alignment: .topLeading
            )
            .padding(
                .horizontal,
                WorkbenchControlMetrics.redesignCoverSummaryDescriptionPopoverPaddingX
            )
            .padding(
                .vertical,
                WorkbenchControlMetrics.redesignCoverSummaryDescriptionPopoverPaddingY
            )
        }
        .environment(\.interfaceLayerContext, popoverChildLayerContext)
        .frame(
            width: layout.frame.width,
            height: layout.frame.height,
            alignment: .topLeading
        )
        .clipShape(popoverShape)
        .background {
            popoverBackground
        }
        .overlay {
            popoverBorder
        }
    }

    @ViewBuilder
    private var popoverBackground: some View {
        switch form {
        case .split:
            popoverShape
                .fill(WorkbenchRedesignColors.bgPopover)
                .shadowToken(
                    WorkbenchRedesignColors.shadowPopover,
                    cornerRadius: popoverCornerRadius
                )
        case .backdrop:
            popoverShape
                .fill(WorkbenchRedesignColors.coverSummaryDescriptionPopoverBackdropBg)
                .shadow(
                    color: PlaybackTheme.overlayShadowColor,
                    radius: PlaybackTheme.overlayShadowRadius,
                    y: PlaybackTheme.overlayShadowYOffset
                )
        }
    }

    @ViewBuilder
    private var popoverBorder: some View {
        switch form {
        case .split:
            popoverShape
                .strokeBorder(
                    WorkbenchRedesignColors.borderControl,
                    lineWidth: WorkbenchControlMetrics.redesignControlBorderWidth
                )
        case .backdrop:
            popoverShape
                .strokeBorder(
                    WorkbenchRedesignColors.coverSummaryText.opacity(
                        WorkbenchControlMetrics.redesignCoverSummaryButtonBorderOpacity
                    ),
                    lineWidth: WorkbenchControlMetrics.redesignControlBorderWidth
                )
        }
    }
}

private struct CoverSummaryBackdropScrim: NSViewRepresentable {
    let cornerRadius: CGFloat

    func makeNSView(context _: Context) -> ScrimView {
        let view = ScrimView()
        view.update(cornerRadius: cornerRadius)
        return view
    }

    func updateNSView(_ nsView: ScrimView, context _: Context) {
        nsView.update(cornerRadius: cornerRadius)
    }

    final class ScrimView: NSView {
        private static let disabledActions: [String: CAAction] = [
            "bounds": NSNull(),
            "position": NSNull(),
            "frame": NSNull(),
            "colors": NSNull(),
            "locations": NSNull(),
            "cornerRadius": NSNull(),
        ]

        private let gradientLayer = CAGradientLayer()
        private var lastCornerRadius: CGFloat = -1
        private var lastEndLocation: CGFloat = -1

        override var isFlipped: Bool { true }
        override func hitTest(_: NSPoint) -> NSView? { nil }

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            layer?.masksToBounds = false
            gradientLayer.actions = Self.disabledActions
            gradientLayer.startPoint = CGPoint(x: 0, y: 0.5)
            gradientLayer.endPoint = CGPoint(x: 1, y: 0.5)
            gradientLayer.cornerCurve = .continuous
            gradientLayer.masksToBounds = true
            let base = WorkbenchRedesignColors.NS.coverSummaryScrim
            gradientLayer.colors = [
                base.withAlphaComponent(WorkbenchControlMetrics.redesignCoverSummaryScrimLeadingOpacity).cgColor,
                base.withAlphaComponent(WorkbenchControlMetrics.redesignCoverSummaryScrimStrongOpacity).cgColor,
                base.withAlphaComponent(WorkbenchControlMetrics.redesignCoverSummaryScrimMiddleOpacity).cgColor,
                base.withAlphaComponent(WorkbenchControlMetrics.redesignCoverSummaryScrimTrailingOpacity).cgColor,
                base.withAlphaComponent(0).cgColor,
                base.withAlphaComponent(0).cgColor,
            ]
            layer?.addSublayer(gradientLayer)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func layout() {
            super.layout()
            if gradientLayer.frame != bounds {
                gradientLayer.frame = bounds
            }
            updateScrimEndLocation(forWidth: bounds.width)
        }

        func update(cornerRadius: CGFloat) {
            if abs(lastCornerRadius - cornerRadius) > 0.001 {
                lastCornerRadius = cornerRadius
                gradientLayer.cornerRadius = cornerRadius
            }
            if bounds.width > 0 {
                updateScrimEndLocation(forWidth: bounds.width)
            }
        }

        private func updateScrimEndLocation(forWidth width: CGFloat) {
            let scrimEndLocation = CoverSummaryCardLayout.backdropScrimEndLocation(forWidth: width)
            if abs(lastEndLocation - scrimEndLocation) > 0.0001 {
                lastEndLocation = scrimEndLocation
                let baseEnd = WorkbenchControlMetrics.redesignCoverSummaryScrimTransparentLocation
                let locationScale = scrimEndLocation / baseEnd
                gradientLayer.locations = [
                    NSNumber(value: Double(WorkbenchControlMetrics.redesignCoverSummaryScrimLeadingLocation)),
                    NSNumber(value: Double(WorkbenchControlMetrics.redesignCoverSummaryScrimStrongLocation * locationScale)),
                    NSNumber(value: Double(WorkbenchControlMetrics.redesignCoverSummaryScrimMiddleLocation * locationScale)),
                    NSNumber(value: Double(WorkbenchControlMetrics.redesignCoverSummaryScrimTrailingLocation * locationScale)),
                    NSNumber(value: Double(scrimEndLocation)),
                    NSNumber(value: 1.0),
                ]
            }
        }
    }
}

/// Resolves the card height synchronously from the proposed width in one pass
/// so the inner `GeometryReader` always receives exact card bounds without
/// async width probing or second-pass layout bounces.
private struct CoverSummaryCardHeightLayout: Layout {
    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews _: Subviews,
        cache _: inout ()
    ) -> CGSize {
        let width = max(0, proposal.width ?? 0)
        return CGSize(
            width: width,
            height: CoverSummaryCardLayout.height(forCardWidth: width)
        )
    }

    func explicitAlignment(
        of _: HorizontalAlignment,
        in _: CGRect,
        proposal _: ProposedViewSize,
        subviews _: Subviews,
        cache _: inout ()
    ) -> CGFloat? {
        nil
    }

    func explicitAlignment(
        of _: VerticalAlignment,
        in _: CGRect,
        proposal _: ProposedViewSize,
        subviews _: Subviews,
        cache _: inout ()
    ) -> CGFloat? {
        nil
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal _: ProposedViewSize,
        subviews: Subviews,
        cache _: inout ()
    ) {
        let childProposal = ProposedViewSize(bounds.size)
        for subview in subviews {
            subview.place(
                at: bounds.origin,
                anchor: .topLeading,
                proposal: childProposal
            )
        }
    }
}

private struct CoverSummaryCardPlacementLayout: Layout {
    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews _: Subviews,
        cache _: inout ()
    ) -> CGSize {
        let width = max(0, proposal.width ?? 0)
        return CGSize(
            width: width,
            height: CoverSummaryCardLayout.height(forCardWidth: width)
        )
    }

    func explicitAlignment(
        of _: HorizontalAlignment,
        in _: CGRect,
        proposal _: ProposedViewSize,
        subviews _: Subviews,
        cache _: inout ()
    ) -> CGFloat? {
        nil
    }

    func explicitAlignment(
        of _: VerticalAlignment,
        in _: CGRect,
        proposal _: ProposedViewSize,
        subviews _: Subviews,
        cache _: inout ()
    ) -> CGFloat? {
        nil
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal _: ProposedViewSize,
        subviews: Subviews,
        cache _: inout ()
    ) {
        guard bounds.width > 1 else { return }
        let layout = CoverSummaryCardLayout.resolve(containerWidth: bounds.width)
        if subviews.indices.contains(0) {
            subviews[0].place(
                at: CGPoint(
                    x: bounds.minX + layout.coverFrame.minX,
                    y: bounds.minY + layout.coverFrame.minY
                ),
                anchor: .topLeading,
                proposal: ProposedViewSize(layout.coverFrame.size)
            )
        }
        if subviews.indices.contains(1) {
            subviews[1].place(
                at: CGPoint(
                    x: bounds.minX + layout.contentFrame.minX,
                    y: bounds.minY + layout.contentFrame.minY
                ),
                anchor: .topLeading,
                proposal: ProposedViewSize(layout.contentFrame.size)
            )
        }
    }
}
