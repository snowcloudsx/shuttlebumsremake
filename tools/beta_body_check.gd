extends SceneTree

func _initialize() -> void:
	_check.call_deferred()


func _check() -> void:
	var skin := RiderSkin.new()
	root.add_child(skin)
	var pose := {"torso": [Vector3(0, 1, 0), Vector3(0, 1.4, -0.3)]}
	for side in ["l", "r"]:
		var x := -1.0 if side == "l" else 1.0
		var shoulder := Vector3(x * 0.19, 1.35, -0.27)
		var elbow := Vector3(x * 0.31, 1.11, -0.4)
		var knee := Vector3(x * 0.12, 0.72, -0.32 + x * 0.08)
		pose["ua_" + side] = [shoulder, elbow]
		pose["fa_" + side] = [elbow, Vector3(x * 0.33, 1.01, -0.68)]
		pose["th_" + side] = [Vector3(x * 0.1, 1, 0), knee]
		pose["sh_" + side] = [knee, Vector3(x * 0.11, 0.36, 0)]
	var base: Array[Transform3D] = []
	var sk := skin.skeleton
	for mode in [false, true, false]:
		RiderSkin.set_beta_body(mode)
		skin.pose_rider(pose)
		var first := base.is_empty()
		for i in sk.get_bone_count():
			var t := sk.get_bone_pose(i)
			if first:
				base.append(t)
			var contact := i in [RiderSkin.B.HAND_L, RiderSkin.B.HAND_R, RiderSkin.B.FOOT_L, RiderSkin.B.FOOT_R]
			if not t.is_finite() or ((not mode or contact) and not t.is_equal_approx(base[i])):
				push_error("Unexpected transform for " + sk.get_bone_name(i))
				quit(1)
				return
		if mode and (skin._compression <= 0.0 or sk.get_bone_pose(RiderSkin.B.CHEST).is_equal_approx(base[RiderSkin.B.CHEST])):
			push_error("Beta pose inactive")
			quit(1)
			return
	print("BETA BODY PASS")
	quit()
