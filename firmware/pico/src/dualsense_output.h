// DualSense output report 0x02: rumble from the PC. Lights and triggers are ignored.
#pragma once
#include <stdint.h>

#include "platter_commander.h"

namespace dualsense {

constexpr uint8_t OUTPUT_REPORT_ID = 0x02;

// `report` starts at the report ID. Returns false if this is not a complete output report.
bool parseOutputReport(const uint8_t *report, uint16_t size, Rumble &rumble);

}  // namespace dualsense
