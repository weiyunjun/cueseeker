#import <Foundation/Foundation.h>
#include <stdint.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSString * const SFXASSRenderingErrorDomain;

typedef NS_ENUM(NSInteger, SFXASSRenderingErrorCode) {
    SFXASSRenderingErrorInvalidInput = 1,
    SFXASSRenderingErrorDependencyUnavailable = 2,
    SFXASSRenderingErrorLoadFailed = 3,
    SFXASSRenderingErrorRenderFailed = 4,
    SFXASSRenderingErrorPNGWriteFailed = 5
};

@interface SFXASSRenderOutput : NSObject

@property (nonatomic, copy, readonly) NSData *rgbaData;
@property (nonatomic, readonly) NSInteger width;
@property (nonatomic, readonly) NSInteger height;
@property (nonatomic, readonly) NSInteger stride;
@property (nonatomic, readonly) NSInteger imageCount;
@property (nonatomic, readonly) BOOL changed;

- (instancetype)init NS_UNAVAILABLE;
- (BOOL)writePNGToPath:(NSString *)path error:(NSError **)error
    NS_SWIFT_NAME(writePNG(toPath:));

@end

@interface SFXASSCroppedRenderOutput : NSObject

@property (nonatomic, copy, readonly) NSData *rgbaData;
@property (nonatomic, readonly) NSInteger width;
@property (nonatomic, readonly) NSInteger height;
@property (nonatomic, readonly) NSInteger stride;
@property (nonatomic, readonly) NSInteger destinationX;
@property (nonatomic, readonly) NSInteger destinationY;
@property (nonatomic, readonly) NSInteger frameWidth;
@property (nonatomic, readonly) NSInteger frameHeight;
@property (nonatomic, readonly) NSInteger imageCount;
@property (nonatomic, readonly) BOOL changed;
@property (nonatomic, readonly) NSInteger unchangedFromMilliseconds;
@property (nonatomic, readonly) NSInteger unchangedUntilMilliseconds;
@property (nonatomic, readonly) NSInteger activeEventSetFromMilliseconds;
@property (nonatomic, readonly) NSInteger activeEventSetUntilMilliseconds;

- (instancetype)init NS_UNAVAILABLE;

@end

typedef NSString * _Nonnull (^SFXASSScriptRewriterBlock)(NSString * _Nonnull scriptChunk);
typedef NSArray<NSString *> * _Nullable (^SFXASSWindowEventLinesProviderBlock)(
    NSInteger windowStartMilliseconds,
    NSInteger windowEndMilliseconds,
    NSError * _Nullable * _Nullable error
);

@interface SFXASSRendererSession : NSObject

@property (nonatomic, copy, readonly) NSString *sourcePath;
@property (nonatomic, readonly) NSInteger frameWidth;
@property (nonatomic, readonly) NSInteger frameHeight;
@property (nonatomic, readonly) NSInteger storageWidth;
@property (nonatomic, readonly) NSInteger storageHeight;

- (instancetype)init NS_UNAVAILABLE;
- (nullable instancetype)initWithASSFileAtPath:(NSString *)path
                                    frameWidth:(NSInteger)frameWidth
                                   frameHeight:(NSInteger)frameHeight
                                         error:(NSError **)error
    NS_SWIFT_NAME(init(assFileAtPath:frameWidth:frameHeight:));

- (nullable instancetype)initWithASSFileAtPath:(NSString *)path
                                    frameWidth:(NSInteger)frameWidth
                                   frameHeight:(NSInteger)frameHeight
                                scriptRewriter:(nullable SFXASSScriptRewriterBlock)scriptRewriter
                                         error:(NSError **)error
    NS_SWIFT_NAME(init(assFileAtPath:frameWidth:frameHeight:scriptRewriter:));

- (nullable instancetype)initWithASSScript:(NSString *)script
                          sourceIdentifier:(NSString *)sourceIdentifier
                                frameWidth:(NSInteger)frameWidth
                               frameHeight:(NSInteger)frameHeight
                                     error:(NSError **)error
    NS_SWIFT_NAME(init(assScript:sourceIdentifier:frameWidth:frameHeight:));

- (nullable instancetype)initWithASSScript:(NSString *)script
                          sourceIdentifier:(NSString *)sourceIdentifier
                                frameWidth:(NSInteger)frameWidth
                               frameHeight:(NSInteger)frameHeight
                              storageWidth:(NSInteger)storageWidth
                             storageHeight:(NSInteger)storageHeight
                                     error:(NSError **)error
    NS_SWIFT_NAME(init(assScript:sourceIdentifier:frameWidth:frameHeight:storageWidth:storageHeight:));

- (nullable instancetype)initWithASSHeader:(NSString *)headerScript
                          sourceIdentifier:(NSString *)sourceIdentifier
                                frameWidth:(NSInteger)frameWidth
                               frameHeight:(NSInteger)frameHeight
                  windowEventLinesProvider:(SFXASSWindowEventLinesProviderBlock)windowEventLinesProvider
                                     error:(NSError **)error
    NS_SWIFT_NAME(init(assHeader:sourceIdentifier:frameWidth:frameHeight:windowEventLinesProvider:));

- (nullable instancetype)initWithASSHeader:(NSString *)headerScript
                          sourceIdentifier:(NSString *)sourceIdentifier
                                frameWidth:(NSInteger)frameWidth
                               frameHeight:(NSInteger)frameHeight
                              storageWidth:(NSInteger)storageWidth
                             storageHeight:(NSInteger)storageHeight
                  windowEventLinesProvider:(SFXASSWindowEventLinesProviderBlock)windowEventLinesProvider
                                     error:(NSError **)error
    NS_SWIFT_NAME(init(assHeader:sourceIdentifier:frameWidth:frameHeight:storageWidth:storageHeight:windowEventLinesProvider:));

- (nullable SFXASSRenderOutput *)renderFrameAtTimestampMilliseconds:(NSInteger)timestampMilliseconds
                                                              error:(NSError **)error
    NS_SWIFT_NAME(renderFrame(atTimestampMilliseconds:));

- (nullable SFXASSCroppedRenderOutput *)renderCroppedImageAtTimestampMilliseconds:(NSInteger)timestampMilliseconds
                                                                            error:(NSError **)error
    NS_SWIFT_NAME(renderCroppedImage(atTimestampMilliseconds:));

- (BOOL)updateFrameWidth:(NSInteger)frameWidth
             frameHeight:(NSInteger)frameHeight;

- (BOOL)updateFrameWidth:(NSInteger)frameWidth
             frameHeight:(NSInteger)frameHeight
            storageWidth:(NSInteger)storageWidth
           storageHeight:(NSInteger)storageHeight;

- (void)close;

@end

@interface SFXASSRenderer : NSObject

+ (NSString *)libassVersionString;

+ (void)warmUpFontEnvironment;
+ (void)invalidateFontEnvironmentPool;

+ (nullable SFXASSRenderOutput *)renderASSFileAtPath:(NSString *)path
                                          frameWidth:(NSInteger)frameWidth
                                         frameHeight:(NSInteger)frameHeight
                               timestampMilliseconds:(NSInteger)timestampMilliseconds
                                               error:(NSError **)error
    NS_SWIFT_NAME(renderASSFile(atPath:frameWidth:frameHeight:timestampMilliseconds:));

@end

NS_ASSUME_NONNULL_END
