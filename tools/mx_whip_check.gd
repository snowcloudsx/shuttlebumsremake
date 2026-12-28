extends SceneTree
## The motocross bike's whips past flat (F3 > Ride > Motor): off they stay as they were; on, the bike goes past
## flat, comes back the way it went and lands straight if you let go in time.
##   Godot --headless --fixed-fps 60 --audio-driver Dummy --path . -s tools/mx_whip_check.gd [-- --trace] [--body]
var main: Node
var bike: Bike
var bad := 0
var why := ""
var a := OS.get_cmdline_user_args()


func _init() -> void:
	_go.call_deferred()


func _go() -> void:
	Account.ensure_loaded()
	Account.server = "http://127.0.0.1:9"        # (nothing goes out)
	Account.token = ""
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	# (by the clock: sped up, thousands of frames go by before it's loaded)
	var t0 := Time.get_ticks_msec()
	var frames := 0
	while Time.get_ticks_msec() - t0 < 60000:
		await process_frame
		frames += 1
		if main.get("hud"):
			main.hud.settings["start_house"] = false     # (straight to the menu, not in the house)
		if main.hud and main.hud._main and main.hud._main.visible and not LoadingScreen.up:
			main.hud._main.ride_pressed.emit()
			break
	print("MX WHIP     in after %d frames, %.1f s" % [frames, (Time.get_ticks_msec() - t0) / 1000.0])
	bike = main.bike
	var floor_ := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = Vector3(4000, 10, 4000)
	floor_.add_child(shape)
	floor_.collision_layer = 0xFFFFFFFF
	main.add_child(floor_)
	floor_.global_position = Vector3(0, -905, 0)
	for k in 5:
		await physics_frame
	t0 = Time.get_ticks_msec()
	while (paused or bike.freeze) and Time.get_ticks_msec() - t0 < 15000:
		await process_frame
	if paused or bike.freeze:
		print("MX WHIP CHECK: BAD, the ride never started (paused %s, frozen %s)" % [paused, bike.freeze])
		quit(1)
		return
	bike.set_model(BikeCatalog.index_of("varg"))
	main.set_physics_process(false)      # (it reads the keys into the bike)
	main.set_process(false)
	bike.body_beta = a.has("--body")
	bike.beta_whip = true
	bike.crashed.connect(func(w: String) -> void: why = w)
	if a.has("--again"):
		# the big jump over and over, let go early / late: how often it's ridden away
		var fell := {}
		for k in int(a[a.find("--again") + 1]):
			for past: float in [0.0, 60.0]:
				for hold: float in [0.0, 0.35, 0.7]:
					await _whip(past, 10.5, 1.0 if k % 2 == 0 else -1.0, hold)
					var key := "+%d, let go %.2f" % [past, hold]
					fell[key] = int(fell.get(key, 0)) + int(bike.is_crashed)
		print("MX WHIP AGAIN crashes: %s" % fell)
		quit()
		return
	for past: float in [0.0, 30.0, 60.0]:
		for vy: float in [4.5, 7.0, 10.5]:
			for side: float in [1.0, -1.0]:
				if side < 0.0 and (vy < 10.0 or past == 30.0):
					continue                                   # (to the left: the same, mirrored. The big one shows it)
				for hold: float in [0.35, 0.7, 9.0]:           # let go this far through the air (9: never)
					await _whip(past, vy, side, hold)
	# the same slider on a bicycle does nothing
	bike.set_model(0)
	await _whip(60.0, 7.0, 1.0, 0.7)
	print("MX WHIP CHECK: %s" % ("ALL OK" if bad == 0 else "%d BAD" % bad))
	quit(1 if bad else 0)


func _roll() -> float:
	return Progress._roll_of(bike.global_transform.basis)


func _whip(past: float, vy: float, side: float, hold: float) -> void:
	bike.whip_past = past
	bike.whip_speed = 0.5
	why = ""
	bike.reset_to(Transform3D(Basis(), Vector3(0, -899.0, 0)), Vector3(0, vy, -17.0))
	var hz := float(Engine.physics_ticks_per_second)
	var air := 2.0 * vy / 9.8
	var peak := 0.0
	var flat_at := -1.0
	var was := 0.0
	var full := 0.0              # the roll, unwrapped
	var spin := 0.0
	var ran_deep := false
	var land := INF
	var land_yaw := 0.0
	var land_nose := 0.0
	var line := ""
	var mx := not bike.moto.is_empty()
	for k in int((air + 1.6) * hz):
		var t := k / hz
		bike.in_whip = side if t > 0.1 and t < hold * air and land == INF else 0.0
		bike.in_rear_whip = 0.0
		await physics_frame
		if bike.is_crashed:
			break
		var r := _roll()
		full += wrapf(r - was, -180.0, 180.0)
		was = r
		ran_deep = ran_deep or bike._deep
		if land == INF:
			if absf(full) > absf(peak):
				peak = full
			if flat_at < 0.0 and absf(full) > 85.0:
				flat_at = t
			spin = maxf(spin, bike.angular_velocity.length())
			if t > 0.3 and bike.since_ground < 0.02:
				land = full
				land_yaw = rad_to_deg(bike.yaw_off)
				land_nose = rad_to_deg(asin(clampf(-bike.global_transform.basis.z.y, -1, 1)))
		if a.has("--trace") and k % int(hz / 10) == 0:
			line += "%.0f/%.0f/%.0f " % [full, rad_to_deg(bike.yaw_off), rad_to_deg(asin(clampf(-bike.global_transform.basis.z.y, -1, 1)))]
	var good := true
	if past == 0.0 or not mx:
		good = not ran_deep and absf(peak) < 95.0
	else:
		if vy > 10.0:
			good = absf(peak) > 90.0 + past * (0.75 if hold > 0.5 else 0.3) and absf(peak) < 90.0 + past + 12.0
		if hold < 1.0 and hold * air < air - 0.6:
			good = good and not bike.is_crashed and absf(land) < 25.0
		good = good and signf(peak) == side
	bad += int(not good)
	print("%s +%2.0f, %.1f s air, %s, let go %s: over %4.0f deg, flat at %5.2f s, lands %4.0f over / %4.0f across, nose %3.0f, turns %.1f rad/s%s" % ["ok " if good else "BAD", past, air,
		"right" if side > 0 else "left ", "%.2f s" % (hold * air) if hold < 1.0 else "never ", peak, flat_at, land, land_yaw, land_nose, spin, "  CRASHED: " + why if bike.is_crashed else ""])
	if line != "":
		print("    " + line)
