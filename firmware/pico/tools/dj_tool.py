#!/usr/bin/env python3
"""Talks to the DJ board's Pico from Windows. Needs only Python.

  python dj_tool.py watch                    show the sticks and buttons as they change
  python dj_tool.py status                   show the link to the STM32, twice a second
  python dj_tool.py spin LEFT RIGHT [RES]    ask for platter speeds in turns/s (33 rpm = 0.556)
                                             and, from 0 to 1, extra resistance on
                                             top of what the STM32 is tuned to.
                                             0 holds a platter still, like a spring
  python dj_tool.py noise                    spin both platters for 15 s, hands off, and measure
                                             what they and the sliders do by themselves
  python dj_tool.py vibrate SIDE [HZ] [MS]   ask for one vibration, SIDE is left or right
  python dj_tool.py bootsel                  restart the Pico as a USB drive, to flash it
  python dj_tool.py restart                  restart the Pico

spin, noise and vibrate tell the STM32 to turn the motors ON. They stop when you press Ctrl+C.
"""
import struct
import sys
import time

VID, PID = 0x054C, 0x0CE6

# Must match src/pc_protocol.h
REPORT_ID = 0xE0
MAGIC, VERSION = b"DJ", 1
PLATTERS, BOOTSEL, RESTART = 1, 2, 3
ENABLE_MOTORS, SPIN = 0x02, 0x01
PLATTER = "<BffffHB"
STATUS = "<2sBBIIIHHHHHHHBBffIIBBBBHHhh"
STATUS_FIELDS = ("magic version flags uptime_ms received lost corrupted uart_errors age_ms knob_l knob_r "
                 "slider_l slider_r button_l button_r speed_l speed_r errors_l errors_r axis_l axis_r "
                 "flags_l flags_r centivolts slowest_loop_us hand_l hand_r").split()
FLAG_NAMES = {0x01: "STM32 alive", 0x02: "STM32 hears us", 0x04: "game alive", 0x08: "MOTORS ENABLED",
              0x10: "restarted by watchdog"}
PLATTER_FLAG_NAMES = {0x01: "online", 0x02: "encoder ok", 0x04: "motor on", 0x08: "NEEDS RESTART",
                      0x10: "held"}
SEND_EVERY_S = 0.02
HAND_START = 0.1   # src/config.h
RECORD_33 = 33.333 / 60

BUTTONS_8 = {0x10: "Square", 0x20: "Cross", 0x40: "Circle", 0x80: "Triangle"}
BUTTONS_9 = {0x40: "L3", 0x80: "R3"}
DPAD = {2: "D-pad right", 6: "D-pad left"}


def platter(speed=0.0, resistance=0.0, strength=0.0, hz=0.0, ms=0, vibration_id=0):
    return struct.pack(PLATTER, SPIN if speed else 0, speed, resistance, strength, hz, ms, vibration_id)


def request(operation, enable_motors=False, left=None, right=None):
    header = MAGIC + bytes([VERSION, operation, ENABLE_MOTORS if enable_motors else 0])
    return header + (left or platter()) + (right or platter())


def parse_status(report):
    status = dict(zip(STATUS_FIELDS, struct.unpack_from(STATUS, report, 1)))
    if status["magic"] != MAGIC or status["version"] != VERSION:
        sys.exit("This DualSense is not the DJ board, or its firmware has another version.")
    return status


def open_board():
    from windows_hid import Dev, hid_paths
    for path in hid_paths(VID, PID):
        device = Dev(path)
        if device.get_feature(REPORT_ID)[1:3] == MAGIC:
            return device
        device.close()
    sys.exit("DJ board not found. Is the Pico plugged in and flashed?")


def keep_sending(board, data):
    """The board idles the motors 80 ms after the last request, so repeat it."""
    print("Motors requested. Ctrl+C stops them.")
    try:
        while True:
            board.set_feature(REPORT_ID, data)
            time.sleep(SEND_EVERY_S)
    except KeyboardInterrupt:
        board.set_feature(REPORT_ID, request(PLATTERS))
        print("Stopped.")


