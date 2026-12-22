"""Cut the level's audio and derive its wheel paths and bumps from the music.

Usage: python3 tools/build_level.py SOURCE_DIR   (needs numpy and ffmpeg)

SOURCE_DIR holds the original FLAC files named in SOURCES (links are in
audio/LICENSES.md). Sliders, tempo and automation in the level JSON are written
by hand and kept; only the wheel lanes and bumps are replaced.

Each deck gets one change at a time, so a level never asks for more than two at
once. "gap_beats" is the rest between changes on a deck, as [beat, gap] points:
it is the difficulty setting.
"""
import json
import pathlib
import re
import subprocess
import sys

import numpy as np

ROOT = pathlib.Path(__file__).resolve().parent.parent
LEVEL = ROOT / "levels" / "transition_test.json"
RATE = 22050
BEAT = 60 / 125
TAIL_BEATS = 4
TARGET_LUFS = -16
GLIDE = 0.5  # beats a wheel move takes
MIN_MOVE = 0.08  # smaller wheel moves are ignored
BUMP_REST = 0.5  # beats between the end of a change and a bump
BUMP_SPACING = 2.0
# deck: (source file, output file, start in seconds of the excerpt's first beat, set from the kick attack)
SOURCES = {
    "a": ("unfound88_08_-_daniel_fritz_-_dimensions.flac", "dimensions_excerpt.ogg", -0.0034 + 96 * 4 * BEAT),
    "b": ("unfound88_13_-_mika_technika_-_d_m_d.flac", "dmd_excerpt.ogg", 0.0572 + 104 * 4 * BEAT),
}
LOWEST, HIGHEST = 52, 88  # MIDI range searched for the lead


def decode(path):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", str(path), "-ac", "1", "-ar", str(RATE), "-f", "f32le", "-"],
                         capture_output=True, check=True).stdout
    return np.frombuffer(raw, "<f4")


def cut(source, target, start, beats):
    span = ["-ss", f"{start:.4f}", "-t", f"{beats * BEAT:.4f}", "-i", str(source)]
    report = subprocess.run(["ffmpeg", "-hide_banner", "-nostats", *span, "-af", "ebur128", "-f", "null", "-"],
                            capture_output=True, text=True, check=True).stderr
    loudness = float(re.findall(r"I:\s+(-?[\d.]+) LUFS", report)[-1])
    # One fixed gain keeps the track's dynamics. Two decks play at once, so leave headroom.
    subprocess.run(["ffmpeg", "-v", "error", "-y", *span,
                    "-vn", "-map_metadata", "-1", "-af", f"volume={TARGET_LUFS - loudness:.2f}dB",
                    "-c:a", "libvorbis", "-q:a", "6", str(target)], check=True)


