import Foundation
import SwiftUI
import CueSeekerPlayback

enum ExcerptFeedbackState {
    case removed
    case unavailable
}

enum PlaybackNavigationFeedbackKind: Equatable {
    case search
    case video
    case excerpt
}

struct PlaybackNavigationFeedbackSession: Equatable {
    let kind: PlaybackNavigationFeedbackKind
    let direction: SearchResultNavigationDirection
    var count: Int
}

struct PlaybackFeedback: Identifiable, Equatable {
    private static let loadingID = UUID()

    let id: UUID
    let icon: AppIcon?
    let iconWeight: AppIconWeight?
    let showsSpinner: Bool
    let text: String?
    let secondaryText: String?

    init(
        id: UUID = UUID(),
        icon: AppIcon? = nil,
        iconWeight: AppIconWeight? = nil,
        showsSpinner: Bool = false,
        text: String?,
        secondaryText: String? = nil
    ) {
        self.id = id
        self.icon = icon
        self.iconWeight = iconWeight
        self.showsSpinner = showsSpinner
        self.text = text
        self.secondaryText = secondaryText
    }

    static var loading: PlaybackFeedback {
        PlaybackFeedback(
            id: loadingID,
            showsSpinner: true,
            text: L("playback.hud.loading")
        )
    }
}

@MainActor
extension PlaybackViewModel {
    func showSubtitleCopyFeedback(copied: Bool) {
        showFeedback(
            PlaybackFeedback(
                icon: copied ? .copy : .warning,
                text: copied ? L("playback.hud.cue_text_copied") : L("playback.hud.no_subtitle")
            ),
            durationMilliseconds: copied ? 1_500 : 3_000
        )
    }

    func showCollageFeedback(_ event: PlaybackCollageFeedbackEvent) {
        switch event {
        case .noCueSelected:
            showFeedback(
                PlaybackFeedback(
                    icon: .warning,
                    text: L("playback.hud.collage_no_cue_selected")
                ),
                durationMilliseconds: 3_000
            )
        case .notReady:
            showFeedback(
                PlaybackFeedback(
                    icon: .warning,
                    text: L("playback.hud.collage_not_ready")
                ),
                durationMilliseconds: 3_000
            )
        case .copyFailed:
            showFeedback(
                PlaybackFeedback(
                    icon: .warning,
                    text: L("playback.hud.copy_failed")
                ),
                durationMilliseconds: 3_000
            )
        case .exportFailed:
            showFeedback(
                PlaybackFeedback(
                    icon: .warning,
                    text: L("playback.hud.export_failed")
                ),
                durationMilliseconds: 3_000
            )
        case .copySucceeded:
            showFeedback(
                PlaybackFeedback(
                    icon: .copy,
                    text: L("playback.hud.collage_copied")
                ),
                durationMilliseconds: 1_500
            )
        case .exportSucceeded:
            showFeedback(
                PlaybackFeedback(
                    icon: .export,
                    text: L("playback.hud.collage_exported")
                ),
                durationMilliseconds: 1_500
            )
        }
    }

    func showSelectedTextCopyFeedback(copied: Bool) {
        showFeedback(
            PlaybackFeedback(
                icon: copied ? .copy : .warning,
                text: copied ? L("playback.hud.selected_text_copied") : L("playback.hud.copy_failed")
            ),
            durationMilliseconds: copied ? 1_500 : 3_000
        )
    }

    func showAutoPauseFeedback() {
        showFeedback(
            PlaybackFeedback(
                icon: .pause,
                iconWeight: .fill,
                text: L("playback.hud.auto_pause")
            )
        )
    }

    func showSubtitleMarkdownLinkCopyFeedback(copied: Bool) {
        showFeedback(
            PlaybackFeedback(
                icon: copied ? .copy : .warning,
                text: copied ? L("playback.hud.deep_link_copied") : L("playback.hud.no_subtitle")
            ),
            durationMilliseconds: copied ? 1_500 : 3_000
        )
    }

    /// A `Save to Excerpt` result on the playback page and in the Command Panel.
    /// The sentence is the registry's, the same one the Workbench shows in a
    /// Toast; only the container differs, and every outcome wears the same
    /// bookmark.
    func showExcerptSaveFeedback(
        message: String,
        icon: AppIcon? = .bookmarkSimple,
        iconWeight: AppIconWeight? = .fill,
        durationMilliseconds: UInt64 = 1_500
    ) {
        showFeedback(
            PlaybackFeedback(
                icon: icon,
                iconWeight: iconWeight,
                text: message
            ),
            durationMilliseconds: durationMilliseconds
        )
    }

