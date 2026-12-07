#import "SFXNativePlaybackInternal.h"
#include <os/lock.h>

@implementation SFXNativePlaybackPlayer {
    SFXNativePlaybackView *_nativeView;
    SFXNativePlaybackSession *_session;
    NSString *_currentPath;
    NSString *_httpHeaders;
    float _volume;
    float _playbackRate;
    SFXNativePlaybackDecodeMode _decodeMode;
    NSInteger _audioTrackIndex;
    BOOL _didRecycleInitialSoftwareSession;
    NSUInteger _nativeSessionOpenCount;
    NSUInteger _nativeInSessionSeekCount;
    NSUInteger _nativePresentationGeneration;
    NSUInteger _currentPresentationGeneration;
    NSUInteger _lastNotifiedPreparedVideoPresentationGeneration;
    NSUInteger _lastNotifiedVideoPresentationGeneration;
    BOOL _defersFirstFramePresentationCommit;
    BOOL _audioOutputRecoveryScheduled;
    BOOL _audioOutputRecoveryRequested;
    dispatch_queue_t _scrubPreviewQueue;
    SFXKeyframeThumbnailDecoder *_thumbnailDecoder;
    NSUInteger _scrubPreviewGeneration;
    CVPixelBufferRef _latestSubmittedPixelBuffer;
    SFXNativePlaybackFrameSnapshot *_latestSubmittedVideoFrameSnapshot;
    os_unfair_lock _diagLock;
    atomic_bool _diagTransitionActive;
    NSUInteger _diagStartImageRemovals;
    NSUInteger _diagVideoFrames;
    NSUInteger _diagEnqueueFlushes;
    double _diagLastEnqueueHostSeconds;
    double _diagMaxInterFrameGapMs;
}

+ (BOOL)isHardwareDecodeSupportedForCodecName:(NSString *)codecName {
    return SFXIsHardwareDecodeSupportedForCodecName(codecName);
}

+ (BOOL)isHardwareDecodeSupportedForCodecName:(NSString *)codecName
                              pixelFormatName:(NSString *)pixelFormatName {
    return SFXIsHardwareDecodeSupportedForCodecNameAndPixelFormatName(codecName, pixelFormatName);
}

- (instancetype)init {
    self = [super init];
    if (self == nil) {
        return nil;
    }

    av_log_set_level(AV_LOG_ERROR);

    _volume = 1.0;
    _playbackRate = 1.0;
    _decodeMode = SFXNativePlaybackDecodeModeHardware;
    _diagLock = OS_UNFAIR_LOCK_INIT;
    atomic_init(&_diagTransitionActive, false);
    _scrubPreviewQueue = dispatch_queue_create("CueSeeker.NativePlayback.ScrubPreview", DISPATCH_QUEUE_SERIAL);
    _thumbnailDecoder = [[SFXKeyframeThumbnailDecoder alloc] init];
    _nativeView = [[SFXNativePlaybackView alloc] initWithFrame:NSZeroRect];
    __weak typeof(self) weakSelf = self;
    _nativeView.displayHDRStateDidChangeHandler = ^(BOOL isHDRActive, CGFloat edrHeadroom) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (strongSelf == nil) {
            return;
        }
        SFXNativePlaybackSession *activeSession = nil;
        @synchronized (strongSelf) {
            activeSession = strongSelf->_session;
        }
        if (activeSession != nil) {
            [activeSession refreshDisplayForHDRModeChange:isHDRActive
                                              edrHeadroom:edrHeadroom
                                          switchStartedMs:SFXMonotonicMilliseconds()];
        }
    };
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        (void)SFXIsHardwareDecodeSupported(AV_CODEC_ID_HEVC);
        (void)SFXIsHardwareDecodeSupported(AV_CODEC_ID_H264);
        (void)SFXIsHardwareDecodeSupported(AV_CODEC_ID_AV1);
        (void)SFXIsHardwareDecodeSupported(AV_CODEC_ID_VP9);
        (void)SFXIsHardwareDecodeSupported(AV_CODEC_ID_PRORES);
    });
    return self;
}

- (void)dealloc {
    if (_latestSubmittedPixelBuffer != NULL) {
        CVPixelBufferRelease(_latestSubmittedPixelBuffer);
        _latestSubmittedPixelBuffer = NULL;
    }
}

- (NSView *)view {
    return _nativeView;
}

- (SFXNativePlaybackView *)playbackView {
    return _nativeView;
}

- (NSString *)currentPath {
    return _currentPath;
}

- (NSString *)httpHeaders {
    @synchronized (self) {
        return _httpHeaders;
    }
}

- (void)setHttpHeaders:(NSString *)httpHeaders {
    @synchronized (self) {
        _httpHeaders = [httpHeaders copy];
    }
}

- (double)currentTime {
    return _session.currentTime;
}

- (double)duration {
    return _session.duration;
}

- (NSInteger)videoWidth {
    return _session.videoWidth;
}

- (NSInteger)videoHeight {
    return _session.videoHeight;
}

- (BOOL)isPlaying {
    return _session.isPlaying;
}

