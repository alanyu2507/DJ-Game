// Decides what the platters should do: the game's wishes, plus rumble, minus anything unsafe.
// No hardware in here, so the tests run it on a PC.
#pragma once
#include <stdint.h>

#include "link_protocol.h"

struct Rumble {
    uint8_t strong = 0;   // left motor of a DualSense
    uint8_t weak = 0;     // right motor
};

class PlatterCommander {
public:
    void setUsbActive(bool active);
    void onGameCommand(const CommandPayload &command, uint32_t nowMs);
    void onRumble(Rumble rumble);

    // The COMMAND to send now. All zeros unless the PC is connected and its game is talking.
    CommandPayload build(uint32_t nowMs);

    bool gameAlive(uint32_t nowMs) const;

private:
    void startVibration(int side, float strength, float hz, uint16_t ms);
    void clear();

    CommandPayload command_{};
    bool usbActive_ = false;
    bool haveGame_ = false;
    uint32_t gameAtMs_ = 0;
    Rumble rumble_;
    uint8_t gameVibrationId_[2] = {0, 0};   // the last ones the game used
    uint8_t vibrationId_ = 0;               // the last one sent to the STM32
};
