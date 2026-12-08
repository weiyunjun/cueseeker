import Foundation

public enum SubtitleIndexingStage: Equatable, Sendable {
    case scanningFiles
    case indexingSubtitles
    case readingVideoInfo
}

public enum LibraryPresentationRefreshRequest: Equatable, Sendable {
    case none
    case affectedFolders([String])
    case fullLibrary
}

public struct SubtitleIndexingResult: Equatable, Sendable {
    public var scannedSubtitleFiles: Int = 0
    public var indexedSubtitleFiles: Int = 0
    public var indexedSubtitleEntries: Int = 0
    public var skippedUnchangedSubtitleFiles: Int = 0
    public var skippedMissingVideo: Int = 0
    public var skippedUnreadableSubtitle: Int = 0
    public var failedFiles: [SubtitleIndexingFailure] = []
    public var changedSubtitlePaths: [String] = []
    public var affectedVideoPaths: [String] = []
    public var affectedFolderPaths: [String] = []
    public var clearedCueChangeNotices = false
    public var libraryID: Int64?
    public var libraryIDs: [Int64] = []
    public var pendingVideoMetadataPaths: [String] = []
    public var presentationRefreshRequest:
        LibraryPresentationRefreshRequest = .none
    public var presentationRefreshRequestsByLibraryID:
        [Int64: LibraryPresentationRefreshRequest] = [:]

    public init() {}

    public var hasIndexedContentChanges: Bool {
        !changedSubtitlePaths.isEmpty || !affectedVideoPaths.isEmpty
            || !affectedFolderPaths.isEmpty
    }

    public var requiresExcerptRefresh: Bool {
        hasIndexedContentChanges || clearedCueChangeNotices
    }

    public mutating func formUnion(_ other: SubtitleIndexingResult) {
        scannedSubtitleFiles += other.scannedSubtitleFiles
        indexedSubtitleFiles += other.indexedSubtitleFiles
        indexedSubtitleEntries += other.indexedSubtitleEntries
        skippedUnchangedSubtitleFiles += other.skippedUnchangedSubtitleFiles
        skippedMissingVideo += other.skippedMissingVideo
        skippedUnreadableSubtitle += other.skippedUnreadableSubtitle
        failedFiles.append(contentsOf: other.failedFiles)
        changedSubtitlePaths = Array(
            Set(changedSubtitlePaths).union(other.changedSubtitlePaths)
        ).sorted()
        affectedVideoPaths = Array(
            Set(affectedVideoPaths).union(other.affectedVideoPaths)
        ).sorted()
        affectedFolderPaths = Array(
            Set(affectedFolderPaths).union(other.affectedFolderPaths)
        ).sorted()
        clearedCueChangeNotices = clearedCueChangeNotices || other.clearedCueChangeNotices
        for id in other.libraryIDs where !libraryIDs.contains(id) {
            libraryIDs.append(id)
        }
        if libraryID == nil {
            libraryID = other.libraryID
        }
        for (id, request) in other.presentationRefreshRequestsByLibraryID {
            presentationRefreshRequestsByLibraryID[id] = request
        }
    }
}

public struct SubtitleIndexingFailure: Equatable, Sendable {
    public let path: String
    public let reason: String
}

public enum SubtitleIndexingError: LocalizedError, Equatable, Sendable {
    public enum Stage: Equatable, Sendable {
        case libraryScan
        case videoMatching
    }

    public enum Cause: Equatable, Sendable {
        case scanning(SubtitleFileScanningError)
        case webdav(WebDAVError)
        case smb(SMBError)
        case ftp(FTPError)
        case nfs(NFSError)
        case raw(String)

        public init(_ error: Error) {
            switch error {
            case let error as SubtitleFileScanningError:
                self = .scanning(error)
            case let error as WebDAVError:
                self = .webdav(error)
            case let error as SMBError:
                self = .smb(error)
            case let error as FTPError:
                self = .ftp(error)
            case let error as NFSError:
                self = .nfs(error)
            default:
                if let localized = (error as? LocalizedError)?.errorDescription, !localized.isEmpty {
                    self = .raw(localized)
                } else if let dbError = error as? SQLiteDatabaseError {
                    self = .raw(dbError.description)
                } else if let bootstrapError = error as? DatabaseBootstrapError {
                    self = .raw(bootstrapError.description)
                } else {
                    self = .raw(error.localizedDescription)
                }
            }
        }

        public var underlyingError: (any Error)? {
            switch self {
            case .scanning(let error): error
            case .webdav(let error): error
            case .smb(let error): error
            case .ftp(let error): error
            case .nfs(let error): error
            case .raw: nil
            }
        }

        public var errorDescription: String {
            underlyingError?.localizedDescription ?? {
                if case .raw(let message) = self { return message }
                return ""
            }()
        }
    }

    case incomplete(path: String, stage: Stage, cause: Cause)

    public var errorDescription: String? {
        switch self {
        case let .incomplete(path, stage, cause):
            let prefix = switch stage {
            case .libraryScan:
                "Library scan did not complete"
            case .videoMatching:
                "Video matching scan did not complete"
            }
            return "\(prefix): \(cause.errorDescription) Index publication was cancelled for \(path)."
        }
    }
}

struct PreparedSubtitleIndexFile: Sendable {
    let subtitleFile: URL
    let videoFile: URL
    let format: SubtitleFormat
    let cueGroups: [SubtitleCueGroup]
    let assFontReferences: [ASSFontReferenceIntent]
    let assEventOffsetIndex: PreparedASSEventOffsetIndex?
    let fileSize: Int64?
    let modifiedAt: Date?
    let rawCueCount: Int?
    let encoding: String?
    let videoFileSize: Int64?
    let videoModifiedAt: Date?
    let languageAnalysis: SubtitleLanguageAnalysis
    let refreshVideoMetadata: Bool
}

public enum SubtitleRawCueCounter {
    public static func count(in contents: String, format: SubtitleFormat) -> Int {
        switch format {
        case .ass, .ssa:
            var inEventsSection = false
            var count = 0
            forEachLine(in: contents) { rawLine in
                let trimmed = trimWhitespaceAndBOM(rawLine)
                guard !trimmed.isEmpty, !trimmed.hasPrefix(";") else {
                    return
                }
                if trimmed.hasPrefix("["), trimmed.hasSuffix("]") {
                    inEventsSection =
                        trimmed.utf8.count == 8
                        && trimmed.compare("[events]", options: [.caseInsensitive]) == .orderedSame
                    return
                }
                if inEventsSection,
                   trimmed.range(of: "dialogue:", options: [.caseInsensitive, .anchored]) != nil
                {
                    count += 1
                }
            }
            return count
        case .srt, .vtt:
            var count = 0
            forEachLine(in: contents) { rawLine in
                if rawLine.contains("-->") {
                    count += 1
                }
            }
            return count
        }
    }

