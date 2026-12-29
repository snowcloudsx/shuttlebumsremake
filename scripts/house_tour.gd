extends RefCounted
## Dev checks for the house (house.gd), run with -- --autotest <dir> --tour --house:
## plain: walks a lap, tries every seat, runs into everything at random, prints PASS / FAIL.
## with --shots: saves pictures of every room in first and third person instead.

static var _co := false


static func step(main: Node, _t: float, _delta: float) -> void:
	if _co:
		return
	_co = true
	var me: RefCounted = (load("res://scripts/house_tour.gd") as GDScript).new()
	main.set_meta("house_tour", me)
	if OS.get_cmdline_user_args().has("--shots"):
		me.shots(main)
	else:
		me.checks(main)


var main: Node
var house: House
var w: Walker
var fails := 0


func _say(ok: bool, what: String, detail := "") -> void:
	if not ok:
		fails += 1
	print("%s house %s  %s" % ["PASS" if ok else "FAIL", what, detail])


func _begin(m: Node) -> void:
	main = m
	house = m.house
	w = house.walker
	main._enter_house()
	if not OS.get_cmdline_user_args().has("--shots"):
		Engine.physics_ticks_per_second = 480        # 4x: the same 1/120 s steps, sooner
		Engine.time_scale = 4.0
		Engine.max_physics_steps_per_frame = 64
	w.auto = true
	w.control = true
	house._ui.show()


func _wait(s: float) -> void:
	for i in int(s * 120.0):
		await main.get_tree().physics_frame


func _local() -> Vector3:
	return house.to_local(w.global_position)


func _put(p: Vector3, yaw := 0.0) -> void:
	w.place(Transform3D(Basis(Vector3.UP, yaw), house.to_global(p)))


## Anything solid overlapping a slightly thinner you?
func _inside(p: Vector3, slim := 0.04) -> bool:
	var s := CapsuleShape3D.new()
	s.radius = Walker.RADIUS - slim
	s.height = Walker.HEIGHT - slim * 2.0
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = s
	q.collision_mask = w.collision_mask
	q.transform = Transform3D(Basis(), p + Vector3(0, Walker.HEIGHT * 0.5, 0))
	return not w.get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()


func _go(d: Vector3, run := false) -> void:
	w.yaw = atan2(-d.x, -d.z)
	w.auto_move = Vector2(0, -1) if d != Vector3.ZERO else Vector2.ZERO
	w.auto_run = run


