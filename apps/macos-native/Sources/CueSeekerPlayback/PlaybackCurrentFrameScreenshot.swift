import CASSRendering
import CNativePlayback
import CoreGraphics
import CoreImage
import CoreVideo
import Foundation

enum PlaybackScreenshotSubtitleRenderInput: @unchecked Sendable {
    case ass(source: PlaybackSubtitleSource, timestampMilliseconds: Int)
    case srt(cues: [PlaybackSubtitleCue], style: SRTSubtitleStyle, timestampMilliseconds: Int)
}

public struct PlaybackScreenshotPresentation: @unchecked Sendable {
    let nativeSnapshot: SFXNativePlaybackFrameSnapshot
    let subtitleRenderInput: PlaybackScreenshotSubtitleRenderInput?
}

enum PlaybackCurrentFrameScreenshotError: Error, CustomStringConvertible {
    case invalidFrameSize
    case imageConversionFailed

    var description: String {
        switch self {
        case .invalidFrameSize:
            "The submitted playback frame has an invalid pixel size."
        case .imageConversionFailed:
            "The submitted playback frame could not be converted to an image."
        }
    }
}

public enum PlaybackCurrentFrameScreenshotRenderer {
    private final class LockedContext: @unchecked Sendable {
        private let context = CIContext(options: [
            .cacheIntermediates: false
        ])
        private let lock = NSLock()

        func createCGImage(
            _ image: CIImage,
            from extent: CGRect,
            colorSpace: CGColorSpace
        ) -> CGImage? {
            lock.lock()
            defer {
                lock.unlock()
            }
            return context.createCGImage(
                image,
                from: extent,
                format: .RGBA8,
                colorSpace: colorSpace
            )
        }
    }

    private static let context = LockedContext()
    private static let outputColorSpace = CGColorSpace(name: CGColorSpace.sRGB)
        ?? CGColorSpaceCreateDeviceRGB()

    public static func render(
        _ presentation: PlaybackScreenshotPresentation
    ) throws -> CGImage {
        let base = try render(pixelBuffer: presentation.nativeSnapshot.pixelBuffer)
        return try compose(
            baseImage: base,
            subtitleRenderInput: presentation.subtitleRenderInput
        )
    }

    static func render(pixelBuffer: CVPixelBuffer) throws -> CGImage {
        let storageWidth = CVPixelBufferGetWidth(pixelBuffer)
        let storageHeight = CVPixelBufferGetHeight(pixelBuffer)
        guard storageWidth > 0,
              storageHeight > 0
        else {
            throw PlaybackCurrentFrameScreenshotError.invalidFrameSize
        }

        if let gpuRenderedImage = SFXCopyRenderedImageFromPixelBuffer(
            pixelBuffer,
            0,
            0,
            "current_frame"
        ) {
            return gpuRenderedImage
        }

        var image = CIImage(
            cvPixelBuffer: pixelBuffer,
            options: [.applyOrientationProperty: false]
        )
        let rawExtent = image.extent.integral
        guard !rawExtent.isEmpty else {
            throw PlaybackCurrentFrameScreenshotError.imageConversionFailed
        }

        let unrotatedTargetWidth = max(1, SFXUnrotatedDisplayVideoWidthForPixelBuffer(pixelBuffer))
        if unrotatedTargetWidth != Int(rawExtent.width) {
            let scaleX = CGFloat(unrotatedTargetWidth) / rawExtent.width
            let scaledExtent = CGRect(
                x: 0,
                y: 0,
                width: CGFloat(unrotatedTargetWidth),
                height: rawExtent.height
            )
            image = image
                .clampedToExtent()
                .transformed(
                    by: CGAffineTransform(
                        translationX: -rawExtent.minX,
                        y: -rawExtent.minY
                    )
                )
                .transformed(
                    by: CGAffineTransform(
                        scaleX: scaleX,
                        y: 1
                    )
                )
                .cropped(to: scaledExtent)
        }

        let orientation = SFXVideoOrientationForPixelBuffer(pixelBuffer)
        if orientation != .up {
            image = image.oriented(forExifOrientation: Int32(orientation.rawValue))
        }
        let targetExtent = image.extent.integral
        guard !targetExtent.isEmpty,
              let renderedImage = context.createCGImage(
                  image,
                  from: targetExtent,
                  colorSpace: outputColorSpace
              )
        else {
            throw PlaybackCurrentFrameScreenshotError.imageConversionFailed
        }
        return renderedImage
    }

