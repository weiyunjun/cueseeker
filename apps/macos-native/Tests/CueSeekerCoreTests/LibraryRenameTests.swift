import Foundation
import Testing
@testable import CueSeekerCore

/// A root with one show folder holding two indexed pairs, indexed for real.
///
/// The temporary directory is `/var/...`, which the enumerator reports as
/// `/private/var/...`, so the database holds the root in one form and the
/// files in the other — exactly the mix the rename has to cope with. Requests
/// use the folder path the Edit tree would show, and assertions use the paths
/// the database stores.
private struct RenameFixture {
    let root: URL
    let show: URL
    let databaseURL: URL
    let database: IndexingDatabase

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("CueSeekerRenameTests-\(UUID().uuidString)")
        show = root.appendingPathComponent("Show")
        databaseURL = root.appendingPathComponent("index.sqlite")
        try FileManager.default.createDirectory(at: show, withIntermediateDirectories: true)
        try DatabaseBootstrap.prepare(at: databaseURL)
        database = try IndexingDatabase(path: databaseURL)
        try Self.writePair(baseName: "EP01", subtitleTail: "zh.srt", in: show)
        try Self.writePair(baseName: "EP02", subtitleTail: "srt", in: show)
    }

    static func writePair(baseName: String, subtitleTail: String, in directory: URL) throws {
        try Data("video".utf8).write(to: directory.appendingPathComponent("\(baseName).mkv"))
        try writeSubtitle(name: "\(baseName).\(subtitleTail)", in: directory)
    }

    static func writeSubtitle(name: String, in directory: URL, text: String = "Hello") throws {
        try """
        1
        00:00:01,000 --> 00:00:03,000
        \(text)

        """.write(to: directory.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }

    func index() throws {
        let result = try SubtitleIndexer().index(folder: root, into: database)
        try LibraryDatabase(path: databaseURL).refreshPresentationAfterIndexedContentChange(
            affectedFolderPaths: Set(result.affectedFolderPaths)
        )
    }

    /// The stored path of the video whose name is `videoName`.
    func storedVideoPath(_ videoName: String) throws -> String {
        try #require(
            try database.subtitleFiles().first { $0.videoName == videoName }?.videoPath
        )
    }

    /// The stored path of the subtitle file named `subtitleName`.
    func storedSubtitlePath(_ subtitleName: String) throws -> String {
        try #require(
            try database.subtitleFiles().first { $0.subtitlePath.hasSuffix("/" + subtitleName) }?.subtitlePath
        )
    }

    func videoID(_ path: String) throws -> Int64? {
        try sqliteRowID(table: "video_files", pathColumn: "path", path: path, databaseURL: databaseURL)
    }

    func subtitleID(_ path: String) throws -> Int64? {
        try sqliteRowID(table: "subtitle_files", pathColumn: "subtitle_path", path: path, databaseURL: databaseURL)
    }

    func string(_ sql: String) throws -> String? {
        try sqliteStringValue(at: databaseURL, sql: sql)
    }

    func exists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: path)
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: root)
    }
}

@Test
func folderRenameKeepsEveryIDAndRewritesEveryStoredPath() throws {
    let fixture = try RenameFixture()
    defer { fixture.cleanUp() }
    try fixture.index()
    let oldVideo = try fixture.storedVideoPath("EP01.mkv")
    let oldSubtitle = try fixture.storedSubtitlePath("EP01.zh.srt")
    let videoID = try #require(try fixture.videoID(oldVideo))
    let subtitleID = try #require(try fixture.subtitleID(oldSubtitle))
    try executeDatabaseTestSQLite(
        at: fixture.databaseURL,
        "INSERT INTO library_watch_states(video_file_id, state, updated_at) VALUES (\(videoID), 'watching', 'now');"
    )

    let renamer = LibraryRenamer(database: fixture.database)
    let plan = try renamer.checkConflicts(.folder(path: fixture.show.path, newName: "Show Renamed"))
    try renamer.perform(plan)

    let newVideo = oldVideo.replacingOccurrences(of: "/Show/", with: "/Show Renamed/")
    let newSubtitle = oldSubtitle.replacingOccurrences(of: "/Show/", with: "/Show Renamed/")
    #expect(fixture.exists(fixture.root.appendingPathComponent("Show Renamed").path))
    #expect(!fixture.exists(fixture.show.path))
    #expect(try fixture.videoID(newVideo) == videoID)
    #expect(try fixture.subtitleID(newSubtitle) == subtitleID)
    #expect(try fixture.videoID(oldVideo) == nil)
    #expect(try fixture.string("SELECT relative_path FROM video_files WHERE id = \(videoID)") == "Show Renamed/EP01.mkv")
    #expect(try fixture.string("SELECT relative_path FROM library_folders WHERE id = (SELECT folder_id FROM video_files WHERE id = \(videoID))") == "Show Renamed")
    #expect(try fixture.string("SELECT subtitle_path FROM subtitle_cue_groups WHERE subtitle_file_id = \(subtitleID) LIMIT 1") == newSubtitle)
    #expect(try fixture.string("SELECT subtitle_path FROM subtitle_playback_finish_metadata WHERE subtitle_file_id = \(subtitleID)") == newSubtitle)
    #expect(try fixture.string("SELECT display_title FROM subtitle_search_order_rows WHERE subtitle_path = '\(newSubtitle)'") == "Show Renamed - 01")
    #expect(try fixture.string("SELECT folder_title FROM library_video_rows WHERE video_path = '\(newVideo)'") == "Show Renamed")
    #expect(try fixture.string("SELECT COUNT(*) FROM library_video_rows WHERE video_path LIKE '%/Show/%'") == "0")
    #expect(try fixture.string("SELECT COUNT(*) FROM subtitle_search_order_rows WHERE subtitle_path LIKE '%/Show/%'") == "0")
    #expect(try fixture.string("SELECT state FROM library_watch_states WHERE video_file_id = \(videoID)") == "watching")
    let oldFolder = (oldVideo as NSString).deletingLastPathComponent
    #expect(plan.affectedFolderPaths == [oldFolder, (newVideo as NSString).deletingLastPathComponent])
}

