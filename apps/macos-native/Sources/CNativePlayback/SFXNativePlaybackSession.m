#import "SFXNativePlaybackInternal.h"

static int SFXFFmpegInterruptCallback(void *opaque) {
    if (opaque == NULL) {
        return 0;
    }
    SFXNativePlaybackSession *session = (__bridge SFXNativePlaybackSession *)opaque;
    return [session isCancelledForIOInterrupt] ? 1 : 0;
}

static BOOL SFXIsRunningInUnitTestProcess(void) {
    NSProcessInfo *processInfo = [NSProcessInfo processInfo];
    NSString *processName = processInfo.processName;
    if ([processName isEqualToString:@"xctest"]
        || [processName containsString:@"swiftpm-testing-helper"]) {
        return YES;
    }
    NSDictionary<NSString *, NSString *> *environment = processInfo.environment;
    if (environment[@"XCTestConfigurationFilePath"] != nil
        || environment[@"XCTestBundlePath"] != nil) {
        return YES;
    }
    return NSClassFromString(@"XCTestCase") != Nil;
}

@implementation SFXNativePlaybackSession

- (instancetype)initWithPath:(NSString *)path
	           startMilliseconds:(NSInteger)startMilliseconds
	             endMilliseconds:(NSInteger)endMilliseconds
	       pausesAtSegmentEnd:(BOOL)pausesAtSegmentEnd
	                       layer:(AVSampleBufferDisplayLayer *)displayLayer
	                    delegate:(id<SFXNativePlaybackPlayerDelegate>)delegate
	                      owner:(SFXNativePlaybackPlayer *)owner
	                      volume:(float)volume
	                playbackRate:(float)playbackRate
	                  decodeMode:(SFXNativePlaybackDecodeMode)decodeMode
	             audioTrackIndex:(NSInteger)audioTrackIndex
	      presentationGeneration:(NSUInteger)presentationGeneration
	         pauseAfterFirstFrame:(BOOL)pauseAfterFirstFrame
 allowAutomaticSoftwareRecycle:(BOOL)allowAutomaticSoftwareRecycle
                       error:(NSError **)error {
    self = [super init];
    if (self == nil) {
        return nil;
    }

    _path = [path copy];
    _displayLayer = displayLayer;
    _delegate = delegate;
    _owner = owner;
    _volume = volume;
    atomic_init(&_audioMainMixerOutputVolume, -1.0f);
    atomic_init(&_playbackRate, SFXClampedPlaybackRate(playbackRate));
    _decodeMode = decodeMode;
    _presentationGeneration = presentationGeneration;
    atomic_init(&_pauseAfterFirstFrame, pauseAfterFirstFrame);
    atomic_init(&_didPauseAfterFirstFrame, false);
	    _allowAutomaticSoftwareRecycle = allowAutomaticSoftwareRecycle;
	    _seekSeconds = MAX(0, (double)startMilliseconds / 1000.0);
	    _alignPreTargetSeekFrames = (_seekSeconds > 0);
	    NSInteger safeEndMilliseconds = SFXSanitizedSegmentEndMilliseconds(startMilliseconds, endMilliseconds);
	    _segmentEndSeconds = safeEndMilliseconds >= 0 ? (double)safeEndMilliseconds / 1000.0 : -1;
	    _pausesAtSegmentEnd = pausesAtSegmentEnd && safeEndMilliseconds >= 0;
	    _currentTime = _seekSeconds;
    _videoStreamIndex = -1;
    _audioStreamIndex = -1;
    _requestedAudioTrackIndex = audioTrackIndex;
    _audioTrackIndex = -1;
    _videoOrientation = SFXVideoOrientationUp;
    dispatch_queue_attr_t interactiveSerialAttr = dispatch_queue_attr_make_with_qos_class(
        DISPATCH_QUEUE_SERIAL,
        QOS_CLASS_USER_INTERACTIVE,
        0
    );
    _decodeQueue = dispatch_queue_create("CueSeeker.NativePlayback.Decode", interactiveSerialAttr);
    _demuxQueue = dispatch_queue_create("CueSeeker.NativePlayback.Demux", DISPATCH_QUEUE_SERIAL);
    _audioDecodeQueue = dispatch_queue_create("CueSeeker.NativePlayback.AudioDecode", interactiveSerialAttr);
    _starvationQueue = dispatch_queue_create("CueSeeker.NativePlayback.Starvation", DISPATCH_QUEUE_SERIAL);
    _displaySubmissionLock = [[NSLock alloc] init];
    _audioClockLock = [[NSLock alloc] init];
    _pendingDisplayPresentationTime = kCMTimeInvalid;
    _pendingDisplayAutomaticRecycleMilliseconds = -1;
    _pendingDisplayFrameMilliseconds = -1;
    _lastSubmittedVideoFrameMilliseconds = -1;
    _lastScheduledAudioStartMilliseconds = -1;
    _lastScheduledAudioEndMilliseconds = -1;
    _lastFinishedSegmentEndMilliseconds = -1;
    _lastRebufferDurationMilliseconds = -1;
    _audioFirstScheduledMediaSeconds = NAN;
    _pendingCoalescedAudioStartMediaSeconds = NAN;
    _pendingCoalescedAudioEndMediaSeconds = NAN;
    _audioLastFrameEndSeconds = NAN;
    _lastPacedVideoMediaSeconds = NAN;
    _fallbackClockMediaSeconds = NAN;
    _frozenClockMediaSeconds = NAN;
    _displayClockFloorSeconds = _seekSeconds;
    _lastObservedAudioPlayerSampleTime = -1;
    _playbackGeneration = 1;
    _audioOutputDrained = YES;
    _packetQueueCondition = [[NSCondition alloc] init];
    _pacingCondition = [[NSCondition alloc] init];
    atomic_init(&_audioPlayerStarted, false);
    atomic_init(&_audioInputEnded, false);
    atomic_init(&_segmentAudioBoundaryReached, false);
    atomic_init(&_segmentVideoBoundaryReached, false);
    _segmentWaitingForAudioCompletion = NO;
    _segmentAudioPlaybackCompleted = NO;
	    atomic_init(&_cancelled, false);
	    atomic_init(&_segmentEnding, false);
	    atomic_init(&_finishingForAutomaticRecycle, false);
    atomic_init(&_decodeLoopFinished, false);
    atomic_init(&_decodeWaitingForPacket, false);
    atomic_init(&_paused, false);
    atomic_init(&_playing, false);

    if (_path.length == 0) {
        if (error != NULL) {
            *error = SFXNativePlaybackError(10, @"Native playback media path is empty.");
        }
        return nil;
    }
    if (!SFXIsHTTPMediaPath(_path.UTF8String)
        && ![[NSFileManager defaultManager] isReadableFileAtPath:_path]) {
        if (error != NULL) {
            *error = SFXNativePlaybackError(10, @"Native playback media file is not readable.");
        }
        return nil;
    }

    return self;
}

- (void)dealloc {
    [_audioClockLock lock];
    [self clearScheduledAudioSegmentsLocked];
    [_audioClockLock unlock];
}

- (NSString *)path {
    return _path;
}

- (double)currentTime {
    [_packetQueueCondition lock];
    BOOL busy = _seekRequestPending || _seekRequestInProgress || _audioResetInProgress;
    [_packetQueueCondition unlock];

    double storedTime = 0.0;
    BOOL live = NO;
    @synchronized (self) {
        storedTime = _currentTime;
        live = !busy && _playbackClockInitialized && !atomic_load(&_paused) && !_isPausedInsideLoop
            && !_isRebuffering && !_segmentEndReached && !_playbackFinishNotified
            && !atomic_load(&_decodeLoopFinished) && !atomic_load(&_cancelled);
    }
    if (!live) {
        return storedTime;
    }
    double clockMedia = [self masterClockMediaSecondsAtHostSeconds:CACurrentMediaTime()
                                                     timelineEpoch:NULL fromLiveAudio:NULL];
    return isfinite(clockMedia) ? [self clampedDisplayMediaSeconds:clockMedia] : storedTime;
}

- (double)duration {
    @synchronized (self) {
        return _duration;
    }
}

- (void)getDisplayVideoWidth:(NSInteger *)widthOut height:(NSInteger *)heightOut {
    int storageWidth = 0;
    int storageHeight = 0;
    AVRational sar = (AVRational){1, 1};
    SFXVideoOrientation orientation = SFXVideoOrientationUp;
    @synchronized (self) {
        storageWidth = _videoFrameWidth;
        storageHeight = _videoFrameHeight;
        sar = _videoSampleAspectRatio;
        orientation = _videoOrientation;
    }
    NSInteger unrotatedWidth = SFXDisplayVideoWidthForDimensionsAndSAR(storageWidth, storageHeight, sar);
    NSInteger unrotatedHeight = storageHeight > 0 ? storageHeight : 0;
    BOOL swaps = SFXVideoOrientationSwapsDimensions(orientation);
    if (widthOut != NULL) {
        *widthOut = swaps ? unrotatedHeight : unrotatedWidth;
    }
    if (heightOut != NULL) {
        *heightOut = swaps ? unrotatedWidth : unrotatedHeight;
    }
}

- (NSInteger)videoWidth {
    NSInteger width = 0;
    [self getDisplayVideoWidth:&width height:NULL];
    return width;
}

- (NSInteger)videoHeight {
    NSInteger height = 0;
    [self getDisplayVideoWidth:NULL height:&height];
    return height;
}

- (SFXVideoOrientation)videoOrientation {
    @synchronized (self) {
        return _videoOrientation;
    }
}

- (BOOL)isPlaying {
    if (atomic_load(&_pauseAfterFirstFrame) && !atomic_load(&_didPauseAfterFirstFrame)) {
        return NO;
    }
    return atomic_load(&_playing);
}

- (NSUInteger)presentationGeneration {
    [_packetQueueCondition lock];
    NSUInteger generation = _presentationGeneration;
    [_packetQueueCondition unlock];
    return generation;
}

- (NSUInteger)presentedVideoFrameCount {
    @synchronized (self) {
        return _presentedVideoFrameCount;
    }
}

- (NSInteger)lastSubmittedVideoFrameMilliseconds {
    @synchronized (self) {
        return _lastSubmittedVideoFrameMilliseconds;
    }
}

- (NSInteger)lastScheduledAudioStartMilliseconds {
    @synchronized (self) {
        return _lastScheduledAudioStartMilliseconds;
    }
}

- (NSInteger)lastScheduledAudioEndMilliseconds {
    @synchronized (self) {
        return _lastScheduledAudioEndMilliseconds;
    }
}

- (NSUInteger)segmentFinishNotificationCount {
    @synchronized (self) {
        return _segmentFinishNotificationCount;
    }
}

- (NSInteger)lastFinishedSegmentEndMilliseconds {
    @synchronized (self) {
        return _lastFinishedSegmentEndMilliseconds;
    }
}

- (NSUInteger)rebufferCount {
    @synchronized (self) {
        return _rebufferCount;
    }
}

- (NSInteger)lastRebufferDurationMilliseconds {
    @synchronized (self) {
        return _lastRebufferDurationMilliseconds;
    }
}

- (BOOL)lastRebufferStartedWhileWaitingForPacket {
    @synchronized (self) {
        return _lastRebufferStartedWhileWaitingForPacket;
    }
}

- (NSUInteger)audioPlayedBackBufferCount {
    @synchronized (self) {
        return _audioPlayedBackBufferCount;
    }
}

- (NSUInteger)unexpectedAudioDrainCount {
    @synchronized (self) {
        return _unexpectedAudioDrainCount;
    }
}

- (NSUInteger)segmentAudioDrainCount {
    @synchronized (self) {
        return _segmentAudioDrainCount;
    }
}

- (NSUInteger)audioOutputRecoveryCount {
    @synchronized (self) {
        return _audioOutputRecoveryCount;
    }
}

- (BOOL)audioOutputDrained {
    [_packetQueueCondition lock];
    BOOL drained = _audioOutputDrained;
    [_packetQueueCondition unlock];
    return drained;
}

- (float)audioMainMixerOutputVolume {
    return atomic_load(&_audioMainMixerOutputVolume);
}

- (BOOL)isFinished {
    return atomic_load(&_decodeLoopFinished);
}

- (BOOL)isPaused {
    return atomic_load(&_paused)
        || (atomic_load(&_pauseAfterFirstFrame) && !atomic_load(&_didPauseAfterFirstFrame));
}

- (NSInteger)audioTrackIndex {
    @synchronized (self) {
        return _audioTrackIndex;
    }
}

- (SFXNativePlaybackDecodeMode)decodeMode {
    return _decodeMode;
}

- (BOOL)usingHardwareDecode {
    @synchronized (self) {
        return _usingHardwareDecode;
    }
}

- (BOOL)hasActiveSegmentEnd {
    @synchronized (self) {
        return isfinite(_segmentEndSeconds) && _segmentEndSeconds >= 0;
    }
}

- (BOOL)mediaSecondsReachedSegmentEnd:(double)mediaSeconds {
    @synchronized (self) {
        return isfinite(_segmentEndSeconds)
            && _segmentEndSeconds >= 0
            && isfinite(mediaSeconds)
            && mediaSeconds + SFXSegmentBoundaryEpsilonSeconds >= _segmentEndSeconds;
    }
}

- (NSInteger)segmentEndMilliseconds {
    @synchronized (self) {
        if (!isfinite(_segmentEndSeconds) || _segmentEndSeconds < 0) {
            return SFXNoSegmentEndMilliseconds;
        }
        return (NSInteger)llround(_segmentEndSeconds * 1000.0);
    }
}

- (BOOL)pausesAtSegmentEnd {
    @synchronized (self) {
        return _pausesAtSegmentEnd;
    }
}

- (void)clearAutoPauseBoundaryLocked {
    _segmentEndSeconds = -1;
    _pausesAtSegmentEnd = NO;
    _segmentEndReached = NO;
    atomic_store(&_segmentVideoBoundaryReached, false);
}

- (void)signalAutoPauseStateChange {
    [_packetQueueCondition lock];
    [_packetQueueCondition broadcast];
    [_packetQueueCondition unlock];
    [self signalPacingCondition];
}

- (BOOL)resolveLiveAutoPauseAuthorization {
    id<SFXNativePlaybackPlayerDelegate> delegate = nil;
    SFXNativePlaybackPlayer *owner = nil;
    NSInteger endMilliseconds = SFXNoSegmentEndMilliseconds;
    NSUInteger presentationGeneration = 0;

    @synchronized (self) {
        if (!_pausesAtSegmentEnd || !isfinite(_segmentEndSeconds) || _segmentEndSeconds < 0) {
            return NO;
        }
        delegate = _delegate;
        owner = _owner;
        endMilliseconds = (NSInteger)llround(_segmentEndSeconds * 1000.0);
        presentationGeneration = _presentationGeneration;
    }

    if (delegate == nil || owner == nil
        || ![delegate respondsToSelector:@selector(nativePlaybackPlayer:shouldPauseAtAutoStopBoundaryAtMilliseconds:presentationGeneration:)]
        || [delegate nativePlaybackPlayer:owner
            shouldPauseAtAutoStopBoundaryAtMilliseconds:endMilliseconds
            presentationGeneration:presentationGeneration]) {
        return YES;
    }

    BOOL cleared = NO;
    @synchronized (self) {
        if (_pausesAtSegmentEnd && !_segmentFinishNotified
            && _presentationGeneration == presentationGeneration
            && [self segmentEndMilliseconds] == endMilliseconds) {
            [self clearAutoPauseBoundaryLocked];
            cleared = YES;
        }
    }
    if (cleared) {
        [self signalAutoPauseStateChange];
    }
    return NO;
}

