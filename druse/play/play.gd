extends Node3D
## Druse: connects a level's chart and world with the controls, rules, sound and dial.
## Levels are the files in play/levels/ (see README.md, "Making a level").
##
## With the DJ board, M switches or restarts its motors, - and = set their resistance, [ and ] their speed.
## Tab shows the frame-rate readout. 1 to 4 fix how large the scene is drawn, 0 is automatic.
## For stills:  godot --path druse -- --shot=out.png --beat=40 [--size=1920x1080] [--menu] [--pace=1] [--level=NAME]
##   (add --off=0.15 to see what missed turns look like)
## For video:   godot --path druse --write-movie out.avi --fixed-fps 30 -- --watch --beat=24 --until=72 [--level=NAME]

const SETTINGS := "user://settings.cfg"
## Seconds in which the menu ignores buttons after a song, so a last strike doesn't restart it.
const MENU_CALM := 0.8
## Seconds to hold both strike buttons to pause, for a board that has no other buttons.
const HOLD_TO_PAUSE := 1.2
const DETAILS: Array[String] = ["low", "medium", "high"]

@onready var _stage: Stage = $Stage
@onready var _dial: PlayDial = $PlayDial
@onready var _mixer: StemMixer = $StemMixer
@onready var _text: DialText = $Overlay/DialText
@onready var _readout: Label = $Overlay/Readout
@onready var _sharpness: Sharpness = $Sharpness

var _levels := LevelList.all()
var _level := 0
var _world: World
var _live := Live.new()
var _detail := 2
var _chart: Chart
var _session: Session
var _player: PlayerControls
var _until := INF
var _menu_since := -INF
var _held := 0.0
var _turntables := Turntables.new()
var _log := PlayLog.new()


func _ready() -> void:
	_stage.dial.hide()
	_text.camera = _stage.camera
	_text.energy = _live.energy
	var settings := ConfigFile.new()
	settings.load(SETTINGS) # stays empty the first time
	_text.board = settings.get_value("controls", "board", false)
	_turntables.use_settings(settings)
	_turntables.clicks = PlayerControls.BOARD_CLICKS
	if _text.board:
		_turntables.connect_board()
	for level in _levels:
		_text.levels.append(level.name)
	get_viewport().size_changed.connect(_fit)
	_open_level(0)
	_run_arguments()


## Puts a level's world around the dial and goes to the menu.
func _open_level(index: int) -> void:
	_level = wrapi(index, 0, _levels.size())
	if _world:
		_world.free()
	_world = (load(_levels[_level].world) as PackedScene).instantiate()
	_world.detail = _detail
	_world.stage = _stage
	add_child(_world)
	_stage.surround(_world.environment)
	var palette := _world.palette if _world.palette else Palette.new()
	_dial.paint(palette)
	_text.colors = palette
	_text.level = _level
	_readout.add_theme_color_override("font_color", palette.outside_text)
	_load_chart()
	_fit()
	_show_menu()


func _load_chart() -> void:
	_chart = Chart.load_file(_levels[_level].path, _text.pace)
	_text.chart = _chart


func _fit() -> void:
	_stage.camera.fov = Stage.LENS
	_stage.frame(false)
	_world.arrange(_stage.camera)
	_readout.add_theme_font_size_override("font_size", int(maxf(get_viewport().get_visible_rect().size.y / 60.0, 14.0)))


func start(watch: bool, from_beat := -INF) -> void:
	_load_chart()
	_mixer.load_chart(_chart)
	_player = null if watch else PlayerControls.new(_text.board)
	_session = Session.new(_chart, AutoControls.new(_chart) if watch else _player, _text.both_decks or watch)
	_session.struck.connect(_on_struck)
	_session.lined.connect(_on_lined)
	_session.arrived.connect(_on_arrived)
	_session.strayed.connect(_on_strayed)
	_text.session = _session
	_text.watching = watch
	_text.paused = false
	_text.in_menu = false
	_dial.show_game(true)
	if from_beat > -_chart.lead_in:
		_session.skip_to(from_beat)
	_live.begin(_session)
	_mixer.play(_chart.to_seconds(_session.beat))
	_sharpness.playing = true
	_turn_platters()
	_log.note("level starts: %s, %s" % [_levels[_level].name, DialText.PACES[_text.pace]])


