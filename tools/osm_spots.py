"""Spots and street detail for the real-city urban maps (user: "no features at all ... I want really
creative spots and more details than just buildings").

Reads assets/urban/<id>.json (written by tools/osm_city.py), rasterises it to a 1 m grid
(buildings, roads, water, trees, plazas, grass) and adds to the same file:

  "pieces": UrbanSpot pieces (the editor's own kinds, so every spot stays editable with B):
            a signature spot near the famous place, a spread of spot setups on plazas, parks and
            pavement, and street-side ledges / benches / rails / planters along the kerbs.
  "spawn":  in front of the signature spot, facing it.
  "detail": fixed street furniture for scripts/urban_city.gd: lamps, parked cars, crosswalks,
            bins, hydrants, shop awnings, rooftop units, water towers.

Piece frame (see urban_spot.gd): you ride along -Z; stairs go down toward -Z from their origin;
banks / kickers / quarters rise toward -Z; long things run along X. "r" is yaw in degrees.

    python tools/osm_spots.py            # all cities
    python tools/osm_spots.py macba
"""
import json, math, os, random, sys
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DIR = os.path.join(ROOT, "assets", "urban")
RISE, RUN = 0.17, 0.33

FREE_MAX = 9              # codes below 10 are open ground
PAVE, PLAZA, GRASS, PATH = 0, 1, 2, 3
ROAD, BUILDING, WATER, TREE, USED = 10, 20, 30, 40, 50


# ------------------------------------------------------------------ raster

class Grid:
    def __init__(s, half):
        s.half = half
        s.n = int(half * 2)
        s.g = np.zeros((s.n, s.n), np.uint8)       # [z, x]

    def idx(s, x, z):
        return int(math.floor(z + s.half)), int(math.floor(x + s.half))

    def at(s, x, z):
        i, j = s.idx(x, z)
        if i < 0 or j < 0 or i >= s.n or j >= s.n:
            return BUILDING                        # off the map counts as blocked
        return int(s.g[i, j])

    def fill_poly(s, pts, val, only_below=255):
        if len(pts) < 3:
            return
        xs = np.array([p[0] for p in pts]) + s.half
        zs = np.array([p[1] for p in pts]) + s.half
        z0, z1 = max(int(zs.min()), 0), min(int(zs.max()) + 1, s.n)
        x2, z2 = np.roll(xs, -1), np.roll(zs, -1)
        for i in range(z0, z1):
            zc = i + 0.5
            m = (zs <= zc) != (z2 <= zc)
            if not m.any():
                continue
            xi = np.sort(xs[m] + (zc - zs[m]) * (x2[m] - xs[m]) / (z2[m] - zs[m]))
            for k in range(0, len(xi) - 1, 2):
                a, b = max(int(math.ceil(xi[k] - 0.5)), 0), min(int(math.floor(xi[k + 1] - 0.5)) + 1, s.n)
                if b > a:
                    row = s.g[i, a:b]
                    row[row < only_below] = val

    def fill_line(s, pts, w, val, only_below=255):
        r = w * 0.5
        for (ax, az), (bx, bz) in zip(pts, pts[1:]):
            x0, x1 = int(min(ax, bx) - r + s.half) - 1, int(max(ax, bx) + r + s.half) + 2
            z0, z1 = int(min(az, bz) - r + s.half) - 1, int(max(az, bz) + r + s.half) + 2
            x0, z0 = max(x0, 0), max(z0, 0)
            x1, z1 = min(x1, s.n), min(z1, s.n)
            if x1 <= x0 or z1 <= z0:
                continue
            X, Z = np.meshgrid(np.arange(x0, x1) + 0.5 - s.half, np.arange(z0, z1) + 0.5 - s.half)
            dx, dz = bx - ax, bz - az
            L2 = dx * dx + dz * dz or 1e-9
            t = np.clip(((X - ax) * dx + (Z - az) * dz) / L2, 0, 1)
            d2 = (X - ax - t * dx) ** 2 + (Z - az - t * dz) ** 2
            sub = s.g[z0:z1, x0:x1]
            m = (d2 <= r * r) & (sub < only_below)
            sub[m] = val

    def rect_cells(s, cx, cz, yaw, x0, x1, z0, z1, step=0.9):
        c, sn = math.cos(math.radians(yaw)), math.sin(math.radians(yaw))
        xs = np.arange(x0, x1 + 1e-6, step)
        zs = np.arange(z0, z1 + 1e-6, step)
        X, Z = np.meshgrid(xs, zs)
        wx = cx + X * c + Z * sn
        wz = cz - X * sn + Z * c
        return wx.ravel(), wz.ravel()

    def free(s, cx, cz, yaw, box, margin=1.0, allow=FREE_MAX):
        wx, wz = s.rect_cells(cx, cz, yaw, box[0] - margin, box[1] + margin, box[2] - margin, box[3] + margin)
        i = np.floor(wz + s.half).astype(int)
        j = np.floor(wx + s.half).astype(int)
        if (i < 0).any() or (j < 0).any() or (i >= s.n).any() or (j >= s.n).any():
            return False
        return bool((s.g[i, j] <= allow).all())

    def mark(s, cx, cz, yaw, box, margin=1.5):
        wx, wz = s.rect_cells(cx, cz, yaw, box[0] - margin, box[1] + margin, box[2] - margin, box[3] + margin, 0.5)
        i = np.clip(np.floor(wz + s.half).astype(int), 0, s.n - 1)
        j = np.clip(np.floor(wx + s.half).astype(int), 0, s.n - 1)
        s.g[i, j] = np.maximum(s.g[i, j], USED)


