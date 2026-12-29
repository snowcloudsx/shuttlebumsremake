extends SceneTree
## Fakie: rolling backwards, into it (180s, stalled on a climb) and out of it (half cabs, stopping):
## the feet, the camera, the steering and the points. In a scratch XDG_DATA_HOME:
## godot --headless --audio-driver Dummy --fixed-fps 120 --path . -s tools/fakie_check.gd
var main: Node
var bike: Bike
var hz := 0
var got: Array[String] = []
var bad := 0
var cranks := 0.0      # rad this ride, + = backwards
var turned := 0.0      # rad the path turned, + = left
var stick := false     # as with a controller: Consistent tricks reads the stick
var _intent := StickIntent.new()


func _initialize() -> void:
	_run.call_deferred()


func ok(good: bool, what: String) -> void:
	print("%s  %s" % ["ok  " if good else "BAD ", what])
	bad += int(not good)


func scored(word: String) -> bool:
	return got.any(func(n: String) -> bool: return n.contains(word))


func cam_off() -> float:
	var v := bike.linear_velocity
	return absf(rad_to_deg((main.cam._heading as Vector3).signed_angle_to(Vector3(v.x, 0, v.z).normalized(), Vector3.UP)))


func ride(v0: float, secs: float, f: Callable, at: Transform3D = main._test_pad) -> void:
	# (a controller being used on this computer changes these)
	bike.beta_whip = false
	bike.split_pitch = stick
	bike.steer_spins = stick
	bike.hard_turndowns = stick
	bike.stick_spin = 0
	_intent.clear()
	for k in ["in_steer", "in_throttle", "in_brake", "in_brake_front", "in_whip", "in_rear_whip", "in_pitch", "in_flip"]:
		bike.set(k, 0.0)
	bike.in_pop = false
	bike.in_tuck = false
	bike.reset_to(at, -at.basis.z * v0)
	main.cam.snap()
	main.cam._heading = -at.basis.z * (-1.0 if v0 < 0.0 else 1.0)
	got.clear()
	cranks = 0.0
	turned = 0.0
	var last := bike._crank
	var dir := Vector3.ZERO
	for i in int(secs * hz):
		f.call(float(i) / hz)
		if stick:
			_intent.step(bike, 1.0 / hz, false)
		await physics_frame
		await process_frame
		cranks += angle_difference(last, bike._crank)
		last = bike._crank
		var v := Vector3(bike.linear_velocity.x, 0, bike.linear_velocity.z)
		if v.length() > 1.0:
			if dir != Vector3.ZERO:
				turned += dir.signed_angle_to(v.normalized(), Vector3.UP)
			dir = v.normalized()


func up(at: float, t: float, v: float) -> void:
	if absf(t - at) < 0.5 / hz:
		bike.linear_velocity += Vector3.UP * v


