"""Makes a level out of one finished song, which the game plays untouched.

    python tools/build_stems.py --vocals SONG.wav MODEL_DIR STEMS
    python tools/build_song.py tools/songs/NAME.json SONG.wav STEMS

The song sheet NAME.json is written by hand: title, tempo, where the first bar starts, bars
in which the song waits ("holds": that bar lasts so many seconds longer), and the sections
with the parts each hand follows. This script listens to the stems and writes:

    play/levels/songs/NAME.ogg     the song, with some silence in front (not in the repository)
    play/levels/NAME.json          moves and strikes for each pace
    play/levels/NAME.music.json    how loud each stem is, and on which beats it hits

How the notes are chosen: a hand points at one part of the song (bass, drums, chords, voice)
and strikes only where that part really strikes. Between the strikes it moves: FIGURES lists how
the hands turn, resize and change the lines together, and a higher pace mixes them faster. Every
move ends on a beat. A new section starts with both hands arriving on its first beat.
Needs numpy, scipy, soundfile and ffmpeg.
"""
import json
import subprocess
import sys
from pathlib import Path

import numpy as np
import soundfile

from build_level import LEVEL_RATE, RATE, STEMS, hits, loudness

ROOT = Path(__file__).resolve().parent.parent
GRID = 4  # places for a strike per beat
HOP = 128
LEAD = 4  # beats of silence before the first bar at least
ALIVE = 12  # loudness (0..99) that a part needs to be worth pointing at
CENTER = {"bass": 0.125, "drums": 0.375, "chords": 0.625, "air": 0.875}
VOICE = "air"
WORDS = {"bass": "bass", "drums": "drums", "chords": "chords", "air": "voice"}

# Per pace. apart: least beats between two strikes of a hand. between: the same for one hand
# after the other. fine: places per beat strikes may use. notes: strikes per bar and hand in a full
# section. rest: beats free of strikes next to a hand's own move. reach: the least a wheel turns, in segments.
PACES = [
    dict(apart=1.0, between=1.0, fine=1, notes=1.5, rest=0.5, reach=1, enter=3.0),
    dict(apart=0.5, between=0.5, fine=2, notes=1.5, rest=0.5, reach=1, enter=2.0),
    dict(apart=0.5, between=0.25, fine=4, notes=2.5, rest=0.25, reach=2, enter=1.5),
]

# The challenge comes from figures, which mix the movements of both hands:
#   counter  both wheels turn, one up and one down
#   cross    one hand turns while the other changes its width
#   scissor  one hand opens while the other closes
#   turn     one hand turns alone
#   widths   one hand changes the width of the falling lines, several times in a row
# Each row is a phrase: (beat on which the figure ends, figure, beats it takes). `widths` has a
# list of beats. Hands swap roles from phrase to phrase. A phrase is 16 beats at slow, else 8.
FIGURES = [
    [
        [(4, "counter", 3.0), ([8, 10], "widths", 1.5), (14, "cross", 3.0)],
        [(4, "cross", 3.0), (8, "counter", 3.0), ([12, 14], "widths", 1.5)],
    ],
    [
        [(4, "counter", 2.0), ([5, 6, 7], "widths", 0.75)],
        [(2, "cross", 1.5), (4, "cross back", 1.5), (7, "counter", 2.0)],
        [([1, 2, 3], "widths", 0.75), (6, "cross", 2.0)],
        [(3, "counter", 2.0), (6, "counter", 2.0)],
    ],
    [
        [(2, "counter", 1.25), (4, "counter", 1.25), ([4.5, 5, 5.5, 6], "widths", 0.4), (6, "turn back", 1.25)],
        [(2, "cross", 1.25), (4, "cross back", 1.25), (6, "counter", 1.25)],
        [([1, 2, 3, 4], "widths", 0.6), (2, "resize back", 1.25), (4, "turn back", 1.25), (6, "counter", 1.25)],
        [(2, "scissor", 1.25), (4, "counter", 1.25), ([5, 5.5, 6], "widths", 0.4), (6, "resize back", 1.25)],
    ],
]
# Ports cover whole segments, counted from the lowest one, and grow at the top, see play/chart/segments.gd
SEGMENTS = [4, 6, 8]
WIDEST = 0.75
# How far a hand turns in one move, see play/chart/chart.gd
TURN_TIME = 0.2
TURN_MOST = 4
START_WIDTH = 0.25
SIDES = ["left", "right"]


