#include "compositor.hpp"
#include <algorithm>
#include <cstdio>
#include <memory>
#include <stdexcept>
#include <cstdint>
#include "libreshockwave/player/render/output/software_frame_renderer.hpp"
#include "libreshockwave/chunks/cast_member_chunk.hpp"
using namespace libreshockwave;
using namespace libreshockwave::player::render::pipeline;
namespace {
std::shared_ptr<const bitmap::Bitmap> nearest(const bitmap::Bitmap& source, int k) {
    std::vector<std::uint32_t> pixels(static_cast<size_t>(source.width()*k)*source.height()*k);
    for (int y=0;y<source.height()*k;++y) for(int x=0;x<source.width()*k;++x)
        pixels[static_cast<size_t>(y)*source.width()*k+x]=source.getPixel(x/k,y/k);
    return std::make_shared<bitmap::Bitmap>(source.width()*k,source.height()*k,32,std::move(pixels));
}
// Artificial 2x+ colored microtexture. Original baked alpha is copied verbatim
// in normalized source coordinates. This is a functional proof, not artwork.
std::shared_ptr<const bitmap::Bitmap> replacement(const bitmap::Bitmap& source, int k) {
    std::vector<std::uint32_t> pixels(static_cast<size_t>(source.width()*k)*source.height()*k);
    for (int y=0;y<source.height()*k;++y) for(int x=0;x<source.width()*k;++x) {
        auto p=source.getPixel(x/k,y/k); int r=(p>>16)&255,g=(p>>8)&255,b=p&255;
        int delta=((x%k)+(y%k))%2 ? 24 : -24;
        r=std::clamp(r+delta,0,255); g=std::clamp(g+delta,0,255); b=std::clamp(b+delta,0,255);
        pixels[static_cast<size_t>(y)*source.width()*k+x]=(p&0xff000000u)|(r<<16)|(g<<8)|b;
    }
    return std::make_shared<bitmap::Bitmap>(source.width()*k,source.height()*k,32,std::move(pixels));
}
}
namespace hdproof {
bitmap::Bitmap compose(const FrameSnapshot& input,int scale,int replacementChannel) {
    if(scale<1||scale>4||input.stage_width<=0||input.stage_height<=0||input.stage_width>4096/scale||input.stage_height>4096/scale)
        throw std::invalid_argument("unsupported dimensions or scale");
    FrameSnapshot output=input;
    output.stage_width=input.stage_width*scale; output.stage_height=input.stage_height*scale;
    if(input.stage_image) output.stage_image=nearest(*input.stage_image,scale);
    output.sprites.clear(); output.sprites.reserve(input.sprites.size());
    for(const auto& s:input.sprites) {
        auto baked=s.bakedBitmap();
        // Demonstration is deliberately limited to opaque COPY, 100% blend.
        if(replacementChannel==s.channel() && baked && s.ink()==0 && s.blend()==100 && scale>1)
            baked=replacement(*baked,scale);
        int width=s.width()>0?s.width()*scale:(baked?baked->width():s.width());
        int height=s.height()>0?s.height()*scale:(baked?baked->height():s.height());
        RenderSprite v(s.channel(),s.x()*scale,s.y()*scale,width,height,s.locZ(),s.isVisible(),s.type(),s.castMember(),s.dynamicMember(),s.foreColor(),s.backColor(),s.hasForeColor(),s.hasBackColor(),s.ink(),s.blend(),s.isFlipH(),s.isFlipV(),s.rotation(),s.skew(),baked,s.hasBehaviors());
        if(s.shapeLineSize()) v=v.withShapeLineSize(*s.shapeLineSize());
        if(s.shapePattern()) v=v.withShapePattern(*s.shapePattern());
        output.sprites.push_back(std::move(v));
    }
    return player::render::output::SoftwareFrameRenderer::renderFrame(output,output.stage_width,output.stage_height);
}
bitmap::Bitmap composeCached(const FrameSnapshot& input,int scale,int replacementChannel) {
    if(scale<1||scale>4||input.stage_width<=0||input.stage_height<=0||input.stage_width>4096/scale||input.stage_height>4096/scale)
        throw std::invalid_argument("unsupported dimensions or scale");
    FrameSnapshot output=input;
    output.stage_width=input.stage_width*scale; output.stage_height=input.stage_height*scale;
    if(input.stage_image) output.stage_image=nearest(*input.stage_image,scale);
    output.sprites.clear(); output.sprites.reserve(input.sprites.size());
    for(const auto& s:input.sprites) {
        auto baked=s.bakedBitmap();
        // Demonstration is deliberately limited to opaque COPY, 100% blend.
        if(replacementChannel==s.channel() && baked && s.ink()==0 && s.blend()==100 && scale>1)
            { static std::uint64_t rev=0; static int prevScale=0; static std::shared_ptr<const bitmap::Bitmap> cached;
                static int hits=0, misses=0; if(!cached || rev!=baked->revision() || prevScale!=scale) {misses++;rev=baked->revision();prevScale=scale;cached=replacement(*baked,scale);} else hits++; if((hits+misses)%60==0) std::fprintf(stderr,"REPLACEMENT_CACHE hits=%d misses=%d\n",hits,misses);
                baked=cached; }
        int width=s.width()>0?s.width()*scale:(baked?baked->width():s.width());
        int height=s.height()>0?s.height()*scale:(baked?baked->height():s.height());
        RenderSprite v(s.channel(),s.x()*scale,s.y()*scale,width,height,s.locZ(),s.isVisible(),s.type(),s.castMember(),s.dynamicMember(),s.foreColor(),s.backColor(),s.hasForeColor(),s.hasBackColor(),s.ink(),s.blend(),s.isFlipH(),s.isFlipV(),s.rotation(),s.skew(),baked,s.hasBehaviors());
        if(s.shapeLineSize()) v=v.withShapeLineSize(*s.shapeLineSize());
        if(s.shapePattern()) v=v.withShapePattern(*s.shapePattern());
        output.sprites.push_back(std::move(v));
    }
    return player::render::output::SoftwareFrameRenderer::renderFrame(output,output.stage_width,output.stage_height);
}
}

