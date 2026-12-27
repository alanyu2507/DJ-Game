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
    pad = run(controls, state, 500);
    CHECK(pad.stick[0].y == 0 && pad.stick[1].y == 255);
    CHECK(!pad.stickPressed[0] && pad.stickPressed[1]);
    CHECK(pad.dpadLeft && !pad.square);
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

// A board whose left platter turns at `speed`, while its motor wants `target`.
struct Platter {
    Controls controls;
    StatePayload state = restingBoard();
    RoughMotor motor;
    float target = 0.0f;
    float speed = 0.0f;
    float shaking = 0.0f;
    bool held = false;

    uint8_t angle = 128;

    uint8_t run(int ms) {
        PlatterState &platter = state.platter[0];
        for (int i = 0; i < ms / 2; ++i) {
            state.uptimeMs += 2;
            const float seconds = state.uptimeMs / 1000.0f;
            platter.targetVelocity = held ? 0.0f : target;
            platter.velocity = speed + (target != 0.0f && !held ? motor.ripple(seconds) : 0.0f)
                             + motor.wave(50.0f, shaking, seconds);
            platter.positionTurns += platter.velocity / 500.0f;
            const uint8_t usable = PLATTER_ONLINE | PLATTER_ENCODER_OK;
            platter.flags = held ? usable | PLATTER_HELD : usable;
            angle = controls.map(state).stick[0].x;
        }
        return angle;
    }
};

bool near(int a, int b, int slack) {
    const int apart = (a - b) & 0xFF;
    return apart <= slack || apart >= 256 - slack;
}

// With an STM32 that notices holds.
void testHeldPlatter() {
    Platter p;
    p.state.flags = STATE_COMMANDS_ARRIVING | STATE_DETECTS_HOLDS;
    CHECK(p.run(500) == 128);

    p.target = p.speed = SPIN;
    p.shaking = 0.3f;
    for (int i = 0; i < 100; ++i) CHECK(p.run(100) == 128);   // the motor's turning never counts
    p.speed = 0.1f;                                           // nor does anything before the hold
    CHECK(p.run(20) == 128);

    p.held = true;
    p.speed = 0.0f;
    for (int i = 0; i < 1000; ++i) CHECK(near(p.run(2), 128, 0));   // held still: exactly still
    p.speed = 0.5f;
    CHECK(near(p.run(250), 128 + 32, 1));                     // an eighth of a turn
    p.speed = -2.0f;
    CHECK(near(p.run(1000), 128 + 32 - 512, 2));              // two fast turns back
    p.speed = -0.02f;
    const uint8_t before = p.angle;
    CHECK(near(p.run(6250), before - 32, 1));                 // slowly counts just as much

    p.held = false;
    p.speed = SPIN;
    const uint8_t resting = p.run(2);
    for (int i = 0; i < 100; ++i) CHECK(p.run(20) == resting);

    // The link breaks: buttons let go, but the angle stays.
    CHECK(p.controls.released().stick[0].x == resting && p.controls.released().stick[0].y == 128);

    // The motor stops by itself: running down doesn't count, turning the free platter does.
    p.shaking = 0.0f;
    p.target = 0.0f;
    for (int i = 100; i >= 0; --i) {
        p.speed = SPIN * i / 100;
        CHECK(near(p.run(20), resting, 3));
    }
    const uint8_t stopped = p.run(500);
    CHECK(stopped == p.angle);
    p.speed = 0.25f;
    CHECK(near(p.run(1000), stopped + 64, 1));

    p.state.platter[0].positionTurns = 0.0f;                  // the encoder starts over
    p.speed = 0.0f;
    CHECK(near(p.run(100), stopped + 64, 1));
}

// The angle counts from click to click, and a part that wasn't finished is gone after letting go.
void testClicks() {
    for (const int clicks : {3, 8}) {
        const float part = 256.0f / clicks;
        Platter p;
        p.controls.setClicks(0, static_cast<uint8_t>(clicks));
        p.state.flags = STATE_COMMANDS_ARRIVING | STATE_DETECTS_HOLDS;
        p.target = p.speed = SPIN;
        float expected = 128.0f;
        const auto turn = [&p](float turns) {   // half a turn per second
            p.held = true;
            p.speed = turns > 0.0f ? 0.5f : -0.5f;
            p.run(static_cast<int>(lroundf(fabsf(turns) * 1000.0f)) * 2);
            p.speed = 0.0f;
            p.run(100);
        };
        const auto letGo = [&p] {
            p.held = false;
            p.speed = SPIN;
            p.run(300);
        };
        p.run(300);
        for (int i = 0; i < 40; ++i) {          // many holds, each a little over one part
            turn(1.3f / clicks);
            CHECK(near(p.angle, static_cast<int>(lroundf(expected + 1.3f * part)) & 0xFF, 2));
            letGo();
            expected = fmodf(expected + part, 256.0f);
            CHECK(near(p.angle, static_cast<int>(lroundf(expected)), 1));
        }
        const uint8_t before = p.angle;
        turn(-0.8f / clicks);                   // not far enough
        letGo();
        CHECK(p.angle == before);
        turn(-2.2f / clicks);
        letGo();
        CHECK(near(p.angle, static_cast<int>(lroundf(before - 2.0f * part)) & 0xFF, 1));
    }
}

