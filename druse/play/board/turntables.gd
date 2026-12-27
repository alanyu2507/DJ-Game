class_name Turntables
extends RefCounted
## The board's motorized turntables: they spin while a level is played, and a hit is felt in
## the one that made it. All of their feel is here. Without a board this does nothing.

## Turns per second, clockwise. A record at 33 1/3 rpm turns this fast.
const SPEED := 33.333 / 60.0
const SPEED_STEP := 0.05
## Never still: the STM32 then holds a platter like a spring, which would undo every turn.
const MIN_SPEED := 0.05
## The STM32 goes no faster.
const MAX_SPEED := 1.0
## Added to the feel that is tuned into the STM32, 0 to 1. At 0 the platters feel as tuned.
const RESISTANCE := 0.0
const RESISTANCE_STEP := 0.05
## How strong the clicks are, 1 is as tuned into the STM32. It limits them as well.
const MIN_CLICK := 0.1
const MAX_CLICK := 1.8
const CLICK_STEP := 0.1

## [strength 0 to 1, hertz from 10 to 200, milliseconds]. 1 is all that the STM32 allows.
const STRIKE := [1.0, 60.0, 130]
const ARRIVE := [0.5, 50.0, 90]
## While the port cuts the lasers: [strength, hertz]. Far below a strike, so that one stands out.
const HUM := [0.3, 90.0]
## The STM32 only knows vibrations that end, so a hum is a chain of them that overlap.
const HUM_MS := 500
const HUM_RENEW_MS := 250

## The Pico stops the motors after 80 ms without a message, so a game that hangs can't leave
## them running. Never repeat messages from anywhere but update().
const SEND_EVERY_MS := 15
const SILENCE_MS := 80
## After a stutter shorter than this, the motors that it stopped start again by themselves.
const STUTTER_MS := 1000
## The STM32 only starts a motor after it was told "off" for 50 ms.
const OFF_MS := 100
## How long the STM32's answer may take to arrive after the motors were asked for.
const ANSWER_MS := 300

const SECTION := "turntables"

enum State {
	STILL,
	STARTING, ## saying "off" for a moment first
	RUNNING,
	LAPSED, ## the game froze for long or the board was unplugged; only the player may start them again
}

enum Feel {
	SPIN_UNTIL_HELD, ## turns until a hand holds it, and then goes along with the hand
	SPIN, ## just turns, for a platter that nobody plays; a hand may hold it, but that says nothing
	BY_HAND, ## stands still and is turned by hand, for a platter in play
}

## Going to BY_HAND takes this long at most, because a spinning platter has to stop first.
const BRAKE_MS := 600

## Off keeps the motors still, for playing with free platters.
var motors := true
## How many times the hand feels a click in a full turn, up to 15: once per step of the game.
## BY_HAND, they have fixed places: at 128 and whole parts of 256 in the stick's left/right angle.
var clicks := 0
var click_strength := 1.0
## Per platter, and it may change while they run.
var feel: Array[Feel] = [Feel.SPIN_UNTIL_HELD, Feel.SPIN_UNTIL_HELD]
var speed := SPEED
var resistance := RESISTANCE

var _line: Object
var _state := State.STILL
var _state_since := 0
## Starting again after a stutter, not because the player asked.
var _restarting := false
var _updated_at := 0
var _sent_at := -SEND_EVERY_MS
var _vibration := randi_range(1, 255)
var _platters: Array[BoardMessage.Platter] = [BoardMessage.Platter.new(), BoardMessage.Platter.new()]
## Per platter: should it hum, since when does it (-1 if it doesn't), and until when a shake lasts.
var _hum_wanted: Array[bool] = [false, false]
var _hum_since: Array[int] = [-1, -1]
var _shake_until: Array[int] = [0, 0]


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


## The STM32 brings them up to speed gently. From still this also restarts motors that a fault
## stopped, so call it only for something the player did.
func spin() -> void:
	if motors and _line and _state == State.STILL:
		_restarting = false
		_enter(State.STARTING)
		_updated_at = _state_since


func stop() -> void:
	if _state in [State.STARTING, State.RUNNING]:
		_switch_off()
	_enter(State.STILL)


## The player's switch. Motors that have stopped by themselves are started again instead.
func toggle() -> void:
	if stopped().has(true):
		stop()
		spin()
		return
	motors = not motors
	if not motors:
		stop()


## Which platters should be driven but wait for the player to restart them: [left, right]
func stopped() -> Array[bool]:
	if _state == State.LAPSED:
		return [true, true]
	if _state != State.RUNNING or Time.get_ticks_msec() - _state_since < ANSWER_MS:
		return [false, false]
	var status := _status()
	return [status.needs_restart(0), status.needs_restart(1)]


## Shakes one platter. False if it can't, so the caller can use a gamepad's rumble.
func shake(deck: int, feel: Array) -> bool:
	if _state != State.RUNNING or not is_linked():
		return false
	_vibrate(deck, feel[0], feel[1], feel[2])
	_shake_until[deck] = Time.get_ticks_msec() + int(feel[2])
	_hum_since[deck] = -1
	return true


