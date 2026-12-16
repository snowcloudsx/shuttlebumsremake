"""Builds assets/forest/foliage.png: the leaf cards the Forest map's plants are drawn with.
Every sprite is cut from Poly Haven scans (CC0): pine_tree_01, fern_02, shrub_03, shrub_04, grass_medium_01.
usage: python forest_atlas.py <folder with the 1k downloads> <out.png> <ffmpeg>
Cells (of 1024): bough A 0,0 512 | bough B 512,0 512 | sapling 0,512 256x512 | leafy 256,512 | dark shrub 512,512
| fern 768,512 | dry grass 256,768 | green grass 512,768 | dead twigs 768,768 (256 each)."""
import sys, subprocess, math, os
import numpy as np
src, out, FF = sys.argv[1:4]
rng = np.random.default_rng(11)

def load(fn, pix):
    n = {'rgb24': 3, 'gray': 1}[pix]
    raw = subprocess.run([FF, '-v', 'error', '-i', os.path.join(src, fn), '-vf', 'scale=1024:1024', '-f', 'rawvideo', '-pix_fmt', pix, '-'],
        capture_output=True, check=True).stdout
    return np.frombuffer(raw, np.uint8).reshape(1024, 1024, n).astype(np.float32) / 255

def sprite(name, d, a, box, base, tip):
    """box x0,y0,x1,y1; base and tip in full-picture pixels: where the stem starts and points."""
    x0, y0, x1, y1 = box
    rgb = load(f'{name}_{d}.jpg', 'rgb24')[y0:y1, x0:x1]
    al = load(f'{name}_{a}.png', 'gray')[y0:y1, x0:x1]
    al = np.clip((al - 0.3) / 0.5, 0, 1)
    return np.concatenate([rgb, al], 2), np.array(base, float) - (x0, y0), np.array(tip, float) - (x0, y0)

class Cell:
    def __init__(s, w, h):
        s.w, s.h = w, h
        s.c = np.zeros((h, w, 4), np.float32)       # premultiplied
    def stamp(s, spr, at, ang, length, tint=(1, 1, 1), squash=1.0):
        img, b, t = spr
        ax = t - b
        L = np.hypot(*ax)
        k = L / length
        ux = ax / L
        uy = np.array([-ux[1], ux[0]])
        dx, dy = math.cos(ang), -math.sin(ang)      # ang: 0 right, 90 up
        ys, xs = np.mgrid[0:s.h, 0:s.w]
        px, py = xs - at[0], ys - at[1]
        al = (px * dx + py * dy) * k
        ac = (-px * dy + py * dx) * k / squash
        sx = b[0] + ux[0] * al + uy[0] * ac
        sy = b[1] + ux[1] * al + uy[1] * ac
        ok = (sx >= 0) & (sy >= 0) & (sx < img.shape[1] - 1) & (sy < img.shape[0] - 1)
        ok &= (xs > 3) & (ys > 3) & (xs < s.w - 4) & (ys < s.h - 4)
        if not ok.any(): return
        # box filter when shrinking: average a few taps
        n = max(1, min(4, int(round(k))))
        acc = 0
        for i in range(n):
            for j in range(n):
                ox, oy = (i + .5) / n - .5, (j + .5) / n - .5
                qx = np.clip(sx[ok] + ox * k, 0, img.shape[1] - 1).astype(int)
                qy = np.clip(sy[ok] + oy * k, 0, img.shape[0] - 1).astype(int)
                p = img[qy, qx]
                acc = acc + np.concatenate([p[:, :3] * p[:, 3:], p[:, 3:]], 1)
        acc = acc / (n * n)
        acc[:, :3] = np.clip(acc[:, :3] * np.array(tint), 0, 1)
        s.c[ok] = acc + s.c[ok] * (1 - acc[:, 3:])
    def line(s, a, b, ra, rb, col):
        ys, xs = np.mgrid[0:s.h, 0:s.w]
        a = np.array(a, float); d = np.array(b, float) - a
        t = np.clip(((xs - a[0]) * d[0] + (ys - a[1]) * d[1]) / max(d @ d, 1e-6), 0, 1)
        dist = np.hypot(xs - a[0] - d[0] * t, ys - a[1] - d[1] * t)
        al = np.clip(ra + (rb - ra) * t - dist + .5, 0, 1)[..., None]
        shade = np.array(col) * rng.uniform(.85, 1.15)
        s.c = np.concatenate([shade * al, al], 2).astype(np.float32) + s.c * (1 - al)
    def done(s):
        a = s.c[..., 3:]
        rgb = s.c[..., :3] / np.maximum(a, 1e-3)
        mean = (s.c[..., :3].sum((0, 1)) / max(a.sum(), 1)) * .9
        rgb = np.where(a > .02, rgb, mean)
        return np.concatenate([rgb, a], 2)

