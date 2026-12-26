"""Writes one mesh with vertex colors and any number of UV sets as a .glb file."""
import json
import struct

import numpy as np


def write_glb(path, name, verts, normals, color, uvs, tris):
    """color: (n, 4) in 0..1. uvs: list of (n, 2)."""
    parts = [
        ("POSITION", verts.astype("<f4"), 5126, "VEC3", 34962, {}),
        ("NORMAL", normals.astype("<f4"), 5126, "VEC3", 34962, {}),
        ("COLOR_0", (np.clip(color, 0, 1) * 255).round().astype("u1"), 5121, "VEC4", 34962, {"normalized": True}),
        *((f"TEXCOORD_{i}", uv.astype("<f4"), 5126, "VEC2", 34962, {}) for i, uv in enumerate(uvs)),
        (None, tris.astype("<u4").reshape(-1), 5125, "SCALAR", 34963, {}),
    ]
    blob, views, accessors = b"", [], []
    for _, data, kind, shape, target, more in parts:
        raw = np.ascontiguousarray(data).tobytes()
        views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": len(raw), "target": target})
        accessors.append({"bufferView": len(views) - 1, "componentType": kind, "count": len(data), "type": shape, **more})
        blob += raw + b"\0" * (-len(raw) % 4)
    accessors[0]["min"], accessors[0]["max"] = verts.min(0).tolist(), verts.max(0).tolist()
    attributes = {part[0]: i for i, part in enumerate(parts) if part[0]}
    doc = {
        "asset": {"version": "2.0"},
        "scene": 0,
        "scenes": [{"nodes": [0]}],
        "nodes": [{"mesh": 0, "name": name}],
        "meshes": [{"name": name, "primitives": [{"attributes": attributes, "indices": len(parts) - 1}]}],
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
