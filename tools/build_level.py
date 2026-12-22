"""Cut the level's audio and derive its wheel paths and bumps from the music.

Usage: python3 tools/build_level.py SOURCE_DIR   (needs numpy and ffmpeg)

SOURCE_DIR holds the original FLAC files named in SOURCES (links are in
audio/LICENSES.md). Sliders and knobs in the level JSON are written by
hand and kept; only the wheel lanes and bumps are replaced.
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


def hold_during_knobs(path, knob_lanes):
    """Keep the wheel still while a knob on the same deck moves: that hand is busy."""
    path = path.copy()
    for lane in knob_lanes:
        for (start, before), (end, after) in zip(lane, lane[1:]):
            if before != after:
                first, last = max(0, int(start) - 1), min(len(path), int(np.ceil(end)) + 1)
                path[first:last] = path[first]
    return path


def wheel_lane(path):
    """Hold each beat's position, then glide to the next over half a beat."""
    points = [[0, round(float(path[0]), 3)]]
    for beat in range(1, len(path)):
        if abs(path[beat] - path[beat - 1]) > 0.01:
            points.append([beat - 0.5, round(float(path[beat - 1]), 3)])
            points.append([beat, round(float(path[beat]), 3)])
    return points


def bumps(audio, beats, active):
    """Strongest non-kick hits, on the 8th-note grid, at most one every 2 beats."""
    hop = 256
    frames = np.lib.stride_tricks.sliding_window_view(audio, 1024)[::hop] * np.hanning(1024)
    high = np.log1p(np.abs(np.fft.rfft(frames, axis=1))[:, 40:]).sum(axis=1)
    onset = np.maximum(0, np.diff(high, prepend=high[0]))
    strength = np.zeros(beats * 2)
    for i in range(1, beats * 2):
        at = (i * BEAT / 2 * RATE - 512) / hop
        strength[i] = onset[max(0, int(at) - 3): int(at) + 5].max()
    hits = []
    for start in range(0, beats, 4):
        order = sorted(range(start * 2, start * 2 + 8), key=lambda i: -strength[i])
        chosen = []
        for i in order:
            if active(i / 2) and all(abs(i - j) >= 4 for j in chosen):
                chosen.append(i)
            if len(chosen) == 2:
                break
        hits += [i / 2 for i in sorted(chosen)]
    return [hit for n, hit in enumerate(hits) if n == 0 or hit - hits[n - 1] >= 1.5]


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
        level["lanes"]["wheel_" + deck] = wheel_lane(hold_during_knobs(
            lead_path(audio, beats), [level["lanes"][knob + deck] for knob in ("bass_", "filter_")]))
        slider = np.array(level["lanes"]["slider_" + deck], float)
        level["bumps"][deck] = bumps(audio, beats, lambda b: np.interp(b, slider[:, 0], slider[:, 1]) > 0.3 and b >= 4)
    text = json.dumps(level, indent=2)
    # Keep each point on one line.
    text = re.sub(r"\[\s+(-?[\d.]+),\s+(-?[\d.]+)\s+\]", r"[\1, \2]", text)
    LEVEL.write_text(text + "\n")


if __name__ == "__main__":
    main()
