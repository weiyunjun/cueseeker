import AppKit
import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import CueSeekerApp

@Test
func libraryCoverImageKeyRequiresPathAndRevisionPair() {
    #expect(LibraryCoverImageKey.current(path: nil, revision: "revision") == nil)
    #expect(LibraryCoverImageKey.current(path: "/display.jpg", revision: nil) == nil)
    #expect(LibraryCoverImageKey.current(path: "", revision: "revision") == nil)
    #expect(LibraryCoverImageKey.current(path: "/display.jpg", revision: "") == nil)

    let first = LibraryCoverImageKey.current(path: "/display.jpg", revision: "revision-1")
    let same = LibraryCoverImageKey.current(path: "/display.jpg", revision: "revision-1")
    let updated = LibraryCoverImageKey.current(path: "/display.jpg", revision: "revision-2")
    #expect(first == same)
    #expect(first != updated)
}

@Test
func libraryCoverImagePipelineUsesDeterministicCostLRU() async throws {
    #expect(LibraryCoverImagePipelineConfiguration.production.costLimitBytes == 128 * 1_024 * 1_024)
    #expect(LibraryCoverImagePipelineConfiguration.production.countLimit == nil)
    #expect(
        LibraryCoverImagePipelineConfiguration.production.maxConcurrentDecodes
            == LibraryCoverImagePipelineConfiguration.defaultMaxConcurrentDecodes()
    )
    #expect(LibraryCoverImagePipelineConfiguration.defaultMaxConcurrentDecodes(activeProcessorCount: 2) == 4)
    #expect(LibraryCoverImagePipelineConfiguration.defaultMaxConcurrentDecodes(activeProcessorCount: 4) == 4)
    #expect(LibraryCoverImagePipelineConfiguration.defaultMaxConcurrentDecodes(activeProcessorCount: 6) == 6)
    #expect(LibraryCoverImagePipelineConfiguration.defaultMaxConcurrentDecodes(activeProcessorCount: 8) == 8)
    #expect(LibraryCoverImagePipelineConfiguration.defaultMaxConcurrentDecodes(activeProcessorCount: 16) == 8)
    let probe = try LibraryCoverPipelineDecodeProbe(cost: 10)
    let pipeline = LibraryCoverImagePipeline(
        configuration: .init(
            costLimitBytes: 20,
            countLimit: 8,
            maxConcurrentDecodes: 4
        ),
        decoder: probe.decode
    )
    let keyA = coverPipelineKey("a")
    let keyB = coverPipelineKey("b")
    let keyC = coverPipelineKey("c")

    _ = try await pipeline.image(for: keyA)
    _ = try await pipeline.image(for: keyB)
    _ = try await pipeline.image(for: keyA)
    _ = try await pipeline.image(for: keyC)

    let diagnostics = await pipeline.diagnostics()
    #expect(diagnostics.totalCostBytes == 20)
    #expect(diagnostics.cachedKeys == [keyA, keyC])
    #expect(probe.snapshot().started == 3)
    #expect(pipeline.cachedImage(for: keyA) != nil)
    #expect(pipeline.cachedImage(for: keyB) == nil)
    #expect(pipeline.cachedImage(for: keyC) != nil)
}

@Test
func libraryCoverImagePipelineUnboundedCountCachesOverHundredAndEvictsByCostLRU() async throws {
    let probe = try LibraryCoverPipelineDecodeProbe(cost: 10)
    let pipeline = LibraryCoverImagePipeline(
        configuration: .init(
            costLimitBytes: 1_200,
            countLimit: nil,
            maxConcurrentDecodes: 4
        ),
        decoder: probe.decode
    )
    let keys = (0..<125).map { coverPipelineKey("unbounded-\($0)") }

    for key in keys.prefix(115) {
        _ = try await pipeline.image(for: key)
    }
    let beforeEviction = await pipeline.diagnostics()
    #expect(beforeEviction.cachedKeys.count == 115)
    #expect(beforeEviction.totalCostBytes == 1_150)

    // Touch key 0 so keys 1...5 become the least-recently-used entries.
    _ = try await pipeline.image(for: keys[0])
    for key in keys.suffix(10) {
        _ = try await pipeline.image(for: key)
    }
    let afterEviction = await pipeline.diagnostics()
    #expect(afterEviction.cachedKeys.count == 120)
    #expect(afterEviction.totalCostBytes == 1_200)
    #expect(pipeline.cachedImage(for: keys[0]) != nil)
    for evictedIndex in 1...5 {
        #expect(pipeline.cachedImage(for: keys[evictedIndex]) == nil)
    }
    for retainedIndex in 6..<125 {
        #expect(pipeline.cachedImage(for: keys[retainedIndex]) != nil)
    }
    #expect(probe.snapshot().started == 125)

    // Explicit zero countLimit caches nothing, while explicit positive countLimit still caps entry count.
    let zeroCountPipeline = LibraryCoverImagePipeline(
        configuration: .init(costLimitBytes: 1_024, countLimit: 0, maxConcurrentDecodes: 2),
        decoder: probe.decode
    )
    _ = try await zeroCountPipeline.image(for: keys[0])
    #expect((await zeroCountPipeline.diagnostics()).cachedKeys.isEmpty)

    let cappedCountPipeline = LibraryCoverImagePipeline(
        configuration: .init(costLimitBytes: 1_024, countLimit: 2, maxConcurrentDecodes: 2),
        decoder: probe.decode
    )
    _ = try await cappedCountPipeline.image(for: keys[0])
    _ = try await cappedCountPipeline.image(for: keys[1])
    _ = try await cappedCountPipeline.image(for: keys[2])
    #expect((await cappedCountPipeline.diagnostics()).cachedKeys == [keys[1], keys[2]])
}

