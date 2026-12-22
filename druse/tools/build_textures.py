"""Makes the textures for the stage (studio light, glass shape) and the crystal world.

    python tools/build_textures.py [studio] [glass] [silk] [veil]
"""
import sys
from pathlib import Path

import numpy as np
import OpenEXR
from numba import njit, prange
from PIL import Image
from scipy import ndimage
from shapely import geometry as geo
from shapely import ops

ROOT = Path(__file__).resolve().parent.parent
STAGE = ROOT / "stage" / "textures"
CRYSTAL = ROOT / "worlds" / "crystal" / "textures"
SPAN = 1.06  # half width of the glass textures, in dial radii


def write_exr(path, image):
    header = {"compression": OpenEXR.ZIP_COMPRESSION, "type": OpenEXR.scanlineimage}
    OpenEXR.File(header, {"RGB": image.astype(np.float16)}).write(str(path))


def studio():
    """A photo studio: grey sweep, one large soft key above, strips at the sides."""
    w, h = 1024, 512
    u, v = np.meshgrid((np.arange(w) + 0.5) / w, (np.arange(h) + 0.5) / h)
    lon, lat = (u - 0.5) * 2 * np.pi, (0.5 - v) * np.pi  # lon 0 is straight ahead (-Z)
    d = np.stack([np.sin(lon) * np.cos(lat), np.sin(lat), -np.cos(lon) * np.cos(lat)], -1)
    up = d[..., 1:2] * 0.5 + 0.5
    image = (1 - up) * np.array([0.20, 0.19, 0.25]) + up * np.array([0.50, 0.50, 0.57])

    def box(center, right, half, power, color, soft=0.05):
        c = np.array(center, float)
        c /= np.linalg.norm(c)
        r = np.array(right, float)
        r -= c * (r @ c)
        r /= np.linalg.norm(r)
        t = np.cross(r, c)
        depth = d @ c
        x, y = (d @ r) / np.maximum(depth, 1e-3), (d @ t) / np.maximum(depth, 1e-3)
        edge = np.maximum(np.abs(x) - half[0], np.abs(y) - half[1])
        lit = np.where(depth > 0.01, np.clip(0.5 - edge / soft, 0, 1), 0)
        return (lit * power)[..., None] * np.array(color)

    image = image + box((-0.25, 1, 0.45), (1, 0, 0), (0.85, 0.42), 7.0, (1, 0.99, 1.0))
    image += box((-1, 0.25, 0.5), (0, 1, 0), (0.9, 0.16), 6.0, (0.93, 0.95, 1.0))
    image += box((1, 0.35, 0.1), (0, 1, 0), (0.9, 0.13), 5.0, (1.0, 0.95, 0.98))
    image += box((0.7, 0.8, -0.6), (1, 0, 0), (0.4, 0.12), 5.0, (1.0, 1.0, 1.0))
    image += box((0.4, -0.9, 0.5), (1, 0, 0), (0.5, 0.25), 0.8, (0.8, 0.7, 1.0), 0.3)
    write_exr(STAGE / "studio.exr", image)


def panes():
    """Outlines of the glass panes, in dial radii with y up."""
    disc = geo.Point(0, 0).buffer(1.0, 256)
    upper = geo.LineString([(-1.2, 1.18), (-0.57, 0.573), (-0.217, 0.573), (0.014, 0.81), (1.4, 0.81)])
    left = geo.LineString([(-0.57, 0.573), (-0.316, 0.35), (-0.316, 0.054), (-0.407, -0.045), (-0.407, -1.3)])
    lower = geo.LineString([(-0.407, -0.29), (-0.27, -0.29), (-0.217, -0.345), (-0.018, -0.345), (0.036, -0.29), (1.3, -0.29)])
    cuts = ops.unary_union([line.buffer(0.009, join_style=2, cap_style=2) for line in (upper, left, lower)])
    bite = geo.Polygon([(-1.2, 0.62), (-0.82, 0.60), (-0.795, 0.47), (-0.90, 0.24), (-1.2, 0.20)])
    lens = geo.Point(0.47, 0.485).buffer(0.223, 128)
    pieces = [p for p in disc.difference(cuts).difference(bite).geoms if p.area > 0.01]

    def round_corners(shape, r):
        return shape.buffer(-r).buffer(2 * r).buffer(-r)

    out = [round_corners(p.difference(lens), 0.014) for p in pieces]
    # top band, left pane, main pane, title pane
    out.sort(key=lambda p: (p.centroid.y < 0.6, p.centroid.x > -0.4, p.centroid.y < -0.3))
    return out, geo.Point(0.47, 0.485).buffer(0.207, 128)


