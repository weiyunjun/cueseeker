import Testing
@testable import CueSeekerCore

@Suite
struct PlaybackControlStateMachineTests {

    // MARK: - Helpers & Invariant Checker

    private func makeReadyState(
        playing: Bool,
        generation: UInt = 1
    ) -> PlaybackControlState {
        var state = PlaybackControlState()
        _ = state.handle(.beginOpenNewVideo(expectsPausedFirstFrame: !playing))
        _ = state.handle(.bindPresentationGeneration(generation))
        _ = state.handle(.presentationCommitted(
            generation: generation,
            enginePlaying: playing,
            isAtVideoEnd: false
        ))
        return state
    }

    private func assertInvariants(
        _ state: PlaybackControlState,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        // 1. Engine run truth matches orthogonal conjunction exactly.
        #expect(
            state.shouldEngineRun
                == (state.mediaPhase == .ready
                    && state.baseIntent == .playing
                    && state.activeSuppressions.isEmpty),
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
                #expect(
                    state.displayedIsPlaying == (state.baseIntent == .playing),
                    sourceLocation: sourceLocation
                )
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
            #expect(state.autoSwitchGapState == .nonGap, sourceLocation: sourceLocation)
        } else {
            #expect(!state.isPlayerEmpty, sourceLocation: sourceLocation)
        }

        // 5. No dangling Auto Switch gap state outside reached + paused + ready + unsuppressed.
        if state.autoSwitchGapState.isInGap {
            #expect(state.cueAutoPauseState == .reached, sourceLocation: sourceLocation)
            #expect(state.baseIntent == .paused, sourceLocation: sourceLocation)
            #expect(state.mediaPhase == .ready, sourceLocation: sourceLocation)
            #expect(state.activeSuppressions.isEmpty, sourceLocation: sourceLocation)
            #expect(state.cueAutoPauseBoundary != nil, sourceLocation: sourceLocation)
        }

        // 6. Idle holds no suppressions or active gap timer.
        if state.mediaPhase == .idle {
            #expect(state.activeSuppressions.isEmpty, sourceLocation: sourceLocation)
            #expect(state.autoSwitchGapState == .nonGap, sourceLocation: sourceLocation)
        }

        // 7. Derived modal dismiss flags agree with suppression set and baseIntent.
        #expect(
            state.resumesPlaybackOnCommandPanelDismiss
                == (state.activeSuppressions == [.commandPanel]
                    && state.mediaPhase != .idle
                    && state.mediaPhase != .loadFailed
                    && state.baseIntent != .paused),
            sourceLocation: sourceLocation
        )
        #expect(
            state.resumesPlaybackOnOverlayDismiss
                == (state.activeSuppressions == [.playbackOverlay]
                    && state.mediaPhase != .idle
                    && state.mediaPhase != .loadFailed
                    && state.baseIntent != .paused),
            sourceLocation: sourceLocation
        )
    }

    // MARK: - 1. Open vs Seek Play/Pause Gating & Generation Rejection

    @Test
    func openingNewVideoIgnoresPlayPauseWhileSeekingInVideoFlipsIntentAndReconcilesOnCommit() {
        let midVideoContext = PlaybackControlContext(
            mode: .videoPlaylist(hasNextVideo: true),
            settings: PlaybackControlSettings(autoPlayNextVideoEnabled: true),
            currentTimeSeconds: 30,
            durationSeconds: 120
        )

        var state = PlaybackControlState()
        _ = state.handle(.beginOpenNewVideo(expectsPausedFirstFrame: false))
        _ = state.handle(.bindPresentationGeneration(10))
        #expect(state.isOpeningNewVideo)
        #expect(state.displayedIsPlaying)
        #expect(!state.shouldEngineRun)

        // Play/pause toggle during openingNewVideo is strictly ignored.
        let openToggleEffects = state.handle(.togglePlayPause(context: midVideoContext, showsFeedback: true))
        #expect(openToggleEffects.isEmpty)
        #expect(state.baseIntent == .playing)
        #expect(state.isOpeningNewVideo)

        // Stale generation commit does nothing.
        let staleEffects = state.handle(.presentationCommitted(generation: 9, enginePlaying: false, isAtVideoEnd: false))
        #expect(staleEffects.isEmpty)
        #expect(state.isOpeningNewVideo)

        // Matching commit enters ready + running.
        let commitEffects = state.handle(.presentationCommitted(generation: 10, enginePlaying: true, isAtVideoEnd: false))
        #expect(commitEffects.isEmpty)
        #expect(state.mediaPhase == .ready)
        #expect(state.shouldEngineRun)

        // Ordinary engine pause notifications never overwrite user baseIntent.
        #expect(state.handle(.enginePausedStateObserved(isPaused: true)).isEmpty)
        #expect(state.baseIntent == .playing)
        #expect(state.shouldEngineRun)
        #expect(state.displayedIsPlaying)

        // In-video seek allows flipping intent before commit; commit reconciles engine state.
        _ = state.handle(.beginSeekInVideo(targetIntent: nil))
        _ = state.handle(.bindPresentationGeneration(11))
        #expect(state.isSeekingInVideo)
        #expect(!state.isOpeningNewVideo)
        #expect(state.displayedIsPlaying)

        let pauseDuringSeek = state.handle(.togglePlayPause(context: midVideoContext, showsFeedback: true))
        #expect(state.baseIntent == .paused)
        #expect(!state.displayedIsPlaying)
        #expect(pauseDuringSeek.contains(.showPlayPauseFeedback(isPlaying: false)))
        #expect(!pauseDuringSeek.contains(.setEnginePaused(true)))

        // Engine commits with playing=true, but state machine enforces paused intent.
        let seekCommitEffects = state.handle(.presentationCommitted(generation: 11, enginePlaying: true, isAtVideoEnd: false))
        #expect(seekCommitEffects == [.setEnginePaused(true)])
        #expect(state.mediaPhase == .ready)
        #expect(!state.shouldEngineRun)

        // Opposite case: paused seek flipped to playing mid-seek starts engine on commit.
        _ = state.handle(.beginSeekInVideo(targetIntent: nil))
        _ = state.handle(.bindPresentationGeneration(12))
        let playDuringSeek = state.handle(.togglePlayPause(context: midVideoContext, showsFeedback: true))
        #expect(state.baseIntent == .playing)
        #expect(state.displayedIsPlaying)
        #expect(playDuringSeek.contains(.showPlayPauseFeedback(isPlaying: true)))

        let playCommitEffects = state.handle(.presentationCommitted(generation: 12, enginePlaying: false, isAtVideoEnd: false))
        #expect(playCommitEffects == [.setEnginePaused(false)])
        #expect(state.shouldEngineRun)
        assertInvariants(state)
    }

    // MARK: - 2. Cross-Mode × Settings End-of-Video Completion vs Resume Matrix

    @Test
    func naturalFinishAndResumeAtEndMatrixCoversAllModesAndAutoPlaySettings() {
        struct CaseSpec {
            let mode: PlaybackControlMode
            let autoPlayNextVideo: Bool
            let expectAutoAdvanceOnFinish: Bool
            let expectAdvanceOnResumeAtEnd: Bool
            let expectRestartOnResumeAtEnd: Bool
        }

        let matrix: [CaseSpec] = [
            CaseSpec(
                mode: .videoPlaylist(hasNextVideo: true),
                autoPlayNextVideo: true,
                expectAutoAdvanceOnFinish: true,
                expectAdvanceOnResumeAtEnd: true,
                expectRestartOnResumeAtEnd: false
            ),
            CaseSpec(
                mode: .videoPlaylist(hasNextVideo: false),
                autoPlayNextVideo: true,
                expectAutoAdvanceOnFinish: false,
                expectAdvanceOnResumeAtEnd: false,
                expectRestartOnResumeAtEnd: true
            ),
            CaseSpec(
                mode: .videoPlaylist(hasNextVideo: true),
                autoPlayNextVideo: false,
                expectAutoAdvanceOnFinish: false,
                expectAdvanceOnResumeAtEnd: false,
                expectRestartOnResumeAtEnd: false
            ),
            CaseSpec(
                mode: .videoPlaylist(hasNextVideo: false),
                autoPlayNextVideo: false,
                expectAutoAdvanceOnFinish: false,
                expectAdvanceOnResumeAtEnd: false,
                expectRestartOnResumeAtEnd: false
            ),
            CaseSpec(
                mode: .cueQueue(hasNextCue: true),
                autoPlayNextVideo: true,
                expectAutoAdvanceOnFinish: false,
                expectAdvanceOnResumeAtEnd: false,
                expectRestartOnResumeAtEnd: false
            ),
            CaseSpec(
                mode: .cueQueue(hasNextCue: false),
                autoPlayNextVideo: true,
                expectAutoAdvanceOnFinish: false,
                expectAdvanceOnResumeAtEnd: false,
                expectRestartOnResumeAtEnd: false
            ),
        ]

        for spec in matrix {
            let endContext = PlaybackControlContext(
                mode: spec.mode,
                settings: PlaybackControlSettings(autoPlayNextVideoEnabled: spec.autoPlayNextVideo),
                currentTimeSeconds: 120,
                durationSeconds: 120
            )

            // (a) Natural EOF while playing unblocked.
            var playingState = makeReadyState(playing: true)
            let finishEffects = playingState.handle(.naturalPlaybackFinished(context: endContext))
            #expect(playingState.mediaPhase == .atEnd)
            #expect(finishEffects.contains(.persistNaturalVideoCompletion(preservesPendingPresentation: false)))
            #expect(finishEffects.contains(.advanceToNextVideo) == spec.expectAutoAdvanceOnFinish)
            if !spec.expectAutoAdvanceOnFinish {
                #expect(playingState.baseIntent == .paused)
            }
            assertInvariants(playingState)

            // (b) Paused seek to end -> natural EOF clears pending without advancing.
            var pausedSeekState = makeReadyState(playing: false)
            _ = pausedSeekState.handle(.beginSeekInVideo(targetIntent: nil))
            _ = pausedSeekState.handle(.bindPresentationGeneration(2))
            let pausedFinishEffects = pausedSeekState.handle(.naturalPlaybackFinished(context: endContext))
            #expect(pausedSeekState.mediaPhase == .atEnd)
            #expect(pausedSeekState.baseIntent == .paused)
            #expect(!pausedFinishEffects.contains(.advanceToNextVideo))
            #expect(!pausedFinishEffects.contains(.persistNaturalVideoCompletion(preservesPendingPresentation: false)))
            assertInvariants(pausedSeekState)

            // (c) Explicit user Play/Pause toggle from paused-at-end state.
            let resumeEffects = pausedSeekState.handle(.togglePlayPause(context: endContext, showsFeedback: true))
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
            mode: .videoPlaylist(hasNextVideo: true),
            settings: PlaybackControlSettings(autoPlayNextVideoEnabled: true),
            currentTimeSeconds: 120,
            durationSeconds: 120
        )
        let lastEndOn = PlaybackControlContext(
            mode: .videoPlaylist(hasNextVideo: false),
            settings: PlaybackControlSettings(autoPlayNextVideoEnabled: true),
            currentTimeSeconds: 120,
            durationSeconds: 120
        )
        let nonLastEndOff = PlaybackControlContext(
            mode: .videoPlaylist(hasNextVideo: true),
            settings: PlaybackControlSettings(autoPlayNextVideoEnabled: false),
            currentTimeSeconds: 120,
            durationSeconds: 120
        )

        // (1) Non-last + Auto Play ON: hold -> reach end -> open Command Panel -> release key -> dismiss Command Panel -> advances!
        var state = makeReadyState(playing: true)
        let holdEffects = state.handle(.beginHoldFreeze(.keyboard))
        #expect(holdEffects.contains(.setEnginePaused(true)))
        #expect(holdEffects.contains(.setFeedbackAutoHideSuspended(true)))

        let openPanelEffects = state.handle(.openModalLayer(.commandPanel, context: nonLastEndOn))
        #expect(openPanelEffects.contains(.setFeedbackAutoHideSuspended(false)))
        #expect(openPanelEffects.contains(.persistNaturalVideoCompletion(preservesPendingPresentation: true)))
        #expect(state.baseIntent == .pendingAutoAdvanceNextVideo)
        #expect(state.activeSuppressions == [.commandPanel])
        #expect(state.resumesPlaybackOnCommandPanelDismiss)
        assertInvariants(state)

        // Releasing keyboard while panel is open is a no-op because keyboard hold was already transferred.
        #expect(state.handle(.endHoldFreeze(.keyboard, context: nonLastEndOn)).isEmpty)

        // Dismissing Command Panel triggers auto-advance to next video.
        let dismissEffects = state.handle(
            .dismissModalLayer(.commandPanel, settlesPlayback: true, context: nonLastEndOn)
        )
        #expect(dismissEffects == [.clearFeedback, .advanceToNextVideo])
        #expect(state.activeSuppressions.isEmpty)
        assertInvariants(state)

        // (2) Non-last + Auto Play ON with stacked Overlay -> Command Panel: only final dismiss advances.
        var stacked = makeReadyState(playing: true)
        _ = stacked.handle(.beginHoldFreeze(.keyboard))
        _ = stacked.handle(.openModalLayer(.playbackOverlay, context: nonLastEndOn))
        #expect(stacked.baseIntent == .pendingAutoAdvanceNextVideo)
        #expect(stacked.resumesPlaybackOnOverlayDismiss)

        _ = stacked.handle(.openModalLayer(.commandPanel, context: nonLastEndOn))
        #expect(stacked.activeSuppressions == [.playbackOverlay, .commandPanel])
        #expect(!stacked.resumesPlaybackOnCommandPanelDismiss)

        let closeTop = stacked.handle(
            .dismissModalLayer(.commandPanel, settlesPlayback: true, context: nonLastEndOn)
        )
        #expect(closeTop.isEmpty)
        #expect(stacked.baseIntent == .pendingAutoAdvanceNextVideo)

        let closeBottom = stacked.handle(
            .dismissModalLayer(.playbackOverlay, settlesPlayback: true, context: nonLastEndOn)
        )
        #expect(closeBottom == [.clearFeedback, .advanceToNextVideo])
        assertInvariants(stacked)

        // (3) Last episode + Auto Play ON: hold -> reach end -> open Command Panel -> dismiss stays paused (NO restart from 00:00!),
        //     then Space restarts from 00:00.
        var lastEpisode = makeReadyState(playing: true)
        _ = lastEpisode.handle(.beginHoldFreeze(.keyboard))
        _ = lastEpisode.handle(.openModalLayer(.commandPanel, context: lastEndOn))
        #expect(lastEpisode.baseIntent == .paused)
        #expect(!lastEpisode.resumesPlaybackOnCommandPanelDismiss)

        let lastDismiss = lastEpisode.handle(
            .dismissModalLayer(.commandPanel, settlesPlayback: true, context: lastEndOn)
        )
        #expect(lastDismiss.isEmpty)
        #expect(lastEpisode.mediaPhase == .atEnd)
        #expect(lastEpisode.baseIntent == .paused)
        #expect(!lastEpisode.shouldEngineRun)

        let explicitSpace = lastEpisode.handle(.togglePlayPause(context: lastEndOn, showsFeedback: true))
        #expect(explicitSpace.contains(.restartFromBeginning))
        #expect(explicitSpace.contains(.showPlayPauseFeedback(isPlaying: true)))
        assertInvariants(lastEpisode)

        // (4) Auto Play OFF: hold -> reach end -> open Overlay -> dismiss stays paused; Space also stays paused.
        var disabledAutoPlay = makeReadyState(playing: true)
        _ = disabledAutoPlay.handle(.beginHoldFreeze(.keyboard))
        _ = disabledAutoPlay.handle(.openModalLayer(.playbackOverlay, context: nonLastEndOff))
        #expect(disabledAutoPlay.baseIntent == .paused)
        #expect(disabledAutoPlay.handle(.dismissModalLayer(.playbackOverlay, settlesPlayback: true, context: nonLastEndOff)).isEmpty)
        let spaceOff = disabledAutoPlay.handle(.togglePlayPause(context: nonLastEndOff, showsFeedback: true))
        #expect(!spaceOff.contains(.restartFromBeginning))
        #expect(!spaceOff.contains(.advanceToNextVideo))
        #expect(disabledAutoPlay.baseIntent == .paused)
        assertInvariants(disabledAutoPlay)
    }

    // MARK: - 4. Multi-Suppression Stacking & Arbitrary Release Orders

    @Test
    func multiHoldInputsAndNestedOverlaysSettleOnlyWhenAllSuppressionsClear() {
        let midContext = PlaybackControlContext(
            mode: .videoPlaylist(hasNextVideo: true),
            settings: PlaybackControlSettings(autoPlayNextVideoEnabled: true),
            currentTimeSeconds: 45,
            durationSeconds: 120
        )

        var state = makeReadyState(playing: true)

        // Stack keyboard + 3 distinct controller hold inputs.
        let firstHold = state.handle(.beginHoldFreeze(.keyboard))
        #expect(firstHold.contains(.setEnginePaused(true)))
        #expect(firstHold.contains(.setFeedbackAutoHideSuspended(true)))
        #expect(state.handle(.beginHoldFreeze(.controller(.directionalPadRight))).isEmpty)
        #expect(state.handle(.beginHoldFreeze(.controller(.leftThumbstickRight))).isEmpty)
        #expect(state.handle(.beginHoldFreeze(.controller(.rightTrigger))).isEmpty)
        #expect(state.activeSuppressions.count == 4)

        // Release keyboard first -> still frozen by controllers.
        let releaseKeyboard = state.handle(.endHoldFreeze(.keyboard, context: midContext))
        #expect(releaseKeyboard.isEmpty)
        #expect(state.isHoldFreezeActive)
        #expect(!state.shouldEngineRun)

        // Release one controller input -> still frozen by remaining two.
        #expect(state.handle(.endHoldFreeze(.controller(.directionalPadRight), context: midContext)).isEmpty)
        #expect(state.isHoldFreezeActive)

        // Controller disconnect clears all remaining controller holds and resumes once.
        let disconnect = state.handle(.endHoldFreeze(.allControllers, context: midContext))
        #expect(disconnect.contains(.setFeedbackAutoHideSuspended(false)))
        #expect(disconnect.contains(.setEnginePaused(false)))
        #expect(state.shouldEngineRun)
        assertInvariants(state)

        // Paused before A/D hold: switching item sets baseIntent = .playing while remaining frozen until release.
        var pausedSwitch = makeReadyState(playing: false)
        _ = pausedSwitch.handle(.beginHoldFreeze(.keyboard))
        #expect(pausedSwitch.baseIntent == .paused)
        _ = pausedSwitch.handle(.holdFreezeSwitchedItem)
        #expect(pausedSwitch.baseIntent == .playing)
        #expect(!pausedSwitch.shouldEngineRun)
        #expect(!pausedSwitch.displayedIsPlaying)
        let releaseSwitched = pausedSwitch.handle(.endHoldFreeze(.allHoldFreeze, context: midContext))
        #expect(releaseSwitched.contains(.setEnginePaused(false)))
        #expect(pausedSwitch.shouldEngineRun)
        assertInvariants(pausedSwitch)

        // Paused before A/D hold at list boundary (no switch): releasing stays paused.
        var pausedBoundary = makeReadyState(playing: false)
        _ = pausedBoundary.handle(.beginHoldFreeze(.keyboard))
        let releaseUnchanged = pausedBoundary.handle(.endHoldFreeze(.allHoldFreeze, context: midContext))
        #expect(releaseUnchanged == [.setFeedbackAutoHideSuspended(false)])
        #expect(!pausedBoundary.shouldEngineRun)
        assertInvariants(pausedBoundary)

        // Play/pause during hold-freeze immediately exits hold-freeze and resumes playing.
        var toggleDuringHold = makeReadyState(playing: true)
        _ = toggleDuringHold.handle(.beginHoldFreeze(.keyboard))
        let toggleOut = toggleDuringHold.handle(.togglePlayPause(context: midContext, showsFeedback: true))
        #expect(!toggleDuringHold.isHoldFreezeActive)
        #expect(toggleOut.contains(.setFeedbackAutoHideSuspended(false)))
        #expect(toggleOut.contains(.setEnginePaused(false)))
        #expect(toggleOut.contains(.showPlayPauseFeedback(isPlaying: true)))
        #expect(toggleDuringHold.shouldEngineRun)
        assertInvariants(toggleDuringHold)

        // Dismissing Command Panel for replacement action does NOT resume old video.
        var actionDismiss = makeReadyState(playing: true)
        _ = actionDismiss.handle(.openModalLayer(.commandPanel, context: midContext))
        let noSettle = actionDismiss.handle(
            .dismissModalLayer(.commandPanel, settlesPlayback: false, context: midContext)
        )
        #expect(noSettle.isEmpty)
        assertInvariants(actionDismiss)
    }

    // MARK: - 5. Timeline Scrubbing Across Modes & Video End

    @Test
    func timelineScrubbingPreservesBaseIntentAndAppliesCompletionRulesAtEnd() {
        let midContext = PlaybackControlContext(
            mode: .videoPlaylist(hasNextVideo: true),
            settings: PlaybackControlSettings(autoPlayNextVideoEnabled: true),
            currentTimeSeconds: 40,
            durationSeconds: 120
        )
        let endNonLastContext = PlaybackControlContext(
            mode: .videoPlaylist(hasNextVideo: true),
            settings: PlaybackControlSettings(autoPlayNextVideoEnabled: true),
            currentTimeSeconds: 120,
            durationSeconds: 120
        )
        let endLastContext = PlaybackControlContext(
            mode: .videoPlaylist(hasNextVideo: false),
            settings: PlaybackControlSettings(autoPlayNextVideoEnabled: true),
            currentTimeSeconds: 120,
            durationSeconds: 120
        )

        // Playing -> scrub mid-video -> resumes after seek commit.
        var state = makeReadyState(playing: true)
        let begin = state.handle(.beginTimelineScrubbing)
        #expect(begin.contains(.setEnginePaused(true)))
        #expect(state.isTimelineScrubbing)
        #expect(state.baseIntent == .playing)
        #expect(!state.displayedIsPlaying)

        _ = state.handle(.endTimelineScrubbing(targetIsAtVideoEnd: false, context: midContext))
        #expect(!state.isTimelineScrubbing)
        #expect(state.isSeekingInVideo)
        #expect(!state.shouldPauseAfterFirstFrame)
        assertInvariants(state)

        // Playing -> scrub to end on non-last video with Auto Play ON -> advances immediately.
        var nonLastEnd = makeReadyState(playing: true)
        _ = nonLastEnd.handle(.beginTimelineScrubbing)
        let advanceEffects = nonLastEnd.handle(
            .endTimelineScrubbing(targetIsAtVideoEnd: true, context: endNonLastContext)
        )
        #expect(advanceEffects.contains(.persistNaturalVideoCompletion(preservesPendingPresentation: true)))
        #expect(advanceEffects.contains(.advanceToNextVideo))
        assertInvariants(nonLastEnd)

        // Playing -> scrub to end on last video -> settles paused without restarting from 00:00.
        var lastEnd = makeReadyState(playing: true)
        _ = lastEnd.handle(.beginTimelineScrubbing)
        let lastEndEffects = lastEnd.handle(
            .endTimelineScrubbing(targetIsAtVideoEnd: true, context: endLastContext)
        )
        #expect(lastEndEffects.contains(.persistNaturalVideoCompletion(preservesPendingPresentation: true)))
        #expect(!lastEndEffects.contains(.advanceToNextVideo))
        #expect(lastEnd.baseIntent == .paused)
        #expect(lastEnd.shouldPauseAfterFirstFrame)
        assertInvariants(lastEnd)

        // Playing -> begin scrub -> cancel scrub -> resumes playing.
        var cancelled = makeReadyState(playing: true)
        _ = cancelled.handle(.beginTimelineScrubbing)
        let cancelEffects = cancelled.handle(.cancelTimelineScrubbing(context: midContext))
        #expect(cancelEffects.contains(.setEnginePaused(false)))
        #expect(cancelled.shouldEngineRun)
        assertInvariants(cancelled)
    }

    // MARK: - 6. Cue Queue Auto Pause, Auto Switch & Live Setting Mutations

    @Test
    func cueQueueAutoPauseAutoSwitchAndGapRulesMatchSpecification() {
        let boundary = PlaybackAutoStopBoundary(startMilliseconds: 1_000, endMilliseconds: 2_499)
        let queueWithNext = PlaybackControlContext(
            mode: .cueQueue(hasNextCue: true),
            settings: PlaybackControlSettings(
                autoPauseAfterCueFinishesEnabled: true,
                autoSwitchToNextCuesEnabled: true,
                autoSwitchGapMilliseconds: 1_500
            ),
            currentTimeSeconds: 2.5,
            durationSeconds: 120
        )
        let singleCueDeepLink = PlaybackControlContext(
            mode: .cueQueue(hasNextCue: false),
            settings: PlaybackControlSettings(
                autoPauseAfterCueFinishesEnabled: true,
                autoSwitchToNextCuesEnabled: true,
                autoSwitchGapMilliseconds: 0
            ),
            currentTimeSeconds: 2.5,
            durationSeconds: 120
        )

        // (1) Auto Pause + Auto Switch with next cue -> enters locked gap; editing gap mid-gap preserves locked value;
        //     disabling Auto Switch cancels immediately; re-enabling in non-gap never retroactively switches.
        var state = makeReadyState(playing: true)
        _ = state.handle(.activateCueAutoStopBoundary(boundary, autoPauseEnabled: true))
        #expect(state.cueAutoPauseState == .armed)

        let reachEffects = state.handle(.cueAutoStopBoundaryReached(endMilliseconds: 2_499, context: queueWithNext))
        #expect(state.cueAutoPauseState == .reached)
        #expect(state.baseIntent == .paused)
        #expect(state.autoSwitchGapState == .inGap(lockedGapMilliseconds: 1_500))
        #expect(reachEffects.contains(.holdCueSubtitlePresentation(endMilliseconds: 2_499)))
        #expect(reachEffects.contains(.scheduleAutoSwitchTimer(lockedGapMilliseconds: 1_500)))
        assertInvariants(state)

        // Gap duration edit mid-gap leaves locked gap untouched.
        _ = state.handle(.autoSwitchGapDurationChanged)
        #expect(state.autoSwitchGapState == .inGap(lockedGapMilliseconds: 1_500))

        // Turning Auto Switch OFF immediately exits gap while remaining paused at cue end.
        let offEffects = state.handle(.autoSwitchSettingChanged(isEnabled: false))
        #expect(offEffects == [.cancelAutoSwitchTimer])
        #expect(state.autoSwitchGapState == .nonGap)
        #expect(state.cueAutoPauseState == .reached)
        #expect(state.baseIntent == .paused)

        // Re-enabling Auto Switch in non-gap while paused at cue end must NOT retroactively switch.
        #expect(state.handle(.autoSwitchSettingChanged(isEnabled: true)).isEmpty)
        #expect(state.autoSwitchGapState == .nonGap)
        assertInvariants(state)

        // (2) Re-arming via seek before boundary -> 0ms gap enters transient .inGap(0) -> timer fires -> switches.
        _ = state.handle(.cueSeekCommitted(targetMilliseconds: 1_000, autoPauseEnabled: true))
        _ = state.handle(.resumeExplicit(context: queueWithNext))
        var zeroGapContext = queueWithNext
        zeroGapContext.settings.autoSwitchGapMilliseconds = 0
        let zeroReach = state.handle(.cueAutoStopBoundaryReached(endMilliseconds: 2_499, context: zeroGapContext))
        #expect(state.autoSwitchGapState == .inGap(lockedGapMilliseconds: 0))
        #expect(zeroReach.contains(.scheduleAutoSwitchTimer(lockedGapMilliseconds: 0)))

        let timerFire = state.handle(.autoSwitchTimerFired(lockedGapMilliseconds: 0, context: zeroGapContext))
        #expect(timerFire == [.advanceToNextCueAutoSwitch])
        #expect(state.autoSwitchGapState == .nonGap)
        #expect(state.cueAutoPauseState == .inactive)
        assertInvariants(state)

        // (3) Single-cue deep link (hasNextCue == false): pauses silently at boundary without entering gap.
        var deepLink = makeReadyState(playing: true)
        _ = deepLink.handle(.activateCueAutoStopBoundary(boundary, autoPauseEnabled: true))
        let deepLinkReach = deepLink.handle(
            .cueAutoStopBoundaryReached(endMilliseconds: 2_499, context: singleCueDeepLink)
        )
        #expect(deepLink.cueAutoPauseState == .reached)
        #expect(deepLink.autoSwitchGapState == .nonGap)
        #expect(!deepLinkReach.contains(.scheduleAutoSwitchTimer(lockedGapMilliseconds: 0)))
        assertInvariants(deepLink)

        // (4) Crossing boundary while Auto Pause is OFF disarms permanently until seeking back before boundary.
        var disarmed = makeReadyState(playing: true)
        _ = disarmed.handle(.activateCueAutoStopBoundary(boundary, autoPauseEnabled: false))
        #expect(disarmed.cueAutoPauseState == .beforeBoundaryDisarmed)
        _ = disarmed.handle(.playbackTimeAdvanced(currentMilliseconds: 2_500, autoPauseEnabled: false))
        #expect(disarmed.cueAutoPauseState == .inactive)
        _ = disarmed.handle(.autoPauseSettingChanged(isEnabled: true, matchesActiveCuePosition: true, currentMilliseconds: 2_600))
        #expect(disarmed.cueAutoPauseState == .inactive)
        _ = disarmed.handle(.cueSeekCommitted(targetMilliseconds: 1_200, autoPauseEnabled: true))
        #expect(disarmed.cueAutoPauseState == .armed)
        assertInvariants(disarmed)
    }

    // MARK: - 7. Load-Failed & Stop Isolation

    @Test
    func loadFailedClearsPendingAndGapAndIgnoresAllMediaControls() {
        let context = PlaybackControlContext(
            mode: .videoPlaylist(hasNextVideo: true),
            settings: PlaybackControlSettings(autoPlayNextVideoEnabled: true),
            currentTimeSeconds: 60,
            durationSeconds: 120
        )

        var state = makeReadyState(playing: true)
        let boundary = PlaybackAutoStopBoundary(startMilliseconds: 1_000, endMilliseconds: 2_499)
        _ = state.handle(.activateCueAutoStopBoundary(boundary, autoPauseEnabled: true))
        _ = state.handle(.beginSeekInVideo(targetIntent: .playing))
        _ = state.handle(.bindPresentationGeneration(55))

        let failEffects = state.handle(.loadFailed)
        #expect(state.mediaPhase == .loadFailed)
        #expect(state.isPlayerEmpty)
        #expect(state.baseIntent == .paused)
        #expect(failEffects.contains(.cancelPendingPresentation))
        #expect(failEffects.contains(.resetPresentationForStoppedPlayback))
        assertInvariants(state)

        // All playback control attempts while loadFailed have zero playback side effects.
        #expect(state.handle(.togglePlayPause(context: context, showsFeedback: true)).isEmpty)
        #expect(state.handle(.beginSeekInVideo(targetIntent: .playing)).isEmpty)
        #expect(state.handle(.beginTimelineScrubbing).isEmpty)
        #expect(state.handle(.endTimelineScrubbing(targetIsAtVideoEnd: true, context: context)).isEmpty)
        #expect(state.handle(.naturalPlaybackFinished(context: context)).isEmpty)
        #expect(state.handle(.presentationCommitted(generation: 55, enginePlaying: true, isAtVideoEnd: false)).isEmpty)
        #expect(state.handle(.resumeExplicit(context: context)).isEmpty)
        #expect(state.mediaPhase == .loadFailed)
        #expect(state.baseIntent == .paused)

        // Database-backed modal overlays can still open and dismiss cleanly without resuming.
        _ = state.handle(.openModalLayer(.playbackOverlay, context: context))
        #expect(state.isPlaybackOverlayOpen)
        #expect(!state.resumesPlaybackOnOverlayDismiss)
        #expect(state.handle(.dismissModalLayer(.playbackOverlay, settlesPlayback: true, context: context)).isEmpty)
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
            var mode: PlaybackControlMode = randomMode(&rng)
            var settings = randomSettings(&rng)
            var currentTimeSeconds: Double = 0
            let durationSeconds: Double = 120

            assertInvariants(state)

            for _ in 0..<60 {
                let context = PlaybackControlContext(
                    mode: mode,
                    settings: settings,
                    currentTimeSeconds: currentTimeSeconds,
                    durationSeconds: durationSeconds,
                    matchesActiveCuePosition: rng.nextBool(probabilityNumerator: 9, denominator: 10)
                )

                let action = rng.nextInt(upperBound: 26)
                let previousState = state
                let effects: [PlaybackControlEffect]

                switch action {
                case 0:
                    mode = randomMode(&rng)
                    currentTimeSeconds = Double(rng.nextInt(upperBound: 121))
                    effects = state.handle(.beginOpenNewVideo(expectsPausedFirstFrame: rng.nextBool()))
                    if rng.nextBool(probabilityNumerator: 4, denominator: 5) {
                        _ = state.handle(.bindPresentationGeneration(nextGeneration))
                        nextGeneration &+= 1
                    }
                case 1:
                    currentTimeSeconds = rng.nextBool(probabilityNumerator: 1, denominator: 4)
                        ? durationSeconds
                        : Double(rng.nextInt(upperBound: 120))
                    let intent: PlaybackBaseIntent? = switch rng.nextInt(upperBound: 3) {
                    case 0: nil
                    case 1: .playing
                    default: .paused
                    }
                    effects = state.handle(.beginSeekInVideo(targetIntent: intent))
                    if state.isSeekingInVideo {
                        _ = state.handle(.bindPresentationGeneration(nextGeneration))
                        nextGeneration &+= 1
                    }
                case 2:
                    // Matching or stale presentation commit.
                    let commitGen: UInt
                    if let pendingGen = state.pendingGeneration, rng.nextBool(probabilityNumerator: 3, denominator: 4) {
                        commitGen = pendingGen
                    } else {
                        commitGen = nextGeneration &+ UInt(rng.nextInt(upperBound: 3) + 1)
                    }
                    let isAtEnd = currentTimeSeconds >= durationSeconds
                    let expectedMatch = state.pendingGeneration == commitGen
                    effects = state.handle(
                        .presentationCommitted(
                            generation: commitGen,
                            enginePlaying: rng.nextBool(),
                            isAtVideoEnd: isAtEnd
                        )
                    )
                    if !expectedMatch {
                        #expect(state == previousState)
                        #expect(effects.isEmpty)
                    }
                case 3:
                    effects = state.handle(.cancelPendingPresentation)
                case 4:
                    effects = state.handle(.enginePausedStateObserved(isPaused: rng.nextBool()))
                    #expect(state == previousState)
                    #expect(effects.isEmpty)
                case 5:
                    currentTimeSeconds = durationSeconds
                    effects = state.handle(.naturalPlaybackFinished(context: context))
                case 6:
                    effects = state.handle(.loadFailed)
                case 7:
                    effects = state.handle(.stopPlayback)
                case 8:
                    effects = state.handle(.togglePlayPause(context: context, showsFeedback: rng.nextBool()))
                case 9:
                    effects = state.handle(.pauseExplicit)
                case 10:
                    effects = state.handle(.resumeExplicit(context: context))
                case 11:
                    effects = state.handle(.beginHoldFreeze(.keyboard))
                case 12:
                    let input = controllerInputs[rng.nextInt(upperBound: controllerInputs.count)]
                    effects = state.handle(.beginHoldFreeze(.controller(input)))
                case 13:
                    effects = state.handle(.holdFreezeSwitchedItem)
                case 14:
                    let scope: PlaybackHoldReleaseScope = switch rng.nextInt(upperBound: 4) {
                    case 0: .keyboard
                    case 1: .controller(controllerInputs[rng.nextInt(upperBound: controllerInputs.count)])
                    case 2: .allControllers
                    default: .allHoldFreeze
                    }
                    effects = state.handle(.endHoldFreeze(scope, context: context))
                case 15:
                    effects = state.handle(.cancelHoldFreeze)
                case 16:
                    effects = state.handle(.beginTimelineScrubbing)
                case 17:
                    let targetAtEnd = rng.nextBool(probabilityNumerator: 1, denominator: 3)
                    currentTimeSeconds = targetAtEnd ? durationSeconds : Double(rng.nextInt(upperBound: 119))
                    effects = state.handle(.endTimelineScrubbing(targetIsAtVideoEnd: targetAtEnd, context: context))
                case 18:
                    effects = state.handle(.cancelTimelineScrubbing(context: context))
                case 19:
                    let layer: PlaybackModalLayer = rng.nextBool() ? .playbackOverlay : .commandPanel
                    effects = state.handle(.openModalLayer(layer, context: context))
                case 20:
                    let layer: PlaybackModalLayer = rng.nextBool() ? .playbackOverlay : .commandPanel
                    effects = state.handle(
                        .dismissModalLayer(layer, settlesPlayback: rng.nextBool(probabilityNumerator: 4, denominator: 5), context: context)
                    )
                case 21:
                    effects = state.handle(
                        .activateCueAutoStopBoundary(
                            rng.nextBool(probabilityNumerator: 4, denominator: 5) ? boundary : nil,
                            autoPauseEnabled: settings.autoPauseAfterCueFinishesEnabled
                        )
                    )
                case 22:
                    let endMs = rng.nextBool(probabilityNumerator: 4, denominator: 5) ? boundary.endMilliseconds : 9_999
                    effects = state.handle(.cueAutoStopBoundaryReached(endMilliseconds: endMs, context: context))
                case 23:
                    let lockedMs = state.autoSwitchGapState.lockedGapMilliseconds ?? settings.autoSwitchGapMilliseconds
                    effects = state.handle(.autoSwitchTimerFired(lockedGapMilliseconds: lockedMs, context: context))
                case 24:
                    let ms = rng.nextInt(upperBound: 4_000)
                    currentTimeSeconds = Double(ms) / 1_000.0
                    if rng.nextBool() {
                        effects = state.handle(
                            .playbackTimeAdvanced(
                                currentMilliseconds: ms,
                                autoPauseEnabled: settings.autoPauseAfterCueFinishesEnabled
                            )
                        )
                    } else {
                        effects = state.handle(
                            .cueSeekCommitted(
                                targetMilliseconds: ms,
                                autoPauseEnabled: settings.autoPauseAfterCueFinishesEnabled
                            )
                        )
                    }
                default:
                    // Mutate settings dynamically.
                    switch rng.nextInt(upperBound: 4) {
                    case 0:
                        settings.autoPlayNextVideoEnabled.toggle()
                        effects = []
                    case 1:
                        settings.autoPauseAfterCueFinishesEnabled.toggle()
                        if !settings.autoPauseAfterCueFinishesEnabled {
                            settings.autoSwitchToNextCuesEnabled = false
                        }
                        effects = state.handle(
                            .autoPauseSettingChanged(
                                isEnabled: settings.autoPauseAfterCueFinishesEnabled,
                                matchesActiveCuePosition: context.matchesActiveCuePosition,
                                currentMilliseconds: Int(currentTimeSeconds * 1_000)
                            )
                        )
                    case 2:
                        if settings.autoPauseAfterCueFinishesEnabled {
                            settings.autoSwitchToNextCuesEnabled.toggle()
                        }
                        effects = state.handle(.autoSwitchSettingChanged(isEnabled: settings.autoSwitchToNextCuesEnabled))
                    default:
                        settings.autoSwitchGapMilliseconds = [0, 250, 1_000, 5_000][rng.nextInt(upperBound: 4)]
                        effects = state.handle(.autoSwitchGapDurationChanged)
                    }
                }

                // If previous state was loadFailed and event did not open new media or stop,
                // verify zero media-running effects were emitted.
                if previousState.mediaPhase == .loadFailed,
                   action != 0,
                   action != 7 {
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

    private func randomMode(_ rng: inout SeededPRNG) -> PlaybackControlMode {
        switch rng.nextInt(upperBound: 5) {
        case 0: .videoPlaylist(hasNextVideo: true)
        case 1: .videoPlaylist(hasNextVideo: false)
        case 2: .cueQueue(hasNextCue: true)
        case 3: .cueQueue(hasNextCue: false)
        default: .none
        }
    }

    private func randomSettings(_ rng: inout SeededPRNG) -> PlaybackControlSettings {
        let autoPause = rng.nextBool()
        let autoSwitch = autoPause && rng.nextBool()
        let gap = [0, 500, 1_000, 3_000][rng.nextInt(upperBound: 4)]
        return PlaybackControlSettings(
            autoPlayNextVideoEnabled: rng.nextBool(),
            autoPauseAfterCueFinishesEnabled: autoPause,
            autoSwitchToNextCuesEnabled: autoSwitch,
            autoSwitchGapMilliseconds: gap
        )
    }
}

/// Deterministic SplitMix64 generator for reproducible multi-step state machine sequence tests.
private struct SeededPRNG {
    private var state: UInt64

    init(seed: UInt64) {
        self.state = seed
    }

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
