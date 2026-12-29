"""Where every rock, root, log and tree of Ten Stitches goes. Hand-placed first, then the small stuff between."""
import numpy as np
from base import *
from stones import Stones
from trail import n1, n2, n3, BARE


class Features:
    def __init__(self, g):
        self.t = g
        self.ln = g.line
        self.rng = np.random.default_rng(77)
        self.trees = []                  # x, z, height
        self.alts = {}                   # name -> {s0, s1, pts, ...}
        self.posts = []
        self.keep = []                   # (x, z, r): nothing scattered here

    m = lambda self, *a, **k: self.t.m(*a, **k)

    def low(self, s):
        """+1 / -1: which side the hill falls away to."""
        return -1.0 if np.interp(s, self.ln.s, self.t.side) > 0 else 1.0

    # what the wheels get on the way everyone rides (user, 2026-12-29: "the bike just loses all handling throughout those
    # zones"): nothing stands more than TREAD out of the ground within half a metre of it; the size grows from there out
    TREAD = 0.022

    def ways(self):
        """The ridden line: the middle, or where it goes round something: lists of (s, d)."""
        m = self.m
        L = self.low(m("knuckles", 14))
        self.way_k = [(m("knuckles", 0), 0), (m("knuckles", 12), 0.40 * L), (m("knuckles", 26), 0)]
        L = self.low(m("bone", 30))
        self.way_b = [(m("bone", 2), 0), (m("bone", 12), 0.70 * L), (m("bone", 30), 0.55 * L), (m("bone", 46), 0.75 * L), (m("bone", 58), 0)]
        self.t.main_d += [self.way_k, self.way_b]
        for k in (36, 70):                   # beside the doubles
            self.t.main_d.append([(m("straight", k), 0), (m("straight", k + 8), -0.6), (m("straight", k + 19), -0.6), (m("straight", k + 27), 0)])
        c = m("dead", self.t.CREEK)
        self.t.main_d.append([(c - 9, 0), (c - 5, 0.45 * self.low(c)), (c + 5, 0.45 * self.low(c)), (c + 9, 0)])
        d = np.zeros(len(self.ln.s))
        for way in self.t.main_d:
            w = np.array(way, float)
            q = (self.ln.s >= w[0, 0]) & (self.ln.s <= w[-1, 0])
            d[q] = np.interp(self.ln.s[q], w[:, 0], w[:, 1])
        self.rode = (self.ln.p + self.ln.n * blur1(d, 4)[:, None])[::2]

    def cap(self, x, z, r=0.0):
        """How far a thing at (x, z), reaching `r` towards the ridden line, may stand out of the ground there."""
        x, z = np.atleast_1d(x).astype(float), np.atleast_1d(z).astype(float)
        e = np.array([np.hypot(self.rode[:, 0] - a, self.rode[:, 1] - b).min() for a, b in zip(x, z)]) - r
        return self.TREAD + 0.22 * ss(0.5, 1.0, e) + 4.0 * ss(0.95, 1.5, e)

    def yaw(self, s, off=0.0):
        """For a rock whose long side (x) lies along the trail."""
        tx, tz = self.ln.dir(s)
        return -np.arctan2(tz, tx) + off

    def rk(self, s, d, along, across, h, yaw=None, round=False, **k):
        x, z = self.ln.at(s, d)
        top = float(self.cap(x, z, across * 0.85)[0])
        if h > top:
            h = top
        if h < 0.06:                      # bedded in: it lies with the ground, no edge standing up
            k["bed"], k["flat"] = True, 1.0
        if not round:
            if along > 0.72 and h > 0.3 and k.get("flat", 0.8) < 0.9:            # a boulder, not a broken block: weathered
                k = {q: v for q, v in k.items() if q in ("flat", "tilt", "moss", "tone", "deep", "solid")}
                return self.st.rock(float(x), float(z), along, across, h, yaw=self.yaw(s, self.rng.uniform(-0.35, 0.35) if yaw is None else yaw), cuts=13, sharp=30, detail=3 if along > 1.0 else 2, **k)
            k = {q: v for q, v in k.items() if q in ("flat", "tilt", "moss", "tone", "deep", "square", "bevels", "lean", "jit", "solid", "bed")}
            return self.st.broken(float(x), float(z), along * 1.06, across * 1.06, h, yaw=self.yaw(s, self.rng.uniform(-0.35, 0.35) if yaw is None else yaw), **k)
        return self.st.rock(float(x), float(z), along, across, h, yaw=self.yaw(s, self.rng.uniform(-0.35, 0.35) if yaw is None else yaw), **k)

    def lip(self, s, d, along, across, proud=0.02, yaw=0.0, moss=0.2, deep=None, run=0.4):
        """The stone at the top of a step at `s` (`run` = the step's own, trail.py ledge): flush with the trail where you
        come onto it, its far edge the drop. It never stands up out of the ground it lies in: a curb there stops a wheel dead."""
        s = s - (run * 0.5 - 0.2)                      # (where the ground starts to fall)
        c = s - along * 0.78
        tx, tz = self.ln.dir(c)
        x, z = self.ln.at(c, d)
        u, v = np.meshgrid(np.linspace(-1.05, 0.72, 10) * along, np.linspace(-1, 1, 9) * across)
        u, v = u.ravel(), v.ravel()
        g = self.st.g(x + tx * u - tz * v, z + tz * u + tx * v)
        A = np.stack([np.ones(len(u)), u, v], 1)
        k = np.linalg.lstsq(A, g, rcond=None)[0]
        k[0] -= max(float((A @ k - g).max()) - 0.008, 0.0)
        return self.st.broken(float(x), float(z), along, across, min(proud, 0.012), yaw=self.yaw(c, yaw), flat=1.0, square=1.0, bevels=1, jit=0.0, moss=moss,
                              deep=0.4 if deep is None else deep, plane=(k[1] * tx - k[2] * tz, k[1] * tz + k[2] * tx, k[0]))

    def tree(self, s, d, h=17.0, least=1.65):
        d = float(np.copysign(max(abs(d), least), d))
        x, z = self.ln.at(s, d)
        self.trees.append((float(x), float(z), h))
        self.keep.append((float(x), float(z), 0.5))

    # ------------------------------------------------------------------ before the ground is final
    def lines(self):
        """The other ways down (ground only), before the rocks go in."""
        t = self.t
        ln = self.ln
        m = self.m
        w = lambda pts: [tuple(float(v) for v in ln.at(s, d)) for s, d in pts]
        self.w = w
        L = self.low(m("washout", 20))
        # the rib beside the washed-out gutter: smooth, narrow, two trees to thread
        a = m("washout", 3)
        self.rib = -L
        self.alt("rib", [(a, 0), (a + 4, -0.9 * L), (a + 8, -1.95 * L), (a + 16, -2.35 * L), (a + 26, -2.2 * L), (a + 34, -1.5 * L), (a + 39, -0.5 * L), (a + 42, 0)], width=0.75, worn=0.05, rough=0.012, camber=0.2)
        # beside the stairs: loose, steep, tight at both ends
        L = self.low(m("stairs", 16))
        a = m("stairs", 0)
        self.stairs_side = -L
        self.alt("goat", [(a - 1, 0), (a + 3, -1.4 * L), (a + 7, -2.75 * L), (a + 15, -3.1 * L), (a + 25, -2.95 * L), (a + 32, -2.2 * L), (a + 37, -0.6 * L), (a + 39, 0)], width=0.8, worn=0.12, rough=0.016, camber=0.1)
        # the inside of the third switchback, straight down
        k = float(np.interp(m("hair3", 3), ln.s, ln.k))
        q = np.sign(k)
        self.cut_side = q
        a = m("hair2", -5.5, True)
        b = m("hair3", 9.5)
        self.alt("cut", [(a - 1.5, 0), (a + 1.4, 0.55 * q), (a + 3.4, 1.7 * q), (b - 3.6, 1.6 * q), (b - 1.6, 0.6 * q), (b + 1, 0)], width=0.8, worn=0.1, rough=0.014, camber=0.0, smooth=1.1)
        # along the top of the root bank, then down through it
        L = self.low(m("roots", 88))
        a = m("roots", 74)
        self.high_side = -L
        self.alt("high", [(a, 0), (a + 4, -0.9 * L), (a + 9, -2.0 * L), (a + 17, -2.3 * L), (a + 23, -1.6 * L), (a + 28, -0.3 * L), (a + 30, 0)], width=0.7, worn=0.07, rough=0.015, camber=0.45)

    def alt(self, name, sd, shape=True, **k):
        pts = self.w(sd)
        rec = {"s0": sd[0][0], "s1": sd[-1][0], "sd": sd, "pts": pts}
        if shape:
            ln = self.t.path(pts, **k)
            rec["pts"] = [tuple(p) for p in ln.p[::2]]
        self.alts[name] = rec

    def press(self, s0, s1, d0, d1, depth, soft=0.5):
        """Push the ground down under a slab so the two never fight for the same place."""
        t = self.t
        q = (t.S >= s0) & (t.S <= s1) & t.near & (t.D >= d0) & (t.D <= d1)
        w = ss(0, soft, t.S[q] - s0) * ss(0, soft, s1 - t.S[q]) * ss(0, soft, t.D[q] - d0) * ss(0, soft, d1 - t.D[q])
        t.F[q] -= depth * w

    def ground(self):
        self.lines()
        t = self.t
        self.F0 = t.F.copy()
        sl = t.slab
        self.press(sl["a"] + 3.4, sl["flat"] - 6.6, -2.7, 2.7, 0.13, 0.8)

    # ------------------------------------------------------------------ rocks and wood
    def build(self, G):
        t = self.t
        self.st = Stones(lambda x, z: bilf(G, x, z), lambda x, z: bilf(t.dirt, x, z))
        self.G = G
        self.ways()
        self.st.cap = self.cap
        if BARE:
            self.top()
            return self.st
        for n, q in (("roots", 104), ("eye", 90), ("knuckles2", 82), ("hair2", 25), ("hair3", 26)):
            for d in (-0.7, 0.0, 0.7):
                x, z = self.ln.at(self.m(n, q) - 0.75, d)
                self.st.clear.append((float(x), float(z), 0.95))
        for f in (self.top, self.eye, self.washout, self.knuckles, self.stairs, self.blades, self.roots, self.slab, self.rattle, self.bone, self.dead, self.knot):
            f()
        self.small()
        return self.st

    def causeway(self, sd, tops, r=0.8, step=0.85, jit=0.05, across=0.75, **k):
        """Flat-topped blocks shoulder to shoulder: a raised line. tops: (s, height over the ground)."""
        sd = np.array(sd, float)
        tp = np.array(tops, float)
        s = sd[0, 0]
        while s <= sd[-1, 0]:
            d = np.interp(s, sd[:, 0], sd[:, 1])
            h = np.interp(s, tp[:, 0], tp[:, 1]) + self.rng.normal(0, jit)
            q = r * self.rng.uniform(0.85, 1.2)
            self.rk(s, d + self.rng.normal(0, 0.08), q, q * across * self.rng.uniform(0.9, 1.25), max(h, 0.04), flat=1.0, tilt=1.0, moss=0.25, jit=0.03, bevels=3, **k)
            s += step * self.rng.uniform(0.85, 1.15)

    def garden(self, s0, s1, half, lines, sizes, tall, clear=0.5, low=(0.03, 0.10), fill=0.75, tries=900, sharp=20, moss=0.45, flat=0.8, sink=0.0):
        """Rocks packed over the trail. `lines`: ways through as (s, d) lists: within `clear` m of one, tops stay between
        `low` heights; further off they grow to `tall`."""
        lines = [np.array(l, float) for l in lines]
        put = []
        for _ in range(tries):
            s = self.rng.uniform(s0, s1)
            hw = float(np.interp(s, [s0, s0 + 2.5, s1 - 2.5, s1], [half * 0.7, half, half, half * 0.7]))
            d = self.rng.uniform(-hw, hw)
            r = float(np.clip(np.exp(self.rng.normal(np.log(sizes[0]), 0.45)), sizes[0] * 0.5, sizes[1]))
            x, z = self.ln.at(s, d)
            if any((x - a) ** 2 + (z - b) ** 2 < (fill * (r + c)) ** 2 for a, b, c in put):
                continue
            if self.cap(x, z, r * 0.85)[0] < 0.06 and r > 0.42:          # (small plates follow the humps, big ones bridge them)
                r = 0.42
            off = min([abs(d - float(np.interp(s, l[:, 0], l[:, 1]))) if l[0, 0] - 1 <= s <= l[-1, 0] + 1 else 9.0 for l in lines] + [9.0])
            k = float(ss(clear, clear + 1.0, off + r * 0.0 - r * 0.45))
            ends = float(ss(0, 2.5, min(s - s0, s1 - s)) * 0.6 + 0.4)
            h = lerp(self.rng.uniform(*low), self.rng.uniform(0.45, 1.0) * tall * min(1.0, r / sizes[0] * 0.8), k) * ends
            h = min(h, float(self.cap(x, z, r * 0.85)[0]))
            low_one = h < 0.06
            put.append((float(x), float(z), r))
            self.st.broken(float(x), float(z), r * 1.08, r * self.rng.uniform(0.6, 1.0), h, flat=1.0 if low_one else (flat if k < 0.5 else self.rng.uniform(0.3, 0.9)), moss=moss * (0.4 if low_one else 1.0), tilt=1.0 if low_one else (0.9 if k < 0.5 else 0.7), lean=(0, 0) if k < 0.5 or low_one else tuple(self.rng.normal(0, 0.16, 2)), jit=0.05, bed=low_one)
        return put

    def pave(self, way, s0, s1, half=0.75, r=(0.2, 0.42), proud=(0.003, 0.02), fill=0.86, tries=600):
        """Worn flat rock underfoot along a way through: what makes a rock garden rideable at speed."""
        w = np.array(way, float)
        put = []
        for _ in range(tries):
            s = self.rng.uniform(s0, s1)
            d = float(np.interp(s, w[:, 0], w[:, 1])) + self.rng.uniform(-half, half)
            q = self.rng.uniform(*r)
            x, z = self.ln.at(s, d)
            if any((x - a) ** 2 + (z - b) ** 2 < (fill * (q + c)) ** 2 for a, b, c in put):
                continue
            put.append((float(x), float(z), q))
            self.rk(s, d, q, q * self.rng.uniform(0.75, 1.0), self.rng.uniform(*proud), flat=1.0, moss=0.08)

    def web(self, s, d_tree, reach, count, r=(0.045, 0.08), spread=1.1, proud=0.66, tree=None, back=0.35):
        """The roots of a tree standing at (s, d_tree), run out over the trail."""
        d_tree = float(np.copysign(max(abs(d_tree), 1.7), d_tree))
        x0, z0 = self.ln.at(s, d_tree)
        if tree:
            self.trees.append((float(x0), float(z0), tree))
            self.keep.append((float(x0), float(z0), 0.6))
        sg = -np.sign(d_tree)
        for i in range(count):
            u = (i + self.rng.uniform(0.2, 0.8)) / count * 2 - 1
            ds = u * spread * reach + self.rng.normal(0, 0.2)
            dd = d_tree + sg * reach * self.rng.uniform(0.75, 1.1) * (1 - 0.35 * abs(u))
            x1, z1 = self.ln.at(s + ds, dd)
            f = back * self.rng.uniform(0.6, 1.4)
            a = np.hypot(x1 - x0, z1 - z0)
            xs, zs = x0 + (x1 - x0) / a * f, z0 + (z1 - z0) / a * f
            q = self.rng.uniform(*r)
            self.st.root(xs, zs, x1, z1, q, proud=proud * self.rng.uniform(0.8, 1.15), wig=0.10 + 0.05 * reach)
            for _ in range(int(self.rng.integers(0, 3))):
                k = self.rng.uniform(0.2, 0.65)
                bx, bz = lerp(xs, x1, k), lerp(zs, z1, k)
                an = np.arctan2(z1 - zs, x1 - xs) + self.rng.choice([-1, 1]) * self.rng.uniform(0.45, 0.95)
                l = a * self.rng.uniform(0.35, 0.6)
                self.st.root(bx, bz, bx + np.cos(an) * l, bz + np.sin(an) * l, q * 0.65, proud=proud, wig=0.08)

    def cross(self, s, ang, r=0.05, half=1.3, proud=0.6, d=0.0):
        """One root right across the trail; ang = how far from square (rad)."""
        x0, z0 = self.ln.at(s - np.tan(ang) * half, d - half)
        x1, z1 = self.ln.at(s + np.tan(ang) * half, d + half)
        if self.rng.random() < 0.5:
            x0, z0, x1, z1 = x1, z1, x0, z0
        self.st.root(float(x0), float(z0), float(x1), float(z1), r, proud=proud, wig=0.13, dip=self.rng.random() < 0.6)

    # ---- the top
    def top(self):
        rk = self.rk
        for s, d, a, b, h in [(3, -4.4, 1.9, 1.3, 1.1), (6.5, -5.6, 1.2, 1.4, 0.8), (1.5, 4.8, 1.5, 1.1, 0.7), (9, 4.3, 1.1, 0.8, 0.5), (-1.5, -2.9, 0.9, 0.7, 0.4), (13, -3.4, 0.8, 0.6, 0.35), (17.5, 2.9, 1.4, 1.0, 0.75), (25, -2.6, 0.9, 0.7, 0.45)]:
            rk(max(s, 0.1), d, a, b, h, flat=0.75, moss=0.6)
        for s, d in [(14.5, 0.3), (20.4, -0.4), (21.2, 0.5), (29.8, 0.1), (31.0, -0.5)]:
            rk(s, d, 0.5, 0.42, 0.045, flat=1.0)
        self.tree(12, 5.2, 19)
        self.tree(19, -3.7, 21)
        self.tree(27.5, 2.7, 17)

    # ---- 1 Needle's Eye
    def eye(self):
        m = lambda q: self.m("eye", q)
        rk = self.rk
        for s, d, h in [(9, 1.7, 19), (11.5, -1.8, 16), (18.6, -1.7, 21), (21.5, 1.8, 18), (29.5, 1.7, 20), (33, -1.8, 16), (41, -2.0, 22), (75.5, 1.9, 21), (78.0, -1.9, 17), (86, 2.0, 18), (98, -1.8, 20), (101, 1.9, 17), (108, 2.1, 21)]:
            self.tree(m(s), d, h)
        self.web(m(18.6), -1.7, 2.7, 5)
        self.web(m(29.5), 1.7, 2.9, 6)
        for q, an in [(24.0, 0.3), (27.0, -0.25), (37.0, 0.2)]:
            self.cross(m(q), an, self.rng.uniform(0.04, 0.065))
        # off-camber, over a buried ledge
        self.pave([(m(30), 0), (m(48), 0)], m(33), m(39.5), 0.7)
        self.pave([(m(41), 0), (m(48), 0)], m(42.0), m(46.0), 0.7)
        # the eye: one boulder the frost split in two, a bar's width and a bit
        self.st.rock(*[float(v) for v in self.ln.at(m(54.0), 2.28)], 1.75, 1.3, 2.35, yaw=self.yaw(m(54), 0.06), tilt=0.1, flat=0.35, cuts=7, moss=0.75, detail=3, seed=4001, deep=1.7)
        self.st.rock(*[float(v) for v in self.ln.at(m(54.6), -2.26)], 1.65, 1.25, 1.75, yaw=self.yaw(m(54), -0.08), tilt=0.1, flat=0.5, cuts=7, moss=0.75, detail=3, seed=4002, deep=1.5)
        rk(m(57.4), 2.6, 0.7, 0.55, 0.5)
        rk(m(51.2), -2.6, 0.65, 0.6, 0.45)
        self.pave([(m(50), 0), (m(60), 0)], m(52), m(57), 0.65)
        # over the rock lip
        for d in (-0.75, 0.05, 0.8):
            self.lip(m(90.0) - 0.25 * d, d, 0.55, 0.52, 0.01, run=0.8)
        self.web(m(98), -1.8, 2.9, 6)
        for q, an in [(94.5, 0.3), (103.5, -0.3)]:
            self.cross(m(q), an, self.rng.uniform(0.04, 0.06))
        for s, d in [(67, 1.5), (83, -1.5), (91, 1.6)]:
            rk(m(s), d, 0.45, 0.35, 0.22)

    # ---- 2 The Washout
    def washout(self):
        m = lambda q: self.m("washout", q)
        L = self.low(m(22))
        rk = self.rk
        # what the rain left standing in the gutter
        r = self.rng
        self.pave([(m(0), 0), (m(50), 0)], m(3), m(45), 0.95, r=(0.13, 0.34), proud=(0.004, 0.02), fill=1.25, tries=420)
        for q, d, a, b, sk in [(11.0, 0.1, 0.5, 0.9, 0.4), (21.0, -0.25, 0.55, 0.75, -0.3), (21.0, 0.85, 0.45, 0.4, -0.3), (32.0, 0.2, 0.5, 0.8, 0.25)]:
            self.lip(m(q) + sk * d, d, a, b, 0.006, moss=0.1, run=1.45)
        for s, d, a, b, h in [(24, -1.4, 0.5, 0.4, 0.25), (14, 1.4, 0.5, 0.35, 0.25), (36, 1.5, 0.5, 0.4, 0.25)]:
            rk(m(s), d * L, a, b, h, flat=0.6, moss=0.1)
        # the rib's two trees, the bank's cut roots hanging over the gutter
        self.tree(m(16.0), -3.3 * L, 20)
        self.tree(m(22.5), -1.35 * L, 18, least=1.35)
        self.tree(m(31.5), -3.2 * L, 22)
        self.tree(m(6), 2.4 * L, 19)
        self.tree(m(28), 2.6 * L, 21)
        for s, d, h in [(10.5, 2.2, 0.6), (19, 2.3, 0.8), (36, 2.5, 0.7), (43, -2.7, 0.5), (43, 2.5, 0.6)]:
            rk(m(s), d * L, 0.8, 0.6, h, moss=0.55)

    # ---- 3 Knuckles
    def knuckles(self):
        m = lambda q: self.m("knuckles", q)
        L = self.low(m(14))
        rk = self.rk
        # bedrock across the trail. Straight through on what the tyres have worn flat, or along the knuckles on the high side
        lo = self.way_k
        top = [(m(1), 0), (m(5), -0.7 * L), (m(8.5), -1.15 * L), (m(16.5), -1.15 * L), (m(21), -0.6 * L), (m(25), 0)]
        self.alt("fists", top, shape=False)
        self.causeway([(m(6), -0.85 * L), (m(8.5), -1.15 * L), (m(16.5), -1.15 * L), (m(19), -0.9 * L)], [(m(6), 0.04), (m(8.5), 0.17), (m(11), 0.24), (m(12.6), 0.12), (m(14.6), 0.24), (m(17), 0.16), (m(19), 0.04)], r=0.62, step=0.72, jit=0.012, across=0.7)
        self.pave(lo, m(2.5), m(24), 0.85, tries=900)
        self.garden(m(3.0), m(24), 1.9, [lo, top], (0.27, 0.6), 0.36, clear=0.75, low=(0.004, 0.022), fill=0.78, tries=700)
        for s, d, a, h in [(6, 2.7, 0.9, 0.8), (11.6, 2.6, 0.7, 0.55), (17.5, 2.8, 1.0, 0.9), (5, -2.7, 0.8, 0.7), (11, -2.9, 1.2, 1.2), (18.5, -2.7, 0.9, 0.75), (23, 2.7, 0.8, 0.5)]:
            rk(m(s), d * L, a, a * 0.75, h, moss=0.7)
        # the off-camber after it, bare rock coming through
        self.pave([(m(28), 0), (m(42), 0)], m(29), m(33), 0.7)
        self.pave([(m(28), 0), (m(44), 0)], m(37), m(40.5), 0.7)
        for q, an in [(35.0, -0.3), (43.0, 0.25)]:
            self.cross(m(q), an, 0.05)
        for s, d, h in [(27.5, -1.9, 20), (38, 1.8, 18), (46, -2.4, 21)]:
            self.tree(m(s), d * L, h)
        # the pump line: clean, a few stones pushed to its edges
        m2 = lambda q: self.m("knuckles2", q)
        for s, d, h in [(34, -2.0, 19), (47, 2.1, 21), (63, -2.0, 18), (72, 1.8, 20), (76, -1.8, 17), (90, 1.9, 21)]:
            self.tree(m2(s), d, h)
        for s, d, a, h in [(12, 2.9, 0.9, 0.7), (30, 1.7, 0.45, 0.25), (52, -1.7, 0.4, 0.2), (68, 1.7, 0.6, 0.4), (88, -1.8, 0.6, 0.35)]:
            rk(m2(s), d, a, a * 0.8, h, flat=0.6)
        for d, wd in [(-0.5, 0.6), (0.55, 0.5)]:
            self.lip(m2(82) + 0.25 * d, d, 0.55, wd, 0.01, run=0.8)
        for q, an in [(74.0, 0.25), (77.5, -0.2), (90.0, -0.25)]:
            self.cross(m2(q), an, self.rng.uniform(0.04, 0.06))

    # ---- 4 The Staircase
    def stairs(self):
        m = lambda q: self.m("stairs", q)
        L = self.low(m(16))
        r = self.rng
        for i, (a, h, sk) in enumerate(self.t.STAIRS):
            # two or three slabs to a step, no two the same
            cuts = [(-0.85, 0.6), (0.35, 0.75)] if i % 3 == 1 else ([(-0.95, 0.5), (0.0, 0.52), (0.95, 0.5)] if i % 3 == 0 else [(-0.4, 0.85), (0.85, 0.55)])
            for d, wd in cuts:
                self.lip(m(a) + sk * d + r.normal(0, 0.02), d + r.normal(0, 0.04), r.uniform(0.5, 0.75), wd, r.uniform(0.006, 0.02), yaw=r.normal(sk * 0.6, 0.05), moss=0.25, run=0.65)
        # blocks that came off them
        for s, d, a, h in [(5.4, 1.0, 0.24, 0.1), (7.8, -0.9, 0.3, 0.13), (10.9, 0.5, 0.35, 0.08), (11.6, -0.45, 0.3, 0.07), (14.4, -1.0, 0.26, 0.14), (17.6, 0.3, 0.32, 0.08), (18.6, -0.6, 0.35, 0.09), (24.6, 0.55, 0.4, 0.09), (25.6, -0.4, 0.33, 0.08), (30.0, 0.2, 0.4, 0.07), (31.2, -0.7, 0.3, 0.1)]:
            self.rk(m(s), d, a, a * 0.8, h, moss=0.1)
        for s, d, a, h in [(2.5, 2.2, 0.9, 0.9), (9, 2.3, 1.1, 1.2), (15, 2.4, 1.0, 0.9), (21, 2.3, 1.2, 1.35), (28.5, 2.4, 0.9, 0.8), (35, 2.3, 1.0, 0.7), (11.5, -1.85, 0.5, 0.5), (19.0, -1.9, 0.5, 0.6), (27.0, -1.85, 0.45, 0.5)]:
            self.rk(m(s), d * L, a, a * 0.75, h, moss=0.7)
        self.tree(m(5), -4.1 * L, 21)
        self.tree(m(12.2), -4.2 * L, 18)
        self.tree(m(20.5), -4.05 * L, 22)
        self.tree(m(31.0), 3.6 * L, 20)

    # ---- 5 Switchblades
    def blades(self):
        r = self.rng
        for name in ("hair1", "hair2", "hair3"):
            a, b = self.t.marks[name]
            L = self.low((a + b) / 2)
            for s, d in [(0.30, -1.5), (0.52, 1.6), (0.72, -1.7)]:
                self.tree(self.m(name, s), d * L, r.uniform(16, 22))
        h1 = lambda q: self.m("hair1", q)
        self.pave([(h1(0), 0), (h1(40), 0)], h1(15), h1(21), 0.7)
        self.pave([(h1(0), 0), (h1(40), 0)], h1(24), h1(27.5), 0.7)
        for q, an in [(30, 0.2), (33.2, -0.3)]:
            self.cross(h1(q), an, r.uniform(0.04, 0.065))
        for name, at in (("hair2", 25), ("hair3", 26)):
            for d in (-0.55, 0.25, 0.85):
                self.lip(self.m(name, at) + (0.2 if at == 25 else -0.25) * d, d, 0.45, 0.42, 0.01, run=0.8)
        for q, an in [(18.0, 0.25), (30.5, 0.15)]:
            self.cross(self.m("hair2", q), an, 0.05)
        for q, an in [(18.5, -0.2), (31.0, -0.25)]:
            self.cross(self.m("hair3", q), an, 0.05)
        # the cut: a rock to come off, blocks either side
        q = self.cut_side
        c = self.alts["cut"]["pts"]
        k = len(c) // 2
        (x0, z0), (x1, z1) = c[k - 3], c[k + 3]
        yaw = -np.arctan2(z1 - z0, x1 - x0)
        mx, mz = c[k]
        self.st.broken(mx, mz, 0.8, 0.7, min(0.10, float(self.cap(mx, mz, 0.7)[0])), yaw=yaw, flat=1.0, tilt=0.6, square=1.0, bevels=2, jit=0.02, moss=0.1)
        nx, nz = -(z1 - z0), (x1 - x0)
        e = np.hypot(nx, nz)
        for sd, a, h in [(1.45, 0.6, 0.6), (-1.5, 0.7, 0.75)]:
            bx, bz = mx + nx / e * sd, mz + nz / e * sd
            if self.cap(bx, bz, a)[0] > h:                    # (not where it would stand in the corner everyone else takes)
                self.st.broken(bx, bz, a, a * 0.8, h, moss=0.6)

    # ---- 6 Old Growth
    def roots(self):
        m = lambda q: self.m("roots", q)
        r = self.rng
        L = self.low(m(40))
        # the big trees, and their feet all over the trail
        for s, d, reach, n, h in [(20, 1.9, 3.3, 9, 29), (28, -1.8, 3.3, 10, 28), (42, 1.95, 3.2, 8, 26), (50, -1.9, 3.2, 8, 27), (80, 1.9, 3.3, 9, 28), (89, -3.6, 4.2, 9, 30), (95, 1.9, 3.3, 9, 27), (112, -1.9, 3.4, 9, 29), (121, 1.9, 3.3, 9, 27)]:
            self.web(m(s), d * L, reach, n, r=(0.05, 0.095), tree=h, back=0.5)
        for q in [24.4, 33.0, 46.0, 77.5, 85.2, 92.5, 109.6, 117.4]:
            self.cross(m(q), r.uniform(-0.35, 0.35), r.uniform(0.045, 0.08))
        for s, d, h in [(57, 2.1, 22), (70, -2.8, 23), (101.5, 1.8, 20), (106, -1.8, 19), (128, -2.4, 24)]:
            self.tree(m(s), d * L, h)
        for s, d, a, h in [(54.5, 1.9, 0.7, 0.45), (74, -1.8, 0.5, 0.3), (126.0, 2.3, 0.9, 0.7), (18, -2.8, 1.1, 0.9)]:
            self.rk(m(s), d * L, a, a * 0.8, h, moss=0.85, flat=0.6)
        for d, wd in [(-0.55, 0.6), (0.5, 0.55)]:
            self.lip(m(104) - 0.25 * d, d, 0.45, wd, 0.01, yaw=-0.25, run=0.8)
        # one down for years, sawn through where the trail goes
        for sg in (-1, 1):
            x0, z0 = self.ln.at(m(62.4), 1.85 * sg)
            x1, z1 = self.ln.at(m(62.4 + 1.6 * sg), 7.6 * sg)
            self.st.log(float(x0), float(z0), float(x1), float(z1), 0.36 if sg < 0 else 0.42, 0.30 if sg < 0 else 0.5, moss=0.95, branches=2 if sg < 0 else 0)

    # ---- 7 The Slab
    def slab(self):
        sl = self.t.slab
        F0 = self.F0
        fn = lambda u, v: self.ln.at(u, v)
        a, b = sl["a"] + 2.6, sl["flat"] - 5.6
        ed = lambda u, v: np.minimum(np.minimum(u - a, b - u) * 0.8, 2.95 + 0.6 * n1(u, np.sign(v) * 7.0, 0.38) + 0.3 * n2(u, np.sign(v) * 3.0, 1.1) - np.abs(v)) + 0.18 * n2(u, v, 0.9)

        def top(x, z, u, v):
            h = bilf(F0, x, z) + 0.012 + (0.038 + 0.055 * n1(x, z, 0.33) + 0.014 * n2(x, z, 1.1)) * ss(a + 0.2, a + 3.5, u)      # (it comes out of the ground, no edge)
            # old layers of the rock: long shallow steps, askew
            q = (u - sl["top"] + 0.22 * v) / 2.3
            return h + 0.05 * (ss(0.0, 0.2, q - np.floor(q)) - (q - np.floor(q)))
        soil = np.array([0.40, 0.31, 0.215])

        def paint(u, v, P, nr, col):
            mix = lambda c, to, k: c + (np.array(to) - c) * np.clip(k, 0, 1)[:, None]
            # each old layer its own shade, a dark seam where one breaks off over the next
            q = (u - sl["top"] + 0.22 * v + 0.25 * n2(u, v, 0.6)) / 2.3
            col = col * (1 + 0.16 * n1(np.floor(q) * 3.7, 1.0, 1.0))[:, None]
            f = q - np.floor(q)
            col = mix(col, (0.17, 0.155, 0.135), 0.55 * np.exp(-(np.minimum(f, 1 - f) * 2.3 / 0.13) ** 2) * ss(-0.35, 0.25, n2(u, v, 1.6)))
            # black where the water runs, in long thin fingers from the lip down
            wet = ss(0.10, 0.42, n1(u * 0.07, v, 2.1)) * ss(sl["top"] - 1.5, sl["top"] + 2.5, u) * (1 - 0.6 * ss(sl["foot"], sl["foot"] + 4, u))
            col = mix(col, (0.135, 0.13, 0.115), 0.62 * wet)
            # pale lichen in blots, and moss creeping in from the shaded side
            col = mix(col, (0.60, 0.61, 0.50), 0.55 * ss(0.38, 0.52, n2(u, v, 1.9)) * (1 - wet) * ss(0.7, 1.3, np.abs(v)))
            col = mix(col, (0.22, 0.29, 0.11), 0.75 * ss(1.7, 2.9, np.abs(v) + 0.8 * n1(u, v, 0.8)))
            # what everyone's tyres have dragged onto it: the way down shows
            way = np.minimum(np.abs(v + 0.10 * n1(u, 0 * u, 0.5)), np.abs(np.abs(v) - 1.85) + 0.25 + 3.0 * (v > 0) + 3.0 * (u < sl["foot"]))
            col = mix(col, soil, 0.62 * np.exp(-(way / 0.42) ** 2) * (0.75 + 0.5 * n2(u, v, 2.2)))
            col = mix(col, (0.11, 0.105, 0.10), 0.35 * np.exp(-((way - 0.05) / 0.10) ** 2) * ss(sl["steep"], sl["steep"] + 1.0, u) * (1 - ss(sl["foot"] - 1, sl["foot"] + 1.5, u)))
            return col
        self.st.sheet(fn, a - 0.6, b + 0.6, -3.9, 3.9, 0.17, top, ed, moss=0.3, paint=paint,
                      cracks=[(sl["top"] + 1.0, 0.9, 1.75, 0.05, 0.10), (sl["steep"] + 3.2, -1.2, 1.2, 0.05, 0.09), (sl["steep"] + 1.0, 1.9, 0.35, 0.07, 0.12), (sl["steep"] + 5.0, 0.6, 1.95, 0.05, 0.10), (sl["top"] - 2.0, -0.4, 0.9, 0.05, 0.10), (sl["foot"] + 1.5, -0.8, 0.5, 0.05, 0.10), (sl["steep"] + 2.0, -2.2, 0.15, 0.09, 0.14)])
        # the shelf on its left: where it rolls, this keeps going, and then there is only air
        s0, s1 = sl["top"] - 3.4, sl["top"] + 3.3
        L = -1.0
        self.shelf = L
        at = np.interp(s0, self.ln.s, self.t.zc)
        g = 0.15

        def shelf(x, z, u, v):
            return at - g * (u - s0) + 0.10 * ss(0, 2.0, u - s0) + 0.02 * n1(x, z, 0.8) - 0.02 * np.abs(v - 1.85 * L)
        self.st.sheet(fn, s0 - 0.25, s1 + 0.25, 1.85 * L - 1.25, 1.85 * L + 1.25, 0.25, shelf,
                      lambda u, v: np.minimum(np.minimum((u - s0) * 0.5, (s1 + 0.12 * n1(u * 0, v, 1.5) - u) * 2.2), (1.02 + 0.12 * n2(u, v * 0.1, 0.9) - np.abs(v - 1.85 * L)) * 2.2), moss=0.35)
        self.alt("leap", [(sl["a"] - 4, 0), (s0 - 1.0, 1.35 * L), (s0 + 2, 1.85 * L), (s1 + 5, 1.85 * L), (sl["flat"] - 3, 1.2 * L), (sl["flat"] + 3, 0)], shape=False)
        for s, d, q, h in [(sl["a"] + 1, 3.7, 1.0, 0.8), (sl["top"] + 1, 3.9, 1.3, 1.3), (sl["steep"] + 3.5, 3.9, 1.2, 1.0), (sl["foot"] + 3, 3.6, 0.9, 0.6), (sl["a"], -3.8, 0.9, 0.6), (sl["steep"] + 4, -4.1, 1.4, 1.2), (sl["foot"] + 4, -3.5, 0.9, 0.7), (sl["foot"] + 7, -2.9, 0.5, 0.35)]:
            self.rk(s, d, q, q * 0.75, h, moss=0.6)
        for s, d, h in [(sl["a"] - 3, 2.6, 23), (sl["a"] - 2, -2.9, 20), (sl["top"] + 5, 5.4, 22), (sl["foot"] + 2, -5.4, 24), (sl["flat"] + 4, 3.2, 21)]:
            self.tree(s, d, h)

    # ---- 8 Rattle Run
    def rattle(self):
        m = lambda q: self.m("straight", q)
        r = self.rng
        # stones bedded in the tread, thick and thin
        for a, b in [(12, 34), (62, 72), (100, 106), (122, 138)]:
            self.pave([(m(a), 0), (m(b), 0)], m(a), m(b), 0.95, r=(0.12, 0.34), proud=(0.005, 0.022), fill=1.35, tries=260)
        for s, d, a, h in [(46, 2.3, 0.5, 0.35), (59, -1.9, 0.6, 0.4), (82, 2.4, 0.6, 0.45), (118, -1.9, 0.6, 0.45), (126, 2.0, 0.8, 0.6), (147, -2.0, 0.6, 0.4)]:
            self.rk(m(s), d, a, a * 0.75, h, flat=0.6)
        for d, wd in [(-0.55, 0.65), (0.6, 0.6)]:
            self.lip(m(128) + 0.2 * d, d, 0.6, wd, 0.01, run=0.8)
        for s, d, h in [(16, -2.1, 20), (30, 2.2, 23), (44, -2.4, 19), (57, 2.6, 21), (68, -2.5, 22), (88, -2.3, 24), (101, 2.2, 20), (116, 2.2, 22), (135, -2.2, 21), (149, 2.2, 21)]:
            self.tree(m(s), d, h)
        for q in (36.0, 67.0, 101.0, 124.5, 133.0):
            self.cross(m(q), r.uniform(-0.3, 0.3), r.uniform(0.045, 0.06), half=1.5)
        for name, k in (("pop", 36), ("rattle", 70)):
            self.alt(name, [(m(k - 2), 0), (m(k + 4), 0.85), (m(k + 20), 0.85), (m(k + 27), 0)], shape=False)

    # ---- 9 The Boneyard
    def bone(self):
        m = lambda q: self.m("bone", q)
        L = self.low(m(30))
        rk = self.rk
        lo = self.way_b
        hi = [(m(3), 0), (m(8), -0.9 * L), (m(12), -1.35 * L), (m(24), -1.35 * L), (m(31), -1.15 * L), (m(38), -1.4 * L), (m(48), -1.4 * L), (m(54), -0.8 * L), (m(59), 0)]
        self.alt("spine", hi, shape=False)
        # the way over the top: blocks shoulder to shoulder, up, along, off the end; twice
        self.causeway([q for q in hi if m(7) <= q[0] <= m(55)], [(m(8), 0.03), (m(12), 0.20), (m(16), 0.42), (m(21), 0.50), (m(23.4), 0.46), (m(26.5), 0.08), (m(31), 0.05), (m(35), 0.16), (m(39), 0.42), (m(44), 0.58), (m(47.4), 0.55), (m(51), 0.08), (m(54), 0.03)], r=0.72, step=0.70, jit=0.012, across=0.7)
        self.pave(lo, m(5), m(57), 0.9, r=(0.24, 0.42), tries=2200)
        self.garden(m(6), m(27), 2.5, [lo, hi], (0.36, 0.85), 0.75, clear=0.85, low=(0.004, 0.022), fill=0.74, tries=1100, sharp=26)
        self.garden(m(31), m(56), 2.45, [lo, hi], (0.38, 0.9), 0.85, clear=0.85, low=(0.004, 0.022), fill=0.74, tries=1200, sharp=26)
        # the big ones, either side
        for s, d, a, b, h in [(8, 3.5, 1.1, 0.9, 0.9), (13.5, 3.8, 1.5, 1.2, 1.5), (20, 3.6, 1.2, 1.0, 1.1), (25.5, 3.2, 0.9, 0.9, 0.8), (11, -3.6, 1.3, 1.1, 1.4), (17.5, -3.9, 1.7, 1.3, 2.0), (24, -3.4, 1.2, 1.0, 1.2), (34, 3.3, 1.0, 0.8, 0.9), (39.5, 3.7, 1.6, 1.2, 1.7), (47, 3.5, 1.3, 1.0, 1.2), (37, -3.7, 1.5, 1.2, 1.6), (43.5, -4.0, 1.8, 1.4, 2.2), (50.5, -3.5, 1.3, 1.1, 1.3)]:
            rk(m(s), d * L, a, b, h, moss=0.7, cuts=7)
        # and out: singletrack again, blocks lying where they rolled
        self.pave([(m(60), 0), (m(80), 0)], m(61), m(67), 0.75, r=(0.2, 0.4))
        self.pave([(m(60), 0), (m(80), 0)], m(71), m(76), 0.75, r=(0.2, 0.4))
        for s, d, a, h in [(69, -1.8, 0.7, 0.5), (78, 1.9, 0.8, 0.6)]:
            rk(m(s), d, a, a * 0.8, h, flat=0.6)
        for s, d, h in [(3, -2.6, 20), (62, -2.0, 22), (72, 1.9, 19), (82, -2.0, 21)]:
            self.tree(m(s), d, h)
        p = lambda q: self.m("pitch", q)
        self.pave([(p(0), 0), (p(30), 0)], p(3), p(26), 0.9, r=(0.14, 0.34), proud=(0.004, 0.022), fill=1.3, tries=220)
        for s, d, a, b, h in [(11.5, 1.9, 0.8, 0.6, 0.7), (18, -2.1, 0.9, 0.7, 0.8), (4.5, 1.9, 0.7, 0.6, 0.5)]:
            rk(p(s), d, a, b, h, flat=0.6, moss=0.3)
        for q, d, wd, sk in [(10, 0.35, 0.7, 0.3), (10, -0.7, 0.45, 0.3), (19, -0.1, 0.85, -0.3)]:
            self.lip(p(q) + sk * d, d, 0.5, wd, 0.006, run=1.3)
        self.tree(p(6), -2.2, 21)
        self.tree(p(25), 2.7, 20)

    # ---- 10 Deadfall
    def dead(self):
        m = lambda q: self.m("dead", q)
        r = self.rng
        # what the storm put down: sawn through for the trail, or left to ride over
        def cut_log(s, skew, ra, out=6.5, gap=0.95, moss=0.8, **k):
            for sg in (-1, 1):
                x0, z0 = self.ln.at(m(s) + skew * gap * sg, gap * sg)
                x1, z1 = self.ln.at(m(s) + skew * out * sg, out * sg)
                self.st.log(float(x0), float(z0), float(x1), float(z1), ra * (1.05 if sg < 0 else 0.97), ra * (1.35 if sg < 0 else 0.6), moss=moss, branches=0 if sg < 0 else 3, **k)
        cut_log(17, 0.35, 0.34, gap=1.35)
        cut_log(49, -0.5, 0.27, gap=1.3)
        cut_log(66, 0.25, 0.38, gap=1.6)
        cut_log(99, -0.3, 0.30, gap=1.3)
        cut_log(133, 0.45, 0.33, gap=1.35)
        # half buried across the tread, worn flat on top by tyres
        for (s, sk), ra in zip(self.t.LOGS, (0.15, 0.165, 0.155)):
            d = np.linspace(-1.5, 1.5, 9)
            x, z = self.ln.at(m(s) + sk * d, d)
            y = blur1(self.st.g(x, z), 1.5) - ra * 0.90 - 0.5 * ra * ss(0.8, 1.5, np.abs(d))
            self.st.tube(np.stack([x, y, z], 1), ra, sides=10, squash=1.0, bark=(0.30, 0.235, 0.17), worn=(0.55, 0.45, 0.34), moss=0.6, caps=True)
        # root drops
        for s, h in [(22, 0.32), (56, 0.34), (104, 0.32)]:
            for k in range(3):
                self.cross(m(s) - 0.28 - 0.33 * k, r.uniform(-0.08, 0.08) + (0.2 if s == 22 else (-0.15 if s == 56 else 0.25)), 0.06 - 0.008 * k, half=1.4, proud=0.45)
        for s, d, reach, n, h in [(21.2, 1.9, 2.8, 5, 25), (31, -1.8, 2.9, 6, 24), (55, -1.9, 2.8, 6, 27), (64, 1.9, 2.9, 5, 24), (103, 1.9, 2.8, 5, 26), (111, -1.8, 3.0, 6, 23), (130, 1.8, 2.8, 5, 22)]:
            self.web(m(s), d, reach, n, tree=h, back=0.45)
        for q in (8, 41.0, 52.0, 62.0, 90.0, 108.5, 131.0, 138.0):
            self.cross(m(q), r.uniform(-0.3, 0.3), r.uniform(0.04, 0.065))
        for s, d, h in [(6, -2.0, 21), (15, 1.8, 19), (38, 1.8, 20), (47, -1.8, 18), (69, -2.2, 17), (87, 1.9, 22), (93, -2.0, 21), (97, 1.8, 19), (118, -2.0, 24), (124, 2.0, 20), (137, -1.8, 18), (141, 2.0, 21)]:
            self.tree(m(s), d, h)
        # the creek bed: through the stones, or along the log
        c = self.t.CREEK
        for _ in range(60):
            s, d = r.uniform(c - 2.6, c + 2.6), r.uniform(-4.5, 4.5)
            q = r.uniform(0.14, 0.4)
            near = abs(d + 0.45 * -self.low(m(c))) < 0.75
            if abs(d - 1.15 * -self.low(m(c))) < 0.55:
                continue
            self.rk(m(s), d, q, q * 0.8, r.uniform(0.03, 0.08) if near else r.uniform(0.06, 0.24), flat=0.9, moss=0.2 if near else 0.7)
        L = -self.low(m(c))
        a, b = m(c - 4.9), m(c + 4.9)
        x0, z0 = self.ln.at(a, 1.15 * L)
        x1, z1 = self.ln.at(b, 1.15 * L)
        y0, y1 = float(bilf(self.G, x0, z0)), float(bilf(self.G, x1, z1))
        ra = 0.40
        self.st.log(float(x0), float(z0), float(x1), float(z1), ra, ra * 0.95, sides=12, moss=0.55, y0=y0 - ra * 0.56, y1=y1 - ra * 0.56, flat_top=0.62, weather=True)
        self.alt("plank", [(a - 6, 0), (a - 2.5, 0.9 * L), (a, 1.15 * L), (b, 1.15 * L), (b + 2.5, 0.9 * L), (b + 6, 0)], shape=False)
        # (the log is straight, the trail isn't: ride along the log)
        ux, uz = (x1 - x0) / np.hypot(x1 - x0, z1 - z0), (z1 - z0) / np.hypot(x1 - x0, z1 - z0)
        way = [tuple(self.ln.at(a - 6 + q, 1.15 * L * float(ss(0, 4.0, q)))) for q in np.arange(0, 4.2, 0.5)]
        way = [w for w in way if (w[0] - x0) * ux + (w[1] - z0) * uz < -1.4]
        way += [(x0 + ux * q, z0 + uz * q) for q in np.arange(-0.9, np.hypot(x1 - x0, z1 - z0) + 1.0, 0.5)]
        far = [tuple(self.ln.at(b + 1.8 + q, 1.15 * L * float(1 - ss(0, 4.0, q)))) for q in np.arange(0, 4.5, 0.5)]
        self.alts["plank"]["pts"] = [(float(p[0]), float(p[1])) for p in way + far]
        for s, d, a_, h in [(c - 7, 2.6, 0.5, 0.3), (c + 7, -2.3, 0.6, 0.4), (34, 1.8, 0.6, 0.4), (126, -1.9, 0.7, 0.5)]:
            self.rk(m(s), d, a_, a_ * 0.8, h, moss=0.8, flat=1.0 if h < 0.1 else 0.6)

    # ---- the Knot
    def knot(self):
        m = lambda q: self.m("last", q)
        r = self.rng
        rk = self.rk
        self.pave([(m(0), 0), (m(50), 0)], m(3), m(46), 0.95, r=(0.14, 0.34), proud=(0.004, 0.02), fill=1.25, tries=420)
        for d, wd in [(-0.95, 0.6), (0.15, 0.7), (1.1, 0.5)]:
            self.lip(m(27) - 0.2 * d, d, 0.7, wd, 0.006, yaw=0.05, deep=0.55, run=1.5)
        for d, wd in [(-0.6, 0.7), (0.6, 0.6)]:
            self.lip(m(13) + 0.25 * d, d, 0.5, wd, 0.006, run=1.4)
        for q, an in [(6.0, -0.25), (18.6, -0.2), (34.0, 0.2)]:
            self.cross(m(q), an, r.uniform(0.04, 0.06))
        for s, d, a, h in [(7, 2.2, 0.9, 0.8), (14, -2.2, 0.8, 0.7), (25.0, 2.5, 1.2, 1.3), (26, -2.6, 1.3, 1.4), (33, 2.4, 0.9, 0.8), (40, -2.4, 0.8, 0.6)]:
            rk(m(s), d, a, a * 0.75, h, moss=0.6)
        for s, d, h in [(4, -2.5, 23), (19, 2.6, 21), (31, -2.9, 25), (44, 2.9, 22)]:
            self.tree(m(s), d, h)
        o = lambda q: self.m("out", q)
        for s, d, h in [(9, -2.7, 22), (22, 2.6, 20), (30, -2.9, 21), (55, 3.2, 23), (62, -3.1, 19)]:
            self.tree(o(s), d, h)
        for s, d, a, h in [(12, 2.1, 0.7, 0.5), (28, 2.4, 0.8, 0.6), (66, 3.3, 1.1, 0.8), (72, -3.6, 1.4, 1.1)]:
            rk(o(s), d, a, a * 0.75, h)

    # ---- everything too small to ride for: what the tyres threw to the outside of the corners
    def small(self):
        r = self.rng
        ln = self.ln
        kk = np.abs(ln.k)
        s = 8.0
        while s < ln.L - 6:
            w = float(self.t.width(s))
            k = float(np.interp(s, ln.s, ln.k))
            turn = min(abs(k) / 0.12, 1.0)
            for _ in range(int(r.poisson(0.9 + 3.4 * turn))):
                out = -np.sign(k) if r.random() < 0.55 + 0.4 * turn else np.sign(k)
                d = out * (w * r.uniform(0.34, 0.6) + abs(r.normal(0, 0.16)))
                q = float(np.clip(np.exp(r.normal(np.log(0.032), 0.45)), 0.014, 0.085))
                x, z = ln.at(s + r.uniform(-0.4, 0.4), d)
                self.st.pebble(float(x), float(z), q, solid=q > 0.06)
            s += 0.8

    PUSH = {"leap": 8.0, "pop": 11.0, "rattle": 11.5, "spine": 5.6, "plank": 4.8, "fists": 6.0, "cut": 5.0, "goat": 5.6, "rib": 7.5, "high": 6.4}      # speed each optional line wants

    def pace(self):
        """What a competent rider holds through each bit (m/s): only the test rider reads this (not with --human)."""
        m = self.m
        sl = self.t.slab
        e = lambda n: self.t.marks[n]
        return [[round(float(a), 1), round(float(b), 1), v] for a, b, v in [
            (*e("eye"), 8.5), (*e("washout"), 8.0), (m("knuckles", 0), m("knuckles", 28), 7.5), (m("knuckles", 28), e("knuckles")[1], 8.0), (*e("knuckles2"), 9.0), (*e("stairs"), 7.0),
            (*e("hair1"), 8.5), (*e("hair2"), 7.5), (*e("hair3"), 7.5), (*e("roots"), 8.0), (sl["a"] - 6, sl["steep"], 6.0), (sl["steep"], sl["flat"], 10.0), (*e("compress"), 9.5), (*e("straight"), 11.5),
            (m("bone", 0), m("bone", 58), 7.5), (m("bone", 58), e("bone")[1], 8.0), (*e("pitch"), 8.0), (*e("dead"), 7.5), (*e("last"), 8.5), (*e("out"), 10.5)]]
