extends SceneTree
## The HUD editor in the real game, worked with real mouse, key and controller events: move, resize,
## hide, undo, recolour, other window sizes, what's kept, and that nothing of it is left behind.
##   XDG_DATA_HOME=$(mktemp -d) godot --headless --audio-driver Dummy --path . -s tools/hud_editor_check.gd
const SIZES := [Vector2i(1920, 1080), Vector2i(1366, 768), Vector2i(1024, 600), Vector2i(800, 600)]
var bad := 0
var n := 0
var m: Node
var h: Hud
var e: HudEditor

func ok(what: String, good: bool, more := "") -> void:
	n += 1
	if not good:
		bad += 1
	print("  %s  %s%s" % ["ok " if good else "BAD", what, "" if good or more == "" else "  (%s)" % more])

func wait(frames: int) -> void:
	for i in frames:
		await process_frame

func mouse(at: Vector2, button := 0, down := false, shift := false) -> void:
	var ev: InputEventMouse
	if button == 0:
		ev = InputEventMouseMotion.new()
	else:
		ev = InputEventMouseButton.new()
		ev.button_index = button
		ev.pressed = down
	ev.position = at
	ev.global_position = at
	ev.shift_pressed = shift
	root.push_input(ev, true)

func drag(from: Vector2, to: Vector2, shift := true) -> void:
	mouse(from)
	mouse(from, MOUSE_BUTTON_LEFT, true)
	for i in 5:
		mouse(from.lerp(to, (i + 1) / 5.0), 0, false, shift)
		await wait(1)
	mouse(to, MOUSE_BUTTON_LEFT, false)
	await wait(2)

func key(k: Key, ctrl := false, shift := false) -> void:
	for down: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = k
		ev.physical_keycode = k
		ev.ctrl_pressed = ctrl
		ev.shift_pressed = shift
		ev.pressed = down
		root.push_input(ev, true)
	await wait(2)

func pad(b: JoyButton) -> void:
	for down: bool in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.button_index = b
		ev.pressed = down
		root.push_input(ev, true)
	await wait(2)

func at(id: String) -> Rect2:
	return HudLayout.slot(id).on_screen()

func near(a: Vector2, b: Vector2, by := 1.5) -> bool:
	return absf(a.x - b.x) <= by and absf(a.y - b.y) <= by

func open() -> void:
	h._open_hud_editor()
	await wait(4)
	e = h._hud_editor

## How many controls still wear a colour that was the accent.
func wearing(c: Color) -> int:
	var count := 0
	for node in root.find_children("*", "Control", true, false):
		for name: String in ["normal", "panel", "fill"]:
			if node.has_theme_stylebox_override(name):
				var b := (node as Control).get_theme_stylebox(name) as StyleBoxFlat
				if b and (b.bg_color.is_equal_approx(c) or b.border_color.is_equal_approx(c)):
					count += 1
	return count

