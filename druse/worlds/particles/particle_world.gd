extends World
## A dark space of light threads, a wireframe box and up to a million dots.
##
## Everything see-through is drawn into its own viewport, at exactly the size the scene is
## drawn, and shown on an opaque sheet behind the dial. So the dial's glass can blur it, it
## stays sharp, and its trails can feed back into themselves.

## Dots per batch, and how many batches each detail setting shows.
const BATCH := 200_000
const BATCHES: Array[int] = [1, 2, 5]
const THREADS_ALONG: Array[int] = [50, 80, 130]
const THREADS_ACROSS: Array[int] = [80, 130, 210]
const FRAMES := 26
## The form of the cloth over the level. Each row holds from its beat until the next, easing in
## over `EASE` beats that end on the beat: form (0 sheet, 1 tunnel, 2 sea, 3 spiral), how loose
## the dots are, how open the corridor is, and how far each frame turns.
const PROGRAM := [
	[-99, 0, 0.16, 0.0, 0.0],
	[32, 1, 0.12, 0.7, 0.0],
	[64, 2, 0.30, 1.0, 0.0],
	[96, 1, 0.20, 1.0, 0.05],
	[136, 0, 0.34, 0.0, 0.0],
	[160, 3, 0.42, 1.0, 0.0],
	[192, 2, 0.34, 1.0, 0.0],
	[224, 1, 0.26, 1.0, 0.09],
	[256, 3, 0.40, 0.5, 0.0],
	[284, 0, 0.62, 0.0, 0.0],
]
const EASE := 12.0
## Beats in the level the program was written for; longer songs stretch it.
const WRITTEN_FOR := 288.0

var _view := SubViewport.new()
var _eye := Camera3D.new()
var _dots: Array[MeshInstance3D] = []
var _threads := MeshInstance3D.new()
var _trail_views: Array[SubViewport] = []
var _trails: Array[ShaderMaterial] = []
var _dot_paint := _paint("dots")
var _thread_paint := _paint("threads")
var _frame_paint := _paint("frames")
var _screen := _paint("screen")
var _camera: Camera3D

@onready var _rig: LightRig = $LightRig

var _flow := 0.0
var _travel := 0.0
var _last_beat := 0.0
var _since_strike := Vector2(99, 99)
var _strike_power := Vector2.ZERO
var _tear := 0.0
var _order := 1.0
## The drop's light, let in over half a second: a jump in brightness would be a flash.
var _lift := 0.0


func _ready() -> void:
	_view.own_world_3d = true
	_view.use_hdr_2d = true
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_view.positional_shadow_atlas_size = 0
	add_child(_view)
	var dark := Environment.new()
	dark.background_mode = Environment.BG_COLOR
	dark.background_color = Color.BLACK
	_eye.environment = dark
	_view.add_child(_eye)
	var cloud := _dot_mesh()
	for i in BATCHES[-1]:
		var dots := _add(cloud, _dot_paint)
		dots.set_instance_shader_parameter("batch", float(i))
		_dots.append(dots)
	_threads = _add(_thread_mesh(), _thread_paint)
	_add(_frame_mesh(), _frame_paint)
	_frame_paint.set_shader_parameter("frames", float(FRAMES))
	_build_trails()
	var sheet := MeshInstance3D.new()
	sheet.mesh = QuadMesh.new()
	sheet.material_override = _screen
	sheet.custom_aabb = AABB(Vector3(-50, -50, -50), Vector3(100, 100, 100))
	add_child(sheet)
	_screen.set_shader_parameter("scene", _view.get_texture())
	_screen.set_shader_parameter("trails", _trail_views[0].get_texture())
	_rig.lit = [_dot_paint, _thread_paint, _screen]
	night = 1.0
	use_detail()


func _paint(file: String) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = load("res://worlds/particles/%s.gdshader" % file)
	return material


