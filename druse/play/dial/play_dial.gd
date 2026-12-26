class_name PlayDial
extends Node3D
## The dial as three solid pieces of glass, a half for each deck and a bar between them,
## with a cuff on each rim for the port. Turns the state of a session into the light that
## glass_body.gdshader shows inside them, and moves the pieces with the hands.

const MAX_BLOCKS := 16
const MAX_MARKS := 40
const MAX_LINES := 32
## Beats a note is on its way. Songs have more and slower beats than the mixes, so they get more room.
const BEATS_SHOWN := 8.0
const BEATS_SHOWN_SONG := 5.0
## Blocks appear at INNER and reach the port at OUTER, in dial radii.
const INNER := 0.30
const OUTER := 0.86
## Falling lines
const LANE_X := 0.088
const LANE_TOP := 0.93
const LANE_LAND := -0.70
const LANE_BEATS := 4.0
const KNOB_WIDTHS: Array[float] = [0.05, 0.10, 0.155]
## Beats before a move in which light gathers where the port goes next.
const FORESIGHT := 4.0
## Beats after the start of a move in which a press still belongs to the light before it.
const LATE_PRESS := 0.3
## A deck asked to open less than this has no light coming, so no lasers either.
const CLOSED := 0.02
## The halves stand open towards the player like an altarpiece, in degrees.
const OPEN := 9.0
## Per second, how fast a port glides to its segment.
const GLIDE := 32.0
const PIVOT := 0.21

@export var glass: ShaderMaterial
@export var cuff_metal: ShaderMaterial

var _catchers := Vector2(KNOB_WIDTHS[1], KNOB_WIDTHS[1])
var _caught := Vector2.ZERO
var _sparks := Vector2.ZERO
var _match := Vector2.ONE
var _strength := Vector2.ZERO
var _cloud := 0.0
var _shown := BEATS_SHOWN
var _showing := 0.0
var _playing := false
var _halves: Array[MeshInstance3D] = []
var _bar: MeshInstance3D
var _cuffs: Array[MeshInstance3D] = []
var _breaks: Array[Shatter] = []
var _boxes := PackedVector4Array([Vector4.ZERO, Vector4.ZERO])
var _ends: Array[LaserEnds] = []
var _lamps: Array[SpotLight3D] = []
## How each half is turned by the hands, and how fast: x tips it, y opens it, z rolls it.
var _lean: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _speed: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _wheels := Vector2.ZERO
## Where the ports are drawn: they glide to the next segment in a few frames. x wheel, y slider.
var _hands: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _colors := Palette.new()


func _ready() -> void:
	for piece in [GlassShape.Piece.LEFT, GlassShape.Piece.RIGHT, GlassShape.Piece.BAR]:
		var body := MeshInstance3D.new()
		body.mesh = GlassShape.slab(piece)
		body.material_override = glass
		body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.set_instance_shader_parameter("piece", piece)
		add_child(body)
		if piece == GlassShape.Piece.BAR:
			_bar = body
		else:
			_halves.append(body)
	var sleeve := GlassShape.cuff()
	for deck in 2:
		var cuff := MeshInstance3D.new()
		cuff.mesh = sleeve
		cuff.material_override = cuff_metal.duplicate()
		cuff.material_override.set_shader_parameter("side", deck * 2.0 - 1.0)
		cuff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cuff.custom_aabb = AABB(Vector3(-1.2, -1.2, -0.3), Vector3(2.4, 2.4, 0.6))
		_halves[deck].add_child(cuff)
		_cuffs.append(cuff)
		var ends := LaserEnds.new()
		_halves[deck].add_child(ends)
		ends.setup(deck, cuff_metal, sleeve)
		_ends.append(ends)
		var pieces := Shatter.new()
		_halves[deck].add_child(pieces)
		pieces.setup(deck, cuff_metal.get_shader_parameter("studio"))
		_breaks.append(pieces)
		var lamp := SpotLight3D.new()
		lamp.spot_range = 5.0
		lamp.spot_attenuation = 0.8
		lamp.spot_angle_attenuation = 0.7
		add_child(lamp)
		_lamps.append(lamp)
	show_game(false)


func paint(palette: Palette) -> void:
	_colors = palette
	palette.paint_dial(glass)
	for cuff in _cuffs:
		palette.paint_cuff(cuff.material_override)
	for ends in _ends:
		ends.paint(palette)
	for pieces in _breaks:
		pieces.paint(palette)


