public enum PlaybackMediaPhase: Equatable, Sendable {
    case idle
    case openingNewVideo(generation: UInt?)
    case seekingInVideo(generation: UInt?)
    case ready
    case atEnd
    case loadFailed

    public var isOpeningNewVideo: Bool {
        if case .openingNewVideo = self {
            return true
        }
        return false
    }

    public var isSeekingInVideo: Bool {
        if case .seekingInVideo = self {
            return true
        }
        return false
    }

    public var isPendingPresentation: Bool {
        isOpeningNewVideo || isSeekingInVideo
    }

    public var pendingGeneration: UInt? {
        switch self {
        case .openingNewVideo(let generation), .seekingInVideo(let generation):
            return generation
        case .idle, .ready, .atEnd, .loadFailed:
            return nil
        }
    }

    public var isLoadFailed: Bool {
        self == .loadFailed
    }
}

public enum PlaybackBaseIntent: Equatable, Sendable {
    case paused
    case playing
    /// Non-last video reached end during hold-freeze and then transitioned into
    /// a modal layer while Auto Play Next Video is enabled. Clearing all
    /// suppressions advances directly to the next video.
    case pendingAutoAdvanceNextVideo
}

public enum PlaybackHoldControllerInput: Hashable, Sendable, CaseIterable {
    case directionalPadLeft
    case directionalPadRight
    case leftThumbstickLeft
    case leftThumbstickRight
    case leftTrigger
    case rightTrigger
}

public enum PlaybackSuppressionSource: Hashable, Sendable {
    case holdKeyboard
    case holdController(PlaybackHoldControllerInput)
    case timelineScrubbing
    case playbackOverlay
    case commandPanel

    public var isHoldFreeze: Bool {
        switch self {
        case .holdKeyboard, .holdController:
            return true
        case .timelineScrubbing, .playbackOverlay, .commandPanel:
            return false
        }
    }

    public var isModalLayer: Bool {
        switch self {
        case .playbackOverlay, .commandPanel:
            return true
        case .holdKeyboard, .holdController, .timelineScrubbing:
            return false
        }
    }
}

public enum PlaybackHoldSource: Equatable, Sendable {
    case keyboard
    case controller(PlaybackHoldControllerInput)

    public var suppressionSource: PlaybackSuppressionSource {
        switch self {
        case .keyboard:
            return .holdKeyboard
        case .controller(let input):
            return .holdController(input)
        }
    }
}

public enum PlaybackHoldReleaseScope: Equatable, Sendable {
    case keyboard
    case controller(PlaybackHoldControllerInput)
    case allControllers
    case allHoldFreeze
}

public enum PlaybackModalLayer: Equatable, Sendable {
    case playbackOverlay
    case commandPanel

    public var suppressionSource: PlaybackSuppressionSource {
        switch self {
        case .playbackOverlay:
            return .playbackOverlay
        case .commandPanel:
            return .commandPanel
        }
    }
}

public enum PlaybackCueAutoPauseState: Equatable, Sendable {
    case inactive
    case beforeBoundaryDisarmed
    case armed
    case reached
}

public enum PlaybackAutoSwitchGapState: Equatable, Sendable {
    case nonGap
    case inGap(lockedGapMilliseconds: Int)

    public var isInGap: Bool {
        if case .inGap = self {
            return true
        }
        return false
    }

    public var lockedGapMilliseconds: Int? {
        if case .inGap(let milliseconds) = self {
            return milliseconds
        }
        return nil
    }
}

public enum PlaybackControlMode: Equatable, Sendable {
    case none
    case videoPlaylist(hasNextVideo: Bool)
    case cueQueue(hasNextCue: Bool)
}

public struct PlaybackControlSettings: Equatable, Sendable {
    public var autoPlayNextVideoEnabled: Bool
    public var autoPauseAfterCueFinishesEnabled: Bool
    public var autoSwitchToNextCuesEnabled: Bool
    public var autoSwitchGapMilliseconds: Int

    public init(
        autoPlayNextVideoEnabled: Bool = true,
        autoPauseAfterCueFinishesEnabled: Bool = true,
        autoSwitchToNextCuesEnabled: Bool = false,
        autoSwitchGapMilliseconds: Int = 1_000
    ) {
        self.autoPlayNextVideoEnabled = autoPlayNextVideoEnabled
        self.autoPauseAfterCueFinishesEnabled = autoPauseAfterCueFinishesEnabled
        self.autoSwitchToNextCuesEnabled = autoPauseAfterCueFinishesEnabled && autoSwitchToNextCuesEnabled
        self.autoSwitchGapMilliseconds = max(0, autoSwitchGapMilliseconds)
    }
}

public struct PlaybackControlContext: Equatable, Sendable {
    public var mode: PlaybackControlMode
    public var settings: PlaybackControlSettings
    public var currentTimeSeconds: Double
    public var durationSeconds: Double?
    public var matchesActiveCuePosition: Bool

