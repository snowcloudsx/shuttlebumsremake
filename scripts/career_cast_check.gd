class_name CareerCastCheck
extends Node
## Looks at chapter 2's people, a scene at a time, with no story running:
##   -- --pit --season dry --cast-check <dir> --scene guide|lost|berm|rise|jersey|kit|evan
## guide: you follow Nora in (a driven rider on her line) from the gate to the stump. lost: the same,
## but you stop on the way: she has to wait, foot on a stump, and go on when you come.

var cast: CareerCast
var dir := ""
var scene := ""
var _cam: Camera3D
var _n := 0
var _t0 := 0
var _heard := []


static func wanted() -> bool:
	return OS.get_cmdline_user_args().has("--cast-check")


func _ready() -> void:
	_t0 = Time.get_ticks_msec()
	var a := OS.get_cmdline_user_args()
	dir = a[a.find("--cast-check") + 1]
	DirAccess.make_dir_recursive_absolute(dir)
	scene = a[a.find("--scene") + 1]
	_go.call_deferred()


func _log(t: String) -> void:
	print("CAST %5.1f  %s" % [(Time.get_ticks_msec() - _t0) / 1000.0, t])


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _shot(what: String) -> void:
	await RenderingServer.frame_post_draw
	_n += 1
	get_viewport().get_texture().get_image().save_png(dir.path_join("%02d_%s.png" % [_n, what]))


func _look(from: Vector3, to: Vector3) -> void:
	from.y = maxf(from.y, cast.world.terrain.get_height(from.x, from.z) + 0.4)
	_cam.look_at_from_position(from, to)
	_cam.make_current()


## A picture of somebody from `o` (his right, up, ahead(-)), looking at `h` over his feet.
func _of(xf: Transform3D, o: Vector3, h: float, what: String) -> void:
	_look(xf * o, xf.origin + Vector3.UP * h)
	await get_tree().process_frame
	await get_tree().process_frame
	await _shot(what)


func _put(p: Vector2, yaw: float) -> void:
	cast.world.main._place_bike(Transform3D(Basis(Vector3.UP, yaw), Vector3(p.x, cast.world.terrain.get_height(p.x, p.y) + 0.45, p.y)), Vector3.ZERO)


func _go() -> void:
	var w := cast.world
	await _wait(1.0)
	while w.opening():
		await _wait(0.2)
	_cam = Camera3D.new()
	_cam.fov = 58.0
	add_child(_cam)
	w.main.hud.visible = false
	w.main.weather.train_wx["w_time"] = CareerWorld.SKIES["day"][0]
	w.main.weather.apply(w.main.hud.settings)
	w.event.connect(func(what: String, d: Dictionary) -> void:
		if what == "cast":
			_heard.append(str(d["who"]) + ":" + str(d["what"])))
	match scene:
		"guide": await _guide(false)
		"lost": await _guide(true)
		"berm": await _berm()
		"rise": await _rise()
		"jersey": await _jersey()
		"kit": await _kit()
		"evan": await _evan()
		"lucas": await _lucas()
		"nora": await _nora()
		"wipe": await _wipe()
		"bag": await _bag()
	_log("DONE")
	await _wait(0.3)
	OS.kill(OS.get_process_id())


func _heading(a: Vector3, b: Vector3) -> float:
	return atan2(-(b.x - a.x), -(b.z - a.z))


