extends SceneTree
## Rides Ten Stitches from the gate to the finish with a simple rider that looks ahead, brakes for corners and steers
## for the line, and says how every section went: time, speeds, crashes (what and where), bottom-outs, time in the
## air, how rough it was. --human: a player instead of a machine: no speed limits but --speed (m/s), answers 0.12 s late,
## drifts up to 45 cm off the line and never shifts weight for a rock it "sees". With --alt it takes the optional lines; --from / --to ride one section again and again.
##   XDG_DATA_HOME=<empty folder> godot --headless --fixed-fps 60 --audio-driver Dummy --path . \
##     -s tools/ten_stitches/ride.gd -- [--bike v10] [--skill 1.0] [--alt name,name|all] [--from section] [--to section] [--runs 1] [--log file.csv]
var a := OS.get_cmdline_user_args()
var main: Node
var bike: Bike
var why := ""
var line := PackedVector3Array()      # (x, height, z) every ~0.5 m, with any optional lines spliced in
var at_s := PackedFloat32Array()      # the main line's metres at each point
var vmax := PackedFloat32Array()
var src: Dictionary
var skill := 1.0
var human := false
var top_speed := 8.0
var late_s := 0.12
var seed_ := 0


func _init() -> void:
	_go.call_deferred()


func _arg(k: String, d: String) -> String:
	return a[a.find(k) + 1] if a.has(k) and a.find(k) + 1 < a.size() else d


func start() -> bool:
	if not OS.get_user_data_dir().begins_with("/tmp") and not a.has("--real-profile"):
		print("set XDG_DATA_HOME to a test folder first")
		return false
	if a.has("--forest"):              # (perf.gd: the plain Forest map, to compare with)
		Projects.open_world(Terrain.Style.FOREST)
	else:
		Projects.open_stitches()
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	for k in 20000:
		await process_frame
		if main.hud:
			main.hud.settings["start_house"] = false
		if main.hud and main.hud._main and main.hud._main.visible and not LoadingScreen.up:
			main.hud._main.ride_pressed.emit()
			break
	bike = main.bike
	for k in 10:
		await physics_frame
	src = TenStitches.data()
	main.set_physics_process(false)
	bike.crashed.connect(func(w: String) -> void: why = w)
	return true


func build_line(alts: PackedStringArray) -> void:
	line.clear()
	at_s.clear()
	var base: PackedVector3Array = src["line"]
	var use := []
	for n: String in src.get("alts", {}):
		if alts.has(n) or alts.has("all"):
			use.append(src["alts"][n])
	use.sort_custom(func(p: Dictionary, q: Dictionary) -> bool: return p["s0"] < q["s0"])
	var s := 0.0
	var u := 0
	var push := PackedFloat32Array()       # an optional line's own speed (0 = the section's)
	while s < base.size() - 1.5:
		while u < use.size() and use[u]["s0"] < s - 0.6:
			u += 1                      # (starts inside one already taken)
		if u < use.size() and s >= use[u]["s0"]:
			var pts: PackedVector3Array = use[u]["pts"]
			for k in pts.size():
				line.append(pts[k])
				at_s.append(lerpf(use[u]["s0"], use[u]["s1"], k / float(pts.size() - 1)))
				push.append(use[u]["v"])
			s = use[u]["s1"] + 0.5
			u += 1
			continue
		line.append(base[int(s)].lerp(base[int(s) + 1], s - int(s)))
		at_s.append(s)
		push.append(0.0)
		s += 0.5
	var caps: Array = src.get("pace", []) if not a.has("--no-pace") and not human else []
	vmax.resize(line.size())
	for k in line.size():
		var i0 := maxi(k - 4, 0)
		var i1 := mini(k + 4, line.size() - 1)
		var p := _flat(line[k])
		var c := absf((p - _flat(line[i0])).angle_to(_flat(line[i1]) - p)) if k > 1 and k < line.size() - 2 else 0.0
		var ds := maxf(p.distance_to(_flat(line[i0])), 0.5)
		var v := sqrt(5.3 * skill / maxf(c / ds, 0.004))
		if push[k] > 0.0:
			v = minf(v, push[k])
		if human and at_s[k] > src["marks"]["slab"][0] - 6.0 and at_s[k] < src["marks"]["slab"][0] + 11.0:
			v = minf(v, 7.0 * skill)                  # (anyone slows down for the edge of a cliff)
		for e: Array in (caps if push[k] == 0.0 else []):
			if at_s[k] >= e[0] and at_s[k] <= e[1]:
				v = minf(v, float(e[2]) * lerpf(1.0, skill, 0.8))
		vmax[k] = minf(v, top_speed * skill if human and push[k] == 0.0 else 14.5 * skill)
	for k in range(line.size() - 2, -1, -1):
		var ds := line[k].distance_to(line[k + 1])
		var fall := (line[k].y - line[k + 1].y) / maxf(ds, 0.1)
		vmax[k] = minf(vmax[k], sqrt(vmax[k + 1] * vmax[k + 1] + 2.0 * maxf(4.6 - 9.0 * maxf(fall, 0.0), 1.0) * ds))