- (BOOL)updateAutoStopAtMilliseconds:(NSInteger)endMilliseconds {
    BOOL shouldArm = (endMilliseconds >= 0);
    double targetEndSeconds = shouldArm ? ((double)endMilliseconds / 1000.0) : -1.0;

    [_packetQueueCondition lock];
    BOOL sessionInactive = atomic_load(&_cancelled)
        || atomic_load(&_decodeLoopFinished)
        || atomic_load(&_segmentEnding)
        || atomic_load(&_finishingForAutomaticRecycle);
    BOOL hasPendingSeek = _seekRequestPending;
    BOOL pendingSeekArmed = NO;
    if (!sessionInactive && hasPendingSeek
        && !(isfinite(_pendingSeekSegmentEndSeconds) && _pendingSeekSegmentEndSeconds >= 0 && !_pendingSeekPausesAtSegmentEnd)) {
        pendingSeekArmed = shouldArm && (_pendingSeekSeconds + SFXSegmentBoundaryEpsilonSeconds < targetEndSeconds);
        _pendingSeekSegmentEndSeconds = pendingSeekArmed ? targetEndSeconds : -1;
        _pendingSeekPausesAtSegmentEnd = pendingSeekArmed;
    }
    [_packetQueueCondition unlock];
    if (sessionInactive) {
        return NO;
    }

    double liveSeconds = (shouldArm && !hasPendingSeek)
        ? [self masterClockMediaSecondsAtHostSeconds:CACurrentMediaTime() timelineEpoch:NULL fromLiveAudio:NULL]
        : NAN;

    BOOL didArm = NO;
    BOOL shouldSignal = NO;
    @synchronized (self) {
        if (isfinite(_segmentEndSeconds) && _segmentEndSeconds >= 0 && !_pausesAtSegmentEnd) {
            return NO;
        }

        BOOL canArm = shouldArm && (!hasPendingSeek || pendingSeekArmed);
        if (canArm && !hasPendingSeek) {
            if (_segmentFinishNotified) {
                return NO;
            }
            if (isfinite(liveSeconds) && liveSeconds + SFXSegmentBoundaryEpsilonSeconds >= targetEndSeconds) {
                canArm = NO;
            }
        }

        if (!canArm) {
            if (_segmentFinishNotified) {
                _segmentEndSeconds = -1;
                _pausesAtSegmentEnd = NO;
                return NO;
            }
            shouldSignal = _pausesAtSegmentEnd || (isfinite(_segmentEndSeconds) && _segmentEndSeconds >= 0);
            [self clearAutoPauseBoundaryLocked];
        } else {
            [self clearAutoPauseBoundaryLocked];
            _segmentEndSeconds = targetEndSeconds;
            _pausesAtSegmentEnd = YES;
            _segmentFinishNotified = NO;
            didArm = YES;
            shouldSignal = YES;
        }
    }

    if (shouldSignal) {
        [self signalAutoPauseStateChange];
    }
    return didArm;
}

- (BOOL)handleLiveAutoPauseAtMediaClock {
    [_packetQueueCondition lock];
    NSUInteger generation = _playbackGeneration;
    [_packetQueueCondition unlock];
    if (![self waitForAudioPrimeForGeneration:generation]) {
        return YES;
    }

    BOOL (^isInterrupted)(void) = ^{
        [_packetQueueCondition lock];
        BOOL interrupted = generation != _playbackGeneration
            || [self hasPendingSeekRequestLocked]
            || _audioOutputRecoveryRequested
            || atomic_load(&_cancelled)
            || atomic_load(&_segmentEnding)
            || atomic_load(&_finishingForAutomaticRecycle);
        [_packetQueueCondition unlock];
        return interrupted;
    };

    while (YES) {
        BOOL hasClock = NO;
        BOOL stillAutoPausing = NO;
        double segmentEndSeconds = -1.0;
        @synchronized (self) {
            stillAutoPausing = _pausesAtSegmentEnd && isfinite(_segmentEndSeconds) && _segmentEndSeconds >= 0;
            segmentEndSeconds = _segmentEndSeconds;
            hasClock = _playbackClockInitialized;
        }

        if (isInterrupted()) {
            return YES;
        }
        if (!stillAutoPausing) {
            return NO;
        }

        double waitSeconds = 0.05;
        if (!atomic_load(&_paused)) {
            if (!hasClock) {
                break;
            }
            double remaining = segmentEndSeconds - [self masterClockMediaSecondsAtHostSeconds:CACurrentMediaTime()
                                                                                timelineEpoch:NULL fromLiveAudio:NULL];
            if (!isfinite(remaining) || remaining <= SFXSegmentBoundaryEpsilonSeconds) {
                break;
            }
            waitSeconds = fmin(0.05, remaining / fmax((double)atomic_load(&_playbackRate), (double)SFXMinimumPlaybackRate));
        }

        [_pacingCondition lock];
        [_pacingCondition waitUntilDate:[NSDate dateWithTimeIntervalSinceNow:waitSeconds]];
        [_pacingCondition unlock];
    }

    [self resumeFromRebufferIfNeededAtHostSeconds:CACurrentMediaTime()];
    BOOL authorized = [self resolveLiveAutoPauseAuthorization];
    if (isInterrupted()) {
        return YES;
    }
    if (!authorized) {
        return NO;
    }

    @synchronized (self) {
        if (!_pausesAtSegmentEnd || !isfinite(_segmentEndSeconds) || _segmentEndSeconds < 0) {
            return NO;
        }
        atomic_store(&_segmentVideoBoundaryReached, true);
    }

    [self finishSegmentBoundaryIfReadySchedulingClockNotification:NO];
    if (_audioDecodeQueue != NULL) {
        dispatch_async(_audioDecodeQueue, ^{
            if (atomic_load(&_paused) || atomic_load(&_cancelled) || atomic_load(&_segmentEnding)) {
                [self setAudioPlayerRunning:NO];
            }
        });
    }
    return YES;
}

- (void)signalPacingCondition {
    [_pacingCondition lock];
    [_pacingCondition broadcast];
    [_pacingCondition unlock];
}

- (BOOL)segmentAudioBoundarySatisfiedLocked {
    return _pausesAtSegmentEnd
        || atomic_load(&_segmentAudioBoundaryReached)
        || _audioCodecContext == NULL
        || atomic_load(&_pauseAfterFirstFrame);
}

- (BOOL)segmentVideoBoundarySatisfiedLocked {
    return atomic_load(&_segmentVideoBoundaryReached) || _videoCodecContext == NULL;
}

- (BOOL)segmentAudioBoundaryReached {
    return atomic_load(&_segmentAudioBoundaryReached);
}

- (BOOL)segmentVideoBoundaryReached {
    return atomic_load(&_segmentVideoBoundaryReached);
}

- (BOOL)isSegmentBoundaryDrainInProgress {
    return atomic_load(&_segmentAudioBoundaryReached)
        || atomic_load(&_segmentVideoBoundaryReached);
}

- (void)markSegmentAudioBoundaryReached {
    if (![self hasActiveSegmentEnd]
        || self.pausesAtSegmentEnd
        || atomic_load(&_cancelled)) {
        return;
    }

    @synchronized (self) {
        if (_pausesAtSegmentEnd || atomic_load(&_segmentAudioBoundaryReached)) {
            return;
        }
        _segmentWaitingForAudioCompletion = YES;
        _segmentAudioPlaybackCompleted = NO;
        atomic_store(&_segmentAudioBoundaryReached, true);
    }

    [_packetQueueCondition lock];
    _audioPrimed = YES;
    BOOL hasOutstandingAudio = _outstandingAudioBufferCount > 0;
    [self clearAudioPacketQueueLocked];
    [_packetQueueCondition broadcast];
    [_packetQueueCondition unlock];

    if (!hasOutstandingAudio) {
        [self markSegmentAudioDrainCompleted];
        return;
    }
    [self finishSegmentBoundaryIfReadySchedulingClockNotification:NO];
}

- (void)markSegmentVideoBoundaryReached {
    if (![self hasActiveSegmentEnd]
        || self.pausesAtSegmentEnd
        || atomic_load(&_cancelled)) {
        return;
    }

    @synchronized (self) {
        if (_pausesAtSegmentEnd || atomic_load(&_segmentVideoBoundaryReached)) {
            return;
        }
        atomic_store(&_segmentVideoBoundaryReached, true);
    }

    [_packetQueueCondition lock];
    [_packetQueueCondition broadcast];
    [_packetQueueCondition unlock];
    [self finishSegmentBoundaryIfReadySchedulingClockNotification:YES];
}

- (void)markSegmentAudioDrainCompleted {
    @synchronized (self) {
        if (_segmentWaitingForAudioCompletion && !_segmentAudioPlaybackCompleted) {
            _segmentAudioDrainCount += 1;
        }
        _segmentAudioPlaybackCompleted = YES;
        _segmentWaitingForAudioCompletion = NO;
    }

    [_packetQueueCondition lock];
    [_packetQueueCondition broadcast];
    [_packetQueueCondition unlock];
    [self finishSegmentBoundaryIfReadySchedulingClockNotification:NO];
}

- (void)resetSegmentBoundaryState {
    @synchronized (self) {
        _segmentWaitingForAudioCompletion = NO;
        _segmentAudioPlaybackCompleted = NO;
        atomic_store(&_segmentAudioBoundaryReached, false);
        atomic_store(&_segmentVideoBoundaryReached, false);
    }

    [_packetQueueCondition lock];
    [_packetQueueCondition broadcast];
    [_packetQueueCondition unlock];
}

- (void)finishSegmentBoundaryIfReadySchedulingClockNotification:(BOOL)scheduleClockNotification {
    if (![self hasActiveSegmentEnd] || atomic_load(&_cancelled)) {
        return;
    }

    BOOL shouldNotify = NO;
    BOOL pausesAtSegmentEnd = NO;
    @synchronized (self) {
        if (_segmentEndReached || _segmentFinishNotified) {
            return;
        }
        if (![self segmentAudioBoundarySatisfiedLocked]
            || ![self segmentVideoBoundarySatisfiedLocked]
            || (_segmentWaitingForAudioCompletion && !_segmentAudioPlaybackCompleted)) {
            return;
        }

        pausesAtSegmentEnd = _pausesAtSegmentEnd;
        _segmentEndReached = YES;
        _currentTime = _segmentEndSeconds;
        shouldNotify = YES;
    }

    if (pausesAtSegmentEnd) {
        double now = CACurrentMediaTime();
        @synchronized (self) {
            _isPausedInsideLoop = YES;
            _frozenClockMediaSeconds = _segmentEndSeconds;
            _fallbackClockMediaSeconds = _segmentEndSeconds;
            _fallbackClockHostSeconds = now;
        }
        atomic_store(&_paused, true);
    } else {
        atomic_store(&_segmentEnding, true);
    }
    atomic_store(&_playing, false);
    [_packetQueueCondition lock];
    if (pausesAtSegmentEnd) {
        _readAheadSuspended = YES;
    }
    [_packetQueueCondition broadcast];
    [_packetQueueCondition unlock];
    [self signalPacingCondition];

    if (!shouldNotify) {
        return;
    }

    if (scheduleClockNotification) {
        [self notifySegmentFinishedAfterMediaClockDelay];
    } else {
        [self notifySegmentFinishedIfNeeded];
    }
}

- (void)waitForSegmentAudioDrainIfNeeded {
    if (![self hasActiveSegmentEnd] || self.pausesAtSegmentEnd) {
        return;
    }
    [_packetQueueCondition lock];
    while (!atomic_load(&_cancelled)
           && !atomic_load(&_finishingForAutomaticRecycle)) {
        BOOL shouldWait = NO;
        @synchronized (self) {
            shouldWait = ![self segmentAudioBoundarySatisfiedLocked]
                || (_segmentWaitingForAudioCompletion && !_segmentAudioPlaybackCompleted);
        }
        if (!shouldWait) {
            break;
        }
        [_packetQueueCondition wait];
    }
    [_packetQueueCondition unlock];
}

- (void)waitForNaturalAudioDrainIfNeeded {
    if (_audioCodecContext == NULL || [self hasActiveSegmentEnd]) {
        return;
    }

    [_packetQueueCondition lock];
    while (!atomic_load(&_cancelled)
           && !atomic_load(&_finishingForAutomaticRecycle)
           && _packetQueueEOF
           && (!atomic_load(&_audioInputEnded) || !_audioOutputDrained)) {
        [_packetQueueCondition wait];
    }
    [_packetQueueCondition unlock];
}

- (void)waitForSegmentFinishNotificationIfNeeded {
    if (![self hasActiveSegmentEnd]) {
        return;
    }

    [_packetQueueCondition lock];
    while (!atomic_load(&_cancelled)
           && !atomic_load(&_finishingForAutomaticRecycle)) {
        BOOL shouldWait = NO;
        @synchronized (self) {
            shouldWait = _segmentEndReached && !_segmentFinishNotified;
        }
        if (!shouldWait) {
            break;
        }
        [_packetQueueCondition wait];
    }
    [_packetQueueCondition unlock];
}

- (void)startAudioForDrainAfterVideoDecodeIfNeeded {
    if (_audioCodecContext == NULL
        || atomic_load(&_cancelled)
        || atomic_load(&_finishingForAutomaticRecycle)) {
        return;
    }

    [_packetQueueCondition lock];
    NSUInteger generation = _playbackGeneration;
    [_packetQueueCondition unlock];
    if (![self waitForAudioPrimeForGeneration:generation]) {
        return;
    }

    @synchronized (self) {
        if (!_playbackClockInitialized) {
            _playbackClockInitialized = YES;
            _fallbackClockMediaSeconds = _seekSeconds;
            _fallbackClockHostSeconds = CACurrentMediaTime();
        }
    }
    [self requestAudioPlaybackStartIfReadyForGeneration:generation];
}

- (void)notifySegmentFinishedAfterMediaClockDelay {
    double segmentEndSeconds = -1.0;
    BOOL hasClock = NO;
    @synchronized (self) {
        segmentEndSeconds = _segmentEndSeconds;
        hasClock = _playbackClockInitialized;
    }

    double delaySeconds = 0.0;
    if (hasClock && isfinite(segmentEndSeconds) && segmentEndSeconds >= 0.0) {
        double remaining = segmentEndSeconds - [self masterClockMediaSecondsAtHostSeconds:CACurrentMediaTime()
                                                                            timelineEpoch:NULL fromLiveAudio:NULL];
        if (isfinite(remaining) && remaining > 0.0) {
            delaySeconds = remaining / fmax((double)atomic_load(&_playbackRate), (double)SFXMinimumPlaybackRate);
        }
    }

    [_packetQueueCondition lock];
    NSUInteger generation = _playbackGeneration;
    [_packetQueueCondition unlock];
    int64_t delayNanoseconds = (int64_t)llround(delaySeconds * (double)NSEC_PER_SEC);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delayNanoseconds), dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        [_packetQueueCondition lock];
        BOOL generationIsCurrent = generation == _playbackGeneration && !_audioResetInProgress;
        [_packetQueueCondition unlock];
        if (!generationIsCurrent) {
            return;
        }
        [self notifySegmentFinishedIfNeeded];
    });
}

