class_name Turntables
extends RefCounted
## The board's motorized turntables: they spin while a level is played, and a hit is felt in
## the one that made it. All of their feel is here. Without a board this does nothing.

## Turns per second, clockwise. A record at 33 1/3 rpm turns this fast.
const SPEED := 33.333 / 60.0
const SPEED_STEP := 0.05
const MAX_SPEED := 1.5
## Added to the feel that is tuned into the STM32, 0 to 1. At 0 the platters feel as tuned.
const RESISTANCE := 0.0
const RESISTANCE_STEP := 0.05

## [strength 0 to 1, hertz, milliseconds]
const STRIKE := [0.7, 80.0, 70]
const ARRIVE := [0.4, 50.0, 90]

## The Pico stops the motors after 80 ms without a message, so a game that hangs can't leave
## them running. Never repeat messages from anywhere but update().
const SEND_EVERY_MS := 15

const SECTION := "turntables"

## Off keeps the motors still, for playing with free platters.
var motors := true
var speed := SPEED
var resistance := RESISTANCE

var _line: Object
var _spinning := false
var _sent_at := -SEND_EVERY_MS
var _vibration := randi_range(1, 255)
var _platters: Array[BoardMessage.Platter] = [BoardMessage.Platter.new(), BoardMessage.Platter.new()]


## Looks for the board from now on. `line` replaces the USB connection in tests.
func connect_board(line: Object = null) -> void:
	if line:
		_line = line
	elif _line == null and ClassDB.class_exists("BoardHid"): # only in the Windows version
		_line = ClassDB.instantiate("BoardHid")


func disconnect_board() -> void:
	stop()
	_line = null


func is_linked() -> bool:
	return _line != null and _line.is_linked()


## The STM32 brings them up to speed gently.
func spin() -> void:
	_spinning = motors and _line != null


func stop() -> void:
	if not _spinning:
		return
	_spinning = false
	for platter in _platters:
		platter.strength = 0.0
	_line.send(BoardMessage.pack(false, _platters))


## Shakes one platter. False if it can't, so the caller can use a gamepad's rumble.
func shake(deck: int, feel: Array) -> bool:
	if not _spinning or not is_linked():
		return false
	_vibration = _vibration % 255 + 1
	var platter := _platters[deck]
	platter.strength = feel[0]
	platter.hertz = feel[1]
	platter.milliseconds = feel[2]
	platter.vibration = _vibration
	return true


## Call every frame.
func update() -> void:
	var now := Time.get_ticks_msec()
	if not _spinning or now - _sent_at < SEND_EVERY_MS:
		return
	_sent_at = now
	for platter in _platters:
		platter.speed = speed
		platter.resistance = resistance
	_line.send(BoardMessage.pack(true, _platters))


func change_speed(steps: int) -> void:
	speed = clampf(speed + steps * SPEED_STEP, 0.0, MAX_SPEED)


func change_resistance(steps: int) -> void:
	resistance = clampf(resistance + steps * RESISTANCE_STEP, 0.0, 1.0)


func use_settings(settings: ConfigFile) -> void:
	motors = settings.get_value(SECTION, "motors", true)
	speed = clampf(settings.get_value(SECTION, "speed", SPEED), 0.0, MAX_SPEED)
	resistance = clampf(settings.get_value(SECTION, "extra_resistance", RESISTANCE), 0.0, 1.0)


func write_settings(settings: ConfigFile) -> void:
	settings.set_value(SECTION, "motors", motors)
	settings.set_value(SECTION, "speed", speed)
	settings.set_value(SECTION, "extra_resistance", resistance)


func describe() -> String:
	return "board %s   turntables %s   %.1f rpm   resistance %s" % [
		"connected" if is_linked() else "not found", "on" if motors else "off", speed * 60.0,
		"as tuned" if is_zero_approx(resistance) else "tuned + %d%%" % roundi(resistance * 100.0)]
