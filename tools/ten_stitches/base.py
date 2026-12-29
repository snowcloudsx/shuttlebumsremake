"""Ten Stitches trail builder: small helpers (numpy only)."""
import os, zlib, struct
import numpy as np

N = 513                    # the game's ground: 1 m grid, 512 m square
HALF = 256.0
FN = (N - 1) * 4 + 1       # the same ground at 25 cm
OUT = os.environ.get("STITCHES_TMP", "/tmp/ten_stitches")


def ss(a, b, v):
    t = np.clip((np.asarray(v, float) - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def lerp(a, b, t):
    return a + (b - a) * t


def blur(a, s):
    r = max(int(3 * s), 1)
    k = np.exp(-0.5 * (np.arange(-r, r + 1) / s) ** 2)
    k /= k.sum()
    for ax in (0, 1):
        p = np.pad(a, [(r, r) if q == ax else (0, 0) for q in (0, 1)], mode="edge")
        out = np.zeros_like(a, dtype=float)
        for i, w in enumerate(k):
            sl = [slice(None), slice(None)]
            sl[ax] = slice(i, i + a.shape[ax])
            out += w * p[tuple(sl)]
        a = out
    return a


def blur1(a, s):
    r = max(int(3 * s), 1)
    k = np.exp(-0.5 * (np.arange(-r, r + 1) / s) ** 2)
    k /= k.sum()
    a = np.asarray(a, float)
    p = np.concatenate([2 * a[0] - a[r:0:-1], a, 2 * a[-1] - a[-2:-r - 2:-1]])     # (odd ends: the slope runs on)
    return np.convolve(p, k, "valid")


def bil(a, x, z):
    """a (1 m grid) at world x, z."""
    fx = np.clip(np.asarray(x, float) + HALF, 0, N - 1.001)
    fz = np.clip(np.asarray(z, float) + HALF, 0, N - 1.001)
    i = fx.astype(int)
    j = fz.astype(int)
    u = fx - i
    v = fz - j
    return (a[j, i] * (1 - u) + a[j, i + 1] * u) * (1 - v) + (a[j + 1, i] * (1 - u) + a[j + 1, i + 1] * u) * v


def bilf(a, x, z):
    """a (25 cm grid) at world x, z."""
    fx = np.clip((np.asarray(x, float) + HALF) * 4, 0, FN - 1.001)
    fz = np.clip((np.asarray(z, float) + HALF) * 4, 0, FN - 1.001)
    i = fx.astype(int)
    j = fz.astype(int)
    u = fx - i
    v = fz - j
    return (a[j, i] * (1 - u) + a[j, i + 1] * u) * (1 - v) + (a[j + 1, i] * (1 - u) + a[j + 1, i + 1] * u) * v


def tri_up(c):
    """The game's 1 m triangles through grid c, read at 25 cm (diagonal (i+1, j) - (i, j+1))."""
    j, i = np.mgrid[0:FN, 0:FN]
    ci = np.minimum(i // 4, N - 2)
    cj = np.minimum(j // 4, N - 2)
    u = i / 4.0 - ci
    v = j / 4.0 - cj
    a = c[cj, ci]
    b = c[cj, ci + 1]
    d = c[cj + 1, ci]
    e = c[cj + 1, ci + 1]
    lo = a + (b - a) * u + (d - a) * v
    hi = e + (d - e) * (1 - u) + (b - e) * (1 - v)
    return np.where(u + v <= 1.0, lo, hi)


class Noise:
    """Smooth value noise, about -1..1, `f` cells a metre."""
    def __init__(self, seed):
        self.t = np.random.default_rng(seed).random((256, 256)) * 2 - 1

    def __call__(self, x, z, f=1.0, octaves=1):
        out = 0.0
        amp = 1.0
        tot = 0.0
        x = np.asarray(x, float)
        z = np.asarray(z, float)
        for o in range(octaves):
            c, s = np.cos(0.7 + o * 1.3), np.sin(0.7 + o * 1.3)
            px = (x * c - z * s) * f + 13.7 * o
            pz = (x * s + z * c) * f + 5.3 * o
            i = np.floor(px).astype(int)
            j = np.floor(pz).astype(int)
            u = px - i
            v = pz - j
            u = u * u * u * (u * (u * 6 - 15) + 10)
            v = v * v * v * (v * (v * 6 - 15) + 10)
            g = lambda a, b: self.t[(j + b) & 255, (i + a) & 255]
            out = out + amp * ((g(0, 0) * (1 - u) + g(1, 0) * u) * (1 - v) + (g(0, 1) * (1 - u) + g(1, 1) * u) * v)
            tot += amp
            amp *= 0.5
            f *= 2.03
        return out / tot


def write(path, entries):
    """name -> numpy array or str, deflated: read by tools/ten_stitches/pack.gd."""
    body = b""
    for name, a in entries.items():
        raw = a.encode() if isinstance(a, str) else np.ascontiguousarray(a).tobytes()
        nm = name.encode()
        body += struct.pack("<I", len(nm)) + nm + struct.pack("<I", len(raw)) + raw
    z = zlib.compress(body, 6)
    with open(path, "wb") as f:
        f.write(b"TSM1" + struct.pack("<II", len(entries), len(body)) + z)
