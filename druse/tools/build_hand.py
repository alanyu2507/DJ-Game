"""Sculpts the ink world's hand and gives it a skeleton.

    python tools/build_hand.py

Writes worlds/ink/hand.glb: a hand that points up (+y), its palm towards +z and its
thumb on +x. Every bone rests unrotated, so turning one about x curls the finger and
turning it about z spreads it. Needs numpy and scikit-image.
"""
import json
import struct
from pathlib import Path

import numpy as np
from skimage import measure

OUT = Path(__file__).resolve().parent.parent / "worlds" / "ink" / "hand.glb"
CELL = 0.0155
LOW, HIGH = np.array([-0.72, -2.4, -0.42]), np.array([1.05, 2.40, 0.42])

# finger: joints from the knuckle to the tip, and the radius at each
FINGERS = {
    "index": ([(0.30, 0.93, 0.00), (0.36, 1.43, 0.01), (0.39, 1.76, 0.02), (0.41, 2.03, 0.02)], (0.092, 0.073, 0.060, 0.032)),
    "middle": ([(0.10, 0.99, 0.02), (0.115, 1.55, 0.03), (0.12, 1.93, 0.04), (0.125, 2.22, 0.04)], (0.095, 0.076, 0.062, 0.033)),
    "ring": ([(-0.10, 0.95, 0.01), (-0.14, 1.47, 0.02), (-0.165, 1.82, 0.03), (-0.18, 2.10, 0.03)], (0.090, 0.071, 0.058, 0.031)),
    "pinky": ([(-0.28, 0.84, -0.02), (-0.37, 1.25, -0.01), (-0.42, 1.52, 0.00), (-0.455, 1.74, 0.00)], (0.078, 0.060, 0.050, 0.027)),
    "thumb": ([(0.24, 0.24, 0.05), (0.51, 0.57, 0.10), (0.68, 0.90, 0.12), (0.79, 1.20, 0.12)], (0.122, 0.088, 0.071, 0.036)),
}


def cone(p, a, b, ra, rb):
    """Distance to a rounded stick that tapers from ra to rb."""
    a, b = np.array(a), np.array(b)
    along = b - a
    t = np.clip(((p - a) @ along) / (along @ along), 0, 1)
    return np.linalg.norm(p - a - t[..., None] * along, axis=-1) - (ra + (rb - ra) * t)


def blend(a, b, k):
    h = np.maximum(k - np.abs(a - b), 0) / k
    return np.minimum(a, b) - h * h * k * 0.25


def ball(p, at, size):
    q = (p - np.array(at)) / np.array(size)
    return (np.linalg.norm(q, axis=-1) - 1) * min(size)


def finger(p, joints, radii):
    d = None
    for i in range(3):
        part = cone(p, joints[i], joints[i + 1], radii[i], radii[i + 1])
        d = part if d is None else blend(d, part, 0.05)
    for i in (1, 2):  # joints stand out a little
        d = blend(d, ball(p, joints[i], (radii[i] * 0.98, radii[i] * 1.3, radii[i] * 1.02)), 0.03)
    return d


def hand(p):
    wrist = (0.0, 0.02, 0.0)
    palm = None
    flat = p * np.array([1, 1, 1.12])
    for name in ("index", "middle", "ring", "pinky"):
        head = FINGERS[name][0][0]
        start = (wrist[0] + head[0] * 0.42, 0.10, 0.0)
        part = cone(flat, start, head, 0.125, 0.105)
        palm = part if palm is None else blend(palm, part, 0.14)
    palm = blend(palm, cone(flat, (0.10, 0.12, 0.05), (0.33, 0.42, 0.08), 0.13, 0.13), 0.16)  # ball of the thumb
    palm = blend(palm, cone(flat, (-0.12, 0.14, 0.04), (-0.22, 0.52, 0.03), 0.12, 0.10), 0.14)
    arm = cone(p * np.array([1, 1, 1.2]), (0, 0.05, 0), (0, -2.6, 0), 0.16, 0.30)
    d = blend(palm, arm, 0.22)
    for name, (joints, radii) in FINGERS.items():
        d = blend(d, finger(p, joints, radii), 0.10 if name == "thumb" else 0.05)
    return d


