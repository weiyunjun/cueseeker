import Foundation

public struct LibraryVideo: Equatable, Sendable, Identifiable {
    public let videoFileID: Int64?
    public let subtitleFileID: Int64?
    public let videoPath: String
    public let videoName: String
    public let duration: Double?
    public let subtitlePath: String
    public let subtitleFormat: SubtitleFormat

    public var id: String {
        videoPath
    }

    public init(
        videoFileID: Int64? = nil,
        subtitleFileID: Int64? = nil,
        videoPath: String,
        videoName: String,
        duration: Double?,
        subtitlePath: String,
        subtitleFormat: SubtitleFormat
    ) {
        self.videoFileID = videoFileID
        self.subtitleFileID = subtitleFileID
        self.videoPath = videoPath
        self.videoName = videoName
        self.duration = duration
        self.subtitlePath = subtitlePath
        self.subtitleFormat = subtitleFormat
    }
}

/// One audio stream of a video as Index recorded it. A track is counted from 0
/// among the file's audio streams in file order, the same way playback and
/// Anki export count it.
public struct VideoAudioTrack: Codable, Equatable, Sendable {
    public let language: String?
    public let title: String?
    public let codec: String?
    public let channels: Int?
    public let sampleRate: Int?
    public let bitDepth: Int?

    public init(
        language: String?,
        title: String?,
        codec: String?,
        channels: Int?,
        sampleRate: Int? = nil,
        bitDepth: Int? = nil
    ) {
        self.language = language
        self.title = title
        self.codec = codec
        self.channels = channels
        self.sampleRate = sampleRate
        self.bitDepth = bitDepth
    }

    public var isValidPlaybackTrack: Bool {
        if let channels, channels <= 0 {
            return false
        }
        if let sampleRate, sampleRate <= 0 {
            return false
        }
        let hasNonEmptyCodec = codec?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        if hasNonEmptyCodec && channels == nil && sampleRate == nil {
            return false
        }
        return true
    }
}

/// Supported HDR standards ordered from highest to lowest display priority.
public enum VideoHDRStandard: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case dolbyVision
    case hdr10Plus
    case hdr10
    case hlg

    private var priorityOrder: Int {
        switch self {
        case .dolbyVision: return 0
        case .hdr10Plus: return 1
        case .hdr10: return 2
        case .hlg: return 3
        }
    }

    public static func normalized(_ standards: [VideoHDRStandard]) -> [VideoHDRStandard] {
        var seen = Set<VideoHDRStandard>()
        return standards
            .filter { seen.insert($0).inserted }
            .sorted { $0.priorityOrder < $1.priorityOrder }
    }
}

/// Raw structured HDR metadata probed from a video stream during Index.
/// Contains only protocol/stream values (no pre-rendered localized labels).
public struct VideoHDRMetadata: Codable, Equatable, Sendable {
    public let standards: [VideoHDRStandard]
    public let dolbyVisionProfile: Int?
    public let dolbyVisionCompatibilityID: Int?
    public let colorPrimaries: String?
    public let transferFunction: String?
    public let masteringDisplayPrimaries: String?
    public let masteringDisplayMinLuminance: Double?
    public let masteringDisplayMaxLuminance: Double?
    public let maxCLL: Int?
    public let maxFALL: Int?

    public init(
        standards: [VideoHDRStandard],
        dolbyVisionProfile: Int? = nil,
        dolbyVisionCompatibilityID: Int? = nil,
        colorPrimaries: String? = nil,
        transferFunction: String? = nil,
        masteringDisplayPrimaries: String? = nil,
        masteringDisplayMinLuminance: Double? = nil,
        masteringDisplayMaxLuminance: Double? = nil,
        maxCLL: Int? = nil,
        maxFALL: Int? = nil
    ) {
        self.standards = VideoHDRStandard.normalized(standards)
        self.dolbyVisionProfile = dolbyVisionProfile
        self.dolbyVisionCompatibilityID = dolbyVisionCompatibilityID
        self.colorPrimaries = Self.normalizedToken(colorPrimaries)
        self.transferFunction = Self.normalizedToken(transferFunction)
        self.masteringDisplayPrimaries = Self.normalizedToken(masteringDisplayPrimaries)
        self.masteringDisplayMinLuminance = masteringDisplayMinLuminance
        self.masteringDisplayMaxLuminance = masteringDisplayMaxLuminance
        self.maxCLL = maxCLL
        self.maxFALL = maxFALL
    }

