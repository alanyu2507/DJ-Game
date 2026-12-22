extends Node2D
## Connects the level, controls, rules, audio and view.

const LEVEL := "res://levels/transition_test.json"

const PART_NAMES := {"wheel": "needle", "slider": "slider", "bumps": "bumps", "tempo": "tempo"}

enum State { READY, PLAYING, DONE }

var script_data: MixScript
var session: GameSession
var state := State.READY
var demo := false

var _mixer := DeckMixer.new()
var _view := HighwayView.new()
var _was_down := {}


func _ready() -> void:
	script_data = MixScript.load_file(LEVEL)
	add_child(_mixer)
	add_child(_view)
	_mixer.load_tracks(script_data.track_a, script_data.track_b)
	if "--demo" in OS.get_cmdline_user_args():
		start(true)


func start(as_demo: bool) -> void:
	demo = as_demo
	var controls: DjInput = AutoInput.new(script_data) if demo else GamepadInput.new()
	session = GameSession.new(script_data, controls)
	session.bump_hit.connect(func(_deck: String, _perfect: bool) -> void: _mixer.play_hit())
	_view.watch(session)
	_mixer.apply(session, 0.0)
	_mixer.play()
	state = State.PLAYING


func _process(delta: float) -> void:
	if _just_pressed("play", JOY_BUTTON_START, KEY_SPACE):
		start(false)
	elif _just_pressed("demo", JOY_BUTTON_BACK, KEY_T):
		start(true)
	if state == State.PLAYING:
		_advance(delta)
	_update_text()


func _advance(delta: float) -> void:
	if not _mixer.is_playing() or session.beat >= script_data.length_beats:
		_mixer.stop()
		state = State.DONE
		return
	# Never run backwards when the audio clock jitters.
	var beat := maxf(session.beat, script_data.seconds_to_beats(_mixer.heard_seconds()))
	if session.input is AutoInput:
		(session.input as AutoInput).beat = beat
	session.update(beat, delta)
	_mixer.apply(session, delta)


func _update_text() -> void:
	match state:
		State.READY:
			_view.headline = script_data.title
		State.PLAYING:
			_view.headline = "Listening to the target mix" if demo else "%d%%" % roundi(session.total_score() * 100)
		State.DONE:
			_view.headline = "End of the target mix" if demo else _results()
	var pads := Input.get_connected_joypads()
	var pad := "No controller found, using the keyboard" if pads.is_empty() else Input.get_joy_name(pads[0])
	_view.footer = "%s      Options / Space: play      Create / T: hear the target mix" % pad


func _results() -> String:
	var text := "Mix %d%%" % roundi(session.total_score() * 100)
	for part in GameSession.WEIGHTS:
		text += "    %s %d%%" % [PART_NAMES[part], roundi(maxf(0.0, session.part_score(part)) * 100)]
	return text


func _just_pressed(id: String, button: JoyButton, key: Key) -> bool:
	var pads := Input.get_connected_joypads()
	var down := Input.is_physical_key_pressed(key) or (not pads.is_empty() and Input.is_joy_button_pressed(pads[0], button))
	var pressed: bool = down and not _was_down.get(id, false)
	_was_down[id] = down
	return pressed
