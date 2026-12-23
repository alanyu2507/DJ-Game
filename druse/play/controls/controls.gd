class_name Controls
extends RefCounted
## What the DJ board is doing, whatever the device: per deck a wheel, a slider, a
## three-position knob and a strike button. A new controller is a new subclass that
## fills these in; the game reads nothing else.

class Deck:
	## Middle of the open port along the rim, 0 = bottom (bass), 1 = top (air).
	var wheel := 0.5
	## Width of the port, 0 = closed, 1 = the whole side.
	var slider := 0.0
	## 0 = low, 1 = medium, 2 = high.
	var knob := 1
	## True only on the frame the button goes down.
	var struck := false

var decks: Array[Deck] = [Deck.new(), Deck.new()]


func reset(chart: Chart) -> void:
	for i in 2:
		decks[i].wheel = chart.decks[i].start.wheel
		decks[i].slider = chart.decks[i].start.slider
		decks[i].knob = int(chart.decks[i].start.knob)
		decks[i].struck = false


## Called once per frame, before the rules look at the decks.
func poll(_beat: float, _delta: float) -> void:
	pass
