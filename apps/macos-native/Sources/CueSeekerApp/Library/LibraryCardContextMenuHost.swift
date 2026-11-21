import AppKit
import CoreGraphics
import SwiftUI

/// Which card the open menu belongs to, or nil when no menu is open.
private struct LibraryCardContextMenuOwnerKey: EnvironmentKey {
    static let defaultValue: String? = nil
}

/// Which card or control owns an open button-anchored (`...`) menu, or nil when
/// the menu was opened via right-click or no menu is open.
private struct LibraryCardContextMenuAnchorOwnerKey: EnvironmentKey {
    static let defaultValue: String? = nil
}

/// The nearest enclosing host's opener. A page that hosts the menu at its own
/// root publishes it here, so a grid inside that page hands its cards the page's
/// host instead of standing up one of its own.
private struct LibraryCardContextMenuOpenKey: EnvironmentKey {
    nonisolated(unsafe) static let defaultValue: (([LibraryCardContextMenuItem], CGPoint, String) -> Void)? = nil
}

private struct LibraryCardContextMenuToggleAnchorKey: EnvironmentKey {
    nonisolated(unsafe) static let defaultValue: (([LibraryCardContextMenuItem], MenuAnchorHandle, String) -> Void)? = nil
}

extension EnvironmentValues {
    var libraryCardContextMenuOpen: (([LibraryCardContextMenuItem], CGPoint, String) -> Void)? {
        get { self[LibraryCardContextMenuOpenKey.self] }
        set { self[LibraryCardContextMenuOpenKey.self] = newValue }
    }

    var libraryCardContextMenuToggleAnchor: (([LibraryCardContextMenuItem], MenuAnchorHandle, String) -> Void)? {
        get { self[LibraryCardContextMenuToggleAnchorKey.self] }
        set { self[LibraryCardContextMenuToggleAnchorKey.self] = newValue }
    }

    /// The card the open menu hangs off. A card that matches keeps its
    /// highlight while every other card is frozen.
    var libraryCardContextMenuOwner: String? {
        get { self[LibraryCardContextMenuOwnerKey.self] }
        set { self[LibraryCardContextMenuOwnerKey.self] = newValue }
    }

    /// The owner ID of a menu opened from a `...` button anchor (`anchorFrame != nil`).
    /// Right-click context menus leave this nil so the `...` button does not enter `Open` state.
    var libraryCardContextMenuAnchorOwner: String? {
        get { self[LibraryCardContextMenuAnchorOwnerKey.self] }
        set { self[LibraryCardContextMenuAnchorOwnerKey.self] = newValue }
    }
}

struct LibraryCardContextMenuItem: Identifiable {
    let title: String
    let icon: AppIcon
    var isEnabled = true
    let action: () -> Void

    var id: String {
        title
    }
}

enum LibraryCoverContextMenuItem {
    static var title: String { L("library.edit_cover") }
    static let icon = AppIcon.pencilSimple
}

private struct LibraryCardContextMenuState: Identifiable, Equatable {
    let id = UUID()
    /// Which card or control the menu hangs off. The card compares it with its
    /// own id to decide whether it is the one that stays lit.
    let ownerID: String
    let anchor: WorkbenchPopoverAnchor
    let items: [LibraryCardContextMenuItem]
    let isButtonAnchored: Bool

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id
    }
}

struct LibraryCardContextMenuHost<Content: View>: View {
    @Environment(\.interfaceLayers) private var interfaceLayers
    /// The menu belongs to the layer its cards are on. Registering it against
    /// the workbench page from inside the Command Panel hands the gate a menu
    /// it considers covered, so the menu takes no keys, no outside press and
    /// no scroll ban, and the panel's own cards keep following the pointer.
    @Environment(\.interfaceLayerContext) private var layerContext
    /// Names the interface whose cards this host is showing. A host that spans
    /// several interfaces — the Recent page hosts one menu for its overview and
    /// both of its sections — closes the menu when the interface changes under
    /// it, because the card it hangs off is no longer on screen.
    var interfaceID: String = ""
    @State private var activeMenu: LibraryCardContextMenuState?
    private let buildContent: (
        _ openContextMenu: @escaping ([LibraryCardContextMenuItem], CGPoint, String) -> Void,
        _ toggleAnchorMenu: @escaping ([LibraryCardContextMenuItem], MenuAnchorHandle, String) -> Void,
        _ activeOwnerID: String?
    ) -> Content

    init(
        interfaceID: String = "",
        @ViewBuilder content: @escaping (_ openContextMenu: @escaping ([LibraryCardContextMenuItem], CGPoint, String) -> Void) -> Content
    ) {
        self.interfaceID = interfaceID
        self.buildContent = { openContextMenu, _, _ in
            content(openContextMenu)
        }
    }

