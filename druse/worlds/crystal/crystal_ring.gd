class_name CrystalRing
extends World
## The crystal world laid out for play: one crystal per stem around the rim, lit by what
## you hear of that stem, and a few plain ones for depth. In the studio's light.

const ROCKS := "res://worlds/crystal/rocks/%s.glb"
## Per stem, bass to air: distance from the dial's middle, size, depth behind it, mesh, turn.
const STEMS := [
	[1.40, 0.42, 0.7, "slab", Vector3(0, -30, 12)],
	[1.43, 0.37, 0.9, "knuckle", Vector3(0, 70, -20)],
	[1.42, 0.37, 1.0, "geode", Vector3(10, 40, 0)],
	[1.40, 0.38, 1.2, "spire", Vector3(10, 200, 50)],
]
const TINTS: Array[Color] = [Color(0.94, 0.96, 1.05), Color(1.06, 0.84, 0.95)]
const CLARITY: Array[float] = [0.75, 0.4]
## x, y, size, depth, mesh, turn
const SCENERY := [
	[-0.42, 0.30, 0.34, 1.9, "twin", Vector3(30, 20, 80)],
	[0.46, -0.28, 0.32, 2.1, "geode", Vector3(100, 60, 0)],
	[0.05, 1.20, 0.26, 2.0, "twin", Vector3(-30, 250, 60)],
	[-0.10, -1.22, 0.24, 2.0, "knuckle", Vector3(60, 10, 0)],
	[-2.00, 0.80, 0.17, 2.6, "spire", Vector3(20, 60, 15)],
	[2.02, -0.84, 0.18, 2.6, "twin", Vector3(20, 160, 40)],
	[-2.02, -0.10, 0.13, 3.0, "geode", Vector3(0, 60, 10)],
	[2.00, 0.12, 0.13, 3.0, "slab", Vector3(0, 110, 70)],
]

## Full loudness stops short of the shader's full glow, which would wash out the facets.
const GLOW := 0.62
const SHARDS: Array[int] = [140, 320, 640]

@export var world: PackedScene
@export var drift := 1.0

@onready var _rig: LightRig = $LightRig

var _rocks: Array[Node3D] = []
var _rest: Array[Transform3D] = []
var _meshes: Array = []
var _material: ShaderMaterial
var _shards := MultiMeshInstance3D.new()
var _glass := ShaderMaterial.new()
var _drifted := 0.0
var _spun := 0.0


func _ready() -> void:
	var source: CrystalWorld = world.instantiate()
	_material = source.material
	source.free()
	_glass.shader = load("res://worlds/crystal/shards.gdshader")
	_shards.material_override = _glass
	_shards.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shards.custom_aabb = AABB(Vector3(-9, -6, -9), Vector3(18, 12, 12))
	add_child(_shards)
	_rig.lit = [_material, _glass, stage.paper()]
	_scatter(SHARDS[detail])


## Hangs splinters all through the hall, most of them small.
func _scatter(count: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_custom_data = true
	many.mesh = _splinter()
	many.instance_count = count
	for i in count:
		var at := Vector3(rng.randf_range(-4.6, 4.6), rng.randf_range(-2.7, 2.7), rng.randf_range(-7.6, 1.0))
		many.set_instance_transform(i, Transform3D(Basis.IDENTITY, at))
		many.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), rng.randf(), lerpf(0.016, 0.17, pow(rng.randf(), 5.0))))
	_shards.multimesh = many


## A long six-sided crystal with flat faces.
static func _splinter() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_smooth_group(-1)
	for i in 6:
		var a := Vector3(cos(TAU * i / 6.0) * 0.42, 0.35, sin(TAU * i / 6.0) * 0.42)
		var b := Vector3(cos(TAU * (i + 1) / 6.0) * 0.42, 0.35, sin(TAU * (i + 1) / 6.0) * 0.42)
		var down := Vector3(0, 1.1, 0)
		for corner: Vector3 in [Vector3(0.1, 1.0, 0), a, b, a, a - down, b, b, a - down, b - down, b - down, a - down, Vector3(0, -1.5, 0.05)]:
			surface.add_vertex(corner)
	surface.generate_normals()
	return surface.commit()


