class_name Rings
extends Node3D
## Draws the circles of glass, the player's bar around each, and the bars that come in, and shows
## what comes of them: a hit shakes light and scenery loose, a miss cracks the glass.

const MAX_NOTES := 20
## Seconds a bar is on its way, at slow, club and peak pace.
const APPROACH: Array[float] = [2.7, 2.2, 1.8]
## Seconds a bar that got away keeps going, and how far inwards.
const FADE := 0.55
## In the menu the circles are large enough to write on.
const MENU_SCALE := 2.5
const MENU_AT := Vector2(0.80, -0.04)
## Per second, how fast the picture follows the hands.
const TURNING := 26.0
const SLIDING := 20.0
## Per second, how fast the light trails catch up with the bar, and two echoes with the disc.
const TAIL := 5.5
const ECHOES := Vector2(9.0, 5.0)
## A circle glows fully after this many bars in a row, and a rosette opens every so many.
const FULL_HEAT := 24.0
const BLOOM_EVERY := 16
## The cracks of the last few misses can be seen at once. Seconds until they have closed.
const CRACKS := 3
const HEALING := 3.2
const RIPPLE_TIME := 0.7
## Seconds after a hit until the next one may shine at full strength.
const CALM := 0.9
## The light of a miss, in every world.
const WOUND := Color(0.95, 0.10, 0.07)

@export var studio: Texture2D

var approach := APPROACH[0]
## One circle in the middle instead of two. Counts from the next show_game() on.
var single := false
## 1 at a miss, falling to 0, for the camera.
var jolt := 0.0

var _discs: Array[MeshInstance3D] = []
var _glass: Array[ShaderMaterial] = []
var _cuffs: Array[MeshInstance3D] = []
var _metal: Array[ShaderMaterial] = []
var _fields: Array[ShaderMaterial] = []
var _sheets: Array[MeshInstance3D] = []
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
## Per circle, how fully its next bar glows from afar, and which bar that is.
var _eager := Vector2.ZERO
var _eager_for: Array[RingChart.Note] = [null, null]
var _spark := Vector2.ZERO
var _held := Vector2.ZERO
var _fits := Vector2.ZERO
var _tip: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _tip_speed: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _empty: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _pads: Array[Vector4] = [Vector4.ZERO, Vector4.ZERO]
var _auras: Array[ShaderMaterial] = []
var _ripples: Array[MeshInstance3D] = []
var _ruins: Array[RingShatter] = []
var _handover := RingHandover.new()
var _random := RandomNumberGenerator.new()
## 1 with a single circle, on its way there while the two become one.
var _joined := 0.0
## Per deck: bars caught in a row, and the glow this has built up.
var _streak: Array[int] = [0, 0]
var _heat := Vector2.ZERO
var _bloom := Vector2.ZERO
## How the light lags behind the bar and the disc.
var _tail := Vector2.ZERO
var _echoes: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
## Radians by which the light in the glass has turned, and how far its middle is ahead of its rim.
var _swirl: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
## The last hit: its angle, seconds since, force.
var _ripple: Array[Vector3] = [Vector3(0.0, 9.0, 0.0), Vector3(0.0, 9.0, 0.0)]
var _shock := Vector2.ZERO
## 1 in a chorus: everything around the circles gets stronger.
var _chorus := 0.0
var _wrong := Vector2.ZERO
## Angle, reach, seed and freshness of each crack.
var _cracks: Array[PackedVector4Array] = [PackedVector4Array(), PackedVector4Array()]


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
		_auras.append(_material(preload("res://triad/rings/ring_aura.gdshader")))
		var aura := _part(_sheet(2.4), _auras[deck])
		aura.reparent(_discs[deck], false)
		aura.position.z = -0.02
		_ripples.append(_part(_sheet(3.0), _material(preload("res://triad/rings/ring_ripple.gdshader"))))
		_ripples[deck].material_override.render_priority = -1
		_ripples[deck].position.z = -0.10
		var sheet := QuadMesh.new()
		sheet.size = Vector2(RingPlace.FAR_SINGLE * 2.0 + 0.4, 4.6)
		_fields.append(_material(preload("res://triad/rings/ring_field.gdshader")))
		_fields[deck].render_priority = 1 # over the glass
		_sheets.append(_part(sheet, _fields[deck]))
		_glass[deck].set_shader_parameter("first_angle", RingPlace.angle(deck, 0))
		_metal[deck].set_shader_parameter("half_angle", RingPlace.HALF_ANGLE)
		_metal[deck].set_shader_parameter("radius", RingPlace.BAR)
		for pair in [["heights", Vector3(RingPlace.HEIGHTS[0], RingPlace.HEIGHTS[1], RingPlace.HEIGHTS[2])],
				["land", RingPlace.LAND], ["half_angle", RingPlace.HALF_ANGLE], ["first_angle", RingPlace.angle(deck, 0)]]:
			_fields[deck].set_shader_parameter(pair[0], pair[1])
		var pieces := RingShatter.new()
		add_child(pieces)
		pieces.setup(deck, studio)
		_breaks.append(pieces)
		var ruins := RingShatter.new()
		add_child(ruins)
		ruins.setup(deck, studio)
		_ruins.append(ruins)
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
	add_child(_handover)
	show_game(false)


