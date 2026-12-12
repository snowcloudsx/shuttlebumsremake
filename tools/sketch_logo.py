"""Draws the launch logo (Snow Studios) and the game icon (Loam) as clean hand-written sketches.

    <python with Pillow> tools/sketch_logo.py <out dir>

Needs potrace and rsvg-convert on the PATH. Words are written in Caveat, a handwriting font
(tools/fonts, OFL): rendered big, traced to outlines with potrace, then drawn like soft pencil -
filled, a faint second pass a little to the side, and a thin wobbly edge with overlapping ends,
on faint ruled lines with a pen underline. Fixed random seeds, so the same
input gives the same drawing.

Writes: studiologo.png (1536x1024, the boot splash), icon.png (1024), icon.ico (16-256),
and the SVGs they came from.
"""
import json, math, os, random, subprocess, sys, tempfile

from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FONT_X = os.path.join(ROOT, "assets/fonts/BarlowCondensed-ExtraBold.ttf")
FONT_M = os.path.join(ROOT, "assets/fonts/BarlowCondensed-Medium.ttf")
# handwriting: Caveat (OFL, tools/fonts/OFL-Caveat.txt), a variable font (weight 400-700)
FONT_HAND = os.path.join(ROOT, "tools/fonts/Caveat.ttf")

CREAM = "#efe7da"
CLAY = "#d4743c"
SOIL = "#120d0a"


# ------------------------------------------------------------------ outlines from the font

def text_rings(text, font_path, size, tracking=0.0, skew=0.0, weight=None):
    """Outlines of `text` as closed rings [(x, y), ...] in pixels, top-left origin, plus the box."""
    font = ImageFont.truetype(font_path, size)
    if weight is not None:
        font.set_variation_by_axes([weight])
    widths = [font.getlength(ch) for ch in text]
    w = int(sum(widths) + tracking * (len(text) - 1) + size)
    h = int(size * 1.6)
    img = Image.new("L", (w, h), 0)
    d = ImageDraw.Draw(img)
    x = size * 0.5
    for ch, cw in zip(text, widths):
        d.text((x, size * 0.2), ch, font=font, fill=255)
        x += cw + tracking
    if skew:
        # italic lean: shift rows right the higher they are
        k = math.tan(math.radians(skew))
        img = img.transform((w + int(h * abs(k)), h), Image.AFFINE, (1, k, -h * k if k > 0 else 0, 0, 1, 0),
                            resample=Image.BICUBIC)
    img = img.point(lambda v: 255 if v > 127 else 0)
    with tempfile.TemporaryDirectory() as tmp:
        pbm = os.path.join(tmp, "t.pbm")
        img.convert("1").point(lambda v: 0 if v else 255).save(pbm)   # potrace traces black
        out = subprocess.run(["potrace", "-b", "geojson", "-a", "1.0", "-O", "0.4", "-o", "-", pbm],
                             capture_output=True, text=True, check=True).stdout
    gj = json.loads(out)
    rings = []
    for f in gj["features"]:
        geo = f["geometry"]
        polys = geo["coordinates"] if geo["type"] == "MultiPolygon" else [geo["coordinates"]]
        for poly in polys:
            for ring in poly:
                rings.append([(px, img.height - py) for px, py in ring])     # geojson is y-up
    xs = [p[0] for r in rings for p in r]
    ys = [p[1] for r in rings for p in r]
    box = (min(xs), min(ys), max(xs), max(ys))
    return rings, box


def place(rings, box, cx, cy, width):
    """Scales and moves rings so the box is `width` wide, centred on (cx, cy)."""
    s = width / (box[2] - box[0])
    bx, by = (box[0] + box[2]) / 2, (box[1] + box[3]) / 2
    out = [[(cx + (x - bx) * s, cy + (y - by) * s) for x, y in r] for r in rings]
    h = (box[3] - box[1]) * s
    return out, (cx - width / 2, cy - h / 2, cx + width / 2, cy + h / 2)


# ------------------------------------------------------------------ pencil strokes

