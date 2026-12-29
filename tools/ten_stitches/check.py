"""How hard is each line, by the numbers? Rolls a wheel over the finished ground and rocks and lists the worst steps.
   python3 check.py [line,line..]    (after build.py)
Then every curb on the ridden width of the main line (45 cm either side): a stone, root or log standing up more than
5 cm within a hand's width stops a wheel dead at speed."""
import json, pickle, sys, zlib, struct
import numpy as np
from base import *
from stones import Stones

look = np.load(OUT + "/look.npz")
G = look["G"].astype(float)
st = Stones(lambda x, z: bilf(G, x, z), lambda x, z: bilf(look["dirt"], x, z))
st.items = pickle.load(open(OUT + "/stones.pkl", "rb"))[0]
raw = open(OUT + "/trail.tsm", "rb").read()
body = zlib.decompress(raw[12:])
n = struct.unpack("<I", body[:4])[0]
k = struct.unpack("<I", body[4 + n:8 + n])[0]
meta = json.loads(body[8 + n:8 + n + k])
marks = meta["marks"]
want = sys.argv[1].split(",") if len(sys.argv) > 1 else []
lines = {"main": (0.0, look["line"][:, [0, 2]])}
for a, v in meta["alts"].items():
    lines[a] = (v["s0"], np.array(v["pts"])[:, [0, 2]], v["s1"])
R = 0.365
STEP = 0.05


def tops(x, z):
    """Highest solid thing at points along a line (each point: every triangle over it)."""
    h = bilf(G, x, z)
    for kind, P, F, N_, C, solid in st.items:
        if not solid:
            continue
        q = (x >= P[:, 0].min()) & (x <= P[:, 0].max()) & (z >= P[:, 2].min()) & (z <= P[:, 2].max())
        if not q.any():
            continue
        px, pz = x[q][:, None], z[q][:, None]
        a, b, c = P[F[:, 0]], P[F[:, 1]], P[F[:, 2]]
        den = (b[:, 2] - c[:, 2]) * (a[:, 0] - c[:, 0]) + (c[:, 0] - b[:, 0]) * (a[:, 2] - c[:, 2])
        den = np.where(np.abs(den) < 1e-9, np.inf, den)
        w0 = ((b[:, 2] - c[:, 2]) * (px - c[:, 0]) + (c[:, 0] - b[:, 0]) * (pz - c[:, 2])) / den
        w1 = ((c[:, 2] - a[:, 2]) * (px - c[:, 0]) + (a[:, 0] - c[:, 0]) * (pz - c[:, 2])) / den
        w2 = 1 - w0 - w1
        y = np.where((w0 >= -1e-6) & (w1 >= -1e-6) & (w2 >= -1e-6), w0 * a[:, 1] + w1 * b[:, 1] + w2 * c[:, 1], -1e9).max(1)
        h[q] = np.maximum(h[q], y)
    return h


def tops_of(item, x, z):
    keep, st.items = st.items, [item]
    y = float(tops(np.array([x]), np.array([z]))[0])
    st.items = keep
    return y


for name, v in lines.items():
    if want and name not in want:
        continue
    p = v[1]
    seg = np.hypot(*np.diff(p, axis=0).T)
    cum = np.concatenate([[0], np.cumsum(seg)])
    u = np.arange(0, cum[-1], STEP)
    x, z = np.interp(u, cum, p[:, 0]), np.interp(u, cum, p[:, 1])
    h = tops(x.copy(), z.copy())
    # where a wheel's middle goes: the highest the tyre is pushed by anything under it
    r = int(R / STEP)
    off = np.arange(-r, r + 1) * STEP
    arc = np.sqrt(np.maximum(R * R - off * off, 0))
    pad = np.pad(h, r, mode="edge")
    axle = np.max([pad[i:i + len(h)] + arc[i] for i in range(2 * r + 1)], axis=0)
    base = blur1(axle, 1.6 / STEP)
    # a step = how much the axle climbs over the trail's own slope within 35 cm
    q = int(0.35 / STEP)
    rel = axle - base
    up = np.concatenate([rel[q:] - rel[:-q], np.zeros(q)])
    order = np.argsort(-up)
    got = []
    for i in order:
        if up[i] < 0.13 or len(got) >= 14:
            break
        if all(abs(i - j) > 1.0 / STEP for j in got):
            got.append(i)
    where = lambda i: next((m + "+%.1f" % (sv - a) for m, (a, b) in marks.items() for sv in [v[0] + u[i] if name == "main" else v[0] + (v[2] - v[0]) * u[i] / cum[-1]] if a <= sv < b), "?")
    print("%-8s %6.0f m  axle roughness %.3f m   steps over 13 cm: %s" % (name, cum[-1], np.sqrt((rel ** 2).mean()), ", ".join("%s %.0fcm" % (where(i), up[i] * 100) for i in sorted(got))))


if not want or "main" in want:
    p = look["line"][:, [0, 2]]
    i = np.arange(len(p))
    s = np.arange(4.0, len(p) - 6.0, 0.04)
    x, z = np.interp(s, i, p[:, 0]), np.interp(s, i, p[:, 1])
    tx, tz = blur1(np.gradient(x), 10), blur1(np.gradient(z), 10)
    l = np.hypot(tx, tz)
    got = {}
    for o in (-0.45, -0.3, -0.15, 0.0, 0.15, 0.3, 0.45):
        a, b = x - tz / l * o, z + tx / l * o
        top = tops(a.copy(), b.copy())
        fall = blur1(top, 1.2 / 0.04)                   # the trail's own slope here
        rise = (top[4:] - top[:-4]) - (fall[4:] - fall[:-4])
        for k in np.nonzero(rise > 0.05)[0]:
            q = round(float(s[k]) * 2) / 2
            if rise[k] > got.get(q, (0.0,))[0]:
                on = [i for i in st.items if i[5] and i[1][:, 0].min() < a[k + 4] < i[1][:, 0].max() and i[1][:, 2].min() < b[k + 4] < i[1][:, 2].max()]
                e = max(on, key=lambda i: tops_of(i, a[k + 4], b[k + 4]), default=None)
                got[q] = (float(rise[k]), o, e[0] + " %.1fx%.1f" % tuple(np.ptp(e[1], axis=0)[[0, 2]]) if e else "ground")
    name = lambda v: next((m + "+%.1f" % (v - a) for m, (a, b) in marks.items() if a <= v < b), "?")
    print("curbs over 5 cm on the ridden width: %d %s" % (len(got), ", ".join("%s %.0fcm %+.2f %s" % (name(k), v[0] * 100, v[1], v[2]) for k, v in sorted(got.items(), key=lambda e: -e[1][0])[:24])))
