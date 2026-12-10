extends Node3D
## Builds the world, wires input to the bike, handles crash / reset / menu.
## Run with `-- --autotest <dir>` to drive a scripted ride, print telemetry and save screenshots.

const RideAudio := preload("res://scripts/ride_audio.gd")
const RideReplay := preload("res://scripts/ride_replay.gd")
const EditorFeatures := preload("res://scripts/editor_features.gd")

var weather: Weather
var terrain: Terrain
var bike: Bike
var cam: ChaseCam
var hud: Hud
var ragdoll: Ragdoll
var ambience: Ambience
var build: BuildMode
var ride_audio: RideAudio
var replay: RideReplay
var community: Community
var race: Race
var net: Net
var net_hud: NetHud
var touch: TouchControls
var _touch_was_visible := false
var _test_pad := Transform3D()
var _use_pad := false
var _use_rollers := false
var _editor_start: Dictionary = {}
var start_wheel: StartWheel
var _editor_touch_visible := false
var _web := OS.has_feature("web")

var _auto := false
var _auto_dir := ""
var _auto_t := 0.0

var map_name := "Green Hills"
var ruts: CarveRuts            # persistent carve scars (day2video4)
var canopy: CanopyLight
var features: Node3D


func _ready() -> void:
	var render_job := _arg_after("--render-replay")    # a desktop replay video render (RideReplay)
	if render_job == "" and Updater.boot(get_tree()):
		process_mode = Node.PROCESS_MODE_DISABLED     # restarting into a downloaded update
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	var joining := Net.pending_join != ""     # Join on a friend downloaded their map: ride straight in
	if _web:
		# MSAA, LOD, shadows and view distance come from the Graphics settings (Graphics.apply)
		Engine.max_physics_steps_per_frame = 4
	var args := OS.get_cmdline_user_args()
	var ai := args.find("--autotest")
	if ai >= 0:
		_auto = true
		_auto_dir = args[ai + 1] if args.size() > ai + 1 else "user://"
		# fast-forward: run K physics ticks per real frame while each tick stays 1/120 s,
		# so the physics is identical to the game, just simulated faster (not for screenshots)
		if not args.has("--tour") and not args.has("--realtime"):
			var k := 8
			Engine.physics_ticks_per_second = 120 * k
			Engine.time_scale = float(k)
			Engine.max_physics_steps_per_frame = 16 * k
	_setup_input()
	_setup_env()
	CoEdit.recover_backup()        # a co-editing session's leftover backup of your own map
	terrain = Terrain.new()
	terrain.process_mode = Node.PROCESS_MODE_PAUSABLE
	var t0 := Time.get_ticks_msec()
	terrain.generate(1337)
	map_name = terrain.map_title()
	Weather.map_mood = terrain.style        # 0 Green Hills, 1 Ridgelands, 2 Badlands, 3 Forest
	print("terrain generated in %d ms" % (Time.get_ticks_msec() - t0))
	add_child(terrain)
	features = EditorFeatures.new()
	features.terrain = terrain
	add_child(features)
	add_child(TrailRocks.create(terrain))
	add_child(TrailProps.create(terrain))
	var trail_ground := TrailGround.create(terrain)   # sandy jump sections, scrub + pines (day2video3)
	add_child(trail_ground)
	add_child(Undergrowth.create(terrain))              # ferns / bushes beside the trails (day2video2)
	var scenery := MapScenery.create(terrain)          # Forest trees + lake / Badlands junipers, vista ring
	add_child(scenery)
	canopy = CanopyLight.create(terrain, weather, trail_ground)   # dappled light under trees (day2video4)
	canopy.scenery = scenery
	add_child(canopy)
	bike = Bike.new()
	bike.terrain = terrain
	bike.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(bike)
	add_child(TireTracks.new(bike))
	ruts = CarveRuts.new(bike, map_name)
	add_child(ruts)
	bike.crashed.connect(_on_crash)
	bike.crashed.connect(func(_r: String) -> void: _rumble(0.6, 1.0, 0.45))
	bike.landed.connect(func(load: float) -> void:
		var k := smoothstep(1.0, 9.0, load)
		if k > 0.05:
			_rumble(0.25 + 0.5 * k, 0.9 * k, 0.12 + 0.18 * k))
	weather.attach_flashlight(bike)
	cam = ChaseCam.new()
	cam.process_mode = Node.PROCESS_MODE_PAUSABLE
	cam.bike = bike
	cam.terrain = terrain
	add_child(cam)
	cam.make_current()
	ride_audio = RideAudio.new()
	ride_audio.bike = bike
	ride_audio.terrain = terrain
	add_child(ride_audio)
	hud = Hud.new()
	hud.map_name = map_name
	add_child(hud)
	hud.bike = bike
	hud.reset_requested.connect(reset_bike)
	bike.landed.connect(hud.show_landing)
	hud.replay_requested.connect(_watch_replay)
	hud.route_requested.connect(_switch_route)
	hud.editor_requested.connect(_open_editor_from_pause)
	hud.ride_requested.connect(_start_ride)
	hud.main_menu_requested.connect(_show_main_menu)
	hud.park_requested.connect(_start_park)
	replay = RideReplay.new()
	replay.bike = bike
	replay.terrain = terrain
	replay.audio = ride_audio
	replay.map_name = map_name
	community = Community.new()
	community.terrain = terrain
	add_child(community)
	community.map_loading.connect(func() -> void:
		get_tree().paused = false
		get_tree().reload_current_scene())
	community.closed.connect(func() -> void:
		if race:
			race.refresh()      # a share or download can change which leaderboard this map has
		if net:
			net.refresh_map()   # sharing it makes it joinable by its id
		hud.show()
		hud.refresh_profile()
		touch.visible = _touch_was_visible)
	hud.community_requested.connect(func(section: String) -> void:
		if build.active or community.visible:
			return
		_touch_was_visible = touch.visible
		touch.hide()
		hud.hide()
		if net:
			community.current_map_key = str(net.map.get("key", ""))
			community.current_map_name = str(net.map.get("name", ""))
			community.net = net
		community.open(section))
	add_child(replay)
	replay.closed.connect(_return_from_replay)
	replay.edit_requested.connect(_edit_replay_location)
	touch = TouchControls.new()
	add_child(touch)
	build = BuildMode.new()
	build.terrain = terrain
	build.features = features
	add_child(build)
	race = Race.new()
	add_child(race)
	race.setup(terrain, bike, hud)
	hud.leaderboard_requested.connect(race.open_leaderboard)
	hud.race_requested.connect(_set_race_mode)
	net = Net.new()
	net.bike = bike
	net.terrain = terrain
	add_child(net)
	net_hud = NetHud.new()
	net_hud.net = net
	net_hud.hud = hud
	add_child(net_hud)
	hud.look_changed.connect(net.look_changed)
	community.join_requested.connect(func(rider: String) -> void:
		if rider != "":
			net.join(rider)
		if hud.is_main_menu_open():
			hud.leave_main_menu()
			_start_ride(false))
	build.exited.connect(_on_build_exited)
	if render_job == "":
		add_child(Updater.new())              # desktop auto-update (Settings > Auto-update)
	var co := CoEdit.ensure(get_tree())       # Workshop co-editing (lives across scene reloads)
	co.attach(terrain, build)
	build.test_requested.connect(_start_editor_test)
	# riding in a build session: one shared room for the session (Race.map_identity)
	var co_was := [co.ride_key()]
	co.changed.connect(func() -> void:
		if co.ride_key() != co_was[0]:
			co_was[0] = co.ride_key()
			net.refresh_map())
	start_wheel = StartWheel.new()
	hud.add_child(start_wheel)
	start_wheel.picked.connect(_on_start_picked)
	build.start_wheel_requested.connect(func() -> void: _open_start_wheel(false))
	if _auto and not args.has("--terrain"):
		_make_test_pad()
	hud.settings_changed.connect(_apply_settings)
	# -- --weather <preset name, e.g. storm> --time <hour>: for screenshots / quick checks
	var wa := args.find("--weather")
	if wa >= 0 and args.size() > wa + 1:
		var names := Weather.PRESETS.map(func(n: String) -> String: return n.to_lower().replace(" ", "_"))
		var wi: int = names.find(args[wa + 1].to_lower())
		if wi >= 0:
			Weather.use_preset(hud.settings, wi)
	var ca := args.find("--cam")
	if ca >= 0 and args.size() > ca + 1:
		hud.settings["cam_mode"] = int(args[ca + 1])
	var ta := args.find("--time")
	if ta >= 0 and args.size() > ta + 1:
		hud.settings["w_time"] = float(args[ta + 1])
	if _web:
		get_viewport().size_changed.connect(_apply_web_resolution)
	_apply_settings()
	reset_bike()
	if _web:
		bike.warmup_dust()
		build.warmup_cursor(bike.global_position + Vector3.UP * 0.4)
	if render_job != "":
		_render_replay(render_job)
	elif CoEdit.instance.resume and not _auto:
		# back from loading a co-editing session's map: straight into the Workshop
		CoEdit.instance.resume = false
		_start_ride(false)
		_enter_build_at(CoEdit.instance.resume_at, CoEdit.instance.resume_dir)
	elif joining and not _auto:
		_start_ride(false)
	elif not _auto:
		_show_main_menu()


