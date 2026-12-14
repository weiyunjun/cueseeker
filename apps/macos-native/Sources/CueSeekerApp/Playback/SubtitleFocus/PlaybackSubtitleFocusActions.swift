import CueSeekerCore

enum PlaybackSubtitleFocusAction: CaseIterable, Equatable, Sendable {
    case excerpt
    case openMoreMenu
    case revealInFinder
    case copyCueText
    case copyCueGroupText
    case copyCueMarkdownLink
    case copyCueGroupDeepLink
    case playFromThisCue

    var shortcutAction: PlaybackShortcutAction? {
        switch self {
        case .excerpt: .saveToExcerpt
        case .openMoreMenu: .openMoreMenu
        case .revealInFinder: .revealInFinder
        case .copyCueText: .copyCueText
        case .copyCueGroupText: .copyCueGroupText
        case .copyCueMarkdownLink: .copyDeepLink
        case .copyCueGroupDeepLink: .copyCueGroupDeepLink
        case .playFromThisCue: nil
        }
    }
}

enum PlaybackSubtitleFocusActionTarget: Equatable, Sendable {
    case current(PlaybackSubtitleFocusActionContext)
    case playlist(PlaybackPlaylistItem)

    var primaryCueText: String {
        switch self {
        case .current(let context):
            context.cue.text
        case .playlist(let item):
            item.primaryCueText
        }
    }

    var subtitlePath: String {
        switch self {
        case .current(let context):
            context.source.subtitlePath
        case .playlist(let item):
            item.subtitlePath
        }
    }

    var cueGroupCopyText: String? {
        switch self {
        case .current:
            nil
        case .playlist(let item):
            item.cueGroupCopyText
        }
    }

    var cueGroupDeepLinkInputs: [(cueText: String, cueID: Int64)] {
        switch self {
        case .current:
            []
        case .playlist(let item):
            item.additionalCueDeepLinkInputs
        }
    }

    var actionContext: PlaybackSubtitleFocusActionContext? {
        switch self {
        case .current(let context):
            context
        case .playlist(let item):
            item.actionContext
        }
    }

    var cueID: Int64? {
        actionContext?.cue.id
    }
}

struct PlaybackSubtitleFocusActionContext: Equatable, Sendable {
    let source: SubtitleFocusSourceIdentity
    let cue: SubtitleFocusCue

    var cueTextSelection: SubtitleCueTextSelection {
        SubtitleCueTextSelection(
            cueGroupID: cue.cueGroupID,
            cueLineID: cue.id,
            startMilliseconds: cue.startMilliseconds,
            endMilliseconds: cue.endMilliseconds,
            cueEventIndex: cue.eventIndex,
            cueDisplayOrder: cue.displayOrder,
            content: cue.content
        )
    }
}

struct PlaybackSubtitleFocusActionExecution: Equatable, Sendable {
    let action: PlaybackSubtitleFocusAction
    let target: PlaybackSubtitleFocusActionTarget
    let generation: Int
    let highlightsFirstMenuItem: Bool

    init(
        action: PlaybackSubtitleFocusAction,
        context: PlaybackSubtitleFocusActionContext,
        generation: Int,
        highlightsFirstMenuItem: Bool = false
    ) {
        self.action = action
        target = .current(context)
        self.generation = generation
        self.highlightsFirstMenuItem = highlightsFirstMenuItem
    }

    init(
        action: PlaybackSubtitleFocusAction,
        playlistItem: PlaybackPlaylistItem,
        generation: Int,
        highlightsFirstMenuItem: Bool = false
    ) {
        self.action = action
        target = .playlist(playlistItem)
        self.generation = generation
        self.highlightsFirstMenuItem = highlightsFirstMenuItem
    }

    /// Compatibility accessor for Current-only callers and tests.
    var context: PlaybackSubtitleFocusActionContext {
        guard case .current(let context) = target else {
            preconditionFailure(
                "Cue Result action execution has no required Current context"
            )
        }
        return context
    }
}

enum PlaybackSubtitleFocusKeyboardActionRequestResult: Equatable, Sendable {
    case rejected
    case deferred
    case ready(PlaybackSubtitleFocusActionExecution)
}
