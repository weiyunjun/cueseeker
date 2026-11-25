import AppKit
import SwiftUI

struct WorkbenchAdaptiveHeaderGeometry: Equatable {
    let leadingFrame: CGRect
    let centerFrame: CGRect
    let trailingFrame: CGRect

    static func resolve(
        containerSize: CGSize,
        leadingNaturalSize: CGSize,
        centerNaturalSize: CGSize,
        trailingNaturalSize: CGSize,
        leadingInset: CGFloat,
        trailingInset: CGFloat,
        minimumGap: CGFloat = WorkbenchControlMetrics.redesignSpacing3,
        keepsCenterOnMidline: Bool = false,
        centerMaxWidthCap: CGFloat? = nil
    ) -> WorkbenchAdaptiveHeaderGeometry {
        let containerWidth = max(0, containerSize.width)
        let containerHeight = max(0, containerSize.height)
        let resolvedLeadingInset = max(0, leadingInset)
        let resolvedTrailingInset = max(0, trailingInset)
        let resolvedGap = max(0, minimumGap)

        let leadingNaturalWidth = max(0, leadingNaturalSize.width)
        let centerWidth = max(0, centerNaturalSize.width)
        let trailingWidth = max(0, trailingNaturalSize.width)

        let trailingMinX = containerWidth - resolvedTrailingInset - trailingWidth
        let trailingY = (containerHeight - trailingNaturalSize.height) / 2
        let trailingFrame = CGRect(
            x: trailingMinX,
            y: trailingY,
            width: trailingWidth,
            height: trailingNaturalSize.height
        )

        let centerFrame: CGRect
        let leadingMaxWidth: CGFloat

        if centerWidth > 0 {
            if keepsCenterOnMidline {
                let leadingOccupiedWidth = resolvedLeadingInset + leadingNaturalWidth
                let trailingOccupiedWidth = resolvedTrailingInset + trailingWidth
                let availableCenterWidth = PlaybackChromeMetrics.topbarCenterMaxWidth(
                    barWidth: containerWidth,
                    leadingOccupiedWidth: leadingOccupiedWidth,
                    trailingOccupiedWidth: trailingOccupiedWidth,
                    safetyGap: resolvedGap
                )
                let cappedCenterMaxWidth = centerMaxWidthCap.map {
                    min(availableCenterWidth, max(0, $0))
                } ?? availableCenterWidth
                let resolvedCenterWidth = min(centerWidth, cappedCenterMaxWidth)
                let centerMinX = (containerWidth - resolvedCenterWidth) / 2
                let centerY = (containerHeight - centerNaturalSize.height) / 2
                centerFrame = CGRect(
                    x: centerMinX,
                    y: centerY,
                    width: resolvedCenterWidth,
                    height: centerNaturalSize.height
                )
                leadingMaxWidth = leadingNaturalWidth
            } else {
                let idealCenterMinX = (containerWidth - centerWidth) / 2
                let minCenterMinX = resolvedLeadingInset + leadingNaturalWidth + resolvedGap
                let maxCenterMinX = trailingMinX - resolvedGap - centerWidth
                let centerMinX = min(max(idealCenterMinX, minCenterMinX), maxCenterMinX)
                let centerY = (containerHeight - centerNaturalSize.height) / 2
                centerFrame = CGRect(
                    x: centerMinX,
                    y: centerY,
                    width: centerWidth,
                    height: centerNaturalSize.height
                )
                leadingMaxWidth = max(0, centerMinX - resolvedGap - resolvedLeadingInset)
            }
        } else {
            centerFrame = CGRect(
                x: containerWidth / 2,
                y: containerHeight / 2,
                width: 0,
                height: 0
            )
            leadingMaxWidth = max(0, trailingMinX - resolvedGap - resolvedLeadingInset)
        }

        let leadingWidth = min(leadingNaturalWidth, leadingMaxWidth)
        let leadingY = (containerHeight - leadingNaturalSize.height) / 2
        let leadingFrame = CGRect(
            x: resolvedLeadingInset,
            y: leadingY,
            width: leadingWidth,
            height: leadingNaturalSize.height
        )

        return WorkbenchAdaptiveHeaderGeometry(
            leadingFrame: leadingFrame,
            centerFrame: centerFrame,
            trailingFrame: trailingFrame
        )
    }
}

struct WorkbenchAdaptiveHeaderBarLayout: Layout {
    struct DockedZoomContext {
        let transition: DiscreteSizeTransition
        let collapsedLeadingInset: CGFloat
        let dockedLeadingInset: CGFloat
        let liveWindowSize: () -> CGSize?
    }

