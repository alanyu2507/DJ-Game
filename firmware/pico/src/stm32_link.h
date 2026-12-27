// The UART to the STM32: receives STATE and TELEMETRY, sends COMMAND.
#pragma once
#include <stdint.h>

#include "dj_protocol.h"

namespace stm32_link {

struct Stats {
    uint32_t received;    // valid packets of any type
    uint32_t lost;        // gaps in the sequence numbers
    uint32_t corrupted;   // bad COBS, length, CRC or version
    uint32_t uartErrors;  // framing, break or overrun errors, and bytes that did not fit
};

void init();
void poll();   // call often: handles received bytes and feeds the transmitter

void send(const dj::CommandPayload &command);

bool alive();                  // a STATE arrived within STATE_TIMEOUT_MS
uint32_t stateAgeMs();         // UINT32_MAX before the first one
const dj::StatePayload &state();   // the latest one, all zeros before the first
const dj::TelemetryPayload &telemetry();
const Stats &stats();

}  // namespace stm32_link
