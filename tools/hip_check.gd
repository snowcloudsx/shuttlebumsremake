extends SceneTree

func _initialize() -> void:
	GarageLook.get_look()
	RiderSkin.set_beta_body(true)
	for fit in [0, 30, 100]:
		for cut in 7:
			var look := GarageLook.DEFAULT.duplicate()
			look.merge({"bottom_style": cut, "bottom_fit": fit, "shoe_style": 2, "boot_fit": cut % 2}, true)
			GarageLook.apply_rider(look)
			var mesh := RiderSkin.build_mesh()
			var found := false
			for i in mesh.get_surface_count():
				if mesh.surface_get_material(i) != RiderSkin.mat("pants"):
					continue
				found = true
				if not _connected(mesh.surface_get_arrays(i)):
					push_error("Hip junction failed for cut %d at fit %d" % [cut, fit])
					quit(1)
					return
			if not found:
				quit(1)
				return
	print("HIP CHECK PASS")
	quit()


func _connected(arr: Array) -> bool:
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var ids: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var weights: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
	var edges := {}
	for i in range(0, ids.size(), 3):
		for j in 3:
			var a := ids[i+j]
			var b := ids[i+(j+1)%3]
			if minf(v[a].y, v[b].y) < 0.71 or minf(v[a].y, v[b].y) > 1.04:
				continue
			if not v[a].is_finite() or absf(weights[4*a]+weights[4*a+1]+weights[4*a+2]+weights[4*a+3] - 1.0) > 0.0001:
				return false
			var edge := Vector2i(mini(a,b), maxi(a,b))
			edges[edge] = edges.get(edge, 0) + 1
	for edge: Vector2i in edges:
		if edges[edge] != 2:
			print("Gap ", v[edge.x], v[edge.y], " count ", edges[edge])
			return false
	return edges.size() > 400