func _show_menu() -> void:
	_mixer.stop()
	_menu_since = _live.clock
	_text.in_menu = true
	_text.paused = false
	_session = null
	_player = null
	_live.rest(_chart)
	_dial.show_game(false)
	_sharpness.playing = false
	_turn_platters()


func _finish() -> void:
	var purity := roundi(_session.purity() * 100.0)
	if _text.watching:
		_text.result = ["Mixed", "That was the set as written. Your turn."]
	else:
		var verdict := "A flawless blend" if purity >= 90 else ("A clean mix" if purity >= 70 else "Rough, with a gem in it")
		_text.result = [verdict, "%d%% pure, longest clean run %d beats, %s" % [purity, int(_session.best_run), _timing()]]
	_show_menu()


## Tells the player how to adjust, or that their screen or headphones add a delay.
func _timing() -> String:
	var ms := roundi(_session.drift() * 1000.0)
	if absi(ms) < 15:
		return "hits right on the beat"
	return "hits %d ms %s on average" % [absi(ms), "late" if ms > 0 else "early"]


func _set_paused(paused: bool) -> void:
	_text.paused = paused
	_live.paused = paused
	_mixer.set_paused(paused)
	if _player:
		_player.let_go()
	_turn_platters()


## The turntables only spin while someone plays.
func _turn_platters() -> void:
	if _player and _text.board and not _text.paused:
		_turntables.spin()
	else:
		_turntables.stop()


func _on_struck(deck: int, hit: bool) -> void:
	_mixer.strike(deck, hit, _session.clean)
	_world.on_strike(deck, hit)
	if not hit:
		_live.miss_flash[deck] = 1.0
		return
	_live.strike_flash[deck] = 1.0
	_dial.spark(deck, _session)
	if _player and not _turntables.shake(deck, Turntables.STRIKE):
		_rumble(0.0, 0.5, 0.07)


## Being in place when a turn or a change of width ends cuts the lasers off.
func _on_arrived(deck: int, control: String) -> void:
	_world.on_arrive(deck, control)
	_mixer.arrive()
	if control == "knob":
		return
	_dial.shear(deck, _session)
	if _player and not _turntables.shake(deck, Turntables.ARRIVE):
		_rumble(0.35, 0.25, 0.09)


func _rumble(weak: float, strong: float, seconds: float) -> void:
	var pads := Input.get_connected_joypads()
	if not pads.is_empty():
		Input.start_joy_vibration(pads[0], weak, strong, seconds)


## The lasers of a turn that wasn't made run on past the glass by themselves (see LaserEnds).
func _on_strayed(deck: int, control: String) -> void:
	if control != "knob":
		_mixer.strike(deck, false, false)
	_live.miss_flash[deck] = 1.0


func _on_lined(deck: int, caught: bool) -> void:
	_world.on_line(deck, caught)
	if caught:
		_live.line_flash[deck] = 1.0
	else:
		_live.miss_flash[deck] = 1.0


func _process(delta: float) -> void:
	_live.clock += delta
	_text.has_pad = not Input.get_connected_joypads().is_empty()
	_watch_for_pause(delta)
	if _session and not _text.paused:
		_advance(delta)
	elif not _session:
		_live.idle(delta)
	for deck in 2:
		_turntables.hum(deck, _session != null and _session.scored[deck] and _dial.is_cutting(deck))
	_turntables.update()
	_text.stopped = _turntables.stopped()
	_draw_scene(delta)
	_log.follow(delta, _turntables, _describe_picture)
	if _readout.visible:
		_update_readout()


