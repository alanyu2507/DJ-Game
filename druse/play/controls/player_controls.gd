class_name PlayerControls
extends Controls
## A DualSense (or any standard gamepad), Alan's DJ board, and the keyboard, mirrored left
## and right. The board shows up as a DualSense with the same mapping:
##   Stick left/right                 turntable: moves the port's middle from segment to segment
##   Stick up/down                    slider: one segment more or less on both sides
##   Stick press                      strike
##   D-pad left/right, Square/Circle  knob down / up
##
## Right is clockwise. A thumbstick springs back, so a push moves one step at once and more
## steps while it is held, and a tap moves the knob one step. The board sends its
## turntable's speed as left/right, its slider's position as up/down, and its knob by holding
## left for low and right for high, with neither for medium.
##
## Nothing in between two segments ever reaches the game: a hand is counted in steps, and has
## to go clearly past the edge of a step to leave it.

## Steps, as counted from the middle of the current one, at which the next one is taken.
## Half a step is the edge; the rest keeps a shaky reading from going back and forth.
const LEAVE := 0.65

## A push counts from START on, until the stick is nearly back in the middle.
const STICK_START := 0.4
const STICK_REST := 0.22
## The smaller direction of a tilted stick counts only above this share of the larger one.
const STICK_CROSS := 0.6
## Seconds a push has to last to go beyond its first step.
const REPEAT := 0.14
## Rims per second and widths per second, with the stick pushed all the way.
const STICK_TURN := 2.2
const STICK_WIDEN := 6.0
## A thumb can't stop dead, so next to its goal the port moves at this share of the speed.
const NEAR_SPEED := 0.45

## Degrees per second of the turntable that the board sends as a full stick.
const BOARD_TURN := 360.0
## Degrees of the turntable from one end of the rim to the other.
const BOARD_RIM := 180.0
## Slower than this, as a share of a full stick, nobody is turning it: it is let go of, and
## what is left of an unfinished step fades.
const BOARD_REST := 0.05
const BOARD_FORGET := 4.0
## The last bit of the board's slider at either end counts as the end.
const BOARD_END := 0.03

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

## One wheel or slider, counted in steps.
class Hand:
	var step := 0
	var steps := 1
	## Where it really is, in steps: 0 is the middle of the first one.
	var real := 0.0
	var way := 0.0
	var wait := 0.0

	func put(at: int) -> void:
		step = clampi(at, 0, steps - 1)
		real = step

	## Takes the next step only when it is clearly there.
	func settle() -> void:
		real = clampf(real, -0.5, steps - 0.5)
		if absf(real - step) > LEAVE:
			step = clampi(roundi(real), 0, steps - 1)

	func push(speed: float, delta: float) -> void:
		if speed == 0.0:
			way = 0.0
			real = step
			return
		if signf(speed) != way:
			way = signf(speed)
			wait = REPEAT
			put(step + int(way))
			return
		wait -= delta
		if wait <= 0.0:
			real += speed * delta
			settle()

## True for the DJ board, false for a gamepad whose sticks spring back.
var board := false

var _chart: Chart
var _wheels: Array[Hand] = [Hand.new(), Hand.new()]
var _sliders: Array[Hand] = [Hand.new(), Hand.new()]
## Presses since the last poll, so a tap between two frames is never lost.
var _presses: Array[Dictionary] = [{}, {}]


func _init(is_board := false) -> void:
	board = is_board


func reset(chart: Chart) -> void:
	super(chart)
	_chart = chart
	for i in 2:
		_wheels[i].steps = chart.segments
		_wheels[i].put(Segments.at(decks[i].wheel, chart.segments))
		_sliders[i].steps = Segments.growths(chart.segments) + 1
		_sliders[i].put(Segments.growth(decks[i].slider, chart.segments))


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
		deck.knob = clampi(deck.knob + int(_presses[i].has("up")) - int(_presses[i].has("down")), 0, 2)
		var push := Vector2(_key_axis(KEYS[i].turn), _key_axis(KEYS[i].widen))
		if pads.is_empty() or (push != Vector2.ZERO and not board):
			read_stick(i, push, beat, delta)
		else:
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
	var push := shape(stick, Vector2(_wheels[i].way * upward(i), _sliders[i].way))
	var speed := Vector2(push.x * upward(i) * STICK_TURN * _chart.segments, push.y * STICK_WIDEN)
	if absf(_goal(i, "wheel", beat) - decks[i].wheel) * _chart.segments < 1.5:
		speed.x *= NEAR_SPEED
	_wheels[i].push(speed.x, delta)
	_sliders[i].push(speed.y, delta)
	_show(i)


## The board's turntable and slider as a stick, y up, and its knob as -1, 0 or 1.
func read_board(i: int, stick: Vector2, knob: int, delta: float) -> void:
	var wheel := _wheels[i]
	if absf(stick.x) > BOARD_REST:
		wheel.real += stick.x * upward(i) * BOARD_TURN / BOARD_RIM * _chart.segments * delta
		wheel.settle()
	else:
		wheel.real = lerpf(wheel.real, wheel.step, 1.0 - exp(-BOARD_FORGET * delta))
	var slider := _sliders[i]
	var share := clampf(inverse_lerp(BOARD_END, 1.0 - BOARD_END, stick.y * 0.5 + 0.5), 0.0, 1.0)
	slider.real = share * slider.steps - 0.5
	slider.settle()
	decks[i].knob = 1 + knob
	_show(i)


func _show(i: int) -> void:
	decks[i].wheel = Segments.middle(_wheels[i].step, _chart.segments)
	decks[i].slider = Segments.width(_sliders[i].step, _chart.segments)


## Clockwise takes the left port up and the right port down.
static func upward(deck: int) -> float:
	return 1.0 if deck == 0 else -1.0


## Each direction by itself, without what a thumb adds by accident. `held` tells which
## directions are being pushed already; a new one needs a clear push.
static func shape(stick: Vector2, held := Vector2.ZERO) -> Vector2:
	var push := Vector2.ZERO
	for axis in 2:
		var size := absf(stick[axis])
		var going := held[axis] * stick[axis] > 0.0
		if size > (STICK_REST if going else STICK_START) and size > absf(stick[1 - axis]) * STICK_CROSS:
			push[axis] = signf(stick[axis]) * clampf((size - STICK_REST) / (0.95 - STICK_REST), 0.1, 1.0)
	return push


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
