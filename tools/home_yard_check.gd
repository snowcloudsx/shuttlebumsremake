extends SceneTree
## Home, the yard you ride in (home_yard.gd): getting on and off the bike, R, the road out, a bot round the pump
## track and the loop on a bicycle and the motocross bike, the barn, the fence, the ball, the trampoline, the cows.
##   Godot --headless --fixed-fps 60 --audio-driver Dummy --path . -s tools/home_yard_check.gd [-- --only pump,loop] [--trace]
var main: Node
var h: House
var y: HomeYard
var b: Bike
var w: Walker
var bad := 0
var a := OS.get_cmdline_user_args()
var crashes := 0
var why := ""


func _init() -> void:
	_go.call_deferred()


func ok(what: String, good: bool, more := "") -> void:
	print("%s  %s  %s" % ["ok  " if good else "BAD ", what, more])
	bad += int(not good)


func want(part: String) -> bool:
	return not a.has("--only") or a[a.find("--only") + 1].split(",").has(part)


func wait(n: int) -> void:
	for k in n:
		await physics_frame


func press(act: String, v: float) -> void:
	if v > 0.01:
		Input.action_press(act, clampf(v, 0.0, 1.0))
	else:
		Input.action_release(act)


func let_go() -> void:
	for act in ["throttle", "brake", "steer_left", "steer_right", "lean_forward", "lean_back", "pop"]:
		Input.action_release(act)


func at() -> Vector3:
	return h.to_local(b.global_position)


## Steer for a point (house space) at about `v` m/s.
func steer_for(p: Vector3, v: float) -> void:
	var to := p - at()
	var f := h.global_basis.inverse() * -b.global_basis.z
	var err := wrapf(atan2(to.x, to.z) - atan2(f.x, f.z), -PI, PI)      # (+: to the left)
	press("steer_left", err * 1.7)
	press("steer_right", -err * 1.7)
	press("throttle", clampf((v - b.fwd_speed) * 0.8, 0.0, 1.0))
	press("brake", clampf((b.fwd_speed - v - 1.2) * 0.5, 0.0, 1.0))


## Round a track once from `from` m along it; returns the lap's time (or -1).
## pop: loads up before each jump and springs off its lip, as you would.
func ride_track(key: String, from: float, v: Callable, most: float, pop := false) -> float:
	var t: Dictionary = {}
	for e in y.tracks:
		if e["key"] == key:
			t = e
	main._ride_home(h.global_transform * y.track_xf(key, from))
	crashes = 0
	y.lap = {}
	var laps := []
	var prev := 0.0
	var top := 0.0
	var far := 0.0
	for k in int(most * Engine.physics_ticks_per_second):
		var i := int(t["i"])
		if i < 0:
			i = int(y._near(t, at())[0])
		var s := i * HomeYard.STEP
		var look := clampf(b.fwd_speed * 0.55, 2.2, 6.0)
		steer_for(y.mid(t, i + roundi(look / HomeYard.STEP)), v.call(s))
		if pop:
			var load := false
			for j in y.jumps:
				load = load or (s > float(j["lip"]) - 6.0 and s < float(j["lip"]) - 0.7)
			press("pop", 1.0 if load else 0.0)
		await physics_frame
		top = maxf(top, b.fwd_speed)
		if not y._land.is_empty() and float(y._land["t"]) > 0.49:
			print("    s %.0f: jump of %.1f m, landed at %.0f" % [y._land["from"], y._land["d"], y._land["to"]])
		if not y.lap.is_empty():
			if float(y.lap["t"]) < prev:
				laps.append(prev)
				if laps.size() == 1:
					break
			prev = float(y.lap["t"])
		if a.has("--trace") and k % 30 == 0:
			print("    s %.0f  %s  %.1f m/s  air %.2f  lap %.2f" % [s, at().snapped(Vector3.ONE * 0.1), b.fwd_speed, b.since_ground, prev])
		if b.is_crashed:
			print("    crashed (%s) at s %.0f, %s, %.1f m/s" % [why, s, at().snapped(Vector3.ONE * 0.1), b.fwd_speed])
			break
	let_go()
	print("    %s: top %.1f m/s, lap %s" % [key, top, laps])
	return laps[0] if laps.size() > 0 else -1.0


