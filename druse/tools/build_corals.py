"""Grows the coral colonies: branching skeletons that split and avoid each other, dressed in
knobbly flesh.

    python tools/build_corals.py [name ...]

Writes worlds/coral/colonies/<name>.glb. A colony stands on the origin and grows along +y,
about 1 high. What the shader needs to make it grow is stored per vertex:
    COLOR = ambient occlusion, how close to a branch tip, pits between the polyps, random number of the branch
    UV    = x and y of the way from the vertex to the middle of its branch
    UV2   = z of the same, and when the branch reaches this place (0 root .. 1 last tip)
"""
import sys
from pathlib import Path

import fast_simplification
import numpy as np
from numba import njit, prange
from scipy import ndimage, spatial
from skimage import measure

from build_rocks import fbm, noise
from write_glb import write_glb

OUT = Path(__file__).resolve().parent.parent / "worlds" / "coral" / "colonies"
STEP = 0.0095  # size of a grid cell
TRIANGLES = 90_000

# stems: branches leaving the root; split: chance per step; angle: how far twins part (radians);
# room: distance branches keep; thick: radius at the root and at the tips; knob: swelling of the tips;
# buds, bud: how many short side buds per step, and their length;
# lift: pull upwards; wander: how crooked; bumps: height and frequency of the polyps
COLONIES = {
    "boulder": dict(seed=3, stems=12, split=0.20, angle=0.75, room=0.115, thick=(0.085, 0.050), knob=0.026, lift=0.02,
                    wander=0.16, reach=0.80, spread=1.25, buds=0.45, bud=0.13, bumps=(0.0070, 34)),
    "cluster": dict(seed=8, stems=15, split=0.26, angle=0.85, room=0.088, thick=(0.056, 0.026), knob=0.013, lift=0.03,
                    wander=0.22, reach=0.92, spread=1.2, buds=1.1, bud=0.085, bumps=(0.0060, 46)),
    "antler": dict(seed=21, stems=13, split=0.20, angle=0.80, room=0.095, thick=(0.054, 0.020), knob=0.004, lift=0.07,
                   wander=0.17, reach=1.12, spread=1.05, buds=0.55, bud=0.065, bumps=(0.0055, 52)),
    "plume": dict(seed=34, stems=16, split=0.24, angle=0.62, room=0.066, thick=(0.036, 0.013), knob=0.005, lift=0.05,
                  wander=0.15, reach=1.12, spread=1.15, buds=0.35, bud=0.045, bumps=(0.0035, 60)),
}
STRIDE = 0.035


def skeleton(c):
    """Segments as rows of [ax ay az bx by bz length_at_a length_at_b branch], and which points are tips."""
    rng = np.random.default_rng(c["seed"])
    tips, points, owners = [], [np.zeros(3)], [-1]
    for i in range(c["stems"]):  # first directions spread over a cap around +y
        lean = c["spread"] * np.sqrt((i + 0.5) / c["stems"])
        turn = i * 2.39996 + rng.uniform(-0.3, 0.3)
        way = np.array([np.sin(lean) * np.cos(turn), np.cos(lean), np.sin(lean) * np.sin(turn)])
        tips.append([np.zeros(3), way, 0.0, i, 0])
    segments, ended, branch = [], [], c["stems"]
    while tips:
        following = []
        for at, way, far, mine, age in tips:
            way = way + rng.normal(size=3) * c["wander"] + np.array([0, c["lift"], 0])
            way /= np.linalg.norm(way)
            to = at + way * STRIDE
            limit = c["reach"] * (0.80 + 0.20 * np.cos(np.arctan2(np.hypot(to[0], to[2]), to[1] + 0.25)))
            others = np.array([p for p, o in zip(points, owners) if o != mine])
            gap, before = (np.min(np.linalg.norm(others - spot, axis=1)) for spot in (to, at)) if len(others) else (9.0, 0.0)
            crowded = age > 1 and gap < c["room"] and gap < before  # twins start close; only closing in counts
            if np.linalg.norm(to) > limit or to[1] < -0.12 or crowded:
                if age > 1:
                    ended.append(at)
                continue
            segments.append([*at, *to, far, far + STRIDE, mine])
            points.append(to)
            owners.append(mine)
            if age > 3 and rng.random() < c["split"]:
                side = np.cross(way, rng.normal(size=3))
                side /= np.linalg.norm(side)
                half = c["angle"] * rng.uniform(0.35, 0.65)
                for sign in (-1, 1):
                    split = way * np.cos(half) + side * np.sin(half) * sign
                    following.append([to, split, far + STRIDE, branch, 0])
                    branch += 1
            else:
                following.append([to, way, far + STRIDE, mine, age + 1])
        tips = following
    for row in [r for r in segments if r[6] > 0.12]:  # short buds along the branches
        for _ in range(rng.poisson(c["buds"])):
            along = np.array(row[3:6]) - np.array(row[:3])
            out = np.cross(along, rng.normal(size=3))
            out = out / np.linalg.norm(out) + along / np.linalg.norm(along) * rng.uniform(0.2, 1.1)
            at = np.array(row[:3]) + along * rng.random()
            to = at + out / np.linalg.norm(out) * c["bud"] * rng.uniform(0.7, 1.3)
            segments.append([*at, *to, row[6], row[6] + c["bud"], branch])
            ended.append(to)
            branch += 1
    return np.array(segments), np.array(ended)