## A strike bar was hit: it breaks, and the blow rocks the glass.
func spark(deck: int, session: Session) -> void:
	_sparks[deck] = 1.0
	var open := _strike_place(session, deck)
	_breaks[deck].burst(open, session.clean)
	var foot := on_rim(deck, (open.x + open.y) * 0.5, 1.0)
	_speed[deck] += Vector3(foot.y * 34.0, -26.0, 0.0) * (1.0 if session.clean else 0.5)


## The part of the rim where a deck's bars land now.
func _strike_place(session: Session, deck: int) -> Vector2:
	var at := session.beat
	for gap: Chart.Gap in session.chart.gaps(deck):
		if at > gap.start and at < gap.end:
			at = gap.end if at > gap.start + LATE_PRESS else gap.start
	return session.chart.opening(deck, at)


## A turn or a change of width ended with the port in place.
func shear(deck: int, session: Session) -> void:
	var want := session.chart.opening(deck, session.beat)
	if want.y - want.x > CLOSED:
		_ends[deck].shear(want)


## Is this port cutting both of its lasers right now?
func is_cutting(deck: int) -> bool:
	return _ends[deck].is_cutting()


## Point on the dial for a rim position and radius.
static func on_rim(deck: int, at: float, radius: float) -> Vector2:
	var angle := deg_to_rad(PlayerControls.RIM_FROM + PlayerControls.RIM_SPAN * at)
	return Vector2(sin(angle) * (1.0 if deck == 1 else -1.0), -cos(angle)) * radius


func _radius_at(beats_away: float) -> float:
	return OUTER - (OUTER - INNER) * clampf(beats_away / _shown, 0.0, 1.0)


## Empties the glass for the menu, or brings the game back.
func show_game(playing: bool) -> void:
	_playing = playing
	for deck in 2:
		_cuffs[deck].visible = playing
		_lamps[deck].visible = playing
		_ends[deck].visible = playing
		_ends[deck].clear()
		_breaks[deck].visible = playing
		_breaks[deck].clear()
		_boxes[deck] = Vector4.ZERO
		_hands[deck] = Vector2.ZERO
	_sparks = Vector2.ZERO
	_caught = Vector2.ZERO
	_cloud = 0.0


## Moves the glass. Called every frame, also in the menu.
func rest(live: Live, delta: float) -> void:
	_showing = move_toward(_showing, (0.12 if live.paused else 1.0) if _playing else 0.0, delta * 2.5)
	glass.set_shader_parameter("clock", live.clock)
	glass.set_shader_parameter("play_alpha", _showing)
	if not _playing:
		var breath := PackedFloat32Array()
		for i in 8:
			breath.append(0.30 + 0.25 * sin(live.clock * 0.7 - i % 4 * 0.9 + i / 4 * 1.5))
		glass.set_shader_parameter("energy", breath)
		glass.set_shader_parameter("cloud", 0.0)
	for deck in 2:
		var side := deck * 2.0 - 1.0
		var pull := Vector3.ZERO
		if live.session:
			var hand := live.session.controls.decks[deck]
			var glide := 1.0 - exp(-GLIDE * delta) if _hands[deck].y > 0.0 else 1.0
			_hands[deck] = _hands[deck].lerp(Vector2(hand.wheel, hand.slider), glide)
			# Turning the wheel tips the half after it, and a kick makes it nod.
			pull = Vector3((0.5 - _hands[deck].x) * 7.0, live.kick * 0.9, (_hands[deck].x - _wheels[deck]) * 90.0 * side)
			_wheels[deck] = _hands[deck].x
		pull += Vector3(sin(live.clock * 0.41 + deck), sin(live.clock * 0.33 + deck * 2.0), 0.0) * 1.1
		var step := minf(delta, 0.05)
		_speed[deck] += ((pull - _lean[deck]) * 60.0 - _speed[deck] * 9.0) * step
		_lean[deck] += _speed[deck] * step
		var lean := _lean[deck]
		var turned := Basis.from_euler(Vector3(deg_to_rad(lean.x), deg_to_rad(-side * (OPEN + lean.y)), deg_to_rad(clampf(lean.z, -3.0, 3.0))))
		var pivot := Vector3(PIVOT * side, 0.0, 0.0)
		_halves[deck].transform = Transform3D(turned, pivot - turned * pivot)
	_bar.rotation_degrees.y = sin(live.clock * 0.29) * 3.0


## energy: what is heard of each stem, left bass to air, then right.
func show_session(session: Session, energy: PackedFloat32Array, delta: float) -> void:
	_draw_mix(session, delta)
	_draw_lines(session)
	_draw_hands(session, energy, delta)


