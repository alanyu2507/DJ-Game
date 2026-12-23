class_name DialText
extends Control
## All words of the game, drawn at window resolution over the 3D picture.

const SERIF := preload("res://stage/fonts/bodoni-moda.woff2")
const SANS := preload("res://play/dial/chakra-petch.woff2")
const STEM_NAMES: Array[String] = ["Bass", "Drums", "Chords", "Air"]
const PACES: Array[String] = ["Slow", "Club", "Peak"]
const DECKS: Array[String] = ["Left only", "Both"]
const PAD_HELP := [
	["Left stick", "point the port at a stem", "L2", "open and close it", "D-pad left / right", "knob, match the falling lines", "L1", "strike the bright bars"],
	["Right stick", "point the port at a stem", "R2", "open and close it", "Square / Circle", "knob, match the falling lines", "R1", "strike the bright bars"],
]
const KEY_HELP := [
	["W  S", "point the port at a stem", "A  D", "close and open it", "Q  E", "knob, match the falling lines", "F", "strike the bright bars"],
	["I  K", "point the port at a stem", "J  L", "close and open it", "U  O", "knob, match the falling lines", "H", "strike the bright bars"],
]

var camera: Camera3D
var colors := Palette.new()
var chart: Chart
var session: Session
var energy := PackedFloat32Array()
var in_menu := true
var paused := false
var watching := false
var pace := 0
var levels: Array[String] = []
var level := 0
var both_decks := true
var has_pad := false
## Shown above the menu after a play-through: [headline, detail]
var result: Array[String] = []
## Clickable words of the menu: name -> Rect2
var buttons := {}

var _unit := 100.0
var _middle := Vector2.ZERO


func _draw() -> void:
	if camera == null or chart == null:
		return
	_middle = camera.unproject_position(Vector3.ZERO)
	_unit = _middle.distance_to(camera.unproject_position(Vector3(0, 1, 0)))
	_draw_ruler()
	_draw_songs()
	buttons.clear()
	if in_menu:
		_draw_menu()
	else:
		_draw_stems()
		_draw_cue()
		_draw_score()
	if in_menu or paused:
		_draw_help()


## A place on the dial, in dial radii with y up.
func _at(x: float, y: float) -> Vector2:
	return camera.unproject_position(Vector3(x, y, 0.0))


func _write(font: Font, words: String, spot: Vector2, letter: float, color := colors.ink, align := HORIZONTAL_ALIGNMENT_CENTER) -> float:
	var pixels := maxi(int(letter * _unit), 11)
	var width := font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	var shift := 0.0 if align == HORIZONTAL_ALIGNMENT_LEFT else (width * 0.5 if align == HORIZONTAL_ALIGNMENT_CENTER else width)
	draw_string(font, (spot - Vector2(shift, 0)).round(), words, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, color)
	return width


func _draw_ruler() -> void:
	var step := _unit * 0.219
	for i in range(-5, 6):
		var y := size.y * 0.5 + i * step
		var length := _unit * (0.07 if i % 5 == 0 else 0.04)
		draw_line(Vector2(0, y), Vector2(length, y), Color(colors.outside_text, 0.5), maxf(_unit * 0.002, 1.0), true)
		draw_line(Vector2(size.x, y), Vector2(size.x - length, y), Color(colors.outside_text, 0.5), maxf(_unit * 0.002, 1.0), true)


func _draw_songs() -> void:
	for deck in 2:
		var left := deck == 0
		var align := HORIZONTAL_ALIGNMENT_LEFT if left else HORIZONTAL_ALIGNMENT_RIGHT
		var x := _unit * 0.12 if left else size.x - _unit * 0.12
		_write(SERIF, chart.decks[deck].song, Vector2(x, size.y - _unit * 0.125), 0.075, colors.outside_text, align)
		_write(SANS, chart.decks[deck].artist, Vector2(x, size.y - _unit * 0.065), 0.042, Color(colors.outside_text, 0.8), align)


