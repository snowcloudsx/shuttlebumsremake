extends SceneTree
## The Workshop's top bar: every button on the screen and none over another, at the window sizes people have.
##   Godot --headless --audio-driver Dummy --path . -s tools/workshop_bar_check.gd [-- --shot <dir>]
const SIZES := [Vector2i(1366, 768), Vector2i(1280, 720), Vector2i(1024, 768), Vector2i(1920, 1080), Vector2i(1280, 800), Vector2i(2560, 1080)]
var bad := 0


func _initialize() -> void:
	Account.ensure_loaded()
	Account.server = "http://127.0.0.1:9"        # (nothing goes out)
	Account.token = ""
	change_scene_to_file("res://main.tscn")
	while current_scene == null or current_scene._loader == null:
		await process_frame
	while current_scene._loader != null:
		await process_frame
	for k in 10:
		await process_frame
	var m := current_scene
	var h: Hud = m.hud
	if h._input_ask:
		h._input_ask.queue_free()
		h._input_ask = null
	h.show_main_menu()
	for k in 3:
		await process_frame
	h._main.ride_pressed.emit()
	for k in 10:
		await process_frame
	m._enter_build()
	for k in 30:
		await process_frame
	var panel: Node = null
	for n in m.find_children("*", "", true, false):
		if n.get_script() and str(n.get_script().resource_path).ends_with("editor_panel.gd"):
			panel = n
	var a := OS.get_cmdline_user_args()
	for s: Vector2i in SIZES:
		root.size = s
		for k in 20:
			await process_frame
		if DisplayServer.get_name() != "headless":
			print("   asked for %d x %d, got %d x %d" % [s.x, s.y, root.size.x, root.size.y])
		for cam in 4:
			panel.editor.switch_camera()
			for k in 5:
				await process_frame
			var view := root.get_visible_rect()
			var seen: Array[Control] = []
			for c: Control in panel._bar.find_children("*", "BaseButton", true, false):
				if c.is_visible_in_tree():
					seen.append(c)
			var out := []
			for c in seen:
				if not view.encloses(c.get_global_rect()):
					out.append(c.get("text"))
				for d in seen:
					if d != c and d.get_global_rect().grow(-0.5).intersects(c.get_global_rect().grow(-0.5)):
						out.append("%s over %s" % [c.get("text"), d.get("text")])
			bad += int(not out.is_empty())
			print("%s %4dx%-4d (%d wide) %-22s bar %.0f x %.0f, needs %.0f  %s" % ["ok " if out.is_empty() else "BAD", s.x, s.y, view.size.x, panel._camera.text,
				panel._bar.size.x, panel._bar.size.y, panel._bar.get_combined_minimum_size().x, out])
		if a.has("--shot"):
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("%s/bar_%d.png" % [a[a.find("--shot") + 1], s.x])
	print("WORKSHOP BAR: %s" % ("ALL OK" if bad == 0 else "%d BAD" % bad))
	quit(1 if bad else 0)
