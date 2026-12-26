// Tells a hand on a platter from the unevenness of its motor. Only used while the STM32, which
// can do this much better, doesn't do it itself.
// No hardware in here, so the tests run it on a PC.
#pragma once
#include <stdint.h>

// A motor's ripple goes back and forth and adds up to nothing. A hand keeps pushing the same
// way. So the push has to last before it counts: a hard one for a moment, a soft one for longer.
class HandDetector {
public:
    // Call for every STATE. Speeds in turns per second.
    void add(float velocity, float targetVelocity, float seconds);
    void reset() { *this = HandDetector{}; }

    bool isHeld() const { return held_; }
    float evidence() const { return lasting_; }   // compare with config::HAND_START

private:
    bool isRamping(float targetVelocity, float seconds);

    float lasting_ = 0.0f;       // slow average, decides when a hand starts
    float fading_ = 0.0f;        // decides when it is gone
    float smooth_ = 0.0f;        // quick average, tells when a ramp is over
    float lastTarget_ = 0.0f;
    float sinceRamp_ = 0.0f;     // seconds since the motor was last told another speed
    float quiet_ = 0.0f;         // seconds that a held platter has run at its own speed
    bool ramping_ = true;
    bool held_ = false;
};
