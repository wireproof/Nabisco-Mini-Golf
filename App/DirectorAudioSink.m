#import "DirectorAudioSink.h"
@interface DirectorAudioSink ()
@property(nonatomic,strong) NSMutableDictionary<NSNumber *, AVAudioPlayer *> *players;
@property(nonatomic,strong) NSMutableArray<NSDictionary<NSString *, NSNumber *> *> *finished;
@property(nonatomic,strong) NSLock *lock;
@property(nonatomic,strong) NSMutableDictionary<NSNumber *, NSNumber *> *generations;
@property(nonatomic,strong) NSMutableSet<NSNumber *> *paused;
@property(nonatomic) BOOL suspended;
@property(nonatomic) int testStarted;
@property(nonatomic) int testFailed;
@property(nonatomic) int testFinished;
@end
@implementation DirectorAudioSink
- (instancetype)init { if ((self=[super init])) { _players=[NSMutableDictionary dictionary]; _finished=[NSMutableArray array]; _lock=[NSLock new]; _generations=[NSMutableDictionary dictionary]; _paused=[NSMutableSet set]; } return self; }
- (void)finishedChannel:(NSNumber *)key generation:(NSNumber *)generation { [self.lock lock]; [self.finished addObject:@{@"channel":key,@"generation":generation}]; [self.lock unlock]; }
- (NSArray<NSDictionary<NSString *, NSNumber *> *> *)drainFinished { [self.lock lock]; NSArray *copy=[self.finished copy]; [self.finished removeAllObjects]; [self.lock unlock]; return copy; }
- (void)playChannel:(int)channel data:(NSData *)data format:(NSString *)format loops:(int)loops volume:(int)volume generation:(uint64_t)generation {
    NSAssert([NSThread isMainThread], @"DirectorAudioSink must be driven on main queue");
    NSNumber *key=@(channel); [self.players[key] stop]; [self.players removeObjectForKey:key]; [self.paused removeObject:key]; self.generations[key]=@(generation);
    NSError *error=nil; AVAudioPlayer *p=[[AVAudioPlayer alloc] initWithData:data error:&error];
    if (!p) { [self.lock lock]; self.testFailed++; [self.lock unlock]; NSLog(@"AUDIO failed channel=%d bytes=%lu format=%@ error=%@",channel,(unsigned long)data.length,format,error); [self finishedChannel:key generation:@(generation)]; return; }
    p.delegate=self; p.numberOfLoops=(loops==0 ? -1 : MAX(0,loops-1)); p.volume=MAX(0,MIN(255,volume))/255.0f; self.players[key]=p;
    BOOL prepared=[p prepareToPlay]; BOOL started=prepared && (self.suspended || [p play]); if(started && self.suspended) [self.paused addObject:key]; NSLog(@"AUDIO play channel=%d bytes=%lu format=%@ loops=%d volume=%d accepted=%@ duration=%.3f",channel,(unsigned long)data.length,format,loops,volume,started?@"YES":@"NO",p.duration);
    [self.lock lock]; if(started && !self.suspended) self.testStarted++; else if(!started) self.testFailed++; [self.lock unlock];
    if (!started) { [self.players removeObjectForKey:key]; [self finishedChannel:key generation:@(generation)]; }
}
- (void)stopChannel:(int)channel { NSNumber *key=@(channel); [self.players[key] stop]; [self.players removeObjectForKey:key]; [self.generations removeObjectForKey:key]; [self.paused removeObject:key]; }
- (void)setChannel:(int)channel volume:(int)volume { self.players[@(channel)].volume=MAX(0,MIN(255,volume))/255.0f; }
- (void)pauseAll { NSAssert([NSThread isMainThread], @"main queue only"); self.suspended=YES; for(NSNumber *key in self.players) { AVAudioPlayer *p=self.players[key]; if(p.isPlaying) { [self.paused addObject:key]; [p pause]; } } }
- (void)resumeAll { NSAssert([NSThread isMainThread], @"main queue only"); self.suspended=NO; for(NSNumber *key in self.paused) {
    AVAudioPlayer *player=self.players[key]; if (!player) continue;
    BOOL started=[player play]; [self.lock lock]; if(started) self.testStarted++; else self.testFailed++; [self.lock unlock];
    if(!started) { NSNumber *generation=self.generations[key]; [self.players removeObjectForKey:key]; [self.generations removeObjectForKey:key]; if(generation) [self finishedChannel:key generation:generation]; }
} [self.paused removeAllObjects]; }
- (void)stopAll { NSAssert([NSThread isMainThread], @"main queue only"); for(AVAudioPlayer *p in self.players.allValues) [p stop]; self.suspended=NO; [self.players removeAllObjects]; [self.generations removeAllObjects]; [self.paused removeAllObjects]; [self.lock lock]; [self.finished removeAllObjects]; [self.lock unlock]; }
- (void)audioPlayerDidFinishPlaying:(AVAudioPlayer *)player successfully:(BOOL)flag {
    NSNumber *key=[[self.players allKeysForObject:player] firstObject]; if (!key)return;
    [self.lock lock]; self.testFinished++; [self.lock unlock];
    NSNumber *generation=self.generations[key]; [self.generations removeObjectForKey:key]; [self.players removeObjectForKey:key]; NSLog(@"AUDIO finished channel=%@ successfully=%@",key,flag?@"YES":@"NO"); [self finishedChannel:key generation:generation];
}
- (NSString *)testCounts { [self.lock lock]; NSString *v=[NSString stringWithFormat:@"audioStarted=%d;audioFailed=%d;audioFinished=%d",self.testStarted,self.testFailed,self.testFinished]; [self.lock unlock]; return v; }
- (void)audioPlayerDecodeErrorDidOccur:(AVAudioPlayer *)player error:(NSError *)error {
    NSNumber *key=[[self.players allKeysForObject:player] firstObject]; if (!key)return;
    NSNumber *generation=self.generations[key]; [self.generations removeObjectForKey:key]; [self.players removeObjectForKey:key]; NSLog(@"AUDIO decode-error channel=%@ error=%@",key,error); [self finishedChannel:key generation:generation];
}
@end
