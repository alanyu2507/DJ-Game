// STM32 <-> Pico link protocol, version 1: message layouts.
// Keep this file identical to the STM32's. The framing is in packet.h.
#pragma once
#include <stdint.h>

#define LINK_PROTOCOL_VERSION 1

enum LinkMessageType {
    LINK_STATE = 1,      // STM32 -> Pico, 500 Hz
    LINK_TELEMETRY = 2,  // STM32 -> Pico, 10 Hz
    LINK_COMMAND = 3,    // Pico -> STM32, 100 Hz
};

// StatePayload.flags
#define STATE_RECEIVING_COMMANDS 0x01

// PlatterState.flags
#define PLATTER_ONLINE 0x01
#define PLATTER_ENCODER_FRESH 0x02
#define PLATTER_MOTOR_ON 0x04
#define PLATTER_NEEDS_RESTART 0x08  // stays off until enable motors is 0 for 50 ms, then 1

// CommandPayload.flags
#define COMMAND_PC_ALIVE 0x01
#define COMMAND_ENABLE_MOTORS 0x02

// PlatterCommand.flags
#define PLATTER_SPIN 0x01

// Arrays are [0] = left, [1] = right. Positive is clockwise, seen from above.
#pragma pack(push, 1)

typedef struct {
    float positionTurns;
    float velocity;        // turns per second
    float targetVelocity;  // after ramping; 0 when not spinning
    float torqueNm;        // commanded
    uint32_t errors;       // ODrive active errors, 0 = none
    uint8_t axisState;     // 1 = idle, 8 = motor on
    uint8_t flags;         // PLATTER_ONLINE and the ones after it
} PlatterState;

typedef struct {
    uint32_t uptimeMs;
    uint16_t knob[2];    // 0-4095, filtered
    uint16_t slider[2];  // 0-4095, filtered
    uint8_t button[2];   // 1 = pressed, debounced
    uint8_t flags;       // STATE_RECEIVING_COMMANDS
    PlatterState platter[2];
} StatePayload;

typedef struct {
    float busVolts;
    float busAmps;
    float motorAmps;
    float fetCelsius;
    uint32_t disarmReason;  // why the ODrive last switched its motor off
} PlatterTelemetry;

typedef struct {
    PlatterTelemetry platter[2];
    uint32_t commandsReceived;
    uint32_t commandsLost;
    uint32_t commandsCorrupted;
} TelemetryPayload;

typedef struct {
    uint8_t flags;            // PLATTER_SPIN
    float targetVelocity;     // turns per second (33 1/3 rpm = 0.556)
    float resistance;         // 0.0 = normal feel, 1.0 = heaviest
    float vibrationStrength;  // 0.0-1.0 of the STM32's limit
    float vibrationHz;
    uint16_t vibrationMs;     // duration
    uint8_t vibrationId;      // a new ID starts a new vibration
} PlatterCommand;

typedef struct {
    uint8_t flags;  // COMMAND_PC_ALIVE, COMMAND_ENABLE_MOTORS
    PlatterCommand platter[2];
} CommandPayload;

#pragma pack(pop)

static_assert(sizeof(PlatterState) == 22, "PlatterState layout");
static_assert(sizeof(StatePayload) == 59, "StatePayload layout");
static_assert(sizeof(PlatterTelemetry) == 20, "PlatterTelemetry layout");
static_assert(sizeof(TelemetryPayload) == 52, "TelemetryPayload layout");
static_assert(sizeof(PlatterCommand) == 20, "PlatterCommand layout");
static_assert(sizeof(CommandPayload) == 41, "CommandPayload layout");
