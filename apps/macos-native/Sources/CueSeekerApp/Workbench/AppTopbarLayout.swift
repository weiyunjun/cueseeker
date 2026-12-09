import AppKit
import SwiftUI

struct WorkbenchAdaptiveHeaderGeometry: Equatable {
    let leadingFrame: CGRect
    let centerFrame: CGRect
    let trailingFrame: CGRect

    static func resolve(
        containerSize: CGSize,
        leadingNaturalSize: CGSize,
        leadingMinWidth: CGFloat = 0,
        centerNaturalSize: CGSize,
        trailingNaturalSize: CGSize,
        leadingInset: CGFloat,
        trailingInset: CGFloat,
        minimumGap: CGFloat = WorkbenchControlMetrics.redesignSpacing3,
        keepsCenterOnMidline: Bool = false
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
                let resolvedCenterWidth = min(centerWidth, availableCenterWidth)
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
                let resolvedLeadingMinWidth = min(leadingNaturalWidth, max(0, leadingMinWidth))
                let minCenterRegionMinX = resolvedLeadingMinWidth > 0
                    ? resolvedLeadingInset + resolvedLeadingMinWidth + resolvedGap
                    : resolvedLeadingInset
                let availableCenterWidth = max(0, trailingMinX - resolvedGap - minCenterRegionMinX)
                let resolvedCenterWidth = min(centerWidth, availableCenterWidth)
                let idealCenterMinX = (containerWidth - resolvedCenterWidth) / 2
                let minCenterMinX = resolvedLeadingInset + leadingNaturalWidth + resolvedGap
                let maxCenterMinX = max(minCenterRegionMinX, trailingMinX - resolvedGap - resolvedCenterWidth)
                let centerMinX = min(max(idealCenterMinX, minCenterMinX), maxCenterMinX)
                let centerY = (containerHeight - centerNaturalSize.height) / 2
                centerFrame = CGRect(
                    x: centerMinX,
                    y: centerY,
                    width: resolvedCenterWidth,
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
    }

    var regionLeadingEdge: CGFloat = 0
    var leadingInset: CGFloat
    let trailingInset: CGFloat
    var minimumGap: CGFloat = WorkbenchControlMetrics.redesignSpacing3
    var keepsCenterOnMidline: Bool = false
    /// When set (e.g. a dialog header hosting centered `WorkbenchTabs`), anchors
    /// the bar's natural height and vertical midline to the leading title row plus
    /// these top/bottom insets so taller centered controls stay inside non-negative
    /// bounds without shifting the title or subsequent content.
    var verticalContentInsets: (top: CGFloat, bottom: CGFloat)? = nil
    var dockedZoom: DockedZoomContext? = nil

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        if let insets = verticalContentInsets, let leading = subviews.first {
            let leadingHeight = leading.sizeThatFits(.unspecified).height
            let height = max(
                insets.top + leadingHeight + insets.bottom,
                subviews.dropFirst().reduce(CGFloat.zero) { max($0, $1.sizeThatFits(.unspecified).height) }
            )
            return CGSize(width: proposal.width ?? 0, height: proposal.height ?? height)
        }
        let naturalHeight = subviews.reduce(CGFloat.zero) { max($0, $1.sizeThatFits(.unspecified).height) }
        return CGSize(width: proposal.width ?? 0, height: proposal.height ?? naturalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        guard subviews.count == 3 else { return }

        let (resolvedRegionLeading, resolvedLeadingInset): (CGFloat, CGFloat) =
            if let zoom = dockedZoom, zoom.transition.kind.isWindowGeometryDriven,
               case let f = zoom.transition.dockedSidebarFraction(for: bounds.size)
        {
            (AppShellLayout.sidebarWidth * f, zoom.collapsedLeadingInset + (zoom.dockedLeadingInset - zoom.collapsedLeadingInset) * f)
        } else {
            (max(0, regionLeadingEdge), leadingInset)
        }
        let regionOriginX = bounds.minX + resolvedRegionLeading
        let regionSize = CGSize(width: max(0, bounds.width - resolvedRegionLeading), height: bounds.height)

        let leadingNaturalSize = subviews[0].sizeThatFits(.unspecified)
        let leadingMinWidth = subviews[0].sizeThatFits(
            ProposedViewSize(width: 0, height: leadingNaturalSize.height)
        ).width
        let centerNaturalSize = subviews[1].sizeThatFits(.unspecified)
        let trailingNaturalSize = subviews[2].sizeThatFits(.unspecified)
        let geometry = WorkbenchAdaptiveHeaderGeometry.resolve(
            containerSize: regionSize, leadingNaturalSize: leadingNaturalSize,
            leadingMinWidth: leadingMinWidth,
            centerNaturalSize: centerNaturalSize, trailingNaturalSize: trailingNaturalSize,
            leadingInset: resolvedLeadingInset, trailingInset: trailingInset,
            minimumGap: minimumGap, keepsCenterOnMidline: keepsCenterOnMidline
        )

        let leadingFittedHeight = subviews[0].sizeThatFits(
            ProposedViewSize(width: geometry.leadingFrame.width, height: leadingNaturalSize.height)
        ).height
        let rowMidY: CGFloat = if let insets = verticalContentInsets {
            bounds.minY + insets.top + leadingFittedHeight / 2
        } else {
            bounds.midY
        }
        subviews[0].place(
            at: CGPoint(x: regionOriginX + geometry.leadingFrame.minX, y: rowMidY - leadingFittedHeight / 2),
            anchor: .topLeading, proposal: ProposedViewSize(width: geometry.leadingFrame.width, height: leadingFittedHeight)
        )
        subviews[1].place(
            at: CGPoint(x: regionOriginX + geometry.centerFrame.minX, y: rowMidY - centerNaturalSize.height / 2),
            anchor: .topLeading, proposal: ProposedViewSize(width: geometry.centerFrame.width, height: centerNaturalSize.height)
        )
        subviews[2].place(
            at: CGPoint(x: regionOriginX + geometry.trailingFrame.minX, y: rowMidY - trailingNaturalSize.height / 2),
            anchor: .topLeading, proposal: ProposedViewSize(width: geometry.trailingFrame.width, height: trailingNaturalSize.height)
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
    var verticalContentInsets: (top: CGFloat, bottom: CGFloat)? = nil
    let leading: Leading
    let center: Center
    let trailing: Trailing

    init(
        leadingInset: CGFloat,
        trailingInset: CGFloat,
        minimumGap: CGFloat = WorkbenchControlMetrics.redesignSpacing3,
        keepsCenterOnMidline: Bool = false,
        verticalContentInsets: (top: CGFloat, bottom: CGFloat)? = nil,
        @ViewBuilder leading: () -> Leading,
        @ViewBuilder center: () -> Center,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.leadingInset = leadingInset
        self.trailingInset = trailingInset
        self.minimumGap = minimumGap
        self.keepsCenterOnMidline = keepsCenterOnMidline
        self.verticalContentInsets = verticalContentInsets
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
            verticalContentInsets: verticalContentInsets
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
    @ObservedObject var sidebarMotion: WorkbenchSidebarMotionState
    let isAppFullscreen: Bool
    let windowGeometryTransition: DiscreteSizeTransition?
    let content: Content
    /// The trailing function region. It holds what belongs to the App rather
    /// than to the page below, so it is the same in every workbench page.
    let trailingContent: TrailingContent
    let centerContent: CenterContent
    let sidebarToggle: SidebarToggle

    init(
        sidebarMotion: WorkbenchSidebarMotionState,
        isAppFullscreen: Bool,
        windowGeometryTransition: DiscreteSizeTransition? = nil,
        @ViewBuilder content: () -> Content,
        @ViewBuilder trailingContent: () -> TrailingContent,
        @ViewBuilder centerContent: () -> CenterContent,
        @ViewBuilder sidebarToggle: () -> SidebarToggle
    ) {
        self.sidebarMotion = sidebarMotion
        self.isAppFullscreen = isAppFullscreen
        self.windowGeometryTransition = windowGeometryTransition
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
            backgroundColor: WorkbenchRedesignColors.NS.bgSurface
        )
        .overlay {
            functionRegion
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(WorkbenchRedesignColors.borderDivider)
                .frame(height: WorkbenchControlMetrics.redesignControlBorderWidth)
                .allowsHitTesting(false)
        }
        .frame(height: WorkbenchControlMetrics.redesignWorkbenchTopbarHeight)
    }

    private var functionRegion: some View {
        WorkbenchAdaptiveHeaderBarLayout(
            regionLeadingEdge: regionLeadingEdge,
            leadingInset: rowLeadingInset,
            trailingInset: WorkbenchControlMetrics.redesignAppTopbarContentTrailingPadding,
            minimumGap: WorkbenchControlMetrics.redesignSpacing3,
            dockedZoom: windowGeometryTransition.flatMap { transition in
                guard transition.kind.isWindowGeometryDriven else { return nil }
                return .init(
                    transition: transition,
                    collapsedLeadingInset: collapsedRowLeadingInset,
                    dockedLeadingInset: WorkbenchControlMetrics.redesignSpacing6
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

    private var dockedFraction: CGFloat {
        min(max(sidebarMotion.dockedFraction, 0), 1)
    }

    /// Where the function region starts: after the docked sidebar segment, or
    /// at the window's leading edge when the sidebar is collapsed or overlaid.
    private var regionLeadingEdge: CGFloat {
        AppShellLayout.sidebarWidth * dockedFraction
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
        collapsedRowLeadingInset + (WorkbenchControlMetrics.redesignSpacing6 - collapsedRowLeadingInset) * dockedFraction
    }

    private var sidebarToggleHandleX: CGFloat {
        isAppFullscreen
            ? AppShellLayout.modeControlsOuterPadding
            : AppShellLayout.collapsedLeadingToggleX
    }
}

