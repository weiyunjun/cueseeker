import AppKit
import CueSeekerCore
import CueSeekerPlayback
import Foundation

@MainActor
extension AppCoordinator {
    @discardableResult
    func openPlaybackSubtitleFocusFromUser() -> Bool {
        let startedAt = DebugInteractionLatencyProbe.now()
        if playback.subtitleFocusSession != nil {
            return true
        }
        guard !playback.isTimelineScrubbing,
              // Its content is the database's, so a video that failed to
              // load opens it too.
              [.playing, .paused, .loadFailed].contains(playback.playbackStatus),
              let playbackViewModel = playback.playbackViewModel,
              playback.player != nil,
              let videoPath = currentPlaybackVideoPath,
              let subtitlePath = playback.currentPlaybackSubtitlePath,
              let subtitleFileID = playback.currentPlaybackSubtitleFileID,
              let subtitleFormat = playback.currentPlaybackSubtitleFormat,
              playbackViewModel.currentTime.isFinite
        else {
            return false
        }
        DebugInteractionLatencyProbe.beginNavigation(
            domain: "playback_overlay",
            from: "closed",
            to: "playback_overlay_current",
            trigger: "open_playback_overlay",
            startedAt: startedAt
        )

        let source = SubtitleFocusSourceIdentity(
            subtitleFileID: subtitleFileID,
            videoPath: URL.fromMediaPath(videoPath).mediaPath,
            subtitlePath: URL.fromMediaPath(subtitlePath).mediaPath,
            subtitleFormat: subtitleFormat
        )
        let timestampMilliseconds = PlaybackSeekTimestampAlignment.playbackMilliseconds(
            atSeconds: playbackViewModel.currentTime
        )
        let folderPath = URL.fromMediaPath(videoPath)
            .deletingLastPathComponent()
            .mediaPath
        let cachedVideoPresentation = library
            .completeLibraryFolderDetailsByPath[folderPath]?
            .videos
            .first { $0.videoPath == source.videoPath }
        let wasPlaying = consumePlaybackHoldFreezeForModalPresentation()
        let openSnapshot = PlaybackSubtitleFocusOpenSnapshot(
            source: source,
            timestampMilliseconds: timestampMilliseconds,
            wasPlaying: wasPlaying,
            videoDuration: playbackViewModel.duration,
            videoPresentation: cachedVideoPresentation ?? (
                try? library.libraryDatabase?
                    .completeLibraryFolderDetail(folderPath: folderPath)?
                    .videos
                    .first { $0.videoPath == source.videoPath }
            ),
            subtitleRenderSource: playback.playbackSubtitleSource(
                forSubtitleFile: URL.fromMediaPath(source.subtitlePath),
                format: source.subtitleFormat,
                videoPath: source.videoPath,
                startingAtMilliseconds: timestampMilliseconds,
                fallbackEndMilliseconds: timestampMilliseconds,
                includesPreparationTimeWindow: false
            )
        )
        let libraryStore: PlaybackLibrarySessionStore?
        if case .library = activePlaybackSource {
            libraryStore = makePlaybackLibrarySessionStore(
                folderPath: folderPath,
                initialVideoPath: source.videoPath
            )
        } else {
            libraryStore = nil
        }
        guard let session = playback.beginSubtitleFocusSession(
            openSnapshot: openSnapshot,
            libraryStore: libraryStore
        ) else {
            libraryStore?.invalidate()
            return false
        }
        excerpt.loadListOverviewIfNeeded()
        playback.clearError(on: .notInLibrary)

        guard suspendPlaybackForModalPresentation(
            wasPlaying: openSnapshot.wasPlaying
        ) else {
            _ = session.failOpening(token: session.token)
            playback.releaseSubtitleFocusSession(session)
            return false
        }

        guard isPlaybackSubtitleInLibrary(source) else {
            session.showSubtitleLeftLibrary()
            DebugInteractionLatencyProbe.markNavigationSyncPrepFinished(domain: "playback_overlay")
            return true
        }
        playback.startPlaybackSubtitleFocusInitialLoad(for: session)
        DebugInteractionLatencyProbe.markNavigationSyncPrepFinished(domain: "playback_overlay")
        return true
    }

