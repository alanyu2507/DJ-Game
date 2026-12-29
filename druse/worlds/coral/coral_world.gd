class_name CoralWorld
extends World
## A reef watched by a deep-sea scanner. Every stem is a coral colony around the dial: it
## grows while you let it be heard, its hits run up the branches as light, and mistakes
## bleach it. At a drop the whole reef spawns.

const COLONY := "res://worlds/coral/colonies/%s.glb"
## Per stem, bass to air: colony, size, how far from the dial's middle it is rooted, depth, turn.
const STEMS := [
	["boulder", 1.10, 0.60, -1.55, 20.0],
	["cluster", 1.12, 0.62, -1.45, 130.0],
	["antler", 1.12, 0.60, -1.50, 60.0],
	["plume", 1.06, 0.60, -1.65, 200.0],
]
## Smaller, dimmer corals that fill the gaps: rim angle in degrees from straight down
## (right side positive), distance, size, depth, colony, turn.
const BEHIND := [
	[-172.0, 0.80, 0.62, -1.9, "cluster", 10.0], [172.0, 0.82, 0.60, -1.9, "plume", 80.0],
	[-8.0, 0.84, 0.60, -1.8, "plume", 140.0], [14.0, 0.80, 0.62, -2.0, "cluster", 250.0],
	[-78.0, 1.10, 1.00, -2.4, "plume", 300.0], [80.0, 1.10, 1.00, -2.4, "antler", 30.0],
	[-128.0, 1.20, 0.95, -2.6, "antler", 200.0], [126.0, 1.20, 0.95, -2.6, "cluster", 160.0],
	[-36.0, 1.20, 0.90, -2.6, "cluster", 50.0], [38.0, 1.20, 0.90, -2.6, "boulder", 100.0],
]
## Deep and bright color of each stem's coral, left bass to air, then right.
const BODY: Array[Color] = [Color(0.06, 0.60, 0.62), Color(0.08, 0.74, 0.58), Color(0.12, 0.72, 0.42), Color(0.08, 0.66, 0.74),
	Color(0.10, 0.18, 0.78), Color(0.08, 0.34, 0.92), Color(0.10, 0.50, 0.95), Color(0.34, 0.22, 0.88)]
const TIP: Array[Color] = [Color(1.0, 0.92, 0.40), Color(0.72, 1.0, 0.80), Color(0.95, 0.98, 0.50), Color(0.62, 1.0, 0.92),
	Color(0.40, 0.70, 1.0), Color(0.62, 0.92, 1.0), Color(0.80, 0.95, 1.0), Color(1.0, 0.58, 0.82)]
const BLEACHED := Color(0.78, 0.80, 0.84)
## Looks the scanner cycles through, see scan.gdshaderinc. Living color between all others.
const LOOKS: Array[int] = [0, 1, 0, 2, 0, 3]
## Reaction steps per second for each detail setting, in pairs.
const PAIRS: Array[float] = [150.0, 270.0, 360.0]
const PARTICLES: Array[int] = [1500, 4000, 9000]
const GROW_SPEED := 0.22
const WITHER_SPEED := 0.05
## Beats a colony rests between two pulses, and how fast its glow follows the music. Both keep
## big areas from flashing more than three times a second, which can trigger seizures.
const PULSE_REST := 0.99
const GLOW_FOLLOW := 6.0
const TIPS_KEPT := 24
## Distance of the camera from the dial (stage/stage.gd).
static var EYE := Stage.distance_for()

@onready var _sheet: ShaderMaterial = ($Seafloor as MeshInstance3D).material_override
@onready var _flesh: ShaderMaterial = _make_flesh()
@onready var _dust: MultiMeshInstance3D = $Spawn
@onready var _hud: ScannerHud = $Hud/ScannerHud
@onready var _rig: LightRig = $LightRig
@onready var _key: DirectionalLight3D = $Key
@onready var _back: DirectionalLight3D = $Back
@onready var _sun := Vector2(_key.light_energy, _back.light_energy)
@onready var _ambient := environment.ambient_light_energy

var _reaction := Reaction.new()
var _reef := Node3D.new()
var _colonies: Array[Colony] = []
var _camera: Camera3D
var _last_beat := INF
var _look := 0
var _look_before := 0
var _sweep := 0.0
var _sweep_beats := 4.0
var _next_sweep := -INF
var _pairs_due := 0.0
var _hurt := Vector2.ZERO
var _windows: Array[Vector4] = [Vector4.ZERO, Vector4.ZERO]
var _window_stems: Array[int] = [0, 4]
var _tracked := -INF
var _day := 1.0

