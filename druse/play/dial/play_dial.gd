class_name PlayDial
extends MeshInstance3D
## Turns the state of a session into the shapes play_dial.gdshader draws.

const MAX_BLOCKS := 16
const MAX_MARKS := 16
const MAX_LINES := 32
const BEATS_SHOWN := 8.0
## Blocks start at INNER and reach the port at OUTER, in dial radii.
const INNER := 0.27
const OUTER := 0.84
## Room kept between an arrow's tip and the block it points to, for a strike bar.
const TIP_ROOM := 0.045
## Falling lines
const LANE_X := 0.1
const LANE_TOP := 0.385
const LANE_LAND := -0.29
const LANE_BEATS := 4.0
const KNOB_WIDTHS: Array[float] = [0.06, 0.12, 0.18]

@export var beams: MeshInstance3D

var _catchers := Vector2(KNOB_WIDTHS[1], KNOB_WIDTHS[1])
var _caught := Vector2.ZERO
var _sparks := Vector2.ZERO
var _match := Vector2.ONE

@onready var _glass := material_override as ShaderMaterial
@onready var _beam_light := beams.material_override as ShaderMaterial


func paint(palette: Palette) -> void:
	palette.paint_dial(_glass)
	palette.paint_beams(_beam_light)


func spark(deck: int) -> void:
	_sparks[deck] = 1.0


## Point on the dial for a rim position and radius.
static func on_rim(deck: int, at: float, radius: float) -> Vector2:
	var angle := deg_to_rad(PlayerControls.RIM_FROM + PlayerControls.RIM_SPAN * at)
	return Vector2(sin(angle) * (1.0 if deck == 1 else -1.0), -cos(angle)) * radius


static func radius_at(beats_away: float) -> float:
	return OUTER - (OUTER - INNER) * clampf(beats_away / BEATS_SHOWN, 0.0, 1.0)


## Clears the glass for the menu, or brings the game back.
func show_game(playing: bool) -> void:
	_glass.set_shader_parameter("play_alpha", 1.0 if playing else 0.0)
	beams.visible = playing
	_sparks = Vector2.ZERO
	_caught = Vector2.ZERO


func rest(clock: float) -> void:
	_glass.set_shader_parameter("clock", clock)


## energy: what is heard of each stem, left bass to air, then right.
func show_session(session: Session, energy: PackedFloat32Array, delta: float) -> void:
	_draw_mix(session)
	_draw_lines(session)
	_draw_hands(session, energy, delta)


func _draw_mix(session: Session) -> void:
	var chart := session.chart
	var now := session.beat
	var far := now + BEATS_SHOWN
	var blocks := PackedVector4Array()
	var caps := PackedVector2Array()
	var arrows := PackedVector4Array()
	var arrow_alpha := PackedFloat32Array()
	var guides := PackedVector4Array()
	var guide_alpha := PackedFloat32Array()
	var strikes := PackedVector4Array()
	for deck in 2:
		var side := deck * 2.0
		var gaps := chart.gaps(deck)
		for i in gaps.size() + 1:
			var from: float = gaps[i - 1].end if i > 0 else -INF
			var to: float = gaps[i].start if i < gaps.size() else chart.length
			var near := maxf(from, now)
			var end := minf(to, far)
			if end - near < 0.01:
				continue
			var open := chart.opening(deck, (near + end) * 0.5)
			if open.y - open.x < 0.02:
				continue
			blocks.append(Vector4(open.x + side, open.y + side, radius_at(end - now), radius_at(near - now)))
			caps.append(Vector2(float(to <= far), float(from >= now)))
		for gap: Chart.Gap in gaps:
			if gap.end <= now or gap.start >= far:
				continue
			_draw_gap(chart, deck, gap, now, arrows, arrow_alpha, guides, guide_alpha)
		for strike in chart.strikes:
			var state: int = session.strikes.get(strike, Session.Line.WAITING)
			if strike.deck != deck or state == Session.Line.CAUGHT or strike.beat >= far or strike.beat < now - 0.5:
				continue
			var open := chart.opening(deck, strike.beat)
			strikes.append(Vector4(open.x + side, open.y + side, radius_at(strike.beat - now),
				0.3 if state == Session.Line.MISSED else clampf((far - strike.beat) * 2.0, 0.0, 1.0)))
	_send("block", blocks, MAX_BLOCKS)
	caps.resize(MAX_BLOCKS)
	_glass.set_shader_parameter("block_caps", caps)
	_send("strike", strikes, MAX_MARKS)
	_send("arrow", arrows, MAX_MARKS)
	arrow_alpha.resize(MAX_MARKS)
	_glass.set_shader_parameter("arrow_alpha", arrow_alpha)
	_send("guide", guides, MAX_MARKS)
	guide_alpha.resize(MAX_MARKS)
	_glass.set_shader_parameter("guide_alpha", guide_alpha)


