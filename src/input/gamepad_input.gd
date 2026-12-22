class_name GamepadInput
extends DjInput
## DualSense (or any standard gamepad), mirrored left and right, plus a keyboard
## fallback. Left side is deck A, right side is deck B.
##   Stick left/right      wheel; the needle stays where you leave it
##   L2 / R2               fader
##   L1 / R1               button
##   D-pad / face buttons  up,down = width knob; left,right = color knob

const DEADZONE := 0.1
## Full-stick needle speed, in lanes per second.
const WHEEL_SPEED := 2.4
const KEY_WHEEL_SPEED := 1.0
const KEY_FADER_SPEED := 1.4
## A tap nudges a knob by one step; holding keeps turning it.
const KNOB_STEP := 0.1
const KNOB_HOLD_DELAY := 0.2
const KNOB_SPEED := 1.2
const PADS := {
	"a": {
		"wheel": JOY_AXIS_LEFT_X, "slider": JOY_AXIS_TRIGGER_LEFT, "button": JOY_BUTTON_LEFT_SHOULDER,
		"bass": [JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_UP], "filter": [JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT],
	},
	"b": {
		"wheel": JOY_AXIS_RIGHT_X, "slider": JOY_AXIS_TRIGGER_RIGHT, "button": JOY_BUTTON_RIGHT_SHOULDER,
		"bass": [JOY_BUTTON_A, JOY_BUTTON_Y], "filter": [JOY_BUTTON_X, JOY_BUTTON_B],
	},
}
const KEYS := {
	"a": {"wheel": [KEY_A, KEY_D], "slider": [KEY_S, KEY_W], "button": KEY_Q, "bass": [KEY_Z, KEY_X], "filter": [KEY_C, KEY_V]},
	"b": {"wheel": [KEY_J, KEY_L], "slider": [KEY_K, KEY_I], "button": KEY_U, "bass": [KEY_N, KEY_M], "filter": [KEY_COMMA, KEY_PERIOD]},
}

var _was_down := {}
var _held := {}


func poll(delta: float) -> void:
	var pads := Input.get_connected_joypads()
	var pad: int = pads[0] if not pads.is_empty() else -1
	for id in DECKS:
		var deck: Deck = decks[id]
		var keys: Dictionary = KEYS[id]
		var map: Dictionary = PADS[id]
		var turn := _key_axis(keys["wheel"]) * KEY_WHEEL_SPEED
		if pad >= 0:
			turn += shape_stick(Input.get_joy_axis(pad, map["wheel"])) * WHEEL_SPEED
			deck.slider = clampf(Input.get_joy_axis(pad, map["slider"]), 0.0, 1.0)
		else:
			deck.slider = clampf(deck.slider + _key_axis(keys["slider"]) * KEY_FADER_SPEED * delta, 0.0, 1.0)
		deck.wheel = clampf(deck.wheel + turn * delta, 0.0, 1.0)
		for knob in ["bass", "filter"]:
			var direction := _key_axis(keys[knob])
			if pad >= 0:
				direction += float(Input.is_joy_button_pressed(pad, map[knob][1])) - float(Input.is_joy_button_pressed(pad, map[knob][0]))
			deck.set(knob, clampf(deck.get(knob) + knob_turn(id + knob, signf(direction), delta), 0.0, 1.0))
		var down := Input.is_physical_key_pressed(keys["button"]) or (pad >= 0 and Input.is_joy_button_pressed(pad, map["button"]))
		deck.pressed = down and not _was_down.get(id, false)
		_was_down[id] = down


## How far a knob turns this frame: a step on the first press, then a steady turn.
func knob_turn(id: String, direction: float, delta: float) -> float:
	if direction == 0.0:
		_held[id] = 0.0
		return 0.0
	var before: float = _held.get(id, 0.0)
	_held[id] = before + delta
	if before == 0.0:
		return direction * KNOB_STEP
	return direction * KNOB_SPEED * delta if before >= KNOB_HOLD_DELAY else 0.0


## Squared response: small tilts give fine needle control.
static func shape_stick(raw: float) -> float:
	var value := signf(raw) * clampf(inverse_lerp(DEADZONE, 1.0, absf(raw)), 0.0, 1.0)
	return value * absf(value)


func _key_axis(pair: Array) -> float:
	return float(Input.is_physical_key_pressed(pair[1])) - float(Input.is_physical_key_pressed(pair[0]))
