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
    public var refreshedVideoMetadata = false
    public var libraryIDs: [Int64] = []
    public var presentationRefreshRequestsByLibraryID:
        [Int64: LibraryPresentationRefreshRequest] = [:]
    public var changeDetails = TaskIndexChangeDetails()
    public var mediaCounts = IndexedMediaCounts(folderCount: 0, videoCount: 0, subtitleCount: 0)

    public init() {}

    public var libraryID: Int64? { libraryIDs.first }

    public var presentationRefreshRequest: LibraryPresentationRefreshRequest {
        libraryID.flatMap { presentationRefreshRequestsByLibraryID[$0] } ?? .none
    }

    public var hasIndexedContentChanges: Bool {
        !changedSubtitlePaths.isEmpty || !affectedVideoPaths.isEmpty
            || !affectedFolderPaths.isEmpty
    }

    public var requiresExcerptRefresh: Bool {
        hasIndexedContentChanges || clearedCueChangeNotices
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
        case indexIO(IndexIOError)
        case webdav(WebDAVError)
        case smb(SMBError)
        case ftp(FTPError)
        case nfs(NFSError)
        case raw(String)

        public init(_ error: Error) {
            switch error {
            case let error as SubtitleFileScanningError:
                self = .scanning(error)
            case let error as IndexIOError:
                self = .indexIO(error)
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
            case .indexIO(let error): error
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
    case noValidPairs(path: String)

    public var errorDescription: String? {
        switch self {
        case let .incomplete(_, _, cause):
            return cause.errorDescription
        case .noValidPairs:
            return "No valid video and subtitle pairs found."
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
    var changedFiles: [PreparedSubtitleIndexFile] = []
    var bindingRefreshes: [PreparedSubtitleBindingRefresh] = []
    var rawCueCountRefreshes: [PreparedSubtitleRawCueCountRefresh] = []
    var assEventOffsetIndexRefreshes: [PreparedASSEventOffsetIndexRefresh] = []
    var missingVideoSubtitleFiles: [URL] = []
    var keptSubtitlePaths: Set<String> = []
    var probedVideoMetadataByPath: [String: ProbedVideoMediaMetadata] = [:]
    var volumeIdentity: LocalVolumeIdentity? = nil
    var batchTimestamp: Date = Date()
}

struct PublishedLibraryIndexMutation: Equatable, Sendable {
    let libraryIDs: [Int64]
    let changedSubtitlePaths: Set<String>
    let affectedVideoPaths: Set<String>
    let affectedFolderPaths: Set<String>
    let clearedCueChangeNotices: Bool
    let refreshedVideoMetadata: Bool
    let presentationRefreshRequestsByLibraryID: [Int64: LibraryPresentationRefreshRequest]
    let changeDetails: TaskIndexChangeDetails
    let mediaCounts: IndexedMediaCounts
}

public struct PreparedSubtitleIndexBatch: Sendable {
    public let folders: [URL]
    public let coverCandidateVideos: [LibraryCoverEligibleVideo]
    public let reprobedVideoPaths: Set<String>
    public let hasSubtitleContentChanges: Bool
    fileprivate let folderStates: [SubtitleIndexer.FolderScanState]
    fileprivate let partialResult: SubtitleIndexingResult
}

public struct SubtitleIndexer {
    public typealias VideoPlayabilityProbe = @Sendable (URL) throws -> VideoPlayabilityProbeOutcome

    fileprivate struct FolderScanState: Sendable {
        let folder: URL
        let isRemote: Bool
        let expectedVolume: LocalVolumeIdentity?
        let subtitleFiles: [URL]
        let candidateVideosBySubtitle: [URL: [URL]]
        let remoteObservationsByMediaPath: [String: SubtitleFileObservation]
        var prepared: PreparedLibraryIndex
    }

    private struct SubtitleWorkItem {
        enum Kind {
            case supplemental(
                metadata: SubtitleFileMetadata,
                refreshRawCueCountAndEncoding: Bool,
                refreshASSEventOffsetIndex: Bool
            )
            case full
        }

        let folderIndex: Int
        let subtitleFile: URL
        let candidateVideos: [URL]
        let observation: SubtitleFileObservation
        let kind: Kind
    }

    private struct SurvivingSubtitle {
        enum Payload {
            case unchanged(
                metadata: SubtitleFileMetadata,
                rawCueCountRefresh: PreparedSubtitleRawCueCountRefresh? = nil,
                assOffsetRefresh: PreparedASSEventOffsetIndexRefresh? = nil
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

        let folderIndex: Int
        let subtitleFile: URL
        let observation: SubtitleFileObservation
        let candidateVideos: [URL]
        let payload: Payload
    }

    private enum CandidateVideoEvaluation {
        case validUnchanged(SubtitleFileObservation)
        case validProbed(SubtitleFileObservation, ProbedVideoMediaMetadata?)
        case writeInProgressExisting(SubtitleFileObservation)
        case invalid
    }

    private let scanner: SubtitleFileScanner
    private let matcher: VideoMatcher
    private let languageAnalyzer: SubtitleLanguageAnalyzer
    private let remoteRouter: RemoteMediaRouter
    private let loadSubtitleData: (URL) throws -> Data
    private let videoPlayabilityProbe: VideoPlayabilityProbe?

    private var probesVideoMetadata: Bool { videoPlayabilityProbe != nil }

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
        self.init(
            scanner: scanner,
            matcher: matcher,
            languageAnalyzer: languageAnalyzer,
            subtitleCache: subtitleCache,
            webdavClient: webdavClient,
            smbClient: smbClient,
            ftpClient: ftpClient,
            nfsClient: nfsClient,
            loadSubtitleData: nil,
            videoPlayabilityProbe: videoPlayabilityProbe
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
        loadSubtitleData: ((URL) throws -> Data)? = nil,
        videoPlayabilityProbe: VideoPlayabilityProbe? = nil
    ) {
        let router = RemoteMediaRouter(
            webdavClient: webdavClient,
            smbClient: smbClient,
            ftpClient: ftpClient,
            nfsClient: nfsClient,
            subtitleCache: subtitleCache
        )
        self.scanner = scanner
        self.matcher = matcher
        self.languageAnalyzer = languageAnalyzer
        self.remoteRouter = router
        self.loadSubtitleData = loadSubtitleData ?? { url in
            try router.downloadAndCacheSubtitleData(from: url)
        }
        self.videoPlayabilityProbe = videoPlayabilityProbe
    }

    public static func defaultCoreVideoPlayabilityProbe(
        _ videoFile: URL
    ) throws -> VideoPlayabilityProbeOutcome {
        if !videoFile.isRemoteMediaURL,
           try SubtitleFileScanner.readableLocalRegularFileAttributes(videoFile) == nil
        {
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
    /// single transaction. Any blocking error, zero-valid-pair root, or cancellation
    /// before commit leaves the database completely untouched.
    public func index(
        folders rawFolders: [URL],
        into database: IndexingDatabase,
        batchTimestamp: Date = Date(),
        onStageProgress: (@Sendable (SubtitleIndexingStage, URL, Int, Int) -> Void)? = nil
    ) throws -> SubtitleIndexingResult {
        guard let batch = try prepareIndex(
            folders: rawFolders,
            into: database,
            batchTimestamp: batchTimestamp,
            onStageProgress: onStageProgress
        ) else {
            return SubtitleIndexingResult()
        }
        return try commitPreparedIndex(batch, into: database)
    }

    /// Runs Stages 1–3 (scan, subtitle parse, video probe) without writing to
    /// SQLite, returning a prepared batch that callers can generate covers for
    /// in memory before committing atomically via `commitPreparedIndex`.
    public func prepareIndex(
        folders rawFolders: [URL],
        into database: IndexingDatabase,
        batchTimestamp: Date = Date(),
        onStageProgress: (@Sendable (SubtitleIndexingStage, URL, Int, Int) -> Void)? = nil
    ) throws -> PreparedSubtitleIndexBatch? {
        var folders: [URL] = []
        var seenFolderPaths = Set<String>()
        for rawFolder in rawFolders {
            let standardized = rawFolder.standardizedMediaURL
            if seenFolderPaths.insert(standardized.mediaPath).inserted {
                folders.append(standardized)
            }
        }
        guard !folders.isEmpty else {
            return nil
        }

        let playbackDatabase = try PlaybackSubtitleDatabase(
            path: database.path,
            subtitleCache: remoteRouter.subtitleCache
        )

        var result = SubtitleIndexingResult()
        var folderStates: [FolderScanState] = []
        folderStates.reserveCapacity(folders.count)

        // Stage 1: Scan all target folders & validate storage volumes / remote roots
        var cumulativeFoldersScanned = 0
        for folder in folders {
            try IndexReadWatchdog.checkCurrentAborted()
            if cumulativeFoldersScanned == 0 {
                onStageProgress?(.scanningFiles, folder, 0, 0)
            }
            let baseCount = cumulativeFoldersScanned
            var folderScannedCount = 0
            let state = try scanFolder(
                folder,
                database: database,
                batchTimestamp: batchTimestamp
            ) { count in
                folderScannedCount = count
                onStageProgress?(.scanningFiles, folder, baseCount + count, 0)
            }
            cumulativeFoldersScanned = baseCount + max(1, folderScannedCount)
            result.scannedSubtitleFiles += state.subtitleFiles.count
            folderStates.append(state)
        }

        // Snapshot existing DB state before Stage 2 & Stage 3
        let existingFiles = Dictionary(
            uniqueKeysWithValues: try database.subtitleFiles().map { ($0.subtitlePath, $0) }
        )
        let indexedVideoStates = try database.indexedVideoStates()
        let tombstonedUserCoverVideoPaths = try database.tombstonedUserCoverVideoPaths()

        var workItems: [SubtitleWorkItem] = []
        var survivingSubtitles: [SurvivingSubtitle] = []

        // Partition scanned subtitles into unchanged / supplemental / full
        for folderIndex in folderStates.indices {
            let state = folderStates[folderIndex]
            for subtitleFile in state.subtitleFiles {
                try Task.checkCancellation()
                let subtitleMediaPath = subtitleFile.mediaPath

                guard let candidateVideos = state.candidateVideosBySubtitle[subtitleFile],
                      !candidateVideos.isEmpty
                else {
                    folderStates[folderIndex].prepared.missingVideoSubtitleFiles.append(subtitleFile)
                    result.skippedMissingVideo += 1
                    continue
                }

                guard let observation = try subtitleObservation(
                    for: subtitleFile,
                    state: state,
                    result: &result
                ) else {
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
                    let needsASSEventOffsetIndex = metadata.subtitleFormat.usesASSSemantics
                        ? try !playbackDatabase.hasCurrentASSEventOffsetIndex(
                            forSubtitleFile: subtitleFile,
                            fileSize: observation.fileSize,
                            modifiedAt: observation.modifiedAt
                        )
                        : false
                    if !needsRawCueCountOrEncoding, !needsASSEventOffsetIndex {
                        if state.isRemote,
                           try !ensureRemoteSubtitleCached(subtitleFile, state: state, result: &result)
                        {
                            continue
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
                            SubtitleWorkItem(
                                folderIndex: folderIndex,
                                subtitleFile: subtitleFile,
                                candidateVideos: candidateVideos,
                                observation: observation,
                                kind: .supplemental(
                                    metadata: metadata,
                                    refreshRawCueCountAndEncoding: needsRawCueCountOrEncoding,
                                    refreshASSEventOffsetIndex: needsASSEventOffsetIndex
                                )
                            )
                        )
                    }
                    continue
                }

                workItems.append(
                    SubtitleWorkItem(
                        folderIndex: folderIndex,
                        subtitleFile: subtitleFile,
                        candidateVideos: candidateVideos,
                        observation: observation,
                        kind: .full
                    )
                )
            }
        }

        // Stage 2: Read, decode, and fault-tolerantly parse subtitles
        onStageProgress?(.indexingSubtitles, folders[0], 0, workItems.count)

        for (offset, item) in workItems.enumerated() {
            try IndexReadWatchdog.checkCurrentAborted()
            let folderIndex = item.folderIndex
            let itemFolder = folderStates[folderIndex].folder
            defer { onStageProgress?(.indexingSubtitles, itemFolder, offset + 1, workItems.count) }

            switch item.kind {
            case let .supplemental(metadata, refreshRawCueCountAndEncoding, refreshASSEventOffsetIndex):
                let format = SubtitleFormat(fileExtension: item.subtitleFile.pathExtension)
                    ?? metadata.subtitleFormat
                guard let decoded = try readAndDecodeSubtitle(
                    item.subtitleFile,
                    format: format,
                    initialObservation: item.observation,
                    state: &folderStates[folderIndex],
                    existingFiles: existingFiles,
                    preferRemoteCache: true,
                    result: &result
                ) else {
                    continue
                }
                if refreshASSEventOffsetIndex,
                   try recordIfSubtitleModifiedDuringRead(
                        item.subtitleFile,
                        initialObservation: item.observation,
                        state: &folderStates[folderIndex],
                        existingFiles: existingFiles,
                        result: &result
                   )
                {
                    continue
                }

                let rawCueCountRefresh = refreshRawCueCountAndEncoding
                    ? PreparedSubtitleRawCueCountRefresh(
                        subtitleFile: item.subtitleFile,
                        rawCueCount: SubtitleRawCueCounter.count(in: decoded.contents, format: format),
                        encoding: decoded.encodingName
                    )
                    : nil
                let assOffsetRefresh = refreshASSEventOffsetIndex
                    ? PreparedASSEventOffsetIndexRefresh(
                        subtitleFile: item.subtitleFile,
                        fileSize: item.observation.fileSize,
                        modifiedAt: item.observation.modifiedAt,
                        index: ASSEventOffsetIndexer.build(
                            from: decoded.data,
                            format: format,
                            encoding: decoded.encoding,
                            encodingName: decoded.encodingName
                        )
                    )
                    : nil
                survivingSubtitles.append(
                    SurvivingSubtitle(
                        folderIndex: folderIndex,
                        subtitleFile: item.subtitleFile,
                        observation: item.observation,
                        candidateVideos: item.candidateVideos,
                        payload: .unchanged(
                            metadata: metadata,
                            rawCueCountRefresh: rawCueCountRefresh,
                            assOffsetRefresh: assOffsetRefresh
                        )
                    )
                )

            case .full:
                guard let format = SubtitleFormat(fileExtension: item.subtitleFile.pathExtension),
                      let decoded = try readAndDecodeSubtitle(
                          item.subtitleFile,
                          format: format,
                          initialObservation: item.observation,
                          state: &folderStates[folderIndex],
                          existingFiles: existingFiles,
                          preferRemoteCache: false,
                          result: &result
                      )
                else {
                    continue
                }

                let cueGroups: [SubtitleCueGroup]
                var assFontReferences: [ASSFontReferenceIntent] = []
                var assEventOffsetIndex: PreparedASSEventOffsetIndex?
                switch format {
                case .srt, .vtt:
                    cueGroups = SRTParser.parseCueGroups(decoded.contents, format: format)
                case .ass, .ssa:
                    cueGroups = ASSParser.parseCueGroups(decoded.contents, format: format)
                    assFontReferences = ASSFontIntentExtractor.references(from: decoded.contents)
                    assEventOffsetIndex = ASSEventOffsetIndexer.build(
                        from: decoded.data,
                        format: format,
                        encoding: decoded.encoding,
                        encodingName: decoded.encodingName
                    )
                }

                if try recordIfSubtitleModifiedDuringRead(
                    item.subtitleFile,
                    initialObservation: item.observation,
                    state: &folderStates[folderIndex],
                    existingFiles: existingFiles,
                    result: &result
                ) {
                    continue
                }

                guard !cueGroups.isEmpty else {
                    continue
                }

                survivingSubtitles.append(
                    SurvivingSubtitle(
                        folderIndex: folderIndex,
                        subtitleFile: item.subtitleFile,
                        observation: item.observation,
                        candidateVideos: item.candidateVideos,
                        payload: .fullParsed(
                            format: format,
                            cueGroups: cueGroups,
                            assFontReferences: assFontReferences,
                            assEventOffsetIndex: assEventOffsetIndex,
                            rawCueCount: SubtitleRawCueCounter.count(in: decoded.contents, format: format),
                            encoding: decoded.encodingName,
                            languageAnalysis: languageAnalyzer.analyze(format: format, cueGroups: cueGroups)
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
            if let existing = indexedVideoStates[videoPath],
               !probesVideoMetadata || existing.hasProbedMetadata
            {
                let state = folderStates[surviving.folderIndex]
                let quickObs: SubtitleFileObservation? = state.isRemote
                    ? state.remoteObservationsByMediaPath[videoPath]
                    : (try? SubtitleFileScanner.readableLocalRegularFileAttributes(primaryVideo)).map {
                        SubtitleFileObservation(fileSize: $0.fileSize, modifiedAt: $0.modifiedAt)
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
            let evaluation = try evaluateCandidateVideoUncached(videoFile, videoPath: videoPath, folderIndex: folderIndex)
            videoEvaluationsByPath[videoPath] = evaluation
            return evaluation
        }

        func evaluateCandidateVideoUncached(
            _ videoFile: URL,
            videoPath: String,
            folderIndex: Int
        ) throws -> CandidateVideoEvaluation {
            let state = folderStates[folderIndex]
            let observation: SubtitleFileObservation
            if state.isRemote {
                guard let remoteObs = state.remoteObservationsByMediaPath[videoPath],
                      remoteObs.fileSize.map({ $0 > 0 }) ?? true
                else {
                    return .invalid
                }
                observation = remoteObs
            } else {
                guard let localObs = try captureLocalObservation(
                    videoFile,
                    requireNonEmpty: true,
                    state: state,
                    stage: .videoMatching
                ) else {
                    return .invalid
                }
                observation = localObs
            }

            if let existing = indexedVideoStates[videoPath],
               Self.isVideoObservationUnchanged(existing: existing, current: observation),
               !probesVideoMetadata || existing.hasProbedMetadata
            {
                return .validUnchanged(observation)
            }

            try IndexReadWatchdog.checkCurrentAborted()
            if !primaryProbeCandidatePaths.contains(videoPath) {
                totalVideosToProbe += 1
            }

            let probeOutcome: VideoPlayabilityProbeOutcome
            if let probe = videoPlayabilityProbe {
                do {
                    probeOutcome = try probe(videoFile)
                } catch {
                    try verifyRootOrRethrow(error, state: state, stage: .videoMatching)
                    probeOutcome = .invalid
                }
                if case .invalid = probeOutcome {
                    try verifyRootOnline(state, stage: .videoMatching)
                }
            } else {
                probeOutcome = .playable(nil)
            }

            probedVideosCount += 1
            onStageProgress?(
                .readingVideoInfo,
                state.folder,
                probedVideosCount,
                max(probedVideosCount, totalVideosToProbe)
            )

            if !state.isRemote, videoPlayabilityProbe != nil {
                guard let finalObservation = try captureLocalObservation(
                    videoFile,
                    requireNonEmpty: false,
                    state: state,
                    stage: .videoMatching
                ) else {
                    return .invalid
                }
                if finalObservation != observation {
                    return indexedVideoStates[videoPath].map {
                        .writeInProgressExisting(
                            SubtitleFileObservation(fileSize: $0.fileSize, modifiedAt: $0.modifiedAt)
                        )
                    } ?? .invalid
                }
            }

            switch probeOutcome {
            case .playable(let metadata): return .validProbed(observation, metadata)
            case .invalid: return .invalid
            }
        }

        var coverCandidatesByVideoPath: [String: LibraryCoverEligibleVideo] = [:]
        var reprobedVideoPaths = Set<String>()

        for surviving in survivingSubtitles {
            try IndexReadWatchdog.checkCurrentAborted()
            let folderIndex = surviving.folderIndex
            let subtitleFile = surviving.subtitleFile
            let subtitleMediaPath = subtitleFile.mediaPath
            let existingSubtitle = existingFiles[subtitleMediaPath]

            var matched: (url: URL, evaluation: CandidateVideoEvaluation)?
            for candidate in surviving.candidateVideos {
                let evaluation = try evaluateCandidateVideo(candidate, folderIndex: folderIndex)
                switch evaluation {
                case .validUnchanged, .validProbed:
                    matched = (candidate, evaluation)
                case .writeInProgressExisting where existingSubtitle?.videoPath == candidate.mediaPath:
                    matched = (candidate, evaluation)
                case .writeInProgressExisting, .invalid:
                    continue
                }
                break
            }

            guard let (videoFile, evaluation) = matched else {
                folderStates[folderIndex].prepared.missingVideoSubtitleFiles.append(subtitleFile)
                result.skippedMissingVideo += 1
                continue
            }

            let videoObservation: SubtitleFileObservation
            let wasProbed: Bool
            let isWriteInProgressPreserved: Bool
            let probedDuration: Double?
            switch evaluation {
            case .validUnchanged(let obs):
                (videoObservation, wasProbed, isWriteInProgressPreserved, probedDuration) = (obs, false, false, nil)
            case .validProbed(let obs, let metadata):
                (videoObservation, wasProbed, isWriteInProgressPreserved, probedDuration) = (obs, true, false, metadata?.durationSeconds)
                if let metadata {
                    folderStates[folderIndex].prepared.probedVideoMetadataByPath[videoFile.mediaPath] = metadata
                }
            case .writeInProgressExisting(let obs):
                (videoObservation, wasProbed, isWriteInProgressPreserved, probedDuration) = (obs, false, true, nil)
            case .invalid:
                continue
            }

            folderStates[folderIndex].prepared.keptSubtitlePaths.insert(subtitleMediaPath)

            let videoMediaPath = videoFile.mediaPath
            if wasProbed && !isWriteInProgressPreserved {
                reprobedVideoPaths.insert(videoMediaPath)
            }
            let existingVideo = indexedVideoStates[videoMediaPath]
            let subtitleFormat = SubtitleFormat(fileExtension: subtitleFile.pathExtension)
                ?? existingSubtitle?.subtitleFormat
                ?? .srt
            let candidateVideo = LibraryCoverEligibleVideo(
                videoFileID: existingVideo?.id ?? 0,
                videoPath: videoMediaPath,
                videoName: videoFile.lastPathComponent,
                fileSize: videoObservation.fileSize,
                duration: probedDuration ?? existingVideo?.duration,
                subtitlePath: subtitleMediaPath,
                subtitleFormat: subtitleFormat,
                folderPath: MediaFolderPathMatching.folderPath(forSubtitlePath: subtitleMediaPath),
                hasUserCover: existingVideo?.hasUserCover
                    ?? tombstonedUserCoverVideoPaths.contains(videoMediaPath)
            )
            if let existingCandidate = coverCandidatesByVideoPath[videoMediaPath] {
                if VideoSubtitles.compareSubtitles(
                    lhsSubtitlePath: candidateVideo.subtitlePath,
                    lhsFormat: candidateVideo.subtitleFormat,
                    rhsSubtitlePath: existingCandidate.subtitlePath,
                    rhsFormat: existingCandidate.subtitleFormat,
                    forVideoPath: videoMediaPath
                ) {
                    coverCandidatesByVideoPath[videoMediaPath] = candidateVideo
                }
            } else {
                coverCandidatesByVideoPath[videoMediaPath] = candidateVideo
            }

            switch surviving.payload {
            case let .unchanged(metadata, rawCueCountRefresh, assOffsetRefresh):
                if let rawCueCountRefresh {
                    folderStates[folderIndex].prepared.rawCueCountRefreshes.append(rawCueCountRefresh)
                }
                if let assOffsetRefresh {
                    folderStates[folderIndex].prepared.assEventOffsetIndexRefreshes.append(assOffsetRefresh)
                }
                if !isWriteInProgressPreserved,
                   videoBindingNeedsRefresh(
                       metadata: metadata,
                       videoFile: videoFile,
                       videoObservation: videoObservation
                   )
                {
                    folderStates[folderIndex].prepared.bindingRefreshes.append(
                        PreparedSubtitleBindingRefresh(
                            subtitleFile: subtitleFile,
                            videoFile: videoFile,
                            videoFileSize: videoObservation.fileSize,
                            videoModifiedAt: videoObservation.modifiedAt
                        )
                    )
                }
                if rawCueCountRefresh != nil || assOffsetRefresh != nil {
                    result.indexedSubtitleFiles += 1
                } else {
                    result.skippedUnchangedSubtitleFiles += 1
                }

            case let .fullParsed(
                format,
                cueGroups,
                assFontReferences,
                assEventOffsetIndex,
                rawCueCount,
                encoding,
                languageAnalysis
            ):
                folderStates[folderIndex].prepared.changedFiles.append(
                    PreparedSubtitleIndexFile(
                        subtitleFile: subtitleFile,
                        videoFile: videoFile,
                        format: format,
                        cueGroups: cueGroups,
                        assFontReferences: assFontReferences,
                        assEventOffsetIndex: assEventOffsetIndex,
                        fileSize: surviving.observation.fileSize,
                        modifiedAt: surviving.observation.modifiedAt,
                        rawCueCount: rawCueCount,
                        encoding: encoding,
                        videoFileSize: videoObservation.fileSize,
                        videoModifiedAt: videoObservation.modifiedAt,
                        languageAnalysis: languageAnalysis,
                        refreshVideoMetadata: !isWriteInProgressPreserved && wasProbed
                    )
                )
                result.indexedSubtitleFiles += 1
                result.indexedSubtitleEntries += cueGroups.count
            }
        }

        // Pre-commit validation: cancellation, local volume online, and >= 1 valid pair per root
        try IndexReadWatchdog.checkCurrentAborted()
        for state in folderStates {
            try validateLocalVolume(state, stage: .libraryScan)
            if state.prepared.keptSubtitlePaths.isEmpty {
                throw SubtitleIndexingError.noValidPairs(path: state.folder.mediaPath)
            }
        }

        let sortedCoverCandidates = coverCandidatesByVideoPath.values.sorted { lhs, rhs in
            MediaSorting.compareLibraryVideos(
                lhs.libraryVideo,
                rhs.libraryVideo,
                selectedRoots: folders
            )
        }

        let hasSubtitleContentChanges = folderStates.contains { state in
            if !state.prepared.changedFiles.isEmpty { return true }
            let prefixes = MediaFolderPathMatching.folderPathPrefixes(for: state.folder)
            return existingFiles.keys.contains { path in
                !state.prepared.keptSubtitlePaths.contains(path)
                    && prefixes.contains(where: { path.hasPrefix($0) })
            }
        }

        return PreparedSubtitleIndexBatch(
            folders: folders,
            coverCandidateVideos: sortedCoverCandidates,
            reprobedVideoPaths: reprobedVideoPaths,
            hasSubtitleContentChanges: hasSubtitleContentChanges,
            folderStates: folderStates,
            partialResult: result
        )
    }

    public func validateLocalVolumes(for batch: PreparedSubtitleIndexBatch) throws {
        for state in batch.folderStates {
            try validateLocalVolume(state, stage: .libraryScan)
        }
    }

    public func commitPreparedIndex(
        _ batch: PreparedSubtitleIndexBatch,
        into database: IndexingDatabase
    ) throws -> SubtitleIndexingResult {
        try Task.checkCancellation()
        try validateLocalVolumes(for: batch)

        var result = batch.partialResult
        let mutation = try database.publishLibraryIndices(batch.folderStates.map(\.prepared))
        result.changedSubtitlePaths = mutation.changedSubtitlePaths.sorted()
        result.affectedVideoPaths = mutation.affectedVideoPaths.sorted()
        result.affectedFolderPaths = mutation.affectedFolderPaths.sorted()
        result.clearedCueChangeNotices = mutation.clearedCueChangeNotices
        result.refreshedVideoMetadata = mutation.refreshedVideoMetadata
        result.libraryIDs = mutation.libraryIDs
        result.presentationRefreshRequestsByLibraryID = mutation.presentationRefreshRequestsByLibraryID
        result.changeDetails = mutation.changeDetails
        result.mediaCounts = mutation.mediaCounts

        return result
    }

    private func scanFolder(
        _ folder: URL,
        database: IndexingDatabase,
        batchTimestamp: Date,
        onFolderScanned: ((Int) -> Void)? = nil
    ) throws -> FolderScanState {
        if folder.isRemoteMediaURL {
            let remoteFiles = try wrapBlocking(folder.mediaPath, stage: .libraryScan) {
                try remoteRouter.scanDirectoryTree(
                    rootURL: folder,
                    onFolderScanned: onFolderScanned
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
                .filter { SubtitleFileScanner.supportedSubtitleExtensions.contains($0.pathExtension.lowercased()) }
                .sorted { $0.mediaPath < $1.mediaPath }
            return FolderScanState(
                folder: folder,
                isRemote: true,
                expectedVolume: nil,
                subtitleFiles: subtitleFiles,
                candidateVideosBySubtitle: matcher.matchingVideoCandidates(
                    for: subtitleFiles,
                    among: allRemoteURLs
                ),
                remoteObservationsByMediaPath: remoteObservations,
                prepared: PreparedLibraryIndex(folder: folder, batchTimestamp: batchTimestamp)
            )
        }

        let persistedVolume = try database.rootFolderVolumeIdentity(for: folder)
        let scanOutput = try wrapBlocking(folder.mediaPath, stage: .libraryScan) {
            try scanner.scanSubtitleFilesWithVolume(
                in: folder,
                expectedVolume: persistedVolume,
                onFolderScanned: onFolderScanned
            )
        }
        let candidatesBySubtitle = try wrapBlocking(folder.mediaPath, stage: .videoMatching) {
            try matcher.matchingVideoCandidates(for: scanOutput.subtitleFiles)
        }
        return FolderScanState(
            folder: folder,
            isRemote: false,
            expectedVolume: persistedVolume ?? scanOutput.volumeIdentity,
            subtitleFiles: scanOutput.subtitleFiles,
            candidateVideosBySubtitle: candidatesBySubtitle,
            remoteObservationsByMediaPath: [:],
            prepared: PreparedLibraryIndex(
                folder: folder,
                volumeIdentity: scanOutput.volumeIdentity,
                batchTimestamp: batchTimestamp
            )
        )
    }

    private func wrapBlocking<T>(_ path: String, stage: SubtitleIndexingError.Stage, _ body: () throws -> T) throws -> T {
        do {
            return try body()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if let abortError = IndexReadWatchdog.current?.currentAbortError() {
                if abortError is CancellationError { throw abortError }
                throw SubtitleIndexingError.incomplete(path: path, stage: stage, cause: .init(abortError))
            }
            throw SubtitleIndexingError.incomplete(path: path, stage: stage, cause: .init(error))
        }
    }

    private func validateLocalVolume(_ state: FolderScanState, stage: SubtitleIndexingError.Stage) throws {
        guard !state.isRemote else { return }
        _ = try wrapBlocking(state.folder.mediaPath, stage: stage) {
            try scanner.validateLocalRootOnlineAndReadable(for: state.folder, expectedVolume: state.expectedVolume)
        }
    }

    private func verifyRootOnline(_ state: FolderScanState, stage: SubtitleIndexingError.Stage) throws {
        try IndexReadWatchdog.checkCurrentAborted()
        if state.isRemote {
            try wrapBlocking(state.folder.mediaPath, stage: stage) { try remoteRouter.verifyRootDirectoryReachable(at: state.folder) }
        } else {
            try validateLocalVolume(state, stage: stage)
        }
    }

    private func verifyRootOrRethrow(_ error: Error, state: FolderScanState, stage: SubtitleIndexingError.Stage) throws {
        if error is CancellationError { throw error }
        if let abortError = IndexReadWatchdog.current?.currentAbortError() {
            if abortError is CancellationError { throw abortError }
            throw SubtitleIndexingError.incomplete(path: state.folder.mediaPath, stage: stage, cause: .init(abortError))
        }
        if RemoteMediaRouter.isImmediateSingleFileAbortError(error) {
            throw SubtitleIndexingError.incomplete(path: state.folder.mediaPath, stage: stage, cause: .init(error))
        }
        try verifyRootOnline(state, stage: stage)
    }

    private func captureLocalObservation(
        _ file: URL,
        requireNonEmpty: Bool,
        state: FolderScanState,
        stage: SubtitleIndexingError.Stage
    ) throws -> SubtitleFileObservation? {
        do {
            guard let attrs = try SubtitleFileScanner.readableLocalRegularFileAttributes(
                file,
                requireNonEmpty: requireNonEmpty
            ) else {
                return nil
            }
            return SubtitleFileObservation(fileSize: attrs.fileSize, modifiedAt: attrs.modifiedAt)
        } catch {
            try verifyRootOrRethrow(error, state: state, stage: stage)
            return nil
        }
    }

    private func subtitleObservation(
        for subtitleFile: URL,
        state: FolderScanState,
        result: inout SubtitleIndexingResult
    ) throws -> SubtitleFileObservation? {
        let observation: SubtitleFileObservation
        if state.isRemote {
            guard let remoteObservation = state.remoteObservationsByMediaPath[subtitleFile.mediaPath] else {
                recordFileFailure(subtitleFile, reason: "Subtitle metadata could not be read.", result: &result)
                return nil
            }
            observation = remoteObservation
        } else {
            guard let localObservation = try captureLocalObservation(
                subtitleFile,
                requireNonEmpty: false,
                state: state,
                stage: .libraryScan
            ) else {
                recordFileFailure(subtitleFile, reason: "Subtitle file could not be read.", result: &result)
                return nil
            }
            observation = localObservation
        }
        if let fileSize = observation.fileSize, fileSize <= 0 {
            recordFileFailure(subtitleFile, reason: "Subtitle file is empty.", result: &result)
            return nil
        }
        return observation
    }

    private func ensureRemoteSubtitleCached(
        _ subtitleFile: URL,
        state: FolderScanState,
        result: inout SubtitleIndexingResult
    ) throws -> Bool {
        let cachedURL = remoteRouter.subtitleCache.cachedFileURL(for: subtitleFile)
        guard !FileManager.default.fileExists(atPath: cachedURL.path) else {
            return true
        }
        do {
            let data = try loadSubtitleData(subtitleFile)
            IndexReadWatchdog.withLocalCompute {
                _ = try? remoteRouter.subtitleCache.storeSubtitleData(data, for: subtitleFile)
            }
            return true
        } catch {
            try verifyRootOrRethrow(error, state: state, stage: .libraryScan)
            recordFileFailure(
                subtitleFile,
                reason: "Subtitle file could not be read: \(error.localizedDescription)",
                result: &result
            )
            return false
        }
    }

    private func recordIfSubtitleModifiedDuringRead(
        _ subtitleFile: URL,
        initialObservation: SubtitleFileObservation,
        state: inout FolderScanState,
        existingFiles: [String: SubtitleFileMetadata],
        result: inout SubtitleIndexingResult
    ) throws -> Bool {
        guard !state.isRemote,
              let current = try captureLocalObservation(
                  subtitleFile,
                  requireNonEmpty: false,
                  state: state,
                  stage: .libraryScan
              ),
              current != initialObservation
        else {
            return false
        }
        let subtitleMediaPath = subtitleFile.mediaPath
        if existingFiles[subtitleMediaPath] != nil {
            state.prepared.keptSubtitlePaths.insert(subtitleMediaPath)
        }
        recordFileFailure(
            subtitleFile,
            reason: "Subtitle file changed while it was being indexed.",
            result: &result
        )
        return true
    }

    private func readAndDecodeSubtitle(
        _ subtitleFile: URL,
        format: SubtitleFormat,
        initialObservation: SubtitleFileObservation,
        state: inout FolderScanState,
        existingFiles: [String: SubtitleFileMetadata],
        preferRemoteCache: Bool,
        result: inout SubtitleIndexingResult
    ) throws -> (data: Data, contents: String, encoding: String.Encoding, encodingName: String)? {
        let data: Data
        do {
            if preferRemoteCache, state.isRemote {
                let cachedURL = remoteRouter.subtitleCache.cachedFileURL(for: subtitleFile)
                if FileManager.default.fileExists(atPath: cachedURL.path),
                   let cachedData = try? Data(contentsOf: cachedURL),
                   initialObservation.fileSize == nil || Int64(cachedData.count) == initialObservation.fileSize
                {
                    data = cachedData
                } else {
                    let loadedData = try loadSubtitleData(subtitleFile)
                    IndexReadWatchdog.withLocalCompute {
                        _ = try? remoteRouter.subtitleCache.storeSubtitleData(loadedData, for: subtitleFile)
                    }
                    data = loadedData
                }
            } else {
                data = try loadSubtitleData(subtitleFile)
            }
        } catch {
            try verifyRootOrRethrow(error, state: state, stage: .libraryScan)
            recordFileFailure(
                subtitleFile,
                reason: "Subtitle file could not be read: \(error.localizedDescription)",
                result: &result
            )
            return nil
        }

        if try recordIfSubtitleModifiedDuringRead(
            subtitleFile,
            initialObservation: initialObservation,
            state: &state,
            existingFiles: existingFiles,
            result: &result
        ) {
            return nil
        }

        do {
            let decoded = try SubtitleTextDecoder.decodeWithResolvedEncoding(data, format: format)
            return (data, decoded.contents, decoded.encoding, decoded.encodingName)
        } catch {
            if try recordIfSubtitleModifiedDuringRead(
                subtitleFile,
                initialObservation: initialObservation,
                state: &state,
                existingFiles: existingFiles,
                result: &result
            ) {
                return nil
            }
            recordFileFailure(
                subtitleFile,
                reason: "Subtitle file could not be decoded: \(error.localizedDescription)",
                result: &result
            )
            return nil
        }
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

    private static func datesMatch(_ lhs: Date?, _ rhs: Date?) -> Bool {
        guard let lhs, let rhs else { return false }
        return abs(lhs.timeIntervalSince1970 - rhs.timeIntervalSince1970) < 0.001
    }

    private static func isVideoObservationUnchanged(
        existing: IndexingDatabase.IndexedVideoState,
        current: SubtitleFileObservation
    ) -> Bool {
        guard let existingSize = existing.fileSize,
              existingSize > 0,
              existingSize == current.fileSize
        else {
            return false
        }
        return datesMatch(existing.modifiedAt, current.modifiedAt)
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
              Self.datesMatch(metadata.modifiedAt, modifiedAt),
              try database.firstCueGroupID(forSubtitleFile: subtitleFile) != nil,
              try database.hasCurrentSubtitleLanguageManifest(forSubtitleFile: subtitleFile),
              try playbackDatabase.hasCurrentPlaybackFinishMetadata(forSubtitleFile: subtitleFile)
        else {
            return false
        }
        if metadata.subtitleFormat.usesASSSemantics,
           try !playbackDatabase.hasCurrentASSFontReferenceManifest(forSubtitleFile: subtitleFile)
        {
            return false
        }
        return true
    }

    private func videoBindingNeedsRefresh(
        metadata: SubtitleFileMetadata,
        videoFile: URL,
        videoObservation: SubtitleFileObservation?
    ) -> Bool {
        metadata.videoPath != videoFile.mediaPath
            || metadata.videoFileSize != videoObservation?.fileSize
            || !Self.datesMatch(metadata.videoModifiedAt, videoObservation?.modifiedAt)
    }
}