## A gap shows where the port goes: an arrow when the wheel turns, else the block's edges.
func _draw_gap(chart: Chart, deck: int, gap: Chart.Gap, now: float, arrows: PackedVector4Array,
		arrow_alpha: PackedFloat32Array, guides: PackedVector4Array, guide_alpha: PackedFloat32Array) -> void:
	var old := chart.opening(deck, gap.start)
	var new := chart.opening(deck, gap.end)
	var from := radius_at(gap.start - now)
	var to := radius_at(gap.end - now)
	var alpha := clampf((now + BEATS_SHOWN - gap.start) * 0.5, 0.0, 1.0)
	if gap.turns and old.y - old.x > 0.02:
		var a := on_rim(deck, (old.x + old.y) * 0.5, from)
		var b := on_rim(deck, (new.x + new.y) * 0.5, minf(to + TIP_ROOM, from))
		if a.distance_to(b) > 0.03:
			arrows.append(Vector4(a.x, a.y, b.x, b.y))
			arrow_alpha.append(alpha)
	else:
		for edge in 2:
			var a := on_rim(deck, old[edge], from)
			var b := on_rim(deck, new[edge], to)
			guides.append(Vector4(a.x, a.y, b.x, b.y))
			guide_alpha.append(alpha)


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
	var strength := Vector2.ZERO
	for deck in 2:
		var hand := session.controls.decks[deck]
		ports.append(Chart.span(hand.wheel, hand.slider))
		var fits := session.overlap(deck)
		var good := 1.0 if fits < 0.0 or fits > 0.5 or session.chart.in_gap(deck, session.beat) else 0.0
		_match[deck] = lerpf(_match[deck], good, 1.0 - exp(-18.0 * delta))
		_catchers[deck] = lerpf(_catchers[deck], KNOB_WIDTHS[hand.knob], 1.0 - exp(-30.0 * delta))
		for stem in 4:
			strength[deck] = maxf(strength[deck], energy[deck * 4 + stem])
	var both := Vector4(ports[0].x, ports[0].y, ports[1].x, ports[1].y)
	for pair in [["beat", session.beat], ["ports", both], ["port_match", _match], ["catchers", _catchers],
			["caught", _caught], ["sparks", _sparks], ["energy", energy]]:
		_glass.set_shader_parameter(pair[0], pair[1])
	_beam_light.set_shader_parameter("ports", both)
	_beam_light.set_shader_parameter("strength", strength)
	_beam_light.set_shader_parameter("sparks", _sparks)
	_sparks *= exp(-3.5 * delta)
	_caught *= exp(-7.0 * delta)


## Fills a fixed-size shader array and its count.
func _send(kind: String, values: PackedVector4Array, room: int) -> void:
	var count := mini(values.size(), room)
	values.resize(room)
	_glass.set_shader_parameter("falling" if kind == "falling" else kind + "s", values)
	_glass.set_shader_parameter(kind + "_count", count)
