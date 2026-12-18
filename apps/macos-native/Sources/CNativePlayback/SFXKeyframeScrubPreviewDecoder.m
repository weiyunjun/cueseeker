#import "SFXNativePlaybackInternal.h"

@implementation SFXKeyframeThumbnailDecoder {
    NSString *_path;
    NSString *_httpHeaders;
    AVFormatContext *_formatContext;
    AVCodecContext *_codecContext;
    AVPacket *_packet;
    AVFrame *_frame;
    struct SwsContext *_scaler;
    int _videoStreamIndex;
    double _timelineOriginSeconds;
}

- (instancetype)init {
    self = [super init];
    if (self != nil) {
        _videoStreamIndex = -1;
    }
    return self;
}

- (void)dealloc {
    [self invalidate];
}

- (void)clearCache {
    [self invalidate];
}

- (void)invalidate {
    _path = nil;
    _httpHeaders = nil;
    _videoStreamIndex = -1;
    _timelineOriginSeconds = 0.0;
    if (_scaler != NULL) {
        sws_freeContext(_scaler);
        _scaler = NULL;
    }
    av_frame_free(&_frame);
    av_packet_free(&_packet);
    avcodec_free_context(&_codecContext);
    avformat_close_input(&_formatContext);
}

- (BOOL)isPreparedForPath:(NSString *)path httpHeaders:(nullable NSString *)httpHeaders {
    if (_formatContext == NULL || _codecContext == NULL || _packet == NULL || _frame == NULL) {
        return NO;
    }
    if (_path == nil || ![_path isEqualToString:path]) {
        return NO;
    }
    if (_httpHeaders == nil && httpHeaders == nil) {
        return YES;
    }
    return _httpHeaders != nil && httpHeaders != nil && [_httpHeaders isEqualToString:httpHeaders];
}

- (BOOL)openVideoDecoderForStream:(AVStream *)videoStream {
    if (videoStream == NULL || videoStream->codecpar == NULL) {
        return NO;
    }
    AVCodecParameters *parameters = videoStream->codecpar;
    const AVCodec *decoder = SFXFindSoftwareVideoDecoder(parameters->codec_id);
    if (decoder == NULL) {
        return NO;
    }

    avcodec_free_context(&_codecContext);
    _codecContext = avcodec_alloc_context3(decoder);
    if (_codecContext == NULL) {
        return NO;
    }

    if (avcodec_parameters_to_context(_codecContext, parameters) < 0) {
        avcodec_free_context(&_codecContext);
        return NO;
    }

    _codecContext->thread_count = 2;
    _codecContext->thread_type = FF_THREAD_SLICE;
    BOOL isRealVideo = parameters->codec_id == AV_CODEC_ID_RV10
        || parameters->codec_id == AV_CODEC_ID_RV20
        || parameters->codec_id == AV_CODEC_ID_RV30
        || parameters->codec_id == AV_CODEC_ID_RV40;
    _codecContext->skip_frame = isRealVideo ? AVDISCARD_BIDIR : AVDISCARD_NONKEY;
    _codecContext->skip_loop_filter = isRealVideo ? AVDISCARD_DEFAULT : AVDISCARD_ALL;
    _codecContext->flags2 |= AV_CODEC_FLAG2_FAST;

    if (avcodec_open2(_codecContext, decoder, NULL) < 0) {
        avcodec_free_context(&_codecContext);
        return NO;
    }

    return YES;
}