func _go() -> void:
	Account.ensure_loaded()
	Account.server = "http://127.0.0.1:9"        # (nothing goes out)
	Account.token = ""
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 60000:
		await process_frame
		if main.get("house") and main.house.active and not LoadingScreen.up:
			break
	h = main.house
	y = h.yard
	b = main.bike
	w = h.walker
	b.crashed.connect(func(r: String) -> void: why = r)
	if main.hud._input_ask:
		main.hud._input_ask.hide()
	await wait(30)
	ok("you start at home, on foot, by the bike", main.in_house() and b.freeze and w.is_on_floor() and h.to_local(w.global_position).distance_to(h.parked.origin) < 3.0,
		"you %s, bike %s" % [h.to_local(w.global_position).snapped(Vector3.ONE * 0.1), h.parked.origin])
	if want("on"):
		await _on_and_off()
	var was: int = b.model
	for mx in [false, true]:
		var name := "motocross" if mx else "bicycle"
		b.set_model(BikeCatalog.index_of("varg") if mx else (was if b.moto.is_empty() else 0))
		if want("pump"):
			var t := await ride_track("pump", 0.0, func(_s: float) -> float: return 6.2 if not mx else 5.6, 45.0)
			ok("%s: a lap of the pump track" % name, t > 5.0, "%.2f s" % t)
		if want("loop"):
			y.done.erase("jumps")
			var t := await ride_track("loop", 11.6, func(s: float) -> float: return (9.8 if s < 88.0 else 8.5) if not mx else (10.5 if s < 88.0 else (10.0 if s < 146.0 else (13.5 if s < 185.0 else 9.0))), 80.0, not mx)
			ok("%s: a lap of the loop" % name, t > 10.0, "%.2f s, best jump %.1f m, all three cleared: %s" % [t, y.best_air, y.done.has("jumps")])
			ok("%s: the three jumps can be cleared in a row" % name, y.done.has("jumps"), "lips at %s" % [y.jumps.map(func(j: Dictionary) -> String: return "%.1f-%.1f" % [j["lip"], j["land"]])])
	b.set_model(was)
	if want("barn"):
		main._ride_home(h.global_transform * Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(50.0, HouseBuild.LAWN, 15.4)))
		var top := 0.0
		var hit := false
		for k in 120 * 7:
			steer_for(Vector3(82.0, 0, 15.4), 7.5 if k < 120 * 5 else 0.0)
			await physics_frame
			top = maxf(top, at().y)
			hit = hit or y.done.has("barn")
		let_go()
		ok("the barn: in, up the quarter", hit and at().x > 53.0 and at().x < 76.0, "up to %.1f m, ended at %s" % [top, at().snapped(Vector3.ONE * 0.1)])
	if want("fence"):
		b.set_model(BikeCatalog.index_of("varg"))
		var out := 0.0
		for dir: Vector3 in [Vector3(-1, 0, -0.4), Vector3(0.2, 0, 1), Vector3(1, 0, -0.3)]:
			dir = dir.normalized()
			var p := Vector3(0, 0, 4) + dir * 84.0
			p.y = HouseBuild.LAWN + HouseBuild.ground(p.x, p.z) + 0.1
			main._ride_home(h.global_transform * Transform3D(Basis.looking_at(dir), p))
			b.linear_velocity = dir * 22.0
			for k in 120 * 4:
				press("throttle", 1.0)
				await physics_frame
				out = maxf(out, Vector2(at().x, at().z - 4.0).length())
		let_go()
		ok("the fence holds at full speed", out < HomeYard.EDGE + 1.0 and at().y > -6.0, "furthest %.1f m of %.0f" % [out, HomeYard.EDGE])
		b.set_model(was)
	if want("cow"):
		y.done.erase("cow")
		var c: Dictionary = h.cows[0]
		var n: Node3D = c["n"]
		var from := n.position
		var p := from + Vector3(9, 0, 0)
		p.y = HouseBuild.LAWN + HouseBuild.ground(p.x, p.z) + 0.1
		main._ride_home(h.global_transform * Transform3D(Basis(Vector3.UP, PI * 0.5), p))
		for k in 120 * 4:
			steer_for(from, 5.0)
			await physics_frame
		let_go()
		await wait(120 * 4)
		ok("a cow runs off, and settles again", y.done.has("cow") and n.position.distance_to(from) > 3.0 and float(c["run"]) <= 0.0, "ran %.1f m" % n.position.distance_to(from))
	if want("foot"):
		await _foot()
	if want("crash"):
		await _crash_and_leave()
	if want("rack"):
		await _rack_check()
	if want("arch"):
		main._ride_home(h.global_transform * Transform3D(y.arch.basis, y.arch * Vector3(0, 0.1, 6.0)))
		for k in 120 * 6:
			steer_for(y.arch * Vector3(0, 0, -6.0), 5.0)
			await physics_frame
			if not main.at_home():
				break
		let_go()
		await wait(30)
		ok("through the arch: out on the map", not main.at_home() and not b.freeze and b.global_position.z > -1000.0 and b.rider.visible and not main.hud.on_foot and not main.cam.walls, str(b.global_position.snapped(Vector3.ONE)))
		main._enter_house()
		await wait(20)
		ok("and home again", main.in_house() and b.freeze and not b.rider.visible and w.is_on_floor(), str(h.to_local(w.global_position).snapped(Vector3.ONE * 0.1)))
	print("HOME YARD: %s" % ("ALL OK" if bad == 0 else "%d BAD" % bad))
	OS.kill(OS.get_process_id())


