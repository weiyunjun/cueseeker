import Foundation
import Testing
@testable import CueSeekerCore

@Test
func excerptListsSupportMetadataValidationSortingAndDeletion() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    let database = try ExcerptDatabase(path: databaseURL)
    #expect(try database.excerptLists().isEmpty)
    #expect(try database.firstExcerptListID() == nil)

    let simultaneousErrors = try database.validateExcerptList(
        name: String(repeating: "N", count: 31),
        description: String(repeating: "D", count: 101)
    )
    #expect(simultaneousErrors.nameError == .nameTooLong(
        maximumCharacters: 30,
        currentCharacters: 31
    ))
    #expect(simultaneousErrors.descriptionError == .descriptionTooLong(
        maximumCharacters: 100,
        currentCharacters: 101
    ))

    let older = try database.createExcerptList(
        name: "  Favorites  ",
        description: "First line\nSecond line",
        coverPath: "/tmp/favorites.jpg",
        createdAt: Date(timeIntervalSince1970: 100)
    )
    let newer = try database.createExcerptList(
        name: "Study",
        createdAt: Date(timeIntervalSince1970: 200)
    )
    #expect(older.name == "Favorites")
    #expect(older.description == "First line\nSecond line")
    #expect(older.coverPath == "/tmp/favorites.jpg")
    #expect(try database.excerptLists().map(\.id) == [older.id, newer.id])

    let duplicate = try database.validateExcerptList(
        name: "favorites",
        description: ""
    )
    #expect(duplicate.nameError == .duplicateName)
    #expect(throws: ExcerptListValidationError.duplicateName) {
        _ = try database.createExcerptList(name: "FAVORITES")
    }

    let updated = try database.updateExcerptList(
        id: older.id,
        name: "Favorites Updated",
        description: "",
        coverPath: nil
    )
    #expect(updated.name == "Favorites Updated")
    #expect(updated.description.isEmpty)
    #expect(updated.coverPath == nil)
    #expect(updated.createdAt == older.createdAt)

    #expect(try database.deleteExcerptList(id: newer.id) == newer)
    #expect(try database.deleteExcerptList(id: older.id).id == older.id)
    #expect(try database.excerptLists().isEmpty)
}

@Test
func excerptListOverviewCountsPerListAndDeduplicatesCueIDs() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let indexingDatabase = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)
    let excerptDatabase = try ExcerptDatabase(path: databaseURL)
    let subtitleFile = URL(fileURLWithPath: "/Media/Show/List Overview.srt")
    try indexingDatabase.replaceEntries(
        subtitleFile: subtitleFile,
        videoFile: URL(fileURLWithPath: "/Media/Show/List Overview.mkv"),
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:02,000",
                startMilliseconds: 1_000,
                endMilliseconds: 2_000,
                text: "Shared CueID"
            )
        ]
    )
    let selection = try #require(try PlaybackSubtitleDatabase(path: databaseURL).cueTextSelection(
        forSubtitleFile: subtitleFile,
        atMilliseconds: 1_500
    ))
    let cueID = try #require(selection.cueLineID)
    let firstList = try excerptDatabase.createExcerptList(name: "First")
    _ = try excerptDatabase.upsertExcerpt(selection: selection, listID: firstList.id)
    let secondList = try excerptDatabase.createExcerptList(name: "Second")
    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        INSERT INTO excerpts(list_id, cue_id, created_at)
        VALUES (\(secondList.id), \(cueID), '2026-07-24T00:00:00Z');
        """
    )

    let overview = try excerptDatabase.excerptListOverview()
    #expect(overview.lists.map(\.cueCount) == [1, 1])
    #expect(overview.uniqueCueCount == 1)
}

@Test
func recentExcerptPlaybackClearsTargetAnchorOnRemovalAndMoveWithoutFallbackRebind() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let indexingDatabase = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)
    let database = try ExcerptDatabase(path: databaseURL)
    let subtitleFile = URL(fileURLWithPath: "/Media/Show/Recent Excerpt.srt")
    try indexingDatabase.replaceEntries(
        subtitleFile: subtitleFile,
        videoFile: URL(fileURLWithPath: "/Media/Show/Recent Excerpt.mkv"),
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:02,000",
                startMilliseconds: 1_000,
                endMilliseconds: 2_000,
                text: "Older cue"
            ),
            SubtitleEntry(
                sequenceNumber: 2,
                startTimecode: "00:00:03,000",
                endTimecode: "00:00:04,000",
                startMilliseconds: 3_000,
                endMilliseconds: 4_000,
                text: "Newer cue"
            ),
        ]
    )
    let playbackDatabase = try PlaybackSubtitleDatabase(path: databaseURL)
    let olderSelection = try #require(try playbackDatabase.cueTextSelection(
        forSubtitleFile: subtitleFile,
        atMilliseconds: 1_500
    ))
    let newerSelection = try #require(try playbackDatabase.cueTextSelection(
        forSubtitleFile: subtitleFile,
        atMilliseconds: 3_500
    ))
    let olderCueID = try #require(olderSelection.cueLineID)
    let newerCueID = try #require(newerSelection.cueLineID)
    let primaryList = try database.createExcerptList(
        name: "Primary",
        createdAt: Date(timeIntervalSince1970: 50)
    )
    let older = try database.upsertExcerpt(
        selection: olderSelection,
        listID: primaryList.id,
        createdAt: Date(timeIntervalSince1970: 100)
    )
    let newer = try database.upsertExcerpt(
        selection: newerSelection,
        listID: primaryList.id,
        createdAt: Date(timeIntervalSince1970: 200)
    )

    let playedAt = Date(timeIntervalSince1970: 300)
    try database.recordRecentExcerptPlayback(
        listID: primaryList.id,
        cueID: olderCueID,
        playedAt: playedAt
    )

    var summary = try #require(try database.recentExcerptListSummaries().first)
    #expect(summary.list.id == primaryList.id)
    #expect(summary.list.recentSortOrder == "created_at_desc")
    #expect(summary.cueCount == 2)
    #expect(summary.resumeExcerpt?.id == older.id)
    #expect(summary.resumePosition == 1)

    _ = try database.removeExcerpt(id: older.id)
    let listAfterRemoveOlder = try #require(
        try database.excerptList(id: primaryList.id)
    )
    #expect(listAfterRemoveOlder.recentCueID == nil)
    #expect(listAfterRemoveOlder.recentPlayedAt == ISO8601DateFormatter().string(from: playedAt))
    summary = try #require(try database.recentExcerptListSummaries().first)
    #expect(summary.cueCount == 1)
    #expect(summary.resumeExcerpt == nil)
    #expect(summary.resumePosition == nil)

    try database.recordRecentExcerptPlayback(
        listID: primaryList.id,
        cueID: newerCueID,
        playedAt: playedAt
    )
    let destinationList = try database.createExcerptList(name: "Moved Target")
    _ = try database.moveExcerpt(id: newer.id, toListID: destinationList.id)
    let list = try #require(try database.excerptList(id: primaryList.id))
    #expect(list.recentCueID == nil)
    #expect(list.recentSortOrder == "created_at_desc")
    #expect(list.recentPlayedAt == ISO8601DateFormatter().string(from: playedAt))

    let summariesAfterEmptied = try database.recentExcerptListSummaries()
    #expect(summariesAfterEmptied.map(\.id) == [primaryList.id, destinationList.id])
    #expect(summariesAfterEmptied[0].cueCount == 0)
    #expect(summariesAfterEmptied[0].resumeExcerpt == nil)
    #expect(summariesAfterEmptied[0].resumePosition == nil)
    #expect(summariesAfterEmptied[0].list.recentPlayedAt == list.recentPlayedAt)
    #expect(summariesAfterEmptied[1].list.recentPlayedAt == nil)
}

@Test
func recordRecentExcerptPlaybackByListAndCueSkipsDeletedListMissingMembershipAndInvalidCues() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let indexingDatabase = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)
    let database = try ExcerptDatabase(path: databaseURL)
    let subtitleA = URL(fileURLWithPath: "/Media/Show/A.srt")
    let subtitleB = URL(fileURLWithPath: "/Media/Show/B.srt")
    try indexingDatabase.replaceEntries(
        subtitleFile: subtitleA,
        videoFile: URL(fileURLWithPath: "/Media/Show/A.mkv"),
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:02,000",
                startMilliseconds: 1_000,
                endMilliseconds: 2_000,
                text: "Cue A"
            )
        ]
    )
    try indexingDatabase.replaceEntries(
        subtitleFile: subtitleB,
        videoFile: URL(fileURLWithPath: "/Media/Show/B.mkv"),
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:02,000",
                startMilliseconds: 1_000,
                endMilliseconds: 2_000,
                text: "Cue B"
            )
        ]
    )
    let playbackDatabase = try PlaybackSubtitleDatabase(path: databaseURL)
    let cueAID = try #require(
        try playbackDatabase.cueTextSelection(forSubtitleFile: subtitleA, atMilliseconds: 1_500)?.cueLineID
    )
    let cueBID = try #require(
        try playbackDatabase.cueTextSelection(forSubtitleFile: subtitleB, atMilliseconds: 1_500)?.cueLineID
    )

    let list = try database.createExcerptList(name: "Study")
    _ = try database.upsertExcerpt(cueID: cueAID, listID: list.id)

    let firstPlayedAt = Date(timeIntervalSince1970: 1_000)
    try database.recordRecentExcerptPlayback(listID: list.id, cueID: cueAID, playedAt: firstPlayedAt)
    let afterValidRecord = try #require(try database.excerptList(id: list.id))
    #expect(afterValidRecord.recentCueID == cueAID)
    #expect(afterValidRecord.recentPlayedAt == ISO8601DateFormatter().string(from: firstPlayedAt))

    // Cue not saved in this list is silently skipped.
    try database.recordRecentExcerptPlayback(
        listID: list.id,
        cueID: cueBID,
        playedAt: Date(timeIntervalSince1970: 2_000)
    )
    let afterUnrelatedCue = try #require(try database.excerptList(id: list.id))
    #expect(afterUnrelatedCue.recentCueID == cueAID)
    #expect(afterUnrelatedCue.recentPlayedAt == afterValidRecord.recentPlayedAt)

    // Cue in list whose media left library is silently skipped.
    try indexingDatabase.replaceEntries(
        subtitleFile: subtitleA,
        videoFile: URL(fileURLWithPath: "/Media/Show/A.mkv"),
        entries: []
    )
    try database.recordRecentExcerptPlayback(
        listID: list.id,
        cueID: cueAID,
        playedAt: Date(timeIntervalSince1970: 3_000)
    )
    let afterInvalidCue = try #require(try database.excerptList(id: list.id))
    #expect(afterInvalidCue.recentPlayedAt == afterValidRecord.recentPlayedAt)

    // Deleted list is silently skipped without throwing or creating orphan rows.
    _ = try database.deleteExcerptList(id: list.id)
    try database.recordRecentExcerptPlayback(
        listID: list.id,
        cueID: cueAID,
        playedAt: Date(timeIntervalSince1970: 4_000)
    )
    #expect(try database.excerptList(id: list.id) == nil)
}

@Test
func readOnlyExcerptDatabaseLoadsRecentSummariesWithoutWriteAttemptWhenNoPlayableExcerpts() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    let indexingDatabase = try IndexingDatabase(path: databaseURL)
    let rwDatabase = try ExcerptDatabase(path: databaseURL)
    let subtitleFile = URL(fileURLWithPath: "/Media/Show/ReadOnly Summaries.srt")
    try indexingDatabase.replaceEntries(
        subtitleFile: subtitleFile,
        videoFile: URL(fileURLWithPath: "/Media/Show/ReadOnly Summaries.mkv"),
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:02,000",
                startMilliseconds: 1_000,
                endMilliseconds: 2_000,
                text: "Read only fallback cue"
            ),
        ]
    )
    let selection = try #require(try PlaybackSubtitleDatabase(path: databaseURL).cueTextSelection(
        forSubtitleFile: subtitleFile,
        atMilliseconds: 1_500
    ))
    let defaultList = try rwDatabase.createExcerptList(name: "Default")
    let saved = try rwDatabase.upsertExcerpt(selection: selection, listID: defaultList.id)
    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        UPDATE excerpt_lists
        SET recent_cue_id = 999999,
            recent_sort_order = 'created_at_desc',
            recent_played_at = '2026-10-22T00:00:00Z'
        WHERE id = \(defaultList.id);
        """
    )

    let readOnlyDB = try ExcerptDatabase(path: databaseURL, access: .readOnly)
    let fallbackSummaries = try readOnlyDB.recentExcerptListSummaries()
    #expect(fallbackSummaries.count == 1)
    #expect(fallbackSummaries.first?.resumeExcerpt == nil)
    #expect(fallbackSummaries.first?.resumePosition == nil)
    #expect(fallbackSummaries.first?.list.recentCueID == 999_999)

    let rwFallbackSummaries = try rwDatabase.recentExcerptListSummaries()
    #expect(rwFallbackSummaries.first?.resumeExcerpt == nil)
    #expect(rwFallbackSummaries.first?.list.recentCueID == 999_999)
    let persistedListAfterQuery = try #require(
        try rwDatabase.excerptList(id: defaultList.id)
    )
    #expect(persistedListAfterQuery.recentCueID == 999_999)

    _ = try rwDatabase.removeExcerpt(id: saved.id)
    let summaries = try readOnlyDB.recentExcerptListSummaries()
    #expect(summaries.count == 1)
    #expect(summaries.first?.id == defaultList.id)
    #expect(summaries.first?.cueCount == 0)
    #expect(summaries.first?.resumeExcerpt == nil)
    #expect(summaries.first?.resumePosition == nil)
    #expect(summaries.first?.list.recentPlayedAt == "2026-10-22T00:00:00Z")

    let overview = try readOnlyDB.excerptListOverview()
    #expect(!overview.lists.isEmpty)
}

