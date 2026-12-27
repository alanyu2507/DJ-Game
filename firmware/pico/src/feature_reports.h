// DualSense feature reports: the facts Windows and games ask a controller for once.
#pragma once
#include <stdint.h>

namespace feature_reports {

void init();

// Fills `buffer` without the report ID. Returns the size, or 0 if the ID is not declared.
uint16_t get(uint8_t id, uint8_t *buffer, uint16_t capacity);

}  // namespace feature_reports
