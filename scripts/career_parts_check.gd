class_name CareerPartsCheck
extends Node
## Parts: how each material goes, and buying them.
##   -- --pit --season dry --damage --parts-check <dir> --part break          (numbers, no window needed)
##   -- --career --career-check <dir> --chapter 2 --season dry --beat 4 --step flat --parts-check <dir> --part shop

var shop: CareerPartsShop
var bad := 0
var _dir := ""


func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	_dir = a[a.find("--parts-check") + 1]
	DirAccess.make_dir_recursive_absolute(_dir)
	if a.has("ride"):
		_ride.call_deferred()
	elif a.has("shop"):
		_shop.call_deferred()
	elif a.has("bikes"):
		_bikes.call_deferred()
	else:
		_break.call_deferred()


func _ok(what: String, good: bool) -> void:
	print("PARTS %s %s" % ["ok " if good else "BAD", what])
	bad += 0 if good else 1


func _end() -> void:
	print("PARTS CHECK: %s" % ("ALL OK" if bad == 0 else "%d BAD" % bad))
	await get_tree().create_timer(0.2).timeout
	OS.kill(OS.get_process_id())


## Every bike there is with every part there is on it; and a save from before parts were for sale.
func _bikes() -> void:
	var b := shop.world.bike
	for k in 200:
		await get_tree().create_timer(0.1).timeout
		if b.damage and not shop.world.opening():
			break
	var d := b.damage
	var mass0 := b.mass
	for kind: Dictionary in BikeCatalog.BIKES:
		if not bool(kind.get("story", true)):
			continue
		var look := GarageLook.get_look().duplicate()
		look["bike"] = kind["id"]
		GarageLook.apply_bike(b, look)
		await get_tree().process_frame
		var slots := CareerParts.slots_of(kind).map(func(r: Array) -> String: return r[0])
		var tried := 0
		var wrong: PackedStringArray = []
		var stock_kg := b.mass
		for sl: String in slots:
			for o: Dictionary in CareerParts.options(sl, kind):
				d.fit(sl, o["id"])
				tried += 1
				if not is_finite(b.mass) or absf(b.mass - stock_kg) > 4.0 or not d.strength(sl) > 0.0 or CareerParts.price(sl, o) <= 0:
					wrong.append("%s/%s (%.2f kg, str %s)" % [sl, o["id"], b.mass - stock_kg, d.strength(sl)])
			d.fit(sl, "")
		_ok("%s: %d slots, %d parts, %.1f kg; wrong: %s" % [kind["id"], slots.size(), tried, b.mass, wrong], wrong.is_empty() and absf(b.mass - stock_kg) < 0.001)
	# a save from the morning of 2026-12-21: a flat, a bent rim, none of the books
	var old := {"tire_f": "ok", "tire_r": "flat", "rim_f": 0.2, "rim_r": 0.0, "bar": 0.1, "pads": 0.6, "hanger": 0.0}
	d.free()
	await get_tree().process_frame
	GarageLook.apply_bike(b, GarageLook.get_look())        # (back on the bike it began on)
	await get_tree().process_frame
	_ok("off again, it weighs what it did (%.3f, was %.3f)" % [b.mass, mass0], b.damage == null and absf(b.mass - mass0) < 0.001)
	var n := BikeDamage.create(b, JSON.parse_string(JSON.stringify(old)), {})
	add_child(n)
	for k in 30:
		await get_tree().physics_frame
	_ok("an old save keeps its damage and gets the rest", n.s["tire_r"] == "flat" and is_equal_approx(n.s["rim_f"], 0.2) and BikeDamage.BOOKS.all(func(k: String) -> bool: return n.s.has(k)) and n.s.has("tube_f"))
	n.fit("bar", "onedown_c")
	b.is_crashed = false
	n._slam(0, 9.0, 1.0)
	_ok("and it can be bought for and bent (bar %s, back rim %.3f, crashed %s)" % [n.s["fit"], n.s["rim_r"], b.is_crashed], n.s["fit"]["bar"] == "onedown_c" and float(n.s["rim_r"]) > 0.0)       # (wheel 0 is the back one)
	_end()


