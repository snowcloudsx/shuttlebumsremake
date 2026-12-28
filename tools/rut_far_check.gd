extends SceneTree
## Ruts further off (RutFar): the coarse map has what was dug, in the right place, keeps it as you ride away
## and back, forgets it on a clear; and pictures from the riding camera.
##   Godot [--headless] --audio-driver Dummy --path . -s tools/rut_far_check.gd -- [--shots dir --tag x]
var main: Node
var bad := 0
var a := OS.get_cmdline_user_args()


func _init() -> void:
	_go.call_deferred()


func _arg(k: String, d: String) -> String:
	return a[a.find(k) + 1] if a.has(k) else d


func ok(what: String, good: bool, more := "") -> void:
	print("RUTFAR %s  %s %s" % ["ok " if good else "BAD", what, more])
	bad += int(not good)


func _go() -> void:
	Account.ensure_loaded()
	Account.server = "http://127.0.0.1:9"        # (nothing goes out)
	Account.token = ""
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	var began := Time.get_ticks_msec()
	while Time.get_ticks_msec() - began < 60000:
		await process_frame
		if main.get("hud"):
			main.hud.settings["start_house"] = false     # (straight to the menu, not in the house)
		if main.get("bike") and main.get("ruts") and main.get("hud") and not LoadingScreen.up:
			if main.hud.is_main_menu_open():
				main.hud.leave_main_menu()
				paused = false
			elif not main.bike.freeze and not paused:
				break
	if main.hud._input_ask:
		main.hud._input_ask.hide()
	var f: RutField = main.ruts
	f.clear()
	main.set_physics_process(false)
	main.bike.freeze = true
	f.bike = null                              # (it stays where it's put)
	var from: Vector3 = main.bike.global_position
	var fw: Vector3 = -main.bike.global_basis.z
	fw = Vector3(fw.x, 0, fw.z).normalized()
	var r := fw.cross(Vector3.UP)
	# a motocross line, two passes, beside a bicycle's skid line and a few across, 70 m of them
	var t0 := Time.get_ticks_usec()
	for k in int(70.0 / 0.11):
		var p := from + fw * k * 0.11
		f._follow(p)
		var bend := r * sin(k * 0.013) * 0.8
		for lap in 3:
			f._plough(p + bend - r * 1.2, p + bend - r * 1.2 + fw * 0.11, 1.0, 0.9, Vector2(r.x, r.z), 0.0)
		f._plough(p - bend - r * 2.4, p - bend - r * 2.4 + fw * 0.11, 1.0, 0.7, Vector2(r.x, r.z), 0.0)
		for lap in 3:
			f._dig(p + r * 1.6 + bend, p + r * 1.6 + bend + fw * 0.11, 1.0, 0.7, r, 0.0)
	for k in 5:
		var c := from + fw * (22.0 + k * 11.0)
		f._follow(c)
		for j in 60:
			f._plough(c + r * (j - 30) * 0.11, c + r * (j - 29) * 0.11, 1.0, 0.9, Vector2(fw.x, fw.z), 0.0)
	f._follow(from)
	print("RUTFAR     dug in %.0f ms, %d chunks" % [(Time.get_ticks_usec() - t0) / 1000.0, f._world.size()])
	var far: Node = f.far
	await create_timer(1.6).timeout
	ok("all drawn", far._todo.is_empty() and not far._dirty, "%d places" % far._drawn.size())
	var at := func(p: Vector3) -> float:
		var img: Image = far._img
		return img.get_pixel(posmod(floori(p.x / 0.15), 1024), posmod(floori(p.z / 0.15), 1024)).r
	var line := func(k: float) -> Vector3: return from + fw * k + r * (sin(k / 0.11 * 0.013) * 0.8 - 1.2)
	for d: float in [30.0, 45.0, 60.0]:
		ok("the line is there %d m on" % d, at.call(line.call(d)) > 0.5, "%.2f" % at.call(line.call(d)))
		ok("   and not 2 m beside it", at.call(line.call(d) + r * 6.0) < 0.05, "%.2f" % at.call(line.call(d) + r * 6.0))
	if a.has("--shots"):
		await _shots(from, fw, r)
	# away and back
	f._follow(from + fw * 40.0)
	await create_timer(0.9).timeout
	ok("40 m on: still there", at.call(line.call(45.0)) > 0.5)
	f._follow(from + r * 200.0)
	await create_timer(0.9).timeout
	ok("200 m off: blank", far._drawn.is_empty() and at.call(line.call(45.0)) < 0.02)
	f._follow(from)
	await create_timer(0.9).timeout
	ok("back: there again", at.call(line.call(45.0)) > 0.5)
	# what it costs
	var img: Image = far._img
	t0 = Time.get_ticks_usec()
	for k in 10:
		img.generate_mipmaps()
	var t1 := Time.get_ticks_usec()
	for k in 10:
		far._tex.update(img)
	var t2 := Time.get_ticks_usec()
	var n := 0
	for k: Vector2i in f._world.keys().slice(0, 100):
		if k.x < 1 << 18:
			far._draw(k, f._world[k])
			n += 1
	var t3 := Time.get_ticks_usec()
	print("RUTFAR     smaller copies %.2f ms, upload %.2f ms (each up to twice a second), a chunk %.3f ms" % [(t1 - t0) / 1e4, (t2 - t1) / 1e4, (t3 - t2) / 1e3 / maxi(n, 1)])
	f.clear()
	await create_timer(0.3).timeout
	ok("cleared: blank", far._drawn.is_empty() and at.call(line.call(45.0)) < 0.02)
	print("RUTFAR: %s" % ("ALL OK" if bad == 0 else "%d BAD" % bad))
	OS.kill(OS.get_process_id())


func _shots(from: Vector3, fw: Vector3, r: Vector3) -> void:
	var cam := Camera3D.new()
	main.add_child(cam)
	cam.fov = 70.0
	cam.far = main.cam.far
	cam.make_current()
	main.hud.visible = false
	main.bike.visible = false
	for v: Array in [["ride", 1.9, 20.0], ["high", 6.0, 32.0]]:
		var c := from - fw * 3.0
		c.y = main.terrain.get_height(c.x, c.z) + float(v[1])
		var to := from + fw * float(v[2])
		to.y = main.terrain.get_height(to.x, to.z) + 0.3
		cam.look_at_from_position(c, to)
		for k in 40:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("%s/rutfar_%s_%s.png" % [_arg("--shots", "."), _arg("--tag", "a"), v[0]])