def pts_of(flat):
    return [(flat[i], flat[i + 1]) for i in range(0, len(flat) - 1, 2)]


def rasterise(city):
    G = Grid(city["half"])
    for kind, flat in city["areas"]:
        G.fill_poly(pts_of(flat), GRASS if kind in ("grass", "pitch") else PLAZA)
    for w, flat in city["paths"]:
        G.fill_line(pts_of(flat), w, PATH, only_below=PATH)
    for w, flat in city["roads"]:
        G.fill_line(pts_of(flat), w, ROAD)
    for flat in city["water"]:
        G.fill_poly(pts_of(flat), WATER)
    for h, flat in city["buildings"]:
        G.fill_poly(pts_of(flat), BUILDING)
    for x, z in city["trees"]:
        G.fill_line([(x, z), (x + 0.01, z)], 2.4, TREE)
    return G


# ------------------------------------------------------------------ modules

def P(t, x, z, r=0.0, y=0.0, **kw):
    d = {"t": t, "x": round(x, 2), "y": round(y, 2), "z": round(z, 2), "r": r}
    d.update(kw)
    return d


def stairs_off(block_x, face_z, steps, w, rails=2, y=0.0, hubba=False):
    """A flight going down toward +Z from a block face at face_z (the block is on the -Z side)."""
    return P("hubba" if hubba else "stairs", block_x, face_z, 180, y, steps=steps, w=w,
             **({} if hubba else {"rails": rails}), top=0.0)


# Each module: (name, box (x0, x1, z0, z1) in its own frame, pieces, where)
# where: "any" (pavement / plaza), "soft" (parks too: wooden stuff)

def m_stair_block(rng):
    s = rng.choice([4, 5, 6, 7])
    h = s * RISE
    return ("stair_block", (-8, 8, -11, 3.5), [
        P("plaza", 0, -3, 0, 0, w=14.0, d=8.0, h=round(h, 2)),
        stairs_off(-3.5, 1.0, s, 6.0, rails=rng.choice([1, 2, 3])),
        stairs_off(4.0, 1.0, s, 3.0, hubba=True),
        P("ledge", 0, -5.5, 0, h, len=8.0, h=0.45),
        P("bank", 0, -8.5, 180, 0, len=3.0, h=round(h, 2), w=5.0),
        P("planter", -5.5, -5.5, 0, h, w=2.0, d=2.0),
    ], "any")


def m_three_tier(rng):
    return ("three_tier", (-8.5, 8.5, -6.5, 8), [
        P("plaza", 0, 0, 0, 0, w=16.0, d=12.0, h=0.51),
        P("plaza", 0, -1, 0, 0, w=11.0, d=8.0, h=1.02),
        P("plaza", 0, -2, 0, 0, w=6.0, d=4.0, h=1.53),
        stairs_off(-4.0, 6.0, 3, 4.0, rails=1),
        stairs_off(3.0, 3.0, 3, 3.0, rails=0, y=0.51),
        stairs_off(0.0, 0.0, 3, 2.0, rails=0, y=1.02),
        P("ledge", 5.0, 4.5, 0, 0.51, len=4.0, h=0.4),
        P("ledge", -4.0, -4.0, 90, 0.51, len=3.0, h=0.35),
    ], "any")


