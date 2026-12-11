import CoreGraphics
import CueSeekerCore
import CueSeekerPlayback
import Foundation
import Testing
@testable import CueSeekerApp

@Suite
@MainActor
struct PlaybackCollagePreviewTests {
@Test
func playbackCollagePreviewRendersOnlyChangedGroups() async throws {
    let first = collagePreviewCue(
        id: 1,
        ordinal: 0,
        startMilliseconds: 1_000,
        endMilliseconds: 2_000
    )
    let second = collagePreviewCue(
        id: 2,
        ordinal: 1,
        startMilliseconds: 4_000,
        endMilliseconds: 5_000
    )
    let third = collagePreviewCue(
        id: 3,
        ordinal: 2,
        startMilliseconds: 7_000,
        endMilliseconds: 8_000
    )
    let matchingSecondTimestamp = collagePreviewCue(
        id: 4,
        ordinal: 3,
        startMilliseconds: 4_000,
        endMilliseconds: 5_000
    )
    var renderedGroups: [SubtitleCollageGroup] = []
    var composedGroupCounts: [Int] = []
    let store = PlaybackCollagePreviewStore(
        renderGroup: { group in
            renderedGroups.append(group)
            return collagePreviewRenderedGroup()
        },
        compose: { groups in
            composedGroupCounts.append(groups.count)
            return collagePreviewComposition(groupCount: groups.count)
        }
    )

    var plan = try SubtitleCollageSelectionPlan(
        selectedCues: [first, second, third]
    )
    store.update(plan: plan)
    await waitForCollagePreviewToSettle(store)

    _ = plan.select(matchingSecondTimestamp)
    store.update(plan: plan)
    await waitForCollagePreviewToSettle(store)

    #expect(renderedGroups.count == 4)
    #expect(renderedGroups[3] == plan.groups[1])
    // Each finished group is published as it lands and the full plan once more
    // on commit. The second plan changes one group, whose old image stands in,
    // so nothing is published until the new render lands. The composes run as
    // separate tasks, so only their set is deterministic.
    #expect(composedGroupCounts.sorted() == [1, 2, 3, 3, 3, 3])
    #expect(store.image?.width == 3)
}

@MainActor
@Test
func playbackCollagePreviewPublishesRenderedGroupsBeforeThePlanCompletes() async throws {
    let first = collagePreviewCue(
        id: 70,
        ordinal: 0,
        startMilliseconds: 1_000,
        endMilliseconds: 2_000
    )
    let second = collagePreviewCue(
        id: 71,
        ordinal: 1,
        startMilliseconds: 4_000,
        endMilliseconds: 5_000
    )
    let plan = try SubtitleCollageSelectionPlan(selectedCues: [first, second])
    var continuations: [
        Int: CheckedContinuation<SubtitleCollageRenderedGroup, Never>
    ] = [:]
    var renderCallCount = 0
    let store = PlaybackCollagePreviewStore(
        renderGroup: { _ in
            renderCallCount += 1
            let call = renderCallCount
            return await withCheckedContinuation { continuation in
                continuations[call] = continuation
            }
        },
        compose: { groups in
            collagePreviewComposition(groupCount: groups.count)
        }
    )

    store.update(plan: plan)
    await waitForCollagePreviewCondition {
        continuations.count == 2
    }
    #expect(store.image == nil)

    // The second group lands first and shows alone; Copy and Export wait.
    continuations[2]?.resume(returning: collagePreviewRenderedGroup())
    await waitForCollagePreviewCondition {
        store.image != nil
    }
    #expect(store.image?.width == 1)
    #expect(store.isRendering)
    #expect(!store.canUseCurrentResult)

    continuations[1]?.resume(returning: collagePreviewRenderedGroup())
    await waitForCollagePreviewToSettle(store)
    #expect(store.image?.width == 2)
    #expect(store.canUseCurrentResult)

    // Deselecting needs no render: the remaining group is shown from cache.
    store.update(plan: try SubtitleCollageSelectionPlan(selectedCues: [first]))
    await waitForCollagePreviewToSettle(store)
    #expect(renderCallCount == 2)
    #expect(store.image?.width == 1)
    #expect(store.canUseCurrentResult)
}

@MainActor
@Test
func playbackCollagePreviewRejectsObsoleteAsyncResults() async throws {
    let firstPlan = try SubtitleCollageSelectionPlan(selectedCues: [
        collagePreviewCue(
            id: 10,
            ordinal: 0,
            startMilliseconds: 1_000,
            endMilliseconds: 2_000
        )
    ])
    let secondPlan = try SubtitleCollageSelectionPlan(selectedCues: [
        collagePreviewCue(
            id: 20,
            ordinal: 0,
            startMilliseconds: 1_000,
            endMilliseconds: 2_000
        ),
        collagePreviewCue(
            id: 21,
            ordinal: 1,
            startMilliseconds: 4_000,
            endMilliseconds: 5_000
        )
    ])
    var continuations: [
        Int: CheckedContinuation<SubtitleCollageRenderedGroup, Never>
    ] = [:]
    var pendingRenderCallCount = 0
    let store = PlaybackCollagePreviewStore(
        renderGroup: { _ in
            pendingRenderCallCount += 1
            let call = pendingRenderCallCount
            return await withCheckedContinuation { continuation in
                continuations[call] = continuation
            }
        },
        compose: { groups in
            collagePreviewComposition(groupCount: groups.count)
        }
    )

    store.update(plan: firstPlan)
    #expect(!store.canUseCurrentResult)
    await waitForCollagePreviewCondition {
        continuations[1] != nil
    }

    // Superseding the plan must not start a second render of its own; the group
    // already in flight finishes first.
    store.update(plan: secondPlan)
    #expect(!store.canUseCurrentResult)
    #expect(continuations[2] == nil)

    continuations[1]?.resume(returning: collagePreviewRenderedGroup())
    await waitForCollagePreviewCondition {
        continuations[2] != nil
    }
    #expect(store.image == nil)
    #expect(!store.canUseCurrentResult)

    continuations[2]?.resume(returning: collagePreviewRenderedGroup())
    await waitForCollagePreviewCondition {
        continuations[3] != nil
    }
    continuations[3]?.resume(returning: collagePreviewRenderedGroup())
    await waitForCollagePreviewToSettle(store)
    #expect(store.image?.width == 2)
    #expect(store.canUseCurrentResult)
    #expect(store.currentActionResult()?.plan == secondPlan)
    #expect(store.currentActionResult()?.image.width == 2)
    #expect(pendingRenderCallCount == 3)
}

@MainActor
@Test
func playbackCollagePreviewActionsRejectVisiblePreviousGeneration() async throws {
    let firstPlan = try SubtitleCollageSelectionPlan(selectedCues: [
        collagePreviewCue(
            id: 30,
            ordinal: 0,
            startMilliseconds: 1_000,
            endMilliseconds: 2_000
        )
    ])
    let secondPlan = try SubtitleCollageSelectionPlan(selectedCues: [
        firstPlan.selectedCues[0],
        collagePreviewCue(
            id: 31,
            ordinal: 1,
            startMilliseconds: 4_000,
            endMilliseconds: 5_000
        ),
    ])
    var renderCallCount = 0
    var pendingRender: CheckedContinuation<
        SubtitleCollageRenderedGroup,
        Never
    >?
    let store = PlaybackCollagePreviewStore(
        renderGroup: { _ in
            renderCallCount += 1
            if renderCallCount == 2 {
                return await withCheckedContinuation { continuation in
                    pendingRender = continuation
                }
            }
            return collagePreviewRenderedGroup()
        },
        compose: { groups in
            collagePreviewComposition(groupCount: groups.count)
        }
    )

    store.update(plan: firstPlan)
    await waitForCollagePreviewToSettle(store)
    #expect(store.currentActionResult()?.plan == firstPlan)
    #expect(store.image?.width == 1)

    store.update(plan: secondPlan)
    await waitForCollagePreviewCondition {
        pendingRender != nil
    }
    #expect(store.image?.width == 1)
    #expect(!store.canUseCurrentResult)

    pendingRender?.resume(returning: collagePreviewRenderedGroup())
    await waitForCollagePreviewToSettle(store)
    #expect(store.currentActionResult()?.plan == secondPlan)
    #expect(store.currentActionResult()?.image.width == 2)
}

@MainActor
@Test
func playbackCollagePreviewRendersMissingGroupsFourAtATime() async throws {
    var cues: [SubtitleFocusCue] = []
    for index in 0..<5 {
        let offset = index * 3_000
        cues.append(collagePreviewCue(
            id: Int64(50 + index),
            ordinal: index,
            startMilliseconds: 1_000 + offset,
            endMilliseconds: 2_000 + offset
        ))
    }
    let plan = try SubtitleCollageSelectionPlan(selectedCues: cues)
    var continuations: [
        Int: CheckedContinuation<SubtitleCollageRenderedGroup, Never>
    ] = [:]
    var renderCallCount = 0
    let store = PlaybackCollagePreviewStore(
        renderGroup: { _ in
            renderCallCount += 1
            let call = renderCallCount
            return await withCheckedContinuation { continuation in
                continuations[call] = continuation
            }
        },
        compose: { groups in
            collagePreviewComposition(groupCount: groups.count)
        }
    )

    store.update(plan: plan)
    await waitForCollagePreviewCondition {
        continuations.count == 4
    }
    for _ in 0..<50 {
        await Task.yield()
    }
    // The fifth group waits for the batch: four render side by side, no more.
    #expect(renderCallCount == 4)

    for call in 1...4 {
        continuations[call]?.resume(returning: collagePreviewRenderedGroup())
    }
    await waitForCollagePreviewCondition {
        continuations[5] != nil
    }
    #expect(renderCallCount == 5)
    continuations[5]?.resume(returning: collagePreviewRenderedGroup())
    await waitForCollagePreviewToSettle(store)
    #expect(store.image?.width == 5)
    #expect(store.currentActionResult()?.plan == plan)
}

@MainActor
@Test
func playbackCollagePreviewMovesOnFromAFailedGroupThePlanNoLongerNeeds() async throws {
    let stalePlan = try SubtitleCollageSelectionPlan(selectedCues: [
        collagePreviewCue(
            id: 60,
            ordinal: 0,
            startMilliseconds: 1_000,
            endMilliseconds: 2_000
        )
    ])
    let currentPlan = try SubtitleCollageSelectionPlan(selectedCues: [
        collagePreviewCue(
            id: 61,
            ordinal: 1,
            startMilliseconds: 4_000,
            endMilliseconds: 5_000
        )
    ])
    let failingPlan = try SubtitleCollageSelectionPlan(selectedCues: [
        collagePreviewCue(
            id: 62,
            ordinal: 2,
            startMilliseconds: 7_000,
            endMilliseconds: 8_000
        )
    ])
    var pendingRender: CheckedContinuation<SubtitleCollageRenderedGroup, Error>?
    let store = PlaybackCollagePreviewStore(
        renderGroup: { group in
            if group.cues[0].id == 61 {
                return collagePreviewRenderedGroup()
            }
            return try await withCheckedThrowingContinuation { continuation in
                pendingRender = continuation
            }
        },
        compose: { groups in
            collagePreviewComposition(groupCount: groups.count)
        }
    )

    store.update(plan: stalePlan)
    await waitForCollagePreviewCondition {
        pendingRender != nil
    }
    store.update(plan: currentPlan)
    pendingRender?.resume(
        throwing: PlaybackCollagePreviewError.renderedGroupCountMismatch
    )
    pendingRender = nil
    await waitForCollagePreviewToSettle(store)
    // The failed group is not in the current plan, so the loop moves on to it.
    #expect(store.errorDescription == nil)
    #expect(store.currentActionResult()?.plan == currentPlan)
    #expect(store.image?.width == 1)

    store.update(plan: failingPlan)
    await waitForCollagePreviewCondition {
        pendingRender != nil
    }
    pendingRender?.resume(
        throwing: PlaybackCollagePreviewError.renderedGroupCountMismatch
    )
    await waitForCollagePreviewToSettle(store)
    // The failed group is what the current plan needs, so it is reported.
    #expect(store.errorDescription != nil)
    #expect(store.image == nil)
    #expect(!store.canUseCurrentResult)
}

@MainActor
@Test
func playbackCollagePreviewKeepsAChangedGroupsImageUntilItsNewRenderLands() async throws {
    let second = collagePreviewCue(
        id: 80,
        ordinal: 0,
        startMilliseconds: 1_000,
        endMilliseconds: 2_000
    )
    let third = collagePreviewCue(
        id: 81,
        ordinal: 1,
        startMilliseconds: 1_000,
        endMilliseconds: 2_000
    )
    var renderCallCount = 0
    var pendingRender: CheckedContinuation<
        SubtitleCollageRenderedGroup,
        Never
    >?
    let store = PlaybackCollagePreviewStore(
        renderGroup: { _ in
            renderCallCount += 1
            if renderCallCount == 2 {
                return await withCheckedContinuation { continuation in
                    pendingRender = continuation
                }
            }
            return collagePreviewRenderedGroup()
        },
        compose: { groups in
            collagePreviewComposition(groupCount: groups.count)
        }
    )

    var plan = try SubtitleCollageSelectionPlan(selectedCues: [second])
    store.update(plan: plan)
    await waitForCollagePreviewToSettle(store)
    #expect(store.image?.width == 1)

    // The third cue shares the second cue's timestamps, so it joins that group
    // and changes it: the group's old image stays in place until the new one.
    _ = plan.select(third)
    #expect(plan.groups.count == 1)
    store.update(plan: plan)
    #expect(store.image?.width == 1)
    #expect(!store.canUseCurrentResult)
    await waitForCollagePreviewCondition {
        pendingRender != nil
    }
    #expect(store.image?.width == 1)

    pendingRender?.resume(returning: collagePreviewRenderedGroup())
    await waitForCollagePreviewToSettle(store)
    #expect(store.image?.width == 1)
    #expect(store.canUseCurrentResult)
    #expect(store.currentActionResult()?.plan == plan)
    #expect(renderCallCount == 2)
}

@MainActor
@Test
func playbackCollagePreviewPublishesASegmentPerDrawnGroup() async throws {
    // One timestamp, so one group; its first cue is the lower reel ordinal.
    let laterInReel = collagePreviewCue(
        id: 80,
        ordinal: 3,
        startMilliseconds: 1_000,
        endMilliseconds: 2_000
    )
    let firstInReel = collagePreviewCue(
        id: 81,
        ordinal: 1,
        startMilliseconds: 1_000,
        endMilliseconds: 2_000
    )
    let second = collagePreviewCue(
        id: 82,
        ordinal: 2,
        startMilliseconds: 4_000,
        endMilliseconds: 5_000
    )
    var continuations: [
        Int: CheckedContinuation<SubtitleCollageRenderedGroup, Never>
    ] = [:]
    var renderCallCount = 0
    let store = PlaybackCollagePreviewStore(
        renderGroup: { _ in
            renderCallCount += 1
            let call = renderCallCount
            return await withCheckedContinuation { continuation in
                continuations[call] = continuation
            }
        },
        compose: { groups in
            SubtitleCollageComposition(
                image: collagePreviewImage(width: groups.count, height: 1),
                groupHeights: groups.indices.map { $0 + 10 }
            )
        }
    )

    var plan = try SubtitleCollageSelectionPlan(
        selectedCues: [laterInReel, firstInReel, second]
    )
    store.update(plan: plan)
    await waitForCollagePreviewCondition {
        continuations.count == 2
    }
    continuations[1]?.resume(returning: collagePreviewRenderedGroup())
    continuations[2]?.resume(returning: collagePreviewRenderedGroup())
    await waitForCollagePreviewToSettle(store)
    #expect(store.segments == [
        PlaybackCollagePreviewSegment(height: 10, firstCueOrdinal: 1, cueIDs: [80, 81]),
        PlaybackCollagePreviewSegment(height: 11, firstCueOrdinal: 2, cueIDs: [82]),
    ])

    // Changing the second group keeps its old image in place, and the segment
    // names the group drawn there, not the one it stands in for.
    _ = plan.select(collagePreviewCue(
        id: 83,
        ordinal: 0,
        startMilliseconds: 4_000,
        endMilliseconds: 5_000
    ))
    store.update(plan: plan)
    await waitForCollagePreviewCondition {
        continuations.count == 3
    }
    #expect(store.segments.map(\.firstCueOrdinal) == [1, 2])
    #expect(store.segments.map(\.cueIDs) == [[80, 81], [82]])
    continuations[3]?.resume(returning: collagePreviewRenderedGroup())
    await waitForCollagePreviewToSettle(store)
    #expect(store.segments.map(\.firstCueOrdinal) == [1, 0])
    #expect(store.segments.map(\.cueIDs) == [[80, 81], [82, 83]])

    store.update(plan: SubtitleCollageSelectionPlan())
    #expect(store.image == nil)
    #expect(store.segments.isEmpty)
}

