extends SceneTree
## Bakes the MakeHuman hand (assets/rider/rider.fbx, CC0) gripping the bar into the rider's rest
## space: assets/rider/rider_hands.res, one ArrayMesh surface with both hands (the right hand is
## the left one mirrored). RiderSkin uses it for the gloves when it exists.
## Rest space (RiderSkin): the hand bone at the wrist (SH_X * s, WR_Y, 0); the bar along X,
## GRIP_PALM below it; -Y runs wrist -> grip (forward along the arm), +Z is the palm side (down on
## the bike), -Z the back of the hand (up), +X the rider's right. Inside (the stem) = -s.
## The hand is placed so the palm rests on the grip, then each finger joint curls (knuckle first)
## until it touches the bar, like a real grasp; the thumb wraps under from the inside.
## COLOR per vertex: r = finger (1) or hand (0), g = palm side (1) or back (0), b = segment
## (0 hand, 0.33 / 0.66 / 1.0 the three finger bones) for the glove shader.
##   godot --headless --path . --script tools/bake_rider_hands.gd
## With `-- --poses` it leaves that file alone and saves rider_hand_l.res / rider_hand_r.res instead
## (CareerHands): one hand each, gripping the bar, with the other POSES as blend shapes.

const SRC := "res://assets/rider/rider.fbx"
const OUT := "res://assets/rider/rider_hands.res"
const SH_X := 0.19
const WR_Y := 1.44 - 0.60
const GRIP_PALM := 0.065
const GRIP_R := 0.0165          # bar + grip radius
const TILT := 15.0              # hand tilted back from the forearm line (wrist slightly extended)
const BAR_FROM_MCP := -0.008    # the grip sits in the base of the fingers, just past the middle knuckle
const STEP := 2.5
const THUMB_MAX := [30.0, 45.0, 40.0]
const HAND_SCALE := 0.88         # MakeHuman's hand is ~21 cm; a real one ~18.5
const FINGER_HALF := 0.0085     # finger centre line -> palm-side skin
const ADDUCT := 0.8             # how far the splayed fingers close up (1 = parallel)
const FINGERS := ["index", "middle", "ring", "pinky"]
const MAX_CURL := [95.0, 105.0, 80.0]      # per joint (knuckle, middle, tip), degrees

## What else a hand does (career mode): degrees per joint (knuckle, middle, tip) from MakeHuman's
## open hand, for index, middle, ring and little finger; then where the thumb's tip goes (metres from
## the wrist: x toward the thumb's side, -y toward the fingers, z out of the palm).
const POSES := {
	"relax": [[14, 20, 12], [20, 24, 14], [24, 28, 16], [28, 30, 18], Vector3(0.050, -0.074, 0.026)],
	"flat": [[-2, -4, -2], [-2, -4, -2], [-2, -4, -2], [-2, -4, -2], Vector3(0.066, -0.068, 0.004)],
	"pinch": [[44, 44, 16], [52, 52, 24], [62, 58, 30], [68, 62, 34], Vector3(0.026, -0.060, 0.044)],
	"phone": [[-2, 10, 70], [-2, 14, 70], [0, 18, 64], [8, 30, 44], Vector3(0.030, -0.046, 0.036)],
	"point": [[4, 8, 4], [66, 78, 40], [72, 82, 42], [76, 82, 42], Vector3(0.012, -0.046, 0.036)],
	"big": [[22, 44, 40], [22, 46, 42], [24, 46, 42], [28, 46, 40], Vector3(0.036, -0.052, 0.058)],
}

var _kept := {}     # finger -> [pivots, axes, closing-up swing, bone names]
var sk: Skeleton3D
var rest := {}      # bone -> Transform3D (MH global rest)
var g := Vector3(-SH_X, WR_Y - GRIP_PALM, 0.0)     # bar centre (left hand)
var _wrist := Vector3.ZERO
var _R := Basis()
var _o := Vector3.ZERO


