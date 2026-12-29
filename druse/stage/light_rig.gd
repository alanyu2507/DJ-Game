class_name LightRig
extends Node3D
## A rave's moving lights, played by the mix. Four beams and two laser fans per deck.
##
## The wheel aims a deck's beams, the slider spreads them, the knob picks their color, a
## strike throws them outwards, a mistake makes them sink and go dim. The longer the player
## goes without a mistake, the more of the rig comes on. The song does the rest: beams swing
## with the bars, draw together while a drop builds, and burst open at the drop.
##
## Every beam is a real SpotLight3D, so lit materials and the dial's glass answer to it. The
## same beams are drawn in the air by light_rig.gdshaderinc: include it in a world's opaque
## shaders, list their materials in `lit`, and call `play` from the world's `pose`.
##
## Large areas may not flash more than three times a second (tests/check_flashes.py), so
## power rises no faster than `RISE` and pulses only follow the kick.

const PER_DECK := 4
const FANS_PER_DECK := 2
const WAVES := 10
## The level's own light in the menu, in play, and added by a full beat.
const HOUSE_MENU := 0.5
const HOUSE_LOW := 0.05
const HOUSE_GROOVE := 0.05
const RISE := 3.5
const FALL := 1.6
## How each lamp swings: size and speed in turns per bar.
const SWING: Array[Vector2] = [Vector2(0.30, 0.25), Vector2(0.38, 0.125), Vector2(0.34, 0.125), Vector2(0.45, 0.0625)]

## How the lamps move. SWING: each on its own around where the wheel points. TOWERS: they stand in a row
## and point up; they lean in a wave, cross in pairs or open like a fan, four bars each, and light runs
## from one to the next with the beat.
enum Dance { SWING, TOWERS }
@export var dance := Dance.SWING
## The lamps of the right deck; the left's are mirrored. Usually behind the dial.
@export var places: Array[Vector3] = [Vector3(0.55, 0.15, -3.4), Vector3(2.5, 1.75, -2.6), Vector3(2.3, -1.75, -2.3), Vector3(1.0, 1.95, -4.4)]
@export var fan_places: Array[Vector3] = [Vector3(0.25, 0.0, -2.6), Vector3(2.7, 0.9, -4.6)]
## How deep behind the dial the beams aim. The first lamp of each deck aims past the viewer
## instead, at `past`.
@export var depth := -1.0
@export var past := 0.6
## Colors of the beams, never purer red than four fifths because red flashes are the riskiest: left deck with the knob low, medium, high, then the right deck.
@export var tones: Array[Color] = [Color(1.0, 0.52, 0.26), Color(1.0, 0.26, 0.55), Color(1.0, 0.72, 0.86),
	Color(0.32, 0.12, 1.0), Color(0.12, 0.42, 1.0), Color(0.42, 0.92, 1.0)]
@export var strike := Color(0.79, 0.93, 0.20)
@export var white := Color(1.0, 0.95, 0.98)
## Brightness of the beams in the air, and of the real lamps on things.
@export var power := 1.0
@export var lamp_energy := 9.0
@export var laser_power := 1.0
## How strongly hits light the scenery, and how far they flare the beams.
@export var wash := 1.5
## How far a drop turns the level's own light up.
@export var drop_light := 1.0
## How much brighter still beams, lamps and hits get in a chorus, for songs that say where theirs are.
@export var chorus_power := 1.5
@export var flare := 1.0
@export var haze := 1.0
## How much of the beams shows in the air, compared with what they light. Lasers are not affected.
@export var beam_share := 1.0
## Soft lamps in front of the dial that slide highlights over the glass.
@export var front_energy := 1.0
## Lamps that throw shadows at medium and high detail.
@export var shadows: Array[int] = [0, 1, 2]

## Materials to keep up to date with the beams.
var lit: Array[ShaderMaterial] = []

## How full the beat is, 0..1, over a few seconds. Worlds use it to dim themselves.
var groove := 0.0
## 0..1, how much of the show the player has earned.
var show_ := 0.0

## The drop, let in over a few frames, and per deck how far a strike throws the beams.
var burst := 0.0
var thrown := Vector2.ZERO

## How much of the level's own light is on: hardly any, until a drop.
var house := HOUSE_MENU

## The drop, or a chorus, which stays nearly as bright; and how much stronger that makes everything.
var _full := 0.0
var _boost := 1.0

