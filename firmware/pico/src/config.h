// Pins, timing and tuning. Everything you are likely to change is in this file.
#pragma once
#include <stdint.h>

namespace config {

// STM32 link, UART0
constexpr uint32_t LINK_TX_PIN = 16;  // to STM32 PA10 (D2)
constexpr uint32_t LINK_RX_PIN = 17;  // from STM32 PA9 (D8)

constexpr uint32_t COMMAND_PERIOD_MS = 10;
constexpr uint32_t STATE_TIMEOUT_MS = 100;   // no STATE for this long: release every control

// The protocol allows 100 ms from the game's last message to a cleared COMMAND.
// 80 ms leaves room for the wait until the next COMMAND goes out.
constexpr uint32_t GAME_TIMEOUT_MS = 80;

constexpr uint32_t WATCHDOG_MS = 250;

// Turntables
constexpr float HAND_ANGLE_SLACK = 0.75f;  // 256ths of a turn; hides encoder noise at rest
constexpr float STANDSTILL = 0.05f;        // turns/s; slower than this, a platter has run down

// The rest is only used with STM32 firmware that doesn't notice a held platter by itself.
// When a push on a platter counts as a hand. `python tools/dj_tool.py noise` measures how close
// the motors come to HAND_START by themselves. Raise it if a spinning platter still moves the
// bar; lower it if a soft push does nothing.
constexpr float HAND_START = 0.1f;         // turns/s, for a push that lasts
constexpr float HAND_LASTS_S = 0.25f;      // stopping a platter by hand counts after about 50 ms
constexpr float HAND_SMOOTHING_S = 0.06f;
constexpr float HAND_STOP = 0.06f;         // turns/s; the hand is gone once the push, averaged
constexpr float HAND_STOP_S = 0.12f;       // over HAND_STOP_S, stays below this for half as long
constexpr float RAMP_SETTLE_S = 0.3f;      // nothing counts while a motor changes speed,
constexpr float RAMP_LIMIT_S = 3.0f;       // and until the platter has caught up, but not longer

// One hand turns a platter while the other works the slider, knob and button of the opposite
// side: the left turntable goes with the right ones, and the right turntable with the left ones.
constexpr bool HANDS_CROSSED = true;

// Sliders and knobs, 0-4095. Flip one of these if a control works backwards.
constexpr bool SLIDER_INVERTED[2] = {false, false};   // {left, right}
constexpr float SLIDER_START = 40.0f;       // a resting slider has to move this far to count
constexpr float SLIDER_CHECK_S = 0.1f;      // it rests again once it moves less than half that in this time
constexpr float SLIDER_SMOOTHING_S = 0.03f;
constexpr float SLIDER_END_MARGIN = 60.0f;  // so that it still reaches both ends
constexpr bool KNOB_INVERTED[2] = {false, false};
constexpr int KNOB_LOW_BELOW = 1365;
constexpr int KNOB_HIGH_ABOVE = 2730;
constexpr int KNOB_HYSTERESIS = 60;          // stops flicker on the edge of a region

// Limits on what the game may ask of the platters. The STM32 has its own as well.
constexpr float MAX_TARGET_TURNS_PER_SECOND = 1.0f;   // 60 rpm
constexpr uint8_t MAX_CLICK_STRENGTH = 36;            // in 5% of the STM32's tuned strength
constexpr float MIN_VIBRATION_HZ = 10.0f;
constexpr float MAX_VIBRATION_HZ = 200.0f;

// Ordinary controller rumble, played on the platters once the game has enabled the motors.
constexpr float STRONG_RUMBLE_HZ = 45.0f;
constexpr float WEAK_RUMBLE_HZ = 90.0f;
constexpr uint16_t RUMBLE_MS = 500;            // continuous rumble is a chain of vibrations:
constexpr uint32_t RUMBLE_RENEW_MS = 250;      // each one starts before the last one ends

}  // namespace config
