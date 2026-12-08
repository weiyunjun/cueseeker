import Darwin
import Foundation
import Testing
import CueSeekerCore

@Test
func matchesSameDirectoryVideoByBaseName() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerVideoMatcherTests-\(UUID().uuidString)")

    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let subtitle = root.appendingPathComponent("Movie.srt")
    let video = root.appendingPathComponent("Movie.mkv")
    try "".write(to: subtitle, atomically: true, encoding: .utf8)
    try Data().write(to: video)

    defer {
        try? FileManager.default.removeItem(at: root)
    }

    let matcher = VideoMatcher()

    #expect(try matcher.matchingVideo(for: subtitle) == video)
}

@Test
func batchMatchingPreservesPerSubtitleMatchingRules() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerVideoMatcherTests-\(UUID().uuidString)")
    let nested = root.appendingPathComponent("Nested")

    try FileManager.default.createDirectory(
        at: nested,
        withIntermediateDirectories: true
    )
    let firstSubtitle = root.appendingPathComponent("First.srt")
    let firstVideo = root.appendingPathComponent("First.mkv")
    let secondSubtitle = root.appendingPathComponent("Second.commentary.ass")
    let secondVideo = root.appendingPathComponent("Second.mp4")
    let nestedSubtitle = nested.appendingPathComponent("Third.ass")
    let nestedVideo = nested.appendingPathComponent("Third.mov")
    for subtitle in [firstSubtitle, secondSubtitle, nestedSubtitle] {
        try "".write(to: subtitle, atomically: true, encoding: .utf8)
    }
    for video in [firstVideo, secondVideo, nestedVideo] {
        try Data().write(to: video)
    }

    defer {
        try? FileManager.default.removeItem(at: root)
    }

    let matches = try VideoMatcher().matchingVideos(
        for: [firstSubtitle, secondSubtitle, nestedSubtitle]
    )

    #expect(matches[firstSubtitle] == firstVideo)
    #expect(matches[secondSubtitle] == secondVideo)
    #expect(matches[nestedSubtitle] == nestedVideo)
}

@Test
func matchesVideoAfterFinalBasenameSuffixRemoval() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerVideoMatcherTests-\(UUID().uuidString)")

    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let subtitle = root.appendingPathComponent("Movie.commentary.srt")
    let video = root.appendingPathComponent("Movie.mp4")
    try "".write(to: subtitle, atomically: true, encoding: .utf8)
    try Data().write(to: video)

    defer {
        try? FileManager.default.removeItem(at: root)
    }

    let matcher = VideoMatcher()

    #expect(try matcher.matchingVideo(for: subtitle) == video)
}

@Test
func prefersCompleteBasenameAcrossVideoExtensions() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerVideoMatcherTests-\(UUID().uuidString)")

    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let subtitle = root.appendingPathComponent("Movie.commentary.ass")
    let exactVideo = root.appendingPathComponent("Movie.commentary.mov")
    let fallbackVideo = root.appendingPathComponent("Movie.mkv")
    try "".write(to: subtitle, atomically: true, encoding: .utf8)
    try Data().write(to: exactVideo)
    try Data().write(to: fallbackVideo)

    defer {
        try? FileManager.default.removeItem(at: root)
    }

    let matcher = VideoMatcher()

    #expect(try matcher.matchingVideo(for: subtitle) == exactVideo)
}

@Test
func matchesVideoAfterVideoFinalBasenameSuffixRemoval() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerVideoMatcherTests-\(UUID().uuidString)")

    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let subtitle = root.appendingPathComponent("Movie.ass")
    let longerVideo = root.appendingPathComponent("Movie.commentary.mp4")
    try "".write(to: subtitle, atomically: true, encoding: .utf8)
    try Data().write(to: longerVideo)

    defer {
        try? FileManager.default.removeItem(at: root)
    }

    let matcher = VideoMatcher()

    #expect(try matcher.matchingVideo(for: subtitle) == longerVideo)
}

@Test
func matchesVideoAfterSubtitleAndVideoFinalBasenameSuffixRemoval() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerVideoMatcherTests-\(UUID().uuidString)")

    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let subtitle = root.appendingPathComponent("Movie.SC.ass")
    let video = root.appendingPathComponent("Movie.TC.mkv")
    try "".write(to: subtitle, atomically: true, encoding: .utf8)
    try Data().write(to: video)

    defer {
        try? FileManager.default.removeItem(at: root)
    }

    let matcher = VideoMatcher()

    #expect(try matcher.matchingVideo(for: subtitle) == video)
}

