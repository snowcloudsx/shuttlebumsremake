extends SceneTree
## Step 3 of the Ten Stitches trail builder: build.py's trail.tsm -> assets/maps/ten_stitches.bin.
##   godot --headless --path . --script tools/ten_stitches/pack.gd -- <folder>

func _init() -> void:
	var from: String = OS.get_cmdline_user_args()[0] + "/trail.tsm"
	var raw := FileAccess.get_file_as_bytes(from)
	assert(raw.slice(0, 4).get_string_from_ascii() == "TSM1")
	var body := raw.slice(12).decompress(raw.decode_u32(8), FileAccess.COMPRESSION_DEFLATE)
	var e := {}
	var at := 0
	for k in raw.decode_u32(4):
		var n := body.decode_u32(at)
		var name := body.slice(at + 4, at + 4 + n).get_string_from_utf8()
		at += 4 + n
		n = body.decode_u32(at)
		e[name] = body.slice(at + 4, at + 4 + n)
		at += 4 + n
	var meta: Dictionary = JSON.parse_string((e["meta"] as PackedByteArray).get_string_from_utf8())
	var out := {"version": 1, "steep": float(meta.get("steep", 222.0)), "even": float(meta.get("even", 0.0)), "slide": float(meta.get("slide", 0.0)), "water": float(meta["water"]), "length": float(meta["length"]), "drop": float(meta["drop"]),
		"marks": meta["marks"]}
	var h := (e["heights"] as PackedByteArray).to_float32_array()
	for k in h.size():
		h[k] = roundf(h[k] * 512.0) / 512.0
	out["heights"] = h
	var dirt := (e["dirt"] as PackedByteArray).to_float32_array()
	for k in dirt.size():
		dirt[k] = roundf(dirt[k] * 256.0) / 256.0
	out["dirt"] = dirt
	out["cells"] = (e["cells"] as PackedByteArray).to_int32_array()
	var delta := (e["delta"] as PackedByteArray).to_float32_array()
	for k in delta.size():
		delta[k] = roundf(delta[k] * 1024.0) / 1024.0
	out["delta"] = delta
	out["fdirt"] = e["fdirt"]
	var line := (e["line"] as PackedByteArray).to_vector3_array()
	out["line"] = line
	# the timed trail (TrailRecords / Race): start, checkpoints and finish
	var thin := PackedVector3Array()
	for k in line.size():
		if k >= int(meta.get("start_at", 6)) and k <= int(meta.get("finish_at", line.size() - 10)) and k % 2 == 0:
			thin.append(line[k])
	var gate := func(s: float, w: float) -> Dictionary:
		var k := clampi(roundi(s), 1, line.size() - 2)
		var hd := line[k + 1] - line[k - 1]
		hd.y = 0.0
		return {"point": line[k], "heading": hd.normalized(), "width": w}
	var trail := {"name": "Ten Stitches", "diff": 3, "timed": true, "built_in": true, "points": PackedVector3Array(), "settings": {"width": 2.0}, "sections": [],
		"line": thin, "checkpoints": []}
	for c: Dictionary in meta.get("checkpoints", []):
		(trail["checkpoints"] as Array).append(gate.call(float(c["s"]), float(c["w"])))
	out["trail"] = trail
	var spawn := func(name: String, s: float, kmh: float) -> Dictionary:
		var g: Dictionary = gate.call(s, 0.0)
		return {"point": g["point"], "heading": g["heading"], "speed": kmh, "name": name}
	out["home"] = spawn.call("Top of Ten Stitches", float(meta.get("home_at", 2.0)), 0.0)
	var spawns := [out["home"].duplicate()]
	for c: Dictionary in meta.get("starts", []):
		spawns.append(spawn.call(str(c["name"]), float(c["s"]), float(c.get("kmh", 0.0))))
	out["spawns"] = spawns
	# other ways down (for the test rider and the arrows where they leave the line)
	out["alts"] = {}
	for n: String in meta.get("alts", {}):
		var q: Dictionary = meta["alts"][n]
		var pts := PackedVector3Array()
		for v: Array in q["pts"]:
			pts.append(Vector3(v[0], v[1], v[2]))
		out["alts"][n] = {"v": float(q.get("v", 6.0)), "s0": float(q["s0"]), "s1": float(q["s1"]), "pts": pts}
	out["pace"] = meta.get("pace", [])
	var trees := PackedVector3Array()          # x, z, height
	for v: Array in meta.get("trees", []):
		trees.append(Vector3(v[0], v[1], v[2]))
	out["trees"] = trees
	out["signs"] = meta.get("signs", [])
	out["mesh"] = _meshes(e)
	var f := FileAccess.open_compressed("res://assets/maps/ten_stitches.bin", FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	f.store_var(out)
	f.close()
	print("ten_stitches.bin: %.0f KB, %d cells, line %d m" % [FileAccess.get_file_as_bytes("res://assets/maps/ten_stitches.bin").size() / 1024.0, (out["cells"] as PackedInt32Array).size(), line.size()])
	quit()


## The rocks and wood, square by square, each with simpler versions for further away.
func _meshes(e: Dictionary) -> Array:
	var out := []
	if not e.has("m_head"):
		return out
	var head := (e["m_head"] as PackedByteArray).to_int32_array()
	var v := (e["m_v"] as PackedByteArray).to_vector3_array()
	var nb: PackedByteArray = e["m_n"]
	var cb: PackedByteArray = e["m_c"]
	for q in v.size():
		v[q] = (v[q] * 1024.0).round() / 1024.0          # (a millimetre is plenty, and it packs far smaller)
	var ix := (e["m_i"] as PackedByteArray).to_int32_array()
	var v0 := 0
	var i0 := 0
	var tris := 0
	var far := 0
	for k in head.size() / 6:
		var nv := head[k * 6 + 4]
		var ni := head[k * 6 + 5]
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v.slice(v0, v0 + nv)
		var nn := PackedVector3Array()
		var cc := PackedColorArray()
		for q in range(v0, v0 + nv):
			nn.append(Vector3(nb.decode_s8(q * 3), nb.decode_s8(q * 3 + 1), nb.decode_s8(q * 3 + 2)) / 127.0)
			cc.append(Color8(cb[q * 4], cb[q * 4 + 1], cb[q * 4 + 2]))
		arr[Mesh.ARRAY_NORMAL] = nn
		arr[Mesh.ARRAY_COLOR] = cc
		arr[Mesh.ARRAY_INDEX] = ix.slice(i0, i0 + ni)
		var im := ImporterMesh.new()
		im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arr)
		var lods := {}
		if head[k * 6 + 3] == 1:
			im.generate_lods(25.0, 60.0, [])
			for q in im.get_surface_lod_count(0):
				lods[im.get_surface_lod_size(0, q)] = im.get_surface_lod_indices(0, q)
				far = far if q else far + im.get_surface_lod_indices(0, q).size() / 3
		out.append([head[k * 6], head[k * 6 + 1], head[k * 6 + 2], head[k * 6 + 3], arr[Mesh.ARRAY_VERTEX], nn, cc, arr[Mesh.ARRAY_INDEX], lods])
		tris += ni / 3
		v0 += nv
		i0 += ni
	print("meshes: %d, %d triangles, first LOD %d" % [out.size(), tris, far])
	return out
