extends SceneTree
## The Garage's modelled clothes on everybody else: riders online (RemoteRider), people in the story
## (CareerPerson), a look that came as JSON, and outfits shared and worn again.
##   Godot --headless --audio-driver Dummy --path . -s tools/garment_others_check.gd -- [--shots <dir>]
## --shots needs a window: a sheet of online riders and one of story people.
var ok := true
var main: Node
var a := OS.get_cmdline_user_args()


func _init() -> void:
	_go.call_deferred()


func _say(good: bool, t: String) -> void:
	ok = ok and good
	print("OTHERS ", "ok   " if good else "BAD  ", t)


func _arg(k: String, d: String) -> String:
	return a[a.find(k) + 1] if a.has(k) else d


func _look(top: int, bottom: int, shoe: int) -> Dictionary:
	var l := GarageLook.DEFAULT.duplicate()
	l.merge({"top_style": top, "bottom_style": bottom, "shoe_style": shoe, "top_a": "#2a7de1", "bottom_a": "#c9a26b",
		"shoes": "#d52a1e", "shoe_trim": "#39ff6a"}, true)
	return l


## What another rider's game gets: the look through JSON (every number a float).
func _sent(l: Dictionary) -> Dictionary:
	return JSON.parse_string(JSON.stringify(l))


func _go() -> void:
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
	if a.has("--shots"):
		_studio()
		if _arg("--what", "online") == "online":
			await _online()
		elif _arg("--what", "") == "knees":
			await _knees()
		else:
			await _people()
	else:
		_numbers()
	print("OTHERS CHECK: ", "ALL OK" if ok else "NOT OK")
	OS.kill(OS.get_process_id())