static func _flat(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)


func section(s: float) -> String:
	for n: String in src["marks"]:
		if s >= src["marks"][n][0] and s < src["marks"][n][1]:
			return n
	return "end"


func put(k: int, v: float) -> void:
	var p := line[k]
	var q := line[mini(k + 3, line.size() - 1)]
	var t: Terrain = main.terrain
	var f := Vector3(q.x - p.x, 0, q.z - p.z).normalized()
	_tops.clear()
	p.y = maxf(_top(p), maxf(_top(p + f * 0.6) , _top(p - f * 0.6)) - 0.2)
	bike.reset_to(Transform3D(Basis.looking_at(f, Vector3.UP), p + Vector3.UP * (bike.wheel_r * 0.0 + 0.12)), f * v)


var _tops := {}


## The highest thing to ride on at a point of the line (rock, wood or ground).
func _top(r: Vector3) -> float:
	if not _tops.has(r):
		var t: Terrain = main.terrain
		var g := t.get_height(r.x, r.z)
		var hit := bike.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(r.x, g + 1.6, r.z), Vector3(r.x, g - 1.0, r.z), 1))
		_tops[r] = hit.position.y if hit else g
	return _tops[r]


func _at_ground(r: Vector3) -> float:
	return (main.terrain as Terrain).get_height(r.x, r.z)


