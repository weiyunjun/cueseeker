import SwiftUI

/// Standard `C-10.1 Dialog` container encapsulating the 24px optical ink bounds
/// (cap-top title deduction, horizontal/bottom dialog insets, right-channel
/// scrollbars, centered header clearance for the top-right close glyph, width
/// tiers, `bgDialog`, and close button/Escape handling).
struct WorkbenchDialogContainer<
    HeaderCenter: View,
    Subheader: View,
    Content: View,
    Footer: View
>: View {
    enum LayoutMode {
        case staticContent
        case scrollFitContent(
            scrollController: WorkbenchScrollViewController? = nil,
            scrollContentID: AnyHashable? = nil,
            scrollTopAntiClipPadding: CGFloat = 0
        )
        case fixedHeight(CGFloat, wrapsInDefaultScrollView: Bool = true)
    }

    let title: String
    let width: CGFloat
    var spacing: CGFloat = WorkbenchControlMetrics.redesignSpacing4
    var layoutMode: LayoutMode = .staticContent
    var isCloseEnabled: Bool = true
    var closesOnEscape: Bool = false
    var externalScrollBridge: WorkbenchScrollViewBridge? = nil
    let onClose: () -> Void
    let content: Content
    let footer: Footer
    let subheader: Subheader
    let headerCenter: HeaderCenter

    @Environment(\.workbenchDialogAvailableSize) private var availableSize
    @StateObject private var ownedSubheaderScrollBridge = WorkbenchScrollViewBridge()

    private let hasCenteredHeaderContent: Bool
    private let hasSubheader: Bool
    private let hasFooter: Bool

    private var activeSubheaderScrollBridge: WorkbenchScrollViewBridge {
        externalScrollBridge ?? ownedSubheaderScrollBridge
    }

    init(
        title: String,
        width: CGFloat,
        spacing: CGFloat = WorkbenchControlMetrics.redesignSpacing4,
        layoutMode: LayoutMode = .staticContent,
        isCloseEnabled: Bool = true,
        closesOnEscape: Bool = false,
        externalScrollBridge: WorkbenchScrollViewBridge? = nil,
        onClose: @escaping () -> Void,
        @ViewBuilder content: () -> Content,
        @ViewBuilder footer: () -> Footer = { EmptyView() },
        @ViewBuilder subheader: () -> Subheader = { EmptyView() },
        @ViewBuilder headerCenter: () -> HeaderCenter = { EmptyView() }
    ) {
        self.title = title
        self.width = width
        self.spacing = spacing
        self.layoutMode = layoutMode
        self.isCloseEnabled = isCloseEnabled
        self.closesOnEscape = closesOnEscape
        self.externalScrollBridge = externalScrollBridge
        self.onClose = onClose
        self.content = content()
        self.footer = footer()
        self.subheader = subheader()
        self.headerCenter = headerCenter()
        self.hasCenteredHeaderContent = HeaderCenter.self != EmptyView.self
        self.hasSubheader = Subheader.self != EmptyView.self
        self.hasFooter = Footer.self != EmptyView.self
    }

    var body: some View {
        dialogFrame
            .background(WorkbenchRedesignColors.bgDialog)
            .workbenchDialogCloseButton(
                isEnabled: isCloseEnabled,
                closesOnEscape: closesOnEscape,
                onClose: onClose
            )
    }

    @ViewBuilder
    private var dialogFrame: some View {
        let base = dialogBody
            .padding(.top, WorkbenchControlMetrics.redesignDialogTopPadding)
            .padding(.bottom, outerBottomPadding)
            .workbenchDialogWidth(width)

        if case let .fixedHeight(targetHeight, _) = layoutMode {
            base.frame(height: min(targetHeight, availableSize.height), alignment: .top)
        } else {
            base
        }
    }

    @ViewBuilder
    private var dialogBody: some View {
        switch layoutMode {
        case .staticContent:
            VStack(alignment: .leading, spacing: spacing) {
                headerSection
                content
                if hasFooter {
                    footer
                }
            }
            .padding(.horizontal, WorkbenchControlMetrics.redesignDialogInset)

        case let .scrollFitContent(scrollController, scrollContentID, topAntiClipPadding):
            let maxHeight = availableSize.height
                - WorkbenchControlMetrics.redesignDialogTopPadding
                - outerBottomPadding

            WorkbenchDialogColumn(
                spacing: hasSubheader ? spacing : spacing - topAntiClipPadding,
                maxHeight: maxHeight
            ) {
                headerSection
                    .padding(.horizontal, WorkbenchControlMetrics.redesignDialogInset)
                if hasSubheader {
                    VStack(alignment: .leading, spacing: spacing - topAntiClipPadding) {
                        subheader
                            .padding(.horizontal, WorkbenchControlMetrics.redesignDialogInset)
                            .fixedSize(horizontal: false, vertical: true)
                            .layoutPriority(1)
                        scrollableMiddle(
                            controller: scrollController,
                            contentID: scrollContentID,
                            topAntiClipPadding: topAntiClipPadding,
                            bridge: activeSubheaderScrollBridge
                        )
                    }
                    .workbenchScrollbarOverlay(activeSubheaderScrollBridge)
                } else {
                    scrollableMiddle(
                        controller: scrollController,
                        contentID: scrollContentID,
                        topAntiClipPadding: topAntiClipPadding,
                        bridge: nil
                    )
                }
                if hasFooter {
                    footerBlock
                }
            }

        case let .fixedHeight(_, wrapsInDefaultScrollView):
            VStack(spacing: spacing) {
                if hasCenteredHeaderContent {
                    centeredHeaderSection
                } else {
                    WorkbenchDialogHeader(title: title)
                        .padding(.horizontal, WorkbenchControlMetrics.redesignDialogInset)
                }

                if hasSubheader {
                    VStack(spacing: spacing) {
                        subheader
                            .padding(.horizontal, WorkbenchControlMetrics.redesignDialogInset)
                        fixedHeightMiddle(
                            wrapsInDefaultScrollView: wrapsInDefaultScrollView,
                            bridge: activeSubheaderScrollBridge
                        )
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .workbenchScrollbarOverlay(activeSubheaderScrollBridge)
                } else {
                    fixedHeightMiddle(
                        wrapsInDefaultScrollView: wrapsInDefaultScrollView,
                        bridge: nil
                    )
                }

                if hasFooter {
                    footerBlock
                }
            }
        }
    }

    private var outerBottomPadding: CGFloat {
        switch layoutMode {
        case .staticContent:
            return WorkbenchControlMetrics.redesignDialogInset
        case .scrollFitContent, .fixedHeight:
            return hasFooter ? WorkbenchControlMetrics.redesignDialogInset : 0
        }
    }

    @ViewBuilder
    private var headerSection: some View {
        if hasCenteredHeaderContent {
            centeredHeaderSection
        } else {
            WorkbenchDialogHeader(title: title)
        }
    }

    private var centeredHeaderSection: some View {
        WorkbenchAdaptiveHeaderBar(
            leadingInset: WorkbenchControlMetrics.redesignDialogInset,
            trailingInset: WorkbenchControlMetrics.redesignDialogInset,
            minimumGap: WorkbenchControlMetrics.redesignSpacing3
        ) {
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
        } center: {
            headerCenter
        } trailing: {
            Color.clear
                .frame(width: WorkbenchControlMetrics.redesignDialogCloseGlyphInk, height: 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func fixedHeightMiddle(
        wrapsInDefaultScrollView: Bool,
        bridge: WorkbenchScrollViewBridge?
    ) -> some View {
        if wrapsInDefaultScrollView {
            scrollableMiddle(
                controller: nil,
                contentID: nil,
                topAntiClipPadding: 0,
                bridge: bridge
            )
        } else {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func scrollableMiddle(
        controller: WorkbenchScrollViewController?,
        contentID: AnyHashable?,
        topAntiClipPadding: CGFloat,
        bridge: WorkbenchScrollViewBridge?
    ) -> some View {
        let baseScroll = WorkbenchScrollView(controller: controller, bridge: bridge) {
            content
                .padding(.top, topAntiClipPadding)
                .padding(.horizontal, WorkbenchControlMetrics.redesignDialogInset)
                .padding(.bottom, hasFooter ? 0 : WorkbenchControlMetrics.redesignDialogInset)
        }
        if let contentID {
            baseScroll.id(contentID)
        } else {
            baseScroll
        }
    }

    private var footerBlock: some View {
        footer
            .padding(.horizontal, WorkbenchControlMetrics.redesignDialogInset)
    }
}