- (void)notifySegmentFinishedIfNeeded {
    if (atomic_load(&_cancelled) || ![self hasActiveSegmentEnd]) {
        return;
    }

    NSInteger endMilliseconds = SFXNoSegmentEndMilliseconds;
    double endSeconds = 0.0;
    double duration = 0.0;
    BOOL pausesAtSegmentEnd = NO;
    NSUInteger presentationGeneration = 0;
    @synchronized (self) {
        if (!_segmentEndReached || _segmentFinishNotified || !isfinite(_segmentEndSeconds) || _segmentEndSeconds < 0) {
            return;
        }
        _segmentFinishNotified = YES;
        _currentTime = _segmentEndSeconds;
        endSeconds = _segmentEndSeconds;
        duration = _duration;
        endMilliseconds = [self segmentEndMilliseconds];
        pausesAtSegmentEnd = _pausesAtSegmentEnd;
        presentationGeneration = _presentationGeneration;
        _segmentFinishNotificationCount += 1;
        _lastFinishedSegmentEndMilliseconds = endMilliseconds;
    }

    atomic_store(&_playing, false);
    atomic_store(&_paused, true);
    [_packetQueueCondition lock];
    [_packetQueueCondition broadcast];
    [_packetQueueCondition unlock];
    [self signalPacingCondition];

    id<SFXNativePlaybackPlayerDelegate> delegate = _delegate;
    SFXNativePlaybackPlayer *owner = _owner;
    if (delegate == nil || owner == nil) {
        return;
    }

    dispatch_async(dispatch_get_main_queue(), ^{
        if (![owner isCurrentPresentationForSession:self
                             presentationGeneration:presentationGeneration]) {
            return;
        }
        if (pausesAtSegmentEnd
            && [delegate respondsToSelector:@selector(nativePlaybackPlayer:didReachAutoStopBoundaryAtMilliseconds:)]) {
            [delegate nativePlaybackPlayer:owner didReachAutoStopBoundaryAtMilliseconds:endMilliseconds];
        } else if (!pausesAtSegmentEnd
                   && [delegate respondsToSelector:@selector(nativePlaybackPlayer:didFinishSegmentAtMilliseconds:)]) {
            [delegate nativePlaybackPlayer:owner didFinishSegmentAtMilliseconds:endMilliseconds];
        }
        if (![owner isCurrentPresentationForSession:self
                             presentationGeneration:presentationGeneration]) {
            return;
        }
        if ([delegate respondsToSelector:@selector(nativePlaybackPlayer:didUpdateTime:duration:playing:presentationGeneration:)]) {
            [delegate nativePlaybackPlayer:owner
                             didUpdateTime:endSeconds
                                  duration:duration
                                   playing:NO
                    presentationGeneration:presentationGeneration];
        } else {
            [delegate nativePlaybackPlayer:owner
                             didUpdateTime:endSeconds
                                  duration:duration
                                   playing:NO];
        }
    });
}

- (void)notifyPlaybackFinishedIfNeeded {
    if (atomic_load(&_cancelled)
        || atomic_load(&_finishingForAutomaticRecycle)
        || [self hasActiveSegmentEnd]) {
        atomic_store(&_playing, false);
        return;
    }

    double finalTime = 0.0;
    double duration = 0.0;
    NSUInteger presentationGeneration = 0;
    @synchronized (self) {
        if (_playbackFinishNotified) {
            return;
        }
        _playbackFinishNotified = YES;
        if (isfinite(_duration) && _duration > 0) {
            _currentTime = fmax(_currentTime, _duration);
        }
        finalTime = _currentTime;
        duration = _duration;
        presentationGeneration = _presentationGeneration;
    }
    atomic_store(&_playing, false);

    id<SFXNativePlaybackPlayerDelegate> delegate = _delegate;
    SFXNativePlaybackPlayer *owner = _owner;
    if (delegate == nil || owner == nil) {
        return;
    }

    dispatch_async(dispatch_get_main_queue(), ^{
        if (![owner isCurrentPresentationForSession:self
                             presentationGeneration:presentationGeneration]) {
            return;
        }
        if ([delegate respondsToSelector:@selector(nativePlaybackPlayerDidFinishPlayback:)]) {
            [delegate nativePlaybackPlayerDidFinishPlayback:owner];
        }
        if (![owner isCurrentPresentationForSession:self
                             presentationGeneration:presentationGeneration]) {
            return;
        }
        if ([delegate respondsToSelector:@selector(nativePlaybackPlayer:didUpdateTime:duration:playing:presentationGeneration:)]) {
            [delegate nativePlaybackPlayer:owner
                             didUpdateTime:finalTime
                                  duration:duration
                                   playing:NO
                    presentationGeneration:presentationGeneration];
        } else {
            [delegate nativePlaybackPlayer:owner
                             didUpdateTime:finalTime
                                  duration:duration
                                   playing:NO];
        }
    });
}

- (BOOL)prepareWithError:(NSError **)error {
    if (atomic_load(&_cancelled)) {
        if (error != NULL) {
            *error = SFXNativePlaybackError(10, @"Native playback session was cancelled before open.");
        }
        return NO;
    }
    if (_formatContext == NULL) {
        _formatContext = avformat_alloc_context();
        if (_formatContext != NULL) {
            _formatContext->interrupt_callback.callback = SFXFFmpegInterruptCallback;
            _formatContext->interrupt_callback.opaque = (__bridge void *)self;
        }
    }
    CFTimeInterval s3Start = CACurrentMediaTime();
    int result = SFXOpenMediaInput(&_formatContext, _path.UTF8String, _owner.httpHeaders);
    _perfAvformatOpenMs = (CACurrentMediaTime() - s3Start) * 1000.0;
    if (result < 0) {
        if (error != NULL) {
            *error = SFXNativePlaybackError(10, [NSString stringWithFormat:@"avformat_open_input failed: %@", SFXFFmpegErrorString(result)]);
        }
        return NO;
    }

    CFTimeInterval s4Start = CACurrentMediaTime();
    result = avformat_find_stream_info(_formatContext, NULL);
    _perfFindStreamInfoMs = (CACurrentMediaTime() - s4Start) * 1000.0;
    if (result < 0) {
        if (error != NULL) {
            *error = SFXNativePlaybackError(11, [NSString stringWithFormat:@"avformat_find_stream_info failed: %@", SFXFFmpegErrorString(result)]);
        }
        return NO;
    }

    _videoStreamIndex = SFXSelectPrimaryVideoStreamIndex(_formatContext);
    if (_videoStreamIndex < 0) {
        if (error != NULL) {
            *error = SFXNativePlaybackError(12, @"No video stream found.");
        }
        return NO;
    }

    _timelineOriginSeconds = SFXMediaTimelineOriginSeconds(_formatContext);
    double resolvedDuration = SFXResolveMediaDurationSeconds(
        _formatContext,
        _videoStreamIndex,
        _timelineOriginSeconds
    );
    if (isfinite(resolvedDuration) && resolvedDuration > 0) {
        @synchronized (self) {
            _duration = resolvedDuration;
        }
    }

    // Valid audio tracks are counted among streams with non-zero channels and
    // sample rate, in file order, matching Index metadata. If the requested or
    // initial audio track fails to initialize, fall back through remaining
    // valid tracks in order, or degrade to video-only playback if none can open.
    NSMutableArray<NSNumber *> *validAudioStreamIndices = [NSMutableArray array];
    for (unsigned int index = 0; index < _formatContext->nb_streams; index++) {
        AVStream *stream = _formatContext->streams[index];
        if (SFXIsAudioStreamValid(stream)) {
            [validAudioStreamIndices addObject:@((int)index)];
        }
    }

    CFTimeInterval s5Start = CACurrentMediaTime();
    if (![self prepareVideoWithError:error]) {
        return NO;
    }

    _audioStreamIndex = -1;
    NSInteger resolvedAudioTrackIndex = -1;
    if (validAudioStreamIndices.count > 0) {
        NSInteger preferredTrackIndex =
            (_requestedAudioTrackIndex >= 0 && _requestedAudioTrackIndex < (NSInteger)validAudioStreamIndices.count)
            ? _requestedAudioTrackIndex
            : 0;
        NSMutableArray<NSNumber *> *trialTrackIndices = [NSMutableArray arrayWithCapacity:validAudioStreamIndices.count];
        [trialTrackIndices addObject:@(preferredTrackIndex)];
        for (NSInteger candidateIndex = 0; candidateIndex < (NSInteger)validAudioStreamIndices.count; candidateIndex++) {
            if (candidateIndex != preferredTrackIndex) {
                [trialTrackIndices addObject:@(candidateIndex)];
            }
        }

        for (NSNumber *candidateNumber in trialTrackIndices) {
            NSInteger candidateTrackIndex = candidateNumber.integerValue;
            _audioStreamIndex = validAudioStreamIndices[(NSUInteger)candidateTrackIndex].intValue;
            NSError *audioError = nil;
            if ([self prepareAudioWithError:&audioError]) {
                resolvedAudioTrackIndex = candidateTrackIndex;
                break;
            }
            [self resetAudioDecoderAndOutputState];
            _audioStreamIndex = -1;
        }
    }
    @synchronized (self) {
        _audioTrackIndex = resolvedAudioTrackIndex;
    }
    _perfInitCodecAudioMs = (CACurrentMediaTime() - s5Start) * 1000.0;
    _audioPrimed = _audioCodecContext == NULL;
    _audioOutputDrained = _audioCodecContext == NULL;

    _packet = av_packet_alloc();
    _videoFrame = av_frame_alloc();
    _lastSkippedSeekVideoFrame = av_frame_alloc();
    if (_packet == NULL || _videoFrame == NULL || _lastSkippedSeekVideoFrame == NULL) {
        if (error != NULL) {
            *error = SFXNativePlaybackError(13, @"Could not allocate native playback packet or frame.");
        }
        return NO;
    }

    [_packetQueueCondition lock];
    if (_seekRequestPending) {
        _seekSeconds = _pendingSeekSeconds;
        _segmentEndSeconds = _pendingSeekSegmentEndSeconds;
        _pausesAtSegmentEnd = _pendingSeekPausesAtSegmentEnd;
        _presentationGeneration = _pendingSeekPresentationGeneration;
        _audioResetInProgress = NO;
        atomic_store(&_pauseAfterFirstFrame, _pendingSeekPauseAfterFirstFrame);
        atomic_store(&_didPauseAfterFirstFrame, false);
        @synchronized (self) {
            _currentTime = _seekSeconds;
        }
        _seekRequestPending = NO;
        _pendingSeekRebuildsAudioOutput = NO;
        _seekRequestSucceeded = YES;
        _seekRequestError = nil;
        _completedSeekRequestGeneration = _seekRequestGeneration;
        [_packetQueueCondition broadcast];
    }
    [_packetQueueCondition unlock];

    [self populateKeyframeStreamTimestamps];

    CFTimeInterval s6Start = CACurrentMediaTime();
    if (_seekSeconds > 0.001) {
        if (!SFXSeekToStartPosition(_formatContext, _videoStreamIndex, _seekSeconds, _timelineOriginSeconds, error)) {
            return NO;
        }
    }

    SFXFlushVideoCodecContext(_videoCodecContext, _videoFrame);
    if (_audioCodecContext != NULL) {
        avcodec_flush_buffers(_audioCodecContext);
    }
    [_packetQueueCondition lock];
    _seenVideoKeyframePacketSinceFlush = NO;
    _skippedNonKeyframePacketsSinceFlush = 0;
    _firstVideoFrameDecodedForSeek = (_videoCodecContext == NULL);
    _didDrainVideoDecoderAtEOF = NO;
    [_packetQueueCondition unlock];
    av_frame_unref(_lastSkippedSeekVideoFrame);
    @synchronized (self) {
        _lastPacedVideoMediaSeconds = NAN;
        _displayClockFloorSeconds = _seekSeconds;
    }
    _audioLastFrameEndSeconds = NAN;
    _audioScheduleTimelineEpoch = 0;
    _audioSeekFilterClearedForDiscontinuity = NO;
    _perfInitialSeekMs = (CACurrentMediaTime() - s6Start) * 1000.0;

    return YES;
}

- (void)populateKeyframeStreamTimestamps {
    @synchronized (self) {
        if (_keyframeStreamTimestamps != NULL) {
            free(_keyframeStreamTimestamps);
            _keyframeStreamTimestamps = NULL;
        }
        _keyframeStreamTimestampCount = 0;
        _videoStreamTimeBase = (AVRational){0, 1};
    }

    if (_formatContext == NULL
        || _videoStreamIndex < 0
        || _videoStreamIndex >= (int)_formatContext->nb_streams) {
        return;
    }

    if (_formatContext->iformat != NULL
        && (_formatContext->iformat->flags & AVFMT_TS_DISCONT) != 0) {
        return;
    }

    AVStream *videoStream = _formatContext->streams[_videoStreamIndex];
    if (videoStream == NULL || videoStream->time_base.num <= 0 || videoStream->time_base.den <= 0) {
        return;
    }
    AVRational streamTimeBase = videoStream->time_base;

    int entryCount = avformat_index_get_entries_count(videoStream);
    if (entryCount <= 0) {
        return;
    }

    int64_t *timestamps = calloc((size_t)entryCount, sizeof(int64_t));
    if (timestamps == NULL) {
        return;
    }

    NSUInteger count = 0;
    for (int index = 0; index < entryCount; index++) {
        const AVIndexEntry *entry = avformat_index_get_entry(videoStream, index);
        if (entry == NULL
            || (entry->flags & AVINDEX_KEYFRAME) == 0
            || entry->timestamp == AV_NOPTS_VALUE) {
            continue;
        }
        if (count > 0 && entry->timestamp <= timestamps[count - 1]) {
            continue;
        }
        timestamps[count] = entry->timestamp;
        count += 1;
    }

    double timeBaseSeconds = av_q2d(streamTimeBase);
    double firstKeyframeSeconds = (count > 0 && isfinite(timeBaseSeconds) && timeBaseSeconds > 0)
        ? ((double)timestamps[0] * timeBaseSeconds - _timelineOriginSeconds)
        : 0.0;
    double lastKeyframeSeconds = (count > 0 && isfinite(timeBaseSeconds) && timeBaseSeconds > 0)
        ? ((double)timestamps[count - 1] * timeBaseSeconds - _timelineOriginSeconds)
        : 0.0;
    double indexedSpanSeconds = lastKeyframeSeconds - fmax(0.0, firstKeyframeSeconds);
    double maxGapSeconds = fmax(0.0, firstKeyframeSeconds);
    if (count >= 2 && isfinite(timeBaseSeconds) && timeBaseSeconds > 0) {
        for (NSUInteger index = 1; index < count; index++) {
            double gapSeconds = (double)(timestamps[index] - timestamps[index - 1]) * timeBaseSeconds;
            if (gapSeconds > maxGapSeconds) {
                maxGapSeconds = gapSeconds;
            }
        }
    }
    if (isfinite(_duration) && _duration > lastKeyframeSeconds) {
        double tailGapSeconds = _duration - lastKeyframeSeconds;
        if (tailGapSeconds > maxGapSeconds) {
            maxGapSeconds = tailGapSeconds;
        }
    }
    BOOL hasExcessiveGap = (isfinite(_duration) && _duration > 30.0)
        && maxGapSeconds > fmax(30.0, _duration * 0.25);
    BOOL hasUsableKeyframeIndex = count >= 2
        && (_duration <= 4.0 || indexedSpanSeconds >= _duration * 0.5)
        && !hasExcessiveGap;
    if (!hasUsableKeyframeIndex) {
        free(timestamps);
        return;
    }

    @synchronized (self) {
        if (_keyframeStreamTimestamps != NULL) {
            free(_keyframeStreamTimestamps);
        }
        _videoStreamTimeBase = streamTimeBase;
        _keyframeStreamTimestamps = timestamps;
        _keyframeStreamTimestampCount = count;
    }
}