    public init(
        mode: PlaybackControlMode = .none,
        settings: PlaybackControlSettings = PlaybackControlSettings(),
        currentTimeSeconds: Double = 0,
        durationSeconds: Double? = nil,
        matchesActiveCuePosition: Bool = true
    ) {
        self.mode = mode
        self.settings = settings
        self.currentTimeSeconds = currentTimeSeconds
        self.durationSeconds = durationSeconds
        self.matchesActiveCuePosition = matchesActiveCuePosition
    }

    public var isVideoPlaylist: Bool {
        if case .videoPlaylist = mode {
            return true
        }
        return false
    }

    public var hasNextVideo: Bool {
        if case .videoPlaylist(let hasNext) = mode {
            return hasNext
        }
        return false
    }

    public var isCueQueue: Bool {
        if case .cueQueue = mode {
            return true
        }
        return false
    }

    public var hasNextCue: Bool {
        if case .cueQueue(let hasNext) = mode {
            return hasNext
        }
        return false
    }

    public var isAtVideoEnd: Bool {
        LibraryPlaybackIntentResolver.isAtVideoEnd(
            currentTime: currentTimeSeconds,
            duration: durationSeconds
        )
    }
}

public enum PlaybackControlEffect: Equatable, Sendable {
    case setEnginePaused(Bool)
    case flushPlaybackHistory
    case persistNaturalVideoCompletion(preservesPendingPresentation: Bool)
    case advanceToNextVideo
    case restartFromBeginning
    case showPlayPauseFeedback(isPlaying: Bool)
    case openSelectedItemFromIdle
    case setFeedbackAutoHideSuspended(Bool)
    case clearFeedback
    case holdCueSubtitlePresentation(endMilliseconds: Int)
    case clearCueSubtitlePresentationHold
    case updateEngineAutoPauseBoundary(PlaybackAutoStopBoundary?, armActiveSession: Bool)
    case scheduleAutoSwitchTimer(lockedGapMilliseconds: Int)
    case cancelAutoSwitchTimer
    case advanceToNextCueAutoSwitch
    case cancelPendingPresentation
    case resetPresentationForStoppedPlayback
}

public enum PlaybackControlEvent: Equatable, Sendable {
    case beginOpenNewVideo(expectsPausedFirstFrame: Bool = false)
    case beginSeekInVideo(targetIntent: PlaybackBaseIntent? = nil)
    case bindPresentationGeneration(UInt)
    case cancelPendingPresentation
    case presentationCommitted(generation: UInt, enginePlaying: Bool, isAtVideoEnd: Bool = false)
    case enginePausedStateObserved(isPaused: Bool)
    case naturalPlaybackFinished(context: PlaybackControlContext)
    case loadFailed
    case stopPlayback

    case togglePlayPause(context: PlaybackControlContext, showsFeedback: Bool)
    case pauseExplicit
    case resumeExplicit(context: PlaybackControlContext)

    case beginHoldFreeze(PlaybackHoldSource)
    case holdFreezeSwitchedItem
    case endHoldFreeze(PlaybackHoldReleaseScope, context: PlaybackControlContext)
    case cancelHoldFreeze

    case beginTimelineScrubbing
    case endTimelineScrubbing(targetIsAtVideoEnd: Bool, context: PlaybackControlContext)
    case cancelTimelineScrubbing(context: PlaybackControlContext)

    case openModalLayer(PlaybackModalLayer, context: PlaybackControlContext)
    case dismissModalLayer(PlaybackModalLayer, settlesPlayback: Bool, context: PlaybackControlContext)

    case beginCueAutoStopPlayback
    case clearCueAutoStopPlayback
    case activateCueAutoStopBoundary(PlaybackAutoStopBoundary?, autoPauseEnabled: Bool)
    case cueAutoStopBoundaryReached(endMilliseconds: Int, context: PlaybackControlContext)
    case autoSwitchTimerFired(lockedGapMilliseconds: Int, context: PlaybackControlContext)
    case playbackTimeAdvanced(currentMilliseconds: Int, autoPauseEnabled: Bool)
    case cueSeekInteractionBegan
    case cueSeekCommitted(targetMilliseconds: Int, autoPauseEnabled: Bool)
    case autoPauseSettingChanged(isEnabled: Bool, matchesActiveCuePosition: Bool, currentMilliseconds: Int?)
    case engineFailedToArmAutoPauseBoundary
    case autoSwitchSettingChanged(isEnabled: Bool)
    case autoSwitchGapDurationChanged
    case playlistPositionInvalidated
}

public struct PlaybackControlState: Equatable, Sendable {
    public private(set) var mediaPhase: PlaybackMediaPhase = .idle
    public private(set) var baseIntent: PlaybackBaseIntent = .paused
    public private(set) var activeSuppressions: Set<PlaybackSuppressionSource> = []
    public private(set) var cueAutoPauseBoundary: PlaybackAutoStopBoundary?
    public private(set) var cueAutoPauseState: PlaybackCueAutoPauseState = .inactive
    public private(set) var autoSwitchGapState: PlaybackAutoSwitchGapState = .nonGap