## Out on the street: does it ride with what's broken, and does a cracked bar really go under you?
func _ride() -> void:
	var w := shop.world
	var b := w.bike
	await get_tree().create_timer(1.0).timeout
	while w.opening():
		await get_tree().create_timer(0.2).timeout
	var at := Vector3(-191.0, w.terrain.get_height(-191.0, -120.0), -120.0)
	var face := Basis(Vector3.UP, PI)
	var d := b.damage
	for f: Array in [["nothing", "", 0.0], ["cracked carbon bar", "bar", 0.75], ["broken bar", "bar", -1.0], ["broken frame", "frame", -1.0], ["broken pedal", "pedals", -1.0], ["broken crank", "cranks", -1.0]]:
		for sl: String in ["bar", "frame", "pedals", "cranks"]:
			d.fit(sl, "")
		if f[1] != "":
			if f[2] > 0.0:
				d.fit(f[1], "onedown_c")
				d.s["crack"][f[1]] = f[2]
			else:
				d.s["broke"][f[1]] = true
		d.said.clear()
		shop._was_down = false                         # (not the old one back on: that's what's being tried)
		b.is_crashed = false
		w.main._place_bike(Transform3D(face, at + Vector3.UP * (1.9 if f[2] > 0.0 else 0.45)), face * Vector3(0, 0, -5.0))
		var drops := 0
		var top := 0.0
		var x0 := b.global_position
		Input.action_press("throttle", 1.0)
		for k in 420:
			await get_tree().physics_frame
			top = maxf(top, b.speed)
			if f[2] > 0.0 and not b.is_crashed and k % 105 == 104:      # dropped again and again on a bar that's going
				drops += 1
				w.main._place_bike(Transform3D(face, at + Vector3.UP * 1.5), face * Vector3(0, 0, -5.0))
				Input.action_press("throttle", 1.0)
			if b.is_crashed:
				break
			if k == 150 and DisplayServer.get_name() != "headless":
				var cam := Camera3D.new()
				add_child(cam)
				cam.fov = 40.0
				var x := b.get_global_transform_interpolated()
				cam.look_at_from_position(x * Vector3(1.3, 1.15, -2.3), x * Vector3(0, 0.6, -0.1))
				var had := get_viewport().get_camera_3d()
				cam.make_current()
				await get_tree().process_frame
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png(_dir.path_join("ride_%s.png" % str(f[0]).replace(" ", "_")))
				had.make_current()
				cam.queue_free()
		Input.action_release("throttle")
		print("PARTS ride, %-20s top %.1f m/s, went %.0f m, crashed %s, creaks %s, said %s" % [f[0], top, x0.distance_to(b.global_position), b.is_crashed, d.s["heard"], d.said])
		if f[2] < 0.0:
			_ok("you can still limp on a %s" % f[0], not b.is_crashed)
	_end()


## Landing after landing at one speed: [landings to the first crack, to it snapping, creaks heard, bend] (0: never).
func _wear_out(d: BikeDamage, slot: String, id: String, vn: float, most: int) -> Array:
	d.fit(slot, id)
	d.said.clear()
	var crack := 0
	for n in range(1, most + 1):
		d._creak_t = 0.0
		if slot == "rim_r":
			d._dent(slot, (vn - BikeDamage.SAFE * d._k(slot, "str")) * 0.075, vn / BikeDamage.RIM_LIMIT)
		else:
			d._load(slot, vn / float(BikeDamage.LIMIT[slot][0]))
		if crack == 0 and d._of("crack", slot) > 0.0:
			crack = n
		if d.is_broke(slot):
			var heard := d._of("heard", slot)
			d.bike.is_crashed = false
			return [crack, n, heard, d.bend_of(slot)]
	return [crack, 0, d._of("heard", slot), d.bend_of(slot)]