    init(
        interfaceID: String = "",
        @ViewBuilder content: @escaping (
            _ openContextMenu: @escaping ([LibraryCardContextMenuItem], CGPoint, String) -> Void,
            _ toggleAnchorMenu: @escaping ([LibraryCardContextMenuItem], MenuAnchorHandle, String) -> Void,
            _ activeOwnerID: String?
        ) -> Content
    ) {
        self.interfaceID = interfaceID
        self.buildContent = content
    }

    var body: some View {
        buildContent(openContextMenu, toggleAnchorMenu, activeMenu?.ownerID)
            .onChange(of: interfaceID) { _ in
                activeMenu = nil
            }
            .environment(\.libraryCardContextMenuOpen, openContextMenu)
            .environment(\.libraryCardContextMenuToggleAnchor, toggleAnchorMenu)
            .environment(\.libraryCardContextMenuOwner, activeMenu?.ownerID)
            .environment(
                \.libraryCardContextMenuAnchorOwner,
                activeMenu?.isButtonAnchored == true ? activeMenu?.ownerID : nil
            )
            .workbenchPopover(
                item: $activeMenu,
                owner: layerContext.layer,
                menuGate: interfaceLayers?.menuGate,
                configuration: { menu in
                    WorkbenchPopoverConfiguration(
                        anchor: menu.anchor,
                        kind: .cardMenu,
                        gap: WorkbenchControlMetrics.redesignSpacing1,
                        edgeInset: WorkbenchControlMetrics.redesignSpacing2,
                        boundary: .viewport,
                        selectablePositions: menu.items.indices.filter { menu.items[$0].isEnabled },
                        allPositions: Array(menu.items.indices),
                        telemetry: (
                            menuID: menu.isButtonAnchored ? "card_button_menu" : "card_context_menu",
                            trigger: menu.isButtonAnchored ? "button_anchor" : "right_click"
                        ),
                        onActivate: { position in
                            guard menu.items.indices.contains(position), menu.items[position].isEnabled else {
                                return
                            }
                            menu.items[position].action()
                        }
                    )
                },
                content: { menu, layout, highlight, dismiss in
                    LibraryCardContextMenu(
                        items: menu.items,
                        highlight: highlight,
                        maximumHeight: layout.maximumHeight,
                        onDismiss: dismiss
                    )
                }
            )
    }

    private func openContextMenu(
        items: [LibraryCardContextMenuItem],
        anchorPoint windowPoint: CGPoint,
        ownerID: String
    ) {
        PointerHoverSession.resyncHoverForMenuRelay(
            on: layerContext.layer,
            in: interfaceLayers
        )
        activeMenu = LibraryCardContextMenuState(
            ownerID: ownerID,
            anchor: .windowPoint(windowPoint),
            items: items,
            isButtonAnchored: false
        )
    }

    private func toggleAnchorMenu(
        items: [LibraryCardContextMenuItem],
        anchor: MenuAnchorHandle,
        ownerID: String
    ) {
        if activeMenu?.ownerID == ownerID, activeMenu?.isButtonAnchored == true {
            activeMenu = nil
            return
        }
        PointerHoverSession.resyncHoverForMenuRelay(
            on: layerContext.layer,
            in: interfaceLayers
        )
        activeMenu = LibraryCardContextMenuState(
            ownerID: ownerID,
            anchor: .handle(anchor),
            items: items,
            isButtonAnchored: true
        )
    }
}

private struct LibraryCardContextMenu: View {
    let items: [LibraryCardContextMenuItem]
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
            .frame(minWidth: 220, alignment: .leading)
        }
        .fixedSize(horizontal: true, vertical: false)
    }
}

private struct LibraryCardContextMenuTriggerModifier: ViewModifier {
    let isEnabled: Bool
    let ownerID: String
    let items: () -> [LibraryCardContextMenuItem]
    let openContextMenu: ([LibraryCardContextMenuItem], CGPoint, String) -> Void
    @Environment(\.interfaceLayers) private var interfaceLayers
    @Environment(\.interfaceLayerContext) private var layerContext

    func body(content: Content) -> some View {
        content
            .background(
                // An open menu is not a reason to refuse: the press that
                // closed it is the same press that opens this card's menu.
                WorkbenchCardRightClickMonitor(
                    isEnabled: isEnabled && !layerContext.isCovered,
                    interfaceLayers: interfaceLayers,
                    layer: layerContext.layer,
                    sublayer: layerContext.sublayer
                ) { windowPoint in
                    openContextMenu(
                        items(),
                        windowPoint,
                        ownerID
                    )
                }
            )
    }
}

extension View {
    func libraryCardContextMenuTrigger(
        isEnabled: Bool,
        ownerID: String,
        items: @escaping () -> [LibraryCardContextMenuItem],
        openContextMenu: @escaping ([LibraryCardContextMenuItem], CGPoint, String) -> Void
    ) -> some View {
        modifier(
            LibraryCardContextMenuTriggerModifier(
                isEnabled: isEnabled,
                ownerID: ownerID,
                items: items,
                openContextMenu: openContextMenu
            )
        )
    }
}
