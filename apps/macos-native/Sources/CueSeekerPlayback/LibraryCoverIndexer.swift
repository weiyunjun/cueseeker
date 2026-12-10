import Foundation
import CNativePlayback
import CueSeekerCore

public struct LibraryCoverIndexer: Sendable {
    public static let algorithmVersion = LibraryCoverCandidateScorer.algorithmVersion

    public static func recommendedMaxConcurrentVideos(for folder: URL) -> Int {
        folder.isRemoteMediaURL ? 2 : ProcessInfo.processInfo.activeProcessorCount
    }

    public struct Configuration: Sendable {
        public let candidatePercentages: [Double]
        public let scoringWidth: Int
        public let scoringHeight: Int
        public let maxConcurrentVideos: Int
        public let coverDirectory: URL
        public let ffmpegPath: String?
        public let displayRenditionCommitToken: LibraryCoverDisplayRenditionCommitToken?

        /// `maxConcurrentVideos` defaults to the core count, about as many
        /// covers as ever ran at once: the 32 it used to be were held to that
        /// by the threads the covers then shared with the rest of the App.
        public init(
            candidatePercentages: [Double] = [0.20, 0.30, 0.40, 0.50, 0.60],
            scoringWidth: Int = 320,
            scoringHeight: Int = 180,
            maxConcurrentVideos: Int = ProcessInfo.processInfo.activeProcessorCount,
            coverDirectory: URL,
            ffmpegPath: String? = nil,
            displayRenditionCommitToken: LibraryCoverDisplayRenditionCommitToken? = nil
        ) {
            self.candidatePercentages = candidatePercentages
                .filter { $0.isFinite && $0 > 0 && $0 < 1 }
                .sorted()
            self.scoringWidth = max(64, scoringWidth)
            self.scoringHeight = max(36, scoringHeight)
            self.maxConcurrentVideos = max(1, maxConcurrentVideos)
            self.coverDirectory = coverDirectory
            self.ffmpegPath = ffmpegPath
            self.displayRenditionCommitToken = displayRenditionCommitToken
        }
    }

    private enum FFmpegCommand: Sendable {
        case absolute(URL)
        case environment
    }

    private typealias GenerationJob = LibraryCoverCandidateScorer.GenerationJob
    private typealias GenerationResult = LibraryCoverCandidateScorer.GenerationResult
    private typealias ScoredCandidate = LibraryCoverCandidateScorer.ScoredCandidate

    /// A cover waits on ffmpeg for most of its time. It waits here, never on
    /// the threads Search, the pages and the cover images run on, which would
    /// otherwise stay taken until the last cover is done.
    private static let generationQueue = DispatchQueue(
        label: "app.cueseeker.library-cover-generation",
        qos: .utility,
        attributes: .concurrent
    )

    private let configuration: Configuration
    private let ffmpegCommand: FFmpegCommand

    public init(configuration: Configuration) {
        self.configuration = configuration
        self.ffmpegCommand = Self.resolveFFmpegCommand(configuredPath: configuration.ffmpegPath)
    }

    private static let perVideoSamplingBudgetSeconds: TimeInterval = 25.0

    public func prepareCovers(
        videos: [LibraryCoverEligibleVideo],
        affectedVideoPaths: Set<String> = [],
        from database: any LibraryCoverPersistence,
        remoteRouter: RemoteMediaRouter = .shared,
        watchdog: IndexReadWatchdog? = nil,
        verifyRootReachable: (@Sendable () throws -> Void)? = nil,
        onProgress: (@Sendable (Int, Int) -> Void)? = nil
    ) async throws -> LibraryCoverCandidateScorer.PreparedCovers {
        try await LibraryCoverCandidateScorer.prepareCovers(
            videos: videos,
            affectedVideoPaths: affectedVideoPaths,
            coverDirectory: configuration.coverDirectory,
            algorithmVersion: Self.algorithmVersion,
            from: database
        ) { jobs in
            try await self.generateCovers(
                for: jobs,
                remoteRouter: remoteRouter,
                watchdog: watchdog,
                verifyRootReachable: verifyRootReachable,
                onProgress: onProgress
            )
        }
    }

    @discardableResult
    public func commitPreparedCovers(
        _ prepared: LibraryCoverCandidateScorer.PreparedCovers,
        under folders: [URL],
        affectedFolderPaths: Set<String> = [],
        into database: any LibraryCoverPersistence
    ) throws -> LibraryCoverIndexingResult {
        try LibraryCoverCandidateScorer.commitPreparedCovers(
            prepared,
            under: folders,
            affectedFolderPaths: affectedFolderPaths,
            coverDirectory: configuration.coverDirectory,
            displayRenditionCommitToken: configuration.displayRenditionCommitToken,
            algorithmVersion: Self.algorithmVersion,
            into: database
        )
    }