var _front_at := 100.0
var _last_beat := 0.0
var _waves := PackedVector4Array()
var _wave_age := PackedFloat32Array()
var _wave_peak := PackedFloat32Array()
var _wave_tint := PackedVector4Array()
var _port := Vector2(0.5, 0.5)
var _tone := Vector2i.ONE
var _dark := 0.0
var _lamps: Array[SpotLight3D] = []
var _front: Array[OmniLight3D] = []
var _ways := PackedVector3Array()
var _powers := PackedFloat32Array()
var _colors: Array[Color] = []
var _aim := Vector2(0.5, 0.5)
var _spread := Vector2(0.4, 0.4)
var _sunk := Vector2.ZERO
var _hit := Vector2.ZERO
var _lasers := 0.0
var _fan_tilt := Vector2.ZERO
var _fan_turn := 0.0


func _ready() -> void:
	for i in WAVES:
		_waves.append(Vector4.ZERO)
		_wave_age.append(100.0)
		_wave_peak.append(0.0)
		_wave_tint.append(Vector4.ZERO)
	for i in PER_DECK * 2:
		var lamp := SpotLight3D.new()
		lamp.position = _place(places, i)
		lamp.spot_range = 9.0
		lamp.spot_attenuation = 0.8
		lamp.spot_angle_attenuation = 0.6
		lamp.light_size = 0.04
		lamp.light_energy = 0.0
		add_child(lamp)
		_lamps.append(lamp)
		_ways.append(Vector3(0, 0, -1))
		_powers.append(0.0)
		_colors.append(tones[1])
	for deck in 2:
		var soft := OmniLight3D.new()
		soft.omni_range = 7.0
		soft.light_size = 0.2
		add_child(soft)
		_front.append(soft)
	use_detail(2)


## Mirrors a place of the right deck for the left one.
func _place(list: Array[Vector3], index: int) -> Vector3:
	var spot := list[index % list.size()]
	return spot if index >= list.size() else Vector3(-spot.x, spot.y, spot.z)


func use_detail(detail: int) -> void:
	for i in _lamps.size():
		_lamps[i].shadow_enabled = detail > 0 and shadows.has(i % PER_DECK) and (detail > 1 or i % PER_DECK == 0)


func on_strike(deck: int, hit: bool) -> void:
	if hit:
		_hit[deck] = 1.0
		_wave(deck, 1.0)
	else:
		_sunk[deck] = 1.0


func on_line(deck: int, caught: bool) -> void:
	if not caught:
		_sunk[deck] = maxf(_sunk[deck], 0.7)
	else:
		_wave(deck, 0.22)


func on_arrive(deck: int, control: String) -> void:
	_hit[deck] = maxf(_hit[deck], 0.7)
	_wave(deck, 0.5 if control == "knob" else 0.9)


## Light spreads over the scenery from where the deck's port is. The more is lit already,
## the less a hit adds, so quick hits keep the light up instead of making it blink.
func _wave(deck: int, strength_: float) -> void:
	var at := PlayDial.on_rim(deck, _port[deck], 1.25)
	var lit_ := 0.0
	var free := 0
	for i in WAVES:
		var there := _waves[i]
		lit_ += there.w * exp(-0.4 * at.distance_squared_to(Vector2(there.x, there.y)))
		if there.w < _waves[free].w:
			free = i
	var tone := white.lerp(tones[deck * 3 + _tone[deck]], 0.62).srgb_to_linear()
	_waves[free] = Vector4(at.x, at.y, 0.2, 0.0)
	_wave_age[free] = 0.0
	_wave_peak[free] = wash * sqrt(_boost) * strength_ * (1.0 - 0.97 * _dark) / (1.0 + 0.9 * lit_ + 2.2 * house)
	_wave_tint[free] = Vector4(tone.r, tone.g, tone.b, 0.0)


func play(live: Live, delta: float) -> void:
	if not live.paused:
		_full = maxf(live.blaze, 0.55 * live.chorus)
		_boost = move_toward(_boost, lerpf(1.0, chorus_power, live.chorus), delta * 3.0)
		_dim(live, delta)
		_listen(live, delta)
		_move(live, delta)
	_send(live)


