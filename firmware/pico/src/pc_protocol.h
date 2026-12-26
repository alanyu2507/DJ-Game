// The private channel between the PC and this board: DualSense feature report 0xE0.
// A real DualSense declares that report but games and Steam don't use it, so the board still
// passes for a normal controller. Standard controller output can't reach the motors through it.
#pragma once
#include <stdint.h>

#include "dj_protocol.h"

namespace pc_protocol {

constexpr uint8_t REPORT_ID = 0xE0;
constexpr uint8_t VERSION = 1;
constexpr char MAGIC[2] = {'D', 'J'};

enum Operation : uint8_t {
    PLATTERS = 1,   // followed by a dj::CommandPayload; repeat it at least every 50 ms
    BOOTSEL = 2,    // restart as a USB drive, ready for a new UF2
    RESTART = 3,
};

#pragma pack(push, 1)

// PC -> board, after the report ID.
struct Request {
    char magic[2];
    uint8_t version;
    uint8_t operation;
    dj::CommandPayload platters;   // only for PLATTERS; the board sets COMMAND_PC_ALIVE itself
};
static_assert(sizeof(Request) == 45, "Request layout");

enum StatusFlag : uint8_t {
    STM32_ALIVE = 0x01,
    STM32_HEARS_US = 0x02,   // the STM32 says it receives COMMANDs
    GAME_ALIVE = 0x04,
    MOTORS_ENABLED = 0x08,
    WATCHDOG_RESTART = 0x10,
};

// Board -> PC, after the report ID.
struct Status {
    char magic[2];
    uint8_t version;
    uint8_t flags;
    uint32_t uptimeMs;
    uint32_t packetsReceived;
    uint32_t packetsLost;
    uint16_t packetsCorrupted;
    uint16_t uartErrors;
    uint16_t stateAgeMs;     // 0xFFFF = none for that long, or never
    uint16_t knob[2];
    uint16_t slider[2];
    uint8_t button[2];
    float velocity[2];       // turns per second
    uint32_t errors[2];      // ODrive active errors
    uint8_t axisState[2];
    uint8_t platterFlags[2];
    uint16_t busCentivolts;
    uint16_t slowestLoopUs;
    int16_t handEvidence[2];   // thousandths of a turn/s, see HandDetector
};
static_assert(sizeof(Status) == 60, "Status layout");

#pragma pack(pop)

}  // namespace pc_protocol
