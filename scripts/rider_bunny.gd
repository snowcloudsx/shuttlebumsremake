extends Node3D
## The hidden character (career_shrine.gd): a bunny on your bike instead of your rider, just as the model is,
## with nothing from the Garage on it. "Bunny Furry (Commission)" by Colin.Greenall (CREDITS.md), made into
## assets/bunny/bunny.res by tools/bake_bunny.gd.
##
## It stands in for a RiderSkin's own body (RiderSkin.bunny): every frame it takes that skeleton's pose, so it
## rides, whips, crashes and walks like you do. Its own bones stretch to the rider's joints, so the hands are on
## the bars and the feet on the pedals. The ears and the tail hang on springs.

const MESH := "res://assets/bunny/bunny.res"
const TORSO := ["pelvis", "spine1", "spine2", "chest"]
const LIMBS := ["ua_l", "fa_l", "ua_r", "fa_r", "th_l", "sh_l", "th_r", "sh_r"]
const NEXT := {"ua": "fa", "fa": "hand", "th": "sh", "sh": "foot"}
const CURL := [-0.95, -1.05, -0.6]       # rad: each finger's three joints round the bar
const PALM := Vector3(0.0, -0.012, 0.030)      # the hand over the bar: along the wrist, and off the palm

## [bones, stiffness (1/s2), damping (1/s), how much the air pushes, how much it hangs]
const EAR := [190.0, 6.0, 9.5, 0.35]
const TAIL := [420.0, 8.0, 8.0, 0.2]
const STEP := 1.0 / 120.0
const JOLT := 60.0                       # m/s2: the hardest knock the springs feel (a landing's 100 or more)

var of: Node3D                           # the RiderSkin it stands in for
var skeleton := Skeleton3D.new()
var _i := {}                             # bone name -> index
var _rest: Array[Transform3D] = []       # each bone's own place in the model
var _len := {}                           # limb -> its length in the model
var _hips := Vector3.ZERO                # the middle of the hips, in the model
var _torso := 1.0                        # the rider's back over the model's
var _chains: Array = []                  # the springs: {bones, p, v, len, k}
var _at := Vector3.INF                   # the head last frame, in the world
var _v := Vector3.ZERO
var _left := 0.0


func _init(skin: Node3D) -> void:
	of = skin
	name = "Bunny"
	process_priority = 1000                # (after whoever poses the rider this frame)
	var am := load(MESH) as ArrayMesh
	var names: PackedStringArray = am.get_meta("names")
	var parents: PackedInt32Array = am.get_meta("parents")
	_rest.assign(am.get_meta("rests"))
	var bind := Skin.new()
	for i in names.size():
		_i[names[i]] = i
		skeleton.add_bone(names[i])
		if parents[i] >= 0:
			skeleton.set_bone_parent(i, parents[i])
		skeleton.set_bone_rest(i, _rest[parents[i]].affine_inverse() * _rest[i] if parents[i] >= 0 else _rest[i])
		bind.add_named_bind(names[i], _rest[i].affine_inverse())
	skeleton.reset_bone_poses()
	add_child(skeleton)
	for s in 2:                            # (the head apart: a camera inside it leaves it out, like your helmet)
		var one := ArrayMesh.new()
		one.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, am.surface_get_arrays(s))
		one.surface_set_material(0, am.surface_get_material(s))
		var mi := MeshInstance3D.new()
		mi.name = ["Body", "Head"][s]
		mi.mesh = one
		mi.skin = bind
		if s == 1:
			mi.layers = RiderSkin.POV_HIDDEN_LAYER
		skeleton.add_child(mi)
		mi.skeleton = NodePath("..")
	_hips = (_o("th_l") + _o("th_r")) * 0.5
	_torso = (RiderSkin.NECK_Y - RiderSkin.PEL_Y) / (_o("neck").y - _hips.y)
	for l: String in LIMBS:
		_len[l] = _o(l).distance_to(_o(str(NEXT[l.left(2)]) + l.right(2)))
	for sd: String in ["l", "r"]:
		for f: String in ["index", "middle", "ring", "pinky"]:
			for k in 3:
				_curl("%s%d_%s" % [f, k + 1, sd], Vector3.RIGHT, CURL[k])
		_curl("thumb2_" + sd, Vector3.RIGHT, -0.35)
		_curl("thumb3_" + sd, Vector3.RIGHT, -0.45)
		_chains.append(_chain(["ear1_" + sd, "ear2_" + sd, "ear3_" + sd, "ear4_" + sd], "head", 0.088, EAR))
	_chains.append(_chain(["tail"], "pelvis", 0.13, TAIL))