func _key(code: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.keycode = code
		e.pressed = down
		Input.parse_input_event(e)
		await process_frame
		await process_frame


func _on_and_off() -> void:
	var p := h.parked.origin
	var here := h.to_local(w.global_position)
	w.yaw = atan2(-(p - here).x, -(p - here).z)
	h.set_control(true)
	h._find_target()
	ok("the bike offers both: ride here, or the map", h.target.get("use", "") == "home" and h.target.get("use2", "") == "ride", str(h.target.get("label", "nothing")))
	h.interact()
	await wait(60)
	ok("on the bike, still at home", main.at_home() and not main.in_house() and not b.freeze and b.rider.visible and not w.visible and main.net.walker == null and b.grounded == [true, true],
		"at %s, %.2f m/s, up %.2f" % [at().snapped(Vector3.ONE * 0.1), b.speed, b.global_basis.y.y])
	for k in 240:
		steer_for(Vector3(4.4, 0, 30.0), 6.0)
		await physics_frame
	ok("it rides", at().z > 14.0, "%.1f m/s at %s" % [b.fwd_speed, at().snapped(Vector3.ONE * 0.1)])
	ok("no getting off while it's moving", not h.can_get_off())
	for k in 240:
		press("throttle", 0.0)
		press("brake", 1.0)
		await physics_frame
	let_go()
	var left := at()
	await wait(20)
	h._update_ui(0.1)
	await _key(KEY_E)
	await wait(20)
	var beside := h.to_local(w.global_position)
	ok("E: off it, where you stopped", main.in_house() and b.freeze and h.parked.origin.distance_to(Vector3(left.x, h.parked.origin.y, left.z)) < 1.5 and beside.distance_to(h.parked.origin) < 2.0 and w.is_on_floor(),
		"bike %s, you %s" % [h.parked.origin.snapped(Vector3.ONE * 0.1), beside.snapped(Vector3.ONE * 0.1)])
	ok("it stands up straight on its stand", b.global_basis.y.y > 0.95 and absf(b.global_position.y - h.global_position.y - HouseBuild.LAWN - b.wheel_r - float(b.rig["down"])) < 0.12, "up %.3f" % b.global_basis.y.y)
	var d := h.parked.origin - beside
	w.yaw = atan2(-d.x, -d.z)
	h._find_target()
	ok("and it's there to get back on", h.target.get("use", "") == "home", str(h.target.get("label", "nothing")))
	h.interact()
	await wait(30)
	# R puts you at the nearest start
	main._ride_home(h.restart_xf())
	await wait(20)
	ok("R: put back near by, still home", main.at_home() and h.riding and not b.freeze, str(at().snapped(Vector3.ONE * 0.1)))
	# out of the work stand
	main._get_off_home()
	b.global_transform = h.stand_bike(b)
	main._ride_home()
	await wait(40)
	var inside := at()
	for k in 300:
		steer_for(Vector3(4.4, 0, 12.0), 4.0)
		await physics_frame
	let_go()
	ok("out of the stand and through the workshop door", not b.is_crashed and at().z > 6.5, "from %s to %s" % [inside.snapped(Vector3.ONE * 0.1), at().snapped(Vector3.ONE * 0.1)])


func _press(action: String) -> void:
	for down in [true, false]:
		var e := InputEventAction.new()
		e.action = action
		e.pressed = down
		Input.parse_input_event(e)
		await process_frame
		await process_frame


## A crash into the barn, R, and every way out of the yard with R after it.
func _crash_and_leave() -> void:
	main._ride_home(h.global_transform * Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(40.0, HouseBuild.LAWN + 0.1, 8.0)))
	b.linear_velocity = Vector3(16, 0, 0)
	for k in 300:
		press("throttle", 1.0)
		await physics_frame
		if b.is_crashed:
			break
	let_go()
	var hit := at()
	ok("into the barn wall at speed: that's a crash", b.is_crashed and hit.x < 52.8, "%s at %s" % [why, hit.snapped(Vector3.ONE * 0.1)])
	await wait(200)
	ok("no getting off it lying down", not h.can_get_off() and main.at_home())
	await _press("reset")
	await wait(30)
	ok("R: back on it, still home", not b.is_crashed and h.riding and at().y > -0.4 and not b.freeze, str(at().snapped(Vector3.ONE * 0.1)))
	for way in ["map", "wheel", "menu", "ride"]:
		if not main.at_home():
			main._enter_house()
			await wait(10)
		main._ride_home()
		await wait(20)
		match way:
			"map":
				main.open_trail_map()
				await wait(5)
				main.trail_map.ride_to.emit(Transform3D(Basis(), Vector3(0, main.terrain.get_height(0, 0) + 1.0, 0)))
			"wheel":
				var es: Array = main._start_entries()
				main._on_start_picked(es[0])
			"menu":
				main._show_main_menu()
				await wait(10)
				main.hud.leave_main_menu()
				main._start_ride(false)
			"ride":
				main._start_ride(false)
		await wait(40)
		var left: bool = not main.at_home() and not h.visible and not main.hud.home_ride and not main.cam.walls and b.global_position.z > -2000.0
		await _press("reset")
		await wait(40)
		ok("out by the %s, and R stays out there" % way, left and not main.at_home() and b.global_position.z > -2000.0 and not b.freeze, "%s, menu open %s" % [b.global_position.snapped(Vector3.ONE), main.hud.is_menu_open()])


