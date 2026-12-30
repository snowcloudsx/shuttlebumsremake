extends "res://tools/ride_check_base.gd"
## Leaning forwards up a steep climb has to go up it better than sitting neutral: from a run-up on the hill, from the
## flat into it, over the top; and it must leave a jump's lip alone. --table prints every slope instead.
##   godot --headless --fixed-fps 120 --audio-driver Dummy --path . -s tools/climb_check.gd [-- --bikes crf,v10] [--table]
## (XDG_DATA_HOME = a test folder. A real controller that's plugged in moves the sticks too: hide /dev/input.)
const AT := Vector3(0, -300, 0)
var hill: StaticBody3D
var extra: Array[StaticBody3D] = []


func slab(size: Vector3) -> StaticBody3D:
	var b := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = size
	b.add_child(shape)
	b.collision_layer = 0xFFFFFFFF
	main.add_child(b)
	return b


## Up a `deg` slope from `v` m/s with everything on and the body at `lean` (1: right forwards).
func climb(deg: float, v: float, lean: float, s := 3.0) -> Dictionary:
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(deg))        # (up it is -z)
	hill.global_transform = Transform3D(tilt, AT)
	gas(0.0)
	axis(JOY_AXIS_RIGHT_Y, 0.0)
	main.reset_bike()                 # (nothing left of the last one)
	await ticks(20)
	bike.reset_to(Transform3D(tilt, AT + tilt * Vector3(0, 1.62, 60)), -tilt.z * v)
	await ticks(12)
	bike.linear_velocity = -tilt.z * v
	gas(1.0)
	axis(JOY_AXIS_RIGHT_Y, -lean)
	var from := bike.global_position
	var r := {"nose": 0.0, "rear": 0.0, "down": 0.0}
	var n := roundi(s * 120.0)
	for i in n:
		await physics_frame
		r["nose"] = maxf(r["nose"], rad_to_deg(asin(clampf(-bike.global_basis.z.y, -1.0, 1.0))) - deg)
		r["rear"] += bike.contact_load.x / n
		if i >= 60:
			r["down"] += (1.0 if bike.grounded[0] else 0.0) / (n - 60)
	r["v"] = bike.fwd_speed
	r["far"] = (bike.global_position - from).dot(-tilt.z)
	r["crashed"] = bike.is_crashed
	return r


## Flat ground, then `deg` for `long` m, then flat again. Leaning from `lean_at` m before the foot of it (minus: on it).
func ridge(deg: float, long: float, v: float, lean: float, lean_at: float, s: float) -> Dictionary:
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(deg))
	hill.global_transform = Transform3D(tilt, AT + tilt * Vector3(0, -1, -long * 0.5))
	var top := tilt * Vector3(0, 0, -long)
	extra[0].global_position = AT + Vector3(0, -1, 100)
	extra[1].global_position = AT + top + Vector3(0, -1, -100)
	((hill.get_child(0) as CollisionShape3D).shape as BoxShape3D).size = Vector3(30, 2, long)
	gas(0.0)
	axis(JOY_AXIS_RIGHT_Y, 0.0)
	main.reset_bike()
	await ticks(20)
	bike.reset_to(Transform3D(Basis(), AT + Vector3(0, 0.62, 8)), Vector3(0, 0, -v))
	await ticks(12)
	bike.linear_velocity = Vector3(0, 0, -v)
	gas(1.0)
	var r := {"climb": 0.0, "time": s, "low": 0.0}
	for i in roundi(s * 120.0):
		await physics_frame
		var z := bike.global_position.z - AT.z
		if z < lean_at:
			axis(JOY_AXIS_RIGHT_Y, -lean)
		r["climb"] = maxf(r["climb"], bike._climb)
		if z < top.z - 1.0:
			r["time"] = minf(r["time"], i / 120.0)
			r["low"] = minf(r["low"], rad_to_deg(asin(clampf(-bike.global_basis.z.y, -1.0, 1.0))))
			if i / 120.0 > r["time"] + 0.7:
				break
	r["crashed"] = bike.is_crashed
	((hill.get_child(0) as CollisionShape3D).shape as BoxShape3D).size = Vector3(30, 2, 400)
	extra[0].global_position = AT + Vector3(0, -900, 0)
	extra[1].global_position = AT + Vector3(0, -900, 0)
	return r


func _go() -> void:
	var bikes := "crf,v10"
	for i in a.size():
		if a[i] == "--bikes":
			bikes = a[i + 1]
	await start(bikes.get_slice(",", 0))
	hill = slab(Vector3(30, 2, 400))
	for i in 2:
		extra.append(slab(Vector3(30, 2, 200)))
		extra[i].global_position = AT + Vector3(0, -900, 0)
	for id: String in bikes.split(","):
		use(id)
		await ticks(5)
		var moto := not bike.moto.is_empty()
		if a.has("--table"):
			for deg: float in ([0.0, 15.0, 25.0, 32.0, 38.0, 44.0, 50.0] if moto else [0.0, 8.0, 15.0, 22.0]):
				var line := "%-6s %2.0f deg:" % [id, deg]
				for lean: float in [1.0, 0.0]:
					var r := await climb(deg, 6.0, lean)
					line += "  %s %5.1f m/s %5.1f m nose %2.0f rear %4.0f N%s" % ["FWD" if lean > 0.0 else "mid", r["v"], r["far"], r["nose"], r["rear"], " CRASH" if r["crashed"] else ""]
				print(line)
			continue
		for deg: float in ([20.0, 38.0] if moto else [8.0, 20.0]):
			var mid := await climb(deg, 6.0, 0.0)
			var half := await climb(deg, 6.0, 0.5)
			var full := await climb(deg, 6.0, 1.0)
			ok("%s %2.0f deg: leaning forwards climbs better" % [id, deg], full["v"] > mid["v"] * (1.08 if moto else 1.02) and full["far"] > mid["far"] - 0.1 and not full["crashed"],
				"%.1f m/s, %.1f m (neutral %.1f, %.1f)" % [full["v"], full["far"], mid["v"], mid["far"]])
			ok("%s %2.0f deg: half way helps too" % [id, deg], half["v"] > mid["v"] - 0.1 and not half["crashed"], "%.1f m/s" % half["v"])
			ok("%s %2.0f deg: both wheels stay down" % [id, deg], full["down"] > 0.97 and full["nose"] < 8.0, "rear down %.0f %%, nose up %.0f deg" % [full["down"] * 100.0, full["nose"]])
		var steep := 26.0 if moto else 12.0
		var a0 := await ridge(steep, 22.0, 7.0, 0.0, 0.0, 7.0)
		var a1 := await ridge(steep, 22.0, 7.0, 1.0, -0.6, 7.0)
		var a2 := await ridge(steep, 22.0, 7.0, 1.0, 3.0, 7.0)
		ok("%s: from the flat, leaning once on it" % id, a1["time"] < a0["time"] + 0.05 and a1["time"] < 7.0 and not a1["crashed"], "top after %.2f s (neutral %.2f)" % [a1["time"], a0["time"]])
		ok("%s: already leaning on the way in" % id, a2["time"] < 7.0 and not a2["crashed"], "top after %.2f s" % a2["time"])
		ok("%s: over the top still leaning" % id, a1["low"] > -35.0 and not a1["crashed"], "nose down to %.0f deg" % a1["low"])
		var lip := await ridge(28.0, 3.2, 9.0, 1.0, -0.2, 2.0)
		ok("%s: a jump's lip is left alone" % id, lip["climb"] < 0.05, "%.2f" % lip["climb"])
	done("CLIMB CHECK")
