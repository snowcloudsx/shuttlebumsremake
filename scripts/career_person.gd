class_name CareerPerson
extends Node3D
## Somebody in career mode (Evan, Lucas): the rider's body in his own clothes, standing, working,
## filming or walking. `pose` is one of POSES; changes blend. Feet at this node's origin, -Z ahead.
## He turns his head to you when you're near (unless his pose keeps his eyes on the work), and his
## hands move while he's saying a line.

## pelvis drop, lean (rad, + forward), feet [left z, right z], eyes (1 = may look at you, 0 = on the
## work), look down (rad). The hands: _hands_for (and CareerEvan, in his shop).
const POSES := {
	"stand": [0.0, 0.03, [0.02, -0.04], 1.0, 0.0],
	"work": [0.012, 0.15, [0.06, -0.10], 0.0, -0.30],
	"counter": [0.02, 0.17, [0.08, -0.08], 1.0, 0.0],
	"slide": [0.03, 0.30, [0.10, -0.10], 1.0, -0.1],
	"watch": [0.0, 0.07, [0.05, -0.05], 0.0, -0.45],
	"unwatch": [0.01, 0.12, [0.05, -0.05], 0.0, -0.45],
	"film": [0.0, 0.0, [0.08, -0.10], 1.0, 0.0],
	"wave": [0.0, -0.05, [0.05, -0.05], 1.0, 0.0],
	"tire": [0.0, 0.0, [0.02, -0.04], 1.0, 0.0],
	"boot": [0.03, 0.08, [0.10, -0.40], 0.0, -0.55],
}

var who := ""
var pose := "stand":
	set(v):
		if v != pose:
			pose_t = 0.0
		pose = v
var pose_t := 0.0                  # s since he took it up
var hands: CareerHands
var acts: CareerEvan               # his hands in the shop (Evan)
var skin: RiderSkin
var hold := ""                     # what's in his hand: "", "phone", "tire"
var watch := Callable()            # -> Vector3 (world): what his eyes go to when they may
var going: Array = []              # [Vector3 world, ...]: a walk in progress
var arrived := Callable()
var speed := 1.35
var talking := false
var nod_t := -1.0
var chin_t := -1.0                 # pointing with his chin (beat 5)
var ground := Callable()           # (x, z) -> y

var _k: Array = []                 # the pose as blended now
var _look := Vector2.ZERO          # yaw, pitch
var _phase := 0.0
var _walk := 0.0
var _t := 0.0
var _phone: Node3D
var _tire: Node3D
var _talk_k := 0.0
var _body: StaticBody3D


static func create(id: String, look: Dictionary) -> CareerPerson:
	var p := CareerPerson.new()
	p.who = id
	p.name = id.capitalize()
	var full := GarageLook.DEFAULT.duplicate()
	full.merge(look, true)
	p.skin = RiderSkin.for_other_rider(full)
	GarageLook.apply_rider_to(full, func(key: String) -> Material: return p.skin.own_mats.get(key), false)
	p.add_child(p.skin)
	p.hands = CareerHands.new(p.skin, true)
	return p


func _ready() -> void:
	_t = randf() * 10.0
	_k = _numbers(pose)
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_body = StaticBody3D.new()
	_body.collision_layer = 1
	_body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var c := CapsuleShape3D.new()
	c.radius = 0.24
	c.height = 1.75
	cs.shape = c
	cs.position.y = 0.88
	_body.add_child(cs)
	add_child(_body)
	_phone = Node3D.new()
	add_child(_phone)
	var k := CareerKit.new()
	phone_body(k)
	k.bar("in_paint", Color("#5b7f8f"), Vector3(0, 0, 0.0045), Vector3(0.138, 0.064, 0.001))
	k.finish(_phone, "Phone", Transform3D.IDENTITY, 40.0)
	_tire = Node3D.new()
	add_child(_tire)
	k.ring("in_paint", Color("#1b1b1c"), Vector3.ZERO, Vector3.RIGHT, 0.335, 0.030, 26, 7)
	k.finish(_tire, "Tire", Transform3D.IDENTITY, 120.0)