## Every bike in the workshop's rack: up to it, onto it, out of the door; the one you had is in its place.
func _rack_check() -> void:
	if not main.in_house() and not main.at_home():
		main._enter_house()                 # (the ways out leave you on the map)
		await wait(20)
	ok("the rack holds the bikes you're not on", h._rack.size() == mini(House.RACK, BikeCatalog.count() - 1), "%d of them" % h._rack.size())
	var was_look: Dictionary = GarageLook.get_look().duplicate()
	for slot in h._rack.size():
		if h.riding:
			b.linear_velocity = Vector3.ZERO
			main._get_off_home()
		var had := b.model
		var e: Dictionary = h._rack[slot]
		var i: int = e["model"]
		var p := h.to_global(House.rack_xf(slot) * Vector3(0, 0.1, 1.55))
		w.place(Transform3D(Basis(), p))
		await wait(10)
		var to: Vector3 = (e["thing"]["at"] as Vector3) - h.to_local(w.global_position)
		w.yaw = atan2(-to.x, -to.z)
		h.set_control(true)
		h._find_target()
		var got := str(h.target.get("label", "nothing"))
		h.interact()
		await wait(60)
		var on := b.model == i and h.riding and not b.freeze and not b.is_crashed
		var out := false
		for k in 120 * 6:
			steer_for(Vector3(4.4, 0, 12.0) if at().z < 10.0 else Vector3(4.4, 0, 20.0), 4.0)
			await physics_frame
			if at().z > 8.0:
				out = true
				break
		let_go()
		var n: Node3D = e["n"]
		var low := INF
		for mi: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false):
			if mi.mesh:
				low = minf(low, (n.global_transform.affine_inverse() * mi.global_transform * mi.mesh.get_aabb()).position.y + n.position.y)
		ok("rack %d: %s" % [slot + 1, got], on and out and int(e["model"]) == had and low > -0.06 and low < 0.1, "yours went back in its place: %s, wheels %.2f m off the floor" % [int(e["model"]) == had, low])
	GarageLook.get_look().merge(was_look, true)
	GarageLook.apply_bike(b, GarageLook.get_look())


