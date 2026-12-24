public enum PlaybackMediaPhase: Equatable, Sendable {
    case idle, openingNewVideo(generation: UInt?), seekingInVideo(generation: UInt?), ready, atEnd, loadFailed

    public var isOpeningNewVideo: Bool { if case .openingNewVideo = self { true } else { false } }
    public var isSeekingInVideo: Bool { if case .seekingInVideo = self { true } else { false } }
    public var isPendingPresentation: Bool { isOpeningNewVideo || isSeekingInVideo }

    public var pendingGeneration: UInt? {
        switch self {
        case .openingNewVideo(let g), .seekingInVideo(let g): g
        case .idle, .ready, .atEnd, .loadFailed: nil
        }
    }
}

public enum PlaybackBaseIntent: Equatable, Sendable {
    case paused, playing, pendingAutoAdvanceNextVideo
}

public enum PlaybackHoldControllerInput: Hashable, Sendable, CaseIterable {
    case directionalPadLeft, directionalPadRight, leftThumbstickLeft, leftThumbstickRight, leftTrigger, rightTrigger
}

public enum PlaybackSuppressionSource: Hashable, Sendable {
    case holdKeyboard, holdController(PlaybackHoldControllerInput), timelineScrubbing, playbackOverlay, commandPanel

    public var isControllerHold: Bool { if case .holdController = self { true } else { false } }
    public var isHoldFreeze: Bool { self == .holdKeyboard || isControllerHold }
    public var isModalLayer: Bool { self == .playbackOverlay || self == .commandPanel }
}

public enum PlaybackCueAutoPauseState: Equatable, Sendable {
    case inactive, beforeBoundaryDisarmed, armed, reached
}

public struct PlaybackControlContext: Equatable, Sendable {
    public var isVideoPlaylist, hasNextVideo, isCueQueue, hasNextCue: Bool
    public var autoPlayNextVideoEnabled, autoPauseAfterCueFinishesEnabled, autoSwitchToNextCuesEnabled: Bool
    public var autoSwitchGapMilliseconds: Int
    public var currentTimeSeconds: Double
    public var durationSeconds: Double?
    public var matchesActiveCuePosition: Bool

    public init(
        isVideoPlaylist: Bool = false, hasNextVideo: Bool = false,
        isCueQueue: Bool = false, hasNextCue: Bool = false,
        autoPlayNextVideoEnabled: Bool = true, autoPauseAfterCueFinishesEnabled: Bool = true,
        autoSwitchToNextCuesEnabled: Bool = false, autoSwitchGapMilliseconds: Int = 1_000,
        currentTimeSeconds: Double = 0, durationSeconds: Double? = nil, matchesActiveCuePosition: Bool = true
    ) {
        self.isVideoPlaylist = isVideoPlaylist
        self.hasNextVideo = isVideoPlaylist && hasNextVideo
        self.isCueQueue = !isVideoPlaylist && isCueQueue
        self.hasNextCue = !isVideoPlaylist && isCueQueue && hasNextCue
        self.autoPlayNextVideoEnabled = autoPlayNextVideoEnabled
        self.autoPauseAfterCueFinishesEnabled = autoPauseAfterCueFinishesEnabled
        self.autoSwitchToNextCuesEnabled = autoPauseAfterCueFinishesEnabled && autoSwitchToNextCuesEnabled
        self.autoSwitchGapMilliseconds = max(0, autoSwitchGapMilliseconds)
        self.currentTimeSeconds = currentTimeSeconds
        self.durationSeconds = durationSeconds
        self.matchesActiveCuePosition = matchesActiveCuePosition
    }

    public var isAtVideoEnd: Bool {
        LibraryPlaybackIntentResolver.isAtVideoEnd(currentTime: currentTimeSeconds, duration: durationSeconds)
    }
}

