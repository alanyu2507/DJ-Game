"""Grows the mineral meshes. Each rock is a cluster of bulging, faceted lobes.

    python tools/build_rocks.py [name ...]

Writes worlds/crystal/rocks/<name>.glb. Lighting data that would be expensive in real
time is measured here and stored per vertex:
    COLOR = ambient occlusion, thickness, crease, foil (crumpled skin) mask
    UV    = random number of the lobe, curvature
"""
import json
import struct
import sys
from pathlib import Path

import fast_simplification
import numpy as np
from numba import njit, prange
from scipy import ndimage
from skimage import measure

OUT = Path(__file__).resolve().parent.parent / "worlds" / "crystal" / "rocks"
GRID = 200
EXTENT = 1.35
TRIANGLES = 130_000

# name: (seed, lobes, elongation)
ROCKS = {
    "geode": (14, 6, (1.3, 0.8, 0.8)),
    "slab": (29, 5, (0.8, 1.1, 0.7)),
    "twin": (35, 6, (1.2, 0.8, 0.8)),
    "spire": (44, 6, (0.7, 1.3, 0.7)),
    "knuckle": (57, 7, (1.15, 0.85, 0.8)),
}


@njit(inline="always")
def _hash(x, y, z, s):
    h = (x * 374761393 + y * 668265263 + z * 1274126177 + s * 974634777) & 0xFFFFFFFF
    h = ((h ^ (h >> 13)) * 1103515245) & 0xFFFFFFFF
    h = ((h ^ (h >> 15)) * 668265263) & 0xFFFFFFFF
    return ((h ^ (h >> 16)) & 0xFFFFFF) / 0xFFFFFF * 2.0 - 1.0


@njit(inline="always")
def _fade(t):
    return t * t * t * (t * (t * 6 - 15) + 10)


@njit
def noise(x, y, z, s):
    xi, yi, zi = int(np.floor(x)), int(np.floor(y)), int(np.floor(z))
    u, v, w = _fade(x - xi), _fade(y - yi), _fade(z - zi)
    r = 0.0
    for k in range(2):
        for j in range(2):
            for i in range(2):
                weight = (u if i else 1 - u) * (v if j else 1 - v) * (w if k else 1 - w)
                r += weight * _hash(xi + i, yi + j, zi + k, s)
    return r


@njit
def fbm(x, y, z, s, octaves):
    r, a = 0.0, 0.5
    for o in range(octaves):
        r += a * noise(x, y, z, s + o)
        x, y, z, a = x * 2.03 + 3.1, y * 2.03 + 1.7, z * 2.03 + 5.3, a * 0.5
    return r


@njit
def lobes_at(p, centers, radii, normals, offsets):
    """Distance to the nearest and second nearest lobe, and which one is nearest."""
    d1, d2, which = 1e9, 1e9, 0
    for i in range(len(radii)):
        qx, qy, qz = p[0] - centers[i, 0], p[1] - centers[i, 1], p[2] - centers[i, 2]
        r = radii[i]
        k = 0.050 * r
        big = 4.5 * r  # faces are pieces of large spheres, so they bulge
        top = -1e9
        acc = 0.0
        for pass_ in range(2):
            for f in range(normals.shape[1]):
                c = big - offsets[i, f] * r
                dx = qx + normals[i, f, 0] * c
                dy = qy + normals[i, f, 1] * c
                dz = qz + normals[i, f, 2] * c
                d = np.sqrt(dx * dx + dy * dy + dz * dz) - big
                if pass_ == 0:
                    top = max(top, d)
                else:
                    acc += np.exp((d - top) / k)
        d = top + k * np.log(acc)
        if d < d1:
            d1, d2, which = d, d1, i
        elif d < d2:
            d2 = d
    return d1, d2, which