- (BOOL)openMediaForPath:(NSString *)path httpHeaders:(nullable NSString *)httpHeaders {
    [self invalidate];
    if (path.length == 0) {
        return NO;
    }

    const char *inputPath = ([path hasPrefix:@"http://"] || [path hasPrefix:@"https://"])
        ? path.UTF8String
        : path.fileSystemRepresentation;
    if (inputPath == NULL || SFXOpenMediaInput(&_formatContext, inputPath, httpHeaders) < 0 || _formatContext == NULL) {
        [self invalidate];
        return NO;
    }

    BOOL hasHeaderVideoParameters = NO;
    int initialVideoIndex = SFXSelectPrimaryVideoStreamIndex(_formatContext);
    if (initialVideoIndex >= 0 && initialVideoIndex < (int)_formatContext->nb_streams) {
        AVStream *stream = _formatContext->streams[initialVideoIndex];
        if (stream != NULL
            && stream->codecpar != NULL
            && stream->codecpar->codec_type == AVMEDIA_TYPE_VIDEO
            && stream->codecpar->codec_id != AV_CODEC_ID_NONE
            && stream->codecpar->width > 0
            && stream->codecpar->height > 0) {
            hasHeaderVideoParameters = YES;
        }
    }

    if (!hasHeaderVideoParameters) {
        if (initialVideoIndex >= 0) {
            for (unsigned int index = 0; index < _formatContext->nb_streams; index++) {
                AVStream *candidate = _formatContext->streams[index];
                if (candidate != NULL
                    && candidate->codecpar != NULL
                    && candidate->codecpar->codec_type != AVMEDIA_TYPE_VIDEO) {
                    candidate->discard = AVDISCARD_ALL;
                }
            }
        }
        if (avformat_find_stream_info(_formatContext, NULL) < 0) {
            [self invalidate];
            return NO;
        }
    }

    _videoStreamIndex = SFXSelectPrimaryVideoStreamIndex(_formatContext);
    if (_videoStreamIndex < 0 || _videoStreamIndex >= (int)_formatContext->nb_streams) {
        [self invalidate];
        return NO;
    }

    AVStream *videoStream = _formatContext->streams[_videoStreamIndex];
    if (![self openVideoDecoderForStream:videoStream]) {
        if (!hasHeaderVideoParameters || avformat_find_stream_info(_formatContext, NULL) < 0) {
            [self invalidate];
            return NO;
        }
        _videoStreamIndex = SFXSelectPrimaryVideoStreamIndex(_formatContext);
        if (_videoStreamIndex < 0 || _videoStreamIndex >= (int)_formatContext->nb_streams) {
            [self invalidate];
            return NO;
        }
        videoStream = _formatContext->streams[_videoStreamIndex];
        if (![self openVideoDecoderForStream:videoStream]) {
            [self invalidate];
            return NO;
        }
    }

    for (unsigned int index = 0; index < _formatContext->nb_streams; index++) {
        if ((int)index != _videoStreamIndex && _formatContext->streams[index] != NULL) {
            _formatContext->streams[index]->discard = AVDISCARD_ALL;
        }
    }

    _timelineOriginSeconds = SFXMediaTimelineOriginSeconds(_formatContext);
    _packet = av_packet_alloc();
    _frame = av_frame_alloc();
    if (_packet == NULL || _frame == NULL) {
        [self invalidate];
        return NO;
    }

    _path = [path copy];
    _httpHeaders = [httpHeaders copy];
    return YES;
}

- (BOOL)hasValidDimensionsAndFormatForFrame:(const AVFrame *)frame {
    if (frame == NULL || _codecContext == NULL) {
        return NO;
    }
    int width = frame->width > 0 ? frame->width : _codecContext->width;
    int height = frame->height > 0 ? frame->height : _codecContext->height;
    enum AVPixelFormat inputFormat = (enum AVPixelFormat)frame->format;
    return width > 0
        && height > 0
        && inputFormat != AV_PIX_FMT_NONE
        && av_pix_fmt_desc_get(inputFormat) != NULL;
}