- (NSInteger)keyframeTimestampMillisecondsForTargetMilliseconds:(NSInteger)milliseconds {
    @synchronized (self) {
        if (_keyframeStreamTimestamps == NULL
            || _keyframeStreamTimestampCount == 0
            || _videoStreamTimeBase.num <= 0
            || _videoStreamTimeBase.den <= 0) {
            return -1;
        }

        double timeBaseSeconds = av_q2d(_videoStreamTimeBase);
        if (!isfinite(timeBaseSeconds) || timeBaseSeconds <= 0) {
            return -1;
        }

        double targetSeconds = fmax(0.0, (double)milliseconds / 1000.0);
        int64_t targetStreamTimestamp = (int64_t)llround((targetSeconds + _timelineOriginSeconds) / timeBaseSeconds);

        NSUInteger matchedIndex = 0;
        if (targetStreamTimestamp > _keyframeStreamTimestamps[0]) {
            NSUInteger low = 0;
            NSUInteger high = _keyframeStreamTimestampCount;
            while (low < high) {
                NSUInteger mid = low + (high - low) / 2;
                if (_keyframeStreamTimestamps[mid] <= targetStreamTimestamp) {
                    low = mid + 1;
                } else {
                    high = mid;
                }
            }
            matchedIndex = low > 0 ? (low - 1) : 0;
        }

        double keyframeSeconds = (double)_keyframeStreamTimestamps[matchedIndex] * timeBaseSeconds - _timelineOriginSeconds;
        if (!isfinite(keyframeSeconds)) {
            return -1;
        }
        return MAX(0, (NSInteger)llround(keyframeSeconds * 1000.0));
    }
}

- (BOOL)prepareVideoWithError:(NSError **)error {
    AVStream *videoStream = _videoStreamIndex >= 0 ? _formatContext->streams[_videoStreamIndex] : NULL;
    AVCodecParameters *parameters = videoStream != NULL ? videoStream->codecpar : NULL;
    const char *codecName = (parameters != NULL && parameters->codec_id != AV_CODEC_ID_NONE)
        ? avcodec_get_name(parameters->codec_id)
        : "unknown";

    NSString *settingName = (_decodeMode == SFXNativePlaybackDecodeModeSoftware)
        ? @"Software"
        : @"Hardware";

    BOOL prepared = NO;
    NSString *fallbackReason = nil;

    switch (_decodeMode) {
    case SFXNativePlaybackDecodeModeSoftware:
        prepared = [self prepareSoftwareVideoWithError:error];
        break;
    case SFXNativePlaybackDecodeModeHardware: {
        NSError *hardwareError = nil;
        if ([self prepareHardwareVideoWithError:&hardwareError]) {
            prepared = YES;
            break;
        }

        fallbackReason = hardwareError.localizedDescription ?: @"Hardware decode unavailable";
        NSLog(@"[Playback] Gate 2 (Runtime Fallback): %@", fallbackReason);
        [self resetVideoDecoderState];

        NSError *softwareError = nil;
        if ([self prepareSoftwareVideoWithError:&softwareError]) {
            prepared = YES;
            break;
        }

        if (error != NULL) {
            NSString *hardwareMessage = hardwareError.localizedDescription ?: @"unknown hardware decoder error";
            NSString *softwareMessage = softwareError.localizedDescription ?: @"unknown software decoder error";
            *error = SFXNativePlaybackError(
                27,
                [NSString stringWithFormat:
                    @"Video decoder failed. Hardware: %@ Software: %@",
                    hardwareMessage,
                    softwareMessage
                ]
            );
        }
        prepared = NO;
        break;
    }
    }

    if (prepared) {
        const char *decoderName = (_videoCodecContext != NULL && _videoCodecContext->codec != NULL)
            ? _videoCodecContext->codec->name
            : "unknown";
        NSString *activePipeline = _usingHardwareDecode
            ? [NSString stringWithFormat:@"Hardware (VideoToolbox, %s)", decoderName]
            : [NSString stringWithFormat:@"Software (%s)", decoderName];

        if (fallbackReason != nil) {
            NSLog(@"[Playback] Open: path=%@, codec=%s, setting=%@, active=%@, fallbackReason=%@",
                  _path, codecName, settingName, activePipeline, fallbackReason);
            SFXEmitDebugTelemetryLog(
                @"playback.hardware_decode.fallback",
                [NSString stringWithFormat:
                    @"stage=open_init video=\"%@\" codec=%s setting=%@ fallback_decoder=%s reason=\"%@\"",
                    _path.lastPathComponent ?: @"unknown",
                    codecName,
                    settingName,
                    decoderName,
                    fallbackReason
                ]
            );
        } else {
            NSLog(@"[Playback] Open: path=%@, codec=%s, setting=%@, active=%@",
                  _path, codecName, settingName, activePipeline);
        }
    } else {
        NSLog(@"[Playback] Open FAILED: path=%@, codec=%s, setting=%@, error=%@",
              _path, codecName, settingName, (error != NULL && *error != nil) ? [*error localizedDescription] : @"unknown");
    }

    return prepared;
}

- (void)resetVideoDecoderState {
    avcodec_free_context(&_videoCodecContext);
    av_buffer_unref(&_hardwareDeviceContext);
    SFXHardwarePixelFormat = AV_PIX_FMT_NONE;
    @synchronized (self) {
        _usingHardwareDecode = NO;
    }
}

- (BOOL)prepareHardwareVideoWithError:(NSError **)error {
    AVStream *videoStream = _formatContext->streams[_videoStreamIndex];
    AVCodecParameters *parameters = videoStream->codecpar;
    NSString *unsupportedReason = nil;
    if (!SFXIsHardwareDecodeSupportedForParameters(parameters, &unsupportedReason)) {
        if (error != NULL) {
            *error = SFXNativePlaybackError(
                20,
                unsupportedReason ?: [NSString stringWithFormat:
                    @"Hardware decode is not supported by current device for %@.",
                    [NSString stringWithUTF8String:avcodec_get_name(parameters->codec_id)]
                ]
            );
        }
        return NO;
    }

    const AVCodecHWConfig *hardwareConfig = NULL;
    const AVCodec *decoder = SFXFindVideoToolboxDecoder(parameters->codec_id, &hardwareConfig);
    if (decoder == NULL) {
        if (error != NULL) {
            *error = SFXNativePlaybackError(20, @"No FFmpeg video decoder found.");
        }
        return NO;
    }

    if (hardwareConfig == NULL) {
        if (error != NULL) {
            *error = SFXNativePlaybackError(
                21,
                [NSString stringWithFormat:
                    @"No VideoToolbox-capable FFmpeg video decoder found for %@.",
                    [NSString stringWithUTF8String:avcodec_get_name(parameters->codec_id)]
                ]
            );
        }
        return NO;
    }
    SFXHardwarePixelFormat = hardwareConfig->pix_fmt;

    int result = av_hwdevice_ctx_create(
        &_hardwareDeviceContext,
        AV_HWDEVICE_TYPE_VIDEOTOOLBOX,
        NULL,
        NULL,
        0
    );
    if (result < 0) {
        if (error != NULL) {
            *error = SFXNativePlaybackError(22, [NSString stringWithFormat:@"VideoToolbox device creation failed: %@", SFXFFmpegErrorString(result)]);
        }
        return NO;
    }

    _videoCodecContext = avcodec_alloc_context3(decoder);
    if (_videoCodecContext == NULL) {
        if (error != NULL) {
            *error = SFXNativePlaybackError(23, @"Could not allocate video decoder context.");
        }
        return NO;
    }

    result = avcodec_parameters_to_context(_videoCodecContext, parameters);
    if (result < 0) {
        if (error != NULL) {
            *error = SFXNativePlaybackError(24, [NSString stringWithFormat:@"Video codec parameter copy failed: %@", SFXFFmpegErrorString(result)]);
        }
        return NO;
    }

    _videoCodecContext->get_format = SFXChooseHardwareFormat;
    _videoCodecContext->hw_device_ctx = av_buffer_ref(_hardwareDeviceContext);
    if (_videoCodecContext->hw_device_ctx == NULL) {
        if (error != NULL) {
            *error = SFXNativePlaybackError(25, @"Could not attach VideoToolbox device context.");
        }
        return NO;
    }

    result = avcodec_open2(_videoCodecContext, decoder, NULL);
    if (result < 0) {
        if (error != NULL) {
            *error = SFXNativePlaybackError(26, [NSString stringWithFormat:@"Video decoder open failed: %@", SFXFFmpegErrorString(result)]);
        }
        return NO;
    }

    AVRational initialSAR = SFXVideoSampleAspectRatio(_formatContext, videoStream, _videoCodecContext, NULL);
    SFXVideoOrientation initialOrientation = SFXResolveVideoOrientation(videoStream, NULL);
    @synchronized (self) {
        _usingHardwareDecode = YES;
        _videoSampleAspectRatio = initialSAR;
        _videoOrientation = initialOrientation;
        _videoFrameWidth = _videoCodecContext->width;
        _videoFrameHeight = _videoCodecContext->height;
    }
    return YES;
}

- (BOOL)prepareSoftwareVideoWithError:(NSError **)error {
    AVStream *videoStream = _formatContext->streams[_videoStreamIndex];
    AVCodecParameters *parameters = videoStream->codecpar;
    const AVCodec *decoder = SFXFindSoftwareVideoDecoder(parameters->codec_id);
    if (decoder == NULL) {
        if (error != NULL) {
            *error = SFXNativePlaybackError(
                28,
                [NSString stringWithFormat:
                    @"No FFmpeg software video decoder found for %@.",
                    [NSString stringWithUTF8String:avcodec_get_name(parameters->codec_id)]
                ]
            );
        }
        return NO;
    }

    _videoCodecContext = avcodec_alloc_context3(decoder);
    if (_videoCodecContext == NULL) {
        if (error != NULL) {
            *error = SFXNativePlaybackError(23, @"Could not allocate video decoder context.");
        }
        return NO;
    }

    int result = avcodec_parameters_to_context(_videoCodecContext, parameters);
    if (result < 0) {
        if (error != NULL) {
            *error = SFXNativePlaybackError(24, [NSString stringWithFormat:@"Video codec parameter copy failed: %@", SFXFFmpegErrorString(result)]);
        }
        return NO;
    }

    _videoCodecContext->thread_count = 0;
    _videoCodecContext->thread_type = FF_THREAD_FRAME | FF_THREAD_SLICE;

    result = avcodec_open2(_videoCodecContext, decoder, NULL);
    if (result < 0) {
        if (error != NULL) {
            *error = SFXNativePlaybackError(26, [NSString stringWithFormat:@"Software video decoder open failed: %@", SFXFFmpegErrorString(result)]);
        }
        return NO;
    }

    AVRational initialSAR = SFXVideoSampleAspectRatio(_formatContext, videoStream, _videoCodecContext, NULL);
    SFXVideoOrientation initialOrientation = SFXResolveVideoOrientation(videoStream, NULL);
    @synchronized (self) {
        _usingHardwareDecode = NO;
        _videoSampleAspectRatio = initialSAR;
        _videoOrientation = initialOrientation;
        _videoFrameWidth = _videoCodecContext->width;
        _videoFrameHeight = _videoCodecContext->height;
    }
    SFXHardwarePixelFormat = AV_PIX_FMT_NONE;
    return YES;
}

- (void)resetAudioDecoderAndOutputState {
    if (_audioDecodeQueue != NULL) {
        dispatch_sync(_audioDecodeQueue, ^{
            [self teardownAudioOutput];
        });
    }
    swr_free(&_resampler);
    av_channel_layout_uninit(&_outputLayout);
    av_frame_free(&_convertedAudioFrame);
    av_frame_free(&_audioFrame);
    avcodec_free_context(&_audioCodecContext);
    _audioOutputChannels = 0;
    _audioOutputSampleRate = 0;
}

- (BOOL)prepareAudioWithError:(NSError **)error {
    AVStream *audioStream = _formatContext->streams[_audioStreamIndex];
    AVCodecParameters *parameters = audioStream->codecpar;
    const AVCodec *decoder = avcodec_find_decoder(parameters->codec_id);
    if (decoder == NULL) {
        if (error != NULL) {
            *error = SFXNativePlaybackError(30, @"No FFmpeg audio decoder found.");
        }
        return NO;
    }

    _audioCodecContext = avcodec_alloc_context3(decoder);
    _audioFrame = av_frame_alloc();
    _convertedAudioFrame = av_frame_alloc();
    if (_audioCodecContext == NULL || _audioFrame == NULL || _convertedAudioFrame == NULL) {
        if (error != NULL) {
            *error = SFXNativePlaybackError(31, @"Could not allocate audio decoder context.");
        }
        return NO;
    }

    int result = avcodec_parameters_to_context(_audioCodecContext, parameters);
    if (result < 0) {
        if (error != NULL) {
            *error = SFXNativePlaybackError(32, [NSString stringWithFormat:@"Audio codec parameter copy failed: %@", SFXFFmpegErrorString(result)]);
        }
        return NO;
    }

    result = avcodec_open2(_audioCodecContext, decoder, NULL);
    if (result < 0) {
        if (error != NULL) {
            *error = SFXNativePlaybackError(33, [NSString stringWithFormat:@"Audio decoder open failed: %@", SFXFFmpegErrorString(result)]);
        }
        return NO;
    }

    SFXEnsureValidChannelLayout(&_audioCodecContext->ch_layout, parameters->ch_layout.nb_channels);
    int inputChannels = _audioCodecContext->ch_layout.nb_channels;
    _audioOutputChannels = SFXOutputChannelCount(inputChannels);
    _audioOutputSampleRate = _audioCodecContext->sample_rate > 0 ? _audioCodecContext->sample_rate : 48000;
    if (_audioOutputChannels <= 0) {
        if (error != NULL) {
            *error = SFXNativePlaybackError(34, @"Could not determine native audio output channel count.");
        }
        return NO;
    }
    av_channel_layout_default(&_outputLayout, _audioOutputChannels);

    __block BOOL audioOutputReady = NO;
    __block NSError *audioOutputError = nil;
    dispatch_sync(_audioDecodeQueue, ^{
        audioOutputReady = [self prepareAudioOutputWithError:&audioOutputError];
    });
    if (!audioOutputReady) {
        if (error != NULL) {
            *error = audioOutputError;
        }
        return NO;
    }
    return YES;
}

