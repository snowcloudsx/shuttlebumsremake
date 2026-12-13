"""Swaps textures embedded in assets/v10/v10.glb (one-off, 2026-12-13: the brand markings).

    python3 tools/rebrand_v10.py extract <dir>       # every embedded image -> <dir>/<name>.jpg
    python3 tools/rebrand_v10.py pack <dir>          # <dir>/<name>.jpg replaces that image

`pack` only replaces images that have a file in <dir>, rebuilds the binary chunk (every other
buffer view copied byte for byte, 4-byte aligned) and renames the brand-named material and
images ("SantaCruzBadge" -> "Badge"). tools/rebrand_v10.gd makes the new textures.
"""
import json, os, struct, sys

GLB = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "v10", "v10.glb")


def read():
    b = open(GLB, "rb").read()
    magic, version, _ = struct.unpack("<III", b[:12])
    assert magic == 0x46546C67 and version == 2
    jl, jt = struct.unpack("<II", b[12:20])
    assert jt == 0x4E4F534A
    j = json.loads(b[20:20 + jl])
    bl, bt = struct.unpack("<II", b[20 + jl:28 + jl])
    assert bt == 0x004E4942
    return j, b[28 + jl:28 + jl + bl]


def view(j, binary, i):
    bv = j["bufferViews"][i]
    o = bv.get("byteOffset", 0)
    return binary[o:o + bv["byteLength"]]


def main():
    cmd, d = sys.argv[1], sys.argv[2]
    j, binary = read()
    if cmd == "extract":
        os.makedirs(d, exist_ok=True)
        for im in j["images"]:
            open(os.path.join(d, im["name"] + ".jpg"), "wb").write(view(j, binary, im["bufferView"]))
        return
    swap = {}
    for im in j["images"]:
        f = os.path.join(d, im["name"] + ".jpg")
        if os.path.isfile(f):
            swap[im["bufferView"]] = open(f, "rb").read()
            print("replacing", im["name"])
    out = bytearray()
    for i, bv in enumerate(j["bufferViews"]):
        data = swap.get(i, view(j, binary, i))
        while len(out) % 4:
            out.append(0)
        bv["byteOffset"] = len(out)
        bv["byteLength"] = len(data)
        out += data
    while len(out) % 4:
        out.append(0)
    j["buffers"][0]["byteLength"] = len(out)
    for m in j["materials"]:
        m["name"] = m["name"].replace("SantaCruzBadge", "Badge")
    for im in j["images"]:
        im["name"] = im["name"].replace("SantaCruzBadge", "Badge")
    for n in j.get("nodes", []):
        if "name" in n:
            n["name"] = n["name"].replace("santacruz badge_M_SantaCruzBadge", "badge_M_Badge")
    js = json.dumps(j, separators=(",", ":")).encode()
    js += b" " * (-len(js) % 4)
    total = 12 + 8 + len(js) + 8 + len(out)
    with open(GLB, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, total))
        f.write(struct.pack("<II", len(js), 0x4E4F534A) + js)
        f.write(struct.pack("<II", len(out), 0x004E4942) + bytes(out))
    print("wrote", GLB, total, "bytes")


if __name__ == "__main__":
    main()
