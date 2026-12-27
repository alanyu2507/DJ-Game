// The UART protocol between the STM32 and the Pico. Both firmwares and the PC
// tests build this same file, so the two boards can't disagree about it.
//
// A packet is:   version, type, sequence, length, payload, CRC-16 (low byte first)
// On the wire it is COBS-encoded, which removes every zero byte, and then ends
// with one zero. After any corruption the receiver simply waits for the next
// zero, so damage can't spread past the packets it touched.
//
// Change PROTOCOL_VERSION whenever a payload or the packet layout changes.
#pragma once
#include <stddef.h>
#include <stdint.h>

namespace dj {

constexpr uint8_t PROTOCOL_VERSION = 1;
constexpr uint32_t BAUD_RATE = 921600;

constexpr size_t HEADER_SIZE = 4;
constexpr size_t CRC_SIZE = 2;
constexpr size_t MAX_PAYLOAD = 128;
constexpr size_t MAX_PACKET = HEADER_SIZE + MAX_PAYLOAD + CRC_SIZE;
constexpr size_t MAX_ENCODED = MAX_PACKET + 2;   // one COBS byte and the final zero

enum class MessageType : uint8_t {
    State = 1,       // STM32 -> Pico, 500 Hz
    Telemetry = 2,   // STM32 -> Pico, 10 Hz
    Command = 3,     // Pico -> STM32, 100 Hz
};

// Platter arrays are indexed 0 = left, 1 = right.
// Positive position, speed and torque all mean clockwise, seen from above.
// Both processors are little-endian, so payloads are sent as they are in memory.
#pragma pack(push, 1)

// --- State ---

enum StateFlag : uint8_t {
    STATE_COMMANDS_ARRIVING = 1 << 0,   // the STM32 hears the Pico
    STATE_DETECTS_HOLDS = 1 << 1,       // always set by firmware that has PLATTER_HELD
};

enum PlatterFlag : uint8_t {
    PLATTER_ONLINE = 1 << 0,
    PLATTER_ENCODER_OK = 1 << 1,
    PLATTER_MOTOR_ON = 1 << 2,
    PLATTER_NEEDS_RESTART = 1 << 3,     // stays off until the Pico sends "off", then "on"
    PLATTER_HELD = 1 << 4,              // the player has it, so the motor lets it turn freely
};

struct PlatterState {
    float positionTurns;
    float velocity;         // turns per second
    float targetVelocity;   // after ramping; 0 when not spinning, by hand or held
    float torqueNm;         // commanded
    uint32_t errors;        // ODrive active errors
    uint8_t axisState;      // ODrive axis state: 1 = idle, 8 = motor on
    uint8_t flags;          // PlatterFlag
};

struct StatePayload {
    uint32_t uptimeMs;
    uint16_t knob[2];       // 0-4095
    uint16_t slider[2];     // 0-4095
    uint8_t button[2];      // 1 = pressed
    uint8_t flags;          // StateFlag
    PlatterState platter[2];
};

// --- Telemetry ---

struct PlatterTelemetry {
    float busVolts;
    float busAmps;
    float motorAmps;
    float fetCelsius;
    uint32_t disarmReason;  // why the ODrive last switched its motor off
};

struct TelemetryPayload {
    PlatterTelemetry platter[2];
    uint32_t commandsReceived;
    uint32_t commandsLost;
    uint32_t commandsCorrupted;
};

// --- Command ---
// Always the complete wanted state, resent even when nothing changes, so that
// silence always means stop. All zeros means motors idle.

enum CommandFlag : uint8_t {
    COMMAND_PC_ALIVE = 1 << 0,
    COMMAND_ENABLE_MOTORS = 1 << 1,
    COMMAND_CLICK_STRENGTH = 0xFC,  // the upper six bits, in 5% of the tuned strength; 0 = as tuned
};

// How strong the clicks of both platters should be, 1 = as tuned.
constexpr float clickStrength(uint8_t commandFlags) {
    return commandFlags >> 2 ? (commandFlags >> 2) * 0.05f : 1.0f;
}

enum PlatterCommandFlag : uint8_t {
    PLATTER_SPIN = 1 << 0,
    PLATTER_BY_HAND = 1 << 1,     // no motor, only drag and clicks; wins over PLATTER_SPIN
    PLATTER_CLICKS = 0xF0,        // the upper four bits: clicks per turn, 0 for none
};

constexpr uint8_t clicksPerTurn(uint8_t platterCommandFlags) { return platterCommandFlags >> 4; }

struct PlatterCommand {
    uint8_t flags;                // PlatterCommandFlag
    float targetVelocity;         // turns per second
    float resistance;             // 0 = normal feel, 1 = heaviest
    float vibrationStrength;      // 0 to 1 of the STM32's limit; may change while playing
    float vibrationHz;            // 10 to 200; may change while playing
    uint16_t vibrationMs;
    uint8_t vibrationId;          // a new value starts a new vibration; resending doesn't
};

struct CommandPayload {
    uint8_t flags;                // CommandFlag
    PlatterCommand platter[2];
};

#pragma pack(pop)

static_assert(sizeof(StatePayload) == 59, "changed payload: raise PROTOCOL_VERSION");
static_assert(sizeof(TelemetryPayload) == 52, "changed payload: raise PROTOCOL_VERSION");
static_assert(sizeof(CommandPayload) == 41, "changed payload: raise PROTOCOL_VERSION");

// CRC-16/CCITT-FALSE. The check value for "123456789" is 0x29B1.
uint16_t crc16(const uint8_t* data, size_t length);

// Turns payloads into bytes for the wire. Use one per direction: it numbers
// the packets.
class PacketEncoder {
public:
    // Writes a complete packet to out and returns its size, or 0 if the payload
    // is too long.
    size_t encode(MessageType type, const void* payload, size_t length, uint8_t (&out)[MAX_ENCODED]);

private:
    uint8_t sequence_ = 0;
};

struct LinkStats {
    uint32_t received = 0;
    uint32_t lost = 0;           // gaps in the sequence numbers
    uint32_t corrupted = 0;      // bad framing, length or CRC
    uint32_t wrongVersion = 0;   // intact, but from different firmware
};

// Turns bytes from the wire back into packets.
class PacketDecoder {
public:
    // Feed every received byte. Returns true when it completes a good packet,
    // which stays readable until the next call.
    bool feed(uint8_t byte);

