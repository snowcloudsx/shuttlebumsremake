class_name Ragdoll
extends Node3D
## Physics ragdoll spawned in the rider's exact pose at the moment of a crash.
## Joints follow a body's real range: elbows and knees are one-way hinges (no bending backwards or
## sideways), shoulders / hips / neck are cones around a natural resting direction (not around the
## crash pose, so a raised arm can't keep going round), and the limbs collide with the body.

const MASSES := {
	"torso": 32.0, "head": 5.0,
	"ua_l": 2.2, "ua_r": 2.2, "fa_l": 1.8, "fa_r": 1.8,
	"th_l": 9.0, "th_r": 9.0, "sh_l": 5.0, "sh_r": 5.0,
}
## degrees: [swing span, twist span] for the cones; [most bend] for the hinges
const NECK := [40.0, 55.0]
const SHOULDER := [95.0, 60.0]
const HIP := [80.0, 30.0]
const ELBOW_MAX := 145.0
const KNEE_MAX := 145.0
const HINGE_SIGN := -1.0          # Godot / Jolt hinge angle sign vs. our flexion axis (checked in tests)

var bodies := {}
var skin: RiderSkin


func build(rider: Rider, lin_vel: Vector3, ang_vel: Vector3, com: Vector3) -> void:
	var t := rider.global_transform
	var cb := (t.basis * rider.upper_basis()).orthonormalized()
	var ends := func(n: String) -> Array:
		return [t * (rider.seg[n][0] as Vector3), t * (rider.seg[n][1] as Vector3)]
	var tor: Array = ends.call("torso")
	var up_t: Vector3 = ((tor[1] as Vector3) - (tor[0] as Vector3)).normalized()
	var side := (cb.x - up_t * cb.x.dot(up_t)).normalized()
	var fwd := up_t.cross(side).normalized()        # x right, y up -> -z forward = up × right
	if fwd.dot(-cb.z) < 0.0:
		fwd = -fwd

	# crash pose: every body's transform, y along the limb, x along its bend axis
	var crash := {}
	var rest := {}
	var torso_b := Basis(side, up_t, side.cross(up_t))
	crash["torso"] = Transform3D(torso_b, ((tor[0] as Vector3) + (tor[1] as Vector3)) * 0.5)
	rest["torso"] = crash["torso"]
	var head: Vector3 = ends.call("head")[0]
	crash["head"] = Transform3D(torso_b, head)
	rest["head"] = crash["head"]
	var axes := {}
	for s: String in ["l", "r"]:
		var sgn := -1.0 if s == "l" else 1.0
		# arm: the elbow bends the forearm forward; leg: the knee bends the shin back
		for limb: Array in [["ua_", "fa_", fwd, Vector3(sgn * 0.3, -0.55, 0.0), 0.65],
				["th_", "sh_", -fwd, Vector3(sgn * 0.08, -0.7, 0.0), 0.7]]:
			var a: Array = ends.call(limb[0] + s)
			var b: Array = ends.call(limb[1] + s)
			var da: Vector3 = ((a[1] as Vector3) - (a[0] as Vector3)).normalized()
			var db: Vector3 = ((b[1] as Vector3) - (b[0] as Vector3)).normalized()
			var flex_dir: Vector3 = limb[2]
			var axis := da.cross(db)
			if axis.length() < 0.09:            # nearly straight: the anatomical bend axis
				axis = da.cross(flex_dir - da * flex_dir.dot(da))
			axis = axis.normalized()
			axes[limb[1] + s] = axis
			crash[limb[0] + s] = Transform3D(_basis(da, axis), ((a[0] as Vector3) + (a[1] as Vector3)) * 0.5)
			crash[limb[1] + s] = Transform3D(_basis(db, axis), ((b[0] as Vector3) + (b[1] as Vector3)) * 0.5)
			# rest pose: the limb swung (no twist) to its natural direction and straightened
			var lr: Vector3 = limb[3]
			var rest_dir := (side * lr.x + up_t * lr.y + fwd * float(limb[4])).normalized()
			var swing := _swing(da, rest_dir)
			var rb: Basis = (swing * (crash[limb[0] + s] as Transform3D).basis).orthonormalized()
			var la := (a[0] as Vector3).distance_to(a[1])
			var lb := (b[0] as Vector3).distance_to(b[1])
			var root: Vector3 = a[0]
			rest[limb[0] + s] = Transform3D(rb, root + rest_dir * la * 0.5)
			rest[limb[1] + s] = Transform3D(rb, root + rest_dir * (la + lb * 0.5))

	var pm := PhysicsMaterial.new()
	pm.friction = 0.8
	pm.bounce = 0.1
	for n: String in MASSES:
		var sg := rider.segment_global(n)
		var r: float = sg[2]
		var body := RigidBody3D.new()
		body.name = n
		body.mass = MASSES[n]
		body.collision_layer = 4
		body.collision_mask = 1 | 2 | 4         # the limbs hit the body too (no arm through the chest)
		body.physics_material_override = pm
		body.angular_damp = 1.5
		body.linear_damp = 0.05
		body.continuous_cd = true
		var cs := CollisionShape3D.new()
		var vis: MeshInstance3D = (rider.parts[n] as MeshInstance3D).duplicate()
		vis.transform = Transform3D()
		if n == "head":
			var ss := SphereShape3D.new()
			ss.radius = r
			cs.shape = ss
		else:
			var cap := CapsuleShape3D.new()
			cap.radius = r
			cap.height = (sg[0] as Vector3).distance_to(sg[1]) + 2.0 * r
			cs.shape = cap
		body.add_child(cs)
		body.add_child(vis)
		if n.begins_with("fa_"):
			var hand: MeshInstance3D = (rider.parts["hand_" + n.substr(3)] as MeshInstance3D).duplicate()
			hand.transform = Transform3D(Basis(), Vector3(0, (sg[0] as Vector3).distance_to(sg[1]) * 0.5, 0))
			body.add_child(hand)
		body.transform = rest[n]
		add_child(body)
		bodies[n] = body

	# joints are made in the rest pose (their limits are measured from it) ...
	var shoulder_at := func(s: String) -> Vector3: return (ends.call("ua_" + s) as Array)[0]
	var hip_at := func(s: String) -> Vector3: return (ends.call("th_" + s) as Array)[0]
	_cone("torso", "head", tor[1], up_t, NECK)
	for s: String in ["l", "r"]:
		_cone("torso", "ua_" + s, shoulder_at.call(s), rest["ua_" + s].basis.y, SHOULDER)
		_hinge("ua_" + s, "fa_" + s, rest["ua_" + s] * Vector3(0, (rest["ua_" + s].origin as Vector3).distance_to(shoulder_at.call(s)), 0),
			rest["ua_" + s].basis.x, ELBOW_MAX)
		_cone("torso", "th_" + s, hip_at.call(s), rest["th_" + s].basis.y, HIP)
		_hinge("th_" + s, "sh_" + s, rest["th_" + s] * Vector3(0, (rest["th_" + s].origin as Vector3).distance_to(hip_at.call(s)), 0),
			rest["th_" + s].basis.x, KNEE_MAX)
	# ... then everything moves to the crash pose and takes the bike's motion
	for n: String in bodies:
		var body: RigidBody3D = bodies[n]
		body.global_transform = crash[n]
		body.linear_velocity = lin_vel + ang_vel.cross(body.global_position - com)
		body.angular_velocity = ang_vel
	# parts already touching in the riding pose (hands near the chest, knees near the bars side)
	# don't collide with each other; jointed pairs never do
	var names := bodies.keys()
	for i in names.size():
		for k in range(i + 1, names.size()):
			if _touching(rider, names[i], names[k]):
				(bodies[names[i]] as RigidBody3D).add_collision_exception_with(bodies[names[k]])

	# skinned character that follows the bodies (the per-body meshes are empty placeholders)
	if rider.has_method("make_ragdoll_skin"):
		skin = rider.make_ragdoll_skin(bodies)
		add_child(skin)


