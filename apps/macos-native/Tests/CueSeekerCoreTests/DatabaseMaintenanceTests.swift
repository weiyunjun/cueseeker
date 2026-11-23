import Foundation
import Testing
@testable import CueSeekerCore

@Test
func reportsStorageStatsAndCompactsFreelistPages() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
        try? FileManager.default.removeItem(atPath: databaseURL.path + "-wal")
        try? FileManager.default.removeItem(atPath: databaseURL.path + "-shm")
    }

    let database = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)

    let subtitleFile = URL(fileURLWithPath: "/Media/Large.srt")
    let videoFile = URL(fileURLWithPath: "/Media/Large.mkv")
    let entries = (0..<5_000).map { index in
        SubtitleEntry(
            sequenceNumber: index + 1,
            startTimecode: "00:00:00,000",
            endTimecode: "00:00:01,000",
            startMilliseconds: index * 1_000,
            endMilliseconds: index * 1_000 + 500,
            text: "Searchable storage compaction line \(index) " + String(repeating: "payload ", count: 12)
        )
    }

    try database.replaceEntries(
        subtitleFile: subtitleFile,
        videoFile: videoFile,
        entries: entries
    )
    _ = try database.removeIndexedFolder(
        URL(fileURLWithPath: "/Media"),
        compactAfterRemovingSubtitles: false
    )
    // Move the cleared pages into the main file so the size comparison below does
    // not depend on whether the writes so far happened to trigger a checkpoint.
    try executeDatabaseTestSQLite(at: databaseURL, "PRAGMA wal_checkpoint(TRUNCATE);")

    let maintenance = try DatabaseMaintenanceDatabase(path: databaseURL)
    let statsAfterClear = try maintenance.storageStats()
    #expect(statsAfterClear.pageSize > 0)
    #expect(statsAfterClear.pageCount > 0)
    #expect(statsAfterClear.freelistCount > 0)
    #expect(statsAfterClear.freelistBytes > 0)
    #expect(statsAfterClear.databaseFileBytes > 0)

    try maintenance.compactStorage()

    let statsAfterCompact = try maintenance.storageStats()
    #expect(statsAfterCompact.freelistCount == 0)
    #expect(statsAfterCompact.freelistBytes == 0)
    #expect(statsAfterCompact.databaseFileBytes <= statsAfterClear.databaseFileBytes)
}

@Test
func databaseStorageStatsEvaluatesCompactionThresholdAndDiskSpace() {
    let belowSizeThreshold = DatabaseStorageStats(
        databaseFileBytes: 120 * 1024 * 1024,
        walFileBytes: 0,
        shmFileBytes: 0,
        pageSize: 4096,
        pageCount: 30_720,
        freelistCount: 10_000,
        autoVacuumMode: 0
    )
    #expect(!belowSizeThreshold.isCompactionRecommended)

    let belowRatioThreshold = DatabaseStorageStats(
        databaseFileBytes: 600 * 1024 * 1024,
        walFileBytes: 0,
        shmFileBytes: 0,
        pageSize: 4096,
        pageCount: 153_600,
        freelistCount: 30_000,
        autoVacuumMode: 0
    )
    #expect(!belowRatioThreshold.isCompactionRecommended)

    let recommended = DatabaseStorageStats(
        databaseFileBytes: 400 * 1024 * 1024,
        walFileBytes: 0,
        shmFileBytes: 0,
        pageSize: 4096,
        pageCount: 102_400,
        freelistCount: 30_000,
        autoVacuumMode: 0
    )
    #expect(recommended.isCompactionRecommended)
    #expect(!recommended.hasEnoughDiskSpaceForCompaction(availableBytes: 399 * 1024 * 1024))
    #expect(recommended.hasEnoughDiskSpaceForCompaction(availableBytes: 400 * 1024 * 1024))

    let smallDatabase = DatabaseStorageStats(
        databaseFileBytes: 10 * 1024 * 1024,
        walFileBytes: 0,
        shmFileBytes: 0,
        pageSize: 4096,
        pageCount: 2_560,
        freelistCount: 1_000,
        autoVacuumMode: 0
    )
    #expect(!smallDatabase.hasEnoughDiskSpaceForCompaction(availableBytes: 99 * 1024 * 1024))
    #expect(smallDatabase.hasEnoughDiskSpaceForCompaction(availableBytes: 100 * 1024 * 1024))
}
