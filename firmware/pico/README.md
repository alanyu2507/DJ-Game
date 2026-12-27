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
| Turntable: angle turned by hand, clockwise = up, one turn = the full range | **Left** turntable: left stick X | **Right** turntable: right stick X |
| Slider: position, top = up | **Right** slider: left stick Y | **Left** slider: right stick Y |
| Button | **Right** button: L3 | **Left** button: R3 |
| Knob, low third | **Right** knob: D-pad left | **Left** knob: Square |
| Knob, high third | **Right** knob: D-pad right | **Left** knob: Circle |

So one hand turns a platter while the other works the controls across from it. `HANDS_CROSSED` in `src/config.h`
turns that off.

A turntable's stick shows how far a hand has turned the platter, in 256 steps per turn, and wraps around. It
counts only while the STM32 reports the platter as held, or while no motor drives it, and otherwise rests exactly
still. A slider has to move about 1% before it counts.

The game can ask for clicks, up to 15 per turn (the upper four bits of a platter's command flags). The upper six bits of
the command's own flags set how strong they are. The STM32 makes the
hand feel one after each part of a turn, and when the hand lets go, the stick goes back to the last click. Clicks are
always at 128 and whole parts of 256 from there.

A platter that the game wants "by hand" is different: its stick shows where the platter really stands, and its clicks
have fixed places on it. Three clicks split it into three fixed zones.

With STM32 firmware that doesn't report holds, the Pico guesses them from the speed. `python tools\dj_tool.py noise`
measures how far your motors are from its limits, which are in `src/config.h`.

If the STM32 is silent for 100 ms, the sliders' sticks center and every button is released. The turntables' angles stay.

## The link to the STM32

`PROTOCOL.md` and `src/dj_protocol.*` are the same files as in the STM32's firmware. When they change on one
side, copy them to the other and build both.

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
| `dj_protocol` | The link: messages, framing, CRC. The same files as in the STM32's firmware |
| `stm32_link` | The UART |
| `controls` | Board controls to sticks and buttons |
| `hand_angle` | How far a hand has turned a platter |
| `hand_detector` | Notices a hand by itself, for older STM32 firmware |
| `slider_hold` | Keeps a slider still until somebody moves it |
| `platter_commander` | What the platters should do, and the safety rules |
| `dualsense_input`, `dualsense_output` | Controller reports to and from the PC |
| `feature_reports`, `usb_descriptors` | How the board introduces itself to the PC |
| `usb_device` | USB callbacks and the `0xE0` channel |
| `pc_protocol.h` | Layout of `0xE0` |
| `status_led` | The LED |

`tests/run.sh` tests everything without hardware in it, on a PC with g++ (Linux, WSL or MSYS2).