    public init(
        mediaPhase: PlaybackMediaPhase = .idle,
        baseIntent: PlaybackBaseIntent = .paused,
        activeSuppressions: Set<PlaybackSuppressionSource> = [],
        cueAutoPauseBoundary: PlaybackAutoStopBoundary? = nil,
        cueAutoPauseState: PlaybackCueAutoPauseState = .inactive,
        autoSwitchGapState: PlaybackAutoSwitchGapState = .nonGap
    ) {
        self.mediaPhase = mediaPhase
        self.baseIntent = baseIntent
        self.activeSuppressions = activeSuppressions
        self.cueAutoPauseBoundary = cueAutoPauseBoundary
        self.cueAutoPauseState = cueAutoPauseState
        self.autoSwitchGapState = autoSwitchGapState
    }

    // MARK: - Derived Read-Only Truth

    public var shouldEngineRun: Bool {
        mediaPhase == .ready
            && baseIntent == .playing
            && activeSuppressions.isEmpty
    }

    public var shouldPauseAfterFirstFrame: Bool {
        baseIntent != .playing || !activeSuppressions.isEmpty
    }

    public var displayedIsPlaying: Bool {
        switch mediaPhase {
        case .openingNewVideo, .seekingInVideo, .ready:
            return baseIntent == .playing && activeSuppressions.isEmpty
        case .idle, .atEnd, .loadFailed:
            return false
        }
    }

    public var isOpeningNewVideo: Bool {
        mediaPhase.isOpeningNewVideo
    }

    public var isSeekingInVideo: Bool {
        mediaPhase.isSeekingInVideo
    }

    public var isPendingPresentation: Bool {
        mediaPhase.isPendingPresentation
    }

    public var pendingGeneration: UInt? {
        mediaPhase.pendingGeneration
    }

    public var isPlayerEmpty: Bool {
        mediaPhase.isLoadFailed
    }

    public var isHoldFreezeActive: Bool {
        activeSuppressions.contains(where: \.isHoldFreeze)
    }

    public var isTimelineScrubbing: Bool {
        activeSuppressions.contains(.timelineScrubbing)
    }

    public var isPlaybackOverlayOpen: Bool {
        activeSuppressions.contains(.playbackOverlay)
    }

    public var isCommandPanelOpen: Bool {
        activeSuppressions.contains(.commandPanel)
    }

    public var resumesPlaybackOnCommandPanelDismiss: Bool {
        activeSuppressions == [.commandPanel]
            && mediaPhase != .idle
            && mediaPhase != .loadFailed
            && baseIntent != .paused
    }

    public var resumesPlaybackOnOverlayDismiss: Bool {
        activeSuppressions == [.playbackOverlay]
            && mediaPhase != .idle
            && mediaPhase != .loadFailed
            && baseIntent != .paused
    }

    // MARK: - Pure Transition Function

