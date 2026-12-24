extends SceneTree
## The clothes made in Loam Studio (assets_src/garments, on the rider's own bones) into what the Garage
## puts on the rider (rider_garments.gd): bones in RiderSkin's order, and what garage_cloth.gdshader
## reads: UV and UV2.x the rest position, UV2.y the part, COLOR.a the painted anchors (1 pinned, 0 loose),
## COLOR.r how far up from the open end (hem, cuff), a tenth of a metre at the most.
## A tee whose sleeves are one piece with its body (WHOLE) also has COLOR.g = 1 - how much of it is sleeve,
## and COLOR.b 0 on its rib (collar, hem, cuffs); both are 1 on everything else.
##   godot --headless --path . -s tools/bake_garments.gd [-- <folder>] [--only Tee,Hoodie]
## <folder>: the studio's own user data, if weights were saved there (Tee.json ...): those win over the models'.

const FROM := "res://assets_src/garments/"
const TO := "res://assets/garments/"
const NAMES := ["Tee", "Hoodie", "Ride_Pants", "Trail_Pants", "Shorts", "Ride_Pants_Over", "Trail_Pants_Over", "MTB_Shoes", "MX_Boots"]
## The studio's materials -> the game's (RiderSkin.mat); anything else is cloth, one surface.
## Cloth-simulated in one piece, far finer than the game needs: triangles kept of the cloth and of its rib.
const WHOLE := {}          # (none now)
const SHOE := {"Salt weave": "shoe", "Light stitch": "shoe", "Heel ballistic": "shoe_pad", "Lining": "shoe_pad", "Eyelet": "shoe_pad",
	"Topstitch": "shoe_pad", "Toe guard": "shoe_trim", "Edge rubber": "shoe_trim", "Charcoal EVA": "shoe_trim",
	"Stealth rubber": "sole", "Lace tape": "shoe_lace",
	"Porcelain TPU": "shoe", "Stitch grey": "shoe_pad", "Graphite": "shoe_trim", "Liner and rubber": "sole", "Polished latch": "shoe_metal"}
const MARKS_ALL := ["Slate patch"]             # nothing but marks: three bars on the heel and the tongue
## How far thinning may move a pair's surface (a share of its size; they come with ~37,000 triangles). Their
## panels lie a millimetre or two over each other: much more than this and one comes through the next.
const SHOE_OFF := {"Lace tape": 0.008, "Stealth rubber": 0.0065, "Stitch grey": 0.0024, "Liner and rubber": 0.008}
const SHOE_OFF_ELSE := 0.0045
## Pieces left off: marks that are, or look like, a real maker's (as on the bikes and the helmet).
## Material, then the box the piece fills on the right foot, to within 2 mm.
const MARKS := {
	"MX_Boots": [["Porcelain TPU", Vector3(0.143, 0.076, -0.158), Vector3(0.158, 0.105, -0.081)],
		["Graphite", Vector3(0.128, 0.327, -0.074), Vector3(0.165, 0.392, -0.031)],
		["Graphite", Vector3(0.128, 0.366, -0.074), Vector3(0.175, 0.425, -0.002)],
		["Graphite", Vector3(0.156, 0.387, -0.050), Vector3(0.173, 0.421, -0.009)],
		["Graphite", Vector3(0.079, 0.344, -0.079), Vector3(0.117, 0.368, -0.075)],
		["Graphite", Vector3(0.078, 0.350, -0.080), Vector3(0.119, 0.411, -0.075)]],
}


func _init() -> void:
	var args := Array(OS.get_cmdline_user_args())
	var names: Array = NAMES
	var only := args.find("--only")
	if only >= 0:
		names = (args[only + 1] as String).split(",")
		args = args.slice(0, only)
	DirAccess.make_dir_recursive_absolute(TO)
	for g: String in names:
		_bake(g, args[0].path_join(g + ".json") if not args.is_empty() else "")
	quit()


func _open(path: String) -> Node:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(ProjectSettings.globalize_path(path), state) != OK:
		push_error("can't read " + path)
		return null
	return doc.generate_scene(state)


## The model's bones as RiderSkin numbers them.
func _bones_of(mi: MeshInstance3D) -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in mi.skin.get_bind_count():
		var n := String(mi.skin.get_bind_name(i))
		if n == "":
			n = (mi.get_node(mi.skeleton) as Skeleton3D).get_bone_name(mi.skin.get_bind_bone(i))
		out.append(RiderSkin.NAMES.find(n))
	assert(not -1 in out)
	return out


