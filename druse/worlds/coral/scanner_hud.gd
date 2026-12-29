class_name ScannerHud
extends Control
## The scanner's own drawing over the reef: tracking marks on branch tips, two windows, a
## ring with the song's progress and meters. All numbers are real.

const SANS := preload("res://play/dial/chakra-petch.woff2")
const SERIF := preload("res://stage/fonts/bodoni-moda.woff2")
const PALE := Color(0.88, 0.94, 1.0)
const NAVY := Color(0.012, 0.016, 0.075)
const MINT := Color(0.55, 1.0, 0.82)

var camera: Camera3D
## Without the marks and windows, see World.sides_taken.
var sparse := false

var _live: Live
var _colonies: Array = []
var _windows: Array = []
var _window_stems: Array = []
var _sweep := 0.0
var _hurt := Vector2.ZERO
var _unit := 100.0
var _middle := Vector2.ZERO


func show_live(live: Live, colonies: Array, windows: Array, window_stems: Array, sweep: float, hurt: Vector2) -> void:
	_live = live
	_colonies = colonies
	_windows = windows
	_window_stems = window_stems
	_sweep = sweep
	_hurt = hurt
	queue_redraw()


## Where one of a colony's tips is seen.
func tip_on_screen(colony: CoralWorld.Colony, index: int) -> Vector2:
	var tip: Vector3 = colony.tips[index % colony.tips.size()]
	return camera.unproject_position(colony.node.global_transform * (tip * lerpf(0.30, 1.0, colony.grown)))


func _draw() -> void:
	if camera == null or _live == null:
		return
	_middle = camera.unproject_position(Vector3.ZERO)
	_unit = _middle.distance_to(camera.unproject_position(Vector3(0, 1, 0)))
	_draw_corners()
	_draw_ring()
	_draw_sweep()
	if not sparse:
		_draw_marks()
		for deck in 2:
			_draw_window(deck)
	_draw_corner_tag()
	_draw_meters()


func _thin(times := 1.0) -> float:
	return maxf(_unit * 0.0028 * times, 1.0)


func _write(words: String, spot: Vector2, letter: float, color: Color, align := HORIZONTAL_ALIGNMENT_LEFT) -> float:
	var pixels := maxi(int(letter * _unit), 11)
	var width := SANS.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	draw_string(SANS, (spot - Vector2(width if align == HORIZONTAL_ALIGNMENT_RIGHT else 0.0, 0)).round(), words, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, color)
	return width


## Dark plates under the words in all four corners, so they read over bright coral.
func _draw_corners() -> void:
	var wide := 0.80 * _unit
	for deck in 2:
		var title := SERIF.get_string_size(_live.chart.decks[deck].song, HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(int(0.075 * _unit), 11)).x
		for box: Vector2 in [Vector2(wide * 0.80, 0.245 * _unit), Vector2(title + 0.24 * _unit, -0.225 * _unit)]:
			var edge := 0.0 if deck == 0 else size.x
			var way := 1.0 if deck == 0 else -1.0
			var y := 0.0 if box.y > 0.0 else size.y
			var cut := 0.08 * _unit
			draw_colored_polygon(PackedVector2Array([Vector2(edge, y), Vector2(edge + way * box.x, y),
				Vector2(edge + way * box.x, y + box.y - signf(box.y) * cut), Vector2(edge + way * (box.x - cut), y + box.y), Vector2(edge, y + box.y)]), Color(NAVY, 0.86))


## Arcs left and right of the dial. The right one fills with the song.
func _draw_ring() -> void:
	var r := _unit * 1.66
	for side: float in [0.0, PI]:
		draw_arc(_middle, r, side - 0.62, side + 0.62, 80, Color(PALE, 0.55), _thin(), true)
		for i in range(-20, 21):
			var way := Vector2.from_angle(side + i * 0.031)
			var long := 0.045 if i % 5 == 0 else 0.02
			draw_line(_middle + way * r, _middle + way * (r - long * _unit), Color(PALE, 0.55), _thin(), true)
	if _live.playing:
		var done := clampf(_live.beat / _live.chart.length, 0.0, 1.0)
		draw_arc(_middle, r + _unit * 0.035, 0.62 - 1.24 * done, 0.62, 80, PALE, _unit * 0.028, true)
		draw_arc(_middle, r + _unit * 0.035, PI - 0.62, PI - 0.62 + 1.24 * fposmod(_live.beat, 16.0) / 16.0, 60, Color(PALE, 0.9), _unit * 0.010, true)


func _draw_sweep() -> void:
	if _sweep >= 1.0:
		return
	var y := _sweep * size.y
	var edge := sqrt(maxf(1.12 - pow((y - _middle.y) / _unit, 2.0), 0.0)) * _unit # stops at the dial
	draw_line(Vector2(0, y), Vector2(_middle.x - edge, y), Color(MINT, 0.9), _thin(), true)
	draw_line(Vector2(_middle.x + edge, y), Vector2(size.x, y), Color(MINT, 0.9), _thin(), true)
	for x: float in [_unit * 0.10, size.x - _unit * 0.10]:
		draw_rect(Rect2(x - _unit * 0.02, y - _unit * 0.02, _unit * 0.04, _unit * 0.04), MINT)


