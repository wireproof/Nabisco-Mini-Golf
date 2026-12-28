#include "../App/PuttGesture.hpp"
#include <cassert>
#include <cstdio>
int main() {
 PuttGesture g{200,200,200,200};
 g.update(200,202); assert(!g.dragging);
 g.update(200,220); assert(g.dragging && g.targetX()==200 && g.targetY()==180 && g.force()==15);
 g.update(200,280); assert(g.targetY()==120 && g.force()==60);
 g.update(260,200); assert(g.targetX()==140 && g.targetY()==200 && g.force()==45);
 g.update(400,200); assert(g.force()==90);
 PuttGesture edge{219,295,219,295}; edge.update(219,215); assert(edge.targetY()==349 && edge.targetX()==219 && edge.force()==60);
 PuttGesture diagonal{120,120,120,120}; diagonal.update(150,150); assert(diagonal.targetX()==107 && diagonal.targetY()==107);
 std::puts("PASS: pull directions reversed toward target and drag length controls power");
}
