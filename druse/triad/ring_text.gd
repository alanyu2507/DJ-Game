class_name RingText
extends DialText
## All words of Triad, in the way of DialText. In the menu they stand on the two large circles.

const RING_PAD_HELP := [
	["Left stick left / right", "turn the bar by a third", "Left stick up / down", "move the circle up or down", "Press left stick (L3) or L1", "catch a bar, hold for a long one"],
	["Right stick left / right", "turn the bar by a third", "Right stick up / down", "move the circle up or down", "Press right stick (R3) or R1", "catch a bar, hold for a long one"],
]
## The board is played with crossed hands: a turntable goes with the controls across from it.
const RING_BOARD_HELP := [
	["Left turntable", "a third of a turn moves the bar by a third", "Right slider", "move the circle up or down", "Right button", "catch a bar, hold for a long one"],
	["Right turntable", "a third of a turn moves the bar by a third", "Left slider", "move the circle up or down", "Left button", "catch a bar, hold for a long one"],
]
const RING_KEY_HELP := [
	["A  D", "turn the bar by a third", "S  W", "move the circle up or down", "F", "catch a bar, hold for a long one"],
	["J  L", "turn the bar by a third", "K  I", "move the circle up or down", "H", "catch a bar, hold for a long one"],
]
## A single circle takes its orders from both sides, so the hands can share them.
const RING_SINGLE_HELP := [
	["Either stick left / right", "turn the bar by a third", "Either stick up / down", "move the circle up or down", "Press a stick (L3, R3), L1 or R1", "catch a bar, hold for a long one"],
	["Either turntable", "a third of a turn moves the bar by a third", "Either slider", "move the circle up or down", "Either button", "catch a bar, hold for a long one"],
	["A  D  or  J  L", "turn the bar by a third", "S  W  or  K  I", "move the circle up or down", "F  or  H", "catch a bar, hold for a long one"],
]
## Per stretch: its name, and what it is played with.
const WAYS := {left = ["Left", "turn, slide and press"], right = ["Right", "turn, slide and press"], both = ["Both", "only turn"]}
const CIRCLES: Array[String] = ["One", "Two"]
const LEFT := -Rings.MENU_AT.x
const RIGHT := Rings.MENU_AT.x


## How strongly the board's turntables click, 1 is as they were tuned.
var click_strength := 1.0
## What to do to feel the new strength, or why it can't be felt. Empty most of the time.
var click_note := ""


## There are no parts of the dial to name.
func _draw_stems() -> void:
	pass


## How to play, in one line at the start.
func _draw_cue() -> void:
	if not paused:
		_draw_change()
	var words := ""
	var shown := 1.0
	if session.beat > chart.length - 2.0:
		words = "The end"
	elif session.beat < 12.0 and not watching:
		words = "Meet each bar with yours, and press as it lands"
		shown = 1.0 - smoothstep(9.0, 12.0, session.beat)
	if words.is_empty():
		return
	_cushion(_at(0, -1.085), SERIF.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, int(0.062 * _unit)).x, shown)
	_label(SERIF, words, _at(0, -1.105), 0.062, shown)


## Says who is next, with a countdown, and says it again as it starts.
func _draw_change() -> void:
	const STAYS := 2.5
	var level_ := (session as RingSession).level
	if level_.stretches.is_empty():
		return
	var beat := session.beat
	var next := RingHandover.next_of(level_, beat)
	var shown := 1.0
	var ahead := next >= 0
	if ahead:
		shown = smoothstep(RingHandover.NOTICE, RingHandover.NOTICE - 0.4, level_.stretches[next].start - beat)
	else:
		next = level_.stretch_at(beat)
		shown = 1.0 - smoothstep(STAYS - 1.0, STAYS, beat - level_.stretches[next].start)
	if shown <= 0.0 or beat < -RingHandover.NOTICE:
		return
	var words: Array = WAYS[level_.stretches[next].name]
	var name_ := words[0] as String
	if ahead:
		name_ += "  %d" % ceili(level_.stretches[next].start - beat)
	_label(SERIF, name_, _at(0, 0.03), 0.23, shown)
	_label(SANS, words[1], _at(0, -0.09), 0.062, shown)


