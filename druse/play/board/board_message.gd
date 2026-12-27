class_name BoardMessage
extends RefCounted
## What the game asks of the board's two turntables, as the Pico reads it: DualSense feature
## report 0xE0. The layout is Request in firmware/pico/src/pc_protocol.h.

const REPORT := 0xE0
const VERSION := 1
const PLATTERS := 1
const ENABLE_MOTORS := 0x02
## The click strength sits above the first two flags, in twentieths of the tuned one.
const STRENGTH_SHIFT := 2
const STRENGTH_STEPS := 20
const SPIN := 0x01
const BY_HAND := 0x02
const CLICKS_SHIFT := 4
const SIZE := 64
const PLATTER_AT := [6, 26]

class Platter:
	## Turns per second, clockwise.
	var speed := 0.0
	## Only the hand turns it. The speed doesn't matter then.
	var by_hand := false
	## How many a hand feels in a full turn, up to 15.
	var clicks := 0
	## 0 is the feel tuned into the STM32, up to 1 adds to it.
	var resistance := 0.0
	var strength := 0.0
	var hertz := 0.0
	var milliseconds := 0
	## A new number starts a new vibration.
	var vibration := 0


## With motors false everything is zero, which means idle. A click strength of 1 is the one
## tuned into the STM32.
static func pack(motors: bool, platters: Array[Platter], click_strength := 1.0) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(SIZE)
	bytes[0] = REPORT
	bytes[1] = "D".unicode_at(0)
	bytes[2] = "J".unicode_at(0)
	bytes[3] = VERSION
	bytes[4] = PLATTERS
	if not motors:
		return bytes
	bytes[5] = ENABLE_MOTORS
	if not is_equal_approx(click_strength, 1.0): # which is what 0 means
		bytes[5] |= roundi(click_strength * STRENGTH_STEPS) << STRENGTH_SHIFT
	for deck in 2:
		var at: int = PLATTER_AT[deck]
		var platter := platters[deck]
		var spins := platter.speed != 0.0 and not platter.by_hand
		bytes[at] = (SPIN if spins else 0) | (BY_HAND if platter.by_hand else 0) | platter.clicks << CLICKS_SHIFT
		bytes.encode_float(at + 1, platter.speed if spins else 0.0)
		bytes.encode_float(at + 5, platter.resistance)
		bytes.encode_float(at + 9, platter.strength)
		bytes.encode_float(at + 13, platter.hertz)
		bytes.encode_u16(at + 17, platter.milliseconds)
		bytes[at + 19] = platter.vibration
	return bytes
