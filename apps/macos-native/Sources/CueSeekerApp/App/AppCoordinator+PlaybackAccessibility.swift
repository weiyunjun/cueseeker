import CueSeekerCore
import Foundation

@MainActor
extension AppCoordinator {
    // MARK: - Playback Surfaces Accessibility (L-08 ~ L-09)

    var showsPlaybackCommandPanelNoFolderRecentVideosOnboarding: Bool {
        playback.commandPanelHeldPage == nil
            && !isPlaybackCommandPanelRecentVideosLoading
            && playbackCommandPanelRecentVideos.isEmpty
            && indexing.selectedFolders.isEmpty
    }

    var showsPlaybackCommandPanelNoFolderRecentExcerptsOnboarding: Bool {
        playback.commandPanelHeldPage == nil
            && !isPlaybackCommandPanelRecentExcerptsLoading
            && playbackCommandPanelRecentExcerpts.isEmpty
            && indexing.selectedFolders.isEmpty
    }

    func activePlaybackAccessibilitySurface() -> PlaybackAccessibilitySurface? {
        guard activeDialogAccessibilityID() == nil,
              !interfaceLayers.hasOpenDialog
        else {
            return nil
        }
        guard currentPlaybackVideoPath != nil || playbackFullscreenManager.isFullscreen else {
            return nil
        }
        if let presentation = playback.commandPanelPresentation {
            return .commandPanel(presentation.page)
        }
        if let session = playback.subtitleFocusSession,
           session.state != .closed
        {
            return .playbackOverlay
        }
        if currentPlaybackVideoPath != nil {
            return .playerStage
        }
        return nil
    }

    func currentPlaybackAccessibilityTargets() -> [PlaybackAccessibilityTarget] {
        guard let surface = activePlaybackAccessibilitySurface() else {
            return []
        }

        switch surface {
        case .playerStage:
            var targets: [PlaybackAccessibilityTarget] = [
                .playerReturn,
                .playerCommandPanel,
                .playerTask,
                .playerSettings,
            ]
            if playback.chromeSnapshot.isCueQueuePlayback || isCueQueuePlaybackActive {
                targets.append(contentsOf: [
                    .playerAutoPause,
                    .playerAutoSwitch,
                    .playerAutoSwitchGapDecrease,
                    .playerAutoSwitchGapIncrease,
                ])
            }
            if playback.playbackViewModel != nil {
                targets.append(contentsOf: [
                    .playerPlayPause,
                    .playerPrevious,
                    .playerNext,
                    .playerMute,
                    .playerPlaybackOverlay,
                    .playerRepeat,
                    .playerCopyScreenshot,
                    .playerSubtitlesMenu,
                    .playerSpeedMenu,
                    .playerMoreMenu,
                    .playerFullscreen,
                ])
            }
            return targets

        case .playbackOverlay:
            guard let session = playback.subtitleFocusSession,
                  session.state != .closed
            else {
                return []
            }
            var targets: [PlaybackAccessibilityTarget] = [.overlayReturn]
            for module in session.availableModules {
                targets.append(.overlayTab(module))
            }
            targets.append(contentsOf: [
                .overlayCommandPanel,
                .overlayTask,
                .overlaySettings,
            ])

            if session.selectedModule == .current {
                if session.currentSnapshot != nil {
                    targets.append(contentsOf: PlaybackCueFooterAction.cueActionIDs.map {
                        .overlayFooterAction($0)
                    })
                }
            } else if session.selectedModule == .collage {
                if session.collageSnapshot != nil {
                    targets.append(contentsOf: PlaybackCueFooterAction.collageActionIDs.map {
                        .overlayFooterAction($0)
                    })
                }
            } else if session.selectedModule == .playlist {
                if let libraryStore = session.libraryStore {
                    if let detail = libraryStore.detail, !detail.videos.isEmpty {
                        for video in detail.videos {
                            targets.append(.overlayVideoCard(video.id))
                            targets.append(.overlayVideoCardActionButton(video.id))
                        }
                    }
                    targets.append(.overlayFooterAction(.play))
                } else if session.playlistWindow != nil {
                    targets.append(contentsOf: PlaybackCueFooterAction.cueActionIDs.map {
                        .overlayFooterAction($0)
                    })
                }
            }
            return targets

        case .commandPanel(let page):
            guard let presentation = playback.commandPanelPresentation else {
                return []
            }
            var targets: [PlaybackAccessibilityTarget] = []
            switch page {
            case .root:
                targets.append(.commandPanelSearchField)
                if !presentation.query.isEmpty {
                    targets.append(.commandPanelSearchClearButton)
                }
                let itemCount = playbackCommandPanelItemCount(for: .root)
                for ordinal in 0..<itemCount {
                    targets.append(.commandPanelRootOption(ordinal))
                }
                targets.append(.commandPanelFooterAction(.close))
                targets.append(.commandPanelFooterAction(.open))

            case .recentVideos:
                targets.append(.commandPanelBackButton)
                if showsPlaybackCommandPanelNoFolderRecentVideosOnboarding {
                    targets.append(.commandPanelGoToFileButton)
                } else {
                    for item in playbackCommandPanelRecentVideos {
                        targets.append(.commandPanelRecentCard(item.id))
                        targets.append(.commandPanelRecentCardActionButton(item.id))
                    }
                }
                targets.append(.commandPanelFooterAction(.open))

            case .recentExcerpts:
                targets.append(.commandPanelBackButton)
                if showsPlaybackCommandPanelNoFolderRecentExcerptsOnboarding {
                    targets.append(.commandPanelGoToFileButton)
                } else {
                    for summary in playbackCommandPanelRecentExcerpts {
                        let cardID = String(summary.id)
                        targets.append(.commandPanelRecentCard(cardID))
                        targets.append(.commandPanelRecentCardActionButton(cardID))
                    }
                }
                targets.append(.commandPanelFooterAction(.open))

            case .searchResults:
                targets.append(contentsOf: [
                    .commandPanelBackButton,
                    .commandPanelFilterButton,
                    .commandPanelSortButton,
                ])
                targets.append(contentsOf: PlaybackCueFooterAction.cueActionIDs.map {
                    .commandPanelFooterAction($0)
                })
            }
            return targets
        }
    }

