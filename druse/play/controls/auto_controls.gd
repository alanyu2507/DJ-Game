class_name AutoControls
extends Controls
## Plays the chart as written, for watching, for the deck you leave to the game, and for tests.

## Beats before a line lands at which the knob is turned.
const KNOB_LEAD := 0.2

## How far the wheels are turned away from where they should be, to look at mistakes.
var off := 0.0

var _chart: Chart
var _last := -INF


func _init(chart: Chart) -> void:
	_chart = chart
	reset(chart)


func poll(beat: float, _delta: float) -> void:
	for i in 2:
		decks[i].wheel = _chart.target(i, "wheel", beat) + off
		decks[i].slider = _chart.target(i, "slider", beat)
		decks[i].knob = _chart.knob_at(i, beat + KNOB_LEAD)
		decks[i].struck = false
	for strike in _chart.strikes:
		if strike.beat > _last and strike.beat <= beat:
			decks[strike.deck].struck = true
	_last = beat
