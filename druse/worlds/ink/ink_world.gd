class_name InkWorld
extends World
## Two ink hands reach under the dial, one per deck, and a feathered wing opens behind each.
## A hand points where its wheel points, spreads with its slider, and each finger is one
## stem: little finger bass, ring finger drums, middle finger chords, index finger air.
##
## Drawn in steps, each in a viewport of its own: the figures (3D, as data), a blurred copy,
## the ink that bleeds off them (two viewports that feed each other), and the flat marks.
## ink.gdshader puts them together on one sheet behind the dial.

const FINGERS: Array[String] = ["pinky", "ring", "middle", "index"]
const TIP_LENGTH: Array[float] = [0.21, 0.27, 0.28, 0.26]
const FEATHERS := 26
## Per layer of the wing: feathers' length, width, share of the arm they start from, darkness.
const LAYERS := [[1.30, 0.105, 1.0, 1.0], [0.80, 0.100, 0.93, 0.93], [0.46, 0.085, 0.86, 0.86]]
const FIGURE_HEIGHTS: Array[int] = [540, 800, 1080]
const BLEED_HEIGHTS: Array[int] = [216, 288, 360]
const SOFT_HEIGHT := 270
const DROPS := 4
const BLUE := Vector4(0, 1, 0, 0)
const MAGENTA := Vector4(0, 0, 1, 0)
const ACID := Vector4(0, 0, 0, 1)
const BLACK := Vector4(1, 0, 0, 0)

var _aspect := 16.0 / 9.0
var _eye: Camera3D
var _skeletons: Array[Skeleton3D] = []
var _hand_inks: Array[ShaderMaterial] = []
var _wings: Array[MultiMesh] = []
## Per deck: how far the hand has come in, the wing has opened (and how fast it moves).
var _presence := Vector2.ZERO
var _open := Vector2.ZERO
var _open_speed := Vector2.ZERO
var _aim := Vector2(0.5, 0.5)
var _spread := Vector2(0.5, 0.5)
var _curl := PackedFloat32Array()
var _groove := 0.0
var _dusk := 0.0
var _jolt := 0.0
var _was_drop := 0.0
var _last_step := -INF
var _drops := PackedVector4Array()
var _drop_ink := PackedVector4Array()
var _next_drop := 0

@onready var _rig: LightRig = $LightRig
@onready var _figures: SubViewport = $Figures
@onready var _camera: Camera3D = $Figures/Camera
@onready var _soft: SubViewport = $Soft
@onready var _bleeds: Array[SubViewport] = [$BleedA, $BleedB]
@onready var _marks_view: SubViewport = $Marks
@onready var _marks: InkMarks = $Marks/InkMarks
@onready var _blur := ($Soft/Blur as ColorRect).material as ShaderMaterial
@onready var _water := [($BleedA/Water as ColorRect).material, ($BleedB/Water as ColorRect).material]
@onready var _sheet := ($Sheet as MeshInstance3D).material_override as ShaderMaterial


func _ready() -> void:
	_rig.lit = [_sheet]
	_curl.resize(8)
	_drops.resize(DROPS)
	_drop_ink.resize(DROPS)
	for deck in 2:
		var hand: Node3D = get_node("Figures/Side%d/Hand" % deck)
		var skin: MeshInstance3D = hand.find_children("*", "MeshInstance3D", true, false)[0]
		var ink := ShaderMaterial.new()
		ink.shader = preload("res://worlds/ink/hand.gdshader")
		ink.set_shader_parameter("side", float(deck))
		skin.material_override = ink
		skin.custom_aabb = AABB(Vector3(-3, -3, -3), Vector3(6, 6, 6))
		_hand_inks.append(ink)
		_skeletons.append(hand.find_children("*", "Skeleton3D", true, false)[0])
		_grow_wing(deck)
	_blur.set_shader_parameter("figures", _figures.get_texture())
	for i in 2:
		_water[i].set_shader_parameter("before", _bleeds[1 - i].get_texture())
		_water[i].set_shader_parameter("soft", _soft.get_texture())
	for pair in [["figures", _figures], ["soft", _soft], ["bleed", _bleeds[1]], ["marks", _marks_view]]:
		_sheet.set_shader_parameter(pair[0], pair[1].get_texture())


