#include "hand_angle.h"

#include <math.h>

#include "config.h"

namespace {

constexpr float STEPS = 256.0f;   // per turn

// The short way around from one place on the circle to another.
float shortWay(float steps) { return steps - STEPS * roundf(steps / STEPS); }

float wrap(float steps) { return steps - STEPS * floorf(steps / STEPS); }

int wholeStep(float steps) { return static_cast<int>(lroundf(steps)) % static_cast<int>(STEPS); }

}  // namespace

void HandAngle::setClicks(uint8_t perTurn) {
    if (perTurn == clicks_) return;
    clicks_ = perTurn;
    if (!byHand_) startAtNearestClick();
}

void HandAngle::setByHand(bool byHand) {
    if (byHand == byHand_) return;
    byHand_ = byHand;
    if (!byHand) startAtNearestClick();
}

void HandAngle::startAtNearestClick() {
    click_ = wrap(click_ + past_);
    past_ = 0.0f;
    if (!clicks_) return;
    const float apart = STEPS / clicks_;
    click_ = wrap(START + roundf((click_ - START) / apart) * apart);
    shown_ = wholeStep(click_);
}

void HandAngle::add(const dj::PlatterState &platter, bool detectsHolds, float seconds) {
    constexpr uint8_t USABLE = dj::PLATTER_ONLINE | dj::PLATTER_ENCODER_OK;
    if ((platter.flags & USABLE) != USABLE || !isfinite(platter.positionTurns)
        || !isfinite(platter.velocity) || !isfinite(platter.targetVelocity)) {
        havePosition_ = false;
        detector_.reset();
        return;
    }
    if (byHand_) standAt(platter.positionTurns);
    const bool inHand = isInHand(platter, detectsHolds, seconds);
    const float moved = platter.positionTurns - lastPosition_;
    lastPosition_ = platter.positionTurns;
    if (!havePosition_) {
        havePosition_ = true;
        return;
    }
    const bool held = platter.flags & dj::PLATTER_HELD;
    if (!byHand_ && ((inHand_ && !inHand) || (held && !held_))) letGo();   // the STM32's clicks start over too
    inHand_ = inHand;
    held_ = held;
    if (!byHand_ && inHand && fabsf(moved) <= 0.5f) turn(moved * STEPS);   // faster: the encoder started over
}

void HandAngle::standAt(float positionTurns) {
    click_ = wrap(positionTurns * STEPS);
    past_ = 0.0f;
    if (fabsf(shortWay(click_ - shown_)) > config::HAND_ANGLE_SLACK) shown_ = wholeStep(click_);
}

void HandAngle::turn(float steps) {
    past_ += steps;
    const float apart = clicks_ ? STEPS / clicks_ : STEPS;
    while (fabsf(past_) >= apart - config::HAND_ANGLE_SLACK) {
        const float click = copysignf(apart, past_);
        click_ = wrap(click_ + click);
        past_ -= click;
    }
    const float exact = wrap(click_ + past_);
    if (fabsf(shortWay(exact - shown_)) > config::HAND_ANGLE_SLACK) shown_ = wholeStep(exact);
}

void HandAngle::letGo() {
    if (!clicks_) return;
    past_ = 0.0f;
    shown_ = wholeStep(click_);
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
