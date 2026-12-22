extends CareerRepairCheck
## Tests what's in your pack and the repairs with it out on the trail (career_pack.gd), by pressing real keys
## and pad buttons, on the old way up behind the shop:
##   -- --career --career-check <dir> --beat 7 --damage --pack-check <dir> --part flat|front|chain|hanger|snap|bars|shop|shut
## flat: the back one, on keys, stepping away once on the way. front: the front one, on a pad.
## hanger: eased back, letting go when it creaks. snap: hung on to till it goes. bars: against a tree
## (the right end; "bars left": the other one).
## shop: buying it all at Evan's. shut: nothing of it there before Evan's done with the story's flat, or in chapter 1.
## A second word after the part ("chain fr29") is the bike.

var pack: Node3D


func _ready() -> void:
	_t0 = Time.get_ticks_msec()
	get_window().set_flag(Window.FLAG_NO_FOCUS, true)
	var a := OS.get_cmdline_user_args()
	dir = a[a.find("--pack-check") + 1]
	DirAccess.make_dir_recursive_absolute(dir)
	_go.call_deferred(a[a.find("--part") + 1] if a.has("--part") else "flat")


func _go(part: String) -> void:
	var w := r.world
	await _wait(1.5)
	while w.opening():
		await _wait(0.2)
	Career.set_flag("evan_at", "counter")
	Career.set_flag("evening", false)
	Career.set_flag("board_lol", "wiped")
	var a := OS.get_cmdline_user_args()
	for m in Bike.MODELS.size():
		if a[-1] == str(Bike.MODELS[m]["id"]) and w.bike.model != m:
			w.bike.set_model(m)
			await _wait(0.4)
	Engine.time_scale = 1.6
	match part:
		"flat": await _flat_out(false)
		"front": await _flat_out(true)
		"chain": await _chain()
		"hanger": await _hanger_out(false)
		"snap": await _hanger_out(true)
		"bars": await _bars()
		"shop": await _buy()
		"shut": await _shut()
		"trees": await _trees()
		"look": await _look_at_flat()
	for k in _down.keys():
		_press(k, false)
	print("REPAIR CHECK pack %s: %s" % [part, "ALL OK" if bad == 0 else "%d BAD" % bad])
	await _wait(0.3)
	OS.kill(OS.get_process_id())


## Off the bike on the old way, so far along it (or by the first tree after that), the bike beside you.
## open: on the street instead, no tree anywhere near.
func _out(at := 14, by_tree := false, open := false) -> void:
	var w := r.world
	var b := w.bike
	if w.foot.active:
		w.foot.get_on()
		await _wait(0.5)
	for i in range(at, CareerMap.OLD_WAY.size() - 1):
		var p: Array = CareerMap.OLD_WAY[i]
		var q: Array = CareerMap.OLD_WAY[i + 1]
		var pos := Vector3(p[0], w.main.terrain.get_height(p[0], p[1]) + 0.45, p[1])
		var way := Vector3(float(q[0]) - float(p[0]), 0, float(q[1]) - float(p[1]))
		if open:
			pos = Vector3(CareerMap.CLINIC[0], 0, CareerMap.CLINIC[1])
			pos.y = w.main.terrain.get_height(pos.x, pos.z) + 0.45
		b.global_transform = Transform3D(Basis.looking_at(way), pos)
		b.linear_velocity = Vector3.ZERO
		b.angular_velocity = Vector3.ZERO
		if open or not by_tree:
			break
		var side := way.normalized().cross(Vector3.UP)         # (pushed in off the trail, up to one: well up to it, it rolls a bit before you're off)
		for off: float in [0.0, 1.2, -1.2, 2.4, -2.4, 3.6, -3.6]:
			var to := pos + side * off
			to.y = w.main.terrain.get_height(to.x, to.z) + 0.45
			b.global_position = to
			if float(pack.tree().get("d", 9.0)) < 1.6:
				break
		if float(pack.tree().get("d", 9.0)) < 1.6:
			break
	await _wait(0.4)
	var left := b.global_basis * Vector3.LEFT
	var s := b.global_position + left * 0.9
	w.foot.start(Transform3D(Basis.looking_at(-left), Vector3(s.x, w.foot._floor(s) + 0.05, s.z)))
	await _wait(1.0)


func _seen(use: String) -> bool:
	return str(r.world.foot.target.get("use", "")) == use