func arrange(camera: Camera3D) -> void:
	_eye = camera
	var window := get_viewport().get_visible_rect().size
	_aspect = window.x / maxf(window.y, 1.0)
	_fit(_figures, mini(FIGURE_HEIGHTS[detail], int(window.y)))
	_fit(_soft, SOFT_HEIGHT)
	for view in _bleeds:
		_fit(view, BLEED_HEIGHTS[detail])
	_fit(_marks_view, mini(int(window.y), 1440))
	for material: ShaderMaterial in [_blur, _water[0], _water[1], _sheet]:
		material.set_shader_parameter("aspect", _aspect)


func use_detail() -> void:
	_rig.use_detail(detail)
	if _eye:
		arrange(_eye)


func _fit(view: SubViewport, height: int) -> void:
	view.size = Vector2i(roundi(height * _aspect), height)


func on_strike(deck: int, hit: bool) -> void:
	_rig.on_strike(deck, hit)
	_jolt = maxf(_jolt, 0.55 if hit else 0.9)
	if hit:
		var tip := _marks.tips[deck * 4 + 3]
		_pour(tip.normalized() * maxf(tip.length(), 1.12), 0.16, BLUE if deck == 0 else MAGENTA)
		_pour(_marks.tips[deck * 4 + 1].normalized() * 1.22, 0.10, ACID)


func on_line(deck: int, caught: bool) -> void:
	_rig.on_line(deck, caught)
	if not caught:
		_jolt = maxf(_jolt, 0.45)
	elif randf() < 0.5:
		_pour(_marks.tips[deck * 4 + randi() % 4].normalized() * 1.15, 0.045, BLUE if deck == 0 else MAGENTA)


## Lets a drop of colored ink fall into the water.
func _pour(at: Vector2, size: float, ink: Vector4) -> void:
	_drops[_next_drop] = Vector4(at.x, at.y, size, 0.5)
	_drop_ink[_next_drop] = ink
	_next_drop = (_next_drop + 1) % DROPS


func pose(live: Live, delta: float) -> void:
	if _eye == null:
		return
	_camera.global_transform = _eye.global_transform
	_camera.fov = _eye.fov
	_rig.play(live, delta)
	# The room goes dark for the lamps as the beat fills up, and white again in a breakdown.
	var dark := clampf(maxf(0.10 + 0.95 * _rig.groove, 0.85 * live.build), 0.0, 0.94) if live.playing else 0.45
	night = move_toward(night, dark, delta * (1.2 if live.drop > 0.5 else 0.5))
	_sheet.set_shader_parameter("dark", night)
	_feel(live, delta)
	for deck in 2:
		_pose_hand(live, deck, delta)
		_pose_wing(live, deck, delta)
	_draw_marks(live)
	_wet(live, delta)
	_print(live)


## The slow state of the picture: who is in, how full the groove is, how dark the paper.
func _feel(live: Live, delta: float) -> void:
	var drums := 0.0
	for deck in 2:
		var there := 1.0
		if live.playing:
			var hand := live.session.controls.decks[deck]
			there = float(hand.slider > 0.05)
			_aim[deck] = lerpf(_aim[deck], hand.wheel, 1.0 - exp(-9.0 * delta))
			_spread[deck] = lerpf(_spread[deck], hand.slider, 1.0 - exp(-9.0 * delta))
		else:
			_aim[deck] = lerpf(_aim[deck], 0.5 + 0.12 * sin(live.clock * 0.4 + deck * 2.0), 1.0 - exp(-2.0 * delta))
			_spread[deck] = lerpf(_spread[deck], 0.6, 1.0 - exp(-2.0 * delta))
		_presence[deck] = lerpf(_presence[deck], there, 1.0 - exp(-1.8 * delta))
		drums = maxf(drums, live.energy[deck * 4 + 1])
	_groove = lerpf(_groove, clampf(drums * 1.6, 0.0, 1.0), 1.0 - exp(-delta * (3.0 if drums * 1.6 > _groove else 0.55)))
	var dark := (1.0 - _groove) * 0.55 + live.build * 0.45 if live.playing else 0.0
	_dusk = lerpf(_dusk, dark, 1.0 - exp(-delta * (0.9 if dark > _dusk else 1.6)))
	if live.drop > _was_drop + 0.3:
		_jolt = 1.0
		for i in DROPS:
			var angle := deg_to_rad([200.0, 340.0, 150.0, 30.0][i])
			_pour(Vector2.from_angle(angle) * 1.2, 0.30, BLACK if i < 2 else (BLUE if i == 2 else MAGENTA))
	_was_drop = live.drop
	_jolt *= exp(-3.2 * delta)


