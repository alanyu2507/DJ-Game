extends Node3D
## Triad: one or two circles, bars that come in from three sides, and three songs. It is a game of its own
## that shares its worlds, light, sound and the DJ board with Druse (play/play.gd).
##
## With the DJ board, M switches or restarts its motors, - and = set their resistance, [ and ] their
## speed, and comma and period how strongly they click.
## Tab shows the frame-rate readout. 1 to 4 fix how large the scene is drawn, 0 is automatic.
## For stills:  godot --path druse res://triad/triad.tscn -- --shot=out.png --beat=40 [--size=1920x1080] [--menu] [--pace=1] [--level=rockabye] [--single]
##   (add --off=1 to see what mistakes look like)
## For video:   godot --path druse --write-movie out.avi --fixed-fps 30 res://triad/triad.tscn -- --watch --beat=24 --until=72

const SETTINGS := "user://triad.cfg"
## Seconds in which the menu ignores buttons after a song, so a last press doesn't restart it.
const MENU_CALM := 0.8
## Seconds to hold both buttons to pause, for a board that has no others. Long bars for both hands
## are shorter than this, and while one is held the time doesn't count.
const HOLD_TO_PAUSE := 1.6
## Seconds in which both turntables can be tried out after their clicks were changed outside a level.
const TRIAL := 12.0

@onready var _stage: Stage = $Stage
@onready var _rings: Rings = $Rings
@onready var _mixer: StemMixer = $StemMixer
@onready var _text: RingText = $Overlay/RingText
@onready var _readout: Label = $Overlay/Readout
@onready var _sharpness: Sharpness = $Sharpness

var _levels := RingChart.levels()
var _level := 0
var _world: World
var _live := Live.new()
var _detail := 2
var _chart: RingChart
var _session: RingSession
var _player: RingPlayer
var _until := INF
var _menu_since := -INF
var _held := 0.0
var _turntables := Turntables.new()
var _log := PlayLog.new()
## Seconds left for trying out the clicks.
var _trial := 0.0


func _ready() -> void:
	_stage.dial.hide()
	_text.camera = _stage.camera
	_text.energy = _live.energy
	var settings := ConfigFile.new()
	settings.load(SETTINGS) # stays empty the first time
	_text.board = settings.get_value("controls", "board", false)
	_text.both_decks = settings.get_value("play", "both_circles", true)
	_turntables.use_settings(settings)
	_turntables.clicks = RingChart.THIRDS
	if _text.board:
		_turntables.connect_board()
	if _levels.is_empty():
		_readout.text = "The songs are missing. druse/README.md says how to add them."
		_readout.show()
		set_process(false)
		return
	for level in _levels:
		_text.levels.append(level.name)
	get_viewport().size_changed.connect(_fit)
	_open_level(0)
	_run_arguments()


## Puts a song's world around the circles and goes to the menu.
func _open_level(index: int) -> void:
	_level = wrapi(index, 0, _levels.size())
	if _world:
		_world.free()
	_world = (load(_levels[_level].world) as PackedScene).instantiate()
	_world.detail = _detail
	_world.stage = _stage
	_world.sides_taken = true
	add_child(_world)
	_stage.surround(_world.environment)
	var palette := _world.palette if _world.palette else Palette.new()
	_rings.paint(palette)
	_text.colors = palette
	_text.level = _level
	_readout.add_theme_color_override("font_color", palette.outside_text)
	_load_chart()
	_fit()
	_show_menu()
	_menu_since = -INF # so the next button counts at once


func _load_chart() -> void:
	_chart = RingChart.load_level(_levels[_level].id, _text.pace, not _text.both_decks)
	_text.chart = _chart.song
	_rings.approach = Rings.APPROACH[_text.pace]


func _fit() -> void:
	_stage.camera.fov = Stage.LENS
	_stage.frame(false)
	_world.arrange(_stage.camera)
	_readout.add_theme_font_size_override("font_size", int(maxf(get_viewport().get_visible_rect().size.y / 60.0, 14.0)))