class Colony:
	var node: Node3D
	var meshes: Array[MeshInstance3D] = []
	var rest: Transform3D
	var deck := 0
	var stem := -1 # none: only scenery
	var grown := 0.0
	var glow := 0.0
	var pulsed := -INF # beat of its last pulse
	## Some branch tips in its own space.
	var tips: Array[Vector3] = []


func _make_flesh() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = load("res://worlds/coral/coral.gdshader")
	return material


func _ready() -> void:
	add_child(_reef)
	_sheet.set_shader_parameter("pattern", _reaction.texture)
	for deck in 2:
		for i in STEMS.size():
			var row: Array = STEMS[i]
			var side := 1.0 if deck == 1 else -1.0
			_plant(row[0], row[1], side * (35.0 + 110.0 * (i + 0.5) / 4.0), row[2], row[3], row[4] + 140.0 * deck, deck, i)
	for row: Array in BEHIND:
		_plant(row[4], row[2], row[0], row[1], row[3], row[5], 0 if row[0] < 0.0 else 1, -1)
	_rig.lit = [_sheet, _flesh, _dust.material_override]
	night = 1.0
	use_detail()


## Roots a colony behind the dial, leaning outwards and a little towards the camera. Size and
## distance are as seen on the dial's plane.
func _plant(mesh_name: String, size: float, degrees: float, away: float, depth: float, turn: float, deck: int, stem: int) -> void:
	var colony := Colony.new()
	colony.deck = deck
	colony.stem = stem
	var angle := deg_to_rad(degrees)
	var outward := Vector3(sin(angle), -cos(angle), 0.0)
	var up := (outward + Vector3(0, 0, 0.08)).normalized()
	var across := up.cross(Vector3.BACK).normalized()
	var basis_ := Basis(across, up, across.cross(up)) * Basis(Vector3.UP, deg_to_rad(turn))
	colony.node = (load(COLONY % mesh_name) as PackedScene).instantiate()
	var far := (EYE - depth) / EYE
	colony.rest = Transform3D(basis_ * size * far, outward * away * far + Vector3(0, 0, depth))
	colony.node.transform = colony.rest
	_reef.add_child(colony.node)
	for mesh: MeshInstance3D in colony.node.find_children("*", "MeshInstance3D", true, false):
		mesh.material_override = _flesh
		mesh.extra_cull_margin = 0.2
		mesh.set_instance_shader_parameter("distance_dim", 1.0 if stem >= 0 else 0.24)
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if stem >= 0 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		colony.meshes.append(mesh)
	colony.grown = 0.4
	colony.tips = _find_tips(colony.meshes[0].mesh)
	_colonies.append(colony)


## Outermost tips, spread over the colony.
func _find_tips(mesh: Mesh) -> Array[Vector3]:
	var arrays := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var found: Array[Vector3] = []
	for i in range(0, verts.size(), 7):
		if colors[i].g < 0.93 or colors[i].r < 0.75:
			continue
		var spot := verts[i]
		if found.all(func(t: Vector3) -> bool: return t.distance_to(spot) > 0.16):
			found.append(spot)
			if found.size() >= TIPS_KEPT:
				break
	return found


func arrange(camera: Camera3D) -> void:
	_camera = camera
	var view := camera.get_viewport().get_visible_rect().size
	var half := Vector2(1.17 * view.x / view.y, 1.17)
	_reaction.half_size = half
	_sheet.set_shader_parameter("half_size", half)
	_hud.camera = camera
	_hud.sparse = sides_taken


func use_detail() -> void:
	_scatter(PARTICLES[detail])
	_rig.use_detail(detail)
	($Key as DirectionalLight3D).shadow_enabled = detail > 0


