extends "res://tools/ten_stitches/ride.gd"
## Frame times down Ten Stitches at real speed (needs a window, no --fixed-fps; an empty XDG_DATA_HOME gives the
## Laptop preset on the HD 620):
##   godot --display-driver x11 --rendering-method mobile --audio-driver Dummy --resolution 1366x768 --path . \
##       -s tools/ten_stitches/perf.gd -- --from knuckles --to stairs [--off-node Name,..] [--paced]
var rows := {}
var last := 0


func _go() -> void:
	if not await start():
		quit(1)
		return
	var st: Dictionary = main.hud.settings
	if int(st.get("gfx_preset", -1)) != Graphics.LAPTOP:
		print("PERF: not on the Laptop preset (a new test profile on the HD 620 is): preset ", st.get("gfx_preset"))
	if not a.has("--paced"):
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0
	for n: String in _arg("--off-node", "").split(",", false):
		for f: Node in main.find_children(n, "", true, false):
			f.set("visible", false)
			print("hidden: ", f.get_path())
	for k in 40:
		await process_frame
	if a.has("--forest"):
		await _forest()
		return
	build_line(PackedStringArray())
	bike.set_model(BikeCatalog.index_of("v10"))
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	if a.has("--still"):
		await _still()
		return
	print("PERF scale %.2f, preset %s, time %s, %s, started at %.1f s" % [root.scaling_3d_scale, str(st.get("gfx_preset")), str(st.get("w_time")), RenderingServer.get_video_adapter_name(), Time.get_ticks_msec() / 1000.0])
	last = 0
	process_frame.connect(_mark)
	var s0 := float(src["marks"][_arg("--from", "gate")][0]) + _arg("--off", "0").to_float()
	var r := await ride(maxf(s0, 3.0), minf(float(src["marks"][_arg("--to", "out")][1]), float(src["length"]) - 4.0), 0.0)
	process_frame.disconnect(_mark)
	var all := []
	for n: String in rows:
		_line(n, rows[n])
		all.append_array(rows[n])
	_line("ALL", all)
	print("falls: ", (r["crashes"] as Array).size(), "   scale at the end %.2f" % root.scaling_3d_scale)
	quit()


## What each part of the scene costs from a few places on the trail: --still knuckles+10,roots+40
func _still() -> void:
	Graphics.dyn_on = false
	root.scaling_3d_scale = 0.65
	for w: String in _arg("--still", "").split(","):
		var q := w.split("+")
		await ride(maxf(float(src["marks"][q[0]][0]) + q[1].to_float() - 6.0, 2.0), float(src["marks"][q[0]][0]) + q[1].to_float(), 4.0)
		bike.freeze = true
		root.scaling_3d_scale = 0.65
		for k in 50:
			await process_frame
		_free()
		var whole := await _cost()
		var fc: ForestCover = main.find_children("ForestCover", "", true, false)[0]
		var shown := 0
		var of := 0
		for key: Vector2i in fc._built:
			var mi: MultiMeshInstance3D = fc._built[key].mi
			if mi:
				of += mi.multimesh.instance_count
				shown += mi.multimesh.visible_instance_count if mi.multimesh.visible_instance_count >= 0 else mi.multimesh.instance_count
		print("PERF plants: %d of %d in %d squares, a plant is %d tris, range %.0f, laptop %s" % [shown, of, fc._built.size(), ForestPlants.cards().surface_get_array_index_len(0) / 3, fc._range, Graphics.laptop])
		print("PERF at %s: %.1f fps, gpu %.1f ms, %d calls, %dk tris" % [w, 1000.0 / whole[0], whole[1], whole[2], whole[3]])
		var kids: Array[Node] = []
		for c in main.get_children():
			if (c is Node3D or c is CanvasLayer) and c.get("visible") and not c is Camera3D:
				kids.append(c)
				if c is MapScenery or c is Terrain:
					pass
		for c in kids:
			c.set("visible", false)
			var less := await _cost()
			c.set("visible", true)
			if whole[1] - less[1] > 0.25 or whole[0] - less[0] > 0.6 or whole[3] - less[3] > 8:
				print("  fps without %-22s %5.1f fps  gpu %+5.1f ms  %+4d calls  %+4dk tris" % [str(c.name).left(22) + " " + (c.get_script().get_global_name() if c.get_script() else c.get_class()), 1000.0 / less[0], less[1] - whole[1], less[2] - whole[2], less[3] - whole[3]])
		for what: String in ["shadows", "ssao", "fog", "glow"]:
			var env: Environment = null
			var sun: DirectionalLight3D = null
			for c in main.get_children():
				if c is WorldEnvironment:
					env = (c as WorldEnvironment).environment
				elif c is DirectionalLight3D:
					sun = c
			var on: Variant = sun.shadow_enabled if what == "shadows" else env.get(what + "_enabled")
			if not on:
				continue
			if what == "shadows":
				sun.shadow_enabled = false
			else:
				env.set(what + "_enabled", false)
			var less := await _cost()
			if what == "shadows":
				sun.shadow_enabled = true
			else:
				env.set(what + "_enabled", true)
			print("  fps without %-22s %5.1f fps  gpu %+5.1f ms  %+4d calls  %+4dk tris" % [what, 1000.0 / less[0], less[1] - whole[1], less[2] - whole[2], less[3] - whole[3]])
		bike.freeze = false
	quit()