@Test
func folderRenameKeepsTheDefaultSubtitle() throws {
    let fixture = try RenameFixture()
    defer { fixture.cleanUp() }
    try RenameFixture.writeSubtitle(name: "EP01.srt", in: fixture.show)
    try fixture.index()
    let library = try LibraryDatabase(path: fixture.databaseURL)
    let oldVideo = URL(fileURLWithPath: try fixture.storedVideoPath("EP01.mkv"))
    let chinese = try #require(
        try library.videoSubtitles(forVideoFile: oldVideo)?.subtitles.first { $0.subtitlePath.hasSuffix("/EP01.zh.srt") }
    )
    let statement = try fixture.database.database.prepare(
        "UPDATE video_files SET default_subtitle_file_id = ? WHERE path = ?;"
    )
    try statement.bind(chinese.subtitleFileID, at: 1)
    try statement.bind(oldVideo.mediaPath, at: 2)
    try statement.run()

    let renamer = LibraryRenamer(database: fixture.database)
    try renamer.perform(try renamer.checkConflicts(.folder(path: fixture.show.path, newName: "Show Renamed")))

    let newVideo = URL(fileURLWithPath: oldVideo.path.replacingOccurrences(of: "/Show/", with: "/Show Renamed/"))
    let subtitles = try #require(try library.videoSubtitles(forVideoFile: newVideo))
    #expect(subtitles.subtitles.count == 2)
    #expect(subtitles.effectiveDefault?.subtitleFileID == chinese.subtitleFileID)
    #expect(subtitles.effectiveDefault?.subtitlePath.hasSuffix("/Show Renamed/EP01.zh.srt") == true)
}

@Test
func renamingTheRootMovesTheLibraryRowAndKeepsRelativePaths() throws {
    let fixture = try RenameFixture()
    defer { fixture.cleanUp() }
    try fixture.index()
    let oldVideo = try fixture.storedVideoPath("EP01.mkv")
    let videoID = try #require(try fixture.videoID(oldVideo))
    let rootName = fixture.root.lastPathComponent
    let movedRoot = fixture.root.deletingLastPathComponent().appendingPathComponent("Moved \(rootName)")
    defer { try? FileManager.default.removeItem(at: movedRoot) }

    let renamer = LibraryRenamer(database: fixture.database)
    try renamer.perform(try renamer.checkConflicts(.folder(path: fixture.root.path, newName: "Moved \(rootName)")))

    let movedDatabaseURL = movedRoot.appendingPathComponent("index.sqlite")
    let newVideo = oldVideo.replacingOccurrences(of: "/\(rootName)/", with: "/Moved \(rootName)/")
    #expect(try sqliteStringValue(at: movedDatabaseURL, sql: "SELECT path FROM search_paths") == movedRoot.path)
    #expect(try sqliteRowID(table: "video_files", pathColumn: "path", path: newVideo, databaseURL: movedDatabaseURL) == videoID)
    #expect(try sqliteStringValue(at: movedDatabaseURL, sql: "SELECT relative_path FROM video_files WHERE id = \(videoID)") == "Show/EP01.mkv")
    #expect(try sqliteStringValue(at: movedDatabaseURL, sql: "SELECT relative_path FROM library_folders WHERE id = (SELECT folder_id FROM video_files WHERE id = \(videoID))") == "Show")
}

@Test
func fileGroupRenameMovesTheVideoAndItsSubtitleAndReordersSiblings() throws {
    let fixture = try RenameFixture()
    defer { fixture.cleanUp() }
    try fixture.index()
    let oldVideo = try fixture.storedVideoPath("EP01.mkv")
    let oldSubtitle = try fixture.storedSubtitlePath("EP01.zh.srt")
    let videoID = try #require(try fixture.videoID(oldVideo))
    let subtitleID = try #require(try fixture.subtitleID(oldSubtitle))

    let renamer = LibraryRenamer(database: fixture.database)
    let plan = try renamer.checkConflicts(.fileGroup(videoPath: oldVideo, newBaseName: "EP09"))
    try renamer.perform(plan)

    let newVideo = oldVideo.replacingOccurrences(of: "EP01.mkv", with: "EP09.mkv")
    let newSubtitle = oldSubtitle.replacingOccurrences(of: "EP01.zh.srt", with: "EP09.zh.srt")
    #expect(fixture.exists(newVideo))
    #expect(fixture.exists(newSubtitle))
    #expect(!fixture.exists(oldVideo))
    #expect(try fixture.videoID(newVideo) == videoID)
    #expect(try fixture.subtitleID(newSubtitle) == subtitleID)
    #expect(try fixture.string("SELECT video_name FROM video_files WHERE id = \(videoID)") == "EP09.mkv")
    // EP02 now sorts first, so its Display Title moves up.
    let secondSubtitle = try fixture.storedSubtitlePath("EP02.srt")
    #expect(try fixture.string("SELECT display_title FROM subtitle_search_order_rows WHERE subtitle_path = '\(secondSubtitle)'") == "Show - 01")
    #expect(try fixture.string("SELECT display_title FROM subtitle_search_order_rows WHERE subtitle_path = '\(newSubtitle)'") == "Show - 02")
    #expect(plan.steps.map(\.newPath) == [newVideo, newSubtitle])
}