static func phone_body(k: CareerKit) -> void:
	k.bar("in_paint", Color("#141517"), Vector3.ZERO, Vector3(0.150, 0.074, 0.008))
	k.bar("in_paint", Color("#2a2c30"), Vector3(0.055, 0.018, -0.0045), Vector3(0.026, 0.026, 0.002))


func show_person(on: bool) -> void:
	visible = on
	_body.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
	set_process(on)


func put(xf: Transform3D, p := "") -> void:
	global_transform = xf
	going = []
	_walk = 0.0
	if p != "":
		pose = p
		_k = _numbers(p)


func walk_to(points: Array, done := Callable()) -> void:
	going = points.duplicate()
	arrived = done


func nod() -> void:
	nod_t = 0.0


func chin() -> void:
	chin_t = 0.0


static func _numbers(p: String) -> Array:
	var a: Array = POSES[p]
	return [a[0], a[1], Vector2(a[2][0], a[2][1]), a[3], a[4]]


func head() -> Vector3:
	return global_position + Vector3.UP * 1.62


func _process(dt: float) -> void:
	_t += dt
	pose_t += dt
	var cam := get_viewport().get_camera_3d()
	if cam and cam.global_position.distance_to(global_position) > 160.0:
		return
	# ---- walking
	var gait := 0.0
	if not going.is_empty():
		var to: Vector3 = going[0]
		var d := Vector3(to.x - global_position.x, 0, to.z - global_position.z)
		if d.length() < 0.25:
			going.pop_front()
			if going.is_empty() and arrived.is_valid():
				arrived.call()
		else:
			var dir := d.normalized()
			rotation.y = lerp_angle(rotation.y, atan2(-dir.x, -dir.z), 1.0 - exp(-7.0 * dt))
			var g := global_position + dir * speed * _walk * dt
			g.y = float(ground.call(g.x, g.z)) if ground.is_valid() else to.y
			global_position = g
			gait = 1.0
	_walk = move_toward(_walk, gait, dt * 3.0)
	_phase = fposmod(_phase + dt * speed * _walk / 1.42, 1.0)
	# ---- the pose, blended
	var want := _numbers(pose)
	var e := 1.0 - exp(-5.0 * dt)
	for i in _k.size():
		_k[i] = _k[i].lerp(want[i], e) if not (_k[i] is float) else lerpf(_k[i], want[i], e)
	_talk_k = move_toward(_talk_k, 1.0 if talking else 0.0, dt * 3.0)
	var breathe := sin(_t * 1.6) * 0.005
	var sway := Vector3(sin(_t * 0.53) * 0.012, 0, sin(_t * 0.41 + 1.0) * 0.008) * (1.0 - _walk)
	var pel := Vector3(0, 0.984 - float(_k[0]) - 0.035 * _walk, 0) + sway
	pel.y += -cos(_phase * TAU * 2.0) * 0.014 * _walk
	pel.x += sin(_phase * TAU) * 0.018 * _walk
	var lean := float(_k[1]) * (1.0 - 0.6 * _walk) + 0.05 * _walk
	var tdir := Vector3(0, cos(lean), -sin(lean))
	var feet: Array[Vector3] = []
	var tips: Array[float] = []
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var still := Vector3(side * 0.115, 0.11, float((_k[2] as Vector2)[i]) + 0.02)
		var f := fposmod(_phase + 0.5 * i, 1.0)         # 0..0.6 on the ground, then the swing
		var g := Vector3(side * 0.10, 0.11, 0)
		var tip := 0.0
		if f < 0.6:
			g.z = lerpf(-0.33, 0.36, f / 0.6)
			tip = -0.5 * smoothstep(0.42, 0.6, f)
			g.y += 0.09 * smoothstep(0.42, 0.6, f)
		else:
			var u := (f - 0.6) / 0.4
			g.z = lerpf(0.36, -0.33, smoothstep(0.0, 1.0, u))
			g.y += 0.09 * (1.0 - u) + 0.06 * sin(u * PI)
			tip = lerpf(-0.5, 0.25, u)
		var at := still.lerp(g, _walk)
		if ground.is_valid():                              # each boot on the ground it's over
			var w := global_transform * Vector3(at.x, 0, at.z)
			at.y += clampf(float(ground.call(w.x, w.z)) - global_position.y, -0.3, 0.35)
		feet.append(at)
		tips.append(tip * _walk)
	var neck := pel + tdir * Rider.L_TORSO
	var does: Array = acts.hands(dt) if acts and _walk < 0.01 else []
	if does.is_empty():
		does = _hands_for(neck)
	# ---- the eyes
	var goal := Vector2(sin(_t * 0.31) * 0.15 * float(_k[3]), float(_k[4]))
	if watch.is_valid() and float(_k[3]) > 0.5 and _walk < 0.5:
		var to: Vector3 = watch.call()
		var l := (global_transform.affine_inverse() * to) - (neck + Vector3(0, 0.16, 0))
		if l.length() < 26.0 or pose == "film" or pose == "wave":
			var yaw := atan2(-l.x, -l.z)
			if absf(yaw) < 2.0 or pose in ["film", "wave"]:
				goal = Vector2(clampf(yaw, -1.1, 1.1), clampf(atan2(l.y, Vector2(l.x, l.z).length()), -0.6, 0.5))
			if (pose in ["film", "wave", "stand"]) and absf(yaw) > 0.55:      # turn round to you
				rotation.y = lerp_angle(rotation.y, rotation.y + yaw, 1.0 - exp(-1.6 * dt))
	if acts and acts.eyes != Vector3.INF and _walk < 0.5:
		var l := acts.eyes - (neck + Vector3(0, 0.14, -0.06))
		goal = Vector2(clampf(atan2(-l.x, -l.z), -1.0, 1.0), clampf(atan2(l.y, Vector2(l.x, l.z).length()), -0.85, 0.4))
	if chin_t >= 0.0:                                      # "points with his chin"
		chin_t += dt
		var c := sin(clampf(chin_t / 1.6, 0.0, 1.0) * PI)
		goal = goal.lerp(Vector2(-0.95, 0.38), c)
		if chin_t > 1.6:
			chin_t = -1.0
	_look = _look.lerp(goal, 1.0 - exp(-6.0 * dt))
	var pitch := _look.y + 0.03 * sin(_t * 6.1) * _talk_k
	if nod_t >= 0.0:
		nod_t += dt
		pitch -= 0.32 * sin(clampf(nod_t / 0.7, 0.0, 1.0) * PI)
		if nod_t > 0.7:
			nod_t = -1.0
	var head_b := Basis(Vector3.UP, _look.x) * Basis(Vector3.RIGHT, pitch)
	# ---- the body
	var arms := []
	var seg := {"torso": [pel, neck], "head": [neck, neck]}
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var sn := "l" if i == 0 else "r"
		var shoulder := neck - tdir * 0.06 + Vector3(side * 0.19, 0, 0)
		var pole := Vector3(0.45 * side, -0.6, 0.8)
		var swing := sin((_phase + 0.5 * i) * TAU + 0.5) * _walk
		var rest := pel + Vector3(side * 0.255, -0.165 + breathe + 0.03 * absf(swing), -0.04 - 0.17 * swing)
		var arm := hands.arm(i, shoulder, pole, does[i], rest, dt)
		arms.append(arm)
		seg["ua_" + sn] = [shoulder, arm[0]]
		seg["fa_" + sn] = [arm[0], arm[1]]
		var hip := pel + Vector3(0.1 * side, 0, 0)
		var leg := U.ik(hip, feet[i], Rider.L_TH, Rider.L_SH, Vector3(0.12 * side, 0.15, -1.0))
		seg["th_" + sn] = [hip, leg[0]]
		seg["sh_" + sn] = [leg[0], leg[1]]
		feet[i] = leg[1]
	skin.pose_rider(seg)
	var spine := Basis(Vector3.RIGHT, tdir, Vector3.RIGHT.cross(tdir))
	var twist := sin(_phase * TAU) * 0.07 * _walk
	var chest := Basis(Vector3.UP, twist + _look.x * 0.18) * spine * Basis(Vector3.RIGHT, -0.05)
	var pelvis := Basis(Vector3.UP, -twist) * spine
	skin._set_bone(RiderSkin.B.PELVIS, pelvis, pel)
	skin._set_bone(RiderSkin.B.SPINE, pelvis.slerp(chest, 0.5), pel)
	skin._set_bone(RiderSkin.B.CHEST, chest, neck - chest * Vector3(0, RiderSkin.NECK_Y - RiderSkin.CHEST_Y, 0))
	var top := neck + chest * Vector3(0, RiderSkin.NECK_TOP, 0)
	skin._set_bone(RiderSkin.B.HEAD, head_b, top - head_b * Vector3(0, RiderSkin.NECK_TOP, 0))
	for i in 2:
		skin._set_bone(RiderSkin.B.FOOT_L + 3 * i, Basis(Vector3.RIGHT, tips[i]), feet[i])
	for i in 2:
		hands.finish(i, arms[i])
	# ---- what he's holding
	_phone.visible = hold == "phone"
	_tire.visible = hold == "tire"
	if hold == "phone":
		_phone.transform = hands.hand(1) * CareerHands.PHONE
	if hold == "tire":
		_tire.transform = _tire_on(neck)


