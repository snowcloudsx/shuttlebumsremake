"""Ten Stitches: what the trail is, section by section (the ground part). Everything is placed from the section
marks, so the line can be moved without losing the features."""
import numpy as np
from base import *
from route import *
from ground import *

n1, n2, n3 = Noise(11), Noise(12), Noise(13)
BARE = os.environ.get("STITCHES_BARE", "") != ""       # only the line and its berms, nothing on it (to try the route)


class Ground:
    def __init__(self):
        self.big, self.small = land()
        pts, marks = walk(self.big)
        self.line = Line(ease(pts, marks))
        k = self.line.scale
        self.marks = {a: (b[0] * k, b[1] * k) for a, b in marks.items()}
        self.H = self.big + self.small
        self.water = float(bil(blur(self.H, 3.0), *self.line.p[-1])) - 9.0        # (the lake laps at the hill just under the finish)
        self.H = self.shore(self.H)
        self.adds = []          # (s0, s1, f(s, d) -> metres), on the main line
        self.alts = []
        self.main_d = []        # where the ridden line leaves the middle: lists of (s, d)

    def shore(self, h):
        d = self.water + 1.0 - h
        return np.where(d > 0, h - d * 0.8, h)

    def m(self, name, off=0.0, end=False):
        """`off` metres into a section (from its end with end=True); 0 < off < 1 is a share of it."""
        a, b = self.marks[name]
        if 0.0 < off < 1.0:
            return a + (b - a) * off
        return (b if end else a) + off

    # ---- pieces of ground, all on the main line's (s, d)
    def add(self, s0, s1, f):
        self.adds.append((s0, s1, f))

    def roller(self, s0, length, h, d0=0.0, half=9.0, soft=0.6):
        self.add(s0, s0 + length, lambda s, d: h * 0.5 * (1 - np.cos(2 * np.pi * np.clip((s - s0) / length, 0, 1)))
                 * (1 - ss(half, half + soft, np.abs(d - d0))))

    def ledge(self, s0, h, run=0.4, spread=7.0, skew=0.0, ragged=0.15):
        """A step down of `h`: the trail comes up to it a little flatter and leaves it a little flatter."""
        def f(s, d):
            e = s0 + skew * d + ragged * n1(d * 1.7, np.full_like(d, s0), 1.0)
            up = 0.5 * h * ss(-spread, 0, s - e)
            return np.where(s < e - run * 0.5, up, 0) + np.where(s >= e + run * 0.5, -0.5 * h * (1 - ss(0, spread, s - e)), 0) \
                + np.where((s >= e - run * 0.5) & (s < e + run * 0.5), 0.5 * h - h * (s - e + run * 0.5) / run, 0)
        self.add(s0 - spread - 1, s0 + spread + 1, f)

    def chatter(self, s0, s1, amp, wl, d0=0.0, half=0.8, seed=0):
        """Braking bumps: never the same height, spacing or straight across."""
        rng = np.random.default_rng(100 + seed)
        at = [s0]
        while at[-1] < s1:
            at.append(at[-1] + wl * rng.uniform(0.75, 1.35))
        at = np.array(at)
        hs = amp * rng.uniform(0.45, 1.15, len(at)) * ss(0, 1, np.minimum((at - s0) / 5.0, (s1 - at) / 2.5 + 0.2))
        sk = rng.uniform(-0.35, 0.35, len(at))
        ph = rng.uniform(-0.3, 0.3, len(at))

        def f(s, d):
            out = np.zeros_like(s)
            for a, h, k, p in zip(at, hs, sk, ph):
                u = (s - a - k * d) / (wl * 0.42)
                out += h * np.exp(-u * u * 1.6) * np.exp(-((d - d0 - p) / half) ** 2)
            return out
        self.add(s0 - 2, s1 + 2, f)

    def kicker(self, s0, up, h, gap, land, d0=0.0, half=0.6, hl=None, table=0.0, soft=0.6):
        """A jump on part of the tread: `up` m of ramp to `h`, `gap` m to the knuckle (filled to `table` of its
        height: 1 = roll over it), `land` m of landing."""
        hl = h * 0.8 if hl is None else hl

        def f(s, d):
            u = s - s0
            v = u - up
            z = np.where((u > 0) & (v <= 0), h * np.clip(u / up, 0, 1) ** 1.5, 0.0)
            fill = table * np.minimum(h, hl)
            z = np.where((v > 0) & (v <= gap), np.maximum(np.maximum(h * (1 - ss(0, 0.8, v)), fill), hl * ss(gap - 1.8, gap, v)), z)
            z = np.where(v > gap, hl * (1 - ss(0, land, v - gap)), z)
            return z * (1 - ss(half, half + soft, np.abs(d - d0)))
        self.add(s0 - 0.5, s0 + up + gap + land + 0.5, f)

    def hole(self, s0, d0, r, depth):
        self.add(s0 - 3 * r, s0 + 3 * r, lambda s, d: -depth * np.exp(-(((s - s0) / r) ** 2 + ((d - d0) / (r * 0.8)) ** 2)))

    #         metres in, height, how far across the trail it runs askew
    STAIRS = [(4.0, 0.20, 0.12), (8.2, 0.26, -0.10), (12.9, 0.22, 0.14), (17.6, 0.27, -0.05), (22.5, 0.22, 0.12), (27.3, 0.25, -0.10), (32.6, 0.24, 0.08)]

    LOGS = [(12.0, 0.2), (44.0, -0.3), (94.0, 0.3)]         # Deadfall: half buried ones, how far askew
    CREEK = 76.0

    # section, metres in (negative: before its end), width, camber, worn, rough, berm, dry
    #   camber = how much of the hill's own sideways slope is left in the tread (0 = benched level)
    #   worn = how deep the tread is worn into the hill; berm = height of the bank outside a bend
    #   dry = dark loam under the big trees (1), dusty out in the open (up to 2 = sand)
    TREAD = [
        ("gate", 0, 3.2, 0.0, 0.0, 0.004, 0.2, 1.45), ("gate", 6, 2.7, 0.0, 0.02, 0.006, 0.4, 1.45), ("gate", 18, 1.9, 0.0, 0.04, 0.009, 0.8, 1.3),
        ("eye", 6, 1.6, 0.05, 0.07, 0.011, 0.5, 1.2), ("eye", 26, 1.45, 0.16, 0.09, 0.013, 0.45, 1.0), ("eye", 48, 1.35, 0.06, 0.09, 0.011, 0.45, 1.0), ("eye", 60, 1.35, 0.06, 0.09, 0.011, 0.5, 1.0),
        ("eye", 84, 1.55, 0.14, 0.1, 0.012, 0.5, 1.05), ("eye", -6, 1.7, 0.08, 0.12, 0.012, 0.5, 1.2),
        ("washout", 6, 1.9, 0.08, 0.26, 0.012, 0.5, 1.4), ("washout", -6, 2.1, 0.06, 0.26, 0.012, 0.7, 1.6), ("washout", -1, 2.3, 0.05, 0.12, 0.012, 0.6, 1.4),
        ("knuckles", 5, 3.2, 0.08, 0.05, 0.010, 0.5, 1.3), ("knuckles", 25, 3.0, 0.08, 0.05, 0.010, 0.5, 1.3), ("knuckles", 33, 1.7, 0.14, 0.07, 0.011, 0.5, 1.3), ("knuckles", -8, 2.0, 0.05, 0.07, 0.010, 0.9, 1.4),
        ("knuckles2", 3, 2.7, 0.0, 0.05, 0.007, 1.1, 1.4), ("knuckles2", 18, 2.4, 0.0, 0.05, 0.007, 1.0, 1.45), ("knuckles2", 28, 1.8, 0.06, 0.07, 0.007, 0.5, 1.5), ("knuckles2", 70, 1.6, 0.14, 0.09, 0.010, 0.5, 1.3),
        ("stairs", 1, 2.4, 0.04, 0.09, 0.010, 0.4, 1.3), ("stairs", -6, 2.4, 0.03, 0.09, 0.010, 0.4, 1.25), ("stairs", -0.6, 1.9, 0.0, 0.09, 0.011, 0.6, 1.2),
        ("hair1", 14, 1.5, 0.10, 0.11, 0.012, 0.5, 1.15), ("hair1", -12, 1.8, 0.03, 0.10, 0.010, 0.9, 1.3),
        ("hair2", 3, 2.8, 0.0, 0.05, 0.008, 1.2, 1.45), ("hair2", 13, 2.2, 0.0, 0.06, 0.009, 1.1, 1.4), ("hair2", 21, 1.6, 0.05, 0.09, 0.010, 0.7, 1.3), ("hair2", -10, 1.8, 0.0, 0.09, 0.010, 0.9, 1.35),
        ("hair3", 3, 2.8, 0.0, 0.05, 0.008, 1.2, 1.4), ("hair3", 13, 2.2, 0.0, 0.06, 0.009, 1.1, 1.35), ("hair3", 21, 1.6, 0.05, 0.09, 0.010, 0.7, 1.2), ("hair3", -10, 1.8, 0.0, 0.09, 0.010, 0.9, 1.15),
        ("roots", 3, 2.8, 0.0, 0.05, 0.008, 1.2, 1.1), ("roots", 13, 2.1, 0.02, 0.06, 0.009, 1.0, 1.05), ("roots", 22, 1.6, 0.18, 0.07, 0.011, 0.5, 1.0), ("roots", 52, 1.6, 0.18, 0.08, 0.011, 0.5, 1.0),
        ("roots", 62, 1.8, 0.05, 0.07, 0.008, 0.5, 1.0), ("roots", 78, 1.6, 0.18, 0.08, 0.011, 0.5, 1.0), ("roots", -10, 1.9, 0.08, 0.07, 0.011, 0.4, 1.0),
        ("slab", 3, 5.0, 0.0, 0.03, 0.008, 0.3, 1.2), ("slab", -10, 5.2, 0.0, 0.03, 0.008, 0.3, 1.25),
        ("compress", 4, 3.3, 0.0, 0.05, 0.008, 0.6, 1.4), ("compress", 14, 2.9, 0.0, 0.05, 0.008, 1.2, 1.45), ("compress", -4, 2.6, 0.0, 0.06, 0.009, 1.2, 1.5),
        ("straight", 10, 2.0, 0.04, 0.10, 0.013, 0.8, 1.6), ("straight", 34, 2.0, 0.05, 0.11, 0.015, 0.5, 1.65), ("straight", 42, 2.8, 0.03, 0.09, 0.012, 0.5, 1.65), ("straight", 58, 2.7, 0.03, 0.09, 0.012, 0.5, 1.65),
        ("straight", 66, 2.0, 0.05, 0.11, 0.013, 0.5, 1.7), ("straight", 76, 2.8, 0.03, 0.09, 0.012, 0.5, 1.7), ("straight", 94, 2.7, 0.03, 0.09, 0.012, 0.5, 1.7), ("straight", 103, 2.0, 0.08, 0.12, 0.015, 0.5, 1.7),
        ("straight", -8, 2.3, 0.05, 0.09, 0.012, 0.5, 1.6),
        ("bone", 4, 2.8, 0.05, 0.06, 0.010, 0.4, 1.4), ("bone", 10, 4.4, 0.08, 0.05, 0.010, 0.3, 1.3), ("bone", 54, 4.2, 0.08, 0.05, 0.010, 0.3, 1.3), ("bone", 65, 1.9, 0.05, 0.09, 0.011, 0.4, 1.4),
        ("pitch", 4, 1.9, 0.05, 0.22, 0.015, 0.5, 1.5), ("pitch", -3, 2.2, 0.03, 0.16, 0.013, 1.0, 1.4),
        ("turn", 7, 2.9, 0.0, 0.05, 0.008, 1.25, 1.3), ("turn", 19, 2.4, 0.0, 0.05, 0.009, 1.1, 1.2),
        ("dead", 8, 1.8, 0.04, 0.09, 0.010, 0.75, 1.1), ("dead", 30, 1.7, 0.05, 0.10, 0.011, 0.75, 1.0), ("dead", 44, 1.55, 0.14, 0.10, 0.012, 0.5, 1.0), ("dead", 66, 1.7, 0.08, 0.09, 0.010, 0.5, 1.0), ("dead", 71, 3.2, 0.0, 0.05, 0.010, 0.4, 1.0), ("dead", 82, 3.1, 0.0, 0.05, 0.010, 0.4, 1.0),
        ("dead", 90, 1.7, 0.08, 0.09, 0.010, 0.5, 1.0), ("dead", 110, 1.55, 0.14, 0.10, 0.011, 0.5, 1.0), ("dead", -6, 1.8, 0.05, 0.12, 0.012, 0.5, 1.1),
        ("last", 6, 2.0, 0.05, 0.25, 0.012, 0.5, 1.4), ("last", -4, 2.3, 0.04, 0.18, 0.014, 0.7, 1.5),
        ("out", 14, 2.0, 0.0, 0.07, 0.008, 0.5, 1.45), ("out", 38, 2.5, 0.0, 0.06, 0.007, 0.4, 1.45), ("out", -16, 3.0, 0.0, 0.05, 0.005, 0.3, 1.5), ("out", -0.6, 3.4, 0.0, 0.0, 0.004, 0.2, 1.6)]

    # ------------------------------------------------------------------ the numbers
    def design(self):
        rows = [(self.m(n, abs(o), False) if o >= 0 else self.marks[n][1] + o, *v) for n, o, *v in self.TREAD]
        self.width, self.camber, self.worn, self.rough, self.bermh, self.dry = (Key([(r[0], r[1 + k]) for r in rows]) for k in range(6))
        if not BARE:
            self.pieces()

    def swell(self, s0, s1, amp, wl, d0=0.0, half=1.3, seed=0):
        """Long uneven humps under the rocks: what the bike floats over (never sharper than the suspension can follow)."""
        rng = np.random.default_rng(300 + seed)
        at = [s0 + 0.5 * wl]
        while at[-1] < s1 - 0.6 * wl:
            at.append(at[-1] + wl * rng.uniform(0.8, 1.3))
        at = np.array(at)
        hs, sk, ph = amp * rng.uniform(0.5, 1.15, len(at)), rng.uniform(-0.3, 0.3, len(at)), rng.uniform(-0.4, 0.4, len(at))

        def f(s, d):
            out = np.zeros_like(s)
            for a, h, k, p in zip(at, hs, sk, ph):
                out += h * np.exp(-((s - a - k * d) / (wl * 0.30)) ** 2) * np.exp(-((d - d0 - p) / (half * 1.4)) ** 2)
            return out
        self.add(s0 - 1.5, s1 + 1.5, f)

    def pieces(self):
        m = self.m
        r = self.roller
        # the start: a level pad, the gate, a short roll-in
        r(m("gate", 10.5), 7.5, 0.22)
        # 1 Needle's Eye
        self.ledge(m("eye", 41), 0.22, run=0.8, skew=0.3)
        r(m("eye", 66), 7.0, 0.24)
        self.ledge(m("eye", 90), 0.30, run=0.8, skew=-0.25)
        # 2 The Washout: rain-cut steps down the gutter
        self.ledge(m("washout", 11), 0.14, run=1.4, skew=0.4, spread=4.0)
        self.ledge(m("washout", 21), 0.14, run=1.5, skew=-0.3, spread=4.5)
        self.ledge(m("washout", 32), 0.15, run=1.4, skew=0.25, spread=4.0)
        # 3 Knuckles, then the first place to breathe: a pump line
        self.swell(m("knuckles", 4), m("knuckles", 25), 0.06, 3.0, seed=1)
        for a, l, h in [(30, 7.6, 0.28), (37.6, 8.4, 0.36), (46.0, 7.4, 0.27), (53.4, 8.6, 0.36)]:
            r(m("knuckles2", a), l, h)
        self.ledge(m("knuckles2", 82), 0.28, run=0.8, skew=0.25)
        # 4 The Staircase
        for a, h, sk in self.STAIRS:
            self.ledge(m("stairs", a), h, run=0.65, skew=sk, spread=2.0, ragged=0.08)
        # 5 Switchblades: braking bumps dug by everyone who came before you
        self.chatter(m("hair1", -15, True), m("hair1", -4, True), 0.045, 1.25, 0.1, 0.8, 1)
        self.chatter(m("hair2", -14, True), m("hair2", -4, True), 0.04, 1.2, -0.1, 0.8, 2)
        self.chatter(m("hair3", -14, True), m("hair3", -4, True), 0.045, 1.3, 0.0, 0.8, 3)
        self.ledge(m("hair2", 25), 0.28, run=0.8, skew=0.2)
        self.ledge(m("hair3", 26), 0.26, run=0.8, skew=-0.25)
        # 6 Old Growth
        self.ledge(m("roots", 36), 0.26, run=0.8, skew=0.3)
        r(m("roots", 58), 7.0, 0.30)
        r(m("roots", 65), 7.8, 0.36)
        self.ledge(m("roots", 104), 0.30, run=0.8, skew=-0.25)
        # 8 Rattle Run: fast, straight, never smooth; two doubles beside rollers
        self.chatter(m("straight", 20), m("straight", 34), 0.035, 1.5, 0.2, 1.0, 4)
        self.kicker(m("straight", 40), 4.0, 0.62, 3.6, 7.2, d0=0.85, half=0.55, hl=0.44, table=0.4)
        r(m("straight", 41), 11.0, 0.30, d0=-0.6, half=0.75)
        self.kicker(m("straight", 74), 4.2, 0.70, 4.4, 8.2, d0=0.85, half=0.55, hl=0.48, table=0.35)
        r(m("straight", 75), 12.0, 0.36, d0=-0.6, half=0.75)
        r(m("straight", 106), 8.0, 0.28)
        r(m("straight", 114), 8.6, 0.34)
        self.ledge(m("straight", 128), 0.26, run=0.8, skew=0.2)
        self.chatter(m("straight", 138), m("straight", -7, True), 0.045, 1.35, 0.0, 1.0, 5)
        # 9 The Boneyard, and a rock step in the pitch out of it
        self.swell(m("bone", 7), m("bone", 56), 0.065, 3.3, d0=0.0, half=1.8, seed=2)
        self.ledge(m("pitch", 10), 0.17, run=1.3, skew=0.3, spread=4.0)
        self.ledge(m("pitch", 19), 0.19, run=1.3, skew=-0.3, spread=4.0)
        self.chatter(m("pitch", -6, True), m("turn", 1), 0.04, 1.2, 0, 0.9, 6)
        # 10 Deadfall: root drops between the trees, a creek bed to go through or over
        self.ledge(m("dead", 22), 0.22, run=1.1, skew=0.2)
        r(m("dead", 38), 8.0, 0.20)
        self.ledge(m("dead", 56), 0.28, run=1.0, skew=-0.15)
        self.add(m("dead", self.CREEK - 7), m("dead", self.CREEK + 7), lambda s, d: -0.46 * np.exp(-((s - m("dead", self.CREEK)) / 2.6) ** 2))
        self.ledge(m("dead", 104), 0.26, run=1.0, skew=0.25)
        r(m("dead", 114), 7.0, 0.30)
        r(m("dead", 121), 7.6, 0.36)
        for q, sk in self.LOGS:
            self.add(m("dead", q) - 1.6, m("dead", q) + 1.6, lambda s, d, q=q, sk=sk: 0.08 * np.exp(-((s - m("dead", q) - sk * d) / 0.8) ** 2))
        # the Knot: the last chute, a step in the middle of it, then all the speed you can hold
        self.ledge(m("last", 13), 0.14, run=1.4, skew=0.25, spread=4.0)
        self.ledge(m("last", 27), 0.22, run=1.5, skew=-0.2, spread=5.0)
        self.chatter(m("last", 40), m("out", 2), 0.04, 1.3, 0, 1.0, 7)
        r(m("out", 16), 9.0, 0.36)
        self.kicker(m("out", 32), 7.0, 0.80, 5.0, 12.0, d0=0.0, half=1.5, hl=0.80, table=0.97)

    # ------------------------------------------------------------------ the shape
    def profile(self):
        """The tread's height along the line: the hill's own, its small lumps ironed out, never climbing for long."""
        ln = self.line
        nat = bil(self.H, ln.p[:, 0], ln.p[:, 1])
        z = blur1(nat, 5.0 / ln.DS)
        g = -np.gradient(z)                         # no sudden lumps: outside the chutes nothing steeper than 36%, in them 62%
        chute = np.zeros(len(z))
        for n in ("washout", "stairs", "slab", "pitch", "last"):
            a, b = self.marks[n]
            b += 14 if n == "slab" else 0
            chute = np.maximum(chute, ss(a - 5, a + 1, ln.s) * (1 - ss(b - 1, b + 5, ln.s)))
        turn = np.zeros(len(z))                     # (a corner between two legs drops down the hill as it comes round)
        for n in ("knuckles2", "hair2", "hair3", "roots", "turn"):
            turn = np.maximum(turn, ss(self.marks[n][0] - 3, self.marks[n][0] + 2, ln.s) * (1 - ss(self.marks[n][0] + 14, self.marks[n][0] + 22, ln.s)))
        top = np.maximum(lerp(0.38, 0.62, chute), 0.46 * turn) * ln.DS
        spare = 0.0
        for i in range(len(g)):                     # (what's cut off a lump is given back over the next few metres)
            give = min(spare, 0.12 * ln.DS)
            v = g[i] + (give if g[i] + give < top[i] else 0.0)
            if v > g[i]:
                spare -= v - g[i]
            most = top[i]
            if i:                                   # never tips over suddenly: a crest just before a bend throws everyone
                most = min(most, g[i - 1] + lerp(0.030, 0.07, max(chute[i], turn[i])) * ln.DS * ln.DS)
            if v > most:
                spare += v - most
                v = most
            g[i] = v
        z = blur1(z[0] - np.concatenate([[0], np.cumsum(g)[:-1]]), 2.0 / ln.DS)
        for _ in range(3):
            for i in range(1, len(z)):
                z[i] = min(z[i], z[i - 1] - 0.07 * ln.DS)          # (always down: nobody climbs on a downhill trail)
            z = blur1(z, 2.0 / ln.DS)
        pad = z[int(3 / ln.DS)]
        z = np.where(ln.s < 9, lerp(pad, z, ss(5, 9, ln.s)), z)
        end = z[int((ln.L - 8) / ln.DS)]
        z = np.where(ln.s > ln.L - 16, lerp(z, end, ss(ln.L - 16, ln.L - 6, ln.s)), z)
        z = self.slab_profile(z)
        self.zc = z
        self.nat = nat
        gz, gx = np.gradient(blur(self.H, 2.0))
        self.side = blur1(bil(gx, ln.p[:, 0], ln.p[:, 1]) * ln.n[:, 0] + bil(gz, ln.p[:, 0], ln.p[:, 1]) * ln.n[:, 1], 6)

    SLAB_STEEP = 0.88
    SLAB_OUT = 0.34             # it runs out onto the slope below and round the corner, only ever easing: a flat and then a lip threw everyone

    def slab_profile(self, z):
        ln = self.line
        a, b = self.m("slab", 1.0), self.m("compress", 34)
        s = ln.s[(ln.s >= a) & (ln.s <= b)]
        fall = np.interp(a, ln.s, z) - np.interp(b, ln.s, z)
        top, roll, run = 6.0, 4.6, 10.5
        lo, hi = 0.5, 20.0
        for _ in range(40):
            st = 0.5 * (lo + hi)
            u = s - a
            g = 0.15 + (self.SLAB_STEEP - 0.15) * ss(top, top + roll, u) - (self.SLAB_STEEP - self.SLAB_OUT) * ss(top + roll + st, top + roll + st + run, u)
            if (g * ln.DS).sum() > fall:
                hi = st
            else:
                lo = st
        self.slab = {"a": a, "top": a + top, "steep": a + top + roll, "foot": a + top + roll + st, "flat": a + top + roll + st + run, "face": st}
        z = z.copy()
        z[(ln.s >= a) & (ln.s <= b)] = np.interp(a, ln.s, z) - np.cumsum(g * ln.DS) + g[0] * ln.DS
        return blur1(z, 1.6)

    def shape(self):
        ln = self.line
        self.profile()
        near, S, D = project(ln)
        self.near, self.S, self.D = near, S, D
        J, I = np.nonzero(near)
        x = I / 4.0 - HALF
        z = J / 4.0 - HALF
        s = S[J, I].astype(float)
        d = D[J, I].astype(float)
        nat = bil(self.H, x, z)
        w = self.width(s) * (1 + 0.16 * n2(x, z, 0.21) + 0.08 * n1(x, z, 0.9))
        zc = np.interp(s, ln.s, self.zc)
        side = np.clip(np.interp(s, ln.s, self.side) * self.camber(s), -0.2, 0.2)
        k = np.interp(s, ln.s, ln.k)
        kk = np.interp(s, ln.s, blur1(np.abs(ln.k), 4))
        out = -d * np.sign(k)                       # metres towards the outside of the turn
        B = self.bermh(s) * ss(0.015, 0.10, kk) * (1 + 0.25 * n1(x, z, 0.4))
        berm = B * ss(-0.12 * w, w * 0.5 + 0.75, out) * (1 - ss(w * 0.5 + 1.0, w * 0.5 + 2.7, out))
        ad = np.abs(d)
        t = zc + side * d + berm
        # worn into the ground: a dish with a gutter that wanders from side to side
        dep = self.worn(s)
        gut = 0.32 * w * n3(s, s * 0, 0.11)
        t += -dep * (1 - ss(w * 0.22, w * 0.62, ad)) - 0.35 * dep * np.exp(-((d - gut) / 0.28) ** 2) + dep * 0.25
        # roughness: lumps the size of a wheel and bigger, less in the middle where it's ridden
        amp = self.rough(s) * (0.75 + 0.5 * ss(0.2 * w, 0.6 * w, ad))
        t += amp * (1.5 * n1(x, z, 1.1) + 1.0 * n2(x, z, 2.1)) + amp * 1.3 * n3(x, z, 0.45)
        for a, b, f in self.adds:
            q = (s >= a) & (s <= b) & (ad < w * 0.5 + 2.2)
            t[q] += f(s[q], d[q])
        # out to the hill: a bank as steep as earth stands
        edge = w * 0.5 + 0.12
        gap = np.abs(t - nat)
        run = np.clip(gap * 1.15 + 0.7, 0.8, 5.5)
        g = ss(0, 1, (ad - edge) / run)
        F = bil(self.H, *np.meshgrid(np.arange(FN) / 4.0 - HALF, np.arange(FN) / 4.0 - HALF))
        F = F.astype(float)
        F[J, I] = lerp(t, nat, g)
        self.F = F
        # dirt: 1 on the tread, thinning over its edge
        self.dirt = np.zeros((FN, FN), np.float32)
        half = w * 0.5
        self.dirt[J, I] = self.dry(s) * np.clip(1.0 - (ad - half + 0.22) / (0.42 + 0.22 * n1(x, z, 1.3)), 0, 1)
        self.fine = np.zeros((FN, FN), np.float32)       # where the 25 cm shape is kept
        self.fine[J, I] = 1 - ss(half + 1.1, half + 1.9, ad)

    def path(self, pts, width=1.0, worn=0.06, rough=0.02, camber=0.3, sigma=1.4, adds=(), smooth=1.6, fade=2.2, dirt=0.9):
        """Another way down: its own line through points (x, z), joining the trail at both ends."""
        c = np.array(pts, float)
        dense = []
        for i in range(len(c) - 1):
            p0, p1, p2, p3 = c[max(i - 1, 0)], c[i], c[i + 1], c[min(i + 2, len(c) - 1)]
            n = max(int(np.hypot(*(p2 - p1)) / 0.5), 2)
            for u in np.arange(n) / n:
                dense.append(0.5 * ((2 * p1) + (-p0 + p2) * u + (2 * p0 - 5 * p1 + 4 * p2 - p3) * u * u + (-p0 + 3 * p1 - 3 * p2 + p3) * u ** 3))
        dense.append(c[-1])
        ln = Line(np.array(dense), sigma)
        zc = bilf(self.F, ln.p[:, 0], ln.p[:, 1])
        zs = blur1(zc, smooth / ln.DS)
        e = np.minimum(ln.s, ln.L - ln.s)
        zs = lerp(zc, zs, ss(0, fade, e))
        gz, gx = np.gradient(blur(self.H, 2.0))
        side = blur1(bil(gx, ln.p[:, 0], ln.p[:, 1]) * ln.n[:, 0] + bil(gz, ln.p[:, 0], ln.p[:, 1]) * ln.n[:, 1], 6)
        near, S, D = project(ln)
        J, I = np.nonzero(near)
        x = I / 4.0 - HALF
        z = J / 4.0 - HALF
        s = S[J, I].astype(float)
        d = D[J, I].astype(float)
        ad = np.abs(d)
        w = width * (1 + 0.14 * n2(x, z, 0.25))
        ends = ss(0, fade, np.minimum(s, ln.L - s))
        t = np.interp(s, ln.s, zs) + np.clip(np.interp(s, ln.s, side) * camber, -0.3, 0.3) * d
        t += -worn * (1 - ss(w * 0.2, w * 0.62, ad)) + rough * (1.5 * n1(x, z, 1.1) + n2(x, z, 2.1))
        for a, b, f in adds:
            q = (s >= a) & (s <= b)
            t[q] += f(s[q], d[q])
        old = self.F[J, I]
        run = np.clip(np.abs(t - old) * 1.1 + 0.5, 0.6, 4.0)
        g = (1 - ss(0, 1, (ad - w * 0.5 - 0.08) / run)) * ends
        self.F[J, I] = lerp(old, t, g)
        self.dirt[J, I] = np.maximum(self.dirt[J, I], (dirt + (self.dry(self.near_s(pts)) - 1)) * np.clip(1.0 - (ad - w * 0.5 + 0.18) / 0.42, 0, 1))
        self.fine[J, I] = np.maximum(self.fine[J, I], 1 - ss(w * 0.5 + 1.0, w * 0.5 + 1.8, ad))
        self.alts.append(ln)
        return ln

    def near_s(self, pts):
        p = np.array(pts[len(pts) // 2])
        return float(self.line.s[np.argmin(np.hypot(*(self.line.p - p).T))])

    # ------------------------------------------------------------------ out to the game
    def cells(self):
        """The 1 m grid, and for every cell near the trail its 25 heights over the plain 1 m triangles."""
        C = self.F[::4, ::4].copy()
        T = tri_up(C)
        delta = (self.F - T) * self.fine
        self.G = T + delta                          # the ground as it will be
        hit = np.abs(delta) > 0.0015
        any_ = np.zeros((N - 1, N - 1), bool)
        for q in range(5):
            for p in range(5):
                any_ |= hit[q:q + FN - 4:4, p:p + FN - 4:4][: N - 1, : N - 1]
        cj, ci = np.nonzero(any_)
        out = np.zeros((len(cj), 25), np.float32)
        dt = np.zeros((len(cj), 25), np.float32)
        for q in range(5):
            for p in range(5):
                out[:, q * 5 + p] = delta[cj * 4 + q, ci * 4 + p]
                dt[:, q * 5 + p] = self.dirt[cj * 4 + q, ci * 4 + p]
        # the 1 m dirt everything else reads (plants, dust, sound): the tread, never lost between two points
        wide = np.minimum(blur(np.minimum(self.dirt, 1.0), 1.5) * 1.5, 1.0) * np.maximum(1.0, blur(self.dirt, 3.0) / np.maximum(blur(np.minimum(self.dirt, 1.0), 3.0), 1e-3))
        return C.astype(np.float32), wide[::4, ::4].astype(np.float32), (cj * N + ci).astype(np.int32), out, dt