func _cost() -> Array:
	for k in 6:
		await process_frame
	var t0 := Time.get_ticks_usec()
	var g := 0.0
	const N := 36
	for k in N:
		await process_frame
		g += RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())
	return [(Time.get_ticks_usec() - t0) / 1000.0 / N, g / N, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)), int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000.0)]


## The stock Forest map the way main.gd's --bench rides it: straight on from the start, full pedal, 20 s.
func _forest() -> void:
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	print("PERF Forest, scale %.2f, preset %s" % [root.scaling_3d_scale, str(main.hud.settings.get("gfx_preset"))])
	var t := 0.0
	while t < 22.0:
		bike.in_throttle = 1.0
		if bike.is_crashed and t > 1.0:
			main.reset_bike()
		await physics_frame
		t += 1.0 / Engine.physics_ticks_per_second
		if t > 2.0 and not process_frame.is_connected(_mark):
			process_frame.connect(_mark)
	process_frame.disconnect(_mark)
	_line("FOREST", rows["Forest"])
	quit()


func _free() -> void:                # (Graphics.apply puts the saved VSync and limit back)
	if not a.has("--paced") and (DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED or Engine.max_fps != 0):
		print("PERF: vsync %d, limit %d: off again" % [DisplayServer.window_get_vsync_mode(), Engine.max_fps])
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0


func _mark() -> void:
	_free()
	var now := Time.get_ticks_usec()
	if last > 0 and bike:
		var n := "Forest" if a.has("--forest") else section(_near())
		if not rows.has(n):
			rows[n] = []
		var vp := root.get_viewport_rid()
		rows[n].append([(now - last) / 1000.0, RenderingServer.viewport_get_measured_render_time_gpu(vp), RenderingServer.viewport_get_measured_render_time_cpu(vp),
			Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000.0])
	last = now


var _at := 0
func _near() -> float:
	var p := _flat(bike.global_position)
	var best := INF
	var bk := _at
	for j in (range(line.size()) if _at == 0 else range(maxi(_at - 6, 0), mini(_at + 30, line.size()))):
		var d := _flat(line[j]).distance_squared_to(p)
		if d < best:
			best = d
			bk = j
	_at = bk
	return at_s[bk]


func _line(n: String, r: Array) -> void:
	var ms := r.map(func(x: Array) -> float: return x[0])
	ms.sort()
	var avg := func(c: int) -> float:
		var t := 0.0
		for x: Array in r:
			t += x[c]
		return t / r.size()
	var mean: float = avg.call(0)
	var over := ms.filter(func(x: float) -> bool: return x > 25.0).size()
	print("  %-10s %5.1f fps   median %4.1f  p95 %5.1f ms  p99 %5.1f  worst %5.1f   over 25 ms %4.1f%%   gpu %5.1f  render cpu %4.1f  idle %4.1f  physics %4.1f   %4d calls  %4dk tris   (%d frames)" % [n, 1000.0 / mean, ms[ms.size() / 2],
		ms[int(ms.size() * 0.95)], ms[int(ms.size() * 0.99)], ms[-1], 100.0 * over / ms.size(), avg.call(1), avg.call(2), avg.call(3), avg.call(4), avg.call(5), avg.call(6), ms.size()])