func checks(m: Node) -> void:
	_begin(m)
	await _wait(0.5)
	_say(w.is_on_floor() and absf(_local().y) < 0.03 and _local().distance_to(house.parked.origin) < 3.0, "starts inside by the bike", str(_local()))
	# a lap: workshop, drive, yard, fire, steps, porch, front door, kitchen
	# ... and up the stairs: hall, bedroom, closet, back down
	var lap: Array[Vector3] = [Vector3(0, 0, 1.85), Vector3(2.4, 0, 1.85), Vector3(3.0, 0, 3.9), Vector3(4.4, 0, 5.5), Vector3(4.4, 0, 8.0),
		Vector3(0.2, 0, 10.0), Vector3(-5.0, 0, 10.3), Vector3(0.2, 0, 9.5), Vector3(0.2, 0, 7.0), Vector3(-0.15, 0, 5.8), Vector3(-0.15, 0, 3.8),
		Vector3(-1.3, 0, 0.0), Vector3(-1.8, 0, -3.5), Vector3(0.1, 0, -3.7), Vector3(0.2, 0, -4.6), Vector3(0.98, 0, -4.6),
		Vector3(0.98, 0, -0.3), Vector3(0.0, 0, 0.75), Vector3(-1.5, 0, 0.75), Vector3(-2.6, 0, -1.2), Vector3(-2.6, 0, 1.9),
		Vector3(-4.2, 0, 1.9), Vector3(-4.6, 0, 2.9), Vector3(-4.2, 0, 1.9), Vector3(-2.6, 0, 1.9), Vector3(-1.5, 0, 0.75),
		Vector3(0.0, 0, 0.75), Vector3(0.98, 0, -0.2), Vector3(0.98, 0, -4.6), Vector3(0.2, 0, -4.6), Vector3(0.1, 0, -3.7),
		Vector3(-5.5, 0, -3.5), Vector3(-1.8, 0, -3.5), Vector3(-1.5, 0, 3.7), Vector3(-3.6, 0, 3.9), Vector3(-5.6, 0, 2.9)]
	for run: bool in [false, true]:
		_put(Vector3(-0.3, 0, 3.7))
		var bad := ""
		var slow := 0
		var top_y := 0.0
		for p in lap:
			var ticks := 0
			while Vector2(p.x - _local().x, p.z - _local().z).length() > 0.25 and ticks < 120 * 8:
				_go(Vector3(p.x - _local().x, 0, p.z - _local().z), run)
				await main.get_tree().physics_frame
				ticks += 1
				top_y = maxf(top_y, _local().y)
				if ticks > 40 and Vector2(w.velocity.x, w.velocity.z).length() < 1.0:
					slow += 1
			if ticks >= 120 * 8:
				bad = "stuck on the way to %s at %s" % [p, _local()]
				break
		_say(bad == "", "lap (%s)" % ("run" if run else "walk"), bad + " slow ticks %d, up to %.2f m" % [slow, top_y])
	# along a flat wall at an angle: steady speed, no snags
	_put(Vector3(-1.5, 0, -1.0))
	var lo := INF
	_put(Vector3(-1.2, 0, 4.4))
	_go(Vector3(-1, 0, 1).normalized())
	await _wait(0.2)
	_put(Vector3(-13.4, -0.3, 13.0))              # (the fence by the fire pit)
	_go(Vector3(-0.7, 0, -0.7))
	await _wait(0.6)
	var hi := 0.0
	for i in 400:
		var z := _local().z
		await main.get_tree().physics_frame
		var v := absf(_local().z - z) * 120.0
		lo = minf(lo, v)
		hi = maxf(hi, v)
	_say(lo > 1.2 and hi - lo < 0.25, "slides along a wall", "%.2f to %.2f m/s" % [lo, hi])
	# jumping: up and back down, not through the ceiling, not over the fence
	_put(Vector3(-1.2, 0, 1.0))
	_go(Vector3.ZERO)
	await _wait(0.2)
	w.jump()
	var top := 0.0
	for i in 150:
		await main.get_tree().physics_frame
		top = maxf(top, _local().y)
	_say(top > 0.4 and top < 0.75 and w.is_on_floor(), "jump", "%.2f m" % top)
	# every seat: offered from in front of it, sits, gets up onto free floor
	var n_bad := 0
	for s: Dictionary in house.seats:
		var xf: Transform3D = s["xf"]
		var stool: bool = float(s["h"]) > 0.6
		var from := xf * (Vector3(0, 0, 0.8) if stool else Vector3(0, 0, -0.95))
		if s.has("from"):
			from = xf * (s["from"] as Vector3)
		var d := xf * (s.get("aim", Vector3.ZERO) as Vector3) - from
		_put(from, atan2(-d.x, -d.z))
		_go(Vector3.ZERO)
		w.yaw = atan2(-d.x, -d.z)
		await _wait(0.15)
		house._find_target()
		var why := ""
		if house.target != s:
			why = "not offered (%s)" % house.target.get("label", "nothing")
		else:
			house.interact()
			await _wait(1.0)
			if not w.seated():
				why = "didn't sit"
			else:
				house.get_up()
				await _wait(1.0)
				if w.sitting():
					why = "didn't get up"
				elif _inside(w.global_position) or not w.is_on_floor():
					why = "got up into something at %s" % _local()
		if why != "":
			n_bad += 1
			print("   seat ", s["label"], " ", xf.origin, ": ", why)
	_say(n_bad == 0, "seats", "%d of %d fine" % [house.seats.size() - n_bad, house.seats.size()])
	# the things you can use are offered from a step away
	var miss := ""
	for e: Array in [["Ride", house.parked.origin + Vector3(-1.4, 0, 0.2)], ["Pick a map", Vector3(0.3, 0, 3.15)], ["Work on the bike", Vector3(4.0, 0, -3.5)],
			["TV", Vector3(-5.6, 0, 1.2)],
			["Change clothes", Vector3(-5.0, HouseBuild.F, 2.4)]]:
		var at := Vector3.ZERO
		for th: Dictionary in house.things:
			if th["label"] == e[0] and (at == Vector3.ZERO or (th["at"] as Vector3).distance_to(e[1]) < at.distance_to(e[1])):
				at = th["at"]
		var d: Vector3 = at - (e[1] as Vector3)
		_put(e[1], atan2(-d.x, -d.z))
		_go(Vector3.ZERO)
		w.yaw = atan2(-d.x, -d.z)
		await _wait(0.1)
		house._find_target()
		if house.target.get("label", "") != e[0]:
			miss += " %s (%s)" % [e[0], house.target.get("label", "nothing")]
	_say(miss == "", "things in reach", miss)
	# run at everything, jumping now and then: never inside anything, never out, never wedged
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
	var deep := 0
	var wedged := 0
	var out := 0
	var runs := 0
	var tries := 0
	while runs < 80 and tries < 5000:
		tries += 1
		var p := Vector3(rng.randf_range(-6.7, 6.7), 0.02, rng.randf_range(-4.7, 7.2))
		if runs % 4 == 0:
			p = Vector3(rng.randf_range(-13, 13), -0.28, rng.randf_range(8.6, 18))
		elif runs % 4 == 1:
			p = Vector3(rng.randf_range(-6.7, 1.2), HouseBuild.F + 0.02, rng.randf_range(-4.7, 4.7))
		elif p.z > 5.0 and p.x > 1.2:
			continue
		if _inside(house.to_global(p + Vector3(0, 0.06, 0)), -0.02):
			continue
		runs += 1
		_put(p)
		var a := rng.randf() * TAU
		for leg in 3:
			_go(Vector3(cos(a), 0, sin(a)), rng.randf() < 0.7)
			if rng.randf() < 0.4:
				w.jump()
			for i in 60:
				await main.get_tree().physics_frame
				if _inside(w.global_position):
					deep += 1
			a += rng.randf_range(0.8, 2.4)
		_go(Vector3.ZERO)
		for i in 120:                        # (landed)
			if w.is_on_floor():
				break
			await main.get_tree().physics_frame
		var l := _local()
		var on_stairs := l.x > HouseBuild.ST_X0 - 0.1 and l.x < HouseBuild.ST_X1 and l.z > HouseBuild.ST_Z0 - 0.6 and l.z < HouseBuild.ST_Z1 + 0.2
		var indoors := absf(l.x) < 7.0 and absf(l.z) < 5.0
		if l.y < HouseBuild.LAWN + HouseBuild.ground(l.x, l.z) - 0.06 or l.y > HouseBuild.F + 0.8 or (indoors and l.y > 0.8 and l.y < HouseBuild.F - 0.1 and not on_stairs) \
				or Vector2(l.x, l.z - 4.0).length() > HomeYard.EDGE:
			out += 1
			print("   out at ", l, " from ", p)
		var start := l
		var free := false
		for i in 8:
			_go(Vector3(cos(TAU * i / 8.0), 0, sin(TAU * i / 8.0)))
			await _wait(0.3)
			if Vector2(_local().x - start.x, _local().z - start.z).length() > 0.3:
				free = true
				break
		if not free:
			wedged += 1
			print("   wedged at ", start)
	_say(deep == 0, "never inside anything", "%d ticks" % deep)
	_say(out == 0, "never out of the yard", str(out))
	_say(wedged == 0, "never wedged", "%d of %d" % [wedged, runs])
	# the Garage here: at the workbench you go and work on the part that changed; at the mirror you
	# stand in front of it and it shows you
	_go(Vector3.ZERO)
	main._use_in_house("garage")
	await _wait(3.0)
	var g: Garage = main.hud._garage
	var at_bike: bool = g != null and g.stage_mode == "shop" and w.goal == Vector3.INF
	var look := GarageLook.get_look()
	var was: int = look.get("fork_spring", 100)
	if g:
		g._look["fork_spring"] = was + 10
		g._changed()
	await _wait(3.0)
	var job: bool = house._work_focus != Vector3.INF and w.work_k > 0.95 and w.work.get("kind", "") == "pump" and w._tool != null and w._tool.visible
	var hand: Vector3 = house.to_local(w.work.get("hand", Vector3.ZERO))
	if g:
		g._look["fork_spring"] = was
		g._changed()
		g.close()
	await _wait(0.5)
	_say(at_bike and job and not _inside(w.global_position), "works on the bike", "at the bike %s, pumping the fork at %s" % [at_bike, hand])
	_put(Vector3(-4.6, HouseBuild.F, 2.0), 0.0)
	await _wait(0.3)
	main._use_in_house("closet")
	await _wait(3.0)
	g = main.hud._garage
	var stood: bool = g != null and g.stage_mode == "closet" and house.to_local(w.global_position).distance_to(house.mirror["stand"]) < 0.1
	var shows: bool = house._mirror_vp.render_target_update_mode == SubViewport.UPDATE_ALWAYS
	if g:
		g.close()
	await _wait(0.5)
	_say(stood and shows and w.control, "closet", "stands at the mirror %s (%s), mirror on %s" % [stood, house.to_local(w.global_position), shows])
	# riding and back
	main._start_ride(false)
	_say(not main.in_house() and not main.bike.freeze and main.bike.rider.visible and main.net.place.is_empty(), "rides off")
	await _wait(0.5)
	main._enter_house()
	await _wait(0.3)
	_say(main.in_house() and main.bike.freeze and w.is_on_floor(), "comes back")
	print("house checks: %d failed" % fails)
	main.get_tree().quit()