    private func generateCovers(
        for jobs: [GenerationJob],
        remoteRouter: RemoteMediaRouter,
        watchdog: IndexReadWatchdog?,
        verifyRootReachable: (@Sendable () throws -> Void)?,
        onProgress: (@Sendable (Int, Int) -> Void)? = nil
    ) async throws -> [GenerationResult] {
        onProgress?(0, jobs.count)
        guard !jobs.isEmpty else { return [] }
        let limit = min(configuration.maxConcurrentVideos, jobs.count)
        var nextIndex = 0
        var results: [GenerationResult] = []
        results.reserveCapacity(jobs.count)

        return try await withThrowingTaskGroup(of: GenerationResult.self) { group in
            func enqueue(_ job: GenerationJob) {
                group.addTask(priority: .utility) {
                    let run: @Sendable () throws -> GenerationResult = {
                        try self.generateCover(for: job, remoteRouter: remoteRouter, verifyRootReachable: verifyRootReachable)
                    }
                    if let watchdog { return try await watchdog.runDetached(on: Self.generationQueue, run) }
                    return try await withCheckedThrowingContinuation { cont in
                        Self.generationQueue.async { cont.resume(with: Result(catching: run)) }
                    }
                }
            }
            for _ in 0..<limit { enqueue(jobs[nextIndex]); nextIndex += 1 }
            do {
                while let result = try await group.next() {
                    results.append(result)
                    onProgress?(results.count, jobs.count)
                    if let abortError = watchdog?.currentAbortError() { throw abortError }
                    try Task.checkCancellation()
                    if nextIndex < jobs.count { enqueue(jobs[nextIndex]); nextIndex += 1 }
                }
            } catch {
                group.cancelAll()
                watchdog?.cancel()
                throw error
            }
            return results
        }
    }

    private func generateCover(
        for job: GenerationJob,
        remoteRouter: RemoteMediaRouter,
        verifyRootReachable: (@Sendable () throws -> Void)?
    ) throws -> GenerationResult {
        do {
            try IndexReadWatchdog.checkCurrentAborted()
            guard let duration = job.video.duration, duration.isFinite, duration > 0 else {
                throw LibraryCoverGenerationError.missingDuration
            }
            guard !configuration.candidatePercentages.isEmpty else {
                throw LibraryCoverGenerationError.emptyCandidatePercentages
            }

            if configuration.ffmpegPath == nil {
                let sampled = try sampleAndEncodeCoverInProcess(
                    videoPath: job.video.videoPath,
                    duration: duration,
                    remoteRouter: remoteRouter
                )
                return GenerationResult(
                    order: job.order,
                    video: job.video,
                    coverURL: job.coverURL,
                    displayURL: job.displayURL,
                    existingCover: job.existingCover,
                    masterData: sampled.masterData,
                    displayRendition: sampled.displayRendition,
                    sourceTimeMilliseconds: sampled.best.timestampMilliseconds,
                    score: sampled.best.totalScore,
                    status: .generated,
                    errorMessage: nil
                )
            }

            let candidates = try configuration.candidatePercentages.map { percentage in
                let timestampMilliseconds = max(0, Int((duration * percentage * 1000).rounded()))
                let rawFrame = try captureScoringFrame(
                    videoPath: job.video.videoPath,
                    timestampMilliseconds: timestampMilliseconds
                )
                let metrics = try LibraryCoverCandidateScorer.score(
                    rawFrame: rawFrame,
                    width: configuration.scoringWidth,
                    height: configuration.scoringHeight
                )
                return ScoredCandidate(
                    timestampMilliseconds: timestampMilliseconds,
                    qualityScore: metrics.qualityScore,
                    histogram: metrics.histogram,
                    totalScore: metrics.qualityScore
                )
            }

            let best = LibraryCoverCandidateScorer.bestCandidate(from: candidates)
            let encodedCover = try encodeFullResolutionCover(
                videoPath: job.video.videoPath,
                timestampMilliseconds: best.timestampMilliseconds,
                to: job.coverURL
            )

            return GenerationResult(
                order: job.order,
                video: job.video,
                coverURL: job.coverURL,
                displayURL: job.displayURL,
                existingCover: job.existingCover,
                masterData: encodedCover.masterData,
                displayRendition: encodedCover.displayRendition,
                sourceTimeMilliseconds: best.timestampMilliseconds,
                score: best.totalScore,
                status: .generated,
                errorMessage: nil
            )
        } catch {
            if let abortError = IndexReadWatchdog.current?.currentAbortError() { throw abortError }
            let nsError = error as NSError
            if nsError.domain == SFXNativePlaybackErrorDomain {
                switch nsError.code {
                case SFXMediaMetadataErrorCode.cancelled.rawValue: throw CancellationError()
                case SFXMediaMetadataErrorCode.idleReadTimeout.rawValue:
                    let url = URL.fromMediaPath(job.video.videoPath)
                    throw IndexIOError.idleReadTimeout(isRemote: url.isRemoteMediaURL, protocolKind: url.remoteMediaProtocol)
                case SFXMediaMetadataErrorCode.httpUnauthorized.rawValue: throw WebDAVError.authenticationFailed
                case SFXMediaMetadataErrorCode.coverSamplingBudgetExceeded.rawValue: break
                default: try verifyRootReachable?()
                }
            } else if RemoteMediaRouter.isImmediateSingleFileAbortError(error) {
                throw error
            } else if !(error is LibraryCoverGenerationError) {
                try verifyRootReachable?()
            }
            return GenerationResult(order: job.order, video: job.video, coverURL: job.coverURL, displayURL: job.displayURL, existingCover: job.existingCover, masterData: nil, displayRendition: nil, sourceTimeMilliseconds: 0, score: nil, status: .failed, errorMessage: String(describing: error))
        }
    }