## Whether a platter should hum from now on. A shake interrupts the hum, which then goes on.
func hum(deck: int, on: bool) -> void:
	_hum_wanted[deck] = on


## Call every frame.
func update() -> void:
	if _state not in [State.STARTING, State.RUNNING]:
		return
	var now := Time.get_ticks_msec()
	var silence := now - _updated_at
	var interrupted := silence >= SILENCE_MS or not is_linked()
	_updated_at = now
	if interrupted and _state == State.RUNNING:
		# What the board said last is from before the stutter
		var stutter := is_linked() and silence < STUTTER_MS and not _status().has_error() and not stopped().has(true)
		_switch_off()
		_restarting = stutter
		_enter(State.STARTING if stutter else State.LAPSED)
		return
	if interrupted:
		_state_since = now # a level's first frames can be slow
		if _restarting and (not is_linked() or silence >= STUTTER_MS):
			_enter(State.LAPSED)
			return
	elif _state == State.STARTING and now - _state_since >= OFF_MS:
		# A motor may have failed during the stutter, and only the player may restart that
		_enter(State.LAPSED if _restarting and _status().has_error() else State.RUNNING)
		if _state == State.LAPSED:
			return
	if now - _sent_at < SEND_EVERY_MS:
		return
	_sent_at = now
	for deck in 2:
		_platters[deck].speed = speed
		_platters[deck].by_hand = feel[deck] == Feel.BY_HAND
		_platters[deck].clicks = 0 if feel[deck] == Feel.SPIN else clicks # only with clicks are holds noticed
		_platters[deck].resistance = resistance
		if _state == State.RUNNING:
			_keep_humming(deck, now)
	_line.send(BoardMessage.pack(_state == State.RUNNING, _platters, click_strength))


func change_speed(steps: int) -> void:
	speed = clampf(speed + steps * SPEED_STEP, MIN_SPEED, MAX_SPEED)


func change_resistance(steps: int) -> void:
	resistance = clampf(resistance + steps * RESISTANCE_STEP, 0.0, 1.0)


func change_click_strength(steps: int) -> void:
	click_strength = clampf(snappedf(click_strength + steps * CLICK_STEP, CLICK_STEP), MIN_CLICK, MAX_CLICK)


func use_settings(settings: ConfigFile) -> void:
	motors = settings.get_value(SECTION, "motors", true)
	speed = clampf(settings.get_value(SECTION, "speed", SPEED), MIN_SPEED, MAX_SPEED)
	resistance = clampf(settings.get_value(SECTION, "extra_resistance", RESISTANCE), 0.0, 1.0)
	click_strength = clampf(settings.get_value(SECTION, "click_strength", 1.0), MIN_CLICK, MAX_CLICK)


func write_settings(settings: ConfigFile) -> void:
	settings.set_value(SECTION, "motors", motors)
	settings.set_value(SECTION, "speed", speed)
	settings.set_value(SECTION, "extra_resistance", resistance)
	settings.set_value(SECTION, "click_strength", click_strength)


func describe() -> String:
	var words := "board %s   turntables %s   %.1f rpm   resistance %s   clicks %d%%" % [
		"connected" if is_linked() else "not found", "on" if motors else "off", speed * 60.0,
		"as tuned" if is_zero_approx(resistance) else "tuned + %d%%" % roundi(resistance * 100.0), roundi(click_strength * 100.0)]
	if _state == State.RUNNING and is_linked():
		words += "\n%s   %s" % [_status().describe(), describe_speeds()]
	return words


## One line for the log. It changes only when something happens.
func describe_state() -> String:
	var words := "game: motors %s" % State.find_key(_state).to_lower()
	if not is_linked():
		return words + ", board not found"
	return "%s   board: %s" % [words, _status().describe()] if _state == State.RUNNING else words


func describe_speeds() -> String:
	if _state != State.RUNNING or not is_linked():
		return ""
	var status := _status()
	return "turning at %.1f and %.1f rpm" % [status.velocity(0) * 60.0, status.velocity(1) * 60.0]


func _keep_humming(deck: int, now: int) -> void:
	if now < _shake_until[deck]:
		return
	if not _hum_wanted[deck]:
		if _hum_since[deck] >= 0:
			_platters[deck].strength = 0.0 # fades it out at once
		_hum_since[deck] = -1
	elif _hum_since[deck] < 0 or now - _hum_since[deck] >= HUM_RENEW_MS:
		_vibrate(deck, HUM[0], HUM[1], HUM_MS)
		_hum_since[deck] = now


func _vibrate(deck: int, strength: float, hertz: float, milliseconds: int) -> void:
	_vibration = _vibration % 255 + 1
	var platter := _platters[deck]
	platter.strength = strength
	platter.hertz = hertz
	platter.milliseconds = milliseconds
	platter.vibration = _vibration


func _switch_off() -> void:
	for deck in 2:
		_platters[deck].strength = 0.0
		_hum_since[deck] = -1
		_shake_until[deck] = 0
	_line.send(BoardMessage.pack(false, _platters))


func _status() -> BoardStatus:
	return BoardStatus.new(_line.status())


func _enter(state: State) -> void:
	_state = state
	_state_since = Time.get_ticks_msec()