public enum PlaybackControlEffect: Equatable, Sendable {
    case setEnginePaused(Bool), flushPlaybackHistory
    case persistNaturalVideoCompletion(preservesPendingPresentation: Bool)
    case advanceToNextVideo, restartFromBeginning, openSelectedItemFromIdle
    case showPlayPauseFeedback(isPlaying: Bool), setFeedbackAutoHideSuspended(Bool), clearFeedback
    case holdCueSubtitlePresentation(endMilliseconds: Int), clearCueSubtitlePresentationHold
    case updateEngineAutoPauseBoundary(PlaybackAutoStopBoundary?, armActiveSession: Bool)
    case scheduleAutoSwitchTimer(lockedGapMilliseconds: Int), cancelAutoSwitchTimer, advanceToNextCueAutoSwitch
    case resetPresentationForStoppedPlayback
}

public struct PlaybackControlState: Equatable, Sendable {
    public private(set) var mediaPhase: PlaybackMediaPhase = .idle
    public private(set) var baseIntent: PlaybackBaseIntent = .paused
    public private(set) var activeSuppressions: Set<PlaybackSuppressionSource> = []
    public private(set) var cueAutoPauseBoundary: PlaybackAutoStopBoundary?
    public private(set) var cueAutoPauseState: PlaybackCueAutoPauseState = .inactive
    public private(set) var lockedAutoSwitchGapMilliseconds: Int?

    public init() {}

    // MARK: - Derived Read-Only Truth

    public var shouldEngineRun: Bool { mediaPhase == .ready && baseIntent == .playing && activeSuppressions.isEmpty }
    public var shouldPauseAfterFirstFrame: Bool { baseIntent != .playing || !activeSuppressions.isEmpty }
    public var isOpeningNewVideo: Bool { mediaPhase.isOpeningNewVideo }
    public var isPendingPresentation: Bool { mediaPhase.isPendingPresentation }
    public var pendingGeneration: UInt? { mediaPhase.pendingGeneration }
    public var isPlayerEmpty: Bool { mediaPhase == .loadFailed }
    public var isHoldFreezeActive: Bool { activeSuppressions.contains(where: \.isHoldFreeze) }
    public var isTimelineScrubbing: Bool { activeSuppressions.contains(.timelineScrubbing) }

    public var displayedIsPlaying: Bool {
        switch mediaPhase {
        case .openingNewVideo, .seekingInVideo, .ready: baseIntent == .playing && activeSuppressions.isEmpty
        case .idle, .atEnd, .loadFailed: false
        }
    }

    public func resumesPlaybackOnDismiss(of layer: PlaybackSuppressionSource) -> Bool {
        activeSuppressions == [layer] && mediaPhase != .idle && mediaPhase != .loadFailed && baseIntent != .paused
    }

    // MARK: - Media Lifecycle

    @discardableResult public mutating func beginOpenNewVideo(expectsPausedFirstFrame: Bool = false) -> [PlaybackControlEffect] {
        let effects = cancelAutoSwitchGap()
        activeSuppressions.remove(.timelineScrubbing)
        mediaPhase = .openingNewVideo(generation: nil)
        baseIntent = (expectsPausedFirstFrame && activeSuppressions.isEmpty) ? .paused : .playing
        if cueAutoPauseState == .reached {
            cueAutoPauseState = .inactive
            return effects + [.clearCueSubtitlePresentationHold]
        }
        return effects
    }

    @discardableResult public mutating func beginSeekInVideo(targetIntent: PlaybackBaseIntent? = nil) -> [PlaybackControlEffect] {
        guard mediaPhase != .loadFailed else { return [] }
        if let targetIntent { baseIntent = targetIntent }
        else if baseIntent == .pendingAutoAdvanceNextVideo { baseIntent = .paused }
        mediaPhase = .seekingInVideo(generation: nil)
        return clearReachedCueAndGap()
    }

    public mutating func bindPresentationGeneration(_ generation: UInt) {
        switch mediaPhase {
        case .openingNewVideo: mediaPhase = .openingNewVideo(generation: generation)
        case .seekingInVideo: mediaPhase = .seekingInVideo(generation: generation)
        case .idle, .ready, .atEnd, .loadFailed: break
        }
    }

    public mutating func cancelPendingPresentation() {
        if mediaPhase.isPendingPresentation { mediaPhase = .ready }
    }