def lead_path(audio, beats):
    """Strongest lead pitch per beat, following the smoothest route, as 0..1."""
    size = 8192
    freqs = np.fft.rfftfreq(size, 1 / RATE)
    notes = np.arange(LOWEST, HIGHEST + 1)
    scores = np.zeros((beats, len(notes)))
    for beat in range(beats):
        centre = int((beat + 0.5) * BEAT * RATE)
        chunk = audio[max(0, centre - size // 2): centre + size // 2]
        chunk = np.pad(chunk, (0, size - len(chunk)))
        power = np.abs(np.fft.rfft(chunk * np.hanning(size)))
        for i, note in enumerate(notes):
            hz = 440 * 2 ** ((note - 69) / 12)
            for harmonic, weight in ((1, 1.0), (2, 0.5), (3, 0.3)):
                near = np.abs(freqs - hz * harmonic) < hz * harmonic * 0.028
                scores[beat, i] += weight * power[near].max()
    # A sustained drone would pin the path, so score each note against its own average.
    scores = np.log1p(scores)
    scores -= 0.7 * scores.mean(axis=0)
    jump = 0.08 * np.abs(notes[:, None] - notes[None, :])
    total, back = scores[0].copy(), []
    for beat in range(1, beats):
        options = total[None, :] - jump
        back.append(options.argmax(axis=1))
        total = options.max(axis=1) + scores[beat]
    path = [int(total.argmax())]
    for step in reversed(back):
        path.append(int(step[path[-1]]))
    pitch = notes[path[::-1]].astype(float)
    # Spread by rank, so a part with a small range still uses the whole lane.
    used = np.unique(pitch)
    return np.searchsorted(used, pitch) / max(len(used) - 1, 1) * 0.76 + 0.12


def changes(lane):
    """The [start, end] spans in which a hand-written lane moves."""
    return [(a[0], b[0]) for a, b in zip(lane, lane[1:]) if a[1] != b[1]]


def gap_at(level, beat):
    return [gap for start, gap in level["gap_beats"] if start <= beat][-1]


def wheel_lane(path, busy, level, active):
    """Follow the lead, moving only when the deck's hand is free and rested."""
    position = round(float(path[0]), 3)
    points, taken = [[0, position]], list(busy)
    for beat in range(1, len(path)):
        start, target = beat - GLIDE, round(float(path[beat]), 3)
        gap = gap_at(level, beat)
        if not active(start) or not active(beat):
            continue
        if abs(target - position) < MIN_MOVE or any(start < e + gap and beat > s - gap for s, e in taken):
            continue
        points += [[start, position], [beat, target]]
        taken.append((start, beat))
        position = target
    return points, taken


def bumps(audio, beats, active, taken):
    """Strongest hits on the 8th-note grid, at moments when the deck's hand is free."""
    hop = 256
    frames = np.lib.stride_tricks.sliding_window_view(audio, 1024)[::hop] * np.hanning(1024)
    high = np.log1p(np.abs(np.fft.rfft(frames, axis=1))[:, 40:]).sum(axis=1)
    onset = np.maximum(0, np.diff(high, prepend=high[0]))
    strength = np.zeros(beats * 2)
    for i in range(1, beats * 2):
        at = (i * BEAT / 2 * RATE - 512) / hop
        strength[i] = onset[max(0, int(at) - 3): int(at) + 5].max()
    hits = []
    for i in np.argsort(-strength):
        beat = i / 2
        # A press only takes its own moment, so a change may start right on it.
        free = all(beat <= s or beat >= e + BUMP_REST for s, e in taken)
        if active(beat) and free and all(abs(beat - hit) >= BUMP_SPACING for hit in hits):
            hits.append(beat)
    return sorted(hits)


def hit_sound(target):
    """A short clap that the button adds on top of the mix."""
    rng = np.random.default_rng(7)
    t = np.arange(int(0.22 * 44100)) / 44100
    noise = np.convolve(np.diff(rng.standard_normal(len(t) + 1)), np.ones(3) / 3, "same")
    envelope = sum(np.where(t >= d, np.exp(-np.maximum(t - d, 0) * k), 0) for d, k in ((0, 260), (0.009, 260), (0.018, 24)))
    clap = noise * envelope
    clap *= 0.6 / np.abs(clap).max()
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", "44100", "-ac", "1", "-i", "-", str(target)],
                   input=clap.astype("<f4").tobytes(), check=True)


def main():
    source_dir = pathlib.Path(sys.argv[1])
    level = json.loads(LEVEL.read_text())
    beats = level["length_beats"]
    level["bumps"] = {}
    hit_sound(ROOT / "audio" / "hit.wav")
    for deck, (source, target, start) in SOURCES.items():
        out = ROOT / "audio" / target
        out.parent.mkdir(exist_ok=True)
        cut(source_dir / source, out, start, beats + TAIL_BEATS)
        audio = decode(out)
        lanes = level["lanes"]
        busy = changes(lanes["slider_" + deck]) + changes(lanes["tempo_" + deck])
        slider = np.array(lanes["slider_" + deck], float)

        def active(beat):
            return np.interp(beat, slider[:, 0], slider[:, 1]) > 0.1

        lanes["wheel_" + deck], taken = wheel_lane(lead_path(audio, beats), busy, level, active)
        level["bumps"][deck] = bumps(audio, beats, lambda beat: active(beat) and beat >= 4, taken)
    text = json.dumps(level, indent=2)
    # Keep each point on one line.
    text = re.sub(r"\[\s+(-?[\d.]+),\s+(-?[\d.]+)\s+\]", r"[\1, \2]", text)
    LEVEL.write_text(text + "\n")


if __name__ == "__main__":
    main()