    @discardableResult
    func requestPlaybackLibraryPrimaryAction() -> Bool {
        guard let session = playback.subtitleFocusSession,
              session.selectedModule == .playlist,
              session.libraryStore != nil,
              let video = session.selectedLibraryPrimaryActionVideo()
        else {
            return false
        }
        return openPlaybackLibraryEpisodeFromOverlay(video)
    }

    @discardableResult
    func openPlaybackLibraryEpisodeFromOverlay(
        _ requestedVideo: CompleteLibraryVideoPresentation
    ) -> Bool {
        guard let session = playback.subtitleFocusSession,
              session.selectedModule == .playlist,
              let libraryStore = session.libraryStore,
              let video = libraryStore.primaryActionVideo(
                  itemID: requestedVideo.id
              ),
              video == requestedVideo,
              let detail = libraryStore.detail,
              detail.videos.contains(where: { $0.id == video.id })
        else {
            return false
        }
        guard !libraryHasLost(videoPath: video.videoPath) else {
            showPlaybackItemNotInLibrary()
            return true
        }

        // A folder kept through a database change still lists what left it.
        library.prepareLibraryNavigationVideos(
            libraryStore.isHoldingDetail
                ? detail.videos.filter { !libraryHasLost(videoPath: $0.videoPath) }
                : detail.videos
        )
        playback.invalidatePlaybackSubtitleFocusForSourceReplacement()
        openLibraryVideo(
            video.libraryVideo,
            displayTitle: video.displayTitle
        )
        return true
    }

    @discardableResult
    func requestPlaybackSubtitleFocusAction(
        _ action: PlaybackSubtitleFocusAction
    ) -> Bool {
        guard let session = playback.subtitleFocusSession else {
            return false
        }

        switch session.requestKeyboardAction(action) {
        case .rejected:
            return false
        case .deferred:
            return true
        case .ready(let execution):
            return executePlaybackSubtitleFocusAction(
                execution,
                session: session,
                playCurrentCue: playPlaybackSubtitleFocusCurrentCue
            )
        }
    }

    @discardableResult
    func executePlaybackSubtitleFocusAction(
        _ execution: PlaybackSubtitleFocusActionExecution
    ) -> Bool {
        guard let session = playback.subtitleFocusSession else {
            return false
        }
        return executePlaybackSubtitleFocusAction(
            execution,
            session: session,
            playCurrentCue: playPlaybackSubtitleFocusCurrentCue
        )
    }

    @discardableResult
    func executePlaybackSubtitleFocusAction(
        _ execution: PlaybackSubtitleFocusActionExecution,
        playCurrentCue: (PlaybackSubtitleFocusActionContext) -> Bool
    ) -> Bool {
        guard let session = playback.subtitleFocusSession else {
            return false
        }
        return executePlaybackSubtitleFocusAction(
            execution,
            session: session,
            playCurrentCue: playCurrentCue
        )
    }

    private func executePlaybackSubtitleFocusAction(
        _ execution: PlaybackSubtitleFocusActionExecution,
        session: PlaybackSubtitleFocusSessionStore,
        playCurrentCue: (PlaybackSubtitleFocusActionContext) -> Bool
    ) -> Bool {
        guard playback.subtitleFocusSession === session,
               session.activeKeyboardAction == execution
        else {
            return false
        }

        AppLogger.shared.info(
            .playback,
            "Subtitle focus action executed",
            fields: [
                ("action", "\(execution.action)"),
                ("cue_id", execution.target.cueID.map(String.init))
            ]
        )

        let shortcutSurface: PlaybackShortcutSurface = switch execution.target {
        case .current:
            .playbackOverlayCurrent
        case .playlist:
            .playbackOverlayCuePlaylist
        }
        if execution.action != .playFromThisCue {
            let executed = playback.executeSharedPlaybackCueAction(
                execution.action,
                surface: .playbackOverlay,
                shortcutSurface: shortcutSurface,
                cueText: execution.target.primaryCueText,
                cueGroupCopyText: execution.target.cueGroupCopyText,
                subtitlePath: execution.target.subtitlePath,
                cueID: execution.target.cueID,
                actionContext: execution.target.actionContext,
                isTargetInLibrary: { [weak self] in
                    !(self?.overlayTargetLeftLibrary(execution.target) ?? true)
                }
            )
            _ = session.finishKeyboardAction(execution)
            return executed
        }

        if overlayTargetLeftLibrary(execution.target) {
            playback.cancelPlaybackSubtitleFocusCueLoadTasks()
            _ = session.closeAfterPlay(execution)
            playback.releaseSubtitleFocusSession(session)
            switch execution.target {
            case .current:
                currentPlaybackItemLeftLibrary = true
                stopPlaybackForItemNotInLibrary()
            case .playlist(let item):
                playback.invalidatePlaybackSubtitleFocusForSourceReplacement()
                openPlaybackPlaylistItem(item)
            }
            return true
        }
        switch execution.target {
        case .current(let context):
            playback.cancelPlaybackSubtitleFocusCueLoadTasks()
            guard session.closeAfterPlay(execution) else {
                return false
            }
            playback.releaseSubtitleFocusSession(session)
            guard playCurrentCue(context) else {
                return true
            }
            playback.playbackStatus = .playing
        case .playlist(let item):
            playback.invalidatePlaybackSubtitleFocusForSourceReplacement()
            openPlaybackPlaylistItem(item)
        }
        return true
    }

