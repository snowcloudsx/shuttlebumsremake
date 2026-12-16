"""Real-city urban maps from OpenStreetMap (user request): MACBA, Manhattan, Southbank, Embarcadero.

Fetches buildings (with height / levels), streets, squares, parks, water and trees around a spot
from the Overpass API, projects them to metres around it (x east, z south: Godot's -Z is north),
clips to a square and writes assets/urban/<id>.json for scripts/urban_city.gd.

Map data (c) OpenStreetMap contributors, ODbL 1.0 (https://www.openstreetmap.org/copyright):
the game shows that credit at each city.

    python tools/osm_city.py            # all cities
    python tools/osm_city.py macba      # one
Then run tools/osm_spots.py: it adds the spots, the start and the street detail to the same files
(this script writes them without).
Raw Overpass answers are cached in assets_src/osm/ (not exported) so re-runs don't hit the server.
"""
import json, math, os, re, sys, time, urllib.request, urllib.parse

CITIES = {
    # id: (title, lat, lon, half size m, default building height m, palette)
    "macba": ("MACBA, Barcelona", 41.38326, 2.16648, 300, 17.0, "barcelona"),
    "manhattan": ("Union Square, Manhattan", 40.73580, -73.99070, 350, 30.0, "newyork"),
    "southbank": ("Southbank, London", 51.50620, -0.11680, 350, 14.0, "london"),
    "embarcadero": ("Embarcadero, San Francisco", 37.79520, -122.39560, 350, 20.0, "sanfrancisco"),
}
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CACHE = os.path.join(ROOT, "assets_src", "osm")
OUT = os.path.join(ROOT, "assets", "urban")
APIS = ["https://overpass-api.de/api/interpreter", "https://overpass.kumi.systems/api/interpreter",
        "https://maps.mail.ru/osm/tools/overpass/api/interpreter", "https://overpass.private.coffee/api/interpreter"]

ROAD_W = {"motorway": 16, "trunk": 14, "primary": 13, "secondary": 11, "tertiary": 9,
          "residential": 7, "unclassified": 7, "living_street": 6, "service": 4.5,
          "motorway_link": 7, "trunk_link": 7, "primary_link": 7, "secondary_link": 7, "tertiary_link": 7}
PATH_W = {"pedestrian": 4, "footway": 2.5, "path": 2.5, "cycleway": 2.2, "steps": 2.5, "track": 3}


def fetch(cid, lat, lon, half):
    os.makedirs(CACHE, exist_ok=True)
    path = os.path.join(CACHE, cid + ".json")
    if os.path.exists(path):
        return json.load(open(path, encoding="utf-8"))
    dlat = (half + 40) / 110540.0
    dlon = (half + 40) / (111320.0 * math.cos(math.radians(lat)))
    bb = "%f,%f,%f,%f" % (lat - dlat, lon - dlon, lat + dlat, lon + dlon)
    q = f"""[out:json][timeout:120];
(
  way["building"]({bb}); relation["building"]({bb});
  way["highway"]({bb});
  way["area:highway"]({bb});
  way["place"="square"]({bb}); relation["place"="square"]({bb});
  way["leisure"~"^(park|garden|playground|pitch)$"]({bb}); relation["leisure"="park"]({bb});
  way["landuse"~"^(grass|recreation_ground|village_green)$"]({bb});
  way["natural"~"^(wood|scrub)$"]({bb});
  way["man_made"="pier"]({bb});
  node["natural"="tree"]({bb});
)->.a;
(
  way["natural"="water"]({bb}); relation["natural"="water"]({bb});
  way["waterway"="riverbank"]({bb}); relation["waterway"="riverbank"]({bb});
  way["natural"="coastline"]({bb});
)->.w;
.a out geom({bb});
.w out geom;"""
    data, err = None, None
    for attempt in range(3):
        for api in APIS:
            try:
                req = urllib.request.Request(api, data=urllib.parse.urlencode({"data": q}).encode(),
                                             headers={"User-Agent": "loam-mapgen/1.0"})
                data = json.load(urllib.request.urlopen(req, timeout=180))
                break
            except Exception as e:      # busy server: try the next mirror
                err = e
                print("  %s: %s" % (api.split("/")[2], e))
        if data is not None:
            break
        time.sleep(20)
    if data is None:
        raise err
    json.dump(data, open(path, "w", encoding="utf-8"))
    time.sleep(5)
    return data


def num(s):
    if s is None:
        return None
    m = re.match(r"\s*([0-9]+(?:[.,][0-9]+)?)", str(s))
    if not m:
        return None
    v = float(m.group(1).replace(",", "."))
    if "ft" in str(s) or "'" in str(s):
        v *= 0.3048
    return v


def clip(poly, h):
    """Sutherland-Hodgman against the square |x|,|z| <= h."""
    for axis, sign in ((0, 1), (0, -1), (1, 1), (1, -1)):
        if not poly:
            return []
        out = []
        inside = lambda p: p[axis] * sign <= h
        for i in range(len(poly)):
            a, b = poly[i - 1], poly[i]
            ia, ib = inside(a), inside(b)
            if ia != ib:
                t = (sign * h - a[axis]) / (b[axis] - a[axis])
                out.append((a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t))
            if ib:
                out.append(b)
        poly = out
    return poly


