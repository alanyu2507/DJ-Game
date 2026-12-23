class_name LaserEnds
extends Node3D
## The two ends of a deck's port, and what happens where a laser meets them. Each edge of the
## coming light is a laser. An end that stands on its laser shears it off in sparks; one that
## doesn't lets it run on past the glass. Child of the deck's half, in dial space.

## How far an end may be from its laser, in rim positions, and by how much it slips off.
const REACH := 0.055
const SLIP := 0.02
## Seconds after a move counted as made in which the looser reach of the rules applies, while
## the port is eased onto its light.
const GRACE := 0.6
const RIM := 0.985
const OVERRUN := 0.62
const SPARKS := 150
## Sparks per second while a laser is being cut, and in the burst when it is first cut.
const STEADY := 34.0
const BURST := 34
## Slices of the beam itself that fly off in a burst.
const SLICES := 5

## Per end, how firmly it holds its laser, 0..1, and how much laser reaches the rim.
var held := Vector2.ONE
var lit := Vector2.ZERO
## 1 when both lasers are cut at the same moment, falling to 0.
var burst := 0.0

var _side := 1.0
var _on := [false, false]
var _tips: Array[MeshInstance3D] = []
var _beams: Array[MeshInstance3D] = []
var _dust: MultiMesh
var _sparks: Array[Spark] = []
var _due := Vector2.ZERO
var _next := 0
var _grace := 0.0
var _heat := Vector2.ZERO
var _laser := Color.WHITE
var _random := RandomNumberGenerator.new()

class Spark:
	var at := Vector3.ZERO
	var speed := Vector3.ZERO
	var age := 1.0
	var life := 1.0
	var size := Vector2.ONE # width, and length per unit of speed
	var slice := false


func setup(deck: int, metal: ShaderMaterial, sleeve: Mesh) -> void:
	_side = deck * 2.0 - 1.0
	_random.seed = deck + 1
	for end in 2:
		var tip := _piece(sleeve, metal.duplicate())
		tip.material_override.set_shader_parameter("side", _side)
		tip.material_override.set_shader_parameter("grow", 1.45)
		_tips.append(tip)
		var quad := QuadMesh.new()
		quad.size = Vector2(0.16, 1.0)
		quad.center_offset = Vector3(0.0, 0.5, 0.0)
		var ray := ShaderMaterial.new()
		ray.shader = preload("res://play/dial/laser_ray.gdshader")
		_beams.append(_piece(quad, ray))
	_dust = MultiMesh.new()
	_dust.transform_format = MultiMesh.TRANSFORM_3D
	_dust.use_colors = true
	_dust.mesh = QuadMesh.new()
	_dust.instance_count = SPARKS
	var cloud := MultiMeshInstance3D.new()
	cloud.multimesh = _dust
	cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cloud.custom_aabb = AABB(Vector3(-3, -3, -2), Vector3(6, 6, 4))
	cloud.material_override = ShaderMaterial.new()
	cloud.material_override.shader = preload("res://play/dial/laser_spark.gdshader")
	add_child(cloud)
	for i in SPARKS:
		_sparks.append(Spark.new())
	clear()


func _piece(mesh: Mesh, material: ShaderMaterial) -> MeshInstance3D:
	var piece := MeshInstance3D.new()
	piece.mesh = mesh
	piece.material_override = material
	piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	piece.custom_aabb = AABB(Vector3(-2, -2, -0.4), Vector3(4, 4, 0.8))
	add_child(piece)
	return piece


func paint(palette: Palette) -> void:
	_laser = palette.laser
	for tip in _tips:
		palette.paint_cuff(tip.material_override)
		tip.material_override.set_shader_parameter("light", palette.laser)
		tip.material_override.set_shader_parameter("spark_light", palette.laser.lerp(Color.WHITE, 0.6))
	for beam in _beams:
		beam.material_override.set_shader_parameter("color", palette.laser_loose)


func clear() -> void:
	held = Vector2.ONE
	lit = Vector2.ZERO
	burst = 0.0
	_grace = 0.0
	_heat = Vector2.ZERO
	_on = [false, false]
	for spark in _sparks:
		spark.age = spark.life
	_draw_sparks()


