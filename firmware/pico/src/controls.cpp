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

uint8_t speedToStick(float speed) {
    const float push = fmaxf(-1.0f, fminf(1.0f, speed / config::FULL_STICK_TURNS_PER_SECOND));
    return static_cast<uint8_t>(CENTER + lroundf(push * (push < 0 ? 128.0f : 127.0f)));
}

uint8_t sliderToStick(int value) {
    return static_cast<uint8_t>(255 - (value * 255 + ADC_MAX / 2) / ADC_MAX);
}

}  // namespace

GamepadState Controls::map(const dj::StatePayload &state) {
    read(state);
    GamepadState pad;
    for (int side = 0; side < 2; ++side) {
        const int other = config::HANDS_CROSSED ? 1 - side : side;   // where this side's slider, knob and button are
        pad.stick[side].x = speedToStick(hand_[side].speed());
        pad.stick[side].y = sliderToStick(slider_[other].value());
        pad.stickPressed[side] = state.button[other] != 0;
        region_[side] = knobRegion(readAdc(state.knob[other], config::KNOB_INVERTED[other]), region_[side]);
    }
    pad.dpadLeft = region_[0] == Region::Low;
    pad.dpadRight = region_[0] == Region::High;
    pad.square = region_[1] == Region::Low;
    pad.circle = region_[1] == Region::High;
    return pad;
}

// Takes in each STATE once: this is called more often than they arrive.
void Controls::read(const dj::StatePayload &state) {
    const uint32_t elapsedMs = state.uptimeMs - stateMs_;
    if (haveState_ && elapsedMs == 0) return;
    const bool gap = !haveState_ || elapsedMs > config::STATE_TIMEOUT_MS;   // also a restarted STM32
    haveState_ = true;
    stateMs_ = state.uptimeMs;

    constexpr uint8_t USABLE = dj::PLATTER_ONLINE | dj::PLATTER_ENCODER_OK;
    const float seconds = gap ? 0.0f : elapsedMs / 1000.0f;
    for (int side = 0; side < 2; ++side) {
        if (gap) slider_[side].reset();
        slider_[side].add(readAdc(state.slider[side], config::SLIDER_INVERTED[side]), seconds);

        const dj::PlatterState &platter = state.platter[side];
        const bool usable = (platter.flags & USABLE) == USABLE && isfinite(platter.velocity)
                         && isfinite(platter.targetVelocity);
        if (gap || !usable) hand_[side].reset();
        if (usable) hand_[side].add(platter.velocity, platter.targetVelocity, seconds);
    }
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
