class_name Chart
extends RefCounted
## One level: a DJ mix written as moves of the wheel, slider and knob, plus strikes.
## The same moves draw the dial, mix the stems and score the player.
##
## A level can also be one finished song (`track`), which plays untouched. Both decks then
## follow stems of that song, and each pace has its own moves and strikes.
##
## Time is in beats. Wheel and slider run from 0 to 1 along the dial's rim, where each
## quarter belongs to one stem. The knob is 0, 1 or 2 (low, medium, high).

const STEMS: Array[String] = ["bass", "drums", "chords", "air"]
const STEM_NAMES: Array[String] = ["Bass", "Drums", "Chords", "Air"]
const CONTROLS: Array[String] = ["wheel", "slider", "knob"]
const BEATS_PER_BAR := 4
## How much longer or shorter a move takes at each pace: slow, club, peak.
const PACE_TIME: Array[float] = [1.25, 1.0, 0.75]
## A deck open less than this is closed.
const CLOSED := 0.04
## Beats after the last bar in which the music fades.
const OUTRO := 3.0
## Seconds a hand gets at least for each segment of a turn, which is an eighth of the turntable.
const TURN_TIME := 0.2
## Segments in one turn at most: half the turntable, as far as a hand goes without letting go.
const TURN_MOST := 4
const _SMALL := 1e-6

class Move:
	var deck: int
	var control: String
	var start: float
	var end: float
	## For the wheel the lower end of the port, for the slider its width, both on segments.
	var from: float
	var to: float
	## The lower end of the port once a wheel or slider move is over.
	var low: float
	## As written in the level: the middle of the port for the wheel. Only the music of a mix uses it.
	var composed: float
	var cue: String

class Strike:
	var deck: int
	var beat: float

## A stretch in which a deck's wheel or slider moves, so no block is drawn.
class Gap:
	var start: float
	var end: float
	var turns: bool

## Equal parts of each deck's rim, see Segments.
var segments := 8
var bpm := 120.0
var length := 0.0
## Beats of music before beat 0, for getting the hands in place.
var lead_in := 0.0
## The song's file if the level is one song, else "".
var track := ""
var stem_names := STEM_NAMES
## Bars in which the song waits: { bar, seconds }, in order.
var holds: Array = []
## Per deck: { song, artist, stems: { name: path }, start: { wheel, slider, knob } }
var decks: Array = []
## Per deck, where the port's lower end, its width and the knob start, on segments.
var starts: Array[Dictionary] = []
var moves: Array[Move] = []
var strikes: Array[Strike] = []
## Beats on which the full beat comes in.
var drops: Array[float] = []
## From and to, in beats, where the worlds show everything they have. Empty: they only know the drops.
var choruses: Array[Vector2] = []
## Measured from the songs by tools/build_level.py, per deck and stem name:
## beats on which the stem strikes something (as dictionary keys), and its loudness in
## 0..99, `level_rate` samples per beat from the lead-in on.
var hits: Array[Dictionary] = [{}, {}]
var levels: Array = []
var level_rate := 4

var _by_control: Array[Dictionary] = [{}, {}]
## Per deck, the moves that take the port's lower end somewhere else, in order of their end.
var _shifts: Array = [[], []]
var _gaps: Array = [[], []]


static func load_file(path: String, pace: int) -> Chart:
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary:
		push_error("Invalid chart: %s" % path)
		return null
	var music = JSON.parse_string(FileAccess.get_file_as_string(path.get_basename() + ".music.json"))
	return from_dict(data, pace, music if music is Dictionary else {})


static func from_dict(data: Dictionary, pace: int, music := {}) -> Chart:
	var chart := Chart.new()
	chart.bpm = data.bpm
	chart.length = data.bars * BEATS_PER_BAR
	chart.lead_in = data.get("lead_in", 0.0)
	chart.decks = data.decks
	chart.track = data.get("track", "")
	chart.holds = data.get("holds", [])
	if data.has("stem_names"):
		chart.stem_names = Array(data.stem_names, TYPE_STRING, "", null)
	chart.drops.assign(data.get("drops", []))
	chart.drops.sort()
	for part: Array in data.get("choruses", []):
		chart.choruses.append(Vector2(part[0], part[1]))
	chart.levels = music.get("levels", [])
	chart.level_rate = int(music.get("level_rate", 4))
	for deck in music.get("hits", []).size():
		for stem: String in STEMS:
			var beats := {}
			for beat: float in music.hits[deck][stem]:
				beats[beat] = true
			chart.hits[deck][stem] = beats
	if chart.track and chart.levels.size() == 1: # both decks follow the same song
		chart.levels.append(chart.levels[0])
		chart.hits[1] = chart.hits[0]
	chart.segments = Segments.COUNTS[pace]
	var own: Dictionary = data.paces[pace] if data.has("paces") else data
	var stretch := 1.0 if data.has("paces") else PACE_TIME[pace]
	for row in own.moves:
		if row.get("pace", 0) > pace:
			continue
		var move := Move.new()
		move.deck = int(row.deck)
		move.control = row.control
		move.end = row.bar * BEATS_PER_BAR
		move.start = move.end - row.takes * stretch * BEATS_PER_BAR
		move.to = row.to
		move.composed = row.to
		move.cue = row.cue
		chart.moves.append(move)
	for row in own.strikes:
		if row.get("pace", 0) > pace:
			continue
		var strike := Strike.new()
		strike.deck = int(row.deck)
		strike.beat = row.beat
		chart.strikes.append(strike)
	chart._put_on_segments()
	chart._index()
	return chart


