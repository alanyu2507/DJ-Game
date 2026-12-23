class_name DialText
extends Control
## All words of the game, drawn at window resolution over the 3D picture.

const SERIF := preload("res://stage/fonts/bodoni-moda.woff2")
const SANS := preload("res://play/dial/chakra-petch.woff2")
const STEM_NAMES: Array[String] = ["Bass", "Drums", "Chords", "Air"]
const PACES: Array[String] = ["Slow", "Club", "Peak"]
const DECKS: Array[String] = ["Left only", "Both"]
const PAD_HELP := [
	["Left stick", "turn the port to the light", "L2", "open and close it", "D-pad left / right", "knob, match the falling lines", "L1", "strike when the bright bar arrives"],
	["Right stick", "turn the port to the light", "R2", "open and close it", "Square / Circle", "knob, match the falling lines", "R1", "strike when the bright bar arrives"],
]
const KEY_HELP := [
	["W  S", "turn the port to the light", "A  D", "close and open it", "Q  E", "knob, match the falling lines", "F", "strike when the bright bar arrives"],
	["I  K", "turn the port to the light", "J  L", "close and open it", "U  O", "knob, match the falling lines", "H", "strike when the bright bar arrives"],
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
var show_help := false
## 0 while the world is as bright as its palette expects, 1 when it is dark.
var night := 0.0
var has_pad := false
## Shown above the menu after a play-through: [headline, detail]
var result: Array[String] = []
## Clickable words of the menu: name -> Rect2
var buttons := {}

var _unit := 100.0
var _middle := Vector2.ZERO
var _dark := 0.0
var _patch := StyleBoxFlat.new()
var _outside := Color.BLACK
var _behind := Color.WHITE


func _process(delta: float) -> void:
	# Never in between: gray words would be lost on a gray world.
	_dark = move_toward(_dark, 1.0 if night > (0.35 if _dark > 0.5 else 0.45) else 0.0, delta * 4.0)
	_outside = colors.outside_text.lerp(colors.glass_text, _dark)
	_behind = colors.pale.lerp(Color(0.02, 0.02, 0.04), _dark)


func _draw() -> void:
	if camera == null or chart == null:
		return
	_middle = camera.unproject_position(Vector3.ZERO)
	_unit = _middle.distance_to(camera.unproject_position(Vector3(0, 1, 0)))
	_draw_songs()
	buttons.clear()
	if in_menu:
		_draw_menu()
	else:
		_draw_stems()
		_draw_cue()
	if paused:
		_draw_pause()
	if paused or (in_menu and show_help):
		_draw_help()


## A place on the dial, in dial radii with y up.
func _at(x: float, y: float) -> Vector2:
	return camera.unproject_position(Vector3(x, y, 0.0))


func _write(font: Font, words: String, spot: Vector2, letter: float, color := colors.glass_text, align := HORIZONTAL_ALIGNMENT_CENTER) -> float:
	var pixels := maxi(int(letter * _unit), 11)
	var width := font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	var shift := 0.0 if align == HORIZONTAL_ALIGNMENT_LEFT else (width * 0.5 if align == HORIZONTAL_ALIGNMENT_CENTER else width)
	draw_string(font, (spot - Vector2(shift, 0)).round(), words, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, color)
	return width


## Words that lie on the world itself, with a soft halo so they stay readable.
func _label(font: Font, words: String, spot: Vector2, letter: float, alpha := 1.0, align := HORIZONTAL_ALIGNMENT_CENTER) -> void:
	var pixels := maxi(int(letter * _unit), 11)
	var width := font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	var shift := 0.0 if align == HORIZONTAL_ALIGNMENT_LEFT else (width * 0.5 if align == HORIZONTAL_ALIGNMENT_CENTER else width)
	var at := (spot - Vector2(shift, 0)).round()
	for ring in [0.34, 0.2]:
		draw_string_outline(font, at, words, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, int(pixels * ring), Color(_behind, 0.28 * alpha))
	draw_string(font, at, words, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, Color(_outside, alpha))


func _draw_songs() -> void:
	for deck in 2:
		var left := deck == 0
		var align := HORIZONTAL_ALIGNMENT_LEFT if left else HORIZONTAL_ALIGNMENT_RIGHT
		var x := _unit * 0.12 if left else size.x - _unit * 0.12
		_label(SERIF, chart.decks[deck].song, Vector2(x, size.y - _unit * 0.125), 0.075, 1.0, align)
		_label(SANS, chart.decks[deck].artist, Vector2(x, size.y - _unit * 0.065), 0.042, 0.85, align)


## The names of the stems introduce themselves at the start.
func _draw_stems() -> void:
	var shown := 0.0 if paused else 1.0 - smoothstep(12.0, 16.0, session.beat)
	if shown <= 0.0:
		return
	for deck in 2:
		for i in 4:
			var spot := PlayDial.on_rim(deck, (i + 0.5) * 0.25, 1.17)
			_label(SERIF, STEM_NAMES[i], _at(spot.x, spot.y) + Vector2(0, _unit * 0.018), 0.058, shown)


## One line under the glass, like the label of a piece: what comes next, and in how many beats.
func _draw_cue() -> void:
	const NOTICE := 8.0
	var words := ""
	var wait := 0
	var shown := 1.0
	for move in chart.moves:
		if session.beat < move.end and move.start < session.beat + NOTICE:
			words = move.cue
			wait = maxi(ceili(move.start - session.beat), 0)
			shown = smoothstep(NOTICE, NOTICE - 1.0, move.start - session.beat)
			break
	if session.beat > chart.length - 4.0:
		words = "Set complete"
		wait = 0
	if words.is_empty():
		return
	if wait > 0:
		words += "  %d" % wait
	_cushion(_at(0, -1.085), SERIF.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, int(0.062 * _unit)).x, shown)
	_label(SERIF, words, _at(0, -1.105), 0.062, shown)


