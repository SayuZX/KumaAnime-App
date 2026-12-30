#import <Flutter/Flutter.h>

NS_ASSUME_NONNULL_BEGIN

@interface NChatCallPicture : NSObject
- (instancetype)initWithController:(FlutterViewController *)controller;
@property(nonatomic, readonly) BOOL supported;
- (void)setTexture:(nullable NSNumber *)texture NS_SWIFT_NAME(setTexture(_:));
- (BOOL)enter;
- (void)stop;
@end

NS_ASSUME_NONNULL_END
