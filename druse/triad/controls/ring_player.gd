class_name RingPlayer
extends RingControls
## A gamepad, the DJ board and the keyboard:
##   Stick left/right   turns the bar by a third, right is clockwise
##   Stick up/down      moves the circle up or down
##   Stick press        catches a bar; on a gamepad also L1 and R1
##
## The board shows up as a DualSense. Left/right is the angle a hand has turned the turntable, once
## through the whole range for a full turn. The platter has three zones, one for each third of the circle, and
## the board's motor clicks at the borders between them. Up/down is the slider's position.
##
## A single circle listens to both sides alike, so the hands can share the work as they like: on the
## board one turns either turntable, and the other has a slider and a button.

const PADS: Array[Dictionary] = [
	{x = JOY_AXIS_LEFT_X, y = JOY_AXIS_LEFT_Y, press = [JOY_BUTTON_LEFT_STICK, JOY_BUTTON_LEFT_SHOULDER]},
	{x = JOY_AXIS_RIGHT_X, y = JOY_AXIS_RIGHT_Y, press = [JOY_BUTTON_RIGHT_STICK, JOY_BUTTON_RIGHT_SHOULDER]},
]
const KEYS: Array[Dictionary] = [
	{turn = [KEY_A, KEY_D], slide = [KEY_S, KEY_W], press = KEY_F},
	{turn = [KEY_J, KEY_L], slide = [KEY_K, KEY_I], press = KEY_H},
]
## Steps per second while a stick stays pushed.
const TURNS := 3.2
const SLIDES := 4.0
## How far past the edge of a height the board's slider has to go to change it, in heights. The rest
## keeps a shaky reading from going back and forth.
const SLIDER_MARGIN := 0.12
## How far a slider has to move before a circle that woke up follows it, in heights.
const TAKE_UP := 0.25
## Values of _left_at: the slider places its circle, or it wasn't read since the circle woke up.
const TAKEN := -1.0
const UNTOUCHED := -2.0
## Seconds after a start or a pause until the board knows where its platters stand.
const SETTLING := 1.0


## The board's turntable. Its clicks are the borders between three zones, and the zone it stands in is
## the third that the bar covers, whatever happened before.
class Platter:
	const CIRCLE := 256
	const STEP := CIRCLE / 3.0
	## One of the readings with a click, the start of the first zone. The others are a third of a turn away.
	## The platter's zero is in the middle of that zone, and there the bar points outwards.
	const CLICK := CIRCLE - STEP / 2.0
	## How far past a click it has to be, in readings, so a shaky one right at it moves nothing.
	const MARGIN := 2.0
	const UNKNOWN := -1
	var zone := UNKNOWN

	## True if it went into another zone, or is read for the first time.
	func read(axis: float) -> bool:
		var place := fposmod(roundf((axis + 1.0) * 0.5 * (CIRCLE - 1)) - CLICK, CIRCLE)
		var now := mini(floori(place / STEP), RingChart.THIRDS - 1)
		var deep := fposmod(place, STEP)
		if now == zone or (zone != UNKNOWN and minf(deep, STEP - deep) < MARGIN):
			return false
		zone = now
		return true

	## The next reading counts as the first.
	func let_go() -> void:
		zone = UNKNOWN

## True for the DJ board, false for a gamepad whose sticks spring back.
var board := false

var _turns: Array[PlayerControls.Push] = [PlayerControls.Push.new(), PlayerControls.Push.new()]
var _slides: Array[PlayerControls.Push] = [PlayerControls.Push.new(), PlayerControls.Push.new()]
var _platters: Array[Platter] = [Platter.new(), Platter.new()]
## Presses since the last poll, so a tap between two frames is never lost.
var _presses: Array[bool] = [false, false]
## Height at which each of the board's sliders stands. The one that moved last places a single circle.
var _slots: Array[int] = [RingChart.START_SLOT, RingChart.START_SLOT]
## Where each of the board's sliders stood when its circle woke up, in heights, until it is moved.
var _left_at: Array[float] = [TAKEN, TAKEN]
## The side whose turntable turned last.
var turning := 0
var _settling := 0.0