@Test
func recentExcerptListSummariesIncludesNeverPlayedPlayableListsOrderedByCreatedAt() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let indexingDatabase = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)
    let database = try ExcerptDatabase(path: databaseURL)
    let subtitleFile = URL(fileURLWithPath: "/Media/Show/Never Played Excerpt.srt")
    try indexingDatabase.replaceEntries(
        subtitleFile: subtitleFile,
        videoFile: URL(fileURLWithPath: "/Media/Show/Never Played Excerpt.mkv"),
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:02,000",
                startMilliseconds: 1_000,
                endMilliseconds: 2_000,
                text: "Cue 1"
            ),
            SubtitleEntry(
                sequenceNumber: 2,
                startTimecode: "00:00:03,000",
                endTimecode: "00:00:04,000",
                startMilliseconds: 3_000,
                endMilliseconds: 4_000,
                text: "Cue 2"
            )
        ]
    )
    let playbackDatabase = try PlaybackSubtitleDatabase(path: databaseURL)
    let selection1 = try #require(try playbackDatabase.cueTextSelection(
        forSubtitleFile: subtitleFile,
        atMilliseconds: 1_500
    ))
    let selection2 = try #require(try playbackDatabase.cueTextSelection(
        forSubtitleFile: subtitleFile,
        atMilliseconds: 3_500
    ))

    let defaultList = try database.createExcerptList(
        name: "Default",
        createdAt: Date(timeIntervalSince1970: 100)
    )
    let secondList = try database.createExcerptList(
        name: "Second Unplayed",
        createdAt: Date(timeIntervalSince1970: 200)
    )
    let playedList = try database.createExcerptList(
        name: "Played List",
        createdAt: Date(timeIntervalSince1970: 300)
    )
    let emptyList = try database.createExcerptList(
        name: "Empty List",
        createdAt: Date(timeIntervalSince1970: 400)
    )

    _ = try database.upsertExcerpt(selection: selection1, listID: defaultList.id)
    _ = try database.upsertExcerpt(selection: selection2, listID: secondList.id)
    let playedExcerpt = try database.upsertExcerpt(selection: selection1, listID: playedList.id)
    try database.recordRecentExcerptPlayback(
        listID: playedList.id,
        cueID: try #require(selection1.cueLineID),
        playedAt: Date(timeIntervalSince1970: 500)
    )

    let summaries = try database.recentExcerptListSummaries()
    // Never Played lists order by Date Edited: Newest to Oldest (secondList saved after defaultList; emptyList untouched).
    #expect(summaries.map(\.id) == [playedList.id, secondList.id, defaultList.id, emptyList.id])
    #expect(summaries[0].resumeExcerpt?.id == playedExcerpt.id)
    #expect(summaries[0].resumePosition == 1)
    #expect(summaries[1].list.recentPlayedAt == nil)
    #expect(summaries[1].resumeExcerpt == nil)
    #expect(summaries[1].resumePosition == nil)
    #expect(summaries[2].list.recentPlayedAt == nil)
    #expect(summaries[2].resumeExcerpt == nil)
    #expect(summaries[2].resumePosition == nil)
    #expect(summaries[3].cueCount == 0)
    #expect(summaries[3].list.recentPlayedAt == nil)
    #expect(summaries[3].resumeExcerpt == nil)
    #expect(summaries[3].resumePosition == nil)
}

@Test
func excerptSaveMoveAndDuplicateUseListScopeAndPreserveMetadata() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let indexingDatabase = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)
    let database = try ExcerptDatabase(path: databaseURL)
    let subtitleFile = URL(fileURLWithPath: "/Media/Show/List Transfer.srt")
    try indexingDatabase.replaceEntries(
        subtitleFile: subtitleFile,
        videoFile: URL(fileURLWithPath: "/Media/Show/List Transfer.mkv"),
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:02,000",
                startMilliseconds: 1_000,
                endMilliseconds: 2_000,
                text: "Duplicate this Cue."
            ),
            SubtitleEntry(
                sequenceNumber: 2,
                startTimecode: "00:00:03,000",
                endTimecode: "00:00:04,000",
                startMilliseconds: 3_000,
                endMilliseconds: 4_000,
                text: "Move this Cue."
            ),
        ]
    )
    let defaultList = try database.createExcerptList(
        name: "Default",
        createdAt: Date(timeIntervalSince1970: 100)
    )
    let destinationList = try database.createExcerptList(
        name: "Destination",
        createdAt: Date(timeIntervalSince1970: 200)
    )
    let firstSelection = try #require(
        try PlaybackSubtitleDatabase(path: databaseURL).cueTextSelection(
            forSubtitleFile: subtitleFile,
            atMilliseconds: 1_500
        )
    )
    let secondSelection = try #require(
        try PlaybackSubtitleDatabase(path: databaseURL).cueTextSelection(
            forSubtitleFile: subtitleFile,
            atMilliseconds: 3_500
        )
    )
    let firstCueID = try #require(firstSelection.cueLineID)

    let transitionalSave = try database.upsertExcerpt(selection: firstSelection)
    #expect(try database.excerptRelation(id: transitionalSave.id)?.listID == defaultList.id)
    #expect(try database.excerpt(cueID: firstCueID)?.id == transitionalSave.id)
    #expect(try database.excerpt(
        cueID: firstCueID,
        listID: destinationList.id
    ) == nil)
    _ = try database.removeExcerpt(id: transitionalSave.id)

    let createdAt = Date(timeIntervalSince1970: 1_700_000_000)
    let sourceToDuplicate = try database.upsertExcerpt(
        selection: firstSelection,
        listID: defaultList.id,
        createdAt: createdAt
    )
    let duplicate = try database.duplicateExcerpt(
        id: sourceToDuplicate.id,
        toListID: destinationList.id
    )
    #expect(duplicate.id != sourceToDuplicate.id)
    #expect(duplicate.listID == destinationList.id)
    #expect(duplicate.createdAt == sourceToDuplicate.createdAt)
    #expect(try database.excerptRelation(id: sourceToDuplicate.id) != nil)
    #expect(throws: ExcerptTransferError.destinationAlreadyContainsCue(
        listID: destinationList.id
    )) {
        _ = try database.duplicateExcerpt(
            id: sourceToDuplicate.id,
            toListID: destinationList.id
        )
    }

    let sourceToMove = try database.upsertExcerpt(
        selection: secondSelection,
        listID: defaultList.id,
        createdAt: createdAt
    )
    #expect(throws: ExcerptTransferError.destinationUnavailable) {
        _ = try database.moveExcerpt(id: sourceToMove.id, toListID: 99_999)
    }
    #expect(try database.excerptRelation(id: sourceToMove.id) != nil)

    let moved = try database.moveExcerpt(
        id: sourceToMove.id,
        toListID: destinationList.id
    )
    #expect(moved.id != sourceToMove.id)
    #expect(moved.createdAt == sourceToMove.createdAt)
    #expect(try database.excerptRelation(id: sourceToMove.id) == nil)
    #expect(try database.excerptRelations(listID: defaultList.id).map(\.id) == [
        sourceToDuplicate.id
    ])
    #expect(Set(try database.excerptRelations(listID: destinationList.id).map(\.id)) == Set([
        duplicate.id, moved.id
    ]))
}

@Test
func excerptPersistsCueIdentityAndCreatedAt() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let database = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)

    let subtitleFile = URL(fileURLWithPath: "/Media/Show/Episode 1.srt")
    let videoFile = URL(fileURLWithPath: "/Media/Show/Episode 1.mkv")
    try database.replaceEntries(
        subtitleFile: subtitleFile,
        videoFile: videoFile,
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:03,000",
                startMilliseconds: 1_000,
                endMilliseconds: 3_000,
                text: "First saved line.\nSecond saved line."
            )
        ]
    )

    let selection = try #require(try PlaybackSubtitleDatabase(path: database.path).cueTextSelection(
        forSubtitleFile: subtitleFile,
        atMilliseconds: 1_500
    ))
    let createdAt = Date(timeIntervalSince1970: 1_700_000_000)
    _ = try ExcerptDatabase(path: database.path).createExcerptList(name: "Default")

    let excerpt = try ExcerptDatabase(path: database.path).upsertExcerpt(
        selection: selection,
        createdAt: createdAt
    )
    let duplicate = try ExcerptDatabase(path: database.path).upsertExcerpt(
        selection: selection,
        createdAt: Date(timeIntervalSince1970: 1_800_000_000)
    )

    #expect(excerpt.id == duplicate.id)
    #expect(excerpt.subtitlePath == subtitleFile.path)
    #expect(excerpt.subtitleFormat == .srt)
    #expect(excerpt.videoPath == videoFile.path)
    #expect(excerpt.videoName == "Episode 1.mkv")
    #expect(excerpt.startMilliseconds == 1_000)
    #expect(excerpt.endMilliseconds == 3_000)
    #expect(excerpt.cueLines == ["First saved line.", "Second saved line."])
    #expect(excerpt.isValid)
    #expect(excerpt.createdAt == ISO8601DateFormatter().string(from: createdAt))
    #expect(duplicate.createdAt == excerpt.createdAt)
    #expect(try ExcerptDatabase(path: database.path).excerpts().count == 1)
}

@Test
func cueContentsResolveCurrentCueDataInRequestedOrder() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let database = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)
    let subtitleFile = URL(fileURLWithPath: "/Media/Show/Cue Contents.srt")
    let videoFile = URL(fileURLWithPath: "/Media/Show/Cue Contents.mkv")
    try database.replaceEntries(
        subtitleFile: subtitleFile,
        videoFile: videoFile,
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:02,000",
                startMilliseconds: 1_000,
                endMilliseconds: 2_000,
                text: "First canonical Cue."
            ),
            SubtitleEntry(
                sequenceNumber: 2,
                startTimecode: "00:00:03,000",
                endTimecode: "00:00:04,000",
                startMilliseconds: 3_000,
                endMilliseconds: 4_000,
                text: "Second canonical Cue."
            ),
        ]
    )
    let firstID = try #require(try PlaybackSubtitleDatabase(path: database.path).cueTextSelection(
        forSubtitleFile: subtitleFile,
        atMilliseconds: 1_500
    )?.cueLineID)
    let secondID = try #require(try PlaybackSubtitleDatabase(path: database.path).cueTextSelection(
        forSubtitleFile: subtitleFile,
        atMilliseconds: 3_500
    )?.cueLineID)

    let contents = try CueContentDatabase(path: database.path).cueContents(
        forCueIDs: [secondID, firstID, secondID, -1]
    )
    #expect(contents.map(\.cueID) == [secondID, firstID])
    #expect(contents.map(\.content) == [
        "Second canonical Cue.",
        "First canonical Cue.",
    ])
    #expect(contents.allSatisfy { $0.videoPath == videoFile.path })
}

@Test
func excerptResidentSnapshotLoadsRelationsCurrentCueContentAndFacetsTogether() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let database = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)
    let subtitleFile = URL(fileURLWithPath: "/Media/Show/Resident Excerpt.srt")
    let videoFile = URL(fileURLWithPath: "/Media/Show/Resident Excerpt.mkv")
    try database.replaceEntries(
        subtitleFile: subtitleFile,
        videoFile: videoFile,
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:02,000",
                startMilliseconds: 1_000,
                endMilliseconds: 2_000,
                text: "Resident Cue"
            ),
        ]
    )
    let selection = try #require(try PlaybackSubtitleDatabase(path: database.path).cueTextSelection(
        forSubtitleFile: subtitleFile,
        atMilliseconds: 1_500
    ))
    let cueID = try #require(selection.cueLineID)
    _ = try ExcerptDatabase(path: database.path).createExcerptList(name: "Default")
    let saved = try ExcerptDatabase(path: database.path).upsertExcerpt(
        selection: selection,
        createdAt: Date(timeIntervalSince1970: 1_700_000_000)
    )
    try LibraryDatabase(path: databaseURL).setLibraryWatchState(
        videoFile: videoFile,
        duration: nil,
        state: .finished
    )

    let snapshot = try ExcerptDatabase(path: database.path).excerptResidentSnapshot()

    #expect(snapshot.relations.map(\.id) == [saved.id])
    #expect(snapshot.relations.map(\.cueID) == snapshot.cueContents.map(\.cueID))
    #expect(snapshot.cueContents.map(\.content) == ["Resident Cue"])
    #expect(snapshot.facetSnapshot.cueIDs == [cueID])
    #expect(snapshot.facetSnapshot.distribution.totalCount == 1)
    #expect(snapshot.facetSnapshot.distribution.durationCounts[.oneToUnderThreeSeconds] == 1)
    #expect(snapshot.facetSnapshot.distribution.characterCounts[.elevenToTwenty] == 1)
    #expect(snapshot.facetSnapshot.distribution.watchStateCounts[.finished] == 1)
    #expect(snapshot.facetSnapshot.distribution.folderCounts == ["/Media/Show": 1])
    #expect(snapshot.facetSnapshot.filteredCueIDs(
        using: CueFacetFilter(watchStates: [.finished]),
        limit: 1
    ).cueIDs == [cueID])
    #expect(snapshot.facetSnapshot.filteredCueIDs(
        using: CueFacetFilter(watchStates: [.unwatched]),
        limit: 1
    ).cueIDs.isEmpty)
}

