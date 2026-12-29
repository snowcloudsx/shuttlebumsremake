"""The trail's shape in the ground, at 25 cm."""
import numpy as np
from base import *

REACH = 9.0          # metres either side of the line that can be touched


class Key:
    """A value along the trail from a few (s, value) points, eased between them."""
    def __init__(self, pts):
        pts = sorted(pts)
        self.s = np.array([p[0] for p in pts], float)
        self.v = np.array([p[1] for p in pts], float)

    def __call__(self, s):
        s = np.asarray(s, float)
        i = np.clip(np.searchsorted(self.s, s, side="right") - 1, 0, len(self.s) - 2)
        a, b = self.s[i], self.s[i + 1]
        return self.v[i] + (self.v[i + 1] - self.v[i]) * ss(0, 1, np.where(b > a, (s - a) / np.maximum(b - a, 1e-6), 1.0))


def project(line):
    """For every 25 cm point near the line: how far along (s) and how far to the right (d) it is."""
    S = np.full((FN, FN), -1.0, np.float32)
    A = np.full((FN, FN), 1e9, np.float32)
    D = np.zeros((FN, FN), np.float32)
    R = int(REACH * 4) + 1
    off = np.arange(-R, R + 1)
    for q in range(0, len(line.s)):
        x, z = line.p[q]
        ci = int(round((x + HALF) * 4))
        cj = int(round((z + HALF) * 4))
        i = off + ci
        j = off + cj
        i = i[(i >= 0) & (i < FN)]
        j = j[(j >= 0) & (j < FN)]
        dx = i / 4.0 - HALF - x
        dz = (j / 4.0 - HALF - z)[:, None]
        d2 = dx * dx + dz * dz
        sl = (slice(j[0], j[-1] + 1), slice(i[0], i[-1] + 1))
        better = d2 < A[sl]
        A[sl] = np.where(better, d2, A[sl])
        S[sl] = np.where(better, line.s[q] + dx * line.t[q, 0] + dz * line.t[q, 1], S[sl])
        D[sl] = np.where(better, dx * line.n[q, 0] + dz * line.n[q, 1], D[sl])
    near = A < REACH * REACH
    # (past either end the sideways distance means nothing: use the real one)
    A = np.sqrt(np.where(near, A, 0))
    D = np.where((S < 0) | (S > line.L), np.copysign(A, D), D)
    return near, np.clip(S, 0, line.L), D
