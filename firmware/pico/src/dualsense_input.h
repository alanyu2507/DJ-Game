// DualSense input report 0x01: what the PC reads as sticks and buttons.
#pragma once
#include <stdint.h>

#include "controls.h"

namespace dualsense {

constexpr uint8_t INPUT_REPORT_ID = 0x01;
constexpr uint16_t INPUT_REPORT_SIZE = 63;   // without the report ID

void buildInputReport(const GamepadState &pad, uint8_t counter, uint32_t timeUs,
                      uint8_t report[INPUT_REPORT_SIZE]);

}  // namespace dualsense
