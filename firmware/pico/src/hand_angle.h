// How far a hand has turned a platter. The motor's own turning never counts.
//
// With clicks, the hand feels one after each part of a turn, counted from where it took hold.
// In the angle they are always at 128 and whole parts from there, so the game knows the next one.
// When it lets go, the angle goes back to the last click, so a part that wasn't finished is gone
// in the game too, and the next hold starts even with the STM32's clicks.
// No hardware in here, so the tests run it on a PC.
#pragma once
#include <stdint.h>

#include "dj_protocol.h"
#include "hand_detector.h"

class HandAngle {
public:
    // How many clicks a turn has, 0 for none.
    void setClicks(uint8_t perTurn);

    // Call for every STATE. detectsHolds: the STM32 reports PLATTER_HELD.
    void add(const dj::PlatterState &platter, bool detectsHolds, float seconds);

    // The angle in 256ths of a turn, clockwise, wrapping around. It starts at 128 and rests
    // exactly still while no hand moves the platter.
    uint8_t value() const { return static_cast<uint8_t>(shown_); }

    const HandDetector &detector() const { return detector_; }

private:
    void turn(float steps);
    void letGo();
    bool isInHand(const dj::PlatterState &platter, bool detectsHolds, float seconds);

    static constexpr float START = 128.0f;

    HandDetector detector_;        // for an STM32 that doesn't notice holds itself
    uint8_t clicks_ = 0;
    float click_ = START;          // the last one, 0 to 256
    float past_ = 0.0f;            // how far the hand is past it, either way
    int shown_ = static_cast<int>(START);
    float lastPosition_ = 0.0f;
    bool havePosition_ = false;
    bool inHand_ = false;
    bool held_ = false;
    bool driven_ = false;
    bool coasting_ = false;        // the motor went off, and the platter is still running down
};
