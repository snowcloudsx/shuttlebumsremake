extends SceneTree
## The motocross bike's ruts: how deep they get, their shape, how they ride, that a bicycle's are as they were,
## and what they look like.
##   Godot [--headless] --audio-driver Dummy --path . -s tools/mx_rut_check.gd -- --map 0 [--flat] --part dig|ride|look|old [--shots dir]
## RUTS ok / BAD lines, then RUTS: ALL OK.
var main: Node
var bike: Bike
var bad := 0
var a := OS.get_cmdline_user_args()


func _init() -> void:
	_go.call_deferred()


func _arg(k: String, d: String) -> String:
	return a[a.find(k) + 1] if a.has(k) else d


func _say(what: String, good: bool) -> void:
	print("RUTS %s  %s" % ["ok " if good else "BAD", what])
	bad += int(not good)


func _go() -> void:
	if a.has("--flat"):
		Projects.open_flat_grass()
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	for k in 6000:
		await process_frame
		if main.get("bike") and main.get("ruts") and main.get("hud") and not LoadingScreen.up:
			if main.hud.is_main_menu_open():
				main.hud.leave_main_menu()
				paused = false
			elif not main.bike.freeze and not paused:
				break
	bike = main.bike
	if main.hud._input_ask:
		main.hud._input_ask.hide()
	bike.set_process_input(false)
	match _arg("--part", "dig"):
		"dig": _dig()
		"old": _old()
		"ride": await _ride()
		"look": await _look()
	print("RUTS: %s" % ("ALL OK" if bad == 0 else "%d BAD" % bad))
	OS.kill(OS.get_process_id())


func _flat() -> Vector3:
	var t: Transform3D = main._test_pad if main.get("_test_pad") else bike.global_transform
	return t.origin


## A line ploughed n times over the ground at p; returns [cross-section heights, ms a metre].
func _line(p: Vector3, n: int, power: float, lean := 0.0, soft := 1.0) -> Array:
	var f: RutField = main.ruts
	var t0 := Time.get_ticks_usec()
	for pass_i in n:
		for k in 40:
			f._plough(p + Vector3(0, 0, -k * 0.12), p + Vector3(0, 0, -(k + 1) * 0.12), soft, power, Vector2.RIGHT, lean)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0 / (n * 4.8)
	var out := PackedFloat32Array()
	for x in range(-9, 10):
		var h := 0.0
		for k in 20:
			h += f._read(p + Vector3(x * 0.05, 0, -1.0 - k * 0.14), 1 << 60) / 20.0
		out.append(h)
	return [out, ms]


func _show(o: PackedFloat32Array) -> String:
	return " ".join(Array(o).map(func(h: float) -> String: return "%.0f" % (h * 100.0)))