    @discardableResult public mutating func commitPresentation(
        generation: UInt, enginePlaying: Bool, isAtVideoEnd: Bool = false
    ) -> [PlaybackControlEffect] {
        guard mediaPhase.pendingGeneration == generation else { return [] }
        let wantsRun = baseIntent == .playing && activeSuppressions.isEmpty
        mediaPhase = (!wantsRun && isAtVideoEnd) ? .atEnd : .ready
        return enginePlaying == shouldEngineRun ? [] : [.setEnginePaused(!shouldEngineRun)]
    }

    @discardableResult public mutating func finishNaturalPlayback(context: PlaybackControlContext) -> [PlaybackControlEffect] {
        guard mediaPhase != .idle, mediaPhase != .loadFailed, mediaPhase != .atEnd else { return [] }
        let wasPlayingUnblocked = baseIntent == .playing && activeSuppressions.isEmpty
        var effects = clearReachedCueAndGap()
        mediaPhase = .atEnd
        if wasPlayingUnblocked {
            effects += settleEndOfVideoCompletion(context: context, preservesPendingPresentation: false, defersForModal: false)
        }
        return effects
    }

    @discardableResult public mutating func resetPlayback(forLoadFailure: Bool) -> [PlaybackControlEffect] {
        var effects: [PlaybackControlEffect] = (!forLoadFailure && isHoldFreezeActive)
            ? [.setFeedbackAutoHideSuspended(false)] : []
        effects += cancelAutoSwitchGap()
        if forLoadFailure { activeSuppressions.remove(.timelineScrubbing) } else { activeSuppressions.removeAll() }
        mediaPhase = forLoadFailure ? .loadFailed : .idle
        baseIntent = .paused
        cueAutoPauseBoundary = nil
        cueAutoPauseState = .inactive
        return effects + [
            .clearCueSubtitlePresentationHold,
            .updateEngineAutoPauseBoundary(nil, armActiveSession: false),
            .resetPresentationForStoppedPlayback
        ]
    }

    // MARK: - Play / Pause Commands

    @discardableResult public mutating func togglePlayPause(
        context: PlaybackControlContext, showsFeedback: Bool
    ) -> [PlaybackControlEffect] {
        switch mediaPhase {
        case .openingNewVideo, .loadFailed:
            return []
        case .idle:
            return showsFeedback ? [.openSelectedItemFromIdle, .showPlayPauseFeedback(isPlaying: true)] : [.openSelectedItemFromIdle]
        case .seekingInVideo, .ready, .atEnd:
            if isHoldFreezeActive {
                let effects = clearAllHoldFreezeSources()
                guard activeSuppressions.isEmpty else { baseIntent = .playing; return effects }
                return effects + applyPlayRequestWhenUnblocked(context: context, showsFeedback: showsFeedback)
            }
            guard activeSuppressions.isEmpty else { return [] }
            if baseIntent == .playing && mediaPhase != .atEnd {
                return pauseMedia(forceEnginePauseWhenReady: false, showsFeedback: showsFeedback)
            }
            return applyPlayRequestWhenUnblocked(context: context, showsFeedback: showsFeedback)
        }
    }

    @discardableResult public mutating func pauseExplicit() -> [PlaybackControlEffect] {
        let effects = clearAllHoldFreezeSources()
        guard mediaPhase != .loadFailed, mediaPhase != .idle else { return effects }
        return effects + pauseMedia(forceEnginePauseWhenReady: true, showsFeedback: false)
    }

    @discardableResult public mutating func resumeExplicit(context: PlaybackControlContext) -> [PlaybackControlEffect] {
        var effects = clearAllHoldFreezeSources()
        guard mediaPhase != .loadFailed, mediaPhase != .idle else { return effects }
        effects += clearReachedCueAndGap()
        guard activeSuppressions.isEmpty else {
            if !mediaPhase.isOpeningNewVideo, mediaPhase != .atEnd { baseIntent = .playing }
            return effects
        }
        return effects + applyPlayRequestWhenUnblocked(context: context, showsFeedback: false)
    }

    // MARK: - Temporary Suppressions

    @discardableResult public mutating func beginHoldFreeze(_ source: PlaybackSuppressionSource) -> [PlaybackControlEffect] {
        guard source.isHoldFreeze, mediaPhase != .idle else { return [] }
        let wasHoldFreezeActive = isHoldFreezeActive
        let wasEngineRunning = shouldEngineRun
        activeSuppressions.insert(source)
        guard !wasHoldFreezeActive else { return [] }
        return cancelAutoSwitchGap()
            + [.clearCueSubtitlePresentationHold, .setFeedbackAutoHideSuspended(true)]
            + (wasEngineRunning ? [.setEnginePaused(true)] : [])
    }