    var regionLeadingEdge: CGFloat = 0
    var leadingInset: CGFloat
    let trailingInset: CGFloat
    var minimumGap: CGFloat = WorkbenchControlMetrics.redesignSpacing3
    var keepsCenterOnMidline: Bool = false
    var centerMaxWidthCap: CGFloat? = nil
    var dockedZoom: DockedZoomContext? = nil

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(regionLeadingEdge, leadingInset) }
        set { regionLeadingEdge = newValue.first; leadingInset = newValue.second }
    }

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let naturalHeight = subviews.reduce(CGFloat.zero) { current, subview in
            max(current, subview.sizeThatFits(.unspecified).height)
        }
        return CGSize(
            width: proposal.width ?? 0,
            height: proposal.height ?? naturalHeight
        )
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        guard subviews.count == 3 else {
            return
        }

        let resolvedRegionLeading: CGFloat
        let resolvedLeadingInset: CGFloat
        if let zoom = dockedZoom, zoom.transition.kind == .windowZoom {
            let windowSize = zoom.liveWindowSize() ?? CGSize(width: bounds.width, height: zoom.transition.endWindowSize.height)
            let f = zoom.transition.dockedSidebarFraction(for: windowSize)
            resolvedRegionLeading = AppShellLayout.sidebarWidth * f
            resolvedLeadingInset = zoom.collapsedLeadingInset + (zoom.dockedLeadingInset - zoom.collapsedLeadingInset) * f
        } else {
            resolvedRegionLeading = max(0, regionLeadingEdge)
            resolvedLeadingInset = leadingInset
        }
        let regionOriginX = bounds.minX + resolvedRegionLeading
        let regionSize = CGSize(width: max(0, bounds.width - resolvedRegionLeading), height: bounds.height)

        let leadingNaturalSize = subviews[0].sizeThatFits(.unspecified)
        let centerNaturalSize = subviews[1].sizeThatFits(.unspecified)
        let trailingNaturalSize = subviews[2].sizeThatFits(.unspecified)

        let geometry = WorkbenchAdaptiveHeaderGeometry.resolve(
            containerSize: regionSize,
            leadingNaturalSize: leadingNaturalSize,
            centerNaturalSize: centerNaturalSize,
            trailingNaturalSize: trailingNaturalSize,
            leadingInset: resolvedLeadingInset,
            trailingInset: trailingInset,
            minimumGap: minimumGap,
            keepsCenterOnMidline: keepsCenterOnMidline,
            centerMaxWidthCap: centerMaxWidthCap
        )

        let leadingProposal = ProposedViewSize(
            width: geometry.leadingFrame.width,
            height: leadingNaturalSize.height
        )
        let leadingFittedHeight = subviews[0].sizeThatFits(leadingProposal).height
        let leadingY = bounds.minY + (bounds.height - leadingFittedHeight) / 2
        subviews[0].place(
            at: CGPoint(
                x: regionOriginX + geometry.leadingFrame.minX,
                y: leadingY
            ),
            anchor: .topLeading,
            proposal: ProposedViewSize(
                width: geometry.leadingFrame.width,
                height: leadingFittedHeight
            )
        )

        subviews[1].place(
            at: CGPoint(
                x: regionOriginX + geometry.centerFrame.minX,
                y: bounds.minY + geometry.centerFrame.minY
            ),
            anchor: .topLeading,
            proposal: ProposedViewSize(
                width: geometry.centerFrame.width,
                height: centerNaturalSize.height
            )
        )

        subviews[2].place(
            at: CGPoint(
                x: regionOriginX + geometry.trailingFrame.minX,
                y: bounds.minY + geometry.trailingFrame.minY
            ),
            anchor: .topLeading,
            proposal: ProposedViewSize(
                width: geometry.trailingFrame.width,
                height: trailingNaturalSize.height
            )
        )
    }
}

struct WorkbenchAdaptiveHeaderBar<
    Leading: View,
    Center: View,
    Trailing: View
>: View {
    let leadingInset: CGFloat
    let trailingInset: CGFloat
    var minimumGap: CGFloat = WorkbenchControlMetrics.redesignSpacing3
    var keepsCenterOnMidline: Bool = false
    var centerMaxWidthCap: CGFloat? = nil
    let leading: Leading
    let center: Center
    let trailing: Trailing

    init(
        leadingInset: CGFloat,
        trailingInset: CGFloat,
        minimumGap: CGFloat = WorkbenchControlMetrics.redesignSpacing3,
        keepsCenterOnMidline: Bool = false,
        centerMaxWidthCap: CGFloat? = nil,
        @ViewBuilder leading: () -> Leading,
        @ViewBuilder center: () -> Center,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.leadingInset = leadingInset
        self.trailingInset = trailingInset
        self.minimumGap = minimumGap
        self.keepsCenterOnMidline = keepsCenterOnMidline
        self.centerMaxWidthCap = centerMaxWidthCap
        self.leading = leading()
        self.center = center()
        self.trailing = trailing()
    }

    var body: some View {
        WorkbenchAdaptiveHeaderBarLayout(
            leadingInset: leadingInset,
            trailingInset: trailingInset,
            minimumGap: minimumGap,
            keepsCenterOnMidline: keepsCenterOnMidline,
            centerMaxWidthCap: centerMaxWidthCap
        ) {
            HStack(spacing: 0) {
                leading
            }
            HStack(spacing: 0) {
                center
            }
            HStack(spacing: 0) {
                trailing
            }
        }
    }
}

