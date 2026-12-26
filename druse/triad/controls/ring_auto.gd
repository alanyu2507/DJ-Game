class_name RingAuto
extends RingControls
## Plays a level as it was written, for watching and for tests.

## Thirds the circles are turned too far, to look at mistakes.
var off := 0

var _level: RingChart
var _move := 0
var _next: Array[int] = [0, 0]


func _init(level: RingChart) -> void:
	_level = level
	single = level.decks == 1


func reset(chart: Chart) -> void:
	super(chart)
	_move = 0
	_next = [0, 0]
	for deck in _level.decks:
		rings[deck].turn(off)


func poll(beat: float, _delta: float) -> void:
	while _move < _level.moves.size():
		var move := _level.moves[_move]
		if beat < lerpf(move.start, move.end, 0.6):
			break
		var ring := rings[move.deck]
		if move.control == "slide":
			ring.slide(move.to - ring.slot)
		else:
			ring.turn(1 if posmod(move.to + off - ring.third, RingChart.THIRDS) == 1 else -1)
		_move += 1
	for i in _level.decks:
		rings[i].struck = false
		var own: Array = _level.notes[i]
		while _next[i] < own.size() and own[_next[i]].beat <= beat:
			rings[i].struck = true
			_next[i] += 1
		rings[i].held = _next[i] > 0 and beat < own[_next[i] - 1].end()
	follow()
