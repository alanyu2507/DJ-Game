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

void PlatterCommander::onGameCommand(const CommandPayload &wanted, uint32_t nowMs) {
    if (!usbActive_) return;
    if (!gameAlive(nowMs)) clear();
    haveGame_ = true;
    gameAtMs_ = nowMs;

    command_.flags = COMMAND_PC_ALIVE | (wanted.flags & COMMAND_ENABLE_MOTORS);
    for (int side = 0; side < 2; ++side) {
        const PlatterCommand &from = wanted.platter[side];
        PlatterCommand &to = command_.platter[side];
        to.flags = from.flags & PLATTER_SPIN;
        to.targetVelocity = limit(from.targetVelocity, -config::MAX_TARGET_TURNS_PER_SECOND,
                                  config::MAX_TARGET_TURNS_PER_SECOND);
        to.resistance = limit(from.resistance, 0.0f, 1.0f);
        if (from.vibrationId != gameVibrationId_[side]) {
            gameVibrationId_[side] = from.vibrationId;
            startVibration(side, from.vibrationStrength, from.vibrationHz, from.vibrationMs);
        }
    }
}

// Rumble only shakes platters that the game is already driving. It never enables a motor.
void PlatterCommander::onRumble(Rumble rumble) {
    if (rumble.strong == rumble_.strong && rumble.weak == rumble_.weak) return;
    rumble_ = rumble;
    if (!haveGame_) return;

    const bool strong = rumble.strong >= rumble.weak;
    const uint8_t level = strong ? rumble.strong : rumble.weak;
    for (int side = 0; side < 2; ++side) {
        startVibration(side, level / 255.0f, strong ? config::STRONG_RUMBLE_HZ : config::WEAK_RUMBLE_HZ,
                       level ? config::RUMBLE_MAX_MS : 0);
    }
}

CommandPayload PlatterCommander::build(uint32_t nowMs) {
    if (!gameAlive(nowMs)) clear();
    return command_;
}

bool PlatterCommander::gameAlive(uint32_t nowMs) const {
    return usbActive_ && haveGame_ && nowMs - gameAtMs_ < config::GAME_TIMEOUT_MS;
}

// The game and rumble both start vibrations, so the STM32 gets IDs numbered here.
// 0 is kept for "never started", which makes a cleared COMMAND stop any vibration.
void PlatterCommander::startVibration(int side, float strength, float hz, uint16_t ms) {
    if (++vibrationId_ == 0) vibrationId_ = 1;
    PlatterCommand &platter = command_.platter[side];
    platter.vibrationStrength = limit(strength, 0.0f, 1.0f);
    platter.vibrationHz = limit(hz, 0.0f, config::MAX_VIBRATION_HZ);
    platter.vibrationMs = ms;
    platter.vibrationId = vibrationId_;
}

void PlatterCommander::clear() {
    command_ = CommandPayload{};
    haveGame_ = false;
}