- (BOOL)prepareAudioOutputWithError:(NSError **)error {
    [self teardownAudioOutput];

    AVAudioEngine *engine = [[AVAudioEngine alloc] init];
    AVAudioPlayerNode *player = [[AVAudioPlayerNode alloc] init];
    AVAudioUnitTimePitch *timePitch = [[AVAudioUnitTimePitch alloc] init];
    player.volume = _volume;
    float initialRate = atomic_load(&_playbackRate);
    timePitch.rate = initialRate;
    timePitch.bypass = fabsf(initialRate - 1.0f) < 0.0005f;
    AVAudioFormat *format = [[AVAudioFormat alloc]
        initStandardFormatWithSampleRate:(double)_audioOutputSampleRate
        channels:(AVAudioChannelCount)_audioOutputChannels
    ];

    if (engine == nil || player == nil || timePitch == nil || format == nil) {
        if (error != NULL) {
            *error = SFXNativePlaybackError(35, @"Could not create AVAudioEngine output objects.");
        }
        return NO;
    }

    [engine attachNode:player];
    [engine attachNode:timePitch];
    [engine connect:player to:timePitch format:format];
    [engine connect:timePitch to:engine.mainMixerNode format:format];
    BOOL muteTerminalHardwareMixer = SFXIsRunningInUnitTestProcess();
    if (muteTerminalHardwareMixer) {
        // Failsafe for unit-test processes: silence terminal hardware mixer
        // output while leaving decoding, scheduling, rate, and logical volume intact.
        engine.mainMixerNode.outputVolume = 0.0f;
    }

    NSError *audioError = nil;
    if (![engine startAndReturnError:&audioError]) {
        if (error != NULL) {
            *error = SFXNativePlaybackError(
                36,
                [NSString stringWithFormat:@"AVAudioEngine start failed: %@", audioError.localizedDescription]
            );
        }
        [player stop];
        [timePitch reset];
        [engine stop];
        return NO;
    }
    if (muteTerminalHardwareMixer) {
        engine.mainMixerNode.outputVolume = 0.0f;
    }
    atomic_store(&_audioMainMixerOutputVolume, engine.mainMixerNode.outputVolume);

    [_audioClockLock lock];
    _audioEngine = engine;
    _audioPlayer = player;
    _audioTimePitch = timePitch;
    _audioFormat = format;
    [self clearScheduledAudioSegmentsLocked];
    _audioNextScheduleNodeSample = 0;
    _lastObservedAudioPlayerSampleTime = -1;
    _lastObservedAudioSampleChangeHostSeconds = 0.0;
    _audioNodeActive = !atomic_load(&_cancelled);
    [_audioClockLock unlock];

    __weak typeof(self) weakSelf = self;
    _audioEngineConfigurationObserver = [[NSNotificationCenter defaultCenter]
        addObserverForName:AVAudioEngineConfigurationChangeNotification
                    object:engine
                     queue:nil
                usingBlock:^(NSNotification *notification) {
        (void)notification;
        [weakSelf requestAudioOutputRecovery];
    }];

    return YES;
}

- (void)stopAudioNodesAndClearQueue:(BOOL)teardown {
    AVAudioPlayerNode *player = nil;
    AVAudioUnitTimePitch *timePitch = nil;
    AVAudioEngine *engine = nil;
    [_audioClockLock lock];
    _audioNodeActive = NO;
    player = _audioPlayer;
    timePitch = _audioTimePitch;
    if (teardown) {
        engine = _audioEngine;
        _audioPlayer = nil;
        _audioTimePitch = nil;
        _audioEngine = nil;
        _audioFormat = nil;
    }
    [self clearScheduledAudioSegmentsLocked];
    _audioNextScheduleNodeSample = 0;
    _lastObservedAudioPlayerSampleTime = -1;
    _lastObservedAudioSampleChangeHostSeconds = 0.0;
    [_audioClockLock unlock];

    [player stop];
    [timePitch reset];
    if (teardown) {
        [engine stop];
        atomic_store(&_audioMainMixerOutputVolume, -1.0f);
    }
}

- (void)teardownAudioOutput {
    if (_audioEngineConfigurationObserver != nil) {
        [[NSNotificationCenter defaultCenter] removeObserver:_audioEngineConfigurationObserver];
        _audioEngineConfigurationObserver = nil;
    }
    _pendingCoalescedAudioBuffer = nil;
    _pendingCoalescedAudioStartMediaSeconds = NAN;
    _pendingCoalescedAudioEndMediaSeconds = NAN;
    [self stopAudioNodesAndClearQueue:YES];
}

- (void)requestAudioOutputRecovery {
    [_audioClockLock lock];
    _audioNodeActive = NO;
    [_audioClockLock unlock];

    BOOL shouldRequestRecovery = NO;
    [_packetQueueCondition lock];
    if (!_audioOutputRecoveryRequested
        && !atomic_load(&_cancelled)
        && !atomic_load(&_segmentEnding)
        && !atomic_load(&_decodeLoopFinished)) {
        _audioOutputRecoveryRequested = YES;
        _audioResetInProgress = YES;
        _audioDrainScheduled = NO;
        _playbackGeneration += 1;
        shouldRequestRecovery = YES;
        [_packetQueueCondition broadcast];
    }
    [_packetQueueCondition unlock];
    if (shouldRequestRecovery) {
        [self signalPacingCondition];
    }

    if (!shouldRequestRecovery) {
        return;
    }

    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        typeof(self) strongSelf = weakSelf;
        if (strongSelf == nil) {
            return;
        }
        SFXNativePlaybackPlayer *owner = strongSelf->_owner;
        if (owner != nil) {
            [owner requestAudioOutputRecoveryForSession:strongSelf];
        }
    });
}

- (void)configurePerfOpenStart:(CFTimeInterval)openStart stopPrevMs:(double)stopPrevMs {
    _perfOpenStartHostSeconds = openStart;
    _perfStopPrevMs = stopPrevMs;
}

- (void)start {
    BOOL deferPrepareToDecodeQueue = (_formatContext == NULL);
    if (!deferPrepareToDecodeQueue) {
        _perfStartHostSeconds = CACurrentMediaTime();
        double totalPrepareMs = _perfOpenStartHostSeconds > 0
            ? (_perfStartHostSeconds - _perfOpenStartHostSeconds) * 1000.0
            : (_perfStopPrevMs + _perfAvformatOpenMs + _perfFindStreamInfoMs + _perfInitCodecAudioMs + _perfInitialSeekMs);
        NSLog(@"[PlaybackPerf] OPEN_PREPARE gen=%lu startMs=%ld totalPrepare=%.1fms | S2_stopPrev=%.1fms S3_avformatOpen=%.1fms S4_findStreamInfo=%.1fms S5_initCodecAudio=%.1fms S6_initialSeek=%.1fms hwDecode=%d",
              (unsigned long)_presentationGeneration,
              (long)llround(_seekSeconds * 1000.0),
              totalPrepareMs,
              _perfStopPrevMs,
              _perfAvformatOpenMs,
              _perfFindStreamInfoMs,
              _perfInitCodecAudioMs,
              _perfInitialSeekMs,
              self.usingHardwareDecode ? 1 : 0);
        SFXEmitDebugTelemetryLog(
            @"playback.diagnostics.open_prepare",
            [NSString stringWithFormat:
                @"path=\"%@\" start_ms=%ld total_prepare_ms=%.1f stop_prev_ms=%.1f avformat_open_ms=%.1f find_stream_info_ms=%.1f init_codec_audio_ms=%.1f initial_seek_ms=%.1f hw_decode=%d slow_open=%@",
                _path.lastPathComponent ?: @"unknown",
                (long)llround(_seekSeconds * 1000.0),
                totalPrepareMs,
                _perfStopPrevMs,
                _perfAvformatOpenMs,
                _perfFindStreamInfoMs,
                _perfInitCodecAudioMs,
                _perfInitialSeekMs,
                self.usingHardwareDecode ? 1 : 0,
                totalPrepareMs >= 250.0 ? @"true" : @"false"
            ]
        );
    }
    [self startStarvationWatchdog];
    dispatch_async(_decodeQueue, ^{
        @autoreleasepool {
            if (deferPrepareToDecodeQueue) {
                NSError *prepareError = nil;
                if (![self prepareWithError:&prepareError]) {
                    atomic_store(&_decodeLoopFinished, true);
                    [_packetQueueCondition lock];
                    [_packetQueueCondition broadcast];
                    [_packetQueueCondition unlock];
                    [self teardown];
                    if (!atomic_load(&_cancelled)) {
                        SFXNativePlaybackPlayer *owner = _owner;
                        [owner session:self
                            didFailToOpenWithError:prepareError
                            presentationGeneration:_presentationGeneration];
                    }
                    return;
                }
                _perfStartHostSeconds = CACurrentMediaTime();
                double totalPrepareMs = _perfOpenStartHostSeconds > 0
                    ? (_perfStartHostSeconds - _perfOpenStartHostSeconds) * 1000.0
                    : (_perfStopPrevMs + _perfAvformatOpenMs + _perfFindStreamInfoMs + _perfInitCodecAudioMs + _perfInitialSeekMs);
                NSLog(@"[PlaybackPerf] OPEN_PREPARE gen=%lu startMs=%ld totalPrepare=%.1fms | S2_stopPrev=%.1fms S3_avformatOpen=%.1fms S4_findStreamInfo=%.1fms S5_initCodecAudio=%.1fms S6_initialSeek=%.1fms hwDecode=%d",
                      (unsigned long)_presentationGeneration,
                      (long)llround(_seekSeconds * 1000.0),
                      totalPrepareMs,
                      _perfStopPrevMs,
                      _perfAvformatOpenMs,
                      _perfFindStreamInfoMs,
                      _perfInitCodecAudioMs,
                      _perfInitialSeekMs,
                      self.usingHardwareDecode ? 1 : 0);
                SFXEmitDebugTelemetryLog(
                    @"playback.diagnostics.open_prepare",
                    [NSString stringWithFormat:
                        @"path=\"%@\" start_ms=%ld total_prepare_ms=%.1f stop_prev_ms=%.1f avformat_open_ms=%.1f find_stream_info_ms=%.1f init_codec_audio_ms=%.1f initial_seek_ms=%.1f hw_decode=%d slow_open=%@",
                        _path.lastPathComponent ?: @"unknown",
                        (long)llround(_seekSeconds * 1000.0),
                        totalPrepareMs,
                        _perfStopPrevMs,
                        _perfAvformatOpenMs,
                        _perfFindStreamInfoMs,
                        _perfInitCodecAudioMs,
                        _perfInitialSeekMs,
                        self.usingHardwareDecode ? 1 : 0,
                        totalPrepareMs >= 250.0 ? @"true" : @"false"
                    ]
                );
            }
            [self decodeLoop];
            [self startAudioForDrainAfterVideoDecodeIfNeeded];
            [self waitForSegmentAudioDrainIfNeeded];
            [self waitForNaturalAudioDrainIfNeeded];
            [self notifyPlaybackFinishedIfNeeded];
            [self waitForSegmentFinishNotificationIfNeeded];
            [self teardown];
        }
    });
}

- (BOOL)isCancelledForIOInterrupt {
    return atomic_load(&_cancelled);
}

- (void)cancelAsync {
    [self emitDebugHeartbeatWithReason:@"stop"];
    atomic_store(&_cancelled, true);
    atomic_store(&_paused, false);
    [_audioClockLock lock];
    _audioNodeActive = NO;
    [_audioClockLock unlock];
    if (_audioDecodeQueue != NULL) {
        dispatch_async(_audioDecodeQueue, ^{
            [self stopAudioNodesAndClearQueue:NO];
        });
    }
    [_packetQueueCondition lock];
    [_packetQueueCondition broadcast];
    [_packetQueueCondition unlock];
    [self clearPreparedFirstFrameSubmission];
    [self signalPacingCondition];
}

- (void)stopAndWait {
    [self emitDebugHeartbeatWithReason:@"stop"];
    [self cancelAsync];

    if (_decodeQueue != NULL) {
        dispatch_sync(_decodeQueue, ^{});
    }
}

- (BOOL)seekToMilliseconds:(NSInteger)milliseconds
           endMilliseconds:(NSInteger)endMilliseconds
	       pausesAtSegmentEnd:(BOOL)pausesAtSegmentEnd
	 presentationGeneration:(NSUInteger)presentationGeneration
		      pauseAfterFirstFrame:(BOOL)pauseAfterFirstFrame
		                     error:(NSError **)error {
	return [self requestSeekToMilliseconds:milliseconds
	                         endMilliseconds:endMilliseconds
	                     pausesAtSegmentEnd:pausesAtSegmentEnd
	                presentationGeneration:presentationGeneration
	                    pauseAfterFirstFrame:pauseAfterFirstFrame
	                 rebuildsAudioOutput:NO
	                                    error:error];
}

- (BOOL)requestSeekToMilliseconds:(NSInteger)milliseconds
                  endMilliseconds:(NSInteger)endMilliseconds
	              pausesAtSegmentEnd:(BOOL)pausesAtSegmentEnd
	         presentationGeneration:(NSUInteger)presentationGeneration
	             pauseAfterFirstFrame:(BOOL)pauseAfterFirstFrame
	          rebuildsAudioOutput:(BOOL)rebuildsAudioOutput
	                            error:(NSError **)error {
	    double seekSeconds = MAX(0, (double)milliseconds / 1000.0);
	    NSInteger safeEndMilliseconds = SFXSanitizedSegmentEndMilliseconds(milliseconds, endMilliseconds);
	    double segmentEndSeconds = safeEndMilliseconds >= 0 ? (double)safeEndMilliseconds / 1000.0 : -1;
    BOOL isAsyncSeek = !rebuildsAudioOutput;

    [_packetQueueCondition lock];
    if (!isAsyncSeek) {
        while ((_seekRequestPending || _seekRequestInProgress)
               && !atomic_load(&_cancelled)
               && !atomic_load(&_decodeLoopFinished)) {
            [_packetQueueCondition wait];
        }
    }

    if (atomic_load(&_cancelled) || atomic_load(&_decodeLoopFinished)) {
        [_packetQueueCondition unlock];
        if (error != NULL) {
            *error = SFXNativePlaybackError(41, @"Native playback session is not active for seek.");
        }
        return NO;
    }

    NSUInteger generation = _seekRequestGeneration + 1;
	    _seekRequestGeneration = generation;
	    _pendingSeekSeconds = seekSeconds;
	    _pendingSeekSegmentEndSeconds = segmentEndSeconds;
	    _pendingSeekPausesAtSegmentEnd = pausesAtSegmentEnd && safeEndMilliseconds >= 0;
	    _pendingSeekPresentationGeneration = presentationGeneration;
	    _pendingSeekPauseAfterFirstFrame = pauseAfterFirstFrame;
	    _pendingSeekRebuildsAudioOutput = rebuildsAudioOutput || _pendingSeekRebuildsAudioOutput || _audioOutputRecoveryRequested;
	    _audioOutputRecoveryRequested = NO;
    if (isAsyncSeek) {
        _presentationGeneration = presentationGeneration;
        _audioResetInProgress = YES;
        _readAheadSuspended = NO;
        atomic_store(&_pauseAfterFirstFrame, pauseAfterFirstFrame);
        atomic_store(&_didPauseAfterFirstFrame, false);
        atomic_store(&_segmentEnding, false);
        atomic_store(&_paused, false);
        atomic_store(&_playing, !pauseAfterFirstFrame);
    }
    _seekRequestPending = YES;
    _seekRequestSucceeded = NO;
    _seekRequestError = nil;
    [_packetQueueCondition broadcast];
    [self signalPacingCondition];

    if (isAsyncSeek) {
        [_packetQueueCondition unlock];
        @synchronized (self) {
            _seekSeconds = seekSeconds;
            _alignPreTargetSeekFrames = (seekSeconds > 0);
            _segmentEndSeconds = segmentEndSeconds;
            _pausesAtSegmentEnd = pausesAtSegmentEnd && segmentEndSeconds >= 0;
            _segmentEndReached = NO;
            _segmentFinishNotified = NO;
            _currentTime = seekSeconds;
            _displayClockFloorSeconds = seekSeconds;
            _isPausedInsideLoop = NO;
            _frozenClockMediaSeconds = NAN;
        }
        return YES;
    }

    while (_completedSeekRequestGeneration < generation
           && !atomic_load(&_cancelled)
           && !atomic_load(&_decodeLoopFinished)) {
        [_packetQueueCondition wait];
    }

    BOOL succeeded = _completedSeekRequestGeneration >= generation && _seekRequestSucceeded;
    NSError *seekError = _seekRequestError;
    [_packetQueueCondition unlock];

    if (!succeeded && error != NULL) {
        *error = seekError ?: SFXNativePlaybackError(41, @"Native playback in-session seek did not complete.");
    }
    return succeeded;
}

