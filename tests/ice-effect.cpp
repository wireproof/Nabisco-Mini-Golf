#include "../App/IceEffectTransparency.hpp"
#include <cassert>
#include <cstdio>
int main(){const std::uint32_t key=0xff976467,solid=0xff112233;std::vector<std::uint32_t> p(25,key);for(int y=1;y<4;y++)for(int x=1;x<4;x++)p[y*5+x]=solid;p[12]=key;int count=removeIceEffectEdgeKey(p,5,5);assert(count==17);assert((p[0]>>24)==0);assert((p[12]>>24)==0);assert(p[6]==solid);std::puts("PASS: edge and enclosed key removed; artwork retained");}