@Test
func excerptResidentSnapshotKeepsAvailableCueContentBesideUnavailableCue() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let database = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)

    let availableFolder = URL(fileURLWithPath: "/Media/Available")
    let availableSubtitle = availableFolder.appendingPathComponent("Episode 1.srt")
    let availableVideo = availableFolder.appendingPathComponent("Episode 1.mkv")
    try database.replaceEntries(
        subtitleFile: availableSubtitle,
        videoFile: availableVideo,
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:02,000",
                startMilliseconds: 1_000,
                endMilliseconds: 2_000,
                text: "Available Cue"
            ),
        ]
    )

    let unavailableFolder = URL(fileURLWithPath: "/Media/Unavailable")
    let unavailableSubtitle = unavailableFolder.appendingPathComponent("Episode 2.srt")
    let unavailableVideo = unavailableFolder.appendingPathComponent("Episode 2.mkv")
    try database.replaceEntries(
        subtitleFile: unavailableSubtitle,
        videoFile: unavailableVideo,
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:03,000",
                endTimecode: "00:00:04,000",
                startMilliseconds: 3_000,
                endMilliseconds: 4_000,
                text: "Unavailable Cue"
            ),
        ]
    )
    // Display Title is the video's, so the Library rows name both excerpts.
    try LibraryDatabase(path: database.path).refreshPresentationAfterIndexedContentChange()

    let playbackDatabase = try PlaybackSubtitleDatabase(path: database.path)
    let availableSelection = try #require(
        try playbackDatabase.cueTextSelection(
            forSubtitleFile: availableSubtitle,
            atMilliseconds: 1_500
        )
    )
    let unavailableSelection = try #require(
        try playbackDatabase.cueTextSelection(
            forSubtitleFile: unavailableSubtitle,
            atMilliseconds: 3_500
        )
    )
    let availableCueID = try #require(availableSelection.cueLineID)
    let excerptDatabase = try ExcerptDatabase(path: database.path)
    _ = try excerptDatabase.createExcerptList(name: "Default")
    let availableExcerpt = try excerptDatabase.upsertExcerpt(
        selection: availableSelection,
        createdAt: Date(timeIntervalSince1970: 1_700_000_000)
    )
    let unavailableExcerpt = try excerptDatabase.upsertExcerpt(
        selection: unavailableSelection,
        createdAt: Date(timeIntervalSince1970: 1_700_000_100)
    )

    try database.replaceEntries(
        subtitleFile: unavailableSubtitle,
        videoFile: unavailableVideo,
        entries: []
    )
    try LibraryDatabase(path: database.path).refreshPresentationAfterIndexedContentChange()

    let snapshot = try excerptDatabase.excerptResidentSnapshot()
    let resolvedByID = Dictionary(
        uniqueKeysWithValues: snapshot.resolvedExcerpts.map { ($0.id, $0) }
    )
    let resolvedAvailable = try #require(resolvedByID[availableExcerpt.id])
    let resolvedUnavailable = try #require(resolvedByID[unavailableExcerpt.id])

    #expect(snapshot.relations.count == 2)
    #expect(snapshot.cueContents.map(\.cueID) == [availableCueID])
    #expect(snapshot.cueContents.map(\.content) == ["Available Cue"])
    #expect(resolvedAvailable.subtitleFileID != nil)
    #expect(resolvedAvailable.isValid)
    #expect(resolvedAvailable.displayTitle == "Available - 01")
    #expect(!resolvedUnavailable.isValid)
    #expect(resolvedUnavailable.unavailableReason == .cueMissing)
    #expect(resolvedUnavailable.displayTitle == "Unavailable - 01")
    #expect(resolvedUnavailable.displayTitle != resolvedUnavailable.videoName)
}