def resample(pts, step, closed=True):
    if closed and pts[0] != pts[-1]:
        pts = pts + [pts[0]]
    out = [pts[0]]
    carry = 0.0
    for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
        seg = math.hypot(x1 - x0, y1 - y0)
        t = step - carry
        while t <= seg:
            out.append((x0 + (x1 - x0) * t / seg, y0 + (y1 - y0) * t / seg))
            t += step
        carry = seg - (t - step)
    return out


class Wobble:
    """Smooth, small sideways drift along a stroke (sum of a few sines)."""
    def __init__(self, rng, amp, wavelength):
        self.w = [(rng.uniform(0.6, 1.4) * 2 * math.pi / wavelength, rng.uniform(0, 2 * math.pi),
                   amp * rng.uniform(0.5, 1.0)) for _ in range(3)]

    def __call__(self, s):
        return sum(a * math.sin(f * s + p) for f, p, a in self.w) / 2.0


def sketch_path(pts, rng, amp, closed=True, overshoot=0.0):
    """One hand-drawn pass over a line: wobbled sideways, the ends running a little past."""
    pts = resample(pts, 3.0, closed)
    if len(pts) < 3:
        return ""
    n = len(pts)
    start = rng.randrange(n) if closed else 0
    if closed:
        pts = pts[start:] + pts[1:start + 1]
        extra = int(overshoot / 3.0)
        pts = pts + pts[1:1 + extra]                 # overlap where the pencil comes round again
    wob = Wobble(rng, amp, rng.uniform(60, 140))
    out = []
    for i, (x, y) in enumerate(pts):
        a = pts[max(i - 1, 0)]
        b = pts[min(i + 1, len(pts) - 1)]
        tx, ty = b[0] - a[0], b[1] - a[1]
        ln = math.hypot(tx, ty) or 1.0
        nx, ny = -ty / ln, tx / ln
        o = wob(i * 3.0)
        out.append((x + nx * o, y + ny * o))
    if not closed and overshoot:
        (x0, y0), (x1, y1) = out[0], out[1]
        l0 = math.hypot(x1 - x0, y1 - y0) or 1
        out.insert(0, (x0 - (x1 - x0) / l0 * overshoot, y0 - (y1 - y0) / l0 * overshoot))
        (x0, y0), (x1, y1) = out[-1], out[-2]
        l1 = math.hypot(x1 - x0, y1 - y0) or 1
        out.append((x0 - (x1 - x0) / l1 * overshoot, y0 - (y1 - y0) / l1 * overshoot))
    return "M" + " L".join("%.1f,%.1f" % p for p in out)


def outline(rings, rng, color, width, amp, passes=2):
    parts = []
    for r in rings:
        for k in range(passes):
            d = sketch_path(r, rng, amp * (1.0 if k == 0 else 1.4), True, overshoot=rng.uniform(6, 18))
            op = 0.95 if k == 0 else 0.45
            sw = width if k == 0 else width * 0.6
            parts.append('<path d="%s" fill="none" stroke="%s" stroke-width="%.2f" stroke-opacity="%.2f" '
                         'stroke-linecap="round" stroke-linejoin="round"/>' % (d, color, sw, op))
    return "\n".join(parts)


def handwritten(rings, rng, color, edge, amp, ghost=(3.0, 2.0)):
    """Words written with a soft pencil: the letters filled, a faint second pass a little off
    to the side (gone over twice) and a thin wobbly edge."""
    d = rings_d(rings)
    out = ['<path d="%s" fill="%s" fill-opacity="0.22" fill-rule="evenodd" transform="translate(%.1f %.1f)"/>'
           % (d, color, ghost[0], ghost[1]),
           '<path d="%s" fill="%s" fill-opacity="0.93" fill-rule="evenodd"/>' % (d, color)]
    out.append(outline(rings, rng, color, edge, amp))
    return "\n".join(out)


def rings_d(rings):
    return " ".join("M" + " L".join("%.1f,%.1f" % p for p in r) + " Z" for r in rings)


