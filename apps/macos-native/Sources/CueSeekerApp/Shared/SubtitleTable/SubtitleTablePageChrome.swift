import AppKit
import CueSeekerCore
import SwiftUI

final class SubtitleTablePageChromeViewportView: NSView, WorkbenchSelectableTextClipViewport, WorkbenchAccessibilityScrollableViewport {
    weak var scrollView: NSScrollView?
    weak var coordinator: SubtitleTableView.Coordinator?

    var textSelectionAssociatedScrollView: NSScrollView? {
        scrollView
    }

    func isOpaqueTextOccluder(_ subview: NSView) -> Bool {
        subview is SubtitleTablePageChromeHostingView
            || subview is SubtitleVirtualTableHeaderView
    }

    func visibleAccessibilityRect(in descendant: NSView) -> CGRect {
        var visibleInSelf = bounds
        if let coordinator,
           let scrollableHost = coordinator.scrollablePageChromeHost,
           descendant.isDescendant(of: scrollableHost),
           let pinnedHost = coordinator.pinnedPageChromeHost
        {
            let unoccludedMaxY = max(bounds.minY, min(bounds.maxY, pinnedHost.frame.minY))
            visibleInSelf = CGRect(
                x: bounds.minX,
                y: bounds.minY,
                width: bounds.width,
                height: max(0, unoccludedMaxY - bounds.minY)
            )
        }
        return descendant.convert(visibleInSelf, from: self)
    }

    func revealAccessibilityDescendant(_ descendant: NSView) {
        guard let coordinator,
              let scrollableHost = coordinator.scrollablePageChromeHost,
              descendant.isDescendant(of: scrollableHost)
        else {
            return
        }
        let visibleRect = visibleAccessibilityRect(in: descendant)
        let clipped = descendant.bounds.intersection(visibleRect)
        if clipped.isNull
            || clipped.height + 0.5 < descendant.bounds.height
            || clipped.width + 0.5 < descendant.bounds.width
        {
            coordinator.scrollToTop()
        }
    }

    override var isFlipped: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }

    override func scrollWheel(with event: NSEvent) {
        guard coordinator?.interfaceLayers?.menuGate.bansScrolling != true else {
            return
        }
        scrollView?.scrollWheel(with: event)
    }
}

typealias SubtitleTableTextCopyRowLoader = @MainActor (Range<Int>) async -> [SubtitleTableRow]?

struct SubtitleTablePageChrome {
    let scrollableHeader: AnyView
    let pinnedHeader: AnyView
    /// Resolved from the chrome's own content width, so a width-dependent
    /// scrollable header keeps the page scroll geometry in step with it.
    let scrollableHeaderHeight: (CGFloat) -> CGFloat
    let pinnedHeaderHeight: CGFloat
    var pinnedHeaderHeightForWidth: ((CGFloat) -> CGFloat)? = nil
    let leadingInset: CGFloat
    let trailingInset: CGFloat
    let bottomInset: CGFloat

    func resolvedPinnedHeaderHeight(forContentWidth contentWidth: CGFloat) -> CGFloat {
        pinnedHeaderHeightForWidth?(contentWidth) ?? pinnedHeaderHeight
    }
}

struct SubtitleTablePageScrollGeometry: Equatable {
    let scrollableHeaderHeight: CGFloat
    let pinnedHeaderHeight: CGFloat
    let tableHeaderHeight: CGFloat
    let bottomInset: CGFloat

    var rowsOriginY: CGFloat {
        scrollableHeaderHeight + pinnedHeaderHeight + tableHeaderHeight
    }

    func scrollableHeaderOriginY(scrollOffset: CGFloat) -> CGFloat {
        -max(0, scrollOffset)
    }

    func pinnedHeaderOriginY(scrollOffset: CGFloat) -> CGFloat {
        max(0, scrollableHeaderHeight - max(0, scrollOffset))
    }

    func tableBodyVisibleRect(
        scrollOffset: CGFloat,
        viewportSize: CGSize
    ) -> CGRect {
        let bodyOrigin = max(0, scrollOffset)
            + pinnedHeaderOriginY(scrollOffset: scrollOffset)
            + pinnedHeaderHeight
            + tableHeaderHeight
        return CGRect(
            x: 0,
            y: bodyOrigin,
            width: max(0, viewportSize.width),
            height: max(
                0,
                viewportSize.height
                    - pinnedHeaderOriginY(scrollOffset: scrollOffset)
                    - pinnedHeaderHeight
                    - tableHeaderHeight
            )
        )
    }

    func documentHeight(rowsHeight: CGFloat, viewportHeight: CGFloat) -> CGFloat {
        max(1, viewportHeight, rowsOriginY + max(0, rowsHeight) + bottomInset)
    }

    func scrollOffsetForRow(localRowY: CGFloat, maximumOffset: CGFloat) -> CGFloat {
        min(
            max(0, maximumOffset),
            max(0, scrollableHeaderHeight + max(0, localRowY))
        )
    }
}

final class SubtitleTablePageChromeHostingView: CueSeekerHostingView<AnyView> {
    weak var scrollView: NSScrollView?
    weak var coordinator: SubtitleTableView.Coordinator?