    @discardableResult
    public mutating func handle(_ event: PlaybackControlEvent) -> [PlaybackControlEffect] {
        switch event {
        case .beginOpenNewVideo(let expectsPausedFirstFrame):
            var effects = cancelGapIfActive()
            activeSuppressions.remove(.timelineScrubbing)
            mediaPhase = .openingNewVideo(generation: nil)
            if expectsPausedFirstFrame && activeSuppressions.isEmpty {
                baseIntent = .paused
            } else {
                baseIntent = .playing
            }
            if cueAutoPauseState == .reached {
                cueAutoPauseState = .inactive
                effects.append(.clearCueSubtitlePresentationHold)
            }
            return effects

        case .beginSeekInVideo(let targetIntent):
            guard mediaPhase != .loadFailed else {
                return []
            }
            var effects = cancelGapIfActive()
            if let targetIntent {
                baseIntent = targetIntent
            } else if baseIntent == .pendingAutoAdvanceNextVideo {
                baseIntent = .paused
            }
            mediaPhase = .seekingInVideo(generation: nil)
            if cueAutoPauseState == .reached {
                cueAutoPauseState = .inactive
            }
            effects.append(.clearCueSubtitlePresentationHold)
            return effects

        case .bindPresentationGeneration(let generation):
            switch mediaPhase {
            case .openingNewVideo:
                mediaPhase = .openingNewVideo(generation: generation)
            case .seekingInVideo:
                mediaPhase = .seekingInVideo(generation: generation)
            case .idle, .ready, .atEnd, .loadFailed:
                break
            }
            return []

        case .cancelPendingPresentation:
            if mediaPhase.isPendingPresentation {
                mediaPhase = .ready
            }
            return []

        case .presentationCommitted(let generation, let enginePlaying, let isAtVideoEnd):
            guard mediaPhase.pendingGeneration == generation else {
                return []
            }
            let wantsEngineRunning = baseIntent == .playing && activeSuppressions.isEmpty
            mediaPhase = (!wantsEngineRunning && isAtVideoEnd) ? .atEnd : .ready
            if enginePlaying != shouldEngineRun {
                return [.setEnginePaused(!shouldEngineRun)]
            }
            return []

        case .enginePausedStateObserved:
            // Engine pause observations reflect runtime state only and never
            // mutate user base intent or media phase.
            return []

        case .naturalPlaybackFinished(let context):
            guard mediaPhase != .idle, mediaPhase != .loadFailed, mediaPhase != .atEnd else {
                return []
            }
            let wasPlayingUnblocked = baseIntent == .playing && activeSuppressions.isEmpty
            var effects = cancelGapIfActive()
            effects.append(.clearCueSubtitlePresentationHold)
            if cueAutoPauseState == .reached {
                cueAutoPauseState = .inactive
            }
            mediaPhase = .atEnd

            guard wasPlayingUnblocked else {
                return effects
            }

            baseIntent = .paused
            effects.append(.persistNaturalVideoCompletion(preservesPendingPresentation: false))
            if context.isVideoPlaylist,
               LibraryPlaybackIntentResolver.completionAction(
                   hasNextVideo: context.hasNextVideo,
                   autoPlayNextVideoEnabled: context.settings.autoPlayNextVideoEnabled
               ) == .playNextVideo {
                effects.append(.clearFeedback)
                effects.append(.advanceToNextVideo)
            }
            return effects

        case .loadFailed:
            var effects = cancelGapIfActive()
            activeSuppressions.remove(.timelineScrubbing)
            mediaPhase = .loadFailed
            baseIntent = .paused
            cueAutoPauseBoundary = nil
            cueAutoPauseState = .inactive
            effects.append(.clearCueSubtitlePresentationHold)
            effects.append(.updateEngineAutoPauseBoundary(nil, armActiveSession: false))
            effects.append(.cancelPendingPresentation)
            effects.append(.resetPresentationForStoppedPlayback)
            return effects

        case .stopPlayback:
            var effects: [PlaybackControlEffect] = []
            if isHoldFreezeActive {
                effects.append(.setFeedbackAutoHideSuspended(false))
            }
            effects.append(contentsOf: cancelGapIfActive())
            activeSuppressions.removeAll()
            mediaPhase = .idle
            baseIntent = .paused
            cueAutoPauseBoundary = nil
            cueAutoPauseState = .inactive
            effects.append(.clearCueSubtitlePresentationHold)
            effects.append(.updateEngineAutoPauseBoundary(nil, armActiveSession: false))
            effects.append(.cancelPendingPresentation)
            effects.append(.resetPresentationForStoppedPlayback)
            return effects

        case .togglePlayPause(let context, let showsFeedback):
            return handleTogglePlayPause(context: context, showsFeedback: showsFeedback)

        case .pauseExplicit:
            var effects = clearAllHoldFreezeSources()
            guard mediaPhase != .loadFailed, mediaPhase != .idle else {
                return effects
            }
            let wasEngineRunning = shouldEngineRun
            baseIntent = .paused
            effects.append(contentsOf: cancelGapIfActive())
            effects.append(.clearCueSubtitlePresentationHold)
            if wasEngineRunning || mediaPhase == .ready {
                effects.append(.setEnginePaused(true))
            }
            effects.append(.flushPlaybackHistory)
            return effects

        case .resumeExplicit(let context):
            var effects = clearAllHoldFreezeSources()
            guard mediaPhase != .loadFailed, mediaPhase != .idle else {
                return effects
            }
            effects.append(contentsOf: cancelGapIfActive())
            effects.append(.clearCueSubtitlePresentationHold)
            if cueAutoPauseState == .reached {
                cueAutoPauseState = .inactive
            }
            guard activeSuppressions.isEmpty else {
                if !mediaPhase.isOpeningNewVideo, mediaPhase != .atEnd {
                    baseIntent = .playing
                }
                return effects
            }
            effects.append(contentsOf: applyPlayRequestWhenUnblocked(context: context, showsFeedback: false))
            return effects

        case .beginHoldFreeze(let source):
            guard mediaPhase != .idle else {
                return []
            }
            let wasHoldFreezeActive = isHoldFreezeActive
            let wasEngineRunning = shouldEngineRun
            activeSuppressions.insert(source.suppressionSource)
            guard !wasHoldFreezeActive else {
                return []
            }
            var effects = cancelGapIfActive()
            effects.append(.clearCueSubtitlePresentationHold)
            effects.append(.setFeedbackAutoHideSuspended(true))
            if wasEngineRunning {
                effects.append(.setEnginePaused(true))
            }
            return effects

        case .holdFreezeSwitchedItem:
            if isHoldFreezeActive, mediaPhase != .loadFailed, mediaPhase != .idle {
                baseIntent = .playing
            }
            return []

        case .endHoldFreeze(let scope, let context):
            let wasHoldFreezeActive = isHoldFreezeActive
            let removedAny = removeHoldFreezeSources(matching: scope)
            guard removedAny else {
                return []
            }
            var effects: [PlaybackControlEffect] = []
            if wasHoldFreezeActive && !isHoldFreezeActive {
                effects.append(.setFeedbackAutoHideSuspended(false))
            }
            if activeSuppressions.isEmpty {
                effects.append(
                    contentsOf: settleAfterAllSuppressionsCleared(
                        context: context,
                        triggeredByHoldOrScrubRelease: true
                    )
                )
            }
            return effects

        case .cancelHoldFreeze:
            let effects = clearAllHoldFreezeSources()
            if activeSuppressions.isEmpty
                && (baseIntent == .pendingAutoAdvanceNextVideo || mediaPhase == .atEnd) {
                baseIntent = .paused
            }
            return effects

        case .beginTimelineScrubbing:
            guard !activeSuppressions.contains(.timelineScrubbing),
                  mediaPhase != .loadFailed,
                  mediaPhase != .idle,
                  !mediaPhase.isOpeningNewVideo
            else {
                return []
            }
            let wasEngineRunning = shouldEngineRun
            activeSuppressions.insert(.timelineScrubbing)
            var effects = cancelGapIfActive()
            if cueAutoPauseState == .reached {
                cueAutoPauseState = .inactive
            }
            effects.append(.clearCueSubtitlePresentationHold)
            if wasEngineRunning {
                effects.append(.setEnginePaused(true))
            }
            return effects

        case .endTimelineScrubbing(let targetIsAtVideoEnd, let context):
            activeSuppressions.remove(.timelineScrubbing)
            guard mediaPhase != .loadFailed, mediaPhase != .idle else {
                return []
            }
            var effects = cancelGapIfActive()
            effects.append(.clearCueSubtitlePresentationHold)
            if cueAutoPauseState == .reached {
                cueAutoPauseState = .inactive
            }
            if !activeSuppressions.isEmpty {
                if baseIntent == .playing && targetIsAtVideoEnd {
                    effects.append(
                        contentsOf: settleEndOfVideoIntentForModalHandoff(context: context)
                    )
                }
                mediaPhase = .seekingInVideo(generation: nil)
                return effects
            }

            if baseIntent == .pendingAutoAdvanceNextVideo {
                effects.append(
                    contentsOf: settleAfterAllSuppressionsCleared(
                        context: context,
                        triggeredByHoldOrScrubRelease: true
                    )
                )
                return effects
            }

            if baseIntent == .playing && targetIsAtVideoEnd {
                baseIntent = .paused
                effects.append(.persistNaturalVideoCompletion(preservesPendingPresentation: true))
                if context.isVideoPlaylist,
                   LibraryPlaybackIntentResolver.completionAction(
                       hasNextVideo: context.hasNextVideo,
                       autoPlayNextVideoEnabled: context.settings.autoPlayNextVideoEnabled
                   ) == .playNextVideo {
                    mediaPhase = .atEnd
                    effects.append(.clearFeedback)
                    effects.append(.advanceToNextVideo)
                    return effects
                }
            }
            mediaPhase = .seekingInVideo(generation: nil)
            return effects

        case .cancelTimelineScrubbing(let context):
            guard activeSuppressions.remove(.timelineScrubbing) != nil else {
                return []
            }
            guard activeSuppressions.isEmpty else {
                return []
            }
            return settleAfterAllSuppressionsCleared(
                context: context,
                triggeredByHoldOrScrubRelease: false
            )

        case .openModalLayer(let layer, let context):
            let suppression = layer.suppressionSource
            guard mediaPhase != .idle, !activeSuppressions.contains(suppression) else {
                return []
            }
            let wasHoldFreezeActive = isHoldFreezeActive
            let wasEngineRunning = shouldEngineRun
            var effects: [PlaybackControlEffect] = []

            if wasHoldFreezeActive {
                effects.append(contentsOf: clearAllHoldFreezeSources())
                if baseIntent == .playing,
                   mediaPhase != .idle,
                   mediaPhase != .loadFailed,
                   !mediaPhase.isOpeningNewVideo,
                   mediaPhase == .atEnd || context.isAtVideoEnd {
                    effects.append(
                        contentsOf: settleEndOfVideoIntentForModalHandoff(context: context)
                    )
                }
            }

            activeSuppressions.insert(suppression)
            effects.append(contentsOf: cancelGapIfActive())
            if wasEngineRunning {
                effects.append(.clearCueSubtitlePresentationHold)
                effects.append(.setEnginePaused(true))
                effects.append(.flushPlaybackHistory)
            }
            return effects

        case .dismissModalLayer(let layer, let settlesPlayback, let context):
            guard activeSuppressions.remove(layer.suppressionSource) != nil else {
                return []
            }
            guard settlesPlayback else {
                if activeSuppressions.isEmpty
                    && (baseIntent == .pendingAutoAdvanceNextVideo || mediaPhase == .atEnd) {
                    baseIntent = .paused
                }
                return []
            }
            guard activeSuppressions.isEmpty else {
                return []
            }
            return settleAfterAllSuppressionsCleared(
                context: context,
                triggeredByHoldOrScrubRelease: false
            )

        case .beginCueAutoStopPlayback, .clearCueAutoStopPlayback, .playlistPositionInvalidated:
            var effects = cancelGapIfActive()
            cueAutoPauseBoundary = nil
            cueAutoPauseState = .inactive
            effects.append(.updateEngineAutoPauseBoundary(nil, armActiveSession: false))
            return effects

        case .activateCueAutoStopBoundary(let boundary, let autoPauseEnabled):
            guard mediaPhase != .loadFailed else {
                return []
            }
            var effects = cancelGapIfActive()
            cueAutoPauseBoundary = boundary
            if let boundary {
                cueAutoPauseState = autoPauseEnabled ? .armed : .beforeBoundaryDisarmed
                effects.append(.updateEngineAutoPauseBoundary(
                    autoPauseEnabled ? boundary : nil,
                    armActiveSession: false
                ))
            } else {
                cueAutoPauseState = .inactive
                effects.append(.updateEngineAutoPauseBoundary(nil, armActiveSession: false))
            }
            return effects

        case .cueAutoStopBoundaryReached(let endMilliseconds, let context):
            guard cueAutoPauseState == .armed,
                  shouldEngineRun,
                  cueAutoPauseBoundary?.endMilliseconds == endMilliseconds,
                  context.matchesActiveCuePosition,
                  context.settings.autoPauseAfterCueFinishesEnabled
            else {
                return []
            }
            cueAutoPauseState = .reached
            baseIntent = .paused
            var effects: [PlaybackControlEffect] = [
                .holdCueSubtitlePresentation(endMilliseconds: endMilliseconds)
            ]
            if context.settings.autoSwitchToNextCuesEnabled,
               context.isCueQueue,
               context.hasNextCue,
               !activeSuppressions.contains(where: \.isModalLayer) {
                let lockedGap = max(0, context.settings.autoSwitchGapMilliseconds)
                autoSwitchGapState = .inGap(lockedGapMilliseconds: lockedGap)
                effects.append(.scheduleAutoSwitchTimer(lockedGapMilliseconds: lockedGap))
            }
            return effects

        case .autoSwitchTimerFired(let lockedGapMilliseconds, let context):
            guard autoSwitchGapState == .inGap(lockedGapMilliseconds: lockedGapMilliseconds) else {
                return []
            }
            autoSwitchGapState = .nonGap
            guard cueAutoPauseState == .reached,
                  baseIntent == .paused,
                  mediaPhase == .ready,
                  activeSuppressions.isEmpty,
                  context.matchesActiveCuePosition,
                  context.settings.autoPauseAfterCueFinishesEnabled,
                  context.settings.autoSwitchToNextCuesEnabled,
                  context.isCueQueue,
                  context.hasNextCue
            else {
                return []
            }
            cueAutoPauseState = .inactive
            return [.advanceToNextCueAutoSwitch]

        case .playbackTimeAdvanced(let currentMilliseconds, let autoPauseEnabled):
            guard let boundary = cueAutoPauseBoundary,
                  cueAutoPauseState == .beforeBoundaryDisarmed,
                  !autoPauseEnabled,
                  shouldEngineRun,
                  currentMilliseconds >= boundary.endMilliseconds
            else {
                return []
            }
            cueAutoPauseState = .inactive
            return []

        case .cueSeekInteractionBegan:
            var effects = cancelGapIfActive()
            if cueAutoPauseState == .reached {
                cueAutoPauseState = .inactive
            }
            effects.append(.clearCueSubtitlePresentationHold)
            return effects

        case .cueSeekCommitted(let targetMilliseconds, let autoPauseEnabled):
            guard mediaPhase != .loadFailed else {
                return []
            }
            var effects = cancelGapIfActive()
            effects.append(.clearCueSubtitlePresentationHold)
            if let boundary = cueAutoPauseBoundary,
               max(0, targetMilliseconds) < boundary.endMilliseconds {
                cueAutoPauseState = autoPauseEnabled ? .armed : .beforeBoundaryDisarmed
            } else {
                cueAutoPauseState = .inactive
            }
            return effects

        case .autoPauseSettingChanged(let isEnabled, let matchesActiveCuePosition, let currentMilliseconds):
            if !isEnabled {
                var effects = cancelGapIfActive()
                if cueAutoPauseState == .armed {
                    cueAutoPauseState = .beforeBoundaryDisarmed
                }
                effects.append(.updateEngineAutoPauseBoundary(nil, armActiveSession: false))
                return effects
            }
            guard let boundary = cueAutoPauseBoundary else {
                return []
            }
            let isEligibleState = (cueAutoPauseState == .beforeBoundaryDisarmed || cueAutoPauseState == .armed)
                && matchesActiveCuePosition
                && mediaPhase != .idle
                && mediaPhase != .loadFailed
            let isBeforeBoundary: Bool
            if !isTimelineScrubbing, !mediaPhase.isOpeningNewVideo, let currentMilliseconds {
                isBeforeBoundary = currentMilliseconds < boundary.endMilliseconds
            } else {
                isBeforeBoundary = true
            }
            guard isEligibleState && isBeforeBoundary else {
                if cueAutoPauseState != .reached {
                    cueAutoPauseState = .inactive
                }
                return [.updateEngineAutoPauseBoundary(boundary, armActiveSession: false)]
            }
            if isTimelineScrubbing {
                cueAutoPauseState = .beforeBoundaryDisarmed
                return [.updateEngineAutoPauseBoundary(boundary, armActiveSession: false)]
            }
            cueAutoPauseState = .armed
            return [.updateEngineAutoPauseBoundary(boundary, armActiveSession: true)]

        case .engineFailedToArmAutoPauseBoundary:
            if cueAutoPauseState == .armed {
                cueAutoPauseState = .inactive
            }
            return []

        case .autoSwitchSettingChanged(let isEnabled):
            if !isEnabled {
                return cancelGapIfActive()
            }
            return []

        case .autoSwitchGapDurationChanged:
            // Gap duration edits defer until leaving an active gap, and take
            // effect on the next gap entry when currently non-gap.
            return []
        }
    }

