import AppKit
import SwiftUI

// MARK: - Menu Layout Metrics & Hosting

/// The measurements every menu shares.
enum MenuMetrics {
    /// The ring of space between a menu's edge and its items.
    ///
    /// It no longer stands in for the scrollbar's width. A menu that scrolls
    /// widens by `scrollbarStrip` instead, so this is the gap the items keep
    /// from the menu's edge when nothing scrolls and the gap they keep from the
    /// scrollbar when something does — the same distance either way.
    static let padding: CGFloat = 6

    /// What a menu's scrollbar keeps clear of the menu's own edge, on every
    /// side of its track.
    static let scrollbarOuterGap: CGFloat = 6

    /// How much wider a menu gets while its scrollbar is up: the scrollbar and
    /// the gap outside it. The items keep the width they had.
    static let scrollbarStrip: CGFloat = TableScrollbarPrimitiveMetrics.size
        + scrollbarOuterGap

    /// How tall a menu may grow before its content starts scrolling instead.
    static let maximumHeight: CGFloat = 480

    /// Shared panel size calculation reserving `scrollbarStrip` width when
    /// padded content overflows `floor(maximumHeight)`.
    static func panelSize(
        itemStackWidth: CGFloat,
        contentHeight: CGFloat,
        maximumHeight: CGFloat = maximumHeight
    ) -> CGSize {
        let unclippedHeight = ceil(contentHeight) + padding * 2
        let reservesStrip = unclippedHeight > floor(maximumHeight)
        let width = ceil(itemStackWidth)
            + padding * 2
            + (reservesStrip ? scrollbarStrip : 0)
        let height = max(0, min(unclippedHeight, floor(maximumHeight)))
        return CGSize(width: width, height: height)
    }
}

/// Lays a menu's items inside the menu's padding, and reserves the strip its
/// scrollbar needs when — and only when — the items outgrow the cap.
///
/// The reservation belongs here rather than around the scroll view. The
/// scrollbar is drawn against the scroll view's own trailing edge, so the room
/// it needs has to come out of the item stack; taking it off the menu's width
/// afterwards would leave the scrollbar sitting over the items. An item's
/// height does not depend on the room reserved beside it, so measuring once is
/// enough and nothing oscillates.
struct MenuItemStack: Layout {
    let padding: CGFloat
    let strip: CGFloat
    let cap: CGFloat
    var fixedWidth: CGFloat? = nil

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        guard let subview = subviews.first else {
            return .zero
        }
        if let fixedWidth {
            let resolvedMenuWidth = proposal.width ?? fixedWidth
            let (_, contentHeight) = resolvedWrappedLayout(
                for: subview,
                menuWidth: resolvedMenuWidth
            )
            return CGSize(
                width: resolvedMenuWidth,
                height: contentHeight + 2 * padding
            )
        }
        let wanted = subview.sizeThatFits(.unspecified)
        let contentWidth = ceil(wanted.width)
        let contentHeight = ceil(wanted.height)
        return CGSize(
            width: contentWidth + 2 * padding + reserve(forContentHeight: contentHeight),
            height: contentHeight + 2 * padding
        )
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        guard let subview = subviews.first else {
            return
        }
        if fixedWidth != nil {
            let (itemWidth, contentHeight) = resolvedWrappedLayout(
                for: subview,
                menuWidth: bounds.width
            )
            subview.place(
                at: CGPoint(x: bounds.minX + padding, y: bounds.minY + padding),
                anchor: .topLeading,
                proposal: ProposedViewSize(
                    width: itemWidth,
                    height: contentHeight
                )
            )
            return
        }
        let wanted = subview.sizeThatFits(.unspecified)
        let contentHeight = ceil(wanted.height)
        let reserved = reserve(forContentHeight: contentHeight)
        subview.place(
            at: CGPoint(x: bounds.minX + padding, y: bounds.minY + padding),
            anchor: .topLeading,
            proposal: ProposedViewSize(
                width: max(0, bounds.width - 2 * padding - reserved),
                height: contentHeight
            )
        )
    }

    private func resolvedWrappedLayout(
        for subview: LayoutSubview,
        menuWidth: CGFloat
    ) -> (itemWidth: CGFloat, contentHeight: CGFloat) {
        let unreservedWidth = max(0, menuWidth - 2 * padding)
        let unreservedHeight = ceil(
            subview.sizeThatFits(ProposedViewSize(width: unreservedWidth, height: nil)).height
        )
        guard unreservedHeight + 2 * padding > floor(cap) else {
            return (unreservedWidth, unreservedHeight)
        }
        let reservedWidth = max(0, menuWidth - 2 * padding - strip)
        let reservedHeight = ceil(
            subview.sizeThatFits(ProposedViewSize(width: reservedWidth, height: nil)).height
        )
        return (reservedWidth, reservedHeight)
    }

    private func reserve(forContentHeight height: CGFloat) -> CGFloat {
        height + 2 * padding > floor(cap) ? strip : 0
    }
}

/// Makes a menu as tall as its content, and no taller than the cap.
///
/// A `maxHeight` frame cannot do this. `maxHeight` means "you may grow this
/// large", so a menu sitting in a full-page overlay — every card's right-click
/// menu — grew straight to the cap no matter how few items it had. The menus
/// hung off an AppKit host escaped it only because nothing offers them a height
/// to grow into.
///
/// So the content is asked how tall it wants to be, and is then given that,
/// or the cap, whichever is smaller. The scroll view inside is handed a
/// definite height either way: its own content's height, in which case there is
/// nothing to scroll, or the cap, in which case it scrolls.
struct MenuHeightCap: Layout {
    let height: CGFloat
    var fixedWidth: CGFloat? = nil

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        guard let subview = subviews.first else {
            return .zero
        }
        if let fixedWidth {
            let resolvedWidth = proposal.width ?? fixedWidth
            let wanted = subview.sizeThatFits(ProposedViewSize(width: resolvedWidth, height: nil))
            return CGSize(
                width: resolvedWidth,
                height: max(0, min(ceil(wanted.height), floor(height)))
            )
        }
        let wanted = subview.sizeThatFits(.unspecified)
        return CGSize(
            width: ceil(wanted.width),
            height: max(0, min(ceil(wanted.height), floor(height)))
        )
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        guard let subview = subviews.first else {
            return
        }
        subview.place(
            at: CGPoint(x: bounds.minX, y: bounds.minY),
            anchor: .topLeading,
            proposal: ProposedViewSize(bounds.size)
        )
    }
}

// MARK: - Popover Menu Rows & Panels

struct WorkbenchPopoverRow: View {
    let title: String
    var isSelected = false
    var isHighlighted = false
    var isRowHovered = false
    var isAccessibilityFocused = false
    var icon: AppIcon?
    var iconWeight: AppIconWeight?
    var showsCheckmarkSlot = true
    var isEnabled = true
    var isDestructive = false
    var action: (() -> Void)? = nil
    var trailingIcon: AppIcon?
    var onHoverChange: ((Bool) -> Void)?
    @State private var isHovered = false

    var body: some View {
        if let action {
            Button(action: {
                DebugInteractionLatencyProbe.measureMenuItemAction(
                    menuID: "popover_row",
                    item: title,
                    action
                )
            }) {
                label
            }
            .buttonStyle(StaticButtonStyle())
            .disabled(!isEnabled)
            .focusable(false)
        } else {
            label
        }
    }