def onsets(mono, low, high, size=1024):
    """How strongly the sound rises between two frequencies, HOP samples apart."""
    frames = np.lib.stride_tricks.sliding_window_view(np.pad(mono, (size // 2, size)), size)[::HOP][:len(mono) // HOP]
    window = np.hanning(size).astype(np.float32)
    first, last = max(int(low * size / RATE), 1), int(high * size / RATE) + 1
    power = np.concatenate([np.log1p(20 * np.abs(np.fft.rfft(frames[i:i + 4096] * window, axis=1)[:, first:last])).astype(np.float32)
                            for i in range(0, len(frames), 4096)])
    gap = 4  # compares with 12 ms earlier, so a soft consonant counts too
    rise = np.maximum(0, power[gap:] - power[:-gap]).sum(axis=1)
    return np.concatenate([np.zeros(gap), rise])


def on_grid(rise, beat, count, tolerance=0.055):
    """Strength of the best rise near each grid place, and how many seconds off it is."""
    reach = min(int(tolerance * RATE / HOP), int(beat / GRID / HOP / 2))
    fall = np.exp(-0.5 * (np.arange(-reach, reach + 1) / (reach * 0.6)) ** 2)
    padded = np.pad(rise, (reach, reach * 2 + int(beat)))
    strength, off = np.zeros(count), np.zeros(count)
    for i in range(count):
        middle = round(i * beat / GRID / HOP)
        near = padded[middle:middle + 2 * reach + 1]
        if len(near) == len(fall):
            best = int((near * fall).argmax())
            strength[i], off[i] = near[best] * fall[best], (best - reach) * HOP / RATE
    return strength / max(np.percentile(strength, 97), 1e-6), off


def heard(path, first, pad, count, sheet):
    """One stem on an even grid: `pad` samples before the first bar, without what a hold adds."""
    wave = soundfile.read(path, dtype="float32", always_2d=True)[0].mean(axis=1)
    wave = wave[first - pad:] if first >= pad else np.pad(wave, (pad - first, 0))
    bar = 240 / sheet["bpm"] * RATE
    for hold in sheet.get("holds", []):
        end = pad + round((hold["bar"] + 1) * bar)
        wave = np.delete(wave, slice(end, end + round(hold["seconds"] * RATE)))
    return np.pad(wave, (0, max(count - len(wave), 0)))[:count]


class Song:
    def __init__(self, sheet, stems, start, count):
        """start: sample at which beat 0 lies in the stems. count: beats of the level."""
        self.beat = 60 / sheet["bpm"] * RATE
        self.beats = count
        waves = {stem: heard(stems / f"{stem}.flac", start, 0, round(count * self.beat), sheet) for stem in STEMS}
        places = count * GRID
        kick, self.kick_off = on_grid(onsets(waves["drums"], 30, 150, 2048), self.beat, places)
        snare, self.snare_off = on_grid(onsets(waves["drums"], 300, 9000), self.beat, places)
        self.strength = {
            "drums": np.maximum(0.9 * kick, snare),
            "bass": on_grid(onsets(waves["bass"], 40, 600, 2048), self.beat, places)[0],
            "chords": on_grid(onsets(waves["chords"], 150, 6000), self.beat, places)[0],
            VOICE: on_grid(onsets(waves[VOICE], 200, 7000), self.beat, places)[0],
        }
        self.loud = {stem: loudness(waves[stem], self.beat / LEVEL_RATE, count * LEVEL_RATE) for stem in STEMS}
        self.offsets = {"kick": (kick, self.kick_off), "snare": (snare, self.snare_off)}

    def alive(self, stem, start, end):
        """Is this part heard in every bar between two beats?"""
        bars = range(int(start // 4), int(np.ceil(end / 4)))
        return all(self.loud[stem][bar * 4 * LEVEL_RATE:(bar + 1) * 4 * LEVEL_RATE].max(initial=0) >= ALIVE for bar in bars)

    def full(self, start, end):
        """0..1, how much is going on."""
        part = slice(int(start * LEVEL_RATE), int(end * LEVEL_RATE))
        return float(np.mean([self.loud[stem][part].mean() / 99 for stem in ("drums", "bass", VOICE)])) if end > start else 0.0


def section_at(sections, beat):
    return [s for s in sections if s["bar"] * 4 <= beat][-1]


def section_end(sections, section, length):
    after = [s["bar"] * 4 for s in sections if s["bar"] > section["bar"]]
    return min(after + [length])


class Hand:
    def __init__(self, deck, stem, count):
        self.deck, self.count = deck, count
        # Rounded like in play/chart/segments.gd
        self.size = int(START_WIDTH * count + 0.5)  # in segments
        self.low = max(int(CENTER[stem] * count - self.size / 2 + 0.5), 0)  # the lowest one
        self.knob = 1
        self.busy = 0.0  # until this beat
        self.been = [self.low]  # the latest last
        self.sizes = [self.size]
        self.moves, self.parts = [], [(0, stem)]  # parts: (from beat, stem that the hand strikes)

    def move(self, control, to, end, takes, cue):
        """`to`: the lowest segment for the wheel, a number of segments for the slider."""
        if control == "wheel":
            self.low = to
            self.been.append(to)
        elif control == "slider":
            self.size, self.low = to, self.low_for(to)
            self.sizes.append(to)
        else:
            self.knob = to
        # A level tells the port's middle and width as shares of the rim
        value = dict(wheel=(self.low + self.size / 2) / self.count, slider=self.size / self.count, knob=to)[control]
        self.moves.append(dict(bar=end / 4, takes=takes / 4, deck=self.deck, control=control, to=round(value, 4), cue=cue))
        self.busy = end
        if control != "knob":
            self.parts.append((end, self.stem()))

    def low_for(self, size):
        """A port at the very top moves down to grow."""
        return min(self.low, self.count - size)

    def stem(self):
        """The part under the hand: the one the port covers most, the drums and voice first."""
        cover = covered(self.low, self.size, self.count)
        return max(("drums", VOICE, "chords", "bass"), key=lambda stem: round(cover[stem], 3))


def covered(low, size, count):
    """How much of each part a port is open onto."""
    low, high = low / count, (low + size) / count
    return {stem: max(min(high, (i + 1) * 0.25) - max(low, i * 0.25), 0) for i, stem in enumerate(STEMS)}


class Writer:
    """Writes the moves of one pace, figure by figure."""

    def __init__(self, song, sections, pace):
        self.song, self.sections, self.pace = song, sections, pace
        self.rules = PACES[pace]
        self.count = SEGMENTS[pace]
        self.hands = [Hand(deck, sections[0]["hands"][deck][0], self.count) for deck in (0, 1)]

    def write(self):
        phrase = 16 if self.pace == 0 else 8
        count = 0
        for section in self.sections:
            start, end = section["bar"] * 4, section_end(self.sections, section, self.song.beats)
            if section.get("notes", 1.0) == 0:
                continue
            if start > 0:
                self.figure("counter", start, self.rules["enter"], 0, section, section["name"])
                self.leave_silence(start, section)
            for i, begin in enumerate(range(start, end, phrase)):
                rows = FIGURES[self.pace][count % len(FIGURES[self.pace])]
                if section.get("notes", 1.0) < 0.75 and self.pace > 0 and i % 2:
                    rows = rows[:1]
                for at, kind, takes in rows:
                    last = at[-1] if isinstance(at, list) else at
                    # Leaves the hands free to arrive on the first beat of the next section
                    if begin + last <= end - self.rules["enter"] and begin + last <= self.song.beats - 4:
                        times = [begin + t for t in at] if isinstance(at, list) else begin + at
                        self.figure(kind, times, takes, count % 2, section)
                count += 1
        return self.hands

    def figure(self, kind, at, takes, lead, section, title=""):
        if kind.endswith(" back"):
            kind, lead = kind.removesuffix(" back"), 1 - lead
        one, other = self.hands[lead], self.hands[1 - lead]
        cue = f"{title}: " if title else ""
        if kind == "widths":
            for beat in at:
                self.width(one, beat, takes)
            return
        start = at - takes
        if one.busy > start + 1e-6 or (kind not in ("turn", "resize") and other.busy > start + 1e-6):
            return
        until = min(at + 16, section_end(self.sections, section, self.song.beats))
        if kind == "counter":
            pairs = [(a, b) for a in self.turns(one, at, takes, until) for b in self.turns(other, at, takes, until)
                     if (a - one.low) * (b - other.low) < 0]
            if pairs:
                a, b = max(pairs, key=lambda pair: self.worth(one, pair[0], section) + self.worth(other, pair[1], section))
                words = cue + "turn both, opposite ways" if cue else "Turn both, opposite ways"
                one.move("wheel", a, at, takes, words)
                other.move("wheel", b, at, takes, words)
                return
            kind = "cross"
        if kind == "cross":
            words = f"{cue}{'t' if cue else 'T'}urn {SIDES[one.deck]}, resize {SIDES[other.deck]}"
            self.turn(one, at, takes, until, section, words)
            self.resize(other, at, takes, until, words)
        elif kind == "scissor":
            wide, tight = (one, other) if one.size <= other.size else (other, one)
            self.resize(wide, at, takes, until, "Open one, close the other", 1)
            self.resize(tight, at, takes, until, "Open one, close the other", -1)
        elif kind == "turn":
            self.turn(one, at, takes, until, section, f"Turn {SIDES[one.deck]}")
        elif kind == "resize":
            self.resize(one, at, takes, until, f"Resize {SIDES[one.deck]}")

    def leave_silence(self, at, section):
        """A hand that did not move into a new section can't stay on a part that ends there."""
        until = min(at + 16, section_end(self.sections, section, self.song.beats))
        for hand in self.hands:
            if hand.busy < at - self.rules["enter"] + 1e-6 and not self.fits(hand.low, hand.size, at, until):
                words = f"{section['name']}: turn {SIDES[hand.deck]}"
                self.turn(hand, at, self.rules["enter"], until, section, words)

    def fits(self, low, size, at, until):
        """A port may not open onto a part that is silent in the song."""
        return all(cover < 0.6 / self.count or self.song.alive(stem, at, until) for stem, cover in covered(low, size, self.count).items())

    def turns(self, hand, at, takes, until):
        """Lowest segments the hand can reach in this time and that are a real turn away."""
        most = min(int(takes * self.song.beat / RATE / TURN_TIME), TURN_MOST)
        least = min(self.rules["reach"], most)
        return [low for low in range(self.count - hand.size + 1)
                if least <= abs(low - hand.low) <= most and self.fits(low, hand.size, at, until)]

    def worth(self, hand, low, section):
        """Better if it points at a part this hand follows in this section, and if it is a real turn."""
        cover = covered(low, hand.size, self.count)
        parts = section["hands"][hand.deck]
        far = abs(low - hand.low) / self.count
        stale = 0.5 * hand.been[-4:].count(low)  # going back and forth between two places gets dull
        home = 0.6 if any(low <= center * self.count <= low + hand.size for center in CENTER.values()) else 0
        return 2 * sum(cover[part] for part in parts) / 0.25 / len(parts) + home + (far if self.pace else -far) - stale

    def turn(self, hand, at, takes, until, section, cue):
        places = self.turns(hand, at, takes, until)
        if places:
            hand.move("wheel", max(places, key=lambda low: self.worth(hand, low, section)), at, takes, cue)

    def resize(self, hand, at, takes, until, cue, way=0):
        sizes = [size for size in range(1, int(self.count * WIDEST) + 1) if size != hand.size
                 and self.fits(hand.low_for(size), size, at, until) and (size - hand.size) * way >= 0]
        if self.song.beats > until >= at and until - at <= 4:  # a wide port could not turn far enough into the next section
            sizes = [size for size in sizes if size <= self.count // 2]
        if sizes:
            # Far, so the change is easy to see, but not always between the same two widths, and
            # with some room left to turn
            hand.move("slider", max(sizes, key=lambda size: min(abs(size - hand.size) / self.count, 0.4) - 0.15 * hand.sizes[-3:].count(size)
                                    - 0.25 * max(size / self.count - 0.5, 0)), at, takes, cue)

    def width(self, hand, at, takes):
        if hand.busy > at - takes + 1e-6:
            return
        steps = [1, 2, 1, 0]
        done = len([m for m in hand.moves if m["control"] == "knob"])
        to = steps[(done + 1) % 4]
        if to != hand.knob:
            hand.move("knob", to, at, takes, "Match the falling lines")


def write_strikes(song, sections, hands, pace):
    rules = PACES[pace]
    moves = [(m["bar"] * 4 - m["takes"] * 4, m["bar"] * 4, m["deck"]) for hand in hands for m in hand.moves]
    wanted = []
    for section in sections:
        start, end = section["bar"] * 4, section_end(sections, section, song.beats)
        for hand in hands:
            spans = hand.parts + [(song.beats, None)]
            for (a, stem), (b, _) in zip(spans, spans[1:]):
                a, b = max(a, start), min(b, end)
                if b > a:
                    wanted += choose(song, stem, a, b, start, rules, section.get("notes", 1.0), hand.deck)
    wanted.sort(reverse=True)
    taken = []
    for strength, at, deck in wanted:
        own = any(d == deck and s - rules["rest"] / 2 < at < e + (rules["rest"] if pace < 2 else 0) and at != e for s, e, d in moves)
        if own or (pace == 0 and any(d == deck and at == e for s, e, d in moves)):
            continue
        busy = sum(s < at < e for s, e, d in moves) + sum(t == at for t, _ in taken)
        if busy > 1:
            continue
        if any(abs(t - at) < (rules["apart"] if d == deck else rules["between"]) and not (d != deck and t == at) for t, d in taken):
            continue
        taken.append((at, deck))
    return [dict(beat=at, deck=deck) for at, deck in sorted(taken)]


def choose(song, stem, a, b, start, rules, share, deck):
    """The strongest places of one part between two beats, a few per bar."""
    line = song.strength[stem]
    found = []
    skip = GRID // rules["fine"]
    for bar in range(int(a // 4), int(np.ceil(b / 4))):
        first, last = max(a, bar * 4), min(b, (bar + 1) * 4)
        scores = []
        for place in range(int(first * GRID), int(last * GRID), skip):
            strength = line[place]
            if stem != VOICE:  # a groove repeats, so a place is stronger if it returns every other bar
                same = [line[p] for p in range(int(start * GRID) + (place - int(start * GRID)) % (8 * GRID), len(line), 8 * GRID)
                        if start * GRID <= p < b * GRID]
                strength = 0.4 * strength + 0.6 * float(np.mean(same)) if line[place] > 0.12 else 0
            loud = song.loud[stem][min(int(place * LEVEL_RATE / GRID) + 1, len(song.loud[stem]) - 1)]
            if strength < 0.22 or loud < ALIVE:
                continue
            on_beat, on_half = place % GRID == 0, place % (GRID // 2) == 0
            scores.append((strength * (1.0 if on_beat else 0.85 if on_half else 0.65), place / GRID, deck))
        room = max(round(rules["notes"] * share * (last - first) / 4), 1)
        kept = []
        for score in sorted(scores, reverse=True):
            if len(kept) < room and all(abs(score[1] - k[1]) >= rules["apart"] for k in kept):
                kept.append(score)
        found += kept
    return found


def main():
    sheet_path, audio, stems = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
    sheet, name = json.loads(sheet_path.read_text()), sheet_path.stem
    beat = 60 / sheet["bpm"] * RATE
    first = round(sheet["first_beat"] * RATE)
    held = sum(hold["seconds"] for hold in sheet.get("holds", []))
    lead = int(np.ceil(max(LEAD, first / beat + 0.5)))
    pad = round(lead * beat) - first
    wave, rate = soundfile.read(audio, dtype="float32", always_2d=True)
    assert rate == RATE, "resample the song to 44.1 kHz first"
    out = ROOT / "play/levels/songs"
    out.mkdir(exist_ok=True)
    whole = np.concatenate([np.zeros((pad, 2), np.float32), wave * 10 ** (sheet.get("gain_db", 0) / 20)])
    needed = round((lead + sheet["bars"] * 4 + 4) * beat + held * RATE)
    if len(whole) < needed:
        whole = np.pad(whole, ((0, needed - len(whole)), (0, 0)))
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(RATE), "-ac", "2", "-i", "-", "-c:a", "libvorbis", "-q:a", "6",
                    str(out / f"{name}.ogg")], input=whole.tobytes(), check=True)

    song = Song(sheet, stems, first, sheet["bars"] * 4)
    sections = sheet["sections"]
    paces = []
    for pace in range(3):
        hands = Writer(song, sections, pace).write()
        moves = sorted((m for hand in hands for m in hand.moves), key=lambda m: m["bar"])
        strikes = write_strikes(song, sections, hands, pace)
        paces.append(dict(moves=moves, strikes=strikes))
        both = sum(1 for m in hands[0].moves for n in hands[1].moves if m["bar"] == n["bar"])
        print(f"pace {pace}: {len(moves)} moves ({both} times both hands at once), {len(strikes)} strikes, {len(strikes) / sheet['bars']:.1f} per bar")
    info = dict(song=sheet["title"], artist=sheet["artist"])
    chart = dict(name=sheet["name"], order=sheet["order"], world=sheet["world"], bpm=sheet["bpm"], bars=sheet["bars"], lead_in=lead,
                 track=f"res://play/levels/songs/{name}.ogg", stem_names=["Bass", "Drums", "Chords", "Voice"],
                 holds=sheet.get("holds", []),
                 drops=[s["bar"] * 4 for s in sections if s.get("drop")],
                 choruses=choruses(sections, sheet["bars"]),
                 decks=[dict(info, start=dict(wheel=CENTER[sections[0]["hands"][deck][0]], slider=START_WIDTH, knob=1)) for deck in (0, 1)],
                 paces=paces)
    text = json.dumps(chart, indent=1)
    (ROOT / f"play/levels/{name}.json").write_text(compact(text) + "\n")

    levels, struck = {}, {}
    for stem in STEMS:
        mono = heard(stems / f"{stem}.flac", first, round(lead * beat), needed, sheet)
        levels[stem] = loudness(mono, beat / LEVEL_RATE, (lead + sheet["bars"] * 4 + 1) * LEVEL_RATE).tolist()
        struck[stem] = [at - lead for at in hits(mono, beat, (lead + sheet["bars"] * 4) * 2, stem == "drums") if at >= lead]
    (ROOT / f"play/levels/{name}.music.json").write_text(json.dumps(dict(level_rate=LEVEL_RATE, levels=[levels], hits=[struck]), separators=(",", ":")) + "\n")
    for part, (strength, off) in song.offsets.items():
        real = off[strength > 0.6]
        print(f"{part}: {len(real)} strong hits, median {np.median(real) * 1000:+.0f} ms from the grid, 90% within {np.percentile(np.abs(real), 90) * 1000:.0f} ms")


def choruses(sections, bars):
    """[from, to] in beats, for each run of sections that say "chorus"."""
    found = []
    for section, after in zip(sections, sections[1:] + [dict(bar=bars)]):
        if section.get("chorus"):
            if found and found[-1][1] == section["bar"] * 4:
                found[-1][1] = after["bar"] * 4
            else:
                found.append([section["bar"] * 4, after["bar"] * 4])
    return found


def compact(text):
    """One move or strike per line."""
    import re
    return re.sub(r"\{\n\s+(\"(?:bar|beat)\"[^{}]*?)\n\s+\}", lambda m: "{" + re.sub(r"\n\s+", " ", m[1]) + "}", text)


if __name__ == "__main__":
    main()