@Test
func libraryCoverImagePipelineCoalescesSameKeyWaiters() async throws {
    let probe = try LibraryCoverPipelineDecodeProbe(cost: 16, blocksUntilReleased: true)
    defer { probe.release(8) }
    let pipeline = LibraryCoverImagePipeline(
        configuration: .init(
            costLimitBytes: 1_024,
            countLimit: 8,
            maxConcurrentDecodes: 4
        ),
        decoder: probe.decode
    )
    let key = coverPipelineKey("shared")

    let first = Task { try await pipeline.image(for: key) }
    let second = Task { try await pipeline.image(for: key) }
    try await waitForCoverPipelineCondition {
        let diagnostics = await pipeline.diagnostics()
        return probe.snapshot().started == 1
            && diagnostics.activeDecodeCount == 1
            && diagnostics.waiterCount == 2
    }
    #expect(probe.snapshot().started == 1)

    probe.release(1)
    #expect(try await first.value != nil)
    #expect(try await second.value != nil)
    #expect(probe.snapshot().started == 1)
    #expect((await pipeline.diagnostics()).cachedKeys == [key])
}

@Test
func libraryCoverImagePipelineNeverExceedsDecodeConcurrency() async throws {
    let probe = try LibraryCoverPipelineDecodeProbe(cost: 16, blocksUntilReleased: true)
    defer { probe.release(16) }
    let pipeline = LibraryCoverImagePipeline(
        configuration: .init(
            costLimitBytes: 4_096,
            countLimit: 16,
            maxConcurrentDecodes: 4
        ),
        decoder: probe.decode
    )
    let tasks = (0..<6).map { index in
        let key = coverPipelineKey("concurrency-\(index)")
        return Task { try await pipeline.image(for: key) }
    }

    try await waitForCoverPipelineCondition {
        probe.snapshot().started == 4
    }
    let saturated = await pipeline.diagnostics()
    #expect(saturated.activeDecodeCount == 4)
    #expect(saturated.queuedDecodeCount == 2)
    #expect(probe.snapshot().maximumActive == 4)

    probe.release(4)
    try await waitForCoverPipelineCondition {
        probe.snapshot().started == 6
    }
    probe.release(2)
    for task in tasks {
        #expect(try await task.value != nil)
    }
    #expect(probe.snapshot().maximumActive == 4)
    let completed = await pipeline.diagnostics()
    #expect(completed.activeDecodeCount == 0)
    #expect(completed.queuedDecodeCount == 0)
}

@Test
func libraryCoverImagePipelineKeepsSharedDecodeWhenOneWaiterCancels() async throws {
    let probe = try LibraryCoverPipelineDecodeProbe(cost: 16, blocksUntilReleased: true)
    defer { probe.release(8) }
    let pipeline = LibraryCoverImagePipeline(
        configuration: .init(
            costLimitBytes: 1_024,
            countLimit: 8,
            maxConcurrentDecodes: 4
        ),
        decoder: probe.decode
    )
    let key = coverPipelineKey("partial-cancel")
    let cancelled = Task { try await pipeline.image(for: key) }
    let survivor = Task { try await pipeline.image(for: key) }
    try await waitForCoverPipelineCondition {
        (await pipeline.diagnostics()).waiterCount == 2
    }

    cancelled.cancel()
    await expectCoverPipelineCancellation(cancelled)
    try await waitForCoverPipelineCondition {
        (await pipeline.diagnostics()).waiterCount == 1
    }
    probe.release(1)

    #expect(try await survivor.value != nil)
    #expect(probe.snapshot().started == 1)
    #expect((await pipeline.diagnostics()).cachedKeys == [key])
}

