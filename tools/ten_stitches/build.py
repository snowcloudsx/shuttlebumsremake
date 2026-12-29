"""Builds Ten Stitches into <folder>/trail.tsm. Run by tools/ten_stitches/make.sh."""
import json, sys, time
import numpy as np
from base import *
from trail import Ground
from route import STEEP, EVEN, SLIDE
from features import Features
from signs import place
import png

t0 = time.time()
g = Ground()
g.design()
g.shape()
f = Features(g)
f.ground()
C, dirt, cells, delta, fdirt = g.cells()
ln = g.line
z = bilf(g.G, ln.p[:, 0], ln.p[:, 1])
gr = -np.gradient(blur1(z, 6)) / ln.DS
print("line %.0f m, drop %.0f m (%.0f -> %.0f over the lake), %d cells, %.1f s" % (ln.L, z[0] - z[-1], z[0] - g.water, z[-1] - g.water, len(cells), time.time() - t0))
for n, (a, b) in g.marks.items():
    q = (ln.s >= a) & (ln.s < b)
    print("  %-10s %5.0f-%5.0f  grade %3.0f%%  steepest %3.0f%%  climbs %3.0f%%  cut/fill %.1f/%.1f" % (n, a, b, 100 * (z[q][0] - z[q][-1]) / (b - a), 100 * gr[q].max(), 100 * -gr[q].min(), (g.nat - g.zc)[q].max(), (g.zc - g.nat)[q].max()))
DROP = float(z[0] - z[-1])
st = f.build(g.G)
mesh = st.chunks()
print("%d pieces (%d solid), %d corners, %d triangles in %d meshes, %d trees, %.1f s" % (len(st.items), sum(i[5] for i in st.items), len(mesh["m_v"]), len(mesh["m_i"]) // 3, len(mesh["m_head"]), len(f.trees), time.time() - t0))

# the line people ride: the middle, or round the rocks where that's the way
d = np.zeros(len(ln.s))
for way in g.main_d:
    w = np.array(way, float)
    q = (ln.s >= w[0, 0]) & (ln.s <= w[-1, 0])
    d[q] = np.interp(ln.s[q], w[:, 0], w[:, 1])
d = blur1(d, 4)
mp = ln.p + ln.n * d[:, None]
up = lambda x, z: bilf(g.G, x, z)
line = np.stack([mp[::4, 0], up(mp[::4, 0], mp[::4, 1]), mp[::4, 1]], 1).astype(np.float32)
alts = {}
for n, a in f.alts.items():
    p = np.array(a["pts"], float)
    if len(p) < 20:
        sd = np.array(a["sd"], float)
        s = np.arange(sd[0, 0], sd[-1, 0], 0.5)
        x, z = ln.at(s, blur1(np.interp(s, sd[:, 0], sd[:, 1]), 2.0))
        p = np.stack([x, z], 1)
    alts[n] = {"v": f.PUSH.get(n, 6.0), "s0": round(float(a["s0"]), 2), "s1": round(float(a["s1"]), 2), "pts": [[round(float(x), 3), round(float(up(x, z)), 3), round(float(z), 3)] for x, z in p]}
M = g.m
starts = [("Needle's Eye", M("eye", 2)), ("The Washout", M("washout", -8)), ("Knuckles", M("knuckles", -2)), ("The Staircase", M("stairs", -9)), ("Switchblades", M("hair1", 3)), ("Old Growth", M("roots", 0)),
          ("The Slab", M("slab", -9)), ("Rattle Run", M("straight", 6)), ("The Boneyard", M("bone", -6)), ("Deadfall", M("dead", 1)), ("The Knot", M("last", -8))]
checks = [M("washout", -3), M("knuckles2", 12), M("hair1", 4), M("roots", 4), M("compress", 3), M("bone", -3), M("dead", 3), M("last", -3)]
meta = {"name": "Ten Stitches", "steep": STEEP, "even": EVEN, "slide": SLIDE, "length": round(float(ln.L), 1), "drop": round(DROP, 1), "water": g.water, "marks": {k: [round(a, 2), round(b, 2)] for k, (a, b) in g.marks.items()},
        "home_at": 2.0, "start_at": 12, "finish_at": int(ln.L - 12), "starts": [{"name": n, "s": round(float(s), 1), "kmh": 0 if n in ("Needle's Eye",) else 12} for n, s in starts],
        "checkpoints": [{"s": round(float(s), 1), "w": 7.0} for s in checks], "alts": alts, "trees": [[round(v, 3) for v in t] for t in f.trees], "pace": f.pace(), "signs": place(g, f, st, mp[::2], alts, starts, checks, 14, int(ln.L - 12) // 2 * 2 - 2)}          # (the gates stand where TrailRecords times them)
out = {"meta": json.dumps(meta), "heights": C, "dirt": dirt, "cells": cells, "delta": delta, "fdirt": np.clip(fdirt * 127.5, 0, 255).round().astype(np.uint8), "line": line}
out.update(mesh)
write(OUT + "/trail.tsm", out)
np.savez_compressed(OUT + "/look.npz", G=g.G.astype(np.float32), dirt=g.dirt, line=line, s=ln.s, p=ln.p)
import pickle
pickle.dump((st.items, ), open(OUT + "/stones.pkl", "wb"))
print("written, %.1f s" % (time.time() - t0))
