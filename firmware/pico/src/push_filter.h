// The speed the player adds to a platter, without the shaking of a vibration.
// No hardware in here, so the tests run it on a PC.
#pragma once
#include <stdint.h>

// While a platter vibrates, this averages its speed over whole vibration cycles, where the
// shaking cancels itself out. Otherwise the speed passes straight through, without delay.
class PushFilter {
public:
    void add(float speed);                  // call for every STATE
    void clear() { count_ = 0; }
    float value(float vibrationHz) const;   // 0 Hz = not vibrating

private:
    static constexpr int SIZE = 50;         // 100 ms of STATEs, one cycle at 10 Hz

    float speeds_[SIZE];
    int next_ = 0;
    int count_ = 0;
};
