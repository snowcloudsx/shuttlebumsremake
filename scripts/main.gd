extends Node3D
## Builds the world, wires input to the bike, handles crash / reset / menu.
## Run with `-- --autotest <dir>` to drive a scripted ride, print telemetry and save screenshots.

var terrain: Terrain
var bike: Bike
var cam: ChaseCam
var hud: Hud
var ragdoll: Ragdoll
var build: BuildMode
var _test_pad := Transform3D()
var _use_pad := false

var _auto := false
var _auto_dir := ""
var _auto_t := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var args := OS.get_cmdline_user_args()
	var ai := args.find("--autotest")
	if ai >= 0:
		_auto = true
		_auto_dir = args[ai + 1] if args.size() > ai + 1 else "user://"
	_setup_input()
	_setup_env()
	terrain = Terrain.new()
	terrain.process_mode = Node.PROCESS_MODE_PAUSABLE
	var t0 := Time.get_ticks_msec()
	terrain.generate(1337)
	print("terrain generated in %d ms" % (Time.get_ticks_msec() - t0))
	add_child(terrain)
	bike = Bike.new()
	bike.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(bike)
	bike.crashed.connect(_on_crash)
	cam = ChaseCam.new()
	cam.process_mode = Node.PROCESS_MODE_PAUSABLE
	cam.bike = bike
	cam.terrain = terrain
	add_child(cam)
	cam.make_current()
	hud = Hud.new()
	add_child(hud)
	hud.bike = bike
	hud.reset_requested.connect(reset_bike)
	add_child(TouchControls.new())
	add_child(Backdrop.new())
	build = BuildMode.new()
	build.terrain = terrain
	add_child(build)
	build.exited.connect(_on_build_exited)
	if _auto and not args.has("--terrain"):
		_make_test_pad()
	hud.settings_changed.connect(_apply_settings)
	_apply_settings()
	reset_bike()


func _setup_env() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var psm := ProceduralSkyMaterial.new()
	psm.sky_top_color = Color(0.30, 0.48, 0.76)
	psm.sky_horizon_color = Color(0.86, 0.98, 0.99)
	psm.sky_curve = 0.06
	psm.ground_horizon_color = Color(0.47, 0.44, 0.43)
	psm.ground_bottom_color = Color(0.44, 0.41, 0.40)
	psm.ground_curve = 0.015
	psm.sun_angle_max = 20.0
	sky.sky_material = psm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.58, 0.54)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, 35, 0)
	sun.light_energy = 0.85
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 70.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	add_child(sun)


# ------------------------------------------------------------------ input

func _add_action(action: String, events: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.15)
	for e: InputEvent in events:
		InputMap.action_add_event(action, e)


func _key(k: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = k
	return e


func _joy_axis(axis: JoyAxis, v: float) -> InputEventJoypadMotion:
	var e := InputEventJoypadMotion.new()
	e.axis = axis
	e.axis_value = v
	return e


func _joy_btn(b: JoyButton) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.button_index = b
	return e


func _setup_input() -> void:
	_add_action("throttle", [_key(KEY_W), _joy_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)])
	_add_action("brake", [_key(KEY_S), _joy_axis(JOY_AXIS_TRIGGER_LEFT, 1.0)])
	_add_action("steer_left", [_key(KEY_A), _joy_axis(JOY_AXIS_LEFT_X, -1.0)])
	_add_action("steer_right", [_key(KEY_D), _joy_axis(JOY_AXIS_LEFT_X, 1.0)])
	_add_action("lean_back", [_key(KEY_DOWN), _joy_axis(JOY_AXIS_RIGHT_Y, 1.0)])
	_add_action("lean_forward", [_key(KEY_UP), _joy_axis(JOY_AXIS_RIGHT_Y, -1.0)])
	_add_action("whip_left", [_key(KEY_LEFT), _key(KEY_Q), _joy_axis(JOY_AXIS_RIGHT_X, -1.0)])
	_add_action("whip_right", [_key(KEY_RIGHT), _key(KEY_E), _joy_axis(JOY_AXIS_RIGHT_X, 1.0)])
	_add_action("pop", [_key(KEY_SPACE), _joy_btn(JOY_BUTTON_A)])
	_add_action("reset", [_key(KEY_R), _joy_btn(JOY_BUTTON_Y)])
	_add_action("menu", [_key(KEY_ESCAPE), _joy_btn(JOY_BUTTON_START)])


func _unhandled_input(event: InputEvent) -> void:
	if _auto:
		return
	if event.is_action_pressed("build_toggle") and not hud.is_menu_open():
		if build.active:
			build.exit()
		else:
			_enter_build()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("menu"):
		hud.toggle_menu()
	elif build.active:
		return
	elif event.is_action_pressed("reset") and not hud.is_menu_open():
		reset_bike()


func _apply_settings() -> void:
	var s := hud.settings
	cam.distance = s["cam_distance"]
	cam.height = s["cam_height"]
	cam.fov = s["fov"]
	bike.steer_sensitivity = s["steer_sens"]
	bike.whip_strength = s["whip_strength"]
	bike.pop_strength = s["pop_strength"]


