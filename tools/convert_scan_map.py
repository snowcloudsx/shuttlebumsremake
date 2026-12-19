#!/usr/bin/env python3
"""A photo-scanned trail (a Sketchfab .glb) -> a built-in map for custom_map.gd.

    python3 tools/convert_scan_map.py <scan.glb> <out folder> "<title>" "<credit line>"

Writes <out>/map.glb (the scan's meshes, named m<i> for the model and c<i> for its collision),
<out>/map.json and <out>/fill.bin: a height grid around the scan filled with stock-looking
hills (user, 2026-12-19: "fill in any extra areas that are normally just air with some stock
terrain gen"). The hills continue the mountain's slope (a plane fitted to the scan), meet the
scan's edges and stay a little under it where they overlap, so the scan is what you ride.
custom_map.gd draws the fill with the trail world's own ground shader (map.json terrain.stock).
"""
import json
import math
import struct
import sys

import numpy as np

FILL_SIZE = 400.0        # m, square, centred on the scan
FILL_RES = 401           # vertices a side (1 m apart)
UNDER = 0.35             # m the fill sits under the scan where they overlap
BLEND = 45.0             # m from the scan over which the hills grow to full size
HILL = 9.0               # m: how big the far hills get


def read_glb(path):
    data = open(path, "rb").read()
    magic, _ver, _length = struct.unpack_from("<4sII", data, 0)
    assert magic == b"glTF", "not a .glb"
    off = 12
    js, bin_ = None, None
    while off < len(data):
        clen, ctype = struct.unpack_from("<II", data, off)
        chunk = data[off + 8: off + 8 + clen]
        if ctype == 0x4E4F534A:
            js = json.loads(chunk)
        elif ctype == 0x004E4942:
            bin_ = chunk
        off += 8 + clen
    return js, bin_


def accessor(js, bin_, i):
    a = js["accessors"][i]
    bv = js["bufferViews"][a["bufferView"]]
    comps = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[a["type"]]
    dtype = {5126: np.float32, 5125: np.uint32, 5123: np.uint16, 5121: np.uint8}[a["componentType"]]
    start = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
    n = a["count"] * comps
    stride = bv.get("byteStride")
    item = np.dtype(dtype).itemsize * comps
    if stride and stride != item:
        raw = np.frombuffer(bin_, np.uint8, a["count"] * stride, start).reshape(-1, stride)[:, :item]
        return np.frombuffer(raw.tobytes(), dtype).reshape(-1, comps)
    return np.frombuffer(bin_, dtype, n, start).reshape(-1, comps)


def node_matrices(js):
    """World matrix of every node (4x4, column vectors)."""
    out = {}

    def local(n):
        if "matrix" in n:
            return np.array(n["matrix"], dtype=np.float64).reshape(4, 4).T
        m = np.eye(4)
        if "scale" in n:
            m = np.diag(list(n["scale"]) + [1.0]) @ m
        if "rotation" in n:
            x, y, z, w = n["rotation"]
            r = np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
                          [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                          [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])
            rm = np.eye(4)
            rm[:3, :3] = r
            m = rm @ m
        if "translation" in n:
            t = np.eye(4)
            t[:3, 3] = n["translation"]
            m = t @ m
        return m

    def walk(i, parent):
        m = parent @ local(js["nodes"][i])
        out[i] = m
        for c in js["nodes"][i].get("children", []):
            walk(c, m)

    for s in js.get("scenes", []):
        for r in s["nodes"]:
            walk(r, np.eye(4))
    return out


def write_glb(js, bin_, mesh_count, path):
    """The same buffers and meshes, with flat nodes m<i> and c<i> (no transforms: map.json has them)."""
    out = dict(js)
    out["nodes"] = [{"name": "m%d" % i, "mesh": i} for i in range(mesh_count)] + \
                   [{"name": "c%d" % i, "mesh": i} for i in range(mesh_count)]
    out["scenes"] = [{"name": "map", "nodes": list(range(2 * mesh_count))}]
    out["scene"] = 0
    out.pop("animations", None)
    out.pop("skins", None)
    j = json.dumps(out, separators=(",", ":")).encode()
    j += b" " * ((4 - len(j) % 4) % 4)
    b = bin_ + b"\0" * ((4 - len(bin_) % 4) % 4)
    with open(path, "wb") as f:
        f.write(struct.pack("<4sII", b"glTF", 2, 12 + 8 + len(j) + 8 + len(b)))
        f.write(struct.pack("<II", len(j), 0x4E4F534A) + j)
        f.write(struct.pack("<II", len(b), 0x004E4942) + b)