    static func compose(
        baseImage: CGImage,
        subtitleRenderInput: PlaybackScreenshotSubtitleRenderInput?
    ) throws -> CGImage {
        guard let subtitleRenderInput,
              let overlay = renderNativeSubtitleOverlay(
                  for: subtitleRenderInput,
                  width: baseImage.width,
                  height: baseImage.height
              )
        else {
            return baseImage
        }
        guard let context = makeBitmapContext(
            width: baseImage.width,
            height: baseImage.height
        ) else {
            throw PlaybackCurrentFrameScreenshotError.imageConversionFailed
        }

        context.draw(
            baseImage,
            in: CGRect(x: 0, y: 0, width: baseImage.width, height: baseImage.height)
        )
        context.draw(overlay.image, in: overlay.rect)

        guard let image = context.makeImage() else {
            throw PlaybackCurrentFrameScreenshotError.imageConversionFailed
        }
        return image
    }

    private static func renderNativeSubtitleOverlay(
        for subtitleRenderInput: PlaybackScreenshotSubtitleRenderInput,
        width: Int,
        height: Int
    ) -> (image: CGImage, rect: CGRect)? {
        guard width > 0, height > 0 else { return nil }
        switch subtitleRenderInput {
        case .ass(let source, let timestampMilliseconds):
            guard let session = try? SFXASSRendererSession.makeFullPlaybackSession(
                sourceURL: source.url,
                renderCacheProvider: source.renderCacheProvider,
                frameWidth: width,
                frameHeight: height,
                storageWidth: width,
                storageHeight: height
            ) else {
                return nil
            }
            defer { session.close() }
            guard let output = try? session.renderCroppedImage(
                atTimestampMilliseconds: max(0, timestampMilliseconds)
            ),
            let surface = ASSCroppedSurface(croppedOutput: output),
            let image = makeASSImage(surface) else {
                return nil
            }
            return (
                image,
                CGRect(
                    x: surface.destinationX,
                    y: height - surface.destinationY - surface.height,
                    width: surface.width,
                    height: surface.height
                )
            )
        case .srt(let cues, let style, let timestampMilliseconds):
            let safeTimestamp = max(0, timestampMilliseconds)
            guard cues.contains(where: { $0.isActive(atMilliseconds: safeTimestamp) }),
                  let layout = SRTSubtitleRenderer.makeLayout(
                      cues: cues,
                      canvasSize: CGSize(width: width, height: height),
                      style: style
                  ),
                  let image = SRTSubtitleRenderer.image(
                      layout: layout,
                      atMilliseconds: safeTimestamp
                  )
            else {
                return nil
            }
            return (image, CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    private static func makeASSImage(
        _ surface: ASSCroppedSurface
    ) -> CGImage? {
        guard surface.width > 0,
              surface.height > 0,
              surface.stride >= surface.width * 4,
              surface.rgbaData.count >= surface.stride * surface.height,
              let provider = CGDataProvider(data: surface.rgbaData as CFData)
        else {
            return nil
        }

        return CGImage(
            width: surface.width,
            height: surface.height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: surface.stride,
            space: outputColorSpace,
            bitmapInfo: CGBitmapInfo(
                rawValue: CGImageAlphaInfo.premultipliedLast.rawValue
                    | CGBitmapInfo.byteOrder32Big.rawValue
            ),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }

    private static func makeBitmapContext(width: Int, height: Int) -> CGContext? {
        guard width > 0, height > 0 else {
            return nil
        }
        return CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: outputColorSpace,
            bitmapInfo: CGBitmapInfo(
                rawValue: CGImageAlphaInfo.premultipliedLast.rawValue
                    | CGBitmapInfo.byteOrder32Big.rawValue
            ).rawValue
        )
    }
}