@Test
func blankSubtitlesUnindexedFilesAndEditedFilesDoNotBlockRename() throws {
    let fixture = try RenameFixture()
    defer { fixture.cleanUp() }
    try Data([0xEF, 0xBB, 0xBF]).write(to: fixture.show.appendingPathComponent("EP02.blank.srt"))
    try RenameFixture.writeSubtitle(name: "Orphan.srt", in: fixture.show)
    try fixture.index()

    try RenameFixture.writeSubtitle(name: "EP01.zh.srt", in: fixture.show, text: "Edited outside the App")
    try RenameFixture.writePair(baseName: "EP03", subtitleTail: "srt", in: fixture.show)

    let renamer = LibraryRenamer(database: fixture.database)
    let oldVideo = try fixture.storedVideoPath("EP01.mkv")
    let filePlan = try renamer.checkConflicts(.fileGroup(videoPath: oldVideo, newBaseName: "Orphan"))
    try renamer.perform(filePlan)
    #expect(fixture.exists(oldVideo.replacingOccurrences(of: "EP01.mkv", with: "Orphan.mkv")))

    let folderPlan = try renamer.checkConflicts(.folder(path: fixture.show.path, newName: "Show Renamed"))
    try renamer.perform(folderPlan)
    #expect(fixture.exists(fixture.root.appendingPathComponent("Show Renamed").path))
}

@Test
func fileGroupRenameRequiresEveryKnownPairedFileToExist() throws {
    let fixture = try RenameFixture()
    defer { fixture.cleanUp() }
    try RenameFixture.writeSubtitle(name: "EP01.jp.srt", in: fixture.show)
    try fixture.index()

    let oldVideo = try fixture.storedVideoPath("EP01.mkv")
    let missingSubtitle = try fixture.storedSubtitlePath("EP01.jp.srt")
    try FileManager.default.removeItem(atPath: missingSubtitle)

    let renamer = LibraryRenamer(database: fixture.database)
    #expect(throws: LibraryRenameConflict.filesChangedSinceIndex) {
        try renamer.checkConflicts(.fileGroup(videoPath: oldVideo, newBaseName: "EP09"))
    }
    #expect(fixture.exists(oldVideo))
    #expect(fixture.exists(try fixture.storedSubtitlePath("EP01.zh.srt")))
}

@Test
func folderRenameOnlyRequiresTheFolderItselfToExist() throws {
    let fixture = try RenameFixture()
    defer { fixture.cleanUp() }
    try fixture.index()

    let missingSubtitle = try fixture.storedSubtitlePath("EP01.zh.srt")
    try FileManager.default.removeItem(atPath: missingSubtitle)

    let renamer = LibraryRenamer(database: fixture.database)
    let plan = try renamer.checkConflicts(.folder(path: fixture.show.path, newName: "Show Renamed"))
    try renamer.perform(plan)
    #expect(fixture.exists(fixture.root.appendingPathComponent("Show Renamed").path))

    #expect(throws: LibraryRenameConflict.filesChangedSinceIndex) {
        try renamer.checkConflicts(.folder(path: fixture.show.path, newName: "Another Name"))
    }
}

@Test
func anExistingNameInTheSameDirectoryIsAConflictWhileOtherDirectoriesAreAllowed() throws {
    let fixture = try RenameFixture()
    defer { fixture.cleanUp() }
    let otherBranch = fixture.root.appendingPathComponent("Other/Taken")
    try FileManager.default.createDirectory(at: otherBranch, withIntermediateDirectories: true)
    try RenameFixture.writePair(baseName: "EP09", subtitleTail: "srt", in: otherBranch)
    try fixture.index()

    let renamer = LibraryRenamer(database: fixture.database)
    // "Taken" and "EP09.mkv" exist under /Other/Taken, not in / or /Show, so they do not conflict.
    _ = try renamer.checkConflicts(.folder(path: fixture.show.path, newName: "Taken"))
    _ = try renamer.checkConflicts(.fileGroup(videoPath: try fixture.storedVideoPath("EP01.mkv"), newBaseName: "EP09"))

    try FileManager.default.createDirectory(at: fixture.root.appendingPathComponent("Taken"), withIntermediateDirectories: false)
    #expect(throws: LibraryRenameConflict.destinationExists(name: "Taken")) {
        try renamer.checkConflicts(.folder(path: fixture.show.path, newName: "Taken"))
    }
    #expect(throws: LibraryRenameConflict.destinationExists(name: "EP02.mkv")) {
        try renamer.checkConflicts(.fileGroup(videoPath: try fixture.storedVideoPath("EP01.mkv"), newBaseName: "EP02"))
    }
}

