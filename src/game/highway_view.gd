class_name HighwayView
extends Node2D
## Draws a GameSession. Placeholder art: only this file needs replacing.

const HIT_Y := 590.0
const TOP_Y := 70.0
const PIXELS_PER_BEAT := 80.0
const LANE_WIDTH := 400.0
const LANE_X := {"a": 170.0, "b": 710.0}
const MIN_TILE := 30.0
const MAX_TILE := 110.0
## Tile color with the color knob at 0 and at 1.
const COLORS := {"a": [Color("4cf3ff"), Color("ffe14c")], "b": [Color("ff4f9a"), Color("9dff4c")]}
const CONTROLS := {
	"a": "L stick: needle    L1: bumps    L2: fader\nD-pad up/down: width    left/right: color",
	"b": "R stick: needle    R1: bumps    R2: fader\nTriangle/Cross: width    Square/Circle: color",
}
const FADER_X := {"a": 70.0, "b": 1130.0}
const FADER_WIDTH := 80.0
const MUTED := Color("9aa3b5")

var session: GameSession
var headline := ""
var footer := ""

var _flash := {"a": 0.0, "b": 0.0}
var _flash_text := {"a": "", "b": ""}


func watch(new_session: GameSession) -> void:
	session = new_session
	session.bump_hit.connect(func(deck: String, perfect: bool) -> void: _show_flash(deck, "PERFECT" if perfect else "GOOD"))
	session.bump_missed.connect(func(deck: String) -> void: _show_flash(deck, "MISS"))


func _show_flash(deck: String, text: String) -> void:
	_flash[deck] = 1.0
	_flash_text[deck] = text


func _process(delta: float) -> void:
	for deck in _flash:
		_flash[deck] = maxf(0.0, _flash[deck] - delta * 2.5)
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(0, 0, 1280, 720), Color("090b14"))
	for deck in DjInput.DECKS:
		_draw_lane(deck)
	_text(Vector2(0, 42), headline, 22, Color.WHITE, 1280)
	_text(Vector2(0, 706), footer, 15, MUTED, 1280)


func _draw_lane(deck: String) -> void:
	var left: float = LANE_X[deck]
	draw_rect(Rect2(left, TOP_Y, LANE_WIDTH, 640 - TOP_Y), Color("121627"))
	if session == null:
		return
	var script_data := session.script_data
	var beat := session.beat
	var last := beat + (HIT_Y - TOP_Y) / PIXELS_PER_BEAT
	var first := maxf(0.0, beat - (640 - HIT_Y) / PIXELS_PER_BEAT)
	for b in range(ceili(first), floori(last) + 1):
		var strength := 0.3 if b % 16 == 0 else (0.14 if b % 4 == 0 else 0.05)
		draw_line(Vector2(left, _beat_y(b)), Vector2(left + LANE_WIDTH, _beat_y(b)), Color(1, 1, 1, strength), 1)
	_draw_tile(deck, first, last)
	for bump in script_data.bumps[deck]:
		if bump >= first and bump <= last:
			_draw_bump(deck, bump)
	_draw_needle(deck)
	_draw_fader(deck, first, last)


## The continuous tile, as one quad per slice.
func _draw_tile(deck: String, first: float, last: float) -> void:
	var script_data := session.script_data
	var step := 0.0625
	var from := floorf(first / step) * step
	while from < last:
		var a := maxf(from, first)
		var b := minf(from + step, last)
		from += step
		if b - a < 0.001 or not script_data.is_active(deck, a):
			continue
		var half_a := _half(script_data.value_at("bass_" + deck, a))
		var half_b := _half(script_data.value_at("bass_" + deck, b))
		var xa := _lane_x(deck, script_data.value_at("wheel_" + deck, a))
		var xb := _lane_x(deck, script_data.value_at("wheel_" + deck, b))
		draw_colored_polygon(PackedVector2Array([
			Vector2(xa - half_a, _beat_y(a)), Vector2(xa + half_a, _beat_y(a)),
			Vector2(xb + half_b, _beat_y(b)), Vector2(xb - half_b, _beat_y(b)),
		]), Color(_color(deck, script_data.value_at("filter_" + deck, a)), 0.75))


