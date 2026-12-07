class_name RiderSkin
extends Node3D
## The rider as one continuous skinned character (Skeleton3D + a single skinned mesh):
## baggy white tee with short sleeves, loose black trousers, black shoes and gloves, bare
## forearms, face with nose/ears/chin, white half-shell helmet with black stripe, visor and
## goggles. Bones are driven from the Rider's segment endpoints (rider.seg) every frame, or
## from the crash ragdoll's rigid bodies, so the body bends at the joints instead of being
## separate pieces.
##
## Rest pose (skeleton space = rider space, -Z forward, +Y up): standing, arms and legs straight
## down. Pelvis (0, 1.0, 0), neck (0, 1.5, 0), shoulders (+-0.19, 1.44, 0), hips (+-0.1, 1.0, 0).

enum B { SPINE, HEAD, UA_L, FA_L, HAND_L, UA_R, FA_R, HAND_R, TH_L, SH_L, FOOT_L, TH_R, SH_R, FOOT_R }
const NAMES := ["spine", "head", "ua_l", "fa_l", "hand_l", "ua_r", "fa_r", "hand_r",
	"th_l", "sh_l", "foot_l", "th_r", "sh_r", "foot_r"]

const PEL_Y := 1.0
const NECK_Y := 1.5
const SH_Y := 1.44
const SH_X := 0.19
const ELB_Y := SH_Y - 0.30
const WR_Y := ELB_Y - 0.30
const HIP_X := 0.10
const KNEE_Y := PEL_Y - 0.44
const ANK_Y := KNEE_Y - 0.45
const HEAD_TILT := 58.0      # deg the head is pitched back from the torso line (looks ahead)

# limb rest bases: arms bend about +X (elbow), legs about -X (knee); see _limb_basis
const ARM_REST := Basis(Vector3(1, 0, 0), Vector3(0, -1, 0), Vector3(0, 0, -1))
const LEG_REST := Basis(Vector3(-1, 0, 0), Vector3(0, -1, 0), Vector3(0, 0, 1))

const SHIRT := Color(0.94, 0.94, 0.93)
const PANTS := Color(0.07, 0.07, 0.08)
const SKIN := Color(0.86, 0.66, 0.52)
const GLOVE := Color(0.06, 0.06, 0.06)
const HELMET := Color(0.95, 0.95, 0.96)
const STRIPE := Color(0.04, 0.04, 0.05)
const LENS := Color(0.03, 0.03, 0.04)
const SOLE := Color(0.25, 0.25, 0.26)
const HAIR := Color(0.16, 0.11, 0.08)

static var _mesh: ArrayMesh
static var _mats := {}

var skeleton: Skeleton3D
var mesh_instance: MeshInstance3D
var _last_x := {}            # limb name -> last good bend axis
var _bodies := {}            # ragdoll mode: name -> RigidBody3D
var _half := {}              # ragdoll mode: name -> half segment length


func _init() -> void:
	skeleton = Skeleton3D.new()
	skeleton.name = "Skeleton"
	add_child(skeleton)
	var skin := Skin.new()
	var rests := rest_poses()
	for i in NAMES.size():
		skeleton.add_bone(NAMES[i])
		skeleton.set_bone_rest(i, rests[i])
		skin.add_named_bind(NAMES[i], rests[i].affine_inverse())
	skeleton.reset_bone_poses()
	mesh_instance = MeshInstance3D.new()
	mesh_instance.name = "Body"
	mesh_instance.mesh = build_mesh()
	mesh_instance.skin = skin
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	skeleton.add_child(mesh_instance)
	mesh_instance.skeleton = NodePath("..")


