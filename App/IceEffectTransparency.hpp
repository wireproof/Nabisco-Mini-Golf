#pragma once
#include <cstdint>
#include <vector>

// These specifically identified ice-blast sprites use this exact RGB as a
// transparency key. Dark artwork can enclose pockets of the key, so limiting
// removal to the edge leaves pink blocks inside an animation frame.
inline int removeIceEffectEdgeKey(std::vector<std::uint32_t>& pixels, int width, int height) {
    constexpr std::uint32_t key=0x00976467u;
    if(width<=0 || height<=0 || pixels.size()!=static_cast<std::size_t>(width*height)) return 0;
    int removed=0;
    for (auto &pixel : pixels) {
        if ((pixel & 0x00ffffffu)==key && (pixel>>24)!=0) {
            pixel &= 0x00ffffffu;
            ++removed;
        }
    }
    return removed;
}
