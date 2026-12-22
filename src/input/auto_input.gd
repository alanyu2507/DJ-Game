class_name AutoInput
extends DjInput
## Plays the mix script perfectly, for "hear the target mix" and tests.

var beat := 0.0
var _script: MixScript
var _last_beat := -1.0


func _init(script: MixScript) -> void:
	_script = script


func poll(_delta: float) -> void:
	for lane in MixScript.LANES:
		set_value(lane, _script.value_at(lane, beat))
	for id in DECKS:
		decks[id].pressed = false
		for bump in _script.bumps[id]:
			if bump > _last_beat and bump <= beat:
				decks[id].pressed = true
	_last_beat = beat