@MainActor
@Test
func playbackCollageActionsRouteEmptyNotReadyFailedAndCompletionFeedback() async throws {
    let cue12 = collagePreviewCue(
        id: 12,
        ordinal: 0,
        startMilliseconds: 1_000,
        endMilliseconds: 2_000
    )
    let cue13 = collagePreviewCue(
        id: 13,
        ordinal: 1,
        startMilliseconds: 4_000,
        endMilliseconds: 5_000
    )
    let snapshot = SubtitleFocusSnapshot(
        totalCount: 2,
        selectedOrdinal: 1,
        cues: [cue12, cue13]
    )
    let openSnapshot = PlaybackSubtitleFocusOpenSnapshot(
        source: SubtitleFocusSourceIdentity(
            videoPath: "/tmp/video.mp4",
            subtitlePath: "/tmp/video.ass",
            subtitleFormat: .ass
        ),
        timestampMilliseconds: 4_000,
        wasPlaying: false
    )

    var shouldBlockRender = true
    var shouldFailRender = false
    var pendingRender: CheckedContinuation<SubtitleCollageRenderedGroup, Error>?
    let previewStore = PlaybackCollagePreviewStore(
        renderGroup: { _ in
            if shouldBlockRender {
                return try await withCheckedThrowingContinuation { continuation in
                    pendingRender = continuation
                }
            }
            if shouldFailRender {
                throw PlaybackCollagePreviewError.renderedGroupCountMismatch
            }
            return collagePreviewRenderedGroup()
        },
        compose: { groups in
            collagePreviewComposition(groupCount: groups.count)
        }
    )

    let session = PlaybackSubtitleFocusSessionStore(
        openSnapshot: openSnapshot,
        sessionGeneration: 1,
        availableModules: PlaybackOverlayModule.standardModules
    )
    session.collagePreviewStoreFactory = { previewStore }
    var events: [PlaybackCollageFeedbackEvent] = []
    session.presentCollageFeedback = { events.append($0) }

    #expect(session.publishInitialSnapshot(snapshot, token: session.token))
    #expect(!session.copyCurrentCollage())
    #expect(!session.exportCurrentCollage())
    #expect(events.isEmpty)

    // 1. Entering Collage tab starts rendering -> notReady
    #expect(session.selectModule(.collage))
    await waitForCollagePreviewCondition { pendingRender != nil }
    #expect(session.copyCurrentCollage())
    #expect(session.exportCurrentCollage())
    #expect(events == [.notReady, .notReady])
    events.removeAll()

    // 2. Deselecting the only selected cue -> noCueSelected
    pendingRender?.resume(returning: collagePreviewRenderedGroup())
    pendingRender = nil
    await waitForCollagePreviewToSettle(previewStore)
    #expect(session.toggleCollageCueSelection(at: 1) != SubtitleCollageSelectionMutation.unchanged)
    #expect(session.collageSelectionPlan.selectedCueCount == 0)
    #expect(session.copyCurrentCollage())
    #expect(session.exportCurrentCollage())
    #expect(events == [.noCueSelected, .noCueSelected])
    events.removeAll()

    // 3. Render failure -> copyFailed / exportFailed
    shouldBlockRender = false
    shouldFailRender = true
    #expect(session.toggleCollageCueSelection(at: 0) != SubtitleCollageSelectionMutation.unchanged)
    await waitForCollagePreviewToSettle(previewStore)
    #expect(previewStore.errorDescription != nil)
    #expect(session.copyCurrentCollage())
    #expect(session.exportCurrentCollage())
    #expect(events == [.copyFailed, .exportFailed])
    events.removeAll()

    // 4. Ready -> copySucceeded / copyFailed & exportSucceeded / exportFailed / cancel silent
    shouldFailRender = false
    #expect(session.toggleCollageCueSelection(at: 1) != SubtitleCollageSelectionMutation.unchanged)
    await waitForCollagePreviewToSettle(previewStore)
    #expect(previewStore.canUseCurrentResult)

    previewStore.writeImageToPasteboard = { _ in }
    #expect(session.copyCurrentCollage())
    await waitForCollagePreviewCondition { events == [.copySucceeded] }
    events.removeAll()

    previewStore.writeImageToPasteboard = { _ in
        throw PlaybackCollagePreviewError.renderedGroupCountMismatch
    }
    #expect(session.copyCurrentCollage())
    await waitForCollagePreviewCondition { events == [.copyFailed] }
    events.removeAll()

    // Export cancelled in Save panel -> silent (no toast)
    previewStore.chooseExportDestination = { _ in nil }
    #expect(session.exportCurrentCollage())
    for _ in 0..<20 { await Task.yield() }
    #expect(events.isEmpty)

    // Export succeeded and failed
    previewStore.chooseExportDestination = { _ in
        URL(fileURLWithPath: "/tmp/collage.png")
    }
    previewStore.exportImageToFile = { _, _ in }
    #expect(session.exportCurrentCollage())
    await waitForCollagePreviewCondition { events == [.exportSucceeded] }
    events.removeAll()

    previewStore.exportImageToFile = { _, _ in
        throw PlaybackCollagePreviewError.renderedGroupCountMismatch
    }
    #expect(session.exportCurrentCollage())
    await waitForCollagePreviewCondition { events == [.exportFailed] }
}

