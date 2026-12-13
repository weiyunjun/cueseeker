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
    var shortcutKeycaps: [PlaybackCueFooterKeycap] = []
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

            if trailingIcon != nil || !shortcutKeycaps.isEmpty {
                Spacer(minLength: 0)
            }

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
            } else if !shortcutKeycaps.isEmpty {
                HStack(spacing: WorkbenchControlMetrics.redesignSpacing1) {
                    ForEach(shortcutKeycaps.indices, id: \.self) { index in
                        PlaybackCueFooterKeycapView(
                            keycap: shortcutKeycaps[index],
                            background: isRowHighlighted
                                ? WorkbenchRedesignColors.popoverSurfaceKeycapHoverBg
                                : WorkbenchRedesignColors.popoverSurfaceKeycapBg
                        )
                    }
                }
                .foregroundStyle(
                    isEnabled
                        ? WorkbenchRedesignColors.textMuted
                        : WorkbenchRedesignColors.textDisabled
                )
                .fixedSize()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
        .workbenchMenuItemFocusRing(isAccessibilityFocused)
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

    private var isRowHighlighted: Bool {
        isEnabled && (isHighlighted || isRowHovered)
    }

    private var rowBackground: Color {
        guard isRowHighlighted else { return .clear }
        return isDestructive
            ? WorkbenchRedesignColors.dangerBgHover
            : WorkbenchRedesignColors.bgHover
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

extension View {
    func workbenchMenuItemFocusRing(
        _ isFocused: Bool,
        surface: MenuSurface = .workbench
    ) -> some View {
        overlay {
            if isFocused {
                RoundedRectangle(
                    cornerRadius: WorkbenchControlMetrics.redesignMenuItemRadius,
                    style: .continuous
                )
                .strokeBorder(
                    surface == .playerChrome ? PlaybackTheme.focusRing : WorkbenchRedesignColors.focusRing,
                    lineWidth: WorkbenchControlMetrics.redesignFocusRingWidth
                )
                .allowsHitTesting(false)
            }
        }
    }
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
    var rowVerticalRange: ((_ position: Int) -> (minY: CGFloat, maxY: CGFloat))? = nil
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
        // Reveal the initially highlighted item (e.g. keyboard/accessibility open)
        // or center the checked radio item on pointer-opened scrolling menus.
        // The wheel and scrollbar bump neither signal, so they never pull back.
        .onAppear {
            if let position = highlight.revealPosition {
                resolvedScrollController.scroll(
                    to: scrollTarget(for: position),
                    alignment: .minimal(edgePadding: MenuMetrics.padding)
                )
            } else if let checkedPosition {
                resolvedScrollController.scroll(
                    to: scrollTarget(for: checkedPosition),
                    alignment: .centered
                )
            }
        }
        .onChange(of: highlight.keyboardMoveCount) { _ in
            guard let position = highlight.revealPosition else { return }
            resolvedScrollController.scroll(
                to: scrollTarget(for: position),
                alignment: .minimal(edgePadding: MenuMetrics.padding)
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

    private func scrollTarget(for position: Int) -> WorkbenchScrollViewController.ScrollTarget {
        if let rowVerticalRange {
            let range = rowVerticalRange(position)
            return .range(minY: range.minY, maxY: range.maxY)
        }
        return .row(position)
    }
}

struct WorkbenchCardMenuItem: Identifiable {
    let id: String
    let title: String
    var icon: AppIcon?
    var iconWeight: AppIconWeight?
    var shortcutAction: PlaybackShortcutAction?
    var isEnabled: Bool
    var isDestructive: Bool
    let isDivider: Bool
    let action: () -> Void

    var isSelectable: Bool {
        !isDivider && isEnabled
    }

    init(
        id: String? = nil,
        title: String,
        icon: AppIcon? = nil,
        iconWeight: AppIconWeight? = nil,
        shortcutAction: PlaybackShortcutAction? = nil,
        isEnabled: Bool = true,
        isDestructive: Bool = false,
        action: @escaping () -> Void
    ) {
        self.id = id ?? shortcutAction?.rawValue ?? title
        self.title = title
        self.icon = icon
        self.iconWeight = iconWeight
        self.shortcutAction = shortcutAction
        self.isEnabled = isEnabled
        self.isDestructive = isDestructive
        self.isDivider = false
        self.action = action
    }

    private init(dividerID: String) {
        self.id = dividerID
        self.title = ""
        self.icon = nil
        self.iconWeight = nil
        self.shortcutAction = nil
        self.isEnabled = false
        self.isDestructive = false
        self.isDivider = true
        self.action = {}
    }

    static func divider() -> WorkbenchCardMenuItem {
        WorkbenchCardMenuItem(dividerID: "__divider__:\(UUID().uuidString)")
    }

    static func selectablePositions(in items: [WorkbenchCardMenuItem]) -> [Int] {
        items.indices.filter { items[$0].isSelectable }
    }

    static func selectableItemIDs(in items: [WorkbenchCardMenuItem]) -> [Int: String] {
        Dictionary(uniqueKeysWithValues: items.enumerated().compactMap { $0.element.isSelectable ? ($0.offset, $0.element.id) : nil })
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

struct WorkbenchCardMenuPopover: View {
    private static let titleFont = NSFont.systemFont(
        ofSize: WorkbenchControlMetrics.redesignFontSizeTable,
        weight: .regular
    )
    private static let keycapFont = NSFont.systemFont(
        ofSize: WorkbenchControlMetrics.redesignFontSizeCaption,
        weight: .medium
    )
    static let dividerHeight: CGFloat = 1 + WorkbenchControlMetrics.redesignMenuDividerGap * 2

    static func itemStackWidth(
        for items: [WorkbenchCardMenuItem],
        minWidth: CGFloat = 160,
        shortcuts: PlaybackShortcutKeymap? = nil
    ) -> CGFloat {
        let titleAttributes: [NSAttributedString.Key: Any] = [.font: titleFont]
        let keycapAttributes: [NSAttributedString.Key: Any] = [.font: keycapFont]
        var maxRowWidth = minWidth
        for item in items where !item.isDivider {
            var rowWidth = WorkbenchControlMetrics.redesignMenuItemHorizontalPadding * 2
                + ceil((item.title as NSString).size(withAttributes: titleAttributes).width)
            if item.icon != nil {
                rowWidth += WorkbenchControlMetrics.redesignMenuItemSymbolFontSizeMacOS
                    + WorkbenchControlMetrics.redesignSpacing2
            }
            let keycaps = item.shortcutAction.flatMap {
                shortcuts?.effectiveKey(for: $0)?.keycaps
            } ?? []
            if !keycaps.isEmpty {
                let keycapsWidth = keycaps.reduce(CGFloat(0)) { total, keycap in
                    let contentWidth: CGFloat
                    switch keycap {
                    case .text(let text):
                        contentWidth = ceil((text as NSString).size(withAttributes: keycapAttributes).width)
                    case .icon:
                        contentWidth = WorkbenchControlMetrics.redesignKeycapIconSize
                    }
                    let capWidth = max(
                        WorkbenchControlMetrics.redesignKeycapHeight,
                        contentWidth + WorkbenchControlMetrics.redesignKeycapHorizontalPadding * 2
                    )
                    return total + capWidth
                } + CGFloat(keycaps.count - 1) * WorkbenchControlMetrics.redesignSpacing1
                rowWidth += WorkbenchControlMetrics.redesignSpacing2 * 2 + keycapsWidth
            }
            maxRowWidth = max(maxRowWidth, ceil(rowWidth))
        }
        return maxRowWidth
    }

    static func panelSize(
        for items: [WorkbenchCardMenuItem],
        minWidth: CGFloat = 160,
        shortcuts: PlaybackShortcutKeymap? = nil,
        maximumHeight: CGFloat = MenuMetrics.maximumHeight
    ) -> CGSize {
        let contentHeight = items.reduce(CGFloat(0)) { total, item in
            total + (item.isDivider ? dividerHeight : WorkbenchControlMetrics.redesignMenuItemHeight)
        }
        return MenuMetrics.panelSize(
            itemStackWidth: itemStackWidth(for: items, minWidth: minWidth, shortcuts: shortcuts),
            contentHeight: contentHeight,
            maximumHeight: maximumHeight
        )
    }

    let items: [WorkbenchCardMenuItem]
    @ObservedObject var highlight: MenuHighlightModel
    var maximumHeight: CGFloat = MenuMetrics.maximumHeight
    var minWidth: CGFloat = 160
    var shortcuts: PlaybackShortcutKeymap? = nil
    let onDismiss: () -> Void

    var body: some View {
        let resolvedItemStackWidth = Self.itemStackWidth(
            for: items,
            minWidth: minWidth,
            shortcuts: shortcuts
        )
        WorkbenchPopoverPanel(
            maximumHeight: maximumHeight,
            highlight: highlight
        ) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.offset) { position, item in
                    if item.isDivider {
                        WorkbenchMenuDivider()
                    } else {
                        WorkbenchPopoverRow(
                            title: item.title,
                            isHighlighted: highlight.isSelected(position),
                            isRowHovered: highlight.isHovered(position),
                            isAccessibilityFocused: highlight.isAccessibilityFocused(position),
                            icon: item.icon,
                            iconWeight: item.iconWeight,
                            showsCheckmarkSlot: false,
                            isEnabled: item.isEnabled,
                            isDestructive: item.isDestructive,
                            action: {
                                onDismiss()
                                item.action()
                            },
                            shortcutKeycaps: item.shortcutAction.flatMap {
                                shortcuts?.effectiveKey(for: $0)?.keycaps
                            } ?? [],
                            onHoverChange: { isHovered in
                                highlight.noteHover(isHovered, at: position)
                            }
                        )
                        .workbenchMenuRow(position)
                    }
                }
            }
            .frame(width: resolvedItemStackWidth, alignment: .leading)
        }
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
    var selectableItemIDs: [Int: String] = [:]
    var initiallySuppressed: Bool = false
    var highlightsFirstItem: Bool = false
    var telemetry: (menuID: String, trigger: String)? = nil
    var measureSize: ((_ maximumHeight: CGFloat, _ anchorWidth: CGFloat) -> CGSize)? = nil
    var resolveWrappedSizeAndLayout: ((_ roomWidth: CGFloat, _ boundsHeight: CGFloat, _ anchorWidth: CGFloat) -> (size: CGSize, layout: WorkbenchPopoverLayout))? = nil
    var onActivate: ((Int) -> Void)? = nil
    var handleKey: ((_ keyCode: UInt16, _ modifierFlags: NSEvent.ModifierFlags, _ isRepeat: Bool, _ highlight: MenuHighlightModel, _ dismiss: @escaping () -> Void) -> Bool)? = nil
    var handleControllerButton: ((_ button: ControllerButton, _ isRepeat: Bool, _ dismiss: @escaping () -> Void) -> Bool)? = nil
    var onDismiss: (() -> Void)? = nil
}

/// Declarative configuration for a single-level submenu attached to `.workbenchPopover`.
struct WorkbenchPopoverSubmenuConfiguration<SubmenuParent: Hashable> {
    let selectablePositions: (SubmenuParent) -> [Int]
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

    func body(content base: Content) -> some View {
        let _ = coordinator.geometrySyncRevision
        let resolvedOwner = owner ?? layerContext.layer
        let resolvedGate = menuGate ?? interfaceLayers?.menuGate
        let playbackCoversWorkbenchPage = resolvedOwner == .workbenchPage
            && isWorkbenchPageCovered
            && (interfaceLayers?.isOpen(.playbackPage) == true)
        let active = coordinator.prepare(
            item: item,
            owner: resolvedOwner,
            surface: interfaceLayers?.tooltipSurface ?? .main,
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
                    coordinator.scheduleGeometrySyncIfNeeded()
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
                    { point, timestamp in
                        let openParent = trackedState.openParent
                        let matchingSubmenuFrame = openParent.flatMap {
                            resolvedSubmenu?.parent == $0 ? resolvedSubmenu?.frame : nil
                        }
                        let triggerFrame = openParent
                            .flatMap { trackedState.parentItemFrame(for: $0) }
                            .map { $0.offsetBy(dx: active.menuFrame.minX, dy: active.menuFrame.minY) }
                        trackedState.notePointer(
                            point,
                            timestamp: timestamp,
                            parentMenuFrame: active.menuFrame,
                            triggerFrame: triggerFrame,
                            submenuFrame: matchingSubmenuFrame
                        )
                    }
                },
                handleKey: { keyCode, modifierFlags, isRepeat in
                    coordinator.handleKeyDown(
                        openID: active.openID,
                        keyCode: keyCode,
                        modifierFlags: modifierFlags,
                        isRepeat: isRepeat,
                        submenuState: activeSubmenuState,
                        dismiss: dismiss
                    )
                },
                handleControllerButton: { button, isRepeat in
                    coordinator.handleControllerButton(
                        openID: active.openID,
                        button: button,
                        isRepeat: isRepeat,
                        dismiss: dismiss
                    )
                },
                clearAccessibility: {
                    _ = active.highlight.clearAccessibility()
                    _ = coordinator.submenuHighlight.clearAccessibility()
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
        var hostContainerSize: CGSize = .zero
        var placementEdgeInset: CGFloat = 0
        var hasResolvedAnchor = false
    }

    @Published private(set) var geometrySyncRevision: UInt64 = 0
    let hostAnchor = MenuAnchorHandle()
    let submenuHighlight = MenuHighlightModel()
    let inertSubmenuState = MenuSubmenuState<SubmenuParent>()
    private var active: Active?
    private var hasPendingGeometrySync = false

    var needsAnchorResolution: Bool { active?.hasResolvedAnchor == false }

    func prepare(
        item: Item?,
        owner: InterfaceLayer,
        surface: TooltipSurface,
        submenuState: MenuSubmenuState<SubmenuParent>?,
        configuration: (Item) -> WorkbenchPopoverConfiguration,
        submenuConfiguration: ((Item) -> WorkbenchPopoverSubmenuConfiguration<SubmenuParent>?)?,
        measureDynamic: (Item, WorkbenchPopoverLayout, MenuHighlightModel) -> CGSize
    ) -> Active? {
        guard let item else {
            active = nil
            hasPendingGeometrySync = false
            return nil
        }

        submenuHighlight.surface = surface
        let itemID = AnyHashable(item.id)
        let config = configuration(item)
        let subConfig = submenuConfiguration?(item)
        let openStartedAt = ProcessInfo.processInfo.systemUptime
        var next: Active
        let needsPlacement: Bool
        var needsPostLayoutAnchorSync = false
        if var existing = active,
           existing.itemID == itemID,
           existing.owner == owner,
           existing.config.kind == config.kind
        {
            let itemChanged = existing.item != item
            existing.item = item
            existing.config = config
            existing.submenuConfig = subConfig
            existing.highlight.surface = surface
            existing.highlight.updateSelectablePositions(
                config.selectablePositions, selectableItemIDs: config.selectableItemIDs, notifies: false
            )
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
                    existing.hostContainerSize = visibleRect.size
                }
            } else {
                let handleChanged = handleGeometryDiffers(for: config.anchor, active: existing)
                if case .handle = config.anchor { needsPostLayoutAnchorSync = itemChanged }
                needsPlacement = itemChanged || handleChanged
            }
            next = existing
        } else {
            let highlight = MenuHighlightModel(surface: surface)
            highlight.open(
                selectablePositions: config.selectablePositions,
                selectableItemIDs: config.selectableItemIDs,
                initiallySuppressed: config.initiallySuppressed,
                highlightsFirstItem: MenuHighlightModel.consumeArmedNonPointerMenuOpen() || config.highlightsFirstItem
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
            submenuState.onOpenParentChange = { [weak self, weak submenuState] openParent in
                guard let self, let submenuState, let current = self.active, current.openID == openID else { return }
                self.syncSubmenuHighlight(for: openParent, submenuConfig: current.submenuConfig, highlightsFirstItem: submenuState.opensSubmenuHighlightingFirstItem)
            }
            if let openParent = submenuState.openParent, !submenuHighlight.isOpen {
                syncSubmenuHighlight(for: openParent, submenuConfig: subConfig, highlightsFirstItem: submenuState.opensSubmenuHighlightingFirstItem)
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
            next.hostContainerSize = resolved.hostContainerSize
            next.placementEdgeInset = resolved.edgeInset
            next.hasResolvedAnchor = true
        }
        active = next
        if needsPostLayoutAnchorSync {
            scheduleGeometrySyncIfNeeded()
        }
        return next
    }

    func scheduleGeometrySyncIfNeeded() {
        guard active != nil, !hasPendingGeometrySync else { return }
        hasPendingGeometrySync = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.hasPendingGeometrySync = false
            guard let current = self.active else { return }
            self.hostAnchor.window?.layoutIfNeeded()
            if !current.hasResolvedAnchor || self.handleGeometryDiffers(for: current.config.anchor, active: current) {
                self.geometrySyncRevision &+= 1
            }
        }
    }

    private func handleGeometryDiffers(for anchor: WorkbenchPopoverAnchor, active: Active) -> Bool {
        guard case .handle(let handle) = anchor else { return false }
        if let size = hostAnchor.visibleContainerRect()?.size,
           abs(size.width - active.hostContainerSize.width) > 0.25 || abs(size.height - active.hostContainerSize.height) > 0.25 { return true }
        guard let current = handle.frame(in: hostAnchor) else { return false }
        guard let previous = active.anchorFrame else { return true }
        return abs(current.minX - previous.minX) > 0.25 || abs(current.minY - previous.minY) > 0.25
            || abs(current.width - previous.width) > 0.25 || abs(current.height - previous.height) > 0.25
    }

    private func syncSubmenuHighlight(
        for openParent: SubmenuParent?,
        submenuConfig: WorkbenchPopoverSubmenuConfiguration<SubmenuParent>?,
        highlightsFirstItem: Bool
    ) {
        guard let openParent, let submenuConfig else {
            submenuHighlight.close()
            return
        }
        submenuHighlight.open(
            selectablePositions: submenuConfig.selectablePositions(openParent),
            initiallySuppressed: submenuConfig.initiallySuppressed,
            highlightsFirstItem: highlightsFirstItem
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
        modifierFlags: NSEvent.ModifierFlags,
        isRepeat: Bool,
        submenuState: MenuSubmenuState<SubmenuParent>?,
        dismiss: @escaping () -> Void
    ) -> Bool {
        guard let current = active, current.openID == openID else { return false }
        if let handleKey = current.config.handleKey,
           handleKey(keyCode, modifierFlags, isRepeat, current.highlight, dismiss)
        {
            return true
        }
        if let submenuState, let submenuConfig = current.submenuConfig {
            return submenuState.handleMenuKey(
                keyCode: keyCode,
                modifierFlags: modifierFlags,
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
            modifierFlags: modifierFlags,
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

    func handleControllerButton(
        openID: UUID,
        button: ControllerButton,
        isRepeat: Bool,
        dismiss: @escaping () -> Void
    ) -> Bool {
        guard let current = active, current.openID == openID else { return false }
        return current.config.handleControllerButton?(button, isRepeat, dismiss) ?? false
    }

    func dismiss(
        openID: UUID,
        submenuState: MenuSubmenuState<SubmenuParent>?,
        clearBinding: () -> Void
    ) {
        guard let current = active, current.openID == openID else { return }
        active = nil
        hasPendingGeometrySync = false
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
        hasPendingGeometrySync = false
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
        hasPendingGeometrySync = false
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
    ) -> (anchorFrame: CGRect?, placementAnchor: CGRect, menuFrame: CGRect, layout: WorkbenchPopoverLayout, container: CGRect, hostContainerSize: CGSize, edgeInset: CGFloat)? {
        let placementAnchor: CGRect
        let gateAnchorFrame: CGRect?
        switch config.anchor {
        case .hostFrame(let frame):
            let layout = WorkbenchPopoverLayout(
                anchorWidth: frame.width,
                maximumHeight: frame.height
            )
            let container = hostAnchor.visibleContainerRect() ?? frame
            return (nil, frame, frame, layout, container, container.size, config.edgeInset)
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
            return (gateAnchorFrame, placementAnchor, frame, wrappedLayout, container, containerRect.size, resolvedEdgeInset)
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
        return (gateAnchorFrame, placementAnchor, frame, layout, container, containerRect.size, resolvedEdgeInset)
    }
}
