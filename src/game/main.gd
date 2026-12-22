extends Node2D
## Transition test: scrolling automation lanes, live mix and scoring.

const LEVEL := "res://levels/transition_test.json"
const LANE_INFO := {
	"crossfader": {"name": "CROSSFADER", "hint": "Left stick  (A / D)", "color": Color("4cc9f0")},
	"bass_a": {"name": "BASS A", "hint": "L1  (Q)", "color": Color("f72585")},
	"bass_b": {"name": "BASS B", "hint": "R1  (E)", "color": Color("ffb703")},
	"filter": {"name": "FILTER", "hint": "Right stick up  (W)", "color": Color("80ed99")},
}
const LANE_TOP := 130.0
const LANE_HEIGHT := 112.0
const LANE_GAP := 18.0
const NOW_X := 420.0
const RIGHT_X := 1250.0
const PIXELS_PER_BEAT := 42.0

enum State { READY, PLAYING, DONE }

var script_data: MixScript
var mixer: DeckMixer
var scorer: MoveScorer
var controls: DjInput
var state := State.READY
var beat := 0.0
var demo := false

var _trails := {}
var _start_down := true
var _demo_down := true


func _ready() -> void:
	script_data = MixScript.load_file(LEVEL)
	mixer = DeckMixer.new()
	add_child(mixer)
	mixer.load_tracks(script_data.track_a, script_data.track_b)
	if "--demo" in OS.get_cmdline_user_args():
		start(true)


func start(as_demo: bool) -> void:
	demo = as_demo
	controls = ScriptInput.new(script_data) if demo else GamepadInput.new()
	controls.reset(script_data.value_at("crossfader", 0), script_data.value_at("bass_a", 0),
			script_data.value_at("bass_b", 0))
	scorer = MoveScorer.new(script_data)
	_trails.clear()
	for lane in MixScript.LANES:
		_trails[lane] = PackedVector2Array()
	beat = 0.0
	mixer.apply(controls)
	mixer.play()
	state = State.PLAYING


func _process(delta: float) -> void:
	var start_down := _is_down(JOY_BUTTON_A, KEY_SPACE)
	var demo_down := _is_down(JOY_BUTTON_Y, KEY_T)
	if start_down and not _start_down:
		start(false)
	elif demo_down and not _demo_down:
		start(true)
	_start_down = start_down
	_demo_down = demo_down

	if state == State.PLAYING:
		if not mixer.is_playing() or beat >= script_data.length_beats:
			mixer.stop()
			state = State.DONE
		else:
			# Never run backwards when the audio clock jitters.
			beat = maxf(beat, script_data.seconds_to_beats(mixer.heard_seconds()))
			if controls is ScriptInput:
				(controls as ScriptInput).beat = beat
			controls.poll(delta)
			mixer.apply(controls)
			scorer.update(beat, delta, controls)
			for lane in MixScript.LANES:
				_trails[lane].append(Vector2(beat, controls.get_value(lane)))
	queue_redraw()


func _is_down(button: JoyButton, key: Key) -> bool:
	if Input.is_physical_key_pressed(key):
		return true
	var pads := Input.get_connected_joypads()
	return not pads.is_empty() and Input.is_joy_button_pressed(pads[0], button)


func _draw() -> void:
	var font := ThemeDB.fallback_font
	draw_rect(Rect2(0, 0, 1280, 720), Color("0b0d17"))
	_text(font, Vector2(30, 48), script_data.title, 26, Color.WHITE)
	var bar := int(beat / 4.0) + 1
	_text(font, Vector2(30, 82), "%d BPM   bar %d   beat %d%s" % [script_data.bpm, bar, int(beat) % 4 + 1,
			"   LISTENING TO THE TARGET MIX" if demo and state == State.PLAYING else ""], 18, Color("9aa3b5"))
	for i in MixScript.LANES.size():
		_draw_lane(font, MixScript.LANES[i], LANE_TOP + i * (LANE_HEIGHT + LANE_GAP))
	draw_line(Vector2(NOW_X, LANE_TOP - 12), Vector2(NOW_X, LANE_TOP + 4 * LANE_HEIGHT + 3 * LANE_GAP + 12), Color.WHITE, 2)
	_draw_footer(font)