    private func playPlaybackSubtitleFocusCurrentCue(
        _ context: PlaybackSubtitleFocusActionContext
    ) -> Bool {
        guard let playbackViewModel = playback.playbackViewModel,
              currentPlaybackVideoPath.map({
                  URL.fromMediaPath($0).mediaPath
              }) == context.source.videoPath,
              playback.currentPlaybackSubtitlePath.map({
                  URL.fromMediaPath($0).mediaPath
              }) == context.source.subtitlePath,
              playback.currentPlaybackSubtitleFormat == context.source.subtitleFormat
        else {
            return false
        }

        guard playbackViewModel.playFromCue(
            at: Double(context.cue.startMilliseconds) / 1_000,
            autoPauseBoundary: nil
        ) else {
            return false
        }
        return true
    }

    private func openPlaybackPlaylistItem(_ item: PlaybackPlaylistItem) {
        switch item.target {
        case .search(let result):
            let playbackSearchPromotion: PlaybackSearchPromotion?
            let playlistSourceOverride: PlaybackPlaylistSource?
            if let source = playback.playlistSource,
               case .search = source.origin {
                playbackSearchPromotion = PlaybackSearchPromotion(
                    query: source.cueQueueSource?.searchQuery ?? search.searchQuery,
                    scopePaths: indexing.selectedFolders.map(\.mediaPath),
                    selectedOrdinal: item.ordinal
                )
                playlistSourceOverride = source
            } else if let source = playback.playlistSource,
                      case .cue = source.origin {
                playbackSearchPromotion = nil
                playlistSourceOverride = source
            } else {
                playbackSearchPromotion = nil
                playlistSourceOverride = nil
            }
            openSearchResult(
                result,
                playbackSearchPromotion: playbackSearchPromotion,
                playlistSourceOverride: playlistSourceOverride
            )
        case .excerpt(let excerpt):
            openExcerpt(
                excerpt,
                cueID: item.cueID,
                playlistSelectedOrdinal: item.ordinal,
                playlistSourceOverride: playback.playlistSource?.kind == .excerpt
                    ? playback.playlistSource
                    : nil
            )
        }
    }

    // MARK: - Playback Footer More Menu & Shortcut Routing

    func canPerformCueShortcut(
        _ shortcut: PlaybackShortcutAction,
        subtitlePath: String?,
        shortcutSurface: PlaybackShortcutSurface
    ) -> Bool {
        guard let subtitlePath else {
            return false
        }
        switch shortcut {
        case .saveToExcerpt, .openMoreMenu, .copyCueText, .copyDeepLink:
            return true
        case .revealInFinder:
            return SubtitleTableRowActionMenuModel.includesOpenFolder(
                forSubtitlePath: subtitlePath
            )
        case .copyCueGroupText:
            return shortcutSurface != .playbackOverlayCurrent
                && settings.cueGroupPresentation.isEnabled
        default:
            return false
        }
    }

    func activeCueShortcutSurface(
        on surface: PlaybackCueFooterSurface
    ) -> PlaybackShortcutSurface? {
        switch surface {
        case .playbackOverlay:
            guard let session = playback.subtitleFocusSession else {
                return nil
            }
            switch session.selectedModule {
            case .current:
                return .playbackOverlayCurrent
            case .playlist where session.libraryStore == nil:
                return .playbackOverlayCuePlaylist
            default:
                return nil
            }
        case .commandPanel:
            return playback.commandPanelPresentation?.page == .searchResults
                ? .commandPanelSearch
                : nil
        }
    }

