"""Synthesises the sounds of the player's hits.

    python tools/build_hits.py        (needs numpy, scipy and soundfile)

A hit is a short stroke with three parts: a click, a snap of noise and a low punch, with a
splinter of glass on top. Nothing in it rings or has a clear pitch, so it sits on any song
like one more drum. The left hand is a little lower than the right.
"""
from pathlib import Path

import numpy as np
import soundfile
from scipy import signal

OUT = Path(__file__).resolve().parent.parent / "play" / "sound"
RATE = 44100


def noise(rng, seconds, low, high):
    count = int(RATE * seconds)
    band = signal.butter(2, [low, high], "band", fs=RATE, output="sos")
    wave = signal.sosfilt(band, rng.standard_normal(count + 2000))[2000:]
    return wave / np.abs(wave).max()


def punch(t, high, low, fall):
    """A drum-like thump: a sine that drops quickly from high to low."""
    pitch = low + (high - low) * np.exp(-t * 55)
    return np.sin(2 * np.pi * np.cumsum(pitch) / RATE) * np.exp(-t * fall)


def hit(seed, tone, glass=1.0):
    rng = np.random.default_rng(seed)
    seconds = 0.22
    t = np.arange(int(RATE * seconds)) / RATE
    click = noise(rng, seconds, 3000, 14000) * np.exp(-t * 900)
    snap = noise(rng, seconds, 1100 * tone, 6500 * tone) * (np.exp(-t * 62) + 0.5 * np.exp(-np.abs(t - 0.011) * 500))
    splinter = sum(np.sin(2 * np.pi * f * tone * rng.uniform(0.98, 1.02) * t + rng.uniform(0, 6)) * np.exp(-t * d)
                   for f, d in ((3170, 70), (4730, 85), (6910, 110), (8840, 130)))
    wave = 0.7 * click + 0.75 * snap + 0.13 * glass * splinter + 0.8 * punch(t, 260 * tone, 88 * tone, 26)
    return finish(np.tanh(wave * 1.5), 0.89)


def arrive(seed):
    """A move that lands on its beat: a soft swish that ends in a small tick."""
    rng = np.random.default_rng(seed)
    t = np.arange(int(RATE * 0.12)) / RATE
    tick = noise(rng, 0.12, 4000, 12000) * np.exp(-t * 160)
    knock = np.sin(2 * np.pi * 540 * t) * np.exp(-t * 75)
    return finish(tick + 0.45 * knock, 0.7)


def miss(seed):
    t = np.arange(int(RATE * 0.12)) / RATE
    return finish(noise(np.random.default_rng(seed), 0.12, 120, 500) * np.exp(-t * 55), 0.5)


def finish(wave, peak):
    wave = wave * np.minimum(np.arange(len(wave)) / 12, 1) * np.minimum(np.arange(len(wave))[::-1] / 600, 1)
    return wave / np.abs(wave).max() * peak


def main():
    for i in range(3):
        soundfile.write(OUT / f"hit_left_{i + 1}.wav", hit(20 + i, 0.88), RATE, "PCM_16")
        soundfile.write(OUT / f"hit_right_{i + 1}.wav", hit(30 + i, 1.12), RATE, "PCM_16")
    soundfile.write(OUT / "hit_soft.wav", hit(40, 0.8, 0.0) * 0.8, RATE, "PCM_16")
    soundfile.write(OUT / "arrive.wav", arrive(50), RATE, "PCM_16")
    soundfile.write(OUT / "miss.wav", miss(9), RATE, "PCM_16")


if __name__ == "__main__":
    main()
