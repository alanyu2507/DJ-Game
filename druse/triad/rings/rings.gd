class_name Rings
extends Node3D
## Draws the two circles of glass, the player's bar around each, and the bars that come in.

const MAX_NOTES := 20
## Seconds a bar is on its way, at slow, club and peak pace.
const APPROACH: Array[float] = [2.7, 2.2, 1.8]
## Seconds a bar that got away keeps going, and how far inwards.
const FADE := 0.35
## In the menu the circles are large enough to write on.
const MENU_SCALE := 2.5
const MENU_AT := Vector2(0.80, -0.04)
## Per second, how fast the picture follows the hands.
const TURNING := 26.0
const SLIDING := 20.0

@export var studio: Texture2D

var approach := APPROACH[0]

var _discs: Array[MeshInstance3D] = []
var _glass: Array[ShaderMaterial] = []
var _cuffs: Array[MeshInstance3D] = []
var _metal: Array[ShaderMaterial] = []
var _fields: Array[ShaderMaterial] = []
var _breaks: Array[RingShatter] = []
var _sparks: Array[RingSparks] = []
var _lamps: Array[SpotLight3D] = []
var _colors := Palette.new()
var _playing := false
## 0 in the menu, 1 in play.
var _showing := 0.0
var _cloud := 0.0
## Per deck, as drawn: thirds turned, height, and the light of what happens.
var _turned := Vector2.ZERO
var _height := Vector2.ZERO
var _spark := Vector2.ZERO
var _held := Vector2.ZERO
var _fits := Vector2.ZERO
var _tip: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _tip_speed: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _empty: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _pads: Array[Vector4] = [Vector4.ZERO, Vector4.ZERO]


func _ready() -> void:
	var slab := RingShape.disc()
	var sleeve := GlassShape.cuff()
	for deck in 2:
		_glass.append(_material(preload("res://triad/rings/ring_glass.gdshader")))
		_discs.append(_part(slab, _glass[deck]))
		_metal.append(_material(preload("res://triad/rings/ring_cuff.gdshader")))
		var cuff := _part(sleeve, _metal[deck])
		cuff.custom_aabb = AABB(Vector3(-0.5, -0.5, -0.2), Vector3(1.0, 1.0, 0.4))
		cuff.reparent(_discs[deck], false)
		_cuffs.append(cuff)
		var sheet := QuadMesh.new()
		sheet.size = Vector2(RingPlace.FAR * 2.0 + 0.4, 4.6)
		_fields.append(_material(preload("res://triad/rings/ring_field.gdshader")))
		_fields[deck].render_priority = 1 # over the glass
		var field := _part(sheet, _fields[deck])
		field.position.x = RingPlace.side(deck) * RingPlace.X
		_glass[deck].set_shader_parameter("first_angle", RingPlace.angle(deck, 0))
		_metal[deck].set_shader_parameter("half_angle", RingPlace.HALF_ANGLE)
		_metal[deck].set_shader_parameter("radius", RingPlace.BAR)
		for pair in [["x", field.position.x], ["heights", Vector3(RingPlace.HEIGHTS[0], RingPlace.HEIGHTS[1], RingPlace.HEIGHTS[2])],
				["land", RingPlace.LAND], ["far", RingPlace.FAR], ["half_angle", RingPlace.HALF_ANGLE], ["first_angle", RingPlace.angle(deck, 0)]]:
			_fields[deck].set_shader_parameter(pair[0], pair[1])
		var pieces := RingShatter.new()
		add_child(pieces)
		pieces.setup(deck, studio)
		_breaks.append(pieces)
		var sparks := RingSparks.new()
		add_child(sparks)
		_sparks.append(sparks)
		var lamp := SpotLight3D.new()
		lamp.spot_range = 5.0
		lamp.spot_attenuation = 0.8
		lamp.spot_angle_attenuation = 0.7
		lamp.spot_angle = 62.0
		add_child(lamp)
		_lamps.append(lamp)
	show_game(false)


func _material(shader: Shader) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("studio", studio)
	return material


func _part(mesh: Mesh, material: ShaderMaterial) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = material
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(part)
	return part


func paint(palette: Palette) -> void:
	_colors = palette
	for deck in 2:
		for pair in [["tint", palette.glass_tint], ["milk", palette.milk], ["edge_light", palette.edge_light], ["accent", palette.accent],
				["strike_color", palette.strike], ["block_inner", palette.block_inner], ["block_middle", palette.block_middle],
				["block_outer", palette.block_outer], ["laser", palette.laser], ["laser_loose", palette.laser_loose],
				["hue", palette.stems[1 if deck == 0 else 2]]]:
			_glass[deck].set_shader_parameter(pair[0], pair[1])
			_fields[deck].set_shader_parameter(pair[0], pair[1])
		_metal[deck].set_shader_parameter("light", palette.beam)
		_metal[deck].set_shader_parameter("spark_light", palette.beam_strike)
		_breaks[deck].paint(palette)
		_sparks[deck].color = palette.laser


