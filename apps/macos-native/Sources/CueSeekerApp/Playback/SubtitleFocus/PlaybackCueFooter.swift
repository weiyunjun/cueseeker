import AppKit
import Carbon.HIToolbox
import CueSeekerCore
import SwiftUI

enum PlaybackCueFooterMetrics {
    /// Provisional --height-playback-cue-footer, a floor rather than a fixed
    /// height: the actions wrap and the footer grows rather than truncating.
    static let minimumHeight: CGFloat = 48
}

/// Which surface the footer is drawn on. The two surfaces have different
/// backgrounds, so each carries its own keycap and button colours; it also
/// says which interface layer the buttons answer the pointer for.
enum PlaybackCueFooterSurface: Hashable {
    case playbackOverlay
    case commandPanel

    var interfaceLayer: InterfaceLayer {
        switch self {
        case .playbackOverlay:
            .playbackOverlay
        case .commandPanel:
            .commandPanel
        }
    }

    var buttonHoverBackground: Color {
        switch self {
        case .playbackOverlay:
            WorkbenchRedesignColors.overlaySurfaceShortcutButtonHoverBg
        case .commandPanel:
            WorkbenchRedesignColors.popoverSurfaceShortcutButtonHoverBg
        }
    }

    var buttonPressedBackground: Color {
        switch self {
        case .playbackOverlay:
            WorkbenchRedesignColors.overlaySurfaceShortcutButtonPressedBg
        case .commandPanel:
            WorkbenchRedesignColors.popoverSurfaceShortcutButtonPressedBg
        }
    }

    var keycapBackground: Color {
        switch self {
        case .playbackOverlay:
            WorkbenchRedesignColors.overlaySurfaceKeycapBg
        case .commandPanel:
            WorkbenchRedesignColors.popoverSurfaceKeycapBg
        }
    }

    var keycapHoverBackground: Color {
        switch self {
        case .playbackOverlay:
            WorkbenchRedesignColors.overlaySurfaceKeycapHoverBg
        case .commandPanel:
            WorkbenchRedesignColors.popoverSurfaceKeycapHoverBg
        }
    }

    var keycapPressedBackground: Color {
        switch self {
        case .playbackOverlay:
            WorkbenchRedesignColors.overlaySurfaceKeycapPressedBg
        case .commandPanel:
            WorkbenchRedesignColors.popoverSurfaceKeycapPressedBg
        }
    }
}

enum PlaybackCueFooterKeycap: Equatable {
    case text(String)
    case icon(AppIcon)

    static let returnKey = Self.icon(.arrowElbowDownLeft)
    static let escapeKey = Self.text("Esc")
}

/// The key a footer action shows: Esc or Return, which are fixed, or a shortcut
/// the user can rebind, drawn with whatever key it has now.
enum PlaybackCueFooterKeys: Equatable {
    case escapeKey
    case returnKey
    case shortcut(PlaybackShortcutAction)
}

enum PlaybackCueFooterActionID: String, Hashable, CaseIterable {
    case play
    case excerpt
    case more
    case copyCollage = "copy-collage"
    case exportCollage = "export-collage"
    case select
    case close
    case open

    var subtitleFocusAction: PlaybackSubtitleFocusAction? {
        switch self {
        case .play:
            return .playFromThisCue
        case .excerpt:
            return .excerpt
        case .more:
            return .openMoreMenu
        case .copyCollage, .exportCollage, .select, .close, .open:
            return nil
        }
    }
}

enum PlaybackCueFooterMenuKind: Equatable {
    case excerptDestination
    case more
}

/// One footer action: what it says, which key does the same thing, and the
/// work itself. Clicking runs exactly what the shortcut runs.
struct PlaybackCueFooterAction: Identifiable {
    let id: PlaybackCueFooterActionID
    let title: String
    let keys: PlaybackCueFooterKeys
    /// Which footer dropdown menu hangs off this button, if any. While that
    /// menu is up, the button wears its Open appearance and provides the
    /// placement anchor.
    var menuKind: PlaybackCueFooterMenuKind? = nil
    let perform: () -> Void

    static let cueActionIDs: [PlaybackCueFooterActionID] = [
        .play,
        .excerpt,
        .more,
    ]

