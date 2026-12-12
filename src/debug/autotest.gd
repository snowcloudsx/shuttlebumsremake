class_name Autotest
extends Node
## Automated test drives and benchmarks, split out of main.gd. Main creates this node only when
## the game is started with test flags (see README.md, "Running the tests"):
##
##   -- --autotest <dir> [--all | --only a,b] [--verbose]   ride scenarios, PASS / FAIL per line
##   -- --autotest <dir> --bench --terrain [--preset N]      frame-time benchmark on the course
##   -- --autotest <dir> --tour [--replay-tour]              screenshot tours (Workshop, replay)
##   -- --autotest <dir> --rider-shots [--kit N] [--hair N] [--garage-shot]   rider close-ups
##
## It drives Main's bike directly, so the properties below just forward to Main's nodes.

const RideReplay := preload("res://src/replay/ride_replay.gd")

var game: Node3D      ## the Main node (src/game/main.gd)
var _auto_dir := ""
var _auto_t := 0.0

var bike: Bike:
	get: return game.bike
var terrain: Terrain:
	get: return game.terrain
var hud: Hud:
	get: return game.hud
var cam: ChaseCam:
	get: return game.cam
var build: BuildMode:
	get: return game.build
var replay: Node3D:
	get: return game.replay
var ride_audio: Node3D:
	get: return game.ride_audio
var ragdoll: Ragdoll:
	get: return game.ragdoll
var _use_pad: bool:
	get: return game._use_pad
	set(v): game._use_pad = v
var _test_pad: Transform3D:
	get: return game._test_pad
	set(v): game._test_pad = v


func _init(main: Node3D, dir: String) -> void:
	game = main
	_auto_dir = dir
	name = "Autotest"


## Main calls this when the bike crashes, to log when it happened.
func on_crash() -> void:
	_st["crash_t"] = _auto_t


func _arg_after(flag: String) -> String:
	var args := OS.get_cmdline_user_args()
	var i := args.find(flag)
	return args[i + 1] if i >= 0 and args.size() > i + 1 else ""


## Test tool: --rider-shots [--kit N] [--garage-shot]: close-up stills of the rider (model work).
func rider_shots() -> void:
	for i in 90:
		await get_tree().process_frame
	var ka := OS.get_cmdline_user_args().find("--kit")
	if ka >= 0:
		var look := GarageLook.get_look()
		GarageLook.use_kit(look, int(OS.get_cmdline_user_args()[ka + 1]))
		var ha := OS.get_cmdline_user_args().find("--hair")
		if ha >= 0:
			look["hair_style"] = int(OS.get_cmdline_user_args()[ha + 1])
		GarageLook.apply_rider(look)
		for i in 5:
			await get_tree().process_frame
	if OS.get_cmdline_user_args().has("--garage-shot"):
		hud.call("_open_garage")
		for i in 30:
			await get_tree().process_frame
		var g: Node = hud.get("_garage")
		if g and g.has_method("_show_tab"):
			g.set("_folds_open", {"TROUSERS": true, "PROTECTION": true, "HELMET & GOGGLES": true})
			g.call("_show_tab", g.get("_tab"))
		for i in 10:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(_auto_dir.path_join("garage.png"))
		get_tree().quit()
		return
	bike.freeze = true
	hud.hide()
	var c := Camera3D.new()
	c.fov = 40.0
	add_child(c)
	c.make_current()
	var xf := bike.global_transform
	var focus := xf.origin + Vector3.UP * 1.0
	var views := {"front": Vector3(0, 0.25, -1), "side": Vector3(1, 0.15, 0), "back34": Vector3(-0.7, 0.3, 0.7),
		"front34": Vector3(0.75, 0.2, -0.65), "face": Vector3(0.25, 0.35, -1),
		"head_f": Vector3(0.35, 0.15, -1), "head_b": Vector3(-0.6, 0.25, 0.8), "head_s": Vector3(1, 0.1, 0.05)}
	var head := focus + Vector3.UP * 0.45
	var gog := get_tree().root.find_child("Goggles", true, false) as Node3D
	if gog:
		head = gog.global_transform * (RiderSkin.rest_poses()[RiderSkin.B.HEAD].affine_inverse() * Vector3(0, RiderSkin.NECK_Y + 0.17, 0))
	for n: String in views:
		var d: Vector3 = xf.basis * (views[n] as Vector3).normalized()
		var dist := 1.4 if n == "face" else (0.75 if n.begins_with("head") else 3.4)
		var f := head if n == "face" or n.begins_with("head") else focus
		c.look_at_from_position(f + d * dist, f, Vector3.UP)
		for k in 4:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(_auto_dir.path_join("rider_%s.png" % n))
	get_tree().quit()