def area(poly):
    return 0.5 * sum(poly[i - 1][0] * poly[i][1] - poly[i][0] * poly[i - 1][1] for i in range(len(poly)))


def simplify(poly, tol=0.25):
    out = []
    for p in poly:
        if out and abs(p[0] - out[-1][0]) < tol and abs(p[1] - out[-1][1]) < tol:
            continue
        out.append(p)
    if len(out) > 1 and abs(out[0][0] - out[-1][0]) < tol and abs(out[0][1] - out[-1][1]) < tol:
        out.pop()
    return out


def stitch(ways):
    """Join a relation's outer ways into closed rings."""
    ways = [list(w) for w in ways if len(w) > 1]
    rings = []
    while ways:
        ring = ways.pop(0)
        changed = True
        while changed and ring[0] != ring[-1]:
            changed = False
            for i, w in enumerate(ways):
                if w[0] == ring[-1]:
                    ring += w[1:]
                elif w[-1] == ring[-1]:
                    ring += w[::-1][1:]
                elif w[-1] == ring[0]:
                    ring = w[:-1] + ring
                elif w[0] == ring[0]:
                    ring = w[::-1][:-1] + ring
                else:
                    continue
                ways.pop(i)
                changed = True
                break
        rings.append(ring)
    return rings


def coast_water(lines, h):
    """Coastline ways (land on the left, water on the right) -> water polygons in the square:
    each chain clipped to the square and closed round the square's edge on its water side."""
    out = []
    for ring in stitch(lines):
        # keep the part inside the square (one crossing is enough for these spots)
        pts = [p for p in ring]
        inside = [abs(p[0]) <= h and abs(p[1]) <= h for p in pts]
        if not any(inside):
            continue
        i0 = inside.index(True)
        i1 = len(inside) - 1 - inside[::-1].index(True)
        seg = pts[max(i0 - 1, 0):min(i1 + 2, len(pts))]
        # walk the square's perimeter: parameter t in [0, 8h) clockwise from (-h, -h)
        def snap(p):
            x, z = max(-h, min(h, p[0])), max(-h, min(h, p[1]))
            d = [abs(z + h), abs(x - h), abs(z - h), abs(x + h)]
            k = d.index(min(d))
            return [(x + h), 2 * h + (z + h), 4 * h + (h - x), 6 * h + (h - z)][k], (x, z) if k % 2 else (x, -h if k == 0 else h)
        def at(t):
            t %= 8 * h
            if t < 2 * h: return (-h + t, -h)
            if t < 4 * h: return (h, -h + t - 2 * h)
            if t < 6 * h: return (h - (t - 4 * h), h)
            return (-h, h - (t - 6 * h))
        poly = clip(seg + seg[::-1][1:-1], h) if False else None
        inner = [p for p in seg]
        inner = [(max(-h, min(h, p[0])), max(-h, min(h, p[1]))) for p in inner]
        t_end, _ = snap(inner[-1])
        t_start, _ = snap(inner[0])
        cands = []
        for direction in (1, -1):
            walk = []
            t = t_end
            span = (t_start - t_end) % (8 * h) if direction == 1 else (t_end - t_start) % (8 * h)
            corners = sorted({(c - t_end) % (8 * h) if direction == 1 else (t_end - c) % (8 * h) for c in (0, 2 * h, 4 * h, 6 * h)})
            for c in corners:
                if 0 < c < span:
                    walk.append(at(t_end + c * direction))
            cands.append(inner + walk)
        # water is right of the line's direction: right of (dx, dz) is (-dz, dx) with z = south
        a, b = inner[0], inner[1]
        dx, dz = b[0] - a[0], b[1] - a[1]
        n = math.hypot(dx, dz) or 1.0
        test = ((a[0] + b[0]) / 2 - dz / n * 2.0, (a[1] + b[1]) / 2 + dx / n * 2.0)
        def contains(poly, q):
            c = False
            for i in range(len(poly)):
                p1, p2 = poly[i - 1], poly[i]
                if (p1[1] > q[1]) != (p2[1] > q[1]) and q[0] < (p2[0] - p1[0]) * (q[1] - p1[1]) / (p2[1] - p1[1]) + p1[0]:
                    c = not c
            return c
        for cand in cands:
            if contains(cand, test):
                out.append(simplify(cand))
                break
    return out


def flat(poly):
    return [round(v, 1) for p in poly for v in p]