## The level's own light: nearly off, out before a drop, all of it on the drop.
func _dim(live: Live, delta: float) -> void:
	_dark = live.dark
	var want := HOUSE_MENU
	if live.playing:
		want = lerpf(HOUSE_LOW + HOUSE_GROOVE * groove, drop_light, _full) * (1.0 - live.dark)
	if live.playing and live.since_drop < 0.5 and house < 0.5:
		_front_at = 0.0
	if live.playing and absf(live.beat - _last_beat) > 4.0: # started in the middle of a song
		house = want
	_last_beat = live.beat
	house = move_toward(house, want, delta * (drop_light * 7.0 if live.blaze > 0.5 else 0.9))
	_front_at = minf(_front_at + delta * 11.0, 100.0)
	for i in WAVES:
		_wave_age[i] += delta
		var age := _wave_age[i]
		_waves[i].z = 0.2 + 3.4 * (1.0 - exp(-age * 2.6))
		_waves[i].w = _wave_peak[i] * smoothstep(0.0, 0.09, age) * exp(-age * 2.0) * (1.0 - 0.95 * live.dark)


func _listen(live: Live, delta: float) -> void:
	var drums := 0.35 if not live.playing else maxf(live.energy[1], live.energy[5])
	var full := clampf(drums * 3.0, 0.0, 1.0)
	groove = lerpf(groove, full, 1.0 - exp(-delta * (1.6 if full > groove else 0.5)))
	var earned := clampf(0.35 + live.run / 64.0, 0.0, 1.0) if live.playing else 0.5
	show_ = lerpf(show_, earned, 1.0 - exp(-delta * (0.8 if earned > show_ else 2.5)))
	burst = move_toward(burst, _full, delta * (8.0 if _full > burst else 1.0))
	var beams := smoothstep(0.35, 0.9, show_) * 0.16 * groove * (1.0 - live.build) + 1.0 * _full
	_lasers = move_toward(_lasers, clampf(beams, 0.0, 1.0), delta * (6.0 if live.blaze > 0.5 else 2.5))
	_sunk *= exp(-1.3 * delta)
	_hit *= exp(-3.0 * delta)
	for deck in 2:
		thrown[deck] = move_toward(thrown[deck], _hit[deck], delta * 5.0)
		var aim := 0.5 + 0.35 * sin(live.clock * 0.23 + deck * 2.1)
		var spread := 0.6
		if live.playing:
			var hand := live.session.controls.decks[deck]
			aim = hand.wheel
			spread = hand.slider
			_port[deck] = hand.wheel
			_tone[deck] = hand.knob
		_aim[deck] = lerpf(_aim[deck], aim, 1.0 - exp(-7.0 * delta))
		_spread[deck] = lerpf(_spread[deck], spread, 1.0 - exp(-7.0 * delta))
		_fan_tilt[deck] = lerpf(_fan_tilt[deck], aim, 1.0 - exp(-3.0 * delta))
	_fan_turn += delta * (0.22 + 0.08 * burst)