func _draw_stems() -> void:
	for deck in 2:
		for i in 4:
			var lit := energy[deck * 4 + i] if energy.size() == 8 else 0.0
			var open := session.stem_open(deck, i) > 0.5
			var spot := PlayDial.on_rim(deck, (i + 0.5) * 0.25, 1.17)
			var at := _at(spot.x, spot.y)
			var pixels := maxi(int(0.056 * _unit), 11)
			var width := SERIF.get_string_size(STEM_NAMES[i], HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x + _unit * 0.05
			var plate := Rect2(at - Vector2(width, _unit * 0.08) * 0.5, Vector2(width, _unit * 0.08))
			draw_rect(plate, Color(colors.ink, 0.95) if open else Color(colors.pale, 0.88))
			if open:
				draw_rect(Rect2(plate.position + Vector2(0, plate.size.y), Vector2(plate.size.x * lit, _unit * 0.012)), colors.strike)
			_write(SERIF, STEM_NAMES[i], at + Vector2(0, _unit * 0.019), 0.056, colors.on_ink if open else colors.ink)


func _draw_cue() -> void:
	const NOTICE := 6.0
	var words := "Get ready" if session.beat < 0.0 else "Hold the mix"
	var wait := -1
	for move in chart.moves:
		if session.beat < move.end and move.start < session.beat + NOTICE:
			words = move.cue
			wait = maxi(ceili(move.start - session.beat), 0)
			break
	if session.beat < 0.0 and wait < 0:
		wait = ceili(-session.beat)
	if session.beat > chart.length - 4.0:
		words = "Set complete"
	var lines := _wrap(words, 0.095, 0.78)
	for i in lines.size():
		_write(SERIF, lines[i], _at(0, 0.76 - i * 0.105), 0.095, colors.accent_text if wait == 0 else colors.ink)
	if wait > 0:
		_write(SANS, "in %d" % wait, _at(0, 0.535), 0.062)
	elif wait == 0:
		_write(SANS, "now", _at(0, 0.535), 0.062, colors.accent_text)


func _wrap(words: String, letter: float, width: float) -> Array[String]:
	var lines: Array[String] = [""]
	for word in words.split(" "):
		var longer := (lines[-1] + " " + word).strip_edges()
		if lines[-1] and SERIF.get_string_size(longer, HORIZONTAL_ALIGNMENT_LEFT, -1, int(letter * _unit)).x > width * _unit:
			lines.append(word)
		else:
			lines[-1] = longer
	return lines


func _draw_score() -> void:
	if watching:
		_write(SERIF, "Paused" if paused else "Watching", _at(0, -0.675), 0.085)
	else:
		_write(SERIF, "%d%%" % roundi(session.purity() * 100.0), _at(0, -0.60), 0.17)
		_write(SANS, "paused" if paused else "pure", _at(0, -0.675), 0.05)
	var left := _at(-0.34, -0.755)
	var right := _at(0.34, -0.755)
	draw_line(left, right, Color(colors.ink, 0.3), maxf(_unit * 0.008, 2.0))
	draw_line(left, left.lerp(right, clampf(session.beat / chart.length, 0.0, 1.0)), colors.accent_text, maxf(_unit * 0.008, 2.0))


func _draw_menu() -> void:
	if result.is_empty():
		_write(SERIF, "Druse", _at(0, 0.655), 0.23)
	else:
		_write(SERIF, result[0], _at(0, 0.72), 0.13)
		_write(SANS, result[1], _at(0, 0.61), 0.052)
	_choice("pace", "Pace", "D-pad up / down" if has_pad else "Up / Down", PACES, pace, -0.56)
	_choice("decks", "Decks", "D-pad left / right" if has_pad else "Left / Right", DECKS, int(both_decks), 0.56)
	_draw_levels()
	_button("play", "Play", "Cross" if has_pad else "Enter", _at(-0.17, -0.725))
	_button("watch", "Watch", "Triangle" if has_pad else "T", _at(0.17, -0.725))


func _draw_levels() -> void:
	var full := SERIF.get_string_size(levels[level], HORIZONTAL_ALIGNMENT_LEFT, -1, 100).x / 100.0
	_write(SERIF, levels[level], _at(0, 0.0), minf(0.11, 0.34 / full))
	if levels.size() < 2:
		return
	_write(SANS, "Level %d of %d" % [level + 1, levels.size()], _at(0, 0.30), 0.05)
	_write(SANS, "L1 / R1" if has_pad else "Q / E", _at(0, -0.32), 0.042, Color(colors.ink, 0.8))
	for way in [-1, 1]:
		var tip := _at(0.15 * way, -0.22)
		var back := Vector2(-0.05 * way, 0.035) * _unit
		draw_colored_polygon([tip, tip + back, tip + Vector2(back.x, -back.y)], colors.accent_text)
		buttons["level %d" % (level + way)] = Rect2(tip + back * Vector2(0.5, 0) - Vector2(0.07, 0.07) * _unit, Vector2(0.14, 0.14) * _unit)


func _choice(id: String, title: String, keys: String, options: Array[String], chosen: int, x: float) -> void:
	_write(SANS, title, _at(x, 0.30), 0.05)
	for i in options.size():
		var spot := _at(x, 0.15 - i * 0.14)
		var width := _write(SERIF, options[i], spot, 0.105, colors.ink if i == chosen else Color(colors.ink, 0.55))
		var rect := Rect2(spot - Vector2(width * 0.5, _unit * 0.09), Vector2(width, _unit * 0.12))
		if i == chosen:
			draw_rect(Rect2(rect.position + Vector2(0, rect.size.y), Vector2(width, maxf(_unit * 0.012, 2.0))), colors.accent_text)
		buttons["%s %d" % [id, i]] = rect.grow(_unit * 0.01)
	_write(SANS, keys, _at(x, -0.32), 0.042, Color(colors.ink, 0.8))


func _button(id: String, title: String, key: String, spot: Vector2) -> void:
	var rect := Rect2(spot - Vector2(0.15, 0.085) * _unit, Vector2(0.30, 0.12) * _unit)
	draw_rect(rect, colors.ink if id == "play" else colors.strike)
	_write(SERIF, title, spot, 0.085, colors.on_ink if id == "play" else colors.on_strike)
	_write(SANS, key, spot + Vector2(0, _unit * 0.082), 0.04)
	buttons[id] = rect


func _draw_help() -> void:
	var help: Array = PAD_HELP if has_pad else KEY_HELP
	var letter := 0.042
	for deck in 2:
		var rows: Array = help[deck]
		var width := _unit * 0.76
		var row_height := _unit * 0.118
		var box := Rect2(Vector2(_unit * 0.1 if deck == 0 else size.x - _unit * 0.1 - width, size.y * 0.5 - row_height * 2.0 - _unit * 0.03),
			Vector2(width, row_height * 4.0 + _unit * 0.04))
		draw_rect(box, Color(colors.pale, 0.93))
		for i in 4:
			var at := box.position + Vector2(_unit * 0.03, row_height * i + _unit * 0.055)
			_write(SANS, rows[i * 2], at, letter * 1.1, colors.accent_text, HORIZONTAL_ALIGNMENT_LEFT)
			_write(SANS, rows[i * 2 + 1], at + Vector2(0, _unit * 0.05), letter, colors.ink, HORIZONTAL_ALIGNMENT_LEFT)
