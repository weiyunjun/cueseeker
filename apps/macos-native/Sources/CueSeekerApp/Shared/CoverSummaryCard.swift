import AppKit
import SwiftUI

enum CoverSummarySecondaryMetadataInteraction: Equatable {
    case none
    case staticPath
    case clickablePath(id: String, action: () -> Void)
    case expandableDescription(fullText: String)

    static func == (
        lhs: CoverSummarySecondaryMetadataInteraction,
        rhs: CoverSummarySecondaryMetadataInteraction
    ) -> Bool {
        switch (lhs, rhs) {
        case (.none, .none), (.staticPath, .staticPath):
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
        secondary: String?,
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
    let title: String?
    let icon: AppIcon
    let tooltipScenarioID: String?
    let tooltipLabel: String?
    let action: () -> Void

    init(
        title: String? = nil,
        icon: AppIcon,
        tooltipScenarioID: String? = nil,
        tooltipLabel: String? = nil,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.icon = icon
        self.tooltipScenarioID = tooltipScenarioID
        self.tooltipLabel = tooltipLabel
        self.action = action
    }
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

    static let secondaryMetadataTopOffset: CGFloat =
        WorkbenchControlMetrics.redesignLineHeightCoverSummaryTitle
            + WorkbenchControlMetrics.redesignCoverSummaryTitleMetaGap
            + WorkbenchControlMetrics.redesignLineHeightCoverSummaryDescription
            + WorkbenchControlMetrics.redesignCoverSummaryMetaLinesGap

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
    static let titleFont = NSFont.systemFont(
        ofSize: WorkbenchControlMetrics.redesignFontSizeCoverSummaryTitle,
        weight: .bold
    )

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
        ),
        lineHeight: CGFloat? = WorkbenchControlMetrics.redesignLineHeightCoverSummaryDescription
    ) -> CoverSummaryDescriptionPopoverLayout {
        let paddingX = WorkbenchControlMetrics.redesignCoverSummaryDescriptionPopoverPaddingX
        let paddingY = WorkbenchControlMetrics.redesignCoverSummaryDescriptionPopoverPaddingY
        let clampedTop = min(max(0, descriptionTopOffset), contentFrame.height)
        // C-07.1 Scrollbar is Overlay (Reserved Gutter: None), so the text wrapping
        // width is always the full contentFrame.width.
        let textWidth = max(0, contentFrame.width)
        let popoverWidth = textWidth + paddingX * 2
        // The container expands outward by paddingY (8px) above the first line of text
        // and caps its bottom outer edge at contentFrame.maxY (Action Row bottom edge).
        let maxHeight = max(0, (contentFrame.height - clampedTop) + paddingY)
        let minimumLineHeight = lineHeight ?? ceil(NSLayoutManager().defaultLineHeight(for: font))
        let naturalTextHeight = max(
            minimumLineHeight,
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

    static func requiresScrollToTop(
        detailTopPadding: CGFloat = WorkbenchControlMetrics.redesignCoverSummaryDetailTopPadding,
        popoverMinY: CGFloat,
        summaryShiftY: CGFloat
    ) -> Bool {
        summaryShiftY > 0.5 && (detailTopPadding + popoverMinY - summaryShiftY) < 0
    }
}

struct CoverSummaryCard<Cover: View>: View {
    private enum DescriptionExpandability {
        case never
        case always
        case belowWidth(CGFloat)

        init(supportingContent: CoverSummarySupportingContent) {
            guard case .metadata(_, let secondary?, .expandableDescription(let fullText)) = supportingContent else {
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
    private let instanceID = UUID()
    private let titleNaturalWidth: CGFloat?
    private let descriptionExpandability: DescriptionExpandability

    @Environment(\.workbenchAccessibility) private var workbenchAccessibility
    @Environment(\.interfaceLayerContext) private var interfaceLayerContext
    @Environment(\.workbenchPageChromeRole) private var pageChromeRole
    @Environment(\.workbenchPageScrollbar) private var pageScrollbar
    @State private var activeDetailPopover: CoverSummaryDetailPopoverKind?
    @State private var languageRevision = 0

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
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            self.titleNaturalWidth = nil
        } else {
            self.titleNaturalWidth = WorkbenchSelectableTextNSView.measuredSingleLineNaturalWidth(
                for: title,
                font: CoverSummaryDescriptionPopoverLayout.titleFont
            )
        }
        self.descriptionExpandability = DescriptionExpandability(
            supportingContent: supportingContent
        )
    }

    var body: some View {
        let _ = languageRevision
        CoverSummaryCardHeightLayout {
            GeometryReader { proxy in
                let layout = CoverSummaryCardLayout.resolve(containerWidth: proxy.size.width)
                let resolvedForm = layout.form
                let resolvedTitleExpandable = titleNaturalWidth.map {
                    layout.contentFrame.width > 0 && layout.contentFrame.width < $0 - 0.01
                } ?? false
                let resolvedDescriptionExpandable = descriptionExpandability.isExpandable(
                    forContentWidth: layout.contentFrame.width
                )
                let popoverItem = resolvedDetailPopoverItem(
                    layout: layout,
                    canExpandTitle: resolvedTitleExpandable,
                    canExpandDescription: resolvedDescriptionExpandable
                )
                let renderKey = CoverSummaryRenderKey(
                    instanceID: instanceID,
                    title: title,
                    supportingContent: supportingContent,
                    progress: progress,
                    actionKind: actionKind,
                    isActionEnabled: isActionEnabled,
                    secondaryActionTitle: secondaryAction?.title,
                    secondaryActionIcon: secondaryAction?.icon,
                    secondaryActionTooltipScenarioID: secondaryAction?.tooltipScenarioID,
                    secondaryActionTooltipLabel: secondaryAction?.tooltipLabel,
                    hasMoreMenu: onToggleMoreMenu != nil,
                    moreMenuAnchorID: moreMenuAnchor.map(ObjectIdentifier.init),
                    isMoreMenuOpen: isMoreMenuOpen,
                    form: resolvedForm,
                    canExpandTitle: resolvedTitleExpandable,
                    canExpandDescription: resolvedDescriptionExpandable,
                    popoverItem: popoverItem,
                    languageRevision: languageRevision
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
                        renderKey: renderKey,
                        moreMenuAnchor: moreMenuAnchor,
                        action: action,
                        secondaryAction: secondaryAction?.action,
                        onToggleMoreMenu: onToggleMoreMenu,
                        onOpenDetailPopover: { kind, trigger in
                            openDetailPopover(kind, trigger: trigger, layout: layout)
                        }
                    )
                    .equatable()
                }
                .workbenchPopover(
                    item: Binding(
                        get: { popoverItem },
                        set: { if $0 == nil { activeDetailPopover = nil } }
                    ),
                    configuration: { item in
                        WorkbenchPopoverConfiguration(
                            anchor: .hostFrame(item.layout.frame),
                            kind: .coverSummaryDescriptionPopover,
                            handleKey: { keyCode, modifierFlags, isRepeat, _, dismiss in
                                if keyCode == CoverSummaryDetailPopoverItem.escapeKeyCode,
                                   PlaybackShortcutKey.normalizedModifiers(modifierFlags).isEmpty
                                {
                                    if !isRepeat {
                                        dismiss()
                                    }
                                    return true
                                }
                                return false
                            }
                        )
                    },
                    content: { item, _, _, _ in
                        CoverSummaryDetailPopover(
                            kind: item.kind,
                            fullText: item.fullText,
                            form: item.form,
                            layout: item.layout,
                            interfaceLayerContext: interfaceLayerContext
                        )
                    }
                )
                .onChange(of: resolvedTitleExpandable) { isExpandable in
                    if !isExpandable, activeDetailPopover == .title {
                        activeDetailPopover = nil
                    }
                }
                .onChange(of: resolvedDescriptionExpandable) { isExpandable in
                    if !isExpandable, activeDetailPopover == .description {
                        activeDetailPopover = nil
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: title) { _ in
            if activeDetailPopover == .title {
                activeDetailPopover = nil
            }
        }
        .onChange(of: supportingContent) { _ in
            if activeDetailPopover == .description {
                activeDetailPopover = nil
            }
        }
        .onDisappear {
            activeDetailPopover = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: .cueSeekerAppLanguageChanged)) { _ in
            languageRevision &+= 1
        }
    }

    private func resolvedDetailPopoverItem(
        layout: CoverSummaryCardLayout,
        canExpandTitle: Bool,
        canExpandDescription: Bool
    ) -> CoverSummaryDetailPopoverItem? {
        guard let activeDetailPopover else {
            return nil
        }
        switch activeDetailPopover {
        case .title:
            guard canExpandTitle, !title.isEmpty else {
                return nil
            }
            return CoverSummaryDetailPopoverItem(
                kind: .title,
                fullText: title,
                form: layout.form,
                layout: CoverSummaryDescriptionPopoverLayout.resolve(
                    contentFrame: layout.contentFrame,
                    descriptionTopOffset: 0,
                    descriptionText: title,
                    font: CoverSummaryDescriptionPopoverLayout.titleFont,
                    lineHeight: WorkbenchControlMetrics.redesignLineHeightCoverSummaryTitle
                )
            )
        case .description:
            guard canExpandDescription,
                  case .metadata(_, _, .expandableDescription(let fullText)) = supportingContent,
                  !fullText.isEmpty
            else {
                return nil
            }
            return CoverSummaryDetailPopoverItem(
                kind: .description,
                fullText: fullText,
                form: layout.form,
                layout: CoverSummaryDescriptionPopoverLayout.resolve(
                    contentFrame: layout.contentFrame,
                    descriptionTopOffset: CoverSummaryCardLayout.secondaryMetadataTopOffset,
                    descriptionText: fullText
                )
            )
        }
    }

    private func openDetailPopover(
        _ kind: CoverSummaryDetailPopoverKind,
        trigger: String,
        layout: CoverSummaryCardLayout
    ) {
        if pageChromeRole == .scrollableSummary,
           let pageScrollbar
        {
            let topOffset: CGFloat = kind == .title ? 0 : CoverSummaryCardLayout.secondaryMetadataTopOffset
            let popoverMinY = layout.contentFrame.minY
                + topOffset
                - WorkbenchControlMetrics.redesignCoverSummaryDescriptionPopoverPaddingY
            let summaryShiftY = pageScrollbar.detailChromeScrollState.motion.visualSummaryShiftY
            if CoverSummaryDescriptionPopoverLayout.requiresScrollToTop(
                popoverMinY: popoverMinY,
                summaryShiftY: summaryShiftY
            ) {
                pageScrollbar.scrollToTop()
            }
        }
        let startedAt = DebugInteractionLatencyProbe.now()
        DebugInteractionLatencyProbe.markMenuTriggerContext(
            menuID: kind == .title
                ? "cover_summary_title_popover"
                : "cover_summary_description_popover",
            trigger: trigger,
            kind: "popover",
            startedAt: startedAt,
            measureMilliseconds: 0
        )
        _ = workbenchAccessibility?.clearMainFocus(keepTextInputFocus: false)
        activeDetailPopover = kind
    }
}

private enum CoverSummaryDetailPopoverKind: Hashable {
    case title
    case description
}

private struct CoverSummaryRenderKey: Equatable {
    let instanceID: UUID
    let title: String
    let supportingContent: CoverSummarySupportingContent
    let progress: CoverSummaryProgress?
    let actionKind: CoverSummaryActionKind
    let isActionEnabled: Bool
    let secondaryActionTitle: String?
    let secondaryActionIcon: AppIcon?
    let secondaryActionTooltipScenarioID: String?
    let secondaryActionTooltipLabel: String?
    let hasMoreMenu: Bool
    let moreMenuAnchorID: ObjectIdentifier?
    let isMoreMenuOpen: Bool
    let form: CoverSummaryCardForm
    let canExpandTitle: Bool
    let canExpandDescription: Bool
    let popoverItem: CoverSummaryDetailPopoverItem?
    let languageRevision: Int
}

private struct CoverSummaryContentColumn: View, Equatable {
    let renderKey: CoverSummaryRenderKey
    let moreMenuAnchor: MenuAnchorHandle?
    let action: () -> Void
    let secondaryAction: (() -> Void)?
    let onToggleMoreMenu: (() -> Void)?
    let onOpenDetailPopover: (CoverSummaryDetailPopoverKind, String) -> Void

    @State private var isTitleHovered = false
    @State private var isSecondaryMetadataHovered = false

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.renderKey == rhs.renderKey
    }

    var body: some View {
        let _ = renderKey.languageRevision
        let supportingColor = renderKey.form.supportingColor
        VStack(alignment: .leading, spacing: 0) {
            VStack(
                alignment: .leading,
                spacing: WorkbenchControlMetrics.redesignCoverSummaryTitleMetaGap
            ) {
                titleView

                supportingContentView(color: supportingColor)
            }

            // Both forms give the column the same height, so the action row
            // always sits at its bottom-leading corner.
            Spacer(minLength: 0)

            VStack(
                alignment: .leading,
                spacing: WorkbenchControlMetrics.redesignCoverSummaryProgressActionsGap
            ) {
                if let progress = renderKey.progress {
                    progressView(progress, textColor: supportingColor)
                }

                actionRow
            }
        }
        .onChange(of: renderKey.canExpandTitle) { isExpandable in
            if !isExpandable {
                isTitleHovered = false
            }
        }
        .onChange(of: renderKey.canExpandDescription) { isExpandable in
            if !isExpandable {
                isSecondaryMetadataHovered = false
            }
        }
    }

    @ViewBuilder
    private var titleView: some View {
        if renderKey.canExpandTitle {
            let isPopoverOpen = renderKey.popoverItem?.kind == .title
            WorkbenchSelectableText(
                renderKey.title,
                fullCopyText: renderKey.title,
                fontSize: WorkbenchControlMetrics.redesignFontSizeCoverSummaryTitle,
                weight: WorkbenchControlMetrics.redesignFontWeightCoverSummaryTitle,
                color: renderKey.form.titleColor,
                lineLimit: 1,
                lineHeight: WorkbenchControlMetrics.redesignLineHeightCoverSummaryTitle,
                truncationMode: .tail,
                preferredPointerShape: .grab,
                showsUnderline: isTitleHovered && !isPopoverOpen,
                onTap: {
                    isTitleHovered = false
                    onOpenDetailPopover(.title, "title_click")
                }
            )
            .workbenchControlAccessibility(
                nodeID: "workbench.coverSummary.title",
                isEnabled: !isPopoverOpen,
                cornerRadius: WorkbenchControlMetrics.redesignFieldRadius,
                isPlayerChrome: renderKey.form == .backdrop,
                onActivate: {
                    isTitleHovered = false
                    onOpenDetailPopover(.title, "accessibility_activate")
                    return true
                }
            )
            .opacity(isPopoverOpen ? 0 : 1)
            .contentShape(Rectangle())
            .onPointerHover(showsHand: true) { isHovered in
                isTitleHovered = isHovered
            }
            .onDisappear {
                isTitleHovered = false
            }
        } else {
            WorkbenchSelectableText(
                renderKey.title,
                fontSize: WorkbenchControlMetrics.redesignFontSizeCoverSummaryTitle,
                weight: WorkbenchControlMetrics.redesignFontWeightCoverSummaryTitle,
                color: renderKey.form.titleColor,
                lineLimit: 1,
                lineHeight: WorkbenchControlMetrics.redesignLineHeightCoverSummaryTitle,
                truncationMode: .tail
            )
        }
    }

    private func progressView(
        _ progress: CoverSummaryProgress,
        textColor: Color
    ) -> some View {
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
                truncationMode: .tail,
                truncationTooltipScenarioID: "truncated.cover_summary.progress"
            )
            .frame(maxWidth: trackWidth, alignment: .leading)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(renderKey.form.progressTrackColor)

                Capsule()
                    .fill(renderKey.form.progressFillColor)
                    .frame(width: trackWidth * progress.fraction)
            }
            .frame(width: trackWidth, height: trackHeight)
        }
    }

