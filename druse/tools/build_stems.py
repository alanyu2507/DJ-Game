"""Splits a finished track into the four stems the crystals play: bass, drums, chords, air.

    python tools/build_stems.py SONG.flac MODEL_DIR OUT_DIR [start_seconds seconds]
    python tools/build_stems.py --vocals SONG.flac MODEL_DIR OUT_DIR   (for sung songs: "air" is the voice)

MODEL_DIR holds kuielab_a_drums.onnx and kuielab_a_bass.onnx (MIT licence, from
https://github.com/TRvlvr/model_repo/releases/tag/all_public_uvr_models).
Needs numpy, scipy, soundfile and onnxruntime.

The models only find the bass and the drums. Everything left over is divided by pitch
into chords (low) and air (high), so the four stems always add up to the original song.
With --vocals (needs kuielab_a_vocals.onnx too), air is the voice and chords is everything else.
"""
import sys
from pathlib import Path

import numpy as np
import onnxruntime
import soundfile
from scipy import signal

RATE = 44100
HOP = 1024
BASS_HZ = 150  # anything lower that is not a drum belongs to the bass
SPLIT_HZ = 1400  # chords below, air above
FFT_SIZE = {"drums": 4096, "bass": 16384, "vocals": 6144}


def extract(mix, model, size):
    """One stem out of a stereo mix (2, samples)."""
    session = onnxruntime.InferenceSession(str(model))
    _, _, bins, frames = session.get_inputs()[0].shape
    window = signal.windows.hann(size, sym=False)
    length, half = HOP * (frames - 1), size // 2
    step = length - size  # the outer half window on each side is unreliable
    padded = np.pad(mix, ((0, 0), (half, length + half)))
    out = np.zeros_like(padded)
    for start in range(0, mix.shape[1], step):
        piece = np.pad(padded[:, start:start + length], ((0, 0), (half, half)), "reflect")
        view = np.lib.stride_tricks.sliding_window_view(piece, size, axis=1)[:, ::HOP] * window
        spectrum = np.fft.rfft(view, axis=2).transpose(0, 2, 1)[:, :bins]
        spectrum[:, :3] = 0
        image = np.stack([part for channel in spectrum for part in (channel.real, channel.imag)])
        found = session.run(None, {session.get_inputs()[0].name: image[None].astype(np.float32)})[0][0]
        full = np.zeros((2, size // 2 + 1, frames), complex)
        full[:, :bins] = [found[0] + 1j * found[1], found[2] + 1j * found[3]]
        chunks = np.fft.irfft(full, size, axis=1) * window[None, :, None]
        wave, weight = np.zeros((2, piece.shape[1])), np.zeros(piece.shape[1])
        for i in range(frames):
            wave[:, i * HOP:i * HOP + size] += chunks[:, :, i]
            weight[i * HOP:i * HOP + size] += window ** 2
        wave = (wave / np.maximum(weight, 1e-6))[:, half:half + length]
        keep = slice(half, half + step)
        out[:, start + half:start + half + step] = wave[:, keep]
    return out[:, half:half + mix.shape[1]]


def split(mix, model_dir, sung=False):
    drums = extract(mix, model_dir / "kuielab_a_drums.onnx", FFT_SIZE["drums"])
    bass = extract(mix, model_dir / "kuielab_a_bass.onnx", FFT_SIZE["bass"])
    rest = mix - drums - bass
    if sung:
        voice = extract(mix, model_dir / "kuielab_a_vocals.onnx", FFT_SIZE["vocals"])
        rest = rest - voice
        low = below(rest, BASS_HZ, 8191)
        return {"bass": bass + low, "drums": drums, "chords": rest - low, "air": voice}
    low, middle = below(rest, BASS_HZ, 8191), below(rest, SPLIT_HZ, 1023)
    return {"bass": bass + low, "drums": drums, "chords": middle - low, "air": rest - middle}


def below(wave, hz, taps):
    return signal.fftconvolve(wave, signal.firwin(taps, hz, fs=RATE)[None], "same", axes=1)


def main():
    sung = "--vocals" in sys.argv
    args = [arg for arg in sys.argv[1:] if arg != "--vocals"]
    song, models, out = map(Path, args[:3])
    span = [float(value) for value in args[3:5]]
    start = round(span[0] * RATE) if span else 0
    count = round(span[1] * RATE) if span else -1
    mix, rate = soundfile.read(song, start=start, frames=count, always_2d=True)
    assert rate == RATE, "resample the song to 44.1 kHz first"
    out.mkdir(parents=True, exist_ok=True)
    for name, wave in split(mix.T, models, sung).items():
        soundfile.write(out / f"{name}.flac", wave.T.clip(-1, 1), RATE)


if __name__ == "__main__":
    main()
