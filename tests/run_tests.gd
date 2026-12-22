extends SceneTree
## Run: godot --headless --path . -s tests/run_tests.gd

var _failures := 0
var _checks := 0


func _init() -> void:
	var level := MixScript.load_file("res://levels/transition_test.json")
	_test_level(level)
	_test_mixer_curves()
	_test_scoring(level)
	_test_stick()
	print("%d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("FAIL: ", what)


func _test_level(level: MixScript) -> void:
	for lane in MixScript.LANES:
		_check(level.lanes.has(lane), "level has lane " + lane)
		var previous := -1.0
		for point in level.lanes[lane]:
			_check(point[0] > previous, lane + " points are in order")
			_check(point[1] >= 0.0 and point[1] <= 1.0, lane + " value in range")
			previous = point[0]
	_check(is_equal_approx(level.value_at("crossfader", 40), 0.25), "fade interpolates")
	_check(level.value_at("bass_a", 64) == 0.0 and level.value_at("bass_b", 64) == 1.0, "bass swaps on the phrase")
	for path in [level.track_a, level.track_b]:
		_check(ResourceLoader.exists(path), "track exists: " + path)
		if ResourceLoader.exists(path):
			var stream: AudioStream = load(path)
			_check(stream.get_length() >= level.beats_to_seconds(level.length_beats) - 0.05, "track is long enough: " + path)


func _test_mixer_curves() -> void:
	_check(DeckMixer.deck_gain(0, true) == 1.0 and DeckMixer.deck_gain(0, false) == 0.0, "fader left is deck A")
	_check(is_zero_approx(DeckMixer.deck_gain(1, true)) and DeckMixer.deck_gain(1, false) == 1.0, "fader right is deck B")
	_check(is_equal_approx(DeckMixer.deck_gain(0.5, true), 1.0) and is_equal_approx(DeckMixer.deck_gain(0.5, false), 1.0), "centre plays both")
	_check(is_equal_approx(DeckMixer.bass_cutoff(1), 20.0) and is_equal_approx(DeckMixer.bass_cutoff(0), 260.0), "bass kill range")
	_check(is_equal_approx(DeckMixer.sweep_cutoff(0), 20.0) and is_equal_approx(DeckMixer.sweep_cutoff(1), 5000.0), "sweep range")


func _play(level: MixScript, input: DjInput) -> MoveScorer:
	var scorer := MoveScorer.new(level)
	var delta := 1.0 / 60.0
	var beat := 0.0
	while beat < level.length_beats:
		if input is ScriptInput:
			input.beat = beat
		input.poll(delta)
		scorer.update(beat, delta, input)
		beat += level.seconds_to_beats(delta)
	return scorer


func _test_scoring(level: MixScript) -> void:
	_check(is_equal_approx(_play(level, ScriptInput.new(level)).total_score(), 1.0), "perfect play scores 100%")
	var idle := DjInput.new()
	idle.reset(0, 1, 0)
	var idle_score := _play(level, idle).total_score()
	_check(idle_score < 0.5, "doing nothing scores under 50%% (got %.2f)" % idle_score)


func _test_stick() -> void:
	_check(GamepadInput.shape_stick(0.1) == 0.0, "stick deadzone")
	_check(is_equal_approx(GamepadInput.shape_stick(-1.0), -1.0), "full stick")
	_check(absf(GamepadInput.shape_stick(0.4)) < 0.15, "fine control near centre")