func _draw_mix(session: Session, delta: float) -> void:
	var chart := session.chart
	var now := session.beat
	_shown = BEATS_SHOWN_SONG if chart.track else BEATS_SHOWN
	glass.set_shader_parameter("beats_shown", _shown)
	glass.set_shader_parameter("segments", chart.segments)
	var far := now + _shown
	var blocks := PackedVector4Array()
	var strikes := PackedVector4Array()
	var nexts := PackedVector4Array()
	var aims := PackedVector4Array()
	for deck in 2:
		_boxes[deck] = _hit_box(session, deck, delta)
		var side := deck * 2.0
		var gaps := chart.gaps(deck)
		for i in gaps.size() + 1:
			var near := maxf(gaps[i - 1].end if i > 0 else -INF, now)
			var end := minf(gaps[i].start if i < gaps.size() else chart.length, far)
			if end - near < 0.01:
				continue
			var open := chart.opening(deck, (near + end) * 0.5)
			if open.y - open.x > CLOSED:
				blocks.append(Vector4(open.x + side, open.y + side, _radius_at(end - now), _radius_at(near - now)))
		nexts.append(_next_place(chart, deck, now))
		aims.append(_next_lasers(chart, deck, now))
		for strike in chart.strikes:
			var state: int = session.strikes.get(strike, Session.Line.WAITING)
			if strike.deck != deck or state == Session.Line.CAUGHT or strike.beat >= far or strike.beat < now - 0.5:
				continue
			var open := chart.opening(deck, strike.beat)
			strikes.append(Vector4(open.x + side, open.y + side, _radius_at(strike.beat - now),
				0.3 if state == Session.Line.MISSED else clampf((far - strike.beat) * 2.0, 0.0, 1.0)))
	_send("block", blocks, MAX_BLOCKS)
	_send("strike", strikes, MAX_MARKS)
	glass.set_shader_parameter("nexts", nexts)
	glass.set_shader_parameter("aims", aims)
	glass.set_shader_parameter("boxes", _boxes)


## The box on the rim in which a bar must be hit: from, to, how clearly it shows, and how
## near the next bar is, 0..1. It waits where the bars land, as wide as they are.
func _hit_box(session: Session, deck: int, delta: float) -> Vector4:
	var wait := INF
	for strike in session.chart.strikes:
		if strike.deck == deck and not session.strikes.has(strike) and strike.beat > session.beat - 0.5:
			wait = strike.beat - session.beat
			break
	var place := _strike_place(session, deck)
	var box := _boxes[deck]
	var wanted := 1.0 if wait < _shown and place.y - place.x > CLOSED else 0.0
	# It never slides: it fades where it was and comes back in the new place.
	if absf(place.x - box.x) + absf(place.y - box.y) > 0.01:
		wanted = 0.0
		if box.z < 0.05:
			box = Vector4(place.x, place.y, 0.0, 0.0)
	box.z = move_toward(box.z, wanted, delta * 9.0)
	box.w = clampf(1.0 - absf(wait) / 1.0, 0.0, 1.0)
	return box


## Where the port goes in the coming move: from, to, brightness, and how much of the move
## is over. The light on the rim fills from its middle and is full when the move ends.
func _next_place(chart: Chart, deck: int, now: float) -> Vector4:
	for gap: Chart.Gap in chart.gaps(deck):
		if now >= gap.end:
			continue
		if now < gap.start - FORESIGHT:
			break
		var open := chart.opening(deck, gap.end)
		var middle := (open.x + open.y) * 0.5
		var half := maxf((open.y - open.x) * 0.5, 0.012)
		var shown := smoothstep(gap.start - FORESIGHT, gap.start - FORESIGHT * 0.4, now)
		return Vector4(middle - half, middle + half, shown, clampf(inverse_lerp(gap.start, gap.end, now), 0.0, 1.0))
	return Vector4.ZERO


## Where the lasers after the current gap will hit the rim: from, to, their radius now, brightness.
func _next_lasers(chart: Chart, deck: int, now: float) -> Vector4:
	for gap: Chart.Gap in chart.gaps(deck):
		if now >= gap.end:
			continue
		var open := chart.opening(deck, gap.end)
		if now < gap.start - 0.5 or open.y - open.x <= CLOSED:
			break
		return Vector4(open.x, open.y, _radius_at(gap.end - now), smoothstep(gap.start - 0.5, gap.start, now))
	return Vector4.ZERO


