// The Pico's LED. Slow blink: no PC. Fast blink: PC, but nothing from the STM32. On: all good.
#pragma once

namespace status_led {

void init();
void update(bool usbActive, bool linkAlive);

}  // namespace status_led
