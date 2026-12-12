extends SceneTree
## Bakes the MakeHuman export (assets/rider/rider.fbx: game-engine skeleton, A-pose, +Z forward)
## into the rider's rest space and proportions (RiderSkin: -Z forward, arms and legs straight
## down, pelvis 1.0 m, shoulders 1.44 m): assets/rider/rider_body.res, an ArrayMesh with
##   surface 0 "skin"  head, neck, collar and arms (hands, torso, feet are under gloves/clothes/shoes)
##   surface 1 "shin"  knee to sock (only shown with shorts)
##   surface 2 "eye"   eyeballs (MakeHuman texture)
##   surface 3 "brow"  eyebrows (alpha texture, tinted with the hair colour)
## COLOR.r of each vertex says how RiderSkin weights it: 0 torso/neck, 0.25 head, 0.5 arm, 0.75 leg.
## Each MakeHuman bone maps its joint segment onto ours (stretched along the bone, thickness kept);
## the head is fitted to RiderSkin's skull ellipsoid so the helmet, hair and beanie still fit.
##   godot --headless --path . --script tools/bake_rider_body.gd

const SRC := "res://assets/rider/rider.fbx"
const OUT := "res://assets/rider/rider_body.res"
const PEL_Y := 1.0
const NECK_Y := 1.5
const SH_Y := 1.44
const SH_X := 0.19
const ELB_Y := SH_Y - 0.30
const WR_Y := ELB_Y - 0.30
const HIP_X := 0.10
const KNEE_Y := PEL_Y - 0.44
const ANK_Y := KNEE_Y - 0.45
const HEAD_C := Vector3(0, NECK_Y + 0.185, -0.005)      # RiderSkin skull ellipsoid centre
const HEAD_R := Vector3(0.082, 0.102, 0.094)           # and radii

var sk: Skeleton3D
var rest := {}          # bone name -> global rest position (flipped to -Z forward)
var maps := {}          # bone index -> Callable(Vector3) -> Vector3 (position map)
var rots := {}          # bone index -> Basis (for normals)
var torso_knots: Array = []
var head_c_mh := Vector3.ZERO
var head_c := Vector3.ZERO
var head_s := 1.0


static func flip(p: Vector3) -> Vector3:
	return Vector3(-p.x, p.y, -p.z)


func _initialize() -> void:
	var root: Node = (load(SRC) as PackedScene).instantiate()
	sk = root.find_children("*", "Skeleton3D", true, false)[0]
	for i in sk.get_bone_count():
		rest[sk.get_bone_name(i)] = flip(sk.get_bone_global_rest(i).origin)
	var body: MeshInstance3D
	var eyes: MeshInstance3D
	var brows: MeshInstance3D
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if mi.name.begins_with("eyebrow"):
			brows = mi
		elif mi.name.begins_with("low-poly") or mi.name.contains("eye"):
			eyes = mi
		else:
			body = mi
	_setup_maps(body)
	var am := ArrayMesh.new()
	_bake(am, body, "skin")
	_bake(am, body, "shin")
	_bake(am, eyes, "eye")
	_bake(am, brows, "brow")
	print("surfaces ", am.get_surface_count())
	var err := ResourceSaver.save(am, OUT)
	print("saved ", OUT, " err=", err)
	root.free()
	quit()


## Weighted vertex data of one MeshInstance3D, flipped: [pos, nrm, uv, bones(names), weights, idx]
func _data(mi: MeshInstance3D) -> Dictionary:
	var a := mi.mesh.surface_get_arrays(0)
	var skin: Skin = mi.skin
	var names := []
	for b in skin.get_bind_count():
		var nm := String(skin.get_bind_name(b))
		if nm == "":
			nm = sk.get_bone_name(skin.get_bind_bone(b))
		names.append(nm)
	var pos: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var nrm: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var bones: PackedInt32Array = a[Mesh.ARRAY_BONES]
	var ws: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
	var per := bones.size() / pos.size()
	var out := {"pos": PackedVector3Array(), "nrm": PackedVector3Array(), "uv": a[Mesh.ARRAY_TEX_UV],
		"w": [], "idx": a[Mesh.ARRAY_INDEX]}
	for v in pos.size():
		out["pos"].append(flip(pos[v]))
		out["nrm"].append(flip(nrm[v]))
		var w := {}
		for k in per:
			var wt := ws[v * per + k]
			if wt > 0.0:
				var nm: String = names[bones[v * per + k]]
				w[nm] = w.get(nm, 0.0) + wt
		out["w"].append(w)
	return out