@Test
func libraryCoverImagePipelineDiscardsLateResultAndRestartsForNewWaiter() async throws {
    let probe = try LibraryCoverPipelineDecodeProbe(cost: 16, blocksUntilReleased: true)
    defer { probe.release(8) }
    let pipeline = LibraryCoverImagePipeline(
        configuration: .init(
            costLimitBytes: 1_024,
            countLimit: 8,
            maxConcurrentDecodes: 1
        ),
        decoder: probe.decode
    )
    let key = coverPipelineKey("late-result")
    let abandoned = Task { try await pipeline.image(for: key) }
    try await waitForCoverPipelineCondition {
        probe.snapshot().started == 1
    }

    abandoned.cancel()
    await expectCoverPipelineCancellation(abandoned)
    let replacement = Task { try await pipeline.image(for: key) }
    try await waitForCoverPipelineCondition {
        (await pipeline.diagnostics()).waiterCount == 1
    }

    probe.release(1)
    try await waitForCoverPipelineCondition {
        probe.snapshot().started == 2
    }
    #expect((await pipeline.diagnostics()).cachedKeys.isEmpty)

    probe.release(1)
    #expect(try await replacement.value != nil)
    #expect(probe.snapshot().started == 2)
    #expect((await pipeline.diagnostics()).cachedKeys == [key])
}

@Test
func libraryCoverImagePipelineReturnsOversizedEntryWithoutCachingIt() async throws {
    let probe = try LibraryCoverPipelineDecodeProbe(cost: 128)
    let pipeline = LibraryCoverImagePipeline(
        configuration: .init(
            costLimitBytes: 64,
            countLimit: 8,
            maxConcurrentDecodes: 4
        ),
        decoder: probe.decode
    )
    let key = coverPipelineKey("oversized")

    #expect(try await pipeline.image(for: key) != nil)
    #expect(try await pipeline.image(for: key) != nil)
    let diagnostics = await pipeline.diagnostics()
    #expect(diagnostics.totalCostBytes == 0)
    #expect(diagnostics.cachedKeys.isEmpty)
    #expect(probe.snapshot().started == 2)
}

@Test
func libraryCoverImagePipelineImmediatelyCancelledRequestsLeaveNoState() async throws {
    let probe = try LibraryCoverPipelineDecodeProbe(cost: 16)
    let pipeline = LibraryCoverImagePipeline(
        configuration: .init(
            costLimitBytes: 1_024,
            countLimit: 8,
            maxConcurrentDecodes: 4
        ),
        decoder: probe.decode
    )

    for index in 0..<50 {
        let key = coverPipelineKey("cancel-before-register-\(index)")
        let task = Task { () throws -> CGImage? in
            withUnsafeCurrentTask { currentTask in
                currentTask?.cancel()
            }
            return try await pipeline.image(for: key)
        }
        await expectCoverPipelineCancellation(task)
    }

    try await waitForCoverPipelineCondition {
        let diagnostics = await pipeline.diagnostics()
        return diagnostics.inFlightRequestCount == 0
            && diagnostics.waiterCount == 0
            && diagnostics.activeDecodeCount == 0
            && diagnostics.queuedDecodeCount == 0
    }
    #expect(probe.snapshot().started == 0)
}

@Test
func libraryCoverImagePipelineRemoveAllCancelsWaitersAndRejectsLateResult() async throws {
    let probe = try LibraryCoverPipelineDecodeProbe(cost: 16, blocksUntilReleased: true)
    defer { probe.release(8) }
    let pipeline = LibraryCoverImagePipeline(
        configuration: .init(
            costLimitBytes: 1_024,
            countLimit: 8,
            maxConcurrentDecodes: 1
        ),
        decoder: probe.decode
    )
    let key = coverPipelineKey("remove-all")
    let pendingKey = coverPipelineKey("remove-all-pending")
    let request = Task { try await pipeline.image(for: key) }
    let pendingRequest = Task { try await pipeline.image(for: pendingKey) }
    try await waitForCoverPipelineCondition {
        let diagnostics = await pipeline.diagnostics()
        return probe.snapshot().started == 1
            && diagnostics.activeDecodeCount == 1
            && diagnostics.queuedDecodeCount == 1
            && diagnostics.waiterCount == 2
    }

    await pipeline.removeAll()
    await expectCoverPipelineCancellation(request)
    await expectCoverPipelineCancellation(pendingRequest)
    probe.release(1)
    try await waitForCoverPipelineCondition {
        let diagnostics = await pipeline.diagnostics()
        return diagnostics.inFlightRequestCount == 0
            && diagnostics.activeDecodeCount == 0
    }
    #expect((await pipeline.diagnostics()).cachedKeys.isEmpty)

    let replacement = Task { try await pipeline.image(for: key) }
    try await waitForCoverPipelineCondition {
        probe.snapshot().started == 2
    }
    probe.release(1)
    #expect(try await replacement.value != nil)
    #expect((await pipeline.diagnostics()).cachedKeys == [key])
}

