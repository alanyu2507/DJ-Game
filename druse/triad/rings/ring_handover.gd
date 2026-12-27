class_name RingHandover
extends MeshInstance3D
## Tells whose turn it is in a level with two circles, and announces every change, see
## ring_handover.gdshader. The words are RingText's.

## Beats before a change in which it is counted down.
const NOTICE := 4.0

## Per circle, how much it takes part: 0 at rest, 1 in play.
var awake := Vector2.ONE

var _shade := Vector2.ZERO
var _coming := Vector2.ZERO
var _started := Vector2(9.0, 9.0)
var _was := -2


func _init() -> void:
	var sheet := QuadMesh.new()
	sheet.size = Vector2(9.0, 5.0)
	mesh = sheet
	position.z = -0.30
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	material_override = ShaderMaterial.new()
	material_override.shader = preload("res://triad/rings/ring_handover.gdshader")
	material_override.set_shader_parameter("middle", RingPlace.X)


func paint(palette: Palette) -> void:
	material_override.set_shader_parameter("color", palette.edge_light)
	material_override.set_shader_parameter("spin_color", palette.laser)


func clear() -> void:
	awake = Vector2.ONE
	_shade = Vector2.ZERO
	_coming = Vector2.ZERO
	_started = Vector2(9.0, 9.0)
	_was = -2


## `lit`: 0 in the menu, 1 in play.
func follow(level: RingChart, beat: float, clock: float, lit: float, delta: float) -> void:
	visible = level != null and not level.stretches.is_empty() and lit > 0.0
	if not visible:
		return
	var now := level.stretch_at(beat)
	var next := RingHandover.next_of(level, beat)
	var count := 0.0
	var spin := level.stretches[now].name == "both"
	if next >= 0:
		count = NOTICE - (level.stretches[next].start - beat)
		spin = level.stretches[next].name == "both"
	if _was >= -1 and _was != now or (_was == -1 and beat >= 0.0):
		for deck in 2:
			if level.stretches[now].way(deck) != RingChart.Way.REST:
				_started[deck] = 0.0
	_was = now if beat >= 0.0 else -1
	for deck in 2:
		_started[deck] += delta
		var rests := level.way(deck, beat) == RingChart.Way.REST
		var called := next >= 0 and level.stretches[next].way(deck) != RingChart.Way.REST
		_coming[deck] = move_toward(_coming[deck], 1.0 if called else 0.0, delta * 5.0)
		_shade[deck] = move_toward(_shade[deck], (0.45 if called else 1.0) if rests else 0.0, delta * 2.2)
		awake[deck] = move_toward(awake[deck], (0.75 if called else 0.0) if rests else 1.0, delta * 2.6)
	for pair in [["shade", _shade], ["coming", _coming], ["count", count], ["spin", 1.0 if spin else 0.0], ["started", _started], ["clock", clock], ["shown", lit]]:
		material_override.set_shader_parameter(pair[0], pair[1])


## The stretch that starts within NOTICE beats, or -1. The first one is announced in the lead-in.
static func next_of(level: RingChart, beat: float) -> int:
	for i in level.stretches.size():
		var left := level.stretches[i].start - beat
		if left > 0.0 and left <= NOTICE:
			return i
	return -1
