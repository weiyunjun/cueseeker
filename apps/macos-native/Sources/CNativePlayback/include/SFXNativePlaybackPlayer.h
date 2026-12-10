#import <AppKit/AppKit.h>
#import <CoreVideo/CoreVideo.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@class SFXNativePlaybackPlayer;
@class SFXMediaMetadata;
@class SFXMediaContainerProbe;
@class SFXMediaHDRMetadata;
@class SFXMediaAudioTrack;
@class SFXMediaCoverCandidateFrame;

@interface SFXNativePlaybackFrameSnapshot : NSObject

@property (nonatomic, readonly) CVPixelBufferRef pixelBuffer;
@property (nonatomic, readonly) NSInteger width;
@property (nonatomic, readonly) NSInteger height;

- (instancetype)init NS_UNAVAILABLE;

@end

typedef NS_ENUM(uint32_t, SFXVideoOrientation) {
    SFXVideoOrientationUp = 1,
    SFXVideoOrientationUpMirrored = 2,
    SFXVideoOrientationDown = 3,
    SFXVideoOrientationDownMirrored = 4,
    SFXVideoOrientationLeftMirrored = 5,
    SFXVideoOrientationRight = 6,
    SFXVideoOrientationRightMirrored = 7,
    SFXVideoOrientationLeft = 8
};

FOUNDATION_EXPORT SFXVideoOrientation SFXResolveVideoOrientationFromDisplayMatrix(const int32_t * _Nullable displayMatrix);
FOUNDATION_EXPORT BOOL SFXVideoOrientationSwapsDimensions(SFXVideoOrientation orientation);
FOUNDATION_EXPORT NSString *SFXFFmpegPixelAspectRatioScaleFilter(BOOL swapsVideoDimensions);
FOUNDATION_EXPORT NSString *SFXFFmpegPixelAspectRatioScaleFilterWithColorMatrix(
    BOOL swapsVideoDimensions,
    NSString * _Nullable inferredColorMatrix
);
FOUNDATION_EXPORT CGAffineTransform SFXLayerAffineTransformForVideoOrientation(SFXVideoOrientation orientation);
FOUNDATION_EXPORT NSInteger SFXUnrotatedDisplayVideoWidthForPixelBuffer(CVPixelBufferRef _Nullable pixelBuffer);
FOUNDATION_EXPORT NSInteger SFXDisplayVideoWidthForPixelBuffer(CVPixelBufferRef _Nullable pixelBuffer);
FOUNDATION_EXPORT NSInteger SFXDisplayVideoHeightForPixelBuffer(CVPixelBufferRef _Nullable pixelBuffer);
FOUNDATION_EXPORT SFXVideoOrientation SFXVideoOrientationForPixelBuffer(CVPixelBufferRef _Nullable pixelBuffer);

FOUNDATION_EXPORT void SFXSetHDRScreenshotEnabled(BOOL enabled);
FOUNDATION_EXPORT BOOL SFXIsHDRScreenshotEnabled(void);
FOUNDATION_EXPORT BOOL SFXPixelBufferIsHDR(CVPixelBufferRef _Nullable pixelBuffer);

typedef void (^SFXDebugTelemetryLogHandler)(NSString *event, NSString * _Nullable details);
FOUNDATION_EXPORT void SFXSetDebugTelemetryLogHandler(SFXDebugTelemetryLogHandler _Nullable handler);
FOUNDATION_EXPORT BOOL SFXIsDebugTelemetryEnabled(void);
FOUNDATION_EXPORT void SFXEmitDebugTelemetryLog(NSString *event, NSString * _Nullable details);

FOUNDATION_EXPORT CGImageRef _Nullable SFXCopyRenderedImageFromPixelBuffer(
    CVPixelBufferRef pixelBuffer,
    size_t targetWidth,
    size_t targetHeight,
    NSString * _Nullable sceneName
) CF_RETURNS_RETAINED;