@Test
func libraryCoverImagePipelineRemovesOnlyTheReplacedPath() async throws {
    let probe = try LibraryCoverPipelineDecodeProbe(cost: 16)
    let pipeline = LibraryCoverImagePipeline(
        configuration: .init(
            costLimitBytes: 1_024,
            countLimit: 8,
            maxConcurrentDecodes: 2
        ),
        decoder: probe.decode
    )
    let oldRevision = LibraryCoverImageKey(path: "/old.jpg", revision: "old-1")
    let secondOldRevision = LibraryCoverImageKey(path: "/old.jpg", revision: "old-2")
    let retained = LibraryCoverImageKey(path: "/retained.jpg", revision: "retained")

    _ = try await pipeline.image(for: oldRevision)
    _ = try await pipeline.image(for: secondOldRevision)
    _ = try await pipeline.image(for: retained)
    await pipeline.remove(path: "/old.jpg")

    let diagnostics = await pipeline.diagnostics()
    #expect(diagnostics.cachedKeys == [retained])
    #expect(diagnostics.totalCostBytes == 16)
}

@MainActor
@Test
func libraryGridViewportObserverHandlesTeardownAndExtremeFloatValuesWithoutOverflow() {
    let container = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 1e-24))
    let observer = LibraryGridViewportObserver.ObserverView(
        frame: NSRect(x: 0, y: 0, width: 800, height: 1e-24)
    )
    var reportedRanges: [ClosedRange<Int>] = []
    observer.update(
        config: LibraryGridViewportConfig(
            datasetToken: 1, itemCount: 100, sectionItemCounts: [], isWindowed: true,
            tracksViewport: true, isWorkbenchDockedSidebarVisible: false,
            surface: .workbench, steadyContainerWidth: 800
        )
    ) { range in
        reportedRanges.append(range)
    }
    container.addSubview(observer)
    observer.layout()
    observer.removeFromSuperview()
    #expect(reportedRanges.isEmpty)
}

@Test
func libraryCoverImagePipelineDefaultDecoderRejectsMasterSizedImages() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerCoverPipelineDecoderTests-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let displayURL = directory.appendingPathComponent("display.jpg")
    let oversizedURL = directory.appendingPathComponent("master.jpg")
    try writeCoverPipelineTestJPEG(width: 512, height: 288, to: displayURL)
    try writeCoverPipelineTestJPEG(width: 1_024, height: 576, to: oversizedURL)

    let pipeline = LibraryCoverImagePipeline(
        configuration: .init(
            costLimitBytes: 16 * 1_024 * 1_024,
            countLimit: 64,
            maxConcurrentDecodes: 4
        )
    )
    let displayImage = try await pipeline.image(
        for: LibraryCoverImageKey(path: displayURL.path, revision: "display")
    )
    #expect(displayImage?.width == 512)
    #expect(displayImage?.height == 288)
    let oversizedImage = try await pipeline.image(
        for: LibraryCoverImageKey(path: oversizedURL.path, revision: "master")
    )
    #expect(oversizedImage == nil)
}

@Test
func libraryCoverImagePipelineTracksFailedKeysWithoutMarkingCancelledRequestsFailed() async throws {
    let validImage = try makeCoverPipelineTestImage()
    let validKey = coverPipelineKey("decode-valid")
    let failedKey = coverPipelineKey("decode-failed")
    let cancelledKey = coverPipelineKey("decode-cancelled")
    let cancelGate = DispatchSemaphore(value: 0)
    defer { cancelGate.signal() }

    let pipeline = LibraryCoverImagePipeline(
        configuration: .init(costLimitBytes: 1_024 * 1_024, countLimit: 64, maxConcurrentDecodes: 2),
        decoder: { key in
            if key == failedKey {
                return nil
            }
            if key == cancelledKey {
                cancelGate.wait()
                return nil
            }
            return LibraryDecodedCoverImage(image: validImage, cost: 64)
        }
    )

    #expect(!pipeline.hasFailedDecode(for: failedKey))
    #expect(try await pipeline.image(for: validKey) != nil)
    #expect(try await pipeline.image(for: failedKey) == nil)

    #expect(pipeline.cachedImage(for: validKey) != nil)
    #expect(pipeline.cachedImage(for: failedKey) == nil)
    #expect(pipeline.hasFailedDecode(for: failedKey))

    // Cancelling an in-flight decode whose decoder returns nil must not mark the key failed.
    let cancelledTask = Task { try await pipeline.image(for: cancelledKey) }
    try await waitForCoverPipelineCondition {
        (await pipeline.diagnostics()).activeDecodeCount == 1
    }
    cancelledTask.cancel()
    await expectCoverPipelineCancellation(cancelledTask)
    cancelGate.signal()
    try await waitForCoverPipelineCondition {
        (await pipeline.diagnostics()).activeDecodeCount == 0
    }
    #expect(!pipeline.hasFailedDecode(for: cancelledKey))
    #expect(pipeline.cachedImage(for: cancelledKey) == nil)

    await pipeline.remove(path: failedKey.path)
    #expect(!pipeline.hasFailedDecode(for: failedKey))
}