- (nullable CGImageRef)copyScaledImageFromCurrentFrameWithTargetPixelWidth:(NSInteger)targetPixelWidth
                                                                  decodeMs:(double)decodeMs
                                                             videoWidthOut:(nullable NSInteger *)videoWidthOut
                                                            videoHeightOut:(nullable NSInteger *)videoHeightOut CF_RETURNS_RETAINED {
    int srcWidth = _frame->width > 0 ? _frame->width : _codecContext->width;
    int srcHeight = _frame->height > 0 ? _frame->height : _codecContext->height;
    enum AVPixelFormat inputFormat = (enum AVPixelFormat)_frame->format;
    if (srcWidth <= 0 || srcHeight <= 0 || inputFormat == AV_PIX_FMT_NONE) {
        return NULL;
    }

    AVStream *videoStream = (_formatContext != NULL && _videoStreamIndex >= 0 && _videoStreamIndex < (int)_formatContext->nb_streams)
        ? _formatContext->streams[_videoStreamIndex]
        : NULL;
    AVRational sar = SFXVideoSampleAspectRatio(_formatContext, videoStream, _codecContext, _frame);
    SFXVideoOrientation orientation = SFXResolveVideoOrientation(videoStream, _frame);
    BOOL swapsDimensions = SFXVideoOrientationSwapsDimensions(orientation);
    NSInteger unrotatedDisplayWidth = SFXDisplayVideoWidthForDimensionsAndSAR(srcWidth, srcHeight, sar);
    NSInteger unrotatedDisplayHeight = srcHeight;
    NSInteger displayWidth = swapsDimensions ? unrotatedDisplayHeight : unrotatedDisplayWidth;
    NSInteger displayHeight = swapsDimensions ? unrotatedDisplayWidth : unrotatedDisplayHeight;

    if (videoWidthOut != NULL) {
        *videoWidthOut = displayWidth;
    }
    if (videoHeightOut != NULL) {
        *videoHeightOut = displayHeight;
    }

    CGSize renderedDisplaySize = CGSizeZero;
    CGImageRef gpuRendered = SFXCopyRenderedImageFromAVFrame(
        _formatContext,
        videoStream,
        _codecContext,
        _frame,
        (size_t)MAX(1, targetPixelWidth),
        0,
        decodeMs,
        @"timeline_scrub",
        &renderedDisplaySize
    );
    if (gpuRendered != NULL) {
        return gpuRendered;
    }

    int targetWidth = (int)MAX(1, targetPixelWidth);
    int targetHeight = (int)MAX(1, llround((double)targetWidth * (double)displayHeight / (double)displayWidth));
    int dstWidth = swapsDimensions ? targetHeight : targetWidth;
    int dstHeight = swapsDimensions ? targetWidth : targetHeight;

    _scaler = sws_getCachedContext(
        _scaler,
        srcWidth,
        srcHeight,
        inputFormat,
        dstWidth,
        dstHeight,
        AV_PIX_FMT_RGB24,
        SWS_BILINEAR,
        NULL,
        NULL,
        NULL
    );
    if (_scaler == NULL) {
        return NULL;
    }
    SFXConfigureSwsContextColorSpace(
        _scaler,
        videoStream,
        _codecContext,
        _frame,
        srcWidth,
        srcHeight,
        inputFormat,
        AV_PIX_FMT_RGB24
    );

    int dstStride = dstWidth * 3;
    NSMutableData *rgbData = [NSMutableData dataWithLength:(NSUInteger)(dstStride * dstHeight)];
    if (rgbData == nil) {
        return NULL;
    }

    uint8_t *dstSlice[4] = { (uint8_t *)rgbData.mutableBytes, NULL, NULL, NULL };
    int dstStrideArray[4] = { dstStride, 0, 0, 0 };
    int convertedHeight = sws_scale(
        _scaler,
        (const uint8_t * const *)_frame->data,
        _frame->linesize,
        0,
        srcHeight,
        dstSlice,
        dstStrideArray
    );
    if (convertedHeight <= 0) {
        return NULL;
    }

    int orientedWidth = dstWidth;
    int orientedHeight = dstHeight;
    NSData *orientedRGBData = SFXTransformRGB24DataForVideoOrientation(
        rgbData,
        dstWidth,
        dstHeight,
        orientation,
        &orientedWidth,
        &orientedHeight
    );
    if (orientedRGBData == nil || orientedWidth <= 0 || orientedHeight <= 0) {
        return NULL;
    }

    CGColorSpaceRef colorSpace = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    if (colorSpace == NULL) {
        colorSpace = CGColorSpaceCreateDeviceRGB();
    }
    if (colorSpace == NULL) {
        return NULL;
    }

    CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)orientedRGBData);
    if (provider == NULL) {
        CGColorSpaceRelease(colorSpace);
        return NULL;
    }

    int orientedStride = orientedWidth * 3;
    CGImageRef cgImage = CGImageCreate(
        (size_t)orientedWidth,
        (size_t)orientedHeight,
        8,
        24,
        (size_t)orientedStride,
        colorSpace,
        (CGBitmapInfo)kCGImageAlphaNone,
        provider,
        NULL,
        false,
        kCGRenderingIntentDefault
    );
    CGDataProviderRelease(provider);
    CGColorSpaceRelease(colorSpace);
    return cgImage;
}