def m_ledge_garden(rng):
    return ("ledge_garden", (-8.5, 8.5, -6, 8), [
        P("ledge", 0, -4, 0, 0, len=8.0, h=0.45),
        P("ledge", rng.uniform(-1, 1), 0, 0, 0, len=6.0, h=0.35, d=0.6),
        P("ledge", 0, 4, 0, 0, len=10.0, h=0.55),
        P("planter", -6.5, 0, 0, 0, w=2.0, d=2.0),
        P("planter", 6.5, 0, 0, 0, w=2.0, d=2.0, h=0.6),
        P("bench", 0, 7, 0, 0, len=3.0),
    ], "any")


def m_bank_to_bank(rng):
    h = rng.choice([0.9, 1.2, 1.5])
    return ("bank_to_bank", (-3.5, 3.5, -9, 9), [
        P("bank", 0, -6, 0, 0, len=3.0, h=h, w=5.0),
        P("bank", 0, 6, 180, 0, len=3.0, h=h, w=5.0),
        P("rail", 0, 0, 90, 0, len=5.0, h=0.4),
    ], "any")


def m_gap_drop(rng):
    h = rng.choice([1.0, 1.2, 1.4])
    gap = rng.choice([2.0, 3.0, 4.0])
    return ("gap_drop", (-3.5, 3.5, -12, 4.5 + gap), [
        P("plaza", 0, -4, 0, 0, w=6.0, d=8.0, h=h),
        P("bank", 0, -9.5, 180, 0, len=3.0, h=h, w=4.0),
        P("bank", 0, gap + 1.5, 0, 0, len=3.0, h=round(h * 0.8, 2), w=5.0),
    ], "any")


def m_rail_garden(rng):
    return ("rail_garden", (-5.5, 5.5, -10.5, 6.5), [
        P("rail", -3, 0, 90, 0, len=6.0, h=0.35),
        P("rail", 0, -1, 90, 0, len=8.0, h=0.5),
        P("barrier", 3.5, -2, 90, 0, len=4.0),
        P("barrier", 3.5, 3, 90, 0, len=4.0),
        P("manual_pad", 0, -8, 90, 0, len=4.0, h=0.25, d=2.0),
    ], "any")


def m_diy(rng):
    return ("diy", (-9.5, 9.5, -9.5, 9.5), [
        P("quarter", 0, -7, 0, 0, h=1.6, rad=2.0, w=6.0),
        P("quarter", 0, 7, 180, 0, h=1.6, rad=2.0, w=6.0),
        P("funbox", 0, 0, 0, 0, h=0.6, top=2.4, ramp=1.6, w=2.4, rail=rng.choice([0, 1])),
        P("kicker", 5.5, 3, 180, 0, h=0.6),
        P("spine", -6, 0, 90, 0, h=1.0, w=3.0),
        P("wallride", 7.5, -4, 90, 0, h=2.2, w=4.0),
    ], "soft")


def m_manual_lane(rng):
    return ("manual_lane", (-2, 2, -10, 10), [
        P("manual_pad", 0, -6, 90, 0, len=4.0, h=0.2, d=2.0),
        P("manual_pad", 0, 0, 90, 0, len=4.0, h=0.3, d=2.0),
        P("manual_pad", 0, 6, 90, 0, len=4.0, h=0.25, d=2.0),
    ], "any")


def m_loading_dock(rng):
    return ("loading_dock", (-6, 6, -5, 2.5), [
        P("plaza", 0, -2, 0, 0, w=10.0, d=4.0, h=1.02),
        stairs_off(-3.0, 0.0, 6, 3.0, rails=1),
        P("ledge", 1.5, -3.3, 0, 1.02, len=5.0, h=0.3),
    ], "any")


