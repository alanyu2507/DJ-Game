class_name DeckMixer
extends Node
## Two sample-locked decks mixed live. Every control changes the real audio.

const OPEN_HZ := 20.0
const BASS_KILL_HZ := 260.0
const SWEEP_TOP_HZ := 5000.0

var _decks: Array[AudioStreamPlayer] = []
var _bass: Array[AudioEffectHighPassFilter] = []
var _sweep: Array[AudioEffectHighPassFilter] = []


func _ready() -> void:
	for deck_name in ["DeckA", "DeckB"]:
		var bus := AudioServer.get_bus_index(deck_name)
		if bus < 0:
			bus = AudioServer.bus_count
			AudioServer.add_bus(bus)
			AudioServer.set_bus_name(bus, deck_name)
		while AudioServer.get_bus_effect_count(bus) > 0:
			AudioServer.remove_bus_effect(bus, 0)
		var bass := AudioEffectHighPassFilter.new()
		bass.db = AudioEffectFilter.FILTER_24DB
		bass.resonance = 0.5
		var sweep := AudioEffectHighPassFilter.new()
		sweep.db = AudioEffectFilter.FILTER_12DB
		sweep.resonance = 0.7
		AudioServer.add_bus_effect(bus, bass)
		AudioServer.add_bus_effect(bus, sweep)
		_bass.append(bass)
		_sweep.append(sweep)
		var player := AudioStreamPlayer.new()
		player.bus = deck_name
		add_child(player)
		_decks.append(player)


func load_tracks(path_a: String, path_b: String) -> void:
	_decks[0].stream = load(path_a)
	_decks[1].stream = load(path_b)


func play() -> void:
	for deck in _decks:
		deck.play()


func stop() -> void:
	for deck in _decks:
		deck.stop()


func is_playing() -> bool:
	return _decks[0].playing


## Position of what is coming out of the speakers now.
func heard_seconds() -> float:
	return maxf(0.0, _decks[0].get_playback_position() + AudioServer.get_time_since_last_mix()
			- AudioServer.get_output_latency())


func apply(input: DjInput) -> void:
	_decks[0].volume_linear = deck_gain(input.crossfader, true)
	_decks[1].volume_linear = deck_gain(input.crossfader, false)
	_bass[0].cutoff_hz = bass_cutoff(input.bass_a)
	_bass[1].cutoff_hz = bass_cutoff(input.bass_b)
	# The sweep belongs to the outgoing deck.
	_sweep[0].cutoff_hz = sweep_cutoff(input.filter)
	_sweep[1].cutoff_hz = OPEN_HZ


## DJ-style curve: both decks are full at the centre, each fades on its own half.
static func deck_gain(crossfader: float, is_deck_a: bool) -> float:
	var own_side := 1.0 - crossfader if is_deck_a else crossfader
	return sin(clampf(own_side * 2.0, 0.0, 1.0) * PI / 2.0)


static func bass_cutoff(bass: float) -> float:
	return OPEN_HZ * pow(BASS_KILL_HZ / OPEN_HZ, 1.0 - bass)


static func sweep_cutoff(amount: float) -> float:
	return OPEN_HZ * pow(SWEEP_TOP_HZ / OPEN_HZ, amount)