    /// The three cue actions shared by Current, the subtitle Playlist and the
    /// Command Panel's search results.
    static func cueActions(
        playTitle: String,
        request: @escaping (PlaybackSubtitleFocusAction) -> Void
    ) -> [Self] {
        cueActionIDs.compactMap { actionID in
            guard let subtitleAction = actionID.subtitleFocusAction else {
                return nil
            }
            let title: String
            let keys: PlaybackCueFooterKeys
            let menuKind: PlaybackCueFooterMenuKind?
            switch actionID {
            case .play:
                title = playTitle
                keys = .returnKey
                menuKind = nil
            case .excerpt:
                title = L("playback.save_to_excerpt")
                keys = .shortcut(.saveToExcerpt)
                menuKind = .excerptDestination
            case .more:
                title = L("playback.more")
                keys = .shortcut(.openMoreMenu)
                menuKind = .more
            case .copyCollage, .exportCollage, .select, .close, .open:
                return nil
            }
            return Self(
                id: actionID,
                title: title,
                keys: keys,
                menuKind: menuKind,
                perform: { request(subtitleAction) }
            )
        }
    }

    /// The two media-card actions shared by the video Playlist and the
    /// Command Panel's Recent Videos / Recent Excerpt Lists pages.
    static func mediaActions(
        playTitle: String,
        onPlay: @escaping () -> Void,
        onMore: @escaping () -> Void
    ) -> [Self] {
        [
            .primary(id: .play, title: playTitle, perform: onPlay),
            Self(
                id: .more,
                title: L("playback.more"),
                keys: .shortcut(.openMoreMenu),
                menuKind: .more,
                perform: onMore
            ),
        ]
    }

    /// The single action of a footer whose only key is Return.
    static func primary(
        id: PlaybackCueFooterActionID,
        title: String,
        perform: @escaping () -> Void
    ) -> Self {
        Self(
            id: id,
            title: title,
            keys: .returnKey,
            perform: perform
        )
    }

    /// Dismisses the Command Panel root, paired with the fixed Esc keycap.
    static func close(perform: @escaping () -> Void) -> Self {
        Self(
            id: .close,
            title: L("common.close"),
            keys: .escapeKey,
            perform: perform
        )
    }

    /// The three footer actions shown while editing a Collage.
    static func collageActions(
        onCopy: @escaping () -> Void,
        onExport: @escaping () -> Void,
        onSelect: @escaping () -> Void
    ) -> [Self] {
        [
            Self(
                id: .select,
                title: L("playback.select"),
                keys: .returnKey,
                perform: onSelect
            ),
            Self(
                id: .copyCollage,
                title: L("playback.collage.copy"),
                keys: .shortcut(.copyCollage),
                perform: onCopy
            ),
            Self(
                id: .exportCollage,
                title: L("playback.collage.export"),
                keys: .shortcut(.exportCollage),
                perform: onExport
            ),
        ]
    }
}

enum PlaybackCueFooterStatus {
    static func cues(totalCount: Int) -> String {
        count(max(0, totalCount), key: "playback.cue_count")
    }

    static func collageCues(selectedCount: Int) -> String {
        L(
            "playback.collage.selected_cue_count",
            max(0, selectedCount),
            SubtitleCollageSelectionPlan.maximumSelectedCueCount
        )
    }

    static func videos(totalCount: Int) -> String {
        count(max(0, totalCount), key: "playback.video_count")
    }

    static func excerptLists(totalCount: Int) -> String {
        count(max(0, totalCount), key: "playback.excerpt_list_count")
    }

    static func searchResults(totalCount: Int) -> String {
        count(max(0, totalCount), key: "playback.result_count")
    }

    /// English takes the singular only for exactly one; zero is plural.
    private static func count(_ count: Int, key: String) -> String {
        count == 1 ? L("\(key).one") : L("\(key).other", count)
    }
}

/// The open `Save to Excerpt` menu: the footer it hangs off, the cue it saves,
/// and the lists it offers. The lists are read once, when the menu opens;
/// creating one closes the menu, so the snapshot cannot go stale while it is up.
struct PlaybackExcerptDestinationMenu: Identifiable, Equatable {
    let surface: PlaybackCueFooterSurface
    let cueID: Int64
    let destinations: [SubtitleTableRowActionDestination]
    var highlightsFirstItem: Bool = false

    var id: PlaybackCueFooterSurface {
        surface
    }
}

