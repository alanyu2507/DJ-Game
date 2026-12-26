// Link framing: header + payload + CRC-16, COBS-encoded and ended by one 0x00.
// No hardware in here, so the tests run it on a PC.
#pragma once
#include <stddef.h>
#include <stdint.h>

namespace packet {

constexpr size_t HEADER_SIZE = 4;
constexpr size_t CRC_SIZE = 2;
constexpr size_t MAX_PAYLOAD = 128;
constexpr size_t MAX_PACKET = HEADER_SIZE + MAX_PAYLOAD + CRC_SIZE;
constexpr size_t MAX_FRAME = MAX_PACKET + 2;   // COBS adds one byte, then the 0x00

uint16_t crc16(const uint8_t *data, size_t size);

// Writes a complete frame, 0x00 included. Returns its size.
size_t encode(uint8_t type, uint8_t sequence, const void *payload, uint8_t payloadSize,
              uint8_t frame[MAX_FRAME]);

enum class Result : uint8_t { Incomplete, Received, Corrupted };

// Turns a stream of bytes back into messages.
class Receiver {
public:
    // After Received, type(), payload() and payloadSize() hold until the next push().
    Result push(uint8_t byte);

    uint8_t type() const { return packet_[1]; }
    uint8_t sequence() const { return packet_[2]; }
    uint8_t payloadSize() const { return packet_[3]; }
    const uint8_t *payload() const { return packet_ + HEADER_SIZE; }

private:
    bool decode();

    uint8_t encoded_[MAX_FRAME];
    uint8_t packet_[MAX_FRAME];
    size_t size_ = 0;
    bool tooLong_ = false;
};

}  // namespace packet
