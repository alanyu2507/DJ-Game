class_name MixScript
extends RefCounted
## A level: the automation of a DJ mix. The same curves draw the notes, define
## the target sound and score the player.

const LANES: Array[String] = [
	"wheel_a", "slider_a", "tempo_a",
	"wheel_b", "slider_b", "tempo_b",
]
## Played by the mix itself, not by the player.
const AUTOMATION: Array[String] = ["bass_a", "filter_a", "bass_b", "filter_b"]
## A deck quieter than this has no tile to follow.
const ACTIVE_LEVEL := 0.05

var title := ""
var bpm := 120.0
var length_beats := 0.0
var track_a := ""
var track_b := ""
## lane -> Array of [beat, value], sorted by beat, linear between points.
var lanes := {}
## [beat, gap]: rest between changes on one deck from that beat on. Smaller is harder.
var gap_beats: Array = []
## deck -> Array of beats where the button is hit.
var bumps := {}


static func load_file(path: String) -> MixScript:
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary:
		push_error("Invalid mix script: %s" % path)
		return null
	return from_dict(data)


static func from_dict(data: Dictionary) -> MixScript:
	var script := MixScript.new()
	script.title = data.get("title", "")
	script.bpm = data["bpm"]
	script.length_beats = data["length_beats"]
	script.track_a = data.get("track_a", "")
	script.track_b = data.get("track_b", "")
	script.lanes = data["lanes"].merged(data["automation"])
	script.gap_beats = data["gap_beats"]
	script.bumps = data["bumps"]
	return script


func value_at(lane: String, beat: float) -> float:
	var points: Array = lanes[lane]
	if beat <= points[0][0]:
		return points[0][1]
	for i in range(1, points.size()):
		if beat < points[i][0]:
			var from: Array = points[i - 1]
			var to: Array = points[i]
			return lerpf(from[1], to[1], (beat - from[0]) / (to[0] - from[0]))
	return points[-1][1]


func is_active(deck: String, beat: float) -> bool:
	return value_at("slider_" + deck, beat) > ACTIVE_LEVEL


func gap_at(beat: float) -> float:
	var gap := 0.0
	for point in gap_beats:
		if point[0] <= beat:
			gap = point[1]
	return gap


func seconds_to_beats(seconds: float) -> float:
	return seconds * bpm / 60.0


func beats_to_seconds(beats: float) -> float:
	return beats * 60.0 / bpm
