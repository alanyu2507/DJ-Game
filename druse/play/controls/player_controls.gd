class_name PlayerControls
extends Controls
## A DualSense (or any standard gamepad), Alan's DJ board, and the keyboard, mirrored left
## and right. The board shows up as a DualSense with the same mapping:
##   Stick left/right                 turntable: moves the port from segment to segment
##   Stick up/down                    slider: one segment more or less at the port's upper end
##   Stick press                      strike
##   D-pad left/right, Square/Circle  knob down / up
##
## Right is clockwise. A thumbstick springs back, so a push moves one step at once and more
## steps while it is held, and a tap moves the knob one step.
##
## The board sends as left/right how far the hand has turned its turntable: a full turn goes
## once through the whole range and starts over, and it rests while the motor alone turns it.
## Up/down is its slider's position. Its knob holds left for low and right for high, with
## neither for medium.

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

## A full turn of the board's turntable moves the port this many segments, each with a click.
const BOARD_CLICKS := 8
## Readings in a full turn, and from one click to the next.
const BOARD_CIRCLE := 256
const BOARD_STEP := BOARD_CIRCLE / BOARD_CLICKS
## A step may count this many readings before its click, never after it.
const BOARD_SLACK := 1
## Steps, as counted from the middle of the current one, at which the slider takes the next one.
## Half a step is the edge; the rest keeps a shaky reading from going back and forth.
const BOARD_LEAVE := 0.7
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

## One direction of a thumbstick, which gives steps.
class Push:
	var way := 0.0
	var wait := 0.0
	var part := 0.0

	func steps(speed: float, delta: float) -> int:
		if speed == 0.0:
			way = 0.0
			return 0
		if signf(speed) != way:
			way = signf(speed)
			wait = REPEAT
			part = 0.0
			return int(way)
		wait -= delta
		if wait <= 0.0:
			part += speed * delta
		var whole := int(part)
		part -= whole
		return whole


## The board's turntable, which gives steps. The next one always takes a whole eighth from the last.
## When the hand lets go, the board itself takes back what was left of an unfinished one.
class Platter:
	const UNKNOWN := -1
	var angle := UNKNOWN
	var turned := 0

	func steps(axis: float) -> int:
		var now := clampi(roundi((axis + 1.0) * 0.5 * (BOARD_CIRCLE - 1)), 0, BOARD_CIRCLE - 1)
		var half := BOARD_CIRCLE / 2
		var moved := 0 if angle == UNKNOWN else posmod(now - angle + half, BOARD_CIRCLE) - half
		angle = now
		turned += moved
		var whole := (turned + signi(turned) * BOARD_SLACK) / BOARD_STEP
		turned -= whole * BOARD_STEP
		return whole

	## Takes the next reading as a new start.
	func let_go() -> void:
		angle = UNKNOWN
		turned = 0

## True for the DJ board, false for a gamepad whose sticks spring back.
var board := false

var _chart: Chart
var _ports: Array[Segments.Port] = []
var _turns: Array[Push] = [Push.new(), Push.new()]
var _widenings: Array[Push] = [Push.new(), Push.new()]
var _platters: Array[Platter] = [Platter.new(), Platter.new()]
## Before the first beat the board's slider may stand anywhere, and moving it into place must not
## leave the port shifted. Here is its lowest segment until the turntable moves it, else -1.
var _waiting: Array[int] = [-1, -1]
## Presses since the last poll, so a tap between two frames is never lost.
var _presses: Array[Dictionary] = [{}, {}]


func _init(is_board := false) -> void:
	board = is_board


func reset(chart: Chart) -> void:
	super(chart)
	_chart = chart
	_ports = [start_port(chart, 0), start_port(chart, 1)]
	_waiting = [_ports[0].low, _ports[1].low]
	let_go()


## The turntables may turn unseen now, as in the pause.
func let_go() -> void:
	for platter in _platters:
		platter.let_go()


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
			_platters[i].let_go()
			read_stick(i, push, beat, delta)
		else:
			var stick := Vector2(Input.get_joy_axis(pads[0], PADS[i].x), -Input.get_joy_axis(pads[0], PADS[i].y))
			if board:
				var low := Input.is_joy_button_pressed(pads[0], PADS[i].down)
				var high := Input.is_joy_button_pressed(pads[0], PADS[i].up)
				read_board(i, stick, int(high) - int(low), beat)
			else:
				read_stick(i, stick, beat, delta)
		deck.struck = _presses[i].has("strike")
		_presses[i].clear()


## A gamepad's stick, y up.
func read_stick(i: int, stick: Vector2, beat: float, delta: float) -> void:
	var push := shape(stick, Vector2(_turns[i].way * upward(i), _widenings[i].way))
	var speed := Vector2(push.x * upward(i) * STICK_TURN * _chart.segments, push.y * STICK_WIDEN)
	if absf(_goal(i, "wheel", beat) - decks[i].low()) * _chart.segments < 1.5:
		speed.x *= NEAR_SPEED
	_ports[i].turn(_turns[i].steps(speed.x, delta))
	_ports[i].resize(_ports[i].size + _widenings[i].steps(speed.y, delta))
	decks[i].show(_ports[i])


## The board's turntable and slider as a stick, y up, and its knob as -1, 0 or 1.
func read_board(i: int, stick: Vector2, knob: int, beat: float) -> void:
	var port := _ports[i]
	var turn := _platters[i].steps(stick.x) * int(upward(i))
	if turn or beat >= 0.0:
		_waiting[i] = -1
	port.turn(turn)
	var sizes := Segments.widest(_chart.segments)
	var share := clampf(inverse_lerp(BOARD_END, 1.0 - BOARD_END, stick.y * 0.5 + 0.5), 0.0, 1.0)
	var size := share * sizes + 0.5 # whole in the middle of a step
	if absf(size - port.size) > BOARD_LEAVE:
		port.resize(roundi(size))
	if _waiting[i] >= 0:
		port.low = mini(_waiting[i], port.count - port.size)
	decks[i].knob = 1 + knob
	decks[i].show(port)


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