## E at the bike, and that one off the list.
func _choose(job: String, wheel := "r") -> void:
	_ok("the prompt says '%s'" % r.world.foot.target.get("label", "nothing"), _seen("fix_here"))
	await _shot("prompt")
	await _tap("act")
	await _wait(0.3)
	_ok("the list's open", pack.is_open)
	await _shot("list")
	for b: Button in pack._ui.find_children("*", "Button", true, false):
		if b.has_meta("job") and b.get_meta("job")["job"] == job and b.get_meta("job")["wheel"] == wheel:
			b.grab_focus()
	await _enter()
	await _until(func() -> bool: return r.busy and r.step() != "" and r._busy_t <= 0.0, 4.0)
	await _wait(0.8)


func _enter() -> void:
	for on in [true, false]:
		var e := InputEventKey.new()
		e.keycode = KEY_ENTER
		e.physical_keycode = KEY_ENTER
		e.pressed = on
		Input.parse_input_event(e)
		await _wait(0.1)


## Back on its wheels where it was, and everything yours again.
func _whole(was: Vector3) -> void:
	await _wait(0.9)
	var b := r.world.bike
	var f := r.world.foot
	_ok("the bike's on its wheels where it stood (%.2f m off, up %.2f)" % [b.global_position.distance_to(was), b.global_basis.y.y], b.global_position.distance_to(was) < 0.25 and b.global_basis.y.y > 0.8)
	_ok("all of it's drawn", b._rear_spin.visible and b._front_spin.visible and (r.get("_gone") as Array).is_empty())
	_ok("your hands and feet are yours again", not r.busy and r.s.is_empty() and not f.locked and not f.hands_taken and not f.bike_held and f.walker.is_physics_processing() and f.walker.work.is_empty())
	var me := f.walker.global_position
	_ok("you're standing on the ground (%.2f over it)" % (me.y - f._floor(me)), absf(me.y - f._floor(me)) < 0.25)
	await _shot("after")


func _flat_out(front: bool) -> void:
	var w := "f" if front else "r"
	var d := r.world.bike.damage
	_pad = front
	Pad.using_pad = front
	d.puncture(front)
	await _out()
	_ok("nothing in the pack: only '%s'" % r.world.foot.target.get("label", "nothing"), _seen("bike"))
	_ok("and you're told what it takes: '%s'" % r.world.foot._note.text, r.world.foot._note.text.contains("tube"))
	pack.put("tube", 1)
	await _wait(0.5)
	_ok("a tube and no pump: still not", not _seen("fix_here"))
	pack.put("pump", 1)
	await _wait(0.6)
	var was := r.world.bike.global_position
	await _choose("flat", w)
	r.s["thorn"] = true
	r.s["at"] = 2.2
	await _shot("axle")
	if not front:
		await _do(_is("bead"), 6.0)
		await _until(func() -> bool: return r._busy_t <= 0.0, 3.0)
		await _tap("away")
		await _whole(was)
		_ok("stepped away: still flat, the tube's still in the pack", d.s["tire_r"] == "flat" and pack.has("tube") == 1)
		await _choose("flat", w)
		r.s["thorn"] = true
		r.s["at"] = 2.2
	await _do(_is("bead"), 6.0)
	await _until(func() -> bool: return r._busy_t <= 0.0, 3.0)
	await _wait(0.8)
	await _shot("wheel_off")
	await _hold_to("tube", 16.0, "right", "bead")
	await _shot("tube")
	await _hold_to("feel", 5.0)
	await _tap("act")
	_ok("no new tube on top of what did it", r.step() == "feel")
	await _do(func() -> bool: return r._found, 12.0)
	await _shot("found")
	await _do(func() -> bool: return not bool(r.s["thorn"]), 3.0)
	await _wait(0.3)
	await _hold_to("in", 4.0)
	await _hold_to("on", 5.0, "", "tuck")
	await _hold_to("air", 20.0, "right", "tyre_on")
	await _wait(0.6)
	await _shot("pump")
	get_tree().create_timer(2.0).timeout.connect(_shot.bind("pumping"))
	await _do(_is("back"), 40.0)
	await _until(func() -> bool: return r._busy_t <= 0.0, 3.0)
	await _wait(0.6)
	await _shot("back_on")
	await _do(func() -> bool: return not r.busy, 8.0)
	await _whole(was)
	_ok("holds air, one tube less, the pump's kept: %s" % [Career.flag("pack", {})], d.s["tire_" + w] == "ok" and pack.has("tube") == 0 and pack.has("pump") == 1)
	await _wait(0.4)
	_ok("nothing left to fix: '%s'" % r.world.foot.target.get("label", "nothing"), _seen("bike"))