struct AppTopbarLayout<
    Content: View,
    TrailingContent: View,
    SidebarToggle: View,
    CenterContent: View
>: View {
    @Environment(\.workbenchDiscreteSizeTransition) private var discreteSizeTransition
    @Environment(\.interfaceLayers) private var interfaceLayers
    let isDockedSidebarVisible: Bool
    let isAppFullscreen: Bool
    let content: Content
    /// The trailing function region. It holds what belongs to the App rather
    /// than to the page below, so it is the same in every workbench page.
    let trailingContent: TrailingContent
    let centerContent: CenterContent
    let sidebarToggle: SidebarToggle

    init(
        isDockedSidebarVisible: Bool,
        isAppFullscreen: Bool,
        @ViewBuilder content: () -> Content,
        @ViewBuilder trailingContent: () -> TrailingContent,
        @ViewBuilder centerContent: () -> CenterContent,
        @ViewBuilder sidebarToggle: () -> SidebarToggle
    ) {
        self.isDockedSidebarVisible = isDockedSidebarVisible
        self.isAppFullscreen = isAppFullscreen
        self.content = content()
        self.trailingContent = trailingContent()
        self.centerContent = centerContent()
        self.sidebarToggle = sidebarToggle()
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            topbarBand
            leadingControls
        }
        .frame(height: WorkbenchControlMetrics.redesignWorkbenchTopbarHeight)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var topbarBand: some View {
        TitlebarBackgroundView(
            backgroundColor: WorkbenchRedesignColors.NS.appTopbarBg
        )
        .overlay {
            functionRegion
        }
        .frame(height: WorkbenchControlMetrics.redesignWorkbenchTopbarHeight)
    }

    private var functionRegion: some View {
        WorkbenchAdaptiveHeaderBarLayout(
            regionLeadingEdge: regionLeadingEdge,
            leadingInset: rowLeadingInset,
            trailingInset: WorkbenchControlMetrics.redesignAppTopbarContentTrailingPadding,
            minimumGap: WorkbenchControlMetrics.redesignSpacing3,
            dockedZoom: discreteSizeTransition.map {
                .init(
                    transition: $0,
                    collapsedLeadingInset: collapsedRowLeadingInset,
                    dockedLeadingInset: WorkbenchControlMetrics.redesignSpacing6,
                    liveWindowSize: { interfaceLayers?.window?.frame.size }
                )
            }
        ) {
            HStack(spacing: 0) { content }
            HStack(spacing: 0) { centerContent }
            HStack(spacing: 0) { trailingContent }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var leadingControls: some View {
        sidebarToggle
            .frame(
                width: AppShellLayout.sidebarToggleSize,
                height: AppShellLayout.sidebarToggleSize
            )
            // On the window controls' centre line.
            .padding(.leading, sidebarToggleHandleX)
            .padding(
                .top,
                (WorkbenchControlMetrics.redesignWindowControlsBandHeight - AppShellLayout.sidebarToggleSize) / 2
            )
    }

    /// Where the function region starts: after the docked sidebar segment, or
    /// at the window's leading edge when the sidebar is collapsed or overlaid.
    private var regionLeadingEdge: CGFloat {
        isDockedSidebarVisible ? AppShellLayout.sidebarWidth : 0
    }

    private var collapsedRowLeadingInset: CGFloat {
        max(
            WorkbenchControlMetrics.redesignSpacing6,
            sidebarToggleHandleX
                + AppShellLayout.sidebarToggleSize
                + WorkbenchControlMetrics.redesignAppTopbarContentAfterToggleGap
        )
    }

    private var rowLeadingInset: CGFloat {
        isDockedSidebarVisible ? WorkbenchControlMetrics.redesignSpacing6 : collapsedRowLeadingInset
    }

    private var sidebarToggleHandleX: CGFloat {
        isAppFullscreen
            ? AppShellLayout.modeControlsOuterPadding
            : AppShellLayout.collapsedLeadingToggleX
    }
}