## You, following: moved along her line by hand (the bike itself is ridden there by the player's test).
func _guide(lose: bool) -> void:
	var line := CareerMap.line(CareerMap.OLD_WAY)
	var bike := cast.world.bike
	bike.freeze = true
	bike.global_position = Vector3(line[0].x - 5.0, cast.world.terrain.get_height(line[0].x - 5.0, line[0].z) + 0.4, line[0].z + 3.0)
	await _wait(0.2)
	cast.test = {"nora": "gate"}
	await _wait(1.2)
	var g := cast.guide
	await _of(g._x, Vector3(1.9, 0.6, -1.9), 0.5, "gate")
	var t := 0.0
	var s := 0.0
	var v := 0.0
	var next := 0.0
	var gaps := [INF, 0.0]
	if OS.get_cmdline_user_args().has("--wood"):          # straight to the middle of it, past the wall
		g.over = true
		g._s = 100.0
		g._set_down()
		s = 94.0
	var worst := 0.0
	var pitch := 0.0
	var stopped := 0.0
	Engine.time_scale = 4.0
	while t < (260.0 if not OS.get_cmdline_user_args().has("--wood") else 75.0) and not _heard.has("nora:at_stump"):
		await get_tree().process_frame
		var dt := get_process_delta_time()
		t += dt
		# you ride at 4.5 when there's room behind her, and wait for the wall
		var you := g._you
		var want := clampf((g._s - s - 5.0) * 0.8, 0.0, 4.6) if g.over else clampf(g._s - 3.5 - s, 0.0, 3.0)
		if lose and s > 90.0 and stopped < 24.0:
			want = 0.0
			stopped += dt
		v = move_toward(v, want, dt * 3.0)
		s = minf(s + v * dt, g._len[-1])
		var p := g._on(s)
		bike.global_position = Vector3(p.x, cast.world.terrain.get_height(p.x, p.z) + 0.4, p.z)
		bike.linear_velocity = g._dir(s) * v
		if g.over and stopped == 0.0 or s > 130.0:
			gaps[0] = minf(gaps[0], g._s - s)
			gaps[1] = maxf(gaps[1], g._s - s)
			pitch = maxf(pitch, absf(g._pitch))
			worst = maxf(worst, absf(g._roll))
		if g.stage == "over" and next <= 100.0:
			if t > next and _n < 9:
				next = t + 0.75
				Engine.time_scale = 0.05
				await _of(Transform3D(Basis(Vector3.UP, g._yaw), Vector3(g._x.origin.x, g._x.origin.y - 0.35, g._x.origin.z)), Vector3(-3.0, 1.3, -1.4), 0.75, "wall")
				Engine.time_scale = 4.0
		elif g.over and t > next:
			next = t + (20.0 if not lose else 11.0)
			_log("t=%.0f she's at %.0f of %.0f m, %.1f m/s, you %.0f m behind%s" % [t, g._s, g._len[-1], g.speed, g._s - s, ", WAITING %.2f m past the stump" % (g._s - g._wait_at) if g.waiting else ""])
			if _n < 16:
				Engine.time_scale = 0.05
				var side := Vector3(2.4, 0.9, -2.2) if not g.waiting else Vector3(-1.9, 0.8, -2.0)
				await _of(g._x, side, 0.4, "waits" if g.waiting else "leads")
				if _n < 7:
					await _of(g._x, Vector3(-0.75, 0.85, -1.05), 0.55, "hands")
				Engine.time_scale = 4.0
	Engine.time_scale = 1.0
	_log("%s after %.0f s; kept %.1f to %.1f m ahead; waited %d times; steepest %.0f deg, leaned %.0f deg" % [_heard, t, gaps[0], gaps[1], g.waits, rad_to_deg(pitch), rad_to_deg(worst)])
	cast.test = {"nora": "stump"}
	await _wait(5.0)
	await _of(cast.nora.global_transform, Vector3(1.8, 1.6, 1.4), 1.0, "stump")
	await _of(cast.nora.global_transform, Vector3(-0.9, 1.7, -1.9), 1.2, "stump_face")


