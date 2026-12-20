class_name TutorialBot
extends Node
## Test tool: rides every tutorial step the way its text says, through the game's real input (key
## and controller events into Input, so the bindings, Pad.using_pad and the riding preset all count),
## and reports how each went. `-- --tutorial-check <dir> --ride kb|pad [--from <step>] [--only a,b]`
## (on a save whose open project is the tutorial course; main applies the first-launch preset for
## the device: hud FIRST_PICKS). Each step gets MAX_TRIES goes; the summary line is
## "TUTBOT DONE <passed>/<steps>".

const MAX_TRIES := 6
const STEP_TIMEOUT := 70.0

var main: Node
var pad := false
var _held := {}                         # action -> strength sent
var _axes := {}                         # "device:axis" -> value sent
var _step := ""
var _t := 0.0                           # s in this step
var _tries := 0
var _results: Array = []
var _st := {}
var _was_retry := false
var _only: PackedStringArray = []
var _log: FileAccess
var _dir := "user://"
var _shot_at := {}                      # step id -> s into it for a screenshot (--shots, a real renderer)
var _right_y := 0.0                     # the right stick's down (the controller turndown): see _Late


## Runs after main has read the controls: the turndown reads the right stick's raw position
## (Input.get_joy_axis), which events sent to Input don't move, so the bot hands it to the bike here.
class _Late extends Node:
	var bot: TutorialBot
	func _physics_process(_d: float) -> void:
		var b: Bike = bot.main.bike if bot.main else null
		if b and bot.pad and b.hard_turndowns:
			b.td_stick = bot._right_y


func _ready() -> void:
	process_priority = -10            # (before main reads Input)
	var late := _Late.new()
	late.bot = self
	late.process_priority = 100
	add_child.call_deferred(late)
	var args := OS.get_cmdline_user_args()
	pad = args.has("--ride") and args[args.find("--ride") + 1] == "pad"
	if args.has("--only"):
		_only = args[args.find("--only") + 1].split(",")
	var dir := args[args.find("--tutorial-check") + 1] if args.find("--tutorial-check") + 1 < args.size() else "user://"
	_dir = dir
	if args.has("--shots"):
		_shot_at = {"pedal": 2.5, "berm": 9.0, "pump": 5.0, "first_air": 2.6, "whip": 3.2, "spin": 3.3, "manual": 5.5,
			"drop": 2.6, "workshop": 2.0}
	_log = FileAccess.open(dir.path_join("tutorial_bot_%s.txt" % ("pad" if pad else "kb")), FileAccess.WRITE)
	Progress.ensure_loaded()
	for k: String in Progress.school_done.keys():
		if k.begins_with("t:"):
			Progress.school_done.erase(k)          # (every step, every run)


func _say(line: String) -> void:
	print(line)
	if _log:
		_log.store_line(line)
		_log.flush()