func _chain() -> void:
	var d := r.world.bike.damage
	d.s["broke"]["chain"] = true
	d.s["tired"]["chain"] = 0.98
	d._work_out(0.0)
	_ok("no drive", d.drive == 0.0)
	await _out()
	_ok("told what it takes: '%s'" % r.world.foot._note.text, r.world.foot._note.text.contains("quick link"))
	pack.put("link", 1)
	await _wait(0.6)
	var was := r.world.bike.global_position
	await _choose("chain")
	for st: String in ["ends", "link", "snap"]:
		await _shot("chain_" + st)
		get_tree().create_timer(0.5).timeout.connect(_shot.bind("chain_%s_half" % st))
		await _do(func() -> bool: return r.fix == null or r.fix.step != st, 8.0)
		await _wait(0.5)
	await _whole(was)
	_ok("it drives (%.2f), the link's used, it's still an old chain (%.2f)" % [d.drive, d._of("tired", "chain")], d.drive > 0.5 and not d.is_broke("chain") and pack.has("link") == 0 and d._of("tired", "chain") > 0.8)


func _hanger_out(hang_on: bool) -> void:
	var d := r.world.bike.damage
	d.s["hanger"] = 0.6
	await _out()
	var was := r.world.bike.global_position
	await _choose("hanger")
	await _shot("hanger")
	var fix := r.fix
	var pulls := 0
	if hang_on:
		_press("down", true)
		await _until(func() -> bool: return not is_instance_valid(fix) or fix.step == "gone", 8.0)
		_press("down", false)
		await _shot("snapped")
		_ok("it snapped, and says so: '%s'" % r.world.foot._note.text, d.s["hanger"] == 1.0 and r.world.foot._note.text.contains("snapped"))
		await _until(func() -> bool: return not r.busy, 4.0)
		await _whole(was)
		_ok("no drive, and nothing to be done about it here", d.drive == 0.0 and pack.problems().is_empty())
		return
	while is_instance_valid(fix) and r.busy and pulls < 16:
		_press("down", true)
		await _wait(1.22)
		if pulls == 1:
			await _shot("hanger_pull")
		_press("down", false)
		await _wait(0.5)
		pulls += 1
	await _whole(was)
	_ok("straight after %d pulls, it doesn't skip" % pulls, d.s["hanger"] == 0.0 and pulls > 2 and pulls < 12)


func _bars() -> void:
	var d := r.world.bike.damage
	for side: float in [-1.0 if OS.get_cmdline_user_args().has("left") else 1.0]:
		d.s["straight"].erase("bar")
		d.s["bar"] = 0.45 * side
		d._work_out(0.0)
		pack._told.clear()
		if side > 0.0:
			await _out(0, false, true)
			_ok("no tree near: '%s', told '%s'" % [r.world.foot.target.get("label", "nothing"), r.world.foot._note.text], _seen("bike") and r.world.foot._note.text.contains("tree"))
		await _out(14, true)
		await _wait(0.6)
		var was := r.world.bike.global_position
		await _choose("bars")
		await _shot("bars")
		var t: Dictionary = pack.tree()
		var end: Vector3 = r._x() * (r.fix as CareerFix).bar_end(side)
		_ok("the bent end's at the trunk (%.2f m from its middle, it's %.2f thick)" % [Vector2(end.x - t["at"].x, end.z - t["at"].z).length(), t["r"] * 2.0], Vector2(end.x - t["at"].x, end.z - t["at"].z).length() < 0.36)
		var fix := r.fix
		var pushes := 0
		while is_instance_valid(fix) and r.busy and pushes < 14:
			_press("up", true)
			await _wait(1.25)
			if pushes == 1:
				await _shot("bars_push")
			_press("up", false)
			await _wait(0.5)
			pushes += 1
		await _whole(was)
		_ok("straight after %d pushes, not cracked, aluminum's had its one go" % pushes, d.s["bar"] == 0.0 and not d.s["crack"].has("bar") and d.s["straight"].get("bar", 0) == 1)
	d.s["bar"] = 0.4
	_ok("bent again: not a second time", pack.problems().is_empty())