    public mutating func markHoldFreezeSwitchedItem() {
        if isHoldFreezeActive, mediaPhase != .loadFailed, mediaPhase != .idle { baseIntent = .playing }
    }

    @discardableResult public mutating func endHoldFreeze(
        matching predicate: (PlaybackSuppressionSource) -> Bool = \.isHoldFreeze,
        context: PlaybackControlContext
    ) -> [PlaybackControlEffect] {
        let wasHoldFreezeActive = isHoldFreezeActive
        let beforeCount = activeSuppressions.count
        activeSuppressions = activeSuppressions.filter { !($0.isHoldFreeze && predicate($0)) }
        guard activeSuppressions.count != beforeCount else { return [] }
        var effects: [PlaybackControlEffect] = (wasHoldFreezeActive && !isHoldFreezeActive)
            ? [.setFeedbackAutoHideSuspended(false)] : []
        if activeSuppressions.isEmpty {
            effects += settleAfterAllSuppressionsCleared(context: context, triggeredByHoldOrScrubRelease: true)
        }
        return effects
    }

    @discardableResult public mutating func cancelHoldFreeze() -> [PlaybackControlEffect] {
        let effects = clearAllHoldFreezeSources()
        if activeSuppressions.isEmpty && (baseIntent == .pendingAutoAdvanceNextVideo || mediaPhase == .atEnd) {
            baseIntent = .paused
        }
        return effects
    }

    @discardableResult public mutating func beginTimelineScrubbing() -> [PlaybackControlEffect] {
        guard !isTimelineScrubbing, mediaPhase != .loadFailed, mediaPhase != .idle, !mediaPhase.isOpeningNewVideo else {
            return []
        }
        let wasEngineRunning = shouldEngineRun
        activeSuppressions.insert(.timelineScrubbing)
        return clearReachedCueAndGap() + (wasEngineRunning ? [.setEnginePaused(true)] : [])
    }

    @discardableResult public mutating func endTimelineScrubbing(
        targetIsAtVideoEnd: Bool, context: PlaybackControlContext
    ) -> [PlaybackControlEffect] {
        activeSuppressions.remove(.timelineScrubbing)
        guard mediaPhase != .loadFailed, mediaPhase != .idle else { return [] }
        var effects = clearReachedCueAndGap()
        if !activeSuppressions.isEmpty {
            if baseIntent == .playing && targetIsAtVideoEnd {
                effects += settleEndOfVideoCompletion(
                    context: context, preservesPendingPresentation: true, defersForModal: true,
                    persistsCompletion: context.isVideoPlaylist, setsAtEndWhenPaused: false
                )
            }
        } else if baseIntent == .pendingAutoAdvanceNextVideo {
            return effects + settleAfterAllSuppressionsCleared(context: context, triggeredByHoldOrScrubRelease: true)
        } else if baseIntent == .playing && targetIsAtVideoEnd {
            let endEffects = settleEndOfVideoCompletion(
                context: context, preservesPendingPresentation: true, defersForModal: false, setsAtEndWhenPaused: false
            )
            effects += endEffects
            if endEffects.contains(.advanceToNextVideo) { return effects }
        }
        mediaPhase = .seekingInVideo(generation: nil)
        return effects
    }

    @discardableResult public mutating func cancelTimelineScrubbing(context: PlaybackControlContext) -> [PlaybackControlEffect] {
        guard activeSuppressions.remove(.timelineScrubbing) != nil, activeSuppressions.isEmpty else { return [] }
        return settleAfterAllSuppressionsCleared(context: context, triggeredByHoldOrScrubRelease: false)
    }