    private static func normalizedToken(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    public var isEmpty: Bool {
        standards.isEmpty
            && dolbyVisionProfile == nil
            && dolbyVisionCompatibilityID == nil
            && colorPrimaries == nil
            && transferFunction == nil
            && masteringDisplayPrimaries == nil
            && masteringDisplayMinLuminance == nil
            && masteringDisplayMaxLuminance == nil
            && maxCLL == nil
            && maxFALL == nil
    }

    public static func decode(jsonString: String?) -> VideoHDRMetadata? {
        guard let jsonString,
              let decoded = try? JSONDecoder().decode(VideoHDRMetadata.self, from: Data(jsonString.utf8))
        else {
            return nil
        }
        return VideoHDRMetadata(
            standards: decoded.standards,
            dolbyVisionProfile: decoded.dolbyVisionProfile,
            dolbyVisionCompatibilityID: decoded.dolbyVisionCompatibilityID,
            colorPrimaries: decoded.colorPrimaries,
            transferFunction: decoded.transferFunction,
            masteringDisplayPrimaries: decoded.masteringDisplayPrimaries,
            masteringDisplayMinLuminance: decoded.masteringDisplayMinLuminance,
            masteringDisplayMaxLuminance: decoded.masteringDisplayMaxLuminance,
            maxCLL: decoded.maxCLL,
            maxFALL: decoded.maxFALL
        )
    }

    public func encodedJSONString() throws -> String? {
        guard !isEmpty else { return nil }
        return String(decoding: try JSONEncoder().encode(self), as: UTF8.self)
    }
}

/// A video's recorded audio tracks and its default audio track.
public struct VideoAudioTracks: Equatable, Sendable {
    public let tracks: [VideoAudioTrack]
    /// Kept as set, even when the recorded tracks no longer reach it.
    public let defaultIndex: Int

    public init(tracks: [VideoAudioTrack], defaultIndex: Int) {
        self.tracks = tracks
        self.defaultIndex = defaultIndex
    }

    /// The default audio track that takes effect: the first track when the
    /// recorded tracks do not reach the one set.
    public var effectiveDefaultIndex: Int {
        tracks.indices.contains(defaultIndex) ? defaultIndex : 0
    }
}

/// One subtitle file matched to a video.
public struct VideoSubtitle: Equatable, Sendable {
    public let subtitleFileID: Int64
    public let subtitlePath: String
    public let format: SubtitleFormat

    public init(subtitleFileID: Int64, subtitlePath: String, format: SubtitleFormat) {
        self.subtitleFileID = subtitleFileID
        self.subtitlePath = subtitlePath
        self.format = format
    }
}

/// A video's subtitles in order and its default subtitle. See
/// `docs/human/requirements/20260918-Feature-In-Video Subtitle Switching And
/// Default Subtitle.md`.
public struct VideoSubtitles: Equatable, Sendable {
    public let subtitles: [VideoSubtitle]
    /// Kept as set, even when that subtitle no longer belongs to the video.
    public let defaultSubtitleFileID: Int64?

    /// Orders the subtitles: those named like the video once each drops its
    /// last extension come first, ass before ssa before srt before vtt; the
    /// rest follow in Finder's file name order. Names compare the way matching
    /// compares them.
    public init(videoPath: String, subtitles: [VideoSubtitle], defaultSubtitleFileID: Int64?) {
        self.subtitles = subtitles.sorted { lhs, rhs in
            Self.compareSubtitles(
                lhsSubtitlePath: lhs.subtitlePath,
                lhsFormat: lhs.format,
                rhsSubtitlePath: rhs.subtitlePath,
                rhsFormat: rhs.format,
                forVideoPath: videoPath
            )
        }
        self.defaultSubtitleFileID = defaultSubtitleFileID
    }

    public static func compareSubtitles(
        lhsSubtitlePath: String,
        lhsFormat: SubtitleFormat,
        rhsSubtitlePath: String,
        rhsFormat: SubtitleFormat,
        forVideoPath videoPath: String
    ) -> Bool {
        let videoName = nameWithoutLastExtension(videoPath)
        let lhsBase = nameWithoutLastExtension(lhsSubtitlePath)
        let rhsBase = nameWithoutLastExtension(rhsSubtitlePath)
        let lhsShares = lhsBase == videoName
        let rhsShares = rhsBase == videoName
        if lhsShares != rhsShares {
            return lhsShares
        }
        if lhsBase.caseInsensitiveCompare(rhsBase) == .orderedSame, lhsFormat != rhsFormat {
            return lhsFormat.sortPriority < rhsFormat.sortPriority
        }
        let baseComparison = MediaSorting.compareNamesNaturally(lhsBase, rhsBase)
        if baseComparison != .orderedSame {
            return baseComparison == .orderedAscending
        }
        return lhsSubtitlePath < rhsSubtitlePath
    }

    /// The default subtitle that takes effect: the first subtitle when none is
    /// set or the one set no longer belongs to the video.
    public var effectiveDefault: VideoSubtitle? {
        subtitles.first { $0.subtitleFileID == defaultSubtitleFileID } ?? subtitles.first
    }

    private static func nameWithoutLastExtension(_ path: String) -> String {
        URL.fromMediaPath(path).deletingPathExtension().lastPathComponent
            .precomposedStringWithCanonicalMapping
    }
}

public enum LibraryCoverStatus: String, Sendable {
    case generated
    case failed
}

public enum LibraryCoverDisplayProfileVersion: Sendable {
    public static let current = 1
}

public struct LibraryCoverEligibleVideo: Equatable, Sendable, Identifiable {
    public let videoFileID: Int64
    public let videoPath: String
    public let videoName: String
    public let fileSize: Int64?
    public let duration: Double?
    public let subtitlePath: String
    public let subtitleFormat: SubtitleFormat
    public let folderPath: String
    public let hasUserCover: Bool

