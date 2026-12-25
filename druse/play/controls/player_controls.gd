class_name PlayerControls
extends Controls
## A DualSense (or any standard gamepad), Alan's DJ board, and the keyboard, mirrored left
## and right. The board shows up as a DualSense with the same mapping:
##   Stick left/right                 turntable: turns the port around the dial
##   Stick up/down                    slider: how wide the port opens
##   Stick press                      strike
##   D-pad left/right, Square/Circle  knob down / up
##
## Sideways is a speed for both: the port turns while the stick is pushed, or while the
## board's turntable turns, and stays where it is after that. Right is clockwise.
## The slider and knob differ. A thumbstick springs back, so it pushes the width up and
## down and each tap moves the knob one step. The board's slider stays where it is put, so
## the stick's height is the width itself, and its knob holds left for low and right for
## high, with neither for medium.

## Rim ranges per second, and widths per second, with the stick pushed all the way.
const STICK_TURN := 1.7
const STICK_WIDEN := 1.5
const STICK_REST := 0.22
## The smaller direction of a tilted stick counts only above this share of the larger one.
const STICK_CROSS := 0.45
## A thumb can't stop dead, so close to its goal the port moves at this share of the speed.
const NEAR_SPEED := 0.35
const NEAR := 0.12
## Degrees per second of the turntable that the board sends as a full stick.
const BOARD_TURN := 360.0
const BOARD_REST := 0.02
## The last bit of the board's slider at either end counts as the end.
const BOARD_END := 0.03
const BOARD_FOLLOW := 40.0
const KEY_TURN := 1.3
const KEY_WIDEN := 1.1
## The rim runs from 35 to 145 degrees, counted from straight down.
const RIM_FROM := 35.0
const RIM_SPAN := 110.0

const PADS: Array[Dictionary] = [
	{x = JOY_AXIS_LEFT_X, y = JOY_AXIS_LEFT_Y, strike = JOY_BUTTON_LEFT_STICK,
		down = JOY_BUTTON_DPAD_LEFT, up = JOY_BUTTON_DPAD_RIGHT},
	{x = JOY_AXIS_RIGHT_X, y = JOY_AXIS_RIGHT_Y, strike = JOY_BUTTON_RIGHT_STICK,
		down = JOY_BUTTON_X, up = JOY_BUTTON_B},
]
const KEYS: Array[Dictionary] = [
	{turn = [KEY_A, KEY_D], widen = [KEY_S, KEY_W], down = KEY_Q, up = KEY_E, strike = KEY_F},
	{turn = [KEY_J, KEY_L], widen = [KEY_K, KEY_I], down = KEY_U, up = KEY_O, strike = KEY_H},
]

## True for the DJ board, false for a gamepad whose sticks spring back.
var board := false

var _chart: Chart
## Presses since the last poll, so a tap between two frames is never lost.
var _presses: Array[Dictionary] = [{}, {}]


func _init(is_board := false) -> void:
	board = is_board


func reset(chart: Chart) -> void:
	super(chart)
	_chart = chart


## Feed every input event here.
func note(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	for i in 2:
		for action in ["strike", "down", "up"]:
			if (event is InputEventJoypadButton and event.button_index == PADS[i][action]) \
					or (event is InputEventKey and event.physical_keycode == KEYS[i][action]):
				_presses[i][action] = true


func poll(beat: float, delta: float) -> void:
	var pads := Input.get_connected_joypads()
	for i in 2:
		var deck := decks[i]
		_move(i, "wheel", _key_axis(KEYS[i].turn) * upward(i) * KEY_TURN, beat, delta)
		_move(i, "slider", _key_axis(KEYS[i].widen) * KEY_WIDEN, beat, delta)
		deck.knob = clampi(deck.knob + int(_presses[i].has("up")) - int(_presses[i].has("down")), 0, 2)
		if not pads.is_empty():
			var stick := Vector2(Input.get_joy_axis(pads[0], PADS[i].x), -Input.get_joy_axis(pads[0], PADS[i].y))
			if board:
				var low := Input.is_joy_button_pressed(pads[0], PADS[i].down)
				var high := Input.is_joy_button_pressed(pads[0], PADS[i].up)
				read_board(i, stick, int(high) - int(low), delta)
			else:
				read_stick(i, stick, beat, delta)
		deck.struck = _presses[i].has("strike")
		_presses[i].clear()


## A gamepad's stick, y up.
func read_stick(i: int, stick: Vector2, beat: float, delta: float) -> void:
	var push := shape(stick)
	_move(i, "wheel", push.x * upward(i) * STICK_TURN, beat, delta)
	_move(i, "slider", push.y * STICK_WIDEN, beat, delta)


## The board's turntable and slider as a stick, y up, and its knob as -1, 0 or 1.
func read_board(i: int, stick: Vector2, knob: int, delta: float) -> void:
	var deck := decks[i]
	if absf(stick.x) > BOARD_REST:
		deck.wheel = clampf(deck.wheel + stick.x * upward(i) * BOARD_TURN / RIM_SPAN * delta, 0.0, 1.0)
	var width := clampf(inverse_lerp(BOARD_END, 1.0 - BOARD_END, stick.y * 0.5 + 0.5), 0.0, 1.0)
	deck.slider = lerpf(deck.slider, width, 1.0 - exp(-BOARD_FOLLOW * delta))
	deck.knob = 1 + knob


## Clockwise takes the left port up and the right port down.
static func upward(deck: int) -> float:
	return 1.0 if deck == 0 else -1.0


## Each direction by itself, without what a thumb adds by accident. Gentle near the middle.
static func shape(stick: Vector2) -> Vector2:
	var push := Vector2.ZERO
	for axis in 2:
		var size := absf(stick[axis])
		if size > STICK_REST and size > absf(stick[1 - axis]) * STICK_CROSS:
			push[axis] = signf(stick[axis]) * pow(minf((size - STICK_REST) / (0.95 - STICK_REST), 1.0), 1.4)
	return push


func _move(i: int, control: String, speed: float, beat: float, delta: float) -> void:
	if speed == 0.0:
		return
	var at: float = decks[i].get(control)
	var goal := _goal(i, control, beat)
	speed *= lerpf(NEAR_SPEED, 1.0, smoothstep(0.02, NEAR, absf(goal - at)))
	decks[i].set(control, clampf(at + speed * delta, 0.0, 1.0))


## Where a deck's wheel or slider should be when its current or next move is over.
func _goal(deck: int, control: String, beat: float) -> float:
	for move: Chart.Move in _chart.moves_of(deck, control):
		if move.end > beat:
			if move.start < beat + 1.0:
				return move.to
			break
	return _chart.target(deck, control, beat)


func _key_axis(pair: Array) -> float:
	return float(Input.is_physical_key_pressed(pair[1])) - float(Input.is_physical_key_pressed(pair[0]))