func _move(live: Live, delta: float) -> void:
	var bars := live.beat / Chart.BEATS_PER_BAR
	var pattern := posmod(floori(bars / 8.0), 3)
	for i in _lamps.size():
		var deck := i / PER_DECK
		var kind := i % PER_DECK
		var side := 1.0 if deck == 1 else -1.0
		var from := _lamps[i].position
		# The spot on the ring of scenery that the wheel points at, spread out by the slider
		var share := (kind - 1.5) / 1.5
		var rim := PlayDial.on_rim(deck, _aim[deck] + share * (0.06 + 0.34 * _spread[deck]), 1.45)
		var target := Vector3(rim.x, rim.y, depth)
		if kind == 0: # from behind the dial outwards, past the viewer
			target = Vector3(rim.x * 1.7, rim.y * 1.7, past)
		var way := (target - from).normalized()
		var turn := TAU * bars * SWING[kind].y + (0.0 if pattern == 0 else (PI * deck if pattern == 1 else kind * PI * 0.5))
		var size := SWING[kind].x * (0.35 + 0.65 * groove) * (1.0 - 0.8 * live.build) * (1.0 + 0.5 * burst)
		way += Vector3(sin(turn) * side, cos(turn * (2.0 if pattern == 2 else 1.0)) * 0.7, 0.25 * sin(turn * 0.5)) * size
		if dance == Dance.TOWERS:
			way = _tower_way(live, i)
		var outward := Vector3(side, 0.35 * signf(from.y), 0.0)
		way += outward * (0.55 * thrown[deck] + 0.5 * burst)
		way = way.lerp((Vector3(0, 0, -0.6) - from).normalized(), 0.85 * live.build * live.build) # drawn together
		way += Vector3.DOWN * 0.8 * _sunk[deck]
		_ways[i] = _ways[i].slerp(way.normalized(), 1.0 - exp(-delta * (3.5 if burst > 0.5 else 4.5))).normalized()

		var on := maxf(smoothstep(float(kind) * 0.22 - 0.05, float(kind) * 0.22 + 0.2, show_), burst)
		var heard := 0.0
		var knob := 1
		if live.playing:
			knob = live.knobs[deck]
			for stem in 4:
				heard = maxf(heard, live.energy[deck * 4 + stem])
			heard = clampf(heard * 1.4, 0.0, 1.0)
		else:
			heard = 0.45 + 0.15 * sin(live.clock * 0.6 + i)
		var want := on * heard * (0.10 + 0.12 * groove + 0.10 * live.kick * groove)
		var turn_on := _tower_turn(live, i) if dance == Dance.TOWERS else 1.0
		want *= turn_on
		want += 0.65 * flare * thrown[deck]
		want += 1.5 * burst * (0.75 + 0.25 * heard) * lerpf(1.0, turn_on, 0.5)
		want *= 1.0 - live.dark
		want *= 1.0 - 0.85 * clampf(_sunk[deck], 0.0, 1.0)
		var speed := (RISE * 3.0 if live.since_drop < 1.0 else RISE) if want > _powers[i] else FALL
		_powers[i] = move_toward(_powers[i], want, speed * delta)
		var tone := tones[deck * 3 + knob].lerp(tones[deck * 3 + (knob + 1) % 3], 0.35 * (0.5 + 0.5 * sin(live.beat * 0.2 + kind * 1.6)))
		tone = tone.lerp(white, 0.65 * live.build * live.build)
		# One beam takes the strike's color, the others a hint of it, never much brighter than
		# they were: a whole side of the picture jumping to yellow would be a flash.
		var struck := strike * minf(1.5 * tone.get_luminance() / maxf(strike.get_luminance(), 0.01), 1.0)
		tone = tone.lerp(struck, clampf(thrown[deck], 0.0, 0.85) * (1.0 if kind == 0 else 0.3))
		_colors[i] = _colors[i].lerp(tone, 1.0 - exp(-8.0 * delta))


## Where a tower's beam points. The turntable leans its side, the slider opens it.
func _tower_way(live: Live, i: int) -> Vector3:
	var deck := i / PER_DECK
	var kind := i % PER_DECK
	var side := 1.0 if deck == 1 else -1.0
	var bars := live.beat / Chart.BEATS_PER_BAR
	# Every two beats the beams swing over to the other side and rest there
	var half := live.beat * 0.5
	var over := lerpf(-1.0, 1.0, smoothstep(0.0, 0.45, fposmod(half, 1.0))) * (1.0 if posmod(floori(half), 2) == 0 else -1.0)
	var lean := 0.0
	match posmod(floori(bars / 4.0), 3):
		0: lean = 0.42 * sin(TAU * bars * 0.5 - kind * 0.8)
		1: lean = 0.40 * over * (1.0 if kind % 2 == 0 else -1.0)
		2: lean = (kind - 1.0) * (0.24 + 0.16 * over)
	lean *= (0.5 + 0.5 * groove) * (1.0 + 0.35 * burst)
	lean += 0.5 * (_aim[deck] - 0.5) + 0.12 * (_spread[deck] - 0.4) * kind
	return Vector3(side * lean, 1.0, 0.10 + 0.12 * sin(TAU * bars * 0.25 + kind)).normalized()


## Light that runs outwards from the middle over one bar, and back in the next.
func _tower_turn(live: Live, i: int) -> float:
	var at := pingpong(live.beat, float(Chart.BEATS_PER_BAR)) * (PER_DECK - 1.0) / Chart.BEATS_PER_BAR
	return 0.35 + 0.9 * exp(-pow((at - i % PER_DECK) / 0.8, 2.0))


func _width(i: int) -> float:
	var deck := i / PER_DECK
	return 0.022 + 0.05 * _spread[deck] + 0.03 * burst + (0.03 if i % PER_DECK == 3 else 0.0)