@MainActor
@Test
func playbackCollagePerformanceLoggerRecordsInitialAndIncrementalCommitsAndTrimsLogFile() async throws {
    let logDirectoryURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeeker-CollagePerf-\(UUID().uuidString)", isDirectory: true)
    defer {
        try? FileManager.default.removeItem(at: logDirectoryURL)
    }

    let appLogger = AppLogger(
        logDirectoryURL: logDirectoryURL,
        minimumLevel: .info,
        isEnabled: true
    )
    let logFileURL = appLogger.logFileURL()
    let logger = PlaybackCollagePerformanceLogger(
        appLogger: appLogger,
        videoFileName: "Episode 01.mkv",
        subtitleFileName: "Episode 01.ass"
    )
    let first = collagePreviewCue(
        id: 1,
        ordinal: 0,
        startMilliseconds: 1_000,
        endMilliseconds: 2_000
    )
    let second = collagePreviewCue(
        id: 2,
        ordinal: 1,
        startMilliseconds: 4_000,
        endMilliseconds: 5_000
    )
    var renderCallCount = 0
    let store = PlaybackCollagePreviewStore(
        renderGroup: { _ in
            renderCallCount += 1
            let metrics = renderCallCount == 1
                ? SubtitleCollageGroupRenderMetrics(
                    subtitleLoadMilliseconds: 12.3,
                    frameGrabMilliseconds: 45.6,
                    subtitleRenderMilliseconds: 7.8
                )
                : SubtitleCollageGroupRenderMetrics(
                    subtitleLoadMilliseconds: 0,
                    frameGrabMilliseconds: 30.2,
                    subtitleRenderMilliseconds: 6.4
                )
            return SubtitleCollageRenderedGroup(
                image: collagePreviewImage(width: 2, height: 2),
                subtitleBands: [0...1],
                metrics: metrics
            )
        },
        compose: { groups in
            collagePreviewComposition(groupCount: groups.count)
        },
        performanceLogger: logger
    )

    var plan = try SubtitleCollageSelectionPlan(selectedCues: [first])
    store.update(plan: plan)
    await waitForCollagePreviewToSettle(store)
    appLogger.flush()

    let initialLines = try String(contentsOf: logFileURL, encoding: .utf8)
        .split(separator: "\n")
        .map(String.init)
    #expect(initialLines.count == 1)
    #expect(initialLines[0].contains("[INFO] [Playback] Collage rendered | "))
    #expect(initialLines[0].contains("action=initial"))
    #expect(initialLines[0].contains("video=\"Episode 01.mkv\""))
    #expect(initialLines[0].contains("sub=\"Episode 01.ass\""))
    #expect(initialLines[0].contains("groups=1(new=1,cached=0)"))
    #expect(initialLines[0].contains("target=#1@00:01.50"))
    #expect(initialLines[0].contains("sub_load_ms=12.3"))
    #expect(initialLines[0].contains("frame_grab_ms=45.6"))
    #expect(initialLines[0].contains("sub_render_ms=7.8"))
    #expect(initialLines[0].contains("compose_ms="))
    #expect(initialLines[0].contains("total_ms="))

    _ = plan.select(second)
    store.update(plan: plan)
    await waitForCollagePreviewToSettle(store)
    appLogger.flush()

    let incrementalLines = try String(contentsOf: logFileURL, encoding: .utf8)
        .split(separator: "\n")
        .map(String.init)
    #expect(incrementalLines.count == 2)
    #expect(incrementalLines[1].contains("[INFO] [Playback] Collage rendered | "))
    #expect(incrementalLines[1].contains("action=incremental"))
    #expect(incrementalLines[1].contains("groups=2(new=1,cached=1)"))
    #expect(incrementalLines[1].contains("target=#2@00:04.50"))
    #expect(incrementalLines[1].contains("sub_load_ms=0.0"))
    #expect(incrementalLines[1].contains("frame_grab_ms=30.2"))
    #expect(incrementalLines[1].contains("sub_render_ms=6.4"))

    // Deselecting a cue when all remaining groups are cached (new=0) appends no log line.
    store.update(plan: try SubtitleCollageSelectionPlan(selectedCues: [first]))
    await waitForCollagePreviewToSettle(store)
    appLogger.flush()

    let cachedOnlyLines = try String(contentsOf: logFileURL, encoding: .utf8)
        .split(separator: "\n")
        .map(String.init)
    #expect(cachedOnlyLines.count == 2)

    // Verify log rotation trims the oldest half of lines when maxFileSizeBytes is exceeded.
    let rotatingDirURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeeker-CollagePerfRotate-\(UUID().uuidString)", isDirectory: true)
    defer {
        try? FileManager.default.removeItem(at: rotatingDirURL)
    }
    let sampleGroup = plan.groups[0]
    let sampleDetails =
        "action=initial video=\"Episode 01.mkv\" sub=\"Episode 01.ass\" "
        + "groups=1(new=1,cached=0) target=#1@00:01.50 "
        + "total_ms=10.0 sub_load_ms=1.0 frame_grab_ms=5.0 sub_render_ms=3.0 compose_ms=1.0"
    let singleLineLength = AppLogger.formatLine(
        level: .info,
        category: .playback,
        message: "Collage rendered",
        details: sampleDetails
    ).utf8.count + 1
    let rotatingAppLogger = AppLogger(
        logDirectoryURL: rotatingDirURL,
        minimumLevel: .info,
        maxFileSizeBytes: singleLineLength * 3,
        isEnabled: true
    )
    let rotatingLogger = PlaybackCollagePerformanceLogger(
        appLogger: rotatingAppLogger,
        videoFileName: "Episode 01.mkv",
        subtitleFileName: "Episode 01.ass"
    )
    for index in 1...4 {
        rotatingLogger.record(
            action: index == 1 ? .initial : .incremental,
            totalGroupCount: index,
            newGroups: [sampleGroup],
            cachedGroupCount: index - 1,
            totalMilliseconds: Double(index * 10),
            subtitleLoadMilliseconds: 1,
            frameGrabMilliseconds: 5,
            subtitleRenderMilliseconds: 3,
            composeMilliseconds: 1
        )
    }
    rotatingAppLogger.flush()
    let rotatingLogURL = rotatingAppLogger.logFileURL()
    let rotatedData = try Data(contentsOf: rotatingLogURL)
    #expect(rotatedData.count <= singleLineLength * 3)
    let rotatedLines = try String(contentsOf: rotatingLogURL, encoding: .utf8)
        .split(separator: "\n")
        .map(String.init)
    #expect(rotatedLines.count == 2)
    #expect(rotatedLines[0].contains("groups=3(new=1,cached=2)"))
    #expect(rotatedLines[1].contains("groups=4(new=1,cached=3)"))
}