func start(watch: bool, from_beat := -INF, off := 0) -> void:
	_load_chart()
	_mixer.load_chart(_chart.song)
	_end_trial()
	_player = null if watch else RingPlayer.new(_text.board, not _text.both_decks)
	var auto := RingAuto.new(_chart)
	auto.off = off
	_session = RingSession.new(_chart, auto if watch else _player)
	_session.struck.connect(_on_struck)
	_session.missed.connect(_on_missed)
	_session.finished.connect(_on_finished)
	_session.dropped.connect(_on_dropped)
	_session.in_place.connect(func(deck: int) -> void: _world.on_line(_side(_session.next_note(deck)), true))
	_text.session = _session
	_text.watching = watch
	_text.paused = false
	_text.in_menu = false
	_rings.single = not _text.both_decks
	_rings.show_game(true)
	if from_beat > -_chart.song.lead_in:
		_session.skip_to(from_beat)
		_rings.assume_streak()
	_live.begin(_session)
	_mixer.play(_chart.song.to_seconds(_session.beat))
	_sharpness.playing = true
	_turn_platters()
	_log.note("Triad starts: %s, %s" % [_levels[_level].name, DialText.PACES[_text.pace] + ("" if _text.both_decks else ", one circle")])


func _show_menu() -> void:
	_end_trial()
	_mixer.stop()
	_menu_since = _live.clock
	_text.in_menu = true
	_text.paused = false
	_session = null
	_player = null
	_live.rest(_chart.song)
	_rings.show_game(false)
	_sharpness.playing = false
	_turn_platters()


func _finish() -> void:
	var purity := roundi(_session.purity() * 100.0)
	if _text.watching:
		_text.result = ["As written", "Your turn."]
	else:
		var verdict := "Flawless" if purity >= 90 else ("Clean" if purity >= 70 else "Rough, with a gem in it")
		_text.result = [verdict, "%d%% pure, longest clean run %d beats, %s" % [purity, int(_session.best_run), _timing()]]
	_show_menu()


## Tells the player how to adjust, or that their screen or headphones add a delay.
func _timing() -> String:
	var ms := roundi(_session.drift() * 1000.0)
	if absi(ms) < 15:
		return "right on the beat"
	return "%d ms %s on average" % [absi(ms), "late" if ms > 0 else "early"]


func _set_paused(paused: bool) -> void:
	_end_trial()
	_text.paused = paused
	_live.paused = paused
	_mixer.set_paused(paused)
	if _player:
		_player.let_go()
	_turn_platters()


## The board only drives the turntables while someone plays or tries out their clicks.
func _turn_platters() -> void:
	if _text.board and (_trial > 0.0 or _player and not _text.paused):
		_turntables.spin()
	else:
		_turntables.stop()


func _on_struck(deck: int, hit: bool) -> void:
	var side := deck if not hit else _side(_session.last_hit[deck])
	_mixer.strike(side, hit, _session.clean)
	_world.on_strike(side, hit)
	if not hit:
		_live.miss_flash[side] = 1.0
		_rings.fumble(deck)
		return
	_live.strike_flash[side] = 1.0
	_rings.strike(_session.last_hit[deck], _session.clean)
	if _player and not _turntables.shake(_turntable(deck), Turntables.STRIKE):
		_rumble(0.0, 0.5, 0.07)


func _on_missed(note: RingChart.Note) -> void:
	_live.miss_flash[_side(note)] = 1.0
	_world.on_line(_side(note), false)
	_rings.miss(note)
	if _player:
		_rumble(0.45, 0.0, 0.12)


func _on_finished(note: RingChart.Note) -> void:
	_mixer.arrive()
	_world.on_arrive(_side(note), "wheel")
	_rings.finish(note)
	if _player and not _turntables.shake(_turntable(note.deck), Turntables.ARRIVE):
		_rumble(0.35, 0.25, 0.09)


func _on_dropped(note: RingChart.Note) -> void:
	_mixer.strike(_side(note), false, false)
	_on_missed(note)


## The side of the world that answers to a bar: its circle's, or with a single circle the one it
## comes from.
func _side(note: RingChart.Note) -> int:
	return note.deck if _chart.decks == 2 else mini(note.third, 1)


## The turntable that a circle's player has a hand on.
func _turntable(deck: int) -> int:
	return _player.turning if _player and _chart.decks == 1 else deck


func _rumble(weak: float, strong: float, seconds: float) -> void:
	var pads := Input.get_connected_joypads()
	if not pads.is_empty():
		Input.start_joy_vibration(pads[0], weak, strong, seconds)


