#import "SFXNativePlaybackInternal.h"

@implementation SFXNativePlaybackView {
    AVSampleBufferDisplayLayer *_displayLayer;
    NSUInteger _displayImageRemovalCount;
    _Atomic NSUInteger _diagLayoutCount;
    SFXVideoOrientation _videoOrientation;
    BOOL _isStreamHDR;
    BOOL _isDisplayHDRActive;
    CGFloat _displayEDRHeadroom;
    void (^_displayHDRStateDidChangeHandler)(BOOL isHDRActive, CGFloat edrHeadroom);
}

- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    if (self == nil) {
        return nil;
    }

    _videoOrientation = SFXVideoOrientationUp;
    _isStreamHDR = NO;
    _displayEDRHeadroom = 1.0;
    _isDisplayHDRActive = NO;
    self.wantsLayer = YES;
    self.layer.backgroundColor = NSColor.blackColor.CGColor;

    _displayLayer = [AVSampleBufferDisplayLayer layer];
    _displayLayer.videoGravity = AVLayerVideoGravityResizeAspect;
    _displayLayer.backgroundColor = NSColor.blackColor.CGColor;
    [self.layer addSublayer:_displayLayer];

    [self refreshDisplayEDRStateNotifyingChange:NO];
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(handleScreenOrWindowDidChange:)
                                               name:NSApplicationDidChangeScreenParametersNotification
                                             object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(handleScreenOrWindowDidChange:)
                                               name:NSScreenColorSpaceDidChangeNotification
                                             object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(handleScreenOrWindowDidChange:)
                                               name:NSWindowDidChangeScreenNotification
                                             object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(handleScreenOrWindowDidChange:)
                                               name:NSWindowDidChangeBackingPropertiesNotification
                                             object:nil];

    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    [self refreshDisplayEDRStateNotifyingChange:(self.window != nil)];
}

- (void)viewDidChangeBackingProperties {
    [super viewDidChangeBackingProperties];
    [self refreshDisplayEDRStateNotifyingChange:YES];
}

- (void)handleScreenOrWindowDidChange:(NSNotification *)notification {
    (void)notification;
    [self refreshDisplayEDRStateNotifyingChange:YES];
}

- (void)refreshDisplayEDRStateNotifyingChange:(BOOL)notifyChange {
    NSScreen *windowScreen = NSThread.isMainThread ? self.window.screen : nil;
    NSScreen *screen = windowScreen ?: NSScreen.mainScreen ?: NSScreen.screens.firstObject;
    CGFloat currentEDR = (screen != nil) ? screen.maximumExtendedDynamicRangeColorComponentValue : 1.0;
    CGFloat potentialEDR = (screen != nil) ? screen.maximumPotentialExtendedDynamicRangeColorComponentValue : 1.0;
    if (!isfinite(currentEDR) || currentEDR < 1.0) {
        currentEDR = 1.0;
    }
    if (!isfinite(potentialEDR) || potentialEDR < 1.0) {
        potentialEDR = 1.0;
    }
    CGFloat maxEDR = fmax(currentEDR, potentialEDR);
    BOOL displaySupportsHDR = (maxEDR > 1.01);
    BOOL stateChanged = NO;
    BOOL wantsEDR = NO;
    void (^handler)(BOOL, CGFloat) = nil;

    @synchronized (self) {
        BOOL displayHDRChanged = (_isDisplayHDRActive != displaySupportsHDR);
        BOOL edrHeadroomChanged = fabs(_displayEDRHeadroom - maxEDR) > 0.05;
        if (displayHDRChanged || edrHeadroomChanged) {
            _isDisplayHDRActive = displaySupportsHDR;
            _displayEDRHeadroom = maxEDR;
            if (displayHDRChanged || (_isStreamHDR && displaySupportsHDR && edrHeadroomChanged)) {
                stateChanged = YES;
            }
        }
        wantsEDR = (_isDisplayHDRActive && _isStreamHDR);
        handler = [_displayHDRStateDidChangeHandler copy];
    }

    void (^applyLayerEDR)(void) = ^{
        if (@available(macOS 14.0, *)) {
            if (self->_displayLayer.wantsExtendedDynamicRangeContent != wantsEDR) {
                [CATransaction begin];
                [CATransaction setDisableActions:YES];
                self->_displayLayer.wantsExtendedDynamicRangeContent = wantsEDR;
                [CATransaction commit];
            }
        }
    };
    if (NSThread.isMainThread) {
        applyLayerEDR();
    } else {
        dispatch_async(dispatch_get_main_queue(), applyLayerEDR);
    }

    if (notifyChange && stateChanged && handler != nil) {
        handler(displaySupportsHDR, maxEDR);
    }
}

- (BOOL)isDisplayHDRActive {
    @synchronized (self) {
        return _isDisplayHDRActive;
    }
}

- (CGFloat)displayEDRHeadroom {
    @synchronized (self) {
        return _displayEDRHeadroom;
    }
}

- (void (^)(BOOL, CGFloat))displayHDRStateDidChangeHandler {
    @synchronized (self) {
        return _displayHDRStateDidChangeHandler;
    }
}

