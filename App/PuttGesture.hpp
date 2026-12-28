#pragma once
#include <algorithm>
#include <cmath>

// Director's cursor points in the shot direction. A pull points in the opposite
// direction and represents the desired draw-back, independent of hold time.
struct PuttGesture {
    static constexpr double threshold = 4.0;
    static constexpr double fullPowerDistance = 120.0;
    double startX, startY, ballX, ballY;
    double dx = 0, dy = 0;
    bool dragging = false;
    void update(double x, double y) {
        dx = x - startX; dy = y - startY;
        dragging = dragging || std::hypot(dx, dy) >= threshold;
    }
    double targetScale() const {
        // Original mouseRange only recognizes the playable area. Scale the
        // reflected vector to its edge without changing the shot direction.
        double scale=1.0;
        if (dx > 0) scale=std::min(scale, std::max(0.0,(ballX-107.0)/dx));
        if (dx < 0) scale=std::min(scale, std::max(0.0,(623.0-ballX)/-dx));
        if (dy > 0) scale=std::min(scale, std::max(0.0,(ballY-1.0)/dy));
        if (dy < 0) scale=std::min(scale, std::max(0.0,(349.0-ballY)/-dy));
        return scale;
    }
    int targetX() const { return static_cast<int>(std::lround(ballX - dx*targetScale())); }
    int targetY() const { return static_cast<int>(std::lround(ballY - dy*targetScale())); }
    int force() const { return std::clamp(static_cast<int>(std::lround(90.0 * std::hypot(dx,dy) / fullPowerDistance)), 6, 90); }
};