func _run() -> void:
	Account.ensure_loaded()
	Account.server = "http://127.0.0.1:9"
	Account.token = ""
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 60000:
		await process_frame
		if main.get("hud"):
			main.hud.settings["start_house"] = false
		if main.get("hud") and main.hud._main and main.hud._main.visible and not LoadingScreen.up:
			main.hud._main.ride_pressed.emit()
			break
	while (paused or main.bike.freeze) and Time.get_ticks_msec() - t0 < 75000:
		await process_frame
	bike = main.bike
	main._make_test_pad()
	for k in 5:
		await physics_frame
	main.set_physics_process(false)
	main.set_process(false)
	hz = Engine.physics_ticks_per_second
	main.progress.score_tests = true
	main.progress.trick_landed.connect(func(i: Dictionary) -> void:
		if String(i.name) != "":
			got.append(String(i.name)))

	# riding it
	await ride(-7.0, 3.0, func(_t: float) -> void: pass)
	var slow := -bike.fwd_speed
	ok(bike.fakie and cranks > TAU, "the cranks turn backwards with the wheel (%.1f turns)" % (cranks / TAU))
	ok(cam_off() < 5.0, "the camera looks where it's going (%.0f deg off)" % cam_off())
	ok(bike.look_back and absf(rad_to_deg(bike._gaze_dir.signed_angle_to(-bike.global_basis.z, Vector3.UP))) > 90.0, "the rider looks back")
	await ride(-7.0, 3.0, func(_t: float) -> void: bike.in_throttle = 1.0)
	ok(bike.fakie and -bike.fwd_speed > slow + 0.7, "keeping up with the pedals keeps the speed (%.1f, else %.1f m/s)" % [-bike.fwd_speed, slow])
	ok(-bike.fwd_speed < 7.0, "but doesn't add any")
	for way in [-1.0, 1.0]:
		await ride(-7.0, 2.5, func(t: float) -> void: bike.in_steer = way * 0.7 if t > 0.5 else 0.0)
		ok(not bike.is_crashed and turned * way < -0.6, "steering %s goes that way on screen (%.0f deg)" % ["right" if way > 0.0 else "left", rad_to_deg(turned)])
	await ride(-7.0, 4.0, func(t: float) -> void:
		bike.in_brake = 1.0 if t > 0.5 and t < 2.2 else 0.0
		bike.in_throttle = 1.0 if t > 2.2 else 0.0)
	ok(not bike.fakie and bike.fwd_speed > 2.0 and cranks < 20.0, "brake to a stop, pedal off forwards (%.1f m/s)" % bike.fwd_speed)
	ok(cam_off() < 25.0, "and the camera's behind it again (%.0f deg off)" % cam_off())
	ok(scored("FAKIE"), "points for riding it: %s" % [got])

	# into it
	for pad in [false, true]:
		stick = pad
		var how := "stick," if pad else "keys,"
		for way in [-1.0, 1.0]:
			await ride(9.0, 3.0, func(t: float) -> void:
				up(0.5, t, 5.5)
				bike.in_steer = way if t > 0.52 and t < 1.7 and not bike.fakie else 0.0)
			ok(bike.fakie and not bike.is_crashed and scored("180 TO FAKIE"), "%s 180: %s" % [how, got])
			ok(cam_off() < 6.0, "the camera stayed on the way it's going (%.0f deg off)" % cam_off())
		await ride(7.0, 3.0, func(t: float) -> void:
			bike.in_pop = t > 1.0 and t < 1.3
			bike.in_steer = 1.0 if t > 1.31 and t < 2.2 and not bike.fakie else 0.0)
		ok(bike.fakie and scored("180 TO FAKIE") and -bike.fwd_speed > 4.0, "a 180 off a hop on the flat: %s, %.1f m/s" % [got, -bike.fwd_speed])
		await ride(9.0, 3.2, func(t: float) -> void:
			up(0.5, t, 8.2)
			bike.in_steer = 1.0 if t > 0.52 and t < 2.4 and bike.since_ground > 0.0 else 0.0)
		ok(not bike.fakie and scored("360"), "with the air for it, held is still a 360: %s" % [got])

		# out of it
		for way in [-1.0, 1.0]:
			await ride(-7.0, 3.5, func(t: float) -> void:
				bike.in_pop = t > 1.0 and t < 1.3
				bike.in_steer = way if t > 1.31 and t < 1.9 else 0.0)
			ok(not bike.fakie and bike.fwd_speed > 3.0 and scored("HALF CAB"), "%s half cab off a hop: %s, %.1f m/s" % [how, got, bike.fwd_speed])
		await ride(-8.0, 4.0, func(t: float) -> void:
			up(0.6, t, 11.0)
			bike.in_steer = 1.0 if t > 0.62 and t < 3.0 and bike.since_ground > 0.0 else 0.0)
		ok(bike.fakie and scored("FULL CAB"), "%s full cab: %s" % [how, got])
	stick = false
	await ride(-7.0, 2.5, func(t: float) -> void: bike.in_pop = t > 0.6 and t < 0.9)
	ok(bike.fakie and absf(rad_to_deg(bike.yaw_off)) < 6.0, "a hop stays backwards")
	await ride(-8.0, 3.0, func(t: float) -> void:
		up(0.7, t, 6.0)
		bike.in_whip = 1.0 if t > 0.75 and t < 1.3 else 0.0)
	ok(bike.fakie and scored("FAKIE RIGHT"), "a whip out of it: %s" % [got])

	# stalled facing up a hill
	var hill: Transform3D = main.test_world.spawns["descent"]
	var facing_up := Transform3D(hill.basis.rotated(hill.basis.y.normalized(), PI), hill.origin - hill.basis.z * 25.0)
	await ride(4.0, 4.0, func(_t: float) -> void: pass, facing_up)
	ok(bike.fakie and not bike.is_crashed and bike.fwd_speed < -2.5 and cam_off() < 45.0, "rolled back down it: %.1f m/s, camera %.0f deg off" % [bike.fwd_speed, cam_off()])
	await ride(-1.5, 2.0, func(_t: float) -> void: bike.in_throttle = 1.0)
	ok(not bike.fakie and bike.fwd_speed > 1.0, "a little roll back and the pedals drive it on (%.1f m/s)" % bike.fwd_speed)

	# in the helmet views, and on the motorbike
	for m in [ChaseCam.Mode.HELMET, ChaseCam.Mode.CHIN, ChaseCam.Mode.CLOSE, ChaseCam.Mode.HIGH]:
		main.cam.set_mode(m)
		await ride(-7.0, 1.6, func(_t: float) -> void: bike.in_throttle = 1.0)
		var look: Vector3 = -main.cam.global_basis.z
		var off := absf(rad_to_deg(Vector3(look.x, 0, look.z).signed_angle_to(bike.linear_velocity, Vector3.UP)))
		ok(off < 40.0, "%s looks where it's going (%.0f deg off)" % [ChaseCam.MODE_NAMES[m], off])
	main.cam.set_mode(ChaseCam.Mode.CHASE)
	bike.set_model(BikeCatalog.index_of("varg"))
	if not bike.moto.is_empty():
		await ride(-6.0, 3.0, func(t: float) -> void: bike.in_steer = 0.5 if t > 1.5 else 0.0)
		ok(bike.fakie and turned < -0.2 and not bike.is_crashed and cam_off() < 30.0, "the motorbike rolls backwards too (%.0f deg round)" % rad_to_deg(turned))
	print("FAKIE %s, %d bad" % ["OK" if bad == 0 else "FAILED", bad])
	OS.kill(OS.get_process_id())
