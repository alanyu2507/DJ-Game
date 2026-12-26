#include "packet.h"

#include <string.h>

#include "link_protocol.h"

namespace packet {
namespace {

size_t cobsEncode(const uint8_t *in, size_t size, uint8_t *out) {
    size_t codeAt = 0;
    size_t written = 1;
    uint8_t code = 1;
    for (size_t i = 0; i < size; ++i) {
        if (in[i] != 0) {
            out[written++] = in[i];
            ++code;
        }
        if (in[i] == 0 || code == 0xFF) {
            out[codeAt] = code;
            codeAt = written++;
            code = 1;
        }
    }
    out[codeAt] = code;
    return written;
}

// Returns the decoded size, or 0 if the data is not valid COBS.
size_t cobsDecode(const uint8_t *in, size_t size, uint8_t *out) {
    size_t read = 0;
    size_t written = 0;
    while (read < size) {
        const uint8_t code = in[read++];
        const size_t run = code - 1u;
        if (code == 0 || read + run > size) return 0;
        memcpy(out + written, in + read, run);
        read += run;
        written += run;
        if (code != 0xFF && read < size) out[written++] = 0;
    }
    return written;
}

}  // namespace

// CRC-16/CCITT-FALSE
uint16_t crc16(const uint8_t *data, size_t size) {
    uint16_t crc = 0xFFFF;
    for (size_t i = 0; i < size; ++i) {
        uint8_t x = static_cast<uint8_t>((crc >> 8) ^ data[i]);
        x ^= x >> 4;
        crc = static_cast<uint16_t>((crc << 8) ^ (x << 12) ^ (x << 5) ^ x);
    }
    return crc;
}

size_t encode(uint8_t type, uint8_t sequence, const void *payload, uint8_t payloadSize,
              uint8_t frame[MAX_FRAME]) {
    if (payloadSize > MAX_PAYLOAD) return 0;

    uint8_t raw[MAX_PACKET] = {LINK_PROTOCOL_VERSION, type, sequence, payloadSize};
    size_t size = HEADER_SIZE + payloadSize;
    memcpy(raw + HEADER_SIZE, payload, payloadSize);
    const uint16_t crc = crc16(raw, size);
    raw[size++] = static_cast<uint8_t>(crc);
    raw[size++] = static_cast<uint8_t>(crc >> 8);

    const size_t encoded = cobsEncode(raw, size, frame);
    frame[encoded] = 0;
    return encoded + 1;
}

Result Receiver::push(uint8_t byte) {
    if (byte != 0) {
        if (size_ == sizeof encoded_) tooLong_ = true;
        else encoded_[size_++] = byte;
        return Result::Incomplete;
    }
    const bool empty = size_ == 0;
    const bool valid = !empty && !tooLong_ && decode();
    size_ = 0;
    tooLong_ = false;
    if (empty) return Result::Incomplete;
    return valid ? Result::Received : Result::Corrupted;
}

bool Receiver::decode() {
    const size_t size = cobsDecode(encoded_, size_, packet_);
    if (size < HEADER_SIZE + CRC_SIZE) return false;
    if (size != HEADER_SIZE + packet_[3] + CRC_SIZE) return false;
    const uint16_t crc = static_cast<uint16_t>(packet_[size - 2] | (packet_[size - 1] << 8));
    return crc == crc16(packet_, size - CRC_SIZE) && packet_[0] == LINK_PROTOCOL_VERSION;
}

}  // namespace packet
