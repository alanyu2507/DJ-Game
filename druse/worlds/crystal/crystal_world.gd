class_name CrystalWorld
extends Node3D
## The amethyst scenery. It only knows where the camera's picture plane is, so the
## stage (dial, glass, light) can be reused with another world.

## Rocks as they should appear on the dial's plane: x, y, size in dial radii, then
## depth behind the dial, mesh, turn (degrees), clarity and tint.
const WIDE := [
	[-1.20, 0.66, 0.57, 1.2, "geode", Vector3(10, 40, 0), 0.75, Color.WHITE],
	[-1.02, -0.80, 0.55, 0.9, "slab", Vector3(0, -30, 12), 0.95, Color.WHITE],
	[1.16, 0.62, 0.52, 1.0, "spire", Vector3(10, 200, 50), 0.35, Color.WHITE],
	[1.08, -0.74, 0.52, 0.8, "knuckle", Vector3(0, 70, -20), 0.35, Color.WHITE],
	[-0.25, 1.02, 0.46, 1.5, "spire", Vector3(0, 110, 70), 0.7, Color.WHITE],
	[0.49, 0.47, 0.27, 0.55, "twin", Vector3(-30, 250, 60), 0.35, Color(0.98, 0.74, 0.84)],
	[-0.16, 0.06, 0.31, 1.3, "twin", Vector3(30, 20, 80), 0.75, Color.WHITE],
	[-1.98, -0.28, 0.26, 2.2, "knuckle", Vector3(60, 10, 0), 0.5, Color.WHITE],
	[1.96, 0.02, 0.23, 2.4, "spire", Vector3(20, 60, 15), 0.3, Color(1.0, 0.86, 0.96)],
	[0.30, -1.22, 0.30, 1.6, "geode", Vector3(100, 60, 0), 0.4, Color.WHITE],
]
const TALL := [
	[-0.16, 1.14, 0.64, 1.2, "geode", Vector3(10, 40, 0), 0.75, Color.WHITE],
	[0.80, 1.58, 0.34, 1.6, "spire", Vector3(0, 110, 70), 0.35, Color(1.0, 0.84, 0.95)],
	[0.86, 0.62, 0.48, 0.9, "twin", Vector3(20, 160, 40), 0.2, Color.WHITE],
	[-0.92, 0.20, 0.57, 1.1, "spire", Vector3(0, 60, 10), 0.4, Color.WHITE],
	[-0.18, 0.04, 0.30, 1.3, "twin", Vector3(30, 20, 80), 0.75, Color.WHITE],
	[-0.58, -1.10, 0.57, 0.8, "slab", Vector3(0, -30, 12), 0.95, Color.WHITE],
	[0.66, -0.98, 0.55, 0.8, "knuckle", Vector3(0, 70, -20), 0.35, Color.WHITE],
	[0.43, -1.84, 0.34, 1.4, "geode", Vector3(100, 60, 0), 0.2, Color.WHITE],
	[0.49, 0.47, 0.27, 0.55, "twin", Vector3(-30, 250, 60), 0.35, Color(0.98, 0.74, 0.84)],
]