    // MARK: - Private Helpers

    private mutating func handleTogglePlayPause(
        context: PlaybackControlContext,
        showsFeedback: Bool
    ) -> [PlaybackControlEffect] {
        switch mediaPhase {
        case .openingNewVideo, .loadFailed:
            return []

        case .idle:
            var effects: [PlaybackControlEffect] = [.openSelectedItemFromIdle]
            if showsFeedback {
                effects.append(.showPlayPauseFeedback(isPlaying: true))
            }
            return effects

        case .seekingInVideo, .ready, .atEnd:
            if isHoldFreezeActive {
                var effects = clearAllHoldFreezeSources()
                guard activeSuppressions.isEmpty else {
                    baseIntent = .playing
                    return effects
                }
                effects.append(
                    contentsOf: applyPlayRequestWhenUnblocked(
                        context: context,
                        showsFeedback: showsFeedback
                    )
                )
                return effects
            }

            guard activeSuppressions.isEmpty else {
                return []
            }

            if baseIntent == .playing && mediaPhase != .atEnd {
                let wasEngineRunning = shouldEngineRun
                baseIntent = .paused
                var effects = cancelGapIfActive()
                effects.append(.clearCueSubtitlePresentationHold)
                if wasEngineRunning {
                    effects.append(.setEnginePaused(true))
                }
                effects.append(.flushPlaybackHistory)
                if showsFeedback {
                    effects.append(.showPlayPauseFeedback(isPlaying: false))
                }
                return effects
            }

            return applyPlayRequestWhenUnblocked(
                context: context,
                showsFeedback: showsFeedback
            )
        }
    }

