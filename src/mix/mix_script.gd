class_name MixScript
extends RefCounted
## A level: the automation of a DJ mix. The same curves draw the notes, define
## the target sound and score the player.

const LANES: Array[String] = ["crossfader", "bass_a", "bass_b", "filter"]

var title := ""
var bpm := 120.0
var length_beats := 0.0
var track_a := ""
var track_b := ""
## lane -> Array of [beat, value], sorted by beat, linear between points.
var lanes := {}
## Array of {lane, start, end, label}. Only these windows are scored.
var moves: Array = []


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
	script.lanes = data["lanes"]
	script.moves = data["moves"]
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


func seconds_to_beats(seconds: float) -> float:
	return seconds * bpm / 60.0


func beats_to_seconds(beats: float) -> float:
	return beats * 60.0 / bpm