static func rest_poses() -> Array[Transform3D]:
	var r: Array[Transform3D] = []
	r.resize(NAMES.size())
	r[B.SPINE] = Transform3D(Basis(), Vector3(0, PEL_Y, 0))
	r[B.HEAD] = Transform3D(Basis(), Vector3(0, NECK_Y, 0))
	for s: float in [-1.0, 1.0]:
		var o := 0 if s < 0.0 else 3
		r[B.UA_L + o] = Transform3D(ARM_REST, Vector3(SH_X * s, SH_Y, 0))
		r[B.FA_L + o] = Transform3D(ARM_REST, Vector3(SH_X * s, ELB_Y, 0))
		r[B.HAND_L + o] = Transform3D(ARM_REST, Vector3(SH_X * s, WR_Y, 0))
		r[B.TH_L + o] = Transform3D(LEG_REST, Vector3(HIP_X * s, PEL_Y, 0))
		r[B.SH_L + o] = Transform3D(LEG_REST, Vector3(HIP_X * s, KNEE_Y, 0))
		r[B.FOOT_L + o] = Transform3D(Basis(), Vector3(HIP_X * s, ANK_Y, 0))
	return r


# ------------------------------------------------------------------ posing

## Pose from the Rider's segments (rider-local space; feet stay level with the bike).
func pose_rider(seg: Dictionary) -> void:
	var ends := func(n: String) -> Array: return [seg[n][0], seg[n][1]]
	_pose(ends, true)


## Ragdoll mode: follow the rigid bodies (each placed at its segment midpoint, +Y along it).
func follow_bodies(bodies: Dictionary, seg: Dictionary) -> void:
	_bodies = bodies
	for n: String in bodies:
		var s: Array = seg[n]
		_half[n] = (s[0] as Vector3).distance_to(s[1]) * 0.5
	call_deferred("_process", 0.0)


func _process(_dt: float) -> void:
	if _bodies.is_empty():
		return
	var inv := global_transform.affine_inverse()
	var ends := func(n: String) -> Array:
		var rb: RigidBody3D = _bodies[n]
		if not is_instance_valid(rb):
			return [Vector3.ZERO, Vector3.UP]
		var t := inv * rb.global_transform
		var h: float = _half[n]
		return [t * Vector3(0, -h, 0), t * Vector3(0, h, 0)]
	_pose(ends, false)


func _pose(ends: Callable, level_feet: bool) -> void:
	var tor: Array = ends.call("torso")
	var pel: Vector3 = tor[0]
	var neck: Vector3 = tor[1]
	var sl: Vector3 = (ends.call("ua_l") as Array)[0]
	var sr: Vector3 = (ends.call("ua_r") as Array)[0]
	var y := (neck - pel).normalized()
	var x := sr - sl
	x = (x - y * x.dot(y)).normalized()
	if x.length_squared() < 0.5:
		x = Vector3.RIGHT
	var spine := Basis(x, y, x.cross(y))
	_set_bone(B.SPINE, spine, pel)
	_set_bone(B.HEAD, spine * Basis(Vector3.RIGHT, deg_to_rad(HEAD_TILT)), neck)
	for s in ["l", "r"]:
		var o := 0 if s == "l" else 3
		var ua: Array = ends.call("ua_" + s)
		var fa: Array = ends.call("fa_" + s)
		var arm_x := _bend_axis("arm_" + s, ua[0], ua[1], fa[1], spine.x)
		_set_bone(B.UA_L + o, _limb_basis(ua[1] - ua[0], arm_x), ua[0])
		var fb := _limb_basis(fa[1] - fa[0], arm_x)
		_set_bone(B.FA_L + o, fb, fa[0])
		_set_bone(B.HAND_L + o, fb, fa[1])
		var th: Array = ends.call("th_" + s)
		var sh: Array = ends.call("sh_" + s)
		var leg_x := _bend_axis("leg_" + s, th[0], th[1], sh[1], -spine.x)
		_set_bone(B.TH_L + o, _limb_basis(th[1] - th[0], leg_x), th[0])
		var sb := _limb_basis(sh[1] - sh[0], leg_x)
		_set_bone(B.SH_L + o, sb, sh[0])
		# feet: level with the bike while riding; rigid with the shin (90 deg ankle) when ragdolled
		_set_bone(B.FOOT_L + o, Basis() if level_feet else sb * LEG_REST.inverse(), sh[1])