func _arg_after(flag: String) -> String:
	var args := OS.get_cmdline_user_args()
	var i := args.find(flag)
	return args[i + 1] if i >= 0 and args.size() > i + 1 else ""


## This copy of the game was started by the replay's "Save video" (Movie Maker mode) to render
## a clip: no menus or updates, Ultra graphics if asked (not saved to your settings), then the
## replay records the job and quits.
func _render_replay(job: String) -> void:
	hud.hide()
	touch.hide()
	var cfg := ConfigFile.new()
	cfg.load(job.get_basename() + ".cfg")
	var s: Dictionary = hud.settings.duplicate()
	var ultra := bool(cfg.get_value("render", "ultra", true))
	if ultra:
		Graphics.use_preset(s, Graphics.PRESETS.size() - 1)
	s["gfx_vsync"] = false
	s["gfx_fps"] = 0
	var cull: Array[Node] = [features]
	Graphics.apply(self, s, cam, terrain, cull, false)
	weather.apply(hud.settings)
	bike.set_contact_shadow(not Graphics.shadows_on(s))
	if ultra:
		RenderingServer.directional_shadow_atlas_set_size(8192, true)   # crisper sun shadows at 4K
	get_tree().paused = true                   # like watching a replay from the pause menu
	replay.render_job(job)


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
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.3
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, 35, 0)
	sun.light_energy = 0.85
	sun.shadow_enabled = false   # set by Graphics.apply from the Shadows setting
	sun.directional_shadow_max_distance = 70.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	add_child(sun)
	weather = Weather.new()
	add_child(weather)
	ambience = Ambience.new()
	ambience.weather = weather
	add_child(ambience)
	weather.setup(env, sun)
	if canopy:
		canopy.weather = weather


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


