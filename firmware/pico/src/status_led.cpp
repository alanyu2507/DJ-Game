#include "status_led.h"

#include "hardware/gpio.h"
#include "pico/time.h"

namespace status_led {
namespace {

constexpr uint32_t SLOW_BLINK_MS = 500;
constexpr uint32_t FAST_BLINK_MS = 100;

}  // namespace

void init() {
    gpio_init(PICO_DEFAULT_LED_PIN);
    gpio_set_dir(PICO_DEFAULT_LED_PIN, GPIO_OUT);
}

void update(bool usbActive, bool linkAlive) {
    const uint32_t now = to_ms_since_boot(get_absolute_time());
    const uint32_t blink = usbActive ? FAST_BLINK_MS : SLOW_BLINK_MS;
    const bool allGood = usbActive && linkAlive;
    gpio_put(PICO_DEFAULT_LED_PIN, allGood || (now / blink) % 2 == 0);
}

}  // namespace status_led