    override func layout() {
        super.layout()
        layer?.masksToBounds = false
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        if let hit = super.hitTest(point) {
            return hit
        }
        guard !isHidden, alphaValue > 0, let window else {
            return nil
        }
        let windowPoint = superview?.convert(point, to: nil) ?? window.mouseLocationOutsideOfEventStream
        return Self.hitTestExtendedSubviews(in: self, windowPoint: windowPoint)
    }

    private static func hitTestExtendedSubviews(
        in view: NSView,
        windowPoint: NSPoint
    ) -> NSView? {
        for subview in view.subviews.reversed() where !subview.isHidden && subview.alphaValue > 0 {
            if let hit = hitTestExtendedSubviews(in: subview, windowPoint: windowPoint) {
                return hit
            }
            let pointInSuperview = subview.superview?.convert(windowPoint, from: nil) ?? windowPoint
            if let hit = subview.hitTest(pointInSuperview) {
                return hit
            }
        }
        return nil
    }

    override func scrollWheel(with event: NSEvent) {
        guard coordinator?.interfaceLayers?.menuGate.bansScrolling != true else {
            return
        }
        scrollView?.scrollWheel(with: event)
    }
}

extension SubtitleTableView.Coordinator {
    func updatePageChrome(_ pageChrome: SubtitleTablePageChrome?) {
        let previousPinnedHeaderHeight = pinnedHeaderHeight(for: self.pageChrome)
        let nextPinnedHeaderHeight = pinnedHeaderHeight(for: pageChrome)
        let geometryChanged = scrollableHeaderHeight(for: self.pageChrome)
            != scrollableHeaderHeight(for: pageChrome)
            || previousPinnedHeaderHeight != nextPinnedHeaderHeight
            || self.pageChrome?.bottomInset != pageChrome?.bottomInset
        self.pageChrome = pageChrome
        updatePageChromeHosts()
        if geometryChanged {
            resizeDocument()
            if let previousPinnedHeaderHeight,
               let nextPinnedHeaderHeight,
               let scrollView {
                let offset = scrollView.contentView.bounds.minY
                let pinThreshold = scrollableHeaderHeight(for: pageChrome) ?? 0
                if offset >= pinThreshold {
                    let delta = nextPinnedHeaderHeight - previousPinnedHeaderHeight
                    let maximumY = max(
                        0,
                        (documentView?.bounds.height ?? 0)
                            - scrollView.contentView.bounds.height
                    )
                    var origin = scrollView.contentView.bounds.origin
                    origin.y = min(max(0, origin.y + delta), maximumY)
                    scrollView.contentView.scroll(to: origin)
                    scrollView.reflectScrolledClipView(scrollView.contentView)
                }
            }
        }
        layoutPageChrome()
    }

    /// Content width the page chrome is laid out in, after its own insets.
    func pageChromeContentWidth(
        for pageChrome: SubtitleTablePageChrome
    ) -> CGFloat {
        max(
            0,
            (container?.bounds.width ?? 0)
                - max(0, pageChrome.leadingInset)
                - max(0, pageChrome.trailingInset)
        )
    }

    func scrollableHeaderHeight(
        for pageChrome: SubtitleTablePageChrome?
    ) -> CGFloat? {
        guard let pageChrome else { return nil }
        return pageChrome.scrollableHeaderHeight(
            pageChromeContentWidth(for: pageChrome)
        )
    }

    func pinnedHeaderHeight(
        for pageChrome: SubtitleTablePageChrome?
    ) -> CGFloat? {
        guard let pageChrome else { return nil }
        return pageChrome.resolvedPinnedHeaderHeight(
            forContentWidth: pageChromeContentWidth(for: pageChrome)
        )
    }

    var pageScrollGeometry: SubtitleTablePageScrollGeometry? {
        guard let pageChrome else { return nil }
        let contentWidth = pageChromeContentWidth(for: pageChrome)
        return SubtitleTablePageScrollGeometry(
            scrollableHeaderHeight: pageChrome.scrollableHeaderHeight(contentWidth),
            pinnedHeaderHeight: pageChrome.resolvedPinnedHeaderHeight(forContentWidth: contentWidth),
            tableHeaderHeight: currentHeaderHeight,
            bottomInset: pageChrome.bottomInset
        )
    }

    var rowsOriginY: CGFloat {
        pageScrollGeometry?.rowsOriginY ?? 0
    }