    func clearPlaybackAccessibilityFocus(keepTextInputFocus: Bool = true) {
        if case .playback = workbenchAccessibility.mainFocus {
            _ = workbenchAccessibility.clearMainFocus(keepTextInputFocus: keepTextInputFocus)
        } else if !keepTextInputFocus,
                  let field = workbenchAccessibility.activeCommandPanelSearchTextField,
                  field.isCurrentlyFocused
        {
            _ = field.window?.makeFirstResponder(nil)
        }
        playback.chromeVisibility.setAccessibilityFocused(false)
    }

    func applyPlaybackAccessibilityFocus(
        _ target: PlaybackAccessibilityTarget?,
        surface: PlaybackAccessibilitySurface
    ) {
        guard let target else {
            clearPlaybackAccessibilityFocus()
            return
        }
        workbenchAccessibility.setMainFocus(.playback(surface: surface, target: target))

        if let cardID = target.overlayVideoCardID {
            _ = playback.subtitleFocusSession?.libraryStore?.selectFromAccessibility(cardID)
        } else if let ordinal = target.commandPanelRootOptionOrdinal {
            PointerHoverScrollState.shared.noteSelectionMovedByKeyboardOrController()
            selectPlaybackCommandPanelItem(at: ordinal)
        } else if let cardID = target.commandPanelRecentCardID {
            selectPlaybackCommandPanelRecentCardFromAccessibility(cardID)
        }
    }

    func reconcilePlaybackAccessibilityFocus() {
        guard case .playback(let focusedSurface, _) = workbenchAccessibility.mainFocus else {
            if playback.chromeVisibility.isAccessibilityFocused {
                playback.chromeVisibility.setAccessibilityFocused(false)
            }
            return
        }

        let hasOpenPlaybackMenu = interfaceLayers.hasUncoveredOpenMenu
            || playback.isSpeedMenuOpen
            || playback.subtitleMenu != nil
            || playback.moreMenu != nil
            || playback.excerptDestinationMenu != nil
        if hasOpenPlaybackMenu {
            clearPlaybackAccessibilityFocus(keepTextInputFocus: true)
            return
        }

        guard let surface = activePlaybackAccessibilitySurface(),
              surface == focusedSurface
        else {
            clearPlaybackAccessibilityFocus(keepTextInputFocus: true)
            return
        }

        let targets = currentPlaybackAccessibilityTargets()
        workbenchAccessibility.reconcileMainFocus(
            matching: {
                if case .playback(_, let target) = $0 { return target }
                return nil
            },
            validTargets: targets,
            keepTextInputFocus: true
        )
    }

