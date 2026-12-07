public enum LibraryPlaybackCompletionAction: Equatable, Sendable {
    case remainAtEnd
    case playNextVideo
}

public enum PlaybackResumeAtEndAction: Equatable, Sendable {
    case resumeNormalPlayback
    case playNextVideo
    case restartFromBeginning
    case remainPausedAtEnd
}

public enum LibraryPlaybackIntentResolver {
    public static func startPositionMilliseconds(
        history: LibraryPlaybackHistory?
    ) -> Int {
        guard let history else {
            return 0
        }

        let positionMilliseconds = max(0, history.positionMilliseconds)
        guard let duration = history.duration,
              duration.isFinite,
              duration > 0
        else {
            return positionMilliseconds
        }

        let durationMilliseconds = (duration * 1_000).rounded(.down)
        guard durationMilliseconds.isFinite,
              durationMilliseconds > 0
        else {
            return positionMilliseconds
        }

        return Double(positionMilliseconds) >= durationMilliseconds
            ? 0
            : positionMilliseconds
    }

    public static func isAtVideoEnd(
        currentTime: Double,
        duration: Double?
    ) -> Bool {
        guard currentTime.isFinite,
              let duration,
              duration.isFinite,
              duration > 0
        else {
            return false
        }

        let positionMilliseconds = max(0, (currentTime * 1_000).rounded(.down))
        let durationMilliseconds = (duration * 1_000).rounded(.down)
        guard durationMilliseconds.isFinite,
              durationMilliseconds > 0
        else {
            return false
        }

        return positionMilliseconds >= durationMilliseconds
    }

    public static func completionAction(
        hasNextVideo: Bool,
        autoPlayNextVideoEnabled: Bool = true
    ) -> LibraryPlaybackCompletionAction {
        (autoPlayNextVideoEnabled && hasNextVideo) ? .playNextVideo : .remainAtEnd
    }

    public static func shouldRestartFromBeginningOnPlay(
        hasNextVideo: Bool,
        autoPlayNextVideoEnabled: Bool = true,
        currentTime: Double,
        duration: Double?
    ) -> Bool {
        resumeAction(
            isVideoPlaylist: true,
            hasNextVideo: hasNextVideo,
            autoPlayNextVideoEnabled: autoPlayNextVideoEnabled,
            currentTime: currentTime,
            duration: duration
        ) == .restartFromBeginning
    }

    public static func resumeAction(
        isVideoPlaylist: Bool,
        hasNextVideo: Bool,
        autoPlayNextVideoEnabled: Bool,
        currentTime: Double,
        duration: Double?
    ) -> PlaybackResumeAtEndAction {
        guard isAtVideoEnd(currentTime: currentTime, duration: duration) else {
            return .resumeNormalPlayback
        }
        guard isVideoPlaylist, autoPlayNextVideoEnabled else {
            return .remainPausedAtEnd
        }
        return hasNextVideo ? .playNextVideo : .restartFromBeginning
    }

    public static func shouldMarkPlaybackCompleted(
        positionMilliseconds: Int,
        duration: Double?,
        finishMetadata: SubtitlePlaybackFinishMetadata?
    ) -> Bool {
        guard let duration,
              duration.isFinite,
              duration > 0,
              let finishPointMilliseconds = SubtitlePlaybackFinishMetadata.finishPointMilliseconds(
                metadata: finishMetadata,
                videoDuration: duration
              )
        else {
            return false
        }

        return positionMilliseconds >= finishPointMilliseconds
    }
}
