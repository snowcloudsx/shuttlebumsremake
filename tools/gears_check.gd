extends "res://tools/ride_check_base.gd"
## Gears by hand and sitting down, on the motorbikes.
##   godot --headless --fixed-fps 120 --audio-driver Dummy --path . -s tools/gears_check.gd        (XDG_DATA_HOME = a test folder)


## How high the hips are drawn over the bike's frame, m.
func hips() -> float:
	var s: RiderSkin = bike.rider.skin
	return (bike.global_transform.affine_inverse() * s.skeleton.global_transform * s.skeleton.get_bone_global_pose(maxi(s.skeleton.find_bone("Hips"), 0))).origin.y


func _go() -> void:
	await start("crf")
	ok("manual is the default", bool(main.hud.settings["manual_gears"]) and main.by_hand())
	ok("it starts in first", bike.engine.gear == 0)
	gas(1.0)
	var tops: Array[float] = []
	await secs(4.5)
	ok("stays in first on the limiter", bike.engine.gear == 0 and bike.engine.limiting > 0.5, "%.0f km/h, %.0f rpm" % [kmh(), bike.engine.rpm])
	tops.append(kmh())
	for g in range(1, bike.engine.gears.size()):
		await tap("up")
		ok("up into %d" % (g + 1), bike.engine.gear == g)
		await secs(4.0 + 1.5 * g)
		tops.append(kmh())
	ok("each gear goes faster", tops == tops.duplicate().filter(func(v: float) -> bool: return true) and tops[0] < tops[1] and tops[1] < tops[2] and tops[2] < tops[3],
		", ".join(tops.map(func(v: float) -> String: return "%.0f" % v)) + " km/h")
	await tap("up")
	ok("no sixth", bike.engine.gear == bike.engine.gears.size() - 1)
	gas(0.0)
	await tap("down")
	await tap("down")
	await tap("down")
	ok("won't go into a gear that's too low", bike.engine.gear >= 2, "gear %d at %.0f km/h" % [bike.engine.gear + 1, kmh()])
	ok("still up and rolling", not bike.is_crashed)
	# in the air
	main.reset_bike()
	await ticks(10)
	ok("reset puts it in first", bike.engine.gear == 0)
	bike.reset_to(main._test_pad, Vector3(0, 9.0, -14.0))
	await secs(0.5)
	var was: int = bike.engine.gear
	await tap("up")
	var up: int = bike.engine.gear
	await tap("down")
	ok("changes in the air", bike.since_ground > 0.3 and up == was + 1 and bike.engine.gear == was, "%d, %d, %d" % [was + 1, up + 1, bike.engine.gear + 1])
	await secs(2.5)
	ok("the camera stayed", main.cam.mode == 0)
	await tap("left")
	await ticks(4)
	ok("a tap of D-pad left is the camera", main.cam.mode == 1)
	main.cam.set_mode(0)
	main.hud.settings["cam_mode"] = 0
	# pulling away in fifth
	main.reset_bike()
	await ticks(10)
	for i in 4:
		await tap("up")
	gas(1.0)
	await secs(3.0)
	ok("bogs in fifth, but pulls away", kmh() > 6.0 and kmh() < 55.0 and bike.engine.gear == 4, "%.0f km/h after 3 s" % kmh())
	# by itself
	main.hud.settings["manual_gears"] = false
	main.reset_bike()
	await secs(6.0)
	ok("Automatic changes up by itself", bike.engine.gear >= 2, "gear %d, %.0f km/h" % [bike.engine.gear + 1, kmh()])
	gas(0.0)
	main.hud.settings["manual_gears"] = true
	# start flags: Reset held
	button("Y", true)
	await secs(0.2)
	ok("Reset is a reset", Vector2(bike.linear_velocity.x, bike.linear_velocity.z).length() < 1.0 and not main.start_wheel.is_open())
	await secs(0.5)
	ok("held, it's the start flags", main.start_wheel.is_open())
	axis(JOY_AXIS_LEFT_X, 0.0)
	for i in 40:
		await process_frame
	button("Y", false)
	for i in 5:
		await process_frame
	ok("let go in the middle: you stay", not main.start_wheel.is_open() and not paused)
	# sit
	for id: String in ["crf", "varg"]:
		use(id)
		bike.trick_slots[1] = 4             # (RB: a superman. The trick it comes with, the crankflip, isn't one for a motorbike)
		await secs(0.5)
		gas(0.5)
		if bike.engine:
			await tap("up")
		await secs(2.0)
		var high := hips()
		button("RB", true)
		await secs(0.6)
		ok(id + ": sits down", bike.sit > 0.95 and bike.trick == 0)
		var low := hips()
		print("       hips %.2f -> %.2f, com y %.3f" % [high, low, bike.center_of_mass.y])
		# a hop over a bump, still held: no trick
		bike.linear_velocity += Vector3(0, 1.6, 0)
		await secs(0.2)
		ok(id + ": a hop while sat down is no trick", bike.trick == 0 and bike.since_ground > 0.03, "air %.2f" % bike.since_ground)
		await secs(1.0)
		button("RB", false)
		await secs(0.5)
		ok(id + ": gets up", bike.sit < 0.05)
		# pressed in a real jump: the trick
		bike.linear_velocity += Vector3(0, 9.0, 0)
		await secs(0.3)
		button("RB", true)
		await ticks(4)
		ok(id + ": in a jump RB is still the trick", bike.trick != 0, str(bike.trick))
		button("RB", false)
		gas(0.0)
		await secs(2.5)
	use("v10")
	gas(1.0)
	button("RB", true)
	await secs(1.0)
	ok("no sitting on a bicycle", bike.sit == 0.0 and bike.engine == null)
	button("RB", false)
	await tap("up")
	await ticks(3)
	ok("there D-pad up is the camera", main.cam.mode == 1)
	done("GEARS CHECK")