@njit(parallel=True)
def nearest(points, segments, owner):
    dist, who = np.empty(len(points), np.float32), np.empty(len(points), np.int32)
    for i in prange(len(points)):
        px, py = points[i]
        best, b = 1e9, 0
        for s in range(len(segments)):
            ax, ay, bx, by = segments[s]
            dx, dy = bx - ax, by - ay
            t = min(max(((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy + 1e-12), 0.0), 1.0)
            ex, ey = px - ax - t * dx, py - ay - t * dy
            q = ex * ex + ey * ey
            if q < best:
                best, b = q, owner[s]
        dist[i], who[i] = np.sqrt(best), b
    return dist, who


def glass():
    """R = distance to the pane edge (positive in the glass), G = pane number / 8.

    Panes are 0 top band, 1 left, 2 main, 3 title, 4 the clear lens.
    """
    from shapely import contains_xy

    size = 2048
    axis = ((np.arange(size) + 0.5) / size * 2 - 1) * SPAN
    x, y = np.meshgrid(axis, -axis)
    shapes, lens = panes()
    shapes.append(lens)
    segments, owner = [], []
    inside = np.zeros((size, size), bool)
    for i, shape in enumerate(shapes):
        for ring in [shape.exterior, *shape.interiors]:
            c = np.array(ring.coords)
            segments.append(np.hstack([c[:-1], c[1:]]))
            owner += [i] * (len(c) - 1)
        inside |= contains_xy(shape, x, y)
    points = np.stack([x.ravel(), y.ravel()], 1)
    dist, who = nearest(points, np.vstack(segments), np.array(owner))
    dist = np.where(inside, dist.reshape(size, size), -dist.reshape(size, size))
    image = np.stack([dist, who.reshape(size, size) / 8.0, np.zeros_like(dist)], -1)
    write_exr(STAGE / "glass_shape.exr", image)
    print("panes", len(shapes))


def tiling_noise(shape, sigma, seed):
    n = ndimage.gaussian_filter(np.random.default_rng(seed).normal(size=shape), sigma, mode="wrap")
    return n / n.std()


def silk():
    """Tiling skin detail: RG = normal, B = fibre brightness, A = fine crumple."""
    n = 1024
    yy, xx = np.mgrid[0:n, 0:n].astype(float)
    bend = tiling_noise((n, n), 90, 1) * 30 + tiling_noise((n, n), 34, 2) * 4
    fibres = np.zeros((n, n))
    for i, (across, along, gain) in enumerate([(0.7, 60, 1.0), (1.3, 90, 1.0), (3, 130, 0.7), (9, 170, 0.6)]):
        fibres += gain * tiling_noise((n, n), (across, along), 10 + i)
    fibres = ndimage.map_coordinates(fibres, [yy + bend, xx + bend * 0.6], order=1, mode="grid-wrap")
    fibres /= fibres.std()
    # fibres lie in bundles: bright combed locks with calm mineral between them
    lock = np.clip(0.55 + 0.45 * tiling_noise((n, n), (16, 70), 20), 0.12, 1.6)
    fibres = fibres * ndimage.map_coordinates(lock, [yy + bend, xx + bend * 0.6], order=1, mode="grid-wrap")
    fibres /= fibres.std()
    crumple = np.zeros((n, n))
    for i, s in enumerate((28, 13, 6, 3)):
        crumple += s**0.8 * (1 - np.abs(tiling_noise((n, n), s, 30 + i)))
    crumple = (crumple - crumple.mean()) / crumple.std()
    scratches = np.maximum(tiling_noise((n, n), (0.8, 40), 50) - 2.3, 0)
    height = fibres * 1.0 + crumple * 0.9 - scratches * 3
    gx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * 0.35
    gy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * 0.35
    length = np.sqrt(gx**2 + gy**2 + 1)
    image = np.stack([0.5 - gx / length / 2, 0.5 - gy / length / 2, 0.5 + fibres / 6, 0.5 + crumple / 6], -1)
    Image.fromarray((np.clip(image, 0, 1) * 255).astype("u1"), "RGBA").save(CRYSTAL / "silk.png")


def veil():
    """Tiling 128^3 volume seen inside the crystal, as 16 x 8 slices: R = cloud, G = fractures."""
    n = 128
    cloud = sum(g * tiling_noise((n, n, n), s, i) for i, (s, g) in enumerate([(12, 1.0), (6, 0.6), (3, 0.35), (1.4, 0.2)]))
    sheet = np.exp(-np.abs(tiling_noise((n, n, n), (7, 11, 5), 70)) * 14)
    sheet *= np.clip(tiling_noise((n, n, n), 9, 71) * 0.8 + 0.3, 0, 1) * np.clip(0.7 + 0.4 * tiling_noise((n, n, n), 1.5, 72), 0, 1.4)
    cloud = np.clip(0.5 + cloud / cloud.std() / 6, 0, 1)
    volume = (np.stack([cloud, np.clip(sheet, 0, 1), cloud * 0], -1) * 255).astype("u1")
    rows = [np.concatenate(volume[r * 16 : r * 16 + 16], 1) for r in range(8)]
    Image.fromarray(np.concatenate(rows, 0), "RGB").save(CRYSTAL / "veil.png")


if __name__ == "__main__":
    for folder in (STAGE, CRYSTAL):
        folder.mkdir(parents=True, exist_ok=True)
    for name in sys.argv[1:] or ["studio", "glass", "silk", "veil"]:
        globals()[name]()