## want: the lasers' places on the rim. running: whether they reach it right now.
func follow(port: Vector2, want: Vector2, running: bool, shown: float, delta: float) -> void:
	_grace = maxf(_grace - delta, 0.0)
	for end in 2:
		var off := absf(port[end] - want[end])
		var reach := REACH + SLIP if _on[end] else REACH
		if _grace > 0.0:
			reach = maxf(reach, Session.ARRIVAL_REACH * 1.5) # wheel and slider may both be off
		_on[end] = running and off < reach
		lit[end] = move_toward(lit[end], 1.0 if running else 0.0, delta * 9.0)
		if running:
			held[end] = lerpf(held[end], 1.0 if _on[end] else 0.0, 1.0 - exp(-14.0 * delta))
		if _on[end]:
			_due[end] += delta * STEADY
			while _due[end] >= 1.0:
				_due[end] -= 1.0
				_throw(end, port[end], 0.55, false)
		var tip := _tips[end].material_override as ShaderMaterial
		for pair in [["port", Vector2(port[end], port[end])], ["fits", 0.12 + 0.88 * held[end] * lit[end]],
				["power", 0.7], ["spark", _heat[end]]]:
			tip.set_shader_parameter(pair[0], pair[1])
		_aim_beam(end, want[end], lit[end] * (1.0 - held[end]) * shown)
	_heat *= exp(-5.0 * delta)
	burst *= exp(-4.5 * delta)
	_move_sparks(delta)


## Both lasers are cut on the beat.
func shear(port: Vector2) -> void:
	if burst > 0.9: # a turn and a new width that end together
		return
	burst = 1.0
	_grace = GRACE
	_heat = Vector2.ONE
	held = Vector2.ONE
	for end in 2:
		for i in BURST:
			_throw(end, port[end], 1.0, false)
		for i in SLICES:
			_throw(end, port[end], 1.0, true)


func _aim_beam(end: int, at: float, strength: float) -> void:
	var beam := _beams[end]
	beam.visible = strength > 0.01
	if not beam.visible:
		return
	var foot := PlayDial.on_rim(0 if _side < 0.0 else 1, at, RIM)
	var out := foot.normalized()
	var length := OVERRUN * (0.35 + 0.65 * strength)
	beam.transform = Transform3D(Basis(Vector3(out.y, -out.x, 0.0), Vector3(out.x, out.y, 0.0) * length, Vector3.BACK), Vector3(foot.x, foot.y, 0.06))
	beam.material_override.set_shader_parameter("strength", strength)


## Off the end, away from the port's middle like filings from a blade, and a little to the player.
func _throw(end: int, at: float, force: float, slice: bool) -> void:
	var spark := _sparks[_next]
	_next = (_next + 1) % SPARKS
	var foot := PlayDial.on_rim(0 if _side < 0.0 else 1, at, RIM + 0.02)
	var out := foot.normalized()
	var along := Vector2(-out.y, out.x) * _side * (1.0 if end == 1 else -1.0)
	var way := (along * _random.randf_range(0.35, 1.0) + out * _random.randf_range(0.1, 0.9)).normalized()
	spark.at = Vector3(foot.x, foot.y, 0.12)
	spark.speed = Vector3(way.x, way.y, _random.randf_range(-0.1, 0.45)) * _random.randf_range(0.5, 1.9) * force
	spark.age = 0.0
	spark.life = _random.randf_range(0.18, 0.6) * (0.55 + 0.45 * force)
	spark.slice = slice
	spark.size = Vector2(0.011, 0.055)
	if slice:
		spark.speed *= 0.8
		spark.life = _random.randf_range(0.4, 0.7)
		spark.size = Vector2(0.02, 0.13)


func _move_sparks(delta: float) -> void:
	for spark in _sparks:
		if spark.age >= spark.life:
			continue
		spark.age += delta
		spark.speed *= exp(-2.2 * delta)
		spark.speed.y -= 1.1 * delta
		spark.at += spark.speed * delta
	_draw_sparks()


func _draw_sparks() -> void:
	for i in SPARKS:
		var spark := _sparks[i]
		var left := 1.0 - spark.age / spark.life
		if left <= 0.0:
			_dust.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 1e-4), Vector3.ZERO))
			_dust.set_instance_color(i, Color.BLACK)
			continue
		var flat_ := Vector2(spark.speed.x, spark.speed.y)
		var way := flat_.normalized() if flat_.length() > 1e-3 else Vector2.UP
		var long := maxf(flat_.length() * spark.size.y, spark.size.x)
		if spark.slice:
			long = spark.size.y * (0.5 + 0.5 * left)
		_dust.set_instance_transform(i, Transform3D(Basis(Vector3(way.y, -way.x, 0.0) * spark.size.x, Vector3(way.x, way.y, 0.0) * long, Vector3.BACK), spark.at))
		var color := _laser.lerp(Color.WHITE, 0.75 * left * left)
		_dust.set_instance_color(i, Color(color.r, color.g, color.b) * minf(left * 1.6, 1.0))
