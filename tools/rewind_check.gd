extends "res://tools/ride_check_base.gd"
## Rewind: out of a ride, out of the air, out of a crash, on motorbikes and bicycles.
##   godot --headless --fixed-fps 120 --audio-driver Dummy --path . -s tools/rewind_check.gd        (XDG_DATA_HOME = a test folder)
var log_ := {}                     # frame -> [transform, velocity, spin, gear]
var trail: Array = []


func note() -> void:
	trail.append([bike.global_transform, bike.linear_velocity, bike.angular_velocity, bike.engine.gear if bike.engine else 0, bike.lean, bike.since_ground])


## How far the bike is from anything it did (m, m/s, rad/s) at the nearest moment.
func off() -> Array:
	var best := []
	for t: Array in trail:
		var d: float = (t[0] as Transform3D).origin.distance_to(bike.global_position)
		if best.is_empty() or d < best[0]:
			best = [d, (t[1] as Vector3).distance_to(bike.linear_velocity), (t[2] as Vector3).distance_to(bike.angular_velocity),
				rad_to_deg(Quaternion((t[0] as Transform3D).basis.orthonormalized()).angle_to(Quaternion(bike.global_basis.orthonormalized()))), t[3]]
	return best


func ride(s: float) -> void:
	for i in roundi(s * 120.0):
		await physics_frame
		note()


## Holds the button for `s`, lets go, and waits until it's riding again. Returns s from pressing to riding.
func go_back(s: float) -> float:
	button("left", true)
	var t := 0.0
	while not main.rewind.active() and t < 1.0:
		await process_frame
		if not main.rewind.active():
			note()
		t += 1.0 / 120.0
	var opened: bool = main.rewind.active()
	while t < s:
		await process_frame
		t += 1.0 / 120.0
	button("left", false)
	while main.rewind.active() and t < 12.0:
		await process_frame
		t += 1.0 / 120.0
	return t if opened else -1.0


func near(what: String, limit := 1.0) -> void:
	var o := off()
	ok(what, o[0] < 0.06 * limit and o[1] < 0.5 * limit and o[2] < 0.6 * limit and o[3] < 3.0 * limit and (bike.engine == null or o[4] == bike.engine.gear),
		"%.3f m, %.2f m/s, %.2f rad/s, %.1f deg, gear %d" % o)


func _go() -> void:
	await start("crf")
	for id: String in (a[a.find("--bike") + 1] if a.has("--bike") else "crf,varg,v10").split(","):
		print(id)
		use(id)
		trail.clear()
		await ride(0.3)
		ok("nothing to go back to right after a reset", not main.can_rewind())
		gas(1.0)
		await ride(1.5)
		if bike.engine:
			await tap("up")
		await ride(1.5)
		steer(0.7)
		await ride(1.6)
		steer(-0.6)
		await ride(1.4)
		var end := bike.global_position
		var frames: int = main.replay._runs.size()
		var t := await go_back(1.0)
		ok("rewinds", t > 0.0, "%.1f s from pressing it to riding" % t)
		await physics_frame
		near("riding: as it was")
		ok("went back a way", bike.global_position.distance_to(end) > bike.speed * 1.0, "%.0f m" % bike.global_position.distance_to(end))
		ok("the game runs, the clip before it is kept", not paused and main.replay._runs.size() >= frames)
		steer(0.0)
		var v := bike.speed
		await secs(1.0)
		ok("rides on", not bike.is_crashed and bike.speed > v * 0.8, "%.0f -> %.0f km/h" % [v * 3.6, kmh()])
		# out of the air
		trail.clear()
		await ride(0.6)
		bike.linear_velocity += Vector3(0, 9.5, 0)
		await ride(0.3)
		steer(0.5)
		await ride(0.9)
		await go_back(0.5)
		await physics_frame
		near("in the air: as it was", 1.5)
		ok("in the air", bike.since_ground > 0.08 or bike.grounded[0] or bike.grounded[1], "%.2f s off the ground" % bike.since_ground)
		steer(0.0)
		await secs(2.5)
		if bike.is_crashed:
			main.reset_bike()
		# a crash
		gas(0.8)
		trail.clear()
		await ride(2.0)
		bike._do_crash("Test")
		await secs(1.2)
		ok("crashed", bike.is_crashed and main.ragdoll != null and main.can_rewind())
		var c := await go_back(0.25)
		await physics_frame
		near("after a crash, just a touch: riding before it")
		ok("back on the bike", not bike.is_crashed and main.ragdoll == null and bike.rider.visible and main.hud._crash.text == "" and main.cam.crash_focus == null, "%.1f s" % c)
		await secs(1.0)
		ok("rides on after it", not bike.is_crashed and kmh() > 10.0, "%.0f km/h" % kmh())
		# never mind
		bike._do_crash("Test two")
		await secs(0.8)
		button("left", true)
		for i in 60:
			await process_frame
		await tap("B")
		button("left", false)
		ok("B in a crash: back to it", bike.is_crashed and not main.rewind.active() and not paused and main.hud._crash.text == "TEST TWO" and main.ragdoll.visible and not bike.rider.visible)
		main.reset_bike()
		gas(0.0)
		await secs(0.3)
		ok("a reset starts the tape afresh", main.rewind._tape.size() < 12)
	# what it costs
	gas(0.6)
	use("crf")
	await secs(1.0)
	var t0 := Time.get_ticks_usec()
	for i in 200:
		bike.keep_ride()
	print("  keeping a moment: %.3f ms, %d values" % [(Time.get_ticks_usec() - t0) / 200000.0, Bike.ride_names(bike).size()])
	done("REWIND CHECK")