def m_hubba_set(rng):
    s = rng.choice([6, 7, 8])
    h = round(s * RISE, 2)
    return ("hubba_set", (-6, 6, -9.5, 3.5), [
        P("plaza", 0, -2.5, 0, 0, w=10.0, d=5.0, h=h),
        stairs_off(-2.5, 0.0, s, 3.0, hubba=True),
        stairs_off(2.5, 0.0, s, 4.0, rails=3),
        P("bank", 0, -6.75, 180, 0, len=3.5, h=h, w=4.0),
    ], "any")


def m_fountain_ring(rng):
    ps = [P("planter", 0, 0, 0, 0, w=3.0, d=3.0, h=0.6)]
    for k in range(6):
        a = k * 60.0
        x, z = 5.0 * math.sin(math.radians(a)), 5.0 * math.cos(math.radians(a))
        ps.append(P("planter", x, z, a, 0, w=2.6, d=1.0, h=0.45))
    return ("fountain_ring", (-6.5, 6.5, -6.5, 6.5), ps, "any")


def m_kicker_ledge(rng):
    return ("kicker_ledge", (-2, 2, -6, 6), [
        P("kicker", 0, 4, 0, 0, h=0.5),
        P("manual_pad", 0, -2.5, 90, 0, len=5.0, h=0.45, d=1.6),
    ], "any")


MODULES = [m_stair_block, m_three_tier, m_ledge_garden, m_bank_to_bank, m_gap_drop, m_rail_garden,
           m_diy, m_manual_lane, m_loading_dock, m_hubba_set, m_fountain_ring, m_kicker_ledge]


# signature spots, in the spirit of the real ones

def sig_macba(rng):
    h = 5 * RISE
    return ("MACBA", (-14.5, 14.5, -11, 12), [
        P("plaza", 0, -5, 0, 0, w=28.0, d=10.0, h=round(h, 2)),          # the museum's raised front
        stairs_off(-9.0, 0.0, 5, 8.0, rails=2),
        P("bank", 3.0, 1.25, 180, 0, len=2.5, h=round(h, 2), w=9.0),     # the MACBA bank
        P("ledge", 0, 7, 0, 0, len=24.0, h=0.45, d=0.6),                 # the long marble ledge
        P("ledge", 2, 10.5, 0, 0, len=16.0, h=0.3, d=0.5),
        P("rail", 12.5, 9, 90, 0, len=5.0, h=0.4),
        P("ledge", -6, -7.5, 0, h, len=8.0, h=0.4),
        P("bench", 9, -7.5, 0, h, len=3.0),
    ], "any")


def sig_union(rng):
    s = 7
    h = round(s * RISE, 2)
    return ("UNION SQUARE", (-17, 17, -13, 4), [
        P("plaza", 0, -4.5, 0, 0, w=30.0, d=9.0, h=h),
        stairs_off(0.0, 0.0, s, 20.0, rails=3),                          # the big south steps
        stairs_off(-12.5, 0.0, s, 3.0, hubba=True),
        stairs_off(12.5, 0.0, s, 3.0, hubba=True),
        P("ledge", -7, -6.5, 0, h, len=8.0, h=0.45),
        P("ledge", 7, -6.5, 0, h, len=8.0, h=0.45),
        P("bank", -16.25, -4.5, 90, 0, len=2.5, h=h, w=6.0),
        P("planter", 0, -7, 0, h, w=4.0, d=2.0, h=0.6),
    ], "any")


def sig_undercroft(rng):
    ps = [P("plaza", 0, -8.2, 0, 0, w=27.0, d=0.6, h=3.6)]               # back wall
    for x in (-10.0, -3.4, 3.4, 10.0):
        for z in (-4.0, 4.5):
            ps.append(P("plaza", x, z, 0, 0, w=0.7, d=0.7, h=3.6))       # pillars
    ps.append(P("plaza", 0, -1.5, 0, 3.6, w=27.0, d=14.0, h=0.5))        # the deck overhead
    ps += [
        P("bank", -11.5, 0, 90, 0, len=2.5, h=1.2, w=8.0),
        P("bank", 11.5, 0, -90, 0, len=2.5, h=1.2, w=8.0),
        P("ledge", 0, -2.5, 0, 0, len=4.0, h=0.45),
        P("ledge", -1, 1.8, 0, 0, len=3.0, h=0.35),
        P("plaza", 6, -5.5, 0, 0, w=6.0, d=4.0, h=0.51),
        stairs_off(6.0, -3.5, 3, 4.0, rails=0),
        P("bank", -6, -6.5, 180, 0, len=2.0, h=0.8, w=4.0),
        P("rail", -5, 5.8, 0, 0, len=4.0, h=0.35),
    ]
    return ("UNDERCROFT", (-14, 14, -9, 7), ps, "any")