namespace hdproof {
bitmap::Bitmap composeRegistered(const FrameSnapshot& input, const std::vector<std::uint32_t>& replacementPixels, int& replaced) {
    constexpr int k=2, width=524, height=350;
    if (replacementPixels.size()!=size_t(width*height*k*k)) throw std::invalid_argument("replacement dimensions");
    FrameSnapshot output=input; output.stage_width*=k; output.stage_height*=k;
    if(input.stage_image) output.stage_image=nearest(*input.stage_image,k);
    output.sprites.clear(); output.sprites.reserve(input.sprites.size()); replaced=0;
    for(const auto& s:input.sprites) {
        auto baked=s.bakedBitmap(); auto member=s.castMember();
        if(member && member->id().value()==5527 && baked && baked->width()==width && baked->height()==height && s.width()==width && s.height()==height && s.ink()==0 && s.blend()==100) {
            static std::uint64_t cachedRevision=0;
            static std::shared_ptr<const bitmap::Bitmap> cached;
            if (!cached || cachedRevision!=baked->revision()) {
                auto px=replacementPixels;
                for(int y=0;y<height*k;++y) for(int x=0;x<width*k;++x) {
                    auto index=size_t(y)*width*k+x;
                    px[index]=(px[index]&0x00ffffffu)|(baked->getPixel(x/k,y/k)&0xff000000u);
                }
                cached=std::make_shared<bitmap::Bitmap>(width*k,height*k,32,std::move(px));
                cachedRevision=baked->revision();
            }
            baked=cached; ++replaced;
        }
        RenderSprite v(s.channel(),s.x()*k,s.y()*k,s.width()>0?s.width()*k:(baked?baked->width():s.width()),s.height()>0?s.height()*k:(baked?baked->height():s.height()),s.locZ(),s.isVisible(),s.type(),s.castMember(),s.dynamicMember(),s.foreColor(),s.backColor(),s.hasForeColor(),s.hasBackColor(),s.ink(),s.blend(),s.isFlipH(),s.isFlipV(),s.rotation(),s.skew(),baked,s.hasBehaviors());
        if(s.shapeLineSize()) v=v.withShapeLineSize(*s.shapeLineSize());
        if(s.shapePattern()) v=v.withShapePattern(*s.shapePattern());
        output.sprites.push_back(std::move(v));
    }
    return player::render::output::SoftwareFrameRenderer::renderFrame(output,output.stage_width,output.stage_height);
}
}

