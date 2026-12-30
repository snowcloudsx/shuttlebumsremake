extends "res://tools/ride_check_base.gd"
## The gas while a motorbike rolls backwards: the rear wheel spins against the ground, throws dirt, stops the
## bike and hooks up; a little gas does it without a skid. On the flat pad and on a climb.
##   godot --headless --fixed-fps 120 --audio-driver Dummy --path . -s tools/mx_rollback_check.gd [-- --trace]      (XDG_DATA_HOME = a test folder)


## Rolling back at `back` m/s, then the gas. What it did in the next `s` seconds.
func roll(back: float, throttle: float, s := 3.0, turn := 0.0) -> Dictionary:
	main.reset_bike()
	gas(0.0)
	await secs(0.6)
	var fwd := -bike.global_basis.z
	fwd = Vector3(fwd.x, 0.0, fwd.z).normalized()
	bike.linear_velocity = -fwd * back
	await secs(0.25)
	var r := {"from": bike.fwd_speed, "stopped": -1.0, "spin": 0.0, "hooked": -1.0, "lean": 0.0, "nose": 0.0, "turned": 0.0,
		"dust": 0.0, "went": 0.0, "worst": 0.0}
	gas(throttle)
	if turn != 0.0:
		stick(turn)
	var at := bike.global_position
	for i in roundi(s * 120.0):
		await physics_frame
		var t := i / 120.0
		if r["stopped"] < 0.0 and bike.fwd_speed >= 0.0:
			r["stopped"] = t
		r["spin"] = maxf(r["spin"], bike.contact_spin.x)
		if r["stopped"] >= 0.0 and r["hooked"] < 0.0 and bike.contact_spin.x < 1.0:
			r["hooked"] = t
		r["lean"] = maxf(r["lean"], absf(rad_to_deg(bike.lean)))
		var nose := -bike.global_basis.z
		r["nose"] = maxf(r["nose"], rad_to_deg(asin(clampf(nose.y, -1.0, 1.0))))
		r["turned"] = maxf(r["turned"], rad_to_deg(absf(Vector2(nose.x, nose.z).angle_to(Vector2(fwd.x, fwd.z)))))
		r["went"] = minf(r["went"], (bike.global_position - at).dot(fwd))
		if a.has("--trace") and i % 12 == 0:
			print("    %.1f s  %5.1f m/s  wheel %5.1f m/s  spin %4.1f  nose %4.0f  turned %3.0f  drive %5.0f N%s" % [t, bike.fwd_speed, bike._omega[0] * bike.wheel_r,
				bike.contact_spin.x, rad_to_deg(asin(clampf(nose.y, -1.0, 1.0))), rad_to_deg(absf(Vector2(nose.x, nose.z).angle_to(Vector2(fwd.x, fwd.z)))), bike._motor_f, "  fakie" if bike.fakie else ""])
	r["end"] = bike.fwd_speed
	r["crashed"] = bike.is_crashed
	gas(0.0)
	stick(0.0)
	return r


func stick(x: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.axis = JOY_AXIS_LEFT_X
	e.axis_value = x
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func say(r: Dictionary) -> String:
	return "%.1f m/s back, stopped after %.2f s and %.1f m, spin %.1f m/s, hooked up %.2f s, %.1f m/s in the end, nose %.0f deg, turned %.0f%s" % [
		-r["from"], r["stopped"], -r["went"], r["spin"], r["hooked"], r["end"], r["nose"], r["turned"], ", CRASHED" if r["crashed"] else ""]


func _go() -> void:
	await start("crf")
	for id: String in ["crf", "ktm", "varg", "surron"]:
		use(id)
		await ticks(5)
		for back: float in [1.5, 4.0, 9.0]:
			var r := await roll(back, 1.0)
			ok("%s, %.0f back, flat out: stops and drives off" % [id, back], not r["crashed"] and r["stopped"] > 0.05 and r["stopped"] < 0.6 + back * 0.32 and r["end"] > 3.0, say(r))
			if back > 2.0:
				ok("%s, %.0f back, flat out: the wheel spins first, then hooks up" % [id, back], r["spin"] > 3.0 and r["hooked"] > r["stopped"] and r["hooked"] < r["stopped"] + 1.2)
		var soft := await roll(4.0, 0.3)
		ok("%s, a little gas: no skid, stops and pulls away" % id, not soft["crashed"] and soft["spin"] < 2.0 and soft["stopped"] > 0.0 and soft["stopped"] < 2.9 and soft["end"] > 0.0, say(soft))
		var none := await roll(4.0, 0.0)
		ok("%s, no gas: it rolls on back" % id, not none["crashed"] and none["stopped"] < 0.0 or none["stopped"] > 1.2, say(none))
		var turning := await roll(5.0, 1.0, 3.0, 0.6)
		ok("%s, steering as well: stays up" % id, not turning["crashed"] and turning["end"] > 3.0, say(turning))
	# stalled on a climb and rolling back down it
	var hill := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = Vector3(30, 2, 400)
	hill.add_child(shape)
	hill.collision_layer = 0xFFFFFFFF
	main.add_child(hill)
	for deg: float in [18.0, 28.0]:
		var tilt := Basis(Vector3.RIGHT, deg_to_rad(deg))        # (up it is -z)
		hill.global_transform = Transform3D(tilt, Vector3(0, -300, 0))
		for id: String in ["crf", "varg"]:
			use(id)
			await ticks(5)
			gas(0.0)
			bike.reset_to(Transform3D(tilt, Vector3(0, -300, 0) + tilt * Vector3(0, 1.0 + 0.62, 0)), Vector3.ZERO)
			await secs(1.1)
			var back: float = bike.fwd_speed
			var low := 0.0
			var spin := 0.0
			var nose := 0.0
			gas(1.0)
			for i in 360:
				await physics_frame
				low = minf(low, bike.fwd_speed)
				spin = maxf(spin, bike.contact_spin.x)
				nose = maxf(nose, rad_to_deg(asin(clampf(-bike.global_basis.z.y, -1.0, 1.0))))
			ok("%s, on a %.0f deg climb: stops rolling back and climbs" % [id, deg], back < -1.5 and bike.fwd_speed > 1.0 and not bike.is_crashed and nose < deg + 35.0,
				"%.1f m/s back, then %.1f m/s up it, spin %.1f, nose %.0f deg%s" % [-back, bike.fwd_speed, spin, nose, ", CRASHED" if bike.is_crashed else ""])
			gas(0.0)
	done("ROLLBACK CHECK")
