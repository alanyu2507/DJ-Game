class_name PlayerControls
extends Controls
## DualSense (or any standard gamepad) and keyboard, mirrored left and right.
##   Stick                            wheel: point where the port should be
##   L2 / R2                          slider
##   D-pad left/right, Square/Circle  knob down / up
##   L1 / R1                          strike

const STICK_REACH := 0.6
## The rim runs from 35 to 145 degrees, counted from straight down.
const RIM_FROM := 35.0
const RIM_SPAN := 110.0
## Per second, how fast the port follows the stick and the trigger.
const FOLLOW := 20.0
const KEY_SPEED := 0.75
const TRIGGER_REST := 0.02

const PADS: Array[Dictionary] = [
	{x = JOY_AXIS_LEFT_X, y = JOY_AXIS_LEFT_Y, slider = JOY_AXIS_TRIGGER_LEFT, strike = JOY_BUTTON_LEFT_SHOULDER,
		down = JOY_BUTTON_DPAD_LEFT, up = JOY_BUTTON_DPAD_RIGHT},
	{x = JOY_AXIS_RIGHT_X, y = JOY_AXIS_RIGHT_Y, slider = JOY_AXIS_TRIGGER_RIGHT, strike = JOY_BUTTON_RIGHT_SHOULDER,
		down = JOY_BUTTON_X, up = JOY_BUTTON_B},
]
const KEYS: Array[Dictionary] = [
	{wheel = [KEY_S, KEY_W], slider = [KEY_A, KEY_D], down = KEY_Q, up = KEY_E, strike = KEY_F},
	{wheel = [KEY_K, KEY_I], slider = [KEY_J, KEY_L], down = KEY_U, up = KEY_O, strike = KEY_H},
]

## Presses since the last poll, so a tap between two frames is never lost.
var _presses: Array[Dictionary] = [{}, {}]
var _trigger_used := [false, false]


## Feed every input event here.
func note(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	for i in 2:
		for action in ["strike", "down", "up"]:
			if (event is InputEventJoypadButton and event.button_index == PADS[i][action]) \
					or (event is InputEventKey and event.physical_keycode == KEYS[i][action]):
				_presses[i][action] = true


func poll(_beat: float, delta: float) -> void:
	var pads := Input.get_connected_joypads()
	for i in 2:
		var deck := decks[i]
		deck.wheel += _key_axis(KEYS[i].wheel) * KEY_SPEED * delta
		deck.slider += _key_axis(KEYS[i].slider) * KEY_SPEED * delta
		if not pads.is_empty():
			_read_pad(i, pads[0], delta)
		deck.wheel = clampf(deck.wheel, 0.0, 1.0)
		deck.slider = clampf(deck.slider, 0.0, 1.0)
		deck.knob = clampi(deck.knob + int(_presses[i].has("up")) - int(_presses[i].has("down")), 0, 2)
		deck.struck = _presses[i].has("strike")
		_presses[i].clear()


func _read_pad(i: int, pad: int, delta: float) -> void:
	var follow := 1.0 - exp(-FOLLOW * delta)
	var aim := rim_position(i, Vector2(Input.get_joy_axis(pad, PADS[i].x), Input.get_joy_axis(pad, PADS[i].y)))
	if aim >= 0.0:
		decks[i].wheel = lerpf(decks[i].wheel, aim, follow)
	var trigger := Input.get_joy_axis(pad, PADS[i].slider)
	_trigger_used[i] = _trigger_used[i] or trigger > TRIGGER_REST
	if _trigger_used[i]:
		decks[i].slider = lerpf(decks[i].slider, minf(trigger * 1.05, 1.0), follow)


## Place on a deck's rim that a stick points at, or -1 when it rests or points across the dial.
static func rim_position(deck: int, stick: Vector2) -> float:
	if stick.length() < STICK_REACH:
		return -1.0
	var angle := rad_to_deg(atan2(stick.x if deck == 1 else -stick.x, stick.y))
	if angle < -20.0:
		return -1.0
	return clampf((angle - RIM_FROM) / RIM_SPAN, 0.0, 1.0)


func _key_axis(pair: Array) -> float:
	return float(Input.is_physical_key_pressed(pair[1])) - float(Input.is_physical_key_pressed(pair[0]))