@Test
func excerptRelationSchemaAllowsOneCueInDifferentListsOnly() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let database = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)

    let subtitleFile = URL(fileURLWithPath: "/Media/Show/Relation Lists.srt")
    let videoFile = URL(fileURLWithPath: "/Media/Show/Relation Lists.mkv")
    try database.replaceEntries(
        subtitleFile: subtitleFile,
        videoFile: videoFile,
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:02,000",
                startMilliseconds: 1_000,
                endMilliseconds: 2_000,
                text: "One Cue, two relation lists."
            ),
            SubtitleEntry(
                sequenceNumber: 2,
                startTimecode: "00:00:03,000",
                endTimecode: "00:00:07,000",
                startMilliseconds: 3_000,
                endMilliseconds: 7_000,
                text: "Default list only."
            ),
        ]
    )
    let selection = try #require(try PlaybackSubtitleDatabase(path: database.path).cueTextSelection(
        forSubtitleFile: subtitleFile,
        atMilliseconds: 1_500
    ))
    let cueID = try #require(selection.cueLineID)
    let defaultList = try ExcerptDatabase(path: database.path).createExcerptList(name: "Default")
    let defaultExcerpt = try ExcerptDatabase(path: database.path).upsertExcerpt(
        selection: selection,
        listID: defaultList.id,
        createdAt: Date(timeIntervalSince1970: 100)
    )
    let defaultOnlySelection = try #require(
        try PlaybackSubtitleDatabase(path: database.path).cueTextSelection(
            forSubtitleFile: subtitleFile,
            atMilliseconds: 3_500
        )
    )
    let defaultOnlyCueID = try #require(defaultOnlySelection.cueLineID)
    let defaultOnlyExcerpt = try ExcerptDatabase(path: database.path).upsertExcerpt(
        selection: defaultOnlySelection,
        listID: defaultList.id,
        createdAt: Date(timeIntervalSince1970: 200)
    )

    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        INSERT INTO excerpt_lists(
            id,
            name,
            normalized_name,
            description,
            cover_path,
            created_at
        )
        VALUES (
            2,
            'Future List',
            'future list',
            '',
            NULL,
            '2026-07-21T00:00:00Z'
        );
        INSERT INTO excerpts(list_id, cue_id, created_at)
        VALUES (2, \(cueID), '2026-07-21T00:00:01Z');
        """
    )

    #expect(
        try ExcerptDatabase(path: database.path).excerptRelations(
            listID: ExcerptListIdentity.defaultListID
        ).map(\.id) == [defaultExcerpt.id, defaultOnlyExcerpt.id]
    )
    let futureRelation = try #require(try ExcerptDatabase(path: database.path).excerptRelations(listID: 2).first)
    #expect(futureRelation.cueID == cueID)
    #expect(futureRelation.listID == 2)

    let defaultSnapshot = try ExcerptDatabase(path: database.path)
        .excerptResidentSnapshot(listID: ExcerptListIdentity.defaultListID)
    let futureSnapshot = try ExcerptDatabase(path: database.path)
        .excerptResidentSnapshot(listID: 2)
    #expect(defaultSnapshot.facetSnapshot.distribution.totalCount == 2)
    #expect(Set(defaultSnapshot.facetSnapshot.cueIDs) == [cueID, defaultOnlyCueID])
    #expect(futureSnapshot.facetSnapshot.distribution.totalCount == 1)
    #expect(futureSnapshot.facetSnapshot.cueIDs == [cueID])

    do {
        try executeDatabaseTestSQLite(
            at: databaseURL,
            """
            INSERT INTO excerpts(list_id, cue_id, created_at)
            VALUES (2, \(cueID), '2026-07-21T00:00:02Z');
            """
        )
        Issue.record("Expected one Excerpt relation per Cue inside one list")
    } catch {
        // Expected unique(list_id, cue_id) enforcement.
    }
}

@Test
func excerptPersistsAndResolvesCueID() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let database = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)
    let subtitleFile = URL(fileURLWithPath: "/Media/Show/Permanent Identity.srt")
    let videoFile = URL(fileURLWithPath: "/Media/Show/Permanent Identity.mkv")
    try database.replaceEntries(
        subtitleFile: subtitleFile,
        videoFile: videoFile,
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:03,000",
                startMilliseconds: 1_000,
                endMilliseconds: 3_000,
                text: "CueID is the Excerpt relationship."
            )
        ]
    )

    let selection = try #require(try PlaybackSubtitleDatabase(path: database.path).cueTextSelection(
        forSubtitleFile: subtitleFile,
        atMilliseconds: 1_500
    ))
    let cueID = try #require(selection.cueLineID)
    let defaultList = try ExcerptDatabase(path: database.path).createExcerptList(name: "Default")
    let excerpt = try ExcerptDatabase(path: database.path).upsertExcerpt(
        selection: selection,
        listID: defaultList.id
    )

    let relation = try #require(try ExcerptDatabase(path: database.path).excerptRelation(id: excerpt.id))
    #expect(relation.cueID == cueID)
    #expect(relation.listID == defaultList.id)
    #expect(try ExcerptDatabase(path: database.path).excerptLists().map(\.id) == [defaultList.id])

    let cueContent = try CueContentDatabase(path: database.path).cueContents(forCueIDs: [cueID])
    #expect(cueContent.first?.cueID == cueID)

}

@Test
func rebuildingSubtitlePreservesCueIDAndExcerptWhenContentChanges() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let database = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)

    let subtitleFile = URL(fileURLWithPath: "/Media/Show/Reindexed Excerpt.srt")
    let videoFile = URL(fileURLWithPath: "/Media/Show/Reindexed Excerpt.mkv")
    let originalEntry = SubtitleEntry(
        sequenceNumber: 1,
        startTimecode: "00:00:01,000",
        endTimecode: "00:00:03,000",
        startMilliseconds: 1_000,
        endMilliseconds: 3_000,
        text: "Original saved cue."
    )
    try database.replaceEntries(
        subtitleFile: subtitleFile,
        videoFile: videoFile,
        entries: [originalEntry]
    )

    let originalCue = try #require(
        try PlaybackSubtitleDatabase(path: database.path).cueLineRecords(forSubtitleFile: subtitleFile).first
    )
    _ = try ExcerptDatabase(path: database.path).createExcerptList(name: "Default")
    let originalExcerpt = try ExcerptDatabase(path: database.path).upsertExcerpt(
        selection: excerptSelection(originalCue),
        createdAt: Date(timeIntervalSince1970: 1_700_000_000)
    )

    try database.replaceEntries(
        subtitleFile: subtitleFile,
        videoFile: videoFile,
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:03,000",
                startMilliseconds: 1_000,
                endMilliseconds: 3_000,
                text: "Updated saved cue."
            ),
        ]
    )

    let rebuiltCue = try #require(
        try PlaybackSubtitleDatabase(path: database.path).cueLineRecords(forSubtitleFile: subtitleFile).first
    )
    let rebuiltRelation = try #require(
        try ExcerptDatabase(path: database.path).excerptRelation(id: originalExcerpt.id)
    )
    let rebuiltExcerpt = try #require(try ExcerptDatabase(path: database.path).excerpt(id: originalExcerpt.id))

    #expect(rebuiltCue.id == originalCue.id)
    #expect(rebuiltRelation.id == originalExcerpt.id)
    #expect(rebuiltRelation.cueID == rebuiltCue.id)
    #expect(rebuiltExcerpt.content == "Updated saved cue.")
    #expect(
        rebuiltExcerpt.contentChange == ExcerptCueContentChange(
            previousContent: "Original saved cue.",
            currentContent: "Updated saved cue."
        )
    )
    #expect(rebuiltExcerpt.createdAt == originalExcerpt.createdAt)
}

@Test
func excerptStoresSameTimeSiblingCuesSeparatelyAndDeduplicatesOneIdentity() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let database = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)

    let subtitleFile = URL(fileURLWithPath: "/Media/Same Time.ass")
    let videoFile = URL(fileURLWithPath: "/Media/Same Time.mkv")
    try database.replaceCueGroups(
        subtitleFile: subtitleFile,
        videoFile: videoFile,
        format: .ass,
        cueGroups: [
            SubtitleCueGroup(
                sequenceNumber: nil,
                startTimecode: "0:00:01.00",
                endTimecode: "0:00:03.00",
                startMilliseconds: 1_000,
                endMilliseconds: 3_000,
                searchContent: "Chinese upper cue\nJapanese lower cue",
                cueLines: [
                    testCueLine(
                        eventIndex: 10,
                        startMilliseconds: 1_000,
                        endMilliseconds: 3_000,
                        content: "Chinese upper cue",
                        displayOrder: 0
                    ),
                    testCueLine(
                        eventIndex: 11,
                        startMilliseconds: 1_000,
                        endMilliseconds: 3_000,
                        content: "Japanese lower cue",
                        displayOrder: 1
                    ),
                ]
            )
        ]
    )
    let cueRecords = try PlaybackSubtitleDatabase(path: database.path).cueLineRecords(forSubtitleFile: subtitleFile)
    let topSelection = excerptSelection(cueRecords[0])
    let bottomSelection = excerptSelection(cueRecords[1])
    _ = try ExcerptDatabase(path: database.path).createExcerptList(name: "Default")

    let top = try ExcerptDatabase(path: database.path).upsertExcerpt(
        selection: topSelection,
        createdAt: Date(timeIntervalSince1970: 1_700_000_000)
    )
    let bottom = try ExcerptDatabase(path: database.path).upsertExcerpt(
        selection: bottomSelection,
        createdAt: Date(timeIntervalSince1970: 1_800_000_000)
    )
    let duplicateBottom = try ExcerptDatabase(path: database.path).upsertExcerpt(
        selection: bottomSelection,
        createdAt: Date(timeIntervalSince1970: 1_900_000_000)
    )

    #expect(top.id != bottom.id)
    #expect(bottom.id == duplicateBottom.id)
    #expect(top.cueIdentity == topSelection.cueIdentity)
    #expect(bottom.cueIdentity == bottomSelection.cueIdentity)
    #expect(duplicateBottom.createdAt == bottom.createdAt)
    #expect(try ExcerptDatabase(path: database.path).excerpts().count == 2)
    #expect(try ExcerptDatabase(path: database.path).removeExcerpt(id: bottom.id))
    #expect(try ExcerptDatabase(path: database.path).excerpt(id: top.id) != nil)
    #expect(try ExcerptDatabase(path: database.path).excerpt(id: bottom.id) == nil)
}

@Test
func removingIndexedFolderPreservesCueBoundExcerptRelation() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let database = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)

    let folder = URL(fileURLWithPath: "/Media/Show")
    let subtitleFile = folder.appendingPathComponent("Episode 1.srt")
    let videoFile = folder.appendingPathComponent("Episode 1.mkv")
    try database.replaceEntries(
        subtitleFile: subtitleFile,
        videoFile: videoFile,
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:03,000",
                startMilliseconds: 1_000,
                endMilliseconds: 3_000,
                text: "Excerpt should survive index removal."
            )
        ]
    )
    let selection = try #require(try PlaybackSubtitleDatabase(path: database.path).cueTextSelection(
        forSubtitleFile: subtitleFile,
        atMilliseconds: 1_500
    ))
    _ = try ExcerptDatabase(path: database.path).createExcerptList(name: "Default")
    let savedExcerpt = try ExcerptDatabase(path: database.path).upsertExcerpt(
        selection: selection
    )

    try database.removeIndexedFolder(folder)

    #expect(try SearchDatabase(path: database.path).searchPage("Excerpt", limit: 10).results.isEmpty)
    let unavailableExcerpt = try #require(
        try ExcerptDatabase(path: database.path).excerpts().first
    )
    #expect(unavailableExcerpt.id == savedExcerpt.id)
    #expect(!unavailableExcerpt.isValid)
    #expect(unavailableExcerpt.unavailableReason == .libraryUnavailable)
    #expect(unavailableExcerpt.content == "Excerpt should survive index removal.")
    #expect(unavailableExcerpt.cueGroupContent == "Excerpt should survive index removal.")
    #expect(
        try ExcerptDatabase(path: database.path).excerptRelations()
            .map(\.id) == [savedExcerpt.id]
    )
}

@Test
func excerptSavesByCueIDIntoEachListWithoutDuplicatingWithinOne() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let indexingDatabase = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)
    let excerptDatabase = try ExcerptDatabase(path: databaseURL)
    let subtitleFile = URL(fileURLWithPath: "/Media/Show/Save By CueID.srt")
    try indexingDatabase.replaceEntries(
        subtitleFile: subtitleFile,
        videoFile: URL(fileURLWithPath: "/Media/Show/Save By CueID.mkv"),
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:02,000",
                startMilliseconds: 1_000,
                endMilliseconds: 2_000,
                text: "Saved from the Search table"
            )
        ]
    )
    let selection = try #require(try PlaybackSubtitleDatabase(path: databaseURL).cueTextSelection(
        forSubtitleFile: subtitleFile,
        atMilliseconds: 1_500
    ))
    let cueID = try #require(selection.cueLineID)
    let defaultListID = try excerptDatabase.createExcerptList(name: "Default").id
    let secondList = try excerptDatabase.createExcerptList(name: "Second")

    // The Search table has only the Cue, so the save goes in by CueID.
    let saved = try excerptDatabase.upsertExcerpt(
        cueID: cueID,
        listID: defaultListID
    )
    #expect(try excerptDatabase.excerpt(cueID: cueID, listID: defaultListID)?.id == saved.id)

    // The same Cue still reaches another list.
    _ = try excerptDatabase.upsertExcerpt(cueID: cueID, listID: secondList.id)
    #expect(try excerptDatabase.excerpts(listID: secondList.id).count == 1)

    // Saving again into a list that already holds the Cue adds nothing.
    let repeated = try excerptDatabase.upsertExcerpt(
        cueID: cueID,
        listID: defaultListID
    )
    #expect(repeated.id == saved.id)
    #expect(try excerptDatabase.excerpts(listID: defaultListID).count == 1)
    #expect(try excerptDatabase.uniqueExcerptCueCount() == 1)
}

@Test
func cuesAndExcerptsLeaveTheLibraryWithTheTombstoneOrTheirFolder() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let database = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)
    let staying = URL(fileURLWithPath: "/Media/Stays/Episode 1.srt")
    let tombstoned = URL(fileURLWithPath: "/Media/Stays/Episode 2.srt")
    let removed = URL(fileURLWithPath: "/Media/Goes/Episode 1.srt")
    for (subtitleFile, text) in [
        (staying, "Stays in the library"),
        (tombstoned, "Goes to the tombstone"),
        (removed, "Leaves with its folder"),
    ] {
        try database.replaceEntries(
            subtitleFile: subtitleFile,
            videoFile: subtitleFile.deletingPathExtension().appendingPathExtension("mkv"),
            entries: [
                SubtitleEntry(
                    sequenceNumber: 1,
                    startTimecode: "00:00:01,000",
                    endTimecode: "00:00:03,000",
                    startMilliseconds: 1_000,
                    endMilliseconds: 3_000,
                    text: text
                )
            ]
        )
    }
    let playbackDatabase = try PlaybackSubtitleDatabase(path: databaseURL)
    let excerptDatabase = try ExcerptDatabase(path: databaseURL)
    _ = try excerptDatabase.createExcerptList(name: "Default")
    var cueIDs: [Int64] = []
    var excerptIDs: [Int64] = []
    for subtitleFile in [staying, tombstoned, removed] {
        let selection = try #require(try playbackDatabase.cueTextSelection(
            forSubtitleFile: subtitleFile,
            atMilliseconds: 1_500
        ))
        cueIDs.append(try #require(selection.cueLineID))
        excerptIDs.append(try excerptDatabase.upsertExcerpt(selection: selection).id)
    }
    let cueContentDatabase = try CueContentDatabase(path: databaseURL)
    #expect(try cueContentDatabase.liveCueIDs(among: cueIDs) == Set(cueIDs))
    #expect(try excerptDatabase.validExcerptIDs(among: excerptIDs) == Set(excerptIDs))

    try database.replaceEntries(
        subtitleFile: tombstoned,
        videoFile: tombstoned.deletingPathExtension().appendingPathExtension("mkv"),
        entries: []
    )
    try database.removeIndexedFolder(URL(fileURLWithPath: "/Media/Goes"))

    #expect(try cueContentDatabase.liveCueIDs(among: cueIDs + [9_999]) == [cueIDs[0]])
    #expect(try excerptDatabase.validExcerptIDs(among: excerptIDs + [9_999]) == [excerptIDs[0]])

    let overviewAfterRemoval = try excerptDatabase.excerptListOverview()
    let defaultSummary = try #require(overviewAfterRemoval.lists.first)
    #expect(defaultSummary.cueCount == 1)
    #expect(overviewAfterRemoval.uniqueCueCount == 1)
    #expect(try excerptDatabase.uniqueExcerptCueCount() == 1)

    try database.removeIndexedFolder(URL(fileURLWithPath: "/Media/Stays"))
    let overviewWhenAllUnavailable = try excerptDatabase.excerptListOverview()
    let zeroSummary = try #require(overviewWhenAllUnavailable.lists.first)
    #expect(zeroSummary.cueCount == 0)
    #expect(overviewWhenAllUnavailable.uniqueCueCount == 0)
    #expect(try excerptDatabase.uniqueExcerptCueCount() == 0)
}

@Test
func overviewSearchAndSortFilterByNameOnlyAndDeduplicateMatchedListCues() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let indexingDatabase = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)
    let excerptDatabase = try ExcerptDatabase(path: databaseURL)
    let subtitleFile = URL(fileURLWithPath: "/Media/Show/OverviewFilter.srt")
    try indexingDatabase.replaceEntries(
        subtitleFile: subtitleFile,
        videoFile: URL(fileURLWithPath: "/Media/Show/OverviewFilter.mkv"),
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:02,000",
                startMilliseconds: 1_000,
                endMilliseconds: 2_000,
                text: "Cue One"
            ),
            SubtitleEntry(
                sequenceNumber: 2,
                startTimecode: "00:00:03,000",
                endTimecode: "00:00:04,000",
                startMilliseconds: 3_000,
                endMilliseconds: 4_000,
                text: "Cue Two"
            ),
            SubtitleEntry(
                sequenceNumber: 3,
                startTimecode: "00:00:05,000",
                endTimecode: "00:00:06,000",
                startMilliseconds: 5_000,
                endMilliseconds: 6_000,
                text: "Cue Three"
            ),
        ]
    )

    let playbackDatabase = try PlaybackSubtitleDatabase(path: databaseURL)
    let cue1 = try #require(try playbackDatabase.cueTextSelection(
        forSubtitleFile: subtitleFile,
        atMilliseconds: 1_500
    ).flatMap(\.cueLineID))
    let cue2 = try #require(try playbackDatabase.cueTextSelection(
        forSubtitleFile: subtitleFile,
        atMilliseconds: 3_500
    ).flatMap(\.cueLineID))
    let cue3 = try #require(try playbackDatabase.cueTextSelection(
        forSubtitleFile: subtitleFile,
        atMilliseconds: 5_500
    ).flatMap(\.cueLineID))

    let listAlpha = try excerptDatabase.createExcerptList(
        name: "Anime Quotes",
        description: "HiddenKeywordInDescription",
        createdAt: Date(timeIntervalSince1970: 1_000)
    )
    let listBeta = try excerptDatabase.createExcerptList(
        name: "Anime Openings",
        description: "Another note",
        createdAt: Date(timeIntervalSince1970: 2_000)
    )
    let listGamma = try excerptDatabase.createExcerptList(
        name: "Drama Lines",
        description: "Anime in description only",
        createdAt: Date(timeIntervalSince1970: 3_000)
    )

    _ = try excerptDatabase.upsertExcerpt(cueID: cue1, listID: listAlpha.id)
    _ = try excerptDatabase.upsertExcerpt(cueID: cue2, listID: listAlpha.id)
    _ = try excerptDatabase.upsertExcerpt(cueID: cue2, listID: listBeta.id)
    _ = try excerptDatabase.upsertExcerpt(cueID: cue3, listID: listGamma.id)

    let overview = try excerptDatabase.excerptListOverview()
    #expect(overview.uniqueCueCount == 3)

    // Matching "anime" matches only list names ("Anime Quotes", "Anime Openings"), not descriptions ("Drama Lines"),
    // and deduplicates shared cue2 across the two matched lists (cue1 + cue2 = 2 unique cues).
    let animeOldest = overview.filteredAndSortedLists(
        matching: "  anime ",
        by: .oldestCreated
    )
    #expect(animeOldest.map(\.id) == [listAlpha.id, listBeta.id])
    #expect(overview.uniqueCueCount(for: animeOldest) == 2)

    let animeLatest = overview.filteredAndSortedLists(
        matching: "ANIME",
        by: .latestCreated
    )
    #expect(animeLatest.map(\.id) == [listBeta.id, listAlpha.id])
    #expect(overview.uniqueCueCount(for: animeLatest) == 2)

    // Description text must not match when searching list names.
    let descriptionMatch = overview.filteredAndSortedLists(
        matching: "HiddenKeywordInDescription",
        by: .oldestCreated
    )
    #expect(descriptionMatch.isEmpty)
    #expect(overview.uniqueCueCount(for: descriptionMatch) == 0)

    // Library folder summary filtering & sorting
    let folders = [
        CompleteLibraryFolderSummaryPresentation(
            folderPath: "/Media/B",
            folderTitle: "Steins;Gate Season 1",
            coverPath: nil,
            coverRevision: nil,
            episodeCount: 12,
            indexedAt: "2026-10-01T00:00:00Z"
        ),
        CompleteLibraryFolderSummaryPresentation(
            folderPath: "/Media/A",
            folderTitle: "Steins;Gate 0",
            coverPath: nil,
            coverRevision: nil,
            episodeCount: 23,
            indexedAt: "2026-10-02T00:00:00Z"
        ),
        CompleteLibraryFolderSummaryPresentation(
            folderPath: "/Media/C",
            folderTitle: "Frieren",
            coverPath: nil,
            coverRevision: nil,
            episodeCount: 28,
            indexedAt: "2026-10-03T00:00:00Z"
        ),
    ]
    #expect(
        folders.filteredAndSorted(matching: "steins", by: .default).map(\.folderPath)
            == ["/Media/A", "/Media/B"]
    )
    #expect(
        folders.filteredAndSorted(matching: "steins", by: .latestAdded).map(\.folderPath)
            == ["/Media/A", "/Media/B"]
    )
    #expect(
        folders.filteredAndSorted(matching: "steins", by: .oldestAdded).map(\.folderPath)
            == ["/Media/B", "/Media/A"]
    )
    #expect(folders.filteredAndSorted(matching: "nonexistent", by: .default).isEmpty)
}


@Test
func freshBootstrapCreatesZeroListsAndReopeningPreservesExistingLists() throws {
    let freshURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: freshURL)
    }

    try DatabaseBootstrap.prepare(at: freshURL)
    let freshDB = try ExcerptDatabase(path: freshURL)
    #expect(try freshDB.excerptLists().isEmpty)
    #expect(try freshDB.excerptListOverview().lists.isEmpty)
    #expect(try freshDB.recentExcerptListSummaries().isEmpty)

    let existingURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: existingURL)
    }
    try DatabaseBootstrap.prepare(at: existingURL)
    try executeDatabaseTestSQLite(
        at: existingURL,
        """
        INSERT INTO excerpt_lists(id, name, normalized_name, description, cover_path, created_at)
        VALUES
            (1, 'Default', 'default', '', NULL, '2026-07-20T00:00:00Z'),
            (2, 'User List', 'user list', 'Kept across reopen', NULL, '2026-07-21T00:00:00Z');
        """
    )

    try DatabaseBootstrap.prepare(at: existingURL)
    let reopenedDB = try ExcerptDatabase(path: existingURL)
    #expect(try reopenedDB.excerptLists().map(\.name) == ["Default", "User List"])
}

@Test
func deletingLastExcerptListCascadesRelationsAndCleansUnreferencedTombstones() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let indexingDatabase = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)
    let excerptDatabase = try ExcerptDatabase(path: databaseURL)

    let folder = URL(fileURLWithPath: "/Media/LastListShow")
    let subtitleFile = folder.appendingPathComponent("Episode 1.srt")
    let videoFile = folder.appendingPathComponent("Episode 1.mkv")
    try indexingDatabase.replaceEntries(
        subtitleFile: subtitleFile,
        videoFile: videoFile,
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:03,000",
                startMilliseconds: 1_000,
                endMilliseconds: 3_000,
                text: "Only excerpt in only list."
            )
        ]
    )
    let selection = try #require(try PlaybackSubtitleDatabase(path: databaseURL).cueTextSelection(
        forSubtitleFile: subtitleFile,
        atMilliseconds: 1_500
    ))
    let onlyList = try excerptDatabase.createExcerptList(name: "Only List")
    _ = try excerptDatabase.upsertExcerpt(selection: selection, listID: onlyList.id)

    try indexingDatabase.removeIndexedFolder(folder)
    #expect(try excerptDatabase.excerpts().count == 1)

    let deleted = try excerptDatabase.deleteExcerptList(id: onlyList.id)
    #expect(deleted.id == onlyList.id)
    #expect(try excerptDatabase.excerptLists().isEmpty)
    #expect(try excerptDatabase.excerptRelations().isEmpty)
    #expect(try excerptDatabase.excerptListOverview().lists.isEmpty)
    #expect(try excerptDatabase.recentExcerptListSummaries().isEmpty)
}

@Test
func playedExcerptListKeepsRecentPlayedTimestampAndDoesNotAutoRestoreCueAnchorOnFolderReAdd() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let indexingDatabase = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)
    let excerptDatabase = try ExcerptDatabase(path: databaseURL)

    let folder = URL(fileURLWithPath: "/Media/TemporaryOffline")
    let subtitleFile = folder.appendingPathComponent("Episode 1.srt")
    let videoFile = folder.appendingPathComponent("Episode 1.mkv")
    let entry = SubtitleEntry(
        sequenceNumber: 1,
        startTimecode: "00:00:01,000",
        endTimecode: "00:00:03,000",
        startMilliseconds: 1_000,
        endMilliseconds: 3_000,
        text: "Played cue before folder removal."
    )
    try indexingDatabase.replaceEntries(
        subtitleFile: subtitleFile,
        videoFile: videoFile,
        entries: [entry]
    )
    let selection = try #require(try PlaybackSubtitleDatabase(path: databaseURL).cueTextSelection(
        forSubtitleFile: subtitleFile,
        atMilliseconds: 1_500
    ))

    let unplayedList = try excerptDatabase.createExcerptList(
        name: "Unplayed Empty",
        createdAt: Date(timeIntervalSince1970: 100)
    )
    let playedList = try excerptDatabase.createExcerptList(
        name: "Played Then Invalid",
        createdAt: Date(timeIntervalSince1970: 200)
    )
    _ = try excerptDatabase.upsertExcerpt(selection: selection, listID: playedList.id)
    let playedAt = Date(timeIntervalSince1970: 1_700_000_500)
    try excerptDatabase.recordRecentExcerptPlayback(
        listID: playedList.id,
        cueID: try #require(selection.cueLineID),
        playedAt: playedAt
    )
    let expectedPlayedAtString = ISO8601DateFormatter().string(from: playedAt)

    try indexingDatabase.removeIndexedFolder(folder)

    let summariesWhileInvalid = try excerptDatabase.recentExcerptListSummaries()
    #expect(summariesWhileInvalid.map(\.id) == [playedList.id, unplayedList.id])
    #expect(summariesWhileInvalid[0].cueCount == 0)
    #expect(summariesWhileInvalid[0].resumeExcerpt == nil)
    #expect(summariesWhileInvalid[0].resumePosition == nil)
    #expect(summariesWhileInvalid[0].list.recentCueID == nil)
    #expect(summariesWhileInvalid[0].list.recentPlayedAt == expectedPlayedAtString)
    #expect(summariesWhileInvalid[1].cueCount == 0)
    #expect(summariesWhileInvalid[1].list.recentPlayedAt == nil)

    try indexingDatabase.replaceEntries(
        subtitleFile: subtitleFile,
        videoFile: videoFile,
        entries: [entry]
    )
    let summariesAfterRestore = try excerptDatabase.recentExcerptListSummaries()
    #expect(summariesAfterRestore.map(\.id) == [playedList.id, unplayedList.id])
    #expect(summariesAfterRestore[0].cueCount == 1)
    #expect(summariesAfterRestore[0].resumeExcerpt == nil)
    #expect(summariesAfterRestore[0].resumePosition == nil)
    #expect(summariesAfterRestore[0].list.recentCueID == nil)
    #expect(summariesAfterRestore[0].list.recentPlayedAt == expectedPlayedAtString)
}

@Test
func overviewAndExcerptMatchersFollowUnifiedNormalizationAndLiteralSubstringRules() {
    // Overview title matcher (shared by Library & Excerpt list overviews, #67)
    #expect(OverviewNameSearchMatcher.matches("1〜2週間", query: "～"))
    #expect(OverviewNameSearchMatcher.matches("本当に…", query: "..."))
    #expect(OverviewNameSearchMatcher.matches("居中⋯", query: "..."))
    #expect(OverviewNameSearchMatcher.matches("ｓｕｍｉｍｉ　初華", query: "sumimi 初華"))
    #expect(OverviewNameSearchMatcher.matches("①番目", query: "1"))
    #expect(!OverviewNameSearchMatcher.matches("ありがとう", query: "ありかとう"))
    #expect(!OverviewNameSearchMatcher.matches("Ma Mère l'Oye", query: "Mere"))
    #expect(!OverviewNameSearchMatcher.matches("alpha middle beta", query: "alpha beta"))
    #expect(OverviewNameSearchMatcher.matches("Anything", query: "  \u{3000} "))

    // Excerpt table matcher (#66)
    #expect(SubtitleSearchQueryMatcher.matches("睦は　Ｐａｓｔｅｌ＊Ｐａｌｅｔｔｅｓでしたっけ", query: "Pastel*Palettes"))
    #expect(SubtitleSearchQueryMatcher.matches("他说“二楼的楼震太剧烈了”", query: "\"二楼"))
    #expect(!SubtitleSearchQueryMatcher.matches("「家賃一万円アップするぞ」", query: "\"家賃"))
    #expect(!SubtitleSearchQueryMatcher.matches("ありがとう", query: "ありかとう"))
    #expect(!SubtitleSearchQueryMatcher.matches("lässt", query: "lasst"))
}

@Test
func excerptResidentSnapshotHandlesEmptyMultiLineGroupsChangeNoticesLanguageMaskFallbackAndFacets() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    let indexing = try IndexingDatabase(path: databaseURL)
    let excerptDB = try ExcerptDatabase(path: databaseURL)

    // Empty database & missing list ID.
    let noListSnapshot = try excerptDB.excerptResidentSnapshot()
    #expect(noListSnapshot.relations.isEmpty)
    #expect(noListSnapshot.resolvedExcerpts.isEmpty)
    #expect(noListSnapshot.cueContents.isEmpty)
    #expect(noListSnapshot.facetSnapshot == .empty)

    let missingListSnapshot = try excerptDB.excerptResidentSnapshot(listID: 999_999)
    #expect(missingListSnapshot.relations.isEmpty)
    #expect(missingListSnapshot.resolvedExcerpts.isEmpty)
    #expect(missingListSnapshot.cueContents.isEmpty)
    #expect(missingListSnapshot.facetSnapshot == .empty)

    let list = try excerptDB.createExcerptList(name: "Resident List")
    let emptyListSnapshot = try excerptDB.excerptResidentSnapshot(listID: list.id)
    #expect(emptyListSnapshot.relations.isEmpty)
    #expect(emptyListSnapshot.facetSnapshot == .empty)

    // 1) Multi-line ASS CueGroup (3 lines) with style languages encoded in language_mask.
    let assSubtitle = URL(fileURLWithPath: "/Media/Anime/MultiLine.ass")
    let assVideo = URL(fileURLWithPath: "/Media/Anime/MultiLine.mkv")
    let assGroup = SubtitleCueGroup(
        sequenceNumber: nil,
        startTimecode: "0:00:01.00",
        endTimecode: "0:00:03.50",
        startMilliseconds: 1_000,
        endMilliseconds: 3_500,
        searchContent: "Top line\nMiddle line\nBottom line",
        cueLines: [
            testCueLine(
                eventIndex: 20,
                startMilliseconds: 1_000,
                endMilliseconds: 3_500,
                content: "Top line",
                displayOrder: 0,
                sourceStyle: "ZH"
            ),
            testCueLine(
                eventIndex: 10,
                startMilliseconds: 1_000,
                endMilliseconds: 3_500,
                content: "Middle line",
                displayOrder: 1,
                sourceStyle: "JP"
            ),
            testCueLine(
                eventIndex: 11,
                startMilliseconds: 1_000,
                endMilliseconds: 3_500,
                content: "Bottom line",
                displayOrder: 1,
                sourceStyle: "JP"
            ),
        ]
    )
    let assAnalysis = SubtitleLanguageAnalysis(
        format: .ass,
        fileDetection: nil,
        styleDetections: [
            "ZH": SubtitleLanguageDetectionResult(
                languages: [.simplifiedChinese],
                confidence: 1,
                segmentCount: 1,
                effectiveCharacterCount: 8,
                distribution: []
            ),
            "JP": SubtitleLanguageDetectionResult(
                languages: [.japanese],
                confidence: 1,
                segmentCount: 2,
                effectiveCharacterCount: 22,
                distribution: []
            ),
        ],
        cueGroupLanguages: [[.japanese, .simplifiedChinese]]
    )
    try indexing.replaceCueGroups(
        subtitleFile: assSubtitle,
        videoFile: assVideo,
        format: .ass,
        cueGroups: [assGroup],
        languageAnalysis: assAnalysis
    )

    // 2) Single-line SRT cues for contentChange + language_mask=0 fallback tests.
    let srtSubtitle = URL(fileURLWithPath: "/Media/Drama/SingleLine.srt")
    let srtVideo = URL(fileURLWithPath: "/Media/Drama/SingleLine.mkv")
    try indexing.replaceEntries(
        subtitleFile: srtSubtitle,
        videoFile: srtVideo,
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:02,000",
                startMilliseconds: 1_000,
                endMilliseconds: 2_000,
                text: "Before edit"
            ),
            SubtitleEntry(
                sequenceNumber: 2,
                startTimecode: "00:00:05,000",
                endTimecode: "00:00:06,500",
                startMilliseconds: 5_000,
                endMilliseconds: 6_500,
                text: "Mask fallback cue"
            ),
            SubtitleEntry(
                sequenceNumber: 3,
                startTimecode: "00:00:08,000",
                endTimecode: "00:00:09,000",
                startMilliseconds: 8_000,
                endMilliseconds: 9_000,
                text: "Unknown language cue"
            ),
        ]
    )

    let playbackDB = try PlaybackSubtitleDatabase(path: databaseURL)
    let assLines = try playbackDB.cueLineRecords(forSubtitleFile: assSubtitle)
    let middleLine = try #require(assLines.first { $0.line.content == "Middle line" })
    let bottomLine = try #require(assLines.first { $0.line.content == "Bottom line" })

    let srtLines = try playbackDB.cueLineRecords(forSubtitleFile: srtSubtitle)
    let editedCue = try #require(srtLines.first { $0.line.content == "Before edit" })
    let maskFallbackCue = try #require(srtLines.first { $0.line.content == "Mask fallback cue" })
    let unknownLangCue = try #require(srtLines.first { $0.line.content == "Unknown language cue" })

    _ = try excerptDB.upsertExcerpt(
        selection: excerptSelection(middleLine),
        listID: list.id,
        createdAt: Date(timeIntervalSince1970: 100)
    )
    _ = try excerptDB.upsertExcerpt(
        selection: excerptSelection(bottomLine),
        listID: list.id,
        createdAt: Date(timeIntervalSince1970: 200)
    )
    _ = try excerptDB.upsertExcerpt(
        selection: excerptSelection(editedCue),
        listID: list.id,
        createdAt: Date(timeIntervalSince1970: 300)
    )
    _ = try excerptDB.upsertExcerpt(
        selection: excerptSelection(maskFallbackCue),
        listID: list.id,
        createdAt: Date(timeIntervalSince1970: 400)
    )
    _ = try excerptDB.upsertExcerpt(
        selection: excerptSelection(unknownLangCue),
        listID: list.id,
        createdAt: Date(timeIntervalSince1970: 500)
    )

    // Trigger cue_change_notices for the first SRT cue while keeping cues 2 & 3 intact.
    try indexing.replaceEntries(
        subtitleFile: srtSubtitle,
        videoFile: srtVideo,
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:02,000",
                startMilliseconds: 1_000,
                endMilliseconds: 2_000,
                text: "After edit"
            ),
            SubtitleEntry(
                sequenceNumber: 2,
                startTimecode: "00:00:05,000",
                endTimecode: "00:00:06,500",
                startMilliseconds: 5_000,
                endMilliseconds: 6_500,
                text: "Mask fallback cue"
            ),
            SubtitleEntry(
                sequenceNumber: 3,
                startTimecode: "00:00:08,000",
                endTimecode: "00:00:09,000",
                startMilliseconds: 8_000,
                endMilliseconds: 9_000,
                text: "Unknown language cue"
            ),
        ],
        languageAnalysis: SubtitleLanguageAnalysis(
            format: .srt,
            fileDetection: SubtitleLanguageDetectionResult(
                languages: [.english],
                confidence: 1,
                segmentCount: 3,
                effectiveCharacterCount: 40,
                distribution: []
            ),
            styleDetections: [:],
            cueGroupLanguages: [[.english], [.english], [.english]]
        )
    )

    // Clear language_mask on cues 2 and 3; give cue 2 explicit rows in subtitle_cue_line_languages
    // and remove all rows for cue 3 to verify fallback to [.unknown].
    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        UPDATE subtitle_cue_lines
        SET language_mask = 0
        WHERE id IN (\(maskFallbackCue.id), \(unknownLangCue.id));
        DELETE FROM subtitle_cue_line_languages
        WHERE cue_id IN (\(maskFallbackCue.id), \(unknownLangCue.id));
        INSERT INTO subtitle_cue_line_languages(cue_id, language_code)
        VALUES (\(maskFallbackCue.id), 'en'), (\(maskFallbackCue.id), 'ja');
        """
    )

    let libraryDB = try LibraryDatabase(path: databaseURL)
    try libraryDB.setLibraryWatchState(videoFile: assVideo, duration: nil, state: .finished)
    try libraryDB.setLibraryWatchState(videoFile: srtVideo, duration: nil, state: .watching)

    let snapshot = try ExcerptDatabase(path: databaseURL, access: .readOnly)
        .excerptResidentSnapshot(listID: list.id)

    #expect(snapshot.relations.map(\.cueID) == [
        middleLine.id,
        bottomLine.id,
        editedCue.id,
        maskFallbackCue.id,
        unknownLangCue.id,
    ])
    #expect(snapshot.resolvedExcerpts.count == 5)
    #expect(snapshot.cueContents.count == 5)

    let excerptByCueID = Dictionary(
        uniqueKeysWithValues: zip(snapshot.relations.map(\.cueID), snapshot.resolvedExcerpts)
    )
    let contentByCueID = Dictionary(
        uniqueKeysWithValues: snapshot.cueContents.map { ($0.cueID, $0) }
    )

    // Multi-line CueGroup checks
    let expectedGroupLines = ["Top line", "Middle line", "Bottom line"]
    let expectedJoinedGroup = expectedGroupLines.joined(separator: Excerpt.cueGroupContentSeparator)
    #expect(excerptByCueID[middleLine.id]?.cueGroupContent == expectedJoinedGroup)
    #expect(excerptByCueID[bottomLine.id]?.cueGroupContent == expectedJoinedGroup)
    #expect(contentByCueID[middleLine.id]?.cueGroupLines == expectedGroupLines)
    #expect(contentByCueID[middleLine.id]?.primaryGroupIndex == 1)
    #expect(contentByCueID[bottomLine.id]?.cueGroupLines == expectedGroupLines)
    #expect(contentByCueID[bottomLine.id]?.primaryGroupIndex == 2)
    #expect(contentByCueID[middleLine.id]?.timeRange == "00:01.000 - 00:03.500")
    #expect(excerptByCueID[middleLine.id]?.timeRange == "00:01.000 - 00:03.500")
    #expect(contentByCueID[middleLine.id]?.durationMilliseconds == 2_500)
    #expect(contentByCueID[middleLine.id]?.languages == [.japanese])

    // Single-line group + contentChange checks
    let resolvedEdited = try #require(excerptByCueID[editedCue.id])
    let contentEdited = try #require(contentByCueID[editedCue.id])
    #expect(resolvedEdited.content == "After edit")
    #expect(resolvedEdited.cueGroupContent == "After edit")
    #expect(resolvedEdited.contentChange == ExcerptCueContentChange(
        previousContent: "Before edit",
        currentContent: "After edit"
    ))
    #expect(contentEdited.cueGroupLines == ["After edit"])
    #expect(contentEdited.primaryGroupIndex == 0)
    #expect(contentEdited.languages == [.english])
    #expect(contentEdited.characterWidth == CueCharacterFacet.characterWidth(of: "After edit"))

    // Language mask fallback checks
    #expect(contentByCueID[maskFallbackCue.id]?.languages == [.english, .japanese])
    #expect(contentByCueID[unknownLangCue.id]?.languages == [.unknown])

    // FacetSnapshot accuracy checks
    #expect(snapshot.facetSnapshot.cueIDs == [
        middleLine.id,
        bottomLine.id,
        editedCue.id,
        maskFallbackCue.id,
        unknownLangCue.id,
    ])
    #expect(snapshot.facetSnapshot.watchStateFacets == [
        .finished,
        .finished,
        .watching,
        .watching,
        .watching,
    ])
    #expect(snapshot.facetSnapshot.languageFacets == [
        [.japanese],
        [.japanese],
        [.english],
        [.english, .japanese],
        [.unknown],
    ])
    #expect(snapshot.facetSnapshot.distribution.totalCount == 5)
    #expect(snapshot.facetSnapshot.distribution.watchStateCounts == [
        .finished: 2,
        .watching: 3,
    ])
    #expect(snapshot.facetSnapshot.distribution.languageCounts == [
        .japanese: 3,
        .english: 2,
        .unknown: 1,
    ])
    #expect(snapshot.facetSnapshot.distribution.folderCounts == [
        "/Media/Anime": 2,
        "/Media/Drama": 3,
    ])
}

