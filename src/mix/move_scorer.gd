class_name MoveScorer
extends RefCounted
## Compares the player's controls with the mix script while a move is active.

## Error at or below PERFECT_ERROR scores 1; at or above MISS_ERROR scores 0.
const PERFECT_ERROR := 0.08
const MISS_ERROR := 0.3

var _script: MixScript
var _totals: Array[float] = []
var _times: Array[float] = []


func _init(script: MixScript) -> void:
	_script = script
	_totals.resize(script.moves.size())
	_times.resize(script.moves.size())
	_totals.fill(0.0)
	_times.fill(0.0)


func update(beat: float, delta: float, input: DjInput) -> void:
	for i in _script.moves.size():
		var move: Dictionary = _script.moves[i]
		if beat < move["start"] or beat > move["end"]:
			continue
		var error := absf(input.get_value(move["lane"]) - _script.value_at(move["lane"], beat))
		_totals[i] += (1.0 - clampf(inverse_lerp(PERFECT_ERROR, MISS_ERROR, error), 0.0, 1.0)) * delta
		_times[i] += delta


## 0..1, or -1 when the move has not been played yet.
func move_score(index: int) -> float:
	return _totals[index] / _times[index] if _times[index] > 0.0 else -1.0


func total_score() -> float:
	var sum := 0.0
	var count := 0
	for i in _times.size():
		if _times[i] > 0.0:
			sum += move_score(i)
			count += 1
	return sum / count if count > 0 else 0.0