    public init(
        videoFileID: Int64,
        videoPath: String,
        videoName: String,
        fileSize: Int64?,
        duration: Double?,
        subtitlePath: String,
        subtitleFormat: SubtitleFormat,
        folderPath: String,
        hasUserCover: Bool
    ) {
        self.videoFileID = videoFileID
        self.videoPath = videoPath
        self.videoName = videoName
        self.fileSize = fileSize
        self.duration = duration
        self.subtitlePath = subtitlePath
        self.subtitleFormat = subtitleFormat
        self.folderPath = folderPath
        self.hasUserCover = hasUserCover
    }

    public var id: Int64 {
        videoFileID
    }

    var libraryVideo: LibraryVideo {
        LibraryVideo(
            videoFileID: videoFileID,
            videoPath: videoPath,
            videoName: videoName,
            duration: duration,
            subtitlePath: subtitlePath,
            subtitleFormat: subtitleFormat
        )
    }
}

public struct LibraryVideoCover: Equatable, Sendable {
    public let videoFileID: Int64
    public let masterCoverPath: String
    public let displayCoverPath: String?
    public let displayProfileVersion: Int?
    public let sourceTimeMilliseconds: Int
    public let score: Double?
    public let algorithmVersion: Int
    public let generatedFileSize: Int64?
    public let generatedDuration: Double?
    public let status: LibraryCoverStatus
    public let errorMessage: String?
    public let generatedAt: String
}

public struct LibraryUserCover: Equatable, Sendable {
    public let displayCoverPath: String
    public let revision: String
}

public struct LibraryVideoPresentation: Equatable, Sendable, Identifiable {
    public let videoFileID: Int64
    public let subtitleFileID: Int64
    public let videoPath: String
    public let videoName: String
    public let duration: Double?
    public let subtitlePath: String
    public let subtitleFormat: SubtitleFormat
    public let displayTitle: String
    public let fileExtension: String

    public var id: String {
        videoPath
    }

    public var libraryVideo: LibraryVideo {
        LibraryVideo(
            videoFileID: videoFileID,
            subtitleFileID: subtitleFileID,
            videoPath: videoPath,
            videoName: videoName,
            duration: duration,
            subtitlePath: subtitlePath,
            subtitleFormat: subtitleFormat
        )
    }
}

public struct LibraryFolderPresentation: Equatable, Sendable, Identifiable {
    public let folderPath: String
    public let folderTitle: String
    public let videos: [LibraryVideoPresentation]

    public var id: String {
        folderPath
    }
}

public struct LibraryPlaybackHistory: Equatable, Sendable {
    public let videoPath: String
    public let positionMilliseconds: Int
    public let duration: Double?
    public let startedAt: String?
    public let completedAt: String?
    public let updatedAt: String
}

public struct SubtitlePlaybackFinishMetadata: Equatable, Sendable {
    public let primaryStyles: [String]
    public let primaryStyleLastEndMilliseconds: Int?
    public let lastSubtitleEndMilliseconds: Int?

    public init(
        primaryStyles: [String],
        primaryStyleLastEndMilliseconds: Int?,
        lastSubtitleEndMilliseconds: Int?
    ) {
        self.primaryStyles = primaryStyles
        self.primaryStyleLastEndMilliseconds = primaryStyleLastEndMilliseconds
        self.lastSubtitleEndMilliseconds = lastSubtitleEndMilliseconds
    }

    public func finishPointMilliseconds(videoDuration: Double) -> Int? {
        guard videoDuration.isFinite, videoDuration > 0 else {
            return nil
        }

        let videoDurationMilliseconds = Int((videoDuration * 1_000).rounded(.down))
        let thresholdMilliseconds = videoDuration * 1_000 * 0.8

        if let primaryStyleLastEndMilliseconds,
           Double(primaryStyleLastEndMilliseconds) >= thresholdMilliseconds {
            return primaryStyleLastEndMilliseconds
        }

        if let lastSubtitleEndMilliseconds,
           Double(lastSubtitleEndMilliseconds) >= thresholdMilliseconds {
            return lastSubtitleEndMilliseconds
        }

        return videoDurationMilliseconds
    }

    public static func finishPointMilliseconds(
        metadata: SubtitlePlaybackFinishMetadata?,
        videoDuration: Double
    ) -> Int? {
        guard videoDuration.isFinite, videoDuration > 0 else {
            return nil
        }

        guard let metadata else {
            return Int((videoDuration * 1_000).rounded(.down))
        }

        return metadata.finishPointMilliseconds(videoDuration: videoDuration)
    }
}

public enum LibraryWatchState: String, Equatable, Hashable, Sendable {
    case unwatched
    case watching
    case finished

    public init(positionMilliseconds: Int, duration _: Double?) {
        self = max(0, positionMilliseconds) > 0 ? .watching : .unwatched
    }