func _o(bone: String) -> Vector3:
	return _rest[_i[bone]].origin


func _curl(bone: String, axis: Vector3, a: float) -> void:
	var i: int = _i[bone]
	skeleton.set_bone_pose_rotation(i, (skeleton.get_bone_rest(i).basis * Basis(axis, a)).get_rotation_quaternion())


func _chain(bones: Array, root: String, tip: float, how: Array) -> Dictionary:
	var c := {"i": [], "root": _i[root], "len": [], "p": PackedVector3Array(), "v": PackedVector3Array(), "how": how}
	for k in bones.size():
		c["i"].append(_i[bones[k]])
		c["len"].append(_o(bones[k]).distance_to(_o(bones[k + 1])) if k + 1 < bones.size() else tip)
		c["p"].append(Vector3.ZERO)
		c["v"].append(Vector3.ZERO)
	return c


func _exit_tree() -> void:
	_own_hands(true)


## The hands the story puts on your rider (career_hands.gd): it has its own.
func _own_hands(shown: bool) -> void:
	if of == null or of.skeleton == null:
		return
	for n: String in ["HandL", "HandR"]:
		var h := (of.skeleton as Skeleton3D).get_node_or_null(n) as Node3D
		if h and h.visible != shown:
			h.visible = shown


func _process(dt: float) -> void:
	if of == null or not is_visible_in_tree():
		_at = Vector3.INF
		return
	_own_hands(false)
	follow()
	_swing(dt)


# ------------------------------------------------------------------ the rider's pose, on its bones

func follow() -> void:
	var sk: Skeleton3D = of.skeleton
	var g := func(b: int) -> Transform3D: return sk.get_bone_global_pose(b)
	var pel: Transform3D = g.call(RiderSkin.B.PELVIS)
	var chest: Transform3D = g.call(RiderSkin.B.CHEST)
	var head: Transform3D = g.call(RiderSkin.B.HEAD)
	var qp := pel.basis.get_rotation_quaternion()
	var qc := chest.basis.get_rotation_quaternion()
	var neck := chest * Vector3(0, RiderSkin.NECK_Y - RiderSkin.CHEST_Y, 0)
	# up the back from the hips, a little more turned at each bone; what's left over at the neck is shared out
	var at: Array[Vector3] = []
	var turn: Array[Basis] = []
	var p := pel.origin
	var from := _hips
	for k in TORSO.size():
		var b := Basis(qp.slerp(qc, k / 3.0))
		p += (turn[k - 1] if k > 0 else b) * ((_o(TORSO[k]) - from) * _torso)
		from = _o(TORSO[k])
		at.append(p)
		turn.append(b)
	var miss := neck - (p + turn[3] * ((_o("neck") - from) * _torso))
	var tall := _o("neck").y - _hips.y
	for k in TORSO.size():
		_put(TORSO[k], turn[k], at[k] + miss * clampf((_o(TORSO[k]).y - _hips.y) / tall, 0.0, 1.0), Vector3(1.0, _torso, 1.0))
	var qh := head.basis.get_rotation_quaternion()
	var nb := Basis(qc.slerp(qh, 0.5))
	_put("neck", nb, neck)
	_put("head", Basis(qh), neck + nb * (_o("head") - _o("neck")))
	var ch := Transform3D(turn[3], at[3] + miss * clampf((_o("chest").y - _hips.y) / tall, 0.0, 1.0))
	for s in 2:
		var sd := "l" if s == 0 else "r"
		var o := 3 * s
		var ua: Transform3D = g.call(RiderSkin.B.UA_L + o)
		var fa: Transform3D = g.call(RiderSkin.B.FA_L + o)
		var ha: Transform3D = g.call(RiderSkin.B.HAND_L + o)
		var th: Transform3D = g.call(RiderSkin.B.TH_L + o)
		var sh: Transform3D = g.call(RiderSkin.B.SH_L + o)
		var ft: Transform3D = g.call(RiderSkin.B.FOOT_L + o)
		var hand := ha * PALM
		_limb("ua_" + sd, ua.basis, ua.origin, fa.origin)
		# (half of the hand's turn is in the forearm, as in the model)
		var fb := _aim(fa.basis.get_rotation_quaternion().slerp(ha.basis.get_rotation_quaternion(), 0.5), hand - fa.origin)
		_put("fa_" + sd, fb, fa.origin, Vector3(1.0, fa.origin.distance_to(hand) / float(_len["fa_" + sd]), 1.0))
		_put("hand_" + sd, ha.basis, hand)
		_limb("th_" + sd, th.basis, th.origin, sh.origin)
		_limb("sh_" + sd, sh.basis, sh.origin, ft.origin)
		_put("foot_" + sd, ft.basis, ft.origin)
		# the shoulder blade: from the back out to where the arm starts
		var from_s := ch * ((_o("scap_" + sd) - _o("chest")) * Vector3(1.0, _torso, 1.0))
		var was := (_o("ua_" + sd) - _o("scap_" + sd))
		var to := ch.basis.inverse() * (ua.origin - from_s)
		var b2 := ch.basis * Basis(Quaternion(was.normalized(), to.normalized())) * _rest[_i["scap_" + sd]].basis
		_put("scap_" + sd, b2, from_s, Vector3(1.0, to.length() / was.length(), 1.0))


