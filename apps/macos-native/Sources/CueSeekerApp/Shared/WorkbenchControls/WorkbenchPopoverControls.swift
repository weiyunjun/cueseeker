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

// MARK: - Self-Contained Popover Host

/// Placement containment strategy for `.workbenchPopover`.
enum WorkbenchPopoverBoundary: Equatable {
    /// Flip and edge-slide within the enclosing visible viewport.
    case viewport
    /// Lock strictly below the anchor down to `container.maxY - bottomInset`.
    case belowAnchor(bottomInset: CGFloat = 0)
}

/// Measured anchor and height constraints supplied to a popover's SwiftUI view.
struct WorkbenchPopoverLayout: Equatable {
    let anchorWidth: CGFloat
    let maximumHeight: CGFloat
}

/// Declarative per-open configuration evaluated from an unwrapped active item.
struct WorkbenchPopoverConfiguration {
    let anchor: MenuAnchorHandle
    var kind: MenuGate.Kind = .cardMenu
    var gap: CGFloat = WorkbenchControlMetrics.redesignSpacing1
    var edgeInset: CGFloat = 0
    var boundary: WorkbenchPopoverBoundary = .viewport
    var shrinksToFit: Bool = true
    var prefersTrailingAlignment: Bool = false
    var maximumHeight: CGFloat = MenuMetrics.maximumHeight
    var fallbackContainerSize: CGSize? = nil
    var fallbackAnchorFrame: CGRect? = nil
    var selectablePositions: [Int] = []
    var allPositions: [Int]? = nil
    var initiallySuppressed: Bool = false
    var telemetry: (menuID: String, trigger: String)? = nil
    var measureSize: ((_ maximumHeight: CGFloat, _ anchorWidth: CGFloat) -> CGSize)? = nil
    var handleKey: (
        (
            _ keyCode: UInt16,
            _ isRepeat: Bool,
            _ highlight: MenuHighlightModel,
            _ dismiss: @escaping () -> Void
        ) -> Bool
    )? = nil
    var onDismiss: (() -> Void)? = nil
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
        @ViewBuilder content: @escaping (
            _ item: Item,
            _ layout: WorkbenchPopoverLayout,
            _ highlight: MenuHighlightModel,
            _ dismiss: @escaping () -> Void
        ) -> MenuContent
    ) -> some View {
        modifier(
            WorkbenchPopoverModifier(
                item: item,
                owner: owner,
                menuGate: menuGate,
                configuration: configuration,
                menuContent: content
            )
        )
    }
}

/// Absorbs stray scroll-wheel events over a directly rendered SwiftUI popover
/// panel without intercepting pointer clicks, drags, or hover hit testing.
private struct MenuWheelSinkView: NSViewRepresentable {
    func makeNSView(context _: Context) -> SinkNSView {
        SinkNSView()
    }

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
    let menuContent: (
        _ item: Item,
        _ layout: WorkbenchPopoverLayout,
        _ highlight: MenuHighlightModel,
        _ dismiss: @escaping () -> Void
    ) -> MenuContent

    @Environment(\.interfaceLayers) private var interfaceLayers
    @Environment(\.interfaceLayerContext) private var layerContext
    @Environment(\.workbenchAccessibility) private var workbenchAccessibility
    @StateObject private var coordinator = WorkbenchPopoverCoordinator<Item>()

