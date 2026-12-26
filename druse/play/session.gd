class_name Session
extends RefCounted
## Rules and scoring for one play-through. Knows nothing about sound or drawing.

signal struck(deck: int, hit: bool)
signal lined(deck: int, caught: bool)
## A move ended and the player was there in time.
signal arrived(deck: int, control: String)
## A move ended and the player did not get there.
signal strayed(deck: int, control: String)

## Seconds a press may be off the beat, and how close counts as clean.
const STRIKE_WINDOW := 0.17
const STRIKE_CLEAN := 0.07
## Seconds after the end of a move in which arriving still counts as on time.
const ARRIVAL_WINDOW := 0.15
## [overlap of port and block needed, credit]
const GRADES := [[0.78, 1.0], [0.5, 0.7], [0.25, 0.3]]
## A mark at least this good keeps the run going.
const KEEPS_RUN := 0.55
const STRIKE_WEIGHT := 2.0
## Falling lines and staying on a block count less than what the player does on the beat.
const STEADY_WEIGHT := 0.3
## What arriving is worth.
const ARRIVAL_WEIGHT := {wheel = 3.0, slider = 3.0, knob = 1.5}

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
## The chart played as written. The music follows this, never the player.
var written: AutoControls
## Was the last press that hit something a clean one?
var clean := false
## Seconds each hit was early (negative) or late.
var offsets := PackedFloat32Array()
var run := 0.0
var best_run := 0.0

var _sum := 0.0
var _count := 0.0
var _marked_until := 0.0
var _auto: AutoControls
var _arrivals: Array[Chart.Move] = []


func _init(new_chart: Chart, new_controls: Controls, both_decks := true) -> void:
	chart = new_chart
	controls = new_controls
	controls.reset(chart)
	beat = -chart.lead_in
	written = AutoControls.new(chart, true)
	for move in chart.moves:
		_arrivals.append(move)
	_arrivals.sort_custom(func(a: Chart.Move, b: Chart.Move) -> bool: return a.end < b.end)
	scored[1] = both_decks
	if not both_decks:
		_auto = AutoControls.new(chart)


## Starts later in the song, as if everything before had been played.
func skip_to(new_beat: float) -> void:
	for strike in chart.strikes:
		if strike.beat < new_beat:
			strikes[strike] = Line.CAUGHT
	_arrivals = _arrivals.filter(func(move: Chart.Move) -> bool: return move.end >= new_beat)
	beat = new_beat
	_marked_until = floorf(maxf(beat, 0.0) * 2.0)


func update(new_beat: float, delta: float) -> void:
	var before := beat
	beat = maxf(new_beat, beat)
	controls.poll(beat, delta)
	written.poll(beat, delta)
	if _auto:
		_auto.poll(beat, delta)
		controls.decks[1] = _auto.decks[1]
	for deck in 2:
		_judge_lines(deck, before)
		_judge_strikes(deck)
	_judge_arrivals()
	if beat >= 0.0:
		_judge_ports()


## Being in place when a move ends is heard on that very beat.
func _judge_arrivals() -> void:
	var waiting: Array[Chart.Move] = []
	while not _arrivals.is_empty() and _arrivals[0].end <= beat:
		var move: Chart.Move = _arrivals.pop_front()
		var there := _is_there(move)
		if there:
			_judge_move(move, true)
		elif chart.seconds(beat - move.end) < ARRIVAL_WINDOW:
			waiting.append(move)
		else:
			_judge_move(move, false)
	_arrivals = waiting + _arrivals


## On exactly the right segment, or as wide as asked. A closed deck asks for the smallest width.
func _is_there(move: Chart.Move) -> bool:
	var hand := controls.decks[move.deck]
	if move.control == "knob":
		return hand.knob == int(move.to)
	var goal := maxf(move.to, Segments.width(0, chart.segments)) if move.control == "slider" else move.to
	return absf(hand.get(move.control) - goal) < 0.01


func _judge_move(move: Chart.Move, there: bool) -> void:
	if not scored[move.deck]:
		return
	_mark(1.0 if there else 0.0, ARRIVAL_WEIGHT[move.control])
	(arrived if there else strayed).emit(move.deck, move.control)


## A little after each line's beat, so turning the knob right on it still counts.
func _judge_lines(deck: int, before: float) -> void:
	const LATE := 0.1
	for at in chart.lines(deck, before - LATE, beat - LATE):
		var good := controls.decks[deck].knob == chart.knob_at(deck, at)
		lines[deck][at] = Line.CAUGHT if good else Line.MISSED
		lined.emit(deck, good)
		if scored[deck]:
			_mark(1.0 if good else 0.0, STEADY_WEIGHT)


func _judge_strikes(deck: int) -> void:
	var press := controls.decks[deck].struck
	for strike in chart.strikes:
		if strike.deck != deck or strikes.has(strike):
			continue
		var off := chart.seconds(beat - strike.beat)
		if off < -STRIKE_WINDOW:
			break
		if off > STRIKE_WINDOW:
			strikes[strike] = Line.MISSED
			if scored[deck]:
				_mark(0.0, STRIKE_WEIGHT)
		elif press:
			press = false
			strikes[strike] = Line.CAUGHT
			clean = absf(off) < STRIKE_CLEAN
			if scored[deck]:
				offsets.append(off)
				_mark(1.0 if clean else 0.6, STRIKE_WEIGHT)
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
		_mark(credit, STEADY_WEIGHT)


## Shared part of port and block, 0..1, or -1 when both are closed.
func overlap(deck: int) -> float:
	var want := chart.opening(deck, beat)
	var hand := controls.decks[deck]
	var have := Chart.span(hand.wheel, hand.slider)
	if _rests(deck):
		return -1.0
	var both := maxf(0.0, minf(want.y, have.y) - maxf(want.x, have.x))
	var either := maxf(want.y, have.y) - minf(want.x, have.x)
	return 1.0 if either < 0.01 else both / either


## The deck should be closed and its hand is as far down as it goes.
func _rests(deck: int) -> bool:
	return chart.closed(deck, beat) and controls.decks[deck].slider < Segments.width(0, chart.segments) + 0.01


## How far the player's port is open onto one stem, 0..1. The lights follow it. One segment
## is enough to open a stem fully, so narrow ports at a hard pace don't leave the world dark.
func stem_open(deck: int, stem: int) -> float:
	return 0.0 if _rests(deck) else port_open(controls.decks[deck], stem, 1.0 / chart.segments)


static func port_open(hand: Controls.Deck, stem: int, full := 0.25) -> float:
	var port := Chart.span(hand.wheel, hand.slider)
	return clampf((minf(port.y, (stem + 1) * 0.25) - maxf(port.x, stem * 0.25)) / full, 0.0, 1.0)


func _mark(credit: float, weight := 1.0) -> void:
	_sum += credit * weight
	_count += weight
	if credit >= KEEPS_RUN:
		run += maxf(0.5 * weight, 0.5)
		best_run = maxf(best_run, run)
	else:
		run = 0.0


## 0..1, and 1 before anything was scored.
func purity() -> float:
	return _sum / _count if _count > 0.0 else 1.0


## Average seconds the hits were early (negative) or late.
func drift() -> float:
	var sum := 0.0
	for off in offsets:
		sum += off
	return sum / maxf(offsets.size(), 1.0)