@Test
func libraryCoverImagePipelinePrioritizesLatestEpochCoverSummaryAndReadingOrder() async throws {
    let probe = try LibraryCoverPipelineDecodeProbe(cost: 16, blocksUntilReleased: true)
    defer { probe.release(16) }
    let pipeline = LibraryCoverImagePipeline(
        configuration: .init(costLimitBytes: 4_096, countLimit: 32, maxConcurrentDecodes: 1),
        decoder: probe.decode
    )

    let blockerKey = coverPipelineKey("priority-blocker")
    let oldPageKey = coverPipelineKey("priority-old-page")
    let newGrid2Key = coverPipelineKey("priority-new-grid-2")
    let newGrid0Key = coverPipelineKey("priority-new-grid-0")
    let newSummaryKey = coverPipelineKey("priority-new-summary")
    let newGrid1Key = coverPipelineKey("priority-new-grid-1")

    let blocker = Task {
        try await pipeline.image(
            for: blockerKey,
            priority: LibraryCoverDecodePriority(epoch: 1, placement: .gridItem, order: 0)
        )
    }
    try await waitForCoverPipelineCondition {
        probe.snapshot().started == 1
    }

    let oldPage = Task {
        try await pipeline.image(
            for: oldPageKey,
            priority: LibraryCoverDecodePriority(epoch: 1, placement: .coverSummary, order: 0)
        )
    }
    let newGrid2 = Task {
        try await pipeline.image(
            for: newGrid2Key,
            priority: LibraryCoverDecodePriority(epoch: 2, placement: .gridItem, order: 2)
        )
    }
    let newGrid0 = Task {
        try await pipeline.image(
            for: newGrid0Key,
            priority: LibraryCoverDecodePriority(epoch: 2, placement: .gridItem, order: 0)
        )
    }
    let newSummary = Task {
        try await pipeline.image(
            for: newSummaryKey,
            priority: LibraryCoverDecodePriority(epoch: 2, placement: .coverSummary, order: 0)
        )
    }
    let newGrid1 = Task {
        try await pipeline.image(
            for: newGrid1Key,
            priority: LibraryCoverDecodePriority(epoch: 2, placement: .gridItem, order: 1)
        )
    }

    try await waitForCoverPipelineCondition {
        (await pipeline.diagnostics()).queuedDecodeCount == 5
    }

    // Release one decode at a time so each dequeue picks deterministically by priority.
    for expectedStarted in 2...6 {
        probe.release(1)
        try await waitForCoverPipelineCondition {
            probe.snapshot().started == expectedStarted
        }
    }
    probe.release(1)

    for task in [blocker, oldPage, newGrid2, newGrid0, newSummary, newGrid1] {
        #expect(try await task.value != nil)
    }

    #expect(
        probe.startedKeys() == [
            blockerKey,
            newSummaryKey,
            newGrid0Key,
            newGrid1Key,
            newGrid2Key,
            oldPageKey
        ]
    )
}

@Test
func libraryCoverImagePipelinePromotesCoalescedWaiterPriorityAndPurgesCancelledQueuedItems() async throws {
    let probe = try LibraryCoverPipelineDecodeProbe(cost: 16, blocksUntilReleased: true)
    defer { probe.release(16) }
    let pipeline = LibraryCoverImagePipeline(
        configuration: .init(costLimitBytes: 4_096, countLimit: 32, maxConcurrentDecodes: 1),
        decoder: probe.decode
    )

    let blockerKey = coverPipelineKey("coalesce-blocker")
    let promotedKey = coverPipelineKey("coalesce-promoted")
    let midKey = coverPipelineKey("coalesce-mid")
    let cancelledKey = coverPipelineKey("coalesce-cancelled")

    let blocker = Task {
        try await pipeline.image(
            for: blockerKey,
            priority: LibraryCoverDecodePriority(epoch: 1, placement: .gridItem, order: 0)
        )
    }
    try await waitForCoverPipelineCondition {
        probe.snapshot().started == 1
    }

    let lowWaiter = Task {
        try await pipeline.image(
            for: promotedKey,
            priority: LibraryCoverDecodePriority(epoch: 1, placement: .gridItem, order: 5)
        )
    }
    let midWaiter = Task {
        try await pipeline.image(
            for: midKey,
            priority: LibraryCoverDecodePriority(epoch: 1, placement: .gridItem, order: 1)
        )
    }
    let cancelledWaiter = Task {
        try await pipeline.image(
            for: cancelledKey,
            priority: LibraryCoverDecodePriority(epoch: 3, placement: .coverSummary, order: 0)
        )
    }
    try await waitForCoverPipelineCondition {
        (await pipeline.diagnostics()).queuedDecodeCount == 3
    }

    // Coalesce a higher-epoch Cover Summary waiter onto promotedKey so it preempts midKey.
    let highWaiter = Task {
        try await pipeline.image(
            for: promotedKey,
            priority: LibraryCoverDecodePriority(epoch: 2, placement: .coverSummary, order: 0)
        )
    }
    try await waitForCoverPipelineCondition {
        (await pipeline.diagnostics()).waiterCount == 5
    }

    // Cancel the highest-priority queued request before it starts; it must leave the queue and never decode.
    cancelledWaiter.cancel()
    await expectCoverPipelineCancellation(cancelledWaiter)
    try await waitForCoverPipelineCondition {
        (await pipeline.diagnostics()).queuedDecodeCount == 2
    }
    #expect(!pipeline.hasFailedDecode(for: cancelledKey))

    probe.release(1)
    try await waitForCoverPipelineCondition {
        probe.snapshot().started == 2
    }
    probe.release(1)
    try await waitForCoverPipelineCondition {
        probe.snapshot().started == 3
    }
    probe.release(1)

    for task in [blocker, lowWaiter, highWaiter, midWaiter] {
        #expect(try await task.value != nil)
    }
    #expect(probe.startedKeys() == [blockerKey, promotedKey, midKey])
    #expect(!pipeline.hasFailedDecode(for: cancelledKey))
}

