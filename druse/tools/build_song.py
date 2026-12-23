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
and strikes only where that part really strikes. Moves end on bar lines, or halfway through
a bar at higher pace. A new section starts with both hands arriving on its first beat.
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

# Per pace. every: beats between moves (the hands take turns); calm: the same in quiet sections. wheel, knob: beats a move takes.
# apart: least beats between two strikes of a hand. between: the same for one hand after the
# other. fine: places per beat strikes may use. notes: strikes per bar and hand in a full section.
# rest: beats free of strikes next to a hand's own move.
PACES = [
    dict(every=8, calm=8, wheel=3.0, knob=2.0, apart=1.0, between=1.0, fine=1, notes=2.0, rest=1.0),
    dict(every=4, calm=4, wheel=2.0, knob=1.5, apart=0.5, between=0.5, fine=2, notes=3.0, rest=0.5),
    dict(every=2, calm=4, wheel=1.5, knob=1.0, apart=0.5, between=0.25, fine=4, notes=4.5, rest=0.25),
]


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
    def __init__(self, deck, first):
        self.deck, self.stem = deck, first
        self.slider, self.knob = 0.25, 1
        self.turn = 0  # which kind of move is next
        self.moves, self.parts = [], []  # parts: (from beat, stem)

    def move(self, control, to, end, takes, cue):
        self.moves.append(dict(bar=end / 4, takes=takes / 4, deck=self.deck, control=control, to=to, cue=cue))


def write_moves(song, sections, pace):
    rules = PACES[pace]
    hands = [Hand(deck, sections[0]["hands"][deck][0]) for deck in (0, 1)]
    for hand in hands:
        hand.parts.append((0, hand.stem))
    beat, who = 4.0, 0
    while beat < song.beats - 4:
        section = section_at(sections, beat)
        fresh = section["bar"] * 4 == beat
        for hand in hands if fresh else [hands[who]]:
            step(song, sections, section, hand, beat, rules, fresh, pace)
        if not fresh:
            who = 1 - who
        before = beat
        beat += rules["every"] if section.get("notes", 1.0) >= 1 else rules["calm"]
        beat = min([s["bar"] * 4 for s in sections if before < s["bar"] * 4 < beat] + [beat])
    return hands


def step(song, sections, section, hand, beat, rules, fresh, pace):
    """Gives a hand its next move, ending on this beat."""
    last = max([m["bar"] * 4 for m in hand.moves], default=0)
    end = section_end(sections, section, song.beats)
    until = min(beat + 8, end)
    parts = [p for p in section["hands"][hand.deck] if song.alive(p, beat, until)]
    word = section["name"]

    def turn_to(stem):
        hand.move("wheel", CENTER[stem], beat, rules["wheel"], f"{word}: follow the {WORDS[stem]}" if fresh else f"Follow the {WORDS[stem]}")
        hand.stem = stem
        hand.parts.append((beat, stem))

    if not song.alive(hand.stem, beat, until) or (fresh and hand.stem != section["hands"][hand.deck][0]):
        better = parts or [s for s in ("drums", VOICE, "chords", "bass") if song.alive(s, beat, until)]
        if better and better[0] != hand.stem and beat - rules["wheel"] >= last:
            turn_to(better[0])
            return
    if fresh:
        wide = section.get("open", 0.25)
        if wide != hand.slider and beat - rules["wheel"] >= last:
            hand.move("slider", wide, beat, rules["wheel"], f"{word}: open up" if wide > hand.slider else f"{word}: close in")
            hand.slider = wide
        return
    # Within a section the hand goes round: point elsewhere, then the falling lines, then the width.
    for _ in range(3):
        kind = ["wheel", "knob", "slider"][hand.turn % 3]
        hand.turn += 1
        if kind == "wheel":
            others = [p for p in parts if p != hand.stem]
            if others and beat - rules["wheel"] >= last:
                turn_to(others[0])
                return
        elif kind == "knob" and beat - rules["knob"] >= last:
            steps = [1, section.get("knob", 2)] if pace < 2 else [1, 2, 1, 0]
            to = steps[(steps.index(hand.knob) + 1) % len(steps)] if hand.knob in steps else 1
            if to == hand.knob:
                continue
            hand.move("knob", to, beat, rules["knob"], ["Narrow the lines", "Lines to the middle", "Widen the lines"][to])
            hand.knob = to
            return
        elif kind == "slider" and beat - rules["wheel"] >= last:
            wide = section.get("open", 0.25)
            to = wide + 0.2 if hand.slider == wide else wide
            hand.move("slider", round(to, 3), beat, rules["wheel"], "Open up" if to > hand.slider else "Close in")
            hand.slider = round(to, 3)
            return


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
        hands = write_moves(song, sections, pace)
        moves = sorted((m for hand in hands for m in hand.moves), key=lambda m: m["bar"])
        strikes = write_strikes(song, sections, hands, pace)
        paces.append(dict(moves=moves, strikes=strikes))
        print(f"pace {pace}: {len(moves)} moves, {len(strikes)} strikes, {len(strikes) / sheet['bars']:.1f} per bar")
    info = dict(song=sheet["title"], artist=sheet["artist"])
    chart = dict(name=sheet["name"], order=sheet["order"], world=sheet["world"], bpm=sheet["bpm"], bars=sheet["bars"], lead_in=lead,
                 track=f"res://play/levels/songs/{name}.ogg", stem_names=["Bass", "Drums", "Chords", "Voice"],
                 holds=sheet.get("holds", []),
                 drops=[s["bar"] * 4 for s in sections if s.get("drop")],
                 decks=[dict(info, start=dict(wheel=CENTER[sections[0]["hands"][deck][0]], slider=0.25, knob=1)) for deck in (0, 1)],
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


def compact(text):
    """One move or strike per line."""
    import re
    return re.sub(r"\{\n\s+(\"(?:bar|beat)\"[^{}]*?)\n\s+\}", lambda m: "{" + re.sub(r"\n\s+", " ", m[1]) + "}", text)


if __name__ == "__main__":
    main()
