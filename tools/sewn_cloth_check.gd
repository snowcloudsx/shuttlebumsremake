extends SceneTree
const Pattern = preload("res://scripts/sewn_pattern.gd")
const Cloth = preload("res://scripts/sewn_cloth.gd")
func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		quit(1)
		assert(ok, message)

func run() -> void:
	var rider := RiderSkin.new()
	root.add_child(rider)
	rider.set_process(false)
	var sk := rider.skeleton
	for s in [0, 1, 2]:
		var pattern := Pattern.new(s)
		var sim := Cloth.new(pattern)
		check(pattern.panels.size() == 4 and pattern.seams.size() == 10, "panel topology")
		for seam in pattern.seams:
			check(seam.a.size() == seam.b.size(), "seam sample count")
			for i in seam.a.size():
				check(sim.map[seam.a[i]] == sim.map[seam.b[i]], "seam IDs must share a degree of freedom")
		var t0 := Time.get_ticks_usec()
		var calm := PackedVector3Array()
		for frame in 150:
			sim.advance(1.0 / 60.0, sk, Vector3.BACK * 15 if frame >= 75 else Vector3.ZERO, Vector3.DOWN * 9.81)
			if frame == 74: calm = sim.p.duplicate()
		var delta := 0.0
		var hem := pattern.panels[0].edges.hem as PackedInt32Array
		for i in hem:
			delta += sim.p[sim.map[i]].distance_to(calm[sim.map[i]])
		delta /= hem.size()
		var stretch := 0.0
		var worst := -1
		for i in sim.lo.size():
			if sim.strength[i] >= 0.9:
				var ratio := sim.p[sim.lo[i]].distance_to(sim.p[sim.hi[i]]) / sim.lengths[i]
				if ratio > stretch:
					stretch = ratio
					worst = i
		print("top ", s, " points ", sim.p.size(), " constraints ", sim.lo.size(), " hem movement ", delta, " peak stretch ", stretch, " step ms ", (Time.get_ticks_usec()-t0)/150000.0)
		print("worst", worst, " a,b ", sim.map.find(sim.lo[worst]), " ", sim.map.find(sim.hi[worst]), " length ", sim.lengths[worst], " positions ", sim.p[sim.lo[worst]], " ", sim.p[sim.hi[worst]])
		var bb := AABB(sim.p[0], Vector3.ZERO)
		for p in sim.p:
			check(p.is_finite() and p.length() < 3.0, "unstable particle")
			bb = bb.expand(p)
		print("bounds ", bb)
		check(delta > 0.01, "hem did not move")
		check(sim.update_mesh().get_surface_count() == 1, "mesh not built")
		for i in sim.anchor.size():
			if sim.anchor[i] >= 1.0:
				check(sim.p[i].distance_to(sim.goals[i]) < 0.0001, "hard anchor moved")
		# Cutting a seam separates its two edge degrees of freedom.
		var edit := pattern.settings.duplicate(true)
		edit.open_seams = ["Side L"]
		var opened := Cloth.new(Pattern.new(s, edit))
		check(opened.p.size() > sim.p.size(), "unsewing did not separate cloth")
		# Collision and seam stability through a moving pose (arm swings).
		var bones := RiderSkin.rest_poses()
		for frame in 48:
			var rot := Basis(Vector3.BACK, sin(frame * 0.07) * 0.75)
			var joint := bones[RiderSkin.B.UA_R].origin
			var xf := Transform3D(rot, joint - rot * joint)
			for k in range(RiderSkin.B.UA_R, RiderSkin.B.HAND_R + 1):
				sk.set_bone_pose(k, xf * bones[k])
			sim.advance(1.0/60, sk, Vector3(3, 0, 22), Vector3.DOWN * 9.81, Vector3.UP * sin(frame * 0.3) * 18.0)
			for point in sim.p:
				check(point.is_finite() and point.length() < 3.0, "unstable during pose transition")
		sk.reset_bone_poses()
		var old := Pattern.defaults(s)
		old.erase("thickness_mm")
		old.erase("stretch")
		var cfg := Pattern.validate(old, s)
		check(cfg.thickness_mm == 5.0 and cfg.stretch == 0.15, "legacy settings")
		cfg.thickness_mm = 15.0
		cfg.stretch = 1.0
		var thick := Cloth.new(Pattern.new(s, cfg))
		thick.advance(1.0/60, sk, Vector3.ZERO, Vector3.DOWN * 9.81)
		check(is_equal_approx(thick.cap_r[0], 0.070), "thickness clearance")
		# Abrupt rider pitch between solver ticks must carry the back panel.
		var pitch := Basis(Vector3.RIGHT, -0.85)
		var pivot := bones[RiderSkin.B.PELVIS].origin
		var lean := Transform3D(pitch, pivot - pitch * pivot)
		for k in bones.size():
			sk.set_bone_pose(k, lean * bones[k])
		check(thick.advance(1.0/120, sk, Vector3.BACK * 20, Vector3.DOWN * 9.81), "stale pose")
		for i in pattern.rest.size():
			var v := pattern.rest[i]
			if pattern.part[i] == 1 and absf(v.x) < 0.05 and v.y > 1.05 and v.y < 1.40:
				var local := lean.affine_inverse() * thick.p[thick.map[i]]
				check(local.z > 0.105, "back panel crossed torso")
		sk.reset_bone_poses()
	print("SEWN SOLVER PASS")
	rider.free()
	quit()