## Puts the ports on segments, with the same rules as in the player's hands. A song's level is
## written for them. A mix is composed freely, so there each turn goes at least one segment the
## way it was meant to. A move that has no room left is dropped.
func _put_on_segments() -> void:
	# A width that is there first decides how far a turn can go
	moves.sort_custom(func(a: Move, b: Move) -> bool: return a.end < b.end or (a.end == b.end and a.control < b.control))
	var stuck: Array[Move] = []
	for deck in 2:
		var start: Dictionary = decks[deck].start
		var own := moves.filter(func(move: Move) -> bool: return move.deck == deck)
		var open: bool = start.slider > CLOSED
		var size := Segments.size_of(start.slider if open else _next_width(own, 0), segments)
		var port := Segments.Port.new(segments, Segments.low_of(start.wheel, size, segments), size if open else 1)
		var knob := int(start.knob)
		starts.append({wheel = port.low / float(segments), slider = port.size / float(segments) if open else 0.0, knob = knob})
		var composed: float = start.wheel
		for i in own.size():
			var move: Move = own[i]
			if move.control == "knob":
				move.from = knob
				knob = int(move.to)
				continue
			var before := port.low
			if move.control == "wheel":
				size = port.size if open else Segments.size_of(_next_width(own, i), segments)
				var goal := Segments.low_of(move.composed, size, segments)
				if not track:
					goal = _reachable(before, goal, signf(move.composed - composed), move)
				port.turn(goal - before)
				composed = move.composed
				move.from = before / float(segments)
				move.to = port.low / float(segments)
			else:
				move.from = port.size / float(segments) if open else 0.0
				size = Segments.size_of(move.composed, segments)
				if not track and open and size == port.size:
					size += int(signf(move.composed - move.from))
				if not open: # clearly wider than the one segment that the hand rests on
					size = maxi(size, 2)
				open = move.composed > CLOSED
				port.resize(size if open else 1)
				move.to = port.size / float(segments) if open else 0.0
			move.low = port.low / float(segments)
			if is_equal_approx(move.to, move.from):
				stuck.append(move)
			elif port.low != before:
				_shifts[deck].append(move)
	moves = moves.filter(func(move: Move) -> bool: return not stuck.has(move))


## The width with which a closed deck opens after its move i.
func _next_width(own: Array, i: int) -> float:
	for j in range(i, own.size()):
		if own[j].control == "slider" and own[j].composed > CLOSED:
			return own[j].composed
	return 0.0


## Where a turn of a mix goes: the way it was meant to, and not farther than a hand can turn in its time.
func _reachable(from: int, goal: int, way: float, move: Move) -> int:
	var most := clampi(floori(seconds(move.end - move.start) / TURN_TIME), 1, TURN_MOST)
	if (goal - from) * way <= 0.0:
		return from + int(way)
	return from + clampi(goal - from, -most, most)


func _index() -> void:
	moves.sort_custom(func(a: Move, b: Move) -> bool: return a.start < b.start)
	strikes.sort_custom(func(a: Strike, b: Strike) -> bool: return a.beat < b.beat)
	for deck in 2:
		for control in CONTROLS:
			_by_control[deck][control] = moves.filter(func(m: Move) -> bool: return m.deck == deck and m.control == control)
		var gaps := []
		for move: Move in moves:
			if move.deck != deck or move.control == "knob":
				continue
			var last: Gap = gaps.back() if not gaps.is_empty() else null
			if last and move.start < last.end - _SMALL:
				last.end = maxf(last.end, move.end)
				last.turns = last.turns or move.control == "wheel"
				continue
			var gap := Gap.new()
			gap.start = move.start
			gap.end = move.end
			gap.turns = move.control == "wheel"
			gaps.append(gap)
		_gaps[deck] = gaps


func moves_of(deck: int, control: String) -> Array:
	return _by_control[deck][control]