    private func sampleAndEncodeCoverInProcess(
        videoPath: String,
        duration: Double,
        remoteRouter: RemoteMediaRouter
    ) throws -> (
        best: ScoredCandidate,
        masterData: Data,
        displayRendition: LibraryCoverEncodedDisplayRendition
    ) {
        let timestamps = configuration.candidatePercentages.map { percentage in
            NSNumber(value: max(0, Int((duration * percentage * 1000).rounded())))
        }
        let videoURL = URL.fromMediaPath(videoPath)
        let playableInput: WebDAVPlayableInput
        if videoURL.isWebDAVURL {
            playableInput = try remoteRouter.webdavClient.resolvePlayableInputThrowing(for: videoURL)
        } else {
            playableInput = remoteRouter.resolvePlayableInput(for: videoURL)
        }
        let sampledFrames = try SFXMediaMetadataInspector.sampleCoverFrames(
            atMediaPath: playableInput.inputPath,
            httpHeaders: playableInput.httpHeaders,
            timestampsMilliseconds: timestamps,
            scoringWidth: configuration.scoringWidth,
            scoringHeight: configuration.scoringHeight,
            idleTimeoutSeconds: IndexReadWatchdog.currentIdleTimeoutSeconds,
            totalBudgetSeconds: Self.perVideoSamplingBudgetSeconds,
            isCancelled: { IndexReadWatchdog.isCurrentAborted || Task.isCancelled },
            onIOActivity: IndexReadWatchdog.currentIOStateUpdater()
        )
        return try IndexReadWatchdog.withLocalCompute {
            try IndexReadWatchdog.checkCurrentAborted()
            var candidates: [ScoredCandidate] = []
            var frameByTimestamp: [Int: SFXMediaCoverCandidateFrame] = [:]
            candidates.reserveCapacity(sampledFrames.count)
            for sampledFrame in sampledFrames {
                let metrics = try LibraryCoverCandidateScorer.score(
                    rawFrame: sampledFrame.scoringRGB24Data,
                    width: configuration.scoringWidth,
                    height: configuration.scoringHeight
                )
                candidates.append(
                    ScoredCandidate(
                        timestampMilliseconds: sampledFrame.timestampMilliseconds,
                        qualityScore: metrics.qualityScore,
                        histogram: metrics.histogram,
                        totalScore: metrics.qualityScore
                    )
                )
                frameByTimestamp[sampledFrame.timestampMilliseconds] = sampledFrame
            }
            let best = LibraryCoverCandidateScorer.bestCandidate(from: candidates)
            guard let winningFrame = frameByTimestamp[best.timestampMilliseconds] ?? sampledFrames.first else {
                throw LibraryCoverGenerationError.emptyCandidatePercentages
            }
            let masterData = try LibraryCoverDisplayRenditionGenerator.masterJPEGData(
                from: winningFrame.cgImage
            )
            let displayRendition = try LibraryCoverDisplayRenditionGenerator().encode(
                masterImage: winningFrame.cgImage
            )
            return (
                best: best,
                masterData: masterData,
                displayRendition: displayRendition
            )
        }
    }