    private static func forEachLine(in contents: String, _ body: (Substring) -> Void) {
        var lineStart = contents.startIndex
        var index = lineStart
        while index < contents.endIndex {
            let character = contents[index]
            if character == "\n" || character == "\r\n" || character == "\r" {
                body(contents[lineStart..<index])
                lineStart = contents.index(after: index)
                index = lineStart
            } else {
                index = contents.index(after: index)
            }
        }
        body(contents[lineStart..<contents.endIndex])
    }

    private static func trimWhitespaceAndBOM(_ line: Substring) -> Substring {
        var trimmed = line.drop { $0 == "\u{feff}" || $0 == " " || $0 == "\t" || $0.isWhitespace }
        while let last = trimmed.last,
              last == "\u{feff}" || last == " " || last == "\t" || last.isWhitespace
        {
            trimmed = trimmed.dropLast()
        }
        return trimmed
    }
}

struct SubtitleFileObservation: Equatable, Sendable {
    let fileSize: Int64?
    let modifiedAt: Date?

    static func capture(_ file: URL) throws -> SubtitleFileObservation {
        let attributes = try FileManager.default.attributesOfItem(
            atPath: file.path
        )
        return SubtitleFileObservation(
            fileSize: (attributes[.size] as? NSNumber)?.int64Value,
            modifiedAt: attributes[.modificationDate] as? Date
        )
    }
}

struct PreparedSubtitleBindingRefresh: Sendable {
    let subtitleFile: URL
    let videoFile: URL
    let videoFileSize: Int64?
    let videoModifiedAt: Date?
}

struct PreparedSubtitleRawCueCountRefresh: Sendable {
    let subtitleFile: URL
    let rawCueCount: Int
    let encoding: String
}

struct PreparedASSEventOffsetIndexRefresh: Sendable {
    let subtitleFile: URL
    let fileSize: Int64?
    let modifiedAt: Date?
    let index: PreparedASSEventOffsetIndex
}

struct PreparedLibraryIndex: Sendable {
    let folder: URL
    let changedFiles: [PreparedSubtitleIndexFile]
    let bindingRefreshes: [PreparedSubtitleBindingRefresh]
    let rawCueCountRefreshes: [PreparedSubtitleRawCueCountRefresh]
    let assEventOffsetIndexRefreshes: [PreparedASSEventOffsetIndexRefresh]
    let missingVideoSubtitleFiles: [URL]
    let keptSubtitlePaths: Set<String>
    let probedVideoMetadataByPath: [String: ProbedVideoMediaMetadata]
    let volumeIdentity: LocalVolumeIdentity?
    let batchTimestamp: Date

    init(
        folder: URL,
        changedFiles: [PreparedSubtitleIndexFile],
        bindingRefreshes: [PreparedSubtitleBindingRefresh],
        rawCueCountRefreshes: [PreparedSubtitleRawCueCountRefresh] = [],
        assEventOffsetIndexRefreshes: [PreparedASSEventOffsetIndexRefresh] = [],
        missingVideoSubtitleFiles: [URL],
        keptSubtitlePaths: Set<String>,
        probedVideoMetadataByPath: [String: ProbedVideoMediaMetadata] = [:],
        volumeIdentity: LocalVolumeIdentity? = nil,
        batchTimestamp: Date = Date()
    ) {
        self.folder = folder
        self.changedFiles = changedFiles
        self.bindingRefreshes = bindingRefreshes
        self.rawCueCountRefreshes = rawCueCountRefreshes
        self.assEventOffsetIndexRefreshes = assEventOffsetIndexRefreshes
        self.missingVideoSubtitleFiles = missingVideoSubtitleFiles
        self.keptSubtitlePaths = keptSubtitlePaths
        self.probedVideoMetadataByPath = probedVideoMetadataByPath
        self.volumeIdentity = volumeIdentity
        self.batchTimestamp = batchTimestamp
    }
}

struct PublishedLibraryIndexMutation: Equatable, Sendable {
    let libraryID: Int64
    let libraryIDs: [Int64]
    let changedSubtitlePaths: Set<String>
    let affectedVideoPaths: Set<String>
    let affectedFolderPaths: Set<String>
    let clearedCueChangeNotices: Bool
    let pendingVideoMetadataPaths: Set<String>
    let presentationRefreshRequest: LibraryPresentationRefreshRequest
    let presentationRefreshRequestsByLibraryID: [Int64: LibraryPresentationRefreshRequest]
}

public struct SubtitleIndexer {
    public typealias VideoPlayabilityProbe = @Sendable (URL) throws -> VideoPlayabilityProbeOutcome

    private let scanner: SubtitleFileScanner
    private let matcher: VideoMatcher
    private let languageAnalyzer: SubtitleLanguageAnalyzer
    private let remoteRouter: RemoteMediaRouter
    private let loadSubtitleData: (URL) throws -> Data
    private let videoPlayabilityProbe: VideoPlayabilityProbe

    public init(
        scanner: SubtitleFileScanner = SubtitleFileScanner(),
        matcher: VideoMatcher = VideoMatcher(),
        languageAnalyzer: SubtitleLanguageAnalyzer = SubtitleLanguageAnalyzer(),
        subtitleCache: WebDAVSubtitleCache = .shared,
        webdavClient: WebDAVClient = .shared,
        smbClient: SMBClient = .shared,
        ftpClient: FTPClient = .shared,
        nfsClient: NFSClient = .shared,
        videoPlayabilityProbe: VideoPlayabilityProbe? = nil
    ) {
        let router = RemoteMediaRouter(
            webdavClient: webdavClient,
            smbClient: smbClient,
            ftpClient: ftpClient,
            nfsClient: nfsClient,
            subtitleCache: subtitleCache
        )
        self.init(
            scanner: scanner,
            matcher: matcher,
            languageAnalyzer: languageAnalyzer,
            remoteRouter: router,
            loadSubtitleData: { url in
                try router.downloadAndCacheSubtitleData(from: url)
            },
            videoPlayabilityProbe: videoPlayabilityProbe ?? { try Self.defaultCoreVideoPlayabilityProbe($0) }
        )
    }

    init(
        scanner: SubtitleFileScanner = SubtitleFileScanner(),
        matcher: VideoMatcher = VideoMatcher(),
        languageAnalyzer: SubtitleLanguageAnalyzer = SubtitleLanguageAnalyzer(),
        subtitleCache: WebDAVSubtitleCache = .shared,
        webdavClient: WebDAVClient = .shared,
        smbClient: SMBClient = .shared,
        ftpClient: FTPClient = .shared,
        nfsClient: NFSClient = .shared,
        loadSubtitleData: @escaping (URL) throws -> Data,
        videoPlayabilityProbe: VideoPlayabilityProbe? = nil
    ) {
        self.init(
            scanner: scanner,
            matcher: matcher,
            languageAnalyzer: languageAnalyzer,
            remoteRouter: RemoteMediaRouter(
                webdavClient: webdavClient,
                smbClient: smbClient,
                ftpClient: ftpClient,
                nfsClient: nfsClient,
                subtitleCache: subtitleCache
            ),
            loadSubtitleData: loadSubtitleData,
            videoPlayabilityProbe: videoPlayabilityProbe ?? { try Self.defaultCoreVideoPlayabilityProbe($0) }
        )
    }