@Test
func libraryCoverImagePipelineTrimsOnMemoryPressureRetainingMostRecentFirstScreenCovers() async throws {
    let probe = try LibraryCoverPipelineDecodeProbe(cost: 16)
    let pipeline = LibraryCoverImagePipeline(
        configuration: .production,
        decoder: probe.decode
    )
    let keys = (0..<25).map { coverPipelineKey("pressure-\($0)") }
    for key in keys {
        _ = try await pipeline.image(for: key)
    }
    #expect(pipeline.memoryCacheUsageSnapshot.count == 25)

    pipeline.handleMemoryPressure(isCritical: false)
    let afterWarning = await pipeline.diagnostics()
    #expect(afterWarning.cachedKeys.count == LibraryCoverImagePipeline.firstScreenPrewarmLimit)
    #expect(afterWarning.cachedKeys == Set(keys.suffix(LibraryCoverImagePipeline.firstScreenPrewarmLimit)))

    pipeline.handleMemoryPressure(isCritical: true)
    let afterCritical = await pipeline.diagnostics()
    #expect(afterCritical.cachedKeys.isEmpty)
    #expect(afterCritical.totalCostBytes == 0)
}

@Test
func libraryCoverImagePipelinePrewarmCompletesImmediatelyWithinBudgetAndPrioritizesCoverSummary() async throws {
    let probe = try LibraryCoverPipelineDecodeProbe(cost: 16)
    let pipeline = LibraryCoverImagePipeline(
        configuration: .init(costLimitBytes: 4_096, countLimit: 32, maxConcurrentDecodes: 1),
        decoder: probe.decode
    )
    let summaryKey = coverPipelineKey("prewarm-summary")
    let grid0 = coverPipelineKey("prewarm-grid-0")
    let grid1 = coverPipelineKey("prewarm-grid-1")
    let grid2 = coverPipelineKey("prewarm-grid-2")

    #expect(!pipeline.areCoversReady([summaryKey, grid0, grid1, grid2]))

    let elapsedMs = await pipeline.prewarmVisibleCovers(
        coverSummaryKey: summaryKey,
        gridKeys: [grid0, grid1, grid2],
        epoch: 10,
        budgetNanoseconds: 2_000_000_000
    )

    #expect(elapsedMs < 500)
    #expect(pipeline.areCoversReady([summaryKey, grid0, grid1, grid2]))
    #expect(pipeline.cachedImage(for: summaryKey) != nil)
    #expect(pipeline.cachedImage(for: grid0) != nil)
    #expect(pipeline.cachedImage(for: grid1) != nil)
    #expect(pipeline.cachedImage(for: grid2) != nil)
    #expect(probe.startedKeys() == [summaryKey, grid0, grid1, grid2])

    // Already-ready keys (cached or previously failed) return immediately with zero new decodes.
    let repeatMs = await pipeline.prewarmVisibleCovers(
        coverSummaryKey: summaryKey,
        gridKeys: [grid0, grid1, grid2],
        epoch: 11,
        budgetNanoseconds: 2_000_000_000
    )
    #expect(repeatMs < 100)
    #expect(probe.snapshot().started == 4)

    let failedKey = coverPipelineKey("prewarm-failed")
    let failingPipeline = LibraryCoverImagePipeline(
        configuration: .init(costLimitBytes: 1_024, countLimit: 8, maxConcurrentDecodes: 2),
        decoder: { _ in nil }
    )
    #expect(!failingPipeline.areCoversReady([failedKey]))
    _ = await failingPipeline.prewarmVisibleCovers(
        gridKeys: [failedKey],
        epoch: 12,
        budgetNanoseconds: 2_000_000_000
    )
    #expect(failingPipeline.hasFailedDecode(for: failedKey))
    #expect(failingPipeline.areCoversReady([failedKey]))
}