def hatch(rings, box, rng, color, spacing, angle, width, opacity, clip_id):
    """Diagonal pencil hatching clipped to the shapes."""
    x0, y0, x1, y1 = box
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    half = math.hypot(x1 - x0, y1 - y0) / 2 + spacing
    a = math.radians(angle)
    dx, dy = math.cos(a), math.sin(a)
    nx, ny = -dy, dx
    lines = []
    k = -half
    while k <= half:
        px, py = cx + nx * k, cy + ny * k
        p0 = (px - dx * half, py - dy * half)
        p1 = (px + dx * half, py + dy * half)
        d = sketch_path([p0, p1], rng, width * 0.22, closed=False)
        op = opacity * rng.uniform(0.7, 1.0)
        lines.append('<path d="%s" fill="none" stroke="%s" stroke-width="%.2f" stroke-opacity="%.2f" '
                     'stroke-linecap="round"/>' % (d, color, width * rng.uniform(0.8, 1.15), op))
        k += spacing * rng.uniform(0.85, 1.15)
    return ('<clipPath id="%s"><path d="%s" clip-rule="evenodd"/></clipPath>\n<g clip-path="url(#%s)">\n%s\n</g>'
            % (clip_id, rings_d(rings), clip_id, "\n".join(lines)))


def guide(p0, p1, rng, color, width, opacity):
    d = sketch_path([p0, p1], rng, 0.6, closed=False, overshoot=rng.uniform(4, 12))
    return ('<path d="%s" fill="none" stroke="%s" stroke-width="%.2f" stroke-opacity="%.2f" stroke-linecap="round"/>'
            % (d, color, width, opacity))


def bezier(p0, p1, p2, p3, n=80):
    out = []
    for i in range(n + 1):
        t = i / n
        u = 1 - t
        out.append((u ** 3 * p0[0] + 3 * u * u * t * p1[0] + 3 * u * t * t * p2[0] + t ** 3 * p3[0],
                    u ** 3 * p0[1] + 3 * u * u * t * p1[1] + 3 * u * t * t * p2[1] + t ** 3 * p3[1]))
    return out


def ellipse_pts(cx, cy, rx, ry, rot, a0, a1, n=200):
    r = math.radians(rot)
    out = []
    for i in range(n + 1):
        t = math.radians(a0 + (a1 - a0) * i / n)
        x, y = rx * math.cos(t), ry * math.sin(t)
        out.append((cx + x * math.cos(r) - y * math.sin(r), cy + x * math.sin(r) + y * math.cos(r)))
    return out


def star_ring(cx, cy, r_long, r_short, waist):
    """A four-point sparkle: long vertical, shorter horizontal, pinched sides."""
    pts = []
    tips = [(0, -r_long), (r_short, 0), (0, r_long * 0.8), (-r_short, 0)]
    for i in range(4):
        x0, y0 = tips[i]
        x1, y1 = tips[(i + 1) % 4]
        for j in range(12):
            t = j / 12
            # concave side: pulled toward the centre
            mx, my = (x0 + x1) / 2 * waist, (y0 + y1) / 2 * waist
            bx = (1 - t) ** 2 * x0 + 2 * (1 - t) * t * mx + t * t * x1
            by = (1 - t) ** 2 * y0 + 2 * (1 - t) * t * my + t * t * y1
            pts.append((cx + bx, cy + by))
    return pts


def svg(w, h, body, bg=None, radius=0):
    back = ""
    if bg:
        back = '<rect width="%d" height="%d" rx="%d" fill="%s"/>' % (w, h, radius, bg)
    return ('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d">\n%s\n%s\n</svg>\n'
            % (w, h, w, h, back, body))


def render(svg_path, png_path, w, h):
    subprocess.run(["rsvg-convert", "-w", str(w), "-h", str(h), "-o", png_path, svg_path], check=True)


# ------------------------------------------------------------------ the two logos