@Test
func excerptResidentSnapshotPreservesTombstoneReasonsAndDisplayTitleFallbacks() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    let indexing = try IndexingDatabase(path: databaseURL)
    let excerptDB = try ExcerptDatabase(path: databaseURL)
    let list = try excerptDB.createExcerptList(name: "Tombstone & Title")

    // File A: cue_missing (cue removed on reindex while subtitle + finished video stay).
    let fileASubtitle = URL(fileURLWithPath: "/Media/ShowA/Ep1.srt")
    let fileAVideo = URL(fileURLWithPath: "/Media/ShowA/Ep1.mkv")
    try indexing.replaceEntries(
        subtitleFile: fileASubtitle,
        videoFile: fileAVideo,
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:02,000",
                startMilliseconds: 1_000,
                endMilliseconds: 2_000,
                text: "Staying A"
            ),
            SubtitleEntry(
                sequenceNumber: 2,
                startTimecode: "00:00:04,000",
                endTimecode: "00:00:05,500",
                startMilliseconds: 4_000,
                endMilliseconds: 5_500,
                text: "Removed A"
            ),
        ]
    )

    // File B: will have multiple subtitle_search_order_rows entries to verify tie-breaker.
    let fileBSubtitle = URL(fileURLWithPath: "/Media/ShowB/Ep1.srt")
    let fileBVideo = URL(fileURLWithPath: "/Media/ShowB/Ep1.mkv")
    try indexing.replaceEntries(
        subtitleFile: fileBSubtitle,
        videoFile: fileBVideo,
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:02,000",
                endTimecode: "00:00:03,000",
                startMilliseconds: 2_000,
                endMilliseconds: 3_000,
                text: "Valid B"
            )
        ]
    )

    // File C: will lose subtitle_search_order_rows + active video match -> video_missing fallback to video_name.
    let fileCSubtitle = URL(fileURLWithPath: "/Media/ShowC/Ep1.srt")
    let fileCVideo = URL(fileURLWithPath: "/Media/ShowC/VideoFallback.mkv")
    try indexing.replaceEntries(
        subtitleFile: fileCSubtitle,
        videoFile: fileCVideo,
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:03,000",
                endTimecode: "00:00:04,000",
                startMilliseconds: 3_000,
                endMilliseconds: 4_000,
                text: "Valid no sor"
            ),
            SubtitleEntry(
                sequenceNumber: 2,
                startTimecode: "00:00:05,000",
                endTimecode: "00:00:06,000",
                startMilliseconds: 5_000,
                endMilliseconds: 6_000,
                text: "Missing video live"
            ),
        ]
    )

    // File D: multi-line ASS removed with folder -> library_unavailable tombstone.
    let fileDFolder = URL(fileURLWithPath: "/Media/ShowD")
    let fileDSubtitle = fileDFolder.appendingPathComponent("Ep1.ass")
    let fileDVideo = fileDFolder.appendingPathComponent("Ep1.mkv")
    try indexing.replaceCueGroups(
        subtitleFile: fileDSubtitle,
        videoFile: fileDVideo,
        format: .ass,
        cueGroups: [
            SubtitleCueGroup(
                sequenceNumber: nil,
                startTimecode: "0:00:01.00",
                endTimecode: "0:00:03.00",
                startMilliseconds: 1_000,
                endMilliseconds: 3_000,
                searchContent: "D Line 1\nD Line 2",
                cueLines: [
                    testCueLine(eventIndex: 1, startMilliseconds: 1_000, endMilliseconds: 3_000, content: "D Line 1", displayOrder: 0),
                    testCueLine(eventIndex: 2, startMilliseconds: 1_000, endMilliseconds: 3_000, content: "D Line 2", displayOrder: 1),
                ]
            )
        ]
    )

    let playbackDB = try PlaybackSubtitleDatabase(path: databaseURL)
    let removedACue = try #require(
        try playbackDB.cueLineRecords(forSubtitleFile: fileASubtitle).first { $0.line.content == "Removed A" }
    )
    let validBCue = try #require(
        try playbackDB.cueLineRecords(forSubtitleFile: fileBSubtitle).first
    )
    let validNoSorCue = try #require(
        try playbackDB.cueLineRecords(forSubtitleFile: fileCSubtitle).first { $0.line.content == "Valid no sor" }
    )
    let videoMissingLiveCue = try #require(
        try playbackDB.cueLineRecords(forSubtitleFile: fileCSubtitle).first { $0.line.content == "Missing video live" }
    )
    let libraryUnavailableCue = try #require(
        try playbackDB.cueLineRecords(forSubtitleFile: fileDSubtitle).first
    )

    let eCueMissing = try excerptDB.upsertExcerpt(
        selection: excerptSelection(removedACue),
        listID: list.id,
        createdAt: Date(timeIntervalSince1970: 100)
    )
    let eValidB = try excerptDB.upsertExcerpt(
        selection: excerptSelection(validBCue),
        listID: list.id,
        createdAt: Date(timeIntervalSince1970: 200)
    )
    let eValidNoSor = try excerptDB.upsertExcerpt(
        selection: excerptSelection(validNoSorCue),
        listID: list.id,
        createdAt: Date(timeIntervalSince1970: 300)
    )
    let eLibraryUnavailable = try excerptDB.upsertExcerpt(
        selection: excerptSelection(libraryUnavailableCue),
        listID: list.id,
        createdAt: Date(timeIntervalSince1970: 400)
    )
    let eSubtitleMissing = try excerptDB.upsertExcerpt(
        selection: excerptSelection(videoMissingLiveCue),
        listID: list.id,
        createdAt: Date(timeIntervalSince1970: 500)
    )

    // Set fileA finished and remove cue 2 -> cue_missing tombstone with finished video still attached.
    try LibraryDatabase(path: databaseURL).setLibraryWatchState(videoFile: fileAVideo, duration: nil, state: .finished)
    try indexing.replaceEntries(
        subtitleFile: fileASubtitle,
        videoFile: fileAVideo,
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:02,000",
                startMilliseconds: 1_000,
                endMilliseconds: 2_000,
                text: "Staying A"
            )
        ]
    )

    // Remove folder D -> library_unavailable tombstone with multi-line cue_group_content.
    try indexing.removeIndexedFolder(fileDFolder)

    // Add multiple subtitle_search_order_rows for fileB to verify updated_at DESC, subtitle_path ASC tie-breaker;
    // drop sor row for fileC so validNoSor falls back to video_name;
    // turn eSubtitleMissing into a subtitle_missing tombstone and add a video_missing tombstone row.
    let detachedVideoMissingCueID: Int64 = 888_001
    let fileBSubID = try #require(
        try ExcerptDatabase(path: databaseURL).excerpt(id: eValidB.id)?.subtitleFileID
    )
    let fileCSubID = try #require(
        try ExcerptDatabase(path: databaseURL).excerpt(id: eValidNoSor.id)?.subtitleFileID
    )
    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        DELETE FROM subtitle_search_order_rows WHERE subtitle_file_id = \(fileBSubID);
        INSERT INTO subtitle_search_order_rows(
            subtitle_path, subtitle_file_id, folder_path, folder_title,
            subtitle_file_name, display_title, folder_order, file_order, updated_at
        ) VALUES
            ('/Media/ShowB/Older.srt', \(fileBSubID), '/Media/ShowB', 'ShowB', 'Older.srt', 'Older Title', 0, 0, '2026-01-01T00:00:00Z'),
            ('/Media/ShowB/Zebra.srt', \(fileBSubID), '/Media/ShowB', 'ShowB', 'Zebra.srt', 'Tie Path Z', 0, 1, '2026-02-01T00:00:00Z'),
            ('/Media/ShowB/Alpha.srt', \(fileBSubID), '/Media/ShowB', 'ShowB', 'Alpha.srt', 'Tie Path A Winner', 0, 2, '2026-02-01T00:00:00Z');
        DELETE FROM subtitle_search_order_rows WHERE subtitle_file_id = \(fileCSubID);
        INSERT INTO cue_tombstones(
            cue_id, subtitle_file_id, source_format, source_style, source_identity_remainder,
            start_time, end_time, start_ms, end_ms, duration_ms, character_width,
            content, cue_group_content, display_title, subtitle_path, video_path,
            unavailable_reason, tombstoned_at, updated_at
        ) VALUES (
            \(videoMissingLiveCue.id), 999991, 'srt', NULL, '',
            '00:00:05,000', '00:00:06,000', 5000, 6000, 1000, 18,
            'Missing subtitle tomb', 'Missing subtitle tomb', 'Tombstone Title C',
            '/Media/ShowC/Removed.srt', '/Media/ShowC/Removed.mkv',
            'subtitle_missing', '2026-02-01T00:00:00Z', '2026-02-01T00:00:00Z'
        ), (
            \(detachedVideoMissingCueID), 999992, 'srt', NULL, '',
            '00:00:07,000', '00:00:08,500', 7000, 8500, 1500, 12,
            'Missing video tomb', 'Missing video tomb', 'Tombstone Video D',
            '/Media/ShowE/Ep1.srt', '/Media/ShowE/Ep1.mkv',
            'video_missing', '2026-02-01T00:00:00Z', '2026-02-01T00:00:00Z'
        );
        DELETE FROM subtitle_cue_lines WHERE id = \(videoMissingLiveCue.id);
        INSERT INTO excerpts(list_id, cue_id, created_at)
        VALUES (\(list.id), \(detachedVideoMissingCueID), '2026-02-01T00:00:00Z');
        """
    )

    let snapshot = try ExcerptDatabase(path: databaseURL).excerptResidentSnapshot(listID: list.id)
    let resolvedByID = Dictionary(
        uniqueKeysWithValues: snapshot.resolvedExcerpts.map { ($0.id, $0) }
    )
    let contentByCueID = Dictionary(
        uniqueKeysWithValues: snapshot.cueContents.map { ($0.cueID, $0) }
    )

    #expect(snapshot.relations.count == 6)
    #expect(Set(snapshot.cueContents.map(\.cueID)) == [validBCue.id, validNoSorCue.id])

    // cue_missing keeps tombstone content, unavailableReason, and unwatched facet state.
    let cueMissing = try #require(resolvedByID[eCueMissing.id])
    #expect(!cueMissing.isValid)
    #expect(cueMissing.unavailableReason == .cueMissing)
    #expect(cueMissing.content == "Removed A")
    #expect(cueMissing.cueGroupContent == "Removed A")

    // Tie-broken sor.display_title winner.
    let validB = try #require(resolvedByID[eValidB.id])
    #expect(validB.displayTitle == "Tie Path A Winner")
    #expect(contentByCueID[validBCue.id]?.displayTitle == "Tie Path A Winner")

    // Missing sor falls back to video_files.video_name.
    let validNoSor = try #require(resolvedByID[eValidNoSor.id])
    #expect(validNoSor.displayTitle == "VideoFallback.mkv")
    #expect(contentByCueID[validNoSorCue.id]?.displayTitle == "VideoFallback.mkv")

    // library_unavailable preserves multi-line tombstone cue_group_content.
    let libraryUnavailable = try #require(resolvedByID[eLibraryUnavailable.id])
    #expect(libraryUnavailable.unavailableReason == .libraryUnavailable)
    #expect(libraryUnavailable.cueGroupContent == "D Line 1\u{001F}D Line 2")

    // subtitle_missing & video_missing tombstones preserve display_title & reason.
    let subtitleMissing = try #require(resolvedByID[eSubtitleMissing.id])
    #expect(subtitleMissing.unavailableReason == .subtitleMissing)
    #expect(subtitleMissing.displayTitle == "Tombstone Title C")
    #expect(subtitleMissing.content == "Missing subtitle tomb")

    let videoMissingRelation = try #require(snapshot.relations.first { $0.cueID == detachedVideoMissingCueID })
    let videoMissing = try #require(resolvedByID[videoMissingRelation.id])
    #expect(videoMissing.unavailableReason == .videoMissing)
    #expect(videoMissing.displayTitle == "Tombstone Video D")
    #expect(videoMissing.durationMilliseconds == 1_500)

    // Watch states: cue_missing keeps .unwatched just like baseline.
    let cueMissingIndex = try #require(snapshot.facetSnapshot.cueIDs.firstIndex(of: removedACue.id))
    #expect(snapshot.facetSnapshot.watchStateFacets[cueMissingIndex] == .unwatched)
    #expect(snapshot.facetSnapshot.languageFacets[cueMissingIndex] == [.unknown])
    #expect(snapshot.facetSnapshot.distribution.totalCount == 6)
}

@Test
func excerptDatabaseFormatsMillisecondTimeRangesByVideoDurationAndFallbackForUnavailableRows() throws {
    let databaseURL = temporaryDatabaseURL()
    defer { removeTemporaryDatabase(at: databaseURL) }

    try DatabaseBootstrap.prepare(at: databaseURL)
    let indexing = try IndexingDatabase(path: databaseURL)
    let excerptDB = try ExcerptDatabase(path: databaseURL)
    let list = try excerptDB.createExcerptList(name: "Time Ranges")

    let longVideo = URL(fileURLWithPath: "/Media/Movie.mkv")
    let longSubtitle = URL(fileURLWithPath: "/Media/Movie.srt")
    try indexing.replaceEntries(
        subtitleFile: longSubtitle,
        videoFile: longVideo,
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:15:18,120",
                endTimecode: "00:15:21,450",
                startMilliseconds: 918_120,
                endMilliseconds: 921_450,
                text: "Early movie cue"
            ),
        ]
    )

    let playbackDB = try PlaybackSubtitleDatabase(path: databaseURL)
    let longCue = try #require(try playbackDB.cueLineRecords(forSubtitleFile: longSubtitle).first)
    let validExcerpt = try excerptDB.upsertExcerpt(
        selection: excerptSelection(longCue),
        listID: list.id,
        createdAt: Date(timeIntervalSince1970: 100)
    )

    let missingHourCueID: Int64 = 990_001
    let missingShortCueID: Int64 = 990_002
    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        UPDATE video_files SET duration = 5400.0 WHERE path = '\(longVideo.path)';
        UPDATE subtitle_cue_groups SET time_range = '15:18 - 15:21';
        INSERT INTO cue_tombstones(
            cue_id, subtitle_file_id, source_format, source_style, source_identity_remainder,
            start_time, end_time, start_ms, end_ms, duration_ms, character_width,
            content, cue_group_content, display_title, subtitle_path, video_path,
            unavailable_reason, tombstoned_at, updated_at
        ) VALUES
        (
            \(missingHourCueID), 999991, 'srt', NULL, '',
            '00:59:58,050', '01:00:02,400', 3598050, 3602400, 4350, 10,
            'Hour missing', 'Hour missing',
            'Removed Movie', '/Media/Removed.srt', '/Media/Removed.mkv',
            'video_missing', '2026-12-10T00:00:00Z', '2026-12-10T00:00:00Z'
        ),
        (
            \(missingShortCueID), 999992, 'srt', NULL, '',
            '00:15:18,120', '00:15:21,450', 918120, 921450, 3330, 10,
            'Short missing', 'Short missing',
            'Removed Short', '/Media/RemovedShort.srt', '/Media/RemovedShort.mkv',
            'video_missing', '2026-12-10T00:00:00Z', '2026-12-10T00:00:00Z'
        );
        INSERT INTO excerpts(list_id, cue_id, created_at) VALUES
            (\(list.id), \(missingHourCueID), '2026-12-10T00:00:01Z'),
            (\(list.id), \(missingShortCueID), '2026-12-10T00:00:02Z');
        """
    )

    let directExcerpt = try #require(try excerptDB.excerpt(id: validExcerpt.id))
    #expect(directExcerpt.timeRange == "00:15:18.120 - 00:15:21.450")

    let allExcerpts = try excerptDB.excerpts(listID: list.id)
    let directByContent = Dictionary(uniqueKeysWithValues: allExcerpts.map { ($0.content, $0.timeRange) })
    #expect(directByContent["Early movie cue"] == "00:15:18.120 - 00:15:21.450")
    #expect(directByContent["Hour missing"] == "00:59:58.050 - 01:00:02.400")
    #expect(directByContent["Short missing"] == "15:18.120 - 15:21.450")

    let snapshot = try excerptDB.excerptResidentSnapshot(listID: list.id)
    let snapByContent = Dictionary(
        uniqueKeysWithValues: snapshot.resolvedExcerpts.map { ($0.content, $0.timeRange) }
    )
    #expect(snapByContent["Early movie cue"] == "00:15:18.120 - 00:15:21.450")
    #expect(snapByContent["Hour missing"] == "00:59:58.050 - 01:00:02.400")
    #expect(snapByContent["Short missing"] == "15:18.120 - 15:21.450")
    #expect(snapshot.cueContents.first?.timeRange == "00:15:18.120 - 00:15:21.450")
}

