#!/usr/bin/env python3
"""Asset tool: a bike model as OBJ -> its loose pieces, in the game's model space, for
tools/prep_bike.gd to rig.

    python tools/obj_bike_pieces.py <model.obj> <out.pieces> --up y|z --fwd -z|+y|... --scale S

Model space out (as bike.gd wants, see BikeCatalog): -Z forward, +Y up, +X right, metres, the
origin midway between the hubs at hub height. The hubs are found from the two wheel groups
(--wheels <rear group prefix>,<front group prefix>, or "auto": the groups whose name starts
with Wheel / Tire), or given with --hubs.

Each OBJ group / object is split into its connected pieces (faces sharing vertices); every piece
keeps its group and material names, so prep_bike.gd can sort them into the rig's parts.

Output: <out.pieces> = a JSON header line, then the raw little-endian arrays it lists:
    {"pieces": [{"group", "material", "nv", "ni", "lo": [x,y,z], "hi": [x,y,z]}, ...], "hubs": ...}
    then per piece: nv*3 float32 positions, nv*3 float32 normals, ni int32 triangle indices.
"""

import argparse
import json
import math
import os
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


def read_mtl(obj_path):
    """Colours from the OBJ's .mtl (if it's there): name -> {"kd": [r, g, b], "ns": shininess}."""
    out = {}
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
    a = ap.parse_args()

    print("reading", a.obj, flush=True)
    V, N, cv, cn, tg, tm, gnames, mnames = parse(a.obj)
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
        blobs.append((P, NN, I))
    print("pieces", len(header), flush=True)
    with open(a.out, "wb") as f:
        f.write((json.dumps({"pieces": header, "hubs": hub_info, "scale": a.scale,
                             "materials": read_mtl(a.obj)}) + "\n").encode())
        for P, NN, I in blobs:
            f.write(P.tobytes())
            f.write(NN.tobytes())
            f.write(I.tobytes())
    print("wrote", a.out, flush=True)


if __name__ == "__main__":
    main()