## Controller vibration (Settings > Controller vibration): every connected pad.
func _rumble(weak: float, strong: float, duration: float) -> void:
	if not bool(hud.settings.get("vibration", true)) or _auto:
		return
	for d in Input.get_connected_joypads():
		Input.start_joy_vibration(d, clampf(weak, 0.0, 1.0), clampf(strong, 0.0, 1.0), duration)


var _slide_rumble_t := 0.0


## Skids and shlarps rumble while they last (light: the weak motor, the strong one only in a
## full slide).
func _rumble_ride(delta: float) -> void:
	_slide_rumble_t -= delta
	if _slide_rumble_t > 0.0 or bike.is_crashed or hud.is_menu_open() or build.active:
		return
	var skid := maxf(bike.contact_skid[0], bike.contact_skid[1]) * smoothstep(2.0, 8.0, bike.speed)
	var k := maxf(bike.slide, skid * 0.6)
	if k > 0.08:
		_rumble(0.15 + 0.35 * k, 0.4 * bike.slide, 0.12)
		_slide_rumble_t = 0.1


func _setup_input() -> void:
	_add_action("throttle", [_key(KEY_W), _joy_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)])
	_add_action("brake", [_key(KEY_S), _joy_axis(JOY_AXIS_TRIGGER_LEFT, 1.0)])
	_add_action("steer_left", [_key(KEY_A), _joy_axis(JOY_AXIS_LEFT_X, -1.0)])
	_add_action("steer_right", [_key(KEY_D), _joy_axis(JOY_AXIS_LEFT_X, 1.0)])
	_add_action("lean_back", [_key(KEY_DOWN), _joy_axis(JOY_AXIS_RIGHT_Y, 1.0)])
	_add_action("lean_forward", [_key(KEY_UP), _joy_axis(JOY_AXIS_RIGHT_Y, -1.0)])
	_add_action("whip_left", [_key(KEY_LEFT), _joy_axis(JOY_AXIS_RIGHT_X, -1.0)])
	_add_action("whip_right", [_key(KEY_RIGHT), _joy_axis(JOY_AXIS_RIGHT_X, 1.0)])
	_add_action("whip_q", [_key(KEY_Q), _joy_btn(JOY_BUTTON_LEFT_SHOULDER)])
	_add_action("whip_e", [_key(KEY_E), _joy_btn(JOY_BUTTON_RIGHT_SHOULDER)])
	_add_action("menu_back", [_joy_btn(JOY_BUTTON_B)])      # B: back out of menus (Esc does it on keys)
	# the built-in UI actions have no pad buttons in this project: A presses the focused button,
	# B cancels (D-pad / left stick already move the focus)
	_add_action("ui_accept", [_joy_btn(JOY_BUTTON_A)])
	_add_action("ui_cancel", [_joy_btn(JOY_BUTTON_B)])
	_add_action("pop", [_key(KEY_SPACE), _joy_btn(JOY_BUTTON_A)])
	_add_action("reset", [_key(KEY_R), _joy_btn(JOY_BUTTON_Y)])
	_add_action("camera_cycle", [_key(KEY_V), _joy_btn(JOY_BUTTON_DPAD_UP)])
	_add_action("start_wheel", [_key(KEY_G), _joy_btn(JOY_BUTTON_DPAD_DOWN)])   # hold: start-flag wheel
	_add_action("keep_line", [_key(KEY_K), _joy_btn(JOY_BUTTON_DPAD_LEFT)])     # traced test ride: keep this line
	_add_action("menu", [_key(KEY_ESCAPE), _joy_btn(JOY_BUTTON_START)])


