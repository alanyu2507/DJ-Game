class_name StemMixer
extends Node
## Eight stems on one clock, mixed live by the player's ports. The knob is each deck's
## filter: low is muffled, medium is the full sound, high is thin and bright.

const LOWPASS_HZ: Array[float] = [650.0, 20000.0, 20000.0]
## 5 Hz, because even a cutoff at 20 Hz takes weight from the kick.
const HIGHPASS_HZ: Array[float] = [5.0, 5.0, 700.0]
## Above this the low-pass is switched off, so an open deck keeps all its air.
const LOWPASS_OFF_HZ := 19000.0
## Makes up for what the filter takes away.
const KNOB_GAIN: Array[float] = [1.4, 1.0, 1.3]
## Per-second approach rate, to avoid clicks.
const SMOOTHING := 25.0
## The drawn clock leans towards the sound card's by this share per second.
const CLOCK_PULL := 6.0
const CLOCK_JUMP := 0.06

var _players: Array = [[], []]
var _filters: Array = [[], []]
var _bells: Array[AudioStreamPlayer] = []
var _thud := AudioStreamPlayer.new()
var _seconds := 0.0
var _recording := OS.has_feature("movie")


func _ready() -> void:
	if AudioServer.get_bus_effect_count(0) == 0:
		var limiter := AudioEffectHardLimiter.new()
		limiter.pre_gain_db = -3.0
		AudioServer.add_bus_effect(0, limiter)
	for deck in 2:
		var bus := _bus("Deck%d" % deck)
		var low := AudioEffectLowPassFilter.new()
		var high := AudioEffectHighPassFilter.new()
		low.db = AudioEffectFilter.FILTER_12DB
		high.db = AudioEffectFilter.FILTER_12DB
		low.cutoff_hz = LOWPASS_HZ[1]
		high.cutoff_hz = HIGHPASS_HZ[1]
		for effect in [low, high]:
			AudioServer.add_bus_effect(bus, effect)
		_filters[deck] = [low, high]
		for stem in Chart.STEMS:
			_players[deck].append(_player("Deck%d" % deck))
		var bell := _player("Master")
		bell.stream = load("res://play/sound/strike_%s.wav" % ["a", "b"][deck])
		bell.volume_db = -9.0
		bell.max_polyphony = 4
		_bells.append(bell)
	_thud = _player("Master")
	_thud.stream = load("res://play/sound/strike_miss.wav")
	_thud.volume_db = -14.0


func _bus(title: String) -> int:
	var bus := AudioServer.get_bus_index(title)
	if bus < 0:
		bus = AudioServer.bus_count
		AudioServer.add_bus(bus)
		AudioServer.set_bus_name(bus, title)
	while AudioServer.get_bus_effect_count(bus) > 0:
		AudioServer.remove_bus_effect(bus, 0)
	return bus


func _player(bus: String) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.bus = bus
	add_child(player)
	return player


func load_chart(chart: Chart) -> void:
	for deck in 2:
		for i in Chart.STEMS.size():
			_players[deck][i].stream = load(chart.decks[deck].stems[Chart.STEMS[i]])


## The audio thread is held while the eight players start, so they share one first sample.
func play(from := 0.0) -> void:
	_seconds = from
	AudioServer.lock()
	for player: AudioStreamPlayer in _stems():
		player.volume_linear = 0.0
		player.stream_paused = false
		player.play(from)
	AudioServer.unlock()


func stop() -> void:
	for player: AudioStreamPlayer in _stems():
		player.stop()


func set_paused(paused: bool) -> void:
	AudioServer.lock()
	for player: AudioStreamPlayer in _stems():
		player.stream_paused = paused
	AudioServer.unlock()


func is_playing() -> bool:
	return _players[0][0].playing


func strike(deck: int, hit: bool) -> void:
	(_bells[deck] if hit else _thud).play()


## Song position coming out of the speakers now, smoothed so the picture glides.
func advance(delta: float) -> float:
	var heard: float = _players[0][0].get_playback_position()
	if not _recording:
		heard += AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency()
	_seconds += delta
	var error := heard - _seconds
	_seconds = heard if absf(error) > CLOCK_JUMP else _seconds + error * minf(CLOCK_PULL * delta, 1.0)
	return _seconds


## Largest distance between any two stems, in seconds. Stays 0 when they are locked.
func spread() -> float:
	AudioServer.lock() # or the audio thread moves some of them on while we look
	var at := _stems().map(func(p: AudioStreamPlayer) -> float: return p.get_playback_position())
	AudioServer.unlock()
	return at.max() - at.min()


func apply(session: Session, delta: float) -> void:
	var blend := 1.0 - exp(-SMOOTHING * delta)
	var ending := clampf((session.chart.length + Chart.OUTRO - session.beat) / Chart.OUTRO, 0.0, 1.0)
	for deck in 2:
		var knob := session.controls.decks[deck].knob
		_glide(_filters[deck][0], LOWPASS_HZ[knob], blend)
		_glide(_filters[deck][1], HIGHPASS_HZ[knob], blend)
		AudioServer.set_bus_effect_enabled(AudioServer.get_bus_index("Deck%d" % deck), 0,
			_filters[deck][0].cutoff_hz < LOWPASS_OFF_HZ)
		for stem in Chart.STEMS.size():
			var player: AudioStreamPlayer = _players[deck][stem]
			var gain := stem_gain(session.stem_open(deck, stem)) * KNOB_GAIN[knob] * ending
			player.volume_linear = lerpf(player.volume_linear, gain, blend)


## A stem's volume for how far the port is open onto it. Half open is half as loud.
static func stem_gain(open: float) -> float:
	return 0.0 if open < 0.01 else pow(open, 1.6)


func _glide(filter: AudioEffectFilter, hz: float, blend: float) -> void:
	filter.cutoff_hz *= pow(hz / filter.cutoff_hz, blend)


func _stems() -> Array:
	return _players[0] + _players[1]