@MainActor
@Test
func playbackCollageStoreTracksPendingRevealScrollOffsetAcrossTabsAndComputesMinimalPaddingOffsets() throws {
    let cues: [SubtitleFocusCue] = (0..<3).map { index in
        let start = (index + 1) * 2_000
        return collagePreviewCue(
            id: Int64(100 + index),
            ordinal: index,
            startMilliseconds: start,
            endMilliseconds: start + 1_000
        )
    }
    let snapshot = SubtitleFocusSnapshot(totalCount: 3, selectedOrdinal: 0, cues: cues)
    let openSnapshot = PlaybackSubtitleFocusOpenSnapshot(
        source: SubtitleFocusSourceIdentity(
            videoPath: "/tmp/video.mp4",
            subtitlePath: "/tmp/video.ass",
            subtitleFormat: .ass
        ),
        timestampMilliseconds: 2_000,
        wasPlaying: false
    )
    let session = PlaybackSubtitleFocusSessionStore(
        openSnapshot: openSnapshot,
        sessionGeneration: 1,
        availableModules: PlaybackOverlayModule.standardModules
    )
    session.collagePreviewStoreFactory = {
        PlaybackCollagePreviewStore(
            renderGroup: { _ in collagePreviewRenderedGroup() },
            compose: { groups in collagePreviewComposition(groupCount: groups.count) }
        )
    }

    #expect(session.publishInitialSnapshot(snapshot, token: session.token))
    #expect(session.collagePreviewStore == nil)
    #expect(session.selectModule(.collage))
    let previewStore = try #require(session.collagePreviewStore)
    #expect(previewStore.pendingRevealCueID == nil)
    #expect(previewStore.scrollOffsetY == 0)

    // Newly selecting cues sets and supersedes pendingRevealCueID.
    #expect(session.toggleCollageCueSelection(at: 1) != .unchanged)
    #expect(previewStore.pendingRevealCueID == 101)
    #expect(session.toggleCollageCueSelection(at: 2) != .unchanged)
    #expect(previewStore.pendingRevealCueID == 102)

    // Deselecting the pending cue clears it; deselecting another cue sets no reveal.
    #expect(session.toggleCollageCueSelection(at: 2) != .unchanged)
    #expect(previewStore.pendingRevealCueID == nil)
    #expect(session.toggleCollageCueSelection(at: 1) != .unchanged)
    #expect(previewStore.pendingRevealCueID == nil)

    // Switching tabs clears pendingRevealCueID while preserving scrollOffsetY.
    #expect(session.toggleCollageCueSelection(at: 1) != .unchanged)
    previewStore.scrollOffsetY = 240
    #expect(previewStore.pendingRevealCueID == 101)
    #expect(session.selectModule(.current))
    #expect(previewStore.pendingRevealCueID == nil)
    #expect(previewStore.scrollOffsetY == 240)
    #expect(session.selectModule(.collage))
    #expect(previewStore.pendingRevealCueID == nil)
    #expect(previewStore.scrollOffsetY == 240)

    // Refreshing the collage preview carries scrollOffsetY to the new store and resets the invalidated one.
    session.refreshCollagePreview()
    let refreshedStore = try #require(session.collagePreviewStore)
    #expect(refreshedStore !== previewStore)
    #expect(refreshedStore.scrollOffsetY == 240)
    #expect(refreshedStore.pendingRevealCueID == nil)
    #expect(previewStore.scrollOffsetY == 0)

    // Clearing all selections resets scrollOffsetY and pendingRevealCueID to initial state.
    #expect(session.toggleCollageCueSelection(at: 1) != .unchanged)
    #expect(session.toggleCollageCueSelection(at: 0) != .unchanged)
    #expect(session.collageSelectionPlan.selectedCueCount == 0)
    #expect(refreshedStore.scrollOffsetY == 0)
    #expect(refreshedStore.pendingRevealCueID == nil)

    // Dismissing the overlay invalidates and resets scrollOffsetY.
    refreshedStore.scrollOffsetY = 180
    #expect(session.dismissByUser() == false)
    #expect(refreshedStore.scrollOffsetY == 0)
    #expect(refreshedStore.pendingRevealCueID == nil)

    // Pure geometry reveal offset math: 1000pt tall image (300 + 300 + 300 + 100) + 40pt padding = 1040pt.
    let segments = [
        PlaybackCollagePreviewSegment(height: 300, firstCueOrdinal: 0, cueIDs: [10]),
        PlaybackCollagePreviewSegment(height: 300, firstCueOrdinal: 1, cueIDs: [11]),
        PlaybackCollagePreviewSegment(height: 300, firstCueOrdinal: 2, cueIDs: [12]),
        PlaybackCollagePreviewSegment(height: 100, firstCueOrdinal: 3, cueIDs: [13]),
    ]
    let imageSize = CGSize(width: 500, height: 1_000)

    // Stand-in not yet containing newly checked cueID must not match.
    let unmatched = PlaybackCollagePreviewScrollContainerView.revealVerticalOffset(
        forCueID: 99,
        segments: segments,
        imageSize: imageSize,
        imagePixelWidth: 500,
        currentOffset: 0,
        viewportHeight: 600
    )
    #expect(!unmatched.matched)
    #expect(unmatched.targetOffset == nil)

    // Segment below viewport scrolls minimally to leave 20px below bottom edge (last group hits maxOffset = 440).
    let revealBottom = PlaybackCollagePreviewScrollContainerView.revealVerticalOffset(
        forCueID: 13,
        segments: segments,
        imageSize: imageSize,
        imagePixelWidth: 500,
        currentOffset: 0,
        viewportHeight: 600
    )
    #expect(revealBottom.matched)
    #expect(revealBottom.targetOffset == 440)

    // Middle segment below viewport (y: 620...920) leaves 20px bottom margin -> 940 - 600 = 340.
    let revealMiddleDown = PlaybackCollagePreviewScrollContainerView.revealVerticalOffset(
        forCueID: 12,
        segments: segments,
        imageSize: imageSize,
        imagePixelWidth: 500,
        currentOffset: 0,
        viewportHeight: 600
    )
    #expect(revealMiddleDown.matched)
    #expect(revealMiddleDown.targetOffset == 340)

    // Segment above viewport scrolls minimally to leave 20px top margin (first group hits 0).
    let revealFirstUp = PlaybackCollagePreviewScrollContainerView.revealVerticalOffset(
        forCueID: 10,
        segments: segments,
        imageSize: imageSize,
        imagePixelWidth: 500,
        currentOffset: 440,
        viewportHeight: 600
    )
    #expect(revealFirstUp.matched)
    #expect(revealFirstUp.targetOffset == 0)

    // Already within [currentOffset + 20, currentOffset + viewportHeight - 20] stays put.
    let alreadyVisible = PlaybackCollagePreviewScrollContainerView.revealVerticalOffset(
        forCueID: 11,
        segments: segments,
        imageSize: imageSize,
        imagePixelWidth: 500,
        currentOffset: 200,
        viewportHeight: 600
    )
    #expect(alreadyVisible.matched)
    #expect(alreadyVisible.targetOffset == nil)

    // Short viewport clamps top/bottom 20px margins proportionally for tall first group (height 300 in 320 viewport -> slack 20 -> 10px each).
    let shortViewport = PlaybackCollagePreviewScrollContainerView.revealVerticalOffset(
        forCueID: 10,
        segments: segments,
        imageSize: imageSize,
        imagePixelWidth: 500,
        currentOffset: 400,
        viewportHeight: 320
    )
    #expect(shortViewport.matched)
    #expect(shortViewport.targetOffset == 10)
}