func _wrap(words: String, letter: float, width: float) -> Array[String]:
	var lines: Array[String] = [""]
	for word in words.split(" "):
		var longer := (lines[-1] + " " + word).strip_edges()
		if lines[-1] and SERIF.get_string_size(longer, HORIZONTAL_ALIGNMENT_LEFT, -1, int(letter * _unit)).x > width * _unit:
			lines.append(word)
		else:
			lines[-1] = longer
	return lines


## A soft patch of the halo's color, for words over a busy part of the world.
func _cushion(middle: Vector2, width: float, alpha: float) -> void:
	for i in 16:
		var room := Vector2(width + _unit * 0.012 * i, _unit * (0.05 + 0.006 * i))
		_patch.set_corner_radius_all(int(room.y * 0.5))
		_patch.bg_color = Color(_behind, 0.05 * alpha)
		draw_style_box(_patch, Rect2(middle - room * 0.5, room))


func _draw_pause() -> void:
	_write(SERIF, "Paused", _at(-0.60, 0.05), 0.15, colors.glass_text)
	if watching:
		return
	_write(SERIF, "%d%%" % roundi(session.purity() * 100.0), _at(0.60, 0.05), 0.15, colors.glass_text)
	_write(SANS, "pure so far", _at(0.60, -0.06), 0.045, Color(colors.glass_text, 0.8))


func _draw_menu() -> void:
	_draw_name()
	_draw_level()
	_choice("pace", "Pace", "Up / Down", PACES, pace, 0.40)
	_choice("decks", "Decks", "Left / Right", DECKS, int(both_decks), 0.10)
	_button("play", "Play", "Cross" if has_pad else "Enter", _at(0.60, -0.27))
	_button("watch", "Watch", "Triangle" if has_pad else "T", _at(0.60, -0.46))
	var hint := _write(SANS, "%s  How to play" % ("Square" if has_pad else "H"), _at(-0.60, -0.46), 0.042, Color(colors.glass_text, 0.75))
	buttons["help"] = Rect2(_at(-0.60, -0.46) - Vector2(hint * 0.5, _unit * 0.06), Vector2(hint, _unit * 0.09))


