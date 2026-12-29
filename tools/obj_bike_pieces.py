#!/usr/bin/env python3
"""Asset tool: a bike model as OBJ or GLB -> its loose pieces, in the game's model space, for
tools/prep_bike.gd to rig.

    python tools/obj_bike_pieces.py <model.obj> <out.pieces> --up y|z --fwd -z|+y|... --scale S

Model space out (as bike.gd wants, see BikeCatalog): -Z forward, +Y up, +X right, metres, the
origin midway between the hubs at hub height. The hubs are found from the two wheel groups
(--wheels <rear group prefix>,<front group prefix>, or "auto": the groups whose name starts
with Wheel / Tire), or given with --hubs.

Each OBJ group / object is split into its connected pieces (faces sharing vertices); every piece
keeps its group and material names, so prep_bike.gd can sort them into the rig's parts.

A .glb (positions, normals, node transforms, material colours; skinned meshes as their bones stand) works the
same: its "groups" are its mesh nodes' names, its up / forward usually +y / -z.
  --uv               keep the texture coordinates (the base colour texture's own set): each piece's nv*2
                     float32 follow its normals, and the header has "uv": true
  --palette A,B:4    these materials' textures are only colour swatches, 4 x 4 of them: each triangle's
                     material becomes "A:<swatch>" with that swatch's colour, and needs no texture (ffmpeg)

Output: <out.pieces> = a JSON header line, then the raw little-endian arrays it lists:
    {"pieces": [{"group", "material", "nv", "ni", "lo": [x,y,z], "hi": [x,y,z]}, ...], "hubs": ...}
    then per piece: nv*3 float32 positions, nv*3 float32 normals, ni int32 triangle indices.
"""

import argparse
import json
import math
import os
import struct
import subprocess
import sys

import numpy as np

AXES = {"+x": (0, 1), "-x": (0, -1), "+y": (1, 1), "-y": (1, -1), "+z": (2, 1), "-z": (2, -1)}


def parse(path):
    vs, vns = [], []
    corners_v, corners_n = [], []         # per triangle corner
    tri_group, tri_mat = [], []
    groups, mats = {}, {}
    g = mats_i = 0
    gname, mname = "(none)", "(none)"
    gi = groups.setdefault(gname, len(groups))
    mi = mats.setdefault(mname, len(mats))
    nv = nn = 0
    with open(path, "r", errors="replace") as f:
        for line in f:
            c = line[:2]
            if c == "v ":
                vs.append(line[2:])
                nv += 1
            elif c == "vn":
                vns.append(line[3:])
                nn += 1
            elif c == "f ":
                parts = line.split()[1:]
                idx_v, idx_n = [], []
                for p in parts:
                    q = p.split("/")
                    a = int(q[0])
                    idx_v.append(a - 1 if a > 0 else nv + a)
                    if len(q) > 2 and q[2]:
                        b = int(q[2])
                        idx_n.append(b - 1 if b > 0 else nn + b)
                    else:
                        idx_n.append(-1)
                for k in range(1, len(idx_v) - 1):
                    corners_v.extend((idx_v[0], idx_v[k], idx_v[k + 1]))
                    corners_n.extend((idx_n[0], idx_n[k], idx_n[k + 1]))
                    tri_group.append(gi)
                    tri_mat.append(mi)
            elif c in ("o ", "g "):
                gname = line[2:].strip()
                gi = groups.setdefault(gname, len(groups))
            elif line.startswith("usemtl"):
                mname = line.split(None, 1)[1].strip()
                mi = mats.setdefault(mname, len(mats))
    V = np.array(" ".join(vs).split(), dtype=np.float64).reshape(-1, 3)
    N = np.array(" ".join(vns).split(), dtype=np.float64).reshape(-1, 3) if vns else np.zeros((1, 3))
    cv = np.array(corners_v, dtype=np.int64).reshape(-1, 3)
    cn = np.array(corners_n, dtype=np.int64).reshape(-1, 3)
    return V, N, cv, cn, np.array(tri_group), np.array(tri_mat), \
        {i: n for n, i in groups.items()}, {i: n for n, i in mats.items()}


def _glb(path):
    data = open(path, "rb").read()
    if data[:4] != b"glTF":
        sys.exit("not a .glb: " + path)
    n = struct.unpack("<I", data[12:16])[0]
    doc = json.loads(data[20:20 + n])
    at = 20 + n
    size = struct.unpack("<I", data[at:at + 4])[0]
    return doc, data[at + 8:at + 8 + size]


