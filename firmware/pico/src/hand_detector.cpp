#include "hand_detector.h"

#include <math.h>

#include "config.h"

namespace {

constexpr float RAMP_STEP = 0.005f;   // turns/s; a smaller change of the target is no ramp

float follow(float average, float value, float seconds, float timeConstant) {
    return average + (value - average) * seconds / (timeConstant + seconds);
}

}  // namespace

void HandDetector::add(float velocity, float targetVelocity, float seconds) {
    const float push = velocity - targetVelocity;
    smooth_ = follow(smooth_, push, seconds, config::HAND_SMOOTHING_S);
    if (isRamping(targetVelocity, seconds)) {
        held_ = false;
        lasting_ = fading_ = 0.0f;
        return;
    }
    lasting_ = follow(lasting_, push, seconds, config::HAND_LASTS_S);
    fading_ = follow(fading_, push, seconds, config::HAND_STOP_S);

    if (!held_) {
        held_ = fabsf(lasting_) > config::HAND_START;
        quiet_ = 0.0f;
        return;
    }
    quiet_ = fabsf(fading_) < config::HAND_STOP ? quiet_ + seconds : 0.0f;
    if (quiet_ > config::HAND_STOP_S / 2) {
        held_ = false;
        lasting_ = 0.0f;   // start over, or the old push would count again
    }
}

// While a motor speeds up, slows down or coasts, the platter lags behind its target by itself.
bool HandDetector::isRamping(float targetVelocity, float seconds) {
    sinceRamp_ += seconds;
    if (fabsf(targetVelocity - lastTarget_) > RAMP_STEP) {
        lastTarget_ = targetVelocity;
        sinceRamp_ = 0.0f;
        ramping_ = true;
    }
    const bool caughtUp = sinceRamp_ > config::RAMP_SETTLE_S && fabsf(smooth_) < config::HAND_STOP;
    if (caughtUp || sinceRamp_ > config::RAMP_LIMIT_S) ramping_ = false;
    return ramping_;
}