func _unhandled_input(event: InputEvent) -> void:
	if _auto:
		return
	if community.visible:
		return
	if hud.is_main_menu_open():
		if event.is_action_pressed("menu") or event.is_action_pressed("menu_back"):
			hud.main_menu_back()
		return
	if event.is_action_pressed("menu_back") and hud.is_menu_open() and not build.active:
		hud.menu_back()
		get_viewport().set_input_as_handled()
		return
	if replay.active:
		if event.is_action_pressed("menu"):
			replay.close()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("camera_cycle") and not build.active and not hud.is_menu_open():
		var next := (cam.mode + 1) % ChaseCam.Mode.size()
		hud.settings["cam_mode"] = next
		cam.set_mode(next)
		cam.show_mode_name()
		hud.sync_camera_view()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("build_toggle") and not hud.is_menu_open():
		if build.active:
			build.exit()
		else:
			_enter_build()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("menu") and not build.active:
		_sync_race_menu()
		hud.set_replay_available(replay.has_clip() and not build.active)
		hud.set_roller_route(terrain.has_roller_line and not build.active, _use_rollers)
		hud.toggle_menu()
	elif build.active:
		return
	elif event.is_action_pressed("keep_line") and _tracing() and not hud.is_menu_open():
		_keep_trace()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("start_wheel") and not hud.is_menu_open() and not race.active:
		_open_start_wheel(true)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("reset") and not hud.is_menu_open():
		reset_bike()


# ------------------------------------------------------------------ start flags

## Every start on the map for the start wheel: the map's own start, the roller line, and the
## start flags placed in the Workshop (shared with a build session).
func _start_entries() -> Array:
	var cam3d := get_viewport().get_camera_3d()
	var here := cam3d.global_position if cam3d else bike.global_position
	var dist := func(p: Vector3) -> String:
		var d := Vector2(p.x - here.x, p.z - here.z).length()
		return "%d m away" % roundi(d) if d >= 1000.0 or d < 10.0 else "%d m" % roundi(d)
	var out := []
	var xf := terrain.spawn_transform()
	out.append({"name": "Trail start", "xf": xf, "speed": 0.0, "kind": "trail", "note": dist.call(xf.origin)})
	if terrain.has_roller_line:
		var rx := terrain.roller_spawn_transform()
		out.append({"name": "Roller line", "xf": rx, "speed": 0.0, "kind": "rollers", "note": dist.call(rx.origin)})
	var spawns: Array = terrain.editor_data.get("spawns", [])
	for i in spawns.size():
		var s: Dictionary = spawns[i]
		var sx := BuildMode.start_xf(terrain, s)
		var kmh := float(s.get("speed", 0.0))
		out.append({"name": BuildMode.start_name(spawns, i), "xf": sx, "speed": kmh / 3.6, "kind": "flag",
			"start": s, "note": ("%.0f km/h · " % kmh if kmh > 0.5 else "") + str(dist.call(sx.origin))})
	return out


func _open_start_wheel(hold: bool) -> void:
	if start_wheel.is_open():
		return
	start_wheel.open(_start_entries(), hold)


func _on_start_picked(e: Dictionary) -> void:
	var kind := str(e.get("kind", ""))
	if build.active:
		if kind == "flag":
			build.ride_from(e["start"])          # leaves the Workshop and rides from the flag
		else:
			build.exit()
			_ride_route(kind == "rollers")
		return
	if kind == "flag":
		race.leave()
		_use_rollers = false
		_use_pad = false
		var sx: Transform3D = e["xf"]
		_editor_start = {"spawn": sx, "velocity": -sx.basis.z * float(e.get("speed", 0.0))}
		reset_bike()                            # R keeps restarting from this flag
	else:
		_ride_route(kind == "rollers")


func _ride_route(rollers: bool) -> void:
	race.leave()
	_use_pad = false
	_use_rollers = rollers and terrain.has_roller_line
	_editor_start.clear()
	reset_bike()


