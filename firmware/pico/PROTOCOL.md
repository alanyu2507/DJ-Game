# STM32 <-> Pico link protocol, version 1

The STM32 reads the controls and drives two motorized platters. The Pico talks to the PC. They exchange binary packets over a UART.

## Wiring

921600 baud, 8 data bits, no parity, 1 stop bit, 3.3 V, no flow control.

- STM32 PA9 (TX, D8) -> Pico GP17 (UART0 RX)
- STM32 PA10 (RX, D2) <- Pico GP16 (UART0 TX)
- GND <-> GND

## Packet

All numbers are little-endian. Floats are 32-bit IEEE 754. Payload structs are packed, with no padding.

| Offset | Size | Field |
|---|---|---|
| 0 | 1 | Protocol version = 1 |
| 1 | 1 | Message type |
| 2 | 1 | Sequence: +1 for every packet sent, all types together, wraps 255 -> 0 |
| 3 | 1 | Payload length N (max 128) |
| 4 | N | Payload |
| 4+N | 2 | CRC-16 of bytes 0 to 3+N, low byte first |

- CRC-16/CCITT-FALSE: polynomial 0x1021, start 0xFFFF, not reflected, no final XOR. "123456789" gives 0x29B1.
- Framing: COBS-encode the whole packet, then send one 0x00. No other byte on the wire is ever zero.
- Receiving: collect bytes until 0x00, COBS-decode, check the length and CRC, then the version. Drop anything that fails and carry on with the next byte. Limit the buffer to 136 bytes and drop longer runs.
- One dropped packet at power-up is normal: the receiver joined partway through it.

## Messages

| Type | Name | Direction | Rate | Payload | On the wire |
|---|---|---|---|---|---|
| 1 | STATE | STM32 -> Pico | 500 Hz | 59 bytes | 67 bytes |
| 2 | TELEMETRY | STM32 -> Pico | 10 Hz | 52 bytes | 60 bytes |
| 3 | COMMAND | Pico -> STM32 | 100 Hz | 41 bytes | 49 bytes |

Arrays are [0] = left, [1] = right. Positive position, speed and torque all mean clockwise, seen from above.

```c
#pragma pack(push, 1)

typedef struct {              // 22 bytes
    float    positionTurns;
    float    velocity;        // turns per second
    float    targetVelocity;  // after ramping; 0 when not spinning, by hand or held
    float    torqueNm;        // commanded
    uint32_t errors;          // ODrive active errors, 0 = none
    uint8_t  axisState;       // 1 = idle, 8 = motor on
    uint8_t  flags;           // bit 0: ODrive online, 1: encoder data fresh, 2: motor on, 3: needs restart, 4: held (see below)
} PlatterState;

typedef struct {              // type 1, 59 bytes
    uint32_t uptimeMs;
    uint16_t knob[2];         // 0-4095, filtered
    uint16_t slider[2];       // 0-4095, filtered
    uint8_t  button[2];       // 1 = pressed, debounced
    uint8_t  flags;           // bit 0: the STM32 is receiving COMMANDs, 1: it detects holds
    PlatterState platter[2];
} StatePayload;

typedef struct {              // 20 bytes
    float    busVolts;
    float    busAmps;
    float    motorAmps;
    float    fetCelsius;
    uint32_t disarmReason;    // why the ODrive last switched its motor off
} PlatterTelemetry;

typedef struct {              // type 2, 52 bytes
    PlatterTelemetry platter[2];
    uint32_t commandsReceived;
    uint32_t commandsLost;
    uint32_t commandsCorrupted;
} TelemetryPayload;

typedef struct {              // 20 bytes
    uint8_t  flags;              // bit 0: spin, 1: by hand, bits 4-7: clicks per turn (0 = none)
    float    targetVelocity;     // turns per second, positive = clockwise (33 1/3 rpm = 0.556)
    float    resistance;         // 0.0 = normal feel, 1.0 = heaviest
    float    vibrationStrength;  // 0.0-1.0 of the STM32's limit
    float    vibrationHz;
    uint16_t vibrationMs;        // duration
    uint8_t  vibrationId;        // change it to start a new vibration; resending the same ID doesn't
} PlatterCommand;

typedef struct {              // type 3, 41 bytes
    uint8_t flags;            // bit 0: PC alive, 1: enable motors, bits 2-7: click strength
    PlatterCommand platter[2];
} CommandPayload;

#pragma pack(pop)
```

## Rules for the Pico

1. Send COMMAND every 10 ms, always with the complete wanted state, even when nothing has changed.
2. All zeros means "motors idle". Send that at power-up and whenever unsure.
3. If the PC disconnects, suspends or its game stops responding, clear all fields within 100 ms and keep sending.
4. If no STATE arrives for 100 ms, treat the link as lost: center the sticks and release all buttons.
5. The STM32 treats 100 ms without a valid COMMAND as a lost link and discards the last command.
6. Set "enable motors" only when the PC game explicitly asks. Standard controller rumble must not set it.

## Starting and stopping the motors