def watch(board, _):
    last = None
    while True:
        report = board.read()
        if report[0] != 0x01:
            continue
        shown = report[1:5] + report[8:10]
        if shown == last:
            continue
        last = shown
        held = [DPAD.get(report[8] & 0x0F, "")]
        held += [name for bit, name in BUTTONS_8.items() if report[8] & bit]
        held += [name for bit, name in BUTTONS_9.items() if report[9] & bit]
        print(f"left x={report[1]:3} y={report[2]:3}   right x={report[3]:3} y={report[4]:3}   "
              + ", ".join(filter(None, held)), flush=True)


def names(flags, known):
    return ", ".join(name for bit, name in known.items() if flags & bit)


def status(board, _):
    while True:
        s = parse_status(board.get_feature(REPORT_ID))
        flags = names(s["flags"], FLAG_NAMES) or "no STM32"
        print(f"{flags} | received {s['received']} lost {s['lost']} corrupted {s['corrupted']} "
              f"UART errors {s['uart_errors']} | knobs {s['knob_l']} {s['knob_r']} "
              f"sliders {s['slider_l']} {s['slider_r']} buttons {s['button_l']} {s['button_r']} | "
              f"speeds {s['speed_l']:+.2f} {s['speed_r']:+.2f} errors {s['errors_l']:x} {s['errors_r']:x} | "
              f"left: {names(s['flags_l'], PLATTER_FLAG_NAMES) or 'offline'} | "
              f"right: {names(s['flags_r'], PLATTER_FLAG_NAMES) or 'offline'} | "
              f"{s['centivolts'] / 100:.1f} V", flush=True)
        time.sleep(0.5)


def spin(board, args):
    left, right = float(args[0]), float(args[1])
    resistance = float(args[2]) if len(args) > 2 else 0.0
    keep_sending(board, request(PLATTERS, True, platter(left, resistance), platter(right, resistance)))


def noise(board, _):
    """What the board does while nobody touches it. Every reading should stay well inside its limit."""
    data = request(PLATTERS, True, platter(RECORD_33), platter(RECORD_33))
    readings = {name: [] for name in ("speed_l", "speed_r", "hand_l", "hand_r", "slider_l", "slider_r")}
    print("Spinning both platters for 15 seconds. Don't touch anything.")
    start = time.monotonic()
    try:
        while (elapsed := time.monotonic() - start) < 15:
            board.set_feature(REPORT_ID, data)
            s = parse_status(board.get_feature(REPORT_ID))
            if elapsed > 4:   # up to speed by then
                for name, values in readings.items():
                    values.append(s[name])
            time.sleep(0.01)
    finally:
        board.set_feature(REPORT_ID, request(PLATTERS))
    for side, letter in (("left", "l"), ("right", "r")):
        speeds, hands, sliders = (readings[f"{name}_{letter}"] for name in ("speed", "hand", "slider"))
        print(f"{side:5}  motor {names(s[f'flags_{letter}'], PLATTER_FLAG_NAMES) or 'offline'}\n"
              f"       speed {min(speeds):+.3f} to {max(speeds):+.3f} turns/s, asked for {RECORD_33:+.3f}\n"
              f"       push  up to {max(map(abs, hands)) / 1000:.3f}, a hand counts from {HAND_START}\n"
              f"       slider {min(sliders)} to {max(sliders)}, moves when it is 40 away")


def vibrate(board, args):
    if args[0] not in ("left", "right"):
        sys.exit("SIDE is left or right.")
    hz = float(args[1]) if len(args) > 1 else 60.0
    ms = int(args[2]) if len(args) > 2 else 200
    # A new vibration needs an ID that the board has not just seen.
    vibration_id = int(time.time() * 10) % 255 + 1
    shake = platter(strength=0.5, hz=hz, ms=ms, vibration_id=vibration_id)
    keep_sending(board, request(PLATTERS, True, **{args[0]: shake}))


def bootsel(board, _):
    board.set_feature(REPORT_ID, request(BOOTSEL))


def restart(board, _):
    board.set_feature(REPORT_ID, request(RESTART))


COMMANDS = {"watch": (watch, 0), "status": (status, 0), "spin": (spin, 2), "noise": (noise, 0),
            "vibrate": (vibrate, 1), "bootsel": (bootsel, 0), "restart": (restart, 0)}


def main():
    name, args = (sys.argv[1] if len(sys.argv) > 1 else ""), sys.argv[2:]
    if name not in COMMANDS or len(args) < COMMANDS[name][1]:
        sys.exit(__doc__)
    try:
        COMMANDS[name][0](open_board(), args)
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