    func body(content base: Content) -> some View {
        let _ = coordinator.layoutRevision
        let resolvedOwner = owner ?? layerContext.layer
        let resolvedGate = menuGate ?? interfaceLayers?.menuGate
        let snapshot = coordinator.prepareRender(
            item: item,
            owner: resolvedOwner,
            gate: resolvedGate,
            layers: interfaceLayers,
            accessibility: workbenchAccessibility,
            configuration: configuration,
            offscreenMeasure: { [menuContent] item, layout, highlight, owner, layers, accessibility in
                let view = menuContent(item, layout, highlight, {})
                let host = MenuHostingView(
                    rootView: InterfaceLayerHosting.bridgedMenuRootView(
                        view,
                        layers: layers,
                        owner: owner,
                        workbenchAccessibility: accessibility
                    )
                )
                host.layoutSubtreeIfNeeded()
                return host.fittingSize
            },
            dismissBinding: {
                if item != nil {
                    item = nil
                }
            }
        )

        base
            .background(WorkbenchPopoverBridgeRepresentable(coordinator: coordinator))
            .overlay(alignment: .topLeading) {
                if let snapshot {
                    menuContent(
                        snapshot.item,
                        snapshot.layout,
                        snapshot.highlight,
                        snapshot.dismiss
                    )
                    .background(MenuWheelSinkView())
                    .interfaceLayer(snapshot.owner)
                    .id(snapshot.itemID)
                    .frame(
                        width: snapshot.menuFrame.width,
                        height: snapshot.menuFrame.height,
                        alignment: .topLeading
                    )
                    .offset(
                        x: snapshot.menuFrame.minX,
                        y: snapshot.menuFrame.minY
                    )
                    .zIndex(1000)
                }
            }
            .onDisappear {
                coordinator.dismissFromDisappear()
            }
    }
}

private struct WorkbenchPopoverBridgeRepresentable<Item: Identifiable & Equatable>: NSViewRepresentable {
    let coordinator: WorkbenchPopoverCoordinator<Item>

    func makeNSView(context _: Context) -> BridgeView {
        BridgeView()
    }

    func updateNSView(_ nsView: BridgeView, context _: Context) {
        nsView.coordinator = coordinator
        coordinator.syncBridge(in: nsView)
    }

    static func dismantleNSView(_ nsView: BridgeView, coordinator _: ()) {
        nsView.coordinator?.teardown(for: nsView)
        nsView.coordinator = nil
    }

    @MainActor
    final class BridgeView: NSView {
        weak var coordinator: WorkbenchPopoverCoordinator<Item>?

        override var isFlipped: Bool { true }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            coordinator?.handleBridgeWindowChanged(in: self)
        }

        override func setFrameSize(_ newSize: NSSize) {
            let oldSize = frame.size
            super.setFrameSize(newSize)
            if oldSize != newSize {
                coordinator?.scheduleGeometryRefreshIfNeeded()
            }
        }

        override func layout() {
            super.layout()
            coordinator?.scheduleGeometryRefreshIfNeeded()
        }
    }
}

@MainActor
private final class WorkbenchPopoverCoordinator<Item: Identifiable & Equatable>: ObservableObject {
    struct RenderSnapshot {
        let itemID: AnyHashable
        let item: Item
        let layout: WorkbenchPopoverLayout
        let highlight: MenuHighlightModel
        let menuFrame: CGRect
        let owner: InterfaceLayer
        let dismiss: () -> Void
    }

    private struct ActiveState {
        let itemID: AnyHashable
        var item: Item
        let highlight: MenuHighlightModel
        var owner: InterfaceLayer
        var gate: MenuGate?
        var layers: InterfaceLayerRegistry?
        var accessibility: WorkbenchAccessibilityCoordinator?
        var config: WorkbenchPopoverConfiguration
        var dismissBinding: () -> Void
        var anchorFrame: CGRect
        var containerRect: CGRect
        var menuFrame: CGRect
        var layout: WorkbenchPopoverLayout
        var placementOffset: CGSize
        var lockedMenuSize: CGSize
        var hasResolvedAnchor: Bool
    }

    private struct MeasurementCacheKey: Hashable {
        let itemID: AnyHashable
        let anchorWidthHalfPoints: Int
        let maximumHeightHalfPoints: Int
    }

    typealias OffscreenMeasurer = (
        _ item: Item,
        _ layout: WorkbenchPopoverLayout,
        _ highlight: MenuHighlightModel,
        _ owner: InterfaceLayer,
        _ layers: InterfaceLayerRegistry?,
        _ accessibility: WorkbenchAccessibilityCoordinator?
    ) -> CGSize

    @Published private(set) var layoutRevision: UInt64 = 0

    let hostAnchor = MenuAnchorHandle()
    private let measurementHighlight = MenuHighlightModel()
    private var activeState: ActiveState?
    private var dismissedItemID: AnyHashable?
    private var pendingCloseHighlights: [MenuHighlightModel] = []
    private var offscreenMeasure: OffscreenMeasurer?
    private var measuredSizeCache: [MeasurementCacheKey: CGSize] = [:]
    private var cachedItemByID: [AnyHashable: Item] = [:]