    func showExcerptFeedback(_ state: ExcerptFeedbackState) {
        let feedback: PlaybackFeedback = switch state {
        case .removed:
            PlaybackFeedback(
                icon: .bookmarkSimple,
                text: L("playback.hud.excerpt_removed")
            )
        case .unavailable:
            PlaybackFeedback(
                icon: .warning,
                text: L("playback.hud.no_subtitle")
            )
        }

        let duration: UInt64 = switch state {
        case .removed: 1_500
        case .unavailable: 3_000
        }

        showFeedback(feedback, durationMilliseconds: duration)
    }

    func showPlayPauseFeedback(isPlaying: Bool) {
        showFeedback(
            PlaybackFeedback(
                icon: isPlaying ? .play : .pause,
                iconWeight: .fill,
                text: isPlaying ? L("playback.play") : L("playback.pause")
            )
        )
    }

    static func formattedPlaylistNavigationProgress(
        position: Int?,
        totalCount: Int?
    ) -> String? {
        guard let position, let totalCount, position > 0, totalCount > 0 else {
            return nil
        }
        return "\(min(position, totalCount))/\(totalCount)"
    }

    static func navigationFeedbackPrimaryText(
        kind: PlaybackNavigationFeedbackKind,
        direction: SearchResultNavigationDirection,
        hasResult: Bool,
        consecutiveCount: Int
    ) -> String {
        switch (kind, direction, hasResult) {
        case (.search, .previous, true):
            return consecutiveCount >= 2
                ? L("playback.hud.previous_result.multiple", consecutiveCount)
                : L("playback.hud.previous_result")
        case (.search, .next, true):
            return consecutiveCount >= 2
                ? L("playback.hud.next_result.multiple", consecutiveCount)
                : L("playback.hud.next_result")
        case (.search, .previous, false):
            return L("playback.hud.first_result")
        case (.search, .next, false):
            return L("playback.hud.last_result")
        case (.video, .previous, true):
            return consecutiveCount >= 2
                ? L("playback.hud.previous_video.multiple", consecutiveCount)
                : L("playback.hud.previous_video")
        case (.video, .next, true):
            return consecutiveCount >= 2
                ? L("playback.hud.next_video.multiple", consecutiveCount)
                : L("playback.hud.next_video")
        case (.video, .previous, false):
            return L("playback.hud.first_video")
        case (.video, .next, false):
            return L("playback.hud.last_video")
        case (.excerpt, .previous, true):
            return consecutiveCount >= 2
                ? L("playback.hud.previous_excerpt.multiple", consecutiveCount)
                : L("playback.hud.previous_excerpt")
        case (.excerpt, .next, true):
            return consecutiveCount >= 2
                ? L("playback.hud.next_excerpt.multiple", consecutiveCount)
                : L("playback.hud.next_excerpt")
        case (.excerpt, .previous, false):
            return L("playback.hud.first_excerpt")
        case (.excerpt, .next, false):
            return L("playback.hud.last_excerpt")
        }
    }

    private func showNavigationFeedback(
        kind: PlaybackNavigationFeedbackKind,
        direction: SearchResultNavigationDirection,
        hasResult: Bool,
        position: Int?,
        totalCount: Int?
    ) {
        let consecutiveCount: Int
        if hasResult {
            if let activeSession = activeNavigationFeedbackSession,
               activeSession.kind == kind,
               activeSession.direction == direction {
                consecutiveCount = activeSession.count + 1
            } else {
                consecutiveCount = 1
            }
        } else {
            consecutiveCount = 0
        }

        showFeedback(
            PlaybackFeedback(
                icon: direction == .previous ? .caretLeft : .caretRight,
                text: Self.navigationFeedbackPrimaryText(
                    kind: kind,
                    direction: direction,
                    hasResult: hasResult,
                    consecutiveCount: consecutiveCount
                ),
                secondaryText: Self.formattedPlaylistNavigationProgress(
                    position: position,
                    totalCount: totalCount
                )
            ),
            durationMilliseconds: 1_000,
            navigationSession: hasResult
                ? PlaybackNavigationFeedbackSession(
                    kind: kind,
                    direction: direction,
                    count: consecutiveCount
                )
                : nil
        )
    }

    func showSearchNavigationFeedback(
        direction: SearchResultNavigationDirection,
        hasResult: Bool,
        position: Int? = nil,
        totalCount: Int? = nil
    ) {
        showNavigationFeedback(
            kind: .search,
            direction: direction,
            hasResult: hasResult,
            position: position,
            totalCount: totalCount
        )
    }

    func showLibraryNavigationFeedback(
        direction: SearchResultNavigationDirection,
        hasResult: Bool,
        position: Int? = nil,
        totalCount: Int? = nil
    ) {
        showNavigationFeedback(
            kind: .video,
            direction: direction,
            hasResult: hasResult,
            position: position,
            totalCount: totalCount
        )
    }