    public init(
        positionMilliseconds: Int,
        duration _: Double?,
        startedAt: String?,
        completedAt: String?
    ) {
        if completedAt != nil {
            self = .finished
            return
        }

        if startedAt != nil {
            self = .watching
            return
        }

        self = .unwatched
    }
}

public enum SubtitleSearchWatchStateFilter: String, Equatable, Sendable {
    case all
    case onlyFinished
    case watchingAndFinished

    var states: [LibraryWatchState] {
        switch self {
        case .all:
            []
        case .onlyFinished:
            [.finished]
        case .watchingAndFinished:
            [.watching, .finished]
        }
    }
}

public struct RecentLibraryWatchingPresentation: Equatable, Sendable, Identifiable {
    public let videoFileID: Int64
    public let subtitleFileID: Int64
    public let videoPath: String
    public let videoName: String
    public let duration: Double?
    public let subtitlePath: String
    public let subtitleFormat: SubtitleFormat
    public let displayTitle: String
    public let fileExtension: String
    public let folderPath: String
    public let folderTitle: String
    public let episodeNumber: Int
    public let positionMilliseconds: Int
    public let playbackDuration: Double?
    public let startedAt: String?
    public let completedAt: String?
    public let updatedAt: String
    public let coverPath: String?
    public let coverRevision: String?

    public var id: String {
        videoPath
    }

    public var libraryVideo: LibraryVideo {
        LibraryVideo(
            videoFileID: videoFileID,
            subtitleFileID: subtitleFileID,
            videoPath: videoPath,
            videoName: videoName,
            duration: duration,
            subtitlePath: subtitlePath,
            subtitleFormat: subtitleFormat
        )
    }

    public var watchState: LibraryWatchState {
        LibraryWatchState(
            positionMilliseconds: positionMilliseconds,
            duration: playbackDuration ?? duration,
            startedAt: startedAt,
            completedAt: completedAt
        )
    }

    public func replacingCover(path: String, revision: String) -> Self {
        Self(
            videoFileID: videoFileID,
            subtitleFileID: subtitleFileID,
            videoPath: videoPath,
            videoName: videoName,
            duration: duration,
            subtitlePath: subtitlePath,
            subtitleFormat: subtitleFormat,
            displayTitle: displayTitle,
            fileExtension: fileExtension,
            folderPath: folderPath,
            folderTitle: folderTitle,
            episodeNumber: episodeNumber,
            positionMilliseconds: positionMilliseconds,
            playbackDuration: playbackDuration,
            startedAt: startedAt,
            completedAt: completedAt,
            updatedAt: updatedAt,
            coverPath: path,
            coverRevision: revision
        )
    }
}

public struct CompleteLibraryVideoPresentation: Equatable, Sendable, Identifiable {
    public let videoFileID: Int64
    public let subtitleFileID: Int64
    public let videoPath: String
    public let videoName: String
    public let fileSize: Int64?
    public let videoCodec: String?
    public let videoWidth: Int?
    public let videoHeight: Int?
    public let frameRate: Double?
    public let duration: Double?
    public let subtitlePath: String
    public let subtitleFormat: SubtitleFormat
    public let displayTitle: String
    public let fileExtension: String
    public let episodeNumber: Int
    public let positionMilliseconds: Int
    public let playbackDuration: Double?
    public let startedAt: String?
    public let completedAt: String?
    public let historyUpdatedAt: String?
    public let coverPath: String?
    public let coverRevision: String?

    public var id: String {
        videoPath
    }

    public var libraryVideo: LibraryVideo {
        LibraryVideo(
            videoFileID: videoFileID,
            subtitleFileID: subtitleFileID,
            videoPath: videoPath,
            videoName: videoName,
            duration: duration,
            subtitlePath: subtitlePath,
            subtitleFormat: subtitleFormat
        )
    }

    public var watchState: LibraryWatchState {
        LibraryWatchState(
            positionMilliseconds: positionMilliseconds,
            duration: playbackDuration ?? duration,
            startedAt: startedAt,
            completedAt: completedAt
        )
    }

    public func replacingCover(path: String, revision: String) -> Self {
        Self(
            videoFileID: videoFileID,
            subtitleFileID: subtitleFileID,
            videoPath: videoPath,
            videoName: videoName,
            fileSize: fileSize,
            videoCodec: videoCodec,
            videoWidth: videoWidth,
            videoHeight: videoHeight,
            frameRate: frameRate,
            duration: duration,
            subtitlePath: subtitlePath,
            subtitleFormat: subtitleFormat,
            displayTitle: displayTitle,
            fileExtension: fileExtension,
            episodeNumber: episodeNumber,
            positionMilliseconds: positionMilliseconds,
            playbackDuration: playbackDuration,
            startedAt: startedAt,
            completedAt: completedAt,
            historyUpdatedAt: historyUpdatedAt,
            coverPath: path,
            coverRevision: revision
        )
    }

