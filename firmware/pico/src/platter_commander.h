// Decides what the platters should do: the game's wishes, plus rumble, minus anything unsafe.
// No hardware in here, so the tests run it on a PC.
#pragma once
#include <stdint.h>

#include "dj_protocol.h"

struct Rumble {
    uint8_t strong = 0;   // left motor of a DualSense
    uint8_t weak = 0;     // right motor
};

class PlatterCommander {
public:
    void setUsbActive(bool active);
    void onGameCommand(const dj::CommandPayload &command, uint32_t nowMs);
    void onRumble(Rumble rumble) { rumble_ = rumble; }

    // The COMMAND to send now. All zeros unless the PC is connected and its game is talking.
    dj::CommandPayload build(uint32_t nowMs);

    bool gameAlive(uint32_t nowMs) const;
    bool isByHand(int side) const { return command_.platter[side].flags & dj::PLATTER_BY_HAND; }
    uint8_t clicksPerTurn(int side) const { return dj::clicksPerTurn(command_.platter[side].flags); }

private:
    enum class Source : uint8_t { None, Game, Rumble };
    struct Vibration {
        Source source = Source::None;   // who started the last one
        uint32_t startedAtMs = 0;
    };

    void playRumble(int side, uint32_t nowMs);
    void startVibration(int side, Source source, uint16_t ms, uint32_t nowMs);
    void adjustVibration(int side, float strength, float hz);
    void clear();

    dj::CommandPayload command_{};
    Vibration vibration_[2];
    bool usbActive_ = false;
    bool haveGame_ = false;
    uint32_t gameAtMs_ = 0;
    Rumble rumble_;
    uint8_t gameVibrationId_[2] = {0, 0};   // the last ones the game used
    uint8_t vibrationId_ = 0;               // the last one sent to the STM32
};