## Physics test geometry far below the world (see test_world.gd).
var test_world: TestWorld


func make_test_pad() -> void:
	test_world = TestWorld.new()
	game.add_child(test_world)
	test_world.build()
	_use_pad = true
	_test_pad = test_world.spawns["flat"]



# ------------------------------------------------------------------ ride scenarios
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
		# --- deeper berm / ground (full-frame-rate video pass)
		{"name": "trees_idle", "dur": 4.0, "crash": false, "shots": [], "f": func(_t: float) -> Dictionary:
			return {}},
		{"name": "shlarp_flat", "dur": 10.0, "crash": false, "shots": [6.6], "f": func(t: float) -> Dictionary:
			var on := t > 5.5 and t < 7.0
			return {"throttle": pedal.call(t, 5.5), "steer": 1.0 if on else 0.0, "whip": 1.0 if on else 0.0}},
		{"name": "bowl_carve", "spawn": "bowl", "speed": 16.0, "lean": 68.0, "dur": 5.0, "crash": false, "shots": [2.0], "f": func(_t: float) -> Dictionary:
			return {"throttle": 1.0, "steer": 0.85}},
	]


## Called by Main every physics tick instead of reading the player's input.
func drive(delta: float) -> void:
	if OS.get_cmdline_user_args().has("--bench"):
		_bench(delta)
		return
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
		game.set_physics_process(false)
		ride_audio.volume = 0.0
		await get_tree().create_timer(0.15, true, false, true).timeout
		get_tree().quit()
		return
	if _use_pad:
		_test_pad = test_world.spawns[_sc[_sc_i].get("spawn", "flat")]
	game.reset_bike()
	if _use_pad and _sc[_sc_i].has("speed"):
		bike.reset_to(_test_pad, -_test_pad.basis.z * float(_sc[_sc_i]["speed"]))
		bike.lean_target = float(_sc[_sc_i].get("lean", 0.0)) * PI / 180.0
	_auto_t = 0.0
	bike.peak_impact = 0.0
	bike.bottom_outs = 0
	if OS.get_cmdline_user_args().has("--verbose"):
		print("start %s: mass=%.1f com=%s inertia=%s crashed=%s rider_vis=%s" % [_sc[_sc_i]["name"], bike.mass, bike.center_of_mass, bike.inertia, bike.is_crashed, bike.rider.visible])
	_st = {"max_h": 0.0, "max_v": 0.0, "max_air": 0.0, "max_lean": 0.0, "max_pitch": -90.0, "max_yaw": 0.0}


var _bench_rows: Array = []
var _bench_last_us := 0


## -- --autotest <dir> --bench --terrain [--preset N] [--style N]: rides the course for 20 s
## with VSync and the FPS cap off and prints frame / CPU / GPU / physics times and draw counts.
func _bench(delta: float) -> void:
	_auto_t += delta
	var t := _auto_t
	var vp := get_viewport().get_viewport_rid()
	# (every frame: Graphics.apply puts the saved VSync / FPS cap back whenever settings change)
	if DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	if _bench_last_us == 0:
		RenderingServer.viewport_set_measure_render_time(vp, true)
		print("STARTUP first ride tick at %d ms after launch" % Time.get_ticks_msec())
		for what in _arg_after("--bench-off").split(",", false):
			_bench_toggle(what)
		_bench_last_us = Time.get_ticks_usec()
		_bench_on = true
		return
	bike.in_throttle = 1.0 if t > 0.3 else 0.0
	bike.in_steer = 0.0
	if bike.is_crashed and t > 1.0:
		game.reset_bike()
	if OS.get_cmdline_user_args().has("--bench-split"):
		_bench_split(t)
	if t > (70.0 if OS.get_cmdline_user_args().has("--bench-split") else 22.0) and not _bench_done:
		_bench_done = true
		_bench_report()


