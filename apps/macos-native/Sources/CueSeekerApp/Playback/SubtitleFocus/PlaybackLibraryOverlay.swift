import CueSeekerCore
import SwiftUI

struct PlaybackLibraryOverlay: View {
    // Observed so the copy below is re-read when the language changes.
    @EnvironmentObject private var localization: AppLocalizationStore
    @ObservedObject var store: PlaybackLibrarySessionStore
    @ObservedObject private var library: LibraryStore
    let onOpenEpisode: (CompleteLibraryVideoPresentation) -> Bool

    init(
        store: PlaybackLibrarySessionStore,
        onOpenEpisode: @escaping (CompleteLibraryVideoPresentation) -> Bool
    ) {
        self.store = store
        _library = ObservedObject(wrappedValue: store.libraryStore)
        self.onOpenEpisode = onOpenEpisode
        store.activate()
    }

    var body: some View {
        LibraryCardContextMenuHost { _ in
            VStack(spacing: 0) {
                PlaybackLibraryEpisodeList(
                    store: store,
                    selection: store.selection,
                    onOpenEpisode: onOpenEpisode
                )
                .environment(\.workbenchMediaAccessibilitySelectHandler) { cardID in
                    _ = store.selectFromAccessibility(cardID)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                PlaybackCueFooter(
                    surface: .playbackOverlay,
                    status: store.isDetailResolved
                        ? PlaybackCueFooterStatus.videos(
                            totalCount: store.detail?.videos.count ?? 0
                        )
                        : nil,
                    actions: [
                        .primary(id: .play, title: L("playback.play")) {
                            // The same path Return takes: resolve the selected
                            // episode, then open it.
                            guard let video = store.primaryActionVideo() else {
                                return
                            }
                            _ = onOpenEpisode(video)
                        },
                    ]
                )
                .padding(
                    .horizontal,
                    PlaybackSubtitleFocusMetrics.contentInset
                )
                .frame(maxWidth: .infinity)
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(WorkbenchRedesignColors.borderDivider)
                        .frame(height: WorkbenchControlMetrics.redesignControlBorderWidth)
                        .allowsHitTesting(false)
                }
            }
        }
        // The overlay reuses the workbench episode grid; it must answer for
        // this layer (including its card context menus) rather than for the page below.
        .cardHighlightFreeze(store.selection.highlight)
        .interfaceLayer(.playbackOverlay)
        .onAppear {
            store.activate()
        }
        .onChange(of: library.completeLibraryRevision) { _ in
            store.refreshForSourceRevision()
        }
        .background(PlaybackTheme.subtitleFocusOverlayBackground)
    }
}

private struct PlaybackLibraryEpisodeList: View {
    @EnvironmentObject private var localization: AppLocalizationStore
    @ObservedObject var store: PlaybackLibrarySessionStore
    @ObservedObject var selection: PlaybackMediaSelectionStore
    @ObservedObject private var library: LibraryStore
    let onOpenEpisode: (CompleteLibraryVideoPresentation) -> Bool

    init(
        store: PlaybackLibrarySessionStore,
        selection: PlaybackMediaSelectionStore,
        onOpenEpisode: @escaping (CompleteLibraryVideoPresentation) -> Bool
    ) {
        self.store = store
        self.selection = selection
        _library = ObservedObject(wrappedValue: store.libraryStore)
        self.onOpenEpisode = onOpenEpisode
    }

    var body: some View {
        let _ = selection.highlight.syncSelectedDuringRender(selection.selectedItemID)
        if let detail = store.detail, !detail.videos.isEmpty {
            WorkbenchScrollView(
                accessibilityRevealTopInset: WorkbenchControlMetrics.redesignSpacing5,
                accessibilityRevealBottomInset: WorkbenchControlMetrics.redesignSpacing5
            ) {
                CompleteLibraryEpisodeGrid(
                    folderTitle: detail.folderTitle,
                    videos: detail.videos,
                    highlight: selection.highlight,
                    onOpen: { video in
                        _ = onOpenEpisode(video)
                    }
                )
                #if DEBUG
                .environment(\.workbenchDiagnosticSurfaceLabel, "playback_overlay_episodes")
                #endif
                .background(alignment: .topLeading) {
                    PlaybackMediaScrollPositionBridge(
                        selection: selection,
                        restoresScrollOffset: true,
                        horizontalPadding: PlaybackSubtitleFocusMetrics.contentInset,
                        topPadding: WorkbenchControlMetrics.redesignSpacing5,
                        bottomPadding: WorkbenchControlMetrics.redesignSpacing5
                    )
                    .frame(width: 0, height: 0)
                }
                .padding(.horizontal, PlaybackSubtitleFocusMetrics.contentInset)
                .padding(.vertical, WorkbenchControlMetrics.redesignSpacing5)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if store.isDetailResolved {
            // The folder kept no video the library still holds.
            WorkbenchEmptyHint(
                icon: .videoQuestion,
                message: L("playback.playlist.left_library")
            )
            .padding(.horizontal, PlaybackSubtitleFocusMetrics.contentInset)
        } else {
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
