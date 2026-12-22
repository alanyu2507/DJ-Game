class_name CrystalRing
extends Node3D
## The crystal world laid out for play: one crystal per stem around the rim, lit by what
## you hear of that stem, and a few plain ones for depth. Meshes and material belong to
## worlds/crystal.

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

@export var world: PackedScene
@export var drift := 1.0

var _rocks: Array[Node3D] = []
var _rest: Array[Transform3D] = []
var _meshes: Array = []
var _material: ShaderMaterial


func _ready() -> void:
	var source: CrystalWorld = world.instantiate()
	_material = source.material
	source.free()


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


## energy: what is heard of each stem, left bass to air, then right.
func pose(time: float, energy: PackedFloat32Array) -> void:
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