def sig_emb(rng):
    return ("EMB", (-15, 17, -15, 7), [
        # the Gonz gap: two blocks with a gap between, banks up the outsides
        P("plaza", -8, 0, 0, 0, w=8.0, d=7.0, h=0.9),
        P("plaza", 3, 0, 0, 0, w=8.0, d=7.0, h=0.9),
        P("bank", -13.5, 0, -90, 0, len=3.0, h=0.9, w=4.0),
        # the 7 stair off a raised plaza
        P("plaza", 0, -11, 0, 0, w=12.0, d=7.0, h=1.19),
        stairs_off(-2.0, -7.5, 7, 6.0, rails=2),
        P("bank", 4.5, -5.5, 180, 0, len=4.0, h=1.19, w=3.0),
        # the three-block ledges
        P("ledge", 13, 3, 90, 0, len=6.0, h=0.3, d=1.2),
        P("ledge", 14.2, 3, 90, 0, len=6.0, h=0.6, d=1.2),
        P("ledge", 15.4, 3, 90, 0, len=6.0, h=0.9, d=1.2),
        P("ledge", 13.8, -9, 90, 0, len=8.0, h=0.45),
    ], "any")


SIGNATURE = {"macba": sig_macba, "manhattan": sig_union, "southbank": sig_undercroft, "embarcadero": sig_emb}


def placed(module, cx, cz, yaw):
    out = []
    c, s = math.cos(math.radians(yaw)), math.sin(math.radians(yaw))
    for p in module[2]:
        q = dict(p)
        q["x"] = round(cx + p["x"] * c + p["z"] * s, 2)
        q["z"] = round(cz - p["x"] * s + p["z"] * c, 2)
        q["r"] = round((p["r"] + yaw) % 360.0, 1)
        out.append(q)
    return out


# ------------------------------------------------------------------ roads helpers

def road_segments(city):
    segs = []
    for w, flat in city["roads"]:
        pts = pts_of(flat)
        for a, b in zip(pts, pts[1:]):
            if math.dist(a, b) > 0.5:
                segs.append((a, b, w))
    return segs


def nearest_road_yaw(segs, x, z):
    best, yaw = 1e9, 0.0
    for (ax, az), (bx, bz), w in segs:
        dx, dz = bx - ax, bz - az
        L2 = dx * dx + dz * dz
        t = max(0.0, min(1.0, ((x - ax) * dx + (z - az) * dz) / L2))
        d = math.hypot(ax + t * dx - x, az + t * dz - z)
        if d < best:
            best = d
            yaw = math.degrees(math.atan2(dx, dz))      # piece X along the road
    return yaw, best


def intersections(city):
    count = {}
    for w, flat in city["roads"]:
        pts = pts_of(flat)
        for i, p in enumerate(pts):
            key = (round(p[0], 1), round(p[1], 1))
            count[key] = count.get(key, 0) + (2 if 0 < i < len(pts) - 1 else 1)
    return [k for k, v in count.items() if v >= 3]


# ------------------------------------------------------------------ generate