func _pose_hand(live: Live, deck: int, delta: float) -> void:
	var clock := live.clock + deck * 13.0
	var hand := _skeletons[deck].get_parent_node_3d()
	while hand.name != "Hand":
		hand = hand.get_parent_node_3d()
	var here := smoothstep(0.0, 1.0, _presence[deck])
	var tilt := lerpf(-24.0, 30.0, _aim[deck]) + 3.0 * sin(clock * 0.37)
	var bass := live.energy[deck * 4]
	var at := Vector3(-2.55 - (1.0 - here) * 1.7 + 0.03 * sin(clock * 0.5), lerpf(-0.10, -0.42, _aim[deck]) + 0.03 * sin(clock * 0.61), -0.55)
	at.x += 0.05 * live.kick * live.energy[deck * 4 + 1]
	# Lay the hand down pointing at the dial, index finger on top, turned a little on its side.
	var turn := Basis(Vector3.BACK, deg_to_rad(tilt - 90.0)) * Basis(Vector3.UP, PI + deg_to_rad(28.0 + 8.0 * sin(clock * 0.29)))
	hand.transform = Transform3D(turn.scaled_local(Vector3.ONE * (0.84 + 0.03 * bass)), at)

	var bones := _skeletons[deck]
	bones.set_bone_pose_rotation(bones.find_bone("wrist"), Quaternion(Vector3.RIGHT, 0.10 * sin(clock * 0.43)))
	for stem in 4:
		var i := deck * 4 + stem
		var heard := live.energy[i]
		var want := 0.42 - 0.34 * heard + 0.10 * sin(clock * 0.8 + stem * 1.3)
		if live.playing:
			want += 0.30 * (1.0 - live.open[i])
			want += 0.26 * exp(-7.0 * live.since_hit(deck, stem)) * live.open[i]  # taps along
		_curl[i] = lerpf(_curl[i], want, 1.0 - exp(-22.0 * delta))
		var fan := (stem - 1.5) * lerpf(-0.02, -0.17, _spread[deck])
		for joint in 3:
			var bone := bones.find_bone("%s_%d" % [FINGERS[stem], joint + 1])
			var bend: float = _curl[i] * [0.75, 1.15, 0.80][joint]
			var pose_ := Quaternion(Vector3.RIGHT, bend)
			if joint == 0:
				pose_ = Quaternion(Vector3.BACK, fan) * pose_
			bones.set_bone_pose_rotation(bone, pose_)
		var last := bones.find_bone("%s_3" % FINGERS[stem])
		var tip := bones.global_transform * (bones.get_bone_global_pose(last) * Vector3(0, TIP_LENGTH[stem], 0))
		var pixel := _camera.unproject_position(tip) / Vector2(_figures.size)
		_marks.tips[i] = (pixel - Vector2(0.5, 0.5)) * Vector2(_aspect, -1.0) * 2.34
	bones.set_bone_pose_rotation(bones.find_bone("thumb_1"), Quaternion(Vector3.BACK, -0.10 - 0.25 * _spread[deck] + 0.08 * sin(clock * 0.6)))
	bones.set_bone_pose_rotation(bones.find_bone("thumb_2"), Quaternion(Vector3.BACK, 0.16 + 0.10 * sin(clock * 0.7)))
	bones.set_bone_pose_rotation(bones.find_bone("thumb_3"), Quaternion(Vector3.BACK, 0.20))
	var ink := _hand_inks[deck]
	ink.set_shader_parameter("clock", live.clock)
	ink.set_shader_parameter("presence", smoothstep(0.02, 0.5, here))
	ink.set_shader_parameter("wet", clampf(0.25 + live.energy[deck * 4 + 2] * 1.1, 0.0, 1.0) if live.playing else 0.7)


func _grow_wing(deck: int) -> void:
	var feathers := MultiMesh.new()
	feathers.transform_format = MultiMesh.TRANSFORM_3D
	feathers.use_custom_data = true
	feathers.mesh = _feather()
	feathers.instance_count = FEATHERS * LAYERS.size()
	var wing: MultiMeshInstance3D = get_node("Figures/Side%d/Wing" % deck)
	wing.multimesh = feathers
	wing.custom_aabb = AABB(Vector3(-4, -4, -4), Vector3(8, 8, 8))
	_wings.append(feathers)


