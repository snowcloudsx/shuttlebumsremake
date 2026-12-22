extends RefCounted
## Dev check of the motorbike's riding: `-- --autotest <dir> --tour --moto-tour [--ride a,b] [--on N]
## [--shots]` (with --realtime and a window: pictures of each ride, from the side and behind).
## Rides the last bike with a motor (--on: that one of the Garage's bikes instead) on the flat test ground and prints what it measured, to hold
## against the real bike's numbers: sag, launch, braking, top speed, wheelies, flicks, landings.

const RIDES := {
	# name: [seconds, spawn, m/s at the start]
	"sag": [3.0, "flat", 0.0], "launch": [7.0, "flat", 0.0], "launch10": [7.0, "flat", 0.0], "launch80": [7.0, "flat", 0.0],
	"top": [7.5, "flat", 40.0], "brake": [4.0, "flat", 16.7], "brake_front": [4.0, "flat", 16.7], "coast": [5.0, "flat", 13.9],
	"wheelie": [8.0, "flat", 5.0], "loop": [6.0, "flat", 5.0], "loop_brake": [6.0, "flat", 5.0],
	"carve_full": [8.0, "flat", 8.0], "carve30": [7.0, "flat", 8.3], "carve45": [7.0, "flat", 12.5], "carve65": [7.0, "flat", 18.0], "slide": [5.0, "flat", 11.0],
	"hop": [3.5, "flat", 8.0], "drop3": [9.0, "drop_3_flat", 12.0], "drop7": [9.0, "drop_7_flat", 12.0], "slope": [7.0, "drop_to_slope", 10.0],
	"rough": [7.0, "rough", 11.0], "rough55": [5.0, "rough", 15.3], "air_gas": [4.0, "flat", 10.0], "air_brake": [4.0, "flat", 10.0], "air_none": [4.0, "flat", 10.0], "air_whip": [4.0, "flat", 12.0]}

const SHOTS := {"launch": [1.35, 1.9, 3.5], "wheelie": [0.9, 2.2, 4.0], "carve45": [2.2, 3.9], "air_whip": [1.45, 1.75], "air_none": [1.6], "drop3": [6.55, 6.75], "slide": [1.6], "sag": [2.0], "rough": [2.0]}
static var _cam: Camera3D
static var _i := -1
static var _t := 0.0
static var _d := {}
static var _names := []
static var _pick := 0


