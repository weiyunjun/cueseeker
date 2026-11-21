import AppKit
import CueSeekerCore
import SwiftUI

/// The More menu's single submenu trigger.
enum PlaybackMoreSubmenu: Int, CaseIterable, Hashable {
    case audioTrack

    var title: String {
        L("playback.more.audio_track")
    }
}

/// One list a player menu offers for the open video: the names in order, the
/// one playing and the default. Both indexes are the items that take effect,
/// so one the list does not reach shows as the first.
struct PlaybackMoreMenuList: Equatable {
    let names: [String]
    let currentIndex: Int
    let defaultIndex: Int
}

/// What the More menu lists for the open video: the audio tracks Index
/// recorded.
struct PlaybackMoreMenu: Equatable {
    let audioTracks: PlaybackMoreMenuList

    /// Audio Track checks the track playing now and tags the default track.
    var checkedIndex: Int {
        audioTracks.currentIndex
    }

    var defaultTag: (index: Int, title: String) {
        (audioTracks.defaultIndex, L("playback.more.default_tag"))
    }
}

/// A choice in the Player Subtitle Menu: a subtitle from the snapshot captured
/// when the menu opened, or the trailing `Off` item.
enum PlaybackSubtitleMenuChoice: Equatable {
    case subtitle(Int)
    case off
}

/// What the Player Subtitle Menu lists for the open video: the snapshot of
/// matched subtitles in database order, which one is active, which one is the
/// default, and whether subtitles are currently visible.
struct PlaybackSubtitleMenu: Equatable {
    let records: [VideoSubtitle]
    let subtitles: PlaybackMoreMenuList
    let areSubtitlesVisible: Bool

    init(
        records: [VideoSubtitle] = [],
        subtitles: PlaybackMoreMenuList,
        areSubtitlesVisible: Bool
    ) {
        self.records = records
        self.subtitles = subtitles
        self.areSubtitlesVisible = areSubtitlesVisible
    }

    /// The position of the trailing `Off` item after all subtitle rows.
    var offPosition: Int {
        subtitles.names.count
    }

    /// All selectable item positions in top-to-bottom order: each subtitle row
    /// followed by `Off`.
    var selectablePositions: [Int] {
        Array(0...offPosition)
    }

    /// The single checked position: the active subtitle when subtitles are
    /// visible, or `Off` when subtitles are hidden.
    var checkedPosition: Int {
        guard areSubtitlesVisible,
              subtitles.names.indices.contains(subtitles.currentIndex)
        else {
            return offPosition
        }
        return subtitles.currentIndex
    }

    func choice(at position: Int) -> PlaybackSubtitleMenuChoice? {
        if position == offPosition {
            return .off
        }
        guard subtitles.names.indices.contains(position) else {
            return nil
        }
        return .subtitle(position)
    }

    func isChecked(at position: Int) -> Bool {
        checkedPosition == position
    }

    func tag(at position: Int) -> String? {
        guard subtitles.names.indices.contains(position),
              position == subtitles.defaultIndex
        else {
            return nil
        }
        return L("playback.more.default_tag")
    }
}

enum PlaybackAudioTrackName {
    /// `#1 日语, Commentary, opus, 2ch`: the track's number, then its language
    /// in the interface language, title, codec and channel count, leaving out
    /// whatever the file does not record.
    static func name(
        for track: VideoAudioTrack,
        at index: Int,
        locale: Locale = AppLocalization.locale
    ) -> String {
        let details = [
            track.language.map { locale.localizedString(forLanguageCode: $0) ?? $0 },
            track.title,
            MediaDetailFormatter.audioCodecText(track.codec),
            track.channels.map { "\($0)ch" },
        ].compactMap { $0 }
        let number = "#\(index + 1)"
        return details.isEmpty ? number : "\(number) \(details.joined(separator: ", "))"
    }
}

enum PlaybackSubtitleName {
    /// The last two extensions of the file name at most: `.sc.ass`, or `.srt`
    /// when the name has only one.
    static func name(forSubtitlePath path: String) -> String {
        let fileName = URL.fromMediaPath(path).lastPathComponent as NSString
        let last = fileName.pathExtension
        let secondLast = (fileName.deletingPathExtension as NSString).pathExtension
        return secondLast.isEmpty ? ".\(last)" : ".\(secondLast).\(last)"
    }
}