    /// Save to Excerpt List or Copy Deep Link on a cue the library no longer
    /// holds.
    func showNotInLibraryFeedback() {
        showFeedback(
            PlaybackFeedback(
                icon: .warning,
                text: L("playback.hud.not_in_library")
            ),
            durationMilliseconds: 3_000
        )
    }

    /// Previous, next or Auto Switch from an item the library no longer holds,
    /// or an invalid item opened into an empty playlist, with nothing the
    /// library still holds to go to.
    func showNoAvailableNavigationFeedback(
        text: String
    ) {
        showFeedback(
            PlaybackFeedback(
                icon: .warning,
                text: text
            ),
            durationMilliseconds: 1_000
        )
    }

    func showExcerptNavigationFeedback(
        direction: SearchResultNavigationDirection,
        hasResult: Bool,
        position: Int? = nil,
        totalCount: Int? = nil
    ) {
        showNavigationFeedback(
            kind: .excerpt,
            direction: direction,
            hasResult: hasResult,
            position: position,
            totalCount: totalCount
        )
    }

    func showSubtitleFeedback(isVisible: Bool) {
        showFeedback(
            PlaybackFeedback(
                icon: .subtitles,
                text: isVisible ? L("playback.hud.subtitles_on") : L("playback.hud.subtitles_off")
            ),
            durationMilliseconds: 1_000
        )
    }

    func showSubtitleSwitchedFeedback() {
        showFeedback(
            PlaybackFeedback(
                icon: .subtitles,
                text: L("playback.hud.subtitle_switched")
            ),
            durationMilliseconds: 1_000
        )
    }

    func showSpeedFeedback(_ speed: Double) {
        showFeedback(
            PlaybackFeedback(
                icon: .speedometer,
                text: Self.formatSpeed(speed)
            )
        )
    }

    func showVolumeFeedback(_ volume: Double, isIncrease: Bool?) {
        let icon: AppIcon
        if volume <= 0 {
            icon = .speakerX
        } else if let isIncrease {
            icon = isIncrease ? .speakerHigh : .speakerLow
        } else {
            icon = .speakerHigh
        }

        showFeedback(
            PlaybackFeedback(
                icon: icon,
                text: volume > 0 ? "\(Int(volume.rounded()))%" : L("playback.hud.muted")
            )
        )
    }

    func setFeedbackAutoHideSuspended(_ suspended: Bool) {
        guard isFeedbackAutoHideSuspended != suspended else { return }
        isFeedbackAutoHideSuspended = suspended
        if suspended {
            feedbackClearTask?.cancel()
            feedbackClearTask = nil
        } else if let currentFeedback = feedback {
            scheduleFeedbackAutoHide(
                for: currentFeedback.id,
                durationMilliseconds: pendingFeedbackAutoHideDurationMilliseconds
            )
        }
    }

    func clearFeedback() {
        feedbackClearTask?.cancel()
        feedbackClearTask = nil
        feedback = nil
        activeSeekFeedbackRound = nil
        activeNavigationFeedbackSession = nil
        scheduleLoadingFeedback(reset: true)
    }

    private func clearFeedbackIfMatching(_ feedbackID: UUID) {
        guard !isFeedbackAutoHideSuspended, feedback?.id == feedbackID else { return }
        feedback = nil
        activeSeekFeedbackRound = nil
        activeNavigationFeedbackSession = nil
        scheduleLoadingFeedback(reset: true)
    }

    private func scheduleFeedbackAutoHide(for feedbackID: UUID, durationMilliseconds: UInt64) {
        feedbackClearTask?.cancel()
        feedbackClearTask = Task.detached(priority: .userInitiated) { [weak self] in
            try? await Task.sleep(nanoseconds: durationMilliseconds * 1_000_000)
            guard !Task.isCancelled else { return }
            await self?.clearFeedbackIfMatching(feedbackID)
        }
    }

    func showFeedback(
        _ nextFeedback: PlaybackFeedback,
        durationMilliseconds: UInt64 = 1_000,
        seekRound: SeekFeedbackRound? = nil,
        navigationSession: PlaybackNavigationFeedbackSession? = nil
    ) {
        activeSeekFeedbackRound = seekRound
        activeNavigationFeedbackSession = navigationSession
        feedback = nextFeedback
        cancelLoadingFeedback()
        feedbackClearTask?.cancel()
        feedbackClearTask = nil
        pendingFeedbackAutoHideDurationMilliseconds = durationMilliseconds
        if !isFeedbackAutoHideSuspended {
            scheduleFeedbackAutoHide(for: nextFeedback.id, durationMilliseconds: durationMilliseconds)
        }
    }
}