func _initialize() -> void:
	Account.ensure_loaded()
	Account.server = "http://127.0.0.1:9"        # (nothing goes out)
	Account.token = ""
	change_scene_to_file("res://main.tscn")
	while current_scene == null or current_scene._loader == null:
		await process_frame
	while current_scene._loader != null:
		await process_frame
	await wait(10)
	root.size = Vector2i(1366, 768)
	await wait(5)
	m = current_scene
	h = m.hud
	if h._input_ask:
		h._input_ask.queue_free()
		h._input_ask = null

	print("from the home screen")
	h.show_main_menu()
	await wait(2)
	h._main.settings_pressed.emit()
	await wait(2)
	await open()
	ok("it opens", e != null and paused and not h._settings_page.visible)
	await key(KEY_ESCAPE)
	ok("Esc goes back to Settings", h._hud_editor == null and h._settings_page.visible and h.is_main_menu_open())
	h._show_settings(false)
	await wait(2)
	h._main.ride_pressed.emit()
	await wait(5)

	print("from a ride")
	h.toggle_menu()
	h._show_settings(true)
	await wait(2)
	await open()
	for id in e.ids:
		if id != "combo":
			var r := at(id)
			ok(id + " shows, in the window", HudLayout.slot(id).is_visible_in_tree() and r.has_area() and root.get_visible_rect().encloses(r), str(r))
	ok("combo score is off, so out of the way", not HudLayout.slot("combo").visible)
	for a in e.ids:
		for b in e.ids:
			if a < b and a != "combo" and b != "combo":
				if at(a).intersects(at(b)):
					ok("%s / %s apart" % [a, b], false, "%s %s" % [at(a), at(b)])
	for id in e.ids:
		if id != "combo" and at(id).intersects(e._panel.get_global_rect()):
			ok("the panel's clear of " + id, false, "%s %s" % [at(id), e._panel.get_global_rect()])

	print("mouse")
	var was := at("cockpit")
	await drag(was.get_center(), was.get_center() + Vector2(-400, -100))
	ok("dragging moves it", near(at("cockpit").position, was.position + Vector2(-400, -100)), "%s to %s" % [was, at("cockpit")])
	ok("and picks it", e.picked == "cockpit")
	await key(KEY_Z, true)
	ok("Ctrl+Z puts it back", near(at("cockpit").position, was.position) and not HudLayout.moved("cockpit"), str(at("cockpit")))
	await key(KEY_Y, true)
	ok("Ctrl+Y moves it again", near(at("cockpit").position, was.position + Vector2(-400, -100)))
	was = at("online")
	await drag(was.get_center(), Vector2(5000, 300))
	ok("it can't leave the window", root.get_visible_rect().encloses(at("online")), str(at("online")))
	was = at("chat")
	await drag(was.get_center(), was.get_center() + Vector2(3, -200), false)
	ok("it snaps to the margin", absf(at("chat").position.x - Hud.EDGE) < 0.6, str(at("chat")))
	e.pick("tricks")
	await wait(2)
	was = at("tricks")
	var grip := e._grip("tricks").get_center()
	await drag(grip, grip + Vector2(-was.size.x * 0.5, 0))
	ok("dragging the corner resizes it", HudLayout.size_of("tricks") > 1.25 and at("tricks").size.x > was.size.x * 1.2, str(HudLayout.size_of("tricks")))
	var k := HudLayout.size_of("tricks")
	mouse(at("tricks").get_center(), MOUSE_BUTTON_WHEEL_DOWN, true)
	mouse(at("tricks").get_center(), MOUSE_BUTTON_WHEEL_DOWN, true)
	await wait(2)
	ok("the wheel resizes it", is_equal_approx(HudLayout.size_of("tricks"), k - 0.1), str(HudLayout.size_of("tricks")))
	e.undo()
	ok("wheel clicks undo together", is_equal_approx(HudLayout.size_of("tricks"), k))

	print("keys and controller")
	await pad(JOY_BUTTON_RIGHT_SHOULDER)
	ok("RB picks the next", e.picked == "level", e.picked)
	await pad(JOY_BUTTON_LEFT_SHOULDER)
	await pad(JOY_BUTTON_LEFT_SHOULDER)
	ok("LB the one before", e.picked == "drop", e.picked)
	was = at("drop")
	await key(KEY_RIGHT, false, true)
	await key(KEY_DOWN)
	ok("arrows nudge", near(at("drop").position, was.position + Vector2(10, 1), 0.6), "%s to %s" % [was, at("drop")])
	await key(KEY_H)
	ok("H turns it off, and its setting", not h.settings["show_start"] and not h._toggles["show_start"].button_pressed)
	ok("it still shows, faintly, while it's picked", HudLayout.slot("drop").visible and HudLayout.slot("drop").modulate.a < 0.6)
	e.pick("crash")
	ok("and not once another is", not HudLayout.slot("drop").visible)
	await key(KEY_H)
	ok("the crash sticker can be off too", HudLayout.hidden.has("crash"))

	print("other windows")
	for s: Vector2i in SIZES:
		root.size = s
		await wait(5)
		for id in e.ids:
			var r := at(id)
			if not root.get_visible_rect().grow(1.0).encloses(r):
				ok("%s in the window at %d x %d" % [id, s.x, s.y], false, str(r))
		ok("the panel's in the window at %d x %d" % [s.x, s.y], root.get_visible_rect().encloses(e._panel.get_global_rect()), str(e._panel.get_global_rect()))
		ok("online is still by the right edge", at("online").end.x > s.x - 12.0, str(at("online")))
	root.size = Vector2i(1366, 768)
	await wait(5)

	print("colour")
	var red := UiStyle.ACCENT
	var worn := wearing(red)
	var blue := Color("#2f72b8")
	e.set_colour(blue)
	await wait(2)
	ok("the accent changes", UiStyle.ACCENT.is_equal_approx(blue) and Gauges.ACCENT.is_equal_approx(blue) and Progress.CARD.is_equal_approx(blue))
	ok("nothing's left in the old one (%d were)" % worn, worn > 3 and wearing(red) == 0, "%d left" % wearing(red))
	ok("it's kept for next time", UiStyle._saved_accent().is_equal_approx(blue))
	e.undo()
	ok("undo brings the red back", UiStyle.ACCENT.is_equal_approx(red) and wearing(red) == worn, "%d of %d" % [wearing(red), worn])
	e.redo()

	print("done")
	var kept := HudLayout.snapshot()
	await pad(JOY_BUTTON_B)
	ok("B closes it", h._hud_editor == null and h._settings_page.visible and not HudLayout.editing)
	ok("no samples left", h._crash.text == "" and not m.race._clock_box.visible and m.net_hud._feed.get_child_count() == 0 \
		and m.progress._card_box.modulate.a == 0.0 and m.progress._banner.modulate.a == 0.0)
	h.toggle_menu()
	if h.is_menu_open():
		h.toggle_menu()
	await wait(5)
	ok("back to riding", not paused and not h.is_menu_open())
	ok("the pieces turned off stay off", not HudLayout.slot("crash").visible and not h._drop.visible)
	ok("the combo score and the music card are gone", not m.combo._root.visible and not h._np.visible)
	var there := at("cockpit")
	h._controls_t = 99.0
	await wait(5)
	ok("a moved cockpit stays put as the hints fade", near(at("cockpit").position, there.position, 0.1))
	m.progress._card_land("LEFT WHIP", "CLEAN", Progress.GREEN, "9 M", 90, 1)
	await wait(3)
	var right := at("tricks").end.x
	m.progress._card_land("RIGHT BACKFLIP 360 TABLETOP", "CLEAN", Progress.GREEN, "9 M", 90, 1)
	await wait(3)
	ok("a longer trick grows away from its edge", absf(at("tricks").end.x - right) < 1.0, "%.1f %.1f" % [right, at("tricks").end.x])

	print("kept")
	HudLayout.restore({})
	ok("(cleared)", HudLayout.places.is_empty())
	HudLayout.restore(HudLayout._read())
	ok("the file has it all", HudLayout.snapshot() == kept, "%s and %s" % [HudLayout.snapshot(), kept])
	HudLayout.restore({"places": {"cockpit": {"hold": 3, "off": "x"}, "nope": {}, "chat": {"hold": Vector2(9, 9), "off": Vector2(NAN, 0)}},
		"sizes": {"chat": 900.0, "clock": "big"}, "hidden": {"chat": "yes"}})
	ok("a broken file does no harm", HudLayout.places.is_empty() and HudLayout.size_of("chat") == HudLayout.BIGGEST and HudLayout.hidden.is_empty())
	HudLayout.restore({"places": 4, "sizes": [], "hidden": null})
	ok("nor a very broken one", HudLayout.places.is_empty() and HudLayout.sizes.is_empty())
	HudLayout.restore(kept)

	print("reset")
	h.toggle_menu()
	h._show_settings(true)
	await open()
	e.reset_all()
	await wait(2)
	ok("everything's back", HudLayout.places.is_empty() and HudLayout.sizes.is_empty() and HudLayout.hidden.is_empty() \
		and h.settings["show_start"] and UiStyle.ACCENT.is_equal_approx(red) and not h.settings["combo_scoring"])
	e.undo()
	ok("and that can be undone", HudLayout.snapshot() == kept and not h.settings["show_start"] and UiStyle.ACCENT.is_equal_approx(blue))
	e.redo()
	e.back()
	print("HUD EDITOR CHECK %s: %d checks, %d bad" % ["ALL OK" if bad == 0 else "FAILED", n, bad])
	quit(1 if bad else 0)