@njit(parallel=True)
def flesh(shape, low, segments, radii, blend):
    """Smooth union of all the branches."""
    out = np.full(shape, 0.2, np.float32)
    for i in prange(shape[0]):
        x = low[0] + i * STEP
        for s in range(len(segments)):
            a, b = segments[s, :3], segments[s, 3:6]
            reach = max(radii[s, 0], radii[s, 1]) + 0.05
            if x < min(a[0], b[0]) - reach or x > max(a[0], b[0]) + reach:
                continue
            j0 = max(int((min(a[1], b[1]) - reach - low[1]) / STEP), 0)
            j1 = min(int((max(a[1], b[1]) + reach - low[1]) / STEP) + 2, shape[1])
            k0 = max(int((min(a[2], b[2]) - reach - low[2]) / STEP), 0)
            k1 = min(int((max(a[2], b[2]) + reach - low[2]) / STEP) + 2, shape[2])
            along = b - a
            long2 = (along * along).sum()
            for j in range(j0, j1):
                for k in range(k0, k1):
                    qx, qy, qz = x - a[0], low[1] + j * STEP - a[1], low[2] + k * STEP - a[2]
                    t = min(max((qx * along[0] + qy * along[1] + qz * along[2]) / long2, 0.0), 1.0)
                    d = np.sqrt((qx - along[0] * t) ** 2 + (qy - along[1] * t) ** 2 + (qz - along[2] * t) ** 2)
                    d -= radii[s, 0] * (1 - t) + radii[s, 1] * t
                    h = max(blend - abs(out[i, j, k] - d), 0.0) / blend
                    out[i, j, k] = min(out[i, j, k], d) - h * h * blend * 0.25
    return out


@njit(parallel=True)
def knobbly(field, low, height, often, seed):
    """Lumps, then rows of small round polyps."""
    out = field.copy()
    for i in prange(field.shape[0]):
        for j in range(field.shape[1]):
            for k in range(field.shape[2]):
                if abs(field[i, j, k]) < 0.05:
                    x, y, z = low[0] + i * STEP, low[1] + j * STEP, low[2] + k * STEP
                    out[i, j, k] -= 0.020 * fbm(x * 11, y * 11, z * 11, seed, 2) + height * noise(x * often, y * often, z * often, seed + 9)
    return out


@njit(parallel=True)
def openness(verts, normals, field, low, dirs):
    n = len(verts)
    out = np.empty(n, np.float32)
    for i in prange(n):
        clear, total = 0.0, 0.0
        for d in range(len(dirs)):
            c = (dirs[d] * normals[i]).sum()
            if c < 0.05:
                continue
            total += c
            t, seen = 0.03, 1.0
            while t < 0.42:
                x = int((verts[i, 0] + dirs[d, 0] * t - low[0]) / STEP)
                y = int((verts[i, 1] + dirs[d, 1] * t - low[1]) / STEP)
                z = int((verts[i, 2] + dirs[d, 2] * t - low[2]) / STEP)
                if x < 0 or y < 0 or z < 0 or x >= field.shape[0] or y >= field.shape[1] or z >= field.shape[2]:
                    break
                if field[x, y, z] < 0:
                    seen = t / 0.42
                    break
                t += 0.02
            clear += seen * c
        out[i] = clear / max(total, 1e-6)
    return out