func _initialize() -> void:
	var doc := FBXDocument.new()
	var state := FBXState.new()
	var err := doc.append_from_file(ProjectSettings.globalize_path(SRC), state)
	if err != OK:
		push_error("can't read " + SRC)
		quit(1)
		return
	var root: Node = doc.generate_scene(state)
	sk = root.find_children("*", "Skeleton3D", true, false)[0]
	for i in sk.get_bone_count():
		rest[sk.get_bone_name(i)] = sk.get_bone_global_rest(i)
	var body: MeshInstance3D
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if not mi.name.begins_with("eyebrow") and not mi.name.begins_with("low-poly"):
			body = mi
	var am := _bake(body)
	if OS.get_cmdline_user_args().has("--poses"):
		root.free()
		quit()
		return
	err = ResourceSaver.save(am, OUT)
	print("saved ", OUT, " err=", err)
	root.free()
	quit()


func _bone_of(nm: String) -> String:
	return nm


func _is_hand_bone(nm: String) -> bool:
	return nm == "hand_l" or (nm.ends_with("_l") and nm.split("_")[0] in FINGERS + ["thumb"])


func _bake(body: MeshInstance3D) -> ArrayMesh:
	var a := body.mesh.surface_get_arrays(0)
	var skin: Skin = body.skin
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
	var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var per := bones.size() / pos.size()

	# --- the MH hand frame: f along the hand (wrist -> middle knuckle), a across toward the index,
	# np the palm normal (the side the fingers bend to)
	var o: Vector3 = rest["hand_l"].origin
	var mcp: Vector3 = rest["middle_01_l"].origin
	var f := (mcp - o).normalized()
	var across: Vector3 = rest["index_01_l"].origin - rest["pinky_01_l"].origin
	var acr := (across - f * across.dot(f)).normalized()
	var np := f.cross(acr)
	var bend: Vector3 = rest["middle_03_l"].origin - rest["middle_01_l"].origin
	bend -= f * bend.dot(f)
	var thumb: Vector3 = rest["thumb_03_l"].origin - o
	print("palm test: finger bend %.4f  thumb %.4f" % [bend.dot(np), thumb.dot(np)])
	if bend.dot(np) + thumb.dot(np) < 0.0:
		np = -np
	# target frame (left hand): along -Y tilted back, inside = +X, palm +Z
	var t := deg_to_rad(TILT)
	var f2 := Vector3(0, -cos(t), -sin(t))
	var n2 := Vector3(0, -sin(t), cos(t))
	var a2 := Vector3(1, 0, 0)
	var B1 := Basis(f, acr, np)
	var B2 := Basis(f2, a2, n2)
	print("handedness MH %.2f target %.2f" % [B1.determinant(), B2.determinant()])
	if signf(B1.determinant()) != signf(B2.determinant()):
		push_error("hand frame handedness mismatch")
		quit(1)
	var R := B2 * B1.inverse()
	var wrist := Vector3(-SH_X, 0.0, 0.0)
	var mcp_off := R * (mcp - o) * HAND_SCALE
	wrist.y = g.y - BAR_FROM_MCP - mcp_off.y
	print("MH wrist -> middle knuckle %.3f m; MH wrist sits %.3f above the hand bone" % [(mcp - o).length(), wrist.y - WR_Y])

	# --- vertices of the left hand (+ a short cuff up the forearm)
	var arm_dir: Vector3 = (o - rest["lowerarm_l"].origin).normalized()
	var vmap := {}
	var P := PackedVector3Array()
	var N := PackedVector3Array()
	var W := []          # per vertex: {bone: weight}
	var dom := []        # dominant hand bone
	for v in pos.size():
		var w := {}
		var hw := 0.0
		for k in per:
			var wt := ws[v * per + k]
			if wt > 0.0:
				var nm: String = names[bones[v * per + k]]
				w[nm] = w.get(nm, 0.0) + wt
				if _is_hand_bone(nm):
					hw += wt
		var q := pos[v] - o
		var along := q.dot(arm_dir)
		var radial := (q - arm_dir * along).length()
		if not (hw > 0.5 or (along > -0.035 and radial < 0.07 and w.has("lowerarm_l"))):
			continue
		if pos[v].x < 0.2:
			continue
		vmap[v] = P.size()
		P.append(pos[v])
		N.append(nrm[v])
		var best := "hand_l"
		var bw := -1.0
		for nm: String in w:
			if _is_hand_bone(nm) and w[nm] > bw:
				bw = w[nm]
				best = nm
		dom.append(best)
		W.append(w)
	print("hand vertices ", P.size())

	# --- place rigidly: p' = wrist + R (p - o), then slide along the palm normal until the palm
	# just touches the grip
	_wrist = wrist
	_R = R
	_o = o
	var place := func(p: Vector3) -> Vector3: return _wrist + _R * ((p - _o) * HAND_SCALE)
	for it in 4:
		var dmin := INF
		for i in P.size():
			if dom[i] == "hand_l" and (R * N[i]).dot(n2) > 0.3:
				var p: Vector3 = place.call(P[i])
				dmin = minf(dmin, Vector2(p.y - g.y, p.z - g.z).length())
		var gap := dmin - (GRIP_R + 0.0008)
		_wrist += n2 * gap
		print("palm gap %.4f" % gap)

	# --- curl, like a real grasp: all three joints of a finger close together; when a segment
	# touches the bar, it and every joint before it stop, the joints after it keep closing
	var T := {}
	for nm: String in rest:
		T[nm] = Transform3D()
	var placed := PackedVector3Array()
	placed.resize(P.size())
	for i in P.size():
		placed[i] = place.call(P[i])
	var bar_d := func(p: Vector3) -> float: return Vector2(p.y - g.y, p.z - g.z).length()
	var curl := {}
	for fn: String in FINGERS + ["thumb"]:
		var chain := [fn + "_01_l", fn + "_02_l", fn + "_03_l"]
		var piv := []
		var ax := []
		var segv := []
		for j in 3:
			var nm: String = chain[j]
			var pv: Vector3 = place.call((rest[nm] as Transform3D).origin)
			# curl straight round the bar (fingers), the bone's own axis for the thumb
			var jax: Vector3 = a2
			var nxt: Vector3 = place.call((rest[chain[j + 1]] as Transform3D).origin) if j < 2 else pv + (pv - (place.call((rest[chain[1]] as Transform3D).origin) as Vector3))
			var palm_dir := n2 if fn != "thumb" else (n2 + Vector3(0, -0.5, 0)).normalized()
			if (Basis(jax, 0.1) * (nxt - pv) - (nxt - pv)).dot(palm_dir) < 0.0:
				jax = -jax
			piv.append(pv)
			ax.append(jax)
			var vs := PackedInt32Array()
			for i in P.size():
				if dom[i] == nm:
					vs.append(i)
			segv.append(vs)
		# fingers together (MakeHuman's rest hand is splayed): swing each finger about the palm
		# normal at its knuckle until it runs along the hand
		var ad := Transform3D()
		if fn != "thumb":
			var fd: Vector3 = (place.call((rest[chain[2]] as Transform3D).origin) as Vector3) - (piv[0] as Vector3)
			var fdp := (fd - n2 * fd.dot(n2)).normalized()
			var sa := fdp.signed_angle_to(f2, n2) * ADDUCT
			ad = _rot_about(piv[0], n2, sa)
			for j in 3:
				piv[j] = ad * (piv[j] as Vector3)
		var ang := [0.0, 0.0, 0.0]
		var active := [true, true, true]
		var rate := [1.0, 1.15, 0.85] if fn != "thumb" else [0.7, 1.0, 0.8]
		var maxa: Array = MAX_CURL if fn != "thumb" else [35.0, 50.0, 45.0]
		var tr := []
		ang = _wrap(piv, ax, ad, chain, place, fn == "thumb")
		active = [false, false, false]
		while active.has(true):
			var trial := ang.duplicate()
			for j in 3:
				if active[j]:
					trial[j] = minf(trial[j] + STEP * rate[j], maxa[j])
			tr = _chain(piv, ax, trial, ad)
			var hit_k := -1
			for k in 3:
				if not (active.slice(0, k + 1)).has(true):
					continue          # this segment isn't moving
				for i: int in segv[k]:
					if bar_d.call((tr[k] as Transform3D) * placed[i]) < GRIP_R + 0.0008:
						hit_k = k
				if hit_k >= 0:
					break
			if hit_k >= 0:
				for j in hit_k + 1:
					active[j] = false
				continue
			ang = trial
			for j in 3:
				if ang[j] >= maxa[j]:
					active[j] = false
		_kept[fn] = [piv, ax, ad, chain]
		tr = _chain(piv, ax, ang, ad)
		print(fn, " stopped by contact at ", ang)
		for j in 3:
			T[chain[j]] = tr[j]
			curl[chain[j]] = snappedf(ang[j], 0.1)
	print("curl ", curl)

	# --- skin every vertex with its weights (linear blend), build the mesh (left + mirrored right)
	var outP := PackedVector3Array()
	var outN := PackedVector3Array()
	var outC := PackedColorArray()
	for i in P.size():
		var p := Vector3.ZERO
		var n := Vector3.ZERO
		var tot := 0.0
		var w: Dictionary = W[i]
		for nm: String in w:
			var tr: Transform3D = T.get(nm, Transform3D()) if _is_hand_bone(nm) else Transform3D()
			p += (tr * placed[i]) * w[nm]
			n += (tr.basis * (R * N[i])) * w[nm]
			tot += w[nm]
		p /= maxf(tot, 1e-6)
		# cuff: sit just outside the forearm skin
		if p.y > WR_Y - 0.01:
			var c := Vector3(-SH_X, p.y, 0.0)
			p = c + (p - c) * lerpf(1.0, 1.12, smoothstep(WR_Y - 0.01, WR_Y + 0.02, p.y))
		outP.append(p)
		outN.append(n.normalized())
		var d: String = dom[i]
		var fing := 0.0 if d == "hand_l" else 1.0
		var seg := 0.0
		if fing > 0.0:
			seg = float(d.split("_")[1].to_int()) / 3.0
		var palm := 1.0 if (R * N[i]).dot(n2) > 0.2 else 0.0
		outC.append(Color(fing, palm, seg, 1.0 if d.begins_with("thumb") else 0.0))
	var tris := PackedInt32Array()
	for k in range(0, idx.size(), 3):
		if vmap.has(idx[k]) and vmap.has(idx[k + 1]) and vmap.has(idx[k + 2]):
			tris.append_array([vmap[idx[k]], vmap[idx[k + 1]], vmap[idx[k + 2]]])
	var n0 := outP.size()
	var allP := outP.duplicate()
	var allN := outN.duplicate()
	var allC := outC.duplicate()
	for i in n0:
		allP.append(Vector3(-outP[i].x, outP[i].y, outP[i].z))
		allN.append(Vector3(-outN[i].x, outN[i].y, outN[i].z))
		allC.append(outC[i])
	var allT := tris.duplicate()
	for k in range(0, tris.size(), 3):
		allT.append_array([tris[k] + n0, tris[k + 2] + n0, tris[k + 1] + n0])
	# smooth normals from the posed shape, welded by position (MakeHuman splits vertices at UV seams)
	var key := func(v: Vector3) -> Vector3i: return Vector3i((v * 20000.0).round())
	var acc := {}
	var rewound := 0
	for k in range(0, allT.size(), 3):
		# wind every triangle to face out (along its vertices' skinned normals)
		var p0 := allP[allT[k]]
		var fn0 := (allP[allT[k + 2]] - p0).cross(allP[allT[k + 1]] - p0)
		if fn0.dot(allN[allT[k]] + allN[allT[k + 1]] + allN[allT[k + 2]]) < 0.0:
			var tmp := allT[k + 1]
			allT[k + 1] = allT[k + 2]
			allT[k + 2] = tmp
			rewound += 1
	print("rewound ", rewound, " triangles")
	for k in range(0, allT.size(), 3):
		var pa := allP[allT[k]]
		var fnrm := (allP[allT[k + 2]] - pa).cross(allP[allT[k + 1]] - pa)
		for m in 3:
			var kk: Vector3i = key.call(allP[allT[k + m]])
			acc[kk] = acc.get(kk, Vector3.ZERO) + fnrm
	var flipped := 0
	for i in allP.size():
		var nn: Vector3 = (acc.get(key.call(allP[i]), allN[i]) as Vector3).normalized()
		if nn.dot(allN[i]) < 0.0:
			flipped += 1
		allN[i] = nn
	print("normals: ", flipped, " of ", allP.size(), " disagree with the skinned ones")
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	for p in allP:
		uv.append(Vector2(p.x, p.y))
		uv2.append(Vector2(p.z, 0.0))
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = allP
	arr[Mesh.ARRAY_NORMAL] = allN
	arr[Mesh.ARRAY_COLOR] = allC
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_TEX_UV2] = uv2
	arr[Mesh.ARRAY_INDEX] = allT
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	print("triangles ", allT.size() / 3)
	if OS.get_cmdline_user_args().has("--poses"):
		_bake_poses(P.size(), placed, W, R, N, allT, allP, allN, uv, uv2, allC)
	return am


