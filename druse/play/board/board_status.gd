class_name BoardStatus
extends RefCounted
## What the board says about its two turntables: the Pico's answer in feature report 0xE0.
## The layout is Status in firmware/pico/src/pc_protocol.h.

const VERSION := 1
const SIZE := 57 ## with the report ID
const STM32_ALIVE := 0x01
const VELOCITIES_AT := 33
const ERRORS_AT := 41
const PLATTER_FLAGS_AT := 51

## Platter flags, from the STM32.
const ONLINE := 0x01
const MOTOR_ON := 0x04
const NEEDS_RESTART := 0x08
const HELD := 0x10

const NAMES: Array[String] = ["left", "right"]

var _bytes: PackedByteArray


## Empty or foreign bytes count as "nothing known".
func _init(bytes: PackedByteArray) -> void:
	if bytes.size() >= SIZE and bytes.slice(1, 4) == PackedByteArray([0x44, 0x4A, VERSION]):
		_bytes = bytes


func is_known() -> bool:
	return not _bytes.is_empty() and _bytes[4] & STM32_ALIVE


func needs_restart(deck: int) -> bool:
	return _has(deck, NEEDS_RESTART)


## An ODrive reports an error.
func has_error() -> bool:
	return is_known() and (_bytes.decode_u32(ERRORS_AT) | _bytes.decode_u32(ERRORS_AT + 4)) != 0


func motor_on(deck: int) -> bool:
	return _has(deck, MOTOR_ON)


## Only a hand turns it now, by command or because the STM32 noticed a hold.
func is_held(deck: int) -> bool:
	return _has(deck, HELD)


## Turns per second, clockwise.
func velocity(deck: int) -> float:
	return _bytes.decode_float(VELOCITIES_AT + deck * 4) if is_known() else 0.0


func describe() -> String:
	if not is_known():
		return "no word from the STM32"
	var words: Array[String] = []
	for deck in 2:
		var state := "starting"
		if not _has(deck, ONLINE):
			state = "ODrive not found"
		elif needs_restart(deck):
			state = "needs restart"
		elif is_held(deck):
			state = "in the hand"
		elif motor_on(deck):
			state = "motor on"
		var errors := _bytes.decode_u32(ERRORS_AT + deck * 4)
		words.append("%s %s%s" % [NAMES[deck], state, " (ODrive error 0x%x)" % errors if errors else ""])
	return "   ".join(words)


func _has(deck: int, flag: int) -> bool:
	return is_known() and _bytes[PLATTER_FLAGS_AT + deck] & flag != 0