## Boxes on the tips of colonies you can hear, tied together in the order bass to air.
func _draw_marks() -> void:
	for deck in 2:
		var last := Vector2.INF
		for stem in 4:
			var id := deck * 4 + stem
			var lit := _live.energy[id] if _live.playing else 0.3
			if lit < 0.12:
				continue
			for i in 3:
				var at := tip_on_screen(_colonies[id], i * 3 + floori(_live.beat / 4.0))
				if at.distance_to(_middle) < _unit * 1.08:
					continue
				var half := _unit * (0.013 + 0.010 * lit)
				draw_rect(Rect2(at - Vector2.ONE * half, Vector2.ONE * half * 2.0), Color(PALE, 0.35 + 0.65 * lit), false, _thin())
				draw_rect(Rect2(at - Vector2.ONE * half * 0.35, Vector2.ONE * half * 0.7), Color(PALE, 0.35 + 0.65 * lit))
				if last != Vector2.INF:
					draw_line(last, at, Color(PALE, 0.30 * lit), _thin(0.8), true)
				last = at


func _draw_window(deck: int) -> void:
	var area: Vector4 = _windows[deck]
	var from := Vector2(area.x, area.y) * size
	var to := Vector2(area.z, area.w) * size
	if to.x - from.x < 2.0:
		return
	var rect := Rect2(from, to - from)
	draw_rect(rect, Color(PALE, 0.9), false, _thin())
	var dot := _unit * 0.018
	for corner: Vector2 in [from, to, Vector2(from.x, to.y), Vector2(to.x, from.y)]:
		draw_rect(Rect2(corner - Vector2.ONE * dot * 0.5, Vector2.ONE * dot), PALE)
	var id: int = _window_stems[deck]
	var words := "%s %d%%" % [_live.chart.stem_names[id % 4].to_upper(), roundi(_colonies[id].grown * 100.0)]
	var letter := 0.036
	var wide := SANS.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(int(letter * _unit), 11)).x + _unit * 0.03
	var plate := Rect2(Vector2(from.x, to.y), Vector2(wide, _unit * 0.05))
	draw_rect(plate, PALE)
	_write(words, plate.position + Vector2(_unit * 0.015, _unit * 0.037), letter, NAVY)
	_draw_code(Vector2(plate.end.x + _unit * 0.015, to.y + _unit * 0.012), id * 7 + 3, 0.030)


## A bar code made from a number.
func _draw_code(at: Vector2, number: int, height: float) -> void:
	var x := at.x
	for i in 14:
		var wide := 1 + ((number * 31 + i * 17 + i * i * number) % 3)
		if i % 2 == 0:
			draw_rect(Rect2(x, at.y, wide * _unit * 0.0032, height * _unit), Color(PALE, 0.9))
		x += wide * _unit * 0.0032


## Upper left: a white tab with the level, bar and beat.
func _draw_corner_tag() -> void:
	var u := _unit
	var tab := PackedVector2Array([Vector2.ZERO, Vector2(0.62, 0) * u, Vector2(0.55, 0.115) * u, Vector2(0, 0.115) * u])
	draw_colored_polygon(tab, PALE)
	_write("REEF SCAN", Vector2(0.12, 0.078) * u, 0.058, NAVY)
	var bar := maxi(_live.bar() + 1, 0)
	_write("BAR %02d  BEAT %d" % [bar, int(_live.beat_in_bar()) + 1] if _live.playing else "%d BPM" % roundi(_live.chart.bpm),
		Vector2(0.12, 0.175) * u, 0.038, Color(PALE, 0.85))
	for i in 4:
		var on := _live.playing and int(_live.beat_in_bar()) == i
		draw_rect(Rect2((0.12 + i * 0.045) * u, 0.20 * u, 0.034 * u, 0.012 * u), MINT if on else Color(PALE, 0.35))


## Upper right: how loud the eight stems are in the songs, and how healthy the reef is.
func _draw_meters() -> void:
	var u := _unit
	var right := size.x
	var tab := PackedVector2Array([Vector2(right, 0), Vector2(right - 0.62 * u, 0), Vector2(right - 0.55 * u, 0.115 * u), Vector2(right, 0.115 * u)])
	draw_colored_polygon(tab, PALE)
	for i in 8:
		var x := right - (0.50 - i * 0.045) * u
		var tall := (0.008 + 0.080 * _live.loud[i]) * u
		draw_rect(Rect2(x, 0.100 * u - tall, 0.030 * u, tall), NAVY if _live.open[i] > 0.5 else Color(NAVY, 0.35))
	var health := roundi((1.0 - maxf(_hurt.x, _hurt.y)) * 100.0)
	_write("REEF HEALTH %d%%" % health, Vector2(right - 0.12 * u, 0.175 * u), 0.038, Color(PALE, 0.85), HORIZONTAL_ALIGNMENT_RIGHT)