func _process(delta: float) -> void:
	_live.clock += delta
	_text.has_pad = not Input.get_connected_joypads().is_empty()
	_watch_for_pause(delta)
	if _session and not _text.paused:
		_advance(delta)
	elif not _session:
		_live.idle(delta)
	var humming := false
	for deck in 2:
		var circle := deck if _chart.decks == 2 else 0
		var on := _session != null and not _text.paused and _session.holding[circle] != null and _turntable(circle) == deck
		_turntables.hum(deck, on)
		humming = humming or on
	if humming and _player and not _text.board:
		_rumble(0.22, 0.0, 0.1) # a gamepad hums while a long bar is held
	_follow_trial(delta)
	for deck in 2:
		_turntables.feel[deck] = Turntables.Feel.SPIN if _trial <= 0.0 and _session != null and _chart.spins(deck, _session.beat) else Turntables.Feel.BY_HAND
	_turntables.update()
	_text.stopped = _turntables.stopped()
	_draw_scene(delta)
	_log.follow(delta, _turntables, _describe_picture)
	if _readout.visible:
		_update_readout()


func _watch_for_pause(delta: float) -> void:
	var pads := Input.get_connected_joypads()
	if _player == null or _text.paused or pads.is_empty() or _session.holding[0] or _session.holding[1] \
			or not Input.is_joy_button_pressed(pads[0], JOY_BUTTON_LEFT_STICK) \
			or not Input.is_joy_button_pressed(pads[0], JOY_BUTTON_RIGHT_STICK):
		_held = 0.0
		return
	_held += delta
	if _held > HOLD_TO_PAUSE:
		_set_paused(true)


func _advance(delta: float) -> void:
	var beat := _chart.song.to_beats(_mixer.advance(delta))
	var over := beat >= _chart.song.length + Chart.OUTRO or not _mixer.is_playing()
	if beat >= _until or (over and _until < INF):
		get_tree().quit()
	if over:
		_finish()
		return
	_session.update(beat, delta)
	_live.follow(delta)


func _draw_scene(delta: float) -> void:
	_world.pose(_live, delta)
	_stage.follow(_live, _world.night, delta)
	_stage.pose(_live.clock)
	_rings.follow(_live, _session, delta)
	# A miss makes the camera stagger. Hits leave it alone: they come so often that the picture would flicker
	_stage.camera.translate_object_local(Vector3.RIGHT * sin(_live.clock * 71.0) * 0.018 * _rings.jolt)
	_stage.camera.rotate_object_local(Vector3.BACK, sin(_live.clock * 53.0) * 0.006 * _rings.jolt)
	_text.night = _world.night
	_text.queue_redraw()


func _input(event: InputEvent) -> void:
	if _levels.is_empty():
		return
	if _player and not _text.paused:
		_player.note(event)
	if not event.is_pressed() or event.is_echo():
		return
	if _text.in_menu:
		_menu_input(event)
	elif _is(event, JOY_BUTTON_START, KEY_SPACE) or _is(event, JOY_BUTTON_INVALID, KEY_ESCAPE):
		_set_paused(not _text.paused)
	elif _text.paused and _is(event, JOY_BUTTON_DPAD_LEFT):
		_change_clicks(-1)
	elif _text.paused and _is(event, JOY_BUTTON_DPAD_RIGHT):
		_change_clicks(1)
	elif _text.paused and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_click_on(event.position)
	elif _text.paused and _is(event, JOY_BUTTON_RIGHT_STICK):
		_set_paused(false)
	elif _text.paused and (_is(event, JOY_BUTTON_LEFT_STICK) or _is(event, JOY_BUTTON_B, KEY_BACKSPACE)):
		_text.result.clear()
		_show_menu()
	if _is(event, JOY_BUTTON_BACK, KEY_G):
		_detail = (_detail + 1) % 3
		_world.detail = _detail
		_world.use_detail()
	if event is InputEventKey:
		_picture_keys(event.keycode)
		if _text.board:
			_turntable_keys(event.keycode)


