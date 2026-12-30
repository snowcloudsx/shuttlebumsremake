extends SceneTree
## The tweak menu (F3) in the real game, worked with real key, mouse and controller events: the ride
## goes on under it, every slider changes the rider or the bike, undo, reset, what's kept, movesets,
## slow motion, and that nothing of it is left behind when it closes.
##   XDG_DATA_HOME=$(mktemp -d) godot --headless --audio-driver Dummy --fixed-fps 60 --path . -s tools/tweak_menu_check.gd
var bad := 0
var n := 0
var m: Node
var h: Hud
var b: Bike
var t: TweakMenu

func ok(what: String, good: bool, more := "") -> void:
	n += 1
	if not good:
		bad += 1
	print("  %s  %s%s" % ["ok " if good else "BAD", what, "" if good or more == "" else "  (%s)" % more])

func wait(frames: int) -> void:
	for i in frames:
		await process_frame

func mouse(at: Vector2, button := 0, down := false) -> void:
	var ev: InputEventMouse
	if button == 0:
		ev = InputEventMouseMotion.new()
	else:
		ev = InputEventMouseButton.new()
		ev.button_index = button
		ev.pressed = down
	ev.position = at
	ev.global_position = at
	root.push_input(ev, true)

func click(c: Control) -> void:
	var at := c.get_global_rect().get_center()
	mouse(at)
	mouse(at, MOUSE_BUTTON_LEFT, true)
	mouse(at, MOUSE_BUTTON_LEFT, false)
	await wait(2)

func key(k: Key) -> void:
	for down: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = k
		ev.physical_keycode = k
		ev.pressed = down
		root.push_input(ev, true)
	await wait(2)

func pad(btn: JoyButton, frames := 0) -> void:
	for down: bool in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.button_index = btn
		ev.pressed = down
		root.push_input(ev, true)
		if down:
			await wait(frames)
	await wait(2)

func row(id: String) -> Dictionary:
	for r in t._rows:
		if id in r.get("ids", []):
			return r
	return {}

func button(text: String) -> Button:
	for c in t.find_children("*", "Button", true, false):
		if (c as Button).text == text:
			return c
	return null

## Where every bone is, in the rider's space.
func bones() -> PackedVector3Array:
	var out := PackedVector3Array()
	var s: Skeleton3D = b.rider.skin.skeleton
	for i in s.get_bone_count():
		var g := s.get_bone_global_pose(i)
		out.append(g.origin)
		out.append(g.basis.x * 0.1)
		out.append(g.basis.y * 0.1)
	return out

## Hold the riding pose until the head, which turns at a neck's pace, has got there.
func hold() -> PackedVector3Array:
	b.preview_pose("ride")
	for i in 80:
		if not b.rider.skin.head_settling:
			break
		OS.delay_msec(12)
		b.preview_pose("ride")
	return bones()

func bone(id: int) -> Transform3D:
	return b.rider.skin.skeleton.get_bone_global_pose(id)

func apart(x: PackedVector3Array, y: PackedVector3Array) -> float:
	var most := 0.0
	for i in x.size():
		most = maxf(most, x[i].distance_to(y[i]))
	return most

func sound(x: PackedVector3Array) -> bool:
	for v in x:
		if not v.is_finite() or v.length() > 3.0:
			return false
	return true

## The bike's own script variables, as text.
func state() -> Dictionary:
	var out := {}
	for p in b.get_property_list():
		if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE and int(p["type"]) in [TYPE_FLOAT, TYPE_INT, TYPE_BOOL, TYPE_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_VECTOR2]:
			out[p["name"]] = var_to_str(b.get(p["name"]))
	return out

## Ride the same 5 s from the same spot: how the hips sat over the bike.
func run(from: Transform3D) -> PackedVector3Array:
	b.reset_to(from, -from.basis.z * 9.0)
	Input.action_press("throttle")
	var out := PackedVector3Array()
	for i in 300:
		await physics_frame
		out.append(b.rider.body_offset)
	Input.action_release("throttle")
	return out