struct PlaybackFooterMoreMenu: Identifiable, Equatable {
    let openID = UUID()
    let surface: PlaybackCueFooterSurface
    let shortcutSurface: PlaybackShortcutSurface
    var highlightsFirstItem: Bool = false
    let buildItems: @MainActor () -> [WorkbenchCardMenuItem]

    @MainActor var items: [WorkbenchCardMenuItem] { buildItems() }
    var id: PlaybackCueFooterSurface { surface }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.openID == rhs.openID
            && lhs.surface == rhs.surface
            && lhs.shortcutSurface == rhs.shortcutSurface
            && lhs.highlightsFirstItem == rhs.highlightsFirstItem
    }
}

struct PlaybackFooterLayoutPlan: Equatable {
    let size: CGSize
    let statusFrame: CGRect?
    let actionFrames: [CGRect]
}

struct PlaybackFooterLayout: Layout {
    let hasStatus: Bool

    static func plan(
        in maxWidth: CGFloat,
        statusSize: CGSize?,
        actionSizes: [CGSize],
        minimumStatusActionGap: CGFloat = WorkbenchControlMetrics.redesignSpacing3,
        horizontalSpacing: CGFloat = WorkbenchControlMetrics.redesignSpacing2,
        verticalSpacing: CGFloat = WorkbenchControlMetrics.redesignSpacing1
    ) -> PlaybackFooterLayoutPlan {
        var rows: [(indices: [Int], actionsWidth: CGFloat, height: CGFloat, hasStatus: Bool)] = []
        var next = 0
        func appendRow(budget: CGFloat, allowOverflow: Bool, statusHeight: CGFloat, hasStatus: Bool) {
            var indices: [Int] = [], width: CGFloat = 0, height = statusHeight
            while next < actionSizes.count {
                let size = actionSizes[next]
                let advance = indices.isEmpty ? size.width : horizontalSpacing + size.width
                if (!allowOverflow || !indices.isEmpty), width + advance > budget { break }
                indices.append(next); width += advance; height = max(height, size.height); next += 1
            }
            rows.append((indices, width, height, hasStatus))
        }
        if let statusSize {
            let budget = maxWidth.isFinite ? (maxWidth - statusSize.width - minimumStatusActionGap) : .infinity
            appendRow(budget: budget, allowOverflow: false, statusHeight: statusSize.height, hasStatus: true)
        }
        while next < actionSizes.count {
            appendRow(budget: maxWidth, allowOverflow: true, statusHeight: 0, hasStatus: false)
        }
        let naturalWidth = rows.map { row -> CGFloat in
            guard row.hasStatus, let statusSize else { return row.actionsWidth }
            return row.indices.isEmpty ? statusSize.width : statusSize.width + minimumStatusActionGap + row.actionsWidth
        }.max() ?? 0
        let resolvedWidth = maxWidth.isFinite ? max(0, maxWidth) : naturalWidth
        let totalHeight = rows.reduce(0) { $0 + $1.height } + verticalSpacing * CGFloat(max(0, rows.count - 1))
        var statusFrame: CGRect?
        var actionFrames = Array(repeating: CGRect.zero, count: actionSizes.count)
        var y: CGFloat = 0
        for row in rows {
            if row.hasStatus, let statusSize {
                statusFrame = CGRect(x: 0, y: y + (row.height - statusSize.height) / 2, width: statusSize.width, height: statusSize.height)
            }
            var x = resolvedWidth - row.actionsWidth
            for index in row.indices {
                let size = actionSizes[index]
                actionFrames[index] = CGRect(x: x, y: y + (row.height - size.height) / 2, width: size.width, height: size.height)
                x += size.width + horizontalSpacing
            }
            y += row.height + verticalSpacing
        }
        return PlaybackFooterLayoutPlan(size: CGSize(width: resolvedWidth, height: totalHeight), statusFrame: statusFrame, actionFrames: actionFrames)
    }

