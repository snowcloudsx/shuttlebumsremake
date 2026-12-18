"""Nudity check for pictures players upload (outfit artwork, thumbnails, live outfit art online).

Runs the open "Falconsai/nsfw_image_detection" classifier (ViT, Apache-2.0) as the 8-bit ONNX
copy from onnx-community/nsfw_image_detection-ONNX (onnx/model.onnx, full precision, 343 MB:
the 8-bit one missed more), on the CPU with onnxruntime, ~0.35 s a view on the VPS's one core. Needs: pip install onnxruntime numpy pillow (setup.sh puts them in
/opt/mtbshare/venv). Model file: NSFW_MODEL, else nsfw_model.onnx next to this file.

    verdict(pictures) -> "ok" | "review" | "block"      pictures: PNG / WebP bytes

If the libraries or the model are missing the check is off ("ok", logged once), so the servers
keep working; /api/health reports nsfw_check: false then.

Painted outfit art is mostly transparent with the picture somewhere on it, so each picture is
scored in a few views and the highest score counts: the whole texture on mid grey, the painted
part cropped out and padded square (a small photo on a big shirt fills the model's view), and for
a wide texture its left / middle / right squares (squashing 512 x 256 into the model's square hid
an explicit photo). Thresholds from a real explicit shirt upload (0.74 in its left square, 0.2 as a
whole) against game textures, screenshots and painted kits (all under 0.05).
"""

import hashlib
import io
import os
import sys
import threading
from collections import OrderedDict

BLOCK = float(os.environ.get("NSFW_BLOCK", "0.6"))     # refused / not shown
REVIEW = float(os.environ.get("NSFW_REVIEW", "0.3"))    # goes up hidden, to the admin list
MODEL = os.environ.get("NSFW_MODEL", os.path.join(os.path.dirname(os.path.abspath(__file__)), "nsfw_model.onnx"))
SIZE = 224
MAX_PIXELS = 4096 * 4096

_lock = threading.Lock()
_session = None
_tried = False
_cache = OrderedDict()          # sha256 -> score
_cache_lock = threading.Lock()
CACHE_MAX = 2048


def _log(msg: str) -> None:
    print("nsfw_check: " + msg, file=sys.stderr, flush=True)


def _load():
    global _session, _tried
    with _lock:
        if _tried:
            return _session
        _tried = True
        try:
            import numpy  # noqa: F401
            import onnxruntime as ort
            from PIL import Image  # noqa: F401
        except ImportError as e:
            _log("off (%s): pip install onnxruntime numpy pillow" % e)
            return None
        if not os.path.isfile(MODEL):
            _log("off: no model at %s" % MODEL)
            return None
        opts = ort.SessionOptions()
        opts.intra_op_num_threads = 1       # the VPS has 2 cores, and the game servers need one
        opts.inter_op_num_threads = 1
        _session = ort.InferenceSession(MODEL, opts, providers=["CPUExecutionProvider"])
        _log("on (%s)" % os.path.basename(MODEL))
        return _session


def available() -> bool:
    return _load() is not None


def _tensor(img):
    import numpy as np
    from PIL import Image
    a = np.asarray(img.convert("RGB").resize((SIZE, SIZE), Image.BILINEAR), dtype=np.float32)
    a = (a / 255.0 - 0.5) / 0.5
    return a.transpose(2, 0, 1)


def _views(data: bytes) -> list:
    """The picture as the model's input tensors (see the module notes), [] if it won't decode."""
    from PIL import Image
    try:
        img = Image.open(io.BytesIO(data))
        if img.width * img.height > MAX_PIXELS:
            return []
        img = img.convert("RGBA")
    except Exception:
        return []
    grey = Image.new("RGBA", img.size, (128, 128, 128, 255))
    flat = Image.alpha_composite(grey, img)
    out = [_tensor(flat)]
    box = img.getchannel("A").point(lambda v: 255 if v > 24 else 0).getbbox()
    if box and (box[2] - box[0]) * (box[3] - box[1]) < 0.8 * img.width * img.height:
        part = flat.crop(box)
        side = max(part.width, part.height)
        sq = Image.new("RGBA", (side, side), (128, 128, 128, 255))
        sq.paste(part, ((side - part.width) // 2, (side - part.height) // 2))
        if side >= 24:
            out.append(_tensor(sq))
    if img.width >= 1.5 * img.height:
        # a wide texture (shirt / helmet wrap): squares along it too, so nothing is squashed away
        h = img.height
        for x in (0, (img.width - h) // 2, img.width - h):
            out.append(_tensor(flat.crop((x, 0, x + h, h))))
    return out


def score(data: bytes):
    """Chance (0..1) that the picture shows nudity; None if the check is off or it won't decode."""
    s = _load()
    if s is None or not data:
        return None
    key = hashlib.sha256(data).hexdigest()
    with _cache_lock:
        if key in _cache:
            _cache.move_to_end(key)
            return _cache[key]
    views = _views(data)
    if not views:
        return None
    import numpy as np
    x = np.stack(views).astype(np.float32)
    logits = s.run(None, {s.get_inputs()[0].name: x})[0]
    e = np.exp(logits - logits.max(axis=1, keepdims=True))
    p = float((e[:, 1] / e.sum(axis=1)).max())
    with _cache_lock:
        _cache[key] = p
        while len(_cache) > CACHE_MAX:
            _cache.popitem(last=False)
    return p


def verdict(pictures) -> str:
    worst = 0.0
    for data in pictures:
        p = score(data)
        if p is not None:
            worst = max(worst, p)
    if worst >= BLOCK:
        return "block"
    return "review" if worst >= REVIEW else "ok"


if __name__ == "__main__":
    # python3 nsfw_check.py picture.png ...   prints each picture's score
    for path in sys.argv[1:]:
        with open(path, "rb") as f:
            print("%.3f  %s" % (score(f.read()) or 0.0, path))
