class_name GamepadInput
extends DjInput
## DualSense (or any standard gamepad), with a keyboard fallback.
##   Left stick X / A,D     crossfader; it stays where you leave it
##   L1 / Q                 deck A bass on/off
##   R1 / E                 deck B bass on/off
##   Right stick up / W     filter sweep; release to snap it open

const DEADZONE := 0.12
## Full-stick crossfader travel per second.
const FADER_SPEED := 1.0
const KEY_FADER_SPEED := 0.12
const KEY_FILTER_SPEED := 0.14

var _was_down := {}


func poll(delta: float) -> void:
	var pads := Input.get_connected_joypads()
	var pad: int = pads[0] if not pads.is_empty() else -1
	var fader_stick := 0.0
	var filter_stick := 0.0
	if pad >= 0:
		fader_stick = shape_stick(Input.get_joy_axis(pad, JOY_AXIS_LEFT_X))
		filter_stick = maxf(0.0, -_deadzone(Input.get_joy_axis(pad, JOY_AXIS_RIGHT_Y)))
	var keys := float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
	crossfader = clampf(crossfader + (fader_stick * FADER_SPEED + keys * KEY_FADER_SPEED) * delta, 0.0, 1.0)

	if Input.is_physical_key_pressed(KEY_W):
		filter = minf(1.0, filter + KEY_FILTER_SPEED * delta)
	else:
		filter = filter_stick

	if _just_pressed("bass_a", pad, JOY_BUTTON_LEFT_SHOULDER, KEY_Q):
		bass_a = 1.0 - bass_a
	if _just_pressed("bass_b", pad, JOY_BUTTON_RIGHT_SHOULDER, KEY_E):
		bass_b = 1.0 - bass_b


## Squared response: small tilts make the slow moves that long blends need.
static func shape_stick(raw: float) -> float:
	var value := _deadzone(raw)
	return value * absf(value)


static func _deadzone(raw: float) -> float:
	return signf(raw) * clampf(inverse_lerp(DEADZONE, 1.0, absf(raw)), 0.0, 1.0)


func _just_pressed(id: String, pad: int, button: JoyButton, key: Key) -> bool:
	var down := Input.is_physical_key_pressed(key) or (pad >= 0 and Input.is_joy_button_pressed(pad, button))
	var pressed: bool = down and not _was_down.get(id, false)
	_was_down[id] = down
	return pressed