def generate(cid):
    path = os.path.join(DIR, cid + ".json")
    city = json.load(open(path, encoding="utf-8"))
    half = city["half"]
    rng = random.Random(sum(map(ord, cid)) * 7919)
    G = rasterise(city)
    segs = road_segments(city)
    pieces, spots = [], []

    # signature: the fitting spot nearest the centre
    sig = SIGNATURE[cid](rng)
    best = None
    for r in range(0, 260, 3):
        for k in range(max(1, int(2 * math.pi * r / 3))):
            a = 2 * math.pi * k / max(1, int(2 * math.pi * r / 3))
            x, z = r * math.cos(a), r * math.sin(a)
            if G.at(x, z) > FREE_MAX:
                continue
            ry, _ = nearest_road_yaw(segs, x, z)
            for yaw in (ry, ry + 90, ry + 180, ry + 270):
                if G.free(x, z, yaw, sig[1], 1.0):
                    best = (x, z, yaw)
                    break
            if best:
                break
        if best:
            break
    spawn = {"x": 0.0, "y": 0.0, "z": 0.0, "r": 0.0}
    if best:
        x, z, yaw = best
        pieces += placed(sig, x, z, yaw)
        G.mark(x, z, yaw, sig[1])
        spots.append([sig[0], round(x, 1), round(z, 1)])
        # start: on open ground near it with room behind for the camera, facing it (front first)
        c, s_ = math.cos(math.radians(yaw)), math.sin(math.radians(yaw))
        box = sig[1]
        found = False
        for dist in range(3, 60, 2):
            for lx, lz in ((0.0, box[3] + dist), (box[1] + dist, 0.0), (box[0] - dist, 0.0), (0.0, box[2] - dist),
                           (box[1] + dist, box[3] + dist), (box[0] - dist, box[3] + dist)):
                sx, sz = x + lx * c + lz * s_, z - lx * s_ + lz * c
                face = math.degrees(math.atan2(sx - x, sz - z))     # -Z (the bike's forward) points at the spot
                if G.at(sx, sz) <= FREE_MAX and G.free(sx, sz, face, (-2.5, 2.5, -2.0, 9.0), 0.3, allow=ROAD):
                    spawn = {"x": round(sx, 2), "y": 0.0, "z": round(sz, 2), "r": round(face % 360, 1)}
                    found = True
                    break
            if found:
                break

    # spread modules: plazas first, then parks, then any pavement; one per ~14 m at least
    cand = []
    for _ in range(9000):
        x, z = rng.uniform(-half + 12, half - 12), rng.uniform(-half + 12, half - 12)
        code = G.at(x, z)
        if code > FREE_MAX:
            continue
        pri = {PLAZA: 0, GRASS: 1, PATH: 2, PAVE: 2}[code] + rng.random()
        cand.append((pri, x, z, code))
    cand.sort()
    placed_at = [(s[1], s[2]) for s in spots]
    target = int(26 * (half / 300.0) ** 2)
    order = MODULES[:]
    n_mod = 0
    for pri, x, z, code in cand:
        if n_mod >= target:
            break
        if any(math.dist((x, z), q) < 26 for q in placed_at):
            continue
        rng.shuffle(order)
        ry, _ = nearest_road_yaw(segs, x, z)
        for mk in order:
            mod = mk(rng)
            if mod[3] == "soft" and code not in (GRASS, PLAZA):
                continue
            if mod[3] == "any" and code == GRASS and rng.random() < 0.7:
                continue
            ok = None
            for yaw in (ry, ry + 90, ry + 180, ry + 270):
                if G.free(x, z, yaw, mod[1], 1.2):
                    ok = yaw
                    break
            if ok is None:
                continue
            pieces += placed(mod, x, z, ok)
            G.mark(x, z, ok, mod[1])
            placed_at.append((x, z))
            spots.append([mod[0], round(x, 1), round(z, 1)])
            n_mod += 1
            break

    # street side: things along the kerb, parallel to the road
    street = []
    for (ax, az), (bx, bz), w in segs:
        L = math.dist((ax, az), (bx, bz))
        if w < 6 or L < 8:
            continue
        dx, dz = (bx - ax) / L, (bz - az) / L
        yaw = math.degrees(math.atan2(dx, dz)) + 90.0     # piece X along the road
        t = rng.uniform(4, 20)
        while t < L - 4:
            for side in (-1, 1):
                if rng.random() > 0.45:
                    continue
                off = w * 0.5 + 2.4
                px, pz = ax + dx * t - dz * off * side, az + dz * t + dx * off * side
                kind = rng.choice(["ledge", "ledge", "bench", "planter", "rail", "bench", "ledge", "barrier", "manual_pad"])
                box = {"ledge": (-2.6, 2.6, -0.4, 0.4), "bench": (-1.3, 1.3, -0.4, 0.4), "planter": (-1.6, 1.6, -0.6, 0.6),
                       "rail": (-2.6, 2.6, -0.3, 0.3), "barrier": (-2.1, 2.1, -0.4, 0.4), "manual_pad": (-2.6, 2.6, -0.8, 0.8)}[kind]
                if not G.free(px, pz, yaw, box, 0.6):
                    continue
                params = {"ledge": {"len": 5.0, "h": rng.choice([0.35, 0.45, 0.55])}, "bench": {"len": 2.4},
                          "planter": {"w": 3.0, "d": 1.2, "h": 0.5}, "rail": {"len": 5.0, "h": 0.4},
                          "barrier": {"len": 4.0}, "manual_pad": {"len": 5.0, "h": 0.2, "d": 1.4}}[kind]
                street.append(P(kind, px, pz, round(yaw % 360, 1), 0, **params))
                G.mark(px, pz, yaw, box, 1.0)
            t += rng.uniform(22, 40)
    pieces += street

    detail = make_detail(city, G, segs, rng)
    city["pieces"] = pieces
    city["spawn"] = spawn
    city["spots"] = spots
    city["detail"] = detail
    json.dump(city, open(path, "w", encoding="utf-8"), separators=(",", ":"), ensure_ascii=False)
    print("%-12s %3d pieces (%d spots + %d street)  lamps %d  cars %d  crossings %d  awnings %d  roof %d  towers %d  %4.0f KB" % (
        cid, len(pieces), len(spots), len(street), len(detail["lamps"]), len(detail["cars"]), len(detail["crossings"]),
        len(detail["awnings"]), len(detail["roof"]), len(detail["towers"]), os.path.getsize(path) / 1024))
    debug_map(cid, G)