FOUNDATION_EXPORT CGImageRef _Nullable SFXCopyRenderedVideoFrameImageAtMediaPath(
    NSString *mediaPath,
    NSString * _Nullable httpHeaders,
    NSInteger timestampMilliseconds,
    NSString * _Nullable sceneName,
    NSError * _Nullable * _Nullable error
) CF_RETURNS_RETAINED;

typedef NS_ENUM(NSInteger, SFXNativePlaybackDecodeMode) {
    SFXNativePlaybackDecodeModeHardware = 0,
    SFXNativePlaybackDecodeModeSoftware = 1
};

@protocol SFXNativePlaybackPlayerDelegate <NSObject>
@required
- (void)nativePlaybackPlayer:(SFXNativePlaybackPlayer *)player
	               didUpdateTime:(double)time
	                    duration:(double)duration
	                     playing:(BOOL)playing;
- (void)nativePlaybackPlayer:(SFXNativePlaybackPlayer *)player
	        didFailWithMessage:(NSString *)message;
@optional
- (void)nativePlaybackPlayer:(SFXNativePlaybackPlayer *)player
	               didUpdateTime:(double)time
	                    duration:(double)duration
	                     playing:(BOOL)playing
	      presentationGeneration:(NSUInteger)presentationGeneration;
- (void)nativePlaybackPlayer:(SFXNativePlaybackPlayer *)player
didPrepareFirstVideoFrameAtMilliseconds:(NSInteger)milliseconds
                       videoWidth:(NSInteger)videoWidth
                      videoHeight:(NSInteger)videoHeight
	      presentationGeneration:(NSUInteger)presentationGeneration;
- (void)nativePlaybackPlayer:(SFXNativePlaybackPlayer *)player
didPresentVideoFrameAtMilliseconds:(NSInteger)milliseconds
	      presentationGeneration:(NSUInteger)presentationGeneration;
- (void)nativePlaybackPlayer:(SFXNativePlaybackPlayer *)player
didFinishSegmentAtMilliseconds:(NSInteger)endMilliseconds;
- (void)nativePlaybackPlayerDidFinishPlayback:(SFXNativePlaybackPlayer *)player;
- (BOOL)nativePlaybackPlayer:(SFXNativePlaybackPlayer *)player
shouldPauseAtAutoStopBoundaryAtMilliseconds:(NSInteger)endMilliseconds
      presentationGeneration:(NSUInteger)presentationGeneration;
- (void)nativePlaybackPlayer:(SFXNativePlaybackPlayer *)player
didReachAutoStopBoundaryAtMilliseconds:(NSInteger)endMilliseconds;
- (void)nativePlaybackPlayer:(SFXNativePlaybackPlayer *)player
        didFailToOpenWithError:(NSError *)error
      presentationGeneration:(NSUInteger)presentationGeneration;
@end

@interface SFXNativePlaybackPlayer : NSObject

