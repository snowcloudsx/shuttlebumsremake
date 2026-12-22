class_name CareerStrangerCheck
extends Node
## Tests the strangers at the Pit (career_strangers.gd):
##   -- --career --career-check <dir> --stranger-check <dir> [--part laps|hit|shove]
## laps: they go round by themselves for a while (3x speed): everyone comes back, nobody rides through
## anybody. hit: you're stopped on a landing when the one who doesn't look comes over: both go down, he
## gets up, picks his bike up and carries on. shove: you roll into one standing in the queue.

var crew: CareerStrangers
var dir := ""
var _cam: Camera3D
var _n := 0
var _t0 := 0


func _log(t: String) -> void:
	print("STRANGERS %5.1f  %s" % [(Time.get_ticks_msec() - _t0) / 1000.0, t])


func _ready() -> void:
	_t0 = Time.get_ticks_msec()
	var a := OS.get_cmdline_user_args()
	dir = a[a.find("--stranger-check") + 1]
	DirAccess.make_dir_recursive_absolute(dir)
	_go.call_deferred(a[a.find("--part") + 1] if a.has("--part") else "laps")


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _shot(what: String) -> void:
	await RenderingServer.frame_post_draw
	_n += 1
	get_viewport().get_texture().get_image().save_png(dir.path_join("%02d_%s.png" % [_n, what]))


func _look(from: Vector3, to: Vector3) -> void:
	from.y = maxf(from.y, crew.world.terrain.get_height(from.x, from.z) + 0.5)
	_cam.look_at_from_position(from, to)
	_cam.make_current()


func _go(part: String) -> void:
	var w := crew.world
	await _wait(1.5)
	while w.opening():
		await _wait(0.2)
	_cam = Camera3D.new()
	_cam.fov = 60.0
	_cam.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_cam)
	w.main.hud.visible = false
	w.main.weather.train_wx["w_time"] = CareerWorld.SKIES["day"][0]      # (to see them by)
	w.main.weather.apply(w.main.hud.settings)
	match part:
		"laps": await _laps()
		"hit": await _hit()
		"shove": await _shove()
		"push": await _push()
	_log("DONE")
	await _wait(0.3)
	OS.kill(OS.get_process_id())       # (a clean quit takes 20 s to put everything away)


func _park(s: float, lat: float) -> void:
	var at := CareerPit.at(s, lat)
	w_place(Transform3D(Basis(), Vector3(at.x, crew.world.terrain.get_height(at.x, at.y) + 0.45, at.y)))


func w_place(xf: Transform3D) -> void:
	crew.world.main._place_bike(xf, Vector3.ZERO)


func _laps() -> void:
	_park(120.0, 9.0)
	await _wait(0.5)
	var top := CareerPit.at(-1.0, -4.5)
	_look(Vector3(top.x, crew.all[0]._x.origin.y + 1.2, top.y), crew.all[1]._x.origin + Vector3.UP * 0.4)
	await _wait(0.2)
	await _shot("queue")
	for s in crew.all:
		var x := s._x
		_look(x.origin - x.basis.z * 1.5 + x.basis.x * 1.7 + Vector3.UP * 0.9, x.origin + Vector3.UP * 0.5)
		await get_tree().process_frame
		await _shot(str(s.who["id"]))
	Engine.time_scale = 3.0
	var was := {}
	var near := INF
	var worst := ""
	var t := 0.0
	var shots := {}
	while t < 90.0:
		await get_tree().process_frame
		t += get_process_delta_time()
		for s in crew.all:
			var id := str(s.who["id"])
			if s.laps != was.get(id, 0):
				was[id] = s.laps
				_log("t=%.0f %s goes (lap %d)" % [t, id, s.laps])
			for o in crew.all:
				if o != s:
					var d := o._x.origin.distance_to(s._x.origin)
					if d < near:
						near = d
						worst = "%s s=%.0f / %s s=%.0f" % [id, s.along(), o.who["id"], o.along()]
			var spots := {"kicker_air": [s._air and id != "jersey"], "texting": [s._phone_k > 0.99], "climbing": [s.along() > 290.0 and s.along() < 300.0], "case": [id == "jersey" and s._wob > 0.6]}
			for k: String in spots:
				if spots[k][0] and not shots.has(k):
					shots[k] = true
					var x := s._x
					_look(x.origin + x.basis.x * (3.4 if k != "climbing" else -3.0) - x.basis.z * 1.6 + Vector3.UP * 0.7, x.origin + Vector3.UP * 0.35)
					Engine.time_scale = 0.02
					await get_tree().process_frame
					await get_tree().process_frame
					await _shot(k)
					Engine.time_scale = 3.0
	Engine.time_scale = 1.0
	for j: Dictionary in CareerPit.layout()["jumps"]:
		_log("%s: lip %.0f, landing %.0f to %.0f, best %.0f" % [j["id"], j["lip"], j["knuckle"], j["end"], j["sweet"]])
	_log("closest two of them ever were (middles): %.2f m (%s)" % [near, worst])
	for s in crew.all:
		_log("%s: %d laps, at s=%.0f, stage '%s', landed [s, m/s into it] %s, laughed %d" % [s.who["id"], s.laps, s.along(), s.stage, s.landings, s.laughs])


