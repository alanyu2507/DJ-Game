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

class Note:
	var beat: float
	var deck: int
	var slot: int
	var third: int
	## Beats it has to be held, 0 for a tap.
	var length: float

	func end() -> float:
		return beat + length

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


## The levels whose song is there, in the order of the menu. See LevelList for why one can be missing.
static func levels(with_missing_songs := false) -> Array[LevelList.Entry]:
	return LevelList.all(with_missing_songs).filter(func(level: LevelList.Entry) -> bool:
		return FileAccess.file_exists(FOLDER + level.id + ".json"))
