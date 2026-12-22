class_name CareerShots
extends Node
## Test tool: pictures of the career map from set places, then quits:
## `-- --career --career-shots <dir> --cams "name,x,z,up,look_x,look_z,look_up;..." [--wait s]`.
## Heights are over the ground there. Without --cams, a tour of the story's places.

const TOUR := "street,-190,-196,1.7,-191,-150,2.5;shop,-184,-150,1.7,-203,-159,2.5;houses,-187,-112,1.8,-196,-60,2;" \
	+ "home,-188,-40,1.8,-210,-28,2;mill,-186,18,1.8,-205,62,4;gate,-134,214,1.7,-100,196,1.2;woods,-92,199,1.7,-60,186,1.4;" \
	+ "rim,-6,140,1.8,0,100,1;pit,2,106,2.2,0,40,-6;u9top,104,-184,1.9,103,-150,0;u9stump,106.5,-177,1.6,101,-174,0.6;" \
	+ "brook,98,72,2.2,104,92,-1;air,-120,-60,75,-190,-60,0;airpit,30,190,70,50,0,0"

var main: Node


static func wanted() -> bool:
	return OS.get_cmdline_user_args().has("--career-shots") or CareerPoses.wanted()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var a := OS.get_cmdline_user_args()
	var dir := a[a.find("--career-shots") + 1]
	DirAccess.make_dir_recursive_absolute(dir)
	var cams := a[a.find("--cams") + 1] if a.has("--cams") else TOUR
	if a.has("--flags"):                       # "evan_at=stand,evening=0,beat=2"
		await get_tree().create_timer(0.6).timeout
		for f in a[a.find("--flags") + 1].split(","):
			var kv := f.split("=")
			if kv[0] == "beat":
				Career.instance.beat = int(kv[1])
			else:
				Career.set_flag(kv[0], kv[1] == "1" if kv[1] in ["0", "1"] else kv[1])
		main.career_world._show_sky()
	await get_tree().create_timer(float(a[a.find("--wait") + 1]) if a.has("--wait") else 2.0).timeout
	var cam := Camera3D.new()
	cam.fov = 70.0
	cam.far = 900.0
	add_child(cam)
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	var t: Terrain = main.terrain
	for c in cams.split(";", false):
		var f := c.split(",")
		var at := Vector3(float(f[1]), 0, float(f[2]))
		var to := Vector3(float(f[4]), 0, float(f[5]))
		at.y = t.get_height(at.x, at.z) + float(f[3])
		to.y = t.get_height(to.x, to.z) + float(f[6])
		cam.look_at_from_position(at, to)
		if not a.has("--hud"):
			main.hud.visible = false
			for n in main.get_children():
				if n is CanvasLayer:
					n.visible = false
		for k in 14:
			cam.make_current()
			await get_tree().process_frame
		var t0 := Time.get_ticks_usec()
		var gpu := 0.0
		for k in 40:                       # (real frame time, before the picture is saved)
			cam.make_current()
			await get_tree().process_frame
			gpu += RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())
		var ms := (Time.get_ticks_usec() - t0) / 40000.0
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(dir.path_join(f[0] + ".png"))
		print("CAREER SHOT %s frame %.1f ms (gpu %.1f) tris %d" % [f[0], ms, gpu / 40.0,
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
	get_tree().quit()
