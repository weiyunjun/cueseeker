import Testing
@testable import CueSeekerCore

@Suite
struct PlaybackControlStateMachineTests {

    // MARK: - Helpers & Invariant Checker

    private func makeReadyState(playing: Bool, generation: UInt = 1) -> PlaybackControlState {
        var state = PlaybackControlState()
        _ = state.beginOpenNewVideo(expectsPausedFirstFrame: !playing)
        state.bindPresentationGeneration(generation)
        _ = state.commitPresentation(generation: generation, enginePlaying: playing, isAtVideoEnd: false)
        return state
    }

    private func assertInvariants(
        _ state: PlaybackControlState,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        // 1. Engine run truth matches orthogonal conjunction exactly.
        #expect(
            state.shouldEngineRun
                == (state.mediaPhase == .ready && state.baseIntent == .playing && state.activeSuppressions.isEmpty),
            sourceLocation: sourceLocation
        )

        // 2. Non-runnable phases and active suppressions never report displayedIsPlaying or shouldEngineRun.
        switch state.mediaPhase {
        case .idle, .atEnd, .loadFailed:
            #expect(!state.displayedIsPlaying, sourceLocation: sourceLocation)
            #expect(!state.shouldEngineRun, sourceLocation: sourceLocation)
        case .openingNewVideo, .seekingInVideo, .ready:
            if !state.activeSuppressions.isEmpty {
                #expect(!state.displayedIsPlaying, sourceLocation: sourceLocation)
                #expect(!state.shouldEngineRun, sourceLocation: sourceLocation)
                #expect(state.shouldPauseAfterFirstFrame, sourceLocation: sourceLocation)
            } else {
                #expect(state.displayedIsPlaying == (state.baseIntent == .playing), sourceLocation: sourceLocation)
            }
        }

        // 3. No dangling pendingAutoAdvanceNextVideo once suppressions clear, and no playing intent in idle/loadFailed/unsuppressed atEnd.
        if state.activeSuppressions.isEmpty {
            #expect(state.baseIntent != .pendingAutoAdvanceNextVideo, sourceLocation: sourceLocation)
            if state.mediaPhase == .atEnd {
                #expect(state.baseIntent == .paused, sourceLocation: sourceLocation)
            }
        }
        if state.mediaPhase == .idle || state.mediaPhase == .loadFailed {
            #expect(state.baseIntent == .paused, sourceLocation: sourceLocation)
        }

        // 4. Load-failed isolation invariants.
        if state.mediaPhase == .loadFailed {
            #expect(state.isPlayerEmpty, sourceLocation: sourceLocation)
            #expect(!state.isOpeningNewVideo, sourceLocation: sourceLocation)
            #expect(!state.isPendingPresentation, sourceLocation: sourceLocation)
            #expect(!state.isTimelineScrubbing, sourceLocation: sourceLocation)
            #expect(state.cueAutoPauseBoundary == nil, sourceLocation: sourceLocation)
            #expect(state.cueAutoPauseState == .inactive, sourceLocation: sourceLocation)
            #expect(state.lockedAutoSwitchGapMilliseconds == nil, sourceLocation: sourceLocation)
        } else {
            #expect(!state.isPlayerEmpty, sourceLocation: sourceLocation)
        }

        // 5. No dangling Auto Switch gap state outside reached + paused + ready + unsuppressed.
        if state.lockedAutoSwitchGapMilliseconds != nil {
            #expect(state.cueAutoPauseState == .reached, sourceLocation: sourceLocation)
            #expect(state.baseIntent == .paused, sourceLocation: sourceLocation)
            #expect(state.mediaPhase == .ready, sourceLocation: sourceLocation)
            #expect(state.activeSuppressions.isEmpty, sourceLocation: sourceLocation)
            #expect(state.cueAutoPauseBoundary != nil, sourceLocation: sourceLocation)
        }

        // 6. Idle holds no suppressions or active gap timer.
        if state.mediaPhase == .idle {
            #expect(state.activeSuppressions.isEmpty, sourceLocation: sourceLocation)
            #expect(state.lockedAutoSwitchGapMilliseconds == nil, sourceLocation: sourceLocation)
        }