func _draw_menu() -> void:
	_label(SERIF, "Triad", _at(0, 0.86), 0.22)
	_draw_level()
	_choice("board", "Controller", _key("board"), CONTROLLERS, int(board), -0.34, LEFT)
	if board:
		_draw_clicks(LEFT, -0.555, ",   .")
	_choice("decks", "Circles", _key("decks"), CIRCLES, int(both_decks), 0.44, RIGHT)
	_choice("pace", "Pace", _key("pace"), PACES, pace, 0.20, RIGHT)
	_button("play", "Play", _key("play"), _at(RIGHT, -0.12))
	_button("watch", "Watch", _key("watch"), _at(RIGHT, -0.33))
	var hint := _write(SANS, "%s  How to play" % _key("help"), _at(RIGHT, -0.52), 0.042, Color(colors.glass_text, 0.75))
	buttons["help"] = Rect2(_at(RIGHT, -0.52) - Vector2(hint * 0.5, _unit * 0.06), Vector2(hint, _unit * 0.09))


func _draw_level() -> void:
	var text := colors.glass_text
	var y := 0.08
	if not result.is_empty():
		y = -0.04
		_write(SERIF, result[0], _at(LEFT, 0.42), 0.095, text)
		var details := result[1].split(", ")
		for i in details.size():
			_write(SANS, details[i], _at(LEFT, 0.33 - i * 0.065), 0.045, Color(text, 0.85))
	var full := SERIF.get_string_size(levels[level], HORIZONTAL_ALIGNMENT_LEFT, -1, 100).x / 100.0
	_write(SERIF, levels[level], _at(LEFT, y), minf(0.22, 0.95 / full), text)
	_write(SANS, "%d of %d" % [level + 1, levels.size()], _at(LEFT, y - 0.12), 0.045, Color(text, 0.8))
	for way in [-1, 1]:
		var spot := _at(LEFT + 0.22 * way, y - 0.12)
		_write(SANS, "<" if way < 0 else ">", spot, 0.055, Color(text, 0.8))
		buttons["level %d" % (level + way)] = Rect2(spot - Vector2(0.07, 0.07) * _unit, Vector2(0.14, 0.11) * _unit)
	var keys: Array = _key("level")
	_write(SANS, keys[0] if keys[0] == keys[1] else "%s / %s" % [keys[0], keys[1].trim_prefix("D-pad ")], _at(LEFT, y - 0.18), 0.034, Color(text, 0.65))


func _draw_pause() -> void:
	_cushion(_at(0, 0.10), _unit * 0.75, 3.0)
	_label(SERIF, "Paused", _at(0, 0.05), 0.15)
	_label(SANS, "%s  Resume     %s  Menu" % [_key("resume"), _key("leave")], _at(0, -0.08), 0.042)
	if not watching:
		_label(SANS, "%d%% pure so far" % roundi(session.purity() * 100.0), _at(0, -0.16), 0.045)
	if board:
		_draw_clicks(0, -0.31, "Right knob" if has_pad else ",   .")


## The strength of the clicks, with a minus and a plus to click on.
func _draw_clicks(x: float, y: float, keys: String) -> void:
	var color := colors.glass_text if in_menu else _outside
	_write(SANS, "Click strength   " + (click_note if click_note else keys), _at(x, y), 0.040, Color(color, 1.0 if click_note else 0.7))
	_write(SERIF, "%d%%" % roundi(click_strength * 100.0), _at(x, y - 0.095), 0.075, color)
	for way in [-1, 1]:
		var spot := _at(x + 0.20 * way, y - 0.095)
		_write(SANS, "−" if way < 0 else "+", spot, 0.085, color)
		buttons["clicks %d" % way] = Rect2(spot - Vector2(0.07, 0.085) * _unit, Vector2(0.14, 0.12) * _unit)


func _draw_help() -> void:
	var help: Array = (RING_BOARD_HELP if board else RING_PAD_HELP) if has_pad else RING_KEY_HELP
	if not both_decks:
		help = [RING_SINGLE_HELP[(1 if board else 0) if has_pad else 2]]
	for deck in help.size():
		var rows: Array = help[deck]
		var width := _unit * 0.80
		var row_height := _unit * 0.118
		var box := Rect2(Vector2((_unit * 0.1 if deck == 0 else size.x - _unit * 0.1 - width) if both_decks else (size.x - width) * 0.5, size.y * 0.5 - row_height * 1.5 - _unit * 0.02),
			Vector2(width, row_height * 3.0 + _unit * 0.04))
		draw_rect(box, Color(_behind, 0.90))
		for i in 3:
			var at := box.position + Vector2(_unit * 0.03, row_height * i + _unit * 0.055)
			_write(SANS, rows[i * 2], at, 0.046, _outside, HORIZONTAL_ALIGNMENT_LEFT)
			_write(SANS, rows[i * 2 + 1], at + Vector2(0, _unit * 0.05), 0.042, Color(_outside, 0.75), HORIZONTAL_ALIGNMENT_LEFT)
