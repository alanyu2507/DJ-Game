class_name LevelRules
extends RefCounted
## The level design rule: the player has two hands, so at most two things may
## change at any moment. A button press counts only at its own instant, so another
## change can start right on it. Difficulty is the time between changes.

const MAX_CHANGES := 2
const _SMALL := 0.0001


## Every change as {what, deck, start, end}, in order. A press has start == end.
static func changes(level: MixScript) -> Array:
	var found := []
	for lane in MixScript.LANES:
		var points: Array = level.lanes[lane]
		for i in range(1, points.size()):
			if is_equal_approx(points[i][1], points[i - 1][1]):
				continue
			if not found.is_empty() and found[-1]["what"] == lane and is_equal_approx(found[-1]["end"], points[i - 1][0]):
				found[-1]["end"] = points[i][0]
			else:
				found.append({"what": lane, "deck": lane.right(1), "start": points[i - 1][0], "end": points[i][0]})
	for deck in level.bumps:
		for bump in level.bumps[deck]:
			found.append({"what": "button_" + deck, "deck": deck, "start": bump, "end": bump})
	found.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return x["start"] < y["start"])
	return found


## Names of everything changing at one instant. deck "" means both decks.
static func changing_at(all: Array, beat: float, deck := "") -> Array:
	var names := []
	for change in all:
		if deck != "" and change["deck"] != deck:
			continue
		var is_press: bool = change["start"] == change["end"]
		if is_press and absf(change["start"] - beat) < _SMALL:
			names.append(change["what"])
		elif not is_press and change["start"] + _SMALL < beat and beat < change["end"] - _SMALL:
			names.append(change["what"])
	return names


## Every broken rule as readable text; empty when the level is fine.
static func problems(level: MixScript) -> Array[String]:
	var all := changes(level)
	var found: Array[String] = []
	var moments := {}
	for change in all:
		# Just after a start is when a new overlap begins; presses are checked exactly.
		moments[change["start"]] = true
		moments[change["start"] + 0.001] = true
	for beat in moments:
		var names := changing_at(all, beat)
		if names.size() > MAX_CHANGES:
			found.append("beat %.2f changes %s" % [beat, ", ".join(names)])
	for deck in level.bumps:
		var previous := {}
		for change in all:
			if change["deck"] != deck or change["start"] == change["end"]:
				continue
			if not previous.is_empty():
				var gap: float = change["start"] - previous["end"]
				if gap < level.gap_at(change["end"]) - _SMALL:
					found.append("beat %.2f: %s comes %.2f beats after %s" % [change["start"], change["what"], gap, previous["what"]])
			previous = change
	return found
