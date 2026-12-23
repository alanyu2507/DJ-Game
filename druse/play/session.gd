class_name Session
extends RefCounted
## Rules and scoring for one play-through. Knows nothing about sound or drawing.

signal struck(deck: int, hit: bool)
signal lined(deck: int, caught: bool)

const STRIKE_WINDOW := 0.42
const STRIKE_CLEAN := 0.2
## A port this close to its block is eased onto it, so a thumb needn't be exact. Only
## while the block is steady: during a move it would carry the port along by itself.
const MAGNET_REACH := 0.1
const MAGNET_PULL := 3.0
## [overlap of port and block needed, credit]
const GRADES := [[0.78, 1.0], [0.5, 0.7], [0.25, 0.3]]
## A mark at least this good keeps the run going.
const KEEPS_RUN := 0.55
const STRIKE_WEIGHT := 2.0

enum Line { WAITING, CAUGHT, MISSED }

var chart: Chart
var controls: Controls
var beat := 0.0
## Decks the player leaves to the game are drawn and heard, but not scored.
var scored := [true, true]
## Per deck: beat of a line -> Line
var lines: Array[Dictionary] = [{}, {}]
## Strike -> Line
var strikes := {}
var run := 0.0
var best_run := 0.0

var _sum := 0.0
var _count := 0.0
var _marked_until := 0.0
var _auto: AutoControls


func _init(new_chart: Chart, new_controls: Controls, both_decks := true) -> void:
	chart = new_chart
	controls = new_controls
	controls.reset(chart)
	beat = -chart.lead_in
	scored[1] = both_decks
	if not both_decks:
		_auto = AutoControls.new(chart)


## Starts later in the song, as if everything before had been played.
func skip_to(new_beat: float) -> void:
	for strike in chart.strikes:
		if strike.beat < new_beat:
			strikes[strike] = Line.CAUGHT
	beat = new_beat
	_marked_until = floorf(maxf(beat, 0.0) * 2.0)


func update(new_beat: float, delta: float) -> void:
	var before := beat
	beat = maxf(new_beat, beat)
	controls.poll(beat, delta)
	if _auto:
		_auto.poll(beat, delta)
		controls.decks[1] = _auto.decks[1]
	for deck in 2:
		_pull(deck, delta)
		_judge_lines(deck, before)
		_judge_strikes(deck)
	if beat >= 0.0:
		_judge_ports()


func _pull(deck: int, delta: float) -> void:
	if chart.in_gap(deck, beat):
		return
	var hand := controls.decks[deck]
	for control in ["wheel", "slider"]:
		var error: float = chart.target(deck, control, beat) - hand.get(control)
		if absf(error) < MAGNET_REACH:
			hand.set(control, hand.get(control) + error * (1.0 - exp(-MAGNET_PULL * delta)))


## A little after each line's beat, so turning the knob right on it still counts.
func _judge_lines(deck: int, before: float) -> void:
	const LATE := 0.1
	for at in chart.lines(deck, before - LATE, beat - LATE):
		var good := controls.decks[deck].knob == chart.knob_at(deck, at)
		lines[deck][at] = Line.CAUGHT if good else Line.MISSED
		lined.emit(deck, good)
		if scored[deck]:
			_mark(1.0 if good else 0.0)


func _judge_strikes(deck: int) -> void:
	var press := controls.decks[deck].struck
	for strike in chart.strikes:
		if strike.deck != deck or strikes.has(strike):
			continue
		var off := beat - strike.beat
		if off < -STRIKE_WINDOW:
			break
		if off > STRIKE_WINDOW:
			strikes[strike] = Line.MISSED
			if scored[deck]:
				_mark(0.0, STRIKE_WEIGHT)
		elif press:
			press = false
			strikes[strike] = Line.CAUGHT
			if scored[deck]:
				_mark(1.0 if absf(off) < STRIKE_CLEAN else 0.6, STRIKE_WEIGHT)
			struck.emit(deck, true)
	if press:
		struck.emit(deck, false)


## Twice a beat, how well each port sits on its block. Gaps are free time.
func _judge_ports() -> void:
	var half := floorf(beat * 2.0)
	if half < _marked_until:
		return
	_marked_until = half + 1.0
	for deck in 2:
		if not scored[deck] or chart.in_gap(deck, beat):
			continue
		var match_ := overlap(deck)
		if match_ < 0.0:
			continue
		var credit := 0.0
		for grade in GRADES:
			if match_ > grade[0]:
				credit = grade[1]
				break
		_mark(credit)


## Shared part of port and block, 0..1, or -1 when both are closed.
func overlap(deck: int) -> float:
	var want := chart.opening(deck, beat)
	var hand := controls.decks[deck]
	var have := Chart.span(hand.wheel, hand.slider)
	if want.y - want.x < 0.03 and hand.slider < 0.08:
		return -1.0
	var both := maxf(0.0, minf(want.y, have.y) - maxf(want.x, have.x))
	var either := maxf(want.y, have.y) - minf(want.x, have.x)
	return 1.0 if either < 0.01 else both / either


## How far the player's port is open onto one stem, 0..1. This is its volume.
func stem_open(deck: int, stem: int) -> float:
	var hand := controls.decks[deck]
	var port := Chart.span(hand.wheel, hand.slider)
	return clampf((minf(port.y, (stem + 1) * 0.25) - maxf(port.x, stem * 0.25)) * 4.0, 0.0, 1.0)


func _mark(credit: float, weight := 1.0) -> void:
	_sum += credit * weight
	_count += weight
	if credit >= KEEPS_RUN:
		run += 0.5 * weight
		best_run = maxf(best_run, run)
	else:
		run = 0.0


## 0..1, and 1 before anything was scored.
func purity() -> float:
	return _sum / _count if _count > 0.0 else 1.0
