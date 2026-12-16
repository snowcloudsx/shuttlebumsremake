"""Swaps images embedded in a .glb (used with tools/unbrand_textures.gd).

    python3 tools/glb_images.py <file.glb> <prefix> <dir>

Every embedded image whose Godot-extracted name (<prefix>_<image name>.<ext>) has a .jpg in <dir>
is replaced by it; all other data is copied byte for byte. The loose copies Godot extracts next to
the .glb are rewritten by the next import.
"""
import json, os, struct, sys

glb, prefix, d = sys.argv[1:4]
b = open(glb, "rb").read()
jl = struct.unpack("<I", b[12:16])[0]
j = json.loads(b[20:20 + jl])
bl = struct.unpack("<I", b[20 + jl:24 + jl])[0]
binary = b[28 + jl:28 + jl + bl]
swap = {}
for im in j["images"]:
    name = im["name"]
    for ext in (".png", ".jpg"):
        name = name.removesuffix(ext)
    f = os.path.join(d, "%s_%s.jpg" % (prefix, name))
    if os.path.isfile(f):
        swap[im["bufferView"]] = open(f, "rb").read()
        im["mimeType"] = "image/jpeg"
        print("replaced", im["name"])
out = bytearray()
for i, bv in enumerate(j["bufferViews"]):
    o = bv.get("byteOffset", 0)
    data = swap.get(i, binary[o:o + bv["byteLength"]])
    out += bytes(-len(out) % 4)
    bv["byteOffset"], bv["byteLength"] = len(out), len(data)
    out += data
out += bytes(-len(out) % 4)
j["buffers"][0]["byteLength"] = len(out)
js = json.dumps(j, separators=(",", ":")).encode()
js += b" " * (-len(js) % 4)
with open(glb, "wb") as f:
    f.write(struct.pack("<III", 0x46546C67, 2, 28 + len(js) + len(out)))
    f.write(struct.pack("<II", len(js), 0x4E4F534A) + js)
    f.write(struct.pack("<II", len(out), 0x004E4942) + bytes(out))
print("wrote", glb, 28 + len(js) + len(out), "bytes,", len(swap), "images")
