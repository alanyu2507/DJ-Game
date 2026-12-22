extends Node3D
## Druse, one playable level: connects the chart, controls, rules, sound and scene.
##
## Tab shows the frame-rate readout. 1 to 4 fix how large the scene is drawn, 0 is automatic.
## For stills:  godot --path druse -- --shot=out.png --beat=40 [--size=1920x1080] [--menu] [--pace=1]
## For video:   godot --path druse --write-movie out.avi --fixed-fps 30 -- --watch --beat=24 --until=72

const LEVEL := "res://play/levels/dimensions_aestate.json"
## Seconds the picture takes to follow a stem getting louder / quieter.
const GLOW_RISE := 0.015
const GLOW_FALL := 0.16
## What the knob leaves of each stem, for the light only (the sound is really filtered).
const HEARD := [[1.0, 0.6, 0.35, 0.1], [1.0, 1.0, 1.0, 1.0], [0.1, 0.5, 0.8, 1.0]]

@onready var _stage: Stage = $Stage
@onready var _dial: PlayDial = $PlayDial
@onready var _ring: CrystalRing = $CrystalRing
@onready var _mixer: StemMixer = $StemMixer
@onready var _text: DialText = $Overlay/DialText
@onready var _readout: Label = $Overlay/Readout
@onready var _sharpness: Sharpness = $Sharpness

var _chart: Chart
var _session: Session
var _player: PlayerControls
var _energy := PackedFloat32Array()
var _clock := 0.0
var _until := INF


func _ready() -> void:
	_energy.resize(8)
	_stage.dial.hide()
	_text.camera = _stage.camera
	_session = null
	_load_chart()
	get_viewport().size_changed.connect(_fit)
	_fit()
	_show_menu()
	_run_arguments()


func _load_chart() -> void:
	_chart = Chart.load_file(LEVEL, _text.pace)
	_text.chart = _chart
	_mixer.load_chart(_chart)


func _fit() -> void:
	_stage.frame(false)
	_ring.arrange(_stage.camera)
	_readout.add_theme_font_size_override("font_size", int(maxf(get_viewport().get_visible_rect().size.y / 60.0, 14.0)))


func start(watch: bool, from_beat := -INF) -> void:
	_load_chart()
	_player = null if watch else PlayerControls.new()
	_session = Session.new(_chart, AutoControls.new(_chart) if watch else _player, _text.both_decks or watch)
	_session.struck.connect(_on_struck)
	_text.session = _session
	_text.watching = watch
	_text.paused = false
	_text.in_menu = false
	_dial.show_game(true)
	if from_beat > -_chart.lead_in:
		_session.update(from_beat, 0.0)
	_mixer.play(_chart.to_seconds(_session.beat))


func _show_menu() -> void:
	_mixer.stop()
	_text.in_menu = true
	_text.paused = false
	_session = null
	_player = null
	_energy.fill(0.0)
	_dial.show_game(false)


func _finish() -> void:
	var purity := roundi(_session.purity() * 100.0)
	if _text.watching:
		_text.result = ["Mixed", "That was the set as written. Your turn."]
	else:
		var verdict := "A flawless blend" if purity >= 90 else ("A clean mix" if purity >= 70 else "Rough, with a gem in it")
		_text.result = [verdict, "%d%% pure, longest clean run %d beats" % [purity, int(_session.best_run)]]
	_show_menu()


func _set_paused(paused: bool) -> void:
	_text.paused = paused
	_mixer.set_paused(paused)


func _on_struck(deck: int, hit: bool) -> void:
	_mixer.strike(deck, hit)
	if not hit:
		return
	_dial.spark(deck)
	var pads := Input.get_connected_joypads()
	if _player and not pads.is_empty():
		Input.start_joy_vibration(pads[0], 0.0, 0.5, 0.07)


func _process(delta: float) -> void:
	_clock += delta
	_text.has_pad = not Input.get_connected_joypads().is_empty()
	if _session and not _text.paused:
		_advance(delta)
	_draw_scene(delta)
	if _readout.visible:
		_update_readout()


func _advance(delta: float) -> void:
	var beat := _chart.to_beats(_mixer.advance(delta))
	if beat >= _until:
		get_tree().quit()
	if beat >= _chart.length + Chart.OUTRO or not _mixer.is_playing():
		_finish()
		return
	_session.update(beat, delta)
	_mixer.apply(_session, delta)
	_follow_music(delta)


## Each crystal's light: how loud its stem is in the song, times how much of it you let through.
func _follow_music(delta: float) -> void:
	for deck in 2:
		var heard: Array = HEARD[_session.controls.decks[deck].knob]
		for stem in 4:
			var want: float = _chart.level(deck, stem, _session.beat) * _session.stem_open(deck, stem) * heard[stem]
			var i := deck * 4 + stem
			var time := GLOW_RISE if want > _energy[i] else GLOW_FALL
			_energy[i] = lerpf(_energy[i], want, 1.0 - exp(-delta / time))


