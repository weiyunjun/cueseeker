import CueSeekerCore
import SwiftUI

struct PlaybackLibraryOverlay: View {
    // Observed so the copy below is re-read when the language changes.
    @EnvironmentObject private var localization: AppLocalizationStore
    @EnvironmentObject private var appState: AppCoordinator
    @ObservedObject var store: PlaybackLibrarySessionStore
    @ObservedObject private var selection: PlaybackMediaSelectionStore
    @ObservedObject private var library: LibraryStore
    let onOpenEpisode: (CompleteLibraryVideoPresentation) -> Bool

    init(
        store: PlaybackLibrarySessionStore,
        onOpenEpisode: @escaping (CompleteLibraryVideoPresentation) -> Bool
    ) {
        self.store = store
        _selection = ObservedObject(wrappedValue: store.selection)
        _library = ObservedObject(wrappedValue: store.libraryStore)
        self.onOpenEpisode = onOpenEpisode
        store.activate()
    }

    var body: some View {
        let videos = store.detail?.videos ?? []
        let selectedVideo = store.primaryActionVideo() ?? videos.first
        VStack(spacing: 0) {
            PlaybackLibraryEpisodeList(
                store: store,
                selection: selection,
                onOpenEpisode: onOpenEpisode
            )
            .environment(\.workbenchMediaAccessibilitySelectHandler) { cardID in
                _ = store.selectFromAccessibility(cardID)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if !videos.isEmpty {
                PlaybackCueFooter(
                    surface: .playbackOverlay,
                    status: PlaybackCueFooterStatus.videos(
                        totalCount: videos.count
                    ),
                    actions: PlaybackCueFooterAction.mediaActions(
                        playTitle: selectedVideo?.hasPlaybackHistory == true
                            ? L("library.resume")
                            : L("library.play"),
                        onPlay: {
                            // The same path Return takes: resolve the selected
                            // episode, then open it.
                            guard let video = store.primaryActionVideo() else {
                                return
                            }
                            _ = onOpenEpisode(video)
                        },
                        onMore: {
                            appState.togglePlaybackOverlayVideoPlaylistMoreMenu()
                        }
                    )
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
        // this layer rather than for the page below.
        .cardHighlightFreeze(selection.highlight)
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
                        horizontalPadding: PlaybackSubtitleFocusMetrics.contentInset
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