static func step(m: Node, _tt: float, dt: float) -> void:
	var b: Bike = m.bike
	if _names.is_empty():
		var a := OS.get_cmdline_user_args()
		var at := a.find("--ride")
		_names = Array(a[at + 1].split(",")) if at >= 0 else RIDES.keys()
		for k in BikeCatalog.count():
			if BikeCatalog.at(k).has("moto"):
				_pick = k
		if a.has("--on"):
			_pick = int(a[a.find("--on") + 1])
		m._use_pad = true
		_next(m)
		return
	_t += dt
	var nm: String = _names[_i]
	var fwd := -b.global_basis.z
	var pitch := rad_to_deg(asin(clampf(fwd.y, -1.0, 1.0)))
	var kmh := b.fwd_speed * 3.6
	b.in_throttle = 0.0
	b.in_brake = 0.0
	b.in_brake_front = 0.0
	b.in_steer = 0.0
	b.in_pitch = 0.0
	b.in_whip = 0.0
	b.in_pop = false
	match nm.rstrip("0123456789") if not nm.begins_with("drop") else "drop":
		"launch":
			b.in_throttle = 1.0 if _t > 1.0 else 0.0
			for v: int in [30, 50, 80, 100]:
				if kmh >= v and not _d.has("0-%d" % v):
					_d["0-%d" % v] = "%.2fs" % (_t - 1.0)
			if _t > 1.3 and _t < 2.3:
				_d["g_first_s"] = snappedf(b.fwd_speed / (_t - 1.0) / 9.81, 0.01)
		"top":
			b.in_throttle = 1.0
		"brake":
			b.in_brake = 1.0
		"brake_front":
			b.in_brake_front = 1.0
			b.in_brake = 0.6
		"wheelie":
			b.in_pitch = 1.0 if _t > 0.6 else 0.0
			b.in_throttle = 0.0 if _t < 0.6 else (1.0 if pitch < 32.0 else 0.15)
		"loop", "loop_brake":
			b.in_pitch = 1.0 if _t > 0.6 else 0.0
			b.in_throttle = 1.0 if _t > 0.6 else 0.0
			if nm == "loop_brake" and pitch > 48.0:
				_d["hit"] = true
			if _d.has("hit"):
				b.in_throttle = 0.0
				b.in_pitch = 0.0
				b.in_brake = 1.0 if pitch > 25.0 else 0.0
		"carve":
			b.in_throttle = 0.5 if kmh < int(nm) + 0.0 or kmh < float(RIDES[nm][2]) * 3.6 else 0.0
			b.in_steer = (1.0 if fmod(_t, 3.0) < 1.5 else -1.0) if _t > 1.0 else 0.0
		"slide":
			b.in_steer = 1.0 if _t > 0.8 and _t < 3.0 else 0.0
			b.in_whip = b.in_steer
			b.in_brake = 1.0 if _t > 1.0 and _t < 1.8 else 0.0
			b.in_throttle = 0.8 if _t > 1.8 else 0.0
		"hop":
			b.in_pop = _t > 1.0 and _t < 1.4
		"rough":
			b.in_throttle = 0.5 if kmh < float(RIDES[nm][2]) * 3.6 else 0.0
		"drop":
			b.in_throttle = 0.35 if kmh < 44.0 and b.grounded[0] else 0.0
		"carve_full":
			b.in_throttle = 1.0
			b.in_steer = (1.0 if fmod(_t, 3.0) < 1.5 else -1.0) if _t > 2.0 else 0.0
		"slope":
			b.in_throttle = 0.4 if _t < 3.0 else 0.0
		"air_gas", "air_brake", "air_none", "air_whip":
			if _t >= 1.0 and _t - dt < 1.0:
				b.linear_velocity.y += 7.0
				_d["pitch0"] = snappedf(pitch, 0.1)
			b.in_throttle = 1.0 if nm == "air_gas" and _t > 1.4 and _t < 2.0 else 0.0
			b.in_brake = 1.0 if nm == "air_brake" and _t > 1.4 and _t < 2.0 else 0.0
			b.in_whip = 1.0 if nm == "air_whip" and _t > 1.1 and _t < 1.8 else 0.0
			if _t > 2.0 and not _d.has("pitch1s"):
				_d["pitch1s"] = snappedf(pitch, 0.1)
				_d["wheel_kmh"] = roundi(b._omega[0] * b.wheel_r * 3.6)
	for wi in 2:
		var x: float = b._hub_y[wi] + b.susp_down
		var k: String = ["rear", "fork"][wi]
		_d[k] = roundi(x * 1000.0)
		_d[k + "_most"] = maxi(int(_d.get(k + "_most", 0)), roundi(x * 1000.0))
	_d["lean"] = maxi(int(_d.get("lean", 0)), roundi(absf(rad_to_deg(b.lean)))) if not b.is_crashed else int(_d.get("lean", 0))
	_d["pitch_up"] = maxi(int(_d.get("pitch_up", 0)), roundi(pitch)) if not b.is_crashed else int(_d.get("pitch_up", 0))
	_d["pitch_dn"] = mini(int(_d.get("pitch_dn", 0)), roundi(pitch)) if not b.is_crashed else int(_d.get("pitch_dn", 0))
	_d["kmh_most"] = maxi(int(_d.get("kmh_most", 0)), roundi(kmh))
	if _d.has("air_s") and b.grounded[0] and b.grounded[1] and not _d.has("land_t"):
		_d["land_t"] = _t
	if _d.has("land_t") and _t > float(_d["land_t"]) + 0.35 and not b.is_crashed:
		# how it comes back up off a landing: the least travel in use after it (0: it sprang off the ground)
		_d["after"] = mini(int(_d.get("after", 999)), int(_d["rear"]))
	_d["load"] = snappedf(maxf(float(_d.get("load", 0.0)), b.motor_load), 0.01)
	if b.fwd_speed < 0.5 and _t > 0.5 and nm.begins_with("brake") and not _d.has("stop_m"):
		_d["stop_m"] = snappedf(b.global_position.distance_to(_d["from"]), 0.1)
		_d["stop_g"] = snappedf(pow(float(RIDES[nm][2]), 2.0) / 2.0 / float(_d["stop_m"]) / 9.81, 0.01)
	if not b.grounded[0] and not b.grounded[1]:
		_d["air_s"] = snappedf(float(_d.get("air_s", 0.0)) + dt, 0.001)
	elif not b.grounded[1]:
		_d["front_up_s"] = snappedf(float(_d.get("front_up_s", 0.0)) + dt, 0.001)
	if b.is_crashed and not _d.has("crash"):
		_d["crash"] = "%.2fs" % _t
	if OS.get_cmdline_user_args().has("--verbose") and fmod(_t, 0.15) < dt:
		print("    %-8s t=%.2f kmh=%5.1f pitch=%5.1f lean=%5.1f yaw=%5.1f rear=%3d fork=%3d gnd=%d%d load=%.2f drive=%d N" % [nm, _t, kmh, pitch, rad_to_deg(b.lean), rad_to_deg(b.yaw_off),
			_d["rear"], _d["fork"], int(b.grounded[0]), int(b.grounded[1]), b.motor_load, roundi(b._motor_f)])
	if OS.get_cmdline_user_args().has("--shots"):
		for s: float in SHOTS.get(nm, []):
			if _t >= s - 0.12 and _t < s + 0.04:
				if _cam == null:
					_cam = Camera3D.new()
					_cam.fov = 40.0
					m.add_child(_cam)
				m.hud.hide()
				_cam.make_current()
				var flat := Vector3(fwd.x, 0.0, fwd.z).normalized()
				var side := flat.cross(Vector3.UP)
				var n: int = (SHOTS[nm] as Array).find(s)
				_cam.global_position = b.global_position + side * 4.2 - flat * [0.0, 2.6, -2.2][n % 3] + Vector3.UP * 0.6 + b.linear_velocity * 0.012
				_cam.look_at(b.global_position + Vector3.UP * 0.35 + b.linear_velocity * 0.012)
			if _t >= s and _t - dt < s:
				m._save_shot.call_deferred("%s/moto_%s_%d.png" % [m._auto_dir, nm, (SHOTS[nm] as Array).find(s)])
	if _t >= float(RIDES[nm][0]):
		_d.erase("from")
		_d["kmh_end"] = roundi(kmh)
		_d["bottomed"] = b.bottom_outs
		print("MOTO %-11s %s" % [nm, str(_d).replace("\"", "")])
		_next(m)