- (NSUInteger)nativeSessionOpenCount {
    return _nativeSessionOpenCount;
}

- (NSUInteger)nativeInSessionSeekCount {
    return _nativeInSessionSeekCount;
}

- (NSUInteger)nativePresentationGeneration {
    @synchronized (self) {
        return _nativePresentationGeneration;
    }
}

- (NSUInteger)nativeDisplayImageRemovalCount {
    return _nativeView.displayImageRemovalCount;
}

- (NSUInteger)nativePresentedVideoFrameCount {
    return _session.presentedVideoFrameCount;
}

- (NSInteger)nativeLastSubmittedVideoFrameMilliseconds {
    return _session.lastSubmittedVideoFrameMilliseconds;
}

- (SFXNativePlaybackFrameSnapshot *)latestSubmittedVideoFrameSnapshot {
    @synchronized (self) {
        if (_latestSubmittedVideoFrameSnapshot == nil && _latestSubmittedPixelBuffer != NULL) {
            _latestSubmittedVideoFrameSnapshot = [[SFXNativePlaybackFrameSnapshot alloc]
                initWithPixelBuffer:_latestSubmittedPixelBuffer];
        }
        return _latestSubmittedVideoFrameSnapshot;
    }
}

- (NSInteger)nativeLastScheduledAudioStartMilliseconds {
    return _session.lastScheduledAudioStartMilliseconds;
}

- (NSInteger)nativeLastScheduledAudioEndMilliseconds {
    return _session.lastScheduledAudioEndMilliseconds;
}

- (NSUInteger)nativeSegmentFinishNotificationCount {
    return _session.segmentFinishNotificationCount;
}

- (NSInteger)nativeLastFinishedSegmentEndMilliseconds {
    return _session.lastFinishedSegmentEndMilliseconds;
}

- (NSUInteger)nativeRebufferCount {
    return _session.rebufferCount;
}

- (NSInteger)nativeLastRebufferDurationMilliseconds {
    return _session.lastRebufferDurationMilliseconds;
}

- (BOOL)nativeLastRebufferStartedWhileWaitingForPacket {
    return _session.lastRebufferStartedWhileWaitingForPacket;
}

- (NSUInteger)nativeAudioPlayedBackBufferCount {
    return _session.audioPlayedBackBufferCount;
}

- (NSUInteger)nativeUnexpectedAudioDrainCount {
    return _session.unexpectedAudioDrainCount;
}

- (NSUInteger)nativeSegmentAudioDrainCount {
    return _session.segmentAudioDrainCount;
}

- (NSUInteger)nativeAudioOutputRecoveryCount {
    return _session.audioOutputRecoveryCount;
}

- (BOOL)nativeAudioOutputDrained {
    return _session.audioOutputDrained;
}

- (float)nativeAudioMainMixerOutputVolume {
    SFXNativePlaybackSession *session = _session;
    return session != nil ? session.audioMainMixerOutputVolume : -1.0f;
}

- (float)volume {
    return _volume;
}

- (float)playbackRate {
    return _playbackRate;
}

- (SFXNativePlaybackDecodeMode)decodeMode {
    return _decodeMode;
}

- (SFXNativePlaybackDecodeMode)activeDecodeMode {
    SFXNativePlaybackSession *session = _session;
    return session != nil ? session.decodeMode : _decodeMode;
}

- (NSInteger)audioTrackIndex {
    return _audioTrackIndex;
}

- (void)setAudioTrackIndex:(NSInteger)audioTrackIndex {
    _audioTrackIndex = MAX(0, audioTrackIndex);
}

- (NSInteger)currentAudioTrackIndex {
    SFXNativePlaybackSession *session = _session;
    return session != nil ? session.audioTrackIndex : -1;
}

- (void)setVolume:(float)volume {
    _volume = fmaxf(0.0, fminf(volume, 1.0));
    [_session setVolume:_volume];
}

- (void)setPlaybackRate:(float)playbackRate {
    _playbackRate = SFXClampedPlaybackRate(playbackRate);
    [_session setPlaybackRate:_playbackRate];
}

- (BOOL)usingHardwareDecode {
    SFXNativePlaybackSession *session = _session;
    return session != nil ? session.usingHardwareDecode : NO;
}

- (BOOL)defersFirstFramePresentationCommit {
    @synchronized (self) {
        return _defersFirstFramePresentationCommit;
    }
}

- (void)setDefersFirstFramePresentationCommit:(BOOL)defersFirstFramePresentationCommit {
    @synchronized (self) {
        _defersFirstFramePresentationCommit = defersFirstFramePresentationCommit;
    }
}

- (void)setDecodeMode:(SFXNativePlaybackDecodeMode)decodeMode {
    SFXNativePlaybackDecodeMode previous = _decodeMode;
    switch (decodeMode) {
    case SFXNativePlaybackDecodeModeHardware:
    case SFXNativePlaybackDecodeModeSoftware:
        _decodeMode = decodeMode;
        break;
    default:
        _decodeMode = SFXNativePlaybackDecodeModeHardware;
        break;
    }
    NSLog(@"[Playback] SFXNativePlaybackPlayer.setDecodeMode: %ld -> %ld", (long)previous, (long)_decodeMode);
}