func _apply_settings() -> void:
	var s := hud.settings
	if _web:
		_apply_web_resolution()
	cam.distance = s["cam_distance"]
	cam.height = s["cam_height"]
	cam.base_fov = s["fov"]
	cam.ride_motion = s["ride_motion"]
	HeadCam.fisheye = float(s.get("fisheye", HeadCam.FISHEYE))
	Bike.TireDust.roost_enabled = bool(s.get("dust_roost", true))
	if int(s.get("cam_mode", 0)) != cam.mode:
		cam.set_mode(int(s.get("cam_mode", 0)))
	ride_audio.volume = s["ride_volume"]
	if ambience:
		ambience.volume = float(s.get("amb_volume", 0.7))
	bike.steer_sensitivity = s["steer_sens"]
	bike.whip_strength = s["whip_strength"]
	bike.pop_strength = s["pop_strength"]
	bike.beta_whip = bool(s["beta_whip"]) and not _auto
	if net:
		net.enabled = bool(s.get("online", true))
		net.show_riders = bool(s.get("show_riders", true))
	build.apply_camera_settings(s)
	_apply_graphics()


func _apply_graphics() -> void:
	var cull: Array[Node] = [features]
	Graphics.apply(self, hud.settings, cam, terrain, cull, _web)
	weather.apply(hud.settings)
	# the cheap contact-shadow quad only stands in when real sun shadows are off
	bike.set_contact_shadow(not Graphics.shadows_on(hud.settings))


func _apply_web_resolution() -> void:
	var viewport := get_viewport()
	var quality := clampi(int(hud.settings["web_quality"]), 0, 2)
	var scale: float = [0.68, 0.84, 1.0][quality]
	if quality < 2:
		# A high-DPI or fullscreen canvas should not silently increase the 3D pixel budget.
		var budget := Vector2(960, 540) if quality == 0 else Vector2(1280, 720)
		var canvas := viewport.get_visible_rect().size
		scale = minf(scale, minf(budget.x / maxf(canvas.x, 1.0), budget.y / maxf(canvas.y, 1.0)))
	if not is_equal_approx(viewport.scaling_3d_scale, scale):
		viewport.scaling_3d_scale = scale


func _physics_process(delta: float) -> void:
	if get_tree().paused:
		return
	if build.active and not _auto:
		return
	if _auto:
		_auto_drive(delta)
	else:
		hud.update_run(delta)
		replay.record(delta, ragdoll)
		var tracing := _tracing()
		if tracing:
			build.tracer.record(bike, delta)
		if tracing != hud.tracing:
			hud.tracing = tracing
			hud._build_hints()
		race.show_ghost = bool(hud.settings.get("ghost", true))
		race.tick(delta)
		var inv := -1.0 if hud.settings["invert_lean"] else 1.0
		bike.in_throttle = Input.get_action_strength("throttle")
		bike.in_brake = Input.get_action_strength("brake")
		bike.in_steer = Input.get_axis("steer_left", "steer_right")
		bike.in_pitch = Input.get_axis("lean_forward", "lean_back") * inv
		bike.in_rear_whip = Input.get_axis("whip_left", "whip_right") if bike.beta_whip else 0.0
		var standard_whip := 0.0 if bike.beta_whip else Input.get_axis("whip_left", "whip_right")
		var extra_whip := Input.get_axis("whip_q", "whip_e") if hud.settings["qe_whips"] else 0.0
		bike.in_whip = clampf(standard_whip + extra_whip, -1.0, 1.0)
		bike.in_pop = Input.is_action_pressed("pop")
		_rumble_ride(delta)
		if net_hud.typing:
			bike.in_throttle = 0.0      # typing a chat message: the keys are for the text box
			bike.in_brake = 0.0
			bike.in_steer = 0.0
			bike.in_pitch = 0.0
			bike.in_rear_whip = 0.0
			bike.in_whip = 0.0
			bike.in_pop = false
	if bike.global_position.y < (-460.0 if _use_pad else -120.0):
		reset_bike()


## Multiplayer is on while you're out riding: not on the main menu (or the Garage behind it),
## in the Workshop or watching a replay. The pause menu and Community keep you connected.
func _process(_delta: float) -> void:
	if net:
		var riding := not hud.is_main_menu_open() and not build.active and not replay.active
		net.want = riding and (not _auto or OS.get_cmdline_user_args().has("--online"))


# ------------------------------------------------------------------ crash / reset

func _on_crash(reason: String) -> void:
	hud.show_crash(reason + "  -  Y / R to reset")
	ragdoll = Ragdoll.new()
	ragdoll.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(ragdoll)
	ragdoll.build(bike.rider, bike.linear_velocity, bike.angular_velocity, bike.global_transform * Bike.RIDER_COM)
	cam.crash_focus = ragdoll.bodies.get("torso")      # the camera follows the rider, not the bike
	if _auto:
		_st["crash_t"] = _auto_t