@njit
def surface(p, shape, seed, axes, detail):
    """Signed distance with creases, crumpled skin and silk fibres."""
    centers, radii, normals, offsets = shape
    x, y, z = p
    wx = fbm(x * 2.1, y * 2.1, z * 2.1, seed + 100, 3)
    wy = fbm(x * 2.1 + 9, y * 2.1, z * 2.1, seed + 110, 3)
    wz = fbm(x * 2.1, y * 2.1 + 9, z * 2.1, seed + 120, 3)
    q = np.array([x + wx * 0.06, y + wy * 0.06, z + wz * 0.06])
    d1, d2, which = lobes_at(q, centers, radii, normals, offsets)
    if abs(d1) > 0.12:
        return d1, 0.0, 0.0, which
    crease = np.exp(-(d2 - d1) / 0.013)
    worn = min(max(0.5 + 1.3 * fbm(x * 5, y * 5, z * 5, seed + 21, 2), 0.05), 1.0)  # seams open and close
    # lobes grow into each other; only a fine seam is left between them
    blend = max(0.09 - (d2 - d1), 0.0) / 0.09
    d = d1 - blend * blend * 0.0225 + crease * worn * 0.018
    crease = np.exp(-(d2 - d1) / 0.045) * worn
    # broad dents
    d += 0.045 * fbm(x * 2.6, y * 2.6, z * 2.6, seed + 7, 4)
    # crumpled skin: sharp ridges, only in patches
    patch = fbm(x * 1.7, y * 1.7, z * 1.7, seed + 40, 2) - 0.04
    foil = min(max(patch * 4.0, 0.0), 1.0)
    fx, fy, fz = x * 6 + wy * 5, y * 6 + wz * 5, z * 6 + wx * 5
    ridge = 0.0
    amp = 1.0
    for o in range(3 + detail):
        ridge += amp * (1.0 - abs(noise(fx, fy, fz, seed + 60 + o)) * 2.0)
        fx, fy, fz, amp = fx * 2.1, fy * 2.1, fz * 2.1, amp * 0.52
    d -= (0.0006 + 0.0055 * foil) * ridge
    # silk: noise pulled long along the lobe's own axis, bent by the warp
    a = axes[which]
    along = q[0] * a[0] + q[1] * a[1] + q[2] * a[2]
    sx = (q[0] - a[0] * along * 0.93) * 24 + wx * 7
    sy = (q[1] - a[1] * along * 0.93) * 24 + wy * 7
    sz = (q[2] - a[2] * along * 0.93) * 24 + wz * 7
    d -= 0.0012 * fbm(sx, sy, sz, seed + 80, 2 + detail)
    return d, crease, foil, which


@njit(parallel=True)
def fill(axis, shape, seed, axes):
    n = len(axis)
    out = np.empty((n, n, n), np.float32)
    for i in prange(n):
        for j in range(n):
            for k in range(n):
                out[i, j, k] = surface(np.array([axis[i], axis[j], axis[k]]), shape, seed, axes, 0)[0]
    return out


@njit(parallel=True)
def shade(verts, shape, seed, axes, field, lo, step, dirs):
    n = len(verts)
    normals = np.empty((n, 3), np.float32)
    extra = np.empty((n, 6), np.float32)
    size = field.shape[0]
    e = 0.0035
    for i in prange(n):
        p = verts[i].astype(np.float64)
        g = np.empty(3)
        for a in range(3):
            hi, low = p.copy(), p.copy()
            hi[a] += e
            low[a] -= e
            g[a] = surface(hi, shape, seed, axes, 1)[0] - surface(low, shape, seed, axes, 1)[0]
        g /= np.sqrt((g * g).sum()) + 1e-9
        normals[i] = g
        _, crease, foil, which = surface(p, shape, seed, axes, 0)
        open_, total, thick = 0.0, 0.0, 0.0
        for d in range(len(dirs)):
            v = dirs[d]
            c = v[0] * g[0] + v[1] * g[1] + v[2] * g[2]
            sign = 1.0 if c > 0 else -1.0
            c = abs(c)
            if c < 0.08:
                continue
            clear, depth, t = 1.0, 0.0, 0.03
            while t < 0.9:
                ix = int((p[0] + sign * v[0] * t - lo) / step)
                iy = int((p[1] + sign * v[1] * t - lo) / step)
                iz = int((p[2] + sign * v[2] * t - lo) / step)
                if ix < 0 or iy < 0 or iz < 0 or ix >= size or iy >= size or iz >= size:
                    break
                inside = field[ix, iy, iz] < 0
                if inside:
                    clear = min(clear, t / 0.9)
                t += 0.03
            t = 0.03
            while t < 1.2:
                ix = int((p[0] - sign * v[0] * t - lo) / step)
                iy = int((p[1] - sign * v[1] * t - lo) / step)
                iz = int((p[2] - sign * v[2] * t - lo) / step)
                if ix < 0 or iy < 0 or iz < 0 or ix >= size or iy >= size or iz >= size or field[ix, iy, iz] > 0:
                    break
                depth = t
                t += 0.04
            open_ += clear * c
            thick += depth * c
            total += c
        extra[i, 0] = open_ / total
        extra[i, 1] = min(thick / total / 0.7, 1.0)
        extra[i, 2] = crease
        extra[i, 3] = foil
        extra[i, 4] = (which * 0.618034) % 1.0
    return normals, extra


