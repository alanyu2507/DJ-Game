#include "dualsense_output.h"

namespace dualsense {
namespace {

// Offsets with the report ID.
constexpr int FLAGS_1 = 1;
constexpr int RUMBLE_WEAK = 3;
constexpr int RUMBLE_STRONG = 4;
constexpr int FLAGS_3 = 39;
constexpr uint16_t MIN_SIZE = FLAGS_3 + 1;

constexpr uint8_t FLAGS_1_RUMBLE = 0x03;            // older firmware's way
constexpr uint8_t FLAGS_3_IMPROVED_RUMBLE = 0x04;   // firmware 2.24 and newer

}  // namespace

bool parseOutputReport(const uint8_t *report, uint16_t size, Rumble &rumble) {
    if (size < MIN_SIZE || report[0] != OUTPUT_REPORT_ID) return false;

    // SDL, which Godot uses, stops rumble with a report that has no rumble flag at all.
    // So a report without one means "off", not "unchanged".
    const bool on = (report[FLAGS_1] & FLAGS_1_RUMBLE) || (report[FLAGS_3] & FLAGS_3_IMPROVED_RUMBLE);
    rumble.strong = on ? report[RUMBLE_STRONG] : 0;
    rumble.weak = on ? report[RUMBLE_WEAK] : 0;
    return true;
}

}  // namespace dualsense