- (NSUInteger)beginPresentationTransition {
    @synchronized (self) {
        _nativePresentationGeneration += 1;
        _currentPresentationGeneration = _nativePresentationGeneration;
        return _nativePresentationGeneration;
    }
}

- (void)restoreCurrentPresentationGeneration:(NSUInteger)previousGeneration
                    ifCurrentGenerationIs:(NSUInteger)failedGeneration {
    @synchronized (self) {
        if (_currentPresentationGeneration == failedGeneration) {
            _currentPresentationGeneration = previousGeneration;
        }
    }
}

- (BOOL)isCurrentPresentationForSession:(SFXNativePlaybackSession *)session
                 presentationGeneration:(NSUInteger)presentationGeneration {
    @synchronized (self) {
        return _session == session
            && _currentPresentationGeneration == presentationGeneration;
    }
}

- (BOOL)shouldDeferFirstFrameCommitForSession:(SFXNativePlaybackSession *)session
                       presentationGeneration:(NSUInteger)presentationGeneration {
    @synchronized (self) {
        return _defersFirstFramePresentationCommit
            && _session == session
            && _currentPresentationGeneration == presentationGeneration
            && _lastNotifiedVideoPresentationGeneration != presentationGeneration;
    }
}

- (BOOL)commitPreparedPresentationForGeneration:(NSUInteger)presentationGeneration {
    SFXNativePlaybackSession *session = nil;
    @synchronized (self) {
        if (_session == nil || _currentPresentationGeneration != presentationGeneration) {
            return NO;
        }
        session = _session;
    }
    return [session commitPreparedFirstFrameForPresentationGeneration:presentationGeneration];
}

- (BOOL)enqueueSampleBuffer:(CMSampleBufferRef)sampleBuffer
                 forSession:(SFXNativePlaybackSession *)session
      presentationGeneration:(NSUInteger)presentationGeneration
          flushBeforeEnqueue:(BOOL)flushBeforeEnqueue {
    if (sampleBuffer == NULL) {
        return NO;
    }

    BOOL didFlush = NO;
    @synchronized (self) {
        if (_session != session
            || _currentPresentationGeneration != presentationGeneration) {
            return NO;
        }

        AVSampleBufferDisplayLayer *displayLayer = _nativeView.displayLayer;
        if (displayLayer == nil) {
            return NO;
        }
        [_nativeView setVideoOrientation:session.videoOrientation];
        if (flushBeforeEnqueue
            || displayLayer.status == AVQueuedSampleBufferRenderingStatusFailed) {
            [displayLayer flush];
            didFlush = YES;
        }
        [displayLayer enqueueSampleBuffer:sampleBuffer];
        CVPixelBufferRef snapshotBuffer = session->_latestSourceVideoPixelBuffer != NULL
            ? session->_latestSourceVideoPixelBuffer
            : (CVPixelBufferRef)CMSampleBufferGetImageBuffer(sampleBuffer);
        if (snapshotBuffer != NULL && snapshotBuffer != _latestSubmittedPixelBuffer) {
            CVPixelBufferRetain(snapshotBuffer);
            if (_latestSubmittedPixelBuffer != NULL) {
                CVPixelBufferRelease(_latestSubmittedPixelBuffer);
            }
            _latestSubmittedPixelBuffer = snapshotBuffer;
            _latestSubmittedVideoFrameSnapshot = nil;
        }
    }

    if (atomic_load_explicit(&_diagTransitionActive, memory_order_relaxed)) {
        CFTimeInterval nowHost = CACurrentMediaTime();
        os_unfair_lock_lock(&_diagLock);
        if (atomic_load_explicit(&_diagTransitionActive, memory_order_relaxed)) {
            if (_diagLastEnqueueHostSeconds > 0.0) {
                double gapMs = (nowHost - _diagLastEnqueueHostSeconds) * 1000.0;
                if (gapMs > _diagMaxInterFrameGapMs) {
                    _diagMaxInterFrameGapMs = gapMs;
                }
            }
            _diagLastEnqueueHostSeconds = nowHost;
            _diagVideoFrames += 1;
            if (didFlush) {
                _diagEnqueueFlushes += 1;
            }
        }
        os_unfair_lock_unlock(&_diagLock);
    }
    return YES;
}

- (void)session:(SFXNativePlaybackSession *)session
didPrepareFirstVideoFrameAtMilliseconds:(NSInteger)milliseconds
                       videoWidth:(NSInteger)videoWidth
                      videoHeight:(NSInteger)videoHeight
