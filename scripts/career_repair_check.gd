class_name CareerRepairCheck
extends Node
## Tests the repair stand (career_repair.gd) and the shop's chapter 2 bits, by pressing real keys and
## pad buttons:
##   -- --career --career-check <dir> --beat 7 --repair-check <dir> [--part flat|yours|hanger|true|own|shop]
## flat: a customer's, on keys: the new tube goes in with the shard still in the tire (it goes flat),
## then it's found and taken out. yours: the same on your own bike, on a pad, walking away halfway.
## again: no looking, then only pressing: no third tube goes in; a hand held one way finds it and stays on it.
## bought: yours, left with its wheel off, and a tire bought from the binder: that's the job done.
## hanger: on a pad, forced (it snaps, a new one goes on), then another one eased back. true: a wheel.
## own: everything there is to do on your own bike, off the list at the stand. own2: only the pads and bars of it.
## own3: hanger, chain (snapped, then worn), spokes, bleed; --job one of them, --bike 0..3 on that bike.
## work: somebody else's bike for money, every kind of job there is; --job one or more (a,b), --bike 0..3 whose, --wheel r or f.
## open: the shop's open and Evan's in it at every hour of chapter 2, and the list says what it should.
## mouse: flat, with the hand moved by the mouse.

var r: CareerRepair
var dir := ""
var bad := 0
var _n := 0
var _t0 := 0
var _pad := false
var _down := {}


func _log(t: String) -> void:
	print("REPAIR %5.1f  %s" % [(Time.get_ticks_msec() - _t0) / 1000.0, t])


func _ok(what: String, good: bool) -> void:
	_log(("ok   " if good else "BAD  ") + what)
	bad += 0 if good else 1