func _berm() -> void:
	var a := CareerUnit9.at(2.0, 0.0)
	_put(a, PI)
	cast.world.bike.freeze = true
	await _wait(0.3)
	cast.test = {"nora": "stump"}
	await _wait(1.0)
	cast.test = {"nora": "berm"}
	var g := cast.guide
	var low := INF
	var t := 0.0
	var steep := 0.0
	Engine.time_scale = 2.5
	while not _heard.has("nora:at_berm") and t < 120.0:
		await get_tree().process_frame
		t += get_process_delta_time()
		low = minf(low, g._x.origin.y)
		steep = maxf(steep, absf(g._pitch))
		if t > 14.0 and _n == 0 or t > 34.0 and _n == 1:
			await _of(g._x, Vector3(3.0, 1.2, -2.4), 0.4, "down")
	Engine.time_scale = 1.0
	_log("%s after %.0f s; lowest %.1f (brook %s), steepest %.0f deg" % [_heard, t, low, cast.world.terrain.get("water_y"), rad_to_deg(steep)])
	await _wait(1.0)
	await _of(cast.nora.global_transform, Vector3(2.4, 1.6, -1.6), 0.9, "at_berm")
	await _wait(3.4)
	await _of(cast.nora.global_transform, Vector3(1.4, 1.0, -1.2), 0.4, "fingers")
	await _of(cast.nora.global_transform, Vector3(-1.5, 1.2, -0.9), 0.4, "fingers2")
	cast.test = {"nora": "leave"}
	await _wait(7.0)
	await _of(cast.guide._x, Vector3(2.4, 0.9, -2.4), 0.4, "leaves")


func _rise() -> void:
	_put(CareerPit.at(5.0), 0.0)
	cast.test = {"rise": 4}
	await _wait(1.5)
	var p := cast._sat[1].global_transform
	await _of(p, Vector3(1.6, 1.0, -3.4), 0.5, "rise")
	await _of(p, Vector3(-1.5, 0.9, -1.5), 0.5, "rise_near")
	await _of(p, Vector3(2.2, 0.5, 0.2), 0.4, "rise_side")
	var gap := CareerUnit9.jump("unit9_brook")
	var a := CareerUnit9.at(float(gap["lip"]) - 30.0, 0.0)
	_look(Vector3(a.x, cast.world.terrain.get_height(a.x, a.y) + 1.6, a.y), p.origin + Vector3.UP)
	await _wait(0.2)
	await _shot("rise_from_line")


func _jersey() -> void:
	_put(CareerPit.at(5.0), 0.0)
	cast.test = {"jersey": "dig", "rise": 3}
	await _wait(1.5)
	var j := cast._jersey
	await _of(j.global_transform, Vector3(1.5, 1.1, -1.0), 0.45, "dig_side")
	await _wait(0.5)
	await _of(j.global_transform, Vector3(-1.2, 1.0, -1.3), 0.45, "dig_front")
	await _of(j.global_transform, Vector3(0.6, 2.6, 7.0), 0.5, "dig_from_line")
	# over the brook at him, as you do it
	var gap := CareerUnit9.jump("unit9_brook")
	var a := CareerUnit9.at(float(gap["sweet"]) - 5.0, 0.0)
	var bike := cast.world.bike
	var crashed := []
	bike.crashed.connect(func(r: String) -> void: crashed.append(r))
	cast.world.main._place_bike(Transform3D(Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, -0.4), Vector3(a.x, cast.world.terrain.get_height(a.x, a.y) + 1.9, a.y)), Vector3(0, -5.0, 10.5))
	for k in 5:
		await _wait(0.25)
		var body: Vector3 = (cast.world.main.ragdoll.bodies["torso"] as RigidBody3D).global_position if cast.world.main.ragdoll else bike.global_position
		_look(j.global_position + Vector3(-6.5, 2.6, 3.0), (body + j.global_position) * 0.5)
		await get_tree().process_frame
		await _shot("hit")
	_log("crashed %s, wrist %s" % [crashed, bike.damage.hurt if bike.damage else "(no damage)"])
	cast.test = {"jersey": "show", "rise": 3}
	await _wait(1.6)
	await _of(j.global_transform, Vector3(0.9, 1.7, -1.6), 1.4, "show")
	await _of(j.global_transform, Vector3(0.45, 1.85, -0.85), 1.75, "show_near")