## The game's name stands upright in the glass bar.
func _draw_name() -> void:
	var pixels := int(0.25 * _unit)
	var width := SERIF.get_string_size("Druse", HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	draw_set_transform(_at(0.0, 0.0), -PI * 0.5)
	draw_string(SERIF, Vector2(-width * 0.5, pixels * 0.33), "Druse", HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, colors.glass_text)
	draw_set_transform(Vector2.ZERO)


## The left half names the piece, or tells how the last play-through went.
func _draw_level() -> void:
	const X := -0.60
	var text := colors.glass_text
	if not result.is_empty():
		var lines := _wrap(result[0], 0.12, 0.60)
		for i in lines.size():
			_write(SERIF, lines[i], _at(X, 0.50 - i * 0.11), 0.11, text)
		var details := result[1].split(", ")
		for i in details.size():
			_write(SANS, details[i], _at(X, 0.52 - lines.size() * 0.11 - i * 0.06), 0.045, Color(text, 0.85))
	var full := SERIF.get_string_size(levels[level], HORIZONTAL_ALIGNMENT_LEFT, -1, 100).x / 100.0
	_write(SERIF, levels[level], _at(X, 0.0), minf(0.20, 0.56 / full), text)
	if levels.size() < 2:
		return
	_write(SANS, "%d of %d" % [level + 1, levels.size()], _at(X, -0.12), 0.045, Color(text, 0.8))
	for way in [-1, 1]:
		var key: String = (["L1", "", "R1"] if has_pad else ["Q", "", "E"])[way + 1]
		var spot := _at(X + 0.20 * way, -0.12)
		_write(SANS, key, spot, 0.045, Color(text, 0.8))
		buttons["level %d" % (level + way)] = Rect2(spot - Vector2(0.07, 0.07) * _unit, Vector2(0.14, 0.11) * _unit)


func _choice(id: String, title: String, keys: String, options: Array[String], chosen: int, y: float) -> void:
	const X := 0.60
	_write(SANS, "%s   %s" % [title, keys], _at(X, y), 0.040, Color(colors.glass_text, 0.7))
	var widths: Array[float] = []
	var pixels := int(0.075 * _unit)
	for option in options:
		widths.append(SERIF.get_string_size(option, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x)
	var space := 0.045 * _unit
	var whole: float = widths.reduce(func(a: float, b: float) -> float: return a + b) + space * (options.size() - 1)
	var spot := _at(X, y - 0.115) - Vector2(whole * 0.5, 0)
	for i in options.size():
		_write(SERIF, options[i], spot, 0.075, colors.glass_text if i == chosen else Color(colors.glass_text, 0.45), HORIZONTAL_ALIGNMENT_LEFT)
		if i == chosen:
			draw_rect(Rect2(spot + Vector2(0, _unit * 0.022), Vector2(widths[i], maxf(_unit * 0.007, 2.0))), colors.accent_on_glass())
		buttons["%s %d" % [id, i]] = Rect2(spot - Vector2(0, _unit * 0.08), Vector2(widths[i], _unit * 0.12))
		spot.x += widths[i] + space


func _button(id: String, title: String, key: String, spot: Vector2) -> void:
	var width := _write(SERIF, title, spot, 0.13, colors.glass_text)
	_write(SANS, key, spot + Vector2(0, _unit * 0.055), 0.040, Color(colors.glass_text, 0.7))
	buttons[id] = Rect2(spot - Vector2(width * 0.5 + _unit * 0.03, _unit * 0.11), Vector2(width + _unit * 0.06, _unit * 0.18))


func _draw_help() -> void:
	var help: Array = PAD_HELP if has_pad else KEY_HELP
	var letter := 0.042
	for deck in 2:
		var rows: Array = help[deck]
		var width := _unit * 0.76
		var row_height := _unit * 0.118
		var box := Rect2(Vector2(_unit * 0.1 if deck == 0 else size.x - _unit * 0.1 - width, size.y * 0.5 - row_height * 2.0 - _unit * 0.03),
			Vector2(width, row_height * 4.0 + _unit * 0.04))
		draw_rect(box, Color(_behind, 0.86))
		for i in 4:
			var at := box.position + Vector2(_unit * 0.03, row_height * i + _unit * 0.055)
			_write(SANS, rows[i * 2], at, letter * 1.1, _outside, HORIZONTAL_ALIGNMENT_LEFT)
			_write(SANS, rows[i * 2 + 1], at + Vector2(0, _unit * 0.05), letter, Color(_outside, 0.75), HORIZONTAL_ALIGNMENT_LEFT)
