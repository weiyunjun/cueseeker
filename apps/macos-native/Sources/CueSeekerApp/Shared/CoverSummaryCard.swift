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

    static func height(for form: CoverSummaryCardForm) -> CGFloat {
        switch form {
        case .split:
            WorkbenchControlMetrics.redesignCoverSummarySplitCoverHeight
        case .backdrop:
            WorkbenchControlMetrics.redesignCoverSummaryBackdropHeight
        }
    }

    static func resolve(containerWidth: CGFloat) -> CoverSummaryCardLayout {
        let width = max(0, containerWidth)
        return width >= WorkbenchControlMetrics.redesignCoverSummarySplitMinimumWidth
            ? splitLayout(width: width)
            : backdropLayout(width: width)
    }

    static func resolve(
        containerWidth: CGFloat,
        form: CoverSummaryCardForm
    ) -> CoverSummaryCardLayout {
        let width = max(0, containerWidth)
        return form == .split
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

@MainActor
private final class CoverSummaryResponsiveState: ObservableObject {
    var latestWidth: CGFloat = 0
    @Published private(set) var formOverride: CoverSummaryCardForm?
    @Published private(set) var expandableOverride: Bool?
    @Published private(set) var openPopoverWidth: CGFloat = 0
    private var pendingPublish = false
    private var stagedForm: CoverSummaryCardForm?
    private var stagedExpandable: Bool?
    private var stagedPopoverWidth: CGFloat = 0

    static func isExpandable(
        supportingContent: CoverSummarySupportingContent,
        contentWidth: CGFloat
    ) -> Bool {
        guard case .metadata(_, let secondary, .expandableDescription(let fullText)) = supportingContent else {
            return false
        }
        return CoverSummaryDescriptionPopoverLayout.isDescriptionExpandable(
            singleLineText: secondary,
            fullText: fullText,
            availableWidth: contentWidth
        )
    }

    func updateFromLayout(
        width: CGFloat,
        supportingContent: CoverSummarySupportingContent,
        isPopoverOpen: Bool,
        currentForm: CoverSummaryCardForm,
        currentExpandable: Bool
    ) {
        guard width > 0 else { return }
        latestWidth = width
        let layout = CoverSummaryCardLayout.resolve(containerWidth: width)
        let nextForm = layout.form
        let nextExpandable = Self.isExpandable(
            supportingContent: supportingContent,
            contentWidth: layout.contentFrame.width
        )
        let formChanged = (formOverride ?? currentForm) != nextForm
        let expandableChanged = (expandableOverride ?? currentExpandable) != nextExpandable
        let popoverChanged = isPopoverOpen && abs(openPopoverWidth - width) > 0.5
        guard formChanged || expandableChanged || popoverChanged else { return }

        stagedForm = nextForm
        stagedExpandable = nextExpandable
        stagedPopoverWidth = isPopoverOpen ? width : openPopoverWidth
        guard !pendingPublish else { return }
        pendingPublish = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.pendingPublish = false
            if let nextForm = self.stagedForm, self.formOverride != nextForm {
                self.formOverride = nextForm
            }
            if let nextExpandable = self.stagedExpandable, self.expandableOverride != nextExpandable {
                self.expandableOverride = nextExpandable
            }
            if abs(self.openPopoverWidth - self.stagedPopoverWidth) > 0.5 {
                self.openPopoverWidth = self.stagedPopoverWidth
            }
        }
    }
}

private struct CoverSummaryWidthProbe: NSViewRepresentable {
    let state: CoverSummaryResponsiveState
    let supportingContent: CoverSummarySupportingContent
    let isPopoverOpen: Bool
    let currentForm: CoverSummaryCardForm
    let currentExpandable: Bool

    func makeNSView(context _: Context) -> ProbeView {
        let view = ProbeView()
        apply(to: view)
        return view
    }

    func updateNSView(_ nsView: ProbeView, context _: Context) {
        apply(to: nsView)
    }