## One mesh per hand: the grip above as the base, every other pose as a blend shape. The meta "at"
## has where the fingertips are in each pose (hand space: from the wrist, -y toward the fingers).
func _bake_poses(n0: int, placed: PackedVector3Array, W: Array, R: Basis, N: PackedVector3Array, tris: PackedInt32Array,
		grip_p: PackedVector3Array, grip_n: PackedVector3Array, uv: PackedVector2Array, uv2: PackedVector2Array, col: PackedColorArray) -> void:
	var order := FINGERS + ["thumb"]
	var shapes := {}
	var at := {}
	for id: String in POSES:
		var T := {}
		var tips := {}
		for k in order.size():
			var fn: String = order[k]
			var d: Array = _kept[fn]
			var piv: Array = d[0]
			var ax: Array = d[1]
			var pre: Transform3D = d[2]
			var bend: Array = POSES[id][k] if POSES[id][k] is Array else []
			if fn == "thumb":
				var best := _thumb_to(piv, ax, (POSES[id][k] as Vector3) + Vector3(-SH_X, WR_Y, 0))
				piv = best[0]
				ax = best[1]
				pre = best[2]
				bend = best[3]
			var tr := _chain(piv, ax, bend, pre)
			for j in 3:
				T[d[3][j]] = tr[j]
			var tip: Vector3 = (piv[2] as Vector3) + ((piv[2] as Vector3) - (piv[1] as Vector3)) * 0.85
			tips[fn] = (tr[2] as Transform3D) * (pre.affine_inverse() * tip) - Vector3(-SH_X, WR_Y, 0)
		at[id] = tips
		var ps := PackedVector3Array()
		var ns := PackedVector3Array()
		for i in n0:
			var p := Vector3.ZERO
			var n := Vector3.ZERO
			var tot := 0.0
			for nm: String in W[i]:
				var tr: Transform3D = T.get(nm, Transform3D()) if _is_hand_bone(nm) else Transform3D()
				p += (tr * placed[i]) * W[i][nm]
				n += (tr.basis * (R * N[i])) * W[i][nm]
				tot += W[i][nm]
			p /= maxf(tot, 1e-6)
			if p.y > WR_Y - 0.01:
				var c := Vector3(-SH_X, p.y, 0.0)
				p = c + (p - c) * lerpf(1.0, 1.12, smoothstep(WR_Y - 0.01, WR_Y + 0.02, p.y))
			ps.append(p)
			ns.append(n.normalized())
		# smooth normals from the posed shape, welded by position in the hand as it was modelled
		var acc := {}
		for k in range(0, tris.size() / 2, 3):
			var fnrm := (ps[tris[k + 2]] - ps[tris[k]]).cross(ps[tris[k + 1]] - ps[tris[k]])
			for m in 3:
				var kk := Vector3i((placed[tris[k + m]] * 20000.0).round())
				acc[kk] = acc.get(kk, Vector3.ZERO) + fnrm
		for i in n0:
			ns[i] = (acc.get(Vector3i((placed[i] * 20000.0).round()), ns[i]) as Vector3).normalized()
		shapes[id] = [ps, ns]
	for side in 2:
		var am := ArrayMesh.new()
		am.blend_shape_mode = Mesh.BLEND_SHAPE_MODE_NORMALIZED
		var sets := []
		var mir := Vector3(1, 1, 1) if side == 0 else Vector3(-1, 1, 1)
		for id: String in POSES:
			am.add_blend_shape(id)
			var a := []
			a.resize(Mesh.ARRAY_MAX)
			var ps := PackedVector3Array()
			var ns := PackedVector3Array()
			for i in n0:
				ps.append(shapes[id][0][i] * mir)
				ns.append(shapes[id][1][i] * mir)
			a[Mesh.ARRAY_VERTEX] = ps
			a[Mesh.ARRAY_NORMAL] = ns
			sets.append(a)
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = grip_p.slice(side * n0, (side + 1) * n0)
		arr[Mesh.ARRAY_NORMAL] = grip_n.slice(side * n0, (side + 1) * n0)
		arr[Mesh.ARRAY_TEX_UV] = uv.slice(side * n0, (side + 1) * n0)
		arr[Mesh.ARRAY_TEX_UV2] = uv2.slice(side * n0, (side + 1) * n0)
		arr[Mesh.ARRAY_COLOR] = col.slice(side * n0, (side + 1) * n0)
		var ix := PackedInt32Array()
		var half := tris.size() / 2
		for k in range(side * half, (side + 1) * half):
			ix.append(tris[k] - side * n0)
		arr[Mesh.ARRAY_INDEX] = ix
		var bones := PackedInt32Array()
		var ws := PackedFloat32Array()
		var o := 3 * side
		for p in (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array):
			var t := smoothstep(WR_Y + 0.05, WR_Y + 0.015, p.y)
			bones.append_array([RiderSkin.B.FA_L + o, RiderSkin.B.HAND_L + o, 0, 0])
			ws.append_array([1.0 - t, t, 0.0, 0.0])
		arr[Mesh.ARRAY_BONES] = bones
		arr[Mesh.ARRAY_WEIGHTS] = ws
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, sets)
		am.set_meta("at", at)
		print("saved hand ", side, " err=", ResourceSaver.save(am, "res://assets/rider/rider_hand_%s.res" % ["l", "r"][side], ResourceSaver.FLAG_COMPRESS))
	print(at)


