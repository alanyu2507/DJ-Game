class_name DjInput
extends RefCounted
## Device-independent control state. The game reads only these values, so a new
## controller is a new subclass that fills them in.

## 0 = deck A only, 1 = deck B only.
var crossfader := 0.0
## Low EQ per deck. 0 = bass cut, 1 = bass full.
var bass_a := 1.0
var bass_b := 0.0
## 0 = open, 1 = fully swept high-pass on the outgoing deck.
var filter := 0.0


func poll(_delta: float) -> void:
	pass


func reset(crossfader_start: float, bass_a_start: float, bass_b_start: float) -> void:
	crossfader = crossfader_start
	bass_a = bass_a_start
	bass_b = bass_b_start
	filter = 0.0


func get_value(lane: String) -> float:
	match lane:
		"crossfader": return crossfader
		"bass_a": return bass_a
		"bass_b": return bass_b
		"filter": return filter
	push_error("Unknown lane: %s" % lane)
	return 0.0