## Large and empty for the menu's words, or small and in play.
func show_game(playing: bool) -> void:
	_playing = playing
	for deck in 2:
		_breaks[deck].clear()
		_sparks[deck].clear()
		_pads[deck] = Vector4.ZERO
		_empty[deck] = Vector3.ZERO
	_turned = Vector2.ZERO
	_height = Vector2.ONE * RingPlace.HEIGHTS[RingChart.START_SLOT]
	_spark = Vector2.ZERO
	_held = Vector2.ZERO
	_cloud = 0.0


## A bar was caught.
func strike(note: RingChart.Note, clean: bool) -> void:
	var angle := RingPlace.angle(note.deck, note.third)
	_spark[note.deck] = 1.0
	_breaks[note.deck].burst_at(RingPlace.middle(note.deck, note.slot), angle, 1.0 if clean else 0.65)
	_tip_speed[note.deck] -= Vector2.from_angle(angle) * (5.0 if clean else 3.0)


## A long bar was held to its end.
func finish(note: RingChart.Note) -> void:
	var angle := RingPlace.angle(note.deck, note.third)
	_spark[note.deck] = 1.0
	_breaks[note.deck].burst_at(RingPlace.middle(note.deck, note.slot), angle, 0.8)
	_sparks[note.deck].throw_all(RingPlace.middle(note.deck, note.slot), angle)


## Moves the glass. Called every frame, also in the menu, with session null there.
func follow(live: Live, session: RingSession, delta: float) -> void:
	_showing = move_toward(_showing, 1.0 if _playing else 0.0, delta * 1.8)
	var shown := smoothstep(0.0, 1.0, _showing)
	var lit := smoothstep(0.55, 1.0, _showing) * (0.15 if live.paused else 1.0)
	if session:
		_cloud = lerpf(_cloud, clampf((0.92 - session.purity()) * 1.1, 0.0, 0.5), 1.0 - exp(-1.5 * delta))
	for deck in 2:
		if session:
			_follow_hand(deck, live, session, delta)
			_draw_notes(deck, session, delta)
		_place_disc(deck, live, shown, delta)
		var angle := RingPlace.angle(deck, _turned[deck])
		var heard := 0.35
		if live.playing:
			heard = 0.0
			for stem in 4:
				heard = maxf(heard, live.energy[deck * 4 + stem])
		for pair in [["clock", live.clock], ["cloud", _cloud], ["play_alpha", lit], ["bar_angle", angle], ["fits", _fits[deck]],
				["near", _pads[deck].w], ["spark", _spark[deck]], ["held", _held[deck]], ["kick", live.kick], ["heard", heard]]:
			_glass[deck].set_shader_parameter(pair[0], pair[1])
		for pair in [["angle", angle], ["fits", _fits[deck]], ["spark", _spark[deck]], ["held", _held[deck]]]:
			_metal[deck].set_shader_parameter(pair[0], pair[1])
		_cuffs[deck].visible = _showing > 0.5
		_fields[deck].set_shader_parameter("shown", lit if _playing else 0.0)
		_fields[deck].set_shader_parameter("clock", live.clock)
		_fields[deck].set_shader_parameter("kick", live.kick)
		_aim_lamp(deck, angle, lit, heard)
		if not live.paused:
			_breaks[deck].follow(delta)
			_sparks[deck].follow(delta)
	if not live.paused:
		_spark *= exp(-4.5 * delta)


func _follow_hand(deck: int, live: Live, session: RingSession, delta: float) -> void:
	if live.paused:
		return
	var ring := session.ring(deck)
	var before := Vector2(_turned[deck], _height[deck])
	_turned[deck] = lerpf(_turned[deck], ring.turned, 1.0 - exp(-TURNING * delta))
	_height[deck] = lerpf(_height[deck], RingPlace.HEIGHTS[ring.slot], 1.0 - exp(-SLIDING * delta))
	# Moving it makes it lean, like something with weight
	_tip_speed[deck].y += (_height[deck] - before.y) * 9.0
	_tip_speed[deck].x += (_turned[deck] - before.x) * 3.0
	var note := session.holding[deck]
	_held[deck] = move_toward(_held[deck], 1.0 if note else 0.0, delta * 9.0)
	if note:
		_sparks[deck].grind(RingPlace.middle(deck, note.slot), RingPlace.angle(deck, note.third), delta)
		_glass[deck].set_shader_parameter("held_share", clampf((session.beat - note.beat) / note.length, 0.0, 1.0))
		_spark[deck] = maxf(_spark[deck], 0.12)
	var next := session.next_note(deck)
	var good := note != null or (next != null and session.fits(next) and _until(session, next) < approach)
	_fits[deck] = lerpf(_fits[deck], 1.0 if good else 0.0, 1.0 - exp(-16.0 * delta))


func _until(session: RingSession, note: RingChart.Note) -> float:
	return session.chart.seconds(note.beat - session.beat)


