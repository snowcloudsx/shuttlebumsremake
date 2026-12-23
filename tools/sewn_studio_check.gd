extends SceneTree
## Run with a fresh XDG_DATA_HOME / APPDATA: this check writes test user settings.
func _initialize() -> void:
	run.call_deferred()
func run() -> void:
	if FileAccess.file_exists("user://sewn_tops.json") or FileAccess.file_exists("user://sewn_skin_1.png"):
		push_error("Use a fresh scratch user data directory for this test")
		quit(1)
		return
	var cls := load("res://scripts/sewn_studio.gd") as GDScript
	var lab: Control = cls.new()
	root.add_child(lab)
	lab.set_anchors_preset(Control.PRESET_TOP_LEFT)
	lab.size = Vector2(1280, 720)
	for i in 12: await process_frame
	print("studio ", lab.sim.p.size(), " points | ", lab.size, " | ", lab.table.size)
	lab.selected_seam = 0
	lab._toggle_seam()
	assert(not lab.pattern.seams[0].closed)
	lab._toggle_seam()
	assert(lab.pattern.seams[0].closed)
	lab.layout = true
	lab._set_pose()
	lab._draw_cloth()
	assert(lab.seam_lines.mesh != null)
	lab.layout = false
	lab._change_top(1)
	for i in 4: await process_frame
	assert(lab.pattern.settings.top == 1)
	lab._file_selected("pattern", "user://test_pattern.json")
	lab._file_selected("png", "user://test_skin.png")
	lab._file_selected("import", "user://test_pattern.json")
	lab._file_selected("skin", "user://test_skin.png")
	assert(lab.skin_img != null)
	lab._apply()
	await process_frame
	var rider := RiderSkin.new()
	root.add_child(rider)
	rider.set_process(false)
	var look := GarageLook.get_look().duplicate()
	look.top_style = 1
	look.armor = 0
	GarageLook.apply_rider(look)
	rider._cloth(0.016)
	rider._cloth(0.017)
	assert(rider._sewn != null)
	assert(rider._sewn_skin != null)
	assert(rider._sewn_overrides.size() >= 1)
	rider._clear_sewn()
	assert(rider._sewn_overrides.is_empty())
	rider.free()
	print("STUDIO PASS")
	quit()