- **On:** set "PC alive" and "enable motors". Both platters then hold their position like a spring: turned by hand and let go, they return.
- **Spin:** set a platter's spin bit and target speed (0 to 1 turn/s; higher values are limited). Clear the spin bit to slow it to a stop; the spring then holds it wherever it stopped.
- **By hand:** set a platter's by-hand bit for a platter that the player turns, see below.
- **Off:** clear "enable motors". The platters turn freely.
- **Starting takes about half a second.** Wait for the "motor on" bit.
- **"Off" must come before "on".** After power-up, a lost link, a lost PC or a motor fault, the motor stays off and "needs restart" is set. Send "enable motors" = 0 for at least 50 ms, then 1. Do this only when the game asks again, never automatically.
- The two platters are independent: one can stop with a fault while the other keeps running.

## A platter in the player's hand

Bit 1 of a platter's command flags, "by hand", is for a platter that the player works. The motor never drives it, and nothing has to be detected:

- It stays where it is, and turns with an even drag in both directions and with the clicks below. `resistance` adds to the drag. There is no spring, and vibrations work.
- If it is spinning when the bit is set, the motor first brakes it to a stop, in 0.6 s at most.
- "held" is set from then on until the bit is cleared, and `targetVelocity` is 0.
- The bit wins over the spin bit. It needs "enable motors" like everything else, and all safety rules stay the same.

## A spinning platter

**Without clicks** (bits 4 to 7 are 0), it just spins, and no hold is detected. The motor pushes only gently, so a hand can hold or turn it, and it catches up again by itself. "held" stays off.

**With clicks**, a hand can take it over at any time, also while it is still speeding up:

- **Held:** as soon as a hand holds, slows or pushes the platter, the motor stops driving it and sets "held". The platter then turns freely with a small constant drag, the same in both directions and at every angle, without any pull towards a position. `resistance` adds to that drag. Vibrations keep working.
- **Let go:** the platter speeds up again by itself and "held" clears. This is not a restart after a fault, so it needs nothing from the Pico.
- `positionTurns` and `velocity` stay true and continuous through all of this. `targetVelocity` is 0 while held and then ramps up from the platter's real speed.
- Clearing the spin bit or "enable motors", a lost link and a fault all end "held" and do what they always do.
- STATE flag bit 1 tells the Pico that this firmware detects holds. Without it, the Pico guesses from the speed.

## Clicks

While a platter is by hand or held, the player feels clicks, which show that the bar has moved. Bits 4 to 7 of the platter's command flags say how many clicks a full turn has: 3 for every third of a turn, 8 for every eighth, 0 for none.

- **By hand**, the clicks have fixed places on the platter, the same in both directions: at `positionTurns` = 0.5 and every whole part of a turn from there. With 3 clicks they split the platter into three fixed zones, and 0 is in the middle of one. Up to 0.03 turns from such a border, the platter is pushed away from it, hardest right at the border: it resists before the border, and is pushed on after it. Everywhere else there is only the drag.
- **In a spinning platter that is held**, the first click comes one part after the place where the hand took hold, in either direction. Going back needs a full part from the last click. Every new hold starts over. A click is a short tick of about 20 ms, right when that place is reached. It never pulls towards a position, so that it can't disturb the detection.
- **Strength:** bits 2 to 7 of the COMMAND's own flags scale all clicks of both platters, in steps of 5% of the tuned strength: 20 = 100%, 36 = 180%, the most the Pico sends. 0 also means 100%. It can change at any time, and never lifts the torque limit.
- The number can change at any time. In a held platter, the parts then count from where it is.
- In stick X, the clicks are always at 128 and whole parts of 256 from there.
- `positionTurns` has to keep its zero while the STM32 and the ODrive have power, whatever the platter does. If the zero is at the same place on the platter after every power-up, so are the zones.

## Vibration

- **Start one:** set strength, frequency (10-200 Hz) and duration, and change `vibrationId` to any new value. Keep sending the same values afterwards; the same ID never restarts it.
- **It needs the motor on**, but works whether the platter is spinning or stopped. IDs sent while the motor is off are skipped, not played later.
- **Continuous vibration**, such as standard controller rumble: send a new ID with 500 ms every 250 ms. It carries on without a gap.
- **Change or stop it early:** strength and frequency can change while it plays. Strength 0 fades it out within about 10 ms.
- Vibration shakes the measured position and speed slightly, most of all at low frequencies.

## Stick X

One turn is the stick's whole range, and it wraps around.

- **By hand**, it is where the platter really stands: `positionTurns` * 256, without the whole turns.
- **Otherwise**, it is the angle that a hand has turned the platter. The Pico adds up changes of `positionTurns` while "held" is set, or while the motor isn't driving the platter at all. The motor's own turning never counts. With clicks, the Pico turns it back to the last one when "held" is set and when it clears.

## Test packets

Two COMMAND packets as they appear on the wire, 49 bytes each.

Sequence 0, all zeros (idle):

```
03 01 03 02 29 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01
01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 03 30 9F 00
```

Sequence 1, PC alive + enable motors, left platter spin at 0.5 turns/s:

```
07 01 03 01 29 03 01 01 01 02 3F 01 01 01 01 01 01 01 01 01 01 01 01 01 01
01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 03 26 8A 00
```
