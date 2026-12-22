extends SceneTree
## The Garage's modelled clothes (rider_garments.gd) on the rider in real riding poses: one sheet of pictures
## a pose, a row an outfit, seen from the front, the side and behind.
##   Godot --audio-driver Dummy --path . -s tools/garment_check.gd -- --pit --shots <dir> [--mark] [--pose name] [--fit n] [--armor n]
## --mark: skin bright pink, trousers green, to see what comes through what.
const OUTFITS := [
	{"top_style": 2, "bottom_style": 6, "shoe_style": 1, "top_a": "#f0f0ee", "bottom_a": "#c9a26b"},
	{"top_style": 3, "bottom_style": 5, "shoe_style": 1, "top_a": "#5d6166", "bottom_a": "#2f3a1f"},
	{"top_style": 3, "bottom_style": 4, "shoe_style": 2, "top_a": "#2a7de1", "bottom_a": "#151618", "shoes": "#f2f2ef"},
	{"top_style": 1, "bottom_style": 0, "shoe_style": 2, "top_a": "#d52a1e", "bottom_a": "#5d6166", "shoes": "#151618"},
	{"top_style": 2, "bottom_style": 1, "shoe_style": 2, "top_a": "#f3c227", "bottom_a": "#2b3f63", "shoes": "#f2f2ef"},
	{"top_style": 3, "bottom_style": 3, "shoe_style": 0, "top_a": "#3fa34d", "bottom_a": "#5d6166"},
]
const POSES := ["ride", "tuck", "back", "whip", "corner", "mx", "crash"]
const TILE := Vector2i(330, 330)
var main: Node
var bike: Bike
var cam: Camera3D
var a := OS.get_cmdline_user_args()


func _init() -> void:
	_go.call_deferred()


func _arg(k: String, d: String) -> String:
	return a[a.find(k) + 1] if a.has(k) else d


func _go() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	for k in 6000:
		await process_frame
		if main.get("career_world") and main.career_world.foot and not LoadingScreen.up and main.bike and not main.bike.freeze:
			break
	bike = main.bike
	main._make_test_pad()
	for k in 5:
		await physics_frame
	main.set_physics_process(false)      # (it reads the keys into the bike)
	main.set_process(false)
	main.career_world.process_mode = Node.PROCESS_MODE_DISABLED
	for n: Node in main.get_children():       # only the bike and its rider, in plain light
		if n is CanvasLayer or n is Node3D and n != bike:
			n.hide()
	if main.hud._input_ask:
		main.hud._input_ask.hide()
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.light_energy = 1.1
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
	ground.global_position = Vector3(0, main._test_pad.origin.y - 1.2, 0)
	cam = Camera3D.new()
	cam.fov = 27.0
	cam.environment = env
	cam.process_mode = Node.PROCESS_MODE_ALWAYS
	main.add_child(cam)
	cam.make_current()
	for p: String in POSES:
		if p in _arg("--pose", p).split(","):
			await _pose(p)
			await _sheet(p)
	print("GARMENTS DONE")
	quit()


func _pose(p: String) -> void:
	bike.set_model(BikeCatalog.index_of("varg" if p == "mx" else "v10"))
	var at: Transform3D = main._test_pad
	if p in ["whip", "crash"]:
		at.origin.y += 3.0
	for c: String in ["in_steer", "in_whip", "in_pitch", "in_weight", "in_throttle"]:
		bike.set(c, 0.0)
	bike.in_tuck = false
	bike.reset_to(at, -at.basis.z * 11.0 + Vector3.UP * (5.0 if p == "whip" else 0.0))
	var hz := Engine.physics_ticks_per_second
	for k in int((0.75 if p == "whip" else 1.6) * hz):
		match p:
			"tuck": bike.in_tuck = true
			"back": bike.in_weight = -1.0
			"whip": bike.in_whip = 1.0
			"corner", "mx":
				bike.in_steer = 0.8
				bike.in_throttle = 0.4
		if p == "crash" and k == 20:
			bike.crashed.emit("picture")
		await physics_frame
	await process_frame


func _sheet(p: String) -> void:
	paused = true
	var skin: RiderSkin = bike.rider.skin
	var rows := []
	for o: Dictionary in OUTFITS:
		var look := GarageLook.DEFAULT.duplicate()
		look.merge(o, true)
		look["top_fit"] = int(_arg("--fit", "30"))
		look["bottom_fit"] = look["top_fit"]
		look["armor"] = int(_arg("--armor", "0"))
		look["helmet"] = 0
		GarageLook.apply_rider(look)
		if a.has("--mark"):
			(RiderSkin.mat("skin") as StandardMaterial3D).albedo_color = Color(1, 0, 1)
			(RiderSkin.mat("pants") as ShaderMaterial).set_shader_parameter("color_a", Color(0, 1, 0))
		var who := skin
		if main.ragdoll:
			who = (main.ragdoll as Node).find_children("*", "RiderSkin", true, false)[0] if not (main.ragdoll as Node).find_children("*", "RiderSkin", true, false).is_empty() else skin
		var s := who.skeleton
		var mid := s.global_transform * s.get_bone_global_pose(RiderSkin.B.PELVIS).origin.lerp(s.get_bone_global_pose(RiderSkin.B.CHEST).origin, 0.3)
		var f := -bike.global_basis.z
		f.y = 0.0
		f = f.normalized()
		var side := f.cross(Vector3.UP)
		var row := []
		for d: Vector3 in [f * 0.75 + side * 0.65, side, -f * 0.8 + side * 0.5, -f * 0.25 + Vector3.UP * 0.95 - side * 0.4]:
			cam.look_at_from_position(mid + (d.normalized() * 3.4) + Vector3.UP * 0.25, mid - Vector3.UP * 0.12)
			await process_frame
			await RenderingServer.frame_post_draw
			var img := root.get_texture().get_image()
			var n := mini(img.get_width(), img.get_height())
			img = img.get_region(Rect2i((img.get_width() - n) / 2, (img.get_height() - n) / 2, n, n))
			img.resize(TILE.x, TILE.y, Image.INTERPOLATE_LANCZOS)
			row.append(img)
		rows.append(row)
	paused = false
	var sheet := Image.create(TILE.x * rows[0].size(), TILE.y * rows.size(), false, rows[0][0].get_format())
	for y in rows.size():
		for x in rows[y].size():
			sheet.blit_rect(rows[y][x], Rect2i(Vector2i.ZERO, TILE), Vector2i(x * TILE.x, y * TILE.y))
	sheet.save_png(_arg("--shots", ".").path_join("garments_%s.png" % p))