## The one who pushes it straight back up: from the bottom, with the others riding down at him.
func _push() -> void:
	_park(120.0, 9.0)
	await _wait(0.4)
	var him: CareerStranger = null
	for s in crew.all:
		if s.who.get("pushes", false):
			him = s
	while crew._n == 0 or not him.here:          # (the crew puts them in their queue first)
		await _wait(0.1)
	await _wait(0.3)
	him._ride()
	him._s = him._len[him._ls.bsearch(CareerStranger.PUSH_FROM - 12.0)]
	him._set_down()
	var t := 0.0
	var next := 0.0
	var began := false
	var near := INF
	Engine.time_scale = 4.0
	while t < 150.0 and not (began and him.stage == ""):
		await get_tree().process_frame
		t += get_process_delta_time()
		if int(t / 4.0) != int((t - get_process_delta_time()) / 4.0):
			_log("  t=%.0f s=%.0f (%.0f of %.0f m) %.1f m/s stage '%s' done %s points left %d" % [t, him.along(), him._s, him._len[-1], him.speed, him.stage, him.done, him.man.going.size()])
		if not began and him.stage == "push":
			_log("t=%.0f off it, by himself" % t)
		began = began or him.stage == "push"
		for o in crew.all:
			if o != him and him.stage == "push" and o.stage == "":
				near = minf(near, o._x.origin.distance_to(him._x.origin))
		if began and t > next and _n < 9:
			next = t + 15.0
			_log("t=%.0f pushing at s=%.0f, %.2f m across, %.1f m/s, aside %.1f, hands short %.2f %.2f" % [t, him.along(), him._x.origin.x - CareerPit.X, him.speed, him._aside, him.man.hands.gap[0], him.man.hands.gap[1]])
			var x := Transform3D(Basis(Vector3.UP, him._yaw), him._x.origin)
			_look(x * Vector3(-2.6 if _n % 2 == 0 else 2.6, 1.1, -2.4), him._x.origin + Vector3.UP * 0.35)
			Engine.time_scale = 0.02
			await get_tree().process_frame
			await get_tree().process_frame
			await _shot("push")
			Engine.time_scale = 3.0
	Engine.time_scale = 1.0
	_log("pushed %s, done after %.0f s at s=%.0f, nearest anybody rode by %.2f m (middles)" % [began, t, him.along(), near])


func _hit() -> void:
	var j := CareerPit.jump("pit_table")
	_park(float(j["end"]) + 6.0, 0.0)
	var got := []
	crew.hit.connect(func(who: String, v: float) -> void: got.append([who, v]))
	var t := 0.0
	while got.is_empty() and t < 60.0:
		await get_tree().process_frame
		t += get_process_delta_time()
	if got.is_empty():
		_log("NOBODY HIT YOU")
		return
	_log("hit by %s at %.1f m/s" % got[0])
	var him: CareerStranger = null
	for s in crew.all:
		if s.who["id"] == got[0][0]:
			him = s
	var stage := ""
	var reset := false
	t = 0.0
	var next := 0.0
	while t < 12.0:
		await get_tree().process_frame
		t += get_process_delta_time()
		if t > 0.1 and t < 0.2 and next == 0.0:
			_log("you: crashed %s, %.1f m/s; him: %s, chest %.1f m/s" % [crew.world.bike.is_crashed, crew.world.bike.linear_velocity.length(), him.stage, (him.ragdoll.bodies["torso"] as RigidBody3D).linear_velocity.length()])
		if him.stage != stage:
			stage = him.stage
			_log("t=%.1f he's '%s' at %s" % [t, stage, him.where()])
			next = t
		var at := him.man.global_position if him.stage in ["up", "walk", "lift"] else (him.ragdoll.bodies["torso"] as RigidBody3D).global_position if him.stage == "down" else him._x.origin
		_look(at + Vector3(3.4, 1.5, 1.8), at + Vector3.UP * 0.5)
		if t >= next and _n < 16:
			next = t + (0.5 if stage in ["up", "lift"] else 1.2)
			await _shot("%s_%04.1f" % [stage if stage != "" else "riding", t])
		if t > 4.0 and not reset:
			reset = true
			crew.world.main.reset_bike()
			_log("you're back at %s, crashed %s" % [crew.world.bike.global_position, crew.world.bike.is_crashed])
	_log("he's riding %s at s=%.0f, %.1f m/s" % [him.riding, him.along(), him.speed])


func _shove() -> void:
	var s: CareerStranger = crew.all[3]
	_log("rolling into %s from 5 m" % s.who["id"])
	var x := s._x
	var from := x.origin + x.basis.z * 5.0
	from.y = crew.world.terrain.get_height(from.x, from.z) + 0.45
	var crashed := []
	crew.world.bike.crashed.connect(func(r: String) -> void: crashed.append(r))
	crew.world.main._place_bike(Transform3D(Basis(Vector3.UP, s._yaw), from), -x.basis.z * 2.0)
	var d := INF
	for k in 240:
		await get_tree().physics_frame
		d = minf(d, crew.world.bike.global_position.distance_to(s._x.origin))
		if k == 200:
			_look(x.origin + Vector3(-4, 1.5, 0), x.origin)
	await _shot("shove")
	_log("rolled into %s: closest %.2f m, crashed %s, he's '%s'" % [s.who["id"], d, crashed, s.stage])