func _box_cam() -> void:                       # a stand-in: the real one's the ruts session's
	if cast.camcorder.get_child_count() == 0:
		var k := CareerKit.new()
		k.bar("in_paint", Color("#2a2c30"), Vector3.ZERO, Vector3(0.105, 0.13, 0.22))
		k.rod("in_paint", Color("#15161a"), Vector3(0, 0, -0.11), Vector3(0, 0, -0.20), 0.045, 14)
		k.bar("in_paint", Color("#15161a"), Vector3(0, 0.095, 0), Vector3(0.022, 0.022, 0.16))
		k.rod("in_paint", Color("#15161a"), Vector3(0, 0.055, 0.10), Vector3(0, 0.055, 0.19), 0.022, 10)
		k.finish(cast.camcorder, "StandIn", Transform3D.IDENTITY, 40.0)


func _lucas() -> void:
	var l := (cast.world.people as CareerPeople).lucas
	cast.world.bike.freeze = true
	for id: String in ["trail", "film", "brook", "pit", "dig"]:
		var a: Transform3D = cast._lucas_spot(id)
		var you := a * Vector3(-2.5, 0, -7.0)
		_put(Vector2(you.x, you.z), 0.0)
		cast.test = {"lucas": id}
		var t := 0.0
		while t < 25.0 and (t < 1.6 or not l.going.is_empty()):
			await _wait(0.1)
			t += 0.1
		_box_cam()
		_look(l.global_transform * Vector3(1.3, 1.5, -1.7), l.global_position + Vector3.UP)      # (nobody moves unless the camera's near)
		await _wait(0.9)
		_log("%s after %.1f s: %s, %.1f m from his spot, hands short %.3f %.3f, bent %.0f %.0f" % [id, t, l.pose, l.global_position.distance_to(a.origin), l.hands.gap[0], l.hands.gap[1], l.hands.bend[0], l.hands.bend[1]])
		if id == "pit":
			_log("hands %s %s, seat %.2f, left at %s" % [l.hands._key, l.hands._k, l._seat_k, l.hands.hand(0).origin])
		await _of(l.global_transform, Vector3(1.3, 1.5, -1.7), 1.0 if id != "dig" else 0.7, id)
		await _of(l.global_transform, Vector3(-1.4, 1.6, -1.2) if id != "dig" else Vector3(-2.2, 1.5, -2.0), 1.1 if id != "dig" else 0.7, id)
	for i in 4:
		await _wait(0.5)
		await _of(l.global_transform, Vector3(2.6, 1.3, -1.0), 0.6, "digs")
	cast.test = {"lucas": "pit"}
	await _wait(1.0)
	cast.test = {"lucas": "home"}
	await _wait(4.0)
	await _of((cast.world.people as CareerPeople).buddy._x, Vector3(2.4, 1.0, -2.4), 0.4, "home")


func _in_shop(x: float, z: float) -> CareerShop:
	var shop := cast.world.shop as CareerShop
	cast.world.foot.start(shop.global_transform * Transform3D(Basis(Vector3.UP, PI), Vector3(x, 0.05, z)))
	return shop


func _nora() -> void:
	var shop := _in_shop(0.5, -3.4)
	var g := shop.global_transform
	await _wait(0.5)
	cast.test = {"nora": "counter", "brace": true}
	await _wait(1.0)
	var t := 0.0
	while t < 30.0 and not _heard.has("nora:at_counter"):
		await _wait(0.1)
		t += 0.1
		if _n == 0 and (g.affine_inverse() * cast.nora.global_position).z > CareerShop.FRONT - 0.2:
			_look(g * Vector3(1.0, 1.7, -3.2), cast.nora.global_position + Vector3.UP)
			await _wait(0.05)
			await _shot("door")
	_log("at the counter after %.1f s, door %.2f" % [t, shop._door_open])
	await _wait(0.5)
	await _of(cast.nora.global_transform, Vector3(1.5, 1.7, 1.7), 1.1, "counter")
	cast.test = {"nora": "pay", "brace": true}
	await _wait(0.9)
	await _of(cast.nora.global_transform, Vector3(1.0, 1.7, -0.5), 1.0, "pay")
	await _wait(0.6)
	await _of(cast.nora.global_transform, Vector3(1.0, 1.7, -0.5), 1.0, "note")
	await _wait(1.6)
	cast.test = {"nora": "stand", "brace": true}
	t = 0.0
	while t < 12.0 and not _heard.has("nora:at_stand"):
		await _wait(0.1)
		t += 0.1
	await _wait(0.6)
	_log("by you after %.1f s, %.2f m from you" % [t, cast.nora.global_position.distance_to(cast.world.where())])
	await _of(cast.nora.global_transform, Vector3(1.4, 1.7, 0.8), 1.2, "by_you")
	await _of(cast.nora.global_transform, Vector3(0.35, 1.65, -0.75), 1.5, "face")
	cast.test = {"nora": "out", "brace": true}
	t = 0.0
	while t < 20.0 and not _heard.has("nora:gone"):
		await _wait(0.1)
		t += 0.1
	_log("%s out after %.1f s" % [_heard, t])