    private init(
        scanner: SubtitleFileScanner,
        matcher: VideoMatcher,
        languageAnalyzer: SubtitleLanguageAnalyzer,
        remoteRouter: RemoteMediaRouter,
        loadSubtitleData: @escaping (URL) throws -> Data,
        videoPlayabilityProbe: @escaping VideoPlayabilityProbe
    ) {
        self.scanner = scanner
        self.matcher = matcher
        self.languageAnalyzer = languageAnalyzer
        self.remoteRouter = remoteRouter
        self.loadSubtitleData = loadSubtitleData
        self.videoPlayabilityProbe = videoPlayabilityProbe
    }

    public static func defaultCoreVideoPlayabilityProbe(
        _ videoFile: URL
    ) throws -> VideoPlayabilityProbeOutcome {
        if videoFile.isRemoteMediaURL {
            return .playable(nil)
        }
        guard try SubtitleFileScanner.checkLocalRegularFileReadable(videoFile) else {
            return .invalid
        }
        let attributes: [FileAttributeKey: Any]
        do {
            attributes = try FileManager.default.attributesOfItem(atPath: videoFile.path)
        } catch {
            if let blocking = SubtitleFileScanner.blockingError(from: error, path: videoFile.path) {
                throw blocking
            }
            return .invalid
        }
        let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
        guard size > 0 else {
            return .invalid
        }
        return .playable(nil)
    }

    public func index(
        folder: URL,
        into database: IndexingDatabase,
        batchTimestamp: Date = Date(),
        onProgress: (@Sendable (Int, Int) -> Void)? = nil
    ) throws -> SubtitleIndexingResult {
        try index(
            folders: [folder],
            into: database,
            batchTimestamp: batchTimestamp
        ) { stage, _, completed, total in
            if stage == .indexingSubtitles {
                onProgress?(completed, total)
            }
        }
    }