    @discardableResult public mutating func openModalLayer(
        _ source: PlaybackSuppressionSource, context: PlaybackControlContext
    ) -> [PlaybackControlEffect] {
        guard source.isModalLayer, mediaPhase != .idle, !activeSuppressions.contains(source) else { return [] }
        let wasEngineRunning = shouldEngineRun
        var effects: [PlaybackControlEffect] = []
        if isHoldFreezeActive {
            effects += clearAllHoldFreezeSources()
            if baseIntent == .playing, mediaPhase != .loadFailed, !mediaPhase.isOpeningNewVideo,
               mediaPhase == .atEnd || context.isAtVideoEnd {
                effects += settleEndOfVideoCompletion(
                    context: context, preservesPendingPresentation: true,
                    defersForModal: true, persistsCompletion: context.isVideoPlaylist
                )
            }
        }
        activeSuppressions.insert(source)
        effects += cancelAutoSwitchGap()
        if wasEngineRunning {
            effects += [.clearCueSubtitlePresentationHold, .setEnginePaused(true), .flushPlaybackHistory]
        }
        return effects
    }

    @discardableResult public mutating func dismissModalLayer(
        _ source: PlaybackSuppressionSource, settlesPlayback: Bool, context: PlaybackControlContext
    ) -> [PlaybackControlEffect] {
        guard source.isModalLayer, activeSuppressions.remove(source) != nil else { return [] }
        guard settlesPlayback else {
            if activeSuppressions.isEmpty && (baseIntent == .pendingAutoAdvanceNextVideo || mediaPhase == .atEnd) {
                baseIntent = .paused
            }
            return []
        }
        guard activeSuppressions.isEmpty else { return [] }
        return settleAfterAllSuppressionsCleared(context: context, triggeredByHoldOrScrubRelease: false)
    }

    // MARK: - Cue Auto-Pause & Auto-Switch

    @discardableResult public mutating func activateCueAutoStopBoundary(
        _ boundary: PlaybackAutoStopBoundary?, autoPauseEnabled: Bool
    ) -> [PlaybackControlEffect] {
        guard boundary == nil || mediaPhase != .loadFailed else { return [] }
        let effects = cancelAutoSwitchGap()
        cueAutoPauseBoundary = boundary
        cueAutoPauseState = boundary == nil ? .inactive : (autoPauseEnabled ? .armed : .beforeBoundaryDisarmed)
        return effects + [.updateEngineAutoPauseBoundary(autoPauseEnabled ? boundary : nil, armActiveSession: false)]
    }

    @discardableResult public mutating func handleCueAutoStopBoundaryReached(
        endMilliseconds: Int, context: PlaybackControlContext
    ) -> [PlaybackControlEffect] {
        guard cueAutoPauseState == .armed, shouldEngineRun,
              cueAutoPauseBoundary?.endMilliseconds == endMilliseconds,
              context.matchesActiveCuePosition, context.autoPauseAfterCueFinishesEnabled
        else { return [] }
        cueAutoPauseState = .reached
        baseIntent = .paused
        var effects: [PlaybackControlEffect] = [.holdCueSubtitlePresentation(endMilliseconds: endMilliseconds)]
        if context.autoSwitchToNextCuesEnabled, context.isCueQueue, context.hasNextCue,
           !activeSuppressions.contains(where: \.isModalLayer) {
            lockedAutoSwitchGapMilliseconds = context.autoSwitchGapMilliseconds
            effects.append(.scheduleAutoSwitchTimer(lockedGapMilliseconds: context.autoSwitchGapMilliseconds))
        }
        return effects
    }

    @discardableResult public mutating func handleAutoSwitchTimerFired(
        lockedGapMilliseconds: Int, context: PlaybackControlContext
    ) -> [PlaybackControlEffect] {
        guard lockedAutoSwitchGapMilliseconds == lockedGapMilliseconds else { return [] }
        lockedAutoSwitchGapMilliseconds = nil
        guard cueAutoPauseState == .reached, baseIntent == .paused, mediaPhase == .ready, activeSuppressions.isEmpty,
              context.matchesActiveCuePosition, context.autoPauseAfterCueFinishesEnabled,
              context.autoSwitchToNextCuesEnabled, context.isCueQueue, context.hasNextCue
        else { return [] }
        cueAutoPauseState = .inactive
        return [.advanceToNextCueAutoSwitch]
    }

