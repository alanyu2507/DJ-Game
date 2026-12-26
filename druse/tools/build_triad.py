"""Writes the levels of Triad, the game with one or two circles, for songs that build_song.py knows.

    python tools/build_triad.py tools/songs/NAME.json STEMS

Reads play/levels/NAME.json for the song's length and drops, listens to the stems, and writes
triad/levels/NAME.json: for each pace the bars that come in and the moves that get a hand there,
once for two circles ("paces") and once for a single one ("single").

How a level is made: each hand follows one part of the song, as in build_song.py, and its bars
come in where that part really strikes. A part that rings on makes a bar that is held. High notes
are at the top, low notes at the bottom, and which third a bar comes from follows PATTERNS,
which repeat when a section of the song returns. A single circle follows the parts of both hands
in turns, two measures each, and gets more bars than either of the two circles.

Every change of place is a move with its own time, and moves only happen if there is a free hand.
On the DJ board the hands are crossed: a hand turns one circle's turntable, and works the slider
and the button of the other circle. So nobody turns a circle while the other one is being held.
A single circle is turned by one hand, and moved and caught by the other.
Needs numpy, scipy and soundfile.
"""
import json
import sys
from itertools import zip_longest
from pathlib import Path

import numpy as np
import soundfile

from build_level import RATE
from build_song import GRID, ROOT, VOICE, Song, choose, heard, section_at, section_end

# Per pace. notes: bars per measure and hand in a full section. apart and between: least beats between
# two of one hand, and of different hands. fine: places per beat. turn, slide: seconds for a third of
# a turn and for one step up or down. reach: seconds for a hand to get to another control.
# hold: longest hold in beats. every: beats after which a circle may change its height.
PACES = [
    dict(notes=1.3, apart=2.0, between=1.0, fine=1, turn=0.75, slide=0.60, reach=0.15, hold=4, every=8),
    dict(notes=2.0, apart=1.0, between=0.5, fine=2, turn=0.48, slide=0.38, reach=0.10, hold=4, every=4),
    dict(notes=2.8, apart=0.5, between=0.5, fine=2, turn=0.34, slide=0.27, reach=0.06, hold=3, every=4),
]
# The same for a single circle, where it differs
SINGLE = [dict(notes=1.9), dict(notes=2.8), dict(notes=3.6)]
# Which way each hand turns before its next bars, 1 is clockwise: (left hand, right hand).
PATTERNS = [
    ([1, 1, 1, 0], [-1, -1, -1, 0]),
    ([1, -1, 1, -1], [-1, 1, -1, 1]),
    ([1, 1, 0, -1], [0, -1, -1, 1]),
    ([1, 1, -1, -1], [1, 1, -1, -1]),
    ([-1, -1, 1, 1], [1, 1, -1, -1]),
    ([1, 0, 1, 1], [1, 1, 0, 1]),
]
# Heights of a hand without a melody, one for each stretch of `every` beats
HEIGHTS = [[1, 0, 1, 2], [0, 1, 2, 1], [2, 1, 0, 1], [1, 2, 1, 0]]
PHRASE = 16  # beats that one pattern lasts
SETTLE = 0.05  # seconds a hand is in place before the bar arrives
STEP = 0.05
RINGS = 0.55  # share of a note's loudness that a part must keep to be held
SHORTEST = 1.0
START = dict(slot=1, third=0)


def pitches(mono, beat, count):
    """The melody's height on each half beat in octaves, nan where there is none."""
    size = 2048
    found = np.full(count * 2, np.nan)
    for i in range(count * 2):
        at = int((i + 0.35) * beat / 2)
        part = mono[at:at + size]
        if len(part) < size or np.sqrt(np.mean(part ** 2)) < 0.01:
            continue
        spectrum = np.fft.rfft((part - part.mean()) * np.hanning(size), size * 2)
        same = np.fft.irfft(np.abs(spectrum) ** 2)[:size]
        low, high = RATE // 900, RATE // 110
        best = low + int(same[low:high].argmax())
        if same[best] > 0.45 * same[0]:
            found[i] = np.log2(RATE / best)
    return found


class Hands:
    """What each hand is busy with. 0 is the left hand."""

    def __init__(self, rules):
        self.rules = rules
        self.busy = [[], []]

    @staticmethod
    def of(deck, control):
        return deck if control == "turn" else 1 - deck

    def free(self, deck, control, start, end):
        for name, a, b in self.busy[self.of(deck, control)]:
            room = 0 if name == (deck, control) else self.rules["reach"]
            if start < b + room - 1e-6 and end > a - room + 1e-6:
                return False
        return True

    def take(self, deck, control, start, end):
        self.busy[self.of(deck, control)].append(((deck, control), start, end))