/// Shared layout and two-pass measurement for Player Chrome menu panels whose
/// item names wrap up to `PlaybackChromeMetrics.audioTrackMenuMaxWidth` and
/// shrink by `MenuMetrics.scrollbarStrip` when scrolling is needed.
struct PlaybackWrappedMenuPanelLayout {
    let frame: CGRect
    /// The width the items are laid out at; names wrap inside it.
    let itemWidth: CGFloat
    /// How tall the panel may grow before it scrolls.
    let maximumHeight: CGFloat

    static func resolve(
        naturalItemWidth: CGFloat,
        itemStackHeight: (CGFloat) -> CGFloat,
        room: CGFloat,
        boundsHeight: CGFloat,
        place: (CGSize) -> CGRect
    ) -> PlaybackWrappedMenuPanelLayout {
        let padding = MenuMetrics.padding * 2
        let wanted = min(naturalItemWidth + padding, PlaybackChromeMetrics.audioTrackMenuMaxWidth)
        let maximumHeight = min(MenuMetrics.maximumHeight, boundsHeight)
        var itemWidth = min(wanted, room) - padding
        var size = CGSize(width: itemWidth + padding, height: itemStackHeight(itemWidth) + padding)
        if size.height > maximumHeight {
            itemWidth = min(itemWidth, room - padding - MenuMetrics.scrollbarStrip)
            size = CGSize(
                width: itemWidth + padding + MenuMetrics.scrollbarStrip,
                height: maximumHeight
            )
        }
        return PlaybackWrappedMenuPanelLayout(
            frame: place(size),
            itemWidth: itemWidth,
            maximumHeight: maximumHeight
        )
    }

    @MainActor
    static func measure<Items: View>(
        room: CGFloat,
        boundsHeight: CGFloat,
        @ViewBuilder items: (CGFloat?) -> Items,
        place: (CGSize) -> CGRect
    ) -> PlaybackWrappedMenuPanelLayout {
        resolve(
            naturalItemWidth: NSHostingView(rootView: items(nil)).fittingSize.width,
            itemStackHeight: { width in
                NSHostingView(rootView: items(width)).fittingSize.height
            },
            room: room,
            boundsHeight: boundsHeight,
            place: place
        )
    }
}

/// First-level `More` Player Chrome menu containing the `Audio Track` submenu trigger.
struct PlaybackChromeMorePanel: View {
    @ObservedObject var submenuState: MenuSubmenuState<PlaybackMoreSubmenu>
    let suppressesInteraction: Bool
    @ObservedObject var highlight: MenuHighlightModel
    @ObservedObject private var localizationObserver = AppLocalizationRevisionStore.shared

    var body: some View {
        let _ = localizationObserver.revision
        WorkbenchPopoverPanel(
            surface: .playerChrome,
            highlight: highlight
        ) {
            PlaybackMoreMenuTrigger(
                submenu: .audioTrack,
                suppressesInteraction: suppressesInteraction,
                highlight: highlight,
                submenuState: submenuState
            )
            .workbenchSubmenuTriggerFrame(PlaybackMoreSubmenu.audioTrack)
            .workbenchMenuRow(PlaybackMoreSubmenu.audioTrack.rawValue)
        }
        .workbenchSubmenuTriggerContainer(state: submenuState)
    }
}

/// `Audio Track` submenu panel for the Player Chrome `More` menu.
struct PlaybackChromeAudioTrackSubmenu: View {
    let menu: PlaybackMoreMenu
    let maximumHeight: CGFloat
    let itemWidth: CGFloat?
    let suppressesInteraction: Bool
    @ObservedObject var highlight: MenuHighlightModel
    let onSelect: (Int) -> Void
    @ObservedObject private var localizationObserver = AppLocalizationRevisionStore.shared

    var body: some View {
        let _ = localizationObserver.revision
        let checkedPosition = menu.audioTracks.names.isEmpty ? nil : menu.checkedIndex
        WorkbenchPopoverPanel(
            surface: .playerChrome,
            maximumHeight: maximumHeight,
            checkedPosition: checkedPosition,
            highlight: highlight
        ) {
            PlaybackChromeAudioTrackItems(
                menu: menu,
                itemWidth: itemWidth,
                suppressesInteraction: suppressesInteraction,
                highlight: highlight,
                onSelect: onSelect
            )
        }
    }