func reset_bike() -> void:
	if ragdoll:
		ragdoll.queue_free()
		ragdoll = null
	cam.crash_focus = null
	var spawn := terrain.roller_spawn_transform() if _use_rollers else terrain.spawn_transform()
	if _use_pad:
		bike.reset_to(_test_pad)
	elif race != null and race.active:
		bike.reset_to(race.spawn())
	elif not _editor_start.is_empty():
		bike.reset_to(_editor_start.spawn, _editor_start.velocity)
		if build.trace_on:
			build.tracer.begin_attempt()      # each restart is a new traced attempt
	else:
		bike.reset_to(spawn)
	if race:
		race.on_reset()
	ride_audio.reset()
	replay.clear()
	hud.reset_run()
	hud.show_crash("")
	cam.snap()


# ------------------------------------------------------------------ main menu

func _show_main_menu() -> void:
	_touch_was_visible = touch.visible
	touch.hide()
	race.leave()
	_sync_race_menu()
	hud.show_main_menu(terrain.has_roller_line)


## Race mode (RACE on the main menu, Race mode in the pause menu): spawn behind the start gate
## with the clock and ghost; off again is plain free riding.
func _set_race_mode(on: bool) -> void:
	touch.visible = _touch_was_visible
	if on and race.has_track():
		_use_rollers = false
		_use_pad = false
		_editor_start.clear()
		race.enter()
	else:
		race.leave()
	_sync_race_menu()
	reset_bike()


func _sync_race_menu() -> void:
	hud.set_race(race.has_track(), race.active, bool(race.track.get("ranked", false)))


## Main menu > Ride / Roller line: fresh run on the chosen route.
func _start_ride(rollers: bool) -> void:
	race.leave()
	touch.visible = _touch_was_visible
	_use_rollers = rollers and terrain.has_roller_line
	_editor_start.clear()
	reset_bike()


func _switch_route() -> void:
	if build.active or not terrain.has_roller_line or not hud.is_menu_open():
		return
	_use_rollers = not _use_rollers
	_editor_start.clear()
	hud.toggle_menu()
	reset_bike()


func _watch_replay() -> void:
	if not hud.is_menu_open() or build.active or not replay.has_clip():
		return
	_touch_was_visible = touch.visible
	touch.hide()
	hud.hide()
	replay.open(ragdoll)


func _return_from_replay() -> void:
	cam.make_current()
	hud.show()
	touch.visible = _touch_was_visible
	hud.focus_replay()


# ------------------------------------------------------------------ trail builder

var _pre_build := Transform3D()


func _enter_build() -> void:
	var f := -bike.global_transform.basis.z
	_enter_build_at(bike.global_position, Vector3(f.x, 0, f.z).normalized() if Vector2(f.x, f.z).length() > 0.1 else Vector3.FORWARD)


func _open_editor_from_pause() -> void:
	if hud.is_menu_open() and not build.active:
		hud.toggle_menu()
		_enter_build()


func _edit_replay_location(point: Vector3, heading: Vector3, guide: PackedVector3Array) -> void:
	if hud.is_menu_open():
		hud.toggle_menu()
	_enter_build_at(point, heading, guide)


func _enter_build_at(point: Vector3, heading: Vector3, guide := PackedVector3Array()) -> void:
	_pre_build = bike.global_transform
	_editor_start.clear()
	bike.freeze = true
	bike.hide()
	if is_instance_valid(ragdoll):
		ragdoll.hide()
	ride_audio.reset()
	replay.clear()
	_editor_touch_visible = touch.visible
	touch.hide()
	hud.hide()
	build.enter(point, heading, guide)


func _leave_editor() -> void:
	bike.freeze = false
	bike.show()
	touch.visible = _editor_touch_visible
	hud.show()
	cam.make_current()


func _start_editor_test(spawn: Transform3D, speed: float) -> void:
	race.leave()
	_leave_editor()
	_editor_start = {"spawn": spawn, "velocity": -spawn.basis.z * speed}
	build.tracer.show_live(build.trace_on)
	reset_bike()


## Workshop "Trace rides": test rides from an editor start record their line.
func _tracing() -> bool:
	return build.trace_on and not build.active and not _editor_start.is_empty() and not race.active \
		and not (park != null and park._active)


## Keep line: this attempt's line becomes the traced line and you're back in the Workshop
## looking along it from its start.
func _keep_trace() -> void:
	if not build.tracer.keep():
		return
	var pts: PackedVector3Array = build.tracer.kept
	var h := pts[mini(12, pts.size() - 1)] - pts[0]
	h.y = 0.0
	var start: Transform3D = _editor_start.spawn
	_enter_build_at(pts[0], h.normalized() if h.length() > 0.5 else -start.basis.z)
	build._message = "Kept this line: %s · test again to compare, Clear line to remove it." % build.tracer.kept_info