func _draw_bump(deck: String, bump: float) -> void:
	var script_data := session.script_data
	var result: String = session.bump_results[deck].get(bump, "")
	if result == "hit":
		return
	var half := _half(script_data.value_at("bass_" + deck, bump)) + 12
	var centre := Vector2(_lane_x(deck, script_data.value_at("wheel_" + deck, bump)), _beat_y(bump))
	draw_rect(Rect2(centre - Vector2(half, 7), Vector2(half * 2, 14)), Color(1, 1, 1, 0.25 if result == "miss" else 1.0))


func _draw_needle(deck: String) -> void:
	var left: float = LANE_X[deck]
	var state: DjInput.Deck = session.input.decks[deck]
	var x := _lane_x(deck, state.wheel)
	var half := _half(state.bass)
	draw_line(Vector2(left, HIT_Y), Vector2(left + LANE_WIDTH, HIT_Y), Color(1, 1, 1, 0.35), 1)
	draw_rect(Rect2(x - half, HIT_Y - 9, half * 2, 18), Color(_color(deck, state.filter), 0.9))
	draw_rect(Rect2(x - half, HIT_Y - 9, half * 2, 18), Color.WHITE, false, 2)
	draw_colored_polygon(PackedVector2Array([Vector2(x, HIT_Y - 4), Vector2(x - 11, HIT_Y + 24), Vector2(x + 11, HIT_Y + 24)]), Color.WHITE)
	var lines: PackedStringArray = CONTROLS[deck].split("
")
	_text(Vector2(left, 660), lines[0], 14, MUTED, LANE_WIDTH)
	_text(Vector2(left, 680), lines[1], 14, MUTED, LANE_WIDTH)
	if _flash[deck] > 0.0:
		_text(Vector2(left, HIT_Y - 40), _flash_text[deck], 22, Color(1, 1, 1, _flash[deck]), LANE_WIDTH)


## The fader's target level scrolls beside the lane; the handle is the player's.
func _draw_fader(deck: String, first: float, last: float) -> void:
	var left: float = FADER_X[deck]
	draw_rect(Rect2(left, TOP_Y, FADER_WIDTH, 640 - TOP_Y), Color("121627"))
	var line := PackedVector2Array()
	var b := first
	while b <= last:
		line.append(Vector2(left + session.script_data.value_at("slider_" + deck, b) * FADER_WIDTH, _beat_y(b)))
		b += 0.25
	if line.size() > 1:
		draw_polyline(line, COLORS[deck][0], 4, true)
	var x: float = left + session.input.decks[deck].slider * FADER_WIDTH
	draw_rect(Rect2(left, HIT_Y - 3, x - left, 6), Color(1, 1, 1, 0.35))
	draw_rect(Rect2(x - 5, HIT_Y - 13, 10, 26), Color.WHITE)
	_text(Vector2(left - 20, 660), "FADER " + deck.to_upper(), 14, MUTED, FADER_WIDTH + 40)


func _text(at: Vector2, text: String, size: int, color: Color, width: float) -> void:
	draw_string(ThemeDB.fallback_font, at, text, HORIZONTAL_ALIGNMENT_CENTER, width, size, color)


func _color(deck: String, level: float) -> Color:
	return COLORS[deck][0].lerp(COLORS[deck][1], level)


func _half(level: float) -> float:
	return lerpf(MIN_TILE, MAX_TILE, level) / 2.0


func _lane_x(deck: String, value: float) -> float:
	return LANE_X[deck] + value * LANE_WIDTH


func _beat_y(at_beat: float) -> float:
	return HIT_Y - (at_beat - session.beat) * PIXELS_PER_BEAT
