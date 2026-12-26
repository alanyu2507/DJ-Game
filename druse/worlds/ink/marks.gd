class_name InkMarks
extends Control
## Everything flat and exact in the ink world: tracking marks on the hands, rulers, black
## shapes that lock onto the beat. Drawn in a viewport of its own, so ink.gdshader can
## tear it together with the ink.

const BLACK := Color(0.035, 0.04, 0.06)
const BLUE := Color(0.07, 0.18, 0.96)
const MAGENTA := Color(0.90, 0.26, 0.74)
const ACID := Color(0.85, 1.0, 0.22)
const SKY := Color(0.33, 0.62, 0.90)
const TAPE := Color(0.90, 0.93, 0.95)
const MONO := preload("res://stage/fonts/jetbrains-mono.woff2")
## Places for black shapes, in dial radii from the middle of the outer strip: x, y, size.
const SPOTS := [Vector3(0.02, 0.92, 0.17), Vector3(-0.18, -0.72, 0.13), Vector3(0.24, 0.36, 0.10), Vector3(0.10, -0.42, 0.15)]

var live: Live
## Per finger (left bass to air, then right): place of the tip in dial radii, y up.
var tips := PackedVector2Array()
## Per finger, where the mark sits. It jumps to the tip on the beat.
var locks := PackedVector2Array()
var presence := Vector2.ZERO
## 0..1, how many marks and shapes there are.
var density := 0.0
## 0..1, the bold black shapes and color bars of the drop.
var bold := 0.0
var windows := PackedVector4Array()
var window_kinds := PackedVector2Array()

## Without shapes and windows, see World.sides_taken.
var sparse := false

var _unit := 100.0


func _init() -> void:
	tips.resize(8)
	locks.resize(8)


func _draw() -> void:
	if live == null:
		return
	_unit = size.y / 2.34
	if bold > 0.01:
		_draw_bars()
		if not sparse:
			_draw_shapes()
	_draw_grid()
	if sparse:
		return
	_draw_windows()
	for i in 8:
		_draw_lock(i)
	_draw_crosses()


func _at(x: float, y: float) -> Vector2:
	return size * 0.5 + Vector2(x, -y) * _unit


## Middle of the strip between the dial and the edge of the picture.
func _strip() -> float:
	return (1.12 + size.x / size.y * 1.17) * 0.5


func _thin() -> float:
	return maxf(_unit * 0.0032, 1.0)


func _square(middle: Vector2, half: float, color: Color, filled := true) -> void:
	var rect := Rect2(middle - Vector2(half, half), Vector2(half, half) * 2.0)
	if filled:
		draw_rect(rect, color)
	else:
		draw_rect(rect, color, false, _thin() * 1.4)


func _words(words: String, at: Vector2, color: Color, letter := 0.03) -> void:
	draw_string(MONO, at.round(), words, HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(int(letter * _unit), 10), color)


## 0..1 pseudo-random number that only changes when its arguments do.
static func pick(a: float, b := 0.0) -> float:
	return fposmod(sin(a * 127.1 + b * 311.7) * 43758.5453, 1.0)


func _draw_lock(i: int) -> void:
	var deck := i / 4
	var stem := i % 4
	var here := presence[deck]
	var heard := live.energy[i]
	if here < 0.25 or (live.playing and live.open[i] < 0.05 and heard < 0.02):
		return
	var spot := _at(locks[i].x, locks[i].y)
	var tip := _at(tips[i].x, tips[i].y)
	var half := _unit * (0.018 + 0.016 * heard)
	var hot := live.since_hit(deck, stem) < 0.25
	var color := MAGENTA if hot and stem == 1 else BLUE
	_square(spot, half, color, hot)
	draw_line(spot, tip, Color(color, 0.7), _thin(), true)
	draw_circle(tip, _unit * 0.007, color)
	var side := 1.0 if deck == 0 else -1.0
	var words := "%s %.2f" % [live.chart.stem_names[stem].to_upper(), heard]
	var at := spot + Vector2(half + _unit * 0.02, _unit * 0.012)
	if side > 0.0:
		at = spot + Vector2(-half - _unit * 0.02 - words.length() * _unit * 0.0182, _unit * 0.012)
	# On paper-colored tape, so it can be read on ink too.
	draw_rect(Rect2(at + Vector2(-0.010, -0.027) * _unit, Vector2(words.length() * 0.0182 + 0.020, 0.036) * _unit), Color(TAPE, 0.92))
	_words(words, at, color)
	# A little meter that follows the stem
	for step in 6:
		var on := heard * 6.0 > step
		var tick := spot + Vector2((step - 2.5) * _unit * 0.014, half + _unit * 0.022)
		if on:
			_square(tick, _unit * 0.0045, color)


func _draw_crosses() -> void:
	var bar := floorf(live.beat / 2.0)
	var count := int(density * 9.0)
	for deck in 2:
		for i in count:
			var seed_ := bar + deck * 50.0
			var x := (_strip() + (pick(i, seed_) - 0.5) * (_strip() - 1.12) * 1.9) * (1.0 if deck == 1 else -1.0)
			var y := (pick(i + 20.0, seed_) - 0.5) * 2.1
			if Vector2(x, y).length() < 1.1:
				continue
			var at := _at(x, y)
			var arm := _unit * 0.017
			var color := MAGENTA if i % 4 == 3 else ACID
			if i % 4 == 3:
				draw_rect(Rect2(at - Vector2(_unit * 0.05, _unit * 0.006), Vector2(_unit * 0.10, _unit * 0.012)), color)
				continue
			# Acid yellow is only visible on ink, so it carries a dark twin on paper.
			for part: Array in [[Color(BLACK, 0.85), 3.4], [color, 1.6]]:
				draw_line(at - Vector2(arm, 0), at + Vector2(arm, 0), part[0], _thin() * part[1])
				draw_line(at - Vector2(0, arm), at + Vector2(0, arm), part[0], _thin() * part[1])