func _watch_for_pause(delta: float) -> void:
	var pads := Input.get_connected_joypads()
	if _player == null or _text.paused or pads.is_empty() \
			or not Input.is_joy_button_pressed(pads[0], JOY_BUTTON_LEFT_STICK) \
			or not Input.is_joy_button_pressed(pads[0], JOY_BUTTON_RIGHT_STICK):
		_held = 0.0
		return
	_held += delta
	if _held > HOLD_TO_PAUSE:
		_set_paused(true)


func _advance(delta: float) -> void:
	var beat := _chart.to_beats(_mixer.advance(delta))
	var over := beat >= _chart.length + Chart.OUTRO or not _mixer.is_playing()
	if beat >= _until or (over and _until < INF):
		get_tree().quit()
	if over:
		_finish()
		return
	_session.update(beat, delta)
	_mixer.apply(_session, delta)
	_live.follow(delta)


func _draw_scene(delta: float) -> void:
	_world.pose(_live, delta)
	_stage.follow(_live, _world.night, delta)
	_stage.pose(_live.clock)
	_dial.rest(_live, delta)
	if _session:
		_dial.show_session(_session, _live.energy, delta)
	_text.night = _world.night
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
	elif _text.paused and _is(event, JOY_BUTTON_RIGHT_STICK):
		_set_paused(false)
	elif _text.paused and (_is(event, JOY_BUTTON_LEFT_STICK) or _is(event, JOY_BUTTON_B, KEY_BACKSPACE)):
		_text.result.clear()
		_show_menu()
	if _is(event, JOY_BUTTON_BACK, KEY_G):
		_use_detail((_detail + 1) % DETAILS.size())
	if event is InputEventKey:
		_picture_keys(event.keycode)
		if _text.board:
			_turntable_keys(event.keycode)


## Everything needed to play can be reached with only the knobs and strike buttons.
func _menu_input(event: InputEvent) -> void:
	if _live.clock - _menu_since < MENU_CALM:
		return
	if _is(event, JOY_BUTTON_A, KEY_ENTER) or _is(event, JOY_BUTTON_RIGHT_STICK):
		start(false)
	elif _is(event, JOY_BUTTON_Y, KEY_T):
		start(true)
	elif _is(event, JOY_BUTTON_START, KEY_H):
		_text.show_help = not _text.show_help
	elif _is(event, JOY_BUTTON_LEFT_SHOULDER, KEY_Q) or _is(event, JOY_BUTTON_DPAD_LEFT, KEY_LEFT):
		_open_level(_level - 1)
	elif _is(event, JOY_BUTTON_RIGHT_SHOULDER, KEY_E) or _is(event, JOY_BUTTON_DPAD_RIGHT, KEY_RIGHT):
		_open_level(_level + 1)
	elif _is(event, JOY_BUTTON_DPAD_UP, KEY_UP) or _is(event, JOY_BUTTON_X):
		_text.pace = maxi(_text.pace - 1, 0)
	elif _is(event, JOY_BUTTON_DPAD_DOWN, KEY_DOWN) or _is(event, JOY_BUTTON_B):
		_text.pace = mini(_text.pace + 1, DialText.PACES.size() - 1)
	elif _is(event, JOY_BUTTON_LEFT_STICK, KEY_B):
		_text.both_decks = not _text.both_decks
	elif _is(event, JOY_BUTTON_TOUCHPAD, KEY_C):
		_use_board(not _text.board)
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
		"level": _open_level(int(id.get_slice(" ", 1)))
		"help": _text.show_help = not _text.show_help
		"pace": _text.pace = int(id.get_slice(" ", 1))
		"board": _use_board(id.ends_with("1"))
		"decks": _text.both_decks = id.ends_with("1")


func _use_board(board: bool) -> void:
	_text.board = board
	if board:
		_turntables.connect_board()
	else:
		_turntables.disconnect_board()
	_save_settings()


func _save_settings() -> void:
	var settings := ConfigFile.new()
	settings.set_value("controls", "board", _text.board)
	_turntables.write_settings(settings)
	settings.save(SETTINGS)


