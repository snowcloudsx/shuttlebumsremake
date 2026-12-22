class_name CareerHands
extends RefCounted
## Real hands for somebody on foot in career mode: each hand is put where what it holds is, the wrist
## turned to it, the fingers in the right shape (assets/rider/rider_hand_l/r.res: tools/bake_rider_hands.gd
## -- --poses). The riding body has one shape, a fist round a handlebar; it's folded away here.
##
## Hand space: the origin at the wrist, -y toward the fingers, +z out of the palm, +x the thumb's side
## of a left hand (the right one is its mirror). What a hand does is [Transform3D of that space (or
## null: hanging), shape, key, seconds]: when the key changes, the hand moves over in that time.

const SHAPES := ["grip", "relax", "flat", "pinch", "phone", "point", "big"]
## Where each shape touches what it holds (left hand): the bar's middle, the flat palm, the fingertips.
const TOUCH := {"grip": Vector3(0, -0.065, 0), "relax": Vector3(0, -0.075, 0.012), "flat": Vector3(0, -0.075, -0.014),
	"pinch": Vector3(0.026, -0.062, 0.034), "phone": Vector3(0, -0.060, 0.010), "point": Vector3(0.0265, -0.121, -0.012),
	"big": Vector3(0, -0.055, 0.018)}
## A phone in a hand: its back on the palm, long side along x, the screen out (+z).
const PHONE := Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, 0.92106, 0.38942), Vector3(0, -0.38942, 0.92106)), Vector3(0, -0.060, 0.010))

static var _none: ShaderMaterial

var skin: RiderSkin
var bare := false                  # no gloves (Evan, Lucas)
var gap := [0.0, 0.0]              # m each hand is short of what it's on (tests)
var bend := [0.0, 0.0]             # degrees the wrist's bent (tests)

var _mesh: Array[MeshInstance3D] = []
var _folded: Mesh
var _now: Array = [null, null]     # Transform3D as drawn
var _from: Array = [null, null]
var _key := ["", ""]
var _k := [1.0, 1.0]
var _w := []                       # weight of each shape, left and right
var _twist := [0.0, 0.0]


func _init(s: RiderSkin, no_gloves: bool) -> void:
	skin = s
	bare = no_gloves
	if bare and int(s.own_style.get("top_style", 0)) in [1, 3]:
		s.mesh_instance.mesh = _sleeved(s.mesh_instance.mesh)
	for i in 2:
		var mi := MeshInstance3D.new()
		mi.name = "Hand" + ["L", "R"][i]
		mi.mesh = load("res://assets/rider/rider_hand_%s.res" % ["l", "r"][i])
		mi.skin = skin.mesh_instance.skin
		skin.skeleton.add_child(mi)
		mi.skeleton = NodePath("..")
		_mesh.append(mi)
		var w := PackedFloat32Array()
		w.resize(SHAPES.size())
		w[1] = 1.0
		_w.append(w)
	_dress()


## The body without the bare arms inside its long sleeves (a bent elbow came through the cloth).
static func _sleeved(full: Mesh) -> Mesh:
	if full.has_meta("sleeved"):
		return full.get_meta("sleeved")
	var arms := [RiderSkin.B.UA_L, RiderSkin.B.FA_L, RiderSkin.B.UA_R, RiderSkin.B.FA_R]
	var out := ArrayMesh.new()
	for si in full.get_surface_count():
		var arr := full.surface_get_arrays(si)
		if full.surface_get_material(si) == RiderSkin.mat("skin"):
			var n := (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
			var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
			var ws: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
			var per := ws.size() / maxi(n, 1)
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(n))
			var keep := PackedInt32Array()
			for t in range(0, idx.size() - 2, 3):
				var on := 0
				for c in 3:
					var w := 0.0
					for k in per:
						if bones[idx[t + c] * per + k] in arms:
							w += ws[idx[t + c] * per + k]
					on += 1 if w > 0.6 else 0
				if on < 3:
					keep.append_array([idx[t], idx[t + 1], idx[t + 2]])
			if not keep.is_empty():
				arr[Mesh.ARRAY_INDEX] = keep
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, full.surface_get_format(si) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)
		out.surface_set_material(si, full.surface_get_material(si))
	full.set_meta("sleeved", out)
	return out


## The body's own fists off, these ones in the same material (again if the body was remade).
func _dress() -> void:
	var m := skin.mesh_instance.mesh
	if m == null:
		return
	var full: Mesh = (m.get_meta("full") as WeakRef).get_ref() if m.has_meta("full") else m
	if full == null or full == _folded:
		return
	_folded = full
	if _none == null:
		_none = ShaderMaterial.new()
		_none.shader = Shader.new()
		_none.shader.code = "shader_type spatial;\nrender_mode unshaded, shadows_disabled;\nvoid vertex() { VERTEX = vec3(0.0); }\nvoid fragment() { discard; }\n"
	var glove: Material = skin.own_mats.get("glove", RiderSkin.mat("glove"))
	var hand: Material = skin.own_mats.get("skin", RiderSkin.mat("skin")) if bare else glove
	for i in full.get_surface_count():
		if full.surface_get_material(i) == RiderSkin.mat("glove"):
			skin.mesh_instance.set_surface_override_material(i, _none)
	for mi in _mesh:
		mi.material_override = hand