func _break() -> void:
	await get_tree().create_timer(1.0).timeout
	var bike := shop.world.bike
	var d := bike.damage
	d.set_physics_process(false)
	bike.freeze = true
	print("PARTS %-28s %-16s %s" % ["", "", "landings at 3.5, 5.5, 7.0, 8.5, 10 m/s into the ground: cracks at / snaps at (creaks first) bend; after one hard hit, landings of 3.5 / 5.5 till it goes"])
	for slot: String in ["bar", "frame", "cranks", "pedals", "rim_r"]:
		for o: Dictionary in CareerParts.options(slot, {}):
			var line := ""
			for vn: float in [3.5, 5.5, 7.0, 8.5, 10.0]:
				var r := _wear_out(d, slot, o["id"], vn, 1500)
				line += "%14s" % ("%s/%s(%d)%s" % [r[0] if r[0] else "-", r[1] if r[1] else "-", r[2], (" b%.1f" % r[3]) if r[3] > 0.02 else ""])
				if vn == 3.5 and (r[0] > 0 and r[0] < 400 or r[1] > 0 and r[1] < 400):
					_ok("%s %s lasts on clean landings" % [slot, o["name"]], false)
				if r[1] > 0 and r[2] < BikeDamage.WARN:
					_ok("%s %s warned you first" % [slot, o["name"]], false)
				if r[1] > 0 and str(o["mat"]) == CareerParts.STEEL:
					_ok("%s steel doesn't snap" % slot, false)
				if r[3] > 0.02 and CareerParts.is_carbon(o) and r[1] == 0:
					_ok("%s carbon doesn't bend" % slot, false)
			# one hit that cracks it, then nothing but ordinary landings
			for vn: float in [3.5, 5.5]:
				d.fit(slot, o["id"])
				d._creak_t = 0.0
				d._load(slot, 1.12 * float(o["str"]))
				var n := 0
				while n < 900 and not d.is_broke(slot):
					n += 1
					d._creak_t = 0.0
					d._load(slot, vn / float(BikeDamage.LIMIT[slot][0] if slot != "rim_r" else BikeDamage.RIM_LIMIT))
				line += "%8s" % (n if d.is_broke(slot) else "-")
				if CareerParts.is_carbon(o) and (n < 4 or n >= 900):
					_ok("%s %s goes on an ordinary landing one day (%d)" % [slot, o["name"], n], false)
				bike.is_crashed = false
			print("PARTS %-28s %-16s %s" % [o["name"], str(o["mat"]), line])
			d.fit(slot, "")
	# weight and feel get to the bike, and come off it again
	var kg0 := bike.mass
	d.fit("frame", "hornet")
	d.fit("rim_r", "durock")
	_ok("a heavy frame weighs on it (%.2f -> %.2f kg)" % [kg0, bike.mass], bike.mass > kg0 + 1.3)
	d.fit("frame", "")
	d.fit("rim_r", "")
	d.fix("tire_r")
	_ok("and off again", is_equal_approx(bike.mass, kg0))
	d._work_out(0.0)
	_ok("all stock rides as it did (%s %s %s %s %.3f)" % [d.grip, d.drag, d.brake, d.damp, d.arms],
		d.grip == [1.0, 1.0] and d.drag == [1.0, 1.0] and d.brake == [1.0, 1.0] and d.damp == [1.0, 1.0] and d.arms == 1.0 and d.pull == 0.0)
	_end()


# ------------------------------------------------------------------ the binder

func _press(k: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = k
		e.keycode = k
		e.pressed = down
		Input.parse_input_event(e)
		for n in 3:
			await get_tree().process_frame


func _pad(k: JoyButton) -> void:
	for down in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = k
		e.pressed = down
		e.pressure = 1.0 if down else 0.0
		Input.parse_input_event(e)
		for n in 5:
			await get_tree().process_frame


func _shot(name: String) -> void:
	await get_tree().create_timer(0.9).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_dir.path_join(name + ".png"))


func _opt(key: String) -> Button:
	for b: Node in shop._opts.find_children("*", "Button", true, false):
		if str(b.get_meta("opt", "")) == key:
			return b
	return null


## Press an option the way you do: onto it, once to ask, once to buy.
func _buy(key: String) -> void:
	for n in 2:
		_opt(key).grab_focus()
		await _press(KEY_ENTER)
		await get_tree().create_timer(0.15).timeout