@Test
func aDiskFailureMidwayRenamesTheFinishedFilesBack() throws {
    let fixture = try RenameFixture()
    defer { fixture.cleanUp() }
    try fixture.index()
    let oldVideo = try fixture.storedVideoPath("EP01.mkv")
    let oldSubtitle = try fixture.storedSubtitlePath("EP01.zh.srt")
    let renamer = LibraryRenamer(database: fixture.database)
    let plan = try renamer.checkConflicts(.fileGroup(videoPath: oldVideo, newBaseName: "EP07"))
    // A directory where the subtitle wants to go makes its rename fail after
    // the video has already been renamed.
    try FileManager.default.createDirectory(at: fixture.show.appendingPathComponent("EP07.zh.srt"), withIntermediateDirectories: false)

    #expect(throws: LibraryRenameError.renameFailed(path: oldSubtitle)) {
        try renamer.perform(plan)
    }
    #expect(fixture.exists(oldVideo))
    #expect(!fixture.exists(fixture.show.appendingPathComponent("EP07.mkv").path))
    #expect(try fixture.videoID(oldVideo) != nil)
}

@Test
func aDatabaseFailureRenamesEverythingBack() throws {
    let fixture = try RenameFixture()
    defer { fixture.cleanUp() }
    try fixture.index()
    let oldVideo = try fixture.storedVideoPath("EP01.mkv")
    let readOnly = try IndexingDatabase(path: fixture.databaseURL, access: .readOnly)
    let renamer = LibraryRenamer(database: readOnly)
    let plan = try renamer.checkConflicts(.folder(path: fixture.show.path, newName: "Show Renamed"))

    #expect(throws: LibraryRenameError.self) {
        try renamer.perform(plan)
    }
    #expect(fixture.exists(fixture.show.path))
    #expect(!fixture.exists(fixture.root.appendingPathComponent("Show Renamed").path))
    #expect(try fixture.videoID(oldVideo) != nil)
}

@Test
func aCaseOnlyRenameSucceeds() throws {
    let fixture = try RenameFixture()
    defer { fixture.cleanUp() }
    try fixture.index()
    let oldVideo = try fixture.storedVideoPath("EP01.mkv")
    let renamer = LibraryRenamer(database: fixture.database)

    try renamer.perform(try renamer.checkConflicts(.folder(path: fixture.show.path, newName: "show")))

    #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.root.path).contains("show"))
    #expect(try fixture.videoID(oldVideo.replacingOccurrences(of: "/Show/", with: "/show/")) != nil)
}

@Test
func fileGroupNamingFindsTheSharedBaseName() {
    #expect(LibraryFileGroupNaming.commonBaseName(videoName: "EP01.mkv", subtitleNames: ["EP01.zh.ass"]) == "EP01")
    #expect(LibraryFileGroupNaming.commonBaseName(videoName: "EP01.1080p.mkv", subtitleNames: ["EP01.ass"]) == "EP01")
    #expect(LibraryFileGroupNaming.commonBaseName(videoName: "Show.S01E01.mkv", subtitleNames: ["Show.S01E01.ass", "Show.S01E01.zh.srt"]) == "Show.S01E01")
    #expect(
        LibraryFileGroupNaming.commonBaseName(
            videoName: "EP01.mkv",
            subtitleNames: ["EP01.scjp.ass", "EP01.scjp copy.srt", "EP01.scjp copy 2.srt"]
        ) == "EP01"
    )
    #expect(
        LibraryFileGroupNaming.commonBaseName(
            videoName: "EP01.1080p.mkv",
            subtitleNames: ["EP01.ass", "EP01.1080p.zh.srt"]
        ) == "EP01"
    )
    #expect(LibraryFileGroupNaming.commonBaseName(videoName: "EP01.mkv", subtitleNames: ["Other.ass"]) == nil)
    #expect(LibraryFileGroupNaming.renamedFileName("EP01.zh.ass", baseName: "EP01", newBaseName: "A.B") == "A.B.zh.ass")
    #expect(LibraryFileGroupNaming.renamedFileName("EP01.1080p.mkv", baseName: "EP01", newBaseName: "X") == "X.1080p.mkv")
    #expect(LibraryFileGroupNaming.renamedFileName("EP01.scjp copy 2.srt", baseName: "EP01", newBaseName: "EP02") == "EP02.scjp copy 2.srt")
    #expect(LibraryFileGroupNaming.renamedFileName("EP01.1080p.zh.srt", baseName: "EP01", newBaseName: "EP02") == "EP02.1080p.zh.srt")
}

@Test
func fileGroupNamingExtractsPreservedSuffixesWithUnicodeNormalization() {
    let baseName = LibraryFileGroupNaming.commonBaseName(
        videoName: "Episode 01.5.mp4",
        subtitleNames: ["Episode 01.5.ass", "Episode 01.6.srt"]
    )
    #expect(baseName == "Episode 01")
    let suffixes = ["Episode 01.5.mp4", "Episode 01.5.ass", "Episode 01.6.srt"]
        .compactMap { LibraryFileGroupNaming.preservedSuffix(of: $0, after: baseName ?? "") }
    #expect(suffixes == [".5.mp4", ".5.ass", ".6.srt"])
    #expect(suffixes.joined(separator: ", ") == ".5.mp4, .5.ass, .6.srt")

    let crossLevelBase = LibraryFileGroupNaming.commonBaseName(
        videoName: "EP01.1080p.mkv",
        subtitleNames: ["EP01.ass", "EP01.1080p.zh.srt"]
    )
    #expect(crossLevelBase == "EP01")
    let crossLevelSuffixes = ["EP01.1080p.mkv", "EP01.ass", "EP01.1080p.zh.srt"]
        .compactMap { LibraryFileGroupNaming.preservedSuffix(of: $0, after: crossLevelBase ?? "") }
    #expect(crossLevelSuffixes == [".1080p.mkv", ".ass", ".1080p.zh.srt"])

    let spacedSuffixes = ["EP01.mkv", "EP01.scjp.ass", "EP01.scjp copy.srt", "EP01.scjp copy 2.srt"]
        .compactMap { LibraryFileGroupNaming.preservedSuffix(of: $0, after: "EP01") }
    #expect(spacedSuffixes == [".mkv", ".scjp.ass", ".scjp copy.srt", ".scjp copy 2.srt"])

    // Canonical Unicode normalization matches NFD/NFC across base name and suffix.
    #expect(
        LibraryFileGroupNaming.preservedSuffix(
            of: "Cafe\u{0301}.ja\u{3099}.ass",
            after: "Caf\u{00E9}"
        ) == ".ja\u{3099}.ass".precomposedStringWithCanonicalMapping
    )
    #expect(LibraryFileGroupNaming.preservedSuffix(of: "EP01.mkv", after: "EP01") == ".mkv")
    #expect(LibraryFileGroupNaming.preservedSuffix(of: "EP01.", after: "EP01") == nil)
    #expect(LibraryFileGroupNaming.preservedSuffix(of: "Other.srt", after: "EP01") == nil)
}

