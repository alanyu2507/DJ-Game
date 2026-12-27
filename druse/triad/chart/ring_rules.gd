class_name RingRules
extends RefCounted
## Checks that a level can be played, on a gamepad and with crossed hands on the DJ board.
##
## Every bar comes in where its circle stands by then. One thumb moves one circle, so a circle never
## turns and slides at once, nor moves while it is held. On the board one hand turns a circle and
## works the slider and the button of the other one, so those three never overlap either. A single
## circle has a hand for its turntable and one for its slider and button.
##
## In a level with two circles only those that a stretch is played with have bars. When a circle
## rests or is only turned it stands in the middle, and the hands get time to change over.

const _SMALL := 1e-3
## Seconds the fastest pace leaves for a third of a turn and for one step up or down.
const TURN_LEAST := 0.33
const SLIDE_LEAST := 0.26
## Seconds without bars before the way of playing changes.
const REST_LEAST := 1.4


static func problems(chart: RingChart) -> Array[String]:
	var found: Array[String] = []
	for deck in 2:
		var slot := RingChart.START_SLOT
		var third := RingChart.START_THIRD
		var own := chart.moves.filter(func(move: RingChart.Move) -> bool: return move.deck == deck)
		var next := 0
		var last_end := -INF
		var stretch := 0
		for note: RingChart.Note in chart.notes[deck]:
			if chart.way(deck, note.beat) == RingChart.Way.REST:
				found.append("beat %.2f: circle %d has a bar while it rests" % [note.beat, deck])
			if chart.stretch_at(note.beat) != stretch:
				stretch = chart.stretch_at(note.beat)
				slot = RingChart.START_SLOT
			while next < own.size() and own[next].end <= note.beat + _SMALL:
				var move: RingChart.Move = own[next]
				if move.start < last_end - _SMALL:
					found.append("beat %.2f: circle %d moves while it is held" % [move.start, deck])
				if move.control == "turn":
					if posmod(move.to - third, RingChart.THIRDS) == 0:
						found.append("beat %.2f: circle %d turns nowhere" % [move.start, deck])
					third = move.to
				else:
					if chart.listens(deck, move.start) != RingChart.Way.WHOLE:
						found.append("beat %.2f: circle %d can't slide now" % [move.start, deck])
					if move.to == slot:
						found.append("beat %.2f: circle %d slides nowhere" % [move.start, deck])
					slot = move.to
				next += 1
			if note.slot != slot or note.third != third:
				found.append("beat %.2f: no move brings circle %d to its bar" % [note.beat, deck])
			if note.beat < last_end + _SMALL:
				found.append("beat %.2f: two bars at once on circle %d" % [note.beat, deck])
			if note.beat < 0.0 or note.end() > chart.song.length:
				found.append("beat %.2f: outside the song" % note.beat)
			last_end = note.end()
	found.append_array(_changes(chart))
	for move in chart.moves:
		var least := TURN_LEAST if move.control == "turn" else SLIDE_LEAST
		if chart.song.seconds(move.end - move.start) < least - _SMALL:
			found.append("beat %.2f: too little time to %s circle %d" % [move.start, move.control, move.deck])
	for hand in 2:
		var busy := _work_of(chart, hand)
		for i in range(1, busy.size()):
			if busy[i].x < busy[i - 1].y - _SMALL:
				found.append("beat %.2f: the board's %s hand has two things to do" % [busy[i].x, ["left", "right"][hand]])
	for deck in 2:
		var own := chart.moves.filter(func(move: RingChart.Move) -> bool: return move.deck == deck)
		for i in range(1, own.size()):
			if own[i].start < own[i - 1].end - _SMALL:
				found.append("beat %.2f: circle %d turns and slides at once" % [own[i].start, deck])
	return found


## Bars need to end some time before a new stretch.
static func _changes(chart: RingChart) -> Array[String]:
	var found: Array[String] = []
	for i in range(1, chart.stretches.size()):
		var start := chart.stretches[i].start
		if chart.stretches[i].name == chart.stretches[i - 1].name:
			found.append("beat %.2f: nothing changes" % start)
		for deck in chart.decks:
			for note: RingChart.Note in chart.notes[deck]:
				if note.beat < start and chart.song.seconds(start - note.end()) < REST_LEAST - _SMALL:
					found.append("beat %.2f: too close to the change at %.0f" % [note.beat, start])
	return found


## What one hand does on the board, [from, to] in order: its own turntable, and the slider and
## button of the circle across from it.
static func _work_of(chart: RingChart, hand: int) -> Array[Vector2]:
	var work: Array[Vector2] = []
	for move in chart.moves:
		if (move.deck == hand) == (move.control == "turn"):
			work.append(Vector2(move.start, move.end))
	for note: RingChart.Note in chart.notes[1 - hand]:
		if chart.way(1 - hand, note.beat) == RingChart.Way.WHOLE:
			work.append(Vector2(note.beat, note.end()))
	work.sort()
	return work