    /// Scans, parses subtitles, and probes videos across all `folders` outside any
    /// SQLite write transaction, then commits every target folder atomically in a
    /// single transaction. Any blocking error or cancellation before commit leaves
    /// the database completely untouched.
    public func index(
        folders rawFolders: [URL],
        into database: IndexingDatabase,
        batchTimestamp: Date = Date(),
        onStageProgress: (@Sendable (SubtitleIndexingStage, URL, Int, Int) -> Void)? = nil
    ) throws -> SubtitleIndexingResult {
        var folders: [URL] = []
        var seenFolderPaths = Set<String>()
        for rawFolder in rawFolders {
            let standardized = rawFolder.standardizedMediaURL
            if seenFolderPaths.insert(standardized.mediaPath).inserted {
                folders.append(standardized)
            }
        }
        guard !folders.isEmpty else {
            return SubtitleIndexingResult()
        }

        let playbackDatabase = try PlaybackSubtitleDatabase(
            path: database.path,
            subtitleCache: remoteRouter.subtitleCache
        )

        struct FolderScanState {
            let folder: URL
            let isRemote: Bool
            let expectedVolume: LocalVolumeIdentity?
            let observedVolume: LocalVolumeIdentity?
            let subtitleFiles: [URL]
            let candidateVideosBySubtitle: [URL: [URL]]
            let remoteObservationsByMediaPath: [String: SubtitleFileObservation]
            var keptSubtitlePaths = Set<String>()
            var changedFiles: [PreparedSubtitleIndexFile] = []
            var bindingRefreshes: [PreparedSubtitleBindingRefresh] = []
            var rawCueCountRefreshes: [PreparedSubtitleRawCueCountRefresh] = []
            var assEventOffsetIndexRefreshes: [PreparedASSEventOffsetIndexRefresh] = []
            var missingVideoSubtitleFiles: [URL] = []
            var probedVideoMetadataByPath: [String: ProbedVideoMediaMetadata] = [:]
        }

        enum SubtitleWorkItem {
            case supplementalMetadataRefresh(
                folderIndex: Int,
                subtitleFile: URL,
                candidateVideos: [URL],
                metadata: SubtitleFileMetadata,
                observation: SubtitleFileObservation,
                refreshRawCueCountAndEncoding: Bool,
                refreshASSEventOffsetIndex: Bool
            )
            case fullIndex(
                folderIndex: Int,
                subtitleFile: URL,
                candidateVideos: [URL],
                observation: SubtitleFileObservation
            )
        }

        enum SurvivingSubtitlePayload {
            case unchanged(metadata: SubtitleFileMetadata)
            case supplemental(
                metadata: SubtitleFileMetadata,
                rawCueCountRefresh: PreparedSubtitleRawCueCountRefresh?,
                assOffsetRefresh: PreparedASSEventOffsetIndexRefresh?
            )
            case fullParsed(
                format: SubtitleFormat,
                cueGroups: [SubtitleCueGroup],
                assFontReferences: [ASSFontReferenceIntent],
                assEventOffsetIndex: PreparedASSEventOffsetIndex?,
                rawCueCount: Int,
                encoding: String,
                languageAnalysis: SubtitleLanguageAnalysis
            )
        }

        struct SurvivingSubtitle {
            let folderIndex: Int
            let subtitleFile: URL
            let observation: SubtitleFileObservation
            let candidateVideos: [URL]
            let payload: SurvivingSubtitlePayload
        }

        enum CandidateVideoEvaluation {
            case validUnchanged(
                observation: SubtitleFileObservation,
                existingState: IndexingDatabase.IndexedVideoState
            )
            case validProbed(
                observation: SubtitleFileObservation,
                metadata: ProbedVideoMediaMetadata?
            )
            case writeInProgressExisting(existingState: IndexingDatabase.IndexedVideoState)
            case invalid
        }

        var result = SubtitleIndexingResult()
        var folderStates: [FolderScanState] = []
        folderStates.reserveCapacity(folders.count)

        // Stage 1: Scan all target folders & validate storage volumes / remote roots
        for (offset, folder) in folders.enumerated() {
            try Task.checkCancellation()
            onStageProgress?(.scanningFiles, folder, offset, folders.count)

            let isRemote = folder.isRemoteMediaURL
            if isRemote {
                let remoteFiles: [WebDAVRemoteFile]
                do {
                    remoteFiles = try remoteRouter.scanDirectoryTree(rootURL: folder)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    throw SubtitleIndexingError.incomplete(
                        path: folder.mediaPath,
                        stage: .libraryScan,
                        cause: .init(error)
                    )
                }
                var remoteObservations: [String: SubtitleFileObservation] = [:]
                remoteObservations.reserveCapacity(remoteFiles.count)
                for remoteFile in remoteFiles {
                    remoteObservations[remoteFile.url.mediaPath] = SubtitleFileObservation(
                        fileSize: remoteFile.fileSize,
                        modifiedAt: remoteFile.modifiedAt
                    )
                }
                let allRemoteURLs = remoteFiles.map(\.url)
                let subtitleFiles = allRemoteURLs
                    .filter {
                        SubtitleFileScanner.supportedSubtitleExtensions.contains(
                            $0.pathExtension.lowercased()
                        )
                    }
                    .sorted { $0.mediaPath < $1.mediaPath }
                result.scannedSubtitleFiles += subtitleFiles.count
                let candidatesBySubtitle = matcher.matchingVideoCandidates(
                    for: subtitleFiles,
                    among: allRemoteURLs
                )
                folderStates.append(
                    FolderScanState(
                        folder: folder,
                        isRemote: true,
                        expectedVolume: nil,
                        observedVolume: nil,
                        subtitleFiles: subtitleFiles,
                        candidateVideosBySubtitle: candidatesBySubtitle,
                        remoteObservationsByMediaPath: remoteObservations
                    )
                )
            } else {
                let persistedVolume = try database.rootFolderVolumeIdentity(for: folder)
                let scanOutput: (subtitleFiles: [URL], volumeIdentity: LocalVolumeIdentity)
                do {
                    scanOutput = try scanner.scanSubtitleFilesWithVolume(
                        in: folder,
                        expectedVolume: persistedVolume
                    )
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    throw SubtitleIndexingError.incomplete(
                        path: folder.mediaPath,
                        stage: .libraryScan,
                        cause: .init(error)
                    )
                }
                let effectiveExpectedVolume = persistedVolume ?? scanOutput.volumeIdentity
                result.scannedSubtitleFiles += scanOutput.subtitleFiles.count
                let candidatesBySubtitle: [URL: [URL]]
                do {
                    candidatesBySubtitle = try matcher.matchingVideoCandidates(
                        for: scanOutput.subtitleFiles
                    )
                    _ = try scanner.validateLocalVolumeOnline(
                        for: folder,
                        expectedVolume: effectiveExpectedVolume
                    )
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    throw SubtitleIndexingError.incomplete(
                        path: folder.mediaPath,
                        stage: .videoMatching,
                        cause: .init(error)
                    )
                }
                folderStates.append(
                    FolderScanState(
                        folder: folder,
                        isRemote: false,
                        expectedVolume: effectiveExpectedVolume,
                        observedVolume: scanOutput.volumeIdentity,
                        subtitleFiles: scanOutput.subtitleFiles,
                        candidateVideosBySubtitle: candidatesBySubtitle,
                        remoteObservationsByMediaPath: [:]
                    )
                )
            }
        }

        // Snapshot existing DB state before Stage 2 & Stage 3
        let existingFiles = Dictionary(
            uniqueKeysWithValues: try database.subtitleFiles().map { ($0.subtitlePath, $0) }
        )
        let indexedVideoStates = try database.indexedVideoStates()

        var workItems: [SubtitleWorkItem] = []
        var survivingSubtitles: [SurvivingSubtitle] = []

        func validateLocalVolumeOrThrow(
            for folderIndex: Int,
            stage: SubtitleIndexingError.Stage
        ) throws {
            let state = folderStates[folderIndex]
            guard !state.isRemote else { return }
            do {
                _ = try scanner.validateLocalVolumeOnline(
                    for: state.folder,
                    expectedVolume: state.expectedVolume
                )
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw SubtitleIndexingError.incomplete(
                    path: state.folder.mediaPath,
                    stage: stage,
                    cause: .init(error)
                )
            }
        }

        func handleLocalSubtitleError(
            _ error: Error,
            subtitleFile: URL,
            folderIndex: Int
        ) throws {
            if error is CancellationError {
                throw error
            }
            if let blocking = SubtitleFileScanner.blockingError(
                from: error,
                path: subtitleFile.path
            ) {
                throw SubtitleIndexingError.incomplete(
                    path: folderStates[folderIndex].folder.mediaPath,
                    stage: .libraryScan,
                    cause: .init(blocking)
                )
            }
            try validateLocalVolumeOrThrow(for: folderIndex, stage: .libraryScan)
        }

        func handleSubtitleWriteInProgressCheck(
            subtitleFile: URL,
            folderIndex: Int,
            initialObservation: SubtitleFileObservation
        ) throws -> Bool {
            let state = folderStates[folderIndex]
            guard !state.isRemote else {
                return false
            }
            let currentObservation: SubtitleFileObservation
            do {
                currentObservation = try SubtitleFileObservation.capture(subtitleFile)
            } catch {
                try handleLocalSubtitleError(
                    error,
                    subtitleFile: subtitleFile,
                    folderIndex: folderIndex
                )
                return false
            }
            guard currentObservation != initialObservation else {
                return false
            }
            let subtitleMediaPath = subtitleFile.mediaPath
            if existingFiles[subtitleMediaPath] != nil {
                folderStates[folderIndex].keptSubtitlePaths.insert(subtitleMediaPath)
            }
            recordFileFailure(
                subtitleFile,
                reason: "Subtitle file changed while it was being indexed.",
                result: &result
            )
            return true
        }

        // Partition scanned subtitles into unchanged / supplemental / fullIndex
        for folderIndex in folderStates.indices {
            let isRemote = folderStates[folderIndex].isRemote
            let subtitleFiles = folderStates[folderIndex].subtitleFiles
            let candidateVideosBySubtitle = folderStates[folderIndex].candidateVideosBySubtitle
            let remoteObservationsByMediaPath = folderStates[folderIndex].remoteObservationsByMediaPath

            for subtitleFile in subtitleFiles {
                try Task.checkCancellation()
                let subtitleMediaPath = subtitleFile.mediaPath

                guard let candidateVideos = candidateVideosBySubtitle[subtitleFile],
                      !candidateVideos.isEmpty
                else {
                    folderStates[folderIndex].missingVideoSubtitleFiles.append(subtitleFile)
                    result.skippedMissingVideo += 1
                    continue
                }

                let observation: SubtitleFileObservation
                if isRemote {
                    guard let remoteObservation = remoteObservationsByMediaPath[subtitleMediaPath] else {
                        recordFileFailure(
                            subtitleFile,
                            reason: "Subtitle metadata could not be read.",
                            result: &result
                        )
                        continue
                    }
                    observation = remoteObservation
                } else {
                    let readable: Bool
                    do {
                        readable = try SubtitleFileScanner.checkLocalRegularFileReadable(
                            subtitleFile
                        )
                    } catch {
                        try handleLocalSubtitleError(
                            error,
                            subtitleFile: subtitleFile,
                            folderIndex: folderIndex
                        )
                        readable = false
                    }
                    guard readable else {
                        try validateLocalVolumeOrThrow(for: folderIndex, stage: .libraryScan)
                        recordFileFailure(
                            subtitleFile,
                            reason: "Subtitle file could not be read.",
                            result: &result
                        )
                        continue
                    }
                    do {
                        observation = try SubtitleFileObservation.capture(subtitleFile)
                    } catch {
                        try handleLocalSubtitleError(
                            error,
                            subtitleFile: subtitleFile,
                            folderIndex: folderIndex
                        )
                        recordFileFailure(
                            subtitleFile,
                            reason: "Subtitle metadata could not be read.",
                            result: &result
                        )
                        continue
                    }
                }

                if let fileSize = observation.fileSize, fileSize <= 0 {
                    recordFileFailure(
                        subtitleFile,
                        reason: "Subtitle file is empty.",
                        result: &result
                    )
                    continue
                }

                if let metadata = existingFiles[subtitleMediaPath],
                   try isSubtitleContentUnchanged(
                        metadata: metadata,
                        subtitleFile: subtitleFile,
                        database: database,
                        playbackDatabase: playbackDatabase,
                        fileSize: observation.fileSize,
                        modifiedAt: observation.modifiedAt
                   )
                {
                    let needsRawCueCountOrEncoding =
                        metadata.rawCueCount == nil || metadata.encoding == nil
                    let needsASSEventOffsetIndex: Bool
                    if metadata.subtitleFormat.usesASSSemantics {
                        needsASSEventOffsetIndex = try !playbackDatabase.hasCurrentASSEventOffsetIndex(
                            forSubtitleFile: subtitleFile,
                            fileSize: observation.fileSize,
                            modifiedAt: observation.modifiedAt
                        )
                    } else {
                        needsASSEventOffsetIndex = false
                    }
                    if !needsRawCueCountOrEncoding, !needsASSEventOffsetIndex {
                        if isRemote {
                            let cachedURL = remoteRouter.subtitleCache.cachedFileURL(for: subtitleFile)
                            if !FileManager.default.fileExists(atPath: cachedURL.path) {
                                do {
                                    let data = try loadSubtitleData(subtitleFile)
                                    _ = try? remoteRouter.subtitleCache.storeSubtitleData(data, for: subtitleFile)
                                } catch is CancellationError {
                                    throw CancellationError()
                                } catch {
                                    if RemoteMediaRouter.isBlockingSingleFileError(error) {
                                        throw SubtitleIndexingError.incomplete(
                                            path: folderStates[folderIndex].folder.mediaPath,
                                            stage: .libraryScan,
                                            cause: .init(error)
                                        )
                                    }
                                    recordFileFailure(
                                        subtitleFile,
                                        reason: "Subtitle file could not be read: \(error.localizedDescription)",
                                        result: &result
                                    )
                                    continue
                                }
                            }
                        }
                        survivingSubtitles.append(
                            SurvivingSubtitle(
                                folderIndex: folderIndex,
                                subtitleFile: subtitleFile,
                                observation: observation,
                                candidateVideos: candidateVideos,
                                payload: .unchanged(metadata: metadata)
                            )
                        )
                    } else {
                        workItems.append(
                            .supplementalMetadataRefresh(
                                folderIndex: folderIndex,
                                subtitleFile: subtitleFile,
                                candidateVideos: candidateVideos,
                                metadata: metadata,
                                observation: observation,
                                refreshRawCueCountAndEncoding: needsRawCueCountOrEncoding,
                                refreshASSEventOffsetIndex: needsASSEventOffsetIndex
                            )
                        )
                    }
                    continue
                }

                workItems.append(
                    .fullIndex(
                        folderIndex: folderIndex,
                        subtitleFile: subtitleFile,
                        candidateVideos: candidateVideos,
                        observation: observation
                    )
                )
            }
        }

        // Stage 2: Read, decode, and fault-tolerantly parse subtitles
        onStageProgress?(.indexingSubtitles, folders[0], 0, workItems.count)

        for (offset, item) in workItems.enumerated() {
            try Task.checkCancellation()

            let itemFolderIndex: Int
            switch item {
            case let .supplementalMetadataRefresh(folderIndex, _, _, _, _, _, _),
                 let .fullIndex(folderIndex, _, _, _):
                itemFolderIndex = folderIndex
            }
            let itemFolder = folderStates[itemFolderIndex].folder
            defer { onStageProgress?(.indexingSubtitles, itemFolder, offset + 1, workItems.count) }

            let isRemote = folderStates[itemFolderIndex].isRemote

            switch item {
            case let .supplementalMetadataRefresh(
                folderIndex,
                subtitleFile,
                candidateVideos,
                metadata,
                observation,
                refreshRawCueCountAndEncoding,
                refreshASSEventOffsetIndex
            ):
                let format =
                    SubtitleFormat(fileExtension: subtitleFile.pathExtension)
                    ?? metadata.subtitleFormat

                let data: Data
                do {
                    if isRemote {
                        let cachedURL = remoteRouter.subtitleCache.cachedFileURL(for: subtitleFile)
                        if FileManager.default.fileExists(atPath: cachedURL.path),
                           let cachedData = try? Data(contentsOf: cachedURL),
                           observation.fileSize == nil || Int64(cachedData.count) == observation.fileSize
                        {
                            data = cachedData
                        } else {
                            let loadedData = try loadSubtitleData(subtitleFile)
                            _ = try? remoteRouter.subtitleCache.storeSubtitleData(loadedData, for: subtitleFile)
                            data = loadedData
                        }
                    } else {
                        data = try loadSubtitleData(subtitleFile)
                    }
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    if isRemote {
                        if RemoteMediaRouter.isBlockingSingleFileError(error) {
                            throw SubtitleIndexingError.incomplete(
                                path: itemFolder.mediaPath,
                                stage: .libraryScan,
                                cause: .init(error)
                            )
                        }
                    } else {
                        try handleLocalSubtitleError(
                            error,
                            subtitleFile: subtitleFile,
                            folderIndex: folderIndex
                        )
                    }
                    recordFileFailure(
                        subtitleFile,
                        reason: "Subtitle file could not be read: \(error.localizedDescription)",
                        result: &result
                    )
                    continue
                }

                if try handleSubtitleWriteInProgressCheck(
                    subtitleFile: subtitleFile,
                    folderIndex: folderIndex,
                    initialObservation: observation
                ) {
                    continue
                }

                let contents: String
                let encodingName: String
                let resolvedEncoding: String.Encoding
                do {
                    let decoded = try SubtitleTextDecoder.decodeWithResolvedEncoding(data, format: format)
                    contents = decoded.contents
                    encodingName = decoded.encodingName
                    resolvedEncoding = decoded.encoding
                } catch {
                    if try handleSubtitleWriteInProgressCheck(
                        subtitleFile: subtitleFile,
                        folderIndex: folderIndex,
                        initialObservation: observation
                    ) {
                        continue
                    }
                    recordFileFailure(
                        subtitleFile,
                        reason: "Subtitle file could not be decoded: \(error.localizedDescription)",
                        result: &result
                    )
                    continue
                }

                if refreshASSEventOffsetIndex,
                   try handleSubtitleWriteInProgressCheck(
                        subtitleFile: subtitleFile,
                        folderIndex: folderIndex,
                        initialObservation: observation
                   )
                {
                    continue
                }

                let rawCueCountRefresh: PreparedSubtitleRawCueCountRefresh? = refreshRawCueCountAndEncoding
                    ? PreparedSubtitleRawCueCountRefresh(
                        subtitleFile: subtitleFile,
                        rawCueCount: SubtitleRawCueCounter.count(in: contents, format: format),
                        encoding: encodingName
                    )
                    : nil
                let assOffsetRefresh: PreparedASSEventOffsetIndexRefresh? = refreshASSEventOffsetIndex
                    ? PreparedASSEventOffsetIndexRefresh(
                        subtitleFile: subtitleFile,
                        fileSize: observation.fileSize,
                        modifiedAt: observation.modifiedAt,
                        index: ASSEventOffsetIndexer.build(
                            from: data,
                            format: format,
                            encoding: resolvedEncoding,
                            encodingName: encodingName
                        )
                    )
                    : nil

                survivingSubtitles.append(
                    SurvivingSubtitle(
                        folderIndex: folderIndex,
                        subtitleFile: subtitleFile,
                        observation: observation,
                        candidateVideos: candidateVideos,
                        payload: .supplemental(
                            metadata: metadata,
                            rawCueCountRefresh: rawCueCountRefresh,
                            assOffsetRefresh: assOffsetRefresh
                        )
                    )
                )

            case let .fullIndex(
                folderIndex,
                subtitleFile,
                candidateVideos,
                observation
            ):
                guard let format = SubtitleFormat(fileExtension: subtitleFile.pathExtension) else {
                    continue
                }

                let data: Data
                do {
                    data = try loadSubtitleData(subtitleFile)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    if isRemote {
                        if RemoteMediaRouter.isBlockingSingleFileError(error) {
                            throw SubtitleIndexingError.incomplete(
                                path: itemFolder.mediaPath,
                                stage: .libraryScan,
                                cause: .init(error)
                            )
                        }
                    } else {
                        try handleLocalSubtitleError(
                            error,
                            subtitleFile: subtitleFile,
                            folderIndex: folderIndex
                        )
                    }
                    recordFileFailure(
                        subtitleFile,
                        reason: "Subtitle file could not be read: \(error.localizedDescription)",
                        result: &result
                    )
                    continue
                }

                if try handleSubtitleWriteInProgressCheck(
                    subtitleFile: subtitleFile,
                    folderIndex: folderIndex,
                    initialObservation: observation
                ) {
                    continue
                }

                let contents: String
                let encodingName: String
                let resolvedEncoding: String.Encoding
                do {
                    let decoded = try SubtitleTextDecoder.decodeWithResolvedEncoding(data, format: format)
                    contents = decoded.contents
                    encodingName = decoded.encodingName
                    resolvedEncoding = decoded.encoding
                } catch {
                    if try handleSubtitleWriteInProgressCheck(
                        subtitleFile: subtitleFile,
                        folderIndex: folderIndex,
                        initialObservation: observation
                    ) {
                        continue
                    }
                    recordFileFailure(
                        subtitleFile,
                        reason: "Subtitle file could not be decoded: \(error.localizedDescription)",
                        result: &result
                    )
                    continue
                }

                let cueGroups: [SubtitleCueGroup]
                var assFontReferences: [ASSFontReferenceIntent] = []
                var assEventOffsetIndex: PreparedASSEventOffsetIndex?
                switch format {
                case .srt, .vtt:
                    cueGroups = SRTParser.parseCueGroupsForIndexing(contents, format: format)
                case .ass, .ssa:
                    cueGroups = ASSParser.parseCueGroupsForIndexing(contents, format: format)
                    assFontReferences = ASSFontIntentExtractor.references(from: contents)
                    assEventOffsetIndex = ASSEventOffsetIndexer.build(
                        from: data,
                        format: format,
                        encoding: resolvedEncoding,
                        encodingName: encodingName
                    )
                }

                if try handleSubtitleWriteInProgressCheck(
                    subtitleFile: subtitleFile,
                    folderIndex: folderIndex,
                    initialObservation: observation
                ) {
                    continue
                }

                guard !cueGroups.isEmpty else {
                    continue
                }

                let rawCueCount = SubtitleRawCueCounter.count(in: contents, format: format)
                let languageAnalysis = languageAnalyzer.analyze(format: format, cueGroups: cueGroups)
                survivingSubtitles.append(
                    SurvivingSubtitle(
                        folderIndex: folderIndex,
                        subtitleFile: subtitleFile,
                        observation: observation,
                        candidateVideos: candidateVideos,
                        payload: .fullParsed(
                            format: format,
                            cueGroups: cueGroups,
                            assFontReferences: assFontReferences,
                            assEventOffsetIndex: assEventOffsetIndex,
                            rawCueCount: rawCueCount,
                            encoding: encodingName,
                            languageAnalysis: languageAnalysis
                        )
                    )
                )
            }
        }

        // Stage 3: Probe candidate videos (skip reopening unchanged indexed videos, fallback across extensions)
        var primaryProbeCandidatePaths = Set<String>()
        for surviving in survivingSubtitles {
            guard let primaryVideo = surviving.candidateVideos.first else { continue }
            let videoPath = primaryVideo.mediaPath
            if let existing = indexedVideoStates[videoPath] {
                let state = folderStates[surviving.folderIndex]
                let quickObs: SubtitleFileObservation?
                if state.isRemote {
                    quickObs = state.remoteObservationsByMediaPath[videoPath]
                } else {
                    quickObs = try? SubtitleFileObservation.capture(primaryVideo)
                }
                if let quickObs,
                   Self.isVideoObservationUnchanged(existing: existing, current: quickObs)
                {
                    continue
                }
            }
            primaryProbeCandidatePaths.insert(videoPath)
        }

        var totalVideosToProbe = primaryProbeCandidatePaths.count
        var probedVideosCount = 0
        onStageProgress?(.readingVideoInfo, folders[0], 0, totalVideosToProbe)

        var videoEvaluationsByPath: [String: CandidateVideoEvaluation] = [:]

        func evaluateCandidateVideo(
            _ videoFile: URL,
            folderIndex: Int
        ) throws -> CandidateVideoEvaluation {
            let videoPath = videoFile.mediaPath
            if let cached = videoEvaluationsByPath[videoPath] {
                return cached
            }

            let state = folderStates[folderIndex]
            let observation: SubtitleFileObservation
            if state.isRemote {
                guard let remoteObs = state.remoteObservationsByMediaPath[videoPath] else {
                    videoEvaluationsByPath[videoPath] = .invalid
                    return .invalid
                }
                if let size = remoteObs.fileSize, size <= 0 {
                    videoEvaluationsByPath[videoPath] = .invalid
                    return .invalid
                }
                observation = remoteObs
            } else {
                let readable: Bool
                do {
                    readable = try SubtitleFileScanner.checkLocalRegularFileReadable(
                        videoFile
                    )
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    if let blocking = SubtitleFileScanner.blockingError(
                        from: error,
                        path: videoFile.path
                    ) {
                        throw SubtitleIndexingError.incomplete(
                            path: state.folder.mediaPath,
                            stage: .videoMatching,
                            cause: .init(blocking)
                        )
                    }
                    try validateLocalVolumeOrThrow(for: folderIndex, stage: .videoMatching)
                    readable = false
                }
                guard readable else {
                    try validateLocalVolumeOrThrow(for: folderIndex, stage: .videoMatching)
                    videoEvaluationsByPath[videoPath] = .invalid
                    return .invalid
                }
                do {
                    observation = try SubtitleFileObservation.capture(videoFile)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    if let blocking = SubtitleFileScanner.blockingError(
                        from: error,
                        path: videoFile.path
                    ) {
                        throw SubtitleIndexingError.incomplete(
                            path: state.folder.mediaPath,
                            stage: .videoMatching,
                            cause: .init(blocking)
                        )
                    }
                    try validateLocalVolumeOrThrow(for: folderIndex, stage: .videoMatching)
                    videoEvaluationsByPath[videoPath] = .invalid
                    return .invalid
                }
                guard let size = observation.fileSize, size > 0 else {
                    videoEvaluationsByPath[videoPath] = .invalid
                    return .invalid
                }
            }

            if let existing = indexedVideoStates[videoPath],
               Self.isVideoObservationUnchanged(existing: existing, current: observation)
            {
                let evaluation = CandidateVideoEvaluation.validUnchanged(
                    observation: observation,
                    existingState: existing
                )
                videoEvaluationsByPath[videoPath] = evaluation
                return evaluation
            }

            try Task.checkCancellation()
            if !primaryProbeCandidatePaths.contains(videoPath) {
                totalVideosToProbe += 1
            }

            let probeOutcome: VideoPlayabilityProbeOutcome
            do {
                probeOutcome = try videoPlayabilityProbe(videoFile)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw SubtitleIndexingError.incomplete(
                    path: state.folder.mediaPath,
                    stage: .videoMatching,
                    cause: .init(error)
                )
            }

            probedVideosCount += 1
            onStageProgress?(
                .readingVideoInfo,
                state.folder,
                probedVideosCount,
                max(probedVideosCount, totalVideosToProbe)
            )

            if !state.isRemote {
                let finalObservation: SubtitleFileObservation
                do {
                    finalObservation = try SubtitleFileObservation.capture(videoFile)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    if let blocking = SubtitleFileScanner.blockingError(
                        from: error,
                        path: videoFile.path
                    ) {
                        throw SubtitleIndexingError.incomplete(
                            path: state.folder.mediaPath,
                            stage: .videoMatching,
                            cause: .init(blocking)
                        )
                    }
                    try validateLocalVolumeOrThrow(for: folderIndex, stage: .videoMatching)
                    videoEvaluationsByPath[videoPath] = .invalid
                    return .invalid
                }
                if finalObservation != observation {
                    if let existing = indexedVideoStates[videoPath] {
                        let evaluation = CandidateVideoEvaluation.writeInProgressExisting(
                            existingState: existing
                        )
                        videoEvaluationsByPath[videoPath] = evaluation
                        return evaluation
                    }
                    videoEvaluationsByPath[videoPath] = .invalid
                    return .invalid
                }
            }

            switch probeOutcome {
            case .playable(let metadata):
                let evaluation = CandidateVideoEvaluation.validProbed(
                    observation: observation,
                    metadata: metadata
                )
                videoEvaluationsByPath[videoPath] = evaluation
                return evaluation
            case .invalid:
                if !state.isRemote {
                    try validateLocalVolumeOrThrow(for: folderIndex, stage: .videoMatching)
                }
                videoEvaluationsByPath[videoPath] = .invalid
                return .invalid
            }
        }

        for surviving in survivingSubtitles {
            try Task.checkCancellation()
            let folderIndex = surviving.folderIndex
            let subtitleFile = surviving.subtitleFile
            let subtitleMediaPath = subtitleFile.mediaPath
            let existingSubtitle = existingFiles[subtitleMediaPath]

            var selectedVideo: (
                url: URL,
                observation: SubtitleFileObservation,
                probedMetadata: ProbedVideoMediaMetadata?,
                isWriteInProgressPreserved: Bool,
                wasProbed: Bool,
                existingHasProbedMetadata: Bool
            )?

            for candidate in surviving.candidateVideos {
                let evaluation = try evaluateCandidateVideo(candidate, folderIndex: folderIndex)
                switch evaluation {
                case let .validUnchanged(obs, existingState):
                    selectedVideo = (
                        url: candidate,
                        observation: obs,
                        probedMetadata: nil,
                        isWriteInProgressPreserved: false,
                        wasProbed: false,
                        existingHasProbedMetadata: existingState.hasProbedMetadata
                    )
                case let .validProbed(obs, metadata):
                    selectedVideo = (
                        url: candidate,
                        observation: obs,
                        probedMetadata: metadata,
                        isWriteInProgressPreserved: false,
                        wasProbed: true,
                        existingHasProbedMetadata: metadata != nil
                    )
                case let .writeInProgressExisting(existingState):
                    if existingSubtitle?.videoPath == candidate.mediaPath {
                        selectedVideo = (
                            url: candidate,
                            observation: SubtitleFileObservation(
                                fileSize: existingState.fileSize,
                                modifiedAt: existingState.modifiedAt
                            ),
                            probedMetadata: nil,
                            isWriteInProgressPreserved: true,
                            wasProbed: false,
                            existingHasProbedMetadata: existingState.hasProbedMetadata
                        )
                    }
                case .invalid:
                    continue
                }
                if selectedVideo != nil {
                    break
                }
            }

            guard let matchedVideo = selectedVideo else {
                folderStates[folderIndex].missingVideoSubtitleFiles.append(subtitleFile)
                result.skippedMissingVideo += 1
                continue
            }

            if let metadata = matchedVideo.probedMetadata {
                folderStates[folderIndex].probedVideoMetadataByPath[matchedVideo.url.mediaPath] = metadata
            }

            switch surviving.payload {
            case .unchanged(let metadata):
                folderStates[folderIndex].keptSubtitlePaths.insert(subtitleMediaPath)
                if !matchedVideo.isWriteInProgressPreserved,
                   (matchedVideo.wasProbed
                    || videoBindingNeedsRefresh(
                        metadata: metadata,
                        videoFile: matchedVideo.url,
                        videoObservation: matchedVideo.observation
                    ))
                {
                    folderStates[folderIndex].bindingRefreshes.append(
                        PreparedSubtitleBindingRefresh(
                            subtitleFile: subtitleFile,
                            videoFile: matchedVideo.url,
                            videoFileSize: matchedVideo.observation.fileSize,
                            videoModifiedAt: matchedVideo.observation.modifiedAt
                        )
                    )
                }
                result.skippedUnchangedSubtitleFiles += 1

            case let .supplemental(metadata, rawCueCountRefresh, assOffsetRefresh):
                if let rawCueCountRefresh {
                    folderStates[folderIndex].rawCueCountRefreshes.append(rawCueCountRefresh)
                }
                if let assOffsetRefresh {
                    folderStates[folderIndex].assEventOffsetIndexRefreshes.append(assOffsetRefresh)
                }
                folderStates[folderIndex].keptSubtitlePaths.insert(subtitleMediaPath)
                if !matchedVideo.isWriteInProgressPreserved,
                   (matchedVideo.wasProbed
                    || videoBindingNeedsRefresh(
                        metadata: metadata,
                        videoFile: matchedVideo.url,
                        videoObservation: matchedVideo.observation
                    ))
                {
                    folderStates[folderIndex].bindingRefreshes.append(
                        PreparedSubtitleBindingRefresh(
                            subtitleFile: subtitleFile,
                            videoFile: matchedVideo.url,
                            videoFileSize: matchedVideo.observation.fileSize,
                            videoModifiedAt: matchedVideo.observation.modifiedAt
                        )
                    )
                }
                result.indexedSubtitleFiles += 1

            case let .fullParsed(
                format,
                cueGroups,
                assFontReferences,
                assEventOffsetIndex,
                rawCueCount,
                encoding,
                languageAnalysis
            ):
                let shouldRefreshVideoMetadata = !matchedVideo.isWriteInProgressPreserved
                    && (matchedVideo.wasProbed || !matchedVideo.existingHasProbedMetadata)
                folderStates[folderIndex].changedFiles.append(
                    PreparedSubtitleIndexFile(
                        subtitleFile: subtitleFile,
                        videoFile: matchedVideo.url,
                        format: format,
                        cueGroups: cueGroups,
                        assFontReferences: assFontReferences,
                        assEventOffsetIndex: assEventOffsetIndex,
                        fileSize: surviving.observation.fileSize,
                        modifiedAt: surviving.observation.modifiedAt,
                        rawCueCount: rawCueCount,
                        encoding: encoding,
                        videoFileSize: matchedVideo.observation.fileSize,
                        videoModifiedAt: matchedVideo.observation.modifiedAt,
                        languageAnalysis: languageAnalysis,
                        refreshVideoMetadata: shouldRefreshVideoMetadata
                    )
                )
                folderStates[folderIndex].keptSubtitlePaths.insert(subtitleMediaPath)
                result.indexedSubtitleFiles += 1
                result.indexedSubtitleEntries += cueGroups.count
            }
        }

        // Final pre-commit check: cancellation & local volume online
        try Task.checkCancellation()
        for folderIndex in folderStates.indices {
            try validateLocalVolumeOrThrow(for: folderIndex, stage: .libraryScan)
        }

        let preparedIndices = folderStates.map { state in
            PreparedLibraryIndex(
                folder: state.folder,
                changedFiles: state.changedFiles,
                bindingRefreshes: state.bindingRefreshes,
                rawCueCountRefreshes: state.rawCueCountRefreshes,
                assEventOffsetIndexRefreshes: state.assEventOffsetIndexRefreshes,
                missingVideoSubtitleFiles: state.missingVideoSubtitleFiles,
                keptSubtitlePaths: state.keptSubtitlePaths,
                probedVideoMetadataByPath: state.probedVideoMetadataByPath,
                volumeIdentity: state.observedVolume,
                batchTimestamp: batchTimestamp
            )
        }

        let mutation = try database.publishLibraryIndices(preparedIndices)
        result.changedSubtitlePaths = mutation.changedSubtitlePaths.sorted()
        result.affectedVideoPaths = mutation.affectedVideoPaths.sorted()
        result.affectedFolderPaths = mutation.affectedFolderPaths.sorted()
        result.clearedCueChangeNotices = mutation.clearedCueChangeNotices
        result.libraryID = mutation.libraryIDs.first
        result.libraryIDs = mutation.libraryIDs
        result.pendingVideoMetadataPaths = mutation.pendingVideoMetadataPaths.sorted()
        result.presentationRefreshRequest = mutation.presentationRefreshRequest
        result.presentationRefreshRequestsByLibraryID = mutation.presentationRefreshRequestsByLibraryID

        return result
    }