func _physics_process(delta: float) -> void:
	if get_tree().paused:
		return
	if build.active and not _auto:
		return
	if _auto:
		_auto_drive(delta)
	else:
		var inv := -1.0 if hud.settings["invert_lean"] else 1.0
		bike.in_throttle = Input.get_action_strength("throttle")
		bike.in_brake = Input.get_action_strength("brake")
		bike.in_steer = Input.get_axis("steer_left", "steer_right")
		bike.in_pitch = Input.get_axis("lean_forward", "lean_back") * inv
		bike.in_whip = Input.get_axis("whip_left", "whip_right")
		bike.in_pop = Input.is_action_pressed("pop")
	if bike.global_position.y < (-460.0 if _use_pad else -120.0):
		reset_bike()


# ------------------------------------------------------------------ crash / reset

func _on_crash(reason: String) -> void:
	hud.show_crash(reason + "  -  Y / R to reset")
	ragdoll = Ragdoll.new()
	ragdoll.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(ragdoll)
	ragdoll.build(bike.rider, bike.linear_velocity, bike.angular_velocity, bike.global_transform * Bike.RIDER_COM)
	if _auto:
		_st["crash_t"] = _auto_t


func reset_bike() -> void:
	if ragdoll:
		ragdoll.queue_free()
		ragdoll = null
	bike.reset_to(_test_pad if _use_pad else terrain.spawn_transform())
	hud.show_crash("")
	cam.snap()


# ------------------------------------------------------------------ trail builder

var _pre_build := Transform3D()


func _enter_build() -> void:
	_pre_build = bike.global_transform
	bike.freeze = true
	var f := -bike.global_transform.basis.z
	build.enter(bike.global_position, Vector3(f.x, 0, f.z).normalized() if Vector2(f.x, f.z).length() > 0.1 else Vector3.FORWARD)


func _on_build_exited() -> void:
	bike.freeze = false
	if bike.is_crashed:
		reset_bike()
	else:
		# put the rider back where they were, on the (possibly reshaped) ground
		var f := -_pre_build.basis.z
		f.y = 0.0
		var p := _pre_build.origin
		p.y = terrain.get_height(p.x, p.z)
		bike.reset_to(Transform3D(Basis.looking_at(f.normalized() if f.length() > 0.1 else Vector3.FORWARD, Vector3.UP), p))
	cam.make_current()
	cam.snap()


## Flat 400 x 400 m slab far below the world, so physics tests don't depend on the course.
func _make_test_pad() -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(400, 2, 400)
	cs.shape = bs
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = bs.size
	mi.mesh = bm
	mi.material_override = U.mat(Color(0.62, 0.52, 0.44), 1.0)
	body.add_child(mi)
	body.position = Vector3(0, -400, 0)
	add_child(body)
	_use_pad = true
	_test_pad = Transform3D(Basis(), Vector3(0, -399, 150))


# ------------------------------------------------------------------ autotest
# Each scenario starts from a reset; inputs are a function of time.

var _sc: Array = []
var _sc_i := -1
var _st := {}


func _scenarios() -> Array:
	var pedal := func(t: float, until: float) -> float: return 1.0 if t > 0.2 and t < until else 0.0
	return [
		{"name": "standstill", "dur": 5.0, "crash": false, "f": func(_t: float) -> Dictionary: return {}},
		{"name": "cruise", "dur": 7.0, "crash": false, "f": func(t: float) -> Dictionary: return {"throttle": pedal.call(t, 7.0)}},
		{"name": "carve", "dur": 10.0, "crash": false, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 10.0), "steer": (1.0 if fmod(t, 3.0) < 1.5 else -1.0) if t > 3.0 else 0.0}},
		{"name": "pop", "dur": 7.0, "crash": false, "shots": [4.3], "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 3.7), "pop": t > 3.7 and t < 4.0}},
		{"name": "whip_return", "dur": 7.0, "crash": false, "shots": [4.35, 4.55], "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 3.7), "pop": t > 3.7 and t < 4.0, "whip": 1.0 if t > 4.05 and t < 4.4 else 0.0}},
		{"name": "whip_left_return", "dur": 7.0, "crash": false, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 3.7), "pop": t > 3.7 and t < 4.0, "whip": -1.0 if t > 4.05 and t < 4.4 else 0.0}},
		{"name": "whip_held_landing", "dur": 7.0, "crash": true, "shots": [5.2], "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 3.7), "pop": t > 3.7 and t < 4.0, "whip": 1.0 if t > 4.05 else 0.0}},
		{"name": "wheelie", "dur": 6.0, "crash": false, "shots": [3.5], "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 6.0), "pitch": 1.0 if t > 2.5 and t < 3.6 else 0.0}},
		{"name": "backflip_attempt", "dur": 7.0, "crash": true, "shots": [4.5], "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 3.7), "pop": t > 3.7 and t < 4.0, "pitch": 1.0 if t > 4.0 else 0.0}},
		{"name": "brake", "dur": 7.0, "crash": false, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 4.0), "brake": 1.0 if t > 4.0 else 0.0}},
	]