## Lime threads tie rocks together: from, to (dial plane), depth at each end.
const WIDE_THREADS := [
	[Vector3(-1.12, 0.52, 0.5), Vector3(-0.60, 0.36, 0.5)],
	[Vector3(-0.05, 1.25, 1.2), Vector3(-0.12, 0.55, 0.9)],
	[Vector3(1.32, 1.40, 1.2), Vector3(1.24, 0.70, 0.9)],
	[Vector3(1.20, -0.85, 0.7), Vector3(1.26, -1.45, 1.2)],
	[Vector3(0.48, 0.45, 0.35), Vector3(0.10, -0.12, 0.9)],
]
const TALL_THREADS := [
	[Vector3(0.84, 1.45, 1.4), Vector3(0.76, 0.70, 0.9)],
	[Vector3(0.12, 1.24, 0.6), Vector3(0.07, 0.80, 0.6)],
	[Vector3(-0.96, 0.50, 0.5), Vector3(-0.60, 0.42, 0.5)],
	[Vector3(0.55, -1.15, 0.8), Vector3(0.48, -1.80, 1.2)],
	[Vector3(0.48, 0.45, 0.35), Vector3(0.10, -0.12, 0.9)],
]
## Which rocks carry a label.
const WIDE_TAGS := [[1, Vector2(-0.42, -0.05), "II", "AMETHYST", "BASS / OPEN"], [3, Vector2(0.62, -0.05), "III", "", ""]]
const TALL_TAGS := [[5, Vector2(-0.36, 0.0), "II", "AMETHYST", "BASS / OPEN"], [6, Vector2(0.33, -0.36), "III", "", ""]]

@export var material: ShaderMaterial
@export var thread_material: Material
@export var drift := 1.0

var _threads: Array[Node3D] = []
var _rocks: Array[Node3D] = []
var _rest: Array[Transform3D] = []
var _tags: Array = []


func arrange(camera: Camera3D, tall: bool) -> void:
	for rock in _rocks:
		rock.queue_free()
	for thread in _threads:
		thread.queue_free()
	_rocks.clear()
	_threads.clear()
	_rest.clear()
	for entry in TALL if tall else WIDE:
		var eye := camera.position
		var reach: float = (eye.z + entry[3]) / eye.z
		var rock: Node3D = load("res://worlds/crystal/rocks/%s.glb" % entry[4]).instantiate()
		rock.position = _place(eye, Vector3(entry[0], entry[1], entry[3]))
		rock.rotation_degrees = entry[5]
		rock.scale = Vector3.ONE * float(entry[2]) * reach
		add_child(rock)
		for mesh: MeshInstance3D in rock.find_children("*", "MeshInstance3D", true, false):
			mesh.material_override = material
			mesh.set_instance_shader_parameter("clarity", entry[6])
			mesh.set_instance_shader_parameter("tint", entry[7])
		_rocks.append(rock)
		_rest.append(rock.transform)
	for ends in TALL_THREADS if tall else WIDE_THREADS:
		_add_thread(_place(camera.position, ends[0]), _place(camera.position, ends[1]))
	_tags = TALL_TAGS if tall else WIDE_TAGS


## Labels for the stage's annotation layer.
func tags() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for tag in _tags:
		out.append({at = _rocks[tag[0]].position, offset = tag[1], numeral = tag[2], title = tag[3], note = tag[4]})
	return out


## Point at depth z behind the dial that is seen at x, y on the dial.
func _place(eye: Vector3, spot: Vector3) -> Vector3:
	return eye + (Vector3(spot.x, spot.y, 0.0) - eye) * ((eye.z + spot.z) / eye.z)


func _add_thread(from: Vector3, to: Vector3) -> void:
	var rod := CylinderMesh.new()
	rod.top_radius = 0.0035
	rod.bottom_radius = 0.0035
	rod.height = from.distance_to(to)
	rod.material = thread_material
	var thread := MeshInstance3D.new()
	thread.mesh = rod
	thread.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	thread.transform = Transform3D(Basis(Quaternion(Vector3.UP, (to - from).normalized())), (from + to) * 0.5)
	add_child(thread)
	_threads.append(thread)


## Slow weightless drift. Called with the scene's own clock so renders repeat exactly.
func pose(time: float) -> void:
	for i in _rocks.size():
		var phase := i * 2.4
		var rest := _rest[i]
		var sway := Vector3(sin(time * 0.31 + phase), sin(time * 0.43 + phase * 1.7), 0.0) * 0.018 * drift
		var turn := Basis(Vector3(0.3, 1.0, 0.2).normalized(), sin(time * 0.17 + phase) * 0.30 * drift)
		_rocks[i].transform = Transform3D(turn * rest.basis, rest.origin + sway)