## --bench-off <what>: switch one GPU feature off to see what it costs (benchmarks only).
func _bench_toggle(what: String) -> void:
	var env: Environment = null
	var sun: DirectionalLight3D = null
	for c in game.get_children():
		if c is WorldEnvironment:
			env = (c as WorldEnvironment).environment
		elif c is DirectionalLight3D:
			sun = c
	match what:
		"ssao":
			env.ssao_enabled = false
		"shadows":
			sun.shadow_enabled = false
		"terrain_shadow":
			for mi in terrain.find_children("*", "GeometryInstance3D", true, false):
				(mi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		"terrain_detail":
			Graphics.realism = 0.0
			for mi in terrain.find_children("*", "MeshInstance3D", true, false):
				var m := (mi as MeshInstance3D).mesh.surface_get_material(0) if (mi as MeshInstance3D).mesh else null
				if m is ShaderMaterial:
					(m as ShaderMaterial).set_shader_parameter("realism", 0.0)
		"terrain_flat":
			var plain := StandardMaterial3D.new()
			plain.vertex_color_use_as_albedo = true
			for mi in terrain.find_children("*", "MeshInstance3D", true, false):
				if (mi as MeshInstance3D).mesh:
					(mi as MeshInstance3D).material_override = plain
		"atlas2k":
			RenderingServer.directional_shadow_atlas_set_size(2048, true)
		"physics60":
			Engine.physics_ticks_per_second = 60
		"res":
			print("RES ", get_viewport().get_visible_rect().size)
		"msaa":
			get_viewport().msaa_3d = Viewport.MSAA_DISABLED
		"msaa_smaa":
			get_viewport().msaa_3d = Viewport.MSAA_DISABLED
			get_viewport().screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA
		"msaa_fxaa":
			get_viewport().msaa_3d = Viewport.MSAA_DISABLED
			get_viewport().screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
		"splits2":
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
			sun.directional_shadow_split_1 = 0.12
		"shadow_hard":
			RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_LOW)
		"fog":
			env.fog_enabled = false
		"scenery":
			for n in game.scenery.get_children():
				if n is TrailRocks or n is TrailGround or n is Undergrowth or n is MapScenery or n is TrailProps:
					(n as Node3D).hide()
		"bike":
			bike.hide()
	if what != "":
		print("BENCH-OFF ", what)


var _bench_on := false
var _bench_done := false


## One row per rendered frame (the driver above runs per physics tick).
func bench_frame() -> void:
	if not _bench_on:
		return
	var vp := get_viewport().get_viewport_rid()
	var now := Time.get_ticks_usec()
	if _auto_t > 2.0:      # skip the first seconds (shader compiles, streaming)
		_bench_rows.append([
			(now - _bench_last_us) / 1000.0,
			Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
			Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
			RenderingServer.viewport_get_measured_render_time_cpu(vp),
			RenderingServer.viewport_get_measured_render_time_gpu(vp),
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])
	if _auto_t > 2.0 and cam:
		# sampled here and now (the camera itself updates later in the frame)
		_bench_cam.append(bike.rider_motion.head_transform().origin if OS.get_cmdline_user_args().has("--bench-head")
			else bike.get_global_transform_interpolated().origin)
		_bench_fwd.append(-cam.global_transform.basis.z)
		_bench_dt.append((Engine.get_physics_frames() + Engine.get_physics_interpolation_fraction()) / float(Engine.physics_ticks_per_second))
	if _split_key != "":
		if not _split_acc.has(_split_key):
			_split_acc[_split_key] = [0.0, 0]
		_split_acc[_split_key][0] += (now - _bench_last_us) / 1000.0
		_split_acc[_split_key][1] += 1
	_bench_last_us = now


var _split_key := ""
var _bench_cam := PackedVector3Array()
var _bench_dt := PackedFloat64Array()
var _bench_fwd := PackedVector3Array()


