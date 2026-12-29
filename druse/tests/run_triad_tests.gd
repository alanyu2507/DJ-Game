extends SceneTree
## Run: godot --headless --path druse -s tests/run_triad_tests.gd

const FRAME := 1.0 / 60.0

var _checks := 0
var _failures := 0


func _init() -> void:
	var levels := RingChart.levels(true)
	_check(levels.size() == 3, "there are three songs")
	for level in levels:
		for i in 6:
			var pace := i % 3
			var single := i >= 3
			var chart := RingChart.load_level(level.id, pace, single)
			var title := "%s, %s, %s" % [level.id, DialText.PACES[pace], "one circle" if single else "two circles"]
			_check(chart.decks == (1 if single else 2) and chart.notes[1].is_empty() == single and chart.stretches.is_empty() == single, "%s: every circle has bars" % title)
			var problems := RingRules.problems(chart)
			_check(problems.is_empty(), "%s follows the rules:\n  %s" % [title, "\n  ".join(problems)])
			_test_mixture(chart, title)
			_test_scores(chart, title)
	_test_presses()
	_test_holds()
	_test_stick()
	_test_platter()
	_test_slider()
	_test_single()
	_test_ways()
	_test_places()
	print("%d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("FAIL: ", what)


## Every part of the board gets used, and it isn't all about the button.
func _test_mixture(chart: RingChart, title: String) -> void:
	var count := 0
	for deck in chart.decks:
		var slots := [0, 0, 0]
		var thirds := [0, 0, 0]
		var held := 0
		for note: RingChart.Note in chart.notes[deck]:
			slots[note.slot] += 1
			thirds[note.third] += 1
			held += int(note.length > 0.0)
			count += 1
		_check(slots.min() >= (5 if chart.decks == 1 else 3) and thirds.min() >= (10 if chart.decks == 1 else 7), "%s: circle %d goes everywhere: %s %s" % [title, deck, slots, thirds])
		_check(held >= (8 if chart.decks == 1 else 5), "%s: circle %d has long bars" % [title, deck])
	_check(chart.moves.size() > count * 0.6, "%s: %d moves for %d bars" % [title, chart.moves.size(), count])


func _play(chart: RingChart, controls: RingControls, off := 0) -> RingSession:
	if controls is RingAuto:
		controls.off = off
	var session := RingSession.new(chart, controls)
	var beat := -chart.song.lead_in
	while beat < chart.song.length + 1.0:
		beat += FRAME * chart.song.bpm / 60.0
		session.update(beat, FRAME)
	return session


func _test_scores(chart: RingChart, title: String) -> void:
	var perfect := _play(chart, RingAuto.new(chart))
	_check(perfect.purity() > 0.999, "%s: playing it as written is perfect, got %.3f" % [title, perfect.purity()])
	_check(absf(perfect.drift()) < 0.02, "%s: played on the beat" % title)
	_check(_play(chart, RingAuto.new(chart), 1).purity() < 0.01, "%s: a bar on the wrong third catches nothing" % title)
	# A bar that only has to be met may come to where the circle already is
	var idle := _play(chart, RingControls.new()).purity()
	_check(idle < (0.01 if chart.decks == 1 else 0.25), "%s: doing nothing scores next to nothing, got %.3f" % [title, idle])


## One bar at beat 4, at the start's height and third unless said otherwise.
func _sample(length := 0.0, slot := RingChart.START_SLOT, third := RingChart.START_THIRD) -> RingChart:
	var chart := RingChart.load_level("cheap_thrills", 0)
	chart.moves.clear()
	chart.stretches.clear()
	var note := RingChart.Note.new()
	note.beat = 4.0
	note.slot = slot
	note.third = third
	note.length = length
	chart.notes = [[note], []]
	return chart


## Plays a sample with a button that is down between two beats.
func _press(chart: RingChart, from: float, to: float, turn_at := INF) -> RingSession:
	var controls := RingControls.new()
	var session := RingSession.new(chart, controls)
	var beat := 0.0
	var was := false
	while beat < 10.0:
		beat += FRAME * chart.song.bpm / 60.0
		var ring := controls.rings[0]
		if beat >= turn_at:
			ring.turn(1)
			turn_at = INF
		ring.held = beat >= from and beat < to
		ring.struck = ring.held and not was
		was = ring.held
		session.update(beat, FRAME)
	return session


func _test_presses() -> void:
	_check(_press(_sample(), 4.0, 4.1).purity() == 1.0, "a press on the beat catches a bar")
	_check(_press(_sample(), 4.0, 4.1).clean, "and is clean")
	_check(is_equal_approx(_press(_sample(), 4.18, 4.3).purity(), 0.6), "a late press counts less")
	_check(_press(_sample(), 3.5, 3.6).purity() == 0.0, "a press far too early catches nothing")
	_check(_press(_sample(0.0, 2), 4.0, 4.1).purity() == 0.0, "at the wrong height it catches nothing")
	_check(_press(_sample(0.0, 1, 1), 4.0, 4.1).purity() == 0.0, "on the wrong third neither")
	_check(_press(_sample(0.0, 1, 1), 4.0, 4.1, 4.05).purity() > 0.5, "the turn may end just after the press")


func _test_holds() -> void:
	var whole := _press(_sample(3.0), 4.0, 7.0)
	_check(whole.purity() == 1.0 and whole.states.values() == [RingSession.State.DONE], "holding a long bar to its end")
	_check(_press(_sample(3.0), 4.0, 6.8).purity() == 1.0, "letting go a touch early is fine")
	var short := _press(_sample(3.0), 4.0, 5.0)
	_check(short.purity() < 0.7 and short.states.values() == [RingSession.State.MISSED], "letting go halfway drops it")
	_check(_press(_sample(3.0), 4.0, 7.0, 5.0).purity() < 0.7, "turning away drops it too")
	_check(whole.holding == ([null, null] as Array[RingChart.Note]), "nothing is held afterwards")


func _test_stick() -> void:
	var player := RingPlayer.new()
	player.reset(null)
	for i in 5:
		player.read_stick(0, Vector2(1, 0), FRAME)
	_check(player.rings[0].third == 1 and player.rings[0].slot == 1, "a push to the right turns one third clockwise")
	player.read_stick(0, Vector2.ZERO, FRAME)
	player.read_stick(0, Vector2(-1, 0), FRAME)
	player.read_stick(0, Vector2.ZERO, FRAME)
	player.read_stick(0, Vector2(-1, 0), FRAME)
	_check(player.rings[0].third == 2, "and it goes all the way around")
	for i in 120:
		player.read_stick(1, Vector2(0, 1), FRAME)
	_check(player.rings[1].slot == 2 and player.rings[1].third == 0, "up moves the circle up and stops at the top")
	player.read_stick(1, Vector2.ZERO, FRAME)
	player.read_stick(1, Vector2(0.3, -0.9), FRAME)
	_check(player.rings[1].slot == 1 and player.rings[1].third == 0, "a tilted push only counts one way")


func _axis(reading: int) -> float:
	return posmod(reading, 256) / 255.0 * 2.0 - 1.0


## The place of a platter decides, and going back over a click takes the bar back right there.
func _test_platter() -> void:
	var player := RingPlayer.new(true)
	player.reset(null)
	var ring := player.rings[0]
	var places: Array[int] = []
	var turn := func(from: int, to: int) -> void:
		var was := ring.third
		for reading in range(from, to, signi(to - from)):
			player.read_board(0, Vector2(_axis(reading), 0.0))
			if ring.third != was:
				was = ring.third
				places.append(posmod(reading, 256))
	player.read_board(0, Vector2(_axis(0), 0.0))
	_check(ring.third == RingChart.START_THIRD, "at its zero the platter holds the bar where it starts")
	turn.call(0, 150)
	places.clear()
	ring.turned = 0
	turn.call(150, 150 + 256 * 3 + 1)
	_check(places.size() == 9 and ring.turned == 9, "three turns of the platter are nine thirds: %s" % str(places))
	_check(absi(places[0] - 213) <= 3 and absi(places[1] - 43) <= 3 and absi(places[2] - 128) <= 3, "the bar moves at the clicks: %s" % str(places))
	var before := ring.third
	places.clear()
	turn.call(150, 220)
	turn.call(220, 200)
	turn.call(200, 220)
	turn.call(220, 200)
	_check(places.size() == 4 and ring.third == before, "forward and back over one click takes the bar forward and back: %s" % str(places))
	_check(places.all(func(place: int) -> bool: return absi(place - 213) <= 3), "at the same place both ways: %s" % str(places))
	places.clear()
	for i in 200:
		player.read_board(0, Vector2(_axis(213 + (i * 7) % 3 - 1), 0.0))
	_check(ring.third == before, "a shaky reading at a click moves nothing")
	for from in [150, 60, 240]: # whatever happened before, the same place is the same third
		player.read_board(0, Vector2(_axis(from), 0.0))
		player.let_go()
		player.read_board(0, Vector2(_axis(170), 0.0))
		_check(ring.third == before, "after a pause the place still decides, from %d" % from)


func _test_slider() -> void:
	var player := RingPlayer.new(true)
	player.reset(null)
	for pair in [[-1.0, 0], [0.0, 1], [1.0, 2]]:
		player.read_board(0, Vector2(0.0, pair[0]))
		_check(player.rings[0].slot == pair[1], "the slider at %.0f is height %d" % pair)
	var changes := 0
	var was := player.rings[0].slot
	for i in 300: # right at the edge between middle and top, with a shaky reading
		player.read_board(0, Vector2(0.0, 1.0 / 3.0 + 0.05 * sin(i * 1.7)))
		changes += int(player.rings[0].slot != was)
		was = player.rings[0].slot
	_check(changes <= 1, "a shaky slider moves nothing, got %d" % changes)


func _test_places() -> void:
	for deck in 2:
		for third in 3:
			var out := Vector2.from_angle(RingPlace.angle(deck, third))
			var next := Vector2.from_angle(RingPlace.angle(deck, third + 1))
			_check(out.cross(next) < 0.0, "the next third is clockwise")
		_check(Vector2.from_angle(RingPlace.angle(deck, 0)).x * RingPlace.side(deck) > 0.99, "the first third looks outwards")
	_check(RingPlace.HEIGHTS[1] - RingPlace.HEIGHTS[0] > RingPlace.LAND * 2.0, "circles at two heights stay apart")


## A single circle can be moved from both sides, and the slider that moved last places it.
func _test_single() -> void:
	var player := RingPlayer.new(true, true)
	player.reset(null)
	_check(player.rings[0] == player.rings[1], "both sides hold the same circle")
	player.read_board(0, Vector2(_axis(10), 0.0))
	player.read_board(1, Vector2(_axis(10), -1.0))
	_check(player.rings[0].slot == 0, "the other side's slider moves it")
	for i in 5:
		player.read_board(0, Vector2(_axis(10), 0.0))
		player.read_board(1, Vector2(_axis(10), -1.0))
	_check(player.rings[0].slot == 0, "a slider that rests leaves it alone")
	player.read_board(0, Vector2(_axis(10), 1.0))
	_check(player.rings[0].slot == 2, "until it moves")
	player.poll(0.0, RingPlayer.SETTLING)
	for reading in range(10, 140):
		player.read_board(1, Vector2(_axis(reading), -1.0))
	_check(player.rings[0].third == player._platters[1].zone and player.turning == 1, "either turntable turns it")
	player.let_go()
	player.read_board(0, Vector2(_axis(10), 1.0))
	player.read_board(1, Vector2(_axis(140), -1.0))
	_check(player.rings[0].third == player._platters[1].zone, "after a pause the one that turned last still decides")


## Two circles take turns, and when both are played, turning is all that counts.
func _test_ways() -> void:
	for level in RingChart.levels(true):
		var chart := RingChart.load_level(level.id, 1)
		var names := {}
		for stretch in chart.stretches:
			names[stretch.name] = true
		_check(names.size() == 3, "%s: is played in three ways" % level.id)
		for drop in chart.song.drops:
			_check(chart.way(0, drop) == RingChart.Way.SPIN and chart.way(1, drop) == RingChart.Way.SPIN, "%s: both turn at the drop on %d" % [level.id, drop])
	var chart := _sample(0.0, 1, 1)
	for row in [[0.0, "both"], [8.0, "right"]]:
		var stretch := RingChart.Stretch.new()
		stretch.start = row[0]
		stretch.name = row[1]
		chart.stretches.append(stretch)
	_check(_press(chart, INF, INF, 3.0).purity() == 1.0, "a turn in time catches the bar without a press")
	_check(_press(chart, INF, INF, 4.1).purity() > 0.5, "one just after it too")
	_check(_press(chart, INF, INF, 5.0).purity() == 0.0, "a late one doesn't")
	_check(_press(chart, INF, INF).purity() == 0.0, "nor does waiting")
	var controls := RingPlayer.new(true)
	controls.reset(null)
	controls.read_board(1, Vector2(0.0, 1.0))
	controls.listen(chart, 1.0, FRAME)
	_check(controls.rings[1].slot == 1, "a circle that is only turned stays in the middle")
	controls.listen(chart, 8.0, FRAME)
	_check(controls.rings[1].slot == 1, "and stays there when its slider counts again")
	controls.read_board(1, Vector2(0.0, 0.0))
	controls.read_board(1, Vector2(0.0, 0.05))
	_check(controls.rings[1].slot == 1, "a shaky slider leaves it there")
	controls.read_board(1, Vector2(0.0, 0.25))
	_check(controls.rings[1].slot == 1, "a slider in the middle too")
	controls.read_board(1, Vector2(0.0, 0.9))
	_check(controls.rings[1].slot == 2, "and then it follows the slider")
	controls.wake(1)
	controls.read_board(1, Vector2(0.0, 0.9))
	controls.rings[1].slot = 1
	controls.read_board(1, Vector2(0.0, 0.7))
	_check(controls.rings[1].slot == 2, "one touch of a slider at the top is enough")
	_check(controls.ways[0] == RingChart.Way.REST, "the other one rests")
	_test_centering()
	_test_spins()


## Circles are in the middle as soon as the last bar before "both" is over, not only at its start.
func _test_centering() -> void:
	var played := RingPlayer.new(true)
	var song := RingChart.load_level("cheap_thrills", 1)
	var last: float = song.notes[0].filter(func(note: RingChart.Note) -> bool: return note.beat < 44.0)[-1].end()
	played.reset(null)
	played.read_board(0, Vector2(0.0, 1.0))
	played.listen(song, last, FRAME)
	_check(played.rings[0].slot == 2, "during the last bar the slider still counts")
	played.listen(song, last + 0.5, FRAME)
	_check(played.rings[0].slot == 1, "right after it the circle is in the middle, wherever the slider is")
	for level in RingChart.levels(true):
		for pace in 3:
			var chart := RingChart.load_level(level.id, pace)
			var title := "%s, %s" % [level.id, DialText.PACES[pace]]
			var latest := INF
			for i in range(1, chart.stretches.size()):
				var stretch := chart.stretches[i]
				if stretch.name != "both":
					continue
				for deck in 2:
					if chart.way(deck, stretch.start - 0.1) != RingChart.Way.WHOLE:
						continue
					var own: Array = chart.notes[deck].filter(func(note: RingChart.Note) -> bool: return note.beat < stretch.start)
					_check(chart.listens(deck, own[-1].end()) != RingChart.Way.SPIN, "%s: the last bar before %d can still be caught" % [title, stretch.start])
					var beat := stretch.start
					while chart.listens(deck, beat - 0.05) == RingChart.Way.SPIN:
						beat -= 0.05
					latest = minf(latest, stretch.start - beat)
			_check(latest > 2.0, "%s: circles are in the middle at least 2 beats before both are turned, got %.2f" % [title, latest])


## The board spins only the turntable of a resting circle, and stops it before the circle wakes up.
func _test_spins() -> void:
	for level in RingChart.levels(true):
		var single := RingChart.load_level(level.id, 1, true)
		_check(not single.spins(0, 20.0) and not single.spins(1, 20.0), "%s: a single circle leaves both turntables still" % level.id)
		var chart := RingChart.load_level(level.id, 1)
		var spun := [0.0, 0.0]
		var wrong := 0
		var last := [-INF, -INF]
		for i in int(chart.stretches[-1].start) * 10:
			var beat := i * 0.1
			for deck in 2:
				if chart.spins(deck, beat):
					spun[deck] += 0.1
					last[deck] = beat
					if chart.way(1 - deck, beat) != RingChart.Way.WHOLE:
						wrong += 1
				elif chart.listens(deck, beat) != RingChart.Way.REST and chart.song.seconds(beat - last[deck]) < RingChart.BRAKING - 0.1:
					wrong += 1
		_check(wrong == 0, "%s: a turntable is still before and while it is played, and both when both are" % level.id)
		_check(spun[0] > 20.0 and spun[1] > 20.0, "%s: each turntable spins while its side rests" % level.id)
	var resting := RingChart.load_level("rockabye", 1)
	var hand := RingPlayer.new(true)
	hand.reset(null)
	for i in 60:
		hand.read_board(1, Vector2(_axis(i * 5 % 256), 0.0))
		hand.rest(1)
	for third in 3:
		hand.rings[1].third = 0
		hand.listen(resting, 10.0, FRAME) # rests
		_check(hand.rings[1].third == 0, "a resting bar stays")
		hand.read_board(1, Vector2(_axis(third * 85), 0.0))
		_check(hand.rings[1].third == third, "a circle that wakes up has its bar where the turntable stands")
		hand.rest(1)
	_check(resting.spins(1, 10.0), "and its turntable spins before that")
