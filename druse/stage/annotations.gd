class_name Annotations
extends Control
## Fine print over the whole picture: edge ruler, corner marks and labels that follow
## things in the world.

const INK := Color(0.09, 0.08, 0.12)
const SERIF := preload("res://stage/fonts/bodoni-moda.woff2")
const MONO := preload("res://stage/fonts/jetbrains-mono.woff2")

## Each tag: { at: Vector3 (world), offset: Vector2 (dial radii), numeral, title, note }
var tags: Array[Dictionary] = []
var camera: Camera3D


func _draw() -> void:
	if camera == null:
		return
	var unit := _on_screen(Vector3(0, 1, 0)).distance_to(_on_screen(Vector3.ZERO))
	var thin := maxf(unit * 0.0022, 1.0)
	var step := unit * 0.219
	for i in range(-12, 13):
		var y := size.y * 0.5 + i * step
		draw_line(Vector2(0, y), Vector2(unit * 0.07, y), Color(INK, 0.6), thin, true)
	var corner := unit * 0.035
	for spot: Vector2 in [Vector2(-1.04, 0.98), Vector2(1.0, 1.03), Vector2(-1.0, -1.5), Vector2(1.72, -0.98), Vector2(-1.8, 0.95)]:
		var at := size * 0.5 + spot * Vector2(unit, -unit)
		var way := -signf(spot.x)
		draw_polyline([at + Vector2(corner * way, 0), at, at + Vector2(0, corner)], Color(INK, 0.7), thin, true)
	var columns := [["TEMPO", "124.00", "-0.016"], ["PHASE", "0.056", "0.069"], ["PHRASE", "03 / 08", "0.012"]]
	for i in columns.size():
		var x := size.x * (0.14 + 0.36 * i)
		for row in 3:
			draw_string(MONO, Vector2(x, size.y - unit * (0.115 - row * 0.038)), columns[i][row],
				HORIZONTAL_ALIGNMENT_LEFT, -1, int(unit * 0.025), Color(INK, 0.85 if row == 0 else 0.65))
	for tag in tags:
		_draw_tag(tag, unit, thin)


func _draw_tag(tag: Dictionary, unit: float, thin: float) -> void:
	var at: Vector2 = _on_screen(tag.at) + tag.offset * Vector2(unit, -unit)
	var plate := Vector2(unit * 0.15, unit * 0.10)
	draw_rect(Rect2(at - Vector2(plate.x * 0.25, 0), Vector2(plate.x * 0.25, plate.y)), Color(0.87, 0.85, 0.88, 0.45))
	draw_rect(Rect2(at, plate * Vector2(0.8, 1)), Color(0.87, 0.87, 0.87, 0.92))
	draw_string(SERIF, at + Vector2(0, plate.y * 0.66), tag.numeral, HORIZONTAL_ALIGNMENT_CENTER, plate.x * 0.8, int(unit * 0.044), INK)
	if tag.title == "":
		return
	var text: Vector2 = at + Vector2(plate.x * 0.95, unit * 0.025)
	var letter := int(unit * 0.024)
	draw_string(MONO, text, tag.title, HORIZONTAL_ALIGNMENT_LEFT, -1, letter, Color(1, 1, 1, 0.75))
	var note_width: float = MONO.get_string_size(tag.note, HORIZONTAL_ALIGNMENT_LEFT, -1, letter).x
	draw_rect(Rect2(text + Vector2(-unit * 0.006, unit * 0.008), Vector2(note_width + unit * 0.012, unit * 0.032)), Color(INK, 0.85))
	draw_string(MONO, text + Vector2(0, unit * 0.033), tag.note, HORIZONTAL_ALIGNMENT_LEFT, -1, letter, Color(1, 1, 1, 0.6))
	var end: Vector2 = text + Vector2(note_width + unit * 0.05, -unit * 0.02)
	draw_polyline([end - Vector2(corner_size(unit), 0), end, end + Vector2(0, corner_size(unit))], Color(1, 1, 1, 0.8), thin, true)
	end.y += unit * 0.1
	draw_polyline([end - Vector2(corner_size(unit), 0), end, end - Vector2(0, corner_size(unit))], Color(1, 1, 1, 0.8), thin, true)


func corner_size(unit: float) -> float:
	return unit * 0.02


func _on_screen(point: Vector3) -> Vector2:
	return camera.unproject_position(point)
