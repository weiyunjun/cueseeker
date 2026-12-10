import Foundation

public struct VideoMatcher {
    public static let defaultVideoExtensions = [
        "mkv", "mp4", "webm", "flv", "avi", "mov",
        "ts", "m2ts", "mts", "m4v", "rmvb", "rm",
        "wmv", "mpg", "mpeg", "vob", "asf", "f4v",
        "ogv", "3gp"
    ]

    private struct VideoCandidate {
        let url: URL
        let nameAfterRemovingOneExtension: String
        let nameAfterRemovingTwoExtensions: String?
        let extensionPriority: Int
    }

    private let fileManager: FileManager
    private let videoExtensions: [String]

    public init(
        fileManager: FileManager = .default,
        videoExtensions: [String] = Self.defaultVideoExtensions
    ) {
        self.fileManager = fileManager
        self.videoExtensions = videoExtensions.map { $0.lowercased() }
    }

    public func matchingVideo(for subtitleFile: URL) throws -> URL? {
        try matchingVideoCandidates(for: subtitleFile).first
    }

    public func matchingVideoCandidates(for subtitleFile: URL) throws -> [URL] {
        let directory = subtitleFile.deletingLastPathComponent()
        return matchingVideoCandidates(
            for: subtitleFile,
            videoCandidates: try videos(in: directory)
        )
    }

    public func matchingVideos(
        for subtitleFiles: [URL]
    ) throws -> [URL: URL] {
        let candidatesBySubtitle = try matchingVideoCandidates(for: subtitleFiles)
        var matches: [URL: URL] = [:]
        matches.reserveCapacity(candidatesBySubtitle.count)
        for (subtitleFile, candidates) in candidatesBySubtitle {
            if let preferred = candidates.first {
                matches[subtitleFile] = preferred
            }
        }
        return matches
    }

    public func matchingVideoCandidates(
        for subtitleFiles: [URL]
    ) throws -> [URL: [URL]] {
        let filesByDirectory = Dictionary(
            grouping: subtitleFiles
        ) {
            $0.deletingLastPathComponent().mediaPath
        }
        var matches: [URL: [URL]] = [:]
        for files in filesByDirectory.values {
            try Task.checkCancellation()
            guard let first = files.first else {
                continue
            }
            let candidates = try videos(
                in: first.deletingLastPathComponent()
            )
            for subtitleFile in files {
                let ordered = matchingVideoCandidates(
                    for: subtitleFile,
                    videoCandidates: candidates
                )
                if !ordered.isEmpty {
                    matches[subtitleFile] = ordered
                }
            }
        }
        return matches
    }

    public func matchingVideos(
        for subtitleFiles: [URL],
        among allFileURLs: [URL]
    ) -> [URL: URL] {
        let candidatesBySubtitle = matchingVideoCandidates(
            for: subtitleFiles,
            among: allFileURLs
        )
        var matches: [URL: URL] = [:]
        matches.reserveCapacity(candidatesBySubtitle.count)
        for (subtitleFile, candidates) in candidatesBySubtitle {
            if let preferred = candidates.first {
                matches[subtitleFile] = preferred
            }
        }
        return matches
    }

    public func matchingVideoCandidates(
        for subtitleFiles: [URL],
        among allFileURLs: [URL]
    ) -> [URL: [URL]] {
        let candidatesByDirectory: [String: [VideoCandidate]] = Dictionary(
            grouping: allFileURLs,
            by: { $0.deletingLastPathComponent().mediaPath }
        ).mapValues { urls in
            urls.compactMap { url in
                videoCandidate(for: url)
            }
        }

        var matches: [URL: [URL]] = [:]
        for subtitleFile in subtitleFiles {
            let directoryPath = subtitleFile.deletingLastPathComponent().mediaPath
            let candidates = candidatesByDirectory[directoryPath] ?? []
            let ordered = matchingVideoCandidates(
                for: subtitleFile,
                videoCandidates: candidates
            )
            if !ordered.isEmpty {
                matches[subtitleFile] = ordered
            }
        }
        return matches
    }

    private func matchingVideoCandidates(
        for subtitleFile: URL,
        videoCandidates: [VideoCandidate]
    ) -> [URL] {
        let subtitleBaseName = subtitleFile.deletingPathExtension().lastPathComponent
        let subtitleNames = Self.candidateBaseNames(for: subtitleBaseName)
            .map(Self.normalizedName)
        guard let subtitleNameAfterRemovingOneExtension = subtitleNames.first else {
            return []
        }

        var ordered: [URL] = []
        var seenPaths = Set<String>()
        func appendOrdered(_ matches: [VideoCandidate]) {
            for candidate in orderedVideos(from: matches) {
                if seenPaths.insert(candidate.url.mediaPath).inserted {
                    ordered.append(candidate.url)
                }
            }
        }

        appendOrdered(
            videoCandidates.filter {
                $0.nameAfterRemovingOneExtension == subtitleNameAfterRemovingOneExtension
            }
        )
        appendOrdered(
            videoCandidates.filter {
                $0.nameAfterRemovingTwoExtensions == subtitleNameAfterRemovingOneExtension
            }
        )

        if subtitleNames.count == 2 {
            let subtitleNameAfterRemovingTwoExtensions = subtitleNames[1]
            appendOrdered(
                videoCandidates.filter {
                    $0.nameAfterRemovingOneExtension == subtitleNameAfterRemovingTwoExtensions
                }
            )
            appendOrdered(
                videoCandidates.filter {
                    $0.nameAfterRemovingTwoExtensions == subtitleNameAfterRemovingTwoExtensions
                }
            )
        }

        return ordered
    }