func _physics_process(delta: float) -> void:
	var tut: Tutorial = main.tutorial if main else null
	if tut == null or main.bike == null:
		return
	var args := OS.get_cmdline_user_args()
	if args.has("--profile"):
		# the lane's ground in the game against the course's profile, every 0.5 m
		var id := args[args.find("--profile") + 1]
		var l := TutorialCourse.lane(id)
		var p := TutorialCourse.profile(l)
		var tr: Terrain = main.terrain
		var base := tr.get_height(float(l["x"]), float(l["z0"]))
		for k in range(0, int(float(l["len"]) * 2.0)):
			var sv := k * 0.5
			var q := TutorialCourse.at(id, sv)
			_say("PF %.1f game %.3f prof %.3f" % [sv, tr.get_height(q.x, q.y) - base, TutorialCourse.prof_at(p, sv) - TutorialCourse.prof_at(p, 0.0)])
		main.get_tree().quit()
		set_physics_process(false)
		return
	if not main.bike.crashed.is_connected(_on_crash):
		main.bike.crashed.connect(_on_crash)
		main.progress.trick_landed.connect(func(info: Dictionary) -> void:
			var pr: Node = main.progress
			_say("TUTBOT     landed %s: %s  [launch %.1f lip %.1f early roll %.1f]" % [_step, str(info.get("name", "")),
				float(pr.get("_launch")), float(pr.get("_lip_at")), float(pr.get("_early_roll"))]))
	if not tut.active():
		if _step != "":
			_end_step("ok" if Tutorial.is_done(_step) else "?")
			_finish()
		return
	var id := tut.current_id()
	if id != _step:
		if _step != "":
			_end_step("ok" if Tutorial.is_done(_step) and not _st.get("skipped", false) else "?")
		_step = id
		_t = 0.0
		_tries = 1
		_st = {}
		_release_all()
		if not _only.is_empty() and not (id in _only):
			_st["skipped"] = true
			tut.skip()
			return
	_t += delta
	if _shot_at.has(id) and _tries == 1 and _t >= float(_shot_at[id]) and not _st.has("shot"):
		_st["shot"] = true
		_shoot(id)
	# a new go: count it (the tutorial puts you back after a miss)
	var retry := tut._retry_t > 0.0
	if retry and not _was_retry:
		_tries += 1
		var pr: Node = main.progress
		_say("TUTBOT   %s miss %d: %s   [launch %.1f lip %.1f early roll %.1f air %.2f]" % [id, _tries - 1, tut._note.text,
			float(pr.get("_launch")), float(pr.get("_lip_at")), float(pr.get("_early_roll")), float(pr.get("_air_t"))])
		if not _shot_at.is_empty() and not _shot_at.has("miss"):
			_shot_at["miss"] = true
			_shoot("miss_" + id)
		_st = {}
	_was_retry = retry
	if _tries > MAX_TRIES or _t > STEP_TIMEOUT:
		_say("TUTBOT   %s gave up after %d goes, %.0f s" % [id, _tries - 1, _t])
		_st["skipped"] = true
		_results.append([id, "FAIL"])
		_release_all()
		tut.skip()
		return
	var want := {}
	if tut._done_t <= 0.0 and tut._count_t <= 0.0 and not retry:
		want = _drive(id, tut, delta)
	_apply(want)
	_right_y = float(_st.get("ry", 0.0)) if not want.is_empty() and id == "turndown" and want.has("whip_e") else 0.0
	var bk: Bike = main.bike
	if bk.since_ground >= 0.45 and bk.since_ground < 0.45 + delta * 1.01:
		var pr: Node = main.progress
		var lane := String(tut._step()[4])
		var lip_s := float(TutorialCourse.lane(lane)["jumps"][0][0]) if TutorialCourse.lane(lane).get("kind", "") == "jumps" else 0.0
		_say("TUTBOT     air %s: launch %.1f lip %.1f early roll %.1f" % [id, float(pr.get("_launch")), float(pr.get("_lip_at")), float(pr.get("_early_roll"))])
	if args.has("--takeoff") and not bk.grounded[0] and not bk.grounded[1] and bk.since_ground >= TutorialCourse.TAKEOFF_T and not _st.has("to"):
		var lane := String(tut._step()[4])
		var l := TutorialCourse.lane(lane)
		if l.get("kind", "") == "jumps":
			_st["to"] = true
			var lip_s := float(l["jumps"][0][0])
			var lv := bk.linear_velocity
			var p := TutorialCourse.profile(l)
			var tr: Terrain = main.terrain
			var q := TutorialCourse.at(lane, 0.0)
			var y0 := tr.get_height(q.x, q.y) - TutorialCourse.prof_at(p, 0.0)
			_say("TUTBOT     takeoff %s [%.1f, %.1f, %.2f, %.2f]" % [id, lv.length() * 3.6, rad_to_deg(atan2(lv.y, Vector2(lv.x, lv.z).length())),
				TutorialCourse.s_of(lane, bk.global_position.z) - lip_s, bk.global_position.y - y0 - TutorialCourse.prof_at(p, lip_s)])
	if args.has("--trace") and args[args.find("--trace") + 1] == id and _tries == 1 and fmod(_t, 0.05) < delta:
		var b: Bike = main.bike
		var lane := String(tut._step()[4])
		var p := b.global_position
		_say("TR t=%.2f s=%.1f h=%.2f v=%.1f pitch=%.0f lean=%.0f yaw=%.0f gnd=%s sg=%.2f flip=%.2f trick=%d tp=%.2f held=%s" % [_t,
			TutorialCourse.s_of(lane, p.z), p.y - main.terrain.get_height(p.x, p.z), b.speed * 3.6,
			rad_to_deg(asin(clampf(-b.global_basis.z.y, -1, 1))), rad_to_deg(b.lean), rad_to_deg(b.yaw_off), str(b.grounded),
			b.since_ground, b._flip_turn, b.trick, b.trick_p, str(_held.keys())])