func _init(is_board := false, is_single := false) -> void:
	board = is_board
	single = is_single


func reset(chart: Chart) -> void:
	super(chart)
	_slots = [RingChart.START_SLOT, RingChart.START_SLOT]
	_left_at = [TAKEN, TAKEN]
	turning = 0
	let_go()


## The board's slider was not listened to and may stand anywhere, so the circle stays in the middle
## until a hand moves the slider.
func wake(deck: int) -> void:
	_left_at[deck] = UNTOUCHED


## Nothing that the turntable did in the meantime counts when the circle wakes up.
func rest(deck: int) -> void:
	_platters[deck].let_go()


## The turntables may turn unseen now, as in the pause.
func let_go() -> void:
	_settling = SETTLING
	for platter in _platters:
		platter.let_go()
	_presses = [false, false]


## Feed every input event here.
func note(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	for i in 2:
		if (event is InputEventJoypadButton and _buttons(i).has(event.button_index)) \
				or (event is InputEventKey and event.physical_keycode == KEYS[i].press):
			_presses[i] = true


## The board has no shoulder buttons.
func _buttons(i: int) -> Array:
	return PADS[i].press.slice(0, 1) if board else PADS[i].press


func poll(_beat: float, delta: float) -> void:
	_settling -= delta
	var pads := Input.get_connected_joypads()
	for ring in rings:
		ring.held = false
		ring.struck = false
	for i in 2:
		var ring := rings[i]
		var keys := Vector2(_key_axis(KEYS[i].turn), _key_axis(KEYS[i].slide))
		ring.held = ring.held or Input.is_physical_key_pressed(KEYS[i].press)
		if not pads.is_empty():
			ring.held = ring.held or _buttons(i).any(func(button: JoyButton) -> bool: return Input.is_joy_button_pressed(pads[0], button))
			var stick := Vector2(Input.get_joy_axis(pads[0], PADS[i].x), -Input.get_joy_axis(pads[0], PADS[i].y))
			if board:
				read_board(i, stick)
			elif keys == Vector2.ZERO:
				keys = stick
		else:
			_platters[i].let_go()
		if not board or pads.is_empty():
			read_stick(i, keys, delta)
		ring.struck = ring.struck or _presses[i]
		_presses[i] = false
	follow()


## A gamepad's stick, y up. A push moves one step at once and more while it lasts.
func read_stick(i: int, stick: Vector2, delta: float) -> void:
	var push := PlayerControls.shape(stick, Vector2(_turns[i].way, _slides[i].way))
	_turn(i, _turns[i].steps(signf(push.x) * TURNS, delta))
	rings[i].slide(_slides[i].steps(signf(push.y) * SLIDES, delta))


## The board's turntable and slider as a stick, y up.
func read_board(i: int, stick: Vector2) -> void:
	var fresh := _platters[i].zone == Platter.UNKNOWN or _settling > 0.0
	# With a single circle the turntable that is turned decides, not the one that is only there
	if _platters[i].read(stick.x) and not (single and fresh and i != turning):
		_turn(i, wrapi(_platters[i].zone - rings[i].third, -1, RingChart.THIRDS - 1))
	var height := clampf(stick.y * 0.5 + 0.5, 0.0, 1.0) * RingChart.SLOTS
	if height < _slots[i] - SLIDER_MARGIN or height > _slots[i] + 1.0 + SLIDER_MARGIN:
		_slots[i] = clampi(floori(height), 0, RingChart.SLOTS - 1)
		if _left_at[i] == TAKEN:
			rings[i].slot = _slots[i]
	if _left_at[i] == UNTOUCHED:
		_left_at[i] = height
	elif _left_at[i] != TAKEN and absf(height - _left_at[i]) > TAKE_UP:
		_left_at[i] = TAKEN
		rings[i].slot = _slots[i]


func _turn(i: int, steps: int) -> void:
	if steps:
		rings[i].turn(steps)
		turning = i


func _key_axis(pair: Array) -> float:
	return float(Input.is_physical_key_pressed(pair[1])) - float(Input.is_physical_key_pressed(pair[0]))
