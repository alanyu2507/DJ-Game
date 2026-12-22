"""Render the two original placeholder house loops used by the transition test.

Usage: python3 tools/make_placeholder_tracks.py   (needs numpy and ffmpeg)
Both are 124 BPM, A minor, 32 bars, and phrase-aligned.
"""
import pathlib
import subprocess

import numpy as np

RATE = 44100
BPM = 124
BEATS = 132  # one spare bar after the 128-beat mix
STEP = 60 / BPM / 4
OUT = pathlib.Path(__file__).resolve().parent.parent / "audio"
rng = np.random.default_rng(7)


def hz(midi):
    return 440 * 2 ** ((midi - 69) / 12)


def times(seconds):
    return np.arange(int(seconds * RATE)) / RATE


def saw(freq, t, cutoff):
    """Band-limited saw with a gentle roll-off above cutoff."""
    out = np.zeros_like(t)
    for n in range(1, int(min(9000, cutoff * 5) / freq) + 1):
        out += np.sin(2 * np.pi * freq * n * t) / n / (1 + (freq * n / cutoff) ** 2)
    return out


def kick():
    t = times(0.32)
    phase = 2 * np.pi * (48 * t + 110 / 28 * (1 - np.exp(-28 * t)))
    return np.sin(phase) * np.exp(-9 * t)


def noise(seconds, decay):
    t = times(seconds)
    return np.diff(rng.standard_normal(len(t) + 1)) * np.exp(-decay * t)


def bass(note, seconds, cutoff):
    t = times(seconds)
    return (saw(hz(note), t, cutoff) + 0.6 * np.sin(2 * np.pi * hz(note) * t)) * np.exp(-3 * t) * np.minimum(1, (seconds - t) * 80)


def chord(notes, seconds, cutoff, decay):
    t = times(seconds)
    voices = sum(saw(hz(n) * d, t, cutoff) for n in notes for d in (0.997, 1.003))
    return voices * np.exp(-decay * t) * np.minimum(1, t * 200) * np.minimum(1, (seconds - t) * 50)


def pluck(note):
    t = times(0.45)
    return np.sin(2 * np.pi * hz(note) * t + 2 * np.exp(-12 * t) * np.sin(4 * np.pi * hz(note) * t)) * np.exp(-8 * t)


def add(mix, sound, step, gain, delay=0.0):
    start = int((step * STEP + delay) * RATE)
    if start >= len(mix):
        return
    end = min(len(mix), start + len(sound))
    mix[start:end] += sound[: end - start] * gain


def track_a():
    """Warm and rolling: off-beat bass and minor-seventh stabs."""
    mix = np.zeros(int(BEATS * 4 * STEP * RATE))
    kick_sound = kick()
    stabs = [chord(c, 0.35, 1400, 7) for c in ((57, 60, 64, 67), (53, 57, 60, 64))]
    for step in range(BEATS * 4):
        bar, pos = divmod(step, 16)
        root = (33, 33, 29, 31)[bar // 2 % 4]
        if pos % 4 == 0:
            add(mix, kick_sound, step, 0.8)
        if pos % 4 == 2:
            add(mix, noise(0.12, 45), step, 0.09)
            add(mix, bass(root, 0.2, 350), step, 0.33)
        if pos in (7, 15):
            add(mix, bass(root + 12, 0.1, 350), step, 0.22)
        if pos in (4, 12):
            add(mix, noise(0.2, 22), step, 0.10)
        if pos in (3, 6, 11):
            for echo in range(3):
                add(mix, stabs[bar // 4 % 2], step, 0.06 * 0.45 ** echo, echo * 3 * STEP)
    return mix


def track_b():
    """Brighter and driving: syncopated bass, open hats and a lead hook."""
    mix = np.zeros(int(BEATS * 4 * STEP * RATE))
    kick_sound = kick()
    hook = {0: 76, 3: 72, 6: 74, 8: 69, 11: 72, 14: 67}
    for step in range(BEATS * 4):
        bar, pos = divmod(step, 16)
        root = (33, 36, 31, 33)[bar % 4]
        if pos % 4 == 0:
            add(mix, kick_sound, step, 0.8)
        if pos % 2 == 0:
            add(mix, noise(0.05, 90), step, 0.06)
        if pos % 4 == 2:
            add(mix, noise(0.22, 16), step, 0.07)
        if pos in (4, 12):
            add(mix, noise(0.18, 25), step, 0.13)
        if pos in (0, 3, 6, 10, 13):
            add(mix, bass(root, 0.16, 700), step, 0.30)
        if pos in hook:
            for echo in range(4):
                add(mix, pluck(hook[pos]), step, 0.17 * 0.5 ** echo, echo * 3 * STEP)
        if pos == 0:
            add(mix, chord((57, 64, 69), 1.8, 900, 1), step, 0.035)
    return mix


def main():
    OUT.mkdir(exist_ok=True)
    for name, render in (("track_a", track_a), ("track_b", track_b)):
        mix = np.tanh(render())
        mix *= 0.5 / np.abs(mix).max()  # headroom: two decks play at once
        subprocess.run(
            ["ffmpeg", "-loglevel", "error", "-y", "-f", "f32le", "-ar", str(RATE), "-ac", "1", "-i", "-",
             "-ac", "2", "-c:a", "libvorbis", "-q:a", "6", str(OUT / f"{name}.ogg")],
            input=mix.astype("<f4").tobytes(), check=True)


if __name__ == "__main__":
    main()