@property (nonatomic, weak, nullable) id<SFXNativePlaybackPlayerDelegate> delegate;
@property (nonatomic, strong, readonly) NSView *view;
@property (nonatomic, copy, readonly, nullable) NSString *currentPath;
@property (nonatomic, copy, nullable) NSString *httpHeaders;
@property (nonatomic, readonly) double currentTime;
@property (nonatomic, readonly) double duration;
@property (nonatomic, readonly) NSInteger videoWidth;
@property (nonatomic, readonly) NSInteger videoHeight;
@property (nonatomic, readonly, getter=isPlaying) BOOL playing;
@property (nonatomic, readonly) NSUInteger nativeSessionOpenCount;
@property (nonatomic, readonly) NSUInteger nativeInSessionSeekCount;
@property (nonatomic, readonly) NSUInteger nativePresentationGeneration;
@property (nonatomic, readonly) NSUInteger nativeDisplayImageRemovalCount;
@property (nonatomic, readonly) NSUInteger nativePresentedVideoFrameCount;
@property (nonatomic, readonly) NSInteger nativeLastSubmittedVideoFrameMilliseconds;
@property (nonatomic, strong, readonly, nullable) SFXNativePlaybackFrameSnapshot *latestSubmittedVideoFrameSnapshot;
@property (nonatomic, readonly) NSInteger nativeLastScheduledAudioStartMilliseconds;
@property (nonatomic, readonly) NSInteger nativeLastScheduledAudioEndMilliseconds;
@property (nonatomic, readonly) NSUInteger nativeSegmentFinishNotificationCount;
@property (nonatomic, readonly) NSInteger nativeLastFinishedSegmentEndMilliseconds;
@property (nonatomic, readonly) NSUInteger nativeRebufferCount;
@property (nonatomic, readonly) NSInteger nativeLastRebufferDurationMilliseconds;
@property (nonatomic, readonly) BOOL nativeLastRebufferStartedWhileWaitingForPacket;
@property (nonatomic, readonly) NSUInteger nativeAudioPlayedBackBufferCount;
@property (nonatomic, readonly) NSUInteger nativeUnexpectedAudioDrainCount;
@property (nonatomic, readonly) NSUInteger nativeSegmentAudioDrainCount;
@property (nonatomic, readonly) NSUInteger nativeAudioOutputRecoveryCount;
@property (nonatomic, readonly) BOOL nativeAudioOutputDrained;
/// Terminal `AVAudioEngine.mainMixerNode.outputVolume` when audio output is
/// prepared, or `-1` when no audio output engine is active.
@property (nonatomic, readonly) float nativeAudioMainMixerOutputVolume;
@property (nonatomic) float volume;
@property (nonatomic) float playbackRate;
@property (nonatomic) SFXNativePlaybackDecodeMode decodeMode;
@property (nonatomic, readonly) SFXNativePlaybackDecodeMode activeDecodeMode;
@property (nonatomic, readonly) BOOL usingHardwareDecode;
@property (nonatomic) BOOL defersFirstFramePresentationCommit;

+ (BOOL)isHardwareDecodeSupportedForCodecName:(NSString *)codecName;
+ (BOOL)isHardwareDecodeSupportedForCodecName:(NSString *)codecName
                              pixelFormatName:(nullable NSString *)pixelFormatName;
/// The audio track an open plays, counted from 0 among the file's audio
/// streams in file order. A file without that track plays its first one.
@property (nonatomic) NSInteger audioTrackIndex;
/// The audio track the open file is playing, counted the same way; -1 when
/// nothing is open or the file has no audio.
@property (nonatomic, readonly) NSInteger currentAudioTrackIndex;

- (BOOL)openPath:(NSString *)path
startMilliseconds:(NSInteger)startMilliseconds
	           error:(NSError **)error;
- (BOOL)openPath:(NSString *)path
startMilliseconds:(NSInteger)startMilliseconds
 endMilliseconds:(NSInteger)endMilliseconds
	           error:(NSError **)error;
- (BOOL)openPath:(NSString *)path
startMilliseconds:(NSInteger)startMilliseconds
autoStopAtMilliseconds:(NSInteger)endMilliseconds
                  error:(NSError **)error;
- (BOOL)openPath:(NSString *)path
startMilliseconds:(NSInteger)startMilliseconds
 endMilliseconds:(NSInteger)endMilliseconds
pausesAtSegmentEnd:(BOOL)pausesAtSegmentEnd
pauseAfterFirstFrame:(BOOL)pauseAfterFirstFrame
           error:(NSError **)error;
- (BOOL)seekToMilliseconds:(NSInteger)milliseconds error:(NSError **)error;
- (BOOL)seekToMilliseconds:(NSInteger)milliseconds
	      pauseAfterFirstFrame:(BOOL)pauseAfterFirstFrame
	                     error:(NSError **)error;
- (BOOL)seekToMilliseconds:(NSInteger)milliseconds
           endMilliseconds:(NSInteger)endMilliseconds
                     error:(NSError **)error;