    private func resolve(in maxWidth: CGFloat, subviews: Subviews) -> (showsStatus: Bool, plan: PlaybackFooterLayoutPlan) {
        let showsStatus = hasStatus && !subviews.isEmpty
        return (
            showsStatus,
            Self.plan(
                in: maxWidth,
                statusSize: showsStatus ? subviews[0].sizeThatFits(.unspecified) : nil,
                actionSizes: subviews.dropFirst(showsStatus ? 1 : 0).map { $0.sizeThatFits(.unspecified) }
            )
        )
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        resolve(in: proposal.width ?? .infinity, subviews: subviews).plan.size
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        let (showsStatus, resolved) = resolve(in: bounds.width, subviews: subviews)
        if let frame = resolved.statusFrame {
            subviews[0].place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading, proposal: ProposedViewSize(frame.size))
        }
        for (offset, frame) in resolved.actionFrames.enumerated() {
            subviews[(showsStatus ? 1 : 0) + offset].place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading, proposal: ProposedViewSize(frame.size))
        }
    }
}

struct PlaybackCueFooter: View {
    // Observed so the copy below is re-read when the language changes.
    @EnvironmentObject private var localization: AppLocalizationStore
    @EnvironmentObject private var appState: AppCoordinator
    @EnvironmentObject private var playback: PlaybackStore
    @EnvironmentObject private var playbackShortcuts: PlaybackShortcutStore
    let surface: PlaybackCueFooterSurface
    let status: String?
    let actions: [PlaybackCueFooterAction]
    var leadingInset: CGFloat = PlaybackSubtitleFocusMetrics.contentInset
    var trailingInset: CGFloat = PlaybackSubtitleFocusMetrics.contentInset
    var contentMaxWidth: CGFloat? = nil