def nearest_on_branches(verts, segments):
    """Per vertex: the closest point of the skeleton, its distance from the root along the branch, and the branch."""
    middle = (segments[:, :3] + segments[:, 3:6]) * 0.5
    _, near = spatial.cKDTree(middle).query(verts, k=6)
    best, spot = np.full(len(verts), np.inf), np.zeros((len(verts), 3))
    far, branch = np.zeros(len(verts)), np.zeros(len(verts))
    for column in near.T:
        s = segments[column]
        along = s[:, 3:6] - s[:, :3]
        t = np.clip(((verts - s[:, :3]) * along).sum(1) / (along ** 2).sum(1), 0, 1)
        at = s[:, :3] + along * t[:, None]
        d = np.linalg.norm(verts - at, axis=1)
        closer = d < best
        best[closer], spot[closer] = d[closer], at[closer]
        far[closer] = (s[:, 6] + (s[:, 7] - s[:, 6]) * t)[closer]
        branch[closer] = s[closer, 8]
    return spot, far, branch


def grow(name):
    c = COLONIES[name]
    segments, ends = skeleton(c)
    longest = segments[:, 7].max()
    to_tip = spatial.cKDTree(ends)
    thick, thin = c["thick"]

    def radius(points, far):
        near_tip = np.exp(-(to_tip.query(points)[0] / 0.05) ** 2)
        return thick + (thin - thick) * np.clip(far / longest, 0, 1) ** 0.7 + c["knob"] * near_tip

    radii = np.stack([radius(segments[:, :3], segments[:, 6]), radius(segments[:, 3:6], segments[:, 7])], 1)
    ends_of = np.concatenate([segments[:, :3], segments[:, 3:6]])
    low, high = ends_of.min(0) - 0.16, ends_of.max(0) + 0.16
    shape = tuple(((high - low) / STEP).astype(int) + 1)
    smooth = flesh(shape, low, segments, radii, 0.035)
    field = knobbly(smooth, low, *c["bumps"], c["seed"])
    solid, n = ndimage.label(field < 0)
    if n > 1:  # drop loose crumbs
        keep = np.argmax(np.bincount(solid.ravel())[1:]) + 1
        field[(solid != keep) & (field < 0)] = 0.01
    verts, tris, _, _ = measure.marching_cubes(field, 0.0, spacing=(STEP,) * 3)
    verts = (verts + low).astype(np.float32)
    ratio = 1 - TRIANGLES / len(tris)
    if ratio > 0:
        verts, tris = fast_simplification.simplify(verts, tris.astype(np.int32), ratio)
    cell = ((verts - low) / STEP).T
    normals = np.stack([ndimage.map_coordinates(g, cell, order=1) for g in np.gradient(field)], 1)
    normals /= np.linalg.norm(normals, axis=1, keepdims=True) + 1e-9
    face = np.cross(verts[tris[:, 1]] - verts[tris[:, 0]], verts[tris[:, 2]] - verts[tris[:, 0]])
    if (face * normals[tris[:, 0]]).sum() < 0:
        tris = tris[:, ::-1]

    k = np.arange(64) + 0.5
    z = 1 - 2 * k / 64
    turn = np.pi * (1 + 5 ** 0.5) * k
    dirs = np.stack([np.cos(turn) * np.sqrt(1 - z * z), np.sin(turn) * np.sqrt(1 - z * z), z], 1)
    spot, far, branch = nearest_on_branches(verts, segments)
    pit = np.clip(0.5 + (ndimage.map_coordinates(field - smooth, cell, order=1)) / (c["bumps"][0] * 3), 0, 1)
    color = np.stack([openness(verts.astype(float), normals.astype(float), field, low, dirs),
                      np.exp(-(to_tip.query(spot)[0] / 0.05) ** 2), pit, (branch * 0.618034) % 1.0], 1)
    inward = spot - verts
    write_glb(OUT / f"{name}.glb", name, verts, normals, color,
              [inward[:, :2], np.stack([inward[:, 2], far / longest], 1)], tris)
    print(name, len(segments), "segments,", len(ends), "tips,", len(tris), "triangles")


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    for colony in sys.argv[1:] or COLONIES:
        grow(colony)
