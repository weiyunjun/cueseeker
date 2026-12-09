import Foundation
import Testing
import CueSeekerCore
@testable import CueSeekerApp

@Test
func libraryCoverProgressPresentationKeepsFinishedProgressAtSavedPosition() throws {
    let watchState = LibraryWatchState(
        positionMilliseconds: 42_500,
        duration: 100.0,
        startedAt: "2026-07-04T00:00:00Z",
        completedAt: "2026-07-04T00:01:25Z"
    )
    #expect(watchState == .finished)

    let presentation = LibraryCoverProgressPresentation(
        positionMilliseconds: 42_500,
        duration: 100.0
    )

    let progressFraction = try #require(presentation.progressFraction)
    #expect(abs(progressFraction - 0.425) < 0.000_001)
    #expect(presentation.timeBadgeText == "00:42/01:40")
}

@Test
func libraryCoverProgressPresentationZeroPadsMinutesAndHoursConsistently() {
    let subHour = LibraryCoverProgressPresentation(
        positionMilliseconds: 185_900,
        duration: 3_599.0
    )
    #expect(subHour.timeBadgeText == "03:05/59:59")
    #expect(
        subHour.coverSummaryProgress(episodeNumber: 3).labelText == "EP03  03:05 / 59:59"
    )

    let hourPlus = LibraryCoverProgressPresentation(
        positionMilliseconds: 3_930_800,
        duration: 7_200.0
    )
    #expect(hourPlus.timeBadgeText == "01:05:30/02:00:00")
    #expect(
        hourPlus.coverSummaryProgress(episodeNumber: 12).labelText == "EP12  01:05:30 / 02:00:00"
    )

    let unknownDuration = LibraryCoverProgressPresentation(
        positionMilliseconds: 0,
        duration: nil
    )
    #expect(unknownDuration.timeBadgeText == "00:00")
    #expect(unknownDuration.coverSummaryProgress(episodeNumber: 1).labelText == "EP01  00:00")

    let hourVideoUnwatched = LibraryCoverProgressPresentation(
        positionMilliseconds: 0,
        duration: 5_400.0
    )
    #expect(hourVideoUnwatched.timeBadgeText == "00:00:00/01:30:00")
    #expect(
        hourVideoUnwatched.coverSummaryProgress(episodeNumber: 1).labelText
            == "EP01  00:00:00 / 01:30:00"
    )

    let hourVideoSubHourProgress = LibraryCoverProgressPresentation(
        positionMilliseconds: 920_900,
        duration: 5_400.9
    )
    #expect(hourVideoSubHourProgress.timeBadgeText == "00:15:20/01:30:00")
    #expect(
        hourVideoSubHourProgress.coverSummaryProgress(episodeNumber: 1).labelText
            == "EP01  00:15:20 / 01:30:00"
    )

    let subHourBoundary = LibraryCoverProgressPresentation(
        positionMilliseconds: 330_900,
        duration: 3_599.9
    )
    #expect(subHourBoundary.timeBadgeText == "05:30/59:59")

    let hundredHourVideo = LibraryCoverProgressPresentation(
        positionMilliseconds: 920_000,
        duration: 360_000.0
    )
    #expect(hundredHourVideo.timeBadgeText == "000:15:20/100:00:00")

    let unknownDurationHourProgress = LibraryCoverProgressPresentation(
        positionMilliseconds: 3_930_800,
        duration: nil
    )
    #expect(unknownDurationHourProgress.timeBadgeText == "01:05:30")
    #expect(
        unknownDurationHourProgress.coverSummaryProgress(episodeNumber: 2).labelText
            == "EP02  01:05:30"
    )
}