def studio_logo(out):
    rng = random.Random(7)
    W, H = 1536, 1024
    parts = []
    snow, sbox = text_rings("Snow", FONT_HAND, 420, weight=700)
    snow, sbox = place(snow, sbox, W / 2 - 20, 430, 600)
    studios, tbox = text_rings("studios", FONT_HAND, 220, tracking=18, weight=600)
    studios, tbox = place(studios, tbox, W / 2 + 120, 600, 380)
    # faint ruled lines, like the page it was written on
    for y in (sbox[3] - 8,):
        parts.append(guide((W / 2 - 430, y), (W / 2 + 430, y), rng, CREAM, 1.2, 0.14))
    # one pen underline flourish, drawn twice
    y = tbox[3] + 26
    flourish = bezier((tbox[0] - 40, y + 6), (tbox[0] + 80, y + 20), (tbox[2] - 60, y + 4), (tbox[2] + 50, y - 22))
    for k in range(2):
        d = sketch_path(flourish, rng, 0.4 if k == 0 else 0.8, closed=False, overshoot=6)
        parts.append('<path d="%s" fill="none" stroke="%s" stroke-width="%.1f" stroke-opacity="%.2f" '
                     'stroke-linecap="round"/>' % (d, CREAM, 5.0 if k == 0 else 2.0, 0.9 if k == 0 else 0.45))
    parts.append(handwritten(snow, rng, CREAM, 2.2, 0.6))
    parts.append(handwritten(studios, rng, CREAM, 1.6, 0.4, ghost=(2.0, 1.5)))
    s = svg(W, H, "\n".join(parts), bg="#000000")
    p = os.path.join(out, "studiologo.svg")
    open(p, "w").write(s)
    render(p, os.path.join(out, "studiologo.png"), W, H)


def game_icon(out):
    rng = random.Random(11)
    S = 1024
    loam, box = text_rings("Loam", FONT_HAND, 520, weight=700)
    loam, box = place(loam, box, S / 2, S / 2 - 10, 780)
    parts = []
    # construction lines: baseline and cap height, past the letters
    for y in (box[1], box[3]):
        parts.append(guide((70, y), (S - 70, y), rng, CREAM, 2.0, 0.22))
    parts.append(handwritten(loam, rng, CLAY, 5.0, 0.8, ghost=(7.0, 5.0)))
    parts.append(outline(loam, rng, CREAM, 6.0, 0.9, passes=1))
    # a small sketched line under the word, like a trail
    trail = bezier((190, box[3] + 62), (380, box[3] + 86), (640, box[3] + 40), (850, box[3] + 58))
    parts.append('<path d="%s" fill="none" stroke="%s" stroke-width="8" stroke-opacity="0.9" stroke-linecap="round"/>'
                 % (sketch_path(trail, rng, 0.4, closed=False, overshoot=8), CREAM))
    s = svg(S, S, "\n".join(parts), bg=SOIL, radius=180)
    p = os.path.join(out, "icon.svg")
    open(p, "w").write(s)
    render(p, os.path.join(out, "icon.png"), S, S)

    # small sizes: no hatching (it turns to mush), solid clay letters with a cream edge
    loam_s, box_s = place(*text_rings("Loam", FONT_HAND, 520, weight=700), S / 2, S / 2, 880)
    small = svg(S, S, '<path d="%s" fill="%s" fill-rule="evenodd" stroke="%s" stroke-width="22" '
                'stroke-linejoin="round" paint-order="stroke"/>' % (rings_d(loam_s), CLAY, CREAM), bg=SOIL, radius=180)
    ps = os.path.join(out, "icon_small.svg")
    open(ps, "w").write(small)
    sizes = [16, 24, 32, 48, 64, 128, 256]
    frames = []
    for z in sizes:
        f = os.path.join(out, "icon_%d.png" % z)
        render(p if z >= 128 else ps, f, z, z)
        frames.append(Image.open(f).convert("RGBA"))
    frames[-1].save(os.path.join(out, "icon.ico"), sizes=[(z, z) for z in sizes], append_images=frames[:-1])
    for z in sizes:
        os.remove(os.path.join(out, "icon_%d.png" % z))


if __name__ == "__main__":
    out = sys.argv[1] if len(sys.argv) > 1 else "."
    os.makedirs(out, exist_ok=True)
    studio_logo(out)
    game_icon(out)
    print("wrote", ", ".join(sorted(os.listdir(out))))
