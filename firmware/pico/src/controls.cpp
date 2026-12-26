#include "controls.h"

#include <math.h>

#include "config.h"

namespace {

constexpr int ADC_MAX = 4095;
constexpr uint8_t CENTER = 128;

int readAdc(uint16_t raw, bool inverted) {
    const int value = raw > ADC_MAX ? ADC_MAX : raw;
    return inverted ? ADC_MAX - value : value;
}

// The speed the player adds: zero at rest and also while the motor spins the platter.
uint8_t platterToStick(const PlatterState &platter) {
    constexpr uint8_t USABLE = PLATTER_ONLINE | PLATTER_ENCODER_FRESH;
    if ((platter.flags & USABLE) != USABLE) return CENTER;

    const float speed = platter.velocity - platter.targetVelocity;
    if (!isfinite(speed) || fabsf(speed) < config::TURN_DEADBAND) return CENTER;

    const float push = fmaxf(-1.0f, fminf(1.0f, speed / config::FULL_STICK_TURNS_PER_SECOND));
    return static_cast<uint8_t>(CENTER + lroundf(push * (push < 0 ? 128.0f : 127.0f)));
}

uint8_t sliderToStick(int value) {
    return static_cast<uint8_t>(255 - (value * 255 + ADC_MAX / 2) / ADC_MAX);
}

}  // namespace

GamepadState Controls::map(const StatePayload &state) {
    GamepadState pad;
    for (int side = 0; side < 2; ++side) {
        pad.stick[side].x = platterToStick(state.platter[side]);
        pad.stick[side].y = sliderToStick(readAdc(state.slider[side], config::SLIDER_INVERTED[side]));
        pad.stickPressed[side] = state.button[side] != 0;
        region_[side] = knobRegion(readAdc(state.knob[side], config::KNOB_INVERTED[side]), region_[side]);
    }
    pad.dpadLeft = region_[0] == Region::Low;
    pad.dpadRight = region_[0] == Region::High;
    pad.square = region_[1] == Region::Low;
    pad.circle = region_[1] == Region::High;
    return pad;
}

// The knob has to go a little past an edge before it leaves the region it is in.
Controls::Region Controls::knobRegion(int value, Region previous) {
    const int lowEdge = config::KNOB_LOW_BELOW
                      + (previous == Region::Low ? config::KNOB_HYSTERESIS : -config::KNOB_HYSTERESIS);
    const int highEdge = config::KNOB_HIGH_ABOVE
                       + (previous == Region::High ? -config::KNOB_HYSTERESIS : config::KNOB_HYSTERESIS);
    if (value < lowEdge) return Region::Low;
    if (value > highEdge) return Region::High;
    return Region::Middle;
}