    private func captureScoringFrame(
        videoPath: String,
        timestampMilliseconds: Int
    ) throws -> Data {
        let timeString = Self.ffmpegTimeString(milliseconds: timestampMilliseconds)
        let size = "\(configuration.scoringWidth):\(configuration.scoringHeight)"
        let filter = "scale=\(size):force_original_aspect_ratio=decrease:reset_sar=1,pad=\(size):(ow-iw)/2:(oh-ih)/2:color=black"
        let resolvedInput = RemoteMediaRouter.shared.resolvePlayableInput(for: URL.fromMediaPath(videoPath))
        var arguments = [
            "-nostdin",
            "-hide_banner",
            "-loglevel", "error"
        ]
        if let headers = resolvedInput.httpHeaders {
            arguments += ["-headers", headers]
        }
        arguments += [
            "-ss", timeString,
            "-i", resolvedInput.inputPath,
            "-frames:v", "1",
            "-an",
            "-sn",
            "-dn",
            "-vf", filter,
            "-pix_fmt", "rgb24",
            "-f", "rawvideo",
            "pipe:1"
        ]

        let output = try runFFmpeg(arguments: arguments, capturesStandardOutput: true)
        let expectedByteCount = configuration.scoringWidth * configuration.scoringHeight * 3
        guard output.count >= expectedByteCount else {
            throw LibraryCoverGenerationError.shortFrameData(output.count, expectedByteCount)
        }

        return output.count == expectedByteCount ? output : output.prefix(expectedByteCount)
    }

    private func encodeFullResolutionCover(
        videoPath: String,
        timestampMilliseconds: Int,
        to coverURL: URL
    ) throws -> (
        masterData: Data,
        displayRendition: LibraryCoverEncodedDisplayRendition
    ) {
        let temporaryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("cueseeker-cover-\(UUID().uuidString).jpg")
        try? FileManager.default.removeItem(at: temporaryURL)
        defer {
            try? FileManager.default.removeItem(at: temporaryURL)
        }

        let resolvedInput = RemoteMediaRouter.shared.resolvePlayableInput(for: URL.fromMediaPath(videoPath))
        let probe = try? SFXMediaMetadataInspector.containerProbe(
            atMediaPath: resolvedInput.inputPath,
            httpHeaders: resolvedInput.httpHeaders
        )
        let swapsVideoDimensions = probe?.swapsVideoDimensions ?? false
        let scaleFilter = SFXFFmpegPixelAspectRatioScaleFilterWithColorMatrix(
            swapsVideoDimensions,
            probe?.inferredColorMatrix
        )
        var arguments = [
            "-nostdin",
            "-hide_banner",
            "-loglevel", "error",
            "-y"
        ]
        if let headers = resolvedInput.httpHeaders {
            arguments += ["-headers", headers]
        }
        arguments += [
            "-ss", Self.ffmpegTimeString(milliseconds: timestampMilliseconds),
            "-i", resolvedInput.inputPath,
            "-frames:v", "1",
            "-an",
            "-sn",
            "-dn",
            "-vf", scaleFilter,
            "-q:v", "2",
            temporaryURL.path
        ]

        _ = try runFFmpeg(arguments: arguments, capturesStandardOutput: false)
        let displayRendition = try LibraryCoverDisplayRenditionGenerator().encode(
            masterURL: temporaryURL
        )
        return (
            masterData: try Data(contentsOf: temporaryURL),
            displayRendition: displayRendition
        )
    }

    private func runFFmpeg(
        arguments: [String],
        capturesStandardOutput: Bool
    ) throws -> Data {
        let process = Process()
        switch ffmpegCommand {
        case .absolute(let url):
            process.executableURL = url
            process.arguments = arguments
        case .environment:
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["ffmpeg"] + arguments
        }
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.qualityOfService = .utility

        let outputPipe = capturesStandardOutput ? Pipe() : nil
        if let outputPipe {
            process.standardOutput = outputPipe
        } else {
            process.standardOutput = FileHandle.nullDevice
        }

        try process.run()
        let output = outputPipe?.fileHandleForReading.readDataToEndOfFile() ?? Data()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw LibraryCoverGenerationError.ffmpegExit(process.terminationStatus)
        }

        return output
    }

    private static func ffmpegTimeString(milliseconds: Int) -> String {
        String(format: "%.3f", Double(max(0, milliseconds)) / 1000.0)
    }

    private static func resolveFFmpegCommand(configuredPath: String?) -> FFmpegCommand {
        let candidates = [
            configuredPath.map(URL.init(fileURLWithPath:)),
            Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/ffmpeg"),
            URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg"),
            URL(fileURLWithPath: "/usr/local/bin/ffmpeg")
        ].compactMap { $0 }

        for url in candidates where FileManager.default.isExecutableFile(atPath: url.path) {
            return .absolute(url)
        }

        return .environment
    }
}