    private var label: some View {
        HStack(spacing: WorkbenchControlMetrics.redesignSpacing2) {
            if showsCheckmarkSlot {
                if isSelected {
                    AppIconImage(.check, size: WorkbenchControlMetrics.redesignMenuItemSymbolFontSizeMacOS)
                        .frame(width: WorkbenchControlMetrics.redesignMenuItemSymbolFontSizeMacOS, height: WorkbenchControlMetrics.redesignMenuItemSymbolFontSizeMacOS)
                        .foregroundStyle(iconColor)
                } else {
                    Color.clear
                        .frame(width: WorkbenchControlMetrics.redesignMenuItemSymbolFontSizeMacOS, height: WorkbenchControlMetrics.redesignMenuItemSymbolFontSizeMacOS)
                }
            }

            // Every menu glyph is drawn in the same square box, so the slot is
            // that box: a wider slot would only widen the gap before the label.
            if let icon {
                AppIconImage(
                    icon,
                    size: WorkbenchControlMetrics.redesignMenuItemSymbolFontSizeMacOS,
                    weight: iconWeight
                )
                    .foregroundStyle(iconColor)
                    .frame(
                        width: WorkbenchControlMetrics.redesignMenuItemSymbolFontSizeMacOS,
                        height: WorkbenchControlMetrics.redesignMenuItemSymbolFontSizeMacOS
                    )
            }

            Text(title)
                .font(.system(size: WorkbenchControlMetrics.redesignFontSizeTable, weight: .regular))
                .foregroundStyle(labelColor)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

            Spacer(minLength: 0)

            if let trailingIcon {
                AppIconImage(
                    trailingIcon,
                    size: WorkbenchControlMetrics.redesignMenuItemSymbolFontSizeMacOS
                )
                    .foregroundStyle(iconColor)
                    // No fixed width: a lone trailing glyph centred in a
                    // wider slot would leave the space after it reading wider
                    // than the space before the leading icon.
                    .frame(height: WorkbenchControlMetrics.redesignMenuItemSymbolFontSizeMacOS)
            }
        }
        .foregroundStyle(labelColor)
        .padding(.leading, WorkbenchControlMetrics.redesignMenuItemHorizontalPadding)
        .padding(.trailing, redesignTrailingPadding)
        .frame(height: WorkbenchControlMetrics.redesignMenuItemHeight)
        .background(
            RoundedRectangle(
                cornerRadius: WorkbenchControlMetrics.redesignMenuItemRadius,
                style: .continuous
            )
            .fill(rowBackground)
        )
        .overlay(
            Group {
                if isAccessibilityFocused {
                    RoundedRectangle(
                        cornerRadius: WorkbenchControlMetrics.redesignMenuItemRadius
                            + WorkbenchControlMetrics.redesignFocusRingPathExpansion,
                        style: .continuous
                    )
                    .stroke(
                        WorkbenchRedesignColors.focusRing,
                        lineWidth: WorkbenchControlMetrics.redesignFocusRingWidth
                    )
                    .padding(-WorkbenchControlMetrics.redesignFocusRingPathExpansion)
                    .allowsHitTesting(false)
                }
            }
        )
        .contentShape(Rectangle())
        .onPointerHover(ignoresLayerFreeze: true) { inside in
            onHoverChange?(inside)
            isHovered = isEnabled && inside
        }
    }

    /// A trailing icon sits closer to the edge than trailing text does, so the
    /// two sides of the row read as equally spaced.
    private var redesignTrailingPadding: CGFloat {
        trailingIcon == nil
            ? WorkbenchControlMetrics.redesignMenuItemHorizontalPadding
            : WorkbenchControlMetrics.redesignMenuItemTrailingIconPadding
    }

    private var rowBackground: Color {
        guard isEnabled else { return .clear }
        if isHighlighted || isRowHovered {
            return isDestructive
                ? WorkbenchRedesignColors.dangerBgHover
                : WorkbenchRedesignColors.bgHover
        }
        return .clear
    }

    private var labelColor: Color {
        guard isEnabled else { return WorkbenchRedesignColors.textDisabled }
        return isDestructive
            ? WorkbenchRedesignColors.dangerText
            : WorkbenchRedesignColors.textPrimary
    }

    private var iconColor: Color {
        guard isEnabled else { return WorkbenchRedesignColors.textDisabled }
        return isDestructive
            ? WorkbenchRedesignColors.dangerText
            : WorkbenchRedesignColors.textPrimary
    }
}

/// Menu Divider.
///
/// Its ends line up with where the items' content starts, and it keeps room
/// above and below itself, so it reads as a break between two groups rather
/// than as an underline belonging to the row above it.
///
/// The inset is written as the distance from the menu's edge and then given
/// back the menu's padding, because the divider is laid out inside the item
/// stack, which that padding has already moved in.
struct WorkbenchMenuDivider: View {
    var surface: MenuSurface = .workbench

    var body: some View {
        Group {
            if surface == .playerChrome {
                Rectangle()
                    .fill(PlaybackTheme.menuDivider)
                    .frame(height: WorkbenchControlMetrics.redesignControlBorderWidth)
            } else {
                Divider()
            }
        }
        .padding(
            .horizontal,
            WorkbenchControlMetrics.redesignMenuDividerInset - MenuMetrics.padding
        )
        .padding(.vertical, WorkbenchControlMetrics.redesignMenuDividerGap)
    }
}

/// The surface a menu is drawn on. Player Chrome menus sit over the video and
/// keep the Player Speed Menu's look.
enum MenuSurface {
    case workbench
    case playerChrome
}

struct WorkbenchPopoverPanel<Content: View>: View {
    var surface = MenuSurface.workbench
    /// How tall the panel may grow. It is the menu's own cap by default; a menu
    /// that opened on a side with less room than that is given the room it has,
    /// and scrolls whatever no longer fits.
    var maximumHeight: CGFloat = MenuMetrics.maximumHeight
    /// Optional fixed menu width for multi-line wrapped items such as paired file names.
    var fixedWidth: CGFloat? = nil
    /// Optional checked radio item position to center without animation on open
    /// when the menu overflows its available height and no keyboard highlight is active.
    var checkedPosition: Int? = nil
    /// Optional scroll controller for menus with fixed-height virtualized rows.
    var scrollController: WorkbenchScrollViewController? = nil
    /// Maps a menu item position to its vertical range inside the scroll document
    /// so virtualized menus can center and reveal off-slice rows without `.id(position)`.
    var rowVerticalRange: ((_ position: Int, _ includeEdgePadding: Bool) -> (minY: CGFloat, maxY: CGFloat))? = nil
    /// The open menu's highlight. Keeping the highlighted item visible belongs
    /// to the surface every menu shares, not to each menu: a menu that grows
    /// past the cap then reveals its highlight without doing anything itself,
    /// and a menu that never scrolls is unaffected. Non-virtualized menus mark
    /// selectable rows with `.workbenchMenuRow(_:)`; virtualized menus supply
    /// `rowVerticalRange` + `scrollController`.
    @ObservedObject var highlight: MenuHighlightModel
    @ViewBuilder var content: () -> Content
    @State private var defaultScrollController = WorkbenchScrollViewController()

    private var resolvedScrollController: WorkbenchScrollViewController {
        scrollController ?? defaultScrollController
    }