- (BOOL)recoverAudioOutputWithError:(NSError **)error {
    NSInteger currentMilliseconds = MAX(0, (NSInteger)llround(self.currentTime * 1000.0));
    NSInteger endMilliseconds = self.segmentEndMilliseconds;
    BOOL pausesAtSegmentEnd = self.pausesAtSegmentEnd;
    BOOL pauseAfterFirstFrame = self.isPaused;

    return [self requestSeekToMilliseconds:currentMilliseconds
                           endMilliseconds:endMilliseconds
                       pausesAtSegmentEnd:pausesAtSegmentEnd
                  presentationGeneration:self.presentationGeneration
                      pauseAfterFirstFrame:pauseAfterFirstFrame
                   rebuildsAudioOutput:YES
                                      error:error];
}

- (void)setPaused:(BOOL)paused {
    if (!paused && atomic_load(&_decodeLoopFinished)) {
        return;
    }
    if (!paused) {
        [_packetQueueCondition lock];
        _pendingSeekPauseAfterFirstFrame = NO;
        [_packetQueueCondition unlock];
        atomic_store(&_pauseAfterFirstFrame, false);
        atomic_store(&_didPauseAfterFirstFrame, true);
    }

    double now = CACurrentMediaTime();
    double snapshotBeforePause = (paused && !atomic_load(&_paused)) ? self.currentTime : NAN;

    BOOL wasPaused = atomic_exchange(&_paused, paused);
    atomic_store(&_playing, !paused);

    if (wasPaused != paused) {
        @synchronized (self) {
            if (paused) {
                double frozen = isfinite(snapshotBeforePause) ? fmax(0.0, snapshotBeforePause) : _currentTime;
                _isPausedInsideLoop = YES;
                _frozenClockMediaSeconds = frozen;
                _fallbackClockMediaSeconds = frozen;
                _fallbackClockHostSeconds = now;
                _currentTime = frozen;
            } else {
                double resumed = isfinite(_frozenClockMediaSeconds) ? _frozenClockMediaSeconds : _currentTime;
                _isPausedInsideLoop = NO;
                _frozenClockMediaSeconds = NAN;
                if (_playbackClockInitialized && isfinite(resumed)) {
                    _fallbackClockMediaSeconds = resumed;
                    _fallbackClockHostSeconds = now;
                }
            }
        }
        if (!paused) {
            [_audioClockLock lock];
            _lastObservedAudioPlayerSampleTime = -1;
            _lastObservedAudioSampleChangeHostSeconds = now;
            [_audioClockLock unlock];
        }
    }

    dispatch_async(_audioDecodeQueue, ^{
        if (paused) {
            if (atomic_load(&_paused)) {
                [self setAudioPlayerRunning:NO];
            }
            return;
        }

        BOOL shouldPlayAudio = NO;
        @synchronized (self) {
            shouldPlayAudio = atomic_load(&_audioPlayerStarted) && !_isRebuffering;
        }
        if (shouldPlayAudio
            && !atomic_load(&_paused)
            && !atomic_load(&_cancelled)
            && !atomic_load(&_segmentEnding)) {
            [self setAudioPlayerRunning:YES];
        }
    });

    [_packetQueueCondition lock];
    if (!paused) {
        _pendingSeekPauseAfterFirstFrame = NO;
    }
    [_packetQueueCondition broadcast];
    NSUInteger generation = _playbackGeneration;
    [_packetQueueCondition unlock];
    [self signalPacingCondition];

    if (!paused) {
        [self requestAudioPlaybackStartIfReadyForGeneration:generation];
    }

    if (wasPaused != paused) {
        if (paused) {
            [self emitDebugHeartbeatWithReason:@"pause"];
        } else {
            @synchronized (self) {
                _telemetryLastHeartbeatHostSeconds = CACurrentMediaTime();
            }
        }
    }

    [self notifyTimeIfNeeded:YES];
}

- (void)setReadAheadSuspended:(BOOL)suspended {
    [_packetQueueCondition lock];
    _readAheadSuspended = suspended;
    [_packetQueueCondition broadcast];
    [_packetQueueCondition unlock];
    if (!suspended) {
        [self requestAudioDrain];
    }
}

- (void)setVolume:(float)volume {
    _volume = volume;
    dispatch_async(_audioDecodeQueue, ^{
        [_audioClockLock lock];
        if (_audioNodeActive) {
            _audioPlayer.volume = volume;
            if (_audioEngine != nil) {
                if (SFXIsRunningInUnitTestProcess()) {
                    _audioEngine.mainMixerNode.outputVolume = 0.0f;
                }
                atomic_store(&_audioMainMixerOutputVolume, _audioEngine.mainMixerNode.outputVolume);
            }
        }
        [_audioClockLock unlock];
    });
}

- (void)setPlaybackRate:(float)playbackRate {
    float clampedRate = SFXClampedPlaybackRate(playbackRate);
    double hostSeconds = CACurrentMediaTime();
    double currentMedia = [self masterClockMediaSecondsAtHostSeconds:hostSeconds
                                                       timelineEpoch:NULL
                                                       fromLiveAudio:NULL];

    @synchronized (self) {
        if (_playbackClockInitialized
            && !atomic_load(&_paused)
            && !_isPausedInsideLoop
            && !_isRebuffering
            && isfinite(currentMedia)) {
            _fallbackClockMediaSeconds = currentMedia;
            _fallbackClockHostSeconds = hostSeconds;
        }
        atomic_store(&_playbackRate, clampedRate);
    }

    dispatch_async(_audioDecodeQueue, ^{
        [_audioClockLock lock];
        if (_audioNodeActive && _audioTimePitch != nil) {
            _audioTimePitch.rate = clampedRate;
            _audioTimePitch.bypass = fabsf(clampedRate - 1.0f) < 0.0005f;
        }
        [_audioClockLock unlock];
    });
    [self signalPacingCondition];
    [self requestAudioDrain];
}

- (void)setAudioPlayerRunning:(BOOL)running {
    [_audioClockLock lock];
    if (_audioNodeActive) {
        if (running) {
            _lastObservedAudioPlayerSampleTime = -1;
            _lastObservedAudioSampleChangeHostSeconds = CACurrentMediaTime();
            [_audioPlayer play];
        } else {
            [_audioPlayer pause];
        }
    }
    [_audioClockLock unlock];
}

- (void)clearScheduledAudioSegmentsLocked {
    SFXAudioScheduledSegment *node = _audioScheduledSegmentHead;
    while (node != NULL) {
        SFXAudioScheduledSegment *next = node->next;
        free(node);
        node = next;
    }
    _audioScheduledSegmentHead = NULL;
    _audioScheduledSegmentTail = NULL;
}

- (BOOL)hasScheduledAudioSegmentAtOrAfterEpoch:(uint64_t)timelineEpoch {
    [_audioClockLock lock];
    BOOL found = _audioScheduledSegmentTail != NULL && _audioScheduledSegmentTail->timelineEpoch >= timelineEpoch;
    [_audioClockLock unlock];
    return found;
}

- (double)masterClockMediaSecondsAtHostSeconds:(double)hostSeconds
                                 timelineEpoch:(uint64_t *)timelineEpochOut
                                 fromLiveAudio:(BOOL *)fromLiveAudioOut {
    if (fromLiveAudioOut != NULL) *fromLiveAudioOut = NO;
    BOOL pausedOrRebuffering = atomic_load(&_paused);
    double frozen = NAN, fallbackMedia = NAN, fallbackHost = 0.0, storedTime = 0.0;
    BOOL clockInit = NO;
    @synchronized (self) {
        pausedOrRebuffering = pausedOrRebuffering || _isPausedInsideLoop || _isRebuffering;
        frozen = _frozenClockMediaSeconds;
        clockInit = _playbackClockInitialized;
        fallbackMedia = _fallbackClockMediaSeconds;
        fallbackHost = _fallbackClockHostSeconds;
        storedTime = _currentTime;
        if (timelineEpochOut != NULL) *timelineEpochOut = _videoTimelineEpoch;
    }
    if (pausedOrRebuffering) {
        return isfinite(frozen) ? frozen : storedTime;
    }

    double rate = fmax((double)atomic_load(&_playbackRate), (double)SFXMinimumPlaybackRate);
    double liveMedia = NAN;
    uint64_t liveEpoch = 0;

    if (_audioCodecContext != NULL) {
        [_audioClockLock lock];
        AVAudioTime *lastRender = (_audioNodeActive && _audioPlayer != nil && _audioEngine != nil
            && _audioEngine.isRunning && _audioPlayer.isPlaying && _audioScheduledSegmentHead != NULL)
            ? _audioPlayer.lastRenderTime : nil;
        AVAudioTime *playerTime = (lastRender != nil && lastRender.sampleTimeValid)
            ? [_audioPlayer playerTimeForNodeTime:lastRender] : nil;

        if (playerTime != nil && playerTime.sampleTimeValid
            && isfinite(playerTime.sampleRate) && playerTime.sampleRate > 0.0 && playerTime.sampleTime >= 0) {
            AVAudioFramePosition sampleTime = playerTime.sampleTime;
            BOOL renderAdvancing = YES;
            if (_lastObservedAudioPlayerSampleTime < 0 || sampleTime != _lastObservedAudioPlayerSampleTime) {
                _lastObservedAudioPlayerSampleTime = sampleTime;
                _lastObservedAudioSampleChangeHostSeconds = hostSeconds;
            } else if ((hostSeconds - _lastObservedAudioSampleChangeHostSeconds) > 0.20) {
                renderAdvancing = NO;
            }

            if (renderAdvancing) {
                double sampleRate = playerTime.sampleRate;
                double pLat = _audioPlayer.outputPresentationLatency;
                double oLat = _audioEngine.outputNode.presentationLatency;
                double tLat = (_audioTimePitch != nil && !_audioTimePitch.bypass) ? _audioTimePitch.latency : 0.0;
                double wallLatency = fmin(fmax(
                    (isfinite(pLat) && pLat > 0.0) ? pLat : 0.0,
                    ((isfinite(oLat) && oLat > 0.0) ? oLat : 0.0) + ((isfinite(tLat) && tLat > 0.0) ? tLat : 0.0)
                ), 2.0);
                double quantumDelta = 0.0;
                if (lastRender.hostTimeValid) {
                    double renderHost = [AVAudioTime secondsForHostTime:lastRender.hostTime];
                    if (isfinite(renderHost)) {
                        quantumDelta = fmax(-0.05, fmin(hostSeconds - renderHost, 0.05));
                    }
                }
                // playerTime.sampleTime is already in source samples; convert wall latency & quantum delta via rate * sampleRate.
                double effSample = (double)sampleTime + ((quantumDelta - wallLatency) * rate * sampleRate);

                while (_audioScheduledSegmentHead->next != NULL
                       && (double)(_audioScheduledSegmentHead->startNodeSample + _audioScheduledSegmentHead->frameCount) <= effSample - sampleRate * 0.5) {
                    SFXAudioScheduledSegment *expired = _audioScheduledSegmentHead;
                    _audioScheduledSegmentHead = expired->next;
                    free(expired);
                }
                SFXAudioScheduledSegment *seg = _audioScheduledSegmentHead;
                while (seg->next != NULL && effSample >= (double)(seg->startNodeSample + seg->frameCount)) {
                    seg = seg->next;
                }

                double segStart = (double)seg->startNodeSample;
                double segEnd = (double)(seg->startNodeSample + seg->frameCount);
                double segRate = seg->sampleRate > 0.0 ? seg->sampleRate : sampleRate;
                liveEpoch = seg->timelineEpoch;
                if (effSample >= segEnd && seg->next == NULL) {
                    if (!atomic_load(&_audioInputEnded)) {
                        liveMedia = seg->endMediaSeconds;
                    }
                } else if (effSample < segStart) {
                    liveMedia = seg->startMediaSeconds + ((effSample - segStart) / segRate);
                } else if (seg->frameCount > 0 && isfinite(seg->startMediaSeconds) && isfinite(seg->endMediaSeconds)) {
                    liveMedia = seg->startMediaSeconds + ((effSample - segStart) / (double)seg->frameCount) * (seg->endMediaSeconds - seg->startMediaSeconds);
                } else if (isfinite(seg->startMediaSeconds)) {
                    liveMedia = seg->startMediaSeconds + ((effSample - segStart) / segRate);
                }
            }
        }
        [_audioClockLock unlock];
    }

    if (isfinite(liveMedia)) {
        @synchronized (self) {
            if (!atomic_load(&_paused) && !_isPausedInsideLoop && !_isRebuffering) {
                _playbackClockInitialized = YES;
                _fallbackClockMediaSeconds = liveMedia;
                _fallbackClockHostSeconds = hostSeconds;
            }
        }
        if (timelineEpochOut != NULL) *timelineEpochOut = liveEpoch;
        if (fromLiveAudioOut != NULL) *fromLiveAudioOut = YES;
        return liveMedia;
    }

    if (clockInit && isfinite(fallbackMedia)) {
        return fallbackMedia + (fmax(0.0, hostSeconds - fallbackHost) * rate);
    }
    return storedTime;
}

- (double)clampedDisplayMediaSeconds:(double)clockMediaSeconds {
    if (!isfinite(clockMediaSeconds)) {
        @synchronized (self) { return _currentTime; }
    }
    @synchronized (self) {
        if (isfinite(_displayClockFloorSeconds)) {
            if (clockMediaSeconds >= _displayClockFloorSeconds) {
                _displayClockFloorSeconds = NAN;
            } else {
                return fmax(0.0, _displayClockFloorSeconds);
            }
        }
    }
    return fmax(0.0, clockMediaSeconds);
}

- (void)startPacketReadAhead {
    [_packetQueueCondition lock];
    if (_packetQueueDemuxStarted) {
        [_packetQueueCondition unlock];
        return;
    }
    _packetQueueDemuxStarted = YES;
    [_packetQueueCondition unlock];

    dispatch_async(_demuxQueue, ^{
        @autoreleasepool {
            [self demuxLoop];
        }
    });
}

- (void)stopPacketReadAheadAndClear {
    [_packetQueueCondition lock];
    _packetQueueEOF = YES;
    [_packetQueueCondition broadcast];
    [_packetQueueCondition unlock];

    if (_demuxQueue != NULL && _packetQueueDemuxStarted) {
        dispatch_sync(_demuxQueue, ^{});
    }

    [_packetQueueCondition lock];
    [self clearPacketQueueLocked];
    [_packetQueueCondition broadcast];
    [_packetQueueCondition unlock];
}

- (void)stopPacketReadAheadForSeekAndClear {
    [_packetQueueCondition lock];
    _packetQueueEOF = YES;
    [_packetQueueCondition broadcast];
    [_packetQueueCondition unlock];

    if (_demuxQueue != NULL && _packetQueueDemuxStarted) {
        dispatch_sync(_demuxQueue, ^{});
    }

    [_packetQueueCondition lock];
    [self clearPacketQueueLocked];
    _packetQueueEOF = NO;
    _packetQueueDemuxStarted = NO;
    _packetQueueAtHighWater = NO;
    _readAheadSuspended = NO;
    [_packetQueueCondition broadcast];
    [_packetQueueCondition unlock];
}

- (BOOL)hasPendingSeekRequestLocked {
    return _seekRequestPending;
}