func _wipe() -> void:
	var shop := _in_shop(-2.0, -2.0)
	var g := shop.global_transform
	var p := cast.world.people as CareerPeople
	Career.set_flag("board_lol", "up")
	p.evan.show_person(true)
	p.evan.put(shop.evan_spot("counter"), "counter")
	p.evan.acts._rag_in = false
	await _wait(1.0)
	await _of(p.evan.global_transform, Vector3(-0.9, 1.7, -1.5), 1.2, "counter")
	var back := [false]
	p.wipe_board(func() -> void: back[0] = true)
	var t := 0.0
	var last := -1.0
	while t < 14.0 and not back[0]:
		await _wait(0.05)
		t += 0.05
		if p.evan.pose == "wipe" and p.evan.pose_t > last + 0.42:
			last = p.evan.pose_t
			_look(g * Vector3(-1.5, 1.75, 1.5), g * Vector3(-2.9, 1.4, 2.6))
			await _shot("wipe")
	_log("back at the counter: %s after %.1f s, hand short %.3f" % [back[0], t, p.evan.hands.gap[1]])
	await _wait(0.6)
	_look(g * Vector3(-2.8, 1.7, -1.9), g * Vector3(-3.1, 1.5, 2.0))
	await _wait(0.1)
	await _shot("after")


func _bag() -> void:
	var shop := _in_shop(-0.6, -2.4)
	var g := shop.global_transform
	var p := cast.world.people as CareerPeople
	shop.bag.visible = true
	shop.turn_bike(1.0)
	p.evan.show_person(true)
	p.evan.put(shop.evan_spot("counter"), "counter")
	cast.test = {"lucas": "shop"}
	await _wait(1.0)
	_look(g * Vector3(0.4, 1.8, -2.9), g * Vector3(-2.6, 1.1, 0.6))
	await _wait(0.1)
	await _shot("shop")
	var state := [0]
	p.bag(func() -> void: state[0] = 1)
	var t := 0.0
	var next := 0.0
	while t < 45.0 and state[0] < 2:
		await _wait(0.05)
		t += 0.05
		if state[0] == 1:
			state[0] = 1.5
			await _shot("has_it")
			var l := p.lucas
			_log("lucas: feet from %.3f, floor %.3f, %s seat %.2f" % [l.global_position.y, float(l.ground.call(l.global_position.x, l.global_position.z)), l.pose, l._seat_k])
			await _of(l.global_transform, Vector3(-1.6, 1.0, -0.9), 0.85, "lucas")
			p.put_away(func() -> void: state[0] = 2)
		var e := p.evan
		if e.pose in ["bag", "drawer", "unhook"] and t > next:
			next = t + {"bag": 0.75, "drawer": 0.8, "unhook": 0.8}[e.pose]
			var o: Vector3 = {"bag": Vector3(-1.6, 1.75, -1.2), "drawer": Vector3(-1.2, 1.7, 0.3), "unhook": Vector3(-1.7, 1.5, 1.9)}[e.pose]
			_log("%s %.1f hands short %.2f %.2f" % [e.pose, e.pose_t, e.hands.gap[0], e.hands.gap[1]])
			_look(e.global_transform * o, e.global_transform * {"bag": Vector3(0.1, 1.2, -0.4), "drawer": Vector3(0.1, 0.8, -0.5), "unhook": Vector3(0, 1.7, -0.2)}[e.pose])
			await _shot(e.pose)
	_log("finished %s after %.1f s; wall bike back %s" % [state[0], t, shop._old_bike.transform.basis.is_equal_approx(Basis(Vector3.UP, PI / 2))])