def make_detail(city, G, segs, rng):
    lamps, cars, bins, hydrants, crossings, awnings, roof, towers = [], [], [], [], [], [], [], []
    inter = intersections(city)

    def near_inter(x, z, d):
        return any(abs(x - a) < d and abs(z - b) < d and math.hypot(x - a, z - b) < d for a, b in inter)

    for (ax, az), (bx, bz), w in segs:
        L = math.dist((ax, az), (bx, bz))
        if L < 4:
            continue
        dx, dz = (bx - ax) / L, (bz - az) / L
        yaw = math.degrees(math.atan2(dx, dz))
        # lamps both sides every ~26 m
        t = rng.uniform(2, 14)
        while t < L:
            for side in (-1, 1):
                off = w * 0.5 + 0.7
                px, pz = ax + dx * t - dz * off * side, az + dz * t + dx * off * side
                if G.at(px, pz) <= FREE_MAX:
                    lamps.append([round(px, 1), round(pz, 1), round(dz * side, 2), round(-dx * side, 2)])   # x, z, toward the road
                    G.mark(px, pz, 0, (-0.3, 0.3, -0.3, 0.3), 0.2)
            t += 26.0
        # bins / hydrants on the pavement
        t = rng.uniform(5, 30)
        while t < L:
            side = rng.choice((-1, 1))
            off = w * 0.5 + 1.1
            px, pz = ax + dx * t - dz * off * side, az + dz * t + dx * off * side
            if G.at(px, pz) <= FREE_MAX:
                (hydrants if rng.random() < 0.4 else bins).append([round(px, 1), round(pz, 1)])
                G.mark(px, pz, 0, (-0.3, 0.3, -0.3, 0.3), 0.3)
            t += rng.uniform(30, 55)
        # parked cars on streets that aren't the big through roads
        if 6.5 <= w <= 14:
            t = 6.0
            while t < L - 6:
                for side in (-1, 1):
                    if rng.random() < 0.38:
                        continue
                    off = w * 0.5 - 1.15
                    px, pz = ax + dx * t - dz * off * side, az + dz * t + dx * off * side
                    if near_inter(px, pz, w * 0.5 + 9) or G.at(px, pz) != ROAD:
                        continue
                    cars.append([round(px, 2), round(pz, 2), round(yaw, 1), rng.randrange(8)])
                t += 6.2
    # crossings: zebra on each road arm near a junction
    for w, flat in city["roads"]:
        if w < 6.5:
            continue
        pts = pts_of(flat)
        for i, p in enumerate(pts):
            key = (round(p[0], 1), round(p[1], 1))
            if key not in inter:
                continue
            for j in (i - 1, i + 1):
                if j < 0 or j >= len(pts):
                    continue
                q = pts[j]
                L = math.dist(p, q)
                if L < 12:
                    continue
                d = 7.0
                cx, cz = p[0] + (q[0] - p[0]) / L * d, p[1] + (q[1] - p[1]) / L * d
                crossings.append([round(cx, 2), round(cz, 2), round(math.degrees(math.atan2(q[0] - p[0], q[1] - p[1])), 1), w])
    # awnings on street-facing shop fronts; roof units; NYC water towers
    pal = city.get("palette")
    for h, flat in city["buildings"]:
        pts = pts_of(flat)
        n = len(pts)
        area = 0.5 * sum(pts[i - 1][0] * pts[i][1] - pts[i][0] * pts[i - 1][1] for i in range(n))
        if area < 0:
            pts = pts[::-1]
        for i in range(n):
            a, b = pts[i - 1], pts[i]
            L = math.dist(a, b)
            if L < 5 or h < 6:
                continue
            dx, dz = (b[0] - a[0]) / L, (b[1] - a[1]) / L
            ox, oz = dz, -dx                            # outward
            mx, mz = (a[0] + b[0]) / 2 + ox * 4, (a[1] + b[1]) / 2 + oz * 4
            if G.at(mx, mz) in (PAVE, PATH, PLAZA, ROAD, USED) and rng.random() < 0.3:
                inset = min(1.0, L * 0.15)
                awnings.append([round(a[0] + dx * inset, 2), round(a[1] + dz * inset, 2),
                                round(b[0] - dx * inset, 2), round(b[1] - dz * inset, 2), rng.randrange(6)])
        if abs(area) > 60:
            xs = [p[0] for p in pts]
            zs = [p[1] for p in pts]
            k = 0
            for _ in range(12):
                if k >= min(4, int(abs(area) / 150) + 1):
                    break
                x, z = rng.uniform(min(xs), max(xs)), rng.uniform(min(zs), max(zs))
                if inside(pts, x, z) and inside(pts, x + 1.5, z) and inside(pts, x - 1.5, z) and inside(pts, x, z + 1.5) and inside(pts, x, z - 1.5):
                    if pal == "newyork" and 12 < h < 90 and not towers and rng.random() < 0.5 or (pal == "newyork" and 12 < h < 90 and k == 0 and rng.random() < 0.4):
                        towers.append([round(x, 1), round(z, 1), round(h, 1)])
                    else:
                        roof.append([round(x, 1), round(z, 1), round(h, 1), round(rng.uniform(1.2, 3.0), 1), round(rng.uniform(1.0, 2.5), 1), round(rng.uniform(0.8, 1.6), 1)])
                    k += 1
    return {"lamps": lamps, "cars": cars, "bins": bins, "hydrants": hydrants if city.get("palette") in ("newyork", "sanfrancisco") else [],
            "crossings": crossings, "awnings": awnings, "roof": roof, "towers": towers}


