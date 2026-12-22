class_name DjInput
extends RefCounted
## Device-independent state of the DJ board: two identical decks, each with a
## wheel, a slider, a button and a tempo knob. A new controller is a new subclass
## that fills these in; the game reads nothing else.

const DECKS: Array[String] = ["a", "b"]

class Deck:
	## Needle position across the lane, 0 = left, 1 = right.
	var wheel := 0.5
	## Tile width and color, and deck volume, 0..1.
	var slider := 0.0
	## Tempo knob, 0 = slowest, 0.5 = neutral, 1 = fastest.
	var tempo := 0.5
	## True only on the frame the button goes down.
	var pressed := false

var decks := {"a": Deck.new(), "b": Deck.new()}


func poll(_delta: float) -> void:
	pass


## Reads a level lane such as "wheel_a".
func get_value(lane: String) -> float:
	var parts := lane.split("_")
	return decks[parts[1]].get(parts[0])


func set_value(lane: String, value: float) -> void:
	var parts := lane.split("_")
	decks[parts[1]].set(parts[0], value)