## Axis the joint bends about (normal of the limb plane), kept stable when the limb is straight.
func _bend_axis(key: String, a: Vector3, j: Vector3, b: Vector3, fallback: Vector3) -> Vector3:
	var n := (j - a).cross(b - j)
	if n.length_squared() > 1e-5:
		n = n.normalized()
		_last_x[key] = n
		return n
	return _last_x.get(key, fallback)


static func _limb_basis(dir: Vector3, x_hint: Vector3) -> Basis:
	var y := dir.normalized()
	var x := (x_hint - y * x_hint.dot(y))
	if x.length_squared() < 1e-6:
		x = y.cross(Vector3.BACK)
	x = x.normalized()
	return Basis(x, y, x.cross(y))


func _set_bone(i: int, b: Basis, o: Vector3) -> void:
	skeleton.set_bone_pose_position(i, o)
	skeleton.set_bone_pose_rotation(i, b.orthonormalized().get_rotation_quaternion())


# ------------------------------------------------------------------ materials

static func mat(key: String) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	match key:
		"shirt": m.albedo_color = SHIRT; m.roughness = 0.95
		"pants": m.albedo_color = PANTS; m.roughness = 0.9
		"skin": m.albedo_color = SKIN; m.roughness = 0.6
		"glove": m.albedo_color = GLOVE; m.roughness = 0.7
		"helmet": m.albedo_color = HELMET; m.roughness = 0.3; m.metallic_specular = 0.7
		"stripe": m.albedo_color = STRIPE; m.roughness = 0.5
		"lens": m.albedo_color = LENS; m.roughness = 0.06; m.metallic = 0.5
		"sole": m.albedo_color = SOLE; m.roughness = 0.85
		"hair": m.albedo_color = HAIR; m.roughness = 0.9
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mats[key] = m
	return m


# ------------------------------------------------------------------ skin weights

static func _wt(pairs: Array) -> Array:
	# pairs: [[bone, w], ...] -> [PackedInt32Array(4), PackedFloat32Array(4)], normalized
	pairs.sort_custom(func(a: Array, b: Array) -> bool: return a[1] > b[1])
	var bones := PackedInt32Array([0, 0, 0, 0])
	var ws := PackedFloat32Array([0, 0, 0, 0])
	var tot := 0.0
	for k in mini(pairs.size(), 4):
		tot += pairs[k][1]
	for k in mini(pairs.size(), 4):
		bones[k] = pairs[k][0]
		ws[k] = pairs[k][1] / maxf(tot, 1e-6)
	return [bones, ws]


static func _w_torso(p: Vector3) -> Array:
	var t := smoothstep(NECK_Y + 0.02, NECK_Y + 0.09, p.y)
	return _wt([[B.SPINE, 1.0 - t], [B.HEAD, t]])


static func _w_head(_p: Vector3) -> Array:
	return _wt([[B.HEAD, 1.0]])


static func _w_arm(p: Vector3, s: float) -> Array:
	var o := 0 if s < 0.0 else 3
	var t_sh := smoothstep(SH_Y + 0.05, SH_Y - 0.05, p.y)
	var t_el := smoothstep(ELB_Y + 0.05, ELB_Y - 0.05, p.y)
	var t_wr := smoothstep(WR_Y + 0.03, WR_Y - 0.03, p.y)
	return _wt([[B.SPINE, 1.0 - t_sh], [B.UA_L + o, t_sh * (1.0 - t_el)],
		[B.FA_L + o, t_sh * t_el * (1.0 - t_wr)], [B.HAND_L + o, t_sh * t_el * t_wr]])


static func _w_hand(_p: Vector3, s: float) -> Array:
	return _wt([[B.HAND_L + (0 if s < 0.0 else 3), 1.0]])


