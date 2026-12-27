class_name Segments
extends RefCounted
## Each deck's rim is split into equal segments, more of them at a harder pace. A port covers
## some whole segments in a row, counted from its lowest one, and never hangs over an end of
## the rim. It grows at its upper end; at the very top it moves down to make room.

## At slow, club and peak pace.
const COUNTS: Array[int] = [4, 6, 8]
## The widest port, as a share of the rim, so that there is always room to turn.
const WIDEST := 0.75


static func widest(count: int) -> int:
	return floori(count * WIDEST)


## How many segments are nearest to a width. One at least.
static func size_of(width: float, count: int) -> int:
	return clampi(roundi(width * count), 1, widest(count))


## The lowest segment of the port of this size whose middle is nearest to a place on the rim.
static func low_of(middle_: float, size: int, count: int) -> int:
	return clampi(roundi(middle_ * count - size * 0.5), 0, count - size)


static func middle(low: int, size: int, count: int) -> float:
	return (low + size * 0.5) / count


## A port as the hands move it.
class Port:
	var count := 1
	var low := 0
	var size := 1

	func _init(count_: int, low_: int, size_: int) -> void:
		count = count_
		size = clampi(size_, 1, Segments.widest(count))
		low = clampi(low_, 0, count - size)

	func turn(steps: int) -> void:
		low = clampi(low + steps, 0, count - size)

	func resize(size_: int) -> void:
		size = clampi(size_, 1, Segments.widest(count))
		low = mini(low, count - size)