@Test
func fileGroupRenamePreservesSpaceAndCrossLevelThreeSegmentSuffixes() throws {
    let fixture = try RenameFixture()
    defer { fixture.cleanUp() }

    try Data("video".utf8).write(to: fixture.show.appendingPathComponent("EP03.1080p.mkv"))
    try RenameFixture.writeSubtitle(name: "EP03.srt", in: fixture.show)
    try RenameFixture.writeSubtitle(name: "EP03.1080p.zh.srt", in: fixture.show)

    try Data("video".utf8).write(to: fixture.show.appendingPathComponent("EP04.mkv"))
    try RenameFixture.writeSubtitle(name: "EP04.scjp.srt", in: fixture.show)
    try RenameFixture.writeSubtitle(name: "EP04.scjp copy.srt", in: fixture.show)
    try RenameFixture.writeSubtitle(name: "EP04.scjp copy 2.srt", in: fixture.show)

    try fixture.index()

    let renamer = LibraryRenamer(database: fixture.database)
    let library = try LibraryDatabase(path: fixture.databaseURL)

    let oldCrossVideo = try fixture.storedVideoPath("EP03.1080p.mkv")
    let oldCrossSub1 = try fixture.storedSubtitlePath("EP03.srt")
    let oldCrossSub2 = try fixture.storedSubtitlePath("EP03.1080p.zh.srt")
    let crossVideoID = try #require(try fixture.videoID(oldCrossVideo))
    let crossSub1ID = try #require(try fixture.subtitleID(oldCrossSub1))
    let crossSub2ID = try #require(try fixture.subtitleID(oldCrossSub2))

    let crossPlan = try renamer.checkConflicts(.fileGroup(videoPath: oldCrossVideo, newBaseName: "EP10"))
    try renamer.perform(crossPlan)

    let newCrossVideo = oldCrossVideo.replacingOccurrences(of: "EP03.1080p.mkv", with: "EP10.1080p.mkv")
    let newCrossSub1 = oldCrossSub1.replacingOccurrences(of: "EP03.srt", with: "EP10.srt")
    let newCrossSub2 = oldCrossSub2.replacingOccurrences(of: "EP03.1080p.zh.srt", with: "EP10.1080p.zh.srt")
    #expect(fixture.exists(newCrossVideo))
    #expect(fixture.exists(newCrossSub1))
    #expect(fixture.exists(newCrossSub2))
    #expect(try fixture.videoID(newCrossVideo) == crossVideoID)
    #expect(try fixture.subtitleID(newCrossSub1) == crossSub1ID)
    #expect(try fixture.subtitleID(newCrossSub2) == crossSub2ID)
    let crossSubtitles = try #require(try library.videoSubtitles(forVideoFile: URL(fileURLWithPath: newCrossVideo)))
    #expect(crossSubtitles.subtitles.map { LibraryRenamer.lastPathComponent(of: $0.subtitlePath) } == ["EP10.srt", "EP10.1080p.zh.srt"])

    let oldSpacedVideo = try fixture.storedVideoPath("EP04.mkv")
    let spacedPlan = try renamer.checkConflicts(.fileGroup(videoPath: oldSpacedVideo, newBaseName: "EP11"))
    try renamer.perform(spacedPlan)

    let newSpacedVideo = oldSpacedVideo.replacingOccurrences(of: "EP04.mkv", with: "EP11.mkv")
    let spacedSubtitles = try #require(try library.videoSubtitles(forVideoFile: URL(fileURLWithPath: newSpacedVideo)))
    #expect(
        spacedSubtitles.subtitles.map { LibraryRenamer.lastPathComponent(of: $0.subtitlePath) }
            == ["EP11.scjp.srt", "EP11.scjp copy.srt", "EP11.scjp copy 2.srt"]
    )
}

