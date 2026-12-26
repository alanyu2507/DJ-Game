#include "hand_angle.h"

#include <math.h>

#include "config.h"

namespace {

constexpr float STEPS = 256.0f;   // per turn

// The short way around from one place on the circle to another.
float shortWay(float steps) { return steps - STEPS * roundf(steps / STEPS); }

}  // namespace

void HandAngle::add(const dj::PlatterState &platter, bool detectsHolds, float seconds) {
    constexpr uint8_t USABLE = dj::PLATTER_ONLINE | dj::PLATTER_ENCODER_OK;
    if ((platter.flags & USABLE) != USABLE || !isfinite(platter.positionTurns)
        || !isfinite(platter.velocity) || !isfinite(platter.targetVelocity)) {
        havePosition_ = false;
        detector_.reset();
        return;
    }
    const bool inHand = isInHand(platter, detectsHolds, seconds);
    const float moved = platter.positionTurns - lastPosition_;
    lastPosition_ = platter.positionTurns;
    if (!havePosition_) {
        havePosition_ = true;
        return;
    }
    if (!inHand || fabsf(moved) > 0.5f) return;   // no hand is that fast: the encoder started over

    exact_ = fmodf(exact_ + moved * STEPS + STEPS, STEPS);
    if (fabsf(shortWay(exact_ - shown_)) > config::HAND_ANGLE_SLACK) {
        shown_ = static_cast<int>(lroundf(exact_)) % static_cast<int>(STEPS);
    }
}

// A platter that its motor doesn't drive is always in the player's hand, once it has run down.
bool HandAngle::isInHand(const dj::PlatterState &platter, bool detectsHolds, float seconds) {
    detector_.add(platter.velocity, platter.targetVelocity, seconds);
    if (platter.flags & dj::PLATTER_HELD) {
        driven_ = coasting_ = false;
        return true;
    }
    const bool driven = platter.targetVelocity != 0.0f;
    if (driven_ && !driven) coasting_ = true;
    driven_ = driven;
    if (driven) return !detectsHolds && detector_.isHeld();
    if (fabsf(platter.velocity) < config::STANDSTILL) coasting_ = false;
    return !coasting_;
}