    func activeCueSubtitlePath(
        on surface: PlaybackCueFooterSurface
    ) -> String? {
        switch surface {
        case .playbackOverlay:
            return playback.subtitleFocusSession?.pendingOrSelectedActionTarget()?.subtitlePath
        case .commandPanel:
            guard playback.commandPanelPresentation?.page == .searchResults,
                  let ordinal = playback.commandPanelSearchWindow?.selectedOrdinal,
                  let item = playback.commandPanelSearchWindow?.item(at: ordinal)
            else {
                return nil
            }
            return item.subtitlePath
        }
    }

    private func triggerPlaybackCueAction(
        _ action: PlaybackSubtitleFocusAction,
        on surface: PlaybackCueFooterSurface
    ) {
        switch surface {
        case .playbackOverlay:
            _ = requestPlaybackSubtitleFocusAction(action)
        case .commandPanel:
            _ = requestPlaybackCommandPanelSearchAction(action)
        }
        playback.reconcileAccessibilityFocus()
    }

    func toggleVideoFooterMoreMenu(
        surface: PlaybackCueFooterSurface,
        shortcutSurface: PlaybackShortcutSurface,
        videoPath: String,
        coverPath: String?,
        coverRevision: String?,
        libraryVideo: LibraryVideo,
        hasPlaybackHistory: Bool
    ) {
        guard playback.footerMoreMenu?.surface != surface else {
            playback.closeFooterMoreMenu()
            return
        }
        playback.openFooterMoreMenu(
            PlaybackFooterMoreMenu(
                surface: surface,
                shortcutSurface: shortcutSurface
            ) { [weak self] in
                guard let self else { return [] }
                return LibraryVideoCardMenu.items(
                    videoPath: videoPath,
                    coverPath: coverPath,
                    coverRevision: coverRevision,
                    libraryVideo: libraryVideo,
                    hasPlaybackHistory: hasPlaybackHistory,
                    actions: .appState(self),
                    includesPlaybackAction: false,
                    includesViewInFile: false,
                    includesShortcutActions: true
                )
            }
        )
    }

    @discardableResult
    func performVideoFooterShortcut(
        _ shortcut: PlaybackShortcutAction,
        surface: PlaybackCueFooterSurface,
        shortcutSurface: PlaybackShortcutSurface,
        videoPath: String,
        coverPath: String?,
        coverRevision: String?,
        libraryVideo: LibraryVideo,
        hasPlaybackHistory: Bool,
        isRepeat: Bool
    ) -> Bool {
        let trimmedVideoPath = videoPath.trimmingCharacters(in: .whitespacesAndNewlines)
        switch shortcut {
        case .openMoreMenu:
            guard !isRepeat else { return true }
            toggleVideoFooterMoreMenu(
                surface: surface,
                shortcutSurface: shortcutSurface,
                videoPath: videoPath,
                coverPath: coverPath,
                coverRevision: coverRevision,
                libraryVideo: libraryVideo,
                hasPlaybackHistory: hasPlaybackHistory
            )
            return true
        case .revealInFinder:
            guard !trimmedVideoPath.isEmpty, !trimmedVideoPath.isRemoteMediaPath else {
                return false
            }
            guard !isRepeat else { return true }
            library.revealFile(atPath: trimmedVideoPath)
            return true
        case .getInfo:
            guard !isRepeat else { return true }
            library.requestVideoDetail(for: videoPath)
            return true
        case .editCover:
            guard !isRepeat else { return true }
            library.beginChangingLibraryCover(
                target: .video(path: videoPath),
                currentCoverPath: coverPath,
                currentCoverRevision: coverRevision
            )
            return true
        case .markAsFinished:
            guard !isRepeat else { return true }
            library.markLibraryVideo(libraryVideo, as: .finished)
            return true
        case .markAsUnwatched:
            guard !isRepeat else { return true }
            library.markLibraryVideo(libraryVideo, as: .unwatched)
            return true
        case .markAsWatching:
            guard !isRepeat else { return true }
            library.markLibraryVideo(libraryVideo, as: .watching)
            return true
        default:
            return false
        }
    }