@Test
func excerptListEditedAtUpdateRulesMoveOrderingAndOverviewSorting() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    let indexingDB = try IndexingDatabase(path: databaseURL)
    try DatabaseBootstrap.prepare(at: databaseURL)
    let excerptDB = try ExcerptDatabase(path: databaseURL)

    let subtitleFile = URL(fileURLWithPath: "/Media/EditedAt/Ep1.srt")
    let videoFile = URL(fileURLWithPath: "/Media/EditedAt/Ep1.mkv")
    try indexingDB.replaceEntries(
        subtitleFile: subtitleFile,
        videoFile: videoFile,
        entries: [
            SubtitleEntry(sequenceNumber: 1, startTimecode: "00:00:01,000", endTimecode: "00:00:02,000", startMilliseconds: 1_000, endMilliseconds: 2_000, text: "Cue One"),
            SubtitleEntry(sequenceNumber: 2, startTimecode: "00:00:03,000", endTimecode: "00:00:04,000", startMilliseconds: 3_000, endMilliseconds: 4_000, text: "Cue Two"),
            SubtitleEntry(sequenceNumber: 3, startTimecode: "00:00:05,000", endTimecode: "00:00:06,000", startMilliseconds: 5_000, endMilliseconds: 6_000, text: "Cue Three"),
        ]
    )
    let playbackDB = try PlaybackSubtitleDatabase(path: databaseURL)
    let cueIDs = try playbackDB.cueLineRecords(forSubtitleFile: subtitleFile).map(\.id)
    #expect(cueIDs.count == 3)

    // 1. Creation sets editedAt == createdAt and is strictly monotonic across rapid calls.
    let listA = try excerptDB.createExcerptList(name: "Alpha")
    let listB = try excerptDB.createExcerptList(name: "Bravo")
    let listC = try excerptDB.createExcerptList(name: "Charlie")
    #expect(listA.editedAt == listA.createdAt)
    #expect(listB.editedAt == listB.createdAt)
    #expect(listC.editedAt == listC.createdAt)
    #expect(listA.editedAt < listB.editedAt)
    #expect(listB.editedAt < listC.editedAt)

    // 2. Saving Edit Excerpt List with unchanged trimmed fields leaves editedAt untouched; changing cover updates it.
    let unchangedA = try excerptDB.updateExcerptList(id: listA.id, name: "  Alpha  ", description: "", coverPath: nil)
    #expect(unchangedA.editedAt == listA.editedAt)
    let editedA = try excerptDB.updateExcerptList(id: listA.id, name: "Alpha", description: "", coverPath: "/Covers/a.jpg")
    #expect(listC.editedAt < editedA.editedAt)
    #expect(try excerptDB.excerptListOverview().lists.sorted(by: .latestEdited).map(\.id) == [listA.id, listC.id, listB.id])

    // 3. Save new cue updates editedAt; duplicate save does not.
    let savedB1 = try excerptDB.upsertExcerpt(cueID: cueIDs[0], listID: listB.id)
    let bAfterSave = try #require(try excerptDB.excerptList(id: listB.id))
    #expect(editedA.editedAt < bAfterSave.editedAt)
    _ = try excerptDB.upsertExcerpt(cueID: cueIDs[0], listID: listB.id)
    #expect(try excerptDB.excerptList(id: listB.id)?.editedAt == bAfterSave.editedAt)

    // 4. Duplicate to updates destination only; duplicate failure leaves both unchanged.
    _ = try excerptDB.duplicateExcerpt(id: savedB1.id, toListID: listC.id)
    let cAfterDup = try #require(try excerptDB.excerptList(id: listC.id))
    #expect(try excerptDB.excerptList(id: listB.id)?.editedAt == bAfterSave.editedAt)
    #expect(bAfterSave.editedAt < cAfterDup.editedAt)
    #expect(throws: ExcerptTransferError.destinationAlreadyContainsCue(listID: listC.id)) {
        _ = try excerptDB.duplicateExcerpt(id: savedB1.id, toListID: listC.id)
    }
    #expect(try excerptDB.excerptList(id: listC.id)?.editedAt == cAfterDup.editedAt)

    // 5. Move to updates both source and destination with source.editedAt < destination.editedAt.
    let c2 = try excerptDB.upsertExcerpt(cueID: cueIDs[1], listID: listC.id)
    _ = try excerptDB.moveExcerpt(id: c2.id, toListID: listA.id)
    let aAfterMove = try #require(try excerptDB.excerptList(id: listA.id))
    let cAfterMove = try #require(try excerptDB.excerptList(id: listC.id))
    #expect(cAfterMove.editedAt < aAfterMove.editedAt)
    let overviewAfterMove = try excerptDB.excerptListOverview().lists
    #expect(overviewAfterMove.sorted(by: .latestEdited).map(\.id) == [listA.id, listC.id, listB.id])
    #expect(overviewAfterMove.sorted(by: .oldestEdited).map(\.id) == [listB.id, listC.id, listA.id])

    // 6. Batch move preserves source.editedAt < destination.editedAt as well.
    let batchSaved = try excerptDB.upsertExcerpts(cueIDs: [cueIDs[2]], listID: listB.id)
    #expect(batchSaved.insertedCueIDs == [cueIDs[2]])
    let bRelations = try excerptDB.excerptRelations(listID: listB.id)
    _ = try excerptDB.moveExcerpts(ids: bRelations.map(\.id), toListID: listC.id)
    let bAfterBatchMove = try #require(try excerptDB.excerptList(id: listB.id))
    let cAfterBatchMove = try #require(try excerptDB.excerptList(id: listC.id))
    #expect(bAfterBatchMove.editedAt < cAfterBatchMove.editedAt)

    // 7. Recording playback does not change editedAt; removing an excerpt (even unavailable) updates editedAt.
    try excerptDB.recordRecentExcerptPlayback(listID: listA.id, cueID: cueIDs[1])
    #expect(try excerptDB.excerptList(id: listA.id)?.editedAt == aAfterMove.editedAt)
    let aRelations = try excerptDB.excerptRelations(listID: listA.id)
    #expect(try excerptDB.removeExcerpts(ids: aRelations.map(\.id)) == aRelations.count)
    let aAfterRemove = try #require(try excerptDB.excerptList(id: listA.id))
    #expect(cAfterBatchMove.editedAt < aAfterRemove.editedAt)

    // 8. Normalizing legacy 20-char second precision (...Z) into 24-char (...000Z) keeps lexical order exact.
    let legacySecond = "2026-12-13T10:00:00Z"
    let normalizedLegacy = ExcerptTimestamp.normalize(legacySecond)
    #expect(normalizedLegacy == "2026-12-13T10:00:00.000Z")
    let baseWithinSameSecond = try #require(RecentTimeSection.parseTimestamp("2026-12-13T10:00:00.250Z"))
    let nextTs = ExcerptTimestamp.nextMonotonic(base: baseWithinSameSecond, strictlyAfter: legacySecond)
    #expect(nextTs == "2026-12-13T10:00:00.250Z")
    #expect(nextTs > normalizedLegacy)
    let bumpedSameMs = ExcerptTimestamp.nextMonotonic(base: baseWithinSameSecond, strictlyAfter: nextTs)
    #expect(bumpedSameMs > nextTs)

    // 9. Same-timestamp tie-breakers follow id DESC for newest-first and id ASC for oldest-first.
    let sameTime = "2026-12-13T12:00:00.000Z"
    let tieSummaries = [
        ExcerptListSummary(list: ExcerptList(id: 1, name: "First", description: "", coverPath: nil, createdAt: sameTime, editedAt: sameTime), cueCount: 0),
        ExcerptListSummary(list: ExcerptList(id: 2, name: "Second", description: "", coverPath: nil, createdAt: sameTime, editedAt: sameTime), cueCount: 0),
    ]
    #expect(tieSummaries.sorted(by: .latestEdited).map(\.id) == [2, 1])
    #expect(tieSummaries.sorted(by: .oldestEdited).map(\.id) == [1, 2])
    #expect(tieSummaries.sorted(by: .latestCreated).map(\.id) == [2, 1])
    #expect(tieSummaries.sorted(by: .oldestCreated).map(\.id) == [1, 2])
}

