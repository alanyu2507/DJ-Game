class_name StemMixer
extends Node
## Plays the music and the sounds of the player's hits. The music never depends on the
## player: a song plays untouched, and a mix of eight stems plays as its chart was written
## (there the knob is each deck's filter: low is muffled, medium full, high thin and bright).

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
const HIT_DB := -4.0
## Finished songs are mastered as loud as they go, so they leave some room for the hits.
const SONG_DB := -5.0

var _players: Array = [[], []]
var _filters: Array = [[], []]
var _song: AudioStreamPlayer
## What is playing now: the song, or the eight stems.
var _sources: Array[AudioStreamPlayer] = []
## Per deck, for a clean hit and for one a little off.
var _hits: Array = []
var _arrival: AudioStreamPlayer
var _thud: AudioStreamPlayer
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
		_hits.append([_effect(["hit_left_1", "hit_left_2", "hit_left_3"] if deck == 0 else ["hit_right_1", "hit_right_2", "hit_right_3"], HIT_DB),
			_effect(["hit_soft"], HIT_DB - 4.0)])
	_song = _player("Master")
	_arrival = _effect(["arrive"], HIT_DB - 7.0)
	_thud = _effect(["miss"], HIT_DB - 11.0)


## A short sound with slight changes each time, so repeats don't sound like a machine.
func _effect(files: Array, db: float) -> AudioStreamPlayer:
	var random := AudioStreamRandomizer.new()
	random.random_pitch = 1.03
	random.random_volume_offset_db = 0.8
	for file: String in files:
		random.add_stream(-1, load("res://play/sound/%s.wav" % file))
	var player := _player("Master")
	player.stream = random
	player.volume_db = db
	player.max_polyphony = 6
	return player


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
	_sources.clear()
	if chart.track:
		_song.stream = load(chart.track)
		_sources.append(_song)
		return
	for deck in 2:
		for i in Chart.STEMS.size():
			_players[deck][i].stream = load(chart.decks[deck].stems[Chart.STEMS[i]])
			_sources.append(_players[deck][i])


## The audio thread is held while the eight players start, so they share one first sample.
func play(from := 0.0) -> void:
	_seconds = from
	AudioServer.lock()
	for player in _sources:
		player.volume_linear = db_to_linear(SONG_DB) if player == _song else 0.0
		player.stream_paused = false
		player.play(from)
	AudioServer.unlock()


func stop() -> void:
	for player in _sources:
		player.stop()


func set_paused(paused: bool) -> void:
	AudioServer.lock()
	for player in _sources:
		player.stream_paused = paused
	AudioServer.unlock()


func is_playing() -> bool:
	return _sources[0].playing


func strike(deck: int, hit: bool, clean: bool) -> void:
	(_hits[deck][0 if clean else 1] if hit else _thud).play()


func arrive() -> void:
	_arrival.play()


## Song position coming out of the speakers now, smoothed so the picture glides.
func advance(delta: float) -> float:
	var heard: float = _sources[0].get_playback_position()
	if not _recording:
		heard += AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency()
	_seconds += delta
	var error := heard - _seconds
	_seconds = heard if absf(error) > CLOCK_JUMP else _seconds + error * minf(CLOCK_PULL * delta, 1.0)
	return _seconds


## Largest distance between any two stems, in seconds. Stays 0 when they are locked.
func spread() -> float:
	AudioServer.lock() # or the audio thread moves some of them on while we look
	var at := _sources.map(func(p: AudioStreamPlayer) -> float: return p.get_playback_position())
	AudioServer.unlock()
	return at.max() - at.min()


func apply(session: Session, delta: float) -> void:
	if session.chart.track:
		return
	var blend := 1.0 - exp(-SMOOTHING * delta)
	var ending := clampf((session.chart.length + Chart.OUTRO - session.beat) / Chart.OUTRO, 0.0, 1.0)
	for deck in 2:
		var knob := session.written.decks[deck].knob
		_glide(_filters[deck][0], LOWPASS_HZ[knob], blend)
		_glide(_filters[deck][1], HIGHPASS_HZ[knob], blend)
		AudioServer.set_bus_effect_enabled(AudioServer.get_bus_index("Deck%d" % deck), 0,
			_filters[deck][0].cutoff_hz < LOWPASS_OFF_HZ)
		for stem in Chart.STEMS.size():
			var player: AudioStreamPlayer = _players[deck][stem]
			var gain := stem_gain(Session.port_open(session.written.decks[deck], stem)) * KNOB_GAIN[knob] * ending
			player.volume_linear = lerpf(player.volume_linear, gain, blend)


## A stem's volume for how far the port is open onto it. Half open is half as loud.
static func stem_gain(open: float) -> float:
	return 0.0 if open < 0.01 else pow(open, 1.6)


func _glide(filter: AudioEffectFilter, hz: float, blend: float) -> void:
	filter.cutoff_hz *= pow(hz / filter.cutoff_hz, blend)