func _material(shader: Shader) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("studio", studio)
	return material


func _sheet(width: float) -> QuadMesh:
	var sheet := QuadMesh.new()
	sheet.size = Vector2(width, width)
	return sheet


func _part(mesh: Mesh, material: ShaderMaterial) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = material
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(part)
	return part


func paint(palette: Palette) -> void:
	_colors = palette
	_handover.paint(palette)
	for deck in 2:
		for pair in [["tint", palette.glass_tint], ["milk", palette.milk], ["edge_light", palette.edge_light], ["accent", palette.accent],
				["strike_color", palette.strike], ["block_inner", palette.block_inner], ["block_middle", palette.block_middle],
				["block_outer", palette.block_outer], ["laser", palette.laser], ["laser_loose", palette.laser_loose],
				["hue", palette.stems[1 if deck == 0 else 2]]]:
			_glass[deck].set_shader_parameter(pair[0], pair[1])
			_fields[deck].set_shader_parameter(pair[0], pair[1])
			_auras[deck].set_shader_parameter(pair[0], pair[1])
		for material: ShaderMaterial in [_glass[deck], _fields[deck], _metal[deck]]:
			material.set_shader_parameter("wound", WOUND)
		_metal[deck].set_shader_parameter("light", palette.beam)
		_metal[deck].set_shader_parameter("spark_light", palette.beam_strike)
		_breaks[deck].paint(palette)
		_ruins[deck].paint_dull(WOUND.lerp(Color(0.25, 0.25, 0.28), 0.4))
		_sparks[deck].color = palette.laser


## Large and empty for the menu's words, or small and in play.
func show_game(playing: bool) -> void:
	_playing = playing
	_handover.clear()
	for deck in 2:
		_breaks[deck].clear()
		_ruins[deck].clear()
		_fields[deck].set_shader_parameter("x", _x(deck))
		_fields[deck].set_shader_parameter("far", _far())
		_sheets[deck].position.x = _x(deck)
		_streak[deck] = 0
		_echoes[deck] = Vector2.ZERO
		_ripple[deck] = Vector3(0.0, 9.0, 0.0)
		_cracks[deck].resize(CRACKS)
		_cracks[deck].fill(Vector4.ZERO)
		_sparks[deck].clear()
		_pads[deck] = Vector4.ZERO
		_empty[deck] = Vector3.ZERO
	_turned = Vector2.ZERO
	_height = Vector2.ONE * RingPlace.HEIGHTS[RingChart.START_SLOT]
	_spark = Vector2.ZERO
	_held = Vector2.ZERO
	_heat = Vector2.ZERO
	_bloom = Vector2.ZERO
	_tail = Vector2.ZERO
	_shock = Vector2.ZERO
	_wrong = Vector2.ZERO
	_cloud = 0.0
	jolt = 0.0


func _x(deck: int) -> float:
	return 0.0 if single else RingPlace.side(deck) * RingPlace.X


func _far() -> float:
	return RingPlace.FAR_SINGLE if single else RingPlace.FAR


func _middle(deck: int, slot: int) -> Vector2:
	return Vector2(_x(deck), RingPlace.HEIGHTS[slot])


