import Foundation
import CNativePlayback
import CueSeekerCore

public enum PlaybackVideoMetadataIndexer {
    public static func probePlayableVideo(
        for videoFile: URL,
        remoteRouter: RemoteMediaRouter = .shared,
        verifyLocalFile: Bool = true
    ) throws -> VideoPlayabilityProbeOutcome {
        let inputPath: String
        let httpHeaders: String?

        if !videoFile.isRemoteMediaURL {
            if verifyLocalFile {
                guard try SubtitleFileScanner.readableLocalRegularFileAttributes(videoFile) != nil else {
                    return .invalid
                }
            }
            inputPath = videoFile.path
            httpHeaders = nil
        } else if videoFile.isWebDAVURL {
            let playableInput: WebDAVPlayableInput
            do {
                playableInput = try remoteRouter.webdavClient.resolvePlayableInputThrowing(for: videoFile)
            } catch {
                if RemoteMediaRouter.isImmediateSingleFileAbortError(error)
                    || RemoteMediaRouter.isBlockingSingleFileError(error) {
                    throw error
                }
                return .invalid
            }
            inputPath = playableInput.inputPath
            httpHeaders = playableInput.httpHeaders
        } else {
            let playableInput = remoteRouter.resolvePlayableInput(for: videoFile)
            inputPath = playableInput.inputPath
            httpHeaders = playableInput.httpHeaders
        }

        do {
            let metadata = try SFXMediaMetadataInspector.playableVideoMetadata(
                atMediaPath: inputPath,
                httpHeaders: httpHeaders,
                idleTimeoutSeconds: IndexReadWatchdog.currentIdleTimeoutSeconds,
                isCancelled: { IndexReadWatchdog.isCurrentAborted || Task.isCancelled },
                onIOActivity: IndexReadWatchdog.currentIOStateUpdater()
            )
            return .playable(convertMetadata(metadata, videoFile: videoFile))
        } catch {
            let nsError = error as NSError
            if nsError.domain == SFXNativePlaybackErrorDomain {
                switch nsError.code {
                case SFXMediaMetadataErrorCode.cancelled.rawValue:
                    throw IndexReadWatchdog.current?.currentAbortError() ?? CancellationError()
                case SFXMediaMetadataErrorCode.idleReadTimeout.rawValue:
                    throw IndexIOError.idleReadTimeout(
                        isRemote: videoFile.isRemoteMediaURL,
                        protocolKind: videoFile.remoteMediaProtocol
                    )
                case SFXMediaMetadataErrorCode.httpUnauthorized.rawValue:
                    throw WebDAVError.authenticationFailed
                case SFXMediaMetadataErrorCode.httpServerError.rawValue:
                    throw videoFile.isWebDAVURL
                        ? WebDAVError.httpError(statusCode: 500)
                        : remoteNetworkError(for: videoFile, message: nsError.localizedDescription)
                case SFXMediaMetadataErrorCode.blockingIO.rawValue:
                    if videoFile.isRemoteMediaURL {
                        throw remoteNetworkError(for: videoFile, message: nsError.localizedDescription)
                    }
                    throw SubtitleFileScanner.blockingError(from: error, path: videoFile.path)
                        ?? SubtitleFileScanningError.diskIOError(videoFile.path)
                default:
                    return .invalid
                }
            }
            if !videoFile.isRemoteMediaURL,
               let blocking = SubtitleFileScanner.blockingError(from: error, path: videoFile.path) {
                throw blocking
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
