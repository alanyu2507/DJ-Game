class_name RingPlace
extends RefCounted
## Where things are: two circles, or one in the middle, each at one of three heights, cut into thirds. All in the
## stage's units, in which a wide picture shows 1.17 up and down. The shaders of this folder get
## these numbers from here.

const X := 1.0
## Heights from the bottom up. A circle and the room around it fit three times into the picture.
const HEIGHTS: Array[float] = [-0.76, 0.0, 0.76]
## Of the glass, of the player's bar around it, and of where bars come in.
const RADIUS := 0.29
const BAR := 0.302
const LAND := 0.372
## Bars appear this far from the circle's middle.
const FAR := 1.14
## A single circle has the whole width of the picture for that.
const FAR_SINGLE := 1.50
## Half of what a bar covers. A little less than a sixth of the circle, so neighbors stay apart.
const HALF_ANGLE := PI / 3.0 - 0.055


static func side(deck: int) -> float:
	return deck * 2.0 - 1.0


## The middle of a third, counterclockwise from the right. The first one looks away from the
## other circle; each next one is a third further clockwise.
static func angle(deck: int, third: float) -> float:
	return (PI if deck == 0 else 0.0) - third * TAU / 3.0