P = math.pi
tw = sprite('pine_tree_01', 'twig_diff', 'twig_alpha', (46, 32, 224, 440), (140, 436), (128, 40))
tw2 = (tw[0][:, ::-1], np.array([tw[0].shape[1] - tw[1][0], tw[1][1]]), np.array([tw[0].shape[1] - tw[2][0], tw[2][1]]))
WOOD = (.27, .20, .15)

def pine_tint(lo=.62, hi=1.05):
    v = rng.uniform(lo, hi)
    return (v * .92 * rng.uniform(.9, 1.1), v * 1.28, v * .85 * rng.uniform(.8, 1.1))

def bough(spread, n, drop):
    c = Cell(512, 512)
    tips = []
    p = np.array([256., 506.]); ang = P / 2
    for i in range(n):
        f = i / (n - 1)
        q = p + np.array([math.cos(ang), -math.sin(ang)]) * 345 / n
        c.line(p, q, 5 - 3.4 * f, 4.6 - 3.4 * f, WOOD)
        if i >= 0:
            for sd in (-1, 1):
                a = ang + sd * rng.uniform(.65, 1.05) - 0.1 * drop * sd
                L = (1 - .72 * f) * spread * rng.uniform(.75, 1.1) * min(1, .45 + f * 2)
                r = q.copy(); m = 4
                for j in range(m):
                    r2 = r + np.array([math.cos(a), -math.sin(a)]) * L / m
                    c.line(r, r2, 2.4 - .4 * j, 2 - .4 * j, WOOD)
                    for s2 in (-1, 1):
                        if rng.random() < .62: tips.append((r2.copy(), a + s2 * rng.uniform(.35, .95), rng.uniform(46, 76)))
                    a -= sd * .1
                    r = r2
                tips.append((r, a, rng.uniform(65, 88)))
        p = q; ang += rng.uniform(-.1, .1)
    tips.append((p, ang, 88))
    rng.shuffle(tips)
    for q, a, L in tips:
        c.stamp(tw if rng.random() < .65 else tw2, q, a, L, pine_tint(), 1.25)
    return c.done()

def sapling():
    c = Cell(256, 512)
    c.line((128, 508), (130, 60), 4, 1.6, WOOD)
    for k in range(11):
        f = k / 10
        y = 440 - 350 * f
        for sd in (-1, 1):
            a = P / 2 + sd * (1.25 - .55 * f)
            L = 100 * (1 - .68 * f) * rng.uniform(.8, 1.1)
            e = np.array([128 + sd * 1., y]) + np.array([math.cos(a), -math.sin(a)]) * L
            c.line((128, y), e, 2, 1.2, WOOD)
            for g in (.4, .7, 1.):
                at = np.array([128, y]) * (1 - g) + e * g
                for s2 in (-.6, .1, .6):
                    c.stamp(tw if rng.random() < .6 else tw2, at, a + s2 + rng.uniform(-.2, .2), rng.uniform(42, 62), pine_tint(.6, 1.05), 1.25)
    for a in (-.4, .4, 0): c.stamp(tw, (130, 70), P / 2 + a, 62, pine_tint(.85, 1.1), 1.25)
    return c.done()

