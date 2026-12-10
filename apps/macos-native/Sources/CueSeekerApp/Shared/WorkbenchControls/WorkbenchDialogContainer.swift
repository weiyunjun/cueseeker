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
    private var scrollAntiClipPadding: CGFloat {
        reservesScrollFocusRingClearance ? WorkbenchControlMetrics.redesignSpacing1 : 0
    }

    enum LayoutMode {
        case scrollFitContent(
            scrollController: WorkbenchScrollViewController? = nil,
            scrollContentID: AnyHashable? = nil
        )
        case fixedHeight(CGFloat, wrapsInDefaultScrollView: Bool = true)
    }

    let title: String
    let width: CGFloat
    var spacing: CGFloat = WorkbenchControlMetrics.redesignSpacing4
    var layoutMode: LayoutMode = .scrollFitContent()
    var isCloseEnabled: Bool = true
    var closesOnEscape: Bool = false
    var reservesScrollFocusRingClearance: Bool = true
    var lazyTextItems: [WorkbenchLazyTextItem]? = nil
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
        layoutMode: LayoutMode = .scrollFitContent(),
        isCloseEnabled: Bool = true,
        closesOnEscape: Bool = false,
        reservesScrollFocusRingClearance: Bool = true,
        lazyTextItems: [WorkbenchLazyTextItem]? = nil,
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
        self.reservesScrollFocusRingClearance = reservesScrollFocusRingClearance
        self.lazyTextItems = lazyTextItems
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
            base.frame(
                height: min(
                    targetHeight,
                    WorkbenchControlMetrics.redesignDialogMaxHeight,
                    availableSize.height
                ),
                alignment: .top
            )
        } else {
            base
        }
    }

    @ViewBuilder
    private var dialogBody: some View {
        switch layoutMode {
        case let .scrollFitContent(scrollController, scrollContentID):
            let maxHeight = max(
                0,
                min(WorkbenchControlMetrics.redesignDialogMaxHeight, availableSize.height)
                    - WorkbenchControlMetrics.redesignDialogTopPadding
                    - outerBottomPadding
            )

            WorkbenchDialogColumn(
                topSpacing: hasSubheader ? spacing : scrollAdjacentSpacing,
                bottomSpacing: hasFooter ? scrollAdjacentSpacing : spacing,
                maxHeight: maxHeight
            ) {
                headerSection
                    .padding(.horizontal, hasCenteredHeaderContent ? 0 : WorkbenchControlMetrics.redesignDialogInset)
                if hasSubheader {
                    VStack(alignment: .leading, spacing: scrollAdjacentSpacing) {
                        subheader
                            .padding(.horizontal, WorkbenchControlMetrics.redesignDialogInset)
                            .fixedSize(horizontal: false, vertical: true)
                            .layoutPriority(1)
                        scrollableMiddle(
                            controller: scrollController,
                            contentID: scrollContentID,
                            bridge: activeSubheaderScrollBridge
                        )
                    }
                    .workbenchScrollbarOverlay(activeSubheaderScrollBridge)
                } else {
                    scrollableMiddle(
                        controller: scrollController,
                        contentID: scrollContentID,
                        bridge: nil
                    )
                }
                if hasFooter {
                    footerBlock
                }
            }

        case let .fixedHeight(_, wrapsInDefaultScrollView):
            VStack(spacing: 0) {
                headerSection
                    .padding(.horizontal, hasCenteredHeaderContent ? 0 : WorkbenchControlMetrics.redesignDialogInset)
                    .padding(.bottom, hasSubheader ? spacing : scrollAdjacentSpacing)

                if hasSubheader {
                    VStack(spacing: scrollAdjacentSpacing) {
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
                        .padding(.top, scrollAdjacentSpacing)
                }
            }
        }
    }

    private var scrollAdjacentSpacing: CGFloat {
        max(0, spacing - scrollAntiClipPadding)
    }

    private var outerBottomPadding: CGFloat {
        hasFooter ? WorkbenchControlMetrics.redesignDialogInset : 0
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
        bridge: WorkbenchScrollViewBridge?
    ) -> some View {
        let baseScroll = WorkbenchScrollView(
            controller: controller,
            lazyTextItems: lazyTextItems,
            bridge: bridge
        ) {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, scrollAntiClipPadding)
                .padding(.horizontal, WorkbenchControlMetrics.redesignDialogInset)
                .padding(.bottom, hasFooter ? scrollAntiClipPadding : WorkbenchControlMetrics.redesignDialogInset)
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
