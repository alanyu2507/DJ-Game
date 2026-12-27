#include "dj_protocol.h"
#include <string.h>

namespace dj {

// MAX_PACKET stays under 254 bytes, so COBS never needs a second overhead byte.
static_assert(MAX_PACKET < 254, "COBS code below handles short packets only");

uint16_t crc16(const uint8_t* data, size_t length) {
    uint16_t crc = 0xFFFF;
    for (size_t i = 0; i < length; i++) {
        crc ^= uint16_t(data[i] << 8);
        for (int bit = 0; bit < 8; bit++) {
            crc = uint16_t(crc & 0x8000 ? (crc << 1) ^ 0x1021 : crc << 1);
        }
    }
    return crc;
}

// Each zero is replaced by the distance to the next one. The extra first byte
// holds the distance to the first zero.
static size_t addCobs(const uint8_t* in, size_t length, uint8_t* out) {
    size_t codeAt = 0, outAt = 1;
    for (size_t i = 0; i < length; i++) {
        if (in[i] != 0) {
            out[outAt++] = in[i];
        } else {
            out[codeAt] = uint8_t(outAt - codeAt);
            codeAt = outAt++;
        }
    }
    out[codeAt] = uint8_t(outAt - codeAt);
    out[outAt++] = 0;
    return outAt;
}

size_t PacketEncoder::encode(MessageType type, const void* payload, size_t length,
                             uint8_t (&out)[MAX_ENCODED]) {
    if (length > MAX_PAYLOAD) return 0;
    uint8_t packet[MAX_PACKET];
    packet[0] = PROTOCOL_VERSION;
    packet[1] = uint8_t(type);
    packet[2] = sequence_++;
    packet[3] = uint8_t(length);
    memcpy(packet + HEADER_SIZE, payload, length);
    const size_t crcAt = HEADER_SIZE + length;
    const uint16_t crc = crc16(packet, crcAt);
    packet[crcAt] = uint8_t(crc);
    packet[crcAt + 1] = uint8_t(crc >> 8);
    return addCobs(packet, crcAt + CRC_SIZE, out);
}

bool PacketDecoder::feed(uint8_t byte) {
    if (byte != 0) {
        if (length_ < sizeof buffer_) buffer_[length_++] = byte;
        else overflowed_ = true;
        return false;
    }

    const size_t encodedLength = length_;
    const bool overflowed = overflowed_;
    length_ = 0;
    overflowed_ = false;
    if (encodedLength == 0) return false;   // two zeros in a row: nothing in between

    if (overflowed || !isIntact(removeCobs(encodedLength))) {
        stats_.corrupted++;
        return false;
    }
    if (buffer_[0] != PROTOCOL_VERSION) {
        stats_.wrongVersion++;
        return false;
    }
    countLost(buffer_[2]);
    stats_.received++;
    return true;
}

// Decodes in place; the result is always shorter. Returns 0 if malformed.
size_t PacketDecoder::removeCobs(size_t length) {
    size_t inAt = 0, outAt = 0;
    while (inAt < length) {
        const size_t blockEnd = inAt + buffer_[inAt];
        if (blockEnd > length) return 0;
        inAt++;
        while (inAt < blockEnd) buffer_[outAt++] = buffer_[inAt++];
        if (inAt < length) buffer_[outAt++] = 0;
    }
    return outAt;
}

bool PacketDecoder::isIntact(size_t length) const {
    if (length < HEADER_SIZE + CRC_SIZE) return false;
    const size_t crcAt = length - CRC_SIZE;
    if (buffer_[3] != crcAt - HEADER_SIZE) return false;
    const uint16_t sent = uint16_t(buffer_[crcAt] | buffer_[crcAt + 1] << 8);
    return crc16(buffer_, crcAt) == sent;
}

void PacketDecoder::countLost(uint8_t sequence) {
    if (sequenceKnown_) stats_.lost += uint8_t(sequence - nextSequence_);
    sequenceKnown_ = true;
    nextSequence_ = uint8_t(sequence + 1);
}

bool PacketDecoder::copyPayload(void* out, size_t length) const {
    if (buffer_[3] != length) return false;
    memcpy(out, buffer_ + HEADER_SIZE, length);
    return true;
}

}  // namespace dj