func _is(event: InputEvent, button: JoyButton, key := KEY_NONE) -> bool:
	return (event is InputEventJoypadButton and event.button_index == button) \
		or (event is InputEventKey and key != KEY_NONE and event.keycode == key)


func _picture_keys(key: Key) -> void:
	if key == KEY_TAB:
		_readout.visible = not _readout.visible
	elif key == KEY_0:
		_sharpness.choose_automatically()
	elif key >= KEY_1 and key <= KEY_4:
		_sharpness.automatic = false
		_sharpness.pick(key - KEY_1)


## Works during a level, so the change can be felt. Shows the values on screen.
func _turntable_keys(key: Key) -> void:
	match key:
		KEY_M: _turntables.toggle()
		KEY_MINUS: _turntables.change_resistance(-1)
		KEY_EQUAL: _turntables.change_resistance(1)
		KEY_BRACKETLEFT: _turntables.change_speed(-1)
		KEY_BRACKETRIGHT: _turntables.change_speed(1)
		_: return
	_turn_platters()
	_save_settings()
	_readout.show()


func _use_detail(detail: int) -> void:
	_detail = detail
	_world.detail = detail
	_world.use_detail()


func _describe_picture() -> String:
	var drawn := _sharpness.render_size()
	return "graphics card %.1f ms, processor %.1f ms, drawn at %d x %d, %s" % [
		_sharpness.gpu_ms, _sharpness.cpu_ms, drawn.x, drawn.y, RenderingServer.get_video_adapter_name()]


func _update_readout() -> void:
	var window := get_window().size
	var drawn := _sharpness.render_size()
	_readout.text = "%d fps   %s\nwindow %d x %d   3D drawn at %d x %d (%s)\ngraphics card %.1f ms per frame   processor %.1f ms   sound delay %.0f ms   detail %s" % [
		Engine.get_frames_per_second(), RenderingServer.get_video_adapter_name(), window.x, window.y, drawn.x, drawn.y,
		"auto" if _sharpness.automatic else "fixed", _sharpness.gpu_ms, _sharpness.cpu_ms, AudioServer.get_output_latency() * 1000.0, DETAILS[_detail]]
	if _text.board:
		_readout.text += "\n" + _turntables.describe()


func _run_arguments() -> void:
	var args := {}
	for arg in OS.get_cmdline_user_args():
		var pair := arg.trim_prefix("--").split("=")
		args[pair[0]] = pair[1] if pair.size() > 1 else ""
	_text.pace = int(args.get("pace", "0"))
	if args.has("detail"):
		_use_detail(int(args.detail))
	for i in _levels.size():
		if _levels[i].id == args.get("level", ""):
			_open_level(i)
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
		_miss_by(args)


## --off=0.15 turns the ports of a watched game that far from where they should be.
func _miss_by(args: Dictionary) -> void:
	(_session.controls as AutoControls).off = float(args.get("off", "0"))


## --beat may list several beats; each becomes out_BEAT.png. --warm draws some frames before
## each, for worlds whose picture builds up over time.
func _render_shots(args: Dictionary) -> void:
	set_process(false)
	await get_tree().process_frame
	for i in 3: # let the sky light settle
		await RenderingServer.frame_post_draw
	for name_ in (["menu"] if args.has("menu") else args.get("beat", "0").split(",")):
		if name_ != "menu":
			start(true, float(name_) - 8.0)
			_mixer.stop()
			_session.run = 64.0 # as after a good minute of play
			_miss_by(args)
			for step in 480:
				_session.update(float(name_) - 8.0 + (step + 1) / 60.0, 1.0 / 60.0)
				_live.clock += 1.0 / 60.0
				_live.follow(1.0 / 60.0)
				_draw_scene(1.0 / 60.0)
				if args.has("warm") and step >= 360 and step % 10 == 9:
					await RenderingServer.frame_post_draw
		else:
			_draw_scene(0.0)
		for i in 2:
			await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s_%s.png" % [args.shot.get_basename(), name_])
	get_tree().quit()
