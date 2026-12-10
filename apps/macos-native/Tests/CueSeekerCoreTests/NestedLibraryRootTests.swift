import Foundation
import Testing
@testable import CueSeekerCore

private let seasonOne = URL(fileURLWithPath: "/Media/Show/Season 1")
private let show = URL(fileURLWithPath: "/Media/Show")
private let other = URL(fileURLWithPath: "/Media/Other")

@Test
func rootGroupsStandWhereTheirEarliestRootStands() {
    // Added in the order Season 1, Other, Show: Show holds Season 1, so its
    // group takes Season 1's place ahead of Other.
    #expect(
        LibraryRootGroups.representatives(of: [seasonOne, other, show])
            == [show, other]
    )
    #expect(LibraryRootGroups.coveringRoot(of: seasonOne, in: [seasonOne, show]) == show)
    #expect(LibraryRootGroups.coveringRoot(of: show, in: [seasonOne]) == nil)
    #expect(
        LibraryRootGroups.representatives(inside: show, of: [seasonOne, other])
            == [seasonOne]
    )
}

@Test
func rootGroupsCompareWholePathComponents() {
    let showExtra = URL(fileURLWithPath: "/Media/Show Extra")

    #expect(!LibraryRootGroups.holds(show, showExtra))
    #expect(LibraryRootGroups.holds(show, seasonOne))
    #expect(LibraryRootGroups.holds(show, show))
    #expect(LibraryRootGroups.representatives(of: [show, showExtra]) == [show, showExtra])
}

/// Adding a folder that holds an indexed root folds that root into it without
/// parsing its files again, and removing the outer folder while the inner one
/// stays hands the inner files back with the same rows.
@Test
func anOuterRootAdoptsAndReturnsTheRootItHolds() throws {
    let container = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerNestedRoots-\(UUID().uuidString)")
    let outer = container.appendingPathComponent("Show", isDirectory: true)
    let inner = outer.appendingPathComponent("Season 1", isDirectory: true)
    let sibling = outer.appendingPathComponent("Season 2", isDirectory: true)
    let databaseURL = temporaryDatabaseURL()
    defer {
        try? FileManager.default.removeItem(at: container)
        removeTemporaryDatabase(at: databaseURL)
    }
    try writeEpisode(named: "Inner", text: "inner line", in: inner)
    try writeEpisode(named: "Sibling", text: "sibling line", in: sibling)
    try DatabaseBootstrap.prepare(at: databaseURL)
    let database = try IndexingDatabase(path: databaseURL)

    _ = try SubtitleIndexer().index(folder: inner, into: database)
    let innerSubtitle = try #require(try database.subtitleFiles().first?.subtitlePath)
    let innerSubtitleID = try #require(try sqliteRowID(
        table: "subtitle_files",
        pathColumn: "subtitle_path",
        path: innerSubtitle,
        databaseURL: databaseURL
    ))

    let outerResult = try SubtitleIndexer().index(folder: outer, into: database)

    #expect(outerResult.indexedSubtitleFiles == 1)
    #expect(outerResult.skippedUnchangedSubtitleFiles == 1)
    #expect(try database.libraryPathRecords().map(\.rootURL.path) == [outer.standardizedFileURL.path])
    #expect(try relativePath(of: innerSubtitle, in: databaseURL) == "Season 1/Inner.srt")
    #expect(try sqliteRowID(
        table: "subtitle_files",
        pathColumn: "subtitle_path",
        path: innerSubtitle,
        databaseURL: databaseURL
    ) == innerSubtitleID)

    let removal = try database.removeIndexedFolder(
        outer,
        keepingNestedRoots: [inner],
        selectedRoots: [inner, outer]
    )

    #expect(removal.didRemoveIndexedContent)
    #expect(removal.removedFolderCount == 1)
    #expect(removal.removedVideoCount == 1)
    #expect(removal.removedSubtitleCount == 1)
    #expect(removal.changeDetails.removedFolders == [sibling.standardizedFileURL.path])
    #expect(removal.changeDetails.removedVideos == [sibling.standardizedFileURL.appendingPathComponent("Sibling.mkv").path])
    #expect(removal.changeDetails.removedSubtitles == [sibling.standardizedFileURL.appendingPathComponent("Sibling.srt").path])
    #expect(removal.changeDetails.addedFolders.isEmpty)
    #expect(removal.changeDetails.addedVideos.isEmpty)
    #expect(removal.changeDetails.modifiedVideos.isEmpty)
    #expect(removal.changeDetails.addedSubtitles.isEmpty)
    #expect(removal.changeDetails.modifiedSubtitles.isEmpty)
    #expect(try database.libraryPathRecords().map(\.rootURL.path) == [inner.standardizedFileURL.path])
    #expect(try relativePath(of: innerSubtitle, in: databaseURL) == "Inner.srt")
    #expect(try sqliteRowID(
        table: "subtitle_files",
        pathColumn: "subtitle_path",
        path: innerSubtitle,
        databaseURL: databaseURL
    ) == innerSubtitleID)
    #expect(try database.subtitleFiles().map(\.subtitlePath) == [innerSubtitle])
}