## A third is plankton, the rest are eggs waiting in the branches.
func _scatter(count: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_custom_data = true
	many.mesh = _dust.multimesh.mesh
	many.instance_count = count
	for i in count:
		var egg := i % 3 > 0
		var at := Vector3(rng.randf_range(-2.4, 2.4), rng.randf_range(-1.7, 1.7), rng.randf_range(-2.0, -0.1))
		if egg:
			var colony := _colonies[rng.randi_range(0, 7)]
			var tip := colony.tips[rng.randi_range(0, colony.tips.size() - 1)]
			at = colony.rest * tip + Vector3(rng.randfn(), rng.randfn(), rng.randfn()) * 0.03
		many.set_instance_transform(i, Transform3D(Basis.IDENTITY, at))
		many.set_instance_custom_data(i, Color(float(egg), rng.randf(), rng.randf(), rng.randf()))
	_dust.multimesh = many
	_dust.custom_aabb = AABB(Vector3(-4, -3, -4), Vector3(8, 7, 6))


func on_strike(deck: int, hit: bool) -> void:
	_rig.on_strike(deck, hit)
	if hit:
		_reaction.seed_power[deck] = 1.0
	else:
		_hurt[deck] = minf(_hurt[deck] + 0.12, 1.0)


func on_arrive(deck: int, control: String) -> void:
	_rig.on_arrive(deck, control)


func on_line(deck: int, caught: bool) -> void:
	_rig.on_line(deck, caught)
	_hurt[deck] = maxf(_hurt[deck] - 0.05, 0.0) if caught else minf(_hurt[deck] + 0.16, 1.0)


func pose(live: Live, delta: float) -> void:
	var jumped := absf(live.beat - _last_beat) > 4.0
	_last_beat = live.beat
	if jumped:
		_hurt = Vector2.ZERO
		_next_sweep = floorf(live.beat / 4.0) * 4.0
		_tracked = -INF
	if not live.paused:
		_scan(live)
		_grow(live, delta, jumped)
		_react(live, delta)
	_rig.play(live, delta)
	# Daylight sinks away as the beat fills up, and the sun wanders over the reef.
	var left := maxf(1.0 - 0.92 * clampf(maxf(_rig.groove, live.build), 0.0, 1.0), live.blaze)
	_day = lerpf(_day, left, 1.0 - exp(-(9.0 if live.blaze > 0.5 else 1.2) * delta))
	_key.light_energy = _sun.x * _day
	_back.light_energy = _sun.y * _day
	_key.rotation = Vector3(-0.85 + 0.25 * sin(live.clock * 0.17), 0.7 * sin(live.clock * 0.11), 0.0)
	environment.ambient_light_energy = _ambient * (0.12 + 0.88 * _day) * minf(_rig.house, 1.2)
	_track(live)
	for material: ShaderMaterial in [_sheet, _flesh]:
		live.feed(material)
		material.set_shader_parameter("scan", _sweep)
		material.set_shader_parameter("day", _day)
		material.set_shader_parameter("look_new", _look)
		material.set_shader_parameter("look_old", _look_before)
		material.set_shader_parameter("windows", _windows)
		material.set_shader_parameter("window_look", 2 if _look != 2 else 0)
	var dust := _dust.material_override as ShaderMaterial
	live.feed(dust)
	dust.set_shader_parameter("since_drop", minf(live.since_drop, 1000.0))
	_hud.modulate.a = 1.0 - 0.96 * live.dark
	_hud.show_live(live, _colonies, _windows, _window_stems, _sweep, _hurt)


## 0..1: how far the reef has come. Rises along the song and leaps at each drop.
func _season(live: Live) -> float:
	if not live.playing:
		return 0.62
	var passed := live.chart.drops.filter(func(at: float) -> bool: return at <= live.beat).size()
	var drops := maxf(live.chart.drops.size(), 1.0)
	return clampf(0.30 * live.beat / live.chart.length + 0.60 * passed / drops, 0.0, 1.0)


func _grow(live: Live, delta: float, jumped: bool) -> void:
	var season := _season(live)
	_hurt *= exp(-0.08 * delta)
	_reef.scale = Vector3.ONE * (1.0 + 0.012 * live.kick + 0.05 * live.drop - 0.03 * live.build)
	for i in _colonies.size():
		var colony := _colonies[i]
		var glow := 0.0
		var pulse := 9.0
		var want := 0.12 + 0.80 * season
		if colony.stem >= 0:
			var id := colony.deck * 4 + colony.stem
			glow = live.energy[id] if live.playing else 0.25 + 0.2 * sin(live.clock * 0.7 + i)
			want = 0.36 + 0.26 * season + (0.34 * live.open[id] if live.playing else 0.1)
			var hit := live.beat - live.since_hit(colony.deck, colony.stem)
			if live.open[id] > 0.3 and hit - colony.pulsed >= PULSE_REST:
				colony.pulsed = hit
			pulse = clampf(live.beat - colony.pulsed, 0.0, 9.0)
		if jumped:
			colony.grown = want
			colony.pulsed = -INF
		colony.glow = lerpf(colony.glow, glow, 1.0 - exp(-GLOW_FOLLOW * delta))
		var speed := (GROW_SPEED + 0.6 * live.drop) if want > colony.grown else WITHER_SPEED
		colony.grown = move_toward(colony.grown, want, speed * delta)
		var phase := i * 1.7
		var turn := Basis(Vector3.UP, 0.10 * sin(live.clock * 0.21 + phase) + live.clock * 0.02)
		colony.node.transform = colony.rest * Transform3D(turn, Vector3.ZERO)
		var pale: float = _hurt[colony.deck]
		var hue := colony.deck * 4 + (colony.stem if colony.stem >= 0 else i % 4)
		for mesh in colony.meshes:
			mesh.set_instance_shader_parameter("grown", colony.grown)
			mesh.set_instance_shader_parameter("glow", colony.glow)
			mesh.set_instance_shader_parameter("pulse", pulse)
			mesh.set_instance_shader_parameter("body", BODY[hue].lerp(BLEACHED, pale))
			mesh.set_instance_shader_parameter("tip", TIP[hue].lerp(BLEACHED, pale))


## A new sweep every two bars, every bar while a drop builds. It lasts half that time.
func _scan(live: Live) -> void:
	if live.since_drop < 0.2 and live.playing: # a drop shows everything alive at once
		_look = 0
		_look_before = 0
		_next_sweep = live.beat - live.since_drop + 8.0
		_sweep = 1.0
		return
	if live.beat >= _next_sweep:
		var gap := 4.0 if live.build > 0.0 else 8.0
		_sweep_beats = gap * 0.5
		var turn := posmod(floori(_next_sweep / gap), LOOKS.size())
		_look_before = _look
		_look = LOOKS[turn]
		_next_sweep += gap
		_sweep = 0.0
	else:
		var gap := _sweep_beats * 2.0
		_sweep = clampf((live.beat - (_next_sweep - gap)) / _sweep_beats, 0.0, 1.0)


func _react(live: Live, delta: float) -> void:
	var season := _season(live)
	for i in 8:
		var want := 1.12 + 0.60 * season + 0.45 * live.energy[i] + 0.5 * live.drop
		_reaction.reach[i] = lerpf(_reaction.reach[i], want, 1.0 - exp(-2.5 * delta))
	for deck in 2:
		var middle := (live.ports[deck * 2] + live.ports[deck * 2 + 1]) * 0.5
		var at := PlayDial.on_rim(deck, middle, 1.22)
		_reaction.seeds[deck * 2] = at.x
		_reaction.seeds[deck * 2 + 1] = at.y
	var since_kick := INF
	for deck in 2:
		if live.open[deck * 4 + 1] > 0.3:
			since_kick = minf(since_kick, live.since_hit(deck, 1))
	_reaction.ripple = 0.75 + minf(since_kick, 4.0) * 0.9
	_reaction.ripple_power = exp(-minf(since_kick, 9.0) * 0.8)
	_pairs_due = minf(_pairs_due + PAIRS[detail] * delta * (1.0 + live.build), 16.0)
	_reaction.run(int(_pairs_due))
	_pairs_due -= int(_pairs_due)
	_reaction.seed_power *= exp(-9.0 * delta)
	_sheet.set_shader_parameter("slip", Vector2(0.02 * live.kick * (0.4 + live.build), 0.0))


## Every two beats each scanner window jumps to a tip of the loudest colony on its side.
func _track(live: Live) -> void:
	if live.beat < _tracked + 2.0 or _camera == null or sides_taken:
		return
	_tracked = floorf(live.beat / 2.0) * 2.0
	var view := _camera.get_viewport().get_visible_rect().size
	for deck in 2:
		var stem := posmod(int(_tracked / 2.0), 4)
		if live.playing:
			for i in 4:
				if live.energy[deck * 4 + i] > live.energy[deck * 4 + stem] + 0.15:
					stem = i
		_window_stems[deck] = deck * 4 + stem
		var spot := _hud.tip_on_screen(_colonies[deck * 4 + stem], posmod(int(_tracked), 5))
		var unit := view.y / 2.34
		var size := Vector2(0.44, 0.32) * unit * (1.0 + 0.25 * sin(_tracked * 2.1))
		var room := view.x * 0.5 - 1.42 * unit # beside the dial and the stem names
		spot.x = clampf(spot.x, size.x * 0.55, room - size.x * 0.5) if deck == 0 \
			else clampf(spot.x, view.x - room + size.x * 0.5, view.x - size.x * 0.55)
		spot.y = clampf(spot.y, unit * 0.30 + size.y * 0.5, view.y - unit * 0.30 - size.y * 0.5)
		var from := (spot - size * 0.5) / view
		var to := (spot + size * 0.5) / view
		_windows[deck] = Vector4(from.x, from.y, to.x, to.y)
