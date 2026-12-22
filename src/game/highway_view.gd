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
## Tile color with the slider at 0 and at 1.
const COLORS := {"a": [Color("2b3fc3"), Color("4cf3ff")], "b": [Color("6a2be2"), Color("ff5f8a")]}
const CONTROLS := {
	"a": "L stick: needle    L1: bumps\nL2: width and color    D-pad left/right: tempo",
	"b": "R stick: needle    R1: bumps\nR2: width and color    Square/Circle: tempo",
}
const DIAL_X := {"a": 85.0, "b": 1195.0}
## Drift is drawn larger than life so it is easy to read.
const DRIFT_PIXELS := 420.0
const WARNING := Color("ff5a3c")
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
		draw_rect(Rect2(LANE_X[deck], TOP_Y, LANE_WIDTH, 640 - TOP_Y), Color("121627"))
	if session != null:
		_draw_beat_lines()
		for deck in DjInput.DECKS:
			_draw_lane(deck)
	_text(Vector2(0, 42), headline, 22, Color.WHITE, 1280)
	_text(Vector2(0, 706), footer, 15, MUTED, 1280)


## One line per beat across both decks: straight in sync, broken when one drifts.
func _draw_beat_lines() -> void:
	var drift_a: float = session.drift["a"] * DRIFT_PIXELS
	var drift_b: float = session.drift["b"] * DRIFT_PIXELS
	var apart := clampf(absf(drift_a - drift_b) / 20.0, 0.0, 1.0)
	var a_right: float = LANE_X["a"] + LANE_WIDTH
	var b_left: float = LANE_X["b"]
	for b in range(ceili(_first_beat()), floori(_last_beat()) + 1):
		var y := _beat_y(b)
		var color := Color.WHITE.lerp(WARNING, apart)
		color.a = (0.5 if b % 4 == 0 else 0.18) + 0.3 * apart
		# A deck that runs ahead has its beats arrive early, so its lines sit lower.
		draw_line(Vector2(LANE_X["a"], y + drift_a), Vector2(a_right, y + drift_a), color, 2)
		draw_line(Vector2(a_right, y + drift_a), Vector2(b_left, y + drift_b), color, 2)
		draw_line(Vector2(b_left, y + drift_b), Vector2(b_left + LANE_WIDTH, y + drift_b), color, 2)


func _draw_lane(deck: String) -> void:
	var script_data := session.script_data
	var first := _first_beat()
	var last := _last_beat()
	_draw_tile(deck, first, last)
	for bump in script_data.bumps[deck]:
		if bump >= first and bump <= last:
			_draw_bump(deck, bump)
	_draw_needle(deck)
	_draw_tempo_marks(deck, first, last)
	_draw_dial(deck)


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
		var half_a := _half(script_data.value_at("slider_" + deck, a))
		var half_b := _half(script_data.value_at("slider_" + deck, b))
		var xa := _lane_x(deck, script_data.value_at("wheel_" + deck, a))
		var xb := _lane_x(deck, script_data.value_at("wheel_" + deck, b))
		draw_colored_polygon(PackedVector2Array([
			Vector2(xa - half_a, _beat_y(a)), Vector2(xa + half_a, _beat_y(a)),
			Vector2(xb + half_b, _beat_y(b)), Vector2(xb - half_b, _beat_y(b)),
		]), Color(_color(deck, script_data.value_at("slider_" + deck, a)), 0.75))


func _draw_bump(deck: String, bump: float) -> void:
	var script_data := session.script_data
	var result: String = session.bump_results[deck].get(bump, "")
	if result == "hit":
		return
	var half := _half(script_data.value_at("slider_" + deck, bump)) + 12
	var centre := Vector2(_lane_x(deck, script_data.value_at("wheel_" + deck, bump)), _beat_y(bump))
	draw_rect(Rect2(centre - Vector2(half, 7), Vector2(half * 2, 14)), Color(1, 1, 1, 0.25 if result == "miss" else 1.0))


func _draw_needle(deck: String) -> void:
	var left: float = LANE_X[deck]
	var state: DjInput.Deck = session.input.decks[deck]
	var x := _lane_x(deck, state.wheel)
	var half := _half(state.slider)
	draw_line(Vector2(left, HIT_Y), Vector2(left + LANE_WIDTH, HIT_Y), Color(1, 1, 1, 0.35), 1)
	draw_rect(Rect2(x - half, HIT_Y - 9, half * 2, 18), Color(_color(deck, state.slider), 0.9))
	draw_rect(Rect2(x - half, HIT_Y - 9, half * 2, 18), Color.WHITE, false, 2)
	draw_colored_polygon(PackedVector2Array([Vector2(x, HIT_Y - 4), Vector2(x - 11, HIT_Y + 24), Vector2(x + 11, HIT_Y + 24)]), Color.WHITE)
	var lines: PackedStringArray = CONTROLS[deck].split("
")
	_text(Vector2(left, 660), lines[0], 14, MUTED, LANE_WIDTH)
	_text(Vector2(left, 680), lines[1], 14, MUTED, LANE_WIDTH)
	if _flash[deck] > 0.0:
		_text(Vector2(left, HIT_Y - 40), _flash_text[deck], 22, Color(1, 1, 1, _flash[deck]), LANE_WIDTH)


## Arrows on the lane where the tempo knob has to turn, pointing the way to turn it.
func _draw_tempo_marks(deck: String, first: float, last: float) -> void:
	var points: Array = session.script_data.lanes["tempo_" + deck]
	for i in range(1, points.size()):
		var from: Array = points[i - 1]
		var to: Array = points[i]
		if from[1] == to[1] or to[0] < first or from[0] > last:
			continue
		var top := maxf(_beat_y(to[0]), TOP_Y)
		var bottom := minf(_beat_y(from[0]), 640.0)
		var left: float = LANE_X[deck]
		draw_rect(Rect2(left, top, LANE_WIDTH, bottom - top), Color(WARNING, 0.22))
		var way := signf(to[1] - from[1])
		var y := (top + bottom) / 2.0
		for n in 3:
			for x: float in [left + 24 + n * 16, left + LANE_WIDTH - 56 + n * 16]:
				draw_polyline(PackedVector2Array([Vector2(x - 6 * way, y - 12), Vector2(x + 6 * way, y), Vector2(x - 6 * way, y + 12)]), WARNING, 4)


func _draw_dial(deck: String) -> void:
	var centre := Vector2(DIAL_X[deck], 360.0)
	var target := _dial(session.script_data.value_at("tempo_" + deck, session.beat))
	var hand := _dial(session.input.decks[deck].tempo)
	draw_arc(centre, 48, _dial(0.0), _dial(1.0), 48, Color(1, 1, 1, 0.2), 10, true)
	draw_arc(centre, 48, target - 0.24, target + 0.24, 12, WARNING, 12, true)
	draw_line(centre, centre + Vector2.from_angle(hand) * 44, Color.WHITE, 4, true)
	_text(centre + Vector2(-70, 80), "TEMPO " + deck.to_upper(), 14, MUTED, 140)


func _dial(value: float) -> float:
	return deg_to_rad(135.0 + 270.0 * value)


func _first_beat() -> float:
	return maxf(0.0, session.beat - (640 - HIT_Y) / PIXELS_PER_BEAT)


func _last_beat() -> float:
	return session.beat + (HIT_Y - TOP_Y) / PIXELS_PER_BEAT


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