def bones():
    """name, parent, place; then for each the stick of flesh that follows it."""
    rows = [("wrist", -1, (0, 0, 0), (0, -2.4, 0), (0, 0.0, 0)), ("palm", 0, (0, 0.05, 0), (0, 0.1, 0), (0, 0.85, 0))]
    for name, (joints, _) in FINGERS.items():
        for i in range(3):
            parent = 1 if i == 0 else len(rows) - 1
            rows.append((f"{name}_{i + 1}", parent, joints[i], joints[i], joints[i + 1]))
    return rows


def skin(verts, rows):
    reach = np.stack([np.maximum(np.minimum(cone(verts, a, b, 0, 0), 9), 0.004) for _, _, _, a, b in rows], axis=1)
    reach[:, 1] = np.minimum(reach[:, 1], np.stack([cone(verts, (0.4 * h[0][0], 0.1, 0), h[0], 0, 0) for n, (h, _) in FINGERS.items() if n != "thumb"]).min(axis=0))
    weights = np.maximum(reach, 0.004) ** -5
    order = np.argsort(-weights, axis=1)[:, :4]
    kept = np.take_along_axis(weights, order, axis=1)
    return order.astype(np.uint8), (kept / kept.sum(axis=1, keepdims=True)).astype(np.float32)


def write_glb(path, verts, normals, tris, joints, weights, rows):
    places = np.array([row[2] for row in rows], np.float32)
    inverse = np.tile(np.eye(4, dtype=np.float32), (len(rows), 1, 1))
    inverse[:, 3, :3] = -places  # column-major, so the translation is the last row here
    parts = [(verts.astype(np.float32), 5126, "VEC3", 34962), (normals.astype(np.float32), 5126, "VEC3", 34962),
             (joints, 5121, "VEC4", 34962), (weights, 5126, "VEC4", 34962), (tris.astype(np.uint32).reshape(-1), 5125, "SCALAR", 34963),
             (inverse, 5126, "MAT4", None)]
    blob, views, accessors = b"", [], []
    for data, kind, shape, target in parts:
        raw = data.tobytes()
        view = {"buffer": 0, "byteOffset": len(blob), "byteLength": len(raw)}
        views.append(view | ({"target": target} if target else {}))
        accessors.append({"bufferView": len(views) - 1, "componentType": kind, "count": len(data), "type": shape})
        blob += raw + b"\0" * (-len(raw) % 4)
    accessors[0] |= {"min": verts.min(axis=0).tolist(), "max": verts.max(axis=0).tolist()}
    nodes = [{"name": "Hand", "mesh": 0, "skin": 0}]
    for i, (name, parent, *_) in enumerate(rows):
        node = {"name": name, "translation": (places[i] - (places[parent] if parent >= 0 else 0)).tolist()}
        below = [j + 1 for j, row in enumerate(rows) if row[1] == i]
        nodes.append(node | ({"children": below} if below else {}))
    scene = {
        "asset": {"version": "2.0", "generator": "tools/build_hand.py"}, "scene": 0, "scenes": [{"nodes": [0, 1]}], "nodes": nodes,
        "meshes": [{"name": "hand", "primitives": [{"attributes": {"POSITION": 0, "NORMAL": 1, "JOINTS_0": 2, "WEIGHTS_0": 3}, "indices": 4}]}],
        "skins": [{"joints": list(range(1, len(rows) + 1)), "inverseBindMatrices": 5, "skeleton": 1}],
        "accessors": accessors, "bufferViews": views, "buffers": [{"byteLength": len(blob)}]}
    text = json.dumps(scene).encode()
    text += b" " * (-len(text) % 4)
    path.write_bytes(struct.pack("<III", 0x46546C67, 2, 28 + len(text) + len(blob)) + struct.pack("<II", len(text), 0x4E4F534A) + text
                     + struct.pack("<II", len(blob), 0x004E4942) + blob)


def main():
    axes = [np.arange(LOW[i], HIGH[i], CELL) for i in range(3)]
    field = hand(np.stack(np.meshgrid(*axes, indexing="ij"), axis=-1))
    verts, tris, normals, _ = measure.marching_cubes(field, 0.0, spacing=(CELL,) * 3)
    verts += LOW
    rows = bones()
    joints, weights = skin(verts, rows)
    write_glb(OUT, verts, normals, tris[:, ::-1], joints, weights, rows)
    print(f"{len(verts)} vertices, {len(tris)} triangles, {OUT.stat().st_size / 1e6:.1f} MB")


if __name__ == "__main__":
    main()