## The thumb swung about its root and bent so its tip lands on `goal` (a search; bending as little as
## it can): [pivots, axes, swing, angles].
func _thumb_to(piv0: Array, ax0: Array, goal: Vector3) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var best := [0.0, 0.0, 5.0, 12.0, 10.0]
	var best_e := INF
	var out := []
	for n in 6000:
		var v := best.duplicate()
		var r := 30.0 * (1.0 - n / 6000.0) + 0.5
		if n > 0:
			for j in 5:
				v[j] += rng.randf_range(-r, r)
		v = [clampf(v[0], -10, 50), clampf(v[1], -25, 60), clampf(v[2], -10, 30), clampf(v[3], 0, 50), clampf(v[4], -5, 45)]
		var q := _rot_about(piv0[0], Vector3.BACK, deg_to_rad(-v[0])) * _rot_about(piv0[0], Vector3.UP, deg_to_rad(-v[1]))
		var piv := piv0.map(func(w: Vector3) -> Vector3: return q * w)
		var ax := ax0.map(func(w: Vector3) -> Vector3: return q.basis * w)
		var tr := _chain(piv, ax, [v[2], v[3], v[4]])
		var tip: Vector3 = (tr[2] as Transform3D) * ((piv[2] as Vector3) + ((piv[2] as Vector3) - (piv[1] as Vector3)) * 0.85)
		var e: float = tip.distance_to(goal) * 1000.0 + 0.02 * (absf(v[0]) + absf(v[1]) + absf(v[2]) + absf(v[3] - 15.0) + absf(v[4] - 12.0))
		if e < best_e:
			best_e = e
			best = v
			out = [piv, ax, q, [v[2], v[3], v[4]], tip.distance_to(goal)]
	print("thumb misses by %.1f mm, %s" % [out[4] * 1000.0, best.map(func(x: float) -> float: return snappedf(x, 0.1))])
	return out