def parse_glb(path):
    """The same arrays as parse(). Its vertices are split wherever a normal changes: welded again
    by position here, or every flat face would be a piece of its own."""
    doc, blob = _glb(path)
    kinds = {5121: "u1", 5123: "<u2", 5125: "<u4", 5126: "<f4"}
    wide = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}

    def read(i):
        a = doc["accessors"][i]
        view = doc["bufferViews"][a["bufferView"]]
        dt = np.dtype(kinds[a["componentType"]])
        c = wide[a["type"]]
        start = view.get("byteOffset", 0) + a.get("byteOffset", 0)
        step = view.get("byteStride", 0) or dt.itemsize * c
        raw = np.frombuffer(blob, np.uint8, (a["count"] - 1) * step + dt.itemsize * c, start)
        rows = np.lib.stride_tricks.as_strided(raw, (a["count"], dt.itemsize * c), (step, 1))
        return np.ascontiguousarray(rows).view(dt).reshape(-1, c)

    def local(o):
        if "matrix" in o:
            return np.array(o["matrix"], float).reshape(4, 4).T
        m = np.eye(4)
        if "rotation" in o:
            x, y, z, w = o["rotation"]
            m[:3, :3] = [[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
                         [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                         [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]]
        m[:3, :3] = m[:3, :3] * np.array(o.get("scale", [1, 1, 1]), float)
        m[:3, 3] = o.get("translation", [0, 0, 0])
        return m

    P, N, T, tg, tm, UV = [], [], [], [], [], []
    gnames, mnames = {}, {i: m.get("name", "m%d" % i) for i, m in enumerate(doc["materials"])}
    base = 0
    world = {}

    def place(i, m):
        world[i] = m @ local(doc["nodes"][i])
        for c in doc["nodes"][i].get("children", []):
            place(c, world[i])

    for r in doc["scenes"][doc.get("scene", 0)]["nodes"]:
        place(r, np.eye(4))

    def walk(i, m):
        nonlocal base
        o = doc["nodes"][i]
        m = world[i]
        if "mesh" in o:
            gi = len(gnames)
            gnames[gi] = o.get("name", "mesh%d" % gi)
            for p in doc["meshes"][o["mesh"]]["primitives"]:
                at = p["attributes"]
                pos = read(at["POSITION"]).astype(float)
                nor = read(at["NORMAL"]).astype(float)
                if "skin" in o:
                    skin = doc["skins"][o["skin"]]
                    rest = read(skin["inverseBindMatrices"]).reshape(-1, 4, 4).transpose(0, 2, 1).astype(float)
                    bones = np.array([world[j] @ rest[k] for k, j in enumerate(skin["joints"])])
                    per = (bones[read(at["JOINTS_0"]).astype(int)] * read(at["WEIGHTS_0"]).astype(float)[:, :, None, None]).sum(1)
                    pos = np.einsum("nij,nj->ni", per[:, :3, :3], pos) + per[:, :3, 3]
                    nor = np.einsum("nij,nj->ni", np.linalg.inv(per[:, :3, :3]).transpose(0, 2, 1), nor)
                else:
                    pos = pos @ m[:3, :3].T + m[:3, 3]
                    nor = nor @ np.linalg.inv(m[:3, :3])
                nor /= np.maximum(np.linalg.norm(nor, axis=1, keepdims=True), 1e-12)
                t = read(p["indices"]).reshape(-1, 3).astype(np.int64) + base
                if "skin" not in o and np.linalg.det(m[:3, :3]) < 0:
                    t = t[:, [0, 2, 1]]
                tex = doc["materials"][p["material"]].get("pbrMetallicRoughness", {}).get("baseColorTexture", {})
                uv = p["attributes"].get("TEXCOORD_%d" % tex.get("texCoord", 0))
                UV.append(read(uv) if uv is not None else np.zeros((len(pos), 2)))
                P.append(pos); N.append(nor); T.append(t)
                tg.append(np.full(len(t), gi)); tm.append(np.full(len(t), p["material"]))
                base += len(pos)
        for c in o.get("children", []):
            walk(c, m)

    for r in doc["scenes"][doc.get("scene", 0)]["nodes"]:
        walk(r, np.eye(4))
    P, N, T, UV = np.concatenate(P), np.concatenate(N), np.concatenate(T), np.concatenate(UV)
    grid = np.ptp(P, axis=0).max() * 2e-6
    _, first, inv = np.unique(np.round(P / grid).astype(np.int64), axis=0, return_index=True, return_inverse=True)
    return P[first], N, inv.reshape(-1)[T], T, np.concatenate(tg), np.concatenate(tm), gnames, mnames, UV


def swatches(path, name, n):
    """A swatch texture's n x n colours (sRGB 0..1, row by row)."""
    doc, blob = _glb(path)
    m = next(m for m in doc["materials"] if m.get("name") == name)
    im = doc["images"][doc["textures"][m["pbrMetallicRoughness"]["baseColorTexture"]["index"]]["source"]]
    view = doc["bufferViews"][im["bufferView"]]
    at = view.get("byteOffset", 0)
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", "-", "-vf", "scale=%d:%d:flags=area,format=rgb24" % (n * 8, n * 8), "-f", "rawvideo", "-"],
                         input=blob[at:at + view["byteLength"]], stdout=subprocess.PIPE, check=True).stdout
    px = np.frombuffer(raw, np.uint8).reshape(n * 8, n * 8, 3) / 255.0
    return np.array([[px[y * 8 + 2:y * 8 + 6, x * 8 + 2:x * 8 + 6].mean((0, 1)) for x in range(n)] for y in range(n)])


def read_mtl(obj_path):
    """Colours from the OBJ's .mtl (if it's there): name -> {"kd": [r, g, b], "ns": shininess}."""
    out = {}
    if obj_path.lower().endswith(".glb"):
        for i, m in enumerate(_glb(obj_path)[0]["materials"]):
            pbr = m.get("pbrMetallicRoughness", {})
            out[m.get("name", "m%d" % i)] = {"kd": pbr.get("baseColorFactor", [1, 1, 1, 1])[:3],
                "metal": pbr.get("metallicFactor", 1.0), "rough": pbr.get("roughnessFactor", 1.0)}
        return out
    lib = None
    with open(obj_path, "r", errors="replace") as f:
        for line in f:
            if line.startswith("mtllib"):
                lib = line.split(None, 1)[1].strip()
                break
            if line.startswith(("v ", "f ")):
                break
    if not lib:
        return out
    path = os.path.join(os.path.dirname(obj_path), lib)
    if not os.path.exists(path):
        return out
    cur = None
    with open(path, "r", errors="replace") as f:
        for line in f:
            p = line.split()
            if not p:
                continue
            if p[0] == "newmtl":
                cur = line.split(None, 1)[1].strip()
                out[cur] = {"kd": [0.5, 0.5, 0.5], "ns": 100.0}
            elif cur and p[0] == "Kd":
                out[cur]["kd"] = [float(x) for x in p[1:4]]
            elif cur and p[0] == "Ns":
                out[cur]["ns"] = float(p[1])
    return out


def hub_centres(V, sel_verts):
    W = V[sel_verts]
    zmid = (W[:, 2].min() + W[:, 2].max()) / 2
    hubs = []
    for side in (W[W[:, 2] > zmid], W[W[:, 2] <= zmid]):      # rear (+z), front
        lo, hi = side.min(0), side.max(0)
        hubs.append(((lo + hi) / 2, (hi[1] - lo[1]) / 2))
    return hubs


def components(tris, nverts):
    """Connected pieces: label per vertex (min-label propagation with pointer jumping)."""
    lab = np.arange(nverts, dtype=np.int64)
    a, b, c = tris[:, 0], tris[:, 1], tris[:, 2]
    while True:
        m = np.minimum(np.minimum(lab[a], lab[b]), lab[c])
        old = lab.copy()
        np.minimum.at(lab, a, m)
        np.minimum.at(lab, b, m)
        np.minimum.at(lab, c, m)
        while True:                       # pointer jumping
            j = lab[lab]
            if np.array_equal(j, lab):
                break
            lab = j
        if np.array_equal(old, lab):
            return lab


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("obj")
    ap.add_argument("out")
    ap.add_argument("--up", default="+y")
    ap.add_argument("--fwd", default="-z")
    ap.add_argument("--scale", type=float, default=1.0)
    ap.add_argument("--wheels", default="auto")
    ap.add_argument("--min-tris", type=int, default=1)
    ap.add_argument("--uv", action="store_true")
    ap.add_argument("--palette", default="")
    a = ap.parse_args()

    print("reading", a.obj, flush=True)
    glb = a.obj.lower().endswith(".glb")
    V, N, cv, cn, tg, tm, gnames, mnames, *UV = parse_glb(a.obj) if glb else parse(a.obj)
    looks = read_mtl(a.obj)
    if a.palette:
        which, n = a.palette.rsplit(":", 1)
        n = int(n)
        mid = np.clip((np.mod(UV[0][cn].mean(1), 1.0) * n).astype(int), 0, n - 1)       # (each triangle's swatch: x, y)
        for name in which.split(","):
            old = next(i for i, m in mnames.items() if m == name)
            cols = swatches(a.obj, name, n)
            for q in np.unique(mid[tm == old] @ [1, n]):
                new = len(mnames)
                mnames[new] = "%s:%d" % (name, q)
                tm = np.where((tm == old) & (mid @ [1, n] == q), new, tm)
                c = cols[q // n][q % n]
                looks[mnames[new]] = {"kd": np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4).round(4).tolist()}
    print("verts %d tris %d groups %d" % (len(V), len(cv), len(gnames)), flush=True)

    # axes: source up -> +Y, source forward -> -Z, right = forward x up ... (game: +X right)
    up_i, up_s = AXES[a.up]
    fw_i, fw_s = AXES[a.fwd]
    R = np.zeros((3, 3))
    R[1, up_i] = up_s                     # game y from source up
    R[2, fw_i] = -fw_s                    # game z = -forward
    rest = [i for i in range(3) if i not in (up_i, fw_i)][0]
    R[0, rest] = 1.0
    if np.linalg.det(R) < 0:
        R[0, rest] = -1.0
    V = (V @ R.T) * a.scale
    N = N @ R.T

    # hubs: the wheel groups' bounding box centres
    names = list(gnames.values())
    if a.wheels == "auto":
        wg = [i for i, n in gnames.items() if n.lower().startswith(("wheel", "tire", "tyre"))]
    else:
        pre = a.wheels.split(",")
        wg = [i for i, n in gnames.items() if any(n.startswith(p) for p in pre)]
    used = np.zeros(len(V), bool)
    sel = np.isin(tg, wg)
    used[np.unique(cv[sel])] = True
    hubs = hub_centres(V, used)
    # level: both hubs at the same height (a model saved tilted is pitched back about X)
    d = hubs[0][0] - hubs[1][0]
    pitch = math.atan2(d[1], d[2])
    if abs(pitch) > 1e-4:
        c, s_ = math.cos(pitch), math.sin(pitch)
        Rx = np.array([[1, 0, 0], [0, c, -s_], [0, s_, c]])
        V = V @ Rx.T
        N = N @ Rx.T
        hubs = hub_centres(V, used)
        print("levelled: pitched %.2f deg" % math.degrees(pitch), flush=True)
    centre = (hubs[0][0] + hubs[1][0]) / 2
    V = V - centre
    hub_info = {"rear": (hubs[0][0] - centre).round(4).tolist(), "front": (hubs[1][0] - centre).round(4).tolist(),
                "r_rear": round(float(hubs[0][1]), 4), "r_front": round(float(hubs[1][1]), 4),
                "wheelbase": round(float(hubs[0][0][2] - hubs[1][0][2]), 4)}
    print("hubs", hub_info, flush=True)

    print("finding pieces", flush=True)
    lab = components(cv, len(V))
    tri_lab = lab[cv[:, 0]]
    # a piece = (component, group, material)
    key = tri_lab * (len(gnames) * len(mnames)) + tg * len(mnames) + tm
    order = np.argsort(key, kind="stable")
    ks, starts = np.unique(key[order], return_index=True)
    ends = list(starts[1:]) + [len(order)]
    header = []
    blobs = []
    if a.uv:
        # a source vertex is split wherever its texture coordinates change: only a textured surface needs that
        _, first, inv = np.unique(np.round(N * 32).astype(np.int64), axis=0, return_index=True, return_inverse=True)
        plain = first[inv.reshape(-1)]
        skin = {m.get("name") for m in _glb(a.obj)[0]["materials"] if "baseColorTexture" in m.get("pbrMetallicRoughness", {})}
        bare = np.isin(tm, [i for i, m in mnames.items() if m not in skin])
        cn = np.where(bare[:, None], plain[cn], cn)
    for s, e in zip(starts, ends):
        t = order[s:e]
        if len(t) < a.min_tris:
            continue
        pv = cv[t].reshape(-1)
        pn = cn[t].reshape(-1)
        pair = pv * (len(N) + 1) + (pn + 1)
        uniq, inv = np.unique(pair, return_inverse=True)
        vi = uniq // (len(N) + 1)
        ni = uniq % (len(N) + 1) - 1
        P = V[vi].astype(np.float32)
        NN = np.where(ni[:, None] >= 0, N[np.maximum(ni, 0)], 0.0).astype(np.float32)
        I = inv.astype(np.int32)
        header.append({"group": gnames[int(tg[t[0]])], "material": mnames[int(tm[t[0]])],
                       "nv": int(len(P)), "ni": int(len(I)),
                       "lo": P.min(0).round(4).tolist(), "hi": P.max(0).round(4).tolist()})
        if a.uv:
            NN = np.concatenate([NN.reshape(-1), UV[0][np.maximum(ni, 0)].astype(np.float32).reshape(-1)])
        blobs.append((P, NN, I))
    print("pieces", len(header), flush=True)
    with open(a.out, "wb") as f:
        f.write((json.dumps({"pieces": header, "hubs": hub_info, "scale": a.scale, "uv": a.uv,
                             "materials": looks}) + "\n").encode())
        for P, NN, I in blobs:
            f.write(P.tobytes())
            f.write(NN.tobytes())
            f.write(I.tobytes())
    print("wrote", a.out, flush=True)


if __name__ == "__main__":
    main()