    @MainActor
    static func resolveLayout(
        menu: PlaybackMoreMenu,
        parentMenuFrame: CGRect,
        triggerFrame: CGRect,
        visibleRect: CGRect,
        suppressesInteraction: Bool,
        highlight: MenuHighlightModel
    ) -> (frame: CGRect, layout: WorkbenchPopoverLayout) {
        let padding = MenuMetrics.padding * 2
        let itemsView: (CGFloat?) -> PlaybackChromeAudioTrackItems = { width in
            PlaybackChromeAudioTrackItems(
                menu: menu,
                itemWidth: width,
                suppressesInteraction: suppressesInteraction,
                highlight: highlight,
                onSelect: { _ in }
            )
        }
        let naturalItemWidth = NSHostingView(rootView: itemsView(nil)).fittingSize.width
        let wanted = min(
            naturalItemWidth + padding,
            PlaybackChromeMetrics.audioTrackMenuMaxWidth
        )
        let roomRight = visibleRect.maxX - parentMenuFrame.maxX
        let roomLeft = parentMenuFrame.minX - visibleRect.minX
        let room = wanted <= roomRight ? roomRight
            : wanted <= roomLeft ? roomLeft
            : max(roomRight, roomLeft)
        let resolved = PlaybackWrappedMenuPanelLayout.resolve(
            naturalItemWidth: naturalItemWidth,
            itemStackHeight: { width in
                NSHostingView(rootView: itemsView(width)).fittingSize.height
            },
            room: room,
            boundsHeight: visibleRect.height,
            place: { size in
                MenuSubmenuGeometry.frame(
                    parentMenuFrame: parentMenuFrame,
                    parentItemFrame: triggerFrame,
                    submenuSize: size,
                    visibleRect: visibleRect
                )
            }
        )
        return (
            resolved.frame,
            WorkbenchPopoverLayout(
                anchorWidth: triggerFrame.width,
                maximumHeight: resolved.maximumHeight,
                wrappedItemWidth: resolved.itemWidth
            )
        )
    }
}

private struct PlaybackChromeAudioTrackItems: View {
    let menu: PlaybackMoreMenu
    let itemWidth: CGFloat?
    let suppressesInteraction: Bool
    @ObservedObject var highlight: MenuHighlightModel
    let onSelect: (Int) -> Void

    var body: some View {
        let names = menu.audioTracks.names
        if names.isEmpty {
            PlaybackChromeMenuItem(
                name: L("playback.more.no_audio_tracks"),
                showsCheckmarkSlot: false,
                isEnabled: false,
                width: itemWidth,
                position: 0,
                suppressesInteraction: suppressesInteraction,
                highlight: highlight,
                action: {}
            )
            .workbenchMenuRow(0)
        } else {
            let tag = menu.defaultTag
            VStack(spacing: 0) {
                ForEach(Array(names.enumerated()), id: \.offset) { index, name in
                    PlaybackChromeMenuItem(
                        name: name,
                        isChecked: menu.checkedIndex == index,
                        tag: tag.index == index ? tag.title : nil,
                        width: itemWidth,
                        position: index,
                        suppressesInteraction: suppressesInteraction,
                        highlight: highlight,
                        action: { onSelect(index) }
                    )
                    .workbenchMenuRow(index)
                }
            }
        }
    }
}

/// The Player Subtitle Menu, laid over the playback stage above the subtitle
/// button. It lists the video's matched subtitles (tagging the default), a
/// divider, and the trailing `Off` item.
struct PlaybackChromeSubtitleMenuPanel: View {
    let menu: PlaybackSubtitleMenu
    let maximumHeight: CGFloat
    let itemWidth: CGFloat?
    let suppressesInteraction: Bool
    @ObservedObject var highlight: MenuHighlightModel
    let onSelect: (Int) -> Void
    @ObservedObject private var localizationObserver = AppLocalizationRevisionStore.shared

    var body: some View {
        let _ = localizationObserver.revision
        WorkbenchPopoverPanel(
            surface: .playerChrome,
            maximumHeight: maximumHeight,
            checkedPosition: menu.checkedPosition,
            highlight: highlight
        ) {
            PlaybackChromeSubtitleItems(
                menu: menu,
                itemWidth: itemWidth,
                suppressesInteraction: suppressesInteraction,
                highlight: highlight,
                onSelect: onSelect
            )
        }
    }