static func _w_leg(p: Vector3, s: float) -> Array:
	var o := 0 if s < 0.0 else 3
	var t_h := smoothstep(PEL_Y + 0.06, PEL_Y - 0.08, p.y)
	var t_k := smoothstep(KNEE_Y + 0.07, KNEE_Y - 0.07, p.y)
	var t_a := smoothstep(ANK_Y + 0.05, ANK_Y - 0.02, p.y)
	return _wt([[B.SPINE, 1.0 - t_h], [B.TH_L + o, t_h * (1.0 - t_k)],
		[B.SH_L + o, t_h * t_k * (1.0 - t_a)], [B.FOOT_L + o, t_h * t_k * t_a]])


static func _w_foot(_p: Vector3, s: float) -> Array:
	return _wt([[B.FOOT_L + (0 if s < 0.0 else 3), 1.0]])


# ------------------------------------------------------------------ geometry

## Lofted tube along local +Y through rings [y, rx, rz, (cx, cz)], transformed by xf.
## Rings are Catmull-Rom subdivided; folds adds cloth wrinkles. wfn(world_pos) -> weights.
static func _loft(st: SurfaceTool, rings_in: Array, segs: int, wfn: Callable, xf := Transform3D(),
		folds := 0.0, seed_f := 0.0, subdiv := 3, caps := 3) -> void:
	var rings := _smooth_rings(rings_in, subdiv)
	var rows := []
	for r: Array in rings:
		var row := PackedVector3Array()
		for i in segs + 1:
			var a := TAU * i / segs
			var f := 1.0
			if folds > 0.0:
				f += folds * (0.6 * sin(6.0 * a + seed_f + r[0] * 9.0) + 0.4 * sin(13.0 * a - r[0] * 23.0 + seed_f * 2.0))
			row.append(xf * Vector3(r[3] + cos(a) * r[1] * f, r[0], r[4] + sin(a) * r[2] * f))
		rows.append(row)
	for j in rows.size() - 1:
		for i in segs:
			_tri(st, wfn, rows[j][i], rows[j + 1][i], rows[j + 1][i + 1])
			_tri(st, wfn, rows[j][i], rows[j + 1][i + 1], rows[j][i + 1])
	for end in [0, rows.size() - 1]:
		if (end == 0 and not (caps & 1)) or (end != 0 and not (caps & 2)):
			continue
		var row: PackedVector3Array = rows[end]
		var c := Vector3.ZERO
		for k in segs:
			c += row[k]
		c /= segs
		for i in segs:
			if end == 0:
				_tri(st, wfn, c, row[i], row[i + 1])
			else:
				_tri(st, wfn, c, row[i + 1], row[i])


static func _smooth_rings(rings: Array, subdiv: int) -> Array:
	var full := []
	for r: Array in rings:
		var q := r.duplicate()
		while q.size() < 5:
			q.append(0.0)
		full.append(q)
	if subdiv <= 1 or full.size() < 3:
		return full
	var out := []
	for k in full.size() - 1:
		var p0: Array = full[maxi(k - 1, 0)]
		var p1: Array = full[k]
		var p2: Array = full[k + 1]
		var p3: Array = full[mini(k + 2, full.size() - 1)]
		for d in subdiv:
			var t := float(d) / subdiv
			var row := []
			for c in 5:
				var v: float = 0.5 * ((2.0 * p1[c]) + (-p0[c] + p2[c]) * t + (2.0 * p0[c] - 5.0 * p1[c] + 4.0 * p2[c] - p3[c]) * t * t + (-p0[c] + 3.0 * p1[c] - 3.0 * p2[c] + p3[c]) * t * t * t)
				row.append(v)
			row[0] = lerpf(float(p1[0]), float(p2[0]), t)
			out.append(row)
	out.append(full[full.size() - 1])
	return out