    private mutating func applyPlayRequestWhenUnblocked(
        context: PlaybackControlContext,
        showsFeedback: Bool
    ) -> [PlaybackControlEffect] {
        var effects = cancelGapIfActive()
        effects.append(.clearCueSubtitlePresentationHold)
        if cueAutoPauseState == .reached {
            cueAutoPauseState = .inactive
        }

        if mediaPhase == .seekingInVideo(generation: mediaPhase.pendingGeneration) {
            baseIntent = .playing
            if showsFeedback {
                effects.append(.showPlayPauseFeedback(isPlaying: true))
            }
            return effects
        }

        let effectiveDuration = context.durationSeconds ?? (mediaPhase == .atEnd ? 1.0 : nil)
        let effectiveCurrentTime = mediaPhase == .atEnd
            ? (effectiveDuration ?? 1.0)
            : context.currentTimeSeconds
        let resumeAction = LibraryPlaybackIntentResolver.resumeAction(
            isVideoPlaylist: context.isVideoPlaylist,
            hasNextVideo: context.hasNextVideo,
            autoPlayNextVideoEnabled: context.settings.autoPlayNextVideoEnabled,
            currentTime: effectiveCurrentTime,
            duration: effectiveDuration
        )

        switch resumeAction {
        case .remainPausedAtEnd:
            baseIntent = .paused
            mediaPhase = .atEnd
            return effects

        case .playNextVideo:
            if context.isVideoPlaylist {
                effects.append(.persistNaturalVideoCompletion(preservesPendingPresentation: false))
            }
            effects.append(.advanceToNextVideo)
            return effects

        case .restartFromBeginning:
            mediaPhase = .seekingInVideo(generation: nil)
            baseIntent = .playing
            effects.append(.restartFromBeginning)
            if showsFeedback {
                effects.append(.showPlayPauseFeedback(isPlaying: true))
            }
            return effects

        case .resumeNormalPlayback:
            baseIntent = .playing
            if mediaPhase == .atEnd {
                mediaPhase = .ready
            }
            if mediaPhase == .ready {
                effects.append(.setEnginePaused(false))
            }
            if showsFeedback {
                effects.append(.showPlayPauseFeedback(isPlaying: true))
            }
            return effects
        }
    }