func _numbers() -> void:
	# how long one new outfit takes to build (someone joins and it's done between two frames)
	var worst := 0
	var name_w := ""
	var total := 0
	var n := 0
	for o: Array in [[0, 0, 0], [1, 0, 0], [2, 6, 1], [3, 5, 1], [3, 4, 2], [1, 0, 2], [2, 1, 2], [3, 3, 0], [2, 4, 1], [3, 6, 2]]:
		var t := Time.get_ticks_usec()
		var sk := RiderSkin.for_other_rider(_sent(_look(o[0], o[1], o[2])))
		var ms := (Time.get_ticks_usec() - t) / 1000
		print("OTHERS      build %s: %d ms, %d surfaces" % [o, ms, sk.mesh_instance.mesh.get_surface_count()])
		if n > 1:
			total += ms
			if ms > worst:
				worst = ms
				name_w = str(o)
		n += 1
		sk.free()
	print("OTHERS      new outfit: %d ms on average, worst %d ms %s" % [total / (n - 2), worst, name_w])
	# every material is the rider's own, and painting one rider leaves the others and you alone
	var mine: Color = (RiderSkin.mat("shoe") as StandardMaterial3D).albedo_color
	var riders := []
	for k in 2:
		var l := _sent(_look(3, 5, 2))
		if k == 1:
			l["top_a"] = "#ffffff"
			l["shoe_trim"] = "#000000"
			l["shoes"] = "#ffffff"
		var r := RemoteRider.new()
		main.add_child(r)
		r.build(main.bike, l, "R%d" % k)
		riders.append(r)
	var sk0: RiderSkin = riders[0]._rider
	var sk1: RiderSkin = riders[1]._rider
	var shared := []
	for i in sk0.mesh_instance.mesh.get_surface_count():
		var m0 := sk0.mesh_instance.get_surface_override_material(i)
		if m0 == null or m0 == sk1.mesh_instance.get_surface_override_material(i) or m0 == sk0.mesh_instance.mesh.surface_get_material(i):
			shared.append(i)
	_say(shared.is_empty(), "two riders in the same clothes have their own materials (shared: %s; keys %s)" % [shared, sk0.own_mats.keys()])
	_say((sk0.own_mats["shoe_trim"] as StandardMaterial3D).albedo_color.is_equal_approx(Color("#39ff6a")) and (sk1.own_mats["shoe_trim"] as StandardMaterial3D).albedo_color.is_equal_approx(Color.BLACK), "each has their own shoe trim")
	_say((RiderSkin.mat("shoe") as StandardMaterial3D).albedo_color == mine, "your own shoes keep their colour")
	for key: String in ["shirt", "pants"]:
		_say(bool((sk0.own_mats[key] as ShaderMaterial).get_shader_parameter("anchored")), "%s: the painted anchors are on for them" % key)
	_say(sk0.mesh_instance.mesh == sk1.mesh_instance.mesh, "and share one mesh")
	# the shadow stand-in
	var sh := sk0.find_child("ShadowBody", true, false) as MeshInstance3D
	var whole := 0
	for i in sk0.mesh_instance.mesh.get_surface_count():
		whole += (sk0.mesh_instance.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var got := (sh.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	_say(sh.mesh.get_surface_count() == 1 and got == whole, "one shadow of all of it: %d of %d points, %d surface(s)" % [got, whole, sh.mesh.get_surface_count()])
	# changing clothes while riding
	(riders[0] as RemoteRider).set_look(_sent(_look(2, 6, 1)))
	_say(int((riders[0] as RemoteRider)._rider.own_style["top_style"]) == 2, "changing clothes online rebuilds them")
	# odd values from another version of the game
	for bad: Dictionary in [{"top_style": 99, "bottom_style": 99, "shoe_style": 99}, {"top_style": -1, "bottom_style": -5, "shoe_style": -1},
			{"top_style": "x", "shoe_style": true, "shoe_trim": "nonsense"}, {}]:
		(riders[0] as RemoteRider).set_look(_sent(bad))
		_say((riders[0] as RemoteRider)._rider.mesh_instance.mesh.get_surface_count() > 5, "a strange look still makes a whole rider: %s" % bad)
	for r: Node in riders:
		r.queue_free()
	# the longest a look can get against what the server takes
	var big := {}
	for k: String in GarageLook.RIDER_KEYS + GarageLook.BIKE_KEYS:
		if k != "name":
			var d: Variant = GarageLook.DEFAULT[k]
			big[k] = "#abcdef" if d is String else (100 if d is int else d)
	for layer: String in GarageLook.ART:
		big["art_" + layer] = "0123456789abcdef"
	big["lvl"] = 100
	var size := JSON.stringify(big).length() + big.size() * 2      # (the server's own JSON puts spaces in)
	_say(size < 4096, "the longest look is %d of the 4096 bytes the server takes" % size)
	# outfits: shared, worn again; and one from before the new clothes
	var keep := GarageLook.get_look().duplicate()
	GarageLook.get_look().merge(_look(3, 5, 2), true)
	var out := _sent({"name": "Test", "look": GarageLook.export_outfit()["look"]})
	GarageLook.get_look().merge(GarageLook.DEFAULT, true)
	GarageLook.import_outfit(out)
	var now := GarageLook.get_look()
	_say(now["top_style"] == 3 and now["bottom_style"] == 5 and now["shoe_style"] == 2 and now["shoe_trim"] == "#39ff6a", "an outfit with the new clothes goes on as it was shared")
	var old: Dictionary = out["look"].duplicate()
	for k: String in ["shoe_style", "shoe_trim"]:
		old.erase(k)
	old["top_style"] = 1.0
	GarageLook.import_outfit({"name": "Old", "look": old})
	_say(now["shoe_style"] == 0 and now["top_style"] == 1, "an older outfit takes the boots off again")
	GarageLook.import_outfit({"name": "Odd", "look": {"top_style": 99.0, "bottom_style": -3.0, "shoe_style": 42.0}})
	_say(RiderSkin._mesh.get_surface_count() > 5, "an outfit from a later version still dresses you")
	now.merge(keep, true)
	GarageLook.apply_rider(now)
	GarageLook.save()


# ------------------------------------------------------------------ pictures

const OUTFITS := [
	{"top_style": 2, "bottom_style": 6, "shoe_style": 1, "top_a": "#f0f0ee", "bottom_a": "#c9a26b", "shoes": "#2b3f63"},
	{"top_style": 3, "bottom_style": 5, "shoe_style": 1, "top_a": "#5d6166", "bottom_a": "#2f3a1f", "shoes": "#101010"},
	{"top_style": 3, "bottom_style": 4, "shoe_style": 2, "top_a": "#2a7de1", "bottom_a": "#151618", "shoes": "#f2f2ef"},
	{"top_style": 1, "bottom_style": 0, "shoe_style": 2, "top_a": "#d52a1e", "bottom_a": "#5d6166", "shoes": "#151618"},
	{"top_style": 2, "bottom_style": 1, "shoe_style": 2, "top_a": "#f3c227", "bottom_a": "#2b3f63", "shoes": "#f2f2ef"},
	{"top_style": 3, "bottom_style": 3, "shoe_style": 0, "top_a": "#3fa34d", "bottom_a": "#5d6166"},
]
var cam: Camera3D
var floor_y := 0.0


## Only what's put there, on a plain floor in plain light.
func _studio() -> void:
	main._make_test_pad()
	main.set_physics_process(false)
	main.set_process(false)
	main.net.set_process(false)
	for n: Node in main.get_children():
		if n is CanvasLayer or n is Node3D and n != main.bike:
			n.hide()
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	main.add_child(sun)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("8d979e")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = 0.55
	var ground := MeshInstance3D.new()
	ground.mesh = PlaneMesh.new()
	(ground.mesh as PlaneMesh).size = Vector2(900, 900)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.45, 0.36, 0.27)
	ground.material_override = mat
	main.add_child(ground)
	floor_y = main._test_pad.origin.y - 0.7
	ground.global_position = Vector3(0, floor_y, 0)
	cam = Camera3D.new()
	cam.fov = 34.0
	cam.environment = env
	cam.process_mode = Node.PROCESS_MODE_ALWAYS
	main.add_child(cam)
	cam.make_current()


func _snap(n: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(_arg("--shots", ".").path_join(n + ".png"))
	print("OTHERS      picture ", n)


## Six riders the way they come from the server: joined, their artwork, a pose packet every frame.
func _online() -> void:
	var bike: Bike = main.bike
	var net: Net = main.net
	var at: Transform3D = main._test_pad
	bike.reset_to(at, -at.basis.z * 9.0)
	for k in 90:
		bike.in_steer = 0.0
		await physics_frame
	var art := Image.create(1024, 512, false, Image.FORMAT_RGBA8)      # numbered squares, to see where a drawing lands
	for y in 8:
		for x in 16:
			art.fill_rect(Rect2i(x * 64, y * 64, 64, 64), Color.from_hsv(x / 16.0, 0.35 + 0.6 * ((x + y) % 2), 1.0 - y * 0.08))
	var d := Marshalls.raw_to_base64(art.save_webp_to_buffer(true, 0.8))
	for k in OUTFITS.size():
		var l := GarageLook.DEFAULT.duplicate()
		l.merge(OUTFITS[k], true)
		if a.has("--art"):
			l["art_shirt"] = "grid"
			l["art_pants"] = "grid"
		net._on_json(JSON.stringify({"t": "join", "slot": k + 1, "name": "Rider %d" % (k + 1), "look": l}))
	if a.has("--art"):
		for layer: String in ["shirt", "pants"]:
			net._on_json(JSON.stringify({"t": "art", "slot": 1, "layer": layer, "h": "grid", "d": d}))
		for k in OUTFITS.size():
			net._refresh_art(k + 1)
	var parts := bike.replay_parts()
	bike.hide()
	paused = false
	for shot: Array in [["front", Vector3(-1.4, 1.1, -7.6)], ["side", Vector3(-8.0, 1.0, -1.2)], ["back", Vector3(1.6, 1.3, 7.4)], ["near", Vector3(-3.4, 0.7, -2.6)]]:
		for n in 14:
			var fr := PoseCodec.sample(bike, parts)
			for k in OUTFITS.size():
				var f := fr.duplicate()
				var by := at.basis.x * (k - 2.5) * 1.35 + at.basis.z * (k % 2) * 0.5 + at.origin - bike._v10.global_transform.origin + Vector3.UP * (floor_y + bike.wheel_r - at.origin.y + 0.25)
				f[0] = (fr[0] as Transform3D).translated(by)
				f[1] = (fr[1] as Transform3D).translated(by)
				var b := StreamPeerBuffer.new()
				for v: int in [k + 1, Net.VERSION, (fr[2] as Array).size(), (fr[3] as Array).size(), 0]:
					b.put_u8(v)
				b.put_u16(n)
				b.put_u32(Time.get_ticks_msec() & 0xFFFFFFFF)
				PoseCodec.write_frame(b, f)
				net._on_pose(b.data_array)
			net._draw_riders()
			await process_frame
		var mid := at.origin
		mid.y = floor_y + 0.95
		var o: Vector3 = shot[1]
		cam.look_at_from_position(mid + at.basis.x * o.x + Vector3.UP * o.y + at.basis.z * o.z, mid + (at.basis.x * -1.6 if shot[0] == "near" else Vector3.ZERO))
		await _snap("online_" + shot[0])
	_say(net.players.size() == OUTFITS.size() and net.players[1].rider != null, "%d riders came in online" % net.players.size())
	# and the replay's copy of them
	var kinds: Dictionary = (main.replay.get_script() as Script).get_script_constant_map()
	var run: Variant = kinds["Run"].new()
	var frame: Variant = kinds["Frame"].new()
	main.replay.net = net
	var fr0: Dictionary = net.players
	for slot: int in fr0:
		fr0[slot].heard = float(Time.get_ticks_msec())
	main.replay._record_others(frame, run)
	_say(frame.others.size() > 0 and run.looks.size() == frame.others.size(), "the replay keeps %d of them with their clothes" % frame.others.size())
	net._hide_all()
	main.replay.show()
	main.replay._apply_others(run, frame, frame, 0.0)
	var worn := 0
	for g: RemoteRider in main.replay._ghosts.values():
		worn += int(int(g._rider.own_style["top_style"]) >= 1)
	_say(worn == frame.others.size(), "and dresses them in the replay: %d" % worn)
	await _snap("replay")


## Story people standing about in the new clothes, and the ones the story has now.
func _people() -> void:
	main.bike.hide()
	main.bike.freeze = true
	var who := []
	if a.has("--cast"):
		who = [["evan", CareerPeople.EVAN, "counter"], ["lucas", CareerPeople.LUCAS, "film"], ["nora", CareerCast.NORA, "crouch"], ["kit", CareerCast.KIT, "stand"],
			["jersey", CareerStrangers.WHO[0]["look"], "show"], ["evan2", CareerPeople.EVAN, "lift"]]
	else:
		var poses := ["stand", "film", "crouch", "lift", "counter", "sit"]
		for k in OUTFITS.size():
			var l: Dictionary = OUTFITS[k].duplicate()
			l.merge({"helmet": 2, "gloves": "#b98e6c"})
			who.append(["p%d" % k, l, poses[k]])
	var at: Transform3D = main._test_pad
	var all := []
	for k in who.size():
		var p := CareerPerson.create(who[k][0], who[k][1])
		main.add_child(p)
		p.ground = func(_x: float, _z: float) -> float: return floor_y
		p.global_transform = Transform3D(Basis(Vector3.UP, 0.25), Vector3(at.origin.x + (k - 2.5) * 1.15, floor_y, at.origin.z))
		p.pose = who[k][2]
		all.append(p)
	await create_timer(2.5).timeout      # (they take their pose up slowly)
	var mid := Vector3(at.origin.x, floor_y + 0.85, at.origin.z)
	for shot: Array in [["front", Vector3(-0.5, 0.6, -6.4)], ["back", Vector3(1.0, 0.7, 6.4)]]:
		cam.look_at_from_position(mid + (shot[1] as Vector3), mid)
		await _snap("people_" + shot[0])
	cam.fov = 24.0
	for k in who.size():
		var c: Vector3 = (all[k] as Node3D).global_position
		c.y = floor_y + (0.75 if who[k][2] in ["sit", "crouch"] else 1.05)
		cam.look_at_from_position(c + Vector3(-1.0, 0.35, -2.2), c)
		await _snap("person_%d_%s" % [k, who[k][0]])
	_say(true, "story people: %d" % who.size())


## Shorts with the knees bent, sitting and crouching, from where you'd see up them.
func _knees() -> void:
	main.bike.hide()
	main.bike.freeze = true
	var at: Transform3D = main._test_pad
	var all := []
	var n := 0
	for b: int in [3, 6]:
		for pose: String in ["sit", "perch", "crouch"]:
			var p := CareerPerson.create("k%d" % n, {"helmet": 2, "top_style": 2, "top_a": "#3fa34d", "bottom_style": b, "bottom_a": "#5d6166", "shoe_style": 1})
			main.add_child(p)
			p.ground = func(_x: float, _z: float) -> float: return floor_y
			p.global_transform = Transform3D(Basis(), Vector3(at.origin.x + (n - 2.5) * 1.3, floor_y, at.origin.z))
			p.pose = pose
			all.append(p)
			n += 1
	await create_timer(2.5).timeout      # (they take their pose up slowly)
	cam.fov = 26.0
	for side: Array in [["front", Vector3(-0.5, 0.35, -2.4)], ["side", Vector3(-2.2, 0.3, -0.9)]]:
		for k in all.size():
			var c: Vector3 = (all[k] as Node3D).global_position + Vector3(0, 0.75 if k % 3 == 1 else 0.45, -0.2)
			cam.look_at_from_position(c + (side[1] as Vector3), c)
			await _snap("knees_%s_%d" % [side[0], k])
