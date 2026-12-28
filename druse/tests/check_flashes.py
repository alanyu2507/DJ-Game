"""Looks for flashing that could trigger photosensitive seizures in a recording of a level.

    godot --path druse --write-movie out.avi --fixed-fps 30 -- --watch --pace=2 --level=NAME --size=320x180
    python tests/check_flashes.py out.avi [more.avi ...]

Follows the general flash limit of WCAG 2.3.1: no more than three flashes in any second
over a quarter of any 10 degree field of view, which is a third of the picture each way. A
flash is a rise and a fall in brightness of a tenth or more whose dark side is below 0.8.
Red flashes need red to be 80% of a color. A pixel counts wherever it flashes within the
second, even if its neighbors flash at other times, so this is stricter than the rule.
This is a screening tool, not a certified test. Needs numpy, scipy and ffmpeg.
"""
import subprocess
import sys

import numpy as np
from scipy.ndimage import uniform_filter

W, H, FPS = 160, 90, 30
STEP = 0.1
DARK = 0.8
FLASHES = 3
SHARE = 0.25


def frames(path):
    pipe = subprocess.Popen(["ffmpeg", "-v", "error", "-i", path, "-vf", f"fps={FPS},scale={W}:{H}:flags=area", "-f", "rawvideo",
                             "-pix_fmt", "rgb24", "-"], stdout=subprocess.PIPE)
    while len(raw := pipe.stdout.read(W * H * 3)) == W * H * 3:
        yield np.frombuffer(raw, np.uint8).reshape(H, W, 3)


def check(path):
    curve = np.linspace(0, 1, 256)
    curve = np.where(curve <= 0.04045, curve / 12.92, ((curve + 0.055) / 1.055) ** 2.4)
    low = high = way = None
    recent, worst, red = [], (0.0, 0.0), 0.0
    mean = []
    for n, frame in enumerate(frames(path)):
        light = curve[frame]
        lum = light @ np.array([0.2126, 0.7152, 0.0722])
        mean.append(lum.mean())
        red = max(red, np.mean((light[..., 0] > 0.8 * light.sum(axis=2)) & (light[..., 0] > 0.1)))
        if low is None:
            low, high, way = lum.copy(), lum.copy(), np.zeros((H, W), np.int8)
        rise = (lum - low >= STEP) & (low < DARK) & (way <= 0)
        fall = (high - lum >= STEP) & (lum < DARK) & (way >= 0)
        turned = rise | fall
        way[rise], way[fall] = 1, -1
        low = np.where(turned, lum, np.minimum(low, lum))
        high = np.where(turned, lum, np.maximum(high, lum))
        recent = (recent + [turned])[-FPS:]
        flashing = np.sum(recent, axis=0) > FLASHES * 2
        share = uniform_filter(flashing.astype(np.float32), (H // 3, W // 3), mode="constant").max()
        worst = max(worst, (float(share), n / FPS))
    mean = np.array(mean)
    ok = worst[0] < SHARE and red < 0.01
    jump = np.abs(mean[3:] - mean[:-3]).max()
    print(f"{path}: {'ok' if ok else 'TOO MUCH FLASHING'}; {n / FPS:.0f} s; most flashing part of a field {worst[0]:.1%} at {worst[1]:.1f} s "
          f"(limit {SHARE:.0%}); red {red:.1%}; largest change of the whole picture in 0.1 s {jump:.3f}")
    return ok


if __name__ == "__main__":
    sys.exit(0 if all([check(path) for path in sys.argv[1:]]) else 1)