    @MainActor
    static func measureLayout(
        menu: PlaybackSubtitleMenu,
        roomWidth: CGFloat,
        boundsHeight: CGFloat,
        anchorWidth: CGFloat,
        suppressesInteraction: Bool,
        highlight: MenuHighlightModel
    ) -> (size: CGSize, layout: WorkbenchPopoverLayout) {
        let resolved = PlaybackWrappedMenuPanelLayout.measure(
            room: roomWidth,
            boundsHeight: boundsHeight,
            items: { width in
                PlaybackChromeSubtitleItems(
                    menu: menu,
                    itemWidth: width,
                    suppressesInteraction: suppressesInteraction,
                    highlight: highlight,
                    onSelect: { _ in }
                )
            },
            place: { CGRect(origin: .zero, size: $0) }
        )
        return (
            resolved.frame.size,
            WorkbenchPopoverLayout(
                anchorWidth: anchorWidth,
                maximumHeight: resolved.maximumHeight,
                wrappedItemWidth: resolved.itemWidth
            )
        )
    }
}

private struct PlaybackChromeSubtitleItems: View {
    let menu: PlaybackSubtitleMenu
    let itemWidth: CGFloat?
    let suppressesInteraction: Bool
    @ObservedObject var highlight: MenuHighlightModel
    let onSelect: (Int) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(menu.subtitles.names.enumerated()), id: \.offset) { index, name in
                PlaybackChromeMenuItem(
                    name: name,
                    isChecked: menu.isChecked(at: index),
                    tag: menu.tag(at: index),
                    width: itemWidth,
                    position: index,
                    suppressesInteraction: suppressesInteraction,
                    highlight: highlight,
                    action: { onSelect(index) }
                )
                .workbenchMenuRow(index)
            }

            WorkbenchMenuDivider(surface: .playerChrome)

            PlaybackChromeMenuItem(
                name: L("playback.subtitle_menu.off"),
                isChecked: menu.isChecked(at: menu.offPosition),
                tag: nil,
                width: itemWidth,
                position: menu.offPosition,
                suppressesInteraction: suppressesInteraction,
                highlight: highlight,
                action: { onSelect(menu.offPosition) }
            )
            .workbenchMenuRow(menu.offPosition)
        }
    }
}

/// A Submenu Trigger: the pointer reaching it opens its submenu at once, and a
/// press opens it too.
private struct PlaybackMoreMenuTrigger: View {
    let submenu: PlaybackMoreSubmenu
    let suppressesInteraction: Bool
    @ObservedObject var highlight: MenuHighlightModel
    @ObservedObject var submenuState: MenuSubmenuState<PlaybackMoreSubmenu>
    private let localizationRevision = AppLocalizationRevisionStore.shared.revision
    @ObservedObject private var localizationObserver = AppLocalizationRevisionStore.shared

    var body: some View {
        let _ = (localizationRevision, localizationObserver.revision)
        Button {
            guard !suppressesInteraction else {
                return
            }
            highlight.selectPosition(submenu.rawValue)
            submenuState.open(submenu)
        } label: {
            HStack(spacing: WorkbenchControlMetrics.redesignSpacing2) {
                Text(submenu.title)
                    .font(.system(size: WorkbenchControlMetrics.redesignFontSizeControl, weight: .medium))

                Spacer(minLength: 0)

                AppIconImage(
                    .caretRight,
                    size: WorkbenchControlMetrics.redesignMenuItemSymbolFontSizeMacOS
                )
            }
            .foregroundStyle(PlaybackTheme.textPrimary)
            .padding(.leading, WorkbenchControlMetrics.redesignMenuItemHorizontalPadding)
            // A Trailing Slot holding an icon gives up 2pt on its side.
            .padding(.trailing, WorkbenchControlMetrics.redesignMenuItemTrailingIconPadding)
            .frame(maxWidth: .infinity)
            .frame(height: WorkbenchControlMetrics.redesignMenuItemHeight)
            .contentShape(
                RoundedRectangle(
                    cornerRadius: WorkbenchControlMetrics.redesignMenuItemRadius,
                    style: .continuous
                )
            )
        }
        .buttonStyle(
            PlaybackChromeMenuButtonStyle(
                isHighlighted: highlight.isSelected(submenu.rawValue),
                isHovered: highlight.isHovered(submenu.rawValue),
                isAccessibilityFocused: highlight.isAccessibilityFocused(submenu.rawValue),
                suppressesInteraction: suppressesInteraction,
                onHoverChange: { isHovered in
                    submenuState.noteItemHover(
                        isHovered,
                        at: submenu.rawValue,
                        trigger: submenu,
                        highlight: highlight
                    )
                }
            )
        )
        .focusable(false)
    }
}

