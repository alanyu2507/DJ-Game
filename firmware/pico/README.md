# DJ board: Pico firmware

The Pico is a DualSense to the PC and the STM32's partner on a UART. For the original Pico (RP2040).

```
STM32  --STATE, 500 Hz-->  Pico  --DualSense, 250 Hz-->  PC
STM32  <-COMMAND, 100 Hz-  Pico  <--rumble, 0xE0 ------  PC
```

## Wiring

| Pico | STM32 (Nucleo-L476RG) |
|---|---|
| GP16 (UART0 TX) | PA10, D2 |
| GP17 (UART0 RX) | PA9, D8 |
| GND | GND |

The Pico is powered by its own USB cable. Don't also connect 5 V or 3.3 V between the boards.

## Build and flash

It uses the pico-sdk, compiler and ninja in `C:\Users\<you>\pico`, which the DualSense lever project
installed. In PowerShell, in this folder:

1. `.\build.ps1`
2. Hold BOOTSEL while you plug the Pico in, then `.\build.ps1 -Flash`.

Later, `python tools\dj_tool.py bootsel` replaces holding the button.

## Check it

| LED | Meaning |
|---|---|
| Slow blink | No PC, or the PC is asleep |
| Fast blink | PC found, nothing from the STM32 |
| On | Everything is connected |

- `python tools\dj_tool.py watch` shows the sticks and buttons as you move the controls.
- `python tools\dj_tool.py status` shows the link: lost and corrupted packets, raw knobs and sliders.
- In the game, choose **Board** under Controller.

If a slider or knob works backwards, flip it in `src/config.h`.

## Controls

| Side of the game | Left | Right |
|---|---|---|
| Turntable: speed, clockwise = right, full stick = 1 turn/s | **Left** turntable: left stick X | **Right** turntable: right stick X |
| Slider: position, top = up | **Right** slider: left stick Y | **Left** slider: right stick Y |
| Button | **Right** button: L3 | **Left** button: R3 |
| Knob, low third | **Right** knob: D-pad left | **Left** knob: Square |
| Knob, high third | **Right** knob: D-pad right | **Left** knob: Circle |

So one hand turns a platter while the other works the controls across from it. `HANDS_CROSSED` in `src/config.h`
turns that off.

The turntable sticks rest at exactly the center until a hand pushes a platter. Motor ripple and vibration go
back and forth and cancel out; a hand keeps pushing one way. Stopping a spinning platter counts after about
50 ms, a gentle push after up to 0.3 s. A slider has to move about 1% before it counts. `python tools\dj_tool.py noise`
measures how much your board moves by itself; the limits are in `src/config.h`.

If the STM32 is silent for 100 ms, the sticks center and every button is released.

## The link to the STM32

`PROTOCOL.md` and `src/dj_protocol.*` are copies of the STM32's files. When they change there, copy them
here again and build.

`PROTOCOL.md` still names GP0 and GP1 as the Pico's pins. This firmware uses GP16 and GP17, set in `src/config.h`.

## How the game drives the platters

A DualSense has no command for spin or resistance, so the game sends them in feature report `0xE0`,
which real DualSenses declare but games don't use. The layout is `Request` in `src/pc_protocol.h`:

| Offset | Size | Field |
|---|---|---|
| 0 | 1 | Report ID, 0xE0 |
| 1 | 2 | "DJ" |
| 3 | 1 | Version, 1 |
| 4 | 1 | Operation: 1 = platters |
| 5 | 41 | `CommandPayload`, as in the link protocol |

The report is 64 bytes, padded with zeros.

- Send it at least every 50 ms, for example every frame. After 80 ms of silence the platters go idle.
- Set "enable motors" in the payload's flags. Nothing else can: rumble never enables a motor.
- After a fault, a lost link or silence from the game, a motor stays off and "needs restart" is set. Send
  "enable motors" = 0 for at least 50 ms, then 1, and only when the player asks. Starting takes half a second.
- Reading `0xE0` gives `Status`, also in `src/pc_protocol.h`: the link, and for each platter whether its
  motor is on or needs a restart.
- To vibrate, change `vibrationId`. Strength and frequency (10-200 Hz) may change while it plays.
  The board renumbers the IDs before they reach the STM32.
- Ordinary rumble vibrates both platters, but only while the game is sending these requests.

The game does this in `druse/play/board/`. `dj_tool.py spin` and `vibrate` do it without the game, for testing.

## Files

| File in `src/` | Job |
|---|---|
| `main.cpp` | The loop that connects everything |
| `config.h` | Pins, timing, tuning |
| `dj_protocol` | The link: messages, framing, CRC. The STM32's own files, unchanged |
| `stm32_link` | The UART |
| `controls` | Board controls to sticks and buttons |
| `hand_detector` | Tells a hand on a platter from the unevenness of its motor |
| `slider_hold` | Keeps a slider still until somebody moves it |
| `platter_commander` | What the platters should do, and the safety rules |
| `dualsense_input`, `dualsense_output` | Controller reports to and from the PC |
| `feature_reports`, `usb_descriptors` | How the board introduces itself to the PC |
| `usb_device` | USB callbacks and the `0xE0` channel |
| `pc_protocol.h` | Layout of `0xE0` |
| `status_led` | The LED |

`tests/run.sh` tests everything without hardware in it, on a PC with g++ (Linux, WSL or MSYS2).