## Everything needed to play can be reached with only the knobs and buttons of the board.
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
		_use_circles(not _text.both_decks)
	elif _is(event, JOY_BUTTON_TOUCHPAD, KEY_C):
		_use_board(not _text.board)
	elif _is(event, JOY_BUTTON_INVALID, KEY_ESCAPE):
		get_tree().quit()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_click_on(event.position)


func _click_on(place: Vector2) -> void:
	for id: String in _text.buttons:
		if _text.buttons[id].has_point(place):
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
		"decks": _use_circles(id.ends_with("1"))
		"clicks": _change_clicks(int(id.get_slice(" ", 1)))


func _use_circles(both: bool) -> void:
	_text.both_decks = both
	_save_settings()


func _use_board(board: bool) -> void:
	_end_trial()
	_text.board = board
	if board:
		_turntables.connect_board()
	else:
		_turntables.disconnect_board()
	_save_settings()


## Outside a level the motors come on for a while, without turning, so the new strength can be felt.
func _change_clicks(steps: int) -> void:
	if not _text.board:
		return
	_turntables.change_click_strength(steps)
	if _text.in_menu or _text.paused:
		_trial = TRIAL
		_turn_platters()
	_save_settings()


## The motors stop first, so a level starts them anew with its own feel.
func _end_trial() -> void:
	if _trial > 0.0:
		_turntables.stop()
	_trial = 0.0


func _follow_trial(delta: float) -> void:
	_text.click_strength = _turntables.click_strength
	_text.click_note = ""
	if _trial <= 0.0:
		return
	_trial -= delta
	if _trial <= 0.0:
		_turn_platters()
	elif not _turntables.is_linked():
		_text.click_note = "The board is not connected"
	elif not _turntables.motors:
		_text.click_note = "The motors are off, M starts them"
	else:
		_text.click_note = "Turn a platter to feel it"


func _save_settings() -> void:
	var settings := ConfigFile.new()
	settings.set_value("controls", "board", _text.board)
	settings.set_value("play", "both_circles", _text.both_decks)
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
		KEY_COMMA: _change_clicks(-1)
		KEY_PERIOD: _change_clicks(1)
		_: return
	_turn_platters()
	_save_settings()
	_readout.visible = _readout.visible or not (key == KEY_COMMA or key == KEY_PERIOD) or not (_text.in_menu or _text.paused)


func _describe_picture() -> String:
	var drawn := _sharpness.render_size()
	return "graphics card %.1f ms, processor %.1f ms, drawn at %d x %d, %s" % [
		_sharpness.gpu_ms, _sharpness.cpu_ms, drawn.x, drawn.y, RenderingServer.get_video_adapter_name()]


func _update_readout() -> void:
	_readout.text = "%d fps   %s" % [Engine.get_frames_per_second(), _describe_picture()]
	if _text.board:
		_readout.text += "\n" + _turntables.describe()


func _run_arguments() -> void:
	var args := {}
	for arg in OS.get_cmdline_user_args():
		var pair := arg.trim_prefix("--").split("=")
		args[pair[0]] = pair[1] if pair.size() > 1 else ""
	_text.pace = int(args.get("pace", "0"))
	if args.has("single"):
		_text.both_decks = false
	for i in _levels.size():
		if _levels[i].id == args.get("level", ""):
			_open_level(i)
	_until = float(args.until) if args.has("until") else INF
	if args.has("size") or args.has("shot"):
		var pixels: PackedStringArray = args.get("size", "1920x1080").split("x")
		_sharpness.automatic = false
		get_window().mode = Window.MODE_WINDOWED
		get_window().size = Vector2i(int(pixels[0]), int(pixels[1]))
	if args.has("shot"):
		_render_shots(args)
	elif args.has("watch"):
		start(true, float(args.get("beat", "-1000")), int(args.get("off", "0")))


## --beat may list several beats; each becomes out_BEAT.png. --warm draws some frames before
## each, for worlds whose picture builds up over time.
func _render_shots(args: Dictionary) -> void:
	set_process(false)
	await get_tree().process_frame
	for i in 3: # let the sky light settle
		await RenderingServer.frame_post_draw
	for name_ in (["menu"] if args.has("menu") else args.get("beat", "0").split(",")):
		if name_ != "menu":
			start(true, float(name_) - 8.0, int(args.get("off", "0")))
			_mixer.stop()
			_session.run = 64.0 # as after a good minute of play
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