namespace hdproof {
bitmap::Bitmap composeFinalMask(const FrameSnapshot& input, const std::vector<std::uint32_t>& replacementPixels, int& matched) {
    constexpr int k=2, sourceW=524, sourceH=350;
    if(input.stage_width!=624 || input.stage_height!=350 || replacementPixels.size()!=size_t(sourceW*sourceH*k*k)) throw std::invalid_argument("unexpected dimensions");
    auto final=input.renderFrame();
    const RenderSprite* target=nullptr;
    for(const auto& s:input.sprites) {
        auto member=s.castMember();auto b=s.bakedBitmap();
        if(member && member->id().value()==5527 && b && b->width()==sourceW && b->height()==sourceH && s.width()==sourceW && s.height()==sourceH && s.x()==100 && s.y()==0 && s.ink()==0 && s.blend()==100 && !s.isFlipH() && !s.isFlipV()) { if(target) throw std::runtime_error("ambiguous background"); target=&s; }
    }
    matched=target?1:0;
    // Conservative proof: never alter pixels within any later visible sprite's
    // destination bounds, even when that sprite has transparent pixels.
    std::vector<std::uint8_t> blocked(size_t(624)*350,0);
    bool above=false;
    for (const auto& s:input.sprites) {
        if (&s==target) { above=true; continue; }
        if (!above || !s.isVisible() || s.width()<=0 || s.height()<=0) continue;
        int x0=std::max(0,s.x()), y0=std::max(0,s.y());
        int x1=std::min(624,s.x()+s.width()), y1=std::min(350,s.y()+s.height());
        for(int y=y0;y<y1;y++) for(int x=x0;x<x1;x++) blocked[size_t(y)*624+x]=1;
    }
    std::vector<std::uint32_t> pixels(size_t(1248)*700);
    for(int y=0;y<350;y++) for(int x=0;x<624;x++) {
        auto base=final.getPixel(x,y); bool replace=false;int sx=x-100;
        if(target && sx>=0 && sx<sourceW && !blocked[size_t(y)*624+x]) replace=base==target->bakedBitmap()->getPixel(sx,y);
        for(int dy=0;dy<2;dy++) for(int dx=0;dx<2;dx++) {
            auto v=base;if(replace) {auto r=replacementPixels[size_t(y*2+dy)*sourceW*2+sx*2+dx];v=(r&0x00ffffffu)|(base&0xff000000u);}
            pixels[size_t(y*2+dy)*1248+x*2+dx]=v;
        }
    }
    return bitmap::Bitmap(1248,700,32,std::move(pixels));
}
}
namespace hdproof {
PreparedMaskFrame prepareMaskFrame(const FrameSnapshot& input,const bitmap::Bitmap& final) {
    constexpr int width=624,height=350, sourceW=524;
    if(input.stage_width!=width || input.stage_height!=height || final.width()!=width || final.height()!=height) throw std::invalid_argument("unexpected dimensions");
    PreparedMaskFrame out; out.base=final.pixels(); out.eligible.assign(size_t(width)*height,0);
    const RenderSprite* target=nullptr;
    for(const auto& s:input.sprites) {
        auto member=s.castMember();auto b=s.bakedBitmap();
        if(member && member->id().value()==5527 && b && b->width()==sourceW && b->height()==height && s.width()==sourceW && s.height()==height && s.x()==100 && s.y()==0 && s.ink()==0 && s.blend()==100 && !s.isFlipH() && !s.isFlipV()) { if(target) throw std::runtime_error("ambiguous background"); target=&s; }
    }
    if(!target)return out; out.matched=1;
    std::vector<std::uint8_t> blocked(size_t(width)*height,0);bool above=false;
    for(const auto& s:input.sprites) {
        if(&s==target){above=true;continue;}
        if(!above || !s.isVisible() || s.width()<=0 || s.height()<=0)continue;
        int x0=std::max(0,s.x()),y0=std::max(0,s.y()),x1=std::min(width,s.x()+s.width()),y1=std::min(height,s.y()+s.height());
        for(int y=y0;y<y1;y++)for(int x=x0;x<x1;x++)blocked[size_t(y)*width+x]=1;
    }
    for(int y=0;y<height;y++)for(int x=100;x<width;x++){size_t i=size_t(y)*width+x;if(!blocked[i] && out.base[i]==target->bakedBitmap()->getPixel(x-100,y))out.eligible[i]=1;}
    return out;
}
bitmap::Bitmap renderMaskFrame(const PreparedMaskFrame& frame,const std::vector<std::uint32_t>& replacement) {
    constexpr int width=624,height=350, sourceW=524;
    constexpr int scale=4;
    if(frame.base.size()!=size_t(width)*height || frame.eligible.size()!=size_t(width)*height || replacement.size()!=size_t(sourceW*scale)*height*scale)throw std::invalid_argument("unexpected buffer dimensions");
    std::vector<std::uint32_t> out(size_t(width*scale)*height*scale);
    for(int y=0;y<height;y++)for(int x=0;x<width;x++) {
        size_t i=size_t(y)*width+x;auto base=frame.base[i];
        for(int dy=0;dy<scale;dy++)for(int dx=0;dx<scale;dx++) {
            auto value=base;if(frame.eligible[i]){auto r=replacement[size_t(y*scale+dy)*sourceW*scale+(x-100)*scale+dx];value=(r&0x00ffffffu)|(base&0xff000000u);}
            out[size_t(y*scale+dy)*width*scale+x*scale+dx]=value;
        }
    }
    return bitmap::Bitmap(width*scale,height*scale,32,std::move(out));
}
}