## Wrap a finger round the grip: each joint (and the tip) lands on the circle the finger's centre
## line makes round the bar (GRIP_R + the finger's half thickness), going over the far side and
## under, like a hand really holding it. Returns the three joint angles (degrees).
func _wrap(piv: Array, ax: Array, _ad: Transform3D, _chain: Array, _place: Callable, thumb := false) -> Array:
	var rf := GRIP_R + FINGER_HALF * (1.15 if thumb else 1.0)
	var maxc: Array = THUMB_MAX if thumb else MAX_CURL
	var tipv: Vector3 = (piv[2] as Vector3) + ((piv[2] as Vector3) - (piv[1] as Vector3)) * 0.85
	var pts := [piv[0], piv[1], piv[2], tipv]
	var c := Vector2(g.y, g.z)
	var ang := [0.0, 0.0, 0.0]
	var cur := Vector2((pts[0] as Vector3).y, (pts[0] as Vector3).z)
	var dir_rot := 0.0           # how far everything past joint j has turned so far (about +X)
	var sgn := signf(ax[0].x)    # +X rotation sign that curls toward the palm
	for j in 3:
		var a3: Vector3 = pts[j]
		var b3: Vector3 = pts[j + 1]
		var d := Vector2(b3.y - a3.y, b3.z - a3.z).rotated(dir_rot)   # the segment as it points now
		var L := d.length()
		var q := _circle_hit(cur - c, L, rf, d, sgn)
		var want := q - (cur - c)
		var t := d.angle_to(want)                    # rotation in the (y, z) plane
		var curl_deg := rad_to_deg(t) * sgn
		curl_deg = clampf(curl_deg, -10.0, maxc[j])
		ang[j] = curl_deg
		dir_rot += deg_to_rad(curl_deg) * sgn
		cur = cur + d.rotated(deg_to_rad(curl_deg) * sgn)
	return ang