- (void)setDisplayHDRStateDidChangeHandler:(void (^)(BOOL, CGFloat))displayHDRStateDidChangeHandler {
    @synchronized (self) {
        _displayHDRStateDidChangeHandler = [displayHDRStateDidChangeHandler copy];
    }
}

- (void)updateForStreamHDRState:(BOOL)isHDRStream {
    @synchronized (self) {
        _isStreamHDR = isHDRStream;
    }
    [self refreshDisplayEDRStateNotifyingChange:NO];
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self refreshDisplayEDRStateNotifyingChange:YES];
        });
    }
}

- (AVSampleBufferDisplayLayer *)displayLayer {
    return _displayLayer;
}

- (SFXVideoOrientation)videoOrientation {
    @synchronized (self) {
        return _videoOrientation;
    }
}

- (void)setVideoOrientation:(SFXVideoOrientation)videoOrientation {
    SFXVideoOrientation sanitized = (videoOrientation >= SFXVideoOrientationUp && videoOrientation <= SFXVideoOrientationLeft)
        ? videoOrientation
        : SFXVideoOrientationUp;
    BOOL changed = NO;
    @synchronized (self) {
        if (_videoOrientation != sanitized) {
            _videoOrientation = sanitized;
            changed = YES;
        }
    }
    if (!changed) {
        return;
    }
    if (NSThread.isMainThread) {
        [self updateDisplayLayerFrameWithLogName:@"SFXNativePlaybackView.setVideoOrientation"];
    } else {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self updateDisplayLayerFrameWithLogName:@"SFXNativePlaybackView.setVideoOrientation"];
        });
    }
}

- (void)layout {
    [super layout];

    [self updateDisplayLayerFrameWithLogName:@"SFXNativePlaybackView.layout"];
}

- (void)updateDisplayLayerFrameWithLogName:(NSString *)logName {
    CFTimeInterval start = SFXPerformanceNow();
    NSRect viewBounds = self.bounds;
    CGFloat width = NSWidth(viewBounds);
    CGFloat height = NSHeight(viewBounds);
    SFXVideoOrientation orientation = self.videoOrientation;
    BOOL swapsDimensions = SFXVideoOrientationSwapsDimensions(orientation);
    CGRect layerBounds = swapsDimensions
        ? CGRectMake(0.0, 0.0, height, width)
        : CGRectMake(0.0, 0.0, width, height);
    CGPoint center = CGPointMake(NSMidX(viewBounds), NSMidY(viewBounds));
    CGAffineTransform transform = SFXLayerAffineTransformForVideoOrientation(orientation);

    if (CGRectEqualToRect(_displayLayer.bounds, layerBounds)
        && CGPointEqualToPoint(_displayLayer.position, center)
        && CGAffineTransformEqualToTransform(_displayLayer.affineTransform, transform)) {
        return;
    }

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!CGAffineTransformEqualToTransform(_displayLayer.affineTransform, transform)) {
        _displayLayer.affineTransform = CGAffineTransformIdentity;
        _displayLayer.bounds = layerBounds;
        _displayLayer.position = center;
        _displayLayer.affineTransform = transform;
    } else {
        _displayLayer.bounds = layerBounds;
        _displayLayer.position = center;
    }
    [CATransaction commit];
    if (SFXIsDebugTelemetryEnabled()) {
        atomic_fetch_add_explicit(&_diagLayoutCount, 1, memory_order_relaxed);
    }
    SFXLogIfSlow(logName, start, 8);
}

- (void)resetDiagnosticLayoutCount {
    atomic_store_explicit(&_diagLayoutCount, 0, memory_order_relaxed);
}

- (NSUInteger)diagnosticLayoutCount {
    return atomic_load_explicit(&_diagLayoutCount, memory_order_relaxed);
}

- (void)flush {
    CFTimeInterval start = SFXPerformanceNow();
    [_displayLayer flushAndRemoveImage];
    @synchronized (self) {
        _displayImageRemovalCount += 1;
    }
    SFXLogIfSlow(@"SFXNativePlaybackView.flush", start, 16);
}

- (NSUInteger)displayImageRemovalCount {
    @synchronized (self) {
        return _displayImageRemovalCount;
    }
}

@end

@implementation SFXNativePlaybackFrameSnapshot {
    CVPixelBufferRef _pixelBuffer;
}

- (instancetype)initWithPixelBuffer:(CVPixelBufferRef)pixelBuffer {
    self = [super init];
    if (self == nil) {
        return nil;
    }

    _pixelBuffer = CVPixelBufferRetain(pixelBuffer);
    return self;
}

- (void)dealloc {
    if (_pixelBuffer != NULL) {
        CVPixelBufferRelease(_pixelBuffer);
        _pixelBuffer = NULL;
    }
}

- (CVPixelBufferRef)pixelBuffer {
    return _pixelBuffer;
}

- (NSInteger)width {
    return SFXDisplayVideoWidthForPixelBuffer(_pixelBuffer);
}

- (NSInteger)height {
    return SFXDisplayVideoHeightForPixelBuffer(_pixelBuffer);
}

@end