presentationGeneration:(NSUInteger)presentationGeneration {
    id<SFXNativePlaybackPlayerDelegate> delegate = nil;
    @synchronized (self) {
        if (_session != session
            || _currentPresentationGeneration != presentationGeneration
            || _lastNotifiedPreparedVideoPresentationGeneration == presentationGeneration
            || _lastNotifiedVideoPresentationGeneration == presentationGeneration) {
            return;
        }
        _lastNotifiedPreparedVideoPresentationGeneration = presentationGeneration;
        delegate = self.delegate;
    }

    if ([delegate respondsToSelector:@selector(nativePlaybackPlayer:didPrepareFirstVideoFrameAtMilliseconds:videoWidth:videoHeight:presentationGeneration:)]) {
        [delegate nativePlaybackPlayer:self
            didPrepareFirstVideoFrameAtMilliseconds:milliseconds
                                         videoWidth:videoWidth
                                        videoHeight:videoHeight
                             presentationGeneration:presentationGeneration];
    } else {
        [self commitPreparedPresentationForGeneration:presentationGeneration];
    }
}

- (void)session:(SFXNativePlaybackSession *)session
didPresentVideoFrameAtMilliseconds:(NSInteger)milliseconds
presentationGeneration:(NSUInteger)presentationGeneration {
    id<SFXNativePlaybackPlayerDelegate> delegate = nil;
    @synchronized (self) {
        if (_session != session
            || _currentPresentationGeneration != presentationGeneration
            || _lastNotifiedVideoPresentationGeneration == presentationGeneration) {
            return;
        }
        _lastNotifiedVideoPresentationGeneration = presentationGeneration;
        delegate = self.delegate;
    }

    if ([delegate respondsToSelector:@selector(nativePlaybackPlayer:didPresentVideoFrameAtMilliseconds:presentationGeneration:)]) {
        [delegate nativePlaybackPlayer:self
            didPresentVideoFrameAtMilliseconds:milliseconds
            presentationGeneration:presentationGeneration];
    }
}

- (void)session:(SFXNativePlaybackSession *)session
didFailToOpenWithError:(NSError *)error
presentationGeneration:(NSUInteger)presentationGeneration {
    id<SFXNativePlaybackPlayerDelegate> delegate = nil;
    @synchronized (self) {
        if (_session != session
            || _currentPresentationGeneration != presentationGeneration) {
            return;
        }
        _session = nil;
        _currentPath = nil;
        delegate = self.delegate;
    }

    NSError *resolvedError = error ?: SFXNativePlaybackError(10, @"Native playback failed to open media.");
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([delegate respondsToSelector:@selector(nativePlaybackPlayer:didFailToOpenWithError:presentationGeneration:)]) {
            [delegate nativePlaybackPlayer:self
                    didFailToOpenWithError:resolvedError
                  presentationGeneration:presentationGeneration];
        } else {
            [delegate nativePlaybackPlayer:self
                        didFailWithMessage:resolvedError.localizedDescription];
        }
    });
}

- (BOOL)openPath:(NSString *)path
startMilliseconds:(NSInteger)startMilliseconds
           error:(NSError **)error {
    return [self openPath:path
        startMilliseconds:startMilliseconds
          endMilliseconds:SFXNoSegmentEndMilliseconds
       pausesAtSegmentEnd:NO
     pauseAfterFirstFrame:NO
                    error:error];
}

- (BOOL)openPath:(NSString *)path
startMilliseconds:(NSInteger)startMilliseconds
 endMilliseconds:(NSInteger)endMilliseconds
           error:(NSError **)error {
    return [self openPath:path
        startMilliseconds:startMilliseconds
          endMilliseconds:endMilliseconds
       pausesAtSegmentEnd:NO
     pauseAfterFirstFrame:NO
                    error:error];
}

- (BOOL)openPath:(NSString *)path
startMilliseconds:(NSInteger)startMilliseconds
autoStopAtMilliseconds:(NSInteger)endMilliseconds
                  error:(NSError **)error {
    return [self openPath:path
        startMilliseconds:startMilliseconds
          endMilliseconds:endMilliseconds
       pausesAtSegmentEnd:YES
     pauseAfterFirstFrame:NO
                    error:error];
}

- (BOOL)openPath:(NSString *)path
startMilliseconds:(NSInteger)startMilliseconds
 endMilliseconds:(NSInteger)endMilliseconds
pausesAtSegmentEnd:(BOOL)pausesAtSegmentEnd
pauseAfterFirstFrame:(BOOL)pauseAfterFirstFrame
           error:(NSError **)error {
    NSUInteger presentationGeneration = [self beginPresentationTransition];
    return [self openPath:path
        startMilliseconds:startMilliseconds
          endMilliseconds:endMilliseconds
       pausesAtSegmentEnd:pausesAtSegmentEnd
   presentationGeneration:presentationGeneration
  flushDisplayBeforeStart:NO
     pauseAfterFirstFrame:pauseAfterFirstFrame
allowAutomaticSoftwareRecycle:!_didRecycleInitialSoftwareSession
                    error:error];
}

- (BOOL)openPath:(NSString *)path
startMilliseconds:(NSInteger)startMilliseconds
 endMilliseconds:(NSInteger)endMilliseconds
pausesAtSegmentEnd:(BOOL)pausesAtSegmentEnd
presentationGeneration:(NSUInteger)presentationGeneration
flushDisplayBeforeStart:(BOOL)flushDisplayBeforeStart
 pauseAfterFirstFrame:(BOOL)pauseAfterFirstFrame
