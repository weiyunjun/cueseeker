import AppKit
import SwiftUI

struct SchemaWorkbenchSelectionDestinationMenu {
    let destinations: [SubtitleTableRowActionDestination]
    let onSelect: (SubtitleTableRowActionDestination) -> Void
    let onCreateList: () -> Void
}

/// One action the Selection Action Overlay offers.
struct SchemaWorkbenchSelectionAction: Identifiable {
    enum Style: Equatable {
        case neutral
        case destructive
    }

    let id: String
    let title: String
    let icon: AppIcon
    let style: Style
    let destinationMenu: SchemaWorkbenchSelectionDestinationMenu?
    let perform: () -> Void

    init(
        id: String,
        title: String,
        icon: AppIcon,
        style: Style = .neutral,
        destinationMenu: SchemaWorkbenchSelectionDestinationMenu? = nil,
        perform: @escaping () -> Void = {}
    ) {
        self.id = id
        self.title = title
        self.icon = icon
        self.style = style
        self.destinationMenu = destinationMenu
        self.perform = perform
    }

    /// The three export actions both workbench tables offer, in overlay order.
    /// Exit is not here: the overlay owns it, the same way it owns the count.
    static func exportActions(
        exportToAnki: @escaping () -> Void,
        copyDeepLinks: @escaping () -> Void,
        copyTable: @escaping () -> Void
    ) -> [Self] {
        [
            Self(
                id: SchemaWorkbenchSelectionActionID.exportToAnki.rawValue,
                title: L("table.toolbar.anki"),
                icon: .export,
                perform: exportToAnki
            ),
            Self(
                id: SchemaWorkbenchSelectionActionID.copyDeepLinks.rawValue,
                title: L("table.toolbar.copy_deep_links"),
                icon: .linkSimple,
                perform: copyDeepLinks
            ),
            Self(
                id: SchemaWorkbenchSelectionActionID.copyTable.rawValue,
                title: L("table.toolbar.copy_table"),
                icon: .copy,
                perform: copyTable
            ),
        ]
    }

    /// Search table batch actions: Export to Anki, Copy Deep Links,
    /// Copy Table, and Save to Excerpt List.
    static func searchActions(
        exportToAnki: @escaping () -> Void,
        copyDeepLinks: @escaping () -> Void,
        copyTable: @escaping () -> Void,
        saveDestinations: [SubtitleTableRowActionDestination],
        saveToExcerptList: @escaping (SubtitleTableRowActionDestination) -> Void,
        createListForSave: @escaping () -> Void
    ) -> [Self] {
        exportActions(
            exportToAnki: exportToAnki,
            copyDeepLinks: copyDeepLinks,
            copyTable: copyTable
        ) + [
            Self(
                id: SchemaWorkbenchSelectionActionID.saveToExcerpt.rawValue,
                title: L("row_menu.save_to_excerpt"),
                icon: .arrowRight,
                destinationMenu: SchemaWorkbenchSelectionDestinationMenu(
                    destinations: saveDestinations,
                    onSelect: saveToExcerptList,
                    onCreateList: createListForSave
                )
            ),
        ]
    }

    /// Excerpt table batch actions: Export to Anki, Copy Deep Links,
    /// Copy Table, Move to, Duplicate to, and Remove Excerpt.
    static func excerptActions(
        exportToAnki: @escaping () -> Void,
        copyDeepLinks: @escaping () -> Void,
        copyTable: @escaping () -> Void,
        destinations: [SubtitleTableRowActionDestination],
        moveToExcerptList: @escaping (SubtitleTableRowActionDestination) -> Void,
        createListForMove: @escaping () -> Void,
        duplicateToExcerptList: @escaping (SubtitleTableRowActionDestination) -> Void,
        createListForDuplicate: @escaping () -> Void,
        removeExcerpts: @escaping () -> Void
    ) -> [Self] {
        exportActions(
            exportToAnki: exportToAnki,
            copyDeepLinks: copyDeepLinks,
            copyTable: copyTable
        ) + [
            Self(
                id: SchemaWorkbenchSelectionActionID.moveTo.rawValue,
                title: L("row_menu.move_to"),
                icon: .arrowRight,
                destinationMenu: SchemaWorkbenchSelectionDestinationMenu(
                    destinations: destinations,
                    onSelect: moveToExcerptList,
                    onCreateList: createListForMove
                )
            ),
            Self(
                id: SchemaWorkbenchSelectionActionID.duplicateTo.rawValue,
                title: L("row_menu.duplicate_to"),
                icon: .arrowRight,
                destinationMenu: SchemaWorkbenchSelectionDestinationMenu(
                    destinations: destinations,
                    onSelect: duplicateToExcerptList,
                    onCreateList: createListForDuplicate
                )
            ),
            Self(
                id: SchemaWorkbenchSelectionActionID.removeExcerpt.rawValue,
                title: L("row_menu.remove_excerpt"),
                icon: .bookmarkSimpleSlash,
                style: .destructive,
                perform: removeExcerpts
            ),
        ]
    }
}

/// Standard Neutral or Destructive button for a batch selection action.
struct SchemaWorkbenchSelectionActionButton: View {
    let action: SchemaWorkbenchSelectionAction
    var isOpen: Bool = false
    var accessibilityNodeID: String? = nil
    var anchor: MenuAnchorHandle? = nil
    var onTrigger: (() -> Void)? = nil

    var body: some View {
        buttonContent
            .background {
                if let anchor {
                    MenuAnchorProbe(handle: anchor)
                }
            }
            .accessibilityIdentifier("workbench-selection-action-\(action.id)")
    }

    @ViewBuilder
    private var buttonContent: some View {
        let trigger = onTrigger ?? action.perform
        switch action.style {
        case .neutral:
            WorkbenchButton(
                title: action.title,
                icon: action.icon,
                isOpen: isOpen,
                accessibilityNodeID: accessibilityNodeID,
                action: trigger
            )
        case .destructive:
            WorkbenchDestructiveButton(
                title: action.title,
                icon: action.icon,
                accessibilityNodeID: accessibilityNodeID,
                action: trigger
            )
        }
    }
}