## Ellipsoid (optionally clipped below y_min, a fraction of ry in -1..1).
static func _ellipsoid(st: SurfaceTool, c: Vector3, r: Vector3, wfn: Callable, segs := 18, rings := 10,
		y_min := -1.0, xf := Transform3D()) -> void:
	var rr := []
	var a0 := asin(clampf(y_min, -1.0, 1.0))
	for k in rings + 1:
		var t := lerpf(a0, PI * 0.5, float(k) / rings)
		var s := cos(t)
		rr.append([c.y + sin(t) * r.y, maxf(r.x * s, 0.0004), maxf(r.z * s, 0.0004), c.x, c.z])
	_loft(st, rr, segs, wfn, xf, 0.0, 0.0, 1, 1 if y_min > -0.99 else 0)


static func _tri(st: SurfaceTool, wfn: Callable, a: Vector3, b: Vector3, c: Vector3) -> void:
	for p: Vector3 in [a, b, c]:
		var w: Array = wfn.call(p)
		st.set_bones(w[0])
		st.set_weights(w[1])
		st.add_vertex(p)


static func _begin() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.set_skin_weight_count(SurfaceTool.SKIN_4_WEIGHTS)
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


static func _commit(am: ArrayMesh, st: SurfaceTool, key: String) -> void:
	st.index()
	st.generate_normals()
	st.commit(am)
	am.surface_set_material(am.get_surface_count() - 1, mat(key))