allowAutomaticSoftwareRecycle:(BOOL)allowAutomaticSoftwareRecycle
           error:(NSError **)error {
    CFTimeInterval openStart = CACurrentMediaTime();
    BOOL isSamePath = NO;
    @synchronized (self) {
        isSamePath = (_currentPath != nil && [_currentPath isEqualToString:path]);
    }
    if (!isSamePath) {
        [self cancelTimelineThumbnailRequests];
        SFXKeyframeThumbnailDecoder *thumbnailDecoder = _thumbnailDecoder;
        dispatch_async(_scrubPreviewQueue, ^{
            [thumbnailDecoder invalidate];
        });
    }
    CFTimeInterval s2Start = CACurrentMediaTime();
    [self stopAndFlushDisplay:flushDisplayBeforeStart];
    double s2StopPrevMs = (CACurrentMediaTime() - s2Start) * 1000.0;
    @synchronized (self) {
        _currentPath = [path copy];
    }

    SFXNativePlaybackSession *session = [[SFXNativePlaybackSession alloc]
        initWithPath:path
        startMilliseconds:startMilliseconds
        endMilliseconds:endMilliseconds
        pausesAtSegmentEnd:pausesAtSegmentEnd
        layer:_nativeView.displayLayer
        delegate:self.delegate
        owner:self
        volume:_volume
        playbackRate:_playbackRate
        decodeMode:_decodeMode
        audioTrackIndex:_audioTrackIndex
        presentationGeneration:presentationGeneration
        pauseAfterFirstFrame:pauseAfterFirstFrame
        allowAutomaticSoftwareRecycle:allowAutomaticSoftwareRecycle
        error:error
    ];
    if (session == nil) {
        @synchronized (self) {
            _currentPath = nil;
        }
        return NO;
    }

    @synchronized (self) {
        _session = session;
        if (session.audioTrackIndex >= 0) {
            _audioTrackIndex = session.audioTrackIndex;
        }
        _nativeSessionOpenCount += 1;
    }
    [session configurePerfOpenStart:openStart stopPrevMs:s2StopPrevMs];
    [_session start];
    return YES;
}

- (BOOL)seekToMilliseconds:(NSInteger)milliseconds error:(NSError **)error {
    return [self seekToMilliseconds:milliseconds
                   endMilliseconds:SFXNoSegmentEndMilliseconds
               pausesAtSegmentEnd:NO
                pauseAfterFirstFrame:NO
                               error:error];
}

- (BOOL)seekToMilliseconds:(NSInteger)milliseconds
      pauseAfterFirstFrame:(BOOL)pauseAfterFirstFrame
                     error:(NSError **)error {
    return [self seekToMilliseconds:milliseconds
                     endMilliseconds:SFXNoSegmentEndMilliseconds
                 pausesAtSegmentEnd:NO
                pauseAfterFirstFrame:pauseAfterFirstFrame
                               error:error];
}

- (BOOL)seekToMilliseconds:(NSInteger)milliseconds
           endMilliseconds:(NSInteger)endMilliseconds
                     error:(NSError **)error {
    return [self seekToMilliseconds:milliseconds
                     endMilliseconds:endMilliseconds
                 pausesAtSegmentEnd:NO
                pauseAfterFirstFrame:NO
                               error:error];
}

- (BOOL)seekToMilliseconds:(NSInteger)milliseconds
    autoStopAtMilliseconds:(NSInteger)endMilliseconds
                     error:(NSError **)error {
    return [self seekToMilliseconds:milliseconds
             autoStopAtMilliseconds:endMilliseconds
                pauseAfterFirstFrame:NO
                               error:error];
}

- (BOOL)seekToMilliseconds:(NSInteger)milliseconds
    autoStopAtMilliseconds:(NSInteger)endMilliseconds
      pauseAfterFirstFrame:(BOOL)pauseAfterFirstFrame
                     error:(NSError **)error {
    return [self seekToMilliseconds:milliseconds
                     endMilliseconds:endMilliseconds
                 pausesAtSegmentEnd:YES
                pauseAfterFirstFrame:pauseAfterFirstFrame
                               error:error];
}

- (BOOL)seekToMilliseconds:(NSInteger)milliseconds
           endMilliseconds:(NSInteger)endMilliseconds
      pauseAfterFirstFrame:(BOOL)pauseAfterFirstFrame
                     error:(NSError **)error {
    return [self seekToMilliseconds:milliseconds
                     endMilliseconds:endMilliseconds
                 pausesAtSegmentEnd:NO
                pauseAfterFirstFrame:pauseAfterFirstFrame
                               error:error];
}