private func collagePreviewCue(
    id: Int64,
    ordinal: Int,
    startMilliseconds: Int,
    endMilliseconds: Int
) -> SubtitleFocusCue {
    SubtitleFocusCue(
        id: id,
        cueGroupID: id,
        ordinal: ordinal,
        eventIndex: ordinal,
        displayOrder: ordinal,
        startMilliseconds: startMilliseconds,
        endMilliseconds: endMilliseconds,
        content: "Cue \(id)"
    )
}

private func collagePreviewComposition(
    groupCount: Int
) -> SubtitleCollageComposition {
    SubtitleCollageComposition(
        image: collagePreviewImage(width: groupCount, height: 1),
        groupHeights: Array(repeating: 1, count: groupCount)
    )
}

private func collagePreviewRenderedGroup() -> SubtitleCollageRenderedGroup {
    SubtitleCollageRenderedGroup(
        image: collagePreviewImage(width: 2, height: 2),
        subtitleBands: [0...1]
    )
}

private func collagePreviewImage(width: Int, height: Int) -> CGImage {
    let context = CGContext(
        data: nil,
        width: max(1, width),
        height: max(1, height),
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    return context.makeImage()!
}

@MainActor
private func waitForCollagePreviewToSettle(
    _ store: PlaybackCollagePreviewStore
) async {
    for _ in 0..<1_000 {
        if !store.isRendering {
            return
        }
        await Task.yield()
    }
    Issue.record("Collage preview did not settle.")
}

@MainActor
private func waitForCollagePreviewCondition(
    _ condition: @MainActor () -> Bool
) async {
    for _ in 0..<1_000 {
        if condition() {
            return
        }
        await Task.yield()
    }
    Issue.record("Collage preview render request did not start.")
}
}
