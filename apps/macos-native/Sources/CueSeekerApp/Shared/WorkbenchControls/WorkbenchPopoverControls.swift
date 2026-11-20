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
    /// The open menu's highlight. Keeping the highlighted item visible belongs
    /// to the surface every menu shares, not to each menu: a menu that grows
    /// past the cap then reveals its highlight without doing anything itself,
    /// and a menu that never scrolls is unaffected. Items must carry `.id` of
    /// their own position for the reveal to find them.
    @ObservedObject var highlight: MenuHighlightModel
    @ViewBuilder var content: () -> Content
    @State private var contentHeight: CGFloat = .infinity

    var body: some View {
        let isPlayerChrome = surface == .playerChrome
        let cornerRadius: CGFloat = WorkbenchControlMetrics.redesignMenuRadius
        // The scroll view spans the whole panel, and the item stack inside it
        // both applies the menu's padding and reserves the strip the scrollbar
        // needs — but only once the items outgrow the cap, so a menu that does
        // not scroll spends nothing on a scrollbar that never appears. The cap
        // makes the menu its items' own height until they pass it; width stays
        // whatever the items need, plus that strip when it is reserved.
        ScrollViewReader { proxy in
            MenuHeightCap(height: maximumHeight) {
                WorkbenchScrollView(
                    scrollbarInset: MenuMetrics.scrollbarOuterGap,
                    scrollbarAppearanceMode: isPlayerChrome ? .playerChrome : .inherited,
                    ignoresLayerFreeze: true
                ) {
                    MenuItemStack(
                        padding: MenuMetrics.padding,
                        strip: MenuMetrics.scrollbarStrip,
                        cap: maximumHeight
                    ) {
                        content()
                    }
                    .background(
                        GeometryReader { contentGeo in
                            Color.clear
                                .onAppear {
                                    contentHeight = contentGeo.size.height
                                }
                                .onChange(of: contentGeo.size.height) { newHeight in
                                    contentHeight = newHeight
                                }
                        }
                    )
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
                revealHighlight(proxy)
            }
            .onChange(of: highlight.keyboardMoveCount) { _ in
                revealHighlight(proxy)
            }
        }
    }

    /// Scrolls the least amount that makes the highlighted item whole, without
    /// animating: the menu is already open and the item has to be there now.
    private func revealHighlight(_ proxy: ScrollViewProxy) {
        guard contentHeight > floor(maximumHeight),
              let position = highlight.revealPosition
        else {
            return
        }
        proxy.scrollTo(position)
    }
}

public struct WorkbenchDropdownAnchorPreferenceKey: PreferenceKey {
    public typealias Value = [String: CGRect]
    public static var defaultValue: Value { [:] }
    public static func reduce(value: inout Value, nextValue: () -> Value) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    public func workbenchDropdownAnchor(id: String, in spaceName: String) -> some View {
        self.background(
            GeometryReader { geo in
                Color.clear
                    .preference(
                        key: WorkbenchDropdownAnchorPreferenceKey.self,
                        value: [id: geo.frame(in: .named(spaceName))]
                    )
            }
        )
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

struct WorkbenchCardMenuState: Identifiable {
    let id = UUID()
    let cardID: String
    let anchorFrame: CGRect?
    let menuFrame: CGRect
    var maximumHeight: CGFloat = MenuMetrics.maximumHeight
    let items: [WorkbenchCardMenuItem]

    var isButtonAnchored: Bool {
        anchorFrame != nil
    }
}

struct WorkbenchCardRightClickMonitor: NSViewRepresentable {
    let isEnabled: Bool
    var interfaceLayers: InterfaceLayerRegistry? = nil
    var layer: InterfaceLayer? = nil
    var sublayer: InterfaceSublayer? = nil
    let onRightClick: (NSView, CGPoint) -> Void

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
        private var onRightClick: ((NSView, CGPoint) -> Void)?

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
            bestMatch.view.onRightClick?(bestMatch.view, bestMatch.localPoint)
            return true
        }

        func update(
            isEnabled: Bool,
            interfaceLayers: InterfaceLayerRegistry?,
            layer: InterfaceLayer?,
            sublayer: InterfaceSublayer?,
            onRightClick: @escaping (NSView, CGPoint) -> Void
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
                    .id(position)
                }
            }
            .frame(minWidth: 160, alignment: .leading)
        }
        .fixedSize(horizontal: true, vertical: false)
    }
}