- (BOOL)seekToMilliseconds:(NSInteger)milliseconds
           endMilliseconds:(NSInteger)endMilliseconds
       pausesAtSegmentEnd:(BOOL)pausesAtSegmentEnd
      pauseAfterFirstFrame:(BOOL)pauseAfterFirstFrame
                     error:(NSError **)error {
    if (_currentPath == nil) {
        if (error != NULL) {
            *error = SFXNativePlaybackError(40, @"Native playback has no current file to seek.");
        }
        return NO;
    }

    if (_session == nil) {
        if (error != NULL) {
            *error = SFXNativePlaybackError(42, @"Native playback has no active session to seek.");
        }
        return NO;
    }

    SFXNativePlaybackSession *session = _session;
    NSUInteger previousPresentationGeneration = session.presentationGeneration;
    NSUInteger presentationGeneration = [self beginPresentationTransition];
    if (session.isFinished) {
        return [self openPath:_currentPath
            startMilliseconds:milliseconds
              endMilliseconds:endMilliseconds
           pausesAtSegmentEnd:pausesAtSegmentEnd
           presentationGeneration:presentationGeneration
           flushDisplayBeforeStart:NO
          pauseAfterFirstFrame:pauseAfterFirstFrame
     allowAutomaticSoftwareRecycle:!_didRecycleInitialSoftwareSession
                        error:error];
    }

    if (![session seekToMilliseconds:milliseconds
                      endMilliseconds:endMilliseconds
                  pausesAtSegmentEnd:pausesAtSegmentEnd
             presentationGeneration:presentationGeneration
                 pauseAfterFirstFrame:pauseAfterFirstFrame
                                error:error]) {
        if (session.isFinished) {
            return [self openPath:_currentPath
                startMilliseconds:milliseconds
                  endMilliseconds:endMilliseconds
               pausesAtSegmentEnd:pausesAtSegmentEnd
               presentationGeneration:presentationGeneration
               flushDisplayBeforeStart:NO
              pauseAfterFirstFrame:pauseAfterFirstFrame
         allowAutomaticSoftwareRecycle:!_didRecycleInitialSoftwareSession
                            error:error];
        }
        [self restoreCurrentPresentationGeneration:previousPresentationGeneration
                           ifCurrentGenerationIs:presentationGeneration];
        return NO;
    }

    @synchronized (self) {
        _nativeInSessionSeekCount += 1;
    }
    BOOL usingHW = session.usingHardwareDecode;
    NSLog(@"[Playback] Seek: path=%@, targetMs=%ld, activeSessionPipeline=%@",
          _currentPath, (long)milliseconds,
          usingHW ? @"Hardware (VideoToolbox)" : @"Software");
    return YES;
}

- (BOOL)setTimelineScrubbing:(BOOL)active error:(NSError **)error {
    if (_session == nil) {
        if (error != NULL) {
            *error = SFXNativePlaybackError(42, @"Native playback has no active session for timeline scrubbing.");
        }
        return NO;
    }

    if (active) {
        [_session setReadAheadSuspended:YES];
        [_session setPaused:YES];
    } else {
        [_session setReadAheadSuspended:NO];
    }
    return YES;
}

- (NSInteger)keyframeTimestampMillisecondsForTargetMilliseconds:(NSInteger)milliseconds {
    SFXNativePlaybackSession *session = nil;
    @synchronized (self) {
        session = _session;
    }
    if (session == nil) {
        return -1;
    }
    return [session keyframeTimestampMillisecondsForTargetMilliseconds:MAX(0, milliseconds)];
}

- (void)requestTimelineThumbnailAtMilliseconds:(NSInteger)milliseconds
                              targetPixelWidth:(NSInteger)targetPixelWidth
                                    completion:(void (^)(CGImageRef _Nullable image, NSInteger keyframeMilliseconds, NSInteger videoWidth, NSInteger videoHeight))completion {
    NSString *path = nil;
    NSString *httpHeaders = nil;
    SFXKeyframeThumbnailDecoder *thumbnailDecoder = nil;
    NSUInteger generation = 0;
    @synchronized (self) {
        if (_currentPath == nil) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(NULL, -1, 0, 0);
            });
            return;
        }
        _scrubPreviewGeneration += 1;
        generation = _scrubPreviewGeneration;
        path = [_currentPath copy];
        httpHeaders = [_httpHeaders copy];
        thumbnailDecoder = _thumbnailDecoder;
    }

    NSInteger targetMilliseconds = MAX(0, milliseconds);
    NSInteger safePixelWidth = MAX(1, targetPixelWidth);
    dispatch_async(_scrubPreviewQueue, ^{
        @autoreleasepool {
            @synchronized (self) {
                if (generation != _scrubPreviewGeneration
                    || _currentPath == nil
                    || ![_currentPath isEqualToString:path]) {
                    return;
                }
            }

            NSInteger keyframeMilliseconds = targetMilliseconds;
            NSInteger videoWidth = 0;
            NSInteger videoHeight = 0;
            CGImageRef image = [thumbnailDecoder copyThumbnailImageForPath:path
                                                               httpHeaders:httpHeaders
                                                            atMilliseconds:targetMilliseconds
                                                          targetPixelWidth:safePixelWidth
                                                   keyframeMillisecondsOut:&keyframeMilliseconds
                                                             videoWidthOut:&videoWidth
                                                            videoHeightOut:&videoHeight];

            @synchronized (self) {
                if (generation != _scrubPreviewGeneration
                    || _currentPath == nil
                    || ![_currentPath isEqualToString:path]) {
                    if (image != NULL) {
                        CGImageRelease(image);
                    }
                    return;
                }
            }

            dispatch_async(dispatch_get_main_queue(), ^{
                BOOL isCurrent = NO;
                @synchronized (self) {
                    isCurrent = (generation == _scrubPreviewGeneration
                        && _currentPath != nil
                        && [_currentPath isEqualToString:path]);
                }
                if (isCurrent) {
                    completion(image, keyframeMilliseconds, videoWidth, videoHeight);
                }
                if (image != NULL) {
                    CGImageRelease(image);
                }
            });
        }
    });
}

