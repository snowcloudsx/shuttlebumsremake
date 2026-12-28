extends SceneTree
## The Gravity slider (Settings > Misc): jumps, drops and a crash in the air at each setting, and races kept apart.
##   Godot --headless --audio-driver Dummy --path . -s tools/gravity_check.gd [-- --pic <file.png>]     (--pic: windowed)
var main: Node
var bike: Bike
var bad := 0
var why := ""
var pad: Transform3D
var hz := Engine.physics_ticks_per_second


func _init() -> void:
	_go.call_deferred()
	create_timer(80.0, true, false, true).timeout.connect(func() -> void:      # (a script error stops _go: don't hang)
		print("GRAV BAD  never finished")
		quit(1))


func ok(what: String, yes: bool) -> void:
	print("GRAV ", "ok   " if yes else "BAD  ", what)
	bad += int(not yes)


func _slide(v: float) -> void:
	(main.hud._w_sliders["gravity"][0] as HSlider).value = v


## Off flat ground at this much up and along: [s in the air, m up, m along, crashed]
func _jump(up: float, along: float, from := 0.0) -> Array:
	why = ""
	bike.reset_to(pad.translated(Vector3.UP * from), -pad.basis.z * along)
	for k in (int(0.5 * hz) if from == 0.0 else 1):
		await physics_frame
	var y0 := pad.origin.y
	var p0 := bike.global_position
	bike.linear_velocity.y += up
	var top := 0.0
	var t := 0.0
	for k in int(14 * hz):
		await physics_frame
		t += 1.0 / hz
		top = maxf(top, bike.global_position.y - y0)
		if (t > 0.25 and bike.since_ground < 0.05) or bike.is_crashed:
			break
	var far := Vector2(bike.global_position.x - p0.x, bike.global_position.z - p0.z).length()
	for k in int(0.8 * hz):
		await physics_frame
	return [t, top, far, bike.is_crashed]