    @discardableResult
    func movePlaybackAccessibilityFocus(forward: Bool) -> Bool {
        reconcilePlaybackAccessibilityFocus()
        guard let surface = activePlaybackAccessibilitySurface() else {
            return false
        }
        let targets = currentPlaybackAccessibilityTargets()
        let currentTarget: PlaybackAccessibilityTarget? = {
            if case .playback(let activeSurface, let target) = workbenchAccessibility.mainFocus,
               activeSurface == surface {
                return target
            }
            return nil
        }()
        guard let nextTarget = WorkbenchAccessibilityCoordinator.nextCyclicTarget(
            in: targets,
            current: currentTarget,
            forward: forward
        ) else {
            clearPlaybackAccessibilityFocus()
            return true
        }
        applyPlaybackAccessibilityFocus(nextTarget, surface: surface)
        return true
    }

    @discardableResult
    func movePlaybackOverlayVideoCardSelection(
        _ direction: PlaybackMediaSelectionDirection
    ) -> Bool {
        guard let session = playback.subtitleFocusSession,
              session.selectedModule == .playlist,
              let libraryStore = session.libraryStore
        else {
            return false
        }
        _ = session.requestMediaSelectionNavigation(direction)
        if let selectedID = libraryStore.selection.selectedItemID {
            applyPlaybackAccessibilityFocus(
                .overlayVideoCard(selectedID),
                surface: .playbackOverlay
            )
        }
        return true
    }

    @discardableResult
    func moveCommandPanelRootSelectionFromAccessibility(_ offset: Int) -> Bool {
        guard playback.commandPanelPresentation?.page == .root else {
            return false
        }
        _ = movePlaybackCommandPanelSelection(offset)
        if let ordinal = playback.commandPanelPresentation?.selectedOrdinal {
            applyPlaybackAccessibilityFocus(
                .commandPanelRootOption(ordinal),
                surface: .commandPanel(.root)
            )
        }
        return true
    }

    @discardableResult
    func moveCommandPanelRecentCardSelectionFromAccessibility(
        _ direction: PlaybackMediaSelectionDirection
    ) -> Bool {
        guard let page = playback.commandPanelPresentation?.page,
              page.showsRecentCardGrid
        else {
            return false
        }
        _ = movePlaybackCommandPanelRecentCardSelection(direction)
        if let ordinal = playback.commandPanelPresentation?.selectedOrdinal {
            let itemIDs = playbackCommandPanelRecentCardItemIDs(for: page)
            if itemIDs.indices.contains(ordinal) {
                applyPlaybackAccessibilityFocus(
                    .commandPanelRecentCard(itemIDs[ordinal]),
                    surface: .commandPanel(page)
                )
            }
        }
        return true
    }

    func selectPlaybackCommandPanelRecentCardFromAccessibility(_ cardID: String) {
        guard var presentation = playback.commandPanelPresentation,
              presentation.page.showsRecentCardGrid
        else {
            return
        }
        let itemIDs = playbackCommandPanelRecentCardItemIDs(for: presentation.page)
        guard let ordinal = itemIDs.firstIndex(of: cardID) else {
            return
        }
        PointerHoverScrollState.shared.noteSelectionMovedByKeyboardOrController()
        guard presentation.selectedOrdinal != ordinal else {
            return
        }
        presentation.selectedOrdinal = ordinal
        playback.noteCommandPanelRecentCardSelectionMoved()
        playback.presentCommandPanel(presentation)
    }