func _bench_report() -> void:
	# triangles per top-level node, counting only meshes in view range of the camera
	var tri := {}
	var cp := cam.global_position if cam else Vector3.ZERO
	for gi in get_tree().root.find_children("*", "MeshInstance3D", true, false):
		var mi := gi as MeshInstance3D
		if mi.mesh == null or not mi.is_visible_in_tree():
			continue
		var d := mi.global_transform * mi.get_aabb().get_center()
		var dist := d.distance_to(cp)
		if mi.visibility_range_end > 0.0 and dist > mi.visibility_range_end + mi.visibility_range_end_margin:
			continue
		if dist < mi.visibility_range_begin:
			continue
		var n := 0
		for si in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(si)
			var idx = arr[Mesh.ARRAY_INDEX]
			n += (idx.size() if idx != null else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
		var top: Node = mi
		while top.get_parent() and not top.get_parent() in [game, game.scenery, game.trails, get_tree().root]:
			top = top.get_parent()
		var key: String = top.name + ((":" + (top.get_script() as Script).resource_path.get_file()) if top.get_script() else "")
		tri[key] = int(tri.get(key, 0)) + n
	var keys := tri.keys()
	keys.sort_custom(func(a, b) -> bool: return tri[a] > tri[b])
	var parts := {}
	for gi in bike.find_children("*", "MeshInstance3D", true, false):
		var mi := gi as MeshInstance3D
		if mi.mesh == null or not mi.is_visible_in_tree():
			continue
		var n := 0
		for si in mi.mesh.get_surface_count():
			var idx = mi.mesh.surface_get_arrays(si)[Mesh.ARRAY_INDEX]
			n += (idx.size() if idx != null else 0) / 3
		var lods := RenderingServer.mesh_get_surface(mi.mesh.get_rid(), 0).get("lods", []) as Array
		parts["%s (%s) lods=%d shadow=%d" % [mi.name, mi.get_parent().name, lods.size(), mi.cast_shadow]] = n
	var pk := parts.keys()
	pk.sort_custom(func(a, b) -> bool: return parts[a] > parts[b])
	print("BIKE PARTS:")
	for k in pk.slice(0, 16):
		print("  %-60s %7d" % [k, parts[k]])
	var pr: Dictionary = bike.get_script().get("prof") if bike.get_script().get("prof") != null else {}
	if pr.has("n"):
		print("BIKE PROF per tick: integrate_forces %.1f us, physics_process %.1f us; per frame _process %.1f us total %.0f ms" % [float(pr["if"]) / pr["n"], float(pr["pp"]) / pr["n"], float(pr["proc"]) / maxf(_bench_rows.size(), 1), pr["proc"] / 1000.0])
	print("PHYS active=%d pairs=%d islands=%d" % [Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS), Performance.get_monitor(Performance.PHYSICS_3D_COLLISION_PAIRS), Performance.get_monitor(Performance.PHYSICS_3D_ISLAND_COUNT)])
	var bodies := {}
	for b in get_tree().root.find_children("*", "CollisionObject3D", true, false):
		var co := b as CollisionObject3D
		var k := "%s %s" % [co.get_class(), "frozen" if (co is RigidBody3D and ((co as RigidBody3D).freeze or (co as RigidBody3D).sleeping)) else ""]
		bodies[k] = int(bodies.get(k, 0)) + 1
	print("BODIES ", bodies)
	var shapes := {}
	for c in get_tree().root.find_children("*", "CollisionShape3D", true, false):
		var cs := c as CollisionShape3D
		if cs.shape and not cs.disabled:
			var nm := cs.shape.get_class()
			var tris := 0
			if cs.shape is ConcavePolygonShape3D:
				tris = (cs.shape as ConcavePolygonShape3D).get_faces().size() / 3
			if not shapes.has(nm):
				shapes[nm] = [0, 0]
			shapes[nm][0] += 1
			shapes[nm][1] += tris
	print("SHAPES ", shapes)
	print("TRIS (in range, LOD0, before frustum culling):")
	for k in keys.slice(0, 14):
		print("  %-40s %9d" % [k, tri[k]])
	if true:
		var names := ["frame_ms", "process_ms", "physics_ms", "render_cpu_ms", "gpu_ms", "draw_calls", "triangles"]
		print("BENCH %d frames, renderer=%s style=%s" % [_bench_rows.size(), RenderingServer.get_current_rendering_method(), str(hud.settings.get("gfx_style"))])
		# camera judder: how far each frame's camera velocity departs from the average of the frames
		# either side (smooth motion -> near 0; 120 Hz steps at 300+ fps -> large)
		var jit := 0.0
		var nj := 0
		for i in range(2, _bench_cam.size()):     # _bench_dt holds simulation time here
			var d1 := _bench_dt[i - 1] - _bench_dt[i - 2]
			var d2 := _bench_dt[i] - _bench_dt[i - 1]
			if d1 < 0.0005 or d2 < 0.0005:
				continue
			var v1 := (_bench_cam[i - 1] - _bench_cam[i - 2]) / d1
			var v2 := (_bench_cam[i] - _bench_cam[i - 1]) / d2
			jit += (v2 - v1).length()
			nj += 1
		print("  camera judder (mean frame-to-frame velocity change): %.3f m/s" % (jit / maxf(nj, 1)))
		# view jitter: frame-to-frame change of the view's turn rate (deg/s), and its mean turn rate
		var rj := 0.0
		var rr := 0.0
		var nr := 0
		for i in range(2, _bench_fwd.size()):
			var d1 := _bench_dt[i - 1] - _bench_dt[i - 2]
			var d2 := _bench_dt[i] - _bench_dt[i - 1]
			if d1 < 0.0005 or d2 < 0.0005:
				continue
			var w1 := rad_to_deg(_bench_fwd[i - 2].angle_to(_bench_fwd[i - 1])) / d1
			var w2 := rad_to_deg(_bench_fwd[i - 1].angle_to(_bench_fwd[i])) / d2
			rj += absf(w2 - w1)
			rr += w2
			nr += 1
		print("  view jitter %.2f deg/s per frame, mean turn rate %.1f deg/s" % [rj / maxf(nr, 1), rr / maxf(nr, 1)])
		var hitches := _bench_rows.filter(func(r: Array) -> bool: return float(r[0]) > 25.0)
		print("  hitches >25 ms: %d  %s" % [hitches.size(), str(hitches.map(func(r: Array) -> int: return int(r[0])).slice(0, 12))])
		for k in names.size():
			var col: Array = _bench_rows.map(func(r: Array) -> float: return float(r[k]))
			col.sort()
			var avg: float = col.reduce(func(a: float, b: float) -> float: return a + b, 0.0) / maxf(col.size(), 1)
			print("  %-14s avg %10.2f   p95 %10.2f   max %10.2f" % [names[k], avg, col[int(col.size() * 0.95)], col[-1]])
		get_tree().quit()


