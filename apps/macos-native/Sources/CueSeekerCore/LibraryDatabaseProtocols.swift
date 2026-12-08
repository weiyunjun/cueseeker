import Foundation

public struct ProbedVideoMediaMetadata: Equatable, Sendable {
    public let durationSeconds: Double?
    public let videoWidth: Int?
    public let videoHeight: Int?
    public let frameRate: Double?
    public let videoCodec: String?
    public let videoBitDepth: Int?
    public let videoPixelFormat: String?
    public let containerFormat: String?
    public let hdrMetadata: VideoHDRMetadata?
    public let audioTracks: [VideoAudioTrack]

    public init(
        durationSeconds: Double?,
        videoWidth: Int?,
        videoHeight: Int?,
        frameRate: Double?,
        videoCodec: String?,
        videoBitDepth: Int? = nil,
        videoPixelFormat: String? = nil,
        containerFormat: String? = nil,
        hdrMetadata: VideoHDRMetadata? = nil,
        audioTracks: [VideoAudioTrack]
    ) {
        self.durationSeconds = durationSeconds
        self.videoWidth = videoWidth
        self.videoHeight = videoHeight
        self.frameRate = frameRate
        self.videoCodec = videoCodec
        self.videoBitDepth = videoBitDepth
        self.videoPixelFormat = videoPixelFormat
        self.containerFormat = containerFormat
        self.hdrMetadata = hdrMetadata
        self.audioTracks = audioTracks
    }
}

public enum VideoPlayabilityProbeOutcome: Equatable, Sendable {
    case playable(ProbedVideoMediaMetadata?)
    case invalid
}

public struct IndexedMediaCounts: Equatable, Sendable {
    public let folderCount: Int
    public let videoCount: Int
    public let subtitleCount: Int

    public init(folderCount: Int = 0, videoCount: Int, subtitleCount: Int) {
        self.folderCount = folderCount
        self.videoCount = videoCount
        self.subtitleCount = subtitleCount
    }
}

public protocol LibraryCoverPersistence: Sendable {
    func libraryCoverEligibleVideos(under folders: [URL]) throws -> [LibraryCoverEligibleVideo]
    func libraryCoverEligibleVideos(
        videoPaths: Set<String>
    ) throws -> [LibraryCoverEligibleVideo]
    func libraryCoverEligibleVideos(
        inFolderPaths folderPaths: Set<String>
    ) throws -> [LibraryCoverEligibleVideo]
    func libraryCoverDisplayCandidates(under folders: [URL]) throws -> [LibraryCoverDisplayCandidate]
    func libraryCoverDisplayCandidates(
        videoPaths: Set<String>
    ) throws -> [LibraryCoverDisplayCandidate]
    func libraryVideoCover(forVideoFileID videoFileID: Int64) throws -> LibraryVideoCover?

    func upsertLibraryVideoCover(
        videoFileID: Int64,
        masterCoverPath: String,
        displayCoverPath: String?,
        displayProfileVersion: Int?,
        sourceTimeMilliseconds: Int,
        score: Double?,
        algorithmVersion: Int,
        generatedFileSize: Int64?,
        generatedDuration: Double?,
        status: LibraryCoverStatus,
        errorMessage: String?
    ) throws

    func updateLibraryVideoDisplayCover(
        videoFileID: Int64,
        displayCoverPath: String?,
        displayProfileVersion: Int?
    ) throws

    func upsertLibraryFolderCover(
        folderPath: String,
        masterCoverPath: String,
        sourceVideoFileID: Int64
    ) throws

    func deleteLibraryFolderCover(folderPath: String) throws
}

public extension LibraryCoverPersistence {
    private func parentFolders(forVideoPaths videoPaths: Set<String>) -> [URL] {
        Array(
            Set(
                videoPaths.map {
                    URL.fromMediaPath($0).deletingLastPathComponent()
                }
            )
        )
    }

    func libraryCoverEligibleVideos(
        videoPaths: Set<String>
    ) throws -> [LibraryCoverEligibleVideo] {
        try libraryCoverEligibleVideos(under: parentFolders(forVideoPaths: videoPaths))
            .filter { videoPaths.contains($0.videoPath) }
    }

    func libraryCoverEligibleVideos(
        inFolderPaths folderPaths: Set<String>
    ) throws -> [LibraryCoverEligibleVideo] {
        let resolvedFolderPaths = Set(folderPaths.map { path -> String in
            let url = URL.fromMediaPath(path)
            return url.isRemoteMediaURL ? url.mediaPath : url.resolvingSymlinksInPath().path
        })
        return try libraryCoverEligibleVideos(
            under: folderPaths.map(URL.fromMediaPath)
        ).filter {
            let url = URL.fromMediaPath($0.folderPath)
            let candidatePath = url.isRemoteMediaURL ? url.mediaPath : url.resolvingSymlinksInPath().path
            return resolvedFolderPaths.contains(candidatePath)
        }
    }

    func libraryCoverDisplayCandidates(
        videoPaths: Set<String>
    ) throws -> [LibraryCoverDisplayCandidate] {
        try libraryCoverDisplayCandidates(under: parentFolders(forVideoPaths: videoPaths))
            .filter { videoPaths.contains($0.videoPath) }
    }

    func upsertLibraryVideoCover(
        videoFileID: Int64,
        masterCoverPath: String,
        sourceTimeMilliseconds: Int,
        score: Double?,
        algorithmVersion: Int,
        generatedFileSize: Int64?,
        generatedDuration: Double?,
        status: LibraryCoverStatus,
        errorMessage: String?
    ) throws {
        try upsertLibraryVideoCover(
            videoFileID: videoFileID,
            masterCoverPath: masterCoverPath,
            displayCoverPath: nil,
            displayProfileVersion: nil,
            sourceTimeMilliseconds: sourceTimeMilliseconds,
            score: score,
            algorithmVersion: algorithmVersion,
            generatedFileSize: generatedFileSize,
            generatedDuration: generatedDuration,
            status: status,
            errorMessage: errorMessage
        )
    }
}

extension LibraryCoverDatabase: LibraryCoverPersistence {}