func _bake(g: String, weights: String) -> void:
	var scene := _open(FROM + g + ".glb")
	if scene == null:
		return
	var mi: MeshInstance3D = scene.find_children("*", "MeshInstance3D", true, false)[0]
	var bone_of := _bones_of(mi)
	var pins: Array = []
	if weights != "" and FileAccess.file_exists(weights):
		pins = JSON.parse_string(FileAccess.get_file_as_string(weights))
		print(g, ": anchors from ", weights)
	var shoes := g in ["MTB_Shoes", "MX_Boots"]
	var pants := g in ["Ride_Pants", "Trail_Pants", "Shorts", "Ride_Pants_Over", "Trail_Pants_Over"]
	var parts := {}                        # material -> arrays gathered so far
	for s in mi.mesh.get_surface_count():
		var arr := mi.mesh.surface_get_arrays(s)
		var name := mi.mesh.surface_get_material(s).resource_name
		if name in MARKS_ALL:
			continue
		var key: String = SHOE[name] if shoes else ("pants" if pants else "shirt")
		if not parts.has(key):
			parts[key] = {"v": PackedVector3Array(), "n": PackedVector3Array(), "uv": PackedVector2Array(), "uv2": PackedVector2Array(),
				"c": PackedColorArray(), "b": PackedInt32Array(), "w": PackedFloat32Array(), "i": PackedInt32Array(), "f": PackedInt32Array(), "woven": false}
		if shoes:
			_add_shoe(parts[key], arr, bone_of, name, g)
			continue
		if WHOLE.has(g):
			_add_whole(parts[key], arr, bone_of, pins[s] if s < pins.size() else [], name, WHOLE[g][name])
			continue
		_add(parts[key], arr, bone_of, pins[s] if s < pins.size() else [], pants, name == "Cord", shoes)
	var am := ArrayMesh.new()
	var follow := {}
	for key: String in parts:
		var p: Dictionary = parts[key]
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = p.v
		arr[Mesh.ARRAY_NORMAL] = p.n
		arr[Mesh.ARRAY_TEX_UV] = p.uv
		arr[Mesh.ARRAY_TEX_UV2] = p.uv2
		arr[Mesh.ARRAY_COLOR] = p.c
		arr[Mesh.ARRAY_BONES] = p.b
		arr[Mesh.ARRAY_WEIGHTS] = p.w
		arr[Mesh.ARRAY_INDEX] = p.i
		if shoes and p.woven:                 # its own UVs, for the weave (rider_skin.gd mat)
			var st := SurfaceTool.new()
			st.create_from_arrays(arr)
			st.generate_tangents()
			arr[Mesh.ARRAY_TANGENT] = st.commit_to_arrays()[Mesh.ARRAY_TANGENT]
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		am.surface_set_name(am.get_surface_count() - 1, key)
		if not shoes:
			follow = _followers(p, WHOLE.has(g))
	if not follow.is_empty():
		am.set_meta("follow", follow)
	print("BAKED ", g, " ", error_string(ResourceSaver.save(am, TO + g.to_lower() + ".res", ResourceSaver.FLAG_COMPRESS)),
		" ", am.get_surface_count(), " surfaces, ", follow.size(), " sewn on")
	scene.free()


