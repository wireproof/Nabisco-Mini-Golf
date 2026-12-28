#import <UIKit/UIKit.h>
NS_ASSUME_NONNULL_BEGIN
/// Research integration bridge. All methods except immutable values are called on one serial worker queue.
@interface DirectorCore : NSObject
- (BOOL)loadMovie:(NSString *)movie cast:(NSString *)cast key:(NSString *)key error:(NSError **)error;
- (nullable UIImage *)tick;
- (nullable UIImage *)tickAndRender:(BOOL)render;
- (void)mouseDownX:(int)x y:(int)y;
- (void)mouseMoveX:(int)x y:(int)y;
- (void)mouseUpX:(int)x y:(int)y;
- (void)pause;
- (void)resume;
- (void)close;
@property(nonatomic, readonly) NSString *status;
@property(nonatomic, readonly) int currentFrame;
@property(nonatomic, readonly) NSString *testTelemetry;
@end
NS_ASSUME_NONNULL_END