## A blade of unit length, narrow at the quill, fullest past the middle, pointed.
static func _feather() -> ArrayMesh:
	const ROWS := 18
	const COLUMNS := 4
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for row in ROWS + 1:
		var v := float(row) / ROWS
		var half := (0.18 + 0.82 * smoothstep(0.0, 0.30, v)) * sqrt(maxf(1.0 - pow(v, 5.0), 0.0))
		for column in COLUMNS + 1:
			var u := float(column) / COLUMNS
			surface.set_uv(Vector2(u, v))
			surface.add_vertex(Vector3((u * 2.0 - 1.0) * half, v, 0.0))
	for row in ROWS:
		for column in COLUMNS:
			var a := row * (COLUMNS + 1) + column
			for corner: int in [a, a + 1, a + COLUMNS + 1, a + 1, a + COLUMNS + 2, a + COLUMNS + 1]:
				surface.add_index(corner)
	return surface.commit()


func _pose_wing(live: Live, deck: int, delta: float) -> void:
	var want := 0.35 + 0.08 * sin(live.clock * 0.5)
	if live.playing:
		var full := live.energy[deck * 4] * 0.6 + live.energy[deck * 4 + 1] * 0.8
		want = clampf(full * 1.15, 0.0, 1.0) * _groove * (1.0 - 0.55 * live.build) + live.drop * 0.25 * _presence[deck]
	# A loose spring: the wing overshoots when it is thrown open.
	var steps := clampi(ceili(delta / 0.017), 1, 4)
	for i in steps:
		var dt := delta / steps
		_open_speed[deck] += ((want - _open[deck]) * 14.0 - _open_speed[deck] * 4.6) * dt
		_open[deck] += _open_speed[deck] * dt
	var open := _open[deck]
	var beat_ := 0.05 * live.kick * open
	var shoulder := Vector2(-0.35, 0.02)
	var elbow := shoulder + Vector2.from_angle(deg_to_rad(lerpf(118.0, 158.0, open))) * lerpf(0.55, 0.95, open)
	var wrist := elbow + Vector2.from_angle(deg_to_rad(lerpf(80.0, 138.0, open) - 30.0 * beat_)) * lerpf(0.30, 0.52, open)
	var feathers := _wings[deck]
	for layer in LAYERS.size():
		var row: Array = LAYERS[layer]
		for i in FEATHERS:
			var s := float(i) / (FEATHERS - 1) # 0 at the body, 1 at the leading tip
			var out := clampf(s / 0.55, 0.0, 1.0)
			var root := shoulder.lerp(elbow, out) if s < 0.55 else elbow.lerp(wrist, (s - 0.55) / 0.45)
			var chance := InkMarks.pick(i + layer * 40.0, deck)
			var angle := lerpf(lerpf(205.0, 238.0, open), lerpf(98.0, 116.0, open), pow(s, 1.25))
			angle += (chance - 0.5) * 7.0 + 2.5 * sin(live.clock * 0.8 + i * 0.5) * open + 60.0 * beat_ * (s - 0.3)
			var length: float = row[0] * (0.62 + 0.50 * s) * lerpf(0.62, 1.0, open) * (0.90 + 0.2 * chance)
			var way := Vector2.from_angle(deg_to_rad(angle))
			var y := Vector3(way.x, way.y, 0.0) * length
			var x: Vector3 = Vector3(way.y, -way.x, 0.0) * row[1] * lerpf(0.8, 1.15, s)
			var z := -1.9 + layer * 0.10 + i * 0.004
			var at := layer * FEATHERS + i
			feathers.set_instance_transform(at, Transform3D(Basis(x, y, Vector3.BACK), Vector3(root.x, root.y, z)))
			feathers.set_instance_custom_data(at, Color(chance, layer / 2.0, row[3] * smoothstep(0.04, 0.35, open), deck))
	var blade := (get_node("Figures/Side%d/Wing" % deck) as MultiMeshInstance3D).material_override as ShaderMaterial
	blade.set_shader_parameter("clock", live.clock)
	blade.set_shader_parameter("flutter", live.build + live.energy[deck * 4 + 3] * 0.3)