    var body: some View {
        let isPlayerChrome = surface == .playerChrome
        let cornerRadius: CGFloat = WorkbenchControlMetrics.redesignMenuRadius
        // The scroll view spans the whole panel, and the item stack inside it
        // both applies the menu's padding and reserves the strip the scrollbar
        // needs — but only once the items outgrow the cap, so a menu that does
        // not scroll spends nothing on a scrollbar that never appears. The cap
        // makes the menu its items' own height until they pass it; width stays
        // whatever the items need, plus that strip when it is reserved.
        sizedPanel(isPlayerChrome: isPlayerChrome)
        .background(
            Group {
                if isPlayerChrome {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(PlaybackTheme.menuBackground)
                        .shadow(
                            color: PlaybackTheme.overlayShadowColor,
                            radius: PlaybackTheme.overlayShadowRadius,
                            y: PlaybackTheme.overlayShadowYOffset
                        )
                } else {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(WorkbenchRedesignColors.bgPopover)
                        .shadowToken(
                            WorkbenchRedesignColors.shadowPopover,
                            cornerRadius: cornerRadius
                        )
                }
            }
        )
        .overlay(
            Group {
                if !isPlayerChrome {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            WorkbenchRedesignColors.borderControl,
                            lineWidth: 1.0
                        )
                }
            }
        )
        // The item highlighted when the menu opens can already be out of
        // reach — `Save to Excerpt` opens on the list saved to most
        // recently — so opening reveals it the same way a keyboard move
        // does. The wheel and the scrollbar bump neither signal, so they
        // never pull the menu back to the highlight.
        .onAppear {
            if let position = highlight.revealPosition {
                resolvedScrollController.scroll(
                    to: scrollTarget(for: position, includeEdgePadding: true),
                    alignment: .minimal
                )
            } else if let checkedPosition {
                resolvedScrollController.scroll(
                    to: scrollTarget(for: checkedPosition, includeEdgePadding: false),
                    alignment: .centered
                )
            }
        }
        .onChange(of: highlight.keyboardMoveCount) { _ in
            guard let position = highlight.revealPosition else { return }
            resolvedScrollController.scroll(
                to: scrollTarget(for: position, includeEdgePadding: true),
                alignment: .minimal
            )
        }
    }

    @ViewBuilder
    private func sizedPanel(isPlayerChrome: Bool) -> some View {
        let panel = MenuHeightCap(height: maximumHeight, fixedWidth: fixedWidth) {
            WorkbenchScrollView(
                scrollbarInset: MenuMetrics.scrollbarOuterGap,
                scrollbarAppearanceMode: isPlayerChrome ? .playerChrome : .inherited,
                ignoresLayerFreeze: true,
                controller: resolvedScrollController
            ) {
                MenuItemStack(
                    padding: MenuMetrics.padding,
                    strip: MenuMetrics.scrollbarStrip,
                    cap: maximumHeight,
                    fixedWidth: fixedWidth
                ) {
                    content()
                }
            }
        }
        if let fixedWidth {
            panel.frame(width: fixedWidth)
        } else {
            panel.fixedSize(horizontal: true, vertical: false)
        }
    }

    private func scrollTarget(
        for position: Int,
        includeEdgePadding: Bool
    ) -> WorkbenchScrollViewController.ScrollTarget {
        if let rowVerticalRange {
            let range = rowVerticalRange(position, includeEdgePadding)
            return .range(minY: range.minY, maxY: range.maxY)
        }
        return .row(position, edgePadding: includeEdgePadding ? MenuMetrics.padding : 0)
    }
}

struct WorkbenchCardMenuItem: Identifiable {
    let title: String
    var icon: AppIcon? = nil
    var isEnabled: Bool = true
    var isDestructive: Bool = false
    let action: () -> Void

    var id: String {
        title
    }
}

/// Shared menu presentation state whose equality depends solely on single-open `id`,
/// keeping an already open menu pinned even when its source card unmounts (for example L-06.10).
struct WorkbenchCardMenuPresentation: Identifiable, Equatable {
    let id = UUID()
    let ownerID: String
    let anchor: WorkbenchPopoverAnchor
    let items: [WorkbenchCardMenuItem]

    var isButtonAnchored: Bool {
        anchor.isButtonAnchored
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id
    }
}

@MainActor
protocol WorkbenchRightClickSurfaceView: NSView {
    var rightClickRank: Int { get }
    var rightClickInterfaceLayers: InterfaceLayerRegistry? { get }
    var rightClickInterfaceLayer: InterfaceLayer? { get }
    func rightClickHitLocalPoint(for event: NSEvent, in window: CueSeekerWindow, windowPoint: CGPoint) -> CGPoint?
    func invokeRightClick(at windowPoint: CGPoint)
}

struct WorkbenchCardRightClickMonitor: NSViewRepresentable {
    private static let registeredSurfaces = NSHashTable<NSView>.weakObjects()

    @MainActor
    static func registerSurface(_ view: any WorkbenchRightClickSurfaceView) {
        registeredSurfaces.add(view)
    }

    @MainActor
    static func unregisterSurface(_ view: NSView) {
        registeredSurfaces.remove(view)
    }

    let isEnabled: Bool
    var interfaceLayers: InterfaceLayerRegistry? = nil
    var layer: InterfaceLayer? = nil
    var sublayer: InterfaceSublayer? = nil
    let onRightClick: (CGPoint) -> Void

    func makeNSView(context _: Context) -> MonitoringView {
        MonitoringView()
    }

    func updateNSView(_ nsView: MonitoringView, context _: Context) {
        nsView.update(
            isEnabled: isEnabled,
            interfaceLayers: interfaceLayers,
            layer: layer,
            sublayer: sublayer,
            onRightClick: onRightClick
        )
    }

    static func dismantleNSView(_ nsView: MonitoringView, coordinator _: Void) {
        unregisterSurface(nsView)
    }

    @MainActor
    static func dispatchRightMouseDown(_ event: NSEvent, in window: CueSeekerWindow) -> Bool {
        guard !window.isSizeTransitionFrozen() else {
            return false
        }
        let windowPoint = event.locationInWindow
        var bestMatch: (view: any WorkbenchRightClickSurfaceView, localPoint: CGPoint, rank: Int)?
        for object in registeredSurfaces.allObjects {
            guard let view = object as? any WorkbenchRightClickSurfaceView,
                  let localPoint = view.rightClickHitLocalPoint(
                      for: event,
                      in: window,
                      windowPoint: windowPoint
                  )
            else {
                continue
            }
            let rank = view.rightClickRank
            if let current = bestMatch, rank <= current.rank {
                continue
            }
            bestMatch = (view, localPoint, rank)
        }
        guard let bestMatch else {
            return false
        }
        PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
        if PointerHoverScrollState.shared.isScrolling {
            PointerHoverScrollState.shared.settleScroll()
        }
        PointerHoverSession.resyncHoverForMenuRelay(
            on: bestMatch.view.rightClickInterfaceLayer ?? .workbenchPage,
            in: bestMatch.view.rightClickInterfaceLayers
        )
        bestMatch.view.invokeRightClick(at: bestMatch.view.convert(bestMatch.localPoint, to: nil))
        return true
    }

    final class MonitoringView: NSView, WorkbenchRightClickSurfaceView {
        private var isEnabled = false
        private weak var interfaceLayers: InterfaceLayerRegistry?
        private var interfaceLayer: InterfaceLayer?
        private var interfaceSublayer: InterfaceSublayer?
        private var onRightClick: ((CGPoint) -> Void)?

        var rightClickRank: Int { interfaceLayer?.rawValue ?? Int.min }
        var rightClickInterfaceLayers: InterfaceLayerRegistry? { interfaceLayers }
        var rightClickInterfaceLayer: InterfaceLayer? { interfaceLayer }

        func rightClickHitLocalPoint(for event: NSEvent, in window: CueSeekerWindow, windowPoint: CGPoint) -> CGPoint? {
            hitLocalPoint(for: event, in: window, windowPoint: windowPoint)
        }

        func invokeRightClick(at windowPoint: CGPoint) {
            onRightClick?(windowPoint)
        }

        override var isFlipped: Bool {
            true
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }

