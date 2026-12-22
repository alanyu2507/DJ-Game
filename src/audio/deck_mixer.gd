class_name DeckMixer
extends Node
## Two decks on one clock, mixed live. Every control changes the real audio:
## the slider is volume, the tempo knob pulls a deck off the beat, and a needle
## that is off the tile muffles its deck. Bass and filter follow the mix script.

const OPEN_LOW_HZ := 20.0
const OPEN_HIGH_HZ := 18000.0
const BASS_KILL_HZ := 260.0
const SWEEP_TOP_HZ := 5000.0
const MUFFLED_HZ := 700.0
## Needle error with no effect on the sound, and with the full effect.
const MUFFLE_FROM := 0.1
const MUFFLE_TO := 0.4
## Per-second approach rate, to avoid zipper noise.
const SMOOTHING := 25.0

## Pitch correction per second of sync error, and the error left alone.
const SYNC_GAIN := 2.0
const SYNC_DEADBAND := 0.002
const MAX_BEND := 0.08

## Silent player at constant speed. The level runs on this, so a drifting deck
## cannot bend the timeline.
var _clock := AudioStreamPlayer.new()
var _decks := {}
var _hit := AudioStreamPlayer.new()


func _ready() -> void:
	if AudioServer.get_bus_effect_count(0) == 0:
		AudioServer.add_bus_effect(0, AudioEffectHardLimiter.new())
	_hit.stream = load("res://audio/hit.wav")
	_hit.volume_db = -8.0
	_hit.max_polyphony = 4
	add_child(_hit)
	_clock.volume_linear = 0.0
	add_child(_clock)
	for id in DjInput.DECKS:
		var bus_name := "Deck" + id.to_upper()
		var bus := AudioServer.get_bus_index(bus_name)
		if bus < 0:
			bus = AudioServer.bus_count
			AudioServer.add_bus(bus)
			AudioServer.set_bus_name(bus, bus_name)
		while AudioServer.get_bus_effect_count(bus) > 0:
			AudioServer.remove_bus_effect(bus, 0)
		var bass := AudioEffectHighPassFilter.new()
		bass.db = AudioEffectFilter.FILTER_24DB
		var sweep := AudioEffectHighPassFilter.new()
		sweep.db = AudioEffectFilter.FILTER_12DB
		sweep.resonance = 0.7
		var muffle := AudioEffectLowPassFilter.new()
		muffle.db = AudioEffectFilter.FILTER_12DB
		for effect in [bass, sweep, muffle]:
			AudioServer.add_bus_effect(bus, effect)
		var player := AudioStreamPlayer.new()
		player.bus = bus_name
		add_child(player)
		_decks[id] = {"player": player, "bass": bass, "sweep": sweep, "muffle": muffle}


func load_tracks(path_a: String, path_b: String) -> void:
	_decks["a"]["player"].stream = load(path_a)
	_decks["b"]["player"].stream = load(path_b)
	_clock.stream = load(path_a)


func play() -> void:
	_clock.play()
	for id in _decks:
		_decks[id]["player"].play()


func stop() -> void:
	_clock.stop()
	for id in _decks:
		_decks[id]["player"].stop()


func play_hit() -> void:
	_hit.play()


func is_playing() -> bool:
	return _clock.playing


## Position of what is coming out of the speakers now.
func heard_seconds() -> float:
	return maxf(0.0, _clock.get_playback_position() + AudioServer.get_time_since_last_mix()
			- AudioServer.get_output_latency())


## Pass a delta of 0 to jump straight to the new settings.
func apply(session: GameSession, delta: float) -> void:
	var blend := 1.0 if delta <= 0.0 else 1.0 - exp(-SMOOTHING * delta)
	for id in _decks:
		var deck: DjInput.Deck = session.input.decks[id]
		var nodes: Dictionary = _decks[id]
		nodes["player"].volume_linear = lerpf(nodes["player"].volume_linear, slider_gain(deck.slider), blend)
		_glide(nodes["bass"], bass_cutoff(session.script_data.value_at("bass_" + id, session.beat)), blend)
		_glide(nodes["sweep"], sweep_cutoff(session.script_data.value_at("filter_" + id, session.beat)), blend)
		_sync(nodes["player"], session.drift[id])
		_glide(nodes["muffle"], muffle_cutoff(session.wheel_error[id]), blend)


## Bends the deck's speed until it sits `drift` seconds off the clock.
func _sync(player: AudioStreamPlayer, drift: float) -> void:
	if not player.playing:
		player.pitch_scale = 1.0
		return
	player.pitch_scale = bend(drift - deck_offset(player))


func deck_offset(player: AudioStreamPlayer) -> float:
	return player.get_playback_position() - _clock.get_playback_position()


static func bend(sync_error: float) -> float:
	if absf(sync_error) < SYNC_DEADBAND:
		return 1.0
	return 1.0 + clampf(sync_error * SYNC_GAIN, -MAX_BEND, MAX_BEND)


func _glide(effect: AudioEffectFilter, target_hz: float, blend: float) -> void:
	effect.cutoff_hz = effect.cutoff_hz * pow(target_hz / effect.cutoff_hz, blend)


## Roughly even loudness steps along the slider.
static func slider_gain(slider: float) -> float:
	return pow(slider, 1.5)


static func bass_cutoff(bass: float) -> float:
	return OPEN_LOW_HZ * pow(BASS_KILL_HZ / OPEN_LOW_HZ, 1.0 - bass)


static func sweep_cutoff(amount: float) -> float:
	return OPEN_LOW_HZ * pow(SWEEP_TOP_HZ / OPEN_LOW_HZ, amount)


static func muffle_cutoff(error: float) -> float:
	var amount := clampf(inverse_lerp(MUFFLE_FROM, MUFFLE_TO, error), 0.0, 1.0)
	return OPEN_HIGH_HZ * pow(MUFFLED_HZ / OPEN_HIGH_HZ, amount)