@Test
func nameValidatorAppliesTheDialogRules() {
    #expect(LibraryRenameNameValidator.validate("", currentName: "A") == .empty)
    #expect(LibraryRenameNameValidator.validate("   ", currentName: "A") == .empty)
    #expect(LibraryRenameNameValidator.validate("A", currentName: "A") == .unchanged)
    #expect(LibraryRenameNameValidator.validate("e\u{0301}", currentName: "\u{00E9}") == .unchanged)
    #expect(LibraryRenameNameValidator.validate("a", currentName: "A") == nil)
    #expect(LibraryRenameNameValidator.validate(".hidden", currentName: "A") == .startsWithPeriod)
    #expect(LibraryRenameNameValidator.validate(".", currentName: "A") == .startsWithPeriod)
    #expect(LibraryRenameNameValidator.validate("..", currentName: "A") == .startsWithPeriod)
    #expect(LibraryRenameNameValidator.validate("a:b", currentName: "A") == .invalidCharacters)
    #expect(LibraryRenameNameValidator.validate("a/b", currentName: "A") == .invalidCharacters)
    #expect(LibraryRenameNameValidator.validate("a\u{0000}b", currentName: "A") == .invalidCharacters)
    #expect(LibraryRenameNameValidator.validate("a\u{001F}b", currentName: "A") == .invalidCharacters)
    #expect(LibraryRenameNameValidator.validate("a\u{007F}b", currentName: "A") == .invalidCharacters)

    // macOS-valid names previously rejected by Windows rules are allowed.
    #expect(LibraryRenameNameValidator.validate("name.", currentName: "A") == nil)
    #expect(LibraryRenameNameValidator.validate("name ", currentName: "A") == nil)
    #expect(LibraryRenameNameValidator.validate("a\\b", currentName: "A") == nil)
    #expect(LibraryRenameNameValidator.validate("a*b?c\"d<e>f|g", currentName: "A") == nil)
    #expect(LibraryRenameNameValidator.validate("con", currentName: "A") == nil)
    #expect(LibraryRenameNameValidator.validate("COM1.txt", currentName: "A") == nil)
    #expect(LibraryRenameNameValidator.validate("NUL", currentName: "A") == nil)
    #expect(LibraryRenameNameValidator.validate("Ave.Mujica EP01", currentName: "A") == nil)
}

@Test
func localRenameSupportsTrailingSpacePeriodSpecialCharactersAndWindowsReservedNames() throws {
    let fixture = try RenameFixture()
    defer { fixture.cleanUp() }
    try fixture.index()
    let renamer = LibraryRenamer(database: fixture.database)

    // Rename folder to a name ending with a space.
    let spacedPlan = try renamer.checkConflicts(.folder(path: fixture.show.path, newName: "Show "))
    try renamer.perform(spacedPlan)
    let spacedFolder = fixture.root.appendingPathComponent("Show ").path
    #expect(fixture.exists(spacedFolder))
    #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.root.path).contains("Show "))

    // Rename folder again to Windows-reserved device name, then special characters & trailing dot.
    let conPlan = try renamer.checkConflicts(.folder(path: spacedFolder, newName: "CON"))
    try renamer.perform(conPlan)
    let conFolder = fixture.root.appendingPathComponent("CON").path
    #expect(fixture.exists(conFolder))

    let specialName = "What? *\"<>|\\."
    let specialPlan = try renamer.checkConflicts(.folder(path: conFolder, newName: specialName))
    try renamer.perform(specialPlan)
    let specialFolder = fixture.root.appendingPathComponent(specialName).path
    #expect(fixture.exists(specialFolder))
    #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.root.path).contains(specialName))

    // Rename file group inside that folder to a base name with trailing space and '?'.
    let oldVideo = try fixture.storedVideoPath("EP01.mkv")
    let filePlan = try renamer.checkConflicts(.fileGroup(videoPath: oldVideo, newBaseName: "EP01? "))
    try renamer.perform(filePlan)
    #expect(fixture.exists(specialFolder + "/EP01? .mkv"))
    #expect(fixture.exists(specialFolder + "/EP01? .zh.srt"))
}

@Test
func remotePathHelpersPreserveTrailingSpacesAndQuestionMarks() {
    let spacedPaths = [
        "http://nas.local:8080/Media/Show ",
        "smb://nas.local/Media/Show ",
        "ftp://nas.local:2121/Media/Show ",
        "nfs://nas.local/volume1/Show ",
    ]
    for path in spacedPaths {
        #expect(LibraryRenamer.lastPathComponent(of: path) == "Show ")
        #expect(LibraryRenamer.replacingLastPathComponent(of: path, with: "Next ") == LibraryRenamer.parentPath(of: path) + "/Next ")
        #expect(URL.fromMediaPath(path).mediaPath == path)
    }

    let questionPaths = [
        "http://nas.local:8080/Media/What?/EP01?.mkv",
        "smb://nas.local/Media/What?/EP01?.mkv",
        "ftp://nas.local:2121/Media/What?/EP01?.mkv",
        "nfs://nas.local/volume1/What?/EP01?.mkv",
    ]
    for path in questionPaths {
        #expect(LibraryRenamer.lastPathComponent(of: path) == "EP01?.mkv")
        #expect(LibraryRenamer.parentPath(of: path).hasSuffix("/What?"))
        #expect(URL.fromMediaPath(path).mediaPath == path)
    }
}

