import CueSeekerCore
import Foundation

enum SubtitleTableRowAction: Hashable, Sendable {
    case play
    case openSubtitleFolder
    case saveToExcerpt
    case copyCueText
    case copyCueGroupText
    case copyDeepLink
    case copyCueGroupDeepLink
    case moveToList
    case duplicateToList
    case removeExcerpt

    var title: String {
        switch self {
        case .play:
            return L("row_menu.play")
        case .openSubtitleFolder:
            return L("library.open_folder")
        case .saveToExcerpt:
            return L("row_menu.save_to_excerpt")
        case .copyCueText:
            return L("row_menu.copy_cue_text")
        case .copyCueGroupText:
            return L("row_menu.copy_cue_group_text")
        case .copyDeepLink:
            return L("row_menu.copy_deep_link")
        case .copyCueGroupDeepLink:
            return L("row_menu.copy_cue_group_deep_link")
        case .moveToList:
            return L("row_menu.move_to")
        case .duplicateToList:
            return L("row_menu.duplicate_to")
        case .removeExcerpt:
            return L("row_menu.remove_excerpt")
        }
    }

    var icon: AppIcon {
        switch self {
        case .play:
            return .play
        case .openSubtitleFolder:
            return .finder
        case .saveToExcerpt:
            return .arrowRight
        case .copyCueText, .copyCueGroupText:
            return .copy
        case .copyDeepLink, .copyCueGroupDeepLink:
            return .linkSimple
        case .moveToList:
            return .arrowRight
        case .duplicateToList:
            return .arrowRight
        case .removeExcerpt:
            return .bookmarkSimpleSlash
        }
    }

    /// Play is the one row action whose glyph reads as a solid mark.
    var iconWeight: AppIconWeight? {
        self == .play ? .fill : nil
    }

    var opensDestinationSubmenu: Bool {
        self == .saveToExcerpt || self == .moveToList || self == .duplicateToList
    }

    var isDestructive: Bool {
        self == .removeExcerpt
    }
}

struct SubtitleTableRowActionDestination: Equatable, Sendable, Identifiable {
    let id: Int64
    let title: String
}

enum SubtitleTableRowActionMenuElement: Equatable, Sendable {
    case action(SubtitleTableRowAction)
    case divider
}

struct SubtitleTableRowActionMenuModel: Equatable, Sendable {
    let elements: [SubtitleTableRowActionMenuElement]

    static func includesOpenFolder(forSubtitlePath subtitlePath: String) -> Bool {
        let trimmed = subtitlePath.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && !trimmed.isRemoteMediaPath
    }

    init(
        style: SubtitleTableRowActionMenuStyle,
        includesCueGroupActions: Bool,
        includesOpenFolder: Bool = true
    ) {
        var elements: [SubtitleTableRowActionMenuElement] = [
            .action(.play),
        ]
        if includesOpenFolder {
            elements.append(.action(.openSubtitleFolder))
        }
        if style == .search {
            elements.append(.action(.saveToExcerpt))
        }
        elements += [
            .divider,
            .action(.copyCueText),
        ]
        if includesCueGroupActions {
            elements.append(.action(.copyCueGroupText))
        }
        elements.append(.action(.copyDeepLink))
        if includesCueGroupActions {
            elements.append(.action(.copyCueGroupDeepLink))
        }
        if style == .excerpt {
            elements.append(.divider)
            elements.append(.action(.moveToList))
            elements.append(.action(.duplicateToList))
            elements.append(.divider)
            elements.append(.action(.removeExcerpt))
        }
        self.elements = elements
    }

    var actions: [SubtitleTableRowAction] {
        elements.compactMap { element in
            guard case .action(let action) = element else { return nil }
            return action
        }
    }

    func action(at position: Int) -> SubtitleTableRowAction? {
        guard elements.indices.contains(position),
              case .action(let action) = elements[position]
        else {
            return nil
        }
        return action
    }

    /// The destination submenu always offers New List, so a Excerpt with no
    /// other list to move to still opens it.
    func isEnabled(
        _ action: SubtitleTableRowAction,
        disabledActions: Set<SubtitleTableRowAction>
    ) -> Bool {
        !disabledActions.contains(action)
    }

    /// Element positions the highlight may land on. Dividers and disabled
    /// actions are absent, so keyboard navigation skips them.
    func selectablePositions(
        disabledActions: Set<SubtitleTableRowAction>
    ) -> [Int] {
        elements.indices.filter { position in
            guard let action = action(at: position) else {
                return false
            }
            return isEnabled(action, disabledActions: disabledActions)
        }
    }
}
