class_name ScriptInput
extends DjInput
## Plays the mix script perfectly. Used for "hear the target mix" and tests.

var beat := 0.0
var _script: MixScript


func _init(script: MixScript) -> void:
	_script = script


func poll(_delta: float) -> void:
	crossfader = _script.value_at("crossfader", beat)
	bass_a = _script.value_at("bass_a", beat)
	bass_b = _script.value_at("bass_b", beat)
	filter = _script.value_at("filter", beat)