func bump_rms(amount: float) -> float:
	var body := RiderBody.new()
	body.beta = true
	body.trail_motion = true
	body.bump_response = amount
	var sum := 0.0
	var dt := 1.0 / 120.0
	for i in 360:
		var phase := TAU * 3.0 * i * dt
		var frame := Transform3D(Basis.IDENTITY, Vector3.UP * 0.04 * sin(phase))
		body.step(dt, frame, Vector3.ZERO, Vector3.UP * 0.04 * TAU * 3.0 * cos(phase), Vector3.ZERO, Vector3.FORWARD, false)
		if i >= 120:
			sum += body.pos.y * body.pos.y
	return sqrt(sum / 240.0)


func _initialize() -> void:
	var stiff := bump_rms(0.0)
	var stock := bump_rms(1.0)
	var soft := bump_rms(Movesets.BODY["soak"][1])
	print("Bump RMS in mm ", Vector3(stiff, stock, soft) * 1000.0)
	ok("Rider spring isolates repeated bumps at high soak", stiff > stock and stock > soft and soft < stiff * 0.6)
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

	print("opening it")
	await key(KEY_F3)
	ok("not on the home screen", h.tweaks == null)
	h._main.ride_pressed.emit()
	await wait(20)
	await key(KEY_F3)
	t = h.tweaks
	ok("F3 opens it on the ride", t != null and t._root.visible)
	if t == null:
		print("BAD: nothing to test")
		quit(1)
		return
	ok("the game isn't paused and no menu's open", not paused and not h.is_menu_open())
	ok("nothing in it can take the keyboard", t.find_children("*", "Control", true, false).all(func(c: Control) -> bool:
		return c.focus_mode == Control.FOCUS_NONE or not c.is_visible_in_tree()))
	Input.action_press("throttle")
	await wait(90)
	ok("you ride with it open", b.fwd_speed > 1.5, "%.1f m/s" % b.fwd_speed)
	var r := row("body:hips_up")
	var s: HSlider = r.slider
	var box := s.get_global_rect()
	mouse(box.get_center())
	mouse(box.get_center(), MOUSE_BUTTON_LEFT, true)
	for i in 6:
		mouse(box.get_center() + Vector2(6.0 * i, 0))
		await wait(1)
	ok("the throttle stays on while you drag", Input.is_action_pressed("throttle") and b.fwd_speed > 1.5)
	mouse(box.get_center() + Vector2(30, 0), MOUSE_BUTTON_LEFT, false)
	Input.action_release("throttle")
	await wait(2)
	ok("a drag moves the hips slider", Movesets.body_value("hips_up") > 0.01, str(Movesets.body_value("hips_up")))
	ok("the panel fits the window", Rect2(Vector2.ZERO, Vector2(root.size)).encloses(t._root.get_global_rect()), str(t._root.get_global_rect()))
	var v0 := Movesets.body_value("hips_up")
	await click(button("Undo"))
	ok("one drag is one undo", is_zero_approx(Movesets.body_value("hips_up")) and t._undo.is_empty(), "%s from %s" % [Movesets.body_value("hips_up"), v0])
	var plus: Button = r.slider.get_parent().get_child(3)
	await click(plus)
	ok("+ is one fine step", is_equal_approx(Movesets.body_value("hips_up"), 0.0025), str(Movesets.body_value("hips_up")))
	await click(r.reset)
	ok("the row's arrow puts it back", is_zero_approx(Movesets.body_value("hips_up")) and Movesets.body.is_empty())

	print("every part of the body")
	b.preview_pose("ride")
	await wait(3)
	var plain := hold()
	ok("the pose holds still to compare", apart(plain, hold()) < 1e-4, str(apart(plain, hold())))
	var both := false
	for turn in 2:
		both = turn == 0
		t._both = both
		t.show_tab(0)
		for one: Dictionary in t._rows.duplicate():
			if not one.has("ids") or "body:arm_bend" in one.ids or (not both and not (one.ids[0] as String).right(2) in ["_l", "_r"]):
				continue
			var d := t.spec(one.ids[0])
			for end: float in [d[0], d[1]]:
				t.change(one.ids, end)
				var now := hold()
				var gap := apart(plain, now)
				if gap < 0.008 or not sound(now):
					ok("%s to %s" % [one.label.text, t.say(one.ids[0], end)], false, "moved %.4f m" % gap)
			for id: String in one.ids:
				t.write(id, float(d[2]))
			var home := apart(plain, hold())
			ok("%s: both ends show on the rider, and it goes back" % one.label.text, home < 3e-3, "%.5f off" % home)
	# and the way their names say (the chest by its tilt: sat up straight on the motocross bike, further
	# back is lower)
	var B := RiderSkin.B
	for e: Array in [["hips_up", func() -> float: return bone(B.PELVIS).origin.y], ["hips_fwd", func() -> float: return -bone(B.PELVIS).origin.z],
			["hips_side", func() -> float: return bone(B.PELVIS).origin.x], ["hips_twist", func() -> float: return -bone(B.PELVIS).basis.z.x],
			["chest", func() -> float: return -bone(B.CHEST).basis.z.y], ["shoulder_up", func() -> float: return bone(B.UA_L).origin.y],
			["shoulder_fwd", func() -> float: return -(bone(B.CHEST).affine_inverse() * bone(B.UA_L)).origin.z], ["head_nod", func() -> float: return -bone(B.HEAD).basis.z.y],
			["head_turn", func() -> float: return -bone(B.HEAD).basis.z.x], ["head_tilt", func() -> float: return bone(B.HEAD).basis.y.x],
			["elbow_l", func() -> float: return -bone(B.FA_L).origin.x], ["elbow_r", func() -> float: return bone(B.FA_R).origin.x],
			["wrist_l", func() -> float: return -bone(B.HAND_L).origin.y], ["wrist_r", func() -> float: return -bone(B.HAND_R).origin.y],
			["hands", func() -> float: return bone(B.HAND_R).origin.x - bone(B.HAND_L).origin.x],
			["knee_l", func() -> float: return -bone(B.SH_L).origin.x], ["knee_r", func() -> float: return bone(B.SH_R).origin.x],
			["heel_l", func() -> float: return -bone(B.FOOT_L).basis.z.y], ["heel_r", func() -> float: return -bone(B.FOOT_R).basis.z.y],
			["toe_l", func() -> float: return bone(B.FOOT_L).basis.z.x], ["toe_r", func() -> float: return -bone(B.FOOT_R).basis.z.x],
			["foot_l", func() -> float: return -bone(B.FOOT_L).origin.z], ["foot_r", func() -> float: return -bone(B.FOOT_R).origin.z]]:
		var got := []
		for end in 2:
			Movesets.set_body(e[0], Movesets.BODY[e[0]][end] * 0.6)
			hold()
			got.append((e[1] as Callable).call())
		Movesets.set_body(e[0], 0.0)
		ok("%s goes the way it says" % e[0], got[1] > got[0] + 0.004, "%.3f to %.3f" % got)
	# all of them at their ends together
	for end in 2:
		for k: String in Movesets.BODY:
			Movesets.set_body(k, Movesets.BODY[k][end])
		for pose: String in BodyPoses.pose_ids():
			b.preview_pose(pose)
			if not sound(bones()):
				ok("%s with every slider at its end" % pose, false)
	ok("every pose holds together with every slider at its end", sound(bones()))
	t.reset_tab()
	for k: String in Movesets.BODY:
		Movesets.set_body(k, Movesets.BODY[k][2])
	ok("reset leaves the rider as they were", apart(plain, hold()) < 3e-3, str(apart(plain, bones())))
	# one pose on its own
	t._pose = "whip_left" if "whip_left" in BodyPoses.pose_ids() else BodyPoses.pose_ids()[-1]
	t.show_tab(0)
	var pose_rows := t._ids()
	ok("one pose has its 12 sliders", pose_rows.size() == 12, str(pose_rows.size()))
	for id: String in pose_rows:
		var was := t.read(id)
		var to: float = t.spec(id)[1] if absf(t.spec(id)[1] - was) > absf(t.spec(id)[0] - was) else t.spec(id)[0]
		t.change([id], to)
		if not is_equal_approx(t.read(id), to):
			ok(id, false, "%s, not %s" % [t.read(id), to])
	ok("changing one pose leaves riding alone", apart(plain, hold()) < 3e-3, str(apart(plain, bones())))
	t.reset_tab()
	ok("reset puts the pose back", pose_rows.all(func(id: String) -> bool: return is_equal_approx(t.read(id), t.spec(id)[2])))
	t._pose = ""
	b.end_preview()

	print("movement")
	t.show_tab(1)
	var d0 := 0.0001
	for k in ["turn_hips", "turn_tip", "berm_low", "steep_back", "rollers", "turn_look"]:
		var seen := []
		for v: float in [Movesets.BODY[k][2], Movesets.BODY[k][1]]:
			Movesets.set_body(k, v)
			b.lean = 0.6
			b.fwd_speed = 10.0
			b._turn_vis = 1.0
			b._exit_rise = 0.0
			b._pump_vis = 1.0
			b._lead = 0.0
			b._lead_rate = 0.6
			b.linear_velocity = Vector3(0, 0, -10)
			b._lead_heading = 0.0
			b._lead_frame = -1                    # (worked out once a frame)
			b.since_ground = 0.0
			var keep := b.global_transform
			b.global_transform = Transform3D(Basis(Vector3.RIGHT, -0.5), keep.origin)
			seen.append([b._ride_body_layers(Bike._neutral_pose(), 0.01 if k == "turn_look" else d0), b._lead_rate])
			b.global_transform = keep
		var x: Dictionary = seen[0][0]
		var y: Dictionary = seen[1][0]
		var moved := []
		for p: String in x:
			if absf(float(x[p]) - float(y[p])) > 1e-6:
				moved.append(p)
		ok("%s changes how you move" % Movesets.BODY[k][3], not moved.is_empty(), str(moved))
		Movesets.set_body(k, Movesets.BODY[k][2])
	await wait(5)
	var from := b.global_transform
	var rode := await run(from)
	ok("a ride with it on", rode.size() == 300 and rode[-1].is_finite() and b.fwd_speed > 3.0, "%.1f m/s" % b.fwd_speed)
	b.reset_to(from)
	await wait(60)
	# the same moment over a bump, worked out with the slider as it comes and at its end
	for e: Array in [["soak", 0.0], ["soak_reach", 0.1], ["soak_speed", 2.0], ["ahead", 2.5]]:
		var hips: Array[Vector3] = []
		for v: float in [Movesets.BODY[e[0]][2], Movesets.BODY[e[0]][2], e[1]]:
			Movesets.set_body(e[0], v)
			var frame := b.global_transform * b.rider.transform
			b._bb_look = Vector2(0.10, 0.05)
			b._bb_off = Vector3(0, -Bike.BB_SLACK, -Bike.BB_FWD)
			b._bb_off_v = Vector3.ZERO
			b._bb_lv_f = 0.0
			b._bb_lv_v = 0.0
			b._bb_seat_ok = true
			b._bb_hs = (frame * b.rider.rest_pelvis()).y + 0.3
			b._bb_vs = 0.0
			b._bb_lip = 0.0
			b._bb_t = 0.0
			b.since_ground = 0.0
			hips.append(b._body_beta_offset(0.02, frame, 0.0))
		ok("%s changes how your body takes a bump" % Movesets.BODY[e[0]][3], hips[0].is_equal_approx(hips[1]) and hips[0].distance_to(hips[2]) > 0.001, str(hips))
		Movesets.set_body(e[0], Movesets.BODY[e[0]][2])
	var travel: Array[float] = []
	var poses: Array[float] = []
	Movesets.set_body("soak_reach", 0.4)
	for hz in [2.0, 2.2, 4.5]:
		Movesets.set_body("soak_speed", hz)
		var frame := b.global_transform * b.rider.transform
		b._bb_off = Vector3(0, -Bike.BB_SLACK, -Bike.BB_FWD)
		b._bb_off_v = Vector3.ZERO
		b._bb_lv_f = 0.0
		b._bb_lv_v = 0.0
		b._bb_t = 0.0
		b._bb_look = Vector2(0, 0.05)
		b._bb_hs = (frame * b.rider.rest_pelvis()).y - 0.1
		b._bb_vs = 0.0
		var hip := b._body_beta_offset(0.02, frame, 0.0)
		travel.append(-b._bb_lv_f)
		poses.append(hip.y - b._bb_lv_f)
	ok("Soak speed responds from 2 Hz without changing stance", travel[0] < travel[1] and travel[1] < travel[2] and is_equal_approx(poses[0], poses[2]), str(travel))
	for key in ["soak_speed", "soak_reach"]:
		Movesets.set_body(key, Movesets.BODY[key][2])
	var c := [0.0, 0.0]
	for i in 2:
		Movesets.set_body("landing", [1.0, 2.0][i])
		b._landing_crouch = 0.5
		b.rider.crouch = 0.0
		await wait(3)
		c[i] = b.rider.crouch
	ok("Crouch on landings changes how deep", c[1] > c[0] + 0.05, str(c))
	Movesets.set_body("landing", 1.0)
	Movesets.set_body("arm_bend", 0.15)
	await wait(90)
	ok("Bent arms holds them short of straight", b.rider.limb_soft >= 0.14, str(b.rider.limb_soft))
	Movesets.set_body("arm_bend", 0.0)

	print("suspension and the ride")
	for tab: int in [2, 3]:
		t.show_tab(tab)
		for one: Dictionary in t._rows.duplicate():
			if not one.has("ids"):
				continue
			var id: String = one.ids[0]
			var d := t.spec(id)
			var first := t.read(id)
			var was := state()
			var to: float = d[0] if absf(d[0] - first) > absf(d[1] - first) else d[1]
			t.change(one.ids, to)
			var now := state()
			var diff := now.keys().filter(func(k: String) -> bool: return now[k] != was[k])
			ok("%s reaches the bike%s" % [id, "" if id != "set:whip_speed" else " (its setting)"], (not diff.is_empty() or id == "set:whip_speed") and is_equal_approx(t.read(id), to), str(diff))
			t.undo()
			ok("%s: undo" % id, is_equal_approx(t.read(id), first) and state() == was)
	h.set_number("steer_sens", 1.3)
	ok("Settings' own slider follows", is_equal_approx((h._w_sliders["steer_sens"][0] as HSlider).value, 1.3))
	h.set_number("steer_sens", 1.0)
	b.reset_to(from)
	await wait(60)
	t.show_tab(2)
	t.change(["look:fork_travel"], 80.0)
	ok("less travel is less travel", b.susp_travel(1) < 0.95 * b.susp_travel(1) / 0.8, str(b.susp_travel(1)))
	await wait(30)
	ok("the ride holds up with it", b.global_position.is_finite() and not b.is_crashed)
	t.undo()

	for win: Vector2i in [Vector2i(1920, 1080), Vector2i(1024, 600), Vector2i(800, 600), Vector2i(1366, 768)]:
		root.size = win
		await wait(3)
		var fits := true
		for tab in 4:
			t.show_tab(tab)
			await wait(2)
			fits = fits and Rect2(Vector2.ZERO, Vector2(win)).encloses(t._root.get_global_rect()) and t._scroll.size.y > 200.0 and t._root.size.x < 480.0
		ok("it fits %d x %d" % [win.x, win.y], fits, str(t._root.get_global_rect()))

	print("controller")
	t.show_tab(0)
	var view: int = m.cam.mode
	t._sel = -1
	await pad(JOY_BUTTON_DPAD_RIGHT)
	ok("right on the top row is the next tab", t._tab == 1)
	await pad(JOY_BUTTON_DPAD_LEFT)
	for i in 5:
		await pad(JOY_BUTTON_DPAD_DOWN)
	ok("down picks a row", t._sel == 4 and t._rows[4].get("ids") == ["body:hips_up"], "%d" % t._sel)
	await pad(JOY_BUTTON_DPAD_RIGHT)
	ok("right is one step", is_equal_approx(Movesets.body_value("hips_up"), 0.0025), str(Movesets.body_value("hips_up")))
	var held_from := Time.get_ticks_msec()
	while Time.get_ticks_msec() - held_from < 1500 and Movesets.body_value("hips_up") <= 0.02:
		await pad(JOY_BUTTON_DPAD_RIGHT, 240)        # (long enough however fast the frames come)
	ok("held, it runs on", Movesets.body_value("hips_up") > 0.02, str(Movesets.body_value("hips_up")))
	var stop := Movesets.body_value("hips_up")
	await wait(20)
	ok("and stops when you let go", Movesets.body_value("hips_up") == stop)
	ok("the D-pad's own jobs stay quiet", m.cam.mode == view and not h.is_menu_open())

	print("what's kept")
	await wait(80)
	var cf := ConfigFile.new()
	var live := Movesets.body.duplicate()
	Movesets._loaded = false
	Movesets.ensure_loaded()
	ok("it's on disk once you stop", Movesets.body == live and not live.is_empty(), "%s, not %s" % [Movesets.body, live])
	var sets := Movesets.sets.size()
	ok("a copy takes it along", Movesets.add(Movesets.current().duplicate(true)) and Movesets.body == live and Movesets.sets.size() == sets + 1)
	Movesets.set_body("hips_up", 0.1)
	Movesets.use(0)
	ok("each moveset has its own", Movesets.body == live, str(Movesets.body))
	var shared := Movesets.clean({"name": "x", "body": {"hips_up": 99.0, "nonsense": 3, "chest": "up", "knee_l": NAN}})
	ok("a shared one can't go past the ends", shared["body"].get("hips_up") == 0.2 and not shared["body"].has("nonsense") and not shared["body"].has("chest")
		and not shared["body"].has("knee_l"), str(shared["body"]))

	print("slow motion and the camera")
	await click(button("25%"))
	ok("25% slows the ride", is_equal_approx(Engine.time_scale, 0.25), str(Engine.time_scale))
	h.toggle_menu()
	await wait(3)
	ok("a menu puts it out of the way, at full speed", not t._root.visible and Engine.time_scale == 1.0)
	h.toggle_menu()
	await wait(3)
	ok("and it comes back after", t._root.visible and is_equal_approx(Engine.time_scale, 0.25))
	var state_was: int = m.net.state
	m.net.set_process(false)
	m.net.state = Net.State.ONLINE
	await wait(2)
	ok("never online", Engine.time_scale == 1.0)
	m.net.state = state_was
	m.net.set_process(true)
	await click(button("Left"))
	await wait(30)
	var side: Vector3 = b.global_basis.inverse() * (m.cam.global_position - b.global_position)
	ok("Left looks from the left", side.x < -1.5, str(side))
	mouse(Vector2(1000, 400), MOUSE_BUTTON_RIGHT, true)
	var before: Vector2 = m.cam.orbit
	var mo := InputEventMouseMotion.new()
	mo.position = Vector2(1060, 420)
	mo.relative = Vector2(60, 20)
	root.push_input(mo, true)
	mouse(Vector2(1060, 420), MOUSE_BUTTON_RIGHT, false)
	ok("right-drag looks round", not before.is_equal_approx(m.cam.orbit))
	await click(button("50%"))
	await key(KEY_ESCAPE)
	await wait(2)
	ok("Esc closes it, not the game", h.tweaks == null and not h.is_menu_open() and not paused)
	ok("nothing's left behind", Engine.time_scale == 1.0 and not m.cam.orbit_on and not Movesets.hold)
	await key(KEY_F3)
	await key(KEY_F3)
	ok("F3 opens and closes", h.tweaks == null)
	h.toggle_menu()
	await wait(2)
	h.open_tweaks()
	await wait(4)
	ok("the pause menu opens it on the ride", h.tweaks != null and not paused and not h.is_menu_open())

	h.tweaks.change(["body:chest"], 12.0)
	h.tweaks.change(["look:shock_spring"], 120.0)
	m.remove_child(h.tweaks)                     # (the game closing on it)
	Movesets._loaded = false
	Movesets.ensure_loaded()
	cf.load(GarageLook.SAVE_PATH)
	ok("closing the game right after a change keeps it", is_equal_approx(Movesets.body_value("chest"), 12.0) and int(cf.get_value("look", "shock_spring", 0)) == 120,
		"%s, %s" % [Movesets.body_value("chest"), cf.get_value("look", "shock_spring", 0)])

	print("%s: %d checks, %d bad" % ["ALL OK" if bad == 0 else "PROBLEMS", n, bad])
	quit(0 if bad == 0 else 1)