- (void)cancelTimelineThumbnailRequests {
    @synchronized (self) {
        _scrubPreviewGeneration += 1;
    }
}

- (void)invalidateTimelineThumbnailCache {
    [self cancelTimelineThumbnailRequests];
    SFXKeyframeThumbnailDecoder *thumbnailDecoder = _thumbnailDecoder;
    dispatch_async(_scrubPreviewQueue, ^{
        [thumbnailDecoder clearCache];
    });
}

- (void)requestAutomaticSoftwareRecycleForSession:(SFXNativePlaybackSession *)session
                                   atMilliseconds:(NSInteger)milliseconds
                           presentationGeneration:(NSUInteger)presentationGeneration {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (![self isCurrentPresentationForSession:session
                            presentationGeneration:presentationGeneration]
            || _currentPath == nil
            || _didRecycleInitialSoftwareSession) {
            return;
        }

        _didRecycleInitialSoftwareSession = YES;
        NSString *path = [_currentPath copy];
        NSError *error = nil;
	        BOOL opened = [self openPath:path
	            startMilliseconds:MAX(0, milliseconds)
	              endMilliseconds:session.segmentEndMilliseconds
	           pausesAtSegmentEnd:session.pausesAtSegmentEnd
	           presentationGeneration:presentationGeneration
	           flushDisplayBeforeStart:NO
	          pauseAfterFirstFrame:NO
     allowAutomaticSoftwareRecycle:NO
                         error:&error];
        if (!opened) {
            NSString *message = error.localizedDescription ?: @"Automatic software playback recycle failed.";
            [self.delegate nativePlaybackPlayer:self didFailWithMessage:message];
        }
    });
}

- (void)requestAudioOutputRecoveryForSession:(SFXNativePlaybackSession *)session {
    BOOL shouldSchedule = NO;
    @synchronized (self) {
        if (_session != session) {
            return;
        }
        _audioOutputRecoveryRequested = YES;
        if (!_audioOutputRecoveryScheduled) {
            _audioOutputRecoveryScheduled = YES;
            shouldSchedule = YES;
        }
    }

    if (shouldSchedule) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self performPendingAudioOutputRecovery];
        });
    }
}

- (void)performPendingAudioOutputRecovery {
    SFXNativePlaybackSession *session = nil;
    @synchronized (self) {
        if (!_audioOutputRecoveryScheduled || !_audioOutputRecoveryRequested || _session == nil) {
            _audioOutputRecoveryScheduled = NO;
            return;
        }
        session = _session;
        _audioOutputRecoveryRequested = NO;
    }

    if (session.isFinished) {
        @synchronized (self) {
            if (_session == session) {
                _audioOutputRecoveryScheduled = NO;
            }
        }
        return;
    }

    NSError *error = nil;
    BOOL recovered = [session recoverAudioOutputWithError:&error];

    BOOL shouldRepeat = NO;
    BOOL shouldReportFailure = NO;
    @synchronized (self) {
        if (_session != session) {
            _audioOutputRecoveryScheduled = NO;
            _audioOutputRecoveryRequested = NO;
            return;
        }
        shouldRepeat = _audioOutputRecoveryRequested;
        _audioOutputRecoveryScheduled = shouldRepeat;
        shouldReportFailure = !recovered && !shouldRepeat;
    }

    if (shouldRepeat) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self performPendingAudioOutputRecovery];
        });
    } else if (shouldReportFailure) {
        NSString *message = error.localizedDescription ?: @"Audio output recovery failed.";
        [self.delegate nativePlaybackPlayer:self didFailWithMessage:message];
    }
}

- (BOOL)setPaused:(BOOL)paused error:(NSError **)error {
    if (_session == nil) {
        if (error != NULL) {
            *error = SFXNativePlaybackError(41, @"Native playback has no active session.");
        }
        return NO;
    }

    [_session setPaused:paused];
    return YES;
}

- (BOOL)updateAutoStopAtMilliseconds:(NSInteger)endMilliseconds {
    SFXNativePlaybackSession *session = nil;
    @synchronized (self) {
        session = _session;
    }
    if (session == nil) {
        return NO;
    }
    return [session updateAutoStopAtMilliseconds:endMilliseconds];
}