    public func replacingPlaybackHistory(_ history: LibraryPlaybackHistory?) -> Self {
        Self(
            videoFileID: videoFileID,
            subtitleFileID: subtitleFileID,
            videoPath: videoPath,
            videoName: videoName,
            fileSize: fileSize,
            videoCodec: videoCodec,
            videoWidth: videoWidth,
            videoHeight: videoHeight,
            frameRate: frameRate,
            duration: duration,
            subtitlePath: subtitlePath,
            subtitleFormat: subtitleFormat,
            displayTitle: displayTitle,
            fileExtension: fileExtension,
            episodeNumber: episodeNumber,
            positionMilliseconds: history?.positionMilliseconds ?? 0,
            playbackDuration: history?.duration,
            startedAt: history?.startedAt,
            completedAt: history?.completedAt,
            historyUpdatedAt: history?.updatedAt,
            coverPath: coverPath,
            coverRevision: coverRevision
        )
    }
}

public struct CompleteLibraryFolderSummaryPresentation: Equatable, Sendable, Identifiable {
    public let folderPath: String
    public let folderTitle: String
    public let coverPath: String?
    public let coverRevision: String?
    public let episodeCount: Int
    public let subtitleCount: Int
    public let indexedAt: String?

    public var id: String {
        folderPath
    }

    public init(
        folderPath: String,
        folderTitle: String,
        coverPath: String?,
        coverRevision: String?,
        episodeCount: Int,
        subtitleCount: Int = 0,
        indexedAt: String? = nil
    ) {
        self.folderPath = folderPath
        self.folderTitle = folderTitle
        self.coverPath = coverPath
        self.coverRevision = coverRevision
        self.episodeCount = episodeCount
        self.subtitleCount = subtitleCount
        self.indexedAt = indexedAt
    }

    public func replacingCover(path: String, revision: String) -> Self {
        Self(
            folderPath: folderPath,
            folderTitle: folderTitle,
            coverPath: path,
            coverRevision: revision,
            episodeCount: episodeCount,
            subtitleCount: subtitleCount,
            indexedAt: indexedAt
        )
    }
}

public enum OverviewNameSearchMatcher {
    public static func matches(_ candidate: String, query: String) -> Bool {
        let normalizedQuery = SearchQueryPlanner.normalizeQuery(query)
        guard !normalizedQuery.isEmpty else {
            return true
        }
        return SearchQueryPlanner.matchesNormalized(candidate, normalizedQuery: normalizedQuery)
    }
}

public enum LibrarySortOrder: String, CaseIterable, Identifiable, Sendable {
    case `default` = "default"
    case latestAdded = "latest_added"
    case oldestAdded = "oldest_added"
    case fewestVideos = "fewest_videos"
    case mostVideos = "most_videos"
    case fewestSubtitles = "fewest_subtitles"
    case mostSubtitles = "most_subtitles"

    public var id: String { rawValue }
}

public enum MediaSorting {
    private static let naturalSortLocale = Locale(identifier: "en_US")
    private static let naturalSortOptions = String.Comparator(.localizedStandard).options

    public static func compareNamesNaturally(_ lhs: String, _ rhs: String) -> ComparisonResult {
        lhs.compare(rhs, options: naturalSortOptions, locale: naturalSortLocale)
    }

    public static func folderDisplayName(forPath folderPath: String) -> String {
        RemoteMediaRouter.shared.displayName(for: URL.fromMediaPath(folderPath))
    }

    static func resolvedFolderTitle(forPath folderPath: String, storedTitle: String) -> String {
        if folderPath.isRemoteMediaPath || storedTitle.isEmpty || storedTitle == "/" {
            return folderDisplayName(forPath: folderPath)
        }
        return storedTitle
    }

    public static func compareFolderPaths(
        _ lhsPath: String,
        _ rhsPath: String,
        selectedRoots: [URL] = []
    ) -> ComparisonResult {
        compareFolders(
            lhsPath: lhsPath,
            lhsTitle: folderDisplayName(forPath: lhsPath),
            rhsPath: rhsPath,
            rhsTitle: folderDisplayName(forPath: rhsPath),
            selectedRoots: selectedRoots
        )
    }

    public static func compareFolders(
        lhsPath: String,
        lhsTitle: String,
        rhsPath: String,
        rhsTitle: String,
        selectedRoots: [URL] = []
    ) -> ComparisonResult {
        let titleCompare = compareNamesNaturally(lhsTitle, rhsTitle)
        if titleCompare != .orderedSame {
            return titleCompare
        }
        if lhsPath == rhsPath {
            return .orderedSame
        }

        let lhsLocation = folderLocation(forPath: lhsPath, selectedRoots: selectedRoots)
        let rhsLocation = folderLocation(forPath: rhsPath, selectedRoots: selectedRoots)
        if lhsLocation.rootIndex != rhsLocation.rootIndex {
            return lhsLocation.rootIndex < rhsLocation.rootIndex ? .orderedAscending : .orderedDescending
        }
        if lhsLocation.segments.count != rhsLocation.segments.count {
            return lhsLocation.segments.count < rhsLocation.segments.count ? .orderedAscending : .orderedDescending
        }
        if lhsLocation.segments.count >= 2 {
            for index in stride(from: lhsLocation.segments.count - 2, through: 0, by: -1) {
                let parentCompare = compareNamesNaturally(lhsLocation.segments[index], rhsLocation.segments[index])
                if parentCompare != .orderedSame {
                    return parentCompare
                }
            }
        }
        if lhsPath != rhsPath {
            return lhsPath < rhsPath ? .orderedAscending : .orderedDescending
        }
        return .orderedSame
    }

