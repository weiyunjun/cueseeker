import CASSRendering
import CNativePlayback
import CoreGraphics
import CoreImage
import CoreVideo
import CueSeekerCore
import Foundation

enum PlaybackScreenshotSubtitleRenderInput: @unchecked Sendable {
    case ass(source: PlaybackSubtitleSource, timestampMilliseconds: Int)
    case srt(source: PlaybackSubtitleSource, cues: [PlaybackSubtitleCue]?, style: SRTSubtitleStyle, timestampMilliseconds: Int)
}

public struct PlaybackScreenshotPresentation: @unchecked Sendable {
    let nativeSnapshot: SFXNativePlaybackFrameSnapshot
    let assSubtitleFrame: ASSSparseFrame?
    let srtSubtitleImage: CGImage?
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
            assSubtitleFrame: presentation.assSubtitleFrame,
            srtSubtitleImage: presentation.srtSubtitleImage,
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
        assSubtitleFrame: ASSSparseFrame?,
        srtSubtitleImage: CGImage?,
        subtitleRenderInput: PlaybackScreenshotSubtitleRenderInput? = nil
    ) throws -> CGImage {
        let resolvedASSFrame = resolveASSFrameForNativeComposition(
            baseWidth: baseImage.width,
            baseHeight: baseImage.height,
            cachedFrame: assSubtitleFrame,
            subtitleRenderInput: subtitleRenderInput
        )
        let resolvedSRTImage = resolveSRTImageForNativeComposition(
            baseWidth: baseImage.width,
            baseHeight: baseImage.height,
            cachedImage: srtSubtitleImage,
            subtitleRenderInput: subtitleRenderInput
        )

        guard resolvedASSFrame?.surface != nil
                || resolvedSRTImage != nil
        else {
            return baseImage
        }
        guard let context = makeBitmapContext(
            width: baseImage.width,
            height: baseImage.height
        ) else {
            throw PlaybackCurrentFrameScreenshotError.imageConversionFailed
        }

        let fullRect = CGRect(
            x: 0,
            y: 0,
            width: baseImage.width,
            height: baseImage.height
        )
        context.draw(baseImage, in: fullRect)

        if let resolvedASSFrame,
           let surface = resolvedASSFrame.surface,
           let surfaceImage = makeASSImage(surface) {
            let frameWidth = max(1, resolvedASSFrame.frameWidth)
            let frameHeight = max(1, resolvedASSFrame.frameHeight)
            let scaleX = CGFloat(baseImage.width) / CGFloat(frameWidth)
            let scaleY = CGFloat(baseImage.height) / CGFloat(frameHeight)
            let destinationHeight = CGFloat(surface.height) * scaleY
            let destinationRect = CGRect(
                x: CGFloat(surface.destinationX) * scaleX,
                y: CGFloat(baseImage.height)
                    - CGFloat(surface.destinationY) * scaleY
                    - destinationHeight,
                width: CGFloat(surface.width) * scaleX,
                height: destinationHeight
            )
            context.draw(surfaceImage, in: destinationRect)
        }

        if let resolvedSRTImage {
            context.interpolationQuality = .high
            context.draw(resolvedSRTImage, in: fullRect)
        }

        guard let image = context.makeImage() else {
            throw PlaybackCurrentFrameScreenshotError.imageConversionFailed
        }
        return image
    }

    private static func resolveASSFrameForNativeComposition(
        baseWidth: Int,
        baseHeight: Int,
        cachedFrame: ASSSparseFrame?,
        subtitleRenderInput: PlaybackScreenshotSubtitleRenderInput?
    ) -> ASSSparseFrame? {
        if let cachedFrame {
            guard cachedFrame.surface != nil else { return nil }
            if cachedFrame.frameWidth == baseWidth && cachedFrame.frameHeight == baseHeight {
                return cachedFrame
            }
        }
        guard case .ass(let source, let timestampMilliseconds) = subtitleRenderInput,
              baseWidth > 0, baseHeight > 0
        else {
            return cachedFrame
        }
        let subtitleCache = source.renderCacheProvider?.subtitleCache ?? .shared
        guard let rawData = try? subtitleCache.readSubtitleData(from: source.url),
              let sourceScript = try? SubtitleTextDecoder.decode(rawData, format: .ass)
        else {
            return cachedFrame
        }
        let requestedFontNames = try? ASSPlaybackFontIntentProvider.requestedFontNames(
            sourcePath: source.url.mediaPath,
            renderCacheProvider: source.renderCacheProvider
        )
        let renderScript = ASSFontAliasResolver.shared.rewriteRenderScript(
            sourceScript,
            requestedFontNames: requestedFontNames
        )
        guard let session = try? SFXASSRendererSession(
            assScript: renderScript,
            sourceIdentifier: source.url.mediaPath,
            frameWidth: baseWidth,
            frameHeight: baseHeight
        ) else {
            return cachedFrame
        }
        defer { session.close() }
        let safeTimestamp = max(0, timestampMilliseconds)
        guard let output = try? session.renderCroppedImage(atTimestampMilliseconds: safeTimestamp) else {
            return cachedFrame
        }
        return ASSSparseFrame(
            surface: ASSCroppedSurface(croppedOutput: output),
            frameWidth: output.frameWidth,
            frameHeight: output.frameHeight,
            timestampMilliseconds: safeTimestamp
        )
    }

    private static func resolveSRTImageForNativeComposition(
        baseWidth: Int,
        baseHeight: Int,
        cachedImage: CGImage?,
        subtitleRenderInput: PlaybackScreenshotSubtitleRenderInput?
    ) -> CGImage? {
        if let cachedImage, cachedImage.width == baseWidth, cachedImage.height == baseHeight {
            return cachedImage
        }
        guard case .srt(let source, let preloadedCues, let style, let timestampMilliseconds) = subtitleRenderInput,
              let cues = preloadedCues ?? (try? SRTSubtitleRenderer.loadPlaybackCues(from: source))
        else {
            return cachedImage
        }
        let safeTimestamp = max(0, timestampMilliseconds)
        guard cues.contains(where: { $0.isActive(atMilliseconds: safeTimestamp) }) else {
            return nil
        }
        guard let layout = SRTSubtitleRenderer.makeLayout(
            cues: cues,
            canvasSize: CGSize(width: baseWidth, height: baseHeight),
            style: style
        ) else {
            return cachedImage
        }
        return SRTSubtitleRenderer.image(layout: layout, atMilliseconds: safeTimestamp)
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
