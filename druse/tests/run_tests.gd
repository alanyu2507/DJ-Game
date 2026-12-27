extends SceneTree
## Run: godot --headless --path druse -s tests/run_tests.gd

const FRAME := 1.0 / 60.0

var _checks := 0
var _failures := 0


func _init() -> void:
	for level in LevelList.all(true):
		_test_world(level)
		for pace in 3:
			var chart := Chart.load_file(level.path, pace)
			var title := "%s, %s" % [level.id, DialText.PACES[pace]]
			_test_chart(chart, title)
			_test_scores(chart, title)
			if chart.track:
				_test_mixture(chart, title)
	_test_paces()
	_test_live()
	_test_rules()
	_test_shapes()
	_test_segments()
	_test_judging()
	_test_controls()
	_test_mixer()
	_test_arrivals()
	_test_strays()
	print("%d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("FAIL: ", what)


func _test_chart(chart: Chart, pace: String) -> void:
	var problems := ChartRules.problems(chart)
	_check(problems.is_empty(), "%s follows the rules:\n  %s" % [pace, "\n  ".join(problems)])
	for deck in 2:
		_check(chart.lines(deck, 0.0, chart.length).size() > 60, "%s: deck %d has falling lines" % [pace, deck])
		var clean := true
		for beat in chart.lines(deck, 0.0, chart.length):
			clean = clean and chart.target(deck, "slider", beat) > Chart.CLOSED
		_check(clean, "%s: lines fall only on an open deck %d" % [pace, deck])
		if chart.track:
			continue
		for stem in Chart.STEMS:
			_check(ResourceLoader.exists(chart.decks[deck].stems[stem]), "stem exists: %s" % chart.decks[deck].stems[stem])
			var stream: AudioStream = load(chart.decks[deck].stems[stem])
			_check(stream.get_length() >= chart.to_seconds(chart.length + Chart.OUTRO), "stem is long enough: %s %d" % [stem, deck])
	if chart.track and ResourceLoader.exists(chart.track): # the song itself is not in the repository
		var stream: AudioStream = load(chart.track)
		_check(stream.get_length() >= chart.to_seconds(chart.length), "%s: the song is as long as its chart" % pace)
	for beat in [33.5, 305.0, 307.9, 320.0]: # Rockabye waits in bar 76
		_check(absf(chart.to_beats(chart.to_seconds(beat)) - beat) < 1e-6, "%s: beats and seconds agree at %.1f" % [pace, beat])


## Every pace of a song mixes the movements of both hands, and asks for more of that than of presses.
func _test_mixture(chart: Chart, title: String) -> void:
	var counts := {counter = 0, cross = 0, widths = 0}
	for i in chart.moves.size():
		var one := chart.moves[i]
		for j in range(i + 1, chart.moves.size()):
			var other := chart.moves[j]
			if one.deck == other.deck or not is_equal_approx(one.end, other.end):
				continue
			var ways := [_way(chart, one), _way(chart, other)]
			if one.control == "wheel" and other.control == "wheel" and ways[0] * ways[1] < 0.0:
				counts.counter += 1
			elif [one.control, other.control] in [["wheel", "slider"], ["slider", "wheel"]]:
				counts.cross += 1
	for deck in 2:
		var turns := chart.moves_of(deck, "knob")
		for i in range(1, turns.size()):
			counts.widths += int(turns[i].end - turns[i - 1].end <= 2.0)
	_check(counts.values().min() >= 8, "%s mixes its movements: %s" % [title, counts])
	_check(chart.moves.size() > chart.strikes.size(), "%s asks for more moves than presses" % title)


func _way(chart: Chart, move: Chart.Move) -> float:
	return move.to - chart.target(move.deck, move.control, move.start)


func _test_world(level: LevelList.Entry) -> void:
	var world := (load(level.world) as PackedScene).instantiate()
	_check(world is World, "%s: its world extends World" % level.id)
	_check(not level.name.is_empty() and level.name.length() <= 9, "%s: a name of at most 9 letters fits the menu" % level.id)
	_check(world.find_children("*", "WorldEnvironment", true, false).is_empty(), "%s: the world sets `environment` instead of adding a node" % level.id)
	world.free()


func _test_live() -> void:
	var chart := _sample([])
	chart.drops = [8.0]
	chart.hits[0] = {"drums": {4.0: true}}
	var live := Live.new()
	var session := Session.new(chart, AutoControls.new(chart))
	live.begin(session)
	session.update(5.0, FRAME)
	live.follow(FRAME)
	_check(is_equal_approx(live.since_hit(0, 1), 1.0) and live.since_hit(1, 1) == INF, "worlds can ask when a stem last hit")
	_check(live.drop == 0.0 and live.to_drop == 3.0 and live.build > 0.8, "worlds feel a drop coming")
	_check(live.dark == 1.0 and live.blaze == 0.0, "the lights are out before a drop")
	session.update(8.0, FRAME)
	live.follow(FRAME)
	_check(live.drop == 1.0 and live.build == 0.0 and live.since_drop == 0.0, "worlds feel a drop land")
	_check(live.dark == 0.0 and live.blaze == 1.0, "all lights come on at a drop")


func _play(chart: Chart, controls: Controls) -> Session:
	var session := Session.new(chart, controls)
	while session.beat < chart.length:
		session.update(session.beat + FRAME * chart.bpm / 60.0, FRAME)
	return session


func _test_scores(chart: Chart, pace: String) -> void:
	var perfect := _play(chart, AutoControls.new(chart))
	_check(perfect.purity() > 0.999, "%s: playing the chart as written is 100%% pure (got %.3f)" % [pace, perfect.purity()])
	var late := _play(chart, LateControls.new(chart))
	_check(late.purity() > 0.7 and late.purity() < 0.99, "%s: playing a tenth of a second late is good, not perfect (got %.2f)" % [pace, late.purity()])
	var idle := _play(chart, Controls.new())
	_check(idle.purity() < 0.5, "%s: touching nothing scores under half (got %.2f)" % [pace, idle.purity()])
	_check(idle.strikes.values().all(func(s: int) -> bool: return s == Session.Line.MISSED), "%s: touching nothing hits no strikes" % pace)


func _test_paces() -> void:
	var counts := []
	for level in LevelList.all(true):
		counts.clear()
		for pace in 3:
			var chart := Chart.load_file(level.path, pace)
			counts.append(chart.moves.size() + chart.strikes.size())
		_check(counts[0] < counts[1] and counts[1] < counts[2], "%s: each pace asks for more: %s" % [level.id, counts])


func _sample(moves: Array, strikes := []) -> Chart:
	var start := {wheel = 0.25, slider = 0.5, knob = 1}
	return Chart.from_dict({bpm = 120, bars = 8, decks = [{start = start}, {start = start.duplicate()}],
		moves = moves, strikes = strikes}, 1)


func _move(deck: int, control: String, to: float, bar := 4.0) -> Dictionary:
	return {pace = 0, bar = bar, takes = 1.0, deck = deck, control = control, to = to, cue = ""}


func _test_rules() -> void:
	var both := [_move(0, "wheel", 0.75), _move(1, "wheel", 0.75)]
	_check(ChartRules.problems(_sample(both)).is_empty(), "two moves at once are allowed")
	_check(ChartRules.problems(_sample(both, [{pace = 0, beat = 12, deck = 0}])).is_empty(), "a strike may start a move")
	_check(not ChartRules.problems(_sample(both, [{pace = 0, beat = 14, deck = 0}])).is_empty(), "two moves and a strike break the rule")
	_check(not ChartRules.problems(_sample(both + [_move(1, "slider", 1.0)])).is_empty(), "three moves break the rule")
	_check(not ChartRules.problems(_sample([_move(0, "wheel", 0.75), _move(0, "knob", 2)])).is_empty(), "wheel and knob of one deck break the rule")


func _test_shapes() -> void:
	var chart := _sample([_move(0, "slider", 1.0)])
	_check(chart.opening(0, 0.0) == Vector2(0.0, 0.5) and chart.opening(0, 16.0).is_equal_approx(Vector2(0.0, 4.0 / 6.0)), "a port grows at its upper end")
	_check(chart.in_gap(0, 14.0) and not chart.in_gap(0, 16.0), "a move leaves a gap that ends on its beat")
	_check(is_equal_approx(chart.target(0, "slider", 14.0), (0.5 + 4.0 / 6.0) * 0.5), "a move is halfway at its middle")
	_check(PlayDial.on_rim(0, 0.5, 1.0).is_equal_approx(Vector2(-1, 0)) and PlayDial.on_rim(1, 0.5, 1.0).is_equal_approx(Vector2(1, 0)), "decks mirror each other")


func _test_judging() -> void:
	for case in [[0.0, true], [0.3, true], [-0.3, true], [0.4, false], [-0.4, false]]:
		var chart := _sample([], [{pace = 0, beat = 8, deck = 1}])
		var controls := Controls.new()
		var session := Session.new(chart, controls)
		session.update(7.0, FRAME)
		controls.decks[1].struck = true
		session.update(8.0 + case[0], FRAME)
		controls.decks[1].struck = false
		session.update(9.0, FRAME)
		_check((session.strikes[chart.strikes[0]] == Session.Line.CAUGHT) == case[1], "a press %.1f beats off is a hit: %s" % case)
	var chart := _sample([])
	chart.hits[0] = {"drums": {4.0: true, 6.0: true}}
	var controls := Controls.new()
	var session := Session.new(chart, controls)
	session.update(5.0, FRAME)
	controls.decks[0].knob = 2
	session.update(7.0, FRAME)
	_check(session.lines[0] == {4.0: Session.Line.CAUGHT, 6.0: Session.Line.MISSED}, "a line needs the matching knob")
	controls.decks[0].show(Segments.Port.new(6, 3, 3))
	_check(is_zero_approx(session.overlap(0)), "a port on the wrong stems does not match")
	_check(session.stem_open(0, 2) == 1.0 and session.stem_open(0, 0) == 0.0, "the port decides which stems are heard")


func _test_controls() -> void:
	var controls := PlayerControls.new()
	controls.reset(_sample([]))
	var press := InputEventJoypadButton.new()
	press.pressed = true
	press.button_index = JOY_BUTTON_DPAD_RIGHT
	controls.note(press)
	press.button_index = JOY_BUTTON_RIGHT_STICK
	controls.note(press)
	controls.poll(0.0, FRAME)
	_check(controls.decks[0].knob == 2 and controls.decks[1].struck and not controls.decks[0].struck, "buttons reach the right deck")
	controls.poll(0.0, FRAME)
	_check(controls.decks[0].knob == 2 and not controls.decks[1].struck, "a press counts once")
	_test_stick()
	_test_board()
	_test_turntables()


class FakeLine extends RefCounted:
	var linked := true
	var answer := PackedByteArray()
	var sent: Array[PackedByteArray] = []
	func status() -> PackedByteArray: return answer
	func send(bytes: PackedByteArray) -> void: sent.append(bytes)
	func is_linked() -> bool: return linked


## The bytes are the ones the Pico's firmware expects, see firmware/pico/src/pc_protocol.h.
func _test_turntables() -> void:
	if OS.get_name() == "Windows":
		_check(ClassDB.class_exists("BoardHid"), "the USB line to the board loads")
		var real := Turntables.new()
		real.connect_board()
		OS.delay_msec(200)
		_check(not real.is_linked(), "it looks for a board and finds none")
		real.disconnect_board()
	var tables := Turntables.new()
	tables.spin()
	tables.update()
	_check(not tables.shake(0, Turntables.STRIKE), "no board, so the gamepad rumbles")
	var line := FakeLine.new()
	tables.connect_board(line)
	tables.speed = 0.5
	tables.change_speed(-100)
	_check(tables.speed == Turntables.MIN_SPEED, "platters never stop and turn into springs")
	tables.speed = 0.5
	_check(tables.resistance == 0.0, "platters start with the feel tuned into the STM32")
	tables.resistance = 0.25
	tables.update()
	_check(line.sent.is_empty(), "nothing is sent before a level starts")
	tables.spin()
	_run_turntables(tables, Turntables.OFF_MS / 2)
	_check(not line.sent.is_empty() and line.sent.all(func(bytes: PackedByteArray) -> bool: return bytes[5] == 0), "the STM32 hears off before on")
	_run_turntables(tables, Turntables.OFF_MS)
	line.sent.clear()
	OS.delay_msec(Turntables.SEND_EVERY_MS)
	tables.update()
	_check(line.sent.size() == 1 and line.sent[0].size() == 64, "a spinning board gets messages")
	_check(line.sent[0].hex_encode().begins_with("e0444a010102010000003f0000803e" + "0000000000000000"), "header, motors on, left platter")
	_check(line.sent[0].decode_float(27) == 0.5 and line.sent[0][26] == 1, "right platter")
	tables.clicks = 3
	OS.delay_msec(Turntables.SEND_EVERY_MS)
	tables.update()
	_check(line.sent[-1][6] == 0x31 and line.sent[-1][26] == 0x31, "a click at every third of a turn")
	tables.feel = [Turntables.Feel.BY_HAND, Turntables.Feel.SPIN]
	OS.delay_msec(Turntables.SEND_EVERY_MS)
	tables.update()
	_check(line.sent[-1][6] == 0x32 and line.sent[-1].decode_float(7) == 0.0, "a platter in play is turned by hand")
	_check(line.sent[-1][26] == 0x01 and line.sent[-1].decode_float(27) == 0.5, "and the other one only spins")
	for case in [[3, 1.3], [100, Turntables.MAX_CLICK], [-100, Turntables.MIN_CLICK]]:
		tables.change_click_strength(case[0])
		OS.delay_msec(Turntables.SEND_EVERY_MS)
		tables.update()
		_check(is_equal_approx((line.sent[-1][5] >> 2) / 20.0, case[1]) and line.sent[-1][5] & 3 == BoardMessage.ENABLE_MOTORS, "clicks %.1f as strong as tuned" % case[1])
		line.sent.remove_at(1)
	var kept := ConfigFile.new()
	tables.write_settings(kept)
	tables.click_strength = 1.0
	var again := Turntables.new()
	again.use_settings(kept)
	_check(is_equal_approx(again.click_strength, Turntables.MIN_CLICK), "the click strength is remembered")
	tables.feel = [Turntables.Feel.SPIN_UNTIL_HELD, Turntables.Feel.SPIN_UNTIL_HELD]
	tables.clicks = 0
	line.sent.remove_at(1)
	line.sent.remove_at(1)
	OS.delay_msec(Turntables.SEND_EVERY_MS)
	tables.update()
	line.sent.remove_at(1)
	tables.update()
	_check(line.sent.size() == 1, "messages are spaced out")
	OS.delay_msec(Turntables.SEND_EVERY_MS)
	_check(tables.shake(1, Turntables.STRIKE), "a board shakes its platter")
	tables.update()
	var shaken: PackedByteArray = line.sent[-1]
	_check(shaken[25] == 0 and shaken[45] != 0, "only the platter that hit shakes")
	_check(is_equal_approx(shaken.decode_float(35), Turntables.STRIKE[0]) and shaken.decode_float(39) == Turntables.STRIKE[1] and shaken.decode_u16(43) == Turntables.STRIKE[2], "how it shakes")
	tables.stop()
	_check(line.sent[-1].slice(5) == PackedByteArray(range(59).map(func(_i: int) -> int: return 0)), "stopping is all zeros")
	var count := line.sent.size()
	OS.delay_msec(Turntables.SEND_EVERY_MS)
	tables.update()
	_check(line.sent.size() == count, "a stopped board is left alone")
	tables.motors = false
	tables.spin()
	tables.update()
	_check(line.sent.size() == count and not tables.shake(0, Turntables.STRIKE), "motors can be switched off")
	tables.motors = true
	line.linked = false
	tables.spin()
	_check(not tables.shake(0, Turntables.STRIKE), "an unplugged board leaves it to the gamepad")
	tables.stop()
	line.linked = true
	_test_hum(tables, line)
	_test_restart(tables, line)
	_test_log(tables, line)


## A platter hums while its port cuts the lasers, and a hit stands out from that.
func _test_hum(tables: Turntables, line: FakeLine) -> void:
	tables.spin()
	_run_turntables(tables, Turntables.OFF_MS + 50)
	line.sent.clear()
	tables.hum(0, true)
	_run_turntables(tables, 600)
	var started := {}
	for bytes in line.sent:
		started[bytes[25]] = true
	_check(started.size() == 3, "a hum is renewed before it ends")
	_check(line.sent.all(func(bytes: PackedByteArray) -> bool: return is_equal_approx(bytes.decode_float(15), Turntables.HUM[0]) and bytes.decode_u16(23) == Turntables.HUM_MS), "and never gets weaker")
	_check(line.sent[-1].decode_float(35) == 0.0, "the other platter keeps still")
	tables.shake(0, Turntables.STRIKE)
	_run_turntables(tables, Turntables.STRIKE[2] - 40)
	_check(is_equal_approx(line.sent[-1].decode_float(15), Turntables.STRIKE[0]), "a hit interrupts it")
	_check(Turntables.STRIKE[0] > Turntables.HUM[0] * 2.0, "and is much harder")
	_run_turntables(tables, 100)
	_check(is_equal_approx(line.sent[-1].decode_float(15), Turntables.HUM[0]), "then it goes on")
	tables.hum(0, false)
	_run_turntables(tables, 40)
	_check(line.sent[-1].decode_float(15) == 0.0, "it stops with the lasers")
	tables.stop()


## Motors that stopped by themselves wait for the player.
func _test_restart(tables: Turntables, line: FakeLine) -> void:
	const NEITHER: Array[bool] = [false, false]
	line.answer = _board_answer(BoardStatus.NEEDS_RESTART, BoardStatus.NEEDS_RESTART)
	tables.spin()
	_run_turntables(tables, Turntables.OFF_MS + 50)
	_check(tables.stopped() == NEITHER, "motors get a moment to start")
	line.answer = _board_answer(BoardStatus.MOTOR_ON, BoardStatus.MOTOR_ON)
	_run_turntables(tables, Turntables.ANSWER_MS)
	_check(tables.stopped() == NEITHER, "running motors need nothing")
	line.answer = _board_answer(BoardStatus.NEEDS_RESTART, BoardStatus.MOTOR_ON)
	_check(tables.stopped() == ([true, false] as Array[bool]), "a fault on the left is noticed")
	line.sent.clear()
	_run_turntables(tables, 200)
	tables.change_resistance(1)
	tables.spin()
	_run_turntables(tables, 50)
	_check(line.sent.all(func(bytes: PackedByteArray) -> bool: return bytes[5] == BoardMessage.ENABLE_MOTORS), "it is never restarted by itself")
	line.sent.clear()
	tables.toggle()
	_run_turntables(tables, 60)
	_check(tables.motors and line.sent.size() > 1 and line.sent.all(func(bytes: PackedByteArray) -> bool: return bytes[5] == 0), "M says off for at least 50 ms")
	line.answer = _board_answer(BoardStatus.MOTOR_ON, BoardStatus.MOTOR_ON)
	_run_turntables(tables, Turntables.OFF_MS)
	_check(line.sent[-1][5] == BoardMessage.ENABLE_MOTORS and tables.stopped() == NEITHER, "then on again")
	_test_stutter(tables, line)
	OS.delay_msec(Turntables.STUTTER_MS)
	line.sent.clear()
	_run_turntables(tables, 200)
	_check(line.sent.size() == 1 and line.sent[0][5] == 0 and tables.stopped() == ([true, true] as Array[bool]), "after a freeze both wait for the player")
	tables.stop()
	tables.spin()
	_run_turntables(tables, Turntables.OFF_MS + 50)
	_check(line.sent[-1][5] == BoardMessage.ENABLE_MOTORS, "pausing and resuming restarts them too")
	line.linked = false
	_run_turntables(tables, 20)
	line.linked = true
	_check(tables.stopped() == ([true, true] as Array[bool]), "so does a board that was unplugged")
	tables.stop()
	_check(tables.stopped() == NEITHER, "nothing to say while nobody plays")
	_check(not BoardStatus.new(PackedByteArray()).is_known(), "no answer is no news")


## After a short stutter the motors start again, but never after a fault. They run before and after.
func _test_stutter(tables: Turntables, line: FakeLine) -> void:
	const NEITHER: Array[bool] = [false, false]
	const BOTH: Array[bool] = [true, true]
	var running := line.answer
	OS.delay_msec(Turntables.SILENCE_MS)
	line.sent.clear()
	_run_turntables(tables, Turntables.OFF_MS / 2)
	_check(line.sent.size() > 1 and line.sent.all(func(bytes: PackedByteArray) -> bool: return bytes[5] == 0), "after a stutter the STM32 hears off first")
	_run_turntables(tables, Turntables.OFF_MS)
	_check(line.sent[-1][5] == BoardMessage.ENABLE_MOTORS and tables.stopped() == NEITHER, "then the motors start again")
	line.answer = _board_answer(BoardStatus.NEEDS_RESTART, BoardStatus.NEEDS_RESTART)
	OS.delay_msec(Turntables.SILENCE_MS)
	_run_turntables(tables, Turntables.OFF_MS + 50)
	_check(line.sent[-1][5] == BoardMessage.ENABLE_MOTORS, "also when stutters follow each other")
	_run_turntables(tables, Turntables.ANSWER_MS)
	OS.delay_msec(Turntables.SILENCE_MS)
	line.sent.clear()
	_run_turntables(tables, 200)
	_check(line.sent.size() == 1 and line.sent[0][5] == 0 and tables.stopped() == BOTH, "a motor that had stopped before keeps waiting")
	line.answer = running
	tables.toggle()
	_run_turntables(tables, Turntables.OFF_MS + 50)
	OS.delay_msec(Turntables.SILENCE_MS)
	tables.update()
	line.answer = running.duplicate()
	line.answer.encode_u32(BoardStatus.ERRORS_AT + 4, 1)
	line.sent.clear()
	_run_turntables(tables, 200)
	_check(line.sent.all(func(bytes: PackedByteArray) -> bool: return bytes[5] == 0) and tables.stopped() == BOTH, "so does one that fails during the stutter")
	line.answer = running
	tables.toggle()
	_run_turntables(tables, Turntables.OFF_MS + 50)
	OS.delay_msec(Turntables.SILENCE_MS)
	tables.update()
	line.linked = false
	tables.update()
	line.linked = true
	_check(tables.stopped() == BOTH, "and one whose cable is pulled during it")
	tables.toggle()
	_run_turntables(tables, Turntables.OFF_MS + 50)


## The log tells why a platter stands still.
func _test_log(tables: Turntables, line: FakeLine) -> void:
	var path := OS.get_cache_dir().path_join("druse-test-log.txt")
	var log_ := PlayLog.new(path)
	var picture := func() -> String: return "picture"
	line.answer = _board_answer(BoardStatus.MOTOR_ON, BoardStatus.MOTOR_ON)
	tables.stop()
	tables.spin()
	for i in 2:
		_run_turntables(tables, Turntables.OFF_MS + 50)
		log_.follow(0.016, tables, picture)
	line.answer = _board_answer(BoardStatus.MOTOR_ON | BoardStatus.HELD, BoardStatus.MOTOR_ON)
	log_.follow(0.2, tables, picture)
	log_.follow(5.0, tables, picture)
	tables.stop()
	log_ = null
	var words := FileAccess.get_file_as_string(path)
	_check(words.count("game: motors running") == 2, "the log has a line per change")
	_check("left in the hand   right motor on" in words, "and tells a hold from a fault")
	_check("stutter: 200 ms" in words and "longest frame 5000 ms, picture" in words, "and how smoothly the game ran")
	DirAccess.remove_absolute(path)


func _run_turntables(tables: Turntables, milliseconds: int) -> void:
	var end := Time.get_ticks_msec() + milliseconds
	while Time.get_ticks_msec() <= end:
		tables.update()
		OS.delay_msec(4)


func _board_answer(left: int, right: int) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(64)
	bytes[0] = BoardMessage.REPORT
	bytes[1] = 0x44
	bytes[2] = 0x4A
	bytes[3] = BoardStatus.VERSION
	bytes[4] = BoardStatus.STM32_ALIVE
	bytes[BoardStatus.PLATTER_FLAGS_AT] = BoardStatus.ONLINE | left
	bytes[BoardStatus.PLATTER_FLAGS_AT + 1] = BoardStatus.ONLINE | right
	return bytes


## A thumbstick springs back, so what it set must stay.
func _test_stick() -> void:
	_check(PlayerControls.shape(Vector2(0.3, -0.35)) == Vector2.ZERO, "a resting stick does nothing")
	_check(PlayerControls.shape(Vector2(0.9, 0.5)).y == 0.0, "a slightly tilted stick only turns")
	var tilted := PlayerControls.shape(Vector2(0.7, 0.7))
	_check(tilted.x > 0.0 and tilted.y > 0.0, "a diagonal stick does both")
	var controls := PlayerControls.new()
	controls.reset(_sample([])) # six segments, both decks on the lowest three
	for push in [[Vector2(1, 0), [1, 3], [0, 3]], [Vector2(-1, 0), [0, 3], [1, 3]], [Vector2(0, 1), [0, 4], [1, 4]], [Vector2(0, -1), [0, 3], [1, 3]]]:
		for step in 5:
			controls.read_stick(0, push[0], 0.0, FRAME)
			controls.read_stick(1, push[0], 0.0, FRAME)
		for step in 5:
			controls.read_stick(0, Vector2.ZERO, 0.0, FRAME)
			controls.read_stick(1, Vector2.ZERO, 0.0, FRAME)
		var there := [_port(controls, 0), _port(controls, 1)]
		_check(there == push.slice(1), "a short push to %s is one step, right is clockwise: %s" % [push[0], there])
	for step in 60:
		controls.read_stick(0, Vector2(1, 0), 0.0, FRAME)
	_check(_port(controls, 0) == [3, 3], "a long push goes on until the whole port is at the end")
	for step in 5:
		controls.read_stick(0, Vector2(0, 1), 0.0, FRAME)
	_check(_port(controls, 0) == [2, 4], "at the top it moves down to grow")
	for step in 5:
		controls.read_stick(0, Vector2(0, -1), 0.0, FRAME)
	_check(_port(controls, 0) == [2, 3], "and loses its upper end again")


## The board's slider and knob stay where they are put; its turntable tells its angle.
func _test_board() -> void:
	var controls := PlayerControls.new(true)
	controls.reset(_sample([]))
	for case in [[-1.0, 1], [-0.3, 2], [0.3, 3], [1.0, 4]]:
		controls.read_board(0, Vector2(0.0, case[0]), 0, 0.0)
		_check(_port(controls, 0) == [0, case[1]], "slider at %.1f makes the port %d wide" % case)
	controls.read_board(0, Vector2(0, 1), 1, 0.0)
	_check(controls.decks[0].knob == 2, "knob held right is high")
	controls.read_board(0, Vector2(0, 1), 0, 0.0)
	_check(controls.decks[0].knob == 1, "knob in the middle is medium")
	_test_platter()
	_test_board_start()
	_test_shaky_board()


## Turns a platter to an angle, in 256ths of a turn, over some frames.
func _turn(controls: PlayerControls, deck: int, from: int, to: int, frames := 10) -> void:
	for step in frames + 1:
		var reading := posmod(roundi(lerpf(from, to, step / float(frames))), 256)
		controls.read_board(deck, Vector2(reading / 127.5 - 1.0, -1.0), 0, 0.0)


## Every eighth of a turn is one segment, wherever the platter is and at every pace.
func _test_platter() -> void:
	for case in [[128, 158, 0], [128, 160, 1], [128, 128 + 94, 2], [128, 128 + 96, 3], [240, 240 + 64, 2], [10, 10 + 256, 5]]:
		var controls := PlayerControls.new(true)
		controls.reset(_sample([]))
		_turn(controls, 0, case[0], case[1])
		_check(_port(controls, 0) == [case[2], 1], "turning from %d to %d moves %d segments: %s" % (case + [_port(controls, 0)]))
		_turn(controls, 0, case[1], case[0])
		_check(_port(controls, 0)[0] <= maxi(case[2] - (case[1] - case[0]) / 32, 0) + 1, "and back again")
	var controls := PlayerControls.new(true)
	controls.reset(_sample([]))
	_turn(controls, 1, 128, 64)
	_check(_port(controls, 1) == [2, 1], "the right deck is mirrored")
	_turn(controls, 1, 64, 40)
	_turn(controls, 1, 40, 40, 40)
	_check(_port(controls, 1) == [2, 1], "the hand may rest in the middle of an eighth")
	_turn(controls, 1, 40, 64, 1)
	_turn(controls, 1, 64, 40)
	_check(_port(controls, 1) == [2, 1], "the board takes an unfinished eighth back")
	controls.let_go()
	_turn(controls, 1, 200, 200)
	_check(_port(controls, 1) == [2, 1], "turning in the pause moves nothing")
	_turn(controls, 1, 200, 200 - 256 * 2, 60)
	_check(_port(controls, 1) == [5, 1], "it stops at the end")
	_turn(controls, 1, 200, 232)
	_check(_port(controls, 1) == [4, 1], "and comes back with the first eighth")


## Before the first beat the slider goes to its place without leaving the port shifted.
func _test_board_start() -> void:
	for case in [[-2.0, 4], [2.0, 2]]:
		var chart := _sample([])
		chart.starts[0].wheel = 4.0 / 6.0
		var controls := PlayerControls.new(true)
		controls.reset(chart)
		controls.read_board(0, Vector2(0, 1), 0, case[0])
		_check(_port(controls, 0) == [2, 4], "a wide port has to fit")
		controls.read_board(0, Vector2(0, -0.3), 0, case[0])
		_check(_port(controls, 0)[1] == 2 and _port(controls, 0)[0] == (case[1] if case[0] > 0.0 else 3), "slider moved at beat %.0f: %s" % [case[0], _port(controls, 0)])


## Nobody touches anything, but every reading shakes: nothing may move.
func _test_shaky_board() -> void:
	seed(7)
	for slider in 41: # also exactly on the edges between two widths
		var controls := PlayerControls.new(true)
		controls.reset(_sample([]))
		var at := slider / 20.0 - 1.0
		controls.read_board(0, Vector2(0, at), 0, 0.0)
		var changes := 0
		var before := _port(controls, 0)
		for step in 600:
			controls.read_board(0, Vector2(randf_range(-0.05, 0.05), at + randf_range(-0.05, 0.05)), 0, 0.0)
			var now := _port(controls, 0)
			changes += int(now != before)
			before = now
		_check(changes <= 1, "a shaking board left alone stays put, slider at %.2f: %d changes" % [at, changes])


## [lowest segment, how many] of a deck's port, out of six.
func _port(controls: Controls, deck: int) -> Array:
	var hand := controls.decks[deck]
	return [roundi(hand.low() * 6), roundi(hand.slider * 6)]


func _test_segments() -> void:
	for level in LevelList.all(true):
		for pace in 3:
			var chart := Chart.load_file(level.path, pace)
			var title := "%s, %s" % [level.id, DialText.PACES[pace]]
			var count: int = [4, 6, 8][pace]
			var whole := chart.segments == count
			var inside := true
			var possible := true
			for move in chart.moves:
				if move.control == "knob":
					continue
				var open := chart.opening(move.deck, move.end)
				for value: float in [move.from, move.to, open.x, open.y]:
					whole = whole and absf(value * count - roundf(value * count)) < 0.001
				inside = inside and open.x >= 0.0 and chart.target(move.deck, "wheel", move.end) + chart.target(move.deck, "slider", move.end) < 1.001
				if move.control == "wheel":
					var eighths := roundi(absf(move.to - move.from) * count)
					possible = possible and eighths <= 4 and (eighths == 1 or eighths * 0.199 < chart.seconds(move.end - move.start))
			_check(whole, "%s: every port is on whole segments" % title)
			_check(inside, "%s: no port hangs over an end of the rim" % title)
			_check(possible, "%s: a hand can make every turn" % title)
			_check(_by_hand(chart), "%s: every port can be reached with the turntable and slider alone" % title)
	var opened := _sample([_move(0, "slider", 0.0, 2.0), _move(0, "slider", 0.5)])
	_check(opened.closed(0, 8.0) and opened.target(0, "slider", 16.0) == 0.5, "a closed deck stays closed until it opens")


## Does what each move asks for, and nothing else.
func _by_hand(chart: Chart) -> bool:
	for deck in 2:
		var port := Controls.start_port(chart, deck)
		var own := chart.moves.filter(func(m: Chart.Move) -> bool: return m.deck == deck and m.control != "knob")
		own.sort_custom(func(a: Chart.Move, b: Chart.Move) -> bool: return a.end < b.end or (a.end == b.end and a.control < b.control))
		for move: Chart.Move in own:
			if move.control == "wheel":
				port.turn(roundi((move.to - move.from) * port.count))
			else:
				port.resize(roundi(move.to * port.count))
			var others := chart.moves.any(func(m: Chart.Move) -> bool: return m != move and m.deck == deck and m.control != "knob" and m.start < move.end and m.end >= move.end)
			if not others and port.low != roundi(chart.target(deck, "wheel", move.end) * port.count):
				return false
	return true


func _test_arrivals() -> void:
	for case in [[0.75, 1], [0.25, 0]]:
		var chart := _sample([_move(0, "wheel", 0.75)])
		var controls := Controls.new()
		var session := Session.new(chart, controls)
		var heard: Array[float] = []
		session.arrived.connect(func(_deck: int, _control: String) -> void: heard.append(session.beat))
		controls.decks[0].show(Segments.Port.new(6, 3 if case[1] else 0, 3))
		for step in 200:
			session.update(14.0 + step * 0.02, FRAME)
		_check(heard.size() == case[1] and (heard.is_empty() or absf(heard[0] - 16.0) < 0.03), "a move that is done in time sounds once, on its beat: %s" % [heard])


func _test_strays() -> void:
	for both in [true, false]:
		var session := Session.new(_sample([_move(0, "wheel", 0.75), _move(1, "wheel", 0.75)]), Controls.new(), both)
		var heard := []
		session.arrived.connect(func(deck: int, _control: String) -> void: heard.append([deck, true]))
		session.strayed.connect(func(deck: int, _control: String) -> void: heard.append([deck, false]))
		session.update(16.0, FRAME)
		session.update(18.0, FRAME)
		_check(heard == ([[0, false], [1, false]] if both else [[0, false]]), "a missed move is told once, and only for the player's decks: %s" % [heard])


func _test_mixer() -> void:
	var chart := _sample([_move(0, "wheel", 0.75)])
	var session := Session.new(chart, Controls.new())
	session.controls.decks[0].slider = 0.0
	session.update(20.0, FRAME)
	_check(Session.port_open(session.written.decks[0], 2) == 1.0 and session.stem_open(0, 2) == 0.0, "the music follows the chart, whatever the player does")
	_check(StemMixer.stem_gain(0.0) == 0.0 and StemMixer.stem_gain(1.0) == 1.0, "a stem goes from silent to full")


## Follows the chart a tenth of a second late, like a person reacting.
class LateControls extends AutoControls:
	func poll(beat: float, delta: float) -> void:
		super.poll(beat - 0.1 * _chart.bpm / 60.0, delta)
