// The USB side: a DualSense to the PC, plus the private channel in pc_protocol.h.
#pragma once
#include "controls.h"
#include "pc_protocol.h"
#include "platter_commander.h"

namespace usb_device {

enum class Restart : uint8_t { None, Normal, Bootsel };

void init(PlatterCommander &commander);   // gets the game's commands and rumble
void poll();

bool active();                            // plugged into a PC that is awake
void sendInput(const GamepadState &pad);  // does nothing until the PC wants the next report
void setStatus(const pc_protocol::Status &status);
Restart restartRequested();

}  // namespace usb_device
