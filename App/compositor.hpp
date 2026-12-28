#pragma once
#include "libreshockwave/player/render/pipeline/frame_snapshot.hpp"
#include "libreshockwave/bitmap/bitmap.hpp"
#include <cstdint>
#include <vector>
namespace hdproof {
// Output-only experiment: no replacement changes engine-owned sprites, member
// images, Lingo state or the last-baked sprite collection used for hit testing.
// Test-only replacement targets a sprite channel, not a production art identity.
libreshockwave::bitmap::Bitmap compose(const libreshockwave::player::render::pipeline::FrameSnapshot& input,
                                     int scale, int replacementChannel = -1);
libreshockwave::bitmap::Bitmap composeCached(const libreshockwave::player::render::pipeline::FrameSnapshot& input, int scale, int replacementChannel = -1);
libreshockwave::bitmap::Bitmap composeRegistered(const libreshockwave::player::render::pipeline::FrameSnapshot&, const std::vector<std::uint32_t>&, int&);
}

namespace hdproof {
libreshockwave::bitmap::Bitmap composeFinalMask(const libreshockwave::player::render::pipeline::FrameSnapshot&, const std::vector<std::uint32_t>&, int&);
}
namespace hdproof {
struct PreparedMaskFrame { std::vector<std::uint32_t> base; std::vector<std::uint8_t> eligible; int matched=0; };
PreparedMaskFrame prepareMaskFrame(const libreshockwave::player::render::pipeline::FrameSnapshot&, const libreshockwave::bitmap::Bitmap&);
libreshockwave::bitmap::Bitmap renderMaskFrame(const PreparedMaskFrame&, const std::vector<std::uint32_t>&);
}