func _auto_drive(delta: float) -> void:
	if OS.get_cmdline_user_args().has("--tour"):
		_tour(delta)
		return
	if _sc.is_empty():
		_sc = _scenarios()
		var only := OS.get_cmdline_user_args().find("--only")
		if only >= 0:
			var nm: String = OS.get_cmdline_user_args()[only + 1]
			_sc = _sc.filter(func(d: Dictionary) -> bool: return d["name"] == nm)
		_next_scenario()
		return
	_auto_t += delta
	var t := _auto_t
	var sc: Dictionary = _sc[_sc_i]
	var inp: Dictionary = (sc["f"] as Callable).call(t)
	bike.in_throttle = inp.get("throttle", 0.0)
	bike.in_brake = inp.get("brake", 0.0)
	bike.in_steer = inp.get("steer", 0.0)
	bike.in_pitch = inp.get("pitch", 0.0)
	bike.in_whip = inp.get("whip", 0.0)
	bike.in_pop = inp.get("pop", false)
	var p := bike.global_position
	var gh := terrain.get_height(p.x, p.z)
	var fwd := -bike.global_transform.basis.z
	_st["max_h"] = maxf(_st["max_h"], p.y - gh - 0.42)
	_st["max_v"] = maxf(_st["max_v"], bike.speed)
	_st["max_air"] = maxf(_st["max_air"], bike.air_time)
	if not bike.is_crashed:
		_st["max_lean"] = maxf(_st["max_lean"], absf(rad_to_deg(bike.lean)))
		_st["max_pitch"] = maxf(_st["max_pitch"], rad_to_deg(asin(clampf(fwd.y, -1, 1))))
		_st["max_yaw"] = maxf(_st["max_yaw"], absf(rad_to_deg(bike.yaw_off)))
	if OS.get_cmdline_user_args().has("--verbose") and fmod(t, 0.25) < delta:
		print("  t=%5.2f h=%4.2f v=%4.1f lean=%6.1f pitch=%5.1f yaw=%6.1f st=%5.1f gnd=%s %s" % [t, p.y - gh - 0.42, bike.speed,
			rad_to_deg(bike.lean), rad_to_deg(asin(clampf(fwd.y, -1, 1))), rad_to_deg(bike.yaw_off), rad_to_deg(bike.steer), str(bike.grounded), "CRASHED" if bike.is_crashed else ""])
	var shots: Array = sc.get("shots", [])
	for s: float in shots:
		if t >= s and t - delta < s:
			_save_shot.call_deferred("%s/%s_%04.2f.png" % [_auto_dir, sc["name"], s])
	if t >= sc["dur"]:
		var ok: bool = bike.is_crashed == sc["crash"]
		print("%-18s %s  crashed=%-5s speed_max=%4.1f height_max=%4.2f air=%4.2f lean_max=%5.1f pitch_max=%5.1f yaw_max=%5.1f%s" % [
			sc["name"], "PASS" if ok else "FAIL", str(bike.is_crashed), _st["max_v"], _st["max_h"], _st["max_air"],
			_st["max_lean"], _st["max_pitch"], _st["max_yaw"], ("  crash_t=%.2f" % _st["crash_t"]) if _st.has("crash_t") else ""])
		_next_scenario()


func _next_scenario() -> void:
	_sc_i += 1
	if _sc_i >= _sc.size():
		get_tree().quit()
		return
	reset_bike()
	_auto_t = 0.0
	_st = {"max_h": 0.0, "max_v": 0.0, "max_air": 0.0, "max_lean": 0.0, "max_pitch": -90.0, "max_yaw": 0.0}


## Visual check of the course and the trail builder (screenshots only).
func _tour(delta: float) -> void:
	_auto_t += delta
	var t := _auto_t
	var shots := [0.6, 2.5, 5.0, 8.0]
	if not build.active:
		bike.in_throttle = 1.0 if t > 0.3 and t < 9.0 else 0.0
		bike.in_steer = 0.0
	for s: float in shots:
		if t >= s and t - delta < s:
			_save_shot.call_deferred("%s/tour_%04.1f.png" % [_auto_dir, s])
	if t >= 9.0 and t - delta < 9.0:
		_enter_build()
		build._use_center = true
	if t > 9.5 and t < 11.5:
		# drag a dirt line across the screen centre with the trail tool
		build.select_tool(Terrain.Tool.TRAIL)
		build.radius = 3.0
		build.focus += Vector3(1, 0, 0) * delta * 6.0
		Input.action_press("build_apply")
	elif t > 11.5 and t < 12.5:
		build.select_tool(Terrain.Tool.RAISE)
		build.radius = 7.0
		Input.action_press("build_apply")
	else:
		Input.action_release("build_apply")
	for s: float in [10.5, 12.6]:
		if t >= s and t - delta < s:
			_save_shot.call_deferred("%s/tour_build_%04.1f.png" % [_auto_dir, s])
	if t > 13.0:
		Terrain.clear_saved_edits()
		get_tree().quit()


func _save_shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