- (BOOL)seekToMilliseconds:(NSInteger)milliseconds
    autoStopAtMilliseconds:(NSInteger)endMilliseconds
                     error:(NSError **)error;
- (BOOL)seekToMilliseconds:(NSInteger)milliseconds
    autoStopAtMilliseconds:(NSInteger)endMilliseconds
      pauseAfterFirstFrame:(BOOL)pauseAfterFirstFrame
                     error:(NSError **)error;
- (BOOL)seekToMilliseconds:(NSInteger)milliseconds
           endMilliseconds:(NSInteger)endMilliseconds
      pauseAfterFirstFrame:(BOOL)pauseAfterFirstFrame
                     error:(NSError **)error;
- (BOOL)setPaused:(BOOL)paused error:(NSError **)error;
/// Dynamically arms (endMilliseconds >= 0) or clears (endMilliseconds < 0)
/// the active session's auto-pause boundary without restarting or seeking.
/// Returns YES when an auto-pause boundary is armed on the active session.
- (BOOL)updateAutoStopAtMilliseconds:(NSInteger)endMilliseconds
    NS_SWIFT_NAME(updateAutoStop(atMilliseconds:));
/// Reopens the current file at the current position on another audio track,
/// keeping the position, the pause and the segment end.
- (BOOL)selectAudioTrackIndex:(NSInteger)audioTrackIndex error:(NSError **)error;
- (BOOL)setTimelineScrubbing:(BOOL)active error:(NSError **)error;
- (NSInteger)keyframeTimestampMillisecondsForTargetMilliseconds:(NSInteger)milliseconds
    NS_SWIFT_NAME(keyframeTimestampMilliseconds(forTargetMilliseconds:));
- (void)requestTimelineThumbnailAtMilliseconds:(NSInteger)milliseconds
                              targetPixelWidth:(NSInteger)targetPixelWidth
                                    completion:(void (^)(CGImageRef _Nullable image, NSInteger keyframeMilliseconds, NSInteger videoWidth, NSInteger videoHeight))completion
    NS_SWIFT_NAME(requestTimelineThumbnail(atMilliseconds:targetPixelWidth:completion:));
- (void)cancelTimelineThumbnailRequests;
- (void)invalidateTimelineThumbnailCache;
- (BOOL)commitPreparedPresentationForGeneration:(NSUInteger)presentationGeneration
    NS_SWIFT_NAME(commitPreparedPresentation(forGeneration:));
- (void)beginDiagnosticSizeTransition;
- (BOOL)consumeDiagnosticSizeTransitionVideoFrames:(NSUInteger * _Nullable)videoFramesOut
                                          maxGapMs:(double * _Nullable)maxGapMsOut
                               displayLayerLayouts:(NSUInteger * _Nullable)displayLayerLayoutsOut
                               displayLayerFlushes:(NSUInteger * _Nullable)displayLayerFlushesOut
                                         isPlaying:(BOOL * _Nullable)isPlayingOut
    NS_SWIFT_NAME(consumeDiagnosticSizeTransition(videoFrames:maxGapMs:displayLayerLayouts:displayLayerFlushes:isPlaying:));
- (void)stop;

@end

typedef NS_ENUM(NSInteger, SFXMediaMetadataErrorCode) {
    SFXMediaMetadataErrorCodeInvalidPath = 200,
    SFXMediaMetadataErrorCodeOpenFailed = 201,
    SFXMediaMetadataErrorCodeStreamInfoFailed = 202,
    SFXMediaMetadataErrorCodeNoVideoStream = 203,
    SFXMediaMetadataErrorCodeNoVideoDecoder = 204,
    SFXMediaMetadataErrorCodeBlockingIO = 205,
    SFXMediaMetadataErrorCodeHTTPUnauthorized = 206,
    SFXMediaMetadataErrorCodeHTTPServerError = 207,
    SFXMediaMetadataErrorCodeIdleReadTimeout = 208,
    SFXMediaMetadataErrorCodeCancelled = 209,
    SFXMediaMetadataErrorCodeCoverSamplingBudgetExceeded = 222
};

