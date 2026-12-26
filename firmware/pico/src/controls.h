// Turns the board's controls into DualSense sticks and buttons.
// No hardware in here, so the tests run it on a PC.
#pragma once
#include <stdint.h>

#include "link_protocol.h"

struct GamepadState {
    struct Stick {
        uint8_t x = 128;   // 0 = left, 255 = right
        uint8_t y = 128;   // 0 = up, 255 = down
    };
    Stick stick[2];
    bool stickPressed[2] = {false, false};   // L3, R3
    bool dpadLeft = false;
    bool dpadRight = false;
    bool square = false;
    bool circle = false;
};

//             Left side         Right side
// Platter     left stick X      right stick X     speed; clockwise = right
// Slider      left stick Y      right stick Y     position; bottom = down
// Button      L3                R3
// Knob low    D-pad left        Square            held; the middle region holds neither
// Knob high   D-pad right       Circle
class Controls {
public:
    GamepadState map(const StatePayload &state);

private:
    enum class Region : uint8_t { Low, Middle, High };
    static Region knobRegion(int value, Region previous);

    Region region_[2] = {Region::Middle, Region::Middle};
};