func _draw_windows() -> void:
	for i in windows.size():
		var alpha := window_kinds[i].y
		if alpha < 0.05:
			continue
		var w := windows[i]
		var color := Color(BLUE, alpha)
		var arm := _unit * 0.032
		for sx: float in [-1.0, 1.0]:
			for sy: float in [-1.0, 1.0]:
				var corner := _at(w.x + w.z * sx, w.y + w.w * sy)
				draw_polyline([corner - Vector2(arm * sx, 0), corner, corner + Vector2(0, arm * sy)], color, _thin() * 1.4)
		if window_kinds[i].x == 0.0:
			var outer := signf(w.x)
			var bar := _at(w.x - outer * (w.z + 0.03), w.y)
			draw_rect(Rect2(bar - Vector2(_unit * 0.014, w.w * _unit), Vector2(_unit * 0.028, w.w * 2.0 * _unit)), color)


## Rows of small dots and ticks along the outer edge, the pace of the song.
func _draw_grid() -> void:
	var edge := size.x / size.y * 1.17
	var now := int(floorf(live.beat_in_bar() * 2.0))
	for deck in 2:
		var side := 1.0 if deck == 1 else -1.0
		for i in 8:
			var at := _at(side * (edge - 0.17), 0.30 - i * 0.045)
			var on := i == now
			_square(at, _unit * (0.013 if on else 0.006), MAGENTA if on else Color(BLUE, 0.8))
		if presence[deck] > 0.3:
			for row in 5:
				for column in 5:
					var lit := pick(row * 7.0 + column, floorf(live.beat * 2.0) + deck * 9.0) < live.energy[deck * 4 + 1] * 0.9
					_square(_at(side * (edge - 0.13 - column * 0.032), 1.03 - row * 0.032), _unit * (0.011 if lit else 0.004), BLACK)


## Colored light columns at both sides, as tall as the drums are loud.
func _draw_bars() -> void:
	for deck in 2:
		var side := 1.0 if deck == 1 else -1.0
		var x := side * (_strip() + 0.20)
		var drums := live.energy[deck * 4 + 1]
		var grow := clampf(bold * 1.4, 0.0, 1.0)
		var tall := grow * (1.75 + 0.5 * drums)
		draw_rect(Rect2(_at(x, tall * 0.5), Vector2(_unit * 0.085, tall * _unit)), Color(SKY, 0.88 * presence[deck]))
		var thin := _at(x + side * 0.115 + (0.03 if side < 0.0 else 0.0), 1.17)
		var full := Vector2(_unit * 0.042, 2.34 * _unit * grow)
		var top := Color(ACID, presence[deck])
		var bottom := Color(0.42, 0.98, 0.86, presence[deck])
		draw_polygon([thin, thin + Vector2(full.x, 0), thin + full, thin + Vector2(0, full.y)], [top, top, bottom, bottom])


## Black arcs, half discs, squares. Each takes its turn on a drum hit and holds for a bar.
func _draw_shapes() -> void:
	for deck in 2:
		if presence[deck] < 0.3:
			continue
		var side := 1.0 if deck == 1 else -1.0
		for i in SPOTS.size():
			var turn := floorf((live.beat - i) / 4.0)
			var age := live.beat - i - turn * 4.0
			if pick(i + deck * 11.0, turn) > bold * 0.85:
				continue
			var spot: Vector3 = SPOTS[i]
			var middle := _at(side * (_strip() + spot.x), spot.y)
			var grow := 1.0 - exp(-age * 9.0)
			var leave := 1.0 - smoothstep(3.6, 4.0, age)
			var reach := spot.z * _unit * grow * leave
			if reach < 2.0:
				continue
			var start := floorf(pick(i + 3.0, turn) * 4.0) * PI * 0.5
			var kind := int(pick(i + 7.0, turn + deck) * 4.0)
			if kind == 0:
				_ring(middle, reach * 0.55, reach * 1.35, start, PI * 0.5 * grow)
			elif kind == 1:
				_ring(middle, 0.0, reach, start, PI)
				_ring(middle, reach * 1.12, reach * 1.2, start + PI, PI)
			elif kind == 2:
				for k in 9:
					if pick(k, turn + i) < 0.6:
						_square(middle + Vector2(k % 3 - 1, k / 3 - 1) * reach * 0.62, reach * 0.27, BLACK)
			else:
				_square(middle, reach * 0.62, BLACK)
				_square(middle, reach * 0.18, ACID)


func _ring(middle: Vector2, inner: float, outer: float, from: float, span: float) -> void:
	var points := PackedVector2Array()
	const PIECES := 28
	for i in PIECES + 1:
		points.append(middle + Vector2.from_angle(from + span * i / PIECES) * outer)
	if inner > 0.0:
		for i in range(PIECES, -1, -1):
			points.append(middle + Vector2.from_angle(from + span * i / PIECES) * inner)
	if span > 0.02:
		draw_colored_polygon(points, BLACK)