    public mutating func handlePlaybackTimeAdvanced(currentMilliseconds: Int, autoPauseEnabled: Bool) {
        guard let boundary = cueAutoPauseBoundary, cueAutoPauseState == .beforeBoundaryDisarmed,
              !autoPauseEnabled, shouldEngineRun, currentMilliseconds >= boundary.endMilliseconds
        else { return }
        cueAutoPauseState = .inactive
    }

    @discardableResult public mutating func handleCueSeekInteractionBegan() -> [PlaybackControlEffect] { clearReachedCueAndGap() }

    @discardableResult public mutating func handleCueSeekCommitted(
        targetMilliseconds: Int, autoPauseEnabled: Bool
    ) -> [PlaybackControlEffect] {
        guard mediaPhase != .loadFailed else { return [] }
        let effects = cancelAutoSwitchGap() + [.clearCueSubtitlePresentationHold]
        if let boundary = cueAutoPauseBoundary, max(0, targetMilliseconds) < boundary.endMilliseconds {
            cueAutoPauseState = autoPauseEnabled ? .armed : .beforeBoundaryDisarmed
        } else {
            cueAutoPauseState = .inactive
        }
        return effects
    }

    @discardableResult public mutating func handleAutoPauseSettingChanged(
        isEnabled: Bool, matchesActiveCuePosition: Bool, currentMilliseconds: Int?
    ) -> [PlaybackControlEffect] {
        if !isEnabled {
            let effects = cancelAutoSwitchGap()
            if cueAutoPauseState == .armed { cueAutoPauseState = .beforeBoundaryDisarmed }
            return effects + [.updateEngineAutoPauseBoundary(nil, armActiveSession: false)]
        }
        guard let boundary = cueAutoPauseBoundary else { return [] }
        let isBeforeBoundary = isTimelineScrubbing || mediaPhase.isOpeningNewVideo
            || currentMilliseconds.map { $0 < boundary.endMilliseconds } ?? true
        let isEligible = (cueAutoPauseState == .beforeBoundaryDisarmed || cueAutoPauseState == .armed)
            && matchesActiveCuePosition && mediaPhase != .idle && mediaPhase != .loadFailed && isBeforeBoundary
        guard isEligible else {
            if cueAutoPauseState != .reached { cueAutoPauseState = .inactive }
            return [.updateEngineAutoPauseBoundary(boundary, armActiveSession: false)]
        }
        cueAutoPauseState = isTimelineScrubbing ? .beforeBoundaryDisarmed : .armed
        return [.updateEngineAutoPauseBoundary(boundary, armActiveSession: !isTimelineScrubbing)]
    }

    public mutating func handleEngineFailedToArmAutoPauseBoundary() {
        if cueAutoPauseState == .armed { cueAutoPauseState = .inactive }
    }

    @discardableResult public mutating func cancelAutoSwitchGap() -> [PlaybackControlEffect] {
        guard lockedAutoSwitchGapMilliseconds != nil else { return [] }
        lockedAutoSwitchGapMilliseconds = nil
        return [.cancelAutoSwitchTimer]
    }

    // MARK: - Private Helpers

    private mutating func pauseMedia(forceEnginePauseWhenReady: Bool, showsFeedback: Bool) -> [PlaybackControlEffect] {
        let wasRunning = shouldEngineRun
        baseIntent = .paused
        return cancelAutoSwitchGap()
            + [.clearCueSubtitlePresentationHold]
            + ((wasRunning || (forceEnginePauseWhenReady && mediaPhase == .ready)) ? [.setEnginePaused(true)] : [])
            + [.flushPlaybackHistory]
            + (showsFeedback ? [.showPlayPauseFeedback(isPlaying: false)] : [])
    }