func _draw_marks(live: Live) -> void:
	_marks.live = live
	_marks.presence = _presence
	_marks.density = clampf(0.2 + 0.55 * _groove + 0.35 * live.build, 0.0, 1.0)
	var past := clampf(1.3 - live.since_drop / 90.0, 0.0, 1.0) if live.playing else 0.0
	_marks.bold = past * smoothstep(0.35, 0.8, _groove)
	# Marks find the fingertips again on every half beat, and trail behind in between.
	var step := floorf(live.beat * 2.0)
	if step != _last_step:
		_last_step = step
		for i in 8:
			var tip := _marks.tips[i]
			var off := Vector2(InkMarks.pick(i, step) - 0.5, InkMarks.pick(i + 9.0, step) - 0.5) * 0.10
			_marks.locks[i] = tip + off + Vector2(0.0, 0.05)
	_place_windows(live)
	_marks.queue_redraw()


## Two bands across the picture and one window per hand. They jump once a bar at most.
func _place_windows(live: Live) -> void:
	var places := PackedVector4Array()
	var kinds := PackedVector2Array()
	var phrase := floorf(live.beat / 16.0)
	var edge := _aspect * 1.17
	places.append(Vector4(0.0, lerpf(-0.5, 0.75, InkMarks.pick(phrase, 3.0)), edge + 1.0, 0.15))
	kinds.append(Vector2(0, 0.55))
	for deck in 2:
		var bar := floorf(live.beat / 4.0) + deck * 0.5
		var side := 1.0 if deck == 1 else -1.0
		var chance := InkMarks.pick(bar, 17.0)
		var middle := (edge + 1.1) * 0.5
		var spot := Vector2(side * (middle + (chance - 0.5) * 0.25), lerpf(-0.75, 0.85, InkMarks.pick(bar, 29.0)))
		var kind := 3 if chance < 0.40 else (2 if chance < 0.75 else 1)
		var half := Vector2(0.26, 0.15 + 0.10 * InkMarks.pick(bar, 5.0))
		places.append(Vector4(spot.x, spot.y, half.x, half.y))
		kinds.append(Vector2(kind, float(_marks.density > 0.4 and live.playing) * _presence[deck]))
		# A calmer frame around the hand's knuckles
		var palm := (_marks.tips[deck * 4 + 1] + Vector2(side * 1.05, 0.0)).snapped(Vector2(0.06, 0.06))
		places.append(Vector4(palm.x, palm.y, 0.34, 0.12))
		kinds.append(Vector2(0, 0.9 * smoothstep(0.6, 0.95, _presence[deck])))
	places.resize(6)
	kinds.resize(6)
	_marks.windows = places
	_marks.window_kinds = kinds
	_sheet.set_shader_parameter("windows", places)
	_sheet.set_shader_parameter("window_kind", kinds)


func _wet(live: Live, delta: float) -> void:
	_blur.set_shader_parameter("radius", 0.026 + 0.010 * live.build)
	var bass := maxf(live.energy[0], live.energy[4])
	for material: ShaderMaterial in _water:
		for pair in [["clock", live.clock], ["step_time", minf(delta, 0.05) * 0.5], ["flow", 0.8 + 1.1 * bass + 1.2 * live.build],
				["soak", 0.35 + 0.5 * _groove], ["dry", 0.95 - 0.35 * live.build], ["push", live.kick * live.kick * 0.30 + live.drop * live.drop * 0.8],
				["drops", _drops], ["drop_ink", _drop_ink]]:
			material.set_shader_parameter(pair[0], pair[1])
	for i in DROPS:
		_drops[i].w *= exp(-9.0 * delta)


func _print(live: Live) -> void:
	var air := maxf(live.energy[3], live.energy[7])
	var torn := clampf(0.10 * air * _groove + 0.75 * pow(live.build, 3.0) + _jolt, 0.0, 1.0)
	for pair in [["clock", live.clock], ["glitch", torn], ["glitch_seed", fposmod(floorf(live.beat * 2.0), 97.0)],
			["focus", clampf(0.45 + 0.4 * _groove + 0.3 * live.drop - 0.35 * live.build, 0.0, 1.0)], ["dusk", _dusk],
			["stretch", clampf(live.build * 0.8 + live.drop * 0.7 + _jolt * 0.5, 0.0, 1.0)],
			["cells", clampf(0.15 + 0.5 * _groove + 0.4 * live.build, 0.0, 1.0) if live.playing else 0.15]]:
		_sheet.set_shader_parameter(pair[0], pair[1])
