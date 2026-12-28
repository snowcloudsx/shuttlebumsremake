extends SceneTree
## Suspension, brakes, motor, stance and poses have one home, the tweak menu: the Garage, the
## workbench and the closet don't repeat them, nothing they could do is lost, and every way in
## (pause menu, Garage, the computer in the house) lands on the ride with it open.
##   XDG_DATA_HOME=$(mktemp -d) godot --headless --audio-driver Dummy --fixed-fps 60 --path . -s tools/garage_menus_check.gd
## (part colours have a BRAKES and a SUSPENSION heading of their own: those are paint)
const PAINT := ["brakes", "suspension"]
const GONE := ["motor", "brakes", "suspension", "how you move", "riding style", "stance, whips and tricks", "stance, whips and body positions",
	"reset suspension to stock", "reset brakes to stock", "reset motor to stock", "looseness", "snap", "spring rate", "sag", "compression", "rebound", "volume spacers", "front / rear", "show in"]
var bad := 0
var n := 0
var m: Node
var h: Hud
var b: Bike

func ok(what: String, good: bool, more := "") -> void:
	n += 1
	if not good:
		bad += 1
	print("  %s  %s%s" % ["ok " if good else "BAD", what, "" if good or more == "" else "  (%s)" % more])

func wait(frames: int) -> void:
	for i in frames:
		await process_frame

func words(from: Node) -> Array:
	return from.find_children("*", "", true, false).filter(func(c: Node) -> bool: return c is Label or c is Button) \
		.map(func(c: Node) -> String: return str(c.get("text")))

func link(g: Garage, has: String) -> Button:
	for c in g._tab_list.find_children("*", "Button", true, false):
		if (c as Button).text.contains(has):
			return c
	return null

func riding(what: String) -> void:
	await wait(8)
	ok(what, h.tweaks != null and h.tweaks._root.visible and not paused and not h.is_menu_open() and not h.on_foot and h._garage == null and h._gauges.visible and not b.freeze,
		"open %s paused %s menu %s on foot %s frozen %s" % [h.tweaks != null, paused, h.is_menu_open(), h.on_foot, b.freeze])
	if h.tweaks:
		h.tweaks.close()
	await wait(3)

