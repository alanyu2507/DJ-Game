// Keeps a slider's reading still until somebody moves it.
// No hardware in here, so the tests run it on a PC.
#pragma once

class SliderHold {
public:
    void add(int raw, float seconds);   // call for every STATE, 0-4095
    void reset() { *this = SliderHold{}; }
    int value() const;                  // 0-4095, reaches both ends

private:
    float smooth_ = 0.0f;
    float held_ = 0.0f;
    float checkpoint_ = 0.0f;        // where a moving slider was a moment ago
    float sinceCheckpoint_ = 0.0f;   // seconds
    bool started_ = false;
    bool moving_ = false;
};
