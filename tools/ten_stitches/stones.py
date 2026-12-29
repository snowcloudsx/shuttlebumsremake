"""Rocks, slabs, roots and logs as real meshes: what is drawn is also what the tyres hit."""
import numpy as np
from base import *

CHUNK = 16.0


def _ico(sub):
    t = (1 + 5 ** 0.5) / 2
    v = np.array([[-1, t, 0], [1, t, 0], [-1, -t, 0], [1, -t, 0], [0, -1, t], [0, 1, t], [0, -1, -t], [0, 1, -t], [t, 0, -1], [t, 0, 1], [-t, 0, -1], [-t, 0, 1]], float)
    f = [[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8],
         [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9], [4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1]]
    v /= np.linalg.norm(v, axis=1)[:, None]
    v = [tuple(p) for p in v]
    for _ in range(sub):
        mid = {}
        nf = []

        def m(a, b):
            k = (min(a, b), max(a, b))
            if k not in mid:
                p = (np.array(v[a]) + np.array(v[b])) / 2
                v.append(tuple(p / np.linalg.norm(p)))
                mid[k] = len(v) - 1
            return mid[k]
        for a, b, c in f:
            ab, bc, ca = m(a, b), m(b, c), m(c, a)
            nf += [[a, ab, ca], [b, bc, ab], [c, ca, bc], [ab, bc, ca]]
        f = nf
    return np.array(v), np.array(f)


ICO = [_ico(k) for k in range(4)]
n5, n6 = Noise(21), Noise(22)


def normals(v, f):
    a, b, c = v[f[:, 0]], v[f[:, 1]], v[f[:, 2]]
    fn = np.cross(b - a, c - a)
    out = np.zeros_like(v)
    for k in range(3):
        np.add.at(out, f[:, k], fn)
    return out / np.maximum(np.linalg.norm(out, axis=1), 1e-9)[:, None]


def rot(yaw, tx=0.0, tz=0.0):
    cy, sy = np.cos(yaw), np.sin(yaw)
    R = np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]])
    up = np.array([tx, 1.0, tz])             # leans the top towards (tx, tz): up = a slope's normal
    up /= np.linalg.norm(up)
    ax = np.cross([0, 1, 0], up)
    s = np.linalg.norm(ax)
    if s > 1e-6:
        ax /= s
        c = up[1]
        K = np.array([[0, -ax[2], ax[1]], [ax[2], 0, -ax[0]], [-ax[1], ax[0], 0]])
        R = (np.eye(3) + s * K + (1 - c) * K @ K) @ R
    return R


def _clip(poly, n, d):
    """The part of a flat polygon on the inner side of the plane n.p = d."""
    out = []
    k = len(poly)
    dist = [p[0] * n[0] + p[1] * n[1] + p[2] * n[2] - d for p in poly]
    for i in range(k):
        a, b = poly[i], poly[(i + 1) % k]
        da, db = dist[i], dist[(i + 1) % k]
        if da <= 0:
            out.append(a)
        if (da < 0 < db) or (db < 0 < da):
            t = da / (da - db)
            out.append((a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t))
    return out