func _on_build_exited() -> void:
	build.tracer.show_live(false)
	_apply_graphics()   # distance-cull anything placed in the workshop
	race.refresh()      # race gates may have moved; edits can make a track practice-only
	net.refresh_map()   # an edited map is a different room
	_leave_editor()
	if bike.is_crashed:
		reset_bike()
	else:
		# put the rider back where they were, on the (possibly reshaped) ground
		var f := -_pre_build.basis.z
		f.y = 0.0
		var p := _pre_build.origin
		p.y = terrain.get_height(p.x, p.z)
		bike.reset_to(Transform3D(Basis.looking_at(f.normalized() if f.length() > 0.1 else Vector3.FORWARD, Vector3.UP), p))
	cam.snap()


## Settings > Physics test park (physics_park.gd, built on first use): ride from a station's
## start; R restarts it (the start rides on _editor_start), Ride on the main menu leaves.
var park: PhysicsPark


func _start_park(station: int) -> void:
	if build.active:
		return
	if park == null:
		park = PhysicsPark.new()
		park.bike = bike
		add_child(park)
		park.build()
		park.station_requested.connect(_start_park)
	var start := park.spawn(station)
	race.leave()
	_editor_start = {"spawn": start["xf"], "velocity": start["vel"]}
	reset_bike()


## Physics test geometry far below the world (see test_world.gd).
var test_world: TestWorld


func _make_test_pad() -> void:
	test_world = TestWorld.new()
	add_child(test_world)
	test_world.build()
	_use_pad = true
	_test_pad = test_world.spawns["flat"]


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
			return {"throttle": pedal.call(t, 6.0), "pitch": 1.0 if t > 2.5 and t < 3.0 else 0.0}},
		# manuals: no angle limit. Feathering at the balance point holds it; holding back loops out.
		{"name": "manual_hold", "dur": 9.0, "crash": false, "shots": [5.0], "f": func(t: float) -> Dictionary:
			var pg := rad_to_deg(asin(clampf(-bike.global_basis.z.y, -1, 1)))
			return {"throttle": pedal.call(t, 2.4), "pitch": (1.0 if pg < 24.0 else 0.0) if t > 2.5 else 0.0}},
		{"name": "loopout", "dur": 8.0, "crash": true, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 2.4), "pitch": 1.0 if t > 2.5 else 0.0}},
		{"name": "backflip_attempt", "dur": 7.0, "crash": true, "shots": [4.5], "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 3.7), "pop": t > 3.7 and t < 4.0, "pitch": 1.0 if t > 4.0 else 0.0}},
		{"name": "brake", "dur": 7.0, "crash": false, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 4.0), "brake": 1.0 if t > 4.0 else 0.0}},
		# --- downhill / big-air scenarios (Day 3 riding)
		{"name": "descent", "spawn": "descent", "dur": 9.0, "crash": false, "f": func(_t: float) -> Dictionary: return {}},
		{"name": "descent_carve", "spawn": "descent", "dur": 9.0, "crash": false, "f": func(t: float) -> Dictionary:
			return {"steer": (0.35 if fmod(t, 2.4) < 1.2 else -0.35) if t > 2.0 else 0.0}},
		{"name": "descent_brake", "spawn": "descent", "dur": 12.0, "crash": false, "f": func(t: float) -> Dictionary:
			return {"brake": 1.0 if t > 5.0 and t < 9.0 else 0.0}},
		{"name": "rough", "spawn": "rough", "dur": 14.0, "crash": false, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 14.0)}},
		{"name": "drop_3_flat", "spawn": "drop_3_flat", "dur": 14.0, "crash": false, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 14.0)}},
		{"name": "drop_7_flat", "spawn": "drop_7_flat", "dur": 14.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 14.0)}},
		{"name": "drop_to_slope", "spawn": "drop_to_slope", "dur": 14.0, "crash": false, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 14.0)}},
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
			var names := nm.split(",")
			_sc = _sc.filter(func(d: Dictionary) -> bool: return names.has(d["name"]))
		elif not OS.get_cmdline_user_args().has("--all"):
			# default: a short core set; --all runs every scenario
			var core := ["cruise", "carve", "whip_return", "whip_held_landing", "wheelie", "manual_hold", "loopout", "descent_carve", "drop_to_slope"]
			_sc = _sc.filter(func(d: Dictionary) -> bool: return core.has(d["name"]))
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
		var ok: bool = sc["crash"] == null or bike.is_crashed == sc["crash"]
		print("%-18s %s  crashed=%-5s kmh_max=%5.1f air=%4.2f lean_max=%5.1f pitch_max=%5.1f yaw_max=%5.1f impact=%4.1f bottom_outs=%d%s" % [
			sc["name"], ("PASS" if sc["crash"] != null else "INFO") if ok else "FAIL", str(bike.is_crashed), _st["max_v"] * 3.6, _st["max_air"],
			_st["max_lean"], _st["max_pitch"], _st["max_yaw"], bike.peak_impact, bike.bottom_outs, ("  crash_t=%.2f" % _st["crash_t"]) if _st.has("crash_t") else ""])
		_next_scenario()