## One go from s0 to s1. Returns {time, crashes, rows, trace}
func ride(s0: float, s1: float, v0 := 0.0) -> Dictionary:
	var hz := float(Engine.physics_ticks_per_second)
	var k := 0
	while k < line.size() - 1 and at_s[k] < s0:
		k += 1
	put(k, v0)
	why = ""
	bike.bottom_outs = 0
	var out := {"time": 0.0, "crashes": [], "rows": {}, "trace": [], "stuck": 0}
	var still := 0.0
	var pop := 0.0
	var last_v := bike.linear_velocity
	var tick := 0
	var rate := 0.0
	var wide := 0.0
	var hv_last := Vector2(bike.linear_velocity.x, bike.linear_velocity.z)
	var late: Array[float] = []
	var drift := FastNoiseLite.new()
	drift.seed = 40 + seed_
	drift.frequency = 0.045
	while at_s[k] < s1 and out["time"] < 600.0:
		var pos := bike.global_position
		var here := _flat(pos)
		# nearest point of the line, never far back or ahead
		var best := INF
		var bk := k
		for j in range(maxi(k - 4, 0), mini(k + 14, line.size())):
			var dd := _flat(line[j]).distance_squared_to(here)
			if dd < best:
				best = dd
				bk = j
		k = bk
		if k >= line.size() - 3:
			break
		var v := Vector3(bike.linear_velocity.x, 0, bike.linear_velocity.z).length()
		var look := 1.8 + 0.38 * v if human else 1.4 + 0.27 * v
		var j := k
		var run := 0.0
		while j < line.size() - 1 and run < look:
			run += _flat(line[j]).distance_to(_flat(line[j + 1]))
			j += 1
		var aim := _flat(line[j])
		if human:
			var along := (_flat(line[mini(j + 1, line.size() - 1)]) - _flat(line[j - 1])).normalized()
			aim += Vector2(-along.y, along.x) * clampf(drift.get_noise_1d(at_s[j]) * 1.1, -0.45, 0.45)
		var to := aim - here
		var f3 := -bike.global_basis.z
		var f := Vector2(f3.x, f3.z).normalized()
		if v > 1.5:
			f = (f * 0.5 + Vector2(bike.linear_velocity.x, bike.linear_velocity.z) / v * 0.5).normalized()
		var err := f.angle_to(to)
		var kap := 2.0 * sin(clampf(err, -1.5, 1.5)) / maxf(to.length(), 0.5)
		# lean for the corner, then more or less of it until the bike turns as fast as the line asks
		var want_r := clampf(v * kap, -10.0 / maxf(v, 2.0), 10.0 / maxf(v, 2.0))
		var hv := Vector2(bike.linear_velocity.x, bike.linear_velocity.z)
		rate = lerpf(rate, (hv_last.angle_to(hv) * hz if hv.length() > 1.0 and hv_last.length() > 1.0 else 0.0), 0.25)
		hv_last = hv
		var want := vmax[mini(k + 1, vmax.size() - 1)]
		var off := sqrt(best)
		if off > 1.2:
			want = minf(want, 5.0)
		var ask := atan(v * want_r / 9.8) / 0.86 + (want_r - rate) * (0.16 if human else 0.30) + (err * 0.9 if v < 3.5 else 0.0)
		if human:
			late.append(ask)
			ask = late.pop_front() if late.size() > int(late_s * hz) else 0.0
			ask = lerpf(bike.in_steer, clampf(ask, -0.75, 0.75), 1.0 - exp(-14.0 / hz))        # a thumb on a stick, not a switch
		bike.in_steer = clampf(ask, -0.75, 0.75) if bike.since_ground < 0.12 else 0.0
		wide = move_toward(wide, 1.0 if absf(ask) > 0.8 else 0.0, 4.0 / hz)          # running wide: slow down rather than lean ever harder
		want = minf(want, lerpf(99.0, maxf(v * 0.8, 3.5), smoothstep(0.3, 1.0, wide)))
		bike.in_throttle = clampf((want - v) * 0.8, 0.0, 1.0) if v < want - 0.3 else 0.0
		bike.in_brake = clampf((v - want) * 0.45, 0.0, 0.85) if v > want + 0.4 else 0.0
		var fall := (line[k].y - line[mini(k + 6, line.size() - 1)].y) / 3.0
		# weight back where it's steep or about to drop, light on the front over a step up
		var step := 0.0
		for z in range(1, 4):
			step = 0.0 if human else maxf(step, _top(line[mini(k + z, line.size() - 1)]) - _top(line[mini(k + z - 1, line.size() - 1)]))
		bike.in_pitch = clampf(fall * 0.9 - 0.12, 0.0, 0.18 if human else 0.55) if bike.since_ground < 0.1 else 0.0
		var here_y := _top(line[mini(k + 1, line.size() - 1)])
		# the ground is about to fall away from under the front (a lip, a drop): pull, so it goes out level
		var gone := here_y + (here_y - _top(line[maxi(k - 1, 0)])) - _top(line[mini(k + 3, line.size() - 1)])
		if bike.since_ground < 0.1 and v > 3.0 and gone > (0.45 if human else 0.3):
			bike.in_pitch = clampf(gone * 1.4, 0.45, 0.8)
		if bike.since_ground < 0.1 and step > 0.09 and v < 9.0:
			bike.in_pitch = maxf(bike.in_pitch, 0.5)
		# keep the bike level with the ground: out of a nose-dive, down out of a wheelie, flat onto a landing
		var nose := rad_to_deg(asin(clampf(-bike.global_basis.z.y, -1.0, 1.0)))
		var turn := rad_to_deg(bike.angular_velocity.dot(bike.global_basis.x))
		if bike.since_ground < 0.1:
			var k0 := maxi(k - 1, 0)
			var k1 := mini(k + 3, line.size() - 1)
			var tilt := nose + turn * 0.12 - rad_to_deg(atan2(_top(line[k1]) - _top(line[k0]), _flat(line[k0]).distance_to(_flat(line[k1]))))
			if tilt < -12.0:
				bike.in_pitch = maxf(bike.in_pitch, clampf((-tilt - 12.0) / 15.0, 0.2, 0.9))
			elif tilt > 14.0:
				bike.in_pitch = -clampf((tilt - 14.0) / 15.0, 0.1, 0.8)
				bike.in_throttle *= 0.6
		else:
			var k0 := mini(k + int(v * 0.4), line.size() - 5)
			var land := rad_to_deg(atan2(line[k0 + 4].y - line[k0].y, _flat(line[k0]).distance_to(_flat(line[k0 + 4]))))
			bike.in_pitch = clampf((land + 4.0 - nose - turn * 0.15) / 30.0, -0.5, 0.6)
		pop = maxf(pop - 1.0 / hz, 0.0)
		bike.in_pop = false
		await physics_frame
		tick += 1
		out["time"] += 1.0 / hz
		var n := section(at_s[k])
		if not out["rows"].has(n):
			out["rows"][n] = {"t": 0.0, "v0": v, "max": 0.0, "min": 99.0, "air": 0.0, "off": 0.0, "g": 0.0, "crash": 0, "bo": 0, "bo0": bike.bottom_outs, "lean": 0.0, "hit": 0.0, "light": 0, "fight": 0.0, "n": 0, "v1": 0.0}
		var row: Dictionary = out["rows"][n]
		row["t"] += 1.0 / hz
		row["v1"] = v
		row["max"] = maxf(row["max"], v)
		row["min"] = minf(row["min"], v)
		row["air"] += 1.0 / hz if bike.since_ground > 0.08 else 0.0
		row["off"] = maxf(row["off"], off)
		row["lean"] = maxf(row["lean"], absf(rad_to_deg(bike.lean)))
		row["bo"] = bike.bottom_outs - row["bo0"]
		var acc := (bike.linear_velocity - last_v).length() * hz / 9.8
		last_v = bike.linear_velocity
		row["g"] += acc * acc
		row["hit"] = maxf(row["hit"], acc)
		row["n"] += 1
		if bike.contact_load[1] < 90.0 or not bike.grounded[1]:
			row["light"] += 1                  # no steering: the front tyre has nothing under it
		row["fight"] += absf(rate - want_r) if bike.since_ground < 0.1 else 0.0
		if a.has("--ticks") and at_s[k] > _arg("--ticks", "0").to_float():
			var xf := bike.global_transform
			var hf := xf * bike.hub_front
			var hr := xf * bike.hub_rear
			print("T %.1f v%.1f/%.1f F%.2f R%.2f fmat %s rmat %s load %d/%d g%d%d nose%.0f av%.1f pitch%.2f pop%s tq%.2f wb%.2f" % [at_s[k], v, bike.fwd_speed, hf.y - _at_ground(hf), hr.y - _at_ground(hr), bike.contact_material[1], bike.contact_material[0],
				bike.contact_load[1], bike.contact_load[0], int(bike.grounded[1]), int(bike.grounded[0]), rad_to_deg(asin(clampf(xf.basis.z.y * -1.0, -1.0, 1.0))), bike.angular_velocity.dot(xf.basis.x), bike.in_pitch, bike.in_pop, 0.0, 0.0])
		if tick % 6 == 0:
			(out["trace"] as Array).append([at_s[k], v, pos.y, off, acc, bike.contact_material[0], bike.contact_material[1], bike.since_ground, rad_to_deg(bike.lean), bike.in_brake, pos.x, pos.z, rad_to_deg(asin(clampf(-bike.global_basis.z.y, -1.0, 1.0))), bike.in_steer, bike.contact_load[0], bike.contact_load[1], bike.fwd_speed, bike.steer])
		still = still + 1.0 / hz if v < 0.6 and not bike.is_crashed and out["time"] > 3.0 else 0.0
		if bike.is_crashed or still > 2.5 or off > 6.0:
			var w := why if bike.is_crashed else ("stuck" if still > 2.5 else "left the trail")
			(out["crashes"] as Array).append("%s at %.1f (%s +%.1f) %.0f km/h, %.1f m off the line, on %s/%s" % [w, at_s[k], n, at_s[k] - src["marks"].get(n, [0])[0], v * 3.6, off, bike.contact_material[0], bike.contact_material[1]])
			row["crash"] += 1
			for q in int(0.4 * hz):
				await physics_frame
			var skip := at_s[k] + 6.0
			while k < line.size() - 4 and at_s[k] < skip:
				k += 1
			put(k, 3.0)
			why = ""
			still = 0.0
			last_v = bike.linear_velocity
			if (out["crashes"] as Array).size() > 25:
				break
	return out