    private var actionRow: some View {
        let buttonVariant: WorkbenchButton.Variant = renderKey.form == .backdrop ? .coverSummary : .neutral
        return HStack(spacing: WorkbenchControlMetrics.redesignSpacing4) {
            WorkbenchButton(
                title: renderKey.actionKind.title,
                icon: .play,
                iconWeight: .fill,
                variant: renderKey.form == .backdrop ? .coverSummary : .primary,
                accessibilityNodeID: "workbench.coverSummary.primary",
                action: action
            )
            .disabled(!renderKey.isActionEnabled)
            .workbenchTooltip(
                scenarioID: "disabled.cover_summary.no_playable_content",
                isActive: !renderKey.isActionEnabled,
                label: L("tooltip.disabled.cover_summary.no_playable_content")
            )

            if let secondaryActionIcon = renderKey.secondaryActionIcon {
                let button = WorkbenchButton(
                    title: renderKey.secondaryActionTitle,
                    icon: secondaryActionIcon,
                    variant: buttonVariant,
                    accessibilityNodeID: "workbench.coverSummary.secondary",
                    action: { secondaryAction?() }
                )
                if let tooltipScenarioID = renderKey.secondaryActionTooltipScenarioID,
                   let tooltipLabel = renderKey.secondaryActionTooltipLabel
                {
                    button
                        .workbenchTooltip(
                            scenarioID: tooltipScenarioID,
                            label: tooltipLabel
                        )
                        .accessibilityLabel(tooltipLabel)
                } else {
                    button
                }
            }

            if renderKey.hasMoreMenu {
                WorkbenchButton(
                    icon: .dotsThree,
                    variant: buttonVariant,
                    isOpen: renderKey.isMoreMenuOpen,
                    accessibilityNodeID: "workbench.coverSummary.more",
                    action: { onToggleMoreMenu?() }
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
        switch renderKey.supportingContent {
        case .description(let description):
            supportingText(description, color: color, lineLimit: 2)
        case .metadata(let primary, let secondary, let secondaryInteraction):
            VStack(
                alignment: .leading,
                spacing: WorkbenchControlMetrics.redesignCoverSummaryMetaLinesGap
            ) {
                supportingText(
                    primary,
                    color: color,
                    lineLimit: 1,
                    truncationTooltipScenarioID: "truncated.cover_summary.primary_metadata"
                )
                if let secondary, !secondary.isEmpty {
                    secondarySupportingText(
                        secondary,
                        color: color,
                        interaction: secondaryInteraction
                    )
                }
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

        case .staticPath:
            supportingText(
                text,
                color: color,
                lineLimit: 1,
                truncationTooltipScenarioID: "truncated.cover_summary.path"
            )

        case .clickablePath(_, let pathAction):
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
                onTap: pathAction,
                truncationTooltipScenarioID: "truncated.cover_summary.path"
            )
            .workbenchControlAccessibility(
                nodeID: "workbench.coverSummary.path",
                cornerRadius: WorkbenchControlMetrics.redesignFieldRadius,
                isPlayerChrome: renderKey.form == .backdrop,
                onActivate: {
                    pathAction()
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
            if renderKey.canExpandDescription {
                let isPopoverOpen = renderKey.popoverItem?.kind == .description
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
                    showsUnderline: isSecondaryMetadataHovered && !isPopoverOpen,
                    onTap: {
                        isSecondaryMetadataHovered = false
                        onOpenDetailPopover(.description, "description_click")
                    }
                )
                .workbenchControlAccessibility(
                    nodeID: "workbench.coverSummary.description",
                    isEnabled: !isPopoverOpen,
                    cornerRadius: WorkbenchControlMetrics.redesignFieldRadius,
                    isPlayerChrome: renderKey.form == .backdrop,
                    onActivate: {
                        isSecondaryMetadataHovered = false
                        onOpenDetailPopover(.description, "accessibility_activate")
                        return true
                    }
                )
                .opacity(isPopoverOpen ? 0 : 1)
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
        lineLimit: Int,
        truncationTooltipScenarioID: String? = nil
    ) -> some View {
        WorkbenchSelectableText(
            text,
            fontSize: WorkbenchControlMetrics.redesignFontSizeBody,
            weight: .regular,
            color: color,
            lineLimit: lineLimit,
            lineHeight: WorkbenchControlMetrics.redesignLineHeightCoverSummaryDescription,
            truncationMode: .tail,
            truncationTooltipScenarioID: truncationTooltipScenarioID
        )
    }
}

private struct CoverSummaryDetailPopoverItem: Identifiable, Equatable {
    static let escapeKeyCode: UInt16 = 53

    let kind: CoverSummaryDetailPopoverKind
    let fullText: String
    let form: CoverSummaryCardForm
    let layout: CoverSummaryDescriptionPopoverLayout

    var id: CoverSummaryDetailPopoverKind { kind }
}

private struct CoverSummaryDetailPopover: View {
    let kind: CoverSummaryDetailPopoverKind
    let fullText: String
    let form: CoverSummaryCardForm
    let layout: CoverSummaryDescriptionPopoverLayout
    let interfaceLayerContext: InterfaceLayerContext

    var body: some View {
        let radius = WorkbenchControlMetrics.redesignCornerRadius
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let isTitle = kind == .title
        WorkbenchScrollView(
            .vertical,
            scrollbarInset: TableScrollbarPrimitiveMetrics.inset,
            scrollbarAppearanceMode: form == .backdrop ? .playerChrome : .inherited
        ) {
            WorkbenchSelectableText(
                fullText,
                fontSize: isTitle
                    ? WorkbenchControlMetrics.redesignFontSizeCoverSummaryTitle
                    : WorkbenchControlMetrics.redesignFontSizeBody,
                weight: isTitle
                    ? WorkbenchControlMetrics.redesignFontWeightCoverSummaryTitle
                    : .regular,
                color: isTitle ? form.titleColor : form.supportingColor,
                lineLimit: nil,
                lineHeight: isTitle
                    ? WorkbenchControlMetrics.redesignLineHeightCoverSummaryTitle
                    : WorkbenchControlMetrics.redesignLineHeightCoverSummaryDescription,
                alignment: .leading,
                isSelectable: true,
                preferredPointerShape: .iBeam,
                allowsMenuModalInteraction: true
            )
            .frame(width: layout.textWidth, height: layout.textHeight, alignment: .topLeading)
            .padding(.horizontal, WorkbenchControlMetrics.redesignCoverSummaryDescriptionPopoverPaddingX)
            .padding(.vertical, WorkbenchControlMetrics.redesignCoverSummaryDescriptionPopoverPaddingY)
        }
        // A menu surface belongs to the layer it freezes, so its own scrollbar and
        // selectable text are only frozen when a higher layer covers that layer.
        .environment(
            \.interfaceLayerContext,
            InterfaceLayerContext(
                layer: interfaceLayerContext.layer,
                coveredLayers: interfaceLayerContext.coveredLayers,
                frozenLayers: interfaceLayerContext.coveredLayers
            )
        )
        .frame(width: layout.frame.width, height: layout.frame.height, alignment: .topLeading)
        .clipShape(shape)
        .background {
            switch form {
            case .split:
                shape
                    .fill(WorkbenchRedesignColors.bgPopover)
                    .shadowToken(WorkbenchRedesignColors.shadowPopover, cornerRadius: radius)
            case .backdrop:
                shape
                    .fill(WorkbenchRedesignColors.coverSummaryDescriptionPopoverBackdropBg)
                    .shadow(
                        color: PlaybackTheme.overlayShadowColor,
                        radius: PlaybackTheme.overlayShadowRadius,
                        y: PlaybackTheme.overlayShadowYOffset
                    )
            }
        }
        .overlay {
            shape.strokeBorder(
                form == .split
                    ? WorkbenchRedesignColors.borderControl
                    : WorkbenchRedesignColors.coverSummaryText.opacity(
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
