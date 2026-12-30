#import <Foundation/Foundation.h>

@class AVAudioEngine;

NS_ASSUME_NONNULL_BEGIN

/// One local file, one graph. Control calls are serialized by SpatialAudioChannel.
@interface NovaSpatialPreview : NSObject
- (nullable instancetype)initWithURL:(NSURL *)url NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
- (BOOL)startWithSettings:(NSArray<NSNumber *> *)settings
               completion:(void (^)(void))completion NS_SWIFT_NAME(start(settings:completion:));
- (void)configure:(NSArray<NSNumber *> *)settings;
- (void)stop;

@property(nonatomic, readonly, nullable) AVAudioEngine *engine;
@property(nonatomic, readonly) BOOL playing;
@property(nonatomic, readonly) BOOL processing;
@property(nonatomic, readonly) BOOL unsupported;
@property(nonatomic, readonly) BOOL failed;
@property(nonatomic, readonly) BOOL inputLost;
@property(nonatomic, readonly) unsigned underruns;
@property(nonatomic, readonly) NSInteger rate;
@property(nonatomic, readonly) unsigned channels;
@end

NS_ASSUME_NONNULL_END