    public static func compareVideoFiles(
        lhsName: String,
        lhsPath: String,
        rhsName: String,
        rhsPath: String
    ) -> ComparisonResult {
        if lhsPath == rhsPath, !lhsPath.isEmpty {
            return .orderedSame
        }
        let lhsBase = fileNameWithoutLastExtension(lhsName)
        let rhsBase = fileNameWithoutLastExtension(rhsName)
        let baseCompare = compareNamesNaturally(lhsBase, rhsBase)
        if baseCompare != .orderedSame {
            return baseCompare
        }
        let nameCompare = compareNamesNaturally(lhsName, rhsName)
        if nameCompare != .orderedSame {
            return nameCompare
        }
        if lhsPath != rhsPath {
            return lhsPath < rhsPath ? .orderedAscending : .orderedDescending
        }
        return .orderedSame
    }

    public static func compareMediaFilePaths(
        _ lhsPath: String,
        _ rhsPath: String,
        selectedRoots: [URL] = []
    ) -> ComparisonResult {
        if lhsPath == rhsPath {
            return .orderedSame
        }
        let lhsURL = URL.fromMediaPath(lhsPath)
        let rhsURL = URL.fromMediaPath(rhsPath)
        let folderCompare = compareFolderPaths(
            lhsURL.deletingLastPathComponent().mediaPath,
            rhsURL.deletingLastPathComponent().mediaPath,
            selectedRoots: selectedRoots
        )
        if folderCompare != .orderedSame {
            return folderCompare
        }
        return compareVideoFiles(
            lhsName: lhsURL.lastPathComponent,
            lhsPath: lhsPath,
            rhsName: rhsURL.lastPathComponent,
            rhsPath: rhsPath
        )
    }

    public static func compareLibraryVideos(
        _ lhs: LibraryVideo,
        _ rhs: LibraryVideo,
        selectedRoots: [URL] = []
    ) -> Bool {
        let lhsFolderPath = URL.fromMediaPath(lhs.videoPath).deletingLastPathComponent().mediaPath
        let rhsFolderPath = URL.fromMediaPath(rhs.videoPath).deletingLastPathComponent().mediaPath
        let folderCompare = compareFolderPaths(
            lhsFolderPath,
            rhsFolderPath,
            selectedRoots: selectedRoots
        )
        if folderCompare != .orderedSame {
            return folderCompare == .orderedAscending
        }
        return compareVideoFiles(
            lhsName: lhs.videoName,
            lhsPath: lhs.videoPath,
            rhsName: rhs.videoName,
            rhsPath: rhs.videoPath
        ) == .orderedAscending
    }

    public static func compareRecentWatching(
        _ lhs: RecentLibraryWatchingPresentation,
        _ rhs: RecentLibraryWatchingPresentation,
        selectedRoots: [URL] = []
    ) -> Bool {
        let lhsHasHistory = !lhs.updatedAt.isEmpty
        let rhsHasHistory = !rhs.updatedAt.isEmpty
        if lhsHasHistory != rhsHasHistory {
            return lhsHasHistory
        }
        if lhsHasHistory, lhs.updatedAt != rhs.updatedAt {
            let dateCompare = compareParsedTimestampsAscending(
                lhsText: lhs.updatedAt,
                lhsDate: RecentTimeSection.parseTimestamp(lhs.updatedAt),
                rhsText: rhs.updatedAt,
                rhsDate: RecentTimeSection.parseTimestamp(rhs.updatedAt)
            )
            if dateCompare != .orderedSame {
                return dateCompare == .orderedDescending
            }
        }
        return compareFolders(
            lhsPath: lhs.folderPath,
            lhsTitle: lhs.folderTitle,
            rhsPath: rhs.folderPath,
            rhsTitle: rhs.folderTitle,
            selectedRoots: selectedRoots
        ) == .orderedAscending
    }

    private static func fileNameWithoutLastExtension(_ fileName: String) -> String {
        (fileName as NSString).deletingPathExtension.precomposedStringWithCanonicalMapping
    }

    static func compareParsedTimestampsAscending(
        lhsText: String,
        lhsDate: Date?,
        rhsText: String,
        rhsDate: Date?
    ) -> ComparisonResult {
        if lhsText == rhsText {
            return .orderedSame
        }
        if lhsText.isEmpty {
            return .orderedDescending
        }
        if rhsText.isEmpty {
            return .orderedAscending
        }
        if let lhsDate, let rhsDate {
            if lhsDate != rhsDate {
                return lhsDate < rhsDate ? .orderedAscending : .orderedDescending
            }
            return .orderedSame
        }
        return lhsText < rhsText ? .orderedAscending : .orderedDescending
    }

