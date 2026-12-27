#include "feature_reports.h"

#include <string.h>

#include "pico/unique_id.h"

namespace feature_reports {
namespace {

constexpr uint8_t CALIBRATION = 0x05;
constexpr uint8_t PAIRING = 0x09;
constexpr uint8_t FIRMWARE = 0x20;

struct Declared {
    uint8_t id;
    uint8_t size;   // without the ID
};

// Every feature report in the report descriptor. The ones without data below read as zeros.
constexpr Declared DECLARED[] = {
    {0x05, 40}, {0x08, 47}, {0x09, 19}, {0x0A, 26}, {0x0B, 41}, {0x0C, 41}, {0x20, 63}, {0x21, 4},
    {0x22, 63}, {0x80, 63}, {0x81, 63}, {0x82, 9},  {0x83, 63}, {0x84, 63}, {0x85, 2},  {0xA0, 1},
    {0xE0, 63}, {0xF0, 63}, {0xF1, 63}, {0xF2, 15}, {0xF4, 63}, {0xF5, 3},
};

// Captured from a real DualSense, without the report ID.
constexpr uint8_t CALIBRATION_DATA[] = {
    0x0C, 0x00, 0xEC, 0xFF, 0xF7, 0xFF, 0x96, 0x22, 0x88, 0xDD, 0x77, 0x22, 0x5C, 0xDD,
    0x7E, 0x22, 0x75, 0xDD, 0x1C, 0x02, 0x1C, 0x02, 0x03, 0x20, 0xF4, 0xDF, 0x9B, 0x1F,
    0xB5, 0xDF, 0xE6, 0x1F, 0xDD, 0xDF, 0x06, 0x00, 0x00, 0x00, 0x00, 0x00,
};
constexpr uint8_t FIRMWARE_DATA[] = {
    0x4A, 0x75, 0x6C, 0x20, 0x20, 0x34, 0x20, 0x32, 0x30, 0x32, 0x35, 0x31, 0x30, 0x3A, 0x31, 0x30,
    0x3A, 0x33, 0x32, 0x02, 0x00, 0x04, 0x00, 0x14, 0x05, 0x00, 0x00, 0x2A, 0x00, 0x10, 0x01, 0xC1,
    0x48, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x30, 0x06, 0x00, 0x00, 0x38,
    0x00, 0x01, 0x00, 0x0A, 0x00, 0x02, 0x00, 0x06, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
};
static_assert(sizeof CALIBRATION_DATA == 40 && sizeof FIRMWARE_DATA == 63, "captured report sizes");

// The controller's Bluetooth address, last byte first, then three constant bytes.
uint8_t pairingData[9] = {0, 0, 0, 0, 0, 0, 0x08, 0x25, 0x00};

const Declared *find(uint8_t id) {
    for (const Declared &report : DECLARED) {
        if (report.id == id) return &report;
    }
    return nullptr;
}

void copy(const uint8_t *data, size_t size, uint8_t *buffer, uint16_t capacity) {
    memcpy(buffer, data, size < capacity ? size : capacity);
}

}  // namespace

// Games tell controllers apart by this address, so it comes from the Pico's own chip ID.
// That lets a real DualSense stay plugged in next to the board.
void init() {
    pico_unique_board_id_t board;
    pico_get_unique_board_id(&board);
    memcpy(pairingData, board.id + PICO_UNIQUE_BOARD_ID_SIZE_BYTES - 5, 5);
    pairingData[5] = 0x02;   // marks an address that no manufacturer owns
}

uint16_t get(uint8_t id, uint8_t *buffer, uint16_t capacity) {
    const Declared *report = find(id);
    if (!report) return 0;
    const uint16_t size = report->size < capacity ? report->size : capacity;
    memset(buffer, 0, size);
    switch (id) {
    case CALIBRATION: copy(CALIBRATION_DATA, sizeof CALIBRATION_DATA, buffer, size); break;
    case PAIRING: copy(pairingData, sizeof pairingData, buffer, size); break;
    case FIRMWARE: copy(FIRMWARE_DATA, sizeof FIRMWARE_DATA, buffer, size); break;
    default: break;
    }
    return size;
}

}  // namespace feature_reports