func _seg(a_mh: Vector3, b_mh: Vector3, a: Vector3, b: Vector3) -> Array:
	var d_mh := b_mh - a_mh
	var d := b - a
	var u := d_mh.normalized()
	var k := d.length() / d_mh.length()
	var r := Basis(Quaternion(u, d.normalized()))
	var f := func(p: Vector3) -> Vector3:
		var q := p - a_mh
		var ax := u * q.dot(u)
		return a + r * (ax * k + (q - ax))
	return [f, r]


func _torso_y(y: float) -> float:
	var kn := torso_knots
	if y <= kn[0][0]:
		return kn[0][1] + (y - kn[0][0])
	for i in kn.size() - 1:
		if y <= kn[i + 1][0]:
			return lerpf(kn[i][1], kn[i + 1][1], (y - kn[i][0]) / (kn[i + 1][0] - kn[i][0]))
	return kn[-1][1] + (y - kn[-1][0])


func _setup_maps(body: MeshInstance3D) -> void:
	var d := _data(body)
	# skull: vertices mostly on the head bone, above the eyes -> fit the RiderSkin ellipsoid
	var lo := Vector3.INF
	var hi := -Vector3.INF
	var head_y: float = (rest["head"] as Vector3).y
	for v in d["pos"].size():
		if d["w"][v].get("head", 0.0) > 0.9 and d["pos"][v].y > head_y + 0.07:
			lo = lo.min(d["pos"][v])
			hi = hi.max(d["pos"][v])
	var size := hi - lo
	head_s = ((2.0 * HEAD_R.x) / size.x + (2.0 * HEAD_R.z) / size.z) * 0.5
	head_c_mh = Vector3((lo.x + hi.x) * 0.5, hi.y, (lo.z + hi.z) * 0.5)
	head_c = Vector3(HEAD_C.x, HEAD_C.y + HEAD_R.y, HEAD_C.z)
	print("MH skull size ", size, " -> scale ", head_s)
	var neck_top: Vector3 = head_c + (rest["head"] - head_c_mh) * head_s
	var z_off: float = 0.006 - rest["neck_01"].z
	torso_knots = [[rest["pelvis"].y, PEL_Y], [rest["upperarm_l"].y, SH_Y], [rest["neck_01"].y, NECK_Y],
		[rest["head"].y, neck_top.y]]
	print("rest pelvis %s shoulder %s neck %s head %s -> head joint at %s" % [rest["pelvis"], rest["upperarm_l"], rest["neck_01"], rest["head"], neck_top])
	var torso := func(p: Vector3) -> Vector3:
		return Vector3(p.x, _torso_y(p.y), p.z + z_off)
	var head := func(p: Vector3) -> Vector3:
		return head_c + (p - head_c_mh) * head_s
	for i in sk.get_bone_count():
		var nm := sk.get_bone_name(i)
		var side := "l" if nm.ends_with("_l") else ("r" if nm.ends_with("_r") else "")
		var s := -1.0 if side == "l" else 1.0          # flipped: MakeHuman's left is -X here
		var f: Callable = torso
		var r := Basis()
		if nm == "head":
			f = head
		elif nm.begins_with("upperarm"):
			var m := _seg(rest["upperarm_" + side], rest["lowerarm_" + side],
				Vector3(SH_X * s, SH_Y, 0), Vector3(SH_X * s, ELB_Y, 0))
			f = m[0]; r = m[1]
		elif side != "" and (nm.begins_with("lowerarm") or nm.begins_with("hand") or nm.split("_")[0] in ["index", "middle", "pinky", "ring", "thumb"]):
			var m := _seg(rest["lowerarm_" + side], rest["hand_" + side],
				Vector3(SH_X * s, ELB_Y, 0), Vector3(SH_X * s, WR_Y, 0))
			f = m[0]; r = m[1]
		elif nm.begins_with("thigh"):
			var m := _seg(rest["thigh_" + side], rest["calf_" + side],
				Vector3(HIP_X * s, PEL_Y, 0), Vector3(HIP_X * 0.95 * s, KNEE_Y, 0))
			f = m[0]; r = m[1]
		elif nm.begins_with("calf") or nm.begins_with("foot") or nm.begins_with("ball"):
			var m := _seg(rest["calf_" + side], rest["foot_" + side],
				Vector3(HIP_X * 0.95 * s, KNEE_Y, 0), Vector3(HIP_X * 0.95 * s, ANK_Y, 0))
			f = m[0]; r = m[1]
		maps[nm] = f
		rots[nm] = r


