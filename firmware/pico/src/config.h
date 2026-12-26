// Pins, timing and tuning. Everything you are likely to change is in this file.
#pragma once
#include <stdint.h>

namespace config {

// STM32 link, UART0
constexpr uint32_t LINK_TX_PIN = 16;  // to STM32 PA10 (D2)
constexpr uint32_t LINK_RX_PIN = 17;  // from STM32 PA9 (D8)
constexpr float STATES_PER_SECOND = 500.0f;

constexpr uint32_t COMMAND_PERIOD_MS = 10;
constexpr uint32_t STATE_TIMEOUT_MS = 100;   // no STATE for this long: release every control

// The protocol allows 100 ms from the game's last message to a cleared COMMAND.
// 80 ms leaves room for the wait until the next COMMAND goes out.
constexpr uint32_t GAME_TIMEOUT_MS = 80;

constexpr uint32_t WATCHDOG_MS = 250;

// Turntables: the platter speed that moves the stick all the way. 1 turn/s = 360 degrees/s,
// which is what the game's Board mode expects.
constexpr float FULL_STICK_TURNS_PER_SECOND = 1.0f;
constexpr float TURN_DEADBAND = 0.02f;       // turns/s, hides encoder noise at rest

// A vibrating platter's own shaking must not move the stick. Raise these if it still trembles.
constexpr float VIBRATING_DEADBAND = 0.05f;
constexpr float MIN_SMOOTHING_STATES = 5.0f;     // 10 ms, always rounded to whole vibration cycles
constexpr uint32_t VIBRATION_FADE_MS = 30;       // it still shakes this long after its end

// Sliders and knobs, 0-4095. Flip one of these if a control works backwards.
constexpr bool SLIDER_INVERTED[2] = {false, false};   // {left, right}
constexpr bool KNOB_INVERTED[2] = {false, false};
constexpr int KNOB_LOW_BELOW = 1365;
constexpr int KNOB_HIGH_ABOVE = 2730;
constexpr int KNOB_HYSTERESIS = 60;          // stops flicker on the edge of a region

// Limits on what the game may ask of the platters. The STM32 has its own as well.
constexpr float MAX_TARGET_TURNS_PER_SECOND = 1.0f;   // 60 rpm
constexpr float MIN_VIBRATION_HZ = 10.0f;
constexpr float MAX_VIBRATION_HZ = 200.0f;

// Ordinary controller rumble, played on the platters once the game has enabled the motors.
constexpr float STRONG_RUMBLE_HZ = 45.0f;
constexpr float WEAK_RUMBLE_HZ = 90.0f;
constexpr uint16_t RUMBLE_MS = 500;            // continuous rumble is a chain of vibrations:
constexpr uint32_t RUMBLE_RENEW_MS = 250;      // each one starts before the last one ends

}  // namespace config
