"""The line down the hill, laid the way trail builders do it: follow a set steepness across the real slope
(a side of -1 / +1 = which way along the contour), or go straight at the fall line for the chutes."""
import numpy as np
from base import *

STEEP = 330.0              # metres of big slope across the map (the Forest world itself has 50)
EVEN = 0.6                 # how evenly it's spread (0 = steepest in the middle, 1 = the same all the way down)
SLIDE = 24.0               # the whole mountain sits this far further west than the Forest world's, so the finish isn't on the map's edge (dump_noise.gd too)
START = (-196.0 - SLIDE, -176.0)
HEAD = 0.9

# name, metres, grade, side, tightest radius, wander (rad), its wavelength
# (first version, 1435 m: 13% on average, a fifth of it climbing, all bends. "More curvy and uphill instead of steep and
# downhill techy" (user, 2026-12-29). Now: always down, 22% on average, long straight pieces, a corner only to change sides)
LEGS = [
    ("gate", 34, 0.13, +1, 12, 0, 22),
    ("eye", 112, 0.16, +1, 14, 0.10, 56),
    ("washout", 50, 0.45, +1, 14, 0, 22),
    ("knuckles", 56, 0.20, +1, 14, 0, 41),
    ("knuckles2", 98, 0.16, -1, 6.5, 0.08, 60),
    ("stairs", 40, 0.41, -1, 14, 0, 22),
    ("hair1", 52, 0.16, -1, 12, 0, 30),
    ("hair2", 46, 0.17, +1, 5.0, 0, 26),
    ("hair3", 46, 0.16, -1, 5.0, 0, 30),
    ("roots", 122, 0.19, +1, 6.0, 0.10, 62),
    ("roots", 16, 0.50, +1, 9, 0, 62),            # (round into the fall line, onto the slab)
    ("slab", 32, 0.60, +1, 12, 0, 22),
    ("compress", 44, 0.18, -1, 11, 0, 22),
    ("straight", 156, 0.21, -1, 7.0, 0.04, 80),
    ("bone", 84, 0.18, -1, 16, 0, 32),
    ("pitch", 30, 0.42, -1, 14, 0, 22),
    ("turn", 22, 0.14, +1, 6.0, 0, 22),
    ("dead", 146, 0.19, +1, 18, 0.06, 80),
    ("last", 50, 0.44, +1, 14, 0, 22),
    ("out", 84, 0.14, +1, 14, 0, 45),
]


HOLD = {"slab": 5.0, "compress": 0.0}          # from this far into a leg the line runs dead straight (a leg shorter than its HOLD_TO)
HOLD_TO = {"slab": 99.0, "compress": 15.0}
SOFT = {"straight": 0.07, "out": 0.12, "knuckles": 0.10, "bone": 0.10, "roots": 0.12, "dead": 0.12, "eye": 0.12, "washout": 0.12, "stairs": 0.10, "last": 0.10, "pitch": 0.10, "knuckles2": 0.12}   # how quickly the line answers to the hill (0.35 = at once): low = long, straight, takes the bumps


EASE = {"stairs": (-3.0, 3.0, 7.0)}                          # legs whose bends are drawn straighter afterwards (from, to past the ends, metres of smoothing); the rest stays put


def ease(pts, marks):
    out = pts.copy()
    for n, (a, b, sig) in EASE.items():
        i = np.arange(len(pts)) * 0.5
        lo, hi = marks[n][0] + a, marks[n][1] + b
        w = ss(lo, lo + 6.0, i) * (1 - ss(hi - 6.0, hi, i))
        for c in (0, 1):
            out[:, c] += (blur1(pts[:, c], sig * 2.0) - pts[:, c]) * w
    return out


def big_slope(x, z):
    """(scripts/ten_stitches.gd far_height has the same shape for the hills past the map's edge)"""
    x = x + SLIDE
    far = np.minimum(np.maximum((x + z * 0.35 + 280) / 600.0 - 1.0, 0) * 0.4, 0.16)       # (it goes on down under the lake)
    u = np.clip((x + z * 0.35 + 280) / 600.0, 0, 1)
    return 1.0 - lerp(u * u * (3 - 2 * u), u, EVEN) - far


def land():
    r = lambda n: np.fromfile(OUT + "/noise_%s.raw" % n, dtype=np.float32).reshape(N, N).astype(float)
    x, z = np.meshgrid(np.arange(N) - HALF, np.arange(N) - HALF)
    return r("big") + STEEP * big_slope(x, z), r("small")


def walk(h):
    sm = blur(h, 7.0)              # (the hill as a whole: the line doesn't swerve for every hump in it)
    gz, gx = np.gradient(sm)
    p = np.array(START, float)
    hd = HEAD
    pts = [p.copy()]
    marks = {}
    L = 0.0
    ds = 0.5
    for name, length, grade, side, rmin, wig, wl in LEGS:
        a = L
        t = 0.0
        while t < length:
            g = np.array([bil(gx, *p), bil(gz, *p)])
            G = np.hypot(*g) + 1e-6
            down = np.arctan2(-g[1], -g[0])
            want = down + side * np.arccos(np.clip(grade / G, 0.0, 0.97)) + wig * np.sin(2 * np.pi * t / wl)
            if name in HOLD and HOLD[name] <= t < HOLD_TO[name]:
                want = hd
            dh = (want - hd + np.pi) % (2 * np.pi) - np.pi
            hd += np.clip(dh * (SOFT.get(name, 0.35) if t > 15 and length > 20 else 0.35), -ds / rmin, ds / rmin)
            p = p + ds * np.array([np.cos(hd), np.sin(hd)])
            pts.append(p.copy())
            t += ds
            L += ds
        marks[name] = (marks.get(name, (a,))[0], L)
    return np.array(pts), marks


class Line:
    """A centreline every 25 cm: p (x, z), t (forward), n (the rider's right), k (curvature, + = turning right)."""
    DS = 0.25

    def __init__(self, pts, sigma=2.2):
        p = np.stack([blur1(pts[:, 0], sigma), blur1(pts[:, 1], sigma)], 1)
        seg = np.hypot(*np.diff(p, axis=0).T)
        cum = np.concatenate([[0], np.cumsum(seg)])
        s = np.arange(0, cum[-1], self.DS)
        self.scale = cum[-1] / (len(pts) - 1) / 0.5
        self.p = np.stack([np.interp(s, cum, p[:, 0]), np.interp(s, cum, p[:, 1])], 1)
        self.s = s
        self._finish()

    def _finish(self):
        t = np.gradient(self.p, axis=0)
        t /= np.hypot(t[:, 0], t[:, 1])[:, None]
        self.t = t
        self.n = np.stack([-t[:, 1], t[:, 0]], 1)
        hd = np.unwrap(np.arctan2(t[:, 1], t[:, 0]))
        self.k = blur1(np.gradient(hd) / self.DS, 3)
        self.L = self.s[-1]

    def at(self, s, d=0.0):
        s = np.asarray(s, float)
        x = np.interp(s, self.s, self.p[:, 0])
        z = np.interp(s, self.s, self.p[:, 1])
        nx = np.interp(s, self.s, self.n[:, 0])
        nz = np.interp(s, self.s, self.n[:, 1])
        return x + nx * d, z + nz * d

    def dir(self, s):
        return np.interp(s, self.s, self.t[:, 0]), np.interp(s, self.s, self.t[:, 1])