func report(r: Dictionary) -> void:
	for n: String in r["rows"]:
		var w: Dictionary = r["rows"][n]
		var len_: float = src["marks"][n][1] - src["marks"][n][0] if src["marks"].has(n) else 0.0
		print("  %-10s %5.1f s  %4.0f km/h avg  %3.0f-%3.0f  air %4.1f s  rough %4.2f g  worst %4.1f g  lean %2.0f  off line %.1f m  bottomed %d  front light %2.0f%%  off course %.2f%s" % [n, w["t"], len_ / maxf(w["t"], 0.1) * 3.6, w["min"] * 3.6, w["max"] * 3.6,
			w["air"], sqrt(w["g"] / maxf(w["n"], 1)), w["hit"], w["lean"], w["off"], w["bo"], 100.0 * w["light"] / maxf(w["n"], 1), w["fight"] / maxf(w["n"], 1), "  CRASHES %d" % w["crash"] if w["crash"] else ""])
	for c: String in r["crashes"]:
		print("    ! ", c)


func _go() -> void:
	if not await start():
		quit(1)
		return
	skill = _arg("--skill", "1.0").to_float()
	human = a.has("--human")
	late_s = _arg("--late", "0.12").to_float()
	top_speed = _arg("--speed", "8.0").to_float()
	build_line(_arg("--alt", "").split(",", false))
	var L := float(src["length"])
	var s0 := float(src["marks"][_arg("--from", "gate")][0]) + _arg("--off", "0").to_float()
	var s1 := minf(float(src["marks"][_arg("--to", _arg("--from", "out"))][1]), L - 4.0)
	for id: String in _arg("--bike", "v10").split(","):
		bike.set_model(BikeCatalog.index_of(id))
		await physics_frame
		var runs := _arg("--runs", "1").to_int()
		for k in runs:
			seed_ = k
			if runs > 1:            # not the same ride every time: a little slower, a little faster
				skill = _arg("--skill", "1.0").to_float() * (1.0 + _arg("--spread", "0.06").to_float() * (k - (runs - 1) * 0.5))
				build_line(_arg("--alt", "").split(",", false))
			var t0 := Time.get_ticks_msec()
			var f0 := Engine.get_process_frames()
			var r := await ride(maxf(s0, 3.0), s1, _arg("--v0", "0").to_float())
			print("clock: started at %.1f s, ride took %.1f s for %.1f s, %d frames, physics %.2f ms, idle %.2f ms" % [t0 / 1000.0, (Time.get_ticks_msec() - t0) / 1000.0, r["time"], Engine.get_process_frames() - f0,
				Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0])
			var m := int(r["time"]) / 60
			print("RIDE %s skill %.2f%s: %d:%04.1f, %d crashes" % [id, skill, " alt " + _arg("--alt", "") if a.has("--alt") else "", m, r["time"] - m * 60, (r["crashes"] as Array).size()])
			report(r)
			if a.has("--log"):
				var f := FileAccess.open(_arg("--log", ""), FileAccess.WRITE)
				for t: Array in r["trace"]:
					f.store_line(",".join(t.map(func(x: Variant) -> String: return "%.3f" % x if x is float else str(x))))
				f.close()
	quit()