        func update(
            isEnabled: Bool,
            interfaceLayers: InterfaceLayerRegistry?,
            layer: InterfaceLayer?,
            sublayer: InterfaceSublayer?,
            onRightClick: @escaping (CGPoint) -> Void
        ) {
            self.isEnabled = isEnabled
            self.interfaceLayers = interfaceLayers
            self.interfaceLayer = layer
            self.interfaceSublayer = sublayer
            self.onRightClick = onRightClick
            updateRegistration()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            updateRegistration()
        }

        private func updateRegistration() {
            if isEnabled, window != nil {
                WorkbenchCardRightClickMonitor.registerSurface(self)
            } else {
                WorkbenchCardRightClickMonitor.unregisterSurface(self)
            }
        }

        private func hitLocalPoint(
            for event: NSEvent,
            in window: CueSeekerWindow,
            windowPoint: CGPoint
        ) -> CGPoint? {
            guard isEnabled,
                  self.window === window,
                  event.window === window,
                  !isHiddenOrHasHiddenAncestor
            else {
                return nil
            }
            if let interfaceLayers, let interfaceLayer {
                let effectiveSublayer = interfaceSublayer ?? .content
                if interfaceLayers.isCovered(interfaceLayer)
                    || interfaceLayers.isPointOccluded(
                        windowPoint,
                        on: interfaceLayer,
                        sublayer: effectiveSublayer
                    )
                {
                    return nil
                }
            }
            if let mainWindow = window as? CueSeekerMainWindow,
               mainWindow.isBehindDialog(self)
            {
                return nil
            }

            let localPoint = convert(windowPoint, from: nil)
            guard bounds.intersection(visibleRect).contains(localPoint) else {
                return nil
            }
            return localPoint
        }
    }
}

struct WorkbenchCardMenuPopover: View {
    let items: [WorkbenchCardMenuItem]
    @ObservedObject var highlight: MenuHighlightModel
    var maximumHeight: CGFloat = MenuMetrics.maximumHeight
    var minWidth: CGFloat = 160
    let onDismiss: () -> Void

    var body: some View {
        WorkbenchPopoverPanel(
            maximumHeight: maximumHeight,
            highlight: highlight
        ) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { position, item in
                    WorkbenchPopoverRow(
                        title: item.title,
                        isHighlighted: highlight.isSelected(position),
                        isRowHovered: highlight.isHovered(position),
                        isAccessibilityFocused: highlight.isAccessibilityFocused(position),
                        icon: item.icon,
                        showsCheckmarkSlot: false,
                        isEnabled: item.isEnabled,
                        isDestructive: item.isDestructive,
                        action: {
                            onDismiss()
                            item.action()
                        },
                        onHoverChange: { isHovered in
                            highlight.noteHover(isHovered, at: position)
                        }
                    )
                    .workbenchMenuRow(position)
                }
            }
            .frame(minWidth: minWidth, alignment: .leading)
        }
        .fixedSize(horizontal: true, vertical: false)
    }
}

// MARK: - Submenu Trigger Frame Probe

private enum MenuSubmenuTriggerCoordinateSpace {
    static let name = "CueSeeker.MenuSubmenuTrigger"
}

private struct MenuSubmenuItemFramePreferenceKey<Parent: Hashable>: PreferenceKey {
    static var defaultValue: [Parent: CGRect] { [:] }

    static func reduce(
        value: inout [Parent: CGRect],
        nextValue: () -> [Parent: CGRect]
    ) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

extension View {
    /// Records a parent submenu-trigger row's frame relative to the enclosing
    /// `.workbenchSubmenuTriggerContainer(state:)` panel.
    func workbenchSubmenuTriggerFrame<Parent: Hashable>(_ action: Parent) -> some View {
        background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: MenuSubmenuItemFramePreferenceKey<Parent>.self,
                    value: [action: proxy.frame(in: .named(MenuSubmenuTriggerCoordinateSpace.name))]
                )
            }
        )
    }

    /// Collects submenu-trigger frames inside a parent `WorkbenchPopoverPanel`
    /// and feeds them to `state`.
    func workbenchSubmenuTriggerContainer<Parent: Hashable>(
        state: MenuSubmenuState<Parent>
    ) -> some View {
        coordinateSpace(name: MenuSubmenuTriggerCoordinateSpace.name)
            .onPreferenceChange(MenuSubmenuItemFramePreferenceKey<Parent>.self) {
                state.updateParentItemFrames($0)
            }
    }
}

// MARK: - Self-Contained Popover Host

/// Placement containment strategy for `.workbenchPopover`.
enum WorkbenchPopoverBoundary: Equatable {
    /// Flip and edge-slide within the enclosing visible viewport.
    case viewport
    /// Strictly place below or above the anchor and shrink `maximumHeight` to
    /// the larger vertical room when neither single side fits whole.
    case dropdown(edgeInset: CGFloat = WorkbenchControlMetrics.redesignSpacing2)
    /// Lock strictly below the anchor down to `container.maxY - bottomInset`.
    case belowAnchor(bottomInset: CGFloat = 0)
    /// Constrain above the anchor between `topInset` and `anchor.minY - gap`,
    /// inset horizontally by `horizontalInset` (Player Chrome menus).
    case stageAboveAnchor(
        topInset: CGFloat = WorkbenchControlMetrics.redesignAppTopbarHeight,
        horizontalInset: CGFloat = PlaybackChromeMetrics.chromeHorizontalPadding
    )
}

/// Measured anchor and height constraints supplied to a popover's SwiftUI view.
struct WorkbenchPopoverLayout: Equatable {
    let anchorWidth: CGFloat
    let maximumHeight: CGFloat
    var wrappedItemWidth: CGFloat? = nil
}

/// Anchor input for `.workbenchPopover`.
enum WorkbenchPopoverAnchor {
    /// Live control probe handle; resolves both placement anchor and `MenuGate`'s `anchorFrame` (`Open` state).
    case handle(MenuAnchorHandle)
    /// Window-coordinate point (`0×0` placement rectangle, e.g. card right-click); `MenuGate`'s `anchorFrame` stays `nil`.
    case windowPoint(CGPoint)
    /// Pre-resolved host-coordinate rectangle used directly as `menuFrame` without offscreen measurement; `anchorFrame` stays `nil`.
    case hostFrame(CGRect)
    /// Live window-coordinate rectangle whose opening direction stays locked
    /// via pure translation (`MenuPlacement.followingFrame`) across scroll or
    /// relayout; optional `anchorControl` provides the visible trigger rect to
    /// `MenuGate` for `Open`/`Pressed` handling.
    case dynamicWindowRect(
        placement: @MainActor () -> CGRect?,
        anchorControl: (@MainActor () -> CGRect?)? = nil
    )

    var isButtonAnchored: Bool {
        if case .handle = self { return true }
        return false
    }
}

/// Declarative per-open configuration evaluated from an unwrapped active item.
struct WorkbenchPopoverConfiguration {
    let anchor: WorkbenchPopoverAnchor
    var kind: MenuGate.Kind = .cardMenu
    var gap: CGFloat = WorkbenchControlMetrics.redesignSpacing1
    var edgeInset: CGFloat = 0
    var boundary: WorkbenchPopoverBoundary = .viewport
    var shrinksToFit: Bool = true
    var prefersTrailingAlignment: Bool = false
    var maximumHeight: CGFloat = MenuMetrics.maximumHeight
    var selectablePositions: [Int] = []
    var allPositions: [Int]? = nil
    var initiallySuppressed: Bool = false
    var marksPlayerInteractiveRegion: Bool = false
    var telemetry: (menuID: String, trigger: String)? = nil
    var measureSize: ((_ maximumHeight: CGFloat, _ anchorWidth: CGFloat) -> CGSize)? = nil
    var resolveWrappedSizeAndLayout: ((_ roomWidth: CGFloat, _ boundsHeight: CGFloat, _ anchorWidth: CGFloat) -> (size: CGSize, layout: WorkbenchPopoverLayout))? = nil
    var onActivate: ((Int) -> Void)? = nil
    var handleKey: ((_ keyCode: UInt16, _ isRepeat: Bool, _ highlight: MenuHighlightModel, _ dismiss: @escaping () -> Void) -> Bool)? = nil
    var onDismiss: (() -> Void)? = nil
}

