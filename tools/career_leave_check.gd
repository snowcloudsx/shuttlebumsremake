extends SceneTree
## Leaving the story, as you do it: the main menu, CAREER, into it, Esc, Leave story, and the game has to be
## the ordinary one again. More than once, from different places in it.
##   godot --path . --audio-driver Dummy [--headless] -s tools/career_leave_check.gd -- --leave-check <dir> [--career] [--how bike,shop,stand,list,house,name]
## (name: a new career, where it asks for your handle: that needs an empty save)
## With --career the game starts in the story (play_the_story.bat). A save in user://career.cfg is used as it is.

var dir := ""
var bad := 0
var t0 := 0
var n := 0


func _initialize() -> void:
	t0 = Time.get_ticks_msec()
	var a := OS.get_cmdline_user_args()
	dir = a[a.find("--leave-check") + 1]
	DirAccess.make_dir_recursive_absolute(dir)
	root.unfocusable = true
	change_scene_to_file("res://main.tscn")
	_go.call_deferred(a[a.find("--how") + 1].split(",") if a.has("--how") else PackedStringArray(["bike", "shop"]))


func _ok(what: String, good: bool) -> void:
	print("LEAVE %5.1f  %s%s" % [(Time.get_ticks_msec() - t0) / 1000.0, "ok   " if good else "BAD  ", what])
	bad += 0 if good else 1


func _wait(s: float) -> void:
	await create_timer(s, true, false, true).timeout


func _shot(what: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	n += 1
	root.get_texture().get_image().save_png(dir.path_join("%02d_%s.png" % [n, what]))


func _until(fn: Callable, secs: float) -> bool:
	var t := Time.get_ticks_msec()
	while not fn.call():
		await process_frame
		if Time.get_ticks_msec() - t > secs * 1000.0:
			return false
	return true


func _main() -> Node:
	return current_scene if current_scene and current_scene.is_node_ready() and current_scene.get("hud") != null else null


func _esc() -> void:
	for on in [true, false]:
		var e := InputEventKey.new()
		e.keycode = KEY_ESCAPE
		e.physical_keycode = KEY_ESCAPE
		e.pressed = on
		Input.parse_input_event(e)
		await _wait(0.08)


func _row(what: String) -> Button:
	for b: Node in _main().hud._pause_rows.get_children():
		if b is Button and b.is_visible_in_tree() and str(b.get_meta("label", "")) == what:
			return b
	return null


func _in_story() -> bool:
	if _main() != null and Career.running() and Career.instance.handle == "" and not LoadingScreen.up:
		return CareerWorld.typing()
	return _main() != null and Career.running() and _main().career_world != null and not _main().career_world.opening()


func _ordinary() -> bool:
	return _main() != null and not LoadingScreen.up and not Career.running() and (_main().in_house() or _main().hud.is_main_menu_open())


func _go(ways: PackedStringArray) -> void:
	var first := true
	for how: String in ways:
		if not (first and OS.get_cmdline_user_args().has("--career")):
			_ok("the main menu or the house", await _until(_ordinary, 60.0))
			await _wait(1.0)
			if not _main().hud.is_main_menu_open():
				_main()._show_main_menu()
			await _wait(0.4)
			_main().hud._main.career_pressed.emit()
		first = false
		_ok("%s: in the story" % how, await _until(_in_story, 90.0))
		await _wait(2.0)
		var w: Node = _main().career_world
		var x: Transform3D = w.shop.global_transform
		if how in ["shop", "stand", "list"]:
			w.foot.start(Transform3D(x.basis, x * Vector3(0.6, 0.05, -1.4)))
			await _wait(0.8)
			if how == "list":
				_ok("the list's open", w.shop.repair.bench._can_open())
				w.shop.repair.bench.open()
				await _wait(0.3)
			if how == "stand":
				w.shop.repair.hire(CareerWork.make("pads", 2, "r"))
				await _wait(1.5)
				_ok("at the stand", w.shop.repair.busy)
		var money: int = Career.instance.money
		var beat: int = Career.instance.beat
		var was := current_scene.get_instance_id()
		var presses := 0
		while _row("Ride") == null and presses < 4:   # (Esc closes whatever's open first)
			presses += 1
			await _esc()
			await _wait(0.4)
		await _shot(how + "_pause")
		_ok("Leave story's there after %d Esc, the house and Online aren't" % presses, _row("Leave story") != null and _row("House") == null and _row("Online") == null)
		if how == "house":                          # (some other way to it)
			_main()._enter_house()
		elif _row("Leave story"):
			var b := _row("Leave story")
			b.pressed.emit()
			b.pressed.emit()                        # (twice: a double click)
		var kept := FileAccess.get_file_as_string(Career.SAVE_PATH)
		_ok("the scene goes", await _until(func() -> bool: return not is_instance_id_valid(was), 10.0))
		_ok("and the ordinary game comes", await _until(_ordinary, 60.0))
		await _wait(1.5)
		var m := _main()
		await _shot(how + "_left")
		_ok("no story, no story map, no damage on the bike", not Career.running() and m.career_world == null and Terrain.career_map == "" and m.bike.damage == null)
		_ok("the main menu's open", m.hud.is_main_menu_open() and paused)
		_ok("normal speed (%.2f), sound on (%.1f dB)" % [Engine.time_scale, AudioServer.get_bus_volume_db(0)], Engine.time_scale == 1.0 and AudioServer.get_bus_volume_db(0) > -40.0)
		var c := ConfigFile.new()
		c.load(Career.SAVE_PATH)
		_ok("it's saved: beat %s, $%s" % [c.get_value("career", "beat"), c.get_value("career", "money")], c.get_value("career", "beat") == beat and c.get_value("career", "money") == money)
		_ok("the save's as it was when you left", kept != "" and kept == FileAccess.get_file_as_string(Career.SAVE_PATH))
		m.hud._main.ride_pressed.emit()              # and you can ride
		await _wait(1.5)
		_ok("you can ride: %s" % m.bike.global_position, not m.bike.freeze and not m.in_house() and not paused and not m.hud.is_menu_open())
		await _shot(how + "_ride")
		await _esc()
		await _wait(0.4)
		_ok("the pause menu has the house again", _row("House") != null and _row("Leave story") == null)
		await _esc()
		await _wait(0.3)
		if how != ways[-1]:
			_main()._show_main_menu()
	print("LEAVE CHECK: %s" % ("ALL OK" if bad == 0 else "%d BAD" % bad))
	OS.kill(OS.get_process_id())
