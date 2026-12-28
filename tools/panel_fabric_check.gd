extends SceneTree

func _initialize() -> void:
	var rider := RiderSkin.new()
	root.add_child(rider)
	for fps in [30, 60, 120]:
		var sim := RiderSkin.PanelFabric.new()
		for frame in fps:
			sim.advance(1.0 / fps, rider.skeleton, Vector3(0, 0, 15), Vector3.ZERO, true)
		for patch in 5:
			var peak := 0.0
			for i in 64:
				var h: float = sim.height[patch * 64 + i]
				if not is_finite(h) or absf(h) > 0.00901 or (i < 8 and h != 0.0):
					push_error("Unstable or unpinned panel %d" % patch)
					quit(1)
					return
				peak = maxf(peak, absf(h))
			if peak < 0.0001:
				push_error("Unresponsive panel %d" % patch)
				quit(1)
				return
	print("Panel fabric PASS")
	quit()