def leafy(leaves, n, size, tints, stem):
    c = Cell(256, 256)
    it = []
    for k in range(n):
        a = rng.uniform(.1, P - .1); r = (98 + 98 * math.sin(a) ** 1.5) * rng.uniform(.12, 1) ** .6
        it.append((128 + math.cos(a) * r, 250 - math.sin(a) * r))
    for x, y in it[::4]: c.line((128 + (x - 128) * .15, 252), (x, y), 1.8, 1, stem)
    it.sort(key=lambda q: q[1])
    for x, y in it:
        a = math.atan2(250 - y, x - 128) + rng.uniform(-.9, .9)
        v = rng.uniform(.65, 1.15) * (.7 + .45 * (250 - y) / 200)
        t = tints[rng.integers(len(tints))]
        c.stamp(leaves[rng.integers(len(leaves))], (x, y), a, rng.uniform(.7, 1.2) * size, tuple(v * q for q in t), rng.uniform(.6, 1))
    return c.done()

sh3 = [sprite('shrub_03', 'Diffuse', 'Alpha', b, p, t) for b, p, t in [
    ((26, 300, 324, 680), (190, 668), (170, 312)), ((486, 606, 774, 972), (640, 955), (620, 618)), ((468, 378, 608, 602), (545, 590), (535, 392))]]
sh4 = [sprite('shrub_04', 'Diffuse', 'Alpha', b, p, t) for b, p, t in [
    ((180, 640, 300, 960), (262, 950), (225, 660)), ((420, 385, 540, 660), (500, 645), (460, 415))]]
fr = [sprite('fern_02', 'Diffuse', 'Alpha', b, p, t) for b, p, t in [
    ((85, 100, 245, 980), (172, 968), (182, 112)), ((320, 20, 460, 780), (385, 770), (375, 25))]]
gr = [sprite('grass_medium_01', 'Diffuse', 'Alpha', b, p, t) for b, p, t in [
    ((212, 768, 504, 924), (360, 922), (360, 774)), ((598, 768, 800, 888), (700, 886), (700, 774))]]

def fern():
    c = Cell(256, 256)
    for a in (.35, 2.8, .75, 2.4, 1.15, 2., 1.57):
        c.stamp(fr[rng.integers(2)], (128, 250), a + rng.uniform(-.1, .1), 205 if .6 < a < 2.6 else 130, (1., 1.25, .9), 1.5)
    return c.done()

def grass(tints):
    c = Cell(256, 256)
    for k in range(9):
        t = tints[rng.integers(len(tints))]; v = rng.uniform(.8, 1.3)
        c.stamp(gr[rng.integers(2)], (rng.uniform(84, 172), 252), P / 2 + rng.uniform(-.2, .2), rng.uniform(90, 175), tuple(v * q for q in t), .6)
    return c.done()

def dead():
    c = Cell(256, 256)
    def rec(p, a, L, r):
        q = (p[0] + math.cos(a) * L, p[1] - math.sin(a) * L)
        c.line(p, q, r, r * .7, (.42, .38, .34))
        if r > .9:
            for s in (-1, 1):
                if rng.random() < .9: rec(q, a + s * rng.uniform(.25, .7), L * rng.uniform(.6, .85), r * .68)
    for a in (1.1, 1.6, 2.1): rec((128, 252), a, 70, 3.2)
    return c.done()

at = np.zeros((1024, 1024, 4), np.float32)
at[0:512, 0:512] = bough(150, 9, 1)
at[0:512, 512:1024] = bough(175, 7, 2)
at[512:1024, 0:256] = sapling()
at[512:768, 256:512] = leafy(sh3, 190, 30, [(.8, 1., .6), (.68, .9, .5), (.95, 1.02, .55)], (.35, .3, .18))
at[512:768, 512:768] = leafy(sh4, 230, 30, [(.6, .85, .5), (.5, .75, .45), (.8, .95, .55)], (.28, .2, .15))
at[512:768, 768:1024] = fern()
at[768:1024, 256:512] = grass([(1.15, .95, .85), (1.05, .9, .8), (.9, .9, .65)])
at[768:1024, 512:768] = grass([(1., 1.1, .8), (1.2, 1.2, .8)])
at[768:1024, 768:1024] = dead()
subprocess.run([FF, '-v', 'error', '-y', '-f', 'rawvideo', '-pix_fmt', 'rgba', '-s', '1024x1024', '-i', '-', '-frames:v', '1', out],
    input=(np.clip(at, 0, 1) * 255 + .5).astype(np.uint8).tobytes(), check=True)