    private mutating func settleEndOfVideoIntentForModalHandoff(
        context: PlaybackControlContext
    ) -> [PlaybackControlEffect] {
        var effects: [PlaybackControlEffect] = []
        if context.isVideoPlaylist {
            effects.append(.persistNaturalVideoCompletion(preservesPendingPresentation: true))
        }
        if context.isVideoPlaylist,
           LibraryPlaybackIntentResolver.completionAction(
               hasNextVideo: context.hasNextVideo,
               autoPlayNextVideoEnabled: context.settings.autoPlayNextVideoEnabled
           ) == .playNextVideo {
            baseIntent = .pendingAutoAdvanceNextVideo
        } else {
            baseIntent = .paused
            if mediaPhase == .ready {
                mediaPhase = .atEnd
            }
        }
        return effects
    }

    private mutating func settleAfterAllSuppressionsCleared(
        context: PlaybackControlContext,
        triggeredByHoldOrScrubRelease: Bool
    ) -> [PlaybackControlEffect] {
        guard activeSuppressions.isEmpty,
              mediaPhase != .idle,
              mediaPhase != .loadFailed
        else {
            return []
        }

        switch baseIntent {
        case .paused:
            return []

        case .pendingAutoAdvanceNextVideo:
            baseIntent = .paused
            if mediaPhase == .ready {
                mediaPhase = .atEnd
            }
            if context.isVideoPlaylist,
               LibraryPlaybackIntentResolver.completionAction(
                   hasNextVideo: context.hasNextVideo,
                   autoPlayNextVideoEnabled: context.settings.autoPlayNextVideoEnabled
               ) == .playNextVideo {
                return [.clearFeedback, .advanceToNextVideo]
            }
            return []

        case .playing:
            if mediaPhase.isOpeningNewVideo {
                return []
            }
            if triggeredByHoldOrScrubRelease && (mediaPhase == .atEnd || context.isAtVideoEnd) {
                baseIntent = .paused
                if mediaPhase == .ready {
                    mediaPhase = .atEnd
                }
                var effects: [PlaybackControlEffect] = []
                if context.isVideoPlaylist {
                    effects.append(.persistNaturalVideoCompletion(preservesPendingPresentation: true))
                }
                if context.isVideoPlaylist,
                   LibraryPlaybackIntentResolver.completionAction(
                       hasNextVideo: context.hasNextVideo,
                       autoPlayNextVideoEnabled: context.settings.autoPlayNextVideoEnabled
                   ) == .playNextVideo {
                    effects.append(.clearFeedback)
                    effects.append(.advanceToNextVideo)
                }
                return effects
            }
            if mediaPhase == .atEnd {
                baseIntent = .paused
                return []
            }
            var effects = cancelGapIfActive()
            effects.append(.clearCueSubtitlePresentationHold)
            if cueAutoPauseState == .reached {
                cueAutoPauseState = .inactive
            }
            if mediaPhase == .ready {
                effects.append(.setEnginePaused(false))
            }
            return effects
        }
    }