    private var gateSession: MenuGate.Session?
    private var gateSessionItemID: AnyHashable?
    private var gateSessionOwner: InterfaceLayer?
    private var gateSessionKind: MenuGate.Kind?
    private var didApplyBarrierForSession = false
    private var isGeometryRefreshScheduled = false

    private weak var observedWindow: NSWindow?
    private weak var observedClipView: NSClipView?
    nonisolated(unsafe) private var resizeObserverToken: NSObjectProtocol?
    nonisolated(unsafe) private var boundsObserverToken: NSObjectProtocol?

    deinit {
        if let resizeObserverToken {
            NotificationCenter.default.removeObserver(resizeObserverToken)
        }
        if let boundsObserverToken {
            NotificationCenter.default.removeObserver(boundsObserverToken)
        }
    }

    func prepareRender(
        item: Item?,
        owner: InterfaceLayer,
        gate: MenuGate?,
        layers: InterfaceLayerRegistry?,
        accessibility: WorkbenchAccessibilityCoordinator?,
        configuration: (Item) -> WorkbenchPopoverConfiguration,
        offscreenMeasure: @escaping OffscreenMeasurer,
        dismissBinding: @escaping () -> Void
    ) -> RenderSnapshot? {
        self.offscreenMeasure = offscreenMeasure

        guard let item else {
            dismissedItemID = nil
            if let old = activeState {
                pendingCloseHighlights.append(old.highlight)
                activeState = nil
            }
            return nil
        }

        let itemID = AnyHashable(item.id)
        if dismissedItemID == itemID {
            return nil
        }
        dismissedItemID = nil

        let config = configuration(item)
        if var existing = activeState, existing.itemID == itemID {
            let itemChanged = existing.item != item
            existing.item = item
            existing.owner = owner
            existing.gate = gate
            existing.layers = layers
            existing.accessibility = accessibility
            existing.config = config
            existing.dismissBinding = dismissBinding
            if !existing.hasResolvedAnchor || itemChanged {
                let placement = computeOpeningPlacement(
                    item: item,
                    itemID: itemID,
                    config: config,
                    owner: owner,
                    layers: layers,
                    accessibility: accessibility
                )
                existing.anchorFrame = placement.anchorFrame
                existing.containerRect = placement.containerRect
                existing.menuFrame = placement.menuFrame
                existing.layout = placement.layout
                existing.placementOffset = placement.placementOffset
                existing.lockedMenuSize = placement.lockedMenuSize
                existing.hasResolvedAnchor = placement.hasResolvedAnchor
            }
            activeState = existing
            return makeSnapshot(from: existing)
        }

        if let old = activeState {
            pendingCloseHighlights.append(old.highlight)
        }

        let openStartedAt = ProcessInfo.processInfo.systemUptime
        let highlight = MenuHighlightModel()
        highlight.open(
            selectablePositions: config.selectablePositions,
            allPositions: config.allPositions,
            initiallySuppressed: config.initiallySuppressed
        )

        let placement = computeOpeningPlacement(
            item: item,
            itemID: itemID,
            config: config,
            owner: owner,
            layers: layers,
            accessibility: accessibility
        )

        if let telemetry = config.telemetry {
            let measureMs = max(
                0,
                (ProcessInfo.processInfo.systemUptime - openStartedAt) * 1_000
            )
            DebugInteractionLatencyProbe.markMenuTriggerContext(
                menuID: telemetry.menuID,
                trigger: telemetry.trigger,
                startedAt: openStartedAt,
                measureMs: measureMs
            )
        }

        let nextState = ActiveState(
            itemID: itemID,
            item: item,
            highlight: highlight,
            owner: owner,
            gate: gate,
            layers: layers,
            accessibility: accessibility,
            config: config,
            dismissBinding: dismissBinding,
            anchorFrame: placement.anchorFrame,
            containerRect: placement.containerRect,
            menuFrame: placement.menuFrame,
            layout: placement.layout,
            placementOffset: placement.placementOffset,
            lockedMenuSize: placement.lockedMenuSize,
            hasResolvedAnchor: placement.hasResolvedAnchor
        )
        activeState = nextState
        return makeSnapshot(from: nextState)
    }

