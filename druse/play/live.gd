class_name Live
extends RefCounted
## What is happening right now, for worlds to move to. Filled in by play.gd every frame.
## Lists of eight go bass, drums, chords, air of the left deck, then of the right deck.

## Seconds the picture takes to follow a stem getting louder / quieter.
const GLOW_RISE := 0.015
const GLOW_FALL := 0.16
## What the knob leaves of each stem, for the light only (the sound is really filtered).
const HEARD := [[1.0, 0.6, 0.35, 0.1], [1.0, 1.0, 1.0, 1.0], [0.1, 0.5, 0.8, 1.0]]
## Beats over which `build` rises before a drop, and beats back that `since_hit` looks.
const BUILD := 16.0
const LOOK_BACK := 8.0
## Beats before a drop at which the lights start to go out, and at which it is black.
const FADE := 8.0
const BLACK := 4.0
## Beats after a drop at full light, and how slowly it leaves after that.
const BLAZE := 4.0
const BLAZE_FALL := 5.0

## Seconds since the game started. Never stops; use it for slow drifting.
var clock := 0.0
## Musical time, smooth and locked to the sound. Negative during the lead-in. In the menu
## it runs freely at the level's tempo.
var beat := 0.0
var playing := false
var paused := false
var chart: Chart
## Null in the menu. For anything not listed here.
var session: Session

## What you hear of each stem, 0..1, smoothed: its loudness times how far it is let through.
var energy := PackedFloat32Array()
## How loud each stem is in the song itself, 0..1, whether or not it is let through.
var loud := PackedFloat32Array()
## How far each stem is let through by the port, 0..1.
var open := PackedFloat32Array()
## Rim positions of the ports: left from, to, right from, to (see PlayDial.on_rim).
var ports := Vector4.ZERO
## 0 low, 1 medium, 2 high.
var knobs := Vector2i.ONE
## Score so far, 0..1, and beats without a mistake.
var purity := 1.0
var run := 0.0

## 1 on each kick you can hear, falling to 0 within about a beat.
var kick := 0.0
## 1 at the moment of a drop, falling to 0 over about four bars.
var drop := 0.0
## Rises from 0 to 1 over the last four bars before a drop.
var build := 0.0
## 1 in the black last bar before a drop, else 0.
var dark := 0.0
## 1 from a drop on for a bar, then falling over about three bars.
var blaze := 0.0
## 1 all through a chorus, for songs that say where theirs are. It comes with the first beat and
## leaves over two beats.
var chorus := 0.0
## Beats since the last drop and until the next one; INF when there is none.
var since_drop := INF
var to_drop := INF
## Per deck, 1 at the moment it happens, falling to 0 within about a second.
var strike_flash := Vector2.ZERO
var miss_flash := Vector2.ZERO
var line_flash := Vector2.ZERO


func _init() -> void:
	for list: PackedFloat32Array in [energy, loud, open]:
		list.resize(8)


## 0..3, and the bar number counted from beat 0.
func beat_in_bar() -> float:
	return fposmod(beat, Chart.BEATS_PER_BAR)


func bar() -> int:
	return floori(beat / Chart.BEATS_PER_BAR)


## Beats since a stem last struck something in the song, INF if that is long ago.
func since_hit(deck: int, stem: int) -> float:
	var beats: Dictionary = chart.hits[deck].get(Chart.STEMS[stem], {})
	var at := floorf(beat * 2.0) * 0.5
	while beat - at < LOOK_BACK:
		if beats.has(at):
			return beat - at
		at -= 0.5
	return INF


## Hands the usual signals to a shader as uniforms: beat, clock, kick, drop, build,
## energy[8], ports, strike_flash, miss_flash, line_flash. Declare the ones you use.
func feed(material: ShaderMaterial) -> void:
	for name_ in ["beat", "clock", "kick", "drop", "build", "energy", "ports", "strike_flash", "miss_flash", "line_flash"]:
		material.set_shader_parameter(name_, get(name_))


func rest(new_chart: Chart) -> void:
	chart = new_chart
	session = null
	playing = false
	paused = false
	beat = 0.0
	for list: PackedFloat32Array in [energy, loud, open]:
		list.fill(0.0)
	ports = Vector4.ZERO
	knobs = Vector2i.ONE
	purity = 1.0
	run = 0.0
	_forget()


func begin(new_session: Session) -> void:
	rest(new_session.chart)
	session = new_session
	playing = true
	beat = session.beat


## Time passing in the menu.
func idle(delta: float) -> void:
	beat += delta * chart.bpm / 60.0


func follow(delta: float) -> void:
	beat = session.beat
	purity = session.purity()
	run = session.run
	for deck in 2:
		var hand := session.controls.decks[deck]
		var port := Chart.span(hand.wheel, hand.slider)
		ports[deck * 2] = port.x
		ports[deck * 2 + 1] = port.y
		knobs[deck] = hand.knob
		for stem in 4:
			var i := deck * 4 + stem
			loud[i] = chart.level(deck, stem, beat)
			open[i] = session.stem_open(deck, stem)
			var want: float = loud[i] * open[i] * HEARD[hand.knob][stem]
			var time := GLOW_RISE if want > energy[i] else GLOW_FALL
			energy[i] = lerpf(energy[i], want, 1.0 - exp(-delta / time))
	_follow_song()
	strike_flash *= exp(-4.0 * delta)
	miss_flash *= exp(-4.0 * delta)
	line_flash *= exp(-6.0 * delta)


func _follow_song() -> void:
	kick = 0.0
	for deck in 2:
		kick = maxf(kick, exp(-4.0 * since_hit(deck, 1)) * open[deck * 4 + 1] * HEARD[knobs[deck]][1])
	since_drop = INF
	to_drop = INF
	for at: float in chart.drops:
		if at <= beat:
			since_drop = beat - at
		else:
			to_drop = minf(to_drop, at - beat)
	drop = exp(-since_drop / 5.0)
	build = clampf(1.0 - to_drop / BUILD, 0.0, 1.0)
	dark = smoothstep(FADE, BLACK, to_drop)
	blaze = exp(-maxf(since_drop - BLAZE, 0.0) / BLAZE_FALL)
	chorus = 0.0
	for part in chart.choruses:
		chorus = maxf(chorus, smoothstep(part.x, part.x + 0.5, beat) * (1.0 - smoothstep(part.y - 2.0, part.y, beat)))


func _forget() -> void:
	kick = 0.0
	drop = 0.0
	build = 0.0
	dark = 0.0
	blaze = 0.0
	chorus = 0.0
	since_drop = INF
	to_drop = INF
	strike_flash = Vector2.ZERO
	miss_flash = Vector2.ZERO
	line_flash = Vector2.ZERO
