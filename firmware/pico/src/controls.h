// Turns the board's controls into DualSense sticks and buttons.
// No hardware in here, so the tests run it on a PC.
#pragma once
#include <stdint.h>

#include "dj_protocol.h"
#include "hand_angle.h"
#include "slider_hold.h"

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

// Game side   Left              Right
// Platter     left stick X      right stick X     angle a hand turned it, one turn = 0 to 255, wraps
// Slider      left stick Y      right stick Y     position; bottom = down
// Button      L3                R3
// Knob low    D-pad left        Square            held; the middle region holds neither
// Knob high   D-pad right       Circle
//
// The left platter plays the left side. With config::HANDS_CROSSED, the board's right slider,
// knob and button do too, and its left ones play the right side.
class Controls {
public:
    // Clicks per turn that the hand feels in a held platter, as the game asked for.
    void setClicks(int side, uint8_t perTurn) { hand_[side].setClicks(perTurn); }

    // Whether the game asked for a platter that is worked by hand, with clicks at fixed places.
    void setByHand(int side, bool byHand) { hand_[side].setByHand(byHand); }

    GamepadState map(const dj::StatePayload &state);

    // Without an STM32: everything let go. The platters' angles stay, or the game would see a jump.
    GamepadState released() const;

    const HandAngle &hand(int side) const { return hand_[side]; }

private:
    enum class Region : uint8_t { Low, Middle, High };
    static Region knobRegion(int value, Region previous);

    void read(const dj::StatePayload &state);

    Region region_[2] = {Region::Middle, Region::Middle};
    HandAngle hand_[2];
    SliderHold slider_[2];
    bool haveState_ = false;
    uint32_t stateMs_ = 0;   // the STM32's time of the last STATE that was read
};
