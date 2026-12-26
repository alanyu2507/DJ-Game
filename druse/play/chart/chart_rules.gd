class_name ChartRules
extends RefCounted
## Checks a chart against the level design rules and against its own music.
##
## Two hands: at most two things may change at any moment. A strike counts only at
## its own instant, so a move may start right on it.
## One thumb: a deck's wheel and knob never move together, on a gamepad or on the board.
## Real mix: a deck never opens a whole segment onto a stem that is silent in the song.

const MAX_CHANGES := 2
const SILENT := 0.05
const _SMALL := 1e-4


static func problems(chart: Chart) -> Array[String]:
	var found: Array[String] = []
	var moments := {}
	for move in chart.moves:
		moments[move.start + 0.001] = true
	for strike in chart.strikes:
		moments[strike.beat] = true
	for beat: float in moments:
		var names := changing_at(chart, beat)
		if names.size() > MAX_CHANGES:
			found.append("bar %.2f changes %s" % [beat / Chart.BEATS_PER_BAR, ", ".join(names)])
		for deck in 2:
			if names.has("wheel %d" % deck) and names.has("knob %d" % deck):
				found.append("bar %.2f: wheel and knob of deck %d need the same thumb" % [beat / Chart.BEATS_PER_BAR, deck])
	for deck in 2:
		for control in Chart.CONTROLS:
			var own := chart.moves_of(deck, control)
			for i in range(1, own.size()):
				if own[i].start < own[i - 1].end - _SMALL:
					found.append("bar %.2f: %s %d moves before its last move ends" % [own[i].end / Chart.BEATS_PER_BAR, control, deck])
				if is_equal_approx(own[i].to, own[i].from):
					found.append("bar %.2f: %s %d moves nowhere" % [own[i].end / Chart.BEATS_PER_BAR, control, deck])
	for strike in chart.strikes:
		if chart.in_gap(strike.deck, strike.beat) or chart.target(strike.deck, "slider", strike.beat) <= Chart.CLOSED:
			found.append("beat %.2f: strike on deck %d has no block under it" % [strike.beat, strike.deck])
	found.append_array(silent_openings(chart))
	return found


## Everything the player has to change at one instant.
static func changing_at(chart: Chart, beat: float) -> Array[String]:
	var names: Array[String] = []
	for move in chart.moves:
		if beat > move.start + _SMALL and beat < move.end - _SMALL:
			names.append("%s %d" % [move.control, move.deck])
	for strike in chart.strikes:
		if absf(strike.beat - beat) < _SMALL:
			names.append("strike %d" % strike.deck)
	return names


## Bars in which a stem the chart opens is silent in the song.
static func silent_openings(chart: Chart) -> Array[String]:
	var found: Array[String] = []
	if chart.levels.is_empty():
		return found
	for deck in 2:
		for bar in int(chart.length / Chart.BEATS_PER_BAR):
			var first := bar * Chart.BEATS_PER_BAR
			var open := chart.opening(deck, first + 2.0)
			if not chart.track: # putting a mix on segments may spill a little onto a neighbor
				open = Chart.span(chart.composed(deck, "wheel", first + 2.0), chart.composed(deck, "slider", first + 2.0))
			if chart.in_gap(deck, first + 2.0):
				continue
			for stem in Chart.STEMS.size():
				if minf(open.y, (stem + 1) * 0.25) - maxf(open.x, stem * 0.25) < 0.6 / chart.segments:
					continue
				var loudest := 0.0
				for step in Chart.BEATS_PER_BAR * chart.level_rate:
					loudest = maxf(loudest, chart.level(deck, stem, first + step / float(chart.level_rate)))
				if loudest < SILENT:
					found.append("bar %d: deck %d opens %s, but the song has none there" % [bar, deck, Chart.STEMS[stem]])
	return found