/// Declarative configuration for a single-level submenu attached to `.workbenchPopover`.
struct WorkbenchPopoverSubmenuConfiguration<SubmenuParent: Hashable> {
    let selectablePositions: (SubmenuParent) -> [Int]
    var allPositions: ((SubmenuParent) -> [Int]?)? = nil
    var initiallySuppressed: Bool = true
    let submenuTriggerForPosition: (_ position: Int) -> SubmenuParent?
    var onActivateParent: ((Int) -> Void)? = nil
    let onActivateSubmenu: (_ parent: SubmenuParent, _ position: Int) -> Void
    var resolveSubmenuLayout: ((
        _ parentMenuFrame: CGRect,
        _ triggerFrame: CGRect,
        _ visibleRect: CGRect,
        _ openParent: SubmenuParent,
        _ highlight: MenuHighlightModel
    ) -> (frame: CGRect, layout: WorkbenchPopoverLayout))? = nil
}

private struct PresentedPopoverToken: Identifiable, Equatable {
    var id: Bool { true }
}

private enum NoPopoverSubmenuParent: Hashable {
    case none
}

extension View {
    /// Presents a self-contained single-level menu or popover over the host
    /// container using pure SwiftUI rendering, synchronous highlight readiness,
    /// `InterfaceLayer` ownership, and `MenuGate` modality.
    func workbenchPopover<Item: Identifiable & Equatable, MenuContent: View>(
        item: Binding<Item?>,
        owner: InterfaceLayer? = nil,
        menuGate: MenuGate? = nil,
        configuration: @escaping (Item) -> WorkbenchPopoverConfiguration,
        @ViewBuilder content: @escaping (_ item: Item, _ layout: WorkbenchPopoverLayout, _ highlight: MenuHighlightModel, _ dismiss: @escaping () -> Void) -> MenuContent
    ) -> some View {
        modifier(
            WorkbenchPopoverModifier<Item, NoPopoverSubmenuParent, MenuContent, EmptyView>(
                item: item,
                submenuState: nil,
                owner: owner,
                menuGate: menuGate,
                configuration: configuration,
                submenuConfiguration: nil,
                menuContent: content,
                submenuContent: { _, _, _, _, _, _ in EmptyView() }
            )
        )
    }

    /// Presents a self-contained two-level menu (parent panel plus optional
    /// single-level submenu) sharing one `MenuGate` session, safe-area crossing,
    /// and unified keyboard / controller navigation inside one native SwiftUI `ZStack`.
    func workbenchPopover<Item: Identifiable & Equatable, SubmenuParent: Hashable, MenuContent: View, SubmenuContent: View>(
        item: Binding<Item?>,
        submenuState: MenuSubmenuState<SubmenuParent>,
        owner: InterfaceLayer? = nil,
        menuGate: MenuGate? = nil,
        configuration: @escaping (Item) -> WorkbenchPopoverConfiguration,
        submenuConfiguration: @escaping (Item) -> WorkbenchPopoverSubmenuConfiguration<SubmenuParent>?,
        @ViewBuilder content: @escaping (_ item: Item, _ layout: WorkbenchPopoverLayout, _ highlight: MenuHighlightModel, _ dismiss: @escaping () -> Void) -> MenuContent,
        @ViewBuilder submenuContent: @escaping (_ item: Item, _ openParent: SubmenuParent, _ layout: WorkbenchPopoverLayout, _ parentHighlight: MenuHighlightModel, _ submenuHighlight: MenuHighlightModel, _ dismiss: @escaping () -> Void) -> SubmenuContent
    ) -> some View {
        modifier(
            WorkbenchPopoverModifier(
                item: item,
                submenuState: submenuState,
                owner: owner,
                menuGate: menuGate,
                configuration: configuration,
                submenuConfiguration: submenuConfiguration,
                menuContent: content,
                submenuContent: submenuContent
            )
        )
    }

    /// Convenience overload for single-trigger menus and popovers driven by a boolean binding.
    func workbenchPopover<MenuContent: View>(
        isPresented: Binding<Bool>,
        owner: InterfaceLayer? = nil,
        menuGate: MenuGate? = nil,
        configuration: @escaping () -> WorkbenchPopoverConfiguration,
        @ViewBuilder content: @escaping (_ layout: WorkbenchPopoverLayout, _ highlight: MenuHighlightModel, _ dismiss: @escaping () -> Void) -> MenuContent
    ) -> some View {
        workbenchPopover(
            item: Binding(
                get: { isPresented.wrappedValue ? PresentedPopoverToken() : nil },
                set: { isPresented.wrappedValue = ($0 != nil) }
            ),
            owner: owner,
            menuGate: menuGate,
            configuration: { _ in configuration() },
            content: { _, layout, highlight, dismiss in content(layout, highlight, dismiss) }
        )
    }

    @ViewBuilder
    fileprivate func applyingPlayerInteractiveRegion(_ enabled: Bool) -> some View {
        if enabled {
            self.playerInteractiveRegion()
        } else {
            self
        }
    }
}

/// Absorbs stray scroll-wheel events over a directly rendered SwiftUI popover
/// panel without intercepting pointer clicks, drags, or hover hit testing.
private struct MenuWheelSinkView: NSViewRepresentable {
    func makeNSView(context _: Context) -> SinkNSView { SinkNSView() }
    func updateNSView(_: SinkNSView, context _: Context) {}

    final class SinkNSView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? {
            window?.currentEvent?.type == .scrollWheel ? self : nil
        }

        override func scrollWheel(with event: NSEvent) {}
    }
}

private struct WorkbenchPopoverModifier<Item: Identifiable & Equatable, SubmenuParent: Hashable, MenuContent: View, SubmenuContent: View>: ViewModifier {
    @Binding var item: Item?
    let submenuState: MenuSubmenuState<SubmenuParent>?
    let owner: InterfaceLayer?
    let menuGate: MenuGate?
    let configuration: (Item) -> WorkbenchPopoverConfiguration
    let submenuConfiguration: ((Item) -> WorkbenchPopoverSubmenuConfiguration<SubmenuParent>?)?
    let menuContent: (_ item: Item, _ layout: WorkbenchPopoverLayout, _ highlight: MenuHighlightModel, _ dismiss: @escaping () -> Void) -> MenuContent
    let submenuContent: (_ item: Item, _ openParent: SubmenuParent, _ layout: WorkbenchPopoverLayout, _ parentHighlight: MenuHighlightModel, _ submenuHighlight: MenuHighlightModel, _ dismiss: @escaping () -> Void) -> SubmenuContent

    @Environment(\.interfaceLayers) private var interfaceLayers
    @Environment(\.interfaceLayerContext) private var layerContext
    @Environment(\.isWorkbenchPageCovered) private var isWorkbenchPageCovered
    @Environment(\.workbenchAccessibility) private var workbenchAccessibility
    @StateObject private var coordinator = WorkbenchPopoverCoordinator<Item, SubmenuParent>()
    @State private var windowAttachTick = 0

