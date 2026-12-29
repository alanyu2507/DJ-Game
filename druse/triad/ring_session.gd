class_name RingSession
extends Session
## Rules and scoring of the circles. A bar counts if the button goes down on its beat while
## the circle is at its height and the player's bar is on its side; a long one has to be held
## there until its end. In stretches that are played by turning alone nothing is pressed: a bar
## counts if the player's bar is there as it lands. The signal `struck` tells of every press.

## A bar went by.
signal missed(note: RingChart.Note)
## A held bar lasted to its end, or was let go too early.
signal finished(note: RingChart.Note)
signal dropped(note: RingChart.Note)
## The circle has just come to where its next bar comes in.
signal in_place(deck: int)

## Seconds after a press in which the circle may still get into place.
const LATE_MOVE := 0.08
## The same after a bar landed, when turning is all there is.
const LATE_TURN := 0.14
## Seconds a hold may be interrupted, and how early it may end.
const GRACE := 0.16
const EARLY_END := 0.2
const TAP_WEIGHT := 2.0
const HOLD_WEIGHT := 0.6
## Beats before a bar from which being in its place is noticed.
const FORESIGHT := 4.0
## Which parts of the song a circle's light follows at each height: bass, drums, chords, voice.
const HEARD := [[1.0, 1.0, 0.0, 0.0], [0.0, 1.0, 1.0, 0.0], [0.0, 0.5, 1.0, 1.0]]

enum State { WAITING, HOLDING, DONE, MISSED }

var level: RingChart
## Note -> State; a note that is not in here is waiting.
var states := {}
## Per deck, the note that is being held, or null.
var holding: Array[RingChart.Note] = [null, null]
## Per deck, the note that was caught last.
var last_hit: Array[RingChart.Note] = [null, null]

var _next: Array[int] = [0, 0]
## Per deck: beat of a press that has not found its bar yet, and how long it has been looking.
var _press_beat := Vector2.ZERO
var _press_age := Vector2(-1.0, -1.0)
var _loose := Vector2.ZERO
var _ticks := Vector2.ZERO
var _was_in_place: Array[RingChart.Note] = [null, null]


func _init(new_level: RingChart, new_controls: RingControls) -> void:
	level = new_level
	super(level.song, new_controls)


func ring(deck: int) -> RingControls.Ring:
	return (controls as RingControls).rings[deck]


## The next bar that has not come in yet, or null.
func next_note(deck: int) -> RingChart.Note:
	return level.notes[deck][_next[deck]] if _next[deck] < level.notes[deck].size() else null


func fits(note: RingChart.Note) -> bool:
	return ring(note.deck).slot == note.slot and ring(note.deck).third == note.third


## Starts later in the song, as if everything before had been played.
func skip_to(new_beat: float) -> void:
	beat = new_beat
	for deck in level.decks:
		while next_note(deck) and next_note(deck).beat < new_beat:
			states[next_note(deck)] = State.DONE
			_next[deck] += 1


func update(new_beat: float, delta: float) -> void:
	beat = maxf(new_beat, beat)
	(controls as RingControls).listen(level, beat, delta)
	for deck in level.decks:
		_judge_hold(deck, delta)
		_judge_press(deck, delta)
		_judge_turn(deck)
		_judge_missed(deck)
		_notice_place(deck)


func _judge_press(deck: int, delta: float) -> void:
	if ring(deck).struck:
		_press_age[deck] = 0.0
		_press_beat[deck] = beat
	elif _press_age[deck] >= 0.0:
		_press_age[deck] += delta
	if _press_age[deck] < 0.0:
		return
	var note := next_note(deck)
	var off := chart.seconds(_press_beat[deck] - note.beat) if note else INF
	if absf(off) > STRIKE_WINDOW:
		_press_age[deck] = -1.0
		struck.emit(deck, false)
	elif fits(note):
		_press_age[deck] = -1.0
		_hit(note, off)
	elif _press_age[deck] >= LATE_MOVE:
		_press_age[deck] = -1.0
		struck.emit(deck, false)


func _judge_turn(deck: int) -> void:
	var note := next_note(deck)
	if note == null or note.beat > beat or level.way(deck, note.beat) != RingChart.Way.SPIN:
		return
	var late := chart.seconds(beat - note.beat)
	if fits(note) and late < LATE_TURN:
		_hit(note, late)


func _hit(note: RingChart.Note, off: float) -> void:
	_next[note.deck] += 1
	last_hit[note.deck] = note
	clean = absf(off) < STRIKE_CLEAN
	if level.way(note.deck, note.beat) == RingChart.Way.WHOLE:
		offsets.append(off) # turning says little about a delay
	_mark(1.0 if clean else 0.6, TAP_WEIGHT)
	states[note] = State.DONE
	if note.length > 0.0:
		states[note] = State.HOLDING
		holding[note.deck] = note
		_loose[note.deck] = 0.0
		_ticks[note.deck] = note.beat + 0.5
	struck.emit(note.deck, true)


func _judge_hold(deck: int, delta: float) -> void:
	var note := holding[deck]
	if note == null:
		return
	var left := chart.seconds(note.end() - beat)
	var good := fits(note) and (ring(deck).held or level.way(deck, note.beat) == RingChart.Way.SPIN)
	_loose[deck] = 0.0 if good else _loose[deck] + delta
	if left <= 0.0 or (left < EARLY_END and not good):
		holding[deck] = null
		states[note] = State.DONE
		_mark(1.0, HOLD_WEIGHT)
		finished.emit(note)
	elif _loose[deck] > GRACE:
		holding[deck] = null
		states[note] = State.MISSED
		_mark(0.0, TAP_WEIGHT)
		dropped.emit(note)
	elif beat >= _ticks[deck]:
		_ticks[deck] += 0.5
		_mark(1.0, HOLD_WEIGHT)


func _judge_missed(deck: int) -> void:
	var note := next_note(deck)
	while note and chart.seconds(beat - note.beat) > STRIKE_WINDOW:
		_next[deck] += 1
		states[note] = State.MISSED
		_mark(0.0, TAP_WEIGHT)
		missed.emit(note)
		note = next_note(deck)


func _notice_place(deck: int) -> void:
	var note := next_note(deck)
	if note == null or _was_in_place[deck] == note or holding[deck] or note.beat - beat > FORESIGHT or not fits(note):
		return
	_was_in_place[deck] = note
	in_place.emit(deck)


## For the worlds, which show when a hand is wrong for long. Here that is only a lost hold.
func overlap(_deck: int) -> float:
	return 1.0


func stem_open(deck: int, stem: int) -> float:
	return HEARD[ring(deck).slot][stem]