## The point on the circle (radius r round the origin) a segment of length L from p reaches when
## it swings from its direction d toward the palm (sgn); the nearest point if it can't reach.
func _circle_hit(p: Vector2, L: float, r: float, d: Vector2, sgn: float) -> Vector2:
	var r0 := p.length()
	if r0 > r + L or r0 < absf(r - L):
		return p + (-p).normalized() * L if r0 > r + L else p + d.normalized() * L
	var a := (r0 * r0 + L * L - r * r) / (2.0 * r0)     # along p -> centre from p
	var h := sqrt(maxf(L * L - a * a, 0.0))
	var u := -p / r0
	var perp := Vector2(-u.y, u.x)
	var best := Vector2.ZERO
	var best_t := INF
	for sg: float in [-1.0, 1.0]:
		var q := p + u * a + perp * h * sg
		var t := d.angle_to(q - p) * sgn               # curl needed to reach it
		if t < -0.2:
			t += TAU
		if t < best_t:
			best_t = t
			best = q
	return best


## The three bones of a finger bent by `ang` (degrees) about their rest axes and pivots.
func _chain(piv: Array, ax: Array, ang: Array, pre := Transform3D()) -> Array:
	# proximal first: bone j = R0 * ... * Rj * pre (each Rj about its rest pivot, which rides on
	# the bone before it)
	var out := []
	var t := Transform3D()
	for j in 3:
		t = t * _rot_about(piv[j], ax[j], deg_to_rad(ang[j]))
		out.append(t * pre)
	return out


## A bone's current transform relative to the joint being bent (bones before it in the chain, and
## the hand, are left as they are).
func _rel(T: Dictionary, nm: String, chain: Array, j: int, _base: Transform3D) -> Transform3D:
	if nm in chain and chain.find(nm) >= j:
		return T[nm]
	return T.get(nm, Transform3D())


func _rot_about(p: Vector3, ax: Vector3, ang: float) -> Transform3D:
	var b := Basis(ax.normalized(), ang)
	return Transform3D(b, p - b * p)
