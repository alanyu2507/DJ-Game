class_name PlayLog
extends RefCounted
## Writes druse-log.txt next to the exported game: how smoothly it ran, and what the board's
## motors did and when. For finding out afterwards why a turntable stopped or the game was slow.

const FILE := "druse-log.txt"
## Seconds between two lines about the frame rate, and between two about the turntables' speeds.
const FRAMES_EVERY := 5.0
const SPEEDS_EVERY := 0.5
## Speeds are only of interest right after something happened.
const SPEEDS_FOR := 5.0
## A frame this long is a stutter. In seconds.
const STUTTER := 0.05

var _file: FileAccess
var _clock := 0.0
var _frames := 0
var _frames_since := 0.0
var _longest := 0.0
var _speeds_at := 0.0
var _speeds_until := 0.0
var _last_state := ""


## Only an exported game writes, unless tests name a place.
func _init(path := "") -> void:
	if path.is_empty() and OS.has_feature("template"):
		path = OS.get_executable_path().get_base_dir().path_join(FILE)
	if path:
		_file = FileAccess.open(path, FileAccess.WRITE)


func note(words: String) -> void:
	if _file:
		_file.store_line("%8.2f  %s" % [_clock, words])
		_file.flush()


## Call every frame with the time it took. `picture` tells about the drawing.
func follow(delta: float, turntables: Turntables, picture: Callable) -> void:
	if _file == null:
		return
	_clock += delta
	_frames += 1
	_longest = maxf(_longest, delta)
	if delta >= STUTTER:
		note("stutter: %d ms" % roundi(delta * 1000.0))
	if _clock - _frames_since >= FRAMES_EVERY:
		note("%.0f fps, longest frame %d ms, %s" % [_frames / (_clock - _frames_since), roundi(_longest * 1000.0), picture.call()])
		_frames = 0
		_longest = 0.0
		_frames_since = _clock
	var state := turntables.describe_state()
	if state != _last_state:
		_last_state = state
		note(state)
		_speeds_until = _clock + SPEEDS_FOR
	if _clock < _speeds_until and _clock - _speeds_at >= SPEEDS_EVERY:
		_speeds_at = _clock
		var speeds := turntables.describe_speeds()
		if speeds:
			note(speeds)