    private mutating func applyPlayRequestWhenUnblocked(
        context: PlaybackControlContext, showsFeedback: Bool
    ) -> [PlaybackControlEffect] {
        var effects = clearReachedCueAndGap()
        if mediaPhase.isSeekingInVideo {
            baseIntent = .playing
            return effects + (showsFeedback ? [.showPlayPauseFeedback(isPlaying: true)] : [])
        }
        let duration = context.durationSeconds ?? (mediaPhase == .atEnd ? 1.0 : nil)
        let time = mediaPhase == .atEnd ? (duration ?? 1.0) : context.currentTimeSeconds
        switch LibraryPlaybackIntentResolver.resumeAction(
            isVideoPlaylist: context.isVideoPlaylist, hasNextVideo: context.hasNextVideo,
            autoPlayNextVideoEnabled: context.autoPlayNextVideoEnabled, currentTime: time, duration: duration
        ) {
        case .remainPausedAtEnd:
            baseIntent = .paused
            mediaPhase = .atEnd
        case .playNextVideo:
            if context.isVideoPlaylist { effects.append(.persistNaturalVideoCompletion(preservesPendingPresentation: false)) }
            effects.append(.advanceToNextVideo)
        case .restartFromBeginning:
            mediaPhase = .seekingInVideo(generation: nil)
            baseIntent = .playing
            effects += [.restartFromBeginning] + (showsFeedback ? [.showPlayPauseFeedback(isPlaying: true)] : [])
        case .resumeNormalPlayback:
            baseIntent = .playing
            if mediaPhase == .atEnd { mediaPhase = .ready }
            if mediaPhase == .ready { effects.append(.setEnginePaused(false)) }
            if showsFeedback { effects.append(.showPlayPauseFeedback(isPlaying: true)) }
        }
        return effects
    }

    private mutating func settleEndOfVideoCompletion(
        context: PlaybackControlContext, preservesPendingPresentation: Bool, defersForModal: Bool,
        persistsCompletion: Bool = true, setsAtEndWhenPaused: Bool = true
    ) -> [PlaybackControlEffect] {
        let effects: [PlaybackControlEffect] = persistsCompletion
            ? [.persistNaturalVideoCompletion(preservesPendingPresentation: preservesPendingPresentation)] : []
        let advances = context.isVideoPlaylist && LibraryPlaybackIntentResolver.completionAction(
            hasNextVideo: context.hasNextVideo, autoPlayNextVideoEnabled: context.autoPlayNextVideoEnabled
        ) == .playNextVideo
        if defersForModal {
            baseIntent = advances ? .pendingAutoAdvanceNextVideo : .paused
            if !advances && setsAtEndWhenPaused && mediaPhase == .ready { mediaPhase = .atEnd }
            return effects
        }
        baseIntent = .paused
        if advances {
            mediaPhase = .atEnd
            return effects + [.clearFeedback, .advanceToNextVideo]
        }
        if setsAtEndWhenPaused && mediaPhase == .ready { mediaPhase = .atEnd }
        return effects
    }

    private mutating func settleAfterAllSuppressionsCleared(
        context: PlaybackControlContext, triggeredByHoldOrScrubRelease: Bool
    ) -> [PlaybackControlEffect] {
        guard activeSuppressions.isEmpty, mediaPhase != .idle, mediaPhase != .loadFailed else { return [] }
        switch baseIntent {
        case .paused:
            return []
        case .pendingAutoAdvanceNextVideo:
            return settleEndOfVideoCompletion(
                context: context, preservesPendingPresentation: true, defersForModal: false, persistsCompletion: false
            )
        case .playing:
            if mediaPhase.isOpeningNewVideo { return [] }
            if triggeredByHoldOrScrubRelease && (mediaPhase == .atEnd || context.isAtVideoEnd) {
                return settleEndOfVideoCompletion(
                    context: context, preservesPendingPresentation: true,
                    defersForModal: false, persistsCompletion: context.isVideoPlaylist
                )
            }
            if mediaPhase == .atEnd { baseIntent = .paused; return [] }
            return clearReachedCueAndGap() + (mediaPhase == .ready ? [.setEnginePaused(false)] : [])
        }
    }

    private mutating func clearReachedCueAndGap() -> [PlaybackControlEffect] {
        let effects = cancelAutoSwitchGap()
        if cueAutoPauseState == .reached { cueAutoPauseState = .inactive }
        return effects + [.clearCueSubtitlePresentationHold]
    }

    private mutating func clearAllHoldFreezeSources() -> [PlaybackControlEffect] {
        guard isHoldFreezeActive else { return [] }
        activeSuppressions = activeSuppressions.filter { !$0.isHoldFreeze }
        return [.setFeedbackAutoHideSuspended(false)]
    }
}