- (BOOL)isPacketQueueAtHighWaterLocked {
    if (_packetQueueBytes >= SFXReadAheadMaxBytes) {
        _packetQueueAtHighWater = YES;
        return YES;
    }
    if (_packetQueueAtHighWater && _packetQueueBytes >= SFXReadAheadLowWaterBytes) {
        return YES;
    }
    double thresholdSeconds = _packetQueueAtHighWater
        ? SFXReadAheadLowWaterSeconds
        : SFXReadAheadTargetSeconds;
    BOOL videoReady = [self packetQueueBufferedSecondsLocked] >= thresholdSeconds;
    BOOL audioReady = _audioCodecContext == NULL
        || atomic_load(&_segmentAudioBoundaryReached)
        || [self audioPacketQueueBufferedSecondsLocked] >= thresholdSeconds;
    _packetQueueAtHighWater = videoReady && audioReady;
    return _packetQueueAtHighWater;
}

- (double)packetQueueBufferedSecondsForHeadLocked:(SFXQueuedPacket *)head
                                             tail:(SFXQueuedPacket *)tail {
    if (head == NULL) {
        return 0;
    }
    if (tail != NULL
        && isfinite(head->mediaSeconds)
        && isfinite(tail->mediaSeconds)
        && tail->mediaSeconds >= head->mediaSeconds
        && (tail->mediaSeconds - head->mediaSeconds) <= 10.0) {
        return tail->mediaSeconds - head->mediaSeconds;
    }

    double accumulatedSeconds = 0.0;
    double previousSeconds = NAN;

    for (SFXQueuedPacket *node = head; node != NULL; node = node->next) {
        if (!isfinite(node->mediaSeconds)) {
            continue;
        }
        if (isfinite(previousSeconds)) {
            double delta = node->mediaSeconds - previousSeconds;
            if (delta > 0.0 && delta <= 2.0) {
                accumulatedSeconds += delta;
            }
        }
        previousSeconds = node->mediaSeconds;
    }

    return accumulatedSeconds;
}

- (double)packetQueueBufferedSecondsLocked {
    return [self packetQueueBufferedSecondsForHeadLocked:_packetQueueHead tail:_packetQueueTail];
}

- (double)audioPacketQueueBufferedSecondsLocked {
    return [self packetQueueBufferedSecondsForHeadLocked:_audioPacketQueueHead tail:_audioPacketQueueTail];
}

- (void)clearAudioPacketQueueLocked {
    SFXQueuedPacket *node = _audioPacketQueueHead;
    while (node != NULL) {
        SFXQueuedPacket *next = node->next;
        if (_packetQueueBytes >= node->bytes) {
            _packetQueueBytes -= node->bytes;
        } else {
            _packetQueueBytes = 0;
        }
        if (_packetQueueCount > 0) {
            _packetQueueCount -= 1;
        }
        SFXFreeQueuedPacket(node);
        node = next;
    }
    _audioPacketQueueHead = NULL;
    _audioPacketQueueTail = NULL;
}

- (void)clearPacketQueueLocked {
    SFXQueuedPacket *node = _packetQueueHead;
    while (node != NULL) {
        SFXQueuedPacket *next = node->next;
        SFXFreeQueuedPacket(node);
        node = next;
    }
    _packetQueueHead = NULL;
    _packetQueueTail = NULL;
    [self clearAudioPacketQueueLocked];
    _packetQueueBytes = 0;
    _packetQueueCount = 0;
    _packetQueueAtHighWater = NO;
}

- (size_t)packetMemoryBytes:(const AVPacket *)packet {
    if (packet == NULL) {
        return 0;
    }

    size_t bytes = packet->size > 0 ? (size_t)packet->size : 0;
    for (int index = 0; index < packet->side_data_elems; index++) {
        bytes += packet->side_data[index].size;
    }
    return bytes;
}

- (double)queuedAudioWallSecondsLocked {
    double rate = fmax((double)atomic_load(&_playbackRate), 0.001);
    return _queuedAudioMediaSeconds / rate;
}

- (SFXQueuedPacket *)dequeueAudioPacketLocked {
    SFXQueuedPacket *queuedPacket = _audioPacketQueueHead;
    if (queuedPacket == NULL) {
        return NULL;
    }

    _audioPacketQueueHead = queuedPacket->next;
    if (_audioPacketQueueHead == NULL) {
        _audioPacketQueueTail = NULL;
    }
    queuedPacket->next = NULL;
    if (_packetQueueBytes >= queuedPacket->bytes) {
        _packetQueueBytes -= queuedPacket->bytes;
    } else {
        _packetQueueBytes = 0;
    }
    if (_packetQueueCount > 0) {
        _packetQueueCount -= 1;
    }
    BOOL wasAtHighWater = _packetQueueAtHighWater;
    BOOL nowAtHighWater = wasAtHighWater ? [self isPacketQueueAtHighWaterLocked] : NO;
    if ((wasAtHighWater && !nowAtHighWater) || _audioPacketQueueHead == NULL) {
        [_packetQueueCondition broadcast];
    }
    return queuedPacket;
}

- (void)requestAudioDrain {
    if (_audioDecodeQueue == NULL || _audioCodecContext == NULL) {
        return;
    }

    [_packetQueueCondition lock];
    BOOL shouldSchedule = !_audioDrainScheduled
        && !_audioResetInProgress
        && !atomic_load(&_audioInputEnded)
        && !_readAheadSuspended
        && (_firstVideoFrameDecodedForSeek || _videoCodecContext == NULL)
        && !atomic_load(&_segmentAudioBoundaryReached)
        && !atomic_load(&_cancelled)
        && !atomic_load(&_segmentEnding)
        && !atomic_load(&_finishingForAutomaticRecycle)
        && (_audioPacketQueueHead != NULL || _packetQueueEOF)
        && [self queuedAudioWallSecondsLocked] < SFXAudioQueueHighWaterWallSeconds;
    NSUInteger generation = _playbackGeneration;
    if (shouldSchedule) {
        _audioDrainScheduled = YES;
    }
    [_packetQueueCondition unlock];

    if (!shouldSchedule) {
        return;
    }

    dispatch_async(_audioDecodeQueue, ^{
        @autoreleasepool {
            [self drainAudioPacketsForGeneration:generation];
        }

        [_packetQueueCondition lock];
        if (generation == _playbackGeneration) {
            _audioDrainScheduled = NO;
        }
        BOOL shouldRequestAgain = generation == _playbackGeneration
            && !_audioResetInProgress
            && !atomic_load(&_audioInputEnded)
            && !_readAheadSuspended
            && (_firstVideoFrameDecodedForSeek || _videoCodecContext == NULL)
            && !atomic_load(&_segmentAudioBoundaryReached)
            && (_audioPacketQueueHead != NULL || _packetQueueEOF)
            && [self queuedAudioWallSecondsLocked] < SFXAudioQueueHighWaterWallSeconds
            && !atomic_load(&_cancelled)
            && !atomic_load(&_segmentEnding)
            && !atomic_load(&_finishingForAutomaticRecycle);
        [_packetQueueCondition unlock];

        if (shouldRequestAgain) {
            [self requestAudioDrain];
        }
    });
}

- (void)drainAudioPacketsForGeneration:(NSUInteger)generation {
    while (YES) {
        [_packetQueueCondition lock];
        BOOL shouldStop = generation != _playbackGeneration
            || _audioResetInProgress
            || _readAheadSuspended
            || atomic_load(&_audioInputEnded)
            || atomic_load(&_segmentAudioBoundaryReached)
            || atomic_load(&_cancelled)
            || atomic_load(&_segmentEnding)
            || atomic_load(&_finishingForAutomaticRecycle)
            || [self queuedAudioWallSecondsLocked] >= SFXAudioQueueHighWaterWallSeconds;
        if (shouldStop) {
            [_packetQueueCondition unlock];
            [self flushPendingCoalescedAudioForGeneration:generation finalSegmentBuffer:NO];
            return;
        }

        SFXQueuedPacket *queuedPacket = [self dequeueAudioPacketLocked];
        BOOL reachedEOF = queuedPacket == NULL && _packetQueueEOF;
        [_packetQueueCondition unlock];

        if (queuedPacket != NULL) {
            [self handleAudioPacket:queuedPacket->packet generation:generation];
            SFXFreeQueuedPacket(queuedPacket);
            continue;
        }

        if (!reachedEOF) {
            [self flushPendingCoalescedAudioForGeneration:generation finalSegmentBuffer:NO];
            return;
        }

        [self handleAudioPacket:NULL generation:generation];
        [self flushPendingCoalescedAudioForGeneration:generation finalSegmentBuffer:NO];

        [_packetQueueCondition lock];
        if (generation != _playbackGeneration || _audioResetInProgress) {
            [_packetQueueCondition unlock];
            return;
        }
        atomic_store(&_audioInputEnded, true);
        _audioPrimed = YES;
        BOOL hasOutstandingAudio = _outstandingAudioBufferCount > 0;
        BOOL hasPendingCompletionRecords = _pendingAudioCompletionRecordCount > 0;
        _audioOutputDrained = !hasOutstandingAudio && !hasPendingCompletionRecords;
        [_packetQueueCondition broadcast];
        [_packetQueueCondition unlock];

        if ([self hasActiveSegmentEnd] && !self.pausesAtSegmentEnd && ![self segmentAudioBoundaryReached]) {
            [self markSegmentAudioBoundaryReached];
        }
        if (hasOutstandingAudio) {
            [self requestAudioPlaybackStartIfReadyForGeneration:generation];
        }
        return;
    }
}

- (void)demuxLoop {
    while (!atomic_load(&_cancelled)
           && !atomic_load(&_segmentEnding)
           && !atomic_load(&_finishingForAutomaticRecycle)) {
	        [_packetQueueCondition lock];
	        while (!atomic_load(&_cancelled)
	               && !atomic_load(&_segmentEnding)
	               && !atomic_load(&_finishingForAutomaticRecycle)
	               && !_packetQueueEOF
	               && (_readAheadSuspended || [self isPacketQueueAtHighWaterLocked])) {
            [_packetQueueCondition wait];
        }
	        BOOL shouldStop = atomic_load(&_cancelled)
	            || atomic_load(&_segmentEnding)
	            || atomic_load(&_finishingForAutomaticRecycle)
	            || _packetQueueEOF;
        [_packetQueueCondition unlock];
        if (shouldStop) {
            break;
        }

        int result = av_read_frame(_formatContext, _packet);
        if (result < 0) {
            [_packetQueueCondition lock];
            _packetQueueEOF = YES;
            [_packetQueueCondition broadcast];
            [_packetQueueCondition unlock];
            break;
        }

        BOOL audioBoundaryReached = atomic_load(&_segmentAudioBoundaryReached);
        BOOL videoBoundaryReached = atomic_load(&_segmentVideoBoundaryReached);
        BOOL relevantPacket = (_packet->stream_index == _videoStreamIndex && !videoBoundaryReached)
            || (_packet->stream_index == _audioStreamIndex
                && _audioCodecContext != NULL
                && !audioBoundaryReached);
        if (!relevantPacket) {
            av_packet_unref(_packet);
            continue;
        }
        if (!_perfFirstPacketRecorded) {
            _perfFirstPacketRecorded = YES;
            _perfFirstPacketHostSeconds = CACurrentMediaTime();
        }

        AVPacket *packetCopy = av_packet_alloc();
        if (packetCopy == NULL) {
            av_packet_unref(_packet);
            [self notifyFailure:@"Could not allocate native playback read-ahead packet."];
            atomic_store(&_cancelled, true);
            [_packetQueueCondition lock];
            _packetQueueEOF = YES;
            [_packetQueueCondition broadcast];
            [_packetQueueCondition unlock];
            [self signalPacingCondition];
            break;
        }

        result = av_packet_ref(packetCopy, _packet);
        av_packet_unref(_packet);
        if (result < 0) {
            av_packet_free(&packetCopy);
            [self notifyFailure:[NSString stringWithFormat:
                @"Native playback read-ahead packet copy failed: %@",
                SFXFFmpegErrorString(result)
            ]];
            atomic_store(&_cancelled, true);
            [_packetQueueCondition lock];
            _packetQueueEOF = YES;
            [_packetQueueCondition broadcast];
            [_packetQueueCondition unlock];
            [self signalPacingCondition];
            break;
        }

        SFXQueuedPacket *queuedPacket = (SFXQueuedPacket *)calloc(1, sizeof(SFXQueuedPacket));
        if (queuedPacket == NULL) {
            av_packet_free(&packetCopy);
            [self notifyFailure:@"Could not allocate native playback read-ahead queue node."];
            atomic_store(&_cancelled, true);
            [_packetQueueCondition lock];
            _packetQueueEOF = YES;
            [_packetQueueCondition broadcast];
            [_packetQueueCondition unlock];
            [self signalPacingCondition];
            break;
        }

        AVStream *stream = _formatContext->streams[packetCopy->stream_index];
        queuedPacket->packet = packetCopy;
        queuedPacket->bytes = [self packetMemoryBytes:packetCopy];
        queuedPacket->mediaSeconds = SFXPacketPlaybackSeconds(packetCopy, stream, _timelineOriginSeconds);

        [_packetQueueCondition lock];
	        if (atomic_load(&_cancelled)
	            || atomic_load(&_segmentEnding)
	            || atomic_load(&_finishingForAutomaticRecycle)
	            || _packetQueueEOF) {
	            [_packetQueueCondition unlock];
	            SFXFreeQueuedPacket(queuedPacket);
	            break;
        }

        BOOL isAudioPacket = packetCopy->stream_index == _audioStreamIndex;
        if (isAudioPacket && _audioPacketQueueTail != NULL) {
            _audioPacketQueueTail->next = queuedPacket;
        } else if (!isAudioPacket && _packetQueueTail != NULL) {
            _packetQueueTail->next = queuedPacket;
        } else if (isAudioPacket) {
            _audioPacketQueueHead = queuedPacket;
        } else {
            _packetQueueHead = queuedPacket;
        }
        if (isAudioPacket) {
            _audioPacketQueueTail = queuedPacket;
        } else {
            _packetQueueTail = queuedPacket;
        }
        _packetQueueBytes += queuedPacket->bytes;
        _packetQueueCount += 1;
        BOOL wasEmpty = isAudioPacket
            ? (_audioPacketQueueHead == queuedPacket)
            : (_packetQueueHead == queuedPacket);
        if (wasEmpty
            || atomic_load(&_decodeWaitingForPacket)
            || !_audioPrimed
            || !_perfFirstVideoDecodedRecorded) {
            [_packetQueueCondition broadcast];
        }
        [_packetQueueCondition unlock];
        if (isAudioPacket) {
            [self requestAudioDrain];
        }
    }

    [self requestAudioDrain];
}

- (void)waitUntilPacketQueueHasStartupWaterline {
    [_packetQueueCondition lock];
	    while (!atomic_load(&_cancelled)
	           && !atomic_load(&_segmentEnding)
	           && !atomic_load(&_finishingForAutomaticRecycle)
	           && !_packetQueueEOF
	           && ![self hasPendingSeekRequestLocked]
	           && _packetQueueBytes < SFXReadAheadMaxBytes
           && [self packetQueueBufferedSecondsLocked] < SFXReadAheadStartupSeconds) {
        [_packetQueueCondition wait];
    }

    double bufferedSeconds = [self packetQueueBufferedSecondsLocked];
    size_t queuedBytes = _packetQueueBytes;
	    BOOL shouldLog = !atomic_load(&_cancelled)
	        && !atomic_load(&_segmentEnding)
	        && !atomic_load(&_finishingForAutomaticRecycle)
	        && _packetQueueHead != NULL;
    [_packetQueueCondition unlock];

    if (shouldLog) {
        printf(
            "Native playback read-ahead: startup buffered=%.3fs bytes=%zu target=%.3fs cap=%zu\n",
            bufferedSeconds,
            queuedBytes,
            SFXReadAheadTargetSeconds,
            SFXReadAheadMaxBytes
        );
    }
}