static func build_mesh() -> ArrayMesh:
	if _mesh:
		return _mesh
	var am := ArrayMesh.new()
	var w_torso := func(p: Vector3) -> Array: return _w_torso(p)
	var w_head := func(p: Vector3) -> Array: return _w_head(p)

	# ---------------- shirt: one baggy tee, body + both short sleeves
	var st := _begin()
	_loft(st, [
		[PEL_Y - 0.15, 0.215, 0.160, 0.0, 0.010],
		[PEL_Y - 0.09, 0.210, 0.155],
		[PEL_Y + 0.05, 0.195, 0.140],
		[PEL_Y + 0.20, 0.192, 0.138, 0.0, -0.006],
		[PEL_Y + 0.33, 0.205, 0.142, 0.0, -0.012],
		[SH_Y - 0.03, 0.215, 0.130],
		[SH_Y + 0.035, 0.185, 0.112],
		[NECK_Y + 0.005, 0.095, 0.075],
		[NECK_Y + 0.02, 0.062, 0.056],
	], 26, w_torso, Transform3D(), 0.045, 1.3)
	for s: float in [-1.0, 1.0]:
		var ws := func(p: Vector3) -> Array: return _w_arm(p, s)
		# sleeve hangs from the shoulder, roughly along the upper arm
		_loft(st, [
			[SH_Y + 0.025, 0.050, 0.055, SH_X * s - 0.01 * s, 0.0],
			[SH_Y + 0.005, 0.082, 0.085, SH_X * s + 0.004 * s, 0.0],
			[SH_Y - 0.08, 0.090, 0.088, SH_X * s + 0.012 * s, 0.0],
			[SH_Y - 0.17, 0.086, 0.083, SH_X * s + 0.010 * s, 0.0],
		], 20, ws, Transform3D(), 0.06, 0.7 + s, 3, 1)
	_commit(am, st, "shirt")

	# ---------------- skin: neck, arms, face
	st = _begin()
	_loft(st, [[SH_Y - 0.02, 0.058, 0.054, 0.0, 0.006], [NECK_Y, 0.050, 0.048, 0.0, 0.004],
		[NECK_Y + 0.10, 0.047, 0.046, 0.0, 0.010]], 16, w_torso)
	for s: float in [-1.0, 1.0]:
		var wa := func(p: Vector3) -> Array: return _w_arm(p, s)
		var cx := SH_X * s
		_loft(st, [
			[SH_Y - 0.005, 0.040, 0.040, cx * 0.92], [SH_Y - 0.04, 0.050, 0.048, cx],
			[SH_Y - 0.14, 0.046, 0.044, cx], [ELB_Y + 0.03, 0.039, 0.038, cx],
			[ELB_Y - 0.03, 0.040, 0.038, cx], [ELB_Y - 0.10, 0.042, 0.037, cx],
			[WR_Y + 0.08, 0.033, 0.028, cx], [WR_Y + 0.03, 0.030, 0.025, cx],
		], 16, wa)
	# face (head bone): skull, jaw/chin, nose, ears
	var hc := Vector3(0, NECK_Y + 0.185, -0.005)
	_ellipsoid(st, hc, Vector3(0.082, 0.102, 0.094), w_head, 20, 12)
	_ellipsoid(st, hc + Vector3(0, -0.055, -0.035), Vector3(0.062, 0.05, 0.06), w_head, 16, 8)
	_ellipsoid(st, hc + Vector3(0, -0.015, -0.093), Vector3(0.014, 0.024, 0.018), w_head, 10, 6)
	for s: float in [-1.0, 1.0]:
		_ellipsoid(st, hc + Vector3(0.081 * s, -0.01, 0.008), Vector3(0.012, 0.026, 0.018), w_head, 10, 6)
	_commit(am, st, "skin")

	# ---------------- hair peeking out at the nape
	st = _begin()
	_ellipsoid(st, hc + Vector3(0, -0.02, 0.03), Vector3(0.083, 0.07, 0.08), w_head, 16, 8, -0.2)
	_commit(am, st, "hair")

	# ---------------- trousers: seat + two loose legs
	st = _begin()
	_loft(st, [[PEL_Y - 0.08, 0.168, 0.118], [PEL_Y, 0.176, 0.122], [PEL_Y + 0.10, 0.168, 0.116]], 22, w_torso)
	for s: float in [-1.0, 1.0]:
		var wl := func(p: Vector3) -> Array: return _w_leg(p, s)
		var cx := HIP_X * s * 0.95
		_loft(st, [
			[PEL_Y + 0.05, 0.096, 0.098, cx], [PEL_Y - 0.06, 0.100, 0.100, cx],
			[PEL_Y - 0.22, 0.090, 0.090, cx], [KNEE_Y + 0.04, 0.076, 0.078, cx],
			[KNEE_Y - 0.05, 0.075, 0.077, cx], [KNEE_Y - 0.20, 0.069, 0.070, cx],
			[ANK_Y + 0.10, 0.066, 0.068, cx], [ANK_Y + 0.02, 0.072, 0.075, cx],
			[ANK_Y - 0.02, 0.074, 0.078, cx],
		], 20, wl, Transform3D(), 0.045, 2.1 + s)
	_commit(am, st, "pants")

	# ---------------- shoes (black) + soles; gloves
	st = _begin()
	var st_sole := _begin()
	for s: float in [-1.0, 1.0]:
		var wf := func(p: Vector3) -> Array: return _w_foot(p, s)
		# loft runs heel -> toe along -Z; local z of a ring maps to world +Y
		var xf := Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(HIP_X * s, ANK_Y, 0.0))
		_loft(st, [
			[-0.095, 0.030, 0.026, 0.0, -0.030], [-0.08, 0.046, 0.050, 0.0, -0.012],
			[-0.01, 0.052, 0.058, 0.0, -0.006], [0.07, 0.052, 0.042, 0.0, -0.024],
			[0.14, 0.048, 0.030, 0.0, -0.034], [0.185, 0.030, 0.018, 0.0, -0.043],
		], 18, wf, xf)
		_loft(st_sole, [
			[-0.10, 0.040, 0.008, 0.0, -0.057], [-0.08, 0.050, 0.010, 0.0, -0.058],
			[0.14, 0.052, 0.010, 0.0, -0.058], [0.195, 0.034, 0.008, 0.0, -0.053],
		], 16, wf, xf)
		var wh := func(p: Vector3) -> Array: return _w_hand(p, s)
		var wa := func(p: Vector3) -> Array: return _w_arm(p, s)
		var cx := SH_X * s
		# glove cuff over the wrist, then a closed fist around the bar (hand bone origin = grip)
		_loft(st, [[WR_Y + 0.07, 0.033, 0.029, cx], [WR_Y + 0.035, 0.036, 0.032, cx], [WR_Y + 0.005, 0.037, 0.033, cx]], 14, wa)
		_ellipsoid(st, Vector3(cx, WR_Y - 0.01, 0.0), Vector3(0.040, 0.050, 0.044), wh, 14, 8)
		# knuckles / wrapped fingers on the front of the fist, thumb on the inside
		_ellipsoid(st, Vector3(cx + 0.004 * s, WR_Y - 0.035, -0.03), Vector3(0.042, 0.03, 0.03), wh, 14, 6)
		_ellipsoid(st, Vector3(cx - 0.03 * s, WR_Y - 0.02, -0.02), Vector3(0.016, 0.03, 0.017), wh, 10, 6)
	_commit(am, st, "glove")
	_commit(am, st_sole, "sole")

	# ---------------- helmet: shell, black centre stripe, visor; goggles
	var r := 0.12
	var hh := Vector3(0, NECK_Y + 0.19, 0.008)
	st = _begin()
	_ellipsoid(st, hh, Vector3(r * 1.10, r * 1.06, r * 1.22), w_head, 24, 12, -0.2)
	# visor: short brim on the front rim, tipped up a little
	var vis := []
	for k in 11:
		var a := lerpf(-1.0, 1.0, k / 10.0)
		vis.append(hh + Vector3(sin(a * 0.75) * r * 1.0, r * 0.40 - absf(a) * 0.015, -cos(a * 0.75) * r * 1.16))
	for k in vis.size() - 1:
		var a: Vector3 = vis[k]
		var b: Vector3 = vis[k + 1]
		var ao := a + Vector3((a.x - hh.x) * 0.08, 0.012, -0.045)
		var bo := b + Vector3((b.x - hh.x) * 0.08, 0.012, -0.045)
		_tri(st, w_head, a, b, bo)
		_tri(st, w_head, a, bo, ao)
	_commit(am, st, "helmet")
	st = _begin()
	var strip := []
	for k in 15:
		var t := lerpf(0.45, PI + 0.1, k / 14.0)
		strip.append(hh + Vector3(0, sin(t) * r * 1.075, -cos(t) * r * 1.245))
	for k in strip.size() - 1:
		var pa: Vector3 = strip[k]
		var pb: Vector3 = strip[k + 1]
		var oa := (pa - hh).normalized() * 0.004
		var ob := (pb - hh).normalized() * 0.004
		var w := r * 0.16
		_tri(st, w_head, pa + oa + Vector3(-w, 0, 0), pa + oa + Vector3(w, 0, 0), pb + ob + Vector3(w, 0, 0))
		_tri(st, w_head, pa + oa + Vector3(-w, 0, 0), pb + ob + Vector3(w, 0, 0), pb + ob + Vector3(-w, 0, 0))
	# goggle strap round the helmet
	_loft(st, [[hh.y + r * 0.02, r * 1.115, r * 1.235, 0.0, hh.z], [hh.y + r * 0.24, r * 1.115, r * 1.235, 0.0, hh.z]], 28, w_head, Transform3D(), 0.0, 0.0, 1, 0)
	# goggle frame across the eyes, just under the helmet rim, and its strap round the head
	var ey := hc.y - 0.002
	_ellipsoid(st, Vector3(0, ey, hc.z - 0.066), Vector3(0.09, 0.04, 0.045), w_head, 20, 6)
	_loft(st, [[ey - 0.012, 0.089, 0.1, 0.0, hc.z + 0.004], [ey + 0.012, 0.089, 0.1, 0.0, hc.z + 0.004]], 24, w_head, Transform3D(), 0.0, 0.0, 1, 0)
	_commit(am, st, "stripe")
	st = _begin()
	_ellipsoid(st, Vector3(0, ey, hc.z - 0.08), Vector3(0.078, 0.034, 0.037), w_head, 20, 6)
	_commit(am, st, "lens")
	_mesh = am
	return am