func _dig() -> void:
	var f: RutField = main.ruts
	var p := bike.global_position
	f.clear()
	f._follow(p)
	var got := {}
	for c: Array in [["rolling, 1 pass", 1, 0.0, 0.0], ["rolling, 30", 30, 0.0, 0.0], ["on the gas, 1", 1, 1.0, 0.0], ["on the gas, 3", 3, 1.0, 0.0],
			["on the gas, 10", 10, 1.0, 0.0], ["leaning right, 10", 10, 1.0, 1.0], ["on the gas, 40", 40, 1.0, 0.0]]:
		f.clear()
		var r := _line(p, c[1], c[2], c[3])
		got[c[0]] = r[0]
		print("RUTS      %-18s cm across (every 5 cm): %s   (%.2f ms a metre)" % [c[0], _show(r[0]), r[1]])
	var deep := func(n: String) -> float: return -Array(got[n]).min()
	_say("one pass on the gas opens a real rut: %.1f cm" % (deep.call("on the gas, 1") * 100.0), deep.call("on the gas, 1") > 0.035)
	_say("ten make a deep one: %.1f cm" % (deep.call("on the gas, 10") * 100.0), deep.call("on the gas, 10") > 0.14)
	_say("and it ends somewhere: %.1f cm after 40" % (deep.call("on the gas, 40") * 100.0), deep.call("on the gas, 40") < 0.25)
	_say("rolling alone stays shallower: %.1f cm" % (deep.call("rolling, 30") * 100.0), deep.call("rolling, 30") < 0.12)
	var s: PackedFloat32Array = got["on the gas, 10"]
	_say("soil stands beside it on both sides", Array(s.slice(0, 9)).max() > 0.02 and Array(s.slice(10)).max() > 0.02)
	var l: PackedFloat32Array = got["leaning right, 10"]
	_say("in a right-hander more of it on the left", Array(l.slice(0, 9)).max() > Array(l.slice(10)).max() * 1.3)
	# sent and got back: the same ground
	f.clear()
	_line(p, 10, 1.0)
	var before := f._h.duplicate()
	var before_d := f._d.duplicate()
	var sent := []
	while f.has_unsent():
		sent.append_array(f.take_unsent(16))
	var most := 0
	var far := 0
	for e: Array in sent:
		most = maxi(most, str(e[2]).length())
		far = maxi(far, maxi(absi(e[0]), absi(e[1])))
	_say("the server takes them (%d chunks, longest %d of 8000, key %d of %d)" % [sent.size(), most, far, 1 << 20], most <= 8000 and far <= 1 << 20)
	# (what the server does with a chunk: keeps ours, sends the cells on without the mask)
	var back := []
	for e: Array in sent:
		var raw := Marshalls.base64_to_raw(e[2]).decompress(2048, FileAccess.COMPRESSION_GZIP)
		back.append([e[0], e[1], Marshalls.raw_to_base64(raw.slice(0, 1024).compress(FileAccess.COMPRESSION_GZIP))])
	f.clear()
	f.apply_remote(back)
	while not f._inbox.is_empty():
		f._process(0.1)
	_say("another rider gets the very same ruts", f._h == before and f._d == before_d)
	f._follow(p + Vector3(200, 0, 0))
	f._follow(p)
	_say("they're still there when you come back", f._h == before and f._d == before_d)


## A bicycle's: the same bytes as the rut code before this (numbers from it).
func _old() -> void:
	var f: RutField = main.ruts
	bike.set_model(BikeCatalog.index_of("v10"))
	f.clear()
	f._follow(Vector3.ZERO)
	for c: Array in [[1, 0.0, 1.0], [12, 0.0, 1.0], [1, 1.0, 1.0], [6, 1.0, 1.0], [6, 0.6, 2.2], [8, 1.0, 0.2]]:
		var z: float = 3.0 + c[0] * 0.7 + c[1] * 5.0 + c[2] * 2.0
		for k in c[0]:
			for i in 30:
				f._dig(Vector3(i * 0.1, 0, z), Vector3(i * 0.1 + 0.1, 0, z + 0.02), c[2], c[1], Vector3.RIGHT, signf(c[1] - 0.5))
	var sum := 0.0
	for i in 400:
		sum += absf(f._read(Vector3(i * 0.007, 0, 3.0 + i * 0.03), 1 << 60)) if f.has_method("_read") else 0.0
	print("RUTS      bicycle bytes: hash %d, %s" % [hash(f._h), f.report()])


