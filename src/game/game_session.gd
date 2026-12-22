class_name GameSession
extends RefCounted
## Rules and scoring for one play-through. Knows nothing about audio or drawing.

signal bump_hit(deck: String, perfect: bool)
signal bump_missed(deck: String)

## Time to settle on the controls before scoring starts.
const GRACE_BEATS := 4.0
const PERFECT_BEATS := 0.12
const HIT_BEATS := 0.3
## [error that still scores full, error that scores nothing]
const WHEEL_TOLERANCE := [0.07, 0.3]
const SLIDER_TOLERANCE := [0.12, 0.45]
const TEMPO_TOLERANCE := [0.05, 0.2]
const WEIGHTS := {"wheel": 0.35, "slider": 0.2, "bumps": 0.25, "tempo": 0.2}
## A tempo error drifts the deck off the beat by this many seconds per second for
## each unit of error, up to MAX_DRIFT. On target, the deck falls back into sync.
const DRIFT_RATE := 0.15
const MAX_DRIFT := 0.1
const RESYNC_RATE := 0.06

var script_data: MixScript
var input: DjInput
var beat := 0.0
## deck -> distance between needle and tile, 0 when the deck has no tile.
var wheel_error := {"a": 0.0, "b": 0.0}
## deck -> seconds ahead of the beat (negative = behind).
var drift := {"a": 0.0, "b": 0.0}
## deck -> {bump beat: "hit" or "miss"}
var bump_results := {"a": {}, "b": {}}

var _sums := {"wheel": 0.0, "slider": 0.0, "bumps": 0.0, "tempo": 0.0}
var _counts := {"wheel": 0.0, "slider": 0.0, "bumps": 0.0, "tempo": 0.0}


func _init(script: MixScript, controls: DjInput) -> void:
	script_data = script
	input = controls
	for lane in MixScript.LANES:
		input.set_value(lane, script.value_at(lane, 0.0))


func update(new_beat: float, delta: float) -> void:
	beat = new_beat
	input.poll(delta)
	for deck in DjInput.DECKS:
		_update_deck(deck, delta)


func _update_deck(deck: String, delta: float) -> void:
	var active := script_data.is_active(deck, beat)
	wheel_error[deck] = _error("wheel_" + deck) if active else 0.0
	if active and beat >= GRACE_BEATS:
		_add("wheel", _grade(wheel_error[deck], WHEEL_TOLERANCE), delta)
		_add("slider", _grade(_error("slider_" + deck), SLIDER_TOLERANCE), delta)
		_add("tempo", _grade(_error("tempo_" + deck), TEMPO_TOLERANCE), delta)
	_update_drift(deck, delta)
	_update_bumps(deck)


func _update_drift(deck: String, delta: float) -> void:
	var offset := input.get_value("tempo_" + deck) - script_data.value_at("tempo_" + deck, beat)
	if absf(offset) <= TEMPO_TOLERANCE[0]:
		drift[deck] = move_toward(drift[deck], 0.0, RESYNC_RATE * delta)
	else:
		drift[deck] = clampf(drift[deck] + offset * DRIFT_RATE * delta, -MAX_DRIFT, MAX_DRIFT)


func _update_bumps(deck: String) -> void:
	var results: Dictionary = bump_results[deck]
	var press: bool = input.decks[deck].pressed
	for bump in script_data.bumps[deck]:
		if results.has(bump):
			continue
		var offset: float = beat - bump
		if offset < -HIT_BEATS:
			break
		if offset > HIT_BEATS:
			results[bump] = "miss"
			_add("bumps", 0.0, 1.0)
			bump_missed.emit(deck)
		elif press:
			press = false
			results[bump] = "hit"
			var perfect := absf(offset) <= PERFECT_BEATS
			_add("bumps", 1.0 if perfect else 0.6, 1.0)
			bump_hit.emit(deck, perfect)


func _error(lane: String) -> float:
	return absf(input.get_value(lane) - script_data.value_at(lane, beat))


static func _grade(error: float, tolerance: Array) -> float:
	return 1.0 - clampf(inverse_lerp(tolerance[0], tolerance[1], error), 0.0, 1.0)


func _add(part: String, value: float, weight: float) -> void:
	_sums[part] += value * weight
	_counts[part] += weight


## 0..1, or -1 before anything of this kind has been played.
func part_score(part: String) -> float:
	return _sums[part] / _counts[part] if _counts[part] > 0.0 else -1.0


func total_score() -> float:
	var sum := 0.0
	var weight := 0.0
	for part in WEIGHTS:
		if _counts[part] > 0.0:
			sum += part_score(part) * WEIGHTS[part]
			weight += WEIGHTS[part]
	return sum / weight if weight > 0.0 else 0.0