/// One Player Chrome menu item: optional leading checkmark slot, wrapping
/// label, and optional trailing tag. Supports both selectable radio items and
/// disabled status rows (such as `No Audio Tracks`, which omits the leading
/// checkmark slot).
private struct PlaybackChromeMenuItem: View {
    let name: String
    var showsCheckmarkSlot: Bool = true
    var isChecked: Bool = false
    var isEnabled: Bool = true
    var tag: String? = nil
    /// The width the item is laid out at; nil keeps the name on one line.
    let width: CGFloat?
    let position: Int
    let suppressesInteraction: Bool
    @ObservedObject var highlight: MenuHighlightModel
    let action: () -> Void

    /// One line of the name, so the check and the tag sit on its first line
    /// however far the name wraps.
    private static let lineHeight: CGFloat = NSLayoutManager().defaultLineHeight(
        for: NSFont.systemFont(
            ofSize: WorkbenchControlMetrics.redesignFontSizeControl,
            weight: .medium
        )
    )

    var body: some View {
        if isEnabled {
            Button {
                guard !suppressesInteraction else {
                    return
                }
                DebugInteractionLatencyProbe.measureMenuItemAction(
                    menuID: "player_chrome_menu",
                    item: name,
                    action
                )
            } label: {
                rowContent
            }
            .buttonStyle(
                PlaybackChromeMenuButtonStyle(
                    isHighlighted: highlight.isSelected(position),
                    isHovered: highlight.isHovered(position),
                    isAccessibilityFocused: highlight.isAccessibilityFocused(position),
                    suppressesInteraction: suppressesInteraction,
                    onHoverChange: { isHovered in
                        highlight.noteHover(isHovered, at: position)
                    }
                )
            )
            .focusable(false)
        } else {
            rowContent
                .overlay(
                    Group {
                        if highlight.isAccessibilityFocused(position) {
                            RoundedRectangle(
                                cornerRadius: WorkbenchControlMetrics.redesignMenuItemRadius
                                    + WorkbenchControlMetrics.redesignFocusRingPathExpansion,
                                style: .continuous
                            )
                            .stroke(
                                PlaybackTheme.focusRing,
                                lineWidth: WorkbenchControlMetrics.redesignFocusRingWidth
                            )
                            .padding(-WorkbenchControlMetrics.redesignFocusRingPathExpansion)
                            .allowsHitTesting(false)
                        }
                    }
                )
        }
    }

    private var rowContent: some View {
        HStack(alignment: .top, spacing: WorkbenchControlMetrics.redesignSpacing2) {
            if showsCheckmarkSlot {
                AppIconImage(
                    .check,
                    size: WorkbenchControlMetrics.redesignMenuItemSymbolFontSizeMacOS
                )
                .opacity(isChecked ? 1 : 0)
                .frame(
                    width: WorkbenchControlMetrics.redesignMenuItemSymbolFontSizeMacOS,
                    height: Self.lineHeight
                )
            }

            Text(name)
                .font(.system(
                    size: WorkbenchControlMetrics.redesignFontSizeControl,
                    weight: .medium
                ))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let tag {
                Text(tag)
                    .font(.system(size: WorkbenchControlMetrics.redesignFontSizeCaption, weight: .medium))
                    .foregroundStyle(PlaybackTheme.textSecondary)
                    .padding(.horizontal, WorkbenchControlMetrics.redesignChipHorizontalPadding)
                    .padding(.vertical, WorkbenchControlMetrics.redesignChipVerticalPadding)
                    .background(
                        RoundedRectangle(cornerRadius: WorkbenchControlMetrics.redesignChipRadius)
                            .fill(PlaybackTheme.controlHoverBackground)
                    )
                    .fixedSize()
                    .frame(height: Self.lineHeight)
            }
        }
        .foregroundStyle(isEnabled ? PlaybackTheme.textPrimary : PlaybackTheme.textTertiary)
        .padding(.horizontal, WorkbenchControlMetrics.redesignMenuItemHorizontalPadding)
        .padding(.vertical, (WorkbenchControlMetrics.redesignMenuItemHeight - Self.lineHeight) / 2)
        .frame(width: width, alignment: .leading)
        .contentShape(
            RoundedRectangle(
                cornerRadius: WorkbenchControlMetrics.redesignMenuItemRadius,
                style: .continuous
            )
        )
    }
}