@Test
func prefersEarlierNameMatchBeforeVideoExtensionPriority() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerVideoMatcherTests-\(UUID().uuidString)")

    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let subtitle = root.appendingPathComponent("Movie.SC.ass")
    let earlierNameMatch = root.appendingPathComponent("Movie.SC.commentary.mov")
    let laterNameMatch = root.appendingPathComponent("Movie.mkv")
    try "".write(to: subtitle, atomically: true, encoding: .utf8)
    try Data().write(to: earlierNameMatch)
    try Data().write(to: laterNameMatch)

    defer {
        try? FileManager.default.removeItem(at: root)
    }

    let matcher = VideoMatcher()

    #expect(try matcher.matchingVideo(for: subtitle) == earlierNameMatch)
}

@Test
func prefersRequiredVideoExtensionOrderWithinNameMatch() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerVideoMatcherTests-\(UUID().uuidString)")

    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let subtitle = root.appendingPathComponent("Movie.ass")
    let preferredVideo = root.appendingPathComponent("Movie.mkv")
    let otherVideo = root.appendingPathComponent("Movie.mp4")
    try "".write(to: subtitle, atomically: true, encoding: .utf8)
    try Data().write(to: preferredVideo)
    try Data().write(to: otherVideo)

    defer {
        try? FileManager.default.removeItem(at: root)
    }

    let matcher = VideoMatcher()

    #expect(try matcher.matchingVideo(for: subtitle) == preferredVideo)
    #expect(
        VideoMatcher.defaultVideoExtensions
            == [
                "mkv", "mp4", "webm", "flv", "avi", "mov",
                "ts", "m2ts", "mts", "m4v", "rmvb", "rm",
                "wmv", "mpg", "mpeg", "vob", "asf", "f4v",
                "ogv", "3gp"
            ]
    )
}

@Test
func matchesExtendedVideoFormatsInPriorityOrder() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerVideoMatcherTests-\(UUID().uuidString)")

    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let subtitle = root.appendingPathComponent("Episode.srt")
    let tsVideo = root.appendingPathComponent("Episode.ts")
    let rmvbVideo = root.appendingPathComponent("Episode.rmvb")
    let threeGPVideo = root.appendingPathComponent("Episode.3gp")
    try "".write(to: subtitle, atomically: true, encoding: .utf8)
    for video in [tsVideo, rmvbVideo, threeGPVideo] {
        try Data().write(to: video)
    }

    defer {
        try? FileManager.default.removeItem(at: root)
    }

    let matcher = VideoMatcher()
    #expect(try matcher.matchingVideo(for: subtitle) == tsVideo)

    try FileManager.default.removeItem(at: tsVideo)
    #expect(try matcher.matchingVideo(for: subtitle) == rmvbVideo)

    try FileManager.default.removeItem(at: rmvbVideo)
    #expect(try matcher.matchingVideo(for: subtitle) == threeGPVideo)
}

@Test
func matchesFLVAndCaseInsensitiveVideoExtension() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerVideoMatcherTests-\(UUID().uuidString)")

    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let flvSubtitle = root.appendingPathComponent("First.ass")
    let flvVideo = root.appendingPathComponent("First.FLV")
    let mkvSubtitle = root.appendingPathComponent("Second.srt")
    let mkvVideo = root.appendingPathComponent("Second.MKV")
    try "".write(to: flvSubtitle, atomically: true, encoding: .utf8)
    try Data().write(to: flvVideo)
    try "".write(to: mkvSubtitle, atomically: true, encoding: .utf8)
    try Data().write(to: mkvVideo)

    defer {
        try? FileManager.default.removeItem(at: root)
    }

    let matcher = VideoMatcher()

    #expect(try matcher.matchingVideo(for: flvSubtitle) == flvVideo)
    #expect(try matcher.matchingVideo(for: mkvSubtitle) == mkvVideo)
}

@Test
func matchesCanonicallyEquivalentUnicodeNames() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerVideoMatcherTests-\(UUID().uuidString)")

    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let subtitle = root.appendingPathComponent("Cafe\u{301}.ass")
    let video = root.appendingPathComponent("Caf\u{00E9}.mkv")
    try "".write(to: subtitle, atomically: true, encoding: .utf8)
    try Data().write(to: video)

    defer {
        try? FileManager.default.removeItem(at: root)
    }

    let matcher = VideoMatcher()

    #expect(try matcher.matchingVideo(for: subtitle) == video)
}

@Test
func candidateBasenamesRemoveOnlyTheFinalSuffix() {
    #expect(VideoMatcher.candidateBaseNames(for: "Movie") == ["Movie"])
    #expect(VideoMatcher.candidateBaseNames(for: "Movie.commentary") == ["Movie.commentary", "Movie"])
    #expect(VideoMatcher.candidateBaseNames(for: "Movie.cut.commentary") == ["Movie.cut.commentary", "Movie.cut"])
}

@Test
func returnsNilWhenNoMatchingVideoExists() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerVideoMatcherTests-\(UUID().uuidString)")

    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let subtitle = root.appendingPathComponent("Movie.srt")
    try "".write(to: subtitle, atomically: true, encoding: .utf8)

    defer {
        try? FileManager.default.removeItem(at: root)
    }

    let matcher = VideoMatcher()

    #expect(try matcher.matchingVideo(for: subtitle) == nil)
}

