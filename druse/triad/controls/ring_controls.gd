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


## Per circle, how it is played now, see RingChart.Way.
var ways: Array[RingChart.Way] = [RingChart.Way.WHOLE, RingChart.Way.WHOLE]


## Reads the hands, and leaves out what does not count now: a circle that rests stays as it is, and
## one that is only turned stays in the middle and has no button.
func listen(level: RingChart, beat: float, delta: float) -> void:
	var before: Array[Vector2i] = []
	for deck in level.decks:
		var way := level.listens(deck, beat)
		if way == RingChart.Way.WHOLE and ways[deck] != way:
			wake(deck)
		if way == RingChart.Way.REST:
			rest(deck)
		ways[deck] = way
		before.append(Vector2i(rings[deck].turned, rings[deck].third))
	poll(beat, delta)
	for deck in level.decks:
		var ring := rings[deck]
		if ways[deck] == RingChart.Way.WHOLE:
			continue
		ring.slot = RingChart.START_SLOT
		ring.struck = false
		ring.held = false
		if ways[deck] == RingChart.Way.REST:
			ring.turned = before[deck].x
			ring.third = before[deck].y
	follow()


## A circle gets its slider and button back.
func wake(_deck: int) -> void:
	pass


## A circle rests, and its turntable may spin by itself.
func rest(_deck: int) -> void:
	pass


func reset(_chart: Chart) -> void:
	var first := Ring.new()
	rings = [first, first if single else Ring.new()]
	ways = [RingChart.Way.WHOLE, RingChart.Way.WHOLE]
	follow()


func follow() -> void:
	for i in 2:
		decks[i].wheel = WHEELS[rings[i].slot]
		decks[i].slider = 0.5
		decks[i].knob = rings[i].third
		decks[i].struck = rings[i].struck
