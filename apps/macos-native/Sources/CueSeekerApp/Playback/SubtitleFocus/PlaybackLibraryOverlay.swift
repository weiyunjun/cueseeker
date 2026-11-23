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

    private let coordinateSpaceName = "playback-library-episodes-scroll"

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
        GeometryReader { geometry in
            WorkbenchScrollView {
                content(viewportHeight: geometry.size.height)
                    .environment(
                        \.mediaCardGridContainerWidth,
                        max(
                            0,
                            geometry.size.width
                                - PlaybackSubtitleFocusMetrics.contentInset * 2
                        )
                    )
                    .padding(.horizontal, PlaybackSubtitleFocusMetrics.contentInset)
                    .padding(.bottom, PlaybackSubtitleFocusMetrics.contentInset)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .coordinateSpace(name: coordinateSpaceName)
            }
            .onAppear {
                updateGridLayout(containerWidth: geometry.size.width)
            }
            .onChange(of: geometry.size.width) { width in
                updateGridLayout(containerWidth: width)
            }
        }
    }

    @ViewBuilder
    private func content(viewportHeight: CGFloat) -> some View {
        contentBody(viewportHeight: viewportHeight)
    }

    @ViewBuilder
    private func contentBody(viewportHeight: CGFloat) -> some View {
        let emptyMinHeight = max(
            0,
            viewportHeight - PlaybackSubtitleFocusMetrics.contentInset
        )
        if let detail = store.detail, !detail.videos.isEmpty {
            CompleteLibraryEpisodeGrid(
                folderTitle: detail.folderTitle,
                videos: detail.videos,
                highlight: selection.highlight,
                itemFrameCoordinateSpace: coordinateSpaceName,
                onItemFramesChange: { frames in
                    selection.recordVisibleFrames(
                        frames,
                        viewportHeight: viewportHeight
                    )
                },
                onOpen: { video in
                    _ = onOpenEpisode(video)
                }
            )
            .background(alignment: .topLeading) {
                PlaybackMediaScrollPositionBridge(
                    selection: selection,
                    restoresScrollOffset: true,
                    topPadding: 0,
                    bottomPadding: PlaybackSubtitleFocusMetrics.contentInset
                )
                .frame(width: 0, height: 0)
            }
        } else if store.isDetailResolved {
            // The folder kept no video the library still holds.
            WorkbenchEmptyHint(
                icon: .videoQuestion,
                message: L("playback.playlist.left_library")
            )
            .frame(minHeight: emptyMinHeight)
        } else {
            Color.clear
                .frame(maxWidth: .infinity, minHeight: emptyMinHeight)
        }
    }

    private func updateGridLayout(containerWidth: CGFloat) {
        selection.updateAdaptiveGrid(
            containerWidth: max(
                0,
                containerWidth
                    - PlaybackSubtitleFocusMetrics.contentInset * 2
            )
        )
    }
}