func _add(mesh: Mesh, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = AABB(Vector3(-50, -50, -50), Vector3(100, 100, 100))
	_view.add_child(node)
	return node


## Two half-size viewports: the first adds the new picture to the old, the second keeps it
## for the next frame, because a viewport can't read itself.
func _build_trails() -> void:
	for i in 2:
		var view := SubViewport.new()
		view.disable_3d = true
		view.use_hdr_2d = true
		view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		var paper := ColorRect.new()
		paper.set_anchors_preset(Control.PRESET_FULL_RECT)
		paper.material = _paint("trails")
		view.add_child(paper)
		add_child(view)
		_trail_views.append(view)
		_trails.append(paper.material)
	_trails[0].set_shader_parameter("fresh", _view.get_texture())
	_trails[0].set_shader_parameter("before", _trail_views[1].get_texture())
	_trails[1].set_shader_parameter("before", _trail_views[0].get_texture())
	_trails[1].set_shader_parameter("copy_only", true)


func arrange(camera: Camera3D) -> void:
	_camera = camera
	_eye.fov = camera.fov
	_eye.near = 0.2
	_eye.far = 60.0
	_fit_views()


## Follows the window and the supersampling setting, so dots land pixel for pixel.
func _fit_views() -> void:
	var main := get_viewport()
	var window := main.get_visible_rect().size
	var size := Vector2i((window * main.scaling_3d_scale).round())
	if _view.size == size:
		return
	_view.size = size
	for view in _trail_views:
		view.size = Vector2i(window * 0.5)
	_trails[0].set_shader_parameter("aspect", window.x / window.y)


func use_detail() -> void:
	for i in _dots.size():
		_dots[i].visible = i < BATCHES[detail]
	_dot_paint.set_shader_parameter("share", pow(float(BATCHES[-1]) / BATCHES[detail], 0.6))
	_threads.mesh = _thread_mesh()
	_rig.use_detail(detail)


func on_strike(deck: int, hit: bool) -> void:
	_rig.on_strike(deck, hit)
	if hit:
		_since_strike[deck] = 0.0
		_strike_power[deck] = 1.0
	else:
		_tear = maxf(_tear, 0.6)


func on_arrive(deck: int, control: String) -> void:
	_rig.on_arrive(deck, control)


func on_line(deck: int, caught: bool) -> void:
	_rig.on_line(deck, caught)
	if not caught:
		_tear = maxf(_tear, 0.8)


func pose(live: Live, delta: float) -> void:
	_fit_views()
	_rig.play(live, delta)
	_eye.transform = _camera.transform
	_eye.fov = _camera.fov
	_dot_paint.set_shader_parameter("focus", _eye.position.z + 2.5)
	var step := clampf(live.beat - _last_beat, 0.0, 1.0)
	_last_beat = live.beat
	var now := _program(live.beat * WRITTEN_FOR / live.chart.length if live.playing else -90.0)
	var push := 1.0 + 1.5 * live.drop + 0.6 * live.build
	_flow += step * push
	_travel += step * lerpf(0.0, 0.5 + 1.5 * live.drop, now.open)
	_since_strike += Vector2.ONE * step
	_strike_power *= exp(-0.9 * step)
	_tear *= exp(-5.0 * delta)
	if live.session and not live.paused:
		for deck in 2:
			var fits := live.session.overlap(deck)
			if live.session.scored[deck] and fits >= 0.0 and fits < 0.4 and not live.chart.in_gap(deck, live.beat):
				_tear = maxf(_tear, 0.35)
	_lift = lerpf(_lift, live.drop, 1.0 - exp(-delta / (0.22 if live.drop > _lift else 0.05)))
	_order = lerpf(_order, live.purity, 1.0 - exp(-delta))

	# The drop throws the dust out, and it settles over the following bars.
	var burst := 0.0
	if live.since_drop < 64.0:
		burst = (1.0 - exp(-live.since_drop * 1.6)) * exp(-live.since_drop / 14.0) * 0.95
	var loose: float = now.loose + 0.40 * _lift - 0.22 * live.build + 0.12 * (1.0 - _order)
	for paint: ShaderMaterial in [_dot_paint, _thread_paint]:
		live.feed(paint)
		for pair in [["forms", now.forms], ["flow", _flow], ["loosen", clampf(loose, 0.0, 1.0)], ["burst", burst],
				["swirl", live.build], ["tear", _tear], ["waves", _since_strike], ["wave_power", _strike_power], ["drop", _lift]]:
			paint.set_shader_parameter(pair[0], pair[1])
	live.feed(_frame_paint)
	_frame_paint.set_shader_parameter("travel", _travel)
	_frame_paint.set_shader_parameter("open", now.open)
	_frame_paint.set_shader_parameter("twist", now.twist + 0.02 * live.build * now.open)
	var frames := delta * 60.0
	_trails[0].set_shader_parameter("keep", pow(0.90 + 0.05 * _lift, frames))
	_trails[0].set_shader_parameter("zoom", (0.004 + 0.010 * live.drop + 0.006 * now.open) * frames)
	_trails[0].set_shader_parameter("turn", (0.0010 * sin(live.clock * 0.2) + 0.004 * live.build) * frames)
	_trails[0].set_shader_parameter("seconds", live.clock)
	live.feed(_screen)
	_screen.set_shader_parameter("trail_amount", 0.34 + 0.12 * _lift)
	_screen.set_shader_parameter("split", 0.010 * _lift * exp(-live.since_drop * 0.25))
	_screen.set_shader_parameter("gray", 0.42 - 0.27 * live.build + 0.15 * _lift)
	_screen.set_shader_parameter("slip", live.miss_flash)
	_screen.set_shader_parameter("meters", 1.0 if live.playing else 0.0)


## What the program asks for at a beat.
func _program(beat: float) -> Dictionary:
	var out := {forms = _form(PROGRAM[0][1]), loose = PROGRAM[0][2], open = PROGRAM[0][3], twist = PROGRAM[0][4]}
	for i in range(1, PROGRAM.size()):
		var row: Array = PROGRAM[i]
		var part := smoothstep(row[0] - EASE, row[0], beat)
		if part <= 0.0:
			break
		out.forms = out.forms.lerp(_form(row[1]), part)
		out.loose = lerpf(out.loose, row[2], part)
		out.open = lerpf(out.open, row[3], part)
		out.twist = lerpf(out.twist, row[4], part)
	return out


func _form(index: int) -> Vector4:
	var form := Vector4.ZERO
	form[index] = 1.0
	return form


## The shader places the dots by their number, so the mesh only has to have enough of them.
func _dot_mesh() -> ArrayMesh:
	var spots := PackedVector3Array()
	spots.resize(BATCH)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = spots
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_POINTS, arrays)
	return mesh