    private func recordFileFailure(
        _ subtitleFile: URL,
        reason: String,
        result: inout SubtitleIndexingResult
    ) {
        let subtitleMediaPath = subtitleFile.mediaPath
        result.skippedUnreadableSubtitle += 1
        result.failedFiles.append(
            SubtitleIndexingFailure(
                path: subtitleMediaPath,
                reason: reason
            )
        )
    }

    private static func isVideoObservationUnchanged(
        existing: IndexingDatabase.IndexedVideoState,
        current: SubtitleFileObservation
    ) -> Bool {
        guard let existingSize = existing.fileSize,
              let currentSize = current.fileSize,
              existingSize > 0,
              existingSize == currentSize,
              let existingModifiedAt = existing.modifiedAt,
              let currentModifiedAt = current.modifiedAt
        else {
            return false
        }
        return abs(
            existingModifiedAt.timeIntervalSince1970
                - currentModifiedAt.timeIntervalSince1970
        ) < 0.001
    }

    private func isSubtitleContentUnchanged(
        metadata: SubtitleFileMetadata,
        subtitleFile: URL,
        database: IndexingDatabase,
        playbackDatabase: PlaybackSubtitleDatabase,
        fileSize: Int64?,
        modifiedAt: Date?
    ) throws -> Bool {
        guard metadata.fileSize == fileSize,
              metadata.indexAlgorithmVersion == SubtitleCueIndexingRules.algorithmVersion,
              let existingModifiedAt = metadata.modifiedAt,
              let modifiedAt
        else {
            return false
        }

        guard abs(existingModifiedAt.timeIntervalSince1970 - modifiedAt.timeIntervalSince1970) < 0.001 else {
            return false
        }

        guard try database.firstCueGroupID(forSubtitleFile: subtitleFile) != nil else {
            return false
        }

        guard try database.hasCurrentSubtitleLanguageManifest(forSubtitleFile: subtitleFile) else {
            return false
        }

        guard try playbackDatabase.hasCurrentPlaybackFinishMetadata(forSubtitleFile: subtitleFile) else {
            return false
        }

        if metadata.subtitleFormat.usesASSSemantics,
           try !playbackDatabase.hasCurrentASSFontReferenceManifest(forSubtitleFile: subtitleFile) {
            return false
        }

        return true
    }

    private func videoBindingNeedsRefresh(
        metadata: SubtitleFileMetadata,
        videoFile: URL,
        videoObservation: SubtitleFileObservation?
    ) -> Bool {
        guard metadata.videoPath == videoFile.mediaPath else {
            return true
        }

        let fileSize = videoObservation?.fileSize
        let modifiedAt = videoObservation?.modifiedAt
        return !(
            metadata.videoFileSize == fileSize
                && metadata.videoModifiedAt.map { storedModifiedAt in
                    modifiedAt.map {
                        abs(
                            storedModifiedAt.timeIntervalSince1970
                                - $0.timeIntervalSince1970
                        ) < 0.001
                    } ?? false
                } ?? false
        )
    }
}