    func updatePageChromeHosts() {
        guard let pageChrome,
              let pageChromeViewport,
              let scrollView
        else {
            scrollablePageChromeHost?.removeFromSuperview()
            pinnedPageChromeHost?.removeFromSuperview()
            scrollablePageChromeHost = nil
            pinnedPageChromeHost = nil
            return
        }

        let scrollableRootView = InterfaceLayerHosting.bridgedRootView(
            pageChrome.scrollableHeader,
            layers: interfaceLayers,
            context: interfaceLayerContext,
            workbenchAccessibility: workbenchAccessibility,
            workbenchAccessibilityScope: accessibilityScope,
            workbenchAccessibilitySection: accessibilityBaseSection,
            workbenchAccessibilityGroup: 0
        )
        if let scrollablePageChromeHost {
            scrollablePageChromeHost.coordinator = self
            scrollablePageChromeHost.rootView = scrollableRootView
        } else {
            let host = SubtitleTablePageChromeHostingView(
                rootView: scrollableRootView
            )
            host.coordinator = self
            host.scrollView = scrollView
            host.wantsLayer = true
            host.layer?.masksToBounds = false
            pageChromeViewport.addSubview(host)
            scrollablePageChromeHost = host
        }

        let pinnedRootView = InterfaceLayerHosting.bridgedRootView(
            pageChrome.pinnedHeader,
            layers: interfaceLayers,
            context: interfaceLayerContext,
            workbenchAccessibility: workbenchAccessibility,
            workbenchAccessibilityScope: accessibilityScope,
            workbenchAccessibilitySection: accessibilityBaseSection + 1,
            workbenchAccessibilityGroup: 0
        )
        if let pinnedPageChromeHost {
            pinnedPageChromeHost.coordinator = self
            pinnedPageChromeHost.rootView = pinnedRootView
        } else {
            let host = SubtitleTablePageChromeHostingView(
                rootView: pinnedRootView
            )
            host.coordinator = self
            host.scrollView = scrollView
            pageChromeViewport.addSubview(host)
            pinnedPageChromeHost = host
        }

        if let headerView, headerView.superview !== pageChromeViewport {
            pageChromeViewport.addSubview(headerView)
        }
        if let pinnedPageChromeHost, let scrollablePageChromeHost {
            let subviews = pageChromeViewport.subviews
            let expectedOrderMatches: Bool
            if let headerView {
                expectedOrderMatches = subviews.count == 3
                    && subviews[0] === headerView
                    && subviews[1] === scrollablePageChromeHost
                    && subviews[2] === pinnedPageChromeHost
            } else {
                expectedOrderMatches = subviews.count == 2
                    && subviews[0] === scrollablePageChromeHost
                    && subviews[1] === pinnedPageChromeHost
            }
            if !expectedOrderMatches {
                pageChromeViewport.addSubview(
                    pinnedPageChromeHost,
                    positioned: .above,
                    relativeTo: nil
                )
                pageChromeViewport.addSubview(
                    scrollablePageChromeHost,
                    positioned: .below,
                    relativeTo: pinnedPageChromeHost
                )
            }
        }
    }

    func layoutPageChrome() {
        guard let pageChrome,
              let geometry = pageScrollGeometry,
              let container,
              let scrollView,
              let headerView,
              let scrollablePageChromeHost,
              let pinnedPageChromeHost
        else {
            return
        }

        let scrollOffset = scrollView.contentView.bounds.minY
        let inset = max(0, pageChrome.leadingInset)
        let contentWidth = max(
            0,
            container.bounds.width - inset - max(0, pageChrome.trailingInset)
        )
        scrollablePageChromeHost.frame = CGRect(
            x: inset,
            y: geometry.scrollableHeaderOriginY(scrollOffset: scrollOffset),
            width: contentWidth,
            height: geometry.scrollableHeaderHeight
        )
        let pinnedOriginY = geometry.pinnedHeaderOriginY(
            scrollOffset: scrollOffset
        )
        pinnedPageChromeHost.frame = CGRect(
            x: inset,
            y: pinnedOriginY,
            width: contentWidth,
            height: geometry.pinnedHeaderHeight
        )
        headerView.isHidden = !showsHeader
        headerView.frame = CGRect(
            x: inset,
            y: pinnedOriginY + geometry.pinnedHeaderHeight,
            width: contentWidth,
            height: currentHeaderHeight
        )
        outlineOverlayView?.needsDisplay = true
    }

    func refreshPageScrollPresentation() {
        layoutPageChrome()
        pageScrollbar?.metricsDidChange()
        invalidateVisibleDocument()
    }

    func tableOutlineFrameInContainer() -> CGRect? {
        guard showsHeader,
              rowCount > 0,
              let container,
              let headerView,
              !headerView.isHidden,
              let scrollView,
              let documentView
        else {
            return nil
        }
        let headerFrame = container.convert(headerView.bounds, from: headerView)
        let scrollFrame = container.convert(scrollView.bounds, from: scrollView)
        let rowsBottomInDocument = rowsOriginY + rowHeightCache.totalHeight
        let rowsBottomInContainer = container.convert(
            CGPoint(x: 0, y: rowsBottomInDocument),
            from: documentView
        ).y
        let minY = headerFrame.minY
        let maxY = min(
            scrollFrame.maxY,
            max(headerFrame.maxY, rowsBottomInContainer)
        )
        guard maxY > minY, headerFrame.width > 0 else {
            return nil
        }
        let rawRect = CGRect(
            x: headerFrame.minX,
            y: minY,
            width: headerFrame.width,
            height: maxY - minY
        )
        let clipped = rawRect.intersection(container.bounds)
        return clipped.isNull || clipped.width <= 0 || clipped.height <= 0 ? nil : clipped
    }
}