    private static func folderLocation(
        forPath rawPath: String,
        selectedRoots: [URL]
    ) -> (rootIndex: Int, segments: [String]) {
        let folderURL = URL.fromMediaPath(rawPath).standardizedMediaURL
        let canonicalFolder = folderURL.mediaPath.precomposedStringWithCanonicalMapping
        let folderProtocol = folderURL.remoteMediaProtocol

        for (index, root) in selectedRoots.enumerated() {
            let rootURL = root.standardizedMediaURL
            guard rootURL.remoteMediaProtocol == folderProtocol else {
                continue
            }
            let canonicalRoot = rootURL.mediaPath.precomposedStringWithCanonicalMapping
            if canonicalFolder == canonicalRoot {
                return (index, [])
            }
            let prefix = canonicalRoot == "/" ? "/" : canonicalRoot + "/"
            if canonicalFolder.hasPrefix(prefix) {
                let remainder = canonicalFolder.dropFirst(prefix.count)
                let segments = remainder
                    .split(separator: "/", omittingEmptySubsequences: true)
                    .map(String.init)
                return (index, segments)
            }
        }

        let fallbackPath = folderProtocol == nil
            ? canonicalFolder
            : RemoteAddressParser.decodedDisplayAddress(folderURL.path).precomposedStringWithCanonicalMapping
        let segments = fallbackPath
            .split(separator: "/", omittingEmptySubsequences: true)
            .map(String.init)
        return (Int.max, segments)
    }
}

extension Array where Element == CompleteLibraryFolderSummaryPresentation {
    public func filteredAndSorted(
        matching searchQuery: String,
        by order: LibrarySortOrder,
        selectedRoots: [URL] = []
    ) -> [CompleteLibraryFolderSummaryPresentation] {
        filter { OverviewNameSearchMatcher.matches($0.folderTitle, query: searchQuery) }
            .sorted(by: order, selectedRoots: selectedRoots)
    }

    public func sorted(
        by order: LibrarySortOrder,
        selectedRoots: [URL] = []
    ) -> [CompleteLibraryFolderSummaryPresentation] {
        switch order {
        case .default:
            return sorted {
                MediaSorting.compareFolders(
                    lhsPath: $0.folderPath,
                    lhsTitle: $0.folderTitle,
                    rhsPath: $1.folderPath,
                    rhsTitle: $1.folderTitle,
                    selectedRoots: selectedRoots
                ) == .orderedAscending
            }
        case .oldestAdded:
            return map { folder in
                let text = folder.indexedAt ?? ""
                return (
                    folder: folder,
                    text: text,
                    date: text.isEmpty ? nil : RecentTimeSection.parseTimestamp(text)
                )
            }
            .sorted { lhs, rhs in
                let dateCompare = MediaSorting.compareParsedTimestampsAscending(
                    lhsText: lhs.text,
                    lhsDate: lhs.date,
                    rhsText: rhs.text,
                    rhsDate: rhs.date
                )
                if dateCompare != .orderedSame {
                    return dateCompare == .orderedAscending
                }
                return MediaSorting.compareFolders(
                    lhsPath: lhs.folder.folderPath,
                    lhsTitle: lhs.folder.folderTitle,
                    rhsPath: rhs.folder.folderPath,
                    rhsTitle: rhs.folder.folderTitle,
                    selectedRoots: selectedRoots
                ) == .orderedAscending
            }
            .map(\.folder)
        case .latestAdded:
            return Array(sorted(by: .oldestAdded, selectedRoots: selectedRoots).reversed())
        case .fewestVideos, .mostVideos, .fewestSubtitles, .mostSubtitles:
            let usesSubtitles = order == .fewestSubtitles || order == .mostSubtitles
            let prefersMost = order == .mostVideos || order == .mostSubtitles
            return sorted { lhs, rhs in
                let lhsCount = usesSubtitles ? lhs.subtitleCount : lhs.episodeCount
                let rhsCount = usesSubtitles ? rhs.subtitleCount : rhs.episodeCount
                if lhsCount != rhsCount {
                    return prefersMost ? lhsCount > rhsCount : lhsCount < rhsCount
                }
                return MediaSorting.compareFolders(
                    lhsPath: lhs.folderPath,
                    lhsTitle: lhs.folderTitle,
                    rhsPath: rhs.folderPath,
                    rhsTitle: rhs.folderTitle,
                    selectedRoots: selectedRoots
                ) == .orderedAscending
            }
        }
    }
}

public struct CompleteLibraryFolderDetailPresentation: Equatable, Sendable, Identifiable {
    public let folderPath: String
    public let folderTitle: String
    public let videos: [CompleteLibraryVideoPresentation]
    public let subtitleCount: Int

    public init(
        folderPath: String,
        folderTitle: String,
        videos: [CompleteLibraryVideoPresentation],
        subtitleCount: Int
    ) {
        self.folderPath = folderPath
        self.folderTitle = folderTitle
        self.videos = videos
        self.subtitleCount = subtitleCount
    }

    public var id: String {
        folderPath
    }