    func body(content base: Content) -> some View {
        let _ = windowAttachTick
        let resolvedOwner = owner ?? layerContext.layer
        let resolvedGate = menuGate ?? interfaceLayers?.menuGate
        let playbackCoversWorkbenchPage = resolvedOwner == .workbenchPage
            && isWorkbenchPageCovered
            && (interfaceLayers?.isOpen(.playbackPage) == true)
        let active = coordinator.prepare(
            item: item,
            owner: resolvedOwner,
            submenuState: submenuState,
            configuration: configuration,
            submenuConfiguration: submenuConfiguration
        ) { item, layout, highlight in
            let host = NSHostingView(
                rootView: InterfaceLayerHosting.bridgedMenuRootView(
                    menuContent(item, layout, highlight, {}),
                    layers: interfaceLayers,
                    owner: resolvedOwner,
                    workbenchAccessibility: workbenchAccessibility
                )
            )
            host.layoutSubtreeIfNeeded()
            return host.fittingSize
        }

        base
            .background(MenuAnchorProbe(handle: coordinator.hostAnchor) {
                if coordinator.needsAnchorResolution {
                    Task { @MainActor in windowAttachTick &+= 1 }
                }
            })
            .overlay(alignment: .topLeading) {
                if let active, active.hasResolvedAnchor {
                    let closingOpenID = active.openID
                    let closingHighlight = active.highlight
                    let dismiss: () -> Void = {
                        coordinator.dismiss(openID: active.openID, submenuState: submenuState) {
                            if item != nil { item = nil }
                        }
                    }
                    WorkbenchPopoverOverlay(
                        active: active,
                        resolvedGate: resolvedGate,
                        coordinator: coordinator,
                        submenuState: submenuState ?? coordinator.inertSubmenuState,
                        hasExternalSubmenuState: submenuState != nil,
                        menuContent: menuContent,
                        measureSubmenu: { openParent, layout, parentHighlight, submenuHighlight in
                            let host = NSHostingView(
                                rootView: InterfaceLayerHosting.bridgedMenuRootView(
                                    submenuContent(active.item, openParent, layout, parentHighlight, submenuHighlight, {}),
                                    layers: interfaceLayers,
                                    owner: active.owner,
                                    workbenchAccessibility: workbenchAccessibility
                                )
                            )
                            host.layoutSubtreeIfNeeded()
                            return host.fittingSize
                        },
                        submenuContent: submenuContent,
                        dismiss: dismiss
                    )
                    .id(active.openID)
                    .zIndex(1000)
                    .onDisappear {
                        coordinator.handleSessionDisappear(
                            openID: closingOpenID,
                            submenuState: submenuState,
                            highlight: closingHighlight
                        )
                    }
                }
            }
            .onChange(of: playbackCoversWorkbenchPage) { isCovered in
                if isCovered {
                    closeHost()
                }
            }
            .onDisappear(perform: closeHost)
    }

    private func closeHost() {
        coordinator.handleHostDisappear(isItemOpen: item != nil, submenuState: submenuState) { item = nil }
    }
}

private struct WorkbenchPopoverOverlay<Item: Identifiable & Equatable, SubmenuParent: Hashable, MenuContent: View, SubmenuContent: View>: View {
    let active: WorkbenchPopoverCoordinator<Item, SubmenuParent>.Active
    let resolvedGate: MenuGate?
    let coordinator: WorkbenchPopoverCoordinator<Item, SubmenuParent>
    @ObservedObject var submenuState: MenuSubmenuState<SubmenuParent>
    let hasExternalSubmenuState: Bool
    let menuContent: (_ item: Item, _ layout: WorkbenchPopoverLayout, _ highlight: MenuHighlightModel, _ dismiss: @escaping () -> Void) -> MenuContent
    let measureSubmenu: (SubmenuParent, WorkbenchPopoverLayout, MenuHighlightModel, MenuHighlightModel) -> CGSize
    let submenuContent: (_ item: Item, _ openParent: SubmenuParent, _ layout: WorkbenchPopoverLayout, _ parentHighlight: MenuHighlightModel, _ submenuHighlight: MenuHighlightModel, _ dismiss: @escaping () -> Void) -> SubmenuContent
    let dismiss: () -> Void

    var body: some View {
        let activeSubmenuState = (hasExternalSubmenuState && active.submenuConfig != nil) ? submenuState : nil
        let resolvedSubmenu = active.submenuConfig.flatMap { submenuConfig in
            activeSubmenuState?.openParent.flatMap { openParent in
                coordinator.resolveSubmenu(
                    openID: active.openID,
                    openParent: openParent,
                    parentMenuFrame: active.menuFrame,
                    submenuState: submenuState,
                    submenuConfig: submenuConfig,
                    visibleRect: active.placementContainer,
                    edgeInset: active.placementEdgeInset,
                    maximumHeight: active.config.maximumHeight,
                    measureSubmenu: measureSubmenu
                )
            }
        }

        ZStack(alignment: .topLeading) {
            MenuGateClientView(
                gate: resolvedGate,
                owner: active.owner,
                kind: active.config.kind,
                menuFrame: active.menuFrame,
                submenuFrame: resolvedSubmenu?.frame,
                anchorFrame: active.anchorFrame,
                notePointer: activeSubmenuState.map { trackedState in
                    { point in
                        guard let openParent = trackedState.openParent,
                              let resolvedSubmenu,
                              let parentItemFrame = trackedState.parentItemFrame(for: openParent)
                        else {
                            return
                        }
                        trackedState.notePointer(
                            point,
                            parentMenuFrame: active.menuFrame,
                            triggerFrame: parentItemFrame.offsetBy(
                                dx: active.menuFrame.minX,
                                dy: active.menuFrame.minY
                            ),
                            submenuFrame: resolvedSubmenu.frame
                        )
                    }
                },
                handleKey: { keyCode, isRepeat in
                    coordinator.handleKeyDown(
                        openID: active.openID,
                        keyCode: keyCode,
                        isRepeat: isRepeat,
                        submenuState: activeSubmenuState,
                        dismiss: dismiss
                    )
                },
                dismiss: { _ in dismiss() }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false)

            menuContent(active.item, active.layout, active.highlight, dismiss)
                .background(MenuWheelSinkView())
                .interfaceLayer(active.owner)
                .applyingPlayerInteractiveRegion(active.config.marksPlayerInteractiveRegion)
                .frame(width: active.menuFrame.width, height: active.menuFrame.height, alignment: .topLeading)
                .offset(x: active.menuFrame.minX, y: active.menuFrame.minY)

            if let resolvedSubmenu {
                submenuContent(
                    active.item,
                    resolvedSubmenu.parent,
                    resolvedSubmenu.layout,
                    active.highlight,
                    coordinator.submenuHighlight,
                    dismiss
                )
                .id(resolvedSubmenu.parent)
                .background(MenuWheelSinkView())
                .interfaceLayer(active.owner)
                .applyingPlayerInteractiveRegion(active.config.marksPlayerInteractiveRegion)
                .frame(width: resolvedSubmenu.frame.width, height: resolvedSubmenu.frame.height, alignment: .topLeading)
                .offset(x: resolvedSubmenu.frame.minX, y: resolvedSubmenu.frame.minY)
            }
        }
    }
}

@MainActor
private final class WorkbenchPopoverCoordinator<Item: Identifiable & Equatable, SubmenuParent: Hashable>: ObservableObject {
    struct Active {
        let openID = UUID()
        let itemID: AnyHashable
        var item: Item
        let highlight: MenuHighlightModel
        let owner: InterfaceLayer
        var config: WorkbenchPopoverConfiguration
        var submenuConfig: WorkbenchPopoverSubmenuConfiguration<SubmenuParent>?
        var anchorFrame: CGRect? = nil
        var menuFrame: CGRect = .zero
        var layout: WorkbenchPopoverLayout
        var placementOffset: CGSize = .zero
        var placementContainer: CGRect = .zero
        var placementEdgeInset: CGFloat = 0
        var hasResolvedAnchor = false
    }