## One of the studio's surfaces, its loose pieces told apart by where they are: a tee is a body and two sleeves.
func _add(p: Dictionary, arr: Array, bone_of: PackedInt32Array, pins: Array, pants: bool, cord: bool, shoes: bool) -> void:
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var col: PackedColorArray = arr[Mesh.ARRAY_COLOR]
	var b: PackedInt32Array = arr[Mesh.ARRAY_BONES]
	var w: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
	var made: Variant = arr[Mesh.ARRAY_TEX_UV]            # the height each point was made at, before the hem was shaped
	var piece := _pieces(v, idx)
	var mid := {}
	var low := {}
	var cuff := {}
	for i in v.size():
		var m: Vector3 = mid.get(piece[i], Vector3.ZERO)
		mid[piece[i]] = m + Vector3(v[i].x, 0.0, 1.0)
		if made != null:
			low[piece[i]] = minf(low.get(piece[i], INF), (made as PackedVector2Array)[i].y)
			cuff[piece[i]] = minf(cuff.get(piece[i], INF), v[i].y)
	var base: int = p.v.size()
	for i in v.size():
		var m: Vector3 = mid[piece[i]]
		var side := absf(m.x / m.z) > 0.05
		var part := 4.0
		if not shoes:
			part = (3.0 if side else 2.0) if pants else (5.0 if cord else (1.0 if side and made != null else 0.0))
		var pin: float = float(pins[i]) if i < pins.size() else col[i].a
		var up := 1.0
		if made != null:                    # (sleeves are cut straight, and some were made longer: as they are)
			var from: float = v[i].y - cuff[piece[i]] if part == 1.0 else (made as PackedVector2Array)[i].y - low[piece[i]]
			up = clampf(from / 0.1, 0.0, 1.0)
		p.v.append(v[i])
		p.n.append(n[i])
		p.uv.append(Vector2(v[i].x, v[i].y))
		p.uv2.append(Vector2(v[i].z, part))
		p.c.append(Color(up, 1.0, 1.0, clampf(pin, 0.0, 1.0)))
		p.f.append(1 if made == null and not shoes else 0)
	for k in b.size():
		p.b.append(bone_of[b[k]] if w[k] > 0.0 else 0)
	p.w.append_array(w)
	for k in idx:
		p.i.append(base + k)


## A surface of a top in one piece: thinned out (the points that stay are the sculpted ones, with their own
## normals, bones and anchors), and told body from sleeve by its bones.
func _add_whole(p: Dictionary, arr: Array, bone_of: PackedInt32Array, pins: Array, what: String, tris: int) -> void:
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var col: PackedColorArray = arr[Mesh.ARRAY_COLOR]
	var b: PackedInt32Array = arr[Mesh.ARRAY_BONES]
	var w: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
	var rib := what == "Rib knit"
	var idx := _thinned(arr, tris)
	var ends := PackedVector3Array()             # the open ends (not the collar)
	if not rib:
		for e in _border(arr[Mesh.ARRAY_INDEX]):
			if v[e].y < 1.3:
				ends.append(v[e])
		p.ends = ends
	var to := {}
	for i in idx:
		if not to.has(i):
			to[i] = p.v.size()
			var arm := 0.0
			for k in 4:
				var bone: int = bone_of[b[i * 4 + k]] if w[i * 4 + k] > 0.0 else 0
				p.b.append(bone)
				p.w.append(w[i * 4 + k])
				if bone in [RiderSkin.B.UA_L, RiderSkin.B.UA_R, RiderSkin.B.FA_L, RiderSkin.B.FA_R]:
					arm += w[i * 4 + k]
			var up := INF
			for e: Vector3 in p.ends:
				up = minf(up, e.distance_squared_to(v[i]))
			var pin: float = float(pins[i]) if i < pins.size() else col[i].a
			p.v.append(v[i])
			p.n.append(arr[Mesh.ARRAY_NORMAL][i])
			p.uv.append(Vector2(v[i].x, v[i].y))
			p.uv2.append(Vector2(v[i].z, 1.0 if arm > 0.5 else 0.0))
			p.c.append(Color(clampf(sqrt(up) / 0.1, 0.0, 1.0), clampf(1.0 - arm, 0.0, 1.0), 0.0 if rib else 1.0, clampf(pin, 0.0, 1.0)))
			p.f.append(1 if rib else 0)
		p.i.append(to[i])
	print("  ", what, ": ", (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3, " -> ", idx.size() / 3, " triangles, ", to.size(), " points")


## A surface of a pair of shoes, thinned, without the MARKS.
func _add_shoe(p: Dictionary, arr: Array, bone_of: PackedInt32Array, what: String, g: String) -> void:
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var b: PackedInt32Array = arr[Mesh.ARRAY_BONES]
	var w: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
	var uv: Variant = arr[Mesh.ARRAY_TEX_UV]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var was := idx.size() / 3
	var piece := _pieces(v, idx)
	var lo := {}
	var hi := {}
	for i in v.size():
		lo[piece[i]] = (lo.get(piece[i], Vector3.INF) as Vector3).min(v[i])
		hi[piece[i]] = (hi.get(piece[i], -Vector3.INF) as Vector3).max(v[i])
	var off := {}
	for m: Array in MARKS.get(g, []):
		if m[0] != what:
			continue
		for q: int in lo:
			var a: Vector3 = lo[q]
			var z: Vector3 = hi[q]
			if a.x < 0.0:                         # the left foot, mirrored
				var x := a.x
				a.x = -z.x
				z.x = -x
			if (a - m[1]).abs()[(a - m[1]).abs().max_axis_index()] < 0.002 and (z - m[2]).abs()[(z - m[2]).abs().max_axis_index()] < 0.002:
				off[q] = true
	var keep := PackedInt32Array()
	for t in range(0, idx.size(), 3):
		if not off.has(piece[idx[t]]):
			keep.append_array([idx[t], idx[t + 1], idx[t + 2]])
	arr[Mesh.ARRAY_INDEX] = keep
	idx = _thinned(arr, 0, SHOE_OFF.get(what, SHOE_OFF_ELSE))
	var to := {}
	for i in idx:
		if not to.has(i):
			to[i] = p.v.size()
			p.v.append(v[i])
			p.n.append(arr[Mesh.ARRAY_NORMAL][i])
			p.uv.append((uv as PackedVector2Array)[i] if uv != null else Vector2(v[i].x, v[i].y))
			p.uv2.append(Vector2(v[i].z, 4.0))
			p.c.append(arr[Mesh.ARRAY_COLOR][i])       # (the laces' own shading)
			p.f.append(0)
			for k in 4:
				p.b.append(bone_of[b[i * 4 + k]] if w[i * 4 + k] > 0.0 else 0)
				p.w.append(w[i * 4 + k])
		p.i.append(to[i])
	p.woven = p.woven or uv != null
	print("  ", what, ": ", was, " -> ", idx.size() / 3, " triangles, ", off.size(), " marks off")


## The surface's triangles thinned out to about this many, or as few as stay within off of where they
## were (a level of detail, on the same points).
func _thinned(arr: Array, tris: int, off := INF) -> PackedInt32Array:
	var im := ImporterMesh.new()
	im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arr)
	im.generate_lods(60.0, 60.0, [])
	var best: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	for l in im.get_surface_lod_count(0):
		var idx := im.get_surface_lod_indices(0, l)
		print("    level ", l, ": ", idx.size() / 3, " triangles, off by ", im.get_surface_lod_size(0, l))
		if im.get_surface_lod_size(0, l) <= off and absi(idx.size() / 3 - tris) < absi(best.size() / 3 - tris):
			best = idx
	return best


