class_name RingControls
extends Controls
## What the hands do with the circles, whatever the device. `decks`, the hands on Druse's
## dial, follow along, because the worlds and their lights listen to those.

class Ring:
	var slot := RingChart.START_SLOT
	var third := RingChart.START_THIRD
	## Thirds turned since the start, clockwise, so the picture knows which way it went.
	var turned := 0
	## True only on the frame the button goes down.
	var struck := false
	var held := false

	func turn(steps: int) -> void:
		turned += steps
		third = posmod(third + steps, RingChart.THIRDS)

	func slide(steps: int) -> void:
		slot = clampi(slot + steps, 0, RingChart.SLOTS - 1)

## Where the lights think the hands are, for each height.
const WHEELS: Array[float] = [0.15, 0.5, 0.85]

## With a single circle both entries are the same one, so everything that asks for a side gets it.
var rings: Array[Ring] = [Ring.new(), Ring.new()]
var single := false


func reset(_chart: Chart) -> void:
	var first := Ring.new()
	rings = [first, first if single else Ring.new()]
	follow()


func follow() -> void:
	for i in 2:
		decks[i].wheel = WHEELS[rings[i].slot]
		decks[i].slider = 0.5
		decks[i].knob = rings[i].third
		decks[i].struck = rings[i].struck