func _next_scenario() -> void:
	_sc_i += 1
	if _sc_i >= _sc.size():
		set_physics_process(false)
		ride_audio.volume = 0.0
		await get_tree().create_timer(0.15, true, false, true).timeout
		get_tree().quit()
		return
	if _use_pad:
		_test_pad = test_world.spawns[_sc[_sc_i].get("spawn", "flat")]
	reset_bike()
	_auto_t = 0.0
	bike.peak_impact = 0.0
	bike.bottom_outs = 0
	if OS.get_cmdline_user_args().has("--verbose"):
		print("start %s: mass=%.1f com=%s inertia=%s crashed=%s rider_vis=%s" % [_sc[_sc_i]["name"], bike.mass, bike.center_of_mass, bike.inertia, bike.is_crashed, bike.rider.visible])
	_st = {"max_h": 0.0, "max_v": 0.0, "max_air": 0.0, "max_lean": 0.0, "max_pitch": -90.0, "max_yaw": 0.0}


## Visual check of the course and the trail builder (screenshots only).
func _tour(delta: float) -> void:
	_auto_t += delta
	var t := _auto_t
	var shots := [0.6, 2.5, 5.0, 8.0]
	if OS.get_cmdline_user_args().has("--replay-tour"):
		_replay_tour(t, delta)
		return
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
	if t >= 12.7 and t - delta < 12.7:
		# draft a gap jump (run-in, lip, landing) ahead of the camera to show the flight preview
		build.select_tool(Terrain.Tool.JUMP)
		build.clear_draft()
		build.set_field("run_in", 60.0)
		var f := -build.cam.global_basis.z
		f.y = 0.0
		f = f.normalized()
		for k: float in [-14.0, 0.0, 9.0]:
			var p := build.focus + f * k
			p.y = terrain.get_height(p.x, p.z)
			build._set_point(p)
		build._moving_point = false
	for s: float in [10.5, 12.6, 13.6]:
		if t >= s and t - delta < s:
			_save_shot.call_deferred("%s/tour_build_%04.1f.png" % [_auto_dir, s])
	if t > 14.0:
		Terrain.clear_saved_edits()
		get_tree().quit()


## Opens the community panel against the live server: shares an outfit and the map, lists
## them, fetches the outfit back by code. Prints the codes so they can be removed after.
## Rides two short runs, then opens the replay and drives its controls for screenshots.
func _replay_tour(t: float, delta: float) -> void:
	if not replay.active:
		bike.in_throttle = 1.0 if t > 0.3 else 0.0
		bike.in_steer = sin(t * 0.8) * 0.12
		replay.record(delta, ragdoll)
	if t >= 4.0 and t - delta < 4.0:
		reset_bike()
	var steps := {
		8.0: func() -> void:
			hud.hide()
			replay.open(ragdoll),
		9.0: func() -> void: replay._seek(1.0),
		9.5: func() -> void: replay._add_cut(),
		10.5: func() -> void: replay._rate_i = 1,
		11.5: func() -> void: replay._set_camera(3),
		12.5: func() -> void: replay._set_camera(4),
		13.5: func() -> void: replay._set_camera(5),
		15.0: func() -> void: replay._set_camera(6),
		16.0: func() -> void:
			replay._mark_slow(),
		16.6: func() -> void:
			replay._mark_slow()
			replay._set_trim_in(),
		17.0: func() -> void:
			replay._save_clip()
			replay._open_menu(),
		17.6: func() -> void: replay._show_saved(),
		18.2: func() -> void: replay.open_saved(RideReplay.list_saved()[0], ragdoll),
	}
	for k: float in steps:
		if t >= k and t - delta < k:
			steps[k].call()
	for s: float in [8.6, 10.0, 11.0, 12.0, 13.0, 14.8, 15.6, 16.8, 17.3, 17.9, 19.0]:
		if t >= s and t - delta < s:
			_save_shot.call_deferred("%s/rp_%04.1f.png" % [_auto_dir, s])
	if t > 19.3:
		get_tree().quit()


func _save_shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