## Where the wheel or slider should be: the port's lower end, or its width. Moves ease in and out.
func target(deck: int, control: String, beat: float) -> float:
	var value: float = starts[deck][control]
	var by_wheel := control == "wheel"
	for move: Move in _shifts[deck] if by_wheel else _by_control[deck][control]:
		var to := move.low if by_wheel else move.to
		if beat >= move.end:
			value = to
			continue
		if beat > move.start:
			value = lerpf(value, to, smoothstep(move.start, move.end, beat))
		break
	return value


## The same as the mix was composed, before it was put on segments: the port's middle, or its width.
func composed(deck: int, control: String, beat: float) -> float:
	var value: float = decks[deck].start[control]
	for move: Move in _by_control[deck][control]:
		if beat >= move.end:
			value = move.composed
			continue
		if beat > move.start:
			value = lerpf(value, move.composed, smoothstep(move.start, move.end, beat))
		break
	return value


## The part of the rim the deck should be open on, as [from, to].
func opening(deck: int, beat: float) -> Vector2:
	var low := target(deck, "wheel", beat)
	return Vector2(low, minf(low + target(deck, "slider", beat), 1.0))


## Nothing of the deck should be heard, so its hand may rest.
func closed(deck: int, beat: float) -> bool:
	return target(deck, "slider", beat) <= CLOSED


static func span(wheel: float, slider: float) -> Vector2:
	return Vector2(clampf(wheel - slider * 0.5, 0.0, 1.0), clampf(wheel + slider * 0.5, 0.0, 1.0))


## Knob position needed by the line that lands at this beat.
func knob_at(deck: int, beat: float) -> int:
	var value: int = int(starts[deck].knob)
	for move: Move in _by_control[deck].knob:
		if move.end <= beat + _SMALL:
			value = int(move.to)
	return value


## The stem that sets the rhythm of a deck's falling lines: the one that is most open, the
## drums first. "" when the deck is closed.
func leading_stem(deck: int, beat: float) -> String:
	var open := opening(deck, beat)
	var best := ""
	var most := CLOSED
	for i: int in [1, 2, 3, 0]:
		var part := minf(open.y, (i + 1) * 0.25) - maxf(open.x, i * 0.25)
		if part > most + 0.001:
			most = part
			best = STEMS[i]
	return best


## Beats in [from, to) on which a line lands: the hits you can hear on the deck, except
## while its knob has to turn.
func lines(deck: int, from: float, to: float) -> Array[float]:
	var found: Array[float] = []
	for half in range(maxi(ceili(from * 2.0), 0), ceili(minf(to, length) * 2.0)):
		var beat := half * 0.5
		var stem := leading_stem(deck, beat)
		if stem and (hits[deck].get(stem, {}).has(beat) or _knob_lands(deck, beat)) and not _knob_turning(deck, beat):
			found.append(beat)
	return found


## A new width always shows, even if the song has nothing on that beat.
func _knob_lands(deck: int, beat: float) -> bool:
	return track and _by_control[deck].knob.any(func(move: Move) -> bool: return absf(move.end - beat) < 0.01)


func _knob_turning(deck: int, beat: float) -> bool:
	for move: Move in _by_control[deck].knob:
		if beat > move.start - 0.01 and beat < move.end - 0.01:
			return true
	return false


func gaps(deck: int) -> Array:
	return _gaps[deck]


func in_gap(deck: int, beat: float) -> bool:
	for gap: Gap in _gaps[deck]:
		if beat > gap.start + _SMALL and beat < gap.end - _SMALL:
			return true
	return false


## Loudness of one stem of the song itself, whether or not the player lets it through.
func level(deck: int, stem: int, beat: float) -> float:
	if levels.is_empty():
		return 0.0
	var line: Array = levels[deck][STEMS[stem]]
	var at := clampf((beat + lead_in) * level_rate, 0.0, line.size() - 1.001)
	return lerpf(line[int(at)], line[int(at) + 1], at - floorf(at)) / 99.0


func to_beats(at: float) -> float:
	var beat := at * bpm / 60.0 - lead_in
	for hold in holds: # sorted; that bar simply lasts longer
		var first: float = hold.bar * BEATS_PER_BAR
		if beat <= first:
			break
		var longer := BEATS_PER_BAR + float(hold.seconds) * bpm / 60.0
		beat = minf(beat, first + (beat - first) * BEATS_PER_BAR / longer) if beat < first + longer else beat - longer + BEATS_PER_BAR
	return beat


func to_seconds(beat: float) -> float:
	var at := (beat + lead_in) * 60.0 / bpm
	for hold in holds:
		at += float(hold.seconds) * clampf(beat / BEATS_PER_BAR - hold.bar, 0.0, 1.0)
	return at


## Length of a number of beats.
func seconds(beats: float) -> float:
	return beats * 60.0 / bpm
