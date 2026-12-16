"""Convert a MashBox SDK map (BMX Streets mod.io map: a Unity AssetBundle) into a Loam custom map.

The game never loads Unity files. This turns a map you have into:
    <out>/<name>/map.glb     every unique model (LOD0) with its materials and textures
    <out>/<name>/map.json    placements, colliders, terrain, spawn, bounds
    <out>/<name>/terrain_*   heightmap / splat textures (maps with a Unity terrain)
    <out>/<name>/preview.png the map's own thumbnail when the zip has one
and scripts/custom_map.gd loads that folder at runtime (main menu > CUSTOM MAPS), from
    %APPDATA%/Godot/app_userdata/MTB Sim/maps/
Maps are other people's work: they're read from your own copy and never go into the repo or
the game's builds.

Needs UnityPy (pip install UnityPy) and numpy, Pillow:
    python tools/convert_mashbox_map.py <map.zip | map.bundle> [--name NAME] [--out DIR] [--tex 2048]

Coordinates: Unity is left-handed (+Z forward), Godot right-handed (-Z forward). Everything is
mirrored in Z: vertices / normals z -> -z with triangles rewound, and every world matrix M ->
S M S (S = diag(1, 1, -1)), so a converted mesh under a converted matrix lands where it should.
"""
import argparse, io, json, math, os, re, struct, sys, tempfile, zipfile
import numpy as np
import UnityPy
from UnityPy.helpers.MeshHelper import MeshHandler
from PIL import Image

S = np.diag([1.0, 1.0, -1.0, 1.0])


def K(o):
    return (o.assets_file.name, o.path_id)


def appdata_maps():
    return os.path.join(os.environ.get("APPDATA", os.path.expanduser("~")), "Godot", "app_userdata", "MTB Sim", "maps")


# ------------------------------------------------------------------ math

def quat_mat(q):
    x, y, z, w = q.x, q.y, q.z, q.w
    return np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
                     [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                     [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])


def trs(t):
    m = np.eye(4)
    p, r, s = t.m_LocalPosition, t.m_LocalRotation, t.m_LocalScale
    m[:3, :3] = quat_mat(r) @ np.diag([s.x, s.y, s.z])
    m[:3, 3] = [p.x, p.y, p.z]
    return m


def to_godot(m):
    return S @ m @ S


def xf12(m):
    """Godot Transform3D order: basis columns x, y, z then origin."""
    return [round(float(v), 5) for v in (m[0, 0], m[1, 0], m[2, 0], m[0, 1], m[1, 1], m[2, 1], m[0, 2], m[1, 2], m[2, 2], m[0, 3], m[1, 3], m[2, 3])]


# ------------------------------------------------------------------ glb writer

class GLB:
    def __init__(s):
        s.bin = bytearray()
        s.j = {"asset": {"version": "2.0", "generator": "loam convert_mashbox_map"}, "buffers": [], "bufferViews": [],
               "accessors": [], "images": [], "textures": [], "samplers": [{"wrapS": 10497, "wrapT": 10497}],
               "materials": [], "meshes": [], "nodes": [], "scenes": [{"nodes": []}], "scene": 0,
               "extensionsUsed": ["KHR_texture_transform"]}

    def view(s, data, target=None):
        while len(s.bin) % 4:
            s.bin.append(0)
        off = len(s.bin)
        s.bin += data
        v = {"buffer": 0, "byteOffset": off, "byteLength": len(data)}
        if target:
            v["target"] = target
        s.j["bufferViews"].append(v)
        return len(s.j["bufferViews"]) - 1

    def accessor(s, arr, kind, comp, target, minmax=False):
        arr = np.ascontiguousarray(arr)
        v = s.view(arr.tobytes(), target)
        a = {"bufferView": v, "componentType": comp, "count": int(arr.shape[0]), "type": kind}
        if minmax:
            a["min"] = [float(x) for x in arr.min(axis=0)]
            a["max"] = [float(x) for x in arr.max(axis=0)]
        s.j["accessors"].append(a)
        return len(s.j["accessors"]) - 1

    def image(s, png_bytes, mime):
        v = s.view(png_bytes)
        s.j["images"].append({"bufferView": v, "mimeType": mime})
        s.j["textures"].append({"source": len(s.j["images"]) - 1, "sampler": 0})
        return len(s.j["textures"]) - 1

    def write(s, path):
        while len(s.bin) % 4:
            s.bin.append(0)
        s.j["buffers"] = [{"byteLength": len(s.bin)}]
        js = json.dumps(s.j, separators=(",", ":")).encode()
        while len(js) % 4:
            js += b" "
        with open(path, "wb") as f:
            f.write(struct.pack("<III", 0x46546C67, 2, 12 + 8 + len(js) + 8 + len(s.bin)))
            f.write(struct.pack("<II", len(js), 0x4E4F534A) + js)
            f.write(struct.pack("<II", len(s.bin), 0x004E4942) + bytes(s.bin))


