// Host tests for the parts without hardware. Run with tests/run.sh.
#include <math.h>
#include <stdio.h>
#include <string.h>

#include <random>
#include <vector>

#include "config.h"
#include "controls.h"
#include "dj_protocol.h"
#include "dualsense_input.h"
#include "dualsense_output.h"
#include "platter_commander.h"

using namespace dj;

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

template <typename T>
Bytes encode(dj::PacketEncoder &encoder, dj::MessageType type, const T &payload) {
    uint8_t frame[dj::MAX_ENCODED];
    const size_t length = encoder.encode(type, &payload, sizeof payload, frame);
    return Bytes(frame, frame + length);
}

// The two test packets in PROTOCOL.md.
void testDocumentedPackets() {
    CHECK(dj::crc16(reinterpret_cast<const uint8_t *>("123456789"), 9) == 0x29B1);

    dj::PacketEncoder encoder;
    CommandPayload command{};
    Bytes idle = {0x03, 0x01, 0x03, 0x02, 0x29};
    idle.insert(idle.end(), 40, 0x01);
    idle.insert(idle.end(), {0x03, 0x30, 0x9F, 0x00});
    CHECK(encode(encoder, dj::MessageType::Command, command) == idle);

    command.flags = COMMAND_PC_ALIVE | COMMAND_ENABLE_MOTORS;
    command.platter[0].flags = PLATTER_SPIN;
    command.platter[0].targetVelocity = 0.5f;
    Bytes spin = {0x07, 0x01, 0x03, 0x01, 0x29, 0x03, 0x01, 0x01, 0x01, 0x02, 0x3F};
    spin.insert(spin.end(), 34, 0x01);
    spin.insert(spin.end(), {0x03, 0x26, 0x8A, 0x00});
    CHECK(spin.size() == 49);
    CHECK(encode(encoder, dj::MessageType::Command, command) == spin);
}

// A line with noise on it: every good packet still arrives, and no bad one does.
void testDamagedStream() {
    std::mt19937 random(2);
    dj::PacketEncoder encoder;
    dj::PacketDecoder decoder;
    auto received = [&](const Bytes &bytes) {
        int count = 0;
        for (uint8_t byte : bytes) count += decoder.feed(byte);
        return count;
    };
    StatePayload state{};
    const Bytes first = encode(encoder, dj::MessageType::State, state);
    CHECK(first.size() == 67);
    CHECK(received(Bytes(first.begin() + 20, first.end())) == 0);   // joined midway
    for (int i = 0; i < 20000; ++i) {
        for (uint8_t *byte = reinterpret_cast<uint8_t *>(&state); byte < reinterpret_cast<uint8_t *>(&state + 1); ++byte) {
            *byte = random() % 3 ? random() : 0;
        }
        const Bytes good = encode(encoder, dj::MessageType::State, state);
        Bytes bad = good;
        bad[random() % (bad.size() - 1)] ^= 1 + random() % 255;
        CHECK(received(bad) == 0);
        received({0x00});
        CHECK(received(good) == 1);
        StatePayload copy;
        CHECK(decoder.type() == dj::MessageType::State && decoder.read(copy));
        CHECK(memcmp(&copy, &state, sizeof copy) == 0);
        TelemetryPayload other;
        CHECK(!decoder.read(other));
    }
}

StatePayload restingBoard() {
    StatePayload state{};
    for (int side = 0; side < 2; ++side) {
        state.knob[side] = state.slider[side] = 2048;
        state.platter[side].flags = PLATTER_ONLINE | PLATTER_ENCODER_OK;
    }
    return state;
}

// Feeds a STATE every 2 ms for this long, each one after `change(seconds)`.
template <typename Change>
GamepadState run(Controls &controls, StatePayload &state, int ms, Change change) {
    GamepadState pad;
    for (int i = 0; i < ms / 2; ++i) {
        state.uptimeMs += 2;
        change(state.uptimeMs / 1000.0f);
        pad = controls.map(state);
    }
    return pad;
}

GamepadState run(Controls &controls, StatePayload &state, int ms) {
    return run(controls, state, ms, [](float) {});
}