    @discardableResult
    func activatePlaybackAccessibilityTarget(_ target: PlaybackAccessibilityTarget) -> Bool {
        switch target {
        case .playerReturn:
            workbenchLayout.clearSearchFocus()
            stopPlayback()
            reconcilePlaybackAccessibilityFocus()
            return true

        case .overlayReturn:
            _ = dismissPlaybackSubtitleFocusFromUser()
            reconcilePlaybackAccessibilityFocus()
            return true

        case .playerCommandPanel, .overlayCommandPanel:
            _ = presentPlaybackCommandPanel()
            reconcilePlaybackAccessibilityFocus()
            return true

        case .playerTask, .overlayTask:
            tasks.openPanel()
            reconcilePlaybackAccessibilityFocus()
            return true

        case .playerSettings, .overlaySettings:
            performUserInitiatedAppCommand {
                NotificationCenter.default.post(name: .cueSeekerShowSettings, object: nil)
            }
            return true

        case .playerAutoPause:
            guard playback.chromeSnapshot.isCueQueuePlayback || isCueQueuePlaybackActive else { return true }
            settings.autoPauseAfterCueFinishesEnabled.toggle()
            return true

        case .playerAutoSwitch:
            guard playback.chromeSnapshot.isCueQueuePlayback || isCueQueuePlaybackActive,
                  settings.autoPauseAfterCueFinishesEnabled
            else {
                return true
            }
            settings.autoSwitchToNextCuesInPlaylistEnabled.toggle()
            return true

        case .playerAutoSwitchGapDecrease:
            guard playback.chromeSnapshot.isCueQueuePlayback || isCueQueuePlaybackActive,
                  settings.autoPauseAfterCueFinishesEnabled,
                  settings.autoSwitchToNextCuesInPlaylistEnabled,
                  settings.canDecreaseAutoSwitchCueSequenceGap
            else {
                return true
            }
            settings.decreaseAutoSwitchCueSequenceGapMilliseconds()
            return true

        case .playerAutoSwitchGapIncrease:
            guard playback.chromeSnapshot.isCueQueuePlayback || isCueQueuePlaybackActive,
                  settings.autoPauseAfterCueFinishesEnabled,
                  settings.autoSwitchToNextCuesInPlaylistEnabled,
                  settings.canIncreaseAutoSwitchCueSequenceGap
            else {
                return true
            }
            settings.increaseAutoSwitchCueSequenceGapMilliseconds()
            return true

        case .playerPlayPause:
            togglePlaybackFromUser()
            return true

        case .playerPrevious:
            guard playback.chromeSnapshot.canGoPrevious || canGoPrevious else { return true }
            goPrevious()
            return true

        case .playerNext:
            guard playback.chromeSnapshot.canGoNext || canGoNext else { return true }
            goNext()
            return true

        case .playerMute:
            playback.playbackViewModel?.toggleMute()
            return true

        case .playerPlaybackOverlay:
            _ = openPlaybackSubtitleFocusFromUser()
            reconcilePlaybackAccessibilityFocus()
            return true

        case .playerRepeat:
            _ = repeatCurrentPlaylistCue()
            return true

        case .playerCopyScreenshot:
            playback.playbackViewModel?.copyCurrentFrameScreenshot()
            return true

        case .playerSubtitlesMenu:
            togglePlaybackSubtitleMenu()
            reconcilePlaybackAccessibilityFocus()
            return true

        case .playerSpeedMenu:
            if playback.isSpeedMenuOpen {
                playback.closeSpeedMenu()
            } else if playback.playbackViewModel != nil {
                playback.openSpeedMenu()
            }
            reconcilePlaybackAccessibilityFocus()
            return true

        case .playerMoreMenu:
            togglePlaybackMoreMenu()
            reconcilePlaybackAccessibilityFocus()
            return true

        case .playerFullscreen:
            let isDisabled = !(playback.chromeSnapshot.hasPlaybackSelection || hasPlaybackSelection)
                || workbenchLayout.isVideoSizeTransitionInProgress
                || playbackFullscreenManager.isTransitioning
            guard !isDisabled else { return true }
            togglePlaybackFullscreenFromUser()
            return true

        case .overlayTab(let module):
            guard let session = playback.subtitleFocusSession else { return false }
            if session.selectedModule != module {
                _ = session.selectModule(module)
            }
            reconcilePlaybackAccessibilityFocus()
            return true

        case .overlayVideoCard(let id):
            guard let session = playback.subtitleFocusSession,
                  let libraryStore = session.libraryStore
            else {
                return false
            }
            _ = libraryStore.selectFromAccessibility(id)
            if let video = libraryStore.primaryActionVideo(itemID: id) {
                _ = openPlaybackLibraryEpisodeFromOverlay(video)
            }
            reconcilePlaybackAccessibilityFocus()
            return true

        case .overlayVideoCardActionButton(let id):
            _ = playback.subtitleFocusSession?.libraryStore?.selectFromAccessibility(id)
            let opened = workbenchAccessibility.activateCardAction(scope: .playbackOverlayCard, id: id)
            reconcilePlaybackAccessibilityFocus()
            return opened

        case .overlayFooterAction(let actionID):
            guard let session = playback.subtitleFocusSession else { return false }
            if actionID == .play, session.selectedModule == .playlist, session.libraryStore != nil {
                _ = requestPlaybackLibraryPrimaryAction()
                reconcilePlaybackAccessibilityFocus()
                return true
            }
            if let subtitleAction = actionID.subtitleFocusAction {
                _ = requestPlaybackSubtitleFocusAction(subtitleAction)
                if actionID == .excerpt || actionID == .play {
                    reconcilePlaybackAccessibilityFocus()
                }
                return true
            }
            switch actionID {
            case .copyCollage:
                _ = session.copyCurrentCollage()
                return true
            case .exportCollage:
                _ = session.exportCurrentCollage()
                return true
            case .select:
                _ = session.toggleFocusedCollageCueSelection()
                return true
            default:
                return false
            }

        case .commandPanelSearchField:
            workbenchAccessibility.activeCommandPanelSearchTextField?.focusFromAccessibility()
            return true

        case .commandPanelSearchClearButton:
            guard let field = workbenchAccessibility.activeCommandPanelSearchTextField else {
                return false
            }
            field.clearTextAndFocus()
            reconcilePlaybackAccessibilityFocus()
            return true

        case .commandPanelRootOption(let ordinal):
            selectPlaybackCommandPanelItem(at: ordinal)
            _ = openSelectedPlaybackCommandPanelItem()
            reconcilePlaybackAccessibilityFocus()
            return true

        case .commandPanelBackButton:
            _ = returnPlaybackCommandPanelToRoot()
            reconcilePlaybackAccessibilityFocus()
            return true

        case .commandPanelFilterButton:
            if let openFilter = workbenchAccessibility.onOpenCommandPanelFilterDialog {
                openFilter()
            } else {
                openSearchFacetFilterDialog()
            }
            reconcilePlaybackAccessibilityFocus()
            return true

        case .commandPanelSortButton:
            guard let toggleSort = workbenchAccessibility.onToggleCommandPanelSortMenu else {
                return false
            }
            toggleSort()
            reconcilePlaybackAccessibilityFocus()
            return true

        case .commandPanelGoToFileButton:
            performUserInitiatedAppCommand {
                openFileFromPlaybackCommandPanel()
            }
            reconcilePlaybackAccessibilityFocus()
            return true

        case .commandPanelRecentCard(let id):
            selectPlaybackCommandPanelRecentCardFromAccessibility(id)
            _ = openSelectedPlaybackCommandPanelItem()
            reconcilePlaybackAccessibilityFocus()
            return true

        case .commandPanelRecentCardActionButton(let id):
            selectPlaybackCommandPanelRecentCardFromAccessibility(id)
            let opened = workbenchAccessibility.activateCardAction(scope: .commandPanelCard, id: id)
            reconcilePlaybackAccessibilityFocus()
            return opened

        case .commandPanelFooterAction(let actionID):
            switch actionID {
            case .close:
                _ = dismissPlaybackCommandPanelFromUser()
                reconcilePlaybackAccessibilityFocus()
                return true
            case .open:
                _ = openSelectedPlaybackCommandPanelItem()
                reconcilePlaybackAccessibilityFocus()
                return true
            default:
                guard let subtitleAction = actionID.subtitleFocusAction else {
                    return false
                }
                _ = requestPlaybackCommandPanelSearchAction(subtitleAction)
                if actionID == .excerpt || actionID == .play {
                    reconcilePlaybackAccessibilityFocus()
                }
                return true
            }
        }
    }
}