func _bake(am: ArrayMesh, mi: MeshInstance3D, part: String) -> void:
	var d := _data(mi)
	var n: int = d["pos"].size()
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var col := PackedColorArray()
	var keep := PackedByteArray()
	pos.resize(n)
	nrm.resize(n)
	col.resize(n)
	keep.resize(n)
	for v in n:
		var w: Dictionary = d["w"][v]
		var p := Vector3.ZERO
		var q := Vector3.ZERO
		var tot := 0.0
		var top := ""
		var top_w := -1.0
		for nm: String in w:
			p += (maps[nm] as Callable).call(d["pos"][v]) * w[nm]
			q += (rots[nm] as Basis) * d["nrm"][v] * w[nm]
			tot += w[nm]
			if w[nm] > top_w:
				top_w = w[nm]
				top = nm
		p /= maxf(tot, 1e-6)
		pos[v] = p
		nrm[v] = q.normalized()
		var region := 0.0
		var ok := false
		if part in ["eye", "brow"]:
			region = 0.25
			ok = true
		elif top == "head":
			region = 0.25
			ok = part == "skin"
		elif top == "neck_01" or ((top.begins_with("spine_03") or top.begins_with("clavicle")) and p.y > SH_Y - 0.02):
			# the neck and just the middle of the collar: the shoulders stay under the shirt
			ok = part == "skin" and absf(p.x) < 0.075
		elif top.begins_with("upperarm") or top.begins_with("lowerarm"):
			region = 0.5
			# from inside the sleeve (the top of the shoulder would poke through it) to the glove
			ok = part == "skin" and p.y > WR_Y + 0.02 and p.y < SH_Y - 0.06
		elif top.begins_with("thigh") or top.begins_with("calf"):
			region = 0.75
			ok = part == "shin" and p.y < KNEE_Y + 0.09 and p.y > ANK_Y + 0.07
		col[v] = Color(region, 0, 0)
		keep[v] = 1 if ok else 0
	# smooth normals: the export splits vertices along every UV seam and quad, each copy with its
	# own normal (a faceted, speckled look). Average the faces round each position instead.
	var acc := {}
	var idx0: PackedInt32Array = d["idx"]
	for t in range(0, idx0.size(), 3):
		var a := pos[idx0[t]]
		# Godot's front faces wind clockwise
		var fn := (pos[idx0[t + 2]] - a).cross(pos[idx0[t + 1]] - a)
		for k in 3:
			var key := Vector3i((pos[idx0[t + k]] * 2000.0).round())
			acc[key] = acc.get(key, Vector3.ZERO) + fn
	for v in n:
		var sm: Vector3 = acc.get(Vector3i((pos[v] * 2000.0).round()), nrm[v])
		if sm.length() > 1e-12:
			nrm[v] = sm.normalized()
	# keep whole triangles, reindex
	var idx: PackedInt32Array = d["idx"]
	var remap := PackedInt32Array()
	remap.resize(n)
	remap.fill(-1)
	var o_pos := PackedVector3Array()
	var o_nrm := PackedVector3Array()
	var o_uv := PackedVector2Array()
	var o_col := PackedColorArray()
	var o_idx := PackedInt32Array()
	var uv: PackedVector2Array = d["uv"]
	for t in range(0, idx.size(), 3):
		if keep[idx[t]] == 0 or keep[idx[t + 1]] == 0 or keep[idx[t + 2]] == 0:
			continue
		for k in 3:
			var v := idx[t + k]
			if remap[v] < 0:
				remap[v] = o_pos.size()
				o_pos.append(pos[v])
				o_nrm.append(nrm[v])
				o_uv.append(uv[v])
				o_col.append(col[v])
			o_idx.append(remap[v])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = o_pos
	arr[Mesh.ARRAY_NORMAL] = o_nrm
	arr[Mesh.ARRAY_TEX_UV] = o_uv
	arr[Mesh.ARRAY_COLOR] = o_col
	arr[Mesh.ARRAY_INDEX] = o_idx
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	am.surface_set_name(am.get_surface_count() - 1, part)
	var src_mat := mi.mesh.surface_get_material(0)
	if part in ["eye", "brow"] and src_mat:
		am.surface_set_material(am.get_surface_count() - 1, src_mat)
	print("%s: %d of %d verts, %d tris" % [part, o_pos.size(), n, o_idx.size() / 3])
