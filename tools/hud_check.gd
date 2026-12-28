extends SceneTree
## The riding HUD in the real game: nothing in it overlaps or leaves the window at several sizes,
## the cockpit drops as the key hints fade, the crash sticker clears the race clock, and stickers
## stay out of the menus.
##   XDG_DATA_HOME=$(mktemp -d) godot --headless --audio-driver Dummy --path . -s tools/hud_check.gd
const SIZES := [Vector2i(1920, 1080), Vector2i(1366, 768), Vector2i(1280, 720), Vector2i(1024, 600), Vector2i(800, 600)]
var bad := 0
var n := 0

func ok(what: String, good: bool, more := "") -> void:
	n += 1
	if not good:
		bad += 1
	print("  %s  %s%s" % ["ok " if good else "BAD", what, "" if good or more == "" else "  (%s)" % more])

func wait(frames: int) -> void:
	for i in frames:
		await process_frame

func apart(what: String, a: Control, b: Control) -> void:
	var ra := a.get_global_rect()
	var rb := b.get_global_rect()
	ok(what, not ra.intersects(rb), "%s and %s" % [ra, rb])

func inside(what: String, c: Control) -> void:
	var r := c.get_global_rect()
	ok(what, root.get_visible_rect().encloses(r) and r.size.y > 8.0 and r.size.y < 200.0, str(r))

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
	var m := current_scene
	var h: Hud = m.hud
	if h._input_ask:
		h._input_ask.queue_free()
		h._input_ask = null
	h.show_main_menu()
	await wait(2)
	h._main.ride_pressed.emit()
	await wait(5)
	m.net_hud.set_process(false)
	ok("riding, no menu", not h.is_menu_open())
	ok("the start is named", h._drop_from.text == "Dropping in from Trail start", h._drop_from.text)
	for s: Vector2i in SIZES:
		root.size = s
		h._controls_t = 0.0
		await wait(4)
		print("%d x %d" % [s.x, s.y])
		for pad: bool in [false, true]:
			h.pad_active = pad
			h._build_hints()
			await wait(4)
			var who := " (controller)" if pad else " (keyboard)"
			for e: Array in [["map and start", h._drop], ["cockpit", h._gauges], ["key hints", h._controls]]:
				inside(e[0] + " in the window" + who, e[1])
			apart("cockpit / key hints" + who, h._gauges, h._controls)
			ok("cockpit in the middle" + who, absf(h._gauges.get_global_rect().get_center().x - s.x * 0.5) <= 1.0, str(h._gauges.get_global_rect()))
		# a long name is cut short, and the title makes room for the music card
		var was := h._drop.size.x
		h.start_name = "The really long start flag name someone typed"
		await wait(3)
		ok("a long start name is cut short", h._drop.size.x <= was + 1.0, "%.0f to %.0f" % [was, h._drop.size.x])
		h._np.position = Vector2(16, 16)
		h._np.size = Vector2(270, 64)
		h.set_process(false)
		h._np.show()
		h._place_drop()
		apart("map and start / music card", h._drop, h._np)
		h._np.hide()
		h.set_process(true)
		h.start_name = "Trail start"
		var up := h._gauges.global_position.y
		h._controls_t = 99.0
		await wait(4)
		ok("the cockpit drops once the hints are gone", h._gauges.global_position.y > up + 20.0)
		inside("cockpit still in the window", h._gauges)
		ok("the map and start fade with them", h._drop.modulate.a == 0.0)
		# a trick, long name and all
		var p: Progress = m.progress
		p._card_land("LEFT SWITCH BACKFLIP 720 PANCAKE WHIP NAC NAC HIGH", "CLEAN", Progress.GREEN, "18 M", 0, 2)
		await wait(2)
		p._card_tween.kill()
		p._card_box.scale = Vector2.ONE
		inside("trick sticker in the window", p._card)
		apart("trick sticker / cockpit", p._card, h._gauges)
	print("crash")
	root.size = Vector2i(1366, 768)
	h.show_crash("Over the bars")
	await wait(3)
	ok("crash sticker shows, with the reset key", h._crash_box.is_visible_in_tree() and h._crash_key.is_visible_in_tree())
	h.show_crash("Over the bars", false)
	await wait(3)
	ok("no reset key in a train run", not h._crash_key.is_visible_in_tree())
	h.set_race(true, true, false)
	m.race._clock_box.show()
	m.race._ui.show()
	m.race._clock_delta.text = "+0.84"
	m.race.set_process(false)
	h.show_crash("Over the bars")
	await create_timer(0.4).timeout
	apart("crash sticker / race clock", h._crash, m.race._clock_box)
	h.set_race(true, false, false)
	h.toggle_menu()
	await wait(3)
	ok("no crash sticker over the pause menu", not h._crash_box.is_visible_in_tree())
	ok("no trick or level sticker over the pause menu", not m.progress._root.visible)
	ok("no HUD behind the pause menu", h._drop.modulate.a == 0.0 and h._gauges.modulate.a == 0.0 and h._controls.modulate.a == 0.0)
	h.toggle_menu()
	h.show_crash("")
	await wait(3)
	ok("cleared by a reset", not h._crash_box.visible)
	ok("stickers back after the menu", m.progress._root.visible)
	h.settings["show_start"] = false
	h._apply_visibility()
	ok("the map and start can be turned off", not h._drop.visible)
	h.settings["show_inputs"] = false
	await wait(3)
	ok("the speed stays with the dials off", h._gauges.is_visible_in_tree() and not h._gauges.inputs)
	print("HUD CHECK %s: %d checks, %d bad" % ["ALL OK" if bad == 0 else "FAILED", n, bad])
	quit(1 if bad else 0)