# ------------------------------------------------------------------ converter

TEX_ALBEDO = ["_BaseColorMap", "_BaseMap", "_MainTex", "_Albedo", "_AlbedoMap", "_Diffuse", "_DiffuseMap", "_BaseColorTexture"]
TEX_NORMAL = ["_NormalMap", "_BumpMap", "_Normal", "_NormalTexture"]
TEX_MASK = ["_MaskMap"]
COL_BASE = ["_BaseColor", "_Color"]


class Converter:
    def __init__(s, bundle, out, name, max_tex):
        s.env = UnityPy.load(bundle)
        s.out, s.name, s.max_tex = out, name, max_tex
        s.glb = GLB()
        s.objs = {}
        s.files = {}
        for o in s.env.objects:
            s.objs[K(o)] = o
            s.files[o.assets_file.name] = o.assets_file
        s.tex_cache, s.mat_cache, s.mesh_cache, s.cmesh_cache = {}, {}, {}, {}
        s.instances, s.boxes, s.capsules, s.meshcols, s.walls = [], [], [], [], []
        s.spawn = None
        s.terrain = None
        s.lo = np.array([1e9] * 3)
        s.hi = np.array([-1e9] * 3)
        s.warn = {}

    def w(s, k):
        s.warn[k] = s.warn.get(k, 0) + 1

    def get(s, pptr):
        """The object a PPtr points at (follows file ids across the bundle's files)."""
        if pptr is None or pptr.path_id == 0:
            return None
        try:
            o = pptr.deref()
        except Exception:
            return None
        return s.objs.get(K(o), o)

    def get_dict(s, owner, d):
        """A PPtr read from a typetree dict ({m_FileID, m_PathID}) relative to owner's file."""
        fid, pid = d["m_FileID"], d["m_PathID"]
        if pid == 0:
            return None
        f = owner.assets_file
        if fid:
            try:
                name = os.path.basename(f.externals[fid - 1].path).lower()
            except Exception:
                return None
            f = next((v for k, v in s.files.items() if os.path.basename(k).lower() == name), None)
            if f is None:
                return None
        return s.objs.get((f.name, pid))

    # ---- textures
    def texture(s, pptr, kind):
        o = s.get(pptr)
        if o is None:
            return None
        key = (K(o), kind)
        if key in s.tex_cache:
            return s.tex_cache[key]
        try:
            t = o.read()
            img = t.image
        except Exception:
            s.w("texture decode failed")
            s.tex_cache[key] = None
            return None
        if img is None or img.width < 2:
            s.tex_cache[key] = None
            return None
        if max(img.size) > s.max_tex:
            k = s.max_tex / max(img.size)
            img = img.resize((max(1, int(img.width * k)), max(1, int(img.height * k))), Image.LANCZOS)
        fmt = str(t.m_TextureFormat)
        if kind == "normal":
            a = np.asarray(img.convert("RGBA")).astype(np.float32) / 255.0
            if "BC5" in fmt or "RG" in fmt.split(".")[-1][:2]:
                x, y = a[..., 0], a[..., 1]
            elif a[..., 0].mean() > 0.95 or "DXT5" in fmt or "BC3" in fmt:
                x, y = a[..., 3], a[..., 1]           # DXT5nm: x in alpha
            else:
                x, y = a[..., 0], a[..., 1]
            nx, ny = x * 2 - 1, y * 2 - 1
            nz = np.sqrt(np.clip(1 - nx * nx - ny * ny, 0, 1))
            rgb = np.stack([x, y, nz * 0.5 + 0.5], -1)
            img = Image.fromarray((rgb * 255).astype(np.uint8), "RGB")
        elif kind == "mask":                          # HDRP mask: R metal, G AO, A smoothness -> glTF ORM
            a = np.asarray(img.convert("RGBA")).astype(np.float32) / 255.0
            orm = np.stack([a[..., 1], 1.0 - a[..., 3], a[..., 0]], -1)
            img = Image.fromarray((orm * 255).astype(np.uint8), "RGB")
        # UnityPy hands images over upright; glTF's v runs top-down and the UVs are flipped to match
        buf = io.BytesIO()
        has_alpha = img.mode == "RGBA" and np.asarray(img)[..., 3].min() < 250
        if kind == "mask" and max(img.size) > 1024:
            img = img.resize((max(1, img.width // 2), max(1, img.height // 2)), Image.LANCZOS)
        if not has_alpha:
            img.convert("RGB").save(buf, "JPEG", quality=90 if kind == "normal" else 86)
            mime = "image/jpeg"
        else:
            img.save(buf, "PNG", optimize=False)
            mime = "image/png"
        idx = s.glb.image(buf.getvalue(), mime)
        s.tex_cache[key] = (idx, has_alpha)
        return s.tex_cache[key]

    # ---- materials
    def material(s, pptr):
        o = s.get(pptr)
        if o is None:
            return None
        if K(o) in s.mat_cache:
            return s.mat_cache[K(o)]
        m = o.read()
        try:
            so = s.get(m.m_Shader)
            shader = so.read().m_ParsedForm.m_Name if so is not None else ""
        except Exception:
            shader = ""
        if "Decal" in shader:
            s.mat_cache[K(o)] = "skip"
            return "skip"
        texs = {k: v for k, v in m.m_SavedProperties.m_TexEnvs}
        cols = {k: v for k, v in m.m_SavedProperties.m_Colors}
        flts = {k: v for k, v in m.m_SavedProperties.m_Floats}
        mat = {"name": m.m_Name, "pbrMetallicRoughness": {"metallicFactor": 0.0, "roughnessFactor": 0.85}}
        # terrain-style shaders (splat layers on a mesh): their main ground layer, world-tiled.
        # Unity triplanar shaders: world-tiled at their own scale. The loader reads the name prefix.
        if "Mountain" in shader or "MG_Lit_Trail" in shader:
            for k in ("_BaseColorMap1", "_BaseMap00", "_BaseColorMap0", "_MTB423Dirt"):
                if k in texs and texs[k].m_Texture.path_id:
                    t = s.texture(texs[k].m_Texture, "albedo")
                    if t:
                        mat["pbrMetallicRoughness"]["baseColorTexture"] = {"index": t[0]}
                        break
            mat["name"] = "TRIPLANAR8|" + m.m_Name
            mat["pbrMetallicRoughness"]["roughnessFactor"] = 0.95
            s.glb.j["materials"].append(mat)
            s.mat_cache[K(o)] = len(s.glb.j["materials"]) - 1
            return s.mat_cache[K(o)]
        if "Triplane" in shader or "Triplanar" in shader:
            ws = float(flts.get("_TexWorldScale", 1.0) or 1.0)
            mat["name"] = "TRIPLANAR%g|%s" % (round(1.0 / ws, 3), m.m_Name)
        base = None
        for k in COL_BASE:
            if k in cols:
                c = cols[k]
                base = [c.r, c.g, c.b, c.a]
                break
        if base:
            mat["pbrMetallicRoughness"]["baseColorFactor"] = [float(x) for x in base]
        alpha_tex = False
        for k in TEX_ALBEDO:
            if k in texs and texs[k].m_Texture.path_id:
                t = s.texture(texs[k].m_Texture, "albedo")
                if t:
                    info = {"index": t[0]}
                    sc, of = texs[k].m_Scale, texs[k].m_Offset
                    if (sc.x, sc.y, of.x, of.y) != (1, 1, 0, 0):
                        info["extensions"] = {"KHR_texture_transform": {"scale": [sc.x, sc.y], "offset": [of.x, 1 - of.y - sc.y]}}
                    mat["pbrMetallicRoughness"]["baseColorTexture"] = info
                    alpha_tex = t[1]
                    s.uv_xf = (sc, of)
                    break
        for k in TEX_NORMAL:
            if k in texs and texs[k].m_Texture.path_id:
                t = s.texture(texs[k].m_Texture, "normal")
                if t:
                    mat["normalTexture"] = {"index": t[0]}
                    sc, of = texs[k].m_Scale, texs[k].m_Offset
                    if (sc.x, sc.y, of.x, of.y) != (1, 1, 0, 0):
                        mat["normalTexture"]["extensions"] = {"KHR_texture_transform": {"scale": [sc.x, sc.y], "offset": [of.x, 1 - of.y - sc.y]}}
                break
        for k in TEX_MASK:
            if k in texs and texs[k].m_Texture.path_id:
                t = s.texture(texs[k].m_Texture, "mask")
                if t:
                    mat["pbrMetallicRoughness"]["metallicRoughnessTexture"] = {"index": t[0]}
                    mat["occlusionTexture"] = {"index": t[0]}
                    mat["pbrMetallicRoughness"]["metallicFactor"] = float(flts.get("_Metallic", 1.0) or 1.0)
                    mat["pbrMetallicRoughness"]["roughnessFactor"] = 1.0
                break
        else:
            sm = flts.get("_Smoothness", flts.get("_Glossiness"))
            if sm is not None:
                mat["pbrMetallicRoughness"]["roughnessFactor"] = float(max(0.05, 1.0 - sm))
            if "_Metallic" in flts:
                mat["pbrMetallicRoughness"]["metallicFactor"] = float(flts["_Metallic"])
        clip = flts.get("_AlphaCutoffEnable", 0) > 0.5 or "AlphaClip" in shader or "Cutout" in shader
        transparent = flts.get("_SurfaceType", 0) > 0.5
        if clip or (alpha_tex and "Leaf" in m.m_Name) or (alpha_tex and "leaf" in shader.lower()):
            mat["alphaMode"] = "MASK"
            mat["alphaCutoff"] = float(flts.get("_AlphaCutoff", flts.get("_Cutoff", 0.5)))
        elif transparent:
            mat["alphaMode"] = "BLEND"
        if flts.get("_DoubleSidedEnable", 0) > 0.5 or clip:
            mat["doubleSided"] = True
        s.glb.j["materials"].append(mat)
        s.mat_cache[K(o)] = len(s.glb.j["materials"]) - 1
        return s.mat_cache[K(o)]

    # ---- meshes
    def mesh_data(s, pptr):
        o = s.get(pptr)
        if o is None:
            return None
        m = o.read()
        try:
            h = MeshHandler(m)
            h.process()
        except Exception as e:
            s.w("mesh read failed")
            return None
        if not h.m_Vertices:
            return None
        nv = int(h.m_VertexCount)

        def stream(a, k):
            a = np.array(a, np.float32)
            if nv == 0 or a.size % nv:
                return None
            return np.ascontiguousarray(a.reshape(nv, -1)[:, :k])
        v = stream(h.m_Vertices, 3)
        if v is None:
            s.w("odd vertex stream")
            return None
        v[:, 2] *= -1
        n = stream(h.m_Normals, 3) if h.m_Normals else None
        if n is not None:
            n[:, 2] *= -1
            ln = np.linalg.norm(n, axis=1, keepdims=True)
            n = np.ascontiguousarray(n / np.maximum(ln, 1e-6), np.float32)
        uv = stream(h.m_UV0, 2) if h.m_UV0 else None
        if uv is not None:
            uv[:, 1] = 1.0 - uv[:, 1]
        subs = []
        for tri in h.get_triangles():
            t = np.array(tri, np.uint32).reshape(-1, 3)
            subs.append(t[:, [0, 2, 1]])              # rewind for the mirror
        return m.m_Name, v, n, uv, subs

    def mesh(s, pptr, mats):
        mo = s.get(pptr)
        if mo is None:
            return None
        key = (K(mo), tuple(mats))
        if key in s.mesh_cache:
            return s.mesh_cache[key]
        d = s.mesh_data(pptr)
        if d is None:
            s.mesh_cache[key] = None
            return None
        name, v, n, uv, subs = d
        prims = []
        pos = s.glb.accessor(v, "VEC3", 5126, 34962, True)
        attrs = {"POSITION": pos}
        if n is not None and len(n) == len(v):
            attrs["NORMAL"] = s.glb.accessor(n, "VEC3", 5126, 34962)
        if uv is not None and len(uv) == len(v):
            attrs["TEXCOORD_0"] = s.glb.accessor(uv, "VEC2", 5126, 34962)
        for i, t in enumerate(subs):
            mat = mats[min(i, len(mats) - 1)] if mats else None
            if mat == "skip" or len(t) == 0:
                continue
            p = {"attributes": attrs, "indices": s.glb.accessor(t.reshape(-1), "SCALAR", 5125, 34963)}
            if mat is not None:
                p["material"] = mat
            prims.append(p)
        if not prims:
            s.mesh_cache[key] = None
            return None
        s.glb.j["meshes"].append({"name": name, "primitives": prims})
        mi = len(s.glb.j["meshes"]) - 1
        s.glb.j["nodes"].append({"name": "m%d" % mi, "mesh": mi})
        s.glb.j["scenes"][0]["nodes"].append(len(s.glb.j["nodes"]) - 1)
        s.mesh_cache[key] = (mi, v.min(0), v.max(0))
        return s.mesh_cache[key]

    def collision_mesh(s, pptr, G=None):
        """A collider mesh: its own glTF mesh with no material (key c<i>). Big ones are cut into
        64 m tiles by where they land in the world (G = the collider's Godot-space world matrix)."""
        mo = s.get(pptr)
        if mo is None:
            return None
        ck = K(mo)
        big_key = None
        if ck in s.cmesh_cache:
            return s.cmesh_cache[ck]
        d = s.mesh_data(pptr)
        if d is None:
            s.cmesh_cache[ck] = None
            return None
        name, v, n, uv, subs = d
        t = np.concatenate(subs) if subs else np.zeros((0, 3), np.uint32)
        if len(t) == 0:
            s.cmesh_cache[ck] = None
            return None
        # big ones (a whole trail's ground) in 64 m tiles: one huge trimesh doesn't collide
        pieces = [t]
        if len(t) > 40000:
            if G is not None:
                big_key = (ck, tuple(np.round(G[:3, :].reshape(-1), 3)))
                if big_key in s.cmesh_cache:
                    return s.cmesh_cache[big_key]
            cen = v[t].mean(axis=1)
            if G is not None:
                cen = cen @ G[:3, :3].T + G[:3, 3]
            cell = np.floor(cen[:, [0, 2]] / 64.0).astype(np.int64)
            keys = cell[:, 0] * 100003 + cell[:, 1]
            pieces = [t[keys == k] for k in np.unique(keys)]
        out = []
        for tp in pieces:
            used = np.unique(tp)
            remap = np.zeros(len(v), np.uint32)
            remap[used] = np.arange(len(used), dtype=np.uint32)
            vp = np.ascontiguousarray(v[used])
            prim = {"attributes": {"POSITION": s.glb.accessor(vp, "VEC3", 5126, 34962, True)},
                    "indices": s.glb.accessor(remap[tp].reshape(-1), "SCALAR", 5125, 34963)}
            s.glb.j["meshes"].append({"name": "col_" + name, "primitives": [prim]})
            mi = len(s.glb.j["meshes"]) - 1
            s.glb.j["nodes"].append({"name": "c%d" % mi, "mesh": mi})
            s.glb.j["scenes"][0]["nodes"].append(len(s.glb.j["nodes"]) - 1)
            out.append(mi)
        s.cmesh_cache[big_key if big_key else ck] = out
        return out

    def grow(s, m, lo, hi):
        for cx in (lo[0], hi[0]):
            for cy in (lo[1], hi[1]):
                for cz in (lo[2], hi[2]):
                    p = m @ np.array([cx, cy, cz, 1.0])
                    s.lo = np.minimum(s.lo, p[:3])
                    s.hi = np.maximum(s.hi, p[:3])

    # ---- scene
    def run(s):
        transforms, gos = {}, {}
        tr_obj = {}
        for pid, o in s.objs.items():
            if o.type.name == "Transform" or o.type.name == "RectTransform":
                transforms[pid] = o.read()
                tr_obj[pid] = o
        def father(pid):
            f = transforms[pid].m_Father
            if f.path_id == 0:
                return None
            fo = s.get(f)
            return K(fo) if fo is not None else None
        world = {}

        def wm(pid):
            if pid in world:
                return world[pid]
            t = transforms[pid]
            m = trs(t)
            f = father(pid)
            if f and f in transforms:
                m = wm(f) @ m
            world[pid] = m
            return m

        active = {}

        def go_active(go_pid, tr_pid):
            if tr_pid in active:
                return active[tr_pid]
            t = transforms[tr_pid]
            go = s.get(t.m_GameObject).read()
            ok = bool(go.m_IsActive)
            f = father(tr_pid)
            if ok and f and f in transforms:
                ok = go_active(None, f)
            active[tr_pid] = ok
            return ok

        sys.setrecursionlimit(20000)
        # LOD: only LOD0 renderers draw
        skip_renderers = set()
        for o in s.objs.values():
            if o.type.name == "LODGroup":
                g = o.read()
                for li, lod in enumerate(g.m_LODs):
                    if li == 0:
                        continue
                    for r in lod.renderers:
                        ro = s.get(r.renderer)
                        if ro is not None:
                            skip_renderers.add(K(ro))
        # game object -> its transform / mesh filter
        go_tr, go_mf = {}, {}
        for pid, t in transforms.items():
            g = s.get(t.m_GameObject)
            if g is not None:
                go_tr[K(g)] = pid
        for o in s.objs.values():
            if o.type.name == "MeshFilter":
                f = o.read()
                g = s.get(f.m_GameObject)
                if g is not None:
                    go_mf[K(g)] = f.m_Mesh
        n_r = 0
        for o in s.objs.values():
            tn = o.type.name
            if tn not in ("MeshRenderer", "MeshCollider", "BoxCollider", "CapsuleCollider", "Terrain", "MonoBehaviour", "SphereCollider"):
                continue
            c = o.read()
            g = s.get(c.m_GameObject)
            if g is None:
                continue
            gpid = K(g)
            tpid = go_tr.get(gpid)
            if tpid is None or not go_active(gpid, tpid):
                continue
            M = wm(tpid)
            G = to_godot(M)
            if tn == "MeshRenderer":
                if not c.m_Enabled or K(o) in skip_renderers:
                    continue
                mf = go_mf.get(gpid)
                if mf is None or mf.path_id == 0:
                    continue
                mats = [s.material(p) for p in c.m_Materials]
                r = s.mesh(mf, mats)
                if r is None:
                    continue
                mi, lo, hi = r
                s.instances.append([mi] + xf12(G))
                s.grow(G, lo, hi)
                n_r += 1
                if n_r % 5000 == 0:
                    print("  %d renderers" % n_r)
            elif tn == "MeshCollider":
                if not c.m_Enabled or c.m_IsTrigger or c.m_Mesh.path_id == 0:
                    continue
                for ci in s.collision_mesh(c.m_Mesh, G) or []:
                    s.meshcols.append([ci] + xf12(G))
            elif tn == "BoxCollider":
                if not c.m_Enabled or c.m_IsTrigger:
                    continue
                ce, sz = c.m_Center, c.m_Size
                L = np.eye(4)
                L[:3, :3] = np.diag([sz.x, sz.y, sz.z])
                L[:3, 3] = [ce.x, ce.y, ce.z]
                s.boxes.append(xf12(to_godot(M @ L)))     # unit box under this transform
            elif tn == "SphereCollider":
                if not c.m_Enabled or c.m_IsTrigger:
                    continue
                ce = c.m_Center
                L = np.eye(4)
                L[:3, :3] = np.eye(3) * c.m_Radius * 2
                L[:3, 3] = [ce.x, ce.y, ce.z]
                s.capsules.append([0.5, 0.0, 1] + xf12(to_godot(M @ L)))
            elif tn == "CapsuleCollider":
                if not c.m_Enabled or c.m_IsTrigger:
                    continue
                ce = c.m_Center
                L = np.eye(4)
                L[:3, 3] = [ce.x, ce.y, ce.z]
                s.capsules.append([c.m_Radius, c.m_Height, c.m_Direction] + xf12(to_godot(M @ L)))
            elif tn == "Terrain":
                s.do_terrain(c, M)
            elif tn == "MonoBehaviour":
                try:
                        cls = s.get(c.m_Script).read().m_ClassName
                except Exception:
                    continue
                if cls == "MBSpawnLocation" and s.spawn is None:
                    s.spawn = xf12(G)
                elif cls == "MBWorldBorderWall":
                    s.walls.append(xf12(G))
        print("  %d renderers, %d unique meshes, %d materials, %d textures, %d mesh colliders, %d boxes, %d capsules" % (
            n_r, len(s.glb.j["meshes"]), len(s.glb.j["materials"]), len(s.glb.j["images"]), len(s.meshcols), len(s.boxes), len(s.capsules)))

    # ---- terrain
    def do_terrain(s, t, M):
        tt = t.read_typetree() if hasattr(t, "read_typetree") else None
        td_o = s.get(t.m_TerrainData)
        if td_o is None:
            s.w("terrain data missing")
            return
        td = td_o.read_typetree()
        hm = td["m_Heightmap"]
        res = int(hm.get("m_Resolution", hm.get("m_Width", 0)))
        h = np.array(hm["m_Heights"], np.float32).reshape(res, res) / 32766.0
        sc = hm["m_Scale"]
        size = (sc["x"] * (res - 1), sc["y"], sc["z"] * (res - 1))
        pos = M[:3, 3]
        os.makedirs(s.dir, exist_ok=True)
        # heights in metres, rows = Unity z (south to north), cols = x
        (h * size[1]).astype("<f4").tofile(os.path.join(s.dir, "terrain_height.f32"))
        sd = td["m_SplatDatabase"]
        layers = []
        for lp in sd["m_TerrainLayers"]:
            lo = s.get_dict(td_o, lp)
            if lo is None:
                layers.append({"tex": None, "tile": [10, 10]})
                continue
            L = lo.read_typetree()
            tex = None
            to = s.get_dict(lo, L["m_DiffuseTexture"]) if "m_DiffuseTexture" in L else None
            if to is not None:
                try:
                    img = to.read().image
                    if max(img.size) > 1024:
                        img = img.resize((1024, 1024), Image.LANCZOS)
                    fn = "terrain_layer%d.jpg" % len(layers)
                    img.convert("RGB").save(os.path.join(s.dir, fn), "JPEG", quality=88)
                    tex = fn
                except Exception:
                    s.w("terrain layer texture failed")
            ts = L.get("m_TileSize", {"x": 10, "y": 10})
            layers.append({"tex": tex, "tile": [ts["x"], ts["y"]]})
        splats = []
        for i, ap in enumerate(sd["m_AlphaTextures"]):
            o = s.get_dict(td_o, ap)
            if o is None:
                continue
            img = o.read().image.convert("RGBA")
            fn = "terrain_splat%d.png" % i
            img.save(os.path.join(s.dir, fn))         # upright: top row = the terrain's far (+z) edge
            splats.append(fn)
        s.terrain = {"res": res, "size": [float(x) for x in size], "pos": [float(pos[0]), float(pos[1]), float(pos[2])],
                     "height": "terrain_height.f32", "layers": layers, "splats": splats}
        # trees: each prototype's prefab (its LOD0 renderer) placed like Unity does
        dd = td["m_DetailDatabase"]
        protos = []
        for tp in dd.get("m_TreePrototypes", []):
            protos.append(s.prefab_meshes(s.get_dict(td_o, tp["prefab"])))
        n_t = 0
        for ti in dd.get("m_TreeInstances", []):
            pi = ti.get("index", 0)
            if pi >= len(protos) or not protos[pi]:
                continue
            p = ti["position"]
            wpos = pos + np.array([p["x"] * size[0], p["y"] * size[1], p["z"] * size[2]])
            rot = ti.get("rotation", 0.0)
            ws, hs = ti.get("widthScale", 1.0), ti.get("heightScale", 1.0)
            T = np.eye(4)
            c_, s_ = math.cos(rot), math.sin(rot)
            T[:3, :3] = np.array([[c_, 0, s_], [0, 1, 0], [-s_, 0, c_]]) @ np.diag([ws, hs, ws])
            T[:3, 3] = wpos
            for local, mi, lo_, hi_ in protos[pi]:
                G = to_godot(T @ local)
                s.instances.append([mi] + xf12(G))
                n_t += 1
        lo = np.array([pos[0], pos[1], -pos[2] - size[2]])
        hi = np.array([pos[0] + size[0], pos[1] + size[1] * float(h.max()), -pos[2]])
        s.lo = np.minimum(s.lo, lo)
        s.hi = np.maximum(s.hi, hi)
        print("  terrain %dx%d, %.0f x %.0f m, %d layers, %d tree parts" % (res, res, size[0], size[2], len(layers), n_t))

    def prefab_meshes(s, go_o):
        """[(local matrix, glTF mesh, lo, hi)] for a prefab's renderers (LOD0 only)."""
        out = []
        if go_o is None:
            return out
        skip = set()
        stack = [(go_o, np.eye(4), True)]
        while stack:
            o, parent, root = stack.pop()
            go = o.read()
            tr, mf, mr, lodg = None, None, None, None
            for cp in go.m_Component:
                co = s.get(cp.component)
                if co is None:
                    continue
                n = co.type.name
                if n == "Transform":
                    tr = co.read()
                elif n == "MeshFilter":
                    mf = co.read()
                elif n == "MeshRenderer":
                    mr = co
                elif n == "LODGroup":
                    lodg = co.read()
            if lodg is not None:
                for li, lod in enumerate(lodg.m_LODs):
                    if li:
                        for r in lod.renderers:
                            ro = s.get(r.renderer)
                            if ro is not None:
                                skip.add(K(ro))
            m = parent if root else parent @ trs(tr)
            if mf is not None and mr is not None and K(mr) not in skip:
                r = mr.read()
                mats = [s.material(p) for p in r.m_Materials]
                res = s.mesh(mf.m_Mesh, mats)
                if res:
                    out.append((m, res[0], res[1], res[2]))
            for ch in tr.m_Children:
                cto = s.get(ch)
                if cto is not None:
                    gch = s.get(cto.read().m_GameObject)
                    if gch is not None:
                        stack.append((gch, m, False))
        return out

    def save(s, title):
        os.makedirs(s.dir, exist_ok=True)
        s.glb.write(os.path.join(s.dir, "map.glb"))
        data = {"format": 1, "title": title, "source": "MashBox SDK map", "instances": s.instances,
                "meshcols": s.meshcols, "boxes": s.boxes, "capsules": s.capsules, "walls": s.walls,
                "spawn": s.spawn, "terrain": s.terrain,
                "bounds": [[float(x) for x in s.lo], [float(x) for x in s.hi]]}
        json.dump(data, open(os.path.join(s.dir, "map.json"), "w"), separators=(",", ":"))
        mb = os.path.getsize(os.path.join(s.dir, "map.glb")) / 1e6
        print("  wrote %s  (glb %.0f MB)  bounds %s .. %s" % (s.dir, mb, np.round(s.lo, 1), np.round(s.hi, 1)))
        if s.warn:
            print("  warnings:", s.warn)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("src")
    ap.add_argument("--name")
    ap.add_argument("--out", default=appdata_maps())
    ap.add_argument("--tex", type=int, default=2048)
    a = ap.parse_args()
    src = a.src
    preview = None
    tmp = None
    if src.lower().endswith(".zip"):
        z = zipfile.ZipFile(src)
        tmp = tempfile.mkdtemp(prefix="loam_map_")
        bname = [n for n in z.namelist() if n.endswith(".bundle")][0]
        z.extract(bname, tmp)
        pn = [n for n in z.namelist() if n.lower().endswith(".png")]
        if pn:
            preview = z.read(pn[0])
        src = os.path.join(tmp, bname)
    base = os.path.splitext(os.path.basename(src))[0]
    title = a.name or re.sub(r"[_-]+", " ", base).strip().title()
    folder = re.sub(r"[^a-z0-9]+", "_", title.lower()).strip("_")
    print("converting", title)
    c = Converter(src, a.out, folder, a.tex)
    c.dir = os.path.join(a.out, folder)
    c.run()
    c.save(title)
    if preview:
        open(os.path.join(c.dir, "preview.png"), "wb").write(preview)
    if tmp:
        try:
            os.remove(src)
            os.rmdir(os.path.dirname(src)) if os.path.dirname(src) != tmp else None
        except OSError:
            pass


if __name__ == "__main__":
    main()