func _kit() -> void:
	var shop := cast.world.shop as CareerShop
	cast.world.foot.start(shop.global_transform * Transform3D(Basis(Vector3.UP, 0.4), Vector3(2.0, 0.05, CareerShop.FRONT - 4.0)))
	cast.test = {"kit": true}
	await _wait(1.8)
	var p := cast._kit[0].global_transform
	await _of(p, Vector3(1.2, 1.7, 3.2), 1.3, "kit")
	await _of(p, Vector3(-1.5, 1.6, -1.4), 1.3, "kit_front")


func _evan() -> void:
	var road := CareerMap.line(CareerMap.ROAD)
	var bike := cast.world.bike
	bike.freeze = true
	var way := cast.world.people.buddy._way("gate")[0][0] as PackedVector3Array
	bike.global_position = way[4] + Vector3.UP * 0.45
	await _wait(0.2)
	cast.test = {"evan": "ride", "lucas": "ride"}
	await _wait(1.0)
	var e := cast.evan_bike
	var l := cast.world.people.buddy as CareerBuddy
	await _of(e._x, Vector3(2.4, 0.9, -2.2), 0.4, "evan_ready")
	var s := 4.0 if not OS.get_cmdline_user_args().has("--end") else e._len[-1] - 70.0
	if s > 4.0:
		for b: CareerBuddy in [e, l]:
			b._s = s + b._lead
			b._set_down()
	var t := 0.0
	var near := INF
	Engine.time_scale = 4.0
	var smooth := e._len
	while t < 90.0 and not (_heard.has("evan:at_gate") and _heard.has("lucas:at_gate")):
		await get_tree().process_frame
		var dt := get_process_delta_time()
		t += dt
		s = minf(s + 7.0 * dt, smooth[-1] - 3.0)
		var p := e._on(s)
		bike.global_position = Vector3(p.x, cast.world.terrain.get_height(p.x, p.z) + 0.4, p.z)
		bike.linear_velocity = e._dir(s) * (7.0 if s < smooth[-1] - 3.1 else 0.0)
		if e.riding and l.riding:
			near = minf(near, e._x.origin.distance_to(l._x.origin))
		if (t > 12.0 and _n == 1) or (t > 40.0 and _n == 2):
			Engine.time_scale = 0.05
			await _of(e._x, Vector3(2.6, 1.0, -2.6), 0.4, "evan_rides")
			await _of(e._x, Vector3(-0.8, 1.7, 4.5), 0.6, "three_up")
			Engine.time_scale = 4.0
	Engine.time_scale = 1.0
	for b: CareerBuddy in [e, l]:
		_log("%s: %.1f of %.1f m, you %.1f, %.2f m/s, riding %s done %s job %s" % [b.name, b._s, b._len[-1], b._len[b._you], b.speed, b.riding, b.done, b.job])
	_log("%s after %.0f s (%.0f m); Evan and Lucas never nearer than %.1f m" % [_heard, t, smooth[-1], near])
	cast.test = {"evan": "ride", "lucas": "ride", "brace": true}
	bike.linear_velocity = Vector3.ZERO
	await _wait(3.0)
	var bx := bike.global_transform
	_look(bx * Vector3(-1.1, 1.1, -1.0), bx * Vector3(-0.3, 0.65, -0.2))
	await _wait(0.1)
	await _shot("brace")
	await _of(e.man.global_transform, Vector3(2.5, 1.7, -2.6), 1.1, "at_gate")