func _on_crash(why: String) -> void:
	var b: Bike = main.bike
	_say("TUTBOT     crash in %s: %s (air %.2f s, pitch %.0f, lean %.0f, s %.1f)" % [_step, why, b.since_ground,
		rad_to_deg(asin(clampf(-b.global_basis.z.y, -1, 1))), rad_to_deg(b.lean), TutorialCourse.s_of(String(main.tutorial._step()[4]), b.global_position.z) if main.tutorial.active() else 0.0])


func _end_step(how: String) -> void:
	if _st.get("skipped", false):
		return
	var ok := Tutorial.is_done(_step) and how == "ok"
	_results.append([_step, "PASS" if ok else "FAIL"])
	_say("TUTBOT %-10s %s  (%d go%s, %.1f s)" % [_step, "PASS" if ok else "FAIL", _tries, "" if _tries == 1 else "es", _t])


func _shoot(name: String) -> void:
	var img := get_viewport().get_texture().get_image()
	if img:
		img.save_png(_dir.path_join("shot_%s_%s.png" % ["pad" if pad else "kb", name]))
		_say("TUTBOT     shot %s" % name)


func _finish() -> void:
	var n := 0
	for r: Array in _results:
		if r[1] == "PASS":
			n += 1
	_say("TUTBOT DONE %d/%d (%s)" % [n, _results.size(), "controller" if pad else "keyboard"])
	_release_all()
	if not _shot_at.is_empty():
		# Pause > Tutorial, with the run's ticks
		set_physics_process(false)
		main.hud.toggle_menu()
		main.hud._open_pause_page("tutorial")
		await get_tree().create_timer(0.6, true, false, true).timeout
		_shoot("pause_tutorial")
	main.get_tree().quit()


# ------------------------------------------------------------------ riding each step

