class_name RingChart
extends RefCounted
## The bars that come in at one pace of a song, and the moves that bring a hand to them.
## Song, tempo and drops are those of the Druse level of the same name. Written by
## tools/build_triad.py. Time is in beats.

const FOLDER := "res://triad/levels/"
const MUSIC := "res://play/levels/"
## Heights of a circle, from the bottom up, and the directions bars come from.
const SLOTS := 3
const THIRDS := 3
## Where each circle starts.
const START_SLOT := 1
const START_THIRD := 0
## How a circle is played: not now, by turning alone, or with turntable, slider and button.
enum Way { REST, SPIN, WHOLE }
## Beats before a stretch in which its circles can already be moved.
const HANDOVER := 4.0
## The same for the slider and the button of a circle that was only turned before. Its bars are over by then.
const HANDOVER_WHOLE := 2.0
## Seconds that a turntable gets to stop spinning before its circle can be moved.
const BRAKING := 1.0

class Note:
	var beat: float
	var deck: int
	var slot: int
	var third: int
	## Beats it has to be held, 0 for a tap.
	var length: float

	func end() -> float:
		return beat + length

## Part of a level with two circles: only the left one, only the right one, or both by turning alone.
class Stretch:
	var start: float
	var name: String

	func way(deck: int) -> Way:
		if name == "both":
			return Way.SPIN
		return Way.WHOLE if name == ["left", "right"][deck] else Way.REST

class Move:
	var deck: int
	## "turn" or "slide"
	var control: String
	var start: float
	var end: float
	var to: int

var song: Chart
## Circles in play. A single one is deck 0, and deck 1 stays empty.
var decks := 2
## Per deck, in order.
var notes: Array = [[], []]
var moves: Array[Move] = []
## In order, from the first beat on. Empty with a single circle.
var stretches: Array[Stretch] = []


static func load_level(id: String, pace: int, single := false) -> RingChart:
	var music_path := MUSIC + id + ".json"
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(music_path))
	var music = JSON.parse_string(FileAccess.get_file_as_string(MUSIC + id + ".music.json"))
	# Druse's own notes stay out; the rest of its chart says what the music does
	data.paces = [{moves = [], strikes = []}, {moves = [], strikes = []}, {moves = [], strikes = []}]
	var chart := RingChart.new()
	chart.decks = 1 if single else 2
	chart.song = Chart.from_dict(data, pace, music if music is Dictionary else {})
	var rows: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FOLDER + id + ".json"))["single" if single else "paces"][pace]
	for row: Array in rows.get("stretches", []):
		var stretch := Stretch.new()
		stretch.start = row[0]
		stretch.name = row[1]
		chart.stretches.append(stretch)
	for row: Array in rows.notes:
		var note := Note.new()
		note.beat = row[0]
		note.deck = int(row[1])
		note.slot = int(row[2])
		note.third = int(row[3])
		note.length = row[4]
		chart.notes[note.deck].append(note)
	for row: Array in rows.moves:
		var move := Move.new()
		move.deck = int(row[0])
		move.control = row[1]
		move.start = row[2]
		move.end = row[3]
		move.to = int(row[4])
		chart.moves.append(move)
	return chart


## The number of the stretch a beat is in; the first one also covers the lead-in. -1 without any.
func stretch_at(beat: float) -> int:
	var found := mini(stretches.size() - 1, 0)
	while found + 1 < stretches.size() and stretches[found + 1].start <= beat:
		found += 1
	return found


## How a circle is played on a beat.
func way(deck: int, beat: float) -> Way:
	return Way.WHOLE if stretches.is_empty() else stretches[stretch_at(beat)].way(deck)


## Whether the board spins a circle's turntable on a beat: only while the circle rests. One that is
## played stands still, so every movement is the hand's, and it has stopped before its circle wakes up.
func spins(deck: int, beat: float) -> bool:
	return way(deck, beat) == Way.REST and way(deck, beat + HANDOVER) == Way.REST \
			and way(deck, beat + HANDOVER + BRAKING * song.bpm / 60.0) == Way.REST


## Whether a circle's last bar before the next stretch can't be caught any more.
func _is_over(deck: int, beat: float) -> bool:
	var next := stretches[stretch_at(beat) + 1].start
	var caught := beat - Session.STRIKE_WINDOW * song.bpm / 60.0
	for note: Note in notes[deck]:
		if note.beat < next and note.end() >= caught:
			return false
	return true


## How a circle listens to the hands. Shortly before a stretch its circles wake up,
## and before one that is only turned they leave their sliders.
func listens(deck: int, beat: float) -> Way:
	var now := way(deck, beat)
	if now == Way.REST:
		return way(deck, beat + HANDOVER)
	if now == Way.WHOLE and way(deck, beat + HANDOVER) == Way.SPIN and _is_over(deck, beat):
		return Way.SPIN # its slider and button are done, so it goes to the middle at once
	return Way.WHOLE if way(deck, beat + HANDOVER_WHOLE) == Way.WHOLE else now


## The levels whose song is there, in the order of the menu. See LevelList for why one can be missing.
static func levels(with_missing_songs := false) -> Array[LevelList.Entry]:
	return LevelList.all(with_missing_songs).filter(func(level: LevelList.Entry) -> bool:
		return FileAccess.file_exists(FOLDER + level.id + ".json"))