    private mutating func clearAllHoldFreezeSources() -> [PlaybackControlEffect] {
        guard isHoldFreezeActive else {
            return []
        }
        activeSuppressions = activeSuppressions.filter { !$0.isHoldFreeze }
        return [.setFeedbackAutoHideSuspended(false)]
    }

    private mutating func removeHoldFreezeSources(
        matching scope: PlaybackHoldReleaseScope
    ) -> Bool {
        switch scope {
        case .keyboard:
            return activeSuppressions.remove(.holdKeyboard) != nil
        case .controller(let input):
            return activeSuppressions.remove(.holdController(input)) != nil
        case .allControllers:
            let beforeCount = activeSuppressions.count
            activeSuppressions = activeSuppressions.filter { source in
                if case .holdController = source {
                    return false
                }
                return true
            }
            return activeSuppressions.count != beforeCount
        case .allHoldFreeze:
            let beforeCount = activeSuppressions.count
            activeSuppressions = activeSuppressions.filter { !$0.isHoldFreeze }
            return activeSuppressions.count != beforeCount
        }
    }

    private mutating func cancelGapIfActive() -> [PlaybackControlEffect] {
        guard autoSwitchGapState.isInGap else {
            return []
        }
        autoSwitchGapState = .nonGap
        return [.cancelAutoSwitchTimer]
    }
}