- (SFXQueuedPacket *)dequeueVideoPacket {
    CFTimeInterval waitStart = CACurrentMediaTime();
    [_packetQueueCondition lock];
    BOOL armedStarvationWatchdog = NO;
	    while (!atomic_load(&_cancelled)
	           && !atomic_load(&_segmentEnding)
	           && !atomic_load(&_finishingForAutomaticRecycle)
	           && !_packetQueueEOF
	           && ![self hasPendingSeekRequestLocked]
	           && !_audioOutputRecoveryRequested
           && _packetQueueHead == NULL) {
        if (!armedStarvationWatchdog) {
            atomic_store(&_decodeWaitingForPacket, true);
            [self armStarvationWatchdog];
            armedStarvationWatchdog = YES;
        }
        [_packetQueueCondition wait];
    }
    if (armedStarvationWatchdog) {
        atomic_store(&_decodeWaitingForPacket, false);
        [self disarmStarvationWatchdog];
    }

    if ([self hasPendingSeekRequestLocked] || _audioOutputRecoveryRequested) {
        [_packetQueueCondition unlock];
        return NULL;
    }

	    if (atomic_load(&_cancelled)
	        || atomic_load(&_segmentEnding)
	        || atomic_load(&_finishingForAutomaticRecycle)) {
	        [_packetQueueCondition unlock];
	        return NULL;
	    }

    SFXQueuedPacket *queuedPacket = _packetQueueHead;
    if (queuedPacket == NULL) {
        [_packetQueueCondition unlock];
        return NULL;
    }

    _packetQueueHead = queuedPacket->next;
    if (_packetQueueHead == NULL) {
        _packetQueueTail = NULL;
    }
    queuedPacket->next = NULL;
    if (_packetQueueBytes >= queuedPacket->bytes) {
        _packetQueueBytes -= queuedPacket->bytes;
    } else {
        _packetQueueBytes = 0;
    }
    if (_packetQueueCount > 0) {
        _packetQueueCount -= 1;
    }
    BOOL wasAtHighWater = _packetQueueAtHighWater;
    BOOL nowAtHighWater = wasAtHighWater ? [self isPacketQueueAtHighWaterLocked] : NO;
    if ((wasAtHighWater && !nowAtHighWater) || _packetQueueHead == NULL) {
        [_packetQueueCondition broadcast];
    }
    [_packetQueueCondition unlock];
    double packetWaitMs = (CACurrentMediaTime() - waitStart) * 1000.0;
    @synchronized (self) {
        _telemetryWindowPacketWaitSumMs += packetWaitMs;
        if (packetWaitMs > _telemetryWindowPacketWaitMaxMs) {
            _telemetryWindowPacketWaitMaxMs = packetWaitMs;
        }
    }
    return queuedPacket;
}

- (BOOL)performPendingSeekIfNeeded {
    [_packetQueueCondition lock];
    if (!_seekRequestPending) {
        [_packetQueueCondition unlock];
        return NO;
    }

	    NSUInteger generation = _seekRequestGeneration;
	    double seekSeconds = _pendingSeekSeconds;
	    double segmentEndSeconds = _pendingSeekSegmentEndSeconds;
	    BOOL pausesAtSegmentEnd = _pendingSeekPausesAtSegmentEnd;
	    NSUInteger presentationGeneration = _pendingSeekPresentationGeneration;
	    BOOL pauseAfterFirstFrame = _pendingSeekPauseAfterFirstFrame;
	    BOOL rebuildsAudioOutput = _pendingSeekRebuildsAudioOutput;
    _seekRequestPending = NO;
	    _pendingSeekRebuildsAudioOutput = NO;
    _seekRequestInProgress = YES;
    [_packetQueueCondition unlock];

    NSError *seekError = nil;
	    BOOL succeeded = [self applyInSessionSeekToSeconds:seekSeconds
	                                  segmentEndSeconds:segmentEndSeconds
	                              pausesAtSegmentEnd:pausesAtSegmentEnd
	                             presentationGeneration:presentationGeneration
	                                  pauseAfterFirstFrame:pauseAfterFirstFrame
	                               rebuildsAudioOutput:rebuildsAudioOutput
	                                                 error:&seekError];
	if (succeeded && rebuildsAudioOutput) {
	    @synchronized (self) {
	        _audioOutputRecoveryCount += 1;
	    }
	}

    [_packetQueueCondition lock];
    _seekRequestSucceeded = succeeded;
    _seekRequestError = seekError;
    _completedSeekRequestGeneration = generation;
    _seekRequestInProgress = NO;
    [_packetQueueCondition broadcast];
    [_packetQueueCondition unlock];

    return YES;
}

- (BOOL)waitForAutoStopSeekIfNeeded {
    BOOL shouldKeepSessionAlive = NO;
    @synchronized (self) {
        shouldKeepSessionAlive = _pausesAtSegmentEnd
            && atomic_load(&_segmentVideoBoundaryReached);
    }
    if (!shouldKeepSessionAlive) {
        return NO;
    }

    [_packetQueueCondition lock];
    while (!atomic_load(&_cancelled)
           && !atomic_load(&_segmentEnding)
           && !atomic_load(&_finishingForAutomaticRecycle)
           && ![self hasPendingSeekRequestLocked]) {
        [_packetQueueCondition wait];
    }
    BOOL hasPendingSeek = [self hasPendingSeekRequestLocked];
    [_packetQueueCondition unlock];
    return hasPendingSeek;
}

- (BOOL)applyInSessionSeekToSeconds:(double)seekSeconds
                  segmentEndSeconds:(double)segmentEndSeconds
	              pausesAtSegmentEnd:(BOOL)pausesAtSegmentEnd
	         presentationGeneration:(NSUInteger)presentationGeneration
	              pauseAfterFirstFrame:(BOOL)pauseAfterFirstFrame
	           rebuildsAudioOutput:(BOOL)rebuildsAudioOutput
	                             error:(NSError **)error {
    if (_formatContext == NULL || _videoCodecContext == NULL || _videoStreamIndex < 0) {
        if (error != NULL) {
            *error = SFXNativePlaybackError(41, @"Native playback session is not prepared for seek.");
        }
        return NO;
    }

    CFTimeInterval seekStart = CACurrentMediaTime();
    [_packetQueueCondition lock];
    NSUInteger resetGeneration = _playbackGeneration;
    _audioResetInProgress = YES;
    [_packetQueueCondition broadcast];
    [_packetQueueCondition unlock];

    CFTimeInterval stopReadAheadStart = CACurrentMediaTime();
    [self stopPacketReadAheadForSeekAndClear];
    if (_audioDecodeQueue != NULL) {
        dispatch_sync(_audioDecodeQueue, ^{});
    }
    double stopReadAheadMs = (CACurrentMediaTime() - stopReadAheadStart) * 1000.0;

    CFTimeInterval avSeekStart = CACurrentMediaTime();
    if (!SFXSeekToStartPosition(_formatContext, _videoStreamIndex, seekSeconds, _timelineOriginSeconds, error)) {
        [_packetQueueCondition lock];
        _audioResetInProgress = NO;
        [_packetQueueCondition broadcast];
        [_packetQueueCondition unlock];
        if (_audioDecodeQueue != NULL) {
            dispatch_sync(_audioDecodeQueue, ^{});
        }

        [_packetQueueCondition lock];
        BOOL shouldCompleteSegmentDrain = resetGeneration == _playbackGeneration
            && !_audioResetInProgress
            && _outstandingAudioBufferCount == 0
            && _pendingAudioCompletionRecordCount == 0;
        if (shouldCompleteSegmentDrain) {
            @synchronized (self) {
                shouldCompleteSegmentDrain = _segmentWaitingForAudioCompletion
                    && !_segmentAudioPlaybackCompleted;
            }
        }
        [_packetQueueCondition unlock];
        if (shouldCompleteSegmentDrain) {
            [self markSegmentAudioDrainCompleted];
        }
        [self startPacketReadAhead];
        [self requestAudioDrain];
        return NO;
    }
    double avSeekMs = (CACurrentMediaTime() - avSeekStart) * 1000.0;

    [_packetQueueCondition lock];
    _playbackGeneration += 1;
    NSUInteger generation = _playbackGeneration;
    BOOL supersededByNewerSeek = _seekRequestPending;
    if (!supersededByNewerSeek) {
        _presentationGeneration = presentationGeneration;
    }
    _audioDrainScheduled = NO;
    _audioPrimed = _audioCodecContext == NULL;
    atomic_store(&_audioInputEnded, false);
    _audioOutputDrained = _audioCodecContext == NULL;
    _audioFirstScheduledMediaSeconds = NAN;
    _queuedAudioMediaSeconds = 0;
    _outstandingAudioBufferCount = 0;
    _pendingAudioCompletionRecordCount = 0;
    _seenVideoKeyframePacketSinceFlush = NO;
    _skippedNonKeyframePacketsSinceFlush = 0;
    _firstVideoFrameDecodedForSeek = (_videoCodecContext == NULL);
    [_packetQueueCondition broadcast];
    [_packetQueueCondition unlock];
    [self signalPacingCondition];

    __block BOOL audioOutputReady = YES;
    __block NSError *audioOutputError = nil;
    if (_audioDecodeQueue != NULL) {
        dispatch_sync(_audioDecodeQueue, ^{
            _pendingCoalescedAudioBuffer = nil;
            _pendingCoalescedAudioStartMediaSeconds = NAN;
            _pendingCoalescedAudioEndMediaSeconds = NAN;
            _audioLastFrameEndSeconds = NAN;
            _audioScheduleTimelineEpoch = 0;
            _audioSeekFilterClearedForDiscontinuity = NO;
            if (rebuildsAudioOutput) {
                [self teardownAudioOutput];
                audioOutputReady = [self prepareAudioOutputWithError:&audioOutputError];
            } else {
                [self stopAudioNodesAndClearQueue:NO];
                float rate = atomic_load(&_playbackRate);
                [_audioClockLock lock];
                if (_audioPlayer != nil && _audioTimePitch != nil && _audioEngine != nil
                    && _audioEngine.isRunning && !atomic_load(&_cancelled)) {
                    _audioTimePitch.rate = rate;
                    _audioTimePitch.bypass = fabsf(rate - 1.0f) < 0.0005f;
                    _audioNodeActive = YES;
                }
                [_audioClockLock unlock];
            }
            if (_audioCodecContext != NULL) {
                avcodec_flush_buffers(_audioCodecContext);
            }
            if (_audioFrame != NULL) {
                av_frame_unref(_audioFrame);
            }
            if (_convertedAudioFrame != NULL) {
                av_frame_unref(_convertedAudioFrame);
            }
            if (_resampler != NULL) {
                swr_close(_resampler);
                swr_init(_resampler);
            }
        });
    }

    SFXFlushVideoCodecContext(_videoCodecContext, _videoFrame);
    av_packet_unref(_packet);
    av_frame_unref(_videoFrame);
    if (_lastSkippedSeekVideoFrame != NULL) {
        av_frame_unref(_lastSkippedSeekVideoFrame);
    }
    _didDrainVideoDecoderAtEOF = NO;

    [self clearPendingPixelBufferSubmission];
    [self clearPreparedFirstFrameSubmission];
    [self resetSegmentBoundaryState];

    double now = CACurrentMediaTime();
    @synchronized (self) {
        if (!supersededByNewerSeek) {
            _seekSeconds = seekSeconds;
            _alignPreTargetSeekFrames = (seekSeconds > 0);
            _segmentEndSeconds = segmentEndSeconds;
            _pausesAtSegmentEnd = pausesAtSegmentEnd && segmentEndSeconds >= 0;
            _segmentEndReached = NO;
            _segmentFinishNotified = NO;
            _currentTime = seekSeconds;
            _displayClockFloorSeconds = seekSeconds;
        }
        _lastScheduledAudioStartMilliseconds = -1;
        _lastScheduledAudioEndMilliseconds = -1;
        _playbackClockInitialized = NO;
        atomic_store(&_audioPlayerStarted, false);
        _audioStartRequested = NO;
        _fallbackClockMediaSeconds = NAN;
        _fallbackClockHostSeconds = 0.0;
        _frozenClockMediaSeconds = NAN;
        _videoTimelineEpoch = 0;
        _lastPacedVideoMediaSeconds = NAN;
        _isRebuffering = NO;
        _isPausedInsideLoop = NO;
        _rebufferStartedHostSeconds = 0;
        _lastVideoOutputHostSeconds = now;
        _lastDelegateUpdateHostSeconds = 0;
    }

    _perfOpenStartHostSeconds = seekStart;
    _perfStartHostSeconds = now;
    _perfFirstPacketHostSeconds = 0;
    _perfFirstVideoPacketHostSeconds = 0;
    _perfFirstVideoDecodedHostSeconds = 0;
    _perfAudioPrimeWaitMs = 0;
    _perfFirstFrameEnqueuedHostSeconds = 0;
    _perfVideoPacketsForFirstFrame = 0;
    _perfSkippedVideoFramesForFirstFrame = 0;
    _perfFirstPacketRecorded = NO;
    _perfFirstVideoDecodedRecorded = NO;
    double totalSeekPrepareMs = (now - seekStart) * 1000.0;
    NSLog(@"[PlaybackPerf] IN_SESSION_SEEK_PREPARE gen=%lu targetMs=%ld totalSeekPrepare=%.1fms | stopReadAhead=%.1fms avSeekFrame=%.1fms",
          (unsigned long)presentationGeneration,
          (long)llround(seekSeconds * 1000.0),
          totalSeekPrepareMs,
          stopReadAheadMs,
          avSeekMs);
    [self emitDebugHeartbeatWithReason:@"seek"];
    SFXEmitDebugTelemetryLog(
        @"playback.diagnostics.seek",
        [NSString stringWithFormat:
            @"path=\"%@\" target_ms=%ld stop_read_ahead_ms=%.2f av_seek_frame_ms=%.2f total_seek_prepare_ms=%.2f slow_seek=%@",
            _path.lastPathComponent ?: @"unknown",
            (long)llround(seekSeconds * 1000.0),
            stopReadAheadMs,
            avSeekMs,
            totalSeekPrepareMs,
            totalSeekPrepareMs > 80.0 ? @"true" : @"false"
        ]
    );

    if (rebuildsAudioOutput || !audioOutputReady) {
        atomic_store(&_pauseAfterFirstFrame, pauseAfterFirstFrame);
        atomic_store(&_didPauseAfterFirstFrame, false);
        atomic_store(&_segmentEnding, false);
        atomic_store(&_paused, !audioOutputReady);
        atomic_store(&_playing, audioOutputReady && !pauseAfterFirstFrame);
    } else if (!supersededByNewerSeek) {
        atomic_store(&_segmentEnding, false);
    }
    [_packetQueueCondition lock];
    BOOL hasNewerPendingSeek = _seekRequestPending;
    if (generation == _playbackGeneration && !hasNewerPendingSeek) {
        _audioResetInProgress = NO;
    }
    [_packetQueueCondition broadcast];
    [_packetQueueCondition unlock];
    [self signalPacingCondition];
    if (!audioOutputReady) {
        if (error != NULL) {
            *error = audioOutputError ?: SFXNativePlaybackError(37, @"Audio output recovery failed.");
        }
        return NO;
    }
    if (!hasNewerPendingSeek) {
        [self notifyTimeIfNeeded:YES];
        [self startPacketReadAhead];
        [self requestAudioDrain];
    }
    return YES;
}

@end