@Test
func removeIndexedFolderExcludesKeptNestedRootsAndSortsRemovedPathsByPreRemovalRoots() throws {
    let container = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerNestedRemovalDetails-\(UUID().uuidString)")
    let outer = container.appendingPathComponent("Outer", isDirectory: true).standardizedFileURL
    let keptInner = outer.appendingPathComponent("Kept", isDirectory: true).standardizedFileURL
    let sub2 = outer.appendingPathComponent("Season 2", isDirectory: true).standardizedFileURL
    let sub10 = outer.appendingPathComponent("Season 10", isDirectory: true).standardizedFileURL
    let shallowExtra = outer.appendingPathComponent("Extra", isDirectory: true).standardizedFileURL
    let deepExtra = outer.appendingPathComponent("Nested/Extra", isDirectory: true).standardizedFileURL
    let onlyNestedOuter = container.appendingPathComponent("OnlyNested", isDirectory: true).standardizedFileURL
    let onlyNestedInner = onlyNestedOuter.appendingPathComponent("Inner", isDirectory: true).standardizedFileURL
    let databaseURL = temporaryDatabaseURL()
    defer {
        try? FileManager.default.removeItem(at: container)
        removeTemporaryDatabase(at: databaseURL)
    }

    try writeEpisode(named: "RootEp", text: "root", in: outer)
    try writeEpisode(named: "KeptEp", text: "kept", in: keptInner)
    try writeEpisode(named: "EP2", text: "s2", in: sub2)
    try writeEpisode(named: "EP10", text: "s10", in: sub10)
    try writeEpisode(named: "Shallow", text: "shallow", in: shallowExtra)
    try writeEpisode(named: "Deep", text: "deep", in: deepExtra)
    try writeEpisode(named: "OnlyInner", text: "inner", in: onlyNestedInner)

    try DatabaseBootstrap.prepare(at: databaseURL)
    let database = try IndexingDatabase(path: databaseURL)
    _ = try SubtitleIndexer().index(folder: keptInner, into: database)
    _ = try SubtitleIndexer().index(folder: outer, into: database)
    _ = try SubtitleIndexer().index(folder: onlyNestedOuter, into: database)

    // Removing Outer while keeping Kept excludes Kept and sorts removed folders/files naturally under pre-removal roots.
    let removal = try database.removeIndexedFolder(
        outer,
        keepingNestedRoots: [keptInner],
        selectedRoots: [outer, keptInner]
    )
    #expect(removal.didRemoveIndexedContent)
    #expect(removal.removedFolderCount == 5)
    #expect(removal.removedVideoCount == 5)
    #expect(removal.removedSubtitleCount == 5)
    #expect(removal.changeDetails.removedFolders == [
        shallowExtra.path,
        deepExtra.path,
        outer.path,
        sub2.path,
        sub10.path
    ])
    #expect(removal.changeDetails.removedVideos == [
        shallowExtra.appendingPathComponent("Shallow.mkv").path,
        deepExtra.appendingPathComponent("Deep.mkv").path,
        outer.appendingPathComponent("RootEp.mkv").path,
        sub2.appendingPathComponent("EP2.mkv").path,
        sub10.appendingPathComponent("EP10.mkv").path
    ])
    #expect(removal.changeDetails.removedSubtitles == [
        shallowExtra.appendingPathComponent("Shallow.srt").path,
        deepExtra.appendingPathComponent("Deep.srt").path,
        outer.appendingPathComponent("RootEp.srt").path,
        sub2.appendingPathComponent("EP2.srt").path,
        sub10.appendingPathComponent("EP10.srt").path
    ])
    #expect(!removal.changeDetails.removedFolders.contains(keptInner.path))

    // Removing an outer folder whose entire indexed content belongs to a kept nested root yields zero counts.
    let zeroRemoval = try database.removeIndexedFolder(
        onlyNestedOuter,
        keepingNestedRoots: [onlyNestedInner],
        selectedRoots: [onlyNestedOuter, onlyNestedInner]
    )
    #expect(!zeroRemoval.didRemoveIndexedContent)
    #expect(zeroRemoval.removedFolderCount == 0)
    #expect(zeroRemoval.removedVideoCount == 0)
    #expect(zeroRemoval.removedSubtitleCount == 0)
    #expect(zeroRemoval.changeDetails == TaskIndexChangeDetails())
}

private func writeEpisode(named name: String, text: String, in folder: URL) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try """
    1
    00:00:01,000 --> 00:00:02,000
    \(text)

    """.write(
        to: folder.appendingPathComponent("\(name).srt"),
        atomically: true,
        encoding: .utf8
    )
    try Data([0]).write(to: folder.appendingPathComponent("\(name).mkv"))
}

private func relativePath(of subtitlePath: String, in databaseURL: URL) throws -> String? {
    try sqliteStringValue(
        at: databaseURL,
        sql: "SELECT relative_path FROM subtitle_files WHERE subtitle_path = '\(subtitlePath)';"
    )
}