func _buy() -> void:
	var w := r.world
	var x := w.shop.global_transform
	w.bike.global_transform = x * Transform3D(Basis(), Vector3(0.9, 0.45, -3.6))
	Career.instance.money = 40
	w.foot.start(Transform3D(x.basis, x * Vector3(-4.02, 0.05, -1.1)))
	w.foot.walker.place(Transform3D(Basis.looking_at(x.basis * Vector3(0, 0, 1)), x * Vector3(-4.02, 0.05, -1.0)))
	await _wait(1.0)
	_ok("the prompt says '%s'" % w.foot.target.get("label", "nothing"), _seen("pack"))
	await _shot("counter")
	await _tap("act")
	await _wait(0.4)
	_ok("it's open", pack.is_open)
	await _shot("pack")
	await _enter()                                # a tube
	await _wait(0.4)
	_ok("a tube: %s, $%d" % [Career.flag("pack", {}), Career.instance.money], pack.has("tube") == 1 and Career.instance.money == 31)
	await _shot("bought")
	_ok("the pump", pack.buy(1) and Career.instance.money == 9)
	_ok("no second pump", not pack.buy(1) and pack.has("pump") == 1)
	_ok("another tube", pack.buy(0) and Career.instance.money == 0)
	_ok("no money, no link", not pack.buy(2) and pack.has("link") == 0)
	await _shot("full")
	pack.close()
	await _wait(0.3)
	_ok("shut again, you can walk", not w.foot.locked and not pack.is_open)
	await _shot("note")
	w.foot.walker.first_person = true
	w.foot.walker.place(Transform3D(Basis.looking_at(x.basis * Vector3(-0.35, -0.55, 1)), x * Vector3(-3.7, 0.05, -0.75)))
	w.foot.walker.pitch = -0.55
	await _wait(0.6)
	await _shot("box")
	w.foot.walker.first_person = false
	_ok("it's in the save", str(FileAccess.get_file_as_string("user://career.cfg")).contains("\"pump\": 1"))
	w.bike.damage.puncture(false)
	await _wait(0.5)
	_ok("in the shop it's the stand's job", not pack._can_fix())
	w.foot.walker.place(Transform3D(Basis.looking_at(x.basis * Vector3(0, 0, 1)), x * Vector3(-2.75, 0.05, -1.0)))
	await _wait(0.5)
	_ok("the parts binder still has its own prompt: '%s'" % w.foot.target.get("label", "nothing"), _seen("parts"))


func _shut() -> void:
	var w := r.world
	Career.set_flag("board_lol", "up")
	pack.put("tube", 1)
	pack.put("pump", 1)
	w.bike.damage.puncture(false)
	await _out()
	_ok("the story's flat is Evan's: '%s'" % w.foot.target.get("label", "nothing"), _seen("bike") and not pack._can_fix() and not pack._can_shop())
	_ok("no box on the counter, and nobody tells you about it", not pack._box_n.visible and not w.foot._note.text.contains("pack"))
	Career.set_flag("board_lol", "wiped")
	await _wait(0.6)
	_ok("after it, it's there", pack._box_n.visible and pack._can_fix())
	var d := w.bike.damage
	w.bike.damage = null
	await _wait(0.5)
	_ok("chapter 1 (nothing breaks): none of it", not pack._box_n.visible and not pack._can_fix() and not pack._can_shop() and pack.problems().is_empty())
	w.bike.damage = d


## How far the nearest trunk is, all along the old way.
func _trees() -> void:
	var b := r.world.bike
	var line := ""
	b.freeze = true
	var near := 0
	for p: Array in CareerMap.OLD_WAY:
		b.global_position = Vector3(p[0], r.world.main.terrain.get_height(p[0], p[1]) + 0.45, p[1])
		var d: float = pack.tree().get("d", 99.0)
		near += 1 if d < 9.0 else 0
		line += "%.1f " % d
	_log("trees " + line)
	_ok("a trunk in reach at %d of %d places along it" % [near, CareerMap.OLD_WAY.size()], near > 3)


## Pictures of a flat, step by step, without doing it.
func _look_at_flat() -> void:
	r.world.bike.damage.puncture(false)
	pack.put("tube", 1)
	pack.put("pump", 1)
	await _out()
	pack.pick(pack.problems()[0])
	await _until(func() -> bool: return r.busy and r.step() != "" and r._busy_t <= 0.0, 4.0)
	r.s["thorn"] = true
	r.s["at"] = 2.2
	await _wait(0.9)
	await _shot("axle")
	r._hold = 0.99
	await _do(_is("bead"), 4.0)
	await _until(func() -> bool: return r._busy_t <= 0.0, 3.0)
	for st: String in ["bead", "tube", "feel", "in", "on", "air"]:
		r._go(st)
		r._show_step()
		r._a = 2.2 if st == "feel" else 0.8
		_press({"tube": "down", "air": "down"}.get(st, "right"), true)
		await _wait(0.55)
		await _shot(st)
		_hands_off()
	r.leave()
	await _wait(1.0)