func _ready() -> void:
	_t0 = Time.get_ticks_msec()
	get_window().set_flag(Window.FLAG_NO_FOCUS, true)      # (somebody may be playing beside it)
	var a := OS.get_cmdline_user_args()
	dir = a[a.find("--repair-check") + 1]
	DirAccess.make_dir_recursive_absolute(dir)
	_go.call_deferred(a[a.find("--part") + 1] if a.has("--part") else "flat")


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _shot(what: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	_n += 1
	get_viewport().get_texture().get_image().save_png(dir.path_join("%02d_%s.png" % [_n, what]))


func _go(part: String) -> void:
	var w := r.world
	await _wait(1.5)
	while w.opening():
		await _wait(0.2)
	Career.set_flag("evan_at", "counter")
	Career.set_flag("evening", false)
	await _wait(0.3)
	var x := r.shop.global_transform
	w.foot.start(Transform3D(x.basis, x * Vector3(0.6, 0.05, -1.4)))
	await _wait(0.4)
	Engine.time_scale = 1.6
	match part:
		"flat": await _flat(false)
		"yours": await _flat(true)
		"again": await _again()
		"bought": await _bought()
		"hanger": await _hanger()
		"mouse":
			_mouse = true
			await _flat(false)
		"true": await _true()
		"shop": await _shop()
		"own", "own2": await _own()
		"own3": await _own3()
		"work": await _work()
		"open": await _open()
	for k in _down.keys():
		_press(k, false)
	print("REPAIR CHECK %s: %s" % [part, "ALL OK" if bad == 0 else "%d BAD" % bad])
	await _wait(0.3)
	OS.kill(OS.get_process_id())


## "act", "left", "right", "away"; on keys or the pad.
func _press(what: String, on: bool) -> void:
	if bool(_down.get(what, false)) == on:
		return
	_down[what] = on
	if _pad:
		if what in ["left", "right"]:
			_stick((1.0 if what == "right" else -1.0) if on else 0.0)
			return
		if what in ["up", "down"]:
			_stick((1.0 if what == "down" else -1.0) if on else 0.0, JOY_AXIS_LEFT_Y)
			return
		var b := InputEventJoypadButton.new()
		b.button_index = {"act": JOY_BUTTON_X, "away": JOY_BUTTON_B}[what]
		b.pressed = on
		Input.parse_input_event(b)
		return
	var e := InputEventKey.new()
	e.physical_keycode = {"act": KEY_E, "left": KEY_A, "right": KEY_D, "up": KEY_W, "down": KEY_S, "away": KEY_F}[what]
	e.keycode = e.physical_keycode
	e.pressed = on
	Input.parse_input_event(e)


func _stick(v: float, axis := JOY_AXIS_LEFT_X) -> void:
	var m := InputEventJoypadMotion.new()
	m.axis = axis
	m.axis_value = v
	Input.parse_input_event(m)


func _tap(what: String) -> void:
	_press(what, true)
	await _wait(0.12)
	_press(what, false)
	await _wait(0.12)


## Until fn() or secs have gone; false: it never happened.
func _until(fn: Callable, secs: float) -> bool:
	var t := 0.0
	while not fn.call():
		await get_tree().process_frame
		t += get_process_delta_time()
		if t > secs:
			_ok("waiting at step '%s'" % r.step(), false)
			return false
	return true


func _is(step: String) -> Callable:
	return func() -> bool: return r.step() == step


## The hands, doing whatever the step wants of them (CareerRepair.wants), for this frame. `way`: which way round.
var _doing_t := 0.0
var _mouse := false

func _hands_on(way := "right") -> void:
	var was := _doing_t
	_doing_t += get_process_delta_time()
	if int(was * 0.7) != int(_doing_t * 0.7):      # (the window losing the keyboard lets go of everything)
		_hands_off()
	var w := r.wants()
	var how: String = w[0][0] if not w.is_empty() else ""
	if r.step() == "feel" and not bool(r.s["thorn"]):
		how = "act"
	var first := fmod(_doing_t, 0.96) < 0.48
	var want := {"act": how == "act" and first, "right": how == "round" and way == "right" or how == "swing" and first,
		"left": how == "round" and way == "left" or how == "swing" and not first,
		"down": how == "pull" or how == "pump" and first, "up": how == "push" or how == "pump" and not first}
	if _mouse:                                     # (as if it moved: 900 px a second)
		var px := 900.0 * get_process_delta_time()
		r._drag += px * (float(want["right"]) - float(want["left"])) + px * 0.1
		r._drag_y += px * (float(want["down"]) - float(want["up"]))
		want = {"act": want["act"]}
	for on in [false, true]:                       # (let go of one way before the other: it's one stick)
		for k: String in want:
			if want[k] == on:
				_press(k, on)


func _hands_off() -> void:
	for k in ["act", "left", "right", "up", "down"]:
		_press(k, false)


func _do(fn: Callable, secs: float, way := "right") -> void:
	var t := 0.0
	_doing_t = 0.0
	while not fn.call():
		_hands_on(way)
		await get_tree().process_frame
		t += get_process_delta_time()
		if t > secs:
			_ok("doing it at step '%s' %s" % [r.step(), r.fix.step if r.fix else ""], false)
			break
	_hands_off()


## Do it until the next step.
func _hold_to(next: String, secs: float, way := "right", picture := "") -> void:
	if picture != "":
		get_tree().create_timer(1.0).timeout.connect(_shot.bind(picture))
	if next == "in":                              # (a new tube, whatever's still in there)
		await _tap("act")
	await _do(_is(next), secs, way if way != "" else "right")
	await _wait(0.7)


## Walk up to what there is to do there, by the prompt, and press it.
func _begin() -> void:
	var f := r.world.foot
	for t in f.things:
		if t["use"] == "stand":
			var at: Vector3 = t["at"]
			var from := at + r.shop.global_basis * Vector3(0.9, 0, -1.0)
			f.walker.place(Transform3D(Basis.looking_at(Vector3(at.x - from.x, 0, at.z - from.z)), Vector3(from.x, r.shop.global_position.y + 0.05, from.z)))
	await _wait(0.3)
	_ok("the prompt says '%s'" % f.target.get("label", "nothing"), str(f.target.get("use", "")) == "stand")
	await _shot("prompt")
	await _tap("act")
	await _until(func() -> bool: return r.busy and r.step() != "" and r._busy_t <= 0.0, 4.0)
	await _wait(0.9)


func _flat(yours: bool) -> void:
	var done := []
	r.done.connect(func(j: String, u: int) -> void: done.append([j, u]))
	var b := r.world.bike
	_pad = yours
	if yours:
		Pad.using_pad = true
		if b.damage:
			b.damage.puncture(false)
		b.global_transform = r.shop.global_transform * Transform3D(Basis(), Vector3(0.9, 0.45, -3.6))
		r.world.foot._yaw = CareerFoot._yaw_of(-b.global_basis.z)
		r.world.foot._stand(CareerFoot.LEAN)
	r.offer({"job": "flat", "bike": -1 if yours else 2, "at": 2.2})
	await _wait(0.4)
	await _begin()
	await _shot("axle")
	await _hold_to("bead", 6.0)
	await _until(func() -> bool: return r._busy_t <= 0.0, 3.0)
	await _shot("wheel_on_bench")
	await _hold_to("tube", 16.0, "right", "bead")
	await _shot("open")
	get_tree().create_timer(0.5).timeout.connect(_shot.bind("tube"))
	await _do(_is("feel"), 5.0)
	await _wait(0.6)
	if not yours:                       # no looking: straight in with a new tube
		await _hold_to("in", 4.0)
		await _hold_to("on", 4.0, "", "tuck")
		await _hold_to("air", 20.0, "right", "tyre_on")
		await _do(func() -> bool: return r._hiss, 14.0)
		_ok("the shard let the new tube down at %.0f psi" % r._psi, r._hiss)
		await _shot("hiss")
		await _until(_is("bead"), 8.0)
		await _wait(0.4)
		await _hold_to("tube", 16.0, "left")
		await _hold_to("feel", 4.0)
	else:                               # walk away and come back
		await _tap("away")
		await _wait(0.5)
		_ok("stepped away", not r.busy and not r.world.foot.locked)
		_ok("can't ride it with a wheel off", str(r.world.foot.target.get("use", "")) != "bike")
		await _shot("away")
		await _begin()
		_ok("back at the same step (%s)" % r.step(), r.step() == "feel")
	_press("right", true)
	await _wait(0.5)
	await _shot("feel")
	await _until(func() -> bool: return r._found, 12.0)
	_press("right", false)
	await _wait(0.5)
	await _shot("found")
	await _do(func() -> bool: return not bool(r.s["thorn"]), 3.0)
	_ok("it's out", not bool(r.s["thorn"]) and r.step() == "feel")
	await _wait(0.3)
	await _hold_to("in", 4.0)
	await _hold_to("on", 4.0)
	await _hold_to("air", 20.0, "left")
	get_tree().create_timer(3.0).timeout.connect(_shot.bind("pump"))
	await _do(_is("back"), 18.0)
	await _until(func() -> bool: return r._busy_t <= 0.0, 3.0)
	await _wait(0.8)
	await _shot("back_on")
	await _do(func() -> bool: return not done.is_empty(), 8.0)
	await _wait(0.7)
	await _shot("done")
	_ok("done: %s" % [done], done.size() == 1 and done[0] == ["flat", 1 if yours else 2])
	_after()
	if yours:
		_ok("the tire holds air", b.damage == null or str((Career.flag("bike", {}) as Dictionary).get("tire_r", "ok")) == "ok")
		_ok("both wheels on it", b._rear_spin.visible)


func _my_bike_in() -> void:
	var b := r.world.bike
	if b.damage:
		b.damage.puncture(false)
	b.global_transform = r.shop.global_transform * Transform3D(Basis(), Vector3(0.9, 0.45, -3.6))
	r.world.foot._yaw = CareerFoot._yaw_of(-b.global_basis.z)
	r.world.foot._stand(CareerFoot.LEAN)
	r.offer({"job": "flat", "bike": -1, "at": 2.2})
	await _wait(0.4)
	await _begin()
	await _hold_to("bead", 6.0)
	await _until(func() -> bool: return r._busy_t <= 0.0, 3.0)


func _again() -> void:
	var done := []
	r.done.connect(func(j: String, u: int) -> void: done.append([j, u]))
	await _my_bike_in()
	await _hold_to("tube", 16.0, "right")
	await _hold_to("feel", 4.0)
	await _hold_to("in", 4.0)
	await _hold_to("on", 4.0)
	await _hold_to("air", 20.0, "right")
	await _do(_is("bead"), 20.0)
	await _shot("flat_again")
	await _wait(0.4)
	await _hold_to("tube", 16.0, "left")
	await _hold_to("feel", 4.0)
	await _shot("feel_again")
	_press("act", true)                         # what somebody who's stuck does
	await _wait(4.0)
	_press("act", false)
	_ok("no third tube goes in on top of it (%s)" % r.step(), r.step() == "feel" and bool(r.s["thorn"]))
	await _wait(0.2)
	_press("right", true)                       # and keeps holding it well past where it is
	await _wait(9.0)
	_ok("your hand's still on it", r._found and absf(wrapf(r._a - float(r.s["at"]), -PI, PI)) < 0.13)
	_press("right", false)
	await _shot("on_it")
	await _do(func() -> bool: return not bool(r.s["thorn"]), 3.0)
	await _wait(0.4)
	await _hold_to("in", 4.0)
	await _hold_to("on", 4.0)
	await _hold_to("air", 20.0, "left")
	await _do(_is("back"), 18.0)
	await _until(func() -> bool: return r._busy_t <= 0.0, 3.0)
	await _wait(0.8)
	await _do(func() -> bool: return not done.is_empty(), 8.0)
	await _wait(0.7)
	_ok("done, one tube over: %s" % [done], done == [["flat", 2]])
	_after()


func _bought() -> void:
	var done := []
	r.done.connect(func(j: String, u: int) -> void: done.append([j, u]))
	var b := r.world.bike
	_ok("there's damage on it (needs --damage)", b.damage != null)
	await _my_bike_in()
	await _tap("away")
	await _wait(1.5)
	_ok("stepped away and it's still to do", not r.busy and done.is_empty())
	var shop: Node3D = r.world.parts
	shop.open()
	shop.pick("tire_r")
	await _wait(0.4)
	Career.instance.money = maxi(Career.instance.money, 120)
	_ok("bought a tire", shop.buy(CareerParts.part("tire_r", "dhf:trail")))
	await _wait(1.2)
	_ok("it says it's on your bike", (shop._card as Control).is_visible_in_tree())
	await _shot("card")
	_ok("nothing moves while the binder's open", done.is_empty())
	shop.close()
	await _wait(0.3)
	_ok("and again once it's shut: %s" % r.world.foot._note.text, r.world.foot._note.text.contains("DHF"))
	await _until(func() -> bool: return not done.is_empty(), 6.0)
	await _wait(0.5)
	await _shot("bought")
	await _wait(1.5)
	_ok("done once, no tube over: %s" % [done], done == [["flat", 1]])
	_ok("the new tire's on and holding air", str(b.damage.s["tire_r"]) == "ok" and str(b.damage.s["fit"].get("tire_r", "")) == "dhf:trail")
	_ok("both wheels on it", b._rear_spin.visible)
	_after()


func _after() -> void:
	var f := r.world.foot
	_ok("your hands and feet are yours again", not r.busy and not f.locked and not f.hands_taken and not f.bike_held and f.active)
	_ok("nothing left on the stand", (Career.flag("repair", {}) as Dictionary).is_empty() and r.shop._wheel.visible and not r._wheel.visible)


func _hanger() -> void:
	var done := []
	r.done.connect(func(j: String, u: int) -> void: done.append([j, u]))
	_pad = true
	Pad.using_pad = true
	r.offer({"job": "hanger", "bike": 0})
	await _wait(0.4)
	await _begin()
	await _shot("bent")
	_press("right", true)                       # leaning on it
	await _wait(1.2)
	await _shot("forced")
	await _until(func() -> bool: return bool(r.s.get("snapped", false)), 8.0)
	_press("right", false)
	_ok("forced, it snapped", bool(r.s.get("snapped", false)))
	await _wait(0.5)
	await _shot("snapped")
	await _do(func() -> bool: return done.size() == 1, 8.0)
	await _wait(0.6)
	_ok("another off the shelf: %s" % [done], done == [["hanger", 1]])
	_after()
	r.offer({"job": "hanger", "bike": 0})
	await _wait(0.3)
	await _begin()
	var t := 0.0
	while done.size() < 2 and t < 25.0:         # a bit at a time
		var bend := float(r.s.get("bend", 0.0))
		_stick(0.0 if absf(bend) < 0.045 else (0.76 if bend > 0.0 else -0.76))
		await get_tree().process_frame
		t += get_process_delta_time()
	_stick(0.0)
	await _wait(0.5)
	await _shot("straight")
	_ok("eased back in %.1f s: %s" % [t, done], done.size() == 2 and done[1] == ["hanger", 0])
	_after()


func _true() -> void:
	var done := []
	r.done.connect(func(j: String, u: int) -> void: done.append([j, u]))
	r.offer({"job": "true", "bike": 0})
	await _wait(0.4)
	await _begin()
	_log("out by %.1f mm" % (r._wheel.worst() * 1000.0))
	await _true_it()
	await _until(func() -> bool: return not done.is_empty(), 10.0)
	await _wait(0.6)
	await _shot("done")
	_ok("done: %s" % [done], done == [["true", 0]])
	_after()


## The way somebody does it who isn't looking hard: a push, let go, and up and down on the key wherever it stops.
func _true_it() -> void:
	var t0 := Time.get_ticks_msec()
	var pushes := 0
	var secs := 0.0
	_press("right", true)
	await _wait(1.0)
	await _shot("spinning")
	_press("right", false)
	var t := 0.0
	while not r.rubs().is_empty() and t < 60.0:   # let it roll to a stop, and work the key: that's all there is to it
		await _wait(1.0)
		pushes += 1
		if pushes == 2:
			await _shot("key")
		for k in 3:
			_press("down", true)
			await _wait(0.42)
			_press("down", false)
			_press("up", true)
			await _wait(0.42)
			_press("up", false)
		t += 3.5
	secs = (Time.get_ticks_msec() - t0) / 1000.0 * Engine.time_scale
	_ok("true to %.1f mm after %d goes at it, %.0f s" % [r._wheel.worst() * 1000.0, pushes, secs], r.rubs().is_empty() and pushes <= 8)
	await _shot("round")


## Your own bike with everything wrong with it, one thing after another off the list at the stand.
func _own() -> void:
	var b := r.world.bike
	var d := b.damage
	var w := r.world
	for sl: String in ["r", "f"]:
		d.s["tire_" + sl] = "ok"
		d.s["rim_" + sl] = 0.0
	b.global_transform = r.shop.global_transform * Transform3D(Basis(), Vector3(0.9, 0.45, -3.6))
	w.foot._yaw = CareerFoot._yaw_of(-b.global_basis.z)
	w.foot._stand(CareerFoot.LEAN)
	Career.instance.money = 100
	await _wait(0.6)
	_ok("nothing wrong: nothing offered", CareerBench.problems(d).is_empty())
	d.puncture(true)
	d.s["rim_r"] = 0.45
	d.s["rim_f"] = 0.95
	d.s["brake_r"] = 0.9
	d.s["bar"] = -0.6
	d._work_out(0.0)
	var x := r.shop.global_transform
	w.foot.walker.place(Transform3D(x.basis, x * Vector3(0.6, 0.05, -1.4)))
	await _wait(0.6)
	_log("prompt: %s" % w.foot.target.get("label", "nothing"))
	_ok("the prompt's there", w.foot.target.get("use", "") == "bench")
	await _tap("act")
	await _wait(0.4)
	await _shot("list")
	_ok("the list: %s" % [r.bench._list.map(func(p: Dictionary) -> String: return "%s: %s $%d%s" % [p["name"], p["what"], p["cost"], " (no)" if p.has("no") else ""])], r.bench.is_open and r.bench._list.size() == 4)
	_ok("folded: not by hand", r.bench._list.any(func(p: Dictionary) -> bool: return p["job"] == "true" and p["wheel"] == "f" and p.has("no")))
	d.s["rim_f"] = 0.0                            # (a new one, say)
	r.bench.close()
	if OS.get_cmdline_user_args().has("own2"):
		d.s["tire_f"] = "ok"
		Career.instance.money = 91
		await _pads_and_bars(d)
		return
	# half a truing, and away
	await _pick("true", "r")
	await _hold_to("true", 6.0)
	await _until(func() -> bool: return r._busy_t <= 0.0, 3.0)
	await _do(func() -> bool: return r.rubs().size() < 2, 20.0)
	await _tap("away")
	await _wait(1.0)
	_ok("half done stays half done: %.2f" % d.s["rim_r"], d.s["rim_r"] < 0.45)
	_ok("stepped away: out by %.2f (was 0.45), wheels on %s, the bike's yours %s" % [d.s["rim_r"], b._rear_spin.visible, not w.foot.bike_held], d.s["rim_r"] <= 0.45 and b._rear_spin.visible and not w.foot.bike_held and r.s.is_empty() and (Career.flag("repair", {}) as Dictionary).is_empty())
	await _pick("true", "r")
	await _hold_to("true", 6.0)
	await _until(func() -> bool: return r._busy_t <= 0.0, 3.0)
	await _true_it()
	await _until(_is("back"), 8.0)
	await _through("true", func() -> bool: return d.s["rim_r"] == 0.0)
	# the front tire
	await _pick("flat", "f")
	r.s["thorn"] = false
	await _wait(0.8)
	await _shot("front_axle")
	await _hold_to("bead", 6.0)
	await _until(func() -> bool: return r._busy_t <= 0.0, 3.0)
	await _shot("front_off")
	await _hold_to("tube", 16.0, "right")
	await _hold_to("feel", 5.0)
	await _hold_to("in", 5.0)
	await _hold_to("on", 5.0)
	await _hold_to("air", 40.0, "right")
	await _until(func() -> bool: return r._busy_t <= 0.0, 3.0)
	await _hold_to("back", 30.0)
	await _until(func() -> bool: return r._busy_t <= 0.0, 3.0)
	await _through("flat", func() -> bool: return d.s["tire_f"] == "ok")
	_ok("a tube's $9: %d" % Career.instance.money, Career.instance.money == 91)
	await _pads_and_bars(d)


func _pads_and_bars(d: BikeDamage) -> void:
	var alone := OS.get_cmdline_user_args().has("own2")
	await _pick("pads", "r")
	await _wait(1.0)
	var fix := r.fix
	for st: String in ["pin", "out", "in", "pin_in", "lever"]:
		await _shot("pads_" + st)
		get_tree().create_timer(0.9 if st != "lever" else 0.45).timeout.connect(_shot.bind("pads_%s_half" % st))
		await _do(func() -> bool: return r.fix == null or r.fix.step != st or not r.busy, 12.0)
		await _wait(0.6)
	await _wait(1.5)
	_ok("pads: %.2f worn, $%d, nothing left in the stand" % [d.s["brake_r"], Career.instance.money], d.s["brake_r"] == 0.0 and Career.instance.money < 91 and not r.busy and r.s.is_empty())
	# the bars: lean, let go before it complains
	await _pick("bars", "")
	await _wait(1.0)
	await _shot("bars")
	fix = r.fix
	var leans := 0
	while is_instance_valid(fix) and r.busy and leans < 14:
		_press("down", true)
		await _wait(1.25)
		if leans == 1:
			await _shot("bars_lean")
		_press("down", false)
		await _wait(0.5)
		leans += 1
	await _wait(1.5)
	_ok("bars: %.2f after %d leans, cracked %s, aluminum's had its one go %s" % [d.s["bar"], leans, d.s["crack"].has("bar"), d.s["straight"]], d.s["bar"] == 0.0 and not d.s["crack"].has("bar") and d.s["straight"].get("bar", 0) == 1)
	await _shot("after")
	_ok("nothing left to do", alone or CareerBench.problems(d).is_empty())
	d.s["rim_r"] = 0.0
	d.s["bar"] = 0.4
	_ok("bent again: it says it needs a new one", CareerBench.problems(d)[0].has("no"))
	d.straighten("bar")
	_after()


## The hanger, the chain, the spokes and a brake with air in it.
func _own3() -> void:
	var a := OS.get_cmdline_user_args()
	var only := a[a.find("--job") + 1] if a.has("--job") else ""
	var b := r.world.bike
	if a.has("--bike"):
		b.set_model(int(a[a.find("--bike") + 1]))
		await _wait(0.5)
	var d := b.damage
	for sl: String in ["r", "f"]:
		d.s["tire_" + sl] = "ok"
		for k: String in ["rim_", "brake_", "air_", "spoke_"]:
			d.s[k + sl] = 0.0
	d.s["bar"] = 0.0
	d.s["hanger"] = 0.0
	(d.s["tired"] as Dictionary).erase("chain")
	(d.s["broke"] as Dictionary).clear()
	b.global_transform = r.shop.global_transform * Transform3D(Basis(), Vector3(0.9, 0.45, -3.6))
	r.world.foot._yaw = CareerFoot._yaw_of(-b.global_basis.z)
	r.world.foot._stand(CareerFoot.LEAN)
	Career.instance.money = 100
	await _wait(0.6)
	_ok("nothing wrong: nothing offered", CareerBench.problems(d).is_empty())
	if only in ["", "hanger"] and not d.on("mech").is_empty():
		d.s["hanger"] = 0.6
		await _pick("hanger", "")
		await _wait(0.9)
		await _shot("hanger_bent")
		var t := 0.0
		while r.busy and r.fix and r.fix.step == "ease" and t < 25.0:         # a bit at a time
			var bent: float = r.fix._b
			_press("right", bent > 0.0 and r.fix._strain < 0.4)
			if t < 1.5 and t + get_process_delta_time() >= 1.5:
				_shot("hanger_pull")
			t += get_process_delta_time()
			if r.fix._strain >= 0.4 or absf(bent) < 0.045:
				_press("right", false)
				await _wait(0.4)
				t += 0.4
			await get_tree().process_frame
		_press("right", false)
		await _wait(1.5)
		_ok("hanger: eased straight in %.1f s for nothing ($%d)" % [t, Career.instance.money], d.s["hanger"] == 0.0 and Career.instance.money == 100 and not r.busy)
		d.s["hanger"] = 0.4                       # forced
		await _pick("hanger", "")
		_press("right", true)
		await _until(func() -> bool: return r.fix != null and r.fix.step == "bolt", 12.0)
		_press("right", false)
		await _shot("hanger_snapped")
		await _tap("away")
		await _wait(1.5)
		_ok("snapped and left: it's snapped (%.1f), the chain doesn't drive" % d.s["hanger"], d.s["hanger"] == 1.0 and not r.busy and Career.instance.money == 100)
		await _pick("hanger", "")
		await _wait(0.6)
		await _do(func() -> bool: return not r.busy, 10.0)
		await _wait(0.6)
		_ok("a new one bolted on: $%d" % Career.instance.money, d.s["hanger"] == 0.0 and Career.instance.money == 85)
		Career.instance.money = 100
	if only in ["", "chain"]:
		d.s["broke"]["chain"] = true
		d.s["tired"]["chain"] = 0.98
		_ok("two ways to mend it: %s" % [CareerBench.problems(d).map(func(p: Dictionary) -> String: return "%s $%d" % [p["name"], p["cost"]])], CareerBench.problems(d).size() == 2)
		await _steps("chain", "", ["pin", "join", "lock"])
		_ok("chain: back in one piece, still worn (%.2f), $%d" % [d._of("tired", "chain"), Career.instance.money], not d.is_broke("chain") and d._of("tired", "chain") == 0.90 and Career.instance.money == 96)
		await _steps("chain", "new", ["pin", "off", "on", "join", "lock"])
		_ok("a new chain: %.2f worn, $%d" % [d._of("tired", "chain"), Career.instance.money], d._of("tired", "chain") < 0.01 and Career.instance.money < 96)
		Career.instance.money = 100
	if only in ["", "spokes"]:
		d.break_spoke(false)
		d.break_spoke(false)
		d.break_spoke(false)
		_ok("two at most: %s" % d.s["spoke_r"], int(d.s["spoke_r"]) == 2)
		await _steps("spokes", "r", ["old", "new", "key", "old", "new", "key"])
		_ok("spokes: %s left out, $%d" % [d.s["spoke_r"], Career.instance.money], int(d.s["spoke_r"]) == 0 and Career.instance.money == 92)
		d.break_spoke(true)
		await _steps("spokes", "f", ["old", "new", "key"])
		_ok("the front one: %s, $%d" % [d.s["spoke_f"], Career.instance.money], int(d.s["spoke_f"]) == 0 and Career.instance.money == 88)
		Career.instance.money = 100
	if only in ["", "bleed"]:
		d.let_air(false, 0.8)
		d._work_out(0.0)
		var soft: float = d.brake[0]
		await _steps("bleed", "r", ["cup", "pump", "off"])
		d._work_out(0.0)
		_ok("bleed: the back brake holds %.2f (was %.2f), $%d" % [d.brake[0], soft, Career.instance.money], d.s["air_r"] == 0.0 and d.brake[0] > soft * 1.5 and Career.instance.money == 94)
		d.let_air(true, 0.4)
		await _steps("bleed", "f", ["cup", "pump"])
		await _tap("away")
		await _wait(1.5)
		_ok("the front one, left at the end: %.2f of the air in it" % d.s["air_f"], float(d.s["air_f"]) < 0.1 and not r.busy and Career.instance.money == 94)
		d.s["air_f"] = 0.0
	await _wait(0.4)
	_ok("nothing left to do", CareerBench.problems(d).is_empty())
	await _shot("after")
	_after()


## One off the list, step by step, a picture at the start and halfway through each.
func _steps(job: String, wheel: String, steps: Array) -> void:
	await _pick(job, wheel)
	await _wait(0.9)
	var fix := r.fix
	if fix == null:
		_ok("%s starts" % job, false)
		return
	var t0 := Time.get_ticks_msec()
	for i in steps.size():
		var st: String = steps[i]
		if not is_instance_valid(fix) or fix.step != st:
			_ok("%s: at '%s', wanted '%s'" % [job, fix.step if is_instance_valid(fix) else "over", st], false)
			return
		var n := "%s%s_%d%s" % [job, wheel, i, st]
		await _shot(n)
		get_tree().create_timer(0.55).timeout.connect(_shot.bind(n + "_half"))
		await _do(func() -> bool: return not is_instance_valid(fix) or fix.step != st or not r.busy or r.step() == "done", 14.0)
		await _wait(0.55)
	_log("%s%s took %.1f s" % [job, wheel, (Time.get_ticks_msec() - t0) / 1000.0])
	if steps[-1] != "pump":
		await _until(func() -> bool: return not r.busy, 4.0)
		await _wait(0.6)


## Up to the stand, E, and that one off the list.
func _pick(job: String, wheel: String) -> void:
	var x := r.shop.global_transform
	r.world.foot.walker.place(Transform3D(x.basis, x * Vector3(0.6, 0.05, -1.4)))
	await _wait(0.7)
	await _tap("act")
	await _wait(0.3)
	if not r.bench.is_open:
		_ok("the list opens for %s (prompt: %s)" % [job, r.world.foot.target.get("label", "nothing")], false)
		return
	for b: Button in r.bench._ui.find_children("*", "Button", true, false):
		if b.has_meta("job") and b.get_meta("job")["job"] == job and b.get_meta("job").get("wheel", "") == wheel:
			b.grab_focus()
	var e := InputEventKey.new()
	e.keycode = KEY_ENTER
	e.physical_keycode = KEY_ENTER
	e.pressed = true
	Input.parse_input_event(e)
	await _wait(0.1)
	var u := e.duplicate()
	u.pressed = false
	Input.parse_input_event(u)
	await _until(func() -> bool: return r.busy and r._busy_t <= 0.0, 3.0)
	await _wait(0.5)


## A job for money, off the list with real keys, done by whatever the stand asks for, and paid.
func _work() -> void:
	var a := OS.get_cmdline_user_args()
	var only := a[a.find("--job") + 1] if a.has("--job") else ""
	var c := Career.instance
	var b := r.world.bike
	b.global_transform = r.shop.global_transform * Transform3D(Basis(), Vector3(-4.0, 0.45, -12.0))
	var before := JSON.stringify(b.damage.s)
	var gone := []
	Career.instance.happened.connect(func(n: String, _d: Dictionary) -> void:
		if n == "repaired":
			gone.append(n))
	for job: String in ["flat", "true", "hanger"] + CareerWork.PAY.keys():
		if only != "" and not job in only.split(","):
			continue
		for wheel: String in {"flat": ["f"], "true": ["r"], "pads": ["r", "f"], "bleed": ["f", "r"], "spokes": ["r"], "chain": ["r", "new"]}.get(job, [""]):
			var bike := int(a[a.find("--bike") + 1]) if a.has("--bike") else 2
			if a.has("--wheel") and wheel != a[a.find("--wheel") + 1]:
				continue
			if not CareerWork.can_be(job, bike):
				_log("%s: not on that bike" % job)
				continue
			var j := CareerWork.make(job, bike, wheel)
			if wheel == "f" and job in ["pads", "bleed"] and bool(Bike.MODELS[bike]["hardtail"]):
				continue
			c.flags["work"] = [j]
			c.money = 20
			var x := r.shop.global_transform
			r.world.foot.walker.place(Transform3D(x.basis, x * Vector3(0.6, 0.05, -1.4)))
			await _wait(0.7)
			_ok("%s: the prompt says '%s'" % [job, r.world.foot.target.get("label", "nothing")], str(r.world.foot.target.get("use", "")) == "bench")
			await _tap("act")
			await _wait(0.3)
			await _shot("list_" + job)
			_ok("three waiting: %s" % [CareerWork.waiting().map(func(q: Dictionary) -> String: return "%s +$%d (%s)" % [CareerWork.title(q), CareerWork.pay(q), CareerWork.whose(q)])], CareerWork.waiting().size() == 3)
			await _enter()
			await _until(func() -> bool: return r.busy and r.step() != "" and r._busy_t <= 0.0, 5.0)
			await _wait(0.6)
			var t0 := Time.get_ticks_msec()
			var seen := {}
			var t := 0.0
			while r.busy and t < 90.0:
				var at := r.step() + (r.fix.step if r.fix else "")
				if not seen.has(at) and r._busy_t <= 0.0:
					seen[at] = true
					get_tree().create_timer(0.7).timeout.connect(_shot.bind("%s%s_%s" % [job, wheel, at]))
					if at.ends_with("lever"):
						get_tree().create_timer(1.8).timeout.connect(_shot.bind("%s%s_%s_later" % [job, wheel, at]))
				if job == "hanger" and r.fix and r.fix.step == "ease":
					_hands_easy()
				elif job == "bars" and r.fix:
					_press("down", r.fix._lean < 0.74 and r.fix._strain < 0.1 and fmod(t, 1.7) < 1.2)
				elif r.step() == "true" and r.rubs().is_empty():
					_hands_off()
				elif r._busy_t <= 0.0:
					_hands_on()
				else:
					_hands_off()
				await get_tree().process_frame
				t += get_process_delta_time()
			_hands_off()
			await _wait(0.8)
			var want := CareerWork.pay(j)
			_ok("%s%s on the %s: %.0f s, $20 -> $%d" % [job, wheel, CareerWork.whose(j), (Time.get_ticks_msec() - t0) / 1000.0, c.money], not r.busy and c.money - 20 == want)
			_ok("the list's full again, nothing left in the stand", (c.flags["work"] as Array).size() == 3 and r.theirs == null and r.s.is_empty() and str(r.world.foot._note.text).contains("$%d" % want))
	# stepping away: no money, and it still waits
	var j2 := CareerWork.make("flat", 0, "r")
	c.flags["work"] = [j2]
	c.money = 20
	var x2 := r.shop.global_transform              # (after a wheel you're over at the bench)
	r.world.foot.walker.place(Transform3D(x2.basis, x2 * Vector3(0.6, 0.05, -1.4)))
	await _wait(0.6)
	await _tap("act")
	await _wait(0.3)
	await _enter()
	await _until(func() -> bool: return r.busy and r.step() != "" and r._busy_t <= 0.0, 5.0)
	await _wait(0.4)
	await _tap("away")
	await _wait(1.5)
	_ok("stepped away: still waiting, $%d" % c.money, not r.busy and c.money == 20 and c.flags["work"][0] == j2 and r.theirs == null)
	_ok("your own bike's as it was, and the story's heard nothing of it", JSON.stringify(b.damage.s) == before and gone.is_empty())
	_ok("a spoiled one's half pay", CareerWork.done(j2, true) == ceili(CareerWork.pay(j2) * 0.5))
	_after()


func _hands_easy() -> void:
	var bent: float = r.fix._b
	_press("right", bent > 0.0 and r.fix._strain < 0.4 and absf(bent) >= 0.045)


func _enter() -> void:
	for on in [true, false]:
		var e := InputEventKey.new()
		e.keycode = KEY_ENTER
		e.physical_keycode = KEY_ENTER
		e.pressed = on
		Input.parse_input_event(e)
		await _wait(0.1)


func _open() -> void:
	var w := r.world
	var c := Career.instance
	var x := r.shop.global_transform
	for at: Array in [["", 1, false, "counter"], ["", 3, false, "counter"], ["", 2, true, "counter"], ["stand", 4, false, "stand"], ["away", 6, false, ""], ["", 7, false, "counter"]]:
		c.beat = at[1]
		w.foot.walker.place(Transform3D(x.basis, x * Vector3(0.6, 0.05, -60.0)))
		c.flags["evan_at"] = at[0]
		await _wait(0.6)
		_ok("beat %d, evan_at '%s': open %s, he's at '%s'" % [at[1], at[0], r.shop.is_open(), w.people._evan_at], r.shop.is_open() and w.people._evan_at == at[3] and w.people.evan.visible == (at[3] != ""))
		w.foot.walker.place(Transform3D(x.basis, x * Vector3(0.6, 0.05, -1.4)))
		await _wait(0.6)
		_ok("you can work: %s" % w.foot.target.get("label", "nothing"), str(w.foot.target.get("use", "")) == "bench" and r.shop._lock.disabled)
		if at[0] == "stand":                      # he makes room for you at his truing stand
			c.flags["work"] = [CareerWork.make("true", 0, "r")]
			await _tap("act")
			await _wait(0.3)
			await _enter()
			await _wait(1.5)
			await _shot("aside")
			_ok("he's made room", w.people._evan_at == "counter" and r.busy)
			await _tap("away")
			await _wait(1.5)
	var b := w.bike
	b.damage.s["rim_r"] = 0.5
	b.damage.s["brake_f"] = 0.9
	b.damage.s["hanger"] = 1.0
	b.damage.s["spoke_r"] = 1
	b.damage.s["air_r"] = 0.8
	b.damage.s["bar"] = 0.5
	b.damage.puncture(true)
	c.money = 8
	b.global_transform = x * Transform3D(Basis(), Vector3(0.9, 0.45, -3.6))
	w.foot._yaw = CareerFoot._yaw_of(-b.global_basis.z)
	w.foot._stand(CareerFoot.LEAN)
	await _wait(0.4)
	r.bench.open()
	await _wait(0.3)
	await _shot("both")
	r.bench.close()
	var bc: int = CareerWork.WAITING
	_ok("all different: %s" % [c.flags["work"].map(func(q: Dictionary) -> String: return q["job"])], bc == 3 and c.flags["work"][0]["job"] != c.flags["work"][1]["job"] and c.flags["work"][1]["job"] != c.flags["work"][2]["job"])
	c.chapter = 1
	c.flags["evan_at"] = ""
	_ok("chapter 1's as it was: shut when the story has it shut", not r.shop.is_open())
	c.chapter = 2


## The axle in, and it's done.
func _through(job: String, fixed: Callable) -> void:
	await _until(func() -> bool: return r._busy_t <= 0.0, 3.0)
	await _do(func() -> bool: return not r.busy, 8.0)
	await _wait(0.8)
	var b := r.world.bike
	_ok("%s: done, and the bike's back on its wheels" % job, fixed.call() and b._rear_spin.visible and b._front_spin.visible and not r.world.foot.bike_held and r.s.is_empty())


## The board, the old bike and the drawer, at each point of the chapter.
func _shop() -> void:
	var cam := Camera3D.new()
	cam.fov = 40.0
	add_child(cam)
	var x := r.shop.global_transform
	r.world.main.hud.visible = false
	var look := func(from: Vector3, to: Vector3) -> void:
		cam.look_at_from_position(x * from, x * to)
		cam.make_current()
	r.world.foot.walker.place(Transform3D(x.basis, x * Vector3(-5.6, 0.05, -5.0)))
	look.call(Vector3(-3.3, 1.75, -0.6), CareerShop.BOARD)
	await _wait(0.3)
	await _shot("board_ch1")
	Career.set_flag("board_lol", "up")
	await _wait(0.2)
	await _shot("board_lol")
	r.shop.wipe(0.5)
	await _wait(0.1)
	await _shot("board_half")
	Career.set_flag("board_lol", "wiped")
	await _wait(0.2)
	await _shot("board_wiped")
	Career.set_flag("board_oos", true)
	Career.set_flag("pit_fund", 38)
	await _wait(0.2)
	await _shot("board_oos")
	look.call(Vector3(2.0, 1.7, -1.4), Vector3(2.3, 2.3, 2.6))
	await _wait(0.2)
	await _shot("bike")
	r.shop.turn_bike(0.5)
	await _wait(0.1)
	await _shot("bike_half")
	Career.set_flag("old_bike_turned", true)
	await _wait(0.2)
	await _shot("bike_turned")
	Career.set_flag("bar_end_drawer", true)
	r.shop.pull_drawer(1.0)
	look.call(Vector3(2.45, 1.55, 1.15), Vector3(2.25, 0.65, 1.85))
	await _wait(0.2)
	await _shot("drawer")
	_ok("pictures taken", true)