    let hostAnchor = MenuAnchorHandle()
    let submenuHighlight = MenuHighlightModel()
    let inertSubmenuState = MenuSubmenuState<SubmenuParent>()
    private var active: Active?
    var needsAnchorResolution: Bool { active?.hasResolvedAnchor == false }

    func prepare(
        item: Item?,
        owner: InterfaceLayer,
        submenuState: MenuSubmenuState<SubmenuParent>?,
        configuration: (Item) -> WorkbenchPopoverConfiguration,
        submenuConfiguration: ((Item) -> WorkbenchPopoverSubmenuConfiguration<SubmenuParent>?)?,
        measureDynamic: (Item, WorkbenchPopoverLayout, MenuHighlightModel) -> CGSize
    ) -> Active? {
        guard let item else {
            active = nil
            return nil
        }

        let itemID = AnyHashable(item.id)
        let config = configuration(item)
        let subConfig = submenuConfiguration?(item)
        let openStartedAt = ProcessInfo.processInfo.systemUptime
        var next: Active
        let needsPlacement: Bool
        if var existing = active,
           existing.itemID == itemID,
           existing.owner == owner,
           existing.config.kind == config.kind
        {
            let itemChanged = existing.item != item
            existing.item = item
            existing.config = config
            existing.submenuConfig = subConfig
            if !existing.hasResolvedAnchor {
                needsPlacement = true
            } else if case .dynamicWindowRect(let placement, let anchorControl) = config.anchor {
                needsPlacement = false
                if let windowRect = placement(),
                   let currentAnchor = hostAnchor.rect(fromWindow: windowRect)
                {
                    existing.menuFrame = MenuPlacement.followingFrame(
                        anchor: currentAnchor,
                        offset: existing.placementOffset,
                        menuSize: existing.menuFrame.size
                    )
                }
                existing.anchorFrame = anchorControl?().flatMap { hostAnchor.rect(fromWindow: $0) }
                if let visibleRect = hostAnchor.visibleContainerRect() {
                    existing.placementContainer = visibleRect
                }
            } else {
                var handleChanged = false
                if case .handle(let handle) = config.anchor {
                    let currentContainer = hostAnchor.visibleContainerRect()
                    let currentAnchor = handle.frame(in: hostAnchor)
                    handleChanged = (currentContainer != nil && currentContainer?.size != existing.placementContainer.size)
                        || (currentAnchor != nil && currentAnchor != existing.anchorFrame)
                }
                needsPlacement = itemChanged || handleChanged
            }
            next = existing
        } else {
            let highlight = MenuHighlightModel()
            highlight.open(
                selectablePositions: config.selectablePositions,
                allPositions: config.allPositions,
                initiallySuppressed: config.initiallySuppressed
            )
            submenuState?.onOpenParentChange = nil
            submenuState?.reset()
            submenuHighlight.close()
            needsPlacement = true
            next = Active(
                itemID: itemID,
                item: item,
                highlight: highlight,
                owner: owner,
                config: config,
                submenuConfig: subConfig,
                layout: WorkbenchPopoverLayout(anchorWidth: 0, maximumHeight: config.maximumHeight)
            )
        }

        if let submenuState, let subConfig = next.submenuConfig {
            submenuState.parentHighlight = next.highlight
            let openID = next.openID
            submenuState.onOpenParentChange = { [weak self] openParent in
                guard let self, let current = self.active, current.openID == openID else { return }
                self.syncSubmenuHighlight(for: openParent, submenuConfig: current.submenuConfig)
            }
            if let openParent = submenuState.openParent, !submenuHighlight.isOpen {
                syncSubmenuHighlight(for: openParent, submenuConfig: subConfig)
            }
        }

        if needsPlacement,
           let resolved = computePlacement(item: item, config: config, highlight: next.highlight, measureDynamic: measureDynamic)
        {
            if !next.hasResolvedAnchor, let telemetry = config.telemetry {
                let measureMs = max(0, (ProcessInfo.processInfo.systemUptime - openStartedAt) * 1_000)
                DebugInteractionLatencyProbe.markMenuTriggerContext(
                    menuID: telemetry.menuID,
                    trigger: telemetry.trigger,
                    startedAt: openStartedAt,
                    measureMs: measureMs
                )
            }
            next.anchorFrame = resolved.anchorFrame
            next.menuFrame = resolved.menuFrame
            next.layout = resolved.layout
            next.placementOffset = MenuPlacement.offset(from: resolved.placementAnchor, to: resolved.menuFrame)
            next.placementContainer = resolved.container
            next.placementEdgeInset = resolved.edgeInset
            next.hasResolvedAnchor = true
        }
        active = next
        return next
    }

    private func syncSubmenuHighlight(
        for openParent: SubmenuParent?,
        submenuConfig: WorkbenchPopoverSubmenuConfiguration<SubmenuParent>?
    ) {
        guard let openParent, let submenuConfig else {
            submenuHighlight.close()
            return
        }
        submenuHighlight.open(
            selectablePositions: submenuConfig.selectablePositions(openParent),
            allPositions: submenuConfig.allPositions?(openParent),
            initiallySuppressed: submenuConfig.initiallySuppressed
        )
    }

    func resolveSubmenu(
        openID: UUID,
        openParent: SubmenuParent,
        parentMenuFrame: CGRect,
        submenuState: MenuSubmenuState<SubmenuParent>,
        submenuConfig: WorkbenchPopoverSubmenuConfiguration<SubmenuParent>,
        visibleRect: CGRect,
        edgeInset: CGFloat,
        maximumHeight: CGFloat,
        measureSubmenu: (SubmenuParent, WorkbenchPopoverLayout, MenuHighlightModel, MenuHighlightModel) -> CGSize
    ) -> (parent: SubmenuParent, frame: CGRect, layout: WorkbenchPopoverLayout)? {
        guard let current = active,
              current.openID == openID,
              let parentItemFrame = submenuState.parentItemFrame(for: openParent)
        else {
            return nil
        }

        if let customResolver = submenuConfig.resolveSubmenuLayout {
            let (frame, layout) = customResolver(
                parentMenuFrame,
                parentItemFrame,
                visibleRect,
                openParent,
                submenuHighlight
            )
            return (openParent, frame, layout)
        }

        var layout = WorkbenchPopoverLayout(
            anchorWidth: parentItemFrame.width,
            maximumHeight: maximumHeight
        )
        let naturalSize = measureSubmenu(openParent, layout, current.highlight, submenuHighlight)
        var frame = MenuSubmenuGeometry.frame(
            parentMenuFrame: parentMenuFrame,
            parentItemFrame: parentItemFrame,
            submenuSize: naturalSize,
            visibleRect: visibleRect,
            edgeInset: edgeInset
        )
        if frame.height < naturalSize.height {
            layout = WorkbenchPopoverLayout(
                anchorWidth: parentItemFrame.width,
                maximumHeight: frame.height
            )
            let adjustedSize = measureSubmenu(openParent, layout, current.highlight, submenuHighlight)
            frame = MenuSubmenuGeometry.frame(
                parentMenuFrame: parentMenuFrame,
                parentItemFrame: parentItemFrame,
                submenuSize: adjustedSize,
                visibleRect: visibleRect,
                edgeInset: edgeInset
            )
        }
        return (openParent, frame, layout)
    }