    private func apply(to view: ProbeView) {
        view.onWidthChanged = { [weak state] width in
            state?.updateFromLayout(
                width: width,
                supportingContent: supportingContent,
                isPopoverOpen: isPopoverOpen,
                currentForm: currentForm,
                currentExpandable: currentExpandable
            )
        }
        if view.bounds.width > 0 {
            view.onWidthChanged?(view.bounds.width)
        }
    }

    final class ProbeView: NSView {
        var onWidthChanged: ((CGFloat) -> Void)?

        override var isFlipped: Bool { true }
        override func hitTest(_: NSPoint) -> NSView? { nil }

        override func setFrameSize(_ newSize: NSSize) {
            let oldWidth = frame.size.width
            super.setFrameSize(newSize)
            if abs(oldWidth - newSize.width) > 0.1 {
                onWidthChanged?(newSize.width)
            }
        }
    }
}

struct CoverSummaryCard<Cover: View>: View {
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
    let cover: () -> Cover

    private static var escapeKeyCode: UInt16 { 53 }

    @Environment(\.workbenchAccessibility) private var workbenchAccessibility
    @Environment(\.interfaceLayers) private var interfaceLayers
    @Environment(\.interfaceLayerContext) private var interfaceLayerContext
    @Environment(\.isWorkbenchSidebarVisible) private var isWorkbenchSidebarVisible
    @StateObject private var responsiveState = CoverSummaryResponsiveState()
    @State private var isDescriptionPopoverOpen = false
    @State private var isSecondaryMetadataHovered = false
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
        self.cover = cover
    }

    private var windowDerivedCardWidth: CGFloat {
        guard let window = interfaceLayers?.window else {
            return WorkbenchControlMetrics.redesignCoverSummarySplitMinimumWidth
        }
        let windowWidth = window.contentView?.bounds.width ?? window.frame.width
        let sidebarWidth = isWorkbenchSidebarVisible ? AppShellLayout.sidebarWidth : 0
        return max(
            0,
            windowWidth
                - sidebarWidth
                - WorkbenchControlMetrics.redesignWorkbenchPageHorizontalPadding
                - WorkbenchControlMetrics.redesignWorkbenchPageTrailingPadding
        )
    }

    private var fallbackCardWidth: CGFloat {
        if responsiveState.latestWidth > 0 {
            return responsiveState.latestWidth
        }
        return windowDerivedCardWidth
    }

    var body: some View {
        let _ = languageRevision
        let initialLayout = CoverSummaryCardLayout.resolve(containerWidth: fallbackCardWidth)
        let resolvedForm = responsiveState.formOverride ?? initialLayout.form
        let resolvedExpandable = responsiveState.expandableOverride
            ?? CoverSummaryResponsiveState.isExpandable(
                supportingContent: supportingContent,
                contentWidth: initialLayout.contentFrame.width
            )
        let descriptionPopoverBinding = Binding<CoverSummaryDescriptionPopoverItem?>(
            get: {
                guard isDescriptionPopoverOpen,
                      let fullText = expandableDescriptionFullText
                else {
                    return nil
                }
                let activeWidth = responsiveState.openPopoverWidth > 0
                    ? responsiveState.openPopoverWidth
                    : fallbackCardWidth
                let activeLayout = CoverSummaryCardLayout.resolve(containerWidth: activeWidth)
                return CoverSummaryDescriptionPopoverItem(
                    fullText: fullText,
                    form: activeLayout.form,
                    layout: CoverSummaryDescriptionPopoverLayout.resolve(
                        contentFrame: activeLayout.contentFrame,
                        descriptionTopOffset: CoverSummaryCardLayout.secondaryMetadataTopOffset,
                        descriptionText: fullText
                    )
                )
            },
            set: { next in
                if next == nil {
                    isDescriptionPopoverOpen = false
                }
            }
        )

        CoverSummaryCardSizingLayout(form: resolvedForm) {
            // One cover instance serves both forms. Keeping it out of any form
            // branch preserves its view identity, so a width change reuses the
            // already decoded image instead of rebuilding the cover and falling
            // back to its placeholder for a few frames.
            ZStack(alignment: .topLeading) {
                cover()
                    .environment(
                        \.hidesCoverPlaceholderIcon,
                        resolvedForm == .backdrop
                    )
                    .environment(
                        \.libraryCoverCornerRadius,
                        coverRadius(for: resolvedForm)
                    )

                if resolvedForm == .backdrop {
                    CoverSummaryBackdropScrim(
                        cornerRadius: coverRadius(for: .backdrop)
                    )
                    .transaction { $0.animation = nil }
                }
            }
            .allowsHitTesting(false)

            contentColumn(
                form: resolvedForm,
                canExpandDescription: resolvedExpandable
            )
        }
        .background(
            CoverSummaryWidthProbe(
                state: responsiveState,
                supportingContent: supportingContent,
                isPopoverOpen: isDescriptionPopoverOpen,
                currentForm: resolvedForm,
                currentExpandable: resolvedExpandable
            )
            .allowsHitTesting(false)
        )
        .workbenchPopover(
            item: descriptionPopoverBinding,
            configuration: { popoverItem in
                WorkbenchPopoverConfiguration(
                    anchor: .hostFrame(popoverItem.layout.frame),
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
            content: { popoverItem, _, _, _ in
                CoverSummaryDescriptionDetailPopover(
                    fullText: popoverItem.fullText,
                    form: popoverItem.form,
                    textColor: supportingColor(for: popoverItem.form),
                    layout: popoverItem.layout,
                    interfaceLayerContext: interfaceLayerContext
                )
            }
        )
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: supportingContent) { nextContent in
            isDescriptionPopoverOpen = false
            responsiveState.updateFromLayout(
                width: fallbackCardWidth,
                supportingContent: nextContent,
                isPopoverOpen: false,
                currentForm: resolvedForm,
                currentExpandable: resolvedExpandable
            )
        }
        .onDisappear {
            isDescriptionPopoverOpen = false
        }
        .onReceive(NotificationCenter.default.publisher(for: .cueSeekerAppLanguageChanged)) { _ in
            languageRevision &+= 1
        }
    }

    private var expandableDescriptionFullText: String? {
        guard case .metadata(_, _, .expandableDescription(let fullText)) = supportingContent,
              !fullText.isEmpty
        else {
            return nil
        }
        return fullText
    }

    private func coverRadius(for form: CoverSummaryCardForm) -> CGFloat {
        switch form {
        case .split:
            WorkbenchControlMetrics.redesignLibraryCoverRadius
        case .backdrop:
            WorkbenchControlMetrics.redesignCoverSummaryRadius
        }
    }

    private func contentColumn(form: CoverSummaryCardForm, canExpandDescription: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(
                alignment: .leading,
                spacing: WorkbenchControlMetrics.redesignCoverSummaryTitleMetaGap
            ) {
                WorkbenchSelectableText(
                    title,
                    fontSize: WorkbenchControlMetrics.redesignFontSizeCoverSummaryTitle,
                    weight: WorkbenchControlMetrics.redesignFontWeightCoverSummaryTitle,
                    color: titleColor(for: form),
                    lineLimit: 1,
                    truncationMode: .tail
                )

                supportingContentView(
                    form: form,
                    color: supportingColor(for: form),
                    canExpandDescription: canExpandDescription
                )
            }

            // Both forms give the column the same height, so the action row
            // always sits at its bottom-leading corner.
            Spacer(minLength: 0)

            VStack(
                alignment: .leading,
                spacing: WorkbenchControlMetrics.redesignCoverSummaryProgressActionsGap
            ) {
                if let progress {
                    progressView(progress, form: form)
                }

                actionRow(for: form)
            }
        }
    }

    private func progressView(
        _ progress: CoverSummaryProgress,
        form: CoverSummaryCardForm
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
                color: supportingColor(for: form),
                lineLimit: 1,
                truncationMode: .tail
            )
            .frame(maxWidth: trackWidth, alignment: .leading)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(progressTrackColor(for: form))

                Capsule()
                    .fill(progressFillColor(for: form))
                    .frame(width: trackWidth * clampedFraction)
            }
            .frame(width: trackWidth, height: trackHeight)
        }
    }

    private func actionRow(for form: CoverSummaryCardForm) -> some View {
        HStack(spacing: WorkbenchControlMetrics.redesignSpacing4) {
            primaryActionButton(for: form)

            if let secondaryAction {
                secondaryActionButton(secondaryAction, for: form)
            }

            if let onToggleMoreMenu {
                moreMenuButton(action: onToggleMoreMenu, for: form)
            }
        }
    }

    private func buttonVariant(for form: CoverSummaryCardForm) -> WorkbenchButton.Variant {
        form == .backdrop ? .coverSummary : .neutral
    }

    private func primaryActionButton(for form: CoverSummaryCardForm) -> some View {
        WorkbenchButton(
            title: actionKind.title,
            icon: .play,
            iconWeight: .fill,
            variant: form == .backdrop ? .coverSummary : .primary,
            accessibilityNodeID: "workbench.coverSummary.primary",
            action: action
        )
        .disabled(!isActionEnabled)
        .workbenchTooltip(
            scenarioID: "disabled.cover_summary.no_playable_content",
            isActive: !isActionEnabled,
            label: L("tooltip.disabled.cover_summary.no_playable_content")
        )
    }

    private func secondaryActionButton(
        _ secondaryAction: CoverSummarySecondaryAction,
        for form: CoverSummaryCardForm
    ) -> some View {
        WorkbenchButton(
            title: secondaryAction.title,
            icon: secondaryAction.icon,
            variant: buttonVariant(for: form),
            accessibilityNodeID: "workbench.coverSummary.secondary",
            action: secondaryAction.action
        )
    }

    private func moreMenuButton(
        action: @escaping () -> Void,
        for form: CoverSummaryCardForm
    ) -> some View {
        WorkbenchButton(
            icon: .dotsThree,
            variant: buttonVariant(for: form),
            isOpen: isMoreMenuOpen,
            accessibilityNodeID: "workbench.coverSummary.more",
            action: action
        )
        .background {
            if let moreMenuAnchor {
                MenuAnchorProbe(handle: moreMenuAnchor)
            }
        }
    }

    private func titleColor(for form: CoverSummaryCardForm) -> Color {
        switch form {
        case .split:
            WorkbenchRedesignColors.textPrimary
        case .backdrop:
            WorkbenchRedesignColors.coverSummaryText
        }
    }

    private func supportingColor(for form: CoverSummaryCardForm) -> Color {
        switch form {
        case .split:
            WorkbenchRedesignColors.textSecondary
        case .backdrop:
            WorkbenchRedesignColors.coverSummaryText.opacity(
                WorkbenchControlMetrics.redesignCoverSummaryDescriptionOpacity
            )
        }
    }

    private func progressTrackColor(for form: CoverSummaryCardForm) -> Color {
        switch form {
        case .split:
            WorkbenchRedesignColors.borderControl
        case .backdrop:
            WorkbenchRedesignColors.coverSummaryText.opacity(0.24)
        }
    }

    private func progressFillColor(for form: CoverSummaryCardForm) -> Color {
        switch form {
        case .split:
            WorkbenchRedesignColors.accent
        case .backdrop:
            WorkbenchRedesignColors.coverSummaryText
        }
    }

    @ViewBuilder
    private func supportingContentView(
        form: CoverSummaryCardForm,
        color: Color,
        canExpandDescription: Bool
    ) -> some View {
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
                    form: form,
                    color: color,
                    interaction: secondaryInteraction,
                    canExpandDescription: canExpandDescription
                )
            }
        }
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
        isSecondaryMetadataHovered = false
        responsiveState.updateFromLayout(
            width: fallbackCardWidth,
            supportingContent: supportingContent,
            isPopoverOpen: true,
            currentForm: responsiveState.formOverride
                ?? CoverSummaryCardLayout.resolve(containerWidth: fallbackCardWidth).form,
            currentExpandable: true
        )
        isDescriptionPopoverOpen = true
    }

    @ViewBuilder
    private func secondarySupportingText(
        _ text: String,
        form: CoverSummaryCardForm,
        color: Color,
        interaction: CoverSummarySecondaryMetadataInteraction,
        canExpandDescription: Bool
    ) -> some View {
        switch interaction {
        case .none:
            supportingText(text, color: color, lineLimit: 1)

        case .clickablePath(_, let action):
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
                onTap: action
            )
            .workbenchControlAccessibility(
                nodeID: "workbench.coverSummary.path",
                cornerRadius: WorkbenchControlMetrics.redesignFieldRadius,
                isPlayerChrome: form == .backdrop,
                onActivate: {
                    action()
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
                        openDescriptionPopover(trigger: "description_click")
                    }
                )
                .workbenchControlAccessibility(
                    nodeID: "workbench.coverSummary.description",
                    isEnabled: !isDescriptionPopoverOpen,
                    cornerRadius: WorkbenchControlMetrics.redesignFieldRadius,
                    isPlayerChrome: form == .backdrop,
                    onActivate: {
                        openDescriptionPopover(trigger: "accessibility_activate")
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
                    .onAppear {
                        isSecondaryMetadataHovered = false
                        if isDescriptionPopoverOpen {
                            isDescriptionPopoverOpen = false
                        }
                    }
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

private struct CoverSummaryBackdropScrim: View {
    let cornerRadius: CGFloat

    var body: some View {
        Canvas { context, size in
            guard size.width > 0, size.height > 0 else { return }
            let endLocation = CoverSummaryCardLayout.resolve(containerWidth: size.width).scrimEndLocation
            let baseEnd = WorkbenchControlMetrics.redesignCoverSummaryScrimTransparentLocation
            let locationScale = endLocation / baseEnd
            let gradient = Gradient(stops: [
                .init(
                    color: WorkbenchRedesignColors.coverSummaryScrim.opacity(
                        WorkbenchControlMetrics.redesignCoverSummaryScrimLeadingOpacity
                    ),
                    location: WorkbenchControlMetrics.redesignCoverSummaryScrimLeadingLocation
                ),
                .init(
                    color: WorkbenchRedesignColors.coverSummaryScrim.opacity(
                        WorkbenchControlMetrics.redesignCoverSummaryScrimStrongOpacity
                    ),
                    location: WorkbenchControlMetrics.redesignCoverSummaryScrimStrongLocation * locationScale
                ),
                .init(
                    color: WorkbenchRedesignColors.coverSummaryScrim.opacity(
                        WorkbenchControlMetrics.redesignCoverSummaryScrimMiddleOpacity
                    ),
                    location: WorkbenchControlMetrics.redesignCoverSummaryScrimMiddleLocation * locationScale
                ),
                .init(
                    color: WorkbenchRedesignColors.coverSummaryScrim.opacity(
                        WorkbenchControlMetrics.redesignCoverSummaryScrimTrailingOpacity
                    ),
                    location: WorkbenchControlMetrics.redesignCoverSummaryScrimTrailingLocation * locationScale
                ),
                .init(
                    color: WorkbenchRedesignColors.coverSummaryScrim.opacity(0),
                    location: endLocation
                ),
                .init(
                    color: WorkbenchRedesignColors.coverSummaryScrim.opacity(0),
                    location: 1
                ),
            ])
            let roundedPath = RoundedRectangle(
                cornerRadius: cornerRadius,
                style: .continuous
            ).path(in: CGRect(origin: .zero, size: size))
            context.fill(
                roundedPath,
                with: .linearGradient(
                    gradient,
                    startPoint: .zero,
                    endPoint: CGPoint(x: size.width, y: 0)
                )
            )
        }
    }
}

/// Gives the card a height derived from the active form and places the cover
/// and content columns directly without a nested `GeometryReader`.
private struct CoverSummaryCardSizingLayout: Layout {
    let form: CoverSummaryCardForm

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews _: Subviews,
        cache _: inout ()
    ) -> CGSize {
        let width = max(0, proposal.width ?? 0)
        return CGSize(
            width: width,
            height: CoverSummaryCardLayout.height(for: form)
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
        let layout = CoverSummaryCardLayout.resolve(
            containerWidth: bounds.width,
            form: form
        )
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
