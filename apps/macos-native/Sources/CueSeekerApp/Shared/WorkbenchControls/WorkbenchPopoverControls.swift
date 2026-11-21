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

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        guard let subview = subviews.first else {
            return .zero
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

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        guard let subview = subviews.first else {
            return .zero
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

/// The view a menu's content is hosted in.
///
/// A menu owns the wheel while the pointer is on it. Content that can scroll —
/// a long destination list — sees the event first and scrolls with it; once
/// that content reaches its end the event arrives here and stops, instead of
/// travelling on to the page underneath the menu.
final class MenuHostingView: CueSeekerHostingView<AnyView> {
    var onIntrinsicContentSizeInvalidated: (() -> Void)?

    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        onIntrinsicContentSizeInvalidated?()
    }

    override func scrollWheel(with event: NSEvent) {}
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
        MenuHeightCap(height: maximumHeight) {
            WorkbenchScrollView(
                scrollbarInset: MenuMetrics.scrollbarOuterGap,
                scrollbarAppearanceMode: isPlayerChrome ? .playerChrome : .inherited,
                ignoresLayerFreeze: true,
                controller: resolvedScrollController
            ) {
                MenuItemStack(
                    padding: MenuMetrics.padding,
                    strip: MenuMetrics.scrollbarStrip,
                    cap: maximumHeight
                ) {
                    content()
                }
            }
        }
        .fixedSize(horizontal: true, vertical: false)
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

struct WorkbenchCardMenuItem: Identifiable, Sendable {
    let title: String
    let icon: AppIcon
    var isEnabled: Bool = true
    var isDestructive: Bool = false
    let action: @MainActor @Sendable () -> Void

    var id: String {
        title
    }
}

struct WorkbenchCardRightClickMonitor: NSViewRepresentable {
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
        MonitoringView.unregister(nsView)
    }

    @MainActor
    static func dispatchRightMouseDown(_ event: NSEvent, in window: CueSeekerWindow) -> Bool {
        MonitoringView.dispatchRightMouseDown(event, in: window)
    }

    final class MonitoringView: NSView {
        private static let registeredViews = NSHashTable<MonitoringView>.weakObjects()
        private var isEnabled = false
        private weak var interfaceLayers: InterfaceLayerRegistry?
        private var interfaceLayer: InterfaceLayer?
        private var interfaceSublayer: InterfaceSublayer?
        private var onRightClick: ((CGPoint) -> Void)?

        override var isFlipped: Bool {
            true
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }

        static func unregister(_ view: MonitoringView) {
            registeredViews.remove(view)
        }

        static func dispatchRightMouseDown(_ event: NSEvent, in window: CueSeekerWindow) -> Bool {
            let windowPoint = event.locationInWindow
            var bestMatch: (view: MonitoringView, localPoint: CGPoint, rank: Int)?
            for view in registeredViews.allObjects {
                guard let localPoint = view.hitLocalPoint(
                    for: event,
                    in: window,
                    windowPoint: windowPoint
                ) else {
                    continue
                }
                let rank = view.interfaceLayer?.rawValue ?? Int.min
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
                on: bestMatch.view.interfaceLayer ?? .workbenchPage,
                in: bestMatch.view.interfaceLayers
            )
            bestMatch.view.onRightClick?(bestMatch.view.convert(bestMatch.localPoint, to: nil))
            return true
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
                Self.registeredViews.add(self)
            } else {
                Self.registeredViews.remove(self)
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
            .frame(minWidth: 160, alignment: .leading)
        }
        .fixedSize(horizontal: true, vertical: false)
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
}

/// Measured anchor and height constraints supplied to a popover's SwiftUI view.
struct WorkbenchPopoverLayout: Equatable {
    let anchorWidth: CGFloat
    let maximumHeight: CGFloat
}

/// Anchor input for `.workbenchPopover`.
enum WorkbenchPopoverAnchor {
    /// Live control probe handle; resolves both placement anchor and `MenuGate`'s `anchorFrame` (`Open` state).
    case handle(MenuAnchorHandle)
    /// Window-coordinate point (`0×0` placement rectangle, e.g. card right-click); `MenuGate`'s `anchorFrame` stays `nil`.
    case windowPoint(CGPoint)
    /// Pre-resolved host-coordinate rectangle used directly as `menuFrame` without offscreen measurement; `anchorFrame` stays `nil`.
    case hostFrame(CGRect)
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
    var telemetry: (menuID: String, trigger: String)? = nil
    var measureSize: ((_ maximumHeight: CGFloat, _ anchorWidth: CGFloat) -> CGSize)? = nil
    var onActivate: ((Int) -> Void)? = nil
    var handleKey: ((_ keyCode: UInt16, _ isRepeat: Bool, _ highlight: MenuHighlightModel, _ dismiss: @escaping () -> Void) -> Bool)? = nil
    var onDismiss: (() -> Void)? = nil

    init(
        anchor: WorkbenchPopoverAnchor,
        kind: MenuGate.Kind = .cardMenu,
        gap: CGFloat = WorkbenchControlMetrics.redesignSpacing1,
        edgeInset: CGFloat = 0,
        boundary: WorkbenchPopoverBoundary = .viewport,
        shrinksToFit: Bool = true,
        prefersTrailingAlignment: Bool = false,
        maximumHeight: CGFloat = MenuMetrics.maximumHeight,
        selectablePositions: [Int] = [],
        allPositions: [Int]? = nil,
        initiallySuppressed: Bool = false,
        telemetry: (menuID: String, trigger: String)? = nil,
        measureSize: ((_ maximumHeight: CGFloat, _ anchorWidth: CGFloat) -> CGSize)? = nil,
        onActivate: ((Int) -> Void)? = nil,
        handleKey: ((_ keyCode: UInt16, _ isRepeat: Bool, _ highlight: MenuHighlightModel, _ dismiss: @escaping () -> Void) -> Bool)? = nil,
        onDismiss: (() -> Void)? = nil
    ) {
        self.anchor = anchor
        self.kind = kind
        self.gap = gap
        self.edgeInset = edgeInset
        self.boundary = boundary
        self.shrinksToFit = shrinksToFit
        self.prefersTrailingAlignment = prefersTrailingAlignment
        self.maximumHeight = maximumHeight
        self.selectablePositions = selectablePositions
        self.allPositions = allPositions
        self.initiallySuppressed = initiallySuppressed
        self.telemetry = telemetry
        self.measureSize = measureSize
        self.onActivate = onActivate
        self.handleKey = handleKey
        self.onDismiss = onDismiss
    }

    init(
        anchor: MenuAnchorHandle,
        kind: MenuGate.Kind = .cardMenu,
        gap: CGFloat = WorkbenchControlMetrics.redesignSpacing1,
        edgeInset: CGFloat = 0,
        boundary: WorkbenchPopoverBoundary = .viewport,
        shrinksToFit: Bool = true,
        prefersTrailingAlignment: Bool = false,
        maximumHeight: CGFloat = MenuMetrics.maximumHeight,
        selectablePositions: [Int] = [],
        allPositions: [Int]? = nil,
        initiallySuppressed: Bool = false,
        telemetry: (menuID: String, trigger: String)? = nil,
        measureSize: ((_ maximumHeight: CGFloat, _ anchorWidth: CGFloat) -> CGSize)? = nil,
        onActivate: ((Int) -> Void)? = nil,
        handleKey: ((_ keyCode: UInt16, _ isRepeat: Bool, _ highlight: MenuHighlightModel, _ dismiss: @escaping () -> Void) -> Bool)? = nil,
        onDismiss: (() -> Void)? = nil
    ) {
        self.init(
            anchor: .handle(anchor),
            kind: kind,
            gap: gap,
            edgeInset: edgeInset,
            boundary: boundary,
            shrinksToFit: shrinksToFit,
            prefersTrailingAlignment: prefersTrailingAlignment,
            maximumHeight: maximumHeight,
            selectablePositions: selectablePositions,
            allPositions: allPositions,
            initiallySuppressed: initiallySuppressed,
            telemetry: telemetry,
            measureSize: measureSize,
            onActivate: onActivate,
            handleKey: handleKey,
            onDismiss: onDismiss
        )
    }
}

private struct PresentedPopoverToken: Identifiable, Equatable {
    var id: Bool { true }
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
        modifier(WorkbenchPopoverModifier(item: item, owner: owner, menuGate: menuGate, configuration: configuration, menuContent: content))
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

private struct WorkbenchPopoverModifier<Item: Identifiable & Equatable, MenuContent: View>: ViewModifier {
    @Binding var item: Item?
    let owner: InterfaceLayer?
    let menuGate: MenuGate?
    let configuration: (Item) -> WorkbenchPopoverConfiguration
    let menuContent: (_ item: Item, _ layout: WorkbenchPopoverLayout, _ highlight: MenuHighlightModel, _ dismiss: @escaping () -> Void) -> MenuContent

    @Environment(\.interfaceLayers) private var interfaceLayers
    @Environment(\.interfaceLayerContext) private var layerContext
    @Environment(\.workbenchAccessibility) private var workbenchAccessibility
    @StateObject private var coordinator = WorkbenchPopoverCoordinator<Item>()
    @State private var windowAttachTick = 0

    func body(content base: Content) -> some View {
        let _ = windowAttachTick
        let resolvedOwner = owner ?? layerContext.layer
        let resolvedGate = menuGate ?? interfaceLayers?.menuGate
        let playbackCoversWorkbenchPage = resolvedOwner == .workbenchPage
            && (interfaceLayers?.isOpen(.playbackPage) == true)
        let active = coordinator.prepare(item: item, owner: resolvedOwner, configuration: configuration) { item, layout, highlight in
            let host = MenuHostingView(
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
                    let closingHighlight = active.highlight
                    let dismiss: () -> Void = {
                        coordinator.dismiss(openID: active.openID) { if item != nil { item = nil } }
                    }
                    ZStack(alignment: .topLeading) {
                        MenuGateClientView(
                            gate: resolvedGate,
                            owner: active.owner,
                            kind: active.config.kind,
                            menuFrame: active.menuFrame,
                            anchorFrame: active.anchorFrame,
                            handleKey: { keyCode, isRepeat in
                                coordinator.handleKeyDown(openID: active.openID, keyCode: keyCode, isRepeat: isRepeat, dismiss: dismiss)
                            },
                            dismiss: { _ in dismiss() }
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .allowsHitTesting(false)

                        menuContent(active.item, active.layout, active.highlight, dismiss)
                            .background(MenuWheelSinkView())
                            .interfaceLayer(active.owner)
                            .frame(width: active.menuFrame.width, height: active.menuFrame.height, alignment: .topLeading)
                            .offset(x: active.menuFrame.minX, y: active.menuFrame.minY)
                    }
                    .id(active.openID)
                    .zIndex(1000)
                    .onDisappear { closingHighlight.close() }
                }
            }
            .onChange(of: playbackCoversWorkbenchPage) { isCovered in
                if isCovered {
                    coordinator.handleHostDisappear(isItemOpen: item != nil) { item = nil }
                }
            }
            .onDisappear {
                coordinator.handleHostDisappear(isItemOpen: item != nil) { item = nil }
            }
    }
}

@MainActor
private final class WorkbenchPopoverCoordinator<Item: Identifiable & Equatable>: ObservableObject {
    struct Active {
        let openID = UUID()
        let itemID: AnyHashable
        var item: Item
        let highlight: MenuHighlightModel
        let owner: InterfaceLayer
        var config: WorkbenchPopoverConfiguration
        var anchorFrame: CGRect? = nil
        var menuFrame: CGRect = .zero
        var layout: WorkbenchPopoverLayout
        var hasResolvedAnchor = false
    }

    let hostAnchor = MenuAnchorHandle()
    private var active: Active?
    var needsAnchorResolution: Bool { active?.hasResolvedAnchor == false }

    func prepare(
        item: Item?,
        owner: InterfaceLayer,
        configuration: (Item) -> WorkbenchPopoverConfiguration,
        measureDynamic: (Item, WorkbenchPopoverLayout, MenuHighlightModel) -> CGSize
    ) -> Active? {
        guard let item else {
            active = nil
            return nil
        }

        let itemID = AnyHashable(item.id)
        let config = configuration(item)
        let openStartedAt = ProcessInfo.processInfo.systemUptime
        var next: Active
        let needsPlacement: Bool
        if var existing = active,
           existing.itemID == itemID,
           existing.owner == owner,
           existing.config.kind == config.kind
        {
            needsPlacement = !existing.hasResolvedAnchor || existing.item != item
            existing.item = item
            existing.config = config
            next = existing
        } else {
            let highlight = MenuHighlightModel()
            highlight.open(
                selectablePositions: config.selectablePositions,
                allPositions: config.allPositions,
                initiallySuppressed: config.initiallySuppressed
            )
            needsPlacement = true
            next = Active(
                itemID: itemID,
                item: item,
                highlight: highlight,
                owner: owner,
                config: config,
                layout: WorkbenchPopoverLayout(anchorWidth: 0, maximumHeight: config.maximumHeight)
            )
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
            next.hasResolvedAnchor = true
        }
        active = next
        return next
    }

    func handleKeyDown(openID: UUID, keyCode: UInt16, isRepeat: Bool, dismiss: @escaping () -> Void) -> Bool {
        guard let current = active, current.openID == openID else { return false }
        if let handleKey = current.config.handleKey {
            return handleKey(keyCode, isRepeat, current.highlight, dismiss)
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

    func dismiss(openID: UUID, clearBinding: () -> Void) {
        guard let current = active, current.openID == openID else { return }
        active = nil
        current.config.onDismiss?()
        clearBinding()
    }

    func handleHostDisappear(isItemOpen: Bool, clearBinding: () -> Void) {
        guard let current = active else { return }
        active = nil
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
    ) -> (anchorFrame: CGRect?, menuFrame: CGRect, layout: WorkbenchPopoverLayout)? {
        let placementAnchor: CGRect
        let gateAnchorFrame: CGRect?
        switch config.anchor {
        case .hostFrame(let frame):
            let layout = WorkbenchPopoverLayout(
                anchorWidth: frame.width,
                maximumHeight: frame.height
            )
            return (nil, frame, layout)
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
        }

        guard let containerRect = hostAnchor.visibleContainerRect() else {
            return nil
        }

        func measure(_ layout: WorkbenchPopoverLayout) -> CGSize {
            config.measureSize?(layout.maximumHeight, layout.anchorWidth) ?? measureDynamic(item, layout, highlight)
        }

        var layout = WorkbenchPopoverLayout(
            anchorWidth: placementAnchor.width,
            maximumHeight: config.maximumHeight
        )
        let naturalSize = measure(layout)

        let container: CGRect
        let resolvedEdgeInset: CGFloat
        let shrinksToFit: Bool
        switch config.boundary {
        case .viewport:
            container = containerRect
            resolvedEdgeInset = config.edgeInset
            shrinksToFit = config.shrinksToFit
        case .dropdown(let defaultEdgeInset):
            let edgeInset = config.edgeInset > 0 ? config.edgeInset : defaultEdgeInset
            container = MenuPlacement.dropdownContainer(
                in: containerRect,
                anchor: placementAnchor,
                wantedHeight: naturalSize.height,
                gap: config.gap,
                edgeInset: edgeInset
            )
            resolvedEdgeInset = 0
            shrinksToFit = true
        case .belowAnchor(let bottomInset):
            let below = MenuPlacement.belowAnchorContainer(
                in: containerRect,
                anchor: placementAnchor,
                gap: config.gap,
                bottomInset: bottomInset
            )
            container = config.edgeInset > 0 ? below.insetBy(dx: config.edgeInset, dy: 0) : below
            resolvedEdgeInset = 0
            shrinksToFit = true
        }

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
        return (gateAnchorFrame, frame, layout)
    }
}
