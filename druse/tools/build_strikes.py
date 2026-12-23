"""Synthesises the strike sounds: a struck crystal per deck, and a dull tap for a miss.

    python tools/build_strikes.py        (needs numpy and soundfile)
"""
from pathlib import Path

import numpy as np
import soundfile

OUT = Path(__file__).resolve().parent.parent / "play" / "sound"
RATE = 44100
E6, B6 = 1318.5, 1975.5  # in both songs' scales


def crystal(notes, seed):
    rng = np.random.default_rng(seed)
    t = np.arange(int(RATE * 1.1)) / RATE
    ring = sum(gain * np.sin(2 * np.pi * note * ratio * t + rng.uniform(0, 6)) * np.exp(-t * decay)
               for note in notes for ratio, gain, decay in ((1, 1.0, 5), (2.76, 0.45, 9), (5.4, 0.22, 16)))
    crack = np.diff(rng.standard_normal(len(t)), prepend=0) * np.exp(-t * 38)
    return finish((0.5 * ring + 0.8 * crack) * np.minimum(t / 0.0008, 1), 0.8)


def tap():
    rng = np.random.default_rng(9)
    t = np.arange(int(RATE * 0.12)) / RATE
    dull = np.convolve(rng.standard_normal(len(t)), np.ones(24) / 24, "same")
    return finish(dull * np.exp(-t * 60), 0.5)


def finish(wave, peak):
    return wave / np.abs(wave).max() * peak


soundfile.write(OUT / "strike_a.wav", crystal([E6, B6], 3), RATE, "PCM_16")
soundfile.write(OUT / "strike_b.wav", crystal([B6, 2 * E6], 4), RATE, "PCM_16")
soundfile.write(OUT / "strike_miss.wav", tap(), RATE, "PCM_16")
