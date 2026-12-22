extends SceneTree
## Run: godot --headless --path . -s tests/run_tests.gd

var _failures := 0
var _checks := 0


func _init() -> void:
	var level := MixScript.load_file("res://levels/transition_test.json")
	_test_scripts_compile()
	_test_level(level)
	_test_rules(level)
	_test_mixer_curves()
	_test_drift(level)
	_test_scoring(level)
	_test_bump_timing(level)
	_test_input()
	print("%d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("FAIL: ", what)


func _test_scripts_compile() -> void:
	for path in ["res://src/game/main.gd", "res://src/game/highway_view.gd", "res://src/audio/deck_mixer.gd"]:
		var script: GDScript = load(path)
		_check(script != null and script.can_instantiate(), "compiles: " + path)
	_check(load("res://src/game/main.tscn") != null, "main scene loads")


func _test_level(level: MixScript) -> void:
	for lane in MixScript.LANES + MixScript.AUTOMATION:
		_check(level.lanes.has(lane), "level has lane " + lane)
		var ordered := true
		var in_range := true
		var previous := -1.0
		for point in level.lanes[lane]:
			ordered = ordered and point[0] > previous
			in_range = in_range and point[1] >= 0.0 and point[1] <= 1.0
			previous = point[0]
		_check(ordered, lane + " points are in order")
		_check(in_range, lane + " values are in range")
	for deck in DjInput.DECKS:
		var playable := true
		for bump in level.bumps[deck]:
			playable = playable and level.is_active(deck, bump) and is_equal_approx(fmod(bump * 2.0, 1.0), 0.0)
		_check(playable, "bumps on deck %s are on a live tile and on the 8th-note grid" % deck)
		_check(level.bumps[deck].size() > 10, "deck %s has bumps" % deck)
	_check(level.value_at("bass_a", 64) == 0.0 and level.value_at("bass_b", 64) == 1.0, "bass is swapped on the drop")
	for path in [level.track_a, level.track_b]:
		_check(ResourceLoader.exists(path), "track exists: " + path)
		if ResourceLoader.exists(path):
			_check(load(path).get_length() >= level.beats_to_seconds(level.length_beats), "track is long enough: " + path)


func _test_rules(level: MixScript) -> void:
	var problems := LevelRules.problems(level)
	_check(problems.is_empty(), "level follows the two-changes rule: %s" % [problems.slice(0, 3)])
	var all := LevelRules.changes(level)
	var one_per_hand := true
	for change in all:
		for deck in DjInput.DECKS:
			for beat in [change["start"], change["start"] + 0.001]:
				one_per_hand = one_per_hand and LevelRules.changing_at(all, beat, deck).size() <= 1
	_check(one_per_hand, "each deck needs only one hand")
	var no_ghosts := true
	for change in all:
		no_ghosts = no_ghosts and (change["what"].begins_with("slider") or level.is_active(change["deck"], change["start"]))
	_check(no_ghosts, "nothing changes on a silent deck")
	# The rule itself: two moves plus a press is too many, a press at the start is not.
	var flat := [[0, 0.5]]
	var move := [[0, 0.0], [4, 0.0], [8, 1.0]]
	var sample := {
		"bpm": 120, "length_beats": 16, "gap_beats": [[0, 1]], "automation": {},
		"lanes": {"wheel_a": move, "slider_a": flat, "tempo_a": flat, "wheel_b": move, "slider_b": flat, "tempo_b": flat},
		"bumps": {"a": [4], "b": []},
	}
	_check(LevelRules.problems(MixScript.from_dict(sample)).is_empty(), "a press may start a change")
	sample["bumps"] = {"a": [6], "b": []}
	_check(LevelRules.problems(MixScript.from_dict(sample)).size() == 1, "two moves and a press break the rule")
	sample["bumps"] = {"a": [], "b": []}
	sample["lanes"]["slider_a"] = move
	_check(not LevelRules.problems(MixScript.from_dict(sample)).is_empty(), "three moves break the rule")
	sample["lanes"]["slider_a"] = [[0, 0.0], [8.5, 0.0], [9, 1.0]]
	_check(LevelRules.problems(MixScript.from_dict(sample)).size() == 1, "changes closer than the gap break the rule")


func _test_drift(level: MixScript) -> void:
	var input := DjInput.new()
	var session := GameSession.new(level, input)
	input.decks["a"].tempo = 0.8
	for i in 60:
		session.update(10.0, 1.0 / 60.0)
	_check(session.drift["a"] > 0.03 and session.drift["b"] == 0.0, "a fast deck runs ahead")
	input.decks["a"].tempo = 0.5
	for i in 180:
		session.update(10.0, 1.0 / 60.0)
	_check(session.drift["a"] == 0.0, "fixing the tempo brings the deck back into sync")
	_check(DeckMixer.bend(0.0) == 1.0 and DeckMixer.bend(0.05) > 1.0 and DeckMixer.bend(-0.05) < 1.0, "decks bend towards their target")


func _test_mixer_curves() -> void:
	_check(DeckMixer.slider_gain(0) == 0.0 and DeckMixer.slider_gain(1) == 1.0, "slider range")
	_check(is_equal_approx(DeckMixer.bass_cutoff(1), 20.0) and is_equal_approx(DeckMixer.bass_cutoff(0), 260.0), "bass range")
	_check(is_equal_approx(DeckMixer.sweep_cutoff(0), 20.0) and is_equal_approx(DeckMixer.sweep_cutoff(1), 5000.0), "sweep range")
	_check(is_equal_approx(DeckMixer.muffle_cutoff(0.05), 18000.0) and is_equal_approx(DeckMixer.muffle_cutoff(0.5), 700.0), "off-tile deck is muffled")


func _play(level: MixScript, input: DjInput) -> GameSession:
	var session := GameSession.new(level, input)
	var delta := 1.0 / 60.0
	var beat := 0.0
	while beat < level.length_beats:
		if input is AutoInput:
			input.beat = beat
		session.update(beat, delta)
		beat += level.seconds_to_beats(delta)
	return session


func _test_scoring(level: MixScript) -> void:
	var perfect := _play(level, AutoInput.new(level))
	_check(is_equal_approx(perfect.total_score(), 1.0), "perfect play scores 100%")
	var idle := _play(level, DjInput.new())
	_check(idle.total_score() < 0.5, "doing nothing scores under 50%% (got %.2f)" % idle.total_score())
	_check(idle.part_score("bumps") == 0.0, "doing nothing hits no bumps")


func _test_bump_timing(level: MixScript) -> void:
	var bump: float = level.bumps["a"][0]
	for case in [[0.0, "hit"], [0.25, "hit"], [-0.25, "hit"], [0.5, "miss"], [-0.5, "miss"]]:
		var input := DjInput.new()
		var session := GameSession.new(level, input)
		session.update(bump - 0.6, 0.01)
		input.decks["a"].pressed = true
		session.update(bump + case[0], 0.01)
		input.decks["a"].pressed = false
		session.update(bump + 0.6, 0.01)
		_check(session.bump_results["a"].get(bump) == case[1], "press %.2f beats off is a %s" % case)


func _test_input() -> void:
	_check(GamepadInput.shape_stick(0.05) == 0.0, "stick deadzone")
	_check(is_equal_approx(GamepadInput.shape_stick(-1.0), -1.0), "full stick")
	var pad := GamepadInput.new()
	var turned := 0.0
	for i in 5:
		turned += pad.knob_turn("k", 1.0, 0.01)
	_check(is_equal_approx(turned, GamepadInput.KNOB_STEP), "a tap turns a knob one step")
	for i in 100:
		turned += pad.knob_turn("k", 1.0, 0.01)
	_check(turned > GamepadInput.KNOB_STEP * 5.0, "holding keeps turning the knob")
	var input := DjInput.new()
	input.set_value("tempo_b", 0.4)
	_check(is_equal_approx(input.get_value("tempo_b"), 0.4) and input.decks["a"].tempo == 0.5, "decks are independent")