func _place_disc(deck: int, live: Live, shown: float, delta: float) -> void:
	var step := minf(delta, 0.05)
	_tip_speed[deck] += (-_tip[deck] * 90.0 - _tip_speed[deck] * 10.0) * step
	_tip[deck] += _tip_speed[deck] * step
	var side := RingPlace.side(deck)
	var here := Vector2(side * RingPlace.X, _height[deck])
	here = Vector2(side * MENU_AT.x, MENU_AT.y).lerp(here, shown)
	var idle := Vector2(sin(live.clock * 0.41 + deck), sin(live.clock * 0.33 + deck * 2.0)) * 0.035
	var turned := Basis.from_euler(Vector3(-_tip[deck].y + idle.x, _tip[deck].x - side * 0.10 + idle.y, 0.0))
	_discs[deck].transform = Transform3D(turned.scaled(Vector3.ONE * lerpf(MENU_SCALE, 1.0, shown)), Vector3(here.x, here.y, 0.0))


## How far from the circle's middle a bar is, some seconds before it lands.
func _radius(seconds: float) -> float:
	return RingPlace.LAND + (RingPlace.FAR - RingPlace.LAND) * seconds / approach


func _draw_notes(deck: int, session: RingSession, delta: float) -> void:
	var places := PackedVector4Array()
	var looks := PackedVector4Array()
	var waiting := 0
	for note: RingChart.Note in session.level.notes[deck]:
		var until := _until(session, note)
		if until > approach or places.size() == MAX_NOTES:
			break
		var state: int = session.states.get(note, RingSession.State.WAITING)
		var after := _until(session, note) + session.chart.seconds(note.length)
		if after < -FADE or state == RingSession.State.DONE:
			continue
		var front := _radius(maxf(until, -0.12))
		var back := _radius(clampf(after, 0.0, approach))
		var seen := smoothstep(approach, approach * 0.80, until)
		var alive := 1.0
		var held := 0.0
		var next := 0.0
		match state:
			RingSession.State.HOLDING:
				front = RingPlace.LAND
				held = 1.0
				next = 1.0
			RingSession.State.MISSED:
				alive = 0.0
				seen *= 0.55 * clampf(1.0 + minf(after if note.length > 0.0 else until, 0.0) / FADE, 0.0, 1.0)
				next = 0.5
			_:
				next = [1.0, 0.55, 0.3][mini(waiting, 2)]
				waiting += 1
		places.append(Vector4(RingPlace.HEIGHTS[note.slot], RingPlace.angle(deck, note.third), front, maxf(back, front) if note.length > 0.0 else front))
		looks.append(Vector4(seen, alive, held, next))
	var field := _fields[deck]
	field.set_shader_parameter("count", places.size())
	places.resize(MAX_NOTES)
	looks.resize(MAX_NOTES)
	field.set_shader_parameter("notes", places)
	field.set_shader_parameter("looks", looks)
	_draw_pad(deck, session, delta)
	for slot in RingChart.SLOTS:
		_empty[deck][slot] = move_toward(_empty[deck][slot], 0.0 if session.ring(deck).slot == slot else 1.0, delta * 6.0)
	field.set_shader_parameter("empty", _empty[deck])
	field.set_shader_parameter("struck", pow(_spark[deck], 4.0))


## The box where the next bar lands. It never slides: it fades out and comes back elsewhere.
func _draw_pad(deck: int, session: RingSession, delta: float) -> void:
	var note: RingChart.Note = session.holding[deck] if session.holding[deck] else session.next_note(deck)
	var pad := _pads[deck]
	var wanted := 0.0
	var near := 0.0
	if note:
		var place := Vector2(RingPlace.HEIGHTS[note.slot], RingPlace.angle(deck, note.third))
		var until := _until(session, note)
		wanted = 1.0 if until < approach else 0.0
		near = clampf(1.0 - absf(until) / 0.6, 0.0, 1.0) if session.holding[deck] == null else 0.7
		if not place.is_equal_approx(Vector2(pad.x, pad.y)):
			wanted = 0.0
			near = 0.0
			if pad.z < 0.05:
				pad.x = place.x
				pad.y = place.y
	pad.z = move_toward(pad.z, wanted, delta * 12.0)
	pad.w = near
	_pads[deck] = pad
	_fields[deck].set_shader_parameter("pad", pad)
	_fields[deck].set_shader_parameter("locked", _fits[deck])


## Real light from the player's bar, thrown outwards and back into the world.
func _aim_lamp(deck: int, angle: float, lit: float, heard: float) -> void:
	var out := Vector2.from_angle(angle)
	var lamp := _lamps[deck]
	lamp.visible = lit > 0.0
	if not lamp.visible:
		return
	var at := _discs[deck].position + Vector3(out.x, out.y, 0.0) * 0.25
	lamp.look_at_from_position(at, at + Vector3(out.x, out.y, -0.75))
	lamp.light_color = _colors.beam.lerp(_colors.laser, 0.7 * _held[deck]).lerp(_colors.beam_strike, _spark[deck])
	lamp.light_energy = (0.3 * heard + maxf(1.0 * _held[deck], 1.4 * _spark[deck])) * _colors.beam_strength * lit