## The tyre over his right shoulder, his arm through it.
func _tire_on(neck: Vector3) -> Transform3D:
	return Transform3D(Basis(Vector3.BACK, 0.27), neck + Vector3(0.225, -0.285, 0.0))


## A hand up in front of him at `at`, helping the words along.
func talk_hand(at: Vector3) -> Array:
	var w := Vector3(0.02 * sin(_t * 3.7), 0.035 * sin(_t * 5.3), 0.03 * sin(_t * 2.9))
	return [CareerHands.hold(1, "relax", at + w, Vector3(-0.35, 0.3 + w.y * 4.0, -1), Vector3(-0.8, 0.6, 0.1)), "relax", "talk", 0.5]


## Both hands when he isn't at something in the shop: [hand space or null, shape, what, seconds].
func _hands_for(neck: Vector3) -> Array:
	var out := [[null, "relax", "hang", 0.45], [null, "relax", "hang", 0.45]]
	if pose == "film":                         # his phone up before his face, following you
		var turn := Basis(Vector3.UP, _look.x) * Basis(Vector3.RIGHT, _look.y * 0.8)
		var at := neck + Vector3(0, 0.12, 0) + turn * Vector3(0.03, -0.01, -0.36)
		# (its top at his thumb: -x up)
		var ph := Transform3D(turn * Basis(Vector3.DOWN, Vector3.RIGHT, Vector3.BACK), at + Vector3(0, 0.004 * sin(_t * 1.6), 0))
		out[1] = [ph * CareerHands.PHONE.affine_inverse(), "phone", "film", 0.5]
	elif pose == "wave":
		var s := sin(_t * 8.0)
		out[1] = [CareerHands.hold(1, "flat", neck + Vector3(0.36 + 0.12 * s, 0.50, -0.10), Vector3(0.45 * s, 1, 0), Vector3.FORWARD), "flat", "wave", 0.4]
	elif hold == "tire":                       # a fist round the tyre in front of him
		var ti := _tire_on(neck)
		var a := deg_to_rad(52.0)
		var r := Vector3(0, -cos(a), -sin(a))
		out[1] = [CareerHands.on_bar(1, "big", ti * (r * 0.335), ti.basis * Vector3(0, sin(a), -cos(a)), ti.basis * r, Vector3(-1, 0, 0)), "big", "tire", 0.4]
	elif talking and _walk < 0.3:
		out[1] = talk_hand(neck + Vector3(0.22, -0.36, -0.30))
	return out
