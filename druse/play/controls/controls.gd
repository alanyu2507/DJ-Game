class_name Controls
extends RefCounted
## What the DJ board is doing, whatever the device: per deck a wheel, a slider, a
## three-position knob and a strike button. A new controller is a new subclass that
## fills these in; the game reads nothing else.

class Deck:
	## Middle of the open port along the rim, 0 = bottom (bass), 1 = top (air). In play the port
	## always covers whole segments, see Segments.
	var wheel := 0.5
	## Width of the port, 1 = the whole side. One segment at least.
	var slider := 0.0
	## 0 = low, 1 = medium, 2 = high.
	var knob := 1
	## True only on the frame the button goes down.
	var struck := false

	## The lower end of the port, from which it grows.
	func low() -> float:
		return wheel - slider * 0.5

	func show(port: Segments.Port) -> void:
		wheel = Segments.middle(port.low, port.size, port.count)
		slider = port.size / float(port.count)

var decks: Array[Deck] = [Deck.new(), Deck.new()]


func reset(chart: Chart) -> void:
	for i in 2:
		decks[i].show(start_port(chart, i))
		decks[i].knob = chart.starts[i].knob
		decks[i].struck = false


static func start_port(chart: Chart, deck: int) -> Segments.Port:
	var start := chart.starts[deck]
	return Segments.Port.new(chart.segments, roundi(start.wheel * chart.segments), roundi(start.slider * chart.segments))


## Called once per frame, before the rules look at the decks.
func poll(_beat: float, _delta: float) -> void:
	pass
