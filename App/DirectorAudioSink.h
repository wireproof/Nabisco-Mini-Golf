#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
NS_ASSUME_NONNULL_BEGIN
@interface DirectorAudioSink : NSObject <AVAudioPlayerDelegate>
- (void)playChannel:(int)channel data:(NSData *)data format:(NSString *)format loops:(int)loops volume:(int)volume generation:(uint64_t)generation;
- (void)stopChannel:(int)channel;
- (void)setChannel:(int)channel volume:(int)volume;
- (NSArray<NSDictionary<NSString *, NSNumber *> *> *)drainFinished;
- (void)pauseAll;
- (void)resumeAll;
- (void)stopAll;
- (NSString *)testCounts;
@end
NS_ASSUME_NONNULL_END