func _shop() -> void:
	var w := shop.world
	while w.opening() or w.bike.damage == null or not Career.running():
		await get_tree().create_timer(0.2).timeout
	await get_tree().create_timer(1.0).timeout
	var c := Career.instance
	var d := w.bike.damage
	c.money = 1000
	Career.set_flag("evan_at", "counter")
	var at := w.shop.global_transform * Transform3D(Basis(Vector3.UP, PI), Vector3(-2.75, 0.05, -0.95))
	w.foot.start(at)
	w.bike.global_position = w.shop.global_transform * Vector3(0.9, w.foot._stand_y, -2.6)
	await get_tree().create_timer(1.2).timeout
	print("PARTS target %s, evan_at %s, busy %s" % [w.foot.target.get("use", ""), Career.flag("evan_at", ""), w.busy()])
	await _shot("0_counter")
	await _press(KEY_E)
	_ok("E at the binder opens it", shop.is_open)
	if not shop.is_open:
		_end()
		return
	await _shot("1_bar")
	var m := c.money
	_opt("").grab_focus()
	await _press(KEY_ENTER)
	_ok("one press only asks", c.money == m)
	await _buy("bossbar")
	_ok("the steel bar's on, at cost ($%d)" % (m - c.money), str(d.s["fit"].get("bar", "")) == "bossbar" and m - c.money == 38)
	_ok("the bank has it", str((c.ledger[-1] as Dictionary)["text"]) == "Evan's shop: Oddity Boss Bar")
	await _shot("2_bossbar")
	shop.pick("frame")
	shop._fill_slots()
	await _shot("3_frame")
	m = c.money
	_opt("nomadd").grab_focus()
	await _press(KEY_ENTER)
	await _press(KEY_ENTER)
	_ok("too dear: nothing happens, and it says so", not (d.s["fit"] as Dictionary).has("frame") and shop._say.text == "Not enough money.")
	await _shot("4_too_dear")
	# a hidden crack: not on the list till he's found it
	d.s["crack"]["cranks"] = 0.4
	d.fit("cranks", "nextr")
	d.s["crack"]["cranks"] = 0.4
	_ok("carbon hides it", shop.condition("cranks")[0] == "")
	shop.check_over()
	_ok("he finds it", shop.condition("cranks")[0] == "cracked" and shop._say.text == "Cracked: cranks.")
	shop.pick("cranks")
	shop._fill_slots()
	await _shot("5_cracked")
	# bent aluminum: straightened once
	d.fit("bar", "")
	d.s["bar"] = 0.8
	d._work_out(0.0)
	shop.pick("bar")
	shop._fill_slots()
	await _shot("5b_bent")
	_ok("bent shows", shop.condition("bar")[0] == "bent" and d.can_straighten("bar"))
	shop.straighten()
	d.s["bar"] = 0.5
	_ok("once, for aluminum", not d.can_straighten("bar"))
	# in two and broke: on the tab, the cheapest only
	c.money = 3
	d.s["broke"]["bar"] = true
	d._work_out(0.0)
	shop.pick("bar")
	shop._fill_slots()
	await _shot("6_tab")
	await _buy("#used")
	_ok("no money and no bars: on the tab (%d)" % c.money, c.money == 3 - 9 and not d.is_broke("bar"))
	c.money = 500
	shop.pick("tire_r")
	shop.casing = "dh"
	shop._fill_opts()
	await _buy("asseguy:dh")
	_ok("a tire in the casing you picked", str(d.s["fit"].get("tire_r", "")) == "asseguy:dh")
	shop._fill_slots()
	await _shot("7_tire")
	await _press(KEY_ESCAPE)
	_ok("Esc closes it, and nothing else opens", not shop.is_open and not w.foot.locked and not w.main.hud.is_menu_open())
	# the same with a controller
	for a: Array in [["ui_accept", JOY_BUTTON_A], ["ui_down", JOY_BUTTON_DPAD_DOWN], ["ui_up", JOY_BUTTON_DPAD_UP], ["ui_left", JOY_BUTTON_DPAD_LEFT], ["ui_right", JOY_BUTTON_DPAD_RIGHT]]:
		var e := InputEventJoypadButton.new()      # (CareerCheck takes them out, to keep a real pad out of the tests)
		e.button_index = a[1]
		e.device = -1
		InputMap.action_add_event(a[0], e)
	w.foot.start(at)
	await get_tree().create_timer(0.8).timeout
	print("PARTS pad: target %s, talking %s, choice %s" % [w.foot.target.get("use", ""), shop._talking(), w.panel_open()])
	await _pad(JOY_BUTTON_X)
	_ok("pad: X at the binder opens it", shop.is_open)
	if shop.is_open:
		var was := get_viewport().gui_get_focus_owner()
		await _pad(JOY_BUTTON_DPAD_DOWN)
		var now := get_viewport().gui_get_focus_owner()
		_ok("pad: down moves", now != null and now != was)
		await _pad(JOY_BUTTON_A)
		_ok("pad: A picks the part (%s)" % shop.slot, now != null and str(shop.slot) == str(now.get_meta("slot", "")) if is_instance_valid(now) else shop.slot != "tire_r")
		await _pad(JOY_BUTTON_DPAD_RIGHT)
		_ok("pad: right goes to what he's got", shop._opts.is_ancestor_of(get_viewport().gui_get_focus_owner()))
		await _pad(JOY_BUTTON_DPAD_LEFT)
		_ok("pad: and left comes back", shop._slots.is_ancestor_of(get_viewport().gui_get_focus_owner()))
		await _pad(JOY_BUTTON_B)
		_ok("pad: B closes it", not shop.is_open and not w.main.hud.is_menu_open())
	# it's in the save, and comes back
	var c2 := Career.new()
	c2.load_save()
	_ok("saved", str((c2.flags["bike"]["fit"] as Dictionary).get("tire_r", "")) == "asseguy:dh")
	c2.free()
	# shut, and in two: the old one goes back on
	Career.set_flag("evan_at", "")
	d.s["broke"]["bar"] = true
	w.bike.is_crashed = true
	await get_tree().process_frame
	await get_tree().process_frame
	w.bike.is_crashed = false
	await get_tree().process_frame
	await get_tree().process_frame
	_ok("shut: the old one's back on", not d.is_broke("bar") and w.foot._note.text == "Old handlebar back on")
	_end()
