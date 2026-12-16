extends RefCounted
## Dev screenshots of the urban spot (main.gd --urban-shot, with --autotest <dir>):
## urban_ride.png (riding at the start), urban_view_N.png (editor camera round the spot),
## urban_place.png (a piece armed under the mouse), urban_select.png (one picked, its panel).


static func run(main: Node, dir: String) -> void:
	var tree := main.get_tree()
	var shot := func(n: String) -> void:
		main.get_viewport().get_texture().get_image().save_png(dir.path_join(n))
	var sc: Array = main.get("_sc")
	var si: int = main.get("_sc_i")
	if si >= 0 and si < sc.size():
		(sc[si] as Dictionary)["dur"] = 9999.0    # keep the autotest scenario from ending the run
	main.set("_use_pad", false)          # autotest rides the test pad otherwise
	# --urban-dj: on the dirt jumper (Bike.MODELS[1]), and only the ride (no editor shots)
	var dj := "--urban-dj" in OS.get_cmdline_user_args()
	if dj:
		# the way a player gets here: riding the V10 with the replay recorder running, then
		# switching bikes in the Garage (the recorder holds the bike's rig parts)
		var b := main.get("bike") as Bike
		b.set_model(0)
		var rec: Node = main.get("replay")
		for i in 3:
			await tree.physics_frame
			rec.call("record", 0.1, null)
		b.set_model(1)
		for i in 3:
			await tree.physics_frame
			rec.call("record", 0.1, null)
		print("urban dj: switched bikes while recording, rig parts valid: %s" % b.replay_parts().all(func(n: Node3D) -> bool: return is_instance_valid(n)))
	main.call("_start_urban")
	for i in 90:
		await tree.process_frame
	shot.call("urban_ride.png")
	var spot: UrbanSpot = main.get("urban")
	var ed := spot.editor
	if dj:
		if "--dj-film" in OS.get_cmdline_user_args():
			await _film(main, shot)
			return
		await _roll(main, dir, shot, "dj_")
		await _side(main, shot)
		return
	ed.open()
	var views := [[Vector3(0, 0, -16), 0.0, -0.45, 30.0], [Vector3(-48, 0, 1), 1.2, -0.5, 26.0],
		[Vector3(5, 1, -22), 2.6, -0.35, 14.0], [Vector3(30, 0, 5), -0.6, -0.9, 80.0]]
	for v in views.size():
		var s: Array = views[v]
		ed.set("_focus", UrbanSpot.ORIGIN + (s[0] as Vector3))
		ed.set("_yaw", s[1])
		ed.set("_pitch", s[2])
		ed.set("_dist", s[3])
		ed.call("_place_cam")
		for i in 12:
			await tree.process_frame
		shot.call("urban_view_%d.png" % v)
	ed.call("_select", 1)
	for i in 6:
		await tree.process_frame
	shot.call("urban_select.png")
	ed.call("_arm_piece", "quarter")
	main.get_viewport().warp_mouse(main.get_viewport().get_visible_rect().size * Vector2(0.62, 0.6))
	for i in 8:
		await tree.process_frame
	shot.call("urban_place.png")
	ed.close()
	await _roll(main, dir, shot, "")


## Roll off the plaza's top toward the 6-stair at 7 m/s and watch it ride down.
static func _roll(main: Node, _dir: String, shot: Callable, tag: String) -> void:
	var tree := main.get_tree()
	var spot0: UrbanSpot = main.get("urban")
	var xf := spot0.start_xf()
	main.set("_editor_start", {"spawn": xf, "velocity": -xf.basis.z * 7.0})
	main.call("reset_bike")
	var bike: Node3D = main.get("bike")
	for k in 6:
		for i in 18:
			await tree.process_frame
		print("urban roll %d: pos %s  crashed %s" % [k, bike.global_position - UrbanSpot.ORIGIN, bike.get("is_crashed")])
		shot.call("%surban_roll_%d.png" % [tag, k])


## Stand the bike still on the plaza and look at it from close by: the rider's fit on it.
static func _side(main: Node, shot: Callable) -> void:
	var tree := main.get_tree()
	var spot: UrbanSpot = main.get("urban")
	var xf := spot.start_xf()
	main.set("_editor_start", {"spawn": xf, "velocity": Vector3.ZERO})
	main.call("reset_bike")
	for i in 90:
		await tree.process_frame
	var bike: Node3D = main.get("bike")
	var cam := Camera3D.new()
	cam.fov = 40.0
	main.add_child(cam)
	var b := bike.global_transform
	for v: Array in [["dj_side.png", Vector3(-3.2, 0.5, 0.0)], ["dj_front3q.png", Vector3(-2.0, 0.9, -2.4)], ["dj_rear3q.png", Vector3(2.2, 1.2, 2.2)]]:
		cam.global_position = b * (v[1] as Vector3)
		cam.look_at(b * Vector3(0, 0.35, 0), Vector3.UP)
		cam.make_current()
		for i in 6:
			await tree.process_frame
		shot.call(v[0])
	cam.queue_free()


## Side-on film of the stair drop: how the bike, fork and rider move on the landing.
static func _film(main: Node, shot: Callable) -> void:
	var tree := main.get_tree()
	var spot: UrbanSpot = main.get("urban")
	var xf := spot.start_xf()
	main.set("_editor_start", {"spawn": xf, "velocity": -xf.basis.z * 7.0})
	main.call("reset_bike")
	var bike: Node3D = main.get("bike")
	var cam := Camera3D.new()
	cam.fov = 45.0
	main.add_child(cam)
	cam.make_current()
	for f in 150:
		await tree.process_frame
		var b := bike.global_transform
		var side := b.basis.x.normalized()
		cam.global_position = b.origin - side * 3.0 + Vector3.UP * 0.4
		cam.look_at(b.origin + Vector3.UP * 0.3, Vector3.UP)
		if f >= 40 and f % 4 == 0:
			shot.call("film_%03d.png" % f)
	cam.queue_free()
