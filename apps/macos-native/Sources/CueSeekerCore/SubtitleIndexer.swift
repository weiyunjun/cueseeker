import Foundation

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
    public var pendingVideoMetadataPaths: [String] = []
    public var presentationRefreshRequest:
        LibraryPresentationRefreshRequest = .none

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
        case videoMatching(VideoMatchingError)
        case webdav(WebDAVError)
        case smb(SMBError)
        case ftp(FTPError)
        case nfs(NFSError)
        case raw(String)

        public init(_ error: Error) {
            switch error {
            case let error as SubtitleFileScanningError:
                self = .scanning(error)
            case let error as VideoMatchingError:
                self = .videoMatching(error)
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
            case .videoMatching(let error): error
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
    let batchTimestamp: Date

    init(
        folder: URL,
        changedFiles: [PreparedSubtitleIndexFile],
        bindingRefreshes: [PreparedSubtitleBindingRefresh],
        rawCueCountRefreshes: [PreparedSubtitleRawCueCountRefresh] = [],
        assEventOffsetIndexRefreshes: [PreparedASSEventOffsetIndexRefresh] = [],
        missingVideoSubtitleFiles: [URL],
        keptSubtitlePaths: Set<String>,
        batchTimestamp: Date = Date()
    ) {
        self.folder = folder
        self.changedFiles = changedFiles
        self.bindingRefreshes = bindingRefreshes
        self.rawCueCountRefreshes = rawCueCountRefreshes
        self.assEventOffsetIndexRefreshes = assEventOffsetIndexRefreshes
        self.missingVideoSubtitleFiles = missingVideoSubtitleFiles
        self.keptSubtitlePaths = keptSubtitlePaths
        self.batchTimestamp = batchTimestamp
    }
}

struct PublishedLibraryIndexMutation: Equatable, Sendable {
    let libraryID: Int64
    let changedSubtitlePaths: Set<String>
    let affectedVideoPaths: Set<String>
    let affectedFolderPaths: Set<String>
    let clearedCueChangeNotices: Bool
    let pendingVideoMetadataPaths: Set<String>
    let presentationRefreshRequest: LibraryPresentationRefreshRequest
}

public struct SubtitleIndexer {
    private let scanner: SubtitleFileScanner
    private let matcher: VideoMatcher
    private let languageAnalyzer: SubtitleLanguageAnalyzer
    private let remoteRouter: RemoteMediaRouter
    private let loadSubtitleData: (URL) throws -> Data

    public init(
        scanner: SubtitleFileScanner = SubtitleFileScanner(),
        matcher: VideoMatcher = VideoMatcher(),
        languageAnalyzer: SubtitleLanguageAnalyzer = SubtitleLanguageAnalyzer(),
        subtitleCache: WebDAVSubtitleCache = .shared,
        webdavClient: WebDAVClient = .shared,
        smbClient: SMBClient = .shared,
        ftpClient: FTPClient = .shared,
        nfsClient: NFSClient = .shared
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
            }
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
        loadSubtitleData: @escaping (URL) throws -> Data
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
            loadSubtitleData: loadSubtitleData
        )
    }

    private init(
        scanner: SubtitleFileScanner,
        matcher: VideoMatcher,
        languageAnalyzer: SubtitleLanguageAnalyzer,
        remoteRouter: RemoteMediaRouter,
        loadSubtitleData: @escaping (URL) throws -> Data
    ) {
        self.scanner = scanner
        self.matcher = matcher
        self.languageAnalyzer = languageAnalyzer
        self.remoteRouter = remoteRouter
        self.loadSubtitleData = loadSubtitleData
    }

    /// `onProgress` reports how many subtitle files have been gone through and
    /// how many there are. The first report comes once the folder has been
    /// scanned and its videos matched, which is what tells a caller drawing a
    /// progress bar that the scan is over.
    ///
    /// A cancelled task stops between files, and nothing is published until
    /// every file has been gone through, so a stopped Index leaves this folder
    /// as it was.
    public func index(
        folder: URL,
        into database: IndexingDatabase,
        batchTimestamp: Date = Date(),
        onProgress: (@Sendable (Int, Int) -> Void)? = nil
    ) throws -> SubtitleIndexingResult {
        let isWebDAV = folder.isRemoteMediaURL
        if !isWebDAV {
            try scanner.validateReadableDirectory(folder)
        }
        let playbackDatabase = try PlaybackSubtitleDatabase(
            path: database.path,
            subtitleCache: remoteRouter.subtitleCache
        )

        var result = SubtitleIndexingResult()
        let subtitleFiles: [URL]
        let matchingVideos: [URL: URL]
        var remoteObservationsByMediaPath: [String: SubtitleFileObservation] = [:]

        if isWebDAV {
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
            for remoteFile in remoteFiles {
                remoteObservationsByMediaPath[remoteFile.url.mediaPath] = SubtitleFileObservation(
                    fileSize: remoteFile.fileSize,
                    modifiedAt: remoteFile.modifiedAt
                )
            }
            let allRemoteURLs = remoteFiles.map(\.url)
            subtitleFiles = allRemoteURLs
                .filter {
                    SubtitleFileScanner.supportedSubtitleExtensions.contains(
                        $0.pathExtension.lowercased()
                    )
                }
                .sorted { $0.mediaPath < $1.mediaPath }
            result.scannedSubtitleFiles = subtitleFiles.count
            matchingVideos = matcher.matchingVideos(
                for: subtitleFiles,
                among: allRemoteURLs
            )
        } else {
            do {
                subtitleFiles = try scanner.scanSubtitleFilesSafely(in: folder)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw SubtitleIndexingError.incomplete(
                    path: folder.mediaPath,
                    stage: .libraryScan,
                    cause: .init(error)
                )
            }
            result.scannedSubtitleFiles = subtitleFiles.count
            do {
                matchingVideos = try matcher.matchingVideos(for: subtitleFiles)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw SubtitleIndexingError.incomplete(
                    path: folder.mediaPath,
                    stage: .videoMatching,
                    cause: .init(error)
                )
            }
        }

        let existingFiles = Dictionary(
            uniqueKeysWithValues: try database.subtitleFiles().map { ($0.subtitlePath, $0) }
        )
        let existingVideoMetadataByPath: [String: SubtitleFileMetadata] = Dictionary(
            existingFiles.values.compactMap { metadata -> (String, SubtitleFileMetadata)? in
                guard let videoPath = metadata.videoPath else {
                    return nil
                }
                return (videoPath, metadata)
            },
            uniquingKeysWith: { first, _ in first }
        )
        var keptSubtitlePaths = Set<String>()
        var changedFiles: [PreparedSubtitleIndexFile] = []
        var bindingRefreshes: [PreparedSubtitleBindingRefresh] = []
        var rawCueCountRefreshes: [PreparedSubtitleRawCueCountRefresh] = []
        var assEventOffsetIndexRefreshes: [PreparedASSEventOffsetIndexRefresh] = []
        var missingVideoSubtitleFiles: [URL] = []

        enum Stage2WorkItem {
            case supplementalMetadataRefresh(
                subtitleFile: URL,
                videoFile: URL,
                metadata: SubtitleFileMetadata,
                observation: SubtitleFileObservation,
                videoObservation: SubtitleFileObservation?,
                refreshRawCueCountAndEncoding: Bool,
                refreshASSEventOffsetIndex: Bool
            )
            case fullIndex(
                subtitleFile: URL,
                videoFile: URL,
                observation: SubtitleFileObservation,
                videoObservation: SubtitleFileObservation?
            )
        }

        var workItems: [Stage2WorkItem] = []

        for subtitleFile in subtitleFiles {
            try Task.checkCancellation()
            let subtitleMediaPath = subtitleFile.mediaPath

            guard let videoFile = matchingVideos[subtitleFile] else {
                missingVideoSubtitleFiles.append(subtitleFile)
                result.skippedMissingVideo += 1
                continue
            }

            let observation: SubtitleFileObservation
            if isWebDAV {
                if let remoteObservation = remoteObservationsByMediaPath[subtitleMediaPath] {
                    observation = remoteObservation
                } else {
                    recordFileFailure(
                        subtitleFile,
                        reason: "Subtitle metadata could not be read.",
                        result: &result,
                        keptSubtitlePaths: &keptSubtitlePaths
                    )
                    continue
                }
            } else {
                do {
                    observation = try SubtitleFileObservation.capture(subtitleFile)
                } catch {
                    recordFileFailure(
                        subtitleFile,
                        reason: "Subtitle metadata could not be read.",
                        result: &result,
                        keptSubtitlePaths: &keptSubtitlePaths
                    )
                    continue
                }
            }

            let videoObservation: SubtitleFileObservation?
            if isWebDAV {
                videoObservation = remoteObservationsByMediaPath[videoFile.mediaPath]
            } else {
                videoObservation = try? SubtitleFileObservation.capture(videoFile)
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
                    keptSubtitlePaths.insert(subtitleMediaPath)
                    if isWebDAV {
                        let cachedURL = remoteRouter.subtitleCache.cachedFileURL(for: subtitleFile)
                        if !FileManager.default.fileExists(atPath: cachedURL.path),
                           let data = try? loadSubtitleData(subtitleFile) {
                            _ = try? remoteRouter.subtitleCache.storeSubtitleData(data, for: subtitleFile)
                        }
                    }
                    if videoBindingNeedsRefresh(
                        metadata: metadata,
                        videoFile: videoFile,
                        videoObservation: videoObservation
                    ) {
                        bindingRefreshes.append(
                            PreparedSubtitleBindingRefresh(
                                subtitleFile: subtitleFile,
                                videoFile: videoFile,
                                videoFileSize: videoObservation?.fileSize,
                                videoModifiedAt: videoObservation?.modifiedAt
                            )
                        )
                    }
                    result.skippedUnchangedSubtitleFiles += 1
                } else {
                    workItems.append(
                        .supplementalMetadataRefresh(
                            subtitleFile: subtitleFile,
                            videoFile: videoFile,
                            metadata: metadata,
                            observation: observation,
                            videoObservation: videoObservation,
                            refreshRawCueCountAndEncoding: needsRawCueCountOrEncoding,
                            refreshASSEventOffsetIndex: needsASSEventOffsetIndex
                        )
                    )
                }
                continue
            }

            workItems.append(
                .fullIndex(
                    subtitleFile: subtitleFile,
                    videoFile: videoFile,
                    observation: observation,
                    videoObservation: videoObservation
                )
            )
        }

        onProgress?(0, workItems.count)

        for (offset, item) in workItems.enumerated() {
            try Task.checkCancellation()
            defer { onProgress?(offset + 1, workItems.count) }

            switch item {
            case let .supplementalMetadataRefresh(
                subtitleFile,
                videoFile,
                metadata,
                observation,
                videoObservation,
                refreshRawCueCountAndEncoding,
                refreshASSEventOffsetIndex
            ):
                let subtitleMediaPath = subtitleFile.mediaPath
                let format =
                    SubtitleFormat(fileExtension: subtitleFile.pathExtension)
                    ?? metadata.subtitleFormat

                let data: Data
                do {
                    if isWebDAV {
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
                } catch {
                    recordFileFailure(
                        subtitleFile,
                        reason: "Subtitle file could not be read: \(error.localizedDescription)",
                        result: &result,
                        keptSubtitlePaths: &keptSubtitlePaths
                    )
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
                    recordFileFailure(
                        subtitleFile,
                        reason: "Subtitle file could not be decoded: \(error.localizedDescription)",
                        result: &result,
                        keptSubtitlePaths: &keptSubtitlePaths
                    )
                    continue
                }

                if refreshASSEventOffsetIndex, !isWebDAV {
                    let finalObservation: SubtitleFileObservation
                    do {
                        finalObservation = try SubtitleFileObservation.capture(subtitleFile)
                    } catch {
                        recordFileFailure(
                            subtitleFile,
                            reason: "Subtitle metadata could not be revalidated.",
                            result: &result,
                            keptSubtitlePaths: &keptSubtitlePaths
                        )
                        continue
                    }
                    guard finalObservation == observation else {
                        recordFileFailure(
                            subtitleFile,
                            reason: "Subtitle file changed while it was being indexed.",
                            result: &result,
                            keptSubtitlePaths: &keptSubtitlePaths
                        )
                        continue
                    }
                }

                if refreshRawCueCountAndEncoding {
                    let rawCueCount = SubtitleRawCueCounter.count(in: contents, format: format)
                    rawCueCountRefreshes.append(
                        PreparedSubtitleRawCueCountRefresh(
                            subtitleFile: subtitleFile,
                            rawCueCount: rawCueCount,
                            encoding: encodingName
                        )
                    )
                }

                if refreshASSEventOffsetIndex {
                    let offsetIndex = ASSEventOffsetIndexer.build(
                        from: data,
                        format: format,
                        encoding: resolvedEncoding,
                        encodingName: encodingName
                    )
                    assEventOffsetIndexRefreshes.append(
                        PreparedASSEventOffsetIndexRefresh(
                            subtitleFile: subtitleFile,
                            fileSize: observation.fileSize,
                            modifiedAt: observation.modifiedAt,
                            index: offsetIndex
                        )
                    )
                }

                keptSubtitlePaths.insert(subtitleMediaPath)
                if videoBindingNeedsRefresh(
                    metadata: metadata,
                    videoFile: videoFile,
                    videoObservation: videoObservation
                ) {
                    bindingRefreshes.append(
                        PreparedSubtitleBindingRefresh(
                            subtitleFile: subtitleFile,
                            videoFile: videoFile,
                            videoFileSize: videoObservation?.fileSize,
                            videoModifiedAt: videoObservation?.modifiedAt
                        )
                    )
                }
                result.indexedSubtitleFiles += 1

            case let .fullIndex(
                subtitleFile,
                videoFile,
                observation,
                videoObservation
            ):
                let subtitleMediaPath = subtitleFile.mediaPath
                guard let format = SubtitleFormat(fileExtension: subtitleFile.pathExtension) else {
                    continue
                }

                let data: Data
                do {
                    data = try loadSubtitleData(subtitleFile)
                } catch {
                    recordFileFailure(
                        subtitleFile,
                        reason: "Subtitle file could not be read: \(error.localizedDescription)",
                        result: &result,
                        keptSubtitlePaths: &keptSubtitlePaths
                    )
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
                    recordFileFailure(
                        subtitleFile,
                        reason: "Subtitle file could not be decoded: \(error.localizedDescription)",
                        result: &result,
                        keptSubtitlePaths: &keptSubtitlePaths
                    )
                    continue
                }

                let cueGroups: [SubtitleCueGroup]
                var assFontReferences: [ASSFontReferenceIntent] = []
                var assEventOffsetIndex: PreparedASSEventOffsetIndex?
                do {
                    switch format {
                    case .srt, .vtt:
                        cueGroups = try SRTParser.parseCueGroupsForIndexing(contents, format: format)
                    case .ass, .ssa:
                        cueGroups = try ASSParser.parseCueGroupsForIndexing(contents, format: format)
                        assFontReferences = ASSFontIntentExtractor.references(from: contents)
                        assEventOffsetIndex = ASSEventOffsetIndexer.build(
                            from: data,
                            format: format,
                            encoding: resolvedEncoding,
                            encodingName: encodingName
                        )
                    }
                } catch {
                    recordFileFailure(
                        subtitleFile,
                        reason: "Subtitle parsing did not complete: \(error)",
                        result: &result,
                        keptSubtitlePaths: &keptSubtitlePaths
                    )
                    continue
                }

                let finalObservation: SubtitleFileObservation
                if isWebDAV {
                    finalObservation = observation
                } else {
                    do {
                        finalObservation = try SubtitleFileObservation.capture(
                            subtitleFile
                        )
                    } catch {
                        recordFileFailure(
                            subtitleFile,
                            reason: "Subtitle metadata could not be revalidated.",
                            result: &result,
                            keptSubtitlePaths: &keptSubtitlePaths
                        )
                        continue
                    }
                }
                guard finalObservation == observation else {
                    recordFileFailure(
                        subtitleFile,
                        reason: "Subtitle file changed while it was being indexed.",
                        result: &result,
                        keptSubtitlePaths: &keptSubtitlePaths
                    )
                    continue
                }

                guard !cueGroups.isEmpty else {
                    continue
                }

                let rawCueCount = SubtitleRawCueCounter.count(in: contents, format: format)
                let languageAnalysis = languageAnalyzer.analyze(format: format, cueGroups: cueGroups)
                changedFiles.append(
                    PreparedSubtitleIndexFile(
                        subtitleFile: subtitleFile,
                        videoFile: videoFile,
                        format: format,
                        cueGroups: cueGroups,
                        assFontReferences: assFontReferences,
                        assEventOffsetIndex: assEventOffsetIndex,
                        fileSize: observation.fileSize,
                        modifiedAt: observation.modifiedAt,
                        rawCueCount: rawCueCount,
                        encoding: encodingName,
                        videoFileSize: videoObservation?.fileSize,
                        videoModifiedAt: videoObservation?.modifiedAt,
                        languageAnalysis: languageAnalysis,
                        refreshVideoMetadata: existingVideoMetadataByPath[
                            videoFile.mediaPath
                        ].map {
                            videoBindingNeedsRefresh(
                                metadata: $0,
                                videoFile: videoFile,
                                videoObservation: videoObservation
                            )
                        } ?? true
                    )
                )

                keptSubtitlePaths.insert(subtitleMediaPath)
                result.indexedSubtitleFiles += 1
                result.indexedSubtitleEntries += cueGroups.count
            }
        }

        let mutation = try database.publishLibraryIndex(
            PreparedLibraryIndex(
                folder: folder,
                changedFiles: changedFiles,
                bindingRefreshes: bindingRefreshes,
                rawCueCountRefreshes: rawCueCountRefreshes,
                assEventOffsetIndexRefreshes: assEventOffsetIndexRefreshes,
                missingVideoSubtitleFiles: missingVideoSubtitleFiles,
                keptSubtitlePaths: keptSubtitlePaths,
                batchTimestamp: batchTimestamp
            )
        )
        result.changedSubtitlePaths = mutation.changedSubtitlePaths.sorted()
        result.affectedVideoPaths = mutation.affectedVideoPaths.sorted()
        result.affectedFolderPaths = mutation.affectedFolderPaths.sorted()
        result.clearedCueChangeNotices =
            mutation.clearedCueChangeNotices
        result.libraryID = mutation.libraryID
        result.pendingVideoMetadataPaths =
            mutation.pendingVideoMetadataPaths.sorted()
        result.presentationRefreshRequest =
            mutation.presentationRefreshRequest

        return result
    }

    private func recordFileFailure(
        _ subtitleFile: URL,
        reason: String,
        result: inout SubtitleIndexingResult,
        keptSubtitlePaths: inout Set<String>
    ) {
        let subtitleMediaPath = subtitleFile.mediaPath
        keptSubtitlePaths.insert(subtitleMediaPath)
        result.skippedUnreadableSubtitle += 1
        result.failedFiles.append(
            SubtitleIndexingFailure(
                path: subtitleMediaPath,
                reason: reason
            )
        )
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