def write(song, sheet, chart, pace, melodies, single=False):
    rules = PACES[pace] | SINGLE[pace] if single else PACES[pace]
    decks = (0,) if single else (0, 1)
    sections, second = sheet["sections"], 60 / sheet["bpm"]
    notes = pick_notes(song, sections, chart, rules, decks)
    add_holds(notes, song, sections, rules, second)
    notes = add_drops(notes, chart["drops"], rules, decks)
    hands = Hands(rules)
    for note in notes:
        hands.take(note["deck"], "press", note["beat"] * second, (note["beat"] + note["length"]) * second)

    names = [s["name"] for s in sections]
    place = [dict(START), dict(START)]
    since = [-9.0, -9.0]  # when each hand's last bar was over
    count = [0, 0]
    phrase_was = None
    since_turn = None
    moves = []
    for note in notes:
        deck, at = note["deck"], note["beat"] * second
        section = section_at(sections, note["beat"])
        phrase = int((note["beat"] - section["bar"] * 4) // PHRASE)
        if (section["bar"], phrase) != phrase_was:
            phrase_was, count = (section["bar"], phrase), [0, 0]
        # The same section sounds alike each time, so it is played alike
        kind = names.index(section["name"]) + phrase
        way = PATTERNS[kind % len(PATTERNS)][deck][count[deck] % 4]
        wanted = []
        height = height_of(note, section, melodies, kind, rules, deck)
        if height != place[deck]["slot"]:
            wanted.append(("slide", height, rules["slide"] * (1 + 0.5 * (abs(height - place[deck]["slot"]) - 1))))
        if way:
            wanted.append(("turn", (place[deck]["third"] + way) % 3, rules["turn"]))
        first = since[deck] + rules["reach"]
        # Heights change rarely, so they go first, right before the bar
        last = at - SETTLE
        for control, to, takes in wanted:
            start = last - takes
            while start >= first - 1e-6 and not hands.free(deck, control, start, start + takes):
                start -= STEP
            if start < first - 1e-6:
                continue
            hands.take(deck, control, start, start + takes)
            moves.append(dict(deck=deck, control=control, start=start / second, end=(start + takes) / second, to=to))
            place[deck]["slot" if control == "slide" else "third"] = to
            last = start
            if control == "turn":
                since_turn = note["beat"]
        note.update(place[deck])
        since[deck] = at + note["length"] * second
        if way == 0 or since_turn == note["beat"]:
            count[deck] += 1  # else the hand had no time, and turns before its next bar
    moves.sort(key=lambda move: move["start"])
    return dict(notes=[[round(n["beat"], 3), n["deck"], n["slot"], n["third"], n["length"]] for n in notes],
                moves=[[m["deck"], m["control"], round(m["start"], 3), round(m["end"], 3), m["to"]] for m in moves])


def pick_notes(song, sections, chart, rules, decks):
    """The places where the parts strike hardest."""
    wanted = []
    for section in sections:
        start, end = section["bar"] * 4, section_end(sections, section, song.beats)
        share = section.get("notes", 1.0)
        if share == 0:
            continue
        for deck in decks:
            parts = parts_of(song, section, start, end, deck)
            if len(decks) == 1:
                parts = [part for pair in zip_longest(parts, parts_of(song, section, start, end, 1)) for part in pair if part]
            for i, a in enumerate(range(start, end, 8)):  # every part gets its turn
                part = parts[i % len(parts)]
                wanted += [found + (part,) for found in choose(song, part, a, min(a + 8, end), start, rules, share, deck)]
    wanted.sort(reverse=True)
    taken = []
    for strength, at, deck, part in wanted:
        if at < 2 or at > song.beats - 2:
            continue
        if any(abs(t["beat"] - at) < (rules["apart"] if t["deck"] == deck else rules["between"]) and not (t["deck"] != deck and t["beat"] == at) for t in taken):
            continue
        taken.append(dict(beat=at, deck=deck, length=0, part=part))
    taken.sort(key=lambda note: (note["beat"], note["deck"]))
    return taken


def parts_of(song, section, start, end, hand):
    parts = section["hands"][hand]
    return [part for part in parts if song.alive(part, start, min(start + 8, end))] or parts


def add_holds(notes, song, sections, rules, second):
    """A bar is held for as long as its part rings on, if the hand has the time."""
    recent = [-99, -99]
    for i, note in enumerate(notes):
        deck, at, part = note["deck"], note["beat"], note["part"]
        if part == "drums" or at - recent[deck] < 6:
            continue
        section_ends = section_end(sections, section_at(sections, at), song.beats)
        after = [n["beat"] for n in notes[i + 1:] if n["deck"] == deck][:1] or [song.beats]
        room = min(after[0] - (rules["turn"] + rules["reach"] + SETTLE) / second, section_ends, at + rules["hold"])
        line = song.loud[part]
        rate = len(line) / song.beats
        level = line[int(at * rate):int((at + 0.5) * rate) + 1].max()
        end = at
        while end + 0.5 <= room and line[int(end * rate):int((end + 0.5) * rate) + 1].mean() > RINGS * level:
            end += 0.5
        if end - at >= SHORTEST:
            note["length"] = end - at
            recent[deck] = end


def add_drops(notes, drops, rules, decks):
    """The dark bar before a drop is one long hold for every circle, and the drop hits them all."""
    length = 3.0 if rules["slide"] < 0.5 else 2.5
    for drop in drops:
        if drop < 8:
            continue
        kept = []
        for note in notes:
            end = note["beat"] + note["length"]
            if drop - 4 <= note["beat"] <= drop or abs(note["beat"] - drop) < rules["apart"]:
                continue
            if note["beat"] < drop - 4 and end > drop - 5:
                note["length"] = drop - 5 - note["beat"] if drop - 5 - note["beat"] >= SHORTEST else 0
            if drop - 4 - rules["apart"] < note["beat"] < drop - 4:
                continue
            kept.append(note)
        for deck in decks:
            kept.append(dict(beat=drop - 4, deck=deck, length=length, part="dark"))
            kept.append(dict(beat=drop, deck=deck, length=0, part="drop"))
        notes = sorted(kept, key=lambda note: (note["beat"], note["deck"]))
    return notes


def height_of(note, section, melodies, kind, rules, deck):
    """0 bottom, 1 middle, 2 top."""
    if note["part"] == "dark":
        return 0
    if note["part"] == "drop":
        return 1
    into = int((note["beat"] - section["bar"] * 4) // rules["every"])
    if note["part"] in melodies:
        line = melodies[note["part"]]
        first = int((section["bar"] * 4 + into * rules["every"]) * 2)
        here = line[first:first + rules["every"] * 2]
        around = line[section["bar"] * 8:section["bar"] * 8 + 64]
        if np.isfinite(here).any() and np.isfinite(around).sum() > 6:
            low, high = np.nanpercentile(around, [36, 64])
            middle = np.nanmedian(here)
            return 0 if middle < low else (2 if middle > high else 1)
    return HEIGHTS[(kind + deck * 2) % len(HEIGHTS)][into % 4]


def main():
    sheet_path, stems = Path(sys.argv[1]), Path(sys.argv[2])
    sheet, name = json.loads(sheet_path.read_text()), sheet_path.stem
    chart = json.loads((ROOT / f"play/levels/{name}.json").read_text())
    beats = chart["bars"] * 4
    first = round(sheet["first_beat"] * RATE)
    song = Song(sheet, stems, first, beats)
    voice = heard(stems / f"{VOICE}.flac", first, 0, round(beats * song.beat), sheet)
    melodies = {VOICE: pitches(voice, song.beat, beats)}
    level = {}
    for kind in ("paces", "single"):
        level[kind] = [write(song, sheet, chart, pace, melodies, kind == "single") for pace in range(3)]
        for pace, written in enumerate(level[kind]):
            print(f"{name}, {kind} {pace}: {describe(written, chart['bars'])}")
    out = ROOT / f"triad/levels/{name}.json"
    out.write_text("{\n" + ",\n".join(f' "{kind}": [\n{as_text(paces)}\n ]' for kind, paces in level.items()) + "\n}\n")


def describe(written, bars):
    notes, moves = written["notes"], written["moves"]
    both = len({n[0] for n in notes if n[1] == 0} & {n[0] for n in notes if n[1] == 1})
    slots = [sum(n[2] == s for n in notes) for s in range(3)]
    thirds = [sum(n[3] == s for n in notes) for s in range(3)]
    return (f"{len(notes)} bars ({sum(n[4] > 0 for n in notes)} held, {both} pairs), "
            f"{sum(m[1] == 'turn' for m in moves)} turns, {sum(m[1] == 'slide' for m in moves)} slides, "
            f"{len(notes) / bars:.1f} per measure, heights {slots}, thirds {thirds}")


def as_text(paces):
    """One row per line."""
    return ",\n".join("  {\n" + ",\n".join(
        f'   "{key}": [\n' + ",\n".join("    " + json.dumps(row) for row in written[key]) + "\n   ]"
        for key in ("notes", "moves")) + "\n  }" for written in paces)


if __name__ == "__main__":
    main()