def build(cid):
    title, lat, lon, half, default_h, palette = CITIES[cid]
    data = fetch(cid, lat, lon, half)
    kx = 111320.0 * math.cos(math.radians(lat))
    proj = lambda g: (round((g["lon"] - lon) * kx, 2), round(-(g["lat"] - lat) * 110540.0, 2))
    buildings, roads, paths, areas, water, trees, piers = [], [], [], [], [], [], []
    coast = []
    bridges = []

    def polys_of(el):
        if el["type"] == "way":
            geo = el.get("geometry", [])
            if len(geo) < 3 or el.get("nodes", [0])[0] != el.get("nodes", [1])[-1]:
                return []
            pts = [proj(g) for g in geo if g]       # out geom(bbox): nodes outside the box are null
            return [pts + [pts[0]]] if len(pts) > 2 else []
        outers = [[proj(g) for g in m.get("geometry", []) if g] for m in el.get("members", [])
                  if m.get("role") == "outer" and m.get("geometry")]
        return [r for r in stitch(outers) if len(r) > 3]

    def add_area(kind, el, dest=None):
        for poly in polys_of(el):
            p = simplify(clip(simplify(poly[:-1] if poly[0] == poly[-1] else poly), half))
            if len(p) >= 3 and abs(area(p)) > 4.0:
                (dest if dest is not None else areas).append([kind, flat(p)] if dest is None else flat(p))

    for el in data["elements"]:
        t = el.get("tags", {})
        if el["type"] == "node":
            if t.get("natural") == "tree":
                x, z = proj(el)
                if abs(x) < half - 1 and abs(z) < half - 1:
                    trees.append([round(x, 1), round(z, 1)])
            continue
        if "building" in t and t.get("building") not in ("roof", "no") and t.get("layer", "0") not in ("-1", "-2"):
            h = num(t.get("height"))
            lv = num(t.get("building:levels"))
            if h is None and lv is not None:
                h = lv * 3.3 + 1.0
            if h is None:
                h = default_h * (0.75 + 0.5 * ((el["id"] * 2654435761) % 1000) / 1000.0)
            for poly in polys_of(el):
                p = simplify(poly[:-1])
                if len(p) < 3 or abs(area(p)) < 6.0:
                    continue
                cx = sum(q[0] for q in p) / len(p)
                cz = sum(q[1] for q in p) / len(p)
                if abs(cx) > half - 2 or abs(cz) > half - 2:
                    continue
                if area(p) < 0:         # counter-clockwise in x/z-down = clockwise seen from above
                    p = p[::-1]
                buildings.append([round(min(h, 420.0), 1), flat(p)])
            continue
        if t.get("natural") == "coastline":
            coast.append([proj(g) for g in el.get("geometry", []) if g])
            continue
        hw = t.get("highway")
        if el["type"] == "way" and hw and t.get("area") != "yes" and el.get("geometry"):
            if t.get("tunnel") in ("yes", "building_passage") or t.get("layer", "0").startswith("-"):
                continue
            pts = [proj(g) for g in el["geometry"] if g]
            if len(pts) < 2:
                continue
            if hw in ROAD_W:
                w = num(t.get("width")) or ROAD_W[hw]
                lanes = num(t.get("lanes"))
                if lanes and not t.get("width"):
                    w = max(w, lanes * 3.2)
                roads.append([round(w, 1), flat(pts)])
            elif hw in PATH_W:
                w = num(t.get("width")) or PATH_W[hw]
                paths.append([round(w, 1), flat(pts)])
            if t.get("bridge") not in (None, "no"):
                bridges.append([round(w if hw in ROAD_W else (num(t.get("width")) or PATH_W.get(hw, 3)), 1), flat(pts)])
            continue
        if hw == "pedestrian" or t.get("area:highway") or t.get("place") == "square":
            add_area("plaza", el)
        elif t.get("natural") == "water" or t.get("waterway") == "riverbank":
            add_area("water", el, water)
        elif t.get("leisure") in ("park", "garden") or t.get("landuse") in ("grass", "recreation_ground", "village_green") or t.get("natural") in ("wood", "scrub"):
            add_area("grass", el)
        elif t.get("leisure") in ("playground", "pitch"):
            add_area("pitch", el)
        elif t.get("natural") == "water" or t.get("waterway") == "riverbank":
            add_area("water", el, water)
        elif t.get("man_made") == "pier":
            add_area("pier", el)

    for p in coast_water(coast, half):
        if len(p) >= 3:
            water.append(flat(p))
    trees = trees[:1500]
    out = {"id": cid, "title": title, "half": half, "palette": palette, "lat": lat, "lon": lon,
           "credit": "Map data © OpenStreetMap contributors (ODbL)",
           "buildings": buildings, "roads": roads, "paths": paths, "areas": areas,
           "water": water, "bridges": bridges, "trees": trees}
    os.makedirs(OUT, exist_ok=True)
    p = os.path.join(OUT, cid + ".json")
    json.dump(out, open(p, "w", encoding="utf-8"), separators=(",", ":"), ensure_ascii=False)
    print("bridges %d" % len(bridges)); print("%-12s buildings %4d  roads %4d  paths %4d  areas %3d  water %2d  trees %4d  %5.0f KB" % (
        cid, len(buildings), len(roads), len(paths), len(areas), len(water), len(trees), os.path.getsize(p) / 1024))


if __name__ == "__main__":
    for c in (sys.argv[1:] or CITIES):
        build(c)
