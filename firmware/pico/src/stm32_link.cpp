#include "stm32_link.h"

#include <string.h>

#include "config.h"
#include "hardware/gpio.h"
#include "hardware/irq.h"
#include "hardware/uart.h"
#include "packet.h"
#include "pico/time.h"

namespace stm32_link {
namespace {

uart_inst_t *const UART = uart0;

// One side writes head, the other writes tail, so no locking is needed.
template <uint32_t SIZE>
class RingBuffer {
    static_assert((SIZE & (SIZE - 1)) == 0, "SIZE must be a power of two");

public:
    uint32_t free() const { return SIZE - (head_ - tail_); }
    bool empty() const { return head_ == tail_; }
    void put(uint8_t byte) {
        data_[head_ & (SIZE - 1)] = byte;
        head_ = head_ + 1;
    }
    uint8_t take() {
        const uint8_t byte = data_[tail_ & (SIZE - 1)];
        tail_ = tail_ + 1;
        return byte;
    }

private:
    volatile uint8_t data_[SIZE];
    volatile uint32_t head_ = 0;
    volatile uint32_t tail_ = 0;
};

RingBuffer<2048> received;   // about 22 ms of a full line
RingBuffer<256> outgoing;
volatile uint32_t uartErrors = 0;

packet::Receiver receiver;
StatePayload latestState{};
TelemetryPayload latestTelemetry{};
bool haveState = false;
uint32_t stateAtMs = 0;

Stats counters{};
bool haveSequence = false;
uint8_t nextReceived = 0;
uint8_t nextSent = 0;

uint32_t nowMs() { return to_ms_since_boot(get_absolute_time()); }

void __not_in_flash_func(onUartInterrupt)() {
    while (uart_is_readable(UART)) {
        const uint32_t data = uart_get_hw(UART)->dr;
        const bool damaged = data & (UART_UARTDR_OE_BITS | UART_UARTDR_BE_BITS | UART_UARTDR_FE_BITS);
        if (damaged || received.free() == 0) uartErrors = uartErrors + 1;
        if (received.free() > 0) received.put(static_cast<uint8_t>(data));
    }
}

void countLost(uint8_t sequence) {
    if (haveSequence) counters.lost += static_cast<uint8_t>(sequence - nextReceived);
    haveSequence = true;
    nextReceived = static_cast<uint8_t>(sequence + 1);
}

void handlePacket() {
    ++counters.received;
    countLost(receiver.sequence());
    if (receiver.type() == LINK_STATE && receiver.payloadSize() == sizeof latestState) {
        memcpy(&latestState, receiver.payload(), sizeof latestState);
        haveState = true;
        stateAtMs = nowMs();
    } else if (receiver.type() == LINK_TELEMETRY && receiver.payloadSize() == sizeof latestTelemetry) {
        memcpy(&latestTelemetry, receiver.payload(), sizeof latestTelemetry);
    }
}

}  // namespace

void init() {
    uart_init(UART, config::LINK_BAUD);   // 8N1, FIFOs on, no flow control
    gpio_set_function(config::LINK_TX_PIN, GPIO_FUNC_UART);
    gpio_set_function(config::LINK_RX_PIN, GPIO_FUNC_UART);
    gpio_pull_up(config::LINK_RX_PIN);    // stays idle while the STM32 is off or unplugged

    irq_set_exclusive_handler(UART0_IRQ, onUartInterrupt);
    irq_set_priority(UART0_IRQ, PICO_HIGHEST_IRQ_PRIORITY);   // ahead of USB
    irq_set_enabled(UART0_IRQ, true);
    uart_set_irqs_enabled(UART, true, false);
}

void poll() {
    while (!received.empty()) {
        switch (receiver.push(received.take())) {
        case packet::Result::Received: handlePacket(); break;
        case packet::Result::Corrupted: ++counters.corrupted; break;
        case packet::Result::Incomplete: break;
        }
    }
    while (!outgoing.empty() && uart_is_writable(UART)) uart_get_hw(UART)->dr = outgoing.take();
}

void send(const CommandPayload &command) {
    uint8_t frame[packet::MAX_FRAME];
    const size_t size = packet::encode(LINK_COMMAND, nextSent, &command, sizeof command, frame);
    if (outgoing.free() < size) return;
    ++nextSent;
    for (size_t i = 0; i < size; ++i) outgoing.put(frame[i]);
}

bool alive() { return stateAgeMs() < config::STATE_TIMEOUT_MS; }
uint32_t stateAgeMs() { return haveState ? nowMs() - stateAtMs : UINT32_MAX; }
const StatePayload &state() { return latestState; }
const TelemetryPayload &telemetry() { return latestTelemetry; }

const Stats &stats() {
    counters.uartErrors = uartErrors;
    return counters;
}

}  // namespace stm32_link