    func syncBridge(in view: WorkbenchPopoverBridgeRepresentable<Item>.BridgeView) {
        hostAnchor.attach(view)
        flushPendingHighlightCloses()

        guard let state = activeState else {
            closeGateSession()
            removeObservers()
            return
        }

        updateObservers(for: view)
        if !state.hasResolvedAnchor {
            scheduleGeometryRefreshIfNeeded()
        }

        let needsNewSession = gateSession == nil
            || gateSessionItemID != state.itemID
            || gateSessionOwner != state.owner
            || gateSessionKind != state.config.kind

        guard needsNewSession else {
            return
        }

        let previousSession = gateSession
        let itemID = state.itemID
        let currentWindow = view.window
        let newSession = state.gate?.open(
            MenuGate.Client(
                owner: state.owner,
                kind: state.config.kind,
                window: { [weak view] in view?.window },
                isPointerOnMenu: { [weak self, weak view] event in
                    guard let self, let view, let menuFrame = self.activeState?.menuFrame else {
                        return false
                    }
                    let point = view.convert(event.locationInWindow, from: nil)
                    return menuFrame.contains(point)
                },
                isPointerOnAnchorControl: { [weak self, weak view] event in
                    guard let self,
                          let view,
                          let anchorFrame = self.activeState?.anchorFrame,
                          !anchorFrame.isEmpty
                    else {
                        return false
                    }
                    let point = view.convert(event.locationInWindow, from: nil)
                    return anchorFrame.contains(point)
                },
                notePointer: nil,
                handleKey: { [weak self] keyCode, isRepeat in
                    self?.handleKeyDown(keyCode: keyCode, isRepeat: isRepeat) ?? false
                },
                dismiss: { [weak self] _ in
                    self?.dismissFromGate(itemID: itemID)
                }
            )
        )
        gateSession = newSession
        gateSessionItemID = itemID
        gateSessionOwner = state.owner
        gateSessionKind = state.config.kind
        didApplyBarrierForSession = (newSession != nil && currentWindow != nil)
        if previousSession != nil,
           let currentWindow,
           state.config.kind != .colorPicker
        {
            state.gate?.applyBarrier(to: currentWindow)
        }
        previousSession?.close()
    }

    func handleBridgeWindowChanged(in view: WorkbenchPopoverBridgeRepresentable<Item>.BridgeView) {
        hostAnchor.attach(view)
        guard let state = activeState else {
            removeObservers()
            return
        }
        updateObservers(for: view)
        if let window = view.window, gateSession != nil, !didApplyBarrierForSession {
            state.gate?.applyBarrier(to: window)
            didApplyBarrierForSession = true
        }
        scheduleGeometryRefreshIfNeeded()
    }

