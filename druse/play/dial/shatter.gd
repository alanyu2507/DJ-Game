class_name Shatter
extends Node3D
## What is left of a strike bar when it is hit: it breaks into splinters of lit glass that
## tumble towards the player, and a wave runs out from the rim. Child of the deck's half.

const PIECES := 220
## Splinters for each full turn of the rim range, so a wide bar breaks into more of them.
const PER_WIDTH := 110.0
const BAR_RADIUS := 0.86
const WAVE_TIME := 0.55

var _deck := 0
var _mesh := MultiMesh.new()
var _pieces: Array[Piece] = []
var _next := 0
var _wave: MeshInstance3D
var _wave_age := WAVE_TIME
var _random := RandomNumberGenerator.new()

class Piece:
	var at := Vector3.ZERO
	var speed := Vector3.ZERO
	var axis := Vector3.UP
	var turn := 0.0
	var spin := 0.0
	var size := Vector3.ONE
	var age := 1.0
	var life := 1.0


func setup(deck: int, studio: Texture2D) -> void:
	_deck = deck
	_random.seed = deck + 11
	_mesh.transform_format = MultiMesh.TRANSFORM_3D
	_mesh.use_colors = true
	_mesh.mesh = _splinter()
	_mesh.instance_count = PIECES
	for i in PIECES:
		_pieces.append(Piece.new())
	var cloud := MultiMeshInstance3D.new()
	cloud.multimesh = _mesh
	cloud.material_override = _material(preload("res://play/dial/splinter.gdshader"))
	cloud.material_override.set_shader_parameter("studio", studio)
	_wave = MeshInstance3D.new()
	_wave.mesh = QuadMesh.new()
	_wave.mesh.size = Vector2(4.0, 4.0)
	_wave.position.z = 0.02
	_wave.material_override = _material(preload("res://play/dial/strike_wave.gdshader"))
	_wave.material_override.set_shader_parameter("side", deck * 2.0 - 1.0)
	for part in [cloud, _wave]:
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		part.custom_aabb = AABB(Vector3(-3, -3, -2), Vector3(6, 6, 5))
		add_child(part)
	clear()


func _material(shader: Shader) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
	return material


## An uneven shard with sharp ends, one unit long.
func _splinter() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ring := [Vector3(0.5, 0.05, 0.1), Vector3(-0.05, -0.1, 0.5), Vector3(-0.5, 0.12, -0.05), Vector3(0.08, 0.0, -0.5)]
	for tip: Vector3 in [Vector3(0.1, 0.62, 0.0), Vector3(-0.12, -0.5, 0.06)]:
		for i in 4:
			var a: Vector3 = ring[i]
			var b: Vector3 = ring[(i + 1) % 4]
			var normal := (b - a).cross(tip - a).normalized()
			tool.set_normal(normal if normal.dot(a + b + tip) > 0.0 else -normal)
			for corner in [a, b, tip]:
				tool.add_vertex(corner)
	return tool.commit()


func paint(palette: Palette) -> void:
	for part in get_children():
		part.material_override.set_shader_parameter("color", palette.strike)


func clear() -> void:
	_wave_age = WAVE_TIME
	for piece in _pieces:
		piece.age = piece.life
	follow(0.0)


## Breaks the bar that covered this part of the rim. A clean hit breaks it harder.
func burst(open: Vector2, clean: bool) -> void:
	var force := 1.0 if clean else 0.6
	_wave_age = 0.0
	_wave.material_override.set_shader_parameter("open", open)
	_wave.material_override.set_shader_parameter("force", force)
	var count := clampi(int((open.y - open.x) * PER_WIDTH), 26, 80)
	for i in count:
		var piece := _pieces[_next]
		_next = (_next + 1) % PIECES
		var share := (i + _random.randf()) / count
		var foot := PlayDial.on_rim(_deck, lerpf(open.x, open.y, share), BAR_RADIUS)
		var out := foot.normalized()
		var along := Vector2(-out.y, out.x) * (share - 0.5) * 1.4
		var way := (out * _random.randf_range(0.35, 1.5) + along + Vector2(_random.randf_range(-0.25, 0.25), _random.randf_range(-0.1, 0.4))) * force
		piece.at = Vector3(foot.x, foot.y, 0.15)
		piece.speed = Vector3(way.x, way.y, _random.randf_range(0.3, 1.5) * force)
		piece.axis = Vector3(_random.randfn(), _random.randfn(), _random.randfn() + 0.01).normalized()
		piece.turn = _random.randf() * TAU
		piece.spin = _random.randf_range(-11.0, 11.0)
		# A few big pieces among many small ones
		var size := 0.036 + 0.105 * pow(_random.randf(), 2.2)
		piece.size = Vector3(size * 0.42, size * _random.randf_range(1.0, 1.7), size * 0.34)
		piece.age = 0.0
		piece.life = _random.randf_range(0.55, 1.2)


func follow(delta: float) -> void:
	_wave_age += delta
	_wave.visible = _wave_age < WAVE_TIME
	_wave.material_override.set_shader_parameter("age", _wave_age / WAVE_TIME)
	for i in PIECES:
		var piece := _pieces[i]
		piece.age += delta
		var left := 1.0 - piece.age / piece.life
		if left <= 0.0:
			_mesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 1e-4), Vector3.ZERO))
			continue
		piece.speed *= exp(-1.7 * delta)
		piece.speed.y -= 1.5 * delta
		piece.at += piece.speed * delta
		piece.turn += piece.spin * delta
		_mesh.set_instance_transform(i, Transform3D(Basis(piece.axis, piece.turn) * Basis.from_scale(piece.size * smoothstep(0.0, 0.35, left)), piece.at))
		_mesh.set_instance_color(i, Color(left, 0.0, 0.0)) # how hot it still is