## The points on a surface's open edges.
func _border(idx: PackedInt32Array) -> PackedInt32Array:
	var used := {}
	for t in range(0, idx.size(), 3):
		for k in 3:
			var x := idx[t + k]
			var y := idx[t + (k + 1) % 3]
			var e := Vector2i(mini(x, y), maxi(x, y))
			used[e] = used.get(e, 0) + 1
	var out := {}
	for e: Vector2i in used:
		if used[e] == 1:
			out[e.x] = true
			out[e.y] = true
	return PackedInt32Array(out.keys())


## Which piece each point is in (points in the same place are the same point).
func _pieces(v: PackedVector3Array, idx: PackedInt32Array) -> PackedInt32Array:
	var up := PackedInt32Array(range(v.size()))
	var root_of := func(i: int) -> int:
		while up[i] != i:
			i = up[i]
		return i
	var at := {}
	for i in v.size():
		var k := v[i].snappedf(0.00001)
		if at.has(k):
			up[root_of.call(i)] = root_of.call(at[k])
		else:
			at[k] = i
	for t in range(0, idx.size(), 3):
		up[root_of.call(idx[t])] = root_of.call(idx[t + 1])
		up[root_of.call(idx[t + 1])] = root_of.call(idx[t + 2])
	var out := PackedInt32Array()
	for i in v.size():
		out.append(root_of.call(i))
	return out


## A hoodie's hood, pocket and cords, a tee's rib: the nearest point of the body of it (of all of it, sleeves
## too, when it's in one piece), which they move with when it's worn tighter or baggier.
func _followers(p: Dictionary, whole: bool) -> Dictionary:
	var out := {}
	for i in p.v.size():
		if p.f[i] == 0:
			continue
		var best := -1
		var near := INF
		for j in p.v.size():
			if p.f[j] == 0 and (whole or p.uv2[j].y == 0.0):
				var d: float = p.v[i].distance_squared_to(p.v[j])
				if d < near:
					near = d
					best = j
		out[i] = best
	return out
