extends SceneTree

func _initialize() -> void:
	GarageLook.get_look()
	for top in 4:
		for fit in [0, 30, 100]:
			var look := GarageLook.DEFAULT.duplicate()
			look.merge({"top_style": top, "top_fit": fit}, true)
			GarageLook.apply_rider(look)
			var mesh := RiderSkin.build_mesh()
			var found := false
			for i in mesh.get_surface_count():
				if mesh.surface_get_material(i) != RiderSkin.mat("shirt"):
					continue
				found = true
				var arr := mesh.surface_get_arrays(i)
				var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
				var ids: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(v.size()))
				for k in range(0, ids.size(), 3):
					var a := v[ids[k]]
					var b := v[ids[k + 1]]
					var c := v[ids[k + 2]]
					if maxf(a.y, maxf(b.y, c.y)) > 1.08:
						continue
					if Geometry3D.segment_intersects_triangle(Vector3(0.01, 0.6, 0), Vector3(0.01, 1.09, 0), a, b, c) != null:
						push_error("Blocked hem for top %d at fit %d" % [top, fit])
						quit(1)
						return
			if not found:
				push_error("Missing top")
				quit(1)
				return
	print("OPEN HEMS PASS")
	quit()