@Test
func libraryCoverImagePipelinePrewarmTimeoutKeepsActiveDecodesForLosslessHandoffAndDropsQueued() async throws {
    let probe = try LibraryCoverPipelineDecodeProbe(cost: 16, blocksUntilReleased: true)
    defer { probe.release(16) }
    let pipeline = LibraryCoverImagePipeline(
        configuration: .init(costLimitBytes: 4_096, countLimit: 32, maxConcurrentDecodes: 2),
        decoder: probe.decode
    )
    let summaryKey = coverPipelineKey("handoff-summary")
    let grid0 = coverPipelineKey("handoff-grid-0")
    let grid1 = coverPipelineKey("handoff-grid-1")
    let grid2 = coverPipelineKey("handoff-grid-2")

    let elapsedMs = await pipeline.prewarmVisibleCovers(
        coverSummaryKey: summaryKey,
        gridKeys: [grid0, grid1, grid2],
        epoch: 20,
        budgetNanoseconds: 30_000_000
    )
    #expect(elapsedMs >= 15)

    // Budget expired: active decodes stay alive for lossless handoff; unstarted queued keys are dropped.
    let afterTimeout = await pipeline.diagnostics()
    #expect(afterTimeout.activeDecodeCount == 2)
    #expect(afterTimeout.queuedDecodeCount == 0)
    #expect(afterTimeout.waiterCount == 0)
    #expect(probe.startedKeys() == [summaryKey, grid0])

    // Mounting view attaches to summaryKey and coalesces onto the exact same in-flight decode (no restart).
    let mountedSummaryTask = Task {
        try await pipeline.image(
            for: summaryKey,
            priority: LibraryCoverDecodePriority(epoch: 21, placement: .coverSummary, order: 0)
        )
    }
    try await waitForCoverPipelineCondition {
        (await pipeline.diagnostics()).waiterCount == 1
    }
    #expect(probe.snapshot().started == 2)

    // Release both active decodes: summaryKey delivers to mounted waiter, and detached grid0 also populates cache.
    probe.release(2)
    #expect(try await mountedSummaryTask.value != nil)
    try await waitForCoverPipelineCondition {
        (await pipeline.diagnostics()).activeDecodeCount == 0
    }
    #expect(probe.snapshot().started == 2)
    #expect(pipeline.cachedImage(for: summaryKey) != nil)
    #expect(pipeline.cachedImage(for: grid0) != nil)
    #expect(pipeline.cachedImage(for: grid1) == nil)
    #expect(pipeline.cachedImage(for: grid2) == nil)
    #expect(!pipeline.hasFailedDecode(for: grid1))
    #expect(!pipeline.hasFailedDecode(for: grid2))
}

@Test
func libraryCoverImagePipelinePrewarmExternalCancellationCancelsActiveAndQueuedWithoutFailingKeys() async throws {
    let probe = try LibraryCoverPipelineDecodeProbe(cost: 16, blocksUntilReleased: true)
    defer { probe.release(8) }
    let pipeline = LibraryCoverImagePipeline(
        configuration: .init(costLimitBytes: 4_096, countLimit: 32, maxConcurrentDecodes: 1),
        decoder: probe.decode
    )
    let activeKey = coverPipelineKey("prewarm-cancel-active")
    let queuedKey = coverPipelineKey("prewarm-cancel-queued")

    let prewarmTask = Task {
        await pipeline.prewarmVisibleCovers(
            gridKeys: [activeKey, queuedKey],
            epoch: 30,
            budgetNanoseconds: 5_000_000_000
        )
    }
    try await waitForCoverPipelineCondition {
        let diagnostics = await pipeline.diagnostics()
        return probe.snapshot().started == 1
            && diagnostics.activeDecodeCount == 1
            && diagnostics.queuedDecodeCount == 1
    }

    prewarmTask.cancel()
    _ = await prewarmTask.value
    try await waitForCoverPipelineCondition {
        let diagnostics = await pipeline.diagnostics()
        return diagnostics.queuedDecodeCount == 0 && diagnostics.waiterCount == 0
    }

    probe.release(1)
    try await waitForCoverPipelineCondition {
        (await pipeline.diagnostics()).activeDecodeCount == 0
    }
    #expect(probe.snapshot().started == 1)
    #expect(pipeline.cachedImage(for: activeKey) == nil)
    #expect(pipeline.cachedImage(for: queuedKey) == nil)
    #expect(!pipeline.hasFailedDecode(for: activeKey))
    #expect(!pipeline.hasFailedDecode(for: queuedKey))
}