var _split_groups: Array = []      # [script name, [nodes]]
var _split_i := -1
var _split_acc := {}                # name -> [sum ms, frames]


## Profiles which scripts' _process costs most: from 4 s on, each script's nodes stop
## processing for 0.5 s in turn and the process time saved is printed.
func _bench_split(t: float) -> void:
	if _split_groups.is_empty():
		var by := {}
		for n in get_tree().root.find_children("*", "", true, false):
			if n == game or not n.is_processing() or n.get_script() == null:
				continue
			var nm: String = (n.get_script() as Script).resource_path.get_file()
			if not by.has(nm):
				by[nm] = []
			by[nm].append(n)
		for k: String in by:
			_split_groups.append([k, by[k]])
		_split_acc["(base)"] = [0.0, 0]
	var slot := int(floor((t - 4.0) / 1.0))
	var idx := slot - 1 if slot >= 1 else -1     # slot 0 = baseline
	if t < 4.0 or slot > _split_groups.size() + 1:
		return
	if idx != _split_i:
		if _split_i >= 0 and _split_i < _split_groups.size():
			for n: Node in _split_groups[_split_i][1]:
				if is_instance_valid(n):
					n.set_process(true)
		_split_i = idx
		if _split_i >= 0 and _split_i < _split_groups.size():
			for n: Node in _split_groups[_split_i][1]:
				if is_instance_valid(n):
					n.set_process(false)
		_split_key = ""
		return      # skip the switching tick
	_split_key = "(base)" if idx < 0 or idx >= _split_groups.size() else _split_groups[idx][0]
	if slot == _split_groups.size() + 1 and not _split_acc.has("_printed"):
		_split_acc["_printed"] = true
		var base: float = _split_acc["(base)"][0] / maxf(_split_acc["(base)"][1], 1)
		_split_key = ""
		print("SPLIT base frame %.3f ms (CPU, headless)" % base)
		for g: Array in _split_groups:
			var a: Array = _split_acc.get(g[0], [0.0, 0])
			if a[1] > 0:
				print("  %-28s n=%3d  saves %7.3f ms" % [g[0], (g[1] as Array).size(), base - a[0] / a[1]])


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
		game._enter_build()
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
		game.reset_bike()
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
		18.2: func() -> void: replay.open_saved(ReplayClip.list_saved()[0], ragdoll),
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