def inside(pts, x, z):
    c = False
    for i in range(len(pts)):
        (x1, z1), (x2, z2) = pts[i - 1], pts[i]
        if (z1 > z) != (z2 > z) and x < (x2 - x1) * (z - z1) / (z2 - z1) + x1:
            c = not c
    return c


def debug_map(cid, G):
    """assets_src/osm/<id>_spots.ppm: what went where (grey pavement, dark roads, buildings, blue
    water, green grass, orange = spots)."""
    col = {PAVE: (150, 150, 145), PLAZA: (190, 185, 175), GRASS: (80, 120, 50), PATH: (170, 165, 155),
           ROAD: (50, 50, 55), BUILDING: (120, 90, 70), WATER: (40, 70, 110), TREE: (40, 90, 30), USED: (240, 130, 40)}
    lut = np.zeros((256, 3), np.uint8)
    for k, v in col.items():
        lut[k] = v
    img = lut[G.g]
    p = os.path.join(ROOT, "assets_src", "osm", cid + "_spots.ppm")
    with open(p, "wb") as f:
        f.write(b"P6 %d %d 255\n" % (G.n, G.n))
        f.write(img.tobytes())


if __name__ == "__main__":
    for c in (sys.argv[1:] or ["macba", "manhattan", "southbank", "embarcadero"]):
        generate(c)