    func togglePlaybackOverlayVideoPlaylistMoreMenu() {
        guard let session = playback.subtitleFocusSession,
              session.selectedModule == .playlist,
              let video = session.selectedLibraryPrimaryActionVideo()
        else {
            return
        }
        toggleVideoFooterMoreMenu(
            surface: .playbackOverlay,
            shortcutSurface: .playbackOverlayVideoPlaylist,
            videoPath: video.videoPath,
            coverPath: video.coverPath,
            coverRevision: video.coverRevision,
            libraryVideo: video.libraryVideo,
            hasPlaybackHistory: video.hasPlaybackHistory
        )
    }

    @discardableResult
    func performPlaybackOverlayVideoPlaylistShortcut(
        _ shortcut: PlaybackShortcutAction,
        isRepeat: Bool
    ) -> Bool {
        guard let session = playback.subtitleFocusSession,
              session.selectedModule == .playlist,
              let video = session.selectedLibraryPrimaryActionVideo()
        else {
            return false
        }
        let handled = performVideoFooterShortcut(
            shortcut,
            surface: .playbackOverlay,
            shortcutSurface: .playbackOverlayVideoPlaylist,
            videoPath: video.videoPath,
            coverPath: video.coverPath,
            coverRevision: video.coverRevision,
            libraryVideo: video.libraryVideo,
            hasPlaybackHistory: video.hasPlaybackHistory,
            isRepeat: isRepeat
        )
        if handled {
            playback.reconcileAccessibilityFocus()
        }
        return handled
    }

    @discardableResult
    func handleOpenPlaybackFooterMenuKey(
        _ pressedKey: PlaybackShortcutKey,
        surface: PlaybackCueFooterSurface,
        isRepeat: Bool,
        shortcuts: PlaybackShortcutKeymap,
        dismiss: @escaping () -> Void
    ) -> Bool {
        if let menu = playback.footerMoreMenu, menu.surface == surface {
            if let moreKey = shortcuts.effectiveKey(for: .openMoreMenu),
               pressedKey == moreKey {
                if !isRepeat {
                    dismiss()
                    playback.reconcileAccessibilityFocus()
                }
                return true
            }
            if !menu.shortcutSurface.isDisjoint(with: .allCueSurfaces),
               let saveKey = shortcuts.effectiveKey(for: .saveToExcerpt),
               pressedKey == saveKey {
                if !isRepeat {
                    dismiss()
                    triggerPlaybackCueAction(.excerpt, on: surface)
                }
                return true
            }
            if let matchingItem = menu.items.first(where: { item in
                guard !item.isDivider,
                      item.isEnabled,
                      let action = item.shortcutAction,
                      let effectiveKey = shortcuts.effectiveKey(for: action)
                else {
                    return false
                }
                return effectiveKey == pressedKey
            }) {
                if !isRepeat {
                    dismiss()
                    matchingItem.action()
                    playback.reconcileAccessibilityFocus()
                }
                return true
            }
            return false
        }

        if let menu = playback.excerptDestinationMenu, menu.surface == surface {
            if let saveKey = shortcuts.effectiveKey(for: .saveToExcerpt),
               pressedKey == saveKey {
                if !isRepeat {
                    dismiss()
                    playback.reconcileAccessibilityFocus()
                }
                return true
            }
            if let moreKey = shortcuts.effectiveKey(for: .openMoreMenu),
               pressedKey == moreKey {
                if !isRepeat {
                    dismiss()
                    triggerPlaybackCueAction(.openMoreMenu, on: surface)
                }
                return true
            }
            if let cueSurface = activeCueShortcutSurface(on: surface),
               let shortcut = shortcuts.action(for: pressedKey, in: cueSurface),
               let cueAction = PlaybackStore.cueAction(for: shortcut),
               cueAction != .excerpt,
               cueAction != .openMoreMenu,
               canPerformCueShortcut(
                   shortcut,
                   subtitlePath: activeCueSubtitlePath(on: surface),
                   shortcutSurface: cueSurface
               ) {
                if !isRepeat {
                    dismiss()
                    triggerPlaybackCueAction(cueAction, on: surface)
                }
                return true
            }
            return false
        }

        return false
    }
}