## A bar was caught.
func strike(note: RingChart.Note, clean: bool) -> void:
	var deck := note.deck
	var angle := RingPlace.angle(deck, note.third)
	var force := 1.0 if clean else 0.65
	# Hits that follow each other fast flash less, or the picture would flicker
	var calm := clampf(_ripple[deck].y / CALM, 0.4, 1.0)
	_spark[deck] = lerpf(0.6, 1.0, calm)
	_breaks[deck].burst_at(_middle(deck, note.slot), angle, force, calm, clean, (1.0 + 0.35 * _chorus) * calm)
	_tip_speed[deck] -= Vector2.from_angle(angle) * (6.0 if clean else 3.0)
	_ripple[deck] = Vector3(angle, 0.0, force * calm)
	_ripples[deck].position = Vector3(_x(deck), RingPlace.HEIGHTS[note.slot], _ripples[deck].position.z)
	if clean:
		_sparks[deck].throw_all(_middle(deck, note.slot), angle, int(26 * (1.0 + _chorus) * calm))
	_streak[deck] += 1
	if _streak[deck] % (BLOOM_EVERY if _chorus < 0.5 else BLOOM_EVERY / 2) == 0:
		_bloom[deck] = 1.0
	for i in CRACKS: # catching bars mends the glass
		_cracks[deck][i].y *= 0.55


## A bar got away, or a long one was let go: the glass cracks from the side it came from.
func miss(note: RingChart.Note) -> void:
	var deck := note.deck
	var angle := RingPlace.angle(deck, note.third)
	_break_streak(deck)
	_shock[deck] = 1.0
	jolt = 1.0
	_ruins[deck].crumble_at(_middle(deck, note.slot), angle)
	_tip_speed[deck] -= Vector2.from_angle(angle + 0.6) * 8.0
	var oldest := 0
	for i in CRACKS:
		if _cracks[deck][i].y < _cracks[deck][oldest].y:
			oldest = i
	_cracks[deck][oldest] = Vector4(angle + _random.randf_range(-0.45, 0.45), 1.0, _random.randf() * 50.0, 1.0)


## A press that caught nothing.
func fumble(deck: int) -> void:
	_wrong[deck] = 1.0
	_tip_speed[deck].x += 2.5 * (1.0 if _tip[deck].x < 0.0 else -1.0)


## As after a long run without a mistake, for starts in the middle of a song.
func assume_streak() -> void:
	_streak = [int(FULL_HEAT), int(FULL_HEAT)]
	_heat = Vector2.ONE


func _break_streak(deck: int) -> void:
	_streak[deck] = 0
	_wrong[deck] = 1.0
	_bloom[deck] = 0.0


## A long bar was held to its end.
func finish(note: RingChart.Note) -> void:
	var angle := RingPlace.angle(note.deck, note.third)
	_spark[note.deck] = 1.0
	_breaks[note.deck].burst_at(_middle(note.deck, note.slot), angle, 0.8)
	_sparks[note.deck].throw_all(_middle(note.deck, note.slot), angle)