func _limb(bone: String, b: Basis, a: Vector3, z: Vector3) -> void:
	_put(bone, _aim(b.get_rotation_quaternion(), z - a), a, Vector3(1.0, a.distance_to(z) / float(_len[bone]), 1.0))


## That way round, but with its y exactly along `to`.
static func _aim(q: Quaternion, to: Vector3) -> Basis:
	if to.length_squared() < 1e-8:
		return Basis(q)
	return Basis(Quaternion(q * Vector3.UP, to.normalized()) * q)


func _put(bone: String, b: Basis, o: Vector3, s := Vector3.ONE) -> void:
	var i: int = _i[bone]
	skeleton.set_bone_pose_position(i, o)
	skeleton.set_bone_pose_rotation(i, b.get_rotation_quaternion())
	skeleton.set_bone_pose_scale(i, s)


# ------------------------------------------------------------------ the ears and the tail

## Each joint is a small weight on the one before it: pulled back to where it grows, dragged by the air, thrown
## by every landing. In the world, in steps of 1/120 s, so it's the same at any frame rate.
func _swing(dt: float) -> void:
	var xf := skeleton.global_transform
	var head := xf * skeleton.get_bone_global_pose(_i["head"]).origin
	if dt <= 0.0 and _at != Vector3.INF:
		_show(xf)                          # (paused, or a replay held still)
		return
	if _at == Vector3.INF or head.distance_to(_at) > 4.0:
		_at = head                         # (just here, or put somewhere else: at rest)
		_v = Vector3.ZERO
		_left = 0.0
		for c: Dictionary in _chains:
			for k in (c["i"] as Array).size():
				c["p"][k] = Vector3.ZERO
				c["v"][k] = Vector3.ZERO
		_show(xf)
		return
	# frames and physics ticks don't line up: smoothed, or every frame's a knock
	var v := _v.lerp((head - _at) / dt, 1.0 - exp(-dt * 22.0))
	var acc := ((v - _v) / dt).limit_length(JOLT)
	_at = head
	_v = v
	_left = minf(_left + dt, 0.1)
	while _left >= STEP:
		_left -= STEP
		for c: Dictionary in _chains:
			var how: Array = c["how"]
			var up := Vector3.ZERO
			for k in (c["i"] as Array).size():
				# p: how far this joint's end is off from where it grows, over its length (carried on to the next)
				var soft := 1.0 + 0.35 * k
				var a: Vector3 = -(c["p"][k] as Vector3) * float(how[0]) / soft - (c["v"][k] as Vector3) * float(how[1])
				a += (-acc * 1.7 - v.limit_length(16.0) * float(how[2]) + Vector3.DOWN * 9.8 * float(how[3])) * soft + up * 40.0
				c["v"][k] = (c["v"][k] as Vector3) + a * STEP
				c["p"][k] = ((c["p"][k] as Vector3) + (c["v"][k] as Vector3) * STEP).limit_length(0.85)
				up = c["p"][k]
	_show(xf)


## The way each joint of it grows, in the world.
func _grown(c: Dictionary, xf: Transform3D) -> Array:
	var root: int = c["root"]
	var b := (xf.basis * skeleton.get_bone_global_pose(root).basis).orthonormalized() * _rest[root].basis.inverse()
	var out := []
	for i: int in c["i"]:
		out.append(b * _rest[i].basis)
	return out


func _show(xf: Transform3D) -> void:
	for c: Dictionary in _chains:
		var grown := _grown(c, xf)
		var root: int = c["root"]
		var over := (xf.basis * skeleton.get_bone_global_pose(root).basis).orthonormalized()
		for k in (c["i"] as Array).size():
			var g: Basis = grown[k]
			var want := g.y.normalized() + (c["p"][k] as Vector3)
			var b := _aim(g.get_rotation_quaternion(), want) if want.length_squared() > 1e-4 else g
			skeleton.set_bone_pose_rotation(c["i"][k], (over.inverse() * b).get_rotation_quaternion())
			over = b.orthonormalized()