## Ride over and along ruts as deep as they get.
func _ride() -> void:
	var f: RutField = main.ruts
	for m in ["varg", "v10"]:
		bike.set_model(BikeCatalog.index_of(m))
		for how: String in ["none", "across", "slant", "along", "out"]:
			for v: float in ([6.0, 14.0] if m == "varg" else [5.0, 9.0]):
				var at := Transform3D(Basis(), Vector3(0, main.terrain.get_height(0, 40), 40))
				var fw := -at.basis.z
				var r := at.basis.x
				main._place_bike(at, fw * v)
				f.clear()
				f._follow(at.origin)
				var c := at.origin + fw * 9.0
				for pass_i in 12:
					match how:
						"across", "slant":
							var d := (r + fw * (0.0 if how == "across" else 0.8)).normalized()
							for g in 4:
								for k in 50:
									f._plough(c + fw * g * 2.2 + d * (k * 0.12 - 3.0), c + fw * g * 2.2 + d * (k * 0.12 - 2.88), 1.0, 1.0, Vector2(fw.x, fw.z), 0.0)
						"along", "out":
							for k in 170:
								f._plough(c + fw * k * 0.12, c + fw * (k + 1) * 0.12, 1.0, 1.0, Vector2(r.x, r.z), 0.0)
				f._t.fill(-1000000)
				var most_lean := 0.0
				var low := INF
				var air := 0
				var off := 0.0
				var y0 := at.origin.y
				for k in int(26.0 / v * 120.0):
					Input.action_press("throttle", 0.3)
					if how == "out" and (bike.global_position - at.origin).dot(fw) > 13.0:
						Input.action_press("steer_right", 0.5)
					await physics_frame
					most_lean = maxf(most_lean, absf(bike.lean))
					var s := (bike.global_position - at.origin).dot(fw)
					if s > 9.5 and s < 24.0:
						low = minf(low, bike.global_position.y - y0)
						air += int(not bike.grounded[0] and not bike.grounded[1])
						off = maxf(off, absf((bike.global_position - at.origin).dot(r)))
				Input.action_release("throttle")
				Input.action_release("steer_right")
				_say("%s, %s, %.0f m/s: stays up, lean %.0f deg, sinks %.0f cm, %d ticks in the air, %.2f m off the line, %.1f m/s after" % [m, how, v, rad_to_deg(most_lean), -low * 100.0, air, off, bike.speed],
					not bike.is_crashed and (most_lean < deg_to_rad(25.0) or how == "out") and (how != "out" or off > 0.5))


func _look() -> void:
	var dir := _arg("--shots", ".")
	bike.set_model(BikeCatalog.index_of("varg"))
	var f: RutField = main.ruts
	f.clear()
	var at: Transform3D = main._test_pad if a.has("--testpad") else bike.global_transform
	if a.has("--at"):
		var q := _arg("--at", "0,0").split(",")
		at = Transform3D(Basis(), Vector3(float(q[0]), main.terrain.get_height(float(q[0]), float(q[1])) + 0.1, float(q[1])))
	var fw := -at.basis.z
	fw.y = 0.0
	fw = fw.normalized()
	var r := fw.cross(Vector3.UP)
	var laps := int(_arg("--laps", "1"))
	var secs := float(_arg("--secs", "1.7"))
	Input.action_press("throttle", float(_arg("--gas", "1")))
	for lap in laps:
		main._place_bike(at.translated(r * (0.05 * sin(lap * 2.1))), fw * float(_arg("--speed", "5")))
		for k in int(secs * 120.0):
			if a.has("--turn") and k > 60:
				Input.action_press("steer_right", float(_arg("--turn", "0.4")))
			await physics_frame
		Input.action_release("steer_right")
	Input.action_release("throttle")
	print("RUTS      at %s, %.1f m/s, dirt %.2f, soil load %.2f" % [bike.global_position.snapped(Vector3.ONE * 0.1), bike.speed, float(bike._dust_contacts[0].dirt), Bike.TireDust.motor_dig(bike)])
	paused = true
	var cam := Camera3D.new()
	cam.process_mode = Node.PROCESS_MODE_ALWAYS
	main.add_child(cam)
	cam.fov = 55.0
	cam.make_current()
	main.ruts.process_mode = Node.PROCESS_MODE_ALWAYS
	main.hud.visible = false
	var p: Vector3 = bike.contact_position[0]
	var g := -bike.global_basis.z
	g.y = 0.0
	g = g.normalized()
	var s := g.cross(Vector3.UP)
	for v: Array in [["behind", p - g * 3.2 + Vector3.UP * 1.3 + s * 0.5, p - g * 0.3], ["wheel", p - g * 0.9 + s * 0.8 + Vector3.UP * 0.55, p + Vector3.UP * 0.05],
			["low", p - g * 4.5 + Vector3.UP * 0.45 + s * 0.25, p - g * 1.0], ["side", p - g * 1.5 + s * 2.6 + Vector3.UP * 1.0, p - g * 1.2]]:
		var c: Vector3 = v[1]
		c.y = maxf(c.y, main.terrain.get_height(c.x, c.z) + 0.3)
		cam.look_at_from_position(c, v[2])
		for k in 25:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("%s/rut_%s_%s.png" % [dir, _arg("--tag", "a"), v[0]])
	print("RUTS      %s, pieces of ground %d of %d" % [f.report(), f.mesh._made.size(), f.mesh._marked.size()])