    MessageType type() const { return MessageType(buffer_[1]); }

    // Copies the payload out. Returns false if its size doesn't match.
    template <typename T>
    bool read(T& payload) const { return copyPayload(&payload, sizeof payload); }

    // Call when the link drops, so a restarted sender isn't counted as loss.
    void forgetSequence() { sequenceKnown_ = false; }

    const LinkStats& stats() const { return stats_; }

private:
    bool copyPayload(void* out, size_t length) const;
    size_t removeCobs(size_t length);
    bool isIntact(size_t length) const;
    void countLost(uint8_t sequence);

    uint8_t buffer_[MAX_ENCODED];
    size_t length_ = 0;
    bool overflowed_ = false;
    bool sequenceKnown_ = false;
    uint8_t nextSequence_ = 0;
    LinkStats stats_;
};

// Decides whether the other side is still there.
class LinkMonitor {
public:
    explicit LinkMonitor(uint32_t timeoutMs) : timeoutMs_(timeoutMs) {}
    void packetArrived(uint32_t nowMs) { alive_ = true; lastMs_ = nowMs; }
    // Once lost, stays lost until another packet arrives.
    bool update(uint32_t nowMs) {
        if (nowMs - lastMs_ > timeoutMs_) alive_ = false;
        return alive_;
    }
    bool alive() const { return alive_; }

private:
    uint32_t timeoutMs_;
    uint32_t lastMs_ = 0;
    bool alive_ = false;
};

}  // namespace dj
