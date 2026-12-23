"""Cuts a level's stems and measures its music, so the chart can follow the real songs.

    python tools/build_level.py play/levels/NAME.json STEMS_A STEMS_B

STEMS_A and STEMS_B are the folders written by build_stems.py for the two songs. The chart
(moves, strikes) is written by hand in NAME.json. Its "source" entries say where in each
song bar 0 of the level lies. This script writes:

    play/levels/audio/NAME_a_bass.ogg ...   the eight stems, cut and aligned
    play/levels/NAME.music.json             how loud each stem is, and on which beats it hits

Needs numpy, soundfile and ffmpeg.
"""
import json
import subprocess
import sys
from pathlib import Path

import numpy as np
import soundfile

ROOT = Path(__file__).resolve().parent.parent
STEMS = ["bass", "drums", "chords", "air"]
RATE = 44100
LEVEL_RATE = 8  # loudness samples per beat
HIT_GRID = 2  # possible hits per beat
HIT_SHARE = 0.45  # of a stem's strong hits
SILENT_DB = -55
TAIL_BEATS = 4
KICK_HZ = 150  # drum hits are counted by the kick, so falling lines land on it


def cut(path, start, count):
    """A stretch of a stem, silent where the song has not begun or is over."""
    info = soundfile.info(path)
    first, last = max(start, 0), min(start + count, info.frames)
    out = np.zeros((count, 2), np.float32)
    if last > first:
        out[first - start:last - start] = soundfile.read(path, start=first, stop=last, dtype="float32", always_2d=True)[0]
    fade = np.linspace(0, 1, RATE // 100, dtype=np.float32)[:, None]
    out[:len(fade)] *= fade
    out[-len(fade):] *= fade[::-1]
    return out


def loudness(mono, step, count):
    """Peak-following level per time step in 0..99, where 90 is this stem at its loud parts."""
    rms = np.array([np.sqrt(np.mean(mono[int(i * step):int((i + 1) * step)] ** 2) + 1e-12) for i in range(count)])
    loud = np.percentile(rms[rms > 10 ** (SILENT_DB / 20)], 92) if (rms > 10 ** (SILENT_DB / 20)).any() else 1
    return (np.clip(rms / loud * 0.9, 0, 1) ** 0.8 * 99).round().astype(int)


def hits(mono, beat, count, low_only):
    """Grid positions (in beats) where the stem strikes something."""
    hop, size = 256, 2048 if low_only else 1024
    frames = np.lib.stride_tricks.sliding_window_view(np.pad(mono, (size // 2, size)), size)[::hop] * np.hanning(size).astype(np.float32)
    bins = np.abs(np.fft.rfft(frames, axis=1))
    if low_only:
        bins = bins[:, 1:int(KICK_HZ * size / RATE) + 1]
    power = np.log1p(bins * 4)
    onset = np.maximum(0, np.diff(power, axis=0, prepend=power[:1])).sum(axis=1)
    onset = np.convolve(onset, np.ones(3), "same")
    strength = []
    for i in range(count):
        middle = int(i * beat / HIT_GRID / hop)
        near = onset[max(middle - 8, 0):middle + 9]
        strength.append(near.max() if len(near) else 0)
    strength = np.array(strength)
    level = np.array([np.sqrt(np.mean(mono[int(i * beat / HIT_GRID):int((i + 1) * beat / HIT_GRID)] ** 2) + 1e-12) for i in range(count)])
    alive = level > 10 ** (SILENT_DB / 20)
    if not alive.any():
        return []
    limit = np.percentile(strength[alive], 90) * HIT_SHARE
    return [i / HIT_GRID for i in np.flatnonzero(alive & (strength > limit))]


def main():
    path = Path(sys.argv[1]).resolve()
    chart = json.loads(path.read_text())
    beat = 60 / chart["bpm"] * RATE
    lead, length = chart["lead_in"], chart["bars"] * 4
    count = round((lead + length + TAIL_BEATS) * beat)
    audio = path.parent / "audio"
    audio.mkdir(exist_ok=True)
    music = {"level_rate": LEVEL_RATE, "levels": [], "hits": []}
    for deck, folder in zip(chart["decks"], sys.argv[2:4]):
        source = deck["source"]
        start = round(source["first_beat"] * RATE + (source["bar"] * 4 - lead) * beat)
        levels, struck = {}, {}
        for stem in STEMS:
            wave = cut(Path(folder) / f"{stem}.flac", start, count) * 10 ** (source["gain_db"] / 20)
            target = ROOT / deck["stems"][stem].removeprefix("res://")
            subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(RATE), "-ac", "2", "-i", "-",
                            "-c:a", "libvorbis", "-q:a", "5", str(target)], input=wave.tobytes(), check=True)
            mono = wave.mean(axis=1)
            levels[stem] = loudness(mono, beat / LEVEL_RATE, int((lead + length + 1) * LEVEL_RATE)).tolist()
            found = hits(mono, beat, (lead + length) * HIT_GRID, stem == "drums")
            struck[stem] = [at - lead for at in found if at >= lead]
        music["levels"].append(levels)
        music["hits"].append(struck)
    rows = json.dumps(music, separators=(",", ":")).replace('"levels":', '\n"levels":').replace('"hits":', '\n"hits":').replace("],", "],\n")
    path.with_suffix(".music.json").write_text(rows + "\n")


if __name__ == "__main__":
    main()