func pages(mode: String) -> void:
	var g: Garage = h._garage
	for i in Garage.TAB_NAMES.size():
		if not g._tabs[i].visible:
			continue
		g._show_tab(i)
		await wait(2)
		for title: String in g._folds_open.keys():      # (folds open too: rows in a closed one count)
			g._folds_open[title] = true
		g._show_tab(i)
		await wait(2)
		var again := words(g._tab_list).filter(func(t: String) -> bool: return t.to_lower().strip_edges() in GONE)
		if i == Garage.BIKE:
			ok("%s: brakes and suspension only as part colours" % mode, again.size() <= PAINT.size() and g._tab_list.find_children("*", "HSlider", true, false).is_empty(), str(again))
			again = again.filter(func(t: String) -> bool: return t.to_lower() not in PAINT)
		ok("%s, %s: nothing the tweak menu has" % [mode, Garage.TAB_NAMES[i]], again.is_empty(), str(again))
		if i == Garage.RIDER:
			ok("%s: no way out of the clothes" % mode, link(g, "Tweak menu") == null)
		if i in [Garage.BIKE, Garage.MOVES]:
			var l := link(g, "Tweak menu")
			ok("%s, %s: one line says where it went" % [mode, Garage.TAB_NAMES[i]], l != null and l.size.x <= g._tab_list.size.x + 1.0)
	# Reset tab puts the paint back, not the tuning you can't see here
	if g._tabs[Garage.BIKE].visible:
		g._look["fork_spring"] = 140
		g._look["brake_power"] = 80
		g._show_tab(Garage.BIKE)
		g._reset_tab()
		ok("%s: Reset tab leaves the tuning alone" % mode, int(g._look["fork_spring"]) == 140 and int(g._look["brake_power"]) == 80)
		g._look["fork_spring"] = 100
		g._look["brake_power"] = 100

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
	b = h.bike
	if h._input_ask:
		h._input_ask.queue_free()
		h._input_ask = null

	print("the Garage, from the home screen")
	h.show_main_menu()
	await wait(2)
	h._open_garage()
	await wait(4)
	await pages("Garage")
	h._garage._show_tab(Garage.BIKE)
	await wait(2)
	link(h._garage, "Tweak menu").pressed.emit()
	await riding("its Bike tab goes out on the ride with the tweak menu open")
	h.show_main_menu()
	await wait(2)
	h._open_garage()
	await wait(4)
	h._garage._show_tab(Garage.MOVES)
	await wait(2)
	link(h._garage, "Tweak menu").pressed.emit()
	await riding("so does Moves")

	print("in the house")
	ok("there is a house", m.house != null)
	if m.house:
		m._enter_house()
		await wait(10)
		for mode: String in ["garage", "closet"]:
			m._use_in_house(mode)
			await wait(10)
			ok("the %s is the %s" % [mode, mode], h._garage != null and h._garage.stage_mode == ("shop" if mode == "garage" else "closet"))
			await pages("workbench" if mode == "garage" else "closet")
			h._garage.close()
			await wait(10)
			ok("closing the %s leaves you in the house" % mode, h.on_foot and h._garage == null)
		m._use_in_house("garage")
		await wait(10)
		h._garage._show_tab(Garage.BIKE)
		await wait(2)
		link(h._garage, "Tweak menu").pressed.emit()
		await riding("the workbench goes out on the ride with it open")
		m._enter_house()
		await wait(10)
		m._use_in_house("computer")
		await wait(3)
		var app := HouseDesktop.APPS.map(func(a: Array) -> String: return a[0]).find("tweaks")
		ok("the computer has it", app >= 0)
		var win := Rect2(Vector2.ZERO, Vector2(root.size) - Vector2(0, 52))
		ok("every app fits the screen", m.desktop._icons.all(func(i: Button) -> bool: return win.encloses(i.get_global_rect())),
			str(m.desktop._icons[-1].get_global_rect()))
		m.desktop._icons[app].pressed.emit()
		await riding("and opens it on the ride")

	print("the pause menu")
	h.toggle_menu()
	await wait(3)
	ok("it has a row", h._tweak_row.is_visible_in_tree() and h._tweak_row.text.to_lower() == "tweak menu", h._tweak_row.text)
	var rows: Array = h._pause_rows.get_children().filter(func(c: Control) -> bool: return c is Button and c.visible)
	ok("the rows fit without scrolling", rows.all(func(c: Control) -> bool: return Rect2(Vector2.ZERO, Vector2(root.size)).encloses(c.get_global_rect())), "%d rows" % rows.size())
	h._tweak_row.pressed.emit()
	await riding("it opens it on the ride")
	h._show_settings(true)
	ok("Settings lists only its key", words(h._settings_page).filter(func(t: String) -> bool: return t.to_lower() == "tweak menu").size() == 1)
	h._show_settings(false)
	h._menu.hide()
	paused = false
	await wait(3)

	print("nothing the old menus could do is lost")
	h.toggle_tweaks()
	await wait(4)
	var t: TweakMenu = h.tweaks
	var have := {}
	var look := GarageLook.get_look()
	for mode in 2:
		look["brake_mode"] = mode
		for tab in 4:
			t.show_tab(tab)
			for id: String in t._ids():
				have[id] = true
	look["brake_mode"] = 0
	var keys: Array = GarageLook.SUSPENSION_KEYS + GarageLook.BRAKE_KEYS.filter(func(k: String) -> bool: return k != "brake_mode")
	if not b.moto.is_empty():
		keys += GarageLook.MOTOR_KEYS
	ok("every suspension, brake and motor setting", keys.all(func(k: String) -> bool: return have.has("look:" + k)), str(keys.filter(func(k: String) -> bool: return not have.has("look:" + k))))
	t.show_tab(1)
	ok("every way you move, and the trick side", ["loose", "snap", "sway"].all(func(k: String) -> bool: return have.has("style:" + k)) and "Trick side" in words(t._list))
	t.show_tab(0)
	ok("whip poses on or off", "Whip poses in the air" in words(t._list))
	for pose: String in BodyPoses.pose_ids():
		t._pose = pose
		t.show_tab(0)
		for k: String in BodyPoses.PHYSICS.keys() + BodyPoses.LOOK.keys():
			if not t._ids().has("pose:%s:%s" % [pose, k]):
				ok("%s %s" % [pose, k], false)
	ok("all %d poses, each with all its sliders" % BodyPoses.pose_ids().size(), t._ids().size() == 12)

	print("holding a pose to see it")
	t._pose = ""
	t.show_tab(0)
	Input.action_press("throttle")
	await wait(120)
	var v := b.linear_velocity
	var at := b.global_position
	var drop: OptionButton = t._list.find_children("*", "OptionButton", true, false)[1]
	drop.item_selected.emit(1 + BodyPoses.pose_ids().find("whip_left" if "whip_left" in BodyPoses.pose_ids() else BodyPoses.pose_ids()[-1]))
	await wait(30)
	ok("picking one pose holds the rider in it", b.is_previewing() and t._hold and b.global_position.distance_to(at) < 0.6, "%.2f m off" % b.global_position.distance_to(at))
	var lay := b.rider.skin.skeleton.get_bone_global_pose(RiderSkin.B.PELVIS).origin
	t.change(["pose:%s:hang" % t._pose], t.spec("pose:%s:hang" % t._pose)[1])
	await wait(3)
	ok("a slider shows on them at once", lay.distance_to(b.rider.skin.skeleton.get_bone_global_pose(RiderSkin.B.PELVIS).origin) > 0.01)
	t.undo()
	ok("a throttle already held doesn't let go", t._hold)
	Input.action_release("throttle")
	await wait(3)
	Input.action_press("throttle")
	await wait(2)
	ok("pressing it again rides on, as fast as you were", not t._hold and not b.is_previewing() and not b.freeze and b.linear_velocity.length() > v.length() * 0.8 and b.global_position.distance_to(at) < 1.5,
		"%.1f of %.1f m/s, %.2f m off" % [b.linear_velocity.length(), v.length(), b.global_position.distance_to(at)])
	await wait(60)
	ok("without falling over", not b.is_crashed)
	ok("sat as you were before it", b._last_pose_off.length() < 0.6, "%.2f m off" % b._last_pose_off.length())
	Input.action_release("throttle")
	t.hold_pose(true)
	await wait(3)
	var ev := InputEventKey.new()
	ev.keycode = KEY_R
	ev.physical_keycode = KEY_R
	ev.pressed = true
	var was := b.global_position
	root.push_input(ev, true)
	await wait(10)
	ok("reset takes you to the start, let go", not t._hold and not b.is_previewing() and b.global_position.distance_to(was) > 1.0, "%.2f m" % b.global_position.distance_to(was))
	t.hold_pose(true)
	t.show_tab(2)
	ok("another tab lets go", not b.is_previewing())
	t.show_tab(0)
	t.hold_pose(true)
	await wait(2)
	t.close()
	await wait(3)
	ok("so does closing it", not b.is_previewing() and not b.freeze and h.tweaks == null)
	h.toggle_tweaks()
	await wait(3)
	h.show_main_menu()
	await wait(3)
	ok("the home screen puts it away (an outfit from the account can't undo it)", h.tweaks == null)

	print("%s: %d checks, %d bad" % ["ALL OK" if bad == 0 else "PROBLEMS", n, bad])
	quit(0 if bad == 0 else 1)