## The hand space that puts `shape` on point p: fingers toward `dir`, the palm facing `palm`.
static func hold(i: int, shape: String, p: Vector3, dir: Vector3, palm: Vector3) -> Transform3D:
	var y := -dir.normalized()
	var z := (palm - y * palm.dot(y)).normalized()
	var b := Basis(y.cross(z), y, z)
	if shape == "flat":                       # (the hand's modelled bent back a little from the wrist)
		b = b * Basis(Vector3.RIGHT, -0.262)
	var c: Vector3 = TOUCH[shape]
	if i == 1:
		c.x = -c.x
	return Transform3D(b, p - b * c)


## Round a bar through p along `axis`, the arm coming in along `dir`.
static func on_bar(i: int, shape: String, p: Vector3, axis: Vector3, dir: Vector3, palm: Vector3) -> Transform3D:
	var a := axis.normalized()
	var d := (dir - a * dir.dot(a)).normalized()
	var n := a.cross(d)
	return hold(i, shape, p, d, n if n.dot(palm) > 0.0 else -n)


## Where what a hand's holding is.
static func touch(i: int, shape: String, h: Transform3D) -> Vector3:
	var c: Vector3 = TOUCH[shape]
	return h * (Vector3(-c.x, c.y, c.z) if i == 1 else c)


## The arm to what hand i is doing. `want` as above; a null hand hangs with its wrist at `rest`.
## Returns [elbow, wrist] in the body's space; call finish() once the body's posed.
func arm(i: int, shoulder: Vector3, pole: Vector3, want: Array, rest: Vector3, dt: float) -> Array:
	var side := -1.0 if i == 0 else 1.0
	var h: Transform3D
	if want[0] == null:
		var a := U.ik(shoulder, rest, Rider.L_UA, Rider.L_FA, pole)
		h = hold(i, "relax", rest, (a[1] as Vector3) - (a[0] as Vector3), Vector3(-side, 0, 0.35))
		h.origin = rest
	else:
		h = want[0]
	if _now[i] == null:
		_k[i] = 1.0
		_key[i] = want[2]
	elif _key[i] != want[2]:
		_key[i] = want[2]
		_from[i] = _now[i]
		_k[i] = 0.0
	if _k[i] < 1.0:
		_k[i] = minf(_k[i] + dt / maxf(float(want[3]), 0.01), 1.0)
		var f: Transform3D = _from[i]
		var u := smoothstep(0.0, 1.0, float(_k[i]))
		var far := f.origin.distance_to(h.origin)
		var turn := f.basis.get_rotation_quaternion().slerp(h.basis.get_rotation_quaternion(), u)
		h = Transform3D(Basis(turn), f.origin.lerp(h.origin, u) + Vector3(0, 0.10, 0.03) * far * sin(u * PI))   # (hands move in arcs)
	_now[i] = h
	var id := SHAPES.find(want[1])
	var w: PackedFloat32Array = _w[i]
	var e := 1.0 - exp(-14.0 * dt)
	for k in w.size():
		w[k] = lerpf(w[k], 1.0 if k == id else 0.0, e)
		if k > 0:
			_mesh[i].set_blend_shape_value(k - 1, w[k])
	_w[i] = w
	var out := U.ik(shoulder, h.origin, Rider.L_UA, Rider.L_FA, pole)
	gap[i] = (out[1] as Vector3).distance_to(h.origin)
	return out


## Has the hand arrived at `key`?
func there(i: int, key: String) -> bool:
	return _key[i] == key and _k[i] >= 1.0


## Where the hand really is, after the arm's length had its say.
func hand(i: int) -> Transform3D:
	return _now[i] if _now[i] != null else Transform3D()


## After skin.pose_rider(): the wrists, and the forearms turned half the way with them.
func finish(i: int, a: Array) -> void:
	_dress()
	var h: Transform3D = _now[i]
	h.origin = a[1]
	_now[i] = h
	var o := 3 * i
	var b := h.basis * RiderSkin.ARM_REST
	var fb := Basis(skin.skeleton.get_bone_pose_rotation(RiderSkin.B.FA_L + o))
	bend[i] = rad_to_deg(fb.y.angle_to(b.y))
	var q := (fb.inverse() * b).get_rotation_quaternion()
	var t := wrapf(2.0 * atan2(q.y, q.w), -PI, PI)
	if absf(t - _twist[i]) > PI:                 # keep going round the way it was going
		t += TAU * signf(_twist[i] - t)
	_twist[i] = clampf(t, -PI * 1.2, PI * 1.2)
	skin._set_bone(RiderSkin.B.FA_L + o, fb * Basis(Vector3.UP, _twist[i] * 0.55), a[0])
	skin._set_bone(RiderSkin.B.HAND_L + o, b, a[1])