- (BOOL)selectAudioTrackIndex:(NSInteger)audioTrackIndex error:(NSError **)error {
    self.audioTrackIndex = audioTrackIndex;
    SFXNativePlaybackSession *session = _session;
    NSString *path = [_currentPath copy];
    if (session == nil || path == nil) {
        if (error != NULL) {
            *error = SFXNativePlaybackError(43, @"Native playback has no current file to switch audio tracks.");
        }
        return NO;
    }

    // The session is reopened where it stands, as the automatic software
    // recycle does, under the same presentation so nothing above sees a new
    // one. A finished session stays paused rather than finishing again.
    NSInteger milliseconds = MAX(0, (NSInteger)llround(session.currentTime * 1000.0));
    return [self openPath:path
        startMilliseconds:milliseconds
          endMilliseconds:session.segmentEndMilliseconds
       pausesAtSegmentEnd:session.pausesAtSegmentEnd
       presentationGeneration:session.presentationGeneration
       flushDisplayBeforeStart:NO
      pauseAfterFirstFrame:session.isPaused || session.isFinished
 allowAutomaticSoftwareRecycle:!_didRecycleInitialSoftwareSession
                    error:error];
}

- (void)beginDiagnosticSizeTransition {
    if (!SFXIsDebugTelemetryEnabled()) {
        return;
    }
    [_nativeView resetDiagnosticLayoutCount];
    NSUInteger startRemovals = _nativeView.displayImageRemovalCount;
    os_unfair_lock_lock(&_diagLock);
    _diagStartImageRemovals = startRemovals;
    _diagVideoFrames = 0;
    _diagEnqueueFlushes = 0;
    _diagLastEnqueueHostSeconds = 0.0;
    _diagMaxInterFrameGapMs = 0.0;
    atomic_store_explicit(&_diagTransitionActive, true, memory_order_relaxed);
    os_unfair_lock_unlock(&_diagLock);
}

- (BOOL)consumeDiagnosticSizeTransitionVideoFrames:(NSUInteger *)videoFramesOut
                                          maxGapMs:(double *)maxGapMsOut
                               displayLayerLayouts:(NSUInteger *)displayLayerLayoutsOut
                               displayLayerFlushes:(NSUInteger *)displayLayerFlushesOut
                                         isPlaying:(BOOL *)isPlayingOut {
    if (!atomic_load_explicit(&_diagTransitionActive, memory_order_relaxed)) {
        return NO;
    }
    NSUInteger dlLayouts = [_nativeView diagnosticLayoutCount];
    NSUInteger curRemovals = _nativeView.displayImageRemovalCount;
    BOOL wasActive = NO;
    NSUInteger startRemovals = 0;
    NSUInteger videoFrames = 0;
    NSUInteger enqFlushes = 0;
    double maxGapMs = 0.0;

    os_unfair_lock_lock(&_diagLock);
    wasActive = atomic_exchange_explicit(&_diagTransitionActive, false, memory_order_relaxed);
    if (wasActive) {
        startRemovals = _diagStartImageRemovals;
        videoFrames = _diagVideoFrames;
        enqFlushes = _diagEnqueueFlushes;
        maxGapMs = _diagMaxInterFrameGapMs;
    }
    os_unfair_lock_unlock(&_diagLock);
    if (!wasActive) {
        return NO;
    }

    SFXNativePlaybackSession *session = nil;
    @synchronized (self) {
        session = _session;
    }
    NSUInteger removalsDelta = curRemovals >= startRemovals ? (curRemovals - startRemovals) : 0;
    if (videoFramesOut) *videoFramesOut = videoFrames;
    if (maxGapMsOut) *maxGapMsOut = maxGapMs;
    if (displayLayerLayoutsOut) *displayLayerLayoutsOut = dlLayouts;
    if (displayLayerFlushesOut) *displayLayerFlushesOut = enqFlushes + removalsDelta;
    if (isPlayingOut) *isPlayingOut = (session != nil && session.isPlaying);
    return YES;
}

- (void)stop {
    [self beginPresentationTransition];
    [self stopAndFlushDisplay:YES];
}

- (void)stopAndFlushDisplay:(BOOL)flushDisplay {
    if (flushDisplay) {
        [self cancelTimelineThumbnailRequests];
        SFXKeyframeThumbnailDecoder *thumbnailDecoder = _thumbnailDecoder;
        dispatch_async(_scrubPreviewQueue, ^{
            [thumbnailDecoder invalidate];
        });
    }
    SFXNativePlaybackSession *previousSession = nil;
    @synchronized (self) {
        previousSession = _session;
        _session = nil;
        _currentPath = nil;
        _audioOutputRecoveryScheduled = NO;
        _audioOutputRecoveryRequested = NO;
        if (flushDisplay) {
            if (_latestSubmittedPixelBuffer != NULL) {
                CVPixelBufferRelease(_latestSubmittedPixelBuffer);
                _latestSubmittedPixelBuffer = NULL;
            }
            _latestSubmittedVideoFrameSnapshot = nil;
        }
    }
    if (previousSession != nil) {
        [previousSession cancelAsync];
    }
    if (flushDisplay) {
        [_nativeView setVideoOrientation:SFXVideoOrientationUp];
        [_nativeView flush];
    }
}

@end