static func _next(m: Node) -> void:
	_i += 1
	if _i >= _names.size():
		m.get_tree().quit()
		return
	var b: Bike = m.bike
	var nm: String = _names[_i]
	var r: Array = RIDES[nm]
	if b.model != _pick:
		b.set_model(_pick)
		b.susp_capacity = PackedFloat32Array([b.h_capacity, b.h_capacity])     # (as the game does with your look)
	if not b.moto.is_empty():
		b.motor_hp = {"launch10": 10.0, "launch80": 80.0}.get(nm, float(b.moto["hp"]))
		b.motor_regen = float(b.moto["regen"]) / 100.0
	b.brake_split = nm == "brake_front"
	b.real_spins = true
	var sp: Transform3D = m.test_world.spawns[r[1]]
	b.reset_to(sp, -sp.basis.z * float(r[2]))
	b.bottom_outs = 0
	_t = 0.0
	_d = {"from": sp.origin}
	if nm == "sag":
		print("MOTO %s: heft %.2f, rate rear %.1f fork %.1f N/mm at the top, own sag figures %d / %d mm" % [b.rig["name"], b.h_heft,
			b.susp_rate(0) / 1000.0, b.susp_rate(1) / 1000.0, roundi(b.susp_sag(0) * 1000.0), roundi(b.susp_sag(1) * 1000.0)])
