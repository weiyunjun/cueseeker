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
    case excerpt
    case copyCueText = "copy-cue-text"
    case copyDeepLink = "copy-deep-link"
    case play
    case copyCollage = "copy-collage"
    case exportCollage = "export-collage"
    case select
    case close
    case open

    var subtitleFocusAction: PlaybackSubtitleFocusAction? {
        switch self {
        case .excerpt:
            return .excerpt
        case .copyCueText:
            return .copyCueText
        case .copyDeepLink:
            return .copyCueMarkdownLink
        case .play:
            return .playFromThisCue
        case .copyCollage, .exportCollage, .select, .close, .open:
            return nil
        }
    }
}

/// One footer action: what it says, which key does the same thing, and the
/// work itself. Clicking runs exactly what the shortcut runs.
struct PlaybackCueFooterAction: Identifiable {
    let id: PlaybackCueFooterActionID
    let title: String
    let keys: PlaybackCueFooterKeys
    /// Whether the action hangs the Excerpt destination menu off its button
    /// rather than finishing on its own. The button then takes its Open
    /// appearance while the menu is up.
    var opensExcerptDestinationMenu = false
    var preservesEditableFocus = false
    let perform: () -> Void

    static let cueActionIDs: [PlaybackCueFooterActionID] = [
        .excerpt,
        .copyCueText,
        .copyDeepLink,
        .play,
    ]

    static let collageActionIDs: [PlaybackCueFooterActionID] = [
        .copyCollage,
        .exportCollage,
        .select,
    ]

    /// The four cue actions shared by Current, the subtitle Playlist and the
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
            switch actionID {
            case .excerpt:
                title = L("playback.save_to_excerpt")
                keys = .shortcut(.saveToExcerpt)
            case .copyCueText:
                title = L("row_menu.copy_cue_text")
                keys = .shortcut(.copyCueText)
            case .copyDeepLink:
                title = L("row_menu.copy_deep_link")
                keys = .shortcut(.copyDeepLink)
            case .play:
                title = playTitle
                keys = .returnKey
            case .copyCollage, .exportCollage, .select, .close, .open:
                return nil
            }
            return Self(
                id: actionID,
                title: title,
                keys: keys,
                opensExcerptDestinationMenu: actionID == .excerpt,
                perform: { request(subtitleAction) }
            )
        }
    }

    /// The single action of a footer whose only key is Return.
    static func primary(
        id: PlaybackCueFooterActionID,
        title: String,
        preservesEditableFocus: Bool = false,
        perform: @escaping () -> Void
    ) -> Self {
        Self(
            id: id,
            title: title,
            keys: .returnKey,
            preservesEditableFocus: preservesEditableFocus,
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
            Self(
                id: .select,
                title: L("playback.select"),
                keys: .returnKey,
                perform: onSelect
            ),
        ]
    }
}

enum PlaybackCueFooterStatus {
    static func cues(totalCount: Int) -> String {
        count(max(0, totalCount), key: "playback.cue_count")
    }

    static func collageCues(selectedCount: Int, totalCount: Int) -> String {
        L(
            "playback.collage.selected_cue_count",
            max(0, selectedCount),
            max(0, totalCount)
        )
    }

    static func videos(totalCount: Int) -> String {
        count(max(0, totalCount), key: "playback.video_count")
    }

    static func excerptLists(totalCount: Int) -> String {
        count(max(0, totalCount), key: "playback.excerpt_list_count")
    }

    static func searchResults(
        totalCount: Int,
        previewLimit: Int,
        hasMoreResults: Bool
    ) -> String {
        let resolvedTotalCount = max(0, totalCount)
        let resolvedPreviewLimit = max(0, previewLimit)
        let resultCount = count(resolvedTotalCount, key: "playback.result_count")
        guard resolvedTotalCount > resolvedPreviewLimit || hasMoreResults else {
            return resultCount
        }
        return resultCount + " "
            + L("playback.result_preview_note", resolvedPreviewLimit)
    }

    /// English takes the singular only for exactly one; zero is plural.
    private static func count(_ count: Int, key: String) -> String {
        count == 1 ? L("\(key).one") : L("\(key).other", count)
    }
}