    /// Pairs subtitle file names with video file names by the same rules as
    /// `matchingVideos(for:)`, without touching the file system. Every name is
    /// a bare file name from one directory; the result maps each matched
    /// subtitle name to its video name.
    public func matchingVideoNames(
        subtitleFileNames: [String],
        among fileNames: [String]
    ) -> [String: String] {
        let directory = URL(fileURLWithPath: "/")
        let candidates = fileNames.compactMap {
            videoCandidate(fileName: $0, in: directory)
        }
        var matches: [String: String] = [:]
        for subtitleName in subtitleFileNames {
            if let video = matchingVideoCandidates(
                for: directory.appendingPathComponent(subtitleName),
                videoCandidates: candidates
            ).first {
                matches[subtitleName] = video.lastPathComponent
            }
        }
        return matches
    }

    private func videos(in directory: URL) throws -> [VideoCandidate] {
        try IndexReadWatchdog.checkCurrentAborted()
        let contents: [URL]
        do {
            contents = try IndexReadWatchdog.withActiveIO {
                try fileManager.contentsOfDirectory(
                    at: directory,
                    includingPropertiesForKeys: nil,
                    options: [.skipsSubdirectoryDescendants]
                )
            }
            IndexReadWatchdog.reportCurrentIOProgress()
        } catch {
            if let blockingError = SubtitleFileScanner.blockingError(
                from: error,
                path: directory.path
            ) {
                throw blockingError
            }
            return []
        }

        var result: [VideoCandidate] = []
        for url in contents {
            try IndexReadWatchdog.checkCurrentAborted()
            guard let candidate = videoCandidate(
                fileName: url.lastPathComponent,
                in: directory
            ) else {
                continue
            }
            let attributes: [FileAttributeKey: Any]
            do {
                attributes = try IndexReadWatchdog.withActiveIO {
                    try fileManager.attributesOfItem(
                        atPath: url.path
                    )
                }
                IndexReadWatchdog.reportCurrentIOProgress()
            } catch {
                if let blockingError = SubtitleFileScanner.blockingError(
                    from: error,
                    path: url.mediaPath
                ) {
                    throw blockingError
                }
                continue
            }
            guard attributes[.type] as? FileAttributeType == .typeRegular else {
                continue
            }
            result.append(candidate)
        }
        return result
    }

    private func videoCandidate(fileName: String, in directory: URL) -> VideoCandidate? {
        videoCandidate(for: directory.appendingPathComponent(fileName))
    }

    private func videoCandidate(for url: URL) -> VideoCandidate? {
        guard let extensionPriority = videoExtensions.firstIndex(
            of: url.pathExtension.lowercased()
        ) else {
            return nil
        }

        let baseNames = Self.candidateBaseNames(
            for: url.deletingPathExtension().lastPathComponent
        ).map(Self.normalizedName)

        guard let nameAfterRemovingOneExtension = baseNames.first else {
            return nil
        }

        return VideoCandidate(
            url: url,
            nameAfterRemovingOneExtension: nameAfterRemovingOneExtension,
            nameAfterRemovingTwoExtensions: baseNames.count == 2 ? baseNames[1] : nil,
            extensionPriority: extensionPriority
        )
    }

    private func orderedVideos(from candidates: [VideoCandidate]) -> [VideoCandidate] {
        candidates.sorted { lhs, rhs in
            if lhs.extensionPriority != rhs.extensionPriority {
                return lhs.extensionPriority < rhs.extensionPriority
            }

            return Self.normalizedName(lhs.url.lastPathComponent)
                < Self.normalizedName(rhs.url.lastPathComponent)
        }
    }

    private static func normalizedName(_ value: String) -> String {
        value.precomposedStringWithCanonicalMapping
    }

    public static func candidateBaseNames(for baseName: String) -> [String] {
        var candidates = [baseName]

        if let suffixSeparator = baseName.lastIndex(of: "."),
           suffixSeparator != baseName.startIndex {
            let stripped = String(baseName[..<suffixSeparator])
            if !stripped.isEmpty {
                candidates.append(stripped)
            }
        }

        return candidates
    }
}