def grow(name):
    seed, count, stretch = ROCKS[name]
    rng = np.random.default_rng(seed)
    centers, radii = [np.zeros(3)], [0.60]
    for _ in range(count - 1):
        v = rng.normal(size=3)
        v /= np.linalg.norm(v)
        centers.append(v * rng.uniform(0.42, 0.74) * np.array(stretch))
        radii.append(rng.uniform(0.34, 0.60))
    faces = 9
    normals = rng.normal(size=(count, faces, 3))
    for i in range(count):  # push the face directions apart
        for _ in range(12):
            diff = normals[i][:, None] - normals[i][None]
            normals[i] += 0.12 * (diff / (np.linalg.norm(diff, axis=2, keepdims=True) ** 3 + 0.05)).sum(1)
            normals[i] /= np.linalg.norm(normals[i], axis=1, keepdims=True)
    shape = (np.array(centers), np.array(radii), normals, rng.uniform(0.56, 1.0, (count, faces)))
    axes = rng.normal(size=(count, 3))
    axes /= np.linalg.norm(axes, axis=1, keepdims=True)

    axis = np.linspace(-EXTENT, EXTENT, GRID)
    step = axis[1] - axis[0]
    field = fill(axis, shape, seed, axes)
    solid, n = ndimage.label(field < 0)
    if n > 1:  # drop loose crumbs
        keep = np.argmax(np.bincount(solid.ravel())[1:]) + 1
        field[(solid != keep) & (field < 0)] = 0.01
    verts, tris, _, _ = measure.marching_cubes(field, 0.0, spacing=(step,) * 3)
    verts = (verts - EXTENT).astype(np.float32)
    ratio = 1 - TRIANGLES / len(tris)
    if ratio > 0:
        verts, tris = fast_simplification.simplify(verts, tris.astype(np.int32), ratio)

    k = np.arange(48) + 0.5
    z = 1 - 2 * k / 48
    a = np.pi * (1 + 5**0.5) * k
    dirs = np.stack([np.cos(a) * np.sqrt(1 - z * z), np.sin(a) * np.sqrt(1 - z * z), z], 1)
    norm, extra = shade(verts, shape, seed, axes, field, -EXTENT, step, dirs)
    # curvature: how far a vertex stands out from a blurred copy of the rock
    soft = ndimage.gaussian_filter(np.clip(field, -0.15, 0.15), 3)
    curve = ndimage.map_coordinates(soft, ((verts + EXTENT) / step).T, order=1)
    extra[:, 5] = np.clip(0.5 + curve * 14, 0, 1)

    face = np.cross(verts[tris[:, 1]] - verts[tris[:, 0]], verts[tris[:, 2]] - verts[tris[:, 0]])
    if (face * norm[tris[:, 0]]).sum() < 0:
        tris = tris[:, ::-1]
    write_glb(OUT / f"{name}.glb", name, verts, norm, extra, tris)
    print(name, len(verts), "vertices", len(tris), "triangles")


def write_glb(path, name, verts, normals, extra, tris):
    parts = [
        (verts.astype("<f4"), 5126, "VEC3", 34962, {}),
        (normals.astype("<f4"), 5126, "VEC3", 34962, {}),
        ((np.clip(extra[:, :4], 0, 1) * 255).round().astype("u1"), 5121, "VEC4", 34962, {"normalized": True}),
        (extra[:, 4:6].astype("<f4"), 5126, "VEC2", 34962, {}),
        (tris.astype("<u4").reshape(-1), 5125, "SCALAR", 34963, {}),
    ]
    blob, views, accessors = b"", [], []
    for data, kind, shape, target, more in parts:
        raw = np.ascontiguousarray(data).tobytes()
        views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": len(raw), "target": target})
        accessors.append({"bufferView": len(views) - 1, "componentType": kind, "count": len(data), "type": shape, **more})
        blob += raw + b"\0" * (-len(raw) % 4)
    accessors[0]["min"], accessors[0]["max"] = verts.min(0).tolist(), verts.max(0).tolist()
    doc = {
        "asset": {"version": "2.0"},
        "scene": 0,
        "scenes": [{"nodes": [0]}],
        "nodes": [{"mesh": 0, "name": name}],
        "meshes": [{"name": name, "primitives": [{
            "attributes": {"POSITION": 0, "NORMAL": 1, "COLOR_0": 2, "TEXCOORD_0": 3}, "indices": 4}]}],
        "accessors": accessors,
        "bufferViews": views,
        "buffers": [{"byteLength": len(blob)}],
    }
    head = json.dumps(doc).encode()
    head += b" " * (-len(head) % 4)
    with open(path, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, 28 + len(head) + len(blob)))
        f.write(struct.pack("<II", len(head), 0x4E4F534A) + head)
        f.write(struct.pack("<II", len(blob), 0x004E4942) + blob)


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    for rock in sys.argv[1:] or ROCKS:
        grow(rock)