void testControls() {
    Controls controls;
    StatePayload state = restingBoard();
    GamepadState pad = run(controls, state, 500);
    for (const GamepadState::Stick &stick : pad.stick) {
        CHECK(stick.x == 128);
        CHECK(stick.y >= 127 && stick.y <= 128);
    }
    CHECK(!pad.dpadLeft && !pad.dpadRight && !pad.square && !pad.circle);
    CHECK(!pad.stickPressed[0] && !pad.stickPressed[1]);

    // The left side of the game: left platter, but right slider, knob and button.
    state.slider[1] = 4095;
    state.slider[0] = 0;
    state.button[0] = 1;
    state.knob[1] = 0;
    state.platter[0].velocity = 1.0f;     // clockwise at 360 degrees/s
    state.platter[1].velocity = -5.0f;
    pad = run(controls, state, 500);
    CHECK(pad.stick[0].y == 0 && pad.stick[1].y == 255);
    CHECK(pad.stick[0].x == 255 && pad.stick[1].x == 0);
    CHECK(!pad.stickPressed[0] && pad.stickPressed[1]);
    CHECK(pad.dpadLeft && !pad.square);

    state.platter[0].velocity = NAN;
    CHECK(run(controls, state, 2).stick[0].x == 128);
    state.platter[0].velocity = 1.0f;
    state.platter[0].flags = PLATTER_ONLINE;   // stale encoder
    CHECK(run(controls, state, 1000).stick[0].x == 128);
}

constexpr float SPIN = 0.556f;

// A motor that runs far from evenly: cogging, an off-center platter, a wrong speed, noise.
struct RoughMotor {
    std::mt19937 random{3};
    std::normal_distribution<float> noise{0.0f, 0.05f};
    float wave(float hz, float size, float seconds) { return size * sinf(2.0f * static_cast<float>(M_PI) * hz * seconds); }
    float ripple(float seconds) {
        return wave(SPIN * 11, 0.2f, seconds) + wave(SPIN, 0.05f, seconds) - 0.02f + noise(random);
    }
};

void testHands() {
    Controls controls;
    StatePayload state = restingBoard();
    RoughMotor motor;
    float hand = 0.0f;
    float hit = 0.0f;
    auto turning = [&](float seconds) {
        PlatterState &platter = state.platter[0];
        platter.targetVelocity = SPIN;
        platter.velocity = SPIN + hand + motor.ripple(seconds) + motor.wave(50.0f, hit, seconds);
    };
    run(controls, state, 1000);

    // Starting: the target climbs for half a second and the platter lags behind it.
    int moved = 0;
    for (int i = 0; i < 250; ++i) {
        state.platter[0].targetVelocity = SPIN * i / 250;
        state.platter[0].velocity = SPIN * (i > 60 ? i - 60 : 0) / 250;
        moved += run(controls, state, 2).stick[0].x != 128;
    }
    // Left alone for a minute, vibrating all through the second half.
    for (int i = 0; i < 30000; ++i) {
        hit = i <= 15000 ? 0.0f : i % 500 < 65 ? 1.0f : 0.3f;   // a hum with a hard hit every second
        moved += run(controls, state, 2, turning).stick[0].x != 128;
    }
    CHECK(moved == 0);
    hit = 0.0f;

    // {push, how soon it has to count in ms}, then where the stick settles
    const struct { float push; int soon; } PUSHES[] = {{-SPIN, 90}, {0.5f, 100}, {-0.25f, 250}, {0.2f, 350}};
    for (const auto &[push, soon] : PUSHES) {
        hand = push;
        CHECK(run(controls, state, soon, turning).stick[0].x != 128);
        run(controls, state, 300, turning);
        float sum = 0.0f;
        for (int i = 0; i < 500; ++i) sum += run(controls, state, 2, turning).stick[0].x - 128.0f;
        CHECK(fabsf(sum / 500 / 128 - push) < 0.05f);
        hand = 0.0f;
        run(controls, state, 700, turning);
        moved = 0;
        for (int i = 0; i < 1000; ++i) moved += run(controls, state, 2, turning).stick[0].x != 128;
        CHECK(moved == 0);
    }

    // The motor is switched off and the platter coasts to a stop.
    for (int i = 0; i < 1000; ++i) {
        state.platter[0].targetVelocity = 0.0f;
        state.platter[0].velocity = SPIN * (1000 - i) / 1000;
        CHECK(run(controls, state, 2).stick[0].x == 128);
    }
}

