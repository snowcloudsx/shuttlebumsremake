extends "res://tools/ten_stitches/ride.gd"
## Is every way down clear? Moves a rider-sized box along the main line and each optional one and names anything solid
## in it that isn't the ground or the trail's own rocks and wood (a tree, a scattered boulder, a leftover).
func _go() -> void:
	if not await start():
		quit(1)
		return
	bike.freeze = true
	bike.global_position = Vector3(0, 400, 0)
	var ways := {"main": src["line"]}
	for n: String in src["alts"]:
		ways[n] = src["alts"][n]["pts"]
	var box := BoxShape3D.new()
	box.size = Vector3(0.7, 1.2, 0.7)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = box
	var bad := 0
	for n: String in ways:
		var pts: PackedVector3Array = ways[n]
		var seen := {}
		for k in range(0, pts.size(), 2):
			if k % 40 == 0:                 # (things are planted near the camera: take it along)
				bike.global_position = pts[k] + Vector3.UP * 3.0
				main.cam.global_position = pts[k] + Vector3.UP * 4.0
				for z in 12:
					await process_frame
				bike.global_position = Vector3(0, 400, 0)
				await physics_frame
				await physics_frame
			q.transform = Transform3D(Basis.IDENTITY, pts[k] + Vector3.UP * 1.15)
			for h: Dictionary in main.get_world_3d().direct_space_state.intersect_shape(q, 16):
				var c: Node = h.collider
				if c is Terrain or main.get_node("TenStitches").is_ancestor_of(c) and not c.get_parent() is TenStitchesSigns or c is Bike or bike.is_ancestor_of(c):
					continue
				var who := "%s (%s)" % [c.name, c.get_parent().name]
				if not seen.has(who + str(k / 8)):
					seen[who + str(k / 8)] = true
					bad += 1
					print("  %s: %s at %s, point %d of %d" % [n, who, str(pts[k].snapped(Vector3.ONE * 0.1)), k, pts.size()])
	print("CLEAR CHECK: ", "nothing in the way" if bad == 0 else "%d things in the way" % bad)
	quit(bad)