func shots(m: Node) -> void:
	_begin(m)
	await _wait(1.0)
	var F := HouseBuild.F
	# name, place, yaw towards, pitch, first person, [seat index], moving
	var list := [
		["start_3p", Vector3(2.95, 0, -0.85), Vector3(3.14, 0, 1.9), -0.12, false, -1, 0],
		["start_1p", Vector3(2.95, 0, -0.85), Vector3(3.14, 0, 1.9), -0.12, true, -1, 0],
		["shop_back_1p", Vector3(3.0, 0, 4.4), Vector3(4.6, 0, -3.0), -0.10, true, -1, 0],
		["living_1p", Vector3(0.4, 0, 3.6), Vector3(-5, 0, 1), -0.10, true, -1, 0],
		["living_3p", Vector3(-1.5, 0, 0.2), Vector3(-5, 0, 2.5), -0.12, false, -1, 0],
		["fire_3p", Vector3(-2.0, 0, 1.4), Vector3(1.2, 0, 0.0), -0.12, false, -1, 0],
		["stairs_3p", Vector3(-1.4, 0, -2.6), Vector3(1.0, 0, -3.4), 0.05, false, -1, 0],
		["stairs_up_1p", Vector3(0.98, 0, -4.55), Vector3(0.98, 0, 0.0), 0.32, true, -1, 0],
		["hall_1p", Vector3(0.98, F, -0.5), Vector3(-0.2, F, 2.2), -0.12, true, -1, 0],
		["bedroom_3p", Vector3(-1.2, F, 0.4), Vector3(-3.6, F, -3.4), -0.12, false, -1, 0],
		["bedroom_1p", Vector3(-5.6, F, -0.5), Vector3(-1.0, F, -3.0), -0.08, true, -1, 0],
		["bed_lie_3p", Vector3.ZERO, Vector3.ZERO, -0.35, false, "Lie down", 0],
		["desk_1p", Vector3.ZERO, Vector3.ZERO, -0.1, true, "Sit at the computer", 0],
		["closet_3p", Vector3(-4.7, F, 3.0), Vector3(-5.1, F, 1.1), -0.1, false, -1, 0],
		["mirror_1p", Vector3(-5.0, F, 2.7), Vector3(-5.0, F, 0.0), -0.12, true, -1, 0],
		["mirror_3p", Vector3(-4.9, F, 2.4), Vector3(-5.0, F, 0.0), -0.10, false, -1, 0],
		["walk_3p", Vector3(-0.2, 0, 3.0), Vector3(-0.9, 0, -3.0), -0.05, false, -1, 1],
		["workshop_3p", Vector3(2.2, 0, 3.8), Vector3(4.6, 0, 0.6), -0.12, false, -1, 0],
		["outside_3p", Vector3(9.0, -0.3, 14.0), Vector3(-1.0, 0, 2.0), 0.12, false, -1, 0],
		["porch_3p", Vector3(-6.6, -0.3, 9.6), Vector3(-4.0, 0, 6.0), -0.05, false, -1, 0],
		["yard_3p", Vector3(-3.0, -0.3, 15.5), Vector3(-9.0, 0, 6.0), 0.15, false, -1, 0],
		["fire_pit_3p", Vector3.ZERO, Vector3.ZERO, -0.1, false, "Sit by the fire", 0],
	]
	# -- --shots-only a,b: just those shots (names without "house_"), and skip the Garage ones
	var args := OS.get_cmdline_user_args()
	var only: PackedStringArray = args[args.find("--shots-only") + 1].split(",") if args.has("--shots-only") else PackedStringArray()
	for e: Array in list:
		if not only.is_empty() and not only.has(String(e[0])):
			continue
		w.first_person = e[4]
		w.auto_move = Vector2.ZERO
		if e[5] is String:
			var s: Dictionary = {}
			for st: Dictionary in house.seats:
				if st["label"] == e[5]:
					s = st.duplicate()
					break
			_put((s["xf"] as Transform3D) * (s.get("from", Vector3(0, 0, -0.95)) as Vector3))
			house.target = s
			house.interact()
			await _wait(1.3)
			if not e[4]:
				w.yaw += 2.5              # round to the front of you
		else:
			var d: Vector3 = (e[2] as Vector3) - (e[1] as Vector3)
			_put(e[1], atan2(-d.x, -d.z))
			if int(e[6]) > 0:
				w.auto_move = Vector2(0, -1)
				w.auto_run = int(e[6]) == 2
		w.pitch = e[3]
		await _wait(1.1)
		if int(e[6]) > 0:
			w.yaw += 2.0                  # (seen from the side while it walks on)
			w.auto_move = Vector2(0, -1).rotated(2.0)
			await _wait(0.5)
		await _shot(e[0])
		if w.seated():
			w.seat = {}
			w.sit_k = 0.0
	if not only.is_empty():
		main.get_tree().quit()
		return
	# the Garage at the workbench: each change, done to the bike
	w.first_person = false
	w.auto_move = Vector2.ZERO
	_put(Vector3(4.0, 0, -3.4), PI)
	await _wait(0.3)
	main._use_in_house("garage")
	await _wait(2.5)
	var g: Garage = main.hud._garage
	await _shot("shop_garage")
	for e: Array in [["fork_spring", 10, "shop_pump"], ["hub", 1, "shop_hub"], ["brake_bias", 10, "shop_brake"], ["frame", 0, "shop_paint"]]:
		var k: String = e[0]
		if k == "frame":
			g._look[k] = Color("#2f7d4a").to_html(false) if g._look[k] is String else g._look[k]
			g._look["frame_on"] = true
		elif g._look[k] is int or g._look[k] is float:
			g._look[k] = g._look[k] + int(e[1])
		g._changed()
		await _wait(3.0)
		await _shot(e[2])
	g.close()
	await _wait(0.5)
	_put(Vector3(-4.6, F, 2.0), 0.0)
	await _wait(0.3)
	main._use_in_house("closet")
	await _wait(2.5)
	await _shot("closet_garage")
	main.hud._garage.close()
	main.get_tree().quit()


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	main.get_viewport().get_texture().get_image().save_png("%s/house_%s.png" % [main._auto_dir, name])
	print("shot ", name, " draws ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		" fps ", Engine.get_frames_per_second())