    var body: some View {
        PlaybackFooterLayout(hasStatus: status?.isEmpty == false) {
            if let status, !status.isEmpty {
                WorkbenchSelectableText(
                    status,
                    fontSize: WorkbenchControlMetrics.redesignFontSizeBody,
                    weight: .regular,
                    color: WorkbenchRedesignColors.textMuted,
                    lineLimit: 1
                )
                .fixedSize()
                .accessibilityIdentifier("playback-cue-footer-status")
            }

            ForEach(actions) { action in
                PlaybackCueFooterActionButton(
                    surface: surface,
                    action: action,
                    shortcuts: playbackShortcuts,
                    accessibilityNodeID: AccessibilityNodeID.playbackFooterAction(
                        surface: surface,
                        actionID: action.id
                    ),
                    isOpen: isMenuOpen(for: action),
                    anchorHandle: menuAnchorHandle(for: action)
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(WorkbenchRedesignColors.textMuted)
        .padding(.vertical, WorkbenchControlMetrics.redesignSpacing2)
        .frame(minHeight: PlaybackCueFooterMetrics.minimumHeight)
        .frame(maxWidth: contentMaxWidth ?? .infinity)
        .padding(.leading, leadingInset)
        .padding(.trailing, trailingInset)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(WorkbenchRedesignColors.borderDivider)
                .frame(height: WorkbenchControlMetrics.redesignControlBorderWidth)
                .allowsHitTesting(false)
        }
        .environment(\.workbenchAccessibilitySection, 2)
        .background {
            if surface == .playbackOverlay {
                GeometryReader { geometry in
                    Color.clear
                        .onAppear { appState.toast.setPlaybackOverlayFooterHeight(geometry.size.height) }
                        .onChange(of: geometry.size.height) { appState.toast.setPlaybackOverlayFooterHeight($0) }
                }
            }
        }
        .onDisappear {
            // A menu belongs to the surface that opened it: switching modules
            // or closing the surface takes the footer away, and its menus with
            // it.
            playback.closeFooterMenus(on: surface)
        }
        .interfaceLayer(surface.interfaceLayer)
        .accessibilityIdentifier("playback-cue-footer")
    }

    private func isMenuOpen(for action: PlaybackCueFooterAction) -> Bool {
        switch action.menuKind {
        case .excerptDestination:
            playback.excerptDestinationMenu?.surface == surface
        case .more:
            playback.footerMoreMenu?.surface == surface
        case nil:
            false
        }
    }

    private func menuAnchorHandle(for action: PlaybackCueFooterAction) -> MenuAnchorHandle? {
        switch action.menuKind {
        case .excerptDestination:
            playback.excerptDestinationAnchor(for: surface)
        case .more:
            playback.footerMoreMenuAnchor(for: surface)
        case nil:
            nil
        }
    }
}

extension View {
    /// Hosts `PlaybackCueFooter`'s `Save to Excerpt List` and `More` menus on
    /// the outer layer container (`PlaybackOverlay` or `PlaybackCommandPanel`).
    func playbackFooterPopovers(
        surface: PlaybackCueFooterSurface
    ) -> some View {
        modifier(PlaybackFooterPopoversModifier(surface: surface))
    }
}

private struct PlaybackFooterPresentedMenu: Identifiable, Equatable {
    enum Content: Equatable {
        case excerptDestination(PlaybackExcerptDestinationMenu)
        case more(PlaybackFooterMoreMenu)
    }

    let content: Content
    let keymap: PlaybackShortcutKeymap
    let language: AppLanguage
    let showsCueGroup: Bool

    var id: String {
        switch content {
        case .excerptDestination(let menu):
            "excerpt:\(menu.surface)"
        case .more(let menu):
            "more:\(menu.openID.uuidString)"
        }
    }
}

private struct PlaybackFooterPopoversModifier: ViewModifier {
    let surface: PlaybackCueFooterSurface
    @EnvironmentObject private var appState: AppCoordinator
    @EnvironmentObject private var playback: PlaybackStore
    @EnvironmentObject private var playbackShortcuts: PlaybackShortcutStore
    @EnvironmentObject private var localization: AppLocalizationStore
    @EnvironmentObject private var cueGroupPresentation: CueGroupPresentationStore

    func body(content: Content) -> some View {
        let menuBinding = Binding<PlaybackFooterPresentedMenu?>(
            get: {
                let activeContent: PlaybackFooterPresentedMenu.Content? =
                    if let menu = playback.footerMoreMenu, menu.surface == surface { .more(menu) }
                    else if let menu = playback.excerptDestinationMenu, menu.surface == surface { .excerptDestination(menu) }
                    else { nil }
                return activeContent.map {
                    PlaybackFooterPresentedMenu(
                        content: $0,
                        keymap: playbackShortcuts.keymap,
                        language: localization.language,
                        showsCueGroup: cueGroupPresentation.isEnabled
                    )
                }
            },
            set: { next in
                if next == nil {
                    playback.closeFooterMenus(on: surface)
                }
            }
        )
        content.workbenchPopover(
            item: menuBinding,
            owner: surface.interfaceLayer,
            menuGate: playback.interfaceLayers.menuGate,
            configuration: { presented in
                popoverConfiguration(for: presented)
            },
            content: { presented, layout, highlight, dismiss in
                switch presented.content {
                case .excerptDestination(let menu):
                    ExcerptDestinationMenu(
                        destinations: menu.destinations,
                        highlight: highlight,
                        maximumHeight: layout.maximumHeight,
                        onSelect: { destination in
                            dismiss()
                            saveToDestination(destination, menu: menu)
                        },
                        onCreateList: {
                            dismiss()
                            createDestinationList(menu: menu)
                        }
                    )
                case .more(let menu):
                    WorkbenchCardMenuPopover(
                        items: menu.items,
                        highlight: highlight,
                        maximumHeight: layout.maximumHeight,
                        shortcuts: presented.keymap,
                        onDismiss: dismiss
                    )
                }
            }
        )
    }

    private func popoverConfiguration(
        for presented: PlaybackFooterPresentedMenu
    ) -> WorkbenchPopoverConfiguration {
        switch presented.content {
        case .excerptDestination(let menu):
            return WorkbenchPopoverConfiguration(
                anchor: .handle(playback.excerptDestinationAnchor(for: surface)),
                kind: .excerptDestinationMenu,
                gap: WorkbenchControlMetrics.redesignSpacing1,
                boundary: .dropdown(),
                selectablePositions: ExcerptDestinationMenu.selectablePositions(
                    destinationCount: menu.destinations.count
                ),
                initiallySuppressed: true,
                highlightsFirstItem: menu.highlightsFirstItem,
                telemetry: ("footer_excerpt_destination_menu", "footer_save_to_excerpt"),
                handleKey: { keyCode, modifierFlags, isRepeat, highlight, dismiss in
                    handleKey(
                        keyCode,
                        modifierFlags: modifierFlags,
                        isRepeat: isRepeat,
                        highlight: highlight,
                        dismiss: dismiss
                    ) { position in
                        if menu.destinations.indices.contains(position) {
                            let destination = menu.destinations[position]
                            dismiss()
                            saveToDestination(destination, menu: menu)
                        } else if position == menu.destinations.count {
                            dismiss()
                            createDestinationList(menu: menu)
                        }
                    }
                },
                handleControllerButton: { button, isRepeat, dismiss in
                    handleControllerButton(button, isRepeat: isRepeat, dismiss: dismiss)
                },
                onDismiss: {
                    if playback.excerptDestinationMenu?.surface == surface {
                        playback.closeExcerptDestinationMenu()
                    }
                }
            )
        case .more(let menu):
            let items = menu.items
            let isCueSurface = !menu.shortcutSurface.isDisjoint(with: .allCueSurfaces)
            return WorkbenchPopoverConfiguration(
                anchor: .handle(playback.footerMoreMenuAnchor(for: surface)),
                kind: .playbackFooterMoreMenu,
                gap: WorkbenchControlMetrics.redesignSpacing1,
                boundary: .dropdown(),
                selectablePositions: WorkbenchCardMenuItem.selectablePositions(in: items),
                selectableItemIDs: WorkbenchCardMenuItem.selectableItemIDs(in: items),
                initiallySuppressed: true,
                highlightsFirstItem: menu.highlightsFirstItem,
                telemetry: ("footer_more_menu", "footer_more"),
                measureSize: { maximumHeight, _ in
                    WorkbenchCardMenuPopover.panelSize(
                        for: items,
                        shortcuts: presented.keymap,
                        maximumHeight: maximumHeight
                    )
                },
                handleKey: { keyCode, modifierFlags, isRepeat, highlight, dismiss in
                    handleKey(
                        keyCode,
                        modifierFlags: modifierFlags,
                        isRepeat: isRepeat,
                        highlight: highlight,
                        dismiss: dismiss
                    ) { position in
                        guard items.indices.contains(position) else {
                            return
                        }
                        let item = items[position]
                        guard !item.isDivider, item.isEnabled else {
                            return
                        }
                        dismiss()
                        item.action()
                    }
                },
                handleControllerButton: isCueSurface ? { button, isRepeat, dismiss in
                    handleControllerButton(button, isRepeat: isRepeat, dismiss: dismiss)
                } : nil,
                onDismiss: {
                    if playback.footerMoreMenu?.openID == menu.openID {
                        playback.closeFooterMoreMenu()
                    }
                }
            )
        }
    }

    private func handleControllerButton(
        _ button: ControllerButton,
        isRepeat: Bool,
        dismiss: @escaping () -> Void
    ) -> Bool {
        let keyCode: UInt16
        switch button {
        case .west:
            keyCode = UInt16(kVK_ANSI_C)
        case .north:
            keyCode = UInt16(kVK_ANSI_S)
        default:
            return false
        }
        return playback.handleOpenFooterMenuKey(
            PlaybackShortcutKey(keyCode: keyCode, modifierFlags: []),
            surface: surface,
            isRepeat: isRepeat,
            shortcuts: .defaults,
            dismiss: dismiss
        )
    }

    private func handleKey(
        _ keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags,
        isRepeat: Bool,
        highlight: MenuHighlightModel,
        dismiss: @escaping () -> Void,
        onActivatePosition: @escaping (Int) -> Void
    ) -> Bool {
        let pressedKey = PlaybackShortcutKey(keyCode: keyCode, modifierFlags: modifierFlags)
        if playback.handleOpenFooterMenuKey(
            pressedKey,
            surface: surface,
            isRepeat: isRepeat,
            shortcuts: playbackShortcuts.keymap,
            dismiss: dismiss
        ) {
            return true
        }
        return highlight.handleStandardMenuKey(
            keyCode: keyCode,
            modifierFlags: modifierFlags,
            onActivate: {
                guard !isRepeat,
                      let position = highlight.activeTriggerPosition
                else {
                    return
                }
                onActivatePosition(position)
            },
            onDismiss: {
                if !isRepeat {
                    dismiss()
                }
            }
        )
    }

    private func saveToDestination(
        _ destination: SubtitleTableRowActionDestination,
        menu: PlaybackExcerptDestinationMenu
    ) {
        appState.excerpt.saveExcerpt(
            cueID: menu.cueID,
            toListID: destination.id,
            listName: destination.title,
            report: .toast
        )
    }

    private func createDestinationList(menu: PlaybackExcerptDestinationMenu) {
        appState.excerpt.beginCreatingExcerptList(
            pendingTransfer: ExcerptListEditorPendingTransfer(
                action: .saveToExcerpt,
                target: .cue(menu.cueID),
                report: .toast
            )
        )
    }
}

private struct PlaybackCueFooterActionButton: View {
    let surface: PlaybackCueFooterSurface
    let action: PlaybackCueFooterAction
    /// Observed so the keycaps follow a shortcut rebound in Settings.
    @ObservedObject var shortcuts: PlaybackShortcutStore
    let accessibilityNodeID: String
    /// The menu this button opened is up. It wears the same background it wears
    /// on hover for as long as that menu stays open.
    var isOpen = false
    var anchorHandle: MenuAnchorHandle? = nil

    @State private var isHovered = false
    @State private var isPressed = false

    private var isHighlighted: Bool {
        isHovered || isOpen
    }

    /// A shortcut that is cleared or in conflict shows no keycap: its key does
    /// nothing, so the button shows only its title.
    private var keycaps: [PlaybackCueFooterKeycap] {
        switch action.keys {
        case .escapeKey:
            [.escapeKey]
        case .returnKey:
            [.returnKey]
        case .shortcut(let shortcut):
            shortcuts.keymap.effectiveKey(for: shortcut)?.keycaps ?? []
        }
    }

    var body: some View {
        Button(action: action.perform) {
            HStack(spacing: WorkbenchControlMetrics.redesignSpacing2) {
                Text(action.title)
                    .font(.system(
                        size: WorkbenchControlMetrics.redesignFontSizeBody,
                        weight: WorkbenchControlMetrics.redesignFontWeightControl
                    ))
                    .fixedSize(horizontal: true, vertical: false)

                if !keycaps.isEmpty {
                    HStack(spacing: WorkbenchControlMetrics.redesignSpacing1) {
                        ForEach(keycaps.indices, id: \.self) { index in
                            PlaybackCueFooterKeycapView(
                                keycap: keycaps[index],
                                background: isPressed
                                    ? surface.keycapPressedBackground
                                    : (isHighlighted
                                        ? surface.keycapHoverBackground
                                        : surface.keycapBackground)
                            )
                        }
                    }
                }
            }
            .padding(.horizontal, WorkbenchControlMetrics.redesignSpacing3)
            .padding(.vertical, WorkbenchControlMetrics.redesignSpacing1)
            .background {
                RoundedRectangle(
                    cornerRadius: WorkbenchControlMetrics.redesignChipRadius,
                    style: .continuous
                )
                .fill(
                    isPressed
                        ? surface.buttonPressedBackground
                        : (isHighlighted
                            ? surface.buttonHoverBackground
                            : Color.clear)
                )
            }
            .workbenchControlAccessibility(
                nodeID: accessibilityNodeID,
                cornerRadius: WorkbenchControlMetrics.redesignChipRadius,
                onActivate: {
                    action.perform()
                    return true
                }
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle(isPressed: $isPressed, isHovered: $isHovered))
        .focusable(false)
        .onPointerHover { isHovered = $0 }
        .background {
            if let anchorHandle {
                MenuAnchorProbe(handle: anchorHandle)
            }
        }
        .accessibilityIdentifier("playback-cue-footer-action-\(action.id.rawValue)")
    }
}

/// Keycap: one key drawn as a label or an icon on its surface's keycap colour.
struct PlaybackCueFooterKeycapView: View {
    let keycap: PlaybackCueFooterKeycap
    let background: Color

    var body: some View {
        label
            .font(.system(
                size: WorkbenchControlMetrics.redesignFontSizeCaption,
                weight: WorkbenchControlMetrics.redesignFontWeightControl
            ))
            .padding(
                .horizontal,
                WorkbenchControlMetrics.redesignKeycapHorizontalPadding
            )
            .frame(minWidth: WorkbenchControlMetrics.redesignKeycapHeight)
            .frame(height: WorkbenchControlMetrics.redesignKeycapHeight)
            .background {
                RoundedRectangle(
                    cornerRadius: WorkbenchControlMetrics.redesignKeycapRadius,
                    style: .continuous
                )
                .fill(background)
            }
    }

    @ViewBuilder
    private var label: some View {
        switch keycap {
        case .text(let text):
            Text(text)
        case .icon(let icon):
            AppIconImage(icon, size: WorkbenchControlMetrics.redesignKeycapIconSize)
        }
    }
}