func _foot() -> void:
	if h.riding:
		b.linear_velocity = Vector3.ZERO
		main._get_off_home()
	w.auto = true
	w.control = true
	# the ball, into the goal
	y._ball_home()
	y.done.erase("goal")
	w.place(Transform3D(Basis(), h.to_global(HomeYard.BALL_AT + Vector3(-3.0, 0, -0.35))))
	for k in 120 * 14:
		var ball := y.ball.position
		var goal := HomeYard.GOAL + Vector3(0.6, 0, 0)
		var aim := (goal - ball)
		aim.y = 0.0
		var stand := ball - aim.normalized() * 0.7
		var me := h.to_local(w.global_position)
		var to := stand - me if Vector2(stand.x - me.x, stand.z - me.z).length() > 0.45 and (ball - me).normalized().dot(aim.normalized()) < 0.93 else ball - me
		w.yaw = atan2(-to.x, -to.z)
		w.auto_move = Vector2(0, -1)
		w.auto_run = true
		await physics_frame
		if y.done.has("goal"):
			break
	w.auto_move = Vector2.ZERO
	ok("kicked into the goal", y.done.has("goal"), "ball at %s" % y.ball.position.snapped(Vector3.ONE * 0.1))
	# up the step onto the trampoline
	w.auto_run = false
	w.place(Transform3D(Basis(), h.to_global(HomeYard.TRAMP + Vector3(0, 0, 4.0))))
	w.yaw = 0.0
	for k in 120 * 4:
		var z := h.to_local(w.global_position).z - HomeYard.TRAMP.z
		w.auto_move = Vector2(0, -1) if z > 0.15 else Vector2.ZERO
		await physics_frame
	var on := h.to_local(w.global_position) - HomeYard.TRAMP
	ok("up onto the trampoline", absf(on.y - HomeYard.TRAMP_H) < 0.05 and Vector2(on.x, on.z).length() < 1.0, str(on.snapped(Vector3.ONE * 0.01)))
	y.done.erase("flip")
	w.auto_spring = true
	w.jump()
	var top := 0.0
	var tried := false
	for k in 120 * 14:
		await physics_frame
		var p := h.to_local(w.global_position) - HomeYard.TRAMP
		top = maxf(top, p.y)
		if w._sprung and w.velocity.y > 5.4 and w.velocity.y < 6.2 and not tried:
			tried = true
			w.jump()
		if w.is_on_floor():
			tried = false
		if y.done.has("flip"):
			break
	w.auto_spring = false
	ok("bounces higher, and flips", y.done.has("flip") and top > 1.8 and top < 4.5, "up to %.2f m" % top)
	await wait(120 * 5)
	var rest := h.to_local(w.global_position) - HomeYard.TRAMP
	ok("comes to rest on it", w.is_on_floor() and Vector2(rest.x, rest.z).length() < HomeYard.TRAMP_R + 0.4, str(rest.snapped(Vector3.ONE * 0.01)))
	w.auto = false