void testSliderHolds() {
    std::mt19937 random(4);
    Controls controls;
    StatePayload state = restingBoard();
    auto noisy = [&](int position) {
        return [&state, &random, position](float) {
            const int value = position + static_cast<int>(random() % 121) - 60;
            state.slider[1] = static_cast<uint16_t>(value < 0 ? 0 : value > 4095 ? 4095 : value);
        };
    };
    int last = 128;
    for (int position : {2048, 1000, 1200, 3500, 3300}) {
        const int y = run(controls, state, 600, noisy(position)).stick[0].y;
        for (int i = 0; i < 5000; ++i) CHECK(run(controls, state, 2, noisy(position)).stick[0].y == y);
        CHECK(abs(y - (255 - position * 255 / 4095)) <= 6);
        CHECK(position == 2048 || y != last);
        last = y;
    }
    CHECK(run(controls, state, 300, noisy(4095)).stick[0].y == 0);
    CHECK(run(controls, state, 300, noisy(0)).stick[0].y == 255);
}

void testKnobRegions() {
    Controls controls;
    StatePayload state = restingBoard();
    auto at = [&](int value) {
        state.knob[0] = state.knob[1] = value;
        const GamepadState pad = run(controls, state, 2);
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


    wanted.platter[1].vibrationStrength = 0.2f;               // it may change while it plays
    wanted.platter[1].vibrationHz = 5.0f;
    commander.onGameCommand(wanted, 30);
    CHECK(commander.build(30).platter[1].vibrationId == first.vibrationId);
    CHECK(commander.build(30).platter[1].vibrationStrength == 0.2f);
    CHECK(commander.build(30).platter[1].vibrationHz == config::MIN_VIBRATION_HZ);
}

void testCommanderRumble() {
    PlatterCommander commander;
    commander.setUsbActive(true);
    CommandPayload wanted = spinning();
    commander.onRumble({0, 128});

    int started = 0;
    uint8_t id = 0;
    for (uint32_t now = 0; now < 1000; now += 10) {           // it carries on without a gap
        commander.onGameCommand(wanted, now);
        const PlatterCommand rumbling = commander.build(now).platter[1];
        CHECK(rumbling.vibrationMs == 500 && rumbling.vibrationHz == config::WEAK_RUMBLE_HZ);
        CHECK(rumbling.vibrationStrength > 0.49f);
        started += rumbling.vibrationId != id;
        id = rumbling.vibrationId;
    }
    CHECK(started == 4);

    commander.onRumble({255, 0});                             // a change takes effect at once
    commander.onGameCommand(wanted, 1000);
    CHECK(commander.build(1000).platter[1].vibrationStrength == 1.0f);

    wanted.platter[1].vibrationId = 3;                        // the game's own hit goes first
    wanted.platter[1].vibrationStrength = 0.7f;
    wanted.platter[1].vibrationHz = 80.0f;
    wanted.platter[1].vibrationMs = 70;
    commander.onGameCommand(wanted, 1010);
    CHECK(commander.build(1010).platter[1].vibrationHz == 80.0f);
    commander.onGameCommand(wanted, 1070);
    CHECK(commander.build(1070).platter[1].vibrationHz == 80.0f);
    CHECK(commander.build(1080).platter[1].vibrationHz == config::STRONG_RUMBLE_HZ);

    id = commander.build(1080).platter[1].vibrationId;
    commander.onRumble({0, 0});
    CHECK(commander.build(1090).platter[1].vibrationId == id);
    CHECK(commander.build(1090).platter[1].vibrationStrength == 0.0f);

    wanted.flags = 0;                                         // motors off: rumble is ignored
    commander.onRumble({255, 255});
    commander.onGameCommand(wanted, 1100);
    CHECK(commander.build(1100).flags == COMMAND_PC_ALIVE);
    CHECK(commander.build(1100).platter[1].vibrationStrength == 0.0f);

    wanted.flags = COMMAND_ENABLE_MOTORS;
    for (int i = 1; i <= 600; ++i) {                          // the ID wraps without using 0
        commander.onRumble({static_cast<uint8_t>(i % 2 ? 200 : 0), 0});
        commander.onGameCommand(wanted, 1100 + i * 10);
        CHECK(commander.build(1100 + i * 10).platter[0].vibrationId != 0);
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
    testDamagedStream();
    testControls();
    testHands();
    testSliderHolds();
    testKnobRegions();
    testInputReport();
    testCommanderSafety();
    testCommanderVibration();
    testCommanderRumble();
    testRumbleReports();
    if (failures) printf("%d checks failed\n", failures);
    else puts("All tests passed");
    return failures != 0;
}
