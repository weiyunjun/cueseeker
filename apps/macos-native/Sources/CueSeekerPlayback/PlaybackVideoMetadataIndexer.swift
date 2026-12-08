import Foundation
import CNativePlayback
import CueSeekerCore

public struct PlaybackVideoMetadataIndexer {
    public init() {}

    @discardableResult
    public func indexDurations(
        under folder: URL,
        into database: any PlaybackVideoMetadataPersistence
    ) throws -> PlaybackVideoMetadataIndexResult {
        try database.indexVideoMetadata(
            under: folder,
            probe: Self.probeMetadata
        )
    }

    @discardableResult
    public func indexDurations(
        videoFiles: [URL],
        into database: any PlaybackVideoMetadataPersistence,
        onProgress: (@Sendable (Int, Int) -> Void)? = nil
    ) throws -> PlaybackVideoMetadataIndexResult {
        try database.indexVideoMetadata(
            videoFiles: videoFiles,
            onProgress: onProgress,
            probe: Self.probeMetadata
        )
    }

    public static func probePlayableVideo(
        for videoFile: URL,
        remoteRouter: RemoteMediaRouter = .shared
    ) throws -> VideoPlayabilityProbeOutcome {
        if !videoFile.isRemoteMediaURL {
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

            do {
                let metadata = try SFXMediaMetadataInspector.playableVideoMetadata(
                    atMediaPath: videoFile.path,
                    httpHeaders: nil
                )
                return .playable(convertMetadata(metadata, videoFile: videoFile))
            } catch {
                let nsError = error as NSError
                if nsError.domain == SFXNativePlaybackErrorDomain,
                   nsError.code == SFXMediaMetadataErrorCode.blockingIO.rawValue {
                    throw SubtitleFileScanner.blockingError(from: error, path: videoFile.path)
                        ?? SubtitleFileScanningError.diskIOError(videoFile.path)
                }
                if let blocking = SubtitleFileScanner.blockingError(from: error, path: videoFile.path) {
                    throw blocking
                }
                return .invalid
            }
        }

        if videoFile.isWebDAVURL {
            let playableInput: WebDAVPlayableInput
            do {
                playableInput = try remoteRouter.webdavClient.resolvePlayableInputThrowing(for: videoFile)
            } catch {
                if RemoteMediaRouter.isBlockingSingleFileError(error) {
                    throw error
                }
                return .invalid
            }
            do {
                let metadata = try SFXMediaMetadataInspector.playableVideoMetadata(
                    atMediaPath: playableInput.inputPath,
                    httpHeaders: playableInput.httpHeaders
                )
                return .playable(convertMetadata(metadata, videoFile: videoFile))
            } catch {
                let nsError = error as NSError
                if nsError.domain == SFXNativePlaybackErrorDomain {
                    switch nsError.code {
                    case SFXMediaMetadataErrorCode.httpUnauthorized.rawValue:
                        throw WebDAVError.authenticationFailed
                    case SFXMediaMetadataErrorCode.httpServerError.rawValue:
                        throw WebDAVError.httpError(statusCode: 500)
                    case SFXMediaMetadataErrorCode.blockingIO.rawValue:
                        throw WebDAVError.networkError(nsError.localizedDescription)
                    default:
                        return .invalid
                    }
                }
                return .invalid
            }
        }

        remoteRouter.clearLastStreamTransportError(for: videoFile)
        let playableInput = remoteRouter.resolvePlayableInput(for: videoFile)
        do {
            let metadata = try SFXMediaMetadataInspector.playableVideoMetadata(
                atMediaPath: playableInput.inputPath,
                httpHeaders: playableInput.httpHeaders
            )
            _ = remoteRouter.consumeLastStreamTransportError(for: videoFile)
            return .playable(convertMetadata(metadata, videoFile: videoFile))
        } catch {
            if let transportError = remoteRouter.consumeLastStreamTransportError(for: videoFile) {
                throw transportError
            }
            let nsError = error as NSError
            if nsError.domain == SFXNativePlaybackErrorDomain,
               (nsError.code == SFXMediaMetadataErrorCode.blockingIO.rawValue
                || nsError.code == SFXMediaMetadataErrorCode.httpServerError.rawValue) {
                throw remoteNetworkError(for: videoFile, message: nsError.localizedDescription)
            }
            return .invalid
        }
    }

