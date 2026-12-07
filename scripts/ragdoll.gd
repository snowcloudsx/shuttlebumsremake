class_name Ragdoll
extends Node3D
## Physics ragdoll spawned in the rider's exact pose at the moment of a crash.

const MASSES := {
	"torso": 32.0, "head": 5.0,
	"ua_l": 2.2, "ua_r": 2.2, "fa_l": 1.8, "fa_r": 1.8,
	"th_l": 9.0, "th_r": 9.0, "sh_l": 5.0, "sh_r": 5.0,
}

var bodies := {}
var skin: RiderSkin


func build(rider: Rider, lin_vel: Vector3, ang_vel: Vector3, com: Vector3) -> void:
	var pm := PhysicsMaterial.new()
	pm.friction = 0.8
	pm.bounce = 0.1
	for n: String in MASSES:
		var sg := rider.segment_global(n)
		var a: Vector3 = sg[0]
		var b: Vector3 = sg[1]
		var r: float = sg[2]
		var rb := RigidBody3D.new()
		rb.name = n
		rb.mass = MASSES[n]
		rb.collision_layer = 4
		rb.collision_mask = 1 | 2
		rb.physics_material_override = pm
		rb.angular_damp = 1.5
		rb.linear_damp = 0.05
		rb.continuous_cd = true
		var cs := CollisionShape3D.new()
		var vis: MeshInstance3D = (rider.parts[n] as MeshInstance3D).duplicate()
		vis.transform = Transform3D()
		if n == "head":
			var ss := SphereShape3D.new()
			ss.radius = r
			cs.shape = ss
			rb.transform = Transform3D(Basis(), a)
		else:
			var cap := CapsuleShape3D.new()
			cap.radius = r
			cap.height = a.distance_to(b) + 2.0 * r
			cs.shape = cap
			rb.transform = Transform3D(U.basis_from_y(b - a), (a + b) * 0.5)
		rb.add_child(cs)
		rb.add_child(vis)
		if n.begins_with("fa_"):
			var hand: MeshInstance3D = (rider.parts["hand_" + n.substr(3)] as MeshInstance3D).duplicate()
			hand.transform = Transform3D(Basis(), Vector3(0, a.distance_to(b) * 0.5, 0))
			rb.add_child(hand)
		add_child(rb)
		rb.linear_velocity = lin_vel + ang_vel.cross(rb.global_position - com)
		rb.angular_velocity = ang_vel
		bodies[n] = rb
	var t := rider.global_transform
	_joint("torso", "head", t * (rider.seg["torso"][1] as Vector3), 40.0, 30.0)
	for s in ["l", "r"]:
		_joint("torso", "ua_" + s, t * (rider.seg["ua_" + s][0] as Vector3), 85.0, 40.0)
		_joint("ua_" + s, "fa_" + s, t * (rider.seg["fa_" + s][0] as Vector3), 70.0, 10.0)
		_joint("torso", "th_" + s, t * (rider.seg["th_" + s][0] as Vector3), 70.0, 20.0)
		_joint("th_" + s, "sh_" + s, t * (rider.seg["sh_" + s][0] as Vector3), 65.0, 5.0)
	# skinned character that follows the bodies (the per-body meshes are empty placeholders)
	if rider.has_method("make_ragdoll_skin"):
		skin = rider.make_ragdoll_skin(bodies)
		add_child(skin)


func _joint(a: String, b: String, pos: Vector3, swing: float, twist: float) -> void:
	var j := ConeTwistJoint3D.new()
	var child: RigidBody3D = bodies[b]
	# twist axis (X) along the child limb
	var y_axis := child.global_transform.basis.y
	j.transform = Transform3D(U.basis_from_y(y_axis) * Basis(Vector3.BACK, -PI * 0.5), pos)
	add_child(j)
	j.node_a = j.get_path_to(bodies[a])
	j.node_b = j.get_path_to(child)
	j.set_param(ConeTwistJoint3D.PARAM_SWING_SPAN, deg_to_rad(swing))
	j.set_param(ConeTwistJoint3D.PARAM_TWIST_SPAN, deg_to_rad(twist))
