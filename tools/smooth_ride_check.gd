extends SceneTree
## The Dec 28 speed fixes: Cloth Lab shirts only when asked for, a freehub that stops when there's
## nothing to hear, and ruts that come back whole after a jump across the map.
##   godot --headless --path . --audio-driver Dummy -s tools/smooth_ride_check.gd
var fails := 0


func _initialize() -> void:
	_run()


func ok(what: String, good: bool) -> void:
	print("  %-62s %s" % [what, "ok" if good else "FAIL"])
	fails += 0 if good else 1


func _run() -> void:
	await process_frame
	# --- the shirt
	GarageLook.get_look()
	RiderSkin.style["top_style"] = 0
	RiderSkin.style["armor"] = 0
	var skin := RiderSkin.new()
	root.add_child(skin)
	ok("Cloth Lab shirts are off to start with", not RiderSkin.cloth_lab)
	for i in 5:
		await process_frame
	ok("off: no sewn cloth on the rider", skin._sewn == null and skin._sewn_node == null)
	RiderSkin.cloth_lab = true
	for i in 5:
		await process_frame
	ok("on: the sewn shirt is worn", skin._sewn != null and is_instance_valid(skin._sewn_node))
	ok("on: the plain shirt is hidden", not skin._sewn_overrides.is_empty())
	RiderSkin.cloth_lab = false
	for i in 5:
		await process_frame
	ok("off again: the sewn shirt's gone", skin._sewn == null)
	var hidden := false
	for i in skin.mesh_instance.mesh.get_surface_count():
		hidden = hidden or skin.mesh_instance.get_surface_override_material(i) == skin._sewn_hidden
	ok("off again: the plain shirt shows", not hidden)
	# --- the freehub
	for profile in FreehubSynth.PROFILES.size():
		var hub := FreehubSynth.new()
		root.add_child(hub)
		hub.use_profile(profile)
		var recorded: bool = FreehubSynth.PROFILES[profile].has("sample")
		hub.set_state(200.0, 0.3)
		await _wait(0.3)
		ok("%s: coasting is heard" % FreehubSynth.PROFILES[profile].name, hub._rec.playing if recorded else hub.playing and hub._level > 0.01)
		hub.set_state(200.0, 0.0)
		await _wait(0.4)
		ok("   it rings out first", recorded or hub.playing)
		await _wait(0.5)
		ok("   then it stops", not hub.playing and hub._gen == null and hub._level < 0.001)
		hub.set_state(200.0, 0.3)
		await _wait(0.2)
		ok("   coasting again: it's back", hub._rec.playing if recorded else hub.playing and hub._gen != null and hub._level > 0.01)
		hub.free()
	# --- ruts
	var ruts := RutField.new()
	root.add_child(ruts)
	ruts._follow(Vector3.ZERO)
	var n: int = RutField._n
	for c in 900:
		var cx := -200 + (c * 37) % 400
		var cz := -200 + (c * 91) % 400
		RutField._h[posmod(cz, n) * n + posmod(cx, n)] = 90 + c % 60
	ruts._store_rect(-200, -200, 200, 200)
	var before := RutField._h.duplicate()
	var t0 := Time.get_ticks_usec()
	ruts._follow(Vector3(400, 0, 300))
	var away := (Time.get_ticks_usec() - t0) / 1000.0
	ok("far away: none of those ruts", RutField._h.count(128) == n * n)
	t0 = Time.get_ticks_usec()
	ruts._follow(Vector3.ZERO)
	var back := (Time.get_ticks_usec() - t0) / 1000.0
	ok("back again: every rut as it was", RutField._h == before)
	ruts._follow(Vector3(8, 0, 0))             # (the edge of the window moves on, the old way)
	ruts._follow(Vector3.ZERO)
	ok("riding off and back: still as it was", RutField._h == before)
	print("  the jump there %.1f ms, back %.1f ms" % [away, back])
	print("PASS" if fails == 0 else "FAIL (%d)" % fails)
	quit(fails)


func _wait(s: float) -> void:
	var until := Time.get_ticks_msec() + s * 1000.0
	while Time.get_ticks_msec() < until:
		await process_frame
