#include "dualsense_input.h"

#include <string.h>

namespace dualsense {
namespace {

// Offsets without the report ID.
enum Offset {
    LEFT_X = 0,
    LEFT_Y = 1,
    RIGHT_X = 2,
    RIGHT_Y = 3,
    COUNTER = 6,
    DPAD_AND_SHAPES = 7,
    SHOULDERS_AND_STICKS = 8,
    TIMESTAMP = 11,
    ACCEL_Y = 23,
    TOUCH_1 = 32,
    TOUCH_2 = 36,
    BATTERY = 52,
};

constexpr uint8_t DPAD_RIGHT = 2;
constexpr uint8_t DPAD_LEFT = 6;
constexpr uint8_t DPAD_RELEASED = 8;
constexpr uint8_t SQUARE = 0x10;
constexpr uint8_t CIRCLE = 0x40;
constexpr uint8_t L3 = 0x40;
constexpr uint8_t R3 = 0x80;

constexpr int16_t ONE_G = 8192;
constexpr uint8_t NOT_TOUCHED = 0x80;
constexpr uint8_t BATTERY_FULL = 0x2A;
constexpr uint32_t TIMESTAMP_TICKS_PER_US = 3;

uint8_t dpad(const GamepadState &pad) {
    if (pad.dpadLeft) return DPAD_LEFT;
    if (pad.dpadRight) return DPAD_RIGHT;
    return DPAD_RELEASED;
}

void putLittleEndian(uint8_t *to, uint32_t value, int bytes) {
    for (int i = 0; i < bytes; ++i) to[i] = static_cast<uint8_t>(value >> (8 * i));
}

}  // namespace

void buildInputReport(const GamepadState &pad, uint8_t counter, uint32_t timeUs,
                      uint8_t report[INPUT_REPORT_SIZE]) {
    memset(report, 0, INPUT_REPORT_SIZE);
    report[LEFT_X] = pad.stick[0].x;
    report[LEFT_Y] = pad.stick[0].y;
    report[RIGHT_X] = pad.stick[1].x;
    report[RIGHT_Y] = pad.stick[1].y;
    report[COUNTER] = counter;
    report[DPAD_AND_SHAPES] = dpad(pad) | (pad.square ? SQUARE : 0) | (pad.circle ? CIRCLE : 0);
    report[SHOULDERS_AND_STICKS] = (pad.stickPressed[0] ? L3 : 0) | (pad.stickPressed[1] ? R3 : 0);

    // The rest is a real controller lying still on a table.
    putLittleEndian(report + TIMESTAMP, timeUs * TIMESTAMP_TICKS_PER_US, 4);
    putLittleEndian(report + ACCEL_Y, ONE_G, 2);
    report[TOUCH_1] = NOT_TOUCHED;
    report[TOUCH_2] = NOT_TOUCHED;
    report[BATTERY] = BATTERY_FULL;
}

}  // namespace dualsense
