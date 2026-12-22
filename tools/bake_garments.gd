extends SceneTree
## The clothes made in Loam Studio (assets_src/garments, on the rider's own bones) into what the Garage
## puts on the rider (rider_garments.gd): bones in RiderSkin's order, and what garage_cloth.gdshader
## reads: UV and UV2.x the rest position, UV2.y the part, COLOR.a the painted anchors (1 pinned, 0 loose),
## COLOR.r how far up from the open end (hem, cuff), a tenth of a metre at the most.
##   godot --headless --path . -s tools/bake_garments.gd [-- <folder>]
## <folder>: the studio's own user data, if weights were saved there (Tee.json ...): those win over the models'.

const FROM := "res://assets_src/garments/"
const TO := "res://assets/garments/"
const NAMES := ["Tee", "Hoodie", "Ride_Pants", "Trail_Pants", "Shorts", "Flat_Shoes", "MX_Boots"]
## The studio's materials -> the game's (RiderSkin.mat); anything else is cloth, one surface.
const SHOE := {"Upper": "shoe", "Rubber": "sole", "Trim": "shoe_trim", "Padding": "shoe_pad"}


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	DirAccess.make_dir_recursive_absolute(TO)
	for g: String in NAMES:
		_bake(g, args[0].path_join(g + ".json") if not args.is_empty() else "")
	quit()


func _bake(g: String, weights: String) -> void:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(ProjectSettings.globalize_path(FROM + g + ".glb"), state) != OK:
		push_error("can't read " + g)
		return
	var scene := doc.generate_scene(state)
	var mi: MeshInstance3D = scene.find_children("*", "MeshInstance3D", true, false)[0]
	var bone_of := PackedInt32Array()
	for i in mi.skin.get_bind_count():
		var n := String(mi.skin.get_bind_name(i))
		if n == "":
			n = (mi.get_node(mi.skeleton) as Skeleton3D).get_bone_name(mi.skin.get_bind_bone(i))
		bone_of.append(RiderSkin.NAMES.find(n))
	assert(not -1 in bone_of)
	var pins: Array = []
	if weights != "" and FileAccess.file_exists(weights):
		pins = JSON.parse_string(FileAccess.get_file_as_string(weights))
		print(g, ": anchors from ", weights)
	var shoes := g in ["Flat_Shoes", "MX_Boots"]
	var pants := g in ["Ride_Pants", "Trail_Pants", "Shorts"]
	var parts := {}                        # material -> arrays gathered so far
	for s in mi.mesh.get_surface_count():
		var arr := mi.mesh.surface_get_arrays(s)
		var name := mi.mesh.surface_get_material(s).resource_name
		var key: String = SHOE[name] if shoes else ("pants" if pants else "shirt")
		if not parts.has(key):
			parts[key] = {"v": PackedVector3Array(), "n": PackedVector3Array(), "uv": PackedVector2Array(), "uv2": PackedVector2Array(),
				"c": PackedColorArray(), "b": PackedInt32Array(), "w": PackedFloat32Array(), "i": PackedInt32Array(), "f": PackedInt32Array()}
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
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		am.surface_set_name(am.get_surface_count() - 1, key)
		if not shoes:
			follow = _followers(p)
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


## A hoodie's hood, pocket and cords: the nearest point of the body of it, which they move with when it's
## worn tighter or baggier.
func _followers(p: Dictionary) -> Dictionary:
	var out := {}
	for i in p.v.size():
		if p.f[i] == 0:
			continue
		var best := -1
		var near := INF
		for j in p.v.size():
			if p.f[j] == 0 and p.uv2[j].y == 0.0:
				var d: float = p.v[i].distance_squared_to(p.v[j])
				if d < near:
					near = d
					best = j
		out[i] = best
	return out
