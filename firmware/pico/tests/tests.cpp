// Host tests for the parts without hardware. Run with tests/run.sh.
#include <math.h>
#include <stdio.h>
#include <string.h>

#include <random>
#include <vector>

#include "config.h"
#include "controls.h"
#include "dualsense_input.h"
#include "dualsense_output.h"
#include "packet.h"
#include "platter_commander.h"

namespace {

int failures = 0;

#define CHECK(condition)                                              \
    do {                                                              \
        if (!(condition)) {                                           \
            printf("FAILED %s:%d: %s\n", __FILE__, __LINE__, #condition); \
            ++failures;                                               \
        }                                                             \
    } while (0)

using Bytes = std::vector<uint8_t>;

Bytes encode(uint8_t type, uint8_t sequence, const void *payload, uint8_t size) {
    uint8_t frame[packet::MAX_FRAME];
    const size_t length = packet::encode(type, sequence, payload, size, frame);
    return Bytes(frame, frame + length);
}

struct Counts { int received = 0, corrupted = 0; };

Counts feed(packet::Receiver &receiver, const Bytes &bytes) {
    Counts counts;
    for (uint8_t byte : bytes) {
        const packet::Result result = receiver.push(byte);
        counts.received += result == packet::Result::Received;
        counts.corrupted += result == packet::Result::Corrupted;
    }
    return counts;
}

// The two test packets in the protocol document.
void testDocumentedPackets() {
    CHECK(packet::crc16(reinterpret_cast<const uint8_t *>("123456789"), 9) == 0x29B1);

    CommandPayload command{};
    Bytes idle = {0x03, 0x01, 0x03, 0x02, 0x29};
    idle.insert(idle.end(), 40, 0x01);
    idle.insert(idle.end(), {0x03, 0x30, 0x9F, 0x00});
    CHECK(encode(LINK_COMMAND, 0, &command, sizeof command) == idle);

    command.flags = COMMAND_PC_ALIVE | COMMAND_ENABLE_MOTORS;
    command.platter[0].flags = PLATTER_SPIN;
    command.platter[0].targetVelocity = 0.5f;
    Bytes spin = {0x07, 0x01, 0x03, 0x01, 0x29, 0x03, 0x01, 0x01, 0x01, 0x02, 0x3F};
    spin.insert(spin.end(), 34, 0x01);
    spin.insert(spin.end(), {0x03, 0x26, 0x8A, 0x00});
    CHECK(spin.size() == 49);
    CHECK(encode(LINK_COMMAND, 1, &command, sizeof command) == spin);
}

void testRoundTrips() {
    std::mt19937 random(1);
    packet::Receiver receiver;
    for (int i = 0; i < 20000; ++i) {
        Bytes payload;
        payload.reserve(1);
        payload.resize(random() % (packet::MAX_PAYLOAD + 1));
        for (uint8_t &byte : payload) byte = random() % 3 ? random() : 0;
        const Bytes frame = encode(random() % 256, i, payload.data(), payload.size());
        CHECK(frame.size() <= 136);
        for (size_t j = 0; j + 1 < frame.size(); ++j) CHECK(frame[j] != 0);
        CHECK(feed(receiver, frame).received == 1);
        CHECK(receiver.sequence() == static_cast<uint8_t>(i));
        CHECK(receiver.payloadSize() == payload.size());
        CHECK(payload.empty() || memcmp(receiver.payload(), payload.data(), payload.size()) == 0);
    }
    StatePayload state{};
    TelemetryPayload telemetry{};
    CHECK(encode(LINK_STATE, 0, &state, sizeof state).size() == 67);
    CHECK(encode(LINK_TELEMETRY, 0, &telemetry, sizeof telemetry).size() == 60);
}

void testDamagedStream() {
    std::mt19937 random(2);
    packet::Receiver receiver;
    StatePayload state{};
    const Bytes good = encode(LINK_STATE, 7, &state, sizeof state);

    CHECK(feed(receiver, Bytes(good.begin() + 20, good.end())).corrupted == 1);   // joined midway
    CHECK(feed(receiver, good).received == 1);
    CHECK(feed(receiver, Bytes(1000, 0x55)).received == 0);                       // too long
    CHECK(feed(receiver, {0x00}).corrupted == 1);
    CHECK(feed(receiver, good).received == 1);

    for (int i = 0; i < 20000; ++i) {
        Bytes bad = good;
        bad[random() % (bad.size() - 1)] ^= 1 + random() % 255;
        CHECK(feed(receiver, bad).received == 0);
        feed(receiver, {0x00});
        CHECK(feed(receiver, good).received == 1);
    }

    const Bytes otherVersion = {2, LINK_STATE, 0, 0};
    const uint16_t crc = packet::crc16(otherVersion.data(), 4);
    const Bytes frame = {3, 2, LINK_STATE, 1, 3, static_cast<uint8_t>(crc), static_cast<uint8_t>(crc >> 8), 0};
    CHECK((crc & 0xFF) && (crc >> 8));
    CHECK(feed(receiver, frame).corrupted == 1);
}

StatePayload restingBoard() {
    StatePayload state{};
    for (int side = 0; side < 2; ++side) {
        state.knob[side] = state.slider[side] = 2048;
        state.platter[side].flags = PLATTER_ONLINE | PLATTER_ENCODER_FRESH;
    }
    return state;
}

void testControls() {
    Controls controls;
    StatePayload state = restingBoard();
    GamepadState pad = controls.map(state);
    for (const GamepadState::Stick &stick : pad.stick) {
        CHECK(stick.x == 128);
        CHECK(stick.y >= 127 && stick.y <= 128);
    }
    CHECK(!pad.dpadLeft && !pad.dpadRight && !pad.square && !pad.circle);
    CHECK(!pad.stickPressed[0] && !pad.stickPressed[1]);

    state.slider[0] = 4095;
    state.slider[1] = 0;
    state.button[1] = 1;
    state.platter[0].velocity = 1.0f;     // clockwise at 360 degrees/s
    state.platter[1].velocity = -5.0f;
    pad = controls.map(state);
    CHECK(pad.stick[0].y == 0 && pad.stick[1].y == 255);
    CHECK(pad.stick[0].x == 255 && pad.stick[1].x == 0);
    CHECK(!pad.stickPressed[0] && pad.stickPressed[1]);

    // Spun by its motor, a platter reads as centered until the player pushes it.
    state.platter[0].velocity = state.platter[0].targetVelocity = 0.556f;
    CHECK(controls.map(state).stick[0].x == 128);
    state.platter[0].velocity = 0.0f;
    CHECK(controls.map(state).stick[0].x == 57);
    state.platter[0].velocity = NAN;
    CHECK(controls.map(state).stick[0].x == 128);
    state.platter[0].velocity = 1.0f;
    state.platter[0].flags = PLATTER_ONLINE;   // stale encoder
    CHECK(controls.map(state).stick[0].x == 128);
}

void testKnobRegions() {
    Controls controls;
    StatePayload state = restingBoard();
    auto at = [&](int value) {
        state.knob[0] = state.knob[1] = value;
        const GamepadState pad = controls.map(state);
        CHECK(pad.dpadLeft == pad.square && pad.dpadRight == pad.circle);
        return pad.dpadRight - pad.dpadLeft;
    };
    CHECK(at(0) == -1);
    CHECK(at(1400) == -1);   // past the edge, but not by enough
    CHECK(at(1430) == 0);
    CHECK(at(1340) == 0);
    CHECK(at(1300) == -1);
    CHECK(at(4095) == 1);
    CHECK(at(2700) == 1);
    CHECK(at(2660) == 0);
    CHECK(at(2760) == 0);
    CHECK(at(2800) == 1);
}

void testInputReport() {
    GamepadState pad;
    uint8_t report[dualsense::INPUT_REPORT_SIZE];
    dualsense::buildInputReport(pad, 5, 0, report);
    CHECK(report[0] == 128 && report[3] == 128 && report[6] == 5 && report[7] == 8 && report[8] == 0);
    pad.dpadLeft = pad.circle = true;
    pad.stickPressed[0] = pad.stickPressed[1] = true;
    dualsense::buildInputReport(pad, 5, 0, report);
    CHECK(report[7] == 0x46 && report[8] == 0xC0);
}

bool isIdle(const CommandPayload &command) {
    const CommandPayload zeros{};
    return memcmp(&command, &zeros, sizeof command) == 0;
}

CommandPayload spinning() {
    CommandPayload wanted{};
    wanted.flags = COMMAND_ENABLE_MOTORS;
    wanted.platter[0].flags = PLATTER_SPIN;
    wanted.platter[0].targetVelocity = 0.556f;
    wanted.platter[0].resistance = 0.4f;
    return wanted;
}

void testCommanderSafety() {
    PlatterCommander commander;
    CHECK(isIdle(commander.build(0)));
    commander.onGameCommand(spinning(), 0);   // no USB yet
    CHECK(isIdle(commander.build(1)));

    commander.setUsbActive(true);
    CHECK(isIdle(commander.build(2)));
    commander.onRumble({255, 255});           // rumble alone never does anything
    CHECK(isIdle(commander.build(3)));

    commander.onGameCommand(spinning(), 1000);
    CommandPayload command = commander.build(1010);
    CHECK(command.flags == (COMMAND_PC_ALIVE | COMMAND_ENABLE_MOTORS));
    CHECK(command.platter[0].flags == PLATTER_SPIN && command.platter[0].targetVelocity == 0.556f);

    // The game hangs: idle within 100 ms, counting the wait for the next COMMAND.
    CHECK(!isIdle(commander.build(1079)));
    CHECK(isIdle(commander.build(1090)));

    commander.onGameCommand(spinning(), 2000);
    CHECK(!isIdle(commander.build(2001)));
    commander.setUsbActive(false);            // unplugged or suspended
    CHECK(isIdle(commander.build(2002)));
    commander.setUsbActive(true);
    CHECK(isIdle(commander.build(2003)));     // and it stays idle until the game speaks again

    CommandPayload wild = spinning();
    wild.flags = 0xFF;
    wild.platter[0].targetVelocity = 1000.0f;
    wild.platter[0].resistance = NAN;
    wild.platter[1].targetVelocity = -INFINITY;
    wild.platter[1].resistance = 7.0f;
    commander.onGameCommand(wild, 3000);
    command = commander.build(3001);
    CHECK(command.flags == (COMMAND_PC_ALIVE | COMMAND_ENABLE_MOTORS));
    CHECK(command.platter[0].targetVelocity == config::MAX_TARGET_TURNS_PER_SECOND);
    CHECK(command.platter[0].resistance == 0.0f);
    CHECK(command.platter[1].targetVelocity == 0.0f && command.platter[1].resistance == 1.0f);
}

void testCommanderVibration() {
    PlatterCommander commander;
    commander.setUsbActive(true);
    CommandPayload wanted = spinning();
    commander.onGameCommand(wanted, 0);
    CHECK(commander.build(0).platter[0].vibrationId == 0);

    wanted.platter[1].vibrationId = 9;
    wanted.platter[1].vibrationStrength = 0.5f;
    wanted.platter[1].vibrationHz = 60.0f;
    wanted.platter[1].vibrationMs = 80;
    commander.onGameCommand(wanted, 10);
    const PlatterCommand first = commander.build(10).platter[1];
    CHECK(first.vibrationId != 0 && first.vibrationStrength == 0.5f && first.vibrationMs == 80);
    CHECK(commander.build(10).platter[0].vibrationId == 0);   // the other side stays still

    commander.onGameCommand(wanted, 20);                      // same ID: not a new vibration
    CHECK(commander.build(20).platter[1].vibrationId == first.vibrationId);

    commander.onRumble({0, 128});
    const PlatterCommand rumbling = commander.build(30).platter[1];
    CHECK(rumbling.vibrationId != first.vibrationId && rumbling.vibrationHz == config::WEAK_RUMBLE_HZ);
    commander.onGameCommand(wanted, 40);
    CHECK(commander.build(40).platter[1].vibrationId == rumbling.vibrationId);
    commander.onRumble({0, 0});
    const PlatterCommand stopped = commander.build(40).platter[1];
    CHECK(stopped.vibrationId != rumbling.vibrationId && stopped.vibrationStrength == 0.0f);

    for (int i = 1; i <= 600; ++i) {                          // the ID wraps without using 0
        commander.onRumble({static_cast<uint8_t>(i % 2 ? 200 : 0), 0});
        CHECK(commander.build(40).platter[0].vibrationId != 0);
    }
}

void testRumbleReports() {
    uint8_t report[48] = {dualsense::OUTPUT_REPORT_ID};
    Rumble rumble;
    report[1] = 0x02;      // what SDL sends to firmware 2.24 and newer
    report[39] = 0x04;
    report[3] = 40;
    report[4] = 90;
    CHECK(dualsense::parseOutputReport(report, sizeof report, rumble));
    CHECK(rumble.strong == 90 && rumble.weak == 40);

    uint8_t stop[48] = {dualsense::OUTPUT_REPORT_ID};   // SDL's "stop": no flags at all
    CHECK(dualsense::parseOutputReport(stop, sizeof stop, rumble));
    CHECK(rumble.strong == 0 && rumble.weak == 0);

    CHECK(!dualsense::parseOutputReport(report, 20, rumble));
}

}  // namespace

int main() {
    testDocumentedPackets();
    testRoundTrips();
    testDamagedStream();
    testControls();
    testKnobRegions();
    testInputReport();
    testCommanderSafety();
    testCommanderVibration();
    testRumbleReports();
    if (failures) printf("%d checks failed\n", failures);
    else puts("All tests passed");
    return failures != 0;
}