- (nullable CGImageRef)copyThumbnailImageForPath:(NSString *)path
                                     httpHeaders:(nullable NSString *)httpHeaders
                                  atMilliseconds:(NSInteger)milliseconds
                                targetPixelWidth:(NSInteger)targetPixelWidth
                         keyframeMillisecondsOut:(nullable NSInteger *)keyframeMillisecondsOut
                                   videoWidthOut:(nullable NSInteger *)videoWidthOut
                                  videoHeightOut:(nullable NSInteger *)videoHeightOut {
    CFTimeInterval decodeStart = CACurrentMediaTime();
    if (![self isPreparedForPath:path httpHeaders:httpHeaders]) {
        if (![self openMediaForPath:path httpHeaders:httpHeaders]) {
            return NULL;
        }
    }

    double seconds = fmax(0.0, (double)milliseconds / 1000.0);
    if (!SFXSeekToStartPosition(_formatContext, _videoStreamIndex, seconds, _timelineOriginSeconds, NULL)) {
        return NULL;
    }
    SFXFlushVideoCodecContext(_codecContext, _frame);

    BOOL isRealVideo = _codecContext->codec_id == AV_CODEC_ID_RV10
        || _codecContext->codec_id == AV_CODEC_ID_RV20
        || _codecContext->codec_id == AV_CODEC_ID_RV30
        || _codecContext->codec_id == AV_CODEC_ID_RV40;
    BOOL decodedFrame = NO;
    BOOL seenKeyframePacket = NO;
    int skippedNonKeyframePackets = 0;
    int packetsSent = 0;
    int maxPacketsToSend = isRealVideo ? 32 : 16;
    while (!decodedFrame && packetsSent < maxPacketsToSend && av_read_frame(_formatContext, _packet) >= 0) {
        if (_packet->stream_index != _videoStreamIndex) {
            av_packet_unref(_packet);
            continue;
        }

        BOOL isKeyframePacket = (_packet->flags & AV_PKT_FLAG_KEY) != 0;
        if (!seenKeyframePacket) {
            if (isKeyframePacket || skippedNonKeyframePackets >= 180) {
                seenKeyframePacket = YES;
            } else {
                skippedNonKeyframePackets += 1;
                av_packet_unref(_packet);
                continue;
            }
        }

        int sendResult = avcodec_send_packet(_codecContext, _packet);
        av_packet_unref(_packet);
        if (sendResult < 0) {
            continue;
        }
        packetsSent += 1;

        while (avcodec_receive_frame(_codecContext, _frame) >= 0) {
            if ([self hasValidDimensionsAndFormatForFrame:_frame]) {
                decodedFrame = YES;
                break;
            }
            av_frame_unref(_frame);
        }

        if (!decodedFrame && isKeyframePacket && !isRealVideo) {
            avcodec_send_packet(_codecContext, NULL);
            while (avcodec_receive_frame(_codecContext, _frame) >= 0) {
                if ([self hasValidDimensionsAndFormatForFrame:_frame]) {
                    decodedFrame = YES;
                    break;
                }
                av_frame_unref(_frame);
            }
            SFXFlushVideoCodecContext(_codecContext, decodedFrame ? NULL : _frame);
        }
    }

    if (!decodedFrame) {
        avcodec_send_packet(_codecContext, NULL);
        while (avcodec_receive_frame(_codecContext, _frame) >= 0) {
            if ([self hasValidDimensionsAndFormatForFrame:_frame]) {
                decodedFrame = YES;
                break;
            }
            av_frame_unref(_frame);
        }
        SFXFlushVideoCodecContext(_codecContext, decodedFrame ? NULL : _frame);
    }

    if (!decodedFrame) {
        return NULL;
    }

    double decodeMs = (CACurrentMediaTime() - decodeStart) * 1000.0;
    if (keyframeMillisecondsOut != NULL) {
        AVStream *videoStream = _formatContext->streams[_videoStreamIndex];
        double frameSeconds = SFXFramePlaybackSeconds(_frame, videoStream, _timelineOriginSeconds);
        *keyframeMillisecondsOut = (isfinite(frameSeconds) && frameSeconds >= 0)
            ? MAX(0, (NSInteger)llround(frameSeconds * 1000.0))
            : MAX(0, milliseconds);
    }

    CGImageRef image = [self copyScaledImageFromCurrentFrameWithTargetPixelWidth:targetPixelWidth
                                                                        decodeMs:decodeMs
                                                                   videoWidthOut:videoWidthOut
                                                                  videoHeightOut:videoHeightOut];
    av_frame_unref(_frame);
    return image;
}

@end