@Test
func returnsOrderedCandidateVideosAcrossExtensionsAndTiers() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerVideoCandidates-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.removeItem(at: root)
    }

    let subtitle = root.appendingPathComponent("Episode.en.srt")
    let exactMP4 = root.appendingPathComponent("Episode.en.mp4")
    let mkv = root.appendingPathComponent("Episode.mkv")
    let mp4 = root.appendingPathComponent("Episode.mp4")
    let avi = root.appendingPathComponent("Episode.avi")
    try "".write(to: subtitle, atomically: true, encoding: .utf8)
    try Data([1]).write(to: exactMP4)
    try Data([1]).write(to: mkv)
    try Data([1]).write(to: mp4)
    try Data([1]).write(to: avi)

    let candidates = try VideoMatcher().matchingVideoCandidates(for: subtitle)
    #expect(candidates.map(\.lastPathComponent) == [
        "Episode.en.mp4",
        "Episode.mkv",
        "Episode.mp4",
        "Episode.avi"
    ])
}

@Test
func skipsNonBlockingPermissionFailureAndThrowsBlockingDiskIOError() throws {
    let root = URL(fileURLWithPath: "/Video Directory Failure")
    let subtitle = root.appendingPathComponent("Episode.srt")

    let permissionMatcher = VideoMatcher(
        fileManager: FailingVideoFileManager(
            directoryPath: root.path,
            error: CocoaError(.fileReadNoPermission)
        )
    )
    #expect(try permissionMatcher.matchingVideos(for: [subtitle]).isEmpty)

    let ioMatcher = VideoMatcher(
        fileManager: FailingVideoFileManager(
            directoryPath: root.path,
            error: NSError(domain: NSPOSIXErrorDomain, code: Int(EIO))
        )
    )
    #expect(throws: SubtitleFileScanningError.diskIOError(root.path)) {
        try ioMatcher.matchingVideos(for: [subtitle])
    }
}

@Test
func skipsUnreadableVideoMetadataAndThrowsOnDiskIOError() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerVideoMetadataFailure-\(UUID().uuidString)")
    let subtitle = root.appendingPathComponent("Episode.srt")
    let video = root.appendingPathComponent("Episode.mkv")
    defer {
        try? FileManager.default.removeItem(at: root)
    }
    try FileManager.default.createDirectory(
        at: root,
        withIntermediateDirectories: true
    )
    try "".write(to: subtitle, atomically: true, encoding: .utf8)
    try Data([1]).write(to: video)

    let noPermMatcher = VideoMatcher(
        fileManager: FailingVideoFileManager(
            metadataPath: video.path,
            error: CocoaError(.fileReadNoPermission)
        )
    )
    #expect(try noPermMatcher.matchingVideos(for: [subtitle]).isEmpty)

    let ioMatcher = VideoMatcher(
        fileManager: FailingVideoFileManager(
            metadataPath: video.path,
            error: NSError(domain: NSPOSIXErrorDomain, code: Int(EIO))
        )
    )
    #expect(throws: SubtitleFileScanningError.diskIOError(video.path)) {
        try ioMatcher.matchingVideos(for: [subtitle])
    }
}

private final class FailingVideoFileManager: FileManager, @unchecked Sendable {
    private let directoryPath: String?
    private let metadataPath: String?
    private let error: Error

    init(
        directoryPath: String? = nil,
        metadataPath: String? = nil,
        error: Error = CocoaError(.fileReadNoPermission)
    ) {
        self.directoryPath = directoryPath
        self.metadataPath = metadataPath
        self.error = error
        super.init()
    }

    override func contentsOfDirectory(
        at url: URL,
        includingPropertiesForKeys keys: [URLResourceKey]?,
        options mask: FileManager.DirectoryEnumerationOptions = []
    ) throws -> [URL] {
        if url.path == directoryPath {
            throw error
        }
        return try super.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: keys,
            options: mask
        )
    }

    override func attributesOfItem(
        atPath path: String
    ) throws -> [FileAttributeKey: Any] {
        if URL(fileURLWithPath: path).lastPathComponent
            == metadataPath.map({ URL(fileURLWithPath: $0).lastPathComponent })
        {
            throw error
        }
        return try super.attributesOfItem(atPath: path)
    }
}

@Test
func nameListMatchingFollowsTheDirectoryRules() {
    let matches = VideoMatcher().matchingVideoNames(
        subtitleFileNames: ["First.srt", "Second.commentary.ass", "Orphan.srt"],
        among: ["First.srt", "First.mkv", "Second.commentary.ass", "Second.mp4", "Orphan.srt", "Notes.txt"]
    )

    #expect(matches == ["First.srt": "First.mkv", "Second.commentary.ass": "Second.mp4"])
}