// A platter worked by hand shows where it really stands, whatever happened before.
void testByHand() {
    Platter p;
    p.state.flags = STATE_COMMANDS_ARRIVING | STATE_DETECTS_HOLDS;
    const auto isTrue = [&p](int ms) {          // the angle after that time against the real one
        const uint8_t shown = p.run(ms);
        return near(shown, static_cast<int>(lroundf(p.state.platter[0].positionTurns * 256.0f)) & 0xFF, 1);
    };
    const auto work = [&p](bool byHand) {       // what the game asks for, and the STM32 does
        p.controls.setByHand(0, byHand);
        p.controls.setClicks(0, byHand ? 3 : 0);
        p.held = byHand;
        p.target = byHand ? 0.0f : SPIN;
        p.speed = byHand ? 0.0f : SPIN;
    };
    p.state.platter[0].positionTurns = 0.5f;
    p.controls.setByHand(0, true);
    p.controls.setClicks(0, 3);
    CHECK(near(p.run(4), 128, 0));              // right from the start, before the STM32 is ready
    for (int i = 1; i <= 20; ++i) {
        work(false);
        const uint8_t resting = p.run(2);
        CHECK(p.run(730 * i) == resting);       // the motor's turning doesn't count
        work(true);
        CHECK(isTrue(4));
        p.speed = i % 2 ? 0.3f : -0.3f;
        for (int k = 0; k < 40; ++k) CHECK(isTrue(50));
    }
    p.speed = 0.0f;
    p.controls.setByHand(0, false);             // the game went away; it is turned meanwhile
    p.controls.setClicks(0, 0);
    p.speed = 0.4f;
    p.run(900);
    p.speed = 0.0f;
    p.controls.setByHand(0, true);
    p.controls.setClicks(0, 3);
    CHECK(isTrue(4));

    p.state.platter[0].positionTurns = 3000.5f;   // after hours of spinning, or an encoder that jumped
    CHECK(near(p.run(4), 128, 0));
    p.state.platter[0].positionTurns = -7.25f;
    CHECK(near(p.run(4), 192, 0));

    p.state.platter[0].positionTurns = 2.5f;
    p.run(4);
    p.controls.setByHand(0, false);             // on to a game that counts from click to click
    p.controls.setClicks(0, 8);
    CHECK(p.run(4) == 128);
}

// With older STM32 firmware, the Pico has to notice the hand by itself.
void testOlderStm32() {
    Platter p;
    p.run(500);
    int moved = 0;
    for (int i = 0; i < 250; ++i) {                           // starting: the platter lags behind
        p.target = SPIN * i / 250;
        p.speed = SPIN * (i > 60 ? i - 60 : 0) / 250;
        moved += p.run(2) != 128;
    }
    p.target = p.speed = SPIN;
    for (int i = 0; i < 30000; ++i) {                         // a minute alone, then with vibration
        p.shaking = i <= 15000 ? 0.0f : i % 500 < 65 ? 1.0f : 0.3f;
        moved += p.run(2) != 128;
    }
    CHECK(moved == 0);
    p.shaking = 0.0f;

    p.speed = -0.5f;                                          // turned back against the motor
    p.run(100);
    const uint8_t start = p.angle;
    CHECK(near(p.run(250), start - 32, 2));
    p.speed = SPIN;                                           // let go
    p.run(700);
    const uint8_t resting = p.angle;
    for (int i = 0; i < 1000; ++i) moved += p.run(2) != resting;
    CHECK(moved == 0);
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
    CommandPayload clicking = spinning();
    clicking.platter[1].flags = 0x3D;           // three clicks, and bits that mean nothing yet
    commander.onGameCommand(clicking, 1000);
    CHECK(commander.build(1005).platter[1].flags == (PLATTER_SPIN | 0x30) && commander.clicksPerTurn(1) == 3 && !commander.isByHand(1));
    commander.onGameCommand(spinning(), 1000);
    CHECK(commander.clicksPerTurn(1) == 0);
    clicking.platter[1].flags = PLATTER_BY_HAND | 0x30;
    commander.onGameCommand(clicking, 1000);
    CHECK(commander.build(1006).platter[1].flags == (PLATTER_BY_HAND | 0x30));
    commander.onGameCommand(spinning(), 1000);

    CommandPayload strong = spinning();
    CHECK(clickStrength(strong.flags) == 1.0f);
    strong.flags |= 30 << 2;
    commander.onGameCommand(strong, 1000);
    CHECK(fabsf(clickStrength(commander.build(1007).flags) - 1.5f) < 0.001f);
    strong.flags |= COMMAND_CLICK_STRENGTH;     // far too much
    commander.onGameCommand(strong, 1000);
    CHECK(commander.build(1008).flags == (COMMAND_PC_ALIVE | COMMAND_ENABLE_MOTORS | 36 << 2));
    commander.onGameCommand(spinning(), 1000);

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
    CHECK(command.flags == (COMMAND_PC_ALIVE | COMMAND_ENABLE_MOTORS | config::MAX_CLICK_STRENGTH << 2));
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
    testHeldPlatter();
    testClicks();
    testByHand();
    testOlderStm32();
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