func _draw_lines(session: Session) -> void:
	var now := session.beat
	var falling := PackedVector4Array()
	for deck in 2:
		var x := LANE_X * (1.0 if deck == 1 else -1.0)
		for at in session.chart.lines(deck, now - 0.9, now + LANE_BEATS + 0.2):
			var state: int = session.lines[deck].get(at, Session.Line.WAITING)
			var late := now - at
			if state == Session.Line.CAUGHT:
				_caught[deck] = maxf(_caught[deck], 1.0 - late * 2.0)
				continue
			var thickness := 1.5 if is_zero_approx(fposmod(at, Chart.BEATS_PER_BAR)) else 1.0
			if state == Session.Line.MISSED:
				thickness = -clampf(1.0 - late, 0.01, 1.0)
			var y := LANE_LAND - late * (LANE_TOP - LANE_LAND) / LANE_BEATS
			falling.append(Vector4(x, y, KNOB_WIDTHS[session.chart.knob_at(deck, at)], thickness))
	_send("falling", falling, MAX_LINES)


func _draw_hands(session: Session, energy: PackedFloat32Array, delta: float) -> void:
	var ports: Array[Vector2] = []
	_strength = Vector2.ZERO
	for deck in 2:
		var hand := session.controls.decks[deck]
		ports.append(Chart.span(_hands[deck].x, _hands[deck].y))
		var fits := session.overlap(deck)
		var good := 1.0 if fits < 0.0 or fits > 0.5 or session.chart.in_gap(deck, session.beat) else 0.0
		_match[deck] = lerpf(_match[deck], good, 1.0 - exp(-18.0 * delta))
		_catchers[deck] = lerpf(_catchers[deck], KNOB_WIDTHS[hand.knob], 1.0 - exp(-30.0 * delta))
		for stem in 4:
			_strength[deck] = maxf(_strength[deck], energy[deck * 4 + stem])
	# Mistakes cloud the glass, and playing well clears it again.
	_cloud = lerpf(_cloud, clampf((0.92 - session.purity()) * 1.1, 0.0, 0.5), 1.0 - exp(-1.5 * delta))
	for pair in [["beat", session.beat], ["catchers", _catchers], ["caught", _caught], ["sparks", _sparks],
			["energy", energy], ["cloud", _cloud]]:
		glass.set_shader_parameter(pair[0], pair[1])
	for deck in 2:
		var metal := _cuffs[deck].material_override as ShaderMaterial
		for pair in [["port", ports[deck]], ["fits", _match[deck]], ["power", _strength[deck]], ["spark", _sparks[deck]]]:
			metal.set_shader_parameter(pair[0], pair[1])
		metal.set_shader_parameter("middle", _hands[deck].x)
		metal.set_shader_parameter("segments", session.chart.segments)
		_aim_lamp(deck, ports[deck])
		var want := session.chart.opening(deck, session.beat)
		var running := want.y - want.x > CLOSED and not session.chart.in_gap(deck, session.beat) and session.beat < session.chart.length
		_breaks[deck].follow(delta)
		_ends[deck].follow(ports[deck], want, running, _showing, delta)
	glass.set_shader_parameter("held", Vector4(_ends[0].held.x, _ends[0].held.y, _ends[1].held.x, _ends[1].held.y))
	glass.set_shader_parameter("sheared", Vector2(_ends[0].burst, _ends[1].burst))
	_sparks *= exp(-3.5 * delta)
	_caught *= exp(-7.0 * delta)


## Real light from the port, thrown outwards and back into the world.
func _aim_lamp(deck: int, port: Vector2) -> void:
	var middle := (port.x + port.y) * 0.5
	var out := on_rim(deck, middle, 1.0)
	var lamp := _lamps[deck]
	lamp.position = Vector3(out.x, out.y, 0.0) * 0.75
	lamp.look_at_from_position(lamp.position, lamp.position + Vector3(out.x, out.y, -0.75))
	lamp.spot_angle = clampf((port.y - port.x) * 60.0 + 12.0, 12.0, 70.0)
	var cut := _ends[deck].burst
	lamp.light_color = _colors.beam.lerp(_colors.laser, cut).lerp(_colors.beam_strike, _sparks[deck])
	lamp.light_energy = (0.3 * _strength[deck] + maxf(1.0 * cut, 1.4 * _sparks[deck])) * minf((port.y - port.x) * 12.0, 1.0) * _colors.beam_strength


## Fills a fixed-size shader array and its count.
func _send(kind: String, values: PackedVector4Array, room: int) -> void:
	var count := mini(values.size(), room)
	values.resize(room)
	glass.set_shader_parameter("falling" if kind == "falling" else kind + "s", values)
	glass.set_shader_parameter(kind + "_count", count)