typedef BOOL (^SFXMediaMetadataCancellationCheck)(void);
typedef void (^SFXMediaMetadataIOActivityCallback)(BOOL ioActive, BOOL didReadBytes);

@interface SFXMediaMetadataInspector : NSObject

- (instancetype)init NS_UNAVAILABLE;
+ (nullable NSNumber *)durationSecondsAtMediaPath:(NSString *)mediaPath
                                            error:(NSError **)error
    NS_SWIFT_NAME(durationSeconds(atMediaPath:));
+ (nullable SFXMediaMetadata *)metadataAtMediaPath:(NSString *)mediaPath
                                             error:(NSError **)error
    NS_SWIFT_NAME(metadata(atMediaPath:));
+ (nullable SFXMediaMetadata *)metadataAtMediaPath:(NSString *)mediaPath
                                       httpHeaders:(nullable NSString *)httpHeaders
                                             error:(NSError **)error
    NS_SWIFT_NAME(metadata(atMediaPath:httpHeaders:));
+ (nullable SFXMediaMetadata *)playableVideoMetadataAtMediaPath:(NSString *)mediaPath
                                                    httpHeaders:(nullable NSString *)httpHeaders
                                                          error:(NSError **)error
    NS_SWIFT_NAME(playableVideoMetadata(atMediaPath:httpHeaders:));
+ (nullable SFXMediaMetadata *)playableVideoMetadataAtMediaPath:(NSString *)mediaPath
                                                    httpHeaders:(nullable NSString *)httpHeaders
                                             idleTimeoutSeconds:(double)idleTimeoutSeconds
                                                    isCancelled:(nullable SFXMediaMetadataCancellationCheck)isCancelled
                                                   onIOActivity:(nullable SFXMediaMetadataIOActivityCallback)onIOActivity
                                                          error:(NSError **)error
    NS_SWIFT_NAME(playableVideoMetadata(atMediaPath:httpHeaders:idleTimeoutSeconds:isCancelled:onIOActivity:));
+ (nullable SFXMediaContainerProbe *)containerProbeAtMediaPath:(NSString *)mediaPath
                                                   httpHeaders:(nullable NSString *)httpHeaders
                                                         error:(NSError **)error
    NS_SWIFT_NAME(containerProbe(atMediaPath:httpHeaders:));
+ (nullable NSArray<SFXMediaCoverCandidateFrame *> *)sampleCoverFramesAtMediaPath:(NSString *)mediaPath
                                                                      httpHeaders:(nullable NSString *)httpHeaders
                                                           timestampsMilliseconds:(NSArray<NSNumber *> *)timestampsMilliseconds
                                                                     scoringWidth:(NSInteger)scoringWidth
                                                                    scoringHeight:(NSInteger)scoringHeight
                                                                            error:(NSError **)error
    NS_SWIFT_NAME(sampleCoverFrames(atMediaPath:httpHeaders:timestampsMilliseconds:scoringWidth:scoringHeight:));
+ (nullable NSArray<SFXMediaCoverCandidateFrame *> *)sampleCoverFramesAtMediaPath:(NSString *)mediaPath
                                                                      httpHeaders:(nullable NSString *)httpHeaders
                                                           timestampsMilliseconds:(NSArray<NSNumber *> *)timestampsMilliseconds
                                                                     scoringWidth:(NSInteger)scoringWidth
                                                                    scoringHeight:(NSInteger)scoringHeight
                                                               idleTimeoutSeconds:(double)idleTimeoutSeconds
                                                               totalBudgetSeconds:(double)totalBudgetSeconds
                                                                      isCancelled:(nullable SFXMediaMetadataCancellationCheck)isCancelled
                                                                     onIOActivity:(nullable SFXMediaMetadataIOActivityCallback)onIOActivity
                                                                            error:(NSError **)error
    NS_SWIFT_NAME(sampleCoverFrames(atMediaPath:httpHeaders:timestampsMilliseconds:scoringWidth:scoringHeight:idleTimeoutSeconds:totalBudgetSeconds:isCancelled:onIOActivity:));