func _thread_mesh() -> ArrayMesh:
	var build := Ribbons.new()
	for i in THREADS_ALONG[detail]:
		var v := (i + 0.5) / THREADS_ALONG[detail] * 2.0 - 1.0
		build.line(Vector2(0, v), Vector2(1, v), 260, 0.0)
	for i in THREADS_ACROSS[detail]:
		var u := (i + 0.5) / THREADS_ACROSS[detail]
		build.line(Vector2(u, -1), Vector2(u, 1), 150, 1.0)
	return build.mesh()


func _frame_mesh() -> ArrayMesh:
	var spots := PackedVector3Array()
	var ends := PackedVector3Array()
	var flips := PackedVector2Array()
	var sides := PackedVector2Array()
	var corners: Array[Vector2] = [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
	var segment := func(a: Vector3, b: Vector3, rail: float) -> void:
		for point in [[a, b, 1, -1], [a, b, 1, 1], [b, a, -1, 1], [a, b, 1, -1], [b, a, -1, 1], [b, a, -1, -1]]:
			spots.append(point[0])
			ends.append(point[1])
			flips.append(Vector2(point[2], 0))
			sides.append(Vector2(point[3], rail))
	for i in FRAMES:
		for k in 4:
			var a := corners[k]
			var b := corners[(k + 1) % 4]
			segment.call(Vector3(a.x, a.y, i), Vector3(b.x, b.y, i), 0.0)
			if i < FRAMES - 1:
				segment.call(Vector3(a.x, a.y, i), Vector3(a.x, a.y, i + 1), 1.0)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = spots
	arrays[Mesh.ARRAY_CUSTOM0] = _flat(ends)
	arrays[Mesh.ARRAY_TEX_UV] = flips
	arrays[Mesh.ARRAY_TEX_UV2] = sides
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {},
		Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	return mesh


func _flat(points: PackedVector3Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for point in points:
		out.append_array([point.x, point.y, point.z])
	return out


## Collects ribbons into one mesh. The shader gives them their place and width.
class Ribbons:
	var _spots := PackedVector3Array()
	var _uv := PackedVector2Array()
	var _side := PackedVector2Array()
	var _index := PackedInt32Array()

	func line(from: Vector2, to: Vector2, pieces: int, kind: float) -> void:
		for i in pieces + 1:
			var first := _uv.size()
			var at := from.lerp(to, float(i) / pieces)
			for side in [-1.0, 1.0]:
				_spots.append(Vector3.ZERO)
				_uv.append(at)
				_side.append(Vector2(side, kind))
			if i < pieces:
				_index.append_array([first, first + 1, first + 2, first + 1, first + 3, first + 2])

	func mesh() -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _spots
		arrays[Mesh.ARRAY_TEX_UV] = _uv
		arrays[Mesh.ARRAY_TEX_UV2] = _side
		arrays[Mesh.ARRAY_INDEX] = _index
		var out := ArrayMesh.new()
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return out
