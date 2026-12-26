#include "platter_commander.h"

#include <math.h>

#include "config.h"

namespace {

float limit(float value, float low, float high) {
    if (!isfinite(value)) return 0.0f;
    return fmaxf(low, fminf(high, value));
}

}  // namespace

void PlatterCommander::setUsbActive(bool active) {
    if (!active) clear();
    usbActive_ = active;
}

void PlatterCommander::onGameCommand(const dj::CommandPayload &wanted, uint32_t nowMs) {
    if (!usbActive_) return;
    if (!gameAlive(nowMs)) clear();
    haveGame_ = true;
    gameAtMs_ = nowMs;

    command_.flags = dj::COMMAND_PC_ALIVE | (wanted.flags & dj::COMMAND_ENABLE_MOTORS);
    for (int side = 0; side < 2; ++side) {
        const dj::PlatterCommand &from = wanted.platter[side];
        dj::PlatterCommand &to = command_.platter[side];
        to.flags = from.flags & dj::PLATTER_SPIN;
        to.targetVelocity = limit(from.targetVelocity, 0.0f, config::MAX_TARGET_TURNS_PER_SECOND);
        to.resistance = limit(from.resistance, 0.0f, 1.0f);
        if (from.vibrationId != gameVibrationId_[side]) {
            gameVibrationId_[side] = from.vibrationId;
            startVibration(side, Source::Game, from.vibrationMs, nowMs);
        }
        if (vibration_[side].source == Source::Game) {
            adjustVibration(side, from.vibrationStrength, from.vibrationHz);
        }
    }
}

dj::CommandPayload PlatterCommander::build(uint32_t nowMs) {
    if (!gameAlive(nowMs)) clear();
    if (command_.flags & dj::COMMAND_ENABLE_MOTORS) {
        for (int side = 0; side < 2; ++side) playRumble(side, nowMs);
    }
    return command_;
}

bool PlatterCommander::gameAlive(uint32_t nowMs) const {
    return usbActive_ && haveGame_ && nowMs - gameAtMs_ < config::GAME_TIMEOUT_MS;
}

float PlatterCommander::vibrationHz(int side, uint32_t nowMs) const {
    const Vibration &vibration = vibration_[side];
    if (vibration.source == Source::None) return 0.0f;
    const uint32_t lastsMs = vibration.endsAtMs - vibration.startedAtMs + config::VIBRATION_FADE_MS;
    return nowMs - vibration.startedAtMs < lastsMs ? command_.platter[side].vibrationHz : 0.0f;
}

// Rumble only shakes platters that the game is already driving. It never enables a motor.
void PlatterCommander::playRumble(int side, uint32_t nowMs) {
    Vibration &vibration = vibration_[side];
    const bool rumbling = vibration.source == Source::Rumble;
    const bool strong = rumble_.strong >= rumble_.weak;
    const uint8_t level = strong ? rumble_.strong : rumble_.weak;
    if (level == 0) {
        if (rumbling && command_.platter[side].vibrationStrength > 0.0f) {
            command_.platter[side].vibrationStrength = 0.0f;   // fades it out
            vibration.endsAtMs = nowMs;
        }
        return;
    }
    if (vibration.source == Source::Game && nowMs - vibration.startedAtMs < vibration.endsAtMs - vibration.startedAtMs) {
        return;   // the game's own vibration goes first
    }
    const bool fading = command_.platter[side].vibrationStrength == 0.0f;
    if (!rumbling || fading || nowMs - vibration.startedAtMs >= config::RUMBLE_RENEW_MS) {
        startVibration(side, Source::Rumble, config::RUMBLE_MS, nowMs);
    }
    adjustVibration(side, level / 255.0f, strong ? config::STRONG_RUMBLE_HZ : config::WEAK_RUMBLE_HZ);
}

// The game and rumble both start vibrations, so the STM32 gets IDs numbered here.
// 0 is kept for "never started", which a cleared COMMAND has.
void PlatterCommander::startVibration(int side, Source source, uint16_t ms, uint32_t nowMs) {
    if (++vibrationId_ == 0) vibrationId_ = 1;
    command_.platter[side].vibrationId = vibrationId_;
    command_.platter[side].vibrationMs = ms;
    vibration_[side] = {source, nowMs, nowMs + ms};
}

void PlatterCommander::adjustVibration(int side, float strength, float hz) {
    command_.platter[side].vibrationStrength = limit(strength, 0.0f, 1.0f);
    command_.platter[side].vibrationHz = limit(hz, config::MIN_VIBRATION_HZ, config::MAX_VIBRATION_HZ);
}

void PlatterCommander::clear() {
    command_ = dj::CommandPayload{};
    vibration_[0] = vibration_[1] = Vibration{};
    haveGame_ = false;
}