## Ball joint (shoulder, hip, neck): twist about `axis` (its rest direction), swing in a cone.
func _cone(a: String, b: String, pos: Vector3, axis: Vector3, spans: Array) -> void:
	var j := ConeTwistJoint3D.new()
	# ConeTwistJoint3D twists about its X axis
	j.transform = Transform3D(_basis_x(axis), pos)
	add_child(j)
	j.node_a = j.get_path_to(bodies[a])
	j.node_b = j.get_path_to(bodies[b])
	j.set_param(ConeTwistJoint3D.PARAM_SWING_SPAN, deg_to_rad(float(spans[0])))
	j.set_param(ConeTwistJoint3D.PARAM_TWIST_SPAN, deg_to_rad(float(spans[1])))


## One-way hinge (elbow, knee): straight in the rest pose, bends up to `most` degrees one way.
func _hinge(a: String, b: String, pos: Vector3, axis: Vector3, most: float) -> void:
	var j := HingeJoint3D.new()
	# HingeJoint3D turns about its Z axis
	var z := axis.normalized()
	var x := z.cross(Vector3.UP if absf(z.y) < 0.9 else Vector3.RIGHT).normalized()
	j.transform = Transform3D(Basis(x, z.cross(x), z), pos)
	add_child(j)
	j.node_a = j.get_path_to(bodies[a])
	j.node_b = j.get_path_to(bodies[b])
	j.set_flag(HingeJoint3D.FLAG_USE_LIMIT, true)
	var lo := 0.0 if HINGE_SIGN > 0.0 else -deg_to_rad(most)
	var hi := deg_to_rad(most) if HINGE_SIGN > 0.0 else 0.0
	j.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, lo - deg_to_rad(2.0))
	j.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, hi + deg_to_rad(2.0))


static func _basis(y: Vector3, x_hint: Vector3) -> Basis:
	var yy := y.normalized()
	var x := (x_hint - yy * x_hint.dot(yy)).normalized()
	return Basis(x, yy, x.cross(yy))


static func _basis_x(x: Vector3) -> Basis:
	var xx := x.normalized()
	var ref := Vector3.UP if absf(xx.y) < 0.9 else Vector3.FORWARD
	var z := xx.cross(ref).normalized()
	return Basis(xx, z.cross(xx), z)


## The rotation that turns direction `from` onto `to` (no twist about it).
static func _swing(from: Vector3, to: Vector3) -> Basis:
	var f := from.normalized()
	var tt := to.normalized()
	var axis := f.cross(tt)
	if axis.length() < 1e-5:
		return Basis()
	return Basis(axis.normalized(), f.angle_to(tt))


static func _touching(rider: Rider, a: String, b: String) -> bool:
	var sa := rider.segment_global(a)
	var sb := rider.segment_global(b)
	var pts := Geometry3D.get_closest_points_between_segments(sa[0], sa[1], sb[0], sb[1])
	return (pts[0] as Vector3).distance_to(pts[1]) < float(sa[2]) + float(sb[2]) + 0.03
