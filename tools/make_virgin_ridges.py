#!/usr/bin/env python3
"""Rebuild the Virgin Ridges map's ground from USGS 3DEP elevation data (US public domain).

    python3 tools/make_virgin_ridges.py

Writes:
  assets/maps/virgin_ridges.bin      "VRG1", u32 513, then 513x513 float32 heights (1 m cells,
                                     row 0 = north edge, column 0 = west edge: game -z / -x)
  assets/maps/virgin_ridges_far.bin  "VRF1", u32 451, f32 8.0, then 451x451 float32 heights
                                     (8 m cells, 3.6 km square, same centre and height base)
Heights are metres above the 512 m square's lowest point. Read by Terrain.virgin_heights() /
Terrain.virgin_far(). Needs numpy; nothing else (the ImageServer sends uncompressed TIFF).
"""
import os
import struct
import sys
import time
import urllib.request

import numpy as np

# UTM zone 12N (EPSG:32612): the ridges south of Virgin, Utah
CX, CY = 307340.0, 4115740.0
N = 513
FAR_N, FAR_CELL = 451, 8.0
URL = ("https://elevation.nationalmap.gov/arcgis/rest/services/3DEPElevation/ImageServer/exportImage"
       "?bbox={x0},{y0},{x1},{y1}&bboxSR=32612&imageSR=32612&size={n},{n}&format=tiff&pixelType=F32"
       "&interpolation=RSP_BilinearInterpolation&compression=None&f=image")
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "maps")


def read_tiff(d: bytes) -> np.ndarray:
    """A single-band float32 uncompressed TIFF (strips or tiles)."""
    e = "<" if d[:2] == b"II" else ">"
    off = struct.unpack(e + "I", d[4:8])[0]
    count = struct.unpack(e + "H", d[off:off + 2])[0]
    size = {1: 1, 3: 2, 4: 4, 11: 4, 12: 8, 16: 8}
    fmt = {1: "B", 3: "H", 4: "I", 11: "f", 12: "d", 16: "Q"}
    tags = {}
    for i in range(count):
        entry = d[off + 2 + i * 12:off + 14 + i * 12]
        tag, typ, cnt = struct.unpack(e + "HHI", entry[:8])
        if typ not in fmt:
            continue
        nbytes = size[typ] * cnt
        val = entry[8:12] if nbytes <= 4 else d[struct.unpack(e + "I", entry[8:12])[0]:][:nbytes]
        tags[tag] = struct.unpack(e + fmt[typ] * cnt, val[:nbytes])
    w, h = tags[256][0], tags[257][0]
    if tags.get(259, (1,))[0] != 1:
        raise ValueError("compressed TIFF")
    out = np.zeros((h, w), np.float32)
    if 324 in tags:
        tw, th = tags[322][0], tags[323][0]
        across = (w + tw - 1) // tw
        for k, o in enumerate(tags[324]):
            t = np.frombuffer(d[o:o + tw * th * 4], dtype=e + "f4").reshape(th, tw)
            y, x = (k // across) * th, (k % across) * tw
            out[y:y + th, x:x + tw] = t[:min(th, h - y), :min(tw, w - x)]
    else:
        rows_per = tags.get(278, (h,))[0]
        for k, o in enumerate(tags[273]):
            rows = min(rows_per, h - k * rows_per)
            out[k * rows_per:k * rows_per + rows] = np.frombuffer(d[o:o + rows * w * 4], dtype=e + "f4").reshape(rows, w)
    return out


def fetch(n: int, cell: float) -> np.ndarray:
    half = n * cell * 0.5      # pixel centres land on the grid points (the middle one at the centre)
    url = URL.format(x0=CX - half, y0=CY - half, x1=CX + half, y1=CY + half, n=n)
    for attempt in range(6):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "terrain-build-script"}), timeout=120) as r:
                d = r.read()
            if d[:2] in (b"II", b"MM"):
                z = read_tiff(d)
                if z.shape == (n, n) and np.isfinite(z).all() and z.min() > -1000:
                    return z
        except OSError as err:
            print("  retry:", err, file=sys.stderr)
        time.sleep(5 + attempt * 5)     # (the server sometimes answers 502)
    raise SystemExit("USGS ImageServer did not answer")


def main() -> None:
    near = fetch(N, 1.0)
    base = float(near.min())
    far = fetch(FAR_N, FAR_CELL)
    os.makedirs(OUT, exist_ok=True)
    with open(os.path.join(OUT, "virgin_ridges.bin"), "wb") as f:
        f.write(b"VRG1" + struct.pack("<I", N) + (near - base).astype("<f4").tobytes())
    with open(os.path.join(OUT, "virgin_ridges_far.bin"), "wb") as f:
        f.write(b"VRF1" + struct.pack("<If", FAR_N, FAR_CELL) + (far - base).astype("<f4").tobytes())
    c = FAR_N // 2
    print("near %.1f-%.1f m (relief %.1f), far %.1f-%.1f m; centre near %.2f far %.2f"
          % (near.min(), near.max(), near.max() - base, far.min(), far.max(), near[N // 2, N // 2] - base, far[c, c] - base))


if __name__ == "__main__":
    main()