## Moves the glass. Called every frame, also in the menu, with session null there.
func follow(live: Live, session: RingSession, delta: float) -> void:
	if not live.paused:
		_fade_marks(delta)
	_chorus = move_toward(_chorus, live.chorus, delta * 2.0)
	_joined = move_toward(_joined, 1.0 if single and _playing else 0.0, delta * 1.8)
	_showing = move_toward(_showing, 1.0 if _playing else 0.0, delta * 1.8)
	var shown := smoothstep(0.0, 1.0, _showing)
	var lit := smoothstep(0.55, 1.0, _showing) * (0.15 if live.paused else 1.0)
	if session:
		_cloud = lerpf(_cloud, clampf((0.92 - session.purity()) * 1.1, 0.0, 0.5), 1.0 - exp(-1.5 * delta))
	_handover.follow(session.level if session else null, session.beat if session else 0.0, live.clock, lit, 0.0 if live.paused else delta)
	var spotlight := lit
	for deck in 2:
		lit = spotlight * _handover.awake[deck]
		if session and deck < session.level.decks:
			_follow_hand(deck, live, session, delta)
			_draw_notes(deck, session, delta)
		_place_disc(deck, live, shown, delta)
		var angle := RingPlace.angle(deck, _turned[deck])
		var voices := Vector4.ONE * 0.35
		if live.playing:
			voices = _voices(live, deck)
		var heard := maxf(maxf(voices.x, voices.y), maxf(voices.z, voices.w))
		for pair in [["clock", live.clock], ["cloud", _cloud], ["play_alpha", lit], ["bar_angle", angle], ["fits", _fits[deck]],
				["near", _pads[deck].w], ["spark", _spark[deck]], ["held", _held[deck]], ["kick", live.kick], ["heard", heard],
				["voices", voices], ["heat", _heat[deck]], ["swirl", _swirl[deck]], ["ripple", _ripple[deck]], ["cracks", _cracks[deck]], ["shock", _shock[deck]]]:
			_glass[deck].set_shader_parameter(pair[0], pair[1])
		for pair in [["angle", angle], ["fits", _fits[deck]], ["spark", _spark[deck]], ["held", _held[deck]], ["wrong", _wrong[deck]]]:
			_metal[deck].set_shader_parameter(pair[0], pair[1])
		_draw_aura(deck, live, angle, lit, heard, voices)
		_draw_ripple(deck)
		var there := deck == 0 or not single or not _playing
		_cuffs[deck].visible = _showing > 0.5
		_sheets[deck].visible = there
		_fields[deck].set_shader_parameter("wrong", _wrong[deck])
		_fields[deck].set_shader_parameter("shown", lit if _playing else 0.0)
		_fields[deck].set_shader_parameter("clock", live.clock)
		_fields[deck].set_shader_parameter("kick", live.kick)
		_aim_lamp(deck, angle, lit if there else 0.0, heard)
		if not live.paused:
			_ruins[deck].follow(delta)
			_breaks[deck].follow(delta)
			_sparks[deck].follow(delta)
	if not live.paused:
		_spark *= exp(-4.5 * delta)


## What hits and misses leave behind fades away.
func _fade_marks(delta: float) -> void:
	jolt *= exp(-7.0 * delta)
	_shock *= exp(-4.0 * delta)
	_wrong *= exp(-5.0 * delta)
	_bloom = _bloom.move_toward(Vector2.ZERO, 0.75 * delta)
	for deck in 2:
		_ripple[deck].y += delta
		var full := minf(_streak[deck] / FULL_HEAT, 1.0)
		_heat[deck] = lerpf(_heat[deck], full, 1.0 - exp(-(1.5 if full > _heat[deck] else 6.0) * delta))
		_tail[deck] *= exp(-TAIL * delta)
		_echoes[deck] *= Vector2(exp(-ECHOES.x * delta), exp(-ECHOES.y * delta))
		var drift := RingPlace.side(deck) * (0.12 + 0.25 * _heat[deck])
		_swirl[deck].x -= drift * delta
		_swirl[deck].y = lerpf(_swirl[deck].y, -8.0 * drift, 1.0 - exp(-1.2 * delta))
		for i in CRACKS:
			_cracks[deck][i].y = maxf(_cracks[deck][i].y - delta / HEALING, 0.0)
			_cracks[deck][i].w *= exp(-2.2 * delta)


## How loud each part of the song is in this circle. A single one plays for both sides.
func _voices(live: Live, deck: int) -> Vector4:
	var voices := Vector4.ZERO
	for stem in 4:
		voices[stem] = maxf(live.energy[stem], live.energy[4 + stem]) if single else live.energy[deck * 4 + stem]
	return voices


func _draw_aura(deck: int, live: Live, angle: float, lit: float, heard: float, voices: Vector4) -> void:
	for pair in [["clock", live.clock], ["shown", lit if _playing else 0.0], ["kick", live.kick], ["voices", voices], ["heard", heard],
			["heat", _heat[deck]], ["bar_angle", angle], ["half_angle", RingPlace.HALF_ANGLE], ["tail", _tail[deck]], ["echoes", _echoes[deck]], ["bloom", _bloom[deck]], ["boost", 1.0 + 1.4 * _chorus]]:
		_auras[deck].set_shader_parameter(pair[0], pair[1])