@Test
func renameExecutionClassifiesStorageInvalidFileNameErrorsAndRestoresCompletedSteps() throws {
    let cocoaInvalid = NSError(domain: NSCocoaErrorDomain, code: NSFileWriteInvalidFileNameError)
    let posixEINVAL = NSError(domain: NSPOSIXErrorDomain, code: Int(EINVAL))
    let posixEILSEQ = NSError(domain: NSPOSIXErrorDomain, code: Int(EILSEQ))
    let wrappedEINVAL = NSError(
        domain: NSCocoaErrorDomain,
        code: NSFileWriteUnknownError,
        userInfo: [NSUnderlyingErrorKey: posixEINVAL]
    )
    let posixEACCES = NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES))

    #expect(LibraryRenamer.isInvalidFileNameError(cocoaInvalid, destinationPath: "/Volumes/ExFAT/a?b"))
    #expect(LibraryRenamer.isInvalidFileNameError(posixEINVAL, destinationPath: "/Volumes/ExFAT/a?b"))
    #expect(LibraryRenamer.isInvalidFileNameError(posixEILSEQ, destinationPath: "/Volumes/ExFAT/a?b"))
    #expect(LibraryRenamer.isInvalidFileNameError(wrappedEINVAL, destinationPath: "/Volumes/ExFAT/a?b"))
    #expect(!LibraryRenamer.isInvalidFileNameError(posixEACCES, destinationPath: "/Volumes/ExFAT/a?b"))

    #expect(
        LibraryRenamer.isInvalidFileNameError(
            SMBError.networkError("SMB2: rename failed with STATUS_OBJECT_NAME_INVALID"),
            destinationPath: "smb://nas.local/Media/Show"
        )
    )
    #expect(
        LibraryRenamer.isInvalidFileNameError(
            NFSError.networkError("nfs_rename failed: Invalid argument (EINVAL)"),
            destinationPath: "nfs://nas.local/volume1/Show"
        )
    )
    #expect(
        LibraryRenamer.isInvalidFileNameError(
            SMBError.networkError("SMB rename rejected by server"),
            destinationPath: "smb://nas.local/Media/Show?"
        )
    )
    #expect(
        LibraryRenamer.isInvalidFileNameError(
            SMBError.networkError("SMB rename rejected by server"),
            destinationPath: "smb://nas.local/Media/Show "
        )
    )
    #expect(
        !LibraryRenamer.isInvalidFileNameError(
            SMBError.networkError("Connection timed out"),
            destinationPath: "smb://nas.local/Media/Show?"
        )
    )
    #expect(
        !LibraryRenamer.isInvalidFileNameError(
            WebDAVError.httpError(statusCode: 403),
            destinationPath: "http://nas.local/Media/Show?"
        )
    )

    // End-to-end rollback on SMB invalid filename rejection throws .invalidCharacters and restores step 1.
    final class RejectingSecondSMBBackend: SMBBackendProtocol, @unchecked Sendable {
        var renames: [(old: String, new: String)] = []

        func listShares(host: String, port: Int, username: String, password: String) throws -> [String] { ["Media"] }
        func listDirectory(host: String, port: Int, share: String, relativePath: String, username: String, password: String) throws -> [SMBDirectoryEntry] { [] }
        func stat(host: String, port: Int, share: String, relativePath: String, username: String, password: String) throws -> (isDirectory: Bool, fileSize: Int64, modifiedAt: Date) {
            (false, 10, Date())
        }
        func readRange(host: String, port: Int, share: String, relativePath: String, offset: UInt64, maxLength: UInt64, username: String, password: String) throws -> (data: Data, totalSize: UInt64) {
            (Data(), 0)
        }
        func streamRange(host: String, port: Int, share: String, relativePath: String, offset: UInt64, maxLength: UInt64, username: String, password: String, writeChunk: (UnsafeRawPointer, Int) -> Bool) throws {}
        func rename(host: String, port: Int, share: String, oldRelativePath: String, newRelativePath: String, username: String, password: String) throws {
            renames.append((oldRelativePath, newRelativePath))
            if newRelativePath.hasSuffix(".srt") {
                throw SMBError.networkError("SMB2: STATUS_OBJECT_NAME_INVALID")
            }
        }
    }

    let fixture = try RenameFixture()
    defer { fixture.cleanUp() }
    let smbBackend = RejectingSecondSMBBackend()
    let smbClient = SMBClient(customBackend: smbBackend)
    let renamer = LibraryRenamer(database: fixture.database, smbClient: smbClient)
    let plan = LibraryRenamePlan(
        request: .fileGroup(videoPath: "smb://nas.local/Media/Show/EP01.mkv", newBaseName: "EP01?"),
        steps: [
            LibraryRenameStep(
                oldPath: "smb://nas.local/Media/Show/EP01.mkv",
                newPath: "smb://nas.local/Media/Show/EP01?.mkv"
            ),
            LibraryRenameStep(
                oldPath: "smb://nas.local/Media/Show/EP01.srt",
                newPath: "smb://nas.local/Media/Show/EP01?.srt"
            ),
        ],
        affectedFolderPaths: ["smb://nas.local/Media/Show"]
    )
    #expect(throws: LibraryRenameError.invalidCharacters) {
        try renamer.perform(plan)
    }
    // Step 1 moved forward, step 2 rejected, then step 1 restored back.
    #expect(smbBackend.renames.count == 3)
    #expect(smbBackend.renames[2].old == "Show/EP01?.mkv")
    #expect(smbBackend.renames[2].new == "Show/EP01.mkv")
}

@Test
func pathRewritingKeepsEachPathsOwnForm() {
    #expect(LibraryRenamer.rewrite("/private/var/x/Show/EP01.mkv", from: "/var/x/Show", to: "/var/x/Show Renamed") == "/private/var/x/Show Renamed/EP01.mkv")
    #expect(LibraryRenamer.rewrite("/var/x/Show", from: "/private/var/x/Show", to: "/private/var/x/New") == "/var/x/New")
    #expect(LibraryRenamer.rewrite("/Volumes/A/Show/EP01.mkv", from: "/Volumes/A/Show", to: "/Volumes/A/New") == "/Volumes/A/New/EP01.mkv")
    #expect(LibraryRenamer.rewrite("/Volumes/A/Showcase/EP01.mkv", from: "/Volumes/A/Show", to: "/Volumes/A/New") == nil)
}