@Test
func libraryCoverImagePipelineNewerPrewarmCancelsStaleDetachedHandoffs() async throws {
    let probe = try LibraryCoverPipelineDecodeProbe(cost: 16, blocksUntilReleased: true)
    defer { probe.release(8) }
    let pipeline = LibraryCoverImagePipeline(
        configuration: .init(costLimitBytes: 4_096, countLimit: 32, maxConcurrentDecodes: 2),
        decoder: probe.decode
    )
    let oldKey = coverPipelineKey("stale-handoff-old")
    let newKey = coverPipelineKey("stale-handoff-new")

    _ = await pipeline.prewarmVisibleCovers(
        gridKeys: [oldKey],
        epoch: 40,
        budgetNanoseconds: 25_000_000
    )
    #expect((await pipeline.diagnostics()).activeDecodeCount == 1)

    // A newer navigation epoch prewarm cancels stale waiterless detached handoffs from older epochs.
    _ = await pipeline.prewarmVisibleCovers(
        gridKeys: [newKey],
        epoch: 41,
        budgetNanoseconds: 25_000_000
    )
    probe.release(2)
    try await waitForCoverPipelineCondition {
        (await pipeline.diagnostics()).activeDecodeCount == 0
    }
    #expect(pipeline.cachedImage(for: oldKey) == nil)
    #expect(!pipeline.hasFailedDecode(for: oldKey))
    #expect(pipeline.cachedImage(for: newKey) != nil)
}

private func coverPipelineKey(_ name: String) -> LibraryCoverImageKey {
    LibraryCoverImageKey(
        path: "/Covers/Display/v1/\(name).jpg",
        revision: "revision-\(name)"
    )
}

private func waitForCoverPipelineCondition(
    _ condition: @escaping @Sendable () async -> Bool
) async throws {
    for _ in 0..<300 {
        if await condition() {
            return
        }
        try await Task.sleep(nanoseconds: 5_000_000)
    }
    throw LibraryCoverPipelineTestError.timeout
}

private func expectCoverPipelineCancellation(
    _ task: Task<CGImage?, Error>
) async {
    do {
        _ = try await task.value
        Issue.record("Expected the cover image request to be cancelled")
    } catch is CancellationError {
        return
    } catch {
        Issue.record("Expected CancellationError, got \(error)")
    }
}

private final class LibraryCoverPipelineDecodeProbe: @unchecked Sendable {
    struct Snapshot: Sendable {
        let started: Int
        let active: Int
        let maximumActive: Int
    }

    private let lock = NSLock()
    private let image: CGImage
    private let cost: Int
    private let semaphore: DispatchSemaphore?
    private var started = 0
    private var active = 0
    private var maximumActive = 0
    private var recordedStartedKeys: [LibraryCoverImageKey] = []

    init(cost: Int, blocksUntilReleased: Bool = false) throws {
        self.image = try makeCoverPipelineTestImage()
        self.cost = cost
        self.semaphore = blocksUntilReleased ? DispatchSemaphore(value: 0) : nil
    }

    func decode(_ key: LibraryCoverImageKey) -> LibraryDecodedCoverImage? {
        lock.lock()
        started += 1
        active += 1
        maximumActive = max(maximumActive, active)
        recordedStartedKeys.append(key)
        lock.unlock()

        semaphore?.wait()

        lock.lock()
        active = max(0, active - 1)
        lock.unlock()
        return LibraryDecodedCoverImage(image: image, cost: cost)
    }

    func startedKeys() -> [LibraryCoverImageKey] {
        lock.lock()
        defer { lock.unlock() }
        return recordedStartedKeys
    }

    func release(_ count: Int) {
        guard let semaphore else {
            return
        }
        for _ in 0..<count {
            semaphore.signal()
        }
    }

    func snapshot() -> Snapshot {
        lock.lock()
        defer { lock.unlock() }
        return Snapshot(
            started: started,
            active: active,
            maximumActive: maximumActive
        )
    }
}

private func makeCoverPipelineTestImage() throws -> CGImage {
    let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try #require(
        CGContext(
            data: nil,
            width: 2,
            height: 2,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    )
    context.setFillColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
    return try #require(context.makeImage())
}

private func writeCoverPipelineTestJPEG(width: Int, height: Int, to url: URL) throws {
    let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try #require(
        CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    )
    context.setFillColor(red: 0.18, green: 0.36, blue: 0.72, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let image = try #require(context.makeImage())
    let destination = try #require(
        CGImageDestinationCreateWithURL(
            url as CFURL,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        )
    )
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
}

private enum LibraryCoverPipelineTestError: Error {
    case timeout
}