func _go() -> void:
	var a := OS.get_cmdline_user_args()
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 60000:
		await process_frame
		if main.get("hud"):
			main.hud.settings["start_house"] = false     # (straight to the menu, not in the house)
		if main.get("hud") and main.hud._main and main.hud._main.visible and not LoadingScreen.up:
			main.hud._main.ride_pressed.emit()
			break
	while (paused or main.bike.freeze) and Time.get_ticks_msec() - t0 < 75000:
		await process_frame
	for k in 20:
		await process_frame
	bike = main.bike
	if a.has("--pic"):
		var hud: Node = main.hud
		if hud._input_ask: hud._input_ask.hide()
		hud._unlock_misc()
		hud._show_settings(true)
		hud._pick_category(hud._cat_rows.find(hud._misc_row))
		hud._gravity_picks[1].pressed.emit()
		hud._gravity_picks[1].grab_focus()
		for k in 30: await process_frame
		ok("Real life lit, slider says %s" % hud._w_sliders["gravity"][1].text, Bike.real_fall)
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(a[a.find("--pic") + 1])
		quit()
		return
	ok("starts at 100%", Bike.gravity == 1.0)
	main._make_test_pad()
	var floor_ := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = Vector3(4000, 10, 4000)
	floor_.add_child(shape)
	floor_.collision_layer = 0xFFFFFFFF
	main.add_child(floor_)
	floor_.global_position = Vector3(0, -905, 0)
	pad = Transform3D(Basis(), Vector3(0, -899.45, 0))
	for k in 5: await physics_frame
	main.set_physics_process(false)
	main.set_process(false)
	bike.crashed.connect(func(w: String) -> void: why = w)
	bike.reset_to(pad, Vector3.ZERO)
	for k in int(hz): await physics_frame
	pad.origin.y = bike.global_position.y
	var was: Array = []
	for g: float in [2.0, 1.5, 1.0, 0.5, 0.3, 0.15]:
		_slide(g)
		var j: Array = await _jump(5.0, 11.0)
		var d: Array = await _jump(0.0, 8.0, 2.5)
		ok("%3d%%: jump %.2f s, %.2f m up, %.1f m far%s; 2.5 m drop %.2f s%s" % [roundi(g * 100), j[0], j[1], j[2], " CRASHED" if j[3] else "", d[0], " CRASHED" if d[3] else ""],
			is_equal_approx(Bike.gravity, g) and not j[3] and not d[3] and (was.is_empty() or (j[0] > was[0] and j[1] > was[1])))
		was = j
	# the two presets: from the slider's 15 %, to real life, the slider again, and back to the game's
	var hud: Node = main.hud
	hud._gravity_picks[1].pressed.emit()
	ok("Real life: 9.81 up and down (%.2f, %.2f), slider says %s" % [Bike.air_gravity(5.0), Bike.air_gravity(-5.0), hud._w_sliders["gravity"][1].text],
		Bike.real_fall and is_equal_approx(Bike.air_gravity(5.0), 9.81) and is_equal_approx(Bike.air_gravity(-5.0), 9.81))
	var rl: Array = await _jump(5.0, 11.0)
	ok("Real life: jump %.2f s, %.2f m up, %.1f m far%s" % [rl[0], rl[1], rl[2], " CRASHED" if rl[3] else ""], not rl[3] and rl[0] > 0.8 and rl[0] < 1.35)      # (the body reaches the bike down to land, so it touches a little early)
	_slide(0.5)
	ok("then the slider: 50%, no preset", not Bike.real_fall and Bike.gravity == 0.5 and hud._w_sliders["gravity"][1].text == "50%")
	hud._gravity_picks[0].pressed.emit()
	ok("Game default: 100%", not Bike.real_fall and Bike.gravity == 1.0 and Bike.gravity_tag() == "" and hud._w_sliders["gravity"][0].value == 1.0)
	# thrown off up there: you and the bike come down as slowly
	for g: float in [1.0, 0.15]:
		_slide(g)
		bike.reset_to(pad.translated(Vector3.UP * 6.0), Vector3(0, 0, -6))
		for k in 30: await physics_frame
		bike._do_crash("test")
		await physics_frame
		await physics_frame
		var torso: RigidBody3D = main.ragdoll.bodies["torso"] if main.ragdoll else null
		if torso == null:
			ok("ragdoll there", false)
			break
		var v0 := torso.linear_velocity.y
		var b0 := bike.linear_velocity.y
		for k in int(0.4 * hz): await physics_frame
		var ar := (torso.linear_velocity.y - v0) / 0.4
		var ab := (bike.linear_velocity.y - b0) / 0.4
		ok("%3d%%: crashed in the air: you fall at %.1f, the bike at %.1f m/s2" % [roundi(g * 100), -ar, -ab], absf(-ab - 9.81 * g) < 1.5 and absf(-ar - 9.81 * g) < 2.5)
		main.ragdoll.free()
		main.ragdoll = null
	bike.reset_to(pad, Vector3.ZERO)
	# races
	_slide(1.0)
	var r: Race = main.race
	r.track = {"id": "map-test", "name": "Test", "ranked": true, "version": 1, "checkpoints": [], "start": {}, "finish": {}}
	r._on_gravity = Bike.gravity_tag()
	var normal := r._ghost_path()
	ok("100%% counts: %s" % r._track_line(), r._ranked() and not r._apart() and normal.ends_with("map-test.ghost"))
	r.active = true
	r._run = {"t": 1.0, "next": 0, "splits": [] as Array[int], "frames": []}
	_slide(0.5)
	r.tick(0.0)
	ok("changed in a run: run over, '%s'" % r._clock_delta.text, r._run.is_empty())
	ok("50%% doesn't count: %s, %s" % [r._track_line(), r._ghost_path()], not r._ranked() and r._ghost_path().ends_with("map-test-g50.ghost") and r._ghost_path(false) == normal)
	r._run = {"t": 1.0, "next": 0, "splits": [] as Array[int], "frames": []}
	_slide(1.0)
	r.tick(0.0)
	ok("back to 100% in a run: over too, and counts again", r._run.is_empty() and r._ranked() and r._ghost_path() == normal)
	main.hud._gravity_picks[1].pressed.emit()
	ok("Real life doesn't count: %s, %s" % [r._track_line(), r._ghost_path()], not r._ranked() and r._ghost_path().ends_with("map-test-real.ghost"))
	main.hud._gravity_picks[0].pressed.emit()
	ok("the Workshop's jumps stay the same at 50%", _layout(0.5) == _layout(1.0))
	print("GRAV DONE: ", "ALL OK" if bad == 0 else "%d BAD" % bad)
	quit()


func _layout(g: float) -> float:
	Bike.gravity = g
	var v := Bike.flight_speed(8.0, 0.0, deg_to_rad(30.0))
	Bike.gravity = 1.0
	return v