@Test
func renamingLocalSubfolderToComposedKanaNormalizesPathAndAllowsSubsequentRenameAndRemoval() throws {
    let fixture = try RenameFixture()
    defer { fixture.cleanUp() }
    try fixture.index()
    let renamer = LibraryRenamer(database: fixture.database)

    let firstPlan = try renamer.checkConflicts(
        .folder(path: fixture.show.path, newName: "机动战士ガンダム")
    )
    try renamer.perform(firstPlan)
    let firstRenamedPath = firstPlan.steps[0].newPath

    let secondPlan = try renamer.checkConflicts(
        .folder(path: firstRenamedPath, newName: "机动战士ガンダムガ")
    )
    try renamer.perform(secondPlan)
    let secondRenamedPath = secondPlan.steps[0].newPath

    let libraryDatabase = try LibraryDatabase(path: fixture.databaseURL)
    let detail = try libraryDatabase.fileDetailFolderInfo(for: secondRenamedPath, isRootFolder: false)
    #expect(detail.videoCount == 2)
    #expect(detail.addedAt != nil)

    _ = try fixture.database.removeIndexedFolder(fixture.root)
    #expect(try fixture.database.subtitleFiles().isEmpty)
}

@Test
func fileGroupAndFolderRenamePreserveHDRMetadata() throws {
    let fixture = try RenameFixture()
    defer { fixture.cleanUp() }
    try fixture.index()

    let oldVideo = try fixture.storedVideoPath("EP01.mkv")
    let expectedHDR = VideoHDRMetadata(
        standards: [.dolbyVision, .hdr10],
        dolbyVisionProfile: 8,
        dolbyVisionCompatibilityID: 1,
        colorPrimaries: "bt2020",
        transferFunction: "smpte2084",
        masteringDisplayPrimaries: "bt2020",
        masteringDisplayMinLuminance: 0.0001,
        masteringDisplayMaxLuminance: 1000.0,
        maxCLL: 950,
        maxFALL: 210
    )
    let library = try LibraryDatabase(path: fixture.databaseURL)
    try library.updateVideoMetadata(
        videoFile: URL(fileURLWithPath: oldVideo),
        duration: 140.0,
        videoWidth: 3840,
        videoHeight: 2160,
        frameRate: 23.976,
        videoCodec: "hevc",
        videoBitDepth: 10,
        videoPixelFormat: "yuv420p10le",
        containerFormat: "mkv",
        hdrMetadata: expectedHDR,
        audioTracks: []
    )

    let renamer = LibraryRenamer(database: fixture.database)
    try renamer.perform(try renamer.checkConflicts(.fileGroup(videoPath: oldVideo, newBaseName: "EP09")))
    let renamedEpisodePath = oldVideo.replacingOccurrences(of: "EP01.mkv", with: "EP09.mkv")
    let renamedVideoInfo = try library.fileDetailPairedItems(forVideoPath: renamedEpisodePath).compactMap {
        if case .video(let info) = $0 { return info }
        return nil
    }.first
    #expect(renamedVideoInfo?.hdrMetadata == expectedHDR)

    let folderPlan = try renamer.checkConflicts(.folder(path: fixture.show.path, newName: "Show HDR"))
    try renamer.perform(folderPlan)
    let movedEpisodePath = renamedEpisodePath.replacingOccurrences(of: "/Show/", with: "/Show HDR/")
    let movedVideoInfo = try library.fileDetailPairedItems(forVideoPath: movedEpisodePath).compactMap {
        if case .video(let info) = $0 { return info }
        return nil
    }.first
    #expect(movedVideoInfo?.hdrMetadata == expectedHDR)
}

@Test
func splitVideoFileNamePreservesOneOrTwoSuffixLevelsAlignedWithSubtitles() {
    #expect(
        LibraryFileGroupNaming.splitVideoFileName(
            videoName: "VeryLongTitle.EP01.1080p.mkv",
            subtitleNames: ["VeryLongTitle.EP01.1080p.chs.ass"]
        ) == .init(baseName: "VeryLongTitle.EP01.1080p", preservedSuffix: ".mkv")
    )
    #expect(
        LibraryFileGroupNaming.splitVideoFileName(
            videoName: "VeryLongTitle.EP01.bdrip.mkv",
            subtitleNames: ["VeryLongTitle.EP01.chs.ass"]
        ) == .init(baseName: "VeryLongTitle.EP01", preservedSuffix: ".bdrip.mkv")
    )
    #expect(
        LibraryFileGroupNaming.splitVideoFileName(
            videoName: "Show.EP01.bdrip.mkv",
            subtitleNames: ["Show.EP01.bdrip.en.srt", "Show.EP01.zh.ass"]
        ) == .init(baseName: "Show.EP01", preservedSuffix: ".bdrip.mkv")
    )
    #expect(
        LibraryFileGroupNaming.splitVideoFileName(
            videoName: "Unpaired.EP01.bdrip.mkv",
            subtitleNames: []
        ) == .init(baseName: "Unpaired.EP01.bdrip", preservedSuffix: ".mkv")
    )
    #expect(
        LibraryFileGroupNaming.splitVideoFileName(
            videoName: "PlainTitleWithoutExtension",
            subtitleNames: []
        ) == .init(baseName: "PlainTitleWithoutExtension", preservedSuffix: "")
    )
}

