// How far a hand has turned a platter. The motor's own turning never counts.
// No hardware in here, so the tests run it on a PC.
#pragma once
#include <stdint.h>

#include "dj_protocol.h"
#include "hand_detector.h"

class HandAngle {
public:
    // Call for every STATE. detectsHolds: the STM32 reports PLATTER_HELD.
    void add(const dj::PlatterState &platter, bool detectsHolds, float seconds);

    // The angle in 256ths of a turn, clockwise, wrapping around. It starts at 128 and rests
    // exactly still while no hand moves the platter.
    uint8_t value() const { return static_cast<uint8_t>(shown_); }

    const HandDetector &detector() const { return detector_; }

private:
    bool isInHand(const dj::PlatterState &platter, bool detectsHolds, float seconds);

    static constexpr float START = 128.0f;

    HandDetector detector_;        // for an STM32 that doesn't notice holds itself
    float exact_ = START;          // 0 to 256
    int shown_ = static_cast<int>(START);
    float lastPosition_ = 0.0f;
    bool havePosition_ = false;
    bool driven_ = false;
    bool coasting_ = false;        // the motor went off, and the platter is still running down
};