    public func replacingVideoCover(
        videoPath: String,
        coverPath: String,
        coverRevision: String
    ) -> Self {
        Self(
            folderPath: folderPath,
            folderTitle: folderTitle,
            videos: videos.map { video in
                video.videoPath == videoPath
                    ? video.replacingCover(path: coverPath, revision: coverRevision)
                    : video
            },
            subtitleCount: subtitleCount
        )
    }

    public func replacingPlaybackHistories(
        _ historiesByVideoPath: [String: LibraryPlaybackHistory?]
    ) -> Self {
        guard !historiesByVideoPath.isEmpty else {
            return self
        }
        return Self(
            folderPath: folderPath,
            folderTitle: folderTitle,
            videos: videos.map { video in
                guard let history = historiesByVideoPath[video.videoPath] else {
                    return video
                }
                return video.replacingPlaybackHistory(history)
            },
            subtitleCount: subtitleCount
        )
    }

    public func recentWatchingPresentation(
        includesNeverPlayed: Bool
    ) -> RecentLibraryWatchingPresentation? {
        var bestPlayedVideo: CompleteLibraryVideoPresentation?
        var bestPlayedUpdatedAt = ""
        for video in videos {
            guard let updatedAt = video.historyUpdatedAt, !updatedAt.isEmpty else {
                continue
            }
            if bestPlayedVideo == nil || updatedAt > bestPlayedUpdatedAt {
                bestPlayedVideo = video
                bestPlayedUpdatedAt = updatedAt
            }
        }

        let chosenVideo: CompleteLibraryVideoPresentation
        let chosenUpdatedAt: String
        if let bestPlayedVideo {
            chosenVideo = bestPlayedVideo
            chosenUpdatedAt = bestPlayedUpdatedAt
        } else if includesNeverPlayed, let firstVideo = videos.first {
            chosenVideo = firstVideo
            chosenUpdatedAt = ""
        } else {
            return nil
        }

        return RecentLibraryWatchingPresentation(
            videoFileID: chosenVideo.videoFileID,
            subtitleFileID: chosenVideo.subtitleFileID,
            videoPath: chosenVideo.videoPath,
            videoName: chosenVideo.videoName,
            duration: chosenVideo.duration,
            subtitlePath: chosenVideo.subtitlePath,
            subtitleFormat: chosenVideo.subtitleFormat,
            displayTitle: chosenVideo.displayTitle,
            fileExtension: chosenVideo.fileExtension,
            folderPath: folderPath,
            folderTitle: folderTitle,
            episodeNumber: chosenVideo.episodeNumber,
            positionMilliseconds: chosenVideo.positionMilliseconds,
            playbackDuration: chosenVideo.playbackDuration,
            startedAt: chosenVideo.startedAt,
            completedAt: chosenVideo.completedAt,
            updatedAt: chosenUpdatedAt,
            coverPath: chosenVideo.coverPath,
            coverRevision: chosenVideo.coverRevision
        )
    }
}

public enum RecentTimeSection: String, CaseIterable, Equatable, Sendable {
    case last7Days
    case last30Days
    case earlier
    case neverPlayed

    public static func classify(
        timestamp: String?,
        relativeTo referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> Self {
        guard let rawTimestamp = timestamp?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawTimestamp.isEmpty
        else {
            return .neverPlayed
        }
        guard let playedDate = parseTimestamp(rawTimestamp) else {
            return .earlier
        }

        let startOfToday = calendar.startOfDay(for: referenceDate)
        if let startOfLast7Days = calendar.date(byAdding: .day, value: -6, to: startOfToday),
           playedDate >= startOfLast7Days {
            return .last7Days
        }
        if let startOfLast30Days = calendar.date(byAdding: .day, value: -29, to: startOfToday),
           playedDate >= startOfLast30Days {
            return .last30Days
        }
        return .earlier
    }

    public static func group<Item>(
        _ items: [Item],
        timestamp: (Item) -> String?,
        relativeTo referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> [(section: Self, items: [Item])] {
        var buckets: [Self: [Item]] = [:]
        for item in items {
            let section = classify(
                timestamp: timestamp(item),
                relativeTo: referenceDate,
                calendar: calendar
            )
            buckets[section, default: []].append(item)
        }
        return allCases.compactMap { section in
            guard let sectionItems = buckets[section], !sectionItems.isEmpty else {
                return nil
            }
            return (section: section, items: sectionItems)
        }
    }

    private static let timestampFormatterLock = NSLock()
    nonisolated(unsafe) private static let fractionalISO8601Formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    nonisolated(unsafe) private static let standardISO8601Formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()
    private static let sqliteTimestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    static func formatFractionalTimestamp(_ date: Date) -> String {
        timestampFormatterLock.lock()
        defer { timestampFormatterLock.unlock() }
        return fractionalISO8601Formatter.string(from: date)
    }

    static func parseTimestamp(_ value: String) -> Date? {
        guard !value.isEmpty else {
            return nil
        }
        timestampFormatterLock.lock()
        defer { timestampFormatterLock.unlock() }
        if let date = fractionalISO8601Formatter.date(from: value) {
            return date
        }
        if let date = standardISO8601Formatter.date(from: value) {
            return date
        }
        return sqliteTimestampFormatter.date(from: value)
    }
}

