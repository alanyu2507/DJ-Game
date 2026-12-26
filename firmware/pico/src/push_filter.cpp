#include "push_filter.h"

#include <math.h>

#include "config.h"

void PushFilter::add(float speed) {
    speeds_[next_] = speed;
    next_ = (next_ + 1) % SIZE;
    if (count_ < SIZE) ++count_;
}

float PushFilter::value(float vibrationHz) const {
    if (count_ == 0) return 0.0f;
    int samples = 1;
    if (vibrationHz > 0.0f) {
        const float cycle = config::STATES_PER_SECOND / vibrationHz;
        const float cycles = fmaxf(1.0f, roundf(config::MIN_SMOOTHING_STATES / cycle));
        samples = static_cast<int>(lroundf(fminf(cycle * cycles, SIZE)));
    }
    if (samples > count_) samples = count_;
    float sum = 0.0f;
    for (int i = 1; i <= samples; ++i) sum += speeds_[(next_ - i + SIZE) % SIZE];
    return sum / samples;
}