func _draw_ripple(deck: int) -> void:
	_ripples[deck].visible = _ripple[deck].y < RIPPLE_TIME
	if _ripples[deck].visible:
		_ripples[deck].material_override.set_shader_parameter("age", _ripple[deck].y / RIPPLE_TIME)
		_ripples[deck].material_override.set_shader_parameter("force", _ripple[deck].z)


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
	_tail[deck] = clampf(_tail[deck] - (_turned[deck] - before.x) * TAU / 3.0, -PI, PI)
	_echoes[deck] += Vector2.ONE * (before.y - _height[deck])
	_swirl[deck] -= Vector2(0.9, 1.6) * (_turned[deck] - before.x)
	var note := session.holding[deck]
	_held[deck] = move_toward(_held[deck], 1.0 if note else 0.0, delta * 9.0)
	if note:
		_sparks[deck].grind(_middle(deck, note.slot), RingPlace.angle(deck, note.third), delta)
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
	var here := Vector2(side * RingPlace.X * (1.0 - _joined), _height[0 if single else deck])
	here = Vector2(side * MENU_AT.x, MENU_AT.y).lerp(here, shown)
	var idle := Vector2(sin(live.clock * 0.41 + deck), sin(live.clock * 0.33 + deck * 2.0)) * 0.035
	var turned := Basis.from_euler(Vector3(-_tip[deck].y + idle.x, _tip[deck].x - side * 0.10 * (1.0 - _joined) + idle.y, 0.0))
	var large := lerpf(MENU_SCALE, 1.0, shown)
	if deck == 1: # two become one, and the other way around in the menu
		large *= 1.0 - smoothstep(0.35, 0.95, _joined)
	large *= lerpf(0.66, 1.0, _handover.awake[deck]) # small while it rests
	_discs[deck].visible = large > 0.01
	_discs[deck].transform = Transform3D(turned.scaled(Vector3.ONE * maxf(large, 0.01)), Vector3(here.x, here.y, -0.02 * deck * _joined))


## How far from the circle's middle a bar is, some seconds before it lands.
func _radius(seconds: float) -> float:
	return RingPlace.LAND + (_far() - RingPlace.LAND) * seconds / approach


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
				seen *= 0.8 * clampf(1.0 + minf(after if note.length > 0.0 else until, 0.0) / FADE, 0.0, 1.0)
				next = 0.5
			_:
				next = [1.0, 0.55, 0.3][mini(waiting, 2)]
				waiting += 1
		places.append(Vector4(RingPlace.HEIGHTS[note.slot], RingPlace.angle(deck, note.third), front, maxf(back, front) if note.length > 0.0 else front))
		# The bars of a stretch that is only turned have another color
		if session.level.way(deck, note.beat) == RingChart.Way.SPIN:
			held += 2.0
		looks.append(Vector4(seen, alive, held, next))
	var field := _fields[deck]
	field.set_shader_parameter("count", places.size())
	places.resize(MAX_NOTES)
	looks.resize(MAX_NOTES)
	field.set_shader_parameter("notes", places)
	_show_both(deck, session, delta)
	field.set_shader_parameter("looks", looks)
	_draw_pad(deck, session, delta)
	for slot in RingChart.SLOTS:
		_empty[deck][slot] = move_toward(_empty[deck][slot], 0.0 if session.ring(deck).slot == slot or session.level.listens(deck, session.beat) != RingChart.Way.WHOLE else 1.0, delta * 6.0)
	field.set_shader_parameter("empty", _empty[deck])
	field.set_shader_parameter("struck", pow(_spark[deck], 4.0))


## While both circles are turned, the next bar of each side glows fully, not only the sooner one.
func _show_both(deck: int, session: RingSession, delta: float) -> void:
	var note := session.next_note(deck)
	if note != _eager_for[deck]:
		_eager_for[deck] = note
		_eager[deck] = 0.0
	var both := session.level.listens(deck, session.beat) == RingChart.Way.SPIN
	_eager[deck] = move_toward(_eager[deck], 1.0 if both else 0.0, delta * 5.0) # not at once, or it would flash
	_fields[deck].set_shader_parameter("eager", _eager[deck])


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