func _send(live: Live) -> void:
	var at := PackedVector4Array()
	var way := PackedVector4Array()
	var light := PackedVector4Array()
	for i in _lamps.size():
		var lamp := _lamps[i]
		var spot := lamp.position
		var glow := _colors[i].srgb_to_linear() * _powers[i] * _boost
		at.append(Vector4(spot.x, spot.y, spot.z, _width(i)))
		way.append(Vector4(_ways[i].x, _ways[i].y, _ways[i].z, 11.0))
		# The beam that points past the viewer fills much of the picture, so it stays thin.
		light.append(Vector4(glow.r, glow.g, glow.b, 0.0) * power * (1.7 if i % PER_DECK == 0 and dance == Dance.SWING else 3.4))
		lamp.visible = _powers[i] > 0.004
		lamp.light_color = _colors[i]
		lamp.light_energy = _powers[i] * lamp_energy * _boost
		# The lamp reaches wider than its beam, as the air around a beam glows too.
		lamp.spot_angle = clampf(rad_to_deg(atan(_width(i))) * 2.6 + 5.0, 8.0, 40.0)
		lamp.basis = Basis.looking_at(_ways[i], Vector3.UP if absf(_ways[i].y) < 0.95 else Vector3.RIGHT)
	for deck in 2:
		var side := 1.0 if deck == 1 else -1.0
		var turn := live.clock * 0.35 + deck * PI
		_front[deck].position = Vector3(side * (1.3 + 0.5 * sin(turn)), 1.1 * cos(turn * 0.8) + 0.3, 1.7)
		_front[deck].light_color = _colors[deck * PER_DECK]
		_front[deck].light_energy = front_energy * (0.25 * minf(house, 1.0) + 0.45 * _powers[deck * PER_DECK]) * (1.0 - 0.9 * live.dark)
	var fans := _fans(live)
	for material in lit:
		for pair in [["head_at", at], ["head_way", way], ["head_light", light], ["fan_at", fans[0]], ["fan_way", fans[1]],
				["fan_side", fans[2]], ["fan_light", fans[3]], ["haze", haze], ["house", house], ["house_front", _front_at], ["wave_at", _waves], ["wave_light", _wave_tint], ["beam_share", beam_share], ["smoke_time", live.clock]]:
			material.set_shader_parameter(pair[0], pair[1])


func _fans(live: Live) -> Array[PackedVector4Array]:
	var out: Array[PackedVector4Array] = [PackedVector4Array(), PackedVector4Array(), PackedVector4Array(), PackedVector4Array()]
	for i in FANS_PER_DECK * 2:
		var deck := i / FANS_PER_DECK
		var kind := i % FANS_PER_DECK
		var side := 1.0 if deck == 1 else -1.0
		var spot := _place(fan_places, i)
		var rim := PlayDial.on_rim(deck, _fan_tilt[deck], 1.6)
		var middle := Vector3(rim.x, rim.y * 0.9, 0.9) if kind == 0 else Vector3(-side * 1.6, rim.y - 0.4, 2.0)
		middle = (middle - spot * Vector3(1, 1, 0.2)).normalized()
		var roll := _fan_turn * side + kind * 1.2
		var open_way := middle.cross(Vector3.BACK if absf(middle.z) < 0.9 else Vector3.UP).normalized().rotated(middle, roll)
		var air := live.energy[deck * 4 + 3] if live.playing else 0.4
		var tone := _colors[deck * PER_DECK + 1].lerp(tones[deck * 3 + 2], 0.5).srgb_to_linear()
		var strength := _lasers * laser_power * (0.5 + 0.65 * clampf(air * 1.5 + live.drop, 0.0, 1.0)) * (0.7 if kind == 1 else 1.0)
		strength *= (1.0 - clampf(_sunk[deck], 0.0, 1.0)) * (1.0 - live.dark)
		strength *= 1.0 - 0.45 * live.chorus # thin rays over a picture that is full of light would flicker
		out[0].append(Vector4(spot.x, spot.y, spot.z, 0.30 + 0.45 * _spread[deck] + 0.30 * burst))
		out[1].append(Vector4(middle.x, middle.y, middle.z, 11.0 if kind == 0 else 7.0))
		out[2].append(Vector4(open_way.x, open_way.y, open_way.z, 0.0))
		out[3].append(Vector4(tone.r, tone.g, tone.b, 0.0) * strength * 3.4)
	return out
