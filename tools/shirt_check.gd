extends SceneTree
## godot --headless --audio-driver Dummy -s tools/shirt_check.gd
func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	RiderSkin.cloth_lab = true      # (a setting, off by default)
	var rider := RiderSkin.new()
	root.add_child(rider)
	rider.set_process(false)
	var shader := RiderSkin.mat("shirt") as ShaderMaterial
	var uniforms := shader.shader.get_shader_uniform_list()
	assert(uniforms.any(func(d): return d.name == "drape"))
	var contact := RiderSkin.ShirtCloth.new()
	contact._pose(rider.skeleton)
	var inside := Vector3(0, 1.4, 0.02)
	assert(is_equal_approx(contact._contact(inside, 0).z, 0.111))
	var outside := Vector3(0, 1.4, 0.16)
	assert(contact._contact(outside, 0) == outside)
	var best := Vector3.ZERO
	for fps in [30, 60, 120]:
		var sim := RiderSkin.ShirtCloth.new()
		var start := Time.get_ticks_usec()
		var calm := Vector3.ZERO
		for i in 3 * fps:
			var air := Vector3.BACK * 16.0 if i >= fps and i < 2 * fps else Vector3.ZERO
			sim.advance(1.0 / fps, rider.skeleton, air, Vector3.DOWN * 9.81, Vector3.ZERO)
			for k in sim.offset.size():
				assert(sim.offset[k].is_finite())
				assert(sim.offset[k].length() < 0.123)
				if sim.freedom[k] == 0.0:
					assert(sim.offset[k] == Vector3.ZERO)
			if i == fps - 1:
				calm = sim.offset[48]
			if i == 2 * fps - 1:
				print(fps, " fps hem calm ", calm, " downwind ", sim.offset[48], " sleeve ", sim.offset[88])
				assert(sim.offset[48].z > calm.z + 0.015)
				assert(sim.offset[88].length() > 0.001)
				if fps == 30:
					best = sim.offset[48]
				assert(best.distance_to(sim.offset[48]) < 0.008)
		assert(sim.offset[48].distance_to(calm) < 0.005)
		print("microseconds/step including checks ", (Time.get_ticks_usec() - start) / 270.0)
	rider._cloth(0.016)
	rider._cloth(0.016)
	assert(rider._sewn != null)
	assert(not shader.get_shader_parameter("simulated"))
	rider.position.x = 10.0
	rider._cloth(0.016)
	assert(not shader.get_shader_parameter("simulated"))
	for top in 4:
		var look := GarageLook.DEFAULT.duplicate()
		look.top_style = top
		GarageLook.apply_rider(look)
		rider._cloth(0.016)
		if top == 3:
			assert(rider._shirt != null and rider._shirt.long_arm)
			for j in 35:
				rider._shirt.advance(1.0 / 30.0, rider.skeleton, Vector3(9, 0, 28), Vector3.DOWN * 9.81, Vector3(0, 30, -20))
			for k in rider._shirt.offset.size():
				var d: Vector3 = rider._shirt.offset[k]
				assert(d.is_finite() and d.length() <= (0.1221 if k < 60 else 0.0281))
		else:
			assert(rider._sewn != null)
			assert(rider._sewn.pattern.settings.top == top)
			for j in 35:
				rider._sewn.advance(1.0/30, rider.skeleton, Vector3(9, 0, 28), Vector3.DOWN * 9.81, Vector3(0, 30, -20))
			for v in rider._sewn.p:
				assert(v.is_finite() and v.length() < 3.0)
		var mesh := rider.mesh_instance.mesh
		var trunk := false
		for i in mesh.get_surface_count():
			if mesh.surface_get_material(i) != RiderSkin.mat("skin"):
				continue
			var verts: PackedVector3Array = mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]
			for v in verts:
				if absf(v.x) < 0.04 and v.y > 1.08 and v.y < 1.25 and v.z > 0.07:
					trunk = true
		assert(trunk)
	print("SHIRT PASS")
	rider.free()
	quit()
