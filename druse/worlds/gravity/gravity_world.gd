extends "res://worlds/particles/particle_world.gd"
## Embers that sink through the dark until a drop throws them up again. In the middle three rings turn
## around a dark sun, inside a tunnel of triangles, and towers of light stand along the ground.
##
## It is built on the particle world, with its own forms for the cloth (forms.gdshaderinc), its own
## shape in the middle (shape.gdshaderinc) and warm colors.

const RINGS := 3
const EMBERS := {white = Color(1.0, 0.86, 0.78), gold = Color(1.0, 0.74, 0.40), blue = Color(1.0, 0.50, 0.40), violet = Color(0.80, 0.34, 0.62)}
const CORONA := Color(1.0, 0.56, 0.36)
## How fast the embers run along the cloth, in cloths per beat: while sinking, and more in a chorus and at a drop.
const SINKING := 0.012
const THROWN := 0.045

var _fall := 0.0
## The way the trails climb, 1 up. Embers that sink leave theirs above them.
var _climb := 1.0
var _reach := 0.0


func _init() -> void:
	own_shaders = "res://worlds/gravity"
	# form (0 veil, 1 strands, 2 well, 3 fountain), how loose, how open the tunnel, how far each triangle turns
	program = [[-99, 0, 0.30, 0.25, 0.0]]
	in_chorus = [[3, 0.42, 1.0, 0.06], [3, 0.46, 1.0, 0.12], [1, 0.46, 1.0, 0.09]]
	after_chorus = [[1, 0.24, 0.5, 0.03], [2, 0.26, 0.2, 0.0], [0, 0.55, 0.0, 0.0]]
	corners = []
	for i in 3:
		corners.append(Vector2.UP.rotated(TAU * i / 3.0) * Vector2(1, -1))


func _ready() -> void:
	super()
	for paint: ShaderMaterial in [_dot_paint, _thread_paint]:
		for hue: String in EMBERS:
			paint.set_shader_parameter(hue, EMBERS[hue])
	_frame_paint.set_shader_parameter("white", Color(1.0, 0.80, 0.70))
	_frame_paint.set_shader_parameter("violet", Color(0.95, 0.44, 0.46))
	_frame_paint.set_shader_parameter("box", Vector2(1.75, 1.75))
	_frame_paint.set_shader_parameter("corridor", Vector2(3.3, 3.1))
	_screen.set_shader_parameter("air_color", Vector3(0.095, 0.062, 0.072))
	var light := CORONA.srgb_to_linear()
	_screen.set_shader_parameter("corona", Vector3(light.r, light.g, light.b))


func pose(live: Live, delta: float) -> void:
	var before := _flow
	super(live, delta)
	var up := maxf(_wild, _lift)
	_fall = fposmod(_fall + (_flow - before) * (SINKING + THROWN * up), 1.0)
	_dot_paint.set_shader_parameter("fall", _fall)
	# Between the drops there is little else to see, so the curtains get more light
	_dot_paint.set_shader_parameter("brightness", lerpf(2.1, 1.1, up))
	_thread_paint.set_shader_parameter("brightness", lerpf(2.2, 1.2, up))
	_frame_paint.set_shader_parameter("brightness", lerpf(1.2, 1.8, up))
	_climb = lerpf(_climb, -1.0 if up > 0.3 else 1.0, 1.0 - exp(-delta * 2.0))
	_trails[0].set_shader_parameter("rise", 0.0022 * _climb * delta * 60.0)
	var heard := maxf(live.energy[0], live.energy[4]) if live.playing else 0.3
	_reach = lerpf(_reach, clampf(0.25 + 0.4 * heard + 0.5 * up - 0.3 * live.build, 0.0, 1.0), 1.0 - exp(-delta * 4.0))
	_screen.set_shader_parameter("rays", _reach)
	_screen.set_shader_parameter("rich", 0.45 * up)
	var seen := 1.0 / ((_eye.position.z - FORM_AT.z) * tan(deg_to_rad(_eye.fov * 0.5)))
	_screen.set_shader_parameter("sun", 0.36 * (1.0 - 0.25 * live.build * live.build) * seen)


## The three rings and, as a fourth, the sun. The shader gives them their place.
func _form_mesh(points: int) -> Mesh:
	var uv := PackedVector2Array()
	var part := PackedVector2Array()
	var index := PackedInt32Array()
	for ring in RINGS + 1:
		var around := points * 2 if ring < RINGS else points / 2
		var across := 12 if ring < RINGS else points / 4
		for i in around + 1:
			for k in across + 1:
				if i < around and k < across:
					var at := uv.size()
					index.append_array([at, at + 1, at + across + 1, at + 1, at + across + 2, at + across + 1])
				uv.append(Vector2(float(i) / around, float(k) / across))
				part.append(Vector2(ring, 0))
	var spots := PackedVector3Array()
	spots.resize(uv.size())
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = spots
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = part
	arrays[Mesh.ARRAY_INDEX] = index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
