#include "slider_hold.h"

#include <math.h>

#include "config.h"

void SliderHold::add(int raw, float seconds) {
    if (!started_) {
        smooth_ = held_ = static_cast<float>(raw);
        started_ = true;
    }
    smooth_ += (raw - smooth_) * seconds / (config::SLIDER_SMOOTHING_S + seconds);

    if (!moving_ && fabsf(smooth_ - held_) > config::SLIDER_START) {
        moving_ = true;
        checkpoint_ = smooth_;
        sinceCheckpoint_ = 0.0f;
    }
    if (!moving_) return;
    held_ = smooth_;
    sinceCheckpoint_ += seconds;
    if (sinceCheckpoint_ < config::SLIDER_CHECK_S) return;
    moving_ = fabsf(smooth_ - checkpoint_) > config::SLIDER_START / 2;
    checkpoint_ = smooth_;
    sinceCheckpoint_ = 0.0f;
}

int SliderHold::value() const {
    constexpr float MARGIN = config::SLIDER_END_MARGIN;
    const float share = (held_ - MARGIN) / (4095.0f - 2.0f * MARGIN);
    return static_cast<int>(lroundf(4095.0f * fmaxf(0.0f, fminf(1.0f, share))));
}