def value_noise(x, z, seed):
    """Smooth 2D value noise, -1..1, one octave at unit frequency."""
    xi, zi = np.floor(x).astype(np.int64), np.floor(z).astype(np.int64)
    fx, fz = x - xi, z - zi
    ux, uz = fx * fx * (3 - 2 * fx), fz * fz * (3 - 2 * fz)

    def h(a, b):
        n = (a * 374761393 + b * 668265263 + seed * 2147483647) & 0xFFFFFFFF
        n = ((n ^ (n >> 13)) * 1274126177) & 0xFFFFFFFF
        return (n & 0xFFFF) / 32767.5 - 1.0

    a, b, c, d = h(xi, zi), h(xi + 1, zi), h(xi, zi + 1), h(xi + 1, zi + 1)
    return (a + (b - a) * ux) + (c - a) * uz + (a - b - c + d) * ux * uz


def fbm(x, z, seed=7):
    out = np.zeros_like(x)
    amp, freq = 1.0, 1.0 / 90.0
    for o in range(5):
        out += amp * value_noise(x * freq, z * freq, seed + o)
        amp *= 0.5
        freq *= 2.0
    return out


def main():
    src, out_dir, title, credit = sys.argv[1:5]
    js, bin_ = read_glb(src)
    mats = node_matrices(js)
    instances = []
    pts = []
    for ni, n in enumerate(js["nodes"]):
        if "mesh" not in n:
            continue
        m = mats[ni]
        for p in js["meshes"][n["mesh"]]["primitives"]:
            v = accessor(js, bin_, p["attributes"]["POSITION"]).astype(np.float64)
            pts.append(v @ m[:3, :3].T + m[:3, 3])
        instances.append((n["mesh"], m))
    pts = np.concatenate(pts)

    # centre it: x/z on the middle of the scan, lowest point at y = 0
    centre = np.array([(pts[:, 0].min() + pts[:, 0].max()) / 2, pts[:, 1].min(), (pts[:, 2].min() + pts[:, 2].max()) / 2])
    pts -= centre
    shift = np.eye(4)
    shift[:3, 3] = -centre

    # ground under the scan: the lowest point per 1 m cell (bushes and branches stand above it)
    half = FILL_SIZE / 2
    dx = FILL_SIZE / (FILL_RES - 1)
    ci = np.clip(np.round((pts[:, 0] + half) / dx).astype(int), 0, FILL_RES - 1)
    rj = np.clip(np.round((pts[:, 2] + half) / dx).astype(int), 0, FILL_RES - 1)
    ground = np.full((FILL_RES, FILL_RES), np.inf)
    np.minimum.at(ground, (rj, ci), pts[:, 1])
    covered = np.isfinite(ground)

    # the mountain's slope: a plane through the scan's ground cells
    gz, gx = np.nonzero(covered)
    wx, wz = gx * dx - half, gz * dx - half
    A = np.stack([wx, wz, np.ones_like(wx)], 1)
    a, b, c = np.linalg.lstsq(A, ground[covered], rcond=None)[0]

    # how the scan's ground differs from the plane, spread smoothly outward (Gaussian weights over
    # every scan cell: no seams where the nearest cell changes), fading to the plane far away
    cells = np.stack([wx, wz], 1)
    resid = ground[covered] - (a * wx + b * wz + c)
    resid = np.clip(resid, np.percentile(resid, 5), np.percentile(resid, 95))     # stray scan points
    X, Z = np.meshgrid(np.arange(FILL_RES) * dx - half, np.arange(FILL_RES) * dx - half)
    flat = np.stack([X.ravel(), Z.ravel()], 1)
    num = np.zeros(len(flat))
    den = np.zeros(len(flat))
    dist = np.empty(len(flat))
    for s in range(0, len(flat), 2048):
        d2 = ((flat[s:s + 2048, None, :] - cells[None, :, :]) ** 2).sum(-1)
        w = np.exp(-d2 / (2 * 8.0 ** 2))
        num[s:s + 2048] = w @ resid
        den[s:s + 2048] = w.sum(1)
        dist[s:s + 2048] = np.sqrt(d2.min(1))
    near = (num / (den + 0.5)).reshape(X.shape)          # (+0.5: fades out away from the scan)
    dist = dist.reshape(X.shape)

    plane = a * X + b * Z + c
    hills = HILL * fbm(X, Z) * np.clip(dist / 120.0, 0.0, 1.0)
    t = np.clip(dist / BLEND, 0.0, 1.0)
    t = t * t * (3 - 2 * t)
    fill = plane + near - UNDER * (1 - t) + hills * t
    fill[covered] = ground[covered] - UNDER

    # map.json's terrain: row r is at Godot z = -(pos.z + r dz)
    # (rows run toward -z there, so flip ours: our row j is at z = j dx - half)
    rows = fill[::-1, :]
    pos = [-half, 0.0, -half]
    lo = [float(-half), float(min(fill.min(), 0.0)), float(-half)]
    hi = [float(half), float(max(fill.max(), pts[:, 1].max())), float(half)]

    # the start: the high end of the trail, a few metres in, facing down it
    centred = pts[:, [0, 2]] - pts[:, [0, 2]].mean(0)
    _, _, vt = np.linalg.svd(centred[:: max(1, len(centred) // 20000)], full_matrices=False)
    axis = vt[0]
    along = centred @ axis
    lo_end = pts[along < np.percentile(along, 8), 1].mean()
    hi_end = pts[along > np.percentile(along, 92), 1].mean()
    if lo_end < hi_end:          # make "along" run downhill: the top is at its low end
        axis = -axis
        along = -along
    top = pts[:, [0, 2]].mean(0) + axis * (np.percentile(along, 1) + 4.0)
    down = axis
    fwd = np.array([down[0], 0.0, down[1]])
    fwd /= np.linalg.norm(fwd)
    # Godot basis: -z is forward
    zc = -fwd
    xc = np.cross([0.0, 1.0, 0.0], zc)
    xc /= np.linalg.norm(xc)
    yc = np.cross(zc, xc)
    cell_i = int(round((top[0] + half) / dx))
    cell_j = int(round((top[1] + half) / dx))
    top_y = float(ground[cell_j, cell_i]) if covered[cell_j, cell_i] else float(pts[:, 1].max())
    spawn = list(xc) + list(yc) + list(zc) + [float(top[0]), top_y + 1.0, float(top[1])]

    def flat_xf(m):
        m = shift @ m
        r = m[:3, :3]
        return [float(v) for v in list(r[:, 0]) + list(r[:, 1]) + list(r[:, 2]) + list(m[:3, 3])]

    import os
    os.makedirs(out_dir, exist_ok=True)
    write_glb(js, bin_, len(js["meshes"]), os.path.join(out_dir, "map.glb"))
    rows.astype("<f4").tofile(os.path.join(out_dir, "fill.bin"))
    doc = {
        "title": title,
        "source": credit,
        "instances": [[mi] + flat_xf(m) for mi, m in instances],
        "meshcols": [[mi] + flat_xf(m) for mi, m in instances],
        "boxes": [], "capsules": [], "walls": [],
        "spawn": spawn,
        "terrain": {"res": FILL_RES, "size": [FILL_SIZE, 0.0, FILL_SIZE], "pos": pos, "height": "fill.bin",
                    "stock": True, "layers": [], "splats": []},
        "bounds": [lo, hi],
    }
    with open(os.path.join(out_dir, "map.json"), "w") as f:
        json.dump(doc, f)
    print("scan %.0f x %.0f m, %.0f m high; slope %.0f%%; fill %.1f .. %.1f m; start (%.1f, %.1f, %.1f)" % (
        np.ptp(pts[:, 0]), np.ptp(pts[:, 2]), np.ptp(pts[:, 1]), 100 * math.hypot(a, b), fill.min(), fill.max(),
        top[0], top_y, top[1]))


if __name__ == "__main__":
    main()