    private static func remoteNetworkError(for videoFile: URL, message: String) -> Error {
        switch videoFile.remoteMediaProtocol {
        case .smb:
            return SMBError.networkError(message)
        case .ftp:
            return FTPError.networkError(message)
        case .nfs:
            return NFSError.networkError(message)
        case .webdav, nil:
            return WebDAVError.networkError(message)
        }
    }

    private static func probeMetadata(for videoFile: URL) throws -> ProbedVideoMediaMetadata {
        let playableInput = RemoteMediaRouter.shared.resolvePlayableInput(
            for: videoFile
        )
        let metadata = try SFXMediaMetadataInspector.metadata(
            atMediaPath: playableInput.inputPath,
            httpHeaders: playableInput.httpHeaders
        )
        return convertMetadata(metadata, videoFile: videoFile)
    }

    private static func convertMetadata(
        _ metadata: SFXMediaMetadata,
        videoFile: URL
    ) -> ProbedVideoMediaMetadata {
        let containerFormat: String?
        if let formatName = metadata.formatName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !formatName.isEmpty {
            let resolved = MediaDetailFormatter.resolvedVideoContainerExtension(
                formatName: formatName,
                majorBrand: metadata.majorBrand,
                videoCodec: metadata.videoCodec,
                fallbackExtension: videoFile.pathExtension
            )
            containerFormat = resolved.isEmpty ? nil : resolved
        } else {
            containerFormat = nil
        }
        let hdrMetadata: VideoHDRMetadata?
        if let probedHDR = metadata.hdrMetadata {
            let standards = probedHDR.standards.compactMap(VideoHDRStandard.init(rawValue:))
            let candidate = VideoHDRMetadata(
                standards: standards,
                dolbyVisionProfile: probedHDR.dolbyVisionProfile?.intValue,
                dolbyVisionCompatibilityID: probedHDR.dolbyVisionCompatibilityID?.intValue,
                colorPrimaries: probedHDR.colorPrimaries,
                transferFunction: probedHDR.transferFunction,
                masteringDisplayPrimaries: probedHDR.masteringDisplayPrimaries,
                masteringDisplayMinLuminance: probedHDR.masteringDisplayMinLuminance?.doubleValue,
                masteringDisplayMaxLuminance: probedHDR.masteringDisplayMaxLuminance?.doubleValue,
                maxCLL: probedHDR.maxCLL?.intValue,
                maxFALL: probedHDR.maxFALL?.intValue
            )
            hdrMetadata = candidate.isEmpty ? nil : candidate
        } else {
            hdrMetadata = nil
        }
        return ProbedVideoMediaMetadata(
            durationSeconds: metadata.durationSeconds?.doubleValue,
            videoWidth: metadata.videoWidth?.intValue,
            videoHeight: metadata.videoHeight?.intValue,
            frameRate: metadata.frameRate?.doubleValue,
            videoCodec: metadata.videoCodec,
            videoBitDepth: metadata.videoBitDepth?.intValue,
            videoPixelFormat: metadata.videoPixelFormat,
            containerFormat: containerFormat,
            hdrMetadata: hdrMetadata,
            audioTracks: metadata.audioTracks.map {
                VideoAudioTrack(
                    language: $0.language,
                    title: $0.title,
                    codec: $0.codec,
                    channels: $0.channels?.intValue,
                    sampleRate: $0.sampleRate?.intValue,
                    bitDepth: $0.bitDepth?.intValue
                )
            }
        )
    }
}