        // 7. Derived modal dismiss flags agree with suppression set and baseIntent.
        for layer: PlaybackSuppressionSource in [.commandPanel, .playbackOverlay] {
            #expect(
                state.resumesPlaybackOnDismiss(of: layer)
                    == (state.activeSuppressions == [layer]
                        && state.mediaPhase != .idle
                        && state.mediaPhase != .loadFailed
                        && state.baseIntent != .paused),
                sourceLocation: sourceLocation
            )
        }
    }

    // MARK: - 1. Open vs Seek Play/Pause Gating & Generation Rejection

    @Test
    func openingNewVideoIgnoresPlayPauseWhileSeekingInVideoFlipsIntentAndReconcilesOnCommit() {
        let midVideoContext = PlaybackControlContext(
            isVideoPlaylist: true, hasNextVideo: true, autoPlayNextVideoEnabled: true,
            currentTimeSeconds: 30, durationSeconds: 120
        )

        var state = PlaybackControlState()
        _ = state.beginOpenNewVideo(expectsPausedFirstFrame: false)
        state.bindPresentationGeneration(10)
        #expect(state.isOpeningNewVideo)
        #expect(state.displayedIsPlaying)
        #expect(!state.shouldEngineRun)

        // Play/pause toggle during openingNewVideo is strictly ignored.
        #expect(state.togglePlayPause(context: midVideoContext, showsFeedback: true).isEmpty)
        #expect(state.baseIntent == .playing)
        #expect(state.isOpeningNewVideo)

        // Stale generation commit does nothing.
        #expect(state.commitPresentation(generation: 9, enginePlaying: false, isAtVideoEnd: false).isEmpty)
        #expect(state.isOpeningNewVideo)

        // Matching commit enters ready + running.
        #expect(state.commitPresentation(generation: 10, enginePlaying: true, isAtVideoEnd: false).isEmpty)
        #expect(state.mediaPhase == .ready)
        #expect(state.shouldEngineRun)

        // In-video seek allows flipping intent before commit; commit reconciles engine state.
        _ = state.beginSeekInVideo()
        state.bindPresentationGeneration(11)
        #expect(state.mediaPhase.isSeekingInVideo)
        #expect(!state.isOpeningNewVideo)
        #expect(state.displayedIsPlaying)

        let pauseDuringSeek = state.togglePlayPause(context: midVideoContext, showsFeedback: true)
        #expect(state.baseIntent == .paused)
        #expect(!state.displayedIsPlaying)
        #expect(pauseDuringSeek.contains(.showPlayPauseFeedback(isPlaying: false)))
        #expect(!pauseDuringSeek.contains(.setEnginePaused(true)))

        // Engine commits with playing=true, but state machine enforces paused intent.
        #expect(state.commitPresentation(generation: 11, enginePlaying: true, isAtVideoEnd: false) == [.setEnginePaused(true)])
        #expect(state.mediaPhase == .ready)
        #expect(!state.shouldEngineRun)

        // Opposite case: paused seek flipped to playing mid-seek starts engine on commit.
        _ = state.beginSeekInVideo()
        state.bindPresentationGeneration(12)
        let playDuringSeek = state.togglePlayPause(context: midVideoContext, showsFeedback: true)
        #expect(state.baseIntent == .playing)
        #expect(state.displayedIsPlaying)
        #expect(playDuringSeek.contains(.showPlayPauseFeedback(isPlaying: true)))

        #expect(state.commitPresentation(generation: 12, enginePlaying: false, isAtVideoEnd: false) == [.setEnginePaused(false)])
        #expect(state.shouldEngineRun)
        assertInvariants(state)
    }

    // MARK: - 2. Cross-Mode × Settings End-of-Video Completion vs Resume Matrix

    @Test
    func naturalFinishAndResumeAtEndMatrixCoversAllModesAndAutoPlaySettings() {
        struct CaseSpec {
            let isVideoPlaylist, hasNextVideo, isCueQueue, hasNextCue, autoPlayNextVideo: Bool
            let expectAutoAdvanceOnFinish, expectAdvanceOnResumeAtEnd, expectRestartOnResumeAtEnd: Bool
        }

        let matrix: [CaseSpec] = [
            CaseSpec(isVideoPlaylist: true, hasNextVideo: true, isCueQueue: false, hasNextCue: false, autoPlayNextVideo: true,
                     expectAutoAdvanceOnFinish: true, expectAdvanceOnResumeAtEnd: true, expectRestartOnResumeAtEnd: false),
            CaseSpec(isVideoPlaylist: true, hasNextVideo: false, isCueQueue: false, hasNextCue: false, autoPlayNextVideo: true,
                     expectAutoAdvanceOnFinish: false, expectAdvanceOnResumeAtEnd: false, expectRestartOnResumeAtEnd: true),
            CaseSpec(isVideoPlaylist: true, hasNextVideo: true, isCueQueue: false, hasNextCue: false, autoPlayNextVideo: false,
                     expectAutoAdvanceOnFinish: false, expectAdvanceOnResumeAtEnd: false, expectRestartOnResumeAtEnd: false),
            CaseSpec(isVideoPlaylist: true, hasNextVideo: false, isCueQueue: false, hasNextCue: false, autoPlayNextVideo: false,
                     expectAutoAdvanceOnFinish: false, expectAdvanceOnResumeAtEnd: false, expectRestartOnResumeAtEnd: false),
            CaseSpec(isVideoPlaylist: false, hasNextVideo: false, isCueQueue: true, hasNextCue: true, autoPlayNextVideo: true,
                     expectAutoAdvanceOnFinish: false, expectAdvanceOnResumeAtEnd: false, expectRestartOnResumeAtEnd: false),
            CaseSpec(isVideoPlaylist: false, hasNextVideo: false, isCueQueue: true, hasNextCue: false, autoPlayNextVideo: true,
                     expectAutoAdvanceOnFinish: false, expectAdvanceOnResumeAtEnd: false, expectRestartOnResumeAtEnd: false),
        ]

        for spec in matrix {
            let endContext = PlaybackControlContext(
                isVideoPlaylist: spec.isVideoPlaylist, hasNextVideo: spec.hasNextVideo,
                isCueQueue: spec.isCueQueue, hasNextCue: spec.hasNextCue,
                autoPlayNextVideoEnabled: spec.autoPlayNextVideo,
                currentTimeSeconds: 120, durationSeconds: 120
            )

            // (a) Natural EOF while playing unblocked.
            var playingState = makeReadyState(playing: true)
            let finishEffects = playingState.finishNaturalPlayback(context: endContext)
            #expect(playingState.mediaPhase == .atEnd)
            #expect(finishEffects.contains(.persistNaturalVideoCompletion(preservesPendingPresentation: false)))
            #expect(finishEffects.contains(.advanceToNextVideo) == spec.expectAutoAdvanceOnFinish)
            #expect(playingState.baseIntent == .paused)
            assertInvariants(playingState)

            // (b) Paused seek to end -> natural EOF clears pending without advancing.
            var pausedSeekState = makeReadyState(playing: false)
            _ = pausedSeekState.beginSeekInVideo()
            pausedSeekState.bindPresentationGeneration(2)
            let pausedFinishEffects = pausedSeekState.finishNaturalPlayback(context: endContext)
            #expect(pausedSeekState.mediaPhase == .atEnd)
            #expect(pausedSeekState.baseIntent == .paused)
            #expect(!pausedFinishEffects.contains(.advanceToNextVideo))
            #expect(!pausedFinishEffects.contains(.persistNaturalVideoCompletion(preservesPendingPresentation: false)))
            assertInvariants(pausedSeekState)

            // (c) Explicit user Play/Pause toggle from paused-at-end state.
            let resumeEffects = pausedSeekState.togglePlayPause(context: endContext, showsFeedback: true)
            #expect(resumeEffects.contains(.advanceToNextVideo) == spec.expectAdvanceOnResumeAtEnd)
            #expect(resumeEffects.contains(.restartFromBeginning) == spec.expectRestartOnResumeAtEnd)
            #expect(resumeEffects.contains(.showPlayPauseFeedback(isPlaying: true)) == spec.expectRestartOnResumeAtEnd)
            if !spec.expectAdvanceOnResumeAtEnd && !spec.expectRestartOnResumeAtEnd {
                #expect(pausedSeekState.mediaPhase == .atEnd)
                #expect(pausedSeekState.baseIntent == .paused)
            }
            assertInvariants(pausedSeekState)
        }
    }

    // MARK: - 3. Hold-Freeze at End -> Command Panel / Playback Overlay Handoff

    @Test
    func holdFreezeAtEndToModalLayerDistinguishesNonLastAutoAdvanceFromLastEpisodePause() {
        let nonLastEndOn = PlaybackControlContext(
            isVideoPlaylist: true, hasNextVideo: true, autoPlayNextVideoEnabled: true,
            currentTimeSeconds: 120, durationSeconds: 120
        )
        let lastEndOn = PlaybackControlContext(
            isVideoPlaylist: true, hasNextVideo: false, autoPlayNextVideoEnabled: true,
            currentTimeSeconds: 120, durationSeconds: 120
        )
        let nonLastEndOff = PlaybackControlContext(
            isVideoPlaylist: true, hasNextVideo: true, autoPlayNextVideoEnabled: false,
            currentTimeSeconds: 120, durationSeconds: 120
        )

        // (1) Non-last + Auto Play ON: hold -> reach end -> open Command Panel -> release key -> dismiss -> advances!
        var state = makeReadyState(playing: true)
        let holdEffects = state.beginHoldFreeze(.holdKeyboard)
        #expect(holdEffects.contains(.setEnginePaused(true)))
        #expect(holdEffects.contains(.setFeedbackAutoHideSuspended(true)))

        let openPanelEffects = state.openModalLayer(.commandPanel, context: nonLastEndOn)
        #expect(openPanelEffects.contains(.setFeedbackAutoHideSuspended(false)))
        #expect(openPanelEffects.contains(.persistNaturalVideoCompletion(preservesPendingPresentation: true)))
        #expect(state.baseIntent == .pendingAutoAdvanceNextVideo)
        #expect(state.activeSuppressions == [.commandPanel])
        #expect(state.resumesPlaybackOnDismiss(of: .commandPanel))
        assertInvariants(state)

        // Releasing keyboard while panel is open is a no-op because keyboard hold was already transferred.
        #expect(state.endHoldFreeze(matching: { $0 == .holdKeyboard }, context: nonLastEndOn).isEmpty)

        // Dismissing Command Panel triggers auto-advance to next video.
        #expect(state.dismissModalLayer(.commandPanel, settlesPlayback: true, context: nonLastEndOn) == [.clearFeedback, .advanceToNextVideo])
        #expect(state.activeSuppressions.isEmpty)
        assertInvariants(state)

        // (2) Non-last + Auto Play ON with stacked Overlay -> Command Panel: only final dismiss advances.
        var stacked = makeReadyState(playing: true)
        _ = stacked.beginHoldFreeze(.holdKeyboard)
        _ = stacked.openModalLayer(.playbackOverlay, context: nonLastEndOn)
        #expect(stacked.baseIntent == .pendingAutoAdvanceNextVideo)
        #expect(stacked.resumesPlaybackOnDismiss(of: .playbackOverlay))

        _ = stacked.openModalLayer(.commandPanel, context: nonLastEndOn)
        #expect(stacked.activeSuppressions == [.playbackOverlay, .commandPanel])
        #expect(!stacked.resumesPlaybackOnDismiss(of: .commandPanel))

        #expect(stacked.dismissModalLayer(.commandPanel, settlesPlayback: true, context: nonLastEndOn).isEmpty)
        #expect(stacked.baseIntent == .pendingAutoAdvanceNextVideo)

        #expect(stacked.dismissModalLayer(.playbackOverlay, settlesPlayback: true, context: nonLastEndOn) == [.clearFeedback, .advanceToNextVideo])
        assertInvariants(stacked)

        // (3) Last episode + Auto Play ON: hold -> reach end -> open Command Panel -> dismiss stays paused (NO restart!),
        //     then Space restarts from 00:00.
        var lastEpisode = makeReadyState(playing: true)
        _ = lastEpisode.beginHoldFreeze(.holdKeyboard)
        _ = lastEpisode.openModalLayer(.commandPanel, context: lastEndOn)
        #expect(lastEpisode.baseIntent == .paused)
        #expect(!lastEpisode.resumesPlaybackOnDismiss(of: .commandPanel))

        #expect(lastEpisode.dismissModalLayer(.commandPanel, settlesPlayback: true, context: lastEndOn).isEmpty)
        #expect(lastEpisode.mediaPhase == .atEnd)
        #expect(lastEpisode.baseIntent == .paused)
        #expect(!lastEpisode.shouldEngineRun)

        let explicitSpace = lastEpisode.togglePlayPause(context: lastEndOn, showsFeedback: true)
        #expect(explicitSpace.contains(.restartFromBeginning))
        #expect(explicitSpace.contains(.showPlayPauseFeedback(isPlaying: true)))
        assertInvariants(lastEpisode)

        // (4) Auto Play OFF: hold -> reach end -> open Overlay -> dismiss stays paused; Space also stays paused.
        var disabledAutoPlay = makeReadyState(playing: true)
        _ = disabledAutoPlay.beginHoldFreeze(.holdKeyboard)
        _ = disabledAutoPlay.openModalLayer(.playbackOverlay, context: nonLastEndOff)
        #expect(disabledAutoPlay.baseIntent == .paused)
        #expect(disabledAutoPlay.dismissModalLayer(.playbackOverlay, settlesPlayback: true, context: nonLastEndOff).isEmpty)
        let spaceOff = disabledAutoPlay.togglePlayPause(context: nonLastEndOff, showsFeedback: true)
        #expect(!spaceOff.contains(.restartFromBeginning))
        #expect(!spaceOff.contains(.advanceToNextVideo))
        #expect(disabledAutoPlay.baseIntent == .paused)
        assertInvariants(disabledAutoPlay)
    }

    // MARK: - 4. Multi-Suppression Stacking & Arbitrary Release Orders

    @Test
    func multiHoldInputsAndNestedOverlaysSettleOnlyWhenAllSuppressionsClear() {
        let midContext = PlaybackControlContext(
            isVideoPlaylist: true, hasNextVideo: true, autoPlayNextVideoEnabled: true,
            currentTimeSeconds: 45, durationSeconds: 120
        )

        var state = makeReadyState(playing: true)
        let firstHold = state.beginHoldFreeze(.holdKeyboard)
        #expect(firstHold.contains(.setEnginePaused(true)))
        #expect(firstHold.contains(.setFeedbackAutoHideSuspended(true)))
        #expect(state.beginHoldFreeze(.holdController(.directionalPadRight)).isEmpty)
        #expect(state.beginHoldFreeze(.holdController(.leftThumbstickRight)).isEmpty)
        #expect(state.beginHoldFreeze(.holdController(.rightTrigger)).isEmpty)
        #expect(state.activeSuppressions.count == 4)

        // Release keyboard first -> still frozen by controllers.
        #expect(state.endHoldFreeze(matching: { $0 == .holdKeyboard }, context: midContext).isEmpty)
        #expect(state.isHoldFreezeActive)
        #expect(!state.shouldEngineRun)

        // Release one controller input -> still frozen by remaining two.
        #expect(state.endHoldFreeze(matching: { $0 == .holdController(.directionalPadRight) }, context: midContext).isEmpty)
        #expect(state.isHoldFreezeActive)

        // Controller disconnect clears all remaining controller holds and resumes once.
        let disconnect = state.endHoldFreeze(matching: \.isControllerHold, context: midContext)
        #expect(disconnect.contains(.setFeedbackAutoHideSuspended(false)))
        #expect(disconnect.contains(.setEnginePaused(false)))
        #expect(state.shouldEngineRun)
        assertInvariants(state)

        // Paused before A/D hold: switching item sets baseIntent = .playing while remaining frozen until release.
        var pausedSwitch = makeReadyState(playing: false)
        _ = pausedSwitch.beginHoldFreeze(.holdKeyboard)
        #expect(pausedSwitch.baseIntent == .paused)
        pausedSwitch.markHoldFreezeSwitchedItem()
        #expect(pausedSwitch.baseIntent == .playing)
        #expect(!pausedSwitch.shouldEngineRun)
        #expect(!pausedSwitch.displayedIsPlaying)
        let releaseSwitched = pausedSwitch.endHoldFreeze(context: midContext)
        #expect(releaseSwitched.contains(.setEnginePaused(false)))
        #expect(pausedSwitch.shouldEngineRun)
        assertInvariants(pausedSwitch)

        // Paused before A/D hold at list boundary (no switch): releasing stays paused.
        var pausedBoundary = makeReadyState(playing: false)
        _ = pausedBoundary.beginHoldFreeze(.holdKeyboard)
        #expect(pausedBoundary.endHoldFreeze(context: midContext) == [.setFeedbackAutoHideSuspended(false)])
        #expect(!pausedBoundary.shouldEngineRun)
        assertInvariants(pausedBoundary)

        // Play/pause during hold-freeze immediately exits hold-freeze and resumes playing.
        var toggleDuringHold = makeReadyState(playing: true)
        _ = toggleDuringHold.beginHoldFreeze(.holdKeyboard)
        let toggleOut = toggleDuringHold.togglePlayPause(context: midContext, showsFeedback: true)
        #expect(!toggleDuringHold.isHoldFreezeActive)
        #expect(toggleOut.contains(.setFeedbackAutoHideSuspended(false)))
        #expect(toggleOut.contains(.setEnginePaused(false)))
        #expect(toggleOut.contains(.showPlayPauseFeedback(isPlaying: true)))
        #expect(toggleDuringHold.shouldEngineRun)
        assertInvariants(toggleDuringHold)

        // Dismissing Command Panel for replacement action does NOT resume old video.
        var actionDismiss = makeReadyState(playing: true)
        _ = actionDismiss.openModalLayer(.commandPanel, context: midContext)
        #expect(actionDismiss.dismissModalLayer(.commandPanel, settlesPlayback: false, context: midContext).isEmpty)
        assertInvariants(actionDismiss)
    }

    // MARK: - 5. Timeline Scrubbing Across Modes & Video End

    @Test
    func timelineScrubbingPreservesBaseIntentAndAppliesCompletionRulesAtEnd() {
        let midContext = PlaybackControlContext(
            isVideoPlaylist: true, hasNextVideo: true, autoPlayNextVideoEnabled: true,
            currentTimeSeconds: 40, durationSeconds: 120
        )
        let endNonLastContext = PlaybackControlContext(
            isVideoPlaylist: true, hasNextVideo: true, autoPlayNextVideoEnabled: true,
            currentTimeSeconds: 120, durationSeconds: 120
        )
        let endLastContext = PlaybackControlContext(
            isVideoPlaylist: true, hasNextVideo: false, autoPlayNextVideoEnabled: true,
            currentTimeSeconds: 120, durationSeconds: 120
        )

        var state = makeReadyState(playing: true)
        let begin = state.beginTimelineScrubbing()
        #expect(begin.contains(.setEnginePaused(true)))
        #expect(state.isTimelineScrubbing)
        #expect(state.baseIntent == .playing)
        #expect(!state.displayedIsPlaying)

        _ = state.endTimelineScrubbing(targetIsAtVideoEnd: false, context: midContext)
        #expect(!state.isTimelineScrubbing)
        #expect(state.mediaPhase.isSeekingInVideo)
        #expect(!state.shouldPauseAfterFirstFrame)
        assertInvariants(state)

        // Playing -> scrub to end on non-last video with Auto Play ON -> advances immediately.
        var nonLastEnd = makeReadyState(playing: true)
        _ = nonLastEnd.beginTimelineScrubbing()
        let advanceEffects = nonLastEnd.endTimelineScrubbing(targetIsAtVideoEnd: true, context: endNonLastContext)
        #expect(advanceEffects.contains(.persistNaturalVideoCompletion(preservesPendingPresentation: true)))
        #expect(advanceEffects.contains(.advanceToNextVideo))
        assertInvariants(nonLastEnd)

        // Playing -> scrub to end on last video -> settles paused without restarting from 00:00.
        var lastEnd = makeReadyState(playing: true)
        _ = lastEnd.beginTimelineScrubbing()
        let lastEndEffects = lastEnd.endTimelineScrubbing(targetIsAtVideoEnd: true, context: endLastContext)
        #expect(lastEndEffects.contains(.persistNaturalVideoCompletion(preservesPendingPresentation: true)))
        #expect(!lastEndEffects.contains(.advanceToNextVideo))
        #expect(lastEnd.baseIntent == .paused)
        #expect(lastEnd.shouldPauseAfterFirstFrame)
        assertInvariants(lastEnd)

        // Playing -> begin scrub -> cancel scrub -> resumes playing.
        var cancelled = makeReadyState(playing: true)
        _ = cancelled.beginTimelineScrubbing()
        let cancelEffects = cancelled.cancelTimelineScrubbing(context: midContext)
        #expect(cancelEffects.contains(.setEnginePaused(false)))
        #expect(cancelled.shouldEngineRun)
        assertInvariants(cancelled)
    }

    // MARK: - 6. Cue Queue Auto Pause, Auto Switch & Live Setting Mutations

    @Test
    func cueQueueAutoPauseAutoSwitchAndGapRulesMatchSpecification() {
        let boundary = PlaybackAutoStopBoundary(startMilliseconds: 1_000, endMilliseconds: 2_499)
        let queueWithNext = PlaybackControlContext(
            isCueQueue: true, hasNextCue: true,
            autoPauseAfterCueFinishesEnabled: true, autoSwitchToNextCuesEnabled: true, autoSwitchGapMilliseconds: 1_500,
            currentTimeSeconds: 2.5, durationSeconds: 120
        )
        let singleCueDeepLink = PlaybackControlContext(
            isCueQueue: true, hasNextCue: false,
            autoPauseAfterCueFinishesEnabled: true, autoSwitchToNextCuesEnabled: true, autoSwitchGapMilliseconds: 0,
            currentTimeSeconds: 2.5, durationSeconds: 120
        )

        var state = makeReadyState(playing: true)
        _ = state.activateCueAutoStopBoundary(boundary, autoPauseEnabled: true)
        #expect(state.cueAutoPauseState == .armed)

        let reachEffects = state.handleCueAutoStopBoundaryReached(endMilliseconds: 2_499, context: queueWithNext)
        #expect(state.cueAutoPauseState == .reached)
        #expect(state.baseIntent == .paused)
        #expect(state.lockedAutoSwitchGapMilliseconds == 1_500)
        #expect(reachEffects.contains(.holdCueSubtitlePresentation(endMilliseconds: 2_499)))
        #expect(reachEffects.contains(.scheduleAutoSwitchTimer(lockedGapMilliseconds: 1_500)))
        assertInvariants(state)

        // Turning Auto Switch OFF immediately exits gap while remaining paused at cue end.
        #expect(state.cancelAutoSwitchGap() == [.cancelAutoSwitchTimer])
        #expect(state.lockedAutoSwitchGapMilliseconds == nil)
        #expect(state.cueAutoPauseState == .reached)
        #expect(state.baseIntent == .paused)
        assertInvariants(state)

        // (2) Re-arming via seek before boundary -> 0ms gap enters transient locked 0ms -> timer fires -> switches.
        _ = state.handleCueSeekCommitted(targetMilliseconds: 1_000, autoPauseEnabled: true)
        _ = state.resumeExplicit(context: queueWithNext)
        var zeroGapContext = queueWithNext
        zeroGapContext.autoSwitchGapMilliseconds = 0
        let zeroReach = state.handleCueAutoStopBoundaryReached(endMilliseconds: 2_499, context: zeroGapContext)
        #expect(state.lockedAutoSwitchGapMilliseconds == 0)
        #expect(zeroReach.contains(.scheduleAutoSwitchTimer(lockedGapMilliseconds: 0)))

        #expect(state.handleAutoSwitchTimerFired(lockedGapMilliseconds: 0, context: zeroGapContext) == [.advanceToNextCueAutoSwitch])
        #expect(state.lockedAutoSwitchGapMilliseconds == nil)
        #expect(state.cueAutoPauseState == .inactive)
        assertInvariants(state)

        // (3) Single-cue deep link (hasNextCue == false): pauses silently at boundary without entering gap.
        var deepLink = makeReadyState(playing: true)
        _ = deepLink.activateCueAutoStopBoundary(boundary, autoPauseEnabled: true)
        let deepLinkReach = deepLink.handleCueAutoStopBoundaryReached(endMilliseconds: 2_499, context: singleCueDeepLink)
        #expect(deepLink.cueAutoPauseState == .reached)
        #expect(deepLink.lockedAutoSwitchGapMilliseconds == nil)
        #expect(!deepLinkReach.contains(.scheduleAutoSwitchTimer(lockedGapMilliseconds: 0)))
        assertInvariants(deepLink)

        // (4) Crossing boundary while Auto Pause is OFF disarms permanently until seeking back before boundary.
        var disarmed = makeReadyState(playing: true)
        _ = disarmed.activateCueAutoStopBoundary(boundary, autoPauseEnabled: false)
        #expect(disarmed.cueAutoPauseState == .beforeBoundaryDisarmed)
        disarmed.handlePlaybackTimeAdvanced(currentMilliseconds: 2_500, autoPauseEnabled: false)
        #expect(disarmed.cueAutoPauseState == .inactive)
        _ = disarmed.handleAutoPauseSettingChanged(isEnabled: true, matchesActiveCuePosition: true, currentMilliseconds: 2_600)
        #expect(disarmed.cueAutoPauseState == .inactive)
        _ = disarmed.handleCueSeekCommitted(targetMilliseconds: 1_200, autoPauseEnabled: true)
        #expect(disarmed.cueAutoPauseState == .armed)
        assertInvariants(disarmed)
    }

    // MARK: - 7. Load-Failed & Stop Isolation

    @Test
    func loadFailedClearsPendingAndGapAndIgnoresAllMediaControls() {
        let context = PlaybackControlContext(
            isVideoPlaylist: true, hasNextVideo: true, autoPlayNextVideoEnabled: true,
            currentTimeSeconds: 60, durationSeconds: 120
        )

        var state = makeReadyState(playing: true)
        let boundary = PlaybackAutoStopBoundary(startMilliseconds: 1_000, endMilliseconds: 2_499)
        _ = state.activateCueAutoStopBoundary(boundary, autoPauseEnabled: true)
        _ = state.beginSeekInVideo(targetIntent: .playing)
        state.bindPresentationGeneration(55)

        let failEffects = state.resetPlayback(forLoadFailure: true)
        #expect(state.mediaPhase == .loadFailed)
        #expect(state.isPlayerEmpty)
        #expect(state.baseIntent == .paused)
        #expect(failEffects.contains(.resetPresentationForStoppedPlayback))
        assertInvariants(state)

        // All playback control attempts while loadFailed have zero playback side effects.
        #expect(state.togglePlayPause(context: context, showsFeedback: true).isEmpty)
        #expect(state.beginSeekInVideo(targetIntent: .playing).isEmpty)
        #expect(state.beginTimelineScrubbing().isEmpty)
        #expect(state.endTimelineScrubbing(targetIsAtVideoEnd: true, context: context).isEmpty)
        #expect(state.finishNaturalPlayback(context: context).isEmpty)
        #expect(state.commitPresentation(generation: 55, enginePlaying: true, isAtVideoEnd: false).isEmpty)
        #expect(state.resumeExplicit(context: context).isEmpty)
        #expect(state.mediaPhase == .loadFailed)
        #expect(state.baseIntent == .paused)

        // Database-backed modal overlays can still open and dismiss cleanly without resuming.
        _ = state.openModalLayer(.playbackOverlay, context: context)
        #expect(state.activeSuppressions.contains(.playbackOverlay))
        #expect(!state.resumesPlaybackOnDismiss(of: .playbackOverlay))
        #expect(state.dismissModalLayer(.playbackOverlay, settlesPlayback: true, context: context).isEmpty)
        #expect(state.mediaPhase == .loadFailed)
        assertInvariants(state)
    }

    // MARK: - 8. Seeded Deterministic Pseudo-Random Multi-Step Interleaved Sequence Verification

    @Test
    func deterministicPseudoRandomEventSequencesPreserveAllInvariants() {
        var rng = SeededPRNG(seed: 0xC0E5_EE4E_2026_1224)
        let controllerInputs = PlaybackHoldControllerInput.allCases
        let boundary = PlaybackAutoStopBoundary(startMilliseconds: 1_000, endMilliseconds: 2_499)

        for _ in 0..<400 {
            var state = PlaybackControlState()
            var nextGeneration: UInt = 1
            var context = randomContext(&rng, durationSeconds: 120)

            assertInvariants(state)

            for _ in 0..<60 {
                context.matchesActiveCuePosition = rng.nextBool(probabilityNumerator: 9, denominator: 10)
                let action = rng.nextInt(upperBound: 25)
                let previousState = state
                let effects: [PlaybackControlEffect]

                switch action {
                case 0:
                    context = randomContext(&rng, durationSeconds: 120)
                    context.currentTimeSeconds = Double(rng.nextInt(upperBound: 121))
                    effects = state.beginOpenNewVideo(expectsPausedFirstFrame: rng.nextBool())
                    if rng.nextBool(probabilityNumerator: 4, denominator: 5) {
                        state.bindPresentationGeneration(nextGeneration)
                        nextGeneration &+= 1
                    }
                case 1:
                    context.currentTimeSeconds = rng.nextBool(probabilityNumerator: 1, denominator: 4)
                        ? 120 : Double(rng.nextInt(upperBound: 120))
                    let intent: PlaybackBaseIntent? = switch rng.nextInt(upperBound: 3) {
                    case 0: nil
                    case 1: .playing
                    default: .paused
                    }
                    effects = state.beginSeekInVideo(targetIntent: intent)
                    if state.mediaPhase.isSeekingInVideo {
                        state.bindPresentationGeneration(nextGeneration)
                        nextGeneration &+= 1
                    }
                case 2:
                    let commitGen = (state.pendingGeneration != nil && rng.nextBool(probabilityNumerator: 3, denominator: 4))
                        ? state.pendingGeneration!
                        : (nextGeneration &+ UInt(rng.nextInt(upperBound: 3) + 1))
                    let expectedMatch = state.pendingGeneration == commitGen
                    effects = state.commitPresentation(
                        generation: commitGen,
                        enginePlaying: rng.nextBool(),
                        isAtVideoEnd: context.currentTimeSeconds >= 120
                    )
                    if !expectedMatch {
                        #expect(state == previousState)
                        #expect(effects.isEmpty)
                    }
                case 3:
                    state.cancelPendingPresentation()
                    effects = []
                case 4:
                    context.currentTimeSeconds = 120
                    effects = state.finishNaturalPlayback(context: context)
                case 5:
                    effects = state.resetPlayback(forLoadFailure: true)
                case 6:
                    effects = state.resetPlayback(forLoadFailure: false)
                case 7:
                    effects = state.togglePlayPause(context: context, showsFeedback: rng.nextBool())
                case 8:
                    effects = state.pauseExplicit()
                case 9:
                    effects = state.resumeExplicit(context: context)
                case 10:
                    effects = state.beginHoldFreeze(.holdKeyboard)
                case 11:
                    let input = controllerInputs[rng.nextInt(upperBound: controllerInputs.count)]
                    effects = state.beginHoldFreeze(.holdController(input))
                case 12:
                    state.markHoldFreezeSwitchedItem()
                    effects = []
                case 13:
                    switch rng.nextInt(upperBound: 4) {
                    case 0:
                        effects = state.endHoldFreeze(matching: { $0 == .holdKeyboard }, context: context)
                    case 1:
                        let input = controllerInputs[rng.nextInt(upperBound: controllerInputs.count)]
                        effects = state.endHoldFreeze(matching: { $0 == .holdController(input) }, context: context)
                    case 2:
                        effects = state.endHoldFreeze(matching: \.isControllerHold, context: context)
                    default:
                        effects = state.endHoldFreeze(context: context)
                    }
                case 14:
                    effects = state.cancelHoldFreeze()
                case 15:
                    effects = state.beginTimelineScrubbing()
                case 16:
                    let targetAtEnd = rng.nextBool(probabilityNumerator: 1, denominator: 3)
                    context.currentTimeSeconds = targetAtEnd ? 120 : Double(rng.nextInt(upperBound: 119))
                    effects = state.endTimelineScrubbing(targetIsAtVideoEnd: targetAtEnd, context: context)
                case 17:
                    effects = state.cancelTimelineScrubbing(context: context)
                case 18:
                    let layer: PlaybackSuppressionSource = rng.nextBool() ? .playbackOverlay : .commandPanel
                    effects = state.openModalLayer(layer, context: context)
                case 19:
                    let layer: PlaybackSuppressionSource = rng.nextBool() ? .playbackOverlay : .commandPanel
                    effects = state.dismissModalLayer(
                        layer, settlesPlayback: rng.nextBool(probabilityNumerator: 4, denominator: 5), context: context
                    )
                case 20:
                    effects = state.activateCueAutoStopBoundary(
                        rng.nextBool(probabilityNumerator: 4, denominator: 5) ? boundary : nil,
                        autoPauseEnabled: context.autoPauseAfterCueFinishesEnabled
                    )
                case 21:
                    let endMs = rng.nextBool(probabilityNumerator: 4, denominator: 5) ? boundary.endMilliseconds : 9_999
                    effects = state.handleCueAutoStopBoundaryReached(endMilliseconds: endMs, context: context)
                case 22:
                    let lockedMs = state.lockedAutoSwitchGapMilliseconds ?? context.autoSwitchGapMilliseconds
                    effects = state.handleAutoSwitchTimerFired(lockedGapMilliseconds: lockedMs, context: context)
                case 23:
                    let ms = rng.nextInt(upperBound: 4_000)
                    context.currentTimeSeconds = Double(ms) / 1_000.0
                    if rng.nextBool() {
                        state.handlePlaybackTimeAdvanced(
                            currentMilliseconds: ms,
                            autoPauseEnabled: context.autoPauseAfterCueFinishesEnabled
                        )
                        effects = []
                    } else {
                        effects = state.handleCueSeekCommitted(
                            targetMilliseconds: ms,
                            autoPauseEnabled: context.autoPauseAfterCueFinishesEnabled
                        )
                    }
                default:
                    switch rng.nextInt(upperBound: 4) {
                    case 0:
                        context.autoPlayNextVideoEnabled.toggle()
                        effects = []
                    case 1:
                        context.autoPauseAfterCueFinishesEnabled.toggle()
                        if !context.autoPauseAfterCueFinishesEnabled {
                            context.autoSwitchToNextCuesEnabled = false
                        }
                        effects = state.handleAutoPauseSettingChanged(
                            isEnabled: context.autoPauseAfterCueFinishesEnabled,
                            matchesActiveCuePosition: context.matchesActiveCuePosition,
                            currentMilliseconds: Int(context.currentTimeSeconds * 1_000)
                        )
                    case 2:
                        if context.autoPauseAfterCueFinishesEnabled {
                            context.autoSwitchToNextCuesEnabled.toggle()
                        }
                        effects = context.autoSwitchToNextCuesEnabled ? [] : state.cancelAutoSwitchGap()
                    default:
                        context.autoSwitchGapMilliseconds = [0, 250, 1_000, 5_000][rng.nextInt(upperBound: 4)]
                        effects = []
                    }
                }

                // In loadFailed, any event other than opening new media or stopping must emit zero playback-start effects.
                if previousState.mediaPhase == .loadFailed, action != 0, action != 6 {
                    #expect(!effects.contains(.setEnginePaused(false)))
                    #expect(!effects.contains(.restartFromBeginning))
                    #expect(!effects.contains(.advanceToNextVideo))
                    #expect(!effects.contains(.advanceToNextCueAutoSwitch))
                    #expect(state.mediaPhase == .loadFailed)
                }

                assertInvariants(state)
            }
        }
    }

    private func randomContext(_ rng: inout SeededPRNG, durationSeconds: Double) -> PlaybackControlContext {
        let modeChoice = rng.nextInt(upperBound: 5)
        let autoPause = rng.nextBool()
        return PlaybackControlContext(
            isVideoPlaylist: modeChoice == 0 || modeChoice == 1,
            hasNextVideo: modeChoice == 0,
            isCueQueue: modeChoice == 2 || modeChoice == 3,
            hasNextCue: modeChoice == 2,
            autoPlayNextVideoEnabled: rng.nextBool(),
            autoPauseAfterCueFinishesEnabled: autoPause,
            autoSwitchToNextCuesEnabled: autoPause && rng.nextBool(),
            autoSwitchGapMilliseconds: [0, 500, 1_000, 3_000][rng.nextInt(upperBound: 4)],
            currentTimeSeconds: 0,
            durationSeconds: durationSeconds
        )
    }
}

/// Deterministic SplitMix64 generator for reproducible multi-step state machine sequence tests.
private struct SeededPRNG {
    private var state: UInt64

    init(seed: UInt64) { self.state = seed }

    mutating func nextUInt64() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func nextInt(upperBound: Int) -> Int {
        precondition(upperBound > 0)
        return Int(nextUInt64() % UInt64(upperBound))
    }

    mutating func nextBool(probabilityNumerator: Int = 1, denominator: Int = 2) -> Bool {
        nextInt(upperBound: denominator) < probabilityNumerator
    }
}
