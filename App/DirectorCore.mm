#import "DirectorCore.h"
#import <ImageIO/ImageIO.h>
#import <CommonCrypto/CommonDigest.h>
#import "DirectorAudioSink.h"
#include "compositor.hpp"
#include <atomic>
#include <cstring>
#undef TRUE
#undef FALSE
#include <algorithm>
#include <memory>
#include <optional>
#include "PuttGesture.hpp"
#include "IceEffectTransparency.hpp"
#include "libreshockwave/chunks/cast_member_chunk.hpp"
#include <mutex>
#include <string>
#include <vector>
#include "libreshockwave/director_file.hpp"
#include "libreshockwave/bitmap/bitmap.hpp"
#include "libreshockwave/player/player.hpp"
#include "libreshockwave/player/input_handler.hpp"
#include "libreshockwave/player/cast/cast_lib_manager.hpp"
#include "libreshockwave/player/render/pipeline/frame_snapshot.hpp"
#include "libreshockwave/lingo/vm/lingo_vm.hpp"
#include "libreshockwave/player/audio/queued_audio_backend.hpp"
using namespace libreshockwave;
static NSString *digest256(NSData *data) { unsigned char d[CC_SHA256_DIGEST_LENGTH]; CC_SHA256(data.bytes,(CC_LONG)data.length,d); NSMutableString *s=[NSMutableString stringWithCapacity:64]; for(int i=0;i<CC_SHA256_DIGEST_LENGTH;i++) [s appendFormat:@"%02x",d[i]]; return s; }
static UIImage *bitmapImage(const bitmap::Bitmap& bitmap) {
    const auto& p=bitmap.pixels(); NSMutableData *data=[NSMutableData dataWithLength:p.size()*4]; uint8_t *rgba=(uint8_t*)data.mutableBytes;
    for(size_t i=0;i<p.size();i++){uint32_t v=p[i];rgba[i*4]=(v>>16)&255;rgba[i*4+1]=(v>>8)&255;rgba[i*4+2]=v&255;rgba[i*4+3]=(v>>24)&255;}
    CGDataProviderRef provider=CGDataProviderCreateWithCFData((__bridge CFDataRef)data); CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB(); CGImageRef cg=CGImageCreate(bitmap.width(),bitmap.height(),8,32,bitmap.width()*4,cs,kCGImageAlphaLast | kCGBitmapByteOrder32Big,provider,nullptr,false,kCGRenderingIntentDefault);
    UIImage *image=[UIImage imageWithCGImage:cg]; CGImageRelease(cg); CGColorSpaceRelease(cs); CGDataProviderRelease(provider); return image;
}
static std::optional<bitmap::Bitmap> decodeJPEG(const std::vector<uint8_t>& bytes) {
    CFDataRef data=CFDataCreate(kCFAllocatorDefault,bytes.data(),bytes.size());
    CGImageSourceRef source=CGImageSourceCreateWithData(data,nullptr); CFRelease(data);
    if (!source) return std::nullopt;
    CGImageRef img=CGImageSourceCreateImageAtIndex(source,0,nullptr); CFRelease(source);
    if (!img) return std::nullopt;
    size_t w=CGImageGetWidth(img), h=CGImageGetHeight(img);
    if (!w || !h || w>8192 || h>8192) {CGImageRelease(img); return std::nullopt;}
    std::vector<uint8_t> px(w*h*4); CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx=CGBitmapContextCreate(px.data(),w,h,8,w*4,cs,kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);CGColorSpaceRelease(cs);
    if(!ctx){CGImageRelease(img);return std::nullopt;}
    CGContextDrawImage(ctx,CGRectMake(0,0,w,h),img);CGContextRelease(ctx);CGImageRelease(img);
    bitmap::Bitmap result((int)w,(int)h,32);for(size_t i=0;i<w*h;i++)result.setPixelRGBA((int)(i%w),(int)(i/w),px[4*i],px[4*i+1],px[4*i+2],px[4*i+3]);return result;
}
@implementation DirectorCore {
    std::unique_ptr<player::audio::QueuedAudioBackend> _audio;
    std::unique_ptr<player::Player> _player;
    DirectorAudioSink *_sink;
    NSString *_status;
    BOOL _paused;
    BOOL _useIceEffectFix;
    int _iceFixedThisFrame;
    int _iceFixedTotal;
    BOOL _hdEnabled, _hdMatched;
    dispatch_queue_t _hdQueue;
    NSLock *_hdLock;
    UIImage *_hdImage;
    std::shared_ptr<const std::vector<std::uint32_t>> _hdPixels;
    std::atomic<bool> _hdPending;
    std::atomic<unsigned long long> _hdGeneration;
    std::atomic<int> _hdPresented;
    std::optional<PuttGesture> _putt;
    bool _puttDown;
    bool _puttReleasePending;
    int _puttReleaseTicks;
    int _chargeTicks;
    double _maxForce;
#if DEBUG
    int _testShotTicks;
    int _testShotX;
    int _testShotY;
    BOOL _testShotArmed;
    BOOL _testShotSuppressUp;
#endif
}
- (instancetype)init { if ((self=[super init])) { _hdPending.store(false); _hdGeneration.store(0); _hdPresented.store(0); } return self; }
- (BOOL)loadMovie:(NSString *)movie cast:(NSString *)cast key:(NSString *)key error:(NSError **)error {
    try {
        NSString *name=movie.lastPathComponent.lowercaseString;
        _useIceEffectFix=[name isEqualToString:@"director-funfruits-movie.dcr"] || [name isEqualToString:@"director-ritz-movie.dcr"] || [name isEqualToString:@"director-candy-movie.dcr"];
        NSData *md=[NSData dataWithContentsOfFile:movie]; NSData *cd=[NSData dataWithContentsOfFile:cast];
        if(!md || !cd) throw std::runtime_error("Movie or cast file missing");
        _hdEnabled=NO; _hdMatched=NO; _hdGeneration.fetch_add(1); _hdPresented.store(0); _hdPending.store(false); _hdPixels.reset();
        if ([digest256(md) isEqualToString:@"6215978c9bdcd395968e5045c8bc45187bcad8672a6543eaa388fa94386a810a"]) {
            NSString *path=[[NSBundle mainBundle] pathForResource:@"minimini-hole1-4x" ofType:@"argb32"];
            NSData *raw=path?[NSData dataWithContentsOfFile:path]:nil;
            if (raw && raw.length==2096u*1400u*4u && [digest256(raw) isEqualToString:@"a6b8c0cc515af2137a3c371221dad94bd71049f3c9fec65d91ccf8648854277b"]) {
                auto pixels=std::make_shared<std::vector<std::uint32_t>>(raw.length/4); std::memcpy(pixels->data(),raw.bytes,raw.length); _hdPixels=pixels;
                _hdQueue=dispatch_queue_create("com.wireproof.minigolf.4x",DISPATCH_QUEUE_SERIAL); _hdLock=[NSLock new]; _hdImage=nil; _hdEnabled=YES;
            }
        }
        static std::once_flag decoderOnce; std::call_once(decoderOnce, [] { DirectorFile::setJpegDecoder(decodeJPEG); });
        auto data=std::vector<uint8_t>((const uint8_t*)md.bytes,(const uint8_t*)md.bytes+md.length);
        auto castData=std::vector<uint8_t>((const uint8_t*)cd.bytes,(const uint8_t*)cd.bytes+cd.length);
        auto file=DirectorFile::load(data);_audio=std::make_unique<player::audio::QueuedAudioBackend>();_sink=[DirectorAudioSink new];_player=std::make_unique<player::Player>(file);_player->setAudioBackend(_audio.get());
        _player->setExternalParams({{"sw1","https://example.invalid"},{"sw2",key.UTF8String}});
        int count=0; for(const auto& [number,lib]:_player->castLibManager().castLibs())if(lib&&lib->isExternal()&&lib->setExternalData(castData))++count;
        if(count != 1) throw std::runtime_error("Expected exactly one external cast");
        _player->vm().setTickDeadlineMs(300);_player->play();_paused=NO;_status=@"Loaded";return YES;
    } catch(const std::exception& e) { [self close]; if(error)*error=[NSError errorWithDomain:@"EngineHost" code:1 userInfo:@{NSLocalizedDescriptionKey:[NSString stringWithUTF8String:e.what()]}];return NO; }
}
- (void)drainAudio {
    if (!_audio) return;
    for (NSDictionary *event in [_sink drainFinished]) { NSNumber *channel=event[@"channel"], *generation=event[@"generation"]; _audio->notifyStopped(channel.intValue,generation.unsignedLongLongValue); NSLog(@"AUDIO completion channel=%@ generation=%@ playing=%@",channel,generation,_audio->isPlaying(channel.intValue)?@"YES":@"NO"); }
    DirectorAudioSink *sink=_sink;
    for (const auto &c : _audio->pendingCommands()) {
        int channel=c.channel_num, volume=c.volume, loops=c.loop_count; uint64_t generation=c.generation;
        if(c.action=="play" && c.audio_data) {
            NSData *data=[NSData dataWithBytes:c.audio_data->data() length:c.audio_data->size()];
            NSString *format=c.format ? [NSString stringWithUTF8String:c.format->c_str()] : @"unknown";
            NSLog(@"AUDIO queued channel=%d bytes=%lu format=%@ loops=%d volume=%d",channel,(unsigned long)data.length,format,loops,volume);
            dispatch_async(dispatch_get_main_queue(),^{[sink playChannel:channel data:data format:format loops:loops volume:volume generation:generation];});
        } else if(c.action=="stop") { dispatch_async(dispatch_get_main_queue(),^{[sink stopChannel:channel];}); }
        else if(c.action=="volume") { dispatch_async(dispatch_get_main_queue(),^{[sink setChannel:channel volume:volume];}); }
    }
    _audio->drainPending();
}
- (UIImage *)tick { return [self tickAndRender:YES]; }
- (UIImage *)tickAndRender:(BOOL)render {
    if(!_player || _paused)return nil;
    try {
        [self drainAudio];
        if (_putt && _puttDown) _player->vm().setGlobal("putterForce", lingo::Datum::of(_putt->force()));
        (void)_player->tick();
        if (_putt && _puttDown && _puttReleasePending) {
            auto current=_player->vm().getGlobal("player"); int index=current.isNumber()?current.intValue():1;
            auto state=_player->vm().getGlobal("ballState");
            if(state.isList() && index>0 && index<=state.listValue().count()) state=state.listValue().getAt(index);
            bool ready=state.isSymbol() && state.asSymbol()->name=="drawback";
            if(ready || ++_puttReleaseTicks>=12) {
                _player->vm().setGlobal("putterForce",lingo::Datum::of(ready ? _putt->force() : 0));
                _player->inputHandler().onMouseUp(_putt->targetX(),_putt->targetY());
                _putt.reset();_puttDown=false;_puttReleasePending=false;
            }
        }
#if DEBUG
        if (_testShotArmed && --_testShotTicks == 0) { _player->inputHandler().onMouseUp(_testShotX,_testShotY); _testShotArmed=NO; }
#endif
        auto force=_player->vm().getGlobal("putterForce"); if(force.isNumber() && force.floatValue()>0) { ++_chargeTicks; _maxForce=std::max(_maxForce,static_cast<double>(force.floatValue())); } [self drainAudio]; auto snapshot=_player->frameSnapshot(); if(!render) return nil;
        _iceFixedThisFrame=0;
        if (_useIceEffectFix) {
            for (auto &sprite : snapshot.sprites) {
                auto member=sprite.castMember(); auto baked=sprite.bakedBitmap();
                if (!member || !baked || sprite.ink()!=36 || baked->bitDepth()!=8) continue;
                const auto &name=member->name();
                bool effect=(name=="cb"||name=="cb3"||name=="cb4"||name=="cb6"||name=="cb7"||name=="cb8"||name=="cbr"||name=="hole1_beamsprayl"||name=="large blast r"||name=="medium blast r"||name=="small blast r"||name=="ice blast r"||name=="ice blast 2 r"||name=="trail 1 r"||name=="trail 2 r"||name=="Ice Gun Blast Trails");
                if (!effect) continue;
                const int w=baked->width(),h=baked->height(); if(w<=0||h<=0||w>200||h>200) continue;
                int keyEdges=0,totalEdges=0; const auto &pixels=baked->pixels();
                for(int y=0;y<h;y++) for(int x=0;x<w;x++) if(x==0||y==0||x==w-1||y==h-1) { ++totalEdges; if((pixels[static_cast<size_t>(y*w+x)]&0x00ffffffu)==0x00976467u) ++keyEdges; }
                if(keyEdges*2<=totalEdges) continue;
                auto copy=std::make_shared<bitmap::Bitmap>(*baked);
                if(removeIceEffectEdgeKey(copy->pixels(),w,h)>0) { sprite=sprite.withBakedBitmap(copy); ++_iceFixedThisFrame; ++_iceFixedTotal; }
            }
        }
        auto bitmap=snapshot.renderFrame();auto& p=bitmap.pixels();
#if DEBUG
        static int pinkReports=0;
        int pinkCount=0;
        for (int y=80; y<210 && y<bitmap.height(); ++y) for (int x=180; x<520 && x<bitmap.width(); ++x)
            if ((p[static_cast<size_t>(y*bitmap.width()+x)] & 0x00ffffffu)==0x00976467u) ++pinkCount;
        if (pinkCount>300 && pinkReports++<8) {
            NSLog(@"ICE_PINK pixels=%d",pinkCount);
            for (const auto &s : snapshot.sprites) {
                auto m=s.castMember(); auto b=s.bakedBitmap();
                if (m && b && s.x()<520 && s.x()+b->width()>180 && s.y()<210 && s.y()+b->height()>80 && b->width()<250 && b->height()<250)
                    NSLog(@"ICE_SPRITE name=%s ink=%d depth=%d x=%d y=%d w=%d h=%d",m->name().c_str(),s.ink(),b->bitDepth(),s.x(),s.y(),b->width(),b->height());
            }
        }
#endif
        if (_hdEnabled) {
            auto prepared=std::make_shared<const hdproof::PreparedMaskFrame>(hdproof::prepareMaskFrame(snapshot,bitmap));
            if (prepared->matched) {
                _hdMatched=YES;
                if (!_hdPending.exchange(true)) {
                    auto pixels=_hdPixels; auto generation=_hdGeneration.load();
                    dispatch_async(_hdQueue, ^{ @autoreleasepool {
                        try { auto output=hdproof::renderMaskFrame(*prepared,*pixels); UIImage *frame=bitmapImage(output);
                            [self->_hdLock lock]; if(self->_hdGeneration.load()==generation){self->_hdImage=frame; self->_hdPresented.fetch_add(1);} [self->_hdLock unlock];
                        } catch(const std::exception& e) { NSLog(@"4x presentation: %s",e.what()); }
                        self->_hdPending.store(false);
                    }});
                }
                [_hdLock lock]; UIImage *image=_hdImage; [_hdLock unlock];
                if (image) return image;
            } else if (_hdMatched) {
                _hdMatched=NO; _hdGeneration.fetch_add(1); [_hdLock lock]; _hdImage=nil; [_hdLock unlock];
            }
        }
        size_t n=p.size();NSMutableData *data=[NSMutableData dataWithLength:n*4];uint8_t *rgba=(uint8_t*)data.mutableBytes;
        for(size_t i=0;i<n;i++){uint32_t v=p[i];rgba[i*4]=(v>>16)&255;rgba[i*4+1]=(v>>8)&255;rgba[i*4+2]=v&255;rgba[i*4+3]=(v>>24)&255;}
        CGDataProviderRef provider=CGDataProviderCreateWithCFData((__bridge CFDataRef)data);CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();CGImageRef cg=CGImageCreate(bitmap.width(),bitmap.height(),8,32,bitmap.width()*4,cs,kCGImageAlphaLast | kCGBitmapByteOrder32Big,provider,nullptr,false,kCGRenderingIntentDefault);
        UIImage *image=[UIImage imageWithCGImage:cg];CGImageRelease(cg);CGColorSpaceRelease(cs);CGDataProviderRelease(provider);return image;
    } catch(const std::exception& e){_status=[NSString stringWithUTF8String:e.what()];return nil;}
}
- (void)mouseDownX:(int)x y:(int)y {
    _chargeTicks=0; _maxForce=0;
    if(!_player) return;
    auto &vm = _player->vm();
    auto current = vm.getGlobal("player"); int index = current.isNumber() ? current.intValue() : 1;
    auto state = vm.getGlobal("ballState");
    if (state.isList() && index > 0 && index <= state.listValue().count()) state = state.listValue().getAt(index);
    auto h = vm.getGlobal("ballh"), v = vm.getGlobal("ballv");
    if (h.isList() && index > 0 && index <= h.listValue().count()) h = h.listValue().getAt(index);
    if (v.isList() && index > 0 && index <= v.listValue().count()) v = v.listValue().getAt(index);
    auto card=vm.getGlobal("scoreCardFlag"), help=vm.getGlobal("helpFlag");
    if (state.isSymbol() && state.asSymbol()->name == "aim" && h.isNumber() && v.isNumber()
        && (!card.isNumber() || card.intValue() == 0) && (!help.isNumber() || help.intValue() == 0)
        && std::hypot(x-h.floatValue(),y-v.floatValue()) <= 42.0) {
        _putt.emplace(PuttGesture{double(x),double(y),double(h.floatValue()),double(v.floatValue())});
        _puttDown = false; _puttReleasePending=false; _puttReleaseTicks=0; return;
    }
#if DEBUG
    const char *ticks=std::getenv("GOLF_TEST_FIXED_SHOT_TICKS");
    auto debugState=_player->vm().getGlobal("ballState");
    if (debugState.isList() && debugState.listValue().count()>0) debugState=debugState.listValue().getAt(1);
    if (ticks && debugState.isSymbol() && debugState.asSymbol()->name=="aim") {
        int n=std::atoi(ticks); if(n>0 && n<100) {_testShotTicks=n;_testShotX=x;_testShotY=y;_testShotArmed=YES;_testShotSuppressUp=YES;}
    }
#endif
    _player->inputHandler().onMouseDown(x,y);
}
- (void)mouseMoveX:(int)x y:(int)y {
    if (!_player) return;
    if (_putt) {
        _putt->update(x,y);
        if (!_putt->dragging) return;
        int tx=_putt->targetX(), ty=_putt->targetY();
        _player->inputHandler().onMouseMove(tx,ty);
        if (!_puttDown) { _player->inputHandler().onMouseDown(tx,ty); _puttDown=true; }
        return;
    }
    _player->inputHandler().onMouseMove(x,y);
}
- (void)mouseUpX:(int)x y:(int)y {
    if (_putt) {
        if (_player && _puttDown) {
            _putt->update(x,y);
            int tx=_putt->targetX(), ty=_putt->targetY();
            _player->inputHandler().onMouseMove(tx,ty);
            _puttReleasePending=true; _puttReleaseTicks=0;
        } else { _putt.reset(); _puttDown=false; }
        return;
    }
#if DEBUG
    if(_testShotSuppressUp) {_testShotSuppressUp=NO;return;}
#endif
    if(_player)_player->inputHandler().onMouseUp(x,y);
}
- (void)pause { if(!_player||_paused)return; _paused=YES;_player->pause();DirectorAudioSink *sink=_sink;dispatch_async(dispatch_get_main_queue(),^{[sink pauseAll];}); }
- (void)resume { if(!_player||!_paused)return;_player->resume();_paused=NO;DirectorAudioSink *sink=_sink;dispatch_async(dispatch_get_main_queue(),^{[sink resumeAll];}); }
- (void)close { _hdGeneration.fetch_add(1); _paused=YES;if(_player){_player->shutdown();_player.reset();}_audio.reset();DirectorAudioSink *sink=_sink;_sink=nil;dispatch_async(dispatch_get_main_queue(),^{[sink stopAll];});_status=@"Closed"; }
- (int)currentFrame {return _player?_player->currentFrame():0;}
- (NSString *)testTelemetry {
    if (!_player) return @"unloaded";
    NSMutableArray *parts=[NSMutableArray arrayWithObject:[NSString stringWithFormat:@"frame=%d;chargeTicks=%d;maxForce=%.3f",_player->currentFrame(),_chargeTicks,_maxForce]];
    for (const char *name : {"player", "ballState", "ballh", "ballv", "ballMagnitude", "holeStrokes", "numPlayers", "c_hackrandom", "holeNumber", "scoreCardFlag", "showingIntro", "showingIntroCount", "putterForce", "putterAngle", "targetH", "targetV"}) {
        auto d=_player->vm().getGlobal(name);
        if(d.isList() && d.listValue().count()>0) d=d.listValue().getAt(1);
        NSString *v=@"unknown";
        if(d.isSymbol()) v=[NSString stringWithUTF8String:d.asSymbol()->name.c_str()];
        else if(d.isNumber()) v=[NSString stringWithFormat:@"%.3f",d.floatValue()];
        [parts addObject:[NSString stringWithFormat:@"%s=%@",name,v]];
    }
    for (const char *name : {"ballState", "holeStrokes"}) {
        auto list=_player->vm().getGlobal(name); NSString *v=@"unknown";
        if (list.isList() && list.listValue().count() >= 2) {
            auto d=list.listValue().getAt(2);
            if (d.isSymbol()) v=[NSString stringWithUTF8String:d.asSymbol()->name.c_str()];
            else if (d.isNumber()) v=[NSString stringWithFormat:@"%.3f",d.floatValue()];
        }
        [parts addObject:[NSString stringWithFormat:@"%s2=%@",name,v]];
    }
    [parts addObject:[NSString stringWithFormat:@"iceFixed=%d;iceFixedTotal=%d",_iceFixedThisFrame,_iceFixedTotal]];
    [parts addObject:[NSString stringWithFormat:@"hd4=%d;hdMatched=%d;hdPresented=%d",_hdEnabled,_hdMatched,_hdPresented.load()]];
    if (_sink) [parts addObject:[_sink testCounts]];
    return [parts componentsJoinedByString:@";"];
}
- (NSString *)status {return _status?:@"Not loaded";}
@end