/// Reports the footer's laid-out height to a surface that has to subtract it
/// from its own content area.
struct PlaybackCueFooterHeightKey: PreferenceKey {
    static let defaultValue = PlaybackCueFooterMetrics.minimumHeight

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// The open `Save to Excerpt` menu: the footer it hangs off, the cue it saves,
/// and the lists it offers. The lists are read once, when the menu opens;
/// creating one closes the menu, so the snapshot cannot go stale while it is up.
struct PlaybackExcerptDestinationMenu: Identifiable, Equatable {
    let surface: PlaybackCueFooterSurface
    let cueID: Int64
    let destinations: [SubtitleTableRowActionDestination]

    var id: PlaybackCueFooterSurface {
        surface
    }
}

struct PlaybackCueFooter: View {
    // Observed so the copy below is re-read when the language changes.
    @EnvironmentObject private var localization: AppLocalizationStore
    @EnvironmentObject private var appState: AppCoordinator
    @EnvironmentObject private var playback: PlaybackStore
    let surface: PlaybackCueFooterSurface
    let status: String?
    let actions: [PlaybackCueFooterAction]

    var body: some View {
        HStack(spacing: WorkbenchControlMetrics.redesignSpacing3) {
            if let status {
                WorkbenchSelectableText(
                    status,
                    fontSize: WorkbenchControlMetrics.redesignFontSizeBody,
                    weight: .regular,
                    color: WorkbenchRedesignColors.textMuted
                )
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("playback-cue-footer-status")
            }

            WorkbenchAccessibilityReader { accessibility in
                let focusedActionID: PlaybackCueFooterActionID? = {
                    guard let accessibility else { return nil }
                    for action in actions {
                        let target: PlaybackAccessibilityTarget = switch surface {
                        case .playbackOverlay:
                            .overlayFooterAction(action.id)
                        case .commandPanel:
                            .commandPanelFooterAction(action.id)
                        }
                        if accessibility.isPlaybackFocused(target) {
                            return action.id
                        }
                    }
                    return nil
                }()

                WrappingFlowLayout(
                    alignment: .trailing,
                    horizontalSpacing: WorkbenchControlMetrics.redesignSpacing2,
                    verticalSpacing: WorkbenchControlMetrics.redesignSpacing1
                ) {
                    ForEach(actions) { action in
                        PlaybackCueFooterActionButton(
                            surface: surface,
                            action: action,
                            shortcuts: appState.settings.playbackShortcuts,
                            isOpen: action.opensExcerptDestinationMenu
                                && openMenu != nil,
                            isFocused: focusedActionID == action.id,
                            excerptAnchorHandle: action.opensExcerptDestinationMenu
                                ? playback.excerptDestinationAnchor(for: surface)
                                : nil
                        )
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .foregroundStyle(WorkbenchRedesignColors.textMuted)
        .padding(.vertical, WorkbenchControlMetrics.redesignSpacing2)
        .frame(minHeight: PlaybackCueFooterMetrics.minimumHeight)
        .background {
            GeometryReader { geometry in
                Color.clear.preference(
                    key: PlaybackCueFooterHeightKey.self,
                    value: geometry.size.height
                )
            }
        }
        .onPreferenceChange(PlaybackCueFooterHeightKey.self) { height in
            appState.toast.setCueFooterHeight(height, for: surface)
        }
        .onDisappear {
            // A menu belongs to the surface that opened it: switching modules
            // or closing the surface takes the footer away, and the menu with
            // it.
            if openMenu != nil {
                playback.closeExcerptDestinationMenu()
            }
        }
        .interfaceLayer(surface.interfaceLayer)
        .accessibilityIdentifier("playback-cue-footer")
    }

    /// The destination menu, but only while it belongs to this footer: the
    /// Command Panel's footer and the Overlay's are both mounted when the panel
    /// is stacked above the Overlay.
    private var openMenu: PlaybackExcerptDestinationMenu? {
        guard let menu = playback.excerptDestinationMenu,
              menu.surface == surface
        else {
            return nil
        }
        return menu
    }
}

extension View {
    /// Hosts `PlaybackCueFooter`'s `Save to Excerpt List` destination menu on
    /// the outer layer container (`PlaybackOverlay` or `PlaybackCommandPanel`).
    func playbackExcerptDestinationPopover(
        surface: PlaybackCueFooterSurface
    ) -> some View {
        modifier(PlaybackExcerptDestinationPopoverModifier(surface: surface))
    }
}

private struct PlaybackExcerptDestinationPopoverModifier: ViewModifier {
    let surface: PlaybackCueFooterSurface
    @EnvironmentObject private var appState: AppCoordinator
    @EnvironmentObject private var playback: PlaybackStore

    func body(content: Content) -> some View {
        let menuBinding = Binding<PlaybackExcerptDestinationMenu?>(
            get: {
                guard let menu = playback.excerptDestinationMenu,
                      menu.surface == surface
                else {
                    return nil
                }
                return menu
            },
            set: { next in
                if next == nil, playback.excerptDestinationMenu?.surface == surface {
                    playback.closeExcerptDestinationMenu()
                }
            }
        )
        content.workbenchPopover(
            item: menuBinding,
            owner: surface.interfaceLayer,
            menuGate: playback.interfaceLayers.menuGate,
            configuration: { menu in
                WorkbenchPopoverConfiguration(
                    anchor: .handle(playback.excerptDestinationAnchor(for: surface)),
                    kind: .excerptDestinationMenu,
                    gap: WorkbenchControlMetrics.redesignSpacing1,
                    boundary: .dropdown(),
                    selectablePositions: ExcerptDestinationMenu.selectablePositions(
                        destinationCount: menu.destinations.count
                    ),
                    initiallySuppressed: true,
                    telemetry: ("footer_excerpt_destination_menu", "footer_save_to_excerpt"),
                    handleKey: { keyCode, isRepeat, highlight, dismiss in
                        handleKey(keyCode, isRepeat: isRepeat, menu: menu, highlight: highlight, dismiss: dismiss)
                    },
                    onDismiss: {
                        if playback.excerptDestinationMenu?.surface == surface {
                            playback.closeExcerptDestinationMenu()
                        }
                    }
                )
            },
            content: { menu, layout, highlight, dismiss in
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
            }
        )
    }

    private func handleKey(
        _ keyCode: UInt16,
        isRepeat: Bool,
        menu: PlaybackExcerptDestinationMenu,
        highlight: MenuHighlightModel,
        dismiss: @escaping () -> Void
    ) -> Bool {
        let saveToExcerptKeyCode = appState.settings.playbackShortcuts.keymap
            .effectiveKey(for: .saveToExcerpt)?
            .keyCode
        if keyCode == saveToExcerptKeyCode {
            if !isRepeat {
                dismiss()
            }
            return true
        }
        return highlight.handleStandardMenuKey(
            keyCode: keyCode,
            onActivate: {
                guard !isRepeat,
                      let position = highlight.activeTriggerPosition
                else {
                    return
                }
                if menu.destinations.indices.contains(position) {
                    let destination = menu.destinations[position]
                    dismiss()
                    saveToDestination(destination, menu: menu)
                } else if position == menu.destinations.count {
                    dismiss()
                    createDestinationList(menu: menu)
                }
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
        appState.saveExcerpt(
            cueID: menu.cueID,
            toListID: destination.id,
            listName: destination.title,
            report: .toast
        )
    }

    private func createDestinationList(menu: PlaybackExcerptDestinationMenu) {
        appState.beginCreatingExcerptList(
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
    /// The menu this button opened is up. It wears the same background it wears
    /// on hover for as long as that menu stays open.
    var isOpen = false
    var isFocused = false
    var excerptAnchorHandle: MenuAnchorHandle? = nil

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
            .workbenchAccessibilityFocusRing(
                isFocused: isFocused,
                cornerRadius: WorkbenchControlMetrics.redesignChipRadius
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle(isPressed: $isPressed, isHovered: $isHovered))
        .focusable(false)
        .onPointerHover { isHovered = $0 }
        .background {
            if let excerptAnchorHandle {
                MenuAnchorProbe(handle: excerptAnchorHandle)
            }
        }
        .accessibilityIdentifier("playback-cue-footer-action-\(action.id.rawValue)")
        .preservesEditableTextInputFocus(isActive: action.preservesEditableFocus)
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