@Test
func excerptResidentSnapshotComputesAllSixSortOrdersOnDemandWithEarliestTieBreaker() {
    let relations = [
        ExcerptRelation(id: 1, listID: 1, cueID: 101, createdAt: "2026-12-14T00:00:01.000Z"),
        ExcerptRelation(id: 2, listID: 1, cueID: 102, createdAt: "2026-12-14T00:00:02.000Z"),
        ExcerptRelation(id: 3, listID: 1, cueID: 103, createdAt: "2026-12-14T00:00:03.000Z"),
    ]
    let resolved = [
        Excerpt(
            id: 1, subtitlePath: "/Media/A.srt", subtitleFormat: .srt,
            videoPath: "/Media/A.mkv", videoName: "A.mkv",
            startMilliseconds: 0, endMilliseconds: 2_000, durationMilliseconds: 2_000,
            characterWidth: 8, content: "alpha ab", isValid: true, createdAt: relations[0].createdAt
        ),
        Excerpt(
            id: 2, subtitlePath: "/Media/A.srt", subtitleFormat: .srt,
            videoPath: "/Media/A.mkv", videoName: "A.mkv",
            startMilliseconds: 2_000, endMilliseconds: 3_000, durationMilliseconds: 1_000,
            characterWidth: 16, content: "longer cue text!", isValid: true, createdAt: relations[1].createdAt
        ),
        Excerpt(
            id: 3, subtitlePath: "/Media/A.srt", subtitleFormat: .srt,
            videoPath: "/Media/A.mkv", videoName: "A.mkv",
            startMilliseconds: 3_000, endMilliseconds: 5_000, durationMilliseconds: 2_000,
            characterWidth: 8, content: "alpha xy", isValid: true, createdAt: relations[2].createdAt
        ),
    ]
    let snapshot = ExcerptResidentSnapshot(
        relations: relations,
        resolvedExcerpts: resolved,
        cueContents: [],
        facetSnapshot: .empty
    )

    #expect(snapshot.relations(for: .earliestDateAdded).map(\.id) == [1, 2, 3])
    #expect(snapshot.relations(for: .latestDateAdded).map(\.id) == [3, 2, 1])
    #expect(snapshot.relations(for: .shortestDuration).map(\.id) == [2, 1, 3])
    #expect(snapshot.relations(for: .longestDuration).map(\.id) == [1, 3, 2])
    #expect(snapshot.relations(for: .fewestCharacters).map(\.id) == [1, 3, 2])
    #expect(snapshot.relations(for: .mostCharacters).map(\.id) == [2, 1, 3])
}

