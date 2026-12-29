"""Where the gate, the boards, the numbered posts and the arrows stand: beside the tread, clear of rocks, trees and
every line anyone rides. scripts/ten_stitches_signs.gd builds them."""
import numpy as np
from base import *


class Spots:
    def __init__(self, g, f, st, ways):
        self.g, self.f, self.st, self.ln = g, f, st, g.line
        self.ways = ways                       # every line's points (x, z)
        self.box = np.array([[i[1][:, 0].min(), i[1][:, 0].max(), i[1][:, 2].min(), i[1][:, 2].max()] for i in st.items])
        self.trees = np.array([t[:2] for t in f.trees])
        self.taken = []

    def rock(self, x, z):
        """How far the highest stone or log here stands out of the ground."""
        q = np.nonzero((x >= self.box[:, 0] - 0.05) & (x <= self.box[:, 1] + 0.05) & (z >= self.box[:, 2] - 0.05) & (z <= self.box[:, 3] + 0.05))[0]
        y = float(bilf(self.g.G, np.array([x]), np.array([z]))[0])
        return max([0.0] + [float(self.st.items[k][1][:, 1].max()) - y for k in q])

    def find(self, s, side=0.0, near=1.3, far=3.4, clear=1.0, room=0.8, back=1.6):
        best = None
        for ds in (0.0, -0.6, 0.6, -1.2, 1.2, -back, back):
            for d in np.arange(near, far, 0.15):
                for q in ((side,) if side else (1.0, -1.0)):
                    x, z = (float(v) for v in self.ln.at(s + ds, d * q))
                    cost = d + abs(ds) * 0.35
                    if best and cost >= best[0]:
                        continue
                    if min(np.hypot(w[:, 0] - x, w[:, 1] - z).min() for w in self.ways) < clear:
                        continue
                    if np.hypot(self.trees[:, 0] - x, self.trees[:, 1] - z).min() < room or any(np.hypot(a - x, b - z) < 0.9 for a, b in self.taken):
                        continue
                    if self.rock(x, z) > 0.05:
                        continue
                    best = (cost, x, z, s + ds, d * q)
        if best:
            self.taken.append(best[1:3])
        return best


def place(g, f, st, main, alts, starts, checks, start_at, finish_at):
    ln = g.line
    ways = [main] + [np.array(a["pts"])[:, [0, 2]] for a in alts.values()]
    sp = Spots(g, f, st, ways)
    out = []

    def add(kind, spot, text="", side=0):
        if spot is None:
            print("  no room for the", kind, text)
            return
        tx, tz = ln.dir(spot[3])
        out.append({"kind": kind, "x": round(spot[1], 3), "z": round(spot[2], 3), "hx": round(float(tx), 4), "hz": round(float(tz), 4), "text": text, "side": int(side)})

    for kind, s, half in (("gate", start_at, 1.75), ("finish", finish_at, 2.3)):
        x, z = ln.at(s, 0.0)
        tx, tz = ln.dir(s)
        out.append({"kind": kind, "x": round(float(x), 3), "z": round(float(z), 3), "hx": round(float(tx), 4), "hz": round(float(tz), 4), "text": "", "side": 0, "half": half})
        for d in (-half, half):
            sp.taken.append(tuple(float(v) for v in ln.at(s, d)))
    add("board", sp.find(start_at - 5.0, near=1.9, far=4.0, clear=1.6, room=1.2))
    add("bench", sp.find(finish_at - 1.0, near=3.2, far=6.0, clear=2.4, room=1.5))
    for k, (name, s) in enumerate(starts):
        add("post", sp.find(float(s), near=1.25), "%s|%s" % (k + 1 if k < 10 else "", name))          # (ten stitches, and a knot)
    for n, a in alts.items():
        p = np.array(a["pts"])[:, [0, 2]]
        s0 = a["s0"]
        # which side of the main way it leaves on, 5 m in
        x, z = p[min(10, len(p) - 1)]
        m = main[np.argmin(np.hypot(main[:, 0] - x, main[:, 1] - z))]
        tx, tz = ln.dir(s0 + 4)
        side = np.sign((x - m[0]) * -tz + (z - m[1]) * tx) or 1.0
        add("arrow", sp.find(s0 - 1.0, side=side, near=1.2, far=3.0, clear=0.9) or sp.find(s0 - 1.0, near=1.2, far=3.4, clear=0.85), n, side)
    for k, s in enumerate(checks):
        for side in (-1.0, 1.0):
            add("check", sp.find(float(s), side=side, near=1.5, far=3.6, clear=1.0), str(k + 1), side)
    return out