@end

@interface SFXMediaContainerProbe : NSObject

@property (nonatomic, copy, readonly) NSString *formatName;
@property (nonatomic, readonly) BOOL hasHeaderVideoParameters;
@property (nonatomic, readonly) BOOL swapsVideoDimensions;
@property (nonatomic, copy, readonly, nullable) NSString *inferredColorMatrix;

- (instancetype)init NS_UNAVAILABLE;

@end

@interface SFXMediaCoverCandidateFrame : NSObject

@property (nonatomic, readonly) NSInteger timestampMilliseconds;
@property (nonatomic, strong, readonly) NSData *scoringRGB24Data;
@property (nonatomic, readonly) CGImageRef cgImage CF_RETURNS_NOT_RETAINED;

- (instancetype)init NS_UNAVAILABLE;

@end

@interface SFXMediaMetadata : NSObject

@property (nonatomic, strong, readonly, nullable) NSNumber *durationSeconds;
@property (nonatomic, strong, readonly, nullable) NSNumber *videoWidth;
@property (nonatomic, strong, readonly, nullable) NSNumber *videoHeight;
@property (nonatomic, strong, readonly, nullable) NSNumber *frameRate;
@property (nonatomic, copy, readonly, nullable) NSString *videoCodec;
@property (nonatomic, strong, readonly, nullable) NSNumber *videoBitDepth;
@property (nonatomic, copy, readonly, nullable) NSString *videoPixelFormat;
@property (nonatomic, copy, readonly, nullable) NSString *formatName;
@property (nonatomic, copy, readonly, nullable) NSString *majorBrand;
@property (nonatomic, strong, readonly, nullable) SFXMediaHDRMetadata *hdrMetadata;
/// Every audio stream, in file order.
@property (nonatomic, copy, readonly) NSArray<SFXMediaAudioTrack *> *audioTracks;

- (instancetype)init NS_UNAVAILABLE;

@end

@interface SFXMediaHDRMetadata : NSObject

@property (nonatomic, copy, readonly) NSArray<NSString *> *standards;
@property (nonatomic, strong, readonly, nullable) NSNumber *dolbyVisionProfile;
@property (nonatomic, strong, readonly, nullable) NSNumber *dolbyVisionCompatibilityID;
@property (nonatomic, copy, readonly, nullable) NSString *colorPrimaries;
@property (nonatomic, copy, readonly, nullable) NSString *transferFunction;
@property (nonatomic, copy, readonly, nullable) NSString *masteringDisplayPrimaries;
@property (nonatomic, strong, readonly, nullable) NSNumber *masteringDisplayMinLuminance;
@property (nonatomic, strong, readonly, nullable) NSNumber *masteringDisplayMaxLuminance;
@property (nonatomic, strong, readonly, nullable) NSNumber *maxCLL;
@property (nonatomic, strong, readonly, nullable) NSNumber *maxFALL;

- (instancetype)init NS_UNAVAILABLE;

@end

@interface SFXMediaAudioTrack : NSObject

@property (nonatomic, copy, readonly, nullable) NSString *language;
@property (nonatomic, copy, readonly, nullable) NSString *title;
@property (nonatomic, copy, readonly, nullable) NSString *codec;
@property (nonatomic, strong, readonly, nullable) NSNumber *channels;
@property (nonatomic, strong, readonly, nullable) NSNumber *sampleRate;
@property (nonatomic, strong, readonly, nullable) NSNumber *bitDepth;

- (instancetype)init NS_UNAVAILABLE;

@end

FOUNDATION_EXPORT NSString * const SFXNativePlaybackErrorDomain;

NS_ASSUME_NONNULL_END
