// The DJ board's Pico: a DualSense to the PC on USB, and the STM32's partner on a UART.
//
//   STM32 --STATE--> stm32_link --> Controls ----------> usb_device --> PC
//   STM32 <-COMMAND- stm32_link <-- PlatterCommander <-- usb_device <-- PC
#include <math.h>

#include "config.h"
#include "controls.h"
#include "hardware/watchdog.h"
#include "pico/bootrom.h"
#include "pico/stdlib.h"
#include "platter_commander.h"
#include "status_led.h"
#include "stm32_link.h"
#include "usb_device.h"

namespace {

constexpr uint32_t RESTART_DELAY_MS = 20;   // lets the PC's request finish first

Controls controls;
PlatterCommander commander;

uint32_t nowMs() { return to_ms_since_boot(get_absolute_time()); }

// True once per period. Skips missed periods instead of catching up in a burst.
class Every {
public:
    explicit Every(uint32_t periodMs) : periodMs_(periodMs) {}
    bool due(uint32_t now) {
        if (now - lastMs_ < periodMs_) return false;
        lastMs_ += periodMs_;
        if (now - lastMs_ >= periodMs_) lastMs_ = now;
        return true;
    }

private:
    uint32_t periodMs_;
    uint32_t lastMs_ = 0;
};

uint16_t saturate16(uint32_t value) { return value > 0xFFFF ? 0xFFFF : static_cast<uint16_t>(value); }

pc_protocol::Status buildStatus(bool watchdogRestart, bool motorsEnabled, uint32_t slowestLoopUs) {
    using namespace pc_protocol;
    const dj::StatePayload &state = stm32_link::state();
    const stm32_link::Stats &stats = stm32_link::stats();
    const bool linkAlive = stm32_link::alive();

    Status status{};
    status.magic[0] = MAGIC[0];
    status.magic[1] = MAGIC[1];
    status.version = VERSION;
    if (linkAlive) status.flags |= STM32_ALIVE;
    if (linkAlive && (state.flags & dj::STATE_COMMANDS_ARRIVING)) status.flags |= STM32_HEARS_US;
    if (commander.gameAlive(nowMs())) status.flags |= GAME_ALIVE;
    if (motorsEnabled) status.flags |= MOTORS_ENABLED;
    if (watchdogRestart) status.flags |= WATCHDOG_RESTART;
    status.uptimeMs = nowMs();
    status.packetsReceived = stats.received;
    status.packetsLost = stats.lost;
    status.packetsCorrupted = saturate16(stats.corrupted);
    status.uartErrors = saturate16(stats.uartErrors);
    status.stateAgeMs = saturate16(stm32_link::stateAgeMs());
    for (int side = 0; side < 2; ++side) {
        const dj::PlatterState &platter = state.platter[side];
        status.knob[side] = state.knob[side];
        status.slider[side] = state.slider[side];
        status.button[side] = state.button[side];
        status.velocity[side] = platter.velocity;
        status.errors[side] = platter.errors;
        status.axisState[side] = platter.axisState;
        status.platterFlags[side] = platter.flags;
        status.handEvidence[side] = static_cast<int16_t>(lroundf(controls.hand(side).detector().evidence() * 1000.0f));
    }
    const float volts = stm32_link::telemetry().platter[0].busVolts;
    status.busCentivolts = volts > 0.0f && volts < 655.0f ? static_cast<uint16_t>(volts * 100.0f) : 0;
    status.slowestLoopUs = saturate16(slowestLoopUs);
    return status;
}

void restartIfAsked() {
    const usb_device::Restart request = usb_device::restartRequested();
    if (request == usb_device::Restart::None) return;

    static const uint32_t askedAtMs = nowMs();
    if (nowMs() - askedAtMs < RESTART_DELAY_MS) return;
    if (request == usb_device::Restart::Bootsel) reset_usb_boot(0, 0);
    watchdog_reboot(0, 0, 0);
}

}  // namespace

int main() {
    const bool watchdogRestart = watchdog_enable_caused_reboot();
    status_led::init();
    stm32_link::init();
    usb_device::init(commander);
    watchdog_enable(config::WATCHDOG_MS, true);

    Every commandTimer(config::COMMAND_PERIOD_MS);
    bool motorsEnabled = false;
    uint32_t slowestLoopUs = 0;
    uint32_t loopStartUs = time_us_32();

    while (true) {
        stm32_link::poll();
        usb_device::poll();

        const bool linkAlive = stm32_link::alive();
        for (int side = 0; side < 2; ++side) {
            controls.setByHand(side, commander.isByHand(side));
            controls.setClicks(side, commander.clicksPerTurn(side));
        }
        usb_device::sendInput(linkAlive ? controls.map(stm32_link::state()) : controls.released());

        if (commandTimer.due(nowMs())) {
            const dj::CommandPayload command = commander.build(nowMs());
            motorsEnabled = command.flags & dj::COMMAND_ENABLE_MOTORS;
            stm32_link::send(command);
            usb_device::setStatus(buildStatus(watchdogRestart, motorsEnabled, slowestLoopUs));
        }

        status_led::update(usb_device::active(), linkAlive);
        restartIfAsked();
        watchdog_update();

        const uint32_t nowUs = time_us_32();
        if (nowUs - loopStartUs > slowestLoopUs) slowestLoopUs = nowUs - loopStartUs;
        loopStartUs = nowUs;
    }
}