func _draw_scene(delta: float) -> void:
	_stage.pose(_clock)
	_ring.pose(_clock, _energy)
	_dial.rest(_clock)
	if _session:
		_dial.show_session(_session, _energy, delta)
	_text.energy = _energy
	_text.queue_redraw()


func _input(event: InputEvent) -> void:
	if _player and not _text.paused:
		_player.note(event)
	if not event.is_pressed() or event.is_echo():
		return
	if _text.in_menu:
		_menu_input(event)
	elif _is(event, JOY_BUTTON_START, KEY_SPACE) or _is(event, JOY_BUTTON_INVALID, KEY_ESCAPE):
		_set_paused(not _text.paused)
	elif _text.paused and _is(event, JOY_BUTTON_B, KEY_BACKSPACE):
		_text.result.clear()
		_show_menu()
	if event is InputEventKey:
		_picture_keys(event.keycode)


func _menu_input(event: InputEvent) -> void:
	if _is(event, JOY_BUTTON_A, KEY_ENTER):
		start(false)
	elif _is(event, JOY_BUTTON_Y, KEY_T):
		start(true)
	elif _is(event, JOY_BUTTON_DPAD_UP, KEY_UP):
		_text.pace = maxi(_text.pace - 1, 0)
	elif _is(event, JOY_BUTTON_DPAD_DOWN, KEY_DOWN):
		_text.pace = mini(_text.pace + 1, DialText.PACES.size() - 1)
	elif _is(event, JOY_BUTTON_DPAD_LEFT, KEY_LEFT):
		_text.both_decks = false
	elif _is(event, JOY_BUTTON_DPAD_RIGHT, KEY_RIGHT):
		_text.both_decks = true
	elif _is(event, JOY_BUTTON_INVALID, KEY_ESCAPE):
		get_tree().quit()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		for id: String in _text.buttons:
			if _text.buttons[id].has_point(event.position):
				_click(id)
				break


func _click(id: String) -> void:
	match id.get_slice(" ", 0):
		"play": start(false)
		"watch": start(true)
		"pace": _text.pace = int(id.get_slice(" ", 1))
		"decks": _text.both_decks = id.ends_with("1")


func _is(event: InputEvent, button: JoyButton, key: Key) -> bool:
	return (event is InputEventJoypadButton and event.button_index == button) \
		or (event is InputEventKey and event.keycode == key)


func _picture_keys(key: Key) -> void:
	if key == KEY_TAB:
		_readout.visible = not _readout.visible
	elif key == KEY_0:
		_sharpness.choose_automatically()
	elif key >= KEY_1 and key <= KEY_4:
		_sharpness.automatic = false
		_sharpness.pick(key - KEY_1)


func _update_readout() -> void:
	var window := get_window().size
	var drawn := _sharpness.render_size()
	_readout.text = "%d fps   %s\nwindow %d x %d   3D drawn at %d x %d (%s)\ngraphics card %.1f ms per frame   processor %.1f ms   sound delay %.0f ms" % [
		Engine.get_frames_per_second(), RenderingServer.get_video_adapter_name(), window.x, window.y, drawn.x, drawn.y,
		"auto" if _sharpness.automatic else "fixed", _sharpness.gpu_ms, _sharpness.cpu_ms, AudioServer.get_output_latency() * 1000.0]


func _run_arguments() -> void:
	var args := {}
	for arg in OS.get_cmdline_user_args():
		var pair := arg.trim_prefix("--").split("=")
		args[pair[0]] = pair[1] if pair.size() > 1 else ""
	_text.pace = int(args.get("pace", "0"))
	_until = float(args.get("until", "inf")) if args.has("until") else INF
	if args.has("size") or args.has("shot"):
		var pixels: PackedStringArray = args.get("size", "1920x1080").split("x")
		_sharpness.automatic = false
		get_window().mode = Window.MODE_WINDOWED
		get_window().size = Vector2i(int(pixels[0]), int(pixels[1]))
	if args.has("shot"):
		_render_shots(args)
	elif args.has("watch"):
		start(true, float(args.get("beat", "-1000")))


## --beat may list several beats; each becomes out_BEAT.png.
func _render_shots(args: Dictionary) -> void:
	set_process(false)
	await get_tree().process_frame
	for i in 3: # let the sky light settle
		await RenderingServer.frame_post_draw
	for name_ in (["menu"] if args.has("menu") else args.get("beat", "0").split(",")):
		if name_ != "menu":
			start(true, float(name_) - 2.0)
			_mixer.stop()
			for step in 60:
				_session.update(float(name_) - 2.0 + (step + 1) / 30.0, 1.0 / 60.0)
				_follow_music(1.0 / 60.0)
				_clock += 1.0 / 60.0
				_dial.show_session(_session, _energy, 1.0 / 60.0)
		_draw_scene(0.0)
		for i in 2:
			await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s_%s.png" % [args.shot.get_basename(), name_])
	get_tree().quit()