    func handleKeyDown(
        openID: UUID,
        keyCode: UInt16,
        isRepeat: Bool,
        submenuState: MenuSubmenuState<SubmenuParent>?,
        dismiss: @escaping () -> Void
    ) -> Bool {
        guard let current = active, current.openID == openID else { return false }
        if let handleKey = current.config.handleKey,
           handleKey(keyCode, isRepeat, current.highlight, dismiss)
        {
            return true
        }
        if let submenuState, let submenuConfig = current.submenuConfig {
            return submenuState.handleMenuKey(
                keyCode: keyCode,
                isRepeat: isRepeat,
                parentHighlight: current.highlight,
                submenuHighlight: submenuHighlight,
                submenuTriggerForPosition: submenuConfig.submenuTriggerForPosition,
                onActivateParent: { position in
                    dismiss()
                    submenuConfig.onActivateParent?(position)
                },
                onActivateSubmenu: { parent, position in
                    dismiss()
                    submenuConfig.onActivateSubmenu(parent, position)
                },
                onDismiss: dismiss
            )
        }
        guard let onActivate = current.config.onActivate else { return false }
        return current.highlight.handleStandardMenuKey(
            keyCode: keyCode,
            onActivate: {
                guard !isRepeat, let position = current.highlight.activeTriggerPosition else { return }
                dismiss()
                onActivate(position)
            },
            onDismiss: {
                if !isRepeat { dismiss() }
            }
        )
    }

    func dismiss(
        openID: UUID,
        submenuState: MenuSubmenuState<SubmenuParent>?,
        clearBinding: () -> Void
    ) {
        guard let current = active, current.openID == openID else { return }
        active = nil
        submenuState?.onOpenParentChange = nil
        submenuState?.reset()
        submenuHighlight.close()
        current.config.onDismiss?()
        clearBinding()
    }

    func handleSessionDisappear(
        openID: UUID,
        submenuState: MenuSubmenuState<SubmenuParent>?,
        highlight: MenuHighlightModel
    ) {
        highlight.close()
        guard active == nil || active?.openID == openID else { return }
        submenuState?.onOpenParentChange = nil
        submenuState?.reset()
        submenuHighlight.close()
    }

    func handleHostDisappear(
        isItemOpen: Bool,
        submenuState: MenuSubmenuState<SubmenuParent>?,
        clearBinding: () -> Void
    ) {
        guard let current = active else { return }
        active = nil
        submenuState?.onOpenParentChange = nil
        submenuState?.reset()
        submenuHighlight.close()
        if isItemOpen {
            current.config.onDismiss?()
            clearBinding()
        }
    }

    private func computePlacement(
        item: Item,
        config: WorkbenchPopoverConfiguration,
        highlight: MenuHighlightModel,
        measureDynamic: (Item, WorkbenchPopoverLayout, MenuHighlightModel) -> CGSize
    ) -> (anchorFrame: CGRect?, placementAnchor: CGRect, menuFrame: CGRect, layout: WorkbenchPopoverLayout, container: CGRect, edgeInset: CGFloat)? {
        let placementAnchor: CGRect
        let gateAnchorFrame: CGRect?
        switch config.anchor {
        case .hostFrame(let frame):
            let layout = WorkbenchPopoverLayout(
                anchorWidth: frame.width,
                maximumHeight: frame.height
            )
            return (nil, frame, frame, layout, hostAnchor.visibleContainerRect() ?? frame, config.edgeInset)
        case .windowPoint(let windowPoint):
            guard let localPoint = hostAnchor.point(fromWindow: windowPoint) else {
                return nil
            }
            placementAnchor = CGRect(origin: localPoint, size: .zero)
            gateAnchorFrame = nil
        case .handle(let anchorHandle):
            guard let resolvedAnchor = anchorHandle.frame(in: hostAnchor) else {
                return nil
            }
            placementAnchor = resolvedAnchor
            gateAnchorFrame = resolvedAnchor
        case .dynamicWindowRect(let placement, let anchorControl):
            guard let windowRect = placement(),
                  let resolvedAnchor = hostAnchor.rect(fromWindow: windowRect)
            else {
                return nil
            }
            placementAnchor = resolvedAnchor
            gateAnchorFrame = anchorControl?().flatMap { hostAnchor.rect(fromWindow: $0) }
        }

        guard let containerRect = hostAnchor.visibleContainerRect() else {
            return nil
        }

        func resolveContainer(naturalHeight: CGFloat) -> (container: CGRect, edgeInset: CGFloat, shrinksToFit: Bool) {
            switch config.boundary {
            case .viewport:
                return (containerRect, config.edgeInset, config.shrinksToFit)
            case .dropdown(let defaultEdgeInset):
                let edgeInset = config.edgeInset > 0 ? config.edgeInset : defaultEdgeInset
                let container = MenuPlacement.dropdownContainer(
                    in: containerRect,
                    anchor: placementAnchor,
                    wantedHeight: naturalHeight,
                    gap: config.gap,
                    edgeInset: edgeInset
                )
                return (container, 0, true)
            case .belowAnchor(let bottomInset):
                let below = MenuPlacement.belowAnchorContainer(
                    in: containerRect,
                    anchor: placementAnchor,
                    gap: config.gap,
                    bottomInset: bottomInset
                )
                let container = config.edgeInset > 0 ? below.insetBy(dx: config.edgeInset, dy: 0) : below
                return (container, 0, true)
            case .stageAboveAnchor(let topInset, let horizontalInset):
                let top = containerRect.minY + topInset
                let bottom = max(top, placementAnchor.minY - config.gap)
                let container = CGRect(
                    x: containerRect.minX + horizontalInset,
                    y: top,
                    width: max(0, containerRect.width - horizontalInset * 2),
                    height: bottom - top
                )
                return (container, 0, true)
            }
        }

        if let resolveWrapped = config.resolveWrappedSizeAndLayout {
            let (container, resolvedEdgeInset, _) = resolveContainer(naturalHeight: config.maximumHeight)
            let (wrappedSize, wrappedLayout) = resolveWrapped(
                container.width,
                container.height,
                placementAnchor.width
            )
            let frame = MenuPlacement.openingFrame(
                anchor: placementAnchor,
                menuSize: wrappedSize,
                in: container,
                gap: config.gap,
                edgeInset: resolvedEdgeInset,
                shrinksToFit: false,
                prefersTrailingAlignment: config.prefersTrailingAlignment
            )
            return (gateAnchorFrame, placementAnchor, frame, wrappedLayout, container, resolvedEdgeInset)
        }

        func measure(_ layout: WorkbenchPopoverLayout) -> CGSize {
            config.measureSize?(layout.maximumHeight, layout.anchorWidth) ?? measureDynamic(item, layout, highlight)
        }

        var layout = WorkbenchPopoverLayout(
            anchorWidth: placementAnchor.width,
            maximumHeight: config.maximumHeight
        )
        let naturalSize = measure(layout)
        let (container, resolvedEdgeInset, shrinksToFit) = resolveContainer(naturalHeight: naturalSize.height)

        func place(_ size: CGSize, shrinks: Bool) -> CGRect {
            MenuPlacement.openingFrame(
                anchor: placementAnchor,
                menuSize: size,
                in: container,
                gap: config.gap,
                edgeInset: resolvedEdgeInset,
                shrinksToFit: shrinks,
                prefersTrailingAlignment: config.prefersTrailingAlignment
            )
        }

        var frame = place(naturalSize, shrinks: shrinksToFit)
        if shrinksToFit, frame.height < naturalSize.height {
            layout = WorkbenchPopoverLayout(
                anchorWidth: placementAnchor.width,
                maximumHeight: frame.height
            )
            frame = place(measure(layout), shrinks: true)
        }
        return (gateAnchorFrame, placementAnchor, frame, layout, container, resolvedEdgeInset)
    }
}