func _draw_lane(font: Font, lane: String, top: float) -> void:
	var info: Dictionary = LANE_INFO[lane]
	var color: Color = info["color"]
	draw_rect(Rect2(NOW_X - 170, top, RIGHT_X - NOW_X + 170, LANE_HEIGHT), Color("151929"))
	_text(font, Vector2(30, top + 42), info["name"], 20, color)
	_text(font, Vector2(30, top + 68), info["hint"], 15, Color("9aa3b5"))
	var first := beat - 170.0 / PIXELS_PER_BEAT
	var last := beat + (RIGHT_X - NOW_X) / PIXELS_PER_BEAT
	for b in range(maxi(0, ceili(first)), floori(last) + 1):
		var x := _beat_x(b)
		var strength := 0.35 if b % 16 == 0 else (0.18 if b % 4 == 0 else 0.06)
		draw_line(Vector2(x, top), Vector2(x, top + LANE_HEIGHT), Color(1, 1, 1, strength), 1)
	for i in script_data.moves.size():
		var move: Dictionary = script_data.moves[i]
		if move["lane"] != lane or move["end"] < first or move["start"] > last:
			continue
		var x0 := maxf(_beat_x(move["start"]), NOW_X - 170)
		var x1 := minf(_beat_x(move["end"]), RIGHT_X)
		draw_rect(Rect2(x0, top, x1 - x0, LANE_HEIGHT), Color(color, 0.14))
		_text(font, Vector2(x0 + 6, top + 18), move["label"], 14, Color(color, 0.95))
	var target := PackedVector2Array()
	var b := maxf(0.0, first)
	while b <= last:
		target.append(Vector2(_beat_x(b), _value_y(script_data.value_at(lane, b), top)))
		b += 0.125
	if target.size() > 1:
		draw_polyline(target, Color(color, 0.75), 4, true)
	if not _trails.has(lane):
		return
	var trail := PackedVector2Array()
	var points: PackedVector2Array = _trails[lane]
	for i in range(points.size() - 1, -1, -1):
		if points[i].x < first:
			break
		trail.append(Vector2(_beat_x(points[i].x), _value_y(points[i].y, top)))
	if trail.size() > 1:
		draw_polyline(trail, Color.WHITE, 2, true)
	draw_circle(Vector2(NOW_X, _value_y(controls.get_value(lane), top)), 9, Color.WHITE)


func _draw_footer(font: Font) -> void:
	var pads := Input.get_connected_joypads()
	var pad_name := "No controller found, use the keyboard" if pads.is_empty() else Input.get_joy_name(pads[0])
	_text(font, Vector2(30, 700), pad_name, 14, Color("9aa3b5"))
	if state != State.PLAYING:
		_text(font, Vector2(420, 700), "Cross / Space: play      Triangle / T: hear the target mix", 18, Color.WHITE)
	if scorer == null:
		return
	var x := 640.0
	if state == State.DONE and not demo:
		_text(font, Vector2(x, 48), "Mix score: %d%%" % roundi(scorer.total_score() * 100), 26, Color.WHITE)
	var parts: Array[String] = []
	for i in script_data.moves.size():
		if scorer.move_score(i) >= 0.0 and beat > script_data.moves[i]["end"]:
			parts.append("%s %d%%" % [script_data.moves[i]["label"], roundi(scorer.move_score(i) * 100)])
	_text(font, Vector2(x, 82), "   ".join(parts), 13, Color("9aa3b5"))


func _text(font: Font, at: Vector2, text: String, size: int, color: Color) -> void:
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


func _beat_x(at_beat: float) -> float:
	return NOW_X + (at_beat - beat) * PIXELS_PER_BEAT


func _value_y(value: float, top: float) -> float:
	return top + LANE_HEIGHT - 10 - value * (LANE_HEIGHT - 34)