@Test
func excerptResidentSnapshotAndCuePresentationPreserveCueGroupCueIDs() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }
    try DatabaseBootstrap.prepare(at: databaseURL)
    let indexing = try IndexingDatabase(path: databaseURL)
    let excerptDB = try ExcerptDatabase(path: databaseURL)

    let subtitleFile = URL(fileURLWithPath: "/Media/ExcerptGroup/EP01.ass")
    let videoFile = URL(fileURLWithPath: "/Media/ExcerptGroup/EP01.mkv")
    try indexing.replaceCueGroups(
        subtitleFile: subtitleFile,
        videoFile: videoFile,
        format: .ass,
        cueGroups: [
            SubtitleCueGroup(
                sequenceNumber: nil,
                startTimecode: "0:00:01.00",
                endTimecode: "0:00:03.00",
                startMilliseconds: 1_000,
                endMilliseconds: 3_000,
                searchContent: "exgroup top\nexgroup mid\nexgroup bot",
                cueLines: [
                    testCueLine(eventIndex: 1, startMilliseconds: 1_000, endMilliseconds: 3_000, content: "exgroup top", displayOrder: 0),
                    testCueLine(eventIndex: 2, startMilliseconds: 1_000, endMilliseconds: 3_000, content: "exgroup mid", displayOrder: 1),
                    testCueLine(eventIndex: 3, startMilliseconds: 1_000, endMilliseconds: 3_000, content: "exgroup bot", displayOrder: 2),
                ]
            ),
            SubtitleCueGroup(
                sequenceNumber: nil,
                startTimecode: "0:00:05.00",
                endTimecode: "0:00:06.00",
                startMilliseconds: 5_000,
                endMilliseconds: 6_000,
                searchContent: "exgroup solo",
                cueLines: [
                    testCueLine(eventIndex: 4, startMilliseconds: 5_000, endMilliseconds: 6_000, content: "exgroup solo", displayOrder: 0),
                ]
            ),
        ]
    )

    let searchResults = try SearchDatabase(path: databaseURL).searchPage("exgroup", limit: 10, cursor: .start).results
    #expect(searchResults.count == 4)
    let groupIDs = searchResults.prefix(3).map(\.entryID)
    let midCueID = groupIDs[1]
    let soloCueID = searchResults[3].entryID

    let list = try excerptDB.createExcerptList(name: "Group Links")
    _ = try excerptDB.upsertExcerpts(cueIDs: [midCueID, soloCueID], listID: list.id)

    let snapshot = try excerptDB.excerptResidentSnapshot(listID: list.id)
    let byCueID = Dictionary(uniqueKeysWithValues: snapshot.cueContents.map { ($0.cueID, $0) })

    let midContent = try #require(byCueID[midCueID])
    #expect(midContent.primaryGroupIndex == 1)
    #expect(midContent.cueGroupLines == ["exgroup top", "exgroup mid", "exgroup bot"])
    #expect(midContent.cueGroupCueIDs == groupIDs)
    let midPresentation = ExcerptCuePresentation(cueContent: midContent)
    #expect(midPresentation.cueGroupTexts == ["exgroup top", "exgroup mid", "exgroup bot"])
    #expect(midPresentation.cueGroupCueIDs == groupIDs)

    let soloContent = try #require(byCueID[soloCueID])
    #expect(soloContent.cueGroupLines == ["exgroup solo"])
    #expect(soloContent.cueGroupCueIDs == [])
    let soloPresentation = ExcerptCuePresentation(cueContent: soloContent)
    #expect(soloPresentation.cueGroupCueIDs == [])
}

@Test
func addLiveCuesVerifiesLibraryMembershipDeduplicatesPreservesOrderAndUpdatesEditedAtConditionally() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }
    try DatabaseBootstrap.prepare(at: databaseURL)
    let indexing = try IndexingDatabase(path: databaseURL)
    let excerptDB = try ExcerptDatabase(path: databaseURL)

    let matchedSubtitle = URL(fileURLWithPath: "/Media/AddCues/EP01.srt")
    let matchedVideo = URL(fileURLWithPath: "/Media/AddCues/EP01.mkv")
    try indexing.replaceEntries(
        subtitleFile: matchedSubtitle,
        videoFile: matchedVideo,
        entries: (1...5).map { index in
            SubtitleEntry(
                sequenceNumber: index,
                startTimecode: "00:00:0\(index),000",
                endTimecode: "00:00:0\(index),500",
                startMilliseconds: index * 1_000,
                endMilliseconds: index * 1_000 + 500,
                text: "addcue-live-\(index)"
            )
        }
    )

    // Unmatched subtitle (no active video match) must not count as a live library cue.
    let orphanSubtitle = URL(fileURLWithPath: "/Media/AddCues/Orphan.srt")
    let orphanVideo = URL(fileURLWithPath: "/Media/AddCues/Orphan.mkv")
    try indexing.replaceEntries(
        subtitleFile: orphanSubtitle,
        videoFile: orphanVideo,
        entries: [
            SubtitleEntry(
                sequenceNumber: 1,
                startTimecode: "00:00:01,000",
                endTimecode: "00:00:02,000",
                startMilliseconds: 1_000,
                endMilliseconds: 2_000,
                text: "addcue-orphan-1"
            )
        ]
    )
    let orphanResults = try SearchDatabase(path: databaseURL)
        .searchPage("addcue-orphan-1", limit: 5, cursor: .start).results
    let orphanCueID = try #require(orphanResults.first?.entryID)
    try executeDatabaseTestSQLite(
        at: databaseURL,
        """
        UPDATE subtitle_video_matches
        SET is_active = 0
        WHERE subtitle_file_id = (
            SELECT id FROM subtitle_files WHERE subtitle_path = '\(orphanSubtitle.path)'
        );
        """
    )

    let searchResults = try SearchDatabase(path: databaseURL)
        .searchPage("addcue-live-", limit: 10, cursor: .start).results
    #expect(searchResults.count == 5)
    let cueIDs = searchResults.map(\.entryID)
    let (c1, c2, c3, c4, c5) = (cueIDs[0], cueIDs[1], cueIDs[2], cueIDs[3], cueIDs[4])

    // Nonexistent list throws listNotFound.
    #expect(throws: ExcerptListMutationError.listNotFound) {
        _ = try excerptDB.addLiveCues(cueIDs: [c1], toListID: 999_999)
    }

    let list = try excerptDB.createExcerptList(
        name: "Deep Link Target",
        createdAt: Date(timeIntervalSince1970: 1_000)
    )
    let initialEditedAt = list.editedAt

    // All invalid (missing ID + inactive video match) -> no insert, editedAt unchanged.
    let allInvalid = try excerptDB.addLiveCues(
        cueIDs: [999_999, orphanCueID],
        toListID: list.id
    )
    #expect(allInvalid.insertedCueIDs.isEmpty)
    #expect(allInvalid.skippedDuplicateCueIDs.isEmpty)
    #expect(allInvalid.missingCueIDs == [999_999, orphanCueID])
    #expect(try excerptDB.excerptList(id: list.id)?.editedAt == initialEditedAt)

    // Mixed valid + missing + duplicate input -> inserts only live cues in first-seen order.
    let firstInsert = try excerptDB.addLiveCues(
        cueIDs: [c3, 999_999, c1, c3, orphanCueID, c2],
        toListID: list.id
    )
    #expect(firstInsert.insertedCueIDs == [c3, c1, c2])
    #expect(firstInsert.skippedDuplicateCueIDs.isEmpty)
    #expect(firstInsert.missingCueIDs == [999_999, orphanCueID])

    let editedAtAfterFirstInsert = try #require(try excerptDB.excerptList(id: list.id)?.editedAt)
    #expect(editedAtAfterFirstInsert > initialEditedAt)

    let snapshotAfterFirst = try excerptDB.excerptResidentSnapshot(listID: list.id)
    #expect(snapshotAfterFirst.relations(for: .earliestDateAdded).map(\.cueID) == [c3, c1, c2])
    #expect(snapshotAfterFirst.relations(for: .latestDateAdded).map(\.cueID) == [c2, c1, c3])

    // Single already-existing valid cue mixed with missing ID -> singular duplicate count, editedAt unchanged.
    let singleDuplicate = try excerptDB.addLiveCues(
        cueIDs: [c1, 888_888, c1],
        toListID: list.id
    )
    #expect(singleDuplicate.insertedCueIDs.isEmpty)
    #expect(singleDuplicate.skippedDuplicateCueIDs == [c1])
    #expect(try excerptDB.excerptList(id: list.id)?.editedAt == editedAtAfterFirstInsert)

    // Multiple already-existing valid cues -> plural duplicate count, editedAt unchanged.
    let multipleDuplicates = try excerptDB.addLiveCues(
        cueIDs: [c2, c3],
        toListID: list.id
    )
    #expect(multipleDuplicates.insertedCueIDs.isEmpty)
    #expect(multipleDuplicates.skippedDuplicateCueIDs == [c2, c3])
    #expect(try excerptDB.excerptList(id: list.id)?.editedAt == editedAtAfterFirstInsert)

    // Partial duplicates + partial new -> skips existing without changing their order, appends new in order.
    let partialInsert = try excerptDB.addLiveCues(
        cueIDs: [c2, c5, c1, c4],
        toListID: list.id
    )
    #expect(partialInsert.insertedCueIDs == [c5, c4])
    #expect(partialInsert.skippedDuplicateCueIDs == [c2, c1])

    let editedAtAfterSecondInsert = try #require(try excerptDB.excerptList(id: list.id)?.editedAt)
    #expect(editedAtAfterSecondInsert > editedAtAfterFirstInsert)

    let snapshotAfterSecond = try excerptDB.excerptResidentSnapshot(listID: list.id)
    #expect(snapshotAfterSecond.relations(for: .earliestDateAdded).map(\.cueID) == [c3, c1, c2, c5, c4])
    #expect(snapshotAfterSecond.relations(for: .latestDateAdded).map(\.cueID) == [c4, c5, c2, c1, c3])
}

@Test
func addLiveCuesPreservesInputOrderAcrossMultipleInsertBatches() throws {
    let databaseURL = temporaryDatabaseURL()
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }
    try DatabaseBootstrap.prepare(at: databaseURL)
    let indexing = try IndexingDatabase(path: databaseURL)
    let excerptDB = try ExcerptDatabase(path: databaseURL)

    let cueCount = 265 // exceeds 250-row multi-row INSERT batch size
    let subtitleFile = URL(fileURLWithPath: "/Media/BatchOrder/EP01.srt")
    let videoFile = URL(fileURLWithPath: "/Media/BatchOrder/EP01.mkv")
    try indexing.replaceEntries(
        subtitleFile: subtitleFile,
        videoFile: videoFile,
        entries: (1...cueCount).map { index in
            let startMS = index * 1_000
            return SubtitleEntry(
                sequenceNumber: index,
                startTimecode: String(format: "00:%02d:%02d,000", (index / 60), (index % 60)),
                endTimecode: String(format: "00:%02d:%02d,500", (index / 60), (index % 60)),
                startMilliseconds: startMS,
                endMilliseconds: startMS + 500,
                text: "batchcue-\(index)"
            )
        }
    )

    let searchResults = try SearchDatabase(path: databaseURL)
        .searchPage("batchcue-", limit: cueCount + 10, cursor: .start).results
    #expect(searchResults.count == cueCount)

    // Interleave reversed halves so input order differs sharply from primary-key order.
    let allIDs = searchResults.map(\.entryID)
    let expectedOrder = Array(allIDs.reversed().enumerated().filter { $0.offset.isMultiple(of: 2) }.map(\.element))
        + Array(allIDs.enumerated().filter { !$0.offset.isMultiple(of: 2) }.map(\.element))
    #expect(expectedOrder.count == cueCount)

    let list = try excerptDB.createExcerptList(name: "Multi Batch")
    let result = try excerptDB.addLiveCues(cueIDs: expectedOrder, toListID: list.id)
    #expect(result.insertedCueIDs == expectedOrder)

    let snapshot = try excerptDB.excerptResidentSnapshot(listID: list.id)
    #expect(snapshot.relations(for: .earliestDateAdded).map(\.cueID) == expectedOrder)
    #expect(snapshot.relations(for: .latestDateAdded).map(\.cueID) == Array(expectedOrder.reversed()))
}
