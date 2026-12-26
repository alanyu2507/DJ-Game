class_name Segments
extends RefCounted
## Each deck's rim is split into equal segments, more of them at a harder pace. The port's
## middle is always the middle of a segment, and it grows by one segment on both sides at
## a time, so it covers 1, 3, 5 or 7. Places and widths are still told as shares of the
## rim, 0 to 1, like everywhere else.

## At slow, club and peak pace.
const COUNTS: Array[int] = [4, 6, 8]


## Which segment a place on the rim lies in.
static func at(place: float, count: int) -> int:
	return clampi(floori(place * count + 1e-6), 0, count - 1)


static func middle(segment: int, count: int) -> float:
	return (segment + 0.5) / count


## How many times the port can grow.
static func growths(count: int) -> int:
	return count / 2 - 1


static func width(growth: int, count: int) -> float:
	return (growth * 2.0 + 1.0) / count


## The growth whose width is nearest, the smaller one if two are as near.
static func growth(width_: float, count: int) -> int:
	return clampi(ceili((width_ * count - 1.0) * 0.5 - 0.5 - 1e-6), 0, growths(count))


## Any wheel or slider value on its nearest segment. A closed slider stays closed.
static func snap(control: String, value: float, count: int) -> float:
	if control == "wheel":
		return middle(at(value, count), count)
	return 0.0 if value <= Chart.CLOSED else width(growth(value, count), count)


## Where a move from `from` ends that was composed to end at `to`. It always goes at least
## one step the way it was meant to, or stays if there is no room.
static func snap_move(control: String, from: float, to: float, composed_from: float, count: int) -> float:
	var end := snap(control, to, count)
	var way := signf(to - composed_from)
	if end == 0.0 or (end - from) * way > 1e-4:
		# A deck that comes in opens visibly wider than the one segment the hand rests on
		return maxf(end, width(1, count)) if control == "slider" and from == 0.0 and end > 0.0 else end
	if control == "wheel":
		return middle(clampi(at(from, count) + int(way), 0, count - 1), count)
	return width(clampi(growth(from, count) + int(way), 0, growths(count)), count)