def block(rng, flat=0.8, square=0.0, bevels=5, level=False):
    """A piece of broken bedrock in a unit ball: flat faces, one of them its top. Returns [polygon (k, 3)], the top first."""
    N_ = [np.array([rng.normal(0, 0.05), 1.0, rng.normal(0, 0.05)]) * ([0, 1, 0] if level else [1, 1, 1])]
    D = [1.0 - 0.40 * flat * rng.uniform(0.85, 1.1)]
    k = 4 if square > 0 else int(rng.integers(5, 8))
    a0 = 0.0 if square > 0 else rng.uniform(0, 6.283)
    for i in range(k):
        az = a0 + 2 * np.pi * i / k + rng.normal(0, 0.13 if square > 0 else 0.30)
        el = rng.uniform(0.0, 0.42) if square == 0 else rng.uniform(0.02, 0.2)
        N_.append(np.array([np.cos(az) * np.cos(el), np.sin(el), np.sin(az) * np.cos(el)]))
        D.append(rng.uniform(0.70, 0.98) if square == 0 else rng.uniform(0.84, 0.96))
    for i in range(bevels):
        az = rng.uniform(0, 6.283)
        el = rng.uniform(0.35, 1.15)
        N_.append(np.array([np.cos(az) * np.cos(el), np.sin(el), np.sin(az) * np.cos(el)]))
        D.append(rng.uniform(0.80, 1.0) if square == 0 else rng.uniform(0.95, 1.12))
    N_.append(np.array([0.0, -1.0, 0.0]))
    D.append(1.0)
    N_ = [n / np.linalg.norm(n) for n in N_]
    out = []
    for i, n in enumerate(N_):
        u = np.cross(n, [0.3, 0.2, 0.93] if abs(n[1]) > 0.9 else [0, 1, 0])
        u /= np.linalg.norm(u)
        v = np.cross(n, u)
        c = n * D[i]
        poly = [tuple(c + 4 * (sx * u + sy * v)) for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        for j, m in enumerate(N_):
            if j != i and poly:
                poly = _clip(poly, m, D[j])
        if len(poly) >= 3:
            q = np.array(poly)
            if np.dot(np.cross(q[1] - q[0], q[2] - q[0]), n) < 0:
                q = q[::-1]
            out.append(q)
        elif i == 0:
            out.append(None)
    return out


PEBBLES = None


class Stones:
    cap = None                 # (x, z) -> how far a root may stand out there (features.py)

    def __init__(self, ground, dirt, seed=5):
        """ground(x, z) -> height, dirt(x, z) -> 0..1 tread"""
        self.g = ground
        self.d = dirt
        self.rng = np.random.default_rng(seed)
        self.items = []             # (kind, verts, faces, normals, colours, solid)
        self.clear = []             # (x, z, r): no roots here (just before a step they'd kick the back wheel up)
        self.discs = []             # (x, z, radius, top height over the ground, in tread) of every solid rock

    # ------------------------------------------------------------ stone
    def rock(self, x, z, rx, rz, h, yaw=None, tilt=None, flat=0.8, cuts=9, detail=None, moss=0.5, tone=None, deep=None, solid=True, seed=None, lift=0.0, sharp=16.0, bury=0.55):
        """A boulder / embedded stone `h` metres proud of the ground. flat: how level and wide its top is;
        tilt: 1 = lies with the slope, 0 = level (default: mostly with the slope)."""
        rng = self.rng if seed is None else np.random.default_rng(seed)
        yaw = rng.uniform(0, 6.283) if yaw is None else yaw
        R = max(rx, rz)
        e = max(R * 0.6, 0.25)
        gy = float(self.g(x, z))
        sx = float(self.g(x + e, z) - self.g(x - e, z)) / (2 * e)
        sz = float(self.g(x, z + e) - self.g(x, z - e)) / (2 * e)
        tl = (0.75 if h < 0.5 else 0.35) if tilt is None else tilt
        jx, jz = rng.normal(0, 0.06, 2)
        slope = np.hypot(sx, sz)
        ry = deep if deep is not None else max(h * 0.5 + slope * R * 0.6 + 0.12, min(R * bury, 0.9), h * 0.62)
        if detail is None:
            detail = 1 if R < 0.24 else (2 if R < 1.5 else 3)
        V, F = ICO[detail]
        n = rng.normal(0, 1, (cuts, 3))
        n[:, 1] *= 0.55
        n /= np.linalg.norm(n, axis=1)[:, None]
        dist = rng.uniform(0.70, 0.98, cuts)
        top = np.array([rng.normal(0, 0.07), 1.0, rng.normal(0, 0.07)])
        n = np.vstack([n, top / np.linalg.norm(top)])
        dist = np.append(dist, 1.0 - 0.42 * flat)
        dt = np.maximum(V @ n.T, 1e-3)
        q = np.minimum(dist / dt, 1.25)
        r = -np.log(np.exp(-sharp * q).sum(1) + np.exp(-sharp * 1.12)) / sharp
        P = V * r[:, None]
        o = rng.uniform(0, 90)
        amp = 0.05 if detail > 1 else 0.03
        if detail > 1 and R > 0.7:                 # the scars and hollows weather leaves
            P += V * (0.07 * n6(P[:, 0] * 1.1 + o + P[:, 1] * 0.8, P[:, 2] * 1.1 - o, 1.0, 2))[:, None]
        P += V * (amp * n5(P[:, 0] * 2.3 + o + P[:, 1], P[:, 2] * 2.3 + o - P[:, 1]))[:, None]
        P = P * [rx, ry, rz]
        P = P @ rot(yaw, -(sx + jx) * tl, -(sz + jz) * tl).T
        inner = np.hypot(P[:, 0], P[:, 2]) < R * 0.45
        up = P[:, 1] > 0
        pick = inner & up
        crown = P[pick, 1].max() if pick.any() else P[:, 1].max()
        P += [x, gy + h - crown + lift, z]
        gr = self.g(P[:, 0], P[:, 2])
        under = P[:, 1] < gr - 0.04
        F = F[~under[F].all(1)]
        if len(F) == 0:
            return None
        used, inv = np.unique(F, return_inverse=True)
        F = inv.reshape(-1, 3)
        P = P[used]
        gr = gr[used]
        N_ = normals(P, F)
        col = self.stone_colour(P, N_, gr, moss, tone, rng)
        self.items.append(("rock", P, F, N_, col, solid))
        if solid:
            self.discs.append((x, z, R * 0.85, h, float(self.d(x, z)) > 0.5))
        return P[:, 1].max()

    def broken(self, x, z, rx, rz, h, yaw=None, tilt=None, flat=0.8, square=0.0, moss=0.4, tone=None, deep=None, solid=True, bevels=5, lean=(0.0, 0.0), jit=0.05, clear=0.12, soft=0.3, plane=None, bed=False):
        """A block of broken bedrock: flat faces, hard edges, `h` metres proud of the ground."""
        rng = self.rng
        yaw = rng.uniform(0, 6.283) if yaw is None else yaw
        R = max(rx, rz)
        e = max(R * 0.6, 0.25)
        gy = float(self.g(x, z))
        sx = float(self.g(x + e, z) - self.g(x - e, z)) / (2 * e)
        sz = float(self.g(x, z + e) - self.g(x, z - e)) / (2 * e)
        tl = (0.85 if h < 0.3 else 0.4) if tilt is None else tilt
        if bed:                               # part of the tread: lies in the ground as it is there, no side of it standing up
            a, c = np.meshgrid(np.linspace(-0.95, 0.95, 7), np.linspace(-0.95, 0.95, 7))
            q = a * a + c * c < 1.0
            a, c = a[q] * R, c[q] * R
            gg = self.g(x + a, z + c)
            A = np.stack([np.ones(len(a)), a, c], 1)
            k = np.linalg.lstsq(A, gg, rcond=None)[0]
            k[0] -= max(float((A @ k - gg).max()) - 0.012, 0.0)
            plane = (k[1], k[2], k[0])
            jit = 0.0
        if plane is not None:                 # (its top lies exactly so: slope in x, slope in z, height)
            sx, sz, gy = plane
            tl = 1.0
        slope = np.hypot(sx, sz)
        ry = deep if deep is not None else max((h + slope * R * 0.9 + clear) * 0.62, min(R * 0.5, 0.7))
        faces = block(rng, flat, square, bevels, plane is not None)
        M = rot(yaw, -(sx + rng.normal(0, jit) + lean[0]) * tl, -(sz + rng.normal(0, jit) + lean[1]) * tl).T
        sc = np.array([rx, ry, rz])
        faces = [None if f is None else (f * sc) @ M for f in faces]
        if faces[0] is None:
            crown = max(f[:, 1].max() for f in faces[1:])
        else:
            crown = faces[0][:, 1].mean()
            if tl > 0.8:                      # (tilted, its top isn't over its middle: on a chute that stood every stone 5 cm proud)
                mid_ = faces[0].mean(0)
                crown -= sx * mid_[0] + sz * mid_[2]
        off = np.array([x, gy + h - crown, z])
        P, F, N_ = [], [], []
        v0 = 0
        mid = off + np.array([0, crown - ry, 0])
        big = R > 0.75
        for f in faces:
            if f is None:
                continue
            f = f + off
            if (f[:, 1] < self.g(f[:, 0], f[:, 2]) - 0.04).all():
                continue
            fn = np.zeros(3)
            for i in range(1, len(f) - 1):
                fn += np.cross(f[i] - f[0], f[i + 1] - f[0])
            fn /= max(np.linalg.norm(fn), 1e-9)
            if big:                       # a middle point, so a wide face isn't one flat tone
                c = f.mean(0) + fn * R * rng.normal(0.02, 0.012)
                q = np.vstack([f, c])
                t = [[i, (i + 1) % len(f), len(f)] for i in range(len(f))]
            else:
                q = f
                t = [[0, i, i + 1] for i in range(1, len(f) - 1)]
            r_ = q - mid
            r_ /= np.linalg.norm(r_, axis=1)[:, None]
            nn = fn * (1 - soft) + r_ * soft            # edges worn a little round, to the eye
            P.append(q)
            N_.append(nn / np.linalg.norm(nn, axis=1)[:, None])
            F += [[a + v0, b + v0, c_ + v0] for a, b, c_ in t]
            v0 += len(q)
        if not P:
            return None
        P, N_, F = np.vstack(P), np.vstack(N_), np.array(F)
        gr = self.g(P[:, 0], P[:, 2])
        self.items.append(("rock", P, F, N_, self.stone_colour(P, N_, gr, moss, tone, rng), solid))
        if solid:
            self.discs.append((x, z, R * 0.85, h, float(self.d(x, z)) > 0.5))
        return P[:, 1].max()

    def pebble(self, x, z, r, solid=False):
        """Thrown gravel: one of a few little blocks, sitting on the ground."""
        global PEBBLES
        rng = self.rng
        if PEBBLES is None:
            PEBBLES = []
            q = np.random.default_rng(3)
            while len(PEBBLES) < 24:
                fs = [f for f in block(q, 0.5, 0.0, 1) if f is not None and f[:, 1].mean() > -0.8]
                P, F, N_, v0 = [], [], [], 0
                for f in fs:
                    fn = np.cross(f[1] - f[0], f[2] - f[0])
                    fn /= max(np.linalg.norm(fn), 1e-9)
                    P.append(f)
                    N_.append(np.tile(fn, (len(f), 1)))
                    F += [[v0, v0 + i, v0 + i + 1] for i in range(1, len(f) - 1)]
                    v0 += len(f)
                PEBBLES.append((np.vstack(P), np.array(F), np.vstack(N_)))
        P, F, N_ = PEBBLES[int(rng.integers(len(PEBBLES)))]
        M = rot(rng.uniform(0, 6.283), rng.normal(0, 0.25), rng.normal(0, 0.25)).T
        P = (P * [r, r * 0.62, r * rng.uniform(0.65, 1.0)]) @ M + [x, float(self.g(x, z)) + r * 0.28, z]
        N_ = N_ @ M
        c = np.array([0.50, 0.46, 0.40]) * rng.uniform(0.72, 1.12)
        col = np.clip(c[None] * (0.86 + 0.2 * np.clip(N_[:, 1:2], -0.5, 1)), 0, 1)
        self.items.append(("rock", P, F, N_, col, solid))

    def stone_colour(self, P, N_, gr, moss, tone, rng):
        base = np.array([0.535, 0.535, 0.525]) if tone is None else np.array(tone, float)
        base = base * rng.uniform(0.80, 1.14) + rng.normal(0, 0.011, 3)
        up = N_[:, 1]
        m = n5(P[:, 0] * 1.0, P[:, 2] * 1.0 + P[:, 1], 2.2, 2)
        c = base[None] * (0.92 + 0.16 * m + 0.10 * np.clip(up, -0.4, 1))[:, None]
        # lichen
        li = ss(0.35, 0.6, n6(P[:, 0], P[:, 2] - P[:, 1], 3.1))
        c = lerp(c, np.array([0.69, 0.70, 0.62]), 0.5 * li[:, None])
        t = self.d(P[:, 0], P[:, 2])
        over = P[:, 1] - gr
        # where it meets the ground: earth washed onto it
        low = 1 - ss(0.0, 0.09, over)
        c = lerp(c, np.array([0.36, 0.285, 0.21]), (0.62 * low * (1 - 0.6 * ss(0.6, 0.95, up)))[:, None])
        # tyres scuff the top pale and brown it with dust; nothing grows there
        wear = ss(0.35, 0.9, t) * ss(0.35, 0.85, up)
        c = lerp(c, np.array([0.62, 0.585, 0.52]), (0.30 * wear)[:, None])
        # moss on top and in the shade, away from the tyres
        mm = moss * ss(0.1, 0.6, up + 0.3 * m) * ss(-0.25, 0.25, n6(P[:, 0], P[:, 2], 0.8, 2) + (moss - 0.5)) * (1 - ss(0.1, 0.55, t)) * (0.55 + 0.45 * ss(0.0, 0.25, over))
        c = lerp(c, np.array([0.27, 0.34, 0.13]) * (0.85 + 0.3 * m)[:, None], np.clip(mm * 1.15, 0, 0.95)[:, None])
        return np.clip(c, 0.03, 1)

    def sheet(self, fn, u0, u1, v0, v1, step, height, edge, tone=None, moss=0.4, cracks=(), solid=True, paint=None):
        """An exposed slab of bedrock: a grid in (u, v) = (along, across), fn(u, v) -> x, z. height(x, z, u, v) =
        its top; `edge(u, v)` 1 inside .. 0 at its ragged border, where it dives into the ground."""
        nu = int(round((u1 - u0) / step)) + 1
        nv = int(round((v1 - v0) / step)) + 1
        U, V = np.meshgrid(np.linspace(u0, u1, nu), np.linspace(v0, v1, nv), indexing="ij")
        X, Z = fn(U, V)
        e = edge(U, V)
        Y = height(X, Z, U, V)
        G = self.g(X, Z)
        Y = np.where(e > 0, lerp(G - 0.35, Y, ss(0.0, 0.32, e)), G - 0.5)
        dark = np.zeros_like(Y)
        for cu, cv, ang, dep, wid in cracks:
            w = np.abs((U - cu) * np.sin(ang) - (V - cv) * np.cos(ang) + 0.22 * n5(U, V, 0.7) + 0.06 * n6(U, V, 2.3))
            Y -= dep * np.exp(-(w / wid) ** 2)
            dark = np.maximum(dark, 0.7 * np.exp(-(w / (wid * 1.1)) ** 2))
        # water runs down it after every rain
        dark = np.maximum(dark, 0.36 * ss(0.15, 0.55, n6(U * 0.10, V, 1.35, 2)))
        P = np.stack([X, Y, Z], -1).reshape(-1, 3)
        idx = np.arange(nu * nv).reshape(nu, nv)
        a, b, c, d = idx[:-1, :-1].ravel(), idx[1:, :-1].ravel(), idx[1:, 1:].ravel(), idx[:-1, 1:].ravel()
        F = np.concatenate([np.stack([a, b, c], 1), np.stack([a, c, d], 1)])
        nr = normals(P, F)
        if nr[:, 1].mean() < 0:
            F = F[:, ::-1]
            nr = -nr
        gr = G.ravel()
        F = F[~(P[:, 1] < gr - 0.05)[F].all(1)]
        used, inv = np.unique(F, return_inverse=True)
        F = inv.reshape(-1, 3)
        P, nr, gr = P[used], nr[used], gr[used]
        col = lerp(self.stone_colour(P, nr, gr, moss, tone, self.rng), np.array([0.21, 0.20, 0.18]), dark.ravel()[used][:, None])
        if paint is not None:
            col = np.clip(paint(U.ravel()[used], V.ravel()[used], P, nr, col), 0, 1)
        self.items.append(("rock", P, F, nr, col, solid))

    # ------------------------------------------------------------ wood
    def tube(self, pts, rad, sides=6, squash=0.85, bark=(0.31, 0.235, 0.165), worn=(0.60, 0.49, 0.37), moss=0.0, solid=True, caps=False, flat_top=None, wood=(0.62, 0.49, 0.33), rough=0.06, cull=True, weather=False):
        pts = np.asarray(pts, float)
        rad = np.broadcast_to(np.asarray(rad, float), (len(pts),)).copy()
        t = np.gradient(pts, axis=0)
        t /= np.linalg.norm(t, axis=1)[:, None]
        x = np.cross(t, [0, 1, 0])
        x /= np.maximum(np.linalg.norm(x, axis=1), 1e-6)[:, None]
        y = np.cross(x, t)
        an = np.arange(sides) / sides * 2 * np.pi + (np.pi / 2 if flat_top is None else np.pi / 2 + np.pi / sides)
        D = x[:, None] * np.cos(an)[None, :, None] + y[:, None] * (np.sin(an) * squash)[None, :, None]
        o = self.rng.uniform(0, 50)
        lump = 1 + rough * n5(np.arange(len(pts))[:, None] * 0.7 + o, an[None] * 1.3 + o, 1.0)
        P = pts[:, None] + D * (rad[:, None] * lump)[..., None]
        if flat_top is not None:
            lid = pts[:, 1] + rad * flat_top
            P[..., 1] = np.minimum(P[..., 1], lid[:, None])
        P = P.reshape(-1, 3)
        n = len(pts)
        i = np.arange(n - 1)[:, None] * sides + np.arange(sides)[None]
        k = np.arange(n - 1)[:, None] * sides + (np.arange(sides)[None] + 1) % sides
        a, b, c, d = i.ravel(), k.ravel(), (k + sides).ravel(), (i + sides).ravel()
        F = np.concatenate([np.stack([a, b, c], 1), np.stack([a, c, d], 1)])
        N_ = normals(P, F)
        out = (N_ * (P - np.repeat(pts, sides, 0))).sum(1).mean()
        if out < 0:
            F = F[:, ::-1]
            N_ = -N_
        gr = self.g(P[:, 0], P[:, 2])
        tr = self.d(P[:, 0], P[:, 2])
        up = N_[:, 1]
        m = n5(P[:, 0], P[:, 2] + P[:, 1], 3.0)
        col = np.array(bark)[None] * (1 + 0.22 * m)[:, None]
        wear = ss(0.5, 0.95, tr) * ss(0.25, 0.85, up)
        col = lerp(col, np.array(worn), (0.85 * wear)[:, None])
        if flat_top is not None:
            col = lerp(col, np.array([0.56, 0.52, 0.45] if weather else wood) * (1 + 0.16 * m)[:, None], ss(0.7, 0.95, up)[:, None])
            moss_top = 1 - ss(0.75, 0.95, up)
        if moss > 0:
            mm = moss * ss(0.2, 0.7, up) * ss(-0.3, 0.2, n6(P[:, 0], P[:, 2], 0.9, 2)) * (1 - ss(0.2, 0.6, tr))
            if flat_top is not None:
                mm = mm * moss_top
            col = lerp(col, np.array([0.27, 0.35, 0.13]), np.clip(mm, 0, 0.95)[:, None])
        parts = [(P, F, N_, col)]
        if caps:
            for e, sgn in ((0, -1), (n - 1, 1)):
                ring = P[e * sides:e * sides + sides]
                ctr = ring.mean(0)
                CP = np.vstack([ring, ctr])
                CF = np.array([[q, (q + 1) % sides, sides] for q in range(sides)])
                nn = t[e] * sgn
                if np.dot(np.cross(CP[1] - CP[0], CP[-1] - CP[0]), nn) < 0:
                    CF = CF[:, ::-1]
                cc = np.tile(np.array(wood), (sides + 1, 1))
                cc[:sides] *= 0.72
                parts.append((CP, CF, np.tile(nn, (sides + 1, 1)), cc))
        for P_, F_, NN, C_ in parts:
            if cull:
                g_ = self.g(P_[:, 0], P_[:, 2])
                F_ = F_[~(P_[:, 1] < g_ - 0.03)[F_].all(1)]
                if len(F_) == 0:
                    continue
                used, inv = np.unique(F_, return_inverse=True)
                P_, NN, C_, F_ = P_[used], NN[used], C_[used], inv.reshape(-1, 3)
            self.items.append(("wood", P_, F_, NN, np.clip(C_, 0.02, 1), solid))

    def root(self, x0, z0, x1, z1, r=0.05, proud=0.6, wig=0.12, dip=True, taper=0.45, solid=True, seed=None):
        """A root lying across the ground from (x0, z0) to (x1, z1), `proud` x its thickness showing, going under now and then."""
        rng = self.rng if seed is None else np.random.default_rng(seed)
        L = np.hypot(x1 - x0, z1 - z0)
        n = max(int(L / 0.17), 5)
        t = np.linspace(0, 1, n + 1)
        dx, dz = (x1 - x0) / L, (z1 - z0) / L
        ph = rng.uniform(0, 6.28, 2)
        w = wig * np.sin(np.pi * np.clip(t * 1.1, 0, 1)) * (np.sin(ph[0] + t * L * 1.9) + 0.55 * np.sin(ph[1] + t * L * 4.1))
        x = x0 + dx * L * t - dz * w
        z = z0 + dz * L * t + dx * w
        rr = r * lerp(1.0, taper, t) * (1 + 0.14 * np.sin(ph[1] + t * L * 5.0))
        up = proud * (0.75 + 0.35 * np.sin(ph[0] * 2 + t * L * 1.3))
        if dip:
            at = rng.uniform(0.25, 0.8)
            up = up - 1.3 * np.exp(-((t - at) * L / 0.35) ** 2)
        up = up * ss(0, 0.05, t) - 1.8 * ss(0.86, 1.0, t) - 0.4 * (1 - ss(0, 0.05, t))
        for cx, cz, cr in self.clear:                 # it goes under before it gets there, and stays under
            up = up - 1.6 * (1 - ss(cr, cr + 0.5, np.hypot(x - cx, z - cz)))
        if self.cap is not None:                      # worn low where everyone rides
            up = np.minimum(up, ((self.cap(x, z) * 1.15 / rr - 1) / 0.85 + 1) * 0.5)
        y = self.g(x, z) + rr * (2 * up - 1) * 0.85
        self.tube(np.stack([x, y, z], 1), rr, sides=6, solid=solid)

    def log(self, x0, z0, x1, z1, r0, r1, sink=0.25, sides=11, moss=0.6, y0=None, y1=None, branches=0, flat_top=None, sag=True, caps=True, solid=True, weather=False):
        L = np.hypot(x1 - x0, z1 - z0)
        n = max(int(L / 0.7), 3)
        t = np.linspace(0, 1, n + 1)
        x = lerp(x0, x1, t) + (0.05 * L * 0.12) * np.sin(t * 3.0 + x0)
        z = lerp(z0, z1, t)
        r = lerp(r0, r1, t)
        g = self.g(x, z)
        if y0 is None:
            # it lies on the ground: a straight stick resting on the high spots
            k = np.polyfit(t, g, 1)
            y = np.polyval(k, t)
            y = y + np.max(g - y) * 0.6 + r * (1 - 2 * sink) + r * 0
        else:
            y = lerp(y0, y1, t)
        P = np.stack([x, y, z], 1)
        self.tube(P, r, sides=sides, squash=1.0, bark=(0.30, 0.235, 0.17), worn=(0.55, 0.45, 0.34), moss=moss, caps=caps, flat_top=flat_top, cull=True, solid=solid, weather=weather)
        for _ in range(branches):
            a = self.rng.uniform(0.35, 0.95)
            k = int(a * n)
            dr = self.rng.normal(0, 1, 3)
            dr[1] = abs(dr[1]) + 0.4
            dr /= np.linalg.norm(dr)
            ln = self.rng.uniform(0.25, 0.8)
            b = P[k]
            q = np.array([b + dr * u for u in (0.0, ln * 0.5, ln)])
            self.tube(q, [r[k] * 0.22, r[k] * 0.17, r[k] * 0.1], sides=5, squash=1.0, bark=(0.33, 0.27, 0.2), solid=False)
        return P

    # ------------------------------------------------------------ out
    def chunks(self):
        """(cx, cz, kind, solid) -> merged verts / normals / colours / faces, by the piece's middle."""
        groups = {}
        for kind, P, F, N_, C, solid in self.items:
            c = P.mean(0)
            key = (int(np.floor((c[0] + HALF) / CHUNK)), int(np.floor((c[2] + HALF) / CHUNK)), {"rock": 0, "wood": 1}[kind], int(solid))
            groups.setdefault(key, []).append((P, F, N_, C))
        head, vs, ns, cs, fs = [], [], [], [], []
        for key in sorted(groups):
            v0 = 0
            g = groups[key]
            f = []
            for P, F, N_, C in g:
                f.append(F + v0)
                v0 += len(P)
            f = np.concatenate(f)
            head.append(list(key) + [v0, len(f) * 3])
            vs += [p[0] for p in g]
            ns += [p[2] for p in g]
            cs += [p[3] for p in g]
            fs.append(f[:, ::-1])               # (Godot's front faces are clockwise)
        cat = lambda q, t: np.concatenate(q).astype(t)
        col = cat(cs, float)
        col = np.concatenate([(np.clip(col, 0, 1) * 255).round(), np.full((len(col), 1), 255.0)], 1).astype(np.uint8)
        return {"m_head": np.array(head, np.int32), "m_v": cat(vs, np.float32), "m_n": (cat(ns, float) * 127).round().astype(np.int8), "m_c": col, "m_i": cat([f.ravel() for f in fs], np.int32)}

    def height(self, x0, z0, x1, z1, step=0.0625, solid_only=True):
        """The top of everything solid (rocks, wood and ground) on a small grid: for checking a line."""
        nx, nz = int((x1 - x0) / step) + 1, int((z1 - z0) / step) + 1
        X, Z = np.meshgrid(x0 + np.arange(nx) * step, z0 + np.arange(nz) * step)
        H = self.g(X, Z)
        for kind, P, F, N_, C, solid in self.items:
            if solid_only and not solid:
                continue
            if P[:, 0].max() < x0 or P[:, 0].min() > x1 or P[:, 2].max() < z0 or P[:, 2].min() > z1:
                continue
            for t in F:
                a, b, c = P[t]
                i0, i1 = int(max(np.ceil((min(a[0], b[0], c[0]) - x0) / step), 0)), int(min(np.floor((max(a[0], b[0], c[0]) - x0) / step), nx - 1))
                j0, j1 = int(max(np.ceil((min(a[2], b[2], c[2]) - z0) / step), 0)), int(min(np.floor((max(a[2], b[2], c[2]) - z0) / step), nz - 1))
                if i1 < i0 or j1 < j0:
                    continue
                x, z = X[j0:j1 + 1, i0:i1 + 1], Z[j0:j1 + 1, i0:i1 + 1]
                den = (b[2] - c[2]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[2] - c[2])
                if abs(den) < 1e-9:
                    continue
                w0 = ((b[2] - c[2]) * (x - c[0]) + (c[0] - b[0]) * (z - c[2])) / den
                w1 = ((c[2] - a[2]) * (x - c[0]) + (a[0] - c[0]) * (z - c[2])) / den
                w2 = 1 - w0 - w1
                q = (w0 >= 0) & (w1 >= 0) & (w2 >= 0)
                y = w0 * a[1] + w1 * b[1] + w2 * c[1]
                h = H[j0:j1 + 1, i0:i1 + 1]
                h[q] = np.maximum(h[q], y[q])
        return X, Z, H