func use_detail() -> void:
	_rig.use_detail(detail)
	_scatter(SHARDS[detail])


func on_strike(deck: int, hit: bool) -> void:
	_rig.on_strike(deck, hit)


func on_line(deck: int, caught: bool) -> void:
	_rig.on_line(deck, caught)


func arrange(camera: Camera3D) -> void:
	for rock in _rocks:
		rock.queue_free()
	_rocks.clear()
	_rest.clear()
	_meshes.clear()
	for deck in 2:
		for i in STEMS.size():
			var row: Array = STEMS[i]
			var at := PlayDial.on_rim(deck, (i + 0.5) * 0.25, row[0])
			var turn: Vector3 = row[4] + Vector3(0, 140, 25) * deck
			_add(camera.position, Vector3(at.x, at.y, row[2]), row[1], row[3], turn, CLARITY[deck], TINTS[deck])
	for row: Array in SCENERY:
		_add(camera.position, Vector3(row[0], row[1], row[3]), row[2], row[4], row[5], 0.6, Color.WHITE)


## Places a rock so that it is seen at x, y on the dial's plane although it sits behind it.
func _add(eye: Vector3, spot: Vector3, size: float, mesh_name: String, turn: Vector3, clarity: float, tint: Color) -> void:
	var reach := (eye.z + spot.z) / eye.z
	var rock: Node3D = load(ROCKS % mesh_name).instantiate()
	rock.position = eye + (Vector3(spot.x, spot.y, 0.0) - eye) * reach
	rock.rotation_degrees = turn
	rock.scale = Vector3.ONE * size * reach
	add_child(rock)
	var meshes := rock.find_children("*", "MeshInstance3D", true, false)
	for mesh: MeshInstance3D in meshes:
		mesh.material_override = _material
		mesh.set_instance_shader_parameter("clarity", clarity)
		mesh.set_instance_shader_parameter("tint", tint)
	_rocks.append(rock)
	_rest.append(rock.transform)
	_meshes.append(meshes)


## Daylight while the beat is away, night for the beams once it is in or about to drop.
func pose(live: Live, delta: float) -> void:
	_rig.play(live, delta)
	var dark := clampf(maxf(0.2 + 0.75 * _rig.groove, 0.9 * live.build), 0.0, 0.92)
	night = move_toward(night, dark, delta * (1.2 if live.drop > 0.5 else 0.5))
	_drifted += delta * (0.05 + 0.10 * _rig.groove + 1.1 * live.build * live.build)
	_spun += delta * (0.4 + 0.8 * _rig.groove + 1.5 * _rig.burst)
	for pair in [["drift", _drifted], ["spin", _spun], ["thrown", _rig.thrown], ["burst", _rig.burst]]:
		_glass.set_shader_parameter(pair[0], pair[1])
	_material.set_shader_parameter("night", night)
	var time := live.clock
	var energy := live.energy
	for i in _rocks.size():
		var phase := i * 2.4
		var rest := _rest[i]
		var sway := Vector3(sin(time * 0.31 + phase), sin(time * 0.43 + phase * 1.7), 0.0) * 0.014 * drift
		var turn := Basis(Vector3(0.3, 1.0, 0.2).normalized(), sin(time * 0.17 + phase) * 0.30 * drift)
		var lit := energy[i] if i < energy.size() else 0.0
		_rocks[i].transform = Transform3D(turn * rest.basis * (1.0 + 0.07 * lit), rest.origin + sway)
		if i < energy.size():
			for mesh: MeshInstance3D in _meshes[i]:
				mesh.set_instance_shader_parameter("glow", lit * GLOW)