func _drive(id: String, tut: Tutorial, delta: float) -> Dictionary:
	var b: Bike = main.bike
	var kmh := absf(b.speed) * 3.6
	var air: bool = not b.grounded[0] and not b.grounded[1]
	var sg := b.since_ground
	var lane := String(tut._step()[4])
	var l := TutorialCourse.lane(lane)
	var s := TutorialCourse.s_of(lane, b.global_position.z)
	var lip := 0.0
	if l.get("kind", "") == "jumps":
		lip = float(l["jumps"][0][0])
	if air and sg > 0.3:
		_st["flew"] = true
	elif not air and _st.get("flew", false):
		_st["landed"] = true
	if _st.get("landed", false):
		air = false                         # (a bounce off the landing is no second go)
	var w := {}
	var whip := "whip_e"
	match id:
		"pedal":
			w["throttle"] = 1.0
		"brake":
			if kmh > 16.0:
				_st["go"] = true
			if _st.get("go", false):
				w["brake"] = 1.0
			else:
				w["throttle"] = 1.0
		"steer":
			if kmh < 16.0:
				w["throttle"] = 1.0
			w[("steer_left" if fmod(_t, 5.0) < 2.5 else "steer_right")] = 1.0
		"reset":
			if _t > 1.0 and not _st.get("pressed", false):
				_st["pressed"] = true
				w["reset"] = 1.0
		"camera":
			if fmod(_t, 1.0) < 0.1 and _t > 0.5:
				w["camera_cycle"] = 1.0
		"berm":
			_berm_steer(b, w)
			if kmh < 20.0:
				w["throttle"] = 1.0
		"pump":
			var fwd := -b.global_basis.z
			if s > 14.0 and fwd.y < -0.02 and not air:
				w["tuck"] = 1.0
		"first_air", "drop":
			pass
		"pop":
			if s > lip - 4.5 and s < lip - 0.35:
				w["pop"] = 1.0
		"whip":
			if air and sg > 0.06 and sg < _arg_f("--whip-end", 0.5 if pad else 0.42):     # (a controller's whip comes round slower)
				w[whip] = 1.0
		"flat":
			if air and sg > 0.04 and not _st.get("let_go", false):
				w[whip] = 1.0
				if rad_to_deg(absf(b.lean)) >= 70.0 or sg > 0.95:
					_st["let_go"] = true
		"turndown":
			if air and sg > 0.04 and sg < _arg_f("--td-end", 0.42):
				if pad:
					# whip with the right stick, then roll it down into the bottom corner
					var roll := smoothstep(_arg_f("--td-roll", 0.15), _arg_f("--td-roll", 0.15) + 0.1, sg)
					w["whip_e"] = lerpf(1.0, 0.75, roll)
					_st["ry"] = 0.75 * roll
				else:
					w["whip_right"] = 1.0         # (the rear whip on its own)
		"scrub":
			var hold := 0.15 + 0.15 / (float(main.hud.settings.get("whip_speed", 0.5)) if pad else 1.0)
			if s > lip - 7.0 and not air and not _st.get("landed", false):
				w["tuck"] = 1.0                      # (up the lip until both wheels are off)
			if s > lip - _arg_f("--scrub-at", 0.9) and not _st.has("whip_t"):
				_st["whip_t"] = _t
			if _st.has("whip_t") and _t - float(_st["whip_t"]) < hold:
				w[whip] = 1.0
		"spin":
			if (air and sg > 0.02) or (_st.get("spinning", false) and not b.grounded[0] and not b.grounded[1]):
				_st["spinning"] = true
				w["steer_left"] = 1.0
				if not pad:
					w["whip_right"] = 1.0
		"back", "front":
			if air and sg > 0.02 and not _st.get("let_go", false):
				w["lean_back" if id == "back" else "lean_forward"] = 1.0
				if not pad:
					w["brake" if id == "back" else "throttle"] = 1.0
				if b._flip_turn >= PI * 1.05:
					_st["let_go"] = true
		"barspin", "crankflip", "superman", "nacnac":
			var on := _button_of(tut, id)
			var t := Tricks.info(Tricks.index_of(id))
			var hold := 0.55 if int(t["kind"]) == Tricks.HOLD else 0.12
			if air and sg > 0.05 and sg < 0.05 + hold and on != "":
				w[on] = 1.0
		"combo":
			var on := _button_of(tut, "barspin")
			if air and sg > 0.05 and sg < 0.17 and on != "":
				w[on] = 1.0
			if air and sg > 0.05 and sg < 0.45:
				w[whip] = 1.0
		"manual", "wheelie":
			var pg := rad_to_deg(asin(clampf(-b.global_basis.z.y, -1, 1)))
			if id == "wheelie":
				w["throttle"] = 1.0
			if s > 12.0:
				if pg < 22.0:
					w["lean_back"] = 1.0
		"nose":
			var pg := rad_to_deg(asin(clampf(-b.global_basis.z.y, -1, 1)))
			if s > 12.0 and pg > -9.0:
				w["lean_forward"] = 1.0
		"wheel", "workshop", "garage", "maps", "online":
			if _t > 1.0 and not _st.get("pressed", false):
				_st["pressed"] = true
				w["pop"] = 1.0
	return w