    func scheduleGeometryRefreshIfNeeded() {
        guard let state = activeState else { return }
        if state.hasResolvedAnchor && !hasPendingGeometryDelta(for: state) {
            return
        }
        guard !isGeometryRefreshScheduled else { return }
        isGeometryRefreshScheduled = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isGeometryRefreshScheduled = false
            self.refreshGeometry()
        }
    }

    func dismissFromDisappear() {
        flushPendingHighlightCloses()
        guard let state = activeState else {
            closeGateSession()
            removeObservers()
            return
        }
        closeGateSession()
        state.highlight.close()
        removeObservers()
        activeState = nil
        state.config.onDismiss?()
        state.dismissBinding()
    }

    func teardown(for view: NSView) {
        hostAnchor.detach(view)
        closeGateSession()
        flushPendingHighlightCloses()
        activeState?.highlight.close()
        removeObservers()
        activeState = nil
    }

    // MARK: - Private

    private func makeSnapshot(from state: ActiveState) -> RenderSnapshot {
        RenderSnapshot(
            itemID: state.itemID,
            item: state.item,
            layout: state.layout,
            highlight: state.highlight,
            menuFrame: state.menuFrame,
            owner: state.owner,
            dismiss: { [weak self] in
                self?.dismissFromAction(itemID: state.itemID)
            }
        )
    }

    private func dismissFromAction(itemID: AnyHashable) {
        guard let state = activeState, state.itemID == itemID else { return }
        closeGateSession()
        state.highlight.close()
        removeObservers()
        activeState = nil
        state.config.onDismiss?()
        state.dismissBinding()
    }

    private func dismissFromGate(itemID: AnyHashable) {
        guard let state = activeState, state.itemID == itemID else { return }
        dismissedItemID = itemID
        closeGateSession()
        state.highlight.close()
        removeObservers()
        activeState = nil
        state.config.onDismiss?()
        state.dismissBinding()
        Task { @MainActor [weak self] in
            if self?.dismissedItemID == itemID {
                self?.dismissedItemID = nil
            }
        }
    }

    private func handleKeyDown(keyCode: UInt16, isRepeat: Bool) -> Bool {
        guard let state = activeState, let handleKey = state.config.handleKey else {
            return false
        }
        let itemID = state.itemID
        return handleKey(keyCode, isRepeat, state.highlight) { [weak self] in
            self?.dismissFromAction(itemID: itemID)
        }
    }

    private func flushPendingHighlightCloses() {
        guard !pendingCloseHighlights.isEmpty else { return }
        for highlight in pendingCloseHighlights {
            highlight.close()
        }
        pendingCloseHighlights.removeAll()
    }

    private func closeGateSession() {
        gateSession?.close()
        gateSession = nil
        gateSessionItemID = nil
        gateSessionOwner = nil
        gateSessionKind = nil
        didApplyBarrierForSession = false
    }

    private func updateObservers(for view: NSView) {
        let window = view.window
        let clipView = view.enclosingScrollView?.contentView

        if observedWindow !== window {
            if let resizeObserverToken {
                NotificationCenter.default.removeObserver(resizeObserverToken)
                self.resizeObserverToken = nil
            }
            observedWindow = window
            if let window {
                resizeObserverToken = NotificationCenter.default.addObserver(
                    forName: NSWindow.didResizeNotification,
                    object: window,
                    queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.refreshGeometry()
                    }
                }
            }
        }

        if observedClipView !== clipView {
            if let boundsObserverToken {
                NotificationCenter.default.removeObserver(boundsObserverToken)
                self.boundsObserverToken = nil
            }
            observedClipView = clipView
            if let clipView {
                clipView.postsBoundsChangedNotifications = true
                boundsObserverToken = NotificationCenter.default.addObserver(
                    forName: NSView.boundsDidChangeNotification,
                    object: clipView,
                    queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.refreshGeometry()
                    }
                }
            }
        }
    }

    private func removeObservers() {
        if let resizeObserverToken {
            NotificationCenter.default.removeObserver(resizeObserverToken)
            self.resizeObserverToken = nil
        }
        if let boundsObserverToken {
            NotificationCenter.default.removeObserver(boundsObserverToken)
            self.boundsObserverToken = nil
        }
        observedWindow = nil
        observedClipView = nil
    }

    private func hasPendingGeometryDelta(for state: ActiveState) -> Bool {
        guard let anchor = state.config.anchor.frame(in: hostAnchor),
              let container = hostAnchor.visibleContainerRect(
                  fallbackSize: state.config.fallbackContainerSize
              )
        else {
            return false
        }
        if !state.hasResolvedAnchor {
            return true
        }
        if !rectsRoughlyEqual(anchor, state.anchorFrame) {
            return true
        }
        if case .belowAnchor = state.config.boundary,
           !rectsRoughlyEqual(container, state.containerRect)
        {
            return true
        }
        return false
    }

    private func refreshGeometry() {
        guard var state = activeState else { return }
        guard let anchor = state.config.anchor.frame(in: hostAnchor),
              let container = hostAnchor.visibleContainerRect(
                  fallbackSize: state.config.fallbackContainerSize
              )
        else {
            return
        }

        if !state.hasResolvedAnchor {
            let placement = computeOpeningPlacement(
                item: state.item,
                itemID: state.itemID,
                config: state.config,
                owner: state.owner,
                layers: state.layers,
                accessibility: state.accessibility
            )
            state.anchorFrame = placement.anchorFrame
            state.containerRect = placement.containerRect
            state.menuFrame = placement.menuFrame
            state.layout = placement.layout
            state.placementOffset = placement.placementOffset
            state.lockedMenuSize = placement.lockedMenuSize
            state.hasResolvedAnchor = placement.hasResolvedAnchor
            activeState = state
            layoutRevision &+= 1
            return
        }

        switch state.config.boundary {
        case .belowAnchor:
            guard !rectsRoughlyEqual(anchor, state.anchorFrame)
                || !rectsRoughlyEqual(container, state.containerRect)
            else {
                return
            }
            let placement = computeOpeningPlacement(
                item: state.item,
                itemID: state.itemID,
                config: state.config,
                owner: state.owner,
                layers: state.layers,
                accessibility: state.accessibility
            )
            let didChange = !rectsRoughlyEqual(placement.menuFrame, state.menuFrame)
                || state.layout != placement.layout
                || !rectsRoughlyEqual(placement.anchorFrame, state.anchorFrame)
            state.anchorFrame = placement.anchorFrame
            state.containerRect = placement.containerRect
            state.menuFrame = placement.menuFrame
            state.layout = placement.layout
            state.placementOffset = placement.placementOffset
            state.lockedMenuSize = placement.lockedMenuSize
            activeState = state
            if didChange {
                layoutRevision &+= 1
            }

        case .viewport:
            guard !rectsRoughlyEqual(anchor, state.anchorFrame) else {
                return
            }
            let nextFrame = MenuPlacement.followingFrame(
                anchor: anchor,
                offset: state.placementOffset,
                menuSize: state.lockedMenuSize
            )
            state.anchorFrame = anchor
            state.containerRect = container
            let didChange = !rectsRoughlyEqual(nextFrame, state.menuFrame)
            state.menuFrame = nextFrame
            activeState = state
            if didChange {
                layoutRevision &+= 1
            }
        }
    }

    private func computeOpeningPlacement(
        item: Item,
        itemID: AnyHashable,
        config: WorkbenchPopoverConfiguration,
        owner: InterfaceLayer,
        layers: InterfaceLayerRegistry?,
        accessibility: WorkbenchAccessibilityCoordinator?
    ) -> (
        anchorFrame: CGRect,
        containerRect: CGRect,
        menuFrame: CGRect,
        layout: WorkbenchPopoverLayout,
        placementOffset: CGSize,
        lockedMenuSize: CGSize,
        hasResolvedAnchor: Bool
    ) {
        let resolvedAnchor = config.anchor.frame(in: hostAnchor)
        let resolvedContainer = hostAnchor.visibleContainerRect(
            fallbackSize: config.fallbackContainerSize
        )
        let hasResolvedAnchor = resolvedAnchor != nil && resolvedContainer != nil
        let anchorFrame = resolvedAnchor ?? config.fallbackAnchorFrame ?? .zero
        let containerRect = resolvedContainer
            ?? config.fallbackContainerSize.map { CGRect(origin: .zero, size: $0) }
            ?? .zero
        let anchorWidth = anchorFrame.width

        switch config.boundary {
        case .belowAnchor(let bottomInset):
            let belowContainer = MenuPlacement.belowAnchorContainer(
                in: containerRect,
                anchor: anchorFrame,
                gap: config.gap,
                bottomInset: bottomInset
            )
            let effectiveContainer = config.edgeInset > 0
                ? belowContainer.insetBy(dx: config.edgeInset, dy: 0)
                : belowContainer
            let resolvedMaxHeight = min(config.maximumHeight, effectiveContainer.height)
            let layout = WorkbenchPopoverLayout(
                anchorWidth: anchorWidth,
                maximumHeight: resolvedMaxHeight
            )
            let measuredSize = resolveMenuSize(
                item: item,
                itemID: itemID,
                layout: layout,
                config: config,
                owner: owner,
                layers: layers,
                accessibility: accessibility
            )
            let openingFrame = MenuPlacement.openingFrame(
                anchor: anchorFrame,
                menuSize: measuredSize,
                in: effectiveContainer,
                gap: config.gap,
                edgeInset: 0,
                shrinksToFit: true,
                prefersTrailingAlignment: config.prefersTrailingAlignment
            )
            return (
                anchorFrame: anchorFrame,
                containerRect: containerRect,
                menuFrame: openingFrame,
                layout: layout,
                placementOffset: MenuPlacement.offset(from: anchorFrame, to: openingFrame),
                lockedMenuSize: openingFrame.size,
                hasResolvedAnchor: hasResolvedAnchor
            )

        case .viewport:
            let initialLayout = WorkbenchPopoverLayout(
                anchorWidth: anchorWidth,
                maximumHeight: config.maximumHeight
            )
            let naturalSize = resolveMenuSize(
                item: item,
                itemID: itemID,
                layout: initialLayout,
                config: config,
                owner: owner,
                layers: layers,
                accessibility: accessibility
            )
            var finalSize = naturalSize
            var resolvedMaxHeight = config.maximumHeight
            var openingFrame = MenuPlacement.openingFrame(
                anchor: anchorFrame,
                menuSize: naturalSize,
                in: containerRect,
                gap: config.gap,
                edgeInset: config.edgeInset,
                shrinksToFit: config.shrinksToFit,
                prefersTrailingAlignment: config.prefersTrailingAlignment
            )
            if config.shrinksToFit, openingFrame.height < naturalSize.height {
                resolvedMaxHeight = openingFrame.height
                let shrunkLayout = WorkbenchPopoverLayout(
                    anchorWidth: anchorWidth,
                    maximumHeight: resolvedMaxHeight
                )
                finalSize = resolveMenuSize(
                    item: item,
                    itemID: itemID,
                    layout: shrunkLayout,
                    config: config,
                    owner: owner,
                    layers: layers,
                    accessibility: accessibility
                )
                openingFrame = MenuPlacement.openingFrame(
                    anchor: anchorFrame,
                    menuSize: finalSize,
                    in: containerRect,
                    gap: config.gap,
                    edgeInset: config.edgeInset,
                    shrinksToFit: true,
                    prefersTrailingAlignment: config.prefersTrailingAlignment
                )
            }
            return (
                anchorFrame: anchorFrame,
                containerRect: containerRect,
                menuFrame: openingFrame,
                layout: WorkbenchPopoverLayout(
                    anchorWidth: anchorWidth,
                    maximumHeight: resolvedMaxHeight
                ),
                placementOffset: MenuPlacement.offset(from: anchorFrame, to: openingFrame),
                lockedMenuSize: finalSize,
                hasResolvedAnchor: hasResolvedAnchor
            )
        }
    }

    private func resolveMenuSize(
        item: Item,
        itemID: AnyHashable,
        layout: WorkbenchPopoverLayout,
        config: WorkbenchPopoverConfiguration,
        owner: InterfaceLayer,
        layers: InterfaceLayerRegistry?,
        accessibility: WorkbenchAccessibilityCoordinator?
    ) -> CGSize {
        if let measureSize = config.measureSize {
            return measureSize(layout.maximumHeight, layout.anchorWidth)
        }
        if cachedItemByID[itemID] != item {
            cachedItemByID[itemID] = item
            measuredSizeCache = measuredSizeCache.filter { $0.key.itemID != itemID }
        }
        let cacheKey = MeasurementCacheKey(
            itemID: itemID,
            anchorWidthHalfPoints: Int((layout.anchorWidth * 2).rounded()),
            maximumHeightHalfPoints: Int((layout.maximumHeight * 2).rounded())
        )
        if let cached = measuredSizeCache[cacheKey] {
            return cached
        }
        let measured = offscreenMeasure?(
            item,
            layout,
            measurementHighlight,
            owner,
            layers,
            accessibility
        ) ?? .zero
        measuredSizeCache[cacheKey] = measured
        return measured
    }

    private func rectsRoughlyEqual(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        abs(lhs.origin.x - rhs.origin.x) < 0.05
            && abs(lhs.origin.y - rhs.origin.y) < 0.05
            && abs(lhs.size.width - rhs.size.width) < 0.05
            && abs(lhs.size.height - rhs.size.height) < 0.05
    }
}