func _arg_f(flag: String, default: float) -> float:
	var args := OS.get_cmdline_user_args()
	return float(args[args.find(flag) + 1]) if args.has(flag) else default


## Follows the berm's centre line a few metres ahead.
func _berm_steer(b: Bike, w: Dictionary) -> void:
	var pts := TutorialCourse.berm_path()
	var p := Vector2(b.global_position.x, b.global_position.z)
	var k := int(_st.get("k", 0))
	var bd := INF
	for j in range(k, mini(k + 40, pts.size())):
		var q: Vector3 = pts[j]
		var d := p.distance_squared_to(Vector2(q.x, q.y))
		if d < bd:
			bd = d
			k = j
	_st["k"] = k
	var aim: Vector3 = pts[mini(k + int(_arg_f("--berm-ahead", 9.0) * 2.0), pts.size() - 1)]
	var to := Vector2(aim.x, aim.y) - p
	var fwd := -b.global_basis.z
	var f2 := Vector2(fwd.x, fwd.z)
	var err := f2.angle_to(to)                                   # + = the aim is to the right (clockwise from above)
	var st := clampf(err * _arg_f("--berm-gain", 1.6), -1.0, 1.0)
	if pad:
		if st > 0.0:
			w["steer_right"] = st
		elif st < 0.0:
			w["steer_left"] = -st
	elif absf(st) > 0.08 and fmod(_t * 10.0, 1.0) < absf(st):     # (keys: on and off, as a rider taps them)
		w["steer_right" if st > 0.0 else "steer_left"] = 1.0


## The action a trick is on (trick_1..4), if it's on one.
func _button_of(tut: Tutorial, id: String) -> String:
	for i in Tricks.BUTTONS:
		if int(tut._s("trick_%d" % (i + 1), Tricks.DEFAULT_BUTTONS[i])) == Tricks.index_of(id):
			return "trick_%d" % (i + 1)
	return ""


# ------------------------------------------------------------------ input events

func _release_all() -> void:
	_apply({})


## Sends what changed: key presses / releases, controller buttons, stick and trigger positions.
func _apply(want: Dictionary) -> void:
	var axes := {}
	for action: String in want.keys() + _held.keys():
		var v := float(want.get(action, 0.0))
		var e := _event_for(action)
		if e == null:
			continue
		if e is InputEventJoypadMotion:
			var m := e as InputEventJoypadMotion
			var key := "%d" % m.axis
			axes[key] = float(axes.get(key, 0.0)) + signf(m.axis_value) * v
		elif absf(v - float(_held.get(action, 0.0))) > 0.001:
			var ev := e.duplicate() as InputEvent
			if ev is InputEventKey:
				(ev as InputEventKey).pressed = v > 0.5
				(ev as InputEventKey).keycode = (ev as InputEventKey).physical_keycode
			elif ev is InputEventJoypadButton:
				(ev as InputEventJoypadButton).pressed = v > 0.5
				(ev as InputEventJoypadButton).device = 0
			Input.parse_input_event(ev)
	for key: String in axes.keys() + _axes.keys():
		var v := clampf(float(axes.get(key, 0.0)), -1.0, 1.0)
		if absf(v - float(_axes.get(key, 0.0))) > 0.001:
			var m := InputEventJoypadMotion.new()
			m.device = 0
			m.axis = int(key) as JoyAxis
			m.axis_value = v
			Input.parse_input_event(m)
			_axes[key] = v
	_held = {}
	for action: String in want:
		if float(want[action]) > 0.0:
			_held[action] = float(want[action])


## The binding the bot presses for an action on its device.
func _event_for(action: String) -> InputEvent:
	if not InputMap.has_action(action):
		return null
	for e in InputMap.action_get_events(action):
		if pad and (e is InputEventJoypadButton or e is InputEventJoypadMotion):
			return e
		if not pad and e is InputEventKey:
			return e
	return null
